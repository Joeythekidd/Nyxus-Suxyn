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
    CATEGORIES, add_item, delete_item, items_between, set_done,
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

import nyxus_remstore as rs  # noqa: E402
from nyxus_agenda import _parse, load_agenda, save_agenda  # noqa: E402,F401
from nyxus_agenda import REPEATS  # noqa: E402


def _iso_day(d: date) -> str:
    return d.isoformat()


def _hhmm(dt):
    return dt.strftime("%H:%M") if dt else ""


def _pack(when: datetime, it: dict) -> dict:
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
    }


def cmd_range(a: str, b: str) -> None:
    start = date.fromisoformat(a)
    end = date.fromisoformat(b)
    import nyxus_agenda as _ag
    import nyxus_safe as _safe
    rows = [_pack(when, it) for when, it in items_between(start, end)]
    rows.sort(key=lambda r: (r["iso"], 0 if r["allDay"] else 1, r["start"]))
    notices = _safe.pending_notices([_ag.STORE, Path(rs.store_path())])
    json.dump({
        "ok": True,
        "notices": notices,
        "events": rows,
        "categories": [{"id": c, "colour": CAT_COLOUR[c]} for c in CATEGORIES],
    }, sys.stdout)


def cmd_add(title: str, day: str, category: str = "General") -> None:
    """Quick add: an ALL-DAY event on `day`, no alert. (It used to be forced
    to 09:00 and mirrored into Reminders at 09:00; timed events and alerts
    now go through `save`.)"""
    title = (title or "").strip()
    if not title:
        json.dump({"ok": False, "error": "need a title"}, sys.stdout)
        return
    cmd_save(json.dumps({"title": title, "date": day, "allDay": True,
                         "category": category}))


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
               "title": title}, sys.stdout)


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


def parse_ics(text: str) -> list[dict]:
    events, cur = [], None
    for ln in _unfold(text):
        if ln.upper() == "BEGIN:VEVENT":
            cur = {}
        elif ln.upper() == "END:VEVENT":
            if cur is not None and "DTSTART" in cur:
                events.append(cur)
            cur = None
        elif cur is not None and ":" in ln:
            head, _, val = ln.partition(":")
            name, _, params = head.partition(";")
            cur.setdefault(name.upper(), (val, params))
    out = []
    for e in events:
        try:
            st, all_day = _ics_dt(*e["DTSTART"])
        except (ValueError, KeyError):
            continue
        en = None
        if "DTEND" in e and not all_day:
            try:
                en = _ics_dt(*e["DTEND"])[0]
            except ValueError:
                en = None
        rep = "none"
        if "RRULE" in e:
            m = re.search(r"FREQ=(DAILY|WEEKLY|MONTHLY|YEARLY)", e["RRULE"][0].upper())
            if m:
                rep = m.group(1).lower()
        out.append({
            "uid": e.get("UID", ("", ""))[0] or "",
            "title": _ics_unescape(e.get("SUMMARY", ("(no title)", ""))[0]).strip() or "(no title)",
            "start": st, "end": en if (en and en > st) else None, "allDay": all_day,
            "repeat": rep,
            "location": _ics_unescape(e.get("LOCATION", ("", ""))[0]),
            "notes": _ics_unescape(e.get("DESCRIPTION", ("", ""))[0]),
        })
    return out


def cmd_import_ics(path: str) -> None:
    try:
        text = Path(path).expanduser().read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        json.dump({"ok": False, "error": str(e)}, sys.stdout)
        return
    items = load_agenda()
    seen = {i.get("uid") for i in items if i.get("uid")}
    added = skipped = 0
    for ev in parse_ics(text):
        if ev["uid"] and ev["uid"] in seen:
            skipped += 1
            continue
        st = ev["start"]
        due = st.replace(hour=9, minute=0) if ev["allDay"] else st
        it = {
            "id": uuid.uuid4().hex, "kind": "event", "title": ev["title"],
            "due": due.isoformat(timespec="minutes"),
            "end": ev["end"].isoformat(timespec="minutes") if ev["end"] else None,
            "all_day": ev["allDay"], "notes": ev["notes"], "location": ev["location"],
            "done": False, "notified": False,
            "created": datetime.now().isoformat(timespec="seconds"),
            "category": "General", "remind": -1, "repeat": ev["repeat"],
        }
        if ev["uid"]:
            it["uid"] = ev["uid"]
            seen.add(ev["uid"])
        items.append(it)
        added += 1
    if added:
        from nyxus_agenda import STORE as AGENDA
        rs.backup_once(AGENDA)
        save_agenda(items)
    json.dump({"ok": True, "added": added, "skipped": skipped}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "range"
    args = sys.argv[2:]
    if op == "range" and len(args) >= 2:
        cmd_range(args[0], args[1])
    elif op == "add" and len(args) >= 2:
        cmd_add(args[0], args[1], args[2] if len(args) > 2 else "General")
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
        cmd_import_ics(args[0])
    else:
        today = date.today()
        start = today.replace(day=1) - timedelta(days=7)
        end = start + timedelta(days=50)
        cmd_range(start.isoformat(), end.isoformat())
