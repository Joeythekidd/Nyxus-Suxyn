#!/usr/bin/env python3
"""Calendar sync + interchange tests: RECURRENCE-ID overrides (import, export round trip, subscriptions),
subscribed .ics feeds (refresh, failure keeps the last copy, stable ids), CalDAV accounts (HTTPS only,
password only in the keyring stand-in, two-way create / edit one day / conflict / delete / undo / move
between stores / read-only server calendar), bad .ics, and crash-safe saves.

    HOME=<empty scratch dir> PATH=<sealed stub dir> SSL_CERT_FILE=<dir>/ca.pem \\
        python3 test_calendar_sync.py <worktree> <cert dir from tests/fixtures/mkcert.sh>

The CalDAV server is tests/fixtures/caldav_fixture.py on 127.0.0.1 (never a real account). PATH must hold
the secret-tool stand-in (tests/stubs/secret-tool): the real keyring is never touched.
"""
import glob
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile

WT, CERTS = sys.argv[1], sys.argv[2]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
assert "/usr/bin" not in os.environ.get("PATH", "").split(":"), "PATH must be sealed (stub dir only)"
sys.path.insert(0, os.path.join(WT, "tests", "fixtures"))
import caldav_fixture as fx  # noqa: E402

fails = 0


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)[:400]) if (extra != "" and not cond) else ""))
    if not cond:
        fails += 1


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def fresh_home():
    for x in (".config", ".local", ".fake-keyring.json"):
        p = os.path.join(HOME, x)
        if os.path.isdir(p):
            shutil.rmtree(p)
        elif os.path.exists(p):
            os.unlink(p)
    os.makedirs(os.path.join(HOME, ".config/nyxus"), exist_ok=True)


def run(script, *a, stdin=None):
    r = subprocess.run([sys.executable, os.path.join(WT, script), *a], capture_output=True, text=True, input=stdin,
                       env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"), cwd=WT, timeout=120)
    try:
        return json.loads(r.stdout)
    except ValueError:
        return {"ok": False, "raw": r.stdout, "stderr": r.stderr[-800:]}


def io(*a):
    return run("calendar-io.py", *a)


def rows(a="2026-12-01", b="2027-02-28", pred=lambda e: True):
    return [e for e in io("range", a, b)["events"] if pred(e)]


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)


SERIES = """BEGIN:VCALENDAR\r
VERSION:2.0\r
X-WR-CALNAME:Team\r
BEGIN:VEVENT\r
UID:series-1@fx\r
DTSTART:20261207T100000\r
DTEND:20261207T110000\r
RRULE:FREQ=WEEKLY;COUNT=6\r
EXDATE:20261228T100000\r
SUMMARY:Weekly sync\r
END:VEVENT\r
BEGIN:VEVENT\r
UID:series-1@fx\r
RECURRENCE-ID:20261214T100000\r
DTSTART:20261215T150000\r
DTEND:20261215T160000\r
SUMMARY:Weekly sync (moved)\r
END:VEVENT\r
END:VCALENDAR\r
"""

# ── 1. .ics import: an override replaces its day, the series skips it, re-import adds nothing ─────────
fresh_home()
tmp = tempfile.mkdtemp(dir=HOME)
write(os.path.join(tmp, "team.ics"), SERIES)
r = io("import-ics", os.path.join(tmp, "team.ics"))
check("import: series + override both added", r.get("ok") and r.get("added") == 2, r)
ev = rows(pred=lambda e: "Weekly sync" in e["title"])
days = [(e["iso"], e["start"], e["title"]) for e in ev]
check("import: the override is on its new day/time", ("2026-12-15", "15:00", "Weekly sync (moved)") in days, days)
check("import: the replaced day (12-14) is not shown twice", not any(d[0] == "2026-12-14" for d in days), days)
check("import: the EXDATE day (12-28) is skipped", not any(d[0] == "2026-12-28" for d in days), days)
check("import: 4 series days + 1 override", len(days) == 5, days)
mv = next(e for e in ev if e["title"].endswith("(moved)"))
check("import: the override is linked to its series", bool(mv["seriesId"]), mv)
r = io("import-ics", os.path.join(tmp, "team.ics"))
check("import again: nothing doubled", r.get("ok") and r.get("added") == 0 and r.get("skipped") == 2, r)
master = next(e for e in ev if e["title"] == "Weekly sync")
io("delete", master["id"], "all")
check("delete the whole series: its override goes too", not rows(pred=lambda e: "Weekly sync" in e["title"]))

