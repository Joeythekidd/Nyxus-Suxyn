"""Updates, rollbacks and backups that outlive the Settings window, and backups that
cannot cost the person a file (audit items B1, A2-A6).

    python3 -m unittest tests.test_audit_pack_backup_jobs

Everything runs in a scratch home with scratch drives. Every tool that could reach the
machine (systemd-run, systemctl, udisksctl, findmnt, lsblk, pacman, notify-send,
nyxus-ping, pkexec, sudo) is a stub, and both D-Bus addresses point at nothing.
"""
import contextlib
import fcntl
import importlib.machinery
import importlib.util
import io
import json
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "bin" / "nyxus-backup"
QS = ROOT / "quickshell"
sys.dont_write_bytecode = True

# findmnt over a table of target|source|fstype|uuid lines; -T finds the longest parent
FINDMNT = r"""#!/bin/sh
if [ "$1" = "-rn" ]; then
    [ -n "$FAKE_NO_MOUNTS" ] && exit 1
    echo /; awk -F'|' '{ gsub(/ /, "\\x20", $1); print $1 }' "$FAKE_MOUNTS"; exit 0
fi
field=$2 how=$3 what=$4
awk -F'|' -v field="$field" -v how="$how" -v what="$what" '
    { col["TARGET"]=$1; col["SOURCE"]=$2; col["FSTYPE"]=$3; col["UUID"]=$4 }
    how == "--" && $2 == what { print col[field]; found=1; exit }
    how == "-T" && (what == $1 || index(what, $1 "/") == 1) && length($1) > best { best=length($1); out=col[field]; found=1 }
    END { if (how == "-T") { if (!found) out = (field == "FSTYPE") ? "ext4" : ""; print out } exit !(found || how == "-T") }
' "$FAKE_MOUNTS"
"""
UDISKS = r"""#!/bin/sh
echo "udisksctl $*" >> "$FAKE_LOG"
dev=$3
[ -f "$dev.mount" ] || { echo "no such device" >&2; exit 1; }
cat "$dev.mount" >> "$FAKE_MOUNTS"
"""
LOGGED = '#!/bin/sh\necho "{0} $*" >> "$FAKE_LOG"\nexit {1}\n'
SSH = '#!/bin/sh\nwhile [ "$1" = "-o" ]; do shift 2; done\nshift\nexec sh -c "$*"\n'


def script(path: Path, text: str) -> None:
    path.write_text(text)
    path.chmod(0o755)


def tree(root) -> dict:
    """{relative path: (kind, content, mode)} for everything below root."""
    out = {}
    for dp, dns, fns in os.walk(root):
        for n in dns + fns:
            p = Path(dp) / n
            st = p.lstat()
            what = os.readlink(p) if p.is_symlink() else p.read_bytes() if p.is_file() else ""
            out[str(p.relative_to(root))] = (stat.S_IFMT(st.st_mode), what, stat.S_IMODE(st.st_mode))
    return out


def put(path: Path, text: str, age_days: float = 0) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    if age_days:
        at = time.time() - age_days * 86400
        os.utime(path, (at, at))
    return path


class Box(unittest.TestCase):
    """A scratch person: home, drives, stubbed system."""

    def setUp(self):
        self._old = dict(os.environ)
        self.tmp = Path(tempfile.mkdtemp(prefix="nyxus-t0091-"))
        self.home, self.bin, self.dev = self.tmp / "home", self.tmp / "bin", self.tmp / "dev"
        for d in (self.home, self.bin, self.dev / "by-label", self.dev / "by-uuid", self.tmp / "mnt"):
            d.mkdir(parents=True)
        self.log, self.mounts = self.tmp / "calls.log", self.tmp / "mounts"
        self.log.touch()
        self.mounts.touch()
        script(self.bin / "findmnt", FINDMNT)
        script(self.bin / "udisksctl", UDISKS)
        script(self.bin / "ssh", SSH)
        script(self.bin / "lsblk", '#!/bin/sh\ncat "$FAKE_LSBLK"\n')
        script(self.bin / "pacman", '#!/bin/sh\necho "pacman $*" >> "$FAKE_LOG"\ncat "$FAKE_PKGS"\n')
        for name, rc in (("notify-send", 0), ("nyxus-ping", 0), ("systemctl", 1), ("systemd-run", 1),
                         ("pkexec", 97), ("sudo", 97), ("qs", 1)):
            script(self.bin / name, LOGGED.format(name, rc))
        (self.tmp / "pkgs").write_text("base\nvim\n")
        self.lsblk = {"blockdevices": []}
        self.env = {
            "HOME": str(self.home), "USER": "tester", "LANG": "C.UTF-8", "TZ": "America/New_York",
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "XDG_CONFIG_HOME": str(self.home / ".config"), "XDG_STATE_HOME": str(self.home / ".local/state"),
            "XDG_CACHE_HOME": str(self.home / ".cache"), "XDG_RUNTIME_DIR": str(self.tmp / "run"),
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
            "FAKE_LOG": str(self.log), "FAKE_MOUNTS": str(self.mounts), "FAKE_LSBLK": str(self.tmp / "lsblk"),
            "FAKE_PKGS": str(self.tmp / "pkgs"), "PYTHONDONTWRITEBYTECODE": "1"}
        os.environ.clear()
        os.environ.update(self.env)
        time.tzset()
        self.save_lsblk()
        ldr = importlib.machinery.SourceFileLoader("nyxus_backup_t0091", str(TOOL))
        self.m = importlib.util.module_from_spec(importlib.util.spec_from_loader("nyxus_backup_t0091", ldr))
        ldr.exec_module(self.m)
        self.m.DEV_DISK = self.dev
        # versions are named by the second: the clock moves on after each run instead of waiting
        self.ahead = 0
        box = self

        class Clock(datetime):
            @classmethod
            def now(cls, tz=None):
                return datetime.now(tz) + timedelta(seconds=box.ahead)
        self.m.datetime = Clock
        self.me = self.m.host_user()

    def tearDown(self):
        tripped = [ln for ln in self.log.read_text().splitlines() if ln.startswith(("pkexec", "sudo"))]
        os.environ.clear()
        os.environ.update(self._old)
        time.tzset()
        for dp, dns, _fns in os.walk(self.tmp):
            for d in dns:           # before it is looked into: a test may have locked it
                if not os.path.islink(os.path.join(dp, d)):
                    os.chmod(os.path.join(dp, d), 0o700)
        shutil.rmtree(self.tmp)
        self.assertEqual(tripped, [], "nothing here may ask for root")

    # ── drives ──
    def save_lsblk(self):
        (self.tmp / "lsblk").write_text(json.dumps(self.lsblk))

    def plug(self, label, uuid, fstype="vfat", node="sdb1", mounted=True) -> Path:
        """A drive with this label and UUID; returns where it is (or would be) mounted."""
        dev = self.tmp / node
        dev.touch()
        mp = self.tmp / "mnt" / f"{label} {node}"
        mp.mkdir(exist_ok=True)
        udev = "".join(c if re.match(r"[\w#+\-.:=@]", c) else "".join(f"\\x{b:02x}" for b in c.encode()) for c in label)
        for kind, name in (("by-label", udev), ("by-uuid", uuid)):
            link = self.dev / kind / name
            link.unlink(missing_ok=True)
            link.symlink_to(dev)
        row = f"{mp}|{dev}|{fstype}|{uuid}\n"
        Path(f"{dev}.mount").write_text(row)
        if mounted:
            with self.mounts.open("a") as fh:
                fh.write(row)
        self.lsblk["blockdevices"].append({"name": node, "label": label, "uuid": uuid})
        self.save_lsblk()
        return mp

    def unplug(self, node="sdb1"):
        dev = str(self.tmp / node)
        for kind in ("by-label", "by-uuid"):
            for link in (self.dev / kind).iterdir():
                if os.readlink(link) == dev:
                    link.unlink()
        self.mounts.write_text("".join(ln + "\n" for ln in self.mounts.read_text().splitlines()
                                       if ln.split("|")[1] != dev))
        self.lsblk["blockdevices"] = [d for d in self.lsblk["blockdevices"] if d["name"] != node]
        self.save_lsblk()

    # ── the tool ──
    def cli(self, *argv, rc=0) -> dict:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            got = self.m.main([*argv, "--json"])
        self.assertEqual(got, rc, f"{argv}: {out.getvalue()}")
        return json.loads(out.getvalue())

    def calls(self, word: str) -> list:
        return [ln for ln in self.log.read_text().splitlines() if ln.startswith(word)]

    def drive(self, fstype="ext4", label="Backup Drive", uuid="aaaa-1111", node="sdb1") -> Path:
        """A plugged-in drive that is set up as target `d`."""
        mp = self.plug(label, uuid, fstype, node)
        self.cli("target", "add", "d", "--label", label)
        return mp

    def run_set(self, name="home", rc=0, *more) -> dict:
        self.ahead += 1
        return self.cli("run", "--set", name, *more, rc=rc)


