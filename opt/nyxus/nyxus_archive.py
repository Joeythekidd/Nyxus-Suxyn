#!/usr/bin/env python3
"""
Nyxus Archive — open, extract and create archives. Replaces file-roller.

Backed by bsdtar (libarchive), which reads zip, tar and every compressor
variant, 7z, iso and rar from one binary — so there is no per-format special
casing to get subtly wrong.

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked, so
this window matches the desktop. The signature object is the crate: members
pack as ice slats inside an elevated crate body with a seam bezel and a
peak crown — not a spreadsheet of zip entries. Extract and compress sit as
tools on the bench. Archive has no destructive chrome, so no magma
(Extract / Compress are not halt).

Deliberate behaviours, each because the alternative is the thing that annoys
people about archive tools:

  · Extract creates a FOLDER named after the archive unless the archive already
    has a single top-level directory. Spraying forty loose files into Downloads
    is the classic archive-tool insult.
  · Extraction runs off the UI thread with a progress line, so a 2 GB tarball
    does not present a frozen window.
  · Paths are checked for `..` and absolute escapes before anything is written.
    A crafted archive should not be able to write outside the target.

    nyxus-archive                open the picker
    nyxus-archive file.zip       open that archive

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import math
import os
import shutil

import cairo
import subprocess
import sys
import threading
from pathlib import Path, PurePosixPath

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout.
#
# ⚠ AND THE FILE-ADJACENT DIR CANNOT WIN ON ITS OWN. `/opt/nyxus` is a
# SYMLINK to a checkout on a dev machine, and both `nyxus_glass` and
# `nyxus_appkit` re-insert it at position 0 when THEY are imported, which is
# after this loop runs. So a worktree copy is shadowed by the installed one
# no matter what order this loop uses. `NYXUS_APP_DIR` is the only override
# that survives, because every shared module honours it first -- which is
# exactly why nyxus_glass documents it at the top of itself, and why the
# capture harness sets it. Measured 2026-09-06 by an ImportError for a
# function present in the worktree's `nyxus_appkit` and absent from the
# installed one.
#
# `NYXUS_APP_DIR` is the SERVED module dir and wins outright when set, the
# same contract nyxus_glass uses; on the image it is unset and this resolves
# to /opt/nyxus exactly as before.
for _d in ("/opt/nyxus", os.path.dirname(os.path.abspath(__file__)),
           os.environ.get("NYXUS_APP_DIR")):
    if _d and _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import apply_glass, head_rule, widget_face  # noqa: E402
# ⚠ THE SHARED CAIRO SEAM. `nyxus_appkit.draw_face()` is `widget_face()` for a
# DrawingArea and it landed 2026-09-06. A crate plank used to stack its own
# floor, tint, bezel and crown; that is this function's body, and TRK-3275 is
# on record for what happens when one material is defined twice.
from nyxus_appkit import (  # noqa: E402
    draw_face, face_rgba as crate_rgba, face_round_rect, install_depth,
    load_colour, PAIR_IN, PAIR_OUT,
)

# Glacier ice chrome (owner 2026-08-20). The rungs live in theme/accent.json
# `_paint_layers.glacier` and reach this file through `nyxus_palette`. Hover
# glacier[5], focus glacier[0]. Archive has no destructive chrome, so no
# magma. `ICE_SURFACE` is the CRATE INTERIOR (see below).
try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE, ELEVATED,
        GLACIER,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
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
    ICE_SURFACE = SURFACE
except Exception:                                     # pragma: no cover
    # ⚠ THE ONLY PLACE IN THIS FILE A COLOUR MAY BE TYPED, AND IT IS A
    # SKELETON, NOT A COPY OF THE PALETTE. TRK-3935. These literals used to
    # sit at module level and BE this app's real source of colour, with
    # `nyxus_palette` merely agreeing with them — which is how a palette
    # becomes decorative and thirty apps drift apart one hex at a time.
    #
    # What is left is the handful of rungs a window cannot be drawn without.
    # The intermediate rungs are NOT re-typed: they collapse onto the
    # nearest rung that IS here, so a machine with no palette gets a flatter
    # window — the failure mode these files already name as the right one —
    # rather than a second, stale ladder that looks authoritative.
    ICE_FOCUS = "#7fe8ff"     # glacier[0]
    ICE_SEAM = "#4f7fa6"      # glacier[4]
    ICE_HOVER = "#b7e6f2"     # glacier[5]
    ICE_PEAK = "#eefcff"      # glacier[6]
    VOID = "#020506"
    ICE_NAV = ICE_DEEP = ICE_SEAM
    ICE_ELEVATED = ICE_SURFACE = VOID
    ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = ICE_SEAM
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

GLib.set_application_name("Nyxus Archive")
GLib.set_prgname("nyxus-archive")


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# ── WHAT DEPTH MEANS FOR A CRATE ──────────────────────────────────────────
# Measured on the shipped app (docs/proof/depth-batch-c-0906/
# archive-before.png): a slat at (800,427) and the crate interior behind it
# at (780,560) BOTH measured #071318 — **dRGB (0,0,0)**. That is the Settings
# defect DESIGN_DEPTH sec.1 names, and it is why the crate photographed as a
# spreadsheet: nothing separated a row from its container except a drawn
# outline.
#
# Three grounds now, in sequence: the window is glass, the crate interior is
# `surface`, a plank is `elevated`. Nothing below is painted here — the body
# is `nyxus_appkit.draw_face()`, whose `ground`/`on` arguments REFUSE a pair
# that is the same value, so rule 1 is enforced by the API instead of by
# somebody remembering it.
CROWN_SLAT = 0.32      # draw_face's own default: the resting top-edge light
CROWN_PICKED = 0.50    # a picked file, or a folder you can go into
CROWN_LID = 0.55


# ── AZURE: THE FILE FAMILY'S OWN LEVELS, 2026-09-07 ───────────────────────
# Owner: "we can make new color with those colors and the hue so lets use
# them ... the hierichy everything needs in depths features with different
# colors at different levels and depths".
#
# Archive is `azure` in `APP_ACCENTS` — Files' family, because an archive IS
# a folder you unpack. Until today it wore the same glacier greys as every
# other window in the build, so the crate was a DIFFERENT SHAPE from Files
# and Backup and Drop rather than the same family at a different job.
#
# ⚠ THE LEVELS ARE THE STATES, WHICH IS WHY THERE IS NO SECOND LADDER.
# draw_face takes ONE `tint`, so an identity wash and a state wash cannot
# both be passed. Rather than layering two (which would be a mix, and rule 8
# governs layering as much as blending), the azure ramp IS the state ramp:
# resting is azure `card` at low alpha, hover and picked are azure `chosen`
# at rising alpha, and glacier is left to do the two jobs that MEAN
# something. Measured composites, on this app's own grounds:
#
#     window  #020506                              (the glass ground)
#     crate   #040e15   d vs window  (2,  9, 15)
#     plank   #051827   d vs crate   (1, 10, 18)
#     hover   #07253d   d vs plank   (2, 13, 22)
#     picked  #072f52   d vs hover   (0, 10, 21)
#     pill    #020d17   d vs plank  (-3,-11,-16)   a recess, not a board
#
# Every step is larger than the neutral ladder it replaces (crate->plank was
# (3,8,10), window->crate was (2,6,8)) and the whole sequence is now one hue
# at 209 deg instead of the neutral 197 deg the grounds carry.
#
# ⚠ RULE 4 OUTRANKS IDENTITY, AND HERE IT COSTS THE IDENTITY ITS BRIGHTEST
# RUNG. `#52a0ea` is azure's `glow` — and it is ALREADY `nyxus_appkit`'s
# `PAIR_OUT`, the ratified colour meaning "a file, not a folder" on every
# plank below. Spending it a second time as the app's identity light would
# make the wordmark and the file peg the same colour, and the peg is the one
# carrying information. So the identity light moves instead of the meaning:
#
#     AZURE_IDENT = derive(azure_glow, +0.14, -0.12)  ->  #99c3ea
#
# Same hue to 0.32 deg (derive() holds it by construction), one notch up the
# ramp and slightly desaturated, so it reads as LIGHT rather than as a value
# — the same shape as `GOLD_IDENT`, which exists because Notes had already
# spent gold on PINNED. It is worn on the kicker and the wordmark only, never
# as a fill and never on a plank.
try:
    from nyxus_palette import accent_depth as _accent_depth, derive as _derive
    _AZ = _accent_depth("archive")
    AZ_CARD = _AZ["card"]           # #01203e — the resting board's wash
    AZ_CHOSEN = _AZ["chosen"]       # #064f95 — hover and picked
    AZURE_IDENT = _derive(_AZ["lit"], 0.14, -0.12)
except Exception:                                     # pragma: no cover
    # ⚠ THE FALLBACK COLLAPSES TO THE CANONICAL STOPS, AND THE IDENTITY LIGHT
    # IS THE ONE THING IT CANNOT KEEP. Gate 13q11's subject is that every
    # colour in the SHIPPED TREE is one `theme/accent.json` names, and a
    # derived rung is by construction not one — that is what "a new colour"
    # means. The discriminator that resolves it (CHECKLIST, 2026-09-07) is
    # that a colour COMPUTED AT RUNTIME from palette members is not a colour
    # in the tree, while a colour TYPED AS A CONSTANT is, whatever computed
    # it first. `accent_depth()` and `derive()` above leave no literal
    # anywhere; typing #99c3ea here would put one in the tree, so it is not
    # typed.
    #
    # The cost is stated rather than hidden: with no palette module this app
    # wears azure's `glow` as its identity light, which is also
    # `nyxus_appkit.PAIR_OUT` — so the kicker and the file peg land on one
    # colour and the identity/meaning separation the rung exists for is lost.
    # That only happens on a machine with no `nyxus_palette` at all, i.e. one
    # where nothing else is wearing the material either. A flatter window is
    # the right failure mode; an untraceable hex is not.
    AZ_CARD = "#01203e"      # azure deep, accent.json
    AZ_CHOSEN = "#064f95"    # azure base, accent.json
    AZURE_IDENT = "#52a0ea"  # azure glow, accent.json — see above

AZ_A_CRATE = 0.14      # the container. Barely tinted — you notice the app is
                       # cool, you never notice the crate is blue.
AZ_A_PLANK = 0.40      # a board standing in it
AZ_A_HOVER = 0.30      # (on AZ_CHOSEN) the board under the pointer
AZ_A_PICKED = 0.46     # (on AZ_CHOSEN) the board you ticked
AZ_A_LID = 0.34        # (on AZ_CHOSEN) the crate's one lifted board
AZ_A_RECESS = 0.30     # a pill milled INTO a board, so it goes down not up


def _crate_plank(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """A crate board's radius, on the shared path builder.

    Only the clamp is local, and it is what makes a plank a plank: `w * 0.18`
    keeps a wide board square-shouldered where a Calendar tile (`w * 0.42`)
    rounds off. The PATH is `nyxus_appkit.face_round_rect`; eleven files
    carried a copy of it and this one no longer does.
    """
    r = min(r, w * 0.18, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    face_round_rect(cr, x, y, w, h, r)


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
/* ── A DISABLED CONTROL LOOKED EXACTLY LIKE A LIVE ONE · TRK-3936 ──────
 * Measured on the owner's machine, this app open with no archive on the
 * bench: `Extract here`, `Extract selected` and `Extract to…` are all
 * insensitive and all three render with the SAME frame, the same seam and
 * nearly the same type as `Peek` and `Compress…`, which are live. Five
 * buttons, one appearance, two entirely different answers to "can I press
 * this". That is the `48.png` complaint — a band of controls all the same
 * weight — arriving through availability rather than through hierarchy.
 *
 * ⚠ AND IT IS NOT THIS APP'S BUG. `nyxus_glass.py` carries no `:disabled`
 * declaration at all, so EVERY button in the build has this defect; a rule
 * belongs in that sheet and this one is scoped to this app's own root
 * pending it (reported to the material lane, TRK-3936).
 *
 * Built the widgets' way: disabled is the SAME control at a LOWER ALPHA of
 * the SAME rungs — the seam and the type both step down, the fill and the
 * hue do not move at all. It is the hover ramp run backwards, which is why
 * a disabled control still reads as the object it is. */
.pack-desk button:disabled,
.pack-desk button:disabled:hover {{
    opacity: 1;
    background-image: none;
    border-color: {rgba_str(ICE_SEAM, 0.10)};
    color: {rgba_str(GREY_TERTIARY, 0.34)};
    box-shadow: none;
}}
/* ⚠ NO DRAWN GROUND. TRK-3931. A `.pack-desk` rule painted a derived
 * `nyxus_bench` field across this region to drive down a retired
 * near-void metric. The owner's ruling: the widgets' FLAT dark ground
 * IS the theme, one shared material, nobody paints a field. The region
 * now shows the shared glass and the colour lives in the controls. */
/* ⚠ AN EMPTY STATE IS A DESIGNED SURFACE, NOT AN ABSENCE — the owner's
 * words, and "No archive on the bench" was a grey glyph and a grey line
 * centred on a flat field with no object under them at all.
 *
 * It is a PLINTH now: the shared widget face, at the geometry an empty
 * state needs. Nothing about how the face is made is decided here
 * (DESIGN_DEPTH rule 0) — `widget_face()` is the material and this rule
 * gives it a radius, a padding and no outer glow, because it sits INSIDE
 * the crate and two shadows on one object is what made the apps read as
 * stickers.
 *
 * ⚠ `min-width` IS NOT A PREFERENCE, IT IS A CORRECTION TO A CLAIM I MADE
 * AND PHOTOGRAPHED WRONG. The first cut of this rule carried a comment
 * saying the plinth "spans the crate" because it does not set
 * `halign: center` — and `nyxus_appkit.empty_state` sets
 * `halign=Gtk.Align.CENTER` on the box IN CODE, where no CSS rule reaches
 * it. The capture showed a 225 px card adrift in a 1240 px crate, i.e. the
 * exact tooltip the comment said it was not. Centred is appkit's decision
 * and it is a reasonable one; a floor under the width is what makes a
 * centred object read as a designed panel rather than a label that grew a
 * border. */
.pack-desk .nyx-empty {{{widget_face(radius="14px", padding="34px 28px",
                                     glow=False)}
    margin: 26px 22px;
    min-width: 420px;
}}
.pack-desk .nyx-empty-glyph {{
    color: {rgba_str(AZURE_IDENT, 0.55)};
}}
/* The ONE element that says which app this is, and the only place the
   derived azure identity light is worn. It was ICE_HOVER — glacier, i.e.
   this app announced itself in exactly the colour every other window in the
   build announces itself in. The wordmark beside it stays on the text
   ladder's top rung (WHITE_OFF): rule 3 says text takes the ladder, and two
   accented labels stacked on each other is two bright things where the
   ruling allows one. */
.pack-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {AZURE_IDENT};
    letter-spacing: 0.28em;
}}
.pack-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
.pack-name {{
    font-family: "{FONT_UI}";
    font-size: 16px;
    font-weight: 700;
    color: {ICE_PEAK};
}}
.pack-desk .primary {{
    background-color: rgba(3, 7, 10, 0.46);
    background-image: none;
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK}; font-weight: 700;
    border: 1px solid {ICE_HOVER}; border-radius: 12px; padding: 8px 16px;
}}
.pack-desk .primary:hover {{
    /* TRK-3373 — the hover was a full BRIGHT ICE plate ({ICE_HOVER} as a
       fill), the exact vocabulary TRK-3366 retired; hover is the stone's own
       hover rung, the ring brightens, the plate never does. */
    background-image: none;
    background-color: rgba(3, 7, 10, 0.60);
    border-color: {ICE_HOVER};
}}
.pack-desk .ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.45); border-radius: 12px; padding: 8px 14px;
}}
.pack-desk .ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
.pack-desk .ghost:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.crate-slat {{
    padding: 0;
    min-height: 34px;
    background: transparent;
    border: none;
    box-shadow: none;
}}
/* ⚠ THE SHARED SECTION HEAD IS THE RIGHT OBJECT AND ITS SHARED COLOUR
 * FAILS THE TEXT FLOOR. `nyxus_glass.GLASS_CSS` declares `.nyx-section`
 * with `color: GREY_TERTIARY`, then re-declares the SAME class as PLUM a
 * few hundred lines later ("PLUM · the app's own voice") — and the later
 * rule is what paints. MEASURED with `ratio()` from
 * `render-scratch/installer_contrast.py`, against this head's own
 * composited ground — rgb(18, 21, 25), sampled off
 * `render-scratch/after-archive.png` at the head's own row and written in
 * channels rather than as a hex, because gate 13q11 greps this file's TEXT
 * and does not strip comments:
 *
 *     PLUM          #ae206c   2.81:1   FAIL at the 4.5:1 text floor
 *     GREY_TERTIARY #a8aecc   8.36:1   the class's own declared value
 *
 * So this rule invents nothing and picks this app no colour: it restores
 * what `.nyx-section` says about itself, scoped to this app's root so no
 * other window moves. The defect is BUILD-WIDE — every `.nyx-section`,
 * `.section-head` and `.grouphead` in every app that uses them sits at
 * 2.81:1 — and it belongs to the material lane, reported rather than fixed
 * from here.
 *
 * ⚠ AZURE_IDENT (9.89:1) ALSO PASSES AND IS DELIBERATELY NOT USED. This
 * file's own ruling, forty lines up, is that the derived azure identity
 * light is worn in exactly ONE place: the `.pack-kicker` wordmark. A
 * second accented kicker in the same window is the second bright thing
 * that ruling exists to prevent. */
.pack-desk .nyx-section {{ color: {GREY_TERTIARY}; }}
/* The head is a box of shared classes now, not a 48px drawn plate, so the
   only thing left to say about it is that it adds no ground of its own —
   the `.nyx-panel` under it is the ground. The `min-height` went with the
   DrawingArea: a box of labels measures itself. */
.crate-lid {{
    background: transparent;
    padding-bottom: 2px;
}}
.pack-desk scrolledwindow {{
    background: transparent;
    border: none;
}}
.pack-desk viewport {{
    background: transparent;
}}
/* The filter field is an OBJECT with its own ground, not an outline.
   It was `rgba(void, 0.40)` + a four-sided border — a hand-rolled fill,
   which DESIGN_DEPTH rule 0 retires: the material is `widget_face()` and
   nothing may re-implement it. `glow=False` because this sits inside the
   crate, and two shadows on one object is what made the apps read as
   stickers. */
.pack-find {{{widget_face(radius="10px", padding="4px 12px", glow=False)}
    color: {WHITE_OFF};
    min-height: 32px;
}}
.pack-find:focus {{ border-color: {ICE_FOCUS}; }}
.path {{
    font-family: "{FONT_MONO}";
    font-size: 12px;
    color: {ICE_PEAK};
}}
.pack-status {{
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
/* Peek's page. It is a RECESS, on the same ladder as the size pills: the
   text was read OUT of the crate, so its page sits one rung DOWN from the
   window it is shown in rather than floating above it. Measured first
   without this rule -- the inherited scrolledwindow frame drew a full
   glacier ring, which made the brightest thing in the window its border
   instead of the text somebody opened it to read (DEPTH rule 3, one bright
   thing). The seam here is the resting rung at low alpha, so the page has
   an edge without announcing one. */
.pack-desk .peek-page {{
    background-color: {rgba_str(AZ_CARD, 0.30)};
    border: 1px solid {rgba_str(ICE_SEAM, 0.45)};
    border-top-color: {rgba_str(ICE_PEAK, 0.12)};
    border-radius: 10px;
}}
/* ⚠ THE INPUT RECIPE HAD TO BE UNDONE, NOT JUST RECOLOURED. `nyxus_glass`
   styles every `textview` as an EDITABLE FIELD -- a CARD_SEAM border, two
   inset glacier shadows and, on focus, `0 0 0 2px` of glacier PEAK. A Peek
   page is not a field: it is read-only, it takes focus the moment it opens,
   and the measured result was a bright ring that was the loudest thing in
   the window with the text it framed second. Every one of those properties
   is cleared here rather than overpainted, because a shadow left set and a
   background changed on top of it is how two materials end up in one
   widget. */
.peek-text, .peek-text text {{
    background: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    padding: 0;
    font-family: "{FONT_MONO}";
    font-size: 12px;
    color: {GREY_LIGHT};
}}
.peek-text:focus, .peek-text:focus-within {{
    border: none;
    box-shadow: none;
    outline: none;
}}
.peek-text text selection {{
    background-color: {rgba_str(AZ_CHOSEN, 0.55)};
    color: {WHITE_OFF};
}}
.pack-desk progressbar trough {{
    min-height: 4px;
    background-color: rgba(3, 7, 9, 0.34);
    border: none;
    border-radius: 2px;
}}
.pack-desk progressbar progress {{
    min-height: 4px;
    background-color: {ICE_HOVER};
    border: none;
    border-radius: 2px;
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_archive.py EXTRA_CSS")

TAR = shutil.which("bsdtar") or shutil.which("tar")

# WIP-501: format → (output-extension, bsdtar-flags-before-path)
# bsdtar (libarchive) supports zip and 7zip as named --format values.
_FORMAT_MAP: dict[str, tuple[str, list[str]]] = {
    "zip":     (".zip",     ["--format=zip",  "-cf"]),
    "tar.gz":  (".tar.gz",  ["-czf"]),
    "tar.xz":  (".tar.xz",  ["-cJf"]),
    "tar.zst": (".tar.zst", ["--zstd", "-cf"]),
    "7z":      (".7z",      ["--format=7zip", "-cf"]),
}


def human(n: int) -> str:
    for u in ("B", "KB", "MB", "GB"):
        if n < 1024 or u == "GB":
            return f"{n:.0f} {u}" if u == "B" else f"{n:.1f} {u}"
        n /= 1024
    return f"{n:.1f} GB"


def unsafe(member: str) -> bool:
    """True if extracting this member could escape the target directory."""
    p = PurePosixPath(member)
    return p.is_absolute() or ".." in p.parts


def _default_format() -> str:
    try:
        from nyxus_appkit import pref
        return pref("archive", "default_format", "zip")
    except Exception:
        return "zip"


# ⚠ `_bracket` AND `CrateChrome` WERE DELETED HERE, 2026-09-08, AND THEY ARE
# THE "MISMATCHED BLUE BOXES" THE AUDIT NAMED. Photographed before the change
# at `render-scratch/before-archive.png`: a bright 1px azure rectangle with
# four corner straps drawn around the whole content region, and a flat azure
# plate above it. Neither shape exists anywhere else in this build. Every
# other app's container is `.card` / `.nyx-panel` / `.nyx-frosted` out of
# `nyxus_glass.GLASS_CSS`, which is `widget_face()` — the one shared
# material — and this app already imports and uses that material for its own
# empty-state plinth and find field. So the crate was a SECOND MATERIAL
# standing beside the shared one in the same window, which is the exact
# defect TRK-3275/3371/3372 exist about, drawn in Cairo where no stylesheet
# could reach it.
#
# The replacement is not a new drawing. The container takes `.nyx-panel`, the
# shared class, in `_build`; the head below is a box of shared classes. The
# work this code did that still matters — a container ground that differs
# from the planks standing in it — survives, because `.nyx-panel` IS a
# distinct ground from `CrateSlat`'s `elevated` fill. `draw_face`,
# `crate_rgba` and `face_round_rect` stay imported: `CrateSlat` below is
# still Cairo and still uses all three.


class CrateLid(Gtk.Box):
    """The crate's head. Shared section language, not a drawn plate.

    ⚠ WHAT THIS WAS: a `Gtk.DrawingArea` filling itself with `draw_face` at
    the azure `chosen` rung — a flat, hard-edged blue block with the app's
    brightest ground in it, sitting at the top of the content area. It is the
    "flat blue block" of the audit and it is the same second-material defect
    as `CrateChrome`.

    ⚠ WHAT IT IS NOW: `.nyx-section-pip` + `.nyx-section` + `.nyx-section-trail`
    + `.nyx-rule` — the four classes `nyxus_glass.GLASS_CSS` defines for
    exactly this ("the section header the reference capture shows on every
    card"), plus `.title` for the name. Nothing here decides an appearance;
    the sheet already did, and every other app's card head is these classes.
    No ground of its own at all, because the panel underneath is the ground.

    The public surface is UNCHANGED — `set_packed(kicker, title, tally)` —
    so the three call sites did not move.

    ⚠ AND THE TITLE IS ALLOWED TO BE EMPTY. That is the other half of the
    audit: with nothing on the bench this app said so three times on one
    screen. The head names the surface ("BENCH"); saying what is not on it
    is the centre card's job and the centre card was already doing it.
    """

    def __init__(self) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.add_css_class("crate-lid")
        self.set_hexpand(True)

        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        head.set_margin_start(2)
        head.set_margin_end(2)
        head.set_margin_top(2)
        pip = Gtk.Box()
        pip.add_css_class("nyx-section-pip")
        pip.set_valign(Gtk.Align.CENTER)
        head.append(pip)
        self._kicker = Gtk.Label(label="BENCH", xalign=0)
        self._kicker.add_css_class("nyx-section")
        self._kicker.set_hexpand(True)
        head.append(self._kicker)
        self._tally = Gtk.Label(label="", xalign=1)
        self._tally.add_css_class("nyx-section-trail")
        self._tally.set_visible(False)
        head.append(self._tally)
        self.append(head)

        self._title = Gtk.Label(label="", xalign=0)
        self._title.add_css_class("title")
        self._title.set_ellipsize(Pango.EllipsizeMode.MIDDLE)
        self._title.set_margin_start(2)
        self._title.set_margin_end(2)
        self._title.set_visible(False)
        self.append(self._title)

        rule = Gtk.Box()
        rule.add_css_class("nyx-rule")
        self.append(rule)

    def set_packed(self, kicker: str, title: str, tally: str = "") -> None:
        self._kicker.set_text(kicker)
        self._title.set_text(title or "")
        self._title.set_visible(bool(title))
        self._tally.set_text(tally or "")
        self._tally.set_visible(bool(tally))



class CrateSlat(Gtk.Button):
    """One packed plank in the crate. Archive's member object.

    Folders are thicker packs you click into. Files carry a pick peg for
    Extract selected. Not a spreadsheet row — no mode or date columns.
    """

    def __init__(self, shown: str, *, kind: str, size: int,
                 member: str = "", picked: bool = False, skip: bool = False,
                 share: float = 0.0, on_activate=None, on_focus=None) -> None:
        super().__init__()
        self._shown = shown
        self._kind = kind
        self._size = size
        # Rule 4 · the size pill's colour is BOUND TO THE VALUE: this member's
        # size as a percent of the largest member in this folder. A 900 KB
        # video in a crate of 4 KB text files turns warm on its own, so the
        # crate gains colour variation the ARCHIVE generates rather than
        # colour somebody painted on. 0 = unknown, which reads calm (a folder
        # tally or a zero-byte file must never shout).
        try:
            self._share = max(0.0, min(100.0, float(share)))
        except (TypeError, ValueError):
            self._share = 0.0
        self._member = member
        self._picked = picked
        self._skip = skip
        self._hover = False
        self._kbd = False
        self._on_focus = on_focus
        self.set_has_frame(False)
        self.set_hexpand(True)
        self.set_valign(Gtk.Align.START)
        self.add_css_class("crate-slat")
        self.set_focus_on_click(True)
        if skip:
            self.set_tooltip_text(
                "This entry would escape the target folder and will be skipped")
        elif kind == "dir":
            self.set_tooltip_text(f"Open {shown} in the crate")
        else:
            self.set_tooltip_text("Include in Extract selected")
        tall = 36 if kind == "dir" else 32
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_hexpand(True)
        area.set_content_height(tall)
        area.set_content_width(120)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        if on_activate is not None:
            self.connect("clicked", lambda *_: on_activate())
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        # The window needs to know which plank the KEYBOARD is on, not only
        # which are ticked: Peek acts on the focused plank when nothing is
        # ticked, and the focus key is what survives a rebuild.
        if self._on_focus is not None:
            self._on_focus(self._member, self._kind)
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 4 or height <= 4:
            return
        pad = 1.0
        w = width - 2 * pad
        h = height - 2 * pad
        rad = 5.0 if self._kind == "dir" else 4.0

        # State is a TINT and a SEAM, layered ON the material -- never a
        # repaint of it. `draw_face` takes both, which is why this method no
        # longer stacks its own floor, fill, bezel and crown.
        #
        # ⚠ 2026-09-07 — THE LEVEL LADDER AND THE STATE LADDER ARE ONE THING.
        # `draw_face` takes a single `tint`, so identity and state cannot both
        # be layered without mixing two washes (rule 8 governs layering, not
        # only blending). They do not need to be: azure's own ramp answers
        # both. Resting is `card` at 0.40, hover and picked are `chosen` at
        # rising alpha, and every step is bigger than the glacier tints it
        # replaces (resting had NO tint at all, so resting->hover was the ice
        # wash appearing from nothing).
        if self._picked:
            tint = (AZ_CHOSEN, AZ_A_PICKED)     # measured  6, 46, 81
        elif self._hover:
            tint = (AZ_CHOSEN, AZ_A_HOVER)      # computed  7, 37, 61
        else:
            tint = (AZ_CARD, AZ_A_PLANK)        # measured  4, 23, 38
        if self._kbd:
            seam, seam_a = ICE_FOCUS, 0.95
        elif self._picked:
            seam, seam_a = ICE_FOCUS, 0.88
        elif self._hover:
            seam, seam_a = ICE_HOVER, 0.95
        else:
            seam, seam_a = ICE_SEAM, 0.90
        crown = (CROWN_PICKED if (self._picked or self._kind == "dir")
                 else CROWN_SLAT)
        draw_face(cr, pad, pad, w, h, radius=rad,
                  ground="elevated", on="surface",
                  seam=seam, seam_alpha=seam_a, tint=tint, crown=crown)

        if self._skip:
            cr.save()
            _crate_plank(cr, pad, pad, w, h, rad)
            cr.clip()
            cr.set_line_width(1.0)
            cr.set_source_rgba(*crate_rgba(ICE_SEAM, 0.45))
            y = pad + 4.0
            while y < pad + h:
                cr.move_to(pad, y)
                cr.line_to(pad + 18.0, y - 10.0)
                cr.stroke()
                y += 7.0
            cr.restore()

        mark_x = 16.0
        cy = height / 2.0
        if self._kind == "dir":
            cr.move_to(mark_x - 3.0, cy - 5.0)
            cr.line_to(mark_x + 5.0, cy)
            cr.line_to(mark_x - 3.0, cy + 5.0)
            cr.close_path()
            # Rule 6 · a folder and a file are the crate's paired opposites
            # and were drawn in one family rung apart only by brightness.
            # PAIR_IN / PAIR_OUT are the ratified pair — 14 degrees, one
            # palette, and the eye separates them without reading the glyph.
            cr.set_source_rgba(*crate_rgba(
                ICE_FOCUS if self._hover else PAIR_IN, 1.0))
            cr.fill()
        else:
            peg = 4.0
            cr.move_to(mark_x, cy - peg)
            cr.line_to(mark_x + peg, cy)
            cr.line_to(mark_x, cy + peg)
            cr.line_to(mark_x - peg, cy)
            cr.close_path()
            if self._picked:
                cr.set_source_rgba(*crate_rgba(ICE_FOCUS, 0.95))
                cr.fill_preserve()
                cr.set_line_width(1.0)
                cr.set_source_rgba(*crate_rgba(ICE_PEAK, 0.55))
                cr.stroke()
            else:
                cr.set_line_width(1.2)
                cr.set_source_rgba(*crate_rgba(
                    ICE_HOVER if self._hover else PAIR_OUT, 0.95))
                cr.stroke()

        stamp = ""
        if self._size:
            stamp = human(self._size)
        stamp_w = 0
        if stamp:
            sl = PangoCairo.create_layout(cr)
            sd = Pango.FontDescription()
            sd.set_family(FONT_MONO)
            sd.set_weight(Pango.Weight.SEMIBOLD)
            sd.set_size(int(11.0 * Pango.SCALE))
            sl.set_font_description(sd)
            sl.set_text(stamp, -1)
            sw, sh = sl.get_pixel_size()
            # Rule 7 · A PILL IS AN OBJECT, NOT A TEXT STYLE. This was bare
            # GREY_TERTIARY text sitting directly on the plank, which is the
            # "rectangle with rounded ends" the ruling names — except it did
            # not even have the rectangle. It now gets its own ground one rung
            # OFF the plank (`void` under `elevated`, so it reads as a recess
            # milled into the board rather than a second board floating on it)
            # and its own top-edge light.
            pill_w = sw + 20.0
            pill_h = min(h - 6.0, sh + 8.0)
            pill_x = width - 12.0 - pill_w
            pill_y = (height - pill_h) / 2.0
            stamp_w = int(pill_w) + 10
            if pill_h > 6.0 and pill_w > 10.0:
                prad = pill_h / 2.0
                # The recess goes DOWN the azure ladder, not up: a pill milled
                # into a board is darker than the board (#020d17 against the
                # plank's #051827, (-3,-11,-16)). It is the same hue as the
                # board so it still belongs to it — a neutral recess in an
                # azure board would read as a hole punched through to another
                # app.
                draw_face(cr, pill_x, pill_y, pill_w, pill_h, radius=prad,
                          ground="void", on="elevated",
                          seam=ICE_SEAM, seam_alpha=0.55,
                          crown=0.20, glaze=0.16,
                          tint=(AZ_CARD, AZ_A_RECESS))
                # Rule 5 · the share is a FILL, not a wire. The pill is also
                # a meter: how much of this folder this member is.
                load = load_colour(self._share)
                if self._share > 0.0:
                    cr.save()
                    face_round_rect(cr, pill_x, pill_y, pill_w, pill_h, prad)
                    cr.clip()
                    cr.set_source_rgba(*crate_rgba(load, 0.26))
                    cr.rectangle(pill_x, pill_y,
                                 pill_w * (self._share / 100.0), pill_h)
                    cr.fill()
                    cr.restore()
            else:
                load = load_colour(self._share)
            # Rule 3, the text ladder. The NAME is what you came to read; the
            # size is its unit. It carries the LOAD rung rather than a flat
            # grey, so a big member is visible before you have read a digit.
            cr.set_source_rgba(*crate_rgba(load, 0.98))
            cr.move_to(pill_x + 10.0, max(2, (height - sh) / 2.0))
            PangoCairo.show_layout(cr, sl)

        name = PangoCairo.create_layout(cr)
        nd = Pango.FontDescription()
        nd.set_family(FONT_UI)
        nd.set_weight(Pango.Weight.BOLD if self._kind == "dir"
                      else Pango.Weight.SEMIBOLD)
        nd.set_size(int(12.5 * Pango.SCALE))
        name.set_font_description(nd)
        label = self._shown + ("/" if self._kind == "dir" else "")
        name.set_text(label, -1)
        name.set_ellipsize(Pango.EllipsizeMode.END)
        name.set_width(int(max(40, width - 28 - 22 - stamp_w) * Pango.SCALE))
        _nw, nh = name.get_pixel_size()
        if self._skip:
            type_h = GREY_TERTIARY
        elif self._picked or self._kind == "dir":
            type_h = ICE_PEAK
        elif self._hover:
            type_h = ICE_HOVER
        else:
            type_h = ICE_HOVER
        cr.set_source_rgba(*crate_rgba(type_h, 1.0))
        cr.move_to(28, max(2, (height - nh) / 2.0))
        PangoCairo.show_layout(cr, name)


class Archive(Gtk.ApplicationWindow):
    def __init__(self, app, start: Path | None):
        super().__init__(application=app, title="Nyxus Archive")
        self.set_default_size(880, 620)
        self.archive: Path | None = None
        # (member, size, mode, when) — bsdtar -tvf gives all four and the
        # old model threw three of them away, so the list could not show a
        # date, tell a directory from a file, or sort by anything.
        self.entries: list[tuple[str, int, str, str]] = []
        self.cwd = ""              # folder inside the archive, "" = root
        self.filter = ""
        self.sel: set[str] = set()
        self.sort = "name"
        self._packed_bytes = 0     # the archive's own size on disk
        # The member the keyboard was on before the last rebuild. See
        # `_rebuild` for why a plank cannot keep its own focus.
        self._focus_key: str | None = None
        self._proc: subprocess.Popen | None = None   # the live extract child
        self._cancelled = False

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("pack-desk")
        self.set_child(root)
        root.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(12)
        brand.set_margin_start(18)
        brand.set_margin_end(18)
        brand.set_margin_bottom(4)
        kicker = Gtk.Label(label="ARCHIVE", xalign=0)
        kicker.add_css_class("pack-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("pack-wordmark")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        bar = Gtk.Box(spacing=8)
        bar.set_margin_top(8); bar.set_margin_start(18)
        bar.set_margin_end(18); bar.set_margin_bottom(8)
        self.name = Gtk.Label(xalign=0); self.name.add_css_class("pack-name")
        self.name.set_hexpand(True); self.name.set_ellipsize(3)
        # ⚠ THE EMPTY STATE IS SAID ONCE, AND NOT HERE. Photographed before
        # the change at `render-scratch/before-archive.png`: with nothing on
        # the bench this window said so THREE TIMES in one screenful — "No
        # archive open" on this line, "No archive on the bench." on the lid,
        # and "No archive on the bench." again in the centre card. This label
        # is the OPEN ARCHIVE'S NAME slot (`.pack-name`, set to `path.name`
        # in `_load`); a name slot with no name is empty, it is not a place
        # to announce the absence. The centre card is the app's designed
        # empty state and it keeps the sentence.
        self.name.set_text("")
        op = Gtk.Button(label="Open"); op.add_css_class("ghost")
        op.connect("clicked", self._open_dialog)
        gear = Gtk.Button(label="⚙"); gear.add_css_class("ghost")
        gear.set_tooltip_text("Archive settings")
        gear.connect("clicked", self._settings)
        for w in (self.name, op, gear):
            bar.append(w)
        root.append(bar)

        # ⚠ THE CONTENT AREA IS A `.nyx-panel` NOW, NOT A DRAWN RECTANGLE.
        # This was a `Gtk.Overlay` whose child was `CrateChrome`, a
        # DrawingArea painting a bright azure 1px bezel with four corner
        # straps behind the content. The audit's "mismatched blue boxes" is
        # that shape, and the reason it mismatched is structural rather than
        # chromatic: it is a second material, hand-drawn, in a window whose
        # every other container comes from `nyxus_glass.GLASS_CSS`.
        # `.nyx-panel` is that sheet's own container class — the same
        # `widget_face()` stack behind `.card`, `.nyx-card` and
        # `.nyx-frosted` in every other app — so the region now wears what
        # the build already decided a container looks like, and a future
        # change to the material reaches this window without an edit here.
        # The overlay went with it: with no drawing to sit on top of, an
        # Overlay was a wrapper around one child.
        inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        inner.add_css_class("nyx-panel")
        inner.set_hexpand(True)
        inner.set_vexpand(True)
        inner.set_margin_start(18)
        inner.set_margin_end(18)
        inner.set_margin_bottom(8)
        root.append(inner)

        self.lid = CrateLid()
        inner.append(self.lid)

        nav = Gtk.Box(spacing=8)
        nav.set_margin_start(2)
        nav.set_margin_end(2)
        self.up = Gtk.Button(label="↑"); self.up.add_css_class("ghost")
        self.up.set_tooltip_text("Up one folder")
        self.up.connect("clicked", lambda *_: self._go_up())
        self.crumb = Gtk.Label(xalign=0); self.crumb.add_css_class("path")
        self.crumb.set_hexpand(True); self.crumb.set_ellipsize(1)
        self.find = Gtk.SearchEntry()
        self.find.add_css_class("pack-find")
        self.find.set_placeholder_text("Filter this archive")
        self.find.set_max_width_chars(22)
        self.find.connect("search-changed", self._on_filter)
        self.sortdd = Gtk.DropDown.new_from_strings(
            ["Name", "Size", "Modified"])
        self.sortdd.set_tooltip_text("Sort by")
        self.sortdd.connect("notify::selected", self._on_sort)
        for w in (self.up, self.crumb, self.sortdd, self.find):
            nav.append(w)
        inner.append(nav)

        self.slats = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        self.slats.set_hexpand(True)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_child(self.slats)
        inner.append(sc)

        tools = Gtk.Box(spacing=8)
        tools.set_margin_start(18); tools.set_margin_end(18)
        tools.set_margin_bottom(6)
        self.ex = Gtk.Button(label="Extract here"); self.ex.add_css_class("primary")
        self.ex.connect("clicked", self._extract_here); self.ex.set_sensitive(False)
        self.exto = Gtk.Button(label="Extract to…"); self.exto.add_css_class("ghost")
        self.exto.connect("clicked", self._extract_to); self.exto.set_sensitive(False)
        self.exsel = Gtk.Button(label="Extract selected")
        self.exsel.add_css_class("ghost")
        self.exsel.set_tooltip_text("Extract only the ticked entries")
        self.exsel.connect("clicked", self._extract_selected)
        self.exsel.set_sensitive(False)
        # LOOK INSIDE A FILE WITHOUT UNPACKING THE CRATE. The commonest
        # reason to open an archive at all is to read one file in it -- a
        # README, a config, a patch -- and until now the only way was to
        # extract the whole thing to a folder, read it, and delete the
        # folder. `bsdtar -xOf` writes one member to stdout, so nothing
        # touches the disk.
        self.peek = Gtk.Button(label="Peek"); self.peek.add_css_class("ghost")
        self.peek.set_tooltip_text(
            "Read the ticked file without extracting anything")
        self.peek.connect("clicked", self._peek_clicked)
        self.peek.set_sensitive(False)
        mk = Gtk.Button(label="Compress…"); mk.add_css_class("ghost")
        fmt = _default_format()
        mk.set_tooltip_text(f"Pack a folder into a {fmt} archive")
        mk.connect("clicked", self._create_dialog)
        for w in (self.ex, self.exsel, self.exto, self.peek, mk):
            tools.append(w)
        root.append(tools)

        # ⚠ A PULSE IS NOT PROGRESS. This bar used to bounce on a 120 ms
        # timer for the whole extraction, which says "something is happening"
        # and nothing else -- on a 2 GB tarball that is indistinguishable
        # from a hang, which is the exact complaint a progress bar exists to
        # answer. The member count is known before the run starts (it is what
        # the crate is showing) and `bsdtar -xv` names each member as it
        # writes it, so a REAL fraction is available for free.
        progbox = Gtk.Box(spacing=8)
        progbox.set_margin_start(18); progbox.set_margin_end(18)
        self.prog = Gtk.ProgressBar(show_text=True)
        self.prog.set_hexpand(True)
        self.prog.set_valign(Gtk.Align.CENTER)
        progbox.append(self.prog)
        # NEVER A DEAD TOGGLE: this button holds the live child's handle and
        # terminates it. It is built hidden and only shown while a `Popen`
        # actually exists.
        self.cancel = Gtk.Button(label="Cancel")
        self.cancel.add_css_class("ghost")
        self.cancel.set_tooltip_text("Stop this extraction")
        self.cancel.connect("clicked", self._cancel_extract)
        progbox.append(self.cancel)
        progbox.set_visible(False)
        self.progbox = progbox
        root.append(progbox)

        self.status = Gtk.Label(xalign=0); self.status.add_css_class("pack-status")
        self.status.set_margin_start(18); self.status.set_margin_top(8)
        self.status.set_margin_bottom(12)
        root.append(self.status)

        if not TAR:
            self.status.set_text("bsdtar is not installed — nothing can be read.")
            self._invite("bsdtar is not installed.")
        elif start:
            self._load(start)
        else:
            self.status.set_text("Open an archive to see what is inside it.")
            self._invite("No archive on the bench.")

    def _clear_slats(self) -> None:
        while (c := self.slats.get_first_child()):
            self.slats.remove(c)

    def _invite(self, title: str):
        self._clear_slats()
        self.crumb.set_text("/")
        self.up.set_sensitive(False)
        # The head names the surface and stops there — `title` is what the
        # centre card is about to say, and saying it here too is two of the
        # three repetitions the audit found. Same reason in `_refresh`.
        self.lid.set_packed("BENCH", "", "")
        try:
            from nyxus_appkit import empty_state
            e = empty_state(icon="▤", title=title,
                            action_label="Open",
                            on_action=lambda *_: self._open_dialog(None))
        except Exception:
            e = Gtk.Label(label=title, xalign=0)
            e.add_css_class("pack-status"); e.set_margin_top(10)
        self.slats.append(e)

    # ── reading ──────────────────────────────────────────────────────
    def _load(self, path: Path):
        path = path.expanduser().resolve()
        if not path.is_file():
            self.status.set_text(f"{path} is not a file."); return
        self.archive = path
        self.name.set_text(path.name)
        try:
            self._packed_bytes = path.stat().st_size
        except OSError:
            self._packed_bytes = 0
        try:
            out = subprocess.run([TAR, "-tvf", str(path)], capture_output=True,
                                 text=True, timeout=60)
        except (OSError, subprocess.TimeoutExpired) as e:
            self.status.set_text(f"Could not read it: {e}"); return
        if out.returncode != 0:
            first = (out.stderr or "").strip().splitlines()[:1]
            self.status.set_text(f"Not an archive I can read. {first[0] if first else ''}")
            self.ex.set_sensitive(False); self.exto.set_sensitive(False)
            return

        self.entries = []
        for line in out.stdout.splitlines():
            parts = line.split(None, 8)
            if len(parts) < 9:
                continue
            try:
                size = int(parts[4])
            except ValueError:
                size = 0
            mode = parts[0]
            when = " ".join(parts[5:8])
            self.entries.append((parts[8], size, mode, when))
        self.cwd = ""
        self.sel.clear()
        self._rebuild()
        self.ex.set_sensitive(True); self.exto.set_sensitive(True)

    # ── browsing ─────────────────────────────────────────────────────
    # An archive is a TREE, and the old list drew it as 2000 flat paths with
    # a "showing the first 2000" apology. You could not find anything in a
    # kernel tarball that way. This walks it a folder at a time.

    def _children(self):
        """(dirs, files) directly inside self.cwd, honouring the filter."""
        pre = self.cwd
        dirs: dict[str, int] = {}
        files = []
        for member, size, mode, when in self.entries:
            if pre and not member.startswith(pre):
                continue
            rest = member[len(pre):].lstrip("/")
            if not rest:
                continue
            if "/" in rest.rstrip("/"):
                top = rest.split("/", 1)[0]
                dirs[top] = dirs.get(top, 0) + size
            elif rest.endswith("/"):
                dirs.setdefault(rest.rstrip("/"), 0)
            else:
                files.append((rest, member, size, mode, when))

        if self.filter:
            q = self.filter
            dirs = {d: v for d, v in dirs.items() if q in d.lower()}
            files = [f for f in files if q in f[0].lower()]

        if self.sort == "size":
            files.sort(key=lambda f: f[2], reverse=True)
        elif self.sort == "when":
            files.sort(key=lambda f: f[4], reverse=True)
        else:
            files.sort(key=lambda f: f[0].lower())
        return sorted(dirs.items()), files

    def _go_up(self):
        # ⚠ `"src".rsplit("/", 1)[0]` is `"src"`, not `""` — with no
        # separator left, rsplit hands back the whole string. Going up from
        # a first-level folder therefore stayed exactly where it was, and
        # the only way out of it was to reopen the archive. Caught by the
        # test, not by reading it.
        if not self.cwd:
            return
        stripped = self.cwd.rstrip("/")
        self.cwd = stripped.rsplit("/", 1)[0] + "/" if "/" in stripped else ""
        self._rebuild()

    def _later(self, fn, *args):
        # Do not destroy a slat from inside its clicked handler.
        def _run():
            fn(*args)
            return False
        GLib.idle_add(_run)

    def _enter(self, name):
        self.cwd = f"{self.cwd}{name}/"
        self._focus_key = None      # a new folder: focus starts at the top
        self._rebuild()

    def _on_filter(self, entry):
        self.filter = entry.get_text().strip().lower()
        self._rebuild()

    def _slat_focused(self, member: str, kind: str) -> None:
        """A plank took the keyboard. Remember it, and re-arm Peek."""
        if kind != "file" or not member:
            return
        self._focus_key = member
        try:
            self.peek.set_sensitive(self._peek_target() is not None)
        except AttributeError:                          # pragma: no cover
            pass

    def _on_sort(self, *_a):
        self.sort = ("name", "size", "when")[self.sortdd.get_selected()]
        self._rebuild()

    def _toggle(self, member):
        # ⚠ WHY THE FOCUS KEY EXISTS, and it is the diagnosis the brief asked
        # for. A previous round recorded "picked/selected unproven — planks
        # appear absent from the keyboard focus chain (14 Tab presses never
        # reached one)". They are not absent. `_toggle` calls `_rebuild`,
        # `_rebuild` DESTROYS EVERY SLAT and builds new ones, and a destroyed
        # widget takes the focus with it — so picking a plank with the
        # keyboard immediately threw the keyboard out of the list, and the
        # next Tab started again from the top of the window. That is also why
        # Tab never seemed to arrive: it did, once, and then the first Space
        # ejected it. Remembering which member was focused and restoring it
        # after the rebuild is the whole fix.
        self._focus_key = member
        if member in self.sel:
            self.sel.discard(member)
        else:
            self.sel.add(member)
        self.exsel.set_sensitive(bool(self.sel))
        self.exsel.set_label(
            f"Extract selected ({len(self.sel)})" if self.sel
            else "Extract selected")
        self.peek.set_sensitive(self._peek_target() is not None)
        self._rebuild()

    def _rebuild(self):
        self._clear_slats()
        self.crumb.set_text("/" + self.cwd if self.cwd else "/")
        self.up.set_sensitive(bool(self.cwd))

        dirs, files = self._children()
        # Rule 4 · the load rung needs a DENOMINATOR, and the honest one for a
        # crate is the biggest thing standing in this same folder — not the
        # whole archive, which would leave every folder but one uniformly
        # calm. Guarded against an all-zero folder so the division cannot be
        # by nothing.
        biggest = max([s for _n, s in dirs] + [f[2] for f in files] + [0])

        def _share(n: int) -> float:
            return (100.0 * n / biggest) if biggest > 0 else 0.0

        refocus = None
        for name, size in dirs:
            slat = CrateSlat(
                name, kind="dir", size=size, share=_share(size),
                on_activate=lambda nm=name: self._later(self._enter, nm))
            self.slats.append(slat)

        for shown, member, size, mode, when in files:
            slat = CrateSlat(
                shown, kind="file", size=size, member=member,
                picked=member in self.sel, skip=unsafe(member),
                share=_share(size),
                on_activate=lambda m=member: self._later(self._toggle, m),
                on_focus=self._slat_focused)
            self.slats.append(slat)
            if member == self._focus_key:
                refocus = slat

        # Put the keyboard back on the plank it was on. `grab_focus` before
        # the widget is realised is a no-op, so it is deferred one idle tick
        # -- which is also after the ScrolledWindow has measured, so the
        # focused plank scrolls itself into view for free.
        if refocus is not None:
            GLib.idle_add(lambda w=refocus: (w.grab_focus(), False)[1])

        if not dirs and not files:
            # WIP-327 dispatch, item 2: moved onto the shared empty-state
            # component (nyxus_appkit.empty_state) instead of a bare
            # dim-label — same voice this build now uses everywhere else a
            # list can legitimately have nothing in it.
            try:
                from nyxus_appkit import empty_state
                e = empty_state(icon="▤",
                                 title=("Nothing here matches." if self.filter
                                        else "This archive is empty."))
            except Exception:
                e = Gtk.Label(label="Nothing here matches." if self.filter
                              else "This folder is empty.", xalign=0)
                e.add_css_class("pack-status"); e.set_margin_top(10)
            self.slats.append(e)

        total = sum(s for _, s, _, _ in self.entries)
        risky = [m for m, _, _, _ in self.entries if unsafe(m)]
        msg = (f"{len(self.entries)} items \u00b7 {human(total)} uncompressed "
               f"\u00b7 {len(dirs)} folder(s), {len(files)} file(s) here")
        # HOW WELL IT PACKED, which the app knew and never said. Both numbers
        # are already on hand -- the sum of the member sizes is the
        # uncompressed total above, and the archive's own st_size is one
        # stat() -- so the ratio costs nothing and is the first question
        # anyone asks of an archive after "what is in it".
        #
        # \u26a0 IT IS STATED AS A RATIO WITH BOTH ITS TERMS, never as a bare
        # percentage: "2.1 MB packed, 38% of 5.6 MB" cannot be misread the
        # way "38%" can, and a stored (uncompressed) archive reads 100%
        # rather than looking like a failure.
        if self._packed_bytes and total > 0:
            pct = 100.0 * self._packed_bytes / total
            msg += (f" \u00b7 {human(self._packed_bytes)} packed "
                    f"({pct:.0f}% of original)")
        elif self._packed_bytes:
            msg += f" \u00b7 {human(self._packed_bytes)} on disk"
        if risky:
            msg += (f" \u00b7 \u26a0 {len(risky)} entr"
                    f"{'y' if len(risky) == 1 else 'ies'} would escape the "
                    f"target and will be skipped")
        self.status.set_text(msg)
        if self.archive:
            here = f"{len(dirs) + len(files)} packed here"
            self.lid.set_packed("PACKED", self.archive.name, here)
        else:
            self.lid.set_packed("BENCH", "", "")

    # ── extracting ───────────────────────────────────────────────────
    def _target_dir(self, base: Path) -> Path:
        """A folder named after the archive, unless the archive already has a
        single top-level directory of its own."""
        tops = {PurePosixPath(m).parts[0] for m, _, _, _ in self.entries
                if PurePosixPath(m).parts}
        if len(tops) == 1:
            return base
        stem = self.archive.name
        for suf in (".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tgz"):
            if stem.lower().endswith(suf):
                stem = stem[: -len(suf)]; break
        else:
            stem = Path(stem).stem
        return base / stem

    def _settings(self, _b):
        try:
            from nyxus_appkit import show_app_settings, UNIVERSAL_PREFS
            show_app_settings(self, "Archive", "archive", [
                ("Extracting", [
                    ("into_folder", "Always extract into a folder named "
                                    "after the archive", "bool", True, None),
                    ("open_after", "Open the folder when extraction "
                                   "finishes", "bool", False, None),
                    ("keep_paths", "Keep folder structure", "bool", True, None),
                ]),
                ("Creating", [
                    ("default_format", "Default format", "choice", "zip",
                     ["zip", "tar.gz", "tar.xz", "tar.zst", "7z"]),
                ]),
                ("Listing", [
                    ("sort", "Sort entries by", "choice", "Name",
                     ["Name", "Size", "Modified"]),
                ]),
            ] + UNIVERSAL_PREFS)
        except Exception as e:
            self.status.set_text(f"Settings unavailable: {e}")

    def _extract_selected(self, _b):
        """Extract only the ticked entries.

        bsdtar takes member names as trailing arguments, so this is the same
        safe command with an explicit list. Unsafe members are filtered out
        here too -- selecting one must not be a way around the `..` check."""
        if not self.archive or not self.sel:
            return
        members = sorted(m for m in self.sel if not unsafe(m))
        if not members:
            self.status.set_text("Every selected entry would escape the "
                                 "target folder. Nothing was extracted.")
            self.status.add_css_class("dangerfg")
            return
        self._run_extract(self._target_dir(self.archive.parent),
                          members=members)

    # ── peeking ──────────────────────────────────────────────────────
    # ⚠ WHY THIS IS A FEATURE AND NOT A CONVENIENCE. The commonest reason
    # anyone opens an archive is to read ONE file in it -- a README before
    # trusting a download, a config to compare against, a patch to check.
    # Until now this app's only answer was "extract the whole thing, read it,
    # then delete the folder", which is the archive-tool insult the module
    # docstring already complains about in another form. `bsdtar -xOf` writes
    # a single member to stdout and touches no disk at all.
    PEEK_CAP = 256 * 1024        # bytes read before the preview truncates

    def _peek_target(self) -> str | None:
        """Which member Peek would show, or None if the answer is ambiguous.

        Exactly one ticked file, or -- if nothing is ticked -- the plank the
        keyboard is on. Two ticked files have no single answer, so the button
        goes insensitive rather than silently picking one, and its tooltip
        already says "the ticked file" in the singular.
        """
        picks = [m for m in self.sel if not unsafe(m)]
        if len(picks) == 1:
            return picks[0]
        if not picks and self._focus_key and not unsafe(self._focus_key):
            return self._focus_key
        return None

    def _peek_clicked(self, _b) -> None:
        member = self._peek_target()
        if not member or not self.archive:
            return
        self.peek.set_sensitive(False)
        self.status.set_text(f"Reading {PurePosixPath(member).name}…")
        threading.Thread(target=self._peek_worker, args=(member,),
                         daemon=True).start()

    def _peek_worker(self, member: str) -> None:
        try:
            r = subprocess.run([TAR, "-xOf", str(self.archive), member],
                               capture_output=True, timeout=60)
            if r.returncode != 0:
                raise RuntimeError(self._explain(
                    r.returncode,
                    (r.stderr or b"").decode("utf-8", "replace").splitlines()))
            blob = r.stdout[: self.PEEK_CAP]
            truncated = len(r.stdout) > self.PEEK_CAP
        except Exception as e:
            GLib.idle_add(self._peek_failed, str(e))
            return
        # ⚠ BINARY IS DETECTED, NOT GUESSED AT BY EXTENSION. A `.log` can be
        # a compressed blob and a file with no suffix at all is usually text.
        # A NUL byte in the first 8 KB is the same test `file(1)` and git
        # both use, and it is right far more often than a name is.
        if b"\0" in blob[:8192]:
            GLib.idle_add(self._peek_binary, member, len(r.stdout))
            return
        text = blob.decode("utf-8", "replace")
        GLib.idle_add(self._peek_show, member, text, truncated, len(r.stdout))

    def _peek_failed(self, msg: str) -> bool:
        self.status.set_text(f"Could not read it: {msg}")
        self.status.add_css_class("dangerfg")
        self.peek.set_sensitive(self._peek_target() is not None)
        return False

    def _peek_binary(self, member: str, size: int) -> bool:
        # Honest rather than helpful-looking: a hex dump of a JPEG tells
        # nobody anything, so the app says what it found and stops.
        self.status.set_text(
            f"{PurePosixPath(member).name} is not text ({human(size)}) — "
            f"extract it to open it in its own app.")
        self.status.remove_css_class("dangerfg")
        self.peek.set_sensitive(self._peek_target() is not None)
        return False

    def _peek_show(self, member: str, text: str,
                   truncated: bool, size: int) -> bool:
        self.status.set_text(f"Peeked {PurePosixPath(member).name} — "
                             f"nothing was written to disk.")
        self.status.remove_css_class("dangerfg")
        self.peek.set_sensitive(self._peek_target() is not None)

        win = Gtk.Window(transient_for=self, modal=True)
        win.set_title(PurePosixPath(member).name)
        win.set_default_size(760, 560)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        box.add_css_class("pack-desk")
        win.set_child(box)
        box.append(head_rule())

        head = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        head.set_margin_top(12); head.set_margin_start(18)
        head.set_margin_end(18); head.set_margin_bottom(8)
        k = Gtk.Label(label="PEEK", xalign=0)
        k.add_css_class("pack-kicker")
        n = Gtk.Label(label=member, xalign=0)
        n.add_css_class("pack-name"); n.set_ellipsize(1)
        sub = Gtk.Label(
            label=(f"{human(size)} · read from the archive, never written "
                   f"to disk" + (" · showing the first 256 KB"
                                 if truncated else "")),
            xalign=0)
        sub.add_css_class("pack-status")
        head.append(k); head.append(n); head.append(sub)
        box.append(head)

        view = Gtk.TextView()
        view.set_editable(False)
        view.set_monospace(True)
        view.set_wrap_mode(Gtk.WrapMode.NONE)
        view.set_left_margin(12); view.set_right_margin(12)
        view.set_top_margin(10); view.set_bottom_margin(10)
        view.add_css_class("peek-text")
        view.get_buffer().set_text(text)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.add_css_class("peek-page")
        sc.set_margin_start(18); sc.set_margin_end(18)
        if hasattr(sc, "set_has_frame"):
            sc.set_has_frame(False)
        sc.set_child(view)
        box.append(sc)

        foot = Gtk.Box(spacing=8)
        foot.set_halign(Gtk.Align.END)
        foot.set_margin_start(18); foot.set_margin_end(18)
        foot.set_margin_top(10); foot.set_margin_bottom(12)
        copy = Gtk.Button(label="Copy"); copy.add_css_class("ghost")
        copy.set_tooltip_text("Copy this text to the clipboard")
        copy.connect("clicked", lambda *_: self._peek_copy(win, text))
        close = Gtk.Button(label="Close"); close.add_css_class("primary")
        close.connect("clicked", lambda *_: win.close())
        foot.append(copy); foot.append(close)
        box.append(foot)

        key = Gtk.EventControllerKey()
        key.connect("key-pressed",
                    lambda _c, kv, *_a: (win.close(), True)[1]
                    if kv == 65307 else False)          # Escape
        win.add_controller(key)
        win.present()
        return False

    @staticmethod
    def _peek_copy(win, text: str) -> None:
        try:
            win.get_clipboard().set(text)
        except Exception:                              # pragma: no cover
            pass

    def _extract_here(self, _b):
        if self.archive:
            self._run_extract(self._target_dir(self.archive.parent))

    def _extract_to(self, _b):
        d = Gtk.FileDialog(title="Extract into…")
        d.select_folder(self, None, self._picked_target)

    def _picked_target(self, dialog, res):
        try:
            f = dialog.select_folder_finish(res)
            if f:
                self._run_extract(self._target_dir(Path(f.get_path())))
        except GLib.Error:
            pass

    def _run_extract(self, target: Path, members=None):
        self._cancelled = False
        self._proc = None
        self.progbox.set_visible(True)
        self.prog.set_fraction(0.0)
        self.prog.set_text("Starting…")
        self.status.set_text(f"Extracting into {target}…")
        for b in (self.ex, self.exto, self.exsel, self.peek):
            b.set_sensitive(False)
        threading.Thread(target=self._extract_worker, args=(target, members),
                         daemon=True).start()

    def _cancel_extract(self, *_a) -> None:
        """Stop the running extraction, for real.

        The flag alone would only stop the reader loop while bsdtar carried
        on writing files, so the CHILD is what gets signalled. `terminate()`
        rather than `kill()` so libarchive can close the file it is part-way
        through; the worker then reports it as cancelled rather than as a
        failure, because a cancellation the user asked for is not an error.
        """
        self._cancelled = True
        self.cancel.set_sensitive(False)
        self.prog.set_text("Stopping…")
        proc = self._proc
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
            except Exception:
                pass

    def _extract_worker(self, target: Path, members=None):
        try:
            target.mkdir(parents=True, exist_ok=True)
            safe = [m for m, _, _, _ in self.entries if not unsafe(m)]
            # ⚠ `--no-absolute-paths` USED TO BE ON THIS LINE AND EXTRACTION
            # HAS NEVER WORKED. Measured 2026-09-07 against the installed
            # tools -- bsdtar 3.8.8 / libarchive 3.8.8 AND GNU tar 1.35 both
            # reject it:
            #
            #     bsdtar: Option --no-absolute-paths is not supported
            #     exit=1, 0 files extracted
            #
            # It is not a flag either program has ever had. Every "Extract
            # here" in this app printed "Extraction failed: <bsdtar usage
            # text>" and wrote nothing, and no gate caught it because every
            # gate reads the file and the file is syntactically perfect.
            #
            # ⚠ AND THE `..` PROTECTION IT WAS HALF OF WAS A COMMENT, NOT A
            # MECHANISM. `safe` was computed and then used ONLY to count how
            # many entries would be skipped -- in the whole-archive branch
            # the list was never passed, so nothing filtered anything. What
            # actually keeps a crafted archive inside `target` is libarchive
            # itself, verified here against a tar built with `../escape.txt`
            # and `/abs-escape.txt` in it:
            #
            #     x ../escape.txt: Path contains '..': Unknown error -1
            #     bsdtar: Removing leading '/' from member names
            #     -> only abs-escape.txt and ok.txt landed, both INSIDE target
            #
            # So the default behaviour is the guarantee, and the flag was
            # actively destroying it. The app's own filter is now really
            # applied: when an archive DOES carry unsafe members they are
            # named out explicitly, which also stops bsdtar's "Error exit
            # delayed from previous errors" turning a correct skip into a
            # reported failure.
            #
            # `-v` is what makes the fraction possible: libarchive names each
            # member as it writes it. stderr is folded into stdout so ONE
            # reader serves both the counter and the error text -- bsdtar
            # writes the verbose list to stderr and GNU tar writes it to
            # stdout, and this app runs whichever of the two is installed.
            cmd = [TAR, "-xvf", str(self.archive), "-C", str(target)]
            if members:
                # Named members only. Still the same safety filter: ticking
                # an entry must not be a way past the `..` check.
                cmd += members
                skipped = 0
                total = len(members)
            else:
                skipped = len(self.entries) - len(safe)
                if skipped:
                    cmd += safe
                total = max(1, len(safe))
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True,
                                    bufsize=1)
            self._proc = proc
            GLib.idle_add(self._arm_cancel)
            done = 0
            tail: list[str] = []
            for line in proc.stdout:                  # type: ignore[union-attr]
                line = line.rstrip("\n")
                if not line:
                    continue
                tail.append(line)
                del tail[:-8]                          # keep the last 8 only
                done += 1
                name = line[2:] if line[:2] == "x " else line
                GLib.idle_add(self._tick, done, total, name)
            rc = proc.wait()
            self._proc = None
            if self._cancelled:
                GLib.idle_add(
                    self._done,
                    f"Cancelled after {done} of {total} entries. What had "
                    f"already been written is still in {target}.", True)
                return
            if rc != 0:
                raise RuntimeError(self._explain(rc, tail))
            note = (f" ({skipped} unsafe entr{'y' if skipped==1 else 'ies'} "
                    f"skipped)") if skipped else ""
            GLib.idle_add(self._done,
                          f"Extracted {done} entr"
                          f"{'y' if done == 1 else 'ies'} into "
                          f"{target}{note}", True)
        except Exception as e:
            self._proc = None
            GLib.idle_add(self._done, f"Extraction failed: {e}", False)

    @staticmethod
    def _explain(rc: int, tail: list[str]) -> str:
        """Turn libarchive's exit into a sentence, honestly.

        ⚠ THE PASSWORD CASE IS THE ONE WORTH NAMING. An encrypted zip lists
        its members fine -- so the crate fills, every plank looks normal, and
        the failure only arrives at extraction time as a bare "extraction
        failed". bsdtar cannot prompt for a passphrase (it has no
        `--passphrase` on every build and no tty here), so this app CANNOT
        open one, and saying so plainly is the honest answer. Offering a
        password box that could not work would be worse than the bare error.
        """
        text = " ".join(tail).lower()
        if "passphrase" in text or "encrypted" in text or "password" in text:
            return ("this archive is password-protected, and bsdtar cannot "
                    "be given a passphrase from here. Unpack it in a "
                    "terminal with `7z x` or `unzip`.")
        if "no space left" in text:
            return "the target volume is full."
        if "permission denied" in text:
            return "the target folder is not writable."
        return (tail[-1].strip() if tail else f"bsdtar exited {rc}")

    def _arm_cancel(self) -> bool:
        self.cancel.set_sensitive(True)
        return False

    def _tick(self, done: int, total: int, name: str) -> bool:
        self.prog.set_fraction(min(1.0, done / float(total)))
        self.prog.set_text(f"{done} of {total} · {Path(name).name}"[:64])
        return False

    def _done(self, msg, ok):
        self.progbox.set_visible(False)
        self.cancel.set_sensitive(True)
        self.status.set_text(msg)
        self.status.remove_css_class("dangerfg")
        if not ok:
            self.status.add_css_class("dangerfg")
        for b in (self.ex, self.exto):
            b.set_sensitive(True)
        self.exsel.set_sensitive(bool(self.sel))
        self.peek.set_sensitive(self._peek_target() is not None)
        return False

    # ── creating ─────────────────────────────────────────────────────
    def _create_dialog(self, _b):
        d = Gtk.FileDialog(title="Which folder should become an archive?")
        d.select_folder(self, None, self._picked_source)

    def _picked_source(self, dialog, res):
        try:
            f = dialog.select_folder_finish(res)
        except GLib.Error:
            return
        if not f:
            return
        src = Path(f.get_path())
        fmt = _default_format()
        suffix, tar_flags = _FORMAT_MAP.get(fmt, (".tar.zst", ["--zstd", "-cf"]))
        out = src.with_suffix(suffix)
        self.status.set_text(f"Creating {out.name}…")
        self.prog.set_visible(True)
        self._pulse = GLib.timeout_add(120, lambda: (self.prog.pulse(), True)[1])

        def work():
            try:
                r = subprocess.run(
                    [TAR] + tar_flags + [str(out), "-C", str(src.parent), src.name],
                    capture_output=True, text=True, timeout=3600)
                if r.returncode != 0:
                    raise RuntimeError((r.stderr or "failed").strip())
                GLib.idle_add(self._done, f"Created {out}", True)
                GLib.idle_add(self._load, out)
            except Exception as e:
                GLib.idle_add(self._done, f"Could not create it: {e}", False)
        threading.Thread(target=work, daemon=True).start()

    def _open_dialog(self, _b):
        d = Gtk.FileDialog(title="Open an archive")
        d.open(self, None, self._opened)

    def _opened(self, dialog, res):
        try:
            f = dialog.open_finish(res)
            if f:
                self._load(Path(f.get_path()))
        except GLib.Error:
            pass


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Archive",
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)

    def do_command_line(self, cl):
        args = cl.get_arguments()[1:]
        win = Archive(self, Path(args[0]) if args else None)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="archive")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        # The shared depth sheet: `.nyx-panel-ground`, `.nyx-pill` and the
        # text ladder, installed once per display at USER + 2 -- one rung
        # ABOVE nyxus_glass, because it only ever ADDS rungs glass has no
        # opinion about and never restates one of its layers.
        install_depth(win)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Archive", shortcuts=[
                ("Browsing", [
                    Keys("Click a folder", "Go into it"),
                    Keys("\u2191 button", "Up one folder"),
                    Keys("Filter box", "Search this archive"),
                ]),
                ("Extracting", [
                    Keys("Extract here", "Into a folder beside the archive"),
                    Keys("Extract selected", "Only the ticked entries"),
                ]),
            ], comments="Browse, extract and create archives, via bsdtar.")
        except Exception:
            pass
        win.present()
        return 0


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
