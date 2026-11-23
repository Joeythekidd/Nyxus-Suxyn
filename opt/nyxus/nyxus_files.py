#!/usr/bin/env python3
"""
Nyxus Suxyn Files — Finder/Explorer-class file manager.

GTK4 + libadwaita. Single-window, tabs, sidebar of bookmarks + mounts,
crumb jewel (ice facets, not a path strip), grid/list view toggle, type-ahead search,
real file ops via Gio (copy, move, trash, rename, paste), MIME-aware
open via xdg-open (or a picked app via Open With, `TRK-3737`), and real
GTK4 drag-and-drop (`Gtk.DragSource` / `Gtk.DropTarget`, `TRK-3735`) —
out to other apps, in from other apps, and onto a folder row to move
(Ctrl to copy) into it. This line used to claim "drag-and-drop with the
desktop layer" while the file held zero `Gtk.DragSource` and zero
`Gtk.DropTarget` — a docstring is not a feature, and this one was
checked only by the person who wrote it.

Thumbnails for video, PDF and anything else a shipped `.thumbnailer`
handles, off the main loop and into the shared `~/.cache/thumbnails`
(`WIP-710` — and read its header before reaching for `tumbler`).

The Trash is a round trip: move in, **Put Back** to the location recorded
in the item's own trashinfo (`WIP-711`), Empty, permanent delete
(`WIP-682`), and an automatic empty on a schedule that this app SAYS and
`/usr/local/bin/nyxus-trash-tidy` ENFORCES (`WIP-712`).

Bulk rename on F2 over a multi-selection, with the preview that makes it
trustworthy and an undo that covers the whole batch (`GAP-902`).

Recent files and frequent folders sit on the same Places rail (`GAP-905`).
Files come from `Gtk.RecentManager`; folders are counted from those
parents plus visits, persisted at `~/.config/nyxus/files-frequent.json`.

Network lives on that same rail (`GAP-907`). The place opens `network:///`,
which is the gvfs root that actually enumerates on this stack (smb:/// and
nfs:/// as roots are not supported). Typed `smb://` / `nfs://` / `network:`
addresses navigate as URIs, like Trash, rather than failing `Path.exists()`.

Quick Look (`GAP-901`): Space previews the selection in-process (image,
text, PDF first page, video still, folder listing). Esc closes. loupe is
not packaged and is not exec'd. Video does not embed mpv.

Session (`GAP-909`): with no argv paths, reopen the last window's tabs
from `~/.config/nyxus/files-session.json` (HOME only, atomic replace).
`nyxus-files /some/dir` still opens that path — argv wins; the old
session is not dumped on top. Missing local paths are skipped; URIs
(`trash:///`, `network:///`, smb/nfs) are kept.

Transfer queue (`GAP-903`): paste copy/move runs on a worker thread so
the window stays alive. Jobs are queued, pausable, and cancellable. A
bar at the foot of the window shows progress.

Paste (`GAP-910`): Ctrl+V reads `x-special/gnome-copied-files` from the
Wayland clipboard — the MIME Files Ctrl+C/X now write, and the MIME the
icon-menu Copy file row already wrote. The in-app `clipboard_paths` list
is fallback only when that clipboard is empty.

Launch:
    nyxus-files [path...]    # argv wins; no args restores last session

Log:
    ~/.cache/nyxus/files.log
"""
from __future__ import annotations

import hashlib
import json
import logging
import logging.handlers
import math
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import weakref
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
# ── GALAXY chrome: the shared NYXUS look on every window ──
# Must be imported BEFORE gi.repository — nyxus_chrome installs CHROME_CSS
# through a Gtk import hook, so importing Gtk first misses it. This app
# was one of 16 that never did, which is why it rendered in stock
# Adwaita grey while the rest of the desktop was galaxy glass.
try:
    import nyxus_chrome  # noqa: F401
except Exception as _nyx_chrome_err:  # pragma: no cover - cosmetic only
    import logging as _l
    _l.getLogger("nyxus").debug("nyxus_chrome unavailable: %s", _nyx_chrome_err)
# ─────────────────────────────────────────────────────────────────────────
# GdkPixbuf for grid thumbnails. Imported at the top with the rest rather
# than lazily inside _thumbnail_for: a lazy import inside a function that
# runs once per visible file is a per-file dict lookup, and an ImportError
# should fail the app at startup where it is obvious, not silently turn
# every thumbnail back into an icon.
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import (  # noqa: E402
    Adw, Gdk, GdkPixbuf, Gio, GLib, Gtk, Pango, PangoCairo,
)
HAVE_SOURCE = True
try:
    gi.require_version("GtkSource", "5")
    from gi.repository import GtkSource  # noqa: E402
except (ValueError, ImportError):
    HAVE_SOURCE = False
    GtkSource = None  # type: ignore[assignment]

# ⚠ TRK-3826 — the breadcrumb's minimum width. Wide enough that the deepest
# single crumb this app draws (a home jewel with its icon, ~110 px) is whole
# with room to spare, and small enough that it cannot push the window's own
# minimum anywhere near the screen. It is a FLOOR, not a size: with room in
# the band the path takes its natural width and scrolls only when the path
# is genuinely longer than the toolbar.
CRUMB_FLOOR_PX = 240

GLib.set_application_name("Nyxus Files")
GLib.set_prgname("nyxus-files")

# ---------- paths / log ----------
HOME = Path(os.path.expanduser("~"))
CACHE = HOME / ".cache" / "nyxus"
CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "files.log"

log = logging.getLogger("nyxus_files")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=512_000,
                                          backupCount=3)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)

# Glacier ice chrome (owner 2026-08-20). The rungs live in theme/accent.json
# `_paint_layers.glacier` and reach this file through `nyxus_palette`. Hover
# glacier[5], focus glacier[0]. Magma is reserved for Empty Trash /
# permanent delete.
try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY, VOID, SURFACE,
        GLACIER, ELEVATED, ACCENT_FAMILIES, load_band,
        rgba_str, assert_no_forbidden, install_hud_css, app_accent,
        FONT_MONO,
    )
    # ── THE ICE RUNGS ARE THE GLACIER LADDER, NOT A SECOND COPY OF IT ──
    # TRK-3935. The literals above were transcribed out of accent.json by
    # hand, which is how a palette becomes decorative: move
    # `GLACIER_PRIMARY` and this app stays on the old ladder, silently, for
    # as long as nobody photographs the two side by side. They are the
    # degrade path for a machine with no palette module now — the one case
    # where a literal is the only thing that can be written — and
    # `nyxus_palette` is the source whenever there is one.
    ICE_FOCUS = GLACIER[0]
    ICE_NAV = GLACIER[1]
    ICE_DEEP = GLACIER[3]
    ICE_SEAM = GLACIER[4]
    ICE_HOVER = GLACIER[5]
    ICE_PEAK = GLACIER[6]
    ICE_ELEVATED = ELEVATED
    ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
    # Magma is this app's one destructive rung and it is the family itself,
    # not three numbers that happen to match it today.
    MAGMA_DEEP, MAGMA_FILL, MAGMA_HOT = ACCENT_FAMILIES["magma"]
except Exception:
    # ⚠ THE ONLY PLACE IN THIS FILE A COLOUR MAY BE TYPED, AND IT IS A
    # SKELETON, NOT A COPY OF THE PALETTE. TRK-3935. Seventeen literals used
    # to sit at module level and BE this app's real source of colour, with
    # `nyxus_palette` merely agreeing with them — which is how a palette
    # becomes decorative and thirty apps drift apart one hex at a time.
    #
    # What is left is the SEVEN rungs a window cannot be drawn without. The
    # intermediate rungs are NOT re-typed: they collapse onto the nearest
    # rung that IS here, so a machine with no palette gets a flatter window
    # — which this file already names as the right failure mode — rather
    # than a second, stale, hand-maintained ladder that looks authoritative.
    ICE_FOCUS = "#7fe8ff"     # glacier[0]
    ICE_SEAM = "#4f7fa6"      # glacier[4]
    ICE_HOVER = "#b7e6f2"     # glacier[5]
    ICE_PEAK = "#eefcff"      # glacier[6]
    VOID = "#020506"
    MAGMA_HOT = "#ff7847"     # magma[5] — the destructive rung
    GOLD = "#d8a464"          # the load ladder's middle band
    # the collapsed rungs — flatter, never a second ladder
    ICE_NAV = ICE_DEEP = ICE_SEAM
    ICE_ELEVATED = SURFACE = VOID
    ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
    MAGMA_DEEP = MAGMA_FILL = MAGMA_HOT
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = GREY_MID = ICE_HOVER
    GREY_TERTIARY = ICE_SEAM

    def load_band(pct, *, banded=True, hot=False):
        if hot or pct >= 85:
            return MAGMA_HOT, MAGMA_HOT
        if pct >= 60:
            return GOLD, GOLD
        return ICE_HOVER, ICE_PEAK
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
        # Ice, not azure: if the palette module is missing there is no accent
        # TABLE to be wrong about, and a window that opens in the system
        # colour is better than one that does not open.
        return {"family": "glacier", "deep": ICE_SEAM, "base": ICE_FOCUS,
                "glow": ICE_HOVER,
                "floor": rgba_str(ICE_SEAM, 0.18),
                "wash": rgba_str(ICE_FOCUS, 0.10),
                "edge": rgba_str(ICE_HOVER, 0.55)}

try:
    from nyxus_glass import apply_glass, widget_face
