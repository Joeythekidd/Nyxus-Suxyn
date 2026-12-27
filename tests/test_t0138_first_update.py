#!/usr/bin/env python3
"""T-0138 (VER-0320 point 1): the first update of a Nyxus 1.0 install goes through.

    python3 tests/test_t0138_first_update.py

The first update of an installed 1.0 system is run by the updater that is ON it, with the lists it was released
with, so nothing in today's updater can help. An image puts files down that no package owns, and pacman refuses the
WHOLE update when a package brings one of those paths and no --overwrite pattern names it. That is what
/usr/local/bin/prime-run did: no update, no password-file repair.

This makes every package in packaging/ (a new one is found by itself) and reads what is in it, lays out the unowned files of both released
images (test_t0138_image_files.txt) in throw-away folders, and lets the real pacman do what the 1.0 updater asks for.
Every package but the look ones has to get by with the 1.0 patterns. Nothing on this machine is
installed or changed.
"""
import concurrent.futures
import contextlib
import fnmatch
import io
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_look_packages import IMAGES, PACMAN, REPO, run_file, tracked  # noqa: E402

FILES = REPO / "tests/test_t0138_image_files.txt"
OWNED = REPO / "tests/test_t0138_owned_files.txt"
MARK = {"2026.12.19": "=a", "2026.12.20": "=b"}

# What the updater in both images does (bin/nyxus-update and libexec/nyxus-updater-helper there). Released: never edit.
# nyxus-hyprland056 is asked for because both images have /opt/hyprland-0.56.2.
V1_ADOPTS = ("nyxus-keyring", "nyxus-tools", "nyxus-settings-defaults", "nyxus-apps", "nyxus-shell", "nyxus-hyprland056")
V1_GLOBS = (
    "/opt/nyxus/*", "/usr/local/bin/nyxus", "/usr/local/bin/nyxus-*", "/usr/local/bin/nyxus_*", "/usr/local/bin/compose-boot-art.py",
    "/usr/local/libexec/nyxus-*", "/usr/share/polkit-1/actions/com.nyxus.*", "/usr/share/polkit-1/actions/dev.nyxus.*",
    "/etc/skel/.config/nyxus/*", "/etc/systemd/user/nyxus-*", "/etc/systemd/user/swaync.service",
    "/etc/systemd/user-preset/80-nyxus.preset", "/etc/polkit-1/rules.d/50-nyxus-udisks.rules", "/usr/share/pacman/keyrings/nyxus*",
    "/usr/share/nyxus/*", "/opt/hyprland-0.56.2/*", "/usr/local/bin/Hyprland", "/usr/local/bin/hyprland", "/usr/local/bin/hyprctl",
    "/usr/local/bin/start-hyprland")

