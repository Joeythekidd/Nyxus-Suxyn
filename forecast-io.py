#!/usr/bin/env python3
"""forecast-io.py: the one fetcher behind the desktop weather widget.

Writes ~/.cache/nyxus/forecast.json (atomic). The widget only READS that file.

Sources, both free, no account, no key:
  * Open-Meteo forecast API   now, 24 hours, 10 days, sunrise/sunset, wind, UV
  * US National Weather Service api.weather.gov   official alerts for the point
What leaves the machine: latitude and longitude rounded to 2 decimals (about
1 km) and the unit choice. Nothing else: no name, no account, no device id.
(Any web request also shows the server the public IP address; today's wttr.in
fetch does the same and additionally sends the configured place name.)

Location and units come from the file the Weather app already owns,
~/.config/nyxus/weather.json (lat, lon, name, units). Nothing is guessed from
the IP address. No place set -> the cache says so and the widget shows
"Pick a place in Weather".

  forecast-io.py update                fetch and rewrite the cache
  forecast-io.py update --if-stale 30  only when the cache is older than 30 min
  forecast-io.py update --no-alerts    skip the NWS call (Settings: weather alerts off)
  forecast-io.py pack OM.json NWS.json [--alert-from US.json] [--place NAME] [--out FILE]
                                       build the cache from saved responses
                                       (tests and mockups; no network)
Standard library only.
"""
from __future__ import annotations

import json
import os
import sys
import tempfile
import time
import urllib.request
from datetime import datetime
from pathlib import Path

CONF = Path.home() / ".config/nyxus/weather.json"
CACHE = Path.home() / ".cache/nyxus/forecast.json"
UA = "nyxus-weather/1.0"

# WMO weather code -> (kind, words). `kind` is the icon family the widget draws.
WMO = {
    0: ("clear", "Clear"), 1: ("clear", "Mostly clear"), 2: ("partly", "Partly cloudy"),
    3: ("clouds", "Overcast"), 45: ("fog", "Fog"), 48: ("fog", "Freezing fog"),
    51: ("drizzle", "Light drizzle"), 53: ("drizzle", "Drizzle"), 55: ("drizzle", "Heavy drizzle"),
    56: ("sleet", "Freezing drizzle"), 57: ("sleet", "Freezing drizzle"),
    61: ("rain", "Light rain"), 63: ("rain", "Rain"), 65: ("heavyrain", "Heavy rain"),
    66: ("sleet", "Freezing rain"), 67: ("sleet", "Freezing rain"),
    71: ("snow", "Light snow"), 73: ("snow", "Snow"), 75: ("snow", "Heavy snow"),
    77: ("snow", "Snow grains"), 80: ("rain", "Showers"), 81: ("rain", "Showers"),
    82: ("heavyrain", "Heavy showers"), 85: ("snow", "Snow showers"), 86: ("snow", "Heavy snow showers"),
    95: ("storm", "Thunderstorm"), 96: ("storm", "Thunderstorm, hail"), 99: ("storm", "Thunderstorm, hail"),
}
COMPASS = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]


def _get(url: str, timeout: int = 12, accept: str = "application/json") -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": accept})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def _conf() -> dict:
    try:
        c = json.loads(CONF.read_text())
    except (OSError, json.JSONDecodeError):
        return {}
    if not isinstance(c, dict):
        return {}
    pl = c.get("places") or []
    if c.get("lat") is None and pl and isinstance(pl[0], dict) and pl[0].get("lat") is not None:
        c.update({"lat": pl[0]["lat"], "lon": pl[0].get("lon"), "name": pl[0].get("name", "")})
    return c


def _mins(iso: str) -> int:
    """'2026-11-27T07:40' -> minutes since local midnight (-1 when missing)."""
    try:
        return int(iso[11:13]) * 60 + int(iso[14:16])
    except (ValueError, IndexError, TypeError):
        return -1


def _n(v, nd=0):
    if v is None:
        return None
    return round(float(v), nd) if nd else int(round(float(v)))