class A2Restore(Box):
    def setUp(self):
        super().setUp()
        self.doc = put(self.home / "Documents/plan.txt", "old plan", age_days=3)
        put(self.home / "Documents/same.txt", "same", age_days=3)
        put(self.home / "Pictures/a b.jpg", "pic", age_days=3)
        self.mp = self.drive()
        self.v1 = self.run_set()["ran"][0]["snapshot"]

    def undo_dir(self) -> Path:
        return self.home / ".local/state/nyxus/restore-undo"

    def test_a_new_folder_by_default(self):
        self.doc.write_text("newer plan")
        before = tree(self.home / "Documents")
        r = self.cli("restore", "Documents", "--from", "d")
        self.assertTrue(r["ok"] and r["fresh"] and not r["in_place"], r)
        into = Path(r["folder"])
        self.assertEqual(into.parent, self.home)
        self.assertRegex(into.name, r"^Restored \d{4}-\d\d-\d\d \d{4}$")
        self.assertEqual((into / "Documents/plan.txt").read_text(), "old plan")
        self.assertEqual(stat.S_IMODE(into.stat().st_mode), 0o700, "private, whatever the copy's own mode")
        self.assertEqual(tree(self.home / "Documents"), before, "the live files were not touched")
        self.assertFalse(self.undo_dir().exists(), "nothing was replaced, so there is nothing to undo")

    def test_a_second_restore_gets_its_own_folder(self):
        got = {self.cli("restore", w, "--from", "d")["folder"] for w in ("Documents", "Documents", "home")}
        self.assertEqual(len(got), 3, got)
        for f in got:
            self.assertEqual((Path(f) / "Documents/plan.txt").read_text(), "old plan")

    def test_a_name_that_is_not_utf8_in_plain_text(self):
        """With an ordinary language setting Python refuses to print such a name."""
        odd = b"Documents/caf\xe9.txt"
        put(self.home / os.fsdecode(odd), "old", age_days=2)
        self.run_set()
        put(self.home / os.fsdecode(odd), "newer")
        for more, rc in ((["--in-place", "--dry-run"], 0), (["--in-place"], 1), ([], 0)):
            r = subprocess.run([sys.executable, "-B", str(TOOL), "restore", odd, "--from", str(self.mp), *more],
                               env={**self.env, "PYTHONIOENCODING": "utf-8:strict"}, capture_output=True)
            self.assertNotIn(b"Traceback", r.stderr, more)
            self.assertEqual(r.returncode, rc, (more, r.stdout, r.stderr))
            self.assertTrue(rc or odd in r.stdout, (more, r.stdout))
        self.assertEqual((self.home / os.fsdecode(odd)).read_text(), "newer")

    @unittest.skipIf(os.geteuid() == 0, "root can look into every folder")
    def test_a_folder_it_cannot_look_into(self):
        locked = self.home / "locked"
        locked.mkdir(mode=0)
        r = self.cli("restore", "home", "--from", "d", "--to", str(locked), rc=1)
        self.assertTrue(r["refused"], r)
        self.assertIn("cannot look into", r["error"])

    def test_the_whole_set_goes_to_a_new_folder_too(self):
        before = tree(self.home / "Documents")
        r = self.cli("restore", "home", "--from", "d")
        self.assertEqual((Path(r["folder"]) / "Pictures/a b.jpg").read_text(), "pic")
        self.assertEqual(stat.S_IMODE(Path(r["folder"]).stat().st_mode), 0o700)
        self.assertEqual(tree(self.home / "Documents"), before)

    def test_a_preview_makes_nothing(self):
        before = tree(self.home)
        r = self.cli("restore", "Documents", "--from", "d", "--dry-run")
        self.assertEqual(r["counts"]["created"], 2)
        self.assertFalse(Path(r["folder"]).exists())
        after = tree(self.home)
        for p in (".cache/nyxus/backup.log",):
            before.pop(p, None), after.pop(p, None)
        self.assertEqual(after, before)

    def test_in_place_stops_for_newer_files(self):
        self.doc.write_text("newer plan")
        put(self.home / "Documents/same.txt", "older here", age_days=9)
        before = tree(self.home / "Documents")
        dry = self.cli("restore", "Documents", "--from", "d", "--in-place", "--dry-run")
        self.assertEqual(dry["counts"], {"created": 0, "replaced": 2, "deleted": 0, "newer": 1})
        self.assertEqual(dry["newer_files"], ["Documents/plan.txt"])
        self.assertTrue(dry["needs_yes"])
        self.assertIn("1 of your files are newer than this backup", dry["warning"])
        self.assertEqual(dry["changes"][0], {"path": "Documents/plan.txt", "kind": "newer"}, "the ones to look at come first")
        r = self.cli("restore", "Documents", "--from", "d", "--in-place", rc=1)
        self.assertTrue(r["refused"])
        self.assertIn("Nothing was changed", r["error"])
        self.assertEqual(tree(self.home / "Documents"), before)

    def test_in_place_keeps_what_it_replaces_and_undo_puts_it_back(self):
        self.doc.write_text("newer plan")
        self.doc.chmod(0o640)
        (self.home / "Pictures/a b.jpg").unlink()
        self.home.chmod(0o711)
        before, stamp = tree(self.home / "Documents"), self.doc.stat().st_mtime_ns
        r = self.cli("restore", "home", "--from", "d", "--in-place", "--yes")
        self.assertTrue(r["ok"] and r["in_place"], r)
        self.assertEqual(self.doc.read_text(), "old plan")
        self.assertEqual((self.home / "Pictures/a b.jpg").read_text(), "pic")
        self.assertEqual((self.undo_dir() / r["undo"] / "files/Documents/plan.txt").read_text(), "newer plan")
        self.assertEqual(stat.S_IMODE(self.undo_dir().stat().st_mode), 0o700)
        j = json.loads((self.undo_dir() / r["undo"] / "journal.json").read_text())
        self.assertEqual((j["state"], j["snapshot"], j["to"]), ("done", self.v1, str(self.home)))
        self.assertEqual(self.cli("status")["undo"]["id"], r["undo"], "Settings can offer it")

        would = self.cli("undo", "--dry-run")
        self.assertEqual((would["put_back"], would["taken_out"]), (1, 1))
        self.assertEqual(self.doc.read_text(), "old plan", "a dry run changes nothing")
        u = self.cli("undo")
        self.assertEqual((u["put_back"], u["taken_out"], u["kept"]), (1, 1, []))
        self.assertEqual(tree(self.home / "Documents"), before)
        self.assertEqual(self.doc.stat().st_mtime_ns, stamp)
        self.assertEqual(stat.S_IMODE(self.home.stat().st_mode), 0o711, "the home folder's own mode is not the backup's to change")
        self.assertFalse((self.home / "Pictures/a b.jpg").exists())
        self.assertEqual((self.undo_dir() / r["undo"] / "restored/Pictures/a b.jpg").read_text(), "pic", "set aside, not deleted")
        self.assertIsNone(self.cli("status")["undo"])
        self.cli("undo", rc=1)

    def test_undo_leaves_newer_work_alone(self):
        self.doc.write_text("newer plan")
        (self.home / "Pictures/a b.jpg").unlink()
        r = self.cli("restore", "home", "--from", "d", "--in-place", "--yes")
        self.doc.write_text("edited after the restore")
        put(self.home / "Pictures/a b.jpg", "painted over")
        u = self.cli("undo", r["undo"])
        self.assertEqual(sorted(u["kept"]), ["Documents/plan.txt", "Pictures/a b.jpg"])
        self.assertEqual(self.doc.read_text(), "edited after the restore")
        self.assertEqual((self.home / "Pictures/a b.jpg").read_text(), "painted over")
        self.assertEqual((self.undo_dir() / r["undo"] / "files/Documents/plan.txt").read_text(), "newer plan", "still there to fetch by hand")

    def test_a_restore_that_was_cut_short_can_be_undone(self):
        self.doc.write_text("newer plan")
        r = self.cli("restore", "Documents", "--from", "d", "--in-place", "--yes")
        jf = self.undo_dir() / r["undo"] / "journal.json"
        j = json.loads(jf.read_text())
        j["state"] = "running"          # as a power cut leaves it
        jf.write_text(json.dumps(j))
        self.assertEqual(self.cli("undo")["put_back"], 1)
        self.assertEqual(self.doc.read_text(), "newer plan")

    def test_the_snapshot_that_was_previewed_is_the_one_restored(self):
        self.doc.write_text("second plan")
        v2 = self.run_set()["ran"][0]["snapshot"]
        self.assertNotEqual(v2, self.v1)
        for flag, want in ((["--snapshot", self.v1], (self.v1, "old plan")), ([], (v2, "second plan"))):
            dry = self.cli("restore", "Documents", "--from", "d", "--dry-run", *flag)
            r = self.cli("restore", "Documents", "--from", dry["source"], "--snapshot", dry["snapshot"])
            self.assertEqual((r["snapshot"], (Path(r["folder"]) / "Documents/plan.txt").read_text()), want)
        self.cli("restore", "Documents", "--from", "d", "--snapshot", "20200101-000000", rc=1)

    def test_a_folder_that_already_holds_files_is_protected_the_same_way(self):
        out = self.tmp / "out"
        put(out / "Documents/plan.txt", "mine, newer")
        r = self.cli("restore", "Documents", "--from", "d", "--to", str(out), rc=1)
        self.assertTrue(r["refused"])
        self.assertEqual((out / "Documents/plan.txt").read_text(), "mine, newer")
        r = self.cli("restore", "Documents", "--from", "d", "--to", str(out), "--yes")
        self.assertEqual((self.undo_dir() / r["undo"] / "files/Documents/plan.txt").read_text(), "mine, newer")
        self.cli("undo")
        self.assertEqual((out / "Documents/plan.txt").read_text(), "mine, newer")
        self.assertFalse((out / "Documents/same.txt").exists())

    def test_odd_names_and_single_files(self):
        odd = "Documents/new\nline |pipe| \\#012 ünï.txt"
        put(self.home / odd, "odd one", age_days=2)
        self.run_set()
        put(self.home / odd, "newer odd one")
        dry = self.cli("restore", odd, "--from", "d", "--in-place", "--dry-run")
        self.assertEqual(dry["newer_files"], [odd])
        self.cli("restore", odd, "--from", "d", "--in-place", "--yes")
        self.assertEqual((self.home / odd).read_text(), "odd one")
        self.assertEqual(self.doc.read_text(), "old plan")
        self.cli("undo")
        self.assertEqual((self.home / odd).read_text(), "newer odd one")

    def test_only_paths_inside_the_home_folder(self):
        for bad in ("../other", "/etc/passwd", "Documents/../../x", "."):
            self.assertIn("not a file or folder inside your home", self.cli("restore", bad, "--from", "d", rc=2)["error"])
        r = self.cli("restore", str(self.home / "Documents/plan.txt"), "--from", "d", "--dry-run")
        self.assertEqual(r["changes"], [{"path": "Documents/plan.txt", "kind": "created"}])

    def test_a_link_to_another_disk_is_said_and_comes_back(self):
        # Pictures was an ordinary folder when the backup was made; since then it moved to another disk
        big = self.tmp / "big"
        shutil.move(self.home / "Pictures", big)
        (self.home / "Pictures").symlink_to(big)
        put(big / "since.jpg", "taken since")
        before = tree(big)
        r = self.cli("restore", "home", "--from", "d", "--in-place", rc=1)
        self.assertIn("links to another place would become ordinary folders (Pictures)", r["error"])
        self.assertTrue((self.home / "Pictures").is_symlink())
        self.cli("restore", "home", "--from", "d", "--in-place", "--yes")
        self.assertFalse((self.home / "Pictures").is_symlink())
        self.assertEqual((self.home / "Pictures/a b.jpg").read_text(), "pic")
        self.assertEqual(tree(big), before, "the other disk is never written through the link")
        u = self.cli("undo")
        self.assertEqual((u["ok"], u["kept"]), (True, []), u)
        self.assertEqual(os.readlink(self.home / "Pictures"), str(big))
        self.assertEqual(tree(big), before)

    def test_undo_never_writes_through_a_link_the_restore_made(self):
        # the other way round: the backup holds a link, and here is a folder with files by now
        other = self.tmp / "other"
        put(other / "far.txt", "far")
        (self.home / "Work").symlink_to(other)
        self.run_set()
        (self.home / "Work").unlink()
        put(self.home / "Work/here.txt", "made here")
        before = tree(other)
        r = self.cli("restore", "home", "--from", "d", "--mirror", "--yes")
        self.assertTrue((self.home / "Work").is_symlink(), r)
        self.cli("undo")
        self.assertFalse((self.home / "Work").is_symlink())
        self.assertEqual((self.home / "Work/here.txt").read_text(), "made here")
        self.assertEqual(tree(other), before)

    def test_a_new_folder_needs_no_list_of_everything(self):
        self.m.SHOW = 3
        for i in range(20):
            put(self.home / f"Many/{i:02}.txt", "x")
        self.run_set()
        r = self.cli("restore", "Many", "--from", "d")
        self.assertEqual((r["counts"]["created"], len(r["changes"]) <= 3), (20, True), "counted, not kept")
        self.assertEqual(len(list((Path(r["folder"]) / "Many").iterdir())), 20)

    def test_no_room_means_nothing_happens(self):
        self.doc.write_text("newer plan")
        real = os.statvfs
        self.m.os.statvfs = lambda p: type("S", (), {"f_bavail": 0, "f_frsize": 4096})()
        try:
            r = self.cli("restore", "Documents", "--from", "d", "--in-place", "--yes", rc=1)
        finally:
            self.m.os.statvfs = real
        self.assertIn("not enough room", r["error"])
        self.assertEqual(self.doc.read_text(), "newer plan")
        self.assertFalse(self.undo_dir().exists())

    def test_one_at_a_time(self):
        lock = self.home / ".local/state/nyxus/backup.lock"
        with lock.open("a+") as fh:
            fcntl.flock(fh, fcntl.LOCK_EX)
            for argv in (["run"], ["restore", "Documents", "--from", "d"]):
                r = self.cli(*argv, rc=1)
                self.assertTrue(r["busy"], argv)
                self.assertIn("still running", r["error"])
            self.assertTrue(self.cli("run", "--if-reachable")["ok"], "the timer's hour is not a failure")
        self.assertEqual([p for p in self.home.iterdir() if p.name.startswith("Restored")], [])


