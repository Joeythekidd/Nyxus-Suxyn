# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
"""PhotoEditCore — the pixel work of the Photos editor's tools, for viewer-io.py `edit` (the saved file) and
its previews. Everything here works on the UPRIGHT picture, before it is mirrored, turned, straightened or
cropped, so a mark or a repair stays on the thing it was put on.

Only on this computer: numpy, OpenCV and Pillow, no network, no model.

  marks(im, items, iw, ih, font)   the markup document (ShotDoc.js) drawn into the picture: hidden areas
                                   (destroyed, not covered), ink and shapes, text. The preview draws the same
                                   numbers with the same shapes (PhotoEditInk.qml).
  grade(im, ops)                   Light and Colour, all of it, in the order and with the sums of
                                   shaders/viewer_adjust.frag (the preview): the picture saved is the picture shown.
  wb_pick(im, ops, fx, fy)         the warmth and tint that make the place a person pressed on grey.
"""
from __future__ import annotations

import math
import shutil
import subprocess

import numpy as np

HIGH_ALPHA = 0.42            # ShotDoc.js HIGH_ALPHA: the highlighter
FILL_ALPHA = 0.28            # a filled box or oval: its colour, see-through (ShotDoc.js paint)
_SH = 4                      # OpenCV sub-pixel bits: coordinates are passed in 1/16 pixel


def _cv():
    import cv2
    return cv2


def _rgb(hexs: str) -> tuple[int, int, int]:
    h = str(hexs or "#ffffff").lstrip("#")
    if len(h) == 8:                      # Qt writes #aarrggbb
        h = h[2:]
    if len(h) == 3:
        h = "".join(c * 2 for c in h)
    try:
        return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    except ValueError:
        return 255, 255, 255


def _luma(c) -> float:
    return (0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]) / 255.0


def _contrast(c) -> tuple[int, int, int]:
    return (16, 17, 20) if _luma(c) > 0.6 else (255, 255, 255)


def _fx(v: float) -> int:
    return int(round(v * (1 << _SH)))


class _Roi:
    """A float mask (0..1) over a box of the picture, to draw one mark into and blend through."""

    def __init__(self, shape, x0: float, y0: float, x1: float, y1: float, pad: float = 3.0):
        h, w = shape[:2]
        self.x0 = max(0, int(math.floor(min(x0, x1) - pad)))
        self.y0 = max(0, int(math.floor(min(y0, y1) - pad)))
        self.x1 = min(w, int(math.ceil(max(x0, x1) + pad)) + 1)
        self.y1 = min(h, int(math.ceil(max(y0, y1) + pad)) + 1)
        self.ok = self.x1 > self.x0 and self.y1 > self.y0
        self.m = np.zeros((max(1, self.y1 - self.y0), max(1, self.x1 - self.x0)), np.uint8) if self.ok else None

    def pt(self, x: float, y: float) -> tuple[int, int]:
        return _fx(x - self.x0), _fx(y - self.y0)

    def poly(self, pts, value: int = 255) -> None:
        cv2 = _cv()
        a = np.array([self.pt(x, y) for x, y in pts], np.int32)
        cv2.fillPoly(self.m, [a], value, cv2.LINE_AA, _SH)

    def disc(self, x: float, y: float, r: float) -> None:
        cv2 = _cv()
        cv2.circle(self.m, self.pt(x, y), max(1, _fx(r)), 255, -1, cv2.LINE_AA, _SH)

    def blend(self, img: np.ndarray, colour, alpha: float = 1.0) -> None:
        """img (uint8 RGB or RGBA) takes `colour` through the mask; where the picture was see-through, the
        mark makes it solid."""
        if not self.ok:
            return
        a = (self.m.astype(np.float32) * (alpha / 255.0))[..., None]
        box = img[self.y0:self.y1, self.x0:self.x1]
        col = np.array(colour, np.float32)
        box[..., :3] = np.clip(box[..., :3].astype(np.float32) * (1.0 - a) + col * a + 0.5, 0, 255).astype(np.uint8)
        if box.shape[2] == 4:
            al = box[..., 3:4].astype(np.float32)
            box[..., 3:4] = np.clip(al + (255.0 - al) * a + 0.5, 0, 255).astype(np.uint8)


def _turned(cx: float, cy: float, rot: float, pts):
    if not rot:
        return list(pts)
    c, s = math.cos(rot), math.sin(rot)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in pts]


def _ink_mask(shape, s) -> _Roi | None:
    """ShotDoc.js inkPath(): a disc at every point and the four-cornered piece between each pair."""
    n = len(s) // 3
    if n < 1:
        return None
    xs, ys, ws = s[0::3][:n], s[1::3][:n], s[2::3][:n]
    pad = max(ws) / 2.0 + 3.0
    roi = _Roi(shape, min(xs), min(ys), max(xs), max(ys), pad)
    if not roi.ok:
        return None
    for i in range(n):
        x, y, r = xs[i], ys[i], ws[i] / 2.0
        roi.disc(x, y, r)
        if i + 1 < n:
            x2, y2, r2 = xs[i + 1], ys[i + 1], ws[i + 1] / 2.0
            dx, dy = x2 - x, y2 - y
            ln = math.hypot(dx, dy)
            if ln < 1e-6:
                continue
            nx, ny = -dy / ln, dx / ln
            roi.poly([(x + nx * r, y + ny * r), (x2 + nx * r2, y2 + ny * r2),
                      (x2 - nx * r2, y2 - ny * r2), (x - nx * r, y - ny * r)])
    return roi


def _ellipse_pts(cx, cy, rx, ry, rot, n=None):
    n = n or int(max(48, min(720, 2.2 * math.sqrt(max(1.0, rx * ry)) + 48)))
    c, s = math.cos(rot or 0.0), math.sin(rot or 0.0)
    out = []
    for i in range(n):
        a = 2.0 * math.pi * i / n
        x, y = rx * math.cos(a), ry * math.sin(a)
        out.append((cx + x * c - y * s, cy + x * s + y * c))
    return out


def _box_mark(img, it, k):
    """rect / ellipse: the outline (mitred for a box) and, when filled, its see-through fill."""
    x1, y1, x2, y2 = (float(it[n]) * k for n in ("x1", "y1", "x2", "y2"))
    x1, x2 = min(x1, x2), max(x1, x2)
    y1, y2 = min(y1, y2), max(y1, y2)
    w = max(0.5, float(it.get("w") or 1) * k)
    rot = float(it.get("rot") or 0.0)
    cx, cy = (x1 + x2) / 2.0, (y1 + y2) / 2.0
    col = _rgb(it.get("color"))
    diag = math.hypot(x2 - x1, y2 - y1) / 2.0 + w
    roi_o = _Roi(img.shape, cx - diag, cy - diag, cx + diag, cy + diag)
    if not roi_o.ok:
        return
    roi_i = _Roi(img.shape, cx - diag, cy - diag, cx + diag, cy + diag)
    h = w / 2.0
    if it["type"] == "rect":
        outer = _turned(cx, cy, rot, [(x1 - h, y1 - h), (x2 + h, y1 - h), (x2 + h, y2 + h), (x1 - h, y2 + h)])
        mid = _turned(cx, cy, rot, [(x1, y1), (x2, y1), (x2, y2), (x1, y2)])
        inner = None
        if x2 - x1 > w and y2 - y1 > w:
            inner = _turned(cx, cy, rot, [(x1 + h, y1 + h), (x2 - h, y1 + h), (x2 - h, y2 - h), (x1 + h, y2 - h)])
    else:
        rx, ry = max(0.5, (x2 - x1) / 2.0), max(0.5, (y2 - y1) / 2.0)
        outer = _ellipse_pts(cx, cy, rx + h, ry + h, rot)
        mid = _ellipse_pts(cx, cy, rx, ry, rot)
        inner = _ellipse_pts(cx, cy, rx - h, ry - h, rot) if rx > h and ry > h else None
    if it.get("fill"):
        roi_f = _Roi(img.shape, cx - diag, cy - diag, cx + diag, cy + diag)
        roi_f.poly(mid)
        roi_f.blend(img, col, FILL_ALPHA)
    roi_o.poly(outer)
    if inner:
        roi_i.poly(inner)
        roi_o.m = (roi_o.m.astype(np.uint16) * (255 - roi_i.m.astype(np.uint16)) // 255).astype(np.uint8)
    roi_o.blend(img, col)


def _line_mark(img, it, k):
    x1, y1, x2, y2 = (float(it[n]) * k for n in ("x1", "y1", "x2", "y2"))
    w = max(0.5, float(it.get("w") or 1) * k)
    col = _rgb(it.get("color"))
    if it["type"] == "line":
        roi = _ink_mask(img.shape, [x1, y1, w, x2, y2, w])
        if roi:
            roi.blend(img, col)
        return
    dx, dy = x2 - x1, y2 - y1
    ln = math.hypot(dx, dy)
    if ln <= 0.5:
        return
    ux, uy = dx / ln, dy / ln
    hl = min(max(14.0 * k, w * 4.2), ln * 0.9)          # ShotDoc.js paint(): the head's length and half width
    hw = hl * 0.52
    pad = hw + w
    roi = _Roi(img.shape, min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2), pad + 3)
    if not roi.ok:
        return
    ex, ey = x2 - ux * hl * 0.7, y2 - uy * hl * 0.7
    shaft = _ink_mask(img.shape, [x1, y1, w, ex, ey, w])
    roi.poly([(x2, y2), (x2 - ux * hl + uy * hw, y2 - uy * hl - ux * hw), (x2 - ux * hl - uy * hw, y2 - uy * hl + ux * hw)])
    if shaft and shaft.ok:
        # one mask for shaft and head, so a see-through colour never doubles where they meet
        ys0, xs0 = max(roi.y0, shaft.y0), max(roi.x0, shaft.x0)
        ys1, xs1 = min(roi.y1, shaft.y1), min(roi.x1, shaft.x1)
        if ys1 > ys0 and xs1 > xs0:
            a = roi.m[ys0 - roi.y0:ys1 - roi.y0, xs0 - roi.x0:xs1 - roi.x0]
            b = shaft.m[ys0 - shaft.y0:ys1 - shaft.y0, xs0 - shaft.x0:xs1 - shaft.x0]
            np.maximum(a, b, out=a)
    roi.blend(img, col)


