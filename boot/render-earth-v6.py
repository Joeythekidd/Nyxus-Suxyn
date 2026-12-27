#!/usr/bin/env python3
"""Nyxus boot+login set, v6 renderer (2026-12-02).
STARS = the starlight HEADLINER (quickshell/shaders/headliner.frag) ported to numpy, 1920x1200, dpr 1, uLook = (0.45,1,1).
EARTH = the v5 planet limb in black/silver monochrome (graphite planet, silver rim), same position, same rotation.
NYXUS (Michroma) + tagline from frame 0.
usage: render-earth-v6.py [--out DIR] [--greeter DIR] [--prev DIR]
 DIR   : Plymouth theme dir (bg.png strips/ rim.png wordmark.png tagline.png star-px.png dot.png grub-splash.jpg + stars.inc)
 greeter: earth.webp (rim over band, rows 820..1200, 90 frames @25fps), wordmark/tagline png."""
import numpy as np, cv2, argparse, os, math
from PIL import Image, ImageDraw, ImageFont
ap = argparse.ArgumentParser()
HERE = os.path.dirname(os.path.abspath(__file__))
ap.add_argument('--out', default=os.path.join(HERE, 'plymouth/nyxus-earth'))
ap.add_argument('--greeter', default=None)
ap.add_argument('--prev', default=os.path.expanduser('~/.nyxus/agent-state/scratch/boot-login-set-1202'))
ap.add_argument('--no-strips', action='store_true')
ap.add_argument('--still', action='store_true')
a = ap.parse_args()
OUT = a.out
SRC = os.path.join(HERE, '../quickshell/greeter/login-still.png')
W, H = 1920, 1200; EXT = 120; N = 90; DELTA = 0.30; Y0 = 1000
RY0, RY1 = 820, 1200            # rim/earth overlay rows (greeter earth.webp covers these)
rng = np.random.default_rng(7)
os.makedirs(OUT, exist_ok=True); os.makedirs(a.prev, exist_ok=True)

# ===================== STARS: headliner.frag, line for line, float32 =====================
f32 = np.float32
FIBRE = np.array([0.929412, 0.945098, 1.0], f32) * 255
def fract(x): return x - np.floor(x)
def h21(px, py):
    p3x = fract(px * f32(0.1031)); p3y = fract(py * f32(0.1031)); p3z = fract(px * f32(0.1031))
    d = p3x * (p3y + f32(33.33)) + p3y * (p3z + f32(33.33)) + p3z * (p3x + f32(33.33))
    p3x = p3x + d; p3y = p3y + d; p3z = p3z + d
    return fract((p3x + p3y) * p3z)
def lattice_stars(ca, sa, cell_ref, occ, seed, gaugeMul, scale, gauge):
    cs = f32(cell_ref * scale); inv = f32(1.0) / cs
    # enumerate cells covering the screen in this lattice's frame
    cor = np.array([[0, 0], [W, 0], [0, H], [W, H]], f32)
    prx = ca * cor[:, 0] - sa * cor[:, 1]; pry = sa * cor[:, 0] + ca * cor[:, 1]
    gx = np.arange(int(np.floor(prx.min() * inv)) - 1, int(np.floor(prx.max() * inv)) + 2, dtype=f32)
    gy = np.arange(int(np.floor(pry.min() * inv)) - 1, int(np.floor(pry.max() * inv)) + 2, dtype=f32)
    GX, GY = np.meshgrid(gx, gy); GX = GX.ravel(); GY = GY.ravel()
    occH = h21(GX + f32(seed), GY + f32(seed))
    k = occH < f32(occ); GX, GY, occH = GX[k], GY[k], occH[k]
    jx = fract(occH * f32(137.13)); jy = fract(occH * f32(289.71))
    crx = (GX + f32(0.10) + f32(0.80) * jx) * cs; cry = (GY + f32(0.10) + f32(0.80) * jy) * cs
    cdx = np.floor(ca * crx + sa * cry) + f32(0.5); cdy = np.floor(-sa * crx + ca * cry) + f32(0.5)
    # centre must be on screen; fc.y = H - (row + .5)  (qt_TexCoord0.y runs top->bottom, shader flips it)
    col = (cdx - 0.5).astype(int); row = (H - 1 - (np.floor(cdy))).astype(int)
    ok = (col >= 0) & (col < W) & (row >= 0) & (row < H)
    r = max(gauge * gaugeMul, 1.0) - 0.5
    assert r * r < 1.0, 'neighbour pixels would be hit: stars are not single pixels'
    GXo, GYo = GX[ok], GY[ok]
    idv = h21(GXo * f32(7.31) + f32(seed) + f32(1.7), GYo * f32(7.31) + f32(seed) + f32(1.7))
    bri = f32(0.62) + f32(0.38) * (f32(1) - idv * idv)
    rate = f32(1.60) + f32(3.80) * h21(GXo * f32(1.93) + f32(seed) + f32(4.1), GYo * f32(1.93) + f32(seed) + f32(4.1))
    phase = f32(6.28318) * h21(GXo * f32(3.77) + f32(seed) + f32(8.7), GYo * f32(3.77) + f32(seed) + f32(8.7))
    return col[ok], row[ok], bri, rate, phase