class A3Mirror(Box):
    def setUp(self):
        super().setUp()
        put(self.home / ".config/nyxus/prefs.json", "{}", age_days=2)
        put(self.home / ".config/hypr/hyprland.conf", "conf", age_days=2)
        put(self.home / "Documents/a.txt", "a", age_days=2)
        self.mp = self.drive()

    def outside(self) -> dict:
        """Files that belong to no backup set, or to another one."""
        for p in ("Documents/new.txt", "Music/song.flac", ".ssh/id_test", ".config/other-app/x.conf",
                  ".cache/thing", ".local/share/Steam/game.bin", "code/node_modules/m/index.js", ".bashrc"):
            put(self.home / p, "outside")
        return {k: v for k, v in tree(self.home).items() if not k.startswith((".config/nyxus", ".config/hypr",
                                                                              ".local/state/nyxus", ".cache/nyxus"))}

    def test_settings_mirror_never_reaches_past_its_set(self):
        self.run_set("settings")
        before = self.outside()
        stray = put(self.home / ".config/hypr/stray.conf", "made after the backup")
        dry = self.cli("restore", "settings", "--from", "d", "--mirror", "--dry-run")
        self.assertEqual([c for c in dry["changes"] if c["kind"] == "deleted"],
                         [{"path": ".config/hypr/stray.conf", "kind": "deleted"}])
        self.assertTrue(stray.exists())
        r = self.cli("restore", "settings", "--from", "d", "--mirror", "--yes")
        self.assertFalse(stray.exists(), "inside the set, not in the version: that is what --mirror is for")
        after = tree(self.home)
        self.assertEqual({k: after.get(k) for k in before}, before)
        held = self.home / ".local/state/nyxus/restore-undo" / r["undo"] / "files/.config/hypr/stray.conf"
        self.assertEqual(held.read_text(), "made after the backup", "and it is held, not gone")
        self.cli("undo")
        self.assertEqual(stray.read_text(), "made after the backup")

    def test_home_mirror_leaves_what_the_backup_leaves_out(self):
        cfg = json.loads(self.m.CONFIG_FILE.read_text())
        cfg["excludes_extra"] = ["VMs/"]
        self.m.write_json(self.m.CONFIG_FILE, cfg)
        put(self.home / "VMs/disk.img", "big")
        self.run_set("home")
        cfg = json.loads(self.m.CONFIG_FILE.read_text())
        cfg["excludes_extra"] = []          # no longer left out, but THAT version never had it
        self.m.write_json(self.m.CONFIG_FILE, cfg)
        for p in (".cache/thing", ".local/share/Steam/game.bin", "code/node_modules/m/index.js", "x.lock"):
            put(self.home / p, "never backed up")
        usb = self.home / "usb"
        put(usb / "on-another-disk.txt", "x")
        with self.mounts.open("a") as fh:
            fh.write(f"{usb}|/dev/other|ext4|zzzz\n")
        extra = put(self.home / "Documents/new.txt", "made after the backup")
        r = self.cli("restore", "home", "--from", "d", "--mirror", "--yes")
        self.assertEqual(r["counts"]["deleted"], 1, r["changes"])
        self.assertFalse(extra.exists())
        for p in ("VMs/disk.img", ".cache/thing", ".local/share/Steam/game.bin", "code/node_modules/m/index.js",
                  "x.lock", "usb/on-another-disk.txt", "Documents/a.txt"):
            self.assertTrue((self.home / p).exists(), p)

    def test_a_folder_mirror_stays_in_that_folder(self):
        self.run_set("home")
        put(self.home / "Documents/new.txt", "new")
        put(self.home / "Music/new.flac", "new")
        r = self.cli("restore", "Documents", "--from", "d", "--mirror", "--yes")
        self.assertEqual(r["counts"]["deleted"], 1)
        self.assertFalse((self.home / "Documents/new.txt").exists())
        self.assertTrue((self.home / "Music/new.flac").exists())

    def test_it_has_to_be_asked_for_twice(self):
        self.run_set("home")
        put(self.home / "Documents/new.txt", "new")
        r = self.cli("restore", "home", "--from", "d", "--mirror", rc=1)
        self.assertIn("--dry-run", r["error"])
        self.assertIn("--yes", r["error"])
        self.assertTrue((self.home / "Documents/new.txt").exists())

    def test_refused_where_the_copy_is_not_a_whole_one(self):
        self.run_set("packages")
        snap = self.run_set("home")["ran"][0]["snapshot"]
        (self.mp / "NyxusBackup" / self.me / "home" / (snap + ".complete")).unlink()
        (self.mp / "NyxusBackup" / self.me / "home/latest.txt").unlink()
        put(self.home / "Documents/new.txt", "new")
        r = self.cli("restore", "home", "--from", "d", "--snapshot", snap, "--mirror", "--yes", rc=1)
        self.assertIn("not marked finished", r["error"])
        self.assertTrue(self.cli("restore", "packages", "--from", "d", "--mirror", "--yes", rc=1)["refused"])
        self.assertTrue((self.home / "Documents/new.txt").exists())

    def test_refused_when_the_version_may_lack_a_file_that_was_there(self):
        """A file rsync could not read is not in the version, and neither is one an older
        release left out without saying so. --mirror cannot tell either from a new file."""
        locked = put(self.home / "Documents/locked.txt", "nobody could read this")
        locked.chmod(0)
        if os.access(locked, os.R_OK):
            self.skipTest("runs as root")
        r = self.run_set("home")["ran"][0]
        self.assertTrue(r["ok"] and "skipped" in r["warning"], r)
        got = self.cli("restore", "home", "--from", "d", "--mirror", "--yes", rc=1)
        self.assertIn("could not be read when", got["error"])
        locked.chmod(0o600)
        snap = self.run_set("home")["ran"][0]["snapshot"]
        mark = self.mp / "NyxusBackup" / self.me / "home" / (snap + ".complete")
        body = json.loads(mark.read_text())
        self.assertIs(body["partial"], False)
        del body["rules"]
        mark.write_text(json.dumps(body))
        got = self.cli("restore", "home", "--from", "d", "--mirror", "--yes", rc=1)
        self.assertIn("from before this tool wrote down", got["error"])
        self.assertEqual(locked.read_text(), "nobody could read this")
        self.assertTrue(self.cli("restore", "home", "--from", "d")["ok"], "an ordinary restore is fine")

    def test_refused_when_the_mounts_cannot_be_read(self):
        self.run_set("home")
        put(self.home / "Documents/new.txt", "new")
        os.environ["FAKE_NO_MOUNTS"] = "1"
        r = self.cli("restore", "home", "--from", "d", "--mirror", "--yes", rc=1)
        self.assertIn("mount table", r["error"])
        self.assertTrue((self.home / "Documents/new.txt").exists())

    def test_folders_from_outside_home_never_go_in_place(self):
        src = put(self.tmp / "srv/app/data.txt", "d").parent
        cfg = json.loads(self.m.CONFIG_FILE.read_text())
        cfg["extra_sources"] = [str(src)]
        self.m.write_json(self.m.CONFIG_FILE, cfg)
        self.run_set("extra")
        for flags in (["--mirror", "--yes"], ["--in-place"]):
            self.assertTrue(self.cli("restore", "extra", "--from", "d", *flags, rc=1)["refused"])
        r = self.cli("restore", "extra", "--from", "d")
        self.assertEqual((Path(r["folder"]) / "app/data.txt").read_text(), "d")


