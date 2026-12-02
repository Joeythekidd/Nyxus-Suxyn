#!/usr/bin/env python3
"""Zones for ClockApp.qml, plus the one-time alarm migration.

Alarms and timers no longer live here: they are in the Reminders store
(~/.local/state/nyxus/reminders.json) so they fire while the Clock window is
closed. This file keeps the world-clock zone list, and `migrate` moves any
alarms still in clock.json across.

Same ~/.config/nyxus/clock.json. HOME is read at call time.
"""
from __future__ import annotations

import hashlib
import json
import sys
from datetime import datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import nyxus_remstore as rs  # noqa: E402

DEFAULT_ZONES = ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]


def conf_path() -> Path:
    return Path.home() / ".config/nyxus/clock.json"


def _read_raw() -> dict:
    try:
        raw = json.loads(conf_path().read_text())
    except (OSError, json.JSONDecodeError, TypeError, ValueError):
        return {}
    return raw if isinstance(raw, dict) else {}


def load() -> dict:
    raw = _read_raw()
    zones = raw.get("zones")
    if not isinstance(zones, list) or not zones:
        zones = list(DEFAULT_ZONES)
    alarms = raw.get("alarms")
    if not isinstance(alarms, list):
        alarms = []
    out = {"zones": [str(z) for z in zones], "alarms": alarms}
    # Phase 10 Clock: the window's own extras ride the same file (save() merges, so nothing else is lost)
    for k in ("labels", "presets", "focus", "focusLog", "focusRun", "page", "compare"):
        if k in raw:
            out[k] = raw[k]
    return out


def save(data: dict) -> None:
    """Merge into the file: keys not in `data` (alarms_legacy, migration
    stamp) are preserved, so the Clock window saving its zone list can never
    erase the migration record."""
    cur = _read_raw()
    cur.update(data)
    conf = conf_path()
    conf.parent.mkdir(parents=True, exist_ok=True)
    tmp = conf.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(cur, indent=2) + "\n")
    tmp.replace(conf)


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
        except (TypeError, ValueError):
            continue
        if 0 <= d <= 6 and d not in out:
            out.append(d)
    return sorted(out)


def alarm_id(a: dict, n: int = 0) -> str:
    """Deterministic, so a second run recognises what the first one made."""
    key = "%s:%s:%s:%s:%d" % (a.get("h"), a.get("m"),
                              a.get("label") or "", _alarm_days(a), n)
    return "alarm-" + hashlib.sha1(key.encode("utf-8")).hexdigest()[:12]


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


def alarm_to_item(a: dict, n: int, now: datetime):
    try:
        h, m = int(a["h"]), int(a["m"])
    except (KeyError, TypeError, ValueError):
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
    raw = _read_raw()
    alarms = [a for a in (raw.get("alarms") or []) if isinstance(a, dict)]
    res = {"ok": True, "migrated": 0, "skipped": 0, "backups": [], "dry": dry}
    if not alarms:
        return res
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
        for a in alarms:
            if a not in legacy:
                legacy.append(a)
        raw["alarms_legacy"] = legacy
        raw["alarms"] = []
        raw["migrated_apps23"] = now.isoformat(timespec="seconds")
        conf = conf_path()
        conf.parent.mkdir(parents=True, exist_ok=True)
        tmp = conf.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(raw, indent=2) + "\n")
        tmp.replace(conf)
    return res


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "load"
    if op == "load":
        json.dump(load(), sys.stdout)
    elif op == "save" and len(sys.argv) > 2:
        save(json.loads(sys.argv[2]))
        json.dump({"ok": True}, sys.stdout)
    elif op == "save":
        save(json.loads(sys.stdin.read()))
        json.dump({"ok": True}, sys.stdout)
    elif op == "times":
        data = load()
        extra = sys.argv[2:]
        cmd_times(extra or data.get("zones") or DEFAULT_ZONES)
    elif op == "zones":
        cmd_zones()
    elif op == "where" and len(sys.argv) > 2:
        cmd_where(" ".join(sys.argv[2:]))
    elif op == "migrate":
        try:
            json.dump(migrate(dry="--dry-run" in sys.argv[2:]), sys.stdout)
        except ValueError as e:      # unreadable reminders.json: touch nothing
            json.dump({"ok": False, "error": str(e), "migrated": 0}, sys.stdout)
    else:
        json.dump(load(), sys.stdout)
