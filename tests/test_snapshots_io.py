#!/usr/bin/env python3
"""Unit tests for snapshots-io.py (bak-restore-ui / upd-rollback). Everything runs against fixture folders made
in a temp dir: fake restore points (plain folders with an info.xml), a fake live home, a fake pacman log and a
fake package cache. Nothing here reads /.snapshots, /var/log or /var/cache, and nothing runs a root tool.
Run: python3 -I tests/test_snapshots_io.py
"""
import errno
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
IO = HERE / "snapshots-io.py"
INFO = ("<?xml version=\"1.0\"?>\n<snapshot>\n  <type>%s</type>\n  <num>%d</num>\n  <date>%s</date>\n"
        "%s  <description>%s</description>\n  <cleanup>%s</cleanup>\n</snapshot>\n")


def utc(dt):
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M:%S")


class Fx:
    """One fixture world."""

    def __init__(self, root: Path):
        self.root = root
        self.snaps = root / "snaps"
        self.hsnaps = root / "hsnaps"
        self.live = root / "live"
        self.lhome = root / "lhome"
        self.home = self.lhome / "alex"
        self.state = root / "state"
        self.cache = root / "cache"
        self.log = root / "pacman.log"
        for d in (self.snaps, self.hsnaps, self.live, self.home, self.cache):
            d.mkdir(parents=True, exist_ok=True)
        self.now = datetime(2026, 12, 5, 15, 0, 0).astimezone()

    def env(self, **kw):
        e = {"PATH": "/nonexistent-sealed", "HOME": str(self.home), "NYXUS_SNAP_DIR": str(self.snaps),
             "NYXUS_SNAP_HOME_DIR": str(self.hsnaps), "NYXUS_LIVE_ROOT": str(self.live),
             "NYXUS_LIVE_HOME_ROOT": str(self.lhome),
             "NYXUS_PKG_CACHE": str(self.cache), "NYXUS_RESTORE_STATE": str(self.state),
             "NYXUS_NOW": str(int(self.now.timestamp())), "LANG": "C.UTF-8"}
        e.update(kw)
        return e

    def point(self, config, num, when, typ="single", desc="timeline", cleanup="timeline", pre=0, files=None):
        base = (self.hsnaps if config == "home" else self.snaps) / str(num)
        (base / "snapshot").mkdir(parents=True, exist_ok=True)
        (base / "info.xml").write_text(INFO % (typ, num, utc(when), ("  <pre_num>%d</pre_num>\n" % pre) if pre else "",
                                               desc, cleanup))
        for rel, body in (files or {}).items():
            p = base / "snapshot" / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(body)
        return base / "snapshot"

    def run(self, *args, **kw):
        p = subprocess.run([sys.executable, "-I", str(IO)] + list(args), capture_output=True, text=True,
                           env=self.env(**kw), timeout=60)
        if p.returncode != 0 and not p.stdout.strip():
            raise AssertionError("snapshots-io %s failed: %s" % (args, p.stderr))
        return json.loads(p.stdout)


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="snapio-", dir=os.environ.get("SNAPIO_TMP") or None))
        self.fx = Fx(self.tmp)

    def tearDown(self):
        for dp, dn, _fn in os.walk(self.tmp):
            for d in dn:
                try:
                    os.chmod(os.path.join(dp, d), 0o755)
                except OSError:
                    pass
        shutil.rmtree(self.tmp, ignore_errors=True)


