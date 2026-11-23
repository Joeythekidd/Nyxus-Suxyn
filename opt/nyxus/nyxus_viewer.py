#!/usr/bin/env python3
"""
Nyxus Viewer — image viewer. Replaces loupe.

Opens a file, or a folder, and lets you move through the pictures beside it
with the arrow keys — which is the entire job, and the thing that makes a
viewer feel finished rather than like a preview pane.

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked, so
this window matches the desktop. Viewer's one signature object is the
picture stage: the photograph fills a void well, and an ice filmstrip is
the jewel (Cairo film cells, not a CSS trough of bordered buttons, not
Media's vinyl sleeve). An EXIF card still slides in. Not a spreadsheet.

Built out 2026-08-11 (WIP-331). What it could not do, in the order people
noticed:

  · EXIF, AND AUTO-ORIENT. A photo off a phone has an Orientation tag, and a
    viewer that ignores it shows your holiday sideways. The reader here is
    ~90 lines of pure Python over the JPEG APP1 segment — no new package,
    because "install a library to read six numbers" is how a build gets fat.
    The same parse feeds an info panel (camera, lens, exposure, ISO, date).
  · SLIDESHOW. With a configurable interval, because a folder of pictures
    and no way to just watch them is a gallery you have to operate.
    ⚠ THIS LINE WAS A LIE UNTIL 2026-09-07 (TRK-3861). The interval was
    `SLIDESHOW_SECONDS = 4`, a module constant with no control anywhere
    in the app, so "configurable" meant "edit the source". It is now a
    button in the toolbar that cycles 2 / 4 / 8 / 15 / 30 seconds and is
    remembered. Anything this docstring claims, the app has to do.
  · MEMORY. The info panel, the filmstrip, the zoom mode, the slideshow
    rate, the rotation you gave a picture and the file you were looking
    at all live in ~/.config/nyxus/viewer.json. Nothing about this app
    was remembered before; every launch rebuilt every setting from a
    constant.
  · A THUMBNAIL STRIP, so you can see where you are in a folder of 400.
  · ANIMATION. GIF and animated WebP drew their first frame and stopped.
  · WHEEL ZOOM and DRAG TO PAN, which is how every other viewer on earth
    behaves, plus 1:1 (key 1).
  · DELETE (to trash, never unlink) and RENAME, so looking through a folder
    and tidying it is one task rather than two apps.
  · COPY TO CLIPBOARD.

    nyxus-viewer                 reopen the last picture you were looking at
    nyxus-viewer path/to.png     open that, and its whole folder

⚠ THE FIRST LINE USED TO READ "open the picker" AND NEVER DID THAT EITHER.
Running `nyxus-viewer` with no argument put up the empty stage with an Open
button on it — close, but not a picker, and the difference is a click. It
now reopens where you left off, which is what a viewer with a memory should
do, and the empty stage is what you get when there is nothing to reopen.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import math
import os
import struct
import subprocess
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gtk, Gdk, GdkPixbuf, Gio, GLib  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import apply_glass, head_rule, widget_face  # noqa: E402

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Magma is reserved for Delete-to-trash.
#
# ⚠ docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §4/§8.1 — these nine names
# used to be RETYPED HEXES, unconditionally, which is the exact defect the
# brief names ("never retype a hex"): `nyxus_palette` already has GLACIER
# and the magma family under real names. They are now ALIASES resolved in
# the `try:` below, next to `WHITE_OFF` etc., so there is exactly one place
# this file touches the palette. The literals that remain are the
# LAST-RESORT branch only — used if the palette module itself fails to
# import (a broken install), not a themed value.
try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
        app_accent, accent_depth,
        GLACIER_INTERACTIVE, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
        GLACIER_PRIMARY, GLACIER_PEAK, ELEVATED,
        MAGMA_DEEP, MAGMA_BASE, MAGMA_GLOW,
    )
    ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
    ICE_NAV = GLACIER[1]              # glacier[1]
    ICE_DEEP = GLACIER_DEEP           # glacier[3]
    ICE_SEAM = GLACIER_HAIRLINE       # glacier[4]
    ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
    ICE_PEAK = GLACIER_PEAK           # glacier[6]
    ICE_ELEVATED = ELEVATED           # accent.json elevated — film stock
    MAGMA_FILL = MAGMA_BASE           # magma[4] — this file's own name for it
    MAGMA_HOT = MAGMA_GLOW            # magma[5]
except Exception:                                     # pragma: no cover
    # LAST RESORT — the palette module itself failed to import, i.e. the
    # install is broken, not "the theme picked a different colour". Fidelity
    # does not matter once the palette is gone, only "does the window still
    # open", so this collapses to the smallest set of literals that still
    # renders something legible: ICE_NAV/ICE_DEEP fall back to the seam
    # rung instead of restating two more hexes, and the accent fallbacks
    # below reuse this same ladder (mislabeled "plum") instead of adding
    # three more — see docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §4,
    # "never retype a hex outside a fallback branch", which still allows a
    # fallback branch to exist, just not to be generous with it.
    ICE_FOCUS = "#7fe8ff"
    ICE_SEAM = "#4f7fa6"
    ICE_HOVER = "#b7e6f2"
    ICE_PEAK = "#eefcff"
    ICE_NAV = ICE_SEAM
    ICE_DEEP = ICE_SEAM
    ICE_ELEVATED = "#071318"
    MAGMA_DEEP = "#58100f"
    MAGMA_FILL = "#a33214"
    MAGMA_HOT = MAGMA_FILL   # one destructive rung is enough once the
                             # palette itself is gone; a fill/hot split is
                             # a hover state and this branch never hovers.
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = ICE_SEAM         # a dim blue-grey reads close enough
    VOID = "#020506"
    SURFACE = ICE_ELEVATED           # one near-black rung, not two
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

    def app_accent(app_id: str) -> dict:
        return {"family": "plum", "deep": ICE_SEAM, "base": ICE_HOVER,
                "glow": ICE_PEAK,
                "floor": rgba_str(ICE_SEAM, 0.18),
                "wash": rgba_str(ICE_HOVER, 0.10),
                "edge": rgba_str(ICE_PEAK, 0.55)}

    def accent_depth(app_id: str) -> dict:
        return {"family": "plum", "ground": ICE_SEAM, "panel": ICE_SEAM,
                "card": ICE_SEAM, "chosen": ICE_HOVER, "lit": ICE_PEAK,
                "floor": rgba_str(ICE_SEAM, 0.18),
                "wash": rgba_str(ICE_HOVER, 0.10),
                "edge": rgba_str(ICE_PEAK, 0.55)}

# ICE_SWEEP is the four-stop diagonal every headrule/kicker sweep uses; it
# has to sit AFTER the block above, now that ICE_FOCUS/etc. are resolved
# there instead of as unconditional literals.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

# -- THIS APP'S IDENTITY ----------------------------------------------
# Viewer is PLUM, the family nyxus_media.py already wears: a picture and a
# player are the same kind of work, so the two apps relate rather than each
# being an island of glacier. Three touches and no more:
#   the wordmark        -- which app is this
#   the toolbar's floor -- a warm ground under the chrome band, at the
#                          headerbar weight Monitor and Store use (0.55 of
#                          `deep`, ramped to nothing), NOT composited over
#                          the glacier glaze it replaces
#   `.film-gate.current` -- "which frame am I looking at", a STANDING
#                          CHOICE, which is the same reassignment Monitor
#                          made for `treeview:selected` and Store for
#                          `.store-nav row:selected`
#
# WHAT DELIBERATELY DOES NOT MOVE:
#   `.picture-stage` / `.stage` -- the picture is the content and the file
#     already says so. A photograph judged against a coloured wall is a
#     photograph you cannot judge.
#   `.headrule` -- TRK-3271 moved the signature rule OFF a multi-hue sweep
#     onto the glacier ladder ON PURPOSE, because it was the single biggest
#     reason an app did not read as one of the widgets. An accent sweep
#     there would reverse a standing ruling to buy 2px.
#   keyboard focus (`:focus`, `.ghost:focus`) stays ICE_FOCUS. Focus is
#     "where is the keyboard", not "which app" -- Files' drop-target lesson.
ACCENT = app_accent("viewer")
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]
# ⚠ AND THE LADDER, which is the half that answers WHICH LEVEL. Three stops
# name the family; five rungs give a panel, a card standing on it, the card
# you chose and the crown four separable values in ONE hue. Every rung is
# derived hue-locked from the three stops above (`nyxus_palette.derive`), so
# none of them is a second hue and rule 8 cannot be breached by using them.
# ⚠ NO DRAWN GROUND HERE, AND NOT BY OVERSIGHT.
# The appkit field painter used to lay a Cairo "desk" field UNDER this
# window's content. Removed 2026-09-07 per
# docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §3 / §7.1: `glass_stack()`
# already reproduces the desktop-widget ground exactly — same layers, same
# alphas, same hexes — so a painted field was a SECOND material over the
# shared one, which is the defect the owner named. The colour comes from
# the small controls sitting ON the material, never from the material.


DEPTH = accent_depth("viewer")
A_GROUND, A_PANEL = DEPTH["ground"], DEPTH["panel"]
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

# RULE 2, docs/DESIGN_DEPTH_2026-09-06.md — one pixel of light along the TOP
# inner edge is what makes a band read as an object rather than a table cell.
# Same rung and same alpha as `nyxus_reader.py`'s LIT_TOP, so the two apps are
# one material and not two near-misses.
LIT_TOP = "rgba(237, 241, 255, 0.055)"  # widget sheen (audit 2026-09-08)

GLib.set_application_name("Nyxus Viewer")
GLib.set_prgname("nyxus-viewer")

EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".tif", ".tiff",
        ".avif", ".heif", ".heic", ".svg", ".ico"}

THUMB = 56
SLIDESHOW_SECONDS = 4          # the out-of-the-box interval, not a ceiling
GATE_W = THUMB + 18
GATE_H = THUMB + 22

# ── WHAT THE APP REMEMBERS ─────────────────────────────────────────────
# TRK-3861. Viewer had NO persistence of any kind: every setting it has —
# the info panel, the zoom mode, the slideshow rate, which folder you were
# in — was rebuilt from constants on every launch. An app that forgets the
# answer to "show me the EXIF" every single time is not a viewer you have
# configured, it is a viewer you re-configure.
#
# ⚠ AND `SLIDESHOW_SECONDS = 4` WAS A MODULE CONSTANT WHILE THIS FILE'S OWN
# DOCSTRING PROMISED "a configurable interval". That is a documented claim
# the code did not honour, so the control below is a CORRECTION, not a
# feature: the docstring was right about what the app should do and the
# code had never caught up. The choices are a short ladder rather than a
# free number because "how long is a picture on screen" has about five
# useful answers and a spin box asking for an integer is a form, not a
# control.
CONFIG = Path(os.path.expanduser("~/.config/nyxus/viewer.json"))
SLIDESHOW_CHOICES = (2, 4, 8, 15, 30)
#: A rotation is remembered per FILE, so a sideways scan stays upright the
#: next time you open the folder. The map is capped because a viewer that
#: remembers every picture it has ever seen grows a config file the size of
#: your photo library.
ROTATION_MEMORY = 200
DEFAULTS = {
    "info_visible": False,
    "strip_visible": True,
    "zoom_mode": "fit",
    "slideshow_seconds": SLIDESHOW_SECONDS,
    "last_file": "",
    "rotations": {},
}


def load_config() -> dict:
    """Every key type-checked against its default, because the failure mode
    of a settings file is not "missing" but "written by something else".
    A corrupt file, a file of the wrong shape, a key holding a string where
    an int belongs — all of them degrade to the default. A viewer must never
    fail to show a picture because its preferences were odd."""
    cfg = dict(DEFAULTS)
    cfg["rotations"] = {}
    try:
        raw = json.loads(CONFIG.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError, OSError, ValueError):
        return cfg
    if not isinstance(raw, dict):
        return cfg
    for key in ("info_visible", "strip_visible"):
        if isinstance(raw.get(key), bool):
            cfg[key] = raw[key]
    if raw.get("zoom_mode") in ("fit", "actual"):
        cfg["zoom_mode"] = raw["zoom_mode"]
    try:
        # Snapped to the ladder rather than trusted: a hand-edited 900 is a
        # slideshow that looks broken, and 0 is a busy loop.
        cfg["slideshow_seconds"] = min(
            SLIDESHOW_CHOICES,
            key=lambda c: abs(c - int(raw.get("slideshow_seconds"))))
    except (TypeError, ValueError):
        pass
    if isinstance(raw.get("last_file"), str):
        cfg["last_file"] = raw["last_file"]
    rots = raw.get("rotations")
    if isinstance(rots, dict):
        cfg["rotations"] = {
            str(k): int(v) for k, v in rots.items()
            if isinstance(v, int) and not isinstance(v, bool)
            and int(v) in (90, 180, 270)}
    return cfg


def save_config(cfg: dict) -> None:
    """tmp + os.replace, the same shape as the agenda store: a half-written
    settings file is a file that reads as corrupt on the next launch, and
    the whole point of this one is that it survives a restart."""
    try:
        CONFIG.parent.mkdir(parents=True, exist_ok=True)
        tmp = CONFIG.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(cfg, indent=2, sort_keys=True) + "\n",
                       encoding="utf-8")
        os.replace(tmp, CONFIG)
    except (OSError, TypeError, ValueError) as e:
        print(f"nyxus-viewer: could not save settings: {e}", file=sys.stderr)


def ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _round_rect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = min(r, w / 2.0, h / 2.0)
    cr.new_path()
    cr.move_to(x + r, y)
    cr.line_to(x + w - r, y)
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.line_to(x + w, y + h - r)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.line_to(x + r, y + h)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.line_to(x, y + r)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
.gallery-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.gallery-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {A_LIT};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* RULE 1+2 — the toolbar had NO GROUND AT ALL: one hairline on a void
 * window, so the chrome and the picture stage measured the same value and
 * the band existed only as a line. It is a SURFACE band now (one rung up
 * from the window), glazed down toward the void it stands on, and lit on
 * the top edge only. Reader's `.reader-toolbar` is the same three lines —
 * the two apps are meant to be siblings. */
.gallery-toolbar {{
    background-color: {SURFACE};
    /* The glaze now ramps from the APP'S OWN deep rung instead of a 3%
     * glacier one. It REPLACES that stop rather than layering over it:
     * compositing an accent wash onto a glacier wash IS mixing them, and
     * plum and glacier are far enough apart on the wheel that the result
     * is neither. One hue in one gradient. */
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.55)}, {rgba_str(VOID, 0.28)});
    border-top: 1px solid {LIT_TOP};
    border-bottom: 1px solid rgba(79, 127, 166, 0.45);
    padding: 8px 14px;
}}
.filename {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    color: {ICE_PEAK};
}}
.gallery-desk .primary {{
    background-color: rgba(3, 7, 10, 0.46);
    background-image: none;
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK}; font-weight: 700;
    border: 1px solid {ICE_HOVER}; border-radius: 12px; padding: 8px 18px;
}}
.gallery-desk .primary:hover {{
    /* TRK-3373 — the hover was a full BRIGHT ICE plate ({ICE_HOVER} as a
       fill), the exact vocabulary TRK-3366 retired; hover is the stone's own
       hover rung, the ring brightens, the plate never does. */
    background-image: none;
    background-color: rgba(3, 7, 10, 0.60);
    border-color: {ICE_HOVER};
}}
.gallery-desk .ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.45); border-radius: 12px; padding: 8px 16px;
}}
.gallery-desk .ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
.gallery-desk .ghost:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
/* `.gallery-desk .ghost:checked` used to live here as a quarter-alpha
 * ICE_FOCUS tint on a checked toggle (Info / Strip / Slideshow). Deleted:
 * it duplicated, in a weaker form, `CONTROLS_CSS`'s own
 * `togglebutton:checked` rule (§7, "SELECTED / ACTIVE" — a full glacier
 * fill with dark type), and being scoped under `.gallery-desk` at
 * EXTRA_CSS priority it was WINNING over that shared rule and silently
 * downgrading it — exactly the "local CSS fights the shared sheet" defect
 * docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md calls out. Removing it lets
 * the three toggle buttons in this toolbar answer "on" the same way every
 * other selected control in the build does. */
/* ⚠ THE CONTENT AREA IS THE PICTURE. It stays the neutral void ground and
 * takes no tint, no gradient and no frame — a photograph judged against a
 * coloured wall is a photograph you cannot judge. Every depth rule below
 * applies to the CHROME around it. */
.picture-stage {{
    background: {VOID};
}}
.stage {{
    background: {VOID};
}}
/* ⚠ THE VACANT STAGE, AND ONLY THE VACANT ONE. `_set_empty()` carries the
 * reasoning; this is the two selectors that implement it. Transparent, so
 * THE WINDOW'S OWN MATERIAL reads where the picture is not, and a quiet
 * inner lip so the well still has a mouth. (It used to say "so the desk
 * field reads" — there was a drawn Cairo field behind the window then,
 * removed 2026-09-07. What shows through now is `glass_stack()`, the same
 * ground the desktop widgets are made of.) The instant a picture
 * loads the class comes off and the two rules above are all that apply —
 * the photograph gets its neutral void well back, untouched. */
.picture-stage.vacant,
.picture-stage.vacant .stage {{
    background: transparent;
    background-color: transparent;
    box-shadow: inset 0 1px 0 rgba(237, 241, 255, 0.035),
                inset 0 0 90px {rgba_str(VOID, 0.55)};
}}
.stage-lip {{
    background: transparent;
    background-color: transparent;
}}
.gallery-empty {{
    padding: 28px 36px;
}}
.gallery-empty-title {{
    font-family: "{FONT_UI}";
    font-size: 28px;
    font-weight: 700;
    color: {ICE_PEAK};
}}
.gallery-empty-sub {{
    font-size: 13px;
    color: {GREY_TERTIARY};
}}
/* widget_face, glow=False (Hyprland already shadows the window this panel
   is flush against). It stays an edge-attached panel: square, seamed on
   its leading edge only, so the three other sides are stripped back off
   after the face lands. TRK-3371. */
.exif-card {{{widget_face(radius="0", padding="12px 14px", glow=False)}
    border-top: none;
    border-right: none;
    border-bottom: none;
}}
/* RULE 3 — the key NAMES the value and gets out of the way. It was
 * {ICE_HOVER}, the accent, at the same weight as the value beside it, so
 * both halves of every EXIF row asked to be read first. Same correction
 * Reader's `.propkey` and Monitor's card titles took. */
.exifkey {{
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.18em;
    color: {rgba_str(GREY_TERTIARY, 0.78)};
}}
.exifval {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    /* WHITE_OFF, not the glacier accent this wore before: sec.7.3 puts a
     * READING ("1.1 MB/s") on the pale rung and reserves glacier for
     * IDENTITY (a row label, a selected pill) -- an EXIF value is a
     * reading, and colouring it the accent is what made the value and the
     * app's identity line indistinguishable at a glance. */
    color: {WHITE_OFF};
}}
/* RULE 1 — the filmstrip was {VOID}: the same value as the picture stage
 * above it and the same value as the window behind it, i.e. a delta of
 * (0,0,0) across the one seam in this app that has to read. It is the
 * PANEL rung now, so the sequence void -> surface actually exists and the
 * strip separates from the picture without a line being drawn.
 * RULE 2 — lit on the top edge, because that is the edge facing the light
 * and the edge the eye is crossing. */
.film-scroll {{
    background-color: {SURFACE};
    background-image: linear-gradient(to bottom,
        rgba(237, 241, 255, 0.007), {rgba_str(VOID, 0.30)});
    border-top: 1px solid {LIT_TOP};
    border-left: none;
    border-right: none;
    border-bottom: none;
    box-shadow: none;
    padding: 8px 10px;
}}
.film-strip {{
    background: transparent;
    background-color: transparent;
}}
/* RULE 1+2+7 — a gate is an OBJECT, not a text style. It was fully
 * transparent, so twenty thumbnails floated on one sheet with nothing
 * saying where one stopped and the next began. It gets the third ground
 * (elevated) one step off the panel, a quiet seam, and the crown on the
 * top edge only — never a four-sided outline, which is what turns a strip
 * of pictures into a spreadsheet. The picture inside is untouched. */
.film-gate {{
    background-color: rgba(3, 7, 9, 0.34);
    border: 1px solid {rgba_str(ICE_SEAM, 0.28)};
    border-top-color: {LIT_TOP};
    border-radius: 8px;
    box-shadow: none;
    padding: 0;
    min-height: 0;
    min-width: 0;
}}
.film-gate:hover {{
    background-color: rgba(3, 7, 9, 0.34);
    border-color: {rgba_str(ICE_HOVER, 0.55)};
}}
.film-gate:focus, .film-gate:focus-visible {{
    box-shadow: none;
    outline: none;
    border-color: {ICE_FOCUS};
}}
/* RULE 4 — the frame you are actually looking at. Its own ground one rung
   brighter than its neighbours, the glacier focus rung on every edge it can
   spare, and a crown that actually reads. This is the one place in the
   filmstrip where a full ring is right rather than a top edge: it is not
   describing a light source, it is answering "which one". */
.film-gate.current {{
    /* The LADDER doing its job in four lines: the chosen frame stands on
       the `card` rung, is washed with `chosen`, and is crowned with `lit`.
       Three different colours, one hue, no ring borrowed from focus. */
    background-color: {A_CARD};
    background-image: linear-gradient(to bottom,
        {rgba_str(A_CHOSEN, 0.34)}, {rgba_str(A_CARD, 0.30)});
    border: 1px solid {A_LIT};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.34)};
}}
.film-bed {{
    background: transparent;
    background-color: transparent;
}}
/* RULE 1+2 — the status band had no ground either. Surface, glazed, lit on
 * top. */
.gallery-status {{
    background-color: {SURFACE};
    /* The foot band is the same PANEL rung as the head band, at half the
       weight: a window that is warm at the top and cold at the bottom is
       two apps. */
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.28)}, {rgba_str(VOID, 0.30)});
    border-top: 1px solid {LIT_TOP};
    color: {GREY_LIGHT};
    font-size: 11px;
    letter-spacing: 0.04em;
    padding: 6px 14px 8px 14px;
}}
/* RULE 7 — the filename is the one thing you came to this bar to read, so
 * it is an object with its own ground rather than a run of coloured text on
 * the band: elevated one rung off the surface, its own quiet seam, its own
 * top light. That is the whole difference between an element that was
 * STYLED and one that was merely coloured. */
.filename {{
    background-color: rgba(3, 7, 9, 0.34);
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    border-top-color: {LIT_TOP};
    border-radius: 9px;
    padding: 2px 10px;
}}
/* `.magma` used to live here as a flat destructive fill. Deleted rather
 * than kept: `button.critical` (nyxus_glass CONTROLS_CSS §9) is the ONE
 * "magma, destroy and record" rule the whole build shares, and a second,
 * private copy in this file is exactly the drift TRK-3275/TRK-3371 named
 * — the Trash button now wears `.critical` instead (see `_build_ui`). */
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_viewer.py EXTRA_CSS")

# ── EXIF ────────────────────────────────────────────────────────────────
# Deliberately small and total: it reads the tags a person actually wants to
# see and ignores everything else. A malformed file returns {} — a viewer
# must never fail to show a picture because its metadata was odd.
_EXIF_TAGS = {
    0x010F: "Make", 0x0110: "Model", 0x0112: "Orientation",
    0x8827: "ISO", 0x829A: "ExposureTime", 0x829D: "FNumber",
    0x9003: "DateTimeOriginal", 0x920A: "FocalLength", 0xA434: "LensModel",
}


def read_exif(path: Path) -> dict:
    try:
        data = path.read_bytes()[:256_000]
    except OSError:
        return {}
    if not data.startswith(b"\xff\xd8"):
        return {}                       # not JPEG; nothing else carries APP1
    i, n = 2, len(data)
    while i + 4 <= n and data[i] == 0xFF:
        marker, seglen = data[i + 1], struct.unpack(">H", data[i + 2:i + 4])[0]
        if marker == 0xE1 and data[i + 4:i + 10] == b"Exif\x00\x00":
            return _parse_tiff(data[i + 10:i + 2 + seglen])
        if marker in (0xDA, 0xD9):      # start of scan: no EXIF after this
            break
        i += 2 + seglen
    return {}


def _parse_tiff(buf: bytes) -> dict:
    if len(buf) < 8:
        return {}
    endian = "<" if buf[:2] == b"II" else ">" if buf[:2] == b"MM" else None
    if endian is None:
        return {}
    out: dict = {}

    def ifd(offset, depth=0):
        if depth > 2 or offset + 2 > len(buf):
            return
        count = struct.unpack(endian + "H", buf[offset:offset + 2])[0]
        p = offset + 2
        for _ in range(count):
            if p + 12 > len(buf):
                return
            tag, typ, cnt = struct.unpack(endian + "HHI", buf[p:p + 8])
            raw = buf[p + 8:p + 12]
            p += 12
            if tag == 0x8769:           # the Exif sub-IFD, where the good bits live
                ifd(struct.unpack(endian + "I", raw)[0], depth + 1)
                continue
            name = _EXIF_TAGS.get(tag)
            if not name:
                continue
            v = _value(buf, endian, typ, cnt, raw)
            if v is not None:
                out[name] = v

    try:
        ifd(struct.unpack(endian + "I", buf[4:8])[0])
    except Exception:
        return out
    return out


def _value(buf, endian, typ, cnt, raw):
    sizes = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 7: 1, 9: 4, 10: 8}
    size = sizes.get(typ, 0) * cnt
    if size == 0:
        return None
    if size > 4:
        off = struct.unpack(endian + "I", raw)[0]
        if off + size > len(buf):
            return None
        data = buf[off:off + size]
    else:
        data = raw[:size]
    try:
        if typ == 2:
            return data.split(b"\x00")[0].decode("ascii", "replace").strip() or None
        if typ == 3:
            return struct.unpack(endian + "H", data[:2])[0]
        if typ == 4:
            return struct.unpack(endian + "I", data[:4])[0]
        if typ in (5, 10):
            num, den = struct.unpack(endian + ("ii" if typ == 10 else "II"),
                                     data[:8])
            return (num / den) if den else None
    except Exception:
        return None
    return None


def exif_lines(e: dict) -> list[tuple[str, str]]:
    """The EXIF a person reads, formatted the way a camera would say it."""
    rows = []
    cam = " ".join(x for x in (e.get("Make"), e.get("Model")) if x)
    if cam:
        rows.append(("Camera", cam))
    if e.get("LensModel"):
        rows.append(("Lens", str(e["LensModel"])))
    if e.get("DateTimeOriginal"):
        rows.append(("Taken", str(e["DateTimeOriginal"])))
    et = e.get("ExposureTime")
    if isinstance(et, (int, float)) and et > 0:
        rows.append(("Exposure",
                     f"1/{round(1/et)} s" if et < 1 else f"{et:g} s"))
    if isinstance(e.get("FNumber"), (int, float)):
        rows.append(("Aperture", f"ƒ/{e['FNumber']:g}"))
    if e.get("ISO"):
        rows.append(("ISO", str(e["ISO"])))
    if isinstance(e.get("FocalLength"), (int, float)):
        rows.append(("Focal length", f"{e['FocalLength']:g} mm"))
    return rows


#: EXIF orientation → what has to happen to the pixels to make it upright.
_ORIENT = {
    3: (GdkPixbuf.PixbufRotation.UPSIDEDOWN, False),
    6: (GdkPixbuf.PixbufRotation.CLOCKWISE, False),
    8: (GdkPixbuf.PixbufRotation.COUNTERCLOCKWISE, False),
    2: (None, True), 4: (GdkPixbuf.PixbufRotation.UPSIDEDOWN, True),
    5: (GdkPixbuf.PixbufRotation.CLOCKWISE, True),
    7: (GdkPixbuf.PixbufRotation.COUNTERCLOCKWISE, True),
}


def apply_orientation(pb, orientation):
    try:
        rot, flip = _ORIENT.get(int(orientation or 1), (None, False))
    except (TypeError, ValueError):
        return pb
    if rot is not None:
        pb = pb.rotate_simple(rot)
    if flip:
        pb = pb.flip(True)
    return pb


def _sprocket_row(cr, x: float, y: float, w: float, n: int = 4) -> None:
    """Punch holes in the stock. VOID fill is the well floor, not a veil."""
    r = 2.2
    inset = 10.0
    span = max(8.0, w - 2 * inset)
    for i in range(n):
        gx = x + inset + span * (i + 0.5) / n
        cr.arc(gx, y, r, 0, 2 * math.pi)
        cr.set_source_rgba(*ice_rgba(VOID, 1.0))
        cr.fill()
        cr.arc(gx, y, r, 0, 2 * math.pi)
        cr.set_line_width(0.8)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.70))
        cr.stroke()


class StageLip(Gtk.DrawingArea):
    """Ice aperture around the well. Stroke only — the photo is not masked."""

    def __init__(self) -> None:
        super().__init__()
        self.set_can_target(False)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_halign(Gtk.Align.FILL)
        self.set_valign(Gtk.Align.FILL)
        self.add_css_class("stage-lip")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 8.0
        r = 10.0
        _round_rect(cr, 1.5, 1.5, width - 3.0, height - 3.0, r)
        cr.set_line_width(1.2)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.90))
        cr.stroke()
        cr.move_to(1.5 + r, 1.5)
        cr.line_to(width - 1.5 - r, 1.5)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.50))
        cr.stroke()
        inner_r = max(4.0, r - 3.0)
        _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, inner_r)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.55))
        cr.stroke()


class PictureStage(Gtk.Overlay):
    """Void well the photograph fills. Viewer's signature object."""

    def __init__(self, on_open) -> None:
        super().__init__()
        self.add_css_class("picture-stage")
        self.set_hexpand(True)
        self.set_vexpand(True)

        self.pic = Gtk.Picture()
        self.pic.set_can_shrink(True)
        self.pic.set_content_fit(Gtk.ContentFit.CONTAIN)

        self.scroll = Gtk.ScrolledWindow(vexpand=True, hexpand=True)
        self.scroll.add_css_class("stage")
        self.scroll.set_child(self.pic)
        self.set_child(self.scroll)

        self.lip = StageLip()
        self.add_overlay(self.lip)

        self.empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.empty.add_css_class("gallery-empty")
        self.empty.set_halign(Gtk.Align.CENTER)
        self.empty.set_valign(Gtk.Align.CENTER)
        empty_k = Gtk.Label(label="GALLERY")
        empty_k.add_css_class("gallery-kicker")
        empty_t = Gtk.Label(label="Open a picture")
        empty_t.add_css_class("gallery-empty-title")
        empty_s = Gtk.Label(
            label="The photograph fills the well. The folder rides "
                  "an ice filmstrip. Arrows, slideshow, EXIF. "
                  "Trash never unlinks.")
        empty_s.add_css_class("gallery-empty-sub")
        empty_s.set_wrap(True)
        empty_s.set_justify(Gtk.Justification.CENTER)
        empty_s.set_max_width_chars(42)
        empty_open = Gtk.Button(label="Open")
        empty_open.add_css_class("primary")
        empty_open.set_halign(Gtk.Align.CENTER)
        empty_open.connect("clicked", on_open)
        for w in (empty_k, empty_t, empty_s, empty_open):
            self.empty.append(w)
        self.add_overlay(self.empty)


