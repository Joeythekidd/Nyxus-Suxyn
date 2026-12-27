#!/usr/bin/env python3
"""T-0154 (PRP-0401): `nyxus-recover reinstall` names packages that exist, and brings the desktop back.

    python3 tests/test_t0154_recover_reinstall.py

It asked for nyxus-scripts, nyxus-theme and nyxus-system, which packaging/ never built, so pacman refused the whole
command. Here the real script runs with the real pacman, as the pretend root of a private view (bwrap) with a throw-away
/opt, /etc, /var and /home, against a small channel that holds one package for every folder in packaging/ and nothing
else. Nothing on this machine is installed or changed.
"""
import concurrent.futures
import gzip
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

REPO = pathlib.Path(__file__).resolve().parent.parent
RECOVER = pathlib.Path(os.environ.get("NYXUS_RECOVER_UNDER_TEST", REPO / "bin/nyxus-recover")).resolve()
HELPER = REPO / "libexec/nyxus-updater-helper"
BUILT = sorted(re.search(r"^pkgname=(\S+)", p.read_text(), re.M).group(1) for p in (REPO / "packaging").glob("*/PKGBUILD"))
RELEASED = re.search(r"^ALL_PKGS=\((.*?)\)", (REPO / "tools/nyxus-release").read_text(), re.M | re.S).group(1).split()
DESKTOP = ["nyxus-keyring", "nyxus-tools", "nyxus-settings-defaults", "nyxus-apps", "nyxus-shell"]
LOOK = ["nyxus-look", "nyxus-wallpapers", "nyxus-desktop-defaults"]
# in /opt, because a pretend root cannot write into the /usr of this machine
SHELL, TOOL, WALL = "opt/shell/shell.qml", "opt/tools/nyxus-thing", "opt/walls/a.png"
SKEL, KITTY = "etc/skel/.config/nyxus/sound.conf", "etc/skel/.config/kitty/kitty.conf"
FILES = {"nyxus-shell": [SHELL], "nyxus-tools": [TOOL], "nyxus-wallpapers": [WALL], "nyxus-settings-defaults": [SKEL], "nyxus-desktop-defaults": [KITTY]}
ONLINE, OFFLINE = "echo default via 192.0.2.1 dev eth0", ":"
UPDATER = """#!/bin/bash
echo "UPDATER $*"
[[ -z "${UPDATER_RC:-}" ]] || exit "${UPDATER_RC}"
rm -f /var/lib/pacman/db.lck
for d in /var/lib/pacman/local/nyxus-*/; do [[ -s "${d}files" ]] || rm -rf "${d}"; done
pacman -Sy >/dev/null
mapfile -t p < <(pacman -Slq nyxus | grep -E '^nyxus-(keyring|tools|settings-defaults|apps|shell|hyprland056|look|wallpapers|desktop-defaults)$')
pacman -S --needed --noconfirm --overwrite '*' "${p[@]}" >/dev/null
"""
CONF = "[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\nDisableSandbox\n"


def lists(text):
    """The package lists of the script: {array name: names}"""
    return {k: v.split() for k, v in re.findall(r"^\s*(?:local )?(\w*(?:PKGS|pkgs))=\(([^)$]+)\)", text, re.M)}


def strangers(text):
    """Every name the script would give pacman, or shows in its help, that packaging/ does not build and release."""
    names = {n for v in lists(text).values() for n in v}
    names |= set(re.findall(r"nyxus-[a-z0-9-]+", re.search(r"^#     reinstall .*?^#     doctor", text, re.M | re.S).group(0)))
    commands = {p.name for p in (REPO / "bin").iterdir()}
    return sorted(n for n in names if n not in BUILT or n not in RELEASED if n not in commands)


