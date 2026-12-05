"""Q-023 hw-laptop: the Fn-lock target in BOTH halves of Settings > Hardware.

Run:  python3 -m unittest tests.test_q023_hwcaps_fn_lock -v

* bin/nyxus-hwcaps (user side) is run as a child process with a SEALED PATH (a stub
  folder only, never /usr/bin) and its NYXUS_HWCAPS_SYSROOT test seam pointing at a fake
  /sys under a scratch folder. In that mode its root route is sealed: the real pkexec and
  the real root helper can never be reached, only the stand-in this test names.
* libexec/nyxus-hwcaps-root (root side) takes no environment at all, so it is IMPORTED and
  its ROOT constant is set to the fake tree; main() then runs in this process. Nothing
  here needs root, pkexec, D-Bus or a password, and nothing outside the scratch tree is
  touched.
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

sys.dont_write_bytecode = True       # importing the root helper must not leave libexec/__pycache__
REPO = Path(__file__).resolve().parent.parent
USER = REPO / "bin" / "nyxus-hwcaps"
ROOTH = REPO / "libexec" / "nyxus-hwcaps-root"

# stand-ins on the sealed PATH: anything privileged that is reached gets logged and fails
SEALED = ("sudo", "pkexec", "run0", "doas", "systemctl", "busctl", "gdbus")
STUB = """#!/bin/sh
n=${{0##*/}}
printf '%s' "$n" >> "{log}"
for a in "$@"; do printf ' [%s]' "$a" >> "{log}"; done
printf '\\n' >> "{log}"
exit {rc}
"""
HOSTILE = ["2", "01", " 1", "1 ", "1\n", "-1", "", "1;rm", "../x", "true", "on", "0x1",
           "１", "1\x00", "x" * 65]
IDEAPAD_DEV = "sys/devices/pci0000:00/0000:00:1f.0/PNP0C09:00/VPC2004:00"
IDEAPAD_DRV = "sys/bus/platform/drivers/ideapad_acpi/VPC2004:00"
APPLE = "sys/module/hid_apple/parameters/fnmode"


def load_root_helper():
    loader = importlib.machinery.SourceFileLoader("nyxus_hwcaps_root_q023", str(ROOTH))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class Tree(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="q023-hwcaps-")).resolve()
        self.root = self.t / "root"
        self.root.mkdir()
        self.bin = self.t / "stub"
        self.bin.mkdir()
        self.log = self.t / "sealed.log"
        self.log.touch()
        for n in SEALED:
            p = self.bin / n
            p.write_text(STUB.format(log=self.log, rc=99))
            p.chmod(0o755)

    def tearDown(self):
        for p in self.t.rglob("*"):
            if not p.is_symlink():
                try:
                    p.chmod(0o700 if p.is_dir() else 0o600)
                except OSError:
                    pass
        shutil.rmtree(self.t)

    def node(self, rel, content):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)
        return p

    def ideapad(self, content="0\n"):
        """The real layout: the driver entry is a kernel symlink into /sys/devices."""
        n = self.node(IDEAPAD_DEV + "/fn_lock", content)
        drv = self.root / IDEAPAD_DRV
        drv.parent.mkdir(parents=True, exist_ok=True)
        drv.symlink_to(self.root / IDEAPAD_DEV)
        return n

    def sealed_calls(self):
        return self.log.read_text()


class UserSide(Tree):
    def run_user(self, *args, stand_in=None):
        env = {"PATH": str(self.bin), "HOME": str(self.t), "LANG": "C.UTF-8",
               "NYXUS_HWCAPS_SYSROOT": str(self.root)}
        if stand_in:
            env["NYXUS_HWCAPS_TEST_ROOTCMD"] = stand_in
        return subprocess.run([sys.executable, "-B", str(USER), *args], env=env,
                              capture_output=True, text=True, timeout=60)

    def probe(self):
        r = self.run_user("--json")
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)["fn_lock"]

    def test_absent_is_reported_not_guessed(self):
        self.assertEqual(self.probe(), {"present": False})
        r = self.run_user("set", "fn-lock", "1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("not available", r.stderr)

    def test_ideapad_read_and_write(self):
        p = self.ideapad("0\n")
        d = self.probe()
        self.assertEqual((d["present"], d["kind"], d["on"]), (True, "ideapad", False))
        self.assertEqual(self.run_user("set", "fn-lock", "1").returncode, 0)
        self.assertEqual(p.read_text(), "1")
        self.assertIs(self.probe()["on"], True)
        self.assertEqual(self.run_user("set", "fn-lock", "0").returncode, 0)
        self.assertEqual(p.read_text(), "0")
        self.assertEqual(self.sealed_calls(), "")

    def test_hid_apple_numbers(self):
        p = self.node(APPLE, "1\n")
        self.assertIs(self.probe()["on"], False)             # 1 = media keys first = lock off
        self.assertEqual(self.run_user("set", "fn-lock", "1").returncode, 0)
        self.assertEqual(p.read_text(), "2")                 # 2 = F-keys first = lock on
        self.assertIs(self.probe()["on"], True)
        self.assertEqual(self.run_user("set", "fn-lock", "0").returncode, 0)
        self.assertEqual(p.read_text(), "1")

    def test_hostile_values_refused_file_untouched(self):
        p = self.ideapad("1\n")
        for v in HOSTILE:
            if "\x00" in v:
                continue                                      # argv cannot carry NUL
            with self.subTest(v=v):
                r = self.run_user("set", "fn-lock", v)
                self.assertEqual(r.returncode, 2, r.stderr)
                self.assertEqual(p.read_text(), "1\n")
        self.assertEqual(self.sealed_calls(), "")

    def test_symlinked_node_refused(self):
        victim = self.node("etc/victim", "keep\n")
        n = self.root / "sys/module/hid_apple/parameters"
        n.mkdir(parents=True)
        (n / "fnmode").symlink_to(victim)
        r = self.run_user("set", "fn-lock", "1")
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(victim.read_text(), "keep\n")

    def test_root_route_sealed_in_test_mode(self):
        p = self.ideapad("0\n")
        p.chmod(0o444)                                        # needs root now
        r = self.run_user("set", "fn-lock", "1")
        self.assertEqual(r.returncode, 3)
        self.assertIn("root route sealed", r.stderr)
        self.assertEqual(self.sealed_calls(), "")             # pkexec never reached

    def test_root_route_hands_exact_argv_to_the_root_helper(self):
        p = self.ideapad("0\n")
        p.chmod(0o444)
        stand = self.bin / "root-stand-in"
        stand.write_text(STUB.format(log=self.log, rc=0))
        stand.chmod(0o755)
        r = self.run_user("set", "fn-lock", "1", stand_in=str(stand))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sealed_calls(),
                         "root-stand-in [/usr/local/libexec/nyxus-hwcaps-root] [set] [fn-lock] [1]\n")

    def test_hardened_route_kept(self):
        src = USER.read_text()
        self.assertIn('ADMIN_HELPER = "/usr/local/libexec/nyxus-hwcaps-root"', src)
        self.assertIn('PKEXEC = "/usr/bin/pkexec"', src)
        self.assertIn("subprocess.call([PKEXEC, ADMIN_HELPER, \"set\", target, str(value)])", src)
        for bad in ("sys.argv[0]", "__file__", "os.execv", "os.execvp"):
            self.assertNotIn(bad, src)                        # never re-runs itself as root


class RootSide(Tree):
    def setUp(self):
        super().setUp()
        self.h = load_root_helper()
        self.h.ROOT = str(self.root)

    def call(self, *argv):
        err = io.StringIO()
        with mock.patch.object(sys, "argv", ["nyxus-hwcaps-root", *argv]), redirect_stderr(err):
            try:
                rc = self.h.main()
            except SystemExit as e:
                rc = e.code
        return rc, err.getvalue()

    def test_production_root_is_fixed(self):
        src = ROOTH.read_text()
        self.assertIn('\nROOT = ""\n', src)
        for bad in ("os.environ", "getenv", "sys.path"):
            self.assertNotIn(bad, src)                        # takes no environment
        self.assertTrue(src.startswith("#!/usr/bin/python3 -I\n"))

    def test_ideapad_on_off(self):
        p = self.ideapad("0\n")
        self.assertEqual(self.call("set", "fn-lock", "1"), (0, ""))
        self.assertEqual(p.read_text(), "1\n")                # sysfs-style write, no create/trunc
        self.assertEqual(self.call("set", "fn-lock", "0")[0], 0)
        self.assertEqual(p.read_text()[0], "0")

    def test_hid_apple_mapping(self):
        p = self.node(APPLE, "1\n")
        self.assertEqual(self.call("set", "fn-lock", "1")[0], 0)
        self.assertEqual(p.read_text()[0], "2")
        self.assertEqual(self.call("set", "fn-lock", "0")[0], 0)
        self.assertEqual(p.read_text()[0], "1")

    def test_ideapad_preferred_and_only_one_node_written(self):
        p = self.ideapad("0\n")
        a = self.node(APPLE, "1\n")
        self.assertEqual(self.call("set", "fn-lock", "1")[0], 0)
        self.assertEqual((p.read_text()[0], a.read_text()), ("1", "1\n"))

    def test_hostile_values(self):
        p = self.ideapad("1\n")
        for v in HOSTILE:
            with self.subTest(v=v):
                rc, err = self.call("set", "fn-lock", v)
                self.assertEqual(rc, 2, err)
                self.assertEqual(p.read_text(), "1\n")

    def test_no_node(self):
        rc, err = self.call("set", "fn-lock", "1")
        self.assertEqual(rc, 1)
        self.assertIn("no Fn lock", err)

    def test_symlinked_node_refused(self):
        victim = self.node("etc/shadow", "keep\n")
        d = self.root / IDEAPAD_DEV
        d.mkdir(parents=True)
        (d / "fn_lock").symlink_to(victim)
        drv = self.root / IDEAPAD_DRV
        drv.parent.mkdir(parents=True)
        drv.symlink_to(d)
        rc, err = self.call("set", "fn-lock", "1")
        self.assertEqual(rc, 2)
        self.assertIn("not a regular file", err)
        self.assertEqual(victim.read_text(), "keep\n")

    def test_dangling_apple_link_refused(self):
        n = self.root / "sys/module/hid_apple/parameters"
        n.mkdir(parents=True)
        (n / "fnmode").symlink_to(self.root / "etc/newfile")
        rc, _ = self.call("set", "fn-lock", "1")
        self.assertNotEqual(rc, 0)
        self.assertFalse((self.root / "etc/newfile").exists())   # never O_CREAT

    def test_driver_dir_pointing_outside_devices_refused(self):
        victim = self.node("etc/VPC0000:00/fn_lock", "keep\n")
        drv = self.root / IDEAPAD_DRV
        drv.parent.mkdir(parents=True)
        drv.symlink_to(victim.parent)
        rc, err = self.call("set", "fn-lock", "1")
        self.assertEqual(rc, 2)
        self.assertIn("outside", err)
        self.assertEqual(victim.read_text(), "keep\n")

    def test_driver_dir_pointing_at_other_sysfs_file_refused(self):
        other = self.node("sys/devices/platform/evil/fn_lock", "keep\n")   # parent not VPC*
        drv = self.root / IDEAPAD_DRV
        drv.parent.mkdir(parents=True)
        drv.symlink_to(other.parent)
        rc, _ = self.call("set", "fn-lock", "1")
        self.assertEqual(rc, 2)
        self.assertEqual(other.read_text(), "keep\n")

    def test_apple_param_dir_swapped_refused(self):
        victim = self.node("sys/devices/x/fnmode", "keep\n")
        (self.root / "sys/module/hid_apple").mkdir(parents=True)
        (self.root / "sys/module/hid_apple/parameters").symlink_to(victim.parent)
        rc, _ = self.call("set", "fn-lock", "1")
        self.assertEqual(rc, 2)
        self.assertEqual(victim.read_text(), "keep\n")

    def test_path_tricks_in_target_and_argv(self):
        p = self.ideapad("0\n")
        for argv in (["set", "fn-lock/../fan", "1"], ["set", "../fn-lock", "1"], ["set", "fn-lock"],
                     ["set", "fn-lock", "1", "extra"], ["get", "fn-lock", "1"], ["set", "FN-LOCK", "1"]):
            with self.subTest(argv=argv):
                rc, _ = self.call(*argv)
                self.assertEqual(rc, 2)
                self.assertEqual(p.read_text(), "0\n")

    def test_other_targets_unchanged(self):
        rc, err = self.call("set", "nonsense", "1")
        self.assertEqual((rc, "unknown target" in err), (2, True))


if __name__ == "__main__":
    unittest.main(verbosity=2)
