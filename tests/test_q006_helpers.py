"""Q-006 / audit S-2: the fixed-verb root helpers that replaced the polkit actions on
/usr/bin/env, plus the nyxus-autotz published state (Q-006 b).

Run:  python3 -m unittest tests.test_q006_helpers -v

Every helper is driven as an ORDINARY USER in its test mode (NYXUS_HELPER_TEST_ROOT =
a scratch tree with stub programs), so nothing here needs root, pkexec, D-Bus or a
password, and nothing outside the scratch tree is touched. One class re-runs a few
verbs under `unshare -r` (fake root in a user namespace) to show the ownership
checks hold when euid is 0, and one checks that the test-root override is REFUSED
for real root (uid 0 in the initial user namespace).
"""
import importlib.machinery
import importlib.util
import io
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True       # loading the helpers below must not leave libexec/__pycache__
REPO = Path(__file__).resolve().parent.parent
PLY = REPO / "libexec" / "nyxus-plymouth-helper"
LOGIN = REPO / "libexec" / "nyxus-loginscreen-helper"
AUTOTZ = REPO / "bin" / "nyxus-autotz"

STUB = """#!/bin/sh
# records its argv; fails when ROOT/fail-<name><first-arg> exists
n=$(basename "$0")
printf '%s' "$n" >> "{root}/calls.log"
for a in "$@"; do printf ' [%s]' "$a" >> "{root}/calls.log"; done
printf '\\n' >> "{root}/calls.log"
[ -e "{root}/fail-$n$1" ] && exit 1
[ -e "{root}/fail-$n" ] && exit 1
exit 0
"""

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
JPEG = b"\xff\xd8\xff\xe0" + b"\x00" * 64
WEBP = b"RIFF\x24\x00\x00\x00WEBPVP8 " + b"\x00" * 64
HOSTILE = ["../x", "..", ".", "a/b", "a;b", "a\nb", "$(id)", "`id`", "-R", "x y", "",
           "x" * 65, "x" * 5000, "nyxus-earth\n", "a|b", "a&b", "a'b", 'a"b', "\x00"]


def mk_stub(root, path):
    p = Path(root + path)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(STUB.replace("{root}", root))
    p.chmod(0o755)


def run_helper(helper, root, *args, env_extra=None, timeout=60, prefix=()):
    env = {"PATH": "/usr/bin", "LANG": "C.UTF-8", "NYXUS_HELPER_TEST_ROOT": root}
    if env_extra:
        env.update(env_extra)
    argv = list(prefix) + [sys.executable, "-I", str(helper)] + list(args)
    return subprocess.run(argv, env=env, capture_output=True, text=True, timeout=timeout)


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="q006-")
        self.root = os.path.realpath(self.tmp.name)
        os.chmod(self.root, 0o755)

    def tearDown(self):
        for dp, dns, _ in os.walk(self.root):       # undo chmod 000 so cleanup works
            for d in dns:
                try:
                    os.chmod(os.path.join(dp, d), 0o755)
                except OSError:
                    pass
        self.tmp.cleanup()

    def calls(self):
        p = Path(self.root, "calls.log")
        return p.read_text().splitlines() if p.exists() else []

    def R(self, path):
        return Path(self.root + path)