class A4WhichDrive(Box):
    WRONG = "This is not the drive you set up"

    def setUp(self):
        super().setUp()
        put(self.home / "Documents/a.txt", "private")

    def config(self) -> dict:
        return json.loads(self.m.CONFIG_FILE.read_text())["targets"]["d"]

    def test_a_label_with_spaces(self):
        mp = self.plug("My Köy Drive", "AB12-CD34", mounted=False)
        self.assertIn("\\x20", " ".join(os.listdir(self.dev / "by-label")), "as udev writes it")
        r = self.cli("target", "add", "d", "--label", "My Köy Drive")
        self.assertTrue(r["target"]["reachable"], r)
        self.assertTrue(self.calls("udisksctl mount -b"), "mounted by the person's own session")
        self.assertEqual(self.config()["uuid"], "AB12-CD34")
        marker = json.loads((mp / "NyxusBackup/.nyxus-backup-target").read_text())
        self.assertRegex(marker["id"], r"^[0-9a-f]{32}$")
        self.assertEqual(self.config()["marker_id"], marker["id"])
        self.assertTrue(self.run_set()["ok"])
        self.assertEqual((mp / "NyxusBackup" / self.me / "home/mirror/Documents/a.txt").read_text(), "private")

    def test_another_stick_with_the_same_label_gets_nothing(self):
        self.drive("vfat", "STICK", "AAAA-0001")
        self.run_set()
        self.unplug()
        wrong = self.plug("STICK", "BBBB-0002", node="sdc1")
        for argv in (["run"], ["run", "--if-reachable"], ["run", "--target", "d"]):
            r = self.cli(*argv, rc=1)
            self.assertIn(self.WRONG, r["error"])
            self.assertTrue(r["skipped"][0]["refused"])
        self.assertEqual(tree(wrong), {}, "not one byte")
        self.assertIn(self.WRONG, self.cli("list", "--from", "d", rc=1)["error"])
        self.assertIn(self.WRONG, self.cli("restore", "home", "--from", "d", rc=1)["error"])
        t = self.cli("status")["targets"][0]
        self.assertTrue(t["mismatch"] and not t["reachable"])
        self.assertFalse(self.cli("offer", "--label", "STICK", "--no-toast")["offered"])

    def test_the_right_drive_is_found_beside_a_twin(self):
        mp = self.drive("vfat", "STICK", "AAAA-0001")
        twin = self.plug("STICK", "BBBB-0002", node="sdc1")      # by-label now points at the twin
        self.assertTrue(self.run_set()["ok"])
        self.assertEqual(tree(twin), {})
        self.assertTrue((mp / "NyxusBackup" / self.me / "home/mirror/Documents/a.txt").exists())
        self.assertTrue(self.cli("offer", "--label", "STICK", "--no-toast")["offered"])

    def test_away_is_not_the_wrong_drive(self):
        self.drive("vfat", "STICK", "AAAA-0001")
        self.unplug()
        r = self.cli("run", "--if-reachable")
        self.assertTrue(r["ok"] and r["nothing_reachable"])
        self.assertNotIn(self.WRONG, json.dumps(r))

    def test_the_marker_has_to_match_as_well(self):
        mp = self.drive("vfat", "STICK", "AAAA-0001")
        mk = mp / "NyxusBackup/.nyxus-backup-target"
        body = json.loads(mk.read_text())
        mk.write_text(json.dumps({**body, "id": "0" * 32}))          # a cloned stick, or somebody else's
        self.assertIn(self.WRONG, self.cli("run", rc=1)["error"])
        self.assertFalse((mp / "NyxusBackup" / self.me).exists())

    def test_a_folder_whose_drive_is_not_mounted(self):
        nas = self.tmp / "mnt/nas"
        nas.mkdir()
        self.mounts.write_text(f"{nas}|server:/vol|nfs4|\n")
        self.cli("target", "add", "d", "--path", str(nas), "--on-disk")
        self.assertTrue(self.run_set()["ok"])
        self.assertNotIn("uuid", self.config(), "a share has none: the marker is what tells")
        shutil.move(nas, self.tmp / "gone")                            # the share went away
        nas.mkdir()                                                    # its empty mount point did not
        r = self.cli("run", "--if-reachable")
        self.assertIn("nothing is connected", r["skipped"][0]["why"])
        self.assertTrue(r["ok"], "away is an ordinary day for the timer")
        self.m.same_device = lambda a, b: False                        # another share in its place
        self.assertIn(self.WRONG, self.cli("run", "--if-reachable", rc=1)["error"])
        self.assertEqual(tree(nas), {}, "a backup must not quietly land on this disk")

    def test_a_folder_on_another_drive(self):
        mp = self.plug("BIG", "AAAA-0001", "ext4")
        self.m.same_device = lambda a, b: False
        self.cli("target", "add", "d", "--path", str(mp))
        self.assertEqual(self.config()["uuid"], "AAAA-0001")
        self.assertTrue(self.run_set()["ok"])
        before = tree(mp)
        self.mounts.write_text(self.mounts.read_text().replace("AAAA-0001", "BBBB-0002"))
        self.assertIn(self.WRONG, self.cli("run", rc=1)["error"])
        self.assertEqual(tree(mp), before)

    def test_over_ssh(self):
        far = self.tmp / "far"
        far.mkdir()
        self.mounts.write_text(f"{far}|/dev/far|ext4|FFFF-0001\n")
        self.cli("target", "add", "d", "--ssh", f"h:{far}")
        self.assertEqual((self.config()["uuid"], len(self.config()["marker_id"])), ("FFFF-0001", 32))
        self.assertTrue(self.run_set()["ok"])
        self.mounts.write_text(f"{far}|/dev/far|ext4|EEEE-0002\n")
        self.assertIn(self.WRONG, self.cli("run", rc=1)["error"])

    def test_adding_needs_the_drive_and_only_one_of_it(self):
        r = self.cli("target", "add", "d", "--label", "NOPE", rc=1)
        self.assertIn("Plug it in first", r["error"])
        self.plug("STICK", "AAAA-0001")
        self.plug("STICK", "BBBB-0002", node="sdc1")
        self.assertIn("more than one drive", self.cli("target", "add", "d", "--label", "STICK", rc=1)["error"])
        self.assertFalse(self.m.CONFIG_FILE.exists())

    def test_a_target_from_before_is_taken_on_only_when_it_is_ours(self):
        self.m.write_json(self.m.CONFIG_FILE, {"targets": {"d": {"kind": "label", "label": "OLD"}}})
        mp = self.plug("OLD", "AAAA-0001")
        r = self.cli("run", rc=1)
        self.assertIn("cannot tell whether this is the drive", r["error"])
        self.assertEqual(tree(mp), {})
        put(mp / "NyxusBackup/.nyxus-backup-target", json.dumps({"host": self.m.socket.gethostname(), "tool": "nyxus-backup"}))
        self.assertTrue(self.run_set()["ok"])
        self.assertEqual(self.config()["uuid"], "AAAA-0001")
        self.assertEqual(self.config()["marker_id"], json.loads((mp / "NyxusBackup/.nyxus-backup-target").read_text())["id"])

    def test_adding_it_again_is_how_a_new_drive_is_accepted(self):
        self.drive("vfat", "STICK", "AAAA-0001")
        self.unplug()
        self.plug("STICK", "BBBB-0002", node="sdc1")
        self.cli("run", rc=1)
        self.cli("target", "add", "d", "--label", "STICK")
        self.assertTrue(self.run_set()["ok"])
        self.assertEqual(self.config()["uuid"], "BBBB-0002")

    def test_the_usb_watcher_hears_an_underscore_for_a_space(self):
        self.drive("vfat", "My Drive", "AAAA-0001")
        self.assertTrue(self.cli("offer", "--label", "My_Drive", "--no-toast")["offered"])
        self.assertFalse(self.cli("offer", "--label", "Other", "--no-toast")["offered"])


