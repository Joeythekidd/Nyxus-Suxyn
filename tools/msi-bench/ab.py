#!/usr/bin/env python3
"""ab.py - switch ONE setting at a time and measure the idle desktop (T-0233, MSI only). No root.

  ab.py [--settle 5] [--seconds 8] NAME:KEY=JSON[,KEY=JSON] ...      "base" measures the untouched settings
  a KEY of "hz" is not a setting: it is the panel's refresh rate for that case (hz=60), put back like the rest

It refuses to run where nobody has marked the computer as a test bench (an empty file IS-BENCH beside this program). settings.json is copied first and put back byte for byte at the end,
also after an error, Ctrl-C or a dropped connection.
"""
import argparse, json, os, signal, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
CONF = os.path.expanduser("~/.config/nyxus/settings.json")
if not os.path.isfile(os.path.join(HERE, "IS-BENCH")):
    sys.exit("ab.py changes live settings: only for a computer marked as a test bench (file IS-BENCH)")


def put(data):
    tmp = CONF + ".t0233"
    with open(tmp, "wb") as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, os.stat(CONF).st_mode & 0o777)
    os.replace(tmp, CONF)


def resting(reading):
    """the shell's five-minute rest (no input) makes everything cheaper: such a reading says nothing about the setting"""
    return bool(json.loads(reading)["scene"].get("away"))


def panel(hz):
    subprocess.run(["hyprctl", "keyword", "monitor", "eDP-1,1920x1080@%s,0x0,1" % hz], stdout=subprocess.DEVNULL)


MON = json.loads(subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True).stdout)[0]
if (MON["name"], MON["width"], MON["height"], MON["scale"]) != ("eDP-1", 1920, 1080, 1):
    sys.exit("ab.py: the panel is not in the state these tests were written for")
RATE = rate = "%.2f" % MON["refreshRate"]
ap = argparse.ArgumentParser()
ap.add_argument("--settle", type=float, default=5)
ap.add_argument("--seconds", type=float, default=8)
ap.add_argument("--at-rest", action="store_true", help="measure the resting desktop on purpose")
ap.add_argument("cases", nargs="+")
o = ap.parse_args()
with open(CONF, "rb") as f:
    orig = f.read()
with open(os.path.join(HERE, "settings.json.orig"), "wb") as f:
    f.write(orig)
for s in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
    signal.signal(s, lambda *_: sys.exit(1))
try:
    for c in o.cases:
        name, _, kv = c.partition(":")
        d = json.loads(orig)
        for pair in filter(None, kv.split(",")):
            k, _, v = pair.partition("=")
            if k != "hz":
                d[k] = json.loads(v)
        want = next((p[3:] for p in kv.split(",") if p.startswith("hz=")), RATE)
        if want != rate:
            panel(want)
            rate = want
        put(json.dumps(d).encode() if kv else orig)
        time.sleep(o.settle)
        r = subprocess.run([sys.executable, os.path.join(HERE, "measure.py"), "--seconds", str(o.seconds), "--label", name],
                           stdout=subprocess.PIPE, text=True, check=True).stdout
        print(r, end="", flush=True)
        if resting(r) and not o.at_rest:
            sys.exit("stopped: the desktop is resting. Move the mouse on the bench and start again (or give --at-rest)")
finally:
    put(orig)
    if rate != RATE:
        panel(RATE)