def hide_block(it, unit: float) -> float:
    """PhotoEditInk.qml blockOf(): as large as the box's short side (a box over a line of text is as high as the
    text, so a block is too: nothing of a letter or a figure is left to work out), between 10 and 64 points."""
    short = min(abs(float(it["x2"]) - float(it["x1"])), abs(float(it["y2"]) - float(it["y1"])))
    return max(10.0 * unit, min(64.0 * unit, short))


def _hide_mark(img, it, k, unit):
    """What is under the box is replaced by the mean of each block of a grid fixed to the picture. The blocks
    are at least 10 points a side and the means are taken AFTER the area is blurred across block borders by
    nothing at all: each block holds one number per channel, so what was there cannot be worked back out."""
    cv2 = _cv()
    x1, y1, x2, y2 = (float(it[n]) * k for n in ("x1", "y1", "x2", "y2"))
    x1, x2 = min(x1, x2), max(x1, x2)
    y1, y2 = min(y1, y2), max(y1, y2)
    rot = float(it.get("rot") or 0.0)
    cx, cy = (x1 + x2) / 2.0, (y1 + y2) / 2.0
    b = max(2.0, hide_block(it, unit) * k)
    corners = _turned(cx, cy, rot, [(x1, y1), (x2, y1), (x2, y2), (x1, y2)])
    xs, ys = [p[0] for p in corners], [p[1] for p in corners]
    roi = _Roi(img.shape, min(xs), min(ys), max(xs), max(ys), 2)
    if not roi.ok:
        return
    roi.poly(corners)
    h, w = img.shape[:2]
    # the blocks the box touches, whole (grid lines at multiples of b from the picture's corner)
    gx0, gy0 = int(math.floor(roi.x0 / b)), int(math.floor(roi.y0 / b))
    gx1, gy1 = int(math.ceil(roi.x1 / b)), int(math.ceil(roi.y1 / b))
    ex = [min(w, max(0, int(round(g * b)))) for g in range(gx0, gx1 + 1)]
    ey = [min(h, max(0, int(round(g * b)))) for g in range(gy0, gy1 + 1)]
    flat = np.zeros((roi.y1 - roi.y0, roi.x1 - roi.x0, img.shape[2]), np.float32)
    for j in range(len(ey) - 1):
        for i in range(len(ex) - 1):
            bx0, bx1, by0, by1 = ex[i], ex[i + 1], ey[j], ey[j + 1]
            if bx1 <= bx0 or by1 <= by0:
                continue
            mean = img[by0:by1, bx0:bx1].reshape(-1, img.shape[2]).mean(axis=0)
            fx0, fx1 = max(bx0, roi.x0) - roi.x0, min(bx1, roi.x1) - roi.x0
            fy0, fy1 = max(by0, roi.y0) - roi.y0, min(by1, roi.y1) - roi.y0
            if fx1 > fx0 and fy1 > fy0:
                flat[fy0:fy1, fx0:fx1] = mean
    if it.get("solid"):                                         # "Solid": one flat black cover, nothing of the picture at all
        flat[...] = 0.0
        if img.shape[2] == 4:
            flat[..., 3] = 255.0
    # inside the box the picture is REPLACED (mask taken as full wherever it is more than half), only the
    # outermost pixel line is blended so the edge is smooth
    m = roi.m.astype(np.float32) / 255.0
    solid = cv2.erode((roi.m > 0).astype(np.uint8), np.ones((3, 3), np.uint8))
    m = np.where(solid > 0, 1.0, m)[..., None]
    box = img[roi.y0:roi.y1, roi.x0:roi.x1]
    box[...] = np.clip(box.astype(np.float32) * (1.0 - m) + flat * m + 0.5, 0, 255).astype(np.uint8)


_FONT_CACHE: dict = {}


def font_file(family: str, weight: str = "semibold") -> str:
    """The file of `family` in `weight`, as fontconfig resolves it (the face the editor shows the text in)."""
    key = (family or "sans-serif") + ":" + weight
    if key in _FONT_CACHE:
        return _FONT_CACHE[key]
    path = ""
    if shutil.which("fc-match"):
        try:
            path = subprocess.run(["fc-match", "-f", "%{file}", key], capture_output=True, text=True,
                                  timeout=5).stdout.strip()
        except (OSError, subprocess.SubprocessError):
            path = ""
    _FONT_CACHE[key] = path
    return path


def _text_mark(img, it, k, family):
    """PhotoEditText.qml: semi-bold lines stacked by the font's own line height from the box's top left, on a
    rounded plate of the mark's colour when it has one; turned about the middle of its box."""
    from PIL import Image, ImageDraw
    size = max(6, int(round(float(it.get("size") or 24))))
    px = max(4.0, size * k)
    col = _rgb(it.get("color"))
    plate = bool(it.get("plate"))
    font = _font(family, int(round(px)))
    lines = str(it.get("text") or "").split("\n")
    asc, desc = font.getmetrics()
    line_h = asc + desc
    pad_x = round(size * 0.45) * k if plate else 0.0
    pad_y = round(size * 0.22) * k if plate else 0.0
    tw = max([font.getlength(ln) for ln in lines] + [1.0])
    bw, bh = int(math.ceil(tw + 2 * pad_x)) + 2, int(math.ceil(line_h * len(lines) + 2 * pad_y)) + 2
    layer = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    if plate:
        d.rounded_rectangle((0, 0, bw - 2, bh - 2), radius=size * 0.28 * k, fill=col + (255,))
    ink = _contrast(col) if plate else col
    for i, ln in enumerate(lines):
        d.text((pad_x, pad_y + i * line_h), ln, font=font, fill=ink + (255,), anchor="la")
    # the box the editor measured (w, h) is what `rot` turns about; fall back to our own measure
    gw = float(it.get("w") or 0) * k or (bw - 2)
    gh = float(it.get("h") or 0) * k or (bh - 2)
    alpha = it.get("a")
    _paste(img, layer, float(it["x"]) * k, float(it["y"]) * k, gw, gh, float(it.get("rot") or 0.0),
           1.0 if alpha is None else max(0.0, min(1.0, float(alpha))))


def _paste(img, layer, x: float, y: float, gw: float, gh: float, rot: float, alpha: float = 1.0):
    """Blend the RGBA PIL `layer` into img with its top left at (x, y); `rot` turns it about the middle of the
    box (gw x gh) that starts there."""
    from PIL import Image
    cx, cy = x + gw / 2.0, y + gh / 2.0
    if rot:
        bw, bh = layer.size
        big = Image.new("RGBA", (bw + 2 * int(abs(bw - gw)) + 2, bh + 2 * int(abs(bh - gh)) + 2), (0, 0, 0, 0))
        ox, oy = big.width / 2.0 - gw / 2.0, big.height / 2.0 - gh / 2.0
        big.alpha_composite(layer, (int(round(ox)), int(round(oy))))
        layer = big.rotate(-math.degrees(rot), resample=Image.BICUBIC, expand=True)
        px0, py0 = int(round(cx - layer.width / 2.0)), int(round(cy - layer.height / 2.0))
    else:
        px0, py0 = int(round(x)), int(round(y))
    arr = np.asarray(layer)
    h, w = img.shape[:2]
    sx0, sy0 = max(0, -px0), max(0, -py0)
    dx0, dy0 = max(0, px0), max(0, py0)
    dx1, dy1 = min(w, px0 + arr.shape[1]), min(h, py0 + arr.shape[0])
    if dx1 <= dx0 or dy1 <= dy0:
        return
    src = arr[sy0:sy0 + dy1 - dy0, sx0:sx0 + dx1 - dx0].astype(np.float32)
    a = src[..., 3:4] * (alpha / 255.0)
    box = img[dy0:dy1, dx0:dx1]
    box[..., :3] = np.clip(box[..., :3].astype(np.float32) * (1.0 - a) + src[..., :3] * a + 0.5, 0, 255).astype(np.uint8)
    if box.shape[2] == 4:
        al = box[..., 3:4].astype(np.float32)
        box[..., 3:4] = np.clip(al + (255.0 - al) * a + 0.5, 0, 255).astype(np.uint8)


