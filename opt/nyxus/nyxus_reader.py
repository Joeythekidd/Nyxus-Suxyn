#!/usr/bin/env python3
"""
Nyxus Reader — PDF viewer. Replaces zathura + zathura-pdf-mupdf.

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked, so
this window matches the desktop. Reader's one signature object is the
page: a sheet of paper sits on a void desk, framed by an ice page rail.
The same leaf rides the sidebar. Not a spreadsheet of PDF metadata, not
Viewer's filmstrip, not Media's vinyl.

⚠ THAT RAIL IS `nyxus_glass.widget_face()` AND NOTHING ELSE (TRK-3776,
docs/DESIGN_DEPTH_2026-09-06.md rule 0). It used to be a private Cairo
recipe in this file — an opaque body inside an even four-sided bezel —
i.e. a second glass material, four layers short of the canonical one and
free to drift from it. Both leaves are real widgets, so the material is
CSS and Cairo draws only the sheet and the folio number.

The renderer is poppler's CLI (pdftocairo / pdfinfo / pdftotext / pdftohtml),
run in subprocesses, on purpose:

  · PDF parsing is the classic crash-and-exploit surface. A malformed file
    kills a worker process here, never the window.
  · The same binaries render in CI with no display, so the audit can prove
    "this build opens a PDF" without booting anything.
  · It needs exactly one package — `poppler` — where the zathura stack
    needed two and still had no UI of ours.

Coordinate spaces, because three of them meet here and every viewer bug is
a confusion between them:

  · DOC space — PDF points (1/72"), top-left origin, from `pdftotext -bbox`.
  · VIEW space — doc space after the user's view rotation. Page W×H swap
    at 90°/270°.
  · PIXELS — view space × scale (px per pt). The render DPI is 72 × scale
    × the monitor's integer scale factor, so glyphs are re-rasterised for
    the zoom you are actually at — zooming re-renders, it never stretches
    (except for the moment a fresh page is still in the worker).

It also REMEMBERS. `~/.config/nyxus/reader.json` holds, per document, the
last page, the zoom, the rotation, whether the rail was open and which of
its three pages was showing, and the bookmarks — keyed on path AND size, so
a file replaced under the same name does not restore a page out of a
document that no longer exists. See the MEMORY block below for why every
read of that file is wrapped: a garbage store degrades to "no memory" and
never to a window that will not open.

    nyxus-reader                 open the picker
    nyxus-reader path/to.pdf     open that
    Ctrl+D                       bookmark this page (toggle) — see "Marks"

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import atexit
import bisect
import html
import json
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import queue
from pathlib import Path

import cairo
import gi

gi.require_version("Gtk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Gtk, Gdk, GdkPixbuf, Gio, GLib, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import (  # noqa: E402
    apply_glass, head_rule, widget_face, glass_stack,
)

# ── DEPTH — docs/DESIGN_DEPTH_2026-09-06.md ──────────────────────────────
# ⚠ RULE 0. `widget_face` is THE material. It is imported, never copied.
# Reader used to paint its own card in Cairo — an opaque `ICE_ELEVATED`
# slab inside an evenly bright four-sided bezel (`_paint_page_rail`) — which
# is the same defect Monitor carried and TRK-3749 deleted rather than
# improved. `nyxus_media.py` records why a local copy is worse than a loud
# failure (TRK-3275 / TRK-3371): when the canonical face gained the opaque
# floor and the GlassEdge cues, Media's private copy did not move and Media
# silently rendered the old material. So there is deliberately no fallback
# definition of the face in this file; if the import fails the install is
# broken and that is the thing to fix.

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Reader has no destructive chrome, so no magma.
#
# ⚠ docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §4/§8.1 — these six names
# used to be RETYPED HEXES, unconditionally, which is exactly the defect the
# brief calls out ("never retype a hex"): `nyxus_palette.GLACIER` already
# names every one of these rungs, so a literal here could silently drift
# from it the way Media's private card material once did (TRK-3275). They
# are now ALIASES resolved in the `try:` below, next to `WHITE_OFF` etc, so
# there is exactly one place this file touches the palette. The literals
# that remain here are the LAST-RESORT branch only — used if the palette
# module itself fails to import (a broken install), not a themed value.


def lifted_face(radius="10px", padding="0px", glow=True, lift=0.10,
                seam=None):
    """`widget_face()`, LIFTED off the panel it stands on.

    ⚠ WHY THIS EXISTS, measured. `widget_face()` calls `glass_stack()` with
    no arguments, so every caller in the build lands on one fixed value:
    `ELEVATED` under a stack of DARKENING swell layers. On a `SURFACE`
    panel that arithmetic leaves a card standing off its ground by about
    ONE POINT of RGB — which is rule 1 satisfied on paper and invisible in
    fact. Measured in this app's own list rows before they were given an
    explicit ground: card-vs-panel ΔRGB (0, 1, 1).

    ⚠ AND THIS IS NOT A SECOND MATERIAL. That distinction is the whole of
    TRK-3275/TRK-3371, and it holds here: every layer still comes out of
    `glass_stack()`, which is called ONCE, below. The only thing added is a
    `lift` passed through `over=` — the parameter `nyxus_glass` documents
    for exactly this, whose contract is "state LAYERS ON the material, it
    never replaces it". Nothing is copied, nothing is restated, and if the
    canonical stack gains a layer tomorrow this helper gains it too.

    The tint is ICE_NAV — glacier[1], already in `theme/accent.json` — so
    no new colour enters the palette; the card is the same hue as the
    ground, one step up in value. That is depth, not decoration.
    """
    tint = ("linear-gradient(to bottom, %s, %s)"
            % (rgba_str(ICE_NAV, lift), rgba_str(ICE_NAV, lift)))
    # ⚠ TRK-3940 — NO DROP SHADOW. THE WIDGETS DRAW NONE.
    # Brief sec.7.1, measured: "no drop shadow at all — lift is the rim,
    # not a shadow." `nyxus_glass` removed `CARD_SHADOW` from `.card` for
    # exactly this; the reason this site survived that sweep is that it
    # imports the token from `nyxus_palette`, so no grep of `nyxus_glass`
    # could ever see it — which is why it was filed as a row for this lane
    # rather than found. `glow` now chooses between the RIM and nothing:
    # the 1px glacier ring IS the lift, at both settings, and a card that
    # wanted to sit lower gets there by not having one.
    shadow = ("box-shadow: 0 0 20px %s;" % CARD_GLOW
              if glow else "box-shadow: 0 0 0 1px %s;" % CARD_GLOW)
    return """%s
    border: 1px solid %s;
    border-radius: %s;
    padding: %s;
    %s""" % (glass_stack(over=[tint]), seam or CARD_SEAM, radius, padding,
             shadow)

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE, ELEVATED,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
        # The card's own seam and glow, so `lifted_face` above does not
        # RETYPE palette values that already have names (13q11).
        # ⚠ `CARD_SHADOW` IS GONE FROM THIS IMPORT — TRK-3940. The widgets
        # draw no drop shadow (brief sec.7.1) and nothing in this file
        # composes one any more. An unused import of a token the design has
        # retired is an invitation to use it again.
        CARD_SEAM, CARD_GLOW,
        app_accent, accent_depth,
        # The glacier ladder itself — see the comment above this block.
        GLACIER_INTERACTIVE, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
        GLACIER_PRIMARY, GLACIER_PEAK,
    )
    ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
    ICE_NAV = GLACIER[1]              # glacier[1]
    ICE_DEEP = GLACIER_DEEP           # glacier[3]
    ICE_SEAM = GLACIER_HAIRLINE       # glacier[4]
    ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
    ICE_PEAK = GLACIER_PEAK           # glacier[6]
    ICE_ELEVATED = ELEVATED           # accent.json elevated — rail body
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
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    # RULE 1 — three grounds. The window is void, the sidebar is surface,
    # a leaf is elevated. Two steps is the minimum that reads as depth.
    SURFACE = "#040b0e"
    ELEVATED = ICE_ELEVATED
    CARD_SEAM = "rgba(79, 127, 166, 0.55)"
    CARD_GLOW = "rgba(79, 127, 166, 0.14)"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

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

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

# ICE_SWEEP is the four-stop diagonal every headrule/kicker sweep uses; it
# has to sit AFTER the block above, now that ICE_FOCUS/etc. are resolved
# there instead of as unconditional literals.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

# RULE 2 — one pixel of light along the TOP inner edge is what makes a
# raised band read as an object rather than a rectangle. Glacier[5] at 0.12,
# inside the 0.10–0.16 window the design doc gives; it is the same cue
# `GlassEdge.qml`'s lip carries in the shell, at CSS scale.
LIT_TOP = "rgba(237, 241, 255, 0.055)"  # widget sheen (audit 2026-09-08)

GLib.set_application_name("Nyxus Reader")
GLib.set_prgname("nyxus-reader")

PAGE_GAP = 26          # px between leaves on the desk
STAGE_PAD = 26         # px around the page column
RAIL_PAD = 8           # ice rail around the paper on the desk
RAIL_INSET = 8         # ice rail around a sidebar leaf
FOLIO_H = 16           # folio band under the paper window
THUMB_W = 128          # paper window in a rail leaf, px
DPI_MIN, DPI_MAX = 24, 480
SUBPROC_TIMEOUT = 60   # a page that takes a minute to render is a hang

# ── MEMORY ───────────────────────────────────────────────────────────────
# One store, one file, the same shape `nyxus_files.py` uses for its session
# (`~/.config/nyxus/files-session.json`): a version, a dict, an atomic
# replace, and every read wrapped so a garbage file degrades to "no
# memory" instead of a window that will not open.
#
# ⚠ THE KEY IS PATH **AND** SIZE. Keying on the path alone restores page
# 312 of a 400-page book into a two-page invoice that later took its name,
# which is worse than not remembering at all — it is remembering something
# false. Size is the cheapest available discriminator that changes when the
# bytes change; a doc whose size moved is treated as a new doc.
STORE = Path(os.path.expanduser("~/.config/nyxus/reader.json"))
STORE_CAP = 200        # most-recent documents kept; LRU past that
SAVE_DEBOUNCE_MS = 800  # page turns are cheap, fsyncs are not


def _doc_key(path: Path, size: int) -> str:
    return f"{path}::{size}"


def load_store() -> dict:
    """The whole memory file. Any damage at all → no memory, never a crash."""
    try:
        raw = json.loads(STORE.read_text(encoding="utf-8"))
    except Exception:
        return {}
    if not isinstance(raw, dict):
        return {}
    docs = raw.get("docs")
    if not isinstance(docs, dict):
        return {}
    out: dict[str, dict] = {}
    for k, v in docs.items():
        if isinstance(k, str) and isinstance(v, dict):
            out[k] = v
    return out


def save_store(docs: dict) -> None:
    """Atomic tmp+replace. A failure here is never worth a traceback."""
    def _seen(kv) -> float:
        # ⚠ Defensive because ONE bad row must not stop every future save.
        # `load_store` deliberately hands back rows exactly as they were on
        # disk, so a hand-edited `"seen": "yesterday"` reaches this sort. A
        # raise here is caught below and the whole write is skipped — i.e.
        # one junk row would silently disable the memory for good.
        try:
            return float(kv[1].get("seen", 0) or 0)
        except (TypeError, ValueError, AttributeError):
            return 0.0

    try:
        # LRU: newest `seen` wins, oldest fall off the end.
        items = sorted(docs.items(), key=_seen, reverse=True)[:STORE_CAP]
        STORE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STORE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps({"version": 1, "docs": dict(items)},
                                  indent=0) + "\n", encoding="utf-8")
        os.replace(tmp, STORE)
    except Exception:
        pass


def _clean_state(raw) -> dict:
    """One document's remembered state, every field re-validated.

    The file on disk is untrusted input: a hand-edited or truncated JSON
    must not put a string where a page number goes.
    """
    st = {"page": 1, "zoom": "width", "rot": 0, "sidebar": False,
          "side_page": "pages", "marks": [], "seen": 0.0}
    if not isinstance(raw, dict):
        return st
    try:
        st["page"] = max(1, int(raw.get("page", 1)))
    except (TypeError, ValueError):
        pass
    z = raw.get("zoom", "width")
    if z in ("width", "page"):
        st["zoom"] = z
    else:
        try:
            st["zoom"] = max(0.05, min(float(z), 8.0))
        except (TypeError, ValueError):
            pass
    try:
        r = int(raw.get("rot", 0))
        st["rot"] = r if r in (0, 90, 180, 270) else 0
    except (TypeError, ValueError):
        pass
    st["sidebar"] = bool(raw.get("sidebar"))
    sp = raw.get("side_page")
    if sp in ("pages", "toc", "marks"):
        st["side_page"] = sp
    marks = raw.get("marks")
    if isinstance(marks, list):
        seen = set()
        for m in marks:
            try:
                p = int(m)
            except (TypeError, ValueError):
                continue
            if p >= 1 and p not in seen:
                seen.add(p)
        st["marks"] = sorted(seen)
    try:
        st["seen"] = float(raw.get("seen", 0) or 0)
    except (TypeError, ValueError):
        pass
    return st


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


def _cairo_hex(cr, h: str, a: float = 1.0) -> None:
    h = h.lstrip("#")
    cr.set_source_rgba(int(h[0:2], 16) / 255,
                       int(h[2:4], 16) / 255,
                       int(h[4:6], 16) / 255, a)


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """Closed roundrect. Reader leaves, not Files' chamfer, not film sprockets."""
    r = min(r, w * 0.42, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    cr.new_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


# ⚠ THE HAND-PAINTED CARD USED TO LIVE HERE, and it is DELETED rather than
# improved (RULE 0, and the same call TRK-3749 made in Monitor).
# `_paint_page_rail` filled an opaque `ICE_ELEVATED` slab, stroked an EVEN
# four-sided bezel around it at alpha 0.90, and put one hairline on top — a
# second, private glass material, four layers short of the canonical one and
# free to drift away from it. `nyxus_media.py` records what that costs
# (TRK-3275 / TRK-3371).
#
# Both leaves are REAL WIDGETS — `PaperLeaf` is a `Gtk.Overlay` and
# `RailLeaf` a `Gtk.Button` — so there was never a reason for Cairo to draw
# their bodies: `.paper-leaf` / `.paper-bed` / `.rail-leaf` in EXTRA_CSS now
# take `widget_face()` whole. Cairo keeps only what has no widget to hang
# CSS on: the sheet of paper itself and the folio number.



# ── THIS APP'S IDENTITY, AND ITS DEPTH LADDER ────────────────────────
# Reader is PLUM, the family nyxus_media.py and nyxus_viewer.py wear. A
# document and a picture are the same kind of work — something you look at
# that you did not make — so the three apps read as one shelf rather than
# three unrelated blue windows.
#
# `accent_depth()` is the half that answers WHICH LEVEL. Three stops name a
# family; the five rungs below are derived from those three stops with the
# HUE HELD FIXED (`nyxus_palette.derive`), so the sidebar panel, a thumb
# standing on it, the thumb you are on and its crown are four separable
# values that cannot be a second hue. That is the whole reason a derived
# rung is safe where a hand-picked one is not.
#
# WHAT DELIBERATELY DOES NOT MOVE, all of it recorded rather than rediscovered:
#   `.stage` is transparent ON PURPOSE and `_paint_page_rail()` was deleted
#     as a second glass recipe. Neither is reinstated here. The page leaf
#     sits on the void desk and already measures (13, 11, 19).
#   `.paper-leaf` / `.rail-leaf` keep `lifted_face()` — the shared material.
#     An accent NEVER replaces the material; it lays ON it, which is the
#     rule `.card.selected` broke by restating its own background.
#   `.headrule` stays glacier. TRK-3271 moved the signature rule off a
#     multi-hue sweep deliberately, and reversing a standing ruling to buy
#     2 px of colour is not a trade this pass is entitled to make.
#   keyboard focus stays ICE_FOCUS everywhere. "Where is the keyboard" and
#     "which one did I choose" are two questions and Files' drop-target
#     lesson is that one ring must not answer both.
#   the search highlight rectangles in `_draw_page` stay as they are: a
#     match is MEANING, and rule 4 outranks identity.
ACCENT = app_accent("reader")
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]
# ⚠ NO DRAWN GROUND HERE, AND NOT BY OVERSIGHT.
# The appkit field painter used to lay a Cairo "desk" field UNDER this
# window's content. Removed 2026-09-07 per
# docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §3 / §7.1: `glass_stack()`
# already reproduces the desktop-widget ground exactly — same layers, same
# alphas, same hexes — so a painted field was a SECOND material over the
# shared one, which is the defect the owner named. The colour comes from
# the small controls sitting ON the material, never from the material.


