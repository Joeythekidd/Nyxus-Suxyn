#!/usr/bin/env python3
"""T-0138 (VER-0327 points 1 and 2): whatever state a computer is in, an update goes through or says what is wrong.

    python3 tests/test_t0138_updater.py

Runs libexec/nyxus-updater-helper with the real pacman, as the pretend root of `unshare -r`, in a throw-away folder with
a package database of its own and a small channel: packages with the real names and two or three files each, and one
"arch-thing" that stands for Arch's security updates. Nothing on this machine is installed or changed.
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
import time
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0138_look_packages import IMAGES, REPO, run_file  # noqa: E402

HELPER = REPO / "libexec/nyxus-updater-helper"
UPDATER = REPO / "bin/nyxus-update"
WALLS, ICONS, KITTY = "usr/share/backgrounds/nyxus", "usr/share/icons/NYXUS-Dark", "etc/skel/.config/kitty"
# One release: package -> (version, files, depends)
ONE = {
    "arch-thing": ("1", ["usr/lib/arch-thing"], []),
    "nyxus-tools": ("1", ["usr/bin/nyxus-thing", "usr/local/bin/nyxus-greeter", "usr/local/bin/nyxus-update", "usr/local/libexec/nyxus-updater-helper"], []),
    "nyxus-apps": ("1", ["opt/nyxus/app.py", "opt/nyxus/data/one"], ["nyxus-tools"]),
    "nyxus-wallpapers": ("1", [WALLS + "/a.png"], []),
    "nyxus-look": ("1", [ICONS + "/index.theme"], []),
    "nyxus-desktop-defaults": ("1", [KITTY + "/kitty.conf", "etc/xdg/mimeapps.list"], ["nyxus-tools"]),
}
TWO = {n: ("2", files + [os.path.dirname(files[0]) + "/nyxus-two-" + n], dep) for n, (_, files, dep) in ONE.items()}
LOOK = ("nyxus-wallpapers", "nyxus-look", "nyxus-desktop-defaults")

# pacman on the throw-away root. The helper names patterns from /, which pacman wants with the root in front.
PACMAN = """#!/bin/bash
r=%(root)s; a=()
while (( $# )); do
  if [[ "$1" == --overwrite ]]; then
    if [[ "$2" == '!'* ]]; then a+=(--overwrite "!$r${2#!}"); else a+=(--overwrite "$r$2"); fi; shift
  else a+=("$1"); fi; shift
done
exec /usr/bin/pacman --config "$r/pacman.conf" -r "$r" --dbpath "$r/var/lib/pacman" --cachedir "$r/cache" --hookdir "$r/hooks" --gpgdir "$r/gnupg" --logfile "$r/log" "${a[@]}"
"""


# The pretend root, in a process list of its own: the helper looks for a running pacman, and must not find this machine's.
ALONE = ["unshare", "-rpf", "--mount-proc", "--kill-child"]

class Computer(unittest.TestCase):
    """The throw-away folder, its channel, and what is run in it. test_t0138_power_cut.py uses it, too."""

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-")).resolve()
        self.addCleanup(shutil.rmtree, self.t)
        self.root = self.t / "root"
        for d in ("usr/bin", "var/lib/pacman/local", "var/tmp", "cache", "hooks", "gnupg"):
            (self.root / d).mkdir(parents=True)
        (self.root / "pacman.conf").write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\nDisableSandbox\n"
                                               "[nyxus]\nServer = file://%s/channel\n" % self.t)
        (self.root / "usr/bin/pacman").write_text(PACMAN % {"root": self.root})
        (self.root / "usr/bin/pacman").chmod(0o755)
        self.release(ONE)

    def release(self, packages, big=None):
        """The channel holds these, and nothing else."""
        d = self.t / "channel"
        shutil.rmtree(d, ignore_errors=True)
        d.mkdir()
        for name, (ver, files, depends) in packages.items():
            info = "pkgname = %s\npkgver = %s-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 1\narch = any\n" % (name, ver)
            info += "".join("depend = %s\n" % x for x in depends)
            with tarfile.open(d / ("%s-%s-1-any.pkg.tar" % (name, ver)), "w") as t:
                self.add(t, ".PKGINFO", info)
                if name == big:
                    self.add(t, "usr/big", "x" * (4 << 20))
                for folder in sorted({str(p) for f in files for p in pathlib.PurePath(f).parents} - {"."}):
                    i = tarfile.TarInfo(folder)
                    i.type, i.mode = tarfile.DIRTYPE, 0o755
                    t.addfile(i)
                for f in files:
                    self.add(t, f, "%s %s\n" % (name, ver))
        subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", *sorted(p.name for p in d.glob("*.pkg.tar"))], cwd=d, check=True, capture_output=True)
        # pacman compares times in whole seconds, and two releases in one test are closer than that
        self.day = getattr(self, "day", 0) + 1
        os.utime(d / "nyxus.db.tar.gz", (self.day * 86400,) * 2)

    @staticmethod
    def add(t, name, text):
        i = tarfile.TarInfo(name)
        i.size = len(text)
        t.addfile(i, io.BytesIO(text.encode()))

    def update(self, *adopt, rc=0, helper=HELPER, extra=(), beside=()):
        r = subprocess.run([*ALONE, *beside, sys.executable, "-I", str(helper), "upgrade", "--noconfirm", *extra, *(a for n in adopt for a in ("--adopt", n))],
                           env={"PATH": "/usr/bin", "LANG": "C.UTF-8", "NYXUS_HELPER_TEST_ROOT": str(self.root)}, capture_output=True, text=True)
        self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return (r.stdout + r.stderr).replace(str(self.root), "")

    def have(self):
        """{package: version}, in the short form 1 for 1-1"""
        return {d.name.rsplit("-", 2)[0]: d.name.rsplit("-", 2)[1] for d in (self.root / "var/lib/pacman/local").iterdir() if d.is_dir()}

    def put(self, path, text="mine\n"):
        p = self.root / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        return p

    def move_and_link(self, path):
        """What a person does whose disk is full: the folder goes somewhere else, a link takes its place."""
        there = self.t / "other-disk" / pathlib.Path(path).name
        there.parent.mkdir(exist_ok=True)
        (self.root / path).rename(there)
        (self.root / path).symlink_to(there)
        return there

    def still_linked(self, path, there, text):
        self.assertTrue((self.root / path).is_symlink(), path)
        self.assertEqual({p.name: p.read_text() for p in there.iterdir()}, text)

    def image(self):
        """The first update is through: Arch's package and nyxus-tools are in, the look is still loose files."""
        for n in LOOK:
            for f in ONE[n][1]:
                self.put(f, "image\n")
        self.update("nyxus-tools", "nyxus-apps")
        subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-S", "--noconfirm", "arch-thing"], check=True, capture_output=True)

    def cut_off(self, name):
        """What is left then: files, and an entry without its description and list. Nobody owns the files."""
        for d in (self.root / "var/lib/pacman/local").glob(name + "-[0-9]*"):
            for f in ("desc", "files"):
                (d / f).unlink()

    def finish(self, rc=0, beside=(), helper=HELPER, **env):
        try:
            r = subprocess.run([*ALONE, *beside, sys.executable, "-I", str(helper), "finish"], capture_output=True, text=True, timeout=40,
                               env={"PATH": "/usr/bin", "NYXUS_HELPER_TEST_ROOT": str(self.root), **env})
        except subprocess.TimeoutExpired:
            self.fail("the login screen would still be waiting")
        self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return r.stdout + r.stderr

    def old_lock(self):
        """What a pacman leaves behind when the computer goes off, seen after the next start."""
        lock = self.root / "var/lib/pacman/db.lck"
        lock.touch()
        os.utime(lock, (time.time() - time.clock_gettime(time.CLOCK_BOOTTIME) - 60,) * 2)
        return lock


class Updates(Computer):
    # ── a computer with nothing special ──────────────────────────────────────────────────────────────────

    def test_the_look_is_adopted_and_later_updated(self):
        self.image()
        self.assertNotIn("LEFT OUT", self.update(*LOOK))
        self.assertEqual(self.have(), dict.fromkeys(ONE, "1"))
        self.assertEqual((self.root / WALLS / "a.png").read_text(), "nyxus-wallpapers 1\n")
        self.release(TWO)
        self.assertNotIn("LEFT OUT", self.update())
        self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))
        self.update()

    # ── a folder that was moved and linked ───────────────────────────────────────────────────────────────

    def test_a_linked_folder_leaves_out_one_package_and_nothing_else(self):
        for path, name in ((WALLS, "nyxus-wallpapers"), (ICONS, "nyxus-look"), (KITTY, "nyxus-desktop-defaults")):
            with self.subTest(path):
                self.setUp()
                self.image()
                there = self.move_and_link(path)
                before = {p.name: p.read_text() for p in there.iterdir()}
                self.release({**ONE, "arch-thing": TWO["arch-thing"]})
                out = self.update(*LOOK)
                self.assertRegex(out, r"%s is LEFT OUT of this update.*\n.*/%s is a link to " % (name, re.escape(path)))
                self.assertEqual(self.have(), {**{n: "1" for n in ONE if n != name}, "arch-thing": "2"})
                self.still_linked(path, there, before)
                # The person puts the folder back: the next update brings the package.
                (self.root / path).unlink()
                there.rename(self.root / path)
                self.assertNotIn("LEFT OUT", self.update(name))
                self.assertEqual(self.have()[name], "1")

    def test_a_folder_linked_after_the_package_came(self):
        """pacman itself would empty the folder and put a real one in place of the link when a new version comes."""
        self.image()
        self.update(*LOOK)
        there = self.move_and_link(WALLS)
        self.release(TWO)
        out = self.update()
        self.assertIn("nyxus-wallpapers is LEFT OUT", out)
        self.assertEqual(self.have(), {**dict.fromkeys(ONE, "2"), "nyxus-wallpapers": "1"})
        self.still_linked(WALLS, there, {"a.png": "nyxus-wallpapers 1\n"})

    def test_a_link_inside_a_folder_of_a_package_everything_needs(self):
        self.put("opt/nyxus/data/one", "image\n")
        there = self.move_and_link("opt/nyxus/data")
        out = self.update("nyxus-tools", "nyxus-apps", rc=1)
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus/data is a link to ")
        self.assertEqual(set(self.have()), {"nyxus-tools"})          # the other one came
        self.still_linked("opt/nyxus/data", there, {"one": "image\n"})

    def test_a_desktop_of_ones_own_in_the_place_of_ours(self):
        """/etc/xdg/quickshell: our link is taken over again after a cut-off install, anybody else's is not."""
        self.release({**ONE, "nyxus-shell": ("1", ["etc/xdg/quickshell"], ["nyxus-tools"])})
        link = self.root / "etc/xdg/quickshell"
        link.parent.mkdir(parents=True)
        link.symlink_to("/srv/my-desktop")
        out = self.update("nyxus-tools", "nyxus-shell", rc=1)
        self.assertRegex(out, r"nyxus-shell is LEFT OUT.*\n.*/etc/xdg/quickshell is there already and is not the one")
        self.assertEqual((os.readlink(link), set(self.have())), ("/srv/my-desktop", {"nyxus-tools"}))
        link.unlink()
        link.symlink_to("/usr/share/nyxus/quickshell")
        self.update("nyxus-shell")
        self.assertIn("nyxus-shell", self.have())

    # ── other things in the way ──────────────────────────────────────────────────────────────────────────

    def test_a_file_of_another_package_is_never_taken(self):
        self.release({**ONE, "other": ("1", [WALLS + "/a.png", "opt/nyxus/app.py"], [])})
        subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Sy", "--noconfirm", "other"], check=True, capture_output=True)
        out = self.update("nyxus-tools", "nyxus-apps", rc=1)
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus/app.py belongs to the package other")
        out = self.update(*LOOK)
        self.assertRegex(out, r"nyxus-wallpapers is LEFT OUT.*\n.*/a.png belongs to the package other")
        self.assertEqual((self.root / WALLS / "a.png").read_text(), "other 1\n")
        self.assertEqual(set(self.have()), set(ONE) - {"arch-thing", "nyxus-apps", "nyxus-wallpapers"} | {"other"})

    def test_a_folder_where_a_file_goes_and_a_picture_that_does_not_come(self):
        self.image()
        (self.root / "etc/xdg/mimeapps.list").unlink()
        (self.root / "etc/xdg/mimeapps.list").mkdir()
        self.release({**ONE, "arch-thing": TWO["arch-thing"]})
        next((self.t / "channel").glob("nyxus-wallpapers-*")).unlink()
        out = self.update(*LOOK)
        self.assertRegex(out, r"nyxus-wallpapers is LEFT OUT.*\n.*could not be downloaded")
        self.assertRegex(out, r"nyxus-desktop-defaults is LEFT OUT.*\n.*/mimeapps.list is a folder here")
        self.assertEqual(self.have(), {"arch-thing": "2", "nyxus-tools": "1", "nyxus-apps": "1", "nyxus-look": "1"})

    def test_a_file_that_moves_between_our_packages(self):
        self.image()
        self.update(*LOOK)
        self.release({**TWO, "nyxus-look": ("2", ["usr/share/icons/NYXUS-Dark/new"], []),
                      "nyxus-tools": ("2", TWO["nyxus-tools"][1] + ONE["nyxus-look"][1], [])})
        self.update()
        self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))
        self.assertEqual((self.root / ICONS / "index.theme").read_text(), "nyxus-tools 2\n")

    def test_what_the_person_holds_back_stays_back(self):
        self.image()
        self.update(*LOOK)
        self.release(TWO)
        self.update(extra=("--ignore", "nyxus-look"))
        self.assertEqual(self.have(), {**dict.fromkeys(ONE, "2"), "nyxus-look": "1"})

    # ── the computer went off while pacman unpacked ──────────────────────────────────────────────────────

    def test_a_package_that_was_cut_off_is_installed_again(self):
        self.image()
        self.update(*LOOK)
        for release in (ONE, TWO):                                    # the same version, and a new one
            for name in ("nyxus-tools", "nyxus-wallpapers"):
                with self.subTest(name + " " + release[name][0]):
                    self.cut_off(name)
                    self.release(release)
                    out = self.update()
                    self.assertIn(name + " was cut off while it was being installed", out)
                    self.assertEqual(self.have(), {n: release[n][0] for n in ONE}, out)
                    r = subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Qkq"], capture_output=True, text=True)
                    self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))

    def test_the_entry_stays_until_everything_is_downloaded(self):
        """A try that fails changes nothing, however often; the next one that can, goes through."""
        self.image()
        self.update(*LOOK)
        self.release({**TWO, "nyxus-media": ("2", ["opt/nyxus/media/player"], [])})
        names = ("nyxus-tools", "nyxus-look")
        for n in names:
            self.cut_off(n)
        db, channel, away = self.root / "var/lib/pacman/local", self.t / "channel", self.t / "away"
        before = sorted(str(p.relative_to(db)) for p in db.rglob("*"))
        one = next(channel.glob("arch-thing-*"))
        for path in (channel, channel, one):                          # no network, twice; then it goes away in the middle
            path.rename(away)
            out = self.update(rc=1)
            away.rename(path)
            self.assertNotIn("installing it again", out)
            self.assertEqual(sorted(str(p.relative_to(db)) for p in db.rglob("*")), before)
        state = self.root / "var/lib/nyxus"
        for name, age in (("update-list-old", 2), ("update-list-new", 0)):       # an update that was cut off left its copy
            self.put("var/lib/nyxus/%s/local/x" % name)
            os.utime(state / name, (time.time() - age * 86400,) * 2)
        self.update()
        self.assertEqual(self.have(), dict.fromkeys(ONE, "2"))
        self.assertEqual(sorted(p.name for p in state.iterdir()), ["half-installed", "update-list-new"])
        self.assertEqual(os.listdir(state / "half-installed"), [])

    def test_the_entry_goes_back_when_the_upgrade_fails(self):
        self.image()
        self.cut_off("nyxus-apps")
        (self.root / "opt/nyxus/data/one").unlink()
        there = self.move_and_link("opt/nyxus/data")
        out = self.update(rc=1)
        self.assertRegex(out, r"nyxus-apps is LEFT OUT.*\n.*/opt/nyxus/data is a link to ")
        self.assertEqual([p.name for p in (self.root / "var/lib/pacman/local").glob("nyxus-apps*/*")], [])
        self.assertIn("nyxus-apps", self.have())
        (self.root / "opt/nyxus/data").unlink()
        there.rename(self.root / "opt/nyxus/data")
        self.update()
        self.assertTrue((self.root / "var/lib/pacman/local/nyxus-apps-1-1/files").exists())

    def test_what_the_channel_does_not_have_is_left_alone(self):
        self.image()
        (self.root / "var/lib/pacman/local/nyxus-media-1-1").mkdir()
        self.release({**ONE, "arch-thing": TWO["arch-thing"]})
        self.assertIn("the update channel does not have it now", self.update())
        self.assertEqual((self.have()["arch-thing"], self.have()["nyxus-media"]), ("2", "1"))

    # ── at boot, before the login screen ─────────────────────────────────────────────────────────────────

    def test_a_cut_off_update_is_finished_without_a_network(self):
        for state in ("old files going", "between the two", "new files coming", "lock removed by hand"):
            with self.subTest(state):
                self.setUp()
                tools, db, lock = ONE["nyxus-tools"][1], self.root / "var/lib/pacman/local", self.root / "var/lib/pacman/db.lck"
                self.image()
                self.release(TWO)
                subprocess.run(["unshare", "-r", str(self.root / "usr/bin/pacman"), "-Syuw", "--noconfirm"], check=True, capture_output=True)
                shutil.rmtree(self.t / "channel")
                self.old_lock()
                for f in tools[2:] if state == "old files going" else tools:
                    (self.root / f).unlink()
                if state != "old files going":
                    shutil.rmtree(db / "nyxus-tools-1-1")
                if state in ("new files coming", "lock removed by hand"):
                    (db / "nyxus-tools-2-1").mkdir()
                    self.put(tools[0], "")
                if state == "lock removed by hand":
                    lock.unlink()
                self.assertIn("finishing nyxus-tools\n", self.finish())
                self.assertEqual((self.have(), lock.exists()), ({"arch-thing": "1", "nyxus-tools": "2", "nyxus-apps": "1"}, False))
                self.assertEqual({(self.root / f).read_text() for f in tools}, {"nyxus-tools 2\n"})
                self.assertEqual(self.finish(), "")

    def test_nothing_happens_at_boot_when_nothing_was_cut_off(self):
        self.image()
        (self.root / "usr/bin/pacman").write_text("#!/bin/bash\necho pacman ran >&2\nexit 1\n")
        self.assertEqual(self.finish(), "")
        self.assertIn("only", self.finish(rc=2, PKEXEC_UID="1000"))

    def test_nothing_is_lost_when_it_cannot_be_finished(self):
        self.image()
        self.cut_off("nyxus-tools")
        (self.root / "usr/local/bin/nyxus-greeter").unlink()
        self.release(TWO)
        shutil.rmtree(self.root / "cache")
        shutil.rmtree(self.t / "channel")
        self.finish(rc=1)
        self.assertIn("nyxus-tools", self.have())

    def test_nothing_is_moved_while_pacman_runs(self):
        self.image()
        self.cut_off("nyxus-tools")
        (self.root / "var/lib/pacman/db.lck").touch()
        self.assertIn("another program is installing software", self.update(rc=75))
        self.assertIn("nyxus-tools", self.have())


