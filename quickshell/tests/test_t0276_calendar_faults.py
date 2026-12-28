#!/usr/bin/env python3
"""T-0276: Calendar never shows what it could not read as "nothing there", and says when something was not saved.

1. calendar-io.py: with agenda.json or calendars.json unreadable no question about the events is answered "ok", no answer
   carries an empty list, a day count or a 0, and the files stay as they are. A subscribed calendar whose copy can not be
   read has no count and says why; an export that would lack it is refused; no alert is taken away.
2. The REAL window in a sealed room (t0265_room.py), its helper dead, talking nonsense, hanging or missing: the month, the
   day, the week, the agenda, the year and the search say "not read"; hiding, moving, undo and preferences go back and say
   so; saving ends; two events at the same hour take it once.
3. Reader: at the end of a document no "1 min" is left.
Run: python3 -B tests/test_t0276_calendar_faults.py [io|room|reader]          T276_QS=<quickshell folder> tests another tree
"""
import json, os, pathlib, subprocess, sys, tempfile, time
from datetime import datetime, timedelta, timezone

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(os.environ.get("T276_QS", HERE.parent)).resolve()
sys.path.insert(0, str(HERE))
off = 12 - datetime.now(timezone.utc).hour          # noon-ish wherever this runs: "today" keeps a past and a future
os.environ["TZ"] = "ROOM%+d" % -off
time.tzset()
from t0265_room import Room  # noqa: E402

want = set(sys.argv[1:]) or {"io", "room", "reader"}
bad = 0


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:500]), flush=True)


today = datetime.now().replace(minute=0, second=0, microsecond=0)
day = lambda n: (today + timedelta(days=n)).strftime("%Y-%m-%d")          # noqa: E731
A, B = day(-20), day(40)