class ListTests(Base):
    def test_no_snapshots(self):
        v = self.fx.run("list")
        self.assertTrue(v["ok"])
        self.assertEqual(v["points"], [])
        self.assertIsNone(v["yesterday"]["root"])
        self.assertEqual(v["access"]["home"], "open")

    def test_missing_and_locked(self):
        shutil.rmtree(self.fx.snaps)
        os.chmod(self.fx.hsnaps, 0)
        v = self.fx.run("list")
        self.assertEqual(v["access"]["root"], "missing")
        self.assertEqual(v["access"]["home"], "locked")

    def test_200_points_kinds_and_yesterday(self):
        t0 = self.fx.now - timedelta(hours=199)
        for i in range(1, 201):
            when = t0 + timedelta(hours=i - 1)
            self.fx.point("root", i, when)
        self.fx.point("root", 201, self.fx.now - timedelta(minutes=30), typ="pre", desc="pacman -Syu", cleanup="number")
        self.fx.point("root", 202, self.fx.now - timedelta(minutes=29), typ="post", desc="linux mesa", cleanup="number", pre=201)
        self.fx.point("root", 203, self.fx.now - timedelta(minutes=10), desc="Manual restore point", cleanup="")
        self.fx.point("root", 204, self.fx.now - timedelta(minutes=31), desc="pre nyxus-autoupdate (3 pkgs)", cleanup="number")
        self.fx.point("home", 5, self.fx.now - timedelta(days=1, hours=2))
        v = self.fx.run("list")
        self.assertEqual(v["counts"]["root"], 203)                      # the pre of the pair is folded in
        self.assertEqual(v["counts"]["home"], 1)
        kinds = {p["num"]: p["kind"] for p in v["points"] if p["config"] == "root"}
        self.assertEqual(kinds[202], "update")
        self.assertEqual(kinds[203], "manual")
        self.assertEqual(kinds[204], "before-update")
        self.assertIn("daily", set(kinds.values()))
        self.assertIn("hourly", set(kinds.values()))
        self.assertTrue(v["yesterday"]["root"]["yesterday"])
        y = datetime.fromtimestamp(v["yesterday"]["root"]["ts"]).astimezone()
        self.assertEqual(y.date(), (self.fx.now - timedelta(days=1)).date())
        self.assertEqual(y.hour, 23)
        self.assertEqual(v["yesterday"]["home"]["num"], 5)
        self.assertEqual(v["latest"], 204)
        self.assertEqual(v["homeRel"], "alex")


class BrowseTests(Base):
    def setUp(self):
        super().setUp()
        self.when = self.fx.now - timedelta(days=1)
        s = self.fx.point("home", 7, self.when, files={
            "alex/Documents/report.odt": "old report", "alex/Documents/notes.txt": "same",
            "alex/Documents/gone.txt": "deleted since", "alex/Pictures/a.png": "png"})
        os.symlink("/etc", s / "alex" / "etc-link")
        (self.fx.home / "Documents").mkdir()
        (self.fx.home / "Documents" / "report.odt").write_text("NEW report text")
        n = self.fx.home / "Documents" / "notes.txt"
        n.write_text("same")
        st = os.stat(s / "alex/Documents/notes.txt")
        os.utime(n, (st.st_atime, st.st_mtime))
        self.snap = s

    def test_ls_states(self):
        v = self.fx.run("ls", "home", "7", "alex/Documents")
        self.assertTrue(v["ok"], v)
        st = {e["name"]: e["now"] for e in v["entries"]}
        self.assertEqual(st, {"gone.txt": "gone", "notes.txt": "same", "report.odt": "changed"})
        self.assertTrue(v["inOwnHome"])

    def test_ls_refuses_escapes(self):
        for rel in ("alex/../..", "../x", "/etc", "alex/etc-link"):
            v = self.fx.run("ls", "home", "7", rel)
            self.assertFalse(v["ok"], rel)
        v = self.fx.run("ls", "home", "7", "alex")
        link = [e for e in v["entries"] if e["name"] == "etc-link"][0]
        self.assertEqual(link["kind"], "link")

    def test_ls_bad_numbers(self):
        for num in ("0", "x", "-1", "99"):
            self.assertFalse(self.fx.run("ls", "home", num, "")["ok"], num)
        self.assertFalse(self.fx.run("ls", "boot", "7", "")["ok"])

    def test_info_size(self):
        v = self.fx.run("info", "home", "7", "alex/Documents")
        self.assertTrue(v["ok"], v)
        self.assertEqual(v["files"], 3)
        self.assertEqual(v["size"], len("old report") + len("same") + len("deleted since"))
        self.assertTrue(v["inPlace"])


