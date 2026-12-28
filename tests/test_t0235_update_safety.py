#!/usr/bin/env python3
"""T-0235: an update deletes nothing behind a link, repairs a cut-off Hyprland pin, and closes old restore points.

    python3 tests/test_t0235_update_safety.py

The real helper, updater, pin check and pacman, in throw-away folders: as in test_t0138_updater.py with a root folder of
its own (Links), and as the pretend root of a private view (bwrap) whose /usr/bin and /usr/lib are links to this
machine's (Pin, OldComputer). Nothing on this machine is installed or changed.
"""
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
from test_t0138_look_packages import REPO, run_file  # noqa: E402
from test_t0138_updater import HELPER, LOOK, ONE, TWO, UPDATER, Computer  # noqa: E402

ROOTFS = REPO / "iso-builder/profile/airootfs"
RELEASE = (REPO / "tools/nyxus-release").read_text()
SHELL = {"nyxus-shell": ("1", ["usr/share/nyxus/quickshell/shell.qml"], ["nyxus-tools"])}
SHELL2 = {"nyxus-shell": ("2", ["usr/share/nyxus/quickshell/shell.qml"], ["nyxus-tools"])}
SAVE_CALLS = """#!/bin/bash
echo "$*" >> %s
exec %s "$@"
"""