DEPTH = accent_depth("reader")
A_GROUND, A_PANEL = DEPTH["ground"], DEPTH["panel"]
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
.reader-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.reader-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 600;
    color: #edf1ff;
    letter-spacing: -0.4px;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* RULE 1+2 — the chrome bands are a SURFACE on the void window, and light
 * comes from above, so they take the lit top edge and nothing else. An even
 * four-sided outline reads as a table cell; these are bands, not cells. */
.reader-toolbar {{
    background-color: {SURFACE};
    /* The GLAZE — the band ramping down toward the ground it stands on, so
     * it has a lit head and a seated foot instead of one even value. This is
     * `swellGround`'s job in the QML stack and `draw_face`'s glaze layer in
     * Cairo; a flat {SURFACE} fill was the material with its middle layer
     * missing, which is why the band read as paper rather than glass. */
    /* ⚠ THE ACCENT REPLACES THE GLACIER STOP, IT DOES NOT LAYER OVER IT.
     * Compositing an accent wash onto a glacier wash IS mixing them, and
     * plum sits 157 deg from glacier — far outside rule 8's 40 deg, which
     * is exactly how a lane produced olive on 2026-09-07. One hue in one
     * gradient; `nyxus_palette.assert_mixable` is the check if this is ever
     * layered instead. */
{glass_stack()}
    border-top: none;
    border-bottom: 1px solid rgba(183, 230, 242, 0.45);
    padding: 8px 14px;
}}
/* RULE 7 — the page total and the zoom readout are OBJECTS, not runs of
 * grey text floating on the band. Each gets its own ground one rung up
 * (elevated), its own quiet seam and its own top light, so the toolbar
 * reads as a row of instruments rather than a caption. The value inside
 * stays on the text ladder and never takes the accent. */
.reader-toolbar .subtle {{
    background-color: rgba(3, 7, 10, 0.46);
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    border-top-color: {LIT_TOP};
    border-radius: 9px;
    padding: 3px 10px;
    color: {GREY_LIGHT};
}}
/* RULE 7 — a text field is RECESSED, so it is the inverse of a card: a
 * ground one step BELOW the band it sits in, a catch-shadow under its own
 * lip instead of a lit crown, and a QUIET seam. It carried the same
 * full-strength {ICE_SEAM} box every other object in the app wore, which is
 * how eight kinds of thing end up in one outline and the screen reads as a
 * wireframe. This is `nyxus_sysmon_gtk.py`'s `.search-e` vocabulary, not a
 * second invention — Monitor is the surface the owner has approved. */
.pageentry {{
    font-family: "JetBrainsMono Nerd Font"; font-size: 12px;
    padding: 4px 8px;
    color: {ICE_PEAK};
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-radius: 10px;
    background-color: {rgba_str(VOID, 0.34)};
    box-shadow: inset 0 1px 2px {rgba_str(VOID, 0.55)};
    caret-color: {ICE_HOVER};
}}
.pageentry:hover {{ border-color: rgba(255, 255, 255, 0.14); }}
.pageentry:focus {{ border-color: rgba(255, 255, 255, 0.22); }}
.findbar {{
    padding: 6px 14px;
    border-top: 1px solid {LIT_TOP};
    border-bottom: 1px solid rgba(79, 127, 166, 0.45);
    background: rgba(3, 7, 9, 0.34);
}}
.reader-desk .primary {{
    background-color: #030709;
    background-image: none;
    box-shadow: none;
    color: {ICE_PEAK}; font-weight: 700;
    border: 1px solid rgba(255, 255, 255, 0.07); border-radius: 12px; padding: 8px 18px;
}}
.reader-desk .primary:hover {{
    background-image: none;
    background-color: #05080a;
    border-color: rgba(255, 255, 255, 0.14);
}}
.reader-desk .ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(255, 255, 255, 0.07); border-radius: 12px; padding: 8px 16px;
}}
.reader-desk .ghost:hover {{
    border-color: rgba(255, 255, 255, 0.14);
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
.reader-desk .ghost:focus {{
    border-color: rgba(255, 255, 255, 0.22);
    box-shadow: none;
}}
.reader-toolbar button {{
    background-image: none;
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
}}
.reader-toolbar button:hover {{
    background-image: none;
    border-color: rgba(255, 255, 255, 0.14);
}}
.reader-toolbar button:checked, .reader-toolbar .nyx-seg > button:checked {{
    background-image: linear-gradient(to bottom, {rgba_str(ICE_HOVER, 0.10)}, {rgba_str(ICE_HOVER, 0.10)});
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
}}
/* ⚠ THE MASK. This was `background: {VOID}` — an OPAQUE flat sheet laid over
 * the whole desk, and `apply_glass` had already dressed the window in the
 * five-layer widget face underneath it. Every layer of the material was
 * therefore being painted and then covered, in the largest region of the
 * app, which is why Reader read as one solid colour no matter what was on
 * it. Transparent now, so the desk IS the window's material: the void
 * ground, its swell and its bleed pools, moving with the wallpaper. */
.stage {{
    background: transparent;
    background-color: transparent;
}}
/* RULE 0 — the leaf is a CARD, so it wears the shared face, not a
 * hand-painted slab. `padding: 0` because the paper is an overlay child
 * already inset by RAIL_PAD; radius/padding are the supported way to vary
 * the material per place, and they are the ONLY thing varied here. */
/* ⚠ LIFTED. `widget_face()` here left the leaf standing off the desk by
   about one point of RGB — rule 1 satisfied on paper, invisible in fact.
   Same material, same single `glass_stack()` call, one glacier[1] tint
   passed through `over=`. See `lifted_face`. */
.paper-leaf {{
{lifted_face(radius="10px", padding="0px", lift=0.10)}
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
}}
.paper-leaf.current {{ border-color: rgba(255, 255, 255, 0.14); }}
.paper-bed {{
{lifted_face(radius="10px", padding="0px", lift=0.10)}
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
}}
.reader-empty {{
    padding: 28px 36px;
}}
.reader-empty-title {{
    font-family: "{FONT_UI}";
    font-size: 28px;
    font-weight: 700;
    color: {ICE_PEAK};
}}
.reader-empty-sub {{
    font-size: 13px;
    color: {GREY_TERTIARY};
}}
/* RULE 1 — the page rail is the PANEL between the void window and the
 * elevated leaves on it. It was {VOID}, i.e. the same value as the window
 * behind it and the same value as the desk beside it: a card, a panel and a
 * ground all measuring #020506, which is a delta of (0,0,0) and the exact
 * defect the Settings pass had to fix across 38 pages. Surface is one rung
 * up, so the sequence void -> surface -> elevated now actually exists. */
.sidebar {{
    background-color: {SURFACE};
    /* The same missing glaze as the toolbar: the rung was right and the
     * ramp was absent, so a 760 px-tall panel carried one flat value from
     * top to bottom. */
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.40)}, {rgba_str(VOID, 0.34)});
    border-top: 1px solid {LIT_TOP};
    border-right: 1px solid rgba(79, 127, 166, 0.45);
}}
.rail-scroll {{
    background: transparent;
    background-color: transparent;
    border: none;
    box-shadow: none;
}}
/* RULE 0 — a rail thumb is the same object as a desk leaf, one size down,
 * so it is the same material with a tighter radius and no outer glow: it
 * sits inside a panel the compositor is not shadowing and two shadows on
 * one object is what made every app look like a sticker. State moves the
 * SEAM up the glacier ladder and never restates the background, which is
 * how `.card.selected` used to silently delete four of its own layers. */