class RestoreTests(BrowseTests):
    def test_keep_both(self):
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "keep-both")
        self.assertTrue(v["ok"], v)
        self.assertRegex(v["name"], r"^report \(restored .+\)\.odt$")
        self.assertEqual((self.fx.home / "Documents" / "report.odt").read_text(), "NEW report text")
        self.assertEqual(Path(v["dest"]).read_text(), "old report")
        self.assertEqual(list(self.fx.home.glob("Documents/.*part")), [])

    def test_replace_and_undo(self):
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "replace")
        self.assertTrue(v["ok"], v)
        cur = self.fx.home / "Documents" / "report.odt"
        self.assertEqual(cur.read_text(), "old report")
        self.assertEqual(Path(v["replaced"]).read_text(), "NEW report text")   # kept, not deleted
        r = self.fx.run("restores")
        self.assertEqual(r["restores"][0]["id"], v["id"])
        self.assertTrue(r["restores"][0]["canUndo"])
        u = self.fx.run("restore-undo", v["id"])
        self.assertTrue(u["ok"], u)
        self.assertEqual(cur.read_text(), "NEW report text")
        undone = list((self.fx.state / v["id"] / "undone").iterdir())
        self.assertEqual(undone[0].read_text(), "old report")                 # the restored copy is kept too
        self.assertFalse(self.fx.run("restore-undo", v["id"])["ok"])          # twice: refused

    def test_file_that_no_longer_exists(self):
        v = self.fx.run("restore", "home", "7", "alex/Documents/gone.txt", "keep-both")
        self.assertTrue(v["ok"], v)
        self.assertEqual(v["name"], "gone.txt")                                # back in its own place
        self.assertEqual((self.fx.home / "Documents" / "gone.txt").read_text(), "deleted since")

    def test_folder_whose_parent_is_gone(self):
        v = self.fx.run("restore", "home", "7", "alex/Pictures/a.png", "replace")
        self.assertTrue(v["ok"], v)
        self.assertEqual((self.fx.home / "Pictures" / "a.png").read_text(), "png")
        self.assertEqual(v["made"], [str(self.fx.home / "Pictures")])

    def test_folder_replace(self):
        v = self.fx.run("restore", "home", "7", "alex/Documents", "replace")
        self.assertTrue(v["ok"], v)
        self.assertEqual(sorted(p.name for p in (self.fx.home / "Documents").iterdir()),
                         ["gone.txt", "notes.txt", "report.odt"])
        self.assertTrue((Path(v["replaced"]) / "report.odt").read_text() == "NEW report text")

    def test_to_folder(self):
        dest = self.fx.home / "Restored"
        dest.mkdir()
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "to-folder", str(dest))
        self.assertTrue(v["ok"], v)
        self.assertEqual((dest / "report.odt").read_text(), "old report")
        v2 = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "to-folder", str(dest))
        self.assertTrue(v2["ok"])
        self.assertNotEqual(v2["dest"], v["dest"])                            # never overwrites
        self.assertFalse(self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "to-folder",
                                     str(self.fx.hsnaps))["ok"])
        self.assertFalse(self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "to-folder",
                                     str(self.fx.root / "nope"))["ok"])

    def test_disk_full_refused_before_anything(self):
        before = (self.fx.home / "Documents" / "report.odt").read_text()
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "replace", NYXUS_FREE_BYTES="1000")
        self.assertFalse(v["ok"])
        self.assertTrue(v["diskFull"])
        self.assertIn("Not enough free space", v["error"])
        self.assertEqual((self.fx.home / "Documents" / "report.odt").read_text(), before)

    def test_outside_own_home_and_symlinked_live_parent(self):
        self.fx.point("home", 8, self.when, files={"other/secret.txt": "x"})
        v = self.fx.run("restore", "home", "8", "other/secret.txt", "replace")
        self.assertFalse(v["ok"])
        # the live Documents folder is swapped for a shortcut pointing elsewhere: refused
        shutil.move(str(self.fx.home / "Documents"), str(self.fx.root / "elsewhere"))
        os.symlink(str(self.fx.root / "elsewhere"), self.fx.home / "Documents")
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "replace")
        self.assertFalse(v["ok"])
        self.assertIn("shortcut", v["error"])
        self.assertEqual((self.fx.root / "elsewhere" / "report.odt").read_text(), "NEW report text")

    def test_system_in_place_needs_admin(self):
        self.fx.point("root", 3, self.when, files={"etc/foo.conf": "a=1"})
        v = self.fx.run("restore", "root", "3", "etc/foo.conf", "replace")
        self.assertFalse(v["ok"])
        self.assertTrue(v["needs_admin"])
        dest = self.fx.home / "Out"
        dest.mkdir()
        v = self.fx.run("restore", "root", "3", "etc/foo.conf", "to-folder", str(dest))
        self.assertTrue(v["ok"], v)
        self.assertEqual((dest / "foo.conf").read_text(), "a=1")

    def test_unreadable_item(self):
        s = self.fx.point("root", 4, self.when, files={"etc/shadow": "secret"})
        os.chmod(s / "etc" / "shadow", 0)
        dest = self.fx.home / "Out2"
        dest.mkdir()
        v = self.fx.run("restore", "root", "4", "etc/shadow", "to-folder", str(dest))
        self.assertFalse(v["ok"])
        self.assertIn("administrator", v["error"])


