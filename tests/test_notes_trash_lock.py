#!/usr/bin/env python3
"""PRP-0551: notes-io.py cmd_trash acquires _safe.locked(p) and prevents concurrent write resurrection."""
from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

QS_DIR = Path(__file__).resolve().parent.parent / "quickshell"
if str(QS_DIR) not in sys.path:
    sys.path.insert(0, str(QS_DIR))

spec = importlib.util.spec_from_file_location("notes_io", QS_DIR / "notes-io.py")
notes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notes)


def _capture_json(fn, *args):
    buf = io.StringIO()
    with mock.patch.object(sys, "stdout", buf):
        fn(*args)
    return json.loads(buf.getvalue())


class TestNotesTrashLock(unittest.TestCase):
    def setUp(self):
        self._td = tempfile.TemporaryDirectory()
        base = Path(self._td.name)
        self.root = base / "notes"
        self.bak = base / "notes-backup"
        self.drafts = base / "notes-drafts"
        self.root.mkdir()
        self.bak.mkdir()
        self.drafts.mkdir()
        self._patches = [
            mock.patch.object(notes, "ROOT", self.root),
            mock.patch.object(notes, "BAK", self.bak),
            mock.patch.object(notes, "DRAFTS", self.drafts),
        ]
        for p in self._patches:
            p.start()

    def tearDown(self):
        for p in reversed(self._patches):
            p.stop()
        self._td.cleanup()

    def test_trash_acquires_safe_lock_around_gio(self):
        note = self.root / "sample.txt"
        note.write_text("Title\nBody\n", encoding="utf-8")

        events = []
        held = [False]
        real_locked = notes._safe.locked

        @contextlib.contextmanager
        def spy_locked(path, *a, **kw):
            events.append(("enter", Path(path).resolve()))
            held[0] = True
            try:
                with real_locked(path, *a, **kw):
                    yield
            finally:
                held[0] = False
                events.append(("exit", Path(path).resolve()))

        def fake_run(cmd, **kw):
            self.assertEqual(cmd[:2], ["gio", "trash"])
            self.assertTrue(held[0], "lock must be held while gio trash runs")
            events.append(("gio", Path(cmd[2]).resolve()))
            Path(cmd[2]).unlink()
            return subprocess.CompletedProcess(cmd, 0, "", "")

        with mock.patch.object(notes._safe, "locked", side_effect=spy_locked), \
             mock.patch.object(notes.subprocess, "run", side_effect=fake_run):
            res = _capture_json(notes.cmd_trash, str(note))

        self.assertEqual(res, {"ok": True})
        self.assertFalse(note.exists())
        self.assertEqual([e[0] for e in events], ["enter", "gio", "exit"])
        self.assertEqual(events[0][1], note.resolve())

    def test_concurrent_append_waits_for_trash_and_never_resurrects(self):
        note = self.root / "race.txt"
        note.write_text("Title\nLine 1\n", encoding="utf-8")

        trash_started = threading.Event()
        allow_trash_finish = threading.Event()

        def fake_run(cmd, **kw):
            trash_started.set()
            # Hold the lock inside gio trash while a concurrent append tries to run.
            self.assertTrue(allow_trash_finish.wait(timeout=5.0))
            Path(cmd[2]).unlink()
            return subprocess.CompletedProcess(cmd, 0, "", "")

        trash_out = {}

        def run_trash():
            buf = io.StringIO()
            with mock.patch.object(notes.subprocess, "run", side_effect=fake_run), \
                 mock.patch.object(sys, "stdout", buf):
                notes.cmd_trash(str(note))
            trash_out["out"] = json.loads(buf.getvalue())

        t_trash = threading.Thread(target=run_trash)
        t_trash.start()
        self.assertTrue(trash_started.wait(timeout=5.0))

        # Use a real subprocess for cmd_append so flock contention happens across independent OS file descriptions
        # AND stdout is completely isolated.
        p_append = subprocess.Popen(
            [sys.executable, "-c",
             f"import sys; sys.path.insert(0, {str(QS_DIR)!r}); "
             f"import importlib.util; from pathlib import Path; "
             f"sp = importlib.util.spec_from_file_location('n', {str(QS_DIR / 'notes-io.py')!r}); "
             f"m = importlib.util.module_from_spec(sp); sp.loader.exec_module(m); "
             f"m.ROOT = Path({str(self.root)!r}); m.BAK = Path({str(self.bak)!r}); m.DRAFTS = Path({str(self.drafts)!r}); "
             f"m.cmd_append({str(note)!r}, 'Resurrected%20line')"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        # Give the child time to hit the folder flock and block.
        threading.Event().wait(0.25)
        self.assertIsNone(p_append.poll(), "append must block while trash holds the folder lock")

        allow_trash_finish.set()
        t_trash.join(timeout=5.0)
        out, err = p_append.communicate(timeout=5.0)

        self.assertEqual(trash_out["out"], {"ok": True})
        self.assertEqual(p_append.returncode, 0, err)
        app_json = json.loads(out)
        self.assertFalse(app_json["ok"], f"append after trash must fail cleanly, got {app_json}")
        self.assertFalse(note.exists(), "trashed note must NOT be resurrected by concurrent append")

    def test_missing_note_returns_error_without_calling_gio(self):
        missing = self.root / "gone.txt"
        with mock.patch.object(notes.subprocess, "run") as m_run:
            res = _capture_json(notes.cmd_trash, str(missing))
        self.assertFalse(res["ok"])
        self.assertIn("not there any more", res["error"])
        m_run.assert_not_called()

    def test_gio_errors_preserve_note_and_report_honestly(self):
        note = self.root / "keep.txt"
        note.write_text("Keep me\n", encoding="utf-8")

        with mock.patch.object(notes.subprocess, "run", side_effect=FileNotFoundError):
            res = _capture_json(notes.cmd_trash, str(note))
        self.assertFalse(res["ok"])
        self.assertIn("NOT deleted", res["error"])
        self.assertTrue(note.exists())

        with mock.patch.object(notes.subprocess, "run", side_effect=subprocess.TimeoutExpired(["gio"], 30)):
            res = _capture_json(notes.cmd_trash, str(note))
        self.assertFalse(res["ok"])
        self.assertIn("did not answer", res["error"])
        self.assertTrue(note.exists())

        with mock.patch.object(notes.subprocess, "run",
                               return_value=subprocess.CompletedProcess(["gio"], 1, "", "Trash unsupported")):
            res = _capture_json(notes.cmd_trash, str(note))
        self.assertFalse(res["ok"])
        self.assertIn("Trash unsupported", res["error"])
        self.assertTrue(note.exists())


if __name__ == "__main__":
    unittest.main()
