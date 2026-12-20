#!/usr/bin/env python3
"""calc-rates.py - exchange rates for the Calculator's Currency tab (audit S1).

  calc-rates.py fetch [--if-older SECONDS]   one small request for the daily ECB reference rates
  calc-rates.py status                       what is cached

Source: the European Central Bank's daily reference rates through frankfurter.dev (free, no key, no account,
nothing about the person is sent: one anonymous GET). Written to ~/.cache/nyxus/rates.json - the file the
Calculator already reads - ONLY when a fetch succeeds, so offline the last copy keeps working.
NYXUS_RATES_URL or ~/.cache/nyxus/rates-url.txt overrides the address (tests use a local file or server). Prints one JSON line.
"""
import json, os, sys, time, urllib.request, urllib.error
from datetime import datetime

FILE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "nyxus", "rates.json")


def _url():
    """NYXUS_RATES_URL, else the one line in ~/.cache/nyxus/rates-url.txt (a mirror, or a test), else the ECB feed."""
    u = os.environ.get("NYXUS_RATES_URL")
    if not u:
        try:
            u = open(os.path.join(os.path.dirname(FILE), "rates-url.txt"), encoding="utf-8").read().strip()
        except OSError:
            u = ""
    return u or "https://api.frankfurter.dev/v1/latest"


def cached():
    try:
        with open(FILE, encoding="utf-8") as f:
            d = json.load(f)
        return d if d.get("base") and d.get("rates") else None
    except (OSError, ValueError):
        return None


def out(o):
    print(json.dumps(o))


def fetch(min_age):
    c = cached()
    if c and min_age and time.time() - os.path.getmtime(FILE) < min_age:
        return out({"ok": True, "fresh": True, "asOf": c.get("asOf", "")})
    try:
        req = urllib.request.Request(_url(), headers={"User-Agent": "Nyxus-Calculator", "Accept": "application/json"})
        with urllib.request.urlopen(req, timeout=15) as r:
            raw = r.read(2_000_000)
        d = json.loads(raw.decode("utf-8"))
        base = str(d["base"]).upper()
        rates = {str(k).upper(): float(v) for k, v in d["rates"].items() if float(v) > 0}
        if not rates:
            raise ValueError("no rates")
        asof = str(d.get("date") or d.get("asOf") or "")
    except urllib.error.HTTPError as e:
        return out({"ok": False, "error": "The rates server answered %d." % e.code, "kept": bool(c)})
    except (urllib.error.URLError, OSError):
        return out({"ok": False, "error": "No connection to the rates server.", "kept": bool(c)})
    except (ValueError, KeyError, TypeError):
        return out({"ok": False, "error": "The rates server sent something unreadable.", "kept": bool(c)})
    feed = {"base": base, "asOf": asof, "source": "European Central Bank", "fetched": datetime.now().isoformat(timespec="seconds"),
            "rates": rates}
    os.makedirs(os.path.dirname(FILE), exist_ok=True)
    tmp = FILE + ".%d.tmp" % os.getpid()
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(feed, f)
    os.replace(tmp, FILE)
    out({"ok": True, "asOf": asof, "count": len(rates)})


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["fetch"]:
        age = int(a[a.index("--if-older") + 1]) if "--if-older" in a else 0
        fetch(age)
    elif a[:1] == ["status"]:
        c = cached()
        out({"ok": bool(c), "asOf": (c or {}).get("asOf", ""), "fetched": (c or {}).get("fetched", "")})
    else:
        print(__doc__)
