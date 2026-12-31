#!/usr/bin/env python3
"""T-0233: the bench tools say what they saw and touch only what is theirs.

Nothing here starts a virtual machine or reads the live desktop: the harness works on a made-up system in a scratch folder.
Run: python3 tests/test_t0233_msi_bench.py
"""
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True


def load(rel):
    spec = importlib.util.spec_from_file_location(Path(rel).stem, REPO / rel)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


class Twin(unittest.TestCase):
    def setUp(self):
        self.t = load("tools/twin-proof/twin_proof.py")
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.work = os.path.realpath(d.name)
        self.t.WORK, self.t.COPY, self.t.OUT = self.work, self.work + "/copy", self.work + "/out"

    def tree(self, *files):
        for f in files:
            p = Path(self.t.COPY, f)
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text("x")
        Path(self.t.COPY, "etc/systemd/system").mkdir(parents=True, exist_ok=True)

    def test_clean_leaves_a_folder_without_its_mark(self):
        self.tree("etc/keep")
        with self.assertRaises(SystemExit):
            self.t.clean()
        self.assertTrue(Path(self.t.COPY, "etc/keep").exists())

    def test_clean_does_not_follow_a_link(self):
        other = Path(self.work, "other")
        other.mkdir()
        (other / self.t.MARK).write_text("")
        (other / "keep").write_text("x")
        os.symlink(other, self.t.COPY)
        with self.assertRaises(SystemExit):
            self.t.clean()
        self.assertTrue((other / "keep").exists())

    def test_clean_removes_its_own_copy(self):
        self.tree("etc/a", self.t.MARK)
        with mock.patch("builtins.print"):
            self.t.clean()
        self.assertFalse(os.path.exists(self.t.COPY))

    def test_scrub_takes_the_secrets_out(self):
        self.tree(self.t.MARK, "etc/ssh/ssh_host_ed25519_key", "etc/ssh/sshd_config", "etc/machine-id", "etc/crypttab", "etc/wireguard/wg0.conf",
                  "etc/NetworkManager/system-connections/home.nmconnection", "etc/pacman.d/gnupg/key", "etc/shadow-")
        self.t.scrub()
        gone = ["etc/ssh/ssh_host_ed25519_key", "etc/crypttab", "etc/wireguard", "etc/NetworkManager/system-connections", "etc/pacman.d/gnupg", "etc/shadow-"]
        self.assertEqual([g for g in gone if Path(self.t.COPY, g).exists()], [])
        self.assertTrue(Path(self.t.COPY, "etc/ssh/sshd_config").exists())
        self.assertEqual(Path(self.t.COPY, "etc/machine-id").read_text(), "uninitialized\n")

    def test_scrub_leaves_one_person_and_no_hash(self):
        self.tree(self.t.MARK)
        self.t.scrub()
        people = [l.split(":")[0] for l in Path(self.t.COPY, "etc/passwd").read_text().split("\n") if l and 1000 <= int(l.split(":")[2]) < 60000]
        self.assertEqual(people, ["twin"])
        self.assertEqual({l.split(":")[1] for l in Path(self.t.COPY, "etc/shadow").read_text().split("\n") if l}, {"", "!*"})

    def test_a_secret_that_stays_stops_the_run(self):
        self.tree(self.t.MARK, "home/someone/letter")
        with mock.patch("builtins.print"), self.assertRaises(SystemExit) as e:
            self.t.scrub()
        self.assertIn("could not be taken out", str(e.exception))
        self.assertFalse(os.path.exists(self.t.COPY))

    def test_the_machine_has_no_network_and_a_read_only_copy(self):
        src = (REPO / "tools/twin-proof/twin_proof.py").read_text()
        for must in ('"-nic", "none"', '"--readonly"', '"-display", "none"'):
            self.assertIn(must, src)
        for never in ("sudo", "pkexec"):
            self.assertNotRegex(src, r'\[\s*"%s"' % never)


class Bench(unittest.TestCase):
    def test_ab_refuses_a_computer_not_marked_as_bench(self):
        self.assertFalse((REPO / "tools/msi-bench/IS-BENCH").exists())
        r = subprocess.run([sys.executable, str(REPO / "tools/msi-bench/ab.py"), "base"], capture_output=True, text=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("only for a computer marked as a test bench", r.stderr)

    def test_the_shell_is_not_taken_for_the_lock_screen(self):
        m = load("tools/msi-bench/measure.py")
        ps = {1: {"comm": "bash", "ppid": 0}, 2: {"comm": "qs", "ppid": 1}, 3: {"comm": "bash", "ppid": 0}, 4: {"comm": "qs", "ppid": 3},
              5: {"comm": "qs", "ppid": 3}, 6: {"comm": "Hyprland", "ppid": 0}, 7: {"comm": "python3", "ppid": 2}}
        cmd = {1: "bash\0/usr/local/bin/nyxus-shell-supervisor\0qs", 2: "qs", 3: "bash", 4: "qs", 5: "qs\0-p\0polkit-agent.qml"}
        with mock.patch.object(m, "rd", lambda p: cmd.get(int(p.split("/")[2]), "")):
            r = m.roles(ps)
        self.assertEqual(r, {2: "shell", 4: "lock", 5: "polkit", 6: "hyprland"})
        self.assertEqual(m.owner(7, ps, r), "shell")

    def test_table_marks_a_spoiled_reading(self):
        row = {"label": "x", "total_pct": 3, "cpu": {"shell": 50}, "helpers": {}, "forks_s": 1, "wakes_s": {}, "gpu_ms_s": {}, "scene": {"away": True, "windows": 1}, "quiet": False}
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as f:
            f.write(json.dumps(row) + "\n")
            f.flush()
            out = subprocess.run([sys.executable, str(REPO / "tools/msi-bench/table.py"), f.name], capture_output=True, text=True, check=True).stdout
        self.assertIn("NO away=True win=1", out)

    def test_table_marks_a_resting_desktop(self):
        row = {"label": "x", "total_pct": 1, "cpu": {}, "helpers": {}, "forks_s": 1, "wakes_s": {}, "gpu_ms_s": {}, "scene": {"away": True, "windows": 0}, "quiet": True}
        with tempfile.NamedTemporaryFile("w", suffix=".jsonl") as f:
            f.write(json.dumps(row) + "\n")
            f.flush()
            out = subprocess.run([sys.executable, str(REPO / "tools/msi-bench/table.py"), f.name], capture_output=True, text=True, check=True).stdout
        self.assertIn("REST away=True win=0", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
