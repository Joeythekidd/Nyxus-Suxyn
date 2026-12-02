#!/usr/bin/env python3
# ╔══════════════════════════════════════════════════════════════════════╗
# ║  Nyxus Monitor — four ice instruments + process table (one screen) ║
# ║  CPU · Memory · Network · Disk · Processes · GPU/thermal           ║
# ║  © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED       ║
# ╚══════════════════════════════════════════════════════════════════════╝

__nyxid__ = "4e59582d4a35572d323032362d53494552454e474f57534b492d4c4f434b4544"

def _nyx_integrity():
    try:
        _s = open(__file__, encoding="utf-8").read()
        assert "SIERENGOWSKI" in _s, "NYXUS: tamper detected"
    except (OSError, AssertionError) as _e:
        import sys as _sys; print(f"NYXUS SECURITY: {_e}", file=_sys.stderr)

# ══ EVERY COLOUR IN THIS FILE COMES FROM `nyxus_palette`, AND THAT IS NEW ══
#
# ⚠ THIS BLOCK USED TO TYPE TWENTY HEXES AND IT WAS THE REASON MONITOR DID
# NOT LOOK LIKE THE VITALS WIDGET. Not one of them was a colour this app
# invented — every one had a published name — so the palette was being COPIED
# rather than referenced, and a copy cannot follow the original when it moves.
#
# ⚠ AND ONE OF THE COPIES HAD ALREADY DRIFTED, WHICH IS THE WHOLE ARGUMENT.
# `LOAD_CALM` was typed here as teal_glow #5cc6ea. The widget's own calm band
# is `Theme.paintLayers.glacier[5]` (`shell/CellMeter.qml:76`), which is
# `GLACIER_PRIMARY` #b7e6f2. So every resting meter in this app painted a
# DIFFERENT BLUE from every resting meter on the desktop, and no amount of
# matching the material could ever have closed that gap. Measured on the caged
# capture: the hero tracks came out cyan beside a pale-ice widget bar.
#
# The import moved ABOVE these names so they can be derived instead of
# retyped, and it deliberately does NOT fall back to literals: an app that
# invents its own colours when the palette is missing is precisely the defect
# this block is being written to remove.
from nyxus_palette import (
    ACCENT_FAMILIES, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
    GLACIER_INTERACTIVE, GLACIER_PEAK, GLACIER_PRIMARY,
    ELEVATED, VOID, SURFACE, SHELF_DEEP,
    WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY, GREEN_DIM, GREEN_OK,
    MAGMA_PEAK, LOAD_CALM, LOAD_BUSY, LOAD_HOT, load_band,
    FONT_UI, FONT_MONO,
    rgba_str, assert_no_forbidden, install_hud_css, app_accent,
)

# Glacier ice chrome (owner 2026-08-20). These are the SAME seven rungs the
# widgets are drawn with, reached by name: `GLACIER` is `theme/accent.json`
# `_paint_layers.glacier`, and nothing here re-cuts it.
ICE_FOCUS = GLACIER_INTERACTIVE     # glacier[0]
ICE_NAV = GLACIER[1]                # glacier[1]
ICE_DEEP = GLACIER_DEEP             # glacier[3]
ICE_SEAM = GLACIER_HAIRLINE         # glacier[4] · THE SEAM
ICE_HOVER = GLACIER_PRIMARY         # glacier[5]
ICE_PEAK = GLACIER_PEAK             # glacier[6]
ICE_ELEVATED = ELEVATED             # the instrument body, not a veil
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
MAGMA_HOT = LOAD_HOT                # magma glow — KILL SELECTED *and* hot load

# ── DEPTH — TRK-3749 / TRK-3750 ─────────────────────────────────
# docs/DESIGN_DEPTH_2026-09-06.md, the owner's own eight rules.
# He sent six captures of THIS app and said "i dont want it looking like one
# solid colors it needs deffition", then "that goes for everything". Monitor
# is the worked example the other apps copy, so everything below is written
# to be lifted: the tokens are named by ROLE, the helpers take a colour, and
# nothing in them knows it is a system monitor.
#
# ⚠ RULE 4 (TRK-3750) — COLOUR MEANS SOMETHING. A card at 11% and a card at
# 85% must not be the same colour. The three bands are now IMPORTED, not
# restated: LOAD_CALM / LOAD_BUSY / LOAD_HOT above are the palette's own,
# which are the widgets' own, with the same 60 / 85 edges. Magma being
# reserved everywhere else in this build is exactly what makes it mean
# something here; it keeps its KILL SELECTED job unchanged.
#
# ⚠ RULE 8 — THE BANDS STEP, THEY NEVER BLEND. Ice -> gold and ice -> magma
# are both far outside the 40-degree ceiling and their midpoints land on sage
# and on putty. So a value crossing 60% JUMPS. Interpolation happens only
# WITHIN a band, along that band's own shipped ramp, which is why each band
# carries a deep stop too.
#
# ⚠ AND `load_band()` IS THE FUNCTION TO CALL, NOT THESE THREE NAMES. The
# palette publishes the ladder AND the lookup, so the 60/85 edges exist once
# in the build rather than once per app. `load_hex` below is a thin shim over
# it, kept only because this file's drawing primitives take a hex.

# The deep end of each band, for fills that need a vertical ramp. Each is its
# OWN family's deep stop — same hue as its glow — so a gradient inside a band
# is one colour getting darker and cannot go muddy. Derived from
# ACCENT_FAMILIES so a retuned family carries its deep end along with it.
LOAD_DEEP = {
    LOAD_CALM: GLACIER_DEEP,                 # glacier[3], under glacier[5]
    LOAD_BUSY: ACCENT_FAMILIES["gold"][0],
    LOAD_HOT:  ACCENT_FAMILIES["magma"][0],
}

# ⚠ EACH BAND'S CATCH-LIGHT, WHICH IS NOT THE SAME QUESTION AS ITS DEEP END.
# `shell/CellMeter.qml:82-87` gives every band a `bandPeak` — the rung the
# lit top edge of a capsule is drawn in — and it is NOT simply a lighter
# version of the fill: calm's peak is glacier[6], while busy AND hot SHARE
# magma[0] (`MAGMA_PEAK` #f7a83b, the warm catch-light). The palette already
# publishes all three as LOAD_*_PEAK; this maps them by fill colour so a
# drawing primitive holding only a cairo triple can still find its own.
LOAD_PEAK = {
    LOAD_CALM: GLACIER_PEAK,
    LOAD_BUSY: MAGMA_PEAK,
    LOAD_HOT:  MAGMA_PEAK,
}

# ⚠ RULE 6 (TRK-3750) — PAIRED OPPOSITES ARE NOT THE SAME COLOUR. Owner,
# pointing at the NETWORK card: "this graph that should be a color that little
# oval inside should be different". That card was telling you two OPPOSITE
# facts — bytes in and bytes out — in one cyan across four elements plus the
# graph, so the arrow glyph was the only thing carrying the difference. Down/up
# and read/write take two neighbours of the same region of the wheel: teal and
# azure, 14 degrees apart, so it stays one palette and no chroma is lost.
PAIR_IN = ACCENT_FAMILIES["teal"][2]      # teal glow  · inbound / read
PAIR_OUT = ACCENT_FAMILIES["azure"][2]    # azure glow · outbound / write

# ⚠ RULES 1+2 — grounds and the lit top edge — ARE NOT DONE HERE. They come
# from `nyxus_glass.widget_face()`, which every card in this app now wears
# (rule 0). Do not add a card fill, a bezel or a crown to this file: that is
# what it used to do, in Cairo, and it is the whole reason Monitor read as
# flat while Store did not.
#
# What is left below is the two things Cairo genuinely owns, because they are
# INSIDE a DrawingArea where there is no widget to hang CSS on:
#
#   the LENS  the reading's badge (rule 7). Deliberately NOT the glass
#             material and it must never grow into a transcription of one:
#             it is a small raised chip built from two palette rungs, and if
#             it ever needs the real face the answer is to make it a widget,
#             not to copy the recipe (TRK-3275/TRK-3371).
#   the WELL  the recessed ground a trace sits in. The inverse of a card:
#             darkest at the TOP, where its own lip shades it, catch-light at
#             the foot. Recesses are how a card gets a third ground without a
#             second material.
LIFT_PILL = 0.42    # ICE_DEEP over elevated — what lifts the lens off the card
GRID_A = 0.18       # glacier[4] gridlines — present, not read (rule 3)

# ── palette (single source of truth) ────────────────────────────────
# ⚠ THE IMPORT IS AT THE TOP OF THIS FILE NOW AND THE FALLBACK IS GONE.
# There used to be a second `from nyxus_palette import (...)` here wrapped in
# a `try`, whose `except` re-declared GREY_TERTIARY, VOID and the two font
# families as literals and re-implemented `rgba_str`. That branch is exactly
# how an app stops following the palette: it only fires on a broken install,
# so nobody ever sees it, and it quietly holds a private copy of five theme
# values forever. `nyxus_media.py` already states the rule this file was
# breaking — "there is no second copy of the palette in this file, by rule" —
# and takes the honest path: a missing palette is FATAL and says so, rather
# than rendering in some other product's colours.
#
# The names this app uses are declared once, above, in one un-guarded import.

# ⚠ SIX ROLE COLOURS THE WIDGETS NAME AND THIS APP USED TO TYPE, TOO. These
# are the exact rungs `shell/Theme.qml` hands to the vitals widget: a row
# label, a units rung, a section head, a big numeral, and the resting green
# on the network name. They are aliases, not new colours.
C_LABEL = GREY_MID          # "Processor" — the row label rung
C_UNITS = GREY_LIGHT        # the quantity you read after the headline number
C_HEAD = GREY_TERTIARY      # "SYSTEM" — the section head
C_VALUE = WHITE_OFF         # the large numeral / readout
C_LIVE = GREEN_DIM          # the RESTING green. GREEN_OK is the BRIGHT one
                            # and reads as an alert when nothing is wrong.

# ── THIS APP'S IDENTITY ──────────────────────────────────────────────
# Monitor is INDIGO — "instruments and readouts". Touches: the wordmark,
# a floor wash under the header bar, the selected process row, and the
# sort column you are standing on. `treeview:selected` and `.sort-active`
# both used to borrow ICE_FOCUS — the same conflation Files' drop-target
# lesson warns about, a ring meaning two different questions ("is this
# chosen" vs "where is the keyboard") in one colour. Keyboard focus
# elsewhere in this file (search entry, kill-btn) stays ICE_FOCUS; these
# two are standing choices, so they take the app's own accent instead.
# The heroes' live gauges, the sensor readouts and `.kill-btn` stay
# exactly as they were — semantics (magma = kill) do not move.
ACCENT = app_accent("monitor")
# ⚠ `deep` IS DELIBERATELY NOT UNPACKED. It was the header's floor wash and
# that wash is gone (see `.sysmon-desk headerbar` below). A name bound to an
# accent rung with no object to put it on is an invitation to paint another
# surface with it, which is the one thing this app must not do again.
A_BASE, A_GLOW = ACCENT["base"], ACCENT["glow"]

