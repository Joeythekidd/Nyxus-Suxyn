#!/usr/bin/env python3
"""Zones for ClockApp.qml, plus the one-time alarm migration.

Alarms and timers no longer live here: they are in the Reminders store
(~/.local/state/nyxus/reminders.json) so they fire while the Clock window is
closed. This file keeps the world-clock zone list, and `migrate` moves any
alarms still in clock.json across.

Same ~/.config/nyxus/clock.json. HOME is read at call time.

T-0148 (PRP-0371), the rules of nyxus_safe: a clock.json that can not be READ is
left as it is and every save is refused until it can be; one with DAMAGED content
is set aside as clock.json.corrupt-<date> and the newest good backup takes its
place. Both used to count as empty, and the next save put that in their place.
"""
from __future__ import annotations

import contextlib
import fcntl
import hashlib
import json
import sys
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nyxus_remstore as rs  # noqa: E402
import nyxus_safe as _safe  # noqa: E402

DEFAULT_ZONES = ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]


def conf_path() -> Path:
    return Path.home() / ".config/nyxus/clock.json"


def _number(v) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


# what each entry has to be; anything else in its place can not be used
KINDS = {"zones": list, "alarms": list, "alarms_legacy": list, "labels": dict, "presets": list, "focus": dict,
         "focusLog": dict, "focusSessions": dict, "focusRun": (dict, type(None)), "page": str, "compare": (int, float)}
# and what stands in it (the old alarms are looked at when they are moved, see _migrate)
INSIDE = {"zones": lambda v: isinstance(v, str), "labels": lambda v: isinstance(v, str), "presets": lambda v: isinstance(v, dict),
          "focusLog": _number, "focusSessions": lambda v: isinstance(v, list) and all(isinstance(x, dict) for x in v)}


def _plain(v) -> bool:
    """No NaN and no 1e999: the window can not read an answer with one in it."""
    try:
        json.dumps(v, allow_nan=False)
        return True
    except ValueError:
        return False


def _usable(data: dict) -> tuple[dict, bool]:
    """-> (what can be used of it, True when something had to be left out)."""
    out, odd = {}, False
    for k, v in data.items():
        good = INSIDE.get(k, lambda v: True)
        if k not in KINDS:
            out[k] = v                      # not ours: it stays in the file as it is
        elif not isinstance(v, KINDS[k]) or (k not in INSIDE and k not in ("alarms", "alarms_legacy") and not _plain(v)):
            odd = True
        elif k in INSIDE:
            out[k] = {i: x for i, x in v.items() if good(x) and _plain(x)} if isinstance(v, dict) else [x for x in v if good(x) and _plain(x)]
            odd = odd or len(out[k]) != len(v)
        else:
            out[k] = v
    return out, odd


@contextlib.contextmanager
def _locked():
    """One helper at a time reads, sets aside or writes clock.json: the window, the widget and the migration each start their own."""
    fh = None
    try:
        conf_path().parent.mkdir(parents=True, exist_ok=True)
        fh = open(conf_path().with_name(".clock.lock"), "w")
        fcntl.flock(fh, fcntl.LOCK_EX)
    except OSError:
        pass                    # a folder nothing can be written to: then no save gets through either
    try:
        yield
    finally:
        if fh:
            fh.close()


def _whole():
    """The object in clock.json, None when there is no file. OSError: it can not be read. ValueError: it is damaged."""
    raw = _safe.read_bytes(conf_path())
    if raw is None:
        return None
    data = _safe.parse_json(raw)
    if not isinstance(data, dict):
        raise ValueError("no object")
    return data


def _peek() -> dict:
    """For showing only (the widget's times): what is in the file, {} when that can not be told. Changes nothing,
    and nothing that came from here may be saved."""
    try:
        data = _whole() or {}
    except (OSError, ValueError):
        return {}
    return _usable(data)[0]


