#!/usr/bin/env python3
"""tests/test_bt_scan.py — bt-scan.py against tests/fake_bluez_radio.py on a PRIVATE dbus-daemon
(bt-flyout-1204). Models Joseph's away-from-home evening: a paired JBL that is not in range, a stale
Govee object left from an earlier scan, real neighbours advertising, BT switched off and on.

Never touches the real adapter: the children get env -i style environments whose system/session bus
addresses point at nothing; bt-scan.py only ever gets NYXUS_BT_SCAN_BUS (the private bus).
Run:  python3 tests/test_bt_scan.py
"""
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SCAN = os.path.join(os.path.dirname(HERE), "bt-scan.py")
FAKE = os.path.join(HERE, "fake_bluez_radio.py")
AGENT = os.path.join(os.path.dirname(HERE), "bt-agent.py")
KEYB = "DC:2C:26:00:0B:03"
TV65 = "00:7D:3B:14:EC:F7"
JBL = "34:D0:B8:82:52:76"
STALE_GOVEE = "D4:AD:FC:7C:1E:00"
LIVE_GOVEE = "C7:01:AE:1B:44:6B"
BUDS = "A0:B1:C2:D3:E4:01"
PIXEL = "5C:11:22:33:44:88"


class Proc:
    def __init__(self, argv, env):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True, bufsize=1)
        self.log = []
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.p.stdout:
            try:
                self.log.append(json.loads(line))
            except ValueError:
                pass

    def send(self, o):
        self.p.stdin.write(json.dumps(o) + "\n")
        self.p.stdin.flush()

    def wait(self, pred, timeout=10, after=0):
        end = time.time() + timeout
        while time.time() < end:
            for i, o in enumerate(list(self.log)):
                if i >= after and pred(o):
                    return o
            time.sleep(0.03)
        raise AssertionError("timeout; last=%s" % self.log[-8:])

    def stop(self):
        try:
            self.p.stdin.close()
        except Exception:
            pass
        try:
            self.p.wait(3)
        except subprocess.TimeoutExpired:
            self.p.kill()


class ScanTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="btscan-")
        self.addr = "unix:path=" + os.path.join(self.dir, "bus")
        self.daemon = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--address=" + self.addr],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):
            if os.path.exists(os.path.join(self.dir, "bus")):
                break
            time.sleep(0.02)
        base = {"PATH": "/usr/bin", "HOME": self.dir, "LANG": "C.UTF-8",
                "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
                "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"}
        self.fake = Proc([sys.executable, "-u", FAKE, self.addr], dict(base, FAKE_BT_TEMP="4"))
        self.fake.wait(lambda o: o.get("ev") == "up")
        self.env = dict(base, NYXUS_BT_SCAN_BUS=self.addr, NYXUS_BT_SCAN_STALE="6")
        self.procs = []

    def scan(self, *args):
        p = Proc([sys.executable, "-u", SCAN] + list(args), self.env)
        self.procs.append(p)
        return p

    def tearDown(self):
        for p in self.procs:
            p.stop()
        self.fake.send({"cmd": "quit"})
        self.fake.stop()
        self.daemon.terminate()
        self.daemon.wait(3)
        shutil.rmtree(self.dir, ignore_errors=True)

    def seen(self, p):
        return {o["addr"]: o for o in p.log if o.get("ev") == "seen"}

    def test_away_scenario(self):
        s = self.scan("--timeout", "8")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True)
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == LIVE_GOVEE, timeout=6)
        got = self.seen(s)
        # the paired JBL is not in range: never "seen"; the stale Govee object is never "seen"
        self.assertNotIn(JBL, got)
        self.assertNotIn(STALE_GOVEE, got)
        # real neighbours are, with their signal; the far Govee is weak
        self.assertIn(BUDS, got)
        self.assertLess(got[LIVE_GOVEE]["rssi"], -88)
        self.assertGreater(got[BUDS]["rssi"], -60)
        # the Pixel walks closer (-80 -> -48): a fresh "seen" line carries the new signal
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == PIXEL and o["rssi"] > -60, timeout=8)
        # ... then stops advertising: it drops out ("removed" by BlueZ's temporary timeout or "stale")
        s.wait(lambda o: o.get("ev") == "lost" and o.get("addr") == PIXEL, timeout=14)
        # the session ends by itself (timeout) and the radio stops discovering
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is False and o.get("why") == "timeout", timeout=10)
        self.fake.wait(lambda o: o.get("ev") == "discovering" and o.get("on") is False)

    def test_retry_after_power_on(self):
        # BT switched off and straight back on (what Joseph did at 22:21): the first StartDiscovery lands in the
        # adapter's power-up window and fails NotReady. The old shell never retried; bt-scan must.
        self.fake.send({"cmd": "power", "on": False})
        self.fake.wait(lambda o: o.get("ev") == "powered" and o.get("on") is False)
        s = self.scan("--timeout", "20")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is False and o.get("why") == "off")
        self.fake.send({"cmd": "power", "on": True})
        # nothing to start until Powered=true; then it starts
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True, timeout=8)
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == BUDS, timeout=6)

    def test_notready_retried(self):
        # the adapter answers NotReady a few times (controller still coming up / resetting): the old shell
        # wrote `discovering = true` once and gave up; bt-scan retries until it is running
        self.fake.send({"cmd": "notready", "n": 3})
        time.sleep(0.2)
        s = self.scan("--timeout", "20")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True, timeout=8)
        retries = [o for o in s.log if o.get("ev") == "retry"]
        self.assertEqual(len(retries), 3, s.log)
        nr = [o for o in self.fake.log if o.get("ev") == "StartDiscovery" and o.get("result") == "org.bluez.Error.NotReady"]
        self.assertEqual(len(nr), 3)
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == BUDS, timeout=6)

    def test_power_off_loses_everything_and_stop_on_eof(self):
        s = self.scan("--timeout", "30")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == BUDS, timeout=6)
        self.fake.send({"cmd": "power", "on": False})
        s.wait(lambda o: o.get("ev") == "lost" and o.get("addr") == BUDS and o.get("why") in ("off", "removed"))
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is False)
        self.fake.send({"cmd": "power", "on": True})
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True, timeout=8, after=len(s.log) - 1)
        # closing the surface = stdin EOF: the session ends and the radio stops discovering
        s.stop()
        self.fake.wait(lambda o: o.get("ev") in ("client-gone", "StopDiscovery"), timeout=5)
        self.fake.send({"cmd": "dump"})
        d = self.fake.wait(lambda o: o.get("ev") == "dump")
        self.assertFalse(d["discovering"], d)

    def test_connected_jbl_is_live_truth(self):
        # coming home: the JBL connects; bt-scan has nothing to say about connection (Quickshell carries
        # Connected), but the device is now heard while scanning, i.e. in range.
        s = self.scan("--timeout", "20")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True)
        self.fake.send({"cmd": "connect", "addr": JBL})
        self.fake.send({"cmd": "rssi", "addr": JBL, "rssi": -58})
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == JBL and o.get("connected") is True, timeout=6)


    # ── S04-02: pairing ────────────────────────────────────────────────────
    def agent(self, timeout="40"):
        a = Proc([sys.executable, "-u", AGENT], dict(self.env, NYXUS_BT_AGENT_BUS=self.addr, NYXUS_BT_AGENT_TIMEOUT=timeout))
        self.procs.append(a)
        self.fake.wait(lambda o: o.get("ev") == "agent-default", timeout=8)
        return a

    def pair_events(self):
        return [o for o in self.fake.log if o.get("ev") in ("Pair", "Connect", "Disconnect", "StopDiscovery", "StartDiscovery")]

    def test_pair_justworks_pauses_discovery_then_resumes(self):
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == BUDS, timeout=6)
        s.send({"cmd": "pair", "addr": BUDS})
        s.send({"cmd": "pair", "addr": BUDS})           # the double tap / the other surface
        s.wait(lambda o: o.get("ev") == "op" and o.get("state") == "busy" and o.get("addr") == BUDS)
        s.wait(lambda o: o.get("ev") == "op" and o.get("kind") == "pair" and o.get("state") == "ok", timeout=10)
        pe = [o for o in self.fake.log if o.get("ev") == "Pair"]
        self.assertEqual(len(pe), 1, "Pair() must be sent once")
        self.assertFalse(pe[0]["while_discovering"], "Pair() sent while discovering")
        sets = [o for o in self.fake.log if o.get("ev") == "Set" and o.get("prop") == "Trusted"]
        self.assertTrue(sets and sets[0]["value"] is True, "paired device not trusted")
        self.fake.wait(lambda o: o.get("ev") == "paired" and o.get("addr") == BUDS)
        # discovery comes back after the operation
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True and o.get("why") == "started",
               timeout=8, after=[i for i, o in enumerate(s.log) if o.get("ev") == "op" and o.get("state") == "ok"][0])

    def test_pair_numeric_compare_through_the_agent(self):
        a = self.agent()
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == PIXEL, timeout=6)
        s.send({"cmd": "pair", "addr": PIXEL})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "confirm", timeout=8)
        self.assertEqual(str(req.get("code")).zfill(6), "482913")
        a.send({"cmd": "accept", "id": req["id"]})
        s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == PIXEL and o.get("state") == "ok", timeout=10)

    def test_pair_passkey_entry_and_display(self):
        a = self.agent()
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == KEYB, timeout=6)
        s.send({"cmd": "pair", "addr": KEYB})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "display_passkey", timeout=8)
        s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == KEYB and o.get("state") == "ok", timeout=12)
        # the sheet ends as PAIRED (BlueZ's Cancel() after success read "stopped pairing" before)
        d = a.wait(lambda o: o.get("ev") == "done" and o.get("id") == req["id"], timeout=5)
        self.assertEqual(d["result"], "paired")
        self.assertFalse([o for o in a.log if o.get("ev") == "cancel"], "a successful pairing was reported as cancelled")

    def test_pair_passkey_entry(self):
        a = self.agent()
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == "E4:5F:01:AA:20:07", timeout=6)
        s.send({"cmd": "pair", "addr": "E4:5F:01:AA:20:07"})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "passkey", timeout=8)
        a.send({"cmd": "passkey", "id": req["id"], "value": 123456})
        s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == "E4:5F:01:AA:20:07" and o.get("state") == "ok", timeout=12)
        self.fake.wait(lambda o: o.get("ev") == "agent-reply" and o.get("value") == 123456)

    def test_in_range_paired_device_stays_after_the_scan_ends(self):
        # aw/bt-1204b: "gone quiet" only counts while we listen; a paired device heard in range must not drop
        # into "Saved · not nearby" 35 s after the scan stopped, nor flicker out when a new scan starts
        s = self.scan("--timeout", "3")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True, timeout=6)
        self.fake.send({"cmd": "appear", "addr": JBL, "name": "JBL CINEMA SB580", "rssi": -61})
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == JBL, timeout=6)
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is False and o.get("why") == "timeout", timeout=8)
        time.sleep(8.5)                                   # > NYXUS_BT_SCAN_STALE (6) with nothing heard
        self.assertFalse([o for o in s.log if o.get("ev") == "lost" and o.get("addr") == JBL], "lost after the scan ended")
        n = len(s.log)
        self.fake.send({"cmd": "leave", "addr": JBL})     # now really gone: the next scan drops it, after its window
        s.send({"cmd": "scan", "secs": 30})
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True, timeout=6, after=n)
        time.sleep(1.5)
        self.assertFalse([o for o in s.log[n:] if o.get("ev") == "lost" and o.get("addr") == JBL], "dropped at once on rescan")
        s.wait(lambda o: o.get("ev") == "lost" and o.get("addr") == JBL and o.get("why") == "stale", timeout=10, after=n)

    def test_refused_code_is_cancelled_not_hung(self):
        a = self.agent()
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == PIXEL, timeout=6)
        s.send({"cmd": "pair", "addr": PIXEL})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "confirm", timeout=8)
        a.send({"cmd": "reject", "id": req["id"]})
        f = s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == PIXEL and o.get("state") == "fail", timeout=10)
        self.assertIn("Canceled", f.get("err", ""))

    def test_stranger_tv_times_out_cleanly(self):
        a = self.agent()
        s = self.scan("--timeout", "60")
        s.wait(lambda o: o.get("ev") == "seen" and o.get("addr") == TV65, timeout=6)
        s.send({"cmd": "pair", "addr": TV65})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "confirm", timeout=8)
        a.send({"cmd": "accept", "id": req["id"]})
        # the TV never confirms: BlueZ ends it with AuthenticationTimeout (fake: 10 s) — well inside our 120 s,
        # so the error is the device's, not "Did not receive a reply"
        f = s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == TV65 and o.get("state") == "fail", timeout=20)
        self.assertIn("AuthenticationTimeout", f.get("err", ""))

    def test_connect_absent_jbl_fails_in_words_and_never_while_scanning(self):
        s = self.scan("--timeout", "40")
        s.wait(lambda o: o.get("ev") == "scan" and o.get("on") is True)
        s.send({"cmd": "connect", "addr": JBL})
        f = s.wait(lambda o: o.get("ev") == "op" and o.get("addr") == JBL and o.get("state") == "fail", timeout=10)
        self.assertIn("page-timeout", f.get("err", ""))
        c = [o for o in self.fake.log if o.get("ev") == "Connect"]
        self.assertFalse(c[0]["while_discovering"])

    def test_incoming_just_works_asks_the_person(self):
        a = self.agent()
        self.scan("--timeout", "40")
        time.sleep(1.5)
        self.fake.send({"cmd": "incoming", "addr": JBL})
        req = a.wait(lambda o: o.get("ev") == "request" and o.get("kind") == "authorize", timeout=8)
        a.send({"cmd": "accept", "id": req["id"]})
        self.fake.wait(lambda o: o.get("ev") == "incoming-allowed")


if __name__ == "__main__":
    unittest.main(verbosity=2)
