#!/usr/bin/env python3
"""bin/nyxus-phone-organizer and its sheet (T-0055).

    python3 quickshell/tests/test_phone_organizer.py

The program is run as a program, against folders and stand-in phone tools in a temp dir. PATH holds only those
stand-ins, HOME and the XDG dirs are temp, and sysfs / gvfs / media roots are pointed at empty folders, so a real
phone on this machine is never seen and a real Trash or Pictures folder is never touched. The picture files are built
here byte by byte, so nothing depends on exiftool, ffprobe or ImageMagick being installed."""
import contextlib
import datetime as dt
import hashlib
import json
import os
import pwd
import re
import shutil
import signal
import sqlite3
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

QS = Path(__file__).resolve().parent.parent
ROOT = QS.parent
TOOL = ROOT / "bin" / "nyxus-phone-organizer"
SHEET = QS / "PhoneFilesSheet.qml"
DOC = ROOT / "docs" / "PHONE-ORGANIZER.md"
UDID = "0" * 8 + "-" + "A" * 16
KEYS = {"phase", "done", "total", "current_file", "bytes_copied", "skipped_dupes"}


# ── files with real headers ─────────────────────────────────────────────────────────────────────────────────────
def tiff(when="", comment="", order="<"):
    """A TIFF with an Exif IFD: DateTimeOriginal and UserComment."""
    entries, blob, exif_at = [], b"", 8 + 2 + 12 + 4
    rows = [(t, typ, v) for t, typ, v in ((0x9003, 2, when.encode() + b"\0" if when else b""),
                                          (0x9286, 7, b"ASCII\0\0\0" + comment.encode() if comment else b"")) if v]
    data_at = exif_at + 2 + 12 * len(rows) + 4
    for tag, typ, v in rows:
        entries.append(struct.pack(order + "HHII", tag, typ, len(v), data_at + len(blob)))
        blob += v
    return ((b"II" if order == "<" else b"MM") + struct.pack(order + "HI", 42, 8)
            + struct.pack(order + "HHHII", 1, 0x8769, 4, 1, exif_at) + b"\0" * 4
            + struct.pack(order + "H", len(rows)) + b"".join(entries) + b"\0" * 4 + blob)


def jpeg(when="", salt=b"", order="<"):
    app0 = b"\xff\xe0" + struct.pack(">H", 16) + b"JFIF\0" + b"\0" * 9
    exif = b"Exif\0\0" + tiff(when, order=order) if when else b""
    app1 = b"\xff\xe1" + struct.pack(">H", 2 + len(exif)) + exif if exif else b""
    return b"\xff\xd8" + app0 + app1 + b"\xff\xda\0\x02" + salt + b"\xff\xd9"


def box(kind, body):
    return struct.pack(">I", 8 + len(body)) + kind + body


def heic(when, salt=b""):
    """ftyp, meta (iinf names item 2 as Exif, iloc says where it is), mdat."""
    exif = b"\0\0\0\6Exif\0\0" + tiff(when, order=">")
    ftyp = box(b"ftyp", b"heic\0\0\0\0mif1heic")

    def meta(at):
        infe = b"".join(box(b"infe", b"\2\0\0\0" + struct.pack(">HH", i, 0) + k + b"\0") for i, k in ((1, b"hvc1"), (2, b"Exif")))
        iloc = b"\1\0\0\0\x44\0" + struct.pack(">H", 1) + struct.pack(">HHHHII", 2, 0, 0, 1, at, len(exif))
        return box(b"meta", b"\0" * 4 + box(b"iinf", b"\0" * 4 + struct.pack(">H", 2) + infe) + box(b"iloc", iloc))
    at = len(ftyp) + len(meta(0)) + 8 + len(salt)
    return ftyp + meta(at) + box(b"mdat", salt + exif)


def movie(created=None, apple="", live=False, salt=b""):
    """An MP4 / MOV: mvhd in seconds since 1904, Apple's keys in moov/meta, mdat in front as cameras write it."""
    secs = int(created.timestamp()) + 2082844800 if created else 0
    tags = [(k, v) for k, v in (("com.apple.quicktime.creationdate", apple),
                                ("com.apple.quicktime.content.identifier", "ABC" if live else "")) if v]
    keys = box(b"keys", b"\0" * 4 + struct.pack(">I", len(tags)) + b"".join(box(b"mdta", k.encode()) for k, _v in tags))
    ilst = box(b"ilst", b"".join(box(struct.pack(">I", i + 1), box(b"data", b"\0\0\0\1\0\0\0\0" + v.encode())) for i, (_k, v) in enumerate(tags)))
    meta = box(b"meta", box(b"hdlr", b"\0" * 24) + keys + ilst) if tags else b""
    return box(b"ftyp", b"qt  \0\0\0\0") + box(b"mdat", salt + b"\0" * 64) + box(b"moov", box(b"mvhd", b"\0" * 4 + struct.pack(">II", secs, secs) + b"\0" * 88) + meta)


