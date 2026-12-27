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

Every floor is measured twice (T-0209): on the look as it comes, and under High contrast, whose values stand in the same lines
(`highContrast ? strong : usual`). There the text floor is 7:1 and the control floor 4.5:1.

It measures tokens, not screens: a part that draws its own faint ink by hand is not seen here (the before/after
page of a change is what proves a screen). Exit 0 = every floor holds, 1 = one is broken, 2 = a value could not be read.
"""
import os
import re
import sys

FLOORS = {False: (4.5, 3.0), True: (7.0, 4.5)}      # high contrast: (text, control)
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


def side(v, strong):
    """`highContrast ? STRONG : usual` -> the side asked for; any other value as it is"""
    t = re.match(r"highContrast \? (.+?) : (.+)", v)
    return t.group(1 if strong else 2).strip() if t else v


def read(src, name, strong=False):
    """the value of token `name` with the look on: `rd ? ON : off`, or the plain value"""
    m = re.search(r"readonly property \w+\s+" + re.escape(name) + r":\s*(.+)", src)
    if not m:
        return None
    v = side(m.group(1).split("//")[0].strip(), strong)
    t = re.match(r"rd \? (.+?) : .+", v)
    return (t.group(1) if t else v).strip()


def alpha_of(v):
    m = re.match(r"mbA\(([0-9.]+)\)$", v)
    return float(m.group(1)) if m else float(v)


def paint(v):
    """a colour value -> (rgb, alpha): "#RRGGBB", mbA(a), or a bare strength of white"""
    return (hexrgb(v), 1.0) if v.startswith('"#') else ((255, 255, 255), alpha_of(v))


def check(root):
    return max(check_look(root, False), check_look(root, True))


def check_look(root, strong):
    text_floor, ctrl_floor = FLOORS[strong]
    path = os.path.join(root, "Theme.qml")
    try:
        src = open(path, errors="replace").read()
    except OSError as e:
        print("   check-contrast: cannot read %s (%s)" % (path, e))
        return 2
    plum = read(src, "glassRichPlum", strong) or ""
    m = re.match(r"Qt\.rgba\(([0-9.]+)/255,\s*([0-9.]+)/255,\s*([0-9.]+)/255", plum)
    flat = re.match(r'"#[0-9A-Fa-f]{6}"$', plum)
    need = ["mbT1", "mbT2", "mbT3", "swOffFill", "swOffRimA", "swOffKnob", "swOnRimA", "rdArtGamma", "rdArtEdgeEnd", "rdArtMinPx"]
    got = {k: read(src, k, strong) for k in need}
    if not (m or flat) or any(v is None for v in got.values()):
        print("   check-contrast: could not read %s" % ", ".join(["glassRichPlum"] * (not (m or flat)) + [k for k, v in got.items() if v is None]))
        return 2
    ground = tuple(float(x) for x in m.groups()) if m else hexrgb(plum)
    bad, rows = [], []

    def row(name, r, floor):
        rows.append("%s %.1f:1" % (name, r))
        if r < floor:
            bad.append("%s is %.1f:1 on the plum ground, under its floor of %.1f:1%s" % (name, r, floor, " (high contrast)" if strong else ""))

    try:
        for k in ("mbT1", "mbT2", "mbT3"):
            row(k, ratio(hexrgb(got[k]), ground), text_floor)
        ink, a = paint(got["swOffFill"]); track = over(a, ground, ink)
        off_rim = over(alpha_of(got["swOffRimA"]), track)
        on_rim = over(alpha_of(got["swOnRimA"]), track)
        row("OFF rim", ratio(off_rim, ground), ctrl_floor)
        ink, a = paint(got["swOffKnob"]); row("OFF knob", ratio(over(a, track, ink), ground), ctrl_floor)
        if lum(on_rim) <= lum(off_rim):
            bad.append("an ON switch's rim (%s) is not brighter than an OFF switch's (%s)" % (got["swOnRimA"], got["swOffRimA"]))
        edge = (WEAKEST_EDGE * float(got["rdArtEdgeEnd"])) ** float(got["rdArtGamma"])
        row("picture edge", ratio(over(edge, ground), ground), FLOORS[False][1])
        if float(got["rdArtMinPx"]) < 1:
            bad.append("a picture's thinnest stroke (rdArtMinPx %s) is under one real pixel" % got["rdArtMinPx"])
    except ValueError as e:
        print("   check-contrast: a value is not a number or a colour (%s)" % e)
        return 2
    print("   contrast floor%s: " % (", high contrast" if strong else "") + ", ".join(rows))
    for b in bad:
        print("CONTRAST  " + b)
    return 1 if bad else 0


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    sys.exit(check(args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")))
