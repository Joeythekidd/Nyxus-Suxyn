#!/usr/bin/env python3
"""
NYXUS Agenda — the one store Calendar and Reminders share.

Both apps read and write ~/.config/nyxus/agenda.json, so a reminder with a due
date appears on the calendar and an event added on the calendar appears in the
reminders list. Two apps over one file, rather than two apps that each know
half of your week.

Writes are atomic (temp file + rename). A half-written agenda.json would lose
everything the user has ever entered, and a crash mid-save is exactly when
that happens.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import uuid
from datetime import date, datetime, timedelta
from pathlib import Path

import nyxus_safe as _safe

STORE = Path(os.path.expanduser("~/.config/nyxus/agenda.json"))


#: Plain-words note about the last load/save (a damaged file that was set aside,
#: a failed save). Callers that talk to the person (calendar-io) pass it on.
LAST_NOTE = ""
LAST_SAVE_ERROR = ""


def load_agenda() -> list[dict]:
    """The items. A damaged agenda.json is never treated as empty-and-overwritable:
    it is set aside as agenda.json.corrupt-<date> and the newest good backup
    (agenda.json.bak) is restored (see nyxus_safe)."""
    global LAST_NOTE
    data, note = _safe.read_json(
        STORE, validate=lambda d: isinstance(d, dict) and isinstance(d.get("items", []), list))
    if note:
        LAST_NOTE = note
        print(f"nyxus-agenda: {note}", file=sys.stderr)
    if isinstance(data, dict):
        return data.get("items", [])
    return []


def save_agenda(items: list[dict]) -> str:
    """Atomic save that keeps the previous copy as agenda.json.bak. Returns ""
    on success or a plain-words error (also remembered in LAST_SAVE_ERROR)."""
    global LAST_SAVE_ERROR
    err = _safe.write_json(STORE, {"items": items}, indent=2)
    LAST_SAVE_ERROR = err
    if err:
        print(f"nyxus-agenda: {err}", file=sys.stderr)
    return err


def add_item(*, kind: str, title: str, due: str | None = None,
             notes: str = "", category: str = "General",
             end: str | None = None, location: str = "",
             remind: int = -1, repeat: str = "none",
             all_day: bool = False) -> dict:
    """Add one agenda item.

    ⚠ The five keyword arguments after `notes` were added on 2026-08-11 for
    the Calendar rebuild and every one of them has a default, because
    `nyxus_reminders.py` calls this as `add_item(kind=, title=, due=)` and
    must keep working untouched. Everything that READS these fields uses
    `.get(...)` with the same default, so an agenda.json written before this
    change loads without migration.

      category  one of CATEGORIES -- colour-codes the event
      end       ISO-8601 end stamp, or None for a point-in-time item
      location  free text
      remind    minutes BEFORE `due` to alert; -1 means "do not alert"
      repeat    none | daily | weekly | monthly | yearly
      all_day   draw in the all-day band rather than at a clock position
    """
    item = {
        "id": uuid.uuid4().hex[:12],
        "kind": kind,                    # "reminder" | "event"
        "title": title,
        "due": due,                      # ISO-8601 to the minute, or None
        "notes": notes,
        "done": False,
        "notified": False,
        "created": datetime.now().isoformat(timespec="seconds"),
        "category": category,
        "end": end,
        "location": location,
        "remind": remind,
        "repeat": repeat,
        "all_day": all_day,
    }
    items = load_agenda()
    items.append(item)
    save_agenda(items)
    return item


def update_item(item_id: str, **fields) -> None:
    """Patch an existing item in place. Unknown ids are a no-op rather than
    an error -- the calendar can race a delete from Reminders."""
    items = load_agenda()
    for i in items:
        if i.get("id") == item_id:
            i.update(fields)
            break
    save_agenda(items)


def delete_item(item_id: str) -> str:
    return save_agenda([i for i in load_agenda() if i.get("id") != item_id])


def delete_occurrence(item_id: str, day: str) -> str:
    """Remove ONE occurrence of a repeating item (it is skipped on `day`)."""
    items = load_agenda()
    for i in items:
        if i.get("id") == item_id:
            ex = list(i.get("exdates") or [])
            if day not in ex:
                ex.append(day)
            i["exdates"] = ex
            break
    return save_agenda(items)


def delete_from(item_id: str, day: str) -> str:
    """Remove `day` and every later occurrence: the series ends the day before.
    From its first day on, that is the same as deleting the whole series."""
    items = load_agenda()
    out = []
    for i in items:
        if i.get("id") == item_id:
            base = _parse(i.get("due"))
            if base is None or base.date().isoformat() >= day:
                continue                      # whole series goes
            i["until"] = (date.fromisoformat(day) - timedelta(days=1)).isoformat()
        out.append(i)
    return save_agenda(out)


def set_done(item_id: str, done: bool) -> None:
    items = load_agenda()
    for i in items:
        if i.get("id") == item_id:
            i["done"] = done
            if done:
                i["notified"] = True     # do not chime for a finished task
    save_agenda(items)


def items_on(day: date) -> list[dict]:
    """Everything scheduled on a given day, earliest first."""
    key = day.isoformat()
    out = [i for i in load_agenda() if (i.get("due") or "").startswith(key)]
    return sorted(out, key=lambda i: i.get("due") or "")


# ══════════════════════════════════════════════════════════════════════
# Categories, recurrence and alerts — added 2026-08-11 for the Calendar
# rebuild (SPEC_NYXUS_APP_SUITE §2). Everything below reads items with
# `.get(..., default)` so a pre-2026-08-11 agenda.json needs no migration.
# ══════════════════════════════════════════════════════════════════════

#: Category names only. The COLOURS live in nyxus_calendar, because the
#: palette is a UI concern and this module is imported by the reminder
#: daemon too -- it must not need a display to load.
CATEGORIES = ("General", "Work", "Personal", "Health",
              "Birthday", "Travel", "Urgent")

REPEATS = ("none", "daily", "weekly", "monthly", "yearly")

#: Reminder lead times offered in the wizard: label -> minutes before.
#: -1 is "no alert" and is the default, so nothing starts chiming at people
#: who only ever wanted a calendar.
REMIND_CHOICES = (
    ("No alert", -1), ("At the time", 0), ("5 minutes before", 5),
    ("15 minutes before", 15), ("30 minutes before", 30),
    ("1 hour before", 60), ("1 day before", 1440),
)


def _parse(stamp):
    """ISO-8601 -> datetime, or None. Never raises: agenda.json is
    hand-editable and one bad stamp must not empty the calendar."""
    if not stamp:
        return None
    try:
        return datetime.fromisoformat(stamp)
    except (ValueError, TypeError):
        return None


def _shift_months(d: datetime, months: int) -> datetime:
    """Add months, clamping the day. 31 Jan + 1 month is 28/29 Feb, not a
    ValueError -- which is what naive day-arithmetic produces every March."""
    y, m = d.year, d.month + months
    y += (m - 1) // 12
    m = (m - 1) % 12 + 1
    import calendar as _cal
    day = min(d.day, _cal.monthrange(y, m)[1])
    return d.replace(year=y, month=m, day=day)


def occurrences(item: dict, start: date, end: date) -> list[datetime]:
    """Every datetime `item` lands on within [start, end] inclusive.

    A non-repeating item yields at most one. A repeating one is expanded
    lazily and CAPPED -- an unbounded `while` here would hang the UI the
    first time somebody made a daily event and then scrolled to the year
    3000, which is exactly the kind of thing a calendar gets asked to do."""
    base = _parse(item.get("due"))
    if base is None:
        return []
    rep = (item.get("repeat") or "none").lower()
    if rep not in REPEATS or rep == "none":
        return [base] if start <= base.date() <= end else []

    out, cur, guard, k = [], base, 0, 0
    # Fast-forward to the window instead of stepping from the epoch.
    if rep == "daily" and cur.date() < start:
        cur += timedelta(days=(start - cur.date()).days)
    while cur.date() <= end and guard < 4000:
        guard += 1
        if cur.date() >= start:
            out.append(cur)
        k += 1
        if rep == "daily":
            cur += timedelta(days=1)
        elif rep == "weekly":
            cur += timedelta(weeks=1)
        elif rep == "monthly":
            # From the ORIGINAL date each time. Stepping cur by one month
            # compounds the clamp: 31 Jan -> 28 Feb -> 28 Mar (never 31 Mar).
            cur = _shift_months(base, k)
        elif rep == "yearly":
            cur = _shift_months(base, 12 * k)
        else:
            break
    ex = set(item.get("exdates") or [])
    until = item.get("until")
    if ex or until:
        out = [c for c in out if c.date().isoformat() not in ex
               and (not until or c.date().isoformat() <= until)]
    return out


def items_between(start: date, end: date) -> list[tuple[datetime, dict]]:
    """(when, item) for everything in [start, end], recurrences expanded,
    earliest first. This is what the month/week/day grids all read."""
    out: list[tuple[datetime, dict]] = []
    for it in load_agenda():
        for when in occurrences(it, start, end):
            out.append((when, it))
    out.sort(key=lambda p: p[0])
    return out


def items_on_day(day: date) -> list[tuple[datetime, dict]]:
    """Like items_on(), but recurrence-aware and returning the resolved
    datetime. items_on() is kept unchanged because Reminders still uses it."""
    return items_between(day, day)


def due_alerts(now: datetime | None = None) -> list[tuple[dict, datetime]]:
    """Items whose reminder lead time has arrived and that have not been
    alerted yet. The caller is responsible for calling notify() and then
    marking them, so a crash between the two re-alerts rather than silently
    swallowing the only warning the user asked for."""
    now = now or datetime.now()
    ready = []
    for it in load_agenda():
        lead = it.get("remind", -1)
        if lead is None or lead < 0 or it.get("done") or it.get("notified"):
            continue
        when = _parse(it.get("due"))
        if when is None:
            continue
        if when - timedelta(minutes=lead) <= now <= when + timedelta(minutes=5):
            ready.append((it, when))
    return ready


def mark_notified(item_id: str) -> None:
    update_item(item_id, notified=True)


def notifications_allowed(app_key: str = "calendar") -> bool:
    """Whether `app_key` may raise a desktop notification.

    `notifications` is one of `nyxus_appkit.UNIVERSAL_PREFS` — the
    "background permissions" half of SPEC_NYXUS_APP_SUITE §3.2 — and until
    2026-08-11 nothing read it, which made it a switch that did nothing.
    Read through the appkit hook so the single store
    `~/.config/nyxus/app-prefs.json` stays the only place an app preference
    lives; agenda must never grow a second copy of this answer.

    Default True on any failure. A missing preferences file must not
    silence a reminder somebody set.
    """
    try:
        from nyxus_appkit import pref
        return bool(pref(app_key, "notifications", True))
    except Exception:
        return True


def notify(title: str, body: str, urgency: str = "normal",
           app_key: str = "calendar") -> None:
    """Desktop notification plus the NYXUS chime. Both best-effort: a missing
    notifier must never take the app down with it.

    `app_key` is the preference block consulted for permission. It defaults
    to `calendar` because Calendar is the roster app this store belongs to
    — Reminders is the second front-end onto the same agenda.json, so one
    person turning off calendar alerts means both, which is what the toggle
    reads as.
    """
    if not notifications_allowed(app_key):
        return
    for cmd in (["notify-send", "-a", "NYXUS", "-u", urgency, title, body],
                ["nyxus-sound", "alert"]):
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
        except OSError:
            pass
