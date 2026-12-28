"""python3 tests/test_portal_owner.py — nyxus-portal-watch stays quiet while the shell owns the sign-in notice."""
import importlib.machinery, importlib.util, os, subprocess, sys, tempfile, time, unittest
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent / "bin" / "nyxus-portal-watch"


def load():
    loader = importlib.machinery.SourceFileLoader("pw", str(SRC))
    spec = importlib.util.spec_from_loader("pw", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


class Owner(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.t = Path(self.tmp.name)
        os.environ["XDG_RUNTIME_DIR"] = str(self.t)
        (self.t / "nyxus").mkdir()
        self.pw = load()
        self.procs = []

    def tearDown(self):
        for p in self.procs:
            p.kill()
            p.wait()
        self.tmp.cleanup()

    def marker(self, text):
        (self.t / "nyxus" / "portal-owner").write_text(text)

    def _wait_cmdline(self, pid, *needles, timeout=2.0):
        want = [n.encode() for n in needles]
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            try:
                cmd = Path(f"/proc/{pid}/cmdline").read_bytes()
                if all(w in cmd for w in want):
                    return
            except OSError:
                pass
            time.sleep(0.01)

    def watcher(self, *args):
        p = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)", *args])
        self.procs.append(p)
        self._wait_cmdline(p.pid, "time.sleep(60)", *args)
        return p

    def test_no_marker(self):
        self.assertFalse(self.pw.shell_owns_portal())

    def test_live_shell_watcher_owns_it(self):
        p = self.watcher("/x/net-io.py", "portal", "stream")
        self.marker("%d %d" % (p.pid, os.getpid()))
        self.assertTrue(self.pw.shell_owns_portal())

    def test_old_one_number_marker_does_not_count(self):
        p = self.watcher("/x/net-io.py", "portal", "stream")
        self.marker(str(p.pid))
        self.assertFalse(self.pw.shell_owns_portal())

    def test_wrong_parent_does_not_count(self):
        # the stream was re-parented (its shell crashed): the recorded parent is no longer its parent
        p = self.watcher("/x/net-io.py", "portal", "stream")
        other = self.watcher("unrelated")
        self.marker("%d %d" % (p.pid, other.pid))
        self.assertFalse(self.pw.shell_owns_portal())

    def test_orphaned_stream_does_not_count(self):
        """Q-034c repro: the shell is SIGKILLed, its stream lives on (no pdeathsig) re-parented: the
        stale marker must not silence the system notice."""
        import signal
        feed = self.t / "child.pid"
        shell = subprocess.Popen([sys.executable, "-c",
            "import subprocess, sys\n"
            "c = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(60)', '/x/net-io.py', 'portal', 'stream'])\n"
            "open(%r, 'w').write(str(c.pid))\n"
            "import time; time.sleep(60)\n" % str(feed)])
        for _ in range(50):
            if feed.exists() and feed.read_text():
                break
            time.sleep(0.1)
        child = int(feed.read_text())
        self._wait_cmdline(child, "/x/net-io.py", "portal", "stream")
        self.marker("%d %d" % (child, shell.pid))
        self.assertTrue(self.pw.shell_owns_portal())
        shell.send_signal(signal.SIGKILL)
        shell.wait()
        try:
            time.sleep(0.3)
            self.assertFalse(self.pw.shell_owns_portal(), "an orphaned stream must not own the portal notice")
        finally:
            try:
                os.kill(child, signal.SIGKILL)
            except OSError:
                pass

    def test_live_pid_that_is_something_else_does_not(self):
        p = self.watcher("unrelated")
        self.marker("%d %d" % (p.pid, os.getpid()))
        self.assertFalse(self.pw.shell_owns_portal())

    def test_dead_pid_does_not(self):
        p = self.watcher("/x/net-io.py", "portal")
        pid = p.pid
        p.kill()
        p.wait()
        self.marker("%d %d" % (pid, os.getpid()))
        self.assertFalse(self.pw.shell_owns_portal())

    def test_garbage_marker(self):
        for g in ("", "abc", "-5", "99999999999999999999", "5 abc", "1 1", "%d 1" % os.getpid(), "%d %d 7" % (os.getpid(), os.getppid())):
            self.marker(g)
            self.assertFalse(self.pw.shell_owns_portal(), g)

    def test_no_runtime_dir(self):
        del os.environ["XDG_RUNTIME_DIR"]
        self.assertFalse(self.pw.shell_owns_portal())

    def test_notice_is_skipped_when_owned_and_sent_when_not(self):
        rec = self.t / "calls"
        nb = self.t / "bin"
        nb.mkdir()
        (nb / "notify-send").write_text('#!/bin/sh\necho "$@" >> "%s"\n' % rec)
        (nb / "notify-send").chmod(0o755)
        old = os.environ["PATH"]
        os.environ["PATH"] = str(nb)
        try:
            p = self.watcher("/x/net-io.py", "portal", "stream")
            self.marker("%d %d" % (p.pid, os.getpid()))
            self.assertEqual(self.pw.notify_signin("http://a.test/"), "")
            self.assertFalse(rec.exists(), "no second toast while the shell owns the sign-in")
            self.marker("")
            self.pw.notify_signin("http://a.test/")
            self.assertTrue(rec.exists(), "the watcher still notifies when the shell is not there")
        finally:
            os.environ["PATH"] = old


if __name__ == "__main__":
    unittest.main(verbosity=1)
