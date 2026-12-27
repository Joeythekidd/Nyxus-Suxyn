#!/usr/bin/env python3
"""recolour-walls.py: bring the shipped wallpapers to the 2.0 look (T-0190).

The 2.0 look is black first, then the dark wine (112,24,72 and darker) and the glass's faint
plum (20,9,18 to 52,14,40), with red level with or ahead of blue. No violet, lilac or
magenta-blue. White stars and pale rims stay white. Warm light (copper, orange, gold) that a
picture already has stays.

One table below holds fixed values for every picture. There is no randomness: the dither is a
fixed pattern, so the same originals always give the same pixels.

The originals are read from the git commit named in ORIGINALS (the last commit that holds them
unchanged), never from the working files, so running this twice gives the same result.

    python3 tools/recolour-walls.py --apply            write hypr/walls/*.png
    python3 tools/recolour-walls.py --apply NAME...    only these pictures
    python3 tools/recolour-walls.py --check            compare hypr/walls with what this would write
    python3 tools/recolour-walls.py --out DIR [--scale N]   write to DIR (N: 1/N size, for a quick look)
    python3 tools/recolour-walls.py --src DIR ...      read the originals from DIR and not from git
"""
import argparse
import hashlib
import io
import os
import subprocess
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WALLS = "hypr/walls"
ORIGINALS = "0d1ee307"          # the commit whose hypr/walls holds the pictures as they were before T-0190

# What each value does
#   blue    "wine": teal, cyan and blue areas become dark plum/wine too (for big blue areas)
#           "white": they lose their colour and become neutral grey or white (for rims, bands, ice)
#   vmax    how bright the brightest coloured area may get (1.0 = as bright as it was). White is not held down.
#   gamma   above 1 pulls the middle of the coloured areas toward black
#   sat     how much of the colour strength stays
#   bluev   extra dimming of what was blue, when blue = "wine"
#   warm    True keeps red, orange and gold as they are
#   white   0..1, how far a broad pale (nearly white) area is spared the dimming. 1 spares it fully. Stars and
#           thin pale rims are always spared.
DEFAULT = dict(blue="wine", vmax=0.52, gamma=1.25, sat=0.95, bluev=0.62, warm=True, white=1.0)

PICTURES = {
    # the planet's rim was violet, the bands icy blue: rim to wine, bands to white, the orange bands stay
    "nyxus-banded-giant-4k.png":     dict(blue="white", vmax=0.60),
    # the comet tails were violet, the tips cyan: tails to wine, tips to white, the warm heads stay
    "nyxus-cosmos-v2-1920x1200.png": dict(blue="white", vmax=0.62, gamma=1.1),
    "nyxus-cosmos-v2-4k.png":        dict(blue="white", vmax=0.62, gamma=1.1),
    # bright blue, violet and magenta fluid over the whole picture
    "nyxus-desktop-hero.png":        dict(vmax=0.46, gamma=1.5, bluev=0.50),
    "nyxus-login-wall.png":          dict(vmax=0.46, gamma=1.5, bluev=0.50),
    "nyxus-frost-tile-glyphs.png":   dict(vmax=0.46, gamma=1.45, bluev=0.55),
    "nyxus-frost-tile-grid.png":     dict(vmax=0.50, gamma=1.3, bluev=0.90),
    "suxyn-horizon-sweep.png":       dict(vmax=0.46, gamma=1.6, bluev=0.50),
    # thin violet lines on black
    "nyxus-glass-bridge-4k.png":     dict(vmax=0.62, gamma=1.1),
    # the violet floor and sky glow of the signature family
    "nyxus-horizon-crescent-4k.png": dict(vmax=0.50, gamma=1.2),
    "nyxus-signature-1920x1200.png": dict(vmax=0.50, gamma=1.2),
    "nyxus-signature-4k.png":        dict(vmax=0.50, gamma=1.2),
    "nyxus-twin-moons-4k.png":       dict(vmax=0.50, gamma=1.2),
    "nyxus-velvet-nebula-4k.png":    dict(vmax=0.50, gamma=1.2),
    # lilac and blue ring bands: lilac to wine, blue to white, the copper band stays
    "nyxus-ringed-eclipse-4k.png":   dict(blue="white", vmax=0.60, gamma=1.1),
    # dark blue ornament
    "nyxus-rose-tile-deep.png":      dict(vmax=0.70, gamma=1.0, bluev=1.0),
    "nyxus-rose-tile.png":           dict(vmax=0.70, gamma=1.0, bluev=1.0),
    # the rose's blue edge light to wine, the warm street lights stay
    "suxyn-concrete-rose.png":       dict(vmax=0.58, gamma=1.1, bluev=0.80),
    # steel-blue moon: to neutral grey
    "suxyn-glacier-altitude.png":    dict(blue="white"),
    # teal, blue and violet wave
    "suxyn-liquid-horizon.png":      dict(vmax=0.60, gamma=1.15, bluev=0.75),
    # violet and magenta galaxy; the three files are one picture
    "suxyn-nebula-veil.png":         dict(vmax=0.52, gamma=1.35),
    "suxyn-nebula-veil-bg.png":      dict(vmax=0.52, gamma=1.35),
    "suxyn-nebula-veil-fg.png":      dict(vmax=0.52, gamma=1.35),
    # a cold blue cast on the star field: to neutral, the gold swirl stays
    "suxyn-starlight-galaxy.png":    dict(blue="white"),
    # blue mountains and a teal sky glow: mountains to neutral grey
    "suxyn-tatra-nocturne.png":      dict(blue="white", vmax=0.55),
    # teal and blue star clouds: to wine; the moons stay pale
    "suxyn-twin-moons.png":          dict(vmax=0.55, gamma=1.2, bluev=0.70),
    "suxyn-urban-astronaut.png":     dict(vmax=0.55, gamma=1.2, bluev=0.70),
    # bright lilac and pink galaxy band; the golden stars stay
    "suxyn-voyage-galaxy.png":       dict(vmax=0.50, gamma=1.5, white=0.35),
}

