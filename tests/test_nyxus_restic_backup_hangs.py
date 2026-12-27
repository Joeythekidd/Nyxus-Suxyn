#!/usr/bin/env python3
"""nyxus-restic-backup: a drive that stops answering, and two of its verbs at once.
Same sealed harness as test_nyxus_restic_backup.py; nothing real is touched.

    python3 -I tests/test_nyxus_restic_backup_hangs.py
"""
import importlib.util
import json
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
class ResticBackupHangsTest(rb.Harness, unittest.TestCase):
    # ── a drive or a machine that stops answering ──
    def hang(self, words):
        """restic never answers when its arguments hold `words`, and the tool's own wait for just that call
        (it must have one) is cut to a second, in a scratch copy of the tool."""
        self.wrap_restic(f'case " $* " in *" {words} "*) exec /usr/bin/sleep 600;; esac')
        src = rb.__dict__.setdefault("REAL_TOOL", rb.TOOL).read_text()
        copy = self.tmp / "tool"
        cut = f'''
_run, _restic = subprocess.run, restic
def _hangs(args):
    return {(" " + words + " ")!r} in " " + " ".join(args) + " "
def _cut_run(cmd, **k):
    if _hangs(cmd):
        assert k.get("timeout"), "no time limit"
        k["timeout"] = 1
    return _run(cmd, **k)
def restic(repo, args, **k):
    if _hangs(args):
        limits = [n for n in ("timeout", "quiet_limit") if k.get(n)]
        assert limits, "no time limit"
        k.update(dict.fromkeys(limits, 1))
    return _restic(repo, args, **k)
subprocess.run = _cut_run
'''
        self.assertIn('\nif __name__ == "__main__":', src)
        copy.write_text(src.replace('\nif __name__ == "__main__":', cut + '\nif __name__ == "__main__":', 1))
        rb.TOOL = copy
        self.addCleanup(setattr, rb, "TOOL", rb.REAL_TOOL)

    def slow(self, *args, **kw):
        rc, out, p = self.run_tool(*args, **kw)
        self.assertNotIn("Traceback", p.stderr)
        self.assertTrue(out, "no answer: " + p.stderr)
        return rc, out

    def test_36_a_hang_during_the_run_is_a_failed_run(self):
        good = self.ready()
        t = time.time() + 21 * 3600
        for i, (words, said) in enumerate((("unlock", "did not answer in time"), ("backup", "stopped answering part-way"),
                                           ("cat snapshot", "did not answer in time"))):
            with self.subTest(words):
                self.hang(words)
                self.clear_notices()
                self.edit_json(self.STATE, alerts={})
                when = str(t + i * 3600)
                rc, out = self.slow("run", "--if-due", "--quiet", NYXUS_RB_NOW=when)
                self.assertEqual(rc, 1)
                self.assertIn(said, out["message"])
                st = self.run_tool("status")[1]
                self.assertFalse(st["last_attempt"]["ok"])
                self.assertIn(said, st["problem"])
                self.assertEqual(st["last_success"]["snapshot"], good)
                self.assertEqual(len(self.notices()), 1, self.notices())

    def test_37_a_hang_after_the_run_keeps_the_good_backup(self):
        self.ready()
        for words in ("forget", "stats"):
            with self.subTest(words):
                self.hang(words)
                rc, out = self.slow("run")
                self.assertEqual(rc, 0, out)
                self.assertEqual(self.state()["last_success"]["snapshot"], out["snapshot"])
                self.assertEqual(out["retention"]["ok"], words != "forget")

    def test_38_a_hang_in_every_other_verb_is_answered(self):
        self.ready()
        dest = self.tmp / "back"
        dest.mkdir()
        docs = str(self.home / "Documents")
        for words, args in (("snapshots", ["snapshots"]), ("ls", ["ls", "latest", docs]), ("ls", ["verify"]),
                            ("restore", ["verify"]), ("unlock", ["check"]), ("check", ["check"]),
                            ("restore", ["restore", "latest", docs, "--to", str(dest), "--timeout", "9"])):
            with self.subTest(words=words, args=args):
                self.hang(words)
                rc, out = self.slow(*args)
                self.assertEqual(rc, 1)
                self.assertIn("did not answer in time", out["message"])
        # a health check that never got an answer found nothing wrong: no result, no alarm
        self.assertNotIn("last_check", self.state())
        self.assertEqual(self.notices(), [])
        self.assertEqual(list((self.home / ".cache/nyxus/restore-test").iterdir()), [])

    def test_39_a_hang_during_setup_creates_nothing(self):
        self.hang("cat config")
        rc, out = self.slow("setup", "--repo", self.repo, stdin=rb.PASSWORD + "\n")
        self.assertEqual(rc, 1)
        self.assertIn("did not answer in time", out["message"])
        self.assertFalse(Path(self.repo).exists())
        self.assertFalse((self.log / "keyring.secret").exists())

    def test_45_systemd_that_does_not_answer(self):
        self.hang("enable")
        sc = self.stub / "systemctl"
        sc.write_text(sc.read_text().replace('case "$*" in', 'case "$*" in *enable*) exec /usr/bin/sleep 600;; esac\ncase "$*" in', 1))
        rc, out = self.slow("schedule", "on")
        self.assertEqual(rc, 1)
        self.assertIn("did not answer", out["message"])

    # ── two at once ──
    def overlap(self, verb, first, second):
        """Run `first`, hold it at restic `verb`, run `second` whole, let `first` finish."""
        go, there = self.tmp / "go", self.tmp / "there"
        self.wrap_restic(f'case " $* " in *" {verb} "*) : > "{there}"; '
                         f'while [ ! -e "{go}" ]; do /usr/bin/sleep 0.05; done;; esac')
        p = subprocess.Popen([rb.PY, str(rb.TOOL), first, "--json"], env=self.env(), stdout=subprocess.PIPE, text=True)
        try:
            deadline = time.time() + 60
            while time.time() < deadline and not there.exists():
                time.sleep(0.02)
            self.assertTrue(there.exists())
            rc, out, q = self.run_tool(second)
        finally:
            go.touch()
            held = p.communicate(timeout=120)[0]
        self.assertEqual((rc, p.returncode), (0, 0), q.stdout + q.stderr + held)
        return json.loads(held.strip().splitlines()[-1]), out

    def test_40_a_backup_that_finishes_during_a_restore_test_stays_recorded(self):
        self.ready()
        (self.home / "zz").write_text("z")
        _, run = self.overlap("restore", "verify", "run")
        st = self.state()
        self.assertEqual(st["last_success"]["snapshot"], run["snapshot"])
        self.assertEqual(len(st["runs"]), 2)
        self.assertTrue(st["last_verify"]["ok"])

    def test_41_a_restore_test_that_finishes_during_a_backup_stays_recorded(self):
        self.ready()
        run, _ = self.overlap("forget", "run", "verify")
        st = self.state()
        self.assertTrue(st["last_verify"]["ok"])
        self.assertEqual(st["last_success"]["snapshot"], run["snapshot"])

    def test_42_check_while_another_program_uses_the_backup(self):
        self.ready()
        env = self.env(RESTIC_REPOSITORY=self.repo, RESTIC_PASSWORD_COMMAND=f"{self.stub}/secret-tool lookup x")
        p = subprocess.Popen([rb.RESTIC, "backup", "--stdin"], env=env, stdin=subprocess.PIPE,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)     # holds its lock till we close
        try:
            deadline = time.time() + 60
            while time.time() < deadline and not self.locks():
                time.sleep(0.02)
            lock = self.locks()
            self.assertTrue(lock)
            rc, out, _ = self.run_tool("check")
            self.assertEqual(self.locks(), lock)        # the other program's lock is left alone
        finally:
            p.stdin.close()
            p.wait()
        self.assertEqual(rc, 1)
        self.assertTrue(out.get("busy"), out)
        self.assertEqual(self.notices(), [])
        self.assertNotIn("last_check", self.state())
        self.assertEqual(self.run_tool("check")[0], 0)


if __name__ == "__main__":
    unittest.main()
