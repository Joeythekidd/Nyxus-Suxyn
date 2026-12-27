#!/usr/bin/env python3
"""T-0138 (row 881-updates): updates carry the wallpapers, icons, sounds, fonts and desktop settings.

    python3 tests/test_t0138_look_packages.py

Builds the packages with the real makepkg from the files git tracks here, and looks inside the archives. Then the
real pacman, as the pretend root of `unshare -r`, puts nyxus-desktop-defaults into throw-away folders with a package
database of their own, to show what happens to a settings file somebody edited. Nothing outside the temporary
folder is written, and nothing is installed on this machine.
"""
import concurrent.futures
import fnmatch
import hashlib
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
PKGS = ("nyxus-wallpapers", "nyxus-look", "nyxus-desktop-defaults", "nyxus-settings-defaults")
NEW = PKGS[:3]
SKEL = "etc/skel/.config/"
IMAGE_SKEL = "iso-builder/profile/airootfs/etc/skel/"
WALLS = "usr/share/backgrounds/nyxus/"
SHIPPED = "packaging/nyxus-desktop-defaults/shipped.sha256"
# What the image puts outside /etc/skel: where, and the file in git.
ETC = "iso-builder/profile/airootfs/etc/"
OUTSIDE_SKEL = {"etc/xdg/mimeapps.list": ETC + "xdg/mimeapps.list", "etc/environment.d/90-nyxus-theme.conf": ETC + "environment.d/90-nyxus-theme.conf",
                "etc/environment.d/95-nyxus-input.conf": ETC + "environment.d/95-nyxus-input.conf",
                "etc/xdg-desktop-portal/portals.conf": "portals/portals.conf", "etc/xdg-desktop-portal/hyprland-portals.conf": "portals/hyprland-portals.conf"}
IMAGES = {"2026.12.19": "68625bd3", "2026.12.20": "65741de1"}


def git(*a):
    return subprocess.run(["git", "-C", str(REPO), *a], capture_output=True, text=True, check=True).stdout


def tracked(*paths):
    return [p for p in git("ls-files", "-z", "--", *paths).split("\0") if p]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def image_dirs():
    """The settings folders build-iso.sh stages into /etc/skel, read from its own loops."""
    text = (REPO / "iso-builder/build-iso.sh").read_text()
    loops = re.findall(r"^for (?:gtkdir|cfgdir) in ([^;\n]+); do$", text, re.M)
    assert len(loops) == 2, "the staging loops in build-iso.sh changed; this test reads them"
    return " ".join(loops).split()


def image_skel(work):
    """The skeleton files outside those folders, {path under /etc/skel: bytes}: the ones git has, and the ones
    build-iso.sh writes itself, made by running its own lines in a folder here."""
    text = (REPO / "iso-builder/build-iso.sh").read_text()
    lines = re.search(r'^_skel="\$\{STAGE\}/airootfs/etc/skel"\n.*?^done\n.*?^    > "\$\{_skel\}[^\n]*\n', text, re.M | re.S)
    assert lines, "build-iso.sh writes the skeleton's autostart entries in another way; this test reads its lines"
    stage = work / "stage"
    subprocess.run(["bash", "-euc", lines.group(0)], env={"PATH": "/usr/bin", "STAGE": str(stage)}, check=True)
    top = stage / "airootfs/etc/skel"
    files = {str(f.relative_to(top)): f.read_bytes() for f in top.rglob("*") if f.is_file()}
    for p in tracked(IMAGE_SKEL):
        # The desktop icons are the live image's (the installer removes them); the monitor file is hypr/'s.
        if not p.startswith(IMAGE_SKEL + "Desktop/") and not p.endswith("/nyxus-monitors.conf"):
            files[p[len(IMAGE_SKEL):]] = (REPO / p).read_bytes()
    return files


