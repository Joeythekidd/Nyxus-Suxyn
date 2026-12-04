#!/usr/bin/env python3
"""Q-035 unit tests for recovery-io.py: crash restore (where/quick), Reset this PC (preview/apply/undo),
safe mode at the next sign-in, and the readable crash report. Every test runs in its own throwaway HOME
(under $TMPDIR); nothing outside it is read or written. Run: python3 tests/test_recovery_io_q035.py"""
from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

IO = Path(__file__).resolve().parent.parent / "recovery-io.py"


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="q035-io-"))
        self.home = self.tmp / "home" / "tester"
        (self.home / ".config" / "nyxus").mkdir(parents=True)
        self.hypr = self.tmp / "hypr"
        self.hypr.mkdir()
        self.crash = self.tmp / "crashes"
        self.crash.mkdir()

    def io(self, *args, env=None):
        e = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin"), "USER": "tester",
             "NYXUS_HYPR_CONF_DIR": str(self.hypr), "NYXUS_CRASH_DIR": str(self.crash)}
        e.update(env or {})
        p = subprocess.run([sys.executable, "-I", str(IO), *args], capture_output=True, text=True, env=e, timeout=60)
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout)

    def write(self, rel, text):
        f = self.home / rel
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)
        return f


class CrashRestore(Base):
    def state(self):
        return self.home / ".local" / "state" / "nyxus"

    def test_save_keeps_where_of_open_apps_only_and_is_private(self):
        r = self.io("session-save", json.dumps({"open": ["files", "settings"],
                                                "where": {"files": "/x/Documents", "settings": "recovery",
                                                          "notes": "/not/open", "viewer": "bad\nline"}}))
        self.assertEqual(r["where"], {"files": "/x/Documents", "settings": "recovery"})
        f = self.state() / "session.json"
        self.assertEqual(stat.S_IMODE(f.stat().st_mode), 0o600)

    def crash_record(self, rc, ran):
        self.state().mkdir(parents=True, exist_ok=True)
        (self.state() / "shell-exit.json").write_text(json.dumps({"rc": rc, "at": int(time.time()), "ran": ran}))

    def test_crash_gives_list_where_and_not_quick(self):
        self.io("session-save", json.dumps({"open": ["files", "notes"], "where": {"files": "/x/Pictures"}}))
        self.crash_record(139, 300)
        r = self.io("session-check")
        self.assertTrue(r["crash"])
        self.assertEqual(r["apps"], ["files", "notes"])
        self.assertEqual(r["where"], {"files": "/x/Pictures"})
        self.assertFalse(r["quick"])
        self.assertFalse(self.io("session-check")["crash"], "one decision per exit record")

    def test_quick_second_crash_is_flagged(self):
        self.io("session-save", json.dumps({"open": ["media"]}))
        self.crash_record(134, 20)
        r = self.io("session-check")
        self.assertTrue(r["crash"] and r["quick"])

    def test_deliberate_restart_is_not_a_crash(self):
        self.io("session-save", json.dumps({"open": ["media"]}))
        self.crash_record(143, 500)
        self.assertFalse(self.io("session-check")["crash"])


class ResetThisPC(Base):
    def seed(self):
        self.write(".config/nyxus/settings.json", json.dumps({"schema_version": 5, "lock_scene": "sky", "bar_quiet": True,
                                                              "zz_unknown": 1}))
        self.write(".config/nyxus/accent.json", "{}")
        self.write(".config/nyxus/layout.toml", "rows=2")
        self.write(".config/nyxus/viewer.json", "{}")
        self.write(".config/nyxus/notes/keep-me.md", "my note")          # data: never in any category
        self.write(".config/nyxus/secrets.env", "X=1")                   # data: never in any category
        self.write(".config/autostart/tool.desktop", "[Desktop Entry]")
        self.write(".config/mimeapps.list", "[Default Applications]")
        (self.hypr / "nyxus-user-binds.conf").write_text("bind = SUPER, F1, exec, true\n")

    def test_preview_counts_and_groups(self):
        self.seed()
        r = self.io("reset-preview")
        cats = {c["id"]: c for c in r["categories"]}
        self.assertEqual(cats["settings"]["count"], 3)
        names = {g["name"] for g in cats["settings"]["groups"]}
        self.assertTrue({"Lock screen", "Taskbar", "Other"} <= names)
        self.assertEqual(cats["look"]["count"], 2)
        self.assertEqual(cats["shortcuts"]["count"], 1)
        self.assertEqual(cats["startup"]["files"], ["~/.config/autostart/tool.desktop"])
        flat = json.dumps(r)
        self.assertNotIn("keep-me.md", flat)
        self.assertNotIn("secrets.env", flat)
        self.assertTrue(r["kept"])

    def test_apply_then_undo_round_trip(self):
        self.seed()
        r = self.io("reset-apply", "settings,look,shortcuts,startup")       # defaults + apps left alone
        self.assertTrue(r["ok"], r)
        self.assertTrue(r["settings"])
        c = self.home / ".config"
        self.assertTrue((c / "nyxus" / "settings.json").exists(), "settings.json is copied, the shell resets it")
        self.assertFalse((c / "nyxus" / "accent.json").exists())
        self.assertFalse((c / "autostart" / "tool.desktop").exists())
        self.assertTrue((c / "mimeapps.list").exists(), "a category left alone is not touched")
        self.assertTrue((c / "nyxus" / "viewer.json").exists())
        self.assertTrue((c / "nyxus" / "notes" / "keep-me.md").exists())
        blank = (self.hypr / "nyxus-user-binds.conf").read_text()
        self.assertTrue(blank.startswith("# Reset by Nyxus Recovery"), "a sourced hypr file is blanked, never removed")
        # the shell would now reset settings.json; then something writes a new accent before the undo
        (c / "nyxus" / "settings.json").write_text('{"schema_version": 5}')
        (c / "nyxus" / "accent.json").write_text('{"new": 1}')
        u = self.io("reset-undo", r["bundle"])
        self.assertTrue(u["ok"], u)
        self.assertEqual(json.loads((c / "nyxus" / "settings.json").read_text())["lock_scene"], "sky")
        self.assertEqual((c / "nyxus" / "accent.json").read_text(), "{}")
        self.assertTrue((c / "autostart" / "tool.desktop").exists())
        self.assertIn("bind = SUPER", (self.hypr / "nyxus-user-binds.conf").read_text())
        kept_after = list(Path(r["bundle"]).glob("after-reset-*/look/accent.json"))
        self.assertEqual(len(kept_after), 1, "what was written after the reset is kept, not overwritten")
        self.assertTrue(self.io("reset-list")["bundles"][0]["undone"])

    def test_apply_needs_a_choice_and_undo_refuses_foreign_paths(self):
        self.assertFalse(self.io("reset-apply", "")["ok"])
        self.assertFalse(self.io("reset-undo", str(self.tmp))["ok"])


