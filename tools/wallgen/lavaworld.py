#!/usr/bin/env python3
"""MAGMA world — photoreal lava planet from four equirect maps.

The cracked-plate / volcanic-plume still is not the look. The owner
handed over the production method he wants:

    Diffuse · Bump · Glow · Clouds Trans

Molten continents on dark crust, emissive lava, wispy cloud, orange
air. Original procedural maps — we do not ship anyone else's pack.

Usage:
    python3 tools/wallgen/lavaworld.py [--out DIR] [--install]
"""
from __future__ import annotations

import argparse
import os
import shutil
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

from spherepress import save_rgb, save_rgba  # noqa: E402

TW = 2048
TH = 1024
W, H = 1920, 1200
SEED = 4201

# Planet line (hue stays on the orange side of red — no purple).
ROCK_LO = np.array([0.007, 0.005, 0.004], np.float32)
ROCK_HI = np.array([0.048, 0.030, 0.022], np.float32)
SCORCH = np.array([0.140, 0.038, 0.012], np.float32)
RIM = np.array([1.00, 0.40, 0.08], np.float32)
CLOUD = np.array([0.70, 0.66, 0.62], np.float32)
LAVA_STOPS = np.array([
    [0.18, 0.012, 0.004],
    [0.62, 0.035, 0.008],
    [0.95, 0.10,  0.015],
    [1.00, 0.28,  0.025],
    [1.00, 0.50,  0.060],
    [1.00, 0.76,  0.18],
    [1.00, 0.96,  0.68],
], np.float32)


