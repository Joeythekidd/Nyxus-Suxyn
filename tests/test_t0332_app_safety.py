#!/usr/bin/env python3
"""Unit tests for T-0332 app safety fixes:
  1. mail-io.py: marks.json lock + honest read-error / quarantine safety (PRP-0447)
  2. mail-io.py + Mail.qml: setkv stdin support for >128 KB lists (PRP-0452 #2)
  3. Mail.qml: prefsLoaded / prefsError notification guard (PRP-0452 #1)
  4. Notes.qml: honest indexError + Retry on listProc failure (PRP-0493) and
     per-note savingPath tracking so onSaveFailed never marks a newly opened note NOT SAVED (PRP-0552)
  5. ReaderFlow.qml + Reader.qml + reader-io.py: scrolling mode atFoot -> 100% progress & finished (PRP-0498)
  6. PhotosBtn.qml: tooltip flips below button when top headroom is clipped (PRP-0496)
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
QS = ROOT / "quickshell"
MAIL_IO = QS / "mail-io.py"
READER_IO = QS / "reader-io.py"


def _mail_env(home: pathlib.Path) -> dict[str, str]:
    return dict(
        os.environ,
        HOME=str(home),
        XDG_CONFIG_HOME=str(home / "cfg"),
        XDG_CACHE_HOME=str(home / "cache"),
        XDG_STATE_HOME=str(home / "state"),
        DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent",
    )


def _run_mail(env: dict[str, str], *args: str, stdin: str = "") -> tuple[int, dict]:
    proc = subprocess.run(
        [sys.executable, "-B", str(MAIL_IO), *args],
        input=stdin,
        capture_output=True,
        text=True,
        env=env,
        timeout=60,
    )
    try:
        data = json.loads(proc.stdout)
    except ValueError:
        data = {"ok": False, "raw": proc.stdout, "stderr": proc.stderr}
    return proc.returncode, data


class TestMailIoMarksSafety(unittest.TestCase):
    """PRP-0447: STATE/marks.json never silently resets to {} on read failure or corruption."""

    def setUp(self) -> None:
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="t0332-marks-"))
        self.env = _mail_env(self.home)
        self.marks_file = self.home / "state" / "nyxus" / "mail" / "marks.json"

    def tearDown(self) -> None:
        if self.marks_file.exists():
            try:
                self.marks_file.chmod(0o600)
            except OSError:
                pass
        shutil.rmtree(self.home, ignore_errors=True)

    def _setmark(self, payload: dict) -> tuple[int, dict]:
        return _run_mail(self.env, "setmark", json.dumps(payload))

    def test_healthy_roundtrip_and_concurrent_lock(self) -> None:
        later = time.time() + 3600
        rc, r = self._setmark({"op": "flag", "colour": 3, "mids": ["m1"]})
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)

        rc, r = self._setmark({"op": "mute", "threads": ["t1"]})
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)

        rc, r = self._setmark({
            "op": "snooze",
            "until": later,
            "items": [{"mid": "s1", "acct": "a", "folder": "INBOX", "uid": 1, "subject": "Snoozed"}],
        })
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertTrue(self.marks_file.with_name("marks.json.bak").exists())

        # Concurrent setmark writers must not drop each other's flags under lock.
        procs = [
            subprocess.Popen(
                [sys.executable, "-B", str(MAIL_IO), "setmark", json.dumps({"op": "flag", "colour": i % 6, "mids": [f"c{i}"]})],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                env=self.env,
            )
            for i in range(10)
        ]
        for p in procs:
            out, err = p.communicate(timeout=60)
            self.assertEqual(p.returncode, 0, err)
            self.assertTrue(json.loads(out).get("ok"), out)

        rc, r = _run_mail(self.env, "marks")
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["flags"].get("m1"), 3)
        for i in range(10):
            self.assertEqual(r["flags"].get(f"c{i}"), i % 6)
        self.assertIn("t1", r["muted"])
        self.assertEqual([s["mid"] for s in r["snooze"]], ["s1"])

    @unittest.skipIf(os.getuid() == 0, "root bypasses chmod 000")
    def test_unreadable_marks_refused_without_overwrite(self) -> None:
        self._setmark({"op": "flag", "colour": 2, "mids": ["keep-me"]})
        original = self.marks_file.read_bytes()
        self.marks_file.chmod(0)
        try:
            for cmd in (("marks",), ("due",), ("setmark", json.dumps({"op": "flag", "colour": 1, "mids": ["new"]}))):
                rc, r = _run_mail(self.env, *cmd)
                self.assertNotEqual(rc, 0, (cmd, r))
                self.assertFalse(r.get("ok"), (cmd, r))
                self.assertEqual(r.get("kind"), "store", (cmd, r))
                self.assertEqual((r.get("store") or {}).get("state"), "closed", (cmd, r))
        finally:
            self.marks_file.chmod(0o600)
        self.assertEqual(self.marks_file.read_bytes(), original)

    def test_wrong_shape_marks_refused_without_overwrite(self) -> None:
        self.marks_file.parent.mkdir(parents=True, exist_ok=True)
        wrong = b'["not", "a", "dict"]\n'
        self.marks_file.write_bytes(wrong)
        for cmd in (("marks",), ("due",), ("setmark", json.dumps({"op": "flag", "colour": 1, "mids": ["new"]}))):
            rc, r = _run_mail(self.env, *cmd)
            self.assertNotEqual(rc, 0, (cmd, r))
            self.assertFalse(r.get("ok"), (cmd, r))
            self.assertEqual((r.get("store") or {}).get("state"), "shape", (cmd, r))
        self.assertEqual(self.marks_file.read_bytes(), wrong)

    def test_corrupt_marks_with_backup_restores_and_quarantines(self) -> None:
        self._setmark({"op": "flag", "colour": 4, "mids": ["orig1"]})
        self._setmark({"op": "flag", "colour": 5, "mids": ["orig2"]})
        corrupt = b'{"flags": {"orig1":'
        self.marks_file.write_bytes(corrupt)

        # Read-only lookup uses backup without overwriting disk.
        rc, r = _run_mail(self.env, "marks")
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["flags"].get("orig1"), 4)
        self.assertEqual(self.marks_file.read_bytes(), corrupt)

        # Write restores backup, quarantines corrupt copy, and keeps prior marks.
        rc, r = self._setmark({"op": "flag", "colour": 1, "mids": ["added"]})
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["flags"].get("orig1"), 4)
        self.assertEqual(r["flags"].get("added"), 1)
        corrupt_copies = list(self.marks_file.parent.glob("marks.json.corrupt-*"))
        self.assertEqual(len(corrupt_copies), 1)
        self.assertEqual(corrupt_copies[0].read_bytes(), corrupt)

    def test_corrupt_marks_without_backup_honest_error_and_quarantine(self) -> None:
        self.marks_file.parent.mkdir(parents=True, exist_ok=True)
        corrupt = b'{"flags": {"saved": 2'
        self.marks_file.write_bytes(corrupt)

        # Read paths fail honestly and leave corrupt file untouched.
        for cmd in (("marks",), ("due",)):
            rc, r = _run_mail(self.env, *cmd)
            self.assertNotEqual(rc, 0, (cmd, r))
            self.assertFalse(r.get("ok"), (cmd, r))
            self.assertEqual((r.get("store") or {}).get("state"), "damaged", (cmd, r))
            self.assertEqual(self.marks_file.read_bytes(), corrupt)

        # Write quarantines the damaged file (never silently wipes it) and emits an aside note.
        rc, r = self._setmark({"op": "flag", "colour": 1, "mids": ["fresh"]})
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        notes = r.get("notes") or []
        self.assertTrue(any(n.get("what") == "marks" and n.get("state") == "aside" for n in notes), notes)
        corrupt_copies = list(self.marks_file.parent.glob("marks.json.corrupt-*"))
        self.assertEqual(len(corrupt_copies), 1)
        self.assertEqual(corrupt_copies[0].read_bytes(), corrupt)


class TestMailIoSetkvStdin(unittest.TestCase):
    """PRP-0452 #2: cmd_setkv handles >128 KB payloads via stdin while staying argv-compatible."""

    def setUp(self) -> None:
        self.home = pathlib.Path(tempfile.mkdtemp(prefix="t0332-setkv-"))
        self.env = _mail_env(self.home)

    def tearDown(self) -> None:
        shutil.rmtree(self.home, ignore_errors=True)

    def test_argv_backward_compatible(self) -> None:
        initial = ["a@example.org", "b@example.org"]
        rc, r = _run_mail(self.env, "setkv", "blocked", json.dumps(initial))
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["value"], initial)

        # Positional 3-arg merge (before list) still works.
        rc, r = _run_mail(self.env, "setkv", "blocked", json.dumps(initial + ["c@example.org"]), json.dumps(initial))
        self.assertEqual(rc, 0)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["value"], initial + ["c@example.org"])

    def test_large_payload_over_140kb_via_dash_stdin(self) -> None:
        big_templates = [
            {"name": f"Template {i}", "subject": f"Subject {i}", "text": "x" * 1600}
            for i in range(95)
        ]
        blob = json.dumps(big_templates)
        self.assertGreater(len(blob.encode("utf-8")), 150_000)

        rc, r = _run_mail(self.env, "setkv", "templates", "-", stdin=blob)
        self.assertEqual(rc, 0, r)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(len(r["value"]), 95)

        rc, kv = _run_mail(self.env, "kv", "templates")
        self.assertEqual(rc, 0, kv)
        self.assertEqual(kv["value"], big_templates)

    def test_large_value_and_before_merge_via_stdin_object(self) -> None:
        # Both `value` and `before` exceed 140 KB; combined stdin exceeds 290 KB.
        base = [{"name": f"T{i}", "subject": "S", "text": "y" * 1600} for i in range(92)]
        concurrent = {"name": "Concurrent", "subject": "Other", "text": "from another window"}
        added = {"name": "Mine", "subject": "New", "text": "from this window"}

        rc, r = _run_mail(self.env, "setkv", "templates", "-", stdin=json.dumps(base + [concurrent]))
        self.assertEqual(rc, 0, r)
        self.assertTrue(r.get("ok"), r)

        payload = json.dumps({"value": base + [added], "before": base})
        self.assertGreater(len(payload.encode("utf-8")), 290_000)
        rc, r = _run_mail(self.env, "setkv", "templates", "-", stdin=payload)
        self.assertEqual(rc, 0, r)
        self.assertTrue(r.get("ok"), r)
        names = {t["name"] for t in r["value"]}
        self.assertIn("Concurrent", names)
        self.assertIn("Mine", names)
        self.assertEqual(len(r["value"]), 94)

    def test_omitted_value_arg_reads_stdin(self) -> None:
        items = [f"vip{i}@example.org" for i in range(5)]
        rc, r = _run_mail(self.env, "setkv", "vip", stdin=json.dumps(items))
        self.assertEqual(rc, 0, r)
        self.assertTrue(r.get("ok"), r)
        self.assertEqual(r["value"], items)

    def test_non_list_payloads_rejected(self) -> None:
        for bad in ("{}", '{"value": "not-a-list"}', '{"value": [], "before": "bad"}', '{"extra": 1, "value": []}'):
            rc, r = _run_mail(self.env, "setkv", "vip", "-", stdin=bad)
            self.assertEqual(rc, 0, (bad, r))
            self.assertFalse(r.get("ok"), (bad, r))
            self.assertIn("list", r.get("error", "").lower(), (bad, r))