class A5OtherComputers(Box):
    def setUp(self):
        super().setUp()
        put(self.home / "Documents/a.txt", "from the old laptop", age_days=2)
        self.mp = self.drive()
        self.run_set("home")
        self.run_set("packages")
        self.store = self.mp / "NyxusBackup"
        (self.store / self.me).rename(self.store / "oldlaptop-ana")    # this computer is new to the drive

    def test_they_are_listed_when_this_one_has_none(self):
        r = self.cli("list", "--from", "d")
        self.assertTrue(r["own_missing"] and r["own"])
        self.assertEqual(r["sets"]["home"]["snapshots"], [])
        o = r["others"][0]
        self.assertEqual((o["name"], o["sets"]), ("oldlaptop-ana", ["home", "packages"]))
        self.assertEqual((o["host"], o["user"]), (self.m.socket.gethostname(), "tester"), "from its own host.json")
        self.assertRegex(o["when"], r"^\d{4}-\d\d-\d\dT")

    def test_and_beside_this_ones_own(self):
        self.run_set("home")
        r = self.cli("list", "--from", "d")
        self.assertFalse(r["own_missing"])
        self.assertEqual([m["name"] for m in r["others"]], ["oldlaptop-ana"])
        self.assertEqual(r["machine"], self.me)

    def test_restore_takes_the_one_that_was_chosen(self):
        r = self.cli("restore", "Documents", "--from", "d", rc=1)
        self.assertIn("oldlaptop-ana", r["error"], "says what is there")
        self.assertIn("--machine", r["error"])
        ls = self.cli("list", "--from", "d", "--machine", "oldlaptop-ana")
        self.assertEqual((ls["machine"], ls["own"], len(ls["sets"]["home"]["snapshots"])), ("oldlaptop-ana", False, 1))
        r = self.cli("restore", "Documents", "--from", "d", "--machine", "oldlaptop-ana")
        self.assertEqual(r["machine"], "oldlaptop-ana")
        self.assertEqual((Path(r["folder"]) / "Documents/a.txt").read_text(), "from the old laptop")

    def test_a_name_never_leads_off_the_drive(self):
        put(self.mp / "elsewhere/home/latest.txt", "20260101-000000")
        for bad in ("../elsewhere", "/etc", "..", ".", ".hidden", "nobody"):
            self.assertIn("there is no backup called", self.cli("list", "--from", "d", "--machine", bad, rc=1)["error"])

    def test_a_fresh_machine_with_only_the_drive(self):
        self.m.CONFIG_FILE.unlink()
        r = self.cli("restore", "Documents", "--from", str(self.mp))
        self.assertEqual(r["machine"], "oldlaptop-ana", "the only one there needs no asking")
        r = self.cli("restore", "Documents", "--from", str(self.mp), "--in-place", rc=1)
        self.assertIn("another computer", r["error"], "but not over this person's files")
        shutil.copytree(self.store / "oldlaptop-ana", self.store / "desktop-ben")
        self.assertIn("desktop-ben", self.cli("restore", "Documents", "--from", str(self.mp), rc=1)["error"])

    def test_over_ssh(self):
        cfg = json.loads(self.m.CONFIG_FILE.read_text())
        cfg["targets"] = {"r": {"kind": "ssh", "host": "h", "path": str(self.mp)}}
        self.m.write_json(self.m.CONFIG_FILE, cfg)
        r = self.cli("list", "--from", "r")
        self.assertEqual([(m["name"], m["sets"]) for m in r["others"]], [("oldlaptop-ana", ["home", "packages"])])
        self.assertTrue(r["others"][0]["when"])
        r = self.cli("restore", "Documents", "--from", "r", "--machine", "oldlaptop-ana")
        self.assertEqual((Path(r["folder"]) / "Documents/a.txt").read_text(), "from the old laptop")


class A6OneCopy(Box):
    def setUp(self):
        super().setUp()
        for i in range(30):
            put(self.home / f"Documents/f{i:02}.txt", f"v1 {i}", age_days=2)
        self.mp = self.drive("vfat", "STICK", "AAAA-0001")
        self.assertEqual(self.run_set()["ran"][0]["snapshot"], "mirror")
        self.set_dir = self.mp / "NyxusBackup" / self.me / "home"
        self.copy = self.set_dir / "mirror/Documents"

    def held(self) -> list:
        d = self.set_dir / ".deleted"
        return sorted(p.name for p in d.iterdir()) if d.is_dir() else []

    def test_what_a_run_takes_off_the_copy_is_held(self):
        self.assertEqual(self.held(), [])
        (self.home / "Documents/f00.txt").unlink()
        put(self.home / "Documents/f01.txt", "v2, overwritten by mistake")
        r = self.run_set()["ran"][0]
        self.assertEqual(r["deletes"], 1)
        self.assertFalse((self.copy / "f00.txt").exists())
        [stamp] = self.held()
        kept = self.set_dir / ".deleted" / stamp / "Documents"
        self.assertEqual({p.name: p.read_text() for p in kept.iterdir()}, {"f00.txt": "v1 0", "f01.txt": "v1 1"})
        # and it can be listed and brought back
        self.assertEqual(self.cli("list", "--from", "d")["sets"]["home"]["held"], [stamp])
        back = self.cli("restore", "Documents/f00.txt", "--from", "d", "--snapshot", stamp)
        self.assertTrue(back["held"])
        self.assertEqual((Path(back["folder"]) / "Documents/f00.txt").read_text(), "v1 0")

    def test_too_many_deletions_stop_before_the_first(self):
        shutil.rmtree(self.home / "Documents")
        before = tree(self.set_dir)
        dry = self.cli("run", "--set", "home", "--dry-run", "--max-delete", "10")["ran"][0]
        self.assertEqual(dry["gate"]["kind"], "max-delete")
        r = self.run_set("home", 1, "--max-delete", "10")["ran"][0]
        self.assertEqual((r["gate"]["limit"], r["gate"]["deletes"]), (10, 31), "30 files and their folder")
        self.assertIn("Nothing was changed", r["error"])
        self.assertIn("--max-delete 31", r["error"], "how to go ahead")
        self.assertEqual(tree(self.set_dir), before)
        self.assertTrue(self.run_set("home", 0, "--max-delete", "31")["ok"])
        self.assertFalse(self.copy.exists())
        self.assertEqual(len(list((self.set_dir / ".deleted" / self.held()[0] / "Documents").iterdir())), 30)

    def test_the_limit(self):
        gate = lambda total, gone, n=None: self.m.delete_gate({"target": "d"}, {"files_total": total - gone, "files_deleted": gone}, n)
        self.assertEqual(gate(500, 100), "", "a hundred is always fine")
        self.assertIn("the limit is 100", gate(500, 101))
        self.assertEqual(gate(50000, 5000), "", "or a tenth of the copy")
        self.assertIn("the limit is 5000", gate(50000, 5001))
        self.assertIn("the limit is 0", gate(500, 1, 0))
        # an emptied home folder: nothing left to compare with but what is on the drive
        self.assertIn("of 300 files", gate(300, 300))

    def test_the_limit_can_be_set_for_good(self):
        cfg = json.loads(self.m.CONFIG_FILE.read_text())
        self.m.write_json(self.m.CONFIG_FILE, {**cfg, "max_delete": 0})
        (self.home / "Documents/f00.txt").unlink()
        self.assertEqual(self.run_set("home", 1)["ran"][0]["gate"]["limit"], 0)

    def test_rsync_is_given_the_limit_too(self):
        seen = []
        real = self.m.rsync_live
        self.m.rsync_live = lambda cmd, need, **i: (seen.append(cmd), real(cmd, need, **i))[1]
        self.run_set("home", 0, "--max-delete", "7")
        self.assertIn("--max-delete=7", seen[0], "for a file that goes between the count and the copy")
        self.assertTrue([x for x in seen[0] if x.startswith("--backup-dir=") and "/.deleted/" in x])

    def test_thirty_days(self):
        old = [(datetime.now() - timedelta(days=d)).strftime("%Y%m%d-%H%M%S") for d in (45, 31, 29)]
        for n in old + ["holiday photos"]:
            put(self.set_dir / ".deleted" / n / "x.txt", "x")
        self.run_set()
        self.assertEqual(self.held(), sorted([old[2], "holiday photos"]), "never a name this tool did not make")

    def test_a_failed_run_lets_nothing_go(self):
        old = (datetime.now() - timedelta(days=45)).strftime("%Y%m%d-%H%M%S")
        put(self.set_dir / ".deleted" / old / "x.txt", "x")
        shutil.rmtree(self.home / "Documents")
        self.run_set("home", 1, "--max-delete", "3")
        self.assertEqual(self.held(), [old])

    def test_the_package_list_is_held_as_well(self):
        self.run_set("packages")
        (self.tmp / "pkgs").write_text("base\n")            # after a reinstall
        self.run_set("packages")
        d = self.mp / "NyxusBackup" / self.me / "packages"
        self.assertEqual((d / "mirror/packages.txt").read_text(), "base\n")
        [stamp] = os.listdir(d / ".deleted")
        self.assertEqual((d / ".deleted" / stamp / "packages.txt").read_text(), "base\nvim\n")

    def test_a_drive_with_history_needs_none_of_this(self):
        self.unplug()
        mp = self.plug("BIG", "cccc-3333", "ext4", "sdd1")
        self.cli("target", "add", "big", "--label", "BIG")
        self.cli("target", "remove", "d")
        first = self.run_set()["ran"][0]["snapshot"]
        shutil.rmtree(self.home / "Documents")
        r = self.run_set()["ran"][0]
        self.assertNotIn("gate", r)
        self.assertEqual(len(list((mp / "NyxusBackup" / self.me / "home" / first / "Documents").iterdir())), 30)