def _smooth(a, lo, hi):
    t = np.clip((a - lo) / max(hi - lo, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _sphere_dirs(h, w):
    lat = np.linspace(0.5 * np.pi, -0.5 * np.pi, h, dtype=np.float32)
    lon = np.linspace(0.0, 2.0 * np.pi, w, endpoint=False, dtype=np.float32)
    lo, la = np.meshgrid(lon, lat)
    cl = np.cos(la)
    return np.stack([cl * np.cos(lo), np.sin(la), cl * np.sin(lo)], axis=0)


def _hash3(ix, iy, iz, seed):
    n = (ix.astype(np.int64) * np.int64(374761393)
         + iy.astype(np.int64) * np.int64(668265263)
         + iz.astype(np.int64) * np.int64(1274126177)
         + np.int64(int(seed) & 0x7fffffff) * np.int64(1597334677))
    n = np.bitwise_xor(n, n >> 13)
    n = n * np.int64(1274126177)
    n = np.bitwise_xor(n, n >> 16)
    return (n & np.int64(0xffffffff)).astype(np.float32) * (1.0 / 4294967295.0)


def _value_noise3(p, freq, seed):
    """Trilinear value noise in R^3. `p` is (3, n) on/around the unit sphere."""
    x = p[0] * freq
    y = p[1] * freq
    z = p[2] * freq
    ix = np.floor(x)
    iy = np.floor(y)
    iz = np.floor(z)
    fx = (x - ix).astype(np.float32)
    fy = (y - iy).astype(np.float32)
    fz = (z - iz).astype(np.float32)
    ux = fx * fx * (3.0 - 2.0 * fx)
    uy = fy * fy * (3.0 - 2.0 * fy)
    uz = fz * fz * (3.0 - 2.0 * fz)

    def c(dx, dy, dz):
        return _hash3(ix + dx, iy + dy, iz + dz, seed)

    c000, c100 = c(0, 0, 0), c(1, 0, 0)
    c010, c110 = c(0, 1, 0), c(1, 1, 0)
    c001, c101 = c(0, 0, 1), c(1, 0, 1)
    c011, c111 = c(0, 1, 1), c(1, 1, 1)
    x00 = c000 * (1 - ux) + c100 * ux
    x10 = c010 * (1 - ux) + c110 * ux
    x01 = c001 * (1 - ux) + c101 * ux
    x11 = c011 * (1 - ux) + c111 * ux
    y0 = x00 * (1 - uy) + x10 * uy
    y1 = x01 * (1 - uy) + x11 * uy
    return y0 * (1 - uz) + y1 * uz


def _fbm3(dirs, rng, freq0, octaves, persist=0.52, lacunarity=2.07):
    """Value-noise fBm sampled on the sphere so U wraps and poles don't pinch."""
    n = dirs.shape[1] * dirs.shape[2]
    p = dirs.reshape(3, n)
    acc = np.zeros(n, np.float32)
    amp = 1.0
    tot = 0.0
    freq = float(freq0)
    for _ in range(octaves):
        seed = int(rng.integers(1, 2**31 - 1))
        acc += amp * _value_noise3(p, freq, seed)
        tot += amp
        amp *= persist
        freq *= lacunarity
    return (acc / tot).reshape(dirs.shape[1], dirs.shape[2])


def _warp(dirs, rng, amount=0.38, freq=3.2):
    wx = _fbm3(dirs, rng, freq, 4) - 0.5
    wy = _fbm3(dirs, rng, freq, 4) - 0.5
    wz = _fbm3(dirs, rng, freq, 4) - 0.5
    d = dirs + amount * np.stack([wx, wy, wz], axis=0)
    n = np.linalg.norm(d, axis=0, keepdims=True)
    return d / np.maximum(n, 1e-6)


def _lerp_stops(t, stops):
    t = np.clip(t, 0.0, 1.0)
    x = t * (len(stops) - 1)
    i = np.floor(x).astype(np.int32)
    i = np.clip(i, 0, len(stops) - 2)
    f = (x - i)[..., None]
    return stops[i] * (1.0 - f) + stops[i + 1] * f


def build_maps(tw=TW, th=TH, seed=SEED):
    rng = np.random.default_rng(seed)
    d0 = _sphere_dirs(th, tw)
    # Two-generation warp: big tongues, not fractal spray.
    dw = _warp(d0, rng, amount=0.62, freq=2.2)
    dw2 = _warp(dw, rng, amount=0.35, freq=4.8)

    # LOW octave count on the mask. Thresholding 6-octave fBm at 0.5 is
    # how you get rust speckle instead of continents.
    continents = _fbm3(dw, rng, 1.55, 3, persist=0.40)
    detail = _fbm3(dw2, rng, 7.5, 5, persist=0.5)
    hot = _fbm3(dw2, rng, 11.0, 4)

    melt = _smooth(continents, 0.46, 0.60)
    melt = np.clip(melt, 0, 1)

    temp = melt * (0.18 + 0.82 * _smooth(detail, 0.22, 0.78))
    temp = np.clip(temp + 0.35 * _smooth(hot, 0.68, 0.88) * melt, 0, 1)

    crust_h = _fbm3(d0, rng, 10.0, 4, persist=0.45)
    lava_h = _fbm3(dw2, rng, 14.0, 5, persist=0.5)
    bump = crust_h * (1.0 - melt) * 0.48 + (0.40 + 0.55 * lava_h) * melt
    bump = np.clip(bump, 0, 1)

    lava = _lerp_stops(temp, LAVA_STOPS)
    rock = ROCK_LO[None, None, :] * (1.0 - crust_h[..., None]) + ROCK_HI[None, None, :] * crust_h[..., None]
    scorch = _smooth(melt, 0.02, 0.20) * (1.0 - melt)
    rock = rock * (1.0 - 0.80 * scorch[..., None]) + SCORCH[None, None, :] * (0.80 * scorch[..., None])
    m = (melt ** 0.85)[..., None]
    diffuse = rock * (1.0 - m) + lava * m

    glow = lava * (melt ** 1.10)[..., None]
    glow *= (0.35 + 0.65 * temp)[..., None]

    cn = _fbm3(_warp(d0, rng, 0.22, 2.8), rng, 3.2, 5, persist=0.5)
    clouds = _smooth(cn, 0.54, 0.72) ** 1.25
    clouds *= 1.0 - 0.55 * melt * temp
    clouds = np.clip(clouds, 0, 1)

    print(f"  melt={float(melt.mean())*100:.1f}%  cloud={float((clouds > 0.05).mean())*100:.1f}%")
    return dict(diffuse=np.clip(diffuse, 0, 1),
                bump=bump.astype(np.float32),
                glow=np.clip(glow, 0, 1),
                clouds=clouds.astype(np.float32))


def _sample(tex, u, v):
    """Bilinear equirect sample. u wraps, v clamps. tex is HxWxC or HxW."""
    extra = False
    if tex.ndim == 2:
        tex = tex[..., None]
        extra = True
    h, w, _ = tex.shape
    x = (u % 1.0) * (w - 1)
    y = np.clip(v, 0.0, 1.0) * (h - 1)
    x0 = np.floor(x).astype(np.int32) % w
    y0 = np.clip(np.floor(y).astype(np.int32), 0, h - 1)
    x1 = (x0 + 1) % w
    y1 = np.clip(y0 + 1, 0, h - 1)
    fx = (x - np.floor(x))[..., None]
    fy = (y - np.floor(y))[..., None]
    out = (tex[y0, x0] * (1 - fx) * (1 - fy)
           + tex[y0, x1] * fx * (1 - fy)
           + tex[y1, x0] * (1 - fx) * fy
           + tex[y1, x1] * fx * fy)
    return out[..., 0] if extra else out


def render_globe(maps, W=W, H=H, cx=450.0, cy=600.0, R=440.0,
                 light=(-0.58, -0.28, 0.76), spin=0.02, tilt=0.10,
                 ss=2, air=0.075, bump_gain=2.2):
    """Lit sphere with bump, glow, surface cloud. Premultiplied RGBA."""
    Wp, Hp, cxp, cyp, Rp = W * ss, H * ss, cx * ss, cy * ss, R * ss
    yy, xx = np.mgrid[0:Hp, 0:Wp].astype(np.float32)
    dx = (xx - cxp) / Rp
    dy = (yy - cyp) / Rp
    r2 = dx * dx + dy * dy
    inside = r2 <= 1.0
    nz = np.sqrt(np.clip(1.0 - r2, 0.0, 1.0))
    nx, ny = dx, dy

    ct, st = np.cos(tilt), np.sin(tilt)
    ry = ny * ct - nz * st
    rz = ny * st + nz * ct
    u = 0.5 + np.arctan2(nx, rz) / (2 * np.pi) + spin
    v = 0.5 - np.arcsin(np.clip(ry, -1, 1)) / np.pi

    diff = _sample(maps["diffuse"], u, v)
    glow = _sample(maps["glow"], u, v)
    bump = _sample(maps["bump"], u, v)
    cld = _sample(maps["clouds"], u, v)

    # Tangent-space bump → world normal.
    eps = 1.0 / maps["bump"].shape[1]
    du = _sample(maps["bump"], u + eps, v) - _sample(maps["bump"], u - eps, v)
    dv = _sample(maps["bump"], u, v + eps) - _sample(maps["bump"], u, v - eps)
    N = np.stack([nx, ny, nz], axis=-1)
    up = np.array([0.0, 1.0, 0.0], np.float32)
    T = np.cross(np.broadcast_to(up, N.shape), N)
    tn = np.linalg.norm(T, axis=-1, keepdims=True)
    # at the poles the cross is degenerate — fall back to +X
    T = np.where(tn > 1e-5, T / np.maximum(tn, 1e-5),
                 np.array([1.0, 0.0, 0.0], np.float32))
    B = np.cross(N, T)
    Nt = np.stack([-du * bump_gain, -dv * bump_gain,
                   np.ones_like(du)], axis=-1)
    Nt /= np.maximum(np.linalg.norm(Nt, axis=-1, keepdims=True), 1e-6)
    Nw = T * Nt[..., 0:1] + B * Nt[..., 1:2] + N * Nt[..., 2:3]
    Nw /= np.maximum(np.linalg.norm(Nw, axis=-1, keepdims=True), 1e-6)

    L = np.array(light, np.float32)
    L /= np.linalg.norm(L)
    lam = np.clip((Nw * L).sum(axis=-1), 0.0, 1.0)[..., None]
    geo = np.clip((N * L).sum(axis=-1), 0.0, 1.0)[..., None]

    ins = inside.astype(np.float32)[..., None]
    emit = glow * (0.88 + 0.12 * lam)
    albedo = diff * (1.0 - 0.50 * np.clip(glow.mean(axis=-1, keepdims=True) * 2.4, 0, 1))
    body = albedo * (0.028 + 0.972 * lam) + emit

    # limb darkening — a sphere, not a sticker
    body *= (0.32 + 0.68 * nz[..., None] ** 0.45)
    rim = np.clip(1.0 - nz, 0.0, 1.0)[..., None] ** 4.0 * (geo ** 0.85)
    body += RIM * rim * 0.55

    # surface cloud — lit, slightly catching the glow underneath
    cloud_rgb = CLOUD[None, None, :] * (0.18 + 0.82 * lam) + glow * 0.16
    ca = (cld * (0.28 + 0.16 * lam[..., 0]))[..., None]
    body = body * (1.0 - ca * 0.62) + cloud_rgb * ca

    # Kill equirect pole-smear outside the disc BEFORE air is added,
    # otherwise the halo composites a second orange crescent of texture.
    body = body * ins
    alpha = ins.copy()

    if air > 0:
        r = np.sqrt(r2)
        halo = np.clip((1.0 + air - r) / air, 0.0, 1.0) * (r > 1.0)
        # Lit crescent only — a 0.25 floor painted a sticker-ring all
        # the way around the dark side.
        halo = (halo ** 2.2)[..., None] * (geo ** 1.15) * 0.45
        body = body + RIM * halo
        alpha = np.clip(alpha + halo, 0.0, 1.0)

    body = np.clip(body, 0, 1)
    out = np.concatenate([body, alpha], axis=2)
    if ss > 1:
        out = out.reshape(H, ss, W, ss, 4).mean(axis=(1, 3))
    return out


def _strip_maps(maps, path):
    """Optional four-row preview matching the owner's reference layout."""
    h, w, _ = maps["diffuse"].shape
    rows = []
    for key, tint in (("diffuse", None),
                      ("bump", "grey"),
                      ("glow", None),
                      ("clouds", "grey")):
        a = maps[key]
        if a.ndim == 2 or tint == "grey":
            g = a if a.ndim == 2 else a.mean(axis=2)
            rgb = np.repeat(g[..., None], 3, axis=2)
        else:
            rgb = a
        rows.append(rgb)
    strip = np.concatenate(rows, axis=0)
    im = Image.fromarray((np.clip(strip, 0, 1) * 255).astype(np.uint8), "RGB")
    im = im.resize((w // 2, (h * 4) // 2), Image.LANCZOS)
    im.save(path)


def build(out_dir, install=False, preview_maps=False, maps_only=False):
    os.makedirs(out_dir, exist_ok=True)
    print("  baking diffuse / bump / glow / clouds")
    tw, th = (1024, 512) if maps_only else (TW, TH)
    maps = build_maps(tw=tw, th=th)
    if preview_maps or maps_only:
        _strip_maps(maps, os.path.join(out_dir, "magma-maps-preview.png"))
        print("  wrote magma-maps-preview.png")
    if maps_only:
        return

    print("  wrapping the globe")
    fg = render_globe(maps)

    bg_src = os.path.join(ROOT, "hypr", "walls", "suxyn-magma-world-bg.png")
    if os.path.exists(bg_src):
        bg = np.asarray(Image.open(bg_src).convert("RGB")).astype(np.float32) / 255.
    else:
        bg = np.zeros((H, W, 3), np.float32)

    a = fg[..., 3:4]
    # fg RGB is premultiplied (same as recipes.py)
    flat = np.clip(fg[..., :3] + bg * (1.0 - a), 0, 1)

    slug = "suxyn-magma-world"
    save_rgba(fg, os.path.join(out_dir, f"{slug}-fg.png"))
    bg_dst = os.path.join(out_dir, f"{slug}-bg.png")
    if os.path.abspath(bg_src) != os.path.abspath(bg_dst) and os.path.exists(bg_src):
        shutil.copy2(bg_src, bg_dst)
    else:
        save_rgb(bg, bg_dst)
    save_rgb(flat, os.path.join(out_dir, f"{slug}.png"))
    cov = float((fg[..., 3] > 0.02).mean())
    print(f"  {slug}  fg-cover={cov * 100:.1f}%")

    if install:
        dest = os.path.expanduser("~/.local/share/nyxus/walls")
        os.makedirs(dest, exist_ok=True)
        for suf in ("", "-bg", "-fg"):
            src = os.path.join(out_dir, f"{slug}{suf}.png")
            Image.open(src).save(os.path.join(dest, f"{slug}{suf}.png"))
        print(f"  installed to {dest}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(ROOT, "hypr", "walls"))
    ap.add_argument("--install", action="store_true")
    ap.add_argument("--preview-maps", action="store_true")
    ap.add_argument("--maps-only", action="store_true")
    a = ap.parse_args()
    build(a.out, install=a.install, preview_maps=a.preview_maps,
          maps_only=a.maps_only)


if __name__ == "__main__":
    main()
