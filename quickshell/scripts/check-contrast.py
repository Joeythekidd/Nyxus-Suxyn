#!/usr/bin/env python3
"""check-contrast.py [ROOT]

THE READABILITY FLOOR (readable-dark-1212, the owner 2026-12-12: "dark places with dark stuff in it", an OFF switch
"looks like an unfinished piece"). A gate for scripts/check-all.sh.

The quiet things of the look (small text, an OFF switch, the far edge of a drawn picture) are set by a handful of
values in Theme.qml. This check reads those values as they are WITH the look on (`rd ? on : off`, the `on` side),
lays each over the lightest ground it can stand on (the glass's own plum peak, Theme.glassRichPlum), and fails when
one drops under its floor:

  text      mbT1 / mbT2 / mbT3 against the ground                      >= 4.5 : 1
  control   an OFF switch's rim and its knob against the ground          >= 3 : 1
  order     an ON switch's rim is brighter than an OFF switch's rim     (ON is never the quieter one)
  picture   the weakest edge of a drawn picture (SetHeroArt) on ground   >= 3 : 1, and no stroke under 1 real pixel

It measures tokens, not screens: a part that draws its own faint ink by hand is not seen here (the before/after
page of a change is what proves a screen). Exit 0 = every floor holds, 1 = one is broken, 2 = a value could not be read.
"""
import os
import re
import sys

TEXT_FLOOR, CTRL_FLOOR = 4.5, 3.0
WEAKEST_EDGE = 0.4          # the faintest edge strength a drawing asks for (SetHeroArt.js: body(..., a), a >= 0.4)


def lum(c):
    def f(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2])


def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def over(alpha, ground, ink=(255, 255, 255)):
    return tuple(ink[i] * alpha + ground[i] * (1 - alpha) for i in range(3))


def hexrgb(s):
    s = s.strip().strip('"').lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def read(src, name):
    """the value of token `name` with the look on: `rd ? ON : off`, or the plain value"""
    m = re.search(r"readonly property \w+\s+" + re.escape(name) + r":\s*(.+)", src)
    if not m:
        return None
    v = m.group(1).split("//")[0].strip()
    t = re.match(r"rd \? (.+?) : .+", v)
    return (t.group(1) if t else v).strip()


def alpha_of(v):
    m = re.match(r"mbA\(([0-9.]+)\)$", v)
    return float(m.group(1)) if m else float(v)


def check(root):
    path = os.path.join(root, "Theme.qml")
    try:
        src = open(path, errors="replace").read()
    except OSError as e:
        print("   check-contrast: cannot read %s (%s)" % (path, e))
        return 2
    m = re.search(r"glassRichPlum:\s*Qt\.rgba\(([0-9.]+)/255,\s*([0-9.]+)/255,\s*([0-9.]+)/255", src)
    need = ["mbT1", "mbT2", "mbT3", "swOffFill", "swOffRimA", "swOffKnob", "swOnRimA", "rdArtGamma", "rdArtEdgeEnd", "rdArtMinPx"]
    got = {k: read(src, k) for k in need}
    if not m or any(v is None for v in got.values()):
        print("   check-contrast: could not read %s" % ", ".join(["glassRichPlum"] * (not m) + [k for k, v in got.items() if v is None]))
        return 2
    ground = tuple(float(x) for x in m.groups())
    bad, rows = [], []

    def row(name, r, floor):
        rows.append("%s %.1f:1" % (name, r))
        if r < floor:
            bad.append("%s is %.1f:1 on the plum ground, under its floor of %.1f:1" % (name, r, floor))

    try:
        for k in ("mbT1", "mbT2", "mbT3"):
            row(k, ratio(hexrgb(got[k]), ground), TEXT_FLOOR)
        track = over(alpha_of(got["swOffFill"]), ground)
        off_rim = over(alpha_of(got["swOffRimA"]), track)
        on_rim = over(alpha_of(got["swOnRimA"]), track)
        row("OFF rim", ratio(off_rim, ground), CTRL_FLOOR)
        row("OFF knob", ratio(over(alpha_of(got["swOffKnob"]), track), ground), CTRL_FLOOR)
        if lum(on_rim) <= lum(off_rim):
            bad.append("an ON switch's rim (%s) is not brighter than an OFF switch's (%s)" % (got["swOnRimA"], got["swOffRimA"]))
        edge = (WEAKEST_EDGE * float(got["rdArtEdgeEnd"])) ** float(got["rdArtGamma"])
        row("picture edge", ratio(over(edge, ground), ground), CTRL_FLOOR)
        if float(got["rdArtMinPx"]) < 1:
            bad.append("a picture's thinnest stroke (rdArtMinPx %s) is under one real pixel" % got["rdArtMinPx"])
    except ValueError as e:
        print("   check-contrast: a value is not a number or a colour (%s)" % e)
        return 2
    print("   contrast floor: " + ", ".join(rows))
    for b in bad:
        print("CONTRAST  " + b)
    return 1 if bad else 0


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    sys.exit(check(args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")))
