#!/usr/bin/env python3
"""Nyxus Earth v4 renderer.  Native 1920x1200 scene, same planet / same swirl as the greeter still.
usage: render-earth-frames.py --look colour|bw [--out DIR] [--preview-only]
Outputs into DIR (default boot/plymouth/nyxus-earth): bg.png strips/sNNN.png (8-bit palette, band only)
rim.png (static atmosphere overlay) wordmark.png dot.png.   Preview stills go to --prev."""
import numpy as np, cv2, argparse, os, math
from PIL import Image, ImageDraw, ImageFont, ImageFilter
ap=argparse.ArgumentParser()
ap.add_argument('--look',default='colour',choices=['colour','bw'])
ap.add_argument('--out',default=None)
ap.add_argument('--prev',default=os.path.expanduser('~/.nyxus/agent-state/scratch/boot-earth-1202'))
ap.add_argument('--preview-only',action='store_true')
a=ap.parse_args()
HERE=os.path.dirname(os.path.abspath(__file__))
OUT=a.out or os.path.join(HERE,'plymouth/nyxus-earth')
SRC=os.path.join(HERE,'../quickshell/greeter/login-still.png')
COL=a.look=='colour'
W,H=1920,1200; EXT=120; N=90; DELTA=0.30   # swirl = steady rotation, see rot()
Y0=1000                      # animated band rows Y0..H
rng=np.random.default_rng(7)

# ---- canvas: original 1080 rows pushed down 120, sky extended on top (flipped+rolled star rows)
s=cv2.imread(SRC,0).astype(np.float32)
top=np.roll(s[:EXT][::-1],700,axis=1)
G=np.vstack([top,s])
# soften the seam
G[EXT-6:EXT+6]=cv2.GaussianBlur(G,(0,0),1.2)[EXT-6:EXT+6]*0.5+G[EXT-6:EXT+6]*0.5

# ---- static limb (original ellipse fitted to the still, +EXT)
xs=np.arange(W,dtype=np.float32)
def limb(x): 
    t=np.clip((x-960)/1300,-1,1); return 900+EXT+270*(1-np.sqrt(1-t*t))
yy,xx=np.mgrid[Y0:H,0:W].astype(np.float32)
d=yy-limb(xx)                       # >0 inside the planet
mask=np.clip(d/1.8+0.5,0,1)

# ---- swirl warp (same maths as v1, shifted by EXT)
cx,cy,rx,ry=960.0,961.0+EXT,980.0,330.0
px=(xx-cx)/rx; py=(yy-cy)/ry; r=np.hypot(px,py)
# Steady angular motion about the vortex centre, no radial term: a (near-)rigid rotation of the core
# (profile 1 inside r=0.5, easing to 0 at r=1.05) -- NOT a growing twist.  Loop = two layers DELTA apart
# dissolved linearly over the cycle, both turning the same way, so frame N == frame 0 exactly.
prof=np.clip((1.05-r)/0.55,0,1); prof=prof*prof*(3-2*prof)
def rot(phi):
    ang=phi*prof; c,sn=np.cos(ang),np.sin(ang)
    qx=px*c+py*sn; qy=-px*sn+py*c
    return cv2.remap(G,(qx*rx+cx).astype(np.float32),(qy*ry+cy).astype(np.float32),cv2.INTER_CUBIC,borderMode=cv2.BORDER_REFLECT)
static=G[Y0:H]
def band_lum(k):
    w=k/N
    p=(1-w)*rot(DELTA*w)+w*rot(DELTA*(w-1))
    return np.ascontiguousarray((p*mask+static*(1-mask)).astype(np.float32))

# ---- colour science
def ramp(stops,t):
    ts=[q[0] for q in stops]; return np.stack([np.interp(t,ts,[q[i+1] for q in stops]) for i in range(3)],-1)
SURF=[(0,1,3,8),(.10,3,8,30),(.30,9,27,98),(.55,26,68,182),(.80,104,158,240),(1,224,238,255)]   # deep ocean blue
SURT=[(0,1,3,9),(.10,10,6,32),(.30,36,18,100),(.55,82,48,162),(.80,150,122,230),(1,236,234,255)]  # violet/plum arms (v5, was teal)
NA=96; NB=96; TR=192; WB=193; NW=63
def mkramp(st):
    tt=np.linspace(0,1,NA); out=ramp(st,tt)
    Lr=(tt**(1/0.92))*255; skyc=np.array([1.5,3.5,9],np.float32)+Lr[:,None]*np.array([0.87,0.92,0.97],np.float32)
    sm=np.clip((Lr-14)/40,0,1); sm=(sm*sm*(3-2*sm))[:,None]; return skyc*(1-sm)+out*sm
if COL:
    pal=np.zeros((256,3),np.float32)
    pal[:NA]=mkramp(SURF); pal[NA:NA+NB]=mkramp(SURT)
    lamber=np.array([217,107,60],np.float32); base=np.array([4,13,34],np.float32)
    for k in range(NW):
        t=(k/(NW-1))**0.8; pal[WB+k]=base*(1-t)+lamber*t
