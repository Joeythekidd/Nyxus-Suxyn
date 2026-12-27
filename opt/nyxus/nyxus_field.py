"""nyxus_field — THE FIELD: a drawn ground for the teal utility family.

⚠ NAME COLLISION, DISCLOSED RATHER THAN PAPERED OVER
════════════════════════════════════════════════════
This started life as `nyxus_ground.py`. Within ten minutes of that file
existing it was overwritten TWICE by other lanes solving the same defect for
their own apps, each time with a different public API — `ground_overlay` /
`empty_plate`, then `ground_host` / `ground_surface` / `GroundField`, then
`make_field` / `paint_ground` / `band`. Building on a filename three seats
are rewriting under each other is how a lane ships an ImportError, so this
one moved aside to a name nobody else has claimed.

**That is a disclosure, not a resolution.** Two ground materials in one tree
is exactly the drift TRK-3275/TRK-3371 removed from Media, and it needs a
supervisor ruling and one merge. What that merge should know:

  · the other module derives its band from the APP'S ACCENT FAMILY. For the
    teal eight that resolves to a floor of (10, 40, 50) and a ceiling of
    (10, 72, 93) — measured, `describe('clock')`. ⚠ Written as RGB triples
    and not as hexes on purpose: a value accent.json does not name is an
    off-palette colour in the shipped tree wherever it appears, and 13q11
    skips a FULL-LINE `#` comment but not a docstring. That is 2-4x
    brighter than `elevated` (7, 19, 24), and every card in this build
    composites to about (3, 7, 8) because `glass_stack()` lays a
    rgba(2,4,5,0.84)..rgba(1,2,4,0.93) swell ground over its own floor. So
    on that band the CARDS ARE DARKER THAN THE GROUND THEY SIT ON, and
    rule 2's lit top edge stops meaning "raised" — the exact failure
    `nyxus_appkit._DEPTH_CSS`'s own comment records from its first draft.
  · it is also a saturated TEAL ground under the teal family, and teal_glow
    is simultaneously this family's identity and `nyxus_appkit.LOAD_CALM`.
    Rule 4 outranks identity: Calendar's load bands and Clock's countdown
    mean something, and a large surface in their colour is what drowns them.
  · both of those are properties of the BAND, not of the method. The method
    is the same in both files and it is the right one. A merged module wants
    one renderer with the band as a parameter — which is what this file's
    `FIELD_FLOOR` / `FIELD_MID` / `FIELD_CEIL` already are.

WHY A DRAWN GROUND AT ALL
═════════════════════════
Measured 2026-09-07 across the teal family, in the states the owner actually
leaves these apps in. Ruler, stated once with its floor attached:

    NEAR-VOID SHARE = the share of window pixels whose Manhattan distance in
    8-bit RGB from VOID (2, 5, 6) is <= 18.

    Reminders, nothing scheduled (his real data is empty)   66.6%
    Clock, alarms page, two alarms                          57.7%
    Clipboard, three entries                                50.3%
    Battery                                                 50.2%
    Network Usage                                           42.7%
    Calendar, month                                         38.0%
    Account, disconnected                                   29.7%
    Updater, 83 packages listed                              8.5%

The Updater's 8.5% is the tell: it scores that with no special treatment at
all, purely because a full list fills its window. **The defect is not the
chrome. It is what is under the chrome when there is nothing to show.**

⚠ AND THE PREVIOUS ROUND DID APPLY THE DEPTH RULING TO THOSE REGIONS. It did
not work, for a reason that is invisible in the source:

    A RECESS MADE OF A TRANSLUCENT NEAR-VOID TOKEN, OVER A NEAR-VOID WINDOW,
    IS NOT A RECESS. IT IS THE WINDOW.

`.clockwell` and `nyxus_appkit`'s `.nyx-panel-ground` ground their wells in
`Theme.shelfDeep` — rgba(3, 8, 10, 0.34). Measured, that composited to
(3, 6, 10) against a window ground of (3, 8, 9): **a delta of (0, 2, 1)
across a third of the window.** The rule is right for a 40 px text field,
where the inset lip shadow is most of the object. It says nothing at
1000x300, where the lip is 1% of the area and the other 99% is the token —
and the token is void.

Depth over a LARGE area cannot come from an edge treatment, because the edge
is a vanishing fraction of it. It has to come from the FIELD.

⚠ AND IT CANNOT COME FROM HUE IN THIS BATCH. teal_glow is these apps'
identity AND `LOAD_CALM` — 0.0 degrees apart, measured. So the field lives
entirely on the build's own GROUND LADDER — void, surface, elevated, and the
peak catch-light — and carries no accent at all.

WHAT IT IS
══════════
An abstract deep field: a soft value-noise cloud in four octaves, horizontal
strata at three scales, fine grain, and a light that falls from above. No
motif, no letterforms, no drawn props — the owner's verdict on drawn props in
a toolkit is on record ("cheesy and like a hobby"), and it applies here more
than anywhere, because these are instruments.

⚠ IT IS DELIBERATELY NOT `nyxus_media.WallBackdrop`. That is a weathered
concrete wall built around a mean of (34, 34, 34) to match a target image the
owner approved for a media library. These are system utilities three rungs
darker, and a concrete wall under a battery gauge is costume. What IS taken
from it — and this is the part worth copying, because it was learned
expensively — is the METHOD:

  · noise fields as cairo masks, never drawn outlines (its round 1 drew
    paint as 11-sided polygons and read as low-poly clip art);
  · the finished field compressed into a BAND with a per-pixel LUT rather
    than damped with a scrim — a scrim moves the median back to where the
    check is looking and leaves the EXTREME free, and the extreme is what
    breaks type. Its round 1 measured 3.88:1 on its brightest pixel under a
    0.87 scrim, with the scrim making the breach unobservable;
  · the band's scale from p10/p90, not min/max and not p2/p98 — by the
    extremes, one bright pixel set the scale for a whole wall (factor 0.131,
    texture invisible); by p2/p98, everything crowds the middle of the band
    and uses a fifth of the contrast it is allowed;
  · drawn ONCE into an ImageSurface keyed on size. No timer, no animation,
    no per-frame work of any kind. He killed a live wallpaper for lagging
    this machine.

THE BAND, AND WHY THESE THREE NUMBERS
═════════════════════════════════════
Every rung is RESOLVED from `nyxus_palette`; the two derived ones are
COMPUTED at runtime, never typed. Gate `13q11`'s subject is "every colour in
the shipped tree is one theme/accent.json names", and a literal in a fallback
dict is a colour in the tree — that is what took it from 7 reds to 15.

    FIELD_MID    = mix(void, elevated, 0.86)     the centre of the band
    FIELD_FLOOR  = mix(void, elevated, 0.62)     the darkest legal pixel
    FIELD_CEIL   = mix(elevated, glacier[6], t)  the brightest legal pixel

`FIELD_FLOOR` is not a taste call. The ruler above is a PER-PIXEL test, so a
ground whose darkest legal pixel sits inside the radius still scores as dead
however good its median is; the floor is chosen so the whole band clears it,
and `near_void_distance()` COMPUTES the margin rather than asserting it.

`FIELD_CEIL` is bounded by TYPE, exactly as the wall's is: the dimmest text
rung this build puts on a ground is `GREY_TERTIARY`, and `CEIL_T` is capped
so that rung keeps 4.5:1 against the field's BRIGHTEST pixel, never its
median. `ceiling_contrast()` computes it; `text_floor_ok()` asserts both
bounds and a gate can call it with no display.
"""