# ── 2. export round trip: a day changed on its own is written as RECURRENCE-ID of the series ───────────
fresh_home()
s = io("save", json.dumps({"title": "Standup", "date": "2026-12-07", "start": "09:30", "end": "09:45", "repeat": "weekly", "count": 5}))
io("save", json.dumps({"id": s["id"], "title": "Standup (late)", "date": "2026-12-14", "start": "11:00", "end": "11:15",
                       "scope": "one", "occ": "2026-12-14"}))
io("delete", s["id"], "one", "2026-12-21")
before = sorted((e["iso"], e["start"], e["title"]) for e in rows(pred=lambda e: "Standup" in e["title"]))
out = os.path.join(tmp, "out.ics")
r = io("export-ics", out, json.dumps({"all": True}))
check("export: ok", r.get("ok"), r)
text = open(out, encoding="utf-8").read()
uids = [ln for ln in text.splitlines() if ln.startswith("UID:")]
check("export: the changed day carries the series' UID + RECURRENCE-ID", "RECURRENCE-ID:20261214T093000" in text and len(set(uids)) == 1, text)
check("export: the series EXDATEs only the deleted day, not the changed one",
      "EXDATE:20261221T093000" in text and "20261214T093000" not in [x for ln in text.splitlines() if ln.startswith("EXDATE") for x in ln.split(":")[1].split(",")], text)
fresh_home()
r = io("import-ics", out)
after = sorted((e["iso"], e["start"], e["title"]) for e in rows(pred=lambda e: "Standup" in e["title"]))
check("round trip: the same days and times after export + import", before == after, (before, after))

# ── 3. a bad .ics: plain words, nothing written ────────────────────────────────────────────────────────
fresh_home()
write(os.path.join(tmp, "bad.ics"), "this is not a calendar\x00\x01")
write(os.path.join(tmp, "half.ics"), "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:no start\r\nEND:VEVENT\r\nBEGIN:VEVENT\r\nDTSTART:2026XX01\r\nSUMMARY:bad date\r\nEND:VEVENT\r\n")
p = io("import-preview", os.path.join(tmp, "bad.ics"))
check("bad .ics: preview says there is nothing to import", (not p.get("ok")) or p.get("count", 0) == 0, p)
r = io("import-ics", os.path.join(tmp, "half.ics"))
check("broken events are skipped, not crashed on", r.get("ok") and r.get("added") == 0, r)
check("bad .ics: no events appeared", rows() == [] or all(e.get("source") == "holiday" for e in rows()))

# ── 3b. Outlook writes Windows zone names: "Eastern Standard Time" is America/New_York, not this machine's zone
fresh_home()
write(os.path.join(tmp, "outlook.ics"), "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:o1@fx\r\nDTSTART;TZID=Tokyo Standard Time:20261210T090000\r\n"
      "DTEND;TZID=Tokyo Standard Time:20261210T100000\r\nSUMMARY:Tokyo call\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n")
io("import-ics", os.path.join(tmp, "outlook.ics"))
tk = rows(pred=lambda e: e["title"] == "Tokyo call")
check("a Windows zone name maps to its IANA zone", len(tk) == 1 and tk[0]["tz"] == "Asia/Tokyo", tk)

io("save", json.dumps({"title": "Berlin call", "date": "2026-12-10", "start": "09:00", "end": "10:00", "tz": "Europe/Berlin"}))
io("export-ics", os.path.join(tmp, "tz.ics"), json.dumps({"all": True}))
t = open(os.path.join(tmp, "tz.ics"), encoding="utf-8").read().replace("\r\n", "\n")
check("every TZID used has a VTIMEZONE", "BEGIN:VTIMEZONE\nTZID:Europe/Berlin" in t and "TZID:Asia/Tokyo" in t, t[:600])
check("VTIMEZONE onsets are in the old offset (spring forward at 02:00 local)",
      "BEGIN:DAYLIGHT\nDTSTART:20260329T020000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0200" in t, t[:900])

