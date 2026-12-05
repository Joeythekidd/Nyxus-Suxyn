#!/usr/bin/env python3
"""Backend tests for the multi-calendar layer. Self-contained: it makes its OWN fresh scratch HOME
(never the owner's real one; set NYX_TEST_TMP to choose where) seeded with the OLD-format agenda
in tests/fixtures/calendars/agenda-old.json:

    python3 test_calendars.py <worktree> [<old-calendar-io.py>]

The widget contract is checked against range-old.json, the pre-multi-calendar calendar-io's own
output for that fixture (`range 2026-11-01 2026-12-31`). Pass an old calendar-io.py to compare
against it live instead.

Proves: backward compatibility, the calendars model, the widget's data contract,
.ics export (valid, folded, CRLF) and a lossless round trip, import depth, search."""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from datetime import date

WT = os.path.abspath(sys.argv[1])
OLD = sys.argv[2] if len(sys.argv) > 2 else ""
FX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "calendars")
HOME = tempfile.mkdtemp(prefix="nyx-caltest-", dir=os.environ.get("NYX_TEST_TMP") or None)
os.environ["HOME"] = HOME
AG = os.path.join(HOME, ".config/nyxus/agenda.json")
CALS = os.path.join(HOME, ".config/nyxus/calendars.json")
os.makedirs(os.path.dirname(AG))
shutil.copyfile(os.path.join(FX, "agenda-old.json"), AG)
print("scratch HOME", HOME)
fails = 0


def run(script, *args):
    r = subprocess.run([sys.executable, script, *args], capture_output=True, text=True, env=os.environ, cwd=WT)
    if r.returncode != 0:
        raise SystemExit(f"{script} {args} -> rc {r.returncode}\n{r.stderr}")
    return json.loads(r.stdout) if r.stdout.strip().startswith("{") else r.stdout


def io(*a):
    return run(os.path.join(WT, "calendar-io.py"), *a)


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if (extra and not cond) else ""))
    if not cond:
        fails += 1


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


A, B = "2026-11-01", "2026-12-31"

# 1 ─ OLD FORMAT: nothing has a calendar field ───────────────────────────────
raw = json.load(open(AG))
check("old-format fixture has no 'calendar' field anywhere", not any("calendar" in i for i in raw["items"]))
h0 = sha(AG)
old = run(OLD, "range", A, B) if OLD else json.load(open(os.path.join(FX, "range-old.json")))
new = io("range", A, B)
check("reading never writes agenda.json", sha(AG) == h0)
check("reading never creates calendars.json", not os.path.exists(CALS))
check("same number of events old vs new", len(old["events"]) == len(new["events"]), (len(old["events"]), len(new["events"])))
# the WIDGET CONTRACT: every old field of every event is present and equal
bad = []
for o, n in zip(old["events"], new["events"]):
    for k, v in o.items():
        if n.get(k) != v:
            bad.append((o["title"], k, v, n.get(k)))
check("widget contract: every pre-existing event field is unchanged", not bad, bad[:3])
check("old top-level keys (ok, notices, events, categories) all kept", all(k in new for k in old))
check("every old event lands in the default calendar", all(e["calendar"] == "my" and e["calName"] == "My calendar" for e in new["events"]))
check("default calendar is listed even with no calendars.json", [c["id"] for c in new["calendars"]] == ["my"])
check("prefs default to the old behaviour (Monday; colours automatic)", new["prefs"]["weekStart"] == "mon" and new["prefs"]["colourBy"] == "auto")