def job_scripts() -> dict:
    """The shell scripts in UpdateWatch.qml, exactly as Quickshell runs them: they hold no
    backslash and no ${, so the text in the file is the text that is evaluated."""
    text = (QS / "UpdateWatch.qml").read_text()
    out = dict(re.findall(r"readonly property string (job(?:Run|Start|Follow|Look)): `(.*?)`", text, re.S))
    assert len(out) == 4, out.keys()
    for name, body in out.items():
        assert "\\" not in body and "${" not in body, name
    return out


# systemd-run as the manager behaves: --unit is one at a time, only the named variables reach the
# unit, and $$ and ${X} in the arguments are rewritten unless --expand-environment=no is given
SYSTEMD_RUN = r"""#!/usr/bin/python3 -I
import os, subprocess, sys
args, cut = sys.argv[1:], sys.argv.index("--") - 1
opts, cmd = args[:cut], args[cut + 1:]
with open(os.environ["FAKE_LOG"], "a") as fh:
    fh.write("systemd-run " + " ".join(opts) + "\n")
if os.environ.get("NO_USER_BUS"):
    sys.exit("Failed to connect to user scope bus via local transport: No such file or directory")
if "--expand-environment=no" not in opts:
    cmd = [c.replace("$$", "$") for c in cmd]
env = {"PATH": "/usr/bin:/bin", "FAKE_LOG": os.environ["FAKE_LOG"], "IN_UNIT": "1"}
for o in opts:
    if o.startswith("--setenv="):
        name = o[9:]
        env[name] = os.environ[name]
subprocess.Popen(cmd, env=env, start_new_session=True, stdin=subprocess.DEVNULL,
                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
"""


