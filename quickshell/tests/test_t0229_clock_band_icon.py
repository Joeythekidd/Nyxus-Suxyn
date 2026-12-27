#!/usr/bin/env python3
"""T-0229: no sun hangs out after dark. The hour bands (ClockWorld.band) know no real sunrise, so every
sun/moon drawn from a band must go through ClockWorld.dark: night AND dusk read dark (the owner saw a sun
at 9:52 PM, Dec 25), day and dawn read light. Proves the rule itself through a real QML engine, then that
the three zone-icon spots (WidgetColumn twice, MbClockFace once) all use it and none keys on "night" alone.
"""
from __future__ import annotations

import os
import pathlib
import subprocess
import sys
import tempfile

QS = pathlib.Path(__file__).resolve().parent.parent
FAILS = []


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + (("\n       " + str(detail)[:300]) if (detail and not cond) else ""))
    if not cond:
        FAILS.append(what)


def the_rule_itself():
    # This machine's Qt hides plain QML log lines, so the probe answers through its exit code,
    # which nothing can muffle: 0 when every hour maps right, 42 with the wrong ones on stderr.
    probe = """import QtQml
import "%s" as CW
QtObject {
    Component.onCompleted: {
        var want = { 0: "night:dark", 5: "night:dark", 6: "dawn:light", 8: "dawn:light", 9: "day:light",
                     12: "day:light", 17: "day:light", 18: "dusk:dark", 21: "dusk:dark", 22: "night:dark", 23: "night:dark" };
        var bad = [];
        for (var h in want) {
            var b = CW.band(Number(h));
            var got = b + ":" + (CW.dark(b) ? "dark" : "light");
            if (got !== want[h]) bad.push(h + "=" + got);
        }
        if (bad.length) console.warn("T0229BAD " + bad.join(","));
        Qt.exit(bad.length ? 42 : 0);
    }
}
""" % (QS / "ClockWorld.js").as_uri()
    with tempfile.TemporaryDirectory(prefix="t0229-band-") as td:
        p = pathlib.Path(td, "probe.qml")
        p.write_text(probe, encoding="utf-8")
        env = {"PATH": os.environ.get("PATH", "/usr/bin"), "HOME": td, "QT_QPA_PLATFORM": "offscreen",
               "XDG_RUNTIME_DIR": td, "LANG": "C.UTF-8"}
        r = subprocess.run(["/usr/lib/qt6/bin/qml", str(p)], env=env, capture_output=True, text=True, timeout=60)
        ok(r.returncode == 0, "night and dusk read dark, day and dawn read light, at every edge (probe rc %d)" % r.returncode,
           (r.stdout + r.stderr)[-300:])


def every_spot_uses_it():
    spots = 0
    for name, least in (("WidgetColumn.qml", 4), ("MbClockFace.qml", 1)):
        src = (QS / name).read_text(encoding="utf-8")
        n = src.count('ClockWorld.dark(')
        ok(n >= least, "%s picks its zone icons through the one rule (%d spot(s))" % (name, n), n)
        spots += n
        bad = [l.strip()[:160] for l in src.splitlines()
               if '=== "night" ?' in l and ('"moon"' in l or '"sun"' in l or "weather-clear" in l)]
        ok(not bad, "%s keys no sun or moon on \"night\" alone" % name, bad)
    ok(spots >= 5, "all five zone-icon spots are covered (%d)" % spots, spots)


def main():
    print("the band rule, through a real QML engine")
    the_rule_itself()
    print("the spots that draw from it")
    every_spot_uses_it()
    print("test_t0229_clock_band_icon: " + ("PASS" if not FAILS else "FAIL %d" % len(FAILS)))
    return 1 if FAILS else 0


if __name__ == "__main__":
    sys.exit(main())
