#!/usr/bin/env python3
"""
NYXUS Calendars — the "which calendar is this event on" layer, and .ics export.

WHY A SEPARATE FILE. `agenda.json` is one shared store: Calendar, Reminders and
the reminder daemon all read and write `{"items": [...]}` through
nyxus_agenda.save_agenda(), which rewrites the WHOLE file as exactly that shape.
Anything else put in it (a "calendars" key) would be silently dropped the next
time any of them saved. So the list of calendars lives in its own file,
~/.config/nyxus/calendars.json, and an event only carries ONE additive field,
`calendar` (a calendar id).

BACKWARD COMPATIBLE BY CONSTRUCTION
  * No calendars.json -> there is exactly one calendar, the built-in default
    ("my", "My calendar"). Nothing is written until the person changes
    something, so reading never touches the disk.
  * An event with no `calendar` field, or one naming a calendar that no longer
    exists, belongs to the default calendar. agenda.json written before this
    file existed loads and shows unchanged.
  * Code that does not know about calendars (Reminders, the daemon) keeps
    working: it only ever .get()s the fields it knows and writes the rest back.

Standard library only; no display. The one thing asked of the network is the server's own copy of an
event that is about to be changed there (through nyxus_accounts, see WRITING A CHANGE BACK).
"""
from __future__ import annotations

import copy
import json
import os
import re
import sys
import uuid
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

import nyxus_safe as _safe
from nyxus_agenda import _parse, load_agenda, occurrences

STORE = Path(os.path.expanduser("~/.config/nyxus/calendars.json"))

DEFAULT_ID = "my"
DEFAULT_NAME = "My calendar"

#: Colour SLOTS, not colours. The window maps each slot to a Theme token, so a
#: calendar follows the look (ice / magma) instead of carrying a hex literal.
PALETTE = ("teal", "azure", "violet", "green", "plum", "indigo", "gold", "accent")

#: View preferences kept beside the calendars. Whitelisted so a hand-edited
#: file cannot put nonsense in front of the UI.
PREF_DEFAULTS = {
    "weekStart": "mon",        # mon | sun
    "colourBy": "auto",        # auto | calendar | category  (auto: by category until there are two calendars)
    "weekNums": False,
    "dayStartHour": 7,         # where the week/day grids open scrolled to
    "hideDone": False,
    "tz2": "",                 # a second time zone beside the hours of the week/day grid ("" = none)
    "holidays": True,          # days of note (Holidays.qml) on the grids and the agenda
    "defaultAlert": -1,        # the alert a new event starts with (minutes before, -1 = none)
    "defaultLen": 60,          # how long a new timed event is (minutes)
    "lastView": "month",       # the view the window reopens on
}
PREF_CHOICES = {"weekStart": ("mon", "sun"), "colourBy": ("auto", "calendar", "category"),
                "lastView": ("month", "week", "day", "agenda", "year")}
PREF_RANGES = {"dayStartHour": (0, 23), "defaultAlert": (-1, 40320), "defaultLen": (15, 1440)}

LAST_NOTE = ""


# ── the store ────────────────────────────────────────────────────────────

def _valid(d) -> bool:
    return isinstance(d, dict) and isinstance(d.get("calendars", []), list)


def _clean_cal(c: dict, taken: set[str]) -> dict | None:
    if not isinstance(c, dict):
        return None
    cid = str(c.get("id") or "").strip()
    if not cid or cid in taken:
        return None
    name = str(c.get("name") or "").strip() or ("Calendar" if cid != DEFAULT_ID else DEFAULT_NAME)
    colour = c.get("colour") if c.get("colour") in PALETTE else PALETTE[len(taken) % len(PALETTE)]
    out = {"id": cid, "name": name, "colour": colour,
           "visible": bool(c.get("visible", True)),
           "muted": bool(c.get("muted", False)),          # its events do not alert
           "created": str(c.get("created") or "")}
    sub = _clean_sub(c.get("sub"))
    if sub:
        out["sub"] = sub                                   # a subscribed (read-only) calendar
    return out


#: how often a subscription is refreshed, in minutes (never faster than every 15 minutes)
SUB_INTERVALS = (15, 60, 360, 720, 1440, 10080)


def _clean_sub(s) -> dict | None:
    """A subscription: {"url", "interval", "last", "tried", "error", "count", "account"}. None when it is not one."""
    if not isinstance(s, dict) or not str(s.get("url") or "").strip():
        return None
    try:
        iv = int(s.get("interval") or 1440)
    except (TypeError, ValueError, OverflowError):
        iv = 1440
    return {"url": str(s["url"]).strip()[:2000], "interval": max(15, min(10080, iv)),
            "last": str(s.get("last") or ""), "tried": str(s.get("tried") or ""),
            "error": str(s.get("error") or "")[:300], "count": s["count"] if isinstance(s.get("count"), int) else 0,
            "account": str(s.get("account") or "")[:80],
            "writable": bool(s.get("writable")) and bool(str(s.get("account") or "").strip())}   # two-way CalDAV


def set_sub(cid: str, fields: dict) -> str:
    """Merge `fields` into a calendar's subscription record. "" or an error text."""
    store = load()
    for c in store["calendars"]:
        if c["id"] == cid and c.get("sub"):
            c["sub"] = _clean_sub({**c["sub"], **fields})
            return save(store)
    return "That calendar is not a subscription."


def load() -> dict:
    """{"calendars": [...], "default": id, "prefs": {...}} — always at least the
    default calendar, always first. Never raises, and never changes the list: a damaged
    file is set aside, and one with entries that are no calendars is copied (nyxus_safe)."""
    global LAST_NOTE
    data, note = _safe.read_json(STORE, validate=_valid)
    if note:
        LAST_NOTE = note
    data = data if isinstance(data, dict) else {}
    taken: set[str] = set()
    cals: list[dict] = []
    for raw in data.get("calendars", []):
        c = _clean_cal(raw, taken)
        if c:
            taken.add(c["id"])
            cals.append(c)
    saved = data.get("prefs") or {}
    if len(cals) != len(data.get("calendars", [])) or not isinstance(saved, dict):
        LAST_NOTE = _safe.keep_copy(STORE)                 # the next save drops what is no calendar
        saved = saved if isinstance(saved, dict) else {}
    if DEFAULT_ID not in taken:
        cals.insert(0, {"id": DEFAULT_ID, "name": DEFAULT_NAME, "colour": PALETTE[0],
                        "visible": True, "muted": False, "created": ""})
    else:
        cals.sort(key=lambda c: 0 if c["id"] == DEFAULT_ID else 1)   # stable: default first
    prefs = dict(PREF_DEFAULTS)
    for k, v in saved.items():
        ok, v = _pref(k, v)
        if ok:
            prefs[k] = v
    return {"calendars": cals, "default": DEFAULT_ID, "prefs": prefs}