class Names(unittest.TestCase):
    def test_every_name_is_a_package_that_is_built_and_released(self):
        text = RECOVER.read_text()
        self.assertEqual(strangers(text), [])
        self.assertTrue(set(DESKTOP + LOOK) <= {n for v in lists(text).values() for n in v}, lists(text))

    def test_a_name_that_is_not_built_is_noticed(self):
        text = RECOVER.read_text()
        for name in ("nyxus-scripts", "nyxus-theme", "nyxus-system"):
            self.assertEqual(strangers(text.replace("nyxus-shell)", "nyxus-shell %s)" % name, 1)), [name])
            self.assertEqual(strangers(text.replace("nyxus-look nyxus-wallpapers", "nyxus-look %s" % name, 1)), [name])


@unittest.skipUnless(shutil.which("bwrap") and shutil.which("pacman") and shutil.which("repo-add"), "needs bwrap and pacman")
class Reinstall(unittest.TestCase):
    def setUp(self):
        self.t = pathlib.Path(tempfile.mkdtemp(prefix="t0154-")).resolve()
        self.addCleanup(self.clean)
        for d in ("local/libexec", "opt", "etc", "var/lib/pacman", "var/cache/pacman/pkg", "var/log", "home/tester/.config/nyxus", "root", "channel", "stub"):
            (self.t / d).mkdir(parents=True)
        self.put("etc/passwd", "root:x:0:0::/root:/bin/bash\ntester:x:1000:1000::/home/tester:/bin/bash\n")
        self.put("etc/group", "root:x:0:\ntester:x:1000:\n")
        self.put("home/tester/.config/nyxus/settings.json", '{"look_set": "ice"}\n')
        self.put("stub/nyxus-verify-installed", "#!/bin/sh\necho self-check\n", 0o755)
        # does what the real one does with files that have no whole package, in short
        self.put("stub/nyxus-update", UPDATER, 0o755)
        for name in ("quickshell", "Hyprland"):
            self.put("local/bin/" + name, "a program\n", 0o755)
        self.helper = HELPER
        self.net(ONLINE)
        self.server("file:///channel")
        self.release()

    def clean(self):
        subprocess.run(["chmod", "-R", "u+rwX", str(self.t)], check=True)
        shutil.rmtree(self.t)

    def put(self, path, text, mode=0o644):
        p = self.t / path
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text)
        p.chmod(mode)

    def net(self, answer):
        self.put("stub/ip", "#!/bin/sh\n%s\n" % answer, 0o755)

    def server(self, url):
        self.put("etc/pacman.conf", CONF + "[nyxus]\nServer = %s\n" % url)

    def release(self, ver="1", names=BUILT, **other):
        """The channel holds one package for every folder in packaging/ (or only these), and nothing else."""
        d = self.t / "channel"
        for old in d.iterdir():
            old.unlink()
        for name in names:
            v = other.get(name.replace("-", "_"), ver)
            files = FILES.get(name, ["opt/%s/file" % name])
            info = "pkgname = %s\npkgver = %s-1\npkgdesc = x\nbuilddate = 1\npackager = x\nsize = 1\narch = any\n" % (name, v)
            info += "".join("backup = %s\n" % f for f in files if f.startswith("etc/"))
            with tarfile.open(d / ("%s-%s-1-any.pkg.tar" % (name, v)), "w") as t:
                for f, text in [(".PKGINFO", info)] + [(f, "%s %s\n" % (name, v)) for f in files]:
                    for folder in [str(p) for p in reversed(pathlib.PurePath(f).parents)][1:]:
                        i = tarfile.TarInfo(folder)
                        i.type, i.mode = tarfile.DIRTYPE, 0o755
                        t.addfile(i)
                    i = tarfile.TarInfo(f)
                    i.size = len(text)
                    t.addfile(i, io.BytesIO(text.encode()))
        subprocess.run(["repo-add", "-q", "nyxus.db.tar.gz", *sorted(p.name for p in d.glob("*.pkg.tar"))], cwd=d, check=True, capture_output=True)

    def box(self, *cmd, env=(), rc=0):
        """As the pretend root, without a network. /usr is this machine's, and cannot be written."""
        view = ["bwrap", "--unshare-all", "--uid", "0", "--gid", "0", "--die-with-parent", "--cap-add", "ALL",
                "--ro-bind", "/usr", "/usr",
                "--symlink", "usr/bin", "/bin", "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib", "/lib64", "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
                "--tmpfs", "/usr/share/libalpm/hooks",          # this machine's hooks (snapshots, caches) are not the subject
                "--bind", self.t / "local", "/usr/local"]
        if self.helper:
            view += ["--ro-bind", self.helper, "/usr/local/libexec/nyxus-updater-helper"]
        for d in ("opt", "etc", "var", "home", "root", "channel", "stub"):
            view += ["--bind", self.t / d, "/" + d]
        view += ["--ro-bind", RECOVER, "/nyxus-recover", "--clearenv", "--setenv", "HOME", "/root", "--setenv", "PATH", "/stub:/usr/bin", "--setenv", "LANG", "C.UTF-8", "--chdir", "/"]
        for k, v in env:
            view += ["--setenv", k, v]
        r = subprocess.run([str(a) for a in [*view, *cmd]], input="y\n" * 20000,     # each pacman reads a whole block of it
                            capture_output=True, text=True)
        self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
        return r.stdout + r.stderr

    def reinstall(self, **kw):
        return self.box("bash", "/nyxus-recover", "reinstall", **kw)

    def installed(self, *names):
        self.box("pacman", "-Sy", "--noconfirm", *names)

    def cached(self, *names):
        """Of the downloaded package files, only these are still on the computer."""
        for f in (self.t / "var/cache/pacman/pkg").iterdir():
            if f.name.rsplit("-", 3)[0] not in names:
                f.unlink()

    def breaks(self):
        """The desktop's own files are gone or wrong."""
        (self.t / SHELL).unlink()
        (self.t / TOOL).write_text("half")
        (self.t / WALL).unlink()

    def text(self, path):
        p = self.t / path
        return p.read_text() if p.is_file() else None

    def back(self, ver="1"):
        self.assertEqual((self.text(SHELL), self.text(TOOL)), ("nyxus-shell %s\n" % ver, "nyxus-tools %s\n" % ver))

    def home(self):
        return {str(p.relative_to(self.t)): p.read_text() for p in (self.t / "home").rglob("*") if p.is_file()}

    def test_an_updated_system_gets_its_desktop_back(self):
        self.installed(*BUILT)
        self.breaks()
        self.put("home/tester/.config/quickshell/shell.qml", "mine\n")
        (self.t / SKEL).write_text("edited by the admin\n")
        was = self.home()
        out = self.reinstall()
        self.back()
        self.assertEqual(self.text(WALL), "nyxus-wallpapers 1\n")
        self.assertEqual(self.home(), was)
        self.assertEqual(self.text(SKEL), "edited by the admin\n")
        for n in DESKTOP + LOOK + ["quickshell", "nyxus-hyprland056"]:
            self.assertRegex(out, r"(?m)^  .*\b%s\b" % n)
        self.assertNotIn("not offer", out)
        self.assertNotIn("UPDATER", out)
        self.assertIn("nyxus-shell-mode use-system", out)       # that account runs its own copy, as 1.0 accounts do

    def test_a_newer_version_keeps_an_edited_settings_file(self):
        self.installed(*DESKTOP, *LOOK)
        (self.t / SKEL).write_text("edited by the admin\n")
        (self.t / KITTY).write_text("edited too\n")
        self.release("2")
        self.box("pacman", "-Syy")
        self.reinstall()
        self.back("2")
        self.assertEqual((self.text(SKEL), self.text(KITTY)), ("edited by the admin\n", "edited too\n"))
        self.assertEqual(self.text(SKEL + ".pacnew"), "nyxus-settings-defaults 2\n")

    def test_a_system_of_the_first_updates_has_no_look_packages(self):
        self.installed(*DESKTOP)
        (self.t / SHELL).unlink()
        out = self.reinstall()
        self.back()
        self.assertIn("left alone: nyxus-look nyxus-wallpapers nyxus-desktop-defaults", out)
        self.assertFalse((self.t / WALL).exists())
        self.assertNotIn("UPDATER", out)

    def test_another_quickshell_is_left_to_the_updater(self):
        self.installed(*BUILT)
        self.release(quickshell="2")
        self.box("pacman", "-Syy")
        out = self.reinstall()
        self.assertIn("quickshell: the channel has another version", out)
        self.assertIn("quickshell 1-1", self.box("pacman", "-Q"))

    def test_an_install_from_an_image_goes_to_the_updater(self):
        out = self.reinstall()                                  # files without packages: 1.0 and 2.0 images
        self.assertIn("UPDATER --adopt", out)
        self.assertNotIn("Re-installing", out)
        self.assertIn("Done.", out)
        self.back()
        self.assertNotIn("UPDATER", self.reinstall())           # now they are packages
        parsed = subprocess.run(["bash", str(REPO / "bin/nyxus-update"), "--adopt"], env={"PATH": "/usr/bin", "NYXUS_UPDATE_PARSE_ONLY": "1"}, capture_output=True, text=True)
        self.assertIn("mode=adopt", parsed.stdout)              # the real one knows the word

    def test_an_updater_that_does_not_finish(self):
        out = self.reinstall(env=[("UPDATER_RC", "5")], rc=1)
        self.assertIn("did not finish", out)
        self.assertNotIn("Done", out)

    def test_a_package_cut_off_by_a_power_cut_goes_to_the_updater(self):
        self.installed(*DESKTOP)
        self.cut("nyxus-shell")
        (self.t / TOOL).write_text("half")
        out = self.reinstall()
        self.assertIn("Not installed as whole packages here: nyxus-shell\n", out)
        self.assertIn("UPDATER --adopt", out)
        self.back()                                             # the whole ones are re-installed all the same
        self.assertIn("Done.", out)

    def test_no_network_uses_what_is_on_the_computer(self):
        self.installed(*DESKTOP, *LOOK)
        self.breaks()
        self.cached(*DESKTOP)
        self.server("http://channel.invalid")
        self.net(OFFLINE)
        out = self.reinstall(rc=1)
        self.back()
        self.assertIn("No network. Not on this computer, so not re-installed: " + " ".join(LOOK), out)
        self.assertIn("nmtui", out)

    def test_no_network_and_nothing_on_the_computer(self):
        self.installed(*DESKTOP, *LOOK)
        self.cached()
        self.server("http://channel.invalid")
        self.net(OFFLINE)
        out = self.reinstall(rc=1)
        self.assertIn("No network.", out)
        self.assertNotIn("Re-installing", out)                  # pacman, and a password, are not asked for
        self.assertNotIn("Done.", out)

    def test_no_network_on_an_install_from_an_image(self):
        self.net(OFFLINE)
        out = self.reinstall(rc=1)
        self.assertIn("needs the network, and there is no connection: nothing was installed", out)
        self.assertNotIn("UPDATER", out)

    def test_a_network_that_does_not_reach_the_channel(self):
        self.installed(*DESKTOP)
        self.cached()
        self.server("http://channel.invalid")
        out = self.reinstall(rc=1)
        self.assertIn("had to be downloaded: check the network connection", out)
        self.assertNotIn("Done.", out)

    # ── round 2: links to a home folder, "Done", the lock, an empty channel ──
    def cut(self, name):
        """The power went while pacman unpacked it."""
        for part in ("desc", "files"):
            (self.t / ("var/lib/pacman/local/%s-1-1" % name) / part).write_text("")

    def moved_home(self, folder):
        """mv /opt/x ~/moved; ln -s ~/moved /opt/x, and something of one's own under one of the old names"""
        old, new = self.t / folder, self.t / "home/tester/moved"
        shutil.move(old, new)
        old.symlink_to("/home/tester/moved")
        first = next(p for p in sorted(new.rglob("*")) if p.is_file())
        first.write_text("my own\n")
        (new / "another.png").write_text("mine too\n")
        return old

    def test_a_shipped_folder_that_is_a_link_to_a_home_folder(self):
        self.installed(*BUILT)
        self.breaks()
        self.put(WALL, "x")
        link = self.moved_home("opt/walls")
        was = self.home()
        for _ in "12":
            out = self.reinstall()
            self.assertEqual(self.home(), was)
            self.assertEqual(os.readlink(link), "/home/tester/moved")
            self.assertIn("nyxus-wallpapers is LEFT OUT", out)
            self.assertIn("/opt/walls is a link to /home/tester/moved", out)
            self.assertIn("Done, but without", out)
            self.assertRegex(out, r"(?m)^  nyxus-look nyxus-desktop-defaults$")     # the others are re-installed
            self.back()

    def test_a_link_in_the_place_of_a_folder_of_the_desktop(self):
        self.installed(*BUILT)
        link = self.moved_home("opt/shell")
        (self.t / TOOL).write_text("half")
        was = self.home()
        out = self.reinstall(rc=1)
        self.assertEqual(self.home(), was)
        self.assertEqual(os.readlink(link), "/home/tester/moved")
        self.assertIn("/opt/shell is a link to /home/tester/moved", out)
        self.assertNotIn("Done", out)
        self.assertEqual(self.text(TOOL), "nyxus-tools 1\n")

    def test_nothing_is_touched_when_nobody_can_look_for_links(self):
        self.installed(*BUILT)
        self.moved_home("opt/walls")
        (self.t / TOOL).write_text("half")
        was = self.home()
        broken = self.t / "helper"
        broken.write_text(HELPER.read_text()[:-40])             # cut off as well
        for self.helper in (broken, None):
            out = self.reinstall(rc=1)
            self.assertEqual((self.home(), self.text(TOOL)), (was, "half"))
            self.assertIn("nothing was re-installed", out)

    def test_a_half_quickshell_is_not_done(self):
        self.installed(*BUILT)
        self.cut("quickshell")
        for _ in "12":
            out = self.reinstall(rc=1)
            self.assertIn("The desktop needs quickshell, and it is NOT whole: it was cut off", out)
            self.assertNotIn("Done", out)
        by_hand = re.findall(r"^  (mv .*|pacman .*)$", out, re.M)
        self.assertEqual(len(by_hand), 2, out)
        self.box("bash", "-c", "mkdir -p /var/tmp; " + " && ".join(by_hand).replace("'*uickshell*'", "'*uickshell*' --overwrite '/opt/*'"))   # here its file is in /opt
        self.assertIn("Done.", self.reinstall())

    def test_a_half_hyprland_or_look_package_goes_to_the_updater(self):
        self.installed(*BUILT)
        for name in ("nyxus-hyprland056", "nyxus-look"):
            self.cut(name)
            out = self.reinstall()
            self.assertIn("Not installed as whole packages here: %s\n" % name, out)
            self.assertIn("UPDATER --adopt", out)
            self.assertIn("Done.", out)
            self.cut(name)
            self.assertNotIn("Done", self.reinstall(env=[("UPDATER_RC", "3")], rc=1))
            self.reinstall()

    def test_a_program_that_is_missing_or_empty_is_not_done(self):
        self.installed(*DESKTOP)
        for name in ("quickshell", "Hyprland"):
            self.put("local/bin/" + name, "")
            out = self.reinstall(rc=1)
            self.assertIn("%s is missing or empty" % name, out)
            self.assertNotIn("Done", out)
            self.put("local/bin/" + name, "a program\n", 0o755)
        self.assertIn("Done.", self.reinstall())

    def test_another_quickshell_without_its_files_is_not_done(self):
        self.installed(*BUILT)
        self.release(quickshell="2")
        self.box("pacman", "-Syy")
        program = self.t / "opt/quickshell/file"
        size = program.stat().st_size
        (self.t / "var/lib/pacman/local/quickshell-1-1/mtree").write_bytes(gzip.compress(b"#mtree\n./opt/quickshell/file time=1.0 mode=644 size=%d type=file\n" % size))
        self.assertIn("Done.", self.reinstall())
        for spoil in (lambda: program.write_text(""), program.unlink):
            spoil()
            out = self.reinstall(rc=1)
            self.assertIn("quickshell, and it is NOT whole: files of it are missing or cut short", out)
            self.assertNotIn("Done", out)

    def test_a_half_shell_the_channel_does_not_have(self):
        self.installed(*BUILT)
        self.cut("nyxus-shell")
        self.release(names=[n for n in BUILT if n != "nyxus-shell"])
        self.box("pacman", "-Syy")
        out = self.reinstall(rc=1)
        self.assertIn("The desktop needs nyxus-shell, and it is NOT whole", out)
        self.assertNotIn("Done", out)

    def test_a_lock_from_before_this_start(self):
        self.installed(*BUILT)
        self.breaks()
        lock = self.t / "var/lib/pacman/db.lck"
        lock.touch()
        before = time.time() - time.clock_gettime(time.CLOCK_BOOTTIME) - 600
        os.utime(lock, (before, before))
        shutil.copy("/usr/bin/sleep", self.t / "stub/pacman-other")
        busy = self.box("bash", "-c", "/stub/pacman-other 60 & sleep .3; bash /nyxus-recover reinstall", rc=1)
        self.assertTrue(lock.exists())                          # somebody works: hands off
        self.assertEqual((self.text(SHELL), self.text(TOOL)), (None, "half"))
        self.assertIn("another program is installing software", busy)
        self.assertNotIn("Done", busy)
        out = self.reinstall()
        self.assertFalse(lock.exists())
        self.assertIn("Done.", out)
        self.back()

    def test_a_lock_of_now_is_not_touched(self):
        self.installed(*BUILT)
        self.breaks()
        lock = self.t / "var/lib/pacman/db.lck"
        lock.touch()
        out = self.reinstall(rc=1)
        self.assertTrue(lock.exists())
        self.assertIsNone(self.text(SHELL))
        self.assertIn("Nothing was re-installed", out)
        self.assertNotIn("Done", out)

    def test_a_channel_that_offers_none_of_it(self):
        self.installed(*BUILT)
        self.breaks()
        self.release(names=["nyxus-media"])
        self.box("pacman", "-Syy")
        out = self.reinstall(rc=1)
        self.assertIn("nothing was re-installed", out)
        self.assertNotIn("Done", out)

    def test_a_channel_that_lacks_one_program(self):
        self.installed(*BUILT)
        self.breaks()
        self.release(names=[n for n in BUILT if n != "nyxus-apps"])
        self.box("pacman", "-Syy")
        out = self.reinstall(rc=1)
        self.back()
        self.assertIn("does not offer nyxus-apps", out)
        self.assertNotIn("Done", out)

    def test_without_the_channel(self):
        self.put("etc/pacman.conf", CONF)
        self.assertIn("No [nyxus] channel", self.reinstall(rc=1))


def main():
    """The cases have a folder each and mostly wait for pacman: four at a time."""
    cases = [c for group in unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__]) for c in group]
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        results = list(pool.map(lambda c: (c, c.run()), cases))
    red = 0
    for case, r in results:
        wrong = [text for _, text in r.failures + r.errors]
        red += bool(wrong)
        print("%s  %s" % ("FAIL" if wrong else "skip" if r.skipped else "ok  ", case.id().split(".", 1)[1]), *wrong, sep="\n")
    print("%d of %d failed" % (red, len(cases)))
    return 1 if red or not cases else 0


if __name__ == "__main__":
    sys.exit(main())
