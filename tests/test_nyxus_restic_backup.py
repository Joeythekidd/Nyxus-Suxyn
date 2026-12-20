#!/usr/bin/env python3
"""Tests for bin/nyxus-restic-backup (bak-user / bak-restore-test).

Runs the real tool against a REAL restic repository in a throw-away folder
stand-in drive, with a SEALED PATH: a stub dir holding only stand-ins
(secret-tool backed by a file, notify-send / systemctl that only log, nice /
ionice pass-throughs) plus a link to restic. Nothing touches the real keyring,
the real systemd user manager, the real desktop, or the real $HOME.

    python3 -m unittest tests/test_nyxus_restic_backup.py
Needs restic on the host (skipped otherwise).
"""
from __future__ import annotations

import fcntl
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
TOOL = REPO_ROOT / "bin" / "nyxus-restic-backup"
PY = sys.executable
RESTIC = shutil.which("restic")
PASSWORD = "correct horse battery staple 1205"

STUB_SECRET_TOOL = r"""#!/bin/sh
# file-backed stand-in for secret-tool; logs argv (the password must never be in it)
printf '%s\n' "$*" >> "$STUBLOG/secret-tool.argv"
[ -f "$STUBLOG/keyring-unavailable" ] && { echo "Cannot autolaunch D-Bus without X11 \$DISPLAY" >&2; exit 1; }
case "$1" in
  store) /usr/bin/cat > "$STUBLOG/keyring.secret"; exit 0 ;;
  lookup) [ -s "$STUBLOG/keyring.secret" ] || exit 1; /usr/bin/cat "$STUBLOG/keyring.secret"; exit 0 ;;
esac
exit 1
"""
STUB_LOGGER = """#!/bin/sh
printf '%s\\n' "$*" >> "$STUBLOG/{name}.log"
{tail}
"""
STUB_PASS = """#!/bin/sh
# nice/ionice stand-in: drop its own options, run the rest
while [ $# -gt 0 ]; do case "$1" in -n|-c) shift 2;; -*) shift;; *) break;; esac; done
exec "$@"
"""
SYSTEMCTL_TAIL = """case "$*" in *show*) printf 'UnitFileState=enabled\\nActiveState=active\\nNextElapseUSecRealtime=Sun 2026-12-06 01:00:00 EST\\n';; esac
exit 0"""