class AskingTheHelper(unittest.TestCase):
    """bin/nyxus-update asks for no name the helper beside it refuses. Its own functions, with made-up folders."""
    ALL = {"nyxus-keyring", "nyxus-tools", "nyxus-settings-defaults", "nyxus-apps", "nyxus-shell", "nyxus-wallpapers", "nyxus-look", "nyxus-desktop-defaults"}
    V1 = ALL - set(LOOK)

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        self.addCleanup(shutil.rmtree, self.t)
        for d in ("libexec", "spare", "db", "bin"):
            (self.t / d).mkdir()

    def ask(self, installed=(), channel=None, half=()):
        """(what it asks for, what it says has to wait, the helper it uses)"""
        for n in half:
            (self.t / "db" / (n + "-1.2-1")).mkdir(exist_ok=True)
        (self.t / "bin/pacman").write_text('#!/bin/bash\ncase "$1" in -Slq) printf "%%s\\n" %s ;; -Qq) [[ " %s " == *" $2 "* ]] ;; esac\n'
                                           % (" ".join(channel or ()), " ".join((*installed, *half))))
        (self.t / "bin/pacman").chmod(0o755)
        text = UPDATER.read_text()
        part = re.search(r"(?ms)^NYXUS_PKGS=.*?$", text).group(0) + "\n" + re.search(r"(?ms)^UPD_HELPER=.*?(?=^shell_mode\(\))", text).group(0)
        for a, b in (("/usr/local/libexec/", "libexec/"), ("/usr/lib/nyxus/", "spare/"), ("/var/lib/pacman/local", "db"), ("/var/lib/nyxus/", "state/"), ("/opt/hyprland-0.56.2", "no-pin")):
            self.assertIn(a, part)
            part = part.replace(a, "%s/%s" % (self.t, b))
        r = subprocess.run(["bash", "-uo", "pipefail", "-c", part + '\nadopt_list; echo --; waiting_list; echo --; echo "${UPD_HELPER}"'],
                           env={"PATH": "%s:/usr/bin" % (self.t / "bin")}, capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        asks, waits, helper = (x.split() for x in r.stdout.split("--\n"))
        self.assertEqual(len(asks), len(set(asks)))
        return set(asks), set(waits), pathlib.Path(helper[0]).parent.name

    def old_helper(self):
        r = subprocess.run(["git", "-C", str(REPO), "show", IMAGES["2026.12.20"] + ":libexec/nyxus-updater-helper"], capture_output=True)
        if r.returncode:
            self.skipTest("needs the commit history")
        (self.t / "libexec/nyxus-updater-helper").write_bytes(r.stdout)

    def test_the_helper_of_this_tree(self):
        shutil.copy(HELPER, self.t / "libexec")
        self.assertEqual(self.ask(), (self.ALL, set(), "libexec"))
        self.assertEqual(self.ask(installed=self.V1), (set(LOOK), set(), "libexec"))
        self.assertEqual(self.ask(installed=self.ALL), (set(), set(), "libexec"))
        self.assertEqual(self.ask(installed=self.V1, channel=["nyxus-look"]), ({"nyxus-look"}, set(), "libexec"))
        self.assertEqual(self.ask(installed=self.ALL, half=["nyxus-media"]), ({"nyxus-media"}, set(), "libexec"))

    def test_the_helper_of_the_images(self):
        """A newer copy of the updater in ~/.local/bin, or an install that stopped between the two files."""
        self.old_helper()
        self.assertEqual(self.ask(), (self.V1, set(LOOK), "libexec"))
        self.assertEqual(self.ask(installed=self.V1), (set(), set(LOOK), "libexec"))

    def test_an_install_that_stopped_between_the_two_files(self):
        self.old_helper()
        shutil.copy(HELPER, self.t / "spare")
        self.assertEqual(self.ask(half=["nyxus-tools"]), (self.ALL, set(), "spare"))
        # Whatever became of the entry since: the helper that cannot repair is never the one that is used.
        (self.t / "db/nyxus-tools-1.2-1").rmdir()
        self.assertEqual(self.ask(), (self.ALL, set(), "spare"))
        for text in ("", HELPER.read_text()[:-40]):                    # it was the file being written
            (self.t / "libexec/nyxus-updater-helper").write_text(text)
            self.assertEqual(self.ask()[2], "spare")
        (self.t / "libexec/nyxus-updater-helper").unlink()
        self.assertEqual(self.ask()[2], "spare")
        (self.t / "spare/repair").mkdir()
        (self.t / "spare/nyxus-updater-helper").rename(self.t / "spare/repair/nyxus-updater-helper")
        self.assertEqual(self.ask()[2], "repair")
        shutil.copy(HELPER, self.t / "libexec")
        self.assertEqual(self.ask()[2], "libexec")

    def test_no_helper_and_one_that_cannot_be_read(self):
        self.assertEqual(self.ask()[0], {"nyxus-keyring", "nyxus-tools"})
        (self.t / "libexec/nyxus-updater-helper").write_text("something else\n")
        self.assertEqual(self.ask()[0], self.V1)


class NewUpdater(unittest.TestCase):
    """nyxus-keyring brings the updater before nyxus-tools is touched, and before its own first file is there."""

    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0138-"))
        self.addCleanup(shutil.rmtree, self.t)
        for d in ("usr/local/bin", "usr/local/libexec", "cache", "db"):
            (self.t / d).mkdir(parents=True)
        self.pair = {self.t / "usr/local/bin/nyxus-update": UPDATER, self.t / "usr/local/libexec/nyxus-updater-helper": HELPER}
        for old in self.pair:
            old.write_text("old\n")
        (self.t / "bin").mkdir()
        (self.t / "bin/pacman-conf").write_text("#!/bin/bash\n[[ $1 == CacheDir ]] && printf '/nowhere/\\n/cache/\\n'\n")
        (self.t / "bin/pacman-conf").chmod(0o755)

    def script(self, version=""):
        r = subprocess.run(["bash", "-euc", 'source "$1"; _nyxus_new_updater "$2" "$3"', "_", str(REPO / "packaging/nyxus-keyring/nyxus-keyring.install"), version, str(self.t)],
                           env={"PATH": "%s:/usr/bin" % (self.t / "bin"), "TMPDIR": str(self.t / "db")}, capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr, os.listdir(self.t / "db")), (0, "", []))
        for p in self.pair:
            self.assertEqual([x.name for x in p.parent.iterdir()], [p.name] if p.exists() else [])
        return {p.read_bytes() == new.read_bytes() and os.access(p, os.X_OK) for p, new in self.pair.items() if p.exists()}

    def files(self, top):
        d = top / "usr/lib/nyxus/repair"
        d.mkdir(parents=True)
        for new in self.pair.values():
            shutil.copy(new, d)

    def test_from_the_package_file_before_anything_is_unpacked(self):
        self.assertEqual(self.script("7-1"), {False})                  # no such file: nothing happens
        self.files(self.t / "x")
        f = self.t / "cache/nyxus-keyring-7-1-any.pkg.tar.zst"
        subprocess.run(["bsdtar", "--zstd", "-cf", f, "-C", self.t / "x", "usr"], check=True)
        f.with_name(f.name + ".sig").write_text("a signature")
        self.assertEqual(self.script("8-1"), {False})
        self.assertEqual(self.script("7-1"), {True})

    def test_from_its_files(self):
        self.files(self.t)
        self.assertEqual(self.script(), {True})

    def test_not_over_a_whole_nyxus_tools_and_not_where_there_is_none(self):
        self.files(self.t)
        entry = self.t / "var/lib/pacman/local/nyxus-tools-1-1"
        entry.mkdir(parents=True)
        for n in ("desc", "files"):
            (entry / n).write_text("x\n")
        self.assertEqual(self.script(), {False})
        shutil.rmtree(entry)
        for p in self.pair:
            p.unlink()
        self.assertEqual(self.script(), set())

    def test_every_script_of_the_package_does_it(self):
        text = (REPO / "packaging/nyxus-keyring/nyxus-keyring.install").read_text()
        for f in ("pre_install", "pre_upgrade"):
            self.assertIn('\n%s() { _nyxus_new_updater "$1"; }\n' % f, text)
        self.assertIn("\npost_install() {\n  _nyxus_new_updater\n", text)
        self.assertIn("\npost_upgrade() { post_install; }\n", text)


if __name__ == "__main__":
    run_file()