def make_stars():
    scale = H / 1080.0; gauge = max(1.0, math.floor(scale + 0.5)) * 1.0
    dens = 1.0
    spec = [(0.986286, 0.164990, 31.0, 0.42, 907.0, 0.74), (1.0, 0.0, 47.0, 0.50, 3.0, 0.88),
            (0.918313, 0.395856, 71.0, 0.66, 61.0, 1.00), (0.611374, 0.791341, 109.0, 0.82, 137.0, 1.16),
            (0.325568, 0.945519, 157.0, 0.90, 401.0, 1.34)]
    cols = []; rows = []; bris = []; rates = []; phs = []
    for ca, sa, cell, occ, seed, gm in spec:
        c, r, b, ra, p = lattice_stars(f32(ca), f32(sa), cell, occ * dens, seed, gm, scale, gauge)
        cols.append(c); rows.append(r); bris.append(b); rates.append(ra); phs.append(p)
    return [np.concatenate(x) for x in (cols, rows, bris, rates, phs)]
sc_, sr_, sbri, srate, sph = make_stars()
NSTAR = len(sc_)
TW = 0.45
LOOP_T = N / 25.0                                    # 3.6 s: the Earth loop; twinkle loops with it
k1 = np.clip(np.rint(srate * LOOP_T / (2 * np.pi)), 1, 3).astype(int)     # whole cycles per loop
k2 = np.rint(1.618034 * k1).astype(int)
def tw_at(tt):                                       # twinkle factor at loop time tt (s), quantised-rate version
    w = 2 * np.pi / LOOP_T
    A = 0.5 + 0.5 * np.sin(sph + k1 * w * tt); B = 0.5 + 0.5 * np.sin(sph * 2.3 + k2 * w * tt)
    return 1.0 - TW * (0.65 * A + 0.35 * B)
def tw_live(tt):                                     # exactly the live shader
    A = 0.5 + 0.5 * np.sin(srate * tt + sph); B = 0.5 + 0.5 * np.sin(srate * 1.618034 * tt + sph * 2.3)
    return 1.0 - TW * (0.65 * A + 0.35 * B)
# twinkling subset = the brightest 520 (they carry the visible sparkle; the rest are baked, static)
NTW = 520
order = np.argsort(-sbri, kind='stable'); tw_idx = np.sort(order[:NTW]); st_mask = np.ones(NSTAR, bool); st_mask[tw_idx] = False
def stars_img(tt, only=None):
    v = np.zeros((H, W), np.float32)
    val = sbri * tw_at(tt)
    sel = np.arange(NSTAR) if only is None else only
    np.add.at(v, (sr_[sel], sc_[sel]), val[sel])
    return np.minimum(v, 1.0)
print('stars', NSTAR, 'twinkling', NTW)

# ===================== EARTH, silver =====================
s = cv2.imread(SRC, 0).astype(np.float32)
top = np.roll(s[:EXT][::-1], 700, axis=1); G = np.vstack([top, s])
G[EXT-6:EXT+6] = cv2.GaussianBlur(G, (0, 0), 1.2)[EXT-6:EXT+6]*0.5 + G[EXT-6:EXT+6]*0.5
def limb(x):
    t = np.clip((x-960)/1300, -1, 1); return 900+EXT+270*(1-np.sqrt(1-t*t))
