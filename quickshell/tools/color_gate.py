#!/usr/bin/env python3
"""color_gate.py — the colour-preservation gate (Q-042).
  color_gate.py baseline POINTS.json DIR_A DIR_B OUT.json   sample every point in two identical frozen runs -> baseline + noise floor
  color_gate.py check BASELINE.json DIR OUT.json [--surface S]   re-sample, CIEDE2000 per point, table; exit 1 if a body/ramp/glow point moved >= 2
POINTS.json: {"surface": {"shot": "a0-desktop", "points": [{"name","kind","x","y"}]}}  kind: body | ramp | glow | edge
Pixels are read exactly (no averaging). Edge points are reported, not gated (an edge may only get sharper)."""
import sys, json, math, os
from PIL import Image

def lab(rgb):
    def f(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (f(v) for v in rgb[:3])
    x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
    y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
    z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
    def g_(t): return t ** (1 / 3) if t > 0.008856 else 7.787 * t + 16 / 116
    fx, fy, fz = g_(x), g_(y), g_(z)
    return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)

def de2000(c1, c2):
    L1, a1, b1 = lab(c1); L2, a2, b2 = lab(c2)
    C1 = math.hypot(a1, b1); C2 = math.hypot(a2, b2); Cm = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cm ** 7 / (Cm ** 7 + 25 ** 7)))
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1 = math.degrees(math.atan2(b1, a1p)) % 360 if C1p else 0
    h2 = math.degrees(math.atan2(b2, a2p)) % 360 if C2p else 0
    dL = L2 - L1; dC = C2p - C1p
    if C1p * C2p == 0: dh = 0
    elif abs(h2 - h1) <= 180: dh = h2 - h1
    elif h2 - h1 > 180: dh = h2 - h1 - 360
    else: dh = h2 - h1 + 360
    dH = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dh / 2))
    Lm = (L1 + L2) / 2; Cpm = (C1p + C2p) / 2
    if C1p * C2p == 0: hm = h1 + h2
    elif abs(h1 - h2) <= 180: hm = (h1 + h2) / 2
    elif h1 + h2 < 360: hm = (h1 + h2 + 360) / 2
    else: hm = (h1 + h2 - 360) / 2
    T = 1 - 0.17 * math.cos(math.radians(hm - 30)) + 0.24 * math.cos(math.radians(2 * hm)) + 0.32 * math.cos(math.radians(3 * hm + 6)) - 0.20 * math.cos(math.radians(4 * hm - 63))
    dt = 30 * math.exp(-((hm - 275) / 25) ** 2)
    Rc = 2 * math.sqrt(Cpm ** 7 / (Cpm ** 7 + 25 ** 7))
    Sl = 1 + 0.015 * (Lm - 50) ** 2 / math.sqrt(20 + (Lm - 50) ** 2)
    Sc = 1 + 0.045 * Cpm; Sh = 1 + 0.015 * Cpm * T
    Rt = -math.sin(math.radians(2 * dt)) * Rc
    return math.sqrt((dL / Sl) ** 2 + (dC / Sc) ** 2 + (dH / Sh) ** 2 + Rt * (dC / Sc) * (dH / Sh))

_im = {}
def px(d, shot, x, y):
    p = os.path.join(d, shot + ".png")
    if p not in _im: _im[p] = Image.open(p).convert("RGB")
    return list(_im[p].getpixel((x, y)))

def main():
    a = sys.argv[1:]
    if a[0] == "baseline":
        pts = json.load(open(a[1])); A, B, out = a[2], a[3], a[4]
        res = {"_how": pts.get("_how", ""), "_tool": "color_gate.py: exact pixels, sRGB -> Lab (D65), CIEDE2000", "surfaces": {}}
        worst = 0
        for s, d in pts.items():
            if s.startswith("_"): continue
            rows = []
            for p in d["points"]:
                c1 = px(A, d["shot"], p["x"], p["y"]); c2 = px(B, d["shot"], p["x"], p["y"])
                n = round(de2000(c1, c2), 3); worst = max(worst, n)
                rows.append(dict(p, rgb=c1, rgb_run2=c2, noise_dE=n))
            res["surfaces"][s] = {"shot": d["shot"], "rect": d.get("rect"), "points": rows}
        json.dump(res, open(out, "w"), indent=1)
        print("baseline: %d surfaces, %d points, worst run-to-run noise dE00 = %.3f" % (len(res["surfaces"]), sum(len(v["points"]) for v in res["surfaces"].values()), worst))
        return 0
    if a[0] == "check":
        base = json.load(open(a[1])); D, out = a[2], a[3]
        only = a[a.index("--surface") + 1].split(",") if "--surface" in a else None
        fail = 0; res = {}
        print("%-12s %-16s %-5s %-15s %-15s %7s %s" % ("surface", "point", "kind", "baseline rgb", "now rgb", "dE00", ""))
        for s, d in base["surfaces"].items():
            if only and s not in only: continue
            if not os.path.exists(os.path.join(D, d["shot"] + ".png")): continue
            rows = []
            for p in d["points"]:
                c = px(D, d["shot"], p["x"], p["y"]); e = de2000(p["rgb"], c)
                gated = p["kind"] != "edge"
                bad = gated and e >= 2.0
                fail += bad
                rows.append(dict(name=p["name"], kind=p["kind"], x=p["x"], y=p["y"], baseline=p["rgb"], now=c, dE=round(e, 3)))
                print("%-12s %-16s %-5s %-15s %-15s %7.3f %s" % (s, p["name"], p["kind"], ",".join(map(str, p["rgb"])), ",".join(map(str, c)), e, "FAIL" if bad else ("(edge: reported, not gated)" if not gated else "ok")))
            res[s] = rows
        json.dump(res, open(out, "w"), indent=1)
        print("COLOUR GATE: %s (%d body/ramp/glow point(s) at dE00 >= 2)" % ("FAIL" if fail else "PASS", fail))
        return 1 if fail else 0
sys.exit(main())