# 2 ─ the calendars model ────────────────────────────────────────────────────
r = io("cal-save", json.dumps({"name": "Work", "colour": "azure"}))
check("create a calendar", r["ok"] and r["calendar"]["name"] == "Work", r)
work = r["calendar"]["id"]
r = io("cal-save", json.dumps({"name": " work "}))
check("duplicate name refused (case/space-insensitive)", not r["ok"], r)
r = io("cal-save", json.dumps({"name": ""}))
check("empty name refused", not r["ok"], r)
r = io("cal-save", json.dumps({"name": "Family", "colour": "nonsense"}))
check("an invalid colour slot falls back to an unused one", r["ok"] and r["calendar"]["colour"] in ("violet", "green", "plum", "indigo", "gold", "accent"), r)
fam = r["calendar"]["id"]
r = io("cal-save", json.dumps({"id": "my", "name": "Personal", "colour": "green"}))
check("the default calendar can be renamed and recoloured", r["ok"] and r["calendar"]["id"] == "my", r)
ev = new["events"][0]
r = io("set-calendar", ev["id"], work)
check("move an event to another calendar", r["ok"], r)
r = io("range", A, B)
moved = [e for e in r["events"] if e["id"] == ev["id"]]
check("the move shows in range with name + colour slot", moved and moved[0]["calendar"] == work and moved[0]["calColour"] == "azure", moved[:1])
check("other events stayed on the default calendar", all(e["calendar"] == "my" for e in r["events"] if e["id"] != ev["id"]))
check("renamed default shows its new name", all(e["calName"] == "Personal" for e in r["events"] if e["calendar"] == "my"))
check("counts add up (events only; the reminder-kind item is not an event)", sum(c["count"] for c in r["calendars"]) == len([i for i in json.load(open(AG))["items"] if i.get("kind", "event") != "reminder"]), r["calendars"])
io("cal-show", json.dumps({work: False}))
r = io("range", A, B)
check("hidden calendar's events are flagged, not dropped (widget keeps them)", any(e["calHidden"] and e["calendar"] == work for e in r["events"]))
r2 = io("range", A, B, "visible")
check("'visible' drops hidden calendars", not any(e["calendar"] == work for e in r2["events"]) and len(r2["events"]) < len(r["events"]))
io("cal-show", json.dumps({work: True}))

# save with / without a calendar
p = {"title": "Planning", "date": "2026-12-03", "allDay": False, "start": "10:00", "end": "11:00", "calendar": fam}
r = io("save", json.dumps(p))
check("save an event onto a calendar", r["ok"] and r["calendar"] == fam, r)
eid = r["id"]
r = io("save", json.dumps({"id": eid, "title": "Planning v2"}))
check("editing without a calendar keeps the stored one", r["ok"] and r["calendar"] == fam, r)
r = io("save", json.dumps({"id": eid, "calendar": "no-such-calendar"}))
check("an unknown calendar id falls back to default, never errors", r["ok"] and r["calendar"] == "my", r)
io("set-calendar", eid, fam)

# 3 ─ prefs ──────────────────────────────────────────────────────────────────
r = io("prefs", json.dumps({"weekStart": "sun", "colourBy": "category", "weekNums": True, "bogus": 1, "dayStartHour": 99}))
check("prefs saved + validated", r["ok"] and r["prefs"]["weekStart"] == "sun" and r["prefs"]["dayStartHour"] == 23 and "bogus" not in r["prefs"], r)
r = io("prefs", json.dumps({"weekStart": "tuesday"}))
check("an invalid pref value is dropped", r["prefs"]["weekStart"] == "sun", r)
io("prefs", json.dumps({"weekStart": "mon", "colourBy": "auto", "weekNums": False, "dayStartHour": 7}))

