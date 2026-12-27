#!/usr/bin/env python3
"""Open-Meteo fetch + cache for Weather.qml. Same files as GTK nyxus_weather.py."""
from __future__ import annotations

import json
import os
import time
import sys
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path

import nyxus_safe as _safe

CONF = Path.home() / ".config/nyxus/weather.json"
CACHE = Path.home() / ".cache/nyxus/weather-cache.json"
UA = "nyxus-weather/1.0"

WMO = {
    0: "Clear", 1: "Mostly clear", 2: "Partly cloudy", 3: "Overcast",
    45: "Fog", 48: "Rime fog",
    51: "Light drizzle", 53: "Drizzle", 55: "Heavy drizzle",
    61: "Light rain", 63: "Rain", 65: "Heavy rain",
    66: "Freezing rain", 67: "Freezing rain",
    71: "Light snow", 73: "Snow", 75: "Heavy snow", 77: "Snow grains",
    80: "Showers", 81: "Showers", 82: "Violent showers",
    85: "Snow showers", 86: "Snow showers",
    95: "Thunderstorm", 96: "Thunderstorm, hail", 99: "Thunderstorm, hail",
}


def _fetch(url: str, timeout: int = 12, accept: str = "application/json") -> str:
    """One GET, as text. Test seam (the sealed UI fence has no network): NYXUS_WX_FIXTURES=<dir> answers
    from <dir>/<sha1(url)[:12]>.json; NYXUS_WX_RECORD=<dir> also saves each live answer there."""
    import hashlib
    fx = os.environ.get("NYXUS_WX_FIXTURES", "")
    key = hashlib.sha1(url.encode()).hexdigest()[:12] + ".json"
    if fx:
        f = Path(fx) / key
        if f.exists():
            return f.read_text()
        raise OSError("no fixture for " + url)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": accept})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        text = r.read().decode()
    rec = os.environ.get("NYXUS_WX_RECORD", "")
    if rec:
        Path(rec).mkdir(parents=True, exist_ok=True)
        (Path(rec) / key).write_text(text)
    return text


def _pt(v) -> float:
    """Half a coordinate as it may leave this machine: two decimals, about a kilometre, which is finer than the
    forecast's own grid. The app tells the user "Each place is sent as a rounded point"; every request keeps that."""
    return round(float(v), 2)


def _get(url: str, timeout: int = 12) -> dict:
    return json.loads(_fetch(url, timeout))


def _why(e: Exception) -> tuple[str, str]:
    """(kind, plain words) for a failed fetch: offline | api | slow | location"""
    import socket
    import urllib.error
    if isinstance(e, urllib.error.HTTPError):
        if e.code == 429:
            return "api", "The forecast service says too many requests were made. Try again in a minute."
        if e.code == 400:
            return "location", "The forecast service does not accept this place's position. Remove it and search again."
        return "api", f"The forecast service had a problem (error {e.code}). Try again shortly."
    if isinstance(e, (socket.timeout, TimeoutError)):
        return "slow", "The forecast service took too long to answer."
    if isinstance(e, urllib.error.URLError):
        r = getattr(e, "reason", None)
        if isinstance(r, (socket.timeout, TimeoutError)):
            return "slow", "The forecast service took too long to answer."
        return "offline", "No internet connection."
    if isinstance(e, OSError):
        return "offline", "No internet connection."
    return "api", "The forecast service sent something unreadable. Try again shortly."


def _conf() -> dict:
    # A damaged weather.json is set aside (weather.json.corrupt-<date>) and the
    # newest good backup restored; it is never silently replaced by defaults.
    c, _note = _safe.read_json(CONF, validate=lambda d: isinstance(d, dict))
    if not isinstance(c, dict):
        return {"units": "imperial", "places": []}
    pl = c.get("places")
    good = [x for x in map(_tidy_place, pl if isinstance(pl, list) else []) if x is not None]
    here = _tidy_place(c) if c.get("lat") is not None or c.get("lon") is not None else {}
    odd = [k for k in ("units", "name", "admin") if k in c and not isinstance(c[k], str)]
    if (pl is not None and good != pl) or here is None or odd:       # entries that are no places: the next save drops them
        _safe.keep_copy(CONF)
        c = {k: v for k, v in c.items() if k not in odd and not (here is None and k in ("lat", "lon", "name", "admin"))}
        c["places"] = good
    # A file with saved places but no active one (no top-level lat/name, as
    # left by a places-only write) is not "no place set": use the first saved.
    pl = c.get("places") or []
    if c.get("lat") is None and pl and isinstance(pl[0], dict) and pl[0].get("lat") is not None:
        c.update({"lat": pl[0]["lat"], "lon": pl[0].get("lon"),
                  "name": pl[0].get("name", ""), "admin": pl[0].get("admin", "")})
    return c


def _tidy_place(p) -> dict | None:
    """A saved place the rest of this file can work with, None when it is none (no position, or not even an entry)."""
    if not isinstance(p, dict):
        return None
    try:
        if not (-90 <= float(p["lat"]) <= 90 and -360 <= float(p["lon"]) <= 360):
            return None
    except (KeyError, TypeError, ValueError, OverflowError):
        return None
    fix = {k: float(p[k]) for k in ("lat", "lon") if not isinstance(p[k], (int, float))}
    fix.update({k: "" for k in ("name", "admin") if not isinstance(p.get(k, ""), str)})
    return {**p, **fix} if fix else p


def _save_err(c: dict) -> str:
    """Atomic, keeps weather.json.bak. "" or the sentence to show."""
    err = _safe.write_json(CONF, c, indent=2)
    return "Your place could not be saved: " + err if err else ""


def _save_conf(c: dict) -> bool:
    """On failure this prints the command's one answer: why."""
    err = _save_err(c)
    if err:
        json.dump({"ok": False, "kind": "save", "error": err}, sys.stdout)
        return False
    return True


def _cached() -> dict:
    """The saved forecast. An exception when there is none, or none that can be used."""
    return _safe.parse_json(CACHE.read_bytes())


