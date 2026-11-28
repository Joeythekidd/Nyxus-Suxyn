#!/usr/bin/env python3
# measure-glyphs.py <shot.png> <qs.log> - lane 1 harness tool. Reads the PV-PROBE / PV-TOKEN lines of a
# GlyphMeasure render and measures, in DEVICE pixels (the harness renders at 2x):
#   weight  the line thickness of a horizontal stroke (coverage summed down the centre column of a "minus")
#   ring    the disc ring's thickness at the top of the disc (coverage summed down the centre column)
#   extent  the ink's bounding box inside the probe box
#   ink     the colour of the fully covered stroke pixels vs Theme.textBase
#   soft    how many partly covered pixels the stroke's two edges have (2 = crisp, more = blurred)
import re, sys
from PIL import Image
shot, log = sys.argv[1], sys.argv[2]
im = Image.open(shot).convert("RGB"); W, H = im.size; px = im.load()
L = re.sub(r"\x1b\[[0-9;]*m", "", open(log, errors="replace").read())
tok = dict(re.findall(r"(\w+) (#[0-9a-f]{6})", L.split("PV-TOKEN", 1)[1].split("\n")[0])) if "PV-TOKEN" in L else {}
look = re.search(r"look (\w+)", L.split("PV-TOKEN", 1)[1]).group(1) if "PV-TOKEN" in L else "?"
S = 2
def hexrgb(h): return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5))
ink, bg = hexrgb(tok["textBase"]), hexrgb(tok["surfaceBase"])
def cov(c):  # coverage of the ink over the ground, from the channel with the largest span
    k = max(range(3), key=lambda i: abs(ink[i] - bg[i]))
    return max(0.0, min(1.0, (c[k] - bg[k]) / (ink[k] - bg[k])))
def colsum(x, y0, y1):
    v = [cov(px[x, y]) for y in range(y0, y1)]
    return sum(v), sum(1 for c in v if 0.08 < c < 0.92), max(v) if v else 0
print("look", look, "ink", tok["textBase"], "ground", tok["surfaceBase"], "shot", W, "x", H)
for m in re.finditer(r"PV-PROBE (\w) (\w+) (\d+) (\d+) (\d+)", L):
    kind, pid, x, y, s = m.group(1), m.group(2), int(m.group(3)) * S, int(m.group(4)) * S, int(m.group(5)) * S
    cx = x + s // 2
    disc = int(m.group(5)) > 20
    box = [(xx, yy) for xx in range(x, x + s) for yy in range(y, y + s) if cov(px[xx, yy]) > 0.25 or (disc and sum(abs(px[xx, yy][i] - bg[i]) for i in range(3)) > 60)]
    ext = (max(p[0] for p in box) - min(p[0] for p in box) + 1, max(p[1] for p in box) - min(p[1] for p in box) + 1) if box else (0, 0)
    out = "%s %-9s size %3d dev  extent %3dx%-3d" % (kind, pid, s, ext[0], ext[1])
    if pid.startswith("minus"):
        lo, hi = (y + int(s * 0.3), y + int(s * 0.7)) if disc else (y, y + s)
        w, soft, peak = colsum(cx, lo, hi)
        full = [px[cx, yy] for yy in range(lo, hi) if cov(px[cx, yy]) > 0.92]
        inkc = tuple(round(sum(c[i] for c in full) / len(full)) for i in range(3)) if full else None
        out += "  weight %.2f dev px (%.2f logical)  soft-edge px %d  peak %.2f  ink %s" % (w, w / S, soft, peak, inkc)
    if disc:
        # the ring: diff from the ground summed down the centre column over the top 12% of the disc
        top = [px[cx, yy] for yy in range(y, y + int(s * 0.12))]
        d = [sum(abs(c[i] - bg[i]) for i in range(3)) for c in top]
        mx = max(d) if d else 1
        out += "  ring %.2f dev px  ring colour at peak %s" % (sum(v / mx for v in d), top[d.index(mx)] if d else None)
    print(out)