else:
    pal=np.repeat(np.linspace(0,255,256,dtype=np.float32)[:,None],3,1)
dn=(rng.random((H-Y0,W))+rng.random((H-Y0,W))-1).astype(np.float32)   # fixed triangular dither (no flicker)
dsel=rng.random((H-Y0,W)).astype(np.float32)
def to_index(L):
    if not COL: return np.clip(np.rint(L+dn*0.9),0,255).astype(np.uint8)  # bw strips are opaque; sky rows identical to bg
    t=np.clip(L/255,0,1)**0.92
    idx=np.clip(np.rint(t*(NA-1)+dn*0.9),0,NA-1)
    # teal where the water is bright (shallow swirl arms), deep blue elsewhere; dithered select, no contours
    tl=np.clip((cv2.GaussianBlur(L,(0,0),26)-40)/90,0,1); tl=tl*tl*(3-2*tl)
    idx=idx+NA*(dsel<tl*0.50)
    hp=L-cv2.GaussianBlur(L,(0,0),2.5)
    dark=np.clip((70-cv2.GaussianBlur(L,(0,0),6))/45,0,1)
    lt=np.clip((hp-9)/38,0,1)*dark*mask*np.clip((d-6)/14,0,1)
    li=np.rint(lt*(NW-1)).astype(np.int32)
    idx=np.where(li>2,WB+li,idx)
    idx=np.where(mask<=0,TR,idx)
    return idx.astype(np.uint8)
def idx_rgb(ix): return pal[ix]
def band_over(ix):
    rgb=idx_rgb(ix) if COL else np.repeat(ix[...,None].astype(np.float32),3,2)
    if COL: rgb=np.where((ix==TR)[...,None],bg.astype(np.float32)[Y0:],rgb)
    return rgb

# ---- sky (static, full canvas) colour
def sky_rgb(L):
    if not COL: return np.repeat(L[...,None],3,2)
    L=np.ascontiguousarray(L,dtype=np.float32); hz=cv2.GaussianBlur(L,(0,0),22)
    star=(L/255)[...,None]*np.array([0.92,0.94,1.0],np.float32)*255
    hazec=np.clip(hz/60,0,1.2)[...,None]*np.array([9,27,82],np.float32)+np.clip((hz-14)/60,0,1)[...,None]*np.array([13,1,20],np.float32)  # blue-violet haze + plum dust
    core=np.clip((hz-18)/50,0,1)[...,None]*np.array([34,12,18],np.float32)  # faint plum-warm galactic core
    return np.array([1.5,3.5,9],np.float32)+star*0.97+(hazec+core)*0.80   # Milky Way pulled back ~20% (v4: a hint)
dnb=(rng.random((H,W,1))+rng.random((H,W,1))-1).astype(np.float32)
def q8(x): return np.clip(np.rint(x+dnb*0.9),0,255).astype(np.uint8)

bg_rgb=sky_rgb(G)
f0=band_lum(0); f0rgb=idx_rgb(to_index(f0)) if COL else np.repeat(f0[...,None],3,2)
bg_rgb[Y0:]=np.where((mask>0)[...,None],f0rgb,bg_rgb[Y0:])
bg=q8(bg_rgb)

# ---- rim / atmosphere overlay (static RGBA), rows RY0..RY1
RY0,RY1=820,1160
y2,x2=np.mgrid[RY0:RY1,0:W].astype(np.float32)
d2=y2-limb(x2)
cosf=0.30+0.70*np.exp(-((x2-960)/760)**2)
outer=0.17*np.exp(-np.clip(-d2,0,None)/34)*(d2<0)+0.07*np.exp(-np.clip(-d2,0,None)/95)*(d2<0)
line=1.0*np.exp(-np.abs(d2-1.0)/1.25)
inner=0.34*np.exp(-np.clip(d2,0,None)/15)*(d2>=0)
al=np.clip((outer+line+inner)*cosf,0,1)
al*=np.clip((y2-RY0)/90,0,1)**2*np.clip((200-d2)/80,0,1)
if COL:
    c0=np.array([64,128,255],np.float32); c1=np.array([200,226,255],np.float32)
else:
    c0=np.array([205,205,205],np.float32); c1=np.array([250,250,250],np.float32)
f=np.clip(line*cosf/0.9,0,1)[...,None]
rc=c0*(1-f)+c1*f
rim_rgba=np.dstack([np.clip(np.rint(rc),0,255),np.clip(np.rint(al*255+((rng.random(al.shape)-.5)*0.9)),0,255)]).astype(np.uint8)