/* ⚠ THE CASE THAT MATTERS MOST FOR THIS: the rail is DOZENS OF IDENTICAL
   OBJECTS in a column, and a one-point step across dozens of neighbours
   reads as one sheet with lines on it no matter how correct each object
   is. Lifted harder than the desk leaf because these are small and stacked
   tight, where the eye has less edge to work with. */
.rail-leaf {{
{lifted_face(radius="8px", padding="0px", glow=False, lift=0.14)}
    margin: 4px 6px;
    min-height: 0;
    min-width: 0;
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
}}
.rail-leaf:hover {{ border-color: rgba(255, 255, 255, 0.14); }}
/* RULE 4 — WHERE AM I IN THIS DOCUMENT. The current thumb was separated
   from forty identical neighbours by one border colour, which is not enough
   to find at a glance in a scrolling rail. It gets its own ground and a
   crown that reads. ⚠ The background is ADDED as a gradient over the face,
   never restated as a flat fill: restating it is how `.card.selected`
   silently deleted four of the material's own layers (TRK-3372). */
.rail-leaf.current {{
    /* WHERE AM I IN THIS DOCUMENT — a standing choice, so it takes the
       app's own `chosen` rung rather than borrowing the focus ring. Three
       rungs of one hue: the ground is `card`, the wash is `chosen`, the
       crown stays peak ice because a crown is a LIGHT, not a colour. */
    border-color: {A_LIT};
    background-image: linear-gradient(to bottom,
        {rgba_str(A_CHOSEN, 0.34)}, {rgba_str(A_CARD, 0.32)});
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.34)};
}}
.rail-leaf:focus, .rail-leaf:focus-visible {{
    border-color: rgba(255, 255, 255, 0.22);
    outline: none;
}}
.tocrow {{
    background: transparent; border: none; padding: 5px 10px;
    font-size: 12px; color: {ICE_PEAK};
}}
.tocrow:hover {{
    color: {A_LIT};
    background-color: {rgba_str(A_CHOSEN, 0.18)};
}}
/* RULE 4 — A BOOKMARK IS A STANDING CHOICE, so the marker takes the app's
 * `chosen`/`lit` rungs, never the focus ring: "did I mark this page" and
 * "where is the keyboard" are two questions and one ring must not answer
 * both (the drop-target lesson from Files). ⚠ `.ghost` is deliberately
 * `background: transparent` — it is NOT a `widget_face()` card — so laying
 * a wash on it here adds a layer rather than deleting five (TRK-3372). */
.reader-desk .ghost.marked {{
    color: {A_LIT};
    border-color: {A_LIT};
    background-color: {rgba_str(A_CHOSEN, 0.30)};
}}
.reader-desk .ghost.marked:hover {{
    border-color: rgba(255, 255, 255, 0.14);
    background-color: {rgba_str(A_CHOSEN, 0.44)};
}}
/* The page box is the OTHER place the state has to read, because that is
 * where the eye already is when turning pages. A crown, not a fill: the
 * recessed field keeps its own ground and only its lip lights. */
.pageentry.marked {{
    border-color: {A_LIT};
    box-shadow: inset 0 1px 2px {rgba_str(VOID, 0.55)},
                inset 0 0 0 1px {rgba_str(A_CHOSEN, 0.55)};
}}
/* A bookmark row is a `.tocrow` that can also be the page you are ON. Same
 * transparent ground, same accent vocabulary, one rung brighter when it is
 * the current page so the list answers "where am I" too. */
.bmrow {{
    background: transparent; border: none; padding: 5px 4px 5px 10px;
    font-size: 12px; color: {ICE_PEAK};
}}
.bmrow:hover {{
    color: {A_LIT};
    background-color: {rgba_str(A_CHOSEN, 0.18)};
}}
.bmrow.current {{
    color: {A_LIT};
    background-color: {rgba_str(A_CHOSEN, 0.34)};
    box-shadow: inset 2px 0 0 {A_LIT};
}}
.bmpage {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.06em;
    color: {A_LIT};
}}
.bmline {{
    font-size: 11px;
    color: {rgba_str(GREY_TERTIARY, 0.90)};
}}
/* RULE 2 — remove is a seam-weight glyph, not a red plate. Reader has no
 * destructive chrome (see the ICE block above) and dropping a bookmark is
 * undoable in one keystroke, so it stays on the quiet ladder. */
.bmdel {{
    background: transparent; border: none; box-shadow: none;
    padding: 2px 8px; min-width: 0; min-height: 0;
    font-size: 11px;
    color: {rgba_str(GREY_TERTIARY, 0.70)};
}}
.bmdel:hover {{ color: {ICE_HOVER}; }}
.bmdel:focus {{ box-shadow: inset 0 0 0 1px {ICE_FOCUS}; }}
/* ⚠ MEASURED, NOT GUESSED. The rail asks for `width_request=196`, but that
 * is a MINIMUM and the stack switcher's own minimum overrode it: GTK's
 * default `button` carries `min-width: 100px` + padding, so each linked
 * toggle measured 133 px. Two pages already forced the rail to 267 px —
 * before this pass, and unnoticed because the rail is closed by default —
 * and a third page took it to 401 px, i.e. a fifth of the window spent on
 * three words. Measured with `widget.measure(HORIZONTAL, -1)` inside the
 * capture harness; see the brief. The rail is a rail, not a toolbar. */
.sidebar stackswitcher button {{
    min-width: 0;
    min-height: 0;
    padding: 4px 6px;
    font-size: 11px;
}}
.bmempty {{
    padding: 16px 12px;
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
.reader-status {{
    background-color: {SURFACE};
    /* Half the head band's weight. A window warm at the top and cold at
       the foot is two apps in one frame. */
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.28)}, {rgba_str(VOID, 0.30)});
    /* RULE 2 — it wore a full {ICE_SEAM} rule on its top edge, i.e. the
     * seam weight used for a card's whole outline, spent on the one edge
     * that should instead be catching light. Lit, like every other band. */
    border-top: 1px solid {LIT_TOP};
    color: {GREY_LIGHT};
    font-size: 11px;
    letter-spacing: 0.04em;
    padding: 6px 14px 8px 14px;
}}
/* RULE 3 — a property KEY is a label: it names the value and gets out of
 * the way. It was {ICE_HOVER}, i.e. the accent, at the same weight as the
 * value beside it, so both halves of every row asked to be read first.
 * Off the accent and onto the dim rung, the way Monitor's card titles and
 * column headings went (TRK-3749). */
.propkey {{
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.18em;
    color: {rgba_str(GREY_TERTIARY, 0.78)};
}}
.propval {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    color: {ICE_PEAK};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_reader.py EXTRA_CSS")


# ── poppler, behind one wall ─────────────────────────────────────────────
def _run(argv, timeout=SUBPROC_TIMEOUT):
    """Run a poppler tool. Returns (returncode, stdout bytes, stderr text)."""
    try:
        p = subprocess.run(argv, capture_output=True, timeout=timeout)
        return p.returncode, p.stdout, p.stderr.decode(errors="replace")
    except subprocess.TimeoutExpired:
        return 124, b"", f"{argv[0]} timed out"
    except OSError as e:
        return 127, b"", str(e)


class PasswordRequired(Exception):
    pass


class DocError(Exception):
    pass


class Doc:
    """Everything the poppler CLI knows about one file."""

    def __init__(self, path: Path, password: str = ""):
        self.path = path
        self.password = password
        self.n_pages = 0
        self.sizes: list[tuple[float, float]] = []   # doc pts, page rot applied
        self.title = ""
        self.meta: list[tuple[str, str]] = []

    def _pw(self):
        return ["-upw", self.password] if self.password else []

    def load(self):
        rc, out, err = _run(["pdfinfo", *self._pw(), "-f", "1", "-l", "999999",
                             str(self.path)])
        if rc != 0:
            low = err.lower()
            if "password" in low or "encrypted" in low:
                raise PasswordRequired()
            raise DocError(err.strip().splitlines()[-1] if err.strip()
                           else f"pdfinfo failed ({rc})")
        sizes, rots = {}, {}
        for line in out.decode(errors="replace").splitlines():
            m = re.match(r"Page\s+(\d+)\s+size:\s+([\d.]+) x ([\d.]+)", line)
            if m:
                sizes[int(m.group(1))] = (float(m.group(2)), float(m.group(3)))
                continue
            m = re.match(r"Page\s+(\d+)\s+rot:\s+(\d+)", line)
            if m:
                rots[int(m.group(1))] = int(m.group(2))
                continue
            if ":" in line:
                k, v = line.split(":", 1)
                k, v = k.strip(), v.strip()
                if k == "Pages":
                    self.n_pages = int(v)
                elif k in ("Title", "Author", "Subject", "Creator", "Producer",
                           "CreationDate", "ModDate", "PDF version", "Page size",
                           "File size", "Encrypted", "Form", "Tagged"):
                    if v:
                        self.meta.append((k, v))
                    if k == "Title":
                        self.title = v
        if not self.n_pages or not sizes:
            raise DocError("pdfinfo reported no pages")
        self.sizes = []
        for i in range(1, self.n_pages + 1):
            w, h = sizes.get(i, sizes[min(sizes)])
            # pdftocairo applies /Rotate itself, so layout must see the
            # post-rotation size or landscape-scanned pages get squashed.
            if rots.get(i, 0) in (90, 270):
                w, h = h, w
            self.sizes.append((w, h))

    def outline(self) -> list[tuple[int, str, int]]:
        """[(depth, title, page)] — pdftohtml is the only CLI that dumps it."""
        rc, out, _err = _run(["pdftohtml", *self._pw(), "-f", "1", "-l", "1",
                              "-i", "-q", "-stdout", "-xml", str(self.path)])
        if rc != 0:
            return []
        items, depth = [], 0
        for tok in re.finditer(
                r"<outline>|</outline>|<item page=\"(\d+)\"[^>]*>(.*?)</item>",
                out.decode(errors="replace"), re.S):
            if tok.group(0) == "<outline>":
                depth += 1
            elif tok.group(0) == "</outline>":
                depth -= 1
            elif tok.group(1):
                items.append((max(depth - 1, 0),
                              html.unescape(tok.group(2)).strip(),
                              int(tok.group(1))))
        return items

    def load_words(self):
        """Per page: ([(x0,y0,x1,y1,text)], (page_w, page_h)) in doc pts."""
        rc, out, err = _run(["pdftotext", *self._pw(), "-bbox",
                             str(self.path), "-"],
                            timeout=SUBPROC_TIMEOUT * 4)
        if rc != 0:
            raise DocError(err.strip() or "pdftotext failed")
        pages = []
        words: list[tuple[float, float, float, float, str]] = []
        dims = (612.0, 792.0)
        for line in out.decode(errors="replace").splitlines():
            m = re.search(r'<page width="([\d.]+)" height="([\d.]+)"', line)
            if m:
                words = []
                dims = (float(m.group(1)), float(m.group(2)))
                pages.append((words, dims))
                continue
            m = re.search(r'<word xMin="([\d.eE+-]+)" yMin="([\d.eE+-]+)" '
                          r'xMax="([\d.eE+-]+)" yMax="([\d.eE+-]+)">(.*?)</word>',
                          line)
            if m:
                words.append((float(m.group(1)), float(m.group(2)),
                              float(m.group(3)), float(m.group(4)),
                              html.unescape(m.group(5))))
        return pages

    def render(self, page: int, dpi: int, out_base: str) -> str:
        """Render one page to PNG. Returns the path or raises DocError."""
        rc, _out, err = _run(["pdftocairo", *self._pw(), "-png",
                              "-f", str(page), "-l", str(page),
                              "-r", str(dpi), "-singlefile",
                              str(self.path), out_base])
        path = out_base + ".png"
        if rc != 0 or not os.path.exists(path):
            raise DocError(err.strip() or f"pdftocairo failed on page {page}")
        return path


# ── view-rotation transforms (doc pts ↔ view pts) ────────────────────────
def rect_doc_to_view(r, rot, w, h):
    x0, y0, x1, y1 = r
    if rot == 0:
        return (x0, y0, x1, y1)
    if rot == 90:      # clockwise: (x,y) → (h − y, x)
        return (h - y1, x0, h - y0, x1)
    if rot == 180:
        return (w - x1, h - y1, w - x0, h - y0)
    return (y0, w - x1, y1, w - x0)      # 270


def rect_view_to_doc(r, rot, w, h):
    """Inverse of rect_doc_to_view; (w, h) are still the DOC page dims."""
    x0, y0, x1, y1 = r
    if rot == 0:
        return (x0, y0, x1, y1)
    if rot == 90:      # inverse of above: (xv,yv) → (yv, h − xv)
        return (y0, h - x1, y1, h - x0)
    if rot == 180:
        return (w - x1, h - y1, w - x0, h - y0)
    return (w - y1, x0, w - y0, x1)      # 270


ROT_SIMPLE = {90: GdkPixbuf.PixbufRotation.CLOCKWISE,
              180: GdkPixbuf.PixbufRotation.UPSIDEDOWN,
              270: GdkPixbuf.PixbufRotation.COUNTERCLOCKWISE}


class PaperBed(Gtk.DrawingArea):
    """Blank paper on an ice rail — the page object at rest."""

    def __init__(self) -> None:
        super().__init__()
        self.set_content_width(168)
        self.set_content_height(236)
        self.set_halign(Gtk.Align.CENTER)
        self.set_can_target(False)
        self.add_css_class("paper-bed")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        # The rail around this paper is `.paper-bed`'s `widget_face()`,
        # painted by GTK behind this draw func. Cairo draws the SHEET only.
        ix, iy = RAIL_PAD, RAIL_PAD
        iw = max(4.0, width - 2 * RAIL_PAD)
        ih = max(4.0, height - 2 * RAIL_PAD)
        cr.set_source_rgb(1, 1, 1)
        cr.rectangle(ix, iy, iw, ih)
        cr.fill()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.55))
        cr.rectangle(ix + 0.5, iy + 0.5, iw - 1, ih - 1)
        cr.stroke()