class TestReaderScrollFinishIntegration(unittest.TestCase):
    """PRP-0498: reader-io.py marks a book finished when saved with 100% progress (1.0)."""

    def test_reader_io_marks_finished_at_progress_1(self) -> None:
        home = pathlib.Path(tempfile.mkdtemp(prefix="t0332-reader-"))
        try:
            env = _mail_env(home)
            book = home / "sample.txt"
            book.write_text("Title: Short Book\n\nChapter one text.\n", encoding="utf-8")

            p0 = subprocess.run([sys.executable, "-B", str(READER_IO), "add", str(book)], capture_output=True, text=True, env=env, timeout=30)
            self.assertEqual(p0.returncode, 0, p0.stderr)
            p1 = subprocess.run([sys.executable, "-B", str(READER_IO), "info", str(book)], capture_output=True, text=True, env=env, timeout=30)
            self.assertEqual(p1.returncode, 0, p1.stderr)
            self.assertTrue(json.loads(p1.stdout).get("ok"))

            # Saving partial progress keeps finished False.
            p2 = subprocess.run(
                [sys.executable, "-B", str(READER_IO), "save", str(book), "-"],
                input=json.dumps({"progress": 0.65, "pos": {"ch": 0, "off": 0}}),
                capture_output=True, text=True, env=env, timeout=30,
            )
            self.assertEqual(p2.returncode, 0, p2.stderr)
            p3 = subprocess.run([sys.executable, "-B", str(READER_IO), "shelf"], capture_output=True, text=True, env=env, timeout=30)
            books = json.loads(p3.stdout).get("books", [])
            self.assertEqual(len(books), 1)
            self.assertFalse(books[0]["finished"])

            # Saving 1.0 (from flowView.atFoot in scroll mode) marks finished True.
            p4 = subprocess.run(
                [sys.executable, "-B", str(READER_IO), "save", str(book), "-"],
                input=json.dumps({"progress": 1.0, "pos": {"ch": 0, "off": 0}}),
                capture_output=True, text=True, env=env, timeout=30,
            )
            self.assertEqual(p4.returncode, 0, p4.stderr)
            p5 = subprocess.run([sys.executable, "-B", str(READER_IO), "shelf"], capture_output=True, text=True, env=env, timeout=30)
            books = json.loads(p5.stdout).get("books", [])
            self.assertTrue(books[0]["finished"])
            self.assertAlmostEqual(books[0]["progress"], 1.0)
        finally:
            shutil.rmtree(home, ignore_errors=True)