def png(comment=""):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + b"\0" * 4
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", b"\0" * 13) + (chunk(b"eXIf", tiff(comment=comment)) if comment else b"") + chunk(b"IEND", b"")


def tree(root):
    """{relative path: sha256} of everything below root, hidden files too."""
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(Path(root).rglob("*")) if p.is_file()}


def media(root):
    return {k: v for k, v in tree(root).items() if not k.startswith(".")}


class Case(unittest.TestCase):
    def setUp(self):
        self.t = Path(tempfile.mkdtemp(prefix="porg-"))
        self.addCleanup(shutil.rmtree, self.t, True)
        self.stubs, self.home, self.phone, self.dest = self.t / "bin", self.t / "home", self.t / "phone", self.t / "home/Pictures/Phone Imports"
        for d in (self.stubs, self.home, self.t / "run", self.phone):
            d.mkdir(parents=True)
        self.env = {"PATH": str(self.stubs), "HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.t / "run"), "LANG": "C.UTF-8", "TZ": "America/New_York",
                    "NYXUS_SYSFS": str(self.t / "sys"), "NYXUS_GVFS_DIR": str(self.t / "gvfs"),
                    "NYXUS_MEDIA_ROOTS": str(self.t / "media"), "NYXUS_FSTAB": str(self.t / "fstab"), "PYTHONDONTWRITEBYTECODE": "1"}

    def put(self, rel, data, when=None, base=None):
        p = (base or self.phone) / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        stamp = (when or dt.datetime(2015, 5, 5, 12)).timestamp()
        os.utime(p, (stamp, stamp))
        return p

    def stub(self, name, body):
        p = self.stubs / name
        p.write_text("#!/bin/sh\nPATH=/usr/bin:/bin\n" + body + "\n")
        p.chmod(0o755)

    def cli(self, *args, code=0):
        p = subprocess.run([sys.executable, "-I", str(TOOL), *map(str, args)], env=self.env, capture_output=True, text=True, timeout=60)
        self.assertNotIn("Traceback", p.stderr)
        self.assertEqual(p.returncode, code, p.stdout + p.stderr)
        return p.stdout

    def js(self, *args, code=0):
        return json.loads(self.cli(*args, "--json", code=code))

    def frm(self, *more):
        return ("--source", self.phone, "--dest", self.dest) + more

    def mixed(self):
        """What a phone holds: 9 files to import, 1 twin, and things that are not media."""
        d = "DCIM/100APPLE/"
        self.put(d + "IMG_0001.JPG", jpeg("2022:03:04 05:06:07"))
        self.put(d + "IMG_0002.HEIC", heic("2021:01:02 03:04:05"))
        self.put(d + "IMG_0003.HEIC", heic("2023:07:08 09:10:11", b"live"))
        self.put(d + "IMG_0003.MOV", movie(live=True, salt=b"live"))
        self.put(d + "IMG_0004.MOV", movie(dt.datetime(2020, 1, 1), "2020-06-07T23:30:00-0400"))
        self.put(d + "IMG_0005.PNG", png("Screenshot"), dt.datetime(2024, 2, 3, 4))
        self.put("DCIM/Camera/PXL_20230704_153012345.mp4", movie(dt.datetime(2023, 7, 5)))
        self.put("Pictures/Screenshots/Screenshot_2023-05-06-07-08-09.png", png())
        self.put("DCIM/Camera/noname.jpg", jpeg(salt=b"n"), dt.datetime(2018, 8, 9, 10))
        self.put("DCIM/Camera/copy of 1.jpg", jpeg("2022:03:04 05:06:07"))
        self.put(d + "IMG_0001.AAE", b"<plist/>")
        self.put(d + "empty.jpg", b"")
        self.put("DCIM/.thumbnails/t.jpg", jpeg(salt=b"t"))
        return {"2022/2022-03/Photos/IMG_0001.JPG", "2021/2021-01/Photos/IMG_0002.HEIC", "2023/2023-07/Photos/IMG_0003.HEIC",
                "2023/2023-07/Photos/IMG_0003.MOV", "2020/2020-06/Videos/IMG_0004.MOV", "2024/2024-02/Screenshots/IMG_0005.PNG",
                "2023/2023-07/Videos/PXL_20230704_153012345.mp4", "2023/2023-05/Screenshots/Screenshot_2023-05-06-07-08-09.png",
                "2018/2018-08/Photos/noname.jpg"}