def _open(change=None, held=None) -> tuple[dict, str]:
    """Under _locked(): -> (what is in the file, "" or the sentence that says why nothing may be saved to it now).

    `change(data)` is what to save on top of it. `held` is what a window has that knew what is in the file: newer than any
    backup, should the file turn out damaged. A damaged file stays where it is until everything that belongs in its place
    goes there in one step (rs.look), so a stop half way never leaves an older one that looks good."""
    conf = conf_path()
    found = rs.look(conf, lambda d: isinstance(d, dict))
    whole = _not_again(found.data or {}) if found.owed else found.data or {}
    data, odd = _usable(whole)
    if found.why:
        return data, _safe._unread_text(conf, found.why)
    if found.owed:                          # odd entries of the backup go along; a copy of them is kept right after
        new = change(data) if change else dict(data, **(held or {}))
        err = rs.write(conf, dict(whole, **{k: v for k, v in new.items() if k not in data or v != data[k]}), keep_bak=False, indent=2)
        if err:
            what = f"its backup {found.backup.name} could not be put back" if found.backup else "nothing could be saved in its place"
            return data, f"{conf.name} was damaged and set aside, and {what}: {err}"
        data, change = _usable(new)[0], None
    if odd:                                 # the next save drops them, so a copy of the whole file stays
        _safe.keep_copy(conf)
        if _safe.unreadable(conf):
            return data, _safe.unreadable(conf)
    if not change:
        return data, ""
    new = change(data)
    err = rs.write(conf, new, indent=2)
    return (data, err) if err else (new, "")


def _not_again(data: dict) -> dict:
    """The backup that is put back may be the one from before the alarm migration. Its alarms were moved to the
    Reminders store then; moved again, the ones deleted since would ring. They stay in the file as moved ones."""
    try:
        first = _safe.parse_json(conf_path().with_name(conf_path().name + "." + rs.BACKUP_TAG).read_bytes())
    except (OSError, ValueError):
        return data
    if data != first or not isinstance(data.get("alarms"), list) or not data["alarms"]:
        return data
    old = data.get("alarms_legacy")
    return dict(data, alarms=[], alarms_legacy=(old if isinstance(old, list) else []) + data["alarms"],
                migrated_apps23="restored " + datetime.now().isoformat(timespec="seconds"))


def _shape(raw: dict) -> dict:
    out = {"zones": raw.get("zones") or DEFAULT_ZONES, "alarms": [a for a in raw.get("alarms") or [] if _plain(a)]}
    # Phase 10 Clock: the window's own extras ride the same file (save() merges, so nothing else is lost)
    for k in ("labels", "presets", "focus", "focusLog", "focusSessions", "focusRun", "page", "compare"):
        if k in raw:
            out[k] = raw[k]
    return out


def load(held: dict | None = None) -> dict:
    """For the window. `unread` (a sentence) means: this is not what is in the file, do not take it for that.
    `held`: see _open()."""
    with _locked():
        raw, unread = _open(held=held)
        out = _shape(raw)
    if unread:
        out["unread"] = unread
    out["notices"] = _safe.pending_notices([conf_path()])
    return out


def _changed(cur: dict, base: dict, new: dict) -> dict:
    """The window never got to read the file: it started from `base` and now holds `new`. Only what was changed in
    between goes into the file, on top of what is there."""
    out = {}
    for k, v in new.items():
        was = base.get(k)
        if v == was:
            continue
        have = cur.get(k)
        if k in ("zones", "presets") and isinstance(was, list):
            have = have or (was if k == "zones" else [])
            out[k] = [x for x in have if x in v or x not in was] + [x for x in v if x not in was and x not in have]
        elif isinstance(v, dict) and isinstance(was, dict) and k != "focusRun":
            have = dict(have or {})
            for i in {**was, **v}:
                if i not in v:
                    have.pop(i, None)
                elif v[i] != was.get(i):
                    have[i] = _more(k, have.get(i), was.get(i), v[i])
            out[k] = have
        else:
            out[k] = v
    return out


def _more(key: str, have, was, now):
    """One day of the focus log: the minutes and sessions since are added to that day's."""
    if key == "focusLog" and isinstance(have, (int, float)) and isinstance(now, (int, float)):
        return have + now - (was if isinstance(was, (int, float)) else 0)
    if key == "focusSessions" and isinstance(have, list) and isinstance(now, list):
        return have + [x for x in now if x not in have and x not in (was or [])]
    return now


def save(data: dict) -> str:
    """Merge into the file: keys not in `data` (alarms_legacy, migration
    stamp) are preserved, so the Clock window saving its zone list can never
    erase the migration record. `base` in it: see _changed().
    -> "" or the sentence that says why nothing was saved."""
    data = dict(data)
    base = data.pop("base", None)
    with _locked():
        return _open(lambda cur: dict(cur, **(_changed(cur, base, data) if isinstance(base, dict) else data)))[1]


