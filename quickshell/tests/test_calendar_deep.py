#!/usr/bin/env python3
"""Backend tests for the deep calendar (rules, spans, zones, scoped edits, undo,
alerts, quick add, .ics depth). Run with HOME pointing at an EMPTY scratch dir
(never the owner's real one):

    HOME=<scratch> python3 test_calendar_deep.py <worktree>
"""
import importlib.util
import json
import os
import subprocess
import sys
from datetime import date, datetime, timedelta

WT = sys.argv[1]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
AG = os.path.join(HOME, ".config/nyxus/agenda.json")
os.makedirs(os.path.dirname(AG), exist_ok=True)
json.dump({"items": []}, open(AG, "w"))
fails = 0

sys.path.insert(0, WT)
spec = importlib.util.spec_from_file_location("calio", os.path.join(WT, "calendar-io.py"))
calio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(calio)
import nyxus_agenda as ag  # noqa: E402


def io(*a):
    r = subprocess.run([sys.executable, os.path.join(WT, "calendar-io.py"), *a], capture_output=True, text=True,
                       env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"), cwd=WT)
    if r.returncode != 0:
        raise SystemExit(f"{a} -> rc {r.returncode}\n{r.stderr}")
    return json.loads(r.stdout)


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if (extra != "" and not cond) else ""))
    if not cond:
        fails += 1


def days(item, a, b):
    return [d.date().isoformat() for d in ag.occurrences(item, date.fromisoformat(a), date.fromisoformat(b))]


def rows(a, b, title=None):
    ev = io("range", a, b)["events"]
    return [e for e in ev if title is None or e["title"] == title]


def items():
    return json.load(open(AG))["items"]


def find(title):
    return [i for i in items() if i["title"] == title]


# 1 ─ the rule engine ───────────────────────────────────────────────────────────
check("every 3 days, 4 times", days({"due": "2026-11-02T09:00", "repeat": "daily", "interval": 3, "count": 4}, "2026-11-01", "2026-12-31")
      == ["2026-11-02", "2026-11-05", "2026-11-08", "2026-11-11"])
check("weekly Mon/Wed/Fri", days({"due": "2026-11-02T09:00", "repeat": "weekly", "weekdays": [0, 2, 4]}, "2026-11-20", "2026-11-27")
      == ["2026-11-20", "2026-11-23", "2026-11-25", "2026-11-27"])
check("every 2 weeks until", days({"due": "2026-11-02T09:00", "repeat": "weekly", "interval": 2, "until": "2026-12-31"}, "2026-12-01", "2027-02-05")
      == ["2026-12-14", "2026-12-28"])
check("monthly on the 31st clamps per month, never drifts", days({"due": "2026-01-31T09:00", "repeat": "monthly"}, "2026-12-01", "2027-04-05")
      == ["2026-12-31", "2027-01-31", "2027-02-28", "2027-03-31"])
check("monthly on the 2nd Tuesday", days({"due": "2026-11-10T18:00", "repeat": "monthly", "monthNth": 2}, "2026-11-01", "2027-02-28")
      == ["2026-11-10", "2026-12-08", "2027-01-12", "2027-02-09"])
check("monthly on the LAST Friday", days({"due": "2026-11-27T18:00", "repeat": "monthly", "monthNth": -1}, "2026-11-01", "2027-01-31")
      == ["2026-11-27", "2026-12-25", "2027-01-29"])
check("every 2 years from 2020", days({"due": "2020-01-31T09:00", "repeat": "yearly", "interval": 2}, "2026-01-01", "2030-04-05")
      == ["2026-01-31", "2028-01-31", "2030-01-31"])
check("count counts from the FIRST occurrence even when the window starts later",
      days({"due": "2026-11-02T09:00", "repeat": "daily", "count": 5}, "2026-11-05", "2026-11-30") == ["2026-11-05", "2026-11-06"])
check("a 20-year-old daily series still expands fast + right",
      days({"due": "2006-01-01T07:00", "repeat": "daily"}, "2026-11-29", "2026-11-30") == ["2026-11-29", "2026-11-30"])
