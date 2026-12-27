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

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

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
    (agenda.json.bak) is restored (see nyxus_safe). One that can not be read stays
    as it is, and save_agenda refuses until it can. An entry that is no item is
    left out, and a copy of the file is kept."""
    global LAST_NOTE
    data, note = _safe.read_json(
        STORE, validate=lambda d: isinstance(d, dict) and isinstance(d.get("items", []), list))
    if note:
        LAST_NOTE = note
        print(f"nyxus-agenda: {note}", file=sys.stderr)
    if not isinstance(data, dict):
        return []
    raw = data.get("items", [])
    items = [t for t in map(_tidy, raw) if t is not None]
    if items != raw:
        LAST_NOTE = _safe.keep_copy(STORE)
        print(f"nyxus-agenda: {LAST_NOTE}", file=sys.stderr)
    return items


_TEXTS = ("id", "kind", "title", "due", "end", "notes", "location", "category", "repeat", "until", "tz", "calendar",
          "uid", "seriesId", "occOf", "created", "snooze_until", "last_fired")


def _tidy(it) -> dict | None:
    """An item every program here can work with: None for what is no item, and a field of the wrong kind (a number for
    a title, a list for a date) becomes text or goes. A good item comes back as it is."""
    if not isinstance(it, dict):
        return None
    fix = {}
    for k in _TEXTS:
        v = it.get(k)
        if v is not None and not isinstance(v, str):
            fix[k] = str(v) if isinstance(v, (int, float)) else None
    if it.get("title", "") is None or fix.get("title", "") is None:
        fix["title"] = ""
    for k in ("exdates", "weekdays", "alerts", "invitees"):
        v = it.get(k)
        if v is not None and not isinstance(v, list) and not (k == "invitees" and isinstance(v, str)):
            fix[k] = None
    if isinstance(it.get("exdates"), list) and not all(isinstance(x, str) for x in it["exdates"]):
        fix["exdates"] = [x for x in it["exdates"] if isinstance(x, str)]
    lead = it.get("remind")
    if lead is not None and not (isinstance(lead, (int, float)) and -1e6 < lead < 1e6):
        fix["remind"] = -1
    if not fix:
        return it
    return {k: v for k, v in {**it, **fix}.items() if not (k in fix and v is None)}


def _rest() -> dict:
    """What else is in the file beside the items (nothing of ours): a save keeps it."""
    try:
        data = _safe.parse_json(_safe.read_bytes(STORE) or b"{}")
    except (OSError, ValueError):
        return {}
    return {k: v for k, v in data.items() if k != "items"} if isinstance(data, dict) else {}


def save_agenda(items: list[dict]) -> str:
    """Atomic save that keeps the previous copy as agenda.json.bak. Returns ""
    on success or a plain-words error (also remembered in LAST_SAVE_ERROR)."""
    global LAST_SAVE_ERROR
    err = _safe.write_json(STORE, {**_rest(), "items": items}, indent=2)
    LAST_SAVE_ERROR = err
    if err:
        print(f"nyxus-agenda: {err}", file=sys.stderr)
    return err


def add_item(*, kind: str, title: str, due: str | None = None,
             notes: str = "", category: str = "General",
             end: str | None = None, location: str = "",
             remind: int = -1, repeat: str = "none",
             all_day: bool = False) -> dict:
    """Add one agenda item. LAST_SAVE_ERROR says why, when it was not saved.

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


def update_item(item_id: str, **fields) -> str:
    """Patch an existing item in place. Unknown ids are a no-op rather than
    an error -- the calendar can race a delete from Reminders. Returns ""
    or why it was not saved."""
    items = load_agenda()
    for i in items:
        if i.get("id") == item_id:
            i.update(fields)
            break
    return save_agenda(items)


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


def set_done(item_id: str, done: bool) -> str:
    items = load_agenda()
    for i in items:
        if i.get("id") == item_id:
            i["done"] = done
            if done:
                i["notified"] = True     # do not chime for a finished task
    return save_agenda(items)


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


def _nth_weekday(y: int, m: int, weekday: int, nth: int):
    """The `nth` (1..5, or -1 = last) `weekday` (0 = Monday) of a month, or
    None when the month has no such day (a 5th Tuesday)."""
    import calendar as _cal
    dim = _cal.monthrange(y, m)[1]
    if nth == -1:
        last = date(y, m, dim)
        return last - timedelta(days=(last.weekday() - weekday) % 7)
    first = date(y, m, 1)
    d = first + timedelta(days=(weekday - first.weekday()) % 7 + 7 * (nth - 1))
    return d if d.month == m else None


def month_nth_of(d) -> int:
    """Which weekday-of-the-month `d` is: 1..4, or -1 when it is the last one
    (a 5th Monday is always the last Monday, so it is called that)."""
    nth = (d.day - 1) // 7 + 1
    if (d + timedelta(days=7)).month != d.month:
        return -1
    return min(nth, 4)