# ════════════════════════════════════════════════════════════════════════════════════
class PlymouthHelper(Base):
    CONF = 'MODULES=()\nHOOKS=(base udev autodetect modconf block filesystems fsck)\nCOMPRESSION="zstd"\n'

    def setUp(self):
        super().setUp()
        for prog in ("/usr/bin/plymouth-set-default-theme", "/usr/bin/mkinitcpio",
                     "/usr/bin/plymouthd", "/usr/bin/plymouth"):
            mk_stub(self.root, prog)
        themes = self.R("/usr/share/plymouth/themes")
        for name in ("nyxus-earth", "suxyn", "spinner"):
            (themes / name).mkdir(parents=True)
            (themes / name / (name + ".plymouth")).write_text("[Plymouth Theme]\n")
        os.chmod(themes, 0o755)
        self.R("/etc").mkdir()
        self.R("/etc/mkinitcpio.conf").write_text(self.CONF)

    def ply(self, *args):
        return run_helper(PLY, self.root, *args)

    def test_set_theme_valid(self):
        r = self.ply("set-theme", "spinner")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), ["plymouth-set-default-theme [-R] [spinner]"])
        self.assertIn("set-theme spinner", self.R("/var/log/nyxus/plymouth.log").read_text())

    def test_set_theme_fallback_when_R_fails(self):
        Path(self.root, "fail-plymouth-set-default-theme-R").touch()
        r = self.ply("set-theme", "suxyn")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), ["plymouth-set-default-theme [-R] [suxyn]",
                                        "plymouth-set-default-theme [suxyn]",
                                        "mkinitcpio [-P]"])

    def test_set_theme_hostile_names_refused(self):
        for bad in HOSTILE:
            if "\x00" in bad:
                continue                                   # cannot even be an argv element
            r = self.ply("set-theme", bad)
            self.assertEqual(r.returncode, 2, "accepted %r" % bad)
        self.assertEqual(self.calls(), [], "a hostile name reached a program")

    def test_set_theme_missing_theme(self):
        r = self.ply("set-theme", "nosuchtheme")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_set_theme_symlinked_theme_dir_refused(self):
        evil = Path(self.root, "evil")
        evil.mkdir()
        (evil / "evil.plymouth").write_text("x")
        os.symlink(evil, self.R("/usr/share/plymouth/themes/evil"))
        self.assertEqual(self.ply("set-theme", "evil").returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_set_theme_group_writable_theme_dir_refused(self):
        os.chmod(self.R("/usr/share/plymouth/themes/spinner"), 0o775)
        self.assertEqual(self.ply("set-theme", "spinner").returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_set_theme_writable_themes_root_refused(self):
        os.chmod(self.R("/usr/share/plymouth/themes"), 0o777)
        self.assertEqual(self.ply("set-theme", "spinner").returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_set_theme_needs_plymouth_file(self):
        self.R("/usr/share/plymouth/themes/spinner/spinner.plymouth").unlink()
        self.assertEqual(self.ply("set-theme", "spinner").returncode, 2)
        os.symlink("/etc/shadow", self.R("/usr/share/plymouth/themes/spinner/spinner.plymouth"))
        self.assertEqual(self.ply("set-theme", "spinner").returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_set_theme_arg_count(self):
        self.assertEqual(self.ply("set-theme").returncode, 2)
        self.assertEqual(self.ply("set-theme", "spinner", "suxyn").returncode, 2)
        self.assertEqual(self.calls(), [])

    def test_regen(self):
        self.assertEqual(self.ply("regen").returncode, 0)
        self.assertEqual(self.calls(), ["mkinitcpio [-P]"])
        # no way to hand mkinitcpio an option (-c CONFIG is sourced as bash)
        for extra in (["-c", "/tmp/x"], ["-P"], ["--", "x"]):
            self.assertEqual(self.ply("regen", *extra).returncode, 2)
        self.assertEqual(self.calls(), ["mkinitcpio [-P]"])

    def test_regen_failure_is_exit_4(self):
        Path(self.root, "fail-mkinitcpio").touch()
        self.assertEqual(self.ply("regen").returncode, 4)

    def test_hook_ensure_and_remove(self):
        r = self.ply("hook", "ensure")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "changed"), r.stderr)
        text = self.R("/etc/mkinitcpio.conf").read_text()
        self.assertIn("HOOKS=(base udev plymouth autodetect", text)
        self.assertEqual(self.ply("hook", "ensure").stdout.strip(), "already present")
        r = self.ply("hook", "remove")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "changed"))
        self.assertEqual(self.R("/etc/mkinitcpio.conf").read_text(), self.CONF)
        self.assertEqual(self.ply("hook", "remove").stdout.strip(), "no-op")
        self.assertEqual(stat.S_IMODE(os.stat(self.R("/etc/mkinitcpio.conf")).st_mode), 0o644)

    def test_hook_keeps_mode_and_no_temp_left(self):
        os.chmod(self.R("/etc/mkinitcpio.conf"), 0o600)
        self.ply("hook", "ensure")
        self.assertEqual(stat.S_IMODE(os.stat(self.R("/etc/mkinitcpio.conf")).st_mode), 0o600)
        self.assertEqual(sorted(os.listdir(self.R("/etc"))), ["mkinitcpio.conf"])

    def test_hook_bad_mode_and_symlink_conf(self):
        for bad in ("add", "", "ensure;id", "../x"):
            self.assertEqual(self.ply("hook", bad).returncode, 2)
        self.assertEqual(self.ply("hook").returncode, 2)
        self.assertEqual(self.ply("hook", "ensure", "remove").returncode, 2)
        target = Path(self.root, "elsewhere.conf")
        target.write_text(self.CONF)
        self.R("/etc/mkinitcpio.conf").unlink()
        os.symlink(target, self.R("/etc/mkinitcpio.conf"))
        self.assertEqual(self.ply("hook", "ensure").returncode, 2)
        self.assertEqual(target.read_text(), self.CONF, "followed a symlink at the target")

    def test_reset(self):
        r = self.ply("reset")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), ["plymouth-set-default-theme [-R] [nyxus-earth]", "mkinitcpio [-P]"])
        self.assertIn("plymouth", self.R("/etc/mkinitcpio.conf").read_text())
        self.assertEqual(self.ply("reset", "x").returncode, 2)

    def test_reset_hook_present_no_regen(self):
        self.ply("hook", "ensure")
        r = self.ply("reset")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), ["plymouth-set-default-theme [-R] [nyxus-earth]"])

    def test_test_verb(self):
        r = self.ply("test")
        self.assertEqual(r.returncode, 0, r.stderr)
        c = self.calls()
        self.assertEqual(c[0], "plymouthd [--debug] [--no-daemon] [--tty=tty7] [--mode=boot]")
        self.assertEqual(c[1:], ["plymouth [show-splash]", "plymouth [quit]"])

    def test_unknown_and_empty(self):
        for args in ([], ["env"], ["bash", "-c", "id"], ["SET-THEME", "spinner"], ["--help"],
                     ["set-theme\nregen"], ["regen;id"]):
            self.assertEqual(self.ply(*args).returncode, 2, args)
        self.assertEqual(self.calls(), [])

    def test_missing_tool_is_exit_3(self):
        self.R("/usr/bin/mkinitcpio").unlink()
        self.assertEqual(self.ply("regen").returncode, 3)

    def test_bad_test_root(self):
        r = run_helper(PLY, "relative/dir", "regen")
        self.assertEqual(r.returncode, 2)
        r = run_helper(PLY, self.root + "/nope", "regen")
        self.assertEqual(r.returncode, 2)