def _pref(k: str, v):
    """(accepted, coerced value) for one preference."""
    if k not in PREF_DEFAULTS:
        return False, None
    if k in PREF_CHOICES:
        return (v in PREF_CHOICES[k]), v
    if isinstance(PREF_DEFAULTS[k], bool):
        return True, bool(v)
    if k == "tz2":
        v = str(v or "")
        return (v == "" or valid_tz(v)), v
    lo, hi = PREF_RANGES.get(k, (0, 23))
    try:
        return True, max(lo, min(hi, int(v)))
    except (TypeError, ValueError, OverflowError):
        return False, None


def valid_tz(name: str) -> bool:
    """An IANA zone this machine knows (zoneinfo), e.g. "Europe/London"."""
    if not name or "/" not in name and name != "UTC":
        return False
    try:
        from zoneinfo import ZoneInfo
        ZoneInfo(name)
        return True
    except Exception:
        return False


def save(store: dict) -> str:
    return _safe.write_json(STORE, {"version": 1, "calendars": store["calendars"],
                                    "prefs": store["prefs"]}, indent=2)


def by_id(store: dict) -> dict[str, dict]:
    return {c["id"]: c for c in store["calendars"]}


def resolve(item: dict, cals: dict[str, dict]) -> dict:
    """The calendar an agenda item belongs to (default when unset/unknown)."""
    c = cals.get(str(item.get("calendar") or ""))
    return c if c else cals[DEFAULT_ID]


def counts(items: list[dict], cals: dict[str, dict]) -> dict[str, int]:
    out = {cid: 0 for cid in cals}
    for it in items:
        if it.get("kind", "event") == "reminder":
            continue
        out[resolve(it, cals)["id"]] += 1
    return out


# ── editing calendars ────────────────────────────────────────────────────

def _slug(name: str) -> str:
    s = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:24] or "cal"
    return s + "-" + uuid.uuid4().hex[:6]


def _name_taken(store: dict, name: str, skip: str = "") -> bool:
    n = name.strip().casefold()
    return any(c["name"].strip().casefold() == n and c["id"] != skip for c in store["calendars"])


def upsert(p: dict) -> dict:
    """Create or edit one calendar. -> {"ok", "calendar"} or {"ok": False, "error"}."""
    store = load()
    cals = by_id(store)
    cid = str(p.get("id") or "")
    old = cals.get(cid) if cid else None
    if cid and old is None and cid != DEFAULT_ID:
        return {"ok": False, "error": "That calendar no longer exists."}
    name = str(p.get("name", old["name"] if old else "")).strip()
    if not name:
        return {"ok": False, "error": "Give the calendar a name."}
    if len(name) > 60:
        return {"ok": False, "error": "That name is too long (60 characters at most)."}
    if _name_taken(store, name, cid):
        return {"ok": False, "error": "You already have a calendar with that name."}
    colour = p.get("colour", old["colour"] if old else None)
    if colour not in PALETTE:
        used = [c["colour"] for c in store["calendars"]]
        colour = next((s for s in PALETTE if s not in used), PALETTE[len(used) % len(PALETTE)])
    visible = bool(p.get("visible", old["visible"] if old else True))
    muted = bool(p.get("muted", old.get("muted", False) if old else False))
    if old is None:
        cal = {"id": _slug(name), "name": name, "colour": colour, "visible": visible,
               "muted": muted, "created": datetime.now().isoformat(timespec="seconds")}
        if _clean_sub(p.get("sub")):
            cal["sub"] = _clean_sub(p.get("sub"))
        store["calendars"].append(cal)
    else:
        cal = old
        cal.update(name=name, colour=colour, visible=visible, muted=muted)
        if not any(c["id"] == cal["id"] for c in store["calendars"]):
            store["calendars"].insert(0, cal)      # the default, first time it is edited
    err = save(store)
    return {"ok": False, "error": err} if err else {"ok": True, "calendar": cal}


def set_visible(states: dict) -> dict:
    """states: {calendarId: bool, ...} applied in ONE write."""
    store = load()
    cals = by_id(store)
    for cid, on in states.items():
        if cid in cals:
            cals[cid]["visible"] = bool(on)
    if DEFAULT_ID in cals and not any(c["id"] == DEFAULT_ID for c in store["calendars"]):
        store["calendars"].insert(0, cals[DEFAULT_ID])
    err = save(store)
    return {"ok": False, "error": err} if err else {"ok": True}


def set_prefs(p: dict) -> dict:
    store = load()
    for k, v in p.items():
        ok, v = _pref(k, v)
        if ok:
            store["prefs"][k] = v          # a bad value is dropped; the stored one stays
    err = save(store)
    if err:
        return {"ok": False, "error": err}
    return {"ok": True, "prefs": load()["prefs"]}


def delete(cid: str, mode: str, target: str, items: list[dict]) -> tuple[dict, list[dict] | None]:
    """Delete a calendar. mode "move" re-files its events onto `target` (default
    calendar when blank); mode "delete" removes them with it. Returns
    (result, new_items | None) — the caller writes agenda.json, so the two
    files are saved in a safe order (events first, then the calendar list)."""
    store = load()
    cals = by_id(store)
    if cid == DEFAULT_ID:
        return {"ok": False, "error": "The default calendar cannot be deleted. Its events stay where they are; you can rename it."}, None
    if cid not in cals:
        return {"ok": False, "error": "That calendar no longer exists."}, None
    tgt = target if target in cals and target != cid else DEFAULT_ID
    out, moved, removed, removed_ids = [], 0, 0, []
    for it in items:
        if it.get("kind", "event") != "reminder" and str(it.get("calendar") or "") == cid:
            if mode == "delete":
                removed += 1
                removed_ids.append(it.get("id"))
                continue
            it["calendar"] = tgt
            moved += 1
        out.append(it)
    return {"ok": True, "moved": moved, "removed": removed, "removed_ids": removed_ids, "target": tgt}, out


