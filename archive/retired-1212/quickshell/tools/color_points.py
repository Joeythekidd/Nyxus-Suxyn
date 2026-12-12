#!/usr/bin/env python3
"""color_points.py DIR_A DIR_B OUT.json — fixed sample points for the colour gate, from approximate surface rects.
Each edge of a rect is refined to the brightest 1 px line within +-8 px (the seam). Points are then placed at fixed
offsets from the refined rect; body points move to the flattest nearby pixel that is identical in both frozen runs."""
import sys, json, os
from PIL import Image
A, B, out = sys.argv[1], sys.argv[2], sys.argv[3]
SURF = {  # name: (shot, x0, y0, x1, y1)  approximate outer edge pixels
 "widget-clock":  ("a0-desktop", 1548, 41, 1895, 395),
 "widget-vitals": ("a0-desktop", 1548, 413, 1895, 1072),
 "start":         ("a1-start-home", 21, 433, 627, 1103),
 "toast":         ("a3-toasts", 1529, 979, 1906, 1079),
 "settings":      ("a4-settings-home", 361, 159, 1559, 957),
 "settings-row":  ("a4-settings-home", 741, 268, 1419, 337),
 "flyout":        ("a7-flyout", 1497, 25, 1895, 1091),
 "bar":           ("a0-desktop", 0, 1118, 1919, 1199),
 "bar-chip":      ("a0-desktop", 204, 1139, 243, 1178),
}
ims = {}
def im(d, shot):
    k = (d, shot)
    if k not in ims: ims[k] = Image.open(os.path.join(d, shot + ".png")).convert("RGB")
    return ims[k]
def lum(p): return 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]
def refine(I, x0, y0, x1, y1):
    W, H = I.size
    def best_col(x, ya, yb):
        c = [(sum(lum(I.getpixel((xx, y))) for y in range(ya, yb)), xx) for xx in range(max(0, x - 8), min(W, x + 9))]
        return max(c)[1]
    def best_row(y, xa, xb):
        c = [(sum(lum(I.getpixel((x, yy))) for x in range(xa, xb)), yy) for yy in range(max(0, y - 8), min(H, y + 9))]
        return max(c)[1]
    ya, yb = y0 + (y1 - y0) * 3 // 8, y0 + (y1 - y0) * 5 // 8
    xa, xb = x0 + (x1 - x0) * 3 // 8, x0 + (x1 - x0) * 5 // 8
    return best_col(x0, ya, yb), best_row(y0, xa, xb), best_col(x1, ya, yb), best_row(y1, xa, xb)
def flat(Ia, Ib, x, y, x0, y0, x1, y1, r=24):
    best = None
    for yy in range(max(y0 + 4, y - r), min(y1 - 4, y + r) + 1, 2):
        for xx in range(max(x0 + 4, x - r), min(x1 - 4, x + r) + 1, 2):
            if Ia.getpixel((xx, yy)) != Ib.getpixel((xx, yy)): continue
            c = Ia.getpixel((xx, yy)); v = 0
            for dy in (-3, 0, 3):
                for dx in (-3, 0, 3):
                    q = Ia.getpixel((xx + dx, yy + dy)); v += abs(q[0] - c[0]) + abs(q[1] - c[1]) + abs(q[2] - c[2])
            score = (v, abs(xx - x) + abs(yy - y))
            if best is None or score < best[0]: best = (score, xx, yy)
    return (best[1], best[2]) if best else (x, y)
res = {"_how": "frozen capture mode (swirls off); two identical runs of one commit give the run-to-run noise per point"}
for s, (shot, x0, y0, x1, y1) in SURF.items():
    Ia, Ib = im(A, shot), im(B, shot)
    if s == "bar": rx0, ry0, rx1, ry1 = x0, y0, x1, y1
    else: rx0, ry0, rx1, ry1 = refine(Ia, x0, y0, x1, y1)
    cx, cy = (rx0 + rx1) // 2, (ry0 + ry1) // 2; w, h = rx1 - rx0, ry1 - ry0
    pts = []
    def body(name, x, y, kind="body"):
        fx, fy = flat(Ia, Ib, x, y, rx0, ry0, rx1, ry1)
        pts.append({"name": name, "kind": kind, "x": fx, "y": fy})
    body("centre", cx, cy)
    ins = min(10, max(4, min(w, h) // 5))
    body("near-left", rx0 + ins, cy); body("near-right", rx1 - ins, cy); body("near-top", cx, ry0 + ins); body("near-bottom", cx, ry1 - ins)
    body("ramp-upper", cx, ry0 + h // 4, "ramp"); body("ramp-lower", cx, ry0 + 3 * h // 4, "ramp")
    if s not in ("bar",):
        for name, x, y in (("glow-below", cx, ry1 + 3), ("glow-above", cx, ry0 - 3), ("glow-left", rx0 - 3, cy), ("glow-right", rx1 + 3, cy)):
            if 0 <= x < Ia.size[0] and 0 <= y < Ia.size[1]: pts.append({"name": name, "kind": "glow", "x": x, "y": y})
        for name, x, y in (("edge-left", rx0, cy), ("edge-right", rx1, cy), ("edge-top", cx, ry0), ("edge-bottom", cx, ry1)):
            pts.append({"name": name, "kind": "edge", "x": x, "y": y})
    res[s] = {"shot": shot, "rect": [rx0, ry0, rx1, ry1], "points": pts}
    print("%-14s %-18s rect %s  %d points" % (s, shot, [rx0, ry0, rx1, ry1], len(pts)))
json.dump(res, open(out, "w"), indent=1)