# ════════════════════════════════════════════════════════════════════════════════════
class LoginscreenHelper(Base):
    def setUp(self):
        super().setUp()
        themes = self.R("/usr/share/sddm/themes")
        (themes / "nyxus").mkdir(parents=True)
        (themes / "breeze").mkdir()
        self.R("/etc").mkdir()
        self.R("/usr/share/nyxus").mkdir(parents=True)
        self.R("/usr/share/nyxus/sddm.defaults.conf").write_text("[Theme]\nCurrent=nyxus\n")
        self.R("/usr/bin").mkdir(parents=True, exist_ok=True)
        os.symlink("/usr/bin/python3", self.R("/usr/bin/python3"))
        self.conf = self.R("/etc/sddm.conf.d/nyxus.conf")
        self.bg = self.R("/usr/share/sddm/themes/nyxus/background.png")
        self.pics = Path(self.root, "pics")
        self.pics.mkdir()
        self.me = __import__("pwd").getpwuid(os.getuid()).pw_name

    def ls(self, *args, **kw):
        return run_helper(LOGIN, self.root, *args, **kw)

    def test_write_set_every_allowed_key(self):
        cases = [("Theme", "Current", "breeze"), ("Theme", "CursorTheme", "NYXUS-Aurora"),
                 ("Theme", "Font", "Inter Display"), ("General", "Numlock", "on"),
                 ("General", "RememberLastUser", "false"), ("General", "RememberLastSession", "true"),
                 ("Autologin", "User", self.me), ("Autologin", "Session", "hyprland.desktop")]
        for s, k, v in cases:
            r = self.ls("write", "set", s, k, v)
            self.assertEqual(r.returncode, 0, (s, k, v, r.stderr))
        text = self.conf.read_text()
        for s, k, v in cases:
            self.assertIn("%s=%s\n" % (k, v), text)
        self.assertIn("[Autologin]\n", text)
        self.assertEqual(stat.S_IMODE(os.stat(self.conf).st_mode), 0o644)
        self.assertEqual(stat.S_IMODE(os.stat(self.conf.parent).st_mode), 0o755)
        self.assertEqual(os.listdir(self.conf.parent), ["nyxus.conf"], "temp file left behind")

    def test_write_matches_old_root_python_output(self):
        """byte-identical to what the old `pkexec env python3 -` body wrote"""
        import configparser
        self.conf.parent.mkdir(parents=True)
        self.conf.write_text("[General]\nNumlock=none\n# kept? no: configparser drops comments\n")
        expect = configparser.ConfigParser(strict=False)
        expect.optionxform = str
        expect.read(self.conf)
        expect.add_section("Theme")
        expect.set("Theme", "Font", "Inter")
        buf = io.StringIO()
        expect.write(buf, space_around_delimiters=False)
        self.assertEqual(self.ls("write", "set", "Theme", "Font", "Inter").returncode, 0)
        self.assertEqual(self.conf.read_text(), buf.getvalue())

    def test_write_set_hostile(self):
        bad = [("Theme", "Current", "nosuch"), ("Theme", "Current", "../nyxus"),
               ("Theme", "Current", ".."), ("Theme", "Font", "Inter\n[Autologin]\nUser=root"),
               ("Theme", "Font", "x" * 65), ("Theme", "Font", "x" * 5000), ("Theme", "Font", ""),
               ("Theme", "Font", "-x"), ("Theme", "Font", "a;b"), ("Theme", "Font", "$(id)"),
               ("General", "Numlock", "maybe"), ("General", "RememberLastUser", "yes"),
               ("Autologin", "User", "root"), ("Autologin", "User", "nobody"),
               ("Autologin", "User", "no-such-user-q006"), ("Autologin", "User", "Root"),
               ("Autologin", "Session", "../../bin/sh"), ("Autologin", "Session", "a b"),
               ("Autologin", "Relogin", "true"), ("Users", "MaximumUid", "0"),
               ("General", "DisplayServer", "x11"), ("theme", "current", "breeze"),
               ("Theme", "Current\nX", "breeze")]
        for s, k, v in bad:
            r = self.ls("write", "set", s, k, v)
            self.assertEqual(r.returncode, 2, "accepted %r" % ((s, k, v),))
        self.assertFalse(self.conf.exists(), "a refused write still created the file")

    def test_write_set_symlinked_theme_refused(self):
        os.symlink(self.R("/usr/share/sddm/themes/breeze"), self.R("/usr/share/sddm/themes/evil"))
        self.assertEqual(self.ls("write", "set", "Theme", "Current", "evil").returncode, 2)

    def test_write_arg_shapes(self):
        for args in (["write"], ["write", "set"], ["write", "set", "Theme", "Font"],
                     ["write", "set", "Theme", "Font", "Inter", "extra"], ["write", "delete"],
                     ["write", "unset", "Theme"], ["write", "reset", "x"], ["write", "unset", "Theme", "Font"],
                     ["write", "unset", "General", "Numlock"]):
            self.assertEqual(self.ls(*args).returncode, 2, args)

    def test_write_unset_autologin(self):
        self.assertEqual(self.ls("write", "unset", "Autologin", "User").returncode, 0)
        self.assertFalse(self.conf.exists(), "unset on a missing file must not create it")
        self.ls("write", "set", "Autologin", "User", self.me)
        self.ls("write", "set", "Autologin", "Session", "hyprland.desktop")
        self.assertEqual(self.ls("write", "unset", "Autologin", "User").returncode, 0)
        text = self.conf.read_text()
        self.assertNotIn("User=", text)
        self.assertIn("Session=hyprland.desktop", text)

    def test_conf_symlink_refused(self):
        self.conf.parent.mkdir(parents=True)
        victim = Path(self.root, "victim")
        victim.write_text("untouched\n")
        os.symlink(victim, self.conf)
        self.assertEqual(self.ls("write", "set", "Theme", "Font", "Inter").returncode, 2)
        self.assertEqual(self.ls("write", "reset").returncode, 2)
        self.assertEqual(victim.read_text(), "untouched\n")

    def test_conf_dir_writable_refused(self):
        self.conf.parent.mkdir(parents=True)
        os.chmod(self.conf.parent, 0o777)
        self.assertEqual(self.ls("write", "set", "Theme", "Font", "Inter").returncode, 2)

    def test_reset(self):
        r = self.ls("write", "reset")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.conf.read_text(), "[Theme]\nCurrent=nyxus\n")
        self.assertEqual(stat.S_IMODE(os.stat(self.conf).st_mode), 0o644)

    def test_reset_defaults_symlink_or_missing(self):
        d = self.R("/usr/share/nyxus/sddm.defaults.conf")
        d.unlink()
        self.assertEqual(self.ls("write", "reset").returncode, 3)
        os.symlink("/etc/passwd", d)
        self.assertEqual(self.ls("write", "reset").returncode, 2)
        self.assertFalse(self.conf.exists())

    def _pic(self, name, data, mode=0o644):
        p = self.pics / name
        p.write_bytes(data)
        os.chmod(p, mode)
        return p

    def test_install_background_png_jpeg_webp(self):
        for name, data in (("a.png", PNG), ("b.jpg", JPEG), ("c.webp", WEBP)):
            src = self._pic(name, data)
            r = self.ls("install-background", str(src))
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(self.bg.read_bytes(), data)
            self.assertEqual(stat.S_IMODE(os.stat(self.bg).st_mode), 0o644)
        self.assertEqual(sorted(os.listdir(self.bg.parent)), ["background.png"])

    def test_install_background_hostile(self):
        txt = self._pic("notes.png", b"#!/bin/sh\nid\n")
        secret = self._pic("secret.png", PNG, mode=0o000)
        link = self.pics / "link.png"
        os.symlink(secret, link)
        fifo = self.pics / "fifo.png"
        os.mkfifo(fifo)
        big = self.pics / "big.png"
        with open(big, "wb") as f:
            f.write(PNG)
            f.truncate(64 * 1024 * 1024 + 1)
        cases = [str(txt), str(secret), str(link), str(fifo), str(big), "/dev/zero", "/proc/self/environ",
                 "relative.png", "pics/../a.png", "", "/no/such/file.png", str(self.pics),
                 str(txt) + "\n/etc/passwd", "/" + "a" * 5000]
        for c in cases:
            r = self.ls("install-background", c, timeout=60)
            self.assertNotEqual(r.returncode, 0, "accepted %r" % c[:80])
        self.assertFalse(self.bg.exists(), "a refused picture still reached background.png")
        self.assertEqual(self.ls("install-background").returncode, 2)
        self.assertEqual(self.ls("install-background", str(txt), str(txt)).returncode, 2)

    def test_install_background_reads_as_caller(self):
        """an unreadable-to-the-caller file is refused even though the helper could open it as root"""
        secret = self._pic("root-only.png", PNG, mode=0o000)
        r = self.ls("install-background", str(secret))
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("as the calling user", r.stderr)

    def test_install_background_target_symlink_refused(self):
        victim = Path(self.root, "victim")
        victim.write_text("untouched")
        os.symlink(victim, self.bg)
        src = self._pic("a.png", PNG)
        self.assertNotEqual(self.ls("install-background", str(src)).returncode, 0)
        self.assertEqual(victim.read_text(), "untouched")

    def test_install_background_theme_missing(self):
        shutil.rmtree(self.R("/usr/share/sddm/themes/nyxus"))
        src = self._pic("a.png", PNG)
        self.assertEqual(self.ls("install-background", str(src)).returncode, 3)

    def test_unknown_verbs(self):
        for args in ([], ["env"], ["install"], ["write-set"], ["python3", "-c", "1"], ["WRITE", "reset"]):
            self.assertEqual(self.ls(*args).returncode, 2, args)