# ── fixture server ─────────────────────────────────────────────────────────────────────────────────────
SRV = tempfile.mkdtemp(dir=HOME)
port, hport = free_port(), free_port()
servers = fx.serve(SRV, port, os.path.join(CERTS, "server.pem"), os.path.join(CERTS, "server.key"), hport, "u", "s3cret-pw")
base, hbase = "https://127.0.0.1:%d" % port, "http://127.0.0.1:%d" % hport
write(os.path.join(SRV, "feeds", "team.ics"), SERIES)

# ── 4. subscriptions ───────────────────────────────────────────────────────────────────────────────────
fresh_home()
r = io("sub-add", json.dumps({"url": base.replace("https", "webcal") + "/feeds/team.ics"}))
check("subscribe (webcal://) works over https", r.get("ok") and r.get("count") == 2, r)
cid = r["calendar"]["id"]
ev = rows(pred=lambda e: e["calendar"] == cid)
check("subscribed: override on its day, replaced day skipped",
      any(e["iso"] == "2026-12-15" and e["start"] == "15:00" for e in ev) and not any(e["iso"] == "2026-12-14" for e in ev), ev)
check("subscribed events are read-only", all(e["readOnly"] for e in ev))
ids0 = {e["id"] for e in ev}
r = io("save", json.dumps({"id": ev[0]["id"], "title": "hack"}))
check("a read-only feed cannot be edited", not r.get("ok") and "read-only" in r.get("error", ""), r)
r = io("delete", ev[0]["id"], "all")
check("a read-only feed cannot be deleted from", not r.get("ok"), r)
write(os.path.join(SRV, "feeds", "team.ics"), SERIES.replace("SUMMARY:Weekly sync\r", "SUMMARY:Weekly sync v2\r"))
r = io("sub-refresh", cid)
ev2 = rows(pred=lambda e: e["calendar"] == cid)
check("refresh picks up the change", r["results"][0]["ok"] and any(e["title"] == "Weekly sync v2" for e in ev2), ev2)
check("refresh keeps the same ids (selection / undo / alerts still point right)", {e["id"] for e in ev2} == ids0)
c = next(x for x in io("calendars")["calendars"] if x["id"] == cid)
io("sub-set", json.dumps({"id": cid, "interval": 15}))
write(os.path.join(SRV, "feeds", "team.ics"), "")
os.unlink(os.path.join(SRV, "feeds", "team.ics"))
r = io("sub-refresh", cid)
check("a failed refresh says why", not r["results"][0]["ok"] and r["results"][0]["error"], r)
check("a failed refresh keeps the last good copy", len(rows(pred=lambda e: e["calendar"] == cid)) == len(ev2))
c = next(x for x in io("calendars")["calendars"] if x["id"] == cid)
check("the failure is recorded on the calendar", bool(c["sub"]["error"]), c)
r = io("sub-add", json.dumps({"url": base + "/feeds/fail.ics"}))
check("subscribing to a failing address creates nothing", not r.get("ok") and len(io("calendars")["calendars"]) == 2, r)
r = io("sub-add", json.dumps({"url": base + "/feeds/notcal.ics"}))
check("an address that is not a calendar is refused in words", not r.get("ok") and ".ics" in r.get("error", ""), r)