class PaperLeaf(Gtk.Overlay):
    """One sheet of paper on the void desk. Reader's signature object.

    The paper is the PDF. The ice rail is elevated stock around it —
    not a CSS pane, not Viewer's film cell, not Media's vinyl.
    """

    def __init__(self, reader: "Reader", page: int) -> None:
        super().__init__()
        self.page = page
        self._here = False
        self.add_css_class("paper-leaf")

        # The rail is `.paper-leaf`'s own `widget_face()` — this overlay IS
        # the card, so it needs no DrawingArea to paint one. The main child
        # is an empty box that only carries the allocation.
        face = Gtk.Box()
        face.set_can_target(False)
        face.set_hexpand(True)
        face.set_vexpand(True)
        self._face = face
        self.set_child(face)

        paper = Gtk.DrawingArea()
        paper.set_draw_func(reader._draw_page, page)
        paper.set_halign(Gtk.Align.FILL)
        paper.set_valign(Gtk.Align.FILL)
        paper.set_hexpand(True)
        paper.set_vexpand(True)
        paper.set_margin_start(RAIL_PAD)
        paper.set_margin_end(RAIL_PAD)
        paper.set_margin_top(RAIL_PAD)
        paper.set_margin_bottom(RAIL_PAD)
        self.paper = paper
        self.add_overlay(paper)
        self.set_measure_overlay(paper, True)

        drag = Gtk.GestureDrag()
        drag.connect("drag-begin", reader._sel_begin, page)
        drag.connect("drag-update", reader._sel_update, page)
        drag.connect("drag-end", reader._sel_end, page)
        paper.add_controller(drag)

    def set_paper_size(self, pw: int, ph: int) -> None:
        self.paper.set_size_request(pw, ph)
        self.set_size_request(pw + 2 * RAIL_PAD, ph + 2 * RAIL_PAD)

    def set_current(self, here: bool) -> None:
        # State moves the SEAM up the glacier ladder (`.current` sets
        # border-color) rather than restating the material underneath it.
        if here != self._here:
            self._here = here
            if here:
                self.add_css_class("current")
            else:
                self.remove_css_class("current")


