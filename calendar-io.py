#!/usr/bin/env python3
"""Agenda I/O for Calendar.qml. Same ~/.config/nyxus/agenda.json as GTK."""
from __future__ import annotations

import json
import sys
from datetime import date, datetime, timedelta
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
    CATEGORIES, add_item, delete_item, items_between, occurrences, set_done,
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

import re  # noqa: E402
import uuid  # noqa: E402

import nyxus_calendars as cl  # noqa: E402
import nyxus_remstore as rs  # noqa: E402
from nyxus_agenda import _parse, load_agenda, save_agenda  # noqa: E402,F401
from nyxus_agenda import REPEATS  # noqa: E402


def _iso_day(d: date) -> str:
    return d.isoformat()


def _hhmm(dt):
    return dt.strftime("%H:%M") if dt else ""


def _pack(when: datetime, it: dict, cals: dict | None = None) -> dict:
    cals = cals if cals is not None else cl.by_id(cl.load())
    cal = cl.resolve(it, cals)
    base = _parse(it.get("due"))
    end = _parse(it.get("end"))
    occ_end = (when + (end - base)) if (end and base and end >= base) else None
    all_day = bool(it.get("all_day"))
    return {
        "id": it.get("id"),
        "title": it.get("title") or "",
        "category": it.get("category") or "General",
        "colour": CAT_COLOUR.get(it.get("category") or "General", "#4f7fa6"),
        "due": when.isoformat(timespec="minutes"),
        "iso": when.date().isoformat(),
        "base": base.isoformat(timespec="minutes") if base else when.isoformat(timespec="minutes"),
        "baseDate": base.date().isoformat() if base else when.date().isoformat(),
        "allDay": all_day,
        "start": "" if all_day else _hhmm(when),
        "end": "" if (all_day or not occ_end) else occ_end.isoformat(timespec="minutes"),
        "endTime": "" if (all_day or not occ_end) else _hhmm(occ_end),
        "repeat": it.get("repeat") or "none",
        "remind": it.get("remind", -1) if it.get("remind") is not None else -1,
        "done": bool(it.get("done")),
        "notes": it.get("notes") or "",
        "location": it.get("location") or "",
        "kind": it.get("kind") or "event",
        # ADDITIVE (multi-calendar): every old reader ignores these three.
        "calendar": cal["id"],
        "calName": cal["name"],
        "calColour": cal["colour"],
        "calHidden": not cal["visible"],
    }


def cmd_range(a: str, b: str, only_visible: bool = False) -> None:
    """Events in [a, b], recurrence expanded.

    SHAPE CONTRACT (the Calendar widget reads this through CalendarAgenda.js):
    every field that was here is still here, unchanged. Added, and ignorable:
    per-event `calendar` `calName` `calColour` `calHidden`, and top-level
    `calendars` and `prefs`. Events of a hidden calendar are INCLUDED (flagged
    `calHidden`) unless the caller passes the third argument `visible`."""
    start = date.fromisoformat(a)
    end = date.fromisoformat(b)
    import nyxus_agenda as _ag
    import nyxus_safe as _safe
    store = cl.load()
    cals = cl.by_id(store)
    rows = [_pack(when, it, cals) for when, it in items_between(start, end)]
    if only_visible:
        rows = [r for r in rows if not r["calHidden"]]
    rows.sort(key=lambda r: (r["iso"], 0 if r["allDay"] else 1, r["start"]))
    notices = _safe.pending_notices([_ag.STORE, Path(rs.store_path()), cl.STORE])
    n = cl.counts(load_agenda(), cals)
    json.dump({
        "ok": True,
        "notices": notices,
        "events": rows,
        "categories": [{"id": c, "colour": CAT_COLOUR[c]} for c in CATEGORIES],
        "calendars": [{**c, "count": n.get(c["id"], 0)} for c in store["calendars"]],
        "prefs": store["prefs"],
    }, sys.stdout)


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