# 4 ─ EXPORT ─────────────────────────────────────────────────────────────────
out = os.path.join(HOME, "out")
os.makedirs(out, exist_ok=True)
path = os.path.join(out, "all.ics")
r = io("export-ics", path, json.dumps({"all": True}))
check("export everything", r["ok"] and r["count"] > 5, r)
data = open(path, "rb").read()
text = data.decode("utf-8")
check("CRLF line endings throughout", b"\r\n" in data and b"\n" not in data.replace(b"\r\n", b""))
check("every physical line <= 75 octets", all(len(l.encode()) <= 75 for l in text.split("\r\n")))
check("VCALENDAR wrapper + VERSION/PRODID", text.startswith("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:") and text.rstrip().endswith("END:VCALENDAR"))
check("BEGIN/END VEVENT balanced", text.count("BEGIN:VEVENT") == text.count("END:VEVENT") == r["count"])
check("every VEVENT has UID, DTSTAMP, DTSTART, SUMMARY", all(blk.count(x) >= 1 for blk in text.split("BEGIN:VEVENT")[1:] for x in ("UID:", "DTSTAMP:", "DTSTART", "SUMMARY:")))
check("recurrence exported as RRULE", "RRULE:FREQ=" in text)
check("alarms exported as VALARM", "BEGIN:VALARM" in text and "TRIGGER:-PT10M" in text)
r = io("export-ics", path, json.dumps({"all": True}))
check("refuses to overwrite silently", not r["ok"] and r.get("exists"), r)
r = io("export-ics", path, json.dumps({"all": True, "overwrite": True}))
check("overwrites when told to", r["ok"], r)
r = io("export-ics", os.path.join(out, "work.ics"), json.dumps({"calendar": work}))
check("export ONE calendar", r["ok"] and r["count"] == 1 and r["calendars"] == ["Work"], r)
r = io("export-ics", os.path.join(out, "one.ics"), json.dumps({"event": eid}))
check("export ONE event", r["ok"] and r["count"] == 1, r)
r = io("export-ics", os.path.join(out, "range.ics"), json.dumps({"all": True, "from": "2026-11-29", "to": "2026-12-02"}))
rng = io("range", "2026-11-29", "2026-12-02")
ids = {e["id"] for e in rng["events"] if e["kind"] != "reminder"}
check("export a DATE RANGE keeps exactly the series that land in it", r["ok"] and r["count"] == len(ids), (r, len(ids)))
r = io("export-ics", os.path.join(out, "none.ics"), json.dumps({"calendar": "nope"}))
check("empty export says so instead of writing an empty file", not r["ok"] and not os.path.exists(os.path.join(out, "none.ics")), r)
io("cal-show", json.dumps({fam: False}))
r = io("export-ics", os.path.join(out, "vis.ics"), json.dumps({}))
check("default scope = visible calendars only", r["ok"] and "Planning v2" not in open(os.path.join(out, "vis.ics")).read(), r)
io("cal-show", json.dumps({fam: True}))
r = io("export-ics", out, json.dumps({"calendar": fam}))
check("a directory as the path gets a named file", r["ok"] and r["path"].endswith(".ics") and os.path.isfile(r["path"]), r)
r = io("export-preview", json.dumps({"calendar": work}))
check("export preview counts", r["ok"] and r["count"] == 1, r)

# 5 ─ ROUND TRIP: import our own export into a NEW calendar, compare ────────
sys.path.insert(0, WT)
import importlib.util
spec = importlib.util.spec_from_file_location("calio", os.path.join(WT, "calendar-io.py"))
calio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(calio)
evs = calio.parse_ics(open(path, encoding="utf-8").read())
items = json.load(open(AG))["items"]
ev_items = [i for i in items if i.get("kind", "event") != "reminder"]
check("round trip: every event parses back", len(evs) == len(ev_items), (len(evs), len(ev_items)))
by_title = {(e["title"], e["start"].date().isoformat()): e for e in evs}   # two events may share a title
lossy = []
for it in ev_items:
    e = by_title.get((it["title"], it["due"][:10]))
    if not e:
        lossy.append(("missing", it["title"]))
        continue
    if e["start"].isoformat(timespec="minutes")[:10] != it["due"][:10]:
        lossy.append(("date", it["title"]))
    if bool(it.get("all_day")) != e["allDay"]:
        lossy.append(("allday", it["title"]))
    if (it.get("repeat") or "none") != e["repeat"]:
        lossy.append(("repeat", it["title"]))
    if not it.get("all_day") and it.get("due")[11:16] != e["start"].strftime("%H:%M"):
        lossy.append(("time", it["title"]))
    if not it.get("all_day") and it.get("end") and (not e["end"] or e["end"].isoformat(timespec="minutes") != it["end"]):
        lossy.append(("end", it["title"]))
    if int(it.get("remind", -1)) != (e["remind"] if e["remind"] is not None else -1):
        lossy.append(("remind", it["title"], it.get("remind"), e["remind"]))
    if (it.get("location") or "") != e["location"]:
        lossy.append(("location", it["title"]))