except Exception:
    def widget_face(*_a, **_kw) -> str:                     # type: ignore
        # TRK-3372. This used to be a COPY of nyxus_glass.widget_face().
        # When the canonical recipe gained the opaque floor and the GlassEdge
        # cues, the copy did not move, and this app kept rendering the old
        # two-layer face — which is exactly how the owner caught Media.
        #
        # It is not restored, and it must not be: `nyxus_glass.py` installs
        # from the same source directory to the same /opt/nyxus/ as this file
        # (ship-manifest), so it is always beside us. If it is not importable
        # the install is broken, and a silently-stale face is worse than a
        # loud failure because it looks nearly right.
        raise RuntimeError(
            "nyxus_glass is not importable, so the canonical five-layer "
            "face cannot be built. Fix the install; do not reintroduce a "
            "second copy of the recipe (TRK-3372).")
    def apply_glass(window, extra_css=""):
        prov = Gtk.CssProvider()
        prov.load_from_data(extra_css.encode())
        Gtk.StyleContext.add_provider_for_display(
            window.get_display(), prov,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
# ── THIS APP'S IDENTITY ────────────────────────────────────────────────────
# Files is AZURE. Structure and navigation: cool, recedes, and lets the
# thumbnails carry the colour instead of fighting them.
#
# ⚠ IT TOUCHES IDENTITY SURFACES ONLY — the selected row, the selected tile,
# the crumb you are standing on, and a floor wash under the toolbar. Five
# places. The material underneath (glass, seams, text ladder, hover, spacing)
# stays exactly what every other app uses, and that is what keeps these apps
# reading as siblings rather than as software from different vendors. An accent
# that fills panels is a paint job, not an identity.
#
# ⚠ AND THE SEMANTICS DO NOT MOVE. `.magma` below is still magma, in this app
# as in every other, because it means destroy-and-record everywhere. An app
# whose identity colour was magma would hide its own warnings in its own
# furniture.
# RULE 2, docs/DESIGN_DEPTH_2026-09-06.md — one pixel of light along the TOP
# inner edge, and only the top. Same rung and same alpha as Reader's and
# Viewer's LIT_TOP: three apps, one material, not three near-misses.
LIT_TOP = "rgba(237, 241, 255, 0.055)"  # widget sheen (audit 2026-09-08)

# ══ RULE 4 · SIZE IS A VALUE, SO IT CARRIES A COLOUR ═══════════════════
# docs/DESIGN_DEPTH_2026-09-06.md: "A monitor whose colours do not move with
# its numbers is a painting of a monitor." A file browser where a 4 KB note
# and a 40 GB disk image are drawn in exactly the same grey is the same
# defect: the one number on the row that varies by six orders of magnitude
# was the only thing on it with no colour at all.
#
# ⚠ THE BOUNDARIES ARE MEASURED FROM HIS OWN DISK, NOT PICKED.
# The first cut used 32 MB / 512 MB, which sounded reasonable and was
# useless: sampling 1,443 real files across his Desktop, Downloads,
# Pictures and Documents gives
#
#     median 165 KB · p75 1.19 MB · p90 2.47 MB · p97 4.21 MB · max 298 MB
#
# so a 32 MB floor would have left ~99% of everything he owns in one colour
# and the ladder would never have moved. A rule that cannot fire on the
# actual data is decoration with a justification attached — the same defect
# in kind as a gate that runs and cannot see.
#
# Calibrated to that distribution instead:
#   calm   < 1 MB     the ordinary majority (~74% of his files)
#   busy   < 32 MB    the visible minority — media, archives, a big export
#   hot    >= 32 MB   the handful actually filling the disk (<1%)
# The ladder is the build's own thesis executed literally — glacier for what
# things ARE, gold for worth-a-look, magma for what MATTERS — and it is why
# magma being reserved everywhere else is what makes it read here.
SIZE_BUSY_BYTES = 1024 * 1024
SIZE_HOT_BYTES = 32 * 1024 * 1024

# accent.json members, the same three rungs `nyxus_appkit.load_colour()`
# uses for Monitor's load bands. Named here, not retyped as literals at a
# call site.
# ⚠ AND ITS THREE COLOURS ARE THE WIDGETS' OWN LOAD LADDER, NOT A LOOKALIKE.
# TRK-3935. `SIZE_BUSY` was a literal gold hex typed here, which IS
# `LOAD_BUSY` — so this app was riding the vitals widget's gold by
# coincidence and would have stopped the first time that gold moved. A file
# size is a genuine load reading (the thing this column exists to warn
# about), so it asks `load_band()` the same question `CellMeter.qml` asks,
# at the two ends of the same 60/85 ladder.
SIZE_CALM = load_band(0)[0]     # glacier[5] -- under the busy threshold
SIZE_BUSY = load_band(70)[0]    # gold       -- 60 <= pct < 85
SIZE_HOT = load_band(92)[0]     # magma[5]   -- pct >= 85

# Recency is the other value on the row that means something and was drawn
# in one grey: a file touched in the last day is the one you are looking
# for, and a file untouched for a year is furniture.
FRESH_SECONDS = 24 * 60 * 60


def size_band(info) -> str:
    """The load class for one entry's size, or "" for a directory.

    A folder genuinely has no size in this column ("—"), and painting the
    em-dash would be colour that means nothing — which is the failure this
    whole rule exists to fix, not an instance of it."""
    try:
        if info.get_file_type() == Gio.FileType.DIRECTORY:
            return ""
        n = info.get_size() or 0
    except Exception:
        return ""
    if n >= SIZE_HOT_BYTES:
        return "sz-hot"
    if n >= SIZE_BUSY_BYTES:
        return "sz-busy"
    return "sz-calm"


ACCENT = app_accent("files")
A_DEEP = ACCENT["deep"]     # under the toolbar; present, not announced
A_BASE = ACCENT["base"]     # the thing that says which app this is
A_GLOW = ACCENT["glow"]     # the one lit edge

EXTRA_CSS = f"""
.files-wordmark {{
    font-size: 15px;
    font-weight: 600;
    letter-spacing: -0.4px;
    color: #edf1ff;
}}
/* Toolbar is the same glass as Settings / the widgets: no azure wash.
 * Ice is a 1 px seam, not a filled band. */
.files-toolbar {{
    background-color: transparent;
    background-image: none;
    border-top: 1px solid {LIT_TOP};
    border-bottom: 1px solid rgba(79, 127, 166, 0.45);
}}
/* RULE 1+2 — same defect, same fix, at the other end of the window.
 *
 * ⚠ 2026-09-07 — AND THE TWO BANDS WERE NOT THE SAME FAMILY. The toolbar
 * washes AZURE at 0.55; this band washed GLACIER at 0.028, i.e. the window's
 * two pieces of chrome were a different hue AND two orders of magnitude
 * apart in strength, which is why the bottom of the window read as
 * unfinished beside the top. They are one hue at two intensities now — the
 * toolbar is the primary band (0.55) and the status is the secondary one
 * (0.36), which is the hierarchy the owner asked for expressed in the one
 * place a window has exactly two of the same kind of thing.
 *
 * Measured against the file pane it sits under, on the seeded capture:
 *     before  band rgb(4,11,14) hue 198.0  d(band,pane) = ( 0, 3,  3)
 *     after   band rgb(3,14,22) hue 205.3  d(band,pane) = (-1, 6, 11)
 * and the toolbar stays rgb(2,21,38) either way, so the band gained a
 * reading without the two of them converging. */
.files-status {{
    background-color: transparent;
    background-image: none;
    border-top: 1px solid rgba(79, 127, 166, 0.45);
    color: {GREY_LIGHT};
    font-size: 11px;
    letter-spacing: 0.04em;
    padding: 5px 12px 6px 12px;
}}
/* The one control in the status band. It is a GHOST — no ground of its own
 * at rest, because the band it sits in is already a surface and a button
 * with its own fill down there would be a third band. It gains a ground
 * only on hover, at the accent's `wash` rung, so the affordance appears
 * when the pointer asks for it. */
.files-status-btn {{
    background: none;
    background-image: none;
    border: none;
    box-shadow: none;
    min-height: 20px;
    min-width: 24px;
    padding: 1px 7px;
    font-family: "{FONT_MONO}";
    font-size: 12px;
    font-weight: 700;
    letter-spacing: 0.02em;
    color: {GREY_TERTIARY};
}}
.files-status-btn:hover {{
    background-color: rgba(237, 241, 255, 0.06); /* finish 2026-09-08 */
    border-radius: 6px;
    color: {ICE_PEAK}; /* finish 2026-09-08 */
}}
.files-status-btn:focus {{
    border-radius: 6px;
    box-shadow: inset 0 0 0 1px {rgba_str(ICE_HOVER, 0.55)}; /* finish 2026-09-08 */
}}
.files-status-btn:disabled {{
    color: {rgba_str(GREY_TERTIARY, 0.35)};
}}
/* RULE 1 — the rail was VOID at 0.42, i.e. the window's own value made
 * slightly more transparent: a panel, a ground and the file pane beside it
 * all landing on the same number, which is the exact "one solid colour"
 * the owner named. Surface is the panel rung, so void -> surface ->
 * elevated is a real sequence in this window now.
 * RULE 2 — lit on top, seamed on its trailing edge, and nothing else. */
.places-rail {{
    background-color: #020506;
    background-image: none;
    border-top: 1px solid {LIT_TOP};
    border-right: 1px solid rgba(79, 127, 166, 0.45);
}}
/* RULE 3 — a section heading NAMES the group and gets out of the way. It
 * was {ICE_HOVER}, the brightest rung in the app, on the least important
 * text on the screen. Off the accent, onto the dim rung, exactly as
 * Reader's `.propkey` and Monitor's card titles went. */
.place-head {{
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.22em;
    color: {rgba_str(GREY_TERTIARY, 0.78)};
}}
.place-row {{
    border-radius: 10px;
    margin: 1px 6px;
    padding: 2px 4px;
}}
.places-list row:hover {{
    background-color: rgba(3, 7, 9, 0.34);
}}
/* A SELECTED PLACE IS THE SHOWCASE OF THIS APP AND IT HAD NO RIM. The
   fill and the leading bar were both azure against a rail that is itself
   azure-washed, so "which folder am I in" was carried by a three-pixel
   edge and a wash a shade off its own ground. It takes the same latched
   construction the toolbar's selected control does — the glacier[5] rim of
   `49.png`'s `ALL 732`.

   ⚠ AND THE FILL WENT DOWN, NOT UP, WHEN THE RIM ARRIVED (0.34 -> 0.16).
   A selected state is a LAYER on the material, not a poured colour: the
   widgets have no latched state at all and their hover only raises the
   SEAM's alpha. A file browser carries more selected rows than anything
   else in this build — a whole rail of them, and forty at once in the pane
   — so a saturated selection here is the loudest possible version of the
   surface-wearing-colour mistake the owner rejected today. The RIM is what
   answers "is this chosen"; the wash only has to say which object the rim
   belongs to. */
.places-list image {{
    color: #a8aecc;
}}
.places-list row:selected {{
    background-color: rgba(2, 5, 6, 0.62);
    background-image: none;
    border: 1px solid rgba(79, 127, 166, 0.45);
    box-shadow: inset 3px 0 0 #b7e6f2;
    color: #edf1ff;
}}
.places-list row:selected image {{ color: #edf1ff; }}
.places-list row:selected:hover {{
    border-color: rgba(79, 127, 166, 0.70);
}}
.files-crumb-scroll {{
    background: transparent;
    background-color: transparent;
    border: none;
    box-shadow: none;
}}
/* ⚠ TRK-3826 — the trailing pixel. Scrolled to the end of a long path, the
   last crumb's right border landed EXACTLY on the viewport boundary and was
   shaved off, so the current folder's jewel read as an open-ended tab. Six
   pixels of trailing pad inside the scroller means the end of the path is
   the end of the path, with its edge intact. */
.files-crumbs {{
    background: transparent;
    background-color: transparent;
    border: none;
    min-height: 32px;
    padding: 0 6px 0 0;
}}
.crumb {{
    background: transparent;
    background-color: transparent;
    border: none;
    box-shadow: none;
    padding: 0;
    min-height: 30px;
    color: {ICE_HOVER};
}}
.crumb:hover {{
    background: transparent;
    background-color: transparent;
    border: none;
    color: {ICE_HOVER};
}}
.crumb:focus, .crumb:focus-visible {{
    box-shadow: none;
    outline: none;
    border: none;
}}
.crumb-here {{
    color: {A_GLOW};
}}
.crumb-pip {{
    background: transparent;
}}
/* RULE 7 inverted — a text field is a RECESS, so it takes a ground one step
 * BELOW the band it sits in, a catch-shadow under its own lip instead of a
 * lit crown, and a QUIET seam. At full {ICE_SEAM} it wore the same
 * full-strength outline as every card, pill and cell in the app, which is
 * how eight kinds of object end up in one line weight and the screen reads
 * as a wireframe. Monitor's `.search-e` is the vocabulary; this is not a
 * second invention. */
.files-address, .files-filter {{
    background-color: rgba(4, 11, 14, 0.86);
    border: 1px solid rgba(237, 241, 255, 0.14);
    border-radius: 8px;
    box-shadow: none;
    color: {WHITE_OFF};
    min-height: 30px;
}}
.files-address:focus, .files-filter:focus-within {{
    border-color: #7fe8ff;
}}

/* ── THE TOOLBAR HAD NO CONTROL VOCABULARY AT ALL · TRK-3932 ───────────
 * The owner's complaint on 48.png is a band of controls "all the same
 * weight", and this toolbar is the same defect measured: ELEVEN buttons in
 * it and not one carried an app class, so every one of them fell through
 * to gtk.css's single `button` style. Navigate, create and destroy
 * rendered identically — and the view toggle had NO SELECTED STATE AT ALL,
 * so nothing on the band said which mode the pane was in. That is not a
 * missing colour, it is a missing answer to "where am I".
 *
 * Built the widgets' way (BRIEF §8.1): a state is a LAYER ON the material,
 * never a replacement for it, and hover raises the ALPHA OF THE SAME RUNG
 * rather than jumping to another hue. Every state below is glacier[5] at
 * one of four alphas — 0 / 0.08 / 0.18 / 0.26 — over the one shared
 * ground. Nothing here paints a second material. */
.files-tool {{
    background: none;
    background-image: none;
    background-color: rgba(2, 5, 6, 0.34);
    border: 1px solid #4f7fa6;
    border-radius: 8px;
    box-shadow: none;
    min-height: 30px;
    min-width: 32px;
    padding: 2px 8px;
    color: {GREY_MID};
}}
/* A Gtk.MenuButton is a `menubutton` node with a `button` INSIDE it, so a
   class on the widget frames the outer node and gtk.css keeps framing the
   inner one — two rims on one control. The inner node is cleared and the
   outer one is the control. */
menubutton.files-tool > button {{
    background: none;
    background-image: none;
    background-color: transparent;
    border: none;
    box-shadow: none;
    min-height: 26px;
    padding: 0 2px;
    color: inherit;
}}
.files-tool:hover {{
    background-color: rgba(2, 5, 6, 0.34);
    border-color: #b7e6f2;
    color: #edf1ff;
}}
.files-tool:active {{
    background-color: rgba(2, 5, 6, 0.34);
}}
.files-tool.selected, .files-tool:checked {{
    background-color: rgba(2, 5, 6, 0.34);
    border-color: #b7e6f2;
    color: #edf1ff;
}}
.files-tool.selected:hover, .files-tool:checked:hover {{
    background-color: rgba(183, 230, 242, 0.13); /* finish 2026-09-08 */
}}
/* Keyboard users get the same answer the pointer gets. */
.files-tool:focus-visible {{
    outline: 1px solid #b7e6f2; /* finish 2026-09-08 */
    outline-offset: -1px; /* finish 2026-09-08 */
}}
/* Disabled is the SAME control at a lower rung, not a different object:
   Open With sits on this band with nothing selected, and a button that
   vanishes when it cannot act is a button whose position nobody learns. */
.files-tool:disabled {{
    border-color: {rgba_str(ICE_SEAM, 0.10)};
    color: {rgba_str(GREY_TERTIARY, 0.30)};
}}
/* THREE DEPTHS IN ONE BAND — the thing `48.png` has none of. Navigating is
   the quiet default above; MAKING something wears the app's own azure, so
   the toolbar says which app this is in the place a person actually looks;
   and destroying wears magma and is the only thing on the band that does
   (`.magma`, on Empty Trash, unchanged). */
.files-tool.make {{
    color: #b7e6f2; /* finish 2026-09-08 */
    border-color: rgba(183, 230, 242, 0.45); /* finish 2026-09-08 */
}}
.files-tool.make:hover {{
    background-color: rgba(3, 7, 9, 0.34); /* finish 2026-09-08 */
    border-color: {ICE_HOVER}; /* finish 2026-09-08 */
    color: {ICE_PEAK};
}}
.nyxus-files-list row {{
    border-radius: 8px;
    margin: 1px 6px;
    padding: 4px 6px;
}}
.nyxus-files-list row:hover {{
    background-color: rgba(3, 7, 9, 0.34);
}}
/* ⚠ TRK-3937 — THE SAME RESTRAINT AS THE RAIL, FOR THE SAME REASON, AT
   FORTY TIMES THE COUNT. Ctrl+A on a full folder paints every visible row
   with this, so whatever this rule is, it is what the window LOOKS like
   half the time it is being used. The wash steps down and the leading edge
   does the work. */
.nyxus-files-list row:selected {{
    background-image: none; /* finish 2026-09-08 */
    background-color: rgba(183, 230, 242, 0.13); /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 #b7e6f2; /* finish 2026-09-08 */
}}
/* ⚠ `.file-row` now carries its own OPAQUE ground (rule 1), which sits ON
   TOP of the two rules above and would hide both of them — the exact
   cascade failure WIP-783 hit, where a correct declaration was overruled by
   what was painted over it. So hover and selection are restated on the
   object that is actually visible. State LAYERS ON: the ground and the top
   light stay, the accent arrives over them, and the identity edge moves to
   the row's own leading edge where it can still be seen. */
.nyxus-files-list row:hover .file-row {{
    background-image: linear-gradient(to bottom,
        rgba(237, 241, 255, 0.015), rgba(237, 241, 255, 0.006));
    border-top-color: {rgba_str(ICE_HOVER, 0.30)};
}}
.nyxus-files-list row:selected .file-row {{
    background-image: linear-gradient(to bottom,
        rgba(183, 230, 242, 0.13), rgba(183, 230, 242, 0.13)); /* finish 2026-09-08 */
    border-top-color: rgba(183, 230, 242, 0.45); /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 #b7e6f2; /* finish 2026-09-08 */
}}
.nyxus-files-list row:selected .file-row image {{ color: #b7e6f2; }} /* finish 2026-09-08 */
/* TRK-3735 — the row/cell a drag is currently over, IF it is a folder
   that would receive the drop. Deliberately ICE_FOCUS, not A_GLOW/A_BASE:
   that pair already means "selected" everywhere in this app, and a drop
   target is a different question ("will this take the files") that must
   not read as the answer to a different one ("is this chosen"). A dashed
   outline rather than a fill, because a fill on a folder row mid-drag is
   easy to misread as it having just been renamed or opened. */
.nyxus-files-list row.drop-target {{
    outline: 2px dashed {ICE_HOVER};
    outline-offset: -2px;
    background-color: rgba(3, 7, 9, 0.34);
}}
/* RULE 1+2 — A ROW IS AN OBJECT, NOT A TABLE LINE.
   It was a bare 36px strip on the file pane: no ground, no edge, so a
   hundred files read as one sheet with text on it and the only thing
   separating two entries was the gap between their baselines. It takes the
   ELEVATED rung with a glaze toward the pane, and a lit TOP edge only —
   never a four-sided box, which is what turns a file list into a
   spreadsheet. */
.file-row {{
    min-height: 36px;
    background-color: rgba(3, 7, 9, 0.34);
    background-image: linear-gradient(to bottom,
        rgba(237, 241, 255, 0.006), {rgba_str(VOID, 0.24)});
    border-top: 1px solid {LIT_TOP};
    border-radius: 10px;
    padding: 2px 10px;
}}
/* RULE 4 + RULE 7 — THE SIZE PILL.
   The one number on the row that varies by six orders of magnitude, and it
   was drawn in the same grey as every other. Now it is an object with its
   own ground, and its COLOUR IS ITS VALUE: glacier under 32 MB, gold under
   512 MB, magma above it. The ground is the colour at low alpha and the
   seam is the colour at higher alpha, so a hot file's pill is warm all the
   way through instead of being grey with coloured text — that is the
   difference between an element that MEANS something and one that was
   merely tinted. */
.size-pill {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 11px;
    border-radius: 8px;
    padding: 2px 9px;
    margin: 0 2px;
}}
.size-pill.sz-calm {{
    color: {SIZE_CALM};
    background-color: {rgba_str(SIZE_CALM, 0.07)};
    border: 1px solid {rgba_str(SIZE_CALM, 0.24)};
}}
.size-pill.sz-busy {{
    color: {SIZE_BUSY};
    background-color: {rgba_str(SIZE_BUSY, 0.10)};
    border: 1px solid {rgba_str(SIZE_BUSY, 0.34)};
}}
.size-pill.sz-hot {{
    color: {SIZE_HOT};
    background-color: {rgba_str(SIZE_HOT, 0.13)};
    border: 1px solid {rgba_str(SIZE_HOT, 0.44)};
    font-weight: 700;
}}
/* A folder has no size. It gets the dim rung and NO pill, because a pill
   around an em-dash is an object with nothing in it. */
.size-none {{
    color: {rgba_str(GREY_TERTIARY, 0.55)};
    font-family: "JetBrainsMono Nerd Font";
    font-size: 11px;
}}
/* RULE 3+4 — recency. Touched in the last day, it is on the readable rung;
   older than that it recedes. Same information, two weights. */
.file-mtime {{
    font-size: 11px;
    color: {rgba_str(GREY_TERTIARY, 0.60)};
}}
.file-mtime.mt-fresh {{
    color: {ICE_HOVER};
}}
/* RULE 1+2 — a grid tile was VOID at 0.28 inside an EVENLY BRIGHT
 * FOUR-SIDED {ICE_SEAM} box: the window's own value wearing a table-cell
 * outline, which is why the grid read as a spreadsheet with pictures in it.
 * It is the ELEVATED rung now — a real third ground, one step off the file
 * pane it sits on — glazed down toward that pane so the tile has a lit head
 * and a seated foot, seamed quietly, and lit on the TOP edge only. Padding
 * is unchanged on purpose: this window is sized by the natural height of its
 * children (DISCOVERED_CAP), and a depth pass must not move that. */
.file-cell {{
    background-color: rgba(3, 7, 9, 0.34);
    background-image: linear-gradient(to bottom,
        rgba(237, 241, 255, 0.007), {rgba_str(VOID, 0.26)});
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    border-top-color: {LIT_TOP};
    border-radius: 12px;
    padding: 8px 6px 6px 6px;
}}
.file-cell:hover {{
    background-color: rgba(3, 7, 9, 0.34);
    border-color: {rgba_str(ICE_HOVER, 0.55)};
    border-top-color: {rgba_str(ICE_HOVER, 0.30)};
}}
.files-grid flowboxchild:selected .file-cell {{
    border-color: rgba(183, 230, 242, 0.55); /* finish 2026-09-08 */
    background-color: rgba(183, 230, 242, 0.13); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}}
/* TRK-3735 — grid twin of `.nyxus-files-list row.drop-target` above; same
   reasoning, same ICE_FOCUS-not-A_GLOW distinction from :selected. */
.files-grid flowboxchild.drop-target .file-cell {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    box-shadow: inset 0 0 0 2px {ICE_FOCUS};
}}
/* ⚠ MAGMA GOES ON THE TYPE AND THE EDGE BEFORE IT GOES ON THE FILL.
   TRK-3937. Empty Trash is the one genuinely irreversible control in this
   app, so it is the one thing here allowed magma at all — but it wore a
   SOLID `MAGMA_FILL` at rest, which made the most saturated object in the
   window a button that is hidden on every view except one, and made a
   surface carry the colour when the rule is that surfaces stay near-black.
   At rest it is the magma EDGE and the magma TYPE over a low-alpha wash of
   the same hue; the solid fill is the ARMED state, on hover, where the
   pointer is already committed. Same rung throughout, alpha only. */
.magma {{
    background-color: {rgba_str(MAGMA_FILL, 0.16)};
    border: 1px solid {MAGMA_HOT};
    color: {MAGMA_HOT};
}}
.magma:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
.files-look-scrim {{
    background-color: {rgba_str(VOID, 0.78)};
}}
/* Was a flat SURFACE fill; now widget_face() whole — the same two-layer
   stack the desktop widgets wear. padding stays 0: the card's children own
   its inner geometry. TRK-3371. */
.files-look-card {{{widget_face(radius="16px", padding="0")}
}}
/* RULE 3 — one bright thing per card, and on this card it is the filename
 * title below, not the word above it. */
.files-look-kicker {{
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.22em;
    color: {rgba_str(GREY_TERTIARY, 0.78)};
}}
.files-look-title {{
    font-size: 16px;
    font-weight: 700;
    color: {ICE_PEAK};
}}
.files-look-hint {{
    color: {ICE_HOVER};
    font-size: 11px;
    letter-spacing: 0.04em;
}}
.files-look-open {{
    border: 1px solid {ICE_HOVER};
    border-radius: 10px;
    color: {ICE_PEAK};
    padding: 4px 14px;
}}
.files-look-open:hover {{
    background-color: rgba(3, 7, 9, 0.34);
    border-color: {ICE_HOVER};
    color: {ICE_HOVER};
}}
.files-look-open:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.files-look-close:hover {{
    background-color: rgba(3, 7, 9, 0.34);
}}
/* RULE 7 inverted — the preview well is a RECESS inside the Look card, so
 * it goes DOWN from the card's ground rather than wearing the same
 * four-sided outline the card already has. Two identical outlines nested
 * one inside the other is the single fastest way to make a panel look
 * hand-drawn. */
.files-look-stage {{
    background-color: {rgba_str(VOID, 0.62)};
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-radius: 12px;
    box-shadow: inset 0 1px 3px {rgba_str(VOID, 0.55)};
    min-height: 280px;
}}
.files-look-folder {{
    color: {ICE_PEAK};
    font-size: 13px;
}}
/* RULE 1+2 — the transfer band is a SURFACE band like every other band in
 * this window; the ICE_NAV wash stays on top of it as the cue that says
 * "something is happening here", instead of being the only thing holding
 * the band up. */
.files-xfer {{
    background-color: {SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_NAV, 0.34)}, {rgba_str(ICE_NAV, 0.14)});
    border-top: 1px solid {LIT_TOP};
    padding: 8px 12px;
}}
.files-xfer-label {{
    color: {ICE_PEAK};
}}
.files-xfer-pause:hover, .files-xfer-cancel:hover {{
    color: {ICE_HOVER};
}}
.files-xfer-pause:focus, .files-xfer-cancel:focus {{
    box-shadow: 0 0 0 2px {ICE_FOCUS};
}}
/* ── THE FIELD MUST BE VISIBLE THROUGH THE PANE · TRK-3914 ─────────────
 * The ground is DRAWN, behind the scroller, so every widget between it and
 * the eye has to stop painting its own. GTK gives a scrolledwindow, its
 * viewport, and a listbox/flowbox inside it a `@view_bg_color` fill each —
 * three opaque sheets stacked on the thing that was just built.
 *
 * ⚠ THE ROWS ARE NOT CLEARED HERE AND MUST NOT BE. `.file-row` and
 * `.file-cell` keep their opaque ELEVATED ground: they are what STANDS on
 * the field, and the field's ceiling is pinned below their luminance
 * precisely so that stays true. Clearing them would trade one flat pane
 * for a transparent list, which is the same defect wearing a texture. */
.files-pane,
.files-pane viewport,
.files-pane list,
.files-pane flowbox,
.files-pane > * {{
    background: transparent;
    background-image: none;
    background-color: transparent;
}}
/* ⚠ AN EMPTY FOLDER IS A DESIGNED SURFACE, NOT AN ABSENCE. "This folder is
 * empty." was a grey glyph and a grey line centred on nothing — and an empty
 * folder is a state a person reaches constantly, not an edge case. The
 * shared empty-state component keeps its copy and its action and gains a
 * PLINTH: the widget face, no outer glow (it sits inside the pane and the
 * pane is not a window).
 *
 * ⚠ `min-width` because `nyxus_appkit.empty_state` sets
 * `halign=Gtk.Align.CENTER` on its box IN CODE, where no CSS rule reaches
 * it — photographed in Archive as a 225 px card adrift in a 1240 px pane.
 * A floor under the width is what makes a centred object read as a
 * designed panel and not a label that grew a border. */
.files-pane .nyx-empty {{{widget_face(radius="14px", padding="34px 28px",
                                      glow=False)}
    margin: 26px 22px;
    min-width: 420px;
}}
.files-pane .nyx-empty-glyph {{
    color: {rgba_str(A_GLOW, 0.55)};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_files.py EXTRA_CSS")


# ---------- model ----------
@dataclass
class Bookmark:
    label: str
    icon: str
    path: Path


# The freedesktop file that records where a user's folders ACTUALLY are. A
# relocated Downloads (a second drive, a different name, another language) is
# recorded here and NOWHERE else; guessing at ~/Downloads is right until the
# day it is silently wrong, and then the rail points at a folder that is not
# the one the browser writes to.
USER_DIRS_FILE = Path(os.path.expanduser("~/.config/user-dirs.dirs"))

# The rail is a place to LAND, not an index. Past this many discovered folders
# it stops being scannable and starts being a second file listing.
#
# ⚠ THIS NUMBER IS THE WINDOW HEIGHT. There is no scrollbar on the rail (see
# the sidebar, and the two rulings behind that), so every row here is a row the
# window must be tall enough to show — GTK sizes a window to the natural height
# of its children. At 18 the rail was 25 rows and Files opened 1618px tall on a
# 1200px screen, with its resize grip below the display.
#
# Six keeps the rail at about fifteen rows, close to the nine it shipped with,
# so the window stays the size it was designed to be and nothing scrolls.
#
# ⚠ AND NOTHING IS HIDDEN BY THIS. Every folder in HOME is still listed in the
# file pane the moment you click Home — the rail is a place to LAND, not the
# index of what exists. Raising this is possible and costs window height; that
# is the trade, and it is the owner's to make rather than mine to assume.
DISCOVERED_CAP = 6


def _xdg_user_dirs() -> dict[str, Path]:
    """XDG key -> real path, from ~/.config/user-dirs.dirs.

    Lines look like: XDG_DOWNLOAD_DIR="$HOME/Downloads". Absent file, absent
    key and unreadable file all fall back to the caller's default, so this can
    only ever improve on the guess.
    """
    out: dict[str, Path] = {}
    try:
        text = USER_DIRS_FILE.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return out
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, val = line.partition("=")
        val = val.strip().strip('"').strip("'")
        if not val:
            continue                      # an empty value means "not set"
        val = val.replace("$HOME", str(HOME)).replace("${HOME}", str(HOME))
        try:
            out[key.strip()] = Path(val).expanduser()
        except (ValueError, OSError):
            continue
    return out


def standard_bookmarks() -> list[Bookmark]:
    """The Places rail: the known folders, then everything else he keeps.

    ⚠ THE SECOND HALF IS THE POINT. The nine standard folders are a guess at
    what a home contains, and on a working machine they are the small half:
    measured on the owner's, Documents held 3 files and Pictures 19, while
    Projects, Vault, Archive, comfy and incoming-jett — none of them standard,
    none of them reachable from this rail — held about 4.4 million files
    between them. He asked for "everything under one roof"; a rail that lists
    only Downloads and Pictures is the roof leaking.

    So every other top-level directory in HOME is offered too, discovered
    rather than hardcoded — hardcoding his folder names into a shipped build
    would put HIS home on everyone else's machine.

    ⚠ IT MUST NOT WALK. Discovery is one readdir of HOME plus one stat per
    entry, and nothing deeper: `incoming-jett` alone holds 2,055,705 files, so
    anything that counts, sizes or recurses here would hang the window on
    every open. Existence is the only question asked.
    """
    xdg = _xdg_user_dirs()

    def user_dir(key: str, fallback: str) -> Path:
        p = xdg.get(key)
        # A key pointing AT $HOME means "this folder is disabled" in the XDG
        # spec, not "the home directory is your Downloads folder".
        if p is not None and p != HOME:
            return p
        return HOME / fallback

    known = [
        ("Home", "user-home", HOME),
        ("Desktop", "user-desktop", user_dir("XDG_DESKTOP_DIR", "Desktop")),
        ("Documents", "folder-documents", user_dir("XDG_DOCUMENTS_DIR", "Documents")),
        ("Downloads", "folder-download", user_dir("XDG_DOWNLOAD_DIR", "Downloads")),
        ("Pictures", "folder-pictures", user_dir("XDG_PICTURES_DIR", "Pictures")),
        ("Music", "folder-music", user_dir("XDG_MUSIC_DIR", "Music")),
        ("Videos", "folder-videos", user_dir("XDG_VIDEOS_DIR", "Videos")),
    ]

    out: list[Bookmark] = []
    seen: set[str] = set()
    for label, icon, p in known:
        try:
            if not p.is_dir():
                continue
            # ⚠ AN EMPTY STANDARD FOLDER IS NOT OFFERED. The rail is a place to
            # LAND, and a row that opens on nothing is a row that costs window
            # height for no destination — and on a rail that does not scroll,
            # height is the whole budget. Measured on the owner's machine:
            # Music and Videos both hold zero files, so two of the nine shipped
            # rows led nowhere.
            #
            # HOME IS ALWAYS OFFERED whatever is in it: it is the way BACK, not
            # a destination, and a rail without it is a rail you can get lost
            # from. It is also seeded into `seen` here so the discovery pass
            # below cannot offer it a second time.
            if p != HOME:
                try:
                    if next(os.scandir(p), None) is None:
                        continue
                except OSError:
                    continue        # unreadable is not the same as empty, but
                                    # a row that cannot be listed is no better
            out.append(Bookmark(label, icon, p))
            seen.add(os.path.realpath(p))
        except OSError:
            continue

    # Everything else he keeps at the top of HOME, in name order. Compared by
    # REAL path so a folder already listed under its XDG name is not offered a
    # second time under its own.
    try:
        rest = []
        for entry in HOME.iterdir():
            if entry.name.startswith("."):
                continue                  # dotfiles are not places
            try:
                if not entry.is_dir():
                    continue
                real = os.path.realpath(entry)
            except OSError:
                continue
            if real in seen:
                continue
            seen.add(real)
            rest.append(entry)
        # Case-insensitive, but NOT case-folding away real folders: a home can
        # hold both `Archive` and `archive` as separate directories, and both
        # belong on the rail.
        rest.sort(key=lambda p: (p.name.lower(), p.name))
        for entry in rest[:DISCOVERED_CAP]:
            out.append(Bookmark(entry.name, "folder", entry))
    except OSError:
        pass                              # an unreadable HOME still gets the known half

    for label, icon, p in (("Trash", "user-trash", Path("trash:///")),
                           ("Root", "drive-harddisk", Path("/"))):
        out.append(Bookmark(label, icon, p))
    return out


# ⚠ THESE ARE WINDOW HEIGHT TOO, and they were the rows I did not count.
# The rail does not scroll, so EVERY row on it — places, recents and
# frequents alike — is height the window must find. Capping the places at
# six was not enough on its own: 10 recents + 6 frequents kept the rail at
# ~31 rows and Files still opened 1198px tall on a 1200px screen.
#
# So the rail's budget is SPENT rather than grown. The owner asked for his
# own folders on it; recents are reachable from the Recent view and from
# Start, and a frequent folder is by definition one he can already find.
# Places win the trade.
# ⚠ ZERO, and that HIDES the section rather than emptying it —
# `_refresh_recent_frequent` already calls set_visible(False) on both the
# header and the list when nothing is shown, so no bare 'RECENT' label is
# left behind.
#
# Owner: "shorter file app is to big still". The rail does not scroll, so
# its row count IS the window height, and these were seven rows plus two
# headers of it. They are the cheapest rows to spend: his own folders are
# what he asked the rail for, a frequent folder is by definition one he can
# already find, and recents are still reachable from Start and from the
# file pane. Raise either number and the window grows again.
RECENT_CAP = 0
FREQUENT_CAP = 0
FREQUENT_STORE = Path(os.path.expanduser("~/.config/nyxus/files-frequent.json"))
SESSION_STORE = Path(os.path.expanduser("~/.config/nyxus/files-session.json"))
SESSION_TAB_CAP = 16
SESSION_SAVE_MS = 400


def _resolved(path: Path) -> Path:
    try:
        return path.expanduser().resolve()
    except OSError:
        return path.expanduser()


def places_skip() -> set[Path]:
    """Bookmark destinations that must not reappear under Frequent."""
    skip: set[Path] = set()
    for bm in standard_bookmarks():
        if str(bm.path).startswith("trash:"):
            continue
        skip.add(_resolved(bm.path))
    return skip


# Virtual locations (GAP-907). pathlib collapses "network:///" to
# "network:" and "smb://host/share" to "smb:/host/share" — one slash
# where a URI has two or three. Handing the collapsed string to
# Gio.File.new_for_uri turns smb:/host into smb:///host (the host
# becomes a path, and smb:/// is not a supported location). Rebuild
# from the scheme, the same way Trash already rebuilds trash:/.
#
# Probe 2026-08-20 on this host: network:/// query_info succeeds
# (display name "Network") and enumerate_children returns 0.
# smb:///, nfs:///, dns-sd:///, wsdd:/// are NOT supported as roots.
VFS_HOST_SCHEMES = frozenset({
    "smb", "nfs", "sftp", "ssh", "ftp", "ftps", "ftpis",
    "dav", "davs", "afp", "dns-sd", "wsdd", "mtp", "http", "https",
})
VFS_BARE_SCHEMES = frozenset({
    "trash", "network", "recent", "computer", "archive",
})
VFS_SCHEMES = VFS_HOST_SCHEMES | VFS_BARE_SCHEMES
NETWORK_ROOT = Path("network:///")
NETWORK_ROOT_URI = "network:///"
_FOLDERISH = (
    Gio.FileType.DIRECTORY,
    Gio.FileType.MOUNTABLE,
    Gio.FileType.SHORTCUT,
)


def vfs_scheme(text: str) -> Optional[str]:
    s = (text or "").strip()
    if not s or s.startswith("/") or s.startswith("."):
        return None
    if ":" not in s:
        return None
    head = s.split(":", 1)[0].lower()
    if not head or not all(c.isalnum() or c in "+.-" for c in head):
        return None
    if head == "file":
        return None
    return head


def is_vfs_text(text: str) -> bool:
    """True when the address bar should navigate a URI, not Path.exists()."""
    s = (text or "").strip()
    sch = vfs_scheme(s)
    if sch in ("trash", "network"):
        return True
    if "://" in s:
        head = s.split("://", 1)[0].lower()
        return bool(head and head != "file"
                    and all(c.isalnum() or c in "+.-" for c in head))
    return False


def is_network_root(p: Path) -> bool:
    s = str(p)
    return vfs_scheme(s) == "network" and "/" not in s


def gfile_for(p: Path) -> Gio.File:
    """Gio.File for a local path or a collapsed VFS Path.

    Escape the name (a share called "Holiday photos" has a space, and an
    unescaped space is not a URI). Local paths go the ordinary way.
    """
    s = str(p)
    sch = vfs_scheme(s)
    if sch is None:
        return Gio.File.new_for_path(s)
    rest = s.split(":", 1)[1]
    if rest.startswith("//"):
        uri = f"{sch}:{rest}"
    elif sch in VFS_BARE_SCHEMES:
        name = rest[1:] if rest.startswith("/") else rest
        if name:
            name = GLib.Uri.escape_string(name, "/", False)
        uri = f"{sch}:///{name}"
    else:
        body = rest[1:] if rest.startswith("/") else rest
        if body:
            # Keep host separators and SMB user@host. Do not pass the
            # collapsed string to new_for_uri — that becomes smb:///host.
            body = GLib.Uri.escape_string(body, "/:@[]", False)
        uri = f"{sch}://{body}"
    return Gio.File.new_for_uri(uri)


def location_text(p: Path) -> str:
    if vfs_scheme(str(p)) is None:
        return str(p)
    try:
        return gfile_for(p).get_uri() or str(p)
    except Exception:
        return str(p)


def tab_title(p: Path) -> str:
    s = str(p)
    sch = vfs_scheme(s)
    if sch == "network" and "/" not in s:
        return "Network"
    if sch == "trash" and "/" not in s:
        return "Trash"
    name = p.name
    if name and name not in ("/", f"{sch}:"):
        return name
    try:
        bn = gfile_for(p).get_basename()
        if bn and bn != "/":
            return bn
    except Exception:
        pass
    return location_text(p)


def vfs_up(p: Path) -> Optional[Path]:
    """Parent location, or network:/// from a host-based share root.

    pathlib's parent of "network:" is ".", which is why Up must not use it.
    Gio.get_parent() of smb://host/share/ is None — climb to Network.
    """
    sch = vfs_scheme(str(p))
    if sch is None:
        parent = p.parent
        return None if parent == p else parent
    try:
        par = gfile_for(p).get_parent()
        if par is not None:
            return Path(par.get_uri())
    except Exception:
        pass
    if sch not in ("trash", "network"):
        return NETWORK_ROOT
    return None


def vfs_crumb_stops(p: Path) -> list[tuple[str, Path]]:
    stops: list[tuple[str, Path]] = []
    try:
        cur = gfile_for(p)
    except Exception:
        return [(tab_title(p), p)]
    seen: set[str] = set()
    for _ in range(16):
        try:
            uri = cur.get_uri() or ""
        except Exception:
            break
        if not uri or uri in seen:
            break
        seen.add(uri)
        if uri.rstrip("/") in ("network:", "network:/", "network://") \
                or uri == NETWORK_ROOT_URI:
            label = "Network"
        elif uri.rstrip("/") in ("trash:", "trash:/", "trash://") \
                or uri == "trash:///":
            label = "Trash"
        else:
            try:
                label = cur.get_basename() or ""
            except Exception:
                label = ""
            if not label or label == "/":
                rest = uri.split("://", 1)[-1].strip("/")
                label = rest.split("/")[-1] if rest else (cur.get_uri_scheme()
                                                         or uri)
        stops.append((label, Path(uri)))
        try:
            par = cur.get_parent()
        except Exception:
            par = None
        if par is None:
            break
        cur = par
    stops.reverse()
    if stops and vfs_scheme(str(p)) in VFS_HOST_SCHEMES:
        if stops[0][0] != "Network":
            stops.insert(0, ("Network", NETWORK_ROOT))
    return stops


_ADW_ICONS = None


def _quiet_place_image(name: str) -> Gtk.Image:
    """Places-rail mark: Adwaita symbolic, not the iced NYXUS disc.

    NYXUS-Dark's folder/home SVGs (including *-symbolic) paint a cyan
    ice face. The rail should be near-black glass with a muted glyph,
    same language as Settings.
    """
    global _ADW_ICONS
    if _ADW_ICONS is None:
        theme = Gtk.IconTheme.new()
        theme.set_theme_name("Adwaita")
        _ADW_ICONS = theme
    key = name if name.endswith("-symbolic") else f"{name}-symbolic"
    flags = Gtk.IconLookupFlags.FORCE_SYMBOLIC
    paintable = _ADW_ICONS.lookup_icon(
        key, [name, "folder-symbolic"], 18, 1,
        Gtk.TextDirection.NONE, flags)
    img = Gtk.Image.new_from_paintable(paintable)
    img.set_pixel_size(18)
    return img


def crumb_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def crumb_icon_name(label: str, dest: Path, *, here: bool = False) -> str:
    """NYXUS-Dark places/devices names. IC iced those SVGs — look them up,
    do not paint a folder in Cairo."""
    sch = vfs_scheme(str(dest))
    if sch == "trash":
        return "user-trash"
    if sch == "network" or sch in VFS_HOST_SCHEMES:
        return "folder-remote"
    try:
        dres = dest if sch else _resolved(dest)
    except Exception:
        dres = dest
    if sch is None:
        for bm in standard_bookmarks():
            if vfs_scheme(str(bm.path)):
                continue
            try:
                if _resolved(bm.path) == dres:
                    return bm.icon
            except Exception:
                if bm.path == dest:
                    return bm.icon
    by_label = {
        "home": "user-home",
        "desktop": "user-desktop",
        "documents": "folder-documents",
        "downloads": "folder-download",
        "pictures": "folder-pictures",
        "music": "folder-music",
        "videos": "folder-videos",
        "root": "drive-harddisk",
        "trash": "user-trash",
        "network": "folder-remote",
    }
    hit = by_label.get((label or "").strip().lower())
    if hit:
        return hit
    return "folder-open" if here else "folder"


_CRUMB_ICON_CACHE: dict[tuple[str, int], Optional[GdkPixbuf.Pixbuf]] = {}


def crumb_theme_pixbuf(name: str, size: int = 16) -> Optional[GdkPixbuf.Pixbuf]:
    key = (name, size)
    if key in _CRUMB_ICON_CACHE:
        return _CRUMB_ICON_CACHE[key]
    pb = None
    try:
        display = Gdk.Display.get_default()
        theme = Gtk.IconTheme.get_for_display(display)
        for candidate in (name, "folder"):
            if not theme.has_icon(candidate):
                continue
            paintable = theme.lookup_icon(
                candidate, None, size, 1,
                Gtk.TextDirection.NONE, 0)
            gfile = paintable.get_file() if paintable is not None else None
            path = gfile.get_path() if gfile is not None else None
            if path:
                pb = GdkPixbuf.Pixbuf.new_from_file_at_size(path, size, size)
                break
    except Exception:
        pb = None
    _CRUMB_ICON_CACHE[key] = pb
    return pb


def _crumb_round(cr, x: float, y: float, w: float, h: float, r: float = 8.0) -> None:
    """Same corner family as SetButton (Theme.r1 = 8). Not a cut jewel."""
    r = min(r, w * 0.5, h * 0.5)
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2.0, 0.0)
    cr.arc(x + w - r, y + h - r, r, 0.0, math.pi / 2.0)
    cr.arc(x + r, y + h - r, r, math.pi / 2.0, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3.0 * math.pi / 2.0)
    cr.close_path()


class CrumbPip(Gtk.DrawingArea):
    """Diamond setting between facets — not a › spreadsheet separator."""

    def __init__(self) -> None:
        super().__init__()
        self.set_content_width(12)
        self.set_content_height(30)
        self.set_can_target(False)
        self.set_valign(Gtk.Align.CENTER)
        self.add_css_class("crumb-pip")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        cr.set_source_rgba(*crumb_rgba(ICE_SEAM, 0.45))
        cr.set_line_width(1.0)
        cr.move_to(width / 2.0, height * 0.32)
        cr.line_to(width / 2.0, height * 0.68)
        cr.stroke()


class CrumbFacet(Gtk.Button):
    """One ice chip in the path jewel. Files' signature object."""

    def __init__(self, label: str, dest: Path, icon_name: str,
                 here: bool) -> None:
        super().__init__()
        self._label = label or "/"
        self._icon_name = icon_name
        self._here = here
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.set_valign(Gtk.Align.CENTER)
        self.add_css_class("crumb")
        if here:
            self.add_css_class("crumb-here")
        self.set_tooltip_text(str(dest))
        self.set_focus_on_click(False)
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_height(30)
        area.set_content_width(self._guess_width())
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _guess_width(self) -> int:
        return max(72, 14 + 16 + 6 + int(len(self._label) * 8.2) + 14)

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

    def _draw(self, area, cr, width: int, height: int) -> None:
        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("sans-serif")
        desc.set_weight(Pango.Weight.BOLD if self._here else Pango.Weight.SEMIBOLD)
        desc.set_size(int(12.0 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(self._label, -1)
        tw, th = layout.get_pixel_size()
        icon_sz = 16
        need = int(12 + icon_sz + 6 + tw + 14)
        if abs(need - width) > 3:
            area.set_content_width(need)
            return
        pad = 1.0
        rad = 8.0
        if self._here:
            fill, fa = VOID, 0.50
            edge, ea = ICE_HOVER, 0.72
            type_h = "#edf1ff"
        elif self._hover or self._kbd:
            fill, fa = VOID, 0.34
            edge, ea = ICE_HOVER, 0.55
            type_h = "#edf1ff"
        else:
            fill, fa = VOID, 0.34
            edge, ea = ICE_SEAM, 0.70
            type_h = "#c9d0e8"
        _crumb_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, rad)
        cr.set_source_rgba(*crumb_rgba(fill, fa))
        cr.fill()
        _crumb_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, rad)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*crumb_rgba(ICE_FOCUS if self._kbd else edge, ea))
        cr.stroke()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*crumb_rgba(ICE_PEAK, 0.22 if self._here else 0.12))
        cr.move_to(pad + rad, pad + 1.0)
        cr.line_to(width - pad - rad, pad + 1.0)
        cr.stroke()
        ix = 12.0
        iy = (height - icon_sz) / 2.0
        pb = crumb_theme_pixbuf(self._icon_name, icon_sz)
        if pb is not None:
            cr.save()
            Gdk.cairo_set_source_pixbuf(cr, pb, ix, iy)
            cr.rectangle(ix, iy, icon_sz, icon_sz)
            cr.fill()
            cr.restore()
        tx = ix + (icon_sz + 6 if pb is not None else 0)
        ty = (height - th) / 2.0
        cr.set_source_rgba(*crumb_rgba(type_h, 1.0))
        cr.move_to(tx, ty)
        PangoCairo.show_layout(cr, layout)