class SafeNext(Base):
    def test_on_state_off(self):
        self.assertFalse(self.io("safe-next", "state")["armed"])
        self.assertTrue(self.io("safe-next", "on")["armed"])
        st = self.home / ".local" / "state" / "nyxus"
        (st / "safe-last-login").write_text("at=1764850000\nreason=settings\n")
        r = self.io("safe-next", "state")
        self.assertTrue(r["armed"])
        self.assertEqual(r["last"]["reason"], "settings")
        self.assertFalse(self.io("safe-next", "off")["armed"])
        self.assertTrue((st / "safe-next-login.cancelled").exists(), "turning it off puts the flag aside")
        self.assertTrue(self.io("safe-next", "state", env={"NYXUS_SAFE_MODE": "1"})["active"])


class CrashReport(Base):
    def stubs(self):
        b = self.tmp / "bin"
        b.mkdir()
        (b / "coredumpctl").write_text("#!/bin/sh\ncat <<'X'\n Storage: /var/lib/systemd/coredump/core.x (present)\n"
                                       " Signal: 11 (SEGV)\n   #0  0x1 crash_here (libdemo.so + 0x1)\n"
                                       "   #1  0x2 main (demo + 0x2)\n Command Line: demo --home %s\nX\n" % self.home)
        (b / "journalctl").write_text("#!/bin/sh\necho \"2026-12-04T09:00:00 tester demo[42]: about to fail\"\n")
        for f in b.iterdir():
            f.chmod(0o755)
        return {"NYXUS_COREDUMPCTL": str(b / "coredumpctl"), "NYXUS_JOURNALCTL": str(b / "journalctl")}

    def digest(self, name="20261204-090000-demo.json"):
        f = self.crash / name
        f.write_text(json.dumps({"timestamp": str(int(time.time() * 1e6)), "comm": "demo", "pid": "42",
                                 "signal": "SIGSEGV", "cmdline": "demo --home %s" % self.home}))
        return f

    def test_last_report_is_readable_masked_and_saved_private(self):
        self.digest()
        r = self.io("crash-report", "last", env=self.stubs())
        self.assertTrue(r["ok"], r)
        t = r["text"]
        for want in ("NYXUS CRASH REPORT", "Program     : demo", "crash_here", "about to fail", "THIS SYSTEM",
                     "Nothing was sent anywhere", "kept · "):
            self.assertIn(want, t)
        self.assertNotIn(str(self.home), t)
        self.assertNotIn("tester", t)
        self.assertEqual(r["frames"], 2)
        p = Path(r["path"])
        self.assertTrue(p.is_file() and p.parent == self.crash)
        self.assertEqual(stat.S_IMODE(p.stat().st_mode), 0o600)

    def test_missing_tools_still_give_a_report(self):
        f = self.digest()
        r = self.io("crash-report", str(f), env={"NYXUS_COREDUMPCTL": "/nonexistent/cdc", "NYXUS_JOURNALCTL": "/nonexistent/j"})
        self.assertTrue(r["ok"])
        self.assertIn("no stack was recorded", r["text"])

    def test_refuses_files_outside_the_crash_folder_and_empty(self):
        self.assertFalse(self.io("crash-report", "last")["ok"])
        other = self.tmp / "x.json"
        other.write_text("{}")
        self.assertFalse(self.io("crash-report", str(other))["ok"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