check("month_nth_of: 5th Monday is the last", ag.month_nth_of(date(2026, 11, 30)) == -1 and ag.month_nth_of(date(2026, 11, 10)) == 2)
check("rule text", calio.rule_text({"due": "2026-11-02T09:00", "repeat": "weekly", "interval": 2, "weekdays": [0, 2], "count": 10})
      == "Every 2 weeks on Mon, Wed, 10 times", calio.rule_text({"due": "2026-11-02T09:00", "repeat": "weekly", "interval": 2, "weekdays": [0, 2], "count": 10}))
check("rule text: weekdays", calio.rule_text({"due": "2026-11-02T09:00", "repeat": "weekly", "weekdays": [0, 1, 2, 3, 4]}) == "Every weekday")
check("rule text: 2nd Tuesday", calio.rule_text({"due": "2026-11-10T09:00", "repeat": "monthly", "monthNth": 2}) == "Monthly on the 2nd Tuesday")

# 2 ─ save with rule fields, multi-day, zones ───────────────────────────────────────
r = io("save", json.dumps({"title": "Gym", "date": "2026-11-30", "start": "07:00", "end": "08:00", "repeat": "weekly",
                           "weekdays": [0, 2], "interval": 1, "count": 6}))
check("save a weekly Mon/Wed x6", r["ok"], r)
g = find("Gym")[0]
check("rule fields stored additively", g["weekdays"] == [0, 2] and g["count"] == 6 and "interval" not in g, g)
gr = rows("2026-11-30", "2026-12-31", "Gym")
check("range expands it: 6 rows Mon/Wed", [e["iso"] for e in gr] == ["2026-11-30", "2026-12-02", "2026-12-07", "2026-12-09", "2026-12-14", "2026-12-16"], [e["iso"] for e in gr])
check("rows carry ruleText + occ", gr[1]["ruleText"] == "Weekly on Mon, Wed, 6 times" and gr[1]["occ"] == "2026-12-02", gr[1]["ruleText"])
r = io("save", json.dumps({"id": g["id"], "title": "Gym", "repeat": "none"}))
g = find("Gym")[0]
check("switching repeat off drops every rule field", not any(k in g for k in ("weekdays", "count", "interval", "until", "monthNth")), g)

r = io("save", json.dumps({"title": "Vacation", "date": "2026-12-20", "endDate": "2026-12-27", "allDay": True}))
v = rows("2026-12-01", "2026-12-31", "Vacation")
check("an all-day event over 8 days gives 8 rows", len(v) == 8 and v[0]["iso"] == "2026-12-20" and v[-1]["iso"] == "2026-12-27", [e["iso"] for e in v])
check("rows say where they sit in the span", v[0]["contNext"] and not v[0]["contPrev"] and v[3]["contPrev"] and v[3]["contNext"] and not v[-1]["contNext"] and v[0]["spanDays"] == 8)
v2 = rows("2026-12-24", "2026-12-24", "Vacation")
check("a window in the middle of a span still finds it", len(v2) == 1 and v2[0]["dayIndex"] == 4, v2)
r = io("save", json.dumps({"title": "Bad span", "date": "2026-12-20", "endDate": "2026-12-19", "allDay": True}))
check("a last day before the first is refused in plain words", not r["ok"] and "before" in r["error"], r)

r = io("save", json.dumps({"title": "Night shift", "date": "2026-12-04", "start": "22:00", "end": "06:00"}))
ns = rows("2026-12-01", "2026-12-31", "Night shift")
check("22:00-06:00 runs past midnight: two segments", [(e["iso"], e["start"], e["endTime"]) for e in ns]
      == [("2026-12-04", "22:00", "23:59"), ("2026-12-05", "00:00", "06:00")], [(e["iso"], e["start"], e["endTime"]) for e in ns])
check("…and the event keeps its real end", find("Night shift")[0]["end"] == "2026-12-05T06:00")
r = io("save", json.dumps({"title": "Conference", "date": "2026-12-08", "endDate": "2026-12-10", "start": "09:00", "end": "17:00"}))
cf = rows("2026-12-01", "2026-12-31", "Conference")
check("a timed event over 3 days is BANDED (all-day strip) on each", len(cf) == 3 and all(e["banded"] for e in cf), [(e["iso"], e["banded"]) for e in cf])

