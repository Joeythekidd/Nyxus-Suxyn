#!/usr/bin/env python3
"""T-0141, PRP-0360: a data file that is JSON of the wrong shape ends no helper, loses nothing, and a copy of it is kept.

A number where an event, a calendar or a place belongs, a list for a title, 10000 lists in each other: the helpers ended
with a traceback, dropped it without a copy on the next save, or took minutes over one save.

The real helpers, in the throwaway homes of test_t0141_unreadable.py.
Run: python3 -B tests/test_t0141_wrong_shape.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, pathlib, sys, time, unittest
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0141_unreadable import AGENDA, CALS, EVENT, PHOTOS, QS, TOWN, VIEWER, WEATHER, Room  # noqa: E402

NEST = b"[" * 10000 + b"]" * 10000


class Shape(Room):
    def kept(self, f):
        return [p.read_bytes() for p in f.parent.iterdir() if p.name.startswith((f.name + ".kept-", f.name + ".corrupt-"))]

    def test_agenda(self):
        odd = [5, None, "x", [1], dict(EVENT, id="n", title=7, due=[1], repeat={}, exdates=3, weekdays="mon", remind="soon", calendar=4, notes=["a"]),
               dict(EVENT, id="r", repeat="daily", exdates=[[1], "2099-05-02"], alerts=5, interval=1e999, count="x", end=5, until=9, tz=3, location=2)]
        raw = json.dumps({"items": AGENDA["items"] + odd}).encode()
        self.agenda.write_bytes(raw)
        for args in (("range", "2099-05-01", "2099-05-31"), ("counts", "2099-01-01", "2099-12-31"), ("search", "a"), ("alerts",), ("calendars",), ("export-preview", "{}")):
            self.assertTrue(self.io("calendar", *args)["ok"], args)
        self.assertEqual(self.agenda.read_bytes(), raw, "looking changes nothing")
        j = self.io("calendar", "range", "2099-05-01", "2099-05-31")
        self.assertTrue({"Wedding", "Party"} <= {e["title"] for e in j["events"]})
        self.assertIn("copy of the whole file", " ".join(n["text"] for n in j["notices"]))
        for n in range(3):
            self.assertTrue(self.io("calendar", "add", "New %d" % n, "2099-05-03")["ok"])
        self.assertEqual(self.kept(self.agenda), [raw], "one copy, with everything")
        left = [i["title"] for i in json.loads(self.agenda.read_text())["items"]]
        self.assertEqual(left, ["Wedding", "Party", "7", "Wedding", "New 0", "New 1", "New 2"])

    def test_calendars(self):
        for d in ({"calendars": [5, None, {"name": "no id"}, CALS["calendars"][1]], "prefs": 5}, {"calendars": [CALS["calendars"][1], dict(CALS["calendars"][1], name="twin")], "prefs": [1]},
                  {"calendars": [dict(CALS["calendars"][1], sub={"url": "https://x/a.ics", "count": "x", "interval": 1e999})], "prefs": {"weekStart": [], "defaultLen": 1e999, "tz2": 5, "dayStartHour": {}}, "x": 1}):
            with self.subTest(str(d)[:60]):
                for p in self.conf.glob("calendars.json*"):
                    p.unlink()
                raw = json.dumps(d).encode()
                self.cals.write_bytes(raw)
                self.assertIn("Work", str(self.io("calendar", "calendars")["calendars"]) + "twin")
                self.assertTrue(self.io("calendar", "range", "2099-05-01", "2099-05-31")["ok"])
                self.assertEqual(self.cals.read_bytes(), raw)
                self.assertTrue(self.io("calendar", "prefs", '{"weekStart": "sun"}')["ok"])
                self.assertTrue(self.io("calendar", "prefs", '{"weekStart": "mon"}')["ok"])
                if "x" not in d:
                    self.assertEqual(self.kept(self.cals), [raw])

    def test_a_subscription_s_copy(self):
        self.cals.write_text(json.dumps({"calendars": [{"id": "s", "name": "S", "sub": {"url": "https://x/a.ics"}}]}))
        f = self.h / ".local/state/nyxus/calendar-subs/s.json"
        f.parent.mkdir(parents=True)
        for raw in (b"5", b"[1]", b'{"items": 5}', b'{"items": [5, null, {"id": 3, "title": 4, "due": 5}]}', b"\xff", NEST):
            with self.subTest(raw[:20]):
                f.write_bytes(raw)
                self.assertTrue(self.io("calendar", "range", "2099-05-01", "2099-05-31")["ok"])

    def test_pins(self):
        for raw in (b"null", b"5", b'"text"', b"[1, 2]", b'{"pinned": 5}', b'{"pinned": [1]}', b'{"pinned": ' + NEST + b"}"):
            with self.subTest(raw[:20]):
                for p in self.pins.parent.glob(".notes-meta.json*"):
                    p.unlink()
                self.pins.write_bytes(raw)
                self.assertEqual(len(self.io("notes", "index")), 2)
                for _ in range(3):
                    self.assertTrue(self.io("notes", "pin", self.conf / "notes/b.txt")["ok"])
                self.assertEqual(self.kept(self.pins), [raw])
                self.assertEqual(json.loads(self.pins.read_text())["pinned"], {"b.txt": True})

    def test_weather(self):
        good = WEATHER["places"]
        for d in (dict(WEATHER, places=5), dict(WEATHER, places=[5, None, {"name": "nowhere"}, dict(TOWN, lat="x"), *good]), dict(WEATHER, lat=[1], places=good), dict(WEATHER, name=5, admin=[], units=7),
                  dict(WEATHER, places=[dict(good[0], name=5, admin={}), good[1]])):
            with self.subTest(str(d)[:90]):
                for p in self.conf.glob("weather.json*"):
                    p.unlink()
                raw = json.dumps(d).encode()
                self.weather.write_bytes(raw)
                for args in (("overview",), ("deepshow", "--no-alerts"), ("here", "status"), ("show",)):
                    r = self.run_io("weather", *args)
                    self.assertFalse("Traceback" in r.stderr and "no fixture" not in r.stderr, r.stderr[-500:])
                self.assertEqual(self.weather.read_bytes(), raw)
                for delta in ("-1", "1"):
                    self.io("weather", "move", "Boston", delta, "--no-alerts")
                self.assertTrue(self.io("weather", "here", "off")["ok"])
                self.assertEqual(self.kept(self.weather), [raw])
                self.assertNotEqual(self.run_io("forecast", "update").stderr.count("Traceback"), 1)

    def test_weather_s_own_cache(self):
        name = [ln for ln in (QS / "weather-io.py").read_text().splitlines() if ln.startswith("DEEP = ")][0].split('"')[1]
        f = self.h / name
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps({"41.88,-87.63,F": 5, "_overview_F": [1], **{"_station_%d" % i: "KLOT" for i in range(30)}}))
        self.assertFalse(self.io("weather", "deepshow", "--no-alerts")["ok"])
        self.assertTrue(self.io("weather", "overview")["ok"])

    def test_reader(self):
        t = self.h / "t.txt"
        t.write_text("text\n")
        raw = json.dumps({"docs": {"/x::1": 5, "/y::1": {"path": "/y", "marks": [1]}}, "folders": 5, "prefs": 5}).encode()
        self.reader.write_bytes(raw)
        for args in (("prefs",), ("shelf",), ("last",), ("save", t, '{"page": 2}'), ("setprefs", '{"size": 30}'), ("addfolder", self.h), ("shelf",)):
            self.assertTrue(self.io("reader", *args)["ok"], args)
        self.assertEqual(self.kept(self.reader), [raw])
        self.assertEqual(json.loads(self.reader.read_text())["docs"]["/y::1"]["marks"], [1])

    def test_agenda_keeps_what_else_is_in_the_file(self):
        self.agenda.write_text(json.dumps(dict(AGENDA, mine={"a": [1]}, version=3)))
        self.assertTrue(self.io("calendar", "add", "New", "2099-05-03")["ok"])
        d = json.loads(self.agenda.read_text())
        self.assertEqual((d["mine"], d["version"], len(d["items"])), ({"a": [1]}, 3, 3))

    def test_an_event_without_a_date(self):
        self.agenda.write_text(json.dumps({"items": [dict(EVENT, due=None)]}))
        was = self.agenda.read_bytes()
        self.assertEqual(self.io("calendar", "save", '{"id": "e1", "title": "x"}'), {"ok": False, "error": "bad date"})
        self.assertEqual(self.agenda.read_bytes(), was)
        self.assertTrue(self.io("calendar", "save", '{"id": "e1", "title": "x", "date": "2099-01-01"}')["ok"])

    def odd(self, f, name, raws, look, do):
        """Looking and changing both work, and exactly one copy of the file as it was is kept."""
        for raw in raws:
            raw = raw if isinstance(raw, bytes) else json.dumps(raw).encode()
            with self.subTest("%s %s" % (f.name, raw[:70])):
                for p in f.parent.glob(f.name + "*"):
                    p.unlink()
                f.write_bytes(raw)
                for args in (*look, *do, *do):
                    self.assertTrue(self.io(name, *args, secs=20)["ok"], args)
                self.assertEqual(self.kept(f), [raw])
                self.assertTrue(self.told(f.name))

    def test_viewer(self):
        whole = [b"5", b"null", b"[1]", b"\xff", b'{"half": [1,', NEST, b"[" * 100000, b'{"x": ' + NEST + b"}"]
        self.odd(self.viewer, "viewer", whole + [dict(VIEWER, **d) for d in ({"slideshow_seconds": 1e999}, {"slideshow_seconds": []}, {"rotations": 5}, {"rotations": {"/a": "x", "/b": 90}}, {"flips": [1]},
                                                                               {"flips": {"/a": [1]}}, {"info_visible": "x"}, {"zoom_mode": {}}, {"last_file": 5})],
                 [("last",), ("stat", self.pic)], [("open", self.pic), ("save", self.pic, "1", "0", "fit", "4", "90", "")])
        self.viewer.write_text(json.dumps(dict(VIEWER, mine=[1])))
        self.io("viewer", "open", self.pic)
        self.assertEqual(json.loads(self.viewer.read_text()), dict(VIEWER, mine=[1], last_file=str(self.pic)))

    def test_photos(self):
        whole = [b"5", b"null", b"[1]", b"\xff", b'{"half": [1,', NEST, b"[" * 100000, b'{"x": ' + NEST + b"}"]
        self.odd(self.photos, "photos", whole + [dict(PHOTOS, **d) for d in ({"roots": 5}, {"roots": "x"}, {"roots": [5, "/a"]}, {"exclude": 5}, {"exclude": [[1], "/p"]}, {"tile": 1e999}, {"tile": "x"},
                                                                               {"import_dir": 5}, {"people_db": [1]}, {"zoom": 5}, {"rail": 7})],
                 [("config",), ("folders",)], [("config", "addroot", self.h / "more"), ("config", "set", "tile", "150")])
        self.photos.write_text(json.dumps(dict(PHOTOS, mine=[1], workers=1e999, roots=[str(self.pic.parent)])))
        self.assertIn('"ok":true', self.run_io("photos", "scan").stdout)
        for k, v in (("tile", "x"), ("tile", "[" * 5000), ("roots", "5"), ("exclude", '"x"')):
            was = self.photos.read_bytes()
            self.assertIs(self.io("photos", "config", "set", k, v)["ok"], False)
            self.assertEqual(self.photos.read_bytes(), was)
        self.assertTrue(self.io("photos", "config", "set", "zoom", "years")["ok"])
        self.assertEqual(json.loads(self.photos.read_text())["mine"], [1])

    def test_archive(self):
        (self.h / "a.zip").write_bytes(b"PK\5\6" + bytes(18))
        self.odd(self.recent, "archive", [b"5", b"null", b"\xff", b'["half', NEST, b"[" * 100000, {"a": 1}, ["/a1.zip", 5, None, ["x"]]], [("recent",)], [("recent", "add", self.h / "a.zip")])
        self.assertEqual(json.loads(self.recent.read_text()), [str(self.h / "a.zip"), "/a1.zip"])

    def test_reminders(self):
        f = self.h / ".local/state/nyxus/reminders.json"
        f.parent.mkdir(parents=True)
        self.agenda.write_text(json.dumps({"items": [{k: v for k, v in EVENT.items() if k != "id"}]}))
        was = self.agenda.read_bytes()
        for raw in (b"[" * 200000, NEST, b'{"a": 1}', b"5", b"null", b"\xff"):
            with self.subTest(raw[:10]):
                f.write_bytes(raw)
                j = self.io("calendar", "migrate")
                self.assertFalse(j["ok"], j)
                self.assertEqual((f.read_bytes(), self.agenda.read_bytes()), (raw, was))
                self.assertTrue(self.io("calendar", "alerts")["ok"])

    def test_nesting_costs_no_time(self):
        for f, name, args in ((self.agenda, "calendar", ("add", "x", "2099-01-01")), (self.weather, "weather", ("here", "off")), (self.pins, "notes", ("pin", self.conf / "notes/b.txt")),
                              (self.cals, "calendar", ("prefs", '{"weekStart": "sun"}'))):
            for raw in (b'{"items": [%s], "places": [%s], "pinned": {"a": %s}, "calendars": [%s]}' % ((NEST,) * 4), b'{"items": [], "calendars": [], "x": ' + b'{"a":' * 5000 + b"1" + b"}" * 5001):
                with self.subTest("%s %d" % (f.name, len(raw))):
                    self.fill()
                    for p in self.conf.rglob("*.corrupt-*"):
                        p.unlink()
                    f.write_bytes(raw)
                    t = time.monotonic()
                    self.assertTrue(self.io(name, *args, secs=20)["ok"])
                    self.assertLess(time.monotonic() - t, 10)
                    self.assertEqual(self.kept(f), [raw])


if __name__ == "__main__":
    unittest.main()
