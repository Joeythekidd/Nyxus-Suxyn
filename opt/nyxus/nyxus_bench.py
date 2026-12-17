#!/usr/bin/env python3
"""
NYXUS Bench — the field a window's EMPTY AREAS stand on.

Owner, 2026-09-07: "apps still only got small areas done it needs to be fully
complete ... make sure there nice colors and everything goes good together".

⚠ THE DEFECT THIS EXISTS FOR, MEASURED RATHER THAN DESCRIBED. Every app in
this build has polished CONTROLS and a near-void everywhere else, and the
empty areas are most of what he sees. Sampled on the caged render at
1280x720, as a fraction of WINDOW pixels within Manhattan distance 18 of
VOID (2, 5, 6) — the ruler, stated with every figure it produces:

    Files    64.1%      Drop    57.5%      Backup  52.5%
    Archive  17.2%      Help     4.4%

A window that is 64% void is not a dark theme, it is an unpainted one.

⚠ WHAT THIS IS NOT. It is not a scrim, not a veil, and not a flat fill one
rung up. All three have already failed here:

  · A FLAT FILL ONE RUNG UP is what SURFACE already is, and SURFACE
    (4, 11, 14) is itself only Manhattan 16 from the void — INSIDE the
    ruler. Painting a pane `surface` moves the number by nothing at all,
    which is why five lanes have "treated" these panes and the panes still
    measure void. The rung ladder is real and it is far too compressed to
    be the answer to a big empty area on its own.
  · A VEIL over the whole window is `WIP-783`, which cost 96% of the
    wallpaper, and the ruling that came out of it: measure BENEATH the
    mask, never through it. This paints INSIDE named regions and never
    over the window.
  · AN ALPHA SCRIM to hold the numbers down is round 1 of Media's wall
    (TRK-3823): a scrim moves the MEDIAN back where you want it and leaves
    the EXTREME free, and the extreme is what breaks type — the brightest
    pixel under a 0.87 scrim measured 3.88:1, below the floor, with the
    scrim itself making the breach unobservable. The band here is a CLAMP,
    which bounds the tail, which is the property the floor is about.

⚠ THE MECHANISM IS MEDIA'S, DELIBERATELY, AND IT IS NOT RE-INVENTED HERE.
`nyxus_media.WallBackdrop` is the proven answer to exactly this defect — a
texture built from interpolated noise fields, drawn ONCE into a cached
`cairo.ImageSurface` keyed on widget size, then compressed into a band by a
256-entry LUT applied with `bytes.translate`. Every one of those decisions
is load-bearing and every one of them is kept. What is different is the
PICTURE (a graffitied concrete wall belongs to Media and nothing else) and
the way the band is DERIVED.

── THE BAND, AND WHY BOTH ENDS ARE COMPUTED ───────────────────────────────

A ground has exactly two ways to be wrong, and this file pins each end
against a value the build already holds, at runtime, from `nyxus_palette`:

  FLOOR — "the empty ground is never closer to the void than one rung."
    One rung is not a number picked to clear a threshold; it is
    Manhattan(ELEVATED, SURFACE), the step the ladder already takes between
    its own two named grounds. If a pane may not sit within a rung-step of
    the void, its darkest pixel is placed exactly a rung off it.

  CEILING — "the ground never outshines the card standing on it."
    Depth is the SEQUENCE (DESIGN_DEPTH rule 1), and a ground brighter than
    the cards on it inverts the sequence and turns every row into a hole.
    So the brightest pixel of the field is held at the relative luminance of
    ELEVATED — the card rung — and no higher.

Both are solved for on the ramp VOID -> `tone`, so a family with a deeper
accent gets a narrower band automatically instead of a hand-tuned one.

⚠ AND THE TYPE FLOOR IS MEASURED EVEN THOUGH IT DOES NOT BIND. `ceiling()`
also computes the brightest ground the dimmest type landing on it can stand
at 4.5:1, and takes the MINIMUM of the two. On the azure family the card
rung binds first by a wide margin, so the contrast rail is never the active
one — and it is still computed, still returned, and still printed by
`--check`, because an exemption may suppress a failure and must never
suppress the measurement (AGENTS.md, the exempt-but-MEASURED rule). The day
someone widens the band, the rail that starts binding says so by itself.

── COST ───────────────────────────────────────────────────────────────────
One build per (size, tone), cached; every repaint after that is a fill plus
a single `mask()`. No timer, no animation, no shader, no per-frame work. He
killed a live wallpaper for lagging this machine.

    python3 nyxus_bench.py --check      # prints the derivation and asserts

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import logging
import os
import random
import sys

sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")

log = logging.getLogger("nyxus.bench")

try:
    from nyxus_palette import VOID, SURFACE, ELEVATED, GREY_TERTIARY
except Exception:                                     # pragma: no cover
    # Same discipline as every other app-layer fallback in this tree: the
    # canonical stops, so a machine with no palette module gets a flatter
    # window rather than an untraceable hex.
    VOID = "#020506"
    SURFACE = "#040b0e"
    ELEVATED = "#071318"
    GREY_TERTIARY = "#a8aecc"


# ══ colour arithmetic, so nothing below is a typed constant ═══════════════

def _rgb(h: str):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _lin(c: int) -> float:
    x = c / 255.0
    return x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4


def luminance(rgb) -> float:
    """WCAG relative luminance of an (r, g, b) byte triple."""
    r, g, b = rgb
    return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b)


def contrast(a, b) -> float:
    la, lb = luminance(a), luminance(b)
    hi, lo = (la, lb) if la >= lb else (lb, la)
    return (hi + 0.05) / (lo + 0.05)


def manhattan(a, b) -> int:
    return sum(abs(x - y) for x, y in zip(a, b))


def _lerp(a, b, v):
    return tuple(a[i] + (b[i] - a[i]) * v for i in range(3))


# ⚠ ONE RUNG. Not a threshold and not a taste: the distance the build's own
# ladder already puts between its two named grounds. Computed, so it tracks
# the palette instead of describing a version of it.
RUNG_STEP = manhattan(_rgb(ELEVATED), _rgb(SURFACE))

TYPE_FLOOR = 4.5          # WCAG AA body text, the floor this build uses


def band(tone: str, dim_text: str = GREY_TERTIARY):
    """Solve the two rails on the ramp VOID -> tone.

    Returns (v_lo, v_hi, why) where `why` records which rail bound the
    ceiling and what BOTH of them measured — an exemption may suppress a
    failure, never the measurement.
    """
    void = _rgb(VOID)
    tint = _rgb(tone)
    card_l = luminance(_rgb(ELEVATED))
    text = _rgb(dim_text)

    span = manhattan(tint, void)          # Manhattan is linear along a lerp
    v_lo = min(1.0, RUNG_STEP / float(span)) if span else 1.0

    # The two ceilings, both measured, ON THE ROUNDED COLOUR.
    #
    # ⚠ AND ROUNDED IS NOT A DETAIL. The first cut solved the rails against
    # the exact real-valued lerp and then reported the rounded endpoint, so
    # `--check` failed its own derivation by 0.00011 of luminance: the value
    # it solved for and the value that gets painted were different numbers.
    # A ground is a byte per channel — no other colour is reachable — so the
    # rail is solved against the pixel that actually lands. Same shape as
    # the ruler rule one layer down: assert the output, not the input.
    v_card = 0.0
    v_text = 0.0
    for i in range(1001):
        v = i / 1000.0
        c = tuple(int(round(x)) for x in _lerp(void, tint, v))
        if luminance(c) <= card_l:
            v_card = v
        if contrast(c, text) >= TYPE_FLOOR:
            v_text = v
    v_hi = min(v_card, v_text)

    # ⚠ THE COLLAPSE, AND WHY IT IS RECORDED RATHER THAN SWALLOWED.
    # If the two rails cross — a tone too dark to hold a rung below the card
    # rung — the band has no width: the field would be one flat value, which
    # is the defect this whole module exists to end, wearing the module's own
    # name. It degrades to a flat rung rather than inverting the ladder, and
    # it SAYS SO in `why`, because `check()` has to be able to fail on it.
    collapsed = v_hi <= v_lo
    if collapsed:
        log.warning("ground: tone %s cannot hold a rung below the card "
                    "(v_lo=%.3f v_hi=%.3f)", tone, v_lo, v_hi)
        v_hi = v_lo

    # ⚠ `why` IS BUILT AFTER THE COLLAPSE, AND THE FIRST CUT BUILT IT BEFORE.
    # That is not tidiness. Deliberately breaking `RUNG_STEP` to prove the
    # gate fires in both directions (AGENTS.md: watch it pass, break the
    # condition, watch it fail) produced a band of 0.726..0.726 — no width,
    # no texture, a floor 62 off the void — and audit item 49 printed OK for
    # all five families, because `ceil_rgb` had been captured from the
    # PRE-COLLAPSE v_hi. The gate was measuring a colour that is never
    # painted. Same class as every other gate failure recorded in AGENTS.md:
    # it ran, it passed, and it did not cover what broke.
    why = {
        "rung_step": RUNG_STEP,
        "span": span,
        "v_card": v_card,
        "v_text": v_text,
        "collapsed": collapsed,
        "bound_by": "card rung" if v_card <= v_text else "type floor",
        "floor_rgb": tuple(int(round(x)) for x in _lerp(void, tint, v_lo)),
        "ceil_rgb": tuple(int(round(x)) for x in _lerp(void, tint, v_hi)),
    }
    why["contrast_at_ceiling"] = contrast(why["ceil_rgb"], text)
    return v_lo, v_hi, why


# ══ the field ════════════════════════════════════════════════════════════
#
# ⚠ EVERY SHAPE IS A NOISE FIELD, NOT A DRAWN OUTLINE. Media learned this
# the expensive way: paint drawn as soft-edged polygons read as low-poly
# clip art and the owner's verdict was "cheesy and like a hobby". Texture is
# a noise problem. Interpolating a small random grid up to the widget IS
# value noise and it costs a bytearray instead of a million Python loops.
#
# The picture is NOT Media's wall. This is a cold field: broad swell,
# fine grain, a light seated in one corner, and a horizon of faint strata.
# Nothing figurative, nothing with an edge you could name.

_SEED = 20260907


def _noise_surface(rnd, nw: int, nh: int, keep: list):
    import cairo
    stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_A8, nw)
    data = bytearray(stride * nh)
    for y in range(nh):
        data[y * stride:y * stride + nw] = rnd.randbytes(nw)
    keep.append(data)          # create_for_data does NOT copy; a collected
                               # buffer is a use-after-free inside cairo
    return cairo.ImageSurface.create_for_data(
        memoryview(data), cairo.FORMAT_A8, nw, nh, stride)


def _field(rnd, nw, nh, w, h, keep):
    import cairo
    surf = _noise_surface(rnd, max(2, nw), max(2, nh), keep)
    pat = cairo.SurfacePattern(surf)
    pat.set_filter(cairo.FILTER_BILINEAR)
    pat.set_extend(cairo.EXTEND_PAD)
    m = cairo.Matrix()
    m.scale(max(2, nw) / float(w), max(2, nh) / float(h))
    pat.set_matrix(m)
    return pat


def _fit(surf, lo_byte: int, hi_byte: int):
    """Compress the finished field into [lo_byte, hi_byte].

    A 256-entry LUT applied with `bytes.translate` — one C pass over the
    buffer, which is the per-pixel clamp cairo cannot express and Python
    cannot afford to loop.

    ⚠ THE SCALE COMES FROM PERCENTILES, NOT MIN AND MAX, and p10/p90 rather
    than p2/p98. Media measured both: scaling by the extremes lets one
    bright pixel set the scale for the whole field (its factor fell to
    0.131 and the texture went invisible while every number still looked
    right), and p2/p98 puts almost everything near the middle of the band,
    so the field uses a fifth of the contrast it is allowed and reads flat.
    p10/p90 lets the tails clamp against the rails — which is what the
    clamp is FOR — and the picture uses the whole band it is legally given.
    """
    data = surf.get_data()
    raw = bytes(data)
    step = 4 * 29
    sample = raw[0::step] + raw[1::step] + raw[2::step]
    hist = [sample.count(i) for i in range(256)]
    n = max(1, len(sample))

    def pct(f):
        want, run = f * n, 0
        for v, c in enumerate(hist):
            run += c
            if run >= want:
                return v
        return 255

    lo, mid, hi = pct(0.10), pct(0.5), pct(0.90)
    ground = (lo_byte + hi_byte) / 2.0
    up = (hi_byte - ground) / max(1.0, hi - mid)
    dn = (ground - lo_byte) / max(1.0, mid - lo)
    k = min(up, dn)
    lut = bytes(min(hi_byte, max(lo_byte, int(ground + (v - mid) * k + 0.5)))
                for v in range(256))
    data[:] = raw.translate(lut)
    surf.mark_dirty()
    return lo, mid, hi, k


def _build_mask(w: int, h: int, lo_byte: int, hi_byte: int):
    """The field as an A8 alpha mask over VOID.

    Built greyscale in RGB24 (the LUT is a whole-buffer translate and an
    alpha channel in the same buffer would be remapped with it), then the
    red channel is lifted out as A8. Painted through `cr.mask()` the result
    is exactly lerp(VOID, tone, v) per pixel, with v bounded by the band —
    the clamp and the colour are the same operation.
    """
    import cairo
    rnd = random.Random(_SEED)
    keep: list = []
    surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
    cr = cairo.Context(surf)

    # 1 · the swell. A broad diagonal ramp: the field is lit from the head
    #     and seats toward the foot, which is the same gesture the widget
    #     material's SWELL_GROUND makes at card scale.
    g = cairo.LinearGradient(0, 0, w * 0.35, h)
    g.add_color_stop_rgb(0.0, 0.72, 0.72, 0.72)
    g.add_color_stop_rgb(0.55, 0.50, 0.50, 0.50)
    g.add_color_stop_rgb(1.0, 0.34, 0.34, 0.34)
    cr.set_source(g)
    cr.paint()

    # 2 · grain, four octaves. Light and dark are drawn separately because
    #     an A8 mask cannot be inverted in place.
    for cells, amp in ((5, 0.20), (11, 0.15), (27, 0.10), (61, 0.06)):
        nh = max(2, int(cells * h / float(w)))
        for light in (1.0, 0.0):
            cr.set_source_rgba(light, light, light, amp)
            cr.mask(_field(rnd, cells, nh, w, h, keep))

    # 3 · strata. STRUCTURE, not a motif — a horizon every ~96 px, a dark
    #     recess with a lit arris, then buried under a patchy coat so it
    #     reads only where the field has worn through. You should read
    #     "a surface with a history" and never count the lines.
    y = -30.0
    while y < h + 96:
        j = rnd.uniform(-3.0, 3.0)
        cr.set_source_rgba(0, 0, 0, 0.10)
        cr.rectangle(0, y + j, w, 5)
        cr.fill()
        cr.set_source_rgba(1, 1, 1, 0.045)
        cr.rectangle(0, y + j, w, 1.1)
        cr.fill()
        y += 96
    for cells, amp in ((4, 0.50), (9, 0.32)):
        cr.set_source_rgba(0.5, 0.5, 0.5, amp)
        cr.mask(_field(rnd, cells, max(2, int(cells * h / float(w))),
                       w, h, keep))

    # 4 · the light. One soft source off the head corner — the thing that
    #     makes a flat field read as a lit surface rather than a texture
    #     swatch. Radial, well outside the frame, so no part of it has an
    #     edge inside the pane.
    r = max(w, h) * 1.15
    lightsrc = cairo.RadialGradient(w * 0.18, -h * 0.10, 0,
                                    w * 0.18, -h * 0.10, r)
    lightsrc.add_color_stop_rgba(0.0, 1, 1, 1, 0.30)
    lightsrc.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
    cr.set_source(lightsrc)
    cr.paint()

    # 5 · the seat. Corners fall away, so the pane sits in the window
    #     instead of being pasted onto it.
    vig = cairo.RadialGradient(w * 0.5, h * 0.45, min(w, h) * 0.20,
                               w * 0.5, h * 0.45, max(w, h) * 0.78)
    vig.add_color_stop_rgba(0.0, 0, 0, 0, 0.0)
    vig.add_color_stop_rgba(1.0, 0, 0, 0, 0.34)
    cr.set_source(vig)
    cr.paint()

    stats = _fit(surf, lo_byte, hi_byte)

    # RGB24 is BGRx in memory; any channel of a greyscale field is the
    # field, so take the first and let A8's own stride own the copy.
    src = bytes(surf.get_data())
    src_stride = surf.get_stride()
    a_stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_A8, w)
    out = bytearray(a_stride * h)
    for yy in range(h):
        row = src[yy * src_stride:yy * src_stride + w * 4]
        out[yy * a_stride:yy * a_stride + w] = row[0::4]
    mask = cairo.ImageSurface.create_for_data(
        memoryview(out), cairo.FORMAT_A8, w, h, a_stride)
    return mask, out, stats


class _Cache:
    """One field per (w, h, lo, hi). Windows resize in steps; a handful of
    entries covers a session and the whole point is that nothing is drawn
    per frame."""

    def __init__(self, limit: int = 8):
        self._d: dict = {}
        self._order: list = []
        self._limit = limit

    def get(self, key):
        return self._d.get(key)

    def put(self, key, value):
        if key not in self._d:
            self._order.append(key)
            while len(self._order) > self._limit:
                self._d.pop(self._order.pop(0), None)
        self._d[key] = value


_CACHE = _Cache()


def _mask_for(w: int, h: int, lo_byte: int, hi_byte: int):
    key = (w, h, lo_byte, hi_byte)
    hit = _CACHE.get(key)
    if hit is not None:
        return hit
    built = _build_mask(w, h, lo_byte, hi_byte)
    _CACHE.put(key, built)
    return built


# ⚠ `reach` — HOW MUCH OF THE BAND ONE REGION IS ALLOWED, and it exists
# because a window with a deck on it needs the SEQUENCE and has only one
# band to spend. Drop is the case: its two decks are the big empty regions,
# but the surround between and below them is empty too, and giving both the
# same field would leave the deck reading as part of the window rather than
# as a region of it.
#
# So the surround takes the BOTTOM of the band and the deck takes all of
# it — one material, one tone, one derivation, two reaches. The floor never
# moves (that is the rail that keeps a region out of the void); only the
# ceiling comes down, which is exactly the axis depth is measured on.
# A second tone would have been the other option and is the wrong one:
# compositing two washes IS mixing them, and rule 8 caps that at ~40 deg.
REACH_SURROUND = 0.45


def _band_bytes(tone: str, reach: float):
    v_lo, v_hi, _why = band(tone)
    v_hi = v_lo + (v_hi - v_lo) * max(0.0, min(1.0, reach))
    return int(round(255 * v_lo)), int(round(255 * v_hi))


def paint_ground(cr, x: float, y: float, w: float, h: float,
                 tone: str, *, alpha: float = 1.0, reach: float = 1.0) -> bool:
    """Paint the field into the CURRENT PATH's clip, in device space.

    For Cairo drawing sites that already own a shape — Archive's crate is
    drawn, not styled, so it takes the field the same way it takes its
    ground. The caller clips; this fills.

    ⚠ NEUTRALISED — IT NOW ALWAYS PAINTS NOTHING AND ALWAYS RETURNS FALSE.
    NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

    Brief sec.7.1, measured rather than argued: `nyxus_glass.glass_stack()`
    already reproduces the widget ground exactly, and this module's band
    (`band()`, floor at one `RUNG_STEP` off the void) resolves LIGHTER than
    it. Every region this filled was therefore a region that stopped matching
    the desktop widgets. The derivation below is kept — it is the record of a
    decision that was reversed, and a deleted derivation is a decision that
    gets re-made — but nothing reaches the renderer any more.

    Returning False is the contract callers already handle: it is the
    cairo-unavailable path, and every one of them falls back to leaving the
    region alone. Leaving the region alone is now the correct answer, because
    what is under it is the window's own material.
    """
    return False


def _paint_ground_drawn(cr, x: float, y: float, w: float, h: float,
                        tone: str, *, alpha: float = 1.0,
                        reach: float = 1.0) -> bool:
    """The retired renderer. Not called. See `paint_ground()` above."""
    iw, ih = int(round(w)), int(round(h))
    if iw < 4 or ih < 4:
        return False
    try:
        import cairo  # noqa: F401
        if cairo is None:
            return False
    except Exception:                                 # pragma: no cover
        return False
    lo_byte, hi_byte = _band_bytes(tone, reach)
    mask, _keep, _stats = _mask_for(iw, ih, lo_byte, hi_byte)
    vr, vg, vb = (c / 255.0 for c in _rgb(VOID))
    tr, tg, tb = (c / 255.0 for c in _rgb(tone))
    cr.save()
    cr.set_source_rgba(vr, vg, vb, alpha)
    cr.paint()
    cr.set_source_rgba(tr, tg, tb, alpha)
    cr.mask_surface(mask, x, y)
    cr.restore()
    return True


def make_field(tone: str, *, radius: float = 0.0, reach: float = 1.0):
    """A `Gtk.DrawingArea` carrying the field, or None if GTK is absent.

    Deliberately a factory rather than an importable class: this module is
    imported by apps that may be running headless checks, and importing Gtk
    at module scope would make `--check` require a display.

    ⚠ NEUTRALISED — IT NOW ALWAYS RETURNS None. NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

    None is the contract callers already handle (it is the GTK-unavailable
    path), and all four sites guard on it:
    `nyxus_backup.py:842`, `nyxus_drop.py:742`, `nyxus_files.py:2824` and
    `nyxus_files.py:4909` each do `if field is not None:` and otherwise use
    the plain widget. So the overlay simply does not get built and the pane
    keeps the window's material — which brief sec.7.1 measured is the widget's
    material, exactly.
    """
    return None


def _make_field_drawn(tone: str, *, radius: float = 0.0, reach: float = 1.0):
    """The retired factory. Not called. See `make_field()` above."""
    try:
        import gi
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk
    except Exception:                                 # pragma: no cover
        return None

    class GroundField(Gtk.DrawingArea):
        def __init__(self, tone_hex: str, rad: float, rch: float):
            super().__init__()
            self._tone = tone_hex
            self._radius = rad
            self._reach = rch
            self.set_hexpand(True)
            self.set_vexpand(True)
            self.set_can_target(False)
            self.set_draw_func(self._draw)

        def _draw(self, _a, cr, w, h):
            if w < 4 or h < 4:
                return
            if self._radius > 0.5:
                _round_rect(cr, 0, 0, w, h, self._radius)
                cr.clip()
            paint_ground(cr, 0, 0, w, h, self._tone, reach=self._reach)

    return GroundField(tone, radius, reach)


def css_ground(tone: str, *, reach: float = REACH_SURROUND,
               angle: str = "160deg") -> str:
    """The same band as a CSS declaration block, for regions that are STYLED
    rather than drawn.

    ⚠ THIS EXISTS SO THE TWO PATHS CANNOT DRIFT, and the drift is recorded
    rather than hypothetical: the same card measured +(6, 11, 13) through
    the Cairo path and -(1, 6, 8) through the CSS path in Archive — the
    SIGN flipped with the ground beneath. Both paths now read their two
    endpoint colours from `band()`, so a region styled in CSS and a region
    drawn in Cairo are the same two colours by construction and there is no
    second place to keep in step.

    What it deliberately does NOT carry is the grain: CSS has no noise, and
    faking one with a stack of gradients is a duplicate of the renderer that
    cannot be kept honest. A smooth ramp is the right thing for a SURROUND —
    the furniture sits on it — and the drawn field is for the big empty
    regions, which is where texture is doing work.

    ⚠ NEUTRALISED — IT NOW RETURNS `transparent`. NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

    ⚠ AND `transparent` RATHER THAN A FLAT COLOUR, WHICH IS THE WHOLE POINT.
    A styled region inside a window already HAS the material underneath it:
    `nyxus_glass.glass_stack()`, which brief sec.7.1 measured is the widget
    ground exactly. Transparent lets that reach the screen unmodified. A flat
    fill would be a SECOND opinion about the same value — and because the real
    material is a ramp that darkens downward (composite alpha 0.894 at the
    head to 0.954 at the foot), any single flat value laid over it shows as a
    band at the head and another at the foot. Matching a ramp with a constant
    is not matching it.

    ⚠ `background-image: none` is not decoration. Every caller pastes this
    block into a rule that previously carried BOTH a colour and a gradient,
    and one that replaced only the colour would keep the gradient — the shape
    of the WIP-783 defect, where a correct declaration was read, honoured, and
    then silently overruled by one nobody remembered was still there.

    Five callers, none of which need editing: `nyxus_backup.py:510`,
    `nyxus_drop.py:537`, `nyxus_help.py:306`, `nyxus_archive.py:248`,
    `nyxus_wallpaper_studio.py:475` (and `nyxus_control.py:180` through
    `nyxus_ground`).
    """
    return """
    background-color: transparent;
    background-image: none;"""


def _css_ground_drawn(tone: str, *, reach: float = REACH_SURROUND,
                      angle: str = "160deg") -> str:
    """The retired ramp. Not called. See `css_ground()` above."""
    _v_lo, _v_hi, why = band(tone)
    lo = why["floor_rgb"]
    hi = tuple(int(round(x)) for x in
               _lerp(_rgb(VOID), _rgb(tone),
                     _v_lo + (_v_hi - _v_lo) * max(0.0, min(1.0, reach))))
    return ("""
    background-color: rgb(%d, %d, %d);
    background-image: linear-gradient(%s,
        rgb(%d, %d, %d) 0%%,
        rgb(%d, %d, %d) 62%%,
        rgb(%d, %d, %d) 100%%);"""
            % (lo + (angle,) + hi + tuple(
                int(round((a + b) / 2.0)) for a, b in zip(lo, hi)) + lo))


def _round_rect(cr, x, y, w, h, r):
    import math
    r = min(r, w / 2.0, h / 2.0)
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


# ══ the runner ═══════════════════════════════════════════════════════════
#
# ⚠ THIS HAS ONE, AND THAT IS THE POINT. AGENTS.md records a whole failure
# class for the opposite: `SEAM_LUM_MAX` was declared twice, with its
# reasoning written out and a working `--check` mode, and NOTHING EVER
# INVOKED IT — so the default wallpaper failed a rule the repository
# already knew, for as long as both files existed. A check nobody runs is
# documentation, and documentation does not fail a bake. `scripts/audit.sh`
# calls this.

def check(tones=None) -> int:
    tones = tones or []
    if not tones:
        try:
            from nyxus_palette import accent_depth
            tones = [(a, accent_depth(a)["card"])
                     for a in ("files", "archive", "backup", "drop", "help")]
        except Exception as e:
            print("ground --check: no accent_depth (%s); using the "
                  "canonical azure deep" % e)
            tones = [("azure", "#01203e")]
    bad = 0
    print("ground: one rung = Manhattan(ELEVATED, SURFACE) = %d" % RUNG_STEP)
    print("ruler: near-void = Manhattan <= 18 of VOID %s" % (_rgb(VOID),))
    for name, tone in tones:
        v_lo, v_hi, why = band(tone)
        floor_d = manhattan(why["floor_rgb"], _rgb(VOID))
        card_l = luminance(_rgb(ELEVATED))
        ceil_l = luminance(why["ceil_rgb"])
        # THREE rails, and the third one is the one the first cut was blind
        # to: a band with no WIDTH paints one flat value, which is the defect
        # this module exists to end. `collapsed` is what the derivation
        # itself reports, so this cannot go green on a band that does not
        # exist.
        ok = (floor_d >= RUNG_STEP
              and ceil_l <= card_l + 1e-9
              and not why["collapsed"])
        bad += 0 if ok else 1
        print("  %-8s tone %-8s v %.3f..%.3f  floor rgb%s d(void)=%d  "
              "ceil rgb%s L=%.5f (card L=%.5f)  bound by %s%s  "
              "[card rail %.3f · type rail %.3f · contrast at ceiling "
              "%.2f:1 vs %.1f]  %s"
              % (name, tone, v_lo, v_hi, why["floor_rgb"], floor_d,
                 why["ceil_rgb"], ceil_l, card_l, why["bound_by"],
                 "  COLLAPSED (no band width)" if why["collapsed"] else "",
                 why["v_card"], why["v_text"], why["contrast_at_ceiling"],
                 TYPE_FLOOR, "OK" if ok else "FAIL"))
    return 1 if bad else 0


if __name__ == "__main__":                            # pragma: no cover
    sys.exit(check() if "--check" in sys.argv else check())
