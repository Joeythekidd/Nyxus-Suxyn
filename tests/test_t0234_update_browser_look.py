#!/usr/bin/env python3
"""T-0234: the update from 1.0 brings the browser's black look, too.

    python3 tests/test_t0234_update_browser_look.py

  * nyxus-shell holds the theme and the new-tab page, the same files as the image, and none of the browser's policies;
  * a change in one of the two folders makes a new version of the package;
  * the real pacman, with the patterns of the updater in 1.0, puts them over the files 1.0 has, which no package owns,
    and touches nothing else;
  * the entry in /etc/xdg/autostart gives them to the browser at sign-in, runs no older launcher, may run at the same
    time as the line in the Hyprland settings, and has a name people understand in Settings > Startup apps;
  * a pipe in the place of the launcher's two small files does not keep the browser from starting.

Everything happens in temporary folders. No browser, compositor or shell is started and nothing is installed.
"""
import configparser
import json
import os
import pathlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_t0138_first_update as first  # noqa: E402
import test_t0231_browser_first_start as start  # noqa: E402

REPO = first.REPO
PARTS = {"theme": "usr/share/nyxus/chromium-theme", "newtab": "usr/share/nyxus/chromium-newtab"}
ENTRY = "etc/xdg/autostart/nyxus-browser-look.desktop"
LAUNCHER = "/usr/local/bin/nyxus-chromium"


def tree(top):
    return {str(p.relative_to(top)): (oct(p.stat().st_mode & 0o777), p.read_bytes()) for p in pathlib.Path(top).rglob("*") if p.is_file()}