def cmd_save(payload: str) -> None:
    """Create or edit one event (upsert by `id`).

    payload (JSON): {id?, title, date: YYYY-MM-DD, allDay, start: HH:MM,
    end?: HH:MM (same day), category, repeat, remind: minutes|-1, notes,
    location}. Fields left out keep their stored value on an edit. Editing a
    repeating event edits the whole series."""
    try:
        p = json.loads(payload)
    except (ValueError, TypeError):
        json.dump({"ok": False, "error": "bad payload"}, sys.stdout)
        return
    items = load_agenda()
    old = None
    if p.get("id"):
        for i in items:
            if i.get("id") == p["id"]:
                old = i
                break
    title = str(p.get("title", old.get("title") if old else "")).strip()
    if not title:
        json.dump({"ok": False, "error": "need a title"}, sys.stdout)
        return
    try:
        d = date.fromisoformat(str(p.get("date") or (old or {}).get("due", "")[:10]))
    except ValueError:
        json.dump({"ok": False, "error": "bad date"}, sys.stdout)
        return
    all_day = bool(p.get("allDay", old.get("all_day") if old else False))
    if all_day:
        due = datetime(d.year, d.month, d.day, 9, 0)
        end = None
    else:
        st = _hm(p.get("start"))
        if st is None and old and old.get("due"):
            ob = _parse(old["due"])
            st = (ob.hour, ob.minute) if ob else None
        if st is None:
            st = (9, 0)
        due = datetime(d.year, d.month, d.day, st[0], st[1])
        end = None
        en = _hm(p.get("end")) if "end" in p else None
        if en is not None:
            e = datetime(d.year, d.month, d.day, en[0], en[1])
            if e > due:
                end = e
        elif "end" not in p and old and old.get("end"):
            oe, ob = _parse(old["end"]), _parse(old.get("due"))
            if oe and ob and oe > ob:
                end = due + (oe - ob)
    cat = p.get("category", (old or {}).get("category") or "General")
    cat = cat if cat in CATEGORIES else "General"
    rep = str(p.get("repeat", (old or {}).get("repeat") or "none")).lower()
    rep = rep if rep in REPEATS else "none"
    try:
        remind = int(p.get("remind", (old or {}).get("remind", -1)))
    except (TypeError, ValueError):
        remind = -1
    # ADDITIVE: the calendar the event is on. Unset on an edit keeps what is
    # stored; an unknown id falls back to the default calendar (never an error,
    # so a stale window cannot lose an event).
    cals = cl.by_id(cl.load())
    cal_id = str(p.get("calendar") or (old or {}).get("calendar") or "")
    if cal_id and cal_id not in cals:
        cal_id = cl.DEFAULT_ID
    fields = {
        "title": title,
        "due": due.isoformat(timespec="minutes"),
        "end": end.isoformat(timespec="minutes") if end else None,
        "all_day": all_day,
        "category": cat,
        "repeat": rep,
        "remind": remind,
        "notified": False,
    }
    if cal_id:
        fields["calendar"] = cal_id
    for k in ("notes", "location"):
        if k in p:
            fields[k] = str(p[k] or "")
    if old is not None:
        old.update(fields)
        eid = old["id"]
    else:
        eid = uuid.uuid4().hex
        items.append({
            "id": eid, "kind": "event", "notes": "", "location": "",
            "done": False, "created": datetime.now().isoformat(timespec="seconds"),
            **fields,
        })
    err = save_agenda(items)
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
        return
    json.dump({"ok": True, "id": eid, "due": fields["due"],
               "allDay": all_day, "remind": remind, "repeat": rep,
               "title": title, "calendar": cal_id or cl.DEFAULT_ID}, sys.stdout)


def cmd_delete(eid: str, mode: str = "all", day: str = "") -> None:
    """delete ID            -> the whole event / series
    delete ID one DAY       -> only that day's occurrence of a repeating event
    delete ID following DAY -> that day and every later one"""
    from nyxus_agenda import delete_from, delete_occurrence
    if mode == "one" and day:
        err = delete_occurrence(eid, day)
    elif mode == "following" and day:
        err = delete_from(eid, day)
    else:
        err = delete_item(eid)
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
    else:
        json.dump({"ok": True}, sys.stdout)