# ── 5. CalDAV accounts ─────────────────────────────────────────────────────────────────────────────────
fresh_home()
acc = lambda op, p=None: run("nyxus_accounts.py", op, stdin=json.dumps(p) if p is not None else None)   # noqa: E731
open(os.path.join(SRV, "requests.log"), "w").close()
r = acc("discover", {"server": hbase + "/", "user": "u", "password": "s3cret-pw"})
check("http:// server refused (HTTPS only)", not r.get("ok") and "https" in r.get("error", ""), r)
r = acc("add", {"server": hbase + "/", "user": "u", "password": "s3cret-pw", "calendars": [{"url": hbase + "/cal/u/work/"}]})
check("http:// account refused", not r.get("ok"), r)
log = open(os.path.join(SRV, "requests.log")).read()
check("nothing was ever sent over plain http", "http " not in log, log)
r = acc("discover", {"server": base + "/", "user": "u", "password": "wrong"})
check("a wrong password is said plainly", not r.get("ok") and "refused" in r.get("error", ""), r)
r = acc("discover", {"server": base + "/", "user": "u", "password": "s3cret-pw"})
names = sorted(c["name"] for c in r.get("calendars", []))
check("discover finds the event calendars (not the task list)", r.get("ok") and names == ["Shared (read-only)", "Work (server)"], r)
wr = {c["name"]: c.get("writable") for c in r.get("calendars", [])}
check("discover reads the privilege set: the shared one is read-only before any write", wr == {"Work (server)": True, "Shared (read-only)": False}, wr)
r = acc("add", {"server": base + "/", "user": "u", "password": "s3cret-pw", "calendars": r["calendars"]})
check("add the account", r.get("ok") and r.get("added") == 2, r)
raw = open(os.path.join(HOME, ".config/nyxus/accounts.json")).read()
check("the password is NOT in accounts.json", "s3cret-pw" not in raw)
check("accounts.json is private (0600)", oct(os.stat(os.path.join(HOME, ".config/nyxus/accounts.json")).st_mode & 0o777) == "0o600")
leaked = [f for f in glob.glob(os.path.join(HOME, ".config/**/*"), recursive=True) + glob.glob(os.path.join(HOME, ".local/**/*"), recursive=True)
          if os.path.isfile(f) and "s3cret-pw" in open(f, errors="replace").read()]
check("the password is in no plain file at all", leaked == [], leaked)
check("the password IS in the keyring (secret-tool stand-in)", "s3cret-pw" in open(os.path.join(HOME, ".fake-keyring.json")).read())
cals = io("calendars")["calendars"]
W = next(c for c in cals if c["name"].startswith("Work"))
RO = next(c for c in cals if c["name"].startswith("Shared"))
check("CalDAV calendars are two-way", W["sub"]["writable"] and W["sub"]["account"], W)

r = io("save", json.dumps({"title": "Planning", "date": "2026-12-08", "start": "09:00", "end": "10:00", "calendar": W["id"],
                           "repeat": "weekly", "count": 4, "alerts": [15]}))
check("create on the server calendar", r.get("ok"), r)
files = glob.glob(os.path.join(SRV, "cal/work/*.ics"))
check("the event is now on the server", len(files) == 1 and "SUMMARY:Planning" in open(files[0]).read(), files)
eid = r["id"]
io("sub-refresh", W["id"])
check("its id survives a refresh", any(e["id"] == eid for e in rows(pred=lambda e: e["calendar"] == W["id"])))
r = io("save", json.dumps({"id": eid, "title": "Planning (moved)", "date": "2026-12-16", "start": "14:00", "end": "15:00",
                           "scope": "one", "occ": "2026-12-15"}))
srv = open(files[0], encoding="utf-8", newline="").read()
check("edit ONE day: written as RECURRENCE-ID in the same server object", r.get("ok") and "RECURRENCE-ID:20261215T090000" in srv
      and srv.count("BEGIN:VEVENT") == 2, srv)
io("sub-refresh", W["id"])
ev = rows(pred=lambda e: e["calendar"] == W["id"])
check("after a refresh: the moved day, the series skips 12-15",
      any(e["iso"] == "2026-12-16" and e["start"] == "14:00" for e in ev) and not any(e["iso"] == "2026-12-15" for e in ev), ev)
check("two-way events are editable here", all(not e["readOnly"] for e in ev))
plan = io("alerts")
check("their alerts are planned (reminders fire for them)", any(a["ref"] == eid for a in plan["alerts"]), plan)
with open(files[0], "rb") as fh:
    b = fh.read()
with open(files[0], "wb") as fh:
    fh.write(b.replace(b"SUMMARY:Planning\r\n", b"SUMMARY:Changed on the phone\r\n"))