def helper_part():
    print("== 1. the helper")
    with tempfile.TemporaryDirectory() as t:
        home = pathlib.Path(t)
        conf, subs = home / ".config/nyxus", home / ".local/state/nyxus/calendar-subs"
        conf.mkdir(parents=True)
        subs.mkdir(parents=True)
        env = {"HOME": t, "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "TZ": os.environ["TZ"], "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"}

        def io(*a):
            r = subprocess.run([sys.executable, "-B", str(QS / "calendar-io.py"), *a], env=env, capture_output=True, text=True, timeout=60)
            try:
                return json.loads(r.stdout)
            except ValueError:
                return {"said": r.stdout + r.stderr}
        agenda, cals = conf / "agenda.json", conf / "calendars.json"
        ok(io("save", json.dumps({"title": "Lunch", "date": day(1), "alerts": [10]})).get("ok"), "an invented event is kept")
        cals.write_text(json.dumps({"calendars": [{"id": "t", "name": "Team", "sub": {"url": "https://x.invalid/a.ics", "last": day(-1) + "T10:00:00"}}], "prefs": {"weekStart": "sun"}}))
        (subs / "t.json").write_text(json.dumps({"items": [{"id": "sub:t:1", "title": "Match", "due": day(2) + "T10:00", "calendar": "t"}]}))
        asks = (("range", A, B), ("counts", A, B), ("search", "Lunch"), ("calendars",), ("export-preview", '{"all": true}'), ())
        ok(all(io(*a).get("ok") for a in asks), "with every file there each question is answered")
        for f in (agenda, cals):
            was = f.read_bytes()
            f.chmod(0)
            for a in asks:
                j = io(*a)
                nought = [k for k in ("events", "days", "count", "total") if k in j] + [c for c in j.get("calendars", []) if not isinstance(c, dict) or c.get("count") is not None]
                ok(j.get("ok") is False and f.name in j.get("error", "") and not nought, "%s unreadable: %s says so and claims nothing" % (f.name, " ".join(a[:1]) or "no word at all"), j)
            f.chmod(0o600)
            ok(f.read_bytes() == was, f.name + " is as it was")
        agenda.chmod(0)
        j = io("range", A, B)
        ok(j.get("prefs", {}).get("weekStart") == "sun" and [c["name"] for c in j.get("calendars", [])] == ["My calendar", "Team"], "with only the events unreadable the calendars and preferences are still told", j)
        agenda.chmod(0o600)
        raw = (subs / "t.json").read_bytes()
        count = lambda: {c["id"]: (c["count"], bool(c.get("unread"))) for c in io("range", A, B)["calendars"]}          # noqa: E731
        ok(count() == {"my": (1, False), "t": (1, False)}, "a subscribed calendar that can be read is counted", count())
        for how in ("unreadable", "damaged", "gone"):
            if how == "unreadable":
                (subs / "t.json").chmod(0)
            elif how == "damaged":
                (subs / "t.json").write_bytes(b"{half")
            else:
                (subs / "t.json").rename(subs / "moved-aside")
            ok(count() == {"my": (1, False), "t": (None, True)}, "a subscribed calendar whose copy is %s has no count, and says why" % how, count())
            ok(io("export-ics", str(home / "o.ics"), '{"all": true}').get("ok") is False and not (home / "o.ics").exists(), "no export leaves it out in silence (%s)" % how)
            ok(io("export-preview", '{"calendar": "my"}').get("count") == 1, "an export it does not belong to goes ahead (%s)" % how)
            ok(io("alerts").get("complete") is False, "no alert is taken away because its event is not seen (%s)" % how)
            if how != "gone":
                (subs / "t.json").chmod(0o600)
                (subs / "t.json").write_bytes(raw)


def has(said, step, *words):
    t = " \n ".join((said.get(step) or {}).get("texts", [])).lower()
    return bool(t) and all(w.lower() in t for w in words)


def save(room, title, n, start="", end="", **k):
    p = {"title": title, "date": day(n), "allDay": not start, "category": "General", **k}
    if start:
        p.update(start=start, end=end)
    r = room.helper("calendar-io.py", "save", json.dumps(p))
    ok('"ok": true' in r.stdout, "the helper keeps the invented event " + title, r.stdout + r.stderr)


NONE = ("nothing on this day", "nothing in the next", "no events match", "no timed events", "0 results")
MODE = lambda m, only=".": "printf %%s '%s' > $ST/only; printf %%s %s > $ST/mode" % (only, m)          # noqa: E731
FAST = "win.patience = 1500; win.patienceNet = 1500; "          # an answer that does not come is given up soon
SIZE = "1280x800"


def room_part():
    print("== 2. the window, from the first moment on")
    for mode, sh in (("dead", MODE("dead")), ("garbage", MODE("garbage")), ("hang", MODE("hang")), ("missing", "mv $(command -v python3) $ST/away")):
        room = Room(QS, opened=FAST + "Bus.calendarOpen = true")
        try:
            save(room, "Lunch", 0, "22:00", "23:00")
            back = MODE("ok") if mode != "missing" else "mv $ST/away ${PATH%%:*}/python3"
            if mode != "missing":
                (room.st / "mode").write_text(mode)
            else:
                (room.bin / "python3").rename(room.st / "away")
            fault = "win.readFault !== ''"
            steps = [{"n": "first", "size": SIZE, "js": "win.refresh()", "hold": 2600, "until": fault, "most": 8000, "get": "({ n: win.countText(win.calendars[0].count), known: win.stageKnown, jobs: win.jobsOn })"}]
            for v in ("week", "day", "agenda", "year"):
                steps.append({"n": v, "js": "win.view = '%s'" % v, "hold": 2600, "until": fault, "most": 8000})
            steps += [{"n": "search", "js": "win.view = 'month'; win.query = 'Lunch'", "hold": 2600, "until": "!win.searchBusy", "most": 8000, "get": "win.searchFault"},
                      {"n": "back", "sh": back, "js": "win.patience = 30000; win.clearSearch(); win.readAgain()", "hold": 600, "until": "win.stageKnown && win.readFault === '' && win.events.length > 0", "most": 15000,
                       "get": "({ n: win.countText(win.calendars[0].count), jobs: win.jobsOn })"},
                      {"n": "found", "js": "win.query = 'Lunch'", "hold": 600, "until": "!win.searchBusy", "most": 15000, "get": "win.found.length"}]
            said = room.run(steps, secs=120)
            ok(room.done(), mode + ": every step is walked", room.log[-600:])
            for v in ("first", "week", "day", "agenda", "year"):
                t = " \n ".join((said.get(v) or {}).get("texts", ["0 results"])).lower()
                ok("could not be read" in t and not any(w in t for w in NONE), "%s: %s says that it was not read, and claims nothing" % (mode, "the month" if v == "first" else "the " + v), [x for x in NONE if x in t] or t[:300])
            g = (said.get("first") or {}).get("got") or {}
            ok(g.get("n") == "–" and g.get("known") is False and g.get("jobs") == 0, mode + ": no 0 is counted, and nothing goes on waiting", g)
            ok(has(said, "search", "was not searched", "did not work") and not has(said, "search", "no events match"), mode + ": the search says that it did not work", (said.get("search") or {}).get("texts", [])[:60])
            g = (said.get("back") or {}).get("got") or {}
            ok(g == {"n": "1", "jobs": 0} and has(said, "back", "Lunch") and not has(said, "back", "could not be read"), mode + ": once the helper is back everything is there, and nothing else is said", g)
            ok((said.get("found") or {}).get("got") == 1, mode + ": and the search finds it")
            ok(not room.errors(), mode + ": no complaint from the engine", room.errors()[:4])
        finally:
            room.close()

    print("== 3. the window, when a change is not saved")
    room = Room(QS)
    try:
        room.helper("calendar-io.py", "cal-save", json.dumps({"name": "Work", "colour": "azure"}))
        save(room, "Long", 0, "20:00", "22:00")
        save(room, "Within", 0, "20:30", "21:30")
        save(room, "Across", 0, "21:00", "23:00")
        work = json.loads(room.helper("calendar-io.py", "calendars").stdout)["calendars"][1]["id"]
        room.home.joinpath("work").write_text(work)
        ev = "win.events.filter(function (e) { return e.title === '%s'; })[0]"
        close = "win.askSheet.pick(''); "
        seen = "({ s: win.askSheet.shown ? win.askSheet.title : '', b: win.askSheet.body, cal: win.calendars.map(function (c) { return c.visible; }), hid: win.events.some(function (e) { return e.calHidden; }), wn: win.prefs.weekNums, undo: win.undoText, jobs: win.jobsOn, saving: win.edSaving, dlg: win.dlg, err: win.edError })"
        steps = [{"n": "hours", "size": SIZE, "hold": 700, "until": "win.stageKnown && win.vis.length >= 3", "most": 20000,
                  "get": "({ h: win.bookedHours(win.selYear, win.selMonth, win.selDay), line: win.loadLine.v.reduce(function (a, b) { return a + b; }, 0) })"}]

        def fail(n, only, js, mode="dead"):
            steps.append({"n": n, "sh": MODE(mode, only), "js": FAST + js, "hold": 500, "until": "win.jobsOn === 0 && win.readFault === ''", "most": 9000, "get": seen})
            steps.append({"n": n + " closed", "sh": MODE("ok"), "js": close, "hold": 400, "get": seen})
        fail("hide", "cal-show", "win.setCalVisible('my', false)")
        fail("only", "cal-show", "win.showOnly('%s')" % work, "hang")
        fail("mute", "cal-save", "win.setMuted('my', true)", "garbage")
        fail("prefs", " prefs ", "win.savePrefs({ weekNums: true })")
        fail("move", " save ", "win.moveToCalendar(%s, '%s')" % (ev % "Long", work))
        steps.append({"n": "moved", "js": "win.moveToCalendar(%s, '%s')" % (ev % "Long", work), "hold": 500, "until": "win.jobsOn === 0 && win.undoText !== ''", "most": 15000, "get": seen})
        fail("undo", " restore ", "win.performUndo()", "hang")
        steps.append({"n": "undone", "js": "win.performUndo()", "hold": 500, "until": "win.jobsOn === 0 && (%s).calendar === 'my'" % (ev % "Long"), "most": 15000, "get": "(%s).calendar" % (ev % "Long")})
        fail("saving", " save ", "win.openNew(); win.edTitle = 'New one'; win.saveDialog()", "hang")
        steps.append({"n": "saved", "sh": MODE("ok"), "js": "win.patience = 30000; win.saveDialog()", "hold": 500, "until": "win.jobsOn === 0 && !win.dlg && win.events.some(function (e) { return e.title === 'New one'; })", "most": 15000, "get": "({ n: win.events.filter(function (e) { return e.title === 'New one'; }).length, saving: win.edSaving })"})
        steps.append({"n": "dead with a month on show", "sh": MODE("dead"), "js": "win.refresh()", "hold": 600, "until": "win.readFault !== ''", "most": 9000, "get": "({ n: win.events.length, known: win.stageKnown })"})
        said = room.run(steps, secs=150)
        ok(room.done(), "every step is walked", room.log[-600:])
        g = lambda n: (said.get(n) or {}).get("got") or {}          # noqa: E731
        ok(g("hours").get("h") == "3" and abs(g("hours").get("line", 0) - 3) < 1e-6, "20 to 22, 20:30 to 21:30 and 21 to 23 are three hours, not five", g("hours"))
        for n, title in (("hide", "Could not save"), ("only", "Could not save"), ("mute", "Could not save"), ("prefs", "Could not save"), ("move", "Could not move it"), ("undo", "Could not undo")):
            ok(g(n).get("s") == title and "did not answer" in g(n).get("b", ""), "%s: the window says that nothing was saved" % n, g(n))
            ok(g(n).get("cal") == [True, True] and g(n).get("hid") is False and g(n).get("wn") is False, "%s: and shows what is stored" % n, g(n))
        ok(g("moved").get("undo") == "Moved to Work" and g("undo closed").get("undo") == "Moved to Work", "an undo that failed can be tried again", g("undo closed"))
        ok((said.get("undone") or {}).get("got") == "my", "and then it is undone", said.get("undone"))
        ok(g("saving").get("saving") is False and g("saving").get("dlg") is True and "did not answer" in g("saving").get("err", ""), "a save without an answer ends, the event stays in the editor and it is said", g("saving"))
        ok(g("saved") == {"n": 1, "saving": False}, "and then it is saved, once", g("saved"))
        last = "dead with a month on show"
        ok(g(last).get("n", 0) >= 4 and g(last).get("known") is True and has(said, last, "could not be read again", "these are from", "Within"), "a month that was read stays on show, with the time it is from", (said.get(last) or {}).get("texts", [])[:80])
        ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
        kept = json.loads((room.home / ".config/nyxus/agenda.json").read_text())["items"]
        ok(sorted(i["title"] for i in kept) == ["Across", "Long", "New one", "Within"], "nothing is lost and nothing is there twice", [i["title"] for i in kept])
    finally:
        room.close()

    print("== 4. a file that can not be read, and a subscribed calendar whose copy can not")
    for f in ("agenda", "sub"):
        room = Room(QS)
        try:
            save(room, "Lunch", 0, "22:00", "23:00")
            conf = room.home / ".config/nyxus"
            conf.joinpath("calendars.json").write_text(json.dumps({"calendars": [{"id": "t", "name": "Team", "sub": {"url": "https://x.invalid/a.ics", "last": day(0) + "T10:00:00"}}]}))
            subs = room.home / ".local/state/nyxus/calendar-subs"
            subs.mkdir(parents=True)
            subs.joinpath("t.json").write_text(json.dumps({"items": [{"id": "sub:t:1", "title": "Match", "due": day(1) + "T10:00", "calendar": "t"}]}))
            target = conf / "agenda.json" if f == "agenda" else subs / "t.json"
            raw = target.read_bytes()
            target.chmod(0)
            said = room.run([{"n": "it", "size": SIZE, "hold": 1500, "until": "win.calendars.length === 2 && (win.readFault !== '' || win.lostSubs.length > 0)", "most": 15000,
                              "get": "({ n: win.calendars.map(function (c) { return win.countText(c.count); }), ask: win.askSheet.shown ? win.askSheet.title : '' })"},
                             {"n": "later", "js": "win.askSheet.pick(''); win.shift(1)", "hold": 1500, "until": "win.jobsOn === 0", "most": 6000, "quiet": True, "get": "[win.askSheet.shown, win.readFault !== '']"}], secs=60)
            target.chmod(0o600)
            if f == "agenda":
                ok((said.get("later") or {}).get("got") == [False, True], "put off, the message does not come back at every look", said.get("later"))
            g = (said.get("it") or {}).get("got") or {}
            if f == "agenda":
                ok(has(said, "it", "could not be read", "agenda.json") and g == {"n": ["–", "–"], "ask": "A saved file could not be read"}, "agenda.json unreadable: the month says so and names it, no calendar counts 0", g)
            else:
                ok(has(said, "it", "“Team” are missing", "Lunch") and g.get("n") == ["1", "–"], "the month says that Team's events are missing, and shows the others", g)
            ok(target.read_bytes() == raw, "the file is as it was")
            ok(room.done() and not room.errors(), "no complaint from the engine", room.errors()[:4])
        finally:
            room.close()


def reader_part():
    print("== 5. Reader at the end of a document")
    room = Room(QS, app="Reader", opened="Bus.readerOpen = true")
    try:
        d = room.home / "Books"
        d.mkdir()
        (d / "long.txt").write_text("Title: long\n\n" + "\n\n".join(" ".join(["word"] * 100) + "." for _ in range(170)))          # the last chapter is longer than the window
        room.helper("reader-io.py", "addfolder", d)
        look = "({ p: win.progress, left: win.timeLeft })"
        said = room.run([{"n": "half", "size": SIZE, "hold": 1500, "until": "win.books.length === 1", "most": 15000, "quiet": True},
                         {"n": "open", "js": "win.openBook(win.books[0])", "hold": 1200, "until": "win.hasDoc && win.totalChars > 0", "most": 15000, "get": look},
                         {"n": "end", "js": "win.goPercent(1)", "hold": 1500, "until": "win.timeLeft === ''", "most": 5000, "get": look},
                         {"n": "settled", "hold": 1500, "get": look}, {"n": "larger", "js": "win.setPref('size', 24)", "hold": 2000, "get": look},
                         {"n": "up", "js": "win.goPercent(0.5)", "hold": 1500, "get": look}, {"n": "smaller", "js": "win.setPref('size', 19)", "hold": 2000, "get": look}], secs=100)
        ok(room.done(), "every step is walked", room.log[-600:])
        g = (said.get("open") or {}).get("got") or {}
        ok(" min" in str(g.get("left")), "at the start the time left is told", g)
        g = (said.get("end") or {}).get("got") or {}
        t = " \n ".join((said.get("end") or {}).get("texts", ["1 min left"]))
        ok(g.get("p", 0) > 0.98 and g.get("left") == "" and "1 min" not in t and "Time left".upper() not in t.upper(), "at the end nothing is left", g)
        for n in ("settled", "larger"):
            g = (said.get(n) or {}).get("got") or {}
            ok(g.get("left") == "" and g.get("p", 0) > 0.97, n + ": the end stays the end", g)
        for n in ("up", "smaller"):
            g = (said.get(n) or {}).get("got") or {}
            ok(" min" in str(g.get("left")) and abs(g.get("p", 0) - 0.5) < 0.03, n + ": in the middle the place stays", g)
        ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
    finally:
        room.close()


if "io" in want:
    helper_part()
if "room" in want:
    room_part()
if "reader" in want:
    reader_part()
print("test_t0276_calendar_faults: " + ("%d FAILED" % bad if bad else "all passed"))
sys.exit(1 if bad else 0)
