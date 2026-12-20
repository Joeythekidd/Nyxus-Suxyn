#!/usr/bin/env python3
"""nyxus_location -- the ONE place this computer asks "where am I?" (2026-12-04).

Used by Weather (weather-io.py: "Use my location") and by nyxus-autotz (automatic time zone).

  1. GeoClue2 over the system bus (Wi-Fi / GPS). geoclue 2.8's built-in Wi-Fi source is BeaconDB; the
     old Mozilla Location Service (shut down 2024) is gone from the binary, so no config change is needed.
  2. If GeoClue cannot answer: the internet address, city level, from a keyless provider
     (geojs.io, then ipwho.is). These also name the time zone.

Never fakes a result and never hides why it failed: `errors` carries the real reason of every source that
was tried, in plain words, and `error` is the one sentence to show a person.

Test stand-ins:  NYXUS_LOC_FIX="lat,lon,acc[,Zone/Name]"   NYXUS_LOC_NO_GEOCLUE=1   NYXUS_LOC_NO_IP=1
"""
from __future__ import annotations

import json
import os
import urllib.request

UA = "nyxus-location/1.0"
GC_BUS = "org.freedesktop.GeoClue2"


def _http_json(url: str, timeout: int = 8) -> dict:
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode())


def _gc_reason(exc: Exception) -> str:
    """The real reason, classified, never a generic 'switched off'."""
    t = str(exc)
    low = t.lower()
    if "serviceunknown" in low or "not provided by any .service" in low or "masked" in low:
        return "the geoclue service is missing or masked (" + t.split(":")[-1].strip()[:90] + ")"
    if "accessdenied" in low or "not authorized" in low or "access denied" in low:
        return "geoclue refused this program (add its id to /etc/geoclue/conf.d/): " + t.split(":")[-1].strip()[:90]
    if "no such file" in low or "connection refused" in low or "disconnected" in low or "nonexistent" in low:
        return "the system message bus is not reachable (" + t.split(":")[-1].strip()[:90] + ")"
    return "geoclue error: " + t.split(":")[-1].strip()[:120]


def geoclue(desktop_id: str, timeout: int = 20) -> tuple[tuple[float, float, float] | None, str]:
    try:
        import gi
        gi.require_version("Gio", "2.0")
        gi.require_version("GLib", "2.0")
        from gi.repository import Gio, GLib
    except (ImportError, ValueError):
        return None, "python-gobject is not installed"
    try:
        mgr = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, None,
                                             GC_BUS, "/org/freedesktop/GeoClue2/Manager", GC_BUS + ".Manager", None)
        cpath = mgr.call_sync("GetClient", None, Gio.DBusCallFlags.NONE, 5000, None).unpack()[0]
    except Exception as e:
        return None, _gc_reason(e)
    try:
        client = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, None,
                                                GC_BUS, cpath, GC_BUS + ".Client", None)
        props = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, None,
                                               GC_BUS, cpath, "org.freedesktop.DBus.Properties", None)
        for k, v in (("DesktopId", GLib.Variant("s", desktop_id)), ("RequestedAccuracyLevel", GLib.Variant("u", 4))):
            props.call_sync("Set", GLib.Variant("(ssv)", (GC_BUS + ".Client", k, v)), Gio.DBusCallFlags.NONE, 5000, None)
    except Exception as e:
        return None, _gc_reason(e)
    loop, got = GLib.MainLoop(), {}

    def on_sig(_p, _s, sig, params):
        if sig == "LocationUpdated":
            got["path"] = params.unpack()[1]
            loop.quit()

    client.connect("g-signal", on_sig)
    GLib.timeout_add_seconds(timeout, lambda: (loop.quit(), False)[1])
    try:
        client.call_sync("Start", None, Gio.DBusCallFlags.NONE, 5000, None)
    except Exception as e:
        return None, _gc_reason(e)
    loop.run()
    try:
        client.call_sync("Stop", None, Gio.DBusCallFlags.NONE, 5000, None)
    except Exception:
        pass
    path = got.get("path")
    if not path or path == "/":
        return None, f"geoclue found no position within {timeout} s (no network yet, or no Wi-Fi/IP source answered)"
    try:
        loc = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, None,
                                             GC_BUS, path, GC_BUS + ".Location", None)
        return (float(loc.get_cached_property("Latitude").unpack()),
                float(loc.get_cached_property("Longitude").unpack()),
                float(loc.get_cached_property("Accuracy").unpack())), ""
    except Exception as e:
        return None, "geoclue returned an unreadable position: " + str(e)[:80]


def ip_place(fetch=None) -> tuple[dict | None, str, bool]:
    """-> (place, error, all_offline). place has lat, lon, city, region, country, tz (may be '')."""
    fetch = fetch or _http_json
    errs, offline = [], 0
    for url, kind in (("https://get.geojs.io/v1/ip/geo.json", "geojs.io"), ("https://ipwho.is/", "ipwho.is")):
        try:
            j = fetch(url, 8)
            if kind == "ipwho.is" and not j.get("success", True):
                raise ValueError(j.get("message") or "refused")
            tz = j.get("timezone") or ""
            if isinstance(tz, dict):
                tz = tz.get("id") or ""
            return {"lat": float(j["latitude"]), "lon": float(j["longitude"]), "city": j.get("city") or "",
                    "region": j.get("region") or "", "country": j.get("country") or "", "tz": tz}, "", False
        except Exception as e:
            net = isinstance(e, OSError) or "urlopen" in str(e)
            offline += 1 if net else 0
            errs.append(f"{kind}: {str(e)[:70]}")
    return None, "internet-address lookup failed (" + "; ".join(errs) + ")", offline == len(errs)


def locate(desktop_id: str, fetch=None, timeout: int = 20) -> dict:
    """{ok, lat, lon, acc, source, tz, city, region, country, errors[], error, offline}"""
    out = {"ok": False, "errors": [], "error": "", "offline": False}
    forced = os.environ.get("NYXUS_LOC_FIX", "").strip() or os.environ.get("NYXUS_WX_FIX", "").strip()
    if forced:
        v = [x.strip() for x in forced.split(",")]
        out.update(ok=True, lat=float(v[0]), lon=float(v[1]), acc=float(v[2]) if len(v) > 2 else 0.0,
                   source="test", tz=v[3] if len(v) > 3 else "", city="", region="", country="")
        return out
    if not os.environ.get("NYXUS_LOC_NO_GEOCLUE"):
        fix, why = geoclue(desktop_id, timeout)
        if fix:
            out.update(ok=True, lat=fix[0], lon=fix[1], acc=fix[2], source="geoclue", tz="", city="", region="", country="")
            return out
        out["errors"].append(why)
    if not os.environ.get("NYXUS_LOC_NO_IP"):
        p, why, offline = ip_place(fetch)
        if p:
            out.update(ok=True, lat=p["lat"], lon=p["lon"], acc=25000.0, source="ip", tz=p["tz"], city=p["city"],
                       region=p["region"], country=p["country"])
            return out
        out["errors"].append(why)
        out["offline"] = offline
    if not out["errors"]:
        out["errors"].append("no location source is enabled")
    out["error"] = ("No internet connection, so your location could not be found."
                    if out["offline"] else "Your location could not be found: " + "; ".join(out["errors"]) + ".")
    return out


if __name__ == "__main__":
    import sys
    print(json.dumps(locate(sys.argv[1] if len(sys.argv) > 1 else "nyxus-weather"), indent=2))