def forget(cid: str) -> str:
    """Drop a calendar from the list (after its events were dealt with)."""
    store = load()
    store["calendars"] = [c for c in store["calendars"] if c["id"] != cid or c["id"] == DEFAULT_ID]
    return save(store)


# ── .ics EXPORT ──────────────────────────────────────────────────────────

def _esc(v: str) -> str:
    return (str(v).replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,")
            .replace("\r\n", "\\n").replace("\n", "\\n").replace("\r", "\\n"))


def _fold(line: str) -> list[str]:
    """RFC 5545 §3.1: lines are at most 75 OCTETS; continuation lines start with
    one space. Never splits a multi-byte character."""
    raw = line.encode("utf-8")
    if len(raw) <= 75:
        return [line]
    out, cur, curlen, limit = [], "", 0, 75
    for ch in line:
        n = len(ch.encode("utf-8"))
        if curlen + n > limit:
            out.append(cur)
            cur, curlen, limit = " " + ch, 1 + n, 75
        else:
            cur += ch
            curlen += n
    out.append(cur)
    return out


def _dt(d: datetime) -> str:
    return d.strftime("%Y%m%dT%H%M%S")


def _trigger(minutes: int) -> str:
    if minutes == 0:
        return "PT0S"
    if minutes % 1440 == 0:
        return f"-P{minutes // 1440}D"
    if minutes % 60 == 0:
        return f"-PT{minutes // 60}H"
    return f"-PT{minutes}M"


def _alarm(minutes: int, title: str) -> list[str]:
    return ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:" + _esc(title or "Reminder"), "TRIGGER:" + _trigger(minutes), "END:VALARM"]


def _guest(who: dict) -> str | None:
    """The line for one invitee. Somebody without an address cannot be an ATTENDEE."""
    nm, mail = str(who.get("name") or "").strip(), str(who.get("email") or "").strip()
    cn = (';CN="' + nm.replace('"', "'") + '"') if nm else ""
    if mail:
        return "ATTENDEE" + cn + ";ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:" + mail
    return "X-NYXUS-INVITEE" + cn + ":no-address" if nm else None


WEEKDAYS = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")


def _rrule(it: dict, until: str) -> str:
    """The repeat rule as the editor has it. `until`: its last day, already written the way the start needs it."""
    from nyxus_agenda import month_nth, rule_of
    rep, interval, wk, count, _u = rule_of(it)
    rule = "FREQ=" + rep.upper()
    if interval > 1:
        rule += f";INTERVAL={interval}"
    if rep == "weekly" and wk:
        rule += ";BYDAY=" + ",".join(WEEKDAYS[d] for d in wk)
    if rep == "monthly" and month_nth(it):
        rule += f";BYDAY={month_nth(it)}" + WEEKDAYS[_parse(it["due"]).weekday()]
    if count:
        rule += f";COUNT={count}"
    elif until:
        rule += ";UNTIL=" + until
    return rule


def _until(it: dict, form: tuple[str, str]) -> str:
    """The last day of a series as its rule says it: a date, or the end of that day. RFC 5545 §3.3.10 wants it in UTC
    as soon as the start has a zone (`form`, see _form)."""
    try:
        d = date.fromisoformat(it.get("until") or "")
    except ValueError:
        return ""
    if form[0] == "date":
        return d.strftime("%Y%m%d")
    end = datetime(d.year, d.month, d.day, 23, 59, 59)
    if form[0] == "float":
        return _dt(end)
    tz = str(it.get("tz") or "")
    if tz and valid_tz(tz):
        from zoneinfo import ZoneInfo
        end = end.replace(tzinfo=ZoneInfo(tz))
    return _dt(end.astimezone(timezone.utc)) + "Z"          # no zone of its own: this machine's


def uid_of(it: dict) -> str:
    return str(it.get("uid") or "") or f"{it.get('id') or uuid.uuid4().hex}@nyxus.local"


def _rid_line(day: str, master: dict) -> str | None:
    """RECURRENCE-ID of the occurrence on `day` of `master` (same value type and zone as its DTSTART)."""
    mb = _parse(master.get("due"))
    try:
        d = date.fromisoformat(str(day))
    except ValueError:
        return None
    if mb is None:
        return None
    if master.get("all_day"):
        return "RECURRENCE-ID;VALUE=DATE:" + d.strftime("%Y%m%d")
    tz = str(master.get("tz") or "")
    tzp = (";TZID=" + tz) if (tz and valid_tz(tz)) else ""
    return "RECURRENCE-ID" + tzp + ":" + d.strftime("%Y%m%d") + mb.strftime("T%H%M%S")


