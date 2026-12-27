#!/usr/bin/env python3
"""nyxus-restic-backup: one notification per problem, overdue backups, the recovery note.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_nyxus_restic_backup_notices.py
"""
import importlib.util
import json
import os
import shutil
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
class ResticBackupNoticesTest(rb.Harness, unittest.TestCase):
    def test_16_missing_drive_one_notice(self):
        self.setup_repo()
        self.drive.rename(self.tmp / "away")
        # someone clicks Back up now: one answer
        rc, _, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertEqual(len(self.notices()), 1)
        self.assertIn("Backup did not run", self.notices()[0])
        self.assertIn("not plugged in", self.notices()[0])
        # the drive comes back: status stops blaming it without waiting for a run
        (self.tmp / "away").rename(self.drive)
        rc, st, _ = self.run_tool("status", "--probe")
        self.assertEqual(st["problem"], "")
        self.drive.rename(self.tmp / "away")
        # the hourly timer: quiet for a week, then one a day, even when no backup ever succeeded
        self.clear_notices()
        t = time.time()
        self.ticks(24, start=t + 3600)
        self.assertEqual(self.notices(), [])
        rc, _ = self.ticks(24, start=t + 7.5 * 86400)
        self.assertEqual(rc, 0)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("No backup for 7 days", self.notices()[0])
        self.assertIn("not plugged in", self.notices()[0])
        self.ticks(24, start=t + 8.6 * 86400)
        self.assertEqual(len(self.notices()), 2, self.notices())

    def test_17_wrong_password_one_notice(self):
        self.setup_repo()
        self.run_tool("run")
        (self.log / "keyring.secret").write_text("the wrong password entirely")
        self.clear_notices()
        t = time.time() + 21 * 3600
        rc, out = self.ticks(6, start=t)
        self.assertEqual(rc, 1)                  # a failed unit, hour after hour ...
        self.assertEqual(len(self.notices()), 1, self.notices())       # ... but said once
        self.assertIn("password in your keyring does not open this backup", self.notices()[0])
        # put right, then wrong again: that is news
        (self.log / "keyring.secret").write_text(rb.PASSWORD)
        rc, _ = self.ticks(1, start=t + 7 * 3600)
        self.assertEqual(rc, 0)
        (self.log / "keyring.secret").write_text("wrong once more")
        self.ticks(3, start=t + 40 * 3600)
        self.assertEqual(len(self.notices()), 2, self.notices())
        # an emptied keyring is for a person to fix, so the timer says it (once) as well
        (self.log / "keyring.secret").unlink()
        self.ticks(3, start=t + 50 * 3600)
        self.assertEqual(len(self.notices()), 3, self.notices())
        self.assertIn("not in your keyring", self.notices()[2])

    def test_18_low_space_one_notice(self):
        self.setup_repo()
        self.edit_json(self.CONF, min_free_gb=10 ** 9)
        self.ticks(6)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("free", self.notices()[0])

    def test_19_really_full_drive_one_notice(self):
        """A real filesystem that really runs out (a small tmpfs in a private user+mount namespace)."""
        un = shutil.which("unshare")
        if not un or subprocess.run([un, "-Urm", "true"], capture_output=True).returncode:
            self.skipTest("no unprivileged user namespaces here")
        (self.home / "movie.bin").write_bytes(os.urandom(60_000_000))
        script = """set -e
        /usr/bin/mount -t tmpfs -o size=30m none "$1"
        printf '%s\\n' "$5" | "$2" "$3" setup --repo "$4" --json
        sed -i 's/"min_free_gb": [0-9]*/"min_free_gb": 0/' "$HOME/.config/nyxus/restic-backup.json"
        for h in 0 1 2; do "$2" "$3" run --if-due --json || echo "rc=$?"; done
        """
        env = self.env(PATH=f"{self.stub}:/usr/bin")
        p = subprocess.run([un, "-Urm", "sh", "-c", script, "sh", str(self.drive), rb.PY, str(rb.TOOL), self.repo, rb.PASSWORD],
                           capture_output=True, text=True, env=env, timeout=900)
        self.assertEqual(p.stdout.count("rc=1"), 3, p.stdout + p.stderr)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("The backup drive is full", self.notices()[0])

    def test_21_quiet_leaves_the_answer_to_the_caller(self):
        """Settings runs `run --quiet` and shows the result itself: a second notification would be a repeat."""
        self.setup_repo()
        self.run_tool("run")
        (self.log / "keyring.secret").write_text("the wrong password entirely")
        rc, out, _ = self.run_tool("run", "--quiet")
        self.assertEqual(rc, 1)
        self.assertIn("does not open this backup", out["message"])
        self.assertEqual(self.notices(), [])
        # it has been said, so the hourly timer does not say it again
        rc, _ = self.ticks(2, start=time.time() + 21 * 3600)
        self.assertEqual(rc, 1)
        self.assertEqual(self.notices(), [])

    def test_22_set_up_by_an_older_version_and_never_backed_up(self):
        self.setup_repo()
        f = self.home / self.STATE
        if f.exists():
            st = json.loads(f.read_text())
            st.pop("configured_at", None)
            f.write_text(json.dumps(st))
        self.drive.rename(self.tmp / "away")
        t = time.time()
        self.ticks(2, start=t)
        self.assertEqual(self.notices(), [])
        self.ticks(3, start=t + 8 * 86400)
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.assertIn("never been backed up", self.notices()[0])

    def test_23_recovery_note_works_without_the_backup_machine(self):
        self.put_json(self.CONF, {"repo": "sftp:backup-pc:/mnt/drive/restic-home", "reach": {}})
        rc, out, p = self.run_tool("note")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertIn("backup machine itself is gone", out["text"])
        self.assertIn("the folder restic-home on that drive", out["text"])
        self.assertIn("restore latest --target ./restored\n", out["text"])       # everything, not only one path
        self.assertIn("(put a \\ before any of  \\ [ ] * ?  in the name)", out["text"])
        for place, folder in (("sftp:me@box:/x/r/", "the folder r on that drive"), ("sftp:box:r", "the folder r on that drive"),
                              ("sftp://me@box:22//x/r//", "the folder r on that drive"),
                              ("sftp:box:/", "the folder with the backup on that drive")):
            self.put_json(self.CONF, {"repo": place, "reach": {}})
            self.assertIn(folder, self.run_tool("note")[1]["text"], place)
        self.put_json(self.CONF, {"repo": self.repo})
        rc, out, p = self.run_tool("note")
        self.assertNotIn("backup machine", out["text"])

    def test_24_a_machine_name_is_never_read_as_an_ssh_option(self):
        ssh = self.stub / "ssh"
        ssh.write_text(rb.STUB_LOGGER.format(name="ssh", tail="exit 0"))
        ssh.chmod(0o755)
        self.put_json(self.CONF, {"repo": "sftp:-oProxyCommand=x:/mnt/drive/restic-home", "reach": {}})
        self.run_tool("status", "--probe")
        self.assertIn(" -- -oProxyCommand=x ", (self.log / "ssh.log").read_text())


if __name__ == "__main__":
    unittest.main()