def cmd_times(zones: list[str]) -> None:
    """World-clock data. ClockApp.qml calls it only while the Clock window is
    open: once on open / zone change, then every 10 minutes to catch a DST
    change. The window derives the ticking HH:MM from `utc` itself, so this is
    not polled while the window is closed (it used to run every 30 s forever).

    QML has no timezone database (the JS `Intl` object is not available in the
    Quickshell engine), which is why the zone OFFSETS come from here."""
    from datetime import datetime
    from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

    here = datetime.now().astimezone()
    out = []
    for z in zones:
        try:
            tz = ZoneInfo(z)
        except (ZoneInfoNotFoundError, Exception):
            continue
        now = datetime.now(tz)
        off = now.utcoffset() - here.utcoffset()
        mins = int(off.total_seconds() // 60) if off else 0
        h = now.hour
        if 9 <= h < 18:
            band = "day"
        elif 6 <= h < 9:
            band = "dawn"
        elif 18 <= h < 22:
            band = "dusk"
        else:
            band = "night"
        city = z.split("/")[-1].replace("_", " ")
        out.append({
            "zone": z, "city": city, "time": now.strftime("%H:%M"),
            "date": now.strftime("%a %-d %b"), "offset": mins, "band": band,
            "utc": int(now.utcoffset().total_seconds() // 60),
            "abbr": now.tzname() or "",       # EST, JST ... (the Clock widget names the zone with it)
        })
    json.dump({"ok": True, "times": out, "local": here.strftime("%H:%M:%S"),
               "local_abbr": here.tzname() or ""}, sys.stdout)


def cmd_zones() -> None:
    """Every IANA zone this machine knows, for the Clock window's "Add a city" suggestions (Phase 10).
    One call per window open; the window filters in QML. City = the last path part, region = the first."""
    from zoneinfo import ZoneInfo, available_timezones

    out = []
    for z in sorted(available_timezones()):
        if "/" not in z or z.startswith(("Etc/", "SystemV/", "posix/", "right/")):
            continue
        try:
            off = datetime.now(ZoneInfo(z)).utcoffset()
        except Exception:
            continue
        parts = z.split("/")
        out.append({"zone": z, "city": parts[-1].replace("_", " "), "region": parts[0].replace("_", " "),
                    "utc": int(off.total_seconds() // 60) if off else 0})
    out.append({"zone": "UTC", "city": "UTC", "region": "Coordinated Universal Time", "utc": 0})
    json.dump({"ok": True, "zones": out}, sys.stdout)


_WHERE_ALIAS = {
    "est": "America/New_York", "edt": "America/New_York", "eastern": "America/New_York", "pst": "America/Los_Angeles",
    "pdt": "America/Los_Angeles", "pacific": "America/Los_Angeles", "cst": "America/Chicago", "cdt": "America/Chicago",
    "central": "America/Chicago", "mst": "America/Denver", "mdt": "America/Denver", "mountain": "America/Denver",
    "gmt": "Europe/London", "bst": "Europe/London", "utc": "UTC", "cet": "Europe/Paris", "cest": "Europe/Paris",
    "ist": "Asia/Kolkata", "jst": "Asia/Tokyo", "kst": "Asia/Seoul", "aest": "Australia/Sydney", "aedt": "Australia/Sydney",
    "nyc": "America/New_York", "new york": "America/New_York", "la": "America/Los_Angeles", "sf": "America/Los_Angeles",
    "san francisco": "America/Los_Angeles", "chicago": "America/Chicago", "seattle": "America/Los_Angeles",
    "texas": "America/Chicago", "california": "America/Los_Angeles", "florida": "America/New_York", "hawaii": "Pacific/Honolulu",
    "india": "Asia/Kolkata", "japan": "Asia/Tokyo", "china": "Asia/Shanghai", "beijing": "Asia/Shanghai", "korea": "Asia/Seoul",
    "uk": "Europe/London", "england": "Europe/London", "britain": "Europe/London", "germany": "Europe/Berlin",
    "france": "Europe/Paris", "italy": "Europe/Rome", "spain": "Europe/Madrid", "russia": "Europe/Moscow",
    "greece": "Europe/Athens", "turkey": "Europe/Istanbul", "egypt": "Africa/Cairo", "australia": "Australia/Sydney",
    "new zealand": "Pacific/Auckland", "brazil": "America/Sao_Paulo", "mexico": "America/Mexico_City",
    "canada": "America/Toronto", "uae": "Asia/Dubai", "singapore": "Asia/Singapore", "hong kong": "Asia/Hong_Kong",
    "thailand": "Asia/Bangkok", "vietnam": "Asia/Ho_Chi_Minh", "philippines": "Asia/Manila", "israel": "Asia/Jerusalem",
    "south africa": "Africa/Johannesburg", "argentina": "America/Argentina/Buenos_Aires", "ireland": "Europe/Dublin",
    "portugal": "Europe/Lisbon", "sweden": "Europe/Stockholm", "norway": "Europe/Oslo", "poland": "Europe/Warsaw",
    "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "bangalore": "Asia/Kolkata", "kyiv": "Europe/Kyiv", "washington": "America/New_York",
    "dc": "America/New_York", "boston": "America/New_York", "miami": "America/New_York", "atlanta": "America/New_York",
    "dallas": "America/Chicago", "houston": "America/Chicago", "vegas": "America/Los_Angeles", "las vegas": "America/Los_Angeles",
    "netherlands": "Europe/Amsterdam", "switzerland": "Europe/Zurich", "pakistan": "Asia/Karachi",
}


def cmd_where(place: str) -> None:
    """"time in Tokyo" for the Start search: one place name -> that zone's time now. Offline (tz database)."""
    from datetime import datetime
    from zoneinfo import ZoneInfo, available_timezones

    q = " ".join(place.lower().replace("_", " ").split())
    zone = _WHERE_ALIAS.get(q)
    if not zone and q:
        zones = [z for z in available_timezones()
                 if "/" in z and not z.startswith(("Etc/", "SystemV/", "posix/", "right/"))]
        key = lambda z: z.split("/")[-1].replace("_", " ").lower()
        for test in (lambda z: key(z) == q, lambda z: key(z).startswith(q), lambda z: q in key(z)):
            hits = sorted((z for z in zones if test(z)), key=lambda z: (len(key(z)), z))
            if hits and len(q) >= 3:
                zone = hits[0]
                break
        if not zone and q == "utc":
            zone = "UTC"
    if not zone:
        json.dump({"ok": False, "place": place}, sys.stdout)
        return
    now = datetime.now(ZoneInfo(zone))
    here = datetime.now().astimezone()
    diff = int((now.utcoffset() - here.utcoffset()).total_seconds() // 60)
    city = zone.split("/")[-1].replace("_", " ")
    json.dump({"ok": True, "place": place, "zone": zone, "city": city, "abbr": now.tzname() or "",
               "h": now.hour, "m": now.minute, "date": now.strftime("%a %-d %b"),
               "day": (now.date() - here.date()).days, "diff": diff,
               "utc": int(now.utcoffset().total_seconds() // 60)}, sys.stdout)


# ── alarm migration ───────────────────────────────────────────────────

def _alarm_days(a: dict) -> list[int]:
    out = []
    for d in a.get("days") or []:
        try:
            d = int(d)
        except (TypeError, ValueError, OverflowError):
            continue
        if 0 <= d <= 6 and d not in out:
            out.append(d)
    return sorted(out)


def alarm_id(a: dict, n: int = 0) -> str:
    """Deterministic, so a second run recognises what the first one made."""
    key = "%s:%s:%s:%s:%d" % (a.get("h"), a.get("m"),
                              a.get("label") or "", _alarm_days(a), n)
    return "alarm-" + hashlib.sha1(key.encode("utf-8", "surrogatepass")).hexdigest()[:12]


def next_fire(h: int, m: int, days: list[int], now: datetime) -> datetime:
    """First local h:m strictly after `now` on one of `days` (Mon=0), any day
    when `days` is empty."""
    for i in range(0, 9):
        cand = (now + timedelta(days=i)).replace(hour=h, minute=m, second=0, microsecond=0)
        if cand <= now:
            continue
        if days and cand.weekday() not in days:
            continue
        return cand
    return (now + timedelta(days=1)).replace(hour=h, minute=m, second=0, microsecond=0)


def _alarm_kind(a) -> str:
    """"good", "part" (it can be used, but something in it can not) or "bad": nobody can tell when it should ring."""
    try:
        if not isinstance(a, dict) or not isinstance(a.get("days") or [], list) or not (0 <= int(a["h"]) <= 23 and 0 <= int(a["m"]) <= 59):
            return "bad"
    except (KeyError, TypeError, ValueError, OverflowError):
        return "bad"
    days = a.get("days") or []
    if days and not _alarm_days(a):
        return "bad"
    whole = all(isinstance(d, (int, str)) and str(d) in list("0123456") for d in days)
    return "good" if whole and isinstance(a.get("label") or "", str) else "part"


def alarm_to_item(a: dict, n: int, now: datetime):
    try:
        h, m = int(a["h"]), int(a["m"])
    except (KeyError, TypeError, ValueError, OverflowError):
        return None
    if not (0 <= h <= 23 and 0 <= m <= 59):
        return None
    days = _alarm_days(a)
    when = next_fire(h, m, days, now)
    return {
        "id": alarm_id(a, n),
        "ts": int(when.timestamp() * 1000),
        "text": str(a.get("label") or "Alarm"),
        "done": a.get("on") is False,        # a switched-off alarm stays, disabled
        "kind": "alarm",
        # "no days" meant every day in clock.json; a day set is weekly-by-day.
        "recur": "weekly" if days else "daily",
        "lastFired": 0,
        "days": days,
        "sound": "",
        "snoozeTs": 0,
        "created": int(now.timestamp() * 1000),
        "ref": "",
    }


def migrate(dry: bool = False, now: datetime | None = None) -> dict:
    """Move clock.json alarms into the Reminders store. Idempotent.

    Backups (kept, never overwritten): clock.json.bak-apps23 and
    reminders.json.bak-apps23, taken before the first write. clock.json keeps
    its zones, gets `alarms: []`, the originals under `alarms_legacy`, and a
    `migrated_apps23` stamp. Deleting nothing: the legacy list stays."""
    now = now or datetime.now()
    with _locked():
        return _migrate(dry, now)


def _migrate(dry: bool, now: datetime) -> dict:
    raw, unread = (_peek(), _safe.unreadable(conf_path())) if dry else _open()
    if unread:
        raise ValueError(unread)
    kinds = [(a, _alarm_kind(a)) for a in raw.get("alarms") or []]
    alarms = [a for a, kind in kinds if kind != "bad"]
    res = {"ok": True, "migrated": 0, "skipped": 0, "backups": [], "dry": dry}
    if not kinds:
        return res
    if any(kind != "good" for _, kind in kinds) and not dry:
        kept = _safe.keep_copy(conf_path())
        if _safe.unreadable(conf_path()):
            raise ValueError(kept)
        bad = len(kinds) - len(alarms)
        res["note"] = (f"{bad} of your old alarms could not be used and {'was' if bad == 1 else 'were'} not moved. " if bad else "") + kept
    with rs.locked():
        items = rs.load()
        have = {i.get("id") for i in items if isinstance(i, dict)}
        seen: dict[str, int] = {}
        added = []
        for a in alarms:
            base = alarm_id(a, 0)
            n = seen.get(base, 0)
            seen[base] = n + 1
            it = alarm_to_item(a, n, now)
            if it is None or it["id"] in have:
                res["skipped"] += 1
                continue
            added.append(it)
            have.add(it["id"])
        res["migrated"] = len(added)
        if dry:
            return res
        for p in (rs.store_path(), conf_path()):
            b = rs.backup_once(p)
            if b:
                res["backups"].append(str(b))
        if added:
            rs.save(items + added)
        legacy = raw.get("alarms_legacy")
        legacy = legacy if isinstance(legacy, list) else []
        for a in raw["alarms"]:
            if a not in legacy:
                legacy.append(a)
        raw["alarms_legacy"] = legacy
        raw["alarms"] = []
        raw["migrated_apps23"] = now.isoformat(timespec="seconds")
        err = rs.write(conf_path(), raw, indent=2)
        if err:                 # the alarms are in both now; the next run knows them by their ids
            raise OSError(err)
    return res


def _answer(err: str) -> None:
    json.dump({"ok": False, "error": err} if err else {"ok": True}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "load"
    if op == "load":
        json.dump(load(json.loads(sys.argv[2]) if len(sys.argv) > 2 else None), sys.stdout)
    elif op == "save" and len(sys.argv) > 2:
        _answer(save(json.loads(sys.argv[2])))
    elif op == "save":
        _answer(save(json.loads(sys.stdin.read())))
    elif op == "ack-notices":
        _answer(_safe.ack_notices(sys.argv[2:]))
    elif op == "times":
        cmd_times(sys.argv[2:] or _shape(_peek())["zones"])
    elif op == "zones":
        cmd_zones()
    elif op == "where" and len(sys.argv) > 2:
        cmd_where(" ".join(sys.argv[2:]))
    elif op == "migrate":
        try:
            json.dump(migrate(dry="--dry-run" in sys.argv[2:]), sys.stdout)
        except (OSError, ValueError) as e:      # reminders.json or clock.json can not be read or written: touch nothing
            json.dump({"ok": False, "error": str(e), "migrated": 0}, sys.stdout)
    else:
        json.dump(load(), sys.stdout)
