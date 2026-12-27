#!/usr/bin/env python3
"""Files backend tests (APP-files finish, 2026-12-05): the drive check behind a plain drag, bookmark order,
list-column prefs, and the read-only flag a listing carries.

    python3 tests/test_files_finish.py

files-io.py runs as a subprocess in a throwaway HOME (XDG dirs inside it) with a SEALED PATH (an empty stub
dir only: none of these verbs runs another program), so nothing outside the temp dir is read or written."""
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

IO = Path(os.environ.get("FILES_IO") or Path(__file__).resolve().parent.parent / "files-io.py")


class FilesFinish(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="files-finish-")
        self.home = Path(self.tmp.name) / "home"
        (self.home / ".config/gtk-3.0").mkdir(parents=True)
        self.stub = Path(self.tmp.name) / "stub"
        self.stub.mkdir()

    def tearDown(self):
        for root, dirs, _files in os.walk(self.tmp.name):
            for d in dirs:
                try:
                    os.chmod(os.path.join(root, d), 0o755)
                except OSError:
                    pass
        self.tmp.cleanup()

    def io(self, *args):
        env = {"HOME": str(self.home), "PATH": str(self.stub), "LANG": "C.UTF-8",
               "XDG_CONFIG_HOME": str(self.home / ".config"), "XDG_DATA_HOME": str(self.home / ".local/share"),
               "XDG_CACHE_HOME": str(self.home / ".cache"), "XDG_STATE_HOME": str(self.home / ".local/state")}
        r = subprocess.run([sys.executable, "-I", str(IO)] + [str(a) for a in args], env=env,
                           capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout.strip().splitlines()[-1])

    # ── a plain drag: same drive = move, another drive = copy ──
    def test_samedev_same_drive(self):
        a = self.home / "a"; b = self.home / "b"; a.mkdir(); b.mkdir()
        (a / "f.txt").write_text("x")
        self.assertEqual(self.io("samedev", b, a / "f.txt"), {"ok": True, "same": True})

    def test_samedev_other_drive(self):
        a = self.home / "a"; a.mkdir(); (a / "f.txt").write_text("x")
        other = "/proc"                      # always another filesystem than the temp dir
        self.assertFalse(self.io("samedev", other, a / "f.txt")["same"])

    def test_samedev_missing_source_is_copy(self):
        b = self.home / "b"; b.mkdir()
        self.assertFalse(self.io("samedev", b, self.home / "gone.txt")["same"])

    def test_samedev_missing_dest(self):
        r = self.io("samedev", self.home / "nowhere", self.home)
        self.assertFalse(r["ok"]); self.assertFalse(r["same"]); self.assertTrue(r["error"])

    # ── bookmarks keep his order ──
    def bm(self):
        return (self.home / ".config/gtk-3.0/bookmarks").read_text().splitlines()

    def test_bookmark_move_up_down(self):
        dirs = [self.home / n for n in ("one", "two", "three")]
        for d in dirs:
            d.mkdir()
            self.assertTrue(self.io("bookmark", "add", d)["ok"])
        self.assertTrue(self.io("bookmark", "up", dirs[2])["ok"])
        self.assertEqual([l.split(" ")[1] for l in self.bm()], ["one", "three", "two"])
        self.assertTrue(self.io("bookmark", "down", dirs[0])["ok"])
        self.assertEqual([l.split(" ")[1] for l in self.bm()], ["three", "one", "two"])

    def test_bookmark_move_at_edge_refused(self):
        d = self.home / "solo"; d.mkdir(); self.io("bookmark", "add", d)
        r = self.io("bookmark", "up", d)
        self.assertFalse(r["ok"]); self.assertTrue(r["error"])
        self.assertEqual(len(self.bm()), 1)

    def test_bookmark_move_keeps_other_lines(self):
        a = self.home / "a"; b = self.home / "b"; a.mkdir(); b.mkdir()
        f = self.home / ".config/gtk-3.0/bookmarks"
        f.write_text(f"file://{a} A\nsftp://server/share Share\nfile://{b} B\n")
        self.assertTrue(self.io("bookmark", "up", b)["ok"])
        self.assertEqual(self.bm(), [f"file://{b} B", "sftp://server/share Share", f"file://{a} A"])

    def test_bookmark_add_refuses_a_file(self):
        p = self.home / "f.txt"; p.write_text("x")
        self.assertFalse(self.io("bookmark", "add", p)["ok"])

    # ── list-view columns in files-prefs.json ──
    def test_cols_prefs_round_trip(self):
        cols = {"size": 120, "kind": 90, "date": 200, "hide": ["kind"]}
        r = self.io("prefs", "set", json.dumps({"viewMode": "list", "cols": cols}))
        self.assertEqual(r["prefs"]["cols"], cols)
        self.assertEqual(self.io("prefs", "get")["prefs"]["cols"], cols)

    def test_cols_prefs_bad_values_dropped(self):
        bad = {"size": 9999, "kind": "wide", "date": True, "hide": ["name", "kind", 3], "extra": 1}
        r = self.io("prefs", "set", json.dumps({"cols": bad}))
        self.assertEqual(r["prefs"]["cols"], {"hide": ["kind"]})

    def test_cols_prefs_not_a_dict_ignored(self):
        r = self.io("prefs", "set", json.dumps({"cols": [1, 2], "zoom": 2}))
        self.assertNotIn("cols", r["prefs"]); self.assertEqual(r["prefs"]["zoom"], 2)

    # ── the read-only flag the window hides write actions by ──
    def test_list_writable_flag(self):
        rw = self.home / "rw"; ro = self.home / "ro"; rw.mkdir(); ro.mkdir()
        (ro / "x.txt").write_text("x")
        os.chmod(ro, stat.S_IRUSR | stat.S_IXUSR)
        self.assertTrue(self.io("list", rw)["writable"])
        if os.geteuid() != 0:
            self.assertFalse(self.io("list", ro)["writable"])

    def test_list_no_permission_is_an_error_state(self):
        lk = self.home / "locked"; lk.mkdir(); (lk / "s.txt").write_text("s"); os.chmod(lk, 0)
        if os.geteuid() == 0:
            self.skipTest("root reads everything")
        r = self.io("list", lk)
        self.assertFalse(r["ok"]); self.assertTrue(r["error"]); self.assertEqual(r["entries"], [])


if __name__ == "__main__":
    unittest.main(verbosity=1)
