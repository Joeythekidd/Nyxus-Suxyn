#!/usr/bin/env python3
"""T-0141, PRP-0346: a file that can not be read is never written over, and the person is told which file it is.

agenda.json, calendars.json, weather.json, the note pins, reader.json, viewer.json, Photos' config.json and archive-recent.json, closed to the program (or a link to a drive that
is not there): the next save replaced them with what the program had instead, an empty list, and called it saved. Now each
save is refused, the file stays byte for byte, and the answer (or a notification, where the window reads no answer) names it.

The real helpers, in throwaway homes, with a stand-in notify-send and no network.
Run: python3 -B tests/test_t0141_unreadable.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, resource, stat, subprocess, sys, tempfile, time, unittest

MEMORY = 2 * 10 ** 9                              # a helper that asks for more ends with an error, not with a full machine


def capped():
    resource.setrlimit(resource.RLIMIT_AS, (MEMORY, MEMORY))


TREE = pathlib.Path(os.environ.get("T141_TREE") or pathlib.Path(__file__).resolve().parent.parent)
QS = TREE / "quickshell"
EVENT = {"id": "e1", "kind": "event", "title": "Wedding", "due": "2099-05-01T10:00", "notes": "", "category": "General", "remind": -1, "repeat": "none"}
AGENDA = {"items": [EVENT, dict(EVENT, id="e2", title="Party", calendar="work-1")]}
CALS = {"version": 1, "calendars": [{"id": "my", "name": "My calendar", "colour": "teal"}, {"id": "work-1", "name": "Work", "colour": "azure"}], "prefs": {"weekStart": "sun"}}
TOWN = {"lat": 41.88, "lon": -87.63, "name": "Chicago", "admin": "Illinois"}
WEATHER = dict(TOWN, units="imperial", places=[TOWN, dict(TOWN, name="Boston", lat=42.36, lon=-71.06)])

PNG = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c6360000002000001e221bc330000000049454e44ae426082")
VIEWER = {"info_visible": True, "strip_visible": False, "zoom_mode": "actual", "slideshow_seconds": 8, "last_file": "/old.png", "rotations": {"/k%d.png" % i: 90 for i in range(40)}, "flips": {"/k.png": "h"}}
PHOTOS = {"roots": ["/mnt/drive/Photos", "/mnt/other"], "exclude": ["/mnt/drive/private"], "tile": 200}


class Room(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="t141-")
        self.addCleanup(t.cleanup)
        self.h = pathlib.Path(t.name)
        self.conf = self.h / ".config/nyxus"
        (self.conf / "notes/Work").mkdir(parents=True)
        (self.h / "bin").mkdir()
        (self.h / "bin/notify-send").write_text('#!/bin/sh\necho "$*" >> "%s/told"\n' % self.h)
        (self.h / "bin/notify-send").chmod(0o755)
        self.agenda, self.cals, self.weather = (self.conf / n for n in ("agenda.json", "calendars.json", "weather.json"))
        self.pins, self.reader = self.conf / "notes/.notes-meta.json", self.conf / "reader.json"
        self.viewer, self.photos, self.recent = self.conf / "viewer.json", self.h / ".local/share/nyxus/photos/config.json", self.conf / "archive-recent.json"
        for d in ("Pictures", "more", ".local/share/nyxus/photos"):
            (self.h / d).mkdir(parents=True)
        self.pic = self.h / "Pictures/p.png"
        self.pic.write_bytes(PNG)
        for n in ("a.txt", "b.txt"):
            (self.conf / "notes" / n).write_text("Title\n\ntext\n")
        self.fill()

    def fill(self):
        for f, d in ((self.agenda, AGENDA), (self.cals, CALS), (self.weather, WEATHER), (self.pins, {"v": 1, "pinned": {"a.txt": True}}),
                     (self.reader, {"version": 2, "docs": {"/x.txt::1": {"path": "/x.txt", "marks": [{"page": 3}]}}, "folders": ["/b"], "prefs": {"size": 22}}),
                     (self.viewer, VIEWER), (self.photos, PHOTOS), (self.recent, ["/a1.zip", "/a2.zip"])):
            f.unlink(missing_ok=True)
            f.write_text(json.dumps(d))

    def run_io(self, name, *args, secs=30):
        env = {"HOME": str(self.h), "PATH": "%s/bin:/usr/bin" % self.h, "LANG": "C.UTF-8", "TZ": "UTC", "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_WX_FIXTURES": str(self.h / "none"),
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent", "https_proxy": "http://127.0.0.1:9", "http_proxy": "http://127.0.0.1:9"}
        return subprocess.run([sys.executable, str(QS / (name + "-io.py")), *map(str, args)], env=env, capture_output=True, text=True, timeout=secs, preexec_fn=capped)

    def io(self, name, *args, **k):
        """The one JSON answer of a helper; it must be one, and there must be no traceback."""
        r = self.run_io(name, *args, **k)
        self.assertNotIn("Traceback", r.stderr, (name, args, r.stderr[-700:]))
        try:
            return json.loads(r.stdout)
        except ValueError:
            self.fail("%s %s: not one JSON answer: %r %s" % (name, args, r.stdout[:400], r.stderr[-300:]))

    def told(self, word):
        end = time.monotonic() + 5
        while time.monotonic() < end:
            if (self.h / "told").exists() and word in (self.h / "told").read_text():
                return True
            time.sleep(0.05)
        return False

    def beside(self, f):
        return sorted(p.name for p in f.parent.glob(f.name + ".*") if not p.name.endswith((".bak", ".lock")))


class Unreadable(Room):
    def setUp(self):
        super().setUp()
        if os.getuid() == 0:
            self.skipTest("root reads everything")

    def refused(self, store, name, *args, words=None):
        """`args` must be refused with the file named, and nothing at all may have changed."""
        want = store.read_bytes()
        others = {f: f.read_bytes() for f in (self.agenda, self.cals, self.weather, self.pins, self.reader, self.viewer, self.photos, self.recent) if f != store}
        store.chmod(0)
        try:
            j = self.io(name, *args)
            mode = stat.S_IMODE(store.lstat().st_mode)
        finally:
            store.chmod(0o600)
        with self.subTest("%s %s" % (name, args[0])):
            self.assertIs(j.get("ok"), False, j)
            self.assertIn(store.name, j["error"])
            self.assertIn("can not be read", j["error"])
            self.assertEqual((mode, store.read_bytes()), (0, want), "the file is as it was")
            self.assertEqual({f: f.read_bytes() for f in others}, others, "and so is every other one")
            self.assertEqual(self.beside(store), [], "it is not set aside either: it may be fine tomorrow")

    def test_calendar_agenda(self):
        for args in (("save", json.dumps({"title": "x", "date": "2099-01-01"})), ("save", json.dumps({"id": "e1", "title": "x"})), ("add", "x", "2099-01-01"),
                     ("delete", "e1"), ("done", "e1"), ("cal-delete", "work-1", "delete"), ("cal-delete", "work-1", "move"), ("migrate",), ("set-calendar", "e1", "work-1"),
                     ("restore", json.dumps({"put": [EVENT], "drop": []})), ("quick", "Lunch tomorrow 12:30", "", "save"), ("export-ics", str(self.h / "o.ics"), "{}")):
            self.refused(self.agenda, "calendar", *args)
        ics = self.h / "in.ics"
        ics.write_text("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:u1\r\nDTSTART:20990101T100000\r\nSUMMARY:S\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
        self.refused(self.agenda, "calendar", "import-ics", ics, "new")
        self.assertFalse((self.h / "o.ics").exists())
        self.assertTrue(self.told("agenda.json"), "an undo is not read by the window: it is told with a notification")

    def test_calendar_list(self):
        for args in (("cal-save", json.dumps({"name": "New"})), ("cal-save", json.dumps({"id": "work-1", "muted": True})), ("cal-show", json.dumps({"work-1": False})),
                     ("prefs", json.dumps({"weekStart": "mon"})), ("cal-delete", "work-1", "move"), ("save", json.dumps({"id": "e2", "title": "x"})), ("sub-remove", "work-1")):
            self.refused(self.cals, "calendar", *args)
        self.assertTrue(self.told("calendars.json"))

    def test_the_window_is_told_when_it_reads(self):
        self.agenda.chmod(0)
        j = self.io("calendar", "range", "2099-05-01", "2099-05-31")
        self.assertEqual([n for n in j["notices"] if "~/.config/nyxus/agenda.json" in n["text"]], j["notices"])
        self.assertEqual(len(j["notices"]), 1)
        self.assertFalse(self.io("calendar", "alerts")["complete"], "no alert is taken away because its event is not seen")
        self.assertTrue(self.io("calendar", "ack-notices", j["notices"][0]["file"])["ok"])
        self.assertEqual(self.io("calendar", "range", "2099-05-01", "2099-05-31")["notices"], [])
        self.agenda.chmod(0o600)
        self.assertEqual(len(self.io("calendar", "range", "2099-05-01", "2099-05-31")["events"]), 2)

    def test_weather(self):
        for args in (("pick", "1", "2", "Town", "", "--no-alerts"), ("remove", "Boston", "--no-alerts"), ("move", "Boston", "-1", "--no-alerts"), ("activate", "Boston", "--no-alerts"),
                     ("unitsdeep", "--no-alerts"), ("here", "off"), ("here", "allow"), ("locate", "--force"), ("deepshow",), ("units",)):
            self.refused(self.weather, "weather", *args)
        self.assertTrue(self.told("weather.json"))

    def test_note_pins(self):
        self.refused(self.pins, "notes", "pin", self.conf / "notes/b.txt")
        self.assertTrue(self.told("notes-meta.json"))
        self.pins.chmod(0)
        j = self.io("notes", "move", self.conf / "notes/a.txt", "Work")
        self.pins.chmod(0o600)
        self.assertTrue(j["ok"] and pathlib.Path(j["path"]).exists() and "notes-meta.json" in j["error"], j)
        self.assertEqual(json.loads(self.pins.read_text())["pinned"], {"a.txt": True})

    def test_reader(self):
        t = self.h / "t.txt"
        t.write_text("text\n")
        self.refused(self.reader, "reader", "save", t, '{"page": 2}')
        self.refused(self.reader, "reader", "setprefs", '{"size": 30}')

    def test_viewer(self):
        self.refused(self.viewer, "viewer", "save", self.pic, "1", "0", "fit", "4", "90", "")
        self.assertTrue(self.told("viewer.json"), "the window does not read that answer")
        want = self.viewer.read_bytes()
        self.viewer.chmod(0)
        for args in (("open", self.pic), ("open", self.pic.parent), ("last",), ("stat", self.pic)):
            j = self.io("viewer", *args)
            self.assertTrue(j["ok"] and j["unread"], (args, j))              # the picture is shown; the window holds no settings to save
        self.viewer.chmod(0o600)
        self.assertEqual((self.viewer.read_bytes(), self.beside(self.viewer)), (want, []))
        j = self.io("viewer", "save", self.pic, "-", "-", "-", "-", "-", "-")
        self.assertTrue(j["ok"], j)
        self.assertEqual(json.loads(self.viewer.read_text()), dict(VIEWER, last_file=str(self.pic)), "a dash leaves what is saved")
        self.io("viewer", "save", "/k.png", "0", "1", "actual", "8", "-", "-")
        self.assertEqual(json.loads(self.viewer.read_text())["flips"], {"/k.png": "h"}, "the window left before it knew the mirror")
        self.assertTrue(self.io("viewer", "save", self.pic, "0", "1", "actual", "8", "90", "v")["ok"])
        self.assertEqual(json.loads(self.viewer.read_text())["rotations"], dict(VIEWER["rotations"], **{str(self.pic): 90}))
        self.assertEqual(self.io("viewer", "open", self.pic)["unread"], False)

    def test_photos(self):
        for args in (("config", "addroot", self.h / "more"), ("config", "set", "tile", "150"), ("config", "set", "zoom", "years"), ("config", "delroot", "/mnt/other"), ("config",),
                     ("scan",), ("import", self.pic, self.h / "in")):
            self.refused(self.photos, "photos", *args)
        self.assertFalse((self.h / "in").exists(), "nothing is copied to a folder the library could not be told of")
        self.assertTrue(self.told("photos/config.json"))
        self.assertTrue(self.io("photos", "config", "addroot", self.h / "more")["ok"])
        self.assertEqual(json.loads(self.photos.read_text())["exclude"], PHOTOS["exclude"])
        self.assertEqual(json.loads(self.photos.read_text())["roots"], [*PHOTOS["roots"], str(self.h / "more")])

    def test_photos_library(self):
        """The index holds the favourites and albums: closed or damaged it is said, and it is never made anew."""
        db = self.photos.with_name("index.db")
        self.assertTrue(self.io("photos", "fav", "1", self.pic)["ok"])
        for how in ("closed", "damaged"):
            if how == "damaged":
                db.write_bytes(b"no database " * 100)
            was = db.read_bytes()
            db.chmod(0 if how == "closed" else 0o600)
            j = self.io("photos", "albums")
            db.chmod(0o600)
            self.assertIs(j["ok"], False)
            self.assertIn("index.db", j["error"])
            self.assertEqual(db.read_bytes(), was)

    def test_archive(self):
        (self.h / "a.zip").write_bytes(b"PK\5\6" + bytes(18))
        self.refused(self.recent, "archive", "recent", "add", self.h / "a.zip")
        self.assertTrue(self.told("archive-recent.json"))
        self.assertTrue(self.io("archive", "recent", "add", self.h / "a.zip")["ok"])
        self.assertEqual(json.loads(self.recent.read_text()), [str(self.h / "a.zip"), "/a1.zip", "/a2.zip"])

    def test_no_ordinary_file(self):
        """A pipe, a folder, a link that leads nowhere or to itself, in place of the file: no wait, no change, and it is named."""
        for f, name, args in ((self.viewer, "viewer", ("save", self.pic, "1", "0", "fit", "4", "90", "")), (self.viewer, "viewer", ("open", self.pic)), (self.photos, "photos", ("config", "addroot", self.h / "more")),
                              (self.photos, "photos", ("scan",)), (self.recent, "archive", ("recent", "add", self.h / "a.zip"))):
            for how in ("pipe", "folder", "nowhere", "loop"):
                with self.subTest("%s %s %s" % (name, args[0], how)):
                    f.unlink()
                    {"pipe": lambda: os.mkfifo(f), "folder": f.mkdir, "nowhere": lambda: f.symlink_to(self.h / "drive/x"), "loop": lambda: f.symlink_to(f)}[how]()
                    was = (f.lstat().st_mode, f.lstat().st_ino)
                    (self.h / "told").unlink(missing_ok=True)
                    (self.h / ".local/state/nyxus/data-told.json").unlink(missing_ok=True)
                    self.io(name, *args, secs=20)
                    self.assertTrue(self.told(f.name))
                    self.assertEqual(((f.lstat().st_mode, f.lstat().st_ino), (self.h / "drive").exists(), self.beside(f)), (was, False, []))
                    f.rmdir() if how == "folder" else f.unlink()
                    self.fill()

    def test_the_forecast_card_keeps_its_forecast(self):
        src = (QS / "forecast-io.py").read_text()
        cache = self.h / src.split("CACHE = ", 1)[1].split("\n", 1)[0].split('"')[1]
        cache.parent.mkdir(parents=True, exist_ok=True)
        cache.write_text('{"v": 1, "ok": true}')
        self.weather.chmod(0)
        self.assertEqual(self.run_io("forecast", "update").returncode, 1)
        self.assertEqual(cache.read_text(), '{"v": 1, "ok": true}')
        self.weather.chmod(0o600)
        self.weather.write_text("[" * 100000)
        self.assertEqual(self.run_io("forecast", "update").returncode, 1)
        self.assertEqual(cache.read_text(), '{"v": 1, "ok": true}')

    def test_a_link_to_a_drive_that_is_not_there(self):
        there = self.h / "drive/agenda.json"
        self.agenda.unlink()
        self.agenda.symlink_to(there)
        j = self.io("calendar", "save", json.dumps({"title": "x", "date": "2099-01-01"}))
        self.assertFalse(j["ok"])
        self.assertEqual((os.readlink(self.agenda), there.exists()), (str(there), False))

    def test_the_module_itself(self):
        """Also when the disk answers again right after: what the program holds is still not what is in the file."""
        code = """
