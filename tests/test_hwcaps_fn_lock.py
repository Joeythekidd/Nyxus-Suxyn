#!/usr/bin/env python3
"""Q-023 hw-laptop: nyxus-hwcaps `fn-lock` target + the `fn_lock` block of --json, as the
Hardware page sees it. The helper lives in the BUILD SOURCE (bin/nyxus-hwcaps, with its own
full test tests/test_q023_hwcaps_fn_lock.py there, root side included); point $NYXUS_HWCAPS at
that copy. Never the one on PATH: an installed helper has no test seam and its root route is
real. Run with a SEALED PATH (an empty folder) and the helper's NYXUS_HWCAPS_SYSROOT seam on a
fake sysfs under a temp dir; in that mode the helper's root route is sealed too."""
import json, os, shutil, subprocess, sys, tempfile, unittest

HELPER = os.environ.get("NYXUS_HWCAPS", "")


def run(root, *args):
    env = {"PATH": os.path.join(root, ".sealed-path"), "HOME": root, "LANG": "C.UTF-8",
           "NYXUS_HWCAPS_SYSROOT": root}
    return subprocess.run([sys.executable, "-B", HELPER, *args], env=env, capture_output=True, text=True, timeout=60)


@unittest.skipUnless(HELPER and os.path.isfile(HELPER), "set NYXUS_HWCAPS to the build-source bin/nyxus-hwcaps")
class FnLock(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="hwcaps-fn-")

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def node(self, rel, content):
        p = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, "w").write(content)
        return p

    def probe(self):
        return json.loads(run(self.root, "--json").stdout)["fn_lock"]

    def test_absent_is_reported_not_guessed(self):
        self.assertEqual(self.probe(), {"present": False})

    def test_ideapad_read_and_write(self):
        p = self.node("sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/fn_lock", "0\n")
        d = self.probe()
        self.assertTrue(d["present"]); self.assertEqual(d["kind"], "ideapad"); self.assertIs(d["on"], False)
        self.assertEqual(run(self.root, "set", "fn-lock", "1").returncode, 0)
        self.assertEqual(open(p).read(), "1")
        self.assertIs(self.probe()["on"], True)
        self.assertEqual(run(self.root, "set", "fn-lock", "0").returncode, 0)
        self.assertEqual(open(p).read(), "0")

    def test_hid_apple_numbers(self):
        p = self.node("sys/module/hid_apple/parameters/fnmode", "1\n")
        self.assertIs(self.probe()["on"], False)             # 1 = media keys first = lock off
        self.assertEqual(run(self.root, "set", "fn-lock", "1").returncode, 0)
        self.assertEqual(open(p).read(), "2")                # 2 = F-keys first = lock on
        self.assertIs(self.probe()["on"], True)
        self.assertEqual(run(self.root, "set", "fn-lock", "0").returncode, 0)
        self.assertEqual(open(p).read(), "1")

    def test_bad_value_refused_and_file_untouched(self):
        p = self.node("sys/bus/platform/drivers/ideapad_acpi/VPC2004:00/fn_lock", "1\n")
        r = run(self.root, "set", "fn-lock", "banana")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(open(p).read(), "1\n")

    def test_unsupported_machine_write_says_so(self):
        r = run(self.root, "set", "fn-lock", "1")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("not available", r.stderr)


if __name__ == "__main__":
    unittest.main(verbosity=2)