class Package(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.work = pathlib.Path(tempfile.mkdtemp(prefix="t0234-"))
        cls.addClassCleanup(shutil.rmtree, cls.work)
        (cls.work / "out").mkdir()
        first.sources(cls.work)
        cls.file = first.quick(cls.work, "nyxus-shell")
        cls.pkg = cls.work / "quick-nyxus-shell/pkg"

    def test_the_package_and_the_image_have_the_same_files(self):
        lines = [l for l in (REPO / "iso-builder/build-iso.sh").read_text().splitlines() if l.startswith("rsync ") and "/chromium/" in l]
        self.assertEqual(len(lines), 2, "build-iso.sh stages the browser look in another way; this test reads its lines")
        (self.work / "stage/airootfs/usr/share/nyxus").mkdir(parents=True)
        subprocess.run(["bash", "-euc", "umask 022\n" + "\n".join(lines)], check=True,
                       env={"PATH": "/usr/bin", "REPO_ROOT": str(self.work / "tree/nyxus"), "STAGE": str(self.work / "stage")})
        for part, path in PARTS.items():
            image = tree(self.work / "stage/airootfs" / path)
            self.assertGreater(len(image), 2)
            self.assertEqual(tree(self.pkg / path), image, part)
            self.assertEqual({m for m, _ in image.values()}, {"0o644"})

    def test_no_policy_is_in_it(self):
        names = [str(p.relative_to(self.pkg)) for p in self.pkg.rglob("*")]
        self.assertEqual([n for n in names if n.startswith("etc/chromium") or "/policies" in n], [])

    def test_a_change_makes_a_new_version(self):
        paths = re.search(r'^  \[nyxus-shell\]="([^"]*)"$', (REPO / "tools/nyxus-release").read_text(), re.M).group(1).split()
        for part in PARTS:
            self.assertIn("chromium/" + part, paths)

    def pacman(self, root, globs):
        conf = self.work / "pacman.conf"
        conf.write_text("[options]\nArchitecture = auto\nSigLevel = Never\nLocalFileSigLevel = Never\n")
        for d in ("t/db", "t/cache", "t/hooks", "t/gnupg"):
            (root / d).mkdir(parents=True, exist_ok=True)
        base = ["unshare", "-r", "pacman", "--config", conf, "-r", root, "--dbpath", root / "t/db", "--cachedir", root / "t/cache",
                "--hookdir", root / "t/hooks", "--gpgdir", root / "t/gnupg", "--logfile", root / "t/log"]
        # pacman takes the root off the front of a pattern; on a real system that is only the "/"
        over = [a for g in globs for a in ("--overwrite", str(root) + g)]
        r = subprocess.run([*base, "--noconfirm", "--noscriptlet", "-dd", "-U", *over, self.file], capture_output=True, text=True,
                           env={"PATH": "/usr/bin", "LC_ALL": "C.UTF-8"})
        owned = subprocess.run([*base, "-Qlq", "nyxus-shell"], capture_output=True, text=True, env={"PATH": "/usr/bin"}).stdout
        return r.returncode, r.stdout + r.stderr, {os.path.relpath(p, root) for p in owned.splitlines()}

    def test_the_update_of_1_0_puts_them_over_its_own(self):
        root = self.work / "root"
        for kind, path in first.unowned("2026.12.20"):      # the paths of the released image
            if kind == "f" and path.startswith(("usr/share/nyxus/chromium-", "etc/chromium/")):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text("of 1.0\n")
        for path in ("usr/share/nyxus/mine.txt", "etc/xdg/autostart/mine.desktop", "etc/xdg/mimeapps.list"):
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text("mine\n")
        before = tree(root)
        self.assertEqual(len([p for p in before if "/chromium-" in p]), 9)
        rc, said, owned = self.pacman(root, ())
        self.assertNotEqual(rc, 0, "without a pattern pacman refuses: that is what this is about")
        self.assertIn("chromium-theme/theme.id exists in filesystem", said)
        self.assertEqual({p: v for p, v in tree(root).items() if not p.startswith("t/")}, before)
        rc, said, owned = self.pacman(root, first.V1_GLOBS)
        self.assertEqual(rc, 0, said[-3000:])
        after = tree(root)
        for part, path in PARTS.items():
            self.assertEqual(tree(root / path), tree(self.pkg / path), part)
            self.assertLessEqual({path + "/" + n for n in tree(root / path)}, owned)
        for path in before:
            if "/chromium-" not in path:
                self.assertEqual(after[path], before[path], path)
        self.assertIn(ENTRY, owned)


class SignIn(start.Room):
    def entry(self):
        c = configparser.ConfigParser(interpolation=None)
        c.optionxform = str
        c.read(REPO / "packaging/nyxus-shell/nyxus-browser-look.desktop")
        return c["Desktop Entry"]

    def test_an_older_launcher_is_not_run(self):
        e = self.entry()
        self.assertEqual((e["TryExec"], e["NoDisplay"], e["Terminal"]), (LAUNCHER, "true", "false"))
        fake, ran = os.path.join(self.stub, "nyxus-chromium"), os.path.join(self.d, "ran")
        cmd = shlex.split(e["Exec"].replace(LAUNCHER, fake))
        subprocess.run(cmd, env={"PATH": self.stub}, timeout=10)          # none there
        for body, want in (("", False), ("# --nyxus-look-only\n", True)):
            start.write(fake, '#!%s\n%secho "$*" >>"%s"\n' % (start.BASH, body, ran), 0o755)
            subprocess.run(cmd, env={"PATH": self.stub}, timeout=10)
            self.assertEqual(os.path.exists(ran), want)
        self.assertEqual(start.read(ran), "--nyxus-look-only\n")

    def test_an_account_of_1_0(self):
        for crx, old in start.OLD.items():
            start.write(os.path.join(self.ext, old + ".json"), json.dumps({"external_crx": "/usr/share/nyxus/x/" + crx}))
        self.settings(br_theme=False)
        self.assertIsNone(self.start("--nyxus-look-only"))
        self.assertEqual(self.entries(), [self.newtab], "the theme was switched off and stays off")

    def test_twice_at_once(self):
        env = {"PATH": self.stub, "HOME": self.home, "XDG_CONFIG_HOME": self.cfg, "XDG_STATE_HOME": os.path.join(self.home, ".state"),
               "NYXUS_CHROMIUM_BIN": "/bin/false", "NYXUS_CHROMIUM_THEME": os.path.join(self.d, "theme"),
               "NYXUS_CHROMIUM_NEWTAB": os.path.join(self.d, "newtab")}
        for _ in range(5):
            shutil.rmtree(os.path.join(self.cfg, "chromium"), ignore_errors=True)
            both = [subprocess.Popen([start.BASH, start.WRAPPER, "--nyxus-look-only"], env=env) for _ in range(2)]
            self.assertEqual([p.wait(timeout=30) for p in both], [0, 0])
            self.assertEqual(sorted(os.listdir(self.ext)), sorted([self.theme, self.newtab]))
            for n in self.entries():
                json.loads(start.read(os.path.join(self.ext, n)))
        self.assertNotIn("rc=1", start.read(self.log))

    def test_what_settings_calls_it(self):
        shutil.copytree(REPO / "hypr", os.path.join(self.cfg, "hypr"))
        xdg = os.path.join(self.d, "xdg")
        os.makedirs(os.path.join(xdg, "autostart"))
        shutil.copy(REPO / "packaging/nyxus-shell/nyxus-browser-look.desktop", os.path.join(xdg, "autostart"))
        r = subprocess.run([sys.executable, "-B", REPO / "quickshell/settings-io.py", "startup-list"], capture_output=True, text=True, timeout=30,
                           env={"PATH": "/usr/bin", "HOME": self.home, "XDG_CONFIG_HOME": self.cfg, "XDG_CONFIG_DIRS": xdg})
        said = json.loads(r.stdout)
        self.assertTrue(said["dex"], "nothing starts the entries of /etc/xdg/autostart")
        self.assertEqual([e["name"] for e in said["entries"]], ["Browser look"])
        labels = {h["label"]: h["command"] for h in said["hypr"]}
        self.assertIn("nyxus-look-only", labels.get("nyxus-chromium", ""))
        self.assertEqual([n for n in labels if n == "grep" or n.startswith("$")], [])

    def test_a_pipe_does_not_stop_the_browser(self):
        os.makedirs(os.path.dirname(self.log))
        os.makedirs(os.path.join(self.cfg, "chromium"))
        for path in (os.path.join(self.cfg, "chromium", "nyxus-look"), self.log):
            if os.path.exists(path):
                os.unlink(path)
            os.mkfifo(path)
            self.assertStarted(self.start())
            self.assertEqual(self.entries(), sorted([self.theme, self.newtab]))
            os.unlink(path)


if __name__ == "__main__":
    unittest.main()
