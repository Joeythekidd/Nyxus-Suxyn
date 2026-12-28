#!/usr/bin/env python3
"""T-0276: Calendar draws and says nothing about a day it has not read, in any place, and reads the days it does speak of.

The REAL window in a sealed room (t0265_room.py), with invented events and a helper that lives, dies or hangs.
A. The helper lives: the chosen day stays known when another month is on screen, and the small months have the dots of
   every day they show.
B. The helper dies after the first month was read, and the window walks on: the line of hours, the agenda's line, its list,
   the cells, the small months, the week's bars, the hours of the week and the day, the category counts, the frame's line,
   the year and the printed page say "not read" or draw nothing. Nowhere a 0, nowhere "nothing on this day".
C. The helper hangs: the same while it is being read, and no 0 in the first moment either.
Run: python3 -B tests/test_t0276_calendar_unread.py          T276_QS=<quickshell folder> tests another tree
     T276_SHOTS=dir keeps pictures
"""
import json, os, pathlib, sys, time
from datetime import datetime, timedelta, timezone

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(os.environ.get("T276_QS", HERE.parent)).resolve()
sys.path.insert(0, str(HERE))
off = 12 - datetime.now(timezone.utc).hour
os.environ["TZ"] = "ROOM%+d" % -off
time.tzset()
from t0265_room import Room  # noqa: E402

SHOTS = os.environ.get("T276_SHOTS", "")
bad = 0
now = datetime.now()


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:600]), flush=True)