import sys; sys.path.insert(0, %r)
import errno, os, pathlib, nyxus_safe as s
f = pathlib.Path(sys.argv[1]); was = f.read_bytes(); real = pathlib.Path.read_bytes
def broken(self): raise OSError(errno.EIO, os.strerror(errno.EIO))
pathlib.Path.read_bytes = broken
data, note = s.read_json(f)
assert data is None and "agenda.json" in note and "Input/output error" in note, note
assert "Input/output error" in s.write_json(f, {"items": []})
pathlib.Path.read_bytes = real
for keep in (True, False):
    assert "agenda.json" in s.write_json(f, {"items": []}, keep_bak=keep) and "agenda.json" in s.write_text(f, "x", keep_bak=keep)
assert f.read_bytes() == was
assert s.read_json(f)[0] and s.write_json(f, {"items": []}) == "" and f.with_name("agenda.json.bak").read_bytes() == was
os.mkdir(f.with_name("dir.json"))
assert s.write_json(f.with_name("dir.json"), 1) and s.write_json(f.with_name("new.json"), 1) == ""
f.write_bytes(b"{half"); assert s.write_json(f, {"items": [1]}) == ""
assert [p.read_bytes() for p in f.parent.glob("agenda.json.corrupt-*")] == [b"{half"], "a damaged file is kept, by a save too"
os.chmod(f.parent, 0o500); f.write_bytes(b"{bad"); d, n = s.read_json(f); os.chmod(f.parent, 0o700)
assert f.read_bytes() == b"{bad", "it could not be set aside, so it is not written over"
print("done")
""" % str(QS)
        r = subprocess.run([sys.executable, "-B", "-c", code, str(self.agenda)], env={"HOME": str(self.h), "PATH": "/usr/bin"}, capture_output=True, text=True, timeout=60)
        self.assertEqual(r.stdout.strip(), "done", r.stderr[-900:])


if __name__ == "__main__":
    unittest.main()