class MidCopyFailure(BrowseTests):
    """The disk fills up half-way: the partial copy is moved into the journal, the current item is untouched."""

    def test_enospc_mid_copy(self):
        spec = importlib.util.spec_from_file_location("snapio", IO)
        env = self.fx.env()
        old = dict(os.environ)
        os.environ.update(env)
        try:
            m = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(m)
            real = m.shutil.copy2

            def half(src, dst, **kw):
                with open(dst, "w") as f:
                    f.write("half")
                raise OSError(errno.ENOSPC, "No space left on device")
            m.shutil.copy2 = half
            import io
            buf = io.StringIO()
            so = sys.stdout
            sys.stdout = buf
            try:
                m.cmd_restore(["home", "7", "alex/Documents/report.odt", "replace"])
            finally:
                sys.stdout = so
                m.shutil.copy2 = real
            v = json.loads(buf.getvalue())
        finally:
            os.environ.clear()
            os.environ.update(old)
        self.assertFalse(v["ok"])
        self.assertTrue(v["diskFull"])
        self.assertIn("The disk is full", v["error"])
        self.assertEqual((self.fx.home / "Documents" / "report.odt").read_text(), "NEW report text")
        self.assertEqual(list((self.fx.home / "Documents").glob(".*part")), [])
        partial = list((self.fx.state / v["id"] / "partial").iterdir())
        self.assertEqual(len(partial), 1)                                      # moved aside, not deleted