def _pack(data: dict, air: dict | None, conf: dict, at: str) -> dict:
    cur = dict(data.get("current") or {})
    units = data.get("current_units") or {}
    code = int(cur.get("weather_code") or 0)
    wunit = units.get("wind_speed_10m", "km/h")
    wunit = {"mp/h": "mph"}.get(wunit, wunit)
    hourly = data.get("hourly") or {}
    hours = []
    times = hourly.get("time") or []
    temps = hourly.get("temperature_2m") or []
    pops = hourly.get("precipitation_probability") or []
    for i in range(min(24, len(times))):
        t = times[i]
        hours.append({
            "t": t[11:16] if len(t) >= 16 else t,
            "temp": temps[i] if i < len(temps) else None,
            "pop": pops[i] if i < len(pops) else None,
        })
    daily = data.get("daily") or {}
    days = []
    dtimes = daily.get("time") or []
    dmax = daily.get("temperature_2m_max") or []
    dmin = daily.get("temperature_2m_min") or []
    dcode = daily.get("weather_code") or []
    dpop = daily.get("precipitation_probability_max") or []
    for i in range(min(7, len(dtimes))):
        days.append({
            "date": dtimes[i],
            "max": dmax[i] if i < len(dmax) else None,
            "min": dmin[i] if i < len(dmin) else None,
            "label": WMO.get(int(dcode[i] if i < len(dcode) else 0), "—"),
            "pop": dpop[i] if i < len(dpop) else None,
        })
    aqi = None
    if air and air.get("current"):
        aqi = air["current"].get("european_aqi")
    return {
        "ok": True,
        "at": at,
        "name": conf.get("name") or "",
        "admin": conf.get("admin") or "",
        "units": conf.get("units") or "metric",
        "places": conf.get("places") or [],
        "temp": cur.get("temperature_2m"),
        "feel": cur.get("apparent_temperature"),
        "label": WMO.get(code, "—"),
        "unit": units.get("temperature_2m", "°C"),
        "wind": cur.get("wind_speed_10m"),
        "wunit": wunit,
        "gust": cur.get("wind_gusts_10m"),
        "hum": cur.get("relative_humidity_2m"),
        "press": cur.get("pressure_msl"),
        "uv": cur.get("uv_index"),
        "cloud": cur.get("cloud_cover"),
        "aqi": aqi,
        "sunrise": (daily.get("sunrise") or [""])[0],
        "sunset": (daily.get("sunset") or [""])[0],
        "hours": hours,
        "days": days,
    }


def cmd_show() -> None:
    conf = _conf()
    try:
        c = _cached()
        packed = _pack(c["data"], c.get("air"), conf, c.get("at") or "")
        packed["cached"] = True
        json.dump(packed, sys.stdout)
        return
    except Exception:
        pass
    if conf.get("lat") is None:
        json.dump({"ok": True, "empty": True, "units": conf.get("units", "imperial"),
                   "places": conf.get("places") or [], "name": ""}, sys.stdout)
        return
    cmd_fetch()


def cmd_fetch() -> None:
    conf = _conf()
    if conf.get("lat") is None:
        json.dump({"ok": False, "error": "Search for a city to begin."}, sys.stdout)
        return
    imperial = conf.get("units") == "imperial"
    url = (
        "https://api.open-meteo.com/v1/forecast"
        f"?latitude={_pt(conf['lat'])}&longitude={_pt(conf['lon'])}"
        "&current=temperature_2m,apparent_temperature,weather_code,"
        "wind_speed_10m,wind_direction_10m,wind_gusts_10m,"
        "relative_humidity_2m,dew_point_2m,precipitation,"
        "cloud_cover,pressure_msl,uv_index,is_day"
        "&hourly=temperature_2m,weather_code,precipitation_probability"
        "&daily=weather_code,temperature_2m_max,temperature_2m_min,"
        "sunrise,sunset,uv_index_max,precipitation_sum,"
        "precipitation_probability_max"
        "&timezone=auto&forecast_days=7&forecast_hours=24"
    )
    if imperial:
        url += "&temperature_unit=fahrenheit&wind_speed_unit=mph"
    data = _get(url)
    air = None
    try:
        aurl = (
            "https://air-quality-api.open-meteo.com/v1/air-quality"
            f"?latitude={_pt(conf['lat'])}&longitude={_pt(conf['lon'])}"
            "&current=european_aqi,pm2_5,pm10&timezone=auto"
        )
        air = _get(aurl, timeout=6)
    except Exception:
        air = None
    at = datetime.now().isoformat(timespec="minutes")
    try:
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        _safe.write_json(CACHE, {"at": at, "conf": conf, "data": data, "air": air}, keep_bak=False)
    except OSError:
        pass
    packed = _pack(data, air, conf, at)
    packed["cached"] = False
    json.dump(packed, sys.stdout)


def cmd_search(q: str) -> None:
    url = ("https://geocoding-api.open-meteo.com/v1/search?name="
           + urllib.parse.quote(q) + "&count=1&language=en&format=json")
    res = (_get(url).get("results") or [])
    if not res:
        json.dump({"ok": False, "error": f"No place called “{q}”."}, sys.stdout)
        return
    r = res[0]
    place = {"lat": r["latitude"], "lon": r["longitude"],
             "name": r["name"], "admin": r.get("admin1") or r.get("country") or ""}
    conf = _conf()
    conf.update(place)
    places = [p for p in (conf.get("places") or [])
              if not (p.get("lat") == place["lat"] and p.get("lon") == place["lon"])]
    places.insert(0, place)
    conf["places"] = places[:8]
    if not _save_conf(conf):
        return
    cmd_fetch()


def cmd_units() -> None:
    conf = _conf()
    conf["units"] = "imperial" if conf.get("units") != "imperial" else "metric"
    if not _save_conf(conf):
        return
    cmd_fetch()


def cmd_place(name: str) -> None:
    conf = _conf()
    for p in conf.get("places") or []:
        if p.get("name") == name:
            conf.update({"lat": p["lat"], "lon": p["lon"],
                         "name": p.get("name", ""), "admin": p.get("admin", "")})
            if not _save_conf(conf):
                return
            cmd_fetch()
            return
    json.dump({"ok": False, "error": "unknown place"}, sys.stdout)


def _bulletin_from(packed: dict) -> str:
    name = packed.get("name") or "here"
    label = packed.get("label") or "unknown"
    temp = packed.get("temp")
    unit = packed.get("unit") or ""
    feel = packed.get("feel")
    wind = packed.get("wind")
    wunit = packed.get("wunit") or ""
    bits = [f"Weather for {name}. {label}"]
    if temp is not None:
        bits.append(f"{temp}{unit}")
    if feel is not None:
        bits.append(f"feels like {feel}")
    line = ", ".join(bits) if len(bits) > 1 else bits[0]
    if wind is not None:
        line += f". Wind {wind} {wunit}"
    return line + "."