class FilmBed(Gtk.DrawingArea):
    """Blank ice stock when the folder is empty — the jewel at rest."""

    def __init__(self) -> None:
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(False)
        self.set_valign(Gtk.Align.CENTER)
        self.set_content_height(GATE_H)
        self.set_content_width(280)
        self.set_can_target(False)
        self.add_css_class("film-bed")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 1.2
        _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 6.0)
        cr.set_source_rgba(*ice_rgba(ICE_ELEVATED, 1.0))
        cr.fill()
        _sprocket_row(cr, pad, pad + 5.0, width - 2 * pad)
        _sprocket_row(cr, pad, height - pad - 5.0, width - 2 * pad)
        cr.move_to(pad + 8.0, pad + 1.0)
        cr.line_to(width - pad - 8.0, pad + 1.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.28))
        cr.stroke()
        _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 6.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.90))
        cr.stroke()


class FilmGate(Gtk.Button):
    """One ice film cell. The jewel, not a CSS-bordered spreadsheet thumb."""

    def __init__(self, path: Path, index: int, on_goto) -> None:
        super().__init__()
        self._path = path
        self._index = index
        self._pb = None
        self._here = False
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.set_valign(Gtk.Align.CENTER)
        self.add_css_class("film-gate")
        self.set_tooltip_text(path.name)
        self.set_focus_on_click(True)
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_width(GATE_W)
        area.set_content_height(GATE_H)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda *_: on_goto(None, index))
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def set_current(self, here: bool) -> None:
        if here != self._here:
            self._here = here
            # RULE 4 — WHICH ONE AM I LOOKING AT. The strip drew the current
            # frame with the same bed as the other nineteen and left the
            # answer to a 1 px Cairo ring, so finding your place in a long
            # folder meant hunting. A CSS class as well, so the bed itself
            # changes state (its own brighter ground and a lit crown), not
            # just a line inside it. State layers ON the material here — the
            # class only adds — which is the rule `.card.selected` broke by
            # restating its own background and silently deleting four layers.
            if here:
                self.add_css_class("current")
            else:
                self.remove_css_class("current")
            self._area.queue_draw()

    def set_pixbuf(self, pb) -> None:
        self._pb = pb
        self._area.queue_draw()

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 1.2
        if self._here:
            edge, ea = ICE_FOCUS, 0.95
        elif self._hover:
            edge, ea = ICE_HOVER, 0.95
        else:
            edge, ea = ICE_SEAM, 0.90
        if self._kbd:
            edge, ea = ICE_FOCUS, 1.0
        _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 5.0)
        cr.set_source_rgba(*ice_rgba(ICE_ELEVATED, 1.0))
        cr.fill()
        if self._here:
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 5.0)
            cr.set_source_rgba(*ice_rgba(ICE_FOCUS, 0.16))
            cr.fill()
        elif self._hover:
            _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 5.0)
            cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.10))
            cr.fill()
        _sprocket_row(cr, pad, pad + 5.0, width - 2 * pad)
        _sprocket_row(cr, pad, height - pad - 5.0, width - 2 * pad)
        wx = (width - THUMB) / 2.0
        wy = (height - THUMB) / 2.0
        cr.save()
        _round_rect(cr, wx, wy, THUMB, THUMB, 2.5)
        cr.clip()
        if self._pb is not None:
            pw, ph = self._pb.get_width(), self._pb.get_height()
            Gdk.cairo_set_source_pixbuf(
                cr, self._pb,
                wx + (THUMB - pw) / 2.0,
                wy + (THUMB - ph) / 2.0)
            cr.paint()
        else:
            cr.set_source_rgba(*ice_rgba(VOID, 1.0))
            cr.rectangle(wx, wy, THUMB, THUMB)
            cr.fill()
        cr.restore()
        _round_rect(cr, wx, wy, THUMB, THUMB, 2.5)
        cr.set_line_width(1.6 if (self._here or self._kbd) else 1.0)
        cr.set_source_rgba(*ice_rgba(edge, ea))
        cr.stroke()
        cr.move_to(pad + 6.0, pad + 1.0)
        cr.line_to(width - pad - 6.0, pad + 1.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.45 if self._here else 0.28))
        cr.stroke()
        _round_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, 5.0)
        cr.set_line_width(1.2 if (self._here or self._kbd) else 1.0)
        cr.set_source_rgba(*ice_rgba(edge, ea))
        cr.stroke()