r = io("save", json.dumps({"title": "London call", "date": "2026-12-01", "start": "15:00", "end": "16:00", "tz": "Europe/London"}))
lc = rows("2026-12-01", "2026-12-01", "London call")
want = datetime(2026, 12, 1, 15, 0).replace(tzinfo=__import__("zoneinfo").ZoneInfo("Europe/London")).astimezone().strftime("%H:%M")
check("an event in another zone shows at THIS machine's time", lc and lc[0]["start"] == want and lc[0]["tz"] == "Europe/London", (lc[0]["start"] if lc else None, want))
check("…and keeps its own wall time for the editor", lc and lc[0]["baseStart"] == "15:00")
r = io("save", json.dumps({"title": "Tokyo", "date": "2026-12-02", "start": "08:00", "end": "09:00", "tz": "Asia/Tokyo"}))
tk = rows("2026-12-01", "2026-12-01", "Tokyo")
check("08:00 Tokyo on the 2nd lands on the 1st here (west of Tokyo)", len(tk) == 1 and tk[0]["iso"] == "2026-12-01", [(e["iso"], e["start"]) for e in tk])
r = io("save", json.dumps({"title": "Nowhere", "date": "2026-12-02", "start": "08:00", "tz": "Mars/Base"}))
check("an unknown zone is refused", not r["ok"], r)
tid = find("Tokyo")[0]["id"]
r = io("save", json.dumps({"id": tid, "date": "2026-12-01", "start": "20:00", "end": "21:00", "local": True}))
t = find("Tokyo")[0]
check("a drag in local time is stored in the event's zone", t["due"] == datetime(2026, 12, 1, 20, 0).astimezone(__import__("zoneinfo").ZoneInfo("Asia/Tokyo")).strftime("%Y-%m-%dT%H:%M"), t["due"])

# 3 ─ scoped edits of a series ─────────────────────────────────────────────────────
r = io("save", json.dumps({"title": "Standup", "date": "2026-11-30", "start": "09:30", "end": "09:45", "repeat": "daily", "alerts": [10, 0]}))
sid = r["id"]
check("multiple alerts stored", find("Standup")[0]["alerts"] == [0, 10] and find("Standup")[0]["remind"] == 0)
r = io("save", json.dumps({"id": sid, "title": "Standup (moved)", "date": "2026-12-03", "start": "11:00", "end": "11:15", "scope": "one", "occ": "2026-12-03"}))
check("scope one: ok + undo drops the detached copy", r["ok"] and r["undo"]["drop"] == [r["id"]] and r["undo"]["put"][0]["id"] == sid, r)
s = next(i for i in items() if i["id"] == sid)
d = next(i for i in items() if i["id"] == r["id"])
check("…the series skips that day", s["exdates"] == ["2026-12-03"] and s["title"] == "Standup")
check("…the detached day is a one-off with the edit, linked to the series", d["repeat"] == "none" and d["due"] == "2026-12-03T11:00" and d["seriesId"] == sid and "exdates" not in d, d)
undo1 = r["undo"]
r = io("save", json.dumps({"id": sid, "title": "Standup v2", "date": "2026-12-07", "start": "10:00", "end": "10:15", "scope": "following", "occ": "2026-12-07"}))
s = next(i for i in items() if i["id"] == sid)
n = next(i for i in items() if i["id"] == r["id"])
check("scope following: old series ends the day before", s["until"] == "2026-12-06", s.get("until"))
check("…new series starts there with the edit and keeps the rule", n["due"] == "2026-12-07T10:00" and n["repeat"] == "daily" and n["title"] == "Standup v2", n)
check("…skipped days stay with the series they belong to", s["exdates"] == ["2026-12-03"] and "exdates" not in n)
st = [e["iso"] for e in rows("2026-11-30", "2026-12-09") if e["title"].startswith("Standup")]
check("the two series + detached day tile the days exactly once", st == ["2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09"], st)
r = io("save", json.dumps({"id": n["id"], "title": "Standup v2", "date": "2026-12-10", "start": "10:00", "end": "10:15", "scope": "all", "occ": "2026-12-09"}))
n = next(i for i in items() if i["id"] == n["id"])
check("scope all from an occurrence: moving a day by +1 moves the series by +1", n["due"] == "2026-12-08T10:00", n["due"])
r = io("save", json.dumps({"title": "Count me", "date": "2026-12-01", "start": "08:00", "repeat": "daily", "count": 10}))
cid = r["id"]
r = io("save", json.dumps({"id": cid, "title": "Count me", "date": "2026-12-05", "start": "08:30", "repeat": "daily", "count": 10, "scope": "following", "occ": "2026-12-05"}))
c0 = next(i for i in items() if i["id"] == cid)
c1 = next(i for i in items() if i["id"] == r["id"])
check("following on a COUNTED series splits the count (4 + 6)", c0["count"] == 4 and c1["count"] == 6, (c0.get("count"), c1.get("count")))