def cmd_bulletin() -> None:
    try:
        c = _cached()
        packed = _pack(c["data"], c.get("air"), _conf(), c.get("at") or "")
    except Exception:
        conf = _conf()
        if conf.get("lat") is None:
            json.dump({"ok": False, "error": "Search for a city to begin."}, sys.stdout)
            return
        cmd_fetch()
        return
    text = _bulletin_from(packed)
    json.dump({"ok": True, "text": text}, sys.stdout)


def cmd_speak() -> None:
    import shutil
    import subprocess
    try:
        c = _cached()
        packed = _pack(c["data"], c.get("air"), _conf(), c.get("at") or "")
    except Exception:
        json.dump({"ok": False, "error": "No forecast cached yet."}, sys.stdout)
        return
    text = _bulletin_from(packed)
    voice = shutil.which("espeak-ng") or shutil.which("espeak") or shutil.which("spd-say")
    if not voice:
        json.dump({"ok": False, "error": "No voice on this machine (espeak-ng).", "text": text}, sys.stdout)
        return
    cmd = [voice, "-v", "en-us", "-s", "155", text] if "espeak" in voice else [voice, text]
    try:
        subprocess.Popen(cmd, start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        json.dump({"ok": True, "text": text}, sys.stdout)
    except OSError as e:
        json.dump({"ok": False, "error": str(e), "text": text}, sys.stdout)


# ── DEEP forecast (the Weather app) ─────────────────────────────────────────────────────────────
# One richer fetch per place: 48 hourly rows, 15-minute rain for the next 4 h, 10 days, pressure,
# visibility, dew point, wind direction, UV, cloud, and (US only, when allowed) official alerts.
# Cached per place + units in ~/.cache/nyxus/weather-deep.json so the app opens at once and offline.
DEEP = Path.home() / ".cache/nyxus/weather-deep.json"
COMPASS = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
KIND = {0: "clear", 1: "clear", 2: "partly", 3: "clouds", 45: "fog", 48: "fog", 51: "drizzle", 53: "drizzle",
        55: "drizzle", 56: "sleet", 57: "sleet", 61: "rain", 63: "rain", 65: "heavyrain", 66: "sleet",
        67: "sleet", 71: "snow", 73: "snow", 75: "snow", 77: "snow", 80: "rain", 81: "rain",
        82: "heavyrain", 85: "snow", 86: "snow", 95: "storm", 96: "storm", 99: "storm"}


def _k(code) -> str:
    return KIND.get(int(code or 0), "clouds")


def _dkey(p: dict, imperial: bool) -> str:
    return f"{round(float(p['lat']), 2)},{round(float(p['lon']), 2)},{'F' if imperial else 'C'}"


def _num(v, nd=0):
    if v is None:
        return None
    try:
        return round(float(v), nd) if nd else int(round(float(v)))
    except (TypeError, ValueError):
        return None


def _col(d: dict, name: str, n: int) -> list:
    c = d.get(name) or []
    return list(c) + [None] * (n - len(c))


def _rate(cur: dict, imperial: bool):
    """mm an hour from `current`, whose precipitation is the total of the last `interval` seconds (900 for most
    places, 3600 where the model is hourly). The sky picture needs one figure that does not depend on either."""
    v = _num(cur.get("precipitation"), 4)
    if v is None:
        return None
    try:
        span = float(cur.get("interval") or 900)
    except (TypeError, ValueError):
        span = 900.0
    return round(v * (25.4 if imperial else 1.0) * 3600.0 / max(span, 60.0), 2)


def _press_trend(col: list, h: int = 3):
    """How the pressure moves over the next `h` hours, in hPa and before any rounding (inHg to two places hides a
    slow fall). None when either end is missing."""
    if len(col) <= h or col[0] is None or col[h] is None:
        return None
    try:
        return {"h": h, "d": round(float(col[h]) - float(col[0]), 1)}
    except (TypeError, ValueError):
        return None


def _dew(t, hum, imperial: bool):
    """Dew point from temperature and humidity (Magnus). The hourly forecast is asked for both already."""
    import math
    try:
        c, rh = float(t), float(hum)
    except (TypeError, ValueError):
        return None
    if imperial:
        c = (c - 32.0) / 1.8
    if rh <= 0 or c <= -200:
        return None
    g = math.log(min(rh, 100.0) / 100.0) + 17.625 * c / (243.04 + c)
    d = 243.04 * g / (17.625 - g)
    return _num(d * 1.8 + 32.0 if imperial else d)


def _pack_deep(om: dict, nws, alerts_ok: bool, conf: dict, imperial: bool) -> dict:
    cur = om.get("current") or {}
    cu = om.get("current_units") or {}
    h = om.get("hourly") or {}
    ht = h.get("time") or []
    nh = len(ht)
    wunit = {"mp/h": "mph"}.get(cu.get("wind_speed_10m", "km/h"), cu.get("wind_speed_10m", "km/h"))

    def vis(v):                                  # metres -> mi / km
        if v is None:
            return None
        return _num(float(v) / 1609.344, 1) if imperial else _num(float(v) / 1000.0, 1)

    def press(v):                                # hPa -> inHg / hPa
        if v is None:
            return None
        return _num(float(v) * 0.02953, 2) if imperial else _num(v)

    def comp(d):
        return COMPASS[int((float(d) % 360) / 22.5 + 0.5) % 16] if d is not None else ""

    hours = []
    cols = {n: _col(h, n, nh) for n in (
        "temperature_2m", "apparent_temperature", "weather_code", "precipitation_probability", "precipitation",
        "wind_speed_10m", "wind_gusts_10m", "wind_direction_10m", "relative_humidity_2m", "uv_index",
        "cloud_cover", "visibility", "pressure_msl", "is_day")}
    for i in range(nh):
        hours.append({
            "t": ht[i], "temp": _num(cols["temperature_2m"][i]), "feel": _num(cols["apparent_temperature"][i]),
            "kind": _k(cols["weather_code"][i]), "pop": _num(cols["precipitation_probability"][i]),
            "precip": _num(cols["precipitation"][i], 2), "wind": _num(cols["wind_speed_10m"][i]),
            "gust": _num(cols["wind_gusts_10m"][i]), "dir": comp(cols["wind_direction_10m"][i]),
            "deg": _num(cols["wind_direction_10m"][i]), "hum": _num(cols["relative_humidity_2m"][i]),
            "dew": _dew(cols["temperature_2m"][i], cols["relative_humidity_2m"][i], imperial),
            "uv": _num(cols["uv_index"][i], 1), "cloud": _num(cols["cloud_cover"][i]),
            "vis": vis(cols["visibility"][i]), "press": press(cols["pressure_msl"][i]),
            "day": bool(cols["is_day"][i]) if cols["is_day"][i] is not None else True,
        })
    m = om.get("minutely_15") or {}
    mt = m.get("time") or []
    mp = _col(m, "precipitation", len(mt))
    minutely = [{"t": mt[i], "v": _num(mp[i], 2) or 0} for i in range(len(mt))]
    d = om.get("daily") or {}
    dt = d.get("time") or []
    nd = len(dt)
    dc = {n: _col(d, n, nd) for n in (
        "weather_code", "temperature_2m_max", "temperature_2m_min", "sunrise", "sunset", "daylight_duration",
        "uv_index_max", "precipitation_sum", "snowfall_sum", "precipitation_probability_max",
        "wind_speed_10m_max", "wind_gusts_10m_max")}
    days = []
    for i in range(nd):
        days.append({
            "date": dt[i], "kind": _k(dc["weather_code"][i]), "text": WMO.get(int(dc["weather_code"][i] or 0), "—"),
            "hi": _num(dc["temperature_2m_max"][i]), "lo": _num(dc["temperature_2m_min"][i]),
            "sunrise": dc["sunrise"][i] or "", "sunset": dc["sunset"][i] or "",
            "daylight": _num(dc["daylight_duration"][i]), "uv": _num(dc["uv_index_max"][i], 1),
            "precip": _num(dc["precipitation_sum"][i], 2), "snow": _num(dc["snowfall_sum"][i], 1),
            "pop": _num(dc["precipitation_probability_max"][i]), "wind": _num(dc["wind_speed_10m_max"][i]),
            "gust": _num(dc["wind_gusts_10m_max"][i]),
        })
    alerts = []
    for f in (nws or {}).get("features") or []:
        pr = f.get("properties") or {}
        if pr.get("status") not in (None, "Actual") or pr.get("messageType") == "Cancel":
            continue
        ev = pr.get("event") or "Weather alert"
        el = ev.lower()
        lvl = "warning" if "warning" in el else "watch" if "watch" in el else "advisory" if "advisory" in el else "statement"
        alerts.append({"event": ev, "level": lvl, "ends": pr.get("ends") or pr.get("expires") or "",
                       "headline": " ".join((pr.get("headline") or "").split()),
                       "sender": pr.get("senderName") or "National Weather Service"})
    alerts.sort(key=lambda a: {"warning": 0, "watch": 1, "advisory": 2, "statement": 3}.get(a["level"], 9))
    return {
        "ok": True, "at": datetime.now().isoformat(timespec="minutes"),
        "name": conf.get("name") or "", "admin": conf.get("admin") or "",
        "lat": conf.get("lat"), "lon": conf.get("lon"),
        "utc": int(om.get("utc_offset_seconds") or 0), "tz": om.get("timezone_abbreviation") or "",
        "units": "imperial" if imperial else "metric",
        "unit": cu.get("temperature_2m", "°F" if imperial else "°C"), "wunit": wunit,
        "punit": "in" if imperial else "mm", "vunit": "mi" if imperial else "km",
        "pressunit": "inHg" if imperial else "hPa",
        "now": {
            "temp": _num(cur.get("temperature_2m")), "feel": _num(cur.get("apparent_temperature")),
            "kind": _k(cur.get("weather_code")), "text": WMO.get(int(cur.get("weather_code") or 0), "—"),
            "day": bool(cur.get("is_day", 1)), "wind": _num(cur.get("wind_speed_10m")),
            "gust": _num(cur.get("wind_gusts_10m")), "dir": comp(cur.get("wind_direction_10m")),
            "deg": _num(cur.get("wind_direction_10m")), "hum": _num(cur.get("relative_humidity_2m")),
            "dew": _num(cur.get("dew_point_2m")), "press": press(cur.get("pressure_msl")),
            "cloud": _num(cur.get("cloud_cover")), "uv": _num(cur.get("uv_index"), 1),
            "precip": _num(cur.get("precipitation"), 2), "vis": hours[0]["vis"] if hours else None,
            "rate": _rate(cur, imperial), "trend": _press_trend(cols["pressure_msl"]),
        },
        "hours": hours, "minutely": minutely, "days": days, "alerts": alerts, "alertsOk": alerts_ok,
    }


def _deep_read() -> dict:
    d, _n = _safe.read_json(DEEP, validate=lambda x: isinstance(x, dict))
    return d if isinstance(d, dict) else {}


def _deep_of(key: str) -> dict | None:
    c = _deep_read().get(key)
    return c if isinstance(c, dict) else None


def _deep_store(key: str, packed: dict) -> None:
    d = _deep_read()
    d[key] = packed
    if len(d) > 24:                              # keep the cache bounded: drop the oldest copies
        for k in sorted(d, key=lambda x: str(d[x].get("at", "")) if isinstance(d[x], dict) else "")[: len(d) - 24]:
            d.pop(k, None)
    try:
        DEEP.parent.mkdir(parents=True, exist_ok=True)
        _safe.write_json(DEEP, d, keep_bak=False)
    except OSError:
        pass


def _place_by_name(conf: dict, name: str | None) -> dict | None:
    if name:
        for p in conf.get("places") or []:
            if p.get("name") == name:
                return p
        return None
    if conf.get("lat") is None:
        return None
    return {"lat": conf["lat"], "lon": conf["lon"], "name": conf.get("name", ""), "admin": conf.get("admin", "")}


def _out(o: dict) -> None:
    json.dump(o, sys.stdout)


def cmd_deep(name: str | None, net: bool, alerts: bool) -> None:
    conf = _conf()
    imperial = conf.get("units", "imperial") == "imperial"
    p = _place_by_name(conf, name)
    # Every answer, failures too, carries the saved places: a city that was saved but whose forecast could
    # not load (travelling, a slow hotspot) must still show up in the list (it used to vanish from the UI).
    ctx = {"places": conf.get("places") or [], "active": conf.get("name") or "",
           "activeAdmin": conf.get("admin") or "", "here": _here_state(conf)}
    if p is None:
        _out({"ok": True, "empty": True, "units": "imperial" if imperial else "metric", **ctx})
        return
    try:
        float(p["lat"]); float(p["lon"])
    except (KeyError, TypeError, ValueError):
        _out({"ok": False, "kind": "location", "error": "This place has no position. Remove it and search for it again.", **ctx})
        return
    key = _dkey(p, imperial)
    if not net:
        c = _deep_of(key)
        if c:
            _out(dict(c, cached=True, **ctx))
            return
        net = True                               # nothing saved for this place yet: fetch it
    url = (
        "https://api.open-meteo.com/v1/forecast"
        f"?latitude={_pt(p['lat'])}&longitude={_pt(p['lon'])}"
        "&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_direction_10m,"
        "wind_gusts_10m,relative_humidity_2m,dew_point_2m,precipitation,cloud_cover,pressure_msl,uv_index,is_day"
        "&hourly=temperature_2m,apparent_temperature,weather_code,precipitation_probability,precipitation,"
        "wind_speed_10m,wind_gusts_10m,wind_direction_10m,relative_humidity_2m,uv_index,cloud_cover,"
        "visibility,pressure_msl,is_day"
        "&minutely_15=precipitation&forecast_minutely_15=16"
        "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,daylight_duration,"
        "uv_index_max,precipitation_sum,snowfall_sum,precipitation_probability_max,wind_speed_10m_max,"
        "wind_gusts_10m_max"
        "&timezone=auto&forecast_days=10&forecast_hours=48"
    )
    if imperial:
        url += "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch"
    try:
        om = _get(url)
    except Exception as e:
        kind, words = _why(e)
        c = _deep_of(key)
        if c:
            _out(dict(c, cached=True, offline=True, why=kind, whyText=words, **ctx))
        else:
            _out({"ok": False, "kind": kind, "error": words, **ctx})
        return
    nws, ok = None, True
    if alerts:
        try:
            nws = json.loads(_fetch(
                f"https://api.weather.gov/alerts/active?point={round(float(p['lat']), 2)},{round(float(p['lon']), 2)}",
                8, "application/geo+json"))
        except Exception:
            ok = False
    try:
        packed = _pack_deep(om, nws, ok, p, imperial)
    except Exception:
        c = _deep_of(key)
        if c:
            _out(dict(c, cached=True, offline=True, why="api", whyText="The forecast service sent something unreadable.", **ctx))
        else:
            _out({"ok": False, "kind": "api", "error": "The forecast service sent something unreadable. Try again shortly.", **ctx})
        return
    _deep_store(key, packed)
    _out(dict(packed, cached=False, **ctx))


def cmd_overview() -> None:
    """One call for every saved place: temperature, sky, today's high / low. Cached; offline-safe."""
    conf = _conf()
    imperial = conf.get("units", "imperial") == "imperial"
    places = [p for p in (conf.get("places") or []) if isinstance(p, dict) and p.get("lat") is not None]
    if not places:
        _out({"ok": True, "cities": []})
        return
    lat = ",".join(str(_pt(p["lat"])) for p in places)
    lon = ",".join(str(_pt(p["lon"])) for p in places)
    url = ("https://api.open-meteo.com/v1/forecast?latitude=" + lat + "&longitude=" + lon +
           "&current=temperature_2m,weather_code,is_day&daily=temperature_2m_max,temperature_2m_min,"
           "precipitation_probability_max&timezone=auto&forecast_days=1")
    if imperial:
        url += "&temperature_unit=fahrenheit"
    okey = "_overview_" + ("F" if imperial else "C")
    try:
        res = _get(url)
        res = res if isinstance(res, list) else [res]
        out = []
        for p, r in zip(places, res):
            cur, dly = r.get("current") or {}, r.get("daily") or {}
            out.append({"name": p.get("name", ""), "admin": p.get("admin", ""),
                        "temp": _num(cur.get("temperature_2m")), "kind": _k(cur.get("weather_code")),
                        "day": bool(cur.get("is_day", 1)),
                        "hi": _num((dly.get("temperature_2m_max") or [None])[0]),
                        "lo": _num((dly.get("temperature_2m_min") or [None])[0]),
                        "pop": _num((dly.get("precipitation_probability_max") or [None])[0])})
        try:
            d = _deep_read()
            d[okey] = {"at": datetime.now().isoformat(timespec="minutes"), "cities": out}
            DEEP.parent.mkdir(parents=True, exist_ok=True)
            _safe.write_json(DEEP, d, keep_bak=False)
        except OSError:
            pass
        _out({"ok": True, "cities": out})
    except Exception:
        c = _deep_of(okey) or {}
        _out({"ok": True, "cities": c.get("cities") or [], "offline": True})


US_STATES = {
    "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado",
    "CT": "Connecticut", "DE": "Delaware", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho",
    "IL": "Illinois", "IN": "Indiana", "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana",
    "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts", "MI": "Michigan", "MN": "Minnesota",
    "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada",
    "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York", "NC": "North Carolina",
    "ND": "North Dakota", "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania",
    "RI": "Rhode Island", "SC": "South Carolina", "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas",
    "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington", "WV": "West Virginia",
    "WI": "Wisconsin", "WY": "Wyoming", "DC": "District of Columbia",
}
US_ABBR = {v.lower(): k for k, v in US_STATES.items()}


def _geocode(name: str, count: int = 20) -> list:
    url = ("https://geocoding-api.open-meteo.com/v1/search?name=" + urllib.parse.quote(name) +
           f"&count={count}&language=en&format=json")
    return _get(url).get("results") or []


def _hint_ok(r: dict, hint: str) -> bool:
    """Does a geocoder result match the 'OH' / 'Ohio' / 'USA' part the person typed after the town?"""
    h = hint.strip().lower().rstrip(".")
    if not h:
        return True
    admin = (r.get("admin1") or "").lower()
    cands = {admin, (r.get("admin2") or "").lower(), (r.get("country") or "").lower(),
             (r.get("country_code") or "").lower()}
    if (r.get("country_code") or "") == "US":
        cands.add(US_ABBR.get(admin, "").lower())
        if h in ("usa", "u.s.", "u.s.a", "us"):
            return True
    return h in cands or (len(h) > 2 and any(c.startswith(h) for c in cands if c))


def _populated(r: dict) -> bool:
    return str(r.get("feature_code") or "").startswith(("PPL", "ADM")) or "postcodes" in r


def _search(q: str) -> list:
    """Towns for what was typed. Accepts 'Gaylord', 'Gaylord, MI', 'Traverse City MI', 'Paris, France', '49684'."""
    q = " ".join(q.split())
    tries: list[tuple[str, str]] = []
    if "," in q:
        head, _, tail = q.partition(",")
        tries.append((head.strip(), tail.strip()))
    tries.append((q, ""))
    words = q.replace(",", " ").split()
    for k in (1, 2):                                   # 'Traverse City MI' -> name 'Traverse City', hint 'MI'
        if len(words) > k:
            tries.append((" ".join(words[:-k]), " ".join(words[-k:])))
    seen: set = set()
    for name, hint in tries:
        if not name or (name, hint) in seen:
            continue
        seen.add((name, hint))
        res = [r for r in _geocode(name) if _hint_ok(r, hint)]
        if not res:
            continue
        town = [r for r in res if _populated(r)]
        return (town or res)[:8]
    return []


def _label(r: dict) -> dict:
    admin = r.get("admin1") or ""
    sub = r.get("admin2") or ""
    return {"lat": r["latitude"], "lon": r["longitude"], "name": r["name"], "admin": admin,
            "country": r.get("country") or "", "cc": r.get("country_code") or "",
            "state": US_ABBR.get(admin.lower(), "") if r.get("country_code") == "US" else "",
            "county": sub, "pop": r.get("population") or 0}


def cmd_find(q: str) -> None:
    try:
        res = _search(q)
    except Exception as e:
        kind, words = _why(e)
        _out({"ok": False, "kind": kind,
              "error": ("No internet connection, so the search could not run." if kind == "offline"
                        else "The search service had a problem. Try again shortly.")})
        return
    _out({"ok": True, "query": q, "results": [_label(r) for r in res]})


def _activate(conf: dict, p: dict) -> None:
    conf.update({"lat": p["lat"], "lon": p["lon"], "name": p.get("name", ""), "admin": p.get("admin", "")})
    conf["here_active"] = bool(p.get("here"))


def cmd_pick(lat: str, lon: str, name: str, admin: str, alerts: bool) -> None:
    place = {"lat": float(lat), "lon": float(lon), "name": name, "admin": admin}
    conf = _conf()
    old = [x for x in (conf.get("places") or []) if isinstance(x, dict)]
    here = [x for x in old if x.get("here")]
    # picking the very town "My location" shows makes that entry the active one rather than a twin
    twin = next((x for x in here if abs(x["lat"] - place["lat"]) < 0.06 and abs(x["lon"] - place["lon"]) < 0.06), None)
    if twin is not None:
        _activate(conf, twin)
    else:
        _activate(conf, place)
        rest = [x for x in old if not x.get("here") and not (x.get("lat") == place["lat"] and x.get("lon") == place["lon"])]
        conf["places"] = (here + [place] + rest)[:8]
    if not _save_conf(conf):
        return
    cmd_deep(None, True, alerts)


def cmd_remove(name: str, alerts: bool) -> None:
    conf = _conf()
    gone = [x for x in (conf.get("places") or []) if x.get("name") == name]
    if any(x.get("here") for x in gone):             # removing "My location" turns it off
        conf["here_on"] = False
    places = [x for x in (conf.get("places") or []) if x.get("name") != name]
    conf["places"] = places
    if conf.get("name") == name:
        if places:
            _activate(conf, places[0])
        else:
            for k in ("lat", "lon", "name", "admin", "here_active"):
                conf.pop(k, None)
    if not _save_conf(conf):
        return
    cmd_deep(None, False, alerts)


def cmd_move(name: str, delta: str, alerts: bool) -> None:
    """Reorder: move a saved place up (-1) or down (+1). 'My location' always stays first."""
    conf = _conf()
    places = [x for x in (conf.get("places") or []) if isinstance(x, dict)]
    idx = next((i for i, x in enumerate(places) if x.get("name") == name), -1)
    if idx >= 0 and not places[idx].get("here"):
        lo = 1 if places and places[0].get("here") else 0
        j = max(lo, min(len(places) - 1, idx + (1 if int(delta) > 0 else -1)))
        places.insert(j, places.pop(idx))
        conf["places"] = places
        if not _save_conf(conf):
            return
    cmd_deep(None, False, alerts)


def cmd_activate(name: str, alerts: bool) -> None:
    conf = _conf()
    for p in conf.get("places") or []:
        if p.get("name") == name:
            _activate(conf, p)
            if not _save_conf(conf):
                return
            cmd_deep(None, False, alerts)
            return
    _out({"ok": False, "error": "unknown place"})


def cmd_units_deep(alerts: bool) -> None:
    conf = _conf()
    conf["units"] = "imperial" if conf.get("units") != "imperial" else "metric"
    if not _save_conf(conf):
        return
    cmd_deep(None, True, alerts)


# ── "My location" (2026-12-04) ──────────────────────────────────────────────────────────────────────────
# Source 1: GeoClue2 over the system bus (Wi-Fi / GPS, city level), as nyxus-autotz does, under its own
#           client id `nyxus-weather` (needs /etc/geoclue/conf.d/51-nyxus-weather.conf: see
#           scripts/weather-geoclue-allow.sh).
# Source 2: the internet address, city level, from a keyless provider (geojs.io, then ipwho.is).
# Nothing is sent but the request itself; no account, no key. The result is rounded to ~1 km.
GC_DESKTOP_ID = "nyxus-weather"
HERE_MIN_MOVE_KM = 3.0


def _km(a_lat: float, a_lon: float, b_lat: float, b_lon: float) -> float:
    import math
    p = math.pi / 180
    x = (math.sin((b_lat - a_lat) * p / 2) ** 2
         + math.cos(a_lat * p) * math.cos(b_lat * p) * math.sin((b_lon - a_lon) * p / 2) ** 2)
    return 12742 * math.asin(math.sqrt(x))


def _reverse(lat: float, lon: float) -> dict | None:
    """Town name for a coordinate (OpenStreetMap Nominatim, keyless, one request)."""
    try:
        j = _get("https://nominatim.openstreetmap.org/reverse?format=jsonv2&zoom=10&accept-language=en"
                 f"&lat={lat}&lon={lon}", 8)
        a = j.get("address") or {}
        town = ""
        for k in ("city", "town", "village", "hamlet", "locality", "suburb", "municipality", "county"):
            if a.get(k):
                town = a[k]
                break
        if town:
            return {"name": town, "admin": a.get("state") or a.get("region") or "", "country": a.get("country") or ""}
    except Exception:
        pass
    return None


def _resolve_here() -> tuple[dict | None, str, str]:
    """-> (place {lat,lon,name,admin,source}, error words, ""). Rounded to 2 places (about 1 km)."""
    import nyxus_location as loc
    r = loc.locate(GC_DESKTOP_ID, fetch=lambda u, t=8: _get(u, t))
    if not r["ok"]:
        return None, r["error"], ""
    lat, lon = round(r["lat"], 2), round(r["lon"], 2)
    src = "geoclue" if r["source"] in ("geoclue", "test") else "ip"
    if r["city"]:
        nm = {"name": r["city"], "admin": r["region"]}
    else:
        nm = _reverse(lat, lon)
        if nm is None:
            nm = {"name": f"{lat:.2f}, {lon:.2f}", "admin": ""}
    return {"lat": lat, "lon": lon, "name": nm["name"], "admin": nm.get("admin", ""), "source": src}, "", ""


SETTINGS = Path.home() / ".config/nyxus/settings.json"
_FORCE_ALLOW = False       # `here on --allow`: the caller just switched the setting on, settings.json is saved a moment later




def _auto_alias():
    """settings.json `weather_auto_location` (the first-run Welcome / Settings > Privacy switch).
    The same choice as weather.json `here_on`, written beside it by the QML switches. -> True / False / None (never set).
    A False here is a hard stop: no location lookup of any kind."""
    if _FORCE_ALLOW:
        return True
    d, _n = _safe.read_json(SETTINGS, validate=lambda x: isinstance(x, dict))
    v = d.get("weather_auto_location") if isinstance(d, dict) else None
    return v if isinstance(v, bool) else None


def _eff_on(conf: dict):
    """The one answer for "may Weather look up where this computer is": True / False / None (never decided).
    The switch said off => False. weather.json `here_on` otherwise; if the switch was turned ON after an
    earlier off (here_on False, switch True) the person has just allowed it again => None (undecided: one try)."""
    a = _auto_alias()
    on = conf.get("here_on")
    if a is False:
        return False
    if a is True and on is False:
        return None
    return on


def _here_state(conf: dict) -> dict:
    h = next((x for x in (conf.get("places") or []) if isinstance(x, dict) and x.get("here")), None)
    return {"on": _eff_on(conf), "allowed": _auto_alias(), "active": bool(conf.get("here_active")),
            "name": (h or {}).get("name", ""), "admin": (h or {}).get("admin", ""),
            "source": (h or {}).get("source", ""), "at": (h or {}).get("at", "")}


def cmd_locate(force: bool, alerts: bool, quiet_fail: bool = False) -> dict:
    """Find where this computer is and keep the 'My location' entry current.
    Off (switched off in Settings or at first run): does nothing, no network at all, even when forced.
    Never decided: does nothing either, until the person allows it (Welcome, Settings > Privacy, Settings > Weather)
    or, once the switch is on, tries once and, if it works, keeps it on."""
    conf = _conf()
    on = _eff_on(conf)
    alias = _auto_alias()
    if alias is False or (on is False and not force):
        return {"ok": True, "off": True, "here": _here_state(conf)}
    if on is None and alias is not True and not force:
        return {"ok": True, "off": True, "undecided": True, "here": _here_state(conf)}
    here, err, _ = _resolve_here()
    if here is None:
        return {"ok": False, "kind": "offline" if err.startswith("No internet") else "location", "error": err,
                "here": _here_state(conf)}
    now = datetime.now().isoformat(timespec="minutes")
    places = [x for x in (conf.get("places") or []) if isinstance(x, dict)]
    old = next((x for x in places if x.get("here")), None)
    changed = (old is None or _km(old["lat"], old["lon"], here["lat"], here["lon"]) >= HERE_MIN_MOVE_KM
               or old.get("name") != here["name"] or old.get("source") != here["source"])
    first = on is None
    if not changed and not first:
        return {"ok": True, "changed": False, "here": _here_state(conf)}
    entry = {"lat": here["lat"], "lon": here["lon"], "name": here["name"], "admin": here["admin"],
             "here": True, "source": here["source"], "at": now}
    rest = [x for x in places if not x.get("here")
            and not (abs(x["lat"] - entry["lat"]) < 0.06 and abs(x["lon"] - entry["lon"]) < 0.06 and x.get("name") == entry["name"])]
    conf["places"] = ([entry] + rest)[:8]
    conf["here_on"] = True
    if first or conf.get("here_active") or conf.get("lat") is None:
        _activate(conf, entry)
    err = _save_err(conf)                            # not _save_conf: this answer is the caller's to print
    if err:
        return {"ok": False, "kind": "save", "error": err, "here": _here_state(_conf())}
    return {"ok": True, "changed": True, "moved": old is not None, "here": _here_state(conf)}


def cmd_here(mode: str, alerts: bool) -> None:
    """Settings switch. on: use my location (and show it); off: take it away; status: just report."""
    conf = _conf()
    if mode == "status":                             # T-0243: the units too, so Settings needs no `show` (which may go online)
        _out({"ok": True, "here": _here_state(conf), "units": "imperial" if conf.get("units", "imperial") == "imperial" else "metric"})
        return
    if mode == "off":
        conf["here_on"] = False
        places = [x for x in (conf.get("places") or []) if isinstance(x, dict) and not x.get("here")]
        was = conf.get("here_active")
        conf["places"] = places
        conf["here_active"] = False
        if was:
            if places:
                _activate(conf, places[0])
            else:
                for k in ("lat", "lon", "name", "admin"):
                    conf.pop(k, None)
        if not _save_conf(conf):
            return
        _out({"ok": True, "off": True, "here": _here_state(conf)})
        return
    if mode == "allow":                              # first-run / Privacy consent: no lookup now, Weather does it when opened
        if conf.get("here_on") is False:
            conf.pop("here_on", None)
        if not _save_conf(conf):
            return
        _out({"ok": True, "here": _here_state(conf)})
        return
    conf["here_on"] = True
    conf["here_active"] = True
    if not _save_conf(conf):
        return
    r = cmd_locate(True, alerts)
    if not r.get("ok"):                              # a failed lookup must not leave the switch on with nothing behind it
        c2 = _conf()
        c2.pop("here_on", None)                      # back to "never decided"
        c2["here_active"] = False
        _save_err(c2)                                # the answer below says already that it did not work
        r["here"] = _here_state(c2)
    _out(r)


RADAR_DIR = Path.home() / ".cache/nyxus/radar"
RADAR_FRESH_S = 600


def _radar_station(p: dict):
    """NWS radar site for a point (KOKX ...), "" outside the US, None when the service could not be reached."""
    import urllib.error
    key = f"_station_{round(float(p['lat']), 2)},{round(float(p['lon']), 2)}"
    d = _deep_read()
    if isinstance(d.get(key), str):
        return d[key]
    url = f"https://api.weather.gov/points/{round(float(p['lat']), 2)},{round(float(p['lon']), 2)}"
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/geo+json"})
        with urllib.request.urlopen(req, timeout=8) as r:
            st = (json.loads(r.read().decode()).get("properties") or {}).get("radarStation") or ""
    except urllib.error.HTTPError as e:
        if e.code != 404:
            return None
        st = ""
    except Exception:
        return None
    d[key] = st
    try:
        DEEP.parent.mkdir(parents=True, exist_ok=True)
        _safe.write_json(DEEP, d, keep_bak=False)
    except OSError:
        pass
    return st


def _radar_get(url: str, dest: Path) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=20) as r:
        blob = r.read()
    if not blob.startswith(b"GIF8"):
        raise ValueError("not a GIF")
    tmp = dest.with_suffix(".tmp")
    tmp.write_bytes(blob)
    os.replace(tmp, dest)


