"""T-0231: the browser wears the black look from its first start, and Help stops offering Super+Shift+W.

  bin/nyxus-chromium   has the theme and new-tab entries written before Chromium starts (browser-io.py look),
                       and `--nyxus-look-only` (run at login) does it without starting a browser
  help-io.py binds     does not list the accent-from-wallpaper key, which does nothing on purpose

Everything is private: a throwaway HOME, a PATH of links and stand-ins, a recorder in place of chromium
(NYXUS_CHROMIUM_BIN) and the packed theme of this tree. No real browser, keyring, compositor or shell is used.

Run: python3 -m unittest tests/test_t0231_browser_first_start.py
NYXUS_T0231_ROOT=DIR tests the tree in DIR instead: that is how these were seen to fail on the old code.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = os.environ.get("NYXUS_T0231_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WRAPPER = os.path.join(ROOT, "bin", "nyxus-chromium")
IO = os.path.join(ROOT, "quickshell", "browser-io.py")
HELP = os.path.join(ROOT, "quickshell", "help-io.py")
CONF = os.path.join(ROOT, "hypr", "conf.d", "nyxus-signature.conf")
BASH = "/bin/bash"
OLD = {"nyxus-theme.crx": "dmkibbohdadhbpaklbdhmggckfjddkmh", "nyxus-newtab.crx": "aaekdedidmdhbpnhngoaagikhlmghina"}


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def write(path, text, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    if mode is not None:
        os.chmod(path, mode)
    return path


class Room(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp(prefix="t231-")
        self.addCleanup(self._clear)
        self.home = os.path.join(self.d, "home")
        self.cfg = os.path.join(self.home, ".config")
        self.stub = os.path.join(self.d, "stub")
        os.makedirs(self.cfg)
        os.makedirs(self.stub)
        for n in ("grep", "mkdir", "date", "timeout", "stat", "sleep", "sh"):
            os.symlink(shutil.which(n, path="/usr/bin:/bin"), os.path.join(self.stub, n))
        write(os.path.join(self.stub, "secret-tool"), "#!%s\nexit 1\n" % BASH, 0o755)
        # python3 that counts its starts
        write(os.path.join(self.stub, "python3"), '#!%s\necho x >>"%s/pycount"\nexec %s "$@"\n' % (BASH, self.d, sys.executable), 0o755)
        # the recorder notes its arguments and which entries were there at the moment it was started
        write(os.path.join(self.stub, "chromium-rec"),
              '#!%s\nprintf "%%s\\n" "$@" >"%s/rec"\nshopt -s nullglob\nfor f in "$HOME/.config/chromium/External Extensions"/*.json; do echo "${f##*/}"; done >"%s/atexec"\n' % (BASH, self.d, self.d), 0o755)
        for kind in ("theme", "newtab"):
            shutil.copytree(os.path.join(ROOT, "chromium", kind), os.path.join(self.d, kind))
        self.theme = read(os.path.join(self.d, "theme", "theme.id")).strip() + ".json"
        self.newtab = read(os.path.join(self.d, "newtab", "newtab.id")).strip() + ".json"
        self.ext = os.path.join(self.cfg, "chromium", "External Extensions")
        self.log = os.path.join(self.home, ".state", "nyxus", "nyxus-chromium.log")
        # the person's own copy of the shell, which is where the launcher looks first
        os.makedirs(os.path.join(self.cfg, "quickshell"))
        shutil.copy(IO, os.path.join(self.cfg, "quickshell", "browser-io.py"))

    def _clear(self):
        for base, dirs, _ in os.walk(self.d):
            for n in dirs:
                p = os.path.join(base, n)
                if not os.path.islink(p):
                    os.chmod(p, 0o700)
        shutil.rmtree(self.d)

    def settings(self, **kv):
        write(os.path.join(self.cfg, "nyxus", "settings.json"), json.dumps(kv))

    def entries(self, folder=None):
        try:
            return sorted(n for n in os.listdir(folder or self.ext) if n.endswith(".json"))
        except FileNotFoundError:
            return []

    def pycount(self):
        return read(os.path.join(self.d, "pycount")).count("x")

    def start(self, *args, **extra):
        env = {"PATH": self.stub, "HOME": self.home, "XDG_CONFIG_HOME": self.cfg,
               "XDG_DATA_HOME": os.path.join(self.home, ".local", "share"),
               "XDG_STATE_HOME": os.path.join(self.home, ".state"),
               "NYXUS_CHROMIUM_BIN": os.path.join(self.stub, "chromium-rec"),
               "NYXUS_CHROMIUM_THEME": os.path.join(self.d, "theme"),
               "NYXUS_CHROMIUM_NEWTAB": os.path.join(self.d, "newtab")}
        env.update(extra)
        rec = os.path.join(self.d, "rec")
        if os.path.exists(rec):
            os.unlink(rec)
        r = subprocess.run([BASH, WRAPPER] + list(args), env=env, capture_output=True, text=True, timeout=30)
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
        return read(rec).split("\n") if os.path.exists(rec) else None

    def assertStarted(self, got):
        self.assertIsNotNone(got, "the browser did not start")
        self.assertEqual([a for a in got if a.startswith("--password-store=")], ["--password-store=gnome-libsecret"], got)


class FirstStart(Room):
    def test_first_start_applies_before_the_browser_and_only_once(self):
        self.assertStarted(self.start())
        self.assertEqual(read(os.path.join(self.d, "atexec")).split(), sorted([self.theme, self.newtab]))
        self.assertFalse(os.path.exists(os.path.join(self.cfg, "nyxus", "browser", "flags")), "no flags file is written")
        self.assertEqual(self.pycount(), 1)
        self.assertStarted(self.start())
        self.assertStarted(self.start("https://example.invalid/"))
        self.assertEqual(self.pycount(), 1, "a later start runs python again")

    def test_login_mode_applies_and_starts_no_browser(self):
        self.assertIsNone(self.start("--nyxus-look-only"))
        self.assertEqual(self.entries(), sorted([self.theme, self.newtab]))
        self.assertEqual(oct(os.stat(os.path.join(self.cfg, "chromium")).st_mode & 0o777), "0o700")
        self.assertStarted(self.start())
        self.assertEqual(self.pycount(), 1)

    def test_switched_off_stays_off(self):
        self.settings(br_theme=False)
        self.assertStarted(self.start())
        self.assertEqual(self.entries(), [self.newtab])
        self.settings(br_theme=False, br_newtab="default")
        os.unlink(os.path.join(self.cfg, "chromium", "nyxus-look"))
        self.assertStarted(self.start())
        self.assertEqual(self.entries(), [])

    def test_a_settings_file_that_can_not_be_read_changes_nothing(self):
        write(os.path.join(self.cfg, "nyxus", "settings.json"), '{"br_theme": fal')
        self.assertStarted(self.start())
        self.assertEqual(self.entries(), [])

    def test_leftovers_of_1_0_are_replaced(self):
        for crx, old in OLD.items():
            write(os.path.join(self.ext, old + ".json"), json.dumps({"external_crx": "/usr/share/nyxus/x/" + crx}))
        self.assertStarted(self.start())
        self.assertEqual(self.entries(), sorted([self.theme, self.newtab]))

    def test_a_changed_package_is_applied_again(self):
        self.start()
        m = os.path.join(self.d, "theme", "manifest.json")
        doc = json.loads(read(m))
        doc["version"] = "99.0"
        write(m, json.dumps(doc))
        self.start()
        self.assertEqual(json.loads(read(os.path.join(self.ext, self.theme)))["external_version"], "99.0")
        self.assertEqual(self.pycount(), 2)

    def test_another_user_data_dir_is_left_alone(self):
        other = os.path.join(self.d, "other")
        os.makedirs(other)
        for args in (["--user-data-dir=" + other], ["--user-data-dir", other]):
            self.assertStarted(self.start(*args))
        self.assertEqual(os.listdir(other), [])
        self.assertEqual(self.entries(), [])
        self.assertEqual(self.pycount(), 0)


class NeverInTheWay(Room):
    def broken(self, text):
        return write(os.path.join(self.d, "io.py"), text + '\n# cmd == "look"\n')

    def test_broken(self):
        for text in ("raise SystemExit(3)", "def (", "raise OSError(28, 'No space left on device')"):
            self.assertStarted(self.start(NYXUS_BROWSER_IO=self.broken(text)))
            self.assertIn("look: rc=", read(self.log))
        self.assertEqual(self.pycount(), 3, "a failure is tried again at the next start")

    def test_slow_is_cut_off(self):
        io = self.broken("import signal, time\nsignal.signal(signal.SIGTERM, signal.SIG_IGN)\ntime.sleep(60)")
        t = time.monotonic()
        self.assertStarted(self.start(NYXUS_BROWSER_IO=io))
        self.assertLess(time.monotonic() - t, 8)
        self.assertIn("look: rc=", read(self.log))

    def test_script_or_python_missing(self):
        self.assertStarted(self.start(NYXUS_BROWSER_IO=os.path.join(self.d, "nothing.py")))
        self.assertIn("no browser-io.py", read(self.log))
        os.unlink(os.path.join(self.stub, "python3"))
        self.assertStarted(self.start())
        self.assertIn("look: rc=127", read(self.log))

    @unittest.skipIf(os.geteuid() == 0, "root writes anyway")
    def test_read_only_home(self):
        for p in (self.cfg, self.home):
            os.chmod(p, 0o500)
        self.assertStarted(self.start())


class LoginLine(Room):
    def test_an_older_launcher_is_not_run_at_login(self):
        lines = [l for l in read(CONF).splitlines() if l.startswith("exec-once") and "nyxus-look-only" in l]
        self.assertEqual(len(lines), 1)
        cmd = lines[0].split("=", 1)[1].strip()
        fake = os.path.join(self.stub, "nyxus-chromium")
        ran = os.path.join(self.d, "ran")
        for body, want in (("", False), ("# --nyxus-look-only\n", True)):
            write(fake, '#!%s\n%secho "$*" >"%s"\n' % (BASH, body, ran), 0o755)
            subprocess.run([BASH, "-c", cmd], env={"PATH": self.stub}, capture_output=True, timeout=10)
            self.assertEqual(os.path.exists(ran), want)
        self.assertEqual(read(ran).strip(), "--nyxus-look-only")


class Help(Room):
    def test_the_dead_key_is_not_listed_or_bound(self):
        self.assertNotIn("nyxus-accent-from-wallpaper", [w for l in read(CONF).splitlines() if l.startswith("bind") for w in l.replace(",", " ").split()])
        binds = [{"modmask": 65, "key": "W", "dispatcher": "exec", "arg": "nyxus-accent-from-wallpaper", "submap": ""},
                 {"modmask": 72, "key": "W", "dispatcher": "exec", "arg": "nyxus-wall-next", "submap": ""}]
        os.symlink(shutil.which("cat", path="/usr/bin:/bin"), os.path.join(self.stub, "cat"))
        write(os.path.join(self.stub, "hyprctl"), "#!%s\ncat <<'EOF'\n%s\nEOF\n" % (BASH, json.dumps(binds)), 0o755)
        r = subprocess.run([sys.executable, "-B", HELP, "binds"], env={"PATH": self.stub, "HOME": self.home},
                           capture_output=True, text=True, timeout=30)
        self.assertEqual([b["does"] for b in json.loads(r.stdout)["binds"]], ["Next wallpaper"])


if __name__ == "__main__":
    unittest.main()