def _font(family: str, px: int, weight: str = "semibold"):
    from PIL import ImageFont
    path = font_file(family, weight)
    try:
        font = ImageFont.truetype(path, size=max(4, px)) if path else ImageFont.load_default(size=max(4, px))
    except OSError:
        return ImageFont.load_default(size=max(4, px))
    try:
        # one file for every weight (Inter Variable): ask it for the weight the editor shows
        axes = font.get_variation_axes()
        want = 700.0 if weight == "bold" else 600.0
        vals = []
        for ax in axes:
            tag = ax.get("name")
            tag = tag.decode() if isinstance(tag, bytes) else str(tag)
            is_w = tag.lower() in ("weight", "wght")
            vals.append(max(ax["minimum"], min(ax["maximum"], want)) if is_w else ax["default"])
        font.set_variation_by_axes(vals)
    except (OSError, AttributeError, KeyError, TypeError):
        pass
    return font


def _step_mark(img, it, k, family):
    """ShotDoc.js paint() "step": a disc of the mark's colour, a fine ring and its number in the colour that
    reads on it."""
    from PIL import Image, ImageDraw
    x, y = float(it["x"]) * k, float(it["y"]) * k
    w = float(it.get("w") or 3)
    r = float(it.get("r") or (11 + w * 1.6)) * k
    col = _rgb(it.get("color"))
    ink = _contrast(col)
    roi = _Roi(img.shape, x - r, y - r, x + r, y + r)
    if not roi.ok:
        return
    roi.disc(x, y, r)
    roi.blend(img, col)
    lw = max(1.5, w * 0.45) * k
    ring_o, ring_i = _Roi(img.shape, x - r, y - r, x + r, y + r), _Roi(img.shape, x - r, y - r, x + r, y + r)
    ring_o.disc(x, y, r)
    ring_i.disc(x, y, max(0.5, r - lw))
    ring_o.m = (ring_o.m.astype(np.uint16) * (255 - ring_i.m.astype(np.uint16)) // 255).astype(np.uint8)
    ring_o.blend(img, ink, 0.9)
    font = _font(family, int(round(r * 1.1)), "bold")
    s = int(math.ceil(2 * r)) + 4
    layer = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    ImageDraw.Draw(layer).text((s / 2.0, s / 2.0 + r * 0.04), str(it.get("n") or ""), font=font, fill=ink + (255,), anchor="mm")
    _paste(img, layer, x - s / 2.0, y - s / 2.0, s, s, 0.0)


def _stamp_mark(img, it, k):
    """One of the house's signs: the SVG the editor showed, drawn at the saved picture's own size."""
    from PIL import Image
    import io
    x1, y1, x2, y2 = (float(it[n]) * k for n in ("x1", "y1", "x2", "y2"))
    x1, x2 = min(x1, x2), max(x1, x2)
    y1, y2 = min(y1, y2), max(y1, y2)
    w, h = max(2, int(round(x2 - x1))), max(2, int(round(y2 - y1)))
    svg = str(it.get("svg") or "")
    if not svg.startswith("<svg") or not shutil.which("rsvg-convert"):
        return
    side = min(w, h)
    png = subprocess.run(["rsvg-convert", "-w", str(side), "-h", str(side), "-f", "png"], input=svg.encode(),
                         capture_output=True, timeout=20, check=True).stdout
    glyph = Image.open(io.BytesIO(png)).convert("RGBA")
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    layer.alpha_composite(glyph, ((w - glyph.width) // 2, (h - glyph.height) // 2))
    _paste(img, layer, x1, y1, w, h, float(it.get("rot") or 0.0))


def marks(im, items, iw: float = 0, ih: float = 0, family: str = ""):
    """Draw the markup document into the PIL image `im` (upright). `iw` x `ih` is the size the editor measured
    the picture at; when this decode is another size the marks are scaled to it."""
    from PIL import Image
    if not isinstance(items, list) or not items:
        return im
    if im.mode not in ("RGB", "RGBA"):
        im = im.convert("RGBA" if ("A" in im.getbands() or "transparency" in im.info) else "RGB")
    img = np.array(im)
    k = (im.width / float(iw)) if iw and iw > 0 else 1.0
    unit = max(0.5, max(float(iw or im.width), float(ih or im.height)) / 1280.0)
    items = [it for it in items if isinstance(it, dict) and it.get("type")]
    for it in items:                       # 1. hidden areas: the picture itself changes
        if it["type"] == "hide":
            try:
                _hide_mark(img, it, k, unit)
            except (KeyError, TypeError, ValueError):
                continue
    for it in items:                       # 2. ink and shapes, in the order they were made
        t = it["type"]
        try:
            if t in ("ink", "marker", "high"):
                s = [float(v) * k for v in (it.get("s") or [])]
                roi = _ink_mask(img.shape, s)
                if roi:
                    roi.blend(img, _rgb(it.get("color")), HIGH_ALPHA if t == "high" else 1.0)
            elif t == "step":
                _step_mark(img, it, k, family)
            elif t in ("line", "arrow"):
                _line_mark(img, it, k)
            elif t in ("rect", "ellipse"):
                _box_mark(img, it, k)
        except (KeyError, TypeError, ValueError):
            continue
    for it in items:                       # 3. stamps, then text on top
        if it["type"] == "stamp":
            try:
                _stamp_mark(img, it, k)
            except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError):
                continue
    for it in items:
        if it["type"] == "text":
            try:
                _text_mark(img, it, k, family)
            except (KeyError, TypeError, ValueError):
                continue
    return Image.fromarray(img, im.mode)


# ── Light and Colour: shaders/viewer_adjust.frag, stage for stage, in 32-bit floats as the shader has them ──────
HUES = np.array([0.0, 30.0, 60.0, 120.0, 180.0, 240.0, 280.0, 320.0, 360.0], np.float32)     # the eight colours
L601 = np.array([0.299, 0.587, 0.114], np.float32)
FILTERS = {"none": 0, "mono": 1, "sepia": 2, "vivid": 3, "fade": 4, "cool": 5, "noir": 6}
GRADE_KEYS = ("whites", "blacks", "vib", "tint", "curve", "hsl", "bw", "split")
_SEPIA = np.array([[0.393, 0.769, 0.189], [0.349, 0.686, 0.168], [0.272, 0.534, 0.131]], np.float32)


def _unit(ops: dict, key: str, lo: float = -1.0) -> float:
    try:
        v = float(ops.get(key) or 0.0)
    except (TypeError, ValueError):
        return 0.0
    return max(lo, min(1.0, v)) if math.isfinite(v) else 0.0


def _eight(v) -> np.ndarray:
    out = np.zeros(8, np.float32)
    if isinstance(v, (list, tuple)):
        for i, x in enumerate(v[:8]):
            try:
                x = float(x)
            except (TypeError, ValueError):
                x = 0.0
            out[i] = max(-1.0, min(1.0, x)) if math.isfinite(x) else 0.0
    return out


def _sixteen(v) -> np.ndarray:
    out = np.zeros(16, np.float32)
    if isinstance(v, (list, tuple)) and len(v) == 16:
        for i, x in enumerate(v):
            try:
                x = float(x)
            except (TypeError, ValueError):
                x = 0.0
            out[i] = max(-1.0, min(1.0, x)) if math.isfinite(x) else 0.0
    return out


def grade_plan(ops: dict) -> dict:
    """The numbers of one edit, read once and kept inside their limits (what the shader's uniforms hold)."""
    cv = ops.get("curve") if isinstance(ops.get("curve"), dict) else {}
    hsl = ops.get("hsl") if isinstance(ops.get("hsl"), dict) else {}
    bw = ops.get("bw") if isinstance(ops.get("bw"), dict) else None
    sp = ops.get("split") if isinstance(ops.get("split"), (list, tuple)) and len(ops.get("split")) == 5 else None
    split = None
    if sp is not None:
        try:
            v = [float(x) for x in sp]
            if all(math.isfinite(x) for x in v):
                split = (v[0] % 360.0 / 360.0, max(0.0, min(1.0, v[1])), v[2] % 360.0 / 360.0, max(0.0, min(1.0, v[3])), max(-1.0, min(1.0, v[4])))
                if split[1] <= 0.0 and split[3] <= 0.0:
                    split = None
        except (TypeError, ValueError):
            split = None
    return {
        "expo": _unit(ops, "expo"), "sh": _unit(ops, "sh"), "hi": _unit(ops, "hi"), "whites": _unit(ops, "whites"), "blacks": _unit(ops, "blacks"),
        "bright": _unit(ops, "bright"), "contrast": _unit(ops, "contrast"), "sat": _unit(ops, "sat"), "vib": _unit(ops, "vib"),
        "warm": _unit(ops, "warm"), "tint": _unit(ops, "tint"),
        "curve": [_sixteen(cv.get(k)) for k in ("r", "g", "b")],
        "hue": _eight(hsl.get("h")), "strength": _eight(hsl.get("s")), "light": _eight(hsl.get("l")),
        "bw": bw is not None, "mix": _eight(bw.get("mix") if bw else None),
        "filt": FILTERS.get(str(ops.get("filter") or "none"), 0), "split": split,
    }


def _clip(v):
    return np.clip(v, 0.0, 1.0, out=v)


def _curve(d: np.ndarray, v: np.ndarray) -> np.ndarray:
    t = v * np.float32(15.0)
    i = np.minimum(np.floor(t), 14.0).astype(np.int32)
    f = t - i
    p0, p1, p2, p3 = d[np.maximum(i - 1, 0)], d[i], d[i + 1], d[np.minimum(i + 2, 15)]
    return _clip(v + p1 + np.float32(0.5) * f * (p2 - p0 + f * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + f * (3.0 * (p1 - p2) + p3 - p0))))


def _hue_of(c: np.ndarray):
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    mx, mn = c.max(-1), c.min(-1)
    d = mx - mn
    safe = np.where(d > 0.00001, d, np.float32(1.0))
    h = np.where(mx == r, np.mod((g - b) / safe, 6.0), np.where(mx == g, (b - r) / safe + 2.0, (r - g) / safe + 4.0))
    return (np.where(d > 0.00001, h, 0.0) * 60.0).astype(np.float32), d


def _among(table: np.ndarray, h: np.ndarray) -> np.ndarray:
    j = np.clip(np.searchsorted(HUES[1:], h, side="right"), 0, 7)
    f = (h - HUES[j]) / (HUES[j + 1] - HUES[j])
    a, b = table[j], table[(j + 1) & 7]
    return (a * (1.0 - f) + b * f).astype(np.float32)


def _smooth(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - np.float32(e0)) / np.float32(e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _hue_colour(h):
    return np.clip(np.abs(np.mod(np.asarray(h, np.float32)[..., None] * 6.0 + np.array([0.0, 4.0, 2.0], np.float32), 6.0) - 3.0) - 1.0, 0.0, 1.0)


def _luma3(c: np.ndarray) -> np.ndarray:
    return (c @ L601)[..., None]


def grade_block(c: np.ndarray, g: dict, stop: str = "") -> np.ndarray:
    """c: float32 (..., 3) in 0..1, changed in place and returned. `stop` = "wb" ends before warmth and tint."""
    f32 = np.float32
    _clip(np.multiply(c, f32(2.0 ** (1.5 * g["expo"])), out=c))
    if g["sh"]:
        _clip(np.add(c, f32(g["sh"] * 0.6 * 4.0) * c * (1.0 - c) * (1.0 - c), out=c))
    if g["hi"]:
        _clip(np.add(c, f32(g["hi"] * 0.6 * 4.0) * c * c * (1.0 - c), out=c))
    if g["whites"]:
        _clip(np.add(c, f32(g["whites"] * 0.3) * c * c * c, out=c))
    if g["blacks"]:
        k = 1.0 - c
        _clip(np.add(c, f32(g["blacks"] * 0.3) * k * k * k, out=c))
    if g["bright"]:
        _clip(np.multiply(c, f32(1.0 + g["bright"]), out=c))
    if g["contrast"]:
        _clip(np.add((c - f32(0.5)) * f32(1.0 + g["contrast"]), f32(0.5), out=c))
    for ch in range(3):
        if g["curve"][ch].any():
            c[..., ch] = _curve(g["curve"][ch], c[..., ch])
    if g["sat"]:
        y = _luma3(c)
        _clip(np.add(y, (c - y) * f32(1.0 + g["sat"]), out=c))
    if g["vib"]:
        chroma = (c.max(-1) - c.min(-1))[..., None]
        y = _luma3(c)
        _clip(np.add(y, (c - y) * (1.0 + f32(g["vib"]) * (1.0 - chroma)), out=c))
    if stop == "wb":
        return c
    if g["warm"]:
        _clip(np.multiply(c, np.array([1.0 + 0.25 * g["warm"], 1.0, 1.0 - 0.25 * g["warm"]], f32), out=c))
    if g["tint"]:
        _clip(np.multiply(c, np.array([1.0, 1.0 - 0.25 * g["tint"], 1.0], f32), out=c))
    if g["hue"].any() or g["strength"].any() or g["light"].any():
        h, d = _hue_of(c)
        w = _smooth(0.03, 0.18, d)
        turn, strength, light = _among(g["hue"], h) * w, _among(g["strength"], h) * w, _among(g["light"], h) * w
        if g["hue"].any():
            mn = (c.max(-1) - d)[..., None]
            turned = mn + d[..., None] * _hue_colour(np.mod(h + turn * 30.0, 360.0) / 360.0)
            c[...] = np.where((turn != 0.0)[..., None], turned, c)
        y = _luma3(c)
        _clip(np.add(y, (c - y) * (1.0 + strength[..., None]), out=c))
        _clip(np.multiply(c, 1.0 + f32(0.6) * light[..., None], out=c))
    if g["bw"]:
        h, d = _hue_of(c)
        grey = (c @ L601) * (1.0 + f32(0.8) * _among(g["mix"], h) * _smooth(0.03, 0.18, d))
        c[...] = np.clip(grey, 0.0, 1.0)[..., None]
    filt = g["filt"]
    if filt == 1:
        c[...] = _luma3(c)
    elif filt == 2:
        c[...] = np.clip(c @ _SEPIA.T, 0.0, 1.0)
    elif filt == 3:
        y = _luma3(c)
        _clip(np.add(y, (c - y) * f32(1.35), out=c))
        _clip(np.add((c - f32(0.5)) * f32(1.12), f32(0.5), out=c))
    elif filt == 4:
        _clip(np.add(f32(0.08), c * f32(0.84), out=c))
        y = _luma3(c)
        _clip(np.add(y, (c - y) * f32(0.8), out=c))
    elif filt == 5:
        _clip(np.multiply(c, np.array([0.92, 1.0, 1.08], f32), out=c))
    elif filt == 6:
        c[...] = np.clip((_luma3(c) - f32(0.5)) * f32(1.35) + f32(0.5), 0.0, 1.0)
    if g["split"] is not None:
        hs, ss, hh, hs2, bal = g["split"]
        l = np.clip((c @ L601) + f32(0.5 * bal), 0.0, 1.0)[..., None]
        ts, th = _hue_colour(hs), _hue_colour(hh)
        ts, th = ts - (ts @ L601), th - (th @ L601)
        _clip(np.add(c, ts * f32(ss * 0.5) * (1.0 - l) * (1.0 - l) + th * f32(hs2 * 0.5) * l * l, out=c))
    return c


def grade(im, ops: dict):
    """Light and Colour on a PIL picture (its see-through part is kept as it is). In bands, a few at a time, so a
    24 MP photograph costs seconds and megabytes, not minutes and gigabytes."""
    from concurrent.futures import ThreadPoolExecutor
    from PIL import Image
    alpha = im.getchannel("A") if "A" in im.getbands() else None
    src = np.asarray(im.convert("RGB"))
    out = np.empty_like(src)
    g = grade_plan(ops)
    h, w = src.shape[:2]
    rows = max(8, min(h, 400000 // max(1, w)))

    def band(y0: int) -> None:
        c = src[y0:y0 + rows].astype(np.float32)
        c *= np.float32(1.0 / 255.0)
        c = grade_block(c, g)
        out[y0:y0 + rows] = np.rint(c * np.float32(255.0)).astype(np.uint8)

    starts = list(range(0, h, rows))
    if len(starts) > 1:
        with ThreadPoolExecutor(max_workers=4) as pool:
            list(pool.map(band, starts))
    else:
        band(0)
    res = Image.fromarray(out, "RGB")
    if alpha is not None:
        res.putalpha(alpha)
    return res


def wb_pick(im, ops: dict, fx: float, fy: float) -> dict:
    """The place a person pressed on is grey: the warmth and tint that make it so. The colour is read where the
    warmth is applied (after the light, the curve and the saturation of this edit), from a small patch around the
    point, so the answer is right for the picture as it stands. ok False when the patch is burnt out or black:
    there is no colour cast to read there."""
    w, h = im.size
    x, y = max(0.0, min(1.0, fx)) * (w - 1), max(0.0, min(1.0, fy)) * (h - 1)
    r = max(2, int(round(0.012 * max(w, h))))
    box = (max(0, int(x) - r), max(0, int(y) - r), min(w, int(x) + r + 1), min(h, int(y) + r + 1))
    c = np.asarray(im.convert("RGB").crop(box)).astype(np.float32) / np.float32(255.0)
    c = grade_block(c, grade_plan(ops), stop="wb")
    red, green, blue = (float(v) for v in c.reshape(-1, 3).mean(0))
    if max(red, green, blue) > 0.985 or max(red, green, blue) < 0.03:
        return {"ok": False, "why": "bright" if red > 0.5 else "dark"}
    warm = max(-1.0, min(1.0, 4.0 * (blue - red) / max(1e-6, blue + red)))
    level = (red * (1.0 + 0.25 * warm) + blue * (1.0 - 0.25 * warm)) / 2.0
    tint = max(-1.0, min(1.0, 4.0 * (1.0 - level / max(1e-6, green))))
    return {"ok": True, "warm": round(warm, 2), "tint": round(tint, 2), "exact": abs(warm) < 1.0 and abs(tint) < 1.0}


# ══ C · DETAIL ══════════════════════════════════════════════════════════════════════════════════════════════════
# Sharpen, clarity, texture, haze, noise and film grain. They come FIRST, on the picture as it was decoded (before
# what is drawn on it, before the turn, the crop and the light and colour), and they are made here and nowhere else:
# the editor's preview is this same function on a smaller copy, its 100 % loupe is this function on the full-size
# pixels around one place, and the saved file is this function on the whole picture. Every radius is a share of the
# FULL picture's long side, so the three agree.
#   noise    the small differences of two fine layers are taken out where they are small (grain) and kept where they
#            are large (edges); colour noise is smoothed in the colour planes alone, the brightness is not touched
#   haze     dark channel: how much of the air's colour lies over each place, taken off (or, turned down, put on)
#   clarity  contrast of the middle sizes, against an edge-keeping base, in the middle tones: no glow round edges
#   texture  one band of fine structure up or down; what is finer than the band (pores, hair) is left alone
#   sharpen  the finest layer, without the smallest differences (noise), never past the darkest and lightest of
#            the pixels next to it: an edge gets steeper, it does not get a bright line beside it
#   grain    one field of grain for the picture, the same in the preview, the loupe and the file
DETAIL_KEYS = ("sharp", "clarity", "texture", "dehaze", "noise", "cnoise", "grain")


def detail_reach(full) -> int:
    """How many full-size pixels round a place Detail reads (the margin a piece needs to come out as the whole does)."""
    lng = float(max(full))
    return int(math.ceil(3.0 * max(0.004 * lng, 3.0, 8.0 * max(1.0, lng / 3000.0)))) + 4
CTX_SIDE = 720                # the whole picture, small: where haze and the clarity base are read
GRAIN_SEED = 20261223


def detail_plan(ops: dict):
    """The Detail numbers of an edit, each held to its range; None when none of them is set."""
    def num(k, lo, hi, d=0.0):
        try:
            v = float(ops.get(k, d))
        except (TypeError, ValueError):
            return d
        return d if v != v or v in (float("inf"), float("-inf")) else max(lo, min(hi, v))
    g = {"sharp": num("sharp", 0, 1), "clarity": num("clarity", -1, 1), "texture": num("texture", -1, 1), "dehaze": num("dehaze", -1, 1),
         "noise": num("noise", 0, 1), "cnoise": num("cnoise", 0, 1), "grain": num("grain", 0, 1), "gsize": num("gsize", 0, 1, 0.3)}
    return g if any(abs(g[k]) > 1e-6 for k in DETAIL_KEYS) else None


def _guided(guide, p, r, eps):
    cv2 = _cv()
    k = (2 * r + 1, 2 * r + 1)
    box = lambda a: cv2.boxFilter(a, cv2.CV_32F, k, borderType=cv2.BORDER_REFLECT)
    mi, mp = box(guide), box(p)
    a = (box(guide * p) - mi * mp) / (box(guide * guide) - mi * mi + eps)
    return box(a) * guide + box(mp - a * mi)


def _lum_of(f):
    return f[..., 0] * np.float32(0.299) + f[..., 1] * np.float32(0.587) + f[..., 2] * np.float32(0.114)


def detail_context(rgb) -> dict:
    """What Detail reads from the WHOLE picture, on a copy no longer than CTX_SIDE: the picture itself, the colour of
    its air and how thick the air lies. `rgb`: uint8 h x w x 3, the whole picture at any size."""
    cv2 = _cv()
    h, w = rgb.shape[:2]
    k = min(1.0, CTX_SIDE / float(max(w, h)))
    small = cv2.resize(rgb, (max(1, round(w * k)), max(1, round(h * k))), interpolation=cv2.INTER_AREA) if k < 1 else rgb
    small = small.astype(np.float32) / 255.0
    side = max(small.shape[:2])
    kern = np.ones((2 * max(1, round(0.01 * side)) + 1,) * 2, np.uint8)
    dark = cv2.erode(small.min(axis=2), kern)
    top = dark >= np.quantile(dark, 0.995)
    air = np.clip(small[top].mean(axis=0) if top.any() else np.ones(3, np.float32), 0.55, 1.0).astype(np.float32)
    thick = cv2.erode((small / air).min(axis=2), kern)
    thick = np.clip(_guided(_lum_of(small), thick, max(2, round(0.035 * side)), 1e-3), 0.0, 1.0)
    return {"small": small, "air": air, "thick": thick}


def _lift(m, wf, hf, box, w, h, cubic=True):
    """A small map of the whole picture (which is wf x hf pixels at full size), read for the w x h pixels that show
    `box` (x0, y0, x1, y1 in full-size pixels). The whole picture at any size, or a piece of it at full size."""
    cv2 = _cv()
    x0, y0, x1, y1 = box
    mh, mw = m.shape[:2]
    sx, sy = (x1 - x0) / float(w) * mw / wf, (y1 - y0) / float(h) * mh / hf
    if sx > 1.5 or sy > 1.5:                                    # coarser than the map: average first
        m = cv2.resize(m, (max(1, round(mw / max(sx, 1.0))), max(1, round(mh / max(sy, 1.0)))), interpolation=cv2.INTER_AREA)
        mh, mw = m.shape[:2]
        sx, sy = (x1 - x0) / float(w) * mw / wf, (y1 - y0) / float(h) * mh / hf
    mat = np.float32([[sx, 0, x0 * mw / wf + 0.5 * sx - 0.5], [0, sy, y0 * mh / hf + 0.5 * sy - 0.5]])
    return cv2.warpAffine(m, mat, (w, h), flags=(cv2.INTER_CUBIC if cubic else cv2.INTER_LINEAR) | cv2.WARP_INVERSE_MAP,
                          borderMode=cv2.BORDER_REPLICATE)


_GRAIN = {}


def _grain_field(wf, hf, cell):
    key = (wf, hf, round(cell, 3))
    if key not in _GRAIN:
        _GRAIN.clear()
        rng = np.random.default_rng(GRAIN_SEED)
        _GRAIN[key] = rng.standard_normal((max(2, int(math.ceil(hf / cell))), max(2, int(math.ceil(wf / cell)))), dtype=np.float32)
    return _GRAIN[key]


def _keep_large(d, t):
    """A difference kept where it is large against `t` and let go where it is small (no hard step between)."""
    d2 = d * d
    return d * (d2 / (d2 + np.float32(t * t)))


def detail_apply(rgb, g: dict, ctx: dict, full, box=None):
    """Detail on `rgb` (uint8 h x w x 3): the whole picture at any size (box None), or the full-size pixels of `box`
    (x0, y0, x1, y1 of the full picture, which is `full` = (wf, hf) pixels). Returns uint8 of the same shape."""
    cv2 = _cv()
    h, w = rgb.shape[:2]
    wf, hf = int(full[0]), int(full[1])
    if box is None:
        box = (0, 0, wf, hf)
    s = w / float(box[2] - box[0])                             # this copy's pixels for one full-size pixel
    lng = float(max(wf, hf))
    u = max(1.0, lng / 3000.0)
    f = rgb.astype(np.float32) / 255.0
    blur = lambda a, sigma: cv2.GaussianBlur(a, (0, 0), sigma, borderType=cv2.BORDER_REFLECT) if sigma >= 0.25 else a

    # colour noise: the two colour planes smoothed, the brightness kept
    cn = min(1.0, 0.8 * g["noise"] + g["cnoise"])
    sig_c = (2.0 + 6.0 * cn) * u * s
    if cn > 0 and sig_c >= 0.5:
        yc = _lum_of(f)
        k = np.float32(min(1.0, 1.5 * cn))
        cr = f[..., 0] - yc
        dcr = (blur(cr, sig_c) - cr) * k
        cb = f[..., 2] - yc
        dcb = (blur(cb, sig_c) - cb) * k
        f[..., 0] += dcr
        f[..., 2] += dcb
        f[..., 1] -= (np.float32(0.299) * dcr + np.float32(0.114) * dcb) / np.float32(0.587)
        del yc, cr, cb, dcr, dcb

    # haze: taken off with the air's colour and its thickness (dark channel), or put on
    small = ctx["small"]
    dh = g["dehaze"]
    if dh > 0:
        air = ctx["air"]
        t = np.maximum(1.0 - 0.9 * dh * _lift(ctx["thick"], wf, hf, box, w, h), 0.25).astype(np.float32)
        f = (f - air) / t[..., None] + air
        small = (small - air) / np.maximum(1.0 - 0.9 * dh * ctx["thick"], 0.25)[..., None] + air
        del t
    elif dh < 0:
        k = np.float32(0.5 * -dh)
        f = f * (1 - k) + ctx["air"] * k
        small = small * (1 - k) + ctx["air"] * k
    np.clip(f, 0.0, 1.0, out=f)

    y0 = _lum_of(f)
    y = y0.copy()

    # noise: two fine layers, their small differences let go
    n = g["noise"]
    sa, sb = 1.0 * u * s, 2.5 * u * s
    if n > 0 and sa >= 0.25:
        b1 = blur(y, sa)
        b2 = blur(b1, math.sqrt(max(sb * sb - sa * sa, 1e-6)))
        y = b2 + _keep_large(y - b1, 0.045 * n) + _keep_large(b1 - b2, 0.025 * n)
        del b1, b2

    # clarity: the middle sizes against an edge-keeping base, in the middle tones
    cl = g["clarity"]
    if cl != 0:
        ys = np.clip(_lum_of(small), 0.0, 1.0)
        base = _lift(_guided(ys, ys, max(2, round(0.022 * max(ys.shape))), 0.01), wf, hf, box, w, h)
        d = blur(y, 0.0015 * lng * s) - base
        y += np.float32(0.9 * cl) * d * (1.0 - np.abs(2.0 * y0 - 1.0) ** 3)
        del base, d

    # texture: one band of fine structure
    tx = g["texture"]
    s1, s2 = max(0.7, 0.0006 * lng) * s, max(3.0, 0.004 * lng) * s
    if tx != 0 and s2 >= 0.5:
        b1 = blur(y, s1)
        band = b1 - blur(b1, math.sqrt(max(s2 * s2 - s1 * s1, 1e-6)))
        y += np.float32(1.3 * tx if tx > 0 else 0.9 * tx) * (np.float32(0.06) * np.tanh(band / np.float32(0.06)))
        del b1, band

    # sharpen: the finest layer, without the smallest differences, never past its neighbours
    sp = g["sharp"]
    sig = max(0.8, lng / 4000.0) * s
    if sp > 0 and sig >= 0.25:
        kern = np.ones((2 * int(math.ceil(sig)) + 1,) * 2, np.uint8)
        lo, hi = cv2.erode(y, kern) - np.float32(0.02), cv2.dilate(y, kern) + np.float32(0.02)
        y = np.clip(y + np.float32(2.4 * sp) * _keep_large(y - blur(y, sig), 0.010), lo, hi)
        del lo, hi

    # film grain: the picture's one field, strongest in the middle tones
    gr = g["grain"]
    if gr > 0:
        field = _lift(_grain_field(wf, hf, (1.0 + 3.0 * g["gsize"]) * u), wf, hf, box, w, h)
        y += np.float32(0.11 * gr) * field * (np.float32(0.35) + np.float32(2.6) * y0 * (1.0 - y0))

    f += (y - y0)[..., None]
    return (np.clip(f, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)


def detail(im, ops: dict, full=None):
    """The Detail part of an edit on a whole PIL picture (what the saved file gets). Unchanged when none is set.
    `full`: the full picture's (w, h) when `im` is a smaller copy of it (the editor's small result picture)."""
    from PIL import Image
    g = detail_plan(ops or {})
    if g is None:
        return im
    alpha = im.getchannel("A") if "A" in im.getbands() else None
    rgb = np.asarray(im.convert("RGB"))
    out = Image.fromarray(detail_apply(rgb, g, detail_context(rgb), full or (rgb.shape[1], rgb.shape[0])), "RGB")
    if alpha is not None:
        out.putalpha(alpha)
    return out


# ══ D · CROP, COMPLETE ══════════════════════════════════════════════════════════════════════════════════════════
# Perspective (after the straighten, before the crop) and the finish (after light and colour): a mat round the
# picture, rounded corners, a canvas of another shape filled with a colour or with the picture itself, blurred.
PERS_MAX = 0.35               # a slider at its end makes one edge this much longer than the opposite one
MAT_MAX = 0.12                # a border at its end is this share of the picture's short side, on every side
CANVAS = {"1:1": 1.0, "4:5": 0.8, "5:4": 1.25, "3:2": 1.5, "2:3": 2.0 / 3.0, "16:9": 16.0 / 9.0, "9:16": 9.0 / 16.0, "4:3": 4.0 / 3.0, "3:4": 0.75}


def _num(ops, k, lo, hi, d=0.0):
    try:
        v = float(ops.get(k, d))
    except (TypeError, ValueError):
        return d
    return d if v != v or v in (float("inf"), float("-inf")) else max(lo, min(hi, v))


def pers_corners(v: float, h: float):
    """Where the frame's four corners go (top-left, top-right, bottom-right, bottom-left, in shares of the frame):
    one edge is made longer, never shorter, so the frame stays full. PhotoEditMath.persCorners is the same."""
    v, h = max(-1.0, min(1.0, v)) * PERS_MAX, max(-1.0, min(1.0, h)) * PERS_MAX
    p = [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]
    if v > 0:
        p[0][0] -= v / 2; p[1][0] += v / 2
    elif v < 0:
        p[3][0] += v / 2; p[2][0] -= v / 2
    if h > 0:
        p[0][1] -= h / 2; p[3][1] += h / 2
    elif h < 0:
        p[1][1] += h / 2; p[2][1] -= h / 2
    return p


def square_to_quad(p):
    """The 3 x 3 matrix that takes the unit square to the quad p (Heckbert's closed form; PhotoEditMath has it too)."""
    (x0, y0), (x1, y1), (x2, y2), (x3, y3) = p
    dx1, dx2, dx3 = x1 - x2, x3 - x2, x0 - x1 + x2 - x3
    dy1, dy2, dy3 = y1 - y2, y3 - y2, y0 - y1 + y2 - y3
    den = dx1 * dy2 - dx2 * dy1
    g = (dx3 * dy2 - dx2 * dy3) / den if den else 0.0
    h = (dx1 * dy3 - dx3 * dy1) / den if den else 0.0
    return np.array([[x1 - x0 + g * x1, x3 - x0 + h * x3, x0], [y1 - y0 + g * y1, y3 - y0 + h * y3, y0], [g, h, 1.0]], np.float64)


def quad_matrix(quad, to):
    """Four corners of a photographed page (x0, y0 ... x3, y3: top-left, top-right, bottom-right, bottom-left, in
    shares of the frame) brought onto the rectangle `to` (x, y, w, h). None when they are not both there and sound.
    PhotoEditMath.quadMatrix is the same."""
    try:
        q = [float(x) for x in quad]
        t = [float(x) for x in to]
        if len(q) != 8 or len(t) != 4 or not all(x == x and abs(x) < 10 for x in q + t) or t[2] <= 0 or t[3] <= 0:
            return None
        src = square_to_quad([(q[0], q[1]), (q[2], q[3]), (q[4], q[5]), (q[6], q[7])])
        dst = square_to_quad([(t[0], t[1]), (t[0] + t[2], t[1]), (t[0] + t[2], t[1] + t[3]), (t[0], t[1] + t[3])])
        if abs(np.linalg.det(src)) < 1e-9:
            return None
        return dst @ np.linalg.inv(src)
    except (TypeError, ValueError):
        return None


def perspective(im, ops: dict):
    """The two perspective sliders on a PIL picture (the straightened frame): unchanged when both are 0."""
    from PIL import Image
    v, h = _num(ops, "persV", -1, 1), _num(ops, "persH", -1, 1)
    page = quad_matrix(ops.get("quad"), ops.get("quadTo"))
    if page is None and abs(v) < 1e-6 and abs(h) < 1e-6:
        return im
    cv2 = _cv()
    w, hh = im.size
    s = np.diag([float(w), float(hh), 1.0])
    m = s @ (page if page is not None else square_to_quad(pers_corners(v, h))) @ np.linalg.inv(s)
    # pixel centres: the editor's matrix works on the frame's edges (0..w), the picture's samples sit half a pixel in
    half = np.array([[1, 0, 0.5], [0, 1, 0.5], [0, 0, 1.0]])
    m = np.linalg.inv(half) @ m @ half
    out = cv2.warpPerspective(np.asarray(im), m, (w, hh), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
    return Image.fromarray(out, im.mode)


def _colour(s, d=(255, 255, 255)):
    s = str(s or "").strip().lstrip("#")
    try:
        return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4)) if len(s) == 6 else d
    except ValueError:
        return d


def finish_plan(ops: dict):
    mat, corners = _num(ops, "border", 0, 1), _num(ops, "corners", 0, 1)
    shape = CANVAS.get(str(ops.get("canvas") or ""), 0.0)
    return None if mat <= 0 and corners <= 0 and not shape else {"mat": mat, "corners": corners, "shape": shape, "fill": str(ops.get("fill") or "#ffffff")}


def finish_size(w: int, h: int, g: dict):
    """The size of the finished picture for a w x h picture: (W, H, x, y) with the picture's place in it."""
    b = int(round(g["mat"] * MAT_MAX * min(w, h)))
    W, H = w + 2 * b, h + 2 * b
    if g["shape"]:
        if W / float(H) < g["shape"]:
            W = int(round(H * g["shape"]))
        else:
            H = int(round(W / g["shape"]))
    return W, H, (W - w) // 2, (H - h) // 2


def finish(im, ops: dict):
    """The mat, the rounded corners and the canvas, on the picture as it is after everything else."""
    from PIL import Image, ImageDraw, ImageFilter
    g = finish_plan(ops or {})
    if g is None:
        return im
    w, h = im.size
    W, H, x, y = finish_size(w, h, g)
    mask = None
    if g["corners"] > 0:
        r = g["corners"] * 0.5 * min(w, h)
        k = 4 if max(w, h) <= 2500 else 2
        big = Image.new("L", (w * k, h * k), 0)
        ImageDraw.Draw(big).rounded_rectangle((0, 0, w * k - 1, h * k - 1), radius=r * k, fill=255)
        mask = big.resize((w, h), Image.LANCZOS)
        if "A" in im.getbands():
            mask = Image.fromarray((np.asarray(mask, np.uint16) * np.asarray(im.getchannel("A"), np.uint16) // 255).astype(np.uint8), "L")
    elif "A" in im.getbands():
        mask = im.getchannel("A")
    if (W, H) == (w, h):                                        # corners alone: the corners are see-through
        out = im.convert("RGBA")
        out.putalpha(mask)
        return out
    if g["fill"] == "blur":
        k = max(W / float(w), H / float(h)) * 1.08
        cover = im.convert("RGB").resize((max(1, int(math.ceil(w * k))), max(1, int(math.ceil(h * k)))), Image.BILINEAR)
        left, top = (cover.width - W) // 2, (cover.height - H) // 2
        bg = cover.crop((left, top, left + W, top + H)).filter(ImageFilter.GaussianBlur(0.04 * max(W, H))).point(lambda v: int(v * 0.82))
    else:
        bg = Image.new("RGB", (W, H), _colour(g["fill"]))
    bg.paste(im.convert("RGB"), (x, y), mask)
    return bg


# ══ E · RETOUCH ═════════════════════════════════════════════════════════════════════════════════════════════════
# Brushes on the picture as it was decoded, before everything else, in its own full-size pixels. Each stroke is one
# step: {"t": tool, "pts": [x, y, x, y ...], "r": radius, "s": strength 0..1, "src": [x, y] (clone: where the
# first point copies from)}. Every step touches only the pixels round its stroke, so a 24 MP picture is as quick
# as a small one, and the editor's helper keeps the retouched picture and adds each new stroke to it.
#   heal    spot removal: the stroke is cut into short pieces; for each, the place nearby whose surroundings look
#           most like this one's is found (not a smear: real texture from the picture), and laid in with its
#           colours settled into the edge all round (Poisson), so no seam shows
#   clone   the pixels from where you pointed, laid in under a soft-edged brush
#   redeye  the red of a flash in a pupil, taken down to the eye's own dark
#   skin    one band of structure (blotches, shadows of lines) taken down; pores and hair, finer than the band, stay
#   eyes    lifted and a little crisper;   teeth   less yellow and a little lighter, lips and gums left alone
RETOUCH_TOOLS = ("heal", "clone", "redeye", "skin", "eyes", "teeth")


def _stroke(pts, r, w, h, pad, soft=True):
    """The brush's cover for a stroke: (x0, y0, x1, y1) of the piece of picture it needs and a float mask 0..1 there."""
    cv2 = _cv()
    p = np.array(pts, np.float64).reshape(-1, 2)
    x0, y0 = int(max(0, math.floor(p[:, 0].min() - r - pad))), int(max(0, math.floor(p[:, 1].min() - r - pad)))
    x1, y1 = int(min(w, math.ceil(p[:, 0].max() + r + pad + 1))), int(min(h, math.ceil(p[:, 1].max() + r + pad + 1)))
    if x1 - x0 < 2 or y1 - y0 < 2:
        return None, None
    m = np.zeros((y1 - y0, x1 - x0), np.uint8)
    q = np.round((p - [x0, y0]) * 16).astype(np.int32)
    rr = max(1, int(round((r * 0.78 if soft else r) * 16)))
    if len(q) > 1:
        cv2.polylines(m, [q.reshape(-1, 1, 2)], False, 255, max(1, int(round(2 * rr / 16.0))), cv2.LINE_AA, 4)
    for a in (q[0], q[-1]):
        cv2.circle(m, (int(a[0]), int(a[1])), rr, 255, -1, cv2.LINE_AA, 4)
    f = m.astype(np.float32) / 255.0
    if soft:
        f = cv2.GaussianBlur(f, (0, 0), max(0.5, 0.3 * r))
    return (x0, y0, x1, y1), f


def _pieces(pts, r):
    """A stroke cut into pieces about two brush radii long (a single press is one piece)."""
    p = np.array(pts, np.float64).reshape(-1, 2)
    if len(p) < 2:
        return [p]
    seg = np.hypot(*np.diff(p, axis=0).T)
    at = np.concatenate([[0.0], np.cumsum(seg)])
    if at[-1] < 1e-6:
        return [p[:1]]
    n = max(1, int(math.ceil(at[-1] / max(2.0, r))))
    t = np.linspace(0, at[-1], n + 1)
    dense = np.stack([np.interp(t, at, p[:, 0]), np.interp(t, at, p[:, 1])], axis=1)
    k = 2
    return [dense[i:i + k + 1] for i in range(0, len(dense) - 1, k)]


def _heal_piece(rgb, pts, r, avoid=None):
    cv2 = _cv()
    h, w = rgb.shape[:2]
    ring = int(max(6, round(1.1 * r)))
    box, hole = _stroke(pts, r, w, h, ring + 2, soft=False)
    if box is None:
        return
    x0, y0, x1, y1 = box
    bw, bh = x1 - x0, y1 - y0
    hole = (hole > 0.5).astype(np.uint8)
    hole[[0, -1], :] = 0
    hole[:, [0, -1]] = 0
    if not hole.any():
        return
    # where to take it from: the place within reach whose surroundings (the ring round the hole) match best
    reach = int(max(48, 4 * max(bw, bh)))
    sx0, sy0, sx1, sy1 = max(0, x0 - reach), max(0, y0 - reach), min(w, x1 + reach), min(h, y1 + reach)
    k = min(1.0, 72.0 / max(bw, bh))
    area = rgb[sy0:sy1, sx0:sx1]
    tmpl, ringm = rgb[y0:y1, x0:x1], (1 - cv2.dilate(hole, np.ones((3, 3), np.uint8))).astype(np.uint8)
    # the rest of the stroke is the fault itself (the wire goes on past this piece): it is neither compared with
    # nor taken from
    bad = np.zeros((sy1 - sy0, sx1 - sx0), np.float32)
    if avoid is not None:
        (ax0, ay0, ax1, ay1), am = avoid
        ix0, iy0, ix1, iy1 = max(ax0, sx0), max(ay0, sy0), min(ax1, sx1), min(ay1, sy1)
        if ix1 > ix0 and iy1 > iy0:
            bad[iy0 - sy0:iy1 - sy0, ix0 - sx0:ix1 - sx0] = am[iy0 - ay0:iy1 - ay0, ix0 - ax0:ix1 - ax0]
        bad = cv2.dilate(bad, np.ones((3, 3), np.uint8))
        ringm = ringm * (bad[y0 - sy0:y1 - sy0, x0 - sx0:x1 - sx0] < 0.5).astype(np.uint8)
    holem = hole.astype(np.float32)
    if k < 1:
        size = (max(2, round(bw * k)), max(2, round(bh * k)))
        area = cv2.resize(area, (max(2, round(area.shape[1] * k)), max(2, round(area.shape[0] * k))), interpolation=cv2.INTER_AREA)
        bad = cv2.resize(bad, (area.shape[1], area.shape[0]), interpolation=cv2.INTER_AREA)
        tmpl = cv2.resize(tmpl, size, interpolation=cv2.INTER_AREA)
        ringm = cv2.resize(ringm, size, interpolation=cv2.INTER_NEAREST)
        holem = cv2.resize(holem, size, interpolation=cv2.INTER_AREA)
    if area.shape[0] <= tmpl.shape[0] or area.shape[1] <= tmpl.shape[1] or not ringm.any():
        return
    # (compared a little softened: an edge or a line that runs through the place decides, not the grain)
    soft = max(0.8, 1.6 * k)
    score = cv2.matchTemplate(cv2.GaussianBlur(area.astype(np.float32), (0, 0), soft), cv2.GaussianBlur(tmpl.astype(np.float32), (0, 0), soft),
                              cv2.TM_SQDIFF, mask=np.repeat(ringm[..., None], 3, 2).astype(np.float32))
    score = np.nan_to_num(score, nan=np.inf, posinf=np.inf)
    hy, hx = np.nonzero(hole)
    hw, hh = (hx.max() - hx.min() + 1) * k, (hy.max() - hy.min() + 1) * k
    ox, oy = (x0 - sx0) * k, (y0 - sy0) * k                          # this place itself, in the search picture
    yy, xx = np.indices(score.shape)
    score[(np.abs(xx - ox) < hw + 2) & (np.abs(yy - oy) < hh + 2)] = np.inf      # not from under the spot itself
    if avoid is not None:                                           # ... and not from anywhere the stroke lies
        score[cv2.matchTemplate(bad, holem, cv2.TM_CCORR) > 0.5] = np.inf
    if not np.isfinite(score).any():
        return
    by, bx = np.unravel_index(int(np.argmin(score)), score.shape)
    px, py = int(round(sx0 + bx / k)), int(round(sy0 + by / k))
    px, py = max(0, min(w - bw, px)), max(0, min(h - bh, py))
    patch = np.ascontiguousarray(rgb[py:py + bh, px:px + bw])
    dst = np.ascontiguousarray(rgb[y0:y1, x0:x1])
    mask = cv2.dilate(hole, np.ones((3, 3), np.uint8)) * 255
    mask[[0, -1], :] = 0
    mask[:, [0, -1]] = 0
    my, mx = np.nonzero(mask)
    centre = (int((mx.min() + mx.max()) // 2), int((my.min() + my.max()) // 2))
    try:
        rgb[y0:y1, x0:x1] = cv2.seamlessClone(patch, dst, mask, centre, cv2.NORMAL_CLONE)
    except cv2.error:
        soft = cv2.GaussianBlur(mask.astype(np.float32) / 255.0, (0, 0), max(1.0, 0.3 * r))[..., None]
        rgb[y0:y1, x0:x1] = (dst * (1 - soft) + patch * soft + 0.5).astype(np.uint8)


def retouch(rgb, steps, start=0):
    """The retouch steps from `start` on, laid into `rgb` (uint8 h x w x 3, changed in place and returned)."""
    cv2 = _cv()
    h, w = rgb.shape[:2]
    lng = float(max(w, h))
    for st in (steps or [])[start:]:
        try:
            t = str(st.get("t"))
            pts = [float(v) for v in st.get("pts") or []]
            r = max(1.0, min(0.25 * lng, float(st.get("r") or 0)))
            s = max(0.0, min(1.0, float(st.get("s", 1.0))))
            if t not in RETOUCH_TOOLS or len(pts) < 2 or len(pts) % 2 or not all(v == v and abs(v) < 1e7 for v in pts):
                continue
            if t == "heal":
                sbox, sm = _stroke(pts, r, w, h, 2, soft=False)
                if sbox is None:
                    continue
                whole = (sbox, (sm > 0.5).astype(np.float32))
                for piece in _pieces(pts, r):
                    _heal_piece(rgb, piece.reshape(-1).tolist(), r, whole)
                continue
            pad = int(math.ceil(3 * max(4.0, 0.006 * lng))) + 2 if t == "skin" else int(math.ceil(r)) + 2
            box, m = _stroke(pts[:2] if t == "redeye" else pts, r, w, h, pad, soft=t != "redeye")
            if box is None:
                continue
            x0, y0, x1, y1 = box
            f = rgb[y0:y1, x0:x1].astype(np.float32) / 255.0
            if t == "clone":
                src = st.get("src") or []
                dx, dy = int(round(float(src[0]) - pts[0])), int(round(float(src[1]) - pts[1]))
                ax0, ay0, ax1, ay1 = max(0, x0 + dx), max(0, y0 + dy), min(w, x1 + dx), min(h, y1 + dy)
                if ax1 <= ax0 or ay1 <= ay0:
                    continue
                from_ = np.zeros_like(f)
                ok = np.zeros(m.shape, np.float32)
                from_[ay0 - dy - y0:ay1 - dy - y0, ax0 - dx - x0:ax1 - dx - x0] = rgb[ay0:ay1, ax0:ax1].astype(np.float32) / 255.0
                ok[ay0 - dy - y0:ay1 - dy - y0, ax0 - dx - x0:ax1 - dx - x0] = 1.0
                a = (m * ok * s)[..., None]
                out = f * (1 - a) + from_ * a
            elif t == "redeye":
                top = np.maximum(f[..., 1], f[..., 2])
                red = np.clip((f[..., 0] / (top + 0.02) - 1.5) / 0.5, 0.0, 1.0) * (f[..., 0] > 0.2)
                n = 2 * int(max(1, round(0.035 * r))) + 1                          # (the pupil's soft rim is red as well)
                red = cv2.dilate(red.astype(np.float32), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (n, n)))
                glint = np.clip((f.min(axis=2) - 0.55) / 0.2, 0.0, 1.0)             # the light in the eye is not red: it stays
                m = cv2.GaussianBlur(m, (0, 0), max(0.6, 0.08 * r))
                a = (cv2.GaussianBlur(red.astype(np.float32), (0, 0), max(0.6, 0.04 * r)) * (1.0 - glint) * m)[..., None]
                dark = np.repeat(((f[..., 1] + f[..., 2]) * 0.5 * 0.75)[..., None], 3, 2)
                out = f * (1 - a) + dark * a
            elif t == "skin":
                s1, s2 = max(1.0, 0.0008 * lng), max(4.0, 0.006 * lng)
                b1 = cv2.GaussianBlur(f, (0, 0), s1)
                band = b1 - cv2.GaussianBlur(b1, (0, 0), math.sqrt(s2 * s2 - s1 * s1))
                out = f - (m * s)[..., None] * 0.95 * (np.float32(0.09) * np.tanh(band / np.float32(0.09)))
            elif t == "eyes":
                a = (m * s)[..., None]
                lift = 1.0 - (1.0 - f) ** 1.45
                crisp = lift + 0.6 * (lift - cv2.GaussianBlur(lift, (0, 0), max(1.0, 0.25 * r)))
                out = f * (1 - a) + crisp * a
            else:                                                       # teeth
                y = _lum_of(f)
                yellow = np.clip((np.minimum(f[..., 0], f[..., 1]) - f[..., 2] - 0.015) / 0.09, 0.0, 1.0) * (f[..., 0] < 1.6 * f[..., 1] + 0.02)
                grey = (f.max(axis=2) - f.min(axis=2)) < 0.25 * f.max(axis=2)          # (lips and gums are not: they stay)
                a = (m * s * np.maximum(yellow, 0.25 * ((y > 0.45) & grey)))[..., None]
                white = (y[..., None] + (f - y[..., None]) * 0.25) * 1.10
                out = f * (1 - a) + white * a
            rgb[y0:y1, x0:x1] = (np.clip(out, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
        except (TypeError, ValueError, IndexError, AttributeError):
            continue
    return rgb


def retouch_image(im, steps):
    """The retouch steps on a PIL picture (what the saved file gets). Unchanged when there are none."""
    from PIL import Image
    if not isinstance(steps, list) or not steps:
        return im
    alpha = im.getchannel("A") if "A" in im.getbands() else None
    out = Image.fromarray(retouch(np.array(im.convert("RGB")), steps), "RGB")
    if alpha is not None:
        out.putalpha(alpha)
    return out
