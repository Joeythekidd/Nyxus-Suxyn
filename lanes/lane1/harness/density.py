#!/usr/bin/env python3
# density.py <SetDiscArt.js> <gen.json from generator/discfit-gen.js> <SetIcons.js> [px] (harness review tool, round 4):
# how SOLID each disc glyph reads at the disc tier: ink / convex-hull area as drawn (with SetIcons.DISC_FIT), rasterised
# with rsvg-convert at px (device) for the 64-unit box. Not a pass / fail: a list to look at (R4Dense.qml shows them).
import re, sys, json, subprocess, io, numpy as np
from PIL import Image
from scipy.spatial import ConvexHull
from matplotlib.path import Path
art_js, gen_json, icons_js = sys.argv[1:4]; PX = int(sys.argv[4]) if len(sys.argv) > 4 else 48
ART = json.loads(re.search(r"var ART = (\{.*?\});\n", open(art_js).read(), re.S).group(1)); GEN = json.load(open(gen_json))
FIT = json.loads(re.search(r"var DISC_FIT = (\{.*?\});", open(icons_js).read(), re.S).group(1))
def raster(m):
    m = re.sub(r'@[A-Z0-9]+@', '#ffffff', m); m = re.sub(r'#[0-9a-fA-F]{6}\b', '#ffffff', m); m = re.sub(r'\sopacity="[^"]*"', '', m)
    svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="%d" height="%d">%s</svg>' % (PX, PX, m)
    png = subprocess.run(["rsvg-convert", "-w", str(PX), "-h", str(PX)], input=svg.encode(), capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(png)).convert("RGBA"))[:, :, 3].astype(float) / 255.0
def div(m, s): return re.sub(r'stroke-width="([\d.]+)"', lambda x: 'stroke-width="%.4f"' % (float(x.group(1)) / s), m)
def markup(key):
    kind, n = key.split(":", 1); s, dx, dy = FIT.get(key, [1, 0, 0])
    if kind == "art": return '<g transform="translate(%s %s) translate(32 32) scale(%s) translate(-32 -32)">%s</g>' % (dx, dy, s, div(ART[n], s))
    return ('<g transform="translate(%s %s) scale(%s) translate(-12 -12)" fill="none" stroke="#fff" stroke-width="%s" stroke-linecap="round" '
            'stroke-linejoin="round">%s</g>') % (32 + dx, 32 + dy, 1.72 * s, 2.44 / s, GEN[n])
out = []
for key in ["art:" + n for n in ART] + ["gen:" + n for n in GEN]:
    a = raster(markup(key)); ys, xs = np.nonzero(a > 0.5)
    if len(xs) < 3: continue
    pts = np.c_[xs, ys]; hull = ConvexHull(pts)
    yy, xx = np.mgrid[0:PX, 0:PX]; inside = Path(pts[hull.vertices]).contains_points(np.c_[xx.ravel(), yy.ravel()]).reshape(PX, PX)
    dens = a[inside].sum() / max(1, inside.sum())
    out.append((dens, key))
for d, k in sorted(out, reverse=True): print("%.3f %s" % (d, k))
