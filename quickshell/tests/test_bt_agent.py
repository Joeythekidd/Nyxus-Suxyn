#!/usr/bin/env python3
"""tests/test_bt_agent.py — bt-agent.py against a fake BlueZ on a PRIVATE dbus-daemon (audit B2).

Never touches the real adapter, the system bus, rfkill or bluetoothctl: both bus addresses handed to the
children are private / dead, and bt-agent.py only ever gets NYXUS_BT_AGENT_BUS.
Run:  python3 tests/test_bt_agent.py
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
AGENT = os.path.join(os.path.dirname(HERE), "bt-agent.py")
FAKE = os.path.join(HERE, "fake_bluez.py")
D1, D2, D3, D4 = ("dev_AA_BB_CC_DD_EE_0%d" % i for i in (1, 2, 3, 4))


class Proc:
    """A child speaking JSON lines; a reader thread queues what it prints."""

    def __init__(self, argv, env):
        self.p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True, bufsize=1)
        self.q = queue.Queue()
        self.log = []
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.p.stdout:
            try:
                o = json.loads(line)
            except ValueError:
                continue
            self.log.append(o)
            self.q.put(o)

    def send(self, o):
        self.p.stdin.write(json.dumps(o) + "\n")
        self.p.stdin.flush()

    def wait(self, pred, timeout=8):
        end = time.time() + timeout
        while time.time() < end:
            for o in list(self.log):
                if pred(o) and not o.get("_seen_" + str(id(pred))):
                    return o
            time.sleep(0.02)
        raise AssertionError("timeout waiting; log=%s" % self.log[-6:])

    def take(self, pred, timeout=8):
        """Like wait, but consumes the matching event so a repeated wait sees the next one."""
        end = time.time() + timeout
        while time.time() < end:
            for i, o in enumerate(self.log):
                if pred(o):
                    del self.log[i]
                    return o
            time.sleep(0.02)
        raise AssertionError("timeout waiting; log=%s" % self.log[-6:])

    def stop(self):
        try:
            self.p.stdin.close()
        except Exception:
            pass
        try:
            self.p.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.p.terminate()


class BtAgentTest(unittest.TestCase):
    timeout = "3"

    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.mkdtemp(prefix="btagent-")
        cls.addr = "unix:path=%s/bus" % cls.dir
        cls.bus = subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--address=" + cls.addr],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):
            if os.path.exists(cls.dir + "/bus"):
                break
            time.sleep(0.05)
        cls.env = {"PATH": os.environ.get("PATH", ""), "HOME": cls.dir,
                   "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
                   "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
                   "NYXUS_BT_AGENT_BUS": cls.addr, "NYXUS_BT_AGENT_TIMEOUT": cls.timeout}

    @classmethod
    def tearDownClass(cls):
        cls.bus.terminate()
        cls.bus.wait()
        shutil.rmtree(cls.dir, ignore_errors=True)

    def setUp(self):
        self.fake = Proc([sys.executable, FAKE, self.addr], self.env)
        self.fake.wait(lambda o: o.get("ev") == "up")
        self.agent = Proc([sys.executable, AGENT], self.env)
        self.agent.wait(lambda o: o.get("ev") == "status" and o.get("registered") is True)

    def tearDown(self):
        self.agent.stop()
        self.fake.send({"cmd": "quit"})
        self.fake.stop()

    def call(self, method, device=None, args=(), tag=None):
        self.fake.send({"call": method, "device": device, "args": list(args), "tag": tag or method})

    def request(self):
        return self.agent.take(lambda o: o.get("ev") == "request")

    def result(self, tag):
        return self.fake.take(lambda o: o.get("tag") == tag and o.get("ev") in ("reply", "error"))

    # ---- registration ----------------------------------------------------------------
    def test_registers_default_keyboarddisplay(self):
        r = self.fake.take(lambda o: o.get("ev") == "registered")
        self.assertEqual(r["capability"], "KeyboardDisplay")
        self.assertEqual(r["path"], "/org/nyxus/BtAgent")
        self.fake.take(lambda o: o.get("ev") == "default")

    def test_reregisters_when_bluez_reappears(self):
        self.fake.take(lambda o: o.get("ev") == "registered")
        self.fake.send({"cmd": "vanish"})
        self.agent.take(lambda o: o.get("ev") == "status" and o.get("bluez") is False)
        self.fake.send({"cmd": "appear"})
        self.fake.take(lambda o: o.get("ev") == "registered")
        self.agent.take(lambda o: o.get("ev") == "status" and o.get("registered") is True)

    def test_release_reregisters(self):
        self.fake.take(lambda o: o.get("ev") == "registered")
        self.fake.send({"cmd": "release"})
        self.agent.take(lambda o: o.get("ev") == "released")
        self.fake.take(lambda o: o.get("ev") == "registered", timeout=8)

    def test_waits_for_the_bus(self):
        a = Proc([sys.executable, AGENT], dict(self.env, NYXUS_BT_AGENT_BUS="unix:path=%s/late" % self.dir))
        a.wait(lambda o: o.get("ev") == "status" and o.get("registered") is False)
        a.stop()

    # ---- every method ----------------------------------------------------------------
    def test_request_confirmation_accept(self):
        self.call("RequestConfirmation", D1, [123456])
        r = self.request()
        self.assertEqual((r["kind"], r["code"], r["name"], r["address"], r["icon"]),
                         ("confirm", "123456", "Joey's Pods", "AA:BB:CC:DD:EE:01", "audio-headphones"))
        self.assertTrue(r["device"].endswith(D1))
        self.agent.send({"cmd": "accept", "id": r["id"]})
        self.assertEqual(self.result("RequestConfirmation")["ev"], "reply")
        self.assertEqual(self.agent.take(lambda o: o.get("ev") == "done")["result"], "accepted")

    def test_confirmation_leading_zeros(self):
        self.call("RequestConfirmation", D1, [42])
        self.assertEqual(self.request()["code"], "000042")

    def test_request_confirmation_reject(self):
        self.call("RequestConfirmation", D1, [654321])
        r = self.request()
        self.agent.send({"cmd": "reject", "id": r["id"]})
        e = self.result("RequestConfirmation")
        self.assertEqual((e["ev"], e["err"]), ("error", "org.bluez.Error.Rejected"))

    def test_request_pin_code(self):
        self.call("RequestPinCode", D4)
        r = self.request()
        self.assertEqual(r["kind"], "pin")
        self.agent.send({"cmd": "pin", "id": r["id"], "value": ""})        # empty is refused, request stays
        self.agent.take(lambda o: o.get("ev") == "error")
        self.agent.send({"cmd": "pin", "id": r["id"], "value": "0000"})
        v = self.result("RequestPinCode")
        self.assertEqual((v["ev"], v["value"]), ("reply", "0000"))

    def test_request_passkey(self):
        self.call("RequestPasskey", D2)
        r = self.request()
        self.assertEqual(r["kind"], "passkey")
        self.agent.send({"cmd": "passkey", "id": r["id"], "value": 1234567})  # 7 digits: refused
        self.agent.take(lambda o: o.get("ev") == "error")
        self.agent.send({"cmd": "passkey", "id": r["id"], "value": 7})
        v = self.result("RequestPasskey")
        self.assertEqual((v["ev"], v["value"]), ("reply", 7))

    def test_display_passkey_progress_and_dismiss(self):
        self.call("DisplayPasskey", D2, [482913, 0])
        r = self.request()
        self.assertEqual((r["kind"], r["code"], r["entered"]), ("display_passkey", "482913", 0))
        for n in (1, 3, 6):
            self.call("DisplayPasskey", D2, [482913, n], tag="dp%d" % n)
            p = self.agent.take(lambda o: o.get("ev") == "progress")
            self.assertEqual((p["id"], p["entered"]), (r["id"], n))
        self.agent.send({"cmd": "dismiss", "id": r["id"]})
        self.assertEqual(self.agent.take(lambda o: o.get("ev") == "done")["result"], "cancelled")

    def test_display_passkey_replaced_by_confirmation(self):
        self.call("DisplayPasskey", D2, [111111, 0])
        a = self.request()
        self.call("RequestConfirmation", D2, [111111])
        self.assertEqual(self.agent.take(lambda o: o.get("ev") == "done")["result"], "replaced")
        self.assertEqual(self.request()["kind"], "confirm")
        self.assertNotEqual(a["id"], 0)

    def test_display_pin_code(self):
        self.call("DisplayPinCode", D4, ["8372"])
        r = self.request()
        self.assertEqual((r["kind"], r["code"]), ("display_pin", "8372"))

    def test_request_authorization(self):
        self.call("RequestAuthorization", D3)
        r = self.request()
        self.assertEqual((r["kind"], r["name"]), ("authorize", "Galaxy S24"))
        self.agent.send({"cmd": "accept", "id": r["id"]})
        self.assertEqual(self.result("RequestAuthorization")["ev"], "reply")

    def test_authorize_service(self):
        self.call("AuthorizeService", D1, ["0000110b-0000-1000-8000-00805f9b34fb"])
        r = self.request()
        self.assertEqual((r["kind"], r["service_name"]), ("service", "audio playback (A2DP)"))
        self.agent.send({"cmd": "reject", "id": r["id"]})
        self.assertEqual(self.result("AuthorizeService")["err"], "org.bluez.Error.Rejected")

    def test_unknown_service_has_empty_name(self):
        self.call("AuthorizeService", D1, ["12345678-0000-1000-8000-00805f9b34fb"])
        self.assertEqual(self.request()["service_name"], "")

    def test_cancel_from_bluez(self):
        self.call("RequestConfirmation", D1, [999999])
        r = self.request()
        self.call("Cancel")
        c = self.agent.take(lambda o: o.get("ev") == "cancel")
        self.assertEqual(c["id"], r["id"])
        self.assertEqual(self.result("RequestConfirmation")["err"], "org.bluez.Error.Canceled")

    def test_timeout_replies_rejected(self):
        self.call("RequestConfirmation", D1, [123123])
        r = self.request()
        t0 = time.time()
        e = self.result("RequestConfirmation")
        self.assertEqual(e["err"], "org.bluez.Error.Rejected")
        self.assertGreater(time.time() - t0, 1.5)
        self.assertEqual(self.agent.take(lambda o: o.get("ev") == "done")["result"], "timeout")
        # a late answer finds nothing open
        self.agent.send({"cmd": "accept", "id": r["id"]})
        self.agent.take(lambda o: o.get("ev") == "error")

    def test_two_requests_answered_in_any_order(self):
        self.call("RequestConfirmation", D1, [111111], tag="a")
        ra = self.request()
        self.call("RequestAuthorization", D3, tag="b")
        rb = self.request()
        self.agent.send({"cmd": "reject", "id": rb["id"]})
        self.assertEqual(self.result("b")["ev"], "error")
        self.agent.send({"cmd": "accept", "id": ra["id"]})
        self.assertEqual(self.result("a")["ev"], "reply")

    def test_wrong_command_for_kind(self):
        self.call("RequestConfirmation", D1, [123456])
        r = self.request()
        self.agent.send({"cmd": "pin", "id": r["id"], "value": "1234"})
        self.agent.take(lambda o: o.get("ev") == "error")
        self.agent.send({"cmd": "accept", "id": r["id"]})
        self.assertEqual(self.result("RequestConfirmation")["ev"], "reply")

    def test_bluez_vanishing_cancels_open_request(self):
        self.call("RequestConfirmation", D1, [123456])
        self.request()
        self.fake.send({"cmd": "vanish"})
        self.assertEqual(self.agent.take(lambda o: o.get("ev") == "done")["result"], "cancelled")

    def test_private_bus_only(self):
        self.assertNotIn("DBUS_SESSION_BUS_ADDRESS", {k: v for k, v in self.env.items() if "nonexistent" not in v})


if __name__ == "__main__":
    unittest.main(verbosity=2)
