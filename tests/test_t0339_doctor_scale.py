#!/usr/bin/env python3
"""T-0339 (PRP-0583 & PRP-0584): nyxus doctor restore-point/backup separation & check-scale baseline."""
from __future__ import annotations

import importlib.machinery
import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

REPO = Path(__file__).resolve().parent.parent
DOCTOR_PY = REPO / "opt/nyxus/nyxus_doctor.py"
SENTRY_PY = REPO / "opt/nyxus/nyxus_sentry.py"
RESTORE_POINT_BIN = REPO / "bin/nyxus-restore-point"
CHECK_SCALE_PY = REPO / "quickshell/scripts/check-scale.py"
SCALE_BASELINE = REPO / "quickshell/scripts/scale-baseline.json"


def load_module(path: Path, name: str):
    spec = importlib.util.spec_from_loader(name, importlib.machinery.SourceFileLoader(name, str(path)))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


class DoctorBackupSeparationTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="t0339-")
        self.tmp = Path(self._tmp.name)
        self.home = self.tmp / "home"
        self.home.mkdir()
        self.sys_stamp = self.tmp / "var-backup-last.json"
        self.sentry = load_module(SENTRY_PY, "nyxus_sentry_t0339")

    def tearDown(self):
        for p in self.tmp.rglob("*"):
            try:
                os.chmod(p, 0o700 if p.is_dir() else 0o600)
            except OSError:
                pass
        self._tmp.cleanup()

    def fresh_doctor(self, tools=(), sh_fn=None):
        doc = load_module(DOCTOR_PY, f"nyxus_doctor_t0339_{id(self)}")
        doc.HOME = self.home
        doc.SYSTEM_BACKUP_STAMP = self.sys_stamp
        doc.results.clear()
        tool_set = set(tools)
        doc.have = lambda cmd: cmd in tool_set
        if sh_fn is not None:
            doc.sh = sh_fn
        return doc

    def by_name(self, doc) -> dict[str, dict]:
        return {r["name"]: r for r in doc.results}

    def test_restore_points_nonroot_snapper_denied_but_restore_point_succeeds(self):
        now = datetime.now(timezone.utc)
        recent = now - timedelta(hours=2)
        payload = {
            "ok": True,
            "root_error": "",
            "home_error": "",
            "points": [
                {"config": "root", "num": 12, "type": "pre", "date": recent.astimezone().strftime("%Y-%m-%d %H:%M"),
                 "ts": int(recent.timestamp()), "description": "before update"},
                {"config": "root", "num": 11, "type": "single", "date": "2026-12-28 05:00",
                 "ts": int((now - timedelta(days=1)).timestamp()), "description": "daily"},
                {"config": "home", "num": 5, "type": "single", "date": "2026-12-28 05:00",
                 "ts": int((now - timedelta(days=1)).timestamp()), "description": "home daily"},
            ],
        }
        seen_cmds = []

        def fake_sh(cmd, timeout=6):
            seen_cmds.append(cmd)
            if cmd[:2] == ["nyxus-restore-point", "list"]:
                return 0, json.dumps(payload), ""
            if cmd[:2] == ["snapper", "list"]:
                return 1, "", "No permissions.\n"
            raise AssertionError(f"unexpected cmd: {cmd}")

        doc = self.fresh_doctor(tools=("nyxus-restore-point", "snapper"), sh_fn=fake_sh)
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "ok")
        self.assertIn("3 restore points (2 system, 1 home)", row["detail"])
        self.assertIn("2h ago", row["detail"])
        self.assertEqual(seen_cmds, [["nyxus-restore-point", "list", "--json"]])

    def test_restore_points_real_cli_reads_snapshots_without_root(self):
        snap_root = self.tmp / "root-snaps"
        snap_home = self.tmp / "home-snaps"
        recent_utc = (datetime.now(timezone.utc) - timedelta(minutes=30)).strftime("%Y-%m-%d %H:%M:%S")
        older_utc = (datetime.now(timezone.utc) - timedelta(hours=5)).strftime("%Y-%m-%d %H:%M:%S")
        for base, num, dt, desc in (
            (snap_root, "7", recent_utc, "before update"),
            (snap_root, "6", older_utc, "timeline"),
            (snap_home, "3", older_utc, "home timeline"),
        ):
            d = base / num
            d.mkdir(parents=True)
            (d / "info.xml").write_text(
                f"<?xml version='1.0'?><snapshot><type>single</type><num>{num}</num>"
                f"<date>{dt}</date><description>{desc}</description></snapshot>\n",
                encoding="utf-8",
            )

        env = dict(os.environ, NYXUS_SNAP_DIR=str(snap_root), NYXUS_SNAP_HOME_DIR=str(snap_home),
                   PYTHONDONTWRITEBYTECODE="1")

        def run_real_restore_point(cmd, timeout=6):
            self.assertEqual(cmd, ["nyxus-restore-point", "list", "--json"])
            p = subprocess.run([sys.executable, "-B", str(RESTORE_POINT_BIN), "list", "--json"],
                               capture_output=True, text=True, env=env, timeout=timeout)
            return p.returncode, p.stdout, p.stderr

        doc = self.fresh_doctor(tools=("nyxus-restore-point",), sh_fn=run_real_restore_point)
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "ok")
        self.assertIn("3 restore points (2 system, 1 home)", row["detail"])
        self.assertIn("latest ", row["detail"])

    def test_restore_points_zero_recorded_warns_honestly(self):
        payload = {"ok": True, "root_error": "", "home_error": "", "points": []}
        doc = self.fresh_doctor(
            tools=("nyxus-restore-point",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(payload), ""),
        )
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "warn")
        self.assertTrue(row["service"])
        self.assertIn("0 on-disk restore points", row["detail"])
        self.assertFalse(self.sentry.is_unavailable(row))
        live, _muf = self.sentry.findings(doc.results)
        self.assertIn("restore-points", live)

    def test_restore_points_permission_denied_says_could_not_look(self):
        payload = {"ok": False, "root_error": "Permission denied", "home_error": "Permission denied", "points": []}
        doc = self.fresh_doctor(
            tools=("nyxus-restore-point",),
            sh_fn=lambda cmd, timeout=6: (1, json.dumps(payload), ""),
        )
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "warn")
        self.assertIn("could not look", row["detail"])
        self.assertIn("without root", row["detail"])
        self.assertNotIn("0 on-disk", row["detail"])
        self.assertTrue(self.sentry.is_unavailable(row))
        live, muf = self.sentry.findings(doc.results)
        self.assertEqual(live, {})
        self.assertIn("restore-points", muf)

    def test_restore_points_snapper_fallback_permission_denied(self):
        doc = self.fresh_doctor(
            tools=("snapper",),
            sh_fn=lambda cmd, timeout=6: (1, "", "No permissions.\n"),
        )
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "warn")
        self.assertIn("could not look without root", row["detail"])
        self.assertIn("No permissions", row["detail"])
        self.assertNotIn("0 on-disk", row["detail"])
        self.assertTrue(self.sentry.is_unavailable(row))

    def test_restore_points_snapper_fallback_counts_nonzero_snapshots(self):
        table = (
            " # | Type   | Pre # | Date                     | User | Cleanup | Description\n"
            "---+--------+-------+--------------------------+------+---------+------------\n"
            "0  | single |       |                          | root |         | current\n"
            "1  | single |       | Mon 28 Dec 2026 05:15:00 | root | number  | pre-update\n"
            "2  | single |       | Tue 29 Dec 2026 05:15:00 | root | number  | post-update\n"
        )
        doc = self.fresh_doctor(
            tools=("snapper",),
            sh_fn=lambda cmd, timeout=6: (0, table, ""),
        )
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "ok")
        self.assertIn("2 on-disk snapshot(s) via snapper", row["detail"])

    def test_restore_points_snapper_fallback_only_current_warns(self):
        table = (
            " # | Type   | Pre # | Date | User | Cleanup | Description\n"
            "---+--------+-------+------+------+---------+------------\n"
            "0  | single |       |      | root |         | current\n"
        )
        doc = self.fresh_doctor(
            tools=("snapper",),
            sh_fn=lambda cmd, timeout=6: (0, table, ""),
        )
        doc.check_restore_points()
        row = self.by_name(doc)["restore-points"]
        self.assertEqual(row["level"], "warn")
        self.assertIn("0 on-disk restore points", row["detail"])

    def test_backup_fresh_with_timer_enabled_is_ok(self):
        when = (datetime.now() - timedelta(hours=3)).isoformat(timespec="seconds")
        status = {
            "targets": [{"name": "usb-drive", "reachable": True}],
            "last_run": {"ok": True, "when": when, "targets": ["usb-drive"], "files": 420, "bytes": 1048576},
            "schedule": {"enabled": True, "active": True, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "ok")
        self.assertIn(when, row["detail"])
        self.assertIn("usb-drive", row["detail"])
        self.assertIn("3h ago", row["detail"])
        self.assertIn("daily timer on", row["detail"])

    def test_backup_fresh_with_timer_disabled_is_advisory_warn(self):
        when = (datetime.now() - timedelta(hours=4)).isoformat(timespec="seconds")
        status = {
            "targets": [{"name": "usb-drive", "reachable": True}],
            "last_run": {"ok": True, "when": when, "targets": ["usb-drive"]},
            "schedule": {"enabled": False, "active": False, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "warn")
        self.assertFalse(row["service"])
        self.assertIn("usb-drive", row["detail"])
        self.assertIn("daily timer is off", row["detail"])
        self.assertIn("nyxus-backup schedule on", row["fix"])
        live, muf = self.sentry.findings(doc.results)
        self.assertEqual(live, {})
        self.assertIn("backup", muf)

    def test_backup_stale_warns_and_triggers_service_finding(self):
        when = (datetime.now() - timedelta(days=11)).isoformat(timespec="seconds")
        status = {
            "targets": [{"name": "ext-disk", "reachable": False}],
            "last_run": {"ok": True, "when": when, "targets": ["ext-disk"]},
            "schedule": {"enabled": False, "active": False, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "warn")
        self.assertTrue(row["service"])
        self.assertIn("11 days ago", row["detail"])
        self.assertIn("ext-disk", row["detail"])
        self.assertIn("daily timer is off", row["detail"])
        live, _muf = self.sentry.findings(doc.results)
        self.assertIn("backup", live)

    def test_backup_failed_run_fails_and_alarms_sentry(self):
        when = (datetime.now() - timedelta(hours=1)).isoformat(timespec="seconds")
        status = {
            "targets": [{"name": "nas-box", "reachable": True}],
            "last_run": {"ok": False, "when": when, "targets": ["nas-box"]},
            "schedule": {"enabled": True, "active": True, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "fail")
        self.assertTrue(row["service"])
        self.assertIn("failed", row["detail"])
        self.assertIn("nas-box", row["detail"])
        live, _muf = self.sentry.findings(doc.results)
        speak, _st = self.sentry.decide(self.sentry.blank_state(), live, now=1e9)
        self.assertEqual([(c["level"], self.sentry.title_for(c)) for c in speak],
                         [("fail", "Backup needs attention")])

    def test_backup_configured_never_run_warns(self):
        status = {
            "targets": [{"name": "usb-stick", "reachable": False}],
            "last_run": None,
            "schedule": {"enabled": True, "active": True, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "warn")
        self.assertTrue(row["service"])
        self.assertIn("usb-stick", row["detail"])
        self.assertIn("no off-disk backup has run yet", row["detail"])

    def test_backup_not_configured_yet_is_non_nagging_warn(self):
        status = {
            "targets": [],
            "last_run": None,
            "schedule": {"enabled": False, "active": False, "unit": "nyxus-backup.timer"},
        }
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "warn")
        self.assertFalse(row["service"])
        self.assertIn("no off-disk backup destination configured yet", row["detail"])
        live, _muf = self.sentry.findings(doc.results)
        self.assertEqual(live, {})

    def test_backup_permission_denied_reports_could_not_look(self):
        # 1. CLI permission error
        doc = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (1, "", "Permission denied\n"),
        )
        doc.check_off_disk_backup()
        row = self.by_name(doc)["backup"]
        self.assertEqual(row["level"], "warn")
        self.assertIn("could not look", row["detail"])
        self.assertIn("without permission", row["detail"])
        self.assertTrue(self.sentry.is_unavailable(row))

        # 2. Unreadable state file hidden behind empty nyxus-backup status
        locked = self.tmp / "locked-backup.json"
        locked.write_text('{"last_run": {"ok": true}}\n', encoding="utf-8")
        status = {"targets": [], "last_run": None, "state": str(locked), "schedule": {"enabled": False}}
        doc2 = self.fresh_doctor(
            tools=("nyxus-backup",),
            sh_fn=lambda cmd, timeout=6: (0, json.dumps(status), ""),
        )
        if os.geteuid() != 0:
            os.chmod(locked, 0)
            try:
                doc2.check_off_disk_backup()
            finally:
                os.chmod(locked, stat.S_IRUSR | stat.S_IWUSR)
        else:
            with mock.patch.object(Path, "open", side_effect=PermissionError(13, "Permission denied")):
                doc2.check_off_disk_backup()
        row2 = self.by_name(doc2)["backup"]
        self.assertEqual(row2["level"], "warn")
        self.assertIn("could not look", row2["detail"])
        self.assertTrue(self.sentry.is_unavailable(row2))

        # 3. Unreadable legacy stamp file when nyxus-backup is absent
        stamp_dir = self.home / ".local/state/nyxus"
        stamp_dir.mkdir(parents=True, exist_ok=True)
        stamp = stamp_dir / "backup-last.json"
        stamp.write_text('{"ok": true}\n', encoding="utf-8")
        doc3 = self.fresh_doctor(tools=())
        if os.geteuid() != 0:
            os.chmod(stamp, 0)
            try:
                doc3.check_off_disk_backup()
            finally:
                os.chmod(stamp, stat.S_IRUSR | stat.S_IWUSR)
        else:
            with mock.patch.object(Path, "read_text", side_effect=PermissionError(13, "Permission denied")):
                doc3.check_off_disk_backup()
        row3 = self.by_name(doc3)["backup"]
        self.assertEqual(row3["level"], "warn")
        self.assertIn("could not look", row3["detail"])
        self.assertTrue(self.sentry.is_unavailable(row3))

    def test_backup_legacy_stamps_fresh_stale_failed_and_state_fallback(self):
        stamp_dir = self.home / ".local/state/nyxus"
        stamp_dir.mkdir(parents=True)
        stamp = stamp_dir / "backup-last.json"

        # Fresh legacy stamp -> ok
        fresh = (datetime.now() - timedelta(hours=2)).isoformat(timespec="seconds")
        stamp.write_text(json.dumps({"ok": True, "when": fresh}), encoding="utf-8")
        doc = self.fresh_doctor(tools=())
        doc.check_off_disk_backup()
        self.assertEqual(self.by_name(doc)["backup"]["level"], "ok")

        # Stale legacy stamp -> warn (service=True)
        stale = (datetime.now() - timedelta(days=9)).isoformat(timespec="seconds")
        stamp.write_text(json.dumps({"ok": True, "when": stale}), encoding="utf-8")
        doc2 = self.fresh_doctor(tools=())
        doc2.check_off_disk_backup()
        r2 = self.by_name(doc2)["backup"]
        self.assertEqual(r2["level"], "warn")
        self.assertTrue(r2["service"])
        self.assertIn("9 days ago", r2["detail"])

        # Failed system stamp -> fail (service=True)
        stamp.unlink()
        self.sys_stamp.write_text(json.dumps({"ok": False, "when": fresh}), encoding="utf-8")
        doc3 = self.fresh_doctor(tools=())
        doc3.check_off_disk_backup()
        r3 = self.by_name(doc3)["backup"]
        self.assertEqual(r3["level"], "fail")
        self.assertTrue(r3["service"])
        self.sys_stamp.unlink()

        # Fallback to ~/.local/state/nyxus/backup.json when nyxus-backup is not on PATH
        (stamp_dir / "backup.json").write_text(
            json.dumps({"last_run": {"ok": True, "when": fresh, "targets": ["usb-drive"]}}),
            encoding="utf-8",
        )
        doc4 = self.fresh_doctor(tools=())
        doc4.check_off_disk_backup()
        r4 = self.by_name(doc4)["backup"]
        self.assertEqual(r4["level"], "ok")
        self.assertIn("usb-drive", r4["detail"])

    def test_check_backup_separates_restore_points_and_off_disk_backup(self):
        now = datetime.now(timezone.utc)
        snap_dt = now - timedelta(hours=1)
        rp_payload = {
            "ok": True,
            "root_error": "",
            "home_error": "",
            "points": [
                {"config": "root", "num": i, "type": "single",
                 "date": snap_dt.astimezone().strftime("%Y-%m-%d %H:%M"),
                 "ts": int(snap_dt.timestamp()), "description": "snap"}
                for i in range(1, 16)
            ] + [
                {"config": "home", "num": i, "type": "single",
                 "date": snap_dt.astimezone().strftime("%Y-%m-%d %H:%M"),
                 "ts": int(snap_dt.timestamp()), "description": "home"}
                for i in range(1, 6)
            ],
        }
        old_run = (datetime.now() - timedelta(days=11)).isoformat(timespec="seconds")
        bk_payload = {
            "targets": [{"name": "ext-drive", "reachable": False}],
            "last_run": {"ok": True, "when": old_run, "targets": ["ext-drive"]},
            "schedule": {"enabled": False, "active": False, "unit": "nyxus-backup.timer"},
        }

        def fake_sh(cmd, timeout=6):
            if cmd[:2] == ["nyxus-restore-point", "list"]:
                return 0, json.dumps(rp_payload), ""
            if cmd[:2] == ["nyxus-backup", "status"]:
                return 0, json.dumps(bk_payload), ""
            raise AssertionError(f"unexpected cmd: {cmd}")

        doc = self.fresh_doctor(tools=("nyxus-restore-point", "nyxus-backup", "snapper"), sh_fn=fake_sh)
        doc.check_backup()
        by = self.by_name(doc)
        self.assertEqual(set(by), {"restore-points", "backup"})
        self.assertEqual(by["restore-points"]["level"], "ok")
        self.assertIn("20 restore points (15 system, 5 home)", by["restore-points"]["detail"])
        self.assertEqual(by["backup"]["level"], "warn")
        self.assertIn("11 days ago", by["backup"]["detail"])
        self.assertIn("daily timer is off", by["backup"]["detail"])
        self.assertNotIn("no recorded restore point to trust", by["backup"]["if_ignored"])
        # JSON contract: only legal levels (ok/warn/fail) so CLI & SetPageHealth never mis-render
        js = doc.as_json()
        self.assertTrue(all(c["level"] in ("ok", "warn", "fail") for c in js["checks"]))
        self.assertEqual(js["summary"], {"ok": 1, "warn": 1, "fail": 0})
        self.assertEqual(js["exit"], 0)


class ScaleBaselineTests(unittest.TestCase):
    def test_check_scale_exits_zero_and_baseline_tightened(self):
        proc = subprocess.run(
            [sys.executable, "-B", str(CHECK_SCALE_PY)],
            cwd=str(REPO),
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)
        self.assertEqual(proc.stderr, "")

        base = json.loads(SCALE_BASELINE.read_text(encoding="utf-8"))
        files = base["files"]
        totals = base["_totals"]
        self.assertEqual(files.get("PlanetSky.qml"), {"time": 1})
        self.assertEqual(
            totals,
            {k: sum(v.get(k, 0) for v in files.values()) for k in ("gap", "type", "time")},
        )
        self.assertLessEqual(totals["gap"], 60)
        self.assertLessEqual(totals["type"], 29)
        self.assertLessEqual(totals["time"], 6)
        self.assertTrue(all(v > 0 for entry in files.values() for v in entry.values()))


if __name__ == "__main__":
    unittest.main()
