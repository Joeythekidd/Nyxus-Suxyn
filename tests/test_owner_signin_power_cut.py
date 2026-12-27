#!/usr/bin/env python3
"""The owner's sign-in step (scripts/owner-signin-1224.sh) is cut off at every single step, in and out: there is always a sign-in,
and always a way back. A file of its own because it takes a minute or two."""
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent; sys.path.insert(0, str(HERE))
import test_owner_signin as owner  # noqa: E402

REPO = owner.REPO


class PowerCut(owner.StandIn):
    def test_a_power_cut_at_any_moment(self):
        self.quick_composer(); new = (REPO / "bin/nyxus-greeter").read_bytes(); old = self.greeter.read_bytes(); n = 0
        while True:
            n += 1; self.assertLess(n, 200)
            if not self.cut(["--apply", "--startup"], n): break
            with self.subTest("apply cut at %d" % n):
                self.assertTrue(self.greeter.exists(), "there is no sign-in at all"); self.assertIn(self.greeter.read_bytes(), (old, new))
                if n % 2 and (self.r / "var/lib/nyxus/owner-steps/signin-1224/list").exists() and self.unit.exists():
                    self.start_up("after"); self.assertEqual(self.greeter.read_bytes(), old)      # by itself, at the next start
                if (self.r / "var/lib/nyxus/owner-steps/signin-1224").exists(): p = self.go("--undo"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                self.same()
        self.assertGreater(n, 15); full = n; n = 0
        while True:
            n += 1; self.assertLess(n, 200)
            if not self.cut(["--undo"], n): break
            with self.subTest("undo cut at %d" % n):
                self.assertTrue(self.greeter.exists(), "there is no sign-in at all"); self.assertIn(self.greeter.read_bytes(), (old, new))
                if (self.r / "var/lib/nyxus/owner-steps/signin-1224").exists(): p = self.go("--undo"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                self.same(); p = self.go("--apply", "--startup"); self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.same(); print("    cut at each of %d steps in and %d out" % (full - 1, n - 1))


if __name__ == "__main__":
    unittest.main()
