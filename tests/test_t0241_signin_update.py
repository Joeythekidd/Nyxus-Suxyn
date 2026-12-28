#!/usr/bin/env python3
"""T-0241: the sign-in screen and the start-up animation reach people by update, and no cut-off update breaks them.

    python3 tests/test_t0241_signin_update.py

Package: nyxus-shell holds the files the image has, from the same script and folder, at places no image has.
Placed: the real nyxus-tools, pacman and hooks in the small computer of test_t0235_update_safety.py. mkinitcpio, lsinitcpio
and plymouth are stand-ins that make tar files. Cut: the same, with everything killed before and after each single step.
Nothing on this machine is installed or changed.
"""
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

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_look_packages import REPO, run_file  # noqa: E402
from test_t0235_update_safety import RELEASE, ROOTFS, Box  # noqa: E402

GREETER, EARTH = "usr/share/nyxus-greeter", "usr/share/plymouth/themes/nyxus-earth"
FOLDERS = re.compile(r"^[a-z]\S*\s+(/\S+)\s", re.M)


def tree(top):
    return {str(p.relative_to(top)): (oct(p.stat().st_mode & 0o777), p.read_bytes()) for p in pathlib.Path(top).rglob("*") if p.is_file()}


class Package(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = pathlib.Path(tempfile.mkdtemp(prefix="t0241-"))
        cls.addClassCleanup(shutil.rmtree, cls.work)
        (cls.work / "src").mkdir()
        (cls.work / "src/nyxus").symlink_to(REPO)
        cls.pkg = cls.work / "pkg"
        for n in ("nyxus-tools", "nyxus-shell"):
            subprocess.run(["bash", "-euo", "pipefail", "-c", 'umask 022; source "${startdir}/%s/PKGBUILD"; package' % n], check=True,
                           env={"PATH": "/usr/bin", "startdir": str(REPO / "packaging"), "srcdir": str(cls.work / "src"), "pkgdir": str(cls.pkg / n)})
        cls.shell = cls.pkg / "nyxus-shell/usr/share/nyxus"

    def test_the_sign_in_is_the_one_of_the_image(self):
        bake = (REPO / "iso-builder/build-iso.sh").read_text()
        self.assertRegex(bake, r'NYXUS_GREETER_DEST="\$\{STAGE\}/airootfs/usr/share/nyxus-greeter" \\\n +bash "\$\{REPO_ROOT\}/scripts/install-greeter.sh" --install')
        subprocess.run(["bash", str(REPO / "scripts/install-greeter.sh"), "--install"], check=True, capture_output=True,
                       env={"PATH": "/usr/bin", "NYXUS_GREETER_DEST": str(self.work / "image")})
        image = tree(self.work / "image")
        self.assertGreater(len(image), 500)
        self.assertEqual(tree(self.shell / "signin"), image)

    def test_the_start_up_animation_is_the_one_of_the_image(self):
        bake = (REPO / "iso-builder/build-iso.sh").read_text()
        self.assertIn('rsync -a --delete "${REPO_ROOT}/boot/plymouth/nyxus-earth/" "${STAGE}/airootfs/usr/share/plymouth/themes/nyxus-earth/"', bake)
        have, want = tree(self.shell / "startup"), tree(REPO / "boot/plymouth/nyxus-earth")
        self.assertGreater(len(want), 90)
        self.assertEqual({n: b for n, (_, b) in have.items()}, {n: b for n, (_, b) in want.items()})
        self.assertEqual({m for m, _ in have.values()}, {"0o644"})

    def test_the_lists_say_what_is_there(self):
        for n in ("signin", "startup"):
            rows = dict(reversed(l.split("  ./", 1)) for l in (self.shell / (n + ".sha256")).read_text().splitlines())
            self.assertEqual(rows, {f: hashlib.sha256(b).hexdigest() for f, (_, b) in tree(self.shell / n).items()})

    def test_what_the_desktop_has_too_is_there_once(self):
        size = {p.stat().st_ino: p.stat().st_size for p in self.shell.rglob("*") if p.is_file() and not p.is_symlink()}
        alone = {p.stat().st_ino: p.stat().st_size for p in (self.shell / "signin").rglob("*") if p.is_file() and p.stat().st_nlink == 1}
        self.assertLess(sum(alone.values()), 15 << 20)
        self.assertGreater(sum(size.values()), 30 << 20)

    def test_no_package_brings_a_file_where_the_images_have_one(self):
        """The updater of 1.0, and the one in the 2.0 image, would stop: "exists in filesystem"."""
        for n in ("nyxus-tools", "nyxus-shell"):
            for path in (GREETER, "usr/share/plymouth", "etc/tmpfiles.d", "etc/greetd", "etc/plymouth", "boot"):
                self.assertFalse((self.pkg / n / path).exists(), "%s: %s" % (n, path))

    def test_the_image_does_not_have_them_twice(self):
        line = 'rm -rf -- "${STAGE}/airootfs/usr/share/nyxus/"{signin,startup}{,.sha256}\n'
        bake = (REPO / "iso-builder/build-iso.sh").read_text()
        self.assertGreater(bake.index(line), bake.index('source "${startdir}/nyxus-shell/PKGBUILD"; package'))
        self.assertEqual(sorted(p.name for p in self.shell.iterdir() if p.name.startswith(("signin", "startup"))),
                         ["signin", "signin.sha256", "startup", "startup.sha256"])

    def test_the_launchers_folders(self):
        have = self.pkg / "nyxus-tools/usr/lib/tmpfiles.d/nyxus-greet.conf"
        self.assertEqual(have.read_bytes(), (ROOTFS / "etc/tmpfiles.d/nyxus-greeter.conf").read_bytes())
        self.assertLess(have.name, "nyxus-greeter.conf", "the first name wins, and an old image has its own file of that name in /etc")
        launcher = (REPO / "bin/nyxus-greeter").read_text() + (REPO / "bin/nyxus-hold-picture").read_text()
        for folder in FOLDERS.findall(have.read_text()):
            self.assertIn(folder, launcher)
        self.assertEqual(len(FOLDERS.findall(have.read_text())), 4)

    def test_a_change_makes_a_new_version(self):
        def paths(n):
            return re.search(r'\[%s\]="([^"]*)"' % n, RELEASE).group(1).split()
        walls = re.search(r"^GREETER_WALLS=\((.*)\)$", (REPO / "scripts/install-greeter.sh").read_text(), re.M).group(1).split()
        for f in ("scripts/install-greeter.sh", "boot/plymouth/nyxus-earth", *("hypr/walls/%s-%s.png" % (w, h) for w in walls for h in ("bg", "fg"))):
            self.assertTrue((REPO / f).exists(), f)
            self.assertIn(f, paths("nyxus-shell"))
        self.assertIn("iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-greeter.conf", paths("nyxus-tools"))


MKINITCPIO = r"""#!/host/usr/bin/bash
# -P or -p FILE. An image is a tar file: the kernel's name, and the theme that is in use now
[[ "$1" == -P ]] && set -- $(for f in /etc/mkinitcpio.d/*.preset; do echo -p "$f"; done)
while (( $# )); do ( . "$2"
  for p in "${PRESETS[@]}"; do
    i="${p}_image"; echo "${!i}" >> /var/test/made
    [[ ! -e /var/test/broken ]] || { echo "ERROR: something is wrong"; head -c 100 /dev/zero > "${!i}"; exit 1; }
    d="$(mktemp -d)"; echo "$ALL_kver" > "$d/kernel"
    if [[ ! -e /var/test/without ]]; then mkdir -p "$d/usr/share/plymouth/themes"; cp -r /usr/share/plymouth/themes/nyxus-earth "$d/usr/share/plymouth/themes/"; fi
    tar -C "$d" -cf "${!i}" .
  done ) || exit 1; shift 2; done
"""
LSINITCPIO = '#!/host/usr/bin/bash\n[[ "$1 $2" == "-x --cpio" ]] && exec tar -xf "$3"\n'
KERNEL_HOOK = """[Trigger]
Type = Path
Operation = Install
Operation = Upgrade
Target = usr/lib/new-kernel
[Action]
When = PostTransaction
Exec = /usr/bin/mkinitcpio -P
"""
# Every program that nyxus-signin-files changes something with. At step number `at` the computer goes off: before the
# program did anything, or after it (a copy lacks a file then).
STEP = r"""#!/host/usr/bin/bash
read -r n < /var/test/count; echo $((n + 1)) > /var/test/count
off() { echo off > /var/test/off; kill -KILL -1; kill -KILL $$; }
read -r at when < /var/test/at
[[ "$n $when" == "$at before" ]] && off
/host/usr/bin/env -a @NAME@ @REAL@ "$@"; rc=$?
if [[ "$n $when" == "$at after" ]]; then
  if [[ @NAME@ == cp ]]; then /host/usr/bin/rm -f "${@: -1}/shell.qml"; fi
  off
fi
exit $rc
"""
IMAGES = ("initramfs-linux.img", "initramfs-linux-fallback.img", "initramfs-linux-lts.img", "initramfs-linux-lts-fallback.img")


class Placed(Box):
    OLD = {"shell.qml": b"old\n", "Gone.qml": b"only in the old one\n", "walls/a.png": b"old wall\n", "stars-earth-still.png": b"old still\n"}
    NEW = {"shell.qml": b"new\n", "walls/a.png": b"new wall\n", "walls/b c.png": b"another\n", "stars-earth-still.png": b"new still\n"}
    OLD_THEME = {"nyxus-earth.plymouth": b"theme\n", "strips/s000.png": b"grey\n"}
    NEW_THEME = {"nyxus-earth.plymouth": b"theme\n", "strips/s000.png": b"wine\n"}

    def setUp(self):
        super().setUp()
        (self.t / "src").mkdir()
        (self.t / "src/nyxus").symlink_to(REPO)
        self.made = self.t / "made"
        subprocess.run(["bash", "-euo", "pipefail", "-c", 'umask 022; source "${startdir}/nyxus-tools/PKGBUILD"; package'], check=True,
                       env={"PATH": "/usr/bin", "startdir": str(REPO / "packaging"), "srcdir": str(self.t / "src"), "pkgdir": str(self.made)})
        (self.t / "usr/share/plymouth").unlink()
        self.stand_in("mkinitcpio", MKINITCPIO)
        self.stand_in("lsinitcpio", LSINITCPIO)
        self.stand_in("plymouth-set-default-theme", "#!/host/usr/bin/bash\ncat /etc/theme\n")
        self.put("etc/theme", "nyxus-earth\n")
        for k in ("linux", "linux-lts"):
            self.put("etc/mkinitcpio.d/%s.preset" % k, 'ALL_kver="/boot/vmlinuz-{0}"\nPRESETS=(\'default\' \'fallback\')\ndefault_image="/boot/initramfs-{0}.img"\n'
                     'fallback_image="/boot/initramfs-{0}-fallback.img"\nfallback_options="-S autodetect"\n'.format(k))
        (self.t / "var/boot").mkdir()
        self.put("var/test/made", "")
        self.files(GREETER, self.OLD)
        self.files(EARTH, self.OLD_THEME)
        self.sh("mkinitcpio", "-P")
        for i in IMAGES:
            (self.t / "var/boot" / i).chmod(0o600)
        self.calls()

    def stand_in(self, name, text):
        (self.t / "usr/bin" / name).unlink(missing_ok=True)
        self.put("usr/bin/" + name, text, 0o755)

    def files(self, top, files):
        for f, data in files.items():
            self.put(top + "/" + f, data)

    def sh(self, *cmd, rc=0):
        return self.run_in("bash", "-c", 'mkdir /run; ln -s /var/boot /boot; exec "$@"', "_", *cmd, rc=rc)

    def shell(self, ver, signin=None, theme=None, **others):
        signin, theme = signin or self.NEW, theme or self.NEW_THEME
        files = {"usr/share/nyxus/quickshell/shell.qml": ver.encode()}
        for top, own in (("signin", signin), ("startup", theme)):
            files.update({"usr/share/nyxus/%s/%s" % (top, f): b for f, b in own.items()})
            files["usr/share/nyxus/%s.sha256" % top] = "".join("%s  ./%s\n" % (hashlib.sha256(b).hexdigest(), f) for f, b in sorted(own.items())).encode()
        self.release({"nyxus-tools": (ver, self.made, ""), "nyxus-shell": (ver, files, ""), **others})

    def install(self, *names):
        return self.sh("pacman", "-Sy", "--noconfirm", *(names or ("nyxus-tools", "nyxus-shell")))

    def without_hooks(self):
        """The packages are in, and the computer goes off before pacman's hooks."""
        masks = [self.t / "etc/pacman.d/hooks" / h for h in ("80-nyxus-signin.hook", "90-nyxus-startup.hook")]
        for m in masks:
            m.symlink_to("/dev/null")
        self.install()
        for m in masks:
            m.unlink()

    def calls(self):
        """The images made since the last question"""
        f = self.t / "var/test/made"
        made = f.read_text().split()
        f.write_text("")
        return made

    def now(self, top):
        return {f: b for f, (_, b) in tree(self.t / top).items()}

    def image(self, name):
        with tarfile.open(self.t / "var/boot" / name) as t:
            files = {m.name[2:]: t.extractfile(m).read() for m in t if m.isfile()}
        self.assertEqual(files.pop("kernel").decode().strip(), "/boot/vmlinuz-" + ("linux-lts" if "lts" in name else "linux"))
        return {f[len(EARTH) + 1:]: b for f, b in files.items()}

    def all_new(self, signin=None, theme=None):
        self.assertEqual(self.now(GREETER), signin or self.NEW)
        self.assertEqual(self.now(EARTH), theme or self.NEW_THEME)
        for i in IMAGES:
            self.assertEqual(self.image(i), theme or self.NEW_THEME, i)
            self.assertEqual((self.t / "var/boot" / i).stat().st_mode & 0o777, 0o600)
        self.nothing_left()

    def nothing_left(self):
        self.assertEqual([str(p) for top in ("usr/share", "var") for p in (self.t / top).rglob("*nyxus-new*")], [])
        self.assertFalse((self.t / "var/lib/nyxus/startup-work").exists())
        self.assertFalse((self.t / "var/lib/nyxus/startup-theme-changed").exists())

    def test_an_update_brings_both_and_later_ones_too(self):
        raw = self.put("var/cache/nyxus-hold/1920x1200-7680.raw", "the old planet")
        self.shell("1")
        out = self.install()
        self.assertNotIn("error", out)
        self.assertIn("the sign-in screen is the new one", out)
        self.all_new()
        self.assertEqual(sorted(self.calls()), sorted("/boot/%s.nyxus-new" % i for i in IMAGES))
        self.assertFalse(raw.exists(), "nyxus-hold-picture would go on showing the old one")
        self.assertEqual({p.stat().st_mode & 0o7777 for p in (self.t / GREETER, self.t / GREETER / "walls")}, {0o755})
        # the same again, and something else: nothing is made
        self.shell("2", thing=("1", {"usr/lib/thing": b"x"}, ""))
        self.install()
        self.install("thing")
        self.assertEqual(self.calls(), [])
        self.all_new()
        # another sign-in, the same animation
        other = {**self.NEW, "shell.qml": b"newer\n"}
        raw.write_text("the planet, made at the sign-in")
        self.shell("3", signin=other)
        self.install()
        self.assertEqual(self.calls(), [])
        self.all_new(signin=other)
        # another animation, the same sign-in
        theme = {**self.NEW_THEME, "strips/s001.png": b"one more\n"}
        self.shell("4", signin=other, theme=theme)
        self.assertNotIn("the sign-in screen is the new one", self.install())
        self.assertEqual(len(self.calls()), 4)
        self.all_new(signin=other, theme=theme)

    def test_a_computer_that_never_had_them(self):
        shutil.rmtree(self.t / GREETER)
        shutil.rmtree(self.t / EARTH)
        self.shell("1")
        self.install()
        self.assertEqual((self.now(GREETER), self.now(EARTH)), (self.NEW, self.NEW_THEME))

    def test_a_kernel_in_the_same_update_gets_it_once(self):
        self.put("etc/pacman.d/hooks/90-mkinitcpio-install.hook", KERNEL_HOOK)
        self.shell("1", linux=("1", {"usr/lib/new-kernel": b"x"}, ""))
        self.install("nyxus-tools", "nyxus-shell", "linux")
        self.assertEqual(sorted(self.calls()), sorted("/boot/" + i for i in IMAGES))
        for i in IMAGES:
            self.assertEqual(self.image(i), self.NEW_THEME)
        self.nothing_left()

    def test_the_old_pictures_stay_until_the_new_ones_are_whole(self):
        self.shell("1")
        self.without_hooks()
        for how in ("missing", "empty", "one too many", "no list"):
            with self.subTest(how):
                f = self.t / "usr/share/nyxus/signin/walls/a.png"
                extra, sums = f.with_name("x"), self.t / "usr/share/nyxus/signin.sha256"
                keep, listed = f.read_bytes(), sums.read_bytes()
                shutil.rmtree(self.t / GREETER)
                self.files(GREETER, self.OLD)
                if how == "missing":
                    f.unlink()
                elif how == "empty":
                    f.write_bytes(b"")
                elif how == "one too many":
                    extra.write_text("x")
                else:
                    sums.unlink()
                self.sh("/usr/lib/nyxus/nyxus-signin-files", "place")
                self.assertEqual(self.now(GREETER), self.OLD)
                extra.unlink(missing_ok=True)
                f.write_bytes(keep)
                sums.write_bytes(listed)
                self.sh("/usr/lib/nyxus/nyxus-signin-files", "place")
                self.assertEqual(self.now(GREETER), self.NEW)

    def test_what_a_person_chose_stays(self):
        mine = self.t / "home/greeter"
        (self.t / GREETER).rename(mine)
        (self.t / GREETER).symlink_to("/home/greeter")
        self.put("etc/theme", "spinner\n")
        before = {i: (self.t / "var/boot" / i).read_bytes() for i in IMAGES}
        self.put("etc/greetd/config.toml", "mine")
        self.put("etc/nyxus/no-qs-greeter", "")
        self.shell("1")
        out = self.install()
        self.assertIn("/usr/share/nyxus-greeter is not the folder Nyxus made and is left as it is", out)
        self.assertEqual((os.readlink(self.t / GREETER), self.now("home/greeter")), ("/home/greeter", self.OLD))
        self.assertEqual({i: (self.t / "var/boot" / i).read_bytes() for i in IMAGES}, before)
        self.assertEqual(self.calls(), [])
        self.assertEqual((self.t / "etc/greetd/config.toml").read_text(), "mine")
        self.assertTrue((self.t / "etc/nyxus/no-qs-greeter").exists())
        self.nothing_left()

    def test_images_that_are_not_ours_to_make(self):
        self.put("etc/mkinitcpio.d/linux-lts.preset", 'ALL_kver=/boot/vmlinuz-linux-lts\nPRESETS=(default fallback)\ndefault_uki=/boot/initramfs-linux-lts.img\n'
                 'fallback_image=/boot/initramfs-linux-lts-fallback.img\n')
        (self.t / "var/boot" / IMAGES[3]).unlink()                  # not there: not made
        self.shell("1")
        self.install()
        self.assertEqual(self.calls(), ["/boot/%s.nyxus-new" % i for i in IMAGES[:2]])
        self.assertEqual(self.image(IMAGES[2]), self.OLD_THEME)
        self.assertFalse((self.t / "var/boot" / IMAGES[3]).exists())
        self.nothing_left()

    def test_no_room_in_boot(self):
        """Then nothing is tried, and it is done when there is room."""
        real = "/host/usr/bin/stat"
        self.stand_in("stat", '#!/host/usr/bin/bash\nif [[ "$1" == -f ]]; then echo "10 * 4096"; else exec %s "$@"; fi\n' % real)
        self.shell("1", thing=("1", {"usr/lib/thing": b"x"}, ""))
        out = self.install()
        self.assertIn("there is no room beside /boot/initramfs-linux.img", out)
        self.assertEqual((self.calls(), self.now(GREETER)), ([], self.NEW))
        for i in IMAGES:
            self.assertEqual(self.image(i), self.OLD_THEME)
        self.stand_in("stat", '#!/host/usr/bin/bash\nexec %s "$@"\n' % real)
        self.install("thing")
        self.all_new()

    def cannot(self, how):
        self.put("var/test/" + how, "")
        self.shell("1")
        before = {i: (self.t / "var/boot" / i).read_bytes() for i in IMAGES}
        out = self.install()
        self.assertIn("/boot/initramfs-linux.img could not be made again and stays as it is", out)
        for _ in range(4):
            self.sh("/usr/lib/nyxus/nyxus-signin-files", "startup")
        self.assertEqual({p.name: p.read_bytes() for p in (self.t / "var/boot").iterdir()}, before)
        self.assertEqual(len(self.calls()), 3 * 4, "three tries, and then not at every update for ever")
        self.nothing_left()

    def test_an_image_that_cannot_be_read(self):
        (self.t / "var/boot" / IMAGES[0]).write_bytes(b"not a tar file")
        self.shell("1", thing=("1", {"usr/lib/thing": b"x"}, ""))
        self.assertIn("/boot/%s could not be read and stays as it is" % IMAGES[0], self.install())
        self.assertEqual((self.t / "var/boot" / IMAGES[0]).read_bytes(), b"not a tar file")
        self.assertEqual([self.image(i) for i in IMAGES[1:]], [self.NEW_THEME] * 3)
        self.calls()
        self.sh("mkinitcpio", "-p", "/etc/mkinitcpio.d/linux.preset")
        (self.t / "var/boot" / IMAGES[0]).chmod(0o600)
        self.install("thing")
        self.all_new()

    def test_mkinitcpio_fails(self):
        self.cannot("broken")

    def test_an_image_that_came_out_without_the_animation(self):
        self.cannot("without")

    def test_the_start_after_an_update_that_was_cut_off_before_the_hooks(self):
        """pacman is done with the packages and has not begun with the hooks: its lock is there."""
        self.shell("1")
        self.without_hooks()
        self.assertEqual((self.now(GREETER), self.now(EARTH)), (self.OLD, self.OLD_THEME))
        self.calls()
        lock = self.put("var/lib/pacman/db.lck", "")
        os.utime(lock, (86400, 86400))
        self.sh("/usr/bin/python3", "-I", "/usr/local/libexec/nyxus-updater-helper", "finish")
        self.assertEqual((self.now(GREETER), self.now(EARTH)), (self.NEW, self.NEW_THEME))
        self.assertEqual(self.calls(), [], "the sign-in does not wait for start-up images")
        self.assertFalse(lock.exists())
        self.sh("/usr/lib/nyxus/nyxus-signin-files", "startup")
        self.all_new()

    def test_finish_makes_no_start_up_images(self):
        """nyxus-tools is half unpacked, and installing it again runs the hooks."""
        self.shell("1")
        self.install()
        self.shell("2", theme=self.OLD_THEME)
        self.calls()
        self.sh("bash", "-c", "pacman -Sy --noconfirm --downloadonly nyxus-tools nyxus-shell")
        d = next((self.t / "var/lib/pacman/local").glob("nyxus-shell-1-*"))
        (d / "desc").unlink()
        (d / "files").unlink()
        self.sh("/usr/bin/python3", "-I", "/usr/local/libexec/nyxus-updater-helper", "finish")
        self.assertEqual((self.have()["nyxus-shell"], self.now(EARTH)), ("2", self.OLD_THEME))
        self.assertEqual(self.calls(), [])
        self.assertEqual([self.image(i) for i in IMAGES], [self.NEW_THEME] * 4)
        self.sh("/usr/lib/nyxus/nyxus-signin-files", "startup")
        self.all_new(theme=self.OLD_THEME)


class Cut(Placed):
    """The computer goes off at each single step."""
    def test_at_every_step(self):
        self.shell("1")
        self.install()
        names = ("cp", "mv", "rm", "sync", "mkdir", "chmod", "mkinitcpio")
        for n in names:
            real = "/usr/bin/real-mkinitcpio" if n == "mkinitcpio" else "/host/usr/bin/" + n
            if n == "mkinitcpio":
                (self.t / "usr/bin/mkinitcpio").rename(self.t / "usr/bin/real-mkinitcpio")
            self.stand_in(n, STEP.replace("@NAME@", n).replace("@REAL@", real))
        first_images = {i: (self.t / "var/boot" / i).read_bytes() for i in IMAGES}
        run = 'nyxus=/usr/lib/nyxus/nyxus-signin-files; "$nyxus" place && "$nyxus" startup'
        for when in ("before", "after"):
            at, steps = 0, None
            while steps is None or at < steps:
                # the new ones are in use; now an update goes to the OLD ones and is cut off
                shutil.rmtree(self.t / "usr/share/nyxus")
                for top, files in (("signin", self.OLD), ("startup", self.OLD_THEME)):
                    self.files("usr/share/nyxus/" + top, files)
                    self.put("usr/share/nyxus/%s.sha256" % top, "".join("%s  ./%s\n" % (hashlib.sha256(b).hexdigest(), f) for f, b in files.items()))
                for top, files in ((GREETER, self.NEW), (EARTH, self.NEW_THEME)):
                    shutil.rmtree(self.t / top)
                    self.files(top, files)
                for i, data in first_images.items():
                    (self.t / "var/boot" / i).write_bytes(data)
                self.put("var/test/count", "0\n")
                self.put("var/test/at", "%d %s\n" % (at if steps is not None else -1, when))
                self.sh("bash", "-c", run, rc=None)
                if steps is None:
                    steps = int((self.t / "var/test/count").read_text())
                    self.assertGreater(steps, 30)
                    print("cut at each of %d steps, %s it" % (steps, when), file=sys.stderr)
                    self.all_new(self.OLD, self.OLD_THEME)
                    continue
                with self.subTest("step %d of %d, %s" % (at, steps, when)):
                    (self.t / "var/test/off").unlink()              # fails when it was not cut off
                    self.assertIn(self.now(GREETER), (self.OLD, self.NEW))
                    self.assertIn(self.now(EARTH), (self.OLD_THEME, self.NEW_THEME))
                    for i in IMAGES:
                        self.assertIn(self.image(i), (self.OLD_THEME, self.NEW_THEME))
                    self.put("var/test/at", "-1 -\n")
                    self.sh("bash", "-c", run)
                    self.all_new(self.OLD, self.OLD_THEME)
                at += 1


for _n in [n for n in dir(Placed) if n.startswith("test_")]:
    setattr(Cut, _n, None)                                          # once is enough


if __name__ == "__main__":
    run_file()