def _vevent(it: dict, cal: dict, stamp: str, uid: str | None = None, rid: str | None = None,
            keep_ex: frozenset = frozenset()) -> list[str] | None:
    """One VEVENT. `uid` + `rid` (a RECURRENCE-ID line) make it an override of a series; `keep_ex`
    are days the series must NOT list as EXDATE because an override replaces them."""
    base = _parse(it.get("due"))
    if base is None:
        return None
    all_day = bool(it.get("all_day"))
    uid = uid or uid_of(it)
    L = ["BEGIN:VEVENT", f"UID:{uid}", f"DTSTAMP:{stamp}"]
    if rid:
        L.append(rid)
    end = _parse(it.get("end"))
    tz = str(it.get("tz") or "")
    tzp = (";TZID=" + tz) if (tz and valid_tz(tz)) else ""
    if all_day:
        last = end.date() if (end and end.date() > base.date()) else base.date()
        L.append("DTSTART;VALUE=DATE:" + base.strftime("%Y%m%d"))
        L.append("DTEND;VALUE=DATE:" + (last + timedelta(days=1)).strftime("%Y%m%d"))   # DTEND is exclusive
    else:
        L.append("DTSTART" + tzp + ":" + _dt(base))
        if end and end > base:
            L.append("DTEND" + tzp + ":" + _dt(end))
    L.append("SUMMARY:" + _esc(it.get("title") or "(no title)"))
    if it.get("location"):
        L.append("LOCATION:" + _esc(it["location"]))
    if it.get("notes"):
        L.append("DESCRIPTION:" + _esc(it["notes"]))
    L += filter(None, (_guest(who) for who in it.get("invitees") or []))
    cat = it.get("category")
    if cat and cat != "General":
        L.append("CATEGORIES:" + _esc(cat))
    rep = (it.get("repeat") or "none").lower()
    if rep in ("daily", "weekly", "monthly", "yearly"):
        form = ("date", ";VALUE=DATE") if all_day else ("zone", tzp) if tzp else ("float", "")
        L.append("RRULE:" + _rrule(it, _until(it, form)))
        ex = [e for e in (it.get("exdates") or []) if re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(e)) and e not in keep_ex]
        if ex:
            if all_day:
                L.append("EXDATE;VALUE=DATE:" + ",".join(e.replace("-", "") for e in ex))
            else:
                L.append("EXDATE" + tzp + ":" + ",".join(e.replace("-", "") + base.strftime("T%H%M%S") for e in ex))
    for remind in alerts_of(it):
        L += _alarm(remind, it.get("title"))
    if it.get("done"):
        L.append("STATUS:CONFIRMED")
    L.append("X-NYXUS-CALENDAR:" + _esc(cal["name"]))
    L.append("END:VEVENT")
    return L


def alerts_of(it: dict) -> list[int]:
    """An event's alert lead times in minutes, earliest-to-fire last. `alerts`
    (a list, additive) wins; an item that only has the old single `remind`
    gives that one."""
    out = []
    raw = it.get("alerts")
    if isinstance(raw, list):
        for a in raw:
            try:
                a = int(a)
            except (TypeError, ValueError, OverflowError):
                continue
            if 0 <= a <= 40320 and a not in out:
                out.append(a)
    else:
        try:
            r = int(it.get("remind", -1))
        except (TypeError, ValueError):
            r = -1
        if r >= 0:
            out.append(r)
    return sorted(out)[:5]


def pick_items(opts: dict, extra: list[dict] | None = None) -> tuple[list[dict], dict, list[dict], list[dict]]:
    """Choose what an export carries. opts: {event: id} | {calendar: id} |
    {calendars: [ids]} | {all: true}, optionally {from, to} (YYYY-MM-DD, series
    that land inside the range are kept whole). Reminders (kind "reminder") are
    not events and are left out. -> (items, cals_by_id, calendars_used, skipped)."""
    store = load()
    cals = by_id(store)
    items = load_agenda() + list(extra or [])            # extra: the cached events of subscribed calendars
    skipped = [i for i in items if i.get("kind", "event") == "reminder"]
    items = [i for i in items if i.get("kind", "event") != "reminder"]
    if opts.get("event"):
        items = [i for i in items if i.get("id") == opts["event"]]
    else:
        want = None
        if opts.get("calendar"):
            want = {str(opts["calendar"])}
        elif opts.get("calendars"):
            want = {str(c) for c in opts["calendars"]}
        elif not opts.get("all"):
            want = {c["id"] for c in store["calendars"] if c["visible"]}
        if want is not None:
            items = [i for i in items if resolve(i, cals)["id"] in want]
    a, b = opts.get("from"), opts.get("to")
    if a and b:
        try:
            da, db = date.fromisoformat(a), date.fromisoformat(b)
            from nyxus_agenda import span_days
            items = [i for i in items if occurrences(i, da - timedelta(days=span_days(i)), db)]
        except ValueError:
            pass
    used, seen = [], set()
    for i in items:
        c = resolve(i, cals)
        if c["id"] not in seen:
            seen.add(c["id"])
            used.append(c)
    return items, cals, used, skipped


def _zones(items: list[dict]) -> list[str]:
    """RFC 5545 §3.6.5: every TZID used needs a VTIMEZONE (Outlook and some CalDAV servers insist). Built
    from the zone database: one observance per offset change, from the year before the earliest event to
    three years after the latest (each STANDARD / DAYLIGHT with its own DTSTART, no rules to get wrong)."""
    from zoneinfo import ZoneInfo
    zones, years = set(), []
    for it in items:
        tz = str(it.get("tz") or "")
        b = _parse(it.get("due"))
        if tz and valid_tz(tz) and not it.get("all_day"):
            zones.add(tz)
            if b:
                years.append(b.year)
    out = []
    for tz in sorted(zones):
        z = ZoneInfo(tz)
        y0, y1 = min(years) - 1, max(years) + 3
        off = lambda u: u.astimezone(z).utcoffset()               # noqa: E731  (u: an aware UTC time)
        fmt = lambda td: ("+" if td.total_seconds() >= 0 else "-") + "%02d%02d" % divmod(abs(int(td.total_seconds())) // 60, 60)  # noqa: E731
        obs, u = [], datetime(y0, 1, 1, tzinfo=timezone.utc)
        prev = off(u)
        first = (prev, u.replace(tzinfo=None) + prev)
        end = datetime(y1 + 1, 1, 1, tzinfo=timezone.utc)
        while u < end:
            nu = u + timedelta(days=1)
            if off(nu) != prev:
                h = u
                while off(h + timedelta(minutes=15)) == prev:     # the exact quarter-hour it changes (UTC)
                    h += timedelta(minutes=15)
                h += timedelta(minutes=15)
                now = off(h)
                dst = bool(h.astimezone(z).dst())
                obs.append(("DAYLIGHT" if dst else "STANDARD", h.replace(tzinfo=None) + prev, prev, now))   # onset in the OLD offset
                prev = now
            u = nu
        L = ["BEGIN:VTIMEZONE", "TZID:" + tz]
        if not obs:
            L += ["BEGIN:STANDARD", "DTSTART:" + first[1].strftime("%Y%m%dT%H%M%S"),
                  "TZOFFSETFROM:" + fmt(first[0]), "TZOFFSETTO:" + fmt(first[0]), "END:STANDARD"]
        for kind, when, a, b in obs:
            L += ["BEGIN:" + kind, "DTSTART:" + when.strftime("%Y%m%dT%H%M%S"),
                  "TZOFFSETFROM:" + fmt(a), "TZOFFSETTO:" + fmt(b), "END:" + kind]
        L.append("END:VTIMEZONE")
        out += L
    return out


def build_ics(items: list[dict], cals: dict[str, dict], name: str) -> tuple[str, int]:
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Nyxus//Calendar//EN",
             "CALSCALE:GREGORIAN", "METHOD:PUBLISH", "X-WR-CALNAME:" + _esc(name)]
    lines += _zones(items)
    evs = _events(items, cals, stamp)
    for ev in evs:
        lines += ev
    n = len(evs)
    lines.append("END:VCALENDAR")
    out = []
    for ln in lines:
        out += _fold(ln)
    return "\r\n".join(out) + "\r\n", n