# Compiling takes minutes, so a package with a build() step is made with this in place of cmake. Its PKGBUILD runs as it
# is (build() and package()), and --install puts an empty file at every place the project's own install() rules name.
# Without a CMakeLists.txt here (quickshell comes from upstream) it is what that package owns in the images.
CMAKE = r'''#!/usr/bin/python3 -I
import os, pathlib, re, sys
args, owned = sys.argv[1:], "@OWNED@"
opt = lambda name: args[args.index(name) + 1] if name in args else None
if "--install" in args:
    build = pathlib.Path(opt("--install"))
    source, prefix = (build / "configured").read_text().split("\n")
    files = []
    rules = [f for f in pathlib.Path(source).rglob("*") if f.name == "CMakeLists.txt" or f.suffix == ".cmake"]
    for f in rules:
        for rule in re.findall(r"(?is)\binstall\s*\((.*?)\)", re.sub(r"#.*", "", f.read_text())):
            m = re.fullmatch(r"\s*(TARGETS|FILES|PROGRAMS)\s+(.*?)\s+(?:RUNTIME\s+)?DESTINATION\s+(\S+)\s*", rule, re.S)
            if not m:
                sys.exit("cmake stand-in: teach it this rule: install(%s)" % rule)
            for d, v in (("BINDIR", "bin"), ("LIBDIR", "lib"), ("DATADIR", "share")):
                rule = m.group(3) if d == "BINDIR" else rule
                rule = rule.replace("${CMAKE_INSTALL_%s}" % d, v)
            files += [os.path.join(prefix, rule, os.path.basename(n)) for n in m.group(2).split()]
    if not rules:
        name = pathlib.Path(source).name
        files = [l.split(" ", 1)[1] for l in open(owned).read().splitlines() if l.startswith(name + " ")]
        assert files and prefix == "/usr", "cmake stand-in: no list for " + source
        files = [f for f in files if "/licenses/" not in f]
    assert files and not any("$" in f for f in files), files
    for f in files:
        f = pathlib.Path(os.environ["DESTDIR"] + f)
        f.parent.mkdir(parents=True, exist_ok=True)
        f.touch()
elif "--build" not in args:
    prefix = [m.group(1) for a in args for m in [re.fullmatch(r"(?:-D)?CMAKE_INSTALL_PREFIX=(.*)", a)] if m]
    build = pathlib.Path(opt("-B"))
    build.mkdir(parents=True)
    (build / "configured").write_text("%s\n%s" % (os.path.abspath(opt("-S") or "."), prefix[-1]))
'''
# What only a real build needs: the sources from upstream, the locked libraries, the self tests of the program.
NO_COMPILER = '''
pkgrel=1
options=(!strip !debug)
prepare() { mkdir -p "$srcdir/$pkgname"; touch "$srcdir/$pkgname/LICENSE"; }
check() { :; }
'''

# makepkg needs seconds of its own for every package, minutes for all of them on a busy machine. This runs the same
# functions of the PKGBUILD, on one copy of the sources. tests/test_t0138_makepkg.py builds with the real makepkg and
# compares every path, so what is read here is what a package holds.
RUN = """
set -eE; umask 022; startdir="$1"; srcdir="$1/src"; pkgdir="$1/pkg"
cd "$startdir"; source ./PKGBUILD
for f in prepare build package; do if declare -F "$f" > /dev/null; then cd "$srcdir"; "$f" >&2; fi; done
printf 'depend = %s\\n' "${depends[@]}" > "$startdir/info"
if (( ${#backup[@]} )); then printf 'backup = %s\\n' "${backup[@]}" >> "$startdir/info"; fi
echo "arch = $arch" >> "$startdir/info"
"""


def sources(work):
    """The tree every package is made from, once as a folder and once as the tar makepkg wants."""
    src = work / "nyxus-src.tar"
    skip = ("archive/", "personal/", "machines/", "docs/", "REDESIGN/", ".preview-home/", "ledger-src/", "tests/")
    with tarfile.open(src, "w") as t:
        for p in tracked():
            if not p.startswith(skip):
                i = t.gettarinfo(REPO / p, "nyxus/" + p)
                # Only names matter here: big pictures and sounds go in empty. (opt/ is checked by its checksums, and
                # the helper is run.)
                if i.isreg() and i.size > 1 << 16 and not p.startswith(("opt/", "libexec/")):
                    i.size = 0
                with open(REPO / p, "rb") if i.isreg() else contextlib.nullcontext() as f:
                    t.addfile(i, f)
    with tarfile.open(src) as t:
        t.extractall(work / "tree", filter="tar")
    stand_in = work / "stand-in"
    stand_in.mkdir()
    for n, code in (("cmake", CMAKE.replace("@OWNED@", str(OWNED))), ("pacman", PACMAN)):
        (stand_in / n).write_text(code)
        (stand_in / n).chmod(0o755)
    return src


def extra(name):
    """What is added to the PKGBUILD of a package that would be compiled."""
    text = (REPO / "packaging" / name / "PKGBUILD").read_text()
    if not re.search(r"^build\(\)", text, re.M):
        return ""
    return NO_COMPILER + ("" if "nyxus-src.tar" in text else "source=()\nsha256sums=()\n")


