#!/usr/bin/env python3
"""glass_check.py POINTS.json DIR OUTDIR LABEL — the layered-glass checks on real captures (Q-042).
For every surface rect in POINTS.json (the colour gate's refined outer rect):
  edges   : the 9 px run across each edge at its middle (outside -> inside). width = pixels whose contrast against the
            body is at least half of the peak. 1 = one solid row; 2+ = a doubled or soft edge.
  corners : a 400 % nearest crop of each corner (28 px), saved as OUTDIR/<surface>-<corner>-<LABEL>.png
  banding : the body's centre column and centre row: the largest step between neighbouring pixels (8-bit levels,
            max channel) away from text, and the longest flat run that ends in a step of 2+ (a visible band)."""
import sys, json, os
from PIL import Image
pts, d, out, lab = sys.argv[1:5]; os.makedirs(out, exist_ok=True)
P = json.load(open(pts)); ims = {}
def im(shot):
    if shot not in ims: ims[shot] = Image.open(os.path.join(d, shot + ".png")).convert("RGB")
    return ims[shot]
def lum(p): return 0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]
for s, v in P.items():
    if s.startswith("_") or s == "bar": continue
    I = im(v["shot"]); W, H = I.size; x0, y0, x1, y1 = v["rect"]; cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
    line = []
    for name, (ex, ey, dx, dy) in {"top": (cx, y0, 0, 1), "bottom": (cx, y1, 0, -1), "left": (x0, cy, 1, 0), "right": (x1, cy, -1, 0)}.items():
        run = []
        for k in range(-4, 5):
            x, y = ex + dx * k, ey + dy * k
            run.append(I.getpixel((min(W - 1, max(0, x)), min(H - 1, max(0, y)))))
        body = lum(run[8]); con = [abs(lum(p) - body) for p in run]; pk = max(con[2:7]) or 1
        width = sum(1 for c in con[1:8] if c >= pk * 0.5)
        line.append("%s w=%d [%s]" % (name, width, " ".join("%02x%02x%02x" % p for p in run)))
    print("%-14s %s" % (s, v["rect"]))
    for l in line: print("    edge " + l)
    for cname, (qx, qy) in {"tl": (x0 - 4, y0 - 4), "tr": (x1 - 23, y0 - 4), "bl": (x0 - 4, y1 - 23), "br": (x1 - 23, y1 - 23)}.items():
        qx, qy = max(0, qx), max(0, qy)
        I.crop((qx, qy, qx + 28, qy + 28)).resize((112 * 3, 112 * 3), Image.NEAREST).save(os.path.join(out, "%s-%s-%s.png" % (s, cname, lab)))
    for nm, seq in (("column", [I.getpixel((x0 + 6, y)) for y in range(y0 + 6, y1 - 5)]), ("row", [I.getpixel((x, y1 - 7)) for x in range(x0 + 14, x1 - 13)])):
        steps = [max(abs(a[i] - b[i]) for i in range(3)) for a, b in zip(seq, seq[1:])]
        big = max(steps) if steps else 0; run = best = 0
        for st in steps:
            if st == 0: run += 1
            else:
                if st >= 2 and run > best: best = run
                run = 0
        n2 = sum(1 for st in steps if st >= 2); n1 = sum(1 for st in steps if st == 1)
        print("    banding %-6s %4d px: steps of 1 level: %d, of 2+: %d, largest %d, longest flat run before a 2+ step: %d px" % (nm, len(seq), n1, n2, big, best))