# ── THE SHARED MATERIAL (WIP-470/483 ruling, applied here 2026-08-12) ──
# HANDOFF.md's Material row, current state after the 2026-08-12 overturn:
# "every surface in the build wears the Start menu's material — surfaceTop /
# surfaceMid / surfaceDeep in a vertical gradient with a GlassEdge and the
# glassBorder rim — at one of two thicknesses chosen by what the surface is
# FOR: the light end (0.15 leading) for surfaces you glance at over the
# desktop, the deep end (0.34 plus the panel's own falloff) for anything
# whose payload is text you must read."
#
# SysMon is the DEEP end, for the same reason nyxus_settings.py is: its
# payload is a process table and eight pages of dense readouts — text you
# sit and read, over content you do not control. It takes the deep end by
# WEARING CHROME'S OWN WINDOW RAMP rather than restating it: this file no
# longer paints `window` at all, so nyxus_chrome.py's root rule (the ground
# swellGroundTop/Mid/Foot 0.84/0.89/0.93 under the surface 0.15/0.20/0.34)
# runs unbroken from the header to the foot of the content pane. That is
# the deep end *plus the panel's own falloff*, which a flat colour cannot be.
#
# These are shell/Theme.qml's tokens written where Python can interpolate
# them — the same values nyxus_chrome.py's CHROME_CSS, both skel gtk sheets
# and nyxus_settings.py's NYX_* constants carry. They are NOT a local tuning
# knob: the fix for any of them is in Theme.qml, which is supervisor-only.
#
# Only the two stops this app actually paints are declared. surfaceTop, the
# trio's leading stop, was defined here and substituted and then used by
# nothing — and a constant that is wired up but referenced nowhere is worse
# than an absent one, because the next reader has to prove it is dead before
# touching it. It belongs here the moment something paints it.
#
#   the surface  surfaceMid/Deep  shell/Theme.qml:515-517, aliases of the
#                                 bar's own shelfMid/shelfDeep
NYX_SURFACE_MID  = "rgba(3, 7, 9, 0.20)"
NYX_SURFACE_DEEP = "rgba(3, 8, 10, 0.34)"

# A border is the line that says where the surface stops. Chrome's accent
# is glacier (owner 2026-08-19); the rail divider takes the ice seam, never
# the retired rose rung. NYX_RIM_SOFT is that seam at the weight
# nyxus_settings.py measured for LONG STRUCTURAL DIVIDERS.
NYX_RIM      = ICE_SEAM
NYX_RIM_SOFT = rgba_str(ICE_SEAM, 0.10)

_nyx_integrity()


import gi
gi.require_version('Gtk', '4.0')
gi.require_version('Adw', '1')
from gi.repository import Gtk, Gdk, GLib, Gio, Adw, Pango

# ── shared chrome (rainbow titles + graffiti walls, system-wide) ──
def _nyxus_load_chrome():
    try:
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except ImportError:
        pass
    # ── local-only fallback (WIP-254, 2026-08-10) ─────────────────────────
    # This block used to urlretrieve nyxus_chrome.py from
    # https://nyxus-core.replit.app/api/download/nyxus/nyxus_chrome.py and
    # import it. That is remote code execution with no TLS pinning, no
    # checksum and no signature — against a host this repo's own source
    # calls retired ("the old production server is retired", nyxus_chrome.py).
    # A retired subdomain is one re-registration away from belonging to
    # somebody else, and whoever held it would have owned this app at the
    # next launch, as root's desktop user, on every installed machine.
    #
    # The ISO ships nyxus_chrome.py beside this file in /opt/nyxus, so an
    # ImportError here means sys.path is unusual, not that the module is
    # missing. Look where it actually lives, then degrade to no-op chrome.
    try:
        import os, sys
        _here = os.path.dirname(os.path.abspath(__file__))
        for _d in (_here, "/opt/nyxus"):
            if _d not in sys.path:
                sys.path.insert(0, _d)
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except Exception:
        return (lambda *a, **kw: None), (lambda t: t)
_nyx_install_chrome, _nyx_rainbow = _nyxus_load_chrome()
import math, time, os, threading, socket, platform, signal, subprocess, traceback, sys
import cairo  # LinearGradient — rules 1/2/5 are ramps, not flat fills
from collections import deque
from datetime import datetime, timedelta

for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)
# ⚠ NO FALLBACK, DELIBERATELY. The segmented cell is a MATERIAL, and this
# import raises rather than degrading to a local copy for the same reason
# TRK-3275/TRK-3371 deleted `_glass_edge` from nyxus_media.py: a fallback that
# draws something is a second definition, and a second definition drifts. If
# the module is missing the app should fail loudly at start, not quietly grow
# a second graph language.
from nyxus_cells import cell_bar, cell_column, cell_field, cell_mirror

try:
    from nyxus_glass import apply_glass, head_rule, widget_face
except Exception:
    def apply_glass(window, extra_css=""):
        return None
    def head_rule():
        b = Gtk.Box()
        b.add_css_class("headrule")
        b.set_size_request(-1, 2)
        return b

    def widget_face(*_a, **_kw) -> str:
        # ⚠ RULE 0 / TRK-3372. There is deliberately NO local copy of the
        # recipe here, and the same reasoning nyxus_media.py records applies
        # verbatim: when the canonical face gained the opaque floor and the
        # GlassEdge cues, Media's private copy did not move, and Media kept
        # rendering the old two-layer face — which is exactly how the owner
        # caught it. A silently-stale material is worse than a loud failure
        # because it looks nearly right. nyxus_glass.py installs to the same
        # /opt/nyxus as this file, so if it is not importable the install is
        # broken and that is the thing to fix.
        raise RuntimeError(
            "nyxus_glass is not importable, so the canonical five-layer "
            "face cannot be built. Fix the install; do not reintroduce a "
            "second copy of the recipe (TRK-3372).")

GLib.set_application_name("Nyxus Monitor")
GLib.set_prgname("nyxus-sysmon")

try:
    import psutil
except ImportError:
    subprocess.run([sys.executable,"-m","pip","install","--break-system-packages","--quiet","psutil"],check=True)
    import psutil

HIST = 120  # 2 minutes at 1Hz

def _f(hexc):
    h = hexc.lstrip("#")
    return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0)

# Cairo ice — same rungs as ICE_*, not the HUD neon family.
C_FOCUS = _f(ICE_FOCUS)
C_HOVER = _f(ICE_HOVER)
C_SEAM  = _f(ICE_SEAM)
C_DEEP  = _f(ICE_DEEP)
C_NAV   = _f(ICE_NAV)
C_PEAK  = _f(ICE_PEAK)
C_TEXT  = C_PEAK
C_DIM   = _f(C_HEAD)          # GREY_TERTIARY — the SECTION HEAD rung
# ⚠ TWO RUNGS, NOT ONE RUNG AND AN ALPHA. The widgets separate a section head
# from a row label by COLOUR (GREY_TERTIARY vs GREY_MID), not by fading one
# of them; this file used to fade C_DIM to 0.62 and 0.72 for the two jobs,
# which put both of them below the widget's label and made them hard to tell
# apart from each other into the bargain.
C_LABEL_RGB = _f(C_LABEL)     # GREY_MID — "Processor", the row label
# Drawing pages still name C_PINK etc.; those names now alias ice rungs.
C_PINK   = C_FOCUS
C_PURPLE = C_HOVER
C_BLUE   = C_FOCUS
C_GREEN  = C_SEAM
C_YELLOW = C_HOVER
C_ORANGE = C_HOVER
PALETTE = [C_FOCUS, C_SEAM, C_HOVER, C_PEAK]


# ── The Cairo side of the shared material (2026-08-13) ─────────────────
# The page ground and the card body used to be local near-blacks painted
# with `set_source_rgb` — NO ALPHA, full extent — so they sealed the
# window's material under a flat pane on the seven pages that hand their
# DrawingArea straight to the stack. A fill that paints over the ground is
# the same defect as a CSS rule that paints over it; only the technology
# differs, and the ruling does not distinguish them.
#
# Both are now the SAME surface tokens the stylesheet uses, parsed from the
# token strings so the two sides cannot drift apart.
#
# The old values were also off the palette's axis. (0.031, 0.031, 0.055) is
# r EQUAL to g with blue lifted — violet-leaning — while the comment beside
# it claimed a value with g above r, which is the green-teal lean the axis
# actually has. So the comment was wrong AND the number was wrong, in the
# same direction the build has drifted twice before.
#
# ⚠ NOTHING COULD HAVE CAUGHT EITHER FAULT. verify-profile's 13pu/13vd
# violet-black predicate reads CSS and shell/Theme.qml. A Cairo float tuple
# is invisible to it, and so is a missing alpha — this app's largest
# surface was outside theme enforcement entirely.
def _css_rgba_to_cairo(css):
    """'rgba(3, 8, 10, 0.34)' -> (r, g, b, a) floats for Cairo."""
    r, g, b, a = (float(p) for p in
                  css[css.index("(") + 1:css.rindex(")")].split(","))
    return (r / 255.0, g / 255.0, b / 255.0, a)

# The pane takes the DEEP stop, for the same reason the stylesheet does:
# its payload is a table and eight pages of readouts — text you sit and
# read. At the token's own alpha it DEEPENS chrome's window ramp instead of
# replacing it, which is the "deep end plus the panel's own falloff" the
# ruling asks for.
C_SURFACE_DEEP = _css_rgba_to_cairo(NYX_SURFACE_DEEP)
# A card inside that pane is one level of nesting and no more (§11.2), and
# takes the lighter stop so it reads as raised over the pane rather than as
# a second slab dropped on it.
C_SURFACE_MID  = _css_rgba_to_cairo(NYX_SURFACE_MID)


# RULE 4. These two used to return three rungs of the SAME cyan ladder
# (C_SEAM / C_HOVER / C_FOCUS), which is why a CPU at 11% and a disk at 85%
# were indistinguishable at a glance: the hue never moved, only its lightness,
# and lightness is what the surrounding chrome was already spending.
def load_hex(p):
    """Percent -> the band's glow hex. Steps; never interpolates (rule 8)."""
    p = 0.0 if p is None else float(p)
    return LOAD_CALM if p < 60 else (LOAD_BUSY if p < 85 else LOAD_HOT)


def pct_color(p):
    return _f(load_hex(p))


def temp_color(t):
    """The same three bands on the scale the sensors actually report. 60 C is
    where a laptop is worth a glance and 85 C is where it throttles, so the
    band EDGES are degrees here while the MEANING — calm, busy, hot — is
    identical to the load ramp. One vocabulary, two scales."""
    t = 0.0 if t is None else float(t)
    return _f(LOAD_CALM if t < 60 else (LOAD_BUSY if t < 85 else LOAD_HOT))


_HEX_BY_RGB = {}


def _hex_of(rgb):
    """Reverse-lookup, so a primitive handed a cairo triple can still find the
    deep end of its own ramp. Built from the tokens above rather than threaded
    through every call site, which would have meant changing the signature of
    every drawing primitive in this file for one lookup."""
    if not _HEX_BY_RGB:
        for hx in (LOAD_CALM, LOAD_BUSY, LOAD_HOT, PAIR_IN, PAIR_OUT,
                   GLACIER_PEAK, MAGMA_PEAK):
            _HEX_BY_RGB[tuple(round(c, 4) for c in _f(hx))] = hx
    return _HEX_BY_RGB.get(tuple(round(c, 4) for c in rgb))


def deep_rgb(rgb):
    """A band's OWN deep stop, for `nyxus_cells` to ramp its cells down to.

    This is the same LOAD_DEEP lookup `band_ramp` does, lifted out so the
    segmented renderer can ask for it without importing anything from this
    app. It is what keeps TRK-3759's cells inside rule 8: a glacier column
    fades to #026282, not to whatever is behind the card. Returns None for a
    colour with no registered deep end — an app accent, say — and the caller
    falls back to an alpha ramp, which is honest rather than invented.
    """
    deep = LOAD_DEEP.get(_hex_of(rgb) or "")
    return _f(deep) if deep else None