def _gen(base: datetime, rep: str, interval: int, wk: list, k0: int, mnth: int = 0):
    """Occurrences of a rule in order, starting at step k0 (a fast-forward
    the caller may use when it does not need to count from the beginning)."""
    k = k0
    if rep == "monthly" and mnth:
        # "the 2nd Tuesday" / "the last Friday" of every Nth month
        while True:
            total = base.year * 12 + base.month - 1 + k * interval
            d = _nth_weekday(total // 12, total % 12 + 1, base.weekday(), mnth)
            if d is not None:
                dt = datetime.combine(d, base.time())
                if dt >= base:
                    yield dt
            k += 1
    if rep == "weekly" and wk:
        mon = base - timedelta(days=base.weekday())
        while True:
            wstart = mon + timedelta(weeks=k * interval)
            for wd in wk:
                dt = wstart + timedelta(days=wd)
                if dt >= base:
                    yield dt
            k += 1
    while True:
        if rep == "daily":
            yield base + timedelta(days=k * interval)
        elif rep == "weekly":
            yield base + timedelta(weeks=k * interval)
        elif rep == "monthly":
            # From the ORIGINAL date each time (31 Jan -> 28 Feb -> 31 Mar).
            yield _shift_months(base, k * interval)
        elif rep == "yearly":
            yield _shift_months(base, 12 * k * interval)
        else:
            return
        k += 1


def rule_of(item: dict) -> tuple:
    """(repeat, interval, weekdays[0=Mon], count, until) with safe defaults."""
    rep = (item.get("repeat") or "none").lower()
    try:
        interval = max(1, min(99, int(item.get("interval") or 1)))
    except (TypeError, ValueError, OverflowError):
        interval = 1
    wk = []
    for x in item.get("weekdays") or []:
        try:
            if 0 <= int(x) <= 6 and int(x) not in wk:
                wk.append(int(x))
        except (TypeError, ValueError, OverflowError):
            pass
    try:
        count = max(0, int(item.get("count") or 0))
    except (TypeError, ValueError, OverflowError):
        count = 0
    return rep, interval, sorted(wk), count, item.get("until") or ""


def month_nth(item: dict) -> int:
    """The additive `monthNth` rule field (monthly only): 1..4 or -1, else 0."""
    try:
        n = int(item.get("monthNth") or 0)
    except (TypeError, ValueError, OverflowError):
        return 0
    return n if n in (1, 2, 3, 4, -1) else 0


def span_days(item: dict) -> int:
    """Whole days an occurrence reaches past its start day (0 = one day)."""
    b, e = _parse(item.get("due")), _parse(item.get("end"))
    if not b or not e or e <= b:
        return 0
    return max(0, (e.date() - b.date()).days)


def occurrences(item: dict, start: date, end: date) -> list[datetime]:
    """Every datetime `item` lands on within [start, end] inclusive.

    A non-repeating item yields at most one. A repeating one is expanded
    lazily and CAPPED. Rules: repeat none|daily|weekly|monthly|yearly, plus
    the additive `interval` (every N), `weekdays` (weekly: [0..6], Monday=0),
    `count` (stop after N occurrences) and `until` (last day, ISO)."""
    base = _parse(item.get("due"))
    if base is None:
        return []
    rep, interval, wk, count, until = rule_of(item)
    if rep not in REPEATS or rep == "none":
        return [base] if start <= base.date() <= end else []
    ex = set(item.get("exdates") or [])
    mnth = month_nth(item) if rep == "monthly" else 0
    k0 = 0
    if not count and base.date() < start:
        # Fast-forward (one step short, so nothing in the window is skipped).
        # Not when counting: the Nth occurrence has to be counted from the start.
        days = (start - base.date()).days
        k0 = max(0, {"daily": days // interval, "weekly": days // (7 * interval),
                     "monthly": days // (31 * interval), "yearly": days // (366 * interval)}[rep] - 1)
    out, n, guard = [], 0, 0
    for cur in _gen(base, rep, interval, wk, k0, mnth):
        guard += 1
        if guard > 20000:
            break
        if count:
            n += 1
            if n > count:
                break
        day = cur.date()
        if day > end or (until and day.isoformat() > until):
            break
        if day >= start and day.isoformat() not in ex:
            out.append(cur)
    return out


def count_before(item: dict, day: date) -> int:
    """How many occurrences the rule generated before `day` (exdates
    included: COUNT counts the rule's instances, RFC 5545 §3.3.10)."""
    base = _parse(item.get("due"))
    if base is None or base.date() >= day:
        return 0
    rep, interval, wk, _count, _until = rule_of(item)
    if rep not in REPEATS or rep == "none":
        return 1
    n = 0
    for cur in _gen(base, rep, interval, wk, 0, month_nth(item) if rep == "monthly" else 0):
        if cur.date() >= day or n > 20000:
            break
        n += 1
    return n


def next_occurrences(item: dict, after: datetime, n: int = 3) -> list[datetime]:
    """The next `n` occurrence starts strictly after `after` (searching up
    to about two years ahead)."""
    out: list[datetime] = []
    a = after.date()
    for span in (40, 800):
        out = [o for o in occurrences(item, a, a + timedelta(days=span)) if o > after]
        if len(out) >= n:
            break
    return out[:n]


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