def _events(items: list[dict], cals: dict[str, dict], stamp: str) -> list[list[str]]:
    """VEVENTs for a set of items. A day detached from a series (`seriesId` + `occOf`) whose series is in the
    set is written as an OVERRIDE (the series' UID + RECURRENCE-ID), so other calendars see "this one day was
    changed" instead of a skipped day plus an unrelated event; the series then does not EXDATE that day.
    A detached day whose series is NOT in the set is written as an event of its own (its own UID)."""
    ids = {i.get("id"): i for i in items}
    over: dict[str, set] = {}
    for i in items:
        m = ids.get(i.get("seriesId") or "")
        if m is not None and i.get("occOf"):
            over.setdefault(m.get("id"), set()).add(i["occOf"])
    out = []
    for it in sorted(items, key=lambda i: (0 if not i.get("seriesId") else 1, str(i.get("due") or ""))):
        m = ids.get(it.get("seriesId") or "")
        cal = resolve(it, cals)
        if m is not None and it.get("occOf"):
            ev = _vevent(it, cal, stamp, uid=uid_of(m), rid=_rid_line(it["occOf"], m))
        elif it.get("seriesId") or (it.get("occOf") and it.get("uid")):
            ev = _vevent(it, cal, stamp, uid=f"{it.get('id') or uuid.uuid4().hex}@nyxus.local")
        else:
            ev = _vevent(it, cal, stamp, keep_ex=frozenset(over.get(it.get("id"), ())))
        if ev:
            out.append(ev)
    return out


# ── WRITING A CHANGE BACK (CalDAV, audit A13) ────────────────────────────
# An item holds what the calendar shows. A server's event says more: who organizes it, what each guest answered, a rule
# such as "the last working day of the month", extra dates, fields of other programs. Until 2026-12-22 a change was
# written from the item alone, so all of that was gone after the first edit.
# Now the server's own copy is fetched, read the way calendar-io reads it, and compared with the item. Only what
# differs is changed in it, line by line; everything else goes back as it came. If the server's copy has moved on in the
# meantime, the write is refused by its ETag as before (If-Match), so patching a newer copy cannot do harm.
# Without a server copy (a new event, an undone deletion) the event is written from the item, as in an export.
_COPIES: dict[tuple[str, str], list | None] = {}
_ZONED = re.compile(r';TZID="?([^;:"]+)', re.I)


def _io():
    """calendar-io.py, which reads events. It is the program that is running, except in a test."""
    main = sys.modules.get("__main__")
    if hasattr(main, "parse_ics") and hasattr(main, "_ev_item"):
        return main
    mod = sys.modules.get("nyxus_calendar_io")
    if mod is None:
        import importlib.util
        spec = importlib.util.spec_from_file_location("nyxus_calendar_io", Path(__file__).resolve().with_name("calendar-io.py"))
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        sys.modules["nyxus_calendar_io"] = mod
    return mod


def _stop(why: str):
    """Nothing may be written without the server's copy: end the command here, with the answer the window reads."""
    json.dump({"ok": False, "error": why}, sys.stdout)
    sys.stdout.flush()
    raise SystemExit(0)


def _tree(text: str) -> list:
    """Unfolded calendar text → its lines, each component inside as a list of its own (BEGIN and END included)."""
    top: list = []
    stack = [top]
    for ln in text.split("\r\n"):
        up = ln.strip().upper()
        if up.startswith("BEGIN:"):
            stack.append([ln.strip()])
            stack[-2].append(stack[-1])
        elif up.startswith("END:") and len(stack) > 1:
            stack.pop().append(ln.strip())
        elif ln.strip():
            stack[-1].append(ln)
    return top


def _flat(part) -> list[str]:
    return [part] if isinstance(part, str) else [ln for p in part for ln in _flat(p)]


def _is(part, kind: str) -> bool:
    return isinstance(part, list) and part[0].upper() == "BEGIN:" + kind


def _name(part) -> str:
    return re.split("[;:]", part, maxsplit=1)[0].upper() if isinstance(part, str) else ""


def _split(line: str) -> tuple[str, str]:
    """(";PARAMS" or "", value). A colon inside quotes does not end the parameters."""
    m = re.match(r'[^;:]*((?:;(?:"[^"]*"|[^":])*)?):(.*)', line, re.S)
    return (m.group(1), m.group(2)) if m else ("", "")