class Viewer(Gtk.ApplicationWindow):
    def __init__(self, app, start: Path | None):
        super().__init__(application=app, title="Nyxus Viewer")
        self.set_default_size(1100, 800)
        self.files: list[Path] = []
        self.idx = 0
        self.zoom = 0.0            # 0 = fit to window
        self.rotation = 0
        self.exif: dict = {}
        self._anim_iter = None
        self._anim_source = 0
        self._slide_source = 0
        self._save_source = 0
        self._thumb_buttons: list[Gtk.Button] = []
        self.cfg = load_config()
        self.interval = self.cfg["slideshow_seconds"]
        # The saved zoom mode is applied ONCE, on the first picture. Applying
        # it on every `_show` would silently undo a zoom the moment you press
        # the right-arrow, which is a different app's behaviour and not the
        # thing that was asked for.
        self._first_show = True

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("gallery-desk")
        # ⚠ THE SURROUND IS THE WINDOW'S OWN MATERIAL. `.picture-stage`
        # keeps VOID and takes no tint, no gradient and no frame — a
        # photograph judged against a coloured wall is a photograph you
        # cannot judge, and that rule is older than this pass. What used to
        # sit behind everything was a Cairo `desk` field, added to drive
        # down a "near-void %" metric that has since been RETIRED. It is
        # gone: `apply_glass` puts `glass_stack()` on the window and that
        # IS the widget ground. Chrome, filmstrip well and margins get
        # their separation from the controls on them, not from a texture.
        _content = root
        self.set_child(_content)
        root.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(12)
        brand.set_margin_start(18)
        brand.set_margin_end(18)
        brand.set_margin_bottom(2)
        kicker = Gtk.Label(label="VIEWER", xalign=0)
        kicker.add_css_class("gallery-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("gallery-wordmark")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        bar = Gtk.Box(spacing=8)
        bar.add_css_class("gallery-toolbar")
        self.name = Gtk.Label(xalign=0); self.name.add_css_class("filename")
        self.name.set_hexpand(True); self.name.set_ellipsize(3)
        bar.append(self.name)
        # docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §4 — pure icon chrome
        # (navigation, zoom, rotate) takes the LIGHTEST rung, `.nyx-toolbtn`:
        # no ground until hovered. It used to share `.ghost` with the
        # labelled action buttons below (Open/Copy/Rename/…), which is why
        # a twelve-button bar had one weight throughout — the exact
        # complaint `48.png` records.
        for lbl, cb, tip in (
                ("◀", self._prev, "Previous (←)"),
                ("▶", self._next, "Next (→)"),
                ("−", self._zoom_out, "Zoom out (−)")):
            b = Gtk.Button(label=lbl); b.add_css_class("nyx-toolbtn")
            b.set_tooltip_text(tip)
            b.connect("clicked", cb); bar.append(b)

        # `48.png`'s `Month / Week / Day / Agenda` pattern — a fit/zoom MODE
        # is a segmented choice, not two buttons that happen to be adjacent,
        # so `.nyx-seg` supplies the groove and `_sync_zoom_ui` keeps
        # `.selected` on whichever member matches `self.zoom` (neither, once
        # a manual +/− zoom has moved off both — a custom zoom is its own
        # third state, not "Fit" wearing a lie).
        seg = Gtk.Box(); seg.add_css_class("nyx-seg")
        self.fit_btn = Gtk.Button(label="Fit")
        self.fit_btn.set_tooltip_text("Fit to window (0)")
        self.fit_btn.connect("clicked", self._fit)
        seg.append(self.fit_btn)
        self.actual_btn = Gtk.Button(label="1:1")
        self.actual_btn.set_tooltip_text("Actual size (1)")
        self.actual_btn.connect("clicked", self._actual)
        seg.append(self.actual_btn)
        bar.append(seg)
        self._sync_zoom_ui()   # self.zoom is 0.0 (fit) at this point

        for lbl, cb, tip in (
                ("+", self._zoom_in, "Zoom in (+)"),
                ("⟳", self._rotate, "Rotate (R)")):
            b = Gtk.Button(label=lbl); b.add_css_class("nyx-toolbtn")
            b.set_tooltip_text(tip)
            b.connect("clicked", cb); bar.append(b)

        self.play = Gtk.ToggleButton(label="▶ Slideshow")
        self.play.add_css_class("ghost")
        self.play.set_tooltip_text("Play the folder as a slideshow (S)")
        self.play.connect("toggled", self._toggle_slideshow)
        bar.append(self.play)

        # THE INTERVAL, which the docstring has promised since 2026-08-11.
        # A cycling button and not a spin box: it is the same control the
        # Weather window's °C/°F button already is, it costs one label of
        # width in a bar that is already twelve buttons long, and it needs
        # no popover, no menu model and no new CSS — `.ghost` styles it.
        self.rate = Gtk.Button(label=f"{self.interval}s")
        self.rate.add_css_class("ghost")
        self.rate.set_tooltip_text(
            "Slideshow interval — click to cycle 2 / 4 / 8 / 15 / 30 seconds")
        self.rate.connect("clicked", self._cycle_interval)
        bar.append(self.rate)

        self.info_btn = Gtk.ToggleButton(label="Info")
        self.info_btn.add_css_class("ghost")
        self.info_btn.set_tooltip_text("Show EXIF and file details (I)")
        self.info_btn.connect("toggled", lambda *_: self._sync_info())
        bar.append(self.info_btn)

        # The filmstrip is the app's one jewel and it was also 78 px of the
        # window you could never get back for the picture. It toggles now,
        # which is also what makes "remember the filmstrip" mean anything.
        self.strip_btn = Gtk.ToggleButton(label="Strip")
        self.strip_btn.add_css_class("ghost")
        self.strip_btn.set_tooltip_text("Show the thumbnail filmstrip (T)")
        self.strip_btn.connect("toggled", self._toggle_strip)
        bar.append(self.strip_btn)

        op = Gtk.Button(label="Open"); op.add_css_class("ghost")
        op.set_tooltip_text("Open a picture (Ctrl+O)")
        op.connect("clicked", self._open_dialog)
        cp = Gtk.Button(label="Copy"); cp.add_css_class("ghost")
        cp.set_tooltip_text("Copy the image to the clipboard (Ctrl+C)")
        cp.connect("clicked", self._copy_image)
        wp = Gtk.Button(label="Set as wallpaper"); wp.add_css_class("primary")
        wp.set_tooltip_text("Use this picture as the desktop wallpaper")
        wp.connect("clicked", self._set_wallpaper)
        rn = Gtk.Button(label="Rename"); rn.add_css_class("ghost")
        rn.set_tooltip_text("Rename this file (F2)")
        rn.connect("clicked", self._rename)
        # `button.critical` (nyxus_glass CONTROLS_CSS §9) IS the shared
        # "magma, destructive ONLY" vocabulary; the local `.magma` rule this
        # used to wear duplicated it in a weaker, non-standard form (a flat
        # fill instead of the outline-until-latched CONTROLS_CSS specifies)
        # and is deleted below rather than kept beside it.
        trash = Gtk.Button(label="Trash"); trash.add_css_class("critical")
        trash.set_tooltip_text("Move this picture to the trash (Delete)")
        trash.connect("clicked", self._trash)
        bar.append(op); bar.append(cp); bar.append(wp)
        bar.append(rn); bar.append(trash)
        root.append(bar)

        # stage + info panel side by side
        mid = Gtk.Box(spacing=0)
        mid.set_vexpand(True)
        root.append(mid)

        self.stage = PictureStage(self._open_dialog)
        self.pic = self.stage.pic
        self.scroll = self.stage.scroll
        self.empty = self.stage.empty
        mid.append(self.stage)

        self.info = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.info.add_css_class("exif-card")
        self.info.set_size_request(240, -1)
        self.info.set_margin_start(0); self.info.set_margin_end(0)
        self.info.set_margin_top(0)
        self.info.set_visible(False)
        mid.append(self.info)

        # ice filmstrip — the one jewel
        self.strip_scroll = Gtk.ScrolledWindow()
        self.strip_scroll.set_policy(Gtk.PolicyType.AUTOMATIC,
                                     Gtk.PolicyType.NEVER)
        self.strip_scroll.add_css_class("film-scroll")
        self.strip = Gtk.Box(spacing=4)
        self.strip.add_css_class("film-strip")
        self.strip.set_valign(Gtk.Align.CENTER)
        self.strip_scroll.set_child(self.strip)
        self.strip_scroll.set_size_request(-1, GATE_H + 16)
        root.append(self.strip_scroll)

        self.status = Gtk.Label(xalign=0)
        self.status.add_css_class("gallery-status")
        root.append(self.status)

        kc = Gtk.EventControllerKey(); kc.connect("key-pressed", self._key)
        self.add_controller(kc)

        # Ctrl+wheel zooms, which is what every other viewer does.
        sc = Gtk.EventControllerScroll(
            flags=Gtk.EventControllerScrollFlags.BOTH_AXES)
        sc.connect("scroll", self._on_scroll)
        self.scroll.add_controller(sc)

        # drag to pan, once zoomed past the window
        drag = Gtk.GestureDrag()
        drag.connect("drag-begin", self._drag_begin)
        drag.connect("drag-update", self._drag_update)
        self.scroll.add_controller(drag)

        # ── the remembered state, applied once the widgets it names exist ──
        # Both toggles are set AFTER the panel and the strip are built. Doing
        # it at construction time fires `toggled` into a handler whose target
        # widget does not exist yet, which is an AttributeError on the first
        # frame — the failure class verify-app-launch was written for.
        self.info_btn.set_active(self.cfg["info_visible"])
        self.strip_btn.set_active(self.cfg["strip_visible"])
        self._toggle_strip()
        self._sync_info()
        self.connect("close-request", self._on_close)

        if start:
            self._load_folder(start)
        else:
            self._set_empty(True)
            self.strip.append(FilmBed())
            self.status.set_text("Open a picture to begin.")

    def _set_empty(self, show: bool):
        self.empty.set_visible(show)
        # ⚠ AN EMPTY STAGE IS NOT A PICTURE STAGE, AND THAT DISTINCTION IS
        # THE WHOLE OF THIS CHANGE. The standing ruling — the stage stays a
        # neutral void well, no tint, no gradient, no frame — exists so a
        # photograph is never judged against a coloured wall. When there is
        # no photograph there is no such judgement to protect, and what the
        # rule was defending becomes 56% of the window sitting at void with
        # a paragraph floating in the middle of it. Measured on a 1280x720
        # capture with nothing open: 58.8% near-void, the worst in the
        # roster after this pass, and every point of it is this rectangle.
        #
        # So the class is toggled, not the rule: with a picture loaded the
        # stage is exactly what it always was, and `.picture-stage.vacant`
        # (below) is the only thing that changes. Verifiable in one frame
        # each way.
        try:
            if show:
                self.stage.add_css_class("vacant")
            else:
                self.stage.remove_css_class("vacant")
        except Exception:
            pass

    # ── persistence ──────────────────────────────────────────────────
    def _save_soon(self):
        """Coalesce the writes. Paging through a folder of 400 pictures must
        not be 400 rewrites of the settings file; the last state inside the
        window wins and one `os.replace` lands."""
        if self._save_source:
            return
        self._save_source = GLib.timeout_add(1500, self._save_now)

    def _save_now(self):
        self._save_source = 0
        save_config(self.cfg)
        return False

    def _on_close(self, *_):
        """The pending write must not die with the window — closing the app
        is exactly the moment the remembered file has to be on disk."""
        if self._save_source:
            GLib.source_remove(self._save_source)
            self._save_source = 0
        save_config(self.cfg)
        return False

    def _toggle_strip(self, *_):
        show = self.strip_btn.get_active()
        self.strip_scroll.set_visible(show)
        self.cfg["strip_visible"] = show
        self._save_soon()

    def _cycle_interval(self, *_):
        try:
            i = SLIDESHOW_CHOICES.index(self.interval)
        except ValueError:
            i = -1
        self.interval = SLIDESHOW_CHOICES[(i + 1) % len(SLIDESHOW_CHOICES)]
        self.rate.set_label(f"{self.interval}s")
        self.cfg["slideshow_seconds"] = self.interval
        self._save_soon()
        # A running slideshow re-arms at the new rate immediately. Making the
        # user stop and restart it to feel the change is how a control gets
        # reported as broken.
        if self.play.get_active():
            if self._slide_source:
                GLib.source_remove(self._slide_source)
            self._slide_source = GLib.timeout_add_seconds(
                self.interval, self._slide_tick)
        self.status.set_text(f"Slideshow interval: {self.interval} seconds")

    # ── loading ──────────────────────────────────────────────────────
    def _load_folder(self, path: Path):
        path = path.expanduser().resolve()
        folder = path if path.is_dir() else path.parent
        try:
            self.files = sorted(p for p in folder.iterdir()
                                if p.suffix.lower() in EXTS and p.is_file())
        except OSError as e:
            self.status.set_text(f"Cannot read {folder}: {e}")
            return
        self.idx = self.files.index(path) if (path in self.files) else 0
        self._build_strip()
        self._show()

    def _stop_anim(self):
        if self._anim_source:
            GLib.source_remove(self._anim_source)
            self._anim_source = 0
        self._anim_iter = None

    def _show(self):
        self._stop_anim()
        if not self.files:
            self._set_empty(True)
            self.pic.set_paintable(None)
            self.status.set_text("No pictures in that folder.")
            return
        self._set_empty(False)
        f = self.files[self.idx]
        # The rotation is no longer thrown away on every `_show`. It is a
        # per-FILE fact — a scan that came off the glass sideways is sideways
        # every time you open it — so it is looked up rather than zeroed.
        self.rotation = self.cfg["rotations"].get(str(f), 0)
        self.exif = read_exif(f)

        shown = False
        # Animated GIF / WebP: a still first frame is not "displaying" it.
        if f.suffix.lower() in (".gif", ".webp"):
            try:
                anim = GdkPixbuf.PixbufAnimation.new_from_file(str(f))
                if not anim.is_static_image():
                    self._anim_iter = anim.get_iter(None)
                    self.pic.set_pixbuf(self._anim_iter.get_pixbuf())
                    self._schedule_frame()
                    shown = True
            except Exception:
                shown = False

        if not shown:
            try:
                orient = self.exif.get("Orientation")
                if orient and int(orient) != 1:
                    pb = GdkPixbuf.Pixbuf.new_from_file(str(f))
                    self.pic.set_pixbuf(apply_orientation(pb, orient))
                else:
                    self.pic.set_filename(str(f))
            except Exception as e:
                self.status.set_text(f"Cannot display {f.name}: {e}")
                return

        self.name.set_text(f.name)
        try:
            info = GdkPixbuf.Pixbuf.get_file_info(str(f))
            dims = f"{info[1]}×{info[2]}" if info and info[0] else "—"
        except Exception:
            dims = "—"
        size = f.stat().st_size / 1024
        unit = f"{size:.0f} KB" if size < 1024 else f"{size/1024:.1f} MB"
        # A remembered rotation is re-drawn through the same path key R
        # takes. An animation is left alone: rotating a GIF means decoding
        # and rotating every frame, which is a different feature.
        if self.rotation and self._anim_iter is None:
            self._apply_rotation()

        self.status.set_text(
            f"{self.idx + 1} of {len(self.files)}  ·  {dims}  ·  {unit}  ·  {f.parent}")
        self._sync_info()
        self._highlight_thumb()
        self.cfg["last_file"] = str(f)
        self._save_soon()
        if self._first_show:
            self._first_show = False
            if self.cfg["zoom_mode"] == "actual":
                self._actual()

    def _schedule_frame(self):
        if self._anim_iter is None:
            return
        delay = self._anim_iter.get_delay_time()
        if delay < 0:
            return
        self._anim_source = GLib.timeout_add(max(delay, 20), self._next_frame)

    def _next_frame(self):
        if self._anim_iter is None:
            return False
        self._anim_iter.advance(None)
        self.pic.set_pixbuf(self._anim_iter.get_pixbuf())
        self._anim_source = 0
        self._schedule_frame()
        return False

    # ── filmstrip ────────────────────────────────────────────────────
    def _build_strip(self):
        while (c := self.strip.get_first_child()):
            self.strip.remove(c)
        self._thumb_buttons = []
        if not self.files:
            self.strip.append(FilmBed())
            return
        for i, f in enumerate(self.files[:400]):
            g = FilmGate(f, i, self._goto)
            self.strip.append(g)
            self._thumb_buttons.append(g)
        GLib.idle_add(self._fill_strip)

    def _fill_strip(self):
        # Thumbnails are decoded after the picture is on screen. Opening a
        # folder must never wait on 400 files.
        for g in self._thumb_buttons:
            try:
                pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                    str(g._path), THUMB, THUMB, True)
                g.set_pixbuf(pb)
            except Exception:
                pass
        return False

    def _highlight_thumb(self):
        for i, g in enumerate(self._thumb_buttons):
            g.set_current(i == self.idx)

    def _goto(self, _b, i):
        self.idx = i
        self._show()

    # ── info panel ───────────────────────────────────────────────────
    def _sync_info(self):
        show = self.info_btn.get_active()
        self.info.set_visible(show)
        self.cfg["info_visible"] = show
        self._save_soon()
        while (c := self.info.get_first_child()):
            self.info.remove(c)
        if not show or not self.files:
            return
        f = self.files[self.idx]
        rows = [("File", f.name), ("Folder", str(f.parent))]
        try:
            info = GdkPixbuf.Pixbuf.get_file_info(str(f))
            if info and info[0]:
                rows.append(("Pixels", f"{info[1]}×{info[2]}"))
                rows.append(("Type", info[0].get_name().upper()))
        except Exception:
            pass
        rows += exif_lines(self.exif)
        if len(rows) <= 4:
            rows.append(("EXIF", "none in this file"))
        for k, v in rows:
            kl = Gtk.Label(label=k.upper(), xalign=0)
            kl.add_css_class("subtle"); kl.add_css_class("exifkey")
            vl = Gtk.Label(label=str(v), xalign=0)
            vl.add_css_class("exifval"); vl.set_wrap(True)
            vl.set_margin_bottom(6)
            self.info.append(kl); self.info.append(vl)

    # ── navigation / view ────────────────────────────────────────────
    def _next(self, *_):
        if self.files:
            self.idx = (self.idx + 1) % len(self.files); self._show()

    def _prev(self, *_):
        if self.files:
            self.idx = (self.idx - 1) % len(self.files); self._show()

    def _sync_zoom_ui(self):
        """Move `.selected` onto whichever of Fit/1:1 matches `self.zoom`.

        `self.zoom` off both 0.0 (fit) and 1.0 (actual) — a manual +/− zoom
        or Ctrl+wheel — matches neither, so both go quiet, the same "third
        state" rule `nyxus_reader.py`'s `_sync_zoom_ui` uses.
        """
        for btn, active in ((self.fit_btn, self.zoom == 0.0),
                            (self.actual_btn, self.zoom == 1.0)):
            if active:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _fit(self, *_):
        self.zoom = 0.0
        self.cfg["zoom_mode"] = "fit"
        self._save_soon()
        self.pic.set_content_fit(Gtk.ContentFit.CONTAIN)
        self.pic.set_size_request(-1, -1)
        self._sync_zoom_ui()

    def _actual(self, *_):
        p = self.pic.get_paintable()
        if not p:
            return
        self.zoom = 1.0
        self.cfg["zoom_mode"] = "actual"
        self._save_soon()
        self.pic.set_content_fit(Gtk.ContentFit.FILL)
        self.pic.set_size_request(p.get_intrinsic_width(),
                                  p.get_intrinsic_height())
        self._sync_zoom_ui()

    def _zoom(self, factor):
        p = self.pic.get_paintable()
        if not p:
            return
        base_w = p.get_intrinsic_width() or 1
        base_h = p.get_intrinsic_height() or 1
        self.zoom = (self.zoom or 1.0) * factor
        self.zoom = max(0.1, min(self.zoom, 12.0))
        self.pic.set_content_fit(Gtk.ContentFit.FILL)
        self.pic.set_size_request(int(base_w * self.zoom),
                                  int(base_h * self.zoom))
        self._sync_zoom_ui()

    def _zoom_in(self, *_):  self._zoom(1.25)
    def _zoom_out(self, *_): self._zoom(0.8)

    def _on_scroll(self, _c, _dx, dy):
        # Plain wheel scrolls the view; Ctrl+wheel zooms.
        st = _c.get_current_event_state()
        if not (st & Gdk.ModifierType.CONTROL_MASK):
            return False
        self._zoom(0.9 if dy > 0 else 1.1)
        return True

    def _drag_begin(self, _g, _x, _y):
        self._pan0 = (self.scroll.get_hadjustment().get_value(),
                      self.scroll.get_vadjustment().get_value())

    def _drag_update(self, _g, dx, dy):
        h, v = self.scroll.get_hadjustment(), self.scroll.get_vadjustment()
        h.set_value(self._pan0[0] - dx)
        v.set_value(self._pan0[1] - dy)

    def _apply_rotation(self):
        """GTK4 Picture has no rotate, so rotate the file in place is wrong —
        instead reload through a rotated pixbuf. Split out of `_rotate` so a
        REMEMBERED rotation and a fresh keypress take the identical path: two
        code paths for one picture is how they drift apart."""
        if not self.files:
            return
        try:
            pb = GdkPixbuf.Pixbuf.new_from_file(str(self.files[self.idx]))
            pb = apply_orientation(pb, self.exif.get("Orientation"))
            rot = {90: GdkPixbuf.PixbufRotation.CLOCKWISE,
                   180: GdkPixbuf.PixbufRotation.UPSIDEDOWN,
                   270: GdkPixbuf.PixbufRotation.COUNTERCLOCKWISE}.get(self.rotation)
            self.pic.set_pixbuf(pb.rotate_simple(rot) if rot else pb)
        except Exception as e:
            self.status.set_text(f"Cannot rotate: {e}")

    def _remember_rotation(self):
        """⚠ THE FILE IS NEVER WRITTEN. The rotation is a note about how to
        SHOW the picture, kept beside the path — the same reason Trash never
        unlinks. Zero drops the key rather than storing a no-op."""
        if not self.files:
            return
        key = str(self.files[self.idx])
        rots = self.cfg["rotations"]
        if self.rotation:
            rots[key] = self.rotation
        else:
            rots.pop(key, None)
        for stale in list(rots)[:max(0, len(rots) - ROTATION_MEMORY)]:
            del rots[stale]
        self._save_soon()

    def _rotate(self, *_):
        if not self.files:
            return
        self._stop_anim()
        self.rotation = (self.rotation + 90) % 360
        self._remember_rotation()
        self._apply_rotation()

    # ── slideshow ────────────────────────────────────────────────────
    def _toggle_slideshow(self, btn):
        if btn.get_active():
            self.play.set_label("❚❚ Pause")
            self._slide_source = GLib.timeout_add_seconds(
                self.interval, self._slide_tick)
        else:
            self.play.set_label("▶ Slideshow")
            if self._slide_source:
                GLib.source_remove(self._slide_source)
                self._slide_source = 0

    def _slide_tick(self):
        if not self.play.get_active():
            self._slide_source = 0
            return False
        self._next()
        return True

    # ── file actions ─────────────────────────────────────────────────
    def _copy_image(self, *_):
        if not self.files:
            return
        try:
            tex = Gdk.Texture.new_from_filename(str(self.files[self.idx]))
            self.get_clipboard().set_texture(tex)
            self.status.set_text(f"Copied {self.files[self.idx].name}")
        except Exception as e:
            self.status.set_text(f"Could not copy: {e}")

    def _trash(self, *_):
        """Trash, never unlink. A viewer that permanently deletes on a
        keypress is a viewer that eats somebody's photos."""
        if not self.files:
            return
        f = self.files[self.idx]
        try:
            Gio.File.new_for_path(str(f)).trash(None)
        except Exception as e:
            self.status.set_text(f"Could not move to trash: {e}")
            return
        # The rotation note follows the file out. A key pointing at a path
        # that no longer exists is dead weight in the settings file.
        self.cfg["rotations"].pop(str(f), None)
        self._save_soon()
        del self.files[self.idx]
        if not self.files:
            self.pic.set_paintable(None)
            self._set_empty(True)
            self.status.set_text("That was the last picture in the folder.")
            self._build_strip()
            return
        self.idx = min(self.idx, len(self.files) - 1)
        self._build_strip()
        self._show()
        self.status.set_text(f"Moved {f.name} to the trash")

    def _rename(self, *_):
        if not self.files:
            return
        f = self.files[self.idx]
        dlg = Gtk.Window(transient_for=self, modal=True, title="Rename")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_margin_top(16); box.set_margin_bottom(16)
        box.set_margin_start(16); box.set_margin_end(16)
        entry = Gtk.Entry(text=f.name); entry.set_width_chars(34)
        row = Gtk.Box(spacing=8); row.set_halign(Gtk.Align.END)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        ok = Gtk.Button(label="Rename"); ok.add_css_class("primary")
        row.append(cancel); row.append(ok)
        box.append(entry); box.append(row)
        dlg.set_child(box)

        def do_rename(*_a):
            new = entry.get_text().strip()
            if new and new != f.name:
                try:
                    target = f.with_name(new)
                    f.rename(target)
                    # The rotation note is keyed by path, so a rename has to
                    # carry it across or the picture springs back sideways.
                    rots = self.cfg["rotations"]
                    if str(f) in rots:
                        rots[str(target)] = rots.pop(str(f))
                    self.files[self.idx] = target
                    self._build_strip()
                    self._show()
                except OSError as e:
                    self.status.set_text(f"Could not rename: {e}")
            dlg.close()

        ok.connect("clicked", do_rename)
        entry.connect("activate", do_rename)
        cancel.connect("clicked", lambda *_a: dlg.close())
        dlg.present()

    def _key(self, _c, keyval, _kc, st):
        n = Gdk.keyval_name(keyval)
        ctrl = bool(st & Gdk.ModifierType.CONTROL_MASK)
        if ctrl and n in ("o", "O"):  self._open_dialog(None); return True
        if ctrl and n in ("c", "C"):  self._copy_image(); return True
        if n in ("Right", "Down", "space", "Page_Down"): self._next(); return True
        if n in ("Left", "Up", "Page_Up"):               self._prev(); return True
        if n in ("plus", "equal", "KP_Add"):             self._zoom_in(); return True
        if n in ("minus", "KP_Subtract"):                self._zoom_out(); return True
        if n in ("0", "f", "F"):                         self._fit(); return True
        if n == "1":                                     self._actual(); return True
        if n in ("r", "R"):                              self._rotate(); return True
        if n in ("i", "I"):
            self.info_btn.set_active(not self.info_btn.get_active()); return True
        if n in ("s", "S"):
            self.play.set_active(not self.play.get_active()); return True
        if n in ("t", "T"):
            self.strip_btn.set_active(not self.strip_btn.get_active())
            return True
        if n in ("Delete",):                             self._trash(); return True
        if n in ("F2",):                                 self._rename(); return True
        if n == "Escape":                                self.close(); return True
        if n in ("F11",):
            self.unfullscreen() if self.is_fullscreen() else self.fullscreen()
            return True
        return False

    # ── actions ──────────────────────────────────────────────────────
    def _open_dialog(self, _b):
        d = Gtk.FileDialog(title="Open a picture")
        d.open(self, None, self._opened)

    def _opened(self, dialog, res):
        try:
            f = dialog.open_finish(res)
            if f:
                self._load_folder(Path(f.get_path()))
        except GLib.Error:
            pass                       # the user cancelled; not an error

    def _set_wallpaper(self, _b):
        if not self.files:
            return
        f = self.files[self.idx]
        try:
            subprocess.Popen(["nyxus-set-wallpaper", str(f)],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.status.set_text(f"Wallpaper set to {f.name}")
        except OSError as e:
            self.status.set_text(f"Could not set wallpaper: {e}")


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Viewer",
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)

    def do_command_line(self, cl):
        args = cl.get_arguments()[1:]
        if args:
            start = Path(args[0])
        else:
            # REOPEN WHERE YOU LEFT OFF. A path that has since been trashed,
            # renamed or moved is not an error state: fall back to the folder
            # it was in, and only then to the empty stage. An app that
            # refuses to start because a picture moved is a worse app than
            # one that starts empty.
            start = None
            last = load_config().get("last_file") or ""
            if last:
                p = Path(last)
                if p.exists():
                    start = p
                elif p.parent.is_dir():
                    start = p.parent
        win = Viewer(self, start)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="viewer")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Viewer", shortcuts=[
                ("Looking", [
                    Keys("← →", "Previous / next picture"),
                    Keys("S", "Start or stop the slideshow"),
                    Keys("I", "Show EXIF and file details"),
                    Keys("T", "Show or hide the thumbnail filmstrip"),
                    Keys("F11", "Fullscreen"),
                ]),
                ("Zoom", [
                    Keys("+ −", "Zoom in and out"),
                    Keys("Ctrl+Wheel", "Zoom with the mouse"),
                    Keys("Drag", "Pan a zoomed picture"),
                    Keys("0", "Fit to the window"),
                    Keys("1", "Actual size"),
                    Keys("R", "Rotate 90°"),
                ]),
                ("This file", [
                    Keys("Ctrl+O", "Open a picture"),
                    Keys("Ctrl+C", "Copy the image to the clipboard"),
                    Keys("F2", "Rename"),
                    Keys("Delete", "Move to the trash"),
                ]),
            ], comments="Image viewer with EXIF, slideshow and a filmstrip.")
        except Exception:
            pass
        win.present()
        return 0


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