# In front of pacman while makepkg runs. makepkg writes every package installed on this machine into .BUILDINFO, which
# is half of its time and nothing a test reads: it gets an empty list. package() of nyxus-media asks for the versions
# of its libraries, which need not be here.
PACMAN = """#!/bin/bash
case "$#$1" in 1-Q*) exit ;; 2-Q) echo "$2 1-1"; exit ;; esac
exec /usr/bin/pacman "$@"
"""


def as_staged(path, data):
    """The bytes the image and the package have of this source file: one picture path in gtk.css is changed (T-0159)."""
    if path != "gtk-4.0/gtk.css":
        return data
    with tempfile.NamedTemporaryFile(suffix=".css") as f:
        f.write(data)
        f.flush()
        subprocess.run(["bash", str(REPO / "iso-builder/gtk-picture-path.sh"), f.name], check=True)
        return pathlib.Path(f.name).read_bytes()


def make(work, src, name, ver="1", edit=None, path=""):
    """One package, the way tools/nyxus-release builds it: common.sh + the package folder + the source tar."""
    d = work / ("%s-%s" % (name, ver))
    shutil.copytree(REPO / "packaging" / name, d)
    shutil.copy(REPO / "packaging/common.sh", d)
    os.symlink(src, d / "nyxus-src.tar")
    (d / (name + ".changelog")).write_text("test\n")
    pb = d / "PKGBUILD"
    pb.write_text(re.sub(r"(?m)^pkgver=.*", "pkgver=" + ver, pb.read_text()) + (edit or ""))
    (d / "path").mkdir()
    (d / "path/pacman").write_text(PACMAN)
    (d / "path/pacman").chmod(0o755)
    env = {"PATH": "%s:%s/usr/bin" % (d / "path", path), "HOME": str(work), "PKGDEST": str(work / "out"), "SRCDEST": str(d), "BUILDDIR": str(d / "b"),
           "PKGEXT": ".pkg.tar", "PACKAGER": "test <t@t.invalid>", "LC_ALL": "C.UTF-8"}
    r = subprocess.run(["makepkg", "-f", "--nodeps", "--noconfirm"], cwd=d, env=env, capture_output=True, text=True)
    if r.returncode:
        raise AssertionError("makepkg %s: exit %d\n%s%s" % (name, r.returncode, r.stdout[-3000:], r.stderr[-3000:]))
    return next((work / "out").glob("%s-%s-1-*.pkg.tar" % (name, ver)))


