#!/usr/bin/env python3
"""Q-035 unit tests for recovery-io.py: crash restore (where/quick), Reset this PC (preview/apply/undo),
safe mode at the next sign-in, and the readable crash report. Every test runs in its own throwaway HOME
(under $TMPDIR); nothing outside it is read or written. Run: python3 tests/test_recovery_io_q035.py"""
from __future__ import annotations

import hashlib
import importlib.machinery
import importlib.util
import json
import os
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

IO = Path(__file__).resolve().parent.parent / "recovery-io.py"


def load_io(name):
    """recovery-io.py as a module, in this process (its name has a dash, so not a plain import)."""
    loader = importlib.machinery.SourceFileLoader(name, str(IO))
    spec = importlib.util.spec_from_loader(name, loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="q035-io-"))
        self.home = self.tmp / "home" / "tester"
        (self.home / ".config" / "nyxus").mkdir(parents=True)
        self.hypr = self.tmp / "hypr"
        self.hypr.mkdir()
        self.crash = self.tmp / "crashes"
        self.crash.mkdir()
        self.skel = self.tmp / "skel"          # the fresh-install defaults (/etc/skel/.config/nyxus); empty here
        self.skel.mkdir()

    def io(self, *args, env=None):
        e = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin"), "USER": "tester",
             "NYXUS_HYPR_CONF_DIR": str(self.hypr), "NYXUS_CRASH_DIR": str(self.crash),
             "NYXUS_SKEL_DIR": str(self.skel)}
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

    def snapshot(self):
        res = {}
        for root in (self.home, self.hypr):
            for f in sorted(root.rglob("*")):
                if f.is_file() and "recovery" not in f.parts:
                    st = f.stat()
                    res[str(f)] = (hashlib.sha256(f.read_bytes()).hexdigest(), stat.S_IMODE(st.st_mode), int(st.st_mtime))
        return res

    def test_standard_copy_put_in_place_and_undo_gives_the_own_one_back(self):
        self.seed()
        (self.skel / "accent.json").write_text('{"standard": true}')
        r = self.io("reset-apply", "look")
        self.assertTrue(r["ok"], r)
        acc = self.home / ".config" / "nyxus" / "accent.json"
        self.assertEqual(acc.read_text(), '{"standard": true}', "a fresh install's copy is put in place")
        self.assertFalse((self.home / ".config" / "nyxus" / "layout.toml").exists(), "no standard copy: moved only")
        self.assertTrue(self.io("reset-undo", r["bundle"])["ok"])
        self.assertEqual(acc.read_text(), "{}")

    def test_killed_part_way_is_listed_as_interrupted_and_undo_puts_everything_back(self):
        self.seed()
        before = self.snapshot()
        kill = self.tmp / "kill-mid.py"            # SIGKILL right after the Nth file has moved (verifier's repro)
        kill.write_text("import importlib.machinery, importlib.util, os, signal, sys\n"
                        "ld = importlib.machinery.SourceFileLoader('rio', sys.argv[1])\n"
                        "m = importlib.util.module_from_spec(importlib.util.spec_from_loader('rio', ld))\n"
                        "ld.exec_module(m)\n"
                        "real = m._move; n = {'c': 0}\n"
                        "def mv(s, d):\n    real(s, d); n['c'] += 1\n"
                        "    if n['c'] == int(sys.argv[2]): os.kill(os.getpid(), signal.SIGKILL)\n"
                        "m._move = mv\nsys.exit(m.cmd_reset_apply([sys.argv[3]]))\n")
        e = {"HOME": str(self.home), "PATH": os.environ.get("PATH", "/usr/bin"), "USER": "tester",
             "NYXUS_HYPR_CONF_DIR": str(self.hypr), "NYXUS_CRASH_DIR": str(self.crash), "NYXUS_SKEL_DIR": str(self.skel)}
        p = subprocess.run([sys.executable, "-I", str(kill), str(IO), "3", "look,shortcuts,startup,defaults"],
                           env=e, capture_output=True, text=True, timeout=60)
        self.assertEqual(p.returncode, -signal.SIGKILL, p.stderr)
        self.assertNotEqual(self.snapshot(), before, "the kill really left the reset half done")
        lst = self.io("reset-list")["bundles"]
        self.assertEqual(len(lst), 1)
        self.assertTrue(lst[0]["interrupted"] and not lst[0]["undone"])
        self.assertGreaterEqual(lst[0]["files"], 3)
        u = self.io("reset-undo", lst[0]["path"])
        self.assertTrue(u["ok"] and u["interrupted"], u)
        self.assertEqual(self.snapshot(), before, "undo of the interrupted reset is byte-identical")

    def test_bundle_without_a_journal_from_an_older_build_can_still_be_undone(self):
        self.seed()
        before = self.snapshot()
        b = self.home / ".local" / "state" / "nyxus" / "recovery" / "reset-20261204-120000"
        for rel, src in (("look/accent.json", self.home / ".config/nyxus/accent.json"),
                         ("startup/tool.desktop", self.home / ".config/autostart/tool.desktop")):
            (b / "files" / rel).parent.mkdir(parents=True, exist_ok=True)
            os.replace(src, b / "files" / rel)
        lst = self.io("reset-list")["bundles"]
        self.assertTrue(lst and lst[0]["interrupted"] and lst[0]["files"] == 2, lst)
        self.assertTrue(self.io("reset-undo", str(b))["ok"])
        self.assertEqual(self.snapshot(), before)

    def test_second_undo_is_refused(self):
        self.seed()
        r = self.io("reset-apply", "settings,look")
        self.assertTrue(self.io("reset-undo", r["bundle"])["ok"])
        (self.home / ".config" / "nyxus" / "settings.json").write_text('{"schema_version": 5, "newer": 1}')
        u = self.io("reset-undo", r["bundle"])
        self.assertFalse(u["ok"])
        self.assertIn("newer", (self.home / ".config" / "nyxus" / "settings.json").read_text())

    def test_journal_is_written_before_the_first_move(self):
        self.seed()
        env_keep = dict(os.environ)
        os.environ.update({"HOME": str(self.home), "NYXUS_HYPR_CONF_DIR": str(self.hypr), "NYXUS_SKEL_DIR": str(self.skel)})
        try:
            m = load_io("rio_j")
            seen = []
            real = m._move

            def mv(s, d):
                b = Path(d).parents[2]
                seen.append((b / "manifest.json").is_file())
                real(s, d)
            m._move = mv
            m.out = lambda obj: 0
            m.cmd_reset_apply(["look,startup"])
        finally:
            os.environ.clear()
            os.environ.update(env_keep)
        self.assertTrue(seen and all(seen), "every move happens with the journal already on disk")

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

    def test_mask_host_before_user_any_case_and_encoding(self):
        m = load_io("rio_m")
        m._identity = lambda: (["/srv/u/alice"], ["alice-box"], ["alice"], ["Alicia", "Example"])
        tail_ip = ".".join(("100", "101", "102", "103"))          # a tailnet address, built so no literal one is committed
        leak = ("alice-box ALICE-BOX Alice-Box.lan /srv/u/alice/x %2Fsrv%2Fu%2Falice%2Fy %2fsrv%2fu%2falice "
                "%252Fsrv%252Fu%252Falice \\/srv\\/u\\/alice\\/z file:///srv/u/alice/q ALICE alice@alice-box "
                "%61lice SURALICE alice2 ALICIA example from " + tail_ip + " fd7a:115c:a1e0:ab12::1 "
                "box.tail1234.ts.net aa:bb:cc:dd:ee:ff /srv/u/./alice/w")
        t = m._mask(leak)
        low = t.lower()
        for tok in ("alice", "example", tail_ip, "fd7a", "ts.net", "aa:bb", "%61"):
            self.assertNotIn(tok, low, t)
        self.assertIn("<host>.lan", t)
        self.assertIn("~/x", t)

    def test_mask_uses_who_runs_it(self):
        import pwd
        import socket
        m = load_io("rio_r")
        me = pwd.getpwuid(os.getuid()).pw_name
        host = socket.gethostname()
        leak = "%s %s %s %s/x" % (me.upper(), host.upper(), host + ".lan", pwd.getpwuid(os.getuid()).pw_dir)
        t = m._mask(leak).lower()
        if len(me) >= 3:
            self.assertNotIn(me.lower(), t)
        if len(host) >= 3:
            self.assertNotIn(host.lower(), t)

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