# 4 ─ delete + undo ─────────────────────────────────────────────────────────────
before = json.load(open(AG))
r = io("delete", sid, "all")
check("delete a series removes it AND the day detached from it", r["ok"] and sid in r["removed_ids"] and len(r["removed_ids"]) == 2, r)
check("…and hands back everything needed to undo", len(r["undo"]["put"]) == 2)
r2 = io("restore", json.dumps(r["undo"]))
after = json.load(open(AG))
check("undo puts both back exactly", r2["ok"] and sorted(json.dumps(i, sort_keys=True) for i in after["items"]) == sorted(json.dumps(i, sort_keys=True) for i in before["items"]))
r = io("delete", sid, "one", "2026-12-02")
r2 = io("restore", json.dumps(r["undo"]))
check("undo of 'delete this day' restores the series without the extra skip", next(i for i in items() if i["id"] == sid)["exdates"] == ["2026-12-03"])
r2 = io("restore", json.dumps(undo1))
check("undo of a scope-one edit removes the detached copy and the skip", not any(i.get("seriesId") == sid and i["due"].startswith("2026-12-03") for i in items()))

# 5 ─ alerts plan ──────────────────────────────────────────────────────────────────
json.dump({"items": []}, open(AG, "w"))
now = datetime.now().replace(second=0, microsecond=0)
t1 = now + timedelta(hours=2)
io("save", json.dumps({"title": "Simple daily", "date": "2026-11-01", "start": "10:00", "repeat": "daily", "remind": 10}))
io("save", json.dumps({"title": "Every 2 days", "date": t1.date().isoformat(), "start": t1.strftime("%H:%M"), "repeat": "daily", "interval": 2, "alerts": [5, 60]}))
io("save", json.dumps({"title": "Past one-off", "date": "2020-01-01", "start": "10:00", "remind": 10}))
io("save", json.dumps({"title": "Soon", "date": t1.date().isoformat(), "start": t1.strftime("%H:%M"), "remind": 30, "location": "Room 4"}))
io("save", json.dumps({"title": "No alert", "date": t1.date().isoformat(), "start": t1.strftime("%H:%M")}))
plan = io("alerts")
by = {}
for a in plan["alerts"]:
    by.setdefault(next(i["title"] for i in items() if i["id"] == a["ref"]), []).append(a)
check("alerts plan is complete + lists every id", plan["ok"] and plan["complete"] and len(plan["ids"]) == 5)
check("a plain daily rule keeps ONE repeating alert (store can repeat it alone)", len(by["Simple daily"]) == 1 and by["Simple daily"][0]["mode"] == "recur" and by["Simple daily"][0]["recur"] == "daily")
e2 = sorted(by["Every 2 days"], key=lambda a: a["lead"])
check("'every 2 days' with two alerts: two one-off chains", [a["mode"] for a in e2] == ["once", "once"] and all(len(a["cands"]) == 3 for a in e2), e2)
check("…whose next candidates are 2 days apart", e2[0]["cands"][1] - e2[0]["cands"][0] == 2 * 86400000)
check("…and land lead minutes before the start", e2[1]["cands"][0] == int((t1 - timedelta(minutes=60)).timestamp() * 1000))
check("a past one-off has nothing left to arm", by["Past one-off"][0]["cands"] == [])
check("alert text carries the time and the place", by["Soon"][0]["text"] == "Soon  ·  " + t1.strftime("%H:%M") + "  ·  Room 4", by["Soon"][0]["text"])
check("no alert, no plan row", "No alert" not in by)
io("cal-save", json.dumps({"name": "Quiet"}))
qid = next(c["id"] for c in io("calendars")["calendars"] if c["name"] == "Quiet")
io("cal-save", json.dumps({"id": qid, "muted": True}))
io("save", json.dumps({"title": "Muted", "date": t1.date().isoformat(), "start": t1.strftime("%H:%M"), "remind": 0, "calendar": qid}))
plan = io("alerts")
check("a MUTED calendar's events do not alert", not any(next(i["title"] for i in items() if i["id"] == a["ref"]) == "Muted" for a in plan["alerts"]))
check("muted is kept on the calendar", next(c for c in io("calendars")["calendars"] if c["id"] == qid)["muted"] is True)

