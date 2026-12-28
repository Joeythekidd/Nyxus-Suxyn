#!/usr/bin/env python3
"""Agenda I/O for Calendar.qml. Same ~/.config/nyxus/agenda.json as GTK."""
from __future__ import annotations

import json
import sys
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

# ── WHERE nyxus_agenda COMES FROM ──────────────────────────────────────
# It ships next to this file. It did not used to: this script inserted
# /opt/nyxus at the FRONT of sys.path and imported from there, and
# /opt/nyxus is a tree on the developer's machine that no part of this
# repository installs. On any other machine the import raised
#
#     ModuleNotFoundError: No module named 'nyxus_agenda'
#
# before the first line of work, so Calendar was dead on arrival for
# everyone except the one person who never saw it fail.
#
# Python already puts this script's directory at sys.path[0], so the
# vendored copy is found without help. /opt/nyxus is now appended at the
# END as a fallback, which also fixes the shadowing: what ships is what
# runs, on the developer's machine too.
OPT = Path("/opt/nyxus")
if OPT.is_dir() and str(OPT) not in sys.path:
    sys.path.append(str(OPT))

from nyxus_agenda import (  # noqa: E402
    CATEGORIES, occurrences, set_done,
)

# Legacy only. The Calendar window now takes category colours from Theme
# tokens (Theme.calCategoryColor); this table is kept because older callers
# of `range` read the "colour" field, and removing it would blank their dots.
CAT_COLOUR = {
    "General": "#4f7fa6",
    "Work": "#5b6cff",
    "Personal": "#c45ad4",
    "Health": "#3ecf8e",
    "Birthday": "#ae206c",
    "Travel": "#3d8fd6",
    "Urgent": "#ff2d55",
}

import copy  # noqa: E402
import os  # noqa: E402
import re  # noqa: E402
import uuid  # noqa: E402
from datetime import time  # noqa: E402

import nyxus_calendars as cl  # noqa: E402
import nyxus_remstore as rs  # noqa: E402
import nyxus_safe as _safe  # noqa: E402
from nyxus_agenda import _parse, _tidy, load_agenda, save_agenda  # noqa: E402,F401
from nyxus_agenda import REPEATS, count_before, month_nth, next_occurrences, rule_of, span_days  # noqa: E402


def _iso_day(d: date) -> str:
    return d.isoformat()


def _hhmm(dt):
    return dt.strftime("%H:%M") if dt else ""


# ── time zones ───────────────────────────────────────────────────────────
# An event may carry `tz` (an IANA zone). Its `due`/`end` are then wall times IN
# THAT ZONE and its rule repeats there (a 09:00 London standup stays 09:00 in
# London across both clock changes); every row the window gets is converted to
# this machine's zone. All-day events are floating dates and never carry a zone.

def _zone(tz: str):
    if not tz:
        return None
    try:
        from zoneinfo import ZoneInfo
        return ZoneInfo(tz)
    except Exception:
        return None


def _tz_of(it: dict) -> str:
    tz = str(it.get("tz") or "")
    return tz if (tz and not it.get("all_day") and _zone(tz) is not None) else ""


def _local(dt, tz: str):
    """Event-zone wall time -> this machine's wall time (naive)."""
    z = _zone(tz)
    if dt is None or z is None:
        return dt
    return dt.replace(tzinfo=z).astimezone().replace(tzinfo=None)


def _from_local(dt, tz: str):
    """This machine's wall time -> the event zone's wall time (naive)."""
    z = _zone(tz)
    if dt is None or z is None:
        return dt
    return dt.astimezone(z).replace(tzinfo=None)


def local_zone_name() -> str:
    try:
        t = os.path.realpath("/etc/localtime")
        if "zoneinfo/" in t:
            return t.split("zoneinfo/", 1)[1]
    except OSError:
        pass
    return os.environ.get("TZ", "") or "Local"