def cmd_done(eid: str) -> None:
    set_done(eid, True)
    json.dump({"ok": True}, sys.stdout)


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
        save_agenda(agenda)
        if changed_rem:
            rs.save(rem)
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
            if cur is not None and alarm and "TRIGGER" in alarm and "_alarm" not in cur:
                cur["_alarm"] = alarm["TRIGGER"][0]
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
            else:
                cur.setdefault(name, (val, params))
    out = []
    for e in events:
        try:
            st, all_day = _ics_dt(*e["DTSTART"])
        except (ValueError, KeyError):
            continue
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
            span = max(1, min(31, (en.date() - st.date()).days))      # DTEND is exclusive
        rep, until = "none", ""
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
        cats = _ics_unescape(e.get("CATEGORIES", ("", ""))[0]).split(",")
        cat = "General"
        for c in cats:
            for known in CATEGORIES:
                if c.strip().casefold() == known.casefold():
                    cat = known
                    break
            if cat != "General":
                break
        out.append({
            "uid": e.get("UID", ("", ""))[0] or "",
            "title": _ics_unescape(e.get("SUMMARY", ("(no title)", ""))[0]).strip() or "(no title)",
            "start": st, "end": en if (en and not all_day and en > st) else None, "allDay": all_day,
            "span": span,
            "repeat": rep, "until": until, "exdates": e["_ex"],
            "remind": _alarm_minutes(e["_alarm"]) if "_alarm" in e else None,
            "category": cat,
            "location": _ics_unescape(e.get("LOCATION", ("", ""))[0]),
            "notes": _ics_unescape(e.get("DESCRIPTION", ("", ""))[0]),
            "calname": calname,
        })
    return out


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
        key = ev["uid"] if ev["span"] == 1 else (ev["uid"] + "#0")
        if ev["uid"] and key in seen:
            dup += 1
    names = [ev["title"] for ev in evs[:3]]
    json.dump({"ok": True, "count": len(evs), "duplicates": dup, "calname": evs[0]["calname"] if evs else "",
               "repeating": sum(1 for e in evs if e["repeat"] != "none"),
               "sample": names}, sys.stdout)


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
    seen = {i.get("uid") for i in items if i.get("uid")}
    added = skipped = 0
    for ev in evs:
        st = ev["start"]
        days = ev["span"] if ev["allDay"] else 1
        for k in range(days):
            uid = ev["uid"] if days == 1 else (f"{ev['uid']}#{k}" if ev["uid"] else "")
            if uid and uid in seen:
                skipped += 1
                continue
            d0 = st + timedelta(days=k)
            due = d0.replace(hour=9, minute=0) if ev["allDay"] else d0
            it = {
                "id": uuid.uuid4().hex, "kind": "event", "title": ev["title"],
                "due": due.isoformat(timespec="minutes"),
                "end": ev["end"].isoformat(timespec="minutes") if ev["end"] else None,
                "all_day": ev["allDay"], "notes": ev["notes"], "location": ev["location"],
                "done": False, "notified": False,
                "created": datetime.now().isoformat(timespec="seconds"),
                "category": ev["category"],
                "remind": ev["remind"] if ev["remind"] is not None else -1,
                "repeat": ev["repeat"], "calendar": cal_id,
            }
            if ev["until"] and ev["repeat"] != "none":
                it["until"] = ev["until"]
            if ev["exdates"] and ev["repeat"] != "none":
                it["exdates"] = list(ev["exdates"])
            if uid:
                it["uid"] = uid
                seen.add(uid)
            items.append(it)
            added += 1
    if added:
        from nyxus_agenda import STORE as AGENDA
        rs.backup_once(AGENDA)
        e = save_agenda(items)
        if e:
            json.dump({"ok": False, "error": e}, sys.stdout)
            return
    json.dump({"ok": True, "added": added, "skipped": skipped, "calendar": cal_id,
               "created": made}, sys.stdout)


# ── calendars, export, search ────────────────────────────────────────

def _out(obj) -> None:
    json.dump(obj, sys.stdout)


def cmd_calendars() -> None:
    store = cl.load()
    n = cl.counts(load_agenda(), cl.by_id(store))
    _out({"ok": True, "default": store["default"], "prefs": store["prefs"],
          "calendars": [{**c, "count": n.get(c["id"], 0)} for c in store["calendars"]]})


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
    items = load_agenda()
    for it in items:
        if it.get("id") == eid:
            it["calendar"] = cid
            err = save_agenda(items)
            return _out({"ok": False, "error": err} if err else {"ok": True, "calendar": cid})
    _out({"ok": False, "error": "That event no longer exists."})


def cmd_export(path: str, payload: str = "{}") -> None:
    try:
        opts = json.loads(payload or "{}")
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    _out(cl.export(path, opts if isinstance(opts, dict) else {}, overwrite=bool(opts.get("overwrite"))))


def cmd_export_preview(payload: str = "{}") -> None:
    """How many events an export with these options would carry."""
    try:
        opts = json.loads(payload or "{}")
    except (ValueError, TypeError):
        return _out({"ok": False, "error": "bad payload"})
    items, _cals, used, skipped = cl.pick_items(opts if isinstance(opts, dict) else {})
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
    for it in load_agenda():
        cal = cl.resolve(it, cals)
        hay = " ".join(str(it.get(k) or "") for k in ("title", "location", "notes", "category")) + " " + cal["name"]
        if q not in hay.casefold():
            continue
        for when in occurrences(it, a, b):
            rows.append(_pack(when, it, cals))
    rows.sort(key=lambda r: (r["iso"], 0 if r["allDay"] else 1, r["start"]))
    cap = 400
    _out({"ok": True, "events": rows[:cap], "truncated": len(rows) > cap, "total": len(rows)})


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "range"
    args = sys.argv[2:]
    if op == "range" and len(args) >= 2:
        cmd_range(args[0], args[1], only_visible=len(args) > 2 and args[2] == "visible")
    elif op == "add" and len(args) >= 2:
        cmd_add(args[0], args[1], args[2] if len(args) > 2 else "General", args[3] if len(args) > 3 else "")
    elif op == "save" and args:
        cmd_save(args[0])
    elif op == "delete" and args:
        cmd_delete(args[0], args[1] if len(args) > 1 else "all", args[2] if len(args) > 2 else "")
    elif op == "ack-notices":
        import nyxus_safe as _safe
        _safe.ack_notices(args)
        json.dump({"ok": True}, sys.stdout)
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
    else:
        today = date.today()
        start = today.replace(day=1) - timedelta(days=7)
        end = start + timedelta(days=50)
        cmd_range(start.isoformat(), end.isoformat())