# ════════════════════════════════════════════════════════════════════════════════════
class FakeRootUserNamespace(Base):
    """the same checks with euid 0 (unshare -r): owner checks use uid 0, writes chown back"""

    def setUp(self):
        super().setUp()
        if subprocess.run(["unshare", "-r", "true"], capture_output=True).returncode != 0:
            self.skipTest("user namespaces unavailable")
        for prog in ("/usr/bin/plymouth-set-default-theme", "/usr/bin/mkinitcpio"):
            mk_stub(self.root, prog)
        t = self.R("/usr/share/plymouth/themes/spinner")
        t.mkdir(parents=True)
        (t / "spinner.plymouth").write_text("x")
        self.R("/etc").mkdir()
        self.R("/etc/mkinitcpio.conf").write_text("HOOKS=(base udev autodetect)\n")

    def test_fake_root_runs(self):
        r = run_helper(PLY, self.root, "set-theme", "spinner", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 0, r.stderr)
        r = run_helper(PLY, self.root, "hook", "ensure", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(os.stat(self.R("/etc/mkinitcpio.conf")).st_uid, os.getuid())
        r = run_helper(PLY, self.root, "set-theme", "../spinner", prefix=("unshare", "-r"))
        self.assertEqual(r.returncode, 2)


class RealRootRefusesTestRoot(unittest.TestCase):
    """NYXUS_HELPER_TEST_ROOT must be refused when the process is real root"""

    def load(self, path, uid_map):
        real_open = open

        def fake_open(p, *a, **k):
            if p == "/proc/self/uid_map":
                return io.StringIO(uid_map)
            return real_open(p, *a, **k)
        ldr = importlib.machinery.SourceFileLoader("h_%d" % id(self), str(path))
        spec = importlib.util.spec_from_loader(ldr.name, ldr)
        mod = importlib.util.module_from_spec(spec)
        with mock.patch.dict(os.environ, {"NYXUS_HELPER_TEST_ROOT": os.path.realpath(tempfile.gettempdir())}), \
                mock.patch("os.geteuid", return_value=0), \
                mock.patch("builtins.open", fake_open):
            ldr.exec_module(mod)
        return mod

    def test_refused_for_real_root(self):
        for helper in (PLY, LOGIN):
            with redirect_stderr(io.StringIO()) as err:
                with self.assertRaises(SystemExit) as cm:
                    self.load(helper, "         0          0 4294967295\n")
            self.assertEqual(cm.exception.code, 2, helper)
            self.assertIn("refused for real root", err.getvalue())

    def test_allowed_for_fake_root(self):
        for helper in (PLY, LOGIN):
            mod = self.load(helper, "         0       1000          1\n")
            self.assertTrue(mod.ROOT)


# ════════════════════════════════════════════════════════════════════════════════════
class AccountHelperSetShell(Base):
    """set-shell: the shell is a LITERAL line of /etc/shells (grep -xF), never a pattern"""
    ACC = REPO / "libexec" / "nyxus-account-helper"

    def setUp(self):
        super().setUp()
        self.bin = Path(self.root, "bin")
        self.bin.mkdir()
        mk = self.bin / "chsh"
        mk.write_text('#!/bin/sh\nprintf "chsh %%s\\n" "$*" >> "%s/calls.log"\n' % self.root)
        mk.chmod(0o755)
        self.me = __import__("pwd").getpwuid(os.getuid()).pw_name
        self.shells = [ln.strip() for ln in open("/etc/shells") if ln.startswith("/")]

    def acc(self, *args):
        env = {"PATH": "%s:/usr/bin" % self.bin, "LANG": "C.UTF-8"}
        return subprocess.run(["bash", str(self.ACC)] + list(args), env=env, capture_output=True,
                              text=True, timeout=30, stdin=subprocess.DEVNULL)

    def test_listed_shell_accepted(self):
        if not self.shells:
            self.skipTest("no /etc/shells")
        r = self.acc("set-shell", self.me, self.shells[0])
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.calls(), ["chsh -s %s %s" % (self.shells[0], self.me)])

    def test_pattern_shells_refused(self):
        evil = Path(self.root, "x\\|", "bin")
        for bad in ["%s\\|/bin/bash" % self.root, ".*", "/bin/.*", "/usr/bin/b[a]sh", "bash",
                    "/bin/bash\n/tmp/x", "/nonexistent/sh", "-s"]:
            r = self.acc("set-shell", self.me, bad)
            self.assertEqual(r.returncode, 2, "accepted %r" % bad)
        self.assertEqual(self.calls(), [], "a pattern reached chsh")