# 6 ─ quick add ────────────────────────────────────────────────────────────────────
T = date(2026, 11, 30)        # a Monday


def q(text, base=T):
    return calio.parse_quick(text, base, today=T)


r = q("Lunch with Sam tomorrow 12:30-1:30pm @Cafe Luna #work")
check("quick: title / day / range / place / category",
      (r["title"], r["date"], r["start"], r["end"], r["location"], r["category"]) == ("Lunch with Sam", date(2026, 12, 1), (12, 30), (13, 30), "Cafe Luna", "Work"), r)
r = q("Dentist dec 5 at 3")
check("quick: 'dec 5 at 3' = 5 Dec 15:00", (r["title"], r["date"], r["start"]) == ("Dentist", date(2026, 12, 5), (15, 0)), r)
r = q("Standup every weekday 9:30")
check("quick: every weekday 09:30, series starts on a weekday", (r["repeat"], r["weekdays"], r["start"], r["title"]) == ("weekly", [0, 1, 2, 3, 4], (9, 30), "Standup"), r)
r = q("Vacation dec 20-27")
check("quick: a day range is a multi-day all-day event", (r["title"], r["date"], r["endDate"], r["allDay"]) == ("Vacation", date(2026, 12, 20), date(2026, 12, 27), True), r)
r = q("Gym every mon and wed 7am for 90 min")
check("quick: every mon and wed 7am for 90 min", (r["title"], r["weekdays"], r["start"], r["end"]) == ("Gym", [0, 2], (7, 0), (8, 30)), r)
r = q("Call mum friday 6pm")
check("quick: friday 6pm", (r["title"], r["date"], r["start"]) == ("Call mum", date(2026, 12, 4), (18, 0)), r)
r = q("Review next mon 11-1pm")
check("quick: next mon 11-1pm starts in the morning", (r["date"], r["start"], r["end"]) == (date(2026, 12, 7), (11, 0), (13, 0)), r)
r = q("Party 12/31 at 9pm")
check("quick: 12/31 at 9pm", (r["date"], r["start"]) == (date(2026, 12, 31), (21, 0)), r)
r = q("Taxes 2027-04-15")
check("quick: ISO date, all day", (r["title"], r["date"], r["allDay"]) == ("Taxes", date(2027, 4, 15), True), r)
r = q("Birthday 3 jan every year")
check("quick: '3 jan' (past this year) is next year, yearly", (r["date"], r["repeat"]) == (date(2027, 1, 3), "yearly"), r)
r = q("Movie tonight")
check("quick: tonight = today 20:00", (r["date"], r["start"]) == (T, (20, 0)), r)
r = q("Read book", base=date(2026, 12, 9))
check("quick: no date words = the chosen day, all day", (r["date"], r["allDay"], r["title"]) == (date(2026, 12, 9), True, "Read book"), r)
r = q("Plan sprint in 2 weeks at noon")
check("quick: in 2 weeks at noon", (r["date"], r["start"]) == (date(2026, 12, 14), (12, 0)), r)
r = q("Flight 23:30 for 3h")
check("quick: a late start that runs past midnight gets an end day", (r["start"], r["end"], r["endDate"]) == ((23, 30), (2, 30), date(2026, 12, 1)), r)
res = io("quick", "Coffee tomorrow 10am #personal", "2026-11-30", "save", json.dumps({"calendar": qid}))
check("quick save stores it (with the window's calendar as a default)", res["ok"] and find("Coffee")[0]["category"] == "Personal" and find("Coffee")[0]["calendar"] == qid, res)
pv = io("quick", "Coffee tomorrow 10am #personal", "2026-11-30")
check("quick preview says what it understood", pv["ok"] and "10:00 – 11:00" in pv["summary"] and "Personal" in pv["summary"], pv)

