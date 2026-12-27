#!/usr/bin/env python3
"""T-0148, PRP-0371: clock.json (cities, labels, presets, the focus log, the alarms from before the Reminders store and the
migration stamp) is never replaced by what the Clock had instead because it could not read it.

Not readable: every save is refused, the file stays byte for byte, the answer names it, and saving works again once it can be
read; what was changed in between goes on top of it. Damaged: set aside, named, the newest backup takes its place.

The real clock-io.py in throwaway homes.
Run: python3 -B tests/test_t0148_clock_file.py     (exit 0 = PASS)     T148_TREE=<checkout> tests another tree
"""
import json, os, pathlib, resource, stat, subprocess, sys, tempfile, unittest

TREE = pathlib.Path(os.environ.get("T148_TREE") or pathlib.Path(__file__).resolve().parent.parent)
ALARM = {"h": 7, "m": 30, "label": "Up", "days": [0, 1], "on": True}
CLOCK = {"zones": ["Asia/Tokyo", "Europe/Paris"], "labels": {"Asia/Tokyo": "Aiko"}, "presets": [{"sec": 240, "label": "Tea"}],
         "focus": {"work": 45}, "focusLog": {"2026-12-20": 50, "2026-12-23": 25}, "focusSessions": {"2026-12-23": [{"t": 1, "min": 25, "ok": True}]},
         "focusRun": None, "page": "alarms", "alarms": [], "alarms_legacy": [ALARM], "migrated_apps23": "2026-11-21T10:00:00", "own": 1}
# what a window that never got to read the file starts from
START = {"zones": ["UTC", "Europe/London"], "labels": {}, "presets": [], "focus": {"work": 25}, "focusLog": {}, "focusSessions": {}, "focusRun": None, "page": "world"}