def _level(event: str, severity: str) -> str:
    """One of warning | watch | advisory | statement, from the NWS product name."""
    e = (event or "").lower()
    if "warning" in e:
        return "warning"
    if "watch" in e:
        return "watch"
    if "advisory" in e:
        return "advisory"
    return "warning" if severity in ("Extreme", "Severe") else "statement"


def _epoch(iso: str | None) -> int:
    if not iso:
        return 0
    try:
        return int(datetime.fromisoformat(iso).timestamp())
    except ValueError:
        return 0


def _first_sentence(text: str | None, limit: int = 150) -> str:
    t = " ".join((text or "").split())
    for stop in (". ", "! "):
        i = t.find(stop)
        if 0 < i < limit:
            return t[: i + 1]
    return t[:limit].rstrip()


def pack_alerts(nws: dict | None) -> list[dict]:
    out = []
    for f in (nws or {}).get("features") or []:
        p = f.get("properties") or {}
        if p.get("status") not in (None, "Actual") or p.get("messageType") == "Cancel":
            continue
        ends = _epoch(p.get("ends")) or _epoch(p.get("expires"))
        if ends and ends < time.time():
            continue
        out.append({
            "event": p.get("event") or "Weather alert",
            "severity": p.get("severity") or "",
            "level": _level(p.get("event") or "", p.get("severity") or ""),
            "onset": _epoch(p.get("onset") or p.get("effective")),
            "ends": ends,
            "sender": p.get("senderName") or "National Weather Service",
            "headline": " ".join((p.get("headline") or "").split()),
            "instruction": _first_sentence(p.get("instruction")),
        })
    order = {"warning": 0, "watch": 1, "advisory": 2, "statement": 3}
    out.sort(key=lambda a: (order.get(a["level"], 9), a["ends"] or 0))
    return out


def pack(om: dict, nws: dict | None, place: str, alerts_ok: bool) -> dict:
    cur = om.get("current") or {}
    cu = om.get("current_units") or {}
    code = int(cur.get("weather_code") or 0)
    kind, words = WMO.get(code, ("clouds", "Cloudy"))
    wdir = cur.get("wind_direction_10m")
    hourly = om.get("hourly") or {}
    hours = []
    ht = hourly.get("time") or []
    for i in range(min(24, len(ht))):
        hc = int((hourly.get("weather_code") or [0] * 24)[i] or 0)
        hours.append({
            "h": int(ht[i][11:13]),
            "temp": _n((hourly.get("temperature_2m") or [None] * 24)[i]),
            "kind": WMO.get(hc, ("clouds", ""))[0],
            "pop": _n((hourly.get("precipitation_probability") or [None] * 24)[i]),
            "day": bool((hourly.get("is_day") or [1] * 24)[i]),
        })
    daily = om.get("daily") or {}
    days = []
    dt = daily.get("time") or []

    def col(name):
        return daily.get(name) or [None] * len(dt)

    for i in range(min(10, len(dt))):
        dc = int(col("weather_code")[i] or 0)
        dk, dw = WMO.get(dc, ("clouds", "Cloudy"))
        days.append({
            "date": dt[i], "kind": dk, "text": dw,
            "hi": _n(col("temperature_2m_max")[i]), "lo": _n(col("temperature_2m_min")[i]),
            "pop": _n(col("precipitation_probability_max")[i]),
            "precip": _n(col("precipitation_sum")[i], 2), "snow": _n(col("snowfall_sum")[i], 1),
            "sunrise": _mins(col("sunrise")[i]), "sunset": _mins(col("sunset")[i]),
            "wind": _n(col("wind_speed_10m_max")[i]), "gust": _n(col("wind_gusts_10m_max")[i]),
            "uv": _n(col("uv_index_max")[i]),
        })
    wunit = {"mp/h": "mph"}.get(cu.get("wind_speed_10m", "km/h"), cu.get("wind_speed_10m", "km/h"))
    return {
        "v": 1, "ok": True, "at": int(time.time()), "place": place,
        "units": {"temp": "F" if "F" in cu.get("temperature_2m", "") else "C", "wind": wunit},
        "now": {
            "temp": _n(cur.get("temperature_2m")), "feels": _n(cur.get("apparent_temperature")),
            "kind": kind, "text": words, "day": bool(cur.get("is_day", 1)),
            "wind": _n(cur.get("wind_speed_10m")), "gust": _n(cur.get("wind_gusts_10m")),
            "dir": COMPASS[int((float(wdir) % 360) / 22.5 + 0.5) % 16] if wdir is not None else "",
            "humidity": _n(cur.get("relative_humidity_2m")), "uv": _n(cur.get("uv_index")),
        },
        "hours": hours, "days": days,
        "alerts": pack_alerts(nws), "alertsOk": alerts_ok,
        "source": "Open-Meteo forecast; alerts from the US National Weather Service",
    }