def tz_info(name: str) -> dict:
    """{name, abbr, offset}: offset = minutes the zone is ahead of this machine, now."""
    z = _zone(name)
    if z is None:
        return {}
    now = datetime.now().astimezone()
    there = now.astimezone(z)
    off = int((there.utcoffset() - now.utcoffset()).total_seconds() // 60)
    return {"name": name, "abbr": there.tzname() or name, "offset": off,
            "city": name.split("/")[-1].replace("_", " ")}


def norm_invitees(v) -> list:
    """Invitees as [{name, email}]: accepts a list of strings ("Ana <ana@x.org>", "ana@x.org", "Ana") or dicts,
    or one string split on commas / semicolons / newlines. Dupes (by email, else name) are dropped; max 60."""
    if isinstance(v, str):
        v = [x for x in re.split(r"[;,\n]+", v)]
    out, seen = [], set()
    for x in v or []:
        if isinstance(x, dict):
            name, mail = str(x.get("name") or "").strip(), str(x.get("email") or "").strip()
        else:
            t = str(x or "").strip()
            m = re.match(r"^(.*?)\s*<\s*([^<>\s]+@[^<>\s]+)\s*>$", t)
            if m:
                name, mail = m.group(1).strip().strip('"'), m.group(2)
            elif re.match(r"^[^\s@<>]+@[^\s@<>]+$", t):
                name, mail = "", t
            else:
                name, mail = t, ""
        if not name and not mail:
            continue
        if mail and not re.match(r"^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$", mail):
            name, mail = (name + " " + mail).strip(), ""
        key = mail.lower() or name.casefold()
        if key in seen:
            continue
        seen.add(key)
        out.append({"name": name[:120], "email": mail[:200]})
    return out[:60]


def _ms(dt: datetime) -> int:
    return int(dt.timestamp() * 1000)


_DAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
_NTH = {1: "1st", 2: "2nd", 3: "3rd", 4: "4th", -1: "last"}


def rule_text(it: dict) -> str:
    """The repeat rule in words: "Every 2 weeks on Mon, Wed, 10 times"."""
    rep, interval, wk, count, until = rule_of(it)
    if rep not in ("daily", "weekly", "monthly", "yearly"):
        return ""
    base = _parse(it.get("due"))
    unit = {"daily": "day", "weekly": "week", "monthly": "month", "yearly": "year"}[rep]
    t = rep.capitalize() if interval == 1 else f"Every {interval} {unit}s"
    if rep == "weekly":
        days = wk or ([base.weekday()] if base else [])
        if days == [0, 1, 2, 3, 4]:
            t = "Every weekday" if interval == 1 else t + " on weekdays"
        elif days == [5, 6]:
            t += " on weekends"
        elif days and (wk or interval > 1):
            t += " on " + ", ".join(_DAYS[d] for d in days)
    elif rep == "monthly" and base:
        n = month_nth(it)
        t += (f" on the {_NTH[n]} {base.strftime('%A')}" if n else f" on day {base.day}")
    elif rep == "yearly" and base:
        t += " on " + f"{base.day} {base.strftime('%b')}"
    if count:
        t += f", {count} times"
    elif until:
        try:
            u = date.fromisoformat(until)
            t += f", until {u.day} {u.strftime('%b %Y')}"
        except ValueError:
            pass
    return t


def _pack(when: datetime, it: dict, cals: dict | None = None, seg: dict | None = None) -> dict:
    """One ROW: one occurrence of `it` on one day. `when` is the occurrence's
    start as the rule produced it (event-zone wall time). `seg` says which day
    of a multi-day occurrence this row draws; without it the row is the whole
    occurrence on its first day (the old single-row shape)."""
    cals = cals if cals is not None else cl.by_id(cl.load())
    cal = cl.resolve(it, cals)
    base = _parse(it.get("due"))
    end = _parse(it.get("end"))
    all_day = bool(it.get("all_day"))
    tz = "" if all_day else _tz_of(it)
    dur = (end - base) if (end and base and end > base) else None
    if seg is None:
        s0 = _local(when, tz)
        seg = {"day": s0.date(), "s": s0, "e": _local(when + dur, tz) if dur else None,
               "idx": 0, "n": 1, "banded": False}
    s, e = seg.get("s"), seg.get("e")
    occ_s = seg.get("occS") or s or when
    occ_e = seg.get("occE", e)
    rep, interval, wk, count, until = rule_of(it)
    sd = span_days(it)
    if all_day:
        occ_end_iso = (when.date() + timedelta(days=sd)).isoformat()
    else:
        occ_end_iso = (occ_e.date() if occ_e else occ_s.date()).isoformat()
    return {
        "id": it.get("id"),
        "title": it.get("title") or "",
        "category": it.get("category") or "General",
        "colour": CAT_COLOUR.get(it.get("category") or "General", "#4f7fa6"),
        "due": (when if all_day else occ_s).isoformat(timespec="minutes"),
        "iso": seg["day"].isoformat(),
        "base": base.isoformat(timespec="minutes") if base else when.isoformat(timespec="minutes"),
        "baseDate": base.date().isoformat() if base else when.date().isoformat(),
        "allDay": all_day,
        "start": "" if all_day else _hhmm(s),
        "end": "" if (all_day or not e) else e.isoformat(timespec="minutes"),
        "endTime": "" if (all_day or not e) else _hhmm(e),
        "repeat": it.get("repeat") or "none",
        "remind": it.get("remind", -1) if it.get("remind") is not None else -1,
        "done": bool(it.get("done")),
        "notes": it.get("notes") or "",
        "location": it.get("location") or "",
        "kind": it.get("kind") or "event",
        # ADDITIVE (multi-calendar): every old reader ignores these.
        "calendar": cal["id"],
        "calName": cal["name"],
        "calColour": cal["colour"],
        "calHidden": not cal["visible"],
        "calMuted": bool(cal.get("muted")),
        "calSub": bool(cal.get("sub")),
        "readOnly": bool(it.get("readonly")),
        # ADDITIVE (rules, spans, zones, alerts).
        "occ": when.date().isoformat(),               # the occurrence's key: its day in the rule's own zone
        "occStart": occ_s.date().isoformat(),          # where it starts / ends on THIS machine's calendar
        "occEnd": occ_end_iso,
        "occStartTime": "" if all_day else _hhmm(occ_s),
        "occEndTime": "" if (all_day or not occ_e) else _hhmm(occ_e),
        "baseStart": "" if all_day or not base else _hhmm(base),
        "baseEnd": "" if all_day or not end else _hhmm(end),
        "endOffset": sd,
        "interval": interval, "weekdays": wk, "count": count, "until": until,
        "monthNth": month_nth(it), "exdates": list(it.get("exdates") or []),
        "ruleText": rule_text(it),
        "tz": tz, "tzAbbr": (tz_info(tz).get("abbr", "") if tz else ""),
        "invitees": norm_invitees(it.get("invitees")),
        "alerts": cl.alerts_of(it),
        "spanDays": seg["n"], "dayIndex": seg["idx"],
        "contPrev": seg["idx"] > 0, "contNext": seg["idx"] < seg["n"] - 1,
        "banded": bool(seg.get("banded")),
        "seriesId": it.get("seriesId") or "",
        "uid": it.get("uid") or "",
    }


def _rows(it: dict, a: date, b: date, cals: dict) -> list[dict]:
    """Every row of `it` on the days [a, b]: an occurrence that runs over several
    days gives one row per day (flagged contPrev / contNext), an event in another
    zone lands on this machine's day."""
    base = _parse(it.get("due"))
    if base is None:
        return []
    end = _parse(it.get("end"))
    all_day = bool(it.get("all_day"))
    tz = "" if all_day else _tz_of(it)
    dur = (end - base) if (end and end > base) else None
    sd = span_days(it)
    out = []
    pad = 1 if tz else 0
    for when in occurrences(it, a - timedelta(days=sd + pad), b + timedelta(days=pad)):
        if all_day:
            n = sd + 1
            for k in range(n):
                day = when.date() + timedelta(days=k)
                if a <= day <= b:
                    out.append(_pack(when, it, cals, {"day": day, "s": None, "e": None, "idx": k, "n": n,
                                                      "banded": n > 1}))
            continue
        s = _local(when, tz)
        e = _local(when + dur, tz) if dur else None
        last = s.date()
        if e and e.date() > s.date():
            last = e.date() if e.time() != time(0, 0) else e.date() - timedelta(days=1)
        n = (last - s.date()).days + 1
        banded = bool(e) and (e - s) >= timedelta(hours=24)
        for k in range(n):
            day = s.date() + timedelta(days=k)
            if not (a <= day <= b):
                continue
            ss = s if k == 0 else datetime.combine(day, time(0, 0))
            ee = e if (e and e.date() == day) else (datetime.combine(day, time(23, 59)) if e else None)
            out.append(_pack(when, it, cals, {"day": day, "s": ss, "e": ee, "idx": k, "n": n,
                                              "banded": banded, "occS": s, "occE": e}))
    return out


def _sort_key(r):
    return (r["iso"], 0 if (r["allDay"] or r["banded"]) else 1, -r["spanDays"], r["occStart"], r["start"])


def cmd_range(a: str, b: str, only_visible: bool = False) -> None:
    """Events in [a, b], recurrence expanded.

    SHAPE CONTRACT (the Calendar widget reads this through CalendarAgenda.js):
    every field that was here is still here, unchanged. Added, and ignorable:
    per-event `calendar` `calName` `calColour` `calHidden` and the rule / span /
    zone / alert fields of _pack, and top-level `calendars`, `prefs`, `zone`, `tz2`.
    Events of a hidden calendar are INCLUDED (flagged `calHidden`) unless the
    caller passes the third argument `visible`. An event that runs over several
    days gives a row on each of them."""
    start = date.fromisoformat(a)
    end = date.fromisoformat(b)
    import nyxus_agenda as _ag
    store = cl.load()
    cals = cl.by_id(store)
    items = all_items()
    rows = []
    for it in items:
        rows += _rows(it, start, end, cals)
    if only_visible:
        rows = [r for r in rows if not r["calHidden"]]
    rows.sort(key=_sort_key)
    notices = _safe.pending_notices([_ag.STORE, Path(rs.store_path()), cl.STORE])
    json.dump({
        "ok": True,
        "notices": notices,
        "events": rows,
        "categories": [{"id": c, "colour": CAT_COLOUR[c]} for c in CATEGORIES],
        "calendars": _with_counts(store["calendars"], cl.counts(items, cals)),
        "prefs": store["prefs"],
        "zone": {"name": local_zone_name(), "abbr": datetime.now().astimezone().tzname() or ""},
        "tz2": tz_info(store["prefs"].get("tz2") or "") if store["prefs"].get("tz2") else {},
    }, sys.stdout)


def _with_counts(calendars: list[dict], n: dict | None) -> list[dict]:
    """The calendars with how many events each holds. One whose events can not be read says why (`unread`) and has no
    count: None is "not known", 0 is "none". `n` None = no count is known."""
    return [{**c, "count": None if n is None or c["id"] in _SUB_UNREAD else n.get(c["id"], 0),
             **({"unread": _SUB_UNREAD[c["id"]]} if c["id"] in _SUB_UNREAD else {})} for c in calendars]


def _blind(op: str) -> dict | None:
    """The answer to a question about the events when the file they are in can not be read now: why, and no events, no
    days and no count, which would be read as "there are none". None = it can be read, go on.
    What is known goes along: the calendars (without a count) and the preferences when it is only the events' file."""
    from nyxus_agenda import STORE as AGENDA
    if op not in ("range", "counts", "search", "calendars", "export-preview"):
        return None
    of_list = _safe.unreadable(cl.STORE)
    why = of_list or _safe.unreadable(AGENDA)
    if not why:
        return None
    out = {"ok": False, "error": why}
    if op == "range":
        if not of_list:
            store = cl.load()                   # first: a damaged list is set aside here, and the notices name that too
            out.update(calendars=_with_counts(store["calendars"], None), prefs=store["prefs"])
        out["notices"] = _safe.pending_notices([AGENDA, Path(rs.store_path()), cl.STORE])
    return out


def cmd_counts(a: str, b: str) -> None:
    """Events per day over [a, b] on the SHOWN calendars (the year view's heat)."""
    start, end = date.fromisoformat(a), date.fromisoformat(b)
    cals = cl.by_id(cl.load())
    days: dict[str, int] = {}
    for it in all_items():
        if not cl.resolve(it, cals)["visible"]:
            continue
        for r in _rows(it, start, end, cals):
            days[r["iso"]] = days.get(r["iso"], 0) + 1
    _out({"ok": True, "days": days})


def cmd_add(title: str, day: str, category: str = "General", calendar: str = "") -> None:
    """Quick add: an ALL-DAY event on `day`, no alert. (It used to be forced
    to 09:00 and mirrored into Reminders at 09:00; timed events and alerts
    now go through `save`.)"""
    title = (title or "").strip()
    if not title:
        json.dump({"ok": False, "error": "need a title"}, sys.stdout)
        return
    p = {"title": title, "date": day, "allDay": True, "category": category}
    if calendar:
        p["calendar"] = calendar
    cmd_save(json.dumps(p))


def _hm(s):
    m = re.fullmatch(r"\s*(\d{1,2}):(\d{2})\s*", str(s or ""))
    if not m:
        return None
    h, mi = int(m.group(1)), int(m.group(2))
    return (h, mi) if h < 24 and mi < 60 else None


RULE_KEYS = ("interval", "weekdays", "count", "until", "monthNth")


def _rule_fields(p: dict, old: dict | None, rep: str) -> dict:
    """The additive rule fields for a saved event; None = drop the key."""
    if rep == "none":
        return {k: None for k in RULE_KEYS}

    def get(k, d):
        return p[k] if k in p else (old or {}).get(k, d)
    try:
        interval = max(1, min(99, int(get("interval", 1) or 1)))
    except (TypeError, ValueError):
        interval = 1
    wk = []
    if rep == "weekly":
        for x in get("weekdays", []) or []:
            try:
                x = int(x)
            except (TypeError, ValueError):
                continue
            if 0 <= x <= 6 and x not in wk:
                wk.append(x)
    try:
        count = max(0, min(999, int(get("count", 0) or 0)))
    except (TypeError, ValueError):
        count = 0
    until = str(get("until", "") or "")
    try:
        until = date.fromisoformat(until).isoformat() if until else ""
    except ValueError:
        until = ""
    if count:
        until = ""
    mn = month_nth({"monthNth": get("monthNth", 0)}) if rep == "monthly" else 0
    return {"interval": interval if interval > 1 else None, "weekdays": sorted(wk) or None,
            "count": count or None, "until": until or None, "monthNth": mn or None}


def _apply(item: dict, fields: dict) -> None:
    for k, v in fields.items():
        if v is None and k in RULE_KEYS + ("tz", "alerts", "end", "invitees"):
            if k == "end":
                item["end"] = None
            else:
                item.pop(k, None)
        else:
            item[k] = v


def _save_event(p: dict) -> dict:
    """Create or edit one event (upsert by `id`) in the CURRENT store (see _in_store). -> result dict.

    payload: {id?, title, date: YYYY-MM-DD, endDate?: YYYY-MM-DD, allDay,
    start: HH:MM, end?: HH:MM, category, calendar, repeat, interval, weekdays,
    count, until, monthNth, remind | alerts: [min..], notes, location, tz,
    local?: true (date/start/end are THIS machine's times; converted to `tz`),
    scope?: all | one | following, occ?: the occurrence being edited}.
    Fields left out keep their stored value on an edit.

    A repeating event edited from one of its days: scope "one" detaches that
    day into an event of its own (the series skips it); "following" ends the
    series the day before and starts a new one there; "all" edits the series,
    and a date moved by N days moves the whole series by N days.
    The reply carries `undo`: {put: [items as they were], drop: [ids made]}."""
    items = load_agenda()
    old = None
    if p.get("id"):
        for i in items:
            if i.get("id") == p["id"]:
                old = i
                break
        if old is None:
            return {"ok": False, "error": "That event no longer exists."}
    title = str(p.get("title", old.get("title") if old else "")).strip()
    if not title:
        return {"ok": False, "error": "need a title"}
    try:
        d = date.fromisoformat(str(p.get("date") or ((old or {}).get("due") or "")[:10]))
    except ValueError:
        return {"ok": False, "error": "bad date"}
    all_day = bool(p.get("allDay", old.get("all_day") if old else False))
    tz = str(p.get("tz", (old or {}).get("tz") or "") or "")
    if tz and not cl.valid_tz(tz):
        return {"ok": False, "error": "This machine does not know the time zone " + tz + "."}
    if all_day:
        tz = ""
    ed = str(p.get("endDate") or "")
    try:
        edd = date.fromisoformat(ed) if ed else None
    except ValueError:
        return {"ok": False, "error": "bad end date"}
    end = None
    if all_day:
        due = datetime(d.year, d.month, d.day, 9, 0)
        if edd is not None:
            if edd < d:
                return {"ok": False, "error": "The last day is before the first."}
            if edd > d:
                end = datetime(edd.year, edd.month, edd.day, 9, 0)
        elif "endDate" not in p and old and old.get("all_day") and span_days(old):
            end = due + timedelta(days=span_days(old))
    else:
        st = _hm(p.get("start"))
        if st is None and old and old.get("due"):
            ob = _parse(old["due"])
            st = (ob.hour, ob.minute) if ob else None
        if st is None:
            st = (9, 0)
        due = datetime(d.year, d.month, d.day, st[0], st[1])
        en = _hm(p.get("end")) if "end" in p else None
        if en is not None:
            e0 = edd or d
            e = datetime(e0.year, e0.month, e0.day, en[0], en[1])
            if e < due:
                if edd is not None:
                    return {"ok": False, "error": "The end is before the start."}
                e += timedelta(days=1)                     # 22:00 - 01:00 runs past midnight
            end = e if e > due else None
        elif "end" not in p and old and old.get("end"):
            oe, ob = _parse(old["end"]), _parse(old.get("due"))
            if oe and ob and oe > ob:
                end = due + (oe - ob)
        if p.get("local") and tz:
            due = _from_local(due, tz)
            end = _from_local(end, tz) if end else None
    cat = p.get("category", (old or {}).get("category") or "General")
    cat = cat if cat in CATEGORIES else "General"
    rep = str(p.get("repeat", (old or {}).get("repeat") or "none")).lower()
    rep = rep if rep in REPEATS else "none"
    if "alerts" in p:
        alerts = cl.alerts_of({"alerts": p.get("alerts") if isinstance(p.get("alerts"), list) else []})
    elif "remind" in p:
        try:
            r = int(p.get("remind"))
        except (TypeError, ValueError):
            r = -1
        alerts = [r] if r >= 0 else []
    else:
        alerts = cl.alerts_of(old or {})
    cals = cl.by_id(cl.load())
    cal_id = str(p.get("calendar") or (old or {}).get("calendar") or "")
    if cal_id and cal_id not in cals:
        cal_id = cl.DEFAULT_ID if not _STORE else _STORE
    scope = str(p.get("scope") or "all")
    occ = str(p.get("occ") or "")
    old_rep = bool(old) and (old.get("repeat") or "none") != "none"
    if old_rep and occ and scope == "all" and p.get("date"):
        # the window shows an OCCURRENCE: moving its date moves the series by as many days
        try:
            shift = due.date() - date.fromisoformat(occ)       # both in the event's own zone
        except ValueError:
            shift = timedelta(0)
        if shift:
            ob = _parse(old.get("due"))
            nd = (ob.date() if ob else d) + shift
            delta = nd - due.date()
            due += delta
            end = end + delta if end else None
    fields = {
        "title": title,
        "due": due.isoformat(timespec="minutes"),
        "end": end.isoformat(timespec="minutes") if end else None,
        "all_day": all_day,
        "category": cat,
        "repeat": rep,
        "remind": alerts[0] if alerts else -1,
        "alerts": alerts if len(alerts) > 1 or "alerts" in (old or {}) else None,
        "tz": tz or None,
        "notified": False,
    }
    fields.update(_rule_fields(p, old, rep))
    if cal_id:
        fields["calendar"] = cal_id
    for k in ("notes", "location"):
        if k in p:
            fields[k] = str(p[k] or "")
    if "invitees" in p:
        inv = norm_invitees(p.get("invitees"))
        fields["invitees"] = inv if inv else None
    now = datetime.now().isoformat(timespec="seconds")
    undo_put = [copy.deepcopy(old)] if old is not None else []
    made = []
    if old_rep and occ and scope == "one":
        new = copy.deepcopy(old)
        for k in RULE_KEYS + ("exdates", "uid"):
            new.pop(k, None)
        _apply(new, fields)
        new.update(id=_new_id(), repeat="none", seriesId=old["id"], occOf=occ, created=now)
        for k in RULE_KEYS:
            new.pop(k, None)
        ex = list(old.get("exdates") or [])
        if occ not in ex:
            ex.append(occ)
        old["exdates"] = ex
        items.append(new)
        eid = new["id"]
        made.append(eid)
    elif old_rep and occ and scope == "following" and occ > str(old.get("due") or "")[:10]:
        occd = date.fromisoformat(occ)
        new = copy.deepcopy(old)
        new.pop("uid", None)
        _apply(new, fields)
        new.update(id=_new_id(), created=now)
        oc = old.get("count")
        if oc:
            before = count_before(old, occd)
            # the editor sends the series' count back unchanged: the new series gets what is left of it
            if new.get("count") and int(p.get("count", oc) or 0) == int(oc):
                new["count"] = max(1, int(oc) - before)
            old["count"] = max(1, before)
        else:
            old["until"] = (occd - timedelta(days=1)).isoformat()
        ex = list(old.get("exdates") or [])
        old_ex = [x for x in ex if x < occ]
        new_ex = [x for x in ex if x >= occ]
        if old_ex:
            old["exdates"] = old_ex
        else:
            old.pop("exdates", None)
        if new_ex and new.get("repeat", "none") != "none":
            new["exdates"] = new_ex
        else:
            new.pop("exdates", None)
        items.append(new)
        eid = new["id"]
        made.append(eid)
    elif old is not None:
        _apply(old, fields)
        if rep == "none":
            old.pop("exdates", None)
        eid = old["id"]
    else:
        eid = _new_id()
        it = {"id": eid, "kind": "event", "notes": "", "location": "", "done": False, "created": now}
        _apply(it, fields)
        items.append(it)
        made.append(eid)
        undo_put = []
    err = save_agenda(items)
    if err:
        return {"ok": False, "error": err}
    eid = _REMAP.get(eid, eid)
    made = [_REMAP.get(x, x) for x in made]
    saved = next(i for i in items if i.get("id") == eid)
    return {"ok": True, "id": eid, "due": saved["due"], "allDay": all_day, "remind": saved.get("remind", -1),
            "alerts": cl.alerts_of(saved), "repeat": saved.get("repeat", "none"), "title": title,
            "calendar": cal_id or cl.DEFAULT_ID, "scope": scope if old_rep else "all",
            "undo": {"put": undo_put, "drop": made}}


# ── WHERE AN EVENT LIVES ──────────────────────────────────────────────────
# An event is in agenda.json (store "") or, for a two-way CalDAV calendar, in that calendar's cached copy
# (store = the calendar id), whose every change is first written to the server (_remote_save). All the event
# logic above (scoped series edits, detaching a day, "this and following", undo) runs unchanged on either:
# _in_store points load_agenda / save_agenda (here AND in nyxus_agenda) at the right store for one call.
_STORE = ""
_REMAP: dict = {}


def _store_of_id(eid: str) -> str:
    eid = str(eid or "")
    return eid.split(":")[1] if eid.startswith("sub:") and eid.count(":") >= 2 else ""


def _store_of_cal(cid: str, cals: dict) -> str:
    c = cals.get(str(cid or ""))
    return c["id"] if c and c.get("sub") else ""


def _new_id() -> str:
    return ("sub:%s:new-%s" % (_STORE, uuid.uuid4().hex)) if _STORE else uuid.uuid4().hex


#: The subscribed calendars whose copy here could not be read by this command, and why (id -> words).
_SUB_UNREAD: dict[str, str] = {}


def _remote_load(cid: str) -> list[dict]:
    """The cached events of one subscribed calendar. Only a copy of what the server has: one that is damaged gives no
    events, the next refresh fills it again, and until then _SUB_UNREAD says that they are missing."""
    _SUB_UNREAD.pop(cid, None)
    try:
        raw = _safe.read_bytes(_sub_path(cid))
        data = _safe.parse_json(raw) if raw is not None else {"items": []}
        if not isinstance(data, dict) or not isinstance(data.get("items"), list):
            raise ValueError("not a list of events")
    except OSError as e:
        _SUB_UNREAD[cid] = "Its copy on this computer can not be read (%s)." % (e.strerror or e)
        return []
    except ValueError:
        _SUB_UNREAD[cid] = "Its copy on this computer is damaged. The next update writes it again."
        return []
    items = data["items"]
    return [t for t in map(_tidy, items) if t is not None]


def _strip(it: dict) -> dict:
    return {k: v for k, v in it.items() if k not in ("etag", "readonly", "notified")}


def _remote_save(cid: str, items: list[dict]) -> str:
    """Write a two-way calendar: every server resource whose events changed is PUT (If-Match its ETag, or
    If-None-Match * when new) or DELETEd, THEN the cached copy is replaced (atomic). A failure stops before
    the cache changes, so what is shown is never something the server does not have."""
    import nyxus_accounts as acc
    c = cl.by_id(cl.load()).get(cid)
    if not _writable(c):
        return "That calendar is read-only."
    why = _safe.unreadable(_sub_path(cid))                # before the server is asked: its copy here could not follow
    if why:
        return why
    aid, coll = c["sub"]["account"], c["sub"]["url"]
    coll = coll if coll.endswith("/") else coll + "/"
    before = _remote_load(cid)
    ids = {i["id"]: i for i in items}
    fresh = lambda i: str(i.get("id", "")).startswith("sub:%s:new-" % cid)       # noqa: E731  made by this change
    safe = lambda u: coll + re.sub(r"[^A-Za-z0-9@._-]", "_", u) + ".ics"         # noqa: E731
    # every event belongs to a server resource (href): its own, or, for an override of one day, its series'
    for it in items:
        if fresh(it):
            for k in ("href", "etag", "uid"):
                it.pop(k, None)
    for it in items:
        if it.get("occOf") and ids.get(it.get("seriesId") or "") is not None:
            continue
        if not it.get("uid"):
            it["uid"] = uuid.uuid4().hex + "@nyxus"
        if not it.get("href"):
            it["href"] = safe(it["uid"])
    for it in items:
        m = ids.get(it.get("seriesId") or "")
        if it.get("occOf") and m is not None:
            it["uid"], it["href"] = m["uid"], m["href"]
    def groups(lst):
        g = {}
        for i in lst:
            if i.get("href"):
                g.setdefault(i["href"], []).append(i)
        return g
    gb, ga = groups(before), groups(items)
    cals = cl.by_id(cl.load())
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    for href in sorted(set(gb) | set(ga)):
        b, a = gb.get(href, []), ga.get(href, [])
        canon = lambda lst: json.dumps(sorted((_strip(i) for i in lst), key=lambda i: str(i.get("id"))), sort_keys=True)
        if canon(b) == canon(a):
            continue
        etag = next((i.get("etag") for i in b if i.get("etag")), "")
        if not a:
            r = acc.delete_resource(aid, href, etag)
        else:
            body = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Nyxus//Calendar//EN"] + cl.vtimezones(a)
            for ev in cl.vevents(a, cals, stamp):
                body += [ln for ln in ev if not ln.startswith("X-NYXUS-CALENDAR:")]
            body.append("END:VCALENDAR")
            text = "\r\n".join(x for ln in body for x in cl._fold(ln)) + "\r\n"
            r = acc.put_resource(aid, href, text, etag if b else "")
            if r.get("ok"):
                for i in a:
                    i["etag"] = r.get("etag", "")
        if not r.get("ok"):
            if r.get("status") in (403, 405):
                cl.set_sub(cid, {"writable": False})
            if r.get("status") == 412:
                _refresh_one(cl.by_id(cl.load())[cid])
            return r.get("error") or "The server did not take the change."
    # ids follow the server's identity (UID + the day an override replaces), the same as a refresh gives them
    for n, it in enumerate(items):
        want = _sub_id(cid, {"uid": it.get("uid"), "rid": it.get("occOf") if it.get("seriesId") else ""}, n)
        if it["id"] != want:
            _REMAP[it["id"]] = want
    for it in items:
        it["id"] = _REMAP.get(it["id"], it["id"])
        if it.get("seriesId"):
            it["seriesId"] = _REMAP.get(it["seriesId"], it["seriesId"])
        it["calendar"] = cid
        it.pop("readonly", None)
    return _safe.write_json(_sub_path(cid), {"version": 1, "fetched": datetime.now().isoformat(timespec="seconds"),
                                             "items": items}, keep_bak=False) or ""


class _in_store:
    """with _in_store(cid): load_agenda / save_agenda work on that store (cid "" = agenda.json)."""
    def __init__(self, cid: str):
        self.cid = cid

    def __enter__(self):
        global _STORE
        import nyxus_agenda as ag
        self.saved = (_STORE, globals()["load_agenda"], globals()["save_agenda"], ag.load_agenda, ag.save_agenda)
        _STORE = self.cid
        if self.cid:
            def lf():
                return _remote_load(self.cid)

            def sf(items):
                e = _remote_save(self.cid, items)
                ag.LAST_SAVE_ERROR = e
                return e
            globals()["load_agenda"] = lf
            globals()["save_agenda"] = sf
            ag.load_agenda, ag.save_agenda = lf, sf
        return self

    def __exit__(self, *exc):
        global _STORE
        import nyxus_agenda as ag
        _STORE, globals()["load_agenda"], globals()["save_agenda"], ag.load_agenda, ag.save_agenda = self.saved
        return False


def _store_check(cid: str, cals: dict) -> str:
    c = cals.get(cid)
    if cid and not _writable(c):
        return "That event is on a subscribed calendar. Subscribed calendars are read-only."
    from nyxus_agenda import STORE as AGENDA
    return _safe.unreadable(_sub_path(cid) if cid else AGENDA)      # nor can what can not be read be changed


def save_event(p: dict) -> dict:
    """Create or edit one event in whichever store holds it (agenda.json or a two-way CalDAV calendar).
    Moving an event to a calendar in ANOTHER store carries the whole event (and the days detached from it)
    over: it is written to the new place first, then removed from the old one."""
    _REMAP.clear()
    cals = cl.by_id(cl.load())
    want = str(p.get("calendar") or "")
    if want and want in cals and cals[want].get("sub") and not _writable(cals[want]):
        return {"ok": False, "error": "A subscribed calendar is read-only. Pick another calendar for this event."}
    src = _store_of_id(p.get("id")) if p.get("id") else _store_of_cal(want, cals)
    e = _store_check(src, cals)
    if e:
        return {"ok": False, "error": e}
    tgt = _store_of_cal(want, cals) if want in cals else src
    e = _store_check(tgt, cals)
    if e:
        return {"ok": False, "error": e}
    if tgt == src:
        with _in_store(src):
            return _save_event(p)
    # ── across stores: do the edit on a copy, then carry the event over
    with _in_store(src):
        items = load_agenda()
    mem = {"items": copy.deepcopy(items)}
    import nyxus_agenda as ag
    keep = (globals()["load_agenda"], globals()["save_agenda"], ag.load_agenda, ag.save_agenda)
    lf = lambda: copy.deepcopy(mem["items"])          # noqa: E731

    def sf(lst):
        mem["items"] = lst
        return ""
    globals()["load_agenda"], globals()["save_agenda"], ag.load_agenda, ag.save_agenda = lf, sf, lf, sf
    try:
        p2 = dict(p, scope="all")
        p2.pop("occ", None)
        r = _save_event(p2)
    finally:
        globals()["load_agenda"], globals()["save_agenda"], ag.load_agenda, ag.save_agenda = keep
    if not r.get("ok"):
        return r
    eid = r["id"]
    moving = [i for i in mem["items"] if i.get("id") == eid or i.get("seriesId") == eid]
    stay = [i for i in mem["items"] if i not in moving]
    before = [copy.deepcopy(i) for i in items if i.get("id") == eid or i.get("seriesId") == eid]
    newid = {}
    with _in_store(tgt):
        for i in moving:
            newid[i["id"]] = _new_id()
        carried = []
        for i in moving:
            j = {k: v for k, v in i.items() if k not in ("href", "etag", "readonly")}
            if tgt or src:
                j.pop("uid", None)                        # a new resource on the other side
            j["id"] = newid[i["id"]]
            if j.get("seriesId"):
                j["seriesId"] = newid.get(j["seriesId"], j["seriesId"])
            j["calendar"] = want
            carried.append(j)
        _REMAP.clear()
        err = save_agenda(load_agenda() + carried)
        if err:
            return {"ok": False, "error": err}
        made = [_REMAP.get(newid[i["id"]], newid[i["id"]]) for i in moving]
    with _in_store(src):
        err = save_agenda(stay)
    if err:
        return {"ok": False, "error": "It was copied to the new calendar, but could not be removed from the old one: " + err}
    out = dict(r, id=made[0] if made else eid, calendar=want, undo={"put": before, "drop": made}, moved=True)
    return out


def cmd_save(payload: str) -> None:
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    _out(save_event(p if isinstance(p, dict) else {}))


def cmd_delete(eid: str, mode: str = "all", day: str = "") -> None:
    """delete ID            -> the whole event / series (and the days detached from it)
    delete ID one DAY       -> only that day's occurrence of a repeating event
    delete ID following DAY -> that day and every later one
    The reply carries `undo` ({put, drop}) and `removed_ids`."""
    st = _store_of_id(eid)
    e = _store_check(st, cl.by_id(cl.load()))
    if e:
        return _out({"ok": False, "error": e})
    with _in_store(st):
        _delete(eid, mode, day)


def _delete(eid: str, mode: str, day: str) -> None:
    import nyxus_agenda as ag
    delete_from, delete_occurrence = ag.delete_from, ag.delete_occurrence
    items = load_agenda()
    before = [copy.deepcopy(i) for i in items if i.get("id") == eid]
    if not before:
        return _out({"ok": False, "error": "That event no longer exists."})
    removed = []
    if mode == "one" and day:
        err = delete_occurrence(eid, day)
    elif mode == "following" and day:
        err = delete_from(eid, day)
        if not err and not any(i.get("id") == eid for i in load_agenda()):
            removed = [eid]
    else:
        kids = [copy.deepcopy(i) for i in items if i.get("seriesId") == eid]
        before += kids
        removed = [eid] + [k["id"] for k in kids]
        err = save_agenda([i for i in items if i.get("id") not in removed])
    if err:
        return _out({"ok": False, "error": err})
    _out({"ok": True, "removed_ids": removed, "undo": {"put": before, "drop": []}})


def cmd_restore(payload: str) -> None:
    """Undo: put items back exactly as they were (replacing by id), drop ids."""
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    put = [i for i in (p.get("put") or []) if isinstance(i, dict) and i.get("id")]
    drop = {str(x) for x in (p.get("drop") or [])}
    stores = sorted({_store_of_id(i["id"]) for i in put} | {_store_of_id(x) for x in drop}, key=lambda x: (x == "", x))
    cals = cl.by_id(cl.load())
    for st in stores:                                    # a two-way calendar first: the server may say no
        if _store_check(st, cals):
            return _out({"ok": False, "error": _store_check(st, cals)})
    _REMAP.clear()
    for st in stores:
        with _in_store(st):
            items = [i for i in load_agenda() if not (i.get("id") in drop and _store_of_id(i.get("id")) == st)]
            pos = {i.get("id"): n for n, i in enumerate(items)}
            for it in put:
                if _store_of_id(it["id"]) != st:
                    continue
                if it["id"] in pos:
                    items[pos[it["id"]]] = it
                else:
                    items.append(it)
            err = save_agenda(items)
        if err:
            return _out({"ok": False, "error": err})
    _out({"ok": True, "ids": [_REMAP.get(i["id"], i["id"]) for i in put] + sorted(drop)})


# ── alerts ───────────────────────────────────────────────────────────────
# The alerts themselves live in the shell's ONE reminder store (Reminders.qml),
# so they fire with the window closed. That store knows plain daily / weekly
# (+weekdays) / monthly / yearly repeats only, and nothing about skipped days,
# end dates, counts, "every 2 weeks" or zones. So for each (event, lead):
#   mode "recur" -- the rule is exactly what the store can repeat: one repeating
#                   alert, as before (it keeps firing with no help);
#   mode "once"  -- anything else: the NEXT alert time(s); the window keeps one
#                   one-off alert armed and moves it on after each firing.

def _alert_text(it: dict) -> str:
    t = (it.get("title") or "").strip()
    base = _parse(it.get("due"))
    if base and not it.get("all_day"):
        lb = _local(base, _tz_of(it))
        t += "  ·  " + _hhmm(lb)
    if it.get("location"):
        t += "  ·  " + str(it["location"]).strip()
    return t


def alert_plan(now: datetime | None = None) -> dict:
    import nyxus_agenda as _ag
    _ag.LAST_NOTE = ""
    items = load_agenda()
    complete = not _ag.LAST_NOTE
    items = items + [i for i in sub_items() if not i.get("readonly")]     # two-way CalDAV events alert too
    complete = complete and not _SUB_UNREAD                               # an alert stays when its event could not be seen
    cals = cl.by_id(cl.load())
    now = now or datetime.now()
    grace = timedelta(minutes=10)
    out, ids = [], []
    for it in items:
        eid = it.get("id")
        if not eid:
            continue
        ids.append(eid)
        if it.get("done") or it.get("kind", "event") == "reminder":
            continue
        if cl.resolve(it, cals).get("muted"):
            continue
        leads = cl.alerts_of(it)
        base = _parse(it.get("due"))
        if not leads or base is None:
            continue
        tz = _tz_of(it)
        rep, interval, wk, count, until = rule_of(it)
        simple = (rep in ("daily", "weekly", "monthly", "yearly") and interval == 1 and not count
                  and not until and not it.get("exdates") and not tz and not month_nth(it))
        text = _alert_text(it)
        for lead in leads:
            same_day = base.hour * 60 + base.minute >= lead
            if simple and same_day:
                out.append({"ref": eid, "lead": lead, "text": text, "mode": "recur", "recur": rep,
                            "days": wk if rep == "weekly" else [], "ts": _ms(base - timedelta(minutes=lead))})
                continue
            after = now - grace + timedelta(minutes=lead)
            occs = next_occurrences(it, _from_local(after, tz) if tz else after, 3)
            out.append({"ref": eid, "lead": lead, "text": text, "mode": "once", "recur": "none", "days": [],
                        "cands": [_ms(_local(o, tz) - timedelta(minutes=lead)) for o in occs]})
    # how many reminders the store holds ON DISK: a window whose in-memory list is
    # still empty while the disk is not has not finished loading, and must wait
    disk = -1
    try:
        raw = _safe.parse_json(Path(rs.store_path()).read_bytes())
        disk = len(raw) if isinstance(raw, list) else -1
    except (OSError, ValueError):
        disk = -1 if not Path(rs.store_path()).exists() else -2
    return {"ok": True, "complete": complete and len(items) > 0, "ids": ids, "alerts": out, "now": _ms(now),
            "remDisk": disk}


def cmd_alerts() -> None:
    _out(alert_plan())


def cmd_done(eid: str) -> None:
    err = set_done(eid, True)
    _out({"ok": False, "error": err} if err else {"ok": True})


# ── quick add: one line of plain words ─────────────────────────────────────
# "Lunch with Sam tomorrow 12:30-1:30pm @Cafe Luna #work"  ->  title, day, times,
# place, category / calendar. "every weekday 9:30", "dec 20-27", "for 2h",
# "next fri 6pm", "in 3 days", "12/5", "2026-12-05", "noon", "tonight".

_WD = {"mon": 0, "tue": 1, "wed": 2, "thu": 3, "fri": 4, "sat": 5, "sun": 6}
_WDRX = r"(mon(?:day)?|tue(?:s|sday)?|wed(?:nesday)?|thu(?:r|rs|rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)"
_MO = {m: i + 1 for i, m in enumerate(("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"))}
_MORX = r"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t|tember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?"


def _h24(h: int, mi: int, ap: str | None, guess_pm: bool = True):
    if ap:
        ap = ap.lower()
        if h == 12:
            h = 0
        if ap.startswith("p"):
            h += 12
    elif guess_pm and 1 <= h <= 7:
        h += 12                                   # "at 3" is 15:00, the way people mean it
    return (h, mi) if 0 <= h < 24 and 0 <= mi < 60 else None


def parse_quick(text: str, base_day: date, today: date | None = None) -> dict:
    today = today or date.today()
    s = " " + (text or "").strip() + " "
    r = {"date": base_day, "endDate": None, "allDay": True, "start": None, "end": None,
         "category": None, "calendar": None, "repeat": "none", "interval": 1, "weekdays": [],
         "location": "", "explicitDate": False}

    def take(rx, fn):
        nonlocal s
        m = re.search(rx, s, re.I)
        if not m:
            return False
        if fn(m) is False:
            return False
        s = s[:m.start()] + " " + s[m.end():]
        return True

    def year_for(mo, dy, yr):
        if yr:
            y = int(yr)
            return y + 2000 if y < 100 else y
        y = today.year
        try:
            return y + 1 if date(y, mo, dy) < today else y
        except ValueError:
            return y

    cals = cl.load()["calendars"]
    # #tags: a category, else a calendar by name
    while True:
        m = re.search(r"(?<!\S)#([\w\-]+)", s)
        if not m:
            break
        tag = m.group(1).casefold().replace("-", "").replace("_", "")
        hit = next((c for c in CATEGORIES if c.casefold() == tag), None)
        if hit:
            r["category"] = hit
        else:
            cal = next((c for c in cals if c["name"].casefold().replace(" ", "").replace("-", "") == tag), None)
            if cal:
                r["calendar"] = cal["id"]
        s = s[:m.start()] + " " + s[m.end():]
    take(r"\ball[\s-]day\b", lambda m: r.update(allDayForced=True))
    # repeats
    def rep_fn(m):
        other, n, what = m.group(1), m.group(2), m.group(3).lower()
        iv = 2 if other else (int(n) if n else 1)
        if what.startswith("weekday"):
            r.update(repeat="weekly", weekdays=[0, 1, 2, 3, 4])
        elif what.startswith("weekend"):
            r.update(repeat="weekly", weekdays=[5, 6])
        elif what.startswith("day"):
            r.update(repeat="daily")
        elif what.startswith("week"):
            r.update(repeat="weekly")
        elif what.startswith("month"):
            r.update(repeat="monthly")
        elif what.startswith("year"):
            r.update(repeat="yearly")
        else:
            days = sorted({_WD[x[:3].lower()] for x in re.findall(_WDRX, what, re.I)})
            r.update(repeat="weekly", weekdays=days)
        r["interval"] = max(1, min(99, iv))
    take(r"\bevery\s+(other\s+)?(?:(\d+)\s+)?(weekdays?|weekends?|days?|weeks?|months?|years?|"
         + _WDRX + r"(?:\s*(?:,|and|&)\s*" + _WDRX + r")*)\b", rep_fn)
    for word, rep in (("daily", "daily"), ("weekly", "weekly"), ("monthly", "monthly"), ("yearly", "yearly"), ("annually", "yearly")):
        take(r"\b" + word + r"\b", lambda m, rep=rep: r.update(repeat=rep))
    # day ranges: "dec 20-27", "20-27 dec", "dec 20 to dec 27"
    def drange(mo, d1, d2, yr):
        y = year_for(mo, d1, yr)
        try:
            a, b = date(y, mo, d1), date(y, mo, d2)
        except ValueError:
            return False
        if b < a:
            return False
        r.update(date=a, endDate=b, explicitDate=True)
    take(_MORX + r"\s+(\d{1,2})(?:st|nd|rd|th)?\s*(?:-|–|to|through|thru)\s*(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b",
         lambda m: drange(_MO[m.group(1)[:3].lower()], int(m.group(2)), int(m.group(3)), m.group(4)))
    take(r"\b(\d{1,2})(?:st|nd|rd|th)?\s*(?:-|–|to)\s*(\d{1,2})(?:st|nd|rd|th)?\s+" + _MORX + r"(?:\s+(\d{4}))?\b",
         lambda m: drange(_MO[m.group(3)[:3].lower()], int(m.group(1)), int(m.group(2)), m.group(4)))
    # single days
    def setd(d):
        r.update(date=d, explicitDate=True)
    def dm(mo, dy, yr):
        try:
            setd(date(year_for(mo, dy, yr), mo, dy))
        except ValueError:
            return False
    if not r["explicitDate"]:
        take(r"\b(\d{4})-(\d{2})-(\d{2})\b", lambda m: dm(int(m.group(2)), int(m.group(3)), m.group(1)))
    if not r["explicitDate"]:
        take(r"(?:\bon\s+)?\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?" + _MORX + r"(?:,?\s+(\d{4}))?\b",
             lambda m: dm(_MO[m.group(2)[:3].lower()], int(m.group(1)), m.group(3)))
    if not r["explicitDate"]:
        take(r"(?:\bon\s+)?\b" + _MORX + r"\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(\d{4}))?\b",
             lambda m: dm(_MO[m.group(1)[:3].lower()], int(m.group(2)), m.group(3)))
    if not r["explicitDate"]:
        take(r"(?:\bon\s+)?\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b", lambda m: dm(int(m.group(1)), int(m.group(2)), m.group(3)))
    if not r["explicitDate"]:
        take(r"\bday after tomorrow\b", lambda m: setd(today + timedelta(days=2)))
    if not r["explicitDate"]:
        take(r"\b(tomorrow|tmrw|tmr)\b", lambda m: setd(today + timedelta(days=1)))
    if not r["explicitDate"]:
        take(r"\btoday\b", lambda m: setd(today))
    if not r["explicitDate"]:
        def tonight(m):
            setd(today)
            r["evening"] = True
        take(r"\btonight\b", tonight)
    if not r["explicitDate"]:
        def inn(m):
            n, u = int(m.group(1)), m.group(2).lower()
            if u.startswith("day"):
                setd(today + timedelta(days=n))
            elif u.startswith("week"):
                setd(today + timedelta(weeks=n))
            else:
                from nyxus_agenda import _shift_months
                setd(_shift_months(datetime.combine(today, time(9, 0)), n).date())
        take(r"\bin\s+(\d{1,3})\s+(days?|weeks?|months?)\b", inn)
    if not r["explicitDate"]:
        def wday(m):
            nxt, wd = (m.group(1) or "").lower(), _WD[m.group(2)[:3].lower()]
            ahead = (wd - today.weekday()) % 7
            if nxt == "next":
                ahead = ahead + 7 if ahead else 7
            elif nxt != "this" and ahead == 0:
                ahead = 7 if r["repeat"] == "none" else 0
            setd(today + timedelta(days=ahead))
        take(r"(?:\bon\s+)?\b(?:(next|this)\s+)?" + _WDRX + r"\b", wday)
    # times: "3-4pm", "15:00-16:30", "from 3 to 4:30pm", "at 3pm", "15:00", "noon"
    def trange(m):
        h1, m1, a1, h2, m2, a2 = m.group(1), m.group(2), m.group(3), m.group(4), m.group(5), m.group(6)
        if not (a1 or a2 or m1 or m2 or m.group(0).lower().lstrip().startswith("from")):
            return False
        a1x = a1 or (a2 if a2 and (int(h1) % 12) <= (int(h2) % 12 or 12) else None)
        if a2 and not a1 and 12 > int(h1) > int(h2) and a2.lower().startswith("p"):
            a1x = "am"                                 # "11-1pm" starts in the morning
        s1 = _h24(int(h1), int(m1 or 0), a1x, guess_pm=not m1)
        s2 = _h24(int(h2), int(m2 or 0), a2, guess_pm=not m2)
        if not s1 or not s2:
            return False
        r.update(start=s1, end=s2)
    take(r"(?:\bfrom\s+)?\b(\d{1,2})(?::(\d{2}))?\s*([ap]\.?m\.?)?\s*(?:-|–|to|until|till)\s*(\d{1,2})(?::(\d{2}))?\s*([ap]\.?m\.?)?(?!\w)", trange)
    if r["start"] is None:
        def t1(m):
            t = _h24(int(m.group(1)), int(m.group(2) or 0), m.group(3).replace(".", ""), False)
            if not t:
                return False
            r["start"] = t
        take(r"(?:\bat\s+)?\b(\d{1,2})(?::(\d{2}))?\s*([ap]\.?m\.?)(?!\w)", t1)
    if r["start"] is None:
        take(r"(?:\bat\s+)?\b([01]?\d|2[0-3]):([0-5]\d)\b", lambda m: r.update(start=(int(m.group(1)), int(m.group(2)))))
    if r["start"] is None:
        take(r"\bat\s+(\d{1,2})\b(?!\s*(?:st|nd|rd|th|/))", lambda m: r.update(start=_h24(int(m.group(1)), 0, None)))
    if r["start"] is None:
        for word, hm in (("noon", (12, 0)), ("midday", (12, 0)), ("midnight", (0, 0)), ("morning", (9, 0)),
                         ("afternoon", (14, 0)), ("evening", (19, 0))):
            if take(r"\b(?:at\s+|in the\s+|this\s+)?" + word + r"\b", lambda m, hm=hm: r.update(start=hm)):
                break
    if r["start"] is None and r.get("evening"):
        r["start"] = (20, 0)
    # durations: "for 2h", "for 90 min", "for 3 days"
    def dur(m):
        n, u = float(m.group(1)), m.group(2).lower()
        if u.startswith("d"):
            r["endDate"] = r["date"] + timedelta(days=max(0, int(n) - 1))
        else:
            r["dur"] = int(round(n * 60)) if u.startswith("h") else int(round(n))
    take(r"\bfor\s+(\d+(?:\.\d+)?)\s*(h|hrs?|hours?|m|mins?|minutes?|d|days?)\b", dur)
    # "@ place" is the rest of the line
    m = re.search(r"(?<!\S)@\s*(.+)$", s)
    if m:
        r["location"] = re.sub(r"\s+", " ", m.group(1)).strip(" ,.-")
        s = s[:m.start()]
    title = re.sub(r"\s+", " ", s).strip()
    title = re.sub(r"(?:\s+\b(?:on|at|from|for|in|and|,|-|–))+$", "", title, flags=re.I).strip(" ,.-–")
    r["title"] = title
    if r["start"] is not None and not r.get("allDayForced"):
        r["allDay"] = False
        if r["end"] is None:
            ln = r.get("dur") or int(cl.load()["prefs"].get("defaultLen") or 60)
            e = datetime.combine(r["date"], time(*r["start"])) + timedelta(minutes=ln)
            r["end"] = (e.hour, e.minute)
            if e.date() > r["date"]:
                r["endDate"] = e.date()
    if r["repeat"] == "weekly" and r["weekdays"] and not r["explicitDate"]:
        # the series starts on the first of its days, from the chosen day on
        d0 = base_day if base_day >= today else today
        r["date"] = d0 + timedelta(days=min((w - d0.weekday()) % 7 for w in r["weekdays"]))
    return r


def quick_payload(r: dict) -> dict:
    p = {"title": r["title"], "date": r["date"].isoformat(), "allDay": r["allDay"], "repeat": r["repeat"],
         "location": r["location"]}
    if r["endDate"]:
        p["endDate"] = r["endDate"].isoformat()
    if not r["allDay"]:
        p["start"] = "%02d:%02d" % r["start"]
        p["end"] = "%02d:%02d" % r["end"]
    if r["category"]:
        p["category"] = r["category"]
    if r["calendar"]:
        p["calendar"] = r["calendar"]
    if r["repeat"] != "none":
        p["interval"] = r["interval"]
        if r["weekdays"]:
            p["weekdays"] = r["weekdays"]
    return p


def _clock(hm: tuple, ap: bool) -> str:
    h, m = hm
    if not ap:
        return "%02d:%02d" % (h, m)
    return "%d:%02d %s" % (h % 12 or 12, m, "AM" if h < 12 else "PM")


def quick_summary(r: dict, ap: bool = False) -> str:
    d = r["date"]
    bits = [f"{d.strftime('%a')} {d.day} {d.strftime('%b')}" + ("" if d.year == date.today().year else f" {d.year}")]
    if r["endDate"] and r["endDate"] != d and r["allDay"]:
        e = r["endDate"]
        bits[0] += f" – {e.strftime('%a')} {e.day} {e.strftime('%b')}"
    if r["allDay"]:
        bits.append("all day")
    else:
        bits.append(_clock(r["start"], ap) + " – " + _clock(r["end"], ap))
    if r["repeat"] != "none":
        bits.append(rule_text({"due": datetime.combine(d, time(9, 0)).isoformat(), "repeat": r["repeat"],
                               "interval": r["interval"], "weekdays": r["weekdays"]}).lower())
    if r["location"]:
        bits.append(r["location"])
    if r["category"]:
        bits.append(r["category"])
    if r["calendar"]:
        c = cl.by_id(cl.load()).get(r["calendar"])
        if c:
            bits.append(c["name"])
    return "  ·  ".join(bits)


def cmd_quick(text: str, day: str = "", commit: str = "", extra: str = "{}") -> None:
    """quick TEXT [DAY] ['save' [JSON]] -> what the line means (and, with
    'save', the saved event; JSON adds defaults like the calendar on screen)."""
    try:
        base = date.fromisoformat(day) if day else date.today()
    except ValueError:
        base = date.today()
    r = parse_quick(text, base)
    try:
        ex = json.loads(extra or "{}")
    except (ValueError, TypeError):
        ex = {}
    ex = ex if isinstance(ex, dict) else {}
    ap = bool(ex.pop("ap", False))              # the window's clock: 12-hour when it shows AM/PM
    if not r["title"]:
        return _out({"ok": False, "error": "Type what it is, then when (e.g. Lunch with Sam tomorrow 12:30)."})
    p = quick_payload(r)
    if commit == "save":
        for k, v in ex.items():
            p.setdefault(k, v)
        res = save_event(p)
        res["summary"] = quick_summary(r, ap)
        return _out(res)
    _out({"ok": True, "payload": p, "summary": quick_summary(r, ap), "title": r["title"]})


# ── migration ────────────────────────────────────────────────────────

def migrate(dry: bool = False) -> dict:
    """Idempotent, backed up (agenda.json.bak-apps23 / reminders.json.bak-apps23
    taken before the first write, never overwritten).

    1. Every agenda item gets a stable uuid `id` if it has none.
    2. The old Calendar quick-add wrote each event TWICE: once to agenda.json
       and once into Reminders as kind "event" at 09:00, and the window hid the
       twin by comparing titles. Each such Reminders twin is linked to its
       agenda event by `ref` (match: same title, same day) so the id-based
       merge de-duplicates it, and the event's `remind` is set to 0 ("at the
       time"), which is what that twin already was. Twins that match nothing
       are left alone as ordinary reminders."""
    from nyxus_agenda import STORE as AGENDA
    res = {"ok": True, "ids_added": 0, "linked": 0, "backups": [], "dry": dry}
    with rs.locked():
        try:
            rem = rs.load()
        except ValueError as e:
            return {"ok": False, "error": str(e), "ids_added": 0, "linked": 0}
        agenda = load_agenda()
        for it in agenda:
            if not it.get("id"):
                it["id"] = uuid.uuid4().hex
                res["ids_added"] += 1
        claimed = {r.get("ref") for r in rem if isinstance(r, dict) and r.get("ref")}
        changed_rem = False
        for r in rem:
            if not isinstance(r, dict) or r.get("kind") != "event" or r.get("ref"):
                continue
            try:
                rday = datetime.fromtimestamp(int(r.get("ts", 0)) / 1000).date()
            except (TypeError, ValueError, OverflowError, OSError):
                continue
            for it in agenda:
                b = _parse(it.get("due"))
                if (b and b.date() == rday and it["id"] not in claimed
                        and (it.get("title") or "").strip() == (r.get("text") or "").strip()):
                    r["ref"] = it["id"]
                    claimed.add(it["id"])
                    if it.get("remind", -1) in (None, -1):
                        it["remind"] = 0
                    res["linked"] += 1
                    changed_rem = True
                    break
        if dry or not (res["ids_added"] or res["linked"]):
            return res
        for p in (AGENDA, rs.store_path()):
            b = rs.backup_once(p)
            if b:
                res["backups"].append(str(b))
        err = save_agenda(agenda)
        if not err and changed_rem:
            try:
                rs.save(rem)
            except OSError as e:
                err = str(e)
        if err:
            return {"ok": False, "error": err, "ids_added": 0, "linked": 0}
    return res


# ── ICS import (optional) ────────────────────────────────────────────

def _unfold(text: str) -> list[str]:
    out: list[str] = []
    for ln in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if ln[:1] in (" ", "\t") and out:
            out[-1] += ln[1:]
        else:
            out.append(ln)
    return out


def _ics_unescape(v: str) -> str:
    return (v.replace("\\n", "\n").replace("\\N", "\n").replace("\\,", ",")
             .replace("\\;", ";").replace("\\\\", "\\"))


def _ics_dt(v: str, params: str):
    """-> (datetime local naive, all_day). UTC ('Z') values convert to local."""
    v = v.strip()
    if "VALUE=DATE" in params.upper() or re.fullmatch(r"\d{8}", v):
        return datetime.strptime(v[:8], "%Y%m%d"), True
    if v.endswith("Z"):
        from datetime import timezone
        dt = datetime.strptime(v[:15], "%Y%m%dT%H%M%S").replace(tzinfo=timezone.utc)
        return dt.astimezone().replace(tzinfo=None), False
    return datetime.strptime(v[:15], "%Y%m%dT%H%M%S"), False


def _alarm_minutes(trig: str):
    """VALARM TRIGGER (a duration before the start) -> minutes, or None. An
    absolute trigger, or one AFTER the start, has no equivalent here."""
    m = re.fullmatch(r"\s*(-?)P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?\s*", trig or "")
    if not m or (not m.group(1) and trig.strip() not in ("PT0S", "P0D", "PT0M")):
        return None
    w, d, h, mi, sec = (int(x or 0) for x in m.groups()[1:])
    return w * 10080 + d * 1440 + h * 60 + mi + (1 if sec >= 30 else 0)


def _ics_dates(v: str, params: str) -> list:
    """An EXDATE value: one or more dates/date-times -> ['YYYY-MM-DD', ...]."""
    out = []
    for part in re.split(r"[,\s]+", v.strip()):
        if re.match(r"\d{8}", part):
            try:
                out.append(_ics_dt(part, params)[0].date().isoformat())     # UTC values land on the LOCAL day
            except ValueError:
                pass
    return out


# Windows time-zone names (Outlook, Exchange, Teams invites) -> IANA, for the common ones (CLDR windowsZones).
_WIN_TZ = {k.lower(): v for k, v in {
    "Dateline Standard Time": "Etc/GMT+12", "Hawaiian Standard Time": "Pacific/Honolulu",
    "Alaskan Standard Time": "America/Anchorage", "Pacific Standard Time": "America/Los_Angeles",
    "US Mountain Standard Time": "America/Phoenix", "Mountain Standard Time": "America/Denver",
    "Central Standard Time": "America/Chicago", "Canada Central Standard Time": "America/Regina",
    "Central America Standard Time": "America/Guatemala", "Eastern Standard Time": "America/New_York",
    "US Eastern Standard Time": "America/Indiana/Indianapolis", "Atlantic Standard Time": "America/Halifax",
    "Newfoundland Standard Time": "America/St_Johns", "SA Eastern Standard Time": "America/Cayenne",
    "E. South America Standard Time": "America/Sao_Paulo", "Argentina Standard Time": "America/Buenos_Aires",
    "Mexico Standard Time": "America/Mexico_City", "Central Standard Time (Mexico)": "America/Mexico_City",
    "UTC": "UTC", "Coordinated Universal Time": "UTC", "GMT Standard Time": "Europe/London",
    "Greenwich Standard Time": "Atlantic/Reykjavik", "W. Europe Standard Time": "Europe/Berlin",
    "Central Europe Standard Time": "Europe/Budapest", "Central European Standard Time": "Europe/Warsaw",
    "Romance Standard Time": "Europe/Paris", "E. Europe Standard Time": "Europe/Chisinau",
    "FLE Standard Time": "Europe/Kiev", "GTB Standard Time": "Europe/Bucharest", "Turkey Standard Time": "Europe/Istanbul",
    "Israel Standard Time": "Asia/Jerusalem", "South Africa Standard Time": "Africa/Johannesburg",
    "Russian Standard Time": "Europe/Moscow", "Arabian Standard Time": "Asia/Dubai", "Arab Standard Time": "Asia/Riyadh",
    "Iran Standard Time": "Asia/Tehran", "Pakistan Standard Time": "Asia/Karachi", "India Standard Time": "Asia/Kolkata",
    "Nepal Standard Time": "Asia/Kathmandu", "Bangladesh Standard Time": "Asia/Dhaka", "SE Asia Standard Time": "Asia/Bangkok",
    "China Standard Time": "Asia/Shanghai", "Singapore Standard Time": "Asia/Singapore", "Taipei Standard Time": "Asia/Taipei",
    "Tokyo Standard Time": "Asia/Tokyo", "Korea Standard Time": "Asia/Seoul", "W. Australia Standard Time": "Australia/Perth",
    "Cen. Australia Standard Time": "Australia/Adelaide", "AUS Central Standard Time": "Australia/Darwin",
    "E. Australia Standard Time": "Australia/Brisbane", "AUS Eastern Standard Time": "Australia/Sydney",
    "Tasmania Standard Time": "Australia/Hobart", "New Zealand Standard Time": "Pacific/Auckland",
}.items()}


def parse_ics(text: str) -> list[dict]:
    """VEVENTs of an .ics text. Properties of a nested component (a VALARM) are
    kept apart from the event's own, so an alarm's DESCRIPTION can no longer
    become the event's notes. Repeating `EXDATE` lines accumulate."""
    events, cur, alarm, calname = [], None, None, ""
    for ln in _unfold(text):
        up = ln.upper()
        if up == "BEGIN:VEVENT":
            cur, alarm = {"_ex": []}, None
        elif up == "END:VEVENT":
            if cur is not None and "DTSTART" in cur:
                events.append(cur)
            cur, alarm = None, None
        elif up == "BEGIN:VALARM" and cur is not None:
            alarm = {}
        elif up == "END:VALARM":
            if cur is not None and alarm and "TRIGGER" in alarm:
                cur.setdefault("_alarms", []).append(alarm["TRIGGER"][0])
            alarm = None
        elif ":" in ln:
            head, _, val = ln.partition(":")
            name, _, params = head.partition(";")
            name = name.upper()
            if cur is None:
                if name == "X-WR-CALNAME" and not calname:
                    calname = _ics_unescape(val)
            elif alarm is not None:
                alarm.setdefault(name, (val, params))
            elif name == "EXDATE":
                cur["_ex"] += _ics_dates(val, params)
            elif name in ("ATTENDEE", "X-NYXUS-INVITEE"):
                cn = re.search(r'CN=("([^"]*)"|[^;:]*)', params or "", re.I)
                nm = (cn.group(2) if cn and cn.group(2) is not None else (cn.group(1) if cn else "")) or ""
                mail = re.sub(r"^mailto:", "", val.strip(), flags=re.I)
                cur.setdefault("_att", []).append({"name": _ics_unescape(nm).strip(), "email": mail if "@" in mail else ""})
            else:
                cur.setdefault(name, (val, params))
    out = []
    for e in events:
        try:
            st, all_day = _ics_dt(*e["DTSTART"])
        except (ValueError, KeyError):
            continue
        # TZID=<IANA zone>: keep the zone's wall time and the zone (an unknown name,
        # e.g. a Windows "Eastern Standard Time", reads as this machine's time)
        tzm = re.search(r"TZID=\"?([^;:\"]+)", e["DTSTART"][1] or "", re.I)
        tz = tzm.group(1).strip() if (tzm and not all_day and not e["DTSTART"][0].strip().endswith("Z")) else ""
        if tz and not cl.valid_tz(tz):
            tz = _WIN_TZ.get(tz.strip().lower(), "")           # Outlook / Exchange write Windows zone names
            tz = tz if (tz and cl.valid_tz(tz)) else ""
        en = None
        if "DTEND" in e:
            try:
                en = _ics_dt(*e["DTEND"])[0]
            except ValueError:
                en = None
        elif "DURATION" in e and not all_day:
            m = re.fullmatch(r"P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?)?", e["DURATION"][0].strip().upper())
            if m and any(m.groups()):
                d_, h_, mi_ = (int(x or 0) for x in m.groups())
                en = st + timedelta(days=d_, hours=h_, minutes=mi_)
        span = 1
        if all_day and en and en.date() > st.date():
            span = max(1, min(366, (en.date() - st.date()).days))      # DTEND is exclusive
        rep, until, interval, wk, count, mnth = "none", "", 1, [], 0, 0
        if "RRULE" in e:
            rule = e["RRULE"][0].upper()
            m = re.search(r"FREQ=(DAILY|WEEKLY|MONTHLY|YEARLY)", rule)
            if m:
                rep = m.group(1).lower()
            u = re.search(r"UNTIL=(\d{8}(?:T\d{6}Z?)?)", rule)
            if u:
                try:
                    until = _ics_dt(u.group(1), "")[0].date().isoformat()
                except ValueError:
                    until = ""
            m = re.search(r"INTERVAL=(\d+)", rule)
            interval = max(1, min(99, int(m.group(1)))) if m else 1
            m = re.search(r"COUNT=(\d+)", rule)
            count = max(0, min(999, int(m.group(1)))) if m else 0
            m = re.search(r"BYDAY=([^;]+)", rule)
            if m:
                codes = ("MO", "TU", "WE", "TH", "FR", "SA", "SU")
                for part in m.group(1).split(","):
                    mm = re.fullmatch(r"\s*([+-]?\d)?(MO|TU|WE|TH|FR|SA|SU)\s*", part)
                    if not mm:
                        continue
                    if rep == "weekly" and not mm.group(1):
                        wk.append(codes.index(mm.group(2)))
                    elif rep == "monthly" and mm.group(1):
                        n = int(mm.group(1))
                        mnth = n if n in (1, 2, 3, 4) else (-1 if n in (-1, 5) else 0)
                wk = sorted(set(wk))
        cats = _ics_unescape(e.get("CATEGORIES", ("", ""))[0]).split(",")
        cat = "General"
        for c in cats:
            for known in CATEGORIES:
                if c.strip().casefold() == known.casefold():
                    cat = known
                    break
            if cat != "General":
                break
        rid = ""
        if "RECURRENCE-ID" in e:
            try:
                rid = _ics_dt(*e["RECURRENCE-ID"])[0].date().isoformat()   # the day of the occurrence it replaces
            except ValueError:
                rid = ""
        out.append({
            "uid": e.get("UID", ("", ""))[0].strip() or "",
            "rid": rid,
            "href": e.get("X-NYXUS-HREF", ("", ""))[0].strip(),
            "etag": e.get("X-NYXUS-ETAG", ("", ""))[0].strip(),
            "title": _ics_unescape(e.get("SUMMARY", ("(no title)", ""))[0]).strip() or "(no title)",
            "start": st, "end": en if (en and not all_day and en > st) else None, "allDay": all_day,
            "span": span,
            "repeat": rep, "until": until, "exdates": e["_ex"],
            "interval": interval, "weekdays": wk, "count": count, "monthNth": mnth, "tz": tz,
            "alerts": sorted({a for a in (_alarm_minutes(t) for t in e.get("_alarms", [])) if a is not None})[:5],
            "remind": next(iter(sorted({a for a in (_alarm_minutes(t) for t in e.get("_alarms", [])) if a is not None})), None),
            "category": cat,
            "invitees": norm_invitees(e.get("_att") or []),
            "location": _ics_unescape(e.get("LOCATION", ("", ""))[0]),
            "notes": _ics_unescape(e.get("DESCRIPTION", ("", ""))[0]),
            "calname": calname,
        })
    return _link_overrides(out)


def _link_overrides(evs: list[dict]) -> list[dict]:
    """RFC 5545 §3.8.4.4: a VEVENT with the series' UID and a RECURRENCE-ID REPLACES one occurrence of the
    series (a meeting moved this week only). The series then skips that day (as if it were an EXDATE here)
    and the override is its own event, linked back by `series` (the UID). An override whose series is not in
    the file stays a plain event. A RECURRENCE-ID with RANGE=THISANDFUTURE is read the same way (that day)."""
    masters = {e["uid"]: e for e in evs if e["uid"] and not e["rid"] and e["repeat"] != "none"}
    for e in evs:
        if not e["rid"]:
            continue
        m = masters.get(e["uid"])
        if m is None:
            continue
        e["series"] = e["uid"]
        if e["rid"] not in m["exdates"]:
            m["exdates"].append(e["rid"])
    return evs


def _read_ics(path: str):
    try:
        return parse_ics(Path(path).expanduser().read_text(encoding="utf-8", errors="replace")), None
    except OSError as e:
        return None, str(e.strerror or e)


def cmd_import_preview(path: str) -> None:
    """What importing `path` would do, without doing it."""
    evs, err = _read_ics(path)
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
        return
    seen = {i.get("uid") for i in load_agenda() if i.get("uid")}
    dup = 0
    for ev in evs:
        if ev["uid"] and (ev["uid"] in seen or ev["uid"] + "#0" in seen):
            dup += 1
    names = [ev["title"] for ev in evs[:3]]
    json.dump({"ok": True, "count": len(evs), "duplicates": dup, "calname": evs[0]["calname"] if evs else "",
               "repeating": sum(1 for e in evs if e["repeat"] != "none"),
               "sample": names}, sys.stdout)


def _ev_item(ev: dict, cal_id: str, item_id: str | None = None) -> dict:
    """One parsed VEVENT (parse_ics) -> one agenda item. Shared by the .ics import and by subscriptions."""
    st = ev["start"]
    due = st.replace(hour=9, minute=0) if ev["allDay"] else st
    end = ev["end"]
    if ev["allDay"] and ev["span"] > 1:
        end = due + timedelta(days=ev["span"] - 1)                 # one event over the days, not one per day
    alerts = ev["alerts"]
    it = {
        "id": uuid.uuid4().hex, "kind": "event", "title": ev["title"],
        "due": due.isoformat(timespec="minutes"),
        "end": end.isoformat(timespec="minutes") if end else None,
        "all_day": ev["allDay"], "notes": ev["notes"], "location": ev["location"],
        "done": False, "notified": False,
        "created": datetime.now().isoformat(timespec="seconds"),
        "category": ev["category"],
        "remind": alerts[0] if alerts else -1,
        "repeat": ev["repeat"], "calendar": cal_id,
    }
    if len(alerts) > 1:
        it["alerts"] = alerts
    if ev["tz"]:
        it["tz"] = ev["tz"]
    if ev.get("invitees"):
        it["invitees"] = ev["invitees"]
    if ev["repeat"] != "none":
        if ev["until"] and not ev["count"]:
            it["until"] = ev["until"]
        if ev["exdates"]:
            it["exdates"] = list(ev["exdates"])
        if ev["interval"] > 1:
            it["interval"] = ev["interval"]
        if ev["weekdays"]:
            it["weekdays"] = ev["weekdays"]
        if ev["count"]:
            it["count"] = ev["count"]
        if ev["monthNth"]:
            it["monthNth"] = ev["monthNth"]
    if ev.get("rid"):
        it["occOf"] = ev["rid"]                                    # the occurrence of its series it replaces
    for k in ("href", "etag"):                                     # a CalDAV resource (nyxus_accounts.fetch_caldav)
        if ev.get(k):
            it[k] = ev[k]
    if item_id:
        it["id"] = item_id
    return it


def cmd_import_ics(path: str, target: str = "") -> None:
    """Import an .ics file. `target` is a calendar id, "new" (a calendar named
    after the file's X-WR-CALNAME, else its file name) or blank (the default
    calendar). Events already imported (same UID) are skipped."""
    evs, err = _read_ics(path)
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
        return
    store = cl.load()
    cals = cl.by_id(store)
    cal_id, made = cl.DEFAULT_ID, ""
    if target == "new":
        label = (evs[0]["calname"] if evs else "") or Path(path).expanduser().stem.replace("_", " ").replace("-", " ")
        label = label.strip() or "Imported"
        existing = next((c for c in store["calendars"] if c["name"].casefold() == label.casefold()), None)
        if existing:
            cal_id = existing["id"]
        elif evs:
            r = cl.upsert({"name": label})
            if not r.get("ok"):
                json.dump(r, sys.stdout)
                return
            cal_id, made = r["calendar"]["id"], r["calendar"]["name"]
    elif target in cals:
        cal_id = target
    items = load_agenda()

    def key(uid, rid):                                    # an override is "the series' UID on that day"
        return uid + ("@" + rid if rid else "")
    seen = {key(i.get("uid"), i.get("occOf") if i.get("seriesId") else "") for i in items if i.get("uid")}
    series = {i["uid"]: i["id"] for i in items if i.get("uid") and not i.get("seriesId") and (i.get("repeat") or "none") != "none"}
    added = skipped = 0
    links = []
    for ev in evs:
        uid, rid = ev["uid"], ev.get("rid", "")
        if uid and (key(uid, rid) in seen or (not rid and uid + "#0" in seen)):   # "#0": how a multi-day event used to be split
            skipped += 1
            continue
        it = _ev_item(ev, cal_id)
        if uid:
            it["uid"] = uid
            seen.add(key(uid, rid))
            if not rid and ev["repeat"] != "none":
                series[uid] = it["id"]
        if rid and ev.get("series"):
            links.append((it, uid))
        items.append(it)
        added += 1
    for it, uid in links:                                 # the override belongs to its series (deleting the series removes it)
        if uid in series:
            it["seriesId"] = series[uid]
            for m in items:                               # a series imported earlier: it now skips the replaced day
                if m.get("id") == series[uid] and it["occOf"] not in (m.get("exdates") or []):
                    m["exdates"] = list(m.get("exdates") or []) + [it["occOf"]]
    if added:
        from nyxus_agenda import STORE as AGENDA
        rs.backup_once(AGENDA)
        e = save_agenda(items)
        if e:
            json.dump({"ok": False, "error": e}, sys.stdout)
            return
    json.dump({"ok": True, "added": added, "skipped": skipped, "calendar": cal_id,
               "created": made}, sys.stdout)



# ── subscribed calendars (webcal / https / file .ics), read-only ─────────────────────────────
# A subscription is a calendar in calendars.json with a `sub` record (url, interval, last, error). Its
# events are parsed from the feed and kept in ~/.local/state/nyxus/calendar-subs/<id>.json; they are
# shown beside the local ones and are never written into agenda.json. A refresh that fails (offline,
# server error, not a calendar) leaves the last good copy in place and records why.
SUBS_DIR = Path(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")) / "nyxus" / "calendar-subs"
SUB_MAX = 12 * 1024 * 1024


def _sub_path(cid: str) -> Path:
    return SUBS_DIR / (re.sub(r"[^A-Za-z0-9_-]", "_", cid) + ".json")


def sub_items() -> list[dict]:
    """The cached events of every subscribed calendar, as agenda items marked read-only."""
    out = []
    for c in cl.load()["calendars"]:
        if not c.get("sub"):
            continue
        ro = not _writable(c)
        items = _remote_load(c["id"])
        if not items and c["sub"].get("last") and c["id"] not in _SUB_UNREAD and not _sub_path(c["id"]).exists():
            _SUB_UNREAD[c["id"]] = "Its copy on this computer is gone. The next update writes it again."
        for it in items:
            it["readonly"] = ro                         # a CalDAV calendar the server lets us write is editable here
            out.append(it)
    return out


def _writable(c: dict | None) -> bool:
    """A subscribed calendar that is a CalDAV account's calendar the server lets us write (two-way)."""
    sub = (c or {}).get("sub") or {}
    return bool(sub.get("account")) and bool(sub.get("writable"))


def all_items() -> list[dict]:
    return load_agenda() + sub_items()


def _norm_url(url: str) -> str:
    u = (url or "").strip()
    low = u.lower()
    if low.startswith("webcal://"):
        u = "https://" + u[9:]
    elif low.startswith("webcals://"):
        u = "https://" + u[10:]
    return u


def _https_only_opener():
    """A urllib opener for feeds: a redirect is followed only to another https:// address (never down to
    http://, file:// or anything else), at most 5 times."""
    import urllib.request

    class HttpsOnly(urllib.request.HTTPRedirectHandler):
        max_redirections = 5

        def redirect_request(self, req, fp, code, msg, headers, newurl):
            if not re.match(r"^https://[^/\s]+", newurl or "", re.I):
                raise _NotHttpsFeed(newurl)
            return super().redirect_request(req, fp, code, msg, headers, newurl)
    return urllib.request.build_opener(HttpsOnly)


class _NotHttpsFeed(OSError):
    """A feed address (or a redirect of one) that is not https://."""


def _fetch_ics(url: str, account: str = "") -> tuple[str | None, str]:
    """(text, "") or (None, a sentence for the person). A feed is https:// only (webcal:// is read as https://),
    and so is every redirect it takes. Its text comes back with every X-NYXUS-* property removed: those are this
    computer's own bookkeeping and a feed must never set them (nyxus_accounts.strip_private)."""
    import urllib.error
    import urllib.request
    import nyxus_accounts as acc
    u = _norm_url(url)
    if re.search(r"[\x00-\x1f\x7f]", u or ""):          # calendar r2 HF2: CR/LF or hidden characters
        return None, "That web address has a line break or a hidden character in it. Paste it again on one line."
    if account:                                         # a CalDAV account's calendar (nyxus_accounts)
        return acc.fetch_caldav(account, u)
    if not re.match(r"^https://[^/\s]+", u, re.I):
        return None, "Use a web address that starts with https:// or webcal://."
    headers = {"User-Agent": "Nyxus-Calendar", "Accept": "text/calendar, text/plain, */*"}
    try:
        with _https_only_opener().open(urllib.request.Request(u, headers=headers), timeout=20) as r:
            raw = r.read(SUB_MAX + 1)
    except _NotHttpsFeed:
        return None, "The address sent the calendar on to an insecure (non-https) address, so it was not fetched."
    except urllib.error.HTTPError as e:
        return None, ("The address asked for a sign-in." if e.code in (401, 403)
                      else "The server answered %d %s." % (e.code, e.reason))
    except urllib.error.URLError as e:
        reason = getattr(e, "reason", e)
        if isinstance(reason, FileNotFoundError):
            return None, "That file is not there."
        return None, "Could not reach the server. Is this computer online?"
    except (OSError, ValueError) as e:
        return None, "Could not read it (%s)." % (str(e)[:80] or "unknown")
    if len(raw) > SUB_MAX:
        return None, "That calendar is too big (12 MB at most)."
    text = raw.decode("utf-8", errors="replace")
    if "BEGIN:VCALENDAR" not in text[:4000].upper():
        return None, "That address did not give a calendar (.ics) file."
    return acc.strip_private(text), ""


def _sub_id(cid: str, ev: dict, n: int) -> str:
    """A STABLE id for a subscribed event: the same event keeps its id across refreshes (an open editor,
    an undo or a selection still points at it). From its UID (+ the day it replaces), else its position."""
    import hashlib
    key = (ev.get("uid") or "") + ("@" + ev["rid"] if ev.get("rid") else "")
    if not ev.get("uid"):
        key = "#%d|%s|%s" % (n, ev.get("title", ""), ev.get("start"))
    return "sub:%s:%s" % (cid, hashlib.sha1(key.encode("utf-8")).hexdigest()[:16])


def _sub_store(cid: str, evs: list[dict], keep_alerts: bool = False) -> str:
    items, seen, series = [], set(), {}
    for n, ev in enumerate(evs):
        try:
            it = _ev_item(ev, cid, _sub_id(cid, ev, n))
        except Exception:
            continue                                    # one odd event must not drop the calendar
        if it["id"] in seen:                            # the same UID twice in one feed: keep the first
            continue
        seen.add(it["id"])
        if ev.get("uid"):
            it["uid"] = ev["uid"]
            if not ev.get("rid"):
                series[ev["uid"]] = it["id"]
        it["readonly"] = True
        if not keep_alerts:                             # a read-only feed never alerts (its alarms are the publisher's)
            it["remind"] = -1
            it.pop("alerts", None)
        items.append(it)
    for it in items:
        if it.get("occOf") and it.get("uid") in series and series[it["uid"]] != it["id"]:
            it["seriesId"] = series[it["uid"]]
    SUBS_DIR.mkdir(parents=True, exist_ok=True)
    err = _safe.write_json(_sub_path(cid), {"version": 1, "fetched": datetime.now().isoformat(timespec="seconds"),
                                             "items": items}, keep_bak=False)
    return err or ""


def _refresh_one(c: dict) -> dict:
    sub = c["sub"]
    now = datetime.now().isoformat(timespec="seconds")
    text, err = _fetch_ics(sub["url"], sub.get("account", ""))
    if text is None:
        cl.set_sub(c["id"], {"tried": now, "error": err})
        return {"id": c["id"], "name": c["name"], "ok": False, "error": err, "kept": _sub_path(c["id"]).exists()}
    evs = parse_ics(text)
    e2 = _sub_store(c["id"], evs, keep_alerts=_writable(c))
    if e2:
        cl.set_sub(c["id"], {"tried": now, "error": e2})
        return {"id": c["id"], "name": c["name"], "ok": False, "error": e2, "kept": _sub_path(c["id"]).exists()}
    cl.set_sub(c["id"], {"tried": now, "last": now, "error": "", "count": len(evs)})
    return {"id": c["id"], "name": c["name"], "ok": True, "count": len(evs)}


def cmd_sub_add(payload: str) -> None:
    """Subscribe: {url, name?, colour?, interval?, account?}. The feed is read FIRST; nothing is created unless it works."""
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    url = str(p.get("url") or "").strip()
    if not url:
        return _out({"ok": False, "error": "Paste the calendar's web address."})
    for c in cl.load()["calendars"]:
        if c.get("sub") and _norm_url(c["sub"]["url"]) == _norm_url(url):
            return _out({"ok": False, "error": "You are already subscribed to that calendar (%s)." % c["name"]})
    text, err = _fetch_ics(url, str(p.get("account") or ""))
    if text is None:
        return _out({"ok": False, "error": err})
    evs = parse_ics(text)
    name = str(p.get("name") or "").strip()
    if not name:
        m = re.search(r"^X-WR-CALNAME[^:]*:(.*)$", text, re.M | re.I)
        name = _ics_unescape(m.group(1).strip()) if m else ""
    if not name:
        name = re.sub(r"^[a-z]+://", "", _norm_url(url)).split("/")[0] or "Subscribed calendar"
    now = datetime.now().isoformat(timespec="seconds")
    r = cl.upsert({"name": name, "colour": p.get("colour"),
                   "sub": {"url": url, "interval": p.get("interval") or 1440, "last": now, "tried": now,
                           "count": len(evs), "account": str(p.get("account") or ""),
                           "writable": bool(p.get("writable")) and bool(p.get("account"))}})
    if not r.get("ok"):
        return _out(r)
    cid = r["calendar"]["id"]
    e2 = _sub_store(cid, evs, keep_alerts=_writable(r["calendar"]))
    if e2:
        cl.forget(cid)
        return _out({"ok": False, "error": e2})
    _out({"ok": True, "calendar": r["calendar"], "count": len(evs)})


def cmd_sub_set(payload: str) -> None:
    """Change a subscription: {id, name?, colour?, interval?, url?}."""
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    cid = str(p.get("id") or "")
    c = cl.by_id(cl.load()).get(cid)
    if not c or not c.get("sub"):
        return _out({"ok": False, "error": "That calendar is not a subscription."})
    fields = {}
    if "interval" in p:
        fields["interval"] = p["interval"]
    if p.get("url") and _norm_url(str(p["url"])) != _norm_url(c["sub"]["url"]):
        text, err = _fetch_ics(str(p["url"]), c["sub"].get("account", ""))
        if text is None:
            return _out({"ok": False, "error": err})
        fields["url"] = str(p["url"])
    up = {k: p[k] for k in ("id", "name", "colour") if k in p}
    r = cl.upsert(up)
    if not r.get("ok"):
        return _out(r)
    if fields:
        e = cl.set_sub(cid, fields)
        if e:
            return _out({"ok": False, "error": e})
        if "url" in fields:
            _refresh_one(cl.by_id(cl.load())[cid])
    _out({"ok": True, "calendar": cl.by_id(cl.load())[cid]})


def cmd_sub_refresh(which: str = "all") -> None:
    """Refresh one subscription, `all`, or only those that are `due` (older than their interval)."""
    cals = [c for c in cl.load()["calendars"] if c.get("sub")]
    res = []
    now = datetime.now()
    for c in cals:
        if which not in ("all", "due") and c["id"] != which:
            continue
        if which == "due":
            try:
                age = (now - datetime.fromisoformat(c["sub"].get("tried") or "2000-01-01")).total_seconds() / 60
            except ValueError:
                age = 1e9
            if age < c["sub"]["interval"]:
                continue
        res.append(_refresh_one(c))
    _out({"ok": True, "results": res, "changed": any(r["ok"] for r in res)})


def cmd_sub_remove(cid: str) -> None:
    """Unsubscribe: the calendar and its cached copy go; nothing of the person's own is touched."""
    c = cl.by_id(cl.load()).get(cid)
    if not c or not c.get("sub"):
        return _out({"ok": False, "error": "That calendar is not a subscription."})
    err = cl.forget(cid)
    if err:
        return _out({"ok": False, "error": err})
    if c["sub"].get("account"):                         # the account no longer lists it (Settings › Online accounts)
        try:
            import nyxus_accounts as acc
            accts = acc.load()
            for a in accts:
                if a["id"] == c["sub"]["account"]:
                    a["calendars"] = [x for x in a.get("calendars", []) if x.get("id") != cid]
            acc.save(accts)
        except Exception:
            pass
    try:
        _sub_path(cid).unlink()
    except OSError:
        pass
    _out({"ok": True, "removed_ids": []})


# ── calendars, export, search ────────────────────────────────────────

_QUIET = False      # the window does not read the answer to this command (see _unheard)


def _out(obj) -> None:
    json.dump(obj, sys.stdout)
    if _QUIET and obj.get("ok") is False and obj.get("error"):
        sys.stdout.flush()
        _safe.tell("Calendar", str(obj["error"]))


def _unheard(op: str, args: list[str]) -> bool:
    """A change the window makes in passing and takes for done: showing or muting a calendar, a view preference, an undo,
    moving an event to another calendar. When it is not saved, a notification says so."""
    if op in ("cal-show", "prefs", "restore", "done", "set-calendar", "migrate"):
        return True
    try:
        keys = set(json.loads(args[0])) if op in ("cal-save", "save") and args else set()
    except (ValueError, TypeError):
        return False
    return keys in ({"id", "muted"}, {"id", "calendar"})


def _can_not(op: str, args: list[str]) -> str:
    """Why this command can not go ahead: it changes (or exports) a store that can not be read now. Said before anything
    is touched, so that no half of it is done and nothing is taken for empty. "" = go on."""
    from nyxus_agenda import STORE as AGENDA
    both = op in ("migrate", "import-ics", "cal-delete", "done", "export-ics")
    if both or op in ("add", "save", "delete", "restore", "set-calendar", "cal-save", "cal-show", "prefs", "sub-add", "sub-set",
                      "sub-remove") or (op == "quick" and args[2:3] == ["save"]):
        return _safe.unreadable(cl.STORE) or (_safe.unreadable(AGENDA) if both else "")
    return ""


def cmd_calendars() -> None:
    store = cl.load()
    n = cl.counts(all_items(), cl.by_id(store))           # first: reading the events says which could not be read
    _out({"ok": True, "default": store["default"], "prefs": store["prefs"],
          "calendars": _with_counts(store["calendars"], n)})


def cmd_cal_save(payload: str) -> None:
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    _out(cl.upsert(p))


def cmd_cal_show(payload: str) -> None:
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    _out(cl.set_visible(p if isinstance(p, dict) else {}))


def cmd_prefs(payload: str) -> None:
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    _out(cl.set_prefs(p if isinstance(p, dict) else {}))


def cmd_cal_delete(cid: str, mode: str = "move", target: str = "") -> None:
    """delete a calendar. mode: move (its events go to `target`, default the
    default calendar) | delete (its events go with it)."""
    items = load_agenda()
    res, new_items = cl.delete(cid, "delete" if mode == "delete" else "move", target, items)
    if not res.get("ok"):
        return _out(res)
    from nyxus_agenda import STORE as AGENDA
    if res["moved"] or res["removed"]:
        rs.backup_once(AGENDA)
        err = save_agenda(new_items)         # events first: if this fails the calendar stays
        if err:
            return _out({"ok": False, "error": err})
    err = cl.forget(cid)
    if err:
        return _out({"ok": False, "error": err})
    _out(res)


def cmd_set_calendar(eid: str, cid: str) -> None:
    """Move one event (a whole series) onto another calendar."""
    cals = cl.by_id(cl.load())
    if cid not in cals:
        return _out({"ok": False, "error": "That calendar no longer exists."})
    r = save_event({"id": eid, "calendar": cid})
    _out({"ok": True, "calendar": cid, "id": r.get("id"), "undo": r.get("undo")} if r.get("ok") else r)


def _export_lacks(opts: dict) -> str:
    """After sub_items(): why an export with these options would leave out a whole calendar that was chosen ("" = it is
    complete). A file that is short of a calendar and says nothing is found out when it is needed."""
    if opts.get("event"):
        return ""
    chosen = {str(opts["calendar"])} if opts.get("calendar") else {str(c) for c in opts["calendars"]} if opts.get("calendars") else None
    for c in cl.load()["calendars"]:
        if c["id"] in _SUB_UNREAD and (c["id"] in chosen if chosen is not None else opts.get("all") or c["visible"]):
            return "“%s” can not be exported now. %s" % (c["name"], _SUB_UNREAD[c["id"]])
    return ""


def cmd_export(path: str, payload: str = "{}") -> None:
    try:
        opts = json.loads(payload or "{}")
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    opts = opts if isinstance(opts, dict) else {}
    extra = sub_items()
    lacks = _export_lacks(opts)
    _out({"ok": False, "error": lacks} if lacks else cl.export(path, opts, overwrite=bool(opts.get("overwrite")), extra=extra))


def cmd_export_preview(payload: str = "{}") -> None:
    """How many events an export with these options would carry."""
    try:
        opts = json.loads(payload or "{}")
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    opts = opts if isinstance(opts, dict) else {}
    extra = sub_items()
    lacks = _export_lacks(opts)
    if lacks:
        return _out({"ok": False, "error": lacks})
    items, _cals, used, skipped = cl.pick_items(opts, extra)
    _out({"ok": True, "count": len(items), "calendars": [c["name"] for c in used], "skipped": len(skipped)})


def cmd_search(query: str, payload: str = "{}") -> None:
    """Search EVERYTHING, not just the month on screen: title, location, notes,
    category and calendar name, over the year behind and two ahead. Hidden
    calendars are searched too (flagged, so the window can say so)."""
    try:
        opts = json.loads(payload or "{}")
    except (ValueError, TypeError):
        opts = {}
    q = (query or "").strip().casefold()
    if not q:
        return _out({"ok": True, "events": [], "truncated": False})
    today = date.today()
    a = date.fromisoformat(opts["from"]) if opts.get("from") else today - timedelta(days=365)
    b = date.fromisoformat(opts["to"]) if opts.get("to") else today + timedelta(days=730)
    cals = cl.by_id(cl.load())
    rows = []
    for it in all_items():
        cal = cl.resolve(it, cals)
        hay = " ".join(str(it.get(k) or "") for k in ("title", "location", "notes", "category")) + " " + cal["name"]
        if q not in hay.casefold():
            continue
        for when in occurrences(it, a, b):
            rows.append(_pack(when, it, cals))
    rows.sort(key=lambda r: (r["iso"], 0 if r["allDay"] else 1, r["start"]))
    cap = 400
    _out({"ok": True, "events": rows[:cap], "truncated": len(rows) > cap, "total": len(rows)})


def cmd_tzconv(tz: str, day: str, start: str, end: str = "") -> None:
    """An event's wall time in zone `tz` -> this machine's time: {date, start, end, dayShift, abbrThere, abbrHere}."""
    if not cl.valid_tz(tz):
        _out({"ok": False, "error": "unknown zone"})
        return
    try:
        d = date.fromisoformat(day)
        sh, sm = (int(x) for x in start.split(":"))
        base = datetime(d.year, d.month, d.day, sh, sm)
        e = None
        if end:
            eh, em = (int(x) for x in end.split(":"))
            e = datetime(d.year, d.month, d.day, eh, em)
            if e <= base:
                e += timedelta(days=1)
    except (ValueError, TypeError):
        _out({"ok": False, "error": "bad time"})
        return
    s0 = _local(base, tz)
    e0 = _local(e, tz) if e else None
    there = base.replace(tzinfo=_zone(tz))
    _out({"ok": True, "date": s0.date().isoformat(), "start": _hhmm(s0), "end": _hhmm(e0) if e0 else "",
          "endDate": e0.date().isoformat() if e0 else "", "dayShift": (s0.date() - base.date()).days,
          "abbrThere": there.tzname() or tz, "abbrHere": s0.astimezone().tzname() or ""})


def cmd_tzlist() -> None:
    """Every zone this machine knows: [{name, city, region, offset (min from UTC now), abbr}] for the zone picker."""
    try:
        from zoneinfo import ZoneInfo, available_timezones
        names = sorted(n for n in available_timezones() if "/" in n and not n.startswith(("Etc/", "SystemV/", "posix", "right")))
    except Exception:  # noqa: BLE001
        names = []
    now = datetime.now(timezone.utc)
    rows = []
    for n in ["UTC"] + names:
        try:
            z = now.astimezone(ZoneInfo(n))
        except Exception:  # noqa: BLE001
            continue
        rows.append({"name": n, "city": n.split("/")[-1].replace("_", " "), "region": n.split("/")[0] if "/" in n else "",
                     "offset": int(z.utcoffset().total_seconds() // 60), "abbr": z.tzname() or ""})
    _out({"ok": True, "zones": rows, "here": local_zone_name()})


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "range"
    args = sys.argv[2:]
    _QUIET = _unheard(op, args)
    no = _can_not(op, args)
    blind = None if no else _blind(op)
    if no or blind:
        _out(blind or {"ok": False, "error": no})
    elif op == "range" and len(args) >= 2:
        cmd_range(args[0], args[1], only_visible=len(args) > 2 and args[2] == "visible")
    elif op == "add" and len(args) >= 2:
        cmd_add(args[0], args[1], args[2] if len(args) > 2 else "General", args[3] if len(args) > 3 else "")
    elif op == "save" and args:
        cmd_save(args[0])
    elif op == "delete" and args:
        cmd_delete(args[0], args[1] if len(args) > 1 else "all", args[2] if len(args) > 2 else "")
    elif op == "ack-notices":
        err = _safe.ack_notices(args)
        _out({"ok": False, "error": err} if err else {"ok": True})
    elif op == "done" and args:
        cmd_done(args[0])
    elif op == "migrate":
        json.dump(migrate(dry="--dry-run" in args), sys.stdout)
    elif op == "import-ics" and args:
        cmd_import_ics(args[0], args[1] if len(args) > 1 else "")
    elif op == "import-preview" and args:
        cmd_import_preview(args[0])
    elif op == "calendars":
        cmd_calendars()
    elif op == "cal-save" and args:
        cmd_cal_save(args[0])
    elif op == "cal-show" and args:
        cmd_cal_show(args[0])
    elif op == "cal-delete" and args:
        cmd_cal_delete(args[0], args[1] if len(args) > 1 else "move", args[2] if len(args) > 2 else "")
    elif op == "set-calendar" and len(args) >= 2:
        cmd_set_calendar(args[0], args[1])
    elif op == "prefs" and args:
        cmd_prefs(args[0])
    elif op == "export-ics" and args:
        cmd_export(args[0], args[1] if len(args) > 1 else "{}")
    elif op == "export-preview":
        cmd_export_preview(args[0] if args else "{}")
    elif op == "search" and args:
        cmd_search(args[0], args[1] if len(args) > 1 else "{}")
    elif op == "sub-add" and args:
        cmd_sub_add(args[0])
    elif op == "sub-set" and args:
        cmd_sub_set(args[0])
    elif op == "sub-refresh":
        cmd_sub_refresh(args[0] if args else "all")
    elif op == "sub-remove" and args:
        cmd_sub_remove(args[0])
    elif op == "restore" and args:
        cmd_restore(args[0])
    elif op == "alerts":
        cmd_alerts()
    elif op == "quick" and args:
        cmd_quick(args[0], args[1] if len(args) > 1 else "", args[2] if len(args) > 2 else "",
                  args[3] if len(args) > 3 else "{}")
    elif op == "counts" and len(args) >= 2:
        cmd_counts(args[0], args[1])
    elif op == "tzconv" and len(args) >= 3:
        cmd_tzconv(args[0], args[1], args[2], args[3] if len(args) > 3 else "")
    elif op == "tzlist":
        cmd_tzlist()
    elif op == "tz":
        _out({"ok": True, "zone": local_zone_name(), "info": [tz_info(z) for z in args if cl.valid_tz(z)]})
    elif _blind("range"):
        _out(_blind("range"))
    else:
        today = date.today()
        start = today.replace(day=1) - timedelta(days=7)
        end = start + timedelta(days=50)
        cmd_range(start.isoformat(), end.isoformat())