def _server_copy(items: list[dict]) -> list | None:
    """The VCALENDAR the server holds for these items (they share one resource), or None when it has none yet."""
    href = next((str(i["href"]) for i in items if i.get("href")), "")
    etag = next((str(i["etag"]) for i in items if i.get("etag")), "")
    if not (href and etag):
        return None
    if (href, etag) not in _COPIES:
        import nyxus_accounts as acc
        sub = next((c["sub"] for c in load()["calendars"] if c.get("sub", {}).get("account") and acc.inside(href, c["sub"]["url"])), None)
        if sub is None or not acc.is_https(href) or not acc.in_account(sub["account"], href):
            _stop(acc.OUTSIDE)
        auth = acc.basic_header(sub["account"])
        if not auth:
            _stop("The saved password for this account is missing. Remove the account and add it again.")
        try:
            st, text, _u = acc._dav("GET", href, auth, depth=None)
        except acc.NotHttps:
            _stop("The server redirected to an insecure (http) address, so nothing was sent.")
        except acc.OtherOrigin as e:
            _stop(acc._elsewhere(e))
        except OSError as e:
            _stop(acc._net_problem(e))
        if st in (404, 410):
            _COPIES[href, etag] = None                      # deleted there, or an undone deletion
        elif st != 200:
            _stop(acc._problem(st))
        else:
            vcal = next((c for c in _tree(acc.strip_private(text.lstrip("\ufeff"))) if _is(c, "VCALENDAR")), None)
            if vcal is None or not any(_is(c, "VEVENT") for c in vcal):
                _stop("The server's copy of this event could not be read, so nothing was changed.")
            _COPIES[href, etag] = vcal
    return _COPIES[href, etag]


def _seen(ev: list) -> dict | None:
    """One VEVENT of the server as calendar-io has it: an item, plus its `uid` and the days its own EXDATEs name."""
    io = _io()
    got = io.parse_ics("\r\n".join(["BEGIN:VCALENDAR", *_flat(ev), "END:VCALENDAR"]))
    return {**io._ev_item(got[0], ""), "uid": got[0]["uid"], "exdates": got[0]["exdates"]} if got else None


def _seen_part(part) -> dict:
    """One line or alarm of a VEVENT, read the same way."""
    return _seen(["BEGIN:VEVENT", "DTSTART:20200101T000000", part, "END:VEVENT"]) or {}


def _form(ev: list) -> tuple[str, str]:
    """How this event writes a time: (date | utc | zone | float, its parameters)."""
    params, val = _split(next(p for p in ev if _name(p) == "DTSTART"))
    if re.fullmatch(r"\d{8}", val.strip()):
        return "date", ";VALUE=DATE"
    return ("utc" if val.strip().upper().endswith("Z") else "zone" if _ZONED.search(params) else "float"), params


def _form_of(it: dict) -> tuple[str, str]:
    """The same for an item whose zone or all-day switch was changed here."""
    tz = str(it.get("tz") or "")
    return ("date", ";VALUE=DATE") if it.get("all_day") else ("zone", ";TZID=" + tz) if tz and valid_tz(tz) else ("float", "")


def _at(form: tuple[str, str], d: datetime) -> str:
    """";PARAMS:VALUE" for a moment of an item. In UTC form an item's times are this machine's (calendar-io._ics_dt)."""
    kind, params = form
    return params + ":" + (d.strftime("%Y%m%d") if kind == "date" else _dt(d.astimezone(timezone.utc)) + "Z" if kind == "utc" else _dt(d))


def _on(day: str, master: dict) -> datetime:
    """The start of a series' occurrence on `day`."""
    return datetime.combine(date.fromisoformat(str(day)), _parse(master["due"]).time())


def _put(ev: list, name: str, line: str | None, *also: str) -> None:
    """Replace a property (and drop the ones in `also`, which say the same thing in another way). None: drop it."""
    at = next((n for n, p in enumerate(ev) if _name(p) == name), None)
    if at is None:
        at = next((n for n, p in enumerate(ev) if isinstance(p, list)), len(ev) - 1)     # before the alarms
    drop = {name, *also}
    ev[:] = [p for p in ev[:at] if _name(p) not in drop] + ([line] if line else []) + [p for p in ev[at:] if _name(p) not in drop]


def _ends(it: dict) -> str | None:
    """The end as a comparable text; the same moment as the start is no end."""
    b, e = _parse(it.get("due")), _parse(it.get("end"))
    if not b or not e or e <= b:
        return None
    return e.date().isoformat() if it.get("all_day") else e.isoformat()


def _starts(it: dict) -> tuple:
    b = _parse(it.get("due"))
    return (b.date() if it.get("all_day") else b), bool(it.get("all_day")), "" if it.get("all_day") else str(it.get("tz") or "")


def _rule_key(it: dict) -> tuple:
    from nyxus_agenda import month_nth, rule_of
    rep, interval, wk, _c, _u = rule_of(it)
    if rep == "none":
        return ("none",)
    day, nth = _parse(it["due"]).weekday(), month_nth(it) if rep == "monthly" else 0
    # "every week" of an event on a Tuesday and "every week on Tuesday" are the same rule; "the 2nd Tuesday" goes by the start
    return rep, interval, tuple(wk or [day]) if rep == "weekly" else (day,) if nth else (), nth


def _occurrence(master: list, day: str) -> list:
    """One day of a series as an event of its own that replaces it (RECURRENCE-ID), organizer, guests and all."""
    was, form = _seen(master), _form(master)
    ev = copy.deepcopy(master)
    start, base, end = _on(day, was), _parse(was["due"]), _parse(was["end"])
    for name in ("RRULE", "RDATE", "EXDATE", "EXRULE", "RECURRENCE-ID"):
        _put(ev, name, None)
    _put(ev, "DTSTART", "DTSTART" + _at(form, start))
    if any(_name(p) == "DTEND" for p in ev):
        last = (end or base) + timedelta(days=1 if form[0] == "date" else 0)              # DTEND of a day is exclusive
        _put(ev, "DTEND", "DTEND" + _at(form, start + (last - base)))
    ev.insert(next(n for n, p in enumerate(ev) if _name(p) == "DTSTART"), "RECURRENCE-ID" + _at(form, start))
    return ev