class ScanAndImport(Case):
    MANY = 1500

    def test_scan_counts_everything_and_writes_nothing(self):
        want, before = self.mixed(), tree(self.phone)
        s = self.js("scan", "--list", *self.frm())
        self.assertEqual({f["target"] for f in s["files"] if f["target"]}, want)
        self.assertEqual((s["found"], s["new"], s["duplicates"]), (10, 9, 1))
        self.assertEqual(s["counts"], {"photos": 4, "videos": 2, "screenshots": 2, "live_photos": 1, "live_videos": 1})
        self.assertEqual({y: v["files"] for y, v in s["years"].items()}, {"2018": 1, "2020": 1, "2021": 1, "2022": 1, "2023": 4, "2024": 1})
        self.assertEqual(s["ignored"], {".aae": 1, "(empty)": 1})
        new = [f for f in s["files"] if not f["duplicate_of"]]
        self.assertEqual(s["bytes_new"], sum((self.phone / f["source"]).stat().st_size for f in new))
        self.assertEqual(s["bytes_new"], sum(v["bytes"] for v in s["years"].values()))
        self.assertEqual({f["source"]: f["date_from"] for f in new}["DCIM/Camera/noname.jpg"], "mtime")
        self.assertFalse(self.dest.exists(), "a scan must not even make the folder")
        self.assertEqual(tree(self.phone), before)

    def test_import_without_apply_and_with_dry_run_only_look(self):
        self.mixed()
        self.assertIn("Nothing was copied", self.cli("import", *self.frm()))
        self.assertTrue(self.js("import", "--apply", "--dry-run", *self.frm())["dry_run"])
        self.assertFalse(self.dest.exists())

    def test_import_organizes_checks_and_leaves_the_phone_alone(self):
        want, before = self.mixed(), tree(self.phone)
        lines = [json.loads(x) for x in self.cli("import", "--apply", "--json-progress", *self.frm()).splitlines()]
        for x in lines:
            self.assertLessEqual(KEYS, set(x))
        end = lines[-1]
        self.assertEqual((end["phase"], end["ok"], end["done"], end["total"], end["skipped_dupes"], end["failed"]), ("done", True, 9, 9, 1, 0))
        self.assertEqual(end["bytes_copied"], end["bytes_total"])
        copying = [x for x in lines if x["phase"] == "copy"]
        self.assertEqual([x["done"] for x in copying], sorted(x["done"] for x in copying))
        got = media(self.dest)
        self.assertEqual(set(got), want)
        self.assertLessEqual(set(got.values()), set(before.values()))
        self.assertEqual(tree(self.phone), before)
        self.assertEqual((self.dest / "2018/2018-08/Photos/noname.jpg").stat().st_mtime, dt.datetime(2018, 8, 9, 10).timestamp())
        self.assertFalse((self.dest / ".nyxus-incoming").exists())
        with contextlib.closing(sqlite3.connect(self.dest / ".nyxus-phone-organizer.db")) as db:
            self.assertEqual({r: s for r, s in db.execute("SELECT rel, sha256 FROM files")}, got)

    def test_second_run_skips_everything(self):
        self.mixed()
        self.js("import", "--apply", *self.frm())
        after = tree(self.dest)
        s = self.js("scan", *self.frm())
        self.assertEqual((s["new"], s["duplicates"], s["bytes_new"]), (0, 10, 0))
        r = self.js("import", "--apply", *self.frm())
        self.assertEqual((r["ok"], r["imported"], r["skipped_dupes"], r["manifest"]), (True, 0, 10, ""))
        self.assertEqual({k: v for k, v in tree(self.dest).items() if not k.endswith(".db")}, {k: v for k, v in after.items() if not k.endswith(".db")})

    def test_duplicates_are_found_without_the_ledger_and_under_other_names(self):
        self.mixed()
        self.js("import", "--apply", *self.frm())
        os.rename(self.dest / "2022/2022-03/Photos/IMG_0001.JPG", self.dest / "2022/my holiday.jpg")
        for spoil in (lambda p: p.unlink(), lambda p: p.write_bytes(b"not a database" * 99)):
            spoil(self.dest / ".nyxus-phone-organizer.db")
            self.assertEqual(self.js("scan", *self.frm())["new"], 0)
            self.assertEqual(self.js("import", "--apply", *self.frm())["imported"], 0)

    def test_a_copy_the_person_lost_is_offered_again(self):
        self.mixed()
        self.js("import", "--apply", *self.frm())
        (self.dest / "2018/2018-08/Photos/noname.jpg").unlink()
        self.assertEqual(self.js("scan", *self.frm())["new"], 1)

    def test_same_name_other_picture_never_overwrites(self):
        self.put("DCIM/100/IMG_0001.JPG", jpeg("2022:03:04 05:06:07", b"one"))
        self.put("DCIM/101/IMG_0001.JPG", jpeg("2022:03:09 05:06:07", b"two"))
        self.put("DCIM/102/img_0001.jpg", jpeg("2022:03:11 05:06:07", b"three!"))
        mine = self.put("2022/2022-03/Photos/IMG_0001-1.JPG", b"the person's own file", base=self.dest)
        r = self.js("import", "--apply", *self.frm())
        self.assertEqual(r["imported"], 3)
        self.assertEqual(mine.read_bytes(), b"the person's own file")
        got = media(self.dest)
        self.assertEqual(len(got), 4)
        self.assertEqual(len({k.lower() for k in got}), 4, "names must also differ on a drive that ignores case")
        self.assertLessEqual(set(tree(self.phone).values()), set(got.values()))

    def test_live_photo_halves_stay_together(self):
        self.put("DCIM/100/IMG_0009.HEIC", heic("2023:07:31 23:59:58"))
        self.put("DCIM/100/IMG_0009.MOV", movie(live=True, apple="2023-08-01T00:00:01-0400"))
        self.put("DCIM/100/IMG_0010.JPG", jpeg("2023:07:01 10:00:00"))
        self.put("DCIM/100/IMG_0010.MOV", movie(apple="2023-07-02T10:00:00-0400"))       # same number, another day: a video
        self.put("2023/2023-07/Photos/IMG_0009.MOV", b"something else", base=self.dest)
        self.js("import", "--apply", *self.frm())
        self.assertEqual(set(media(self.dest)), {"2023/2023-07/Photos/IMG_0009.MOV", "2023/2023-07/Photos/IMG_0009-1.HEIC", "2023/2023-07/Photos/IMG_0009-1.MOV",
                                                 "2023/2023-07/Photos/IMG_0010.JPG", "2023/2023-07/Videos/IMG_0010.MOV"})
        (self.dest / "2023/2023-07/Photos/IMG_0009-1.MOV").unlink()
        self.js("import", "--apply", *self.frm())
        self.assertIn("2023/2023-07/Photos/IMG_0009-1.MOV", media(self.dest))

    def test_dates(self):
        clock = dt.datetime(2019, 4, 5, 6, 7, 8)
        for name, data, want, how in (
                ("a.jpg", jpeg("2022:03:04 05:06:07"), "2022-03-04T05:06:07", "exif"),
                ("b.jpg", jpeg("2022:03:04 05:06:07", order=">"), "2022-03-04T05:06:07", "exif"),
                ("c.dng", tiff("2021:12:31 23:59:59"), "2021-12-31T23:59:59", "exif"),
                ("IMG_20240131_101500.jpg", jpeg("2022:03:04 05:06:07"), "2022-03-04T05:06:07", "exif"),       # EXIF beats the name
                ("IMG_20240131_101500_1.jpg", jpeg(), "2024-01-31T10:15:00", "filename"),
                ("VID_20240131_101500.mp4", movie(clock), "2024-01-31T10:15:00", "filename"),
                ("IMG-20240131-WA0007.jpg", jpeg(salt=b"w"), "2024-01-31T00:00:00", "filename"),
                ("signal-2024-01-31-10-15-00-123.jpg", jpeg(salt=b"s"), "2024-01-31T10:15:00", "filename"),
                ("FB_IMG_1706713200000.jpg", jpeg(salt=b"f"), "2024-01-31T10:00:00", "filename"),
                ("d.mp4", movie(clock.replace(tzinfo=None)), None, "video"),
                ("e.jpg", jpeg("0000:00:00 00:00:00"), "2015-05-05T12:00:00", "mtime"),
                ("20249931_1.jpg", jpeg(salt=b"9"), "2015-05-05T12:00:00", "mtime"),
                ("torn.jpg", jpeg("2022:03:04 05:06:07")[:40], "2015-05-05T12:00:00", "mtime")):
            with self.subTest(name):
                shutil.rmtree(self.phone)
                self.put(name, data)
                f = self.js("scan", "--list", *self.frm())["files"][0]
                self.assertEqual(f["date_from"], how)
                if want:
                    self.assertEqual(f["captured"], want)

    def test_no_usable_date_goes_to_undated(self):
        self.put("x.jpg", jpeg(), dt.datetime(1970, 1, 2))
        self.js("import", "--apply", *self.frm())
        self.assertEqual(set(media(self.dest)), {"Undated/Photos/x.jpg"})

    def test_layout(self):
        self.put("x.jpg", jpeg("2022:03:04 05:06:07"))
        self.js("import", "--apply", "--layout", "{kind}/{year}-{month}-{day}", *self.frm())
        self.assertEqual(set(media(self.dest)), {"Photos/2022-03-04/x.jpg"})
        for bad in ("../{year}", "/abs/{year}", "{year}/{owner}", "{year!r}", "{year", "a//b", ".hidden/{year}"):
            with self.subTest(bad):
                self.assertEqual(self.js("scan", "--layout", bad, *self.frm(), code=2)["error"], "bad-layout")

    def test_odd_names_survive(self):
        for n in ("tab\there.jpg", "new\nline.jpg", "back\\slash.jpg", "日本 ü.jpg", "-rf.jpg"):
            self.put(n, jpeg("2022:03:04 05:06:07", n.encode()))
        os.close(os.open(os.fsencode(self.phone) + b"/bad\xff.jpg", os.O_CREAT | os.O_WRONLY))
        Path(os.fsdecode(os.fsencode(self.phone) + b"/bad\xff.jpg")).write_bytes(jpeg("2022:03:04 05:06:07", b"ff"))
        self.assertEqual(self.js("import", "--apply", *self.frm())["imported"], 6)
        self.assertEqual(self.js("scan", *self.frm())["new"], 0)
        self.assertEqual(self.js("undo", "--last", "--dest", self.dest)["undone"], 6)
        self.assertEqual(media(self.dest), {})

    def test_links_and_bad_folders_are_refused(self):
        secret = self.put("secret.jpg", jpeg(salt=b"secret"), base=self.t / "elsewhere")
        self.put("a.jpg", jpeg())
        (self.phone / "link.jpg").symlink_to(secret)
        self.assertEqual(self.js("scan", *self.frm())["found"], 1)
        self.assertEqual(self.js("scan", "--source", self.t / "nope", "--dest", self.dest, code=1)["error"], "no-source")
        self.assertEqual(self.js("scan", "--source", self.phone, "--dest", self.t, code=2)["error"], "source-inside-dest")
        # a destination inside the source is left out of the search
        self.js("import", "--apply", "--source", self.phone, "--dest", self.phone / "out")
        self.assertEqual(self.js("scan", "--source", self.phone, "--dest", self.phone / "out")["found"], 1)
        (self.t / "fstab").write_text("UUID=1 %s ext4 defaults 0 0\n" % (self.t / "vault"))
        self.assertEqual(self.js("import", "--apply", "--source", self.phone, "--dest", self.t / "vault/x", code=1)["error"], "no-drive")
        self.assertFalse((self.t / "vault").exists())

    def test_unreadable_file_is_reported_and_the_rest_is_copied(self):
        if os.getuid() == 0:
            self.skipTest("root reads everything")
        self.put("a.jpg", jpeg(salt=b"a"))
        self.put("bb.jpg", jpeg(salt=b"bb")).chmod(0)
        r = self.js("import", "--apply", *self.frm(), code=3)
        self.assertEqual((r["ok"], r["imported"], r["failed"], r["errors"][0]["file"]), (False, 1, 1, "bb.jpg"))

    def halfway(self, token):
        """An import of MANY files, frozen (SIGSTOP) after the first few, so that what follows does not race it."""
        for i in range(self.MANY):
            self.put("DCIM/IMG_%04d.jpg" % i, jpeg("2022:03:04 05:06:07", b"%d" % i * 9))
        p = subprocess.Popen([sys.executable, "-I", str(TOOL), "import", "--apply", "--json-progress", "--job", token, *map(str, self.frm())],
                             env=self.env, stdout=subprocess.PIPE, text=True)
        for line in p.stdout:
            if json.loads(line)["phase"] == "copy" and json.loads(line)["done"] >= 5:
                break
        p.send_signal(signal.SIGSTOP)
        return p

    def test_stop_keeps_what_is_copied_and_the_next_run_finishes(self):
        p = self.halfway("T1")
        job = self.js("job")
        self.assertEqual((job["running"], job["token"], job["phase"]), (True, "T1", "copy"))
        self.assertEqual(self.js("import", "--apply", *self.frm(), code=1)["error"], "busy")
        self.js("stop")
        p.send_signal(signal.SIGCONT)
        end = json.loads(p.stdout.read().splitlines()[-1])
        p.stdout.close()
        self.assertEqual((p.wait(20), end["phase"]), (130, "stopped"))
        self.assertTrue(5 <= end["imported"] < self.MANY)
        self.assertEqual(len(media(self.dest)), end["imported"])
        self.assertFalse((self.dest / ".nyxus-incoming").exists())
        self.assertEqual((self.js("job")["running"], self.js("job")["phase"]), (False, "stopped"))
        self.assertEqual(self.js("import", "--apply", *self.frm())["imported"], self.MANY - end["imported"])
        self.assertEqual(self.js("undo", end["manifest"])["undone"], end["imported"])

    def test_killed_import_can_be_undone_and_finished(self):
        p = self.halfway("T2")
        p.send_signal(signal.SIGKILL)
        p.stdout.close()
        p.wait()
        self.assertEqual((self.js("job")["running"], self.js("job")["error"]), (False, "died"))
        n = len(media(self.dest))
        self.assertEqual(self.js("undo", "--last", "--dest", self.dest)["undone"], n)
        self.assertEqual(media(self.dest), {})
        self.assertEqual(self.js("import", "--apply", *self.frm())["imported"], self.MANY)
        self.assertFalse((self.dest / ".nyxus-incoming").exists())