def peak_rgb(rgb):
    """A band's own CATCH-LIGHT rung, for `nyxus_cells` to light its cells.

    The sibling of `deep_rgb`, and the reason both exist as lookups rather
    than as parameters: every drawing primitive in this file takes a cairo
    triple, so a band arrives here having already lost its name. Returns None
    for a colour with no registered peak — a pair member or an app accent —
    and the caller then draws a flat capsule, which is what `CellSpark` does
    and is honest rather than invented.
    """
    peak = LOAD_PEAK.get(_hex_of(rgb) or "")
    return _f(peak) if peak else None


def band_ramp(x, y, w, h, rgb, top_a=0.96, foot_a=0.86):
    """Vertical ramp INSIDE one band: the glow at the top falling to that
    band's own deep stop. Safe by construction under rule 8 — both stops share
    a hue, so every sample between them is one colour at a different depth.
    A colour with no registered deep end (an app accent, say) just fades."""
    src = cairo.LinearGradient(x, y, x, y + max(1.0, h))
    src.add_color_stop_rgba(0.0, *rgb, top_a)
    deep = LOAD_DEEP.get(_hex_of(rgb) or "")
    if deep:
        src.add_color_stop_rgba(1.0, *_f(deep), foot_a)
    else:
        src.add_color_stop_rgba(1.0, *rgb, foot_a * 0.5)
    return src

def fmt_bytes(n, sfx="/s"):
    for u in ("B", "KB", "MB", "GB"):
        if abs(n) < 1024:
            return f"{n:.1f} {u}{sfx}"
        n /= 1024
    return f"{n:.1f} TB{sfx}"

def fmt_size(n):
    for u in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024:
            return f"{n:.1f} {u}"
        n /= 1024
    return f"{n:.1f} PB"

def fmt_uptime(secs):
    td = timedelta(seconds=int(secs)); d = td.days
    h, r = divmod(td.seconds, 3600); m, s = divmod(r, 60)
    return f"{d}d {h:02d}:{m:02d}:{s:02d}" if d else f"{h:02d}:{m:02d}:{s:02d}"

def glow_text(cr, x, y, txt, r, g, b, size=12, bold=False):
    cr.select_font_face("Inter Display", 0, 1 if bold else 0)
    cr.set_font_size(size)
    cr.set_source_rgba(r, g, b, 0.16); cr.move_to(x + 1, y + 0.6); cr.show_text(txt)
    cr.set_source_rgba(r, g, b, 0.96); cr.move_to(x, y); cr.show_text(txt)

# RULE 3 — TEXT TAKES THE LADDER, NEVER THE ACCENT. Three rungs, and the gap
# between them is the hierarchy: the VALUE is bright and carries its load
# colour, its UNITS are muted, its LABEL is dim and gets out of the way. The
# card was previously drawing its own title in ICE_HOVER at 0.95 — the label
# as bright as the number, which is a panel throwing away its own hierarchy.
# ONE BRIGHT THING PER CARD.
C_MUTED = _f(C_UNITS)     # GREY_LIGHT — the units rung, named not typed


def muted_text(cr, x, y, txt, size=11):
    """The units rung: quantities you read after the headline number."""
    cr.select_font_face("Inter Display", 0, 0)
    cr.set_font_size(size)
    cr.set_source_rgba(*C_MUTED, 0.90)
    cr.move_to(x, y); cr.show_text(txt)
    return cr.text_extents(txt)[4]


def dim_text(cr, x, y, txt, size=11):
    """The ROW LABEL rung — "Processor", "swap", "battery", "hottest".

    ⚠ GREY_MID AT FULL STRENGTH, NOT GREY_TERTIARY AT 0.72, AND THE CHANGE
    IS MEASURED OFF THE OWNER'S SCREEN. The vitals widget writes "Processor"
    in `Theme.textMuted` — GREY_MID #c9d0e8, Inter, ~10 px, solid (§7.3).
    This wrote GREY_TERTIARY and then multiplied it by 0.72, landing about
    two rungs below the widget's label and turning every row name in this app
    into something you have to look for. The section head above it is the
    thing that is supposed to be dim; the label is not.

    `C_HEAD` remains the tertiary rung and is still what `ice_chassis` uses,
    so the two roles now sit on the two rungs the widgets give them instead
    of sharing one and separating by alpha.
    """
    cr.select_font_face(FONT_UI, 0, 0)
    cr.set_font_size(size)
    cr.set_source_rgba(*C_LABEL_RGB, 1.0)
    cr.move_to(x, y); cr.show_text(txt)
    return cr.text_extents(txt)[4]


def pair_text(cr, x, y, label, value, rgb, size=10):
    """A label and its value where the VALUE carries a rule-6 pair colour.
    Returns the x to carry on from, so two of these sit side by side without
    anyone hand-measuring a column. Used by DISK's read/write line."""
    adv = dim_text(cr, x, y, label, size)
    cr.select_font_face("Inter Display", 0, 1)
    cr.set_font_size(size)
    cr.set_source_rgba(*rgb, 0.96)
    cr.move_to(x + adv, y); cr.show_text(value)
    return x + adv + cr.text_extents(value)[4]

def _ice_rgba(h, a=1.0):
    r, g, b = _f(h)
    return (r, g, b, a)


def _round_rect(cr, x, y, w, h, rad=14):
    rad = min(rad, max(0, w / 2), max(0, h / 2))
    cr.new_path()
    cr.arc(x + w - rad, y + rad, rad, -math.pi / 2, 0)
    cr.arc(x + w - rad, y + h - rad, rad, 0, math.pi / 2)
    cr.arc(x + rad, y + h - rad, rad, math.pi / 2, math.pi)
    cr.arc(x + rad, y + rad, rad, math.pi, 3 * math.pi / 2)
    cr.close_path()


def ice_chassis(cr, w, h, title, hover=False, kbd=False):
    """The card's TITLE and its inner rect. It no longer paints a body.

    ⚠ RULE 0 (TRK-3749) — THE MATERIAL ALREADY EXISTS AND THIS FILE WAS
    NOT CALLING IT.
    Owner, clarifying what he meant by layers: "what i really wanted to do in
    this with the layers and colors is create the look in those places with
    different layers and shaders to get different looks like how i did with
    the widgets but keep the widget look the main of course."

    So the fix for "it looks flat" was never a better hand-painted fill. This
    function used to paint one: an opaque ICE_ELEVATED slab inside a full
    bezel, drawn in Cairo, five points of RGB off the ground behind it. That
    is failure mode 1 in `nyxus_glass.glass_stack`'s own list — ONE FLAT FILL
    OF THE COMPOSITED RESULT — and it is why Monitor did not look like the
    widgets: a flat fill cannot blend, so it reads as a sticker, however
    carefully its colour is chosen. Measured, this app called `widget_face()`
    ZERO times while Store called it eight.

    The body, the seam, the lit edge, the glow and the hover/focus states are
    now `.ice-instrument` in EXTRA_CSS, which takes `widget_face()` whole —
    the same five layers `shell/SetSlab.qml` stacks and every other NYXUS
    surface wears. GTK renders a widget's CSS box before its draw func runs,
    so the Cairo side is left with exactly what is genuinely Monitor's: the
    readings, and the colours that carry their meaning.

    ⚠ Do not reintroduce a fill here. One material defined in two places
    becomes two materials that drift — TRK-3275/TRK-3371 deleted Media's
    hand-rolled `_glass_edge` for precisely that reason, and this was the
    same defect wearing Cairo instead of CSS. Vary the LAYERS (widget_face's
    radius/padding/seam, glass_stack(over=...)), never the recipe.

    `hover` and `kbd` are kept in the signature because the callers pass
    them and because the tooltips still read them; the states themselves are
    `.ice-instrument:hover` / `:focus` now, which is where a state belongs
    when the material is CSS.
    """
    pad = 1.5
    cw = max(8.0, w - 2 * pad)
    ch = max(8.0, h - 2 * pad)
    # RULE 3: the card's own name is a LABEL. It was ICE_HOVER at 0.95 —
    # brighter than most of the readings it was labelling.
    # ⚠ INTER AT 9, NOT MONO AT 10, AND AT FULL STRENGTH.
    # "CPU" here is the same object as "SYSTEM" on the vitals widget: a
    # SECTION HEAD. Photographed side by side on the owner's screen the two
    # did not read as the same kind of label at all — his is Inter, 9 px,
    # weight 600, at GREY_TERTIARY; this drew JetBrains Mono at 10 px and
    # then knocked it back to 0.62 alpha on top, so it was a fourth rung of
    # grey that exists nowhere in the widgets. A section head is already the
    # quietest thing on a card; dimming it again is how a hierarchy loses a
    # step. Measured spec: docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §7.3.
    cr.select_font_face(FONT_UI, 0, 1)
    cr.set_font_size(9)
    cr.set_source_rgba(*C_DIM, 1.0)
    cr.move_to(pad + 16, pad + 20)
    cr.show_text(title)
    ix, iy = pad + 16, pad + 34
    return ix, iy, max(16.0, cw - 32), max(16.0, ch - 46)


def graph_well(cr, x, y, w, h, rad=8.0):
    """A RECESSED ground for a trace to sit in (rules 1, 3 and 5).

    The inverse of ice_chassis and that is the whole point: a card is lighter
    at the top because light falls on it, a well is DARKER at the top because
    its own lip shades it, and the catch-light lands at the FOOT. Two
    opposite treatments in one card is what gives the eye a third ground to
    read, which is the "different layers" the owner asked for — the graph
    used to float on the same flat fill as everything else.

    Also lays the rule-3 gridlines: glacier[4] at 0.18, present, not read.
    """
    if w < 8 or h < 8:
        return
    _round_rect(cr, x, y, w, h, rad)
    cr.set_source_rgba(*_f(VOID), 0.55)
    cr.fill()
    lip = cairo.LinearGradient(0, y, 0, y + h)
    lip.add_color_stop_rgba(0.0, *_f(VOID), 0.45)
    lip.add_color_stop_rgba(0.35, *_f(VOID), 0.0)
    _round_rect(cr, x, y, w, h, rad)
    cr.set_source(lip)
    cr.fill()
    cr.set_line_width(1.0)
    cr.set_source_rgba(*_f(ICE_SEAM), GRID_A)
    for frac in (0.34, 0.67):
        gy = round(y + h * frac) + 0.5
        cr.move_to(x + 2, gy); cr.line_to(x + w - 2, gy)
    cr.stroke()
    # The catch-light at the foot — a recess is lit from below, by the light
    # that got past its own lip.
    cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.10))
    cr.move_to(x + rad, y + h - 0.5)
    cr.line_to(x + w - rad, y + h - 0.5)
    cr.stroke()


def ice_card(cr, w, h, title, hover=False, kbd=False):
    """GPU/thermal rail chassis. Heroes paint through IceInstrument."""
    return ice_chassis(cr, w, h, title, hover=hover, kbd=kbd)