class Links(Computer):
    """PRP-0413"""
    def everything(self, release=ONE):
        self.release(release)
        self.image()
        self.update("nyxus-shell", *LOOK) if "nyxus-shell" in release else self.update(*LOOK)

    def moved(self, path):
        """The folder goes to another disk, a link takes its place, and a file of the person's own lies in it."""
        there = self.move_and_link(path)
        (there / "my-own.txt").write_text("mine\n")
        return there, self.all_of(there)

    @staticmethod
    def all_of(folder):
        return {str(p.relative_to(folder)): p.read_text() for p in folder.rglob("*") if p.is_file()}

    def test_a_linked_folder_of_an_installed_package_is_not_emptied(self):
        for path in ("opt/nyxus", "opt/nyxus/data", "opt"):
            with self.subTest(path):
                self.setUp()
                self.everything()
                there, before = self.moved(path)
                self.release(TWO)
                for _ in "12":                                      # it stays that way until the person does something
                    out = self.update()
                    self.assertEqual(self.all_of(there), before)
                    self.assertEqual(os.readlink(self.root / path), str(there))
                    self.assertEqual(self.have(), {**dict.fromkeys(ONE, "2"), "nyxus-apps": "1"})
                    self.assertRegex(out, r"nyxus-apps is LEFT OUT of this update.*\n.*/%s is a link to %s here" % (path, re.escape(str(there))))
                    self.assertIn("remove the link, move the folder back to that place, and update again", out)
                (self.root / path).unlink()
                there.rename(self.root / path)
                self.assertNotIn("LEFT OUT", self.update())
                self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))
                self.assertEqual((self.root / path / "my-own.txt").read_text(), "mine\n")

    def test_what_needs_the_one_that_is_held_back_waits_too(self):
        """A new desktop on old tools is a pair nobody has tried. Old packages on new tools are what every update passes."""
        self.everything({**ONE, **SHELL})
        there, before = self.moved("usr/local/libexec")
        self.release({**TWO, **SHELL2})
        out = self.update()
        self.assertEqual(self.all_of(there), before)
        self.assertEqual(self.have(), {"arch-thing": "2", "nyxus-tools": "1", "nyxus-apps": "1", "nyxus-shell": "1",
                                       "nyxus-wallpapers": "2", "nyxus-look": "2", "nyxus-desktop-defaults": "1"})
        self.assertRegex(out, r"nyxus-tools is LEFT OUT")
        m = re.search(r"Held back with it, because a new version needs the new nyxus-tools: (.*)\.\n", out)
        self.assertEqual(sorted(m.group(1).split(", ")), ["nyxus-apps", "nyxus-desktop-defaults", "nyxus-shell"])

    def test_nothing_waits_for_one_that_has_no_newer_version(self):
        self.everything({**ONE, **SHELL})
        there, before = self.moved("usr/local/libexec")
        self.release({**TWO, **SHELL2, "nyxus-tools": ONE["nyxus-tools"]})
        out = self.update()
        self.assertEqual(self.all_of(there), before)
        self.assertEqual(self.have(), {**dict.fromkeys(TWO, "2"), "nyxus-shell": "2", "nyxus-tools": "1"})
        self.assertNotIn("LEFT OUT", out)

    def test_one_that_is_adopted_waits_for_its_tools(self):
        self.everything()
        there, before = self.moved("usr/local/libexec")
        self.release({**TWO, **SHELL2})
        out = self.update("nyxus-shell")
        self.assertEqual(self.all_of(there), before)
        self.assertNotIn("nyxus-shell", self.have())
        self.assertRegex(out, r"needs the new nyxus-tools: .*nyxus-shell")
        self.assertEqual((self.have()["nyxus-tools"], self.have()["arch-thing"]), ("1", "2"))
        self.release({**TWO, **SHELL2, "nyxus-tools": ONE["nyxus-tools"]})
        self.update("nyxus-shell")                                  # these tools are the newest there are
        self.assertEqual((self.have()["nyxus-shell"], self.have()["nyxus-tools"]), ("2", "1"))

    def test_a_linked_folder_when_the_package_comes_for_the_first_time(self):
        for f in ONE["nyxus-apps"][1]:
            self.put(f, "image\n")
        there, before = self.moved("opt/nyxus")
        out = self.update("nyxus-tools", "nyxus-apps", rc=1)        # as before: something is still missing
        self.assertEqual((self.all_of(there), os.readlink(self.root / "opt/nyxus")), (before, str(there)))
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus is a link to ")
        self.assertEqual(set(self.have()), {"nyxus-tools"})

    def test_the_keyring_step_does_not_go_around_it(self):
        ring = {"nyxus-keyring": ("1", ["usr/share/nyxus/keys/a"], []), "archlinux-keyring": ("1", ["usr/share/arch/a"], [])}
        self.release({**ONE, **ring})
        self.image()
        self.update("nyxus-keyring")
        there, before = self.moved("usr/share/nyxus")
        self.release({**TWO, **{n: ("2", f, d) for n, (_, f, d) in ring.items()}})
        out = self.update(extra=("--refresh-keyrings",))
        self.assertEqual(self.all_of(there), before)
        self.assertEqual((self.have()["nyxus-keyring"], self.have()["archlinux-keyring"], self.have()["nyxus-tools"]), ("1", "2", "2"))
        self.assertIn("nyxus-keyring is LEFT OUT", out)

    def test_a_file_in_the_way_of_an_installed_package(self):
        self.everything({**ONE, **SHELL})
        self.release({**TWO, **SHELL2})
        mine = self.put("opt/nyxus/nyxus-two-nyxus-apps")            # what the new version brings
        out = self.update()
        self.assertEqual(mine.read_text(), "mine\n")
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus/nyxus-two-nyxus-apps is there already and belongs to no package")
        self.assertEqual(self.have(), {**dict.fromkeys(TWO, "2"), "nyxus-shell": "2", "nyxus-apps": "1"})
        mine.unlink()
        self.assertNotIn("LEFT OUT", self.update())
        self.assertEqual(self.have()["nyxus-apps"], "2")

    def test_a_link_where_a_new_version_brings_a_folder(self):
        self.everything()
        there = self.t / "other-disk/new"
        there.mkdir(parents=True)
        (there / "file").write_text("mine\n")
        (self.root / "opt/nyxus/new").symlink_to(there)
        self.release({**TWO, "nyxus-apps": ("2", ONE["nyxus-apps"][1] + ["opt/nyxus/new/file"], ["nyxus-tools"])})
        out = self.update()
        self.still_linked("opt/nyxus/new", there, {"file": "mine\n"})
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus/new is a link to ")
        self.assertEqual(self.have(), {**dict.fromkeys(TWO, "2"), "nyxus-apps": "1"})

    def test_a_failure_for_another_reason_leaves_nothing_out(self):
        self.everything()
        self.release(TWO)
        next((self.t / "channel").glob("arch-thing-*")).unlink()
        out = self.update(rc=1)
        self.assertNotIn("LEFT OUT", out)
        self.assertEqual(self.have(), dict.fromkeys(ONE, "1"))

    def test_a_computer_without_links_runs_what_it_ran_before(self):
        self.everything()
        (self.root / "opt/nyxus/app.py").unlink()                   # a link to a FILE is replaced, its target is not touched
        mine = self.put("srv/app.py")
        (self.root / "opt/nyxus/app.py").symlink_to(mine)
        pacman, calls = self.root / "usr/bin/pacman", self.t / "calls"
        pacman.rename(self.root / "usr/bin/pacman.real")
        pacman.write_text(SAVE_CALLS % (calls, self.root / "usr/bin/pacman.real"))
        pacman.chmod(0o755)
        self.release(TWO)
        self.assertNotIn("LEFT OUT", self.update())
        self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))
        self.assertEqual(mine.read_text(), "mine\n")
        ran = calls.read_text().splitlines()
        self.assertEqual(ran[0], "-Syu --needed --noconfirm --ignore " + ",".join(LOOK))
        self.assertEqual(ran[1], "-Qu")
        self.assertEqual(ran[2], "-Swdd --noconfirm " + " ".join(LOOK))