class Undo(Case):
    def test_undo_restores_the_destination_through_the_trash(self):
        self.mixed()
        own = self.put("2022/2022-03/Photos/mine.jpg", b"mine", base=self.dest)
        r = self.js("import", "--apply", *self.frm())
        copied = {k: v for k, v in media(self.dest).items() if v != tree(own.parent)["mine.jpg"]}
        dry = self.js("undo", r["manifest"], "--dry-run")
        self.assertEqual((dry["undone"], len(media(self.dest))), (9, 10))
        u = self.js("undo", r["manifest"])
        self.assertEqual((u["ok"], u["undone"], u["went_to"]), (True, 9, "trash"))
        self.assertEqual(set(media(self.dest)), {"2022/2022-03/Photos/mine.jpg"})
        self.assertEqual({p.name for p in self.dest.iterdir() if p.is_dir() and not p.name.startswith(".")}, {"2022"}, "only folders the import made go")
        trash = self.home / ".local/share/Trash"
        self.assertEqual(sorted(tree(trash / "files").values()), sorted(copied.values()))
        info = (trash / "info/IMG_0001.JPG.trashinfo").read_text()
        self.assertRegex(info, r"^\[Trash Info\]\nPath=%s\nDeletionDate=\d{4}-\d\d-\d\dT" % re.escape(str(self.dest / "2022/2022-03/Photos/IMG_0001.JPG").replace(" ", "%20")))
        self.assertEqual(self.js("undo", u["manifest"], code=1)["error"], "already-undone")
        self.assertEqual(self.js("undo", "--last", "--dest", self.dest, code=1)["error"], "nothing-to-undo")
        self.assertEqual(self.js("import", "--apply", *self.frm())["imported"], 9, "undone files can be imported again")

    def test_undo_takes_back_one_import_only_and_keeps_changed_files(self):
        self.put("a.jpg", jpeg("2022:03:04 05:06:07", b"a"))
        self.js("import", "--apply", *self.frm())
        self.put("bb.jpg", jpeg("2022:03:04 05:06:07", b"bb"))
        self.put("ccc.jpg", jpeg("2022:03:04 05:06:07", b"ccc"))
        self.js("import", "--apply", *self.frm())
        self.assertEqual([x["files"] for x in self.js("history", "--dest", self.dest)["imports"]], [2, 1])
        edited = self.dest / "2022/2022-03/Photos/bb.jpg"
        edited.write_bytes(b"edited")
        u = self.js("undo", "--last", "--dest", self.dest)
        self.assertEqual((u["undone"], u["changed"]), (1, ["2022/2022-03/Photos/bb.jpg"]))
        self.assertEqual({Path(k).name for k in media(self.dest)}, {"a.jpg", "bb.jpg"})
        self.assertEqual([x["undone"] for x in self.js("history", "--dest", self.dest)["imports"]], [True, False])

    def test_a_forged_manifest_cannot_reach_outside(self):
        victim = self.put("victim.jpg", b"victim", base=self.home)
        sha = hashlib.sha256(b"victim").hexdigest()
        (self.dest / ".manifests").mkdir(parents=True)
        (self.dest / "out").symlink_to(self.home)
        m = self.dest / ".manifests/import-20260101-000000.tsv"
        m.write_text("# nyxus-phone-organizer import, version 1\n" + "".join(
            "copy\t%s\t6\t%s\t\t\n" % (p, sha) for p in ("../../victim.jpg", str(victim), "out/victim.jpg", ".manifests/../../../victim.jpg")))
        r = self.js("undo", m, code=3)
        self.assertEqual((r["undone"], len(r["errors"])), (0, 4))
        self.assertEqual(victim.read_bytes(), b"victim")
        self.assertEqual(self.js("undo", victim, code=2)["error"], "bad-manifest")

    def test_the_program_cannot_delete_anything_but_its_own_leftovers(self):
        code = TOOL.read_text()
        self.assertNotRegex(code, r"rmtree|shutil\.move|os\.remove|removedirs")
        gone = re.findall(r"os\.unlink\(([^\n]*)\)", code)
        self.assertEqual(sorted(gone), ["info", "os.path.join(d, n)", "tmp", "tmp"], "a new unlink needs a look: %s" % gone)
        self.assertNotRegex(code, r'"(push|install|uninstall|remount)"|\brm\b')