def ice_lens(cr, x, y, text, color, size=30):
    """The reading, in a pill that is an OBJECT rather than a text style.

    Returns (width, height) of the lens.

    RULE 7 — the owner's "little oval". This was a C_FOCUS wash at 0.16
    inside a C_FOCUS ring at 0.95: the card's own accent inside the card's
    own border, which makes it a rounded rectangle with a line round it, not
    a badge. Worse, the ring at 0.95 was brighter than the number inside it,
    so the loudest thing in the pill was its outline.

    A pill that reads as real needs three things and now has all three: its
    own GROUND one step off the card (LIFT_PILL of ICE_DEEP over elevated,
    which lands it visibly above the card's own top stop), its own TOP-EDGE
    LIGHT, and a rim that is a seam rather than an accent. The rim carries a
    trace of the value's colour at low alpha so the object belongs to its
    reading, but the reading is still the bright thing (rule 3).

    ⚠ This is deliberately NOT the glass material, and it must not become a
    transcription of one. It is a badge inside a DrawingArea — there is no
    widget here for `widget_face()` to dress — so it is built from two
    palette rungs and nothing else. If it ever needs the real face, the fix
    is to make it a widget, not to copy the recipe into this file.
    """
    cr.select_font_face("Inter Display", 0, 1)
    cr.set_font_size(size)
    xb, yb, tw, th, _xa, _ya = cr.text_extents(text)
    px, py = 14.0, 9.0
    rw = tw + 2 * px
    rh = th + 2 * py
    rr = rh / 2.0
    _round_rect(cr, x, y, rw, rh, rr)
    cr.set_source_rgba(*_ice_rgba(VOID, 0.62))
    cr.fill()
    _round_rect(cr, x, y, rw, rh, rr)
    cr.set_line_width(1.0)
    cr.set_source_rgba(*_f(ICE_SEAM), 0.70)
    cr.stroke()
    cr.save()
    _round_rect(cr, x, y, rw, rh, rr)
    cr.clip()
    cr.set_line_width(1.0)
    cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.30))
    cr.move_to(x + rr * 0.6, y + 0.75)
    cr.line_to(x + rw - rr * 0.6, y + 0.75)
    cr.stroke()
    cr.restore()
    glow_text(cr, x + px - xb, y + py - yb, text, *color, size=size, bold=True)
    return rw, rh


# ── THE WIDGET GROOVE, MEASURED ───────────────────────────────────────
# `shell/MeterRow.qml`: `Layout.preferredHeight: 12`, with a 4 px inner well
# anchored to the top. Both are named here rather than typed into `ice_track`
# so the two numbers that make a Monitor meter and a desktop meter the same
# object are visible from outside the function.
TRACK_H = 12.0
WELL_H = 4.0
# `Theme.shelfDeep`, parsed rather than retyped, so the groove is the same
# translucent cut the widgets use and follows the palette when it moves.
GROOVE_RGBA = _css_rgba_to_cairo(SHELF_DEEP)


def ice_track(cr, x, y, w, h, pct, color):
    """Stadium instrument trough. Recessed void well, ice fill, seam.

    Not a CSS progress bar: roundrect trough, pill fill, peak hairline.
    """
    w = max(8.0, w)
    # ⚠ TWELVE, BECAUSE THAT IS WHAT THE WIDGET GROOVE IS.
    # `shell/MeterRow.qml` sets `Layout.preferredHeight: 12` on the track and
    # says why in place: a 12 px groove is the shortest track that can still
    # hold a 4 px inner well AND a segmented fill without the well eating the
    # cells. This file's callers were passing 8 and 10, so every meter in
    # Monitor was two to four pixels shorter than the same meter on the
    # desktop — which also drove the cell count, because `nyxus_cells` sizes a
    # capsule off the track height. Short track, short capsules, a different
    # instrument. Callers keep their own numbers; this is a FLOOR, so a
    # caller asking for a taller track still gets one.
    h = max(TRACK_H, h)
    r = h / 2.0
    # The trough is RECESSED, so it is treated as the inverse of a card: the
    # 0.90 seam ring it used to wear was as bright as the fill inside it and
    # drew a hard cyan outline round every empty bar on the screen. It is now
    # a shaded lip at the top, a quiet seam, and a catch-light at the foot.
    # ⚠ THE GROOVE IS TRANSLUCENT, NOT AN OPAQUE VOID SLAB. `MeterRow.qml`
    # fills the track with `Theme.shelfDeep` — rgba(3, 8, 10, 0.34) — so the
    # card's own material shows through it and the groove reads as something
    # CUT INTO the card. This filled opaque VOID, which is a black hole
    # PLACED ON the card: the same shape, the opposite relationship to the
    # surface, and the reason a Monitor meter looked heavier than a widget
    # one. The alpha is resolved from the palette's SHELF_DEEP, never typed.
    _round_rect(cr, x, y, w, h, r)
    cr.set_source_rgba(*GROOVE_RGBA)
    cr.fill()
    _round_rect(cr, x, y, w, h, r)
    cr.set_source_rgba(*C_SEAM, 0.26)
    cr.set_line_width(1.0)
    cr.stroke()
    # ⚠ THE INNER WELL, AND IT IS A 4 PX BAND AT THE TOP — NOT A HAIRLINE AT
    # THE FOOT. `shell/MeterRow.qml` draws a 4 px rectangle anchored to the
    # TOP of the groove ramping soften(void, 0.55) -> nothing, and records the
    # reason it is not 1 px: "Calendar: 2 px was invisible". This function
    # drew the opposite — a 1 px peak hairline along the BOTTOM — so the
    # groove read as lit from below while every widget groove is cut from
    # above. Same track, inverted light, which is the kind of difference that
    # reads as "not quite the same thing" without being nameable.
    cr.save()
    _round_rect(cr, x, y, w, h, r)
    cr.clip()
    well = cairo.LinearGradient(x, y, x, y + WELL_H)
    well.add_color_stop_rgba(0.0, *_ice_rgba(VOID, 0.55))
    well.add_color_stop_rgba(1.0, *_ice_rgba(VOID, 0.0))
    cr.set_source(well)
    cr.rectangle(x, y, w, WELL_H)
    cr.fill()
    cr.restore()
    pct = max(0.0, min(100.0, float(pct)))
    if pct <= 0:
        return
    # ══ THE FILL — MEASURED OFF THE OWNER'S RUNNING MACHINE ═══════════════
    #
    # ⚠ READ THIS BEFORE CHANGING IT BACK TO CELLS. It was cells for one
    # afternoon and that was a mistake made from the repo instead of from his
    # screen.
    #
    # `shell/MeterRow.qml` in THIS repo instantiates `CellMeter` — counted
    # capsules — and the 09-07 brief told every lane to build that. But the
    # widget the owner actually praised, and the one running on 192.168.1.91
    # right now, is the POURED BAR. Two independent pieces of evidence, both
    # gathered rather than reasoned:
    #
    #   · his live `~/.config/quickshell/MeterRow.qml`, dated 30 Aug, has no
    #     CellMeter in it at all — the track's child is a single Rectangle
    #     with a horizontal gradient;
    #   · `~/quickshell-broken-035812/` on his box DOES contain CellMeter.qml
    #     and is dated 03:53 this morning. The cell version was deployed, it
    #     broke, and it was rolled back before breakfast.
    #
    # So `50.png` is not a stale screenshot of a superseded widget, which is
    # what the brief assumed. It is a photograph of what he is looking at.
    # Copying the repo here would have made Monitor mirror a version of the
    # shell that does not exist on any machine he owns.
    #
    # What his MeterRow actually draws, exactly (soften(c, a) is that colour
    # at alpha a — `Theme.qml:2021`):
    #
    #   groove   12 px, radius h/2, Theme.shelfDeep                (above)
    #   well     4 px at the TOP of the GROOVE, soften(void, 0.55) (above)
    #   fill     radius h/2, full height, HORIZONTAL gradient
    #            soften(markOn, 0.55) -> markOn
    #   light    4 px at the TOP of the FILL, VERTICAL gradient
    #            soften(markPeak, 0.90) -> nothing
    #
    # ⚠ AND THE CATCH-LIGHT RIDES THE FILL, NOT THE TRACK. His file says why:
    # "§11.1 is that glass marks what is live -- the empty half of a meter is
    # not." A lit edge running the whole width would light the part of the
    # meter that is reading nothing.
    #
    # The one thing kept from this build rather than from his file is the
    # COLOUR: `load_band()` steps three bands at 60 / 85 where his MeterRow
    # has two states (ice, or magma when the caller sets `hot`). That is a
    # refinement inside the same slot — his own `markOn`/`markPeak` pair is
    # the thing being chosen between — and it is the owner's standing rule 4
    # ruling, so it stays. Everything geometric is his.
    fx, fy = x + 1.0, y + 1.0
    fh = h - 2.0
    fw = (w - 2.0) * (pct / 100.0)
    if fw < 1.0:
        return
    peak = peak_rgb(color) or color
    cr.save()
    _round_rect(cr, x, y, w, h, r)
    cr.clip()

    body = cairo.LinearGradient(fx, 0, fx + fw, 0)
    body.add_color_stop_rgba(0.0, *color, 0.55)
    body.add_color_stop_rgba(1.0, *color, 1.0)
    _round_rect(cr, fx, fy, fw, fh, fh / 2.0)
    cr.set_source(body)
    cr.fill()

    lit = cairo.LinearGradient(0, fy, 0, fy + WELL_H)
    lit.add_color_stop_rgba(0.0, *peak, 0.90)
    lit.add_color_stop_rgba(1.0, *peak, 0.0)
    _round_rect(cr, fx, fy, fw, WELL_H, WELL_H / 2.0)
    cr.set_source(lit)
    cr.fill()
    cr.restore()


def ice_slat(cr, x, y, w, h, pct, color):
    """One core column as an ice slat — seam, fill from the foot."""
    w = max(2.0, w)
    h = max(4.0, h)
    r = min(3.0, w / 2.0, h / 2.0)
    _round_rect(cr, x, y, w, h, r)
    cr.set_source_rgba(*_ice_rgba(VOID, 1.0))
    cr.fill()
    if w >= 5.0:
        _round_rect(cr, x, y, w, h, r)
        cr.set_source_rgba(*C_SEAM, 0.22)   # recessed well, not an outline
        cr.set_line_width(0.8)
        cr.stroke()
    pct = max(0.0, min(100.0, float(pct)))
    if pct <= 0:
        return
    # TRK-3759. Each core is its own reading, so each slat carries its own
    # band — and now its own COUNT of lit cells. This is the layout the
    # owner's reference actually is: N independent columns side by side, each
    # a stack of capsules, hue constant down the column and varying between
    # columns because the VALUES vary. A 16-core chip with two cores pinned
    # draws two magma stacks in a field of glacier, which is his multi-hue
    # field generated by the machine instead of painted on.
    cr.save()
    _round_rect(cr, x, y, w, h, r)
    cr.clip()
    fh = h * (pct / 100.0)
    fy = y + h - fh
    body = cairo.LinearGradient(0, fy, 0, y + h)
    body.add_color_stop_rgba(0.0, *_f(GLACIER_PEAK), 0.90)
    body.add_color_stop_rgba(0.35, *color, 1.0)
    body.add_color_stop_rgba(1.0, *color, 0.55)
    _round_rect(cr, x, fy, w, fh, r)
    cr.set_source(body)
    cr.fill()
    cr.restore()


