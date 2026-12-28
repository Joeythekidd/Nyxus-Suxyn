#!/usr/bin/env python3
"""T-0265: Calendar's and Reader's new drawings say what is there, and nothing when there is nothing.

The REAL window in a sealed room (t0265_room.py), at the three sizes that matter, with invented events:
  - the line in the toolbar has one figure a day, and they are the hours the events really take
  - the day's drawing has one block for each timed event, at its minutes; overlapping ones in lanes of their own
  - the second figure of the day card is the time left until (or in) the event the helper gave
  - categories are measured against the fullest one
  - an empty calendar draws no line, no block, no figure
  - Reader's shelf of spines: as tall as a book is long, lit as far as it is read, an outline for a length nobody knows
  - Reader's large figure in the sidebar is the window's own place in the document
  - nothing stands outside the window, no view makes the engine complain
A window that cannot be drawn is a failure, not a skip.
"""
import json, os, pathlib, re, sys, time
from datetime import datetime, timedelta, timezone

QS = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(QS / "tests"))
# noon-ish wherever and whenever this runs: "today" keeps a past and a future
off = 12 - datetime.now(timezone.utc).hour
os.environ["TZ"] = "ROOM%+d" % -off
time.tzset()
from t0265_room import REAL, Room

bad = 0


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:400]), flush=True)


def lint(name):
    return (QS / name).read_text() if (QS / name).exists() else ""


today = datetime.now().replace(minute=0, second=0, microsecond=0)
mins = lambda h, m=0: h * 60 + m


def save(room, title, day, start="", end="", **k):
    p = {"title": title, "date": (today + timedelta(days=day)).strftime("%Y-%m-%d"), "allDay": not start, "category": "General", **k}
    if start:
        p.update(start=start, end=end)
    r = room.helper("calendar-io.py", "save", json.dumps(p))
    if '"ok": true' not in r.stdout:
        ok(False, "the helper keeps the invented event " + title, r.stdout + r.stderr)


print("== 1. the pieces are part of the shell")
reg = lint("qmldir")
for n in ("CalStrip", "CalTrend", "ReaderSpines", "ReaderPlace"):
    ok(re.search(r"^%s\s+1\.0\s+%s\.qml$" % (n, n), reg, re.M) is not None and lint(n + ".qml") != "", n + " is there and registered")
    ok(not re.search(r'"#[0-9A-Fa-f]{6,8}"|Math\.random|Timer|running: true', lint(n + ".qml") or "Timer"), n + " takes its colours from the Theme and draws only what it is given")

print("== 2. a filled calendar")
# without wlr-randr the room has one size, cage's own; everything else is checked the same
SIZES = ("980x640", "1280x800", "1920x1200") if REAL["wlr-randr"] else ("1280x720",)
if not REAL["wlr-randr"]:
    print("note  no wlr-randr here: only cage's own size, 1280x720, is looked at", flush=True)
