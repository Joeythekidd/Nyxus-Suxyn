#!/usr/bin/env python3
"""nyxus-restic-backup when this computer's own disk is full: the backup is still made, what is wrong is said
once, and nobody blames the backup drive. The "disk" is a small tmpfs in a private mount namespace (the file
starts itself again inside one); the real disk is never filled. Same sealed harness as test_nyxus_restic_backup.py.

    python3 -I tests/test_t0139_restic_backup_full.py
"""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("rb_harness", Path(__file__).with_name("test_nyxus_restic_backup.py"))
rb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rb)
DAY = 86400
FULL = "This computer's disk is full (not the backup drive). Make some room on it."
INSIDE = "NYXUS_TEST_OWN_MOUNTS"


@unittest.skipUnless(rb.RESTIC, "restic not installed")
@unittest.skipUnless(os.environ.get(INSIDE), "needs its own mount namespace (run the file itself; unshare must work)")
class FullHomeDiskTest(rb.Harness, unittest.TestCase):
    def setUp(self):
        super().setUp()
        self.mounted = False
        self.runtime = self.tmp / "run"
        self.runtime.mkdir(mode=0o700)
        old = self.tmp / "old-home"
        self.home.rename(old)
        self.home.mkdir()
        subprocess.run(["mount", "-t", "tmpfs", "-o", "size=20m", "tmpfs", str(self.home)], check=True)
        self.mounted = True
        shutil.copytree(old, self.home, dirs_exist_ok=True)
        self.good = self.ready()
        self.edit_json(self.CONF, min_free_gb=0)
        self.clear_notices()
        self.t0 = time.time()

    def tearDown(self):
        if self.mounted:
            subprocess.run(["umount", str(self.home)], check=True)
        super().tearDown()

    def env(self, **extra):
        return super().env(**{"XDG_RUNTIME_DIR": str(self.runtime), **extra})

    def fill(self):
        with open(self.home / ".fill", "ab", 0) as f:
            for n in (65536, 1):
                try:
                    while f.write(b"x" * n):
                        pass
                except OSError:
                    pass
        with self.assertRaises(OSError):
            (self.home / "one-more").write_text("x")
        (self.home / "one-more").unlink()

    def tick(self, day, **envx):
        t = time.time()
        rc, out, p = self.run_tool("run", "--if-due", "--quiet", NYXUS_RB_NOW=str(self.t0 + day * DAY), **envx)
        self.assertNotIn("Traceback", p.stderr)
        self.assertTrue(out.get("message"), "no answer")
        self.assertLess(time.time() - t, 60)        # restic would retry its cache for 15 minutes
        return rc, out

    def status(self, day):
        return self.run_tool("status", NYXUS_RB_NOW=str(self.t0 + day * DAY))[1]

    def snapshots(self):
        p = self.restic_direct("snapshots", "--json", "--no-cache")
        return [s["short_id"] for s in json.loads(p.stdout)]

    def test_60_drive_fine(self):
        self.fill()
        rc, out = self.tick(2)
        self.assertEqual(rc, 0, out)
        self.assertIn(FULL, out["message"])
        self.assertIn(out["snapshot"], self.snapshots())
        self.assertNotIn(str(self.home / ".aws/credentials"),
                         self.restic_direct("ls", "latest", "--no-cache").stdout.splitlines())
        self.assertEqual(self.tick(2.05)[1]["message"], "Not due yet.")     # it knows although nothing could be saved
        self.assertEqual(self.tick(3.5)[0], 0)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn(FULL, self.notices()[0])
        st = self.status(3.6)
        self.assertEqual(st["problem"], FULL)
        self.assertEqual(st["last_success"]["snapshot"], self.snapshots()[-1])
        self.assertFalse(st["overdue"])
        # room again: said no more, and everything is back in its own place
        (self.home / ".fill").unlink()
        self.assertEqual(self.status(3.7)["problem"], "")
        self.tick(3.8)
        self.assertEqual(self.state()["last_success"]["snapshot"], st["last_success"]["snapshot"])
        self.assertEqual([f.name for f in (self.runtime / "nyxus").iterdir() if f.name.endswith(".json")], [])

    def test_61_drive_away(self):
        self.drive.rename(self.tmp / "away")
        self.fill()
        for day in (2, 2.05, 2.1):
            rc, out = self.tick(day)
            self.assertEqual((rc, out["skipped"]), (0, True))
            self.assertIn("not plugged in", out["message"])
            self.assertIn(FULL, out["message"])
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn(FULL, self.notices()[0])
        self.clear_notices()
        for day in (8, 8.05, 9.1):      # the notice that no backup was made still comes, once a day
            self.tick(day)
        self.assertEqual([n.split("No backup for ")[1][:6] for n in self.notices()], ["8 days", "9 days"])
        self.assertIn(FULL, self.notices()[0])
        st = self.status(9.2)
        self.assertIn(FULL, st["problem"])
        self.assertTrue(st["overdue"])

    def test_62_backup_failing(self):
        self.wrap_restic('case " $* " in *" backup "*) echo "Fatal: input/output error" >&2; exit 1;; esac')
        self.fill()
        for day in (2, 2.05, 2.1):
            rc, out = self.tick(day)
            self.assertEqual(rc, 1)
            self.assertIn("went away part-way", out["message"])
            self.assertIn(FULL, out["message"])
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("went away part-way", self.notices()[0])
        self.assertIn(FULL, self.notices()[0])
        self.clear_notices()
        self.tick(8)
        self.tick(8.05)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("No backup for 8 days", self.notices()[0])
        st = self.status(8.1)
        self.assertIn("went away part-way", st["problem"])
        self.assertIn(FULL, st["problem"])
        self.assertEqual(st["last_success"]["snapshot"], self.good)

    def test_63_restore_test(self):
        for what in ("0 bytes free", "a little room, less than the copies need"):
            with self.subTest(what):
                if what.startswith("a"):
                    (self.home / ".fill").unlink()
                    (self.home / "big.bin").write_bytes(os.urandom(8_000_000))
                    self.assertEqual(self.run_tool("run")[0], 0)
                    (self.home / ".fill2").write_bytes(b"x" * 6_000_000)
                else:
                    self.fill()
                rc, out, p = self.run_tool("verify")
                self.assertNotIn("Traceback", p.stderr)
                self.assertEqual((rc, out["message"]), (1, FULL))
                cache = self.home / ".cache/nyxus/restore-test"
                self.assertEqual(list(cache.iterdir()) if cache.exists() else [], [])

    def test_64_nowhere_at_all_to_write(self):
        """Not even a place for the marker: still an answer and a notification."""
        self.fill()
        nowhere = {"XDG_RUNTIME_DIR": str(self.home / "none"), "TMPDIR": str(self.home / "none")}
        rc, out = self.tick(2, **nowhere)
        self.assertEqual((rc, out["message"]), (1, FULL))       # without its list nothing would be left out
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn(FULL, self.notices()[0])
        self.assertEqual(self.snapshots(), [self.good])
        self.assertEqual(self.run_tool("status", **nowhere)[1]["problem"], FULL)

    def test_65_the_other_commands_answer_and_break_nothing(self):
        conf = (self.home / self.CONF).read_text()
        note = self.home / ".local/state/nyxus/restic-backup-recovery-note.txt"
        text = note.read_text()
        self.fill()
        for args, stdin in ((("set", "include-music", "off"), None), (("note",), None),
                            (("setup", "--repo", self.repo), rb.PASSWORD + "\n")):
            rc, out, p = self.run_tool(*args, stdin=stdin)
            self.assertNotIn("Traceback", p.stderr)
            self.assertEqual((rc, out["message"]), (1, FULL), args)
        self.assertEqual((self.home / self.CONF).read_text(), conf)
        self.assertEqual(note.read_text(), text)
        self.assertEqual(self.run_tool("snapshots")[0], 0)

    def test_66_it_fills_up_during_the_backup(self):
        """Room at the start; then restic cannot write its cache."""
        cache = self.home / ".cache/restic/x/data/01/tmp-1"
        self.wrap_restic(f'case " $* " in *" --no-cache "*) ;; *" backup "*) '
                         f'echo "Fatal: unable to save snapshot: Copy: write {cache}: no space left on device" >&2; exit 1;; esac')
        rc, out = self.tick(2)
        self.assertEqual(rc, 0, out)
        self.assertIn(FULL, out["message"])
        self.assertIn(out["snapshot"], self.snapshots())
        self.assertEqual(len(self.notices()), 1, self.notices())


if __name__ == "__main__":
    if not os.environ.get(INSIDE) and shutil.which("unshare"):
        with tempfile.TemporaryDirectory() as d:
            ok = subprocess.run(["unshare", "-rm", "mount", "-t", "tmpfs", "tmpfs", d], capture_output=True).returncode == 0
        if ok:
            os.environ[INSIDE] = "1"
            os.execvp("unshare", ["unshare", "-rm", sys.executable, "-I", os.path.abspath(__file__), *sys.argv[1:]])
    unittest.main()
