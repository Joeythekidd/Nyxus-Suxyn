#!/usr/bin/env python3
"""nyxus-restic-backup: a stop at an awkward moment, a clean-up that was killed, a new backup place.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_t0139_restic_backup_stops.py
"""
import importlib.machinery
import importlib.util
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
DAY = 86400

# runs the tool and sends it a signal the first time it gets to: <event> of <function>, or its <n>th line (only
# lines with STOP_TEXT in them are counted)
CHILD = r'''
import importlib.machinery, importlib.util, linecache, os, sys
sys.dont_write_bytecode = True
tool, sig, event, name, at = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], int(sys.argv[5])
loader = importlib.machinery.SourceFileLoader("rb_tool", tool)
m = importlib.util.module_from_spec(importlib.util.spec_from_loader("rb_tool", loader))
loader.exec_module(m)
n = 0


def trace(frame, ev, arg):
    global n
    if frame.f_code.co_filename != tool or frame.f_code.co_name != name:
        return None
    if ev == event and os.environ.get("STOP_TEXT", "") in linecache.getline(tool, frame.f_lineno):
        n += 1
        if n == at:
            print("SENT", file=sys.stderr, flush=True)
            os.kill(os.getpid(), sig)
    return trace


sys.settrace(trace)
sys.exit(m.main(sys.argv[6:]))
'''


@unittest.skipUnless(rb.RESTIC, "restic not installed")
class ResticBackupStopsTest(rb.Harness, unittest.TestCase):
    def stopped_at(self, event, name, *args, at=1, sig=signal.SIGTERM, **envx):
        p = subprocess.run([rb.PY, "-c", CHILD, str(rb.TOOL), str(int(sig)), event, name, str(at), *args, "--json"],
                           env=self.env(**envx), capture_output=True, text=True, timeout=30)
        self.assertNotIn("Traceback", p.stderr)
        return p

    def test_70_stopped_while_the_result_is_saved(self):
        good = self.ready()
        later = str(time.time() + 2 * DAY)
        p = self.stopped_at("call", "save_state", "run", "--if-due", "--quiet", NYXUS_RB_NOW=later)
        self.assertEqual(p.returncode, -signal.SIGTERM, p.stdout + p.stderr)
        st = self.state()
        self.assertTrue(st["last_attempt"]["ok"])
        self.assertNotEqual(st["last_success"]["snapshot"], good)
        rc, out, _ = self.run_tool("run", "--if-due", "--quiet", NYXUS_RB_NOW=later)
        self.assertEqual(out["message"], "Not due yet.")        # and it is not made a second time

    def test_71_a_failure_is_told_once_whenever_the_stop_comes(self):
        self.ready()
        self.wrap_restic('case " $* " in *" backup "*) echo "Fatal: input/output error" >&2; exit 1;; esac')
        state = (self.home / self.STATE).read_text()
        for event, name in (("call", "save_state"), ("return", "save_state"), ("call", "alert"),
                            ("call", "notify"), ("return", "notify")):
            with self.subTest(f"{event} {name}"):
                self.clear_notices()
                (self.home / self.STATE).write_text(state)
                p = self.stopped_at(event, name, "run", "--if-due", "--quiet", NYXUS_RB_NOW=str(time.time() + 2 * DAY))
                self.assertEqual(p.returncode, -signal.SIGTERM, p.stdout + p.stderr)
                self.assertIn("went away part-way", self.state()["last_attempt"]["error"])
                self.assertEqual(len(self.notices()), 1, self.notices())
                self.run_tool("run", "--if-due", "--quiet", NYXUS_RB_NOW=str(time.time() + 2.05 * DAY))
                self.assertEqual(len(self.notices()), 1, self.notices())

    def test_72_a_notification_that_was_ended_too_is_told_again(self):
        """Signing out ends notify-send together with the tool: nobody saw anything."""
        self.ready()
        self.wrap_restic('case " $* " in *" backup "*) echo "Fatal: input/output error" >&2; exit 1;; esac')
        ns = self.stub / "notify-send"
        says = ns.read_text()
        ns.write_text("#!/bin/sh\nkill -TERM $$\n")
        for day, text in ((2, None), (2.05, says)):
            if text:
                ns.write_text(text)
            self.run_tool("run", "--if-due", "--quiet", NYXUS_RB_NOW=str(time.time() + day * DAY))
        self.assertEqual(len(self.notices()), 1, self.notices())

    def test_73_stopped_in_the_first_lines(self):
        for sig in (signal.SIGTERM, signal.SIGINT):
            for at in range(1 if sig == signal.SIGTERM else 3, 14):
                with self.subTest(sig=sig.name, line=at):
                    p = self.stopped_at("line", "main", "excludes", at=at, sig=sig)
                    self.assertIn("SENT", p.stderr)
                    self.assertEqual(p.returncode, -sig, p.stdout + p.stderr)

    # ── the clean-up of a restore test ──
    def test_74_what_a_killed_clean_up_moved_is_removed_by_the_next_test(self):
        self.ready()
        work = self.home / ".cache/nyxus/restore-test/verify-20261201-101010"
        for i in (1, 2, 4):     # as a clean-up that was killed leaves it
            d = work / f"nyxus-tidy-{i}" / "me" / "Documents"
            d.mkdir(parents=True)
            (d / "tax.pdf").write_text("private")
        self.edit_json(self.STATE, restore_tests={str(work): work.stat().st_ino})
        self.assertEqual(self.run_tool("verify")[0], 0)
        self.assertFalse(work.exists())
        self.assertEqual(self.state()["restore_tests"], {})

    def test_76_a_restore_test_stopped_while_it_holds_the_state(self):
        """The tidying needs the state again: it must not wait for a lock this very program still holds."""
        self.ready()
        for text in ("fcntl.flock(fh", "yield st", "try:", "write_json(STATE_FILE, st)"):
            with self.subTest(text):
                p = self.stopped_at("line", "state_on_disk", "verify", STOP_TEXT=text)
                self.assertIn("SENT", p.stderr)
                self.assertEqual(p.returncode, -signal.SIGTERM, p.stdout + p.stderr)
                self.assertEqual(list((self.home / ".cache/nyxus/restore-test").iterdir()), [])
                self.assertEqual(self.state()["restore_tests"], {})

    # ── a new place ──
    def test_75_a_new_place_has_no_last_backup(self):
        good = self.ready()
        self.edit_json(self.CONF, min_free_gb=0)
        self.setup_repo_again(self.repo)            # the same place, for a new password entry: nothing is forgotten
        self.assertEqual(self.state()["last_success"]["snapshot"], good)
        self.repo = str(self.drive / "second")
        self.setup_repo()
        st = self.run_tool("status")[1]
        for k in ("last_success", "last_attempt", "last_check", "last_verify", "repo_size"):
            self.assertIsNone(st[k], k)
        rc, out, p = self.run_tool("run", "--if-due", "--quiet")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(out.get("snapshot"), out)       # not "Not due yet."
        # a new, empty drive at the same place
        Path(self.repo).rename(self.tmp / "old-drive")
        self.setup_repo()
        self.assertIsNone(self.run_tool("status")[1]["last_success"])

    def setup_repo_again(self, repo):
        rc, _, p = self.run_tool("setup", "--repo", repo, stdin=rb.PASSWORD + "\n")
        self.assertEqual(rc, 0, p.stdout + p.stderr)


if __name__ == "__main__":
    unittest.main()