def write_cache(packed: dict, out: Path = CACHE) -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".forecast.", dir=str(out.parent))
    with os.fdopen(fd, "w") as f:
        json.dump(packed, f)
    os.replace(tmp, out)          # atomic: the widget never reads half a file


def cmd_update(if_stale_min: int | None, alerts: bool = True) -> int:
    if if_stale_min is not None and CACHE.exists():
        if time.time() - CACHE.stat().st_mtime < if_stale_min * 60:
            return 0
    c = _conf()
    if c.get("lat") is None or c.get("lon") is None:
        write_cache({"v": 1, "ok": False, "empty": True, "at": int(time.time())})
        return 0
    lat, lon = round(float(c["lat"]), 2), round(float(c["lon"]), 2)
    imperial = c.get("units", "imperial") == "imperial"
    url = (
        "https://api.open-meteo.com/v1/forecast"
        f"?latitude={lat}&longitude={lon}"
        "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,"
        "wind_direction_10m,wind_gusts_10m,relative_humidity_2m,uv_index,is_day"
        "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
        "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,"
        "uv_index_max,precipitation_sum,snowfall_sum,precipitation_probability_max,"
        "wind_speed_10m_max,wind_gusts_10m_max"
        "&timezone=auto&forecast_days=10&forecast_hours=24"
    )
    if imperial:
        url += "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch"
    try:
        om = _get(url)
    except Exception:
        return 1                     # keep the old cache: serve stale, never blank
    nws, ok = None, True
    if alerts:
        try:
            nws = _get(f"https://api.weather.gov/alerts/active?point={lat},{lon}",
                       timeout=10, accept="application/geo+json")
        except Exception:
            ok = False               # outside the US, or the service is down
    write_cache(pack(om, nws, c.get("name", ""), ok))
    return 0


def cmd_pack(argv: list[str]) -> int:
    om = json.loads(Path(argv[0]).read_text())
    nws = json.loads(Path(argv[1]).read_text()) if argv[1] != "-" else None
    place, out, alert_from = "", CACHE, None
    i = 2
    while i < len(argv):
        if argv[i] == "--place":
            place = argv[i + 1]; i += 2
        elif argv[i] == "--out":
            out = Path(argv[i + 1]); i += 2
        elif argv[i] == "--alert-from":
            alert_from = argv[i + 1]; i += 2
        else:
            i += 1
    packed = pack(om, nws, place, True)
    if alert_from:                    # mockups: borrow real alerts' wording, labelled as a sample
        a = pack_alerts(json.loads(Path(alert_from).read_text()))
        seen, pick = set(), []
        for x in a:
            if x["event"] not in seen:
                seen.add(x["event"]); pick.append(x)
        packed["alerts"] = pick[:2]
    write_cache(packed, out)
    return 0


def main() -> int:
    a = sys.argv[1:]
    if not a or a[0] == "update":
        stale = None
        if "--if-stale" in a:
            stale = int(a[a.index("--if-stale") + 1])
        return cmd_update(stale, "--no-alerts" not in a)
    if a[0] == "pack":
        return cmd_pack(a[1:])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