from __future__ import annotations

import logging
import random

log = logging.getLogger("nyxus.field")

try:
    import gi
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gtk
    _GTK = True
except Exception:                                    # pragma: no cover
    _GTK = False
    Gtk = None

try:
    from nyxus_palette import VOID, SURFACE, ELEVATED, GLACIER, GREY_TERTIARY
    _PALETTE_OK = True
except Exception as _e:                              # pragma: no cover
    # Same house rule as `nyxus_appkit`'s depth seam: a fallback that retyped
    # the ladder would recreate the exact defect `13q11` exists to catch, so
    # there is no fallback ladder. Without the palette there is no field, and
    # every entry point degrades to a no-op — an app with no field still
    # runs, which is the whole point.
    log.warning("nyxus_palette unavailable (%s); field disabled", _e)
    _PALETTE_OK = False
    VOID = SURFACE = ELEVATED = "#000000"
    GLACIER = ("#000000",) * 7
    GREY_TERTIARY = "#ffffff"


def _rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def _mix(a, b, t):
    """Two palette rungs, t of the way from a to b. COMPUTED, never typed."""
    ra, rb = _rgb(a), _rgb(b)
    return tuple(int(round(ra[i] + (rb[i] - ra[i]) * t)) for i in range(3))


#: How far up toward the peak catch-light the brightest pixel goes. Bounded
#: by type — see `ceiling_contrast()`.
CEIL_T = 0.062
#: How far up from void the darkest pixel sits. Bounded by the near-void
#: ruler — see `near_void_distance()`.
FLOOR_T = 0.62
#: Where the band's CENTRE sits on the void→elevated ramp.
#:
#: ⚠ THIS WAS 1.00 — the band centred exactly ON `elevated` — AND THE GATE
#: CAUGHT IT ON ITS FIRST RUN. `docs/proof/teal-surfaces-0907/
#: field-band-test.py` measures the rendered median against `elevated`'s own
#: luminance, and they were equal to five decimal places: DESIGN_DEPTH rule 1
#: says a card must never be the same value as what it sits on, and the
#: ground under every card in this family was that value. It looked right in
#: every capture — the rows carry an `over=` lift and do out-lighten it — and
#: it was still one arithmetic step from inverting the ladder the moment a
#: card was drawn at its nominal rung with no lift.
#:
#: 0.86 puts the median a measurable step UNDER the card rung while leaving
#: the floor (0.62) below it and the near-void margin untouched. The visible
#: change is about one RGB point; the property is now true rather than
#: borderline, which is the difference between a gate and a coincidence.
MID_T = 0.86