# ════════════════════════════════════════════════════════════════════════════════════
class AutotzPublishedState(Base):
    """Q-006 (b): the switch stays visible to the user when /etc/nyxus is 0700"""

    def setUp(self):
        super().setUp()
        self.etc = Path(self.root, "etc-nyxus")
        self.etc.mkdir()
        self.marker = self.etc / "autotz.enabled"
        self.state = Path(self.root, "var", "autotz.state")
        self.env = {"PATH": "/usr/bin", "LANG": "C.UTF-8", "NYXUS_AUTOTZ_MARKER": str(self.marker),
                    "NYXUS_AUTOTZ_STATE": str(self.state), "HOME": self.root,
                    "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"}

    def tz(self, *args):
        r = subprocess.run([sys.executable, str(AUTOTZ)] + list(args), env=self.env,
                           capture_output=True, text=True, timeout=60)
        return r

    def status(self):
        r = self.tz("status", "--json")
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    def test_marker_readable(self):
        self.assertEqual((self.status()["enabled"], self.status()["state_source"]), (False, "marker"))
        self.marker.write_text("x")
        self.assertEqual((self.status()["enabled"], self.status()["state_source"]), (True, "marker"))

    def test_locked_folder_uses_published_state(self):
        self.marker.write_text("x")
        r = self.tz("publish-state")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(stat.S_IMODE(os.stat(self.state).st_mode), 0o644)
        self.assertIn("enabled=1", self.state.read_text())
        os.chmod(self.etc, 0o000)                        # what /etc/nyxus 0700 looks like to the user
        s = self.status()
        self.assertEqual((s["enabled"], s["state_source"]), (True, "published"))
        self.assertIn("automatic time zone: on", self.tz("status").stdout)

    def test_locked_folder_off_and_unknown(self):
        r = self.tz("publish-state")
        self.assertEqual(r.returncode, 0, r.stderr)
        os.chmod(self.etc, 0o000)
        self.assertEqual((self.status()["enabled"], self.status()["state_source"]), (False, "published"))
        self.state.unlink()
        self.assertEqual((self.status()["enabled"], self.status()["state_source"]), (False, "unknown"))

    def test_garbage_state_file(self):
        self.state.parent.mkdir()
        self.state.write_text("enabled=yes\n")
        os.chmod(self.etc, 0o000)
        self.assertEqual(self.status()["state_source"], "unknown")

    def test_publish_needs_root_without_override(self):
        env = dict(self.env)
        env.pop("NYXUS_AUTOTZ_STATE")
        r = subprocess.run([sys.executable, str(AUTOTZ), "publish-state"], env=env,
                           capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 3)
        self.assertIn("must run as root", r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