r = io("save", json.dumps({"id": eid, "title": "My edit", "scope": "all"}))
check("a change made elsewhere is never overwritten (412 -> plain words)", not r.get("ok") and "changed on the server" in r.get("error", ""), r)
check("... and the calendar now shows the server's version", any(e["title"] == "Changed on the phone" for e in rows(pred=lambda e: e["calendar"] == W["id"])))
r = io("delete", eid, "all")
check("delete the series (and its moved day) on the server", r.get("ok") and not glob.glob(os.path.join(SRV, "cal/work/*.ics")), r)
u = io("restore", json.dumps(r["undo"]))
check("undo puts it back on the server", u.get("ok") and len(glob.glob(os.path.join(SRV, "cal/work/*.ics"))) == 1, u)
loc = io("save", json.dumps({"title": "Local errand", "date": "2026-12-10", "start": "08:00", "end": "08:30"}))
r = io("save", json.dumps({"id": loc["id"], "calendar": W["id"]}))
agenda = open(os.path.join(HOME, ".config/nyxus/agenda.json")).read()
check("move a local event to the server calendar", r.get("ok") and "Local errand" not in agenda
      and any("Local errand" in open(f).read() for f in glob.glob(os.path.join(SRV, "cal/work/*.ics"))), r)
u = io("restore", json.dumps(r["undo"]))
agenda = open(os.path.join(HOME, ".config/nyxus/agenda.json")).read()
check("undo the move: back home, gone from the server", u.get("ok") and "Local errand" in agenda
      and not any("Local errand" in open(f).read() for f in glob.glob(os.path.join(SRV, "cal/work/*.ics"))), u)
check("the read-only calendar is added read-only", RO["sub"]["writable"] is False and W["sub"]["writable"] is True, (RO, W))
# a server that does not say (no privilege set) is taken as writable until it refuses: the first 403 marks it read-only
cj = os.path.join(HOME, ".config/nyxus/calendars.json")
d = json.load(open(cj))
for c in (d["calendars"] if isinstance(d, dict) else d):
    if c["id"] == RO["id"]:
        c["sub"]["writable"] = True
json.dump(d, open(cj, "w"))
r = io("save", json.dumps({"title": "Nope", "date": "2026-12-09", "calendar": RO["id"]}))
check("a calendar the server will not let us write: plain words", not r.get("ok") and "does not let you" in r.get("error", ""), r)
ro = next(c for c in io("calendars")["calendars"] if c["id"] == RO["id"])
check("... and it is read-only from then on", not ro["sub"]["writable"], ro)
check("... nothing was left on it", not glob.glob(os.path.join(SRV, "cal/ro/*.ics")))
log = open(os.path.join(SRV, "requests.log")).read()
check("every request with a password went over https", all(ln.startswith("https") for ln in log.splitlines() if ln.endswith(" auth")), log)
sys.path.insert(0, WT)
import nyxus_accounts as A  # noqa: E402
check("a redirect off https is refused", A.discover(base + "/redirect-http", "u", "s3cret-pw").get("ok") is False)

# ── 6. crash-safe saves: a crash between writing the new copy and the rename keeps the old file ────────
fresh_home()
io("save", json.dumps({"title": "Keep me", "date": "2026-12-11"}))
ag = os.path.join(HOME, ".config/nyxus/agenda.json")
good = open(ag).read()
code = ("import os, sys, json; sys.path.insert(0, %r); import nyxus_safe as s\n"
        "os.replace = lambda *a: os.kill(os.getpid(), 9)\n"
        "s.write_json(%r, {'items': []})\n") % (WT, ag)
p = subprocess.run([sys.executable, "-c", code], capture_output=True, env=dict(os.environ))
check("killed mid-save (-9)", p.returncode == -9, p.returncode)
check("the old file is intact after the crash", open(ag).read() == good)
check("the old file still parses and has the event", "Keep me" in json.dumps(json.load(open(ag))))
for sv in servers:
    sv.shutdown()
print(("ALL PASS" if fails == 0 else "FAILURES") + " — %d failure(s)" % fails)
sys.exit(1 if fails else 0)