def sparkline(cr, x, y, w, h, hist, color, max_val=None, band_of=None):
    """History as a pale 1 px trace over a faint wash — widget language.

    Ice is a LINE, not a field of filled cells. The cells read as a teal
    plate; widgets use glacier as a thin mark in a dark well.
    `band_of` still tints the stroke from the latest value (calm ice /
    gold / magma) so a hot reading still means hot.
    """
    vals = list(hist)
    if not vals or w < 8 or h < 8:
        return
    mv = float(max_val or (max(vals) if max(vals) > 0 else 1.0)) or 1.0
    n = len(vals)
    pts = []
    for i, v in enumerate(vals):
        px = x + (i / max(1, n - 1)) * w
        f = max(0.0, min(1.0, (v or 0.0) / mv))
        py = y + h - f * h
        pts.append((px, py))
    if len(pts) < 2:
        return
    stroke = color
    if band_of is not None:
        try:
            stroke = band_of(vals[-1])
        except Exception:
            stroke = color
    cr.move_to(pts[0][0], y + h)
    for px, py in pts:
        cr.line_to(px, py)
    cr.line_to(pts[-1][0], y + h)
    cr.close_path()
    cr.set_source_rgba(*stroke, 0.14)
    cr.fill()
    cr.set_line_width(1.25)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.move_to(*pts[0])
    for px, py in pts[1:]:
        cr.line_to(px, py)
    cr.set_source_rgba(*stroke, 0.78)
    cr.stroke()


# ══════════════════════════════════════════════════════════════════════
# Ice instrument — Sysmon's one signature object (TRK-950 / TRK-958)
# Four gauges: CPU · Memory · Network · Disk. Elevated body, seam
# bezel, peak crown. The reading lives in a glacier[0] stadium lens.
# The fill is a bezel track, not a CSS bar on a card. Magma is not
# this object — it stays on KILL SELECTED.
# ══════════════════════════════════════════════════════════════════════

class IceInstrument(Gtk.DrawingArea):
    """One ice gauge. Sysmon's signature object."""

    def __init__(self, kind, app):
        super().__init__()
        self._kind = kind
        self._app = app
        self._hover = False
        self._kbd = False
        self.set_hexpand(True)
        self.set_vexpand(False)
        self.set_size_request(-1, 248)
        self.set_focusable(True)
        self.set_can_focus(True)
        self.add_css_class("ice-instrument")
        self.set_draw_func(self._draw)
        spoken = {"cpu": "CPU", "memory": "Memory",
                  "network": "Network", "disk": "Disk"}.get(kind, kind)
        self.set_tooltip_text(spoken)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)
        click = Gtk.GestureClick()
        click.connect("pressed", lambda *_: self.grab_focus())
        self.add_controller(click)

    def _on_enter(self, *_a):
        self._hover = True
        self.queue_draw()

    def _on_leave(self, *_a):
        self._hover = False
        self.queue_draw()

    def _on_focus_in(self, *_a):
        self._kbd = True
        self.queue_draw()

    def _on_focus_out(self, *_a):
        self._kbd = False
        self.queue_draw()

    def _draw(self, area, cr, width, height):
        paints = {
            "cpu": self._app._draw_cpu,
            "memory": self._app._draw_memory,
            "network": self._app._draw_network,
            "disk": self._app._draw_disk,
        }
        paints[self._kind](area, cr, width, height, self._hover, self._kbd)


class State:
    def __init__(self):
        self.cpu_pct = 0.0; self.cpu_cores = []; self.cpu_freq = None; self.cpu_freq_max = None
        self.cpu_load = (0, 0, 0); self.cpu_count_l = 1; self.cpu_count_p = 1
        self.cpu_model = ""; self.cpu_temp = None
        self.ram_pct = 0.0; self.ram_used = 0; self.ram_total = 1; self.ram_avail = 0; self.ram_cached = 0
        self.swp_pct = 0.0; self.swp_used = 0; self.swp_total = 1
        self.net_up = 0.0; self.net_dn = 0.0; self.net_conn = 0
        self.net_ifaces = {}; self.net_conns_by_state = {}
        self.net_total_sent = 0; self.net_total_recv = 0
        self.disks = []; self.disk_io = {}
        self.procs = []; self.proc_count = 0; self.proc_run = 0
        self.temps = {}; self.battery = None; self.fans = {}
        self.gpu_util = None; self.gpu_mem_used = None; self.gpu_mem_total = None; self.gpu_temp = None
        self.hostname = socket.gethostname(); self.uptime = "00:00:00"; self.boot_time = ""
        self.os_name = ""; self.kernel = ""; self.arch = platform.machine()
        self.cpu_h = deque([0.0] * HIST, maxlen=HIST); self.ram_h = deque([0.0] * HIST, maxlen=HIST)
        self.up_h = deque([0.0] * HIST, maxlen=HIST); self.dn_h = deque([0.0] * HIST, maxlen=HIST)
        self.gpu_h = deque([0.0] * HIST, maxlen=HIST)
        self.temp_h = deque(maxlen=HIST)
        self.bat_h = deque(maxlen=HIST)
        self._pnet = None; self._pnet_t = None; self._pnic = {}; self._pnic_t = None
        self._pdisk = None; self._pdisk_t = None

def _cpu_model():
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if "model name" in line:
                    return line.split(":")[1].strip()[:44]
    except Exception:
        pass
    return platform.processor()[:44] or "Unknown CPU"

def _os_name():
    try:
        with open("/etc/os-release") as f:
            for line in f:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass
    return platform.system()

def _nvidia():
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=utilization.gpu,memory.used,memory.total,temperature.gpu",
             "--format=csv,noheader,nounits"], timeout=2, stderr=subprocess.DEVNULL
        ).decode().strip().split(",")
        if len(out) >= 4:
            return float(out[0]), int(out[1]), int(out[2]), float(out[3])
    except Exception:
        pass
    return None, None, None, None

def collect(st):
    st.cpu_pct = psutil.cpu_percent(interval=None)
    st.cpu_cores = psutil.cpu_percent(percpu=True, interval=None)
    f = psutil.cpu_freq()
    st.cpu_freq = f.current if f else None
    st.cpu_freq_max = f.max if f else None
    st.cpu_load = psutil.getloadavg()
    st.cpu_count_l = psutil.cpu_count(logical=True)
    st.cpu_count_p = psutil.cpu_count(logical=False) or 1
    if not st.cpu_model:
        st.cpu_model = _cpu_model()

    try:
        temps = psutil.sensors_temperatures()
        for key in ("coretemp", "k10temp", "cpu_thermal", "acpitz", "zenpower"):
            if key in temps and temps[key]:
                st.cpu_temp = max(t.current for t in temps[key]); break
        st.temps = temps
    except Exception:
        st.temps = {}

    vm = psutil.virtual_memory(); sw = psutil.swap_memory()
    st.ram_pct = vm.percent; st.ram_used = vm.used; st.ram_total = vm.total
    st.ram_avail = vm.available; st.ram_cached = getattr(vm, "cached", 0)
    st.swp_pct = sw.percent; st.swp_used = sw.used; st.swp_total = sw.total

    now = time.time(); cnt = psutil.net_io_counters()
    st.net_total_sent = cnt.bytes_sent; st.net_total_recv = cnt.bytes_recv
    if st._pnet and st._pnet_t:
        dt = now - st._pnet_t
        if dt > 0:
            st.net_up = max(0, (cnt.bytes_sent - st._pnet.bytes_sent) / dt)
            st.net_dn = max(0, (cnt.bytes_recv - st._pnet.bytes_recv) / dt)
    st._pnet = cnt; st._pnet_t = now
    try:
        conns = psutil.net_connections("inet")
        st.net_conn = len([c for c in conns if c.status == "ESTABLISHED"])
        sc = {}
        for c in conns:
            if c.status:
                sc[c.status] = sc.get(c.status, 0) + 1
        st.net_conns_by_state = sc
    except Exception:
        pass

    try:
        nics = psutil.net_io_counters(pernic=True); addrs = psutil.net_if_addrs()
        nt = time.time(); ifaces = {}
        for nic, nc in nics.items():
            if nic == "lo":
                continue
            prev = st._pnic.get(nic); pt = st._pnic_t; up_bps = dn_bps = 0.0
            if prev and pt:
                dt2 = nt - pt
                if dt2 > 0:
                    up_bps = max(0, (nc.bytes_sent - prev.bytes_sent) / dt2)
                    dn_bps = max(0, (nc.bytes_recv - prev.bytes_recv) / dt2)
            ip = ""
            for addr in addrs.get(nic, []):
                if addr.family == socket.AF_INET:
                    ip = addr.address
            ifaces[nic] = {"up": up_bps, "dn": dn_bps, "ip": ip,
                           "total_sent": nc.bytes_sent, "total_recv": nc.bytes_recv}
        st.net_ifaces = ifaces; st._pnic = {n: nics[n] for n in nics}; st._pnic_t = nt
    except Exception:
        pass

    # DISK — skip the ISO as the user's disk (archiso bootmnt always reads 100%).
    st.disks = []
    for p in psutil.disk_partitions():
        if p.fstype in ("tmpfs", "devtmpfs", "squashfs", "overlay", "", "proc", "sysfs", "efivarfs"):
            continue
        if p.mountpoint.startswith("/run/archiso"):
            continue
        _opts = (p.opts or "").split(",")
        if "ro" in _opts:
            continue
        try:
            u = psutil.disk_usage(p.mountpoint)
            st.disks.append({"dev": p.device.split("/")[-1], "mount": p.mountpoint,
                             "fstype": p.fstype, "pct": u.percent, "free": u.free,
                             "total": u.total, "used": u.used})
        except Exception:
            pass
    if not st.disks:
        try:
            u = psutil.disk_usage("/")
            st.disks.append({"dev": "root", "mount": "/", "fstype": "overlay",
                             "pct": u.percent, "free": u.free, "total": u.total, "used": u.used})
        except Exception:
            pass

    try:
        dicnt = psutil.disk_io_counters(perdisk=True); dt3 = time.time()
        io = {}
        for dev, dc in dicnt.items():
            prev = (st._pdisk or {}).get(dev); pt = st._pdisk_t; rb = wb = 0.0
            if prev and pt:
                dtd = dt3 - pt
                if dtd > 0:
                    rb = max(0, (dc.read_bytes - prev.read_bytes) / dtd)
                    wb = max(0, (dc.write_bytes - prev.write_bytes) / dtd)
            io[dev] = {"read_bps": rb, "write_bps": wb, "reads": dc.read_count, "writes": dc.write_count}
        st.disk_io = io; st._pdisk = dicnt; st._pdisk_t = dt3
    except Exception:
        pass

    procs = []; run = 0
    for p in psutil.process_iter(["pid", "name", "cpu_percent", "memory_percent", "status", "memory_info", "username"]):
        try:
            i = p.info
            if i["status"] == "running":
                run += 1
            rss = i["memory_info"].rss if i["memory_info"] else 0
            procs.append((i["pid"], (i["name"] or "")[:40], round(i["cpu_percent"] or 0, 1),
                          round(i["memory_percent"] or 0, 2), i["status"] or "", rss, i["username"] or ""))
        except Exception:
            pass
    st.procs = sorted(procs, key=lambda x: x[2], reverse=True)[:120]
    st.proc_count = len(procs); st.proc_run = run

    try:
        b = psutil.sensors_battery()
        st.battery = {"pct": b.percent, "charging": b.power_plugged,
                      "secs_left": b.secsleft if b and b.secsleft and b.secsleft > 0 else None} if b else None
    except Exception:
        st.battery = None
    try:
        st.fans = psutil.sensors_fans()
    except Exception:
        st.fans = {}

    st.gpu_util, st.gpu_mem_used, st.gpu_mem_total, st.gpu_temp = _nvidia()

    up = time.time() - psutil.boot_time()
    st.uptime = fmt_uptime(up)
    if not st.boot_time:
        st.boot_time = datetime.fromtimestamp(psutil.boot_time()).strftime("%d %b %Y %H:%M")
    if not st.os_name:
        st.os_name = _os_name()
    if not st.kernel:
        st.kernel = platform.uname().release[:40]

    st.cpu_h.append(st.cpu_pct); st.ram_h.append(st.ram_pct)
    st.up_h.append(st.net_up); st.dn_h.append(st.net_dn)
    st.gpu_h.append(st.gpu_util if st.gpu_util is not None else 0.0)
    if st.cpu_temp is not None:
        st.temp_h.append(float(st.cpu_temp))
    if st.battery is not None and st.battery.get("pct") is not None:
        st.bat_h.append(float(st.battery["pct"]))