class Lists(unittest.TestCase):
    def test_who_needs_whom_is_what_the_packages_say(self):
        code = HELPER.read_text()
        scope = {}
        exec(re.search(r"(?ms)^ADOPTABLE = \(.*?^\)$", code).group(0) + "\n" + re.search(r"(?ms)^NEEDS = \{.*?^\}$", code).group(0), scope)
        real = {}
        for n in scope["ADOPTABLE"]:
            depends = re.search(r"(?ms)^depends=\((.*?)\)", (REPO / "packaging" / n / "PKGBUILD").read_text())
            need = [d for d in re.findall(r"[a-z0-9-]+", depends.group(1)) if d in scope["ADOPTABLE"]] if depends else []
            if need:
                real[n] = tuple(need)
        self.assertEqual(scope["NEEDS"], real)
        self.assertFalse(set(real) & {n for v in real.values() for n in v}, "a chain: needing() looks one step far")

    def test_a_change_of_these_files_makes_a_new_version(self):
        paths = re.search(r'\[nyxus-tools\]="([^"]*)"', RELEASE).group(1).split()
        for f in ("usr/local/bin/nyxus-snapshots-private", "usr/local/bin/nyxus-hibernate-hold",
                  "usr/share/libalpm/hooks/94-nyxus-hibernate-hold-before.hook", "usr/share/libalpm/hooks/95-nyxus-hibernate-hold.hook"):
            f = "iso-builder/profile/airootfs/" + f
            self.assertTrue((REPO / f).is_file(), f)
            self.assertTrue(any(f == p or f.startswith(p + "/") for p in paths), f)

    def test_the_image_has_the_licences_of_its_fonts(self):
        """PRP-0362: the lines of build-iso.sh themselves, on an empty image. The package writes the same bytes."""
        t = pathlib.Path(tempfile.mkdtemp(prefix="t0235-"))
        self.addCleanup(shutil.rmtree, t)
        bake = (REPO / "iso-builder/build-iso.sh").read_text()
        part = re.search(r"(?ms)^# Their licences ask for.*?^done$", bake)
        self.assertTrue(part, "the bake stages the licence texts")
        r = subprocess.run(["bash", "-euo", "pipefail", "-c", 'die() { echo "$*" >&2; exit 1; }\n' + part.group(0)],
                           env={"PATH": "/usr/bin", "REPO_ROOT": str(REPO), "STAGE": str(t / "image")}, capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        d = t / "image/airootfs/usr/share/licenses/nyxus-look"
        self.assertEqual(sorted(p.name for p in d.iterdir()), ["Apache-2.0-fonts.txt", "OFL-1.1-fonts.txt"])
        self.assertIn("Apache License", (d / "Apache-2.0-fonts.txt").read_text())
        ofl = (d / "OFL-1.1-fonts.txt").read_text()
        self.assertTrue("Orbitron" in ofl and "Caveat" in ofl and "SIL OPEN FONT LICENSE Version 1.1" in ofl)

    def test_the_readme_names_no_machine_and_no_tool(self):
        text = (REPO / "iso-builder/README.md").read_text()
        self.assertNotRegex(text, r"(?i)copilot|alienware")


FARM = ("usr/bin", "usr/lib", "usr/share", "usr/share/libalpm", "usr/share/polkit-1", "usr/share/licenses")
CONF = "[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\nDisableSandbox\nHookDir = /etc/pacman.d/hooks/\n[nyxus]\nServer = file:///channel\n"


@unittest.skipUnless(shutil.which("bwrap"), "needs bwrap")
class Box(unittest.TestCase):
    """A small computer: / is this folder, the programs in /usr/bin are links to this machine's, and pacman is real."""
    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0235-")).resolve()
        self.addCleanup(self.clean)
        for d in ("usr/local/bin", "usr/local/libexec", "opt", "etc/pacman.d/hooks", "var/lib/pacman/local", "var/cache/pacman/pkg", "var/log", "var/tmp", "home", "root", "channel", *FARM):
            (self.t / d).mkdir(parents=True, exist_ok=True)
        ours = {p.name for p in (REPO / "bin").iterdir()}           # this machine may have nyxus-tools itself: its programs are not in the box
        for d in FARM:
            for e in os.scandir("/" + d):
                if not (self.t / d / e.name).exists() and not e.name.startswith("nyxus") and not (d == "usr/bin" and e.name in ours):
                    (self.t / d / e.name).symlink_to("/host/%s/%s" % (d, e.name))
        for d in ("usr/share/libalpm/hooks", "usr/share/polkit-1/actions", "usr/lib/tmpfiles.d", "usr/lib/systemd"):
            (self.t / d).unlink()
            (self.t / d).mkdir()
        self.put("etc/passwd", "root:x:0:0::/root:/bin/bash\n")
        self.put("etc/group", "root:x:0:\nwheel:x:10:\n")
        self.put("etc/pacman.conf", CONF)
        self.day, self.held = 0, []

    def clean(self):
        subprocess.run(["chmod", "-R", "u+rwX", str(self.t)], check=True)
        shutil.rmtree(self.t)

    def put(self, path, text, mode=0o644):
        p = self.t / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(text if isinstance(text, bytes) else text.encode())
        p.chmod(mode)
        return p

    def release(self, packages):
        """{name: (version, {path: bytes, or a folder that is taken over whole}, .INSTALL)}"""
        d = self.t / "channel"
        shutil.rmtree(d)
        d.mkdir()
        for name, (ver, files, script) in packages.items():
            info = "pkgname = %s\npkgver = %s-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 1\narch = any\n" % (name, ver)
            with tarfile.open(d / ("%s-%s-1-any.pkg.tar" % (name, ver)), "w") as t:
                def add(path, data, mode=0o644):
                    i = tarfile.TarInfo(path)
                    i.size, i.mode = len(data), mode
                    t.addfile(i, io.BytesIO(data))
                add(".PKGINFO", info.encode())
                if script:
                    add(".INSTALL", script.encode())
                if isinstance(files, pathlib.Path):
                    for p in sorted(files.iterdir()):
                        t.add(p, p.name, filter=lambda i: i.replace(uid=0, gid=0, uname="root", gname="root", deep=False))
                    continue
                for folder in sorted({str(p) for f in files for p in pathlib.PurePath(f).parents} - {"."}):
                    i = tarfile.TarInfo(folder)
                    i.type, i.mode = tarfile.DIRTYPE, 0o755
                    t.addfile(i)
                for f, data in files.items():
                    add(f, data, 0o755)
        subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", *sorted(p.name for p in d.glob("*.pkg.tar"))], cwd=d, check=True, capture_output=True)
        self.day += 1
        for f in d.glob("nyxus.*.tar.gz"):
            os.utime(f, (self.day * 86400,) * 2)

    def run_in(self, *cmd, rc=0, snapshots=None):
        view = ["bwrap", "--unshare-all", "--uid", "0", "--gid", "0", "--die-with-parent", "--cap-add", "ALL", "--ro-bind", "/usr", "/host/usr",
                "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp"]
        for d in ("usr", "opt", "etc", "var", "home", "root", "channel"):
            view += ["--bind", self.t / d, "/" + d]
        for f in self.held:                                         # pacman cannot remove these, and goes on
            view += ["--bind", self.t / "held" / f, "/usr/lib/" + f]
        if snapshots:
            view += [snapshots, self.t / "snapshots", "/.snapshots"] if snapshots == "--bind" else ["--dir", "/.snapshots"]
        view += ["--clearenv", "--setenv", "HOME", "/root", "--setenv", "PATH", "/usr/local/bin:/usr/bin", "--setenv", "LANG", "C.UTF-8", "--chdir", "/"]
        r = subprocess.run([str(a) for a in [*view, *cmd]], stdin=subprocess.DEVNULL, capture_output=True, text=True)
        if rc is not None:                                          # None: cut off, any number
            self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return r.stdout + r.stderr

    def have(self):
        return {d.name.rsplit("-", 2)[0]: d.name.rsplit("-", 2)[1] for d in (self.t / "var/lib/pacman/local").iterdir() if d.is_dir()}

    def tree(self, *tops):
        return {str(p.relative_to(self.t)): os.readlink(p) if p.is_symlink() else p.read_bytes() for top in tops for p in (self.t / top).rglob("*") if p.is_symlink() or p.is_file()}


PIN = "opt/hyprland-0.56.2"


def program(*libs):
    """A program that needs these libraries: /usr/bin/true with other names in it."""
    data = pathlib.Path("/usr/bin/true").read_bytes()
    assert data.count(b"libc.so.6\0") == 1 and all(len(x) == 9 for x in libs) and len(libs) == 1
    return data.replace(b"libc.so.6\0", libs[0].encode() + b"\0")


class Pin(Box):
    """PRP-0424. The pin has two programs. One needs libm.so.6, which the pin brings; one needs libc.so.6, which it does
    not. The package "arch-libs" stands for the owner of both in /usr/lib: only its list is installed, not its files."""
    WHOLE = {PIN + "/bin/Hyprland": program("libm.so.6"), PIN + "/bin/hyprctl": program("libc.so.6"), PIN + "/lib/libm.so.6": b"the pin's own"}

    def channel(self, ver, libs, pin=WHOLE, other="1"):
        self.release({"arch-libs": (ver, {"usr/lib/" + n: b"x" for n in libs}, ""), "nyxus-hyprland056": (other, pin, "")})

    def setUp(self):
        super().setUp()
        shutil.copy(REPO / "bin/nyxus-update", self.t / "usr/local/bin")
        shutil.copy(REPO / "bin/nyxus-pin-check", self.t / "usr/local/bin")
        for f in ("nyxus-updater-helper", "nyxus-pacman-guard"):
            shutil.copy(REPO / "libexec" / f, self.t / "usr/local/libexec")
        shutil.copy(ROOTFS / "etc/pacman.d/hooks/00-nyxus-guard-upgrade.hook", self.t / "etc/pacman.d/hooks")
        self.channel("1", ("libc.so.6", "libm.so.6"))
        self.run_in("pacman", "-Sy", "--noconfirm", "--dbonly", "arch-libs")
        self.run_in("pacman", "-S", "--noconfirm", "nyxus-hyprland056")
        # the libraries of this machine have to stay when the list of arch-libs changes: the programs in the box need them
        self.held = ["libc.so.6", "libm.so.6"]
        for f in self.held:
            (self.t / "usr/lib" / f).unlink()
            self.put("usr/lib/" + f, "")
            self.put("held/" + f, pathlib.Path("/usr/lib", f).read_bytes(), 0o755)
        (self.t / "etc/pacman.conf").write_text(CONF.replace("[nyxus]", "NoExtract = usr/lib/libc.so.6 usr/lib/libm.so.6\n[nyxus]"))

    def cut(self):
        """The power went while pacman unpacked it: the programs are there, the library and the entry's text are not."""
        (self.t / PIN / "lib/libm.so.6").unlink()
        for f in ("desc", "files"):
            (self.t / "var/lib/pacman/local/nyxus-hyprland056-1-1" / f).unlink()

    def update(self, *more, rc=0):
        return self.run_in("nyxus-update", "--yes", "--no-snapshot", "--no-verify", *more, rc=rc)

    def whole(self):
        self.assertTrue((self.t / PIN / "lib/libm.so.6").is_file())
        self.assertEqual(self.run_in("pacman", "-Qkq", "nyxus-hyprland056"), "")

    def test_a_pin_that_was_cut_off_is_repaired(self):
        self.cut()
        out = self.update()
        self.whole()
        self.assertIn("The pinned Hyprland was cut off while it was being installed: this update installs it again", out)

    def test_also_when_the_update_takes_a_library_that_only_the_pin_brings(self):
        """Half of the pin looks as if it used the system's libm.so.6, which this update removes. The whole one does not."""
        self.cut()
        self.channel("2", ("libc.so.6",))
        self.update()
        self.whole()
        self.assertEqual(self.have(), {"arch-libs": "2", "nyxus-hyprland056": "1"})

    def test_also_when_its_entry_was_set_aside_already(self):
        self.cut()
        self.channel("2", ("libc.so.6",))
        aside = self.t / "var/lib/nyxus/half-installed"
        aside.mkdir(parents=True)
        (self.t / "var/lib/pacman/local/nyxus-hyprland056-1-1").rename(aside / "nyxus-hyprland056-1-1.5")
        self.update()
        self.whole()
        self.assertEqual(self.have(), {"arch-libs": "2", "nyxus-hyprland056": "1"})

    def test_a_repair_that_would_leave_it_broken_is_stopped(self):
        self.cut()
        self.channel("2", ("libm.so.6",))                           # the pin does not bring libc.so.6
        before = self.tree("opt", "var/lib/pacman/local")
        out = self.update(rc=3)
        self.assertRegex(out, r"WILL DISAPPEAR: libc\.so\.6 .*needed by /opt/hyprland-0\.56\.2:bin/hyprctl")
        self.assertIn("Nothing was changed", out)
        self.assertEqual(self.tree("opt", "var/lib/pacman/local"), before)
        self.update("--ignore-pin")                                 # the way around it is still there
        self.whole()

    def test_a_pin_that_is_whole_is_guarded_as_before(self):
        self.channel("2", ("libm.so.6",), other="2")
        before = self.tree("opt", "var/lib/pacman/local")
        out = self.update(rc=3)
        self.assertIn("Update stopped: it would break the Hyprland pin", out)
        self.assertEqual(self.tree("opt", "var/lib/pacman/local"), before)
        out = self.run_in("python3", "-I", "/usr/local/libexec/nyxus-updater-helper", "upgrade", "--noconfirm", rc=1)
        self.assertIn("this upgrade would break the pinned Hyprland", out)      # and in pacman itself
        self.assertEqual(self.tree("opt", "var/lib/pacman/local"), before)

    def test_a_missing_library_of_a_whole_pin_still_stops_it(self):
        (self.t / PIN / "lib/libm.so.6").unlink()                   # lost, but the package is not half installed
        self.channel("2", ("libc.so.6",))
        self.assertIn("Update stopped", self.update(rc=3))

    def test_a_pin_in_a_home_folder_is_still_looked_at(self):
        self.put("etc/passwd", "root:x:0:0::/root:/bin/bash\nann:x:1000:1000::/home/ann:/bin/bash\n")
        self.put("home/ann/.local/opt/hyprland-0.56.2/bin/Hyprland", program("libm.so.6"), 0o755)
        self.cut()
        self.channel("2", ("libc.so.6",))
        self.assertRegex(self.update(rc=3), r"WILL DISAPPEAR: libm\.so\.6 .*needed by /home/ann/")


FSTAB = ("# /.snapshots is where restore points are\nUUID=aaaa / btrfs subvol=/@,noatime 0 0\n"
         "UUID=aaaa /.snapshots    btrfs   subvol=/@snapshots,noatime,compress=zstd 0 0\ntmpfs /tmp tmpfs defaults 0 0\n")
CLOSED = FSTAB.replace("noatime,compress=zstd", "noatime,compress=zstd,nosuid,nodev")


class OldComputer(Box):
    """PRP-0331. nyxus-tools as packaging/ makes it, installed by pacman with its install script."""
    def setUp(self):
        super().setUp()
        self.put("etc/fstab", FSTAB)
        (self.t / "snapshots/1/snapshot").mkdir(parents=True)
        (self.t / "snapshots").chmod(0o755)
        made = self.t / "made"
        (self.t / "src").mkdir()
        (self.t / "src/nyxus").symlink_to(REPO)
        subprocess.run(["bash", "-euo", "pipefail", "-c", 'umask 022; source "${startdir}/nyxus-tools/PKGBUILD"; package'], check=True,
                       env={"PATH": "/usr/bin", "startdir": str(REPO / "packaging"), "srcdir": str(self.t / "src"), "pkgdir": str(made)})
        self.made = made
        self.tools("1")

    def tools(self, ver, *others):
        self.release({"nyxus-tools": (ver, self.made, (REPO / "packaging/nyxus-tools/nyxus-tools.install").read_text()),
                      **{n: (ver, {"opt/nyxus/" + n: b"x"}, "") for n in others}})

    def install(self, *more, snapshots="--bind"):
        return self.run_in("pacman", "-Sy", "--noconfirm", *more, "nyxus-tools", snapshots=snapshots)

    def mode(self):
        return (self.t / "snapshots").stat().st_mode & 0o7777

    def test_an_old_computer_gets_all_of_it_once(self):
        out = self.install()
        self.assertEqual((self.t / "etc/fstab").read_text(), CLOSED)
        self.assertEqual(self.mode(), 0o750)
        self.assertNotIn("error", out)
        kept = [p for p in (self.t / "etc").glob("fstab.*")]
        self.assertEqual([p.read_text() for p in kept], [FSTAB])
        hooks = sorted(p.name for p in (self.t / "usr/share/libalpm/hooks").glob("*hibernate-hold*"))
        self.assertEqual(hooks, ["94-nyxus-hibernate-hold-before.hook", "95-nyxus-hibernate-hold.hook"])
        for n in ("nyxus-snapshots-private", "nyxus-hibernate-hold", "nyxus-hibernate"):
            self.assertTrue(os.access(self.t / "usr/bin" / n, os.X_OK), n)
            self.assertEqual(os.readlink(self.t / "usr/local/bin" / n), "/usr/bin/" + n)
        (self.t / "snapshots").chmod(0o755)                         # somebody's own choice later
        (self.t / "etc/fstab").write_text(FSTAB)
        self.tools("2")
        self.install()
        self.assertEqual((self.have()["nyxus-tools"], self.mode(), (self.t / "etc/fstab").read_text()), ("2", 0o755, FSTAB))

    def test_a_kernel_update_starts_the_hold(self):
        self.install()
        self.release({"linux": ("1", {"usr/lib/modules/1-arch/vmlinuz": b"x"}, "")})
        (self.t / "usr/lib/modules").unlink()
        out = self.run_in("pacman", "-Sy", "--noconfirm", "linux")
        for line in ("No hibernating while the kernel is being replaced...", "Hibernate waits for a restart after a kernel change..."):
            self.assertEqual(out.count(line), 1, out)

    def test_hooks_of_an_early_image_in_etc_do_not_run_a_second_time(self):
        """They were in /etc/pacman.d/hooks there. pacman runs one hook of a name, and the one in /etc wins."""
        names = ["94-nyxus-hibernate-hold-before.hook", "95-nyxus-hibernate-hold.hook"]
        for n in names:
            text = (ROOTFS / "usr/share/libalpm/hooks" / n).read_text()
            self.put("etc/pacman.d/hooks/" + n, re.sub(r"(?m)^Description = ", "Description = OLD ", text))
        self.install()
        self.assertTrue(all((self.t / d / n).is_file() for d in ("etc/pacman.d/hooks", "usr/share/libalpm/hooks") for n in names))
        (self.t / "usr/lib/modules").unlink()
        self.release({"linux": ("1", {"usr/lib/modules/1-arch/vmlinuz": b"x"}, "")})
        out = self.run_in("pacman", "-Sy", "--noconfirm", "linux")
        for line in ("No hibernating while the kernel is being replaced...", "Hibernate waits for a restart after a kernel change..."):
            self.assertEqual((out.count(line), out.count("OLD " + line)), (1, 1), out)

    def test_nothing_happens_without_restore_points(self):
        for how in (None, "--dir"):                                 # no folder; a folder where the volume is not mounted
            with self.subTest(how):
                out = self.install(snapshots=how)
                self.assertEqual((self.t / "etc/fstab").read_text(), FSTAB)
                self.assertNotIn("restore points", out)
                self.assertNotIn("error", out)
                self.assertFalse((self.t / "var/lib/nyxus/snapshots-private-done").exists())
        self.install()                                              # they come later: then it is done
        self.assertEqual((self.mode(), (self.t / "etc/fstab").read_text()), (0o750, CLOSED))

    def test_no_line_in_fstab(self):
        """snapper's own folder, not mounted by itself."""
        text = "UUID=aaaa / btrfs subvol=/@,noatime 0 0\n"
        self.put("etc/fstab", text)
        self.install()
        self.assertEqual((self.mode(), (self.t / "etc/fstab").read_text()), (0o750, text))
        self.assertEqual(list((self.t / "etc").glob("fstab.*")), [])

    def test_a_line_that_is_not_understood_is_left_alone(self):
        line = FSTAB.splitlines()[2]
        for what, bad in (("two lines", line + "\n" + line), ("no fields", "UUID=aaaa /.snapshots btrfs"), ("too many", line + " 0 0"),
                          ("letters", line[:-1] + "x"), ("quotes", line.replace("noatime", 'context="a,b"')), ("suid", line.replace("noatime", "suid")),
                          ("a hole", line.replace(",noatime", ",,noatime")), ("CRLF", line + "\r")):
            with self.subTest(what):
                text = FSTAB.replace(line, bad)
                self.put("etc/fstab", text)
                (self.t / "snapshots").chmod(0o755)
                out = self.install()                                # pacman's own exit code stays 0
                self.assertEqual((self.t / "etc/fstab").read_bytes(), text.encode())
                self.assertEqual(list((self.t / "etc").glob("fstab.*")), [])
                self.assertEqual(self.mode(), 0o750)                # the folder is closed all the same
                self.assertRegex(out, r"its line for /\.snapshots was not understood: \w")
                self.assertFalse((self.t / "var/lib/nyxus/snapshots-private-done").exists())
        (self.t / "etc/fstab").unlink()
        self.put("etc/real-fstab", FSTAB)
        (self.t / "etc/fstab").symlink_to("real-fstab")
        self.install()
        self.assertEqual((os.readlink(self.t / "etc/fstab"), (self.t / "etc/real-fstab").read_text()), ("real-fstab", FSTAB))

    def test_the_first_update_of_a_new_image(self):
        """The image has these files without a package. Its first update takes them over, and nothing is there twice."""
        bake = (REPO / "iso-builder/build-iso.sh").read_text()
        for src, dst in ((ROOTFS / "usr/local/bin", "usr/local/bin"), (REPO / "bin", "usr/local/bin"), (REPO / "libexec", "usr/local/libexec"),
                         (ROOTFS / "usr/share/libalpm/hooks", "usr/share/libalpm/hooks"), (ROOTFS / "etc/pacman.d/hooks", "etc/pacman.d/hooks")):
            for p in src.iterdir():
                if p.is_file() and not p.name.startswith("00-"):
                    shutil.copy(p, self.t / dst)
        self.assertIn('find "${REPO_ROOT}/bin" -maxdepth 1 -type f', bake)
        rest = re.search(r"(?m)^NYXUS_PKGS=\((.*)\)$", UPDATER.read_text()).group(1).replace("nyxus-tools ", "").split()
        self.tools("1", *rest)
        self.put("etc/fstab", CLOSED)                               # its installer has done it
        out = self.run_in("nyxus-update", "--yes", "--no-snapshot", "--no-verify", "--ignore-pin", snapshots="--bind")
        self.assertEqual(self.have(), dict.fromkeys(["nyxus-tools", *rest], "1"), out)
        self.assertNotIn("exists in filesystem", out)
        self.assertEqual((self.t / "etc/fstab").read_text(), CLOSED)
        self.assertEqual(list((self.t / "etc").glob("fstab.*")), [])
        for name in ("94-nyxus-hibernate-hold-before.hook", "95-nyxus-hibernate-hold.hook", "nyxus-snapshots-private", "nyxus-hibernate-hold"):
            real = [str(p.relative_to(self.t)) for d in ("usr", "etc") for p in (self.t / d).rglob(name) if not p.is_symlink()]
            self.assertEqual(real, ["usr/share/libalpm/hooks/" + name if name.endswith(".hook") else "usr/bin/" + name])
            self.assertIn("nyxus-tools", self.run_in("pacman", "-Qqo", "/" + real[0]))


if __name__ == "__main__":
    run_file()