def quick(work, name):
    """The package file, made without makepkg."""
    d = work / ("quick-" + name)
    shutil.copytree(REPO / "packaging" / name, d)
    shutil.copy(REPO / "packaging/common.sh", d)
    for sub in ("src", "pkg"):
        (d / sub).mkdir()
    (d / "src/nyxus").symlink_to(work / "tree/nyxus")
    with open(d / "PKGBUILD", "a") as f:
        f.write("\npkgver=1\n" + extra(name))
    r = subprocess.run(["bash", "-c", RUN, "_", str(d)], capture_output=True, text=True,
                       env={"PATH": "%s:/usr/bin" % (work / "stand-in"), "HOME": str(work), "LC_ALL": "C.UTF-8"})
    if r.returncode:
        raise AssertionError("PKGBUILD of %s: exit %d\n%s" % (name, r.returncode, r.stderr[-3000:]))
    out = work / "out" / (name + "-1-1.pkg.tar")

    def root_owns(i):
        i.uid = i.gid = 0
        i.uname = i.gname = "root"
        return i
    info = "pkgname = %s\npkgver = 1-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 1\n%s" % (name, (d / "info").read_text())
    with tarfile.open(out, "w") as t:
        i = tarfile.TarInfo(".PKGINFO")
        i.size = len(info.encode())
        t.addfile(i, io.BytesIO(info.encode()))
        for p in sorted(os.listdir(d / "pkg")):
            t.add(d / "pkg" / p, p, filter=root_owns)
    return out


# Names that are ours. Any other path could belong to another package, and then the update stops, too
# (/usr/bin/prime-run is Arch's nvidia-prime). /etc/skel is open to all: there, and everywhere else,
# test_no_package_brings_a_file_of_another_one looks at who owns what.
OURS = re.compile(r"(^|/)([0-9]{2}-)?((com|dev)\.)?nyxus([-_.@][^/]*)?(/|$)|(^|/)NYXUS-[^/]*(/|$)|^etc/skel/|^opt/hyprland-0\.56\.2/", re.A)
OURS_TOO = {"usr/bin/compose-boot-art.py", "usr/local/bin/compose-boot-art.py", "usr/local/bin/Hyprland", "usr/local/bin/hyprland",
            "usr/local/bin/hyprctl", "usr/local/bin/start-hyprland", "etc/xdg/quickshell", "etc/systemd/user/swaync.service",
            "etc/xdg/mimeapps.list", "etc/xdg-desktop-portal/portals.conf", "etc/xdg-desktop-portal/hyprland-portals.conf"}


def packages():
    return sorted(p.parent.name for p in (REPO / "packaging").glob("*/PKGBUILD"))


def helper_list(name):
    text = (REPO / "libexec/nyxus-updater-helper").read_text()
    return re.findall(r'"([^"]+)"', re.search(r"^%s = \((.*?)\)$" % name, text, re.M | re.S).group(1))


def owned():
    """{path without the first /: packages that own it}"""
    out = {}
    for line in OWNED.read_text().splitlines():
        if not line.startswith("#"):
            pkg, path = line.split(" ", 1)
            out.setdefault(path[1:], set()).add(pkg)
    return out


def unowned(image):
    for line in FILES.read_text().splitlines():
        if not line.startswith("#") and line[0] in MARK[image]:
            yield line[1], line[4:]


