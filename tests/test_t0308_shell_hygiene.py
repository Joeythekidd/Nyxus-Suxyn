#!/usr/bin/env python3
"""T-0308: Shell safety & hygiene checks (PRP-0519 nyxus-supernova urgency, PRP-0108 nyxus-launcher logging)."""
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
SUPERNOVA = REPO / "bin" / "nyxus-supernova"
LAUNCHER = REPO / "bin" / "nyxus-launcher"


class ShellHygiene(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="t0308-"))
        self.addCleanup(shutil.rmtree, self.t, True)
        self.home = self.t / "home"
        self.bin = self.t / "bin"
        self.run_dir = self.t / "run"
        (self.home / ".config" / "nyxus").mkdir(parents=True)
        self.bin.mkdir()
        self.run_dir.mkdir(mode=0o700)

    def _stub(self, name, body):
        f = self.bin / name
        f.write_text(body)
        f.chmod(0o755)
        return f

    def test_supernova_startup_notification_is_not_critical(self):
        """PRP-0519: nyxus-supernova must not send -u critical on normal startup."""
        src = SUPERNOVA.read_text()
        self.assertNotIn('"critical"', src, "nyxus-supernova must not pin a critical toast on normal start")
        log = self.t / "notify.log"
        self._stub("notify-send", '#!/bin/sh\nprintf "%s\\n" "$*" >> "' + str(log) + '"\n')
        self._stub("hyprctl", '#!/bin/sh\necho "{}"\n')
        self._stub("cava", '#!/bin/sh\nwhile :; do sleep 0.1; done\n')
        env = dict(os.environ, HOME=str(self.home), XDG_RUNTIME_DIR=str(self.run_dir),
                   PATH=str(self.bin) + ":" + os.environ.get("PATH", ""))
        p = subprocess.Popen([sys.executable, str(SUPERNOVA), "run"], env=env,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and (p.kill(), p.wait()))
        deadline = time.monotonic() + 10.0
        while time.monotonic() < deadline:
            if log.exists() and "ENGAGED" in log.read_text():
                break
            time.sleep(0.05)
        self.assertTrue(log.exists(), "startup notification was not sent")
        p.send_signal(signal.SIGTERM)
        p.wait(timeout=10)
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline and "disengaged" not in log.read_text():
            time.sleep(0.05)
        lines = log.read_text().splitlines()
        engaged = [ln for ln in lines if "ENGAGED" in ln]
        self.assertTrue(engaged, lines)
        self.assertIn("-u normal", engaged[0])
        self.assertNotIn("-u critical", engaged[0])

    def test_launcher_does_not_write_callers_log(self):
        """PRP-0108: bin/nyxus-launcher opens Start via qs ipc without appending to launcher-callers.log."""
        src = LAUNCHER.read_text()
        self.assertNotIn("launcher-callers.log", src)
        log = self.t / "qs.log"
        self._stub("qs", '#!/bin/sh\nprintf "%s\\n" "$*" >> "' + str(log) + '"\n')
        env = dict(os.environ, HOME=str(self.home),
                   PATH=str(self.bin) + ":" + os.environ.get("PATH", ""))
        r = subprocess.run([str(LAUNCHER), "--secret-arg"], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(log.read_text().strip(), "ipc call nyxus launcher")
        self.assertFalse((self.home / ".cache" / "nyxus" / "launcher-callers.log").exists())
        self.assertFalse((self.home / ".cache" / "nyxus").exists())


if __name__ == "__main__":
    unittest.main(verbosity=1)