class TestQmlAppSafetyGuards(unittest.TestCase):
    """Verify QML wiring and safety guards in Mail, Notes, Reader, ReaderFlow, and PhotosBtn."""

    def test_mail_qml_prefs_guard_and_stdin_savelist(self) -> None:
        src = (QS / "Mail.qml").read_text(encoding="utf-8")
        self.assertIn("property bool prefsLoaded: false", src)
        self.assertIn("property string prefsError: \"\"", src)
        self.assertIn("function applyPrefs(r, withExtras)", src)
        # All three prefs loads funnel through applyPrefs.
        self.assertGreaterEqual(src.count("win.applyPrefs("), 3)
        # notifyNew refuses to emit notifications before prefsLoaded or while prefs failed to read.
        m = re.search(r"function notifyNew\(rows\)\s*\{([^}]+)", src)
        self.assertIsNotNone(m, "notifyNew not found")
        head = m.group(1)
        self.assertIn("!win.prefsLoaded", head)
        self.assertIn("win.prefsError.length > 0", head)
        self.assertIn('win.listBad("prefs").length > 0', head)
        # saveList pipes setkv payload over stdin ("-").
        m2 = re.search(r"function saveList\(name, v, from, done\)\s*\{(.*?)\n    \}", src, re.S)
        self.assertIsNotNone(m2, "saveList not found")
        body = m2.group(1)
        self.assertIn('["setkv", name, "-"]', body)
        self.assertIn("JSON.stringify({ value: v, before: from || was })", body)
        self.assertIn(", payload);", body)

    def test_notes_qml_index_error_and_per_note_save_failure(self) -> None:
        src = (QS / "Notes.qml").read_text(encoding="utf-8")
        # PRP-0493: honest indexError + exitCode check + Retry in list pane and blank stage.
        self.assertIn('property string indexError: ""', src)
        self.assertIn("function finishIndex()", src)
        self.assertIn("if (listProc.exitCode !== 0)", src)
        self.assertGreaterEqual(src.count("onTapped: win.refresh()"), 2)

        # PRP-0552: per-note savingPath / savingTitle / saveErrorPath / curSaveError / otherSaveError.
        for prop in ("saveErrorPath", "savingPath", "savingTitle", "curSaveError", "otherSaveError"):
            self.assertIn(prop, src)
        # No header/status indicator still uses raw win.saveError.length for NOT SAVED.
        self.assertNotIn('win.saveError.length ? qsTr("NOT SAVED")', src)
        self.assertIn('win.curSaveError ? qsTr("NOT SAVED")', src)
        # onSaveFailed branches on sameNote and names the failed note when switched away.
        m = re.search(r"onSaveFailed:\s*function\s*\(error\)\s*\{(.*?)\n        \}", src, re.S)
        self.assertIsNotNone(m, "onSaveFailed not found")
        body = m.group(1)
        self.assertIn("var sameNote =", body)
        self.assertIn("if (sameNote)", body)
        self.assertIn("win.savingPath", body)
        self.assertIn("win.savingTitle", body)

    def test_reader_scroll_at_foot_sets_100_percent(self) -> None:
        flow_src = (QS / "ReaderFlow.qml").read_text(encoding="utf-8")
        reader_src = (QS / "Reader.qml").read_text(encoding="utf-8")
        self.assertIn("readonly property bool atFoot:", flow_src)
        self.assertIn("onAtFootChanged: if (fv.atFoot) fv.moved()", flow_src)
        m = re.search(r"readonly property real progress:\s*\{(.*?)\n    \}", reader_src, re.S)
        self.assertIsNotNone(m, "progress binding not found")
        self.assertIn("flowView.atFoot", m.group(1))
        self.assertIn("p = 1", m.group(1))

    def test_photos_btn_tooltip_flips_below_when_clipped(self) -> None:
        src = (QS / "PhotosBtn.qml").read_text(encoding="utf-8")
        self.assertIn("function tipRoomAbove()", src)
        self.assertIn("b.mapToItem(null, 0, 0).y", src)
        self.assertIn("if (p.clip)", src)
        self.assertIn("property bool below: false", src)
        self.assertIn("tipTimer.below = b.tipRoomAbove() < tipBox.height + Theme.s3 + Theme.s2;", src)
        self.assertIn("y: tipTimer.below ? b.height + Theme.s3 : -(tipBox.height + Theme.s3)", src)
        self.assertNotIn("anchors.bottom: parent.top", src)


if __name__ == "__main__":
    unittest.main()