def cmd_radar(force: bool) -> None:
    """The National Weather Service's own radar loop for the site that covers the place (US only).
    Cached 10 minutes in ~/.cache/nyxus/radar; the last copy is served when the service is unreachable."""
    p = _place_by_name(_conf(), None)
    if p is None:
        _out({"ok": False, "error": "Pick a place first."})
        return
    st = _radar_station(p)
    if st == "":
        _out({"ok": False, "error": "NWS radar covers the United States only."})
        return
    if st is None:
        _out({"ok": False, "error": "Could not reach the radar service."})
        return
    RADAR_DIR.mkdir(parents=True, exist_ok=True)
    loop, still, meta = RADAR_DIR / f"{st}_loop.gif", RADAR_DIR / f"{st}_0.gif", RADAR_DIR / f"{st}.json"
    have = loop.exists() and still.exists() and meta.exists()
    age = time.time() - meta.stat().st_mtime if meta.exists() else 1e9
    offline = False
    if force or not have or age > RADAR_FRESH_S:
        try:
            base = f"https://radar.weather.gov/ridge/standard/{st}"
            _radar_get(base + "_0.gif", still)
            _radar_get(base + "_loop.gif", loop)
            meta.write_text(json.dumps({"at": datetime.now().isoformat(timespec="minutes")}))
        except Exception:
            if not have:
                _out({"ok": False, "error": "Could not reach the radar service."})
                return
            offline = True
    try:
        at = str(_safe.parse_json(meta.read_bytes()).get("at", ""))
    except (OSError, ValueError, AttributeError):
        at = ""
    _out({"ok": True, "station": st, "loop": str(loop), "still": str(still), "at": at, "offline": offline})