class B1Jobs(Box):
    """The job runner itself: what survives, what is refused, what is told apart."""

    def setUp(self):
        super().setUp()
        script(self.bin / "systemd-run", SYSTEMD_RUN)
        self.sh = job_scripts()
        self.jobs = self.home / ".local/state/nyxus/jobs"
        self.pids = []

    def tearDown(self):
        for f in self.jobs.glob("*.pid") if self.jobs.is_dir() else ():
            with contextlib.suppress(OSError, ValueError):
                os.killpg(int(f.read_text()), signal.SIGKILL)
        super().tearDown()

    def start(self, kind, *argv, meta=None, never="", rc=0):
        r = subprocess.run(["/bin/sh", "-c", self.sh["jobStart"], "nyxus-job", str(self.jobs), kind,
                            json.dumps(meta or {}), never, self.sh["jobRun"], *argv], capture_output=True, text=True, timeout=60)
        self.assertEqual(r.returncode, rc, r.stderr)

    def follow(self, kind):
        return subprocess.Popen(["/bin/sh", "-c", self.sh["jobFollow"], "nyxus-job", str(self.jobs), kind],
                                stdout=subprocess.PIPE, text=True, start_new_session=True)

    def look(self, *kinds) -> list:
        return subprocess.run(["/bin/sh", "-c", self.sh["jobLook"], "nyxus-job", str(self.jobs), *kinds],
                              capture_output=True, text=True, timeout=20).stdout.split("\n")[:-1]

    def record(self, kind) -> dict:
        return json.loads((self.jobs / f"{kind}.json").read_text())

    def until(self, what, secs=20):
        end = time.time() + secs
        while not what():
            self.assertLess(time.time(), end, "waited too long")
            time.sleep(0.05)

    def test_it_runs_as_a_user_unit(self):
        self.start("update", "sh", "-c", 'echo "in unit: $IN_UNIT"; echo oops >&2; exit 3', meta={"title": 'a "b" \\ $$ ü'})
        self.until(lambda: self.record("update")["state"] == "ended")
        [call] = self.calls("systemd-run")
        for flag in ("--user", "--collect", "--unit=nyxus-job-update", "--expand-environment=no", "--setenv=HOME", "--setenv=PATH"):
            self.assertIn(flag, call.split(" "))
        self.assertNotIn(str(self.home), call, "names of variables, not their values")
        r = self.record("update")
        self.assertEqual((r["code"], r["how"], r["meta"]), (3, "unit", {"title": 'a "b" \\ $$ ü'}))
        self.assertGreaterEqual(r["ended"], r["started"])
        self.assertEqual((self.jobs / "update.log").read_text(), "in unit: 1\noops\n")
        self.assertEqual(stat.S_IMODE((self.jobs / "update.log").stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE(self.jobs.stat().st_mode), 0o700)

    def test_without_a_user_bus_it_still_outlives_its_starter(self):
        os.environ["NO_USER_BUS"] = "1"
        go = self.tmp / "go"
        self.start("backup", "sh", "-c", f'umask; while [ ! -e "{go}" ]; do sleep 0.05; done; echo finished')
        # whoever started it is gone (start() returned); so is everything in its process group
        r = self.record("backup")
        self.assertEqual((r["state"], r["how"]), ("running", "detached"))
        self.assertNotEqual(os.getpgid(r["pid"]), os.getpgid(0))
        self.assertEqual(self.look("backup"), ["backup live"])
        go.touch()
        self.until(lambda: self.record("backup")["state"] == "ended")
        umask = os.umask(0o22)
        os.umask(umask)
        self.assertEqual((self.jobs / "backup.log").read_text(), f"{umask:04o}\nfinished\n", "the files it makes keep the person's own mode")

    def test_leaving_the_page_does_not_stop_it_and_coming_back_finds_it(self):
        go = self.tmp / "go"
        self.start("update", "sh", "-c", f'echo one; while [ ! -e "{go}" ]; do sleep 0.05; done; echo two; exit 4',
                   meta={"from": "updates"})
        page = self.follow("update")
        head = [page.stdout.readline() for _ in range(3)]
        self.assertTrue(head[0].startswith("@nyxus-job@ "))
        self.assertEqual(head[1:], ["@nyxus-live@\n", "one\n"])
        os.killpg(page.pid, signal.SIGKILL)             # Settings is closed
        page.wait()
        page.stdout.close()
        self.assertEqual(self.look("update", "rollback"), ["update live"])
        again = self.follow("update")                   # and opened again: everything from the start
        self.until(lambda: (self.jobs / "update.log").read_text() == "one\n")
        go.touch()
        out, _ = again.communicate(timeout=20)
        lines = [ln for ln in out.split("\n") if ln]
        self.assertEqual(lines[1:4], ["@nyxus-live@", "one", "two"])
        end = json.loads(lines[-1].removeprefix("@nyxus-end@ "))
        self.assertEqual((end["state"], end["code"], end["meta"]), ("ended", 4, {"from": "updates"}))
        self.assertEqual(self.look("update"), ["update idle"])
        # looked at after the fact, it is not mistaken for a running one
        out, _ = self.follow("update").communicate(timeout=20)
        self.assertNotIn("@nyxus-live@", out)
        self.assertIn("two\n", out)

    def test_one_of_a_kind_and_never_beside_its_opposite(self):
        self.start("update", "sleep", "30", never="rollback")
        for kind, never in (("update", "rollback"), ("rollback", "update")):
            self.start(kind, "touch", str(self.tmp / "ran"), never=never, rc=75)
        self.assertFalse((self.tmp / "ran").exists())
        self.assertEqual(self.record("update")["state"], "running")
        self.start("backup", "true", never="restore")          # nothing to do with it: allowed
        self.until(lambda: self.record("backup")["state"] == "ended")

    def test_a_killed_job_is_not_a_running_one(self):
        self.start("rollback", "sleep", "30")
        os.killpg(self.record("rollback")["pid"], signal.SIGKILL)   # power cut, out of memory
        self.until(lambda: self.look("rollback") == ["rollback idle"])
        out, _ = self.follow("rollback").communicate(timeout=20)
        self.assertNotIn("@nyxus-live@", out)
        end = json.loads(out.strip().split("\n")[-1].removeprefix("@nyxus-end@ "))
        self.assertEqual((end["state"], end["code"]), ("running", None), "which the page reads as: stopped before it finished")
        self.start("rollback", "true")                              # and it is in nobody's way

    def test_stopping_the_unit_lets_the_job_finish_its_sentence(self):
        self.start("backup", "sh", "-c", 'trap "echo tidied up; exit 9" TERM; echo ready; while :; do sleep 0.05; done')
        self.until(lambda: "ready" in (self.jobs / "backup.log").read_text())
        os.kill(self.record("backup")["pid"], signal.SIGTERM)       # systemctl --user stop, or logging out
        self.until(lambda: self.record("backup")["state"] == "ended")
        self.assertEqual(self.record("backup")["code"], 9)
        self.assertIn("tidied up", (self.jobs / "backup.log").read_text())

    def test_the_run_before_is_kept(self):
        for word in ("first", "second"):
            self.start("backup", "echo", word)
            self.until(lambda: self.look("backup") == ["backup idle"])
        self.assertEqual((self.jobs / "backup.old.log").read_text(), "first\n")
        self.assertEqual((self.jobs / "backup.log").read_text(), "second\n")

    def test_a_real_backup_as_a_job(self):
        put(self.home / "Documents/a.txt", "x" * 200000)
        self.m.write_json(self.m.CONFIG_FILE, {"targets": {"d": {"kind": "path", "path": str(self.tmp / "mnt"), "allow_on_disk": True}},
                                               "sets": ["home"]})
        self.start("backup", sys.executable, "-B", str(TOOL), "run", "--json", "--progress")
        self.until(lambda: self.record("backup")["state"] == "ended")
        rows = [json.loads(ln) for ln in (self.jobs / "backup.log").read_text().splitlines()]
        self.assertEqual(self.record("backup")["code"], 0, rows)
        self.assertEqual([r["event"] for r in rows if "event" in r][:2], ["size", "copy"])
        self.assertTrue(rows[-1]["ok"] and "event" not in rows[-1], "the report is one line, and the last")
        copy = Path(rows[-1]["ran"][0]["dest"])
        self.assertTrue((copy / "Documents/a.txt").exists())
        self.assertFalse((copy / ".local/state/nyxus/jobs").exists(), "the job's own log is not backed up into itself")


LIVE_QML = r"""
import Quickshell
import QtQuick
ShellRoot {
    id: root
    readonly property string go: Quickshell.env("HOME") + "/go"
    property int at: 0
    property int waited: 0
    readonly property var p: ld.item
    function say(step, o) { o.step = step; console.log("T91 " + JSON.stringify(o)); }
    // a row of the page by its title: {sub, chip} when it can be seen
    function row(title) {
        let found = null;
        function walk(o, d) {
            if (!o || found || d > 70) return;
            if (o.title !== undefined && o.available !== undefined && String(o.title) === title) { found = o; return; }
            const kids = o.children || [];
            for (let i = 0; i < kids.length; i++) walk(kids[i], d + 1);
            if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1);
        }
        walk(root.p, 0);
        return found && found.visible ? { sub: String(found.sub), chip: String(found.chip) } : null;
    }
    function done(job) { return !job.busy && job.phase !== ""; }
    Loader { id: ld }
    readonly property var plans: ({
        one: [
            () => { ld.source = Qt.resolvedUrl("SetPageBackup.qml"); return true; },
            () => root.p && root.p.bkTargets.length === 1 && root.p.bkOthers.length === 1,
            () => { root.say("others", { missing: root.p.bkOwnMissing, name: root.p.bkOthers[0].name, row: root.row("oldlaptop-ana") }); root.p.bkRun(0); return true; },
            () => root.done(root.p.bkJob) && ((root.p.bkSets.home || {}).snapshots || []).length === 1,
            () => { root.say("backup", { ok: root.p.bkJob.ok, note: root.p.bkNote }); root.p.bkRestoreSet = "home"; root.p.bkLook(); return true; },
            () => root.p.bkPlan !== null,
            () => { root.say("preview", { in_place: root.p.bkPlan.in_place, line: root.p.bkPreviewLine, newer: root.p.bkNewer }); root.p.bkRestore(); return true; },
            () => root.done(root.p.bkRestoreJob),
            () => { root.say("restored", { note: root.p.bkNote, folder: root.p.bkFolder }); root.p.bkPickMachine("oldlaptop-ana"); return true; },
            () => root.p.bkRestoreSet === "home" && ((root.p.bkSets.home || {}).snapshots || []).length === 1,
            () => { root.p.bkInPlace = true; root.p.bkLook(); return true; },
            () => root.p.bkPlan !== null,
            () => { root.say("inplace", { newer: root.p.bkNewer, machine: root.p.bkPlan.machine, row: root.row("1 of your files is newer than this backup") }); root.p.bkRestore(); return true; },
            () => root.done(root.p.bkRestoreJob) && root.p.bkUndo !== null,
            () => { root.say("putback", { note: root.p.bkNote, row: root.row("Undo the last restore") }); root.p.bkUndoRestore(); return true; },
            () => root.done(root.p.bkRestoreJob) && root.p.bkUndo === null,
            () => { root.say("undone", { note: root.p.bkNote });
                    UpdateWatch.updateJob.start(["sh", "-c", 'echo ":: Retrieving packages..."; echo "(12/45) upgrading glibc..."; while [ ! -e "$1" ]; do sleep 0.1; done; echo "error: made up"; exit 3', "sh", root.go],
                                                { from: "updates", title: "Installing updates", then: "restart" }); return true; },
            () => UpdateWatch.updateJob.live && UpdateWatch.updateJob.lines.count === 2,
            () => { ld.source = Qt.resolvedUrl("SetPageUpdates.qml"); return true; },
            () => root.p && root.p.updating && root.p.upStage === 2,
            () => { root.say("page", { pct: Math.round(root.p.upPct), row: root.row("Installing updates") }); ld.source = ""; return true; },
            () => root.waited > 10,
            () => { root.say("closed", { live: UpdateWatch.updateJob.live }); return true; }
        ],
        two: [
            () => UpdateWatch.updateJob.live,
            () => { root.say("found", { jobs: UpdateWatch.activeJobs.map(function (j) { return j.kind; }), first: UpdateWatch.updateBusy, then: UpdateWatch.updateThen });
                    ld.source = Qt.resolvedUrl("SetPageUpdates.qml"); return true; },
            () => root.p && root.p.updating && root.p.upStage === 2,
            () => { root.say("again", { pct: Math.round(root.p.upPct), row: root.row("Installing updates") }); Quickshell.execDetached(["touch", root.go]); return true; },
            () => root.done(UpdateWatch.updateJob),
            () => { root.say("ended", { phase: UpdateWatch.updateJob.phase, code: UpdateWatch.updateJob.code, note: UpdateWatch.updateNote, first: UpdateWatch.updateBusy,
                                        updating: root.p.updating, last: UpdateWatch.updateJob.lastLine, row: root.row("The update did not finish") }); return true; }
        ],
        three: [
            () => root.done(UpdateWatch.updateJob) && root.done(UpdateWatch.rollbackJob),
            () => { root.say("old", { seen: UpdateWatch.updateJob.seen, ok: UpdateWatch.updateJob.ok, first: UpdateWatch.updateBusy, lost: UpdateWatch.rollbackJob.phase });
                    ld.source = Qt.resolvedUrl("SetPageUpdates.qml"); return true; },
            () => root.p && root.row("The undo did not finish") !== null,
            () => { root.say("lost", { row: root.row("The undo did not finish") }); return true; }
        ]
    })
    Timer {
        interval: 60; repeat: true; running: true
        onTriggered: {
            const plan = root.plans[Quickshell.env("T91_PLAN")];
            if (plan[root.at]()) { root.at++; root.waited = 0; }
            else if (++root.waited > 400) { root.say("stuck", { at: root.at }); Qt.quit(); return; }
            if (root.at >= plan.length) Qt.quit();
        }
    }
}
"""


class B1Live(unittest.TestCase):
    """The real UpdateWatch and the real pages in a running Quickshell, in a sealed box (own process and
    network namespace, no bus, /usr/local and /home empty, pkexec and sudo replaced). The page is closed under a
    running update, then the shell itself goes away, and a second shell finds the update where it was."""

    @staticmethod
    def real(tool):
        p = Path("/usr/bin") / tool
        if not p.exists():
            return ""
        with p.open("rb") as fh:
            return "" if b"TRIPWIRE" in fh.read(256) else str(p)

    def test_the_page_and_the_shell_come_and_go(self):
        qs, bwrap = self.real("qs"), self.real("bwrap")
        if not qs or not bwrap:
            self.skipTest("needs quickshell and bubblewrap")
        work = Path(tempfile.mkdtemp(prefix="t91-"))
        self.addCleanup(shutil.rmtree, work, True)
        home, tree = work / "h", work / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "tests", "*.bak*"))
        (tree / "zz_t0091.qml").write_text(LIVE_QML)
        for d in ("bin", "nbin", "drive", "r"):
            (work / d).mkdir()
        (work / "r").chmod(0o700)
        script(work / "nbin/nyxus-backup", TOOL.read_text())
        for t in ("systemctl", "systemd-run", "loginctl", "hyprctl", "udevadm", "udisksctl", "nmcli", "rfkill", "notify-send",
                  "nyxus-ping", "nyxus-update", "checkupdates", "fwupdmgr", "snapper", "pacman", "pkexec", "sudo"):
            script(work / "bin" / t, f'#!/bin/sh\necho "{t} $*" >> "{work}/calls"\nexit 1\n')
        put(home / "Documents/a.txt", "mine, and newer")
        put(home / ".config/nyxus/settings.json", '{"schema_version": 5}')
        old = work / "drive/NyxusBackup/oldlaptop-ana/home"
        put(old / "20260101-120000/Documents/a.txt", "from the old laptop", age_days=300)
        put(old / "20260101-120000.complete", "{}")
        put(old / "latest.txt", "20260101-120000\n")
        put(home / ".config/nyxus/backup.json", json.dumps(
            {"targets": {"d": {"kind": "path", "path": str(work / "drive"), "allow_on_disk": True}}, "sets": ["home"]}))
        jobs = home / ".local/state/nyxus/jobs"
        env = {"HOME": str(home), "USER": "tester", "LANG": "C.UTF-8", "PATH": f"{work}/bin:/usr/bin", "NYXUS_BIN_DIR": f"{work}/nbin",
               "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": f"{work}/no.sock", "NYXUS_LOOK_FILE": f"{work}/no-look",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"}
        old_record = json.dumps({"id": "1", "kind": "update", "state": "ended", "code": 0, "started": 1, "ended": 2, "pid": 1,
                                 "how": "unit", "meta": {"then": "restart"}})
        cut_record = json.dumps({"id": "1", "kind": "rollback", "state": "running", "code": None, "started": 1, "ended": 0, "pid": 1,
                                 "how": "unit", "meta": {"from": "updates", "route": "rollback"}})
        shell = f"""
            for plan in one two; do
                T91_PLAN=$plan timeout -k 5 60 {qs} -p "{tree}/zz_t0091.qml"
                (flock -n 9) 9>>"{jobs}/update.lock" && echo "after $plan: idle" || echo "after $plan: running"
            done
            printf '%s' '{old_record}' > "{jobs}/update.json"; printf '%s' '{cut_record}' > "{jobs}/rollback.json"
            : > "{jobs}/rollback.log"
            T91_PLAN=three timeout -k 5 60 {qs} -p "{tree}/zz_t0091.qml"
        """
        r = subprocess.run([bwrap, "--die-with-parent", "--unshare-net", "--unshare-pid", "--unshare-ipc", "--ro-bind", "/", "/",
                            "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/run", "--tmpfs", "/tmp", "--tmpfs", "/home", "--tmpfs", "/usr/local",
                            "--bind", str(work), str(work), "--ro-bind", f"{work}/bin/pkexec", "/usr/bin/pkexec",
                            "--ro-bind", f"{work}/bin/sudo", "/usr/bin/sudo", "--chdir", str(work), "sh", "-c", shell],
                           env=env, capture_output=True, text=True, timeout=200)
        out = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        got = {d["step"]: d for d in (json.loads(m) for m in re.findall(r"T91 (\{.*\})", out))}
        tail = out[-6000:]
        self.assertNotIn("stuck", got, tail)
        self.assertIn("lost", got, tail)

        # A5: the drive is there, this computer is new to it
        self.assertTrue(got["others"]["missing"])
        self.assertEqual(got["others"]["name"], "oldlaptop-ana")
        self.assertIn("home", got["others"]["row"]["sub"])
        # B1 + A2: a real backup, a real restore into a new folder, both as jobs of the page
        self.assertTrue(got["backup"]["ok"], got)
        self.assertRegex(got["backup"]["note"], r"^Backup finished: \d+ files? copied")
        self.assertFalse(got["preview"]["in_place"])
        folder = Path(got["restored"]["folder"])
        self.assertRegex(folder.name, r"^Restored \d{4}-\d\d-\d\d \d{4}$")
        self.assertEqual((folder / "Documents/a.txt").read_text(), "mine, and newer")
        # A5 + A2: the other computer's older file, in place: counted, said, replaced, and undone
        self.assertEqual((got["inplace"]["newer"], got["inplace"]["machine"]), (1, "oldlaptop-ana"))
        self.assertTrue(got["inplace"]["row"], "the warning is on the page")
        self.assertIn("kept for 30 days", got["putback"]["note"])
        self.assertTrue(got["putback"]["row"], "and so is the way back")
        self.assertIn("as it was", got["undone"]["note"])
        self.assertEqual((home / "Documents/a.txt").read_text(), "mine, and newer")
        # B1: the page is closed, the shell is gone, the update is not
        self.assertEqual((got["page"]["pct"], got["page"]["row"]["chip"]), (27, "Running"))
        self.assertIn("Goes on if you close Settings", got["page"]["row"]["sub"])
        self.assertTrue(got["closed"]["live"])
        self.assertIn("after one: running", out)
        self.assertEqual((got["found"]["jobs"], got["found"]["first"], got["found"]["then"]), (["update"], True, "restart"))
        self.assertEqual((got["again"]["pct"], got["again"]["row"]["chip"]), (27, "Running"), "from its first line")
        self.assertEqual((got["ended"]["phase"], got["ended"]["code"], got["ended"]["last"]), ("ended", 3, "error: made up"))
        self.assertEqual((got["ended"]["updating"], got["ended"]["first"]), (False, False))
        self.assertIn("nothing was restarted", got["ended"]["note"])
        self.assertEqual(got["ended"]["row"]["chip"], "Not finished")
        self.assertIn("after two: idle", out)
        # a record from an earlier day never restarts anything; one that was cut off says so
        self.assertEqual((got["old"]["seen"], got["old"]["ok"], got["old"]["first"], got["old"]["lost"]), (False, True, False, "lost"))
        self.assertEqual(got["lost"]["row"]["chip"], "Not finished")
        calls = (work / "calls").read_text() if (work / "calls").exists() else ""
        self.assertNotRegex(calls, r"(?m)^(pkexec|sudo|loginctl)|reboot|poweroff")


class Pages(unittest.TestCase):
    """What holds the pages to it: read from the files as they are."""

    def setUp(self):
        self.q = {n: (QS / f"{n}.qml").read_text() for n in ("UpdateWatch", "SetPageUpdates", "SetPageBackup")}

    def processes(self, name) -> list:
        """The text of every `Process {}` in a file."""
        text, out = self.q[name], []
        for m in re.finditer(r"\bProcess \{", text):
            depth, i = 1, m.end()
            while depth:
                depth += {"{": 1, "}": -1}.get(text[i], 0)
                i += 1
            out.append(text[m.start():i])
        self.assertTrue(out)
        return out

    def test_no_page_owns_a_long_job(self):
        for name in ("SetPageUpdates", "SetPageBackup"):
            for body in self.processes(name):
                self.assertNotRegex(body, r"nyxus-update --yes|nyxus-updater-helper|\"transaction\"|nyxus-undo\", \"apply|\"--confirm\"", name)
                if '"nyxus-backup", "run"' in body or '"restore"' in body:
                    self.assertIn('"--dry-run"', body, name)
                self.assertNotRegex(body, r"\"nyxus-restic-backup\", \"(run|restore)\"", name)
        self.assertIn("page.updateJob.start(", self.q["SetPageUpdates"])
        self.assertIn("page.undoJob.start(", self.q["SetPageUpdates"])
        for job in ("undoJob", "bkJob", "bkRestoreJob", "rbJob", "rbRestoreJob"):
            self.assertIn(f"page.{job}.start(", self.q["SetPageBackup"])

    def test_each_page_says_a_job_goes_on_without_it(self):
        for name in ("SetPageUpdates", "SetPageBackup"):
            self.assertIn('qsTr("Running in the background")', self.q[name])
            self.assertIn("This does not need Settings. Close it or open another page: the work goes on", self.q[name])
            self.assertIn("UpdateWatch.lookForJobs()", self.q[name], "finds what is already running")

    def test_the_restart_after_an_update_waits_for_a_success_it_saw(self):
        body = self.q["UpdateWatch"].split("function _updateDone()")[1].split("\n    }\n")[0]
        self.assertLess(body.index("if (!job.seen) return;"), body.index("Bus.requestSessionEnd(id)"))
        self.assertLess(body.index("if (job.ok) {"), body.index("Bus.requestSessionEnd(id)"))
        self.assertEqual(body.count("requestSessionEnd"), 1)

    def test_the_restore_runs_what_was_previewed(self):
        body = self.q["SetPageBackup"].split("function bkRestore() {")[1].split("\n    }\n")[0]
        for part in ('"--from", String(p.source)', '"--machine", String(p.machine)', '"--snapshot", String(p.snapshot)',
                     'p.in_place ? ["--in-place"]', 'p.needs_yes ? ["--yes"]'):
            self.assertIn(part, body)
        self.assertIn("readonly property bool bkPreviewed: page.bkPlan !== null", self.q["SetPageBackup"])
        self.assertIn('heading: qsTr("Backups from other computers")', self.q["SetPageBackup"])
        self.assertIn('text: qsTr("Back up anyway")', self.q["SetPageBackup"])

    def test_qmllint(self):
        lint = next((p for p in ("/usr/lib/qt6/bin/qmllint", "/usr/bin/qmllint6") if os.access(p, os.X_OK)), "")
        if not lint:
            self.skipTest("needs Qt 6 qmllint")
        for name in self.q:
            r = subprocess.run([lint, "--max-warnings", "-1", "-I", "/usr/lib/qt6/qml", "-I", str(QS), str(QS / f"{name}.qml")],
                               capture_output=True, text=True, timeout=120)
            said = r.stdout + r.stderr
            self.assertEqual(r.returncode, 0, said)
            self.assertNotRegex(said, r"(?m)^Error")
            kinds = set(re.findall(r"\[([a-z-]+)\]$", said, re.M))
            # what these files had before; `import` is the singleton that no qmldir lists
            self.assertLessEqual(kinds, {"block-scope-var-declaration", "confusing-expression-statement", "import"}, said[-3000:])


if __name__ == "__main__":
    unittest.main()
