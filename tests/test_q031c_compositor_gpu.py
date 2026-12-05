#!/usr/bin/env python3
"""Q-031c: bin/nyxus-compositor-gpu decisions, self-healing state and watcher, on fake sysfs / dev trees.

Nothing real is read or written: every run gets its own NYXUS_DRM_SYSFS, NYXUS_DRI_DIR, EGL folder, HOME and
XDG_* in a temp dir, and an empty PATH. Device nodes are symlinks to /dev/null (a real character device), so the
"is a device node" check is exercised without mknod.
"""
import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "nyxus-compositor-gpu")
AMD, NV = "0x1002", "0x10de"


class Tree:
    def __init__(self, root):
        self.root = root
        self.sys = os.path.join(root, "sys", "class", "drm")
        self.pci = os.path.join(root, "sys", "devices")
        self.dri = os.path.join(root, "dev", "dri")
        self.egl = os.path.join(root, "egl")
        self.home = os.path.join(root, "home")
        self.run = os.path.join(root, "run")
        for d in (self.sys, self.pci, os.path.join(self.dri, "by-path"), self.egl, self.home, self.run):
            os.makedirs(d, exist_ok=True)
        with open(os.path.join(self.egl, "50_mesa.json"), "w") as f:
            f.write('{"ICD": {"library_path": "libEGL_mesa.so.0"}}\n')

    def card(self, n, pci, vendor, boot_vga, conns, node=True, bypath=True):
        dev = os.path.join(self.pci, pci)
        os.makedirs(dev, exist_ok=True)
        for k, v in (("vendor", vendor), ("boot_vga", "1" if boot_vga else "0")):
            with open(os.path.join(dev, k), "w") as f:
                f.write(v + "\n")
        cdir = os.path.join(self.sys, f"card{n}")
        os.makedirs(cdir, exist_ok=True)
        os.symlink(dev, os.path.join(cdir, "device"))
        for name, status in conns:
            c = os.path.join(self.sys, f"card{n}-{name}")
            os.makedirs(c, exist_ok=True)
            with open(os.path.join(c, "status"), "w") as f:
                f.write(status + "\n")
        if node:
            os.symlink("/dev/null", os.path.join(self.dri, f"card{n}"))
        if bypath:
            os.symlink(f"../card{n}", os.path.join(self.dri, "by-path", f"pci-{pci}-card"))

    def alienware(self, hdmi="disconnected", amd_n=1, nv_n=0, **kw):
        self.card(nv_n, "0000:01:00.0", NV, False, [("HDMI-A-1", hdmi)])
        self.card(amd_n, "0000:05:00.0", AMD, True,
                  [("eDP-1", "connected"), ("DP-1", "disconnected"), ("Writeback-1", "unknown")], **kw)

    def env(self, **extra):
        e = {"PATH": "/nonexistent", "HOME": self.home, "XDG_CONFIG_HOME": os.path.join(self.home, ".config"),
             "XDG_STATE_HOME": os.path.join(self.home, ".local", "state"), "XDG_RUNTIME_DIR": self.run,
             "NYXUS_DRM_SYSFS": self.sys, "NYXUS_DRI_DIR": self.dri, "NYXUS_IGPU_EGL_DIRS": self.egl,
             "NYXUS_COMPOSITOR_GPU_NO_WATCH": "1"}
        e.update(extra)
        return e

    def run_tool(self, mode, **extra):
        p = subprocess.run([sys.executable, "-I", TOOL, mode], env=self.env(**extra), capture_output=True,
                           text=True, timeout=20)
        return p.returncode, p.stdout, p.stderr

    def policy(self, text):
        d = os.path.join(self.home, ".config", "nyxus")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "compositor-gpu"), "w") as f:
            f.write(text)

    def state(self):
        try:
            with open(os.path.join(self.home, ".local", "state", "nyxus", "compositor-gpu.json")) as f:
                return json.load(f)
        except OSError:
            return {}