def _child_path_for(parent: Path, info: Gio.FileInfo) -> Path:
    """Row path for a Gio child. Prefer target-uri on mountables."""
    try:
        tu = info.get_attribute_string("standard::target-uri")
    except Exception:
        tu = None
    if tu:
        return Path(tu)
    name = info.get_name() or info.get_display_name() or ""
    return parent / name


def _path_from_recent_uri(uri: str) -> Optional[Path]:
    try:
        p = Gio.File.new_for_uri(uri).get_path()
    except Exception:
        return None
    if not p:
        return None
    return Path(p)


# GAP-910 — same MIME the icon-menu Copy file row writes (`wl-copy
# --type x-special/gnome-copied-files`). Files paste used to ignore it.
GNOME_COPIED_FILES = "x-special/gnome-copied-files"
URI_LIST_MIME = "text/uri-list"


def path_to_file_uri(path: Path) -> str:
    p = Path(path)
    try:
        p = p.resolve()
    except OSError:
        p = Path(os.path.abspath(str(p)))
    return Gio.File.new_for_path(str(p)).get_uri()


def encode_gnome_copied_files(op: str, paths: list[Path]) -> str:
    kind = "cut" if op == "cut" else "copy"
    lines = [kind]
    for p in paths:
        try:
            lines.append(path_to_file_uri(p))
        except Exception as e:
            log.debug("copied-files uri %s: %s", p, e)
    return "\n".join(lines) + "\n"


def encode_uri_list(paths: list[Path]) -> str:
    uris = []
    for p in paths:
        try:
            uris.append(path_to_file_uri(p))
        except Exception:
            continue
    return "\r\n".join(uris) + "\r\n"


def local_path_from_clipboard_item(item: str) -> Optional[Path]:
    """A local path the xfer worker can open(), or None.

    `admin://` / smb / trash URIs are not shutil sources. Missing
    locals are skipped rather than queued into a guaranteed fail.
    """
    item = (item or "").strip()
    if not item:
        return None
    if "://" in item or item.startswith("file:"):
        if not item.startswith("file:"):
            return None
        p = _path_from_recent_uri(item)
        if p is None:
            return None
        return p if os.path.lexists(p) else None
    p = Path(item)
    if not p.is_absolute():
        return None
    return p if os.path.lexists(p) else None


def parse_gnome_copied_files(payload: str) -> tuple[str, list[Path]]:
    """Parse GTK/Nautilus copied-files (`copy\\nfile://…\\n`)."""
    lines = [ln.strip() for ln in (payload or "").splitlines() if ln.strip()]
    if not lines:
        return "copy", []
    head = lines[0].lower()
    if head in ("copy", "cut"):
        op = "cut" if head == "cut" else "copy"
        rest = lines[1:]
    else:
        op = "copy"
        rest = lines
    out: list[Path] = []
    seen: set[str] = set()
    for raw in rest:
        p = local_path_from_clipboard_item(raw)
        if p is None:
            continue
        key = str(p)
        if key in seen:
            continue
        seen.add(key)
        out.append(p)
    return op, out


def parse_uri_list(payload: str) -> tuple[str, list[Path]]:
    out: list[Path] = []
    seen: set[str] = set()
    for raw in (payload or "").splitlines():
        item = raw.strip()
        if not item or item.startswith("#"):
            continue
        p = local_path_from_clipboard_item(item)
        if p is None:
            continue
        key = str(p)
        if key in seen:
            continue
        seen.add(key)
        out.append(p)
    return "copy", out


def _gio_stream_utf8(stream) -> str:
    chunks: list[bytes] = []
    try:
        while True:
            buf = stream.read_bytes(64 * 1024, None)
            if buf is None or buf.get_size() == 0:
                break
            chunks.append(bytes(buf.get_data()))
    finally:
        try:
            stream.close(None)
        except Exception:
            pass
    return b"".join(chunks).decode("utf-8", errors="replace")


def offer_copied_files(op: str, paths: list[Path]) -> None:
    """Put the selection on the Wayland clipboard. GDK first; wl-copy if not."""
    payload = encode_gnome_copied_files(op, paths)
    uri_payload = encode_uri_list(paths)
    offered = False
    try:
        display = Gdk.Display.get_default()
        if display is not None:
            cb = display.get_clipboard()
            gnome = Gdk.ContentProvider.new_for_bytes(
                GNOME_COPIED_FILES,
                GLib.Bytes.new(payload.encode("utf-8")),
            )
            uris = Gdk.ContentProvider.new_for_bytes(
                URI_LIST_MIME,
                GLib.Bytes.new(uri_payload.encode("utf-8")),
            )
            offered = bool(
                cb.set_content(Gdk.ContentProvider.new_union([gnome, uris])))
    except Exception as e:
        log.debug("gdk offer copied-files: %s", e)
        offered = False
    if offered:
        return
    try:
        subprocess.run(
            ["wl-copy", "--type", GNOME_COPIED_FILES],
            input=payload.encode("utf-8"),
            timeout=1.2,
            check=False,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError) as e:
        log.debug("wl-copy copied-files: %s", e)


def read_copied_files_wl_paste() -> Optional[tuple[str, list[Path]]]:
    """GAP-910 Copy file uses wl-copy; GDK sometimes does not see that MIME."""
    for mime in (GNOME_COPIED_FILES, URI_LIST_MIME):
        try:
            proc = subprocess.run(
                ["wl-paste", "--type", mime],
                capture_output=True, timeout=1.2,
            )
        except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
            continue
        if proc.returncode != 0 or not proc.stdout:
            continue
        text = proc.stdout.decode("utf-8", errors="replace")
        parsed = (parse_gnome_copied_files(text)
                  if mime == GNOME_COPIED_FILES
                  else parse_uri_list(text))
        if parsed[1]:
            return parsed
    return None


def clear_os_cut_clipboard() -> None:
    try:
        display = Gdk.Display.get_default()
        if display is not None:
            display.get_clipboard().set_content(None)
    except Exception:
        pass


def collect_recent_files(limit: int = RECENT_CAP) -> list[tuple[Path, str, object]]:
    """Existing local *files* from Gtk.RecentManager, most-recent first.

    Directories and missing URIs are skipped. `limit` caps how many we
    keep; pass a larger number when counting parent folders.
    """
    out: list[tuple[Path, str, object]] = []
    try:
        items = Gtk.RecentManager.get_default().get_items() or []
    except Exception as e:
        log.debug("RecentManager get_items: %s", e)
        return out
    for it in items:
        try:
            if not it.is_local() or not it.exists():
                continue
        except Exception:
            continue
        path = _path_from_recent_uri(it.get_uri())
        if path is None:
            continue
        try:
            if path.is_dir() or not path.is_file():
                continue
        except OSError:
            continue
        mime = it.get_mime_type() or ""
        if mime == "inode/directory":
            continue
        name = it.get_display_name() or path.name
        gicon = None
        try:
            gicon = it.get_gicon()
        except Exception:
            pass
        out.append((path, name, gicon))
        if len(out) >= limit:
            break
    return out


def _load_visits() -> dict[str, int]:
    try:
        raw = json.loads(FREQUENT_STORE.read_text(encoding="utf-8"))
    except Exception:
        return {}
    if not isinstance(raw, dict):
        return {}
    blob = raw.get("visits", raw)
    if not isinstance(blob, dict):
        return {}
    out: dict[str, int] = {}
    for k, v in blob.items():
        try:
            n = int(v)
        except (TypeError, ValueError):
            continue
        if n > 0 and isinstance(k, str):
            out[k] = n
    return out


def _save_visits(visits: dict[str, int]) -> None:
    try:
        FREQUENT_STORE.parent.mkdir(parents=True, exist_ok=True)
        ranked = sorted(visits.items(), key=lambda kv: (-kv[1], kv[0]))[:40]
        payload = {"visits": dict(ranked)}
        tmp = FREQUENT_STORE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(payload, indent=0) + "\n", encoding="utf-8")
        tmp.replace(FREQUENT_STORE)
    except Exception as e:
        log.debug("frequent persist: %s", e)


def session_token(path: Path) -> Optional[str]:
    """Persist a tab. Skip missing local paths; keep VFS URIs."""
    if vfs_scheme(str(path)) is not None:
        return location_text(path)
    try:
        if path.exists():
            return str(path)
    except OSError:
        return None
    return None


def path_from_token(text: str) -> Optional[Path]:
    """Reopen a saved tab. file:// unwraps; missing locals return None."""
    text = (text or "").strip()
    if not text:
        return None
    if text.startswith("file:"):
        try:
            loc = Gio.File.new_for_uri(text).get_path()
        except Exception:
            loc = None
        if not loc:
            return None
        text = loc
    if is_vfs_text(text):
        try:
            gf = Gio.File.new_for_commandline_arg(text)
            uri = gf.get_uri() or text
        except Exception:
            uri = text
        return Path(uri)
    p = Path(os.path.expanduser(text))
    try:
        if p.exists():
            return p
    except OSError:
        return None
    return None


def paths_from_cli(args: list[str]) -> list[Path]:
    """Argv paths. Existing locals and VFS URIs; skip missing locals."""
    out: list[Path] = []
    for a in args:
        p = path_from_token(a)
        if p is not None:
            out.append(p)
    return out


def _tokens_to_paths(raw) -> list[Path]:
    if not isinstance(raw, list):
        return []
    out: list[Path] = []
    for item in raw:
        if not isinstance(item, str):
            continue
        p = path_from_token(item)
        if p is None:
            continue
        out.append(p)
        if len(out) >= SESSION_TAB_CAP:
            break
    return out


def load_files_session() -> dict:
    """Last window's tabs. Missing/empty file → empty panes (caller uses HOME)."""
    empty = {"a": [], "b": [], "dual": False, "a_sel": 0, "b_sel": 0}
    try:
        raw = json.loads(SESSION_STORE.read_text(encoding="utf-8"))
    except Exception:
        return empty
    if not isinstance(raw, dict):
        return empty
    a = _tokens_to_paths(raw.get("a", raw.get("tabs", [])))
    b = _tokens_to_paths(raw.get("b", []))
    dual = bool(raw.get("dual")) and bool(b)
    try:
        a_sel = int(raw.get("a_sel", 0) or 0)
    except (TypeError, ValueError):
        a_sel = 0
    try:
        b_sel = int(raw.get("b_sel", 0) or 0)
    except (TypeError, ValueError):
        b_sel = 0
    return {"a": a, "b": b, "dual": dual, "a_sel": a_sel, "b_sel": b_sel}


def save_files_session(a: list[str], b: list[str], dual: bool,
                       a_sel: int = 0, b_sel: int = 0) -> None:
    if not a and not b:
        return
    try:
        SESSION_STORE.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "version": 1,
            "dual": bool(dual and b),
            "a": a[:SESSION_TAB_CAP],
            "b": b[:SESSION_TAB_CAP],
            "a_sel": max(0, int(a_sel)),
            "b_sel": max(0, int(b_sel)),
        }
        tmp = SESSION_STORE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(payload, indent=0) + "\n", encoding="utf-8")
        tmp.replace(SESSION_STORE)
    except Exception as e:
        log.debug("session persist: %s", e)


def frequent_folders(visits: dict[str, int],
                     recents: Optional[list[tuple[Path, str, object]]] = None,
                     limit: int = FREQUENT_CAP) -> list[Path]:
    """Folders the user actually uses, not a second recents DB.

    Score = how many recent *files* live in the folder + visit counts
    from `navigate()`. Places bookmarks are excluded.
    """
    skip = places_skip()
    scores: dict[Path, int] = {}
    if recents is None:
        recents = collect_recent_files(limit=80)
    for path, _name, _icon in recents:
        parent = path.parent
        key = _resolved(parent)
        if key in skip:
            continue
        try:
            if not parent.is_dir():
                continue
        except OSError:
            continue
        scores[key] = scores.get(key, 0) + 1
    for stored, n in visits.items():
        key = _resolved(Path(stored))
        if key in skip:
            continue
        try:
            if not key.is_dir():
                continue
        except OSError:
            continue
        scores[key] = scores.get(key, 0) + n
    ranked = sorted(scores.items(), key=lambda kv: (-kv[1], str(kv[0])))
    return [p for p, _s in ranked[:limit]]


# ---------- file row ----------
class FileRow(Gtk.Box):
    """One entry in the list view: icon + name + size + modified."""

    def __init__(self, path: Path, info: Gio.FileInfo) -> None:
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.path = path
        self.info = info
        self.add_css_class("file-row")
        self.set_margin_top(4)
        self.set_margin_bottom(4)

        gicon = info.get_icon()
        is_dir = False
        try:
            is_dir = info.get_file_type() == Gio.FileType.DIRECTORY
        except Exception:
            is_dir = path.is_dir()
        if is_dir:
            img = _quiet_place_image("folder")
            img.set_pixel_size(24)
        else:
            img = Gtk.Image()
            img.set_pixel_size(24)
            if gicon:
                img.set_from_gicon(gicon)
            else:
                img.set_from_icon_name("text-x-generic")
        self.append(img)

        name = Gtk.Label(label=info.get_display_name() or path.name)
        name.set_xalign(0)
        name.set_hexpand(True)
        name.set_ellipsize(3)
        self.append(name)

        # RULE 4 + RULE 7 — the size is a VALUE, so it carries the colour of
        # what it says, and it is an OBJECT, so it gets its own ground rather
        # than being a run of grey text. A folder keeps the plain em-dash:
        # it has no size, and colouring "—" would be decoration, which is the
        # exact thing this rule exists to remove.
        band = size_band(info)
        size = Gtk.Label(label=human_size(info))
        # Centred INSIDE the pill, not flushed to one end of it. The column
        # still aligns (width_chars holds the column), but a number pushed
        # against the right wall of its own capsule reads as text that a box
        # was drawn around afterwards — which is rule 7's whole distinction
        # between an object and something merely outlined.
        size.set_xalign(0.5)
        size.set_width_chars(8)
        if band:
            size.add_css_class("size-pill")
            size.add_css_class(band)
        else:
            size.add_css_class("size-none")
        size.set_halign(Gtk.Align.END)
        size.set_valign(Gtk.Align.CENTER)
        self.append(size)

        mtime = info.get_modification_date_time()
        mt = Gtk.Label(
            label=mtime.format("%Y-%m-%d %H:%M") if mtime else ""
        )
        mt.set_xalign(1)
        # RULE 4 again, on the other varying number in the row. A file
        # touched today is the one he is looking for; a file untouched for a
        # year is furniture. Both were the same grey.
        mt.add_css_class("file-mtime")
        try:
            if mtime is not None:
                from gi.repository import GLib as _G
                age = _G.DateTime.new_now_local().difference(mtime) / 1000000
                if 0 <= age <= FRESH_SECONDS:
                    mt.add_css_class("mt-fresh")
        except Exception:
            pass
        mt.set_width_chars(18)
        self.append(mt)


#: images bigger than this are shown as their MIME icon instead of decoded.
#: Decoding happens on the UI thread, so the cap is what keeps a folder of
#: RAW files from freezing the window rather than a quality judgement.
THUMB_MAX_BYTES = 24 * 1024 * 1024
THUMB_PX = 64


def _thumbnail_for(path: Path, info: Gio.FileInfo):
    """Return a Gdk.Texture for an image file, or None to use its icon.

    None is a normal answer, not a failure: non-images, oversized images, and
    anything that will not decode all take the icon path. The caller must not
    distinguish between them.
    """
    ctype = (info.get_content_type() or "")
    if not ctype.startswith("image/"):
        return None
    if info.get_file_type() == Gio.FileType.DIRECTORY:
        return None
    try:
        if (info.get_size() or 0) > THUMB_MAX_BYTES:
            return None
        pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(
            str(path), THUMB_PX, THUMB_PX, True)
        return Gdk.Texture.new_for_pixbuf(pb)
    except Exception:
        # Truncated download, a .png that is actually HTML, a permission
        # change between enumerate and decode — all of it lands here and all
        # of it means "draw the icon".
        return None


# ══════════════════════════════════════════════════════════════════════════
#  THUMBNAILS FOR EVERYTHING ELSE — the freedesktop thumbnailer path
#  (WIP-710, built on WIP-502's ruling)
# ══════════════════════════════════════════════════════════════════════════
#
# `_thumbnail_for` above answers None for every content type that is not
# `image/`, so a folder of videos or PDFs was a wall of identical generic
# icons — while the `nautilus` this same image ships rendered them, which
# made our own file manager look like the broken one.
#
# ⛔ THE FIX IS NOT `tumbler`, AND THAT IS A RULING, NOT AN OPINION.
#    `WIP-502` measured it: tumbler implements the D-Bus *thumbnail
#    management* spec and ships NOTHING under /usr/share/thumbnailers. It
#    serves the thunar family, and no thunar-family file manager is on this
#    image. Adding it would install a D-Bus-activated daemon that nothing
#    ever asks for a thumbnail — `udiskie` inverted.
#
# What nautilus actually does, and what this now does, is the OTHER spec:
# the **Thumbnail Managing Standard**. Every package that can render a
# preview drops a `.thumbnailer` file describing itself — an INI naming the
# MIME types it handles and the command line that turns one file into one
# PNG. The file manager reads those definitions and forks the helper. So the
# capability is already on the disk; the only thing missing was a reader.
#
# Three rules this code does not get to break:
#
#   1. NEVER BLOCK THE UI. Helpers shell out to ffmpeg and to PDF
#      rasterisers. Generation happens on a small thread pool and the finished
#      picture is delivered back through `GLib.idle_add`; the cell shows its
#      ordinary icon in the meantime and simply improves.
#   2. A MISSING OR FAILING HELPER IS SILENT. It degrades to exactly today's
#      generic icon. Never a broken-image glyph, never a toast.
#   3. WRITE WHERE THE REST OF THE DESKTOP LOOKS. The cache is
#      `~/.cache/thumbnails/normal/<md5 of the file URI>.png`, mode 0600 in a
#      0700 directory, carrying the `Thumb::URI` / `Thumb::MTime` tEXt chunks
#      the standard requires. That is not decoration: it is what makes the
#      work happen ONCE across nautilus, this app and anything else on the
#      machine, and it is what lets a stale thumbnail be recognised as stale.

#: The standard's "normal" bucket is 128×128. We ask helpers for that, cache
#: it at that size, and scale down to THUMB_PX to draw. Asking for 64 would
#: write a file the size conventions call wrong, and every other app that
#: found it would render a blurry 64px image at 128.
THUMB_CACHE_PX = 128

#: One folder is allowed to queue this many generations. A pool of 2 workers
#: already serialises the load, but an unbounded queue on a 40,000-file
#: directory is a promise to run ffmpeg 40,000 times for a view the user
#: scrolled past two seconds ago.
THUMB_QUEUE_MAX = 200

#: A helper that has not produced a PNG in this long is not going to.
THUMB_HELPER_TIMEOUT = 25

_THUMBNAILER_GROUP = "Thumbnailer Entry"


def _cache_root() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or str(HOME / ".cache")
    return Path(base) / "thumbnails"


@dataclass(frozen=True)
class Thumbnailer:
    """One `*.thumbnailer` definition, as the standard defines it."""
    source: str      # the file it was read from, for the log
    exec_line: str   # the Exec= key, still carrying its %i/%u/%o/%s tokens
    try_exec: str    # the TryExec= key, or "" if the definition omitted it


def _thumbnailer_dirs() -> list[Path]:
    """`thumbnailers/` under every XDG data directory, LOWEST PRECEDENCE
    FIRST.

    The caller overwrites as it goes, so the last writer wins — which puts
    the user's own `~/.local/share/thumbnailers` above `/usr/share`, the
    order the base directory specification defines.
    """
    dirs = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    out = [Path(d) / "thumbnailers" for d in dirs.split(":") if d.strip()]
    out.reverse()   # XDG_DATA_DIRS is highest-first; we want lowest-first
    home_data = (os.environ.get("XDG_DATA_HOME")
                 or str(HOME / ".local" / "share"))
    out.append(Path(home_data) / "thumbnailers")
    return out


_THUMBNAILERS: Optional[dict] = None


def load_thumbnailers(force: bool = False) -> dict:
    """MIME type → Thumbnailer, read from the definitions on this machine.

    Parsed with `GLib.KeyFile` rather than `configparser` because these are
    desktop-entry files: the escaping rules are the Desktop Entry
    Specification's, not Python's INI dialect's, and a `MimeType` line 1,400
    characters long with trailing semicolons is normal here.

    Cached for the life of the process. A file manager that re-read five
    definition files on every folder change would be doing it for a set that
    only changes when a package is installed.
    """
    global _THUMBNAILERS
    if _THUMBNAILERS is not None and not force:
        return _THUMBNAILERS
    table: dict = {}
    for d in _thumbnailer_dirs():
        try:
            defs = sorted(p for p in d.iterdir()
                          if p.name.endswith(".thumbnailer"))
        except OSError:
            continue
        for f in defs:
            kf = GLib.KeyFile()
            try:
                kf.load_from_file(str(f), GLib.KeyFileFlags.NONE)
                exec_line = kf.get_string(_THUMBNAILER_GROUP, "Exec")
                mimes = kf.get_string(_THUMBNAILER_GROUP, "MimeType")
            except Exception:
                # Not a thumbnailer entry, or malformed. Somebody else's
                # broken file is not our crash.
                continue
            try:
                try_exec = kf.get_string(_THUMBNAILER_GROUP, "TryExec")
            except Exception:
                try_exec = ""
            if not exec_line or not mimes:
                continue
            # A definition with no %o writes its picture nowhere we can find
            # it. Rejecting it here means the caller never forks a helper
            # whose output it could not collect.
            if "%o" not in exec_line:
                log.warning("thumbnailer %s has no %%o in Exec — ignored", f)
                continue
            t = Thumbnailer(str(f), exec_line, try_exec)
            for m in mimes.split(";"):
                m = m.strip().lower()
                if m:
                    table[m] = t
    _THUMBNAILERS = table
    log.info("thumbnailers: %d definitions cover %d MIME types",
             len({t.source for t in table.values()}), len(table))
    return table


def _resolve_helper(cmd: str) -> Optional[str]:
    """An absolute path to `cmd`, or None if this machine does not have it.

    This is the whole of rule 2. `ffmpegthumbnailer` ships on the ISO and
    `glycin` arrives with nautilus, but a lean tier may carry neither, and a
    definition left behind by a removed package is a real thing to find on a
    long-lived install.
    """
    if not cmd:
        return None
    if "/" in cmd:
        return cmd if os.access(cmd, os.X_OK) else None
    return shutil.which(cmd)


def _thumbnailer_argv(t: "Thumbnailer", src: Path, out: Path,
                      size: int) -> Optional[list]:
    """Turn one `Exec=` line into an argv, or None if it cannot be run.

    The token set is the standard's: %u the input URI, %i the input path,
    %o the output path, %s the requested pixel size. `%%` is a literal
    percent and is handled first, or a filename containing `%o` would be
    rewritten into an output path.
    """
    if t.try_exec and _resolve_helper(t.try_exec) is None:
        return None
    try:
        ok, argv = GLib.shell_parse_argv(t.exec_line)
    except Exception:
        return None
    if not ok or not argv:
        return None
    exe = _resolve_helper(argv[0])
    if exe is None:
        return None
    try:
        uri = GLib.filename_to_uri(str(src), None)
    except Exception:
        return None
    sentinel = "\x00PCT\x00"
    subs = (("%u", uri), ("%i", str(src)), ("%o", str(out)),
            ("%s", str(size)))
    built = [exe]
    for a in argv[1:]:
        a = a.replace("%%", sentinel)
        for token, value in subs:
            a = a.replace(token, value)
        built.append(a.replace(sentinel, "%"))
    return built


def _thumb_cache_path(src: Path) -> Path:
    """`~/.cache/thumbnails/normal/<md5 of the file URI>.png`.

    The digest is over the URI, not the path — that is what the standard
    says and it is what makes the file the one nautilus already looks for.
    Hashing the path instead would produce a private cache that merely
    happened to live in the shared directory.
    """
    try:
        uri = GLib.filename_to_uri(str(src), None)
    except Exception:
        uri = "file://" + str(src)
    digest = hashlib.md5(uri.encode("utf-8")).hexdigest()
    return _cache_root() / "normal" / (digest + ".png")


def _cached_pixbuf(src: Path):
    """The cached thumbnail for `src` if there is a FRESH one, else None.

    Freshness is `Thumb::MTime` — the source file's modification time as it
    was when the picture was made — read back out of the PNG's tEXt chunks.
    That is the standard's answer and it is the right one: a thumbnail is
    stale when the file it depicts has changed, and comparing the two files'
    own mtimes gets that wrong in both directions (a restored backup moves
    the source mtime backwards; touching the cache file moves it forwards).
    A definition-less fallback to the file mtimes is kept for pictures
    written by a helper that did not record the chunk.
    """
    try:
        st = os.stat(src)
    except OSError:
        return None
    cache = _thumb_cache_path(src)
    try:
        pb = GdkPixbuf.Pixbuf.new_from_file(str(cache))
    except Exception:
        return None
    recorded = None
    try:
        recorded = pb.get_option("tEXt::Thumb::MTime")
    except Exception:
        pass
    if recorded is not None:
        try:
            if int(recorded) != int(st.st_mtime):
                return None
        except (TypeError, ValueError):
            return None
    else:
        try:
            if os.stat(cache).st_mtime < st.st_mtime:
                return None
        except OSError:
            return None
    return pb


def _cached_thumbnail(src: Path):
    """A Gdk.Texture from the shared cache, or None. Main thread only."""
    pb = _cached_pixbuf(src)
    if pb is None:
        return None
    try:
        return Gdk.Texture.new_for_pixbuf(_fit(pb, THUMB_PX))
    except Exception:
        return None


def _fit(pb, px: int):
    """Scale a pixbuf down to fit `px` on its longest side, preserving
    aspect. Never scales UP: a 48×48 icon blown to 128 is worse than the
    icon, and the standard's sizes are maxima, not targets."""
    w, h = pb.get_width(), pb.get_height()
    if w <= px and h <= px:
        return pb
    if w >= h:
        nw, nh = px, max(1, round(h * px / w))
    else:
        nw, nh = max(1, round(w * px / h)), px
    try:
        return pb.scale_simple(nw, nh, GdkPixbuf.InterpType.BILINEAR)
    except Exception:
        return pb


def _generate_thumbnail(src: Path, ctype: str) -> bool:
    """Run the matching helper for `src`. WORKER THREAD — no widgets here.

    Returns True only when a fresh cache entry now exists. Every failure
    path returns False and says nothing, which is rule 2: the caller leaves
    the generic icon exactly where it already drew it.
    """
    t = load_thumbnailers().get(ctype.lower())
    if t is None:
        return False
    cache = _thumb_cache_path(src)
    try:
        cache.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    except OSError:
        return False
    # Written beside the real name and renamed into place. A half-written PNG
    # under the canonical filename is not our problem alone — nautilus and
    # every other reader of this directory would pick it up too.
    tmp = cache.with_name("%s.%d.tmp" % (cache.stem, os.getpid()))
    argv = _thumbnailer_argv(t, src, tmp, THUMB_CACHE_PX)
    if argv is None:
        return False
    try:
        rc = subprocess.run(argv, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL,
                            timeout=THUMB_HELPER_TIMEOUT)
    except Exception as e:
        log.info("thumbnailer %s failed on %s: %s", t.source, src, e)
        try:
            tmp.unlink()
        except OSError:
            pass
        return False
    if rc.returncode != 0 or not tmp.exists():
        try:
            tmp.unlink()
        except OSError:
            pass
        return False
    # Re-saved rather than renamed, so the two chunks the standard REQUIRES
    # are present whatever the helper chose to write. `ffmpegthumbnailer`
    # records them; not every helper does, and a thumbnail with no
    # Thumb::MTime can never be told apart from a stale one.
    try:
        pb = _fit(GdkPixbuf.Pixbuf.new_from_file(str(tmp)), THUMB_CACHE_PX)
        uri = GLib.filename_to_uri(str(src), None)
        mtime = str(int(os.stat(src).st_mtime))
        pb.savev(str(tmp), "png",
                 ["tEXt::Thumb::URI", "tEXt::Thumb::MTime"], [uri, mtime])
        os.chmod(tmp, 0o600)
        os.replace(tmp, cache)
        return True
    except Exception as e:
        log.info("thumbnail post-processing failed for %s: %s", src, e)
        try:
            tmp.unlink()
        except OSError:
            pass
        return False


#: Two workers. Thumbnailing is subprocess-bound, so the GIL is not the
#: limit — the disk and the CPU the helper burns are. Two keeps a folder of
#: video filling in visibly while leaving the machine usable.
_THUMB_POOL: Optional[ThreadPoolExecutor] = None


def _thumb_pool() -> ThreadPoolExecutor:
    global _THUMB_POOL
    if _THUMB_POOL is None:
        _THUMB_POOL = ThreadPoolExecutor(
            max_workers=2, thread_name_prefix="nyxus-thumb")
    return _THUMB_POOL


#: A properties dialog must not hang. Walking / or a deep NFS mount can take
#: minutes, so the walk stops at whichever of these it hits first and the
#: result is reported as an approximation rather than silently truncated.
DIR_WALK_MAX_ENTRIES = 20000


