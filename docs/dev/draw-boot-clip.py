#!/usr/bin/env python3
"""draw-boot-clip.py THEME_DIR OUT_DIR [--meteor]: the boot theme's loop, twice, as 180 pictures of 1280x800 (25 a second).
Drawn by the rules of nyxus-earth.script itself. Then: ffmpeg -framerate 25 -i OUT_DIR/%03d.png -c:v libx264 -crf 20 -pix_fmt yuv420p clip-earth.mp4"""
import re, math, sys, pathlib
from multiprocessing import Pool
import numpy as np
from PIL import Image
T = pathlib.Path(sys.argv[1]); OUT = pathlib.Path(sys.argv[2]); src = (T/"nyxus-earth.script").read_text()
stars = [tuple(map(float, m)) for m in re.findall(r"sx\[\d+\]=([\d.]+);sy\[\d+\]=([\d.]+);sb\[\d+\]=([\d.]+);sp1\[\d+\]=([\d.]+);sp2\[\d+\]=([\d.]+);sk1\[\d+\]=([\d.]+);sk2\[\d+\]=([\d.]+);", src)]
assert len(stars) == 520, len(stars)
METEOR = "--meteor" in sys.argv      # left out of a clip that loops: it would cross the sky again and again
im = lambda n: np.asarray(Image.open(T/n).convert("RGBA")).astype(np.float32)/255
def over(c, s, x, y, op=1.0):
    h, w = s.shape[:2]; x0, y0 = max(x,0), max(y,0); x1, y1 = min(x+w,1920), min(y+h,1200)
    if x1 <= x0 or y1 <= y0: return
    p = s[y0-y:y1-y, x0-x:x1-x]; a = p[...,3:]*op; c[y0:y1, x0:x1] = p[...,:3]*a + c[y0:y1, x0:x1]*(1-a)
def op(s, ang):
    _,_,b,p1,p2,k1,k2 = s
    return b*(1-0.45*(0.65*(0.5+0.5*math.sin(p1+k1*ang))+0.35*(0.5+0.5*math.sin(p2+k2*ang))))
BG, RIM, WM, TG, MET, PX = (im(n) for n in ("bg.png","rim.png","wordmark.png","tagline.png","meteor.png","star-px.png"))
def frame(i):
    tick = 2*i; c = BG[...,:3]*BG[...,3:]
    for n, s in enumerate(stars):
        t = tick - ((tick - n) % 4)                     # the last tick this star was refreshed (a quarter per tick)
        over(c, PX, int(s[0]), int(s[1]), op(s, 2*math.pi*(t % 180)/180 if t > 0 else 0))
    if METEOR and 60 <= tick <= 90:
        p = (tick-60)/30; e = min(1, p/0.10)*(1-min(1, max(0, (p-0.55)/0.45)))
        over(c, MET, round(70+0.857*560*p-188), round(150+0.515*560*p-116), e)
    over(c, im("strips/s%03d.png" % (i % 90)), 0, 1000); over(c, RIM, 0, 820)
    over(c, WM, 510, 290); over(c, TG, 260, 434)
    r = Image.fromarray((c.clip(0,1)*255+.5).astype(np.uint8)); 
    if i == 0:
        d = np.abs(np.asarray(r).astype(int)-np.asarray(Image.open(T/"grub-splash.jpg").convert("RGB")).astype(int)); print("frame 0 against grub-splash: mean", d.mean().round(3), "max", d.max())
    r.resize((1280,800), Image.LANCZOS).save(OUT/("%03d.png" % i), compress_level=1)
if __name__ == "__main__":
    with Pool(5) as p: p.map(frame, range(180), 6)
