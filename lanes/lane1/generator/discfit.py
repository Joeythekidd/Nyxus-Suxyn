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
import re, sys, json, math, subprocess, io, numpy as np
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
    # the largest filled point against the line, at s = 1 (a point grows with s, the line does not).
    # Round 5: a house point may carry its own r ("D x y r"; the line is 2.44 grid units at the disc), and a drawn
    # point's size counts every scale() of the groups around it (the line there is 4.2 units after them).
    if kind == "gen":
        rs = [float(r) for r in re.findall(r'<circle [^>]*r="([\d.]+)" fill="[^"n][^"]*" stroke="none"', body)]
        return max([2 * r / 2.44 for r in rs] or [0.0])
    best, stack = 0.0, [1.0]
    for m in re.finditer(r'<(/?)(g|circle)\b([^>]*?)(/?)>', body):
        closing, tag, attrs, selfclose = m.groups()
        if closing:
            if len(stack) > 1: stack.pop()
            continue
        sc = stack[-1]
        if tag == "g":
            for v in re.findall(r"scale\(([\d.]+)", attrs): sc *= float(v)
            if not selfclose: stack.append(sc)
            continue
        mr = re.search(r'\br="([\d.]+)"', attrs); mf = re.search(r'fill="(@[A-Z0-9]+@)"', attrs)
        if mr and mf: best = max(best, 2 * float(mr.group(1)) * sc / 4.2)
    return best
# ---- round 5 (verifier fr4): THE STRUCK LINE STAYS INSIDE THE RING -------------------------------------------------
# A family member shares its base's fit (a toggle never changes size), but the "off" slash runs corner to corner of
# the 24 grid (house "P 4,3 20,21"; Wi-Fi off "M14 12 L50 52"), beyond the base's own extent: at the base's scale it
# crossed the ring (bell-off 32.2 units from the centre, wifi-off 30.7, bt-off 30.6, mic-off 28.6; ring inner edge
# 27.9). Each end of a member's slash that reaches past RMAX (cap included, the line's half 2.1) is moved in along the
# slash to RMAX, at the DISC tier only (SetIcons.DISC_SLASH; the small tier keeps the full line, the OSD's mic-off).
GEN_SLASH, ART_SLASH, HALF = ((4.0, 3.0), (20.0, 21.0)), ((14.0, 12.0), (50.0, 52.0)), 4.2 / 2
def _clip(P, Q, to_disc):
    # move P toward Q until to_disc(P) is within RMAX - HALF of the disc centre (P unchanged if already inside)
    a, b = to_disc(P), to_disc(Q); R0 = RMAX - HALF
    d0 = (a[0] - 32, a[1] - 32); v = (b[0] - a[0], b[1] - a[1])
    if math.hypot(*d0) <= R0: return P, 0.0
    A = v[0] ** 2 + v[1] ** 2; B = 2 * (d0[0] * v[0] + d0[1] * v[1]); C = d0[0] ** 2 + d0[1] ** 2 - R0 ** 2
    t = (-B - math.sqrt(B * B - 4 * A * C)) / (2 * A) + 0.002
    return (P[0] + t * (Q[0] - P[0]), P[1] + t * (Q[1] - P[1])), t
def slash_for(key, kind, body, f):
    s, dx, dy = f
    if kind == "gen":
        if '<path d="M4 3L20 21"/>' not in body: return None
        to = lambda p: (32 + dx + (p[0] - 12) * 1.72 * s, 32 + dy + (p[1] - 12) * 1.72 * s)
        (P, Q) = GEN_SLASH
    else:
        if 'd="M14 12 L50 52"' not in body: return None
        m = re.match(r'<g transform="translate\(([-\d.]+) ([-\d.]+)\) translate\(32 32\) scale\(([\d.]+)\) translate\(-32 -32\)">', body)
        if not m: sys.exit("discfit: %s: the art's outer transform changed; redo the slash by hand" % key)
        tx, ty, k = float(m.group(1)), float(m.group(2)), float(m.group(3))
        to = lambda p: (32 + dx + ((32 + (p[0] - 32) * k + tx) - 32) * s, 32 + dy + ((32 + (p[1] - 32) * k + ty) - 32) * s)
        (P, Q) = ART_SLASH
    P2, t0 = _clip(P, Q, to); Q2, t1 = _clip(Q, P, to)
    if t0 == 0 and t1 == 0: return None
    P2 = (round(P2[0], 2), round(P2[1], 2)); Q2 = (round(Q2[0], 2), round(Q2[1], 2))
    for e in (P2, Q2):
        r = math.hypot(to(e)[0] - 32, to(e)[1] - 32) + HALF
        if r > RMAX + 0.02: sys.exit("discfit: %s slash end %.2f from the centre" % (key, r))
    return ("P %g,%g %g,%g" % (P2 + Q2)) if kind == "gen" else ("M%g %g L%g %g" % (P2 + Q2))
def rmax_disc(kind, body, f, slash):
    # the member as SetIcons draws it at the disc tier (fit + slash), max ink radius from the DISC centre
    s, dx, dy = f
    if slash:
        if kind == "gen":
            p = [float(v) for v in re.split(r"[ ,]", slash[2:])]
            body = body.replace('<path d="M4 3L20 21"/>', '<path d="M%g %gL%g %g"/>' % tuple(p))
        else: body = body.replace('d="M14 12 L50 52"', 'd="%s"' % slash)
    a = raster('<g transform="translate(%.4f %.4f)">%s</g>' % (dx, dy, make(kind, body, s))); ink = a > 0.1
    return np.sqrt(((XX[ink] + 0.5) / K - 32) ** 2 + ((YY[ink] + 0.5) / K - 32) ** 2).max()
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
    slash, bodies = {}, dict((k, (kind, b)) for k, kind, b in items)
    for key in sorted(FAMILY):
        if key not in bodies or key not in table: continue
        sl = slash_for(key, bodies[key][0], bodies[key][1], table[key])
        if sl: slash[key] = sl
    for k in sorted(table):
        kind, b = bodies[k]
        rd = rmax_disc(kind, b, table[k], slash.get(k))
        print("FIT %-40s s %.3f d %5.2f %5.2f  cov %.3f rmax %.1f  %s  | disc-centre rmax %.1f%s" % (k, table[k][0], table[k][1], table[k][2], notes[k]["cov"], notes[k]["rmax"], notes[k]["why"], rd, ("  slash " + slash[k]) if k in slash else ""), file=sys.stderr)
    print("var DISC_FIT = " + json.dumps(table, sort_keys=True, separators=(",", ":")) + ";")   # compact, as committed
    print("var DISC_SLASH = " + json.dumps(slash, sort_keys=True) + ";")