check("round trip is lossless (date, time, end, all-day, repeat, alarm, location)", not lossy, lossy[:4])

# 6 ─ nasty text survives (commas, semicolons, backslash, newline, unicode, >75 octets) ──
nasty = "Lunch; with, \\Sam\nsecond line — café ☕ " + "x" * 120
r = io("save", json.dumps({"title": nasty, "date": "2026-12-05", "start": "12:00", "end": "13:00", "notes": nasty, "location": "Rue d'Été, Paris; FR"}))
io("export-ics", os.path.join(out, "nasty.ics"), json.dumps({"event": r["id"]}))
back = calio.parse_ics(open(os.path.join(out, "nasty.ics"), encoding="utf-8").read())
check("title/notes/location with ; , \\ newline unicode and long folding round-trip exactly",
      back and back[0]["title"] == nasty.replace("\n", "\n").strip() and back[0]["notes"] == nasty and back[0]["location"] == "Rue d'Été, Paris; FR",
      back[0] if back else None)

# 7 ─ IMPORT depth ───────────────────────────────────────────────────────────
GOOGLE = "\r\n".join([
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Google Inc//Google Calendar 70.9054//EN", "X-WR-CALNAME:Holidays in United States",
    "BEGIN:VEVENT", "DTSTART;VALUE=DATE:20261126", "DTEND;VALUE=DATE:20261129", "UID:conf-1@google.com", "SUMMARY:Conference",
    "DESCRIPTION:Three days\\, big hall", "CATEGORIES:Travel",
    "BEGIN:VALARM", "TRIGGER:-PT30M", "ACTION:DISPLAY", "DESCRIPTION:ALARM TEXT MUST NOT BECOME NOTES", "END:VALARM", "END:VEVENT",
    "BEGIN:VEVENT", "DTSTART:20261203T090000Z", "DTEND:20261203T100000Z", "UID:weekly-1@google.com", "SUMMARY:Weekly sync",
    "RRULE:FREQ=WEEKLY;UNTIL=20270101T000000Z", "EXDATE:20261210T090000Z,20261217T090000Z", "LOCATION:Room 4", "END:VEVENT",
    "BEGIN:VEVENT", "DTSTART:20261204T140000", "DURATION:PT90M", "UID:dur-1@x", "SUMMARY:Duration only", "END:VEVENT",
    "END:VCALENDAR", ""])
gp = os.path.join(out, "google.ics")
open(gp, "w", newline="").write(GOOGLE)
pv = io("import-preview", gp)
check("import preview: counts + calendar name", pv["ok"] and pv["count"] == 3 and pv["calname"] == "Holidays in United States" and pv["repeating"] == 1, pv)
r = io("import-ics", gp, "new")
check("import into a NEW calendar named from X-WR-CALNAME", r["ok"] and r["added"] == 3 and r["created"] == "Holidays in United States", r)  # 3-day event (ONE event now) + weekly + duration
r2 = io("import-ics", gp, "new")
check("re-import is idempotent (same UIDs skipped)", r2["ok"] and r2["added"] == 0 and r2["skipped"] == 3, r2)
items = json.load(open(AG))["items"]
conf = [i for i in items if i.get("uid", "").startswith("conf-1")]
check("multi-day all-day event is ONE event spanning its days", len(conf) == 1 and conf[0]["due"][:10] == "2026-11-26" and conf[0]["end"][:10] == "2026-11-28", conf)
_rows = [e["iso"] for e in io("range", "2026-11-20", "2026-11-30")["events"] if e["title"] == "Conference"]
check("…and range draws it on each of its three days", _rows == ["2026-11-26", "2026-11-27", "2026-11-28"], _rows)
check("alarm text did NOT leak into notes; alarm became remind=30", all(i["notes"] == "Three days, big hall" and i["remind"] == 30 for i in conf), conf[:1])
check("CATEGORIES mapped to a known category", all(i["category"] == "Travel" for i in conf))
wk = next(i for i in items if i.get("uid") == "weekly-1@google.com")
check("RRULE UNTIL + EXDATE kept", wk["repeat"] == "weekly" and wk["until"] == __import__("datetime").datetime(2027, 1, 1, tzinfo=__import__("datetime").timezone.utc).astimezone().date().isoformat() and wk["exdates"] == ["2026-12-10", "2026-12-17"], wk)
du = next(i for i in items if i.get("uid") == "dur-1@x")
check("DURATION gives an end time", du["end"].endswith("T15:30"), du)
check("all imported events carry the new calendar id", all(i.get("calendar") == conf[0]["calendar"] for i in conf + [wk, du]))
rr = io("range", "2026-12-01", "2026-12-31")
dec = [e["iso"] for e in rr["events"] if e["title"] == "Weekly sync"]
check("EXDATE honoured by the expansion (Dec 3, 24, 31 stay; 10 + 17 skipped; UNTIL stops Jan 1)", dec == ["2026-12-03", "2026-12-24", "2026-12-31"], dec)
r = io("import-ics", gp, "no-such-id")
check("import into an unknown calendar falls back to default (no crash)", r["ok"] and r["added"] == 0)
r = io("import-ics", os.path.join(out, "absent.ics"))
check("a missing file is a plain error", not r["ok"] and r["error"], r)