# Pictures that are left as they are, and why. (Checked by tests: every shipped picture is in one table.)
UNCHANGED = {
    "nyxus-black-hole-4k.png":       "white and grey on black",
    "nyxus-pillars-1920x1200.png":   "white and grey on black",
    "nyxus-pillars-4k.png":          "white and grey on black",
    "nyxus-spiral-galaxy-4k.png":    "white and grey on black",
    "nyxus-supernova-veil-4k.png":   "white and grey on black",
    "suxyn-magma-world.png":         "the Magma look (red and orange), no violet",
    "suxyn-magma-world-bg.png":      "the Magma look (red and orange), no violet",
    "suxyn-magma-world-fg.png":      "the Magma look (red and orange), no violet",
}


def smoothstep(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def fixed_dither(h, w):
    """A fixed fine pattern in -0.5..0.5 (interleaved gradient noise). Same for every run."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    n = np.modf(52.9829189 * np.modf(0.06711056 * x + 0.00583715 * y)[0])[0]
    return (n - 0.5).astype(np.float32)


def soften(x, radius):
    """A smooth blur (three box passes each way, edges repeated). Plain sums, so it is the same on every machine."""
    out = x.astype(np.float64)
    n = 2 * radius + 1
    for axis in (0, 1):
        for _ in range(3):
            pad = [(0, 0), (0, 0)]
            pad[axis] = (radius + 1, radius)
            c = np.cumsum(np.pad(out, pad, mode="edge"), axis=axis)
            hi = [slice(None), slice(None)]
            lo = [slice(None), slice(None)]
            hi[axis] = slice(n, None)
            lo[axis] = slice(0, -n)
            out = (c[tuple(hi)] - c[tuple(lo)]) / n
    return out.astype(np.float32)


def recolour(rgb, blue="wine", vmax=0.52, gamma=1.25, sat=0.95, bluev=0.62, warm=True, white=1.0):
    """rgb: uint8 array (h, w, 3). Returns uint8 array of the same shape."""
    a = rgb.astype(np.float32) / 255.0
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    mx = a.max(axis=-1)
    mn = a.min(axis=-1)
    c = mx - mn
    safe = np.where(c > 1e-6, c, 1.0)
    hue = np.where(mx == r, ((g - b) / safe) % 6.0, np.where(mx == g, (b - r) / safe + 2.0, (r - g) / safe + 4.0))
    hue = np.where(c > 1e-6, hue * 60.0, 0.0)
    s = np.where(mx > 1e-6, c / np.where(mx > 1e-6, mx, 1.0), 0.0)
    luma = 0.2126 * r + 0.7152 * g + 0.0722 * b

    # which part of the hue circle a pixel is in: zb = teal to blue, zp = violet to pink-magenta.
    # zp fades out slowly toward red (322 to 358 degrees): a rose red already has red ahead of blue.
    zb = smoothstep(140.0, 165.0, hue) * (1.0 - smoothstep(232.0, 262.0, hue))
    zp = smoothstep(232.0, 262.0, hue) * (1.0 - smoothstep(322.0, 358.0, hue))
    if not warm:
        zp = np.maximum(zp, 1.0 - zb)
    zone = zb + zp

    # how strongly a pixel is coloured (0 = white or grey, 1 = fully coloured); pale areas are dimmed less
    u = np.clip(s / 0.55, 0.0, 1.0)
    u = u + (1.0 - u) * (1.0 - white)

    # how much darker each pixel gets (1 = as it was): the coloured part is held under vmax and pulled toward black
    dim = vmax * np.power(np.maximum(mx, 1e-6), gamma - 1.0)
    if blue == "wine":
        dim = dim * (1.0 - (1.0 - bluev) * zb / np.maximum(zone, 1e-6))
        dimzone = zone
    else:
        dimzone = zp
    dim = 1.0 + dimzone * u * (np.minimum(dim, 1.0) - 1.0)
    # The darkening is spread over a few pixels, so the edge between a darkened colour and a kept one (the warm
    # sky beside a violet cloud) is a soft slope and never a step along the noise.
    h, w = mx.shape
    dim = soften(dim, max(2, int(round(w / 320.0))))
    # A star or a thin pale rim (a pale pixel much brighter than what is around it) is not darkened: it stays
    # sharp and white.
    peak = np.clip((mx - soften(mx, max(3, int(round(w / 160.0))))) / 0.20, 0.0, 1.0) * (1.0 - np.clip(s / 0.60, 0.0, 1.0))
    dim = np.clip(dim + peak * (1.0 - dim), 0.0, 1.0)

    v2 = mx * dim
    s2 = np.clip(s * sat, 0.0, 0.86)
    # the wine: red leads; blue is 0.80 of red in the dark (plum) and 0.55 where it is bright (wine)
    k = 0.80 - 0.25 * smoothstep(0.08, 0.40, v2)
    wine = np.stack([v2, v2 * (1.0 - s2), v2 * (1.0 - s2 + s2 * k)], axis=-1)
    base = a * dim[..., None]

    if blue == "white":
        # teal to blue loses its colour: a neutral grey, mostly the pixel's luma so a dark navy ground goes to black
        grey = (0.15 * mx + 0.85 * luma) * dim
        neutral = np.repeat(grey[..., None], 3, axis=-1)
        out = base + zp[..., None] * (wine - base) + zb[..., None] * (neutral - base)
    else:
        out = base + zone[..., None] * (wine - base)

    out = out * 255.0 + fixed_dither(h, w)[..., None]
    out = np.clip(np.rint(out), 0, 255).astype(np.uint8)
    # a pixel that was pure black stays pure black, and one that is neither recoloured nor darkened keeps its bytes
    keep = ((zone <= 0.0) & (dim >= 0.9995)) | (mx <= 0.0)
    out[keep] = rgb[keep]
    return out


RENAMED = {"nyxus-banded-giant-4k.png": "nyxus-alien-world-4k.png"}      # its name in ORIGINALS (T-0207)


def original_bytes(name, src):
    name = RENAMED.get(name, name)
    if src:
        with open(os.path.join(src, name), "rb") as f:
            return f.read()
    return subprocess.run(["git", "-C", ROOT, "show", f"{ORIGINALS}:{WALLS}/{name}"],
                          check=True, capture_output=True).stdout


def make(name, src, scale=1):
    im = Image.open(io.BytesIO(original_bytes(name, src)))
    im.load()
    alpha = im.getchannel("A") if im.mode == "RGBA" else None
    rgb = im.convert("RGB")
    if scale > 1:
        size = (rgb.width // scale, rgb.height // scale)
        rgb = rgb.resize(size, Image.BOX)
        alpha = alpha.resize(size, Image.BOX) if alpha else None
    params = dict(DEFAULT)
    params.update(PICTURES[name])
    out = Image.fromarray(recolour(np.asarray(rgb), **params), "RGB")
    if alpha is not None:
        out.putalpha(alpha)
    return out


def pixel_hash(im):
    return hashlib.sha256(im.tobytes()).hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("names", nargs="*")
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--out")
    ap.add_argument("--src")
    ap.add_argument("--scale", type=int, default=1)
    args = ap.parse_args()
    if not (args.apply or args.check or args.out):
        ap.print_help()
        return 2
    names = args.names or sorted(PICTURES)
    unknown = [n for n in names if n not in PICTURES]
    if unknown:
        print("not in the table:", ", ".join(unknown), file=sys.stderr)
        return 2
    dst = args.out or os.path.join(ROOT, WALLS)
    os.makedirs(dst, exist_ok=True)
    bad = 0
    for name in names:
        im = make(name, args.src, args.scale)
        path = os.path.join(dst, name)
        if args.check:
            now = Image.open(path)
            same = now.mode == im.mode and now.size == im.size and pixel_hash(now) == pixel_hash(im)
            print(("same     " if same else "DIFFERENT"), name)
            bad += not same
        else:
            im.save(path, "PNG", optimize=True)
            print("written", name, im.mode, "%dx%d" % im.size, pixel_hash(im)[:12])
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