class FailedRestoresHF(BrowseTests):
    """HF3/HF4: the half-made .part never stays behind silently; failed restores are listed and their half-made
    copies removed only when asked; an item that was moved aside is never touched."""

    def inproc(self, args, *, copy_fails=True, move_fails=False, unlink_fails=False):
        spec = importlib.util.spec_from_file_location("snapio", IO)
        old = dict(os.environ)
        real_copy2, real_unlink = shutil.copy2, os.unlink                      # shared modules: always put back
        os.environ.update(self.fx.env())
        try:
            m = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(m)

            def half(src, dst, **kw):
                with open(dst, "w") as f:
                    f.write("half")
                raise OSError(errno.ENOSPC, "No space left on device")

            def no_move(p, into):
                raise OSError(errno.ENOSPC, "No space left on device")

            def no_unlink(p, *a, **kw):
                raise OSError(errno.EROFS, "Read-only file system")
            if copy_fails:
                m.shutil.copy2 = half
            if move_fails:
                m._move_aside = no_move
            if unlink_fails:
                m.os.unlink = no_unlink
            import io
            buf, so = io.StringIO(), sys.stdout
            sys.stdout = buf
            try:
                m.VERBS[args[0]](list(args[1:]))
            finally:
                sys.stdout = so
            return json.loads(buf.getvalue())
        finally:
            shutil.copy2, os.unlink = real_copy2, real_unlink
            os.environ.clear()
            os.environ.update(old)

    def test_failed_restore_listed_then_cleaned_on_request(self):
        v = self.inproc(["restore", "home", "7", "alex/Documents/report.odt", "replace"])
        self.assertFalse(v["ok"])
        self.assertIn("Nothing was changed", v["error"])
        rows = self.fx.run("restores")["restores"]
        self.assertEqual(len(rows), 1)
        r = rows[0]
        self.assertEqual((r["id"], r["state"], r["canClean"], r["canUndo"], r["partial"]), (v["id"], "failed", True, False, True))
        self.assertEqual(r["partialSize"], len("half"))
        self.assertTrue((self.fx.state / v["id"] / "partial").exists())           # never removed by itself
        c = self.fx.run("restore-clean", v["id"])
        self.assertTrue(c["ok"], c)
        self.assertEqual(c["removed"], 1)
        self.assertFalse((self.fx.state / v["id"] / "partial").exists())
        self.assertTrue((self.fx.state / v["id"] / "journal.json").exists())      # the record stays
        self.assertEqual(self.fx.run("restores")["restores"], [])
        self.assertFalse(self.fx.run("restore-clean", v["id"])["ok"])             # twice: refused
        self.assertEqual((self.fx.home / "Documents" / "report.odt").read_text(), "NEW report text")

    def test_part_removed_when_it_cannot_be_kept(self):
        v = self.inproc(["restore", "home", "7", "alex/Documents/report.odt", "replace"], move_fails=True)
        self.assertFalse(v["ok"])
        self.assertIn("Nothing was changed", v["error"])
        self.assertEqual(list((self.fx.home / "Documents").glob(".*part")), [])
        j = json.loads((self.fx.state / v["id"] / "journal.json").read_text())
        self.assertIn("partialRemoved", j)
        self.assertEqual(self.fx.run("restores")["restores"], [])                 # nothing left to list

    def test_part_left_is_said_listed_and_cleanable(self):
        v = self.inproc(["restore", "home", "7", "alex/Documents/report.odt", "replace"], move_fails=True,
                        unlink_fails=True)
        self.assertFalse(v["ok"])
        self.assertNotIn("Nothing was changed", v["error"])
        left = list((self.fx.home / "Documents").glob(".*part"))
        self.assertEqual(len(left), 1)
        self.assertIn("half-made hidden copy is left at %s" % left[0], v["error"])
        r = self.fx.run("restores")["restores"][0]
        self.assertTrue(r["canClean"])
        c = self.fx.run("restore-clean", v["id"])
        self.assertTrue(c["ok"], c)
        self.assertEqual(list((self.fx.home / "Documents").glob(".*part")), [])
        self.assertEqual((self.fx.home / "Documents" / "report.odt").read_text(), "NEW report text")

    def test_clean_never_touches_a_kept_item_and_refuses_finished(self):
        rid = "20261201-100000-7"
        jd = self.fx.state / rid
        (jd / "partial").mkdir(parents=True)
        (jd / "partial" / "x").write_text("half")
        (jd / "replaced").mkdir()
        kept = jd / "replaced" / "report.odt"
        kept.write_text("the person's earlier file")
        (jd / "journal.json").write_text(json.dumps({"id": rid, "when": 1, "config": "home", "num": 7,
                                                     "rel": "alex/Documents/report.odt", "name": "report.odt",
                                                     "mode": "replace", "dest": str(self.fx.home / "Documents" / "report.odt"),
                                                     "replaced": str(kept), "state": "failed"}))
        r = self.fx.run("restores")["restores"][0]
        self.assertEqual((r["canClean"], r["kept"]), (True, str(kept)))
        c = self.fx.run("restore-clean", rid)
        self.assertEqual((c["ok"], c["kept"]), (True, str(kept)))
        self.assertEqual(kept.read_text(), "the person's earlier file")
        r = self.fx.run("restores")["restores"][0]                               # still listed: says where it is
        self.assertEqual((r["canClean"], r["kept"]), (False, str(kept)))
        v = self.fx.run("restore", "home", "7", "alex/Documents/report.odt", "replace")
        self.assertTrue(v["ok"])
        self.assertFalse(self.fx.run("restore-clean", v["id"])["ok"])
        for bad in ("../x", "x", "20261201-100000-7/..", "sys-../x"):
            self.assertFalse(self.fx.run("restore-clean", bad)["ok"], bad)

    def test_killed_mid_copy_listed_and_cleanable(self):
        # a journal left at "started" by a process that no longer exists, with its hidden .part beside the target
        rid = "20261205-210000-%d" % 4194999            # above pid_max on this machine's default: never alive
        self.assertFalse(os.path.exists("/proc/4194999"))
        docs = self.fx.home / "Documents"
        part = docs / (".report.odt.nyxus-restore-%s.part" % rid)
        part.write_text("half")
        jd = self.fx.state / rid
        jd.mkdir(parents=True)
        (jd / "journal.json").write_text(json.dumps({"id": rid, "when": 1, "config": "home", "num": 7,
                                                     "rel": "alex/Documents/report.odt", "name": "report.odt",
                                                     "mode": "replace", "dest": str(docs / "report.odt"),
                                                     "replaced": "", "state": "started"}))
        r = self.fx.run("restores")["restores"][0]
        self.assertEqual((r["id"], r["canClean"], r.get("interrupted")), (rid, True, True))
        c = self.fx.run("restore-clean", rid)
        self.assertTrue(c["ok"], c)
        self.assertFalse(part.exists())
        self.assertEqual((docs / "report.odt").read_text(), "NEW report text")
        self.assertEqual(self.fx.run("restores")["restores"], [])
        # a "started" journal whose process is still alive (this test's own pid) is neither listed nor cleaned
        rid2 = "20261205-210001-%d" % os.getpid()
        (self.fx.state / rid2).mkdir()
        (self.fx.state / rid2 / "journal.json").write_text(json.dumps({"id": rid2, "when": 1, "name": "x",
                                                                       "dest": str(docs / "x"), "state": "started"}))
        self.assertEqual(self.fx.run("restores")["restores"], [])
        self.assertFalse(self.fx.run("restore-clean", rid2)["ok"])

    def test_system_failed_recorded_listed_and_marked(self):
        rec = self.fx.run("record-system-failed", "20261205-221500-42", "root", "9", "etc/app.conf", "replace")
        self.assertTrue(rec["ok"])
        r = self.fx.run("restores")["restores"][0]
        self.assertEqual((r["id"], r["helperId"], r["canClean"], r["canUndo"]), ("sys-20261205-221500-42", "20261205-221500-42", True, False))
        self.assertTrue(self.fx.run("restore-clean", "sys-20261205-221500-42")["ok"])
        self.assertEqual(self.fx.run("restores")["restores"], [])
        self.assertFalse(self.fx.run("record-system-failed", "x", "root", "9", "etc/a", "replace")["ok"])