def _dir_size(root: Path) -> tuple[str, int]:
    """Recursive size of a folder, capped. Returns (formatted, item count).

    A directory's own st_size is the size of its directory entry -- typically
    4096 regardless of contents -- which is never what "how big is this folder"
    means. Symlinks are counted as links, not followed: following them
    double-counts a bind mount and loops on a cycle.
    """
    total = 0
    count = 0
    truncated = False
    for dirpath, dirnames, filenames in os.walk(root, onerror=lambda e: None):
        for fn in filenames:
            count += 1
            if count > DIR_WALK_MAX_ENTRIES:
                truncated = True
                break
            try:
                total += os.lstat(os.path.join(dirpath, fn)).st_size
            except OSError:
                pass
        if truncated:
            break
    txt = _fmt_bytes(total)
    if truncated:
        txt = "at least " + txt
    return txt, count


def _fmt_bytes(n: float) -> str:
    """Format a raw byte count. `human_size` takes a Gio.FileInfo and answers
    "—" for directories, which is right in a size COLUMN and wrong everywhere
    else — the status bar and the properties dialog both need to total real
    numbers, including a folder's recursive size."""
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024:
            return f"{n:.0f} {unit}" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} PB"


def human_size(info: Gio.FileInfo) -> str:
    if info.get_file_type() == Gio.FileType.DIRECTORY:
        return "—"
    return _fmt_bytes(info.get_size())


# ══ QUICK LOOK · GAP-901 ════════════════════════════════════════════════
#
# Space previews the selection in-process. loupe is cited by the roadmap
# and is NOT packaged — never exec it. Reader already shells to poppler's
# CLI (`pdftocairo`); this pane uses the same binary for page 1 and does
# not import nyxus_reader.py (a second PDF engine / a second app class).
# Video is a still + Open (xdg-open → mpv). Embedding an mpv widget inside
# GTK4 is the fight the first cut refuses. Text is the first N KB, read
# off the UI thread, painted in GtkSourceView when the typelib is there.
# Folders list children — Space must not no-op a directory.

LOOK_TEXT_CAP = 64 * 1024
LOOK_IMAGE_PX = 1400
LOOK_IMAGE_MAX = 40 * 1024 * 1024
LOOK_PDF_DPI = 120
LOOK_PDF_TIMEOUT = 20
LOOK_FOLDER_CAP = 48
_LOOK_TEXT_MIME = frozenset({
    "application/json", "application/xml", "application/javascript",
    "application/x-javascript", "application/typescript",
    "application/x-shellscript", "application/x-desktop",
    "application/toml", "application/x-yaml", "application/yaml",
    "application/x-python", "application/x-php", "application/sql",
    "application/xhtml+xml",
})
_LOOK_IMAGE_EXT = frozenset({
    ".png", ".jpg", ".jpeg", ".gif", ".webp", ".bmp", ".svg",
    ".tif", ".tiff", ".jxl", ".heic", ".heif", ".avif",
})
_LOOK_VIDEO_EXT = frozenset({
    ".mp4", ".mkv", ".webm", ".avi", ".mov", ".m4v", ".ogv", ".wmv", ".ts",
})
_LOOK_TEXT_EXT = frozenset({
    ".txt", ".md", ".markdown", ".py", ".pyi", ".json", ".xml", ".html",
    ".htm", ".css", ".js", ".ts", ".tsx", ".jsx", ".sh", ".bash", ".zsh",
    ".toml", ".yml", ".yaml", ".c", ".h", ".cc", ".cpp", ".hpp", ".rs",
    ".go", ".ini", ".conf", ".log", ".csv", ".rb", ".php", ".sql",
    ".desktop", ".service", ".qml", ".vue", ".lua", ".pl", ".r", ".tex",
    ".rst", ".cfg", ".env",
})


def look_local_path(path: Path) -> Optional[Path]:
    """A real filesystem path we can open(), or None for a VFS-only URI."""
    if vfs_scheme(str(path)) is None:
        return path
    try:
        p = gfile_for(path).get_path()
    except Exception:
        return None
    return Path(p) if p else None


def look_kind(path: Path, info: Gio.FileInfo) -> str:
    """folder | image | video | pdf | text | other."""
    if info.get_file_type() in _FOLDERISH:
        return "folder"
    ctype = (info.get_content_type() or "").lower()
    suf = path.suffix.lower()
    if ctype.startswith("image/") or suf in _LOOK_IMAGE_EXT:
        return "image"
    if ctype.startswith("video/") or suf in _LOOK_VIDEO_EXT:
        return "video"
    if ctype in ("application/pdf", "application/x-pdf") or suf == ".pdf":
        return "pdf"
    if (ctype.startswith("text/") or ctype in _LOOK_TEXT_MIME
            or suf in _LOOK_TEXT_EXT):
        return "text"
    try:
        if ctype and Gio.content_type_is_a(ctype, "text/plain"):
            return "text"
    except Exception:
        pass
    return "other"


def look_read_text(path: Path) -> tuple[str, str, bool]:
    """Off-thread. Returns (status, text, truncated). status: ok|binary|error."""
    try:
        with open(path, "rb") as fh:
            raw = fh.read(LOOK_TEXT_CAP + 1)
    except OSError as e:
        return ("error", str(e), False)
    truncated = len(raw) > LOOK_TEXT_CAP
    raw = raw[:LOOK_TEXT_CAP]
    sample = raw[:4096]
    if b"\x00" in sample:
        return ("binary", "", truncated)
    return ("ok", raw.decode("utf-8", errors="replace"), truncated)


def look_load_image(path: Path, size: int = 0) -> Optional[GdkPixbuf.Pixbuf]:
    """Decode an image, scaled to fit. None on failure. Worker-safe."""
    try:
        st = os.stat(path)
    except OSError:
        return None
    if st.st_size > LOOK_IMAGE_MAX:
        return None
    px = size or LOOK_IMAGE_PX
    try:
        return GdkPixbuf.Pixbuf.new_from_file_at_scale(
            str(path), px, px, True)
    except Exception:
        return None


def look_pdf_first_page(path: Path):
    """Page 1 via pdftocairo — the same poppler CLI Reader uses.

    Returns (pixbuf, None) or (None, reason). Does not import nyxus_reader.
    """
    td = tempfile.mkdtemp(prefix="nyxus-look-")
    base = os.path.join(td, "page")
    try:
        run = subprocess.run(
            ["pdftocairo", "-png", "-f", "1", "-l", "1",
             "-r", str(LOOK_PDF_DPI), "-singlefile", str(path), base],
            capture_output=True, timeout=LOOK_PDF_TIMEOUT)
        png = base + ".png"
        if run.returncode != 0 or not os.path.exists(png):
            err = (run.stderr or b"").decode("utf-8", "replace").strip()
            return (None, err or "pdftocairo could not render page 1")
        return (GdkPixbuf.Pixbuf.new_from_file(png), None)
    except FileNotFoundError:
        return (None, "pdftocairo is not on PATH")
    except subprocess.TimeoutExpired:
        return (None, "PDF preview timed out")
    except Exception as e:
        return (None, str(e))
    finally:
        shutil.rmtree(td, ignore_errors=True)


def look_still(path: Path, info: Gio.FileInfo):
    """A cached or freshly-thumbnailed pixbuf, or None. Worker-safe."""
    pb = _cached_pixbuf(path)
    if pb is not None:
        return pb
    ctype = (info.get_content_type() or "")
    try:
        if ctype and _generate_thumbnail(path, ctype):
            return _cached_pixbuf(path)
    except Exception:
        pass
    return None


def look_language(path: Path):
    if not HAVE_SOURCE or GtkSource is None:
        return None
    try:
        lm = GtkSource.LanguageManager.get_default()
        lang = lm.guess_language(path.name, None)
        if lang is None and path.suffix.lower() == ".py":
            lang = lm.get_language("python3")
        return lang
    except Exception:
        return None


