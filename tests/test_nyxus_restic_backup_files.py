#!/usr/bin/env python3
"""nyxus-restic-backup: odd file names, odd places, files and drives that are not there.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_nyxus_restic_backup_files.py
"""
import fcntl
import importlib.util
import os
import subprocess
import sys
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("rb_harness", Path(__file__).with_name("test_nyxus_restic_backup.py"))
rb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rb)


@unittest.skipUnless(rb.RESTIC, "restic not installed")
class ResticBackupFilesTest(rb.Harness, unittest.TestCase):
    ODD = ["Scan [2024].txt", "[draft", "a]b", "x*y.txt", "xAy.txt", "what?.txt", "whatX.txt", "back\\slash.txt",
           "ends with space ", " starts with space", "$HOME", "$$ cash $.txt", "#hash", "!bang", "new\nline.txt",
           "Zażółć gęślą jaźń.txt", "e\u0301 (decomposed).txt", "日本語 写真.txt", "\U0001f5c4 box.txt",
           "quote'\".txt", "-dash", "n" * 255]

    def odd_files(self):
        d = self.home / "Odd [names] {x}"
        d.mkdir()
        for i, n in enumerate(self.ODD):
            (d / n).write_text(f"content {i} of {n}\n")
        return d

    def test_11_odd_names_restore_exactly_and_verify_passes(self):
        d = self.odd_files()
        self.setup_repo()
        rc, _, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        dest = self.tmp / "back"
        dest.mkdir()
        for n in self.ODD:
            rc, out, p = self.run_tool("restore", "latest", str(d / n), "--to", str(dest))
            self.assertEqual(rc, 0, f"{n!r}: {p.stdout}{p.stderr}")
            got = [f for f in Path(out["to"]).rglob("*") if f.is_file()]
            self.assertEqual([f.name for f in got], [n])                # this file and no look-alike
            self.assertEqual(got[0].read_bytes(), (d / n).read_bytes())
        rc, out, p = self.run_tool("restore", "latest", str(d), "--to", str(dest))
        self.assertEqual(rc, 0, p.stdout)
        self.assertEqual(sorted(os.listdir(Path(out["to"]) / str(d).lstrip("/"))), sorted(self.ODD))
        self.clear_notices()
        rc, v, p = self.run_tool("verify", "--path", str(d), "--sample", "500", "--work", str(self.tmp / "vw"))
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual(v["match"], len(self.ODD))
        self.assertEqual(self.notices(), [])
        self.assertEqual(list((self.tmp / "vw").iterdir()), [])         # a passing test leaves no copies behind

    def test_12_not_valid_text_names_are_no_false_alarm(self):
        raw = os.fsencode(str(self.home / "Documents")) + b"/caf\xe9.txt"
        with open(raw, "wb") as fh:
            fh.write(b"latin-1 name\n")
        self.setup_repo()
        rc, _, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        rc, v, p = self.run_tool("verify", "--path", str(self.home / "Documents"), "--sample", "500",
                                 "--work", str(self.tmp / "vw"))
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual(v["untestable_names"], 1)
        dest = self.tmp / "back"
        dest.mkdir()
        rc, out, p = self.run_tool("restore", "latest", str(self.home / "Documents"), "--to", str(dest))
        self.assertEqual(rc, 0, p.stdout)
        with open(os.fsencode(out["to"]) + raw, "rb") as fh:
            self.assertEqual(fh.read(), b"latin-1 name\n")

    def test_13_repo_path_with_odd_characters_is_still_kept_out_of_itself(self):
        self.repo = str(self.home / "My [USB] $HOME drive" / "restic*")
        Path(self.repo).parent.mkdir()
        self.setup_repo()
        rc, _, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue((Path(self.repo) / "config").is_file())
        self.assertFalse([x for x in self.snapshot_paths() if x and x.startswith(self.repo)])

    def test_14_password_with_outer_spaces_is_refused_before_anything_is_made(self):
        for pw in (" leading space pw", "trailing space pw ", "trailing tab pw\t", "nbsp at the end\u00a0"):
            rc, out, _ = self.run_tool("setup", "--repo", self.repo, stdin=pw + "\n")
            self.assertEqual(rc, 1, repr(pw))
            self.assertIn("start or end with a space", out["message"])
            self.assertFalse(Path(self.repo).exists())
            self.assertFalse((self.log / "keyring.secret").exists())
            self.assertFalse((self.home / self.CONF).exists())
        rc, _, p = self.run_tool("setup", "--repo", self.repo, stdin="inner spaces are fine\n")
        self.assertEqual(rc, 0, p.stdout)
        rc, _, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)

    def test_15_check_straight_after_a_killed_run(self):
        self.setup_repo()
        self.run_tool("run")
        # the lock a killed run leaves: this host, a process that no longer exists
        for i in range(60):
            (self.home / f"big{i}.bin").write_bytes(os.urandom(3_000_000))
        p = subprocess.Popen([rb.RESTIC, "backup", str(self.home)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             env=self.env(RESTIC_REPOSITORY=self.repo,
                                          RESTIC_PASSWORD_COMMAND=f"{self.stub}/secret-tool lookup x"))
        deadline = time.time() + 60
        while time.time() < deadline and not self.locks():
            time.sleep(0.01)
        p.kill()
        p.wait()
        self.assertTrue(self.locks(), "the kill left no lock: the test proves nothing")
        self.clear_notices()
        rc, out, pr = self.run_tool("check", "--subset", "100%")
        self.assertEqual(rc, 0, pr.stdout + pr.stderr)
        self.assertEqual(self.notices(), [])
        # while a backup runs, a check says so, and nothing is reported as a fault
        with (self.home / ".local/state/nyxus/restic-backup.lock").open("a+") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            rc, out, _ = self.run_tool("check")
            self.assertTrue(rc == 1 and out["busy"])
        self.assertEqual(self.notices(), [])

    def test_20_a_file_that_could_not_be_read_is_named(self):
        bad = self.home / "Documents" / "locked.txt"
        bad.write_text("x")
        bad.chmod(0)
        self.setup_repo()
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertEqual(out["unreadable_items"], [str(bad)])
        self.assertIn("NOT in the backup", out["message"])
        rc, st, _ = self.run_tool("status")
        self.assertIn(str(bad), st["problem"])
        bad.chmod(0o600)
        self.run_tool("run")
        rc, st, _ = self.run_tool("status")
        self.assertEqual(st["problem"], "")

    def test_25_a_drive_that_left_during_the_run_is_not_a_good_backup(self):
        """restic makes missing folders again on the bare mount point and can report success (test_06, now and then)."""
        self.setup_repo()
        self.run_tool("run")
        good = self.run_tool("status")[1]["last_success"]["snapshot"]
        (self.stub / "restic").unlink()
        (self.stub / "restic").write_text(f"""#!/bin/sh
{rb.RESTIC} "$@"; rc=$?
case "$*" in *"backup "*) /usr/bin/mv "{self.drive}" "{self.tmp}/pulled"; /usr/bin/mkdir "{self.drive}";; esac
exit $rc
""")
        (self.stub / "restic").chmod(0o755)
        (self.home / "Documents" / "new.txt").write_text("new\n")
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 1, p.stdout + p.stderr)
        self.assertIn("went away part-way", out["message"])
        self.assertIn("went away part-way", self.notices()[-1])
        rc, st, _ = self.run_tool("status")
        self.assertEqual(st["last_success"]["snapshot"], good)
        self.assertIn("went away part-way", st["problem"])


if __name__ == "__main__":
    unittest.main()