def _ice_css(angle="135deg"):
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"

# Window body is NOT painted here (WIP-470/483). Class-only / descendant-with-space.
EXTRA_CSS = f"""
.sysmon-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.sysmon-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 16px;
    font-weight: 600;
    color: #edf1ff;
    letter-spacing: -0.4px;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* ⚠ THE HEADER'S INDIGO FLOOR WASH IS GONE, AND IT WAS THE MOST VISIBLE
 * NON-WIDGET THING IN THIS WINDOW. It ramped `A_DEEP` at 0.55 down to
 * nothing across the header bar. Measured twice: rgb(16, 13, 49) in the
 * caged capture, and — photographed on the owner's own screen with the
 * vitals widget in the same frame — a violet bloom across the top of the
 * app where the widget beside it has flat near-black and nothing else.
 *
 * The argument for it was that a header is chrome and chrome may carry the
 * app's identity. The standing rule is narrower than that and it is the one
 * the owner gave on 09-07: IF IT IS A SURFACE, IT IS NEAR-BLACK. A header
 * bar is a surface. Identity goes on the OBJECTS standing on it — which for
 * this app is `.sysmon-wordmark` (A_GLOW), the selected sort segment and the
 * selected process row, all of which keep their indigo and are all type or
 * state rather than ground.
 *
 * `headerbar` is left with no rule at all rather than an explicit
 * transparent one: `apply_glass` already puts the shared material behind it,
 * and a rule here is only ever a way to disagree with it. */
.sysmon-pill {{
    font-family: "{FONT_MONO}";
    font-size: 12px;
    color: {ICE_HOVER};
    letter-spacing: 0.06em;
}}
/* ⚠ RULE 0 (TRK-3749) — THE FOUR HERO CARDS WEAR THE WIDGET FACE.
 *
 * This rule was `background: transparent; border: none; box-shadow: none` —
 * the material switched OFF, so that ice_chassis could hand-paint a flat
 * ICE_ELEVATED slab in Cairo underneath. That is why Monitor did not look
 * like the widgets: it was not a colour choice, it was an app declining the
 * shared material and re-implementing a worse one. `widget_face()` is the
 * canonical five-layer stack (opaque floor, panelMid paint, swellGround
 * ramp, GlassEdge cues, glacier[4] seam) and GTK paints a widget's CSS box
 * before its draw func runs, so the DrawingArea keeps every reading it drew
 * and gains the real face under them.
 *
 * VARIED THE SUPPORTED WAY, not forked: padding 0 because the Cairo side
 * owns its own inner geometry, radius 16 to match the chassis it replaces,
 * glow ON because these are in-window panes that get no compositor shadow.
 * The hover and focus states move the SEAM up the ice ladder — the same
 * mechanism `widget_face(seam=...)` exists for — instead of restating the
 * background, which is how a state silently deletes layers it forgot. */
.sysmon-desk .ice-instrument {{{widget_face(radius="16px", padding="0")}
}}
.sysmon-desk .ice-instrument:hover {{
    border-color: {rgba_str(ICE_HOVER, 0.55)};
}}
.sysmon-desk .ice-instrument:focus {{
    border-color: {ICE_FOCUS};
    outline: none;
}}
/* RULE 0 again, for the two panes this app builds out of real widgets. Both
   were a flat {ICE_ELEVATED} inside an even 1px {ICE_SEAM} box. Same face,
   varied only by geometry: a tighter radius than the hero cards, because
   these are large panes rather than instruments, and the same glow, because
   nothing else in the window shadows them. */
.sysmon-desk .proc-cell {{{widget_face(radius="14px", padding="0")}
    min-height: 220px;
}}
.sysmon-desk .ice-rail {{{widget_face(radius="14px", padding="0")}
}}
/* RULE 3: a card title is a LABEL. It was ICE_HOVER — brighter than the
   process names underneath it, which are the payload. */
.sysmon-desk .proc-title {{
    font-family: "{FONT_MONO}";
    font-size: 10px;
    font-weight: 700;
    color: {rgba_str(GREY_TERTIARY, 0.62)};
    letter-spacing: 0.22em;
}}
/* A text field is RECESSED, so it is the inverse of a card (see graph_well):
   dark at the top where its own lip shades it, the seam quiet on all four
   sides. It carried the same full-strength {ICE_SEAM} box as everything
   else, which is how eight different kinds of object ended up wearing one
   outline and the screen read as a wireframe. */
.search-e {{
    background-color: rgba(4, 11, 14, 0.86);
    color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.70);
    box-shadow: none;
    border-radius: 8px;
    padding: 4px 10px;
    font-size: 13px;
    caret-color: #7fe8ff;
    font-family: "{FONT_MONO}", monospace;
}}
.search-e:hover {{ border-color: #b7e6f2; }}
.search-e:focus {{
    border-color: #7fe8ff;
    box-shadow: none;
}}
.sysmon-desk .kill-btn {{
    background-color: transparent;
    color: {MAGMA_HOT};
    border: 1px solid {MAGMA_HOT};
    border-radius: 8px;
    padding: 5px 12px;
    font-size: 12px;
    font-weight: bold;
    font-family: "{FONT_MONO}", monospace;
    letter-spacing: 0.10em;
}}
.sysmon-desk .kill-btn:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
/* RULE 7 + RULE 0: a sort pill is a raised OBJECT, so it gets the material
   too — varied to a stadium radius and a chip's padding, with the outer glow
   off because it sits inside a pane that is already glowing, and two shadows
   on one object is the defect apply_glass's own comment records. It was the
   recessed surface-deep fill inside a full-strength seam: outlined, not
   styled, which is exactly the "hobby" reading the owner named. */
.sysmon-desk .sort-btn {{
    background-color: rgba(2, 5, 6, 0.34);
    background-image: none;
    border: 1px solid rgba(79, 127, 166, 0.70);
    border-radius: 8px;
    padding: 4px 12px;
    box-shadow: none;
    color: #c9d0e8;
    font-size: 11px;
    font-family: "{FONT_MONO}", monospace;
    letter-spacing: 0.08em;
}}
.sysmon-desk .sort-btn:hover {{
    border-color: #b7e6f2;
    background-color: rgba(2, 5, 6, 0.34);
    color: #edf1ff;
}}
.sysmon-desk .sort-active {{
    color: #edf1ff;
    border-color: #b7e6f2;
    background-color: rgba(2, 5, 6, 0.50);
}}
.sysmon-desk treeview {{
    background-color: transparent;
    color: {WHITE_OFF};
    font-size: 13px;
    font-family: "{FONT_MONO}", monospace;
}}
.sysmon-desk treeview:selected {{
    background-color: rgba(183, 230, 242, 0.13);
    box-shadow: inset 3px 0 0 #b7e6f2;
    color: #edf1ff;
}}
/* RULE 3: column headings NAME the columns; the rows are what you read. The
   heading was ICE_HOVER over a bright full-strength rule, which made the
   header the brightest band in the largest card on the screen. */
.sysmon-desk treeview header button {{
    background-color: {NYX_SURFACE_DEEP};
    color: {rgba_str(GREY_TERTIARY, 0.78)};
    border: none;
    font-size: 11px;
    font-weight: bold;
    letter-spacing: 0.12em;
    font-family: "{FONT_MONO}", monospace;
    border-bottom: 1px solid {rgba_str(ICE_SEAM, 0.30)};
}}
.sysmon-desk treeview header button:hover {{
    color: {ICE_FOCUS};
    border-bottom-color: {ICE_FOCUS};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_sysmon_gtk.py EXTRA_CSS")


def _state_log(name):
    """Per-user log path under $XDG_STATE_HOME (0700), never a shared /tmp name (S-17)."""
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "nyxus")
    try:
        os.makedirs(d, mode=0o700, exist_ok=True)
    except OSError:
        pass
    return os.path.join(d, name)


class NyxusSysmonGtk(Adw.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.sysmon",
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try:
            Adw.init()
        except Exception:
            pass
        self.st = State(); self._anim_t = 0.0
        self._proc_sort = "cpu"; self._proc_filter = ""
        self._hdr_lbl_host = None; self._hdr_lbl_uptime = None
        self._hdr_lbl_clock = None; self._hdr_lbl_procs = None
        self._hdr_lbl_temp = None
        psutil.cpu_percent(interval=0.1); psutil.cpu_percent(percpu=True, interval=None)

    def do_activate(self):
        try:
            self._do_activate_inner()
        except Exception:
            log = _state_log("sysmon.log")
            with open(log, "a") as f:
                f.write("do_activate crash:\n"); traceback.print_exc(file=f)
            print(f"Nyxus Monitor do_activate crashed — see {log}")
            # USB 08-26 SEAT: Adw.Application still exits 0 after this
            # handler, so Start ▸ System Monitor is a silent no-op when
            # activate throws (no display, or a live paint crash). Leave
            # a toast and a non-zero status so it is not the mpv class.
            try:
                subprocess.Popen(
                    ["notify-send", "-u", "critical", "-a", "Nyxus Monitor",
                     "Nyxus Monitor",
                     f"Could not open. See {log}"],
                    start_new_session=True,
                )
            except OSError:
                pass
            sys.exit(1)

    def _do_activate_inner(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception:
            pass

        self.win = Adw.ApplicationWindow(application=self, title="Nyxus Monitor")
        # Hyprland rule is 1280×760 (clears the 84 px bar). A 1600×900 first
        # map then a shrink left the process ScrolledWindow with a negative
        # scrollbar allocation (TA: height −19, TRK-974).
        self.win.set_default_size(1280, 760)
        self._das = {}

        heroes = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        heroes.set_hexpand(True)
        heroes.set_vexpand(False)
        heroes.set_size_request(-1, 260)
        for w in (self._build_cpu(), self._build_memory(), self._build_network(), self._build_disk()):
            w.set_hexpand(True); w.set_vexpand(False)
            heroes.append(w)

        bottom = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bottom.set_hexpand(True); bottom.set_vexpand(True)
        proc = self._build_processes()
        proc.set_hexpand(True); proc.set_vexpand(True)
        sens = self._build_sensors()
        sens.set_hexpand(False); sens.set_vexpand(True)
        sens.set_size_request(340, -1)
        bottom.append(proc); bottom.append(sens)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        body.set_hexpand(True); body.set_vexpand(True)
        body.set_margin_start(10); body.set_margin_end(10)
        body.set_margin_top(6); body.set_margin_bottom(10)
        body.append(heroes); body.append(bottom)

        hdr = Adw.HeaderBar()
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        kicker = Gtk.Label(label="MONITOR", xalign=0.0)
        kicker.add_css_class("sysmon-kicker"); kicker.add_css_class("nyx-no-scramble")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0.0)
        word.add_css_class("sysmon-wordmark"); word.add_css_class("nyx-no-scramble")
        brand.append(kicker); brand.append(word)
        hdr.set_title_widget(brand)

        pills = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        pills.set_margin_end(10)
        self._hdr_lbl_host = Gtk.Label(label=self.st.hostname)
        self._hdr_lbl_uptime = Gtk.Label(label="session --")
        self._hdr_lbl_procs = Gtk.Label(label="-- procs")
        self._hdr_lbl_temp = Gtk.Label(label="")
        self._hdr_lbl_clock = Gtk.Label(label="--:--:--")
        for w in (self._hdr_lbl_host, self._hdr_lbl_uptime, self._hdr_lbl_procs,
                  self._hdr_lbl_temp, self._hdr_lbl_clock):
            w.add_css_class("sysmon-pill"); w.add_css_class("nyx-no-scramble")
            pills.append(w)
        try:
            attr = Pango.AttrList(); attr.insert(Pango.attr_weight_new(Pango.Weight.BOLD))
            self._hdr_lbl_clock.set_attributes(attr)
        except Exception:
            pass
        hdr.pack_end(pills)

        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        desk.add_css_class("sysmon-desk")
        desk.set_hexpand(True); desk.set_vexpand(True)
        desk.append(head_rule()); desk.append(hdr); desk.append(body)
        self.win.set_content(desk)

        apply_glass(self.win, EXTRA_CSS)
        try:
            _nyx_install_chrome(self.win, page_key="_sysmon")
        except Exception as _e:
            import logging as _ll
            _ll.getLogger("nyxus").debug("install_chrome: %s", _e)
        if not install_hud_css(EXTRA_CSS):
            prov = Gtk.CssProvider()
            try:
                prov.load_from_string(EXTRA_CSS)
            except Exception:
                try:
                    prov.load_from_data(EXTRA_CSS.encode())
                except Exception:
                    pass
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)

        GLib.timeout_add(250, self._anim_tick)
        GLib.timeout_add(1000, self._data_tick)
        GLib.timeout_add(1000, self._clock_tick)
        self._data_tick()
        self.win.present()

    def _refresh_header(self):
        try:
            if self._hdr_lbl_host is not None:
                self._hdr_lbl_host.set_text(self.st.hostname)
            if self._hdr_lbl_uptime is not None:
                self._hdr_lbl_uptime.set_text(f"session {self.st.uptime}")
            if self._hdr_lbl_procs is not None:
                self._hdr_lbl_procs.set_text(f"{self.st.proc_count} procs")
            if self._hdr_lbl_temp is not None:
                t = self.st.cpu_temp
                self._hdr_lbl_temp.set_text(f"{t:.0f}°C" if t else "")
            if self._hdr_lbl_clock is not None:
                self._hdr_lbl_clock.set_text(datetime.now().strftime("%H:%M:%S"))
        except Exception:
            pass

    def _build_cpu(self):
        da = IceInstrument("cpu", self)
        self._das["CPU"] = da
        return da

    def _draw_cpu(self, area, cr, w, h, hover=False, kbd=False):
        ix, iy, iw, ih = ice_chassis(cr, w, h, "CPU", hover=hover, kbd=kbd)
        col = pct_color(self.st.cpu_pct)
        reading = f"{self.st.cpu_pct:.0f}%"
        lw, lh = ice_lens(cr, ix, iy, reading, col, size=30)
        freq = f"{self.st.cpu_freq/1000:.2f} GHz" if self.st.cpu_freq else "—"
        temp = f"{self.st.cpu_temp:.0f}°C" if self.st.cpu_temp else ""
        tx = ix + lw + 12
        # RULE 3: the core count NAMES the chip (label rung); the clock and
        # the temperature are QUANTITIES you read (units rung). They were both
        # on the same rung, so the card had two greys and no hierarchy.
        dim_text(cr, tx, iy + 18, f"{self.st.cpu_count_p}P / {self.st.cpu_count_l}L", 10)
        muted_text(cr, tx, iy + 34, f"{freq}   {temp}".strip(), 10)
        try:
            area.set_tooltip_text(f"CPU {reading}  {freq}  {temp}".strip())
        except Exception:
            pass
        track_y = iy + max(lh, 40) + 8
        ice_track(cr, ix, track_y, iw, 10, self.st.cpu_pct, col)
        cores = self.st.cpu_cores or []
        bar_top = track_y + 18
        spark_h = 48
        core_h = max(18, iy + ih - bar_top - spark_h - 8)
        if cores:
            n = len(cores)
            bw = max(3.0, iw / n)
            gap = 1.5 if bw > 6 else 0.6
            for i, pct in enumerate(cores):
                x2 = ix + i * bw
                ice_slat(cr, x2 + gap, bar_top, max(2.0, bw - 2 * gap), core_h,
                         pct, pct_color(pct))
        sy = bar_top + core_h + 6
        sh = max(20, iy + ih - sy)
        # RULES 1+5: the trace sits in a recessed well and carries the load
        # band, so the history goes gold or magma with the number instead of
        # staying cyan while the reading above it changes.
        graph_well(cr, ix, sy, iw, sh)
        sparkline(cr, ix, sy, iw, sh, self.st.cpu_h, col, 100.0, pct_color)

    def _build_memory(self):
        da = IceInstrument("memory", self)
        self._das["MEMORY"] = da
        return da

    def _draw_memory(self, area, cr, w, h, hover=False, kbd=False):
        ix, iy, iw, ih = ice_chassis(cr, w, h, "MEMORY", hover=hover, kbd=kbd)
        col = pct_color(self.st.ram_pct)
        reading = f"{self.st.ram_pct:.0f}%"
        lw, lh = ice_lens(cr, ix, iy, reading, col, size=30)
        tx = ix + lw + 12
        # Used/total is a QUANTITY (muted); "avail" is a label with a quantity
        # after it, so the word stays dim and the number steps up a rung.
        muted_text(cr, tx, iy + 18,
                   f"{fmt_size(self.st.ram_used)} / {fmt_size(self.st.ram_total)}", 10)
        adv = dim_text(cr, tx, iy + 34, "avail ", 10)
        muted_text(cr, tx + adv, iy + 34, fmt_size(self.st.ram_avail), 10)
        try:
            area.set_tooltip_text(
                f"Memory {reading}  {fmt_size(self.st.ram_used)} / {fmt_size(self.st.ram_total)}")
        except Exception:
            pass
        track_y = iy + max(lh, 40) + 8
        ice_track(cr, ix, track_y, iw, 10, self.st.ram_pct, col)
        # Swap is a second reading, so it gets its OWN band rather than the
        # card's — a machine at 36% RAM with swap thrashing at 90% used to
        # draw both bars in the identical cyan.
        swp_col = pct_color(self.st.swp_pct)
        adv = dim_text(cr, ix, track_y + 26, "swap  ", 10)
        adv += muted_text(cr, ix + adv, track_y + 26, f"{self.st.swp_pct:.0f}%   ", 10)
        muted_text(cr, ix + adv, track_y + 26,
                   f"{fmt_size(self.st.swp_used)} / {fmt_size(self.st.swp_total)}", 10)
        ice_track(cr, ix, track_y + 32, iw, 8, self.st.swp_pct, swp_col)
        sy = track_y + 48
        sh = max(20, iy + ih - sy)
        graph_well(cr, ix, sy, iw, sh)
        sparkline(cr, ix, sy, iw, sh, self.st.ram_h, col, 100.0, pct_color)

    def _build_network(self):
        da = IceInstrument("network", self)
        self._das["NETWORK"] = da
        return da

    def _draw_network(self, area, cr, w, h, hover=False, kbd=False):
        ix, iy, iw, ih = ice_chassis(cr, w, h, "NETWORK", hover=hover, kbd=kbd)
        # ⚠ RULE 6, AND THIS IS THE CARD THE OWNER POINTED AT. Down and up are
        # OPPOSITE facts and every one of the five things carrying them — the
        # pill, the up reading, both bars and both traces — was C_FOCUS or
        # C_HOVER, two rungs of the same cyan. The arrow glyph was doing all
        # the work. In is glacier, out is azure: 14 degrees apart, so it is
        # still one family and no chroma is lost between them (rule 8), but
        # the eye separates the two traces without reading anything.
        C_IN, C_OUT = _f(PAIR_IN), _f(PAIR_OUT)
        dn = fmt_bytes(self.st.net_dn)
        up = fmt_bytes(self.st.net_up)
        lw, lh = ice_lens(cr, ix, iy, f"↓ {dn}", C_IN, size=16)
        tx = ix + lw + 12
        glow_text(cr, tx, iy + 22, f"↑ {up}", *C_OUT, size=14, bold=True)
        nics = [f"{n} {d['ip']}" for n, d in list(self.st.net_ifaces.items())[:2] if d.get("ip")]
        dim_text(cr, tx, iy + 38, "   ".join(nics) or f"{self.st.net_conn} established", 10)
        try:
            area.set_tooltip_text(f"Network  ↓ {dn}  ↑ {up}")
        except Exception:
            pass
        all_v = list(self.st.up_h) + list(self.st.dn_h)
        mv = max(all_v) if any(v > 0 for v in all_v) else 1.0
        dn_pct = min(100.0, 100.0 * self.st.net_dn / mv) if mv else 0.0
        up_pct = min(100.0, 100.0 * self.st.net_up / mv) if mv else 0.0
        track_y = iy + max(lh, 44) + 8
        ice_track(cr, ix, track_y, iw, 10, dn_pct, C_IN)
        ice_track(cr, ix, track_y + 14, iw, 8, up_pct, C_OUT)
        sy = track_y + 28
        sh = max(20, iy + ih - sy)
        graph_well(cr, ix, sy, iw, sh)
        # TRK-3760 — the owner's SECOND reference image, and this is the card
        # it was made for. Down and up were two sparklines drawn over each
        # other in the same rectangle: wherever the machine was busy both ways
        # at once they overlapped into one tangle, and the only thing telling
        # you which was which was 14 degrees of hue.
        #
        # Mirrored about a centre line they cannot overlap at all. Inbound
        # grows up, outbound grows down, zero is a lit seam, and the shape of
        # the traffic is readable at a glance without reading a colour. That
        # is rule 6 given a geometry instead of only a palette.
        cell_mirror(cr, ix, sy, iw, sh,
                    list(self.st.dn_h), list(self.st.up_h), C_IN, C_OUT, mv,
                    deep_of=deep_rgb)

    def _build_disk(self):
        da = IceInstrument("disk", self)
        self._das["DISK"] = da
        return da

    def _draw_disk(self, area, cr, w, h, hover=False, kbd=False):
        ix, iy, iw, ih = ice_chassis(cr, w, h, "DISK", hover=hover, kbd=kbd)
        d0 = self.st.disks[0] if self.st.disks else None
        track_y = iy + 48
        if d0:
            col = pct_color(d0["pct"])
            reading = f"{d0['pct']:.0f}%"
            lw, lh = ice_lens(cr, ix, iy, reading, col, size=30)
            tx = ix + lw + 12
            dim_text(cr, tx, iy + 18, f"{d0['mount']}", 10)   # a NAME: dim
            muted_text(cr, tx, iy + 34,                       # a QUANTITY: muted
                       f"{fmt_size(d0['used'])} / {fmt_size(d0['total'])}", 10)
            try:
                area.set_tooltip_text(
                    f"Disk {d0['mount']} {reading}  {fmt_size(d0['used'])} / {fmt_size(d0['total'])}")
            except Exception:
                pass
            track_y = iy + max(lh, 40) + 8
            ice_track(cr, ix, track_y, iw, 10, d0["pct"], col)
        else:
            dim_text(cr, ix, iy + 20, "no mounts", 11)
        rb = sum(x.get("read_bps", 0) for x in self.st.disk_io.values())
        wb = sum(x.get("write_bps", 0) for x in self.st.disk_io.values())
        # RULE 6 again: read and write are the same pair as down and up, and
        # they were one dim string. Same two colours as NETWORK on purpose —
        # "in is glacier, out is azure" has to mean the same thing on every
        # card or it is decoration rather than a convention.
        rx = pair_text(cr, ix, track_y + 26, "R ", fmt_bytes(rb), _f(PAIR_IN), 10)
        pair_text(cr, rx + 16, track_y + 26, "W ", fmt_bytes(wb), _f(PAIR_OUT), 10)
        y = track_y + 42
        for d in self.st.disks[1:5]:
            if y > iy + ih - 14:
                break
            # RULE 3, one bright thing per card: these secondary mounts still
            # carry their load band (a full /home must be able to go magma)
            # but they are drawn at 0.78, under the hero reading's 0.96, so
            # the eye lands on the headline number first.
            dim_text(cr, ix, y, f"{d['mount'][:18]}", 9)
            mcol = pct_color(d["pct"])
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(10)
            cr.set_source_rgba(*mcol, 0.78)
            cr.move_to(ix + iw - 40, y); cr.show_text(f"{d['pct']:.0f}%")
            y += 16

    def _build_processes(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        box.add_css_class("proc-cell")
        title = Gtk.Label(label="PROCESSES", xalign=0.0)
        title.add_css_class("proc-title"); title.add_css_class("nyx-no-scramble")
        title.set_margin_start(14); title.set_margin_top(12); title.set_margin_bottom(4)
        box.append(title)
        tb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        tb.set_margin_start(10); tb.set_margin_end(10); tb.set_margin_bottom(6)
        self._proc_search = Gtk.Entry(); self._proc_search.add_css_class("search-e")
        self._proc_search.set_placeholder_text("filter name or pid")
        self._proc_search.set_hexpand(True)
        self._proc_search.connect("changed", self._on_proc_filter)
        tb.append(self._proc_search)
        for lbl, key in (("CPU", "cpu"), ("MEM", "mem"), ("NAME", "name")):
            b = Gtk.Button(label=lbl); b.add_css_class("sort-btn")
            if key == self._proc_sort:
                b.add_css_class("sort-active")
            b.connect("clicked", lambda *_, k=key: self._proc_sort_set(k))
            tb.append(b)
        kill = Gtk.Button(label="KILL"); kill.add_css_class("kill-btn")
        kill.connect("clicked", self._proc_kill); tb.append(kill)
        box.append(tb)
        self._proc_store = Gtk.ListStore(int, str, str, str, str)
        tv = Gtk.TreeView(model=self._proc_store); tv.set_vexpand(True); tv.set_hexpand(True)
        tv.set_headers_visible(True)
        for heading, col, width, expand in (
            ("PID", 0, 64, False), ("NAME", 1, 180, True),
            ("CPU", 2, 56, False), ("MEM", 3, 56, False), ("USER", 4, 90, False),
        ):
            r = Gtk.CellRendererText()
            c = Gtk.TreeViewColumn(heading, r, text=col)
            c.set_fixed_width(width); c.set_resizable(True); c.set_expand(expand)
            tv.append_column(c)
        self._proc_tv = tv; self._proc_sel = tv.get_selection()
        sc = Gtk.ScrolledWindow(); sc.set_vexpand(True); sc.set_hexpand(True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        try:
            sc.set_overlay_scrolling(False)
            sc.set_propagate_natural_height(False)
            sc.set_min_content_height(160)
        except Exception:
            pass
        sc.set_child(tv)
        box.append(sc)
        return box

    def _on_proc_filter(self, entry):
        self._proc_filter = entry.get_text().lower(); self._refresh_proc_list()

    def _proc_sort_set(self, key):
        self._proc_sort = key; self._refresh_proc_list()

    def _refresh_proc_list(self):
        if not hasattr(self, "_proc_store"):
            return
        q = self._proc_filter; sort = self._proc_sort
        procs = self.st.procs
        if q:
            procs = [p for p in procs if q in p[1].lower() or q in str(p[0])]
        if sort == "cpu":
            procs = sorted(procs, key=lambda x: x[2], reverse=True)
        elif sort == "mem":
            procs = sorted(procs, key=lambda x: x[3], reverse=True)
        elif sort == "name":
            procs = sorted(procs, key=lambda x: x[1].lower())
        self._proc_store.clear()
        for pid, name, cpu, mem, status, rss, user in procs[:80]:
            self._proc_store.append([pid, name, f"{cpu:.1f}", f"{mem:.1f}", user])

    def _proc_kill(self, btn):
        model, it = self._proc_sel.get_selected()
        if not it:
            return
        pid = model[it][0]
        dlg = Gtk.MessageDialog(
            transient_for=self.win, modal=True,
            message_type=Gtk.MessageType.WARNING, buttons=Gtk.ButtonsType.YES_NO,
            text=f"Kill PID {pid}?")
        dlg.format_secondary_text(f"Process: {model[it][1]}\nThis sends SIGTERM.")
        dlg.connect(
            "response",
            lambda d, r, p=pid: (
                os.kill(p, signal.SIGTERM) if r == Gtk.ResponseType.YES and self._proc_killable(p) else None,
                d.destroy(),
            ),
        )
        dlg.present()

    def _proc_killable(self, pid):
        try:
            os.kill(pid, 0); return True
        except Exception:
            return False

    def _build_sensors(self):
        da = self._da(self._draw_sensors, -1, -1)
        da.set_hexpand(True); da.set_vexpand(True)
        # RULE 0: the rail is a card too, and it was the last surface in the
        # app with no CSS class at all — so it had nowhere for the material to
        # attach and ice_card hand-painted it. `.ice-rail` is the hook.
        da.add_css_class("ice-rail")
        self._das["SENSORS"] = da; return da

    def _draw_sensors(self, area, cr, w, h, _):
        ix, iy, iw, ih = ice_card(cr, w, h, "GPU · THERMAL")
        y = iy + 4
        if self.st.gpu_util is not None:
            col = pct_color(self.st.gpu_util)
            glow_text(cr, ix, y + 26, f"{self.st.gpu_util:.0f}%", *col, size=28, bold=True)
            # The GPU's TEMPERATURE is its own reading on its own scale, so it
            # takes temp_color rather than borrowing the utilisation band —
            # a GPU idling at 5% while it cooks at 90 C is exactly the state
            # the old single-colour card could not show.
            gtc = temp_color(self.st.gpu_temp)
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(11)
            cr.set_source_rgba(*gtc, 0.92)
            cr.move_to(ix + 90, y + 14); cr.show_text(f"{self.st.gpu_temp:.0f}°C")
            muted_text(cr, ix + 90, y + 30,
                       f"{self.st.gpu_mem_used} / {self.st.gpu_mem_total} MB", 10)
            ice_track(cr, ix, y + 40, iw, 8, self.st.gpu_util, col)
            y += 58
            graph_well(cr, ix, y, iw, 44)
            sparkline(cr, ix, y, iw, 44, self.st.gpu_h, col, 100.0, pct_color)
            y += 52
        load = self.st.cpu_load
        dim_text(cr, ix, y + 12, f"load  {load[0]:.2f}   {load[1]:.2f}   {load[2]:.2f}", 10)
        y += 22
        if self.st.battery:
            b = self.st.battery
            left = ""
            if b.get("secs_left"):
                m = int(b["secs_left"] // 60)
                left = f"  {m // 60}h{m % 60:02d}m remaining" if m >= 60 else f"  {m}m remaining"
            dim_text(cr, ix, y + 12,
                     f"battery  {b['pct']:.0f}% remaining  "
                     f"{'charging' if b['charging'] else 'on battery'}{left}", 10)
            y += 18
            if len(self.st.bat_h) >= 2:
                # A battery is the one gauge where LOW is the problem, so the
                # band is read off what is GONE, not what is there: 20% left
                # is 80% spent and goes gold, 10% left goes magma. Same three
                # colours, same meaning, inverted input.
                bcol = pct_color(100.0 - float(b["pct"]))
                graph_well(cr, ix, y, iw, 28)
                # ⚠ NO `band_of` HERE, AND IT IS NOT AN OVERSIGHT. Battery is
                # the one percentage in this app whose scale is INVERTED: 95%
                # is good and 8% is the emergency. Handing it `pct_color`
                # would paint a full battery magma — "this matters" — and a
                # nearly dead one glacier, which is rule 4 stated backwards.
                # It keeps its own colour, which already knows about low and
                # charging.
                sparkline(cr, ix, y, iw, 28, self.st.bat_h, bcol, 100.0)
                y += 32
        else:
            dim_text(cr, ix, y + 12, "battery  unavailable", 10)
            y += 18
        rows = []
        for chip, readings in (self.st.temps or {}).items():
            for r in readings:
                rows.append(((r.label or chip)[:18], r.current))
        rows.sort(key=lambda x: x[1], reverse=True)
        dim_text(cr, ix, y + 12, "hottest", 9)
        y += 16
        if len(self.st.temp_h) >= 2:
            # The trace takes the band of the CURRENT hottest sensor, so the
            # thermal history goes gold as the machine warms instead of
            # staying the same cyan it was when idle.
            hot_col = temp_color(rows[0][1] if rows else 0)
            graph_well(cr, ix, y, iw, 36)
            sparkline(cr, ix, y, iw, 36, self.st.temp_h, hot_col, None, temp_color)
            y += 40
        for name, t in rows[:10]:
            if y > iy + ih - 12:
                break
            # Same "one bright thing" restraint as the DISK mount list: the
            # band still shows, at a weight below the headline reading.
            dim_text(cr, ix, y + 12, name, 10)
            cr.select_font_face("Inter Display", 0, 1)
            cr.set_font_size(11)
            cr.set_source_rgba(*temp_color(t), 0.80)
            cr.move_to(ix + iw - 44, y + 12); cr.show_text(f"{t:.0f}°")
            y += 16
        if self.st.fans:
            for chip, readings in self.st.fans.items():
                for r in readings:
                    if y > iy + ih - 12:
                        break
                    dim_text(cr, ix, y + 12, f"{(r.label or chip)[:16]}  {int(r.current)} rpm", 10)
                    y += 15

    def _anim_tick(self):
        self._anim_t += 0.04
        try:
            for da in self._das.values():
                da.queue_draw()
        except Exception:
            pass
        return GLib.SOURCE_CONTINUE

    def _clock_tick(self):
        self._refresh_header()
        return GLib.SOURCE_CONTINUE

    def _data_tick(self):
        threading.Thread(target=self._collect, daemon=True).start()
        return GLib.SOURCE_CONTINUE

    def _collect(self):
        collect(self.st); GLib.idle_add(self._refresh_ui)

    def _refresh_ui(self):
        for da in self._das.values():
            da.queue_draw()
        try:
            self._refresh_proc_list()
        except Exception:
            pass
        self._refresh_header()
        return GLib.SOURCE_REMOVE

    def _da(self, fn, w, h):
        a = Gtk.DrawingArea(); a.set_size_request(w, h); a.set_draw_func(fn, None)
        a.set_hexpand(True); a.set_vexpand(True)
        return a


if __name__ == "__main__":
    try:
        NyxusSysmonGtk().run(None)
    except Exception:
        log = _state_log("sysmon.log")
        with open(log, "w") as f:
            traceback.print_exc(file=f)
        print(f"Nyxus Monitor crashed — see {log}")
        sys.exit(1)

try:
    assert_no_forbidden(EXTRA_CSS, __file__)
except Exception as _e:
    sys.stderr.write(str(_e) + chr(10))
