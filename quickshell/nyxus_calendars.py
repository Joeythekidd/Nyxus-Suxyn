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

Standard library only; no display, no network.
"""
from __future__ import annotations

import os
import re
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
    except (TypeError, ValueError):
        iv = 1440
    return {"url": str(s["url"]).strip()[:2000], "interval": max(15, min(10080, iv)),
            "last": str(s.get("last") or ""), "tried": str(s.get("tried") or ""),
            "error": str(s.get("error") or "")[:300], "count": int(s.get("count") or 0),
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
    default calendar, always first. Never raises, never writes."""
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
    if DEFAULT_ID not in taken:
        cals.insert(0, {"id": DEFAULT_ID, "name": DEFAULT_NAME, "colour": PALETTE[0],
                        "visible": True, "muted": False, "created": ""})
    else:
        cals.sort(key=lambda c: 0 if c["id"] == DEFAULT_ID else 1)   # stable: default first
    prefs = dict(PREF_DEFAULTS)
    for k, v in (data.get("prefs") or {}).items():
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
    except (TypeError, ValueError):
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
    for who in it.get("invitees") or []:
        nm, mail = str(who.get("name") or "").strip(), str(who.get("email") or "").strip()
        if mail:
            cn = (';CN="' + nm.replace('"', "'") + '"') if nm else ""
            L.append("ATTENDEE" + cn + ";ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:" + mail)
        elif nm:
            L.append('X-NYXUS-INVITEE;CN="' + nm.replace('"', "'") + '":no-address')
    cat = it.get("category")
    if cat and cat != "General":
        L.append("CATEGORIES:" + _esc(cat))
    rep = (it.get("repeat") or "none").lower()
    if rep in ("daily", "weekly", "monthly", "yearly"):
        from nyxus_agenda import month_nth, rule_of
        _r, interval, wk, count, _u = rule_of(it)
        rule = "FREQ=" + rep.upper()
        if interval > 1:
            rule += f";INTERVAL={interval}"
        if rep == "weekly" and wk:
            rule += ";BYDAY=" + ",".join(("MO", "TU", "WE", "TH", "FR", "SA", "SU")[d] for d in wk)
        if rep == "monthly" and month_nth(it):
            rule += f";BYDAY={month_nth(it)}" + ("MO", "TU", "WE", "TH", "FR", "SA", "SU")[base.weekday()]
        if count:
            rule += f";COUNT={count}"
        until = None if count else it.get("until")
        if until:
            try:
                u = date.fromisoformat(until)
                rule += ";UNTIL=" + (u.strftime("%Y%m%d") if all_day
                                     else u.strftime("%Y%m%d") + "T235959")
            except ValueError:
                pass
        L.append("RRULE:" + rule)
        ex = [e for e in (it.get("exdates") or []) if re.fullmatch(r"\d{4}-\d{2}-\d{2}", str(e)) and e not in keep_ex]
        if ex:
            if all_day:
                L.append("EXDATE;VALUE=DATE:" + ",".join(e.replace("-", "") for e in ex))
            else:
                L.append("EXDATE" + tzp + ":" + ",".join(e.replace("-", "") + base.strftime("T%H%M%S") for e in ex))
    for remind in alerts_of(it):
        L += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:" + _esc(it.get("title") or "Reminder"),
              "TRIGGER:" + _trigger(remind), "END:VALARM"]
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
            except (TypeError, ValueError):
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


def vtimezones(items: list[dict]) -> list[str]:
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
    lines += vtimezones(items)
    evs = vevents(items, cals, stamp)
    for ev in evs:
        lines += ev
    n = len(evs)
    lines.append("END:VCALENDAR")
    out = []
    for ln in lines:
        out += _fold(ln)
    return "\r\n".join(out) + "\r\n", n


def vevents(items: list[dict], cals: dict[str, dict], stamp: str) -> list[list[str]]:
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