class Decide(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="q031c-")
        self.t = Tree(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def pin(self):
        rc, out, err = self.t.run_tool("--json")
        self.assertEqual(rc, 0, err)
        return json.loads(out)

    def test_alienware_pins_amd_card(self):
        self.t.alienware()
        j = self.pin()
        self.assertTrue(j["pin"], j)
        self.assertEqual(j["card"], os.path.join(self.t.dri, "card1"))
        self.assertEqual(j["egl"], os.path.join(self.t.egl, "50_mesa.json"))

    def test_renumbered_cards_follow_pci_address(self):
        self.t.alienware(amd_n=0, nv_n=1)
        self.assertEqual(self.pin()["card"], os.path.join(self.t.dri, "card0"))

    def test_screen_on_nvidia_port_keeps_today(self):
        self.t.alienware(hdmi="connected")
        j = self.pin()
        self.assertFalse(j["pin"])
        self.assertIn("HDMI-A-1", j["reason"])

    def test_single_gpu_unchanged(self):
        self.t.card(0, "0000:05:00.0", AMD, True, [("eDP-1", "connected")])
        self.assertFalse(self.pin()["pin"])

    def test_panel_on_nvidia_unchanged(self):
        self.t.card(0, "0000:01:00.0", NV, True, [("eDP-1", "connected")])
        self.t.card(1, "0000:00:02.0", "0x8086", False, [("DP-1", "disconnected")])
        self.assertFalse(self.pin()["pin"])

    def test_no_panel_desktop_unchanged(self):
        self.t.card(0, "0000:01:00.0", NV, False, [("DP-1", "connected")])
        self.t.card(1, "0000:05:00.0", AMD, True, [("HDMI-A-1", "disconnected")])
        self.assertFalse(self.pin()["pin"])

    def test_missing_bypath_unchanged(self):
        self.t.alienware(bypath=False)
        j = self.pin()
        self.assertFalse(j["pin"])
        self.assertIn("missing", j["reason"])

    def test_bypath_to_other_card_unchanged(self):
        self.t.alienware(bypath=False)
        os.symlink("../card0", os.path.join(self.t.dri, "by-path", "pci-0000:05:00.0-card"))
        self.assertFalse(self.pin()["pin"])

    def test_missing_node_unchanged(self):
        self.t.alienware(node=False)
        self.assertFalse(self.pin()["pin"])

    def test_regular_file_node_unchanged(self):
        self.t.alienware(node=False)
        open(os.path.join(self.t.dri, "card1"), "w").close()
        j = self.pin()
        self.assertFalse(j["pin"])
        self.assertIn("not a device node", j["reason"])

    def test_no_mesa_vendor_unchanged(self):
        self.t.alienware()
        os.unlink(os.path.join(self.t.egl, "50_mesa.json"))
        self.assertFalse(self.pin()["pin"])

    def test_policy_off_and_unknown_word_unchanged_auto_pins(self):
        self.t.alienware()
        self.t.policy("off\n")
        self.assertFalse(self.pin()["pin"])
        self.t.policy("igpu-please\n")
        self.assertFalse(self.pin()["pin"])
        self.t.policy("auto  # default\n")
        self.assertTrue(self.pin()["pin"])

    def test_unreadable_sysfs_session_prints_nothing(self):
        rc, out, err = self.t.run_tool("--session", NYXUS_DRM_SYSFS=os.path.join(self.t.root, "nope"))
        self.assertEqual((rc, out), (0, ""))
        self.assertIn("unchanged", err)

    def test_explain_is_plain(self):
        self.t.alienware()
        rc, out, _ = self.t.run_tool("--explain")
        self.assertEqual(rc, 0)
        self.assertIn("Next login: Hyprland draws and shows everything on", out)


class SessionState(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="q031c-")
        self.t = Tree(self.tmp.name)
        self.t.alienware()

    def tearDown(self):
        self.tmp.cleanup()

    def test_pending_then_failed_then_reset(self):
        rc, out, _ = self.t.run_tool("--session")
        self.assertEqual(out.split(), [os.path.join(self.t.dri, "card1"), os.path.join(self.t.egl, "50_mesa.json")])
        self.assertEqual(self.t.state()["state"], "pending")
        # next login: nobody confirmed the pinned start -> unpinned, and it stays off
        rc, out, err = self.t.run_tool("--session")
        self.assertEqual((rc, out), (0, ""))
        self.assertEqual(self.t.state()["state"], "failed")
        rc, out, _ = self.t.run_tool("--session")
        self.assertEqual(out, "")
        self.t.run_tool("--reset")
        rc, out, _ = self.t.run_tool("--session")
        self.assertNotEqual(out, "")

    def test_confirmed_login_pins_again(self):
        self.t.run_tool("--session")
        st = os.path.join(self.t.home, ".local", "state", "nyxus", "compositor-gpu.json")
        with open(st, "w") as f:
            json.dump({"state": "ok"}, f)
        rc, out, _ = self.t.run_tool("--session")
        self.assertNotEqual(out, "")
        self.assertEqual(self.t.state()["state"], "pending")

    def test_state_file_private(self):
        self.t.run_tool("--session")
        st = os.path.join(self.t.home, ".local", "state", "nyxus", "compositor-gpu.json")
        self.assertEqual(os.stat(st).st_mode & 0o777, 0o600)


class FakeHypr:
    """A unix socket that answers `j/monitors` like Hyprland's request socket."""

    def __init__(self, path, monitors):
        self.s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.s.bind(path)
        self.s.listen(4)
        self.monitors = monitors
        self.th = threading.Thread(target=self.loop, daemon=True)
        self.th.start()

    def loop(self):
        while True:
            try:
                c, _ = self.s.accept()
            except OSError:
                return
            with c:
                if c.recv(100) == b"j/monitors":
                    c.sendall(json.dumps(self.monitors).encode())

    def close(self):
        self.s.close()


class Watcher(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="q031c-")
        self.t = Tree(self.tmp.name)
        self.t.alienware()

    def tearDown(self):
        self.tmp.cleanup()

    def start(self, monitors):
        d = os.path.join(self.t.run, "hypr", "sig0")
        os.makedirs(d)
        return FakeHypr(os.path.join(d, ".socket.sock"), monitors)

    def wait_state(self, want, secs):
        end = time.time() + secs
        while time.time() < end:
            if self.t.state().get("state") == want:
                return True
            time.sleep(0.2)
        return False

    def test_real_screen_confirms_ok(self):
        h = self.start([{"name": "eDP-1"}])
        try:
            rc, out, _ = self.t.run_tool("--session", NYXUS_COMPOSITOR_GPU_NO_WATCH="0",
                                         NYXUS_COMPOSITOR_GPU_WATCH_SECS="8")
            self.assertNotEqual(out, "")
            self.assertTrue(self.wait_state("ok", 10), self.t.state())
        finally:
            h.close()

    def test_fallback_only_stays_pending(self):
        h = self.start([{"name": "FALLBACK"}])
        try:
            self.t.run_tool("--session", NYXUS_COMPOSITOR_GPU_NO_WATCH="0", NYXUS_COMPOSITOR_GPU_WATCH_SECS="2")
            time.sleep(3.5)
            self.assertEqual(self.t.state()["state"], "pending")
        finally:
            h.close()

    def test_session_returns_at_once_with_watcher(self):
        t0 = time.time()
        rc, out, _ = self.t.run_tool("--session", NYXUS_COMPOSITOR_GPU_NO_WATCH="0",
                                     NYXUS_COMPOSITOR_GPU_WATCH_SECS="3")
        self.assertLess(time.time() - t0, 2.0, "the launcher must never wait for the watcher")
        self.assertNotEqual(out, "")
        time.sleep(3.5)


if __name__ == "__main__":
    unittest.main(verbosity=2)