# 8 ─ search ─────────────────────────────────────────────────────────────────
r = io("search", "sync")
check("search honours exdates/until on a repeating event", r["ok"] and len([e for e in r["events"] if e["title"] == "Weekly sync"]) == 3, len(r["events"]))
r = io("search", "standup")
check("search expands a weekly series over the window and caps the result", r["ok"] and len(r["events"]) >= 100, len(r["events"]))
r = io("search", "paris")
check("search reaches location", r["ok"] and len(r["events"]) == 1, r["events"][:1])
r = io("search", "holidays in united")
check("search reaches calendar names", r["ok"] and len(r["events"]) > 3)
r = io("search", "")
check("empty search is empty", r["ok"] and r["events"] == [])

# 9 ─ deleting a calendar ────────────────────────────────────────────────────
before = len(json.load(open(AG))["items"])
r = io("cal-delete", "my")
check("the default calendar cannot be deleted", not r["ok"], r)
imp = conf[0]["calendar"]
r = io("cal-delete", imp, "move", fam)
check("delete a calendar, MOVING its events", r["ok"] and r["moved"] == 3 and r["removed"] == 0, r)
items = json.load(open(AG))["items"]
check("no events lost by a move", len(items) == before)
check("moved events are now on the target", all(i.get("calendar") == fam for i in items if i.get("uid", "").startswith(("conf-1", "weekly-1", "dur-1"))))
cl = io("calendars")
check("the deleted calendar is gone from the list", imp not in [c["id"] for c in cl["calendars"]])
r = io("cal-delete", fam, "delete")
check("delete a calendar WITH its events", r["ok"] and r["removed"] >= 3, r)
check("…and reports the removed ids so their alerts can go too", len(r["removed_ids"]) == r["removed"] and all(r["removed_ids"]), r)
items = json.load(open(AG))["items"]
check("only that calendar's events were removed", len(items) == before - r["removed"] and not any(i.get("calendar") == fam for i in items))
check("agenda.json backup exists before the destructive write", os.path.exists(AG + ".bak") or any(f.startswith("agenda.json.bak") for f in os.listdir(os.path.dirname(AG))))

# 10 ─ events left pointing at a deleted calendar still show, on the default ─────────
items = json.load(open(AG))["items"]
items[0]["calendar"] = "deleted-long-ago"
json.dump({"items": items}, open(AG, "w"))
r = io("range", A, B)
check("an event naming a vanished calendar falls into the default one", any(e["id"] == items[0]["id"] and e["calendar"] == "my" for e in r["events"]))

print("\n%s — %d failure(s)" % ("ALL PASS" if not fails else "FAILURES", fails))
sys.exit(1 if fails else 0)