class Devices(Case):
    def iphone(self, validate="echo 'SUCCESS: Validated pairing with device'"):
        self.stub("idevice_id", "echo " + UDID)
        self.stub("idevicepair", validate)
        self.stub("ideviceinfo", 'case "$*" in *battery*) echo "BatteryCurrentCapacity: 84"; echo "BatteryIsCharging: true";;'
                                 ' *) echo "DeviceName: Test Phone"; echo "ProductType: iPhone14,5"; echo "ProductVersion: 18.2";; esac')

    def test_nothing_connected(self):
        r = self.js("devices")
        self.assertEqual((r["ok"], r["devices"], r["default_dest"]), (True, [], str(self.dest)))
        self.assertEqual(self.js("scan", code=1)["error"], "no-device")

    def test_default_folder_follows_the_desktop(self):
        (self.home / ".config").mkdir()
        for text, want in (('XDG_PICTURES_DIR="$HOME/Bilder"\n', "Bilder/Phone Imports"), ('XDG_PICTURES_DIR="$HOME/"\n', "Pictures/Phone Imports")):
            (self.home / ".config/user-dirs.dirs").write_text(text)
            self.assertEqual(self.js("devices")["default_dest"], str(self.home / want))

    def test_iphone_over_ifuse_is_read_only_and_let_go(self):
        self.iphone()
        self.mixed()
        self.stub("ifuse", 'echo "$@" >> %s/ifuse.log; for last; do :; done; cp -a %s/DCIM "$last/"' % (self.t, self.phone))
        self.stub("fusermount3", 'echo "$@" >> %s/fuse.log; rm -r "$2/DCIM"' % self.t)
        d = self.js("devices")["devices"][0]
        self.assertEqual((d["kind"], d["name"], d["model"], d["battery"], d["charging"], d["state"]), ("iphone", "Test Phone", "iPhone14,5", 84, True, "ready"))
        self.assertFalse((self.t / "ifuse.log").exists(), "listing devices mounts nothing")
        r = self.js("import", "--apply", "--device", UDID)
        self.assertEqual(r["imported"], 8)
        self.assertIn("-o ro", (self.t / "ifuse.log").read_text())
        self.assertEqual(list((self.t / "run/nyxus-phone-organizer").glob("iphone-*")), [])
        self.assertEqual(self.js("scan")["new"], 0)
        everything = b"".join(p.read_bytes() for p in self.dest.rglob(".*") if p.is_file())
        self.assertNotIn(UDID.encode(), everything, "the phone's id is not kept with the photos")

    def test_iphone_over_gvfs_when_there_is_no_ifuse(self):
        self.iphone()
        self.put("DCIM/100APPLE/IMG_1.JPG", jpeg("2022:03:04 05:06:07"))
        self.stub("gio", '[ "$2" = "afc://%s/" ] && mkdir -p %s/gvfs && ln -s %s "%s/gvfs/afc:host=%s"' % (UDID, self.t, self.phone, self.t, UDID))
        self.assertEqual(self.js("scan")["new"], 1)

    def test_iphone_that_wants_something_first(self):
        for says, state in (("because a passcode is set", "locked"), ("is not paired with this host", "untrusted")):
            self.iphone("echo 'ERROR: %s'; exit 1" % says)
            self.assertEqual(self.js("devices")["devices"][0]["state"], state)
            self.assertEqual(self.js("scan", code=1)["error"], state)

    def usb(self, faces, serial="SERIAL123", vendor="18d1"):
        d = self.t / "sys/bus/usb/devices/1-2"
        shutil.rmtree(d, True)
        d.mkdir(parents=True)
        for k, v in (("idVendor", vendor), ("product", "Pixel 9"), ("manufacturer", "Google"), ("serial", serial)):
            (d / k).write_text(v + "\n")
        for i, (a, b, c, label) in enumerate(faces):
            f = d / ("1-2:1.%d" % i)
            f.mkdir()
            for k, v in (("bInterfaceClass", a), ("bInterfaceSubClass", b), ("bInterfaceProtocol", c), ("interface", label)):
                (f / k).write_text(v + "\n")

    def test_android_over_mtp(self):
        self.usb([("06", "01", "01", "MTP")])
        store = "Internal shared storage/"
        self.put(store + "DCIM/Camera/PXL_20240131_101500123.jpg", jpeg())
        self.put(store + "Pictures/Screenshots/Screenshot_20240201-101500.png", png())
        self.put(store + "Download/not-a-camera-photo.jpg", jpeg(salt=b"dl"))
        self.stub("gio", 'case "$*" in "mount -l -i") echo "  activation_root=mtp://Google_Pixel_9_SERIAL123/";;'
                         ' "mount mtp://"*) mkdir -p %s/gvfs; ln -s %s %s/gvfs/mtp:host=Google_Pixel_9_SERIAL123;; esac' % (self.t, self.phone, self.t))
        d = self.js("devices")["devices"]
        self.assertEqual([(x["kind"], x["id"], x["name"], x["state"]) for x in d], [("android", "SERIAL123", "Pixel 9", "ready")])
        self.assertEqual(self.js("import", "--apply")["imported"], 2)
        self.assertEqual(set(media(self.dest)), {"2024/2024-01/Photos/PXL_20240131_101500123.jpg", "2024/2024-02/Screenshots/Screenshot_20240201-101500.png"})
        self.assertEqual(len(self.js("devices")["devices"]), 1, "the mounted phone is not listed twice")

    def test_android_only_charging_and_over_adb(self):
        self.usb([("ff", "42", "01", "ADB")])
        self.assertEqual(self.js("devices")["devices"][0]["state"], "charge-only")
        self.put("DCIM/Camera/it's $(touch pwned) 1.jpg", jpeg("2022:03:04 05:06:07"))
        self.put("DCIM/Camera/VID_20240131_101500.mp4", movie(salt=b"v" * 5000))
        self.stub("adb", 'if [ "$1" = devices ]; then echo List; printf "SERIAL123\\tdevice\\n"; exit; fi\nshift 2\n'
                         'case "$1 $2" in get-state*) echo device;; "shell getprop"*) echo "Pixel 9"; echo 16;; "shell dumpsys"*) echo "  level: 55"; echo "  USB powered: true";;\n'
                         ' exec-out*) cd %s; eval "$(echo "$2" | sed "s#/sdcard#%s#g")" 2>&1 | sed "s#%s#/sdcard#";; esac' % (self.t, self.phone, self.phone))
        d = self.js("devices")["devices"][0]
        self.assertEqual((d["state"], d["battery"], d["charging"], d["os_version"]), ("ready", 55, True, "16"))
        r = self.js("import", "--apply")
        self.assertEqual((r["imported"], r["failed"]), (2, 0))
        self.assertEqual(sorted(media(self.dest).values()), sorted(tree(self.phone).values()))
        self.assertFalse((self.t / "pwned").exists())
        self.assertEqual(self.js("scan")["new"], 0)

    def test_camera_card_and_two_devices(self):
        self.put("DCIM/100CANON/IMG_1.JPG", jpeg("2022:03:04 05:06:07"), base=self.t / "media/EOS")
        d = self.js("devices")["devices"]
        self.assertEqual([(x["kind"], x["name"]) for x in d], [("camera", "EOS")])
        self.assertEqual(self.js("scan")["new"], 1)
        self.iphone()
        self.assertEqual(self.js("scan", code=2)["error"], "which-device")
        self.assertEqual(self.js("scan", "--device", d[0]["id"])["new"], 1)

    def test_phone_unplugged_while_copying(self):
        self.iphone()
        for i in range(1000):
            self.put("DCIM/100APPLE/IMG_%04d.JPG" % i, jpeg("2022:03:04 05:06:07", b"%d" % i * 9))
        self.stub("gio", "mkdir -p %s/gvfs; ln -s %s '%s/gvfs/afc:host=%s'" % (self.t, self.phone, self.t, UDID))
        p = subprocess.Popen([sys.executable, "-I", str(TOOL), "import", "--apply", "--json-progress"], env=self.env, stdout=subprocess.PIPE, text=True)
        for line in p.stdout:
            if json.loads(line)["phase"] == "copy" and json.loads(line)["done"] >= 3:
                break
        os.rename(self.phone, self.t / "pocket")
        end = json.loads(p.stdout.read().splitlines()[-1])
        p.stdout.close()
        self.assertEqual((p.wait(20), end["phase"], end["ok"]), (1, "failed", False))
        self.assertEqual(len(media(self.dest)), end["imported"])
        os.rename(self.t / "pocket", self.phone)
        self.assertEqual(self.js("import", "--apply")["imported"], 1000 - end["imported"])