class CacheCheck(Base):
    def cache(self, *names, sig=True):
        for n in names:
            (self.fx.cache / n).write_text("pkg")
            if sig:
                (self.fx.cache / (n + ".sig")).write_text("sig")

    def test_ready_unsigned_missing_bad(self):
        self.cache("pango-1:1.54.0-1-x86_64.pkg.tar.zst", "oldthing-0.9-2-any.pkg.tar.zst")
        self.cache("gtk-vnc-1.3.1-3-x86_64.pkg.tar.zst", sig=False)
        v = self.fx.run("cache-check", "pango=1:1.54.0-1", "oldthing=0.9-2", "gtk-vnc=1.3.1-3", "linux=6.18.1.arch1-1",
                        "../x=1-1", "-rf=1-1")
        st = {r["name"]: r["state"] for r in v["packages"]}
        self.assertEqual(st, {"pango": "ready", "oldthing": "ready", "gtk-vnc": "no-signature", "linux": "not-cached",
                              "../x": "bad", "-rf": "bad"})
        self.assertEqual(v["ready"], 2)
        self.assertEqual(sorted(os.path.basename(f) for f in v["files"]),
                         ["oldthing-0.9-2-any.pkg.tar.zst", "pango-1:1.54.0-1-x86_64.pkg.tar.zst"])

    def test_zero_cached(self):
        v = self.fx.run("cache-check", "pango=1:1.54.0-1", "linux=6.18.1.arch1-1")
        self.assertTrue(v["ok"])
        self.assertEqual(v["ready"], 0)
        self.assertEqual(v["files"], [])

    def test_unreadable_cache(self):
        shutil.rmtree(self.fx.cache)
        v = self.fx.run("cache-check", "pango=1:1.54.0-1")
        self.assertFalse(v["ok"])
        self.assertIn("could not be read", v["error"])


class PickFolder(Base):
    def test_stand_in_picker(self):
        f = self.tmp / "pick"
        f.write_text("__CANCEL__\n")
        self.assertTrue(self.fx.run("pick-folder", NYXUS_FILES_PICK=str(f))["cancelled"])
        f.write_text(str(self.fx.home) + "\n")
        self.assertEqual(self.fx.run("pick-folder", NYXUS_FILES_PICK=str(f))["path"], str(self.fx.home))


if __name__ == "__main__":
    unittest.main(verbosity=1)