# 7 ─ .ics depth ───────────────────────────────────────────────────────────────────
json.dump({"items": []}, open(AG, "w"))
io("save", json.dumps({"title": "Biweekly", "date": "2026-12-01", "start": "09:00", "end": "10:00", "repeat": "weekly", "interval": 2, "weekdays": [1, 3], "count": 8, "alerts": [15, 1440]}))
io("save", json.dumps({"title": "Book club", "date": "2026-11-10", "start": "19:00", "repeat": "monthly", "monthNth": 2}))
io("save", json.dumps({"title": "Ski trip", "date": "2027-01-10", "endDate": "2027-01-14", "allDay": True}))
io("save", json.dumps({"title": "NY call", "date": "2026-12-03", "start": "09:00", "end": "09:30", "tz": "America/Los_Angeles"}))
out = os.path.join(HOME, "deep.ics")
io("export-ics", out, json.dumps({"all": True}))
txt = open(out, encoding="utf-8").read()
check("export: INTERVAL + BYDAY + COUNT", "RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,TH;COUNT=8" in txt)
check("export: monthly 2nd Tuesday", "RRULE:FREQ=MONTHLY;BYDAY=2TU" in txt)
check("export: multi-day all-day DTEND is exclusive", "DTSTART;VALUE=DATE:20270110" in txt and "DTEND;VALUE=DATE:20270115" in txt)
check("export: TZID on a zoned event", "DTSTART;TZID=America/Los_Angeles:20261203T090000" in txt)
check("export: one VALARM per alert", txt.count("TRIGGER:-PT15M") == 1 and txt.count("TRIGGER:-P1D") == 1)
back = {e["title"]: e for e in calio.parse_ics(txt)}
b = back["Biweekly"]
check("import back: interval / weekdays / count / alerts", (b["interval"], b["weekdays"], b["count"], b["alerts"]) == (2, [1, 3], 8, [15, 1440]), b)
check("import back: monthNth", back["Book club"]["monthNth"] == 2)
check("import back: TZID kept as a zone", back["NY call"]["tz"] == "America/Los_Angeles" and back["NY call"]["start"].strftime("%H:%M") == "09:00")
json.dump({"items": []}, open(AG, "w"))
r = io("import-ics", out)
check("re-import of the export adds all four", r["ok"] and r["added"] == 4, r)
sk = rows("2027-01-01", "2027-01-31", "Ski trip")
check("…and the ski trip spans 5 days again", len(sk) == 5, len(sk))

# 8 ─ prefs, counts, tz info ─────────────────────────────────────────────────────────
r = io("prefs", json.dumps({"tz2": "Europe/London", "holidays": False, "defaultAlert": 15, "defaultLen": 45, "lastView": "week"}))
check("new prefs stored", r["ok"] and r["prefs"]["tz2"] == "Europe/London" and r["prefs"]["defaultLen"] == 45 and r["prefs"]["lastView"] == "week", r)
r = io("prefs", json.dumps({"tz2": "Not/AZone", "defaultLen": 5, "lastView": "decade"}))
check("bad values clamp or are dropped", r["prefs"]["tz2"] == "Europe/London" and r["prefs"]["defaultLen"] == 15 and r["prefs"]["lastView"] == "week", r)
rr = io("range", "2026-12-01", "2026-12-31")
check("range reports this machine's zone and the second zone", rr["zone"]["name"] and rr["tz2"].get("name") == "Europe/London" and isinstance(rr["tz2"]["offset"], int), (rr["zone"], rr["tz2"]))
c = io("counts", "2027-01-01", "2027-12-31")
check("year counts: the 5-day trip counts on each of its days (Jan 12 / 14 also hold the biweekly + book club)",
      [c["days"].get(f"2027-01-{d}") for d in range(10, 16)] == [1, 1, 3, 1, 2, None], c["days"])

print("\n%s — %d failure(s)" % ("ALL PASS" if not fails else "FAILURES", fails))
sys.exit(1 if fails else 0)