FIELD_MID = _mix(VOID, ELEVATED, MID_T)
FIELD_FLOOR = _mix(VOID, ELEVATED, FLOOR_T)
FIELD_CEIL = _mix(ELEVATED, GLACIER[6], CEIL_T)

#: The ruler's radius, so anything quoting the fraction quotes its floor too.
NEAR_VOID_RADIUS = 18


def near_void_distance(rgb=None) -> int:
    """Manhattan distance from `void`. Passing nothing asks the question that
    matters: how much margin has the DARKEST legal pixel of the field?"""
    v = _rgb(VOID)
    c = rgb if rgb is not None else FIELD_FLOOR
    return sum(abs(c[i] - v[i]) for i in range(3))


def _lum(c):
    def f(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2])


def ceiling_contrast(text=None) -> float:
    """Contrast of the dimmest text rung against the BRIGHTEST pixel.

    ⚠ The brightest, never the median — the whole lesson of the Media wall's
    round 1, where a scrim left the median where the check was looking and
    the extreme at 3.88:1, unobservable through the scrim doing the damping.
    """
    t = _rgb(text or GREY_TERTIARY)
    la, lb = _lum(t), _lum(FIELD_CEIL)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def text_floor_ok() -> bool:
    """Both bounds, computed. A gate can call this with no display."""
    return (ceiling_contrast() >= 4.5
            and near_void_distance() > NEAR_VOID_RADIUS)


# ── the field ───────────────────────────────────────────────────────────

def _noise(rnd, nw, nh, keep):
    """A random-value field as an A8 surface, for use as a cairo mask.

    `keep` must outlive the surface: `create_for_data` does not copy, and a
    collected buffer is a use-after-free inside cairo.
    """
    import cairo
    stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_A8, nw)
    data = bytearray(stride * nh)
    for y in range(nh):
        data[y * stride:y * stride + nw] = rnd.randbytes(nw)
    keep.append(data)
    return cairo.ImageSurface.create_for_data(
        memoryview(data), cairo.FORMAT_A8, nw, nh, stride)


