#!/usr/bin/env python3
"""P0-LoginA (T-0015): greetd's TERM tears the greeter down at once, cage included.

bin/nyxus-greeter is run for real, unprivileged, in a scratch HOME/XDG_RUNTIME_DIR, with stand-ins for cage, qs,
nyxus-radial-greeter and squeekboard first on PATH (each records its pid). Once a layer is up, the greeter gets the
TERM greetd sends; it must exit 0 within a short bound AND take cage (and what runs in it) with it: no orphaned cage
holding the screen. Before the fix, TERM killed only a bash subshell (cage orphaned: quickshell layer) or was held off
until cage exited by itself (radial/regreet layers: the greeter hung).

    python3 tests/test_p0_logina_teardown.py        exit 0 = PASS
"""
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GREETER = REPO / "bin" / "nyxus-greeter"
ISO_GREETER = REPO / "iso-builder/profile/airootfs/usr/local/bin/nyxus-greeter"
BOUND = 1.0   # seconds; the real teardown is tens of ms, this leaves room for a loaded test machine

STUBS = {
    # cage: runs its client, records its own pid; TERM → TERM the client, wait for it, exit (as cage does)
    "cage": r'''#!/bin/bash
echo $$ > "$T/cage.pid"
[ "$1" = -s ] && shift; [ "$1" = -- ] && shift
"$@" & c=$!
trap 'kill -TERM $c 2>/dev/null; wait $c; exit 0' TERM INT
wait $c
''',
    "qs": r'''#!/bin/bash
echo $$ > "$T/qs.pid"
echo "Configuration Loaded"
exec sleep 300
''',
    "nyxus-radial-greeter": r'''#!/bin/bash
echo $$ > "$T/radial.pid"
exec sleep 300
''',
    "squeekboard": r'''#!/bin/bash
echo $$ > "$T/osk.pid"
exec sleep 300
''',
}


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    # a zombie is not "alive" for our purpose
    try:
        with open("/proc/%d/stat" % pid) as f:
            return f.read().split(")")[-1].split()[0] != "Z"
    except OSError:
        return False


class Teardown(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="logina."))
        self.addCleanup(self.cleanup)
        self.bin = self.t / "bin"
        self.bin.mkdir()
        for name, body in STUBS.items():
            (self.bin / name).write_text(body)
            (self.bin / name).chmod(0o755)
        (self.t / "home").mkdir()
        (self.t / "run").mkdir(mode=0o700)
        self.shell = self.t / "shell.qml"
        self.shell.write_text("// stand-in\n")
        self.proc = None

    def cleanup(self):
        # stop only what this test started: the greeter and the stand-ins whose pids they recorded
        if self.proc and self.proc.poll() is None:
            self.proc.kill()
            self.proc.wait()
        for f in self.t.glob("*.pid"):
            try:
                pid = int(f.read_text().split()[0])
                if alive(pid):
                    os.kill(pid, signal.SIGKILL)
            except (ValueError, ProcessLookupError, IndexError):
                pass
        shutil.rmtree(self.t)

    def start(self, script=GREETER, **env):
        e = {"PATH": "%s:/usr/bin:/bin" % self.bin, "HOME": str(self.t / "home"), "T": str(self.t),
             "XDG_RUNTIME_DIR": str(self.t / "run"), "QS_GREETER_SHELL": str(self.shell), "LC_ALL": "C"}
        e.update(env)
        self.proc = subprocess.Popen(["bash", str(script)], env=e, stdin=subprocess.DEVNULL,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def pid_of(self, name, timeout=15.0):
        f = self.t / (name + ".pid")
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if f.exists() and f.read_text().strip():
                return int(f.read_text().split()[0])
            if self.proc.poll() is not None:
                self.fail("the greeter exited (%s) before %s started; log:\n%s" % (self.proc.returncode, name, self.log()))
            time.sleep(0.02)
        self.fail("%s never started; log:\n%s" % (name, self.log()))

    def log(self):
        p = self.t / "run" / "nyxus-greeter" / "nyxus-greeter.log"
        return p.read_text() if p.exists() else "(no log)"

    def wait_log(self, needle, timeout=15.0):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            if needle in self.log():
                return
            time.sleep(0.02)
        self.fail("log never said %r:\n%s" % (needle, self.log()))

    def teardown_check(self, *names):
        pids = {n: self.pid_of(n) for n in ("cage",) + names}
        t0 = time.monotonic()
        self.proc.send_signal(signal.SIGTERM)          # what greetd sends to the greeter it started
        try:
            rc = self.proc.wait(timeout=BOUND + 4)
        except subprocess.TimeoutExpired:
            self.fail("the greeter did not exit within %.1fs of TERM (it waits for cage to leave by itself)" % (BOUND + 4))
        dt = time.monotonic() - t0
        self.assertEqual(rc, 0, self.log())
        self.assertLess(dt, BOUND, "teardown took %.3fs" % dt)
        left = [n for n, p in pids.items() if alive(p)]
        self.assertEqual(left, [], "still running after the greeter exited (orphaned): %s" % left)
        self.assertIn("got TERM (greetd teardown)", self.log())
        print("    teardown: %.0f ms (%s)" % (dt * 1000, ", ".join(pids)), file=sys.stderr)
        return dt

    def test_quickshell_layer(self):
        self.start()
        self.wait_log("quickshell (quickshell-")   # "… ready after Ns"
        self.teardown_check("qs")

    def test_radial_layer(self):
        self.start(QS_GREETER_SHELL=str(self.t / "missing.qml"))        # quickshell layers skip themselves
        self.teardown_check("radial")

    def test_osk_path(self):
        self.start(NYXUS_LOGIN_OSK="1")
        self.wait_log("quickshell (quickshell-")
        self.teardown_check("qs", "osk")

    def test_cage_that_ignores_term_is_killed(self):
        (self.bin / "cage").write_text(STUBS["cage"].replace("trap 'kill -TERM $c 2>/dev/null; wait $c; exit 0' TERM INT",
                                                             "trap '' TERM INT"))
        self.start()
        self.wait_log("quickshell (quickshell-")
        cage = self.pid_of("cage")
        t0 = time.monotonic()
        self.proc.send_signal(signal.SIGTERM)
        rc = self.proc.wait(timeout=10)
        dt = time.monotonic() - t0
        self.assertEqual(rc, 0)
        self.assertGreater(dt, 1.5, "it gave cage its 2 s")
        self.assertLess(dt, 4.0)
        time.sleep(0.1)
        self.assertFalse(alive(cage), "a cage that ignores TERM is KILLed, never left holding the screen")
        self.assertIn("ignored TERM for 2s", self.log())

    def test_iso_copy_is_the_same_file(self):
        self.assertEqual(GREETER.read_bytes(), ISO_GREETER.read_bytes())

    def test_osk_stays_off_by_default(self):
        self.assertIn('if [ "${NYXUS_LOGIN_OSK:-0}" != 1 ]', GREETER.read_text())


class SplashRule(unittest.TestCase):
    def test_splash_has_no_animation(self):
        conf = (REPO / "hypr/conf.d/nyxus-signature.conf").read_text()
        rules = [ln for ln in conf.splitlines() if ln.startswith("layerrule") and "nyxus-splash" in ln]
        self.assertTrue(any("no_anim on" in ln for ln in rules), rules)
        self.assertFalse(any("animation" in ln for ln in rules), rules)


if __name__ == "__main__":
    unittest.main(verbosity=2)