def month(n, d):
    m = now.year * 12 + now.month - 1 + n
    return "%04d-%02d-%02d" % (m // 12, m % 12 + 1, d)


def save(room, title, date, start="", end="", **k):
    p = {"title": title, "date": date, "allDay": not start, "category": "General", **k}
    if start:
        p.update(start=start, end=end)
    r = room.helper("calendar-io.py", "save", json.dumps(p))
    ok('"ok": true' in r.stdout, "the helper keeps the invented event " + title, r.stdout + r.stderr)


def pic(n):
    return {"shot": "%s/%s.png" % (SHOTS, n)} if SHOTS else {}


MODE = lambda m: "printf %%s . > $ST/only; printf %%s %s > $ST/mode" % m          # noqa: E731
CLAIMS = ("nothing on this day", "nothing in the next", "no timed events", "\n0 events", "\n0 h")
# the months' cells that say so to a screen reader, and the dots under a day of the small months
CELLS = "(function () { var o = []; root.walk(function (it) { if (it.ciso !== undefined && it.dayEv !== undefined) o.push([it.ciso, it.Accessible.name.indexOf('not read') >= 0]); }); return o; })()"
LOOK = ("({ a: win.readA, b: win.readB, line: win.loadLine.v, week: win.weekHours, note: win.stageNote, cells: %s, view: win.view, sel: win.selIso, days: win.weekDays.map(function (d) { return d.iso; }),"
        " print: win.printDayRec(win.viewYear, win.viewMonth, 20, 'num').events.map(function (e) { return e.title; }),"
        " paperSel: win.printDayRec(win.selYear, win.selMonth, win.selDay, 'num').events.map(function (e) { return e.title; }), jobs: win.jobsOn })" % CELLS)


def laid(room):
    save(room, "Lunch", month(0, now.day), "12:00", "13:00")
    save(room, "Market", month(1, 1), "09:00", "12:00")          # as a rule on the last row of this month
    save(room, "Fair", month(1, 20), "10:00", "12:00")
    save(room, "Trip", month(2, 20), "10:00", "12:00", category="Travel")


print("== A. the helper lives")
room = Room(QS)
try:
    laid(room)
    d = "(function () { var o = {}; root.walk(function (it) { if (it.marks !== undefined && it.viewMonth !== undefined) o[it.viewYear * 12 + it.viewMonth] = [1, 20, 28].map(function (n) { return win.known(win.iso(it.viewYear, it.viewMonth, n)); }); }); return o; })()"
    said = room.run([{"n": "open", "size": "1280x1100", "hold": 900, "until": "win.stageKnown && win.vis.length > 0", "most": 20000, "get": "({ dots: win.dayCount('%s'), known: %s, n: win.categoryCount('General') })" % (month(1, 20), d)},
                     {"n": "two months on", "js": "win.shift(1); win.shift(1)", "hold": 900, "until": "win.stageKnown && win.stageNote !== ''", "most": 9000,
                      "get": "({ day: win.selEvents().map(function (e) { return e.title; }), known: win.known(win.selIso), n: win.categoryCount('General'), t: win.categoryCount('Travel'), note: win.stageNote })"},
                     {"n": "a week", "js": "win.goToday(); win.view = 'week'", "hold": 900, "until": "win.stageKnown", "most": 9000, "get": "({ known: %s })" % d},
                     {"n": "another small month", "js": "(function () { var m = null; root.walk(function (it) { if (it.marks !== undefined && it.showNav && !m) m = it; }); m.step(1); m.step(1); })()", "hold": 900, "until": "win.known('%s')" % month(2, 20), "most": 4000, "get": "({ dots: win.dayCount('%s') })" % month(2, 20)}], secs=90)
    ok(room.done(), "every step is walked", room.log[-600:])
    g = lambda n: (said.get(n) or {}).get("got") or {}          # noqa: E731
    two = len(g("open").get("known", {})) > 1          # the second small month stands in a tall window only
    if not two:
        print("--    the month after this one: left out, the window is not tall enough for a second small month (wlr-randr sets the size)")
    ok((not two or g("open").get("dots") == 1) and all(all(v) for v in g("open").get("known", {0: [0]}).values()), "the small months have read every day they show" + (", the month after this one too" if two else ""), g("open"))
    x = g("two months on")
    ok(x.get("day") == ["Lunch"] and x.get("known") is True and "nothing on this day" not in " ".join(said.get("two months on", {}).get("texts", [])).lower(), "two months on, the chosen day still has its event", x)
    ok(x.get("n") == 0 and x.get("t") == 1 and x.get("note", "").startswith("1 event"), "and the counts are those of the month on screen", x)
    ok(all(all(v) for v in g("a week").get("known", {0: [0]}).values()), "beside a week the small month is read whole", g("a week"))
    ok(g("another small month").get("dots") == 1, "a small month that is turned on is read too", g("another small month"))
    ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    room.close()

for how, word in (("dead", "not read"), ("hang", "reading")):
    print("== %s. the helper %s after the first month" % ("B" if how == "dead" else "C", "dies" if how == "dead" else "hangs"))
    room = Room(QS, opened="win.patience = %d; Bus.calendarOpen = true" % (1500 if how == "dead" else 60000))
    try:
        laid(room)
        wait = {"hold": 1700, "until": "win.readFault !== ''", "most": 9000} if how == "dead" else {"hold": 1700}
        steps = [{"n": "read", "size": "1280x1000", "hold": 900, "until": "win.stageKnown && win.vis.length > 0", "most": 20000, "get": LOOK},
                 {"n": "moment", "sh": MODE(how), "js": "win.shift(1); win.shift(1); win.shift(1)", "hold": 120, "get": LOOK},
                 {"n": "month", **wait, "get": LOOK, **pic(how + "-month")},
                 {"n": "half", "js": "win.shift(-1); win.shift(-1)", **wait, "get": LOOK, **pic(how + "-half-month")},
                 {"n": "day", "js": "win.pickIso('%s')" % month(3, 20), **wait, "get": LOOK, **pic(how + "-day-panel")}]
        for v in ("week", "day", "agenda"):
            steps.append({"n": "v " + v, "js": "win.askSheet.pick(''); win.view = '%s'" % v, **{**wait, "hold": 2300}, "get": LOOK, **pic(how + "-" + v)})
        steps += [{"n": "agenda at the edge", "js": "win.pickIso(win.readB)", **wait, "get": LOOK, **pic(how + "-agenda-edge")},
                  {"n": "year", "js": "win.view = 'year'; win.pickIso('%d-02-02')" % (now.year + 3), "hold": 2600, "most": 25000,
                   # the twelve months are built one after the other: they are judged when all stand there
                   "until": "(function () { var n = 0; root.walk(function (it) { if (it.marks !== undefined && it.titleBig === true && it.viewYear === %d) n++; }); return n === 12; })()%s" % (now.year + 3, " && win.readFault !== ''" if how == "dead" else ""),
                   "get": LOOK, **pic(how + "-year")},
                  {"n": "low", "size": "1280x800", "js": "win.view = 'month'", **wait, "get": LOOK, **pic(how + "-month-1280x800")}]
        for i in range(len(steps) - 1, 0, -1):          # "Could not save" (the view is remembered) lies over the picture: put away first
            if "shot" in steps[i]:
                steps.insert(i + 1, {**steps[i], "n": "pic " + steps[i]["n"], "js": "win.askSheet.pick('')", "hold": 500, "get": "0", "quiet": True})
                steps[i] = {k: v for k, v in steps[i].items() if k != "shot"}
        said = room.run(steps, secs=170)
        ok(room.done(), "every step is walked", room.log[-600:])
        a, b = (said.get("read", {}).get("got") or {}).get("a", ""), (said.get("read", {}).get("got") or {}).get("b", "")
        ok(a and b >= month(0, 28), "the first month is read", [a, b])
        for s in [x for x in steps[1:] if not x["n"].startswith("pic ")]:
            n, g = s["n"], (said.get(s["n"]) or {}).get("got") or {}
            t = "\n".join((said.get(n) or {}).get("texts", ["0 events"])).lower()
            known = lambda iso: a <= iso <= b          # noqa: E731
            ok(g and (g["a"], g["b"]) == (a, b), n + ": nothing more was read", g and [g["a"], g["b"]])
            if not g:
                continue
            ok(not any(c in "\n" + t for c in CLAIMS) or known(g["sel"]), n + ": nothing is claimed", [c for c in CLAIMS if c in t])
            if g["view"] == "month":
                m = g["cells"][10][0][:8]
                want = [known(m + "%02d" % (i + 1)) for i in range(len(g["line"]))]
            elif g["view"] == "week":
                want = [known(x) for x in g["days"]]
            elif g["view"] == "agenda":
                d0 = datetime.strptime(g["sel"], "%Y-%m-%d")
                want = [known((d0 + timedelta(days=i)).strftime("%Y-%m-%d")) for i in range(92)]
            else:
                want = [False] * len(g["line"])
            ok([x is not None for x in g["line"]] == want, n + ": the line has a figure for the days that were read and for no other", g["line"])
            ok([x is not None for x in g["week"]] == [known(x) for x in g["days"]], n + ": so have the week's bars", [g["days"], g["week"]])
            ok(("not read" in g["paperSel"]) == (not known(g["sel"])), n + ": and the printed day", g["paperSel"])
            if n == "moment":
                ok(g["note"] == "" or how == "dead", n + ": before the answer the frame's line is quiet", g["note"])
                continue
            if g["view"] == "month":
                ok(all(x[1] == (not known(x[0])) for x in g["cells"]), n + ": every cell that was not read says so, and no other", [x for x in g["cells"] if x[1] == known(x[0])])
            if n != "agenda at the edge":
                ok(word in g["note"], n + ": the frame's line says so", g["note"])
        t = lambda n: "\n".join((said.get(n) or {}).get("texts", [])).lower()          # noqa: E731
        ok(t("v week").count("not read") >= 7, "the seven columns of the week say so", t("v week").count("not read"))
        ok("read up to" in t("agenda at the edge") and "these days were not read" in t("v agenda") + t("v agenda").replace("your events could not be read", "these days were not read").replace("reading your events", "these days were not read"),
           "the agenda says how far it was read", t("agenda at the edge")[-300:])
        ok(t("year").count(word) >= 12, "the twelve months of a year that was not read say so", t("year").count(word))
        ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
    finally:
        room.close()

print("test_t0276_calendar_unread: " + ("%d FAILED" % bad if bad else "all passed"))
sys.exit(1 if bad else 0)