def _patch(ev: list, it: dict, stamp: str, changed_days: set, me: str) -> list[str]:
    """`ev` (a VEVENT of the server) with what `it` says differently. `changed_days`: days of this series that have an
    event of their own (they are not skipped days). `me`: the account's address, "" when it is not known."""
    was = _seen(ev)
    if was is None:
        return _flat(ev)
    ev, before = copy.deepcopy(ev), _flat(ev)
    due, form, old_form = _parse(it.get("due")), _form(ev), _form(ev)

    def text(key: str, it_: dict) -> str:
        return str(it_.get(key) or "").strip()

    if text("title", it) != text("title", was):
        _put(ev, "SUMMARY", "SUMMARY:" + _esc(it.get("title") or "(no title)"))
    if text("location", it) != text("location", was):       # the map position belongs to the old place
        _put(ev, "LOCATION", "LOCATION:" + _esc(it["location"]) if text("location", it) else None, "GEO", "X-APPLE-STRUCTURED-LOCATION")
    if text("notes", it) != text("notes", was):             # Outlook shows this copy of them instead
        _put(ev, "DESCRIPTION", "DESCRIPTION:" + _esc(it["notes"]) if text("notes", it) else None, "X-ALT-DESC")

    moved = _starts(it) != _starts(was)
    if moved and _starts(it)[1:] != _starts(was)[1:]:
        form = _form_of(it)
    if moved:
        _put(ev, "DTSTART", "DTSTART" + _at(form, due))
    length = lambda i: (_parse(i["end"]) if _ends(i) else _parse(i["due"])) - _parse(i["due"])      # noqa: E731
    if (moved or _ends(it) != _ends(was)) and not (any(_name(p) == "DURATION" for p in ev) and length(it) == length(was) and form == old_form):
        if form[0] == "date":
            _put(ev, "DTEND", "DTEND" + _at(form, due + length(it) + timedelta(days=1)), "DURATION")
        else:
            _put(ev, "DTEND", "DTEND" + _at(form, _parse(it["end"])) if _ends(it) else None, "DURATION")

    # ── the rule: as it is, unless it was changed here; and then only its end, if only that was changed
    limit = lambda i: (int(i.get("count") or 0), "" if i.get("count") else str(i.get("until") or ""))   # noqa: E731
    repeats = _rule_key(it) != ("none",)
    # a moved start changes the day of a weekly rule only if the rule names none
    named = bool(re.search(r"BYDAY=", next((p for p in ev if _name(p) == "RRULE"), ""), re.I))
    same = _rule_key(it) == _rule_key(was) or (not named and _rule_key({**it, "weekdays": []}) == _rule_key(it)
                                               and _rule_key({**it, "due": was["due"], "weekdays": []}) == _rule_key(was))
    if not same:
        _put(ev, "RRULE", "RRULE:" + _rrule(it, _until(it, form)) if repeats else None, "EXRULE", *(() if repeats else ("RDATE", "EXDATE")))
    elif repeats and (moved or limit(it) != limit(was)):
        parts = [x for x in _split(next(p for p in ev if _name(p) == "RRULE"))[1].split(";") if x]
        if limit(it) != limit(was) or (moved and limit(it)[1]):
            parts = [x for x in parts if not re.match(r"(UNTIL|COUNT)=", x, re.I)]
            parts += ["COUNT=%d" % limit(it)[0]] if limit(it)[0] else ["UNTIL=" + _until(it, form)] if limit(it)[1] else []
        # "on the 15th", "in March": that is the day it started on, and it starts on another one now
        old = _parse(was["due"])
        swap = {"BYMONTHDAY=%d" % old.day: "BYMONTHDAY=%d" % due.day, "BYMONTH=%d" % old.month: "BYMONTH=%d" % due.month}
        _put(ev, "RRULE", "RRULE:" + ";".join(swap.get(x.upper(), x) for x in parts))

    # ── skipped days
    if repeats:
        want = {str(e) for e in it.get("exdates") or [] if re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(e))}
        have = set(was["exdates"])
        if moved and have | want:
            _put(ev, "EXDATE", None)                        # they name the old start time
            have = set()
        elif have - want:
            kept = []
            for p in ev:
                if _name(p) == "EXDATE":
                    params, val = _split(p)
                    left = [v for v in val.split(",") if set(_seen_part("EXDATE" + params + ":" + v).get("exdates") or []) <= want]
                    p = "EXDATE" + params + ":" + ",".join(left) if left else None
                if p:
                    kept.append(p)
            ev[:] = kept
        add = sorted(want - have - changed_days)
        if add:
            vals = [_at(form, _on(d, it)) for d in add]
            line = "EXDATE" + vals[0] + "".join("," + _split("X" + v)[1] for v in vals[1:])
            ev.insert(1 + max(n for n, p in enumerate(ev) if _name(p) in ("DTSTART", "RRULE", "EXDATE")), line)

    # ── the guests: those who are still asked keep their line, with their answer
    guest = lambda w: str(w.get("email") or "").lower() or str(w.get("name") or "").casefold()      # noqa: E731
    now, then = {guest(w): w for w in it.get("invitees") or []}, {guest(w) for w in was.get("invitees") or []}
    if set(now) != then:
        ev[:] = [p for p in ev if _name(p) not in ("ATTENDEE", "X-NYXUS-INVITEE")
                 or not {guest(w) for w in _seen_part(p).get("invitees") or []} & (then - set(now))]
        at = next((n for n, p in enumerate(ev) if isinstance(p, list)), len(ev) - 1)
        ev[at:at] = filter(None, (_guest(w) for k, w in now.items() if k not in then))

    # ── the category: the one shown here changes, the event's other ones stay
    if (it.get("category") or "General") != was["category"]:
        cats = [c for p in ev if _name(p) == "CATEGORIES" for c in re.split(r"(?<!\\),", _split(p)[1]) if c.strip().casefold() != was["category"].casefold()]
        cats = ([_esc(it["category"])] if (it.get("category") or "General") != "General" else []) + cats
        _put(ev, "CATEGORIES", "CATEGORIES:" + ",".join(cats) if cats else None)

    # ── the alerts, by their lead time; one this calendar cannot show stays
    now_a, then_a = alerts_of(it), alerts_of(was)
    if now_a != then_a:
        gone = set(then_a) - set(now_a)
        ev[:] = [p for p in ev if not (_is(p, "VALARM") and set(alerts_of(_seen_part(p))) & gone)]
        ev[-1:-1] = [_alarm(a, it.get("title")) for a in now_a if a not in then_a]

    if _flat(ev) == before:
        return before
    _put(ev, "DTSTAMP", "DTSTAMP:" + stamp)
    if any(_name(p) == "LAST-MODIFIED" for p in ev):
        _put(ev, "LAST-MODIFIED", "LAST-MODIFIED:" + stamp)
    # The number of the version is the organizer's to raise. A guest who raises it stops the organizer's next change.
    host = next((_split(p)[1] for p in ev if _name(p) == "ORGANIZER"), "")
    if not host or (me and re.sub(r"^mailto:", "", host.strip(), flags=re.I).lower() == me.lower()):
        num = re.fullmatch(r"\s*(\d+)\s*", next((_split(p)[1] for p in ev if _name(p) == "SEQUENCE"), "0"))
        _put(ev, "SEQUENCE", "SEQUENCE:%d" % (int(num.group(1)) + 1 if num else 1))
    return _flat(ev)