def _deep_main(op: str, argv: list[str]) -> bool:
    global _FORCE_ALLOW
    alerts = "--no-alerts" not in argv
    a = [x for x in argv if not x.startswith("--")]
    if op == "here" and a[:1] == ["on"] and "--allow" in argv:
        _FORCE_ALLOW = True
    if op == "deep":
        cmd_deep(a[0] if a else None, True, alerts)
    elif op == "deepshow":
        cmd_deep(a[0] if a else None, False, alerts)
    elif op == "overview":
        cmd_overview()
    elif op == "find" and a:
        cmd_find(" ".join(a))
    elif op == "pick" and len(a) >= 4:
        cmd_pick(a[0], a[1], a[2], a[3], alerts)
    elif op == "remove" and a:
        cmd_remove(" ".join(a), alerts)
    elif op == "move" and len(a) >= 2:
        cmd_move(a[0], a[1], alerts)
    elif op == "locate":
        _out(cmd_locate("--force" in argv, alerts))
    elif op == "here" and a:
        cmd_here(a[0], alerts)
    elif op == "activate" and a:
        cmd_activate(" ".join(a), alerts)
    elif op == "unitsdeep":
        cmd_units_deep(alerts)
    elif op == "radar":
        cmd_radar("--force" in argv)
    else:
        return False
    return True


def _unread(op: str) -> bool:
    """weather.json is there and can not be read: every command says so and changes nothing, instead of going on as if
    no place had ever been saved."""
    why = _safe.unreadable(CONF) if op != "find" else ""
    if not why:
        return False
    json.dump({"ok": False, "kind": "save", "error": why}, sys.stdout)
    sys.stdout.flush()
    if op == "units" or (op == "here" and sys.argv[2:3] != ["status"]):      # Settings and Privacy do not show this answer
        _safe.tell("Weather", why)
    return True


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "show"
    if _unread(op):
        sys.exit(0 if op not in ("show", "units") else 1)      # Settings goes by the exit code of these two
    if _deep_main(op, sys.argv[2:]):
        pass
    elif op == "fetch":
        cmd_fetch()
    elif op == "search" and len(sys.argv) > 2:
        cmd_search(" ".join(sys.argv[2:]))
    elif op == "units":
        cmd_units()
    elif op == "place" and len(sys.argv) > 2:
        cmd_place(sys.argv[2])
    elif op == "bulletin":
        cmd_bulletin()
    elif op == "speak":
        cmd_speak()
    else:
        cmd_show()
