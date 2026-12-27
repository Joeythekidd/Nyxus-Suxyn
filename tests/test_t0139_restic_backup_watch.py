#!/usr/bin/env python3
"""nyxus-restic-backup: a long healthy backup goes on, a hung one is stopped, and being stopped is tidy.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_t0139_restic_backup_watch.py
"""
import importlib.machinery
import importlib.util
import json
import os
import signal
import subprocess
import sys
import time
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("rb_harness", Path(__file__).with_name("test_nyxus_restic_backup.py"))
rb = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rb)
SFTP = next((p for p in ("/usr/lib/ssh/sftp-server", "/usr/lib/openssh/sftp-server") if os.path.exists(p)), None)
DAY = 86400


def alive(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
    except (FileNotFoundError, ProcessLookupError):
        return False


@unittest.skipUnless(rb.RESTIC, "restic not installed")
class ResticBackupWatchTest(rb.Harness, unittest.TestCase):
    def tool_with(self, *swaps):
        """A scratch copy of the tool with some of its text swapped."""
        text = rb.__dict__.setdefault("REAL_TOOL", rb.TOOL).read_text()
        for old, new in swaps:
            self.assertEqual(text.count(old), 1, old)
            text = text.replace(old, new)
        (self.tmp / "tool").write_text(text)
        rb.TOOL = self.tmp / "tool"
        self.addCleanup(setattr, rb, "TOOL", rb.REAL_TOOL)

    def quiet_limit(self, seconds):
        self.tool_with(("QUIET_LIMIT = 3600 ", f"QUIET_LIMIT = {seconds} "), ("IN_FLIGHT_KIB = 200 * 1024 ", "IN_FLIGHT_KIB = 0 "))

    def wait_until(self, what, why, seconds=60):
        deadline = time.time() + seconds
        while time.time() < deadline:
            if what():
                return
            time.sleep(0.02)
        self.fail(why)

    def start(self, *args, **envx):
        p = subprocess.Popen([rb.PY, str(rb.TOOL), *args, "--json"], env=self.env(**envx), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        return p

    def hold(self, verb, first=""):
        """restic runs `first`, says its process number and then never answers when asked for `verb`."""
        pid = self.tmp / "held.pid"
        pid.unlink(missing_ok=True)
        self.wrap_restic(f'case " $* " in *" {verb} "*) {first}\necho $$ > "{pid}.new"; /usr/bin/mv "{pid}.new" "{pid}"; '
                         'exec /usr/bin/sleep 600;; esac')
        return pid

    STATUS = '{"message_type":"status","seconds_elapsed":%s,"total_files":9,"files_done":%s,"total_bytes":9,"bytes_done":3}'

    def test_50_a_slow_backup_that_gets_further_is_never_stopped(self):
        self.setup_repo()
        self.quiet_limit(12)                            # enough for the real restic's start on a busy machine
        say = "\n".join(f"echo '{self.STATUS % (i, i)}'; /usr/bin/sleep 3" for i in range(6))
        self.wrap_restic(f'case " $* " in *" backup "*) {say};; esac')
        t = time.time()
        rc, out, p = self.run_tool("run", "--if-due", "--quiet")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertGreater(time.time() - t, 18)         # well past the limit
        self.assertEqual(self.state()["last_success"]["snapshot"], out["snapshot"])

    def test_51_a_backup_that_only_repeats_itself_is_hung(self):
        good = self.ready()
        self.quiet_limit(2)
        say = "\n".join(f"echo '{self.STATUS % (i, 4)}'; /usr/bin/sleep 0.2" for i in range(100))
        self.wrap_restic(f'case " $* " in *" backup "*) {say};; esac')
        t = time.time() + 21 * 3600
        for hour in range(2):
            rc, out, p = self.run_tool("run", "--if-due", "--quiet", NYXUS_RB_NOW=str(t + hour * 3600))
            self.assertEqual(rc, 1, p.stdout + p.stderr)
            self.assertIn("stopped answering part-way", out["message"])
        self.assertEqual(len(self.notices()), 1, self.notices())
        st = self.run_tool("status")[1]
        self.assertIn("stopped answering part-way", st["problem"])
        self.assertEqual(st["last_success"]["snapshot"], good)

    @unittest.skipUnless(SFTP, "no sftp-server here")
    def test_52_a_real_backup_whose_machine_freezes(self):
        """Real restic over real sftp: it goes on printing its status while the other side is frozen."""
        pidf = self.tmp / "sftp.pid"
        (self.stub / "ssh").write_text(f'#!/bin/sh\ncase "$*" in *sftp) echo $$ > "{pidf}"; exec {SFTP};; esac\nexit 0\n')
        (self.stub / "ssh").chmod(0o755)
        self.repo = f"sftp:me@box:{self.drive}/r"
        self.setup_repo(self.drive / "r")
        self.quiet_limit(12)
        self.edit_json(self.CONF, limit_upload_kib=8_000)       # 10 s of writing, so the freeze is always mid-run
        for i in range(80):
            (self.home / f"clip{i}.bin").write_bytes(os.urandom(1_000_000))
        p = self.start("run", "--if-due", "--quiet")
        frozen = None
        try:
            self.wait_until(lambda: any(f.is_file() for f in (self.drive / "r" / "data").rglob("*")), "nothing was written")
            frozen = int(pidf.read_text())
            os.kill(frozen, signal.SIGSTOP)
            out, err = p.communicate(timeout=60)
        finally:
            if frozen and alive(frozen):
                os.kill(frozen, signal.SIGKILL)
        self.assertEqual(p.returncode, 1, out + err)
        self.assertIn("stopped answering part-way", json.loads(out)["message"])
        self.assertEqual(len(self.notices()), 1, self.notices())
        self.edit_json(self.CONF, limit_upload_kib=0)
        rc, _, q = self.run_tool("run")                         # and the next run picks up
        self.assertEqual(rc, 0, q.stdout + q.stderr)

    def test_53_a_process_nobody_can_end_holds_nothing_up(self):
        """Waiting inside the kernel for a dead drive, a process survives even kill -9."""
        loader = importlib.machinery.SourceFileLoader("rb_tool", str(rb.TOOL))
        tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("rb_tool", loader))
        loader.exec_module(tool)
        tool.LOG_FILE = self.tmp / "log"
        self.wrap_restic("exec /usr/bin/sleep 600")
        tool.tool = lambda name: str(self.stub / name)
        real, made = subprocess.Popen, []

        class Popen(real):
            def __init__(self, *a, **k):
                super().__init__(*a, **k)
                made.append(self)

            def kill(self):
                pass
        subprocess.Popen = Popen
        try:
            t = time.monotonic()
            p = tool.restic(self.repo, ["unlock"], timeout=1)
        finally:
            subprocess.Popen = real
            for q in made:
                real.kill(q)
                q.wait()
                q.stdout.close()
                q.stderr.close()
        self.assertEqual((p.returncode, p.stderr), (tool.TIMED_OUT, tool.TOO_SLOW))
        self.assertLess(time.monotonic() - t, 30)
        self.assertIn("left behind", (self.tmp / "log").read_text())

    # ── being stopped (systemd, signing out, Settings closed) ──
    def test_54_a_backup_that_is_stopped_is_written_down(self):
        good = self.ready()
        pid = self.hold("backup")
        for days, notices in ((2, 0), (9, 1), (9, 1)):          # no news by itself; being overdue is, once a day
            pid.unlink(missing_ok=True)
            p = self.start("run", "--if-due", "--quiet", NYXUS_RB_NOW=str(time.time() + days * DAY))
            self.wait_until(pid.exists, "the backup never began")
            p.terminate()
            out, err = p.communicate(timeout=60)
            self.assertEqual(p.returncode, -signal.SIGTERM, out + err)
            self.assertNotIn("Traceback", err)
            self.assertFalse(alive(int(pid.read_text())), "restic was left running")
            self.assertEqual(len(self.notices()), notices, self.notices())
        st = self.run_tool("status")[1]
        self.assertIn("stopped before it finished", st["problem"])
        self.assertEqual(st["last_success"]["snapshot"], good)
        self.wrap_restic()
        self.assertEqual(self.run_tool("run")[0], 0)

    def test_59_stopped_at_the_moment_restic_starts(self):
        self.ready()
        pid = self.tmp / "started.pid"
        self.wrap_restic('case " $* " in *" backup "*) exec /usr/bin/sleep 600;; esac')
        self.tool_with(("\nclass Stopped(BaseException):", f'''
class _Popen(subprocess.Popen):
    def __init__(self, cmd, **k):
        super().__init__(cmd, **k)
        if "backup" in cmd:
            Path({str(pid)!r}).write_text(str(self.pid))
            os.kill(os.getpid(), signal.SIGTERM)       # before the caller has the process in its hands
subprocess.Popen = _Popen


class Stopped(BaseException):'''))
        rc, out, p = self.run_tool("run")
        restic = int(pid.read_text())
        left = alive(restic)
        if left:
            os.kill(restic, signal.SIGKILL)
        self.assertFalse(left, "restic was left running")
        self.assertEqual(rc, -signal.SIGTERM, p.stdout + p.stderr)
        self.assertIn("stopped before it finished", self.state()["last_attempt"]["error"])

    def test_55_stopped_while_tidying_up_the_backup_counts(self):
        self.setup_repo()
        pid = self.hold("forget")
        p = self.start("run")
        self.wait_until(pid.exists, "never got to the tidying")
        p.terminate()
        p.communicate(timeout=60)
        st = self.state()
        self.assertTrue(st["last_attempt"]["ok"])
        self.assertTrue(st["last_success"]["snapshot"])

    def test_56_a_stopped_restore_test_leaves_no_copies(self):
        self.ready()
        cache = self.home / ".cache/nyxus/restore-test"
        copies = lambda: [x for x in cache.rglob("*") if x.is_file()]
        for how in (signal.SIGTERM, signal.SIGKILL):
            with self.subTest(how=how.name):
                pid = self.hold("restore", f'{rb.RESTIC} "$@"')
                p = self.start("verify")
                self.wait_until(pid.exists, "nothing was restored")
                self.assertTrue(copies())
                if how == signal.SIGKILL:
                    # a second test meanwhile leaves the running one's copies alone ...
                    before = copies()
                    self.wrap_restic()
                    rc, _, q = self.run_tool("verify")
                    self.assertEqual(rc, 0, q.stdout + q.stderr)
                    self.assertEqual(copies(), before)
                p.send_signal(how)
                p.communicate(timeout=60)
                self.assertEqual(p.returncode, -how)
                if how == signal.SIGKILL:
                    os.kill(int(pid.read_text()), signal.SIGKILL)
                    self.assertTrue(copies())
                    # ... and the next one after that removes what the killed one could not
                    self.assertEqual(self.run_tool("verify")[0], 0)
                self.assertEqual(list(cache.iterdir()), [])
        self.assertEqual(self.state()["restore_tests"], {})

    def test_57_only_its_own_old_copies_are_removed(self):
        self.ready()
        mine = self.tmp / "verify-20261201-101010"
        mine.mkdir()
        (mine / "keep.txt").write_text("keep")
        link = self.tmp / "link"
        link.symlink_to(mine)
        # the same names, but not (any more) the folders those tests made
        self.edit_json(self.STATE, restore_tests={str(mine): 1, str(link): mine.stat().st_ino, str(self.tmp / "gone"): 5})
        self.assertEqual(self.run_tool("verify")[0], 0)
        self.assertEqual((mine / "keep.txt").read_text(), "keep")
        self.assertEqual(self.state()["restore_tests"], {})
        # a failed test keeps its copies to look at, and the next one does not take them away
        f = self.home / "Documents" / "letter.txt"
        t = f.stat()
        f.write_text("tampered\n")
        os.utime(f, (t.st_atime, t.st_mtime))
        rc, bad, _ = self.run_tool("verify", "--path", str(f))
        self.assertEqual(rc, 1)
        self.assertEqual(self.run_tool("verify", "--path", str(self.home / "proj"))[0], 0)
        self.assertTrue(any(x.is_file() for x in Path(bad["work"]).rglob("*")))

    def test_58_a_run_that_starts_as_another_one_ends(self):
        """What the other one wrote just before it let go of the lock must be seen, not written over."""
        self.setup_repo()
        self.tool_with(("        self.fh = open_lock(LOCK_FILE)\n", "        self.fh = open_lock(LOCK_FILE)\n"
                        "        write_json(STATE_FILE, {'last_success': {'when': stamp(), 'ok': True, 'snapshot': 'other'},"
                        " 'runs': []})\n"))
        rc, out, p = self.run_tool("run", "--if-due")
        self.assertEqual((rc, out["message"]), (0, "Not due yet."), p.stderr)
        (self.log / "keyring.secret").unlink()
        self.assertEqual(self.run_tool("run")[0], 1)
        self.assertEqual(self.state()["last_success"]["snapshot"], "other")


if __name__ == "__main__":
    unittest.main()
