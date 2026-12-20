#!/usr/bin/env python3
"""Q-031d: quickshell/scripts/nyxus-hdmi-ready (Settings > Display > "Keep the HDMI port ready" + the sign-out toast's
port reader) against the real Q-031c helper bin/nyxus-compositor-gpu, on fake sysfs / dev trees.

Sealed: a stub dir is the whole PATH (sh, coreutils the script needs, and a wrapper for the helper); no sudo,
pkexec, systemctl or anything privileged is reachable. HOME / XDG_* are temp dirs."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from test_q031c_compositor_gpu import Tree, TOOL   # noqa: E402

SCRIPT = os.path.join(HERE, "..", "quickshell", "scripts", "nyxus-hdmi-ready")


class HdmiReady(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="q031d-")
        self.t = Tree(self.tmp.name)
        self.t.alienware()
        self.stub = os.path.join(self.tmp.name, "stub")
        os.makedirs(self.stub)
        for n in ("sh", "cat", "cp", "mv", "mkdir", "dirname", "tr", "printf", "read", "ls", "test"):
            p = shutil.which(n)
            if p and not os.path.exists(os.path.join(self.stub, n)):
                os.symlink(p, os.path.join(self.stub, n))
        with open(os.path.join(self.stub, "nyxus-compositor-gpu"), "w") as f:
            f.write('#!/bin/sh\nexec %s -I %s "$@"\n' % (sys.executable, TOOL))
        os.chmod(os.path.join(self.stub, "nyxus-compositor-gpu"), 0o755)

    def tearDown(self):
        self.tmp.cleanup()

    def env(self):
        e = self.t.env()
        e["PATH"] = self.stub
        return e

    def hdmi(self, *a):
        p = subprocess.run(["/bin/sh", SCRIPT, *a], env=self.env(), capture_output=True, text=True, timeout=20)
        self.assertEqual(p.returncode, 0, p.stderr)
        return p.stdout.strip()

    def session(self):
        rc, out, err = self.t.run_tool("--session")
        self.assertEqual(rc, 0, err)
        return out.strip()

    def test_default_is_pinned_and_hdmi_known(self):
        self.assertEqual(self.hdmi("status"), "pinned hdmi")

    def test_ports_follow_the_plug(self):
        self.assertEqual(self.hdmi("ports"), "")
        st = os.path.join(self.t.sys, "card0-HDMI-A-1", "status")
        open(st, "w").write("connected\n")
        self.assertEqual(self.hdmi("ports"), "HDMI-A-1")
        open(st, "w").write("disconnected\n")
        self.assertEqual(self.hdmi("ports"), "")

    def test_amd_ports_are_not_nvidia_ports(self):
        open(os.path.join(self.t.sys, "card1-DP-1", "status"), "w").write("connected\n")
        self.assertEqual(self.hdmi("ports"), "")

    def test_on_writes_marker_and_next_login_is_unpinned(self):
        first = self.session()                      # default: this login would pin
        self.assertTrue(first.startswith(self.t.dri + "/card1 "), first)
        self.t.run_tool("--reset")
        self.assertEqual(self.hdmi("on"), "ready")
        pol = os.path.join(self.t.home, ".config", "nyxus", "compositor-gpu")
        self.assertEqual(open(pol).read().split()[0], "off")
        self.assertEqual(self.hdmi("status"), "ready hdmi")
        self.assertEqual(self.session(), "")        # the next simulated login reads unpinned: nothing printed
        rc, out, err = self.t.run_tool("--json")
        self.assertFalse(json.loads(out)["pin"])

    def test_off_restores_default_and_rearms(self):
        self.hdmi("on")
        self.assertEqual(self.hdmi("off"), "pinned")
        pol = os.path.join(self.t.home, ".config", "nyxus", "compositor-gpu")
        self.assertFalse(os.path.exists(pol))
        self.assertTrue(os.path.exists(pol + ".off"))          # moved aside, never deleted
        self.assertTrue(self.session().startswith(self.t.dri + "/card1 "))

    def test_an_existing_file_is_kept_once(self):
        self.t.policy("auto\n")
        self.hdmi("on")
        pol = os.path.join(self.t.home, ".config", "nyxus", "compositor-gpu")
        self.assertEqual(open(pol + ".bak-q031c").read(), "auto\n")
        self.hdmi("on")
        self.assertEqual(open(pol + ".bak-q031c").read(), "auto\n")

    def test_an_owner_off_reads_as_ready(self):
        self.t.policy("off\n")
        self.assertEqual(self.hdmi("status"), "ready hdmi")


if __name__ == "__main__":
    unittest.main()