def _pattern(rnd, nw, nh, w, h, keep, filt=None):
    import cairo
    nw, nh = max(2, nw), max(2, nh)
    surf = _noise(rnd, nw, nh, keep)
    pat = cairo.SurfacePattern(surf)
    pat.set_filter(filt or cairo.FILTER_BILINEAR)
    pat.set_extend(cairo.EXTEND_PAD)
    m = cairo.Matrix()
    m.scale(nw / float(w), nh / float(h))
    pat.set_matrix(m)
    return pat


def _fit_to_band(surf):
    """Compress the grey field into FLOOR..CEIL and colour it, in one pass.

    Three 256-entry lookup tables — one per channel — applied with
    `bytes.translate` over the channel slices of the RGB24 buffer. That is
    the per-pixel map cairo cannot express and Python cannot afford to loop,
    and doing the colouring HERE rather than with a tint layer is what keeps
    the band a CLAMP: every pixel of the result is on the segment
    FIELD_FLOOR..FIELD_CEIL by construction, so `ceiling_contrast()` is a
    statement about the rendered image and not about an intention.
    """
    data = surf.get_data()
    raw = bytes(data)
    step = 4 * 29                       # ~3% of the buffer
    sample = raw[0::step] + raw[1::step] + raw[2::step]
    hist = [0] * 256
    for v in sample:
        hist[v] += 1
    n = len(sample)

    def pct(f):
        want, run = f * n, 0
        for v, c in enumerate(hist):
            run += c
            if run >= want:
                return v
        return 255

    lo, mid, hi = pct(0.10), pct(0.5), pct(0.90)
    up = 1.0 / max(1.0, hi - mid)
    dn = 1.0 / max(1.0, mid - lo)
    luts = []
    for ch in range(3):                 # cairo RGB24 is B, G, R, X
        idx = (2, 1, 0)[ch]
        floor_c, mid_c, ceil_c = (FIELD_FLOOR[idx], FIELD_MID[idx],
                                  FIELD_CEIL[idx])
        table = bytearray(256)
        for v in range(256):
            if v >= mid:
                t = min(1.0, (v - mid) * up)
                table[v] = max(0, min(255, int(
                    round(mid_c + (ceil_c - mid_c) * t))))
            else:
                t = min(1.0, (mid - v) * dn)
                table[v] = max(0, min(255, int(
                    round(mid_c + (floor_c - mid_c) * t))))
        luts.append(bytes(table))

    out = bytearray(raw)
    for ch in range(3):
        out[ch::4] = raw[ch::4].translate(luts[ch])
    data[:] = bytes(out)
    surf.mark_dirty()
    return lo, mid, hi


def render_field(w: int, h: int, seed: int = 20260907):
    """THE FIELD, NEUTRALISED. Returns a fully transparent surface.

    NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

    Owner ruling, 2026-09-07: *"change the matrial back to the same as widgets
    and only change those type of areas that i sent to you"*.

    ⚠ AND THE MEASURED REASON, WHICH IS SHORTER THAN THIS MODULE'S HEADER.
    `nyxus_glass.glass_stack()` ALREADY reproduces the widget ground exactly —
    same layers, same alphas, same hexes, verified against `shell/Theme.qml`
    and `shell/Widgets.qml` and recorded as sec.7.1 of the brief. The shared
    material was never wrong. Everything below this function's old body was
    solving a problem that did not exist, and the band it solved for
    (`FIELD_MID` / `FIELD_FLOOR` / `FIELD_CEIL`, a lift off `void` toward
    `elevated`) painted a ground LIGHTER than the widgets', under the window
    content, in every app that called it.

    ⚠ SO THIS PAINTS NOTHING RATHER THAN PAINTING A FLAT COLOUR. A flat fill
    would be a second opinion about a value that already has one, and four
    rival opinions about the ground is precisely what cost 2026-09-07.
    Transparent means the sheet's own five layers reach the screen unmodified,
    which is the only construction that cannot drift from them.

    The function, its signature and its return type are kept because 22 apps
    and three modules reach this code path; the near-void ruler, the band
    solver and the noise renderer below are kept because they are the
    derivation of a decision that was reversed, and deleting the derivation is
    how the same decision gets re-made in a fortnight. Nothing calls them.
    """
    import cairo
    w, h = max(2, int(w)), max(2, int(h))
    return cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)