class Packages(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        missing = [n for n in PKGS if not (REPO / "packaging" / n / "PKGBUILD").is_file()]
        if missing:
            raise AssertionError("no package carries the look: packaging/{%s}/PKGBUILD missing" % ",".join(missing))
        cls.work = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        cls.addClassCleanup(shutil.rmtree, cls.work)
        (cls.work / "out").mkdir()
        cls.src = cls.work / "nyxus-src.tar"
        need = tracked("LICENSE", "packaging", "hypr", "icons", "sounds", "fonts", "quickshell/fonts", "skel/nyxus", "systemd",
                       "polkit", "iso-builder/profile/airootfs/etc", "iso-builder/gtk-picture-path.sh", "applications", "portals", "libexec", "bin/nyxus-update", *image_dirs())
        with tarfile.open(cls.src, "w") as t:
            for p in need:
                t.add(REPO / p, "nyxus/" + p, recursive=False)
        with concurrent.futures.ThreadPoolExecutor(4) as ex:
            cls.files = dict(zip(PKGS, ex.map(lambda n: make(cls.work, cls.src, n), PKGS)))
        cls.members, cls.info = {}, {}
        for n, f in cls.files.items():
            with tarfile.open(f) as t:
                cls.members[n] = {m.name: (m, sha(t.extractfile(m).read()) if m.isreg() else None) for m in t if not m.name.startswith(".")}
                cls.info[n] = t.extractfile(".PKGINFO").read().decode()

    def carries(self, pkg, src, dst, skip=()):
        """Every tracked file under src is in pkg under dst, byte for byte; links are the same links."""
        have, n = self.members[pkg], 0
        for p in tracked(src):
            if any(fnmatch.fnmatch(p, s) for s in skip):
                continue
            here, there = REPO / p, dst + p[len(src):].lstrip("/")
            self.assertIn(there, have, pkg)
            m, digest = have[there]
            if here.is_symlink():
                self.assertEqual(m.linkname, os.readlink(here), there)
            else:
                self.assertEqual(digest, sha(as_staged(p, here.read_bytes())), there)
            n += 1
        self.assertGreater(n, 0, src)
        return n

    def test_every_wallpaper(self):
        n = self.carries("nyxus-wallpapers", "hypr/walls", WALLS)
        self.assertGreaterEqual(n, 30)
        names = [s for s in (line.split("#")[0].strip() for line in (REPO / "quickshell/wallpaper-set.list").read_text().splitlines()) if s]
        self.assertTrue(names)
        for s in names:
            self.assertIn(WALLS + s + ".png", self.members["nyxus-wallpapers"], "Settings offers %s" % s)

    def test_every_icon_sound_and_font(self):
        self.carries("nyxus-look", "icons", "usr/share/icons/")
        self.carries("nyxus-look", "sounds/nyxus", "usr/share/sounds/nyxus/", skip=("*.py",))
        self.carries("nyxus-look", "fonts/nyxus", "usr/share/fonts/nyxus/")
        have = self.members["nyxus-look"]
        self.assertIn("usr/share/icons/nyxus-4k/index.theme", have)
        self.assertFalse([p for p in have if p.endswith(".py")])
        for name, (m, _) in have.items():
            if m.issym():
                self.assertIn(os.path.normpath(os.path.join(os.path.dirname(name), m.linkname)), have, name + " points at nothing")
        with tarfile.open(self.files["nyxus-look"]) as t:
            ofl = t.extractfile("usr/share/licenses/nyxus-look/OFL-1.1-fonts.txt").read().decode()
            apache = t.extractfile("usr/share/licenses/nyxus-look/Apache-2.0-fonts.txt").read().decode()
        for words in ("Orbitron Project Authors", "Caveat Project Authors", "SIL OPEN FONT LICENSE Version 1.1", "OTHER DEALINGS IN THE FONT SOFTWARE"):
            self.assertIn(words, ofl)
        for words in ("PermanentMarker-Regular.ttf: Copyright (c) 2010 by Font Diner", "Version 2.0, January 2004",
                      "TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION", "END OF TERMS AND CONDITIONS"):
            self.assertIn(words, apache)

    def test_every_settings_file_the_image_stages(self):
        for d in image_dirs():
            self.carries("nyxus-desktop-defaults", d, SKEL + d + "/")
        self.carries("nyxus-desktop-defaults", "hypr", SKEL + "hypr/", skip=("hypr/walls/*",))
        have = self.members["nyxus-desktop-defaults"]
        self.assertFalse([p for p in have if p.startswith(SKEL + "hypr/walls")], "the pictures belong to nyxus-wallpapers")
        for p in ("hypr/scripts/nyxus-pulse.sh", "rofi/cheatsheet.sh", "ghostty/nyxus-ghostty-theme"):
            self.assertEqual(have[SKEL + p][0].mode, 0o755, p)

    def test_the_single_files_of_the_images_skeleton(self):
        """Autostart entries that are off, the folder names, the notification activator, the first-run mark."""
        files, have = image_skel(self.work), self.members["nyxus-desktop-defaults"]
        self.assertEqual(len(files), 7, sorted(files))
        for p, data in files.items():
            self.assertEqual(have["etc/skel/" + p][1], sha(data), p)
            self.assertEqual(have["etc/skel/" + p][0].mode, 0o644, p)
        extra = [p for p, (m, _) in have.items() if m.isreg() and p.startswith("etc/skel/") and p[9:] not in files
                 and p[len(SKEL):].split("/")[0] not in ("hypr", *image_dirs())]
        self.assertEqual(extra, [])

    def test_the_launchers_the_default_programs_and_the_portal(self):
        """What the image has outside the skeleton: build-iso.sh stages applications/ and portals/, the profile the rest."""
        have = self.members["nyxus-desktop-defaults"]
        self.assertGreaterEqual(self.carries("nyxus-desktop-defaults", "applications", "usr/share/applications/", skip=("applications/README*",)), 18)
        want = {**OUTSIDE_SKEL, "usr/share/xdg-desktop-portal/portals/nyxus.portal": "portals/nyxus.portal"}
        self.assertEqual(set(OUTSIDE_SKEL.values()) - set(tracked(ETC, "portals")), set())
        for d in ("environment.d/", "xdg/mimeapps.list"):
            self.assertFalse(set(tracked(ETC + d)) - set(want.values()), "the image has one more")
        for p, src in want.items():
            self.assertEqual(have[p][1], sha((REPO / src).read_bytes()), p)

    def test_the_licence_texts_of_the_cava_shaders(self):
        self.assertIn("\nlicense = MIT\n", self.info["nyxus-desktop-defaults"])
        with tarfile.open(self.files["nyxus-desktop-defaults"]) as t:
            text = t.extractfile("usr/share/licenses/nyxus-desktop-defaults/MIT-cava-shaders.txt").read().decode()
        for p in tracked("cava/shaders"):
            self.assertIn(os.path.basename(p), text)
        for words in ("Karl Stavestrand", "rezky_nightky", "Permission is hereby granted, free of charge", "OTHER DEALINGS IN THE\nSOFTWARE."):
            self.assertIn(words, text)

    def test_the_settings_go_in_without_the_pictures(self):
        """A wallpaper folder that was moved and linked keeps one package away, not two."""
        self.assertEqual(re.findall(r"^depend = (.*)$", self.info["nyxus-desktop-defaults"], re.M), ["nyxus-tools"])

    def test_every_settings_file_is_marked_as_one_people_edit(self):
        backup = re.findall(r"^backup = (.+)$", self.info["nyxus-desktop-defaults"], re.M)
        files = [p for p, (m, _) in self.members["nyxus-desktop-defaults"].items() if m.isreg() and p.startswith("etc/")]
        self.assertGreater(len(files), 80)
        self.assertFalse(set(OUTSIDE_SKEL) - set(files))
        self.assertEqual(sorted(backup), sorted(files))

    def test_only_shared_places_and_no_file_twice(self):
        seen = {}
        for n in PKGS:
            for p, (m, _) in self.members[n].items():
                self.assertNotRegex(p, r"^(home|root|usr/local)(/|$)", n)
                self.assertEqual((m.uid, m.gid), (0, 0), p)
                if m.isdir():
                    self.assertEqual(m.mode, 0o755, p)
                    continue
                self.assertNotIn(p, seen, "in %s and %s" % (n, seen.get(p)))
                seen[p] = n
                if m.isreg() and not p.startswith(SKEL):
                    self.assertEqual(m.mode, 0o755 if p.startswith("usr/lib/nyxus/repair/") else 0o644, p)

    def test_the_password_file_repair_is_in_the_package_old_installs_adopt(self):
        have = self.members["nyxus-settings-defaults"]
        self.assertEqual(have["usr/lib/tmpfiles.d/nyxus-shadow.conf"][1],
                         sha((REPO / "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-shadow.conf").read_bytes()))
        self.assertIn("etc/xdg/autostart/nyxus-shadow-notice.desktop", have)
        self.assertEqual(have["usr/lib/nyxus/repair/nyxus-shadow-repair"][1], sha((REPO / "libexec/nyxus-shadow-repair").read_bytes()))

    def test_a_cut_off_update_is_finished_before_the_login_screen(self):
        have, units = self.members["nyxus-settings-defaults"], "usr/lib/systemd/system/"
        with tarfile.open(self.files["nyxus-settings-defaults"]) as t:
            service = t.extractfile(units + "nyxus-tools-repair.service").read().decode()
        self.assertEqual(have[units + "multi-user.target.wants/nyxus-tools-repair.service"][0].linkname, "../nyxus-tools-repair.service")
        self.assertRegex(service, r"(?m)^Before=greetd\.service ")
        # What it runs is in the package that is whole when nyxus-tools is not.
        helper = re.search(r"(?m)^ExecStart=/(\S+) finish$", service).group(1)
        self.assertIn("\nConditionPathExists=/%s\n" % helper, service)
        self.assertIn('"${pkgdir}/%s"' % os.path.dirname(helper), (REPO / "packaging/nyxus-keyring/PKGBUILD").read_text())
        # It cannot hold up the login screen: it waits for no network, ends by itself, and systemd ends it when it hangs,
        # with a signal to the helper only. One to pacman would cut that off in the middle of a package.
        self.assertNotIn("network", re.sub(r"(?m)^#.*", "", service))
        stall, fetch, whole = map(int, re.search(r'or "(\d+) (\d+) (\d+)"\)\.split', (REPO / "libexec/nyxus-updater-helper").read_text()).groups())
        limit = int(re.search(r"(?m)^TimeoutStartSec=(\d+)$", service).group(1))
        self.assertTrue(stall <= 60 and stall < fetch < whole < limit <= 180, (stall, fetch, whole, limit))
        self.assertRegex(service, r"(?m)^KillMode=mixed$")

    def test_the_repair_comes_before_whatever_else_closes_the_files(self):
        """The tmpfiles rule closes them without a word: at boot, and from systemd's own pacman hook."""
        have, unit = self.members["nyxus-settings-defaults"], "usr/lib/systemd/system/nyxus-shadow-repair.service"
        with tarfile.open(self.files["nyxus-settings-defaults"]) as t:
            service, hook = (t.extractfile(p).read().decode() for p in (unit, "usr/share/libalpm/hooks/20-nyxus-shadow.hook"))
            order = [m.name for m in t]
        self.assertRegex(service, r"(?m)^Before=systemd-tmpfiles-setup\.service ")
        link = "usr/lib/systemd/system/sysinit.target.wants/nyxus-shadow-repair.service"
        self.assertEqual(os.path.normpath(os.path.join(os.path.dirname(link), have[link][0].linkname)), unit)
        for text, key in ((service, "ExecStart=/"), (hook, "Exec = /")):
            self.assertIn(re.search("(?m)^%s(.*)$" % key, text).group(1), have)
        # pacman runs the hooks by name, and systemd's is 21-systemd-tmpfiles.hook.
        self.assertRegex(hook, r"(?m)^Target = usr/lib/tmpfiles\.d/\*\.conf$")
        # pacman unpacks in this order: a stop in between must not leave the rule there without the repair.
        rule = order.index("usr/lib/tmpfiles.d/nyxus-shadow.conf")
        for p in (unit, link, "usr/lib/nyxus/repair/nyxus-shadow-repair"):
            self.assertLess(order.index(p), rule)

    # ── what pacman does with a file somebody edited ─────────────────────────────────────────────────────

    def pacman(self, root, *args):
        conf = self.work / "pacman.conf"
        conf.write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n")
        for d in ("var/lib/pacman", "cache", "hooks", "gnupg"):
            (root / d).mkdir(parents=True, exist_ok=True)
        r = subprocess.run(["unshare", "-r", "pacman", "--config", conf, "-r", root, "--dbpath", root / "var/lib/pacman", "--cachedir", root / "cache",
                            "--hookdir", root / "hooks", "--gpgdir", root / "gnupg", "--logfile", root / "log", "--noconfirm", "--noscriptlet", "-dd", *args],
                           capture_output=True, text=True, env={"PATH": "/usr/bin", "LC_ALL": "C.UTF-8"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def script(self, root, call="post_install", path="/usr/bin", err="", pkg="nyxus-desktop-defaults"):
        """The take-over of the package's own script, in root."""
        text = (REPO / "packaging" / pkg / (pkg + ".install")).read_text()
        self.assertRegex(text, r"(?s)\npost_install\(\) \{[^}]*\n  _nyxus_take_over %s\n.*\npost_upgrade\(\) \{[^}]*\n  _nyxus_take_over %s\n" % (pkg, pkg))
        text = text.replace("  _nyxus_take_over %s\n" % pkg, "  _nyxus_take_over %s '%s'\n" % (pkg, root))
        quiet = "".join("\n%s() { :; }" % f for f in ("_nyxus_shadow_repair", "_nyxus_polkit_rules_home", "_nyxus_preset_new_units"))
        r = subprocess.run(["bash", "-euc", text + quiet + "\n" + call], capture_output=True, text=True, env={"PATH": path})
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertRegex(r.stderr, err or r"\A\Z")
        return r.stdout

    def test_taking_over_from_an_image(self):
        """Unedited image files move to the new version, an edited one and the person's own are kept."""
        commit = IMAGES["2026.12.20"]
        if subprocess.run(["git", "-C", str(REPO), "cat-file", "-e", commit + "^{commit}"], capture_output=True).returncode:
            self.skipTest("needs the commit history")
        root, old, edited, mine = self.old_image(commit, "image")
        self.pacman(root, "-U", "--overwrite", "/etc/skel/.config/*", self.files["nyxus-desktop-defaults"])
        out = self.script(root)
        self.taken_over(root, edited)
        self.assertIn("hypridle.conf was edited here and is kept", out)
        self.assertEqual(mine.read_text(), "mine\n")
        # Done once. An old file somebody puts back after that is theirs.
        conf = root / SKEL / "hypr/hyprland.conf"
        conf.write_bytes(old["hypr/hyprland.conf"])
        (conf.parent / "hyprland.conf.pacnew").write_text("newer\n")
        self.assertEqual(self.script(root, "post_upgrade 2-1 1-1"), "")
        self.assertEqual(conf.read_bytes(), old["hypr/hyprland.conf"])

    def test_an_install_that_was_cut_off_is_finished_by_the_next_update(self):
        commit = IMAGES["2026.12.20"]
        if subprocess.run(["git", "-C", str(REPO), "cat-file", "-e", commit + "^{commit}"], capture_output=True).returncode:
            self.skipTest("needs the commit history")
        root, old, edited, _ = self.old_image(commit, "cut-off")
        self.pacman(root, "-U", self.files["nyxus-desktop-defaults"])           # and its script never ran
        broken = self.work / "broken"
        broken.mkdir()
        (broken / "sha256sum").write_text("#!/bin/sh\nexit 1\n")
        (broken / "sha256sum").chmod(0o755)
        self.script(root, "post_upgrade", "%s:/usr/bin" % broken, "3 settings file.* the next update tries again")
        self.assertEqual((root / SKEL / "hypr/hyprland.conf").read_bytes(), old["hypr/hyprland.conf"])
        self.assertIn("2 unedited settings file(s)", self.script(root, "post_upgrade 2-1 1-1"))
        self.taken_over(root, edited)

    def test_both_packages_take_over_the_same_way(self):
        one, two = (re.search(r"(?ms)^_nyxus_take_over\(\) \{.*?^\}\n", (REPO / "packaging" / n / (n + ".install")).read_text()).group(0)
                    for n in ("nyxus-desktop-defaults", "nyxus-settings-defaults"))
        self.assertEqual(one, two)

    def test_the_older_images_palette_is_brought_up_to_date(self):
        """nyxus-settings-defaults: three files changed between the two images."""
        commit = IMAGES["2026.12.19"]
        if subprocess.run(["git", "-C", str(REPO), "cat-file", "-e", commit + "^{commit}"], capture_output=True).returncode:
            self.skipTest("needs the commit history")
        root, names = self.work / "palette", ("nyxus-palette.css", "nyxus_palette.py", "cava-beat.conf")
        for n in names:
            f = root / SKEL / "nyxus" / n
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(subprocess.run(["git", "-C", str(REPO), "show", "%s:skel/nyxus/%s" % (commit, n)], capture_output=True, check=True).stdout)
            self.assertNotEqual(sha(f.read_bytes()), sha((REPO / "skel/nyxus" / n).read_bytes()))
        with open(root / SKEL / "nyxus/cava-beat.conf", "a") as f:
            f.write("# edited\n")
        # tools/nyxus-release writes the skel files into backup=; makepkg reads it after package().
        pkg = make(self.work, self.src, "nyxus-settings-defaults", "3", "\nbackup+=(%s)\n" % " ".join(SKEL + "nyxus/" + n for n in names))
        self.pacman(root, "-U", "--overwrite", "/etc/skel/.config/*", pkg)
        self.assertIn("2 unedited settings file(s)", self.script(root, "post_upgrade 2-1 1-1", pkg="nyxus-settings-defaults"))
        for n in names[:2]:
            self.assertEqual((root / SKEL / "nyxus" / n).read_bytes(), (REPO / "skel/nyxus" / n).read_bytes())
        self.assertTrue((root / SKEL / "nyxus/cava-beat.conf").read_text().endswith("# edited\n"))

    def test_the_list_for_settings_defaults_is_what_the_images_had(self):
        rows = {tuple(line.split("  ", 1)) for line in (REPO / "packaging/nyxus-settings-defaults/shipped.sha256").read_text().splitlines() if not line.startswith("#")}
        known = set()
        for commit in IMAGES.values():
            r = subprocess.run(["git", "-C", str(REPO), "ls-tree", "-r", "--name-only", commit, "--", "skel/nyxus", "systemd/user-preset"], capture_output=True, text=True)
            if r.returncode:
                self.skipTest("needs the commit history")
            for p in r.stdout.split():
                data = subprocess.run(["git", "-C", str(REPO), "show", commit + ":" + p], capture_output=True, check=True).stdout
                known.add((sha(data), p.replace("skel/nyxus/", ".config/nyxus/") if p.startswith("skel/") else "/etc/" + p))
        self.assertEqual(rows, known)

    def old_image(self, commit, name):
        """A root with three settings files as the image had them, one of them edited, and a person's own."""
        root = self.work / name
        old = {p: subprocess.run(["git", "-C", str(REPO), "show", "%s:%s" % (commit, p)], capture_output=True, check=True).stdout
               for p in ("hypr/hyprland.conf", "hypr/hypridle.conf", "gtk-3.0/settings.ini")}
        edited = old["hypr/hypridle.conf"] + b"# edited by an admin\n"
        for p, data in {**old, "hypr/hypridle.conf": edited}.items():
            self.assertNotEqual(sha(data), sha((REPO / p).read_bytes()), p + " did not change since the image; pick another")
            f = root / SKEL / p
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_bytes(data)
        mine = root / "home/someone/.config/hypr/hyprland.conf"
        mine.parent.mkdir(parents=True)
        mine.write_text("mine\n")
        return root, old, edited, mine

    def taken_over(self, root, edited):
        for p in ("hypr/hyprland.conf", "gtk-3.0/settings.ini"):
            self.assertEqual((root / SKEL / p).read_bytes(), (REPO / p).read_bytes(), p)
            self.assertFalse((root / SKEL / (p + ".pacnew")).exists())
        self.assertEqual((root / SKEL / "hypr/hypridle.conf").read_bytes(), edited)
        self.assertEqual((root / SKEL / "hypr/hypridle.conf.pacnew").read_bytes(), (REPO / "hypr/hypridle.conf").read_bytes())

    def test_an_update_keeps_an_edited_file(self):
        root = self.work / "update"
        self.pacman(root, "-U", self.files["nyxus-desktop-defaults"])
        skel = root / SKEL
        (skel / "hypr/hyprland.conf").write_text("edited\n")
        v2 = make(self.work, self.src, "nyxus-desktop-defaults", "2",
                  '\neval "one_$(declare -f package)"\npackage() { one_package; for f in hyprland hypridle; do echo "# v2" >> "$pkgdir/%shypr/$f.conf"; done; }\n' % SKEL)
        self.pacman(root, "-U", v2)
        self.assertEqual((skel / "hypr/hyprland.conf").read_text(), "edited\n")
        self.assertTrue((skel / "hypr/hyprland.conf.pacnew").read_text().endswith("# v2\n"))
        self.assertTrue((skel / "hypr/hypridle.conf").read_text().endswith("# v2\n"))
        self.assertFalse((skel / "hypr/hypridle.conf.pacnew").exists())

    def test_the_list_of_image_files_is_what_the_images_were_built_from(self):
        rows = [line.split("  ", 1) for line in (REPO / SHIPPED).read_text().splitlines() if not line.startswith("#")]
        self.assertGreater(len(rows), 90)
        known = set()
        for commit in IMAGES.values():
            r = subprocess.run(["git", "-C", str(REPO), "ls-tree", "-r", "-z", commit, "--", "hypr", *image_dirs()], capture_output=True, text=True)
            if r.returncode:
                self.skipTest("needs the commit history")
            changed = not subprocess.run(["git", "-C", str(REPO), "cat-file", "-e", commit + ":iso-builder/gtk-picture-path.sh"], capture_output=True).returncode
            for row in filter(None, r.stdout.split("\0")):
                meta, path = row.split("\t")
                if not path.startswith("hypr/walls/"):
                    data = subprocess.run(["git", "-C", str(REPO), "cat-file", "blob", meta.split()[2]], capture_output=True, check=True).stdout
                    known.add((sha(as_staged(path, data) if changed else data), ".config/" + path))
            for p, src in OUTSIDE_SKEL.items():
                known.add((sha(subprocess.run(["git", "-C", str(REPO), "show", "%s:%s" % (commit, src)], capture_output=True, check=True).stdout), "/" + p))
        # The image has a monitor file of its own (iso-builder writes it), so git's copy is not the one listed.
        own = ".config/hypr/nyxus-monitors.conf"
        # Six of the seven single files are the same in both images and here; user-dirs.dirs names no folder now (T-0157).
        dirs = ".config/user-dirs.dirs"
        known |= {(sha(data), p) for p, data in image_skel(self.work).items() if p != dirs}
        known |= {(sha(subprocess.run(["git", "-C", str(REPO), "show", "%s:%s" % (commit, IMAGE_SKEL + dirs)], capture_output=True, check=True).stdout), dirs)
                  for commit in IMAGES.values()}
        self.assertEqual({(s, p) for s, p in rows if p != own}, {(s, p) for s, p in known if p != own})
        self.assertTrue([p for _, p in rows if p == own])


def run_file():
    tools = [c for c in ("makepkg", "pacman", "fakeroot", "unshare", "bsdtar", "git") if not shutil.which(c)]
    if tools or not (REPO / ".git").exists():
        print("SKIP: needs %s" % (", ".join(tools) or "a git checkout"))
        sys.exit(77)
    if subprocess.run(["unshare", "-r", "true"], capture_output=True).returncode:
        print("SKIP: `unshare -r` is not allowed here")
        sys.exit(77)
    unittest.main(module="__main__")


if __name__ == "__main__":
    run_file()
