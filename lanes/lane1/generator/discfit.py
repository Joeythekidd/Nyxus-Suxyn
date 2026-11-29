#!/usr/bin/env python3
# discfit.py <SetDiscArt.js> <gen.json> : ONE OPTICAL SIZE FOR EVERY DISC GLYPH (round 4, flyout verifier G).
# Inside the same ring the Wi-Fi arcs nearly touched the ring while Bluetooth, the bell and play sat visibly smaller.
# For every disc drawing (SetDiscArt ART, "art:<name>") and every generated house glyph ("gen:<name>") this finds a
# scale s and an offset (dx, dy), applied ONLY at the disc tier (SetIcons artUrl / discUrl), such that:
#   - the ink covers TARGET of the 64 box (0.13, the approved set's measure; strokes kept at the tier line: SetIcons
#     divides every stroke width by s, so a disc glyph is never heavier or lighter than 2.10 px at 32);
#   - its centre, 70 % bbox centre + 30 % ink centroid, sits on the disc's centre;
# limited by: the ink stays within RMAX of the centre, a filled point stays <= 1.5x the line (owner's rule), and s
# stays within [SMIN, SMAX] (see the constants). Family members share their base's fit, so a toggle never changes size (Wi-Fi levels / off, the
# volume levels / muted, mic / off, bell / off, bt / off, eye / off, the shield states).
# Measured by rasterising with rsvg-convert at 192 px (opacity ignored: the faint parts count as ink).
import re, sys, json, subprocess, io, numpy as np
from PIL import Image
# Round 4 (Settings Home verifier): shrinking dense drawings down to the coverage (scale 0.75, the cog 0.77) closed
# their gaps at the tier line and they read FILLED. So no drawing is drawn SMALLER than its own size for coverage
# (SMIN 1.0): sparse ones grow to the coverage (bell, play ...), and every glyph is held inside RMAX 24.0 of the
# centre (3.9 units clear of the ring's inner edge), which is what brings the wide ones (Wi-Fi) in.
TARGET, RMAX, SMIN, SMAX, SIZE = 0.13, 24.0, 1.00, 1.60, 192
FAMILY = {"art:wifi-0": "art:wifi-4", "art:wifi-1": "art:wifi-4", "art:wifi-2": "art:wifi-4", "art:wifi-3": "art:wifi-4",
          "art:wifi-off": "art:wifi-4", "art:network-wireless": "art:wifi-4",
          "art:security-medium": "art:security-high", "art:security-low": "art:security-high",
          "gen:sound-off": "gen:sound-high", "gen:sound-low": "gen:sound-high", "gen:sound-mid": "gen:sound-high",
          "gen:sound-zero": "gen:sound-high",
          "gen:mic-off": "gen:mic", "gen:bell-off": "gen:bell", "gen:bt-off": "gen:bt", "gen:eye-off": "gen:eye"}
YY, XX = np.mgrid[0:SIZE, 0:SIZE]; K = SIZE / 64.0
def raster(markup):
    m = re.sub(r'@[A-Z0-9]+@', '#ffffff', markup); m = re.sub(r'#[0-9a-fA-F]{6}\b', '#ffffff', m)
    m = re.sub(r'\sopacity="[^"]*"', '', m)
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="%d" height="%d">%s</svg>' % (SIZE, SIZE, m)
    png = subprocess.run(["rsvg-convert", "-w", str(SIZE), "-h", str(SIZE)], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[:, :, 3].astype(float) / 255.0
def divide_strokes(markup, s):
    return re.sub(r'stroke-width="([\d.]+)"', lambda m: 'stroke-width="%.4f"' % (float(m.group(1)) / s), markup)
def make(kind, body, s):
    if kind == "art":
        return '<g transform="translate(32 32) scale(%.4f) translate(-32 -32)">%s</g>' % (s, divide_strokes(body, s))
    return ('<g transform="translate(32 32) scale(%.4f) translate(-12 -12)" fill="none" stroke="#ffffff" stroke-width="%.4f" '
            'stroke-linecap="round" stroke-linejoin="round">%s</g>') % (1.72 * s, 2.44 / s, body)
def measure(kind, body, s):
    a = raster(make(kind, body, s)); ink = a > 0.1
    ys, xs = np.nonzero(ink)
    bb = (xs.min() / K, ys.min() / K, (xs.max() + 1) / K, (ys.max() + 1) / K)
    cen = ((XX * a).sum() / a.sum() / K + 0.5 / K, (YY * a).sum() / a.sum() / K + 0.5 / K)
    c = (0.7 * (bb[0] + bb[2]) / 2 + 0.3 * cen[0], 0.7 * (bb[1] + bb[3]) / 2 + 0.3 * cen[1])
    rmax = np.sqrt(((XX[ink] + 0.5) / K - c[0]) ** 2 + ((YY[ink] + 0.5) / K - c[1]) ** 2).max()
    return a.sum() / a.size, c, rmax
def dot_ratio(kind, body):
    # the largest filled point against the line, at s = 1 (a point grows with s, the line does not)
    if kind == "gen": return 0.9 if " r=\"1.1\" fill=" in body else 0.0
    best = 0.0
    for m in re.finditer(r'<circle[^>]*r="([\d.]+)"[^>]*fill="@[A-Z0-9]+@"', body): best = max(best, 2 * float(m.group(1)) / 4.2)
    return best
def fit(kind, body):
    lo, hi = SMIN * 0.66, SMAX * 1.5
    for _ in range(14):
        mid = (lo + hi) / 2
        if measure(kind, body, mid)[0] < TARGET: lo = mid
        else: hi = mid
    s = (lo + hi) / 2; why = "coverage"
    cov, c, rmax = measure(kind, body, s)
    if rmax > RMAX: s = s * RMAX / rmax; why = "extent"
    dr = dot_ratio(kind, body)
    if dr > 0 and s * dr > 1.5: s = 1.5 / dr; why = "point"
    if s < SMIN: s, why = SMIN, "min"
    if s > SMAX: s, why = SMAX, "max"
    cov, c, rmax = measure(kind, body, s)
    if rmax > RMAX + 0.3:                     # the clamp can leave a drawing too wide: shrink to the extent
        s = s * RMAX / rmax; why += "+extent"; cov, c, rmax = measure(kind, body, s)
    return [round(s, 3), round(32 - c[0], 2), round(32 - c[1], 2)], dict(cov=round(cov, 3), rmax=round(rmax, 1), why=why)
if __name__ == "__main__":
    art_js, gen_json = sys.argv[1:3]
    s = open(art_js).read()
    ART = json.loads(re.search(r"var ART = (\{.*?\});\n", s, re.S).group(1))
    GEN = json.load(open(gen_json))
    items = [("art:" + n, "art", b) for n, b in sorted(ART.items())] + [("gen:" + n, "gen", b) for n, b in sorted(GEN.items())]
    table, notes = {}, {}
    for key, kind, body in items:
        if key in FAMILY: continue
        table[key], notes[key] = fit(kind, body)
    for key, base in FAMILY.items():
        if base in table: table[key] = table[base]; notes[key] = dict(notes[base], why="family:" + base)
    for k in sorted(table): print("FIT %-40s s %.3f d %5.2f %5.2f  cov %.3f rmax %.1f  %s" % (k, table[k][0], table[k][1], table[k][2], notes[k]["cov"], notes[k]["rmax"], notes[k]["why"]), file=sys.stderr)
    print(json.dumps(table, sort_keys=True))