def _me(items: list[dict]) -> str:
    """The address the account of these items signs in with, if it is one."""
    import nyxus_accounts as acc
    href = next((str(i["href"]) for i in items if i.get("href")), "")
    aid = next((c["sub"]["account"] for c in load()["calendars"] if c.get("sub", {}).get("account") and acc.inside(href, c["sub"]["url"])), None)
    user = next((str(a.get("user") or "") for a in acc.load() if a["id"] == aid), "")
    return user if "@" in user else ""


def vevents(items: list[dict], cals: dict[str, dict], stamp: str) -> list[list[str]]:
    """The VEVENTs to write for one resource of a server: its own ones, with what was changed here."""
    vcal = _server_copy(items)
    if vcal is None:
        return _events(items, cals, stamp)
    there = [(ev, _seen(ev)) for ev in vcal if _is(ev, "VEVENT")]
    ids, me = {i.get("id"): i for i in items}, _me(items)
    series = lambda it: ids.get(it.get("seriesId") or "") if it.get("occOf") else None      # noqa: E731
    changed: dict = {}
    for it in items:
        if series(it) is not None:
            changed.setdefault(series(it).get("id"), set()).add(it["occOf"])
    masters = {was["uid"]: ev for ev, was in there if was and not was.get("occOf")}
    left, out = list(items), []
    for ev, was in there:
        if was is None:                                     # one the calendar could not read, so nobody changed it
            out.append(_flat(ev))
            continue
        it = next((i for i in left if (str(i.get("occOf") or ""), uid_of(i)) == (str(was.get("occOf") or ""), was["uid"])), None)
        if it is None and len(there) == len(items) == 1:
            it = items[0]                                   # an event without a UID
        if it is None:
            continue                                        # deleted here
        left.remove(it)
        lines = _patch(ev, it, stamp, changed.get(it.get("id"), set()), me)
        m = series(it)
        if m is not None and was["uid"] in masters:
            base = _seen(masters[was["uid"]])
            if _starts(m) != _starts(base):                 # the series starts at another time: so did the day this replaces
                form = _form(masters[was["uid"]]) if _starts(m)[1:] == _starts(base)[1:] else _form_of(m)
                lines = ["RECURRENCE-ID" + _at(form, _on(it["occOf"], m)) if _name(ln) == "RECURRENCE-ID" else ln for ln in lines]
        out.append(lines)
    for it in left:
        m = series(it)
        master = masters.get(uid_of(m)) if m is not None else None
        if master is not None:
            lines = _patch(_occurrence(master, it["occOf"]), it, stamp, set(), me)
        else:
            lines = _vevent(it, resolve(it, cals), stamp, uid=uid_of(m or it), rid=_rid_line(it["occOf"], m) if m is not None else None)
        if lines:
            out.append(lines)
    return out


def vtimezones(items: list[dict]) -> list[str]:
    """What stands before those VEVENTs: the server's own calendar fields and time zones, and any zone new to them."""
    vcal = _server_copy(items)
    if vcal is None:
        return _zones(items)
    out = [ln for p in vcal[1:-1] if not _is(p, "VEVENT") and _name(p) not in ("VERSION", "PRODID", "METHOD") for ln in _flat(p)]
    have = {_split(ln)[1].strip() for ln in out if _name(ln) == "TZID"}
    used = {z.strip() for ev in vevents(items, by_id(load()), "") for ln in ev for z in _ZONED.findall(_split(ln)[0])}
    new = [i for i in items if str(i.get("tz") or "") in used - have]
    return out + (_zones(new) if new else [])


def safe_filename(name: str) -> str:
    s = re.sub(r"[^\w\- .]+", "", name, flags=re.UNICODE).strip().replace(" ", "-")
    return (s or "calendar")[:60]


def export(path: str, opts: dict, overwrite: bool = False, extra: list[dict] | None = None) -> dict:
    items, cals, used, skipped = pick_items(opts, extra)
    if opts.get("event") and items:
        label = items[0].get("title") or "event"
    elif opts.get("calendar") and used:
        label = used[0]["name"]
    elif opts.get("calendar") and not used:
        label = cals.get(str(opts["calendar"]), {}).get("name", "calendar")
    elif len(used) == 1:
        label = used[0]["name"]
    else:
        label = "Nyxus calendar"
    text, n = build_ics(items, cals, label)
    if n == 0:
        return {"ok": False, "error": "There is nothing to export for that choice.", "count": 0}
    p = Path(os.path.expanduser(path or "")) if path else None
    if p is None or str(p).strip() == "":
        return {"ok": False, "error": "Choose where to save the file."}
    if p.is_dir():
        p = p / (safe_filename(label) + ".ics")
    if p.suffix.lower() != ".ics":
        p = p.with_name(p.name + ".ics")
    if p.exists() and not overwrite:
        return {"ok": False, "exists": True, "path": str(p),
                "error": f"{p.name} already exists.", "count": n}
    err = _safe.write_bytes(p, text.encode("utf-8"), keep_bak=False)
    if err:
        return {"ok": False, "error": err}
    return {"ok": True, "path": str(p), "count": n, "calendars": [c["name"] for c in used],
            "skipped": len(skipped), "bytes": len(text.encode("utf-8"))}