@unittest.skipUnless(RESTIC, "restic not installed")
class ResticBackupTest(unittest.TestCase):
    def setUp(self):
        base = os.environ.get("NYXUS_TEST_TMP") or None
        self.tmp = Path(tempfile.mkdtemp(prefix="rb-test-", dir=base))
        self.home = self.tmp / "home"
        self.drive = self.tmp / "drive"
        self.stub = self.tmp / "stub"
        self.log = self.tmp / "stublog"
        for d in (self.home, self.drive, self.stub, self.log):
            d.mkdir()
        (self.stub / "secret-tool").write_text(STUB_SECRET_TOOL)
        (self.stub / "notify-send").write_text(STUB_LOGGER.format(name="notify", tail="exit 0"))
        (self.stub / "systemctl").write_text(STUB_LOGGER.format(name="systemctl", tail=SYSTEMCTL_TAIL))
        for n in ("nice", "ionice"):
            (self.stub / n).write_text(STUB_PASS)
        for n in os.listdir(self.stub):
            os.chmod(self.stub / n, 0o755)
        os.symlink(RESTIC, self.stub / "restic")
        # sample personal data (never the real home)
        h = self.home
        (h / "Documents").mkdir()
        (h / "Documents" / "letter.txt").write_text("dear archive\n" * 50)
        (h / "Pictures").mkdir()
        (h / "Pictures" / "photo.bin").write_bytes(os.urandom(300_000))
        (h / ".cache" / "big").mkdir(parents=True)
        (h / ".cache" / "big" / "junk").write_bytes(b"x" * 1000)
        (h / "proj" / "node_modules" / "dep").mkdir(parents=True)
        (h / "proj" / "node_modules" / "dep" / "index.js").write_text("module.exports=1\n")
        (h / "proj" / "main.py").write_text("print('hi')\n")
        (h / ".aws").mkdir()
        (h / ".aws" / "credentials").write_text("[default]\naws_secret_access_key=NOTREAL\n")
        (h / ".aws" / "config").write_text("[default]\nregion=x\n")
        (h / ".nyxus-signing").mkdir()
        (h / ".nyxus-signing" / "key.pem").write_text("PRIVATE TEST KEY\n")
        (h / "Music").mkdir()
        (h / "Music" / "song.mp3").write_bytes(os.urandom(5000))
        self.repo = str(self.drive / "restic-test")

    def tearDown(self):
        if os.environ.get("NYXUS_TEST_KEEP"):
            print("kept", self.tmp)
            return
        shutil.rmtree(self.tmp, ignore_errors=True)

    # ── helpers ──
    def env(self, **extra):
        e = {"HOME": str(self.home), "PATH": str(self.stub), "STUBLOG": str(self.log),
             "LANG": "C.UTF-8", "TMPDIR": str(self.tmp)}
        e.update(extra)
        return e

    def run_tool(self, *args, stdin=None, check_json=True, **envx):
        p = subprocess.run([PY, str(TOOL), *args, "--json"], input=stdin, capture_output=True,
                           text=True, env=self.env(**envx), timeout=600)
        out = json.loads(p.stdout.strip().splitlines()[-1]) if (check_json and p.stdout.strip()) else {}
        return p.returncode, out, p

    def setup_repo(self):
        rc, out, p = self.run_tool("setup", "--repo", self.repo, stdin=PASSWORD + "\n")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        return out

    def restic_direct(self, *args):
        env = self.env(RESTIC_REPOSITORY=self.repo, RESTIC_PASSWORD_COMMAND=f"{self.stub}/secret-tool lookup x")
        return subprocess.run([RESTIC, *args], capture_output=True, text=True, env=env, timeout=600)

    def snapshot_paths(self, snap="latest"):
        p = self.restic_direct("ls", "--json", snap)
        self.assertEqual(p.returncode, 0, p.stderr)
        return {json.loads(ln).get("path") for ln in p.stdout.splitlines()
                if '"struct_type":"node"' in ln}

    def all_text_under(self, *roots):
        blob = ""
        for r in roots:
            for f in Path(r).rglob("*"):
                if f.is_file() and f.name != "keyring.secret":
                    try:
                        blob += f.read_text(errors="replace")
                    except OSError:
                        pass
        return blob

    # ── tests ──
    def test_01_unconfigured_status(self):
        rc, out, _ = self.run_tool("status")
        self.assertEqual(rc, 0)
        self.assertFalse(out["configured"])
        rc, out, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertIn("No backup place", out["message"])

    def test_02_setup_rejects_short_password_and_unavailable_keyring(self):
        rc, out, _ = self.run_tool("setup", "--repo", self.repo, stdin="short\n")
        self.assertEqual(rc, 1)
        self.assertIn("8 characters", out["message"])
        (self.log / "keyring-unavailable").touch()
        rc, out, _ = self.run_tool("setup", "--repo", self.repo, stdin=PASSWORD + "\n")
        self.assertEqual(rc, 1)
        self.assertIn("keyring", out["message"].lower())
        self.assertFalse(Path(self.repo).exists())

    def test_03_full_cycle(self):
        out = self.setup_repo()
        self.assertTrue(out["created"])
        self.assertTrue((Path(self.repo) / "config").is_file())
        # first backup
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(out["snapshot"])
        paths = self.snapshot_paths()
        h = str(self.home)
        self.assertIn(f"{h}/Documents/letter.txt", paths)
        self.assertIn(f"{h}/proj/main.py", paths)
        self.assertIn(f"{h}/Music/song.mp3", paths)            # include_music defaults on
        self.assertIn(f"{h}/.aws/config", paths)
        for bad in (f"{h}/.cache/big/junk", f"{h}/proj/node_modules/dep/index.js",
                    f"{h}/.aws/credentials", f"{h}/.nyxus-signing/key.pem"):
            self.assertNotIn(bad, paths, bad)
        # incremental: one new file
        (self.home / "Documents" / "new.txt").write_text("new\n")
        rc, out2, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stderr)
        self.assertLessEqual(out2["files_new"], 2)   # new.txt (+ our own state file on the first repeat)
        self.assertIn(f"{self.home}/Documents/new.txt", self.snapshot_paths())
        self.assertLess(out2["added_bytes"], 50_000)
        # if-due right after a good run: skipped
        rc, out3, _ = self.run_tool("run", "--if-due")
        self.assertEqual(rc, 0)
        self.assertTrue(out3["skipped"])
        # ticking the signing key in; Music out
        self.run_tool("set", "include-signing-key", "on")
        self.run_tool("set", "include-music", "off")
        rc, _, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stderr)
        paths = self.snapshot_paths()
        self.assertIn(f"{h}/.nyxus-signing/key.pem", paths)
        self.assertNotIn(f"{h}/Music/song.mp3", paths)
        self.assertNotIn(f"{h}/.aws/credentials", paths)       # never, whatever the config
        # status reflects the good run
        rc, st, _ = self.run_tool("status")
        self.assertTrue(st["last_success"]["ok"])
        self.assertEqual(st["keyring"], "ok")
        self.assertFalse(st["overdue"])
        self.assertTrue(st["repo_size"]["bytes"] > 0)
        # the password is nowhere on disk except the stub keyring, nor in any argv we log
        blob = self.all_text_under(self.home / ".config", self.home / ".local", self.home / ".cache", self.log)
        self.assertNotIn(PASSWORD, blob)
        self.assertNotIn(PASSWORD, (self.log / "secret-tool.argv").read_text())
        # snapshots + browse
        rc, snaps, _ = self.run_tool("snapshots")
        self.assertEqual(rc, 0)
        # three runs on one day: retention (keep-daily 7) keeps the newest of that day
        self.assertGreaterEqual(len(snaps["snapshots"]), 1)
        self.assertEqual(snaps["snapshots"][0]["id"], st["last_success"]["snapshot"])
        rc, ls, _ = self.run_tool("ls", "latest", f"{h}/Documents")
        self.assertEqual(sorted(e["name"] for e in ls["entries"]), ["letter.txt", "new.txt"])
        # restore into a new folder, twice: never overwrites
        dest = self.tmp / "restore-here"
        dest.mkdir()
        rc, r1, p = self.run_tool("restore", "latest", f"{h}/Documents", "--to", str(dest))
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        rc, r2, _ = self.run_tool("restore", "latest", f"{h}/Documents", "--to", str(dest))
        self.assertEqual(rc, 0)
        self.assertNotEqual(r1["to"], r2["to"])
        self.assertTrue(r2["to"].endswith("(2)"))
        got = Path(r1["to"]) / h.lstrip("/") / "Documents" / "letter.txt"
        self.assertEqual(got.read_text(), (self.home / "Documents" / "letter.txt").read_text())
        # restore test (bak-restore-test): hash compare passes
        rc, v, p = self.run_tool("verify", "--sample", "50", "--work", str(self.tmp / "vwork"))
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(v["ok"])
        self.assertGreaterEqual(v["match"], 5)
        # ... and catches silent corruption (content changed, mtime put back)
        f = self.home / "Documents" / "letter.txt"
        stt = f.stat()
        f.write_text("tampered\n" * 50)
        os.utime(f, (stt.st_atime, stt.st_mtime))
        rc, v2, _ = self.run_tool("verify", "--path", f"{h}/Documents", "--work", str(self.tmp / "vwork"))
        self.assertEqual(rc, 1)
        self.assertEqual(v2["mismatch"][0]["path"], str(f))
        # integrity check
        rc, c, p = self.run_tool("check", "--subset", "100%")
        self.assertEqual(rc, 0, p.stdout + p.stderr)

    def test_04_keyring_absent_and_wrong_password(self):
        self.setup_repo()
        (self.log / "keyring.secret").unlink()
        rc, out, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertIn("not in your keyring", out["message"])
        self.assertIn("Backup did not run", (self.log / "notify.log").read_text())
        (self.log / "keyring-unavailable").touch()
        rc, out, _ = self.run_tool("status")
        self.assertEqual(out["keyring"], "unavailable")
        self.assertIn("locked", out["problem"])
        (self.log / "keyring-unavailable").unlink()
        (self.log / "keyring.secret").write_text("the wrong password entirely")
        rc, out, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertIn("does not open", out["message"])
        # setup over an existing repo with the wrong password refuses, keeps the repo
        (self.log / "keyring.secret").write_text(PASSWORD)
        rc, out, _ = self.run_tool("setup", "--repo", self.repo, stdin="another wrong pw\n")
        self.assertEqual(rc, 1)
        self.assertIn("does not open", out["message"])
        # the wrong password never replaced the right one in the keyring
        self.assertEqual((self.log / "keyring.secret").read_text(), PASSWORD)
        # the right one again: connects to the existing backup, creates nothing new
        rc, out, _ = self.run_tool("setup", "--repo", self.repo, stdin=PASSWORD + "\n")
        self.assertEqual(rc, 0)
        self.assertFalse(out["created"])

    def test_05_lock_and_unreachable_and_overdue(self):
        self.setup_repo()
        lock = self.home / ".local/state/nyxus/restic-backup.lock"
        with lock.open("a+") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            rc, out, _ = self.run_tool("run")
            self.assertEqual(rc, 1)
            self.assertTrue(out["busy"])
            rc, out, _ = self.run_tool("run", "--if-due")     # the timer tick: quiet, not a failed unit
            self.assertEqual(rc, 0)
            self.assertTrue(out["busy"] and out["skipped"])
        # drive unplugged: a timer tick is not a failure; a manual run is
        moved = self.tmp / "drive-unplugged"
        self.drive.rename(moved)
        rc, out, _ = self.run_tool("run", "--if-due")
        self.assertEqual(rc, 0)
        self.assertTrue(out["skipped"])
        rc, out, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertIn("not plugged in", out["message"])
        # overdue: last good backup 8 days ago -> one notice per day
        stf = self.home / ".local/state/nyxus/restic-backup.json"
        st = json.loads(stf.read_text())
        t8 = time.time() - 8 * 86400
        st["last_success"] = {"when": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(t8)), "ok": True}
        stf.write_text(json.dumps(st))
        (self.log / "notify.log").write_text("")
        self.run_tool("run", "--if-due")
        self.run_tool("run", "--if-due")
        self.assertEqual((self.log / "notify.log").read_text().count("No backup for 8 days"), 1)
        rc, out, _ = self.run_tool("status")
        self.assertTrue(out["overdue"])
        moved.rename(self.drive)
        # free-space guard
        cfgf = self.home / ".config/nyxus/restic-backup.json"
        cfg = json.loads(cfgf.read_text())
        cfg["min_free_gb"] = 10 ** 9
        cfgf.write_text(json.dumps(cfg))
        rc, out, _ = self.run_tool("run")
        self.assertEqual(rc, 1)
        self.assertIn("free", out["message"])

    def test_06_killed_mid_run_and_drive_pulled(self):
        import ctypes
        ctypes.CDLL(None).prctl(36, 1, 0, 0, 0)   # PR_SET_CHILD_SUBREAPER
        self.setup_repo()
        big = self.home / "Videos"
        big.mkdir()
        for i in range(40):
            (big / f"clip{i}.bin").write_bytes(os.urandom(4_000_000))
        # kill -9 the whole run part-way
        p = subprocess.Popen([PY, str(TOOL), "run", "--json"], env=self.env(), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, start_new_session=True)
        time.sleep(1.2)
        os.killpg(p.pid, signal.SIGKILL)
        p.wait()
        # the orphaned restic is re-parented to us (child subreaper): reap it like init would,
        # or its zombie PID still looks alive and its lock never counts as stale
        deadline = time.time() + 10
        while time.time() < deadline:
            try:
                pid, _ = os.waitpid(-1, os.WNOHANG)
            except ChildProcessError:
                break
            if pid == 0:
                time.sleep(0.05)
        self.restic_direct("unlock")             # what the next run does first (stale locks only)
        c = self.restic_direct("check")
        self.assertEqual(c.returncode, 0, c.stdout + c.stderr)
        rc, out, pr = self.run_tool("run")      # stale lock cleared, run completes
        self.assertEqual(rc, 0, pr.stdout + pr.stderr)
        # drive pulled mid-run: the repo folder vanishes under restic
        for i in range(40):
            (big / f"more{i}.bin").write_bytes(os.urandom(4_000_000))
        for i in range(40):
            (big / f"extra{i}.bin").write_bytes(os.urandom(4_000_000))
        datadir = Path(self.repo) / "data"
        before = sum(1 for f in datadir.rglob("*") if f.is_file())
        p = subprocess.Popen([PY, str(TOOL), "run", "--json"], env=self.env(), stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        deadline = time.time() + 120
        while time.time() < deadline and sum(1 for f in datadir.rglob("*") if f.is_file()) <= before:
            time.sleep(0.02)
        self.drive.rename(self.tmp / "pulled")   # the drive goes away while packs are being written
        out, err = p.communicate(timeout=300)
        self.assertEqual(p.returncode, 1, out + err)
        res = json.loads(out.strip().splitlines()[-1])
        self.assertFalse(res["ok"])
        self.assertTrue(res["message"])
        self.assertNotIn("Traceback", err)
        if self.drive.exists():
            # restic's local backend re-creates missing pack folders on the bare mount point;
            # that stray tree is never a usable repository (no config) and the next run refuses it
            self.assertFalse((self.drive / "restic-test" / "config").exists())
            rc, out, _ = self.run_tool("run")
            self.assertEqual(rc, 1)
            self.drive.rename(self.tmp / "stray-after-pull")
        (self.tmp / "pulled").rename(self.drive)
        # the run could not remove its own lock from a vanished drive; it is stale now (PID gone)
        u = self.restic_direct("unlock")
        self.assertEqual(u.returncode, 0, u.stderr)
        c = self.restic_direct("check", "--read-data")
        self.assertIn("no errors were found", c.stdout)
        self.assertEqual(c.returncode, 0, c.stdout + c.stderr)
        rc, st, _ = self.run_tool("status")
        self.assertFalse(st["last_attempt"]["ok"])
        self.assertTrue(st["problem"])
        rc, out, pr = self.run_tool("run")
        self.assertEqual(rc, 0, pr.stdout + pr.stderr)

    def test_07_retention(self):
        self.setup_repo()
        # 30 daily snapshots in the past, tagged like ours
        for d in range(30, 0, -1):
            ts = time.strftime("%Y-%m-%d 12:00:00", time.localtime(time.time() - d * 86400))
            r = self.restic_direct("backup", str(self.home / "Documents"), "--tag", "nyxus", "--time", ts,
                                   "--host", "testhost")
            self.assertEqual(r.returncode, 0, r.stderr)
        # one foreign snapshot (not ours): must survive retention
        r = self.restic_direct("backup", str(self.home / "proj"), "--tag", "other", "--host", "testhost")
        self.assertEqual(r.returncode, 0, r.stderr)
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stdout + p.stderr)
        self.assertTrue(out["retention"]["ok"])
        self.assertTrue(out["retention"]["pruned"])
        snaps = json.loads(self.restic_direct("snapshots", "--json").stdout)
        ours = [s for s in snaps if "nyxus" in (s.get("tags") or [])]
        self.assertTrue(any("other" in (s.get("tags") or []) for s in snaps))
        # 7 daily + up to 4 weekly + up to 12 monthly over 30 days -> far fewer than 31
        self.assertLessEqual(len(ours), 7 + 4 + 2)
        self.assertGreaterEqual(len(ours), 7)
        c = self.restic_direct("check")
        self.assertEqual(c.returncode, 0, c.stderr)

    def test_08_hostile_inputs(self):
        self.setup_repo()
        self.run_tool("run")
        for sid in ("latest;touch x", "../x", "-o", "zz"):
            rc, out, _ = self.run_tool("ls", sid)
            self.assertEqual(rc, 2, sid)
        rc, out, _ = self.run_tool("restore", "latest", "relative/path", "--to", str(self.tmp))
        self.assertEqual(rc, 2)
        rc, out, _ = self.run_tool("restore", "latest", "/nope", "--to", str(self.tmp / "missing"))
        self.assertEqual(rc, 1)
        rc, out, _ = self.run_tool("restore", "latest", "/does/not/exist", "--to", str(self.tmp))
        self.assertEqual(rc, 1)
        self.assertEqual([d for d in self.tmp.iterdir() if d.name.startswith("Restored")], [])
        rc, out, _ = self.run_tool("set", "include-everything", "on", check_json=True)
        self.assertEqual(rc, 2)
        rc, out, _ = self.run_tool("setup", "--repo", "", stdin=PASSWORD)
        self.assertEqual(rc, 2)

    def test_10_repo_inside_home_is_never_backed_up_into_itself(self):
        self.repo = str(self.home / "BackupDrive" / "restic")
        (self.home / "BackupDrive").mkdir()
        self.setup_repo()
        rc, out, p = self.run_tool("run")
        self.assertEqual(rc, 0, p.stderr)
        paths = self.snapshot_paths()
        self.assertFalse(any(x.startswith(self.repo) for x in paths if x))
        self.assertIn(f"{self.home}/Documents/letter.txt", paths)

    def test_09_excludes_listing_and_schedule(self):
        rc, out, _ = self.run_tool("excludes")
        pats = [r["pattern"] for r in out["excludes"]]
        self.assertIn("$HOME/.aws/credentials", pats)
        self.assertIn("$HOME/.nyxus-signing", pats)
        self.assertTrue(all(r["why"] for r in out["excludes"]))
        rc, out, _ = self.run_tool("schedule", "on")
        self.assertEqual(rc, 0)
        self.assertTrue(out["enabled"])
        self.assertIn("enable --now nyxus-restic-backup.timer", (self.log / "systemctl.log").read_text())


if __name__ == "__main__":
    unittest.main()