class RailLeaf(Gtk.Button):
    """One ice page on the page rail. Not a CSS-bordered thumb, not film."""

    def __init__(self, page: int, page_w: float, page_h: float, on_goto) -> None:
        super().__init__()
        self.page = page
        self._pb = None
        self._here = False
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.add_css_class("rail-leaf")
        # The button used to stretch the full width of the rail while its
        # thumbnail stayed THUMB_W wide, so half of every leaf was dead
        # space. That was invisible while the leaf had no ground of its own;
        # the moment it became a card, the empty half became the largest
        # thing in the panel. The card is now exactly the object it contains.
        self.set_halign(Gtk.Align.CENTER)
        self.set_tooltip_text(f"Page {page}")
        self.set_focus_on_click(True)
        paper_h = max(1, round(THUMB_W * page_h / max(page_w, 1.0)))
        self._pw, self._ph = THUMB_W, paper_h
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_width(THUMB_W + 2 * RAIL_INSET)
        area.set_content_height(paper_h + 2 * RAIL_INSET + FOLIO_H)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda *_: on_goto(page))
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
        # `.rail-leaf` wears `widget_face()`; hover / focus / current are CSS
        # states on the SEAM. Cairo draws the thumbnail and the folio only.
        wx, wy = float(RAIL_INSET), float(RAIL_INSET)
        pw, ph = float(self._pw), float(self._ph)
        cr.save()
        cr.rectangle(wx, wy, pw, ph)
        cr.clip()
        if self._pb is not None:
            cr.save()
            cr.translate(wx, wy)
            cr.scale(pw / max(self._pb.get_width(), 1),
                     ph / max(self._pb.get_height(), 1))
            Gdk.cairo_set_source_pixbuf(cr, self._pb, 0, 0)
            cr.paint()
            cr.restore()
        else:
            cr.set_source_rgb(1, 1, 1)
            cr.rectangle(wx, wy, pw, ph)
            cr.fill()
        cr.restore()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.55))
        cr.rectangle(wx + 0.5, wy + 0.5, pw - 1, ph - 1)
        cr.stroke()

        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("JetBrainsMono Nerd Font")
        desc.set_weight(Pango.Weight.BOLD if self._here else Pango.Weight.SEMIBOLD)
        desc.set_size(int(11 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(str(self.page), -1)
        tw, th = layout.get_pixel_size()
        if self._here or self._kbd:
            ink = ICE_PEAK
        elif self._hover:
            ink = ICE_HOVER
        else:
            ink = ICE_SEAM
        cr.set_source_rgba(*_ice_rgba(ink, 1.0))
        cr.move_to((width - tw) / 2.0, wy + ph + max(0, (FOLIO_H - th) / 2.0))
        PangoCairo.show_layout(cr, layout)


class Reader(Gtk.ApplicationWindow):
    def __init__(self, app, start: Path | None):
        super().__init__(application=app, title="Nyxus Reader")
        self.set_default_size(1160, 820)

        self.doc: Doc | None = None
        self.zoom_mode: str | float = "width"     # 'width' | 'page' | float
        self.scale = 1.0                          # px per view pt
        self.rot = 0                              # view rotation, degrees cw
        self.cur_page = 1
        self.gen = 0                              # bumps on zoom/rot: stale jobs die

        self.pix: dict[tuple, GdkPixbuf.Pixbuf] = {}    # (page, dpi, rot) → pixbuf
        self.thumbs: dict[int, GdkPixbuf.Pixbuf] = {}
        self.pending: set[tuple] = set()
        self.page_px: list[tuple[int, int]] = []
        self.offsets: list[int] = []              # top of each page on the stage

        self.words: list | None = None            # from Doc.load_words
        self.words_loading = False
        self.matches: list[tuple[int, list]] = [] # (page, [word rects]) per hit
        self.match_i = -1
        self.match_pages: dict[int, list] = {}    # page → rects, for draw
        self.sel_page = 0                         # 1-based; 0 = none
        self.sel_rect_px = None                   # live rubber band, page px
        self.sel_rects: list = []                 # chosen word rects, doc pts
        self.sel_text = ""

        # ── memory (see the MEMORY block at the top of this file) ────
        # `_store` is the whole file; `_state` is the entry for the doc
        # currently open, and is the only one this window writes.
        self._store: dict = load_store()
        self._key_id: str | None = None
        self._state: dict = _clean_state(None)
        self._save_src = 0
        self._restoring = False

        self.tmpdir = tempfile.mkdtemp(prefix="nyxus-reader-")
        atexit.register(shutil.rmtree, self.tmpdir, ignore_errors=True)
        self.jobs: queue.PriorityQueue = queue.PriorityQueue()
        self._seq = 0
        threading.Thread(target=self._worker, daemon=True).start()

        self._build_ui()

        if start:
            self._open_path(start)
        else:
            self.status.set_text("Open a PDF to begin.")

    # ── UI scaffolding ───────────────────────────────────────────────
    def _build_ui(self):
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("reader-desk")
        # ⚠ THE DESK IS THE WINDOW'S OWN MATERIAL, AND IT IS SUPPOSED TO BE
        # DARK. This used to wrap `root` in a Gtk.Overlay carrying a Cairo
        # `desk` field, to drive down a "near-void %" metric that has since
        # been RETIRED — it treated a dark ground as a defect while the
        # vitals widget, the reference design, is flat dark ground. The
        # overlay is gone; `apply_glass` puts `glass_stack()` on the window
        # and that IS the widget ground. The paper still keeps its own
        # treatment, which is what makes the page read against the desk.
        _content = root
        self.set_child(_content)
        root.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(12)
        brand.set_margin_start(18)
        brand.set_margin_end(18)
        brand.set_margin_bottom(2)
        kicker = Gtk.Label(label="READER", xalign=0)
        kicker.add_css_class("reader-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("reader-wordmark")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        bar = Gtk.Box(spacing=8)
        bar.add_css_class("reader-toolbar")
        root.append(bar)

        def ghost(label, cb, tip):
            b = Gtk.Button(label=label)
            b.add_css_class("ghost")
            b.set_tooltip_text(tip)
            b.connect("clicked", cb)
            bar.append(b)
            return b

        op = Gtk.Button(label="Open")
        op.add_css_class("primary")
        op.set_tooltip_text("Open a PDF (Ctrl+O)")
        op.connect("clicked", self._open_dialog)
        bar.append(op)
        ghost("☰", self._toggle_sidebar, "Pages and contents (F9)")

        self.page_entry = Gtk.Entry(width_chars=4, xalign=1.0)
        self.page_entry.add_css_class("pageentry")
        self.page_entry.connect("activate", self._jump_entry)
        bar.append(self.page_entry)
        # docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §4 — a page count is a
        # CHIP, not a caption: `.nyx-count` is the shared outlined/mono rung
        # (`47.png`'s "10.3 MiB total"), replacing the local `.subtle` face
        # that made every readout in this bar the same grey as its label.
        self.page_total = Gtk.Label(label="/ —")
        self.page_total.add_css_class("nyx-count")
        bar.append(self.page_total)

        ghost("−", lambda *_: self._zoom_step(1 / 1.2), "Zoom out (Ctrl+−)")
        # The zoom percentage is a live VALUE, not a count, so it takes the
        # pale readout rung (`.nyx-readout`) instead of the outlined chip —
        # same distinction `CONTROLS_CSS` draws between `.nyx-rowvalue` and
        # `.nyx-readout`, and the two now look different in this toolbar
        # instead of being the same `.subtle` grey.
        self.zoom_lbl = Gtk.Label(label="—")
        self.zoom_lbl.add_css_class("nyx-readout")
        bar.append(self.zoom_lbl)
        ghost("+", lambda *_: self._zoom_step(1.2), "Zoom in (Ctrl++)")

        # `48.png` — a view-mode choice is a SEGMENTED SELECTOR, not two
        # buttons that happen to sit next to each other, so "which one is
        # active" is legible without reading the label. `.nyx-seg` is the
        # groove; `_sync_zoom_ui` below is what keeps `.selected` matching
        # `self.zoom_mode`, including the numeric-zoom case where NEITHER
        # member is selected (a scroll-wheel zoom is not a fit mode).
        seg = Gtk.Box()
        seg.add_css_class("nyx-seg")
        self.fit_width_btn = Gtk.Button(label="Fit width")
        self.fit_width_btn.set_tooltip_text("Ctrl+0")
        self.fit_width_btn.connect("clicked", lambda *_: self._set_zoom("width"))
        seg.append(self.fit_width_btn)
        self.fit_page_btn = Gtk.Button(label="Fit page")
        self.fit_page_btn.set_tooltip_text("Whole page")
        self.fit_page_btn.connect("clicked", lambda *_: self._set_zoom("page"))
        seg.append(self.fit_page_btn)
        bar.append(seg)
        self._sync_zoom_ui()
        ghost("⟳", self._rotate, "Rotate view (R)")
        # ⚠ NOT terminal-only knowledge: the keystroke is in the tooltip and
        # in the appkit shortcut sheet, and the glyph itself carries the
        # state (☆ unmarked / ★ marked) so the affordance is legible with
        # no hover at all. U+2605/U+2606 are in DejaVu Sans, which is why
        # they are used here and not a Nerd Font private-use codepoint.
        self.mark_btn = ghost("☆", self._toggle_bookmark,
                              "Bookmark this page (Ctrl+D)")

        spacer = Gtk.Box(hexpand=True)
        bar.append(spacer)
        ghost("Find", self._toggle_find, "Find in document (Ctrl+F)")
        ghost("Print", self._print, "Print (Ctrl+P)")
        ghost("Properties", self._properties, "Document properties")

        # password banner, hidden until an encrypted file shows up
        self.pw_bar = Gtk.Revealer(transition_type=Gtk.RevealerTransitionType.SLIDE_DOWN)
        pw_box = Gtk.Box(spacing=8)
        pw_box.add_css_class("findbar")
        pw_box.append(Gtk.Label(label="This file is password-protected."))
        self.pw_entry = Gtk.PasswordEntry(hexpand=True,
                                          placeholder_text="Password")
        self.pw_entry.connect("activate", self._unlock)
        pw_box.append(self.pw_entry)
        unlock = Gtk.Button(label="Unlock")
        unlock.add_css_class("primary")
        unlock.connect("clicked", self._unlock)
        pw_box.append(unlock)
        self.pw_bar.set_child(pw_box)
        root.append(self.pw_bar)

        # find bar
        self.find_bar = Gtk.Revealer(transition_type=Gtk.RevealerTransitionType.SLIDE_DOWN)
        fb = Gtk.Box(spacing=8)
        fb.add_css_class("findbar")
        self.find_entry = Gtk.SearchEntry(hexpand=True,
                                          placeholder_text="Find in document…")
        self.find_entry.connect("activate", lambda *_: self._find_go(+1))
        self.find_entry.connect("search-changed", self._find_changed)
        # SearchEntry eats Escape itself and emits this instead
        self.find_entry.connect("stop-search", lambda *_: self._toggle_find())
        fb.append(self.find_entry)
        self.find_count = Gtk.Label(label="")
        # "3 of 12" is a count, same role as the page total above.
        self.find_count.add_css_class("nyx-count")
        fb.append(self.find_count)
        for lbl, d, tip in (("▲", -1, "Previous (Shift+F3)"), ("▼", +1, "Next (F3)")):
            b = Gtk.Button(label=lbl)
            b.add_css_class("ghost")
            b.set_tooltip_text(tip)
            b.connect("clicked", lambda _b, dd=d: self._find_go(dd))
            fb.append(b)
        close = Gtk.Button(label="✕")
        close.add_css_class("ghost")
        close.connect("clicked", lambda *_: self._toggle_find())
        fb.append(close)
        self.find_bar.set_child(fb)
        root.append(self.find_bar)

        # sidebar + stage
        split = Gtk.Box()
        root.append(split)
        self.sidebar = Gtk.Revealer(
            transition_type=Gtk.RevealerTransitionType.SLIDE_RIGHT)
        sb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, width_request=196)
        sb.add_css_class("sidebar")
        self.side_stack = Gtk.Stack()
        sw = Gtk.StackSwitcher(stack=self.side_stack, halign=Gtk.Align.CENTER)
        sw.set_margin_top(8)
        sb.append(sw)
        self.thumb_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        tsc = Gtk.ScrolledWindow(vexpand=True, child=self.thumb_box)
        tsc.add_css_class("rail-scroll")
        tsc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.side_stack.add_titled(tsc, "pages", "Pages")
        self.toc_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        osc = Gtk.ScrolledWindow(vexpand=True, child=self.toc_box)
        osc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.side_stack.add_titled(osc, "toc", "Contents")
        self.bm_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        bsc = Gtk.ScrolledWindow(vexpand=True, child=self.bm_box)
        bsc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        # ⚠ STOP THE EXPAND FLAG HERE. A bookmark row's jump button is
        # `hexpand` so the ✕ sits at the far end of the row — and in GTK4
        # `hexpand` PROPAGATES up through every ancestor that has not set
        # the flag explicitly. Left alone it reached the Revealer, and the
        # rail took roughly a thousand pixels of the window: the page then
        # fit-widthed down to 65%. Setting it explicitly to False here is
        # what makes the propagation stop (`hexpand-set`), and it must be
        # on BOTH the box and the scroller.
        self.bm_box.set_hexpand(False)
        bsc.set_hexpand(False)
        self.side_stack.add_titled(bsc, "marks", "Marks")
        self.side_stack.connect("notify::visible-child-name",
                                lambda *_: self._queue_save())
        sb.append(self.side_stack)
        self.sidebar.set_child(sb)
        split.append(self.sidebar)

        self.pages_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                 spacing=PAGE_GAP, halign=Gtk.Align.CENTER)
        self.pages_box.set_margin_top(STAGE_PAD)
        self.pages_box.set_margin_bottom(STAGE_PAD)
        self.pages_box.set_margin_start(STAGE_PAD)
        self.pages_box.set_margin_end(STAGE_PAD)
        self.scroll = Gtk.ScrolledWindow(hexpand=True, vexpand=True,
                                         child=self.pages_box)
        self.scroll.add_css_class("stage")
        overlay = Gtk.Overlay()
        overlay.set_hexpand(True)
        overlay.set_vexpand(True)
        overlay.set_child(self.scroll)
        self.empty = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.empty.add_css_class("reader-empty")
        self.empty.set_halign(Gtk.Align.CENTER)
        self.empty.set_valign(Gtk.Align.CENTER)
        self.empty.append(PaperBed())
        empty_t = Gtk.Label(label="Open a PDF", xalign=0.5)
        empty_t.add_css_class("reader-empty-title")
        empty_s = Gtk.Label(
            label="The paper sits on a void desk. Ice page rail, contents, "
                  "bookmarks, find, print. It remembers where you stopped. "
                  "Drop a file here, or Open.",
            xalign=0.5)
        empty_s.add_css_class("reader-empty-sub")
        empty_s.set_wrap(True)
        empty_s.set_justify(Gtk.Justification.CENTER)
        empty_s.set_max_width_chars(42)
        self.empty.append(empty_t)
        self.empty.append(empty_s)
        overlay.add_overlay(self.empty)
        split.append(overlay)

        self.scroll.get_vadjustment().connect("value-changed", self._on_scroll)
        # page-size is the viewport itself, so this fires on every resize —
        # which is exactly when fit-width needs recomputing.
        self.scroll.get_hadjustment().connect("notify::page-size",
                                              lambda *_: self._relayout())
        self.scroll.get_vadjustment().connect("notify::page-size",
                                              lambda *_: self._relayout())

        self.status = Gtk.Label(xalign=0)
        self.status.add_css_class("reader-status")
        self.status.set_ellipsize(3)
        root.append(self.status)

        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._key)
        self.add_controller(kc)

        sc = Gtk.EventControllerScroll(
            flags=Gtk.EventControllerScrollFlags.VERTICAL)
        sc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        sc.connect("scroll", self._wheel)
        self.scroll.add_controller(sc)

        drop = Gtk.DropTarget.new(Gio.File, Gdk.DragAction.COPY)
        drop.connect("drop", lambda _t, f, _x, _y: self._open_path(
            Path(f.get_path())) or True)
        self.add_controller(drop)

        self.page_leaves: list[PaperLeaf] = []
        self.page_areas: list[Gtk.DrawingArea] = []
        self.rail_leaves: list[RailLeaf] = []
        self.bm_rows: dict[int, Gtk.Widget] = {}
        # Close is the ONE moment the debounce cannot cover, so it writes
        # synchronously. The debounce covers the crash case instead.
        self.connect("close-request", self._on_close_request)
        self._refresh_bookmarks()

    # ── opening ──────────────────────────────────────────────────────
    def _open_dialog(self, *_):
        d = Gtk.FileDialog(title="Open a PDF")
        f = Gtk.FileFilter()
        f.set_name("PDF documents")
        f.add_mime_type("application/pdf")
        fs = Gio.ListStore.new(Gtk.FileFilter)
        fs.append(f)
        d.set_filters(fs)
        d.open(self, None, self._opened)

    def _opened(self, dialog, res):
        try:
            f = dialog.open_finish(res)
            if f:
                self._open_path(Path(f.get_path()))
        except GLib.Error:
            pass                       # cancelled; not an error

    def _open_path(self, path: Path, password: str = ""):
        # Whatever is open now loses its window in a moment; write its place
        # before the fields it is made of are overwritten.
        self._save_now()
        path = path.expanduser().resolve()
        if not path.is_file():
            self.status.set_text(f"No such file: {path}")
            return
        doc = Doc(path, password)
        try:
            doc.load()
        except PasswordRequired:
            self.pending_path = path
            self.pw_bar.set_reveal_child(True)
            self.pw_entry.grab_focus()
            if password:
                self.status.set_text("Wrong password.")
            return
        except DocError as e:
            self.status.set_text(f"Cannot open {path.name}: {e}")
            return
        self.pw_bar.set_reveal_child(False)
        self.doc = doc
        self.gen += 1          # orphan any renders still queued for the old doc
        self.set_title(f"{doc.title or path.name} — Nyxus Reader")
        self.empty.set_visible(False)

        # ── restore this document's place ────────────────────────────
        try:
            size = path.stat().st_size
        except OSError:
            size = -1
        self._key_id = _doc_key(path, size)
        self._state = _clean_state(self._store.get(self._key_id))
        self._restoring = True
        self.rot = self._state["rot"]
        self.zoom_mode = self._state["zoom"]
        self._sync_zoom_ui()
        want_side = self._state["sidebar"]
        # A remembered page past the end of a shorter file is not a page.
        start_page = min(self._state["page"], doc.n_pages)
        self.cur_page = max(1, start_page)
        self.words = None
        self.matches, self.match_pages, self.match_i = [], {}, -1
        self._clear_selection()
        self.pix.clear()
        self.thumbs.clear()
        self.pending.clear()
        self.page_total.set_text(f"/ {doc.n_pages}")
        self._build_pages()
        self._build_sidebar()
        self.side_stack.set_visible_child_name(self._state["side_page"])
        self.sidebar.set_reveal_child(want_side)
        if want_side:
            for p in range(1, min(doc.n_pages, 240) + 1):
                self._queue_render(p, thumb=True)
        self._relayout(force=True)
        self.scroll.get_vadjustment().set_value(0)
        self.status.set_text(f"{path.name}  ·  {doc.n_pages} pages")
        self._sync_progress()
        self._refresh_bookmarks()
        # ⚠ WHY THIS IS A RETRY AND NOT AN `idle_add`. `_goto` clamps to
        # `upper - page_size`, and on the FIRST open of the session the
        # adjustment has not been allocated yet — upper is still ~0, so a
        # single idle would silently clamp every restore to page 1 and the
        # feature would look like it worked (it scrolled) while never
        # restoring anything. Wait until the stage is tall enough to hold
        # the target page, then land; give up after ~2 s at page 1.
        want_y = self.offsets[start_page - 1] if start_page <= len(self.offsets) else 0
        tries = [0]

        def land():
            if self.doc is not doc:
                self._restoring = False
                return False
            tries[0] += 1
            va = self.scroll.get_vadjustment()
            if va.get_upper() < want_y and tries[0] < 40:
                return True
            self._goto(start_page)
            self._on_scroll()
            self._restoring = False
            self._sync_mark_ui()
            # Record the open itself. Without this a document read for an
            # hour on page 1 and then closed by a crash (or a SIGTERM, or a
            # session logout — none of which run `close-request`) leaves no
            # entry at all, and `seen` never moves, so the LRU cannot tell a
            # document he reads daily from one he opened once in March.
            self._queue_save()
            return False
        GLib.timeout_add(50, land)

    def _unlock(self, *_):
        if getattr(self, "pending_path", None):
            self._open_path(self.pending_path, self.pw_entry.get_text())

    # ── page widgets + layout ────────────────────────────────────────
    def _build_pages(self):
        while (c := self.pages_box.get_first_child()) is not None:
            self.pages_box.remove(c)
        self.page_leaves = []
        self.page_areas = []
        for i in range(1, self.doc.n_pages + 1):
            leaf = PaperLeaf(self, i)
            leaf.set_current(i == self.cur_page)
            self.pages_box.append(leaf)
            self.page_leaves.append(leaf)
            self.page_areas.append(leaf.paper)

    def _viewport(self):
        w = self.scroll.get_hadjustment().get_page_size()
        h = self.scroll.get_vadjustment().get_page_size()
        return (w or self.get_width() or 1160,
                h or self.get_height() or 820)

    def _view_size(self, i):
        """Page i size in view pts (rotation applied)."""
        w, h = self.doc.sizes[i - 1]
        return (h, w) if self.rot in (90, 270) else (w, h)

    def _relayout(self, force=False):
        if not self.doc:
            return
        vw, vh = self._viewport()
        widest = max(w for w, _ in map(self._view_size,
                                       range(1, self.doc.n_pages + 1)))
        tallest = max(h for _, h in map(self._view_size,
                                        range(1, self.doc.n_pages + 1)))
        if self.zoom_mode == "width":
            s = (vw - 2 * STAGE_PAD - 2 * RAIL_PAD) / widest
        elif self.zoom_mode == "page":
            s = min((vw - 2 * STAGE_PAD - 2 * RAIL_PAD) / widest,
                    (vh - 2 * STAGE_PAD - 2 * RAIL_PAD) / tallest)
        else:
            s = float(self.zoom_mode)
        s = max(0.05, min(s, 8.0))
        if not force and abs(s - self.scale) < 1e-4:
            return
        # keep the reader anchored on the same spot through the re-layout
        va = self.scroll.get_vadjustment()
        ratio = (va.get_value() + va.get_page_size() / 2) / max(va.get_upper(), 1)

        self.scale = s
        self.gen += 1
        self.pending = {k for k in self.pending if k[0] == "t"}
        self.page_px, self.offsets = [], []
        y = STAGE_PAD
        for i in range(1, self.doc.n_pages + 1):
            w, h = self._view_size(i)
            pw, ph = max(1, round(w * s)), max(1, round(h * s))
            self.page_px.append((pw, ph))
            self.offsets.append(y)
            self.page_leaves[i - 1].set_paper_size(pw, ph)
            y += ph + 2 * RAIL_PAD + PAGE_GAP
        self.zoom_lbl.set_text(f"{round(s / (96 / 72) * 100)}%")

        def restore():
            va.set_value(max(0, ratio * va.get_upper() - va.get_page_size() / 2))
            self._on_scroll()
            return False
        GLib.idle_add(restore)

    def _dpi(self):
        sf = self.get_scale_factor() or 1
        return max(DPI_MIN, min(DPI_MAX, round(72 * self.scale * sf)))

    # ── the render worker ────────────────────────────────────────────
    def _queue_render(self, page, thumb=False):
        if thumb:
            key = ("t", page)
            if page in self.thumbs or key in self.pending:
                return
            prio = 5
        else:
            key = (page, self._dpi(), self.rot)
            if key in self.pix or key in self.pending:
                return
            prio = 0 if abs(page - self.cur_page) <= 1 else 1
        self.pending.add(key)
        self._seq += 1
        self.jobs.put((prio, self._seq, key, self.gen, self.doc))

    def _worker(self):
        while True:
            _prio, _seq, key, gen, doc = self.jobs.get()
            thumb = key[0] == "t"
            if not thumb and gen != self.gen:
                self.pending.discard(key)
                continue
            try:
                if thumb:
                    page = key[1]
                    w, _h = doc.sizes[page - 1]
                    dpi = max(DPI_MIN, round(72 * THUMB_W / w))
                    base = os.path.join(self.tmpdir, f"t{page}")
                else:
                    page, dpi, rot = key
                    base = os.path.join(self.tmpdir, f"p{page}-{dpi}-{rot}")
                png = doc.render(page, dpi, base)
                pb = GdkPixbuf.Pixbuf.new_from_file(png)
                os.unlink(png)
                if not thumb and key[2]:
                    pb = pb.rotate_simple(ROT_SIMPLE[key[2]])
                if pb is None:
                    raise DocError(f"pixbuf failed on page {page}")
                GLib.idle_add(self._render_done, key, gen, pb, doc)
            except (DocError, GLib.Error, OSError) as e:
                GLib.idle_add(self._render_failed, key, str(e))

    def _render_done(self, key, gen, pb, doc):
        self.pending.discard(key)
        if doc is not self.doc:      # a render for a file no longer open
            return False
        if key[0] == "t":
            self.thumbs[key[1]] = pb
            i = key[1] - 1
            if i < len(self.rail_leaves):
                self.rail_leaves[i].set_pixbuf(pb)
        else:
            if gen != self.gen:
                return False
            self.pix[key] = pb
            self._evict()
            self.page_areas[key[0] - 1].queue_draw()
        return False

    def _render_failed(self, key, msg):
        self.pending.discard(key)
        self.status.set_text(f"Render failed: {msg}")
        return False

    def _evict(self):
        if len(self.pix) <= 36:
            return
        for key in sorted(self.pix, key=lambda k: -abs(k[0] - self.cur_page)):
            if len(self.pix) <= 30:
                break
            if abs(key[0] - self.cur_page) > 3:
                del self.pix[key]

    # ── drawing ──────────────────────────────────────────────────────
    def _best_pixbuf(self, page):
        exact = self.pix.get((page, self._dpi(), self.rot))
        if exact:
            return exact
        for key, pb in self.pix.items():
            if key[0] == page and key[2] == self.rot:
                return pb
        return None

    def _draw_page(self, _area, cr, w, h, page):
        cr.set_source_rgb(1, 1, 1)
        cr.rectangle(0, 0, w, h)
        cr.fill()
        pb = self._best_pixbuf(page)
        if pb:
            cr.save()
            cr.scale(w / pb.get_width(), h / pb.get_height())
            Gdk.cairo_set_source_pixbuf(cr, pb, 0, 0)
            cr.get_source().set_filter(cairo.Filter.GOOD)
            cr.paint()
            cr.restore()
        else:
            cr.set_source_rgb(1, 1, 1)
            cr.rectangle(0, 0, w, h)
            cr.fill()
            _cairo_hex(cr, ICE_PEAK, 0.35)
            cr.rectangle(0, 0, w, h)
            cr.fill()
            self._queue_render(page)

        dw, dh = self.doc.sizes[page - 1]
        s = self.scale

        rects = self.match_pages.get(page)
        if rects:
            cur = (self.matches[self.match_i]
                   if 0 <= self.match_i < len(self.matches) else None)
            for r in rects:
                vx0, vy0, vx1, vy1 = rect_doc_to_view(r, self.rot, dw, dh)
                hot = cur and cur[0] == page and r in cur[1]
                _cairo_hex(cr, ICE_FOCUS if hot else ICE_HOVER,
                           0.45 if hot else 0.28)
                cr.rectangle(vx0 * s, vy0 * s, (vx1 - vx0) * s, (vy1 - vy0) * s)
                cr.fill()

        if self.sel_page == page:
            _cairo_hex(cr, ICE_FOCUS, 0.28)
            if self.sel_rects:
                for r in self.sel_rects:
                    vx0, vy0, vx1, vy1 = rect_doc_to_view(r, self.rot, dw, dh)
                    cr.rectangle(vx0 * s, vy0 * s,
                                 (vx1 - vx0) * s, (vy1 - vy0) * s)
                cr.fill()
            elif self.sel_rect_px:
                x0, y0, x1, y1 = self.sel_rect_px
                cr.rectangle(x0, y0, x1 - x0, y1 - y0)
                cr.fill()

    # ── scrolling / visibility ───────────────────────────────────────
    def _on_scroll(self, *_):
        if not self.doc or not self.offsets:
            return
        va = self.scroll.get_vadjustment()
        top, bottom = va.get_value(), va.get_value() + va.get_page_size()
        mid = (top + bottom) / 2
        i = bisect.bisect_right(self.offsets, mid)
        new_page = max(1, min(i, self.doc.n_pages))
        if new_page != self.cur_page:
            self.cur_page = new_page
            for leaf in self.page_leaves:
                leaf.set_current(leaf.page == self.cur_page)
            for leaf in self.rail_leaves:
                leaf.set_current(leaf.page == self.cur_page)
            self._sync_progress()
            self._sync_mark_ui()
            self._queue_save()
        self.page_entry.set_text(str(self.cur_page))
        first = max(1, bisect.bisect_right(self.offsets, top))
        last = min(self.doc.n_pages, bisect.bisect_right(self.offsets, bottom) + 1)
        for p in range(first, last + 1):
            self._queue_render(p)

    def _sync_progress(self) -> None:
        """RULE 4 — HOW FAR THROUGH AM I. The one value in this app that
        changes as he uses it, and it was rendered nowhere: the status bar
        said "142 pages" on page 3 and on page 140 alike.

        The bar is drawn with a CSS `linear-gradient` whose colour stop moves
        — no new widget, no Cairo, no second material — so the read portion
        is glacier and the rest is the band's own ground. It is deliberately
        NOT the load ladder: glacier -> gold -> magma means "this needs
        attention", and being near the end of a book is not a problem to be
        warned about. Progress is a POSITION, so it stays inside one hue and
        moves along the glacier ramp, which is rule 8's "along the wheel,
        never across it" applied to a single value."""
        try:
            doc = getattr(self, "doc", None)
            total = doc.n_pages if doc is not None else 0
            if not total:
                self.status.remove_css_class("has-progress")
                return
            frac = max(0.0, min(1.0, float(self.cur_page) / float(total)))
            pct = frac * 100.0
            # One provider per window, replaced in place: adding a new
            # provider per page turn would leak one per scroll event.
            css = (".reader-status.has-progress {"
                   " background-image: linear-gradient(to right,"
                   " %s 0%%, %s %.2f%%, %s %.2f%%, %s 100%%); }"
                   % (rgba_str(ICE_FOCUS, 0.30), rgba_str(ICE_FOCUS, 0.30),
                      pct, rgba_str(VOID, 0.30), pct, rgba_str(VOID, 0.30)))
            if getattr(self, "_prog_prov", None) is None:
                self._prog_prov = Gtk.CssProvider()
                Gtk.StyleContext.add_provider_for_display(
                    self.get_display(), self._prog_prov,
                    Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
            self._prog_prov.load_from_data(css.encode())
            self.status.add_css_class("has-progress")
        except Exception:
            # A progress hint is never worth failing a page turn over.
            pass

    def _goto(self, page, offset_pt: float | None = None):
        page = max(1, min(page, self.doc.n_pages))
        va = self.scroll.get_vadjustment()
        y = self.offsets[page - 1]
        if offset_pt is not None:
            y += offset_pt * self.scale - va.get_page_size() / 3
        va.set_value(max(0, min(y, va.get_upper() - va.get_page_size())))

    # ── memory: where he was, and what he marked ─────────────────────
    def _snapshot(self) -> None:
        """Live fields → `self._state`. Nothing here touches the disk."""
        self._state["page"] = int(self.cur_page)
        z = self.zoom_mode
        self._state["zoom"] = z if z in ("width", "page") else float(z)
        self._state["rot"] = int(self.rot)
        self._state["sidebar"] = bool(self.sidebar.get_reveal_child())
        name = self.side_stack.get_visible_child_name()
        if name in ("pages", "toc", "marks"):
            self._state["side_page"] = name
        self._state["seen"] = time.time()

    def _save_now(self) -> None:
        if self._save_src:
            GLib.source_remove(self._save_src)
            self._save_src = 0
        if not self.doc or not self._key_id:
            return
        self._snapshot()
        self._store[self._key_id] = dict(self._state)
        save_store(self._store)

    def _save_tick(self) -> bool:
        self._save_src = 0
        self._save_now()
        return False

    def _queue_save(self) -> None:
        """Debounced. A crash loses at most `SAVE_DEBOUNCE_MS` of reading,
        where the old behaviour lost the whole document every single time."""
        if self._restoring or not self.doc or not self._key_id:
            return
        if self._save_src:
            GLib.source_remove(self._save_src)
        self._save_src = GLib.timeout_add(SAVE_DEBOUNCE_MS, self._save_tick)

    def _on_close_request(self, *_a) -> bool:
        self._save_now()
        return False

    # ── bookmarks ────────────────────────────────────────────────────
    def _marks(self) -> list[int]:
        m = self._state.get("marks")
        return m if isinstance(m, list) else []

    def _toggle_bookmark(self, *_a) -> None:
        if not self.doc:
            self.status.set_text("Open a PDF first.")
            return
        marks = list(self._marks())
        page = int(self.cur_page)
        if page in marks:
            marks.remove(page)
            self.status.set_text(f"Bookmark removed — page {page}")
        else:
            marks.append(page)
            self.status.set_text(f"Bookmarked page {page}")
            # If the rail is already open, show him what he just did. It
            # does NOT open the rail — a keystroke that reflows the window
            # is a keystroke he stops using.
            if self.sidebar.get_reveal_child():
                self.side_stack.set_visible_child_name("marks")
        self._state["marks"] = sorted(set(marks))
        self._sync_mark_ui()
        self._refresh_bookmarks()
        self._queue_save()

    def _drop_bookmark(self, page: int) -> None:
        marks = [p for p in self._marks() if p != page]
        self._state["marks"] = marks
        self.status.set_text(f"Bookmark removed — page {page}")
        self._sync_mark_ui()
        self._refresh_bookmarks()
        self._queue_save()

    def _sync_mark_ui(self) -> None:
        """The glyph AND the page box carry the state, because the eye is at
        one or the other and never hunting for a third indicator."""
        on = bool(self.doc) and int(self.cur_page) in self._marks()
        btn = getattr(self, "mark_btn", None)
        if btn is not None:
            btn.set_label("★" if on else "☆")
            if on:
                btn.add_css_class("marked")
            else:
                btn.remove_css_class("marked")
            btn.set_tooltip_text("Remove this bookmark (Ctrl+D)" if on
                                 else "Bookmark this page (Ctrl+D)")
        if on:
            self.page_entry.add_css_class("marked")
        else:
            self.page_entry.remove_css_class("marked")
        for page, row in getattr(self, "bm_rows", {}).items():
            if page == self.cur_page:
                row.add_css_class("current")
            else:
                row.remove_css_class("current")

    def _mark_line(self, page: int) -> str:
        """First line of that page — ONLY if the text layer is already in
        memory. ⚠ This never calls pdftotext: indexing a 400-page book takes
        seconds and the bookmark list is built on the UI thread. No index
        yet means the row says `Page N` and nothing more, which is honest."""
        words = self.words
        if not words or page < 1 or page > len(words):
            return ""
        try:
            page_words = words[page - 1][0]
        except (IndexError, TypeError):
            return ""
        if not page_words:
            return ""
        top = min(w[1] for w in page_words)
        line = [w for w in page_words if w[1] - top <= 3.0]
        line.sort(key=lambda w: w[0])
        txt = " ".join(w[4] for w in line).strip()
        return txt[:60]

    def _refresh_bookmarks(self) -> None:
        box = getattr(self, "bm_box", None)
        if box is None:
            return
        while (c := box.get_first_child()) is not None:
            box.remove(c)
        self.bm_rows = {}
        marks = self._marks()
        if not marks:
            lbl = Gtk.Label(
                label=("Bookmarks land here.\nCtrl+D, or the ☆ in the bar."
                       if self.doc else "Open a PDF to bookmark pages."),
                xalign=0)
            lbl.add_css_class("bmempty")
            lbl.set_wrap(True)
            box.append(lbl)
            return
        for page in sorted(marks):
            row = Gtk.Box()
            row.add_css_class("bmrow")
            jump = Gtk.Button()
            jump.set_has_frame(False)
            jump.add_css_class("bmdel")   # flat ground; the row paints
            jump.set_hexpand(True)
            inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            num = Gtk.Label(label=f"PAGE {page}", xalign=0)
            num.add_css_class("bmpage")
            inner.append(num)
            line = self._mark_line(page)
            if line:
                sub = Gtk.Label(label=line, xalign=0)
                sub.add_css_class("bmline")
                sub.set_ellipsize(3)
                sub.set_max_width_chars(20)
                inner.append(sub)
            jump.set_child(inner)
            jump.set_tooltip_text(f"Go to page {page}")
            jump.connect("clicked", lambda _b, p=page: self._goto(p))
            row.append(jump)
            rm = Gtk.Button(label="✕")
            rm.set_has_frame(False)
            rm.add_css_class("bmdel")
            rm.set_valign(Gtk.Align.CENTER)
            rm.set_tooltip_text(f"Remove the bookmark on page {page}")
            rm.connect("clicked", lambda _b, p=page: self._drop_bookmark(p))
            row.append(rm)
            self.bm_rows[page] = row
            box.append(row)
        self._sync_mark_ui()

    # ── zoom / rotate ────────────────────────────────────────────────
    def _sync_zoom_ui(self):
        """Move `.selected` onto whichever fit button matches `zoom_mode`.

        A plain float `zoom_mode` (scroll-wheel or +/− zoom) matches
        NEITHER button, and both go quiet — a custom zoom is not "fit
        width" wearing a lie, it is its own third state.
        """
        for btn, mode in ((self.fit_width_btn, "width"),
                          (self.fit_page_btn, "page")):
            if self.zoom_mode == mode:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _set_zoom(self, mode):
        self.zoom_mode = mode
        self._sync_zoom_ui()
        self._relayout(force=True)
        self._queue_save()

    def _zoom_step(self, factor):
        self._set_zoom(max(0.05, min(self.scale * factor, 8.0)))

    def _wheel(self, ctl, _dx, dy):
        if ctl.get_current_event_state() & Gdk.ModifierType.CONTROL_MASK:
            self._zoom_step(1 / 1.15 if dy > 0 else 1.15)
            return True
        return False

    def _rotate(self, *_):
        if not self.doc:
            return
        self.rot = (self.rot + 90) % 360
        self._clear_selection()
        self._relayout(force=True)
        self._queue_save()

    def _jump_entry(self, entry):
        try:
            self._goto(int(entry.get_text()))
        except (ValueError, TypeError):
            pass

    # ── sidebar ──────────────────────────────────────────────────────
    def _toggle_sidebar(self, *_):
        show = not self.sidebar.get_reveal_child()
        self.sidebar.set_reveal_child(show)
        if show and self.doc:
            for p in range(1, min(self.doc.n_pages, 240) + 1):
                self._queue_render(p, thumb=True)
        self._queue_save()

    def _build_sidebar(self):
        for box in (self.thumb_box, self.toc_box):
            while (c := box.get_first_child()) is not None:
                box.remove(c)
        self.rail_leaves = []
        for i in range(1, self.doc.n_pages + 1):
            w, h = self.doc.sizes[i - 1]
            leaf = RailLeaf(i, w, h, self._goto)
            leaf.set_current(i == self.cur_page)
            pb = self.thumbs.get(i)
            if pb is not None:
                leaf.set_pixbuf(pb)
            self.rail_leaves.append(leaf)
            self.thumb_box.append(leaf)

        toc = self.doc.outline()
        if not toc:
            lbl = Gtk.Label(label="No table of contents.", margin_top=16)
            lbl.add_css_class("subtle")
            self.toc_box.append(lbl)
            return
        for depth, title, page in toc:
            b = Gtk.Button(label=title or "—")
            b.add_css_class("tocrow")
            child = b.get_child()
            child.set_xalign(0)
            child.set_ellipsize(3)
            b.set_margin_start(depth * 14)
            b.set_tooltip_text(f"Page {page}")
            b.connect("clicked", lambda _b, p=page: self._goto(p))
            self.toc_box.append(b)

    # ── text layer: search + selection ───────────────────────────────
    def _ensure_words(self, then):
        if self.words is not None:
            then()
            return
        if self.words_loading:
            return
        self.words_loading = True
        self.status.set_text("Indexing text…")

        def work(doc):
            try:
                pages = doc.load_words()
            except DocError as e:
                GLib.idle_add(self.status.set_text, f"No text layer: {e}")
                return
            def done():
                self.words_loading = False
                if doc is self.doc:
                    self.words = pages
                    then()
                    # The index is what turns "Page 12" into "Page 12 /
                    # first line", so the list is rebuilt the moment it
                    # lands — never before, and never by blocking for it.
                    self._refresh_bookmarks()
                return False
            GLib.idle_add(done)
        threading.Thread(target=work, args=(self.doc,), daemon=True).start()

    def _toggle_find(self, *_):
        show = not self.find_bar.get_reveal_child()
        self.find_bar.set_reveal_child(show)
        if show:
            self.find_entry.grab_focus()
        else:
            self.matches, self.match_pages, self.match_i = [], {}, -1
            self.find_count.set_text("")
            for a in self.page_areas:
                a.queue_draw()

    def _find_changed(self, _e):
        if self.doc:
            self._ensure_words(self._run_search)

    def _run_search(self):
        q = self.find_entry.get_text().strip().lower()
        old_pages = set(self.match_pages)
        self.matches, self.match_pages, self.match_i = [], {}, -1
        if q and self.words:
            for pi, (words, _dims) in enumerate(self.words, start=1):
                text = ""
                spans = []            # (start, end, word index)
                for wi, wd in enumerate(words):
                    if text:
                        text += " "
                    spans.append((len(text), len(text) + len(wd[4]), wi))
                    text += wd[4].lower()
                start = 0
                while (hit := text.find(q, start)) != -1:
                    end = hit + len(q)
                    rects = [words[wi][:4] for s, e, wi in spans
                             if s < end and e > hit]
                    if rects:
                        self.matches.append((pi, rects))
                        self.match_pages.setdefault(pi, []).extend(rects)
                    start = hit + 1
        self.find_count.set_text(
            f"{len(self.matches)} match{'es' if len(self.matches) != 1 else ''}"
            if q else "")
        for p in old_pages | set(self.match_pages):
            self.page_areas[p - 1].queue_draw()
        if self.matches:
            self._find_go(+1, from_start=True)

    def _find_go(self, d, from_start=False):
        if not self.matches:
            return
        self.match_i = 0 if from_start else (self.match_i + d) % len(self.matches)
        page, rects = self.matches[self.match_i]
        self.find_count.set_text(f"{self.match_i + 1} of {len(self.matches)}")
        dw, dh = self.doc.sizes[page - 1]
        _vx0, vy0, _vx1, _vy1 = rect_doc_to_view(rects[0], self.rot, dw, dh)
        self._goto(page, offset_pt=vy0)
        for a in self.page_areas:
            a.queue_draw()

    def _sel_begin(self, _g, x, y, page):
        self._clear_selection()
        self.sel_page = page
        self.sel_anchor = (x, y)
        self.sel_rect_px = (x, y, x, y)

    def _sel_update(self, _g, dx, dy, page):
        ax, ay = self.sel_anchor
        x, y = ax + dx, ay + dy
        self.sel_rect_px = (min(ax, x), min(ay, y), max(ax, x), max(ay, y))
        self.page_areas[page - 1].queue_draw()

    def _sel_end(self, _g, _dx, _dy, page):
        if self.words is None:
            # index now so the user's NEXT drag selects; this one is lost,
            # which beats blocking the UI on pdftotext mid-gesture
            self._ensure_words(lambda: None)
        if not self.sel_rect_px or not self.words:
            return
        x0px, y0px, x1px, y1px = self.sel_rect_px
        if (x1px - x0px) + (y1px - y0px) < 4:      # a click, not a drag
            self._clear_selection()
            return
        x0, y0, x1, y1 = (v / self.scale for v in self.sel_rect_px)
        dw, dh = self.doc.sizes[page - 1]
        r = rect_view_to_doc((x0, y0, x1, y1), self.rot, dw, dh)
        words, _dims = self.words[page - 1]
        chosen = [wd for wd in words
                  if wd[0] < r[2] and wd[2] > r[0]
                  and wd[1] < r[3] and wd[3] > r[1]]
        self.sel_rects = [wd[:4] for wd in chosen]
        parts, last_y = [], None
        for wd in chosen:
            if last_y is not None and wd[1] - last_y > (wd[3] - wd[1]) / 2:
                parts.append("\n")
            elif parts:
                parts.append(" ")
            parts.append(wd[4])
            last_y = wd[1]
        self.sel_text = "".join(parts)
        self.sel_rect_px = None
        self.page_areas[page - 1].queue_draw()
        if self.sel_text:
            self.status.set_text(
                f"{len(chosen)} words selected — Ctrl+C copies")

    def _clear_selection(self):
        old = self.sel_page
        self.sel_page, self.sel_rect_px = 0, None
        self.sel_rects, self.sel_text = [], ""
        if old and old - 1 < len(self.page_areas):
            self.page_areas[old - 1].queue_draw()

    def _copy(self):
        if self.sel_text:
            self.get_clipboard().set(self.sel_text)
            self.status.set_text("Copied.")

    # ── print / properties ───────────────────────────────────────────
    def _print(self, *_):
        if not self.doc:
            return
        op = Gtk.PrintOperation(n_pages=self.doc.n_pages, unit=Gtk.Unit.POINTS)
        op.connect("draw-page", self._draw_print_page)
        try:
            op.run(Gtk.PrintOperationAction.PRINT_DIALOG, self)
        except GLib.Error as e:
            self.status.set_text(f"Print failed: {e}")

    def _draw_print_page(self, _op, ctx, i):
        page = i + 1
        base = os.path.join(self.tmpdir, f"print{page}")
        try:
            png = self.doc.render(page, 150, base)
        except DocError:
            return
        pb = GdkPixbuf.Pixbuf.new_from_file(png)
        os.unlink(png)
        cr = ctx.get_cairo_context()
        w, h = self.doc.sizes[page - 1]
        cr.save()
        cr.scale(w / pb.get_width(), h / pb.get_height())
        Gdk.cairo_set_source_pixbuf(cr, pb, 0, 0)
        cr.paint()
        cr.restore()

    def _properties(self, *_):
        if not self.doc:
            return
        win = Gtk.Window(transient_for=self, modal=True, title="Properties",
                         default_width=460)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.set_margin_top(16)
        box.set_margin_bottom(16)
        box.set_margin_start(18)
        box.set_margin_end(18)
        name = Gtk.Label(label=self.doc.path.name, xalign=0)
        name.add_css_class("reader-wordmark")
        name.set_ellipsize(3)
        box.append(name)
        grid = Gtk.Grid(column_spacing=14, row_spacing=5, margin_top=8)
        rows = [("Pages", str(self.doc.n_pages)),
                ("Location", str(self.doc.path.parent))] + self.doc.meta
        for r, (k, v) in enumerate(rows):
            kl = Gtk.Label(label=k, xalign=1)
            kl.add_css_class("propkey")
            vl = Gtk.Label(label=v, xalign=0, selectable=True, hexpand=True)
            vl.add_css_class("propval")
            vl.set_ellipsize(2)
            vl.set_max_width_chars(44)
            grid.attach(kl, 0, r, 1, 1)
            grid.attach(vl, 1, r, 1, 1)
        box.append(grid)
        win.set_child(box)
        apply_glass(win, EXTRA_CSS)
        win.present()

    # ── keys ─────────────────────────────────────────────────────────
    def _key(self, _c, keyval, _kc, state):
        n = Gdk.keyval_name(keyval)
        ctrl = state & Gdk.ModifierType.CONTROL_MASK
        shift = state & Gdk.ModifierType.SHIFT_MASK
        if ctrl:
            if n in ("f", "F"):
                if not self.find_bar.get_reveal_child():
                    self._toggle_find()
                self.find_entry.grab_focus()
                return True
            if n in ("o", "O"):
                self._open_dialog()
                return True
            if n in ("p", "P"):
                self._print()
                return True
            if n in ("c", "C"):
                self._copy()
                return True
            if n in ("d", "D"):
                self._toggle_bookmark()
                return True
            if n in ("plus", "equal", "KP_Add"):
                self._zoom_step(1.2)
                return True
            if n in ("minus", "KP_Subtract"):
                self._zoom_step(1 / 1.2)
                return True
            if n in ("0", "KP_0"):
                self._set_zoom("width")
                return True
            if n in ("1", "KP_1"):
                self._set_zoom(96 / 72)   # 100% at typical 96dpi logical px
                return True
        if not self.doc:
            return False
        if n == "F3":
            self._find_go(-1 if shift else +1)
            return True
        if n == "F9":
            self._toggle_sidebar()
            return True
        if n == "Escape":
            if self.find_bar.get_reveal_child():
                self._toggle_find()
            elif self.sel_text:
                self._clear_selection()
            else:
                self.close()
            return True
        focus = self.get_focus()
        if isinstance(focus, (Gtk.Entry, Gtk.SearchEntry, Gtk.PasswordEntry,
                              Gtk.Text)):
            return False
        va = self.scroll.get_vadjustment()
        if n in ("Page_Down", "space"):
            va.set_value(min(va.get_value() + va.get_page_size() * 0.9,
                             va.get_upper() - va.get_page_size()))
            return True
        if n == "Page_Up":
            va.set_value(max(va.get_value() - va.get_page_size() * 0.9, 0))
            return True
        if n == "Home":
            va.set_value(0)
            return True
        if n == "End":
            va.set_value(va.get_upper() - va.get_page_size())
            return True
        if n in ("r", "R"):
            self._rotate()
            return True
        if n == "F11":
            self.unfullscreen() if self.is_fullscreen() else self.fullscreen()
            return True
        return False


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Reader",
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)

    def do_command_line(self, cl):
        args = cl.get_arguments()[1:]
        start = Path(args[0]) if args else None
        win = Reader(self, start)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="reader")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Reader", shortcuts=[
                ("Reading", [
                    Keys("Ctrl+O", "Open a PDF"),
                    Keys("F9", "Pages, contents and marks"),
                    Keys("Ctrl+D", "Bookmark this page (toggle)"),
                    Keys("Ctrl+F", "Find in the document"),
                    Keys("Ctrl+P", "Print"),
                    Keys("R", "Rotate the view"),
                    Keys("F11", "Fullscreen"),
                ]),
                ("Zoom", [
                    Keys("Ctrl++ / Ctrl+−", "Zoom in and out"),
                    Keys("Ctrl+0", "Fit width"),
                    Keys("Ctrl+1", "Actual size"),
                    Keys("Ctrl+Wheel", "Zoom with the mouse"),
                ]),
            ], comments="PDF reader. Pages, contents, bookmarks, find and print. "
                        "Remembers your place. Poppler in a worker.")
        except Exception:
            pass
        win.present()
        return 0


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
