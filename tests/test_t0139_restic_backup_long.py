#!/usr/bin/env python3
"""nyxus-restic-backup: a run killed or cut off part-way, and a month of old backups (the two longest checks).
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_t0139_restic_backup_long.py
"""
import importlib.util
import json
import os
import signal
import subprocess
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("rb_harness", Path(__file__).with_name("test_nyxus_restic_backup.py"))
rb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rb)


@unittest.skipUnless(rb.RESTIC, "restic not installed")
class ResticBackupLongTest(rb.Harness, unittest.TestCase):
    def test_06_killed_mid_run_and_drive_pulled(self):
        import ctypes
        ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)   # PR_SET_CHILD_SUBREAPER
        self.setup_repo()
        big = self.home / "Videos"
        big.mkdir()
        for i in range(60):
            (big / f"clip{i}.bin").write_bytes(os.urandom(1_000_000))
        datadir = Path(self.repo) / "data"

        def packs():
            return sum(1 for f in datadir.rglob("*") if f.is_file())
        self.edit_json(self.CONF, limit_upload_kib=10_000)      # 6 s of writing, so the kill is always mid-run
        # kill -9 the whole run part-way
        p = subprocess.Popen([rb.PY, str(rb.TOOL), "run", "--json"], env=self.env(), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, start_new_session=True)
        deadline = time.time() + 120
        while time.time() < deadline and not packs():
            time.sleep(0.02)
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
        self.assertTrue(packs())
        self.assertTrue(self.locks(), "the kill left no lock: it was not mid-run")
        self.edit_json(self.CONF, limit_upload_kib=0)
        # the orphaned restic is re-parented to us (child subreaper): reap it like init would,
        # or its zombie PID still looks alive and its lock never counts as stale
        deadline = time.time() + 10
        while time.time() < deadline:
            try:
                pid, _ = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                break
            if pid == 0:
                time.sleep(0.05)
        self.restic_direct("unlock")             # what the next run does first (stale locks only)
        c = self.restic_direct("check")
        self.assertEqual(c.returncode, 0, c.stdout + c.stderr)
        rc, out, pr = self.run_tool("run")      # stale lock cleared, run completes
        self.assertEqual(rc, 0, pr.stdout + pr.stderr)
        # drive pulled mid-run: the repo folder vanishes under restic
        for i in range(80):
            (big / f"more{i}.bin").write_bytes(os.urandom(1_000_000))
        before = packs()
        self.edit_json(self.CONF, limit_upload_kib=10_000)      # 8 s of writing, so the pull is always mid-run
        p = subprocess.Popen([rb.PY, str(rb.TOOL), "run", "--json"], env=self.env(), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        deadline = time.time() + 120
        while time.time() < deadline and packs() <= before:
            time.sleep(0.02)
        self.drive.rename(self.tmp / "pulled")   # the drive goes away while packs are being written
        out, err = p.communicate(timeout=300)
        self.assertEqual(p.returncode, 1, out + err)
        res = json.loads(out.strip().splitlines()[-1])
        self.assertFalse(res["ok"])
        self.assertTrue(res["message"])
        self.assertNotIn("Traceback", err)
        if self.drive.exists():
            # restic's local backend re-creates missing pack folders on the bare mount point;
            # that stray tree is never a usable repository (no config) and the next run refuses it
            self.assertFalse((self.drive / "restic-test" / "config").exists())
            rc, out, _ = self.run_tool("run")
            self.assertEqual(rc, 1)
            self.drive.rename(self.tmp / "stray-after-pull")
        (self.tmp / "pulled").rename(self.drive)
        # the run could not remove its own lock from a vanished drive; it is stale now (PID gone)
        u = self.restic_direct("unlock")
        self.assertEqual(u.returncode, 0, u.stderr)
        c = self.restic_direct("check", "--read-data")
        self.assertIn("no errors were found", c.stdout)
        self.assertEqual(c.returncode, 0, c.stdout + c.stderr)
        rc, st, _ = self.run_tool("status")
        self.assertFalse(st["last_attempt"]["ok"])
        self.assertTrue(st["problem"])
        self.edit_json(self.CONF, limit_upload_kib=0)
        rc, out, pr = self.run_tool("run")
        self.assertEqual(rc, 0, pr.stdout + pr.stderr)

    def test_07_retention(self):
        self.setup_repo()
        # 30 daily snapshots in the past, tagged like ours
        def one(d):
            ts = time.strftime("%Y-%m-%d 12:00:00", time.localtime(time.time() - d * 86400))
            return self.restic_direct("backup", str(self.home / "Documents"), "--tag", "nyxus", "--time", ts,
                                      "--host", "testhost")
        r = one(30)         # the first one alone: it makes restic's cache folder, which several at once trip over
        self.assertEqual(r.returncode, 0, r.stderr)
        with ThreadPoolExecutor(6) as pool:         # restic allows several at once; the order does not matter
            for r in pool.map(one, range(29, 0, -1)):
                self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(json.loads(self.restic_direct("snapshots", "--json").stdout)), 30)
        # one foreign snapshot (not ours): must survive retention
        r = self.restic_direct("backup", str(self.home / "proj"), "--tag", "other", "--host", "testhost")
        self.assertEqual(r.returncode, 0, r.stderr)
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(out["retention"]["ok"])
        self.assertTrue(out["retention"]["pruned"])
        snaps = json.loads(self.restic_direct("snapshots", "--json").stdout)
        ours = [s for s in snaps if "nyxus" in (s.get("tags") or [])]
        self.assertTrue(any("other" in (s.get("tags") or []) for s in snaps))
        # 7 daily + up to 4 weekly + up to 12 monthly over 30 days -> far fewer than 31
        self.assertLessEqual(len(ours), 7 + 4 + 2)
        self.assertGreaterEqual(len(ours), 7)
        c = self.restic_direct("check")
        self.assertEqual(c.returncode, 0, c.stderr)


if __name__ == "__main__":
    unittest.main()