class Clock(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory(prefix="t148-")
        self.addCleanup(t.cleanup)
        self.h = pathlib.Path(t.name)
        self.f = self.h / ".config/nyxus/clock.json"
        self.f.parent.mkdir(parents=True)
        self.rem = self.h / ".local/state/nyxus/reminders.json"
        self.put(CLOCK)

    def put(self, data):
        self.f.unlink(missing_ok=True)
        self.f.write_text(data if isinstance(data, str) else json.dumps(data))

    def io(self, *args, full=False):
        """`full`: nothing can be written, as on a full disk; renaming still works."""
        r = subprocess.run([sys.executable, "-B", str(TREE / "quickshell/clock-io.py"), *args], capture_output=True, text=True, timeout=60, preexec_fn=(lambda: resource.setrlimit(resource.RLIMIT_FSIZE, (0, 0))) if full else None,
                           env={"HOME": str(self.h), "PATH": "/usr/bin", "LANG": "C.UTF-8", "TZ": "UTC", "PYTHONDONTWRITEBYTECODE": "1"})
        self.assertEqual((r.returncode, r.stderr), (0, ""), args)
        return json.loads(r.stdout)

    def now(self):
        return json.loads(self.f.read_text())

    def aside(self, kind="corrupt"):
        return sorted(p.read_text() for p in self.f.parent.glob("clock.json.%s-*" % kind))

    def closed(self):
        if os.getuid() == 0:
            self.skipTest("root reads everything")
        self.f.chmod(0)

    # ── not readable ──
    def test_not_readable_every_save_is_refused(self):
        was = self.f.read_bytes()
        self.closed()
        for args in (("save", json.dumps({"zones": ["UTC"]})), ("save", json.dumps(dict(START, base=START, page="timers"))), ("migrate",), ("migrate", "--dry-run")):
            j = self.io(*args)
            self.assertIs(j["ok"], False, args)
            self.assertIn("~/.config/nyxus/clock.json can not be read", j["error"])
        self.assertEqual(stat.S_IMODE(self.f.stat().st_mode), 0)
        self.f.chmod(0o600)
        self.assertEqual((self.f.read_bytes(), self.aside()), (was, []), "byte for byte, and not set aside: it may be fine tomorrow")

    def test_not_readable_the_window_is_told(self):
        self.closed()
        j = self.io("load")
        self.assertIn("clock.json can not be read", j["unread"])
        self.assertEqual([n["text"] for n in j["notices"]], [j["unread"]])
        self.assertEqual(self.io("ack-notices", j["notices"][0]["file"]), {"ok": True})
        j = self.io("load")
        self.assertEqual(j["notices"], [])
        self.assertIn("unread", j, "seen, but still not what is in the file")
        self.assertEqual(len(self.io("times")["times"]), 4, "the widget shows the usual cities")

    def test_readable_again_the_changes_join_what_is_there(self):
        self.closed()
        new = dict(START, zones=["Europe/London", "America/Chicago"], labels={"America/Chicago": "Sam"}, presets=[{"sec": 60, "label": "Egg"}],
                   focusLog={"2026-12-23": 10}, focusSessions={"2026-12-23": [{"t": 2, "min": 10, "ok": False}]}, base=START)
        self.assertFalse(self.io("save", json.dumps(new))["ok"])
        self.f.chmod(0o600)
        self.assertEqual(self.io("save", json.dumps(new)), {"ok": True})
        self.assertEqual(self.now(), dict(CLOCK, zones=["Asia/Tokyo", "Europe/Paris", "America/Chicago"], labels={"Asia/Tokyo": "Aiko", "America/Chicago": "Sam"},
                         presets=[{"sec": 240, "label": "Tea"}, {"sec": 60, "label": "Egg"}], focusLog={"2026-12-20": 50, "2026-12-23": 35},
                         focusSessions={"2026-12-23": [{"t": 1, "min": 25, "ok": True}, {"t": 2, "min": 10, "ok": False}]}))
        self.assertEqual(self.io("save", json.dumps(dict(START, base=START))), {"ok": True})
        self.assertEqual(self.now()["zones"][:2], CLOCK["zones"], "a window that changed nothing changes nothing")

    def test_a_link_to_a_drive_that_is_not_there(self):
        self.f.unlink()
        self.f.symlink_to(self.h / "drive/clock.json")
        self.assertFalse(self.io("save", json.dumps({"zones": ["UTC"]}))["ok"])
        self.assertTrue(self.f.is_symlink() and not self.f.exists())

    # ── damaged ──
    def test_damaged_with_a_backup(self):
        self.assertTrue(self.io("save", json.dumps({"page": "focus"}))["ok"])         # keeps the good copy as clock.json.bak
        for bad in ('{"zones": ["Asia/To', "[1, 2]", "\0" * 40, "[" * 10000):
            with self.subTest(bad[:12]):
                self.put(bad)
                j = self.io("load")
                self.assertNotIn("unread", j)
                self.assertEqual(j["zones"], CLOCK["zones"], "the backup took its place")
                self.assertTrue(any("clock.json was damaged" in n["text"] and "clock.json.corrupt-" in n["text"] for n in j["notices"]), j["notices"])
                self.assertIn(bad, self.aside())
                self.assertEqual({k: self.now()[k] for k in ("alarms_legacy", "migrated_apps23", "own")}, {k: CLOCK[k] for k in ("alarms_legacy", "migrated_apps23", "own")})

    def test_damaged_and_the_first_to_look_is_a_save(self):
        self.put("{half")
        self.assertEqual(self.io("save", json.dumps({"zones": ["UTC"]})), {"ok": True})
        self.assertEqual((self.aside(), self.now()), (["{half"], {"zones": ["UTC"]}))
        self.assertEqual(len(self.io("load")["notices"]), 1)

    def test_damaged_and_it_can_not_be_set_aside(self):
        if os.getuid() == 0:
            self.skipTest("root writes everywhere")
        self.put("{half")
        self.f.parent.chmod(0o500)
        try:
            self.assertIn("damaged", self.io("load")["unread"])
            self.assertFalse(self.io("save", json.dumps({"zones": ["UTC"]}))["ok"])
        finally:
            self.f.parent.chmod(0o700)
        self.assertEqual(self.f.read_text(), "{half")

    def test_the_widget_changes_nothing(self):
        self.put("{half")
        self.assertTrue(self.io("times")["ok"])
        self.assertEqual((self.f.read_text(), self.aside()), ("{half", []))

    def test_an_entry_of_the_wrong_kind(self):
        odd = json.dumps(dict(CLOCK, labels=[1], alarms="x"))
        self.put(odd)
        j = self.io("load")
        self.assertNotIn("labels", j)
        self.assertEqual((j["zones"], j["alarms"]), (CLOCK["zones"], []))
        self.assertTrue(self.io("save", json.dumps({"page": "world"}))["ok"])
        self.assertEqual(self.aside("kept"), [odd], "one copy of the whole file is kept")
        self.assertEqual(self.now()["alarms_legacy"], [ALARM])

    def test_entries_inside_that_nobody_can_use(self):
        odd = json.dumps(dict(CLOCK, zones=[1, {"a": 1}, "Asia/Tokyo"], labels={"UTC": 5, "Asia/Tokyo": "Aiko"}, presets=[1, None, {"sec": 60, "label": "Egg"}],
                              focusLog={"2026-12-20": 50, "2026-12-23": "x"}, focusSessions={"2026-12-23": 5}))
        self.put(odd)
        j = self.io("load")
        self.assertEqual([j[k] for k in ("zones", "labels", "presets", "focusLog", "focusSessions")],
                         [["Asia/Tokyo"], {"Asia/Tokyo": "Aiko"}, [{"sec": 60, "label": "Egg"}], {"2026-12-20": 50}, {}])
        self.assertIn("clock.json.kept-", str(j["notices"]))
        self.assertTrue(self.io("save", json.dumps({k: j[k] for k in ("zones", "labels", "presets", "focusLog")}))["ok"])
        self.assertEqual(self.aside("kept"), [odd])

    def test_damaged_and_its_backup_can_not_be_put_back(self):
        bak = self.f.with_name("clock.json.bak")
        bak.write_text(json.dumps(CLOCK))
        self.put("{half")
        self.assertFalse(self.io("migrate", full=True)["ok"])                       # what the shell runs at its start
        self.assertEqual((self.aside(), self.f.read_text()), (["{half"], "{half"), "a copy, and it stays in its place until something good goes there")
        self.assertIn("could not be put back", self.io("load", full=True)["unread"])
        self.assertFalse(self.io("save", json.dumps({"zones": ["UTC"]}), full=True)["ok"])
        j = self.io("load")                                                         # there is space again
        self.assertNotIn("unread", j)
        self.assertEqual((j["zones"], self.now()), (CLOCK["zones"], CLOCK))
        for page in ("world", "timers"):
            self.assertEqual(self.io("save", json.dumps({"page": page})), {"ok": True})
        self.assertEqual(self.now(), dict(CLOCK, page="timers"))
        self.assertEqual(json.loads(bak.read_text())["labels"], CLOCK["labels"])

    def test_damaged_while_a_window_has_a_newer_list(self):
        self.f.with_name("clock.json.bak").write_text(json.dumps(dict(CLOCK, zones=["UTC"], page="world")))
        self.put("{half")
        held = {k: CLOCK[k] for k in ("zones", "labels", "presets", "focus", "focusLog", "focusSessions", "focusRun", "page")}
        j = self.io("load", json.dumps(held))                                       # the window is opened again
        self.assertEqual((j["zones"], j["page"], self.now(), self.aside()), (CLOCK["zones"], "alarms", CLOCK, ["{half"]))
        self.assertEqual(self.io("load", json.dumps(dict(held, zones=["UTC"])))["zones"], CLOCK["zones"], "a good file is what counts")

    def test_a_link_stays_a_link(self):
        real = self.h / "dots/my-clock.json"
        real.parent.mkdir()
        self.f.rename(real)
        self.f.symlink_to(real)
        self.assertTrue(self.io("save", json.dumps({"page": "world"}))["ok"])
        self.assertEqual((self.f.is_symlink(), json.loads(real.read_text())), (True, dict(CLOCK, page="world")))
        real.write_text("{half")
        self.assertEqual(self.io("load")["zones"], CLOCK["zones"])
        self.assertEqual((self.f.is_symlink(), json.loads(real.read_text()), self.aside(), [p.name for p in real.parent.iterdir()]), (True, CLOCK, ["{half"], ["my-clock.json"]))

    def test_no_file_next_to_a_set_aside_one(self):
        self.f.rename(self.f.with_name("clock.json.bak"))
        self.f.with_name("clock.json.corrupt-2026-12-01").write_text("{half")
        self.assertEqual(self.io("save", json.dumps({"page": "world"})), {"ok": True})
        self.assertEqual(self.now(), dict(CLOCK, page="world"))

    # ── the alarms ──
    def test_old_alarms_nobody_can_use(self):
        good = {"h": 8, "m": 0, "label": "Good"}
        for bad in ({"h": 7, "m": 30, "days": 5}, {"h": 7, "m": 30, "days": ["x"]}, {"h": 1e999, "m": 0}, {"h": [1], "m": {}}, 5, None, [[]]):
            with self.subTest(str(bad)):
                for p in [*self.f.parent.glob("clock.json*"), *(self.rem.parent.glob("reminders.json*") if self.rem.parent.exists() else [])]:
                    p.unlink()
                raw = json.dumps({"zones": ["UTC"], "alarms": [bad, good]})
                self.put(raw)
                j = self.io("migrate")
                self.assertEqual((j["ok"], j["migrated"]), (True, 1), j)
                self.assertIn("1 of your old alarms could not be used", j["note"])
                self.assertEqual((self.aside("kept"), [i["text"] for i in json.loads(self.rem.read_text())]), ([raw], ["Good"]))
                self.assertEqual((self.now()["alarms"], len(self.now()["alarms_legacy"])), ([], 2))
                self.assertNotIn("note", self.io("migrate"), "said once")
        self.put({"alarms": [{"h": 9, "m": 0, "label": "\ud800", "days": [0, "x", 2]}]})
        self.assertEqual(self.io("migrate")["migrated"], 1)
        self.assertEqual(json.loads(self.rem.read_text())[-1]["days"], [0, 2])

    def test_the_migration(self):
        self.put({"zones": ["UTC"], "alarms": [ALARM, "?"], "own": 1})
        before = self.f.read_text()
        self.assertEqual(self.io("migrate", "--dry-run")["migrated"], 1)
        self.assertEqual(self.f.read_text(), before)
        self.closed()
        self.assertFalse(self.io("migrate")["ok"])
        self.assertFalse(self.rem.exists())
        self.f.chmod(0o600)
        self.assertEqual(self.io("migrate")["migrated"], 1)
        d = self.now()
        self.assertEqual((d["alarms"], d["alarms_legacy"], d["own"], bool(d["migrated_apps23"])), ([], [ALARM, "?"], 1, True))
        self.assertEqual([i["text"] for i in json.loads(self.rem.read_text())], ["Up"])
        self.assertTrue(self.io("save", json.dumps({"zones": ["Asia/Tokyo"]}))["ok"])
        self.assertEqual(self.now(), dict(d, zones=["Asia/Tokyo"]))

    def test_the_backup_from_before_the_migration_brings_no_alarm_back(self):
        self.put({"zones": ["Asia/Tokyo"], "alarms": [ALARM]})
        self.assertEqual(self.io("migrate")["migrated"], 1)
        self.rem.write_text("[]")                                                   # and then it was deleted
        self.put("{half")
        self.f.with_name("clock.json.bak").unlink()                                 # only clock.json.bak-apps23 is left
        self.assertEqual(self.io("migrate")["migrated"], 0)
        self.assertEqual(json.loads(self.rem.read_text()), [])
        d = self.now()
        self.assertEqual((d["zones"], d["alarms"], d["alarms_legacy"]), (["Asia/Tokyo"], [], [ALARM]))
        self.assertEqual(self.io("migrate")["migrated"], 0)

    def test_everyday(self):
        self.f.unlink()
        j = self.io("load")
        self.assertEqual((j["notices"], len(j["zones"]), "unread" in j), ([], 4, False))
        self.assertTrue(self.io("save", json.dumps({"zones": ["UTC"]}))["ok"])
        self.assertEqual(self.now(), {"zones": ["UTC"]})
        self.put(CLOCK)
        self.assertEqual(self.io("load")["focusSessions"], CLOCK["focusSessions"], "the window writes them back, so it has to get them")


if __name__ == "__main__":
    unittest.main()