class SheetAndDocs(unittest.TestCase):
    def test_qml_has_no_syntax_errors(self):
        lint = next((c for c in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint6"), shutil.which("qmllint")) if c and os.path.exists(c)), None)
        if not lint:
            self.skipTest("qmllint is not installed")
        p = subprocess.run([lint, "-I", "/usr/lib/qt6/qml", "-I", str(QS), str(SHEET)], capture_output=True, text=True, timeout=120)
        bad = [x for x in (p.stdout + p.stderr).splitlines() if x.startswith("Error") or "[syntax" in x or "[property-override]" in x]
        self.assertEqual(bad, [])

    def test_the_sheet_only_asks_for_what_the_program_has(self):
        qml = SHEET.read_text()
        used = set(re.findall(r'\[org\.tool, "(\w+)"', qml)) | set(re.findall(r'org\.start\("\w+", \["(\w+)"', qml))
        self.assertEqual(used, {"devices", "scan", "import", "undo", "history", "job", "stop"})
        helped = subprocess.run([sys.executable, "-I", str(TOOL), "--help"], capture_output=True, text=True, timeout=30).stdout
        for verb in used:
            self.assertIn(verb, helped)
        for flag in set(re.findall(r'"(--[a-z-]+)"', qml)):
            self.assertIn('"%s"' % flag, TOOL.read_text())
        self.assertIn("--apply", qml)

    def test_the_program_can_be_run(self):
        self.assertTrue(os.access(TOOL, os.X_OK))

    def test_nothing_personal(self):
        me = pwd.getpwuid(os.getuid()).pw_name
        words = [r"/home/\w", r"\b[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}\b", r"\b[0-9a-f]{40}\b", r"\bvault\b"]
        if len(me) >= 5 and me not in ("nyxus", "builder", "runner", "admin"):
            words.append(re.escape(me))
        if os.environ.get("NYX_PERSONAL_WORDS"):
            words.append(os.environ["NYX_PERSONAL_WORDS"])
        for p in (TOOL, SHEET, DOC):
            for n, line in enumerate(p.read_text().splitlines(), 1):
                self.assertIsNone(re.search("|".join(words), line, re.I), "%s:%d: %s" % (p.name, n, line))

    def test_the_guide_matches_the_program(self):
        doc = DOC.read_text()
        flags = set(re.findall(r"(?<![\w-])--[a-z][a-z-]+", doc))
        code = TOOL.read_text()
        self.assertEqual([f for f in flags if '"%s"' % f not in code], [])
        for word in ("Trust This Computer", "File transfer", "ifuse", "Phone Imports", "undo"):
            self.assertIn(word, doc)


if __name__ == "__main__":
    time.tzset()
    unittest.main(verbosity=1)