VIEWS = ("month", "week", "day", "agenda", "year")
room = Room(QS)
try:
    # three today, two of them at once; one that runs now is not among them: 23:00 is always ahead, 0:30 always over
    save(room, "Early bird", 0, "00:30", "01:30")
    save(room, "Late one", 0, "22:00", "23:30", category="Work", location="Room 2")
    save(room, "Beside it", 0, "23:00", "23:45", category="Work")
    save(room, "Whole day", 0)
    steps = [{"n": "open", "hold": 700, "size": SIZES[-1], "until": "win.vis.length >= 4", "most": 20000, "quiet": True,
              "get": "({ line: win.loadLine, hours: win.weekHours, day: win.now.getDate(), spans: win.daySpans.map(function (x) { return [x.s, x.e, x.lane, x.lanes, x.over]; }),"
                     " next: win.nextEvent ? [win.nextEvent.ev.title, win.nextEvent.mins, win.nextEvent.state, win.now.getHours() * 60 + win.now.getMinutes()] : null,"
                     " parts: [45, 60, 92, 1440, 4400].map(function (m) { return win.spanParts(m).map(function (p) { return p.n + ' ' + p.u; }).join(' '); }), dim: win.daysInMonth(win.viewYear, win.viewMonth) })"}]
    for s in SIZES:
        for v in VIEWS:
            steps.append({"n": s + " " + v, "size": s, "js": "win.view = '%s'" % v, "hold": 500 if v != "year" else 900, "get": "({ out: outside(), w: win.width })"})
    said = room.run(steps, secs=150)
    ok(room.done(), "the window is drawn and every step is walked", room.log[-600:])
    g = (said.get("open") or {}).get("got") or {}
    line = g.get("line") or {"v": [], "now": None}
    ok(len(line["v"]) == g.get("dim") and line["now"] == g.get("day", 0) - 1, "the line has a figure for each day of the month and its dot on today", line)
    # 1 h, and 22:00 to 23:45 (the two that overlap take their common half hour once, T-0276), to a tenth of an hour
    ok(line["v"] and abs(sum(line["v"]) - line["v"][line["now"]]) < 1e-6 and abs(line["v"][line["now"]] - 2.75) <= 0.051, "and it is the hours of today's events, with nothing on the other days", line)
    ok(sorted(x[:2] for x in g.get("spans", [])) == [[30, 90], [mins(22), mins(23, 30)], [mins(23), mins(23, 45)]], "the day's drawing has a block for each timed event at its own minutes", g.get("spans"))
    lanes = {tuple(x[:2]): x[2:] for x in g.get("spans", [])}
    a, b = lanes.get((1320, 1410)), lanes.get((1380, 1425))
    ok(bool(a and b) and a[1] == b[1] == 2 and a[0] != b[0] and lanes[(30, 90)][:2] == [0, 1], "two at once stand one over the other, one alone has the whole height", lanes)
    ok(bool(a) and lanes[(30, 90)][2] is True and a[2] is False, "what is over is told apart from what is ahead")
    nx = g.get("next") or ["", 0, "", 0]
    ok(nx[0] == "Late one" and nx[2] == "next" and abs(nx[1] - (mins(22) - nx[3])) <= 1, "the second figure is the time until the next event", nx)
    ok(g.get("parts") == ["45 min", "1 h", "1 h 32 min", "1 day", "3 days"], "a length of time is written as figures with their units", g.get("parts"))
    for s in SIZES:
        for v in VIEWS:
            r = said.get(s + " " + v) or {}
            ok(bool(r) and r["got"] and not r["got"]["out"] and 0 <= int(s.split("x")[0]) - r["got"]["w"] <= 12, "%s at %s: nothing stands outside the window" % (v, s), r.get("got"))
    ok("HOURS A DAY" in [t.upper() for t in (said.get(SIZES[-1] + " month") or {}).get("texts", [])], "the line says what it measures")
    ok(room.done() and not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    room.close()

print("== 3. an empty calendar claims nothing")
room = Room(QS)
try:
    said = room.run([{"n": "empty", "size": SIZES[-1], "hold": 2500, "get": "({ sum: win.loadLine.v.reduce(function (a, b) { return a + b; }, 0), spans: win.daySpans.length, next: win.nextEvent })"}], secs=60)
    r = said.get("empty") or {}
    ok(room.done() and r.get("got") == {"sum": 0, "spans": 0, "next": None}, "no hours, no block, no next event", r.get("got") or room.log[-400:])
    up = [t.upper() for t in r.get("texts", ["HOURS A DAY"])]
    ok(not any(t in up for t in ("HOURS A DAY", "NEXT IN", "TIME LEFT")), "and neither the line nor the figure is shown")
    ok(room.done() and not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    room.close()


print("== 4. Reader: the shelf and the place")


def reader():
    return Room(QS, app="Reader", opened="Bus.readerOpen = true")


FIND = "var named = function (n) { var r = []; walk(function (it) { if (it.objectName === n) r.push(it); }); return r; }; "
room = reader()
try:
    d = room.home / "Books"
    d.mkdir()
    words = {"long.txt": 24000, "short.txt": 6000, "read.txt": 12000}
    for n, w in words.items():
        (d / n).write_text("Title: %s\n\n" % n[:-4] + "\n\n".join(" ".join(["word"] * 100) + "." for _ in range(w // 100)))
    (d / "unopened.txt").write_text("Title: unopened\n\nNobody has read this.\n")
    room.helper("reader-io.py", "addfolder", d)
    for n, p in (("long.txt", 0.5), ("short.txt", 0.25), ("read.txt", 1.0)):
        room.helper("reader-io.py", "info", d / n)
        room.helper("reader-io.py", "save", d / n, json.dumps({"progress": p, "pos": {"ch": 0, "off": 0}, **({"finished": True} if p == 1 else {})}))
    big = SIZES[-1]
    spines = "(function () { " + FIND + "return named('spine').map(function (s) { return [s.modelData.title, s.height, s.known, s.read]; }); })()"
    said = room.run([{"n": "shelf", "size": big, "hold": 1200, "until": "win.books.length === 4", "most": 15000, "get": "({ sp: " + spines + ", out: outside(), up: win.height })"},
                     {"n": "small", "size": SIZES[0], "hold": 900, "get": "({ out: outside() })"},
                     {"n": "book", "size": big, "js": "win.openBook(win.books.filter(function (b) { return b.title === 'long'; })[0])", "hold": 1500, "until": "win.hasDoc && win.totalChars > 0", "most": 15000,
                      "get": "({ out: outside(), p: Math.round(100 * win.progress) })"},
                     {"n": "on", "js": "win.goPercent(0.6)", "hold": 1500, "get": "({ out: outside(), p: Math.round(100 * win.progress), left: win.timeLeft })"}], secs=120)
    ok(room.done(), "the window is drawn and every step is walked", room.log[-600:])
    g = (said.get("shelf") or {}).get("got") or {}
    sp = {x[0]: x[1:] for x in g.get("sp", [])}
    if g.get("up", 0) >= 1000 or sp:
        ok(set(sp) == {"long", "short", "read", "unopened"}, "every book stands on the shelf", sp)
        ok(bool(sp) and sp["long"][0] > sp["read"][0] > sp["short"][0] > sp["unopened"][0], "a longer book stands taller, one of unknown length lower than every measured one", sp)
        ok(bool(sp) and sp["unopened"][1] is False and sp["unopened"][2] == 0 and sp["long"][2] == 0.5 and sp["read"][2] == 1, "each is lit as far as it is read", sp)
        t = said["shelf"]["texts"]
        mins = {n: words[n + ".txt"] * (1 - p) / 230 for n, p in (("long", 0.5), ("short", 0.25))}          # begun and not finished: these two
        near = lambda m: any(str(k) + " min" in t for k in (int(m), int(m) + 1)) if m < 60 else any("1 h %d min" % (k - 60) in t for k in (int(m), int(m) + 1))
        ok("LEFT TO READ" in [x.upper() for x in t] and "2 books" in t and near(mins["long"]) and near(mins["short"]) and near(sum(mins.values())), "what is left to read is the two books begun, each and together", t)
    else:
        print("note  this room is too low for the shelf of spines", flush=True)
    for n in ("book", "on"):
        r = said.get(n) or {"texts": [], "got": {}}
        if (r.get("size") or [0, 999])[1] < 720:
            print("note  this room is too low for the place in the sidebar", flush=True)
            continue
        ok("YOUR PLACE" in [t.upper() for t in r["texts"]] and str((r["got"] or {}).get("p")) in r["texts"] and "% read" in r["texts"], "the sidebar's figure is the place in the document (" + n + ")", r["got"])
    ok(55 <= ((said.get("on") or {}).get("got") or {}).get("p", 0) <= 65, "and it moves with the reading")
    ok(all((said.get(n) or {}).get("got") and not said[n]["got"]["out"] for n in ("shelf", "small", "book", "on")), "nothing stands outside the window", {n: (said.get(n) or {}).get("got") for n in ("shelf", "small", "book", "on")})
    ok(room.done() and not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    room.close()

print("== 5. an empty library claims nothing")
room = reader()
try:
    said = room.run([{"n": "empty", "size": SIZES[-1], "hold": 2000}], secs=60)
    up = [t.upper() for t in (said.get("empty") or {}).get("texts", ["ON THE SHELF"])]
    ok(room.done() and "ON THE SHELF" not in up and "YOUR PLACE" not in up, "no shelf and no place are drawn", up)
    ok(room.done() and not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    room.close()

print("test_t0265_calendar_reader: " + ("%d FAILED" % bad if bad else "all passed"))
sys.exit(1 if bad else 0)