yy, xx = np.mgrid[Y0:H, 0:W].astype(np.float32)
d = yy - limb(xx); mask = np.clip(d/1.8+0.5, 0, 1)
cx, cy, rx, ry = 960.0, 961.0+EXT, 980.0, 330.0
px = (xx-cx)/rx; py = (yy-cy)/ry; r = np.hypot(px, py)
prof = np.clip((1.05-r)/0.55, 0, 1); prof = prof*prof*(3-2*prof)
def rot(phi):
    ang = phi*prof; c, sn = np.cos(ang), np.sin(ang)
    qx = px*c+py*sn; qy = -px*sn+py*c
    return cv2.remap(G, (qx*rx+cx).astype(np.float32), (qy*ry+cy).astype(np.float32), cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT)
static = G[Y0:H]
def band_lum(k):
    w = k/N
    p = (1-w)*rot(DELTA*w)+w*rot(DELTA*(w-1))
    return np.ascontiguousarray((p*mask+static*(1-mask)).astype(np.float32))
# graphite: swirl kept (subtle), overall dark, soft knee so the highlights never go chalky
EYE = np.exp(-(((xx-953)/150)**2+((yy-1082)/42)**2))
WING = np.clip(1-np.abs(xx-960)/1250, 0, 1)
SHADE = (0.74+0.36*WING)*(1+0.16*EYE)
def graphite(L):
    t = np.clip(L/255, 0, 1)
    v = (t*SHADE)**1.5*0.98
    return 1 + 178*(1-np.exp(-1.25*v))                  # a soft shoulder: the crests keep their threads
dn = (rng.random((H-Y0, W))+rng.random((H-Y0, W))-1).astype(np.float32)
DITH = float(os.environ.get('V6_DITHER','0.6'))
NG = 200                                             # grey levels 0..199, 200 = transparent, 201..203 = black @ 25/50/75 % (limb AA)
TRI = 200
def to_index(L):
    STEP = int(os.environ.get('V6_STEP','2')); gv = graphite(L)*(NG-1)/255
    g = np.clip(np.rint((gv+dn*DITH*STEP)/STEP)*STEP, 0, NG-1).astype(np.int32)
    al = mask
    idx = np.where(al <= 0.12, TRI, np.where(al < 0.38, 201, np.where(al < 0.63, 202, np.where(al < 0.88, 203, g))))
    return idx.astype(np.uint8)
LK = [0, .05, .13, .24, .36, .50, .66, 1]
LC = np.array([[0,0,0],[14,3,7],[40,9,20],[86,20,40],[136,40,50],[186,82,68],[232,160,122],[255,244,234]], np.float32)
pal = np.zeros((256, 3), np.uint8); lv = np.linspace(0, 1, NG)
pal[:NG] = np.rint(np.stack([np.interp(lv, LK, LC[:, i]) for i in range(3)], 1))
palA = np.full(256, 255, np.uint8); palA[TRI] = 0; palA[201] = 64; palA[202] = 128; palA[203] = 192
def idx_rgba(ix):
    return np.dstack([pal[ix], palA[ix]]).astype(np.uint8)

# rim (silver-white, neutral)
y2, x2 = np.mgrid[RY0:RY1, 0:W].astype(np.float32)
d2 = y2-limb(x2)
u = np.abs(x2-960)
sun = np.exp(-(u/250)**2); mid = np.exp(-(u/620)**2); far = 0.26+0.74*np.exp(-(u/900)**2)
up = np.clip(-d2, 0, None); dnw = np.clip(d2, 0, None); air = d2 < 0
def lay(img, a_, col):                                  # light adds up; kept as colour x coverage until the end
    return img + a_[..., None]*np.array(col, np.float32)/255
E = np.zeros(d2.shape+(3,), np.float32)
E = lay(E, 1.00*np.exp(-np.abs(d2-1.0)/1.25)*(0.30+0.70*mid), (238, 118, 98))                    # the line itself
E = lay(E, 0.95*np.exp(-np.abs(d2-0.5)/2.6)*sun, (255, 246, 236))                      # its white heart
E = lay(E, 0.62*np.exp(-up/9)*air*mid, (236, 142, 104))                                # copper close to the edge
E = lay(E, 0.40*np.exp(-up/30)*air*(0.25*far+0.75*mid), (176, 58, 66))                 # rose copper
E = lay(E, 0.34*np.exp(-up/78)*air*(0.35*far+0.65*mid), (124, 24, 56))                 # wine
E = lay(E, 0.16*np.exp(-np.hypot(u/2.3, up)/88)*air, (190, 74, 70))                    # the glow over the rising light
E = lay(E, 0.55*np.exp(-dnw/7)*(d2 >= 0)*mid, (255, 176, 134))                         # light grazing the ground
E = lay(E, 0.30*np.exp(-dnw/26)*(d2 >= 0)*(0.3*far+0.7*mid), (190, 74, 66))
E *= (np.clip((y2-RY0)/120, 0, 1)**2*np.clip((200-d2)/80, 0, 1))[..., None]
E = 1-np.exp(-1.18*E)                                                                  # soft shoulder, never clipped flat
al = E.max(2); rc = E/np.maximum(al, 1e-5)[..., None]*255
rc = np.where(al[..., None] < 0.004, np.array([118, 26, 62], np.float32), rc)
rim_rgba = np.dstack([np.clip(np.rint(rc), 0, 255), np.clip(np.rint(al*255+((rng.random(al.shape)+rng.random(al.shape)-1)*0.9)), 0, 255)]).astype(np.uint8)
rimH = RY1 - RY0
rimA = rim_rgba[..., 3:4].astype(np.float32)/255; rimC = rim_rgba[..., :3].astype(np.float32)