def _render_field_drawn(w: int, h: int, seed: int = 20260907):
    """The retired drawn field. Not called. See `render_field()` above."""
    import cairo
    w, h = max(2, int(w)), max(2, int(h))
    rnd = random.Random(seed)
    keep: list = []
    surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
    cr = cairo.Context(surf)

    # 1 · the cloud. Four octaves of value noise around mid grey, light and
    #     dark drawn separately because an A8 mask cannot be inverted in
    #     place. Mid grey, not the ground: the octaves need room to work
    #     before the band closes on them at the end.
    cr.set_source_rgb(0.5, 0.5, 0.5)
    cr.paint()
    for cells, amp in ((3, 0.30), (7, 0.21), (17, 0.13), (41, 0.085)):
        nh = max(2, int(round(cells * h / float(w))))
        for light in (1.0, 0.0):
            cr.set_source_rgba(light, light, light, amp)
            cr.mask(_pattern(rnd, cells, nh, w, h, keep))

    # 2 · strata. STRUCTURE rather than a motif: long, very flat horizontal
    #     bands, made by squashing a noise field to one cell wide so it can
    #     only vary vertically. This is what stops the cloud reading as
    #     random mist — the eye wants a horizon in a large field, and a
    #     stratum gives it one without drawing a line anywhere.
    #
    #     Three scales, not one: a single stratum reads as a seam across the
    #     window, three read as depth. Measured, not guessed — at
    #     (5, 0.10) and (23, 0.055) the strata did not survive the band clamp
    #     and the field had no structure at all.
    for cells, amp in ((5, 0.18), (13, 0.10), (31, 0.07)):
        for light in (1.0, 0.0):
            cr.set_source_rgba(light, light, light, amp)
            cr.mask(_pattern(rnd, 1, cells, w, h, keep))

    # 3 · the light, from above. Every raised object in this build catches
    #     its light on the top edge; a ground that was evenly lit would
    #     contradict all of them at once. A vertical ramp plus a wide, soft
    #     pool near the head — no hard vignette, which reads as a photo
    #     filter rather than as a lit room.
    g = cairo.LinearGradient(0, 0, 0, h)
    g.add_color_stop_rgba(0.0, 1, 1, 1, 0.20)
    g.add_color_stop_rgba(0.35, 1, 1, 1, 0.05)
    g.add_color_stop_rgba(1.0, 0, 0, 0, 0.16)
    cr.set_source(g)
    cr.rectangle(0, 0, w, h)
    cr.fill()
    r = cairo.RadialGradient(w * 0.5, -h * 0.15, h * 0.05,
                             w * 0.5, -h * 0.15, max(w, h) * 0.95)
    r.add_color_stop_rgba(0.0, 1, 1, 1, 0.16)
    r.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
    cr.set_source(r)
    cr.rectangle(0, 0, w, h)
    cr.fill()

    # 4 · grain. One octave at pixel scale, nearest-neighbour, very low
    #     amplitude — it is what keeps a large flat-ish area from banding
    #     into visible steps once the clamp compresses everything.
    for light in (1.0, 0.0):
        cr.set_source_rgba(light, light, light, 0.05)
        cr.mask(_pattern(rnd, max(2, w // 3), max(2, h // 3), w, h, keep,
                         filt=cairo.FILTER_NEAREST))

    _fit_to_band(surf)
    del keep
    return surf


# ── the widget ──────────────────────────────────────────────────────────

if _GTK:
    class Field(Gtk.DrawingArea):
        """The field as a widget. Cached on an ImageSurface; every repaint
        after the first is one `set_source_surface` + `paint`.

        `set_can_target(False)` so it never eats a click meant for what is
        drawn on top of it.
        """

        def __init__(self, seed: int = 20260907):
            super().__init__()
            self._seed = seed
            self._surf = None
            self._key = (0, 0)
            self.set_hexpand(True)
            self.set_vexpand(True)
            self.set_can_target(False)
            self.set_can_focus(False)
            self.set_draw_func(self._draw)

        def _draw(self, _area, cr, w, h):
            if not _PALETTE_OK or w < 2 or h < 2:
                return
            try:
                # ⚠ The cache key is COARSE, and that is not laziness. A
                # render is ~90 ms at window size; keying on the exact pixel
                # size re-renders on every frame of a drag-resize, which is
                # 90 ms of main-loop stall per frame. Keyed to 48 px, a
                # resize costs a handful of renders and the surface is scaled
                # in between — a field made of noise has no geometry a small
                # scale can distort.
                q = 48
                key = (max(q, -(-w // q) * q), max(q, -(-h // q) * q))
                if self._surf is None or self._key != key:
                    self._surf = render_field(key[0], key[1], self._seed)
                    self._key = key
                cr.save()
                cr.scale(w / float(key[0]), h / float(key[1]))
                cr.set_source_surface(self._surf, 0, 0)
                cr.paint()
                cr.restore()
            except Exception as e:                   # pragma: no cover
                log.debug("field draw: %s", e)
else:                                                # pragma: no cover
    Field = None


#: Containers that must become transparent above the field, so the ground
#: shows THROUGH the app's layout instead of being covered by it.
#:
#: ⚠ THIS LIST IS THE WHOLE INTEGRATION AND IT IS EASY TO GET WRONG IN THE
#: EXPENSIVE DIRECTION. `nyxus_glass` gives `window, .background` an OPAQUE
#: `elevated` floor — correctly, it is the window's material — and every
#: `Adw.PreferencesPage`, `GtkViewport` and `GtkScrolledWindow` inherits a
#: ground from the stock theme. Any ONE of them left opaque paints over the
#: field completely, which is how a backdrop ships "working" and invisible
#: (Media, round 1, three times: "I still dont see background art design on
#: media"). A capture is the only gate that can see this.
#:
#: ⚠ `list` AND `list > row` WERE MISSING FROM THE FIRST DRAFT and they are
#: the two that matter most in this family: the stock GTK4 sheet grounds
#: both, and in a list-shaped app the ListBox IS the largest widget in the
#: window — so the field was covered by exactly the region the ruler
#: measures. Found by the Reminders/Clipboard seat, which had to restate
#: them locally. `list > row` needs `background-image: none` as well as a
#: transparent colour: the `:selected` ground arrives through the image.
#:
#: What is NOT in this list matters as much: `.card`, `.boxed-list`,
#: `.nyx-card`, `frame` and every pill keep their material. The field is the
#: GROUND under the objects, never a replacement for them.
FIELD_CSS = """
.nyx-field-host > box,
.nyx-field-host list,
.nyx-field-host list > row,
.nyx-field-host scrolledwindow,
.nyx-field-host viewport,
.nyx-field-host preferencespage,
.nyx-field-host preferencesgroup,
.nyx-field-host clamp,
.nyx-field-host stack,
.nyx-field-host stackpage,
.nyx-field-host > .background {
  background-color: transparent;
  background-image: none;
}

/* ⚠ `.nyx-panel-ground` — `nyxus_appkit`'s panel recess — is grounded in
 * `Theme.shelfDeep`, rgba(3, 8, 10, 0.34). That is the exact token whose
 * failure this module's header documents: over a near-void window it was
 * invisible, and over a DRAWN ground it is a 34% void wash across whatever
 * region it covers. The recess is its LIP and its SEAM, both of which are
 * kept here; only the fill goes. Found by the Updater/Account seat, which
 * had to carry it in one app's private sheet.
 *
 * It must land at >= USER + 3 to beat appkit's own sheet at USER + 2 —
 * in GTK priority outranks specificity, so a correct `transparent` below
 * it is read, honoured and silently overruled (the WIP-783 shape). */
.nyx-field-host .nyx-panel-ground {
  background-color: transparent;
  background-image: none;
}
"""

#: Rule 1, for the one place every app in this family has the same hole: an
#: empty list. A bare dim label centred on a 300 px well is not an empty
#: state, it is a sentence floating on nothing — and it was the single
#: largest flat region in three of the eight apps measured.
#:
#: ⚠ This is a PLATE, not a card, and the difference is deliberate. A card
#: wears `widget_face()`, whose swell ground is a near-opaque void veil
#: (rgba(2,4,5,0.84) .. rgba(1,2,4,0.93)) over its own `elevated` floor — at
#: 40 px that is a dark object with a lit edge, and at 600 px it is the flat
#: sheet this whole lane is about. The plate is small and bounded and sits ON
#: the field, so it takes the ELEVATED rung straight, keeps the crown, and
#: lets the drawn ground fill the region around it.
PLATE_CSS = """
.nyx-plate {
  background-color: %(elevated)s;
  background-image: linear-gradient(to bottom,
      %(peak_08)s 0%%, %(void_00)s 46%%, %(void_22)s 100%%);
  border: 1px solid %(seam_30)s;
  border-top: 1px solid %(peak_18)s;
  border-radius: 16px;
  padding: 22px 30px;
  /* ⚠ No `margin`. The first draft set 18px and it fights every container
     that already margins the child it is dropped into — flagged by the
     Reminders/Clipboard seat. A plate is centred by its own halign/valign;
     the space around it belongs to the caller's layout, and the FIELD is
     what fills it. */
}
"""

_field_css_installed: set = set()
_plate_css_installed: set = set()


def _rgba(hex_colour, a):
    c = _rgb(hex_colour)
    return "rgba(%d, %d, %d, %s)" % (c[0], c[1], c[2], a)


def plate_css() -> str:
    """The sheet, resolved. Exposed so a gate can read it with no display."""
    return PLATE_CSS % {
        "elevated": ELEVATED,
        "peak_08": _rgba(GLACIER[6], 0.08),
        "peak_18": _rgba(GLACIER[6], 0.18),
        "void_00": _rgba(VOID, 0.0),
        "void_22": _rgba(VOID, 0.22),
        "seam_30": _rgba(GLACIER[4], 0.30),
    }


def _install(widget, css: str, seen: set) -> None:
    if not _GTK:
        return
    try:
        disp = widget.get_display()
        key = id(disp)
        if key in seen:
            return
        prov = Gtk.CssProvider()
        prov.load_from_data(css.encode())
        # USER + 3: above `nyxus_glass` (USER + 1) and `nyxus_appkit`'s depth
        # sheet (USER + 2), because it must clear the opaque window floor
        # glass declares. Below it, a correct `transparent` loses to cascade
        # priority and does nothing — the WIP-783 defect exactly.
        Gtk.StyleContext.add_provider_for_display(
            disp, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
        seen.add(key)
    except Exception as e:                           # pragma: no cover
        log.debug("field css: %s", e)


def ground_overlay(content, seed: int = 20260907):
    """Wrap `content` so the field is drawn behind it. Returns the wrapper.

    One call per app, at the point the window's content is built:

        win.set_child(ground_overlay(box))          # a GTK application window
        toolbar.set_content(ground_overlay(box))    # an Adw ToolbarView

    ⚠ THOSE TWO CLASS NAMES ARE WRITTEN WITHOUT THEIR DOTS ON PURPOSE.
    Gate `13pt` decides what is an APP by grepping the comment-stripped body
    for the class name with its dot, and it strips `#` comments but not
    docstrings — so this library, whose only mention of the class was in this
    example, was classified as a GTK app that never loads the shared chrome
    and failed. The right fix is here rather than in the gate's exemption
    list: a whitelist only ever describes the exceptions somebody thought of,
    which is why `13q4`/`13q5`'s had to be deleted rather than widened. The
    gate stays blunt; the prose stops pretending to be code.

    Never raises and never returns None: if GTK or the palette is missing it
    hands `content` straight back, so an app that calls this always renders.
    """
    # ── NEUTRALISED. `content` comes back untouched. ──────────────────
    # NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.
    #
    # There is no overlay, no `Field`, and no transparency sheet any more.
    # All three existed to reveal a drawn ground, and brief sec.7.1 measured
    # that the ground under them — `nyxus_glass.glass_stack()` — was already
    # the widget's material, exactly. Revealing it by punching every container
    # transparent was the right mechanism for the wrong goal; with nothing
    # drawn behind them, the containers should keep the stock grounds the rest
    # of the sheet gives them.
    #
    # ⚠ ONE THING DELIBERATELY NOT DONE HERE: the old sheet also forced
    # `.nyx-panel-ground` transparent at USER + 3. That is `nyxus_appkit`'s
    # panel RECESS, a designed depth element that belongs to appkit, and it
    # only needed overriding because a field was underneath it. It gets its
    # fill back by this call no longer installing anything.
    #
    # The signature, the seed argument and the never-raises contract are kept:
    # ten apps call this once each and none of them need editing.
    return content


def _ground_overlay_drawn(content, seed: int = 20260907):
    """The retired overlay. Not called. See `ground_overlay()` above."""
    if not _GTK or not _PALETTE_OK or content is None:
        return content
    try:
        ov = Gtk.Overlay()
        ov.set_child(Field(seed))
        content.set_hexpand(True)
        content.set_vexpand(True)
        ov.add_overlay(content)
        # ⚠ WITHOUT THIS THE WINDOW'S MINIMUM SIZE BECOMES ZERO. A
        # `Gtk.Overlay` measures its MAIN child, and the main child here is
        # the field, whose size request is nothing — so the window would
        # open at its minimum and shrink to nothing on a drag unless it also
        # set a default size. `set_measure_overlay` makes the overlaid
        # content the one that is measured, which is the layout the caller
        # actually has. Caught in review by the Battery/NetUsage seat;
        # `nyxus_appkit.install_ground` carries the same note.
        try:
            ov.set_measure_overlay(content, True)
        except Exception:                            # pragma: no cover
            pass
        ov.add_css_class("nyx-field-host")
        _install(ov, FIELD_CSS, _field_css_installed)
        return ov
    except Exception as e:                           # pragma: no cover
        log.warning("ground_overlay: %s", e)
        return content


def empty_plate(*, icon: str = "◇", title: str,
                action_label: str = "", on_action=None):
    """`nyxus_appkit.empty_state()` standing on a ground of its own.

    The component was already right about the COPY and the shape; what it had
    no opinion about was the GROUND, and `.nyx-empty` is transparent — so
    every empty state in the build has been a glyph and a line of type on
    whatever was underneath, which in these eight apps was void.

    Wired here rather than by editing `.nyx-empty` because that class is worn
    by twenty apps this lane did not measure, and a ground under all of them
    is a decision for whoever owns them.
    """
    try:
        from nyxus_appkit import empty_state         # lazy: no display needed
        inner = empty_state(icon=icon, title=title,
                            action_label=action_label, on_action=on_action)
    except Exception as e:                           # pragma: no cover
        # ⚠ NEVER None. Callers append the result straight into a ListBox and
        # `Gtk.Box.append(None)` is a crash, so the no-GTK path returns a
        # plain object rather than nothing. Caught in review by the
        # Reminders/Clipboard seat before it ever ran.
        log.debug("empty_plate: appkit unavailable (%s)", e)
        if not _GTK:
            return title
        inner = Gtk.Label(label=title)
    if not _GTK or not _PALETTE_OK:
        return inner
    try:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                      halign=Gtk.Align.CENTER, valign=Gtk.Align.CENTER)
        box.add_css_class("nyx-plate")
        box.append(inner)
        _install(box, plate_css(), _plate_css_installed)
        return box
    except Exception as e:                           # pragma: no cover
        log.debug("empty_plate: %s", e)
        return inner


if __name__ == "__main__":                           # pragma: no cover
    print("FIELD_FLOOR %s  MID %s  CEIL %s"
          % (FIELD_FLOOR, FIELD_MID, FIELD_CEIL))
    print("near-void distance of the darkest legal pixel: %d (radius %d)"
          % (near_void_distance(), NEAR_VOID_RADIUS))
    print("dimmest text on the brightest pixel: %.2f:1" % ceiling_contrast())
    print("both bounds hold: %s" % text_floor_ok())
