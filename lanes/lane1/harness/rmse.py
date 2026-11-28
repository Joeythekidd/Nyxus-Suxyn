#!/usr/bin/env python3
# rmse.py <dirA> <dirB> - lane 1 harness tool: per-image RMSE (0..100 % of full scale) and the count of
# pixels that differ by more than 8 counts in any channel, for every PNG present in both directories.
import sys, os, math
from PIL import Image, ImageChops
a, b = sys.argv[1], sys.argv[2]
for n in sorted(set(os.listdir(a)) & set(os.listdir(b))):
    if not n.endswith(".png"): continue
    A = Image.open(os.path.join(a, n)).convert("RGB"); B = Image.open(os.path.join(b, n)).convert("RGB")
    if A.size != B.size: print("%-34s size differs %s %s" % (n, A.size, B.size)); continue
    d = ImageChops.difference(A, B); h = d.histogram(); px = A.size[0] * A.size[1]
    sq = sum(h[c * 256 + v] * v * v for c in range(3) for v in range(256))
    rm = math.sqrt(sq / (3 * px)) / 255 * 100
    big = sum(1 for p in d.getdata() if max(p) > 8)
    bb = d.point(lambda v: 255 if v > 8 else 0).getbbox()
    print("%-34s RMSE %.3f %%  pixels >8: %7d  box %s" % (n, rm, big, bb))