# ===================== wordmark + tagline (Michroma) =====================
SS = 4; WW, WH = 900, 160; WMX = (W-WW)//2; CAP = 68; WCY = 370; WMY = WCY-WH//2
FP = os.path.join(HERE, 'fonts/Michroma-Regular.ttf')
f0 = ImageFont.truetype(FP, 200); bb = f0.getbbox('N'); capr = (bb[3]-bb[1])/200
def tracked(text, cap_px, trk_em, canvas_w, canvas_h):
    fnt = ImageFont.truetype(FP, int(round(cap_px*SS/capr))); trk = trk_em*fnt.size
    t = Image.new('L', (canvas_w*SS, canvas_h*SS), 0); dr = ImageDraw.Draw(t); x = 0.0
    for c in text:
        dr.text((200*SS+x, canvas_h*SS//2), c, font=fnt, fill=255, anchor='ls'); x += fnt.getlength(c)+trk
    big = np.asarray(t, np.float32)/255
    yz, xz = np.nonzero(big > 0.05)
    sx = (canvas_w*SS/2)-(xz.min()+xz.max()+1)/2; sy = (canvas_h*SS/2)-(yz.min()+yz.max()+1)/2
    sx = int(round(sx/SS))*SS; sy = int(round(sy/SS))*SS
    big = np.roll(np.roll(big, sx, 1), sy, 0)
    return cv2.resize(big, (canvas_w, canvas_h), interpolation=cv2.INTER_AREA)
txt = tracked('NYXUS', CAP, 0.30, WW, WH)
glow = cv2.GaussianBlur(txt, (0, 0), 7)*0.20
wa = np.clip(txt+glow*(1-txt), 0, 1)
wc = np.array([242, 242, 242], np.float32); gc = np.array([200, 200, 200], np.float32)
gm = np.clip(glow/(txt+glow+1e-6), 0, 1)[..., None]
wm = np.dstack([np.rint(wc*(1-gm)+gc*gm), np.rint(wa*255)]).astype(np.uint8)
TGW, TGH = 1400, 56; TGX = (W-TGW)//2; TGCY = 462; TGY = TGCY-TGH//2    # ink centre ~54 px under NYXUS's baseline
tg = tracked('WELCOME TO THE SHADOW NETWORK OF THE UNIVERSE', 12.5, 0.30, TGW, TGH)
tgc = np.array([200, 203, 208], np.float32)
tag = np.dstack([np.repeat(tgc[None, None], TGH, 0).repeat(TGW, 1), np.rint(np.clip(tg*0.95, 0, 1)*255)[..., None]]).astype(np.uint8)
dot = np.zeros((32, 32, 4), np.uint8); yy_, xx_ = np.mgrid[:32, :32]; rr = np.hypot(xx_-15.5, yy_-15.5)
da = np.clip((9-rr)/1.6, 0, 1); dg = np.exp(-rr/6)*0.35
dot[..., :3] = wc.astype(np.uint8); dot[..., 3] = np.rint(np.clip(da+dg*(1-da), 0, 1)*255)

# ===================== boot shooting star (one streak sprite, pre-rendered at its angle) =====================
MET_ANG = math.radians(31.0)                 # down-right; crosses the empty upper-left sky, ends left of NYXUS
MET_START = (70.0, 150.0); MET_TRAVEL = 560.0; MET_TRAIL = 210.0
mdir = np.array([math.cos(MET_ANG), math.sin(MET_ANG)], np.float32)
PADM = 8
MW = int(abs(mdir[0])*MET_TRAIL)+2*PADM+1; MH = int(abs(mdir[1])*MET_TRAIL)+2*PADM+1
hx, hy = MW-1-PADM, MH-1-PADM                # head pixel inside the sprite (dir is down-right)
yy_m, xx_m = np.mgrid[0:MH, 0:MW].astype(np.float32)
tailp = np.array([hx, hy], np.float32) - mdir*MET_TRAIL
along = np.clip((xx_m-tailp[0])*mdir[0]+(yy_m-tailp[1])*mdir[1], 0, MET_TRAIL)
perp = np.hypot(xx_m-(tailp[0]+mdir[0]*along), yy_m-(tailp[1]+mdir[1]*along)); af = along/MET_TRAIL
sig = 1.15*(0.45+0.55*af)
streak = np.exp(-perp**2/(2*sig**2))*af**1.7
hd = np.hypot(xx_m-hx, yy_m-hy)
mcol = (np.array([176, 58, 66], np.float32)*(1-af[..., None])+np.array([255, 244, 232], np.float32)*af[..., None])
mal = np.clip(streak*0.9+np.exp(-hd**2/(2*1.4**2))*1.0+np.exp(-hd**2/(2*1.4**2*22))*0.12, 0, 1)
mimg = np.dstack([np.clip(mcol+np.exp(-hd**2/(2*1.4**2))[..., None]*60, 0, 255), mal*255]).astype(np.uint8)
Image.fromarray(mimg, 'RGBA').save(f'{OUT}/meteor.png', optimize=True)
# ===================== composite (what the Plymouth script shows) =====================
def compose(ix, tt=0.0, with_text=True, meteor=None):
    im = np.zeros((H, W, 3), np.float32)
    v = np.zeros((H, W), np.float32)
    np.add.at(v, (sr_[st_mask], sc_[st_mask]), (sbri*tw_at(0.0))[st_mask])        # baked static stars at t=0
    np.add.at(v, (sr_[tw_idx], sc_[tw_idx]), (sbri*tw_at(tt))[tw_idx])              # twinkling stars
    im += np.minimum(v, 1.0)[..., None]*FIBRE
    bl = idx_rgba(ix).astype(np.float32); A = bl[..., 3:4]/255
    im[Y0:] = im[Y0:]*(1-A)+bl[..., :3]*A
    A = rimA; im[RY0:RY1] = im[RY0:RY1]*(1-A)+rimC*A
    if with_text:
        A = wm[..., 3:4]/255; im[WMY:WMY+WH, WMX:WMX+WW] = im[WMY:WMY+WH, WMX:WMX+WW]*(1-A)+wm[..., :3]*A
        A = tag[..., 3:4]/255; im[TGY:TGY+TGH, TGX:TGX+TGW] = im[TGY:TGY+TGH, TGX:TGX+TGW]*(1-A)+tag[..., :3]*A
    if meteor is not None:                       # meteor = progress 0..1 (preview only; frame 0 has none)
        env = min(1, meteor/0.10)*(1-min(1, max(0, (meteor-0.55)/0.45)))
        hxs = int(MET_START[0]+mdir[0]*MET_TRAVEL*meteor)-hx; hys = int(MET_START[1]+mdir[1]*MET_TRAVEL*meteor)-hy
        A = (mimg[..., 3:4]/255.0)*env; sub = im[hys:hys+MH, hxs:hxs+MW]
        sub[:] = sub*(1-A)+mimg[..., :3]*A
    return np.clip(np.rint(im), 0, 255).astype(np.uint8)

# ===================== write =====================
frames_ix = {}
for k in (range(N) if not a.still else [0]):
    ix = to_index(band_lum(k)); frames_ix[k] = ix
    if not a.no_strips:
        os.makedirs(f'{OUT}/strips', exist_ok=True)
        im = Image.fromarray(ix, 'P'); im.putpalette(pal.flatten().tolist())
        im.info['transparency'] = bytes(palA.tolist())
        im.save(f'{OUT}/strips/s{k:03d}.png', optimize=True, transparency=bytes(palA.tolist()))
# static bg: baked stars only (true black elsewhere)
bgv = np.zeros((H, W), np.float32)
np.add.at(bgv, (sr_[st_mask], sc_[st_mask]), (sbri*tw_at(0.0))[st_mask])
bg = np.clip(np.rint(np.minimum(bgv, 1.0)[..., None]*FIBRE), 0, 255).astype(np.uint8)
Image.fromarray(bg).save(f'{OUT}/bg.png', optimize=True)
Image.fromarray(rim_rgba, 'RGBA').save(f'{OUT}/rim.png', optimize=True)
Image.fromarray(wm, 'RGBA').save(f'{OUT}/wordmark.png', optimize=True)
Image.fromarray(tag, 'RGBA').save(f'{OUT}/tagline.png', optimize=True)
Image.fromarray(dot, 'RGBA').save(f'{OUT}/dot.png', optimize=True)
Image.fromarray(np.array([[[237, 241, 255, 255]]], np.uint8), 'RGBA').save(f'{OUT}/star-px.png')
f0img = compose(frames_ix[0])
Image.fromarray(f0img).save(f'{OUT}/grub-splash.jpg', quality=93, optimize=True, subsampling=0)
Image.fromarray(f0img).save(f'{a.prev}/frame0-v6.png')
Image.fromarray(f0img).save(f'{a.prev}/preview-boot-v6.png')
Image.fromarray(compose(frames_ix[0], 0.0, True, 0.45)).save(f'{a.prev}/preview-boot-v6-meteor.png')
jp = np.asarray(Image.open(f'{OUT}/grub-splash.jpg').convert('RGB')).astype(np.float32)
print('grub-splash vs frame0 composite: mean abs diff = %.4f (0-255 scale), max %d' % (np.abs(jp-f0img).mean(), np.abs(jp-f0img).max()))
if a.still: raise SystemExit(0)
# script star table (twinkling stars only)
with open(f'{OUT}/stars.inc', 'w') as fh:
    fh.write(f'NSTAR = {NTW};\n')
    for n, i in enumerate(tw_idx):
        fh.write(f'sx[{n}]={sc_[i]};sy[{n}]={sr_[i]};sb[{n}]={sbri[i]:.3f};sp1[{n}]={sph[i]:.3f};sp2[{n}]={sph[i]*2.3:.3f};sk1[{n}]={k1[i]};sk2[{n}]={k2[i]};\n')
tpl = open(os.path.join(HERE, 'nyxus-earth.script.tpl')).read()
open(f'{OUT}/nyxus-earth.script', 'w').write(tpl.replace('#STARS#', open(f'{OUT}/stars.inc').read()))
os.remove(f'{OUT}/stars.inc')
Image.fromarray(compose(frames_ix[0], 0.0, False)).save(f'{a.prev}/still-notext.png')
# contact sheet of 6 frames (bottom 300 rows) + twinkle strip
sel = [0, 15, 30, 45, 60, 75]
cs = [Image.fromarray(compose(frames_ix[k], k/25.0)).crop((0, 900, W, H)).resize((960, 150), Image.LANCZOS) for k in sel]
sheet = Image.new('RGB', (960, 156*6), (20, 20, 20))
for i, c in enumerate(cs): sheet.paste(c, (0, i*156))
sheet.save(f'{a.prev}/contact-v6.png')

WQ = int(os.environ.get('V6_WEBPQ','94'))
# ---- greeter earth: rim over band, premultiplied-correct, rows RY0..H, animated webp
if a.greeter:
    os.makedirs(a.greeter, exist_ok=True)
    fr = []
    for k in range(N):
        bl = idx_rgba(frames_ix[k]).astype(np.float32)           # rows Y0..H
        Ab = np.zeros((rimH, W, 1), np.float32); Cb = np.zeros((rimH, W, 3), np.float32)
        Ab[Y0-RY0:] = bl[..., 3:4]/255; Cb[Y0-RY0:] = bl[..., :3]
        Ao = rimA+Ab*(1-rimA)
        Co = (rimC*rimA+Cb*Ab*(1-rimA))/np.maximum(Ao, 1e-6)
        fr.append(Image.fromarray(np.dstack([np.rint(Co), np.rint(Ao*255)]).astype(np.uint8), 'RGBA'))
    fr[0].save(f'{a.greeter}/earth.webp', save_all=True, append_images=fr[1:], duration=40, loop=0,
               lossless=(WQ==0), quality=(WQ or 100), alpha_quality=100, method=4, kmin=1, kmax=1)
    Image.fromarray(wm, 'RGBA').save(f'{a.greeter}/nyxus-wordmark.png', optimize=True)
    Image.fromarray(tag, 'RGBA').save(f'{a.greeter}/nyxus-tagline.png', optimize=True)
    print('greeter earth.webp', os.path.getsize(f'{a.greeter}/earth.webp')/1e6, 'MB')
print('done')