class FirstUpdate(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        cls.addClassCleanup(shutil.rmtree, cls.work)
        (cls.work / "out").mkdir()
        sources(cls.work)
        cls.names = packages()
        built = cls.names
        with concurrent.futures.ThreadPoolExecutor(4) as ex:
            cls.files = dict(zip(built, ex.map(lambda n: quick(cls.work, n), built)))
        cls.paths, cls.depends = {}, {}
        for n, f in cls.files.items():
            with tarfile.open(f) as t:
                cls.paths[n] = {m.name: m.isdir() for m in t if not m.name.startswith(".")}
                cls.depends[n] = re.findall(r"^depend = ([^<>=\n]+)", t.extractfile(".PKGINFO").read().decode(), re.M)
        # Only the look packages wait for the second update. Everything else has to live with the 1.0 patterns.
        cls.later = [n for n in built if n in helper_list("LOOK")]
        cls.first = [n for n in built if n not in cls.later]

    def image(self, name):
        root = self.work / ("root-" + name)
        links = []
        for kind, path in unowned(name):
            p = root / path.lstrip("/")
            p.mkdir(parents=True, exist_ok=True) if kind == "d" else p.parent.mkdir(parents=True, exist_ok=True)
            if kind == "l":
                links.append(p)
            elif kind == "f":
                p.touch()
        for p in links:
            p.symlink_to("/where-the-image-points")
        for d in ("t/db", "t/cache", "t/hooks", "t/gnupg"):
            (root / d).mkdir(parents=True, exist_ok=True)
        return root

    def pacman(self, root, names, globs):
        conf = self.work / "pacman.conf"
        conf.write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n")
        # pacman takes the root off the front of a pattern; on a real system that is only the "/".
        over = [a for g in globs for a in ("--overwrite", str(root) + g)]
        r = subprocess.run(["unshare", "-r", "pacman", "--config", conf, "-r", root, "--dbpath", root / "t/db", "--cachedir", root / "t/cache",
                            "--hookdir", root / "t/hooks", "--gpgdir", root / "t/gnupg", "--logfile", root / "t/log", "--noconfirm", "--noscriptlet",
                            "-dd", "-U", *over, *(self.files[n] for n in names)],
                           capture_output=True, text=True, env={"PATH": "/usr/bin", "LC_ALL": "C.UTF-8"})
        return r.returncode, sorted(set(re.findall(r"^(\S+: /.* exists in filesystem.*)$", (r.stdout + r.stderr).replace(str(root), ""), re.M))), r.stdout + r.stderr

    def go_through(self, name):
        root = self.image(name)
        rc, clash, out = self.pacman(root, self.first, V1_GLOBS)
        self.assertEqual(clash, [], "a 1.0 install (%s) refuses its whole first update over these" % name)
        self.assertEqual(rc, 0, out[-3000:])
        self.assertTrue(self.later)
        rc, clash, out = self.pacman(root, self.later, helper_list("LOOK_GLOBS"))
        self.assertEqual(clash, [], "the updater of this tree does not take these over from %s" % name)
        self.assertEqual(rc, 0, out[-3000:])
        rc, clash, out = self.pacman(root, self.first + self.later, ())
        self.assertEqual((rc, clash), (0, []), "a later update is not clean: " + out[-3000:])

    def test_from_the_2026_12_19_image(self):
        self.go_through("2026.12.19")

    def test_from_the_2026_12_20_image(self):
        self.go_through("2026.12.20")

    def test_every_package_is_covered(self):
        self.assertEqual(sorted(self.first + self.later), self.names)
        self.assertFalse(set(V1_ADOPTS) - set(self.first), "the 1.0 updater asks for these by name")
        self.assertEqual(sorted(self.later), sorted(helper_list("LOOK")))
        for n in self.names:
            self.assertGreater(len([p for p, is_dir in self.paths[n].items() if not is_dir]), 3, n)
        # The recorded list stands for one version of quickshell.
        want = re.search(r"quickshell .*version (\S+):", OWNED.read_text()).group(1)
        self.assertIn("\npkgver=%s\n" % want, (REPO / "packaging/quickshell/PKGBUILD").read_text(), "renew its lines in %s" % OWNED.name)
        for n, path in (("nyxus-media", "opt/nyxus/media/current/bin/nyxus-media-app"), ("quickshell", "usr/bin/quickshell")):
            self.assertIn(path, self.paths[n])

    def test_an_install_that_was_cut_off_anywhere_can_be_done_again(self):
        """Then any file of the package can be there with no owner, so a pattern of today's helper has to name it."""
        for n in helper_list("ADOPTABLE"):
            globs = helper_list("LOOK_GLOBS" if n in self.later else "ADOPT_GLOBS")
            self.assertEqual([p for p, is_dir in self.paths[n].items() if not is_dir and not any(fnmatch.fnmatchcase("/" + p, g) for g in globs)], [], n)

    def test_the_first_update_pulls_in_nothing_that_needs_the_new_patterns(self):
        for n in self.first:
            self.assertFalse(set(self.depends[n]) & set(self.later), n)

    def test_no_package_brings_a_file_of_another_one(self):
        """pacman refuses the update, or with a pattern takes the file away from the package that owns it."""
        owner = owned()
        self.assertEqual(owner["etc/skel/.bashrc"], {"bash"})
        theirs = ["%s: /%s belongs to %s" % (n, p, ", ".join(owner[p])) for n, have in self.paths.items() for p, is_dir in have.items()
                  if not is_dir and owner.get(p, {n}) != {n}]
        self.assertEqual(theirs, [])

    def test_no_package_brings_a_name_that_is_not_ours(self):
        """The lists hold what the images and Arch have today. A package somebody adds later (nvidia-prime) is in neither."""
        owner = owned()
        strange = ["%s: /%s" % (n, p) for n, have in self.paths.items() for p, is_dir in have.items()
                   if not is_dir and not OURS.search(p) and p not in OURS_TOO and owner.get(p) != {n}]
        self.assertEqual(strange, [])

    def test_the_updater_in_the_images_is_the_one_described_here(self):
        for commit in IMAGES.values():
            r = subprocess.run(["git", "-C", str(REPO), "show", commit + ":libexec/nyxus-updater-helper"], capture_output=True, text=True)
            if r.returncode:
                self.skipTest("needs the commit history")
            had = lambda name: tuple(re.findall(r'"([^"]+)"', re.search(r"^%s = \((.*?)\)$" % name, r.stdout, re.M | re.S).group(1)))  # noqa: E731
            self.assertEqual(set(had("ADOPTABLE")), set(V1_ADOPTS))
            self.assertEqual(set(had("ADOPT_GLOBS")), set(V1_GLOBS))

    def test_the_root_helper_has_the_updaters_lists(self):
        text = (REPO / "bin/nyxus-update").read_text()
        names = re.search(r"^NYXUS_PKGS=\((.*?)\)", text, re.M | re.S).group(1).split()
        globs = re.findall(r"'([^']+)'", re.search(r"^ADOPT_GLOBS=\((.*?)^\)", text, re.M | re.S).group(1))
        self.assertEqual(set(helper_list("ADOPTABLE")), set(names) | {"nyxus-hyprland056", "nyxus-media"})
        self.assertEqual(helper_list("ADOPT_GLOBS"), globs)


class PrimeRun(unittest.TestCase):
    """The command is a link nyxus-tools.install makes, to a copy that updates reach."""
    OWN = "/usr/local/libexec/nyxus-prime-run"

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        self.addCleanup(shutil.rmtree, self.t)
        for d in ("bin", "libexec"):
            (self.t / "usr/local" / d).mkdir(parents=True)
        shutil.copy(REPO / "bin/prime-run", self.t / self.OWN[1:])
        self.cmd = self.t / "usr/local/bin/prime-run"

    def hook(self):
        r = subprocess.run(["bash", "-euc", 'source "$1"; _nyxus_prime_run "$2"', "_", str(REPO / "packaging/nyxus-tools/nyxus-tools.install"), str(self.t)],
                           capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        self.assertEqual([p.name for p in self.cmd.parent.iterdir()], ["prime-run"])
        return r.stdout

    def test_the_images_copy_and_a_missing_one_become_the_link(self):
        self.assertEqual(self.hook(), "")
        self.assertEqual(os.readlink(self.cmd), self.OWN)
        self.hook()
        self.assertEqual(os.readlink(self.cmd), self.OWN)
        for commit in ("HEAD", *IMAGES.values()):
            r = subprocess.run(["git", "-C", str(REPO), "show", commit + ":bin/prime-run"], capture_output=True)
            if r.returncode:
                continue
            self.cmd.unlink()
            self.cmd.write_bytes(r.stdout)
            self.assertEqual(self.hook(), "", commit)
            self.assertTrue(self.cmd.is_symlink(), "%s: add its sha256 to _nyxus_prime_run_known" % commit)

    def test_somebodys_own_is_kept(self):
        self.cmd.write_text("mine\n")
        self.assertIn("is left as it is", self.hook())
        self.assertEqual(self.cmd.read_text(), "mine\n")
        self.cmd.unlink()
        self.cmd.symlink_to("/opt/mine")
        self.hook()
        self.assertEqual(os.readlink(self.cmd), "/opt/mine")


if __name__ == "__main__":
    run_file()
