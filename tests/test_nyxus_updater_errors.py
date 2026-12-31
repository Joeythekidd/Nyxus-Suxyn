#!/usr/bin/env python3
"""PRP-0463: nyxus_updater surfaces repo-check failures honestly instead of claiming up to date."""
from __future__ import annotations

import io
import subprocess
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

OPT_DIR = Path(__file__).resolve().parent.parent / "opt" / "nyxus"
if str(OPT_DIR) not in sys.path:
    sys.path.insert(0, str(OPT_DIR))

import nyxus_updater as upd  # noqa: E402


class _FakeLabel:
    def __init__(self):
        self.label = ""

    def set_label(self, s):
        self.label = s


class _FakeChip(_FakeLabel):
    def __init__(self):
        super().__init__()
        self.sensitive = True

    def set_sensitive(self, v):
        self.sensitive = v


class _FakeListBox:
    def __init__(self):
        self.rows = []
        self.classes = set()

    def get_first_child(self):
        return None

    def add_css_class(self, c):
        self.classes.add(c)

    def remove_css_class(self, c):
        self.classes.discard(c)

    def append(self, row):
        self.rows.append(row)


class TestNyxusUpdaterErrors(unittest.TestCase):
    def test_fetch_official_rc2_is_up_to_date(self):
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "_run_capture", return_value=(2, "", "")):
            self.assertEqual(upd.fetch_official(), [])

    def test_fetch_official_rc0_returns_updates(self):
        sample = "linux 6.12.1-1 -> 6.12.2-1\nmesa 24.3.0-1 -> 24.3.1-1\n"
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "_run_capture", return_value=(0, sample, "")):
            got = upd.fetch_official()
        self.assertEqual([(u.name, u.cur, u.new, u.repo) for u in got], [
            ("linux", "6.12.1-1", "6.12.2-1", "official"),
            ("mesa", "24.3.0-1", "24.3.1-1", "official"),
        ])

    def test_fetch_official_rc1_raises_error(self):
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "_run_capture", return_value=(1, "", "error: failed to synchronize all databases")):
            with self.assertRaises(upd.UpdateCheckError) as ctx:
                upd.fetch_official()
        self.assertIn("failed to synchronize", str(ctx.exception))

    def test_fetch_official_oserror_and_timeout_raise_error(self):
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd.subprocess, "run", side_effect=OSError("network down")):
            with self.assertRaises(upd.UpdateCheckError) as ctx:
                upd.fetch_official()
        self.assertIn("network down", str(ctx.exception))

        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd.subprocess, "run",
                               side_effect=subprocess.TimeoutExpired(["checkupdates"], 60)):
            with self.assertRaises(upd.UpdateCheckError) as ctx:
                upd.fetch_official()
        self.assertIn("timeout", str(ctx.exception))

    def test_fetch_aur_and_flatpak_errors(self):
        # paru -Qua exits 1 with empty stdout/stderr when up to date.
        with mock.patch.object(upd, "AUR_HELPER", "/usr/bin/paru"), \
             mock.patch.object(upd, "_run_capture", return_value=(1, "", "")):
            self.assertEqual(upd.fetch_aur(), [])

        # Non-empty stderr or timeout must raise UpdateCheckError.
        with mock.patch.object(upd, "AUR_HELPER", "/usr/bin/paru"), \
             mock.patch.object(upd, "_run_capture", return_value=(1, "", "error: could not reach AUR")):
            with self.assertRaises(upd.UpdateCheckError):
                upd.fetch_aur()

        with mock.patch.object(upd, "AUR_HELPER", "/usr/bin/paru"), \
             mock.patch.object(upd, "_run_capture", return_value=(124, "", "paru: timeout")):
            with self.assertRaises(upd.UpdateCheckError):
                upd.fetch_aur()

        with mock.patch.object(upd, "HAS_FLATPAK", True), \
             mock.patch.object(upd, "_run_capture", return_value=(1, "", "Unable to load summary from remote flathub")):
            with self.assertRaises(upd.UpdateCheckError):
                upd.fetch_flatpak()

    def test_fetch_all_checked_and_fetch_all(self):
        # Clean up-to-date case.
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "AUR_HELPER", None), \
             mock.patch.object(upd, "HAS_FLATPAK", False), \
             mock.patch.object(upd, "_run_capture", return_value=(2, "", "")):
            updates, errors = upd.fetch_all_checked()
            self.assertEqual(updates, [])
            self.assertEqual(errors, [])
            self.assertEqual(upd.fetch_all(), [])

        # Official fails -> fetch_all_checked returns errors, fetch_all raises.
        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "AUR_HELPER", None), \
             mock.patch.object(upd, "HAS_FLATPAK", False), \
             mock.patch.object(upd, "_run_capture", return_value=(1, "", "offline")):
            updates, errors = upd.fetch_all_checked()
            self.assertEqual(updates, [])
            self.assertEqual(len(errors), 1)
            self.assertIn("offline", errors[0])
            with self.assertRaises(upd.UpdateCheckError):
                upd.fetch_all()

        # Partial failure: official succeeds, flatpak fails -> both update and error preserved.
        def fake_cap(cmd, timeout=30):
            if cmd[0] == "checkupdates":
                return (0, "bash 5.2-1 -> 5.2-2\n", "")
            return (1, "", "flathub unreachable")

        with mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
             mock.patch.object(upd, "AUR_HELPER", None), \
             mock.patch.object(upd, "HAS_FLATPAK", True), \
             mock.patch.object(upd, "_run_capture", side_effect=fake_cap):
            updates, errors = upd.fetch_all_checked()
            self.assertEqual(len(updates), 1)
            self.assertEqual(updates[0].name, "bash")
            self.assertEqual(len(errors), 1)
            self.assertIn("flathub unreachable", errors[0])

    def test_cli_check_and_count_surface_errors(self):
        for flag, rc_in, out_in, err_in, expected_exit in (
            ("--check", 2, "", "", 0),
            ("--check", 0, "pkg 1 -> 2\n", "", 10),
            ("--check", 1, "", "mirror offline", 1),
            ("--count", 1, "", "mirror offline", 1),
        ):
            stdout_buf, stderr_buf = io.StringIO(), io.StringIO()
            with mock.patch.object(sys, "argv", ["nyxus-updater", flag]), \
                 mock.patch.object(sys, "stdout", stdout_buf), \
                 mock.patch.object(sys, "stderr", stderr_buf), \
                 mock.patch.object(upd, "HAS_CHECKUPDATES", True), \
                 mock.patch.object(upd, "AUR_HELPER", None), \
                 mock.patch.object(upd, "HAS_FLATPAK", False), \
                 mock.patch.object(upd, "_run_capture", return_value=(rc_in, out_in, err_in)):
                rc = upd.main()
            self.assertEqual(rc, expected_exit, (flag, rc_in, stdout_buf.getvalue(), stderr_buf.getvalue()))
            if expected_exit == 1:
                self.assertIn("mirror offline", stderr_buf.getvalue())

    def test_ui_never_claims_up_to_date_on_error(self):
        class _FakeRow:
            def __init__(self):
                self.child = None

            def set_child(self, c):
                self.child = c

            def set_selectable(self, _v):
                pass

            def set_activatable(self, _v):
                pass

        stub = types.SimpleNamespace(
            updates=[],
            _errors=["Official repository check failed (exit 1): mirror offline"],
            _filter="all",
            _query="",
            _dl_kib=0.0,
            count_lbl=_FakeLabel(),
            summary=_FakeLabel(),
            chips={k: _FakeChip() for k in ("all", "official", "AUR", "flatpak")},
            list_box=_FakeListBox(),
            refresh=lambda: False,
            _clear_filters=lambda: False,
        )
        stub._visible = lambda: upd.UpdaterWindow._visible(stub)

        plates = []

        def fake_plate(**kw):
            plates.append(kw)
            return kw

        with mock.patch.object(upd, "empty_plate", side_effect=fake_plate), \
             mock.patch.object(upd.Gtk, "ListBoxRow", _FakeRow):
            upd.UpdaterWindow._render_counts(stub)
            upd.UpdaterWindow._render_rows(stub)

        self.assertEqual(stub.count_lbl.label, "!")
        self.assertIn("Could not check for updates", stub.summary.label)
        self.assertNotIn("up to date", stub.summary.label.lower())
        self.assertEqual(len(plates), 1)
        self.assertIn("Could not check for updates", plates[0]["title"])
        self.assertNotIn("up to date", plates[0]["title"].lower())

        # Happy path: no errors and no updates -> up to date.
        plates.clear()
        stub._errors = []
        with mock.patch.object(upd, "empty_plate", side_effect=fake_plate), \
             mock.patch.object(upd.Gtk, "ListBoxRow", _FakeRow):
            upd.UpdaterWindow._render_counts(stub)
            upd.UpdaterWindow._render_rows(stub)
        self.assertEqual(stub.count_lbl.label, "0")
        self.assertEqual(stub.summary.label, "Your system is up to date.")
        self.assertIn("up to date", plates[0]["title"].lower())


if __name__ == "__main__":
    unittest.main()