# ---- brand lockup: the word NYXUS only, Michroma (OFL, boot/fonts), wide tracking, ink-centred
SS=4; WW,WH=900,160; WMX=(W-WW)//2
CAP=68                                  # cap height in px at 1x (~6.2% of 1200)
WCY=370                                 # ink centre row: middle of the dark sky above the Milky Way
WMY=WCY-WH//2
FP=os.path.join(HERE,'fonts/Michroma-Regular.ttf')
f0=ImageFont.truetype(FP,200); bb=f0.getbbox('N'); capr=(bb[3]-bb[1])/200
fnt=ImageFont.truetype(FP,int(round(CAP*SS/capr)))
word='NYXUS'; trk=0.30*fnt.size
t=Image.new('L',(WW*SS,WH*SS),0); dr=ImageDraw.Draw(t)
x=0.0
for c in word:
    dr.text((200*SS+x,WH*SS//2),c,font=fnt,fill=255,anchor='ls'); x+=fnt.getlength(c)+trk
big=np.asarray(t,np.float32)/255
yz,xz=np.nonzero(big>0.05)
sx=(WW*SS/2)-(xz.min()+xz.max()+1)/2; sy=(WH*SS/2)-(yz.min()+yz.max()+1)/2
sx=int(round(sx/SS))*SS; sy=int(round(sy/SS))*SS      # whole 1x pixels
big=np.roll(np.roll(big,sx,1),sy,0)
txt=cv2.resize(big,(WW,WH),interpolation=cv2.INTER_AREA)
glow=cv2.GaussianBlur(txt,(0,0),7)*0.20
wa=np.clip(txt+glow*(1-txt),0,1)
wc=np.array([226,238,250] if COL else [242,242,242],np.float32); gc=np.array([110,170,230] if COL else [200,200,200],np.float32)
gm=np.clip(glow/(txt+glow+1e-6),0,1)[...,None]
wrgb=wc*(1-gm)+gc*gm
wm=np.dstack([np.rint(wrgb),np.rint(wa*255)]).astype(np.uint8)
# ---- password dot (glyph only)
dot=np.zeros((32,32,4),np.uint8); yy_,xx_=np.mgrid[:32,:32]; rr=np.hypot(xx_-15.5,yy_-15.5)
da=np.clip((9-rr)/1.6,0,1)*1.0; dg=np.exp(-rr/6)*0.35
dot[...,:3]=(wc).astype(np.uint8); dot[...,3]=np.rint(np.clip(da+dg*(1-da),0,1)*255)

# ---- compose a preview frame exactly like the script does
def compose(band_rgb,wmop):
    im=bg_rgb.copy() if False else bg.astype(np.float32)
    im[Y0:]=band_rgb
    A=rim_rgba[...,3:4]/255; im[RY0:RY1]=im[RY0:RY1]*(1-A)+rim_rgba[...,:3]*A
    if wmop>0:
        A=wm[...,3:4]/255*wmop; x0=WMX
        im[WMY:WMY+WH,x0:x0+WW]=im[WMY:WMY+WH,x0:x0+WW]*(1-A)+wm[...,:3]*A
    return Image.fromarray(np.clip(np.rint(im),0,255).astype(np.uint8))
os.makedirs(a.prev,exist_ok=True)
tag='colour' if COL else 'bw'
bands=[]
sel=[0,15,30,45,60,75]
frames={}
for k in (sel if a.preview_only else range(N)):
    ix=to_index(band_lum(k)); frames[k]=ix
    if not a.preview_only:
        os.makedirs(f'{OUT}/strips',exist_ok=True)
        if COL:
            im=Image.fromarray(ix,'P'); im.putpalette(np.rint(pal).astype(np.uint8).flatten().tolist()); im.info['transparency']=TR
        else: im=Image.fromarray(ix,'L')
        im.save(f'{OUT}/strips/s{k:03d}.png',optimize=True,transparency=TR if COL else None) if COL else im.save(f'{OUT}/strips/s{k:03d}.png',optimize=True)
prev=compose(band_over(frames[0]),1.0)
prev.save(f'{a.prev}/preview-{tag}.png')
cs=[]
for k in sel:
    full=compose(band_over(frames[k]),0.0)
    cs.append(full.crop((0,900,W,H)).resize((960,150),Image.LANCZOS))
sheet=Image.new('RGB',(960,150*6+5*6),(20,20,20))
for i,c in enumerate(cs): sheet.paste(c,(0,i*156))
sheet.save(f'{a.prev}/contact-{tag}.png')
if not a.preview_only:
    bg_im=Image.fromarray(bg); bg_im.save(f'{OUT}/bg.png',optimize=True)
    Image.fromarray(rim_rgba,'RGBA').save(f'{OUT}/rim.png',optimize=True)
    Image.fromarray(wm,'RGBA').save(f'{OUT}/wordmark.png',optimize=True)
    Image.fromarray(dot,'RGBA').save(f'{OUT}/dot.png',optimize=True)
if not a.preview_only and COL:
    g=compose(band_over(frames[0]),1.0); g.save(f'{OUT}/grub-splash.jpg',quality=92,optimize=True,subsampling=0)
    g.save(f'{a.prev}/frame0-composite.png')
compose(band_over(frames[0]),1.0).crop((WMX,WMY,WMX+WW,WMY+WH)).save(f'{a.prev}/wordmark-crop-{tag}.png')
prev.save(f'{a.prev}/preview-v5.png') if COL else None
print('done',tag)