# ---------- tab body (one path per tab) ----------
class FilesTab(Gtk.Box):
    """A single tab: crumb jewel + view switch + search + body."""

    def __init__(self, parent: "FilesWindow", initial_path: Path) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.parent_win = parent
        self.path: Path = initial_path
        self.history: list[Path] = [initial_path]
        self.history_idx = 0
        self.view_mode = "list"  # or "grid"
        self.filter_text = ""
        self.clipboard_paths: list[Path] = []
        self.clipboard_op: str = "copy"  # or "cut"
        self._paste_inflight = False
        # ── drag-and-drop hover state (TRK-3735) ─────────────────────────
        # Which row/cell currently wears the "you are about to drop onto a
        # folder" highlight — tracked here rather than re-derived from the
        # pointer each time, because "leave" has to clear the class off the
        # SAME widget "motion" put it on, and the pointer position at
        # "leave" time is not necessarily still over that widget.
        self._drop_hover_row = None
        self._drop_hover_cell = None
        # ── sort state (WIP-191) ────────────────────────────────────────
        # Sorting was hardcoded to "directories first, then name ascending"
        # with no way to change it. That is fine for a demo and useless the
        # first time you want the newest download or the biggest file — the
        # two questions a file manager actually gets asked.
        # Directories still lead in every mode: a folder and a file are not
        # comparable by size, and mixing them buries the folders.
        self.sort_key = "name"       # name | size | modified | type
        self.sort_desc = False
        # ── undo, for the one operation that loses data ─────────────────
        # ("trash", original_path) or ("rename", [(now_at, was), ...]),
        # most recent last. Copy and paste are additive; a real move-undo
        # needs a journal this app has nowhere to put. A single rename is
        # still deliberately absent — see `_undo`.
        self.undo_stack: list = []
        # ── thumbnail generation state (WIP-710) ────────────────────────
        # `_thumb_token` is bumped by every refresh; a queued job carries the
        # token it was queued under and its result is discarded if the view
        # has moved on. `_thumb_queued` is reset with it and caps how much
        # work one folder may ask for.
        self._thumb_token = 0
        self._thumb_queued = 0

        self._build_toolbar()
        self._build_body()
        self.refresh()

    # -- toolbar with breadcrumb + actions --
    def _build_toolbar(self) -> None:
        # ⚠ TRK-3826 — THE BAND DID NOT FIT, AND THAT IS WHY TWO CONTROLS
        # WERE CUT AT ONCE. Measured on his live 1100x780 window: eight icon
        # buttons at a 58 px minimum each (464), the crumb floor (168) and
        # the filter (140) come to 772; nine 6 px gaps and two 8 px margins
        # took it to 842, against roughly 825 px of band once the places
        # rail has its share. Seventeen pixels short — which is exactly the
        # shaved right edge on Open With at one end and the shaved crumb at
        # the other. Nothing was "losing a contest": the row was over
        # budget and GTK cut whatever was at the edges.
        #
        # The 26 px comes out of the SPACING, which is the only thing in the
        # row that is not a control: gaps 6 -> 4 (nine of them) and the
        # outer margins 8 -> 4. No button shrinks, no label ellipsises, no
        # font changes, and the band keeps every control it had.
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.add_css_class("files-toolbar")
        bar.set_margin_start(8)
        bar.set_margin_end(8)
        bar.set_margin_top(8)
        bar.set_margin_bottom(8)
        self.append(bar)

        self.btn_back = Gtk.Button.new_from_icon_name("go-previous-symbolic")
        self.btn_back.set_tooltip_text("Back (Alt+Left)")
        self.btn_back.add_css_class("files-tool")
        self.btn_back.connect("clicked", lambda *_: self.go_back())
        bar.append(self.btn_back)

        self.btn_fwd = Gtk.Button.new_from_icon_name("go-next-symbolic")
        self.btn_fwd.set_tooltip_text("Forward (Alt+Right)")
        self.btn_fwd.add_css_class("files-tool")
        self.btn_fwd.connect("clicked", lambda *_: self.go_forward())
        bar.append(self.btn_fwd)

        self.btn_up = Gtk.Button.new_from_icon_name("go-up-symbolic")
        self.btn_up.set_tooltip_text("Up (Alt+Up)")
        self.btn_up.add_css_class("files-tool")
        self.btn_up.connect("clicked", lambda *_: self.go_up())
        bar.append(self.btn_up)

        # Finder-class path: crumb jewel by default, typed address on Ctrl+L.
        # The Entry stays — every navigate/address path still writes it.
        path_slot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        path_slot.set_hexpand(True)
        bar.append(path_slot)

        crumb_scroll = Gtk.ScrolledWindow()
        crumb_scroll.add_css_class("files-crumb-scroll")
        crumb_scroll.set_hexpand(True)
        crumb_scroll.set_policy(Gtk.PolicyType.AUTOMATIC,
                                Gtk.PolicyType.NEVER)
        crumb_scroll.set_propagate_natural_height(True)
        # ⚠ TRK-3826 — WHY THE BREADCRUMB READ "Hom".
        #
        # A Gtk.ScrolledWindow reports a MINIMUM WIDTH OF ZERO. That is the
        # entire point of the widget: it can be squeezed to nothing and
        # scroll. Every other control in this toolbar has a real minimum —
        # eight icon buttons and a SearchEntry pinned at 18 characters — so
        # when the naturals do not fit the band, GTK falls back to minimums
        # and the WHOLE DEFICIT lands on the one child whose minimum is 0.
        # The path is therefore not merely the first thing to shrink, it is
        # the only thing that shrinks, and it shrinks all the way through
        # the middle of a glyph.
        #
        # ⚠ THIS IS THE SAME WIDGET AND THE SAME FAILURE MODE ALREADY ON
        # RECORD IN THIS FILE — a ScrolledWindow on the sidebar collapsed
        # that layout and was reverted. Same trap, second location. A
        # ScrolledWindow in a horizontally-contended row needs a floor or it
        # will take every pixel of the shortfall by itself.
        #
        # Two lines, and neither of them touches the label:
        #  · size_request(CRUMB_FLOOR_PX) — a real minimum, so the deficit
        #    has to be shared with the controls that caused it.
        #
        # ⚠ AND NOT `set_propagate_natural_width(True)`. That was in the
        # first version of this fix and `scripts/verify-window-size.sh`
        # caught it: it makes the ScrolledWindow report the WHOLE PATH's
        # width as its natural width, so the window's natural width becomes
        # a function of how deep the folder is — measured 1027 px at Home
        # and **1947 px** two levels down, which is wider than a laptop
        # panel and lands the resize grip off-screen. That is this file's
        # recorded scar reproduced exactly ("files opren way to big and i
        # cant change the size of it"), and the floor alone fixes the
        # clipping without it. A scroller must not size the window to its
        # content; that is what makes it a scroller.
        # The path is the one thing that tells him where he is, so it is
        # never ellipsised and never set in a smaller face. (TRK-3826)
        #
        # Measured through `Gtk.Widget.measure()` on the live toolbar:
        # the crumb slot's MINIMUM width went 0 px -> 168 px, its natural
        # is 933 px (the full path), and the WINDOW's own minimum stayed
        # 277x407 — so the floor did not cost him the ability to make the
        # window small, which is the trap this file already carries a scar
        # from ("files opren way to big and i cant change the size of it").
        crumb_scroll.set_size_request(CRUMB_FLOOR_PX, -1)
        if hasattr(crumb_scroll, "set_has_frame"):
            crumb_scroll.set_has_frame(False)
        self.crumb_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                                 spacing=8)
        self.crumb_box.add_css_class("files-crumbs")
        self.crumb_box.set_tooltip_text(
            "Click a place · Ctrl+L to type a path")
        crumb_scroll.set_child(self.crumb_box)
        path_slot.append(crumb_scroll)
        self.crumb_scroll = crumb_scroll

        self.address = Gtk.Entry()
        self.address.add_css_class("files-address")
        self.address.set_hexpand(True)
        self.address.set_text(location_text(self.path))
        self.address.connect("activate", self._on_address_activate)
        self.address.set_visible(False)
        esc = Gtk.EventControllerKey()
        esc.connect("key-pressed", self._on_address_key)
        self.address.add_controller(esc)
        path_slot.append(self.address)
        self._rebuild_crumbs()

        # search
        self.search = Gtk.SearchEntry()
        self.search.add_css_class("files-filter")
        self.search.set_placeholder_text("Filter")
        # ⚠ TRK-3826 — `set_width_chars(18)` alone sets the minimum AND the
        # natural to 18 characters, i.e. the filter box declared that it
        # would sooner clip the path than give up a single character. The
        # natural is still 18 (`max_width_chars`), so THE BOX LOOKS EXACTLY
        # THE SAME whenever there is room; the minimum now yields first,
        # which is the correct precedence — a filter you are not typing in
        # is worth less than knowing which folder you are standing in.
        # Measured through `Gtk.Widget.measure()` on the live toolbar:
        # minimum 232 px -> 140 px, natural unchanged at 232 px.
        self.search.set_width_chars(8)
        self.search.set_max_width_chars(18)
        self.search.connect("search-changed", self._on_search)
        self.search.set_margin_start(16)
        bar.append(self.search)

        # view toggle
        self.btn_view = Gtk.Button.new_from_icon_name("view-grid-symbolic")
        self.btn_view.set_tooltip_text("Toggle list/grid view")
        self.btn_view.add_css_class("files-tool")
        self.btn_view.connect("clicked", lambda *_: self._toggle_view())
        self.btn_view.set_margin_start(12)
        bar.append(self.btn_view)

        # sort menu — a Popover of plain buttons rather than a GMenu, because
        # the state here is per-TAB and GActions live on the window; wiring
        # four actions per tab through the window to mutate one tab's sort is
        # more machinery than the feature is worth.
        self.btn_sort = Gtk.MenuButton()
        self.btn_sort.set_icon_name("view-sort-descending-symbolic")
        self.btn_sort.set_tooltip_text("Sort")
        self.btn_sort.add_css_class("files-tool")
        self.btn_sort.set_popover(self._sort_popover())
        bar.append(self.btn_sort)

        # new folder
        btn_new = Gtk.Button.new_from_icon_name("folder-new-symbolic")
        btn_new.set_tooltip_text("New folder")
        btn_new.add_css_class("files-tool")
        btn_new.add_css_class("make")
        btn_new.connect("clicked", lambda *_: self._new_folder())
        bar.append(btn_new)

        # new file — TRK-3736. The owner's brief is right that this was
        # missing: New Folder existed and had no sibling, which is the kind
        # of gap you only notice by wanting the other half of it. Same
        # "keep incrementing until a name is free" rule as New Folder, on
        # purpose — two buttons that behave differently at the one moment
        # they collide (an existing name) would be a worse defect than
        # either one missing.
        btn_new_file = Gtk.Button.new_from_icon_name("document-new-symbolic")
        btn_new_file.set_tooltip_text("New file (Ctrl+Shift+N)")
        btn_new_file.add_css_class("files-tool")
        btn_new_file.add_css_class("make")
        btn_new_file.connect("clicked", lambda *_: self._new_file())
        bar.append(btn_new_file)

        # open with — TRK-3737. Everything in this app opened through
        # xdg-open's one registered default; there was no way to reach any
        # OTHER app that also claims a file's MIME type without leaving the
        # file manager. Disabled with nothing selected rather than hidden,
        # so its position on the bar does not shift under the other buttons.
        btn_open_with = Gtk.Button.new_from_icon_name(
            "document-open-symbolic")
        btn_open_with.set_tooltip_text("Open With… (Ctrl+O)")
        btn_open_with.add_css_class("files-tool")
        btn_open_with.connect("clicked", lambda *_: self._open_with_selected())
        bar.append(btn_open_with)

        # ── Empty Trash · only on the Trash view ─────────────────────────
        # Built once and hidden, rather than added and removed per folder:
        # a button that appears and disappears from a fixed position is a
        # button people learn the position of. `refresh()` decides whether
        # it is visible (this view is the Trash) and whether it is sensitive
        # (there is anything in it), so the only place that can show it is
        # the same place that knows what is on screen.
        # ── Put back · the other half of the Trash, also only on that view ─
        # WIP-711. The Trash could be filled (`Delete`), emptied (CD's
        # `WIP-682`) and one item could be undone immediately with Ctrl+Z —
        # but Ctrl+Z only ever knew about THIS SESSION's deletions. Anything
        # trashed yesterday, or by another app, could be looked at and never
        # taken back out. Put Back reads where the file came from out of its
        # own trashinfo, so age and provenance stop mattering.
        #
        # Placed BEFORE Empty Trash on purpose: the reversible action sits
        # to the left of the irreversible one, and the destructive button is
        # the one at the end of the row where a misfire is least likely.
        self.btn_restore = Gtk.Button.new_from_icon_name(
            "edit-undo-symbolic")
        self.btn_restore.set_tooltip_text(
            "Put back — return the selected items to where they were "
            "deleted from")
        self.btn_restore.set_visible(False)
        self.btn_restore.add_css_class("files-tool")
        self.btn_restore.connect("clicked", lambda *_: self._restore_selected())
        bar.append(self.btn_restore)

        self.btn_empty = Gtk.Button.new_from_icon_name("user-trash-symbolic")
        self.btn_empty.set_tooltip_text("Empty Trash — deletes everything "
                                        "in it permanently")
        self.btn_empty.add_css_class("destructive-action")
        self.btn_empty.add_css_class("magma")
        self.btn_empty.set_visible(False)
        self.btn_empty.connect("clicked", lambda *_: self._empty_trash())
        bar.append(self.btn_empty)

    def _sort_popover(self) -> Gtk.Popover:
        pop = Gtk.Popover()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        box.set_margin_top(6); box.set_margin_bottom(6)
        box.set_margin_start(6); box.set_margin_end(6)
        self._sort_buttons = {}
        for key, label in (("name", "Name"), ("size", "Size"),
                           ("modified", "Last modified"), ("type", "Type")):
            b = Gtk.CheckButton(label=label)
            if self._sort_buttons:
                b.set_group(next(iter(self._sort_buttons.values())))
            b.set_active(key == self.sort_key)
            b.connect("toggled", self._on_sort_key, key)
            self._sort_buttons[key] = b
            box.append(b)
        box.append(Gtk.Separator(orientation=Gtk.Orientation.HORIZONTAL))
        rev = Gtk.CheckButton(label="Reversed")
        rev.set_active(self.sort_desc)
        rev.connect("toggled", self._on_sort_dir)
        box.append(rev)
        pop.set_child(box)
        return pop

    def _on_sort_key(self, btn, key) -> None:
        if btn.get_active() and self.sort_key != key:
            self.sort_key = key
            self.refresh()

    def _on_sort_dir(self, btn) -> None:
        self.sort_desc = btn.get_active()
        self.refresh()

    def _build_body(self) -> None:
        scroller = Gtk.ScrolledWindow()
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.AUTOMATIC,
                            Gtk.PolicyType.AUTOMATIC)
        scroller.add_css_class("files-pane")

        # ⚠ NO DRAWN GROUND HERE. TRK-3931. This pane carried a
        # `nyxus_bench` field to drive down a retired metric; the owner's
        # ruling is that the widgets' FLAT dark ground is the theme and a
        # painted field is the defect. The pane keeps `.files-pane` — which
        # clears GTK's own `@view_bg_color` sheets so the SHARED material
        # shows through — and nothing paints over it.
        self.append(scroller)

        # one container; we swap children when toggling view mode
        self.body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        scroller.set_child(self.body)

        # ── status bar ──────────────────────────────────────────────────
        # There was none, so the window could not answer the three questions
        # every file manager is asked without opening anything: how much is in
        # here, what have I got selected, and is the disk full. All three are
        # one line, and a line that is always right is worth more than a
        # dialog you have to go and find.
        # ⚠ THE BAND IS A BOX NOW, AND THE TOOLBAR IS WHY. "Open terminal
        # here" belongs in a file manager and this one had no way to do it —
        # but the toolbar is measured OVER BUDGET (TRK-3826: nine controls
        # against roughly 825 px of band, seventeen pixels short), so a ninth
        # icon button up there would re-open the clipped-breadcrumb defect
        # that was just closed. The status band is the one horizontally
        # uncontended row in the window and it is already where "where am I,
        # what is here" is answered, so the control goes at its trailing end
        # and the toolbar keeps every pixel it has.
        statusbar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        statusbar.add_css_class("files-status")
        self.status = Gtk.Label(xalign=0)
        self.status.add_css_class("dim-label")
        self.status.set_hexpand(True)
        self.status.set_ellipsize(3)
        statusbar.append(self.status)

        # ⚠ A TEXT GLYPH, NOT AN ICON NAME, AND THE CAPTURE IS WHY.
        # The first cut used `utilities-terminal-symbolic`. `has_icon()`
        # returns True for it and it resolves to a real 539-byte SVG in this
        # build's own theme -- and it PAINTS A SOLID BLACK BLOCK. Rendered
        # side by side at 32 px (docs/proof/files-terminal-0907/
        # icon-render-probe.png), NYXUS-Dark's stroke-only symbolic SVGs come
        # out as blocks and blobs because GTK uses a symbolic icon as an
        # alpha MASK: `utilities-terminal-symbolic` is a block,
        # `view-refresh-symbolic` a blob, `preferences-system-symbolic` a
        # dot, and `list-add-symbolic` draws NOTHING AT ALL. That last one is
        # the + button in Backup's header today.
        #
        # That is an icon-theme defect and it is filed rather than fixed here
        # (TRK row; the theme and its generator are not this lane's files).
        # What this file can do is not depend on it: `>_` is the terminal's
        # own universal sign, it is one glyph in the mono face the status
        # band already uses, and no icon theme can make it disappear.
        self.btn_term = Gtk.Button(label=">_")
        self.btn_term.add_css_class("files-status-btn")
        self.btn_term.set_has_frame(False)
        self.btn_term.set_valign(Gtk.Align.CENTER)
        self.btn_term.set_tooltip_text(
            "Open a terminal in this folder (Ctrl+Alt+T)")
        self.btn_term.connect("clicked", lambda *_: self._open_terminal_here())
        statusbar.append(self.btn_term)
        self.append(statusbar)

        # keyboard nav at tab level
        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)
        look_keys = Gtk.EventControllerKey()
        look_keys.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        look_keys.connect("key-pressed", self._on_look_shortcut)
        self.add_controller(look_keys)

    # -- navigation --
    def navigate(self, new_path: Path, push_history: bool = True) -> None:
        self.path = new_path
        if push_history:
            # truncate forward history if user navigated mid-history
            self.history = self.history[: self.history_idx + 1]
            self.history.append(new_path)
            self.history_idx = len(self.history) - 1
        self.address.set_text(location_text(new_path))
        self._rebuild_crumbs()
        self._show_crumbs()
        self.parent_win.tab_view.get_page(self).set_title(tab_title(new_path))
        self.refresh()
        if push_history:
            try:
                self.parent_win.note_folder_visit(new_path)
            except Exception:
                pass
        try:
            self.parent_win._queue_session_save()
        except Exception:
            pass

    def go_back(self) -> None:
        if self.history_idx > 0:
            self.history_idx -= 1
            self.navigate(self.history[self.history_idx], push_history=False)

    def go_forward(self) -> None:
        if self.history_idx < len(self.history) - 1:
            self.history_idx += 1
            self.navigate(self.history[self.history_idx], push_history=False)

    def go_up(self) -> None:
        parent = vfs_up(self.path)
        if parent is not None:
            self.navigate(parent)

    def _on_address_activate(self, entry: Gtk.Entry) -> None:
        text = entry.get_text().strip()
        if is_vfs_text(text):
            try:
                gf = Gio.File.new_for_commandline_arg(text)
                uri = gf.get_uri() or text
            except Exception:
                uri = text
            self.navigate(Path(uri))
            return
        target = Path(os.path.expanduser(text))
        if target.exists():
            self.navigate(target)
        else:
            self._toast(f"Path not found: {text}")
            entry.set_text(location_text(self.path))
            self._show_crumbs()

    def _on_address_key(self, _ctrl, keyval, _keycode, _state) -> bool:
        if keyval == Gdk.KEY_Escape:
            self.address.set_text(location_text(self.path))
            self._show_crumbs()
            return True
        return False

    def _show_address(self) -> None:
        self.crumb_scroll.set_visible(False)
        self.address.set_visible(True)
        self.address.grab_focus()
        self.address.select_region(0, -1)

    def _show_crumbs(self) -> None:
        self.address.set_visible(False)
        self.crumb_scroll.set_visible(True)

    def _crumb_stops(self) -> list[tuple[str, Path]]:
        if vfs_scheme(str(self.path)) is not None:
            return vfs_crumb_stops(self.path)
        cur = self.path
        try:
            cur = cur.expanduser()
        except Exception:
            pass
        stops: list[tuple[str, Path]] = []
        while True:
            name = cur.name or "/"
            if cur == HOME:
                name = "Home"
            elif str(cur) == "/":
                name = "Root"
            stops.append((name, cur))
            parent = cur.parent
            if parent == cur:
                break
            cur = parent
        stops.reverse()
        if any(p == HOME for _, p in stops):
            i = next(i for i, (_, p) in enumerate(stops) if p == HOME)
            stops = stops[i:]
        return stops

    def _rebuild_crumbs(self) -> None:
        child = self.crumb_box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.crumb_box.remove(child)
            child = nxt
        stops = self._crumb_stops()
        last = len(stops) - 1
        for i, (label, dest) in enumerate(stops):
            if i:
                self.crumb_box.append(CrumbPip())
            here = i == last
            btn = CrumbFacet(
                label, dest, crumb_icon_name(label, dest, here=here), here)
            btn.connect("clicked", lambda *_a, p=dest: self.navigate(p))
            self.crumb_box.append(btn)
        # ⚠ TRK-3826 — SHOW THE END OF THE PATH, NOT THE START.
        #
        # The crumb rail is a ScrolledWindow, so a path longer than the
        # toolbar scrolls rather than truncating — correct. But it sat at
        # offset 0, which shows `Home > Doc…` and hides the one crumb that
        # answers the question the breadcrumb exists to answer: WHICH FOLDER
        # AM I STANDING IN. Standing three levels deep, the visible part of
        # the path was identical for every folder in the tree.
        #
        # Scrolled to the end, the current folder is always the crumb you
        # can see and the ancestors are what scroll away — which is the
        # right precedence and also how every other file manager does it.
        # Deferred to idle because `upper` is not known until the crumbs
        # have been laid out; reading it in this function gives 0 every time.
        def _crumb_to_end() -> bool:
            adj = self.crumb_scroll.get_hadjustment()
            adj.set_value(max(0.0, adj.get_upper() - adj.get_page_size()))
            return False
        GLib.idle_add(_crumb_to_end)

    # -- search --
    def _on_search(self, entry: Gtk.SearchEntry) -> None:
        self.filter_text = entry.get_text().lower().strip()
        self.refresh()

    # -- view --
    def _toggle_view(self) -> None:
        self.view_mode = "grid" if self.view_mode == "list" else "list"
        self.btn_view.set_icon_name(
            "view-list-symbolic" if self.view_mode == "grid"
            else "view-grid-symbolic")
        # ⚠ A SWAPPED ICON IS NOT A STATE. TRK-3932. This control changed
        # its glyph and nothing else, so "am I in grid or list" had to be
        # inferred from an icon that shows THE MODE YOU WOULD SWITCH TO —
        # i.e. the one reading on the band was the opposite of the truth.
        # It latches now, the way `49.png`'s `ALL 732` pill does: the rim
        # and the fill say which mode is on, and the glyph goes on saying
        # what the click will do.
        self.btn_view.set_tooltip_text(
            "Grid view — click for list" if self.view_mode == "grid"
            else "List view — click for grid")
        if self.view_mode == "grid":
            self.btn_view.add_css_class("selected")
        else:
            self.btn_view.remove_css_class("selected")
        self.refresh()

    # -- refresh --
    def refresh(self) -> None:
        # Everything queued for the view we are about to destroy is now
        # answering a question nobody asked. Bumping the token is what makes
        # a late thumbnail land nowhere instead of in the wrong cell.
        self._thumb_token += 1
        self._thumb_queued = 0
        # clear body
        child = self.body.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.body.remove(child)
            child = nxt
        # nav button sensitivity
        self.btn_back.set_sensitive(self.history_idx > 0)
        self.btn_fwd.set_sensitive(self.history_idx < len(self.history) - 1)
        self.btn_up.set_sensitive(vfs_up(self.path) is not None)
        # The Empty Trash button belongs to one view. Set before the read
        # below, so a Trash that cannot be enumerated still shows the button
        # rather than hiding the only way out of a broken state.
        _is_trash = self._in_trash(self.path)
        _net_root = is_network_root(self.path)
        self.btn_empty.set_visible(_is_trash)
        self.btn_restore.set_visible(_is_trash)
        # Put Back acts on the SELECTION, and a refresh clears it, so it
        # starts insensitive and `_restat` turns it on when something is
        # picked. Empty Trash below is the opposite — it acts on the whole
        # Trash — which is why the two are driven from different places.
        self.btn_restore.set_sensitive(False)
        # gather entries via Gio (handles trash:// + network:// + mounts)
        try:
            gfile = self._gfile_for(self.path)
            # `trash::orig-path` and `trash::deletion-date` are what gvfs
            # reads out of each item's `.trashinfo` — the `Path=` and
            # `DeletionDate=` keys the freedesktop trash spec writes when a
            # file is deleted. They are the whole basis of Put Back
            # (`WIP-711`) and of the scheduled empty (`WIP-712`), and asking
            # for them costs nothing on an ordinary directory: gvfs simply
            # does not set them and the getter answers None.
            attrs = ("standard::display-name,standard::name,standard::type,"
                     "standard::icon,standard::size,standard::content-type,"
                     "standard::target-uri,time::modified,access::can-read,"
                     "trash::orig-path,trash::deletion-date")
            enumerator = gfile.enumerate_children(
                attrs, Gio.FileQueryInfoFlags.NONE, None)
        except Exception as e:
            log.error("enumerate %s failed: %s", self.path, e)
            if _net_root:
                self._empty_panel(
                    "No computers found. Type an address in the path bar.")
                return
            # WIP-327 dispatch, item 3: this used to be one dim inline
            # label carrying the exception's raw repr — the fault reached
            # the user, but with no cause/suggestion split and nothing to
            # copy into a report, the same shape `WIP-404` names build-wide
            # ("a fault ... is swallowed"; here it was shown, not
            # swallowed, but shown in a way nobody could act on or report).
            # The inline panel stays too, so the pane is never left with
            # nothing at all if the dialog itself cannot be built.
            self._error_panel(f"Cannot read {location_text(self.path)}")
            try:
                from nyxus_appkit import show_error
                show_error(
                    self.parent_win, title="Couldn't open this folder",
                    cause=f"{location_text(self.path)} could not be read: {e}",
                    suggestion=("Check that the location still exists and "
                                "that you have permission to open it."),
                    details=(f"{type(e).__name__}: {e}\n"
                             f"path={location_text(self.path)}"))
            except Exception:
                pass
            return

        rows: list[tuple[Path, Gio.FileInfo]] = []
        while True:
            try:
                info = enumerator.next_file(None)
            except Exception:
                break
            if info is None:
                break
            name = info.get_name()
            if name.startswith(".") and not self.parent_win.show_hidden:
                continue
            if (self.filter_text
                    and self.filter_text not in (info.get_display_name()
                                                 or name).lower()):
                continue
            rows.append((_child_path_for(self.path, info), info))
        self._sort_rows(rows)
        self._update_status(rows)
        self.btn_empty.set_sensitive(_is_trash and bool(rows))

        if not rows:
            if _is_trash:
                self._empty_panel("The Trash is empty.")
            elif _net_root:
                self._empty_panel(
                    "No computers found. Type an address in the path bar.")
            else:
                self._empty_panel("This folder is empty.",
                                  action_label="New folder",
                                  on_action=self._new_folder)
            return

        if self.view_mode == "list":
            self._render_list(rows)
        else:
            self._render_grid(rows)

    def _sort_rows(self, rows: list[tuple[Path, Gio.FileInfo]]) -> None:
        """Sort in place by the tab's current key.

        Directories always lead, in every mode and in both directions. That is
        not a style choice: a folder has no meaningful size to compare against a
        file's, and sorting by size with the two interleaved buries every folder
        somewhere in the middle of the list. `reverse` therefore applies to the
        SECONDARY key only — flipping the whole list would put directories at
        the bottom, which nobody has ever wanted.
        """
        def secondary(r):
            path, info = r
            if self.sort_key == "size":
                return info.get_size() or 0
            if self.sort_key == "modified":
                mt = info.get_modification_date_time()
                return mt.to_unix() if mt else 0
            if self.sort_key == "type":
                # content-type, then name, so all the PNGs sit together and are
                # alphabetical within the group rather than in arrival order.
                return ((info.get_content_type() or "").lower(),
                        (info.get_display_name() or path.name).lower())
            return (info.get_display_name() or path.name).lower()

        rows.sort(key=secondary, reverse=self.sort_desc)
        rows.sort(key=lambda r: r[1].get_file_type() not in _FOLDERISH)

    def _update_status(self, rows: list[tuple[Path, Gio.FileInfo]]) -> None:
        """The always-true line: what is here, what is selected, what is left."""
        dirs = sum(1 for _, i in rows
                   if i.get_file_type() in _FOLDERISH)
        files = len(rows) - dirs
        parts = []
        if dirs:
            parts.append("%d folder%s" % (dirs, "" if dirs == 1 else "s"))
        if files:
            parts.append("%d file%s" % (files, "" if files == 1 else "s"))
        head = ", ".join(parts) if parts else "Empty"

        sel = self._selected_paths()
        if sel:
            total = 0
            for p in sel:
                try:
                    if p.is_file():
                        total += p.stat().st_size
                except OSError:
                    pass
            head += "  ·  %d selected" % len(sel)
            if total:
                head += " (%s)" % _fmt_bytes(total)

        # Free space on the volume this directory lives on. Wrapped because
        # statvfs raises on trash:// and on a stale network mount, and a status
        # bar must never be the thing that takes the window down.
        try:
            st = os.statvfs(str(self.path))
            head += "  ·  %s free" % _fmt_bytes(st.f_bavail * st.f_frsize)
        except Exception:
            pass

        # ── the retention rule, said out loud (WIP-712) ──────────────────
        # `nyxus-trash-tidy` deletes aged items on a timer. Anything that
        # removes a person's files on a schedule has to be VISIBLE where the
        # files are, not only in a Settings page they may never open — so the
        # Trash view carries the current rule in the one line that is always
        # on screen. This is the same status bar that already answers "how
        # much is in here"; "and for how long" belongs beside it.
        if self._in_trash(self.path):
            head += "  ·  " + self._retention_sentence()
        self.status.set_text(head)

        # The terminal button goes insensitive where a terminal genuinely
        # could not start — `trash://`, an unmounted share — rather than
        # staying lit and failing on click. The tooltip changes with it, so
        # the greyed control still explains itself.
        try:
            live = self._terminal_cwd() is not None
            self.btn_term.set_sensitive(live)
            self.btn_term.set_tooltip_text(
                "Open a terminal in this folder (Ctrl+Alt+T)" if live
                else "This place is not a folder on this machine")
        except AttributeError:                          # pragma: no cover
            pass

    def _render_list(self, rows: list[tuple[Path, Gio.FileInfo]]) -> None:
        list_box = Gtk.ListBox()
        list_box.set_selection_mode(Gtk.SelectionMode.MULTIPLE)
        list_box.set_show_separators(False)
        list_box.add_css_class("nyxus-files-list")
        list_box.connect("row-activated", self._on_list_activate)
        for path, info in rows:
            row = Gtk.ListBoxRow()
            row.set_child(FileRow(path, info))
            row._path = path
            row._info = info
            list_box.append(row)
        # right-click anywhere
        click = Gtk.GestureClick()
        click.set_button(Gdk.BUTTON_SECONDARY)
        click.connect("pressed", self._on_list_right_click, list_box)
        list_box.add_controller(click)
        # The status line reports the selection, so it has to follow it. Without
        # this it was only correct immediately after a refresh, which is the one
        # moment nothing is selected -- i.e. always wrong when it mattered.
        list_box.connect("selected-rows-changed",
                         lambda *_: self._restat())

        # ── drag OUT, drag IN, drag ONTO a folder row (TRK-3735) ─────────
        # One DragSource and one DropTarget on the LIST, not one of each per
        # row: GTK controllers on N rows means N objects that all have to be
        # rebuilt every `refresh()`, for no benefit — `prepare` and `drop`
        # both receive the (x, y) of the press/drop, and `get_row_at_y` is
        # exactly the same lookup `_on_list_right_click` already does two
        # methods above. One pair of controllers, attached where the widget
        # tree is stable, does the same job for every row that exists now
        # and every row `refresh()` builds later.
        drag_src = Gtk.DragSource()
        drag_src.set_actions(Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drag_src.connect("prepare", self._on_list_drag_prepare, list_box)
        list_box.add_controller(drag_src)

        drop_tgt = Gtk.DropTarget.new(Gdk.FileList,
                                      Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drop_tgt.connect("motion", self._on_list_drop_motion, list_box)
        drop_tgt.connect("leave", self._on_list_drop_leave, list_box)
        drop_tgt.connect("drop", self._on_list_drop, list_box)
        list_box.add_controller(drop_tgt)

        self.list_box = list_box
        self.body.append(list_box)

    def _render_grid(self, rows: list[tuple[Path, Gio.FileInfo]]) -> None:
        flow = Gtk.FlowBox()
        flow.set_max_children_per_line(20)
        flow.set_min_children_per_line(2)
        flow.set_homogeneous(True)
        flow.set_selection_mode(Gtk.SelectionMode.MULTIPLE)
        flow.set_row_spacing(8)
        flow.set_column_spacing(8)
        flow.add_css_class("files-grid")
        flow.connect("child-activated", self._on_grid_activate)
        for path, info in rows:
            cell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            cell.add_css_class("file-cell")
            cell.set_size_request(104, 108)
            img = Gtk.Image()
            img.set_pixel_size(48)
            # ── real thumbnails for images ──────────────────────────────
            # Grid view rendered the generic MIME icon for everything, so a
            # folder of photos was 40 identical rectangles and the grid was
            # strictly worse than the list it toggles from. A picture is the
            # one file type whose name tells you nothing.
            #
            # Guarded three ways, because thumbnailing is where a file manager
            # hangs: only for image/* content types, only under a size cap (a
            # 200 MP TIFF will happily eat the UI thread), and inside a
            # try/except so a truncated or lying file falls back to its icon
            # instead of taking the view down.
            #
            # ── and for video, PDF and anything else a helper handles ────
            # WIP-710. Second: the shared `~/.cache/thumbnails` entry, if
            # some app on this machine has already made one. Third, and only
            # if neither answered: the generic icon goes up NOW and a helper
            # is queued to replace it. The cell is never empty and never
            # waits.
            thumb = _thumbnail_for(path, info)
            if thumb is None:
                thumb = _cached_thumbnail(path)
            if thumb is not None:
                img.set_pixel_size(64)
                img.set_from_paintable(thumb)
            else:
                is_dir = False
                try:
                    is_dir = info.get_file_type() == Gio.FileType.DIRECTORY
                except Exception:
                    is_dir = path.is_dir()
                if is_dir:
                    q = _quiet_place_image("folder")
                    img.set_from_paintable(q.get_paintable())
                    img.set_pixel_size(48)
                elif info.get_icon():
                    img.set_from_gicon(info.get_icon())
                else:
                    img.set_from_icon_name("text-x-generic")
                if not is_dir:
                    self._queue_thumbnail(path, info, img)
            cell.append(img)
            lbl = Gtk.Label(label=info.get_display_name() or path.name)
            lbl.set_max_width_chars(12)
            lbl.set_ellipsize(3)
            lbl.set_lines(2)
            lbl.set_wrap(True)
            cell.append(lbl)
            child = Gtk.FlowBoxChild()
            child.set_child(cell)
            child._path = path
            child._info = info
            flow.append(child)
        # right-click a cell — same nyxus-context-menu.sh icon path as list
        click = Gtk.GestureClick()
        click.set_button(Gdk.BUTTON_SECONDARY)
        click.connect("pressed", self._on_grid_right_click, flow)
        flow.add_controller(click)
        flow.connect("selected-children-changed", lambda *_: self._restat())

        # ── the grid half of TRK-3735, same one-controller-per-container
        # reasoning as `_render_list` above ───────────────────────────────
        drag_src = Gtk.DragSource()
        drag_src.set_actions(Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drag_src.connect("prepare", self._on_grid_drag_prepare, flow)
        flow.add_controller(drag_src)

        drop_tgt = Gtk.DropTarget.new(Gdk.FileList,
                                      Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drop_tgt.connect("motion", self._on_grid_drop_motion, flow)
        drop_tgt.connect("leave", self._on_grid_drop_leave, flow)
        drop_tgt.connect("drop", self._on_grid_drop, flow)
        flow.add_controller(drop_tgt)

        self.flow = flow
        self.body.append(flow)

    # ── the off-main-loop half of WIP-710 ────────────────────────────────
    def _queue_thumbnail(self, path: Path, info: Gio.FileInfo,
                         img: Gtk.Image) -> None:
        """Ask a helper for this file's picture, on a worker, and fill it in
        when it arrives.

        THE TOKEN IS THE POINT. `refresh()` bumps `_thumb_token`, so a result
        that comes back after the user has navigated away, sorted, filtered or
        switched view is DROPPED rather than painted into whatever widget now
        occupies that cell. Without it a slow ffmpeg on the last folder writes
        a stranger's frame into this one.

        The image is held WEAKLY for the same reason from the other end: a
        pending job must not keep a destroyed row's widget alive, and a cell
        that is already gone simply never receives its picture.
        """
        if info.get_file_type() in _FOLDERISH:
            return
        # trash:// and network:// children are not filesystem paths, so
        # there is nothing for a helper to open and nothing to hash a
        # file URI from.
        if vfs_scheme(str(path)) is not None:
            return
        ctype = (info.get_content_type() or "").lower()
        if not ctype or ctype not in load_thumbnailers():
            return
        if self._thumb_queued >= THUMB_QUEUE_MAX:
            return
        self._thumb_queued += 1
        token = self._thumb_token
        ref = weakref.ref(img)

        def deliver(pb):
            if pb is not None and token == self._thumb_token:
                widget = ref()
                if widget is not None:
                    try:
                        widget.set_pixel_size(THUMB_PX)
                        widget.set_from_paintable(
                            Gdk.Texture.new_for_pixbuf(_fit(pb, THUMB_PX)))
                    except Exception:
                        pass
            return False

        def work():
            pb = None
            try:
                if _generate_thumbnail(path, ctype):
                    pb = _cached_pixbuf(path)
            except Exception as e:          # a worker must never raise out
                log.info("thumbnail worker for %s: %s", path, e)
                pb = None
            # The decode happens here, on the worker; the Gdk.Texture is made
            # on the main thread inside `deliver`, because GDK's object graph
            # is not ours to touch from a pool thread.
            GLib.idle_add(deliver, pb, priority=GLib.PRIORITY_LOW)

        try:
            _thumb_pool().submit(work)
        except Exception as e:
            log.info("could not queue a thumbnail for %s: %s", path, e)

    def _restat(self) -> None:
        """Refresh the status line only. Deliberately does NOT re-enumerate:
        selection changes fire on every arrow-key press, and re-reading the
        directory on each one would make cursoring through a large folder
        crawl."""
        rows = []
        if self.view_mode == "list" and getattr(self, "list_box", None):
            r = self.list_box.get_first_child()
            while r is not None:
                if hasattr(r, "_path"):
                    rows.append((r._path, r._info))
                r = r.get_next_sibling()
        elif getattr(self, "flow", None):
            c = self.flow.get_first_child()
            while c is not None:
                if hasattr(c, "_path"):
                    rows.append((c._path, c._info))
                c = c.get_next_sibling()
        self._update_status(rows)
        # Put Back follows the selection (WIP-711). Wrapped because
        # `_restat` also runs from `refresh()` before the toolbar exists in
        # some construction orders, and the status line must never be the
        # thing that takes the window down.
        try:
            if self._in_trash(self.path):
                self.btn_restore.set_sensitive(bool(self._selected_paths()))
        except Exception:
            pass

    def _error_panel(self, msg: str) -> None:
        label = Gtk.Label(label=msg)
        label.set_margin_top(40)
        label.add_css_class("dim-label")
        self.body.append(label)

    def _empty_panel(self, msg: str, *, action_label: str = "",
                      on_action=None) -> None:
        # WIP-327 dispatch, item 2: this used to share `_error_panel` with
        # genuine read failures ("Cannot read <path>: <exc>") — one plain
        # dim label doing double duty as both "nothing went wrong, there is
        # just nothing here" and "something went wrong". Split onto the
        # shared empty-state component so a truly empty folder reads as
        # exactly that, with a real next action, instead of the same flat
        # sentence a permissions error gets.
        try:
            from nyxus_appkit import empty_state
            self.body.append(empty_state(icon="⌂", title=msg,
                                          action_label=action_label,
                                          on_action=on_action))
        except Exception:
            self._error_panel(msg)

    # -- activation --
    def _on_list_activate(self, list_box: Gtk.ListBox,
                          row: Gtk.ListBoxRow) -> None:
        self._open_path(row._path, row._info)

    def _on_grid_activate(self, flow: Gtk.FlowBox,
                          child: Gtk.FlowBoxChild) -> None:
        self._open_path(child._path, child._info)

    def _open_path(self, path: Path, info: Gio.FileInfo) -> None:
        if info.get_file_type() in _FOLDERISH:
            self.navigate(path)
        else:
            try:
                target = (self._gfile_for(path).get_uri()
                          if vfs_scheme(str(path)) else str(path))
                subprocess.Popen(["xdg-open", target],
                                 start_new_session=True)
            except Exception as e:
                self._toast(f"Open failed: {e}")

    # -- right-click on list/grid --
    def _on_list_right_click(self, gesture, n, x, y, list_box):
        # delegate to nyxus-context-menu.sh icon mode for the row under cursor
        row = list_box.get_row_at_y(int(y))
        if row is None:
            return
        list_box.select_row(row)
        self._spawn_icon_menu(row._path)

    def _on_grid_right_click(self, gesture, n, x, y, flow):
        # GAP-953: grid had no secondary-click; same script, cell under cursor
        child = flow.get_child_at_pos(int(x), int(y))
        if child is None:
            return
        flow.select_child(child)
        self._spawn_icon_menu(child._path)

    def _spawn_icon_menu(self, path: Path) -> None:
        try:
            subprocess.Popen(
                ["nyxus-context-menu.sh", "icon", str(path)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True)
        except Exception as e:
            self._toast(f"Menu failed: {e}")

    # ══════════════════════════════════════════════════════════════════
    #  DRAG AND DROP — TRK-3735
    # ══════════════════════════════════════════════════════════════════
    #
    # The module docstring used to claim this existed. It did not: zero
    # `Gtk.DragSource`, zero `Gtk.DropTarget` anywhere in the file. What
    # follows is the real thing, routed through the SAME transfer queue
    # (`self.parent_win.queue_transfers`) that Copy/Cut/Paste already use —
    # a drag is a paste with a different starting gesture, not a second
    # copy engine that has to be kept in sync with the first one forever.
    #
    # `text/uri-list` is the payload for BOTH directions, not `Gdk.FileList`
    # directly: it is the one format every drop target on the desktop
    # understands, GTK4 itself, GNOME apps, and Wayland/XDND both — and GDK
    # already knows how to hand a `text/uri-list` payload to a `Gtk.DropTarget`
    # constructed for `Gdk.FileList` (there is a registered deserializer
    # between the two), so declaring the target as `Gdk.FileList` costs
    # nothing on the receiving end while the wire format stays the one
    # every OTHER application can read.

    # -- drag OUT: press-and-drag a row/cell starts carrying files --------
    def _on_list_drag_prepare(self, _source, x, y, list_box):
        row = list_box.get_row_at_y(int(y))
        if row is None:
            return None
        return self._drag_content_for(row._path, list_box, "row")

    def _on_grid_drag_prepare(self, _source, x, y, flow):
        child = flow.get_child_at_pos(int(x), int(y))
        if child is None:
            return None
        return self._drag_content_for(child._path, flow, "cell")

    def _drag_content_for(self, pressed_path: Path, container, kind: str):
        """Dragging a row that is already part of a multi-selection carries
        the WHOLE selection, same as every other file manager; dragging a
        row that is not selected replaces the selection with just that row
        first, because `prepare` fires on press — before any click-release
        would otherwise have re-selected it."""
        selected = {p for p, _ in self._selected_rows()}
        if pressed_path not in selected:
            container.unselect_all()
            self._select_only(container, kind, pressed_path)
        paths = self._selected_paths()
        if not paths:
            return None
        payload = encode_uri_list(paths)
        return Gdk.ContentProvider.new_for_bytes(
            URI_LIST_MIME, GLib.Bytes.new(payload.encode("utf-8")))

    @staticmethod
    def _select_only(container, kind: str, path: Path) -> None:
        """Walk the container's children by index to find the one matching
        `path`, and select just it. `Gtk.ListBox`/`Gtk.FlowBox` in GTK4 have
        no "give me the widget for this path" lookup, only index access —
        this is the same linear walk `_selected_rows` already does over the
        selection, run once over the full list instead."""
        i = 0
        get_at = (container.get_row_at_index if kind == "row"
                 else container.get_child_at_index)
        select = (container.select_row if kind == "row"
                 else container.select_child)
        while True:
            item = get_at(i)
            if item is None:
                return
            if item._path == path:
                select(item)
                return
            i += 1

    # -- drop target classification, shared by list and grid --------------
    @staticmethod
    def _is_droppable_folder(info: Optional[Gio.FileInfo]) -> bool:
        return info is not None and info.get_file_type() in _FOLDERISH

    def _set_drop_hover(self, widget, attr: str) -> None:
        """Move the `drop-target` CSS class onto `widget` (or off entirely
        for `None`), tracked per-view in `attr` (`_drop_hover_row` or
        `_drop_hover_cell`) so `leave`/`motion` always clear the class off
        the widget that actually has it, not whatever the pointer happens
        to be over when `leave` fires."""
        current = getattr(self, attr)
        if current is widget:
            return
        if current is not None:
            current.remove_css_class("drop-target")
        setattr(self, attr, widget)
        if widget is not None:
            widget.add_css_class("drop-target")

    def _drop_action(self) -> Gdk.DragAction:
        # TRK-3735 ruling: default is MOVE (the destination is inside the
        # same app, dragging a file somewhere is normally "put it there",
        # not "leave a copy behind everywhere you ever dragged it to"),
        # Ctrl held flips it to COPY. See `self._ctrl_held` on the window.
        return (Gdk.DragAction.COPY if self.parent_win._ctrl_held
               else Gdk.DragAction.MOVE)

    # -- drop IN: onto a folder row/cell moves into it, onto empty space --
    #    lands in the folder currently open ------------------------------
    def _on_list_drop_motion(self, _target, x, y, list_box):
        row = list_box.get_row_at_y(int(y))
        hover = row if (row is not None
                        and self._is_droppable_folder(row._info)) else None
        self._set_drop_hover(hover, "_drop_hover_row")
        return self._drop_action()

    def _on_list_drop_leave(self, _target, list_box) -> None:
        self._set_drop_hover(None, "_drop_hover_row")

    def _on_list_drop(self, _target, value, x, y, list_box) -> bool:
        row = list_box.get_row_at_y(int(y))
        dest_dir = (row._path if row is not None
                   and self._is_droppable_folder(row._info) else self.path)
        self._set_drop_hover(None, "_drop_hover_row")
        return self._handle_file_drop(value, dest_dir)

    def _on_grid_drop_motion(self, _target, x, y, flow):
        child = flow.get_child_at_pos(int(x), int(y))
        hover = child if (child is not None
                          and self._is_droppable_folder(child._info)) else None
        self._set_drop_hover(hover, "_drop_hover_cell")
        return self._drop_action()

    def _on_grid_drop_leave(self, _target, flow) -> None:
        self._set_drop_hover(None, "_drop_hover_cell")

    def _on_grid_drop(self, _target, value, x, y, flow) -> bool:
        child = flow.get_child_at_pos(int(x), int(y))
        dest_dir = (child._path if child is not None
                   and self._is_droppable_folder(child._info) else self.path)
        self._set_drop_hover(None, "_drop_hover_cell")
        return self._handle_file_drop(value, dest_dir)

    def _handle_file_drop(self, value, dest_dir: Path) -> bool:
        try:
            files = value.get_files()
        except Exception as e:
            log.warning("drop payload: %s", e)
            return False
        paths = [Path(p) for p in (f.get_path() for f in files) if p]
        if not paths:
            return False
        # A drop that lands back in the folder its file already lives in is
        # the pointer missing the intended target, not a request to keep
        # both — `queue_transfers`' own same-directory shortcut answers
        # THAT with an unwanted "(copy)", which is right for an explicit
        # Paste and wrong for a drag that just did not go anywhere.
        try:
            dest_resolved = dest_dir.resolve()
        except OSError:
            dest_resolved = dest_dir
        paths = [p for p in paths if p.parent != dest_resolved
                and p != dest_resolved]
        if not paths:
            return False
        op = "copy" if self.parent_win._ctrl_held else "cut"
        self.parent_win.queue_transfers(paths, op, dest_dir)
        return True

    # -- keyboard --
    def _focus_is_path_or_filter(self) -> bool:
        w = self.parent_win.get_focus()
        return w is self.search or w is self.address

    def _on_look_shortcut(self, _ctrl, keyval, _keycode, state) -> bool:
        mods = state & (Gdk.ModifierType.CONTROL_MASK
                        | Gdk.ModifierType.ALT_MASK
                        | Gdk.ModifierType.SHIFT_MASK)
        if mods:
            return False
        if self.parent_win.look_is_open():
            if keyval in (Gdk.KEY_Escape, Gdk.KEY_space, Gdk.KEY_KP_Space):
                self.parent_win.close_look()
                return True
            return False
        if keyval not in (Gdk.KEY_space, Gdk.KEY_KP_Space):
            return False
        if self._focus_is_path_or_filter():
            return False
        rows = self._selected_rows()
        if not rows:
            return True
        self.parent_win.open_look(self, rows[0][0], rows[0][1])
        return True

    def _on_key(self, ctrl, keyval, keycode, state) -> bool:
        if (state & Gdk.ModifierType.ALT_MASK):
            if keyval == Gdk.KEY_Left:
                self.go_back()
                return True
            if keyval == Gdk.KEY_Right:
                self.go_forward()
                return True
            if keyval == Gdk.KEY_Up:
                self.go_up()
                return True
        if (state & Gdk.ModifierType.CONTROL_MASK):
            # ⚠ CHECKED BEFORE THE PLAIN CTRL BLOCK BELOW, because Ctrl+Alt+T
            # arrives with BOTH masks set and a bare `keyval == t` test lower
            # down would swallow it. There is no plain Ctrl+T in this app
            # today, but the next person to add one would otherwise break
            # this shortcut without touching it.
            if (state & Gdk.ModifierType.ALT_MASK) and keyval in (
                    Gdk.KEY_t, Gdk.KEY_T):
                self._open_terminal_here()
                return True
            if keyval in (Gdk.KEY_l, Gdk.KEY_L):
                self._show_address()
                return True
            if keyval in (Gdk.KEY_i, Gdk.KEY_I):
                self._properties()
                return True
            if keyval in (Gdk.KEY_z, Gdk.KEY_Z):
                self._undo()
                return True
            if keyval in (Gdk.KEY_f, Gdk.KEY_F):
                self.search.grab_focus()
                return True
            if keyval in (Gdk.KEY_h, Gdk.KEY_H):
                self.parent_win.show_hidden = not self.parent_win.show_hidden
                self.refresh()
                return True
            if keyval in (Gdk.KEY_n, Gdk.KEY_N):
                # TRK-3736. Shift is the only thing that tells New Folder
                # and New File apart here — GDK hands back the capital
                # keyval on a shifted press, which the plain `(n, N)` tuple
                # below already matched, so without this check Ctrl+Shift+N
                # would silently make a folder while claiming to be the new
                # file shortcut.
                if state & Gdk.ModifierType.SHIFT_MASK:
                    self._new_file()
                else:
                    self._new_folder()
                return True
            if keyval in (Gdk.KEY_o, Gdk.KEY_O):
                self._open_with_selected()
                return True
            if keyval in (Gdk.KEY_c, Gdk.KEY_C):
                self._copy_selected("copy")
                return True
            if keyval in (Gdk.KEY_x, Gdk.KEY_X):
                self._copy_selected("cut")
                return True
            if keyval in (Gdk.KEY_v, Gdk.KEY_V):
                self._paste_clipboard()
                return True
        if keyval == Gdk.KEY_F5:
            self.refresh()
            return True
        if keyval == Gdk.KEY_Delete:
            sel = self._selected_paths()
            # Shift+Delete is the permanent one, everywhere it has ever
            # existed. Inside the Trash a plain Delete is permanent too,
            # because "move to the Trash" is not an operation you can perform
            # on something already there — offering it would either do nothing
            # or quietly do the irreversible thing under the reversible name.
            if (state & Gdk.ModifierType.SHIFT_MASK) \
                    or (sel and all(self._in_trash(p) for p in sel)):
                self._delete_permanently(sel)
            else:
                self._trash_selected(sel)
            return True
        if keyval == Gdk.KEY_F2:
            sel = self._selected_paths()
            if len(sel) == 1:
                self._rename_prompt(sel[0])
            elif len(sel) > 1:
                # GAP-902. F2 on a multi-selection is the batch, which is
                # where every other file manager puts it — and it means the
                # feature needs no new button and no new place to look.
                self._bulk_rename(sel)
            return True
        return False

    # ── open a terminal where you are ────────────────────────────────────
    # The one thing every file manager on this desktop's list has and this
    # one did not. It is also the shortest path between the two halves of
    # how this machine is actually used: the owner navigates in Files and
    # then wants to run something in the folder he is looking at.
    #
    # ⚠ NO `--working-directory` FLAG, AND THAT IS THE WHOLE TRICK. Every
    # terminal spells that option differently (ghostty and foot want
    # `--working-directory=`, kitty `--directory`, alacritty a separate
    # argument, wezterm a subcommand) and getting it wrong opens the
    # terminal silently in HOME, which looks exactly like the feature
    # working. A child process INHERITS its parent's working directory, so
    # `cwd=` on the Popen is the one spelling that is correct for all of
    # them and cannot drift when a terminal changes its flags.
    #
    # `nyxus-terminal` is first because it is the owner's ruling ("Ghostty
    # is the Terminal", 2026-08-20) expressed as a shim; $TERMINAL wins over
    # even that, because a person who has set it has said what they want.
    TERMINALS = ("nyxus-terminal", "ghostty", "foot", "kitty",
                 "alacritty", "wezterm", "xterm")

    def _terminal_cwd(self) -> Optional[Path]:
        """The local directory a terminal could actually start in, or None.

        ⚠ A VFS PATH HAS NO WORKING DIRECTORY. `smb://` and `trash://` are
        not places on this filesystem, so `cwd=` would raise and the button
        would be a dead control. `look_local_path` already answers "is there
        a real file behind this" for the preview layer, and it is the same
        question here.
        """
        local = look_local_path(self.path)
        if local is None:
            return None
        try:
            return local if local.is_dir() else None
        except OSError:
            return None

    def _open_terminal_here(self) -> None:
        here = self._terminal_cwd()
        if here is None:
            self._toast("This place is not a folder on this machine.")
            return
        term = os.environ.get("TERMINAL") or ""
        names = ([term] if term else []) + [
            t for t in self.TERMINALS if t != term]
        for name in names:
            if not shutil.which(name):
                continue
            try:
                subprocess.Popen([name], cwd=str(here),
                                 start_new_session=True)
                self._toast(f"Terminal opened in {here.name or '/'}")
                return
            except Exception as e:
                log.warning("terminal %s failed: %s", name, e)
        # NEVER A DEAD TOGGLE, and never a silent one either: if nothing on
        # this machine can be a terminal, the app says which names it looked
        # for rather than doing nothing visible.
        self._toast("No terminal found (tried %s)"
                    % ", ".join(names[:4]))

    def _selected_paths(self) -> list[Path]:
        return [p for p, _ in self._selected_rows()]

    def _selected_rows(self) -> list:
        """The selection as (path, info) pairs.

        `_selected_paths` used to walk the widgets itself; it now delegates
        here, because Put Back needs the `Gio.FileInfo` — a trash child's
        `trash::orig-path` lives on the info and nowhere else — and two
        loops over the same widgets that could disagree about what is
        selected is exactly the kind of divergence this file's other
        comments are all about.
        """
        out: list = []
        if self.view_mode == "list" and hasattr(self, "list_box"):
            for row in self.list_box.get_selected_rows():
                out.append((row._path, row._info))
        elif self.view_mode == "grid" and hasattr(self, "flow"):
            for child in self.flow.get_selected_children():
                out.append((child._path, child._info))
        return out

    # -- file operations --
    def _new_folder(self) -> None:
        base = self.path / "New Folder"
        n = 1
        target = base
        while target.exists():
            n += 1
            target = self.path / f"New Folder {n}"
        try:
            target.mkdir()
            self.refresh()
        except Exception as e:
            self._toast(f"New folder failed: {e}")

    def _new_file(self) -> None:
        """TRK-3736. `touch`, not a template picker — the owner's brief asks
        for New File beside New Folder, not a "New Document" wizard, and an
        empty file is the one kind of "new file" that has no format to get
        wrong. `Path.touch(exist_ok=False)` both creates it and refuses to
        clobber, so the free-name loop below can trust that whichever name
        it lands on was actually free the instant it created it (a plain
        `exists()` check followed by a separate `open()` has a race in
        between the two calls; touch does not)."""
        base = self.path / "New File"
        n = 1
        target = base
        while True:
            try:
                target.touch(exist_ok=False)
                break
            except FileExistsError:
                n += 1
                target = self.path / f"New File {n}"
            except Exception as e:
                self._toast(f"New file failed: {e}")
                return
        self.refresh()

    # ── Open With — TRK-3737 ──────────────────────────────────────────────
    # Everything else in this file opens through `subprocess.Popen(["xdg-open",
    # ...])`, which launches whatever `xdg-mime` currently has registered as
    # the DEFAULT and offers no way to reach any other app that also claims
    # the type (a text editor for a .json a browser also opens, a second
    # image viewer, etc). `Gtk.AppChooserDialog` is the in-toolkit picker —
    # it reads the same desktop-file registry xdg-open does, so "Open With"
    # and plain "Open" never disagree about what is INSTALLED, only about
    # which one runs this time.
    def _open_with_selected(self) -> None:
        sel = self._selected_paths()
        if not sel:
            self._toast("Select a file first")
            return
        # Multiple selected: Open With acts on the first one. Launching N
        # app-chooser dialogs back to back for a multi-selection is not a
        # feature, it is N modal dialogs.
        self._open_with(sel[0])

    def _open_with(self, path: Path) -> None:
        try:
            gfile = self._gfile_for(path)
        except Exception as e:
            self._toast(f"Open With failed: {e}")
            return
        try:
            dlg = Gtk.AppChooserDialog.new(self.parent_win, 0, gfile)
        except Exception as e:
            # Missing content-type sniffing, a trash:// or network:// GFile
            # AppChooserDialog cannot resolve, whatever else — fall back to
            # the thing that already works rather than leaving the click
            # unanswered.
            log.warning("AppChooserDialog for %s: %s", path, e)
            try:
                target = (gfile.get_uri() if vfs_scheme(str(path))
                          else str(path))
                subprocess.Popen(["xdg-open", target],
                                 start_new_session=True)
            except Exception as e2:
                self._toast(f"Open failed: {e2}")
            return

        def on_resp(d, resp) -> None:
            if resp == Gtk.ResponseType.OK:
                app = d.get_app_info()
                if app is not None:
                    try:
                        app.launch([gfile], None)
                    except Exception as e:
                        self._toast(f"Open With failed: {e}")
            d.destroy()
        dlg.connect("response", on_resp)
        dlg.present()

    # ── ONE place that turns a row's Path into a Gio.File ────────────────
    # `refresh()` builds a trash/network row's path as `self.path / name`,
    # and pathlib collapses "trash:///" to "trash:" (and "smb://host/share"
    # to "smb:/host/share"). See module-level `gfile_for` — that is where
    # the URI is rebuilt. Escape the name: a file called "holiday
    # photos.zip" has a space in it, and an unescaped space is not a URI.
    @staticmethod
    def _gfile_for(p: Path) -> Gio.File:
        return gfile_for(p)

    @staticmethod
    def _in_trash(p: Path) -> bool:
        return str(p).startswith("trash:")

    # ── the confirm every destructive path goes through ──────────────────
    # `set_default_response("cancel")` and `set_close_response("cancel")`
    # matter more than the wording: they mean Return and Escape both DECLINE.
    # A destructive dialog whose default button destroys is a dialog that
    # deletes your files when you dismiss it by reflex.
    def _confirm(self, title: str, body: str, verb: str, go) -> None:
        d = Adw.MessageDialog.new(self.parent_win, title, body)
        d.add_response("cancel", "Cancel")
        d.add_response("go", verb)
        d.set_response_appearance("go", Adw.ResponseAppearance.DESTRUCTIVE)
        d.set_default_response("cancel")
        d.set_close_response("cancel")

        def on_resp(_d, resp):
            if resp == "go":
                go()
        d.connect("response", on_resp)
        d.present()

    # ── which confirmations the preference governs, and which it does not ──
    # `confirm_trash` is declared in `nyxus_app_specs.py` as "Confirm before
    # moving to Trash", default True — and until 2026-08-15 nothing read it,
    # which is the same defect as the archive app's `format` (`WIP-501`).
    # It now governs the reversible operation it is named after, and ONLY
    # that one. Permanent deletion and Empty Trash always confirm: the
    # preference does not describe them, turning it off is a statement about
    # a move you can undo with Ctrl+Z, and reading it as consent to skip the
    # warning on the one action with no undo would be inventing permission
    # the user never gave.
    def _confirm_trash_pref(self) -> bool:
        try:
            from nyxus_appkit import pref
            return bool(pref("files", "confirm_trash", True))
        except Exception:
            return True

    def _trash_selected(self, sel: list[Path]) -> None:
        """Delete key: move the selection to the Trash, confirming first if
        the preference says to."""
        if not sel:
            return
        if not self._confirm_trash_pref():
            self._trash_many(sel)
            return
        self._confirm(
            "Move to Trash?",
            self._describe(sel) + " will be moved to the Trash. "
            "Ctrl+Z puts back the last one.",
            "Move to Trash",
            lambda: self._trash_many(sel))

    def _trash_many(self, sel: list[Path]) -> None:
        for p in sel:
            self._trash(p, refresh=False)
        self.refresh()

    def _describe(self, sel: list[Path]) -> str:
        """What is about to happen, counted — never "these items"."""
        if len(sel) == 1:
            return f"“{sel[0].name}”"
        return f"{len(sel)} items"

    def _trash(self, p: Path, refresh: bool = True) -> None:
        # Record the original location BEFORE trashing, so Ctrl+Z can put it
        # back. gio gives no "where did this come from" answer once the file is
        # in the trash — the trashinfo file has it, but parsing that is a lot of
        # work to recover something we already knew a line earlier.
        try:
            Gio.File.new_for_path(str(p)).trash(None)
            self.undo_stack.append(("trash", p))
        except Exception:
            try:
                subprocess.run(["gio", "trash", "--", str(p)], check=False)
                self.undo_stack.append(("trash", p))
            except Exception as e:
                self._toast(f"Trash failed: {e}")
        if refresh:
            self.refresh()

    # ── permanent delete (Shift+Delete) ──────────────────────────────────
    # Operates on the SELECTION and on nothing else. There is no "and the
    # rest of the folder" path in this function and no fallback that widens
    # the target when something fails — a destructive operation that grows
    # its own scope on an error is the worst bug this app could have.
    def _delete_permanently(self, sel: list[Path]) -> None:
        if not sel:
            return
        where = ("the Trash" if all(self._in_trash(p) for p in sel)
                 else "this computer")
        self._confirm(
            "Delete permanently?",
            f"{self._describe(sel)} will be removed from {where} for good. "
            "This cannot be undone and does not go to the Trash.",
            "Delete permanently",
            lambda: self._delete_now(sel))

    def _delete_now(self, sel: list[Path]) -> None:
        gone, failed = 0, []
        for p in sel:
            try:
                if self._in_trash(p):
                    # Deleting a trash:// child is what empties one item; the
                    # gvfs backend removes both the file and its trashinfo,
                    # which a plain unlink of the spool path would not.
                    self._gfile_for(p).delete(None)
                elif p.is_dir() and not p.is_symlink():
                    shutil.rmtree(p)
                else:
                    p.unlink()
                gone += 1
            except Exception as e:
                log.warning("permanent delete %s: %s", p, e)
                failed.append(f"{p.name}: {e}")
        if failed:
            self._toast(f"Deleted {gone}; {len(failed)} failed — {failed[0]}")
        else:
            self._toast(f"Deleted {gone} item(s) permanently")
        self.refresh()

    # ── Empty Trash ──────────────────────────────────────────────────────
    # The count is READ, not guessed, and it is read immediately before the
    # question is asked — "Empty 12 items?" is a promise about the state of
    # the trash right now. If it cannot be read, the dialog says so rather
    # than offering a number it does not have.
    def _trash_count(self) -> Optional[int]:
        try:
            root = Gio.File.new_for_uri("trash:///")
            en = root.enumerate_children("standard::name",
                                         Gio.FileQueryInfoFlags.NONE, None)
            n = 0
            while en.next_file(None) is not None:
                n += 1
            return n
        except Exception as e:
            log.warning("counting the trash failed: %s", e)
            return None

    def _empty_trash(self) -> None:
        n = self._trash_count()
        if n == 0:
            self._toast("The Trash is already empty")
            return
        if n is None:
            what = "Everything in the Trash"
        elif n == 1:
            what = "The 1 item in the Trash"
        else:
            what = f"All {n} items in the Trash"
        self._confirm(
            "Empty the Trash?",
            f"{what} will be deleted for good. This cannot be undone, and it "
            "empties the whole Trash — not only what is selected.",
            "Empty Trash",
            self._empty_trash_now)

    def _empty_trash_now(self) -> None:
        gone, failed = 0, []
        try:
            root = Gio.File.new_for_uri("trash:///")
            en = root.enumerate_children("standard::name",
                                         Gio.FileQueryInfoFlags.NONE, None)
            # Collect first, delete second: deleting while enumerating mutates
            # the directory the enumerator is walking, and the entries it then
            # skips are files the user was told would be gone.
            names = []
            while True:
                info = en.next_file(None)
                if info is None:
                    break
                names.append(info.get_name())
            for name in names:
                try:
                    root.get_child(name).delete(None)
                    gone += 1
                except Exception as e:
                    log.warning("empty trash %s: %s", name, e)
                    failed.append(f"{name}: {e}")
        except Exception as e:
            log.warning("empty trash: %s", e)
            self._toast(f"Could not empty the Trash: {e}")
            self.refresh()
            return
        if failed:
            self._toast(f"Emptied {gone}; {len(failed)} could not be removed")
        else:
            self._toast(f"Trash emptied — {gone} item(s) deleted")
        self.refresh()

    # ══ PUT BACK · WIP-711 ═══════════════════════════════════════════════
    #
    # The freedesktop trash specification says that alongside every trashed
    # file there is a `<name>.trashinfo` carrying two keys: `Path=`, the
    # absolute location it was deleted from, and `DeletionDate=`, when. gvfs
    # parses that file and hands both back as the `trash::orig-path` and
    # `trash::deletion-date` attributes, which is why `refresh()` asks for
    # them. So "where did this come from" is a RECORDED FACT, not a guess —
    # and Put Back is allowed to exist precisely because it never has to
    # infer anything.
    #
    # Three rules:
    #   · a file with no recorded origin is NOT restored to a guess. It is
    #     reported, and left in the Trash where the user can still reach it;
    #   · an existing file at the destination is NEVER overwritten. Put Back
    #     is the safe half of the Trash; the one way it could destroy data is
    #     by landing on top of something, so `Gio.FileCopyFlags.NONE` (which
    #     is "fail if the target exists") is passed explicitly and the
    #     collision is reported per item;
    #   · missing parent directories ARE recreated. Deleting a folder and
    #     then a file that used to live in it is ordinary, and refusing the
    #     restore because the folder is gone would make Put Back useless in
    #     the most common case it is reached for.
    @staticmethod
    def _orig_path_of(info: Gio.FileInfo, p: Path) -> Optional[Path]:
        """Where `p` was deleted from, per its trashinfo, or None.

        gvfs first. The direct read of `$XDG_DATA_HOME/Trash/info/` is not
        belt-and-braces for its own sake — the harness that proves this runs
        without a gvfs trash backend on some hosts, and more to the point a
        restore that only works when a daemon is up is a restore the user
        cannot rely on.
        """
        try:
            raw = info.get_attribute_byte_string("trash::orig-path")
        except Exception:
            raw = None
        if raw:
            return Path(os.fsdecode(raw))
        name = str(p).split("/", 1)[1] if "/" in str(p) else ""
        if not name:
            return None
        data_home = (os.environ.get("XDG_DATA_HOME")
                     or str(HOME / ".local" / "share"))
        infofile = Path(data_home) / "Trash" / "info" / (name + ".trashinfo")
        try:
            kf = GLib.KeyFile()
            kf.load_from_file(str(infofile), GLib.KeyFileFlags.NONE)
            # The spec percent-encodes Path= the way a URL path is encoded.
            val = GLib.uri_unescape_string(
                kf.get_string("Trash Info", "Path"), None)
        except Exception:
            return None
        if not val:
            return None
        if not val.startswith("/"):
            # A relative Path= is relative to the directory the trash folder
            # sits in — i.e. the volume root for a $topdir/.Trash-$uid.
            val = str(Path(data_home).parent.parent / val)
        return Path(val)

    def _restore_selected(self) -> None:
        sel = self._selected_rows()
        if not sel:
            self._toast("Select something in the Trash to put back")
            return
        back, failed, unknown = 0, [], 0
        for p, info in sel:
            if not self._in_trash(p):
                continue
            dest = self._orig_path_of(info, p)
            if dest is None:
                unknown += 1
                continue
            try:
                dest.parent.mkdir(parents=True, exist_ok=True)
                src = self._gfile_for(p)
                # NONE, not OVERWRITE. Spelled out rather than defaulted so
                # nobody "tidies" it into a flag that clobbers.
                src.move(Gio.File.new_for_path(str(dest)),
                         Gio.FileCopyFlags.NONE, None, None, None)
                back += 1
            except Exception as e:
                log.warning("put back %s -> %s: %s", p, dest, e)
                failed.append("%s: %s" % (p.name, e))
        bits = []
        if back:
            bits.append("Put back %d item(s)" % back)
        if unknown:
            bits.append("%d had no recorded original location" % unknown)
        if failed:
            bits.append("%d could not be moved — %s"
                        % (len(failed), failed[0]))
        self._toast("; ".join(bits) if bits else "Nothing to put back")
        self.refresh()

    # ══ HOW LONG THE TRASH KEEPS THINGS · WIP-712 ════════════════════════
    #
    # The owner asked for a Trash that behaves: "restore empty on scedule".
    # The schedule is enforced by `nyxus-trash-tidy`, a systemd --user timer,
    # NOT by this app — a file manager cannot be a scheduler, because it
    # stops existing when you close the window. (Same reasoning CD wrote down
    # for the night light: anything that has to outlive the window belongs to
    # the thing that outlives it.)
    #
    # What this app owes is the other half: SAYING SO. A timer that quietly
    # deletes the user's files with no surface anywhere is the worst version
    # of this feature, so the retention period is a real preference
    # (`nyxus_app_specs.py` ▸ Files ▸ Safety) and the Trash view states the
    # current setting in words every time it is opened.
    TRASH_RETENTION_DAYS = {
        "Never": 0,
        "7 days": 7,
        "30 days": 30,
        "90 days": 90,
        "1 year": 365,
    }
    #: Owner's ruling, 2026-08-16 (`WIP-718`): off unless asked for.
    TRASH_RETENTION_DEFAULT = "Never"

    def _trash_retention(self) -> str:
        """The retention choice, as the label Settings shows.

        Read through `nyxus_appkit.pref` — one preference, one store. The
        timer reads the SAME key out of the SAME file; it does not get a
        config file of its own, which is the WIP-316 / WIP-321 / WIP-323
        shape this build has shipped three times.
        """
        # The fallback is written as a LITERAL, not as
        # `self.TRASH_RETENTION_DEFAULT`, and that is not carelessness.
        # 13uq check 9 compares the app's fallback against the registry's
        # declared default with `ast.literal_eval` and SKIPS anything it
        # cannot evaluate — so a computed default silently opts out of the
        # one check that catches "Settings shows 30 days and the app uses
        # something else". `13q38` pins the literal to the constant.
        try:
            from nyxus_appkit import pref
            val = pref("files", "trash_retention", "Never")
        except Exception:
            return self.TRASH_RETENTION_DEFAULT
        val = str(val)
        if val not in self.TRASH_RETENTION_DAYS:
            return self.TRASH_RETENTION_DEFAULT
        return val

    def _retention_sentence(self) -> str:
        choice = self._trash_retention()
        if self.TRASH_RETENTION_DAYS.get(choice, 0) <= 0:
            return "Items are kept until you delete them"
        return ("Items are removed %s after they were deleted"
                % choice.replace("1 year", "a year"))

    def _undo(self) -> None:
        """Undo the last trash, or the last BULK rename.

        Copy and paste are additive and undoing them means deleting something,
        which is a worse outcome than leaving a stray copy. Move needs a
        journal this app has nowhere to keep. Trash is the one that loses
        work, so it is the one that undoes.

        A SINGLE rename is still not undoable, and that is not an oversight:
        it is one keystroke to reverse by hand. A BULK rename (`GAP-902`) is
        twenty, so the reasoning stops carrying and the batch goes on this
        stack as one entry. Reversing it is pure renames back onto names the
        batch itself has just vacated, which is why it needs no journal.
        """
        if not self.undo_stack:
            self._toast("Nothing to undo")
            return
        op, original = self.undo_stack.pop()
        if op == "rename":
            # Undone through the SAME two-phase machinery that applied it,
            # and not with a loop of plain renames. A batch that swapped
            # one.txt and two.txt cannot be reversed one file at a time —
            # the first move lands on a name the second file still holds.
            # My first version did exactly that, guarded it with "skip if
            # the destination exists", and the harness reported that Ctrl+Z
            # put nothing back at all: the guard fired on both halves of
            # every swap. Reuse, not a second implementation.
            try:
                done, failed = self._apply_renames(
                    [(now_at, was) for now_at, was in original])
            except OSError as e:
                self._toast(f"Could not undo the rename: {e}")
                self.refresh()
                return
            self._toast("Put %d name(s) back%s"
                        % (len(done),
                           "; %d could not be" % len(failed) if failed
                           else ""))
            self.refresh()
            return
        if op != "trash":
            return
        # `gio trash --restore` puts the file back where it came from, which is
        # exactly the semantics wanted and avoids guessing the trash filename
        # (the basename may have been uniquified on the way in).
        try:
            r = subprocess.run(["gio", "trash", "--restore", str(original)],
                               capture_output=True, text=True)
            if r.returncode == 0 and original.exists():
                self._toast(f"Restored {original.name}")
            else:
                self._toast(f"Could not restore {original.name} — "
                            "it is still in the trash")
        except Exception as e:
            self._toast(f"Undo failed: {e}")
        self.refresh()

    def _properties(self) -> None:
        """Properties for the selection, or for this folder if nothing is."""
        sel = self._selected_paths()
        target = sel[0] if sel else self.path
        if len(sel) > 1:
            total = 0
            for p in sel:
                try:
                    total += p.stat().st_size if p.is_file() else 0
                except OSError:
                    pass
            body = "%d items selected\nTotal size of files: %s" % (
                len(sel), _fmt_bytes(total))
            self._info_dialog("Properties", body)
            return
        try:
            st = target.stat()
        except OSError as e:
            self._toast(f"Cannot stat {target.name}: {e}")
            return
        import grp
        import pwd
        import stat as statmod
        import time as timemod
        try:
            owner = pwd.getpwuid(st.st_uid).pw_name
        except Exception:
            owner = str(st.st_uid)
        try:
            group = grp.getgrgid(st.st_gid).gr_name
        except Exception:
            group = str(st.st_gid)
        ctype = Gio.content_type_guess(str(target), None)[0] or "unknown"
        if target.is_dir():
            # A folder's own st_size is the size of its directory entry, which
            # is never what anyone means by "how big is this folder". Walk it —
            # capped, because a properties dialog must not hang on /.
            size_txt, n = _dir_size(target)
        else:
            size_txt, n = _fmt_bytes(st.st_size), None
        rows = [
            ("Name", target.name or str(target)),
            ("Type", "Folder" if target.is_dir() else ctype),
            ("Size", size_txt + (f"  ({n} items)" if n is not None else "")),
            ("Location", str(target.parent)),
            ("Modified", timemod.strftime("%Y-%m-%d %H:%M:%S",
                                          timemod.localtime(st.st_mtime))),
            ("Permissions", statmod.filemode(st.st_mode)),
            ("Owner", f"{owner}:{group}"),
        ]
        body = "\n".join(f"{k:<13}{v}" for k, v in rows)
        self._info_dialog(f"Properties — {target.name or '/'}", body)

    def _info_dialog(self, title: str, body: str) -> None:
        d = Adw.MessageDialog.new(self.parent_win, title, None)
        lbl = Gtk.Label(label=body)
        lbl.set_xalign(0)
        lbl.set_selectable(True)          # you nearly always want to copy a path
        lbl.add_css_class("monospace")
        lbl.set_margin_top(8); lbl.set_margin_bottom(8)
        lbl.set_margin_start(12); lbl.set_margin_end(12)
        d.set_extra_child(lbl)
        d.add_response("close", "Close")
        d.set_default_response("close")
        d.present()

    def _rename_prompt(self, p: Path) -> None:
        dialog = Adw.MessageDialog.new(self.parent_win, "Rename", None)
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("ok", "Rename")
        dialog.set_response_appearance("ok", Adw.ResponseAppearance.SUGGESTED)
        entry = Gtk.Entry()
        entry.set_text(p.name)
        dialog.set_extra_child(entry)

        def on_resp(d, resp):
            if resp == "ok":
                new = entry.get_text().strip()
                if new and new != p.name and "/" not in new:
                    try:
                        Gio.File.new_for_path(str(p)).set_display_name(
                            new, None)
                    except Exception as e:
                        self._toast(f"Rename failed: {e}")
                    self.refresh()
        dialog.connect("response", on_resp)
        dialog.present()

    # ══ BULK RENAME · GAP-902 ════════════════════════════════════════════
    #
    # Renaming twenty photographs one dialog at a time is the gap; the
    # feature that closes it is not the renaming, it is the PREVIEW. A batch
    # rename you cannot inspect before it runs is one nobody sane will use
    # on files they care about, so the list of "old → new" is recomputed on
    # every keystroke and the Rename button is dead whenever that list is
    # not safe to apply.
    #
    # Two patterns, because between them they are what people actually ask
    # for: find-and-replace inside the existing names, and a base name with
    # numbering. Anything cleverer (regex, EXIF dates, case folding) is a
    # different feature with a different UI, and half-building it here would
    # make the preview harder to read for the two cases that matter.
    #
    # THREE THINGS IT REFUSES, rather than doing something surprising:
    #   · a name that collides with another file in the batch;
    #   · a name that collides with a file already on disk that is NOT part
    #     of the batch — the batch's own members are allowed to swap names;
    #   · an empty name, or one containing a slash.
    # In all three the button is insensitive and the offending row says why.
    # Nothing is renamed and then apologised for.

    @staticmethod
    def _bulk_targets(names: list, mode: str, find: str, repl: str,
                      base: str) -> list:
        """The new name for each old name, in order. Pure, and tested as such.

        Split out with no widgets in it on purpose: this is the part that
        can be wrong in a way that loses somebody's files, so it is the part
        the proof drives directly rather than through a dialog.

        Numbering pads to the width of the batch, so twenty files come out
        01…20 and sort in a file manager the way they were numbered. The
        extension is carried over from the original — a template rename that
        silently drops `.jpg` is a rename that breaks every one of them.
        """
        out = []
        width = max(1, len(str(len(names))))
        for i, name in enumerate(names, start=1):
            if mode == "replace":
                out.append(name.replace(find, repl) if find else name)
            elif not base:
                out.append(name)
            else:
                # `partition` and not `rsplit`, so "archive.tar.gz" keeps
                # "tar.gz" — pathlib's `.suffix` would call that ".gz" and
                # bake ".tar" into the new stem. The leading dot of a
                # dotfile is skipped first, or ".bashrc" would be read as an
                # empty stem with the extension "bashrc".
                lead = "." if name.startswith(".") else ""
                _stem, dot, ext = name[len(lead):].partition(".")
                out.append("%s %0*d%s%s" % (base, width, i, dot, ext))
        return out

    @staticmethod
    def _bulk_problems(olds: list, news: list, folder: Path) -> list:
        """"" for a fine row, or the reason it cannot be applied.

        `folder` is read once per call rather than per row: a directory with
        4,000 entries would otherwise be stat-ed 4,000 times on every
        keystroke in the entry box.
        """
        try:
            existing = {p.name for p in folder.iterdir()}
        except OSError:
            existing = set()
        batch = set(olds)
        seen = {}
        problems = []
        for old, new in zip(olds, news):
            if not new.strip():
                problems.append("a name cannot be empty")
            elif "/" in new:
                problems.append("a name cannot contain “/”")
            elif new in seen and seen[new] != old:
                problems.append("two files would be called “%s”" % new)
            elif new != old and new in existing and new not in batch:
                problems.append("“%s” already exists here" % new)
            else:
                problems.append("")
            seen[new] = old
        return problems

    def _bulk_rename(self, sel: list) -> None:
        folder = self.path
        olds = [p.name for p in sel]

        dialog = Adw.MessageDialog.new(
            self.parent_win, "Rename %d items" % len(sel), None)
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("go", "Rename")
        dialog.set_response_appearance("go", Adw.ResponseAppearance.SUGGESTED)
        dialog.set_close_response("cancel")
        dialog.set_default_response("cancel")

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.set_margin_top(6); box.set_margin_bottom(6)
        box.set_margin_start(12); box.set_margin_end(12)

        rb_replace = Gtk.CheckButton(label="Find and replace text")
        rb_number = Gtk.CheckButton(label="Rename with a name and a number")
        rb_number.set_group(rb_replace)
        rb_replace.set_active(True)
        box.append(rb_replace)

        row_find = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        e_find = Gtk.Entry(); e_find.set_placeholder_text("Find")
        e_repl = Gtk.Entry(); e_repl.set_placeholder_text("Replace with")
        e_find.set_hexpand(True); e_repl.set_hexpand(True)
        row_find.append(e_find); row_find.append(e_repl)
        box.append(row_find)

        box.append(rb_number)
        e_base = Gtk.Entry()
        e_base.set_placeholder_text("Name, e.g. “vacation”")
        box.append(e_base)

        preview = Gtk.Label(xalign=0)
        preview.add_css_class("monospace")
        preview.set_selectable(True)
        scroller = Gtk.ScrolledWindow()
        scroller.set_min_content_height(180)
        scroller.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        scroller.set_child(preview)
        box.append(scroller)

        note = Gtk.Label(xalign=0)
        note.add_css_class("dim-label")
        note.set_wrap(True)
        box.append(note)
        dialog.set_extra_child(box)

        state = {"news": list(olds)}

        def recompute(*_a):
            mode = "replace" if rb_replace.get_active() else "number"
            news = self._bulk_targets(
                olds, mode, e_find.get_text(), e_repl.get_text(),
                e_base.get_text().strip())
            problems = self._bulk_problems(olds, news, folder)
            state["news"] = news
            lines = []
            # Capped display, uncapped checking. Painting 4,000 rows into a
            # label on every keystroke is what would make this feel broken;
            # the SAFETY check above still ran over every single one, and
            # the count below says so.
            for old, new, why in list(zip(olds, news, problems))[:60]:
                if why:
                    lines.append("%s  ✗  %s" % (old, why))
                elif new == old:
                    lines.append("%s  ·  unchanged" % old)
                else:
                    lines.append("%s  →  %s" % (old, new))
            if len(olds) > 60:
                lines.append("… and %d more" % (len(olds) - 60))
            preview.set_text("\n".join(lines))
            bad = sum(1 for w in problems if w)
            changed = sum(1 for o, n in zip(olds, news) if o != n)
            if bad:
                note.set_text("%d name%s cannot be used — nothing will be "
                              "renamed until they are fixed"
                              % (bad, "" if bad == 1 else "s"))
            elif not changed:
                note.set_text("Nothing would change yet")
            else:
                note.set_text("%d file%s will be renamed"
                              % (changed, "" if changed == 1 else "s"))
            dialog.set_response_enabled("go", bad == 0 and changed > 0)

        for w in (e_find, e_repl, e_base):
            w.connect("changed", recompute)
        for w in (rb_replace, rb_number):
            w.connect("toggled", recompute)
        recompute()

        def on_resp(_d, resp):
            if resp == "go":
                self._bulk_rename_now(sel, state["news"])
        dialog.connect("response", on_resp)
        dialog.present()

    @staticmethod
    def _apply_renames(moves: list) -> tuple:
        """Perform [(src, dst), …] in TWO PHASES, via temporary names.

        Renaming A→B while B→C, or A→B while B→A, cannot be done in one pass
        in ANY order: whichever goes first lands on a name still in use. So
        every source first becomes a unique temporary in its own directory,
        and only then takes its final name. Phase two is therefore a set of
        renames onto names that are provably free of the batch's own
        members.

        Returns (done, failed) where `done` is [(now_at, was), …] — already
        in the shape the undo stack wants.

        ⛔ PHASE TWO STILL CHECKS FOR A DESTINATION. `os.rename` overwrites
           silently, and "the preview said it was clear" is a statement
           about the folder as it was several keystrokes ago. A file that
           appeared in between must not be destroyed by a rename, so that
           one member is rolled back and reported instead.
        """
        tmp_pairs = []
        try:
            for i, (src, _dst) in enumerate(moves):
                tmp = src.with_name(".nyxus-rename-%d-%d" % (os.getpid(), i))
                os.rename(src, tmp)
                tmp_pairs.append(tmp)
        except OSError as e:
            # Phase one failed. Everything already moved goes straight back;
            # nothing has taken a final name yet, so this restores exactly
            # the state we started in.
            for tmp, (src, _dst) in zip(tmp_pairs, moves):
                try:
                    os.rename(tmp, src)
                except OSError:
                    log.error("bulk rename rollback failed for %s", tmp)
            raise OSError(str(e))
        done, failed = [], []
        for tmp, (src, dst) in zip(tmp_pairs, moves):
            try:
                if os.path.lexists(dst):
                    raise OSError("%s already exists" % dst.name)
                os.rename(tmp, dst)
                done.append((dst, src))
            except OSError as e:
                log.warning("bulk rename %s -> %s: %s", src, dst, e)
                try:
                    os.rename(tmp, src)
                except OSError:
                    log.error("could not restore %s to %s", tmp, src)
                failed.append(src.name)
        return done, failed

    def _bulk_rename_now(self, sel: list, news: list) -> None:
        """Apply the batch, and put it on the undo stack as ONE entry.

        `_undo`'s docstring says rename is "one keystroke to reverse by
        hand", and for a single file that is true; for twenty it is twenty
        keystrokes and the reasoning does not carry over. So the batch is
        undoable and a single rename is still not.
        """
        moves = [(p, p.with_name(new))
                 for p, new in zip(sel, news) if p.name != new]
        if not moves:
            return
        try:
            done, failed = self._apply_renames(moves)
        except OSError as e:
            self._toast(f"Rename failed, nothing was changed: {e}")
            self.refresh()
            return
        if done:
            self.undo_stack.append(("rename", done))
        if failed:
            self._toast("Renamed %d; %d failed (%s)"
                        % (len(done), len(failed), failed[0]))
        else:
            self._toast("Renamed %d item(s) — Ctrl+Z undoes the batch"
                        % len(done))
        self.refresh()

    def _copy_selected(self, op: str) -> None:
        self.clipboard_paths = self._selected_paths()
        self.clipboard_op = op
        if not self.clipboard_paths:
            return
        offer_copied_files(op, self.clipboard_paths)
        self._toast(
            f"{'Cut' if op == 'cut' else 'Copied'} "
            f"{len(self.clipboard_paths)} item(s)")

    def _paste_clipboard(self) -> None:
        if self._paste_inflight:
            return
        self._paste_inflight = True
        display = Gdk.Display.get_default()
        if display is None:
            self._paste_finish(None, None)
            return
        try:
            display.get_clipboard().read_async(
                [GNOME_COPIED_FILES, URI_LIST_MIME],
                GLib.PRIORITY_DEFAULT,
                None,
                self._on_os_clipboard_read,
            )
        except Exception as e:
            log.debug("clipboard read_async: %s", e)
            self._paste_finish(None, None)

    def _on_os_clipboard_read(self, clipboard, result) -> None:
        mime = None
        text = None
        try:
            stream, mime = clipboard.read_finish(result)
            if stream is not None:
                text = _gio_stream_utf8(stream)
        except Exception as e:
            log.debug("clipboard read_finish: %s", e)
        self._paste_finish(mime, text)

    def _paste_finish(self, mime: Optional[str], text: Optional[str]) -> None:
        parsed: Optional[tuple[str, list[Path]]] = None
        if text:
            if (mime or "") == URI_LIST_MIME:
                parsed = parse_uri_list(text)
            else:
                parsed = parse_gnome_copied_files(text)
                if not parsed[1]:
                    parsed = parse_uri_list(text)
            if parsed is not None and not parsed[1]:
                parsed = None
        if parsed is None:
            parsed = read_copied_files_wl_paste()
        if parsed is None and self.clipboard_paths:
            parsed = (self.clipboard_op, list(self.clipboard_paths))
        self._paste_inflight = False
        if not parsed or not parsed[1]:
            return
        op, paths = parsed
        if op == "cut":
            self.clipboard_paths = []
            self.clipboard_op = "copy"
            clear_os_cut_clipboard()
        self.parent_win.queue_transfers(paths, op, self.path)

    def _toast(self, msg: str) -> None:
        try:
            self.parent_win.toast(msg)
        except Exception:
            log.warning(msg)


# ---------- main window ----------
class FilesWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application, paths: list[Path],
                 pane_b: Optional[list[Path]] = None, dual: bool = False,
                 a_sel: int = 0, b_sel: int = 0) -> None:
        super().__init__(application=app)
        self.set_title("Files")
        self.set_default_size(1120, 740)
        self.show_hidden = False
        # TRK-3735. Wayland's `Gtk.DropTarget` "motion"/"drop" signals hand
        # back only (x, y) — there is no modifier-state argument, because a
        # drag-and-drop operation is not the same event stream as a key or
        # button press. So "is Ctrl down right now" (drag = move, Ctrl+drag
        # = copy) has nowhere to come from except watching the key directly,
        # here at the window, same as every other "which modifier is held"
        # question in this app already has to be answered.
        self._ctrl_held = False
        self._build_ui(paths, pane_b or [], dual, a_sel, b_sel)

    def _build_ui(self, paths: list[Path], pane_b: list[Path],
                 dual: bool, a_sel: int, b_sel: int) -> None:
        # Do NOT set_content(toolbar) here. The toast overlay below takes
        # `toolbar` as its child, and Adw.ToastOverlay.set_child() asserts the
        # child is unparented. Parenting it to the window first made that
        # assertion fail, leaving the overlay empty — and the window that got
        # mapped had no content at all.
        toolbar = Adw.ToolbarView()

        header = Adw.HeaderBar()
        word = Gtk.Label(label="Files")
        word.add_css_class("files-wordmark")
        header.set_title_widget(word)
        toolbar.add_top_bar(header)

        # new tab button
        btn_new_tab = Gtk.Button.new_from_icon_name("tab-new-symbolic")
        btn_new_tab.set_tooltip_text("New tab (Ctrl+T)")
        btn_new_tab.add_css_class("files-tool")
        btn_new_tab.connect("clicked", lambda *_: self._new_tab(HOME))
        header.pack_start(btn_new_tab)

        btn_dual = Gtk.ToggleButton()
        btn_dual.set_icon_name("view-dual-symbolic")
        btn_dual.set_tooltip_text("Second pane (F3)")
        btn_dual.add_css_class("files-tool")
        btn_dual.connect("toggled", self._on_dual_toggled)
        header.pack_start(btn_dual)
        self._btn_dual = btn_dual

        # split view
        split = Adw.NavigationSplitView()
        # 268 so Recent filenames fit; still a rail, not a second pane.
        split.set_max_sidebar_width(268)
        split.set_min_sidebar_width(196)
        toolbar.set_content(split)

        # sidebar — Places + Devices first, then Network (GAP-907), then
        # Recent / Frequent on the same rail (GAP-905). Not Media's
        # Home/Songs/Mixes.
        sidebar_page = Adw.NavigationPage()
        sidebar_page.set_title("Places")
        sidebar_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        sidebar_box.add_css_class("places-rail")
        sidebar_box.set_vexpand(True)
        # NO ScrolledWindow, and this is the second time that has been decided.
        #
        # The original reason (owner 08-20) was an overlay scrollbar that reads
        # as empty glass and is too small to grab. When the rail grew past the
        # window height I wrapped it in one anyway — and it collapsed the whole
        # layout: the rail showed two rows, the toolbar crushed against the top
        # and the file pane went empty. Owner: "the left side menu is little
        # when you scroll it show only one ... i should havent to scroll it
        # should just be the menu then on toip its all smashed togther".
        #
        # So the rail does not scroll, and the height problem is solved where
        # it actually comes from — HOW MANY ROWS the rail offers (see
        # DISCOVERED_CAP). A rail that does not fit is a rail with too much in
        # it, not a rail that needs a scrollbar bolted on.
        sidebar_page.set_child(sidebar_box)

        sidebar_box.append(self._place_head("PLACES"))
        places = Gtk.ListBox()
        places.set_selection_mode(Gtk.SelectionMode.SINGLE)
        places.add_css_class("navigation-sidebar")
        places.add_css_class("places-list")
        places.connect("row-activated", self._on_sidebar_activate)
        sidebar_box.append(places)
        for bm in standard_bookmarks():
            places.append(self._place_row(bm.icon, bm.label, bm.path))

        devices = Gtk.ListBox()
        devices.set_selection_mode(Gtk.SelectionMode.SINGLE)
        devices.add_css_class("navigation-sidebar")
        devices.add_css_class("places-list")
        devices.connect("row-activated", self._on_sidebar_activate)
        mounted = 0
        self._volmon = None
        try:
            self._volmon = Gio.VolumeMonitor.get()
            for mount in self._volmon.get_mounts():
                root = mount.get_root()
                p = root.get_path() if root else None
                if not p:
                    continue
                devices.append(self._place_row(
                    "drive-removable-media", mount.get_name(), Path(p)))
                mounted += 1
        except Exception as e:
            log.debug("mount enumeration failed: %s", e)
        if mounted:
            sidebar_box.append(self._place_head("DEVICES"))
            sidebar_box.append(devices)

        sidebar_box.append(self._place_head("NETWORK"))
        self._net_list = Gtk.ListBox()
        self._net_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self._net_list.add_css_class("navigation-sidebar")
        self._net_list.add_css_class("places-list")
        self._net_list.connect("row-activated", self._on_sidebar_activate)
        sidebar_box.append(self._net_list)

        self._recent_head = self._place_head("RECENT")
        self._recent_list = Gtk.ListBox()
        self._recent_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self._recent_list.add_css_class("navigation-sidebar")
        self._recent_list.add_css_class("places-list")
        self._recent_list.connect("row-activated", self._on_sidebar_activate)
        sidebar_box.append(self._recent_head)
        sidebar_box.append(self._recent_list)

        self._frequent_head = self._place_head("FREQUENT")
        self._frequent_list = Gtk.ListBox()
        self._frequent_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self._frequent_list.add_css_class("navigation-sidebar")
        self._frequent_list.add_css_class("places-list")
        self._frequent_list.connect("row-activated", self._on_sidebar_activate)
        sidebar_box.append(self._frequent_head)
        sidebar_box.append(self._frequent_list)

        self._visits = _load_visits()
        self._rf_src = 0
        self._net_src = 0
        self._net_token = 0
        self._session_src = 0
        self._session_ready = False
        self._session_frozen = False
        try:
            self._recent_mgr = Gtk.RecentManager.get_default()
            self._recent_mgr.connect("changed",
                                     lambda *_a: self._queue_rf_refresh())
        except Exception as e:
            log.debug("RecentManager: %s", e)
            self._recent_mgr = None
        if self._volmon is not None:
            for sig in ("mount-added", "mount-removed", "mount-changed"):
                try:
                    self._volmon.connect(
                        sig, lambda *_a: self._queue_net_refresh())
                except Exception:
                    pass
        self.connect("map", self._on_win_map)
        self.connect("notify::is-active", self._on_win_active)
        self._refresh_recent_frequent()
        self._refresh_network()

        split.set_sidebar(sidebar_page)

        # content: TWO tab views in a paned — dual-pane navigation, which
        # SPEC §2 names for Files by name. The second pane is hidden until
        # asked for, so a single-pane user never pays for it.
        #
        # `self.tab_view` stays the name of the ACTIVE pane's view, because
        # every existing method (_new_tab, _on_tab_close, _on_sidebar_activate,
        # _on_key, the toast handlers) already reads that attribute. Rebinding
        # it on focus change was much less invasive than threading a pane
        # argument through all of them.
        content_page = Adw.NavigationPage()
        content_page.set_title("Files")
        self.panes = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self.panes.set_wide_handle(True)
        content_page.set_child(self.panes)

        self.view_a, box_a = self._make_pane()
        self.view_b, box_b = self._make_pane()
        self.panes.set_start_child(box_a)
        self.panes.set_end_child(box_b)
        self.panes.set_resize_start_child(True)
        self.panes.set_resize_end_child(True)
        box_b.set_visible(False)              # single pane until F3
        self.dual = False
        self.tab_view = self.view_a
        split.set_content(content_page)

        # toast overlay. Transfer bar (GAP-903) sits under the chrome so a
        # copy cannot freeze the window with no way to pause it.
        column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        # ⚠ THE WINDOW WAS 43% TALLER THAN ITS OWN CONTENTS. TRK-3919.
        # `Gtk.Box.append` does not expand what it is given, so the
        # ToolbarView — which holds the rail, the toolbar, the file pane
        # and the status band, i.e. the entire app — took only its NATURAL
        # height and everything below it was bare window ground. Probed on
        # the caged render: the window allocated 1280x720 and its content
        # stopped at y=408, so 312 px (43% of the window) held nothing at
        # all, with the rail's own seam ending in mid-air where it stopped.
        #
        # No lane could have seen this by reading CSS: every rule in this
        # file was correct and was being applied to widgets that were not
        # there. It is one line, and it is the single largest contributor
        # to this window scoring the worst near-void fraction in the build.
        toolbar.set_vexpand(True)
        column.append(toolbar)
        self._xfer_bar = self._build_xfer_bar()
        column.append(self._xfer_bar)
        self.toast_overlay = Adw.ToastOverlay()
        self.toast_overlay.set_child(column)
        self._look_host = Gtk.Overlay()
        self._look_host.set_child(self.toast_overlay)
        self._look_layer = self._build_look_layer()
        self._look_host.add_overlay(self._look_layer)
        self.set_content(self._look_host)

        # initial tabs (GAP-909). Restore pane B before flipping dual
        # so F3 does not clone pane A's current folder as a dummy tab.
        for p in paths:
            self._new_tab(p)
        if self.view_a.get_n_pages() == 0:
            self._new_tab(HOME)
        self._select_nth(self.view_a, a_sel)
        if dual and pane_b:
            self.tab_view = self.view_b
            for p in pane_b:
                self._new_tab(p)
            self.tab_view = self.view_a
            self._select_nth(self.view_b, b_sel)
            if self.view_b.get_n_pages() > 0:
                self.dual = True
                end = self.panes.get_end_child()
                if end is not None:
                    end.set_visible(True)
                btn = getattr(self, "_btn_dual", None)
                if btn is not None:
                    btn.handler_block_by_func(self._on_dual_toggled)
                    btn.set_active(True)
                    btn.handler_unblock_by_func(self._on_dual_toggled)
                self.panes.set_position(max(300, 560))

        self.connect("close-request", self._on_close_request)
        self._session_ready = True

        self._xfer_q: queue.Queue = queue.Queue()
        self._xfer_pause = threading.Event()
        self._xfer_pause.set()
        self._xfer_cancel = threading.Event()
        self._xfer_current: Optional[str] = None
        self._xfer_done = 0
        self._xfer_total = 0
        self._xfer_pending = 0
        threading.Thread(target=self._xfer_worker, name="files-xfer",
                         daemon=True).start()

        # window-level shortcuts
        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)
        look_keys = Gtk.EventControllerKey()
        look_keys.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        look_keys.connect("key-pressed", self._on_look_key)
        self.add_controller(look_keys)

        # TRK-3735 Ctrl tracker for drag-and-drop — see the comment on
        # `self._ctrl_held` in `__init__`. A separate controller rather than
        # folding this into `keys` above: that one's handlers return True to
        # CONSUME a shortcut, and a modifier tracker must never consume a
        # press (Ctrl+something else would stop reaching every other
        # controller), so it gets its own that always returns False.
        mod_keys = Gtk.EventControllerKey()
        mod_keys.connect("key-pressed", self._on_modifier_key, True)
        mod_keys.connect("key-released", self._on_modifier_key, False)
        self.add_controller(mod_keys)

    def look_is_open(self) -> bool:
        layer = getattr(self, "_look_layer", None)
        return layer is not None and layer.get_visible()

    def _build_look_layer(self) -> Gtk.Widget:
        self._look_token = 0
        self._look_path = None
        self._look_info = None
        self._look_tab = None
        self._look_kind = None

        scrim = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        scrim.add_css_class("files-look-scrim")
        scrim.set_hexpand(True)
        scrim.set_vexpand(True)
        scrim.set_visible(False)
        scrim.set_focusable(True)

        click = Gtk.GestureClick()
        click.connect("pressed", self._on_look_scrim)
        scrim.add_controller(click)

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        card.add_css_class("files-look-card")
        card.set_hexpand(True)
        card.set_vexpand(True)
        card.set_margin_top(32)
        card.set_margin_bottom(32)
        card.set_margin_start(48)
        card.set_margin_end(48)
        eat = Gtk.GestureClick()
        eat.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)

        def _eat(_g, _n, _x, _y):
            eat.set_state(Gtk.EventSequenceState.CLAIMED)

        eat.connect("pressed", _eat)
        card.add_controller(eat)

        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        head.set_margin_start(14)
        head.set_margin_end(10)
        head.set_margin_top(10)
        kicker = Gtk.Label(label="LOOK", xalign=0)
        kicker.add_css_class("files-look-kicker")
        title = Gtk.Label(xalign=0, hexpand=True)
        title.add_css_class("files-look-title")
        title.set_ellipsize(3)
        close = Gtk.Button.new_from_icon_name("window-close-symbolic")
        close.add_css_class("files-look-close")
        close.set_has_frame(False)
        close.set_tooltip_text("Close (Esc)")
        close.connect("clicked", lambda *_: self.close_look())
        head.append(kicker)
        head.append(title)
        head.append(close)
        card.append(head)
        self._look_title = title

        stage = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        stage.add_css_class("files-look-stage")
        stage.set_hexpand(True)
        stage.set_vexpand(True)
        stage.set_margin_start(12)
        stage.set_margin_end(12)
        card.append(stage)
        self._look_stage = stage

        foot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        foot.set_margin_start(14)
        foot.set_margin_end(12)
        foot.set_margin_bottom(10)
        hint = Gtk.Label(label="Esc or Space to close", xalign=0, hexpand=True)
        hint.add_css_class("files-look-hint")
        open_btn = Gtk.Button(label="Open")
        open_btn.add_css_class("files-look-open")
        open_btn.connect("clicked", lambda *_: self._look_activate())
        foot.append(hint)
        foot.append(open_btn)
        card.append(foot)
        self._look_hint = hint
        self._look_open_btn = open_btn

        scrim.append(card)
        self._look_card = card
        return scrim

    def _on_look_scrim(self, _g, _n, x, y) -> None:
        card = getattr(self, "_look_card", None)
        layer = getattr(self, "_look_layer", None)
        if card is None or layer is None:
            return
        ok, cx, cy = card.translate_coordinates(layer, 0, 0)
        if not ok:
            return
        if cx <= x <= cx + card.get_width() and cy <= y <= cy + card.get_height():
            return
        self.close_look()

    def _on_look_key(self, _ctrl, keyval, _keycode, _state) -> bool:
        if not self.look_is_open():
            return False
        if keyval in (Gdk.KEY_Escape, Gdk.KEY_space, Gdk.KEY_KP_Space):
            self.close_look()
            return True
        if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self._look_activate()
            return True
        return False

    def _look_clear_stage(self) -> None:
        child = self._look_stage.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self._look_stage.remove(child)
            child = nxt

    def _look_busy(self, msg: str) -> None:
        self._look_clear_stage()
        lbl = Gtk.Label(label=msg)
        lbl.add_css_class("dim-label")
        lbl.set_vexpand(True)
        lbl.set_valign(Gtk.Align.CENTER)
        self._look_stage.append(lbl)

    def _look_message(self, msg: str) -> None:
        self._look_busy(msg)

    def _look_picture(self, pb: GdkPixbuf.Pixbuf) -> None:
        self._look_clear_stage()
        tex = Gdk.Texture.new_for_pixbuf(pb)
        pic = Gtk.Picture.new_for_paintable(tex)
        pic.set_can_shrink(True)
        pic.set_content_fit(Gtk.ContentFit.CONTAIN)
        pic.set_hexpand(True)
        pic.set_vexpand(True)
        sc = Gtk.ScrolledWindow()
        sc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(pic)
        sc.set_hexpand(True)
        sc.set_vexpand(True)
        self._look_stage.append(sc)

    def _look_caption(self, text: str) -> None:
        self._look_hint.set_text(text)

    def _look_idle(self, token: int, fn, *args) -> None:
        def go():
            if token != self._look_token or not self.look_is_open():
                return False
            fn(*args)
            return False
        GLib.idle_add(go)

    def open_look(self, tab: "FilesTab", path: Path,
                  info: Gio.FileInfo) -> None:
        self._look_token += 1
        token = self._look_token
        self._look_path = path
        self._look_info = info
        self._look_tab = weakref.ref(tab)
        kind = look_kind(path, info)
        self._look_kind = kind
        name = info.get_display_name() or path.name or location_text(path)
        self._look_title.set_text(name)
        self._look_layer.set_visible(True)
        self._look_busy("Loading…")
        self._look_open_btn.set_visible(True)
        if kind == "folder":
            self._look_open_btn.set_label("Open folder")
            self._look_caption("Esc or Space to close · Open folder enters it")
            self._look_fill_folder(path, tab)
            self._look_layer.grab_focus()
            return
        if kind == "video":
            self._look_open_btn.set_label("Play")
            self._look_caption(
                "Still only — Play opens the default player (mpv). "
                "Esc or Space to close")
        elif kind == "pdf":
            self._look_open_btn.set_label("Open in Reader")
            self._look_caption(
                "Page 1 · Open in Reader for the rest. Esc or Space to close")
        elif kind == "image":
            self._look_open_btn.set_label("Open")
            self._look_caption("Esc or Space to close")
        elif kind == "text":
            self._look_open_btn.set_label("Open")
            self._look_caption("Esc or Space to close")
        else:
            self._look_open_btn.set_label("Open")
            self._look_caption("No in-window preview for this type. "
                               "Esc or Space to close")
        local = look_local_path(path)
        if kind in ("image", "video", "pdf", "text") and local is None:
            self._look_message(
                "This location has no local path — Open it instead.")
            self._look_layer.grab_focus()
            return
        if kind == "image":
            self._look_submit_image(token, local, path, info)
        elif kind == "pdf":
            self._look_submit_pdf(token, local, path, info)
        elif kind == "text":
            self._look_submit_text(token, local, path)
        elif kind == "video":
            self._look_submit_video(token, local, path, info)
        else:
            self._look_fill_other(path, info)
        self._look_layer.grab_focus()

    def close_look(self) -> None:
        if not self.look_is_open():
            return
        self._look_token += 1
        self._look_layer.set_visible(False)
        self._look_clear_stage()
        self._look_path = None
        self._look_info = None
        self._look_tab = None
        self._look_kind = None

    def _look_activate(self) -> None:
        path = self._look_path
        info = self._look_info
        tabref = self._look_tab
        if path is None or info is None or tabref is None:
            return
        tab = tabref()
        if tab is None:
            self.close_look()
            return
        self.close_look()
        tab._open_path(path, info)

    def _look_submit_image(self, token: int, local: Path, path: Path,
                           info: Gio.FileInfo) -> None:
        def work():
            pb = look_load_image(local)
            if pb is None:
                pb = look_still(local, info)
            self._look_idle(token, self._look_on_image, pb, path, info)
        _thumb_pool().submit(work)

    def _look_on_image(self, pb, path: Path, info: Gio.FileInfo) -> None:
        if pb is not None:
            self._look_picture(pb)
            return
        self._look_fill_other(path, info)
        self._look_caption(
            "Could not decode this image. Open it in Viewer. "
            "Esc or Space to close")

    def _look_submit_pdf(self, token: int, local: Path, path: Path,
                         info: Gio.FileInfo) -> None:
        def work():
            pb, err = look_pdf_first_page(local)
            still = None
            if pb is None:
                still = look_still(local, info)
            self._look_idle(token, self._look_on_pdf, pb, err, still,
                            path, info)
        _thumb_pool().submit(work)

    def _look_on_pdf(self, pb, err, still, path: Path,
                     info: Gio.FileInfo) -> None:
        if pb is not None:
            self._look_picture(pb)
            return
        if still is not None:
            self._look_picture(still)
            why = err or "first page could not be rendered"
            self._look_caption(
                f"{why} — thumbnail only. Open in Reader. "
                "Esc or Space to close")
            return
        self._look_message(
            (err or "This PDF cannot be previewed here")
            + "\nOpen in Reader.")

    def _look_submit_text(self, token: int, local: Path, path: Path) -> None:
        def work():
            status, text, truncated = look_read_text(local)
            self._look_idle(token, self._look_on_text, status, text,
                            truncated, path)
        _thumb_pool().submit(work)

    def _look_on_text(self, status: str, text: str, truncated: bool,
                      path: Path) -> None:
        if status == "error":
            self._look_message(f"Could not read this file: {text}")
            return
        if status == "binary":
            self._look_message(
                "This file looks binary — Open it in its app.")
            return
        self._look_clear_stage()
        lang = look_language(path)
        if HAVE_SOURCE and GtkSource is not None:
            buf = GtkSource.Buffer()
            buf.set_text(text)
            if lang is not None:
                buf.set_language(lang)
                buf.set_highlight_syntax(True)
            try:
                sm = GtkSource.StyleSchemeManager.get_default()
                sch = sm.get_scheme("Adwaita-dark") or sm.get_scheme(
                    "classic-dark")
                if sch:
                    buf.set_style_scheme(sch)
            except Exception:
                pass
            view = GtkSource.View.new_with_buffer(buf)
            view.set_monospace(True)
            view.set_show_line_numbers(True)
            view.set_highlight_current_line(False)
        else:
            buf = Gtk.TextBuffer()
            buf.set_text(text)
            view = Gtk.TextView.new_with_buffer(buf)
            view.set_monospace(True)
        view.set_editable(False)
        view.set_cursor_visible(False)
        view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        view.set_left_margin(12)
        view.set_right_margin(12)
        view.set_top_margin(8)
        view.set_bottom_margin(8)
        sc = Gtk.ScrolledWindow()
        sc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(view)
        sc.set_hexpand(True)
        sc.set_vexpand(True)
        self._look_stage.append(sc)
        extra = " · first 64 KB" if truncated else ""
        self._look_caption(f"Esc or Space to close{extra}")

    def _look_submit_video(self, token: int, local: Path, path: Path,
                           info: Gio.FileInfo) -> None:
        def work():
            pb = look_still(local, info)
            self._look_idle(token, self._look_on_video, pb, path, info)
        _thumb_pool().submit(work)

    def _look_on_video(self, pb, path: Path, info: Gio.FileInfo) -> None:
        if pb is not None:
            self._look_picture(pb)
            return
        self._look_fill_other(path, info)
        self._look_caption(
            "No still for this video. Play opens mpv. Esc or Space to close")

    def _look_fill_other(self, path: Path, info: Gio.FileInfo) -> None:
        self._look_clear_stage()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_valign(Gtk.Align.CENTER)
        box.set_halign(Gtk.Align.CENTER)
        box.set_vexpand(True)
        img = Gtk.Image()
        img.set_pixel_size(96)
        try:
            if info.get_icon():
                img.set_from_gicon(info.get_icon())
            else:
                img.set_from_icon_name("text-x-generic")
        except Exception:
            img.set_from_icon_name("text-x-generic")
        box.append(img)
        mime = info.get_content_type() or "unknown type"
        size = human_size(info)
        lbl = Gtk.Label(label=f"{mime}  ·  {size}")
        lbl.add_css_class("dim-label")
        box.append(lbl)
        self._look_stage.append(box)

    def _look_fill_folder(self, path: Path, tab: "FilesTab") -> None:
        names: list[tuple[str, bool]] = []
        total = 0
        try:
            gfile = gfile_for(path)
            attrs = ("standard::display-name,standard::name,standard::type")
            enumerator = gfile.enumerate_children(
                attrs, Gio.FileQueryInfoFlags.NONE, None)
            hidden = tab.parent_win.show_hidden
            capped = False
            while True:
                try:
                    inf = enumerator.next_file(None)
                except Exception:
                    break
                if inf is None:
                    break
                name = inf.get_name() or ""
                if name.startswith(".") and not hidden:
                    continue
                total += 1
                if len(names) >= LOOK_FOLDER_CAP:
                    capped = True
                    break
                label = inf.get_display_name() or name
                is_dir = inf.get_file_type() in _FOLDERISH
                names.append((label, is_dir))
        except Exception as e:
            self._look_message(f"Could not list this folder: {e}")
            return
        if not names and total == 0:
            self._look_message("This folder is empty.")
            return
        names.sort(key=lambda t: (not t[1], t[0].lower()))
        self._look_clear_stage()
        sc = Gtk.ScrolledWindow()
        sc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        sc.set_hexpand(True)
        sc.set_vexpand(True)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        box.set_margin_start(14)
        box.set_margin_end(14)
        box.set_margin_top(10)
        box.set_margin_bottom(10)
        for label, is_dir in names:
            line = (label + "/") if is_dir else label
            row = Gtk.Label(label=line, xalign=0)
            row.add_css_class("files-look-folder")
            if not is_dir:
                row.add_css_class("dim-label")
            row.set_ellipsize(3)
            box.append(row)
        if capped:
            more = Gtk.Label(label="… and more", xalign=0)
            more.add_css_class("dim-label")
            box.append(more)
        sc.set_child(box)
        self._look_stage.append(sc)

    def _place_head(self, text: str) -> Gtk.Label:
        lbl = Gtk.Label(label=text, xalign=0)
        lbl.add_css_class("place-head")
        lbl.set_margin_start(14)
        lbl.set_margin_end(8)
        lbl.set_margin_top(14)
        lbl.set_margin_bottom(4)
        return lbl

    def _place_row(self, icon: str, label: str, dest: Path, *,
                   kind: str = "place", gicon=None) -> Gtk.ListBoxRow:
        row = Gtk.ListBoxRow()
        row.add_css_class("place-row")
        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        box.set_margin_start(8)
        box.set_margin_end(8)
        box.set_margin_top(5)
        box.set_margin_bottom(5)
        if gicon is not None:
            ico = Gtk.Image.new_from_gicon(gicon)
        else:
            ico = _quiet_place_image(icon)
        ico.set_pixel_size(18)
        ico.add_css_class("place-icon")
        name = Gtk.Label(label=label, xalign=0, hexpand=True)
        name.set_ellipsize(3)
        box.append(ico)
        box.append(name)
        row.set_child(box)
        row._path = dest
        row._kind = kind
        row.set_tooltip_text(location_text(dest))
        return row

    def _hint_row(self, text: str) -> Gtk.ListBoxRow:
        row = Gtk.ListBoxRow()
        row.add_css_class("place-row")
        lbl = Gtk.Label(label=text, xalign=0)
        lbl.add_css_class("dim-label")
        lbl.set_ellipsize(3)
        lbl.set_wrap(True)
        lbl.set_max_width_chars(28)
        lbl.set_margin_start(12)
        lbl.set_margin_end(8)
        lbl.set_margin_top(4)
        lbl.set_margin_bottom(4)
        row.set_child(lbl)
        row._kind = "hint"
        row._path = NETWORK_ROOT
        row.set_tooltip_text("Type smb:// or nfs:// in the path bar")
        return row

    def _on_win_map(self, *_a) -> None:
        self._queue_rf_refresh()
        self._queue_net_refresh()

    def _on_win_active(self, *_a) -> None:
        if self.is_active():
            self._queue_rf_refresh()
            self._queue_net_refresh()

    def _queue_rf_refresh(self) -> None:
        if self._rf_src:
            GLib.source_remove(self._rf_src)
        self._rf_src = GLib.timeout_add(150, self._rf_refresh_now)

    def _rf_refresh_now(self) -> bool:
        self._rf_src = 0
        self._refresh_recent_frequent()
        return False

    def _queue_net_refresh(self) -> None:
        if getattr(self, "_net_src", 0):
            GLib.source_remove(self._net_src)
        self._net_src = GLib.timeout_add(150, self._net_refresh_now)

    def _net_refresh_now(self) -> bool:
        self._net_src = 0
        self._refresh_network()
        return False

    def _clear_list(self, box: Gtk.ListBox) -> None:
        try:
            box.remove_all()
            return
        except Exception:
            pass
        child = box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            box.remove(child)
            child = nxt

    def _connected_network_places(self) -> list:
        """Mounted shares with no local path (smb/nfs) from VolumeMonitor."""
        out: list = []
        seen = {NETWORK_ROOT_URI, "network://"}
        vm = getattr(self, "_volmon", None)
        if vm is None:
            return out
        try:
            for mount in vm.get_mounts():
                root = mount.get_root()
                if not root:
                    continue
                if root.get_path():
                    continue
                uri = root.get_uri()
                if not uri or uri in seen:
                    continue
                seen.add(uri)
                gicon = None
                try:
                    gicon = mount.get_icon()
                except Exception:
                    pass
                out.append(("network-server",
                            mount.get_name() or uri,
                            Path(uri), gicon))
        except Exception as e:
            log.debug("network mounts: %s", e)
        return out

    def _paint_network(self, extra: list) -> None:
        self._clear_list(self._net_list)
        self._net_list.append(self._place_row(
            "network-workgroup", "Network", NETWORK_ROOT))
        for icon, label, dest, gicon in extra:
            self._net_list.append(self._place_row(
                icon, label, dest, gicon=gicon))
        # ⚠ NO HINT ROW WHEN THERE IS NOTHING. Owner: "on the bottom of files
        # it says no computer found". On a machine with no discoverable shares
        # that line is PERMANENT — it is not a transient state the user is
        # waiting out, it is a sentence that will be there for ever, saying
        # nothing he can act on.
        #
        # It also costs rows, and on a rail that does not scroll every row is
        # window height. The Network row above stays: it is the way IN, and
        # typing an address is still how you get there — which is what the hint
        # was trying to explain to somebody who had already found it.
        _ = extra

    def _refresh_network(self) -> None:
        extra = self._connected_network_places()
        self._paint_network(extra)
        self._net_token = getattr(self, "_net_token", 0) + 1
        token = self._net_token
        try:
            gf = Gio.File.new_for_uri(NETWORK_ROOT_URI)
        except Exception:
            return
        attrs = ("standard::name,standard::display-name,standard::type,"
                 "standard::target-uri,standard::icon")

        def on_enum(gfile, result):
            if token != self._net_token:
                return
            try:
                enumerator = gfile.enumerate_children_finish(result)
            except Exception as e:
                log.debug("network enumerate: %s", e)
                return
            found = list(extra)
            seen = {location_text(p) for _, _, p, _ in found}
            seen.update({NETWORK_ROOT_URI, "network://"})
            while True:
                try:
                    info = enumerator.next_file(None)
                except Exception:
                    break
                if info is None:
                    break
                child = _child_path_for(NETWORK_ROOT, info)
                uri = location_text(child)
                if uri in seen:
                    continue
                seen.add(uri)
                gicon = None
                try:
                    gicon = info.get_icon()
                except Exception:
                    pass
                label = (info.get_display_name() or info.get_name() or uri)
                found.append(("network-server", label, child, gicon))
            self._paint_network(found)

        try:
            gf.enumerate_children_async(
                attrs, Gio.FileQueryInfoFlags.NONE,
                GLib.PRIORITY_DEFAULT, None, on_enum)
        except Exception as e:
            log.debug("network enumerate async: %s", e)

    def _refresh_recent_frequent(self) -> None:
        recents = collect_recent_files(limit=80)
        shown = recents[:RECENT_CAP]
        self._clear_list(self._recent_list)
        for path, name, gicon in shown:
            self._recent_list.append(self._place_row(
                "document-open-recent", name, path,
                kind="file", gicon=gicon))
        has_recent = bool(shown)
        self._recent_head.set_visible(has_recent)
        self._recent_list.set_visible(has_recent)

        folders = frequent_folders(self._visits, recents=recents,
                                   limit=FREQUENT_CAP)
        self._clear_list(self._frequent_list)
        for dest in folders:
            self._frequent_list.append(self._place_row(
                "folder", dest.name or str(dest), dest, kind="place"))
        has_freq = bool(folders)
        self._frequent_head.set_visible(has_freq)
        self._frequent_list.set_visible(has_freq)

    def note_folder_visit(self, path: Path) -> None:
        if str(path).startswith("trash") or vfs_scheme(str(path)):
            return
        key = _resolved(path)
        try:
            if not key.is_dir():
                return
        except OSError:
            return
        if key in places_skip():
            return
        stored = str(key)
        self._visits[stored] = self._visits.get(stored, 0) + 1
        _save_visits(self._visits)
        self._queue_rf_refresh()

    def _open_sidebar_file(self, path: Path) -> None:
        if not path.exists():
            self.toast(f"Gone: {path.name}")
            self._queue_rf_refresh()
            return
        try:
            subprocess.Popen(["xdg-open", str(path)],
                             start_new_session=True)
        except Exception as e:
            self.toast(f"Open failed: {e}")

    def _make_pane(self):
        """One tab view with its own tab bar. Clicking inside it makes it
        the active pane, which is what the sidebar and Ctrl+T then act on."""
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        view = Adw.TabView()
        view.connect("close-page", self._on_tab_close)
        bar = Adw.TabBar.new()
        bar.set_view(view)
        box.append(bar)
        box.append(view)
        view.set_vexpand(True)
        click = Gtk.GestureClick()
        click.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        click.connect("pressed", lambda *_a, v=view: self._set_active(v))
        box.add_controller(click)
        return view, box

    def _set_active(self, view) -> None:
        if self.tab_view is not view:
            self.tab_view = view

    def _on_dual_toggled(self, btn) -> None:
        if btn.get_active() != self.dual:
            self._toggle_dual()

    def _toggle_dual(self) -> None:
        """F3 — the key every dual-pane file manager since Norton Commander
        has used for the second pane."""
        self.dual = not self.dual
        box_b = self.panes.get_end_child()
        box_b.set_visible(self.dual)
        # Keep the header toggle honest when F3 was the thing that fired.
        btn = getattr(self, "_btn_dual", None)
        if btn is not None and btn.get_active() != self.dual:
            btn.handler_block_by_func(self._on_dual_toggled)
            btn.set_active(self.dual)
            btn.handler_unblock_by_func(self._on_dual_toggled)
        if self.dual:
            if self.view_b.get_n_pages() == 0:
                sel = self.view_a.get_selected_page()
                here = HOME
                if sel is not None and isinstance(sel.get_child(), FilesTab):
                    here = sel.get_child().path
                tab = FilesTab(self, here)
                page = self.view_b.append(tab)
                page.set_title(tab_title(here))
                self.view_b.set_selected_page(page)
            self.panes.set_position(max(300, self.get_width() // 2))
            self._set_active(self.view_b)
        else:
            self._set_active(self.view_a)
        self._queue_session_save()

    def _select_nth(self, view, idx: int) -> None:
        n = view.get_n_pages()
        if n <= 0:
            return
        try:
            idx = max(0, min(int(idx), n - 1))
        except (TypeError, ValueError):
            idx = 0
        view.set_selected_page(view.get_nth_page(idx))

    def _pane_snapshot(self, view) -> tuple[list[str], int]:
        tokens: list[str] = []
        sel_idx = 0
        sel = view.get_selected_page()
        for i in range(view.get_n_pages()):
            if len(tokens) >= SESSION_TAB_CAP:
                break
            page = view.get_nth_page(i)
            child = page.get_child()
            if not isinstance(child, FilesTab):
                continue
            tok = session_token(child.path)
            if not tok:
                continue
            if page is sel:
                sel_idx = len(tokens)
            tokens.append(tok)
        return tokens, sel_idx

    def _queue_session_save(self) -> None:
        if not getattr(self, "_session_ready", False):
            return
        if getattr(self, "_session_src", 0):
            GLib.source_remove(self._session_src)
        self._session_src = GLib.timeout_add(
            SESSION_SAVE_MS, self._session_save_tick)

    def _session_save_tick(self) -> bool:
        self._session_src = 0
        self._save_session_now()
        return False

    def _save_session_now(self) -> None:
        if not getattr(self, "_session_ready", False):
            return
        if getattr(self, "_session_frozen", False):
            return
        a, a_sel = self._pane_snapshot(self.view_a)
        b, b_sel = self._pane_snapshot(self.view_b)
        if not a and not b:
            return
        save_files_session(a, b, bool(self.dual and b), a_sel, b_sel)

    def _on_close_request(self, *_a) -> bool:
        if getattr(self, "_session_src", 0):
            GLib.source_remove(self._session_src)
            self._session_src = 0
        self._save_session_now()
        return False

    def _new_tab(self, path: Path) -> None:
        tab = FilesTab(self, path)
        page = self.tab_view.append(tab)
        page.set_title(tab_title(path))
        self.tab_view.set_selected_page(page)
        self._queue_session_save()

    def _on_tab_close(self, view, page) -> bool:
        # Empty pane closes the window (existing rule). Save first so
        # the last tab is not written as an empty session, then freeze
        # so close-request cannot overwrite with 0 pages.
        if view.get_n_pages() == 1:
            self._save_session_now()
            self._session_frozen = True
        view.close_page_finish(page, True)
        if view.get_n_pages() == 0:
            self.close()
        else:
            self._queue_session_save()
        return True

    def _on_sidebar_activate(self, list_box, row) -> None:
        target = getattr(row, "_path", None)
        if target is None:
            return
        kind = getattr(row, "_kind", "place")
        if kind == "file":
            self._open_sidebar_file(target)
            return
        sel = self.tab_view.get_selected_page()
        tab = None
        if sel is not None:
            child = sel.get_child()
            if isinstance(child, FilesTab):
                tab = child
        if tab is not None:
            tab.navigate(target)
            if kind == "hint":
                tab._show_address()
            return
        self._new_tab(target)

    def _on_key(self, ctrl, keyval, keycode, state) -> bool:
        if keyval == Gdk.KEY_F3:
            self._toggle_dual()
            return True
        if (state & Gdk.ModifierType.CONTROL_MASK) and keyval in (
                Gdk.KEY_t, Gdk.KEY_T):
            self._new_tab(HOME)
            return True
        if (state & Gdk.ModifierType.CONTROL_MASK) and keyval in (
                Gdk.KEY_w, Gdk.KEY_W):
            sel = self.tab_view.get_selected_page()
            if sel is not None:
                self.tab_view.close_page(sel)
            return True
        return False

    def _on_modifier_key(self, _ctrl, keyval, _keycode, _state,
                         down: bool) -> bool:
        """TRK-3735. See `self._ctrl_held` in `__init__` for why this exists
        instead of reading state off the drop signal. Always returns False:
        a modifier tracker that consumes the press would stop Ctrl+anything
        from reaching the shortcut controller right above it."""
        if keyval in (Gdk.KEY_Control_L, Gdk.KEY_Control_R):
            self._ctrl_held = down
        return False

    def toast(self, msg: str) -> None:
        try:
            self.toast_overlay.add_toast(Adw.Toast.new(msg))
        except Exception:
            log.info(msg)

    def _build_xfer_bar(self) -> Gtk.Box:
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.add_css_class("files-xfer")
        bar.set_visible(False)
        self._xfer_label = Gtk.Label(xalign=0.0, hexpand=True)
        self._xfer_label.add_css_class("files-xfer-label")
        bar.append(self._xfer_label)
        pause = Gtk.Button(label="Pause")
        pause.add_css_class("files-xfer-pause")
        pause.connect("clicked", self._on_xfer_pause)
        self._xfer_pause_btn = pause
        bar.append(pause)
        cancel = Gtk.Button(label="Cancel")
        cancel.add_css_class("files-xfer-cancel")
        cancel.connect("clicked", self._on_xfer_cancel)
        bar.append(cancel)
        return bar

    def queue_transfers(self, paths: list, op: str, dest_dir: Path) -> None:
        """Enqueue copy/move jobs. Worker thread does the bytes (GAP-903).

        TRK-3738. This used to answer EVERY name collision — "some other
        file already owns this name" and "you pasted back into the folder
        you copied FROM" — the same way: invent "name (copy)" and never
        ask. The second case is genuinely not a conflict (nobody expects a
        prompt for pasting a copy of something next to itself) and keeps
        its shortcut untouched below. The first case is a real question
        with no dialog behind it: paste 30 files over 30 that already
        exist and the app silently kept BOTH, which is not what "paste"
        means to most people, and gave no way to say "overwrite" or "skip"
        instead. `_resolve_conflicts` asks that question ONCE for the
        whole batch — not once per file, because pasting 40 collisions
        should not mean clicking through 40 dialogs.
        """
        clean: list[tuple[Path, Path]] = []
        conflicts: list[tuple[Path, Path]] = []
        for src in paths:
            try:
                src_p = Path(src)
                dest = dest_dir / src_p.name
                if dest == src_p:
                    dest = dest_dir / f"{src_p.stem} (copy){src_p.suffix}"
                    clean.append((src_p, dest))
                elif dest.exists():
                    conflicts.append((src_p, dest))
                else:
                    clean.append((src_p, dest))
            except Exception as e:
                log.warning("queue transfer %s: %s", src, e)
        if clean:
            self._enqueue_pairs(clean, op)
        if conflicts:
            self._resolve_conflicts(conflicts, op)

    def _enqueue_pairs(self, pairs: list, op: str) -> None:
        """The actual queue-and-announce step, shared by the clean path
        above and whichever choice `_resolve_conflicts` comes back with."""
        n = 0
        for src_p, dest in pairs:
            try:
                self._xfer_q.put((op, src_p, dest))
                n += 1
            except Exception as e:
                log.warning("queue transfer %s: %s", src_p, e)
        if n:
            self._xfer_pending += n
            self._xfer_bar.set_visible(True)
            self._xfer_label.set_text("Queued %d item(s)…" % n)
            self.toast("Transfer started — window stays usable")

    def _resolve_conflicts(self, conflicts: list, op: str) -> None:
        """Ask once, for the whole batch of same-name collisions.

        Three answers, matching what every other file manager offers here:
        Replace (destructive — the existing default-response guard applies,
        so Return/Escape never wipe a file), Keep Both (the old silent
        behaviour, now something you asked for instead of something that
        just happened), and Skip (do nothing to that name — the safest
        default, so it is the one Return/Escape land on).
        """
        n = len(conflicts)
        d = Adw.MessageDialog.new(
            self,
            "%d item%s already exist%s here" % (
                n, "" if n == 1 else "s", "s" if n == 1 else ""),
            "Replace them, keep both by renaming the new ones, "
            "or skip them and leave the existing files untouched.")
        d.add_response("skip", "Skip")
        d.add_response("rename", "Keep Both")
        d.add_response("overwrite", "Replace")
        d.set_response_appearance(
            "overwrite", Adw.ResponseAppearance.DESTRUCTIVE)
        d.set_default_response("skip")
        d.set_close_response("skip")

        def on_resp(_d, resp) -> None:
            if resp == "skip":
                self.toast("Skipped %d item%s already there"
                           % (n, "" if n == 1 else "s"))
                return
            pairs = []
            for src_p, dest in conflicts:
                if resp == "rename":
                    dest = self._first_free_copy_name(dest)
                pairs.append((src_p, dest))
            self._enqueue_pairs(pairs, op)
        d.connect("response", on_resp)
        d.present()

    @staticmethod
    def _first_free_copy_name(dest: Path) -> Path:
        """"name.ext" -> "name (copy).ext", then "name (copy 2).ext", …
        Shared by Keep Both so a second collision in the SAME batch does
        not overwrite the first item's renamed copy."""
        candidate = dest.parent / f"{dest.stem} (copy){dest.suffix}"
        n = 2
        while candidate.exists():
            candidate = dest.parent / f"{dest.stem} (copy {n}){dest.suffix}"
            n += 1
        return candidate

    def _on_xfer_pause(self, *_a) -> None:
        if self._xfer_pause.is_set():
            self._xfer_pause.clear()
            self._xfer_pause_btn.set_label("Resume")
            self._xfer_label.set_text("Paused")
        else:
            self._xfer_pause.set()
            self._xfer_pause_btn.set_label("Pause")

    def _on_xfer_cancel(self, *_a) -> None:
        self._xfer_cancel.set()
        self._xfer_pause.set()
        self._xfer_pause_btn.set_label("Pause")
        self.toast("Canceling transfer…")

    def _xfer_ui(self, text: str, done: bool = False) -> bool:
        self._xfer_label.set_text(text)
        if done:
            self._xfer_bar.set_visible(self._xfer_pending > 0)
            if self._xfer_pending <= 0:
                self._xfer_bar.set_visible(False)
                self._xfer_pause_btn.set_label("Pause")
                self._xfer_pause.set()
                self._xfer_cancel.clear()
            tab = getattr(self, "tab_view", None)
            page = tab.get_selected_page() if tab is not None else None
            child = page.get_child() if page is not None else None
            if child is not None and hasattr(child, "refresh"):
                child.refresh()
        return False

    def _xfer_worker(self) -> None:
        while True:
            job = self._xfer_q.get()
            if job is None:
                return
            op, src, dest = job
            self._xfer_cancel.clear()
            GLib.idle_add(self._xfer_ui, "%s %s…" % (
                "Moving" if op == "cut" else "Copying", src.name))
            try:
                self._xfer_one(op, src, dest)
                err = None
            except Exception as e:
                err = str(e)
                log.warning("transfer %s -> %s: %s", src, dest, e)
            self._xfer_pending = max(0, self._xfer_pending - 1)
            if err:
                GLib.idle_add(self._xfer_ui, "Failed: %s" % err, True)
            else:
                left = self._xfer_pending
                msg = "Done" if left == 0 else ("%d left…" % left)
                GLib.idle_add(self._xfer_ui, msg, True)

    def _xfer_one(self, op: str, src: Path, dest: Path) -> None:
        if op == "cut":
            self._copy_tree(src, dest)
            if not self._xfer_cancel.is_set():
                if src.is_dir():
                    shutil.rmtree(src)
                else:
                    src.unlink()
            return
        self._copy_tree(src, dest)

    def _copy_tree(self, src: Path, dest: Path) -> None:
        self._xfer_pause.wait()
        if self._xfer_cancel.is_set():
            raise OSError("canceled")
        # TRK-3738. This used to check `is_symlink()` only in the directory
        # arm below (`src.is_dir() and not src.is_symlink()`), which means a
        # symlinked FILE fell straight through to the read/write branch at
        # the bottom: `is_dir()` follows the link and returns False for a
        # symlink to a file, so the "not a dir, must be a file" path opened
        # the link's TARGET and wrote its bytes out as a brand-new regular
        # file. Copy was silently promoting every symlink to a full copy of
        # whatever it pointed at; move made that worse, because `_xfer_one`
        # deletes the original afterwards — the link itself was gone and the
        # thing it pointed to had been duplicated in its place, which is a
        # data-shape change, not a file move. Handling the symlink case
        # FIRST, before either the directory or the file branch, means a
        # symlink to a directory can no longer be mis-routed into the
        # directory arm either (it used to be excluded there and fall
        # through to `open()`, which raises `IsADirectoryError`).
        if src.is_symlink():
            link_target = os.readlink(src)
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.exists() or dest.is_symlink():
                dest.unlink()
            os.symlink(link_target, dest)
            return
        if src.is_dir():
            dest.mkdir(parents=True, exist_ok=True)
            for child in src.iterdir():
                self._copy_tree(child, dest / child.name)
            return
        dest.parent.mkdir(parents=True, exist_ok=True)
        with open(src, "rb") as inf, open(dest, "wb") as out:
            while True:
                self._xfer_pause.wait()
                if self._xfer_cancel.is_set():
                    raise OSError("canceled")
                chunk = inf.read(1024 * 1024)
                if not chunk:
                    break
                out.write(chunk)
        try:
            shutil.copystat(src, dest, follow_symlinks=False)
        except OSError:
            pass


# ---------- application ----------
class FilesApp(Adw.Application):
    def __init__(self) -> None:
        super().__init__(application_id="com.nyxus.files",
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)

    def do_command_line(self, cmdline) -> int:  # type: ignore[override]
        argv = cmdline.get_arguments()
        extra = list(argv[1:])
        if extra:
            # Argv wins. Unusable argv still opens HOME, not the old session.
            paths = paths_from_cli(extra) or [HOME]
            win = FilesWindow(self, paths)
        else:
            sess = load_files_session()
            paths = sess["a"] or [HOME]
            win = FilesWindow(
                self, paths,
                pane_b=sess["b"],
                dual=bool(sess["dual"] and sess["b"]),
                a_sel=sess["a_sel"],
                b_sel=sess["b_sel"],
            )
        # Shared glass first (nyxus_chrome), then EXTRA_CSS on top — the
        # Media pattern. apply_glass is APPLICATION; install_chrome is
        # USER and would flatten ice, so install_hud_css re-lays the same
        # sheet one rung above chrome.
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="files")
        except Exception:
            pass
        install_hud_css(EXTRA_CSS)
        win.present()
        return 0


def main() -> int:
    app = FilesApp()
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
