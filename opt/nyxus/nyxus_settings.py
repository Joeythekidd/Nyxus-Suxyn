#!/usr/bin/env python3
# ╔══════════════════════════════════════════════════════════════════════╗
# ║  ⚠  RETIRED — THIS IS THE OLD GTK SETTINGS. DO NOT USE IT.           ║
# ║                                                                      ║
# ║  THE REAL SETTINGS IS THE GLASS QML ONE IN THE SHELL:                ║
# ║      shell/Settings.qml  +  38 shell/SetPage*.qml                    ║
# ║      opened by:  nyxus-settings   ->  qs ipc call qmlsettings engage ║
# ║      window class:  org.quickshell        (this app: io.nyxus.settings)
# ║                                                                      ║
# ║  Owner ruling 2026-08-19: "one glass Settings". `/usr/local/bin/     ║
# ║  nyxus-settings` records it and says "Do not fall back to GTK".      ║
# ║  Owner ruling 2026-09-07: hide it, label it, DO NOT DELETE IT — so   ║
# ║  that anyone who finds this file knows which one to use.             ║
# ║                                                                      ║
# ║  Nothing launches this: the .desktop entry, the Start menu and the   ║
# ║  side panel all go through the wrapper to the QML window. It is      ║
# ║  reachable only by running this path directly, which is how it got   ║
# ║  onto the owner's screen by mistake on 2026-09-07.                   ║
# ║                                                                      ║
# ║  ⚠ KEPT ON PURPOSE. It is ~30k lines with its page modules and its   ║
# ║  backends are still read for reference. Deleting it is the owner's   ║
# ║  call and he has explicitly declined it.                             ║
# ╚══════════════════════════════════════════════════════════════════════╝
# ──────────────────────────────────────────────────────────────────────
#  NYXUS · Settings                  rev tracked in APP_REV, line 64
# ──────────────────────────────────────────────────────────────────────
#  System control center for NYXUS. GTK4 + libadwaita Python app.
#  AdwNavigationSplitView (sidebar + content), GALAXY aesthetic,
#  real backend integrations only — never mock data, never blank panels.
#
#  Sections:
#    All registered sections are shipped as real pages wired to live
#    backends/configuration (no WIP placeholders in sidebar state).
#
#  Storage:  ~/.config/nyxus/settings.json
#  Logs:     ~/.cache/nyxus/settings.log
#  Polkit:   /usr/local/libexec/nyxus-settings-helper (added later)
#
#  Design contract refs:
#    §1  type system      §7  spacing scale     §13 audit table
#    §6  glyph policy     §8  semantic colour
#    §9  empty states     §12 viewport (1366×768)
# ──────────────────────────────────────────────────────────────────────
from __future__ import annotations

import json
import logging
import os
import re
import secrets
import shlex
import shutil
import subprocess
import sys
import textwrap
from datetime import datetime
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, List, Optional, Tuple

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("GLib", "2.0")
# ── NYXUS GLASS chrome ──────────────────────────────────────────────────────
# WIP-18 (2026-08-05, Q): this was one of five nyxus_settings* modules left off
# the shared chrome on 08-05, because another agent was live in this file at the
# time and staging it would have absorbed their work. That agent is long done.
#
# The import hook installs CHROME_CSS at Gtk.Application priority USER, so it
# themes every window this module opens without any per-window call. Wrapped
# because Settings must still start on a system where nyxus_chrome is missing —
# an unthemed control center beats no control center.
try:
    import nyxus_chrome  # noqa: F401  (auto-installs CHROME_CSS via Gtk import hook)
except Exception as _nyx_chrome_err:  # pragma: no cover
    import logging as _l
    _l.getLogger("nyxus").debug("nyxus_chrome unavailable: %s", _nyx_chrome_err)

from gi.repository import Adw, Gdk, Gio, GLib, GObject, Gtk  # noqa: E402

# ── App identity ──────────────────────────────────────────────────────
APP_ID    = "io.nyxus.settings"
# ⚠ The name carries the warning, because the window is the only place a
# person meets this app. Owner 2026-09-07: "mark it as the old setting copy
# but not to use ... so if someone sees it they know and know which one to
# use." A title is what they see first, in the window list and the switcher.
APP_NAME  = "NYXUS Settings (OLD GTK COPY — use the glass Settings)"

# And a line on the way out, for whoever launched it from a terminal.
import sys as _sys
print(
    "\n\033[1;33m⚠ THIS IS THE RETIRED GTK SETTINGS.\033[0m\n"
    "  The real one is the glass QML Settings in the shell.\n"
    "  Open it with:  nyxus-settings      (qs ipc call qmlsettings engage)\n"
    "  Kept on purpose, not to be used or deleted — owner ruling 2026-09-07.\n",
    file=_sys.stderr,
)
APP_REV   = "rev 2026.08.08 · galaxy"
WIN_W     = 1180
WIN_H     = 740   # fits inside 768 with EWW bar present (§12)

# ── Paths ─────────────────────────────────────────────────────────────
HOME      = Path.home()
CFG_DIR   = HOME / ".config" / "nyxus"
CFG_FILE  = CFG_DIR / "settings.json"
LOG_DIR   = Path.home() / ".cache" / "nyxus"
try:
    LOG_DIR.mkdir(parents=True, exist_ok=True)
except Exception:
    pass
LOG_FILE  = LOG_DIR / "settings.log"
WALLS_SYS = Path("/usr/share/backgrounds/nyxus")
WALLS_USR = HOME / "Pictures" / "Wallpapers"
CFG_DIR.mkdir(parents=True, exist_ok=True)


def _selectable_wallpaper_slugs():
    """WIP-566: WALLS_SYS ships system art that is not a user-selectable
    wallpaper alongside the real ones -- nyxus-login-wall.png is the
    greeter's own background, nyxus-frost-tile-grid.png /
    nyxus-frost-tile-glyphs.png / nyxus-rose-tile.png /
    nyxus-rose-tile-deep.png are chrome texture tiles, and
    nyxus-desktop-hero.png is the greeter rotation's pinned hero. None is
    a leftover to delete -- each is referenced 1-3 times elsewhere on the
    image (AGENTS.md: do not remove a committed file because it looks
    unused) -- so the fix is in what gets OFFERED, not in the file list.
    theme/wall-rotation.list is already this build's own, gated
    (verify-profile.sh 13c/13c-rot) statement of exactly which shipped
    files count as wallpapers, staged here on every bake. Returns None
    only if it cannot be read at all, so callers degrade to showing every
    image rather than silently showing none. Applies to WALLS_SYS only --
    never filter WALLS_USR or any other user-owned pack, those are the
    user's own images and are not this build's to curate."""
    rot = CFG_DIR / "wall-rotation.list"
    try:
        raw = rot.read_text(encoding="utf-8")
    except Exception:
        return None
    out = {ln.split("#", 1)[0].strip() for ln in raw.splitlines()}
    out.discard("")
    return out or None

logging.basicConfig(
    filename=str(LOG_FILE),
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)
log = logging.getLogger("nyxus-settings")

# ──────────────────────────────────────────────────────────────────────
# §1 type system  ·  §6 glyph policy  ·  §8 semantic colour
# Single source of truth pulled from nyxus_palette when available.
# ──────────────────────────────────────────────────────────────────────
# ⚠ THIS IMPORT WAS WRAPPED IN A `try/except` THAT DEFINED TEN HAND-TYPED
# HEXES, AND THAT FALLBACK IS THE SINGLE LARGEST REASON THIS APP DID NOT
# FOLLOW THE THEME. Not because it ever ran — it could not, see below — but
# because it was a complete second copy of the palette's text and ground
# rungs sitting in the app the owner opens most, and every reader after it
# reasonably assumed the app's colours came from somewhere.
#
# ⚠ AND IT WAS UNREACHABLE ANYWAY. `widget_face` is imported from
# nyxus_glass directly below and its own fallback RAISES by design
# (TRK-3372: "a silently-stale face is worse than a loud failure because it
# looks nearly right"). nyxus_glass, nyxus_palette and this file install
# from the same source directory to the same /opt/nyxus, so there is no
# install in which the palette is missing and glass is present. The
# except-branch could only ever have been dead code carrying live-looking
# values — which is the worst combination the repository has a name for.
#
# So: unguarded, and if the palette is gone the app says so instead of
# rendering a hand-typed approximation of it.
from nyxus_palette import (  # type: ignore  # noqa: E402
    WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY,
    INK_FADED, INK_BLACK, GLASS_DARK, GLASS_DEEPER, GLASS_DEEPEST,
    HAIRLINE_WHITE, HAIRLINE_INK,
    RADIUS_CARD, RADIUS_PILL, RADIUS_INPUT,
    FONT_UI, FONT_MONO, FONT_DISPLAY,
    VOID, CHROME_BORDER, RED_SOFT, ORCHID,
    ACCENT_SECONDARY, ACCENT_PRIMARY, ACCENT_OK, ACCENT_WARN, CYAN_FIXED,
)

# ══ THE APP'S OWN FAMILY (TRK-3927, 2026-09-07) ═════════════════════════
#
# ⚠ UNTIL THIS BLOCK, SETTINGS NEVER RESOLVED ITS ACCENT — NOT ONCE.
# `nyxus_palette.APP_ACCENTS` has assigned this app **teal** since the map
# was written. Grepped across nyxus_settings.py, nyxus_settings_kit.py and
# every nyxus_settings_pages_*.py: fourteen mentions of "teal" in PROSE and
# zero calls to `app_accent()` or `accent_depth()`. Instead the sheet below
# carried literal glacier hexes — `#b7e6f2` and `#7fe8ff`, typed out eight
# times across the row hover, the switch, the check, the radio and the
# scrollbar. So the single most-used app in the build was the one app that
# could not follow the palette: move the accent map and Settings does not
# move with it. That is the whole "apps are not wired to the palette"
# complaint in one file.
#
# ⚠ AND TEAL IS NOT A SECOND HUE HERE, WHICH IS WHY THIS IS SAFE TO DO IN
# ONE PASS. `accent_depth("settings")["lit"]` is #5cc6ea — 11.7 deg from
# the glacier seam every widget in the build already wears, well inside
# rule 8's ~40 deg ceiling. So the literals were not merely unwired, they
# were within a rounding step of the value the accent map would have given.
# Replacing them changes almost no pixels TODAY and is the entire point:
# the app now tracks the map instead of shadowing it.
#
# ⚠ NO HEX FALLBACK, DELIBERATELY, and the degradation goes to GREY rather
# than to a transcribed glacier. Literal hexes in fallbacks took gate 13q11
# from seven reds to fifteen, and a stale farm that renders a hand-typed
# teal is indistinguishable from a wired one — the failure that hid this
# defect for as long as it has existed. A grey Settings is visibly
# degraded, which is what a degraded install should look like.
try:
    from nyxus_palette import accent_depth as _accent_depth  # type: ignore
    _SET_ACCENT = _accent_depth("settings")
    #: the glacier/teal rung — labels, rings, meter fills, the live switch
    SET_LIT = "#b7e6f2"      # finish 2026-09-08: glacier[5] ice — the interface is glacier-locked
    #: solid, and only for a control that IS in a state
    SET_STATE = "rgba(3, 7, 9, 0.50)"   # finish 2026-09-08: a state is dark chip + ice rim, never a fill
    #: the lit rim, already at the build's edge alpha
    SET_EDGE = "rgba(183, 230, 242, 0.45)"   # finish 2026-09-08
    #: the focus rung — one step brighter, so focus and selection are
    #: telling apart by 11 deg rather than by nothing
    SET_FOCUS = "#b7e6f2"    # finish 2026-09-08: focus = 1px ice rim
except Exception as _acc_err:  # pragma: no cover — stale farm only
    logging.getLogger("nyxus").warning(
        "nyxus_palette.accent_depth unavailable, Settings falls back to "
        "grey: %s", _acc_err)
    SET_LIT = SET_STATE = SET_EDGE = SET_FOCUS = GREY_LIGHT

# The widget face (TRK-3371): swellGround ramp OVER the panelMid paint,
# glacier[4] seam — the two-layer stack every desktop widget wears. Imported
# so this file's cards cannot drift from the canonical recipe; the fallback
# is a transcription of nyxus_glass.widget_face(), same reason the palette
# fallbacks above exist.
try:
    from nyxus_glass import widget_face  # type: ignore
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

# ── THE SHARED SURFACE TOKENS (WIP-483, 2026-08-12) ──────────────────────
# Settings was the one window in the build outside theme enforcement, and it
# showed: it redefined libadwaita's named colours to its OWN opaque values —
# `headerbar_bg_color` and `sidebar_bg_color` were `#000000`, a literal wall,
# and `window_bg_color` an opaque `#020506` — then outlined everything in
# `rgba(255,255,255,0.10)`, which over a dark ground is the grey §4.5 bans.
#
# It was not caught by gate `13pt` because 13pt asks whether an app IMPORTS
# nyxus_chrome, and Settings does (line 54). It loads CHROME_CSS and then
# installs its own provider over the top; the import was never the question.
# Gate `13vd` checks the PAINT, which is the question, and now covers this file.
# ⚠ Covering it was not the same as covering it CORRECTLY: 13vd's own check 8
# then spent months asserting that the string `{NYX_RIM}` appeared here, which
# is a NAME, not a paint — so it stayed green through the retired-rung defect
# and would have failed the fix for it. Check 8b resolves the values instead.
#
# These are shell/Theme.qml's tokens written where Python can interpolate them
# — the same values nyxus_chrome.py's CHROME_CSS and both skel gtk sheets carry
# as literals. They are NOT a local tuning knob: `13vd` fails if they drift
# from Theme.qml by more than a rounding step, and the fix for any of them is
# in Theme.qml, which is supervisor-exclusive.
#
#   the ground   swellGroundTop/Mid/Foot   what GlassEdge.qml draws for
#                                          `body: 1`, and what the Start menu
#                                          and the desktop widgets wear
#   the surface  surfaceTop/Mid/Deep       the bar's own ladder
NYX_GROUND_TOP   = "rgba(2, 4, 5, 0.84)"
NYX_GROUND_MID   = "rgba(1, 3, 4, 0.89)"
NYX_GROUND_FOOT  = "rgba(1, 2, 4, 0.93)"
NYX_SURFACE_TOP  = "rgba(3, 8, 10, 0.15)"
NYX_SURFACE_MID  = "rgba(3, 7, 9, 0.20)"
NYX_SURFACE_DEEP = "rgba(3, 8, 10, 0.34)"

# Settings is the DEEP end of the two thicknesses: it is a page you sit in and
# read, over content you do not control. A named colour cannot hold a gradient,
# so this is that pair sampled at its mid stop — the ground rgba(1,3,4,0.89)
# composited over the surface rgba(3,7,9,0.20) = rgba(1,3,4,0.91).
NYX_BODY_DEEP = "rgba(1, 3, 4, 0.91)"
# glassBorder = plumBody. A border is not a surface, it is the line that says
# where the surface stops — and until 2026-08-17 that line took the rose rung
# throughout this file. It no longer does; see below.
#
# ⚠ RETIRED FROM THE EDGE VOCABULARY, 2026-08-17. rose[4] #891955 is the
# DULLEST rung of the rose ramp — theme/accent.json `_paint_layers._ladder`
# measures it at 2.27:1 on the void — and the two-ladder edge ruling below
# gives it no job: it is neither a teal seam nor one of the three solid
# hue-coded STATE stops. It is kept DEFINED and unused because
# nyxus_sysmon_gtk.py carries its own private copy of the same constant and
# the same defect; removing the name here would hide that the two were ever
# the same decision. Every border that used to interpolate it now names a
# ladder rung explicitly — see the block below.
# ⚠ RESOLVED, NOT RETYPED (TRK-3927). This is `accent.json _chrome.border`
# and the palette has always published it as CHROME_BORDER; naming the hex
# here made the app the source of a value it does not own. Everything the
# comment above says about WHY it is kept defined-and-unused still holds.
NYX_RIM = CHROME_BORDER

# The SAME token at the weight the widgets actually render it (WIP-520).
#
# The owner, on his own screen minutes after the theme pass merged: "it still
# has the pink or whatever — that part was supposed to be the same as the
# widgets". It already WAS the same hex. What differs is the weight, and the
# reason is mechanical rather than a matter of taste:
#
#   Widgets.qml:63-64 paints `border.color: Theme.glassBorder` and then
#   GlassEdge (`body: 1`) draws the swellGround ramp OVER that border, which
#   crushes it to a whisper. In CSS the border paints over the ground instead,
#   so nothing damps it.
#
# Measured on wayland-1, single pixel, with a Settings window and the live
# clock/vitals chips in ONE frame — a 5x5 patch straddling a 1 px rim averages
# it away and flatters the widget, so it has to be single-pixel:
#
#     widget rim                rgb( 22, 21, 31)   red over green   +1 .. +5
#     headerbar under-edge      rgb(124, 23, 78)   red over green      +101   840 px
#     sidebar divider           rgb(124, 23, 78)   red over green      +101   762 px
#
# Twenty times the weight from the identical hex. Over this ground the
# composite is red-over-green = 117*alpha - 5, so 0.10 lands at +6.7: inside
# the widgets' band, a shade above it because these surfaces are far larger.
#
# ⚠ SCOPE, CORRECTED 2026-08-17. Everything above this line is measurement
# history and stands. The three sentences that used to sit here did not:
#
#   "This is for LONG STRUCTURAL DIVIDERS ONLY — the headerbar under-edge, the
#    sidebar's right divider, the sidebar header's under-edge. Cards, entries,
#    buttons, pills and the toast keep the full-strength NYX_RIM ... The rose is
#    NOT removed anywhere; only its weight on long lines moves."
#
# All three claims are now false, and they were quoted rather than deleted
# because the ways prose goes stale beside a value are worth seeing once:
#
#   * "cards, entries, buttons, pills and the toast keep the full-strength
#     NYX_RIM" — they do not. Every one of them moved to a teal seam rung when
#     the two-ladder ruling landed. See the block below and the per-site notes
#     in CSS.
#   * "the rose is NOT removed anywhere" — it is. It is removed from all ten
#     border declarations that used to interpolate NYX_RIM.
#   * "the sidebar's right divider" was already wrong before that ruling. This
#     module does not draw it and must not: libadwaita paints it from
#     `--sidebar-border-color`, and a rule here is a SECOND 1 px line one pixel
#     away from the first. Gate 13vi fails if this file grows one back.
#
# WHAT IS ACTUALLY TRUE NOW. NYX_RIM_SOFT is used at exactly TWO sites in this
# file — `headerbar` and `.nyx-sidebar-header`, both border-bottom — and it is
# the ONLY SURVIVING USE OF THE RETIRED ROSE RUNG anywhere in this module.
# Gate 13vd check 8b holds that set at exactly two and fails a third.
#
# It survives on purpose rather than by oversight. At alpha 0.10 it measures
# 1.03:1 on the void — QUIETER than seams.structural's 1.06:1 — so it is not
# the ~2.2:1 line the 08-17 boot photograph caught, and retinting it teal buys
# no legibility. Against moving it: the 0.10 is the owner-signed measurement
# above, and it has TWINS in gtk-4.0/gtk.css — `--sidebar-border-color` and
# `--headerbar-border-color` both carry rgba(137, 25, 85, 0.10), and those are
# what libadwaita actually paints from. Moving this file alone would change
# nothing on screen and would put the two out of step. One hue decision, three
# declarations, two files: PENDING THE OWNER'S RULING, not forgotten.
#
# ⚠ HE RULED, 2026-09-07 — AND THE RULING'S SUBJECT WAS NOT THIS CONSTANT.
# The note above was the standing record of "magenta in Settings, decision
# owed", so the ruling arrived pointed at it. What he actually looked at, and
# what he actually ruled out, was the SWEEP bar under the page title:
# `nyxus_settings_kit._KIT_CSS`'s `.nyx-kit-sweep`, five saturated stops
# across a 2px line, measured at chroma 0.796 in
# docs/proof/rulings-0907/rul0907-before-settings.png. That is gone, and so
# is the latent `alpha({NEON}, 0.35)` copy on `.nyx-page-header` further
# down. The kit's rule draws the widgets' own 1px `CARD_RULE`; the
# page-header border draws `NYX_SEAM_STRUCTURAL`, the seam rung this
# module already declares — see the rule itself for why the two differ.
#
# THIS constant is NOT changed, and the reason is a measurement rather than
# caution. At alpha 0.10 it reads 1.03:1 on the void — QUIETER than
# seams.structural's 1.06:1, and it is not what he photographed. Everything
# the paragraph above says still holds: the two GTK custom properties in
# `etc/skel/.config/gtk-4.0/gtk.css` carry the same rgba and are what
# libadwaita actually paints from, so moving this file alone changes nothing
# on screen and puts three declarations out of step. That is one coordinated
# change across two files plus a migration of `audit.sh`'s 13vd check 8b —
# which holds this set at exactly two and would FAIL the correct fix, the
# gate-requires-the-defect shape AGENTS.md names. It is a CHECKLIST row, not
# a side effect of this one.
NYX_RIM_SOFT = "rgba(137, 25, 85, 0.10)"

# ── THE EDGE MODEL — TWO LADDERS, NOT ONE ────────────────────────────────
# Owner ruling 2026-08-17, recorded verbatim in theme/accent.json
# `_tokens.edges`. A boundary that DIVIDES SURFACES and a boundary that
# REPORTS STATE are different jobs with different rules, and one ladder
# cannot serve both — the contrast a state edge needs makes a seam shout,
# and the quiet a seam needs makes a state edge invisible.
#
#   SEAMS  structural separation. Teal at alpha. WCAG 1.4.11-EXEMPT,
#          because 1.4.11 covers boundaries REQUIRED TO IDENTIFY a control
#          or its state and a seam does neither — fill, label and position
#          identify the control. So 1.0–1.3:1 IS CORRECT here, not a
#          failure. Do not "fix" these numbers against a 3:1 floor:
#          `_findings.teal_alpha_bisection` proves teal needs alpha ≥ 0.593
#          to reach 3:1, i.e. a bright teal line drawn round everything in
#          the build. That has been costed and REJECTED.
#   STATE  focus / hover / active / checked / error. SOLID stops,
#          HUE-CODED, subject to the 3:1 UI floor. In this file every one of
#          them is already {NEON} (= nyxus_palette.ACCENT_PRIMARY, #ae206c
#          under the shipped galaxy accent = `_tokens.edges.state.hover`,
#          3.14:1 on the void) or DANGER_RED (6.88:1), so the STATE ladder
#          needed no new constant — see the per-site notes in CSS below.
#
# The two values are `_tokens.edges.seams.structural` and `.seams.idle`
# verbatim: teal #0aa2d6 (= _palette_fixed.teal = _paint_layers.rose[0], so
# gate 13q11 sees a canonical stop) at the ladder's two alphas. min(r,g,b)
# = 10, so 13us's 0.18 saturation floor sees a colour and not a grey.
#
# These are the SAME values the theme layer already ships one layer down:
# gtk-4.0/gtk.css `@define-color borders` / `--borders` is seams.idle and
# its popover frame is seams.structural. That is why the Settings HOME
# dashboard photographed a 1 px teal seam (#0B2837 rendered; teal at 0.22
# composites to #042834 over the void) while every interior page
# photographed #7C174E — the theme pass moved libadwaita's token and left
# this module's private one behind. Naming the rungs here is what makes the
# two surfaces the same colour again.
#
# ⚠ DELIBERATELY NOT imported from nyxus_palette.EDGE_STRUCTURAL /
# EDGE_IDLE. `EDGE_IDLE` there agrees with this file. `EDGE_STRUCTURAL` is
# still rgba(255, 255, 255, 0.07) — WHITE, which
# `_tokens.edges._deleted_vocabulary` bans outright from every border,
# border-color and outline declaration in the build ("white at low alpha
# over a dark ground IS A GREY"). The 76-edge sweep of 2026-08-17 moved the
# two GTK sheets and nyxus_chrome.py and missed the palette module that
# feeds them, so importing it would import the defect. Correcting it there
# moves every consumer at once, which is a wider repaint than this task was
# authorised for; it is REPORTED, not edited.
NYX_SEAM_STRUCTURAL = "rgba(79, 127, 166, 0.25)"   # finish 2026-09-08: glacier hairline
NYX_SEAM_IDLE       = "rgba(79, 127, 166, 0.45)"   # finish 2026-09-08: glacier rim

# Resolved: this is the palette's own RED_SOFT. §8 — RESERVED for
# destructive only.
DANGER_RED = RED_SOFT
# Selection / focus rings use NEON (prism primary) — never gold #d4b87a.

# ── Neon HUD accents (live accent.json · GALAXY / prism) ──────────
# Pull the SAME live accent everyone else uses so Settings matches. All
# selection/focus/active states below are re-pointed onto these.
# ⚠ FOUR MORE FALLBACK HEXES, REMOVED FOR THE REASON THE BLOCK ABOVE
# GIVES: this except-branch is unreachable behind an unguarded palette
# import, and an unreachable copy of the live accent is a copy that will
# never be noticed going stale.
from nyxus_palette import (  # type: ignore  # noqa: E402
    ACCENT_PRIMARY as NEON, ACCENT_SECONDARY as NEON_2,
    ACCENT_OK as NEON_OK, MARK_SOFT as NEON_LIFT,
)

# NEON_LIFT is the mark blended toward white until it clears 4.5:1 on the
# window ground — `accent.json _chrome.mark_soft`, which is a GENERATED rung,
# so it moves when the palette moves. It exists because libadwaita's accent has
# two roles and they need two rungs: `accent_bg_color` is the FILL (ink sits ON
# it) and `accent_color` is STANDALONE text/icons/links (it sits on the dark
# ground). One hex for both worked while the accent was teal and failed the
# moment it became the rose — the mark reads 3.04:1 as text on #040b0e, under
# AA. `nyxus-apply-accent` derives exactly this split for the GTK sheets; this
# is the same split for the Settings provider, which loads on top of them.

# ── THE LAYOUT KIT (WIP-651) ─────────────────────────────────────────
# The owner's uniform-layout order: the layout is built ONCE, in
# nyxus_settings_kit.py, and pages ASSEMBLE from it — SectionHeader with
# the sweep rule, CardGrid, NamedCard (name/note/slug, preview slot,
# number chip, selected ring), the live-paint chip integration point.
# The kit is pure presentation; every save path in this file is
# untouched by it.
#
# Wrapped like nyxus_chrome/nyxus_palette above: a stale ~/.nyxus farm
# seeded before the kit shipped would lack the symlink, and a degraded
# control center beats no control center. The stubs below are
# DEGRADATION ONLY — stock Adw look, same API — never a second copy of
# the layout (CLAUDE.md: one copy on purpose).
try:
    import nyxus_settings_kit as _KIT
except Exception as _kit_err:  # pragma: no cover — stale farm only
    logging.getLogger("nyxus").debug("settings kit unavailable: %s", _kit_err)

    class _KIT:  # type: ignore[no-redef]
        @staticmethod
        def install_kit_css() -> None:
            return None

        class SweepRule(Gtk.Separator):
            def __init__(self) -> None:
                super().__init__(orientation=Gtk.Orientation.HORIZONTAL)

        class KitGroup(Adw.PreferencesGroup):
            def __init__(self, title: str = "", note: str = "") -> None:
                super().__init__(title=title, description=note)

        class ColorSwatch(Gtk.Box):
            def __init__(self, hex_color: str, w: int = 108,
                         h: int = 56) -> None:
                super().__init__()
                self.set_size_request(w, h)

        class NamedCard(Gtk.Button):
            def __init__(self, name: str, note: str = "", slug: str = "",
                         value: str = "", preview=None, number=None) -> None:
                super().__init__()
                self.value = value or slug or name
                self.preview = preview
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                              spacing=4)
                if preview is not None:
                    box.append(preview)
                box.append(Gtk.Label(label=name, xalign=0))
                self.set_child(box)

            def set_selected(self, on: bool) -> None:
                if on:
                    self.add_css_class("selected")
                else:
                    self.remove_css_class("selected")
                chip = getattr(self.preview, "set_selected", None)
                if callable(chip):
                    chip(on)

        class CardGrid(Gtk.FlowBox):
            def __init__(self, max_per_line: int = 6,
                         min_per_line: int = 2) -> None:
                super().__init__()
                self.set_selection_mode(Gtk.SelectionMode.NONE)
                self.set_homogeneous(True)
                self.set_valign(Gtk.Align.START)
                self.set_max_children_per_line(max_per_line)
                self.set_min_children_per_line(min_per_line)
                self.set_column_spacing(12)
                self.set_row_spacing(12)
                self.cards = []

            def add_card(self, card, on_click=None):
                if on_click is not None:
                    card.connect("clicked", on_click)
                self.append(card)
                self.cards.append(card)
                return card

            def select_value(self, value: str) -> None:
                for c in self.cards:
                    c.set_selected(c.value == value)

        @staticmethod
        def grid_row(grid):
            row = Adw.PreferencesRow()
            row.set_activatable(False)
            row.set_selectable(False)
            row.set_child(grid)
            return row

        @staticmethod
        def live_paint_chip(layer: str, motion: str = "ambient",
                            w: int = 108, h: int = 72):
            try:
                from nyxus_swirl_preview import SwirlChip
            except Exception:
                return None
            return SwirlChip(layer=layer, motion=motion,
                             chip_w=w, chip_h=h)


# Nerd-font glyphs (§6 — never emoji in chrome).
GLYPHS = {
    "appearance":    "\uf53f",   # nf-mdi-palette
    "network":       "\uf1eb",   # nf-fa-wifi
    "bluetooth":     "\uf293",   # nf-fa-bluetooth_b
    "display":       "\ue163",   # nf-mdi-monitor
    "sound":         "\uf028",   # nf-fa-volume_up
    "power":         "\uf0e7",   # nf-fa-bolt
    "notifications": "\uf0f3",   # nf-fa-bell
    "datetime":      "\uf017",   # nf-fa-clock_o
    "keyboard":      "\uf11c",   # nf-fa-keyboard_o
    "mouse":         "\uf245",   # nf-fa-mouse_pointer
    "privacy":       "\uf023",   # nf-fa-lock
    "apps":          "\uf17c",   # nf-fa-th
    "storage":       "\uf0a0",   # nf-fa-hdd_o
    "updates":       "\uf0ed",   # nf-fa-cloud_download
    "accessibility": "\uf29a",   # nf-fa-universal_access
    "users":         "\uf0c0",   # nf-fa-users        (other people)
    "account":       "\uf007",   # nf-fa-user         (your own account)
    "about":         "\uf05a",   # nf-fa-info_circle
    "search":        "\uf002",   # nf-fa-search
    "check":         "\uf00c",   # nf-fa-check
    "chevron":       "\uf054",   # nf-fa-chevron_right
    "warn":          "\uf071",   # nf-fa-warning
    "backup":        "\uf187",   # nf-fa-archive
    "sync":          "\uf021",   # nf-fa-refresh
    "drop":          "\uf0ee",   # nf-fa-cloud_upload
    # Tier B glyphs (2026-05-14)
    "virt":          "\uf109",   # nf-fa-laptop      (VM)
    "containers":    "\uf1b3",   # nf-fa-cubes       (containers)
    "kernel":        "\uf17c",   # nf-fa-linux       (kernel)
    "gaming":        "\uf11b",   # nf-fa-gamepad     (gaming)
    "editors":       "\uf040",   # nf-fa-pencil      (editors)
    # Tier C glyphs (2026-05-14)
    "usb_firewall":  "\uf287",   # nf-fa-usb         (USB firewall)
    "secboot":       "\uf023",   # nf-fa-lock        (Secure Boot/TPM)
    "vpn":           "\uf132",   # nf-fa-shield      (VPN)
    "doh":           "\uf0ac",   # nf-fa-globe       (DoH)
    "mac_random":    "\uf109",   # nf-fa-laptop      (MAC randomize)
    "webcam":        "\uf030",   # nf-fa-camera      (used by cameras_mics)
    "gamepad":       "\uf11b",   # nf-fa-gamepad     (controllers alias)
    "color":         "\uf53f",   # nf-mdi-palette    (color profiles)
    "language":      "\uf1ab",   # nf-fa-language
    "shortcut":      "\uf11c",   # nf-fa-keyboard_o (alt)
    "crash":         "\uf188",   # nf-fa-bug
    "printers":      "\uf02f",   # nf-fa-print
    "gamepad":       "\uf11b",   # nf-fa-gamepad
    "webcam":        "\uf03d",   # nf-fa-video_camera
    "color":         "\uf1fb",   # nf-fa-eyedropper
    # Settings Completeness Standard (rev 2026-05-14) new sections
    "dock":          "\uf03e",   # nf-fa-picture_o    (dock)
    "wallpaper":     "\uf03e",   # nf-fa-picture_o    (wallpaper studio)
    "themepacks":    "\uf53f",   # nf-mdi-palette     (theme packs)
    "clipboard":     "\uf0ea",   # nf-fa-clipboard    (clipboard)
    "record":        "\uf03d",   # nf-fa-video_camera (screen recorder)
    "assistant":     "\uf075",   # nf-fa-comment      (NORA assistant)
    # Tier 1 — Brand (rev 2026-05-14)
    "welcome":       "\uf164",   # nf-fa-thumbs_up    (welcome / onboarding)
    "loginscreen":   "\uf023",   # nf-fa-lock         (login screen / SDDM)
    "plymouth":      "\uf135",   # nf-fa-rocket       (boot splash)
    "sounds":        "\uf001",   # nf-fa-music        (system sound theme)
    # Shell / desktop feature sections (rev 2026-07-24 — master-settings coverage)
    "compositor":    "\uf2d2",   # nf-fa-window_maximize (Hyprland)
    "bars":          "\uf0ca",   # nf-fa-list_ul       (EWW bars)
    "livewallpaper": "\uf008",   # nf-fa-film          (living wallpaper)
    "screenlock":    "\uf023",   # nf-fa-lock          (hyprlock)
    "idle":          "\uf186",   # nf-fa-moon_o        (screensaver / idle)
    "reactive":      "\uf1e6",   # nf-fa-plug          (reactive layer)
    "firewall":      "\uf132",   # nf-fa-shield        (firewalld)
}


# ──────────────────────────────────────────────────────────────────────
# Subprocess helpers — every backend call goes through these so we can
# log, time-bound, and never block the GTK main loop.
# ──────────────────────────────────────────────────────────────────────
def have(cmd: str) -> bool:
    return shutil.which(cmd) is not None


def sh(cmd, *, timeout: int = 4) -> Tuple[int, str, str]:
    """Synchronous command call. Use sparingly (init only).

    Takes an argv list (preferred) or a command string. A STRING IS NO LONGER
    RUN THROUGH A SHELL (WIP-256, 2026-08-10): it is split with `shlex.split`
    and executed as argv, so an interpolated value cannot turn into an
    operator. Every string call site in this file was audited with an AST
    walk first — 19 of them, and not one used a pipe, a redirect, a `;` or a
    `&&`, so nothing here wanted a shell in the first place. If you ever do
    need a pipeline, build it in Python or use `fire_and_forget(..., shell=True)`
    and say why at the call site.
    """
    try:
        if isinstance(cmd, str):
            r = subprocess.run(shlex.split(cmd), capture_output=True,
                               text=True, timeout=timeout,
                               stdin=subprocess.DEVNULL)
        else:
            r = subprocess.run(cmd, capture_output=True, text=True,
                               timeout=timeout, stdin=subprocess.DEVNULL)
        return r.returncode, r.stdout, r.stderr
    except subprocess.TimeoutExpired:
        return 124, "", f"timeout after {timeout}s"
    except FileNotFoundError as e:
        return 127, "", str(e)
    except Exception as e:
        log.warning("sh(%r): %s", cmd, e)
        return 1, "", str(e)


def sh_async(cmd, on_done: Optional[Callable[[Tuple[int, str, str]], None]] = None,
             *, timeout: int = 8) -> None:
    """Background shell call. Result delivered on the GTK main thread."""
    def worker():
        result = sh(cmd, timeout=timeout)
        if on_done:
            GLib.idle_add(on_done, result)
        return False
    import threading
    threading.Thread(target=worker, daemon=True).start()


_HYPRLAND_CONF = Path.home() / ".config" / "hypr" / "hyprland.conf"
# Recognized launch commands → friendly user-facing label.
# Anything not in the map falls back to the literal command (truncated)
# so a drifted bind still shows up rather than disappearing silently.
_BIND_LABELS = {
    "nyxus-clipboard":      "NYXUS Clipboard",
    "nyxus-files":          "NYXUS Files",
    "nyxus-updater":        "NYXUS Updater",
    "nyxus-store":          "NYXUS Store",
    "nyxus-backup":         "NYXUS Backup",
    "nyxus-drop":           "NYXUS Drop",
    "nyxus-record":         "NYXUS Record",
    "nyxus-context-menu.sh":"NYXUS Context menu",
    "nyxus-set-wallpaper.sh":"NYXUS Wallpaper",
    "nyxus_wallpaper_studio.py":"NYXUS Wallpaper Studio",
    "nyxus_launcher.py":    "NYXUS Spotlight",
    "nyxus_terminal.py":    "NYXUS Terminal",
    "nyxus_doctor.py":      "Doctor (diagnostics)",
    "nyxus_screenshot.py":  "Screenshot",
    "rofi":                 "Start menu (rofi)",
    "firefox":              "Browser",
    "alacritty":            "Terminal (alacritty)",
    "hyprlock":             "Lock screen",
    "wlogout":              "Logout menu",
    "hyprshot":             "Screenshot region",
    "playerctl":            "Media keys",
    "wpctl":                "Volume",
    "brightnessctl":        "Brightness",
}


def parse_hypr_binds(path: Path = _HYPRLAND_CONF) -> List[Tuple[str, str, str]]:
    """Live-parse `bind = MODS, KEY, action, args` from hyprland.conf.

    Returns [(label, chord, raw_command)] in file order. Empty list if
    the file is missing or unreadable — caller can fall back to a
    curated table.
    """
    if not path.exists():
        return []
    try:
        text = path.read_text(errors="replace")
    except Exception as e:
        log.warning("parse_hypr_binds %s: %s", path, e)
        return []
    out: List[Tuple[str, str, str]] = []
    bind_re = re.compile(
        r"^\s*bind[lermn]*\s*=\s*([^,]*),\s*([^,]+),\s*([^,]+)"
        r"(?:,\s*(.+))?$")
    for line in text.splitlines():
        # strip trailing inline comment
        line_no_cmt = re.sub(r"\s+#.*$", "", line)
        m = bind_re.match(line_no_cmt)
        if not m:
            continue
        mods, key, action, args = m.groups()
        mods = " ".join(mods.split()).replace("$mod", "Super")
        # Build chord (e.g. "Super + Shift + V")
        chord_parts = [p.strip().capitalize() for p in mods.split() if p.strip()]
        chord_parts.append(key.strip())
        chord = " + ".join(chord_parts) if chord_parts else key.strip()
        # Build human label
        action = action.strip()
        args = (args or "").strip()
        if action == "exec":
            # Inspect the first meaningful token of the command
            tokens = re.findall(r"\S+", args)
            target = ""
            for t in tokens:
                base = Path(t).name
                if base in _BIND_LABELS:
                    target = base
                    break
                # Some commands are like `python3 ~/.nyxus/foo.py args`
                if base.endswith(".py") or base.endswith(".sh"):
                    target = base
                    break
                # Skip wrappers
                if base in ("python3", "bash", "sh", "env", "exec",
                            "pkexec", "sudo"):
                    continue
                if not target:
                    target = base
                    break
            label = _BIND_LABELS.get(target, target or args[:36])
        else:
            # Built-in dispatcher (workspace, movefocus, exec-shell, …)
            label = action if not args else f"{action} {args[:24]}"
        out.append((label, chord, f"{action} {args}".strip()))
    return out


def _ime_running() -> bool:
    """True if the input-method daemon is up right now (WIP-118).

    Reported rather than assumed. The Language page states whether fcitx5 is
    running, merely installed, or absent, because those three are genuinely
    different situations for a user who cannot type their own language — and
    "installed" alone would be the same false-green this app has been cleaning
    out of every other page.

    pgrep, not a D-Bus round-trip: this runs while building a page, and a page
    build must not block on a service that may not be there.
    """
    try:
        return subprocess.run(["pgrep", "-x", "fcitx5"],
                              stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL,
                              timeout=2).returncode == 0
    except Exception:
        return False


def fire_and_forget(cmd, *, shell: bool = False) -> None:
    """Spawn a detached process; we don't care about exit code.

    NO SHELL BY DEFAULT (WIP-256, 2026-08-10). This used to be an
    unconditional `subprocess.Popen(cmd, shell=True, ...)` across 68 string
    call sites, several of which interpolate a value — a `.desktop` Exec
    line, a binary name, a filesystem path — straight into the command. A
    path with a `;` or a `$(...)` in it was one launch away from being
    executed as shell source.

    An AST walk over every call site in this file showed only FIVE that
    actually want a shell (a `;`, a `||` fallback chain, a `$(...)`, and one
    cliphist pipeline). Those now pass `shell=True` explicitly and each is a
    literal constant with nothing interpolated into it. Everything else —
    including every call that interpolates — is split with `shlex.split` and
    executed as argv, where an operator is just a filename that does not
    exist.

    Pass an argv list to skip the split entirely; that is the best option for
    anything built from user data.
    """
    try:
        if shell:
            # Deliberate, audited pipeline. Only ever a literal constant —
            # never build this string out of a path, a name or a config value.
            subprocess.Popen(cmd, shell=True, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL,
                             start_new_session=True)
            return
        argv = list(cmd) if isinstance(cmd, (list, tuple)) else shlex.split(cmd)
        if not argv:
            log.warning("fire_and_forget(%r): empty command", cmd)
            return
        subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL,
                         start_new_session=True)
    except Exception as e:
        log.warning("fire_and_forget(%r): %s", cmd, e)


# ──────────────────────────────────────────────────────────────────────
# Privileged actions (polkit)
#
# Every root operation goes through a nyxus-*-helper under pkexec. Two
# rules, both learned the hard way:
#
#   1. NEVER let a privileged call block forever. Without a polkit agent
#      pkexec falls back to a TTY prompt; with no tty attached that can
#      sit there holding the GTK callback. Every call is timeout-bounded
#      and runs off the main loop.
#   2. NEVER present a control we already know cannot work. If the helper
#      or an authentication agent is missing, say so in the row instead
#      of failing after the user has already typed something.
# ──────────────────────────────────────────────────────────────────────
LIBEXEC = Path("/usr/local/libexec")

# Agents that can service a polkit request on this desktop. polkit-gnome is
# hyprpolkitagent is what the ISO ships now (Wayland-native — the old
# polkit-gnome agent never showed its prompt on Hyprland). The others are
# accepted so a customised session still
# reports capable.
_POLKIT_AGENTS = (
    "polkit-gnome-authentication-agent-1",
    "polkit-kde-authentication-agent-1",
    "polkit-mate-authentication-agent-1",
    "lxpolkit",
    "hyprpolkitagent",
    "pantheon-agent-polkit",
)


def polkit_agent_running() -> bool:
    """True if some polkit authentication agent can show a prompt."""
    for agent in _POLKIT_AGENTS:
        if sh(["pgrep", "-x", agent], timeout=2)[0] == 0:
            return True
    # pgrep -x matches the comm name only; some agents are launched via a
    # wrapper with a longer argv.
    return sh(["pgrep", "-f", "polkit.*authentication-agent"],
              timeout=2)[0] == 0


def helper_path(name: str) -> Optional[Path]:
    """Return the installed privileged helper, or None."""
    p = LIBEXEC / name
    return p if p.is_file() else None


def privileged_status(helper: str) -> Tuple[bool, str]:
    """(usable, human reason). Never raises."""
    if not os.access("/usr/bin/pkexec", os.X_OK):
        return False, "pkexec is not installed — privileged changes are off"
    if helper_path(helper) is None:
        return False, (f"{helper} is not installed "
                       f"(expected in {LIBEXEC}) — reinstall nyxus-scripts")
    if not polkit_agent_running():
        return False, ("no polkit authentication agent is running, so an "
                       "admin prompt cannot be shown — log out and back in, "
                       "or start hyprpolkitagent")
    return True, "asks for an administrator password"


def run_privileged(helper: str, args: List[str],
                   on_done: Callable[[bool, str], None],
                   *, timeout: int = 45) -> None:
    """Run `helper args` under pkexec, off the GTK main loop.

    on_done(ok, message) is delivered on the main thread. Bounded by
    `timeout` so a stuck authentication can never wedge the UI; the
    default is generous enough for a human to type a password.
    """
    usable, why = privileged_status(helper)
    if not usable:
        GLib.idle_add(on_done, False, why)
        return
    cmd = ["pkexec", str(LIBEXEC / helper), *args]

    def _done(res: Tuple[int, str, str]) -> None:
        rc, out, err = res
        if rc == 0:
            on_done(True, (out or "").strip())
        elif rc == 126:
            on_done(False, "cancelled — administrator approval not given")
        elif rc == 127:
            on_done(False, "authorisation failed or the helper is missing")
        elif rc == 124:
            on_done(False, "timed out waiting for administrator approval")
        else:
            detail = (err or out or "").strip().splitlines()
            on_done(False, detail[-1][:120] if detail else f"failed (rc={rc})")

    sh_async(cmd, _done, timeout=timeout)


# ──────────────────────────────────────────────────────────────────────
# Persistence
# ──────────────────────────────────────────────────────────────────────
def load_prefs() -> dict:
    if CFG_FILE.exists():
        try:
            return json.loads(CFG_FILE.read_text())
        except Exception as e:
            log.warning("load_prefs: %s", e)
    return {}


def save_prefs(prefs: dict) -> None:
    try:
        CFG_FILE.write_text(json.dumps(prefs, indent=2))
    except Exception as e:
        log.warning("save_prefs: %s", e)


# ──────────────────────────────────────────────────────────────────────
# hypridle contract — shared by Settings ▸ Power and Settings ▸ Screensaver.
# Both pages must write the SAME file the SAME way, or one silently undoes
# the other (that is how the screensaver stage got dropped: the Power page's
# generator was the only writer and did not know about it).
# ──────────────────────────────────────────────────────────────────────
HYPRIDLE_CONF_PATH = str(Path.home() / ".config/hypr/hypridle.conf")
HYPRIDLE_DEFAULTS = {
    "saver_on":           1,   # show the NYXUS screensaver when idle
    "saver_secs":       300,   # 5 min  — dim + launch screensaver
    "dim_secs":           0,   # standalone dim ONLY when saver is off
    "lock_secs":        600,   # 10 min — lockscreen
    "screen_secs":      900,   # 15 min — DPMS off
    "suspend_secs":    1800,   # 30 min — suspend (battery)
    "suspend_ac_secs":    0,   # 0 = never on AC
}


def hypridle_prefs() -> dict:
    prefs = load_prefs()
    p = prefs.setdefault("power", {})
    for k, v in HYPRIDLE_DEFAULTS.items():
        p.setdefault(k, v)
    return p


def build_hypridle_conf(p: dict) -> str:
    """Pure NYXUS-prefs → hypridle.conf text (no I/O, so it is unit-testable).

    ★ This emits the WHOLE NYXUS idle pipeline, not just the timers a page
    shows. The previous generator dropped the 45s idle-glass and the
    `nyxus-screensaver` launch entirely, so the first idle-timer change in
    Settings silently stopped the screensaver from ever appearing. The stages
    mirror the shipped hypridle.conf; the timers are the only thing the user
    changes.

    ⚠ EVERY LOCK ROUTE HERE GOES THROUGH `nyxus-lock-guard`. It is not
    optional and it is not a preference.

    Until 2026-08-10 this generator emitted `hyprlock` and
    `loginctl lock-session` directly. That silently re-opened WIP-114: the
    guard is the only thing that refuses to lock an account with NO PASSWORD,
    and locking a passwordless account traps the owner outside his own session
    with no way back but a hard reset. So the shipped hypridle.conf routed
    every lock through the guard — and then the first touch of a Settings
    slider overwrote that file with a version that did not. The trap was one
    toggle away at all times, in the one place a user goes to make the machine
    safer.

    The guard also chooses between the two lock screens (the Quickshell
    surface and hyprlock), so bypassing it did not merely remove a safety
    check, it pinned the user to the old lock screen as well.

    ── 2026-08-17: THE SAVER STAGE IS NOT EMITTED ANY MORE ──────────────
    `shell/Screensaver.qml` engages itself from `IdleMonitor`, Quickshell's
    binding for `ext-idle-notify-v1` — the same compositor protocol hypridle
    consumes — at `power.saver_secs`, read from the same prefs this function
    reads. So a listener here would be a SECOND thing racing the first to
    show the same picture, and the brightness dim that used to accompany it
    would be dimming a field of small bright points on true black.

    That is a straight fix to a measured failure, not a preference:

      · `have("nyxus-screensaver")` used to gate this whole block, and on the
        owner's machine `/usr/local/bin/nyxus-screensaver` DOES NOT EXIST —
        it is an ISO-profile file and his session is a dev checkout. So the
        stage was deleted from his generated config for a reason that had
        nothing to do with whether he wanted a screensaver.
      · That same call also gated the 45 s idle-glass stage, which therefore
        disappeared with it. It no longer does: glass has nothing to do with
        the saver program and is gated on the SWITCH alone now.

    `saver_on` is still honoured and is still the user's switch — the shell
    reads the identical key. What is gone is the requirement that a separate
    program be installed before the switch means anything.
    """
    saver_on = int(p.get("saver_on", 1))
    idle_glass = str(Path.home() / ".config/hypr/scripts/nyxus-idle-glass.sh")
    has_glass = Path(idle_glass).exists()
    # The weather kick is backgrounded and comes BEFORE the guard, so the
    # lock's living sky is current the moment it paints and can never delay
    # the lock itself. Same order as the shipped hypridle.conf.
    _guard = "(nyxus-lock-weather update &) ; nyxus-lock-guard"
    lock_cmd = (f"nyxus-sound lock ; {_guard}"
                if have("nyxus-sound") else _guard)
    lines = [
        "# nyxus-managed: regenerated by Settings → Power / Screensaver. "
        "Manual edits will be overwritten.",
        "general {",
        f"    lock_cmd = {lock_cmd}",
        *(["    unlock_cmd = nyxus-sound unlock"] if have("nyxus-sound") else []),
        f"    before_sleep_cmd = {_guard}",
        "    after_sleep_cmd  = hyprctl dispatch dpms on",
        "    ignore_dbus_inhibit = false",
        "}",
        "",
    ]
    if saver_on and has_glass:
        lines += [
            "listener {",
            "    timeout    = 45",
            f"    on-timeout = {idle_glass} on",
            f"    on-resume  = {idle_glass} off",
            "}",
            "",
        ]
    # `p["saver_secs"]` is deliberately NOT consumed here — see the docstring.
    # The shell reads it from the same file and owns that stage. A comment
    # goes into the generated config at that timeout so the next reader finds
    # the stage instead of concluding there isn't one.
    if saver_on and p["saver_secs"] > 0:
        lines += [
            f"# {p['saver_secs']} s — the screensaver. No listener: "
            "shell/Screensaver.qml engages itself off the same",
            "# ext-idle-notify-v1 clock hypridle reads, at power.saver_secs "
            "from ~/.config/nyxus/settings.json.",
            "",
        ]
    elif p["dim_secs"] > 0 and have("brightnessctl"):
        lines += [
            "listener {",
            f"    timeout = {p['dim_secs']}",
            "    on-timeout = brightnessctl -s set 10%",
            "    on-resume  = brightnessctl -r",
            "}",
            "",
        ]
    if p["lock_secs"] > 0:
        # No `pkill -f nyxus_screensaver` leading this any more. It went with
        # the program it was killing, and the replacement is not a kill:
        # shell.qml binds `Screensaver.blocked` to `Lock.locked`, so the saver
        # stands down when the lock engages, in the shell, where it can be
        # seen. A `pkill` in a generated config is exactly the kind of
        # invisible teardown that made the old saver impossible to reason
        # about.
        lines += [
            "listener {",
            f"    timeout = {p['lock_secs']}",
            "    on-timeout = nyxus-lock-guard",
            "}",
            "",
        ]
    if p["screen_secs"] > 0:
        lines += [
            "listener {",
            f"    timeout = {p['screen_secs']}",
            "    on-timeout = hyprctl dispatch dpms off",
            "    on-resume  = hyprctl dispatch dpms on",
            "}",
            "",
        ]
    if p["suspend_secs"] > 0:
        lines += [
            "listener {",
            f"    timeout = {p['suspend_secs']}",
            "    on-timeout = sh -c 'ac=$(cat /sys/class/power_supply/A*/online 2>/dev/null | head -1); [ \"$ac\" != \"1\" ] && systemctl suspend'",
            "}",
            "",
        ]
    if p["suspend_ac_secs"] > 0:
        lines += [
            "listener {",
            f"    timeout = {p['suspend_ac_secs']}",
            "    on-timeout = sh -c 'ac=$(cat /sys/class/power_supply/A*/online 2>/dev/null | head -1); [ \"$ac\" = \"1\" ] && systemctl suspend'",
            "}",
            "",
        ]
    return "\n".join(lines)


def regenerate_hypridle() -> bool:
    """Write hypridle.conf from current prefs and restart the service."""
    try:
        cfg = Path(HYPRIDLE_CONF_PATH)
        cfg.parent.mkdir(parents=True, exist_ok=True)
        cfg.write_text(build_hypridle_conf(hypridle_prefs()))
        sh_async(["systemctl", "--user", "restart", "hypridle.service"],
                 None, timeout=4)
        return True
    except Exception as e:
        log.warning("hypridle write: %s", e)
        return False


# ══════════════════════════════════════════════════════════════════════
# The app-preferences hook (SPEC_NYXUS_APP_SUITE §3.2 · 2026-08-11 · U)
#
# Imported under ALIASES. This module already has its own module-level
# `load_prefs` / `save_prefs` for the Settings app's settings.json — a
# different file for a different purpose — and letting the two share a
# name is precisely the confusion that §3.2 has to avoid. App preferences
# live in ONE place, ~/.config/nyxus/app-prefs.json, and are reached only
# through nyxus_appkit.
#
# It sits here, above SECTIONS, because the nineteen app sub-sections are
# GENERATED from nyxus_app_specs a few dozen lines below rather than typed
# out. Nineteen hand-written SectionDefs would be nineteen chances for the
# sidebar and the registry to disagree about what the roster is.
# ══════════════════════════════════════════════════════════════════════
try:
    import nyxus_app_specs as APP_SPECS
    from nyxus_appkit import (
        UNIVERSAL_PREFS as APP_UNIVERSAL_PREFS,
        APP_PREFS as APP_PREFS_FILE,
        load_prefs as app_load_prefs,
        save_prefs as app_save_prefs,
    )
    HAS_APP_PREFS = True
except Exception as _app_prefs_err:                       # pragma: no cover
    # Every name below must still be BOUND, not merely absent. Gate 13uk
    # AST-checks this file for names it uses and never binds, because
    # WIP-328 was an unbound name in every window of every app for weeks,
    # invisible behind a bare except. A missing hook must cost the app
    # sub-sections and nothing else — the other sixty pages still open.
    log.warning("app preferences hook unavailable: %s", _app_prefs_err)
    APP_SPECS = None
    APP_UNIVERSAL_PREFS = []
    APP_PREFS_FILE = Path(os.path.expanduser(
        "~/.config/nyxus/app-prefs.json"))
    HAS_APP_PREFS = False

    def app_load_prefs(app_key: str) -> dict:
        return {}

    def app_save_prefs(app_key: str, values: dict) -> None:
        return None


# ──────────────────────────────────────────────────────────────────────
# Section registry — single source of truth for sidebar order.
# Each entry describes one shipped settings page.
# ──────────────────────────────────────────────────────────────────────
@dataclass(frozen=True)
class SectionDef:
    key: str
    title: str
    subtitle: str       # one-line description shown beneath the title
    glyph: str
    keywords: str       # search index (comma-separated)
    tier: int           # maturity flag (current shipped set is tier=1)
    category: str = ""  # taxonomy bucket — drives sidebar group headers

# Sidebar order is preserved for category grouping (Mac System Settings
# style). Each section declares its category; SettingsWindow renders a
# subtle header above the first row of each new category.
SECTIONS: Tuple[SectionDef, ...] = (
    # ── Personal ────────────────────────────────────────────────────────
    SectionDef("welcome",       "Welcome",
               "First-run setup wizard — launch, skip steps, mark complete",
               "welcome",
               "welcome,onboarding,wizard,first run,first boot,setup,"
               "tour,intro,getting started", 1,
               "Personal"),
    # WIP-324: this read "SDDM theme, background, autologin, numlock". The
    # build has not used SDDM since greetd replaced it — sddm is not in
    # packages.x86_64 and is not installed on the ISO — so the one line
    # describing this page named a component the user does not have. `sddm`
    # stays in the SEARCH keywords on purpose: someone arriving from another
    # distro will type it, and this is the page they want.
    SectionDef("loginscreen",   "Login Screen",
               "greetd/regreet theme, background, session, numlock",
               "loginscreen",
               "sddm,login,greeter,greetd,regreet,lock,autologin,numlock,"
               "background,wallpaper,session,user", 1,
               "Personal"),
    SectionDef("plymouth",      "Boot Splash",
               "Plymouth theme, animation, initramfs hook",
               "plymouth",
               "plymouth,boot,splash,bootsplash,initramfs,initrd,"
               "mkinitcpio,startup,logo,animation", 1,
               "Personal"),
    SectionDef("sounds",        "Sound Pack",
               "System sounds, alerts, per-event toggles, NYXUS theme",
               "sounds",
               "sound,sounds,audio,alert,alerts,bell,chime,notification,"
               "login,logout,lock,unlock,beep,theme,canberra,freedesktop", 1,
               "Personal"),
    SectionDef("appearance",    "Appearance",
               "Wallpaper, theme variant, font scale, living paint",
               "appearance",
               "wallpaper,background,theme,dark,font,scale,accent,style,"
               "swirl,living paint,paint,effects,reactive,music,beat", 1,
               "Personal"),
    SectionDef("accessibility", "Accessibility",
               "Large text, reduce motion, sticky keys",
               "accessibility",
               "accessibility,a11y,zoom,contrast,motion,sticky,screen reader", 1,
               "Personal"),
    SectionDef("notifications", "Notifications",
               "Do not disturb, history, per-app rules",
               "notifications",
               "notification,dnd,quiet,alert,toast,banner", 1,
               "Personal"),
    # ── Devices ─────────────────────────────────────────────────────────
    SectionDef("display",       "Display",
               "Resolution, refresh, scale, brightness",
               "display",
               "display,monitor,resolution,refresh,scale,brightness,hidpi", 1,
               "Devices"),
    SectionDef("sound",         "Sound",
               "Output, input, per-app volume",
               "sound",
               "sound,audio,volume,microphone,mic,speaker,headphone", 1,
               "Devices"),
    SectionDef("keyboard",      "Keyboard",
               "Layout, repeat rate, shortcuts",
               "keyboard",
               "keyboard,layout,xkb,repeat,shortcut,hotkey,bind", 1,
               "Devices"),
    SectionDef("mouse",         "Mouse & Touchpad",
               "Speed, accel, natural scroll, tap",
               "mouse",
               "mouse,touchpad,trackpad,pointer,scroll,tap,acceleration", 1,
               "Devices"),
    SectionDef("bluetooth",     "Bluetooth",
               "Devices, pairing, audio profile",
               "bluetooth",
               "bluetooth,bt,pair,headphones,speaker,audio,device", 1,
               "Devices"),
    SectionDef("printers",      "Printers & Scanners",
               "CUPS print queues, default printer, test page",
               "printers",
               "printer,scanner,cups,lpstat,lpadmin,print,paper,queue", 1,
               "Devices"),
    SectionDef("cameras_mics",  "Camera & Microphone",
               "Detected video/audio capture devices, test tools",
               "webcam",
               "camera,webcam,microphone,mic,v4l2,video,capture,record,"
               "cheese,arecord,pactl", 1,
               "Devices"),
    SectionDef("controllers",   "Game Controllers",
               "Joysticks, gamepads, axes & button test",
               "gamepad",
               "controller,gamepad,joystick,xbox,playstation,steam,"
               "evtest,jstest,input", 1,
               "Devices"),
    SectionDef("color",         "Color profiles",
               "ICC color profiles per display (colord)",
               "color",
               "color,colord,icc,profile,calibration,monitor,display,"
               "colormgr,gamma", 1,
               "Devices"),
    SectionDef("network",       "Network",
               "Wi-Fi, ethernet, VPN, DNS, hotspot",
               "network",
               "wifi,wireless,ethernet,vpn,dns,internet,connection,"
               "hotspot,tether,share", 1,
               "Devices"),
    # ── System ──────────────────────────────────────────────────────────
    SectionDef("power",         "Power",
               "Battery, profiles, sleep, lid behavior",
               "power",
               "power,battery,sleep,suspend,lid,profile,energy,charge", 1,
               "System"),
    SectionDef("datetime",      "Date & Time",
               "Timezone, NTP, format",
               "datetime",
               "date,time,timezone,clock,ntp,12,24,format", 1,
               "System"),
    SectionDef("privacy",       "Privacy & Security",
               "Location, mic, camera, screen recording",
               "privacy",
               "privacy,security,permission,location,microphone,camera", 1,
               "System"),
    SectionDef("apps",          "Apps & Defaults",
               "Installed apps, default browser/terminal, autostart",
               "apps",
               "apps,application,default,browser,terminal,autostart,mime", 1,
               "System"),
    SectionDef("storage",       "Storage",
               "Disks, usage, SMART health, cleanup",
               "storage",
               "storage,disk,drive,usage,smart,smartctl,health,clean", 1,
               "System"),
    SectionDef("updates",       "Updates",
               "System packages and AUR",
               "updates",
               "update,upgrade,pacman,aur,package,version", 1,
               "System"),
    # ── Account ─────────────────────────────────────────────────────────
    SectionDef("account",       "Your Account",
               "Your picture, display name and administrator status",
               "account",
               "me,my account,your info,profile,avatar,picture,photo,"
               "display name,full name,real name,who am i,admin,"
               "administrator,standard user,sign in,identity", 1,
               "Account"),
    SectionDef("users",         "Users",
               "Add, remove and manage other people's accounts",
               "users",
               "user,users,other people,account,password,group,shell,"
               "passwd,add user,delete user,sudo,wheel", 1,
               "Account"),
    SectionDef("sync",          "NYXUS Account",
               "Opt-in sync of wallpaper, theme, settings",
               "sync",
               "account,sync,cloud,wallpaper,theme,settings,token", 1,
               "Account"),
    # ⚠ TITLE, not just a label: two sidebar rows that read the same are two
    # rows the user cannot tell apart (WIP-556). This is the SYSTEM snapshot
    # page — snapper restore points — while `nyxapp_backup` under NYXUS Apps
    # is the Backup APP's own preferences. Both must exist; neither may be
    # called plain "Backup". The AppSpec title is not the one to change: gate
    # 13uq pins every AppSpec title to its .desktop `Name=`.
    SectionDef("backup",        "System Snapshots",
               "Snapshots, schedule, restore (snapper)",
               "backup",
               "backup,snapshot,snapper,timeshift,restore,schedule,history,rollback", 1,
               "Account"),
    SectionDef("drop",          "NYXUS Drop",
               "Send files & text to nearby devices (KDE Connect)",
               "drop",
               "drop,airdrop,share,kdeconnect,phone,nearby,send", 1,
               "Account"),
    SectionDef("about",         "About",
               "System info, kernel, hardware, version",
               "about",
               "about,version,kernel,hardware,cpu,gpu,ram,uptime,build", 1,
               "Account"),
    SectionDef("language",      "Language & Region",
               "Display language, locale (gettext)",
               "language",
               "language,locale,region,gettext,i18n,translation,po,mo,"
               "lang,country", 1,
               "Personal"),
    SectionDef("parental",      "Parental Controls",
               "Bedtime, web blocklist (nudge-only, never lockout)",
               "users",
               "parental,kids,family,bedtime,blocklist,filter,limit,lock", 1,
               "Account"),
    SectionDef("app_perms",     "App Permissions",
               "Per-Flatpak camera, mic, network, filesystem access",
               "apps",
               "permission,sandbox,flatpak,camera,microphone,network,fs,"
               "portal,override", 1,
               "System"),
    # ── System (security lives here so it's reachable from the
    # System bucket users expect; the full Security Center is a
    # standalone app launched from the embedded SectionPage) ──────────
    SectionDef("security",      "Security",
               "Firewall, virus, account, encryption, privacy, panic",
               "privacy",
               "security,defender,firewall,virus,clamav,ufw,encryption,"
               "luks,vault,vpn,doh,tpm,secure boot,usbguard,fwupd,"
               "panic,lockdown,audit,faillock,pam,recovery,trust,"
               "permissions,camera,microphone,location,screen", 1,
               "System"),
    # ── Tier B (2026-05-14) — Virt / Containers / Kernel / Gaming / Editors ──
    SectionDef("gaming",        "Gaming",
               "Steam, Proton-GE, GameMode, MangoHud",
               "gaming",
               "gaming,game,steam,proton,proton-ge,gamemode,mangohud,"
               "gamescope,fps,wine,dxvk,vkd3d", 1,
               "Devices"),
    # ── Tier C (2026-05-14) — Secure Boot / VPN / DoH / MAC ──
    SectionDef("secboot",       "Secure Boot · TPM",
               "sbctl + tpm2-tools status, key enrollment, PCR read",
               "secboot",
               "secure boot,sbctl,tpm,tpm2,uefi,enroll,sign,measured boot,"
               "pcr,attestation,microsoft keys", 1,
               "System"),
    SectionDef("vpn",           "VPN",
               "WireGuard + OpenVPN via NetworkManager",
               "vpn",
               "vpn,wireguard,openvpn,nm,nmcli,tunnel,private,"
               "import,ovpn,conf", 1,
               "System"),
    SectionDef("doh",           "DNS-over-HTTPS",
               "dnscrypt-proxy: off / Cloudflare / Quad9",
               "doh",
               "dns,doh,dnscrypt,cloudflare,quad9,encrypted,resolver,privacy", 1,
               "System"),
    SectionDef("mac_random",    "MAC Randomization",
               "NetworkManager wifi.cloned-mac-address policy",
               "mac_random",
               "mac,randomize,random,wifi,cloned,nmcli,network manager,"
               "privacy,tracking,anonymity,macchanger", 1,
               "System"),
    # ── Personal additions (rev 2026-05-14) — Settings Completeness ──
    # The subtitle is what the sidebar row promises, so it must not promise
    # controls this page no longer has (WIP-393). It listed "Pinned apps,
    # position, size, autohide, indicators" — all of which were written to
    # dock.toml for a daemon removed on 2026-08-12. The key stays because
    # four shell surfaces deep-link to it; see DockPage's docstring.
    SectionDef("dock",          "Taskbar",
               "Drawn by the desktop shell — nothing to configure here yet",
               "dock",
               "dock,bar,launcher,pinned,taskbar,shelf,position,autohide,"
               "indicator", 1,
               "Personal"),
    # ⚠ This is the row the owner saw twice (WIP-556): it was also called
    # "Wallpaper Studio", which is the NAME OF AN APP, and the app's own
    # preference row (`nyxapp_wallpaper-studio`, NYXUS Apps) carries that
    # name legitimately. This page is the system wallpaper picker; the other
    # is the app's settings. "studio" stays in the keywords so the row is
    # still found by the word the owner would type.
    SectionDef("wallpaper",     "Wallpaper",
               "Browse, preview, and apply NYXUS wallpapers",
               "wallpaper",
               "wallpaper,background,studio,picker,preview,swaybg,"
               "nyxus-set-wallpaper", 1,
               "Personal"),
    SectionDef("themepacks",    "Theme Packs",
               "Nyxus Suxyn (ice) — locked accent + glow + grain",
               "themepacks",
               "theme,pack,accent,palette,style,variant,nyxus-apply-accent,"
               "prism,alien,neon,glow,grain", 1,
               "Personal"),
    # ⚠ The cliphist DAEMON's settings — how much the service keeps and what
    # it refuses to keep. `nyxapp_clipboard` under NYXUS Apps is the Clipboard
    # app's own preferences. Both were called "Clipboard" (WIP-556).
    SectionDef("clipboard",     "Clipboard Service",
               "History size, persistence, secrets filter (cliphist)",
               "clipboard",
               "clipboard,clip,cliphist,wl-copy,wl-paste,history,paste,copy,"
               "secrets,password", 1,
               "Personal"),
    SectionDef("record",        "Screen Recorder",
               "wf-recorder defaults: codec, audio, region, output dir",
               "record",
               "record,recorder,screen,capture,wf-recorder,grim,slurp,"
               "video,mp4,webm,audio,frame", 1,
               "Devices"),
    # ── Desktop / shell feature coverage (rev 2026-07-24) ─────────────────
    # Every reactive/shell feature that previously had no Settings home now
    # lives in the master Settings so nothing ships un-configurable.
    SectionDef("compositor",    "Compositor",
               "Hyprland: live reload, per-shard editing, config errors",
               "compositor",
               "hyprland,compositor,wayland,window,tiling,reload,conf.d,"
               "shard,rules,blur,opacity,animation", 1,
               "Desktop"),
    SectionDef("livewallpaper", "Live Wallpaper",
               "Animated mpvpaper background — enable, static fallback",
               "livewallpaper",
               "live,animated,wallpaper,mpvpaper,motion,video,background,"
               "swaybg,living", 1,
               "Desktop"),
    SectionDef("screenlock",    "Lock Screen",
               "Hyprlock lock screen + idle-to-lock timing",
               "screenlock",
               "lock,hyprlock,screen lock,idle,lock now,loginctl,session,"
               "security,pam", 1,
               "Desktop"),
    SectionDef("idle",          "Screensaver & Idle",
               "hypridle pipeline + NYXUS screensaver preview",
               "idle",
               "screensaver,idle,hypridle,dim,dpms,suspend,sleep,saver,"
               "matrix,preview", 1,
               "Desktop"),
    SectionDef("firewall",      "Firewall",
               "firewalld system firewall — status, zone, enable/disable",
               "firewall",
               "firewall,firewalld,network,zone,iptables,nftables,block,"
               "allow,port,security", 1,
               "System"),
)

# ══════════════════════════════════════════════════════════════════════
# SPEC_NYXUS_APP_SUITE §3.2 — one sub-section per NYXUS app
#
# GENERATED from nyxus_app_specs, not typed out. The roster is nineteen
# apps and gate 13q13 already pins it; a second hand-written list here
# would be a second answer to "what is the roster", and this repo has
# shipped three faults whose whole shape was one fact with several copies.
#
# The section key is "nyxapp_" + the app's PREFERENCE key, so the page can
# recover the key it must read and write from section.key alone — see
# AppSettingsPage. The prefix keeps it clear of the existing page keys
# ("apps" is Default Applications, "clipboard" is the cliphist service
# page, "wallpaper" is the system wallpaper picker): those are
# system-side pages, these are the apps' own preferences.
#
# ⚠ THE KEYS BEING DISTINCT IS NOT ENOUGH — THE TITLES MUST BE TOO.
# The prefix above guarantees no key collides. Nothing guaranteed that no
# TITLE collides, and three did: the owner reported "there are two
# wallpaper studios in settings" on 2026-08-12 (WIP-556), and the sweep
# that followed found "Backup" and "Clipboard" doubled the same way. The
# user never sees a key. They see 68 rows, and two rows reading the same
# word are two rows they cannot choose between.
#
# This is a CLASS defect, not three typos: any of these 19 generated rows
# can collide with any of the 48 hand-written ones above, and it happens
# silently at import. Gate 13vm in iso-builder/verify-profile.sh now
# builds this same list and fails on any duplicate title, so a fourth
# collision cannot ship the way these three did.
#
# When it fires, rename the HAND-WRITTEN SectionDef, not the AppSpec:
# gate 13uq pins every AppSpec title to its .desktop `Name=`, so renaming
# an app here would rename the app everywhere and fail that gate instead.
#
# The glyphs are merged into GLYPHS the same way, from the same place, so
# the sidebar cannot end up with a row that has no icon.
# ══════════════════════════════════════════════════════════════════════
NYXUS_APPS_CATEGORY = "NYXUS Apps"

#: Section-key prefix for the app sub-sections.
#:
#: ⚠ It is `nyxapp_` and NOT `app_` because `app_perms` — the App
#: Permissions page — already exists and starts with `app_`. Anything that
#: identifies an app sub-section by prefix (this module, gate 13uq) would
#: have swept App Permissions in with the nineteen and reported twenty
#: apps. Measured, not guessed: the first run of this code counted 20.
NYXAPP_PREFIX = "nyxapp_"

if APP_SPECS is not None:
    _app_sections = []
    for _a in APP_SPECS.APPS:
        GLYPHS.setdefault(NYXAPP_PREFIX + _a.key, _a.glyph)
        _app_sections.append(SectionDef(
            NYXAPP_PREFIX + _a.key,
            _a.title,
            _a.blurb,
            NYXAPP_PREFIX + _a.key,
            # Every app row must be findable by the app's own name, by
            # "app"/"apps", and by the words someone would actually type.
            f"{_a.title.lower()},app,apps,application,{_a.keywords}",
            1,
            NYXUS_APPS_CATEGORY,
        ))
    SECTIONS = SECTIONS + tuple(_app_sections)

SECTIONS_BY_KEY = {s.key: s for s in SECTIONS}

# The "Golden Rule" heading enforcement that used to live here is gone
# (WIP-136). It renamed a page's real groups to General / Appearance /
# Behavior to satisfy an internal structure audit, and when a page had no
# group left to rename it FABRICATED one whose description read "This
# section structure is required. Reload if content is missing" with a
# Reload row — pure scaffolding, and the owner photographed it shipping on
# the Bluetooth page. No gate ever read the headings; a page's honest
# structure is its own groups.


# ──────────────────────────────────────────────────────────────────────
# GALAXY stylesheet — libadwaita CSS overrides.
# Keep this small: we lean on Adw built-ins (preferences groups, action
# rows, switches, sliders) and only override colour + radius + glow.
# ──────────────────────────────────────────────────────────────────────
CSS = f"""
/* ── libadwaita named colours → NYXUS glass ─────────────────────────
   The .nyx-* classes only styled the sidebar + chrome; the actual
   settings CONTENT (Adw.PreferencesGroup cards, rows, switches, header
   bars, popovers, my show_output/show_editor windows) fell back to
   libadwaita's DEFAULT palette — grey cards, a blue accent — so the page
   did not match the rest of the desktop. Overriding libadwaita's named
   colours here re-skins every stock widget in one place. Accent tracks
   the live prism violet so a re-accent moves Settings with everything
   else. */
@define-color window_bg_color {NYX_BODY_DEEP};
@define-color window_fg_color {WHITE_OFF};
@define-color view_bg_color {NYX_BODY_DEEP};
@define-color view_fg_color {WHITE_OFF};
@define-color card_bg_color {NYX_BODY_DEEP};
@define-color card_fg_color {WHITE_OFF};
@define-color headerbar_bg_color transparent;
@define-color headerbar_fg_color {WHITE_OFF};
@define-color popover_bg_color {NYX_BODY_DEEP};
@define-color popover_fg_color {WHITE_OFF};
@define-color dialog_bg_color {NYX_BODY_DEEP};
@define-color sidebar_bg_color transparent;
@define-color accent_color {NEON_LIFT};
/* ⚠ WAS A LITERAL `#b7e6f2`, NOW RESOLVED — AND IT IS ALSO UNREACHABLE,
   WHICH IS WORTH RECORDING RATHER THAN QUIETLY "FIXING".
   `etc/skel/.config/gtk-4.0/gtk.css` declares `accent_color`,
   `accent_bg_color` and `accent_fg_color` at PRIORITY_USER (800) and this
   sheet is at 700, so the skel sheet's glacier wins for every stock
   libadwaita widget. That is the CORRECT outcome and it is left alone: a
   stock check mark or link should be the build's glacier like everywhere
   else, and this app's own teal belongs on the things that are ITS
   identity — the rail's selected spine, the switch, the slider — which is
   what CONTROL_CSS does at USER + 4.
   The line stays resolved rather than deleted so that an install without
   the skel sheet still gets a palette-derived accent instead of GNOME's
   default blue. */
@define-color accent_bg_color {SET_LIT};
@define-color accent_fg_color {WHITE_PURE};
@define-color destructive_color {DANGER_RED};
@define-color destructive_bg_color {DANGER_RED};
@define-color success_color {NEON_OK};

/* ── stock Adwaita content widgets → glass ──────────────────────────── */
/* SEAM · seams.idle. The AdwPreferencesGroup outline: it divides the group's
 * surface from the page, is not itself operable and reports no state. This
 * rule OVERRIDES libadwaita's own `.boxed-list` border, which is drawn from
 * @borders = seams.idle — so idle rather than structural is the rung that
 * puts this back where the theme layer already had it, and it is the exact
 * value the HOME dashboard's kit cards render (nyxus_settings_kit EDGE_IDLE).
 * Not `.card`: structural's role list covers cards, popovers and menus, and a
 * boxed list is a container of activatable rows, not a passive card. */
/* Was one flat {{NYX_BODY_DEEP}} fill; now the widget stack whole, and the
 * seam is the glacier[4] one widget_face emits (TRK-3371). padding stays 0 —
 * the rows own the group's inner geometry. */
.boxed-list, list.boxed-list {{{widget_face(radius=f"{RADIUS_CARD}px",
                                            padding="0")}
}}
list.boxed-list > row {{
    background-color: transparent;
    border-bottom: 1px solid {HAIRLINE_INK};
}}
/* ⚠ THE ROW, SWITCH, CHECK, RADIO AND FOCUS RULES MOVED OUT OF THIS SHEET
   — see CONTROL_CSS near install_css(). They are not deleted; they could
   not reach a pixel from here. This sheet installs at
   PRIORITY_APPLICATION + 100 = 700 and etc/skel/.config/gtk-4.0/gtk.css
   paints `switch`, `check`, `radio` and `*:selected` at PRIORITY_USER
   (800). IN GTK PRIORITY BEATS SPECIFICITY, so every one of them was
   read, honoured and silently overruled. Found by a concurrent seat
   reviewing this same pass; `scripts/audit.sh` item 22 fails two of them
   by name. */
headerbar {{
    background-color: transparent;
    box-shadow: none;
    /* WIP-520 — the widgets' weight. 840 px of full-strength rim is the
     * "bright pink horizontal rule under the title bar" he photographed.
     *
     * ⚠ SEAM · structural BY ROLE, but one of the TWO sites left on the retired
     * rose rung — the other is .nyx-sidebar-header below. Why it survives, what
     * it measures, and what the owner still has to rule on are all on the
     * NYX_RIM_SOFT constant itself; not repeated here, because a second copy of
     * a rule is how the rules drift. */
    border-bottom: 1px solid {NYX_RIM_SOFT};
}}
preferencesgroup > box > label.title,
.title-4, .heading {{ color: {WHITE_PURE}; }}
/* SEAM · seams.idle — the RESTING edge of a control, which is the case
 * seams.idle._role names in so many words: "a switch, check, radio, entry or
 * button that is doing nothing ... it says 'here is the boundary of a thing',
 * not 'this thing is in a state'". The STATE edge for an entry is the
 * :focus-within rule immediately below, and that one is solid and on the
 * ladder, so nothing here is a state indicator dropped below the 3:1 floor. */
entry, spinbutton, .entry {{
    background-color: {NYX_BODY_DEEP};
    border: 1px solid {NYX_SEAM_IDLE};
    color: {WHITE_OFF};
}}
/* STATE · already correct, left alone. {NEON} is the LIVE accent
 * (nyxus_palette.ACCENT_PRIMARY), #ae206c under the shipped galaxy preset =
 * `_tokens.edges.state.hover`, solid, 3.14:1 on the void — it clears the 3:1
 * UI floor. It sits on the hover rung rather than state.focus #0aa2d6, which
 * the ruling wants hue-DIFFERENT from hover; repointing it would hardcode a
 * fixed teal and break accent-following, so which of those two wins is an
 * owner decision, not a defect. Reported, not changed. */
entry:focus-within {{
    border-color: {NEON};
    box-shadow: 0 0 14px alpha({NEON}, 0.30);
}}
button.suggested-action {{ background-color: {NEON}; color: {WHITE_PURE}; }}
button.suggested-action:hover {{ box-shadow: 0 0 14px alpha({NEON}, 0.45); }}
/* `scrollbar slider` also moved to CONTROL_CSS, same cascade reason. */
textview, textview text {{
    background-color: {NYX_BODY_DEEP};
    color: {WHITE_OFF};
}}

/* ⚠ 2026-08-28, TRK-3275 — THE TWO-LAYER BODY IS **NOT** WRITTEN HERE, AND
 * THAT IS THE FIX, NOT AN OMISSION.
 *
 * The widget face was added to this rule and audit.sh item 22 rejected it:
 * this sheet loads at priority 700 and `gtk-4.0/gtk.css` declares `window`
 * at 800, and in GTK **priority beats specificity** -- so the declaration
 * would have been read, honoured and silently overruled. `NYX_BODY_DEEP`
 * below has always been in that position; it is the FALLBACK, and the skel
 * sheet is what actually paints this window. That sheet now carries the
 * widgets' two-layer face (swellGround over panelMid), so Settings gets the
 * material by inheriting it rather than by restating it at a losing
 * priority. Change it THERE. */
window, .nyx-bg {{
    background-color: {NYX_BODY_DEEP};
    color: {WHITE_OFF};
    font-family: '{FONT_UI}', 'Inter', sans-serif;
}}

/* ── Sidebar ──────────────────────────────────────────────────────── */
.nyx-sidebar {{
    background-color: transparent;
    /* ⚠ WIP-520 — NO BORDER HERE, deliberately. libadwaita already draws the
     * split-view divider from `--sidebar-border-color`, and this Box sits
     * INSIDE that pane, so a border here is a SECOND 1 px line one pixel away
     * from the first. Measured: two distinct runs at x=1008 and x=1009, which
     * is why the divider still read red-over-green +18 after both had been
     * damped — the rim was simply being drawn twice. One divider, owned by the
     * custom property in nyxus_chrome.py's :root block. */
    min-width: 280px;
}}
.nyx-sidebar-header {{
    padding: 14px 18px 10px;
    /* WIP-520 — the widgets' weight; 310 px, the full sidebar width. */
    border-bottom: 1px solid {NYX_RIM_SOFT};
}}
.nyx-sidebar-title {{
    font-family: '{FONT_DISPLAY}', '{FONT_UI}', sans-serif;
    font-size: 18px;
    font-weight: 600;
    letter-spacing: 0.4px;
    color: {WHITE_PURE};
    text-shadow: 0 0 16px alpha({NEON}, 0.65);
}}
.nyx-sidebar-rev {{
    font-family: '{FONT_MONO}', monospace;
    font-size: 11px;
    color: {GREY_TERTIARY};
    letter-spacing: 0.4px;
}}
/* SEAM · seams.idle — an entry at rest, same call as `entry` above. Its STATE
 * edge is .nyx-search:focus-within, solid {NEON}, immediately below. */
.nyx-search {{
    margin: 10px 14px;
    border-radius: {RADIUS_INPUT}px;
    background-color: {NYX_BODY_DEEP};
    border: 1px solid {NYX_SEAM_IDLE};
    color: {WHITE_OFF};
    padding: 6px 10px;
}}
.nyx-search:focus-within {{
    border-color: {NEON};
    box-shadow: 0 0 18px alpha({NEON}, 0.35);
}}
.nyx-section-row {{
    padding: 10px 14px;
    border-radius: {RADIUS_PILL}px;
    margin: 1px 8px;
    color: {GREY_LIGHT};
    transition: background-color 160ms ease, color 160ms ease;
}}
.nyx-section-row:hover {{
    background-color: {NYX_BODY_DEEP};
    color: {WHITE_OFF};
}}
.nyx-section-row.selected, .nyx-section-row:selected {{
    /* ⚠ NO `background-color` HERE, and removing it changed nothing on screen
     * (TRK-3372, gate 22). This module loads at PRIORITY_APPLICATION (700);
     * the skel sheet loads at PRIORITY_USER (800) and declares
     * `*:selected {{ background-color: #274b7a }}`. PRIORITY BEATS SPECIFICITY
     * in GTK's cascade, so the sheet has always won on every element this
     * selector matches and the `alpha(NEON, 0.14)` written here never reached
     * a pixel. It is the WIP-745 shape exactly: present in the file, not live.
     *
     * The gate excused it until today, on a heuristic that the file applies
     * `.menu` and the sheet declared that class as a neutralising override —
     * but a sidebar row does not wear `.menu`, so the excuse was never true
     * of THIS selector. It stopped applying when `.menu` took the material's
     * opaque floor, which is how the dead line surfaced.
     *
     * The value it wanted is also against a standing rule: THE RATION says
     * anything reporting STATE is "solid, opaque colour with no alpha", and
     * the sheet's #274b7a is that colour. The rail, the glow and the ink
     * below are this rule's own and still live. */
    /* finish 2026-09-08: the comment below had lost its opening token and
     * leaked into the sheet as "Expected an identifier" (<data>:235).
     * ⚠ THE SPINE IS NOW THIS APP'S OWN FAMILY, NOT THE DESKTOP MARK
     * (TRK-3927). `{{NEON}}` is the global prism accent — magenta under the
     * shipped preset — and it was carrying the SELECTED state of the
     * largest navigation rail in the build while `APP_ACCENTS` had assigned
     * Settings teal and nothing in the app ever asked for it. The
     * construction does not change: a 3 px inset spine is a LAYER on the
     * material, which is what the widgets do and what a fill is not.
     *
     * The 18 px outer glow went with it. A halo is not one of the widgets'
     * cues — sec.7.1 records that they draw NO shadow at all and that lift
     * is carried by the rim — and at 0.28 over a rail this is the "loud
     * detail" failure at selection scale. */
    /* ⚠ THE DECLARATIONS MOVED TO `CONTROL_CSS`. Everything the comment
     * above says is right, including that this sheet loses to the skel
     * sheet's `*:selected` at 800 — and then it left the rule here anyway,
     * where it still could not render. It is now declared once, at
     * USER + 4, where it wins. */
    color: {WHITE_PURE};
}}
.nyx-section-glyph {{
    font-family: 'Symbols Nerd Font', 'Symbols Nerd Font Mono', monospace;
    font-size: 14px;
    color: {GREY_LIGHT};
    min-width: 18px;
}}
.nyx-section-row.selected .nyx-section-glyph,
.nyx-section-row:selected .nyx-section-glyph {{
    color: {SET_LIT};
}}
.nyx-search-count {{
    font-size: 11px;
    color: {GREY_MID};
    padding: 2px 14px 6px;
}}
.nyx-home {{
  padding: 48px 32px 24px 32px;
}}
.nyx-home-hero {{
  font-size: 26px;
  font-weight: 800;
  color: {WHITE_OFF};
  margin-top: 18px;
}}
.nyx-home-sub {{
  font-size: 12px;
  color: {GREY_LIGHT};
  margin-top: 4px;
  margin-bottom: 26px;
}}
/* The legacy category tile (_build_home's Gtk.Button grid, still reachable
 * at line ~6360). Was a neon wash on nothing — a translucent tint with no
 * ground under it — plus a seams.idle border; now it wears widget_face()
 * whole, so it is the same object as a desktop widget (TRK-3371). Hover
 * keeps the neon wash, laid OVER the stack rather than replacing it. */
.nyx-home-tile {{{widget_face(radius="14px", padding="18px")}
  min-width: 190px;
  min-height: 128px;
  transition: all 160ms ease;
}}
.nyx-home-tile:hover {{
  background-image:
    linear-gradient(160deg, alpha({NEON}, 0.22), alpha({NEON}, 0.10)),
    linear-gradient(to bottom,
      {NYX_GROUND_TOP} 0%, {NYX_GROUND_MID} 50%, {NYX_GROUND_FOOT} 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  border-color: alpha({NEON}, 0.55);
}}
.nyx-home-name {{
  font-size: 15px;
  font-weight: 700;
  color: {WHITE_OFF};
}}
.nyx-home-count {{
  font-size: 11px;
  color: {GREY_TERTIARY};
}}
.nyx-home-btn {{
  font-size: 12px;
  font-weight: 700;
  color: {NEON};
  padding: 2px 6px;
  margin-bottom: 4px;
}}
.nyx-cat-header {{
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.18em;
    color: {GREY_TERTIARY};
    padding: 14px 22px 4px;
    text-transform: uppercase;
}}
/* ── Command palette overlay ──────────────────────────────────────── */
.nyx-palette-window {{
    background: rgba(8, 9, 12, 0.96);
}}
.nyx-palette-card {{
    background-color: {NYX_BODY_DEEP};
    border: 1px solid alpha({NEON}, 0.30);
    border-radius: {RADIUS_CARD}px;
    box-shadow: 0 24px 64px rgba(0,0,0,0.7),
                0 0 22px alpha({NEON}, 0.20);
    padding: 8px;
}}
.nyx-palette-entry {{
    background: transparent;
    border: none;
    color: {WHITE_PURE};
    font-size: 18px;
    padding: 12px 14px;
}}
.nyx-palette-row {{
    padding: 10px 14px;
    border-radius: {RADIUS_PILL}px;
    color: {GREY_LIGHT};
}}
.nyx-palette-row:hover,
.nyx-palette-row.selected,
.nyx-palette-row:selected {{
    /* No `background-color` — same reasoning as `.nyx-section-row:selected`
     * above, and the same nil effect on screen: the skel sheet's `*:selected`
     * at PRIORITY_USER has always outranked this module's 700. TRK-3372. */
    color: {WHITE_PURE};
}}
.nyx-palette-hint {{
    font-size: 10px;
    color: {GREY_TERTIARY};
    padding: 6px 14px 2px;
    letter-spacing: 0.10em;
    text-transform: uppercase;
}}

/* ── Content panel ────────────────────────────────────────────────── */
.nyx-content {{
    background-color: {NYX_BODY_DEEP};
}}
/* ⚠ THE SECOND MAGENTA LINE UNDER THE PAGE TITLE (2026-09-07 ruling).
 * This one is invisible today only because `.nyx-kit-underlined` -- which
 * every SectionPage adds -- paints its colour transparent from a HIGHER
 * priority sheet. That makes it a latent copy of exactly the object the
 * owner just ruled out: if the kit ever fails to import (the degraded
 * `_KIT` stub above is a supported state), this rule comes back as
 * `{NEON}` at 0.35 -- #ae206c under the shipped galaxy preset -- as a
 * 1px magenta line under the page title with a magenta shadow under that.
 * It takes the SEAM rung for the same reason the kit's rule took the
 * widgets' hairline, so the degraded path and the normal path agree.
 *
 * ⚠ `NYX_SEAM_STRUCTURAL`, NOT the imported `CARD_RULE`, and the swap is a
 * gate finding rather than a taste one. A divider under a page title is
 * `_tokens.edges.seams.structural` BY ROLE — teal at alpha, and teal is
 * this app's own accent family — so the right rung was already declared in
 * this file. It is also the only form check 8b can JUDGE: that check
 * resolves `NAME = "literal"` out of this module, so a border naming an
 * IMPORTED constant lands in its "never judged" list. `CARD_RULE` put it
 * there, which is the check-that-cannot-see shape one rung down: the value
 * was right and the gate could not tell. */
.nyx-page-header {{
    padding: 22px 28px 12px;
    border-bottom: 1px solid {NYX_SEAM_STRUCTURAL};
    box-shadow: none;
}}
.nyx-page-title {{
    font-family: '{FONT_DISPLAY}', '{FONT_UI}', sans-serif;
    font-size: 28px;
    font-weight: 600;
    letter-spacing: 0.3px;
    color: {WHITE_PURE};
    text-shadow: 0 0 18px alpha({NEON}, 0.55);
}}
.nyx-page-sub {{
    color: {GREY_MID};
    font-size: 13px;
    margin-top: 2px;
    letter-spacing: 0.2px;
}}

/* libadwaita primitive overrides */
preferencesgroup > box > label.heading {{
    color: {WHITE_OFF};
    font-weight: 600;
    letter-spacing: 0.3px;
}}
preferencesgroup > box > label.description {{
    color: {GREY_TERTIARY};
}}
/* SEAM · seams.idle. Every one of these five rows is activatable — an
 * AdwActionRow is a button, an AdwSwitchRow wraps a switch — so this is the
 * resting edge of an interactive control, seams.idle by its stated role. The
 * :hover rule below moves only the BACKGROUND, so no state indication is
 * riding on this border and demoting it costs no state legibility. */
row.action, row.entry, row.combo, row.switch, row.expander {{
    background-color: {NYX_BODY_DEEP};
    border: 1px solid {NYX_SEAM_IDLE};
    border-radius: {RADIUS_CARD}px;
    margin-bottom: 1px;
}}
row.action:hover, row.entry:hover, row.combo:hover,
row.switch:hover, row.expander:hover {{
    background-color: {NYX_BODY_DEEP};
}}
row label.title {{ color: {WHITE_OFF}; }}
row label.subtitle {{ color: {GREY_TERTIARY}; font-size: 12px; }}

/* SEAM · seams.idle — "a switch ... that is doing nothing", named verbatim in
 * seams.idle._role. The OFF state is not a state indication in the 1.4.11
 * sense: it is the absence of one, and what reports ON is the :checked rule
 * below, which fills solid {NEON} and moves the slider. */
switch {{ background-color: {NYX_BODY_DEEP};
         border: 1px solid {NYX_SEAM_IDLE}; }}
/* ⚠ `switch:checked` IS DECLARED IN `CONTROL_CSS`, NOT HERE. The skel
   sheet paints it at PRIORITY_USER and this sheet is at 700, so a copy
   here would be unreachable — and a second, unreachable copy of a rule is
   how two versions of it drift apart unnoticed. */
switch slider {{ background-color: {GREY_LIGHT}; }}
switch:checked slider {{ background-color: {NYX_BODY_DEEP}; }}

/* SEAM · seams.idle — "a button that is doing nothing", named verbatim in
 * seams.idle._role. A button is identified by its fill, its pill radius and
 * its label, not by its rim, so 1.32:1 here is the exemption working as
 * designed rather than a control losing its edge. */
button {{
    background-color: {NYX_BODY_DEEP};
    border: 1px solid {NYX_SEAM_IDLE};
    color: {WHITE_OFF};
    border-radius: {RADIUS_PILL}px;
    padding: 6px 14px;
    transition: background-color 160ms ease, border-color 160ms ease;
}}
/* STATE · hover. This was `border-color: {WHITE_OFF}` (#edf1ff, 18.14:1), and
 * it was the one site here that was wrong in BOTH directions at once:
 *
 *   - it is unambiguously STATE — the background does not move on hover, so
 *     this border is the ONLY thing that reports the pointer is over the
 *     button — and STATE must be a HUE-CODED solid stop, not a neutral;
 *   - #edf1ff is a near-white, which `_deleted_vocabulary` bans from every
 *     border-color declaration in the build: white at low alpha over a dark
 *     ground is a grey, and HORIZON §3.5 forbids neutral darks outright. It
 *     survived the 76-edge sweep for the same reason as the tile highlight
 *     above — that sweep did not cover this module.
 *
 * {NEON} is the ruling's `state.hover` under the shipped galaxy accent
 * (#ae206c, solid, 3.14:1 on the void — clears the 3:1 UI floor) and it is
 * what every other state in this file already uses, so hover now matches the
 * rest of the ladder instead of being the only achromatic state edge left. */
button:hover {{
    background-color: {NYX_BODY_DEEP};
    border-color: {NEON};
}}
button.suggested-action, button.nyx-primary {{
    background-color: {NEON};
    color: {NYX_BODY_DEEP};
    border-color: {NEON};
    font-weight: 600;
    box-shadow: 0 0 16px alpha({NEON}, 0.40);
}}
button.destructive-action, button.nyx-danger {{
    background-color: transparent;
    color: {DANGER_RED};
    border-color: {DANGER_RED};
}}
button.destructive-action:hover {{
    background-color: rgba(255,100,100,0.10);
}}

/* SEAM · seams.idle — the trough is the track a slider runs in: it bounds the
 * control at rest and carries no value. The VALUE is reported by `scale
 * highlight` (solid {NEON} fill) and the position by `scale slider`, both
 * below, so nothing readable is lost by taking the track down to a seam. */
scale trough {{ background-color: {NYX_BODY_DEEP};
                border: 1px solid {NYX_SEAM_IDLE}; }}
/* `scale highlight` is in CONTROL_CSS for the cascade reason above.
   `scale slider` is NOT — the skel sheet leaves the knob alone, so this
   rule does reach the screen from here and belongs with the rest of the
   app's own styling. */
scale slider {{ background-color: {WHITE_PURE};
                border: 1px solid rgba(79, 127, 166, 0.45); /* finish 2026-09-08 */
                box-shadow: none; }} /* finish 2026-09-08 */

/* ── Status pill ─────────────────────────────────────────────────── */
/* SEAM · seams.idle — .nyx-pill's BASE. The pill is a Gtk.Button and this is
 * its resting rim.
 *
 * ⚠ Its three variant borders below (.ok / .warn / .danger) are STATE and are
 * LEFT UNCHANGED DELIBERATELY — see the note on them. */
.nyx-pill {{
    background-color: {NYX_BODY_DEEP};
    border: 1px solid {NYX_SEAM_IDLE};
    border-radius: 999px;
    padding: 3px 10px;
    color: {GREY_LIGHT};
    font-family: '{FONT_MONO}', monospace;
    font-size: 11px;
}}
/* STATE · AMBIGUOUS — LEFT UNCHANGED, OWNER DECISION REQUIRED.
 *
 * These three report a SEMANTIC status, not an interaction state, and the edge
 * model has no ladder for that: `state` carries hover / active / focus /
 * disabled and nothing that means "healthy" or "needs attention". So there is
 * no token to assign without inventing a mapping, and inventing one is exactly
 * what this task was told not to do.
 *
 * What IS wrong and cannot be fixed mechanically: .ok is #edf1ff and .warn is
 * #c9d0e8, both near-white neutrals that `_deleted_vocabulary` bans from any
 * border-color. But its `_substitution` is a single blind operation — the
 * triplet becomes 10,162,214, alpha preserved — and applying it here would
 * make .ok and .warn THE SAME COLOUR and delete the distinction the classes
 * exist for. A mechanical fix is worse than the defect.
 *
 * The decision the owner has to make, with the numbers already measured on the
 * void: success #2cf597 is 14.23:1 and warning #9b621b is 4.05:1 — both clear
 * the 3:1 floor and both already ship as @define-color in gtk-4.0/gtk.css, so
 * ok -> success / warn -> warning is the obvious assignment and needs no new
 * hex. It is not taken here because a status ladder is a palette addition, and
 * theme/accent.json is held by another agent. .danger is already correct:
 * DANGER_RED #ff5c7a, 6.88:1, §8-reserved. */
.nyx-pill.ok      {{ color: {WHITE_PURE}; border-color: {WHITE_OFF}; }}
.nyx-pill.warn    {{ color: {GREY_LIGHT}; border-color: {GREY_MID}; }}
.nyx-pill.danger  {{ color: {DANGER_RED}; border-color: {DANGER_RED}; }}

/* ── Account avatar (Your Account) ───────────────────────────────── */
.nyx-avatar {{
    border-radius: 999px;
    border: 2px solid {NEON};
    background-color: {NYX_BODY_DEEP};
}}
.nyx-avatar-initial {{
    border-radius: 999px;
    border: 2px solid {NEON};
    background-color: {NYX_BODY_DEEP};
    color: {WHITE_OFF};
    font-family: '{FONT_DISPLAY}', '{FONT_UI}', sans-serif;
    font-size: 24px;
    font-weight: 700;
}}

/* ── Wallpaper grid (Appearance) ─────────────────────────────────── */
.nyx-wall-tile {{
    border: 2px solid transparent;
    border-radius: {RADIUS_CARD}px;
    padding: 0;
    background-color: {NYX_BODY_DEEP};
    transition: border-color 160ms ease, box-shadow 160ms ease;
}}
.nyx-wall-tile:hover {{
    border-color: {GREY_LIGHT};
}}
.nyx-wall-tile.selected {{
    border-color: {NEON};
    box-shadow: 0 0 18px alpha({NEON}, 0.45);
}}

/* ── Toast ───────────────────────────────────────────────────────── */
toast {{
    /* DEEP, not transparent. A toast is chrome that floats over content you do
     * not control, and shell/Toasts.qml:122 draws it at `body: 1` — the same
     * swellGround ladder. The headerbar and the sidebar above are transparent
     * because they sit ON this window's slab; a toast has nothing under it. */
    /* SEAM · seams.structural — the ONE structural call in this block. A toast
     * is floating chrome, which is the family structural._role names outright:
     * "panel, popover, tooltip, menu and card boundaries". It is also what the
     * theme layer already does one level down — gtk-4.0/gtk.css frames
     * `popover` at rgba(10,162,214,0.07), the same rung. The toast is
     * delimited by its opaque NYX_BODY_DEEP fill and its drop shadow, not by
     * its rim, and it is not operable, so the quietest rung is correct. */
    background-color: {NYX_BODY_DEEP};
    color: {WHITE_OFF};
    border: 1px solid {NYX_SEAM_STRUCTURAL};
    border-radius: {RADIUS_PILL}px;
}}

/* ── Grade-A chrome refinement ──────────────────────────────────────
   Sharper window controls for the new minimize/maximize/close buttons and
   a touch of motion so the whole surface reads as one piece. Additive only:
   no palette values are redefined here — the galaxy palette and the HORIZON
   look stay owned by the theme layer, this just polishes Settings' own
   chrome. */
windowcontrols button {{
    min-width: 22px;
    min-height: 22px;
    margin: 0 3px;
    padding: 0;
    border-radius: 999px;
    background-color: transparent;
    border: 1px solid transparent;
    color: {GREY_LIGHT};
    transition: background-color 140ms ease, color 140ms ease,
                border-color 140ms ease;
}}
windowcontrols button:hover {{
    background-color: alpha({WHITE_OFF}, 0.12);
    color: {WHITE_PURE};
}}
windowcontrols button.close:hover {{
    background-color: {DANGER_RED};
    border-color: {DANGER_RED};
    color: {WHITE_PURE};
}}
row.action, row.entry, row.combo, row.switch, row.expander {{
    transition: background-color 140ms ease, border-color 140ms ease;
}}
list.boxed-list > row:first-child {{
    border-top-left-radius: {RADIUS_CARD}px;
    border-top-right-radius: {RADIUS_CARD}px;
}}
list.boxed-list > row:last-child {{
    border-bottom-left-radius: {RADIUS_CARD}px;
    border-bottom-right-radius: {RADIUS_CARD}px;
    border-bottom: none;
}}
headerbar .title {{
    font-family: '{FONT_DISPLAY}', '{FONT_UI}', sans-serif;
    font-weight: 600;
    letter-spacing: 0.3px;
}}
"""


# ══ THE CONTROL SHEET, AND WHY IT IS A SECOND PROVIDER ═════════════════
#
# ⚠ EVERY RULE BELOW WAS ORIGINALLY WRITTEN IN `CSS` ABOVE AND COULD NOT
# REACH A PIXEL. `CSS` installs at PRIORITY_APPLICATION + 100 = 700.
# `etc/skel/.config/gtk-4.0/gtk.css` — the material sheet, which is part of
# the theme and not this app's to edit — paints `switch`, `switch:checked`,
# `check:checked`, `radio:checked`, `scrollbar slider`, `scale highlight`
# and `*:selected` at PRIORITY_USER (800). IN GTK, PRIORITY BEATS
# SPECIFICITY: a more specific rule at a lower priority loses outright. So
# the app's switch, check, radio, scrollbar and slider have been rendered
# by the skel sheet for as long as both files have existed, and anything
# written for them here was read, honoured and silently discarded.
#
# This is the WIP-783 / audit-item-22 shape and it is the single reason the
# owner's most-used app "does not follow the theme": not that the rules
# were wrong, but that they were unreachable. It was caught by a concurrent
# seat reviewing this pass rather than by looking at the file, because
# nothing about the file looks wrong.
#
# ⚠ THE LADDER, SO THE NEXT PERSON DOES NOT HAVE TO REDERIVE IT:
#     gtk-4.0/gtk.css   USER      (800)   the material
#     nyxus_chrome      USER              global chrome
#     nyxus_glass       USER + 1          the shared control vocabulary
#     nyxus_appkit      USER + 2          the depth panel
#     nyxus_settings_kit USER + 3         the .nyx-kit-* layer
#     THIS SHEET        USER + 4          this app's control states
#     nyxus_settings CSS  APPLICATION+100 (700) everything else
#
# It sits at the TOP on purpose and stays SMALL on purpose: it holds only
# the selectors the skel sheet also declares. Anything that does not
# collide belongs in `CSS`, where it is easier to find.
CONTROL_CSS = f"""
/* ── the row's three states, on the app's own family ────────────────
   ⚠ HOVER RAISES THE ALPHA OF ONE RUNG — it does not jump hue. That is the
   widgets' own construction: `WidgetChip` moves its seam from 0.45 to 0.85
   and changes nothing else. */
row.activatable:hover {{ background-color: rgba(237, 241, 255, 0.05); }} /* finish 2026-09-08 */
row:selected, row.activatable:active {{
    background-color: alpha({SET_LIT}, 0.13); /* finish 2026-09-08 */
}}

/* The live switch takes the meter's own treatment at switch scale: the
   fill, plus a pale catch-light along its head. That catch-light is the
   thing the vitals widget has on every bar and GTK had on nothing.
   A switch's ON state genuinely IS a fill — the same object as a lit meter
   capsule — which is why it is a solid here while a selected PILL is a
   wash. The distinction is what the control is, not how loud it is. */
switch:checked {{
    background-color: rgba(3, 7, 9, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border-color: {SET_FOCUS};
}}
switch:checked > slider {{ background-color: {WHITE_OFF}; }} /* finish 2026-09-08 */
/* Hover on a live switch brightens the rim and does not move the fill. */
switch:checked:hover {{ box-shadow: none; border-color: #7fe8ff; }} /* finish 2026-09-08 */
check:checked, radio:checked {{
    background-color: rgba(3, 7, 9, 0.50); /* finish 2026-09-08 */
    border-color: {SET_FOCUS};
    color: {SET_LIT}; /* finish 2026-09-08 */
}}

/* ⚠ A SCROLLBAR IS FURNITURE, NOT A STATE, and this one was a solid
   glacier bar at full strength — the brightest object on several pages,
   competing with the values beside it. On the seam ladder, climbing the
   SAME rung on hover. */
scrollbar slider {{ background-color: rgba(201, 208, 232, 0.28); }} /* finish 2026-09-08 */
scrollbar slider:hover {{ background-color: rgba(201, 208, 232, 0.45); }} /* finish 2026-09-08 */

/* A slider's filled track is a meter, so it gets the meter's catch-light
   for the same reason the switch does. */
scale highlight {{
    background-color: {SET_LIT};
    background-image: none; /* finish 2026-09-08 */
}}

/* ⚠ KEYBOARD FOCUS WAS INVISIBLE ON EVERY CONTROL IN THIS APP. libadwaita
   draws its ring in @accent_color, which this app had repointed at the rose
   lift — 3.04:1 as a hairline over the void. A ring on the focus rung,
   offset off the control so it cannot be read as the control's own seam. */
row:focus-visible, button:focus-visible, switch:focus-visible,
check:focus-visible, radio:focus-visible {{
    outline: 1px solid {SET_FOCUS}; /* finish 2026-09-08 */
    outline-offset: -1px; /* finish 2026-09-08 */
}}

/* The rail's selected row. The skel sheet declares `*:selected` at 800, so
   this is the other rule that has never reached a pixel from `CSS` — the
   comment on `.nyx-section-row.selected` there says so in as many words and
   then left the fix undone. A 3 px inset spine plus a low-alpha wash: a
   LAYER on the material, in this app's family, with no halo. */
.nyx-section-row.selected, .nyx-section-row:selected {{
    color: {WHITE_PURE};
    background-color: alpha({SET_LIT}, 0.10);
    box-shadow: inset 3px 0 0 0 {SET_LIT};
}}
"""
# The palette's own off-canon check, imported here rather than at the top
# because this is the only place in the file that needs it.
from nyxus_palette import assert_no_forbidden as _assert_no_forbidden  # noqa: E402
_assert_no_forbidden(CONTROL_CSS, "nyxus_settings.py CONTROL_CSS")


def install_css() -> None:
    provider = Gtk.CssProvider()
    provider.load_from_data(CSS.encode("utf-8"))
    display = Gdk.Display.get_default()
    if display is not None:
        Gtk.StyleContext.add_provider_for_display(
            display, provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 100,
        )
        # ⚠ AND THE CONTROL SHEET ABOVE THE MATERIAL SHEET. Without this
        # second registration the app's switches, checks, radios,
        # scrollbars, sliders, focus rings and rail selection are painted
        # by etc/skel/.config/gtk-4.0/gtk.css and nothing this file says
        # about them matters. See CONTROL_CSS for the priority ladder.
        control = Gtk.CssProvider()
        control.load_from_data(CONTROL_CSS.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(
            display, control,
            Gtk.STYLE_PROVIDER_PRIORITY_USER + 4,
        )
    # The layout kit's own sheet (WIP-651) — .nyx-kit-* scoped, at
    # USER+3 per the priority ladder (chrome USER, glass USER+1,
    # calendar USER+2), so a kit class means the same thing in every
    # window that uses it.
    _KIT.install_kit_css()


# ──────────────────────────────────────────────────────────────────────
# Shared helpers
# ──────────────────────────────────────────────────────────────────────
def status_pill(label: str, kind: str = "ok") -> Gtk.Label:
    """Tiny status capsule used in titles and rows.

    kind: ok | warn | danger, or "info" for a neutral capsule that states
    a fact without implying anything is right or wrong (e.g. "Standard
    user" — accurate, and not a problem).
    """
    lbl = Gtk.Label(label=label)
    lbl.add_css_class("nyx-pill")
    if kind in ("ok", "warn", "danger"):
        lbl.add_css_class(kind)
    lbl.set_halign(Gtk.Align.START)
    return lbl


# ──────────────────────────────────────────────────────────────────────
# Base section page — every section subclasses this.
# Adw.PreferencesPage gives us free vertical scroll + groups + responsive.
# ──────────────────────────────────────────────────────────────────────
class SectionPage(Adw.Bin):
    """Container = page header (title + subtitle) + content area.

    Settings Completeness Standard contract (rev 2026-05-14):
      Every subclass MUST set the three class-level attributes below.
      __init__ auto-appends a Keybinds + Reset + Advanced footer after
      build() returns so no page can ship without the required trio.
    """
    KEY: str = ""

    # Hyprland.conf bind tokens that belong to this feature.
    #   None  → show first 8 nyxus-related binds (good for global pages
    #           like Appearance/Keyboard).
    #   []    → show no binds; the "no keybinds" empty row will display
    #           (good for status-only pages like About).
    #   [...] → show binds whose raw command contains any of the tokens
    #           (substring, case-insensitive).
    STANDARD_KEYBIND_TOKENS: Optional[List[str]] = None

    # Pref-JSON namespace keys to wipe on Reset (e.g. ["power", "battery"]).
    #   []    → no prefs to wipe (Reset still appears for symmetry, runs
    #           extra_reset only).
    STANDARD_RESET_NS: List[str] = []

    # Power-user rows: list of (title, subtitle, button_label, callable).
    #   Empty list → an honest "No advanced options" row.
    STANDARD_ADVANCED: List[Tuple[str, str, str, Callable[[], None]]] = []

    def __init__(self, win: "SettingsWindow", section: SectionDef):
        super().__init__()
        self.win = win
        self.section = section
        self._refresh_source: Optional[int] = None
        # Tracked so rebuild() can tear them all down before calling
        # build() again. Adw.PreferencesPage doesn't expose a public
        # iterator over its added groups, so we keep our own list.
        self._tracked_groups: list[Adw.PreferencesGroup] = []

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.add_css_class("nyx-content")

        # Header
        header = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        header.add_css_class("nyx-page-header")

        title_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        title = Gtk.Label(label=section.title)
        title.add_css_class("nyx-page-title")
        title.set_halign(Gtk.Align.START)
        title_row.append(title)
        # Right-aligned status pill slot (subclasses can fill via header_pill)
        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        title_row.append(spacer)
        self.header_pill_slot = Gtk.Box(spacing=6)
        self.header_pill_slot.set_valign(Gtk.Align.CENTER)
        title_row.append(self.header_pill_slot)
        header.append(title_row)

        sub = Gtk.Label(label=section.subtitle)
        sub.add_css_class("nyx-page-sub")
        sub.set_halign(Gtk.Align.START)
        header.append(sub)
        # The thin rule under every page header — the kit's one
        # implementation; the old flat underline is suppressed by the
        # .nyx-kit-underlined override.
        # ⚠ IT IS NO LONGER A SWEEP (owner ruling 2026-09-07). WIP-651 put
        # the five SWEEP stops here as "the identity as a 2px line"; it is a
        # 1px CARD_RULE hairline now, the widgets' own separator. The class
        # and the constructor keep their names — see nyxus_settings_kit.
        header.add_css_class("nyx-kit-underlined")
        _rule = _KIT.SweepRule()
        _rule.set_margin_top(8)
        header.append(_rule)
        outer.append(header)

        # Content (scrolling)
        scroll = Gtk.ScrolledWindow()
        scroll.set_hexpand(True)
        scroll.set_vexpand(True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.content = Adw.PreferencesPage()
        self.content.set_vexpand(True)
        scroll.set_child(self.content)
        outer.append(scroll)

        self.set_child(outer)
        try:
            self.build()
            self._append_standard_footer()
        except Exception as e:
            log.exception("build %s: %s", section.key, e)
            err = Adw.PreferencesGroup(title="Error")
            row = Adw.ActionRow(title="Failed to build this section",
                                subtitle=str(e))
            err.add(row)
            self.content.add(err)

    def add_group(self, group: Adw.PreferencesGroup) -> None:
        self.content.add(group)
        self._tracked_groups.append(group)

    def rebuild(self) -> None:
        """Tear down every tracked group + pill, then re-run build().

        Used by pages that need to reflect a system mutation (e.g. a
        snapshot delete) without forcing the user to re-navigate.
        """
        for g in list(self._tracked_groups):
            try:
                self.content.remove(g)
            except Exception as e:
                log.warning("rebuild remove group: %s", e)
        self._tracked_groups.clear()
        self.clear_pills()
        try:
            self.build()
            self._append_standard_footer()
        except Exception as e:
            log.exception("rebuild %s: %s", self.section.key, e)
            err = Adw.PreferencesGroup(title="Error")
            err.add(Adw.ActionRow(
                title="Failed to rebuild this section",
                subtitle=str(e)))
            self.add_group(err)

    # ── Settings Completeness Standard footer ─────────────────────────
    def _append_standard_footer(self) -> None:
        """Append Keybinds + Reset + Advanced groups so every page
        meets the minimum Standard. Subclasses control content via
        class attributes (STANDARD_KEYBIND_TOKENS / STANDARD_RESET_NS
        / STANDARD_ADVANCED) and may override standard_extra_reset()
        for non-prefs cleanup."""
        try:
            self.add_group(make_keybinds_group(
                self, self.STANDARD_KEYBIND_TOKENS))
            self.add_group(make_reset_group(
                self,
                pref_namespaces=list(self.STANDARD_RESET_NS),
                extra_reset=self.standard_extra_reset))
            self.add_group(make_advanced_group(
                list(self.standard_advanced_rows()), page=self))
        except Exception as e:
            log.warning("standard footer for %s: %s", self.section.key, e)

    def _reload_self(self) -> None:
        self.rebuild()

    def _make_reload_row(self, subtitle: str) -> Adw.ActionRow:
        return action_row(
            "Reload this section",
            subtitle,
            "Reload",
            self._reload_self)

    def standard_extra_reset(self) -> None:
        """Override in pages that need to revert non-prefs state on
        reset (delete a generated config file, restore an /etc/foo.bak,
        etc.). Default is no-op so the prefs wipe alone takes effect."""
        return None

    def standard_advanced_rows(self) -> List[Tuple[str, str, str, Callable[[], None]]]:
        """Override OR set STANDARD_ADVANCED. Method form is useful
        when row construction needs page state (e.g. dynamic helper
        paths). Default returns the class attribute as-is."""
        return list(self.STANDARD_ADVANCED)

    def add_pill(self, pill: Gtk.Widget) -> None:
        self.header_pill_slot.append(pill)

    def clear_pills(self) -> None:
        child = self.header_pill_slot.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.header_pill_slot.remove(child)
            child = nxt

    def toast(self, msg: str) -> None:
        self.win.toast(msg)

    # WIP-655 (2026-08-15, BO): hoisted from AboutPage onto the chassis.
    # Four pages call self._jump_to from "Open <section>" buttons but the
    # method only ever existed on AboutPage — every other caller raised
    # AttributeError into GLib and the button looked simply dead. One
    # copy here; the per-page duplicates (AboutPage's original, the
    # UpdatesPage mirror BJ added mid-split) are removed. audit.sh item
    # 12 asserts this definition so the Updates→Backup link it greps for
    # actually resolves.
    def _jump_to(self, key: str) -> None:
        try:
            self.win._select_key(key)
        except Exception as e:
            self.toast(f"navigation failed: {e}")

    def schedule_refresh(self, interval_ms: int, fn: Callable[[], bool]) -> None:
        """Live data: re-poll while page is visible."""
        if self._refresh_source is not None:
            try:
                GLib.source_remove(self._refresh_source)
            except Exception:
                pass
        self._refresh_source = GLib.timeout_add(interval_ms, fn)

    def stop_refresh(self) -> None:
        if self._refresh_source is not None:
            try:
                GLib.source_remove(self._refresh_source)
            except Exception:
                pass
            self._refresh_source = None

    def build(self) -> None:
        """Subclasses override."""
        raise NotImplementedError


# ──────────────────────────────────────────────────────────────────────
# Shared row helpers — kv_row + label_row (live in module scope, used
# by every settings page).
# ──────────────────────────────────────────────────────────────────────
def kv_row(title: str, value: str, subtitle: str = "") -> Adw.ActionRow:
    row = Adw.ActionRow(title=title)
    if subtitle:
        row.set_subtitle(subtitle)
    val = Gtk.Label(label=value)
    val.add_css_class("nyx-kv-value")
    val.set_valign(Gtk.Align.CENTER)
    val.set_selectable(True)
    row.add_suffix(val)
    return row


def action_row(title: str, subtitle: str, button_label: str,
               on_click: Callable[[], None],
               css: str = "nyx-pill") -> Adw.ActionRow:
    row = Adw.ActionRow(title=title, subtitle=subtitle)
    btn = Gtk.Button(label=button_label)
    btn.add_css_class(css)
    btn.set_valign(Gtk.Align.CENTER)
    btn.connect("clicked", lambda _b: on_click())
    row.add_suffix(btn)
    row.set_activatable_widget(btn)
    return row


def empty_row(title: str, subtitle: str = "") -> Adw.ActionRow:
    row = Adw.ActionRow(title=title, subtitle=subtitle)
    row.add_css_class("nyx-empty-row")
    return row


def empty_group(title: str, subtitle: str = "") -> Adw.PreferencesGroup:
    """One-row empty-state PreferencesGroup for pages that early-return."""
    grp = Adw.PreferencesGroup(title=title, description=subtitle)
    grp.add(empty_row(title, subtitle))
    return grp


def debounced(scale: Gtk.Scale,
              on_settle: Callable[[float], None],
              delay_ms: int = 250) -> None:
    """Wire a Gtk.Scale so on_settle(value) fires once after the user
    stops dragging, not on every pixel. Prevents flooding hyprctl/IPC."""
    state = {"src": 0}

    def _changed(s):
        if state["src"]:
            try:
                GLib.source_remove(state["src"])
            except Exception:
                pass

        def _fire():
            state["src"] = 0
            try:
                on_settle(s.get_value())
            except Exception as e:
                # WIP-656/WIP-328 lesson: this except is the only witness
                # when a slider's commit handler is broken — the a11y
                # text-scale slider AttributeError'd here for a whole
                # split cycle and looked merely dead. Keep the warning,
                # and carry the traceback so the log names the frame.
                log.warning("debounced fire: %s", e, exc_info=True)
            return False

        state["src"] = GLib.timeout_add(delay_ms, _fire)

    scale.connect("value-changed", _changed)


# ──────────────────────────────────────────────────────────────────────
# Settings Completeness Standard helpers (rev 2026-05-14)
#
# Every SectionPage MUST end its build() with self._standard_footer(...)
# so every page ships with the full required-by-policy trio:
#
#   · Keybinds group   — surfaces hyprland.conf binds related to this
#                         feature (read-only, with edit shortcut)
#   · Reset group      — wipes the page's prefs namespace and re-runs
#                         build() so the page returns to factory state
#   · Advanced group   — page-supplied list of power-user actions
#                         (each item: (label, subtitle, button, fn))
#
# Pages that genuinely have no natural keybinds (e.g. About) pass
# keybind_filter=None and the keybinds group degrades to a single
# row pointing at the global Keyboard page.
# ──────────────────────────────────────────────────────────────────────
def make_keybinds_group(page: "SectionPage",
                        token_filter: Optional[List[str]] = None,
                        ) -> Adw.PreferencesGroup:
    """Return a keybinds group for `page`.

    `token_filter` is a list of substrings; any hyprland.conf bind whose
    raw command contains ANY token is shown. Pass [] to show NO binds
    (use for pure status pages); pass None to show ALL nyxus-relevant
    binds (default fallback).
    """
    grp = Adw.PreferencesGroup(
        title="Keybinds",
        description="Live-parsed from ~/.config/hypr/hyprland.conf. "
                    "Edit there to remap; reload Hyprland to apply.")
    binds = parse_hypr_binds()
    matched: list[tuple[str, str, str]] = []
    if binds:
        if token_filter is None:
            matched = binds[:8]  # show first 8 nyxus-related
        else:
            for label, chord, raw in binds:
                if not token_filter:
                    break
                if any(tok.lower() in raw.lower() for tok in token_filter):
                    matched.append((label, chord, raw))
    if matched:
        for label, chord, _raw in matched:
            grp.add(kv_row(label, chord))
    else:
        grp.add(action_row(
            "No feature-specific keybinds detected",
            "Manage global shortcuts in the Keyboard section",
            "Open Keyboard",
            lambda: page.win.navigate_to_section("keyboard")))
    grp.add(action_row(
        "Edit hyprland.conf",
        "Open the keybind configuration in your editor",
        "Open",
        lambda: fire_and_forget(
            f"xdg-open {Path.home() / '.config/hypr/hyprland.conf'}")))
    return grp


def make_reset_group(page: "SectionPage",
                     pref_namespaces: List[str],
                     extra_reset: Optional[Callable[[], None]] = None,
                     ) -> Adw.PreferencesGroup:
    """Return a reset-to-defaults group for `page`.

    Wipes every key in `pref_namespaces` from the persisted prefs JSON
    AND runs an optional `extra_reset` callable for non-prefs state
    (e.g. delete a generated config file, restore a base template).
    Then triggers page.rebuild() so the user sees the new state.
    """
    # A page "owns stored state" if it either persists a prefs namespace
    # or overrides standard_extra_reset() to undo non-prefs state. Pages
    # that own neither reflect live system state only, and a Reset button
    # there is a dead end — it used to toast "reset to defaults" having
    # popped nothing. Say so instead of lying.
    owns_extra = (type(page).standard_extra_reset
                  is not SectionPage.standard_extra_reset)
    owns_state = bool(pref_namespaces) or owns_extra

    if not owns_state:
        grp = Adw.PreferencesGroup(
            title="Reset",
            description="This section has no saved settings of its own — "
                        "every value on it is read live from the system, so "
                        "there is nothing to restore.")
        grp.add(empty_row(
            "Nothing stored for this section",
            "Change these settings back through the controls above, or "
            "use the underlying tool listed under Advanced"))
        return grp

    grp = Adw.PreferencesGroup(
        title="Reset",
        description="Restore this section to factory defaults. "
                    "Affects only this section's options.")

    def _do_reset() -> None:
        try:
            cur = load_prefs()
            cleared = [ns for ns in pref_namespaces if ns in cur]
            for ns in cleared:
                cur.pop(ns, None)
            if cleared:
                save_prefs(cur)
            ran_extra = False
            if extra_reset and owns_extra:
                try:
                    extra_reset()
                    ran_extra = True
                except Exception as e:
                    log.warning("reset extra: %s", e)
            if cleared:
                page.toast(f"reset: cleared {', '.join(cleared)}")
            elif ran_extra:
                page.toast("restored shipped defaults")
            else:
                page.toast("already at defaults — nothing stored")
            page.rebuild()
        except Exception as e:
            log.warning("reset failed: %s", e)
            page.toast(f"reset failed: {e}")

    stored_now = [ns for ns in pref_namespaces if ns in load_prefs()]
    if stored_now:
        sub = f"Clears saved settings: {', '.join(stored_now)}"
    elif owns_extra:
        sub = "Restores this section's shipped defaults"
    else:
        sub = "Nothing is stored yet — this section is already at defaults"
    grp.add(action_row(
        "Reset to defaults", sub, "Reset", _do_reset, css="nyx-pill-warn"))
    return grp


def make_advanced_group(rows: List[Tuple[str, str, str, Callable[[], None]]],
                        page: Optional["SectionPage"] = None,
                        title: str = "Advanced",
                        description: str = "Power-user operations",
                        ) -> Adw.PreferencesGroup:
    """Return an advanced group with caller-supplied action rows.

    Each row tuple: (title, subtitle, button_label, on_click).
    When `page` is provided and rows is empty, inject live fallback
    actions (reload + open settings store) instead of placeholders.
    """
    grp = Adw.PreferencesGroup(title=title, description=description)
    if not rows:
        if page is None:
            grp.add(kv_row("Settings store", str(CFG_FILE)))
            return grp
        grp.add(page._make_reload_row(
            "Refresh to load the latest settings"))
        grp.add(action_row(
            "Open settings store",
            str(CFG_FILE),
            "Open",
            lambda: fire_and_forget(f"xdg-open {CFG_FILE}")))
        return grp
    for r in rows:
        title_, sub, btn_lbl, fn = r
        grp.add(action_row(title_, sub, btn_lbl, fn))
    return grp


# Commands that genuinely need a terminal because they PROMPT or take over
# the screen. Everything else is a read-only dump and belongs in a native
# window (see show_output). Kept deliberately broad: a false positive costs
# a terminal window (today's behaviour), a false negative would route an
# interactive prompt into a read-only text view where it hangs unanswerable.
# NOTE the lookbehinds on `passwd`: it must be the COMMAND, not the file.
# `less /etc/passwd` and `getent passwd` are read-only and were being sent
# to a terminal purely because the word appeared in them.
_NEEDS_TTY = re.compile(
    r'(?<!/)(?<!getent )\bpasswd\b'
    r'|\b(chsh|visudo|gpasswd|useradd|userdel|usermod|nmtui|htop|btop'
    r'|top|ncdu|evtest|nano|vim|vi|ssh|sudo -e)\b'
    r'|read\s+_|-Syu\b|pacman -S\s|yay -S\s|paru -S\s')

# `… | less` is not interactivity, it is a pager — and a scrollable native
# window IS the pager. Strip it rather than spawning a terminal just to
# page text we are about to display anyway.
_PAGER_TAIL = re.compile(r'\s*\|\s*(less|more)(\s+-\S+)*\s*$')


# ── In-app navigation — no second window, ever ────────────────────────
# The owner's rule: clicking into a detail opens INSIDE the Settings window
# with a Back button, exactly like Windows/macOS — never a new top-level
# window. Every detail surface (command output, config editors, the
# password/shell forms, device testers) is pushed onto the content-side
# Adw.NavigationView via SettingsWindow.push_page(). _present_detail()
# routes there and returns a dismiss() that pops the page. It falls back to
# a standalone window only if no Settings window can be resolved — a
# defensive branch that in practice never runs, since the app always has
# exactly one SettingsWindow and registers it in _ACTIVE_SETTINGS_WINDOW.
_ACTIVE_SETTINGS_WINDOW = None


def _resolve_window(win):
    """Find the live SettingsWindow (the thing with push_page) from whatever
    a caller passed — the window itself, a SectionPage (`.win`), or the
    module-global fallback."""
    for cand in (win, getattr(win, "win", None), _ACTIVE_SETTINGS_WINDOW):
        if cand is not None and hasattr(cand, "push_page"):
            return cand
    return None


def _present_detail(win, title: str, content, *,
                    subtitle: str = "", header_end=None):
    """Show `content` as an in-app pushed page (Back button) and return a
    `dismiss` callable. Falls back to a standalone window only when no
    Settings window is reachable."""
    w = _resolve_window(win)
    if w is not None:
        w.push_page(title, content, subtitle=subtitle, header_end=header_end)
        return w.pop_page
    win_ = Adw.Window(title=title, modal=False)
    win_.set_default_size(860, 560)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    hb = Adw.HeaderBar()
    if subtitle:
        hb.set_title_widget(Adw.WindowTitle(title=title, subtitle=subtitle))
    for b in (header_end or []):
        hb.pack_end(b)
    box.append(hb)
    try:
        content.set_vexpand(True)
    except Exception:
        pass
    box.append(content)
    win_.set_content(box)
    win_.present()
    return win_.close


def open_terminal(cmd: str, win=None, *,
                  needs_tty: Optional[bool] = None,
                  title: str = "Output") -> bool:
    """Show the result of `cmd` INSIDE Settings — never in a terminal.

    ★ THE OWNER'S NO-TERMINAL RULE (absolute): a user must be able to do
    everything from a UI and must never be dropped into a shell. This
    function once spawned foot/alacritty for interactive commands; it no
    longer opens a terminal under any circumstance.

      · `${EDITOR:-x} <path>`  → the native editor page (show_editor)
      · everything else        → the native in-app output page (show_output)

    Commands that genuinely need to prompt the user (change a password,
    edit sudoers, install a package) are handled by a purpose-built native
    flow at their call site — show_password_change, show_editor,
    install_packages, update_system. The `needs_tty` parameter is kept for
    source compatibility but no longer causes a terminal to open, and the
    output runner closes stdin so a stray interactive command fails fast
    instead of hanging.
    """
    plain = _PAGER_TAIL.sub("", cmd)

    # `${EDITOR:-nano} <path>` gets a native editor page, not a modal nano.
    m = _EDITOR_CMD.match(plain)
    if m:
        show_editor(m.group("path"), win,
                    title=title if title != "Output" else "")
        return True

    show_output(title, plain, win)
    return True


def show_output(title: str, cmd, win=None, *,
                subtitle: str = "", privileged: bool = False,
                timeout: int = 60) -> None:
    """Run a read-only command and show its output as a NATIVE in-app page.

    ★ THE NO-TERMINAL RULE. Settings must never drop the user into a shell:
    every setting gets its own page, pushed inside the window with a Back
    button (never a second top-level window, never a spawned terminal).

    This is the drop-in for the READ-ONLY cases (status dumps, logs, file
    listings). It runs the command off the GTK main loop, bounded by
    `timeout`, and presents stdout+stderr in a scrollable monospace view
    with a Copy button. Nothing here is interactive by design: a command
    that needs to PROMPT the user (passwd, chsh, visudo) gets a purpose-built
    native flow instead — piping a prompt into a text view would hang with no
    way to answer it.
    """
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

    spinner = Gtk.Spinner()
    spinner.start()
    status = Gtk.Label(label="running…")
    status.add_css_class("dim-label")
    bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    bar.set_margin_top(8)
    bar.set_margin_start(12)
    bar.set_margin_end(12)
    bar.append(spinner)
    bar.append(status)
    content.append(bar)

    tv = Gtk.TextView()
    tv.set_editable(False)
    tv.set_monospace(True)
    tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
    tv.set_margin_top(8)
    tv.set_margin_bottom(8)
    tv.set_margin_start(12)
    tv.set_margin_end(12)
    sc = Gtk.ScrolledWindow()
    sc.set_vexpand(True)
    sc.set_child(tv)
    content.append(sc)

    # Copy lives in the page header; Back (auto) replaces the old Close.
    copy_btn = Gtk.Button(label="Copy")
    copy_btn.set_valign(Gtk.Align.CENTER)

    _present_detail(win, title, content,
                    subtitle=subtitle, header_end=[copy_btn])

    argv = cmd if isinstance(cmd, list) else ["sh", "-c", cmd]
    if privileged:
        argv = ["/usr/bin/pkexec", *argv] if isinstance(cmd, list) else \
               ["/usr/bin/pkexec", "/usr/bin/sh", "-c", cmd]

    def _done(res: Tuple[int, str, str]) -> None:
        rc, out, err = res
        spinner.stop()
        spinner.set_visible(False)
        text = (out or "")
        if err:
            text += ("\n" if text else "") + err
        if not text.strip():
            text = "(no output)"
        tv.get_buffer().set_text(text)
        if rc == 0:
            status.set_text("done")
        elif rc == 124:
            status.set_text(f"timed out after {timeout}s")
        elif rc == 126:
            status.set_text("cancelled — administrator approval not given")
        else:
            status.set_text(f"exited with status {rc}")
        copy_btn.connect(
            "clicked",
            lambda *_: copy_btn.get_clipboard().set(text))

    sh_async(argv, _done, timeout=timeout)


# `${EDITOR:-nano} /some/path` — the single most common terminal escape in
# this app (13 sites). Opening a modal nano in a spawned terminal is the
# opposite of "its own little settings page", so these get a real editor.
_EDITOR_CMD = re.compile(
    r'^\s*(?P<sudo>sudo\s+)?\$\{?EDITOR:-[a-z]+\}?\s+(?P<path>[^\s;&|]+)')


def show_editor(path: str, win=None, *, title: str = "",
                validate_sudoers: bool = False) -> None:
    """Edit a config file in a NATIVE page instead of spawning nano.

    Saving a root-owned file goes through `pkexec install`, which raises the
    normal graphical authentication prompt — no terminal, and no need for a
    bespoke polkit policy since pkexec's default rule already covers
    running a program as admin after authentication.

    The file is written via a temp file + install(1) rather than a shell
    redirect so a failed write cannot truncate the original.
    """
    p = Path(os.path.expanduser(os.path.expandvars(path)))
    title = title or p.name

    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

    status = Gtk.Label(label="")
    status.add_css_class("dim-label")
    status.set_halign(Gtk.Align.START)
    status.set_margin_start(12)
    status.set_margin_top(6)
    content.append(status)

    tv = Gtk.TextView()
    tv.set_monospace(True)
    tv.set_margin_top(8)
    tv.set_margin_bottom(8)
    tv.set_margin_start(12)
    tv.set_margin_end(12)
    sc = Gtk.ScrolledWindow()
    sc.set_vexpand(True)
    sc.set_child(tv)
    content.append(sc)

    # Load. An unreadable file is read back through pkexec rather than
    # showing an empty buffer that would overwrite it on save.
    try:
        tv.get_buffer().set_text(p.read_text())
        loaded = True
    except PermissionError:
        rc, out, _ = sh(["/usr/bin/pkexec", "/usr/bin/cat", str(p)], timeout=45)
        loaded = rc == 0
        tv.get_buffer().set_text(out if loaded else "")
        if not loaded:
            status.set_text("could not read this file")
            tv.set_editable(False)
    except FileNotFoundError:
        tv.get_buffer().set_text("")
        status.set_text("new file — it does not exist yet")
        loaded = True
    except Exception as e:
        tv.get_buffer().set_text("")
        status.set_text(f"could not read: {e}")
        tv.set_editable(False)
        loaded = False

    def _save(*_a) -> None:
        buf = tv.get_buffer()
        text = buf.get_text(buf.get_start_iter(), buf.get_end_iter(), False)
        try:
            if os.access(p, os.W_OK) or (
                    not p.exists() and os.access(p.parent, os.W_OK)):
                p.write_text(text)
                status.set_text("saved")
                if win is not None and hasattr(win, "toast"):
                    win.toast(f"{title} saved")
                return
        except Exception as e:
            status.set_text(f"save failed: {e}")
            return
        # Root-owned file (S-5): the new text goes to a root-side script on STDIN. No user-owned
        # staging file exists, so nothing can swap the content between the prompt and the
        # install. The root side stages it in a root-made temp file in the target's own folder,
        # checks it (visudo for sudoers) and renames it into place, keeping the old owner/mode
        # (sudoers files become 0440, which sudo prefers).
        kind = "sudoers" if (validate_sudoers or "/sudoers" in str(p)) else "file"
        if kind == "sudoers":
            # early, friendly check in this process (reads stdin, writes nothing)
            try:
                vc = subprocess.run(["/usr/bin/visudo", "-cf", "-"], input=text, text=True,
                                    capture_output=True, timeout=10)
            except Exception as e:
                status.set_text(f"could not check sudoers syntax: {e}")
                return
            if vc.returncode != 0:
                msg = (vc.stdout + vc.stderr).strip().splitlines()
                status.set_text("not saved — syntax error: " + (msg[0][:100] if msg else "invalid"))
                return

        ROOT_WRITE = (
            'set -e; f="$1"; kind="$2"; d=$(dirname -- "$f"); '
            't=$(mktemp -- "$d/.nyxus-edit.XXXXXX"); trap \'rm -f -- "$t"\' EXIT; '
            'cat > "$t"; '
            'if [ "$kind" = sudoers ]; then /usr/bin/visudo -cf "$t" >&2 || exit 3; fi; '
            'if [ -e "$f" ]; then chmod --reference="$f" -- "$t"; chown --reference="$f" -- "$t"; '
            'else chmod 0644 -- "$t"; chown root:root -- "$t"; fi; '
            '[ "$kind" = sudoers ] && chmod 0440 -- "$t" && chown root:root -- "$t"; '
            'mv -f -- "$t" "$f"')

        def _worker() -> None:
            try:
                r = subprocess.run(
                    ["/usr/bin/pkexec", "/usr/bin/sh", "-c", ROOT_WRITE, "sh", str(p), kind],
                    input=text, text=True, capture_output=True, timeout=60)
                res = (r.returncode, r.stdout, r.stderr)
            except Exception as e:
                res = (1, "", str(e))
            GLib.idle_add(_done, res)

        def _done(res: Tuple[int, str, str]) -> bool:
            rc, _o, err = res
            if rc == 0:
                status.set_text("saved (as administrator)")
                if win is not None and hasattr(win, "toast"):
                    win.toast(f"{title} saved")
            elif rc == 126:
                status.set_text("cancelled — administrator approval not given")
            elif rc == 3:
                status.set_text("not saved — sudoers syntax error")
            else:
                detail = (err or "").strip().splitlines()
                status.set_text(detail[-1][:120] if detail else f"save failed (rc={rc})")
            return False

        status.set_text("saving…")
        import threading
        threading.Thread(target=_worker, daemon=True).start()

    save_btn = Gtk.Button(label="Save")
    save_btn.add_css_class("suggested-action")
    save_btn.set_valign(Gtk.Align.CENTER)
    save_btn.connect("clicked", _save)
    save_btn.set_sensitive(loaded)

    _present_detail(win, f"Edit {title}", content,
                    subtitle=str(p), header_end=[save_btn])


# ── package install / update — no terminal ────────────────────────────
# Installing software used to open `sudo pacman -S <pkg>` in a terminal.
# The owner's rule is that a user never needs a terminal, so these run the
# nyxus-pkg-helper under pkexec and show the result in the native output
# window. The helper only knows `install <validated-names>` and `update`.
PKG_HELPER = str(LIBEXEC / "nyxus-pkg-helper")


def install_packages(win, title: str, *pkgs: str) -> None:
    show_output(
        f"Install {title}", [PKG_HELPER, "install", *pkgs], win,
        subtitle="Installing… you'll be asked for your password once",
        privileged=True, timeout=900)


def update_system(win) -> None:
    show_output(
        "System update", [PKG_HELPER, "update"], win,
        subtitle="Full upgrade… you'll be asked for your password once",
        privileged=True, timeout=1800)


def show_password_change(win) -> None:
    """Change the current user's password in a native dialog — no terminal.

    Feeds current/new/new to passwd(1) over stdin exactly as a terminal
    would, so the values only ever reach passwd, and changing one's OWN
    password needs no root. A separate concern from admin-resetting another
    user's password (that stays with the account helper under pkexec).
    """
    import threading
    dismiss = None
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
    for m in (16, ):
        inner.set_margin_top(m); inner.set_margin_bottom(m)
        inner.set_margin_start(m + 4); inner.set_margin_end(m + 4)
    content.append(inner)

    def _field(label):
        lbl = Gtk.Label(label=label, xalign=0)
        lbl.add_css_class("dim-label")
        ent = Gtk.PasswordEntry(show_peek_icon=True)
        ent.set_hexpand(True)
        inner.append(lbl)
        inner.append(ent)
        return ent

    e_old = _field("Current password")
    e_new = _field("New password")
    e_conf = _field("Confirm new password")

    status = Gtk.Label(xalign=0)
    status.add_css_class("dim-label")
    status.set_wrap(True)
    inner.append(status)

    change = Gtk.Button(label="Change password")
    change.add_css_class("suggested-action")
    cancel = Gtk.Button(label="Cancel")
    cancel.connect("clicked", lambda *_: (dismiss() if dismiss else None))
    foot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    foot.set_halign(Gtk.Align.END)
    foot.append(cancel)
    foot.append(change)
    inner.append(foot)

    def _done(ok, detail):
        status.set_text(("✓ " if ok else "") + detail)
        change.set_sensitive(True)
        if ok:
            if win is not None and hasattr(win, "toast"):
                win.toast("Password changed")
            GLib.timeout_add_seconds(
                2, lambda: ((dismiss() if dismiss else None), False)[1])
        return False

    def _apply(*_a):
        old, new, conf = e_old.get_text(), e_new.get_text(), e_conf.get_text()
        if not new:
            status.set_text("Enter a new password."); return
        if new != conf:
            status.set_text("The new passwords don't match."); return
        status.set_text("Changing…"); change.set_sensitive(False)

        def _worker():
            try:
                p = subprocess.run(
                    ["passwd"], input=f"{old}\n{new}\n{new}\n",
                    capture_output=True, text=True, timeout=25)
                out = (p.stdout + p.stderr).strip().splitlines()
                ok = p.returncode == 0
                detail = (out[-1][:140] if out
                          else ("Password changed." if ok else "passwd failed."))
            except Exception as e:  # noqa: BLE001
                ok, detail = False, str(e)
            GLib.idle_add(_done, ok, detail)

        threading.Thread(target=_worker, daemon=True).start()

    change.connect("clicked", _apply)
    e_conf.connect("activate", _apply)
    dismiss = _present_detail(win, "Change password", content)


def show_set_user_password(win, user: str) -> None:
    """Admin-set ANOTHER account's password natively (pkexec chpasswd) — no
    `passwd` terminal. No current password is needed: an administrator is
    authorising through the pkexec prompt, not the account's old secret."""
    import threading
    dismiss = None
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
    inner.set_margin_top(16); inner.set_margin_bottom(16)
    inner.set_margin_start(20); inner.set_margin_end(20)
    content.append(inner)

    intro = Gtk.Label(
        label=f"Set a new password for “{user}”. You'll be asked for an "
              "administrator password to authorise it.", xalign=0)
    intro.set_wrap(True)
    intro.add_css_class("dim-label")
    inner.append(intro)

    def _field(label):
        lbl = Gtk.Label(label=label, xalign=0)
        lbl.add_css_class("dim-label")
        ent = Gtk.PasswordEntry(show_peek_icon=True)
        ent.set_hexpand(True)
        inner.append(lbl); inner.append(ent)
        return ent

    e_new = _field("New password")
    e_conf = _field("Confirm new password")

    status = Gtk.Label(xalign=0)
    status.add_css_class("dim-label")
    status.set_wrap(True)
    inner.append(status)

    apply = Gtk.Button(label="Set password")
    apply.add_css_class("suggested-action")
    cancel = Gtk.Button(label="Cancel")
    cancel.connect("clicked", lambda *_: (dismiss() if dismiss else None))
    foot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    foot.set_halign(Gtk.Align.END)
    foot.append(cancel); foot.append(apply)
    inner.append(foot)

    def _done(ok, detail):
        status.set_text(("✓ " if ok else "") + detail)
        apply.set_sensitive(True)
        if ok:
            if win is not None and hasattr(win, "toast"):
                win.toast(f"Password set for {user}")
            GLib.timeout_add_seconds(
                2, lambda: ((dismiss() if dismiss else None), False)[1])
        return False

    def _apply(*_a):
        new, conf = e_new.get_text(), e_conf.get_text()
        if not new:
            status.set_text("Enter a new password."); return
        if new != conf:
            status.set_text("The passwords don't match."); return
        status.set_text("Setting…"); apply.set_sensitive(False)

        def _worker():
            try:
                p = subprocess.run(
                    ["/usr/bin/pkexec", "/usr/bin/chpasswd"], input=f"{user}:{new}\n",
                    capture_output=True, text=True, timeout=30)
                out = (p.stdout + p.stderr).strip().splitlines()
                ok = p.returncode == 0
                if p.returncode == 126:
                    detail = "Cancelled — administrator approval not given."
                else:
                    detail = (out[-1][:140] if out else
                              ("Password set." if ok else "chpasswd failed."))
            except Exception as e:  # noqa: BLE001
                ok, detail = False, str(e)
            GLib.idle_add(_done, ok, detail)

        threading.Thread(target=_worker, daemon=True).start()

    apply.connect("clicked", _apply)
    e_conf.connect("activate", _apply)
    dismiss = _present_detail(win, f"Set password — {user}", content)


def show_shell_change(win) -> None:
    """Change the current user's login shell natively via the account helper
    (pkexec), picking from /etc/shells — no chsh terminal prompt."""
    import getpass
    import pwd
    user = getpass.getuser()
    try:
        current = pwd.getpwnam(user).pw_shell
    except Exception:
        current = ""
    shells = []
    try:
        for line in Path("/etc/shells").read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#") and Path(line).exists():
                shells.append(line)
    except Exception:
        shells = ["/bin/bash", "/bin/sh"]
    shells = sorted(set(shells))

    dismiss = None
    content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    grp = Adw.PreferencesGroup(title=f"Login shell for {user}")
    grp.set_margin_top(14); grp.set_margin_start(14); grp.set_margin_end(14)
    content.append(grp)
    row = Adw.ComboRow(title="Shell", subtitle=current or "current")
    mdl = Gtk.StringList()
    for s in shells:
        mdl.append(s)
    row.set_model(mdl)
    if current in shells:
        row.set_selected(shells.index(current))
    grp.add(row)
    status = Gtk.Label(xalign=0)
    status.add_css_class("dim-label")
    status.set_margin_start(18)
    content.append(status)

    apply = Gtk.Button(label="Apply")
    apply.add_css_class("suggested-action")
    cancel = Gtk.Button(label="Cancel")
    cancel.connect("clicked", lambda *_: (dismiss() if dismiss else None))
    foot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    foot.set_halign(Gtk.Align.END)
    foot.set_margin_end(14); foot.set_margin_bottom(14)
    foot.append(cancel); foot.append(apply)
    content.append(foot)

    def _apply(*_a):
        shell = shells[row.get_selected()]
        status.set_text("Applying…"); apply.set_sensitive(False)

        def _cb(ok, msg):
            status.set_text(("✓ shell changed" if ok else msg))
            apply.set_sensitive(True)
            if ok and win is not None and hasattr(win, "toast"):
                win.toast("Login shell changed")
        run_privileged("nyxus-account-helper", ["set-shell", user, shell], _cb)

    apply.connect("clicked", _apply)
    dismiss = _present_detail(win, "Change login shell", content)


# ──────────────────────────────────────────────────────────────────────


# ──────────────────────────────────────────────────────────────────────


# ──────────────────────────────────────────────────────────────────────
# YOUR ACCOUNT — the "this is me" page (Windows 11 ▸ Accounts ▸ Your info)
#
# Deliberately separate from Users. Users is ADMINISTRATION (create,
# delete, promote other people). This is IDENTITY: my picture, my name,
# am I an administrator, how do I sign in. That split is what Windows and
# macOS both do, and it is why the owner could not find "change my
# picture" — it was buried in a multi-user admin page.
#
# Reads never need privilege (getent/id/loginctl). Writes go through
# nyxus-account-helper under pkexec and degrade to a clear explanation
# when polkit cannot service them — they never sit on a hidden prompt.
# ──────────────────────────────────────────────────────────────────────
AS_ICON_DIR = Path("/var/lib/AccountsService/icons")


# ──────────────────────────────────────────────────────────────────────
# Helper: clear all rows from a PreferencesGroup. libadwaita 1.4+
# provides .remove(); we keep our own list for portability.
# ──────────────────────────────────────────────────────────────────────
def _clear_group(grp: Adw.PreferencesGroup) -> None:
    if not hasattr(grp, "_nyx_rows"):
        grp._nyx_rows = []
    # Capture children added via .add() — track on the next .add() call
    # by replacing it once. Idempotent.
    if not hasattr(grp, "_nyx_patched"):
        original_add = grp.add
        def tracked_add(child):
            grp._nyx_rows.append(child)
            return original_add(child)
        grp.add = tracked_add  # type: ignore[assignment]
        grp._nyx_patched = True
    for child in list(grp._nyx_rows):
        try:
            grp.remove(child)
        except Exception:
            pass
    grp._nyx_rows = []


# ──────────────────────────────────────────────────────────────────────
# Tier-1: APPEARANCE
# ──────────────────────────────────────────────────────────────────────
# GALAXY accent chips (prism family). Default = prism primary.
# Theme Packs is prism-only; this picker is for per-surface accent hex
# propagation and must stay inside the locked canon.
#
# ⚠ AND THIS PICKER WAS SEVEN MORE RETYPED HEXES, WHICH IS THE WORST PLACE
# IN THE APP TO HAVE THEM. It is the control that SETS the desktop accent:
# the whole build reads accent.json, and the list of values this offers was
# a private transcription of it. So the one screen whose entire job is
# "choose a theme colour" was offering colours the theme did not know it
# had, and would have gone on offering a retired one for as long as nobody
# compared the two files by eye. Resolved, in the same order, same values.
ACCENT_PRESETS: List[Tuple[str, str]] = [
    ("Violet (prism)", ACCENT_SECONDARY),
    ("Magenta",        ACCENT_PRIMARY),
    ("Cyan",           CYAN_FIXED),
    ("Green",          ACCENT_OK),
    ("Orange",         ACCENT_WARN),
    ("Orchid",         ORCHID),
    ("Text",           WHITE_OFF),
]
DEFAULT_ACCENT = ACCENT_SECONDARY

# Files we own for accent propagation. Each is a small idempotent fragment
# included by the parent config (so we never mangle hand-written files).
ACCENT_FRAG_DIR = HOME / ".config" / "nyxus" / "accent"
GTK3_FRAG  = HOME / ".config" / "gtk-3.0" / "nyxus-accent.css"
GTK4_FRAG  = HOME / ".config" / "gtk-4.0" / "nyxus-accent.css"
ROFI_FRAG  = HOME / ".config" / "rofi" / "nyxus-accent.rasi"
DUNST_FRAG = HOME / ".config" / "dunst" / "nyxus-accent.conf"   # informative
HYPRLOCK_ACCENT = HOME / ".config" / "hypr" / "hyprlock-accent.conf"
SDDM_THEME_USER = Path("/usr/share/sddm/themes/nyxus/theme.conf.user")


# Accent swatches are painted by one display-level provider registered
# ABOVE the app stylesheet. Registering per-widget at PRIORITY_APPLICATION
# is what made every swatch render blank: install_css() sits at
# PRIORITY_APPLICATION+100 and its generic `button {…}` rule wins, because
# GTK4 orders by provider priority before selector specificity.
_ACCENT_CHIP_PRIORITY = Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 200
_accent_chip_provider: Optional[Gtk.CssProvider] = None
_accent_chip_seen: set = set()


def _accent_chip_class(hex_val: str) -> str:
    """Return a CSS class that paints a swatch `hex_val`, registering the
    rule on the display the first time each colour is requested."""
    global _accent_chip_provider
    cls = "nyx-swatch-" + re.sub(r"[^0-9a-f]", "", hex_val.lower())
    if cls in _accent_chip_seen:
        return cls
    _accent_chip_seen.add(cls)
    rules = "".join(
        f"button.{c} {{ background:#{c[len('nyx-swatch-'):]}; "
        f"background-image:none; border:1px solid rgba(255,255,255,0.18); "
        f"border-radius:10px; min-width:60px; min-height:44px; }}"
        f"button.{c}.selected {{ border:2px solid #ffffff; }}"
        for c in sorted(_accent_chip_seen))
    display = Gdk.Display.get_default()
    if display is None:
        return cls
    try:
        if _accent_chip_provider is not None:
            Gtk.StyleContext.remove_provider_for_display(
                display, _accent_chip_provider)
        _accent_chip_provider = Gtk.CssProvider()
        _accent_chip_provider.load_from_data(rules.encode())
        Gtk.StyleContext.add_provider_for_display(
            display, _accent_chip_provider, _ACCENT_CHIP_PRIORITY)
    except Exception as e:
        log.warning("accent swatch css: %s", e)
    return cls


def _hex_to_rgb(hex_str: str) -> Tuple[int, int, int]:
    s = hex_str.lstrip("#")
    if len(s) == 3:
        s = "".join(c * 2 for c in s)
    if len(s) != 6:
        return (237, 241, 255)
    try:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    except ValueError:
        return (237, 241, 255)


def _atomic_write(path: Path, text: str) -> bool:
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(path.suffix + ".nyxtmp")
        tmp.write_text(text)
        tmp.replace(path)
        return True
    except Exception as e:
        log.warning("accent write %s failed: %s", path, e)
        return False


class AppearancePage(SectionPage):
    """Single source of truth for accent + theme. All fully wired:
      · accent picker → GTK3/4 frag, EWW scss, rofi rasi, hyprlock accent,
        dunst frame_color, SDDM theme.conf.user (pkexec)
      · color scheme  → gsettings org.gnome.desktop.interface color-scheme
      · cursor theme  → ~/.icons/default + gsettings + GTK_CURSOR_THEME
      · icon theme    → gsettings icon-theme
      · fonts         → gsettings font-name + monospace-font-name
      · wallpaper     → swaybg (existing) + rotation timer
      · text scale    → font_scale pref + GTK_DPI hint
      · motion        → hyprctl keyword animations:enabled
      · living paint  → swirl_* prefs; the Quickshell shell watches
                        settings.json (shell/Prefs.qml) and applies live —
                        saving IS the apply, no restart, no IPC
    """
    KEY = "appearance"

    # ── Build ─────────────────────────────────────────────────────────
    # WIP-651: every group on this page is a kit group, every grid of
    # pickable things a kit CardGrid of NamedCards. This page is the
    # ANCHOR conversion — the pattern the section agents copy exactly.
    def build(self) -> None:
        prefs = self.win.prefs

        # Theme variant — locked
        g_theme = _KIT.KitGroup(title="Theme")
        v_row = Adw.ActionRow(
            title="Variant",
            subtitle="Nyxus Suxyn — locked by NYXUS design contract")
        v_row.add_suffix(status_pill("Nyxus Suxyn (ice)", "ok"))
        g_theme.add(v_row)
        self.add_group(g_theme)

        # Accent picker
        self.accent_grp = _KIT.KitGroup(
            title="Accent",
            note="Single source of truth — propagates to GTK, "

                 "rofi, hyprlock, dunst, SDDM")
        self.add_group(self.accent_grp)

        # Color scheme
        self.scheme_grp = _KIT.KitGroup(
            title="Color scheme",
            note="Affects GTK4/libadwaita apps that respect the "
                 "system color-scheme setting")
        self.add_group(self.scheme_grp)

        # Cursor theme
        self.cursor_grp = _KIT.KitGroup(
            title="Cursor theme",
            note="Reads /usr/share/icons and ~/.icons")
        self.add_group(self.cursor_grp)

        # Icon theme
        self.icon_grp = _KIT.KitGroup(
            title="Icon theme",
            note="Reads /usr/share/icons and ~/.icons")
        self.add_group(self.icon_grp)

        # Fonts
        self.font_grp = _KIT.KitGroup(
            title="Fonts",
            note="System UI font and monospace font for terminals")
        self.add_group(self.font_grp)

        # Wallpaper grid (kept from previous + rotation switch)
        self.wall_grp = _KIT.KitGroup(
            title="Wallpaper",
            note="Click a wallpaper to apply it system-wide via swaybg")
        self.add_group(self.wall_grp)

        # Living paint — the reactive swirl inside the taskbar / Start menu
        self.swirl_grp = _KIT.KitGroup(
            title="Living paint",
            note="Liquid paint that swirls inside the taskbar and "
                 "Start menu — follows your pointer and pulses with "
                 "music. The shell applies changes instantly.")
        self.add_group(self.swirl_grp)

        # Starlight — the RR night sky over the wallpaper (WIP-204…207).
        # The Settings side the shell prefs have been owed since the layer
        # shipped; same instant-apply contract as Living paint above.
        self.starlight_grp = _KIT.KitGroup(
            title="Starlight",
            note="The living night sky over the wallpaper — star "
                 "clusters, shooting stars and the painted celestial "
                 "artwork. The shell applies changes instantly.")
        self.add_group(self.starlight_grp)

        # Desktop widgets (WIP-140 §4) — the Settings side the widget layer
        # has been owed since Widgets.qml shipped: the chips existed, the
        # switches did not, so the owner had no way to see or control them.
        # Same instant-apply contract as Living paint and Starlight.
        self.widgets_grp = _KIT.KitGroup(
            title="Desktop widgets",
            note="Glass chips that live on the desktop, under your "
                 "windows — clock, vitals, sticky note, calendar, "
                 "weather, now playing. The shell applies changes "
                 "instantly.")
        self.add_group(self.widgets_grp)

        # Start Menu style (WIP-187, LIVE since WIP-199) — Launcher.qml
        # branches on launcher_style now: Daily is the shipped default,
        # Classic is the Atrium fallback. Orbit is still an HTML prototype
        # (design/start-menu-orbit.html) with no QML port; choosing it
        # records the preference and the menu shows Daily until that port
        # lands — the toast says so at the moment of choice.
        self.launcher_grp = _KIT.KitGroup(
            title="Start Menu",
            note="Applies instantly — the shell watches this "
                 "setting. Daily is the command deck (the default), "
                 "Classic the original grid. Orbit is still being "
                 "built and shows Daily until it ships.")
        self.add_group(self.launcher_grp)

        # Text size
        self.scale_grp = _KIT.KitGroup(
            title="Text size",
            note="UI scale for NYXUS apps — restart apps to apply")
        self.add_group(self.scale_grp)

        # Hot Corners (Tier 3 #15)
        self.hot_grp = _KIT.KitGroup(
            title="Hot Corners",
            note="Trigger an action by parking the cursor in a "
                 "screen corner (Hyprland-only)")
        self.add_group(self.hot_grp)

        # Motion
        self.motion_grp = _KIT.KitGroup(title="Motion")
        self.add_group(self.motion_grp)

        self._render()

    def _render(self) -> None:
        self._render_accent()
        self._render_scheme()
        self._render_cursor()
        self._render_icons()
        self._render_fonts()
        self._render_wallpaper()
        self._render_swirl()
        self._render_starlight()
        self._render_widgets()
        self._render_launcher_style()
        self._render_hotcorners()
        self._render_scale()
        self._render_motion()

        self.clear_pills()
        backends = []
        if have("swaybg"):  backends.append("swaybg")
        if have("hyprctl"): backends.append("hyprctl")
        if have("gsettings"): backends.append("gsettings")
        kind = "ok" if len(backends) >= 2 else "warn"
        self.add_pill(status_pill(
            " · ".join(backends) if backends else "no backends", kind))

    # ── Accent ────────────────────────────────────────────────────────
    def _render_accent(self) -> None:
        _clear_group(self.accent_grp)
        prefs = self.win.prefs
        current = prefs.get("accent_hex", DEFAULT_ACCENT)

        # Swatch grid — kit NamedCards (WIP-651): the swatch is the
        # preview, the preset name is the name, the hex is the mono slug.
        # The colour is painted by cairo (kit ColorSwatch), which retires
        # this page's per-hex CSS-provider dance entirely —
        # _accent_chip_class stays defined for the record but has no
        # caller here.
        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        self._accent_grid = grid
        for name, hex_val in ACCENT_PRESETS:
            card = _KIT.NamedCard(
                name, slug=hex_val, value=hex_val,
                preview=_KIT.ColorSwatch(hex_val, 108, 56))
            card.set_tooltip_text(f"{name}  ·  {hex_val}")
            card.set_selected(hex_val.lower() == current.lower())
            grid.add_card(card,
                          lambda _b, h=hex_val: self._set_accent(h))
        self.accent_grp.add(_KIT.grid_row(grid))

        # Custom hex entry
        hex_row = Adw.ActionRow(
            title="Custom",
            subtitle=f"Currently: {current}  ·  enter a #RRGGBB value")
        entry = Gtk.Entry()
        # The placeholder is the DEFAULT, so it resolves from the same
        # constant the default does — a hand-typed one here would start
        # lying the day the default moves.
        entry.set_placeholder_text(DEFAULT_ACCENT)
        entry.set_text(current)
        entry.set_max_length(7)
        entry.set_size_request(110, -1)
        entry.set_valign(Gtk.Align.CENTER)
        entry.connect("activate", lambda e: self._set_accent(e.get_text()))
        hex_row.add_suffix(entry)
        apply_btn = Gtk.Button(label="Apply")
        apply_btn.add_css_class("nyx-pill-ok")
        apply_btn.set_valign(Gtk.Align.CENTER)
        apply_btn.connect("clicked",
                          lambda _b: self._set_accent(entry.get_text()))
        hex_row.add_suffix(apply_btn)
        self.accent_grp.add(hex_row)

        # Reset
        reset = action_row(
            "Reset to default",
            f"Restores prism violet ({DEFAULT_ACCENT})",
            "Reset",
            lambda: self._set_accent(DEFAULT_ACCENT))
        self.accent_grp.add(reset)

        # Status: which propagation targets are present
        targets = []
        if (HOME / ".config" / "gtk-3.0").exists() or \
           (HOME / ".config" / "gtk-4.0").exists():
            targets.append("GTK")
        if (HOME / ".config" / "rofi").exists():
            targets.append("rofi")
        if (HOME / ".config" / "hypr").exists():
            targets.append("hyprlock")
        if (HOME / ".config" / "dunst").exists():
            targets.append("dunst")
        if SDDM_THEME_USER.parent.exists():
            targets.append("SDDM")
        info = Adw.ActionRow(
            title="Propagates to",
            subtitle=", ".join(targets) if targets
                     else "no theme dirs found yet — first apply will create them")
        self.accent_grp.add(info)

    def _set_accent(self, hex_str: str) -> None:
        h = (hex_str or "").strip()
        if not re.fullmatch(r"#?[0-9A-Fa-f]{3}([0-9A-Fa-f]{3})?", h):
            self.toast("invalid hex — use #RRGGBB")
            return
        if not h.startswith("#"):
            h = "#" + h
        # Expand 3-digit to 6-digit
        if len(h) == 4:
            h = "#" + "".join(c * 2 for c in h[1:])
        h = h.lower()

        # Persist
        self.win.prefs["accent_hex"] = h
        save_prefs(self.win.prefs)

        results = self._apply_accent(h)
        ok = [k for k, v in results.items() if v]
        fail = [k for k, v in results.items() if not v]
        if fail:
            self.toast(f"accent {h}  ·  ok: {', '.join(ok) or '—'}  "
                       f"·  failed: {', '.join(fail)}")
        else:
            self.toast(f"accent {h} applied to {', '.join(ok)}")
        self._render_accent()

    def _apply_accent(self, h: str) -> dict:
        """Write accent fragments + reload the apps that read them.
        Each target is independent; one failure does not block the rest."""
        r, g, b = _hex_to_rgb(h)
        results: dict = {}

        # 1) GTK3 — @define-color override
        gtk3_text = textwrap.dedent(f"""\
            /* nyxus accent — auto-generated by Settings, do not edit */
            @define-color nyxus_accent {h};
            @define-color accent_color {h};
            @define-color accent_bg_color {h};
            @define-color theme_selected_bg_color {h};
            """)
        results["gtk-3"] = _atomic_write(GTK3_FRAG, gtk3_text)
        # Rewrite the accent marker block at the END of gtk.css — the
        # @import this used to prepend at line 1 always LOST (gtk.css
        # re-defines the same names mid-file and GTK keeps the last one).
        self._rewrite_accent_block(HOME / ".config" / "gtk-3.0" / "gtk.css",
                                   h, gtk4=False)

        # 2) GTK4
        results["gtk-4"] = _atomic_write(GTK4_FRAG, gtk3_text)
        self._rewrite_accent_block(HOME / ".config" / "gtk-4.0" / "gtk.css",
                                   h, gtk4=True)

        # 3) rofi — rasi color block
        rofi_text = (f"/* nyxus accent — auto-generated */\n"
                     f"* {{\n"
                     f"  nyxus-accent: {h};\n"
                     f"  selected-normal-background: {h};\n"
                     f"  active-foreground: {h};\n"
                     f"}}\n")
        results["rofi"] = _atomic_write(ROFI_FRAG, rofi_text)

        # 5) hyprlock — separate accent file the user can $source from
        # hyprlock.conf, OR we patch the inner_color/outer_color directly.
        hl_text = textwrap.dedent(f"""\
            # nyxus accent — auto-generated. $source = ~/.config/hypr/hyprlock-accent.conf
            $nyxus_accent_r = {r}
            $nyxus_accent_g = {g}
            $nyxus_accent_b = {b}
            $nyxus_accent_rgba = rgba({r}, {g}, {b}, 0.85)
            """)
        results["hyprlock"] = _atomic_write(HYPRLOCK_ACCENT, hl_text)

        # 6) dunst — frame_color in fragment + signal reload
        dunst_text = (f"# nyxus accent — auto-generated.\n"
                      f"# include this from your dunstrc [global] section, e.g.:\n"
                      f"#   frame_color = \"{h}\"\n"
                      f"frame_color = \"{h}\"\n")
        results["dunst"] = _atomic_write(DUNST_FRAG, dunst_text)
        self._patch_dunstrc(h)

        # 7) SDDM — needs root, dispatch async; report real outcome via toast.
        # We mark it "pending" synchronously so the immediate UI message
        # doesn't lie about success.
        if SDDM_THEME_USER.parent.exists():
            sddm_text = (f"[General]\n"
                         f"background=background.png\n"
                         f"# nyxus accent\n"
                         f"Accent={h}\n")
            sh_async(
                ["/usr/bin/pkexec", "/usr/bin/sh", "-c",
                 f"cat > {SDDM_THEME_USER} <<'NYXUS_EOF'\n"
                 f"{sddm_text}NYXUS_EOF\n"],
                lambda res: self.toast(
                    "SDDM accent applied" if res[0] == 0
                    else "SDDM accent denied (admin auth required)"),
                timeout=15)
            results["sddm"] = "pending"  # truthful: not-yet-confirmed
        else:
            results["sddm"] = False

        # 8) Reload apps that read these files
        if have("dunstify") or have("dunst"):
            sh_async(["sh", "-c",
                      "pkill -SIGUSR2 dunst 2>/dev/null || true"],
                     lambda r: None, timeout=3)
        if have("hyprctl"):
            sh_async(["hyprctl", "reload"], lambda r: None, timeout=4)

        return results

    @staticmethod
    def _rewrite_accent_block(gtk_css: Path, h: str, gtk4: bool) -> None:
        """Replace the /* nyxus-accent-begin */…end block at the END of
        gtk.css — the marker mechanism nyxus-apply-accent uses, and the
        only one that can win: gtk.css defines these names mid-file and
        GTK keeps the LAST definition, so the @import prepended at line 1
        was overridden by the sheet it imported into and the chosen
        accent silently did nothing (found 2026-08-14). For GTK4 the
        block also sets the :root custom properties — GTK >= 4.16
        prefers those over @define-color (the WIP-420 trap)."""
        try:
            gtk_css.parent.mkdir(parents=True, exist_ok=True)
            existing = gtk_css.read_text() if gtk_css.exists() else ""
            existing = re.sub(
                r"\n?/\* nyxus-accent-begin \*/.*?/\* nyxus-accent-end \*/\n?",
                "\n", existing, flags=re.S)
            # Retire the losing mechanism if an older run left it behind.
            existing = existing.replace(
                '@import url("nyxus-accent.css");\n', "")
            r, g, b = _hex_to_rgb(h)
            luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
            # The readable ink or paper for whatever hex he picked —
            # computed against luma, resolved from the palette rather
            # than typed. These two are the build's actual extremes.
            fg = VOID if luma > 0.6 else WHITE_PURE
            block = (f"\n/* nyxus-accent-begin */\n"
                     f"@define-color accent_color {h};\n"
                     f"@define-color accent_bg_color {h};\n"
                     f"@define-color accent_fg_color {fg};\n"
                     f"@define-color nyxus_accent {h};\n"
                     f"@define-color theme_selected_bg_color {h};\n")
            if gtk4:
                block += (f":root {{\n"
                          f"  --accent-color: {h};\n"
                          f"  --accent-bg-color: {h};\n"
                          f"  --accent-fg-color: {fg};\n"
                          f"}}\n")
            block += "/* nyxus-accent-end */\n"
            _atomic_write(gtk_css,
                          existing.rstrip("\n") + "\n" + block)
        except Exception as e:
            log.warning("rewrite_accent_block %s: %s", gtk_css, e)

    @staticmethod
    def _patch_dunstrc(h: str) -> None:
        """Best-effort in-place patch of frame_color in ~/.config/dunst/dunstrc.
        Idempotent — only rewrites the matching line."""
        rc = HOME / ".config" / "dunst" / "dunstrc"
        if not rc.exists():
            return
        try:
            txt = rc.read_text()
            new = re.sub(
                r'^(\s*frame_color\s*=\s*)"[^"]*"',
                lambda m: f'{m.group(1)}"{h}"',
                txt, flags=re.MULTILINE)
            if new != txt:
                rc.write_text(new)
        except Exception as e:
            log.warning("patch dunstrc: %s", e)

    # ── Color scheme ──────────────────────────────────────────────────
    def _render_scheme(self) -> None:
        _clear_group(self.scheme_grp)
        # Read current
        rc, out, _ = sh(["gsettings", "get",
                         "org.gnome.desktop.interface", "color-scheme"],
                        timeout=2)
        cur = out.strip().strip("'")
        is_dark = "dark" in cur
        row = Adw.SwitchRow(
            title="Prefer dark color scheme",
            subtitle="Currently: " + (cur or "(unset)"))
        row.set_active(is_dark or not cur)
        row.connect("notify::active", self._on_scheme_toggle)
        self.scheme_grp.add(row)

    def _on_scheme_toggle(self, row: Adw.SwitchRow, _ps) -> None:
        v = "prefer-dark" if row.get_active() else "default"
        if not have("gsettings"):
            self.toast("gsettings not installed")
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface",
             "color-scheme", v],
            lambda r: self.toast(
                f"color-scheme → {v}" if r[0] == 0 else "failed"),
            timeout=4)

    # ── Cursor / Icon theme pickers ───────────────────────────────────
    @staticmethod
    def _list_cursor_themes() -> List[str]:
        roots = [Path("/usr/share/icons"), HOME / ".icons",
                 HOME / ".local" / "share" / "icons"]
        themes: set = set()
        for root in roots:
            if not root.exists():
                continue
            for child in root.iterdir():
                if (child / "cursors").is_dir():
                    themes.add(child.name)
        return sorted(themes)

    @staticmethod
    def _list_icon_themes() -> List[str]:
        roots = [Path("/usr/share/icons"), HOME / ".icons",
                 HOME / ".local" / "share" / "icons"]
        themes: set = set()
        for root in roots:
            if not root.exists():
                continue
            for child in root.iterdir():
                idx = child / "index.theme"
                if not idx.is_file():
                    continue
                # Skip cursor-only themes (no Directories= line is a hint)
                try:
                    txt = idx.read_text(errors="ignore")
                    if "Directories=" in txt:
                        themes.add(child.name)
                except Exception:
                    continue
        return sorted(themes)

    def _render_cursor(self) -> None:
        _clear_group(self.cursor_grp)
        themes = self._list_cursor_themes()
        rc, cur, _ = sh(["gsettings", "get",
                         "org.gnome.desktop.interface", "cursor-theme"],
                        timeout=2)
        current = cur.strip().strip("'") or "default"
        if not themes:
            self.cursor_grp.add(empty_row(
                "No cursor themes found",
                "Install a cursor theme package, e.g. xcursor-breeze"))
            return
        row = Adw.ComboRow(
            title="Cursor theme",
            subtitle=f"current: {current}")
        store = Gtk.StringList()
        sel_idx = 0
        for i, t in enumerate(themes):
            store.append(t)
            if t == current:
                sel_idx = i
        row.set_model(store)
        row.set_selected(sel_idx)
        row.connect("notify::selected",
                    lambda r, _p: self._set_cursor_theme(
                        themes[r.get_selected()]))
        self.cursor_grp.add(row)

        # Size
        rc, sz, _ = sh(["gsettings", "get",
                        "org.gnome.desktop.interface", "cursor-size"],
                       timeout=2)
        try:
            cur_sz = int(sz.strip())
        except ValueError:
            cur_sz = 24
        sz_row = Adw.ActionRow(title="Cursor size",
                               subtitle="default 24 — try 32 on HiDPI")
        adj = Gtk.Adjustment(value=cur_sz, lower=16, upper=64,
                             step_increment=4)
        spin = Gtk.SpinButton()
        spin.set_adjustment(adj)
        spin.set_valign(Gtk.Align.CENTER)
        spin.connect("value-changed",
                     lambda s: self._set_cursor_size(s.get_value_as_int()))
        sz_row.add_suffix(spin)
        self.cursor_grp.add(sz_row)

    def _set_cursor_theme(self, name: str) -> None:
        if not have("gsettings"):
            self.toast("gsettings missing")
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface",
             "cursor-theme", name],
            lambda r: self.toast(f"cursor → {name}"
                                 if r[0] == 0 else "failed"),
            timeout=4)
        # Also set Hyprland cursor at runtime
        if have("hyprctl"):
            sh_async(["hyprctl", "setcursor", name, "24"],
                     lambda r: None, timeout=3)

    def _set_cursor_size(self, sz: int) -> None:
        if not have("gsettings"):
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface",
             "cursor-size", str(sz)],
            lambda r: self.toast(f"cursor size → {sz}"),
            timeout=4)

    def _render_icons(self) -> None:
        _clear_group(self.icon_grp)
        themes = self._list_icon_themes()
        rc, cur, _ = sh(["gsettings", "get",
                         "org.gnome.desktop.interface", "icon-theme"],
                        timeout=2)
        current = cur.strip().strip("'") or "NYXUS-Dark"
        if not themes:
            self.icon_grp.add(empty_row(
                "No icon themes found",
                "Install one, e.g. papirus-icon-theme"))
            return
        row = Adw.ComboRow(
            title="Icon theme",
            subtitle=f"current: {current}")
        store = Gtk.StringList()
        sel_idx = 0
        for i, t in enumerate(themes):
            store.append(t)
            if t == current:
                sel_idx = i
        row.set_model(store)
        row.set_selected(sel_idx)
        row.connect("notify::selected",
                    lambda r, _p: self._set_icon_theme(
                        themes[r.get_selected()]))
        self.icon_grp.add(row)

    def _set_icon_theme(self, name: str) -> None:
        if not have("gsettings"):
            self.toast("gsettings missing")
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface",
             "icon-theme", name],
            lambda r: self.toast(f"icons → {name}"
                                 if r[0] == 0 else "failed"),
            timeout=4)

    # ── Fonts ─────────────────────────────────────────────────────────
    def _render_fonts(self) -> None:
        _clear_group(self.font_grp)
        rc, ui, _ = sh(["gsettings", "get",
                        "org.gnome.desktop.interface", "font-name"],
                       timeout=2)
        rc, mono, _ = sh(["gsettings", "get",
                          "org.gnome.desktop.interface",
                          "monospace-font-name"], timeout=2)
        ui = ui.strip().strip("'")
        mono = mono.strip().strip("'")

        ui_row = Adw.ActionRow(
            title="Interface font",
            subtitle=ui or "(unset)")
        ui_btn = Gtk.Button(label="Choose…")
        ui_btn.add_css_class("nyx-pill")
        ui_btn.set_valign(Gtk.Align.CENTER)
        ui_btn.connect("clicked",
                       lambda _b: self._pick_font(
                           "font-name", ui or "Inter 11"))
        ui_row.add_suffix(ui_btn)
        self.font_grp.add(ui_row)

        m_row = Adw.ActionRow(
            title="Monospace font",
            subtitle=mono or "(unset)")
        m_btn = Gtk.Button(label="Choose…")
        m_btn.add_css_class("nyx-pill")
        m_btn.set_valign(Gtk.Align.CENTER)
        m_btn.connect("clicked",
                      lambda _b: self._pick_font(
                          "monospace-font-name",
                          mono or "JetBrains Mono 11"))
        m_row.add_suffix(m_btn)
        self.font_grp.add(m_row)

        # Hinting + antialiasing — the "make text crisp" controls people
        # expect from Windows/macOS, wired to the GNOME interface schema so
        # GTK apps and the desktop follow the same setting.
        self._add_enum_font_row(
            "Hinting", "How strongly glyphs snap to the pixel grid",
            "font-hinting", ["none", "slight", "medium", "full"])
        self._add_enum_font_row(
            "Antialiasing", "Smoothing method for on-screen text",
            "font-antialiasing", ["none", "grayscale", "rgba"])

    def _add_enum_font_row(self, title: str, subtitle: str, key: str,
                           options: list) -> None:
        _rc, cur, _ = sh(["gsettings", "get",
                          "org.gnome.desktop.interface", key], timeout=2)
        cur = cur.strip().strip("'")
        row = Adw.ComboRow(title=title, subtitle=subtitle)
        model = Gtk.StringList()
        for o in options:
            model.append(o)
        row.set_model(model)
        if cur in options:
            row.set_selected(options.index(cur))
        # Connect AFTER set_selected so the initial state does not write back.
        row.connect("notify::selected", lambda r, _p:
                    self._set_enum_font(key, options[r.get_selected()]))
        self.font_grp.add(row)

    def _set_enum_font(self, key: str, value: str) -> None:
        sh_async(["gsettings", "set",
                  "org.gnome.desktop.interface", key, value],
                 lambda r: self.toast(f"{key} → {value}"), timeout=4)

    def _pick_font(self, key: str, current: str) -> None:
        # GTK 4.10+ provides Gtk.FontDialog. On older builds we fall back
        # to a plain text-entry asking for a Pango font string.
        if not hasattr(Gtk, "FontDialog"):
            self._pick_font_fallback(key, current)
            return
        try:
            from gi.repository import Pango
            dlg = Gtk.FontDialog()
            dlg.set_title("Choose a font")
            initial = Pango.FontDescription.from_string(current)
            dlg.choose_font(self.win, initial, None,
                            lambda d, res: self._on_font_picked(
                                d, res, key))
        except Exception as e:
            log.warning("FontDialog failed: %s — falling back", e)
            self._pick_font_fallback(key, current)

    def _pick_font_fallback(self, key: str, current: str) -> None:
        dlg = Adw.MessageDialog(
            transient_for=self.win,
            heading="Choose a font",
            body="Type a Pango font description, e.g. 'Inter 11' or "
                 "'JetBrains Mono Bold 12'.")
        entry = Gtk.Entry()
        entry.set_text(current)
        entry.set_margin_top(8)
        entry.set_margin_bottom(8)
        entry.set_margin_start(12)
        entry.set_margin_end(12)
        dlg.set_extra_child(entry)
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", "Apply")
        dlg.set_response_appearance("ok", Adw.ResponseAppearance.SUGGESTED)
        dlg.set_default_response("ok")

        def on_resp(_d, resp):
            if resp != "ok":
                return
            name = entry.get_text().strip()
            if not name:
                return
            sh_async(
                ["gsettings", "set",
                 "org.gnome.desktop.interface", key, name],
                lambda r: (self.toast(f"{key} → {name}"),
                           self._render_fonts()),
                timeout=4)
        dlg.connect("response", on_resp)
        dlg.present()

    def _on_font_picked(self, dlg, res, key: str) -> None:
        try:
            font_desc = dlg.choose_font_finish(res)
        except Exception:
            return
        if not font_desc:
            return
        name = font_desc.to_string()
        if not have("gsettings"):
            self.toast("gsettings missing")
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface", key, name],
            lambda r: (self.toast(f"{key} → {name}"),
                       self._render_fonts()),
            timeout=4)

    # ── Wallpaper ─────────────────────────────────────────────────────
    def _render_wallpaper(self) -> None:
        _clear_group(self.wall_grp)
        prefs = self.win.prefs

        self.wall_grp.add(action_row(
            "Wallpaper Studio",
            "Open the dedicated NYXUS Wallpaper Studio app",
            "Launch",
            # shell=True: three-way `||` fallback with redirects. Literal.
            lambda: fire_and_forget(
                "nyxus wallpaper_studio >/dev/null 2>&1 "
                "|| python3 /opt/nyxus/nyxus_wallpaper_studio.py >/dev/null 2>&1 "
                "|| python3 ~/.nyxus/nyxus_wallpaper_studio.py >/dev/null 2>&1",
                shell=True
            )))

        # Rotation toggle
        rot_row = Adw.SwitchRow(
            title="Rotate wallpaper",
            subtitle="Cycle through ~/Pictures/Wallpapers every 30 minutes")
        rot_row.set_active(prefs.get("wallpaper_rotate", False))
        rot_row.connect("notify::active", self._on_wall_rotate)
        self.wall_grp.add(rot_row)

        # Dynamic / time-of-day wallpaper (Tier 3 #17)
        dyn_row = Adw.SwitchRow(
            title="Dynamic wallpaper",
            subtitle="Switches between dawn/day/dusk/night images "
                     "automatically (hourly systemd --user timer)")
        dyn_row.set_active(prefs.get("wallpaper_dynamic", False))
        dyn_row.connect("notify::active", self._on_wall_dynamic)
        self.wall_grp.add(dyn_row)
        if prefs.get("wallpaper_dynamic", False):
            set_combo = Adw.ComboRow(
                title="Dynamic set",
                subtitle="Image group used by the time-of-day picker")
            sets = ["alien"]
            set_combo.set_model(Gtk.StringList.new(sets))
            cur_set = str(prefs.get("wallpaper_dynamic_set", "cosmos"))
            try:
                set_combo.set_selected(sets.index(cur_set))
            except ValueError:
                set_combo.set_selected(0)
            set_combo.connect(
                "notify::selected",
                lambda c, _p, opts=sets: self._on_wall_dynamic_set(
                    opts[c.get_selected()]))
            self.wall_grp.add(set_combo)

        # Grid — kit CardGrid of NamedCards (WIP-651): the image is the
        # preview, the humanised stem the name, the stem the mono slug,
        # the kit ring the selected state.
        grid = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        self._wall_grid = grid

        walls: List[Path] = []
        sys_slugs = _selectable_wallpaper_slugs()  # WIP-566
        for d in (WALLS_USR, WALLS_SYS):
            if not d.exists():
                continue
            found = sorted(
                p for p in d.iterdir()
                if p.suffix.lower() in (".png", ".jpg", ".jpeg", ".webp"))
            if d is WALLS_SYS and sys_slugs is not None:
                found = [p for p in found if p.stem in sys_slugs]
            walls.extend(found)
        current = prefs.get("wallpaper", "")
        if not walls:
            empty = Gtk.Label(
                label="No wallpapers installed.\n"
                      "Drop PNG/JPG files into ~/Pictures/Wallpapers or "
                      "/usr/share/backgrounds/nyxus.")
            empty.set_xalign(0)
            empty.set_wrap(True)
            empty.add_css_class("nyx-empty-row")
            grid.append(empty)
        else:
            for wp in walls[:30]:
                pic = Gtk.Picture.new_for_filename(str(wp))
                pic.set_content_fit(Gtk.ContentFit.COVER)
                pic.set_size_request(180, 110)
                card = _KIT.NamedCard(
                    wp.stem.replace("-", " ").replace("_", " ").title(),
                    slug=wp.stem, value=str(wp), preview=pic)
                card.set_selected(str(wp) == current)
                grid.add_card(card,
                              lambda _b, p=wp: self._on_wallpaper(p))
        self.wall_grp.add(_KIT.grid_row(grid))

    def _on_wallpaper(self, path: Path) -> None:
        self.win.prefs["wallpaper"] = str(path)
        save_prefs(self.win.prefs)
        self._wall_grid.select_value(str(path))
        if have("swaybg"):
            sh_async(
                ["sh", "-c",
                 f"pkill -x swaybg 2>/dev/null; "
                 f"swaybg -i {str(path)!r} -m fill -c '#000000' "
                 f">/dev/null 2>&1 &"],
                lambda r: self.toast(
                    "wallpaper applied" if r[0] == 0
                    else f"swaybg failed: {r[2][:60]}"))
        else:
            self.toast("swaybg not installed — saved selection only")

    def _on_wall_rotate(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["wallpaper_rotate"] = on
        save_prefs(self.win.prefs)
        # Install or remove a small systemd --user timer
        unit_dir = HOME / ".config" / "systemd" / "user"
        unit_dir.mkdir(parents=True, exist_ok=True)
        timer  = unit_dir / "nyxus-wall-rotate.timer"
        svc    = unit_dir / "nyxus-wall-rotate.service"
        helper = HOME / ".local" / "share" / "nyxus" / "wall-rotate.sh"
        if on:
            helper.parent.mkdir(parents=True, exist_ok=True)
            helper.write_text(textwrap.dedent(f"""\
                #!/usr/bin/env bash
                set -eu
                shopt -s nullglob
                walls=( "{WALLS_USR}"/*.{{png,jpg,jpeg,webp}} )
                # WIP-566: {WALLS_SYS} also ships chrome texture tiles and
                # the greeter's own login wall (not leftovers -- each is
                # referenced elsewhere on the image) alongside the real
                # wallpapers, so a raw glob here could randomly rotate the
                # desktop onto one of them. wall-rotation.list is this
                # build's own, gated declaration of which shipped files
                # ARE wallpapers -- only add a system file if it is named
                # there.
                rot="{CFG_DIR}/wall-rotation.list"
                if [ -r "$rot" ]; then
                    while IFS= read -r slug; do
                        slug="${{slug%%#*}}"
                        slug="$(echo "$slug" | xargs)"
                        [ -z "$slug" ] && continue
                        for ext in png jpg jpeg webp; do
                            f="{WALLS_SYS}/$slug.$ext"
                            [ -f "$f" ] && walls+=( "$f" )
                        done
                    done < "$rot"
                else
                    walls+=( "{WALLS_SYS}"/*.{{png,jpg,jpeg,webp}} )
                fi
                [ ${{#walls[@]}} -eq 0 ] && exit 0
                pick="${{walls[RANDOM % ${{#walls[@]}}]}}"
                pkill -x swaybg 2>/dev/null || true
                swaybg -i "$pick" -m fill -c '#000000' >/dev/null 2>&1 &
                """))
            helper.chmod(0o755)
            svc.write_text(textwrap.dedent(f"""\
                [Unit]
                Description=NYXUS wallpaper rotator
                [Service]
                Type=oneshot
                ExecStart={helper}
                """))
            timer.write_text(textwrap.dedent("""\
                [Unit]
                Description=Rotate NYXUS wallpaper every 30 minutes
                [Timer]
                OnBootSec=5min
                OnUnitActiveSec=30min
                Persistent=true
                [Install]
                WantedBy=timers.target
                """))
            sh_async(
                ["sh", "-c",
                 "systemctl --user daemon-reload && "
                 "systemctl --user enable --now nyxus-wall-rotate.timer"],
                lambda r: self.toast(
                    "rotation enabled" if r[0] == 0
                    else "failed to enable timer"),
                timeout=8)
        else:
            sh_async(
                ["sh", "-c",
                 "systemctl --user disable --now "
                 "nyxus-wall-rotate.timer 2>/dev/null || true"],
                lambda r: self.toast("rotation disabled"),
                timeout=6)

    # ── Dynamic / time-of-day wallpaper (Tier 3 #17) ──────────────────
    DYN_CONF = (Path.home() / ".config" / "nyxus"
                / "dynamic-wallpaper.conf")

    def _dyn_write_conf(self, set_name: str) -> bool:
        try:
            self.DYN_CONF.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.DYN_CONF.with_suffix(".conf.tmp")
            tmp.write_text(
                f"# Written by nyxus_settings\nset={set_name}\n",
                encoding="utf-8")
            os.replace(tmp, self.DYN_CONF)
            return True
        except OSError as e:
            log.warning("write %s: %s", self.DYN_CONF, e)
            self.toast(f"can't save dynamic-wallpaper config: {e}")
            return False

    def _on_wall_dynamic(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        prefs = self.win.prefs
        prefs["wallpaper_dynamic"] = on
        save_prefs(prefs)
        if on:
            cur_set = str(prefs.get("wallpaper_dynamic_set", "cosmos"))
            if not self._dyn_write_conf(cur_set):
                row.set_active(False)
                return
            sh_async(
                ["sh", "-c",
                 "systemctl --user daemon-reload >/dev/null 2>&1; "
                 "systemctl --user enable --now "
                 "nyxus-dynamic-wallpaper.timer"],
                lambda r: (
                    self.toast(f"dynamic wallpaper · {cur_set}")
                    if r[0] == 0
                    else self.toast(
                        f"timer enable failed: {(r[2] or '')[:60]}"),
                    self._render_wallpaper())[1],
                timeout=8)
        else:
            sh_async(
                ["sh", "-c",
                 "systemctl --user disable --now "
                 "nyxus-dynamic-wallpaper.timer 2>/dev/null || true"],
                lambda r: (self.toast("dynamic wallpaper disabled"),
                           self._render_wallpaper())[1],
                timeout=6)

    def _on_wall_dynamic_set(self, set_name: str) -> None:
        self.win.prefs["wallpaper_dynamic_set"] = set_name
        save_prefs(self.win.prefs)
        if not self._dyn_write_conf(set_name):
            return
        # Trigger a one-shot run so the new set takes effect immediately
        # without waiting for the next hourly tick.
        sh_async(
            ["systemctl", "--user", "start",
             "nyxus-dynamic-wallpaper.service"],
            lambda r: self.toast(
                f"applied {set_name}" if r[0] == 0
                else f"set apply failed: {(r[2] or '')[:60]}"),
            timeout=6)

    # ── Hot Corners (Tier 3 #15) ──────────────────────────────────────
    HC_CONF = Path.home() / ".config" / "nyxus" / "hotcorners.conf"
    HC_UNIT = (Path.home() / ".config" / "systemd" / "user"
               / "nyxus-hotcorners.service")
    HC_CORNERS = ("tl", "tr", "bl", "br")
    HC_CORNER_LABELS = {
        "tl": "Top-left", "tr": "Top-right",
        "bl": "Bottom-left", "br": "Bottom-right",
    }
    HC_ACTIONS = (
        ("none",            "Off"),
        ("mission_control", "Mission Control"),
        ("spotlight",       "Spotlight search"),
        ("show_desktop",    "Show desktop (scratch)"),
        ("lock",            "Lock screen"),
        ("menu",            "Start menu"),
        ("control_center",  "Control Center"),
        ("notifications",   "Notifications panel"),
    )

    def _hc_read_conf(self) -> dict:
        cfg = {c: "none" for c in self.HC_CORNERS}
        if not self.HC_CONF.exists():
            return cfg
        try:
            for raw in self.HC_CONF.read_text(
                    encoding="utf-8").splitlines():
                s = raw.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, _, v = s.partition("=")
                k, v = k.strip().lower(), v.strip()
                if k in cfg:
                    cfg[k] = v
        except OSError as e:
            log.warning("read %s: %s", self.HC_CONF, e)
        return cfg

    def _hc_write_conf(self, cfg: dict) -> bool:
        try:
            self.HC_CONF.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.HC_CONF.with_suffix(".conf.tmp")
            body = "# Written by nyxus_settings — Hot Corners\n"
            for c in self.HC_CORNERS:
                body += f"{c}={cfg.get(c, 'none')}\n"
            tmp.write_text(body, encoding="utf-8")
            os.replace(tmp, self.HC_CONF)
            return True
        except OSError as e:
            log.warning("write %s: %s", self.HC_CONF, e)
            self.toast(f"can't save hot-corner config: {e}")
            return False

    def _hc_active(self) -> bool:
        rc, out, _ = sh(["systemctl", "--user", "is-active",
                         "nyxus-hotcorners.service"], timeout=2)
        return rc == 0 and out.strip() == "active"

    def _render_hotcorners(self) -> None:
        _clear_group(self.hot_grp)
        if not have("hyprctl"):
            self.hot_grp.add(empty_row(
                "Hyprland not detected",
                "Hot corners require hyprctl to read cursor position. "
                "Switch to Hyprland to enable."))
            return

        cfg = self._hc_read_conf()
        active = self._hc_active()

        # Master enable switch — drives the systemd --user service.
        sw = Adw.SwitchRow(
            title="Hot Corners enabled",
            subtitle=("daemon running" if active
                      else "daemon stopped"))
        sw.set_active(active)
        sw.connect("notify::active", self._on_hc_enable)
        self.hot_grp.add(sw)

        action_keys = [a[0] for a in self.HC_ACTIONS]
        action_labels = [a[1] for a in self.HC_ACTIONS]

        for corner in self.HC_CORNERS:
            combo = Adw.ComboRow(title=self.HC_CORNER_LABELS[corner])
            combo.set_model(Gtk.StringList.new(action_labels))
            cur = cfg.get(corner, "none")
            try:
                combo.set_selected(action_keys.index(cur))
            except ValueError:
                combo.set_selected(0)
            combo.connect(
                "notify::selected",
                lambda c, _p, ck=corner, ak=action_keys:
                    self._on_hc_action(ck, ak[c.get_selected()]))
            self.hot_grp.add(combo)

        if active:
            self.add_pill(status_pill("hot corners", "ok"))

    def _hc_install_unit(self) -> None:
        try:
            self.HC_UNIT.parent.mkdir(parents=True, exist_ok=True)
        except OSError as e:
            log.warning("hc unit mkdir: %s", e)
            self.toast(f"can't create unit dir: {e}")
            return
        # Self-healing: re-write the unit so a broken install can be
        # repaired from Settings without re-running the OS installer.
        unit_body = textwrap.dedent("""\
            [Unit]
            Description=NYXUS Hot Corners daemon
            After=graphical-session.target
            PartOf=graphical-session.target

            [Service]
            Type=simple
            ExecStart=/usr/bin/env python3 %h/.local/bin/nyxus_hotcorners.py
            Restart=on-failure
            RestartSec=3s

            [Install]
            WantedBy=graphical-session.target
            """)
        try:
            self.HC_UNIT.write_text(unit_body, encoding="utf-8")
        except OSError as e:
            log.warning("hc unit write: %s", e)
            self.toast(f"can't write hot-corners unit: {e}")
            return
        sh_async(["systemctl", "--user", "daemon-reload"], None,
                 timeout=4)

    def _on_hc_enable(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        if on:
            self._hc_install_unit()
            sh_async(
                ["systemctl", "--user", "enable", "--now",
                 "nyxus-hotcorners.service"],
                lambda r: (
                    self.toast("hot corners enabled") if r[0] == 0
                    else self.toast(
                        f"enable failed: {(r[2] or '')[:60]}"),
                    self._render_hotcorners())[1],
                timeout=8)
        else:
            sh_async(
                ["systemctl", "--user", "disable", "--now",
                 "nyxus-hotcorners.service"],
                lambda r: (self.toast("hot corners disabled"),
                           self._render_hotcorners())[1],
                timeout=6)

    def _on_hc_action(self, corner: str, action: str) -> None:
        cfg = self._hc_read_conf()
        cfg[corner] = action
        if not self._hc_write_conf(cfg):
            return
        # Daemon hot-reloads on conf mtime change (see
        # nyxus_hotcorners.py main loop) so we don't need to restart it.
        self.toast(f"{self.HC_CORNER_LABELS[corner]} · "
                   f"{dict(self.HC_ACTIONS).get(action, action)}")

    # ── Living paint (Quickshell swirl) ───────────────────────────────
    # No subprocess, no helper: the Quickshell shell watches settings.json
    # (shell/Prefs.qml, FileView watchChanges) so save_prefs() IS the apply.
    # These three keys are the entire contract:
    #   swirl_enabled   bool   master switch
    #   swirl_intensity float  0.40–1.60, how much paint each stroke/beat lays
    #   swirl_music     bool   beat analysis (one shared cava while media plays)
    def _render_swirl(self) -> None:
        _clear_group(self.swirl_grp)
        prefs = self.win.prefs
        enabled = bool(prefs.get("swirl_enabled", True))

        en_row = Adw.SwitchRow(
            title="Enable living paint",
            subtitle="Sleeps to zero GPU cost on its own when nothing is "
                     "happening — this switch is for turning it off entirely")
        en_row.set_active(enabled)
        en_row.connect("notify::active", self._on_swirl_enable)
        self.swirl_grp.add(en_row)

        mus_row = Adw.SwitchRow(
            title="Pulse with music",
            subtitle="Paint pumps to the beat while media plays — one "
                     "shared analyser, running only during playback")
        mus_row.set_active(bool(prefs.get("swirl_music", True)))
        mus_row.set_sensitive(enabled)
        mus_row.connect("notify::active", self._on_swirl_music)
        self.swirl_grp.add(mus_row)
        self._swirl_music_row = mus_row

        int_row = Adw.ActionRow(
            title="Intensity",
            subtitle="How much paint a stroke or a beat lays down")
        adj = Gtk.Adjustment(value=float(prefs.get("swirl_intensity", 1.0)),
                             lower=0.40, upper=1.60, step_increment=0.05)
        scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL,
                          adjustment=adj)
        scale.set_size_request(220, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)
        scale.set_digits(2)
        for v in (0.40, 0.70, 1.00, 1.30, 1.60):
            scale.add_mark(v, Gtk.PositionType.BOTTOM, None)
        scale.set_sensitive(enabled)
        scale.connect("value-changed", self._on_swirl_intensity)
        int_row.add_suffix(scale)
        int_row.set_sensitive(enabled)
        self.swirl_grp.add(int_row)
        self._swirl_int_row = int_row
        self._swirl_scale = scale

        # Motion mode (WIP-619/621). Colour-layer chips retired 2026-08-20:
        # one dye (ice + wallpaper purple). swirl_layer still writes glacier
        # so leftover rose/magma/violet keys get coerced. Off is the master
        # switch above, deliberately not a third motion value.
        #
        # WIP-646: motion chips are LIVE clips of the paint. Missing sheets
        # fall back to combo rows. LAYER_CHOICES is glacier-only; the
        # fallback below matches.
        try:
            from nyxus_swirl_preview import LAYER_CHOICES as _swirl_names
            self.SWIRL_LAYERS = list(_swirl_names)
        except Exception:
            self.SWIRL_LAYERS = [("glacier", "Glacier")]
        self.SWIRL_LAYERS = [("glacier", "Glacier")]
        _lay_now = "glacier"
        if str(prefs.get("swirl_layer", "glacier")) != "glacier":
            self.win.prefs["swirl_layer"] = "glacier"
        _mot_now = str(prefs.get("swirl_motion", "ambient"))
        # WIP-651: the chips are kit NamedCards whose preview slot hosts
        # the WIP-646 live SwirlChip — the kit never duplicates the
        # player, it only slots it in. If the player (or its sheets) is
        # unavailable the probe is None and the proven combo rows below
        # keep the pickers working exactly as before.
        _probe = _KIT.live_paint_chip(_lay_now, "ambient",
                                      w=108, h=72)

        if _probe is not None:
            self._swirl_layer_chips = []
            self._swirl_layer_row = None

            # The BAR preview (WIP-646 ADDENDUM, the owner's words: "add
            # in a preview bar as well to show what it would look like in
            # your bar and were you can move your mouse over it and it
            # reacts to it"). SwirlStrip plays pre-rendered taskbar-seam
            # clips — pointer motion plays the stir clip nearest your x,
            # idle is the ambient loop, and the motion pref governs it
            # exactly like the chips. Missing strip sheets degrade to a
            # static seam gradient inside the widget itself; a missing
            # MODULE lands in the combo branch below, which has no strip.
            self._swirl_strip = None
            self._swirl_strip_row = None
            try:
                from nyxus_swirl_preview import SwirlStrip as _SwirlStrip
                self._swirl_strip = _SwirlStrip(layer=_lay_now,
                                                motion=_mot_now)
            except Exception:
                self._swirl_strip = None
            if self._swirl_strip is not None:
                bar_row = Adw.PreferencesRow(activatable=False)
                bar_row.set_title("In your bar")
                bbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                               spacing=8)
                for m in ("top", "bottom", "start", "end"):
                    getattr(bbox, f"set_margin_{m}")(12)
                bt = Gtk.Label(label="In your bar", xalign=0)
                bsub = Gtk.Label(label="The taskbar seam wearing this "
                                       "layer — run your pointer along "
                                       "it and the paint stirs where "
                                       "you are.",
                                 xalign=0, wrap=True)
                bsub.add_css_class("dim-label")
                bsub.add_css_class("caption")
                bbox.append(bt)
                bbox.append(bsub)
                bbox.append(self._swirl_strip)
                bar_row.set_child(bbox)
                bar_row.set_sensitive(enabled)
                self.swirl_grp.add(bar_row)
                self._swirl_strip_row = bar_row

            mot_row = Adw.PreferencesRow(activatable=False)
            mot_row.set_title("Motion")
            mbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            for m in ("top", "bottom", "start", "end"):
                getattr(mbox, f"set_margin_{m}")(12)
            mt = Gtk.Label(label="Motion", xalign=0)
            ms = Gtk.Label(label="Alive on its own, or still until your "
                                 "pointer stirs it — each chip acts out "
                                 "its answer, so hover the second one.",
                           xalign=0, wrap=True)
            ms.add_css_class("dim-label"); ms.add_css_class("caption")
            mbox.append(mt); mbox.append(ms)
            mchips = _KIT.CardGrid(max_per_line=2, min_per_line=1)
            self._swirl_motion_chips = mchips.cards
            for v, n in (("ambient", "Always moving"),
                         ("interactive", "Only when I interact")):
                b = _KIT.NamedCard(
                    n, slug=v, value=v,
                    preview=_KIT.live_paint_chip(_lay_now, v,
                                                 w=120, h=72))
                b.set_selected(v == _mot_now)
                mchips.add_card(b, self._on_swirl_motion_chip)
            mbox.append(mchips)
            mot_row.set_child(mbox)
            mot_row.set_sensitive(enabled)
            self.swirl_grp.add(mot_row)
            self._swirl_motion_row = mot_row
        else:
            self._swirl_layer_chips = []
            self._swirl_motion_chips = []
            self._swirl_strip = None
            self._swirl_strip_row = None
            self._swirl_layer_row = None

            mot_row = Adw.ComboRow(
                title="Motion",
                subtitle="Alive on its own, or still until your pointer stirs it")
            mot_row.set_model(Gtk.StringList.new(["Always moving", "Only when I interact"]))
            mot_row.set_selected(1 if _mot_now == "interactive" else 0)
            mot_row.set_sensitive(enabled)
            mot_row.connect("notify::selected", self._on_swirl_motion)
            self.swirl_grp.add(mot_row)
            self._swirl_motion_row = mot_row

    def _on_swirl_enable(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["swirl_enabled"] = on
        self.win.prefs["swirl_layer"] = "glacier"
        save_prefs(self.win.prefs)
        # Grey the dependent rows in place — no re-render, the row that
        # fired this signal must not be destroyed from its own handler.
        self._swirl_music_row.set_sensitive(on)
        self._swirl_int_row.set_sensitive(on)
        self._swirl_scale.set_sensitive(on)
        if self._swirl_layer_row is not None:
            self._swirl_layer_row.set_sensitive(on)
        self._swirl_motion_row.set_sensitive(on)
        if self._swirl_strip_row is not None:
            self._swirl_strip_row.set_sensitive(on)
        self.toast(f"living paint {'on' if on else 'off'}")

    def _on_swirl_layer(self, row: Adw.ComboRow, _ps) -> None:
        value, label = self.SWIRL_LAYERS[row.get_selected()]
        self.win.prefs["swirl_layer"] = value
        save_prefs(self.win.prefs)
        self.toast(f"paint layer · {label}")

    # Chip-picker variants (WIP-646). Same save pattern as the combo
    # handlers above — save_prefs() IS the live apply, the shell watches
    # settings.json — plus the motion chips re-skin to the chosen layer
    # so the pair always previews the paint you actually picked.
    def _on_swirl_layer_chip(self, btn) -> None:
        value = btn.value
        label = dict(self.SWIRL_LAYERS).get(value, value)
        self.win.prefs["swirl_layer"] = value
        save_prefs(self.win.prefs)
        for b in self._swirl_layer_chips:
            b.set_selected(b.value == value)
        for b in self._swirl_motion_chips:
            # The motion pair re-skins to the chosen layer so it always
            # previews the paint you actually picked (kit NamedCard's
            # preview slot IS the live SwirlChip).
            if hasattr(b.preview, "set_layer"):
                b.preview.set_layer(value)
        if self._swirl_strip is not None:
            # the bar preview switches with the pick — the owner sees his
            # actual seam wearing the layer he just chose
            self._swirl_strip.set_layer(value)
        self.toast(f"paint layer · {label}")

    def _on_swirl_motion_chip(self, btn) -> None:
        value = btn.value
        self.win.prefs["swirl_motion"] = value
        save_prefs(self.win.prefs)
        for b in self._swirl_motion_chips:
            b.set_selected(b.value == value)
        if self._swirl_strip is not None:
            # the bar preview obeys the same choice it is previewing
            self._swirl_strip.set_motion(value)
        self.toast("paint moves on its own" if value == "ambient"
                   else "paint waits for your hand")

    def _on_swirl_motion(self, row: Adw.ComboRow, _ps) -> None:
        value = "interactive" if row.get_selected() == 1 else "ambient"
        self.win.prefs["swirl_motion"] = value
        save_prefs(self.win.prefs)
        self.toast("paint moves on its own" if value == "ambient"
                   else "paint waits for your hand")

    def _on_swirl_music(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["swirl_music"] = on
        save_prefs(self.win.prefs)
        self.toast(f"music pulse {'on' if on else 'off'}")

    def _on_swirl_intensity(self, scale: Gtk.Scale) -> None:
        self.win.prefs["swirl_intensity"] = round(scale.get_value(), 2)
        save_prefs(self.win.prefs)

    # ── Starlight (Quickshell night sky) ──────────────────────────────
    # Same contract as Living paint above: save_prefs() IS the apply —
    # shell/Prefs.qml watches settings.json. Four keys:
    #   starlight_enabled  bool   master switch
    #   starlight_density  float  0.40–2.00 (the shader's own 0..2 range)
    #   starlight_shooting bool   the meteor
    #   starlight_nebula   bool   the painted celestial artwork band
    def _render_starlight(self) -> None:
        _clear_group(self.starlight_grp)
        prefs = self.win.prefs
        enabled = bool(prefs.get("starlight_enabled", True))

        en_row = Adw.SwitchRow(
            title="Enable starlight",
            subtitle="Stars over the wallpaper, drawn live — one quiet "
                     "pass, only while enabled")
        en_row.set_active(enabled)
        en_row.connect("notify::active", self._on_star_enable)
        self.starlight_grp.add(en_row)

        neb_row = Adw.SwitchRow(
            title="Celestial artwork",
            subtitle="The painted galaxy band — the swirls and the gold "
                     "river — behind the stars")
        neb_row.set_active(bool(prefs.get("starlight_nebula", True)))
        neb_row.set_sensitive(enabled)
        neb_row.connect("notify::active", self._on_star_nebula)
        self.starlight_grp.add(neb_row)
        self._star_neb_row = neb_row

        met_row = Adw.SwitchRow(
            title="Shooting stars",
            subtitle="A meteor crosses the sky every half minute or so")
        met_row.set_active(bool(prefs.get("starlight_shooting", True)))
        met_row.set_sensitive(enabled)
        met_row.connect("notify::active", self._on_star_shooting)
        self.starlight_grp.add(met_row)
        self._star_met_row = met_row

        den_row = Adw.ActionRow(
            title="Density",
            subtitle="How full the sky is — 1.00 is the RR look")
        adj = Gtk.Adjustment(value=float(prefs.get("starlight_density", 1.0)),
                             lower=0.40, upper=2.00, step_increment=0.05)
        scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL,
                          adjustment=adj)
        scale.set_size_request(220, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)
        scale.set_digits(2)
        for v in (0.40, 1.00, 1.50, 2.00):
            scale.add_mark(v, Gtk.PositionType.BOTTOM, None)
        scale.set_sensitive(enabled)
        scale.connect("value-changed", self._on_star_density)
        den_row.add_suffix(scale)
        den_row.set_sensitive(enabled)
        self.starlight_grp.add(den_row)
        self._star_den_row = den_row
        self._star_scale = scale

    def _on_star_enable(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["starlight_enabled"] = on
        save_prefs(self.win.prefs)
        # Grey dependents in place — same rule as living paint: never
        # destroy the row that fired the signal from its own handler.
        self._star_neb_row.set_sensitive(on)
        self._star_met_row.set_sensitive(on)
        self._star_den_row.set_sensitive(on)
        self._star_scale.set_sensitive(on)
        self.toast(f"starlight {'on' if on else 'off'}")

    def _on_star_nebula(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["starlight_nebula"] = on
        save_prefs(self.win.prefs)
        self.toast(f"celestial artwork {'on' if on else 'off'}")

    def _on_star_shooting(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["starlight_shooting"] = on
        save_prefs(self.win.prefs)
        self.toast(f"shooting stars {'on' if on else 'off'}")

    def _on_star_density(self, scale: Gtk.Scale) -> None:
        self.win.prefs["starlight_density"] = round(scale.get_value(), 2)
        save_prefs(self.win.prefs)

    # ── Desktop widgets (WIP-140 §4) ──────────────────────────────────
    # Same contract as Starlight above: save_prefs() IS the apply —
    # shell/Prefs.qml watches settings.json and Widgets.qml binds each
    # chip's visibility to these keys. Defaults here MUST match the
    # JsonAdapter defaults in shell/Prefs.qml, which are the shipped
    # experience when a key is absent.
    WIDGETS = [
        ("clock",      False, "Clock",
         "Big numerals with the date, the lock screen's type"),
        ("vitals",     False, "Vitals",
         "Battery and volume at a glance"),
        ("sticky",     False, "Sticky note",
         "One glass note that survives reboots"),
        ("calendar",   False, "Calendar peek",
         "Today and your next reminders"),
        ("weather",    True,  "Weather",
         "Reads the lock screen's own weather — never a second fetcher"),
        ("nowplaying", False, "Now playing",
         "A small transport chip for whatever is playing"),
    ]

    def _render_widgets(self) -> None:
        _clear_group(self.widgets_grp)
        prefs = self.win.prefs
        enabled = bool(prefs.get("widgets_enabled", True))

        en_row = Adw.SwitchRow(
            title="Enable desktop widgets",
            subtitle="The whole layer — windows always cover widgets, and "
                     "a hidden widget costs nothing")
        en_row.set_active(enabled)
        en_row.connect("notify::active", self._on_widgets_enable)
        self.widgets_grp.add(en_row)

        self._widget_rows = []
        for slug, default, title, subtitle in self.WIDGETS:
            row = Adw.SwitchRow(title=title, subtitle=subtitle)
            row.set_active(bool(prefs.get("widget_" + slug, default)))
            row.set_sensitive(enabled)
            row.connect("notify::active", self._on_widget_toggle, slug)
            self.widgets_grp.add(row)
            self._widget_rows.append(row)

    def _on_widgets_enable(self, row: Adw.SwitchRow, _ps) -> None:
        on = row.get_active()
        self.win.prefs["widgets_enabled"] = on
        save_prefs(self.win.prefs)
        # Grey dependents in place — never destroy the row that fired the
        # signal from its own handler (the Starlight rule).
        for r in self._widget_rows:
            r.set_sensitive(on)
        self.toast(f"desktop widgets {'on' if on else 'off'}")

    def _on_widget_toggle(self, row: Adw.SwitchRow, _ps, slug: str) -> None:
        on = row.get_active()
        self.win.prefs["widget_" + slug] = on
        save_prefs(self.win.prefs)
        self.toast(f"{slug} widget {'on' if on else 'off'}")

    # ── Start Menu style (WIP-187, live since WIP-199) ──────────────────
    LAUNCHER_STYLES = [
        ("daily",   "Daily",   "Command deck — greeting, pinned cards, "
                                "readable app list, live gauges (default)"),
        ("classic", "Classic", "The Atrium — pinned tiles over the app grid"),
        ("orbit",   "Orbit",   "Apps as orbiting planets around a live "
                                "core (still being built — shows Daily)"),
    ]

    def _render_launcher_style(self) -> None:
        _clear_group(self.launcher_grp)
        current = self.win.prefs.get("launcher_style", "daily")
        row = Adw.ComboRow(
            title="Layout",
            subtitle=f"current: "
                     f"{dict((k, l) for k, l, _ in self.LAUNCHER_STYLES).get(current, current)}")
        store = Gtk.StringList()
        sel_idx = 0
        for i, (key, label, _sub) in enumerate(self.LAUNCHER_STYLES):
            store.append(label)
            if key == current:
                sel_idx = i
        row.set_model(store)
        row.set_selected(sel_idx)
        row.connect("notify::selected", self._on_launcher_style)
        self.launcher_grp.add(row)

    def _on_launcher_style(self, row: Adw.ComboRow, _pspec) -> None:
        key, label, _sub = self.LAUNCHER_STYLES[row.get_selected()]
        self.win.prefs["launcher_style"] = key
        save_prefs(self.win.prefs)
        if key == "orbit":
            self.toast("Orbit saved — it isn't built yet, the menu shows "
                       "Daily until it ships")
        else:
            self.toast(f"Start Menu style → {label} — applied")

    # ── Text scale ────────────────────────────────────────────────────
    def _render_scale(self) -> None:
        _clear_group(self.scale_grp)
        prefs = self.win.prefs
        scale_row = Adw.ActionRow(title="UI scale")
        adj = Gtk.Adjustment(value=prefs.get("font_scale", 1.0),
                             lower=0.85, upper=1.40, step_increment=0.05)
        scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL,
                          adjustment=adj)
        scale.set_size_request(220, -1)
        scale.set_draw_value(True)
        scale.set_value_pos(Gtk.PositionType.RIGHT)
        scale.set_digits(2)
        for v in (0.85, 1.00, 1.15, 1.30):
            scale.add_mark(v, Gtk.PositionType.BOTTOM, None)
        scale.connect("value-changed", self._on_font_scale)
        scale_row.add_suffix(scale)
        self.scale_grp.add(scale_row)

    def _on_font_scale(self, scale: Gtk.Scale) -> None:
        v = round(scale.get_value(), 2)
        self.win.prefs["font_scale"] = v
        save_prefs(self.win.prefs)
        if have("gsettings"):
            sh_async(
                ["gsettings", "set", "org.gnome.desktop.interface",
                 "text-scaling-factor", str(v)],
                lambda r: None, timeout=3)

    # ── Motion ────────────────────────────────────────────────────────
    def _render_motion(self) -> None:
        _clear_group(self.motion_grp)
        prefs = self.win.prefs
        anim_row = Adw.SwitchRow(
            title="Enable Hyprland animations",
            subtitle="Disable for snappier feel on slow GPUs")
        anim_row.set_active(prefs.get("animations", True))
        anim_row.connect("notify::active", self._on_anim_toggle)
        self.motion_grp.add(anim_row)

        reduce_row = Adw.SwitchRow(
            title="Reduce motion (apps)",
            subtitle="gsettings org.gnome.desktop.interface "
                     "enable-animations")
        rc, val, _ = sh(["gsettings", "get",
                         "org.gnome.desktop.interface",
                         "enable-animations"], timeout=2)
        # When animations are *enabled*, reduce-motion is OFF
        currently_anim = "true" in val.lower()
        reduce_row.set_active(not currently_anim)
        reduce_row.connect("notify::active", self._on_reduce_motion)
        self.motion_grp.add(reduce_row)

    def _on_anim_toggle(self, row: Adw.SwitchRow, _pspec) -> None:
        on = row.get_active()
        self.win.prefs["animations"] = on
        save_prefs(self.win.prefs)
        if have("hyprctl"):
            sh_async(["hyprctl", "keyword", "animations:enabled",
                      "1" if on else "0"],
                     lambda r: self.toast(
                         f"animations {'on' if on else 'off'}"))

    def _on_reduce_motion(self, row: Adw.SwitchRow, _pspec) -> None:
        reduce = row.get_active()
        if not have("gsettings"):
            self.toast("gsettings missing")
            return
        sh_async(
            ["gsettings", "set", "org.gnome.desktop.interface",
             "enable-animations", "false" if reduce else "true"],
            lambda r: self.toast(
                f"reduce motion {'on' if reduce else 'off'}"),
            timeout=4)


# ──────────────────────────────────────────────────────────────────────
# Tier B (rev 2026-05-14): Virt / Containers / Kernel / Gaming / Editors
# Each page reads real system state and dispatches real commands; no
# stubs. Helpers live at /usr/local/bin/nyxus-{kernel-switch,
# distrobox-helper}. (nyxus-virt-setup and nyxus-protonup were retired
# 2026-08-22 — TRK-1257 — with the Steam/virt packages, TRK-1252.)
# ──────────────────────────────────────────────────────────────────────
class VirtPage(SectionPage):
    """QEMU/KVM + libvirt + virt-manager front door."""
    KEY = "virt"
    STANDARD_KEYBIND_TOKENS = ["virt-manager"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Open virsh shell",
         "virsh -c qemu:///system",
         "Open",
         lambda: open_terminal(
             "virsh -c qemu:///system", None)),
        ("View libvirtd journal",
         "journalctl -u libvirtd -n 200",
         "Show",
         lambda: open_terminal(
             "journalctl -u libvirtd -n 200 --no-pager", None)),
        ("List all storage pools",
         "virsh pool-list --all",
         "Show",
         lambda: open_terminal(
             "virsh -c qemu:///system pool-list --all", None)),
    ]

    def build(self) -> None:
        # Status — read directly (systemctl / groups / virsh); the
        # nyxus-virt-setup helper is retired (TRK-1257).
        self._status_grp = Adw.PreferencesGroup(
            title="Virtualization status",
            description="libvirtd socket + group membership + default net/pool")
        self.add_group(self._status_grp)
        self._render_status()

        # Setup
        setup = Adw.PreferencesGroup(
            title="Setup",
            description="The QEMU/KVM stack is a Store install (TRK-1252); "
                        "the one-shot helper is retired (TRK-1257)")
        self.add_group(setup)
        # TRK-1257 — the one-shot helper is gone with the stack it set up;
        # the stack itself is a Store install now (TRK-1252). Say so, and
        # leave the manual path in the Advanced rows above.
        setup.add(empty_row(
            "Virtualization is a Store install",
            "Install virt-manager from Store ▸ Recommended; libvirtd is "
            "enabled by its own package hooks (systemctl enable libvirtd.socket)"))
        # Domains
        if have("virsh"):
            dom = Adw.PreferencesGroup(
                title="Virtual machines",
                description="Domains reported by virsh (qemu:///system)")
            self.add_group(dom)
            rc, out, _ = sh(
                ["virsh", "-c", "qemu:///system", "list", "--all",
                 "--name"], timeout=5)
            names = [ln.strip() for ln in (out or "").splitlines()
                     if ln.strip()]
            if names:
                for name in names[:20]:
                    rc2, st, _ = sh(
                        ["virsh", "-c", "qemu:///system",
                         "domstate", name], timeout=3)
                    state = (st or "?").strip() or "?"
                    dom.add(kv_row(name, state))
                    if state == "running":
                        dom.add(action_row(
                            f"Shut down {name}",
                            "ACPI power-button (graceful)",
                            "Shut down",
                            lambda n=name: sh_async(
                                ["virsh", "-c", "qemu:///system",
                                 "shutdown", n],
                                lambda r, nn=n: (
                                    self.toast(
                                        f"shutdown {nn}" if r[0] == 0
                                        else "shutdown failed"),
                                    self.rebuild()),
                                timeout=15),
                            css="nyx-pill-warn"))
                    else:
                        dom.add(action_row(
                            f"Start {name}",
                            "virsh start",
                            "Start",
                            lambda n=name: sh_async(
                                ["virsh", "-c", "qemu:///system",
                                 "start", n],
                                lambda r, nn=n: (
                                    self.toast(
                                        f"started {nn}" if r[0] == 0
                                        else "start failed"),
                                    self.rebuild()),
                                timeout=15),
                            css="nyx-pill-ok"))
            else:
                dom.add(empty_row(
                    "No VMs defined",
                    "Create one in Virt Manager or via virt-install"))

        # Tools
        tools = Adw.PreferencesGroup(title="Tools")
        self.add_group(tools)
        if have("virt-manager"):
            tools.add(action_row(
                "Open Virt Manager",
                "Full GUI for VM creation, snapshots, networking",
                "Launch",
                lambda: fire_and_forget("virt-manager")))
        if have("virt-viewer"):
            tools.add(action_row(
                "Open Virt Viewer",
                "Standalone SPICE/VNC console viewer",
                "Launch",
                lambda: fire_and_forget("virt-viewer")))
        if have("virsh"):
            tools.add(action_row(
                "List domains (virsh list --all)",
                "Show every defined VM via virsh in a terminal",
                "Show",
                lambda: open_terminal(
                    "virsh -c qemu:///system list --all; read -p 'enter to close'",
                    self.win)))

        ok_running = self._libvirt_active()
        self.add_pill(status_pill(
            "ready" if ok_running else "needs setup",
            "ok" if ok_running else "warn"))

    def _libvirt_active(self) -> bool:
        rc, _, _ = sh(["systemctl", "is-active", "libvirtd.socket"], timeout=2)
        return rc == 0

    def _render_status(self) -> None:
        # clear
        child = self._status_grp.get_first_child()
        # Adw.PreferencesGroup wraps rows in a list box; use remove() per row
        rows = []
        # collect rows we added (skip None / non-rows)
        for r in getattr(self, "_status_rows", []):
            self._status_grp.remove(r)
        self._status_rows = []
        # TRK-1257 — derived here, not from the retired helper: the socket
        # state, the group membership and whether virsh exists at all.
        if have("virsh"):
            rc_s, out_s, _ = sh(["systemctl", "is-active", "libvirtd.socket"], timeout=4)
            rc_g, out_g, _ = sh(["id", "-nG"], timeout=4)
            pairs = [
                ("libvirtd.socket", (out_s or "unknown").strip()),
                ("libvirt group", "member" if "libvirt" in (out_g or "").split() else "not a member"),
                ("virsh", "installed"),
            ]
            for k, v in pairs:
                row = kv_row(k, v)
                self._status_grp.add(row)
                self._status_rows.append(row)
        else:
            row = empty_row("libvirt is not installed",
                            "virt-manager + the QEMU/KVM stack are a Store install (TRK-1252)")
            self._status_grp.add(row)
            self._status_rows.append(row)


class ContainersPage(SectionPage):
    """Podman + Distrobox container manager."""
    KEY = "containers"
    STANDARD_KEYBIND_TOKENS = ["distrobox", "podman"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("podman info",
         "Engine + runtime + storage info",
         "Show",
         lambda: open_terminal("podman info | less", None)),
        ("List distrobox containers",
         "distrobox list",
         "Show",
         lambda: open_terminal(
             "distrobox list 2>/dev/null || "
             "echo 'distrobox not installed'", None)),
        ("Prune dangling images",
         "podman image prune -f",
         "Prune",
         lambda: open_terminal("podman image prune -f", None)),
    ]

    def build(self) -> None:
        # Engine status
        eng = Adw.PreferencesGroup(
            title="Engine",
            description="Rootless podman + buildah/skopeo for image build")
        self.add_group(eng)
        for tool in ("podman", "buildah", "skopeo", "distrobox"):
            eng.add(kv_row(tool,
                           "installed" if have(tool) else "missing"))

        # Distrobox
        db = Adw.PreferencesGroup(
            title="Distroboxes",
            description="One-command rootless dev containers "
                        "(via nyxus-distrobox-helper)")
        self.add_group(db)
        if not have("distrobox"):
            db.add(empty_row("distrobox not installed",
                             "Install with `sudo pacman -S distrobox`"))
        else:
            rows = []
            if have("nyxus-distrobox-helper"):
                rc, out, _ = sh(
                    ["nyxus-distrobox-helper", "--json"], timeout=8)
                if rc == 0 and out:
                    try:
                        rows = json.loads(out) or []
                    except Exception:
                        rows = []
            if not rows:
                rc, out, _ = sh(
                    ["distrobox", "list", "--no-color"], timeout=6)
                if rc == 0 and out:
                    for line in out.splitlines():
                        line = line.strip()
                        if not line or line.startswith("ID"):
                            continue
                        parts = [p.strip() for p in line.split("|")]
                        if len(parts) >= 4:
                            rows.append({"name": parts[1],
                                         "status": parts[2],
                                         "image": parts[3]})
            if rows:
                for r in rows:
                    name = r.get("name") if isinstance(r, dict) else r[1]
                    status = (r.get("status") if isinstance(r, dict)
                              else r[2])
                    image = (r.get("image") if isinstance(r, dict)
                             else r[3])
                    db.add(kv_row(name, f"{status} · {image}"))
                    db.add(action_row(
                        f"Enter {name}",
                        "Open an interactive shell in this box",
                        "Enter",
                        lambda n=name: open_terminal(
                            f"distrobox enter {shlex.quote(n)}",
                            self.win)))
                    db.add(action_row(
                        f"Stop {name}",
                        "Stop the container (keeps the box)",
                        "Stop",
                        lambda n=name: sh_async(
                            ["distrobox", "stop", "--yes", n],
                            lambda rr, nn=n: (
                                self.toast(
                                    f"stopped {nn}" if rr[0] == 0
                                    else "stop failed"),
                                self.rebuild()),
                            timeout=30),
                        css="nyx-pill-warn"))
                    db.add(action_row(
                        f"Remove {name}",
                        "distrobox rm — permanent",
                        "Remove",
                        lambda n=name: open_terminal(
                            f"nyxus-distrobox-helper --rm {shlex.quote(n)}; "
                            "read -p 'enter to close'",
                            self.win),
                        css="nyx-pill-warn"))
            else:
                db.add(empty_row("No containers yet",
                                 "Use a quick template below to create one"))

        # Quick create
        quick = Adw.PreferencesGroup(
            title="Quick create",
            description="Curated images — runs in a terminal so you see pull "
                        "progress")
        self.add_group(quick)
        for tpl, label in (
            ("ubuntu", "Ubuntu 24.04"),
            ("fedora", "Fedora latest"),
            ("debian", "Debian stable"),
            ("arch",   "Arch latest"),
            ("kali",   "Kali rolling"),
        ):
            quick.add(action_row(
                label,
                f"Creates 'nyx-{tpl}' via nyxus-distrobox-helper --quick {tpl}",
                "Create",
                lambda t=tpl: open_terminal(
                    f"nyxus-distrobox-helper --quick {t}; read -p 'done. enter to close'",
                    self.win)))

        # Tools
        tools = Adw.PreferencesGroup(title="Tools")
        self.add_group(tools)
        if have("podman"):
            tools.add(action_row(
                "Podman info",
                "Show podman engine info in a terminal",
                "Show",
                lambda: open_terminal(
                    "podman info; read -p 'enter to close'", self.win)))

        self.add_pill(status_pill(
            "ready" if have("podman") else "missing",
            "ok" if have("podman") else "danger"))


class KernelPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Open /etc/default/grub",
         "Boot defaults (admin)",
         "Open",
         lambda: open_terminal(
             "sudo ${EDITOR:-nano} /etc/default/grub", None)),
        ("Regenerate grub.cfg",
         "sudo grub-mkconfig -o /boot/grub/grub.cfg",
         "Run",
         lambda: open_terminal(
             "sudo grub-mkconfig -o /boot/grub/grub.cfg", None)),
        ("Force Kage-Ryu as GRUB default",
         "nyxus-set-grub-default-kage (saved-default flip)",
         "Run",
         lambda: open_terminal(
             "sudo nyxus-set-grub-default-kage; "
             "read -p 'enter to close'", None)),
        ("Show /etc/nyxus-build",
         "Bake tip stamp for this ISO",
         "Show",
         lambda: open_terminal(
             "cat /etc/nyxus-build 2>/dev/null || "
             "echo '(no bake stamp yet — live/dev session)'; "
             "read -p 'enter to close'", None)),
    ]
    """Kage-Ryu (primary) + stock linux (rescue only)."""
    KEY = "kernel"

    def build(self) -> None:
        active = "?"
        try:
            rc, out, _ = sh(["uname", "-r"], timeout=2)
            if rc == 0:
                active = out.strip()
        except Exception as e:
            log.warning("uname: %s", e)

        policy = Adw.PreferencesGroup(
            title="Boot policy",
            description="NYXUS ships Kage-Ryu as the primary kernel. "
                        "Stock linux stays available only as a rescue "
                        "entry if Kage fails to mount the live ISO.")
        self.add_group(policy)
        is_kage = "kage" in active.lower()
        policy.add(kv_row("Running now", active + (
            " · KAGE-RYU" if is_kage else " · stock (rescue)")))
        bake = Path("/etc/nyxus-build")
        if bake.exists():
            try:
                stamp = bake.read_text().strip().splitlines()[0][:72]
            except Exception:
                stamp = "(unreadable)"
            policy.add(kv_row("Bake stamp", stamp))
        else:
            policy.add(kv_row("Bake stamp", "(not present — live/dev)"))

        inst = Adw.PreferencesGroup(
            title="Installed kernels",
            description="Click 'Make default' to set GRUB_DEFAULT and "
                        "regenerate grub.cfg (asks for admin password)")
        self.add_group(inst)
        if not have("nyxus-kernel-switch"):
            inst.add(empty_row("nyxus-kernel-switch missing",
                               "Reinstall the nyxus-scripts package"))
        else:
            rc, out, _ = sh(["nyxus-kernel-switch", "--json"], timeout=4)
            rows = []
            if rc == 0 and out:
                try:
                    data = json.loads(out)
                    rows = data.get("installed", []) or []
                except Exception:
                    rows = []
            if not rows:
                # Fallback: probe pacman directly for the canonical pair.
                for name, role in (("linux-kage-ryu", "primary"),
                                   ("linux", "rescue")):
                    rcp, outp, _ = sh(["pacman", "-Q", name], timeout=3)
                    if rcp == 0 and outp:
                        ver = outp.strip().split(None, 1)[-1]
                        rows.append({"name": name, "version": ver,
                                     "role": role})
            if not rows:
                inst.add(empty_row(
                    "No kernels detected",
                    "Expected linux-kage-ryu (primary) and/or linux (rescue)"))
            for k in rows:
                name = k.get("name", "?")
                ver = k.get("version", "?")
                role = k.get("role") or (
                    "primary" if name == "linux-kage-ryu" else "rescue")
                is_active = (
                    (name == "linux-kage-ryu" and "kage" in active.lower())
                    or (name == "linux" and "kage" not in active.lower()
                        and not any(active.endswith(s)
                                    for s in ("-lts", "-zen", "-hardened")))
                )
                sub = f"{ver} · {role}" + (" · ACTIVE" if is_active else "")
                inst.add(action_row(
                    name, sub,
                    "Make default",
                    lambda n=name: sh_async(
                        ["nyxus-kernel-switch", "--set", n],
                        lambda r, nm=n: self.toast(
                            f"default → {nm} · reboot to apply"
                            if r[0] == 0 else "set failed (admin denied?)"),
                        timeout=45)))

        self.add_pill(status_pill(
            "kage" if is_kage else "stock",
            "ok" if is_kage else "warn"))


class EditorsPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = ["code", "helix", "micro", "nvim", "vim"]
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Show xdg-mime defaults for text/*",
         "Which editor handles each text mimetype",
         "Show",
         lambda: open_terminal(
             "for m in text/plain text/markdown text/html "
             "application/json; do "
             "printf '%s\\t%s\\n' \"$m\" \"$(xdg-mime query default $m)\";"
             " done", None)),
        ("Reset text-editor default",
         "xdg-mime default org.gnome.TextEditor.desktop text/plain",
         "Reset",
         lambda: sh_async(
             ["xdg-mime", "default",
              "org.gnome.TextEditor.desktop", "text/plain"],
             lambda r: None, timeout=3)),
    ]
    """Curated editors bundle: code, helix, micro, gnome-text-editor,
    neovim, vim. Click to launch; long-press to set default for *.txt."""
    KEY = "editors"

    EDITORS = (
        ("code",                "VS Code (OSS)",       "Code editor"),
        ("helix",               "Helix",               "Modal terminal editor"),
        ("nvim",                "Neovim",              "Hyperextensible vim"),
        ("vim",                 "Vim",                 "Classic modal editor"),
        ("micro",               "Micro",               "Beginner-friendly TUI"),
        ("gnome-text-editor",   "GNOME Text Editor",   "Simple GUI editor"),
    )

    def build(self) -> None:
        bundle = Adw.PreferencesGroup(
            title="Editor bundle",
            description="Click 'Launch' to open. Set default below.")
        self.add_group(bundle)
        for binname, label, sub in self.EDITORS:
            present = have(binname)
            bundle.add(action_row(
                label,
                f"{sub}{' · not installed' if not present else ''}",
                "Launch" if present else "Install",
                (lambda b=binname: fire_and_forget(b)) if present
                else (lambda b=binname: install_packages(self.win, b, b))))

        # Default editor for text/* via xdg-mime
        default = Adw.PreferencesGroup(
            title="Default text editor",
            description="Sets text/plain handler via xdg-mime "
                        "(per-user, no admin needed)")
        self.add_group(default)
        cur_default = ""
        try:
            rc, out, _ = sh(["xdg-mime", "query", "default", "text/plain"],
                            timeout=3)
            if rc == 0:
                cur_default = out.strip()
        except Exception as e:
            log.warning("xdg-mime: %s", e)
        default.add(kv_row("Current handler",
                           cur_default or "(none)"))
        for binname, label, _sub in self.EDITORS:
            if not have(binname):
                continue
            desktop = f"{binname}.desktop"
            # GNOME Text Editor uses a different desktop ID
            if binname == "gnome-text-editor":
                desktop = "org.gnome.TextEditor.desktop"
            elif binname == "code":
                desktop = "code-oss.desktop"
            default.add(action_row(
                f"Set {label} as default",
                f"{desktop} · text/plain + markdown + json",
                "Set",
                lambda d=desktop: self._set_editor_default(d)))

        any_present = any(have(b) for b, _, _ in self.EDITORS)
        self.add_pill(status_pill(
            "ready" if any_present else "none installed",
            "ok" if any_present else "warn"))

    def _set_editor_default(self, desktop: str) -> None:
        mimes = ("text/plain", "text/markdown", "application/json",
                 "text/x-python", "text/css", "text/html")

        def _run(i: int = 0) -> None:
            if i >= len(mimes):
                self.toast(f"default → {desktop}")
                self.rebuild()
                return
            sh_async(
                ["xdg-mime", "default", desktop, mimes[i]],
                lambda r, idx=i: (
                    self.toast("xdg-mime failed") if r[0] != 0
                    else _run(idx + 1)),
                timeout=4)

        _run(0)


# ──────────────────────────────────────────────────────────────────────
# Tier C (rev 2026-05-14): USB / Secure Boot+TPM / VPN / DoH / MAC
# Helpers live at /usr/local/bin/nyxus-{usbguard-helper,secboot,vpn,
# doh,mac-randomize}. Every page reads + writes real state; all
# privileged ops go through pkexec.
# ──────────────────────────────────────────────────────────────────────
class UsbPage(SectionPage):
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("View usbguard rules",
         "/etc/usbguard/rules.conf",
         "Show",
         lambda: open_terminal(
             "sudo cat /etc/usbguard/rules.conf 2>/dev/null || "
             "echo '(no rules yet — usbguard not initialised)'",
             None)),
        ("Open usbguard daemon conf",
         "/etc/usbguard/usbguard-daemon.conf",
         "Open",
         lambda: open_terminal(
             "sudo ${EDITOR:-nano} /etc/usbguard/usbguard-daemon.conf",
             None)),
        ("List currently allowed devices",
         "usbguard list-devices",
         "Show",
         lambda: open_terminal(
             "sudo usbguard list-devices", None)),
    ]
    """USB device firewall (usbguard) — permissive default, opt-in lockdown."""
    KEY = "usb_firewall"

    def build(self) -> None:
        if not have("usbguard"):
            grp = Adw.PreferencesGroup(title="usbguard not installed")
            self.add_group(grp)
            grp.add(action_row(
                "Install usbguard",
                "sudo pacman -S usbguard",
                "Install",
                lambda: install_packages(self.win, "usbguard", "usbguard")))
            self.add_pill(status_pill("missing", "danger"))
            return

        # Status
        st = Adw.PreferencesGroup(
            title="Status",
            description="Service + current mode + known devices")
        self.add_group(st)
        rc, out, _ = sh(["nyxus-usbguard-helper", "--json"], timeout=4) \
            if have("nyxus-usbguard-helper") else (1, "", "")
        data = {}
        if rc == 0 and out:
            try: data = json.loads(out)
            except Exception: data = {}
        mode = data.get("mode", "unknown")
        active = data.get("active", "inactive")
        st.add(kv_row("Mode", mode))
        st.add(kv_row("Service", f"{active} ({data.get('enabled','?')})"))
        st.add(kv_row("Known devices", str(data.get("devices", 0))))

        # Service
        svc = Adw.PreferencesGroup(title="Service")
        self.add_group(svc)
        svc.add(action_row(
            "Enable usbguard.service",
            "Starts + enables the daemon (admin password)",
            "Enable",
            lambda: sh_async(["nyxus-usbguard-helper", "--enable"],
                lambda r: self.toast("enabled" if r[0] == 0 else "enable failed"),
                timeout=10),
            css="nyx-pill-ok"))
        svc.add(action_row(
            "Disable usbguard.service",
            "Stops + disables (admin password)",
            "Disable",
            lambda: sh_async(["nyxus-usbguard-helper", "--disable"],
                lambda r: self.toast("disabled" if r[0] == 0 else "disable failed"),
                timeout=10),
            css="nyx-pill-warn"))

        # Mode
        m = Adw.PreferencesGroup(
            title="Mode",
            description="Per user pref, ships permissive — opt in to "
                        "audit/lockdown only when you understand the risk")
        self.add_group(m)
        for mname, msub in (
            ("permissive",
                "All USB devices allowed (default · safe for live install)"),
            ("audit",
                "Apply policy but rules are empty — telemetry only, "
                "nothing blocked"),
            ("lockdown",
                "Allow-list seeded from currently-attached devices · "
                "new devices BLOCKED until you add a rule"),
        ):
            m.add(action_row(
                f"Switch to {mname}", msub,
                "Apply",
                lambda mn=mname: sh_async(
                    ["nyxus-usbguard-helper", "--mode", mn],
                    lambda r, x=mn: self.toast(
                        f"mode → {x}" if r[0] == 0 else "switch failed"),
                    timeout=15),
                css=("nyx-pill-warn" if mname == "lockdown" else "")))

        # Devices — allow/block when daemon is active
        if have("usbguard"):
            dv = Adw.PreferencesGroup(
                title="Known devices",
                description="Allow / Block write temporary rules via "
                            "usbguard (admin). Persistent rules live in "
                            "/etc/usbguard/rules.conf — see Advanced.")
            self.add_group(dv)
            rc, out, _ = sh(["usbguard", "list-devices"], timeout=3)
            shown = 0
            if rc == 0 and out:
                for line in out.splitlines()[:12]:
                    line = line.strip()
                    if not line:
                        continue
                    # Typical: "1: allow id 1d6b:0002 serial ... name ..."
                    parts = line.split(":", 1)
                    if len(parts) != 2:
                        continue
                    did = parts[0].strip()
                    detail = parts[1].strip()
                    dv.add(kv_row(f"#{did}", detail[:90]))
                    if did.isdigit():
                        dv.add(action_row(
                            f"Allow device #{did}",
                            "usbguard allow-device (session)",
                            "Allow",
                            lambda d=did: open_terminal(
                                f"sudo usbguard allow-device {d}; "
                                "read -p 'enter to close'",
                                self.win),
                            css="nyx-pill-ok"))
                        dv.add(action_row(
                            f"Block device #{did}",
                            "usbguard block-device (session)",
                            "Block",
                            lambda d=did: open_terminal(
                                f"sudo usbguard block-device {d}; "
                                "read -p 'enter to close'",
                                self.win),
                            css="nyx-pill-warn"))
                    shown += 1
            if shown == 0:
                dv.add(empty_row("No devices visible",
                                 "(daemon may be inactive — Enable above)"))
            dv.add(action_row(
                "Refresh device list",
                "Rebuild this section",
                "Refresh",
                self.rebuild))

        self.add_pill(status_pill(
            mode,
            "ok" if mode == "permissive"
            else ("warn" if mode == "audit" else "danger")))


# ──────────────────────────────────────────────────────────────────────
# Settings Completeness Standard (rev 2026-05-14) — new pages.
# Every page below ships with the full required-by-policy trio AND a
# real, wired body — no placeholders.
# ──────────────────────────────────────────────────────────────────────


class AssistantPage(SectionPage):
    """NORA — voice & chat assistant page with live local prefs/runtime wiring."""
    KEY = "assistant"
    STANDARD_KEYBIND_TOKENS = ["nyxus-assistant", "nora"]
    STANDARD_RESET_NS = ["assistant"]

    def build(self) -> None:
        prefs = load_prefs().get("assistant", {})
        engine_ok = have("ollama") or have("nyxus-assistant")

        # General
        gen = Adw.PreferencesGroup(
            title="General",
            description="Engine status and global enable")
        self.add_group(gen)
        gen.add(kv_row("Engine",
                       "ollama detected" if have("ollama")
                       else "nyxus-assistant detected" if have("nyxus-assistant")
                       else "no engine installed"))
        sw_en = Adw.SwitchRow(
            title="Enable assistant",
            subtitle="When off, hotkey is ignored and watcher does not run")
        sw_en.set_active(bool(prefs.get("enabled", False)))
        sw_en.connect("notify::active",
                      lambda s, _p: self._set("enabled", s.get_active()))
        gen.add(sw_en)

        # Appearance
        app = Adw.PreferencesGroup(
            title="Appearance",
            description="Position of the assistant overlay")
        self.add_group(app)
        pos_row = Adw.ComboRow(title="Overlay position", subtitle="On screen")
        pos_model = Gtk.StringList()
        for p in ("center", "top-right", "bottom-right",
                  "bottom-left", "top-left"):
            pos_model.append(p)
        pos_row.set_model(pos_model)
        positions = ("center", "top-right", "bottom-right",
                     "bottom-left", "top-left")
        cur_p = str(prefs.get("position", "bottom-right"))
        try:
            pos_row.set_selected(positions.index(cur_p))
        except ValueError:
            pos_row.set_selected(2)
        pos_row.connect(
            "notify::selected",
            lambda r, _p: self._set("position",
                                    positions[r.get_selected()]))
        app.add(pos_row)

        # Behavior
        beh = Adw.PreferencesGroup(
            title="Behavior",
            description="Wake word, model, hotkey")
        self.add_group(beh)
        sw_wake = Adw.SwitchRow(
            title="Wake-word listening",
            subtitle="Always-on microphone for the wake phrase")
        sw_wake.set_active(bool(prefs.get("wake", False)))
        sw_wake.connect("notify::active",
                        lambda s, _p: self._set("wake", s.get_active()))
        beh.add(sw_wake)
        wake_row = Adw.EntryRow(title="Wake phrase")
        wake_row.set_text(str(prefs.get("wake_phrase", "nora")))
        wake_row.connect(
            "notify::text",
            lambda r, _p: self._set("wake_phrase", r.get_text().strip()))
        beh.add(wake_row)
        model_row = Adw.EntryRow(title="LLM model")
        model_row.set_text(str(prefs.get("model", "llama3.2:3b")))
        model_row.connect(
            "notify::text",
            lambda r, _p: self._set("model", r.get_text().strip()))
        beh.add(model_row)

        # Tools
        tools = Adw.PreferencesGroup(title="Tools")
        self.add_group(tools)
        if have("ollama"):
            tools.add(action_row(
                "List installed models",
                "ollama list",
                "Show",
                lambda: open_terminal("ollama list", self.win)))
            tools.add(action_row(
                "Pull default model",
                f"ollama pull {prefs.get('model', 'llama3.2:3b')}",
                "Pull",
                lambda: open_terminal(
                    f"ollama pull {prefs.get('model', 'llama3.2:3b')}",
                    self.win)))
        else:
            tools.add(empty_row(
                "Install ollama for local LLM",
                "pacman -S ollama  (or use the Software Store)"))

        self.add_pill(status_pill(
            "engine ready" if engine_ok else "engine missing",
            "ok" if engine_ok else "warn"))

    def _set(self, k: str, v) -> None:
        cur = load_prefs()
        cur.setdefault("assistant", {})[k] = v
        save_prefs(cur)
        self.toast(f"assistant.{k} → {v}")

    def standard_advanced_rows(self):
        return [
            ("Edit assistant prefs (JSON)",
             "Inspect / hand-edit the saved settings",
             "Open",
             lambda: fire_and_forget(
                 f"xdg-open {Path.home() / '.config/nyxus/settings.json'}")),
            ("View assistant log",
             "~/.cache/nyxus/assistant.log",
             "Open",
             lambda: open_terminal(
                 "tail -n 200 ~/.cache/nyxus/assistant.log "
                 "2>/dev/null || echo 'no log yet'",
                 self.win)),
        ]


# ──────────────────────────────────────────────────────────────────────
# Desktop / shell feature pages (rev 2026-07-24) — master-settings coverage
# for reactive/compositor/session features that previously had no page.
# Each degrades gracefully (have()/empty_row) on systems missing the CLI.
# ──────────────────────────────────────────────────────────────────────


class BarsPage(SectionPage):
    """EWW bar suite — safe relaunch + daemon control + editing."""
    KEY = "bars"
    STANDARD_KEYBIND_TOKENS = ["qs", "quickshell"]
    STANDARD_RESET_NS = ["bars"]
    STANDARD_ADVANCED = [
        ("Edit Quickshell shell", "HORIZON shell.qml", "Open",
         lambda: show_editor(str(Path.home() / ".config/quickshell/shell.qml"))),
        ("Restart Quickshell", "pkill qs", "Restart",
         lambda: fire_and_forget("pkill -x qs")),
    ]

    def build(self) -> None:
        st = Adw.PreferencesGroup(
            title="Quickshell shell",
            description="HORIZON bar, Start menu and flyout. Quickshell is the shell.")
        self.add_group(st)
        rc, _, _ = sh(["pgrep", "-x", "qs"], timeout=2)
        running = (rc == 0)
        st.add(kv_row("Daemon", "running" if running else "stopped"))
        st.add(action_row(
            "Restart Quickshell",
            "pkill qs — relaunch from the session if needed",
            "Restart",
            lambda: (fire_and_forget("pkill -x qs"),
                     self.toast("restarting Quickshell…")),
            css="nyx-pill-ok"))
        self.add_pill(status_pill("up" if running else "down",
                                  "ok" if running else "warn"))


class ReactiveFxPage(SectionPage):
    """Audio/mood-reactive layer: mood, beat, tint, supernova."""
    KEY = "reactive"
    STANDARD_KEYBIND_TOKENS = []
    STANDARD_RESET_NS = []
    STANDARD_ADVANCED = [
        ("Edit reactive shard",
         "~/.config/hypr/conf.d/nyxus-reactive.conf", "Edit",
         lambda: show_editor(
             "~/.config/hypr/conf.d/nyxus-reactive.conf", None,
             title="nyxus-reactive.conf")),
        ("Show sense bus", "~/.config/nyxus/sense.json", "Show",
         lambda: show_output(
             "Sense bus",
             "cat ~/.config/nyxus/sense.json 2>/dev/null || "
             "echo '(no sense bus yet)'", None)),
    ]

    def build(self) -> None:
        g = Adw.PreferencesGroup(
            title="Reactive layer",
            description="Border colour (tint), border angle (beat), event "
                        "pulses and cava→wall FX driven by the nyxus-sense "
                        "bus. Coexistence contract: tintd=colour, "
                        "beatd=angle, pulsed=events, wall-fx=cava→mpv.")
        self.add_group(g)
        for name, proc in (("Mood Engine", "nyxus-mood"),
                           ("Machine Whispers", "nyxus-beatd"),
                           ("Tint", "nyxus-tintd"),
                           ("Pulse", "nyxus-pulsed"),
                           ("Supernova", "nyxus-supernova")):
            rc, _, _ = sh(["pgrep", "-f", proc], timeout=2)
            state = ("active" if rc == 0
                     else ("installed" if have(proc) else "missing"))
            g.add(kv_row(name, state))
        self.add_pill(status_pill("reactive", "ok"))


# ── Mission Control and Session Modes retired, 2026-08-05 ──────────────────
# Both pages were built against binaries that the fork stripped with the
# security stack and that ship nowhere in Suxyn: `nyxus-mission-control-toggle`
# (plus the `nyxus-missiond.service` unit, which was never copied either), and
# `nyxus-hacker-mode` / `nyxus-ghost` / `nyxus-panic`. Every one of them was
# still in the first-login launcher allowlist, so gate 13pg — which had never
# actually run — could not say so.
#
# They were not silently broken: each guarded its action behind `have(...)`
# and fell back to an `empty_row` reading "… missing / Reinstall the
# nyxus-scripts package". That is worse than absent. It is a control panel
# telling a non-technical user to reinstall a package to get Hacker Mode,
# Ghost Mode and PANIC lockdown — three features of the OTHER product, which
# this build removed on purpose and is never getting back. Following that
# advice cannot work; the scripts do not exist to be reinstalled.
#
# The Reset/Advanced rows went with them: the "Edit mission shard" row opened
# ~/.config/hypr/conf.d/nyxus-hyprland-mission.conf, which is not in the skel
# either. Removed rather than repaired, per the no-dead-ends rule.


# ══════════════════════════════════════════════════════════════════════
# SPEC_NYXUS_APP_SUITE §3.2 — a dedicated, themed sub-section per app
# 2026-08-11 · Agent U
#
# §3.1 gave every app its own settings panel. §3.2 is the other half:
# "Each app also exposes its configuration hooks to NYXUS Settings, which
# gets a dedicated, themed sub-section per app for global preferences,
# background permissions and startup behaviour."
#
# ── THE ONE RULE THIS BLOCK EXISTS TO OBEY ──────────────────────────────
# There is ONE store for app preferences: ~/.config/nyxus/app-prefs.json,
# keyed by app, reached only through nyxus_appkit.load_prefs/save_prefs.
# Nothing below opens a config file of its own and nothing below reads an
# app's private config (weather.json, calc.json, clipboard-pins.json).
#
# That is not tidiness. This repo has shipped a fault three times —
# WIP-316, WIP-321, WIP-323 — whose entire shape was "this config has
# three copies and only one of them is read". If Master Settings wrote
# anywhere else, this page and the app's own panel would silently
# disagree, and the user would change a setting that does nothing.
#
# The specs themselves live in nyxus_app_specs, which nyxus_chrome ALSO
# reads when it installs each app's own panel. One declaration, two
# surfaces: adding a preference is a one-file change and the two surfaces
# cannot drift apart, because there is only one of them.
#
# ── THE KEY IS NOT THE APP NAME ─────────────────────────────────────────
# install_chrome passes `state_key=page_key.lstrip("_")`, and install_appkit
# only falls back to the lowercased app name when no state_key is given.
# So Settings is keyed `home`, System Monitor `sysmon`. nyxus_app_specs
# carries the real keys and gate 13uq re-derives them from the app sources.
# ══════════════════════════════════════════════════════════════════════

AUTOSTART_DIR = Path(os.path.expanduser("~/.config/autostart"))

#: Marker key written into every autostart entry this page creates. An
#: entry without it was put there by the user or another tool, and we do
#: not delete other people's files.
AUTOSTART_MARKER = "X-NYXUS-Autostart"


def _desktop_dirs() -> List[Path]:
    """Every directory that may hold an app's shipped .desktop entry."""
    dirs = [Path(os.path.expanduser("~/.local/share/applications"))]
    raw = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    for d in raw.split(":"):
        if d.strip():
            dirs.append(Path(d.strip()) / "applications")
    return dirs


def find_desktop_entry(app_title: str) -> Optional[Path]:
    """The .desktop file whose `Name=` is exactly `app_title`.

    Matched by Name rather than filename on purpose: gate 13q13 already
    pins the roster by Name, and the filenames do not follow one rule
    (`nyxus-files.desktop` runs `nyxus files`). Comment lines are stripped
    first — a `#` line mentioning a Name would otherwise match, which is
    the "a gate you can satisfy with a comment" trap in AGENTS.md wearing
    different clothes.
    """
    for d in _desktop_dirs():
        try:
            entries = sorted(d.glob("*.desktop"))
        except OSError:
            continue
        for f in entries:
            try:
                text = f.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            body = "\n".join(l.strip() for l in text.splitlines()
                             if not l.strip().startswith("#"))
            m = re.search(r"^Name\s*=\s*(.+)$", body, re.M)
            if m and m.group(1).strip() == app_title:
                return f
    return None


def autostart_file(app_key: str) -> Path:
    return AUTOSTART_DIR / f"nyxus-app-{app_key}.desktop"


def autostart_enabled(app_key: str) -> bool:
    """Disk truth, not the stored preference.

    The file is what the session actually reads at login, so the switch
    reflects the file. A preference that says "on" while no entry exists
    is a lie, and this build has already shipped the reverse of it
    (`udiskie` installed and never launched, HANDOFF's "a capability needs
    a package AND something that starts it").
    """
    p = autostart_file(app_key)
    try:
        if not p.is_file():
            return False
        text = p.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return False
    if re.search(r"^Hidden\s*=\s*true\s*$", text, re.M | re.I):
        return False
    return True


def set_autostart(app_key: str, app_title: str, on: bool) -> Tuple[bool, str]:
    """Create or remove this app's autostart entry. Returns (ok, message).

    The entry is a COPY of the shipped .desktop with two changes:

      * `Exec=` is prefixed with `env NYXUS_AUTOSTART=1`, which is how
        nyxus_chrome tells a login launch from one the person made — the
        "start hidden" preference is meaningless on a window somebody
        opened deliberately.
      * a `X-NYXUS-Autostart=<key>` marker, so removal only ever deletes a
        file this page wrote.

    A copy rather than a symlink because the Exec line has to change; a
    symlink would autostart the app without the marker and "start hidden"
    would never fire.
    """
    dest = autostart_file(app_key)
    if not on:
        try:
            if not dest.exists():
                return True, "not set to start automatically"
            text = dest.read_text(encoding="utf-8", errors="replace")
            if AUTOSTART_MARKER not in text:
                return (False,
                        f"{dest.name} was not written by Settings — "
                        f"leaving it alone")
            dest.unlink()
            return True, "will no longer start automatically"
        except OSError as e:
            return False, f"could not remove the autostart entry: {e}"

    src = find_desktop_entry(app_title)
    if src is None:
        return (False,
                f"no installed .desktop entry is named {app_title!r}, so "
                f"there is nothing to start")
    try:
        lines = src.read_text(encoding="utf-8",
                              errors="replace").splitlines()
    except OSError as e:
        return False, f"could not read {src.name}: {e}"

    out: List[str] = []
    saw_exec = False
    for line in lines:
        s = line.strip()
        if s.startswith("Exec=") and not saw_exec:
            saw_exec = True
            cmd = s[len("Exec="):].strip()
            # Field codes (%F, %U, %f) expect a file the launcher passes.
            # At login there is none, and some launchers pass the literal
            # token through, which the app then tries to open.
            cmd = re.sub(r"\s*%[fFuUdDnNickvm]", "", cmd).strip()
            out.append(f"Exec=env NYXUS_AUTOSTART=1 {cmd}")
            continue
        if s.startswith(("Hidden=", "X-GNOME-Autostart-enabled=",
                         AUTOSTART_MARKER + "=")):
            continue
        out.append(line)
    if not saw_exec:
        return False, f"{src.name} has no Exec line"
    out.append("X-GNOME-Autostart-enabled=true")
    out.append(f"{AUTOSTART_MARKER}={app_key}")

    body = "\n".join(out).rstrip() + "\n"
    try:
        AUTOSTART_DIR.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_suffix(".desktop.tmp")
        tmp.write_text(body, encoding="utf-8")
        os.replace(tmp, dest)
    except OSError as e:
        return False, f"could not write the autostart entry: {e}"
    return True, "will start when the desktop starts"


def _no_scramble(widget) -> None:
    """Mark every Gtk.Label under `widget` exempt from the hover-scramble.

    nyxus_chrome rewrites EVERY eligible Gtk.Label with random characters
    for ~500 ms on hover, and its only opt-out is the `.nyx-no-scramble`
    class on the label itself. A control showing a live value must not be
    scrambled: WIP-335 is the Calculator evaluating its own hover effect
    and printing 2.7182818285 from an empty expression. Nothing here reads
    its own labels back, so no value can be corrupted — but a spin button
    reading `M#w{` where a number was is still wrong, and these rows are
    made of live values.
    """
    try:
        if isinstance(widget, Gtk.Label):
            widget.add_css_class("nyx-no-scramble")
        child = widget.get_first_child()
        while child is not None:
            _no_scramble(child)
            child = child.get_next_sibling()
    except Exception:
        pass


# Map section.key → page class.
# ── WIP-651 phase 1 · GROUP 1 (devices & hardware) ───────────────────
# The 14 device/hardware page classes live in
# nyxus_settings_pages_devices.py now (split + kit restyle in one pass,
# the owner's ruling). This file keeps the registry, the chassis and the
# shared helpers; the pages module binds back to them at import time, so
# there is exactly one copy of everything (CLAUDE.md's rule).
#
# Guarded like the _KIT import above, and for the same reason: a stale
# ~/.nyxus farm seeded before the split lacks the symlink, and a
# Settings where 14 sections say honestly "this module is missing"
# beats a Settings that never opens. The stub is DEGRADATION ONLY.
try:
    import nyxus_settings_pages_devices as _PAGES_DEVICES
except Exception as _pages_dev_err:  # pragma: no cover — stale farm only
    _PAGES_DEVICES = None
    log.error("devices pages module unavailable: %s", _pages_dev_err)

if _PAGES_DEVICES is not None:
    DisplayPage        = _PAGES_DEVICES.DisplayPage
    SoundPage          = _PAGES_DEVICES.SoundPage
    DateTimePage       = _PAGES_DEVICES.DateTimePage
    ColorPage          = _PAGES_DEVICES.ColorPage
    KeyboardPage       = _PAGES_DEVICES.KeyboardPage
    MousePage          = _PAGES_DEVICES.MousePage
    NetworkPage        = _PAGES_DEVICES.NetworkPage
    BluetoothPage      = _PAGES_DEVICES.BluetoothPage
    PrintersPage       = _PAGES_DEVICES.PrintersPage
    CamerasMicsPage    = _PAGES_DEVICES.CamerasMicsPage
    ControllersPage    = _PAGES_DEVICES.ControllersPage
    AboutPage          = _PAGES_DEVICES.AboutPage
    GamingPage         = _PAGES_DEVICES.GamingPage
    ScreenRecorderPage = _PAGES_DEVICES.ScreenRecorderPage
else:
    class _MissingDevicesPage(SectionPage):
        """Degradation only — never a second copy of any page."""
        STANDARD_KEYBIND_TOKENS: Optional[List[str]] = []

        def build(self) -> None:
            grp = Adw.PreferencesGroup(title="This section could not load")
            grp.add(Adw.ActionRow(
                title="nyxus_settings_pages_devices.py is missing",
                subtitle="The device & hardware pages ship in that module "
                         "— refresh ~/.nyxus or reinstall the NYXUS apps"))
            self.add_group(grp)

    DisplayPage = SoundPage = DateTimePage = ColorPage = KeyboardPage \
        = MousePage = NetworkPage = BluetoothPage = PrintersPage \
        = CamerasMicsPage = ControllersPage = AboutPage = GamingPage \
        = ScreenRecorderPage = _MissingDevicesPage

# ── WIP-651 phase 1, group 2 (System & security) ──────────────────────
# The 13 System & security page classes moved whole to
# nyxus_settings_pages_system.py (the owner-ordered big-file split),
# rebuilt there on the layout kit. Imported here so PAGE_CLASSES stays
# the one registry. The fallback loader covers the one real failure
# mode: a stale ~/.nyxus symlink farm seeded before the split existed —
# the real file always sits next to this one's resolved location.
try:
    from nyxus_settings_pages_system import (
        PowerPage, PrivacyPage, AppsPage, StoragePage, UpdatesPage,
        AppPermissionsPage, UsersPage, SecurityPage, SecBootPage,
        VpnPage, DohPage, MacRandomPage, FirewallPage,
    )
except Exception:  # pragma: no cover — stale farm only
    import importlib.util as _ilu
    _pages_path = Path(__file__).resolve().parent         / "nyxus_settings_pages_system.py"
    _spec = _ilu.spec_from_file_location(
        "nyxus_settings_pages_system", _pages_path)
    _pages = _ilu.module_from_spec(_spec)
    sys.modules["nyxus_settings_pages_system"] = _pages
    _spec.loader.exec_module(_pages)
    PowerPage = _pages.PowerPage
    PrivacyPage = _pages.PrivacyPage
    AppsPage = _pages.AppsPage
    StoragePage = _pages.StoragePage
    UpdatesPage = _pages.UpdatesPage
    AppPermissionsPage = _pages.AppPermissionsPage
    UsersPage = _pages.UsersPage
    SecurityPage = _pages.SecurityPage
    SecBootPage = _pages.SecBootPage
    VpnPage = _pages.VpnPage
    DohPage = _pages.DohPage
    MacRandomPage = _pages.MacRandomPage
    FirewallPage = _pages.FirewallPage

# ── WIP-651 phase 1 · GROUP 3 (Personal / identity / apps) ───────────
# The 20 Personal / identity / app-roster page classes — plus the one
# AppSettingsPage that serves all 19 nyxapp_* sections — live in
# nyxus_settings_pages_personal.py now (split + kit restyle in one
# pass, the owner's ruling; carve + contract in
# docs/BRIEF_AGENT_BE_2026-08-15.md). This file keeps the registry, the
# chassis and the shared helpers; the pages module binds back to them
# at import time, so there is exactly one copy of everything
# (CLAUDE.md's rule). Guarded like the _KIT import above, and for the
# same reason: a stale ~/.nyxus farm seeded before the split lacks the
# symlink, and a Settings where these sections say honestly "this
# module is missing" beats a Settings that never opens. The stub is
# DEGRADATION ONLY.
try:
    import nyxus_settings_pages_personal as _PAGES_PERSONAL
except Exception as _pages_per_err:  # pragma: no cover — stale farm only
    _PAGES_PERSONAL = None
    log.error("personal pages module unavailable: %s", _pages_per_err)

if _PAGES_PERSONAL is not None:
    NotificationsPage    = _PAGES_PERSONAL.NotificationsPage
    AccessibilityPage    = _PAGES_PERSONAL.AccessibilityPage
    ParentalControlsPage = _PAGES_PERSONAL.ParentalControlsPage
    AccountPage          = _PAGES_PERSONAL.AccountPage
    BackupPage           = _PAGES_PERSONAL.BackupPage
    SyncPage             = _PAGES_PERSONAL.SyncPage
    DropPage             = _PAGES_PERSONAL.DropPage
    LanguagePage         = _PAGES_PERSONAL.LanguagePage
    DockPage             = _PAGES_PERSONAL.DockPage
    WallpaperStudioPage  = _PAGES_PERSONAL.WallpaperStudioPage
    ThemePacksPage       = _PAGES_PERSONAL.ThemePacksPage
    ClipboardPage        = _PAGES_PERSONAL.ClipboardPage
    WelcomePage          = _PAGES_PERSONAL.WelcomePage
    LoginScreenPage      = _PAGES_PERSONAL.LoginScreenPage
    PlymouthPage         = _PAGES_PERSONAL.PlymouthPage
    SoundsPage           = _PAGES_PERSONAL.SoundsPage
    CompositorPage       = _PAGES_PERSONAL.CompositorPage
    LiveWallpaperPage    = _PAGES_PERSONAL.LiveWallpaperPage
    ScreenLockPage       = _PAGES_PERSONAL.ScreenLockPage
    IdleSaverPage        = _PAGES_PERSONAL.IdleSaverPage
    AppSettingsPage      = _PAGES_PERSONAL.AppSettingsPage
else:
    class _MissingPersonalPage(SectionPage):
        """Degradation only — never a second copy of any page."""
        STANDARD_KEYBIND_TOKENS: Optional[List[str]] = []

        def build(self) -> None:
            grp = Adw.PreferencesGroup(title="This section could not load")
            grp.add(Adw.ActionRow(
                title="nyxus_settings_pages_personal.py is missing",
                subtitle="The Personal & app pages ship in that module "
                         "— refresh ~/.nyxus or reinstall the NYXUS apps"))
            self.add_group(grp)

    NotificationsPage = AccessibilityPage = ParentalControlsPage \
        = AccountPage = BackupPage = SyncPage = DropPage = LanguagePage \
        = DockPage = WallpaperStudioPage = ThemePacksPage = ClipboardPage \
        = WelcomePage = LoginScreenPage = PlymouthPage = SoundsPage \
        = CompositorPage = LiveWallpaperPage = ScreenLockPage \
        = IdleSaverPage = AppSettingsPage = _MissingPersonalPage


PAGE_CLASSES = {
    "appearance":    AppearancePage,
    "network":       NetworkPage,
    "bluetooth":     BluetoothPage,
    "printers":      PrintersPage,
    "cameras_mics":  CamerasMicsPage,
    "controllers":   ControllersPage,
    "color":         ColorPage,
    "display":       DisplayPage,
    "sound":         SoundPage,
    "power":         PowerPage,
    "notifications": NotificationsPage,
    "datetime":      DateTimePage,
    "keyboard":      KeyboardPage,
    "mouse":         MousePage,
    "privacy":       PrivacyPage,
    "apps":          AppsPage,
    "storage":       StoragePage,
    "updates":       UpdatesPage,
    "accessibility": AccessibilityPage,
    "account":       AccountPage,
    "users":         UsersPage,
    "about":         AboutPage,
    "backup":        BackupPage,
    "sync":          SyncPage,
    "drop":          DropPage,
    "security":      SecurityPage,
    "parental":      ParentalControlsPage,
    "app_perms":     AppPermissionsPage,
    "language":      LanguagePage,
    # Tier B (rev 2026-05-14)
    "virt":          VirtPage,
    "containers":    ContainersPage,
    "kernel":        KernelPage,
    "gaming":        GamingPage,
    "editors":       EditorsPage,
    # Tier C (rev 2026-05-14)
    "usb_firewall":  UsbPage,
    "secboot":       SecBootPage,
    "vpn":           VpnPage,
    "doh":           DohPage,
    "mac_random":    MacRandomPage,
    # Settings Completeness Standard (rev 2026-05-14) new pages
    "dock":          DockPage,
    "wallpaper":     WallpaperStudioPage,
    "themepacks":    ThemePacksPage,
    "clipboard":     ClipboardPage,
    "record":        ScreenRecorderPage,
    "assistant":     AssistantPage,
    # Tier 1 — Brand (rev 2026-05-14)
    "welcome":       WelcomePage,
    "loginscreen":   LoginScreenPage,
    "plymouth":      PlymouthPage,
    "sounds":        SoundsPage,
    # Desktop / shell feature coverage (rev 2026-07-24)
    "compositor":    CompositorPage,
    "bars":          BarsPage,
    "livewallpaper": LiveWallpaperPage,
    "screenlock":    ScreenLockPage,
    "idle":          IdleSaverPage,
    "reactive":      ReactiveFxPage,
    "firewall":      FirewallPage,
}

# SPEC §3.2 — every app sub-section is served by the SAME class. It reads
# its identity out of the SectionDef it is handed, so nineteen pages need
# one implementation and there is no per-app copy to forget a fix in.
#
# ⚠ _show_section falls back to `AboutPage` for any key that is missing
# here, which would silently render the About page under an app's name
# rather than fail — so this registration is what makes the sections real.
# Gate 13uq checks a roster app is never left to that fallback.
if APP_SPECS is not None:
    for _a in APP_SPECS.APPS:
        PAGE_CLASSES[NYXAPP_PREFIX + _a.key] = AppSettingsPage


# ──────────────────────────────────────────────────────────────────────
# Sidebar row widget — glyph + title + subtitle.
# ──────────────────────────────────────────────────────────────────────
class SidebarRow(Gtk.ListBoxRow):
    def __init__(self, section: SectionDef):
        super().__init__()
        self.section = section
        self.add_css_class("nyx-section-row")

        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        glyph = Gtk.Label(label=GLYPHS.get(section.glyph, ""))
        glyph.add_css_class("nyx-section-glyph")
        glyph.set_valign(Gtk.Align.CENTER)
        box.append(glyph)

        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        title = Gtk.Label(label=section.title)
        title.set_halign(Gtk.Align.START)
        title.set_xalign(0.0)
        title.add_css_class("body")
        text.append(title)
        sub = Gtk.Label(label=section.subtitle)
        sub.set_halign(Gtk.Align.START)
        sub.set_xalign(0.0)
        sub.add_css_class("subtitle")
        sub.set_ellipsize(3)  # PANGO_ELLIPSIZE_END
        text.append(sub)
        text.set_hexpand(True)
        box.append(text)

        self.set_child(box)


# ──────────────────────────────────────────────────────────────────────
# Main window
# ──────────────────────────────────────────────────────────────────────
class SettingsWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title=APP_NAME)
        self.set_default_size(WIN_W, WIN_H)
        self.prefs = load_prefs()
        self._pages: dict = {}
        self._current_key: Optional[str] = None
        # Register as the target for in-app detail navigation so module-level
        # helpers (show_output / show_editor / the forms) push pages here
        # instead of opening a second window.
        global _ACTIVE_SETTINGS_WINDOW
        _ACTIVE_SETTINGS_WINDOW = self
        # WIP-104: None = Level 1 (Home). A category name filters the sidebar
        # to that category, Windows-10 style. Search always overrides it.
        self._category_filter: Optional[str] = None
        self._build_layout()
        # ── the glass, finally ───────────────────────────────────────────
        # 2026-08-10 (L), on the owner's report that Settings "doesn't look
        # like that when I open it" next to the Start Menu and the other
        # apps. It was the last GTK surface still opaque, and the reason is
        # written at the top of this file: WIP-18 left five nyxus_settings*
        # modules off the shared chrome on 08-05 because another agent was
        # live in here — "that agent is long done", and nobody came back.
        #
        # The import hook at the top only installs CHROME_CSS. It is
        # install_chrome() that marks the window transparent, which is what
        # lets Hyprland's layer blur reach it — that transparency IS the
        # frosted glass every sibling app has. nyxus_control.py has called
        # this since it was written (`page_key="_control"`); Settings never
        # did, so it sat as a flat opaque slab in the middle of a build
        # where everything else reads as glass.
        #
        # Wrapped for the same reason the import is: an unthemed Settings
        # beats no Settings on a system where nyxus_chrome is missing.
        try:
            from nyxus_chrome import install_chrome as _nyx_install_chrome
            _nyx_install_chrome(self, page_key="_home")
        except Exception as _e:  # pragma: no cover
            import logging as _ll
            _ll.getLogger("nyxus").debug("install_chrome: %s", _e)
        # Level 1 is what opens by default (the single biggest difference
        # from the old flat-sidebar shape). Deep links from the CLI skip
        # Home via navigate_to_section() right after activation.
        self._go_home(animate=False)
        # Stop ALL live-polling timeouts when the window closes; without
        # this, sh_async threads + GLib.timeouts on the Network and
        # Bluetooth pages keep firing until the process exits.
        self.connect("close-request", self._on_close)

    def _on_close(self, _w) -> bool:
        global _ACTIVE_SETTINGS_WINDOW
        if _ACTIVE_SETTINGS_WINDOW is self:
            _ACTIVE_SETTINGS_WINDOW = None
        for page in self._pages.values():
            if isinstance(page, SectionPage):
                page.stop_refresh()
        return False  # allow close

    def navigate_to_section(self, key: str) -> bool:
        if key in SECTIONS_BY_KEY:
            # Deep links skip Level 1 but land INSIDE their category, so the
            # sidebar shows where you are (spec §4.5).
            self._category_filter = SECTIONS_BY_KEY[key].category or None
            self.listbox.invalidate_filter()
            self.listbox.invalidate_headers()
            self._select_key(key)
            return True
        return False

    # ── In-app detail navigation (Back button, never a new window) ──────
    def push_page(self, title, child, *, subtitle: str = "", header_end=None):
        """Push `child` as a detail page onto the content-side navigation
        stack. Adw.NavigationView draws the Back button automatically, so a
        setting's output/editor/form opens INSIDE Settings, Windows-style."""
        page = Adw.NavigationPage()
        page.set_title(title or "Details")
        toolbar = Adw.ToolbarView()
        hb = Adw.HeaderBar()
        hb.set_decoration_layout(":minimize,maximize,close")
        if subtitle:
            hb.set_title_widget(
                Adw.WindowTitle(title=title or "", subtitle=subtitle))
        for b in (header_end or []):
            hb.pack_end(b)
        toolbar.add_top_bar(hb)
        try:
            child.set_vexpand(True)
        except Exception:
            pass
        toolbar.set_content(child)
        page.set_child(toolbar)
        self.nav_view.push(page)
        return page

    def pop_page(self, *_a) -> None:
        try:
            self.nav_view.pop()
        except Exception:
            pass

    # ── layout ────────────────────────────────────────────────────────
    def _build_layout(self) -> None:
        split = Adw.NavigationSplitView()
        split.set_max_sidebar_width(320)
        split.set_min_sidebar_width(280)
        split.set_sidebar_width_fraction(0.27)

        # Sidebar
        sidebar_page = Adw.NavigationPage()
        sidebar_page.set_title(APP_NAME)
        sidebar_outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        sidebar_outer.add_css_class("nyx-sidebar")

        header = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        header.add_css_class("nyx-sidebar-header")
        home_btn = Gtk.Button()
        home_btn.set_child(Gtk.Label(label="\u2039 Home", xalign=0.0))
        home_btn.add_css_class("nyx-home-btn")
        home_btn.add_css_class("flat")
        home_btn.set_halign(Gtk.Align.START)
        home_btn.connect("clicked", lambda *_: self._go_home())
        header.append(home_btn)
        title = Gtk.Label(label="NYXUS Settings")
        title.add_css_class("nyx-sidebar-title")
        title.set_halign(Gtk.Align.START)
        header.append(title)
        rev = Gtk.Label(label=APP_REV)
        rev.add_css_class("nyx-sidebar-rev")
        rev.set_halign(Gtk.Align.START)
        header.append(rev)
        sidebar_outer.append(header)

        # Search
        self.search = Gtk.SearchEntry()
        self.search.add_css_class("nyx-search")
        self.search.set_placeholder_text("Search settings…   (Ctrl + F)")
        self.search.connect("search-changed", self._on_search)
        sidebar_outer.append(self.search)
        # Live match counter — hidden when search box is empty
        self.search_count = Gtk.Label(label="", xalign=0.0)
        self.search_count.add_css_class("nyx-search-count")
        self.search_count.set_visible(False)
        sidebar_outer.append(self.search_count)

        # List
        self.listbox = Gtk.ListBox()
        self.listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.listbox.add_css_class("background")
        self.listbox.connect("row-selected", self._on_row_selected)
        self.listbox.set_filter_func(self._filter_row)
        # Category headers — Mac System Settings style group dividers
        self.listbox.set_header_func(self._sidebar_header_func)
        for s in SECTIONS:
            self.listbox.append(SidebarRow(s))

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)
        scroll.set_child(self.listbox)
        sidebar_outer.append(scroll)
        sidebar_page.set_child(sidebar_outer)
        split.set_sidebar(sidebar_page)

        # Content — an in-app navigation stack. The section itself is the
        # root page; detail views (command output, config editors, forms,
        # device testers) push OVER it with a Back button, so nothing ever
        # opens a second top-level window.
        self.content_stack = Gtk.Stack()
        # Motion is orientation: level changes slide in the direction of
        # travel (forward left, back right) so the hierarchy is felt.
        self.content_stack.set_transition_type(
            Gtk.StackTransitionType.SLIDE_LEFT)
        self.content_stack.set_transition_duration(180)
        self.content_stack.add_named(self._build_home(), "__home__")

        # Real window chrome: a header bar carrying the live section title and
        # the minimize / maximize / close controls, so Settings looks and
        # behaves like a first-class app window (not a chrome-less panel).
        root_toolbar = Adw.ToolbarView()
        root_header = Adw.HeaderBar()
        root_header.set_decoration_layout(":minimize,maximize,close")
        self._root_title = Adw.WindowTitle(title=APP_NAME, subtitle="")
        root_header.set_title_widget(self._root_title)
        root_toolbar.add_top_bar(root_header)
        root_toolbar.set_content(self.content_stack)

        self._nav_root = Adw.NavigationPage()
        self._nav_root.set_title(APP_NAME)
        self._nav_root.set_tag("root")
        self._nav_root.set_child(root_toolbar)

        self.nav_view = Adw.NavigationView()
        self.nav_view.add(self._nav_root)

        self.content_page = Adw.NavigationPage()
        self.content_page.set_title("")
        self.content_page.set_child(self.nav_view)
        split.set_content(self.content_page)

        # Toast overlay wraps the whole window
        self.toast_overlay = Adw.ToastOverlay()
        self.toast_overlay.set_child(split)
        self.set_content(self.toast_overlay)

        # ── Window-level keyboard shortcuts ──────────────────────────
        # Ctrl+F  → focus search · Esc → clear search & focus sidebar
        # Ctrl+L  → focus sidebar list · Ctrl+W/Q → close window
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._on_window_key)
        self.add_controller(kc)

    # ── Level 1 · Home (WIP-104 shape → WIP-651 flagship dashboard) ───
    def _build_home(self) -> Gtk.Widget:
        """Level 1. The WIP-651 flagship: Home is the glanceable
        dashboard (nyxus_settings_pages_home) — a status strip of real
        protection/updates/restore-point/vitals states over the category
        cards, kit-built, refreshed only on page map. The pre-651 tile
        grid below survives ONLY as the degradation path for a stale
        ~/.nyxus farm seeded before the module existed (the same failure
        mode every other pages module guards), so Settings still opens a
        Home even then — degradation, never a second copy of the layout."""
        try:
            try:
                import nyxus_settings_pages_home as _PAGES_HOME
            except Exception:  # stale farm — the real file sits beside us
                import importlib.util as _ilu
                _home_path = Path(__file__).resolve().parent \
                    / "nyxus_settings_pages_home.py"
                _spec = _ilu.spec_from_file_location(
                    "nyxus_settings_pages_home", _home_path)
                _PAGES_HOME = _ilu.module_from_spec(_spec)
                sys.modules["nyxus_settings_pages_home"] = _PAGES_HOME
                _spec.loader.exec_module(_PAGES_HOME)
            return _PAGES_HOME.build_home(self)
        except Exception as e:  # pragma: no cover — degradation only
            log.warning("home dashboard unavailable (%s) — legacy tiles", e)
        # ── degradation only: the pre-WIP-651 category tiles ──────────
        # Categories and counts are DERIVED from SECTIONS — never a
        # hardcoded list — so a section added to a new category appears
        # here without anyone remembering to update Home.
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.add_css_class("nyx-home")
        hero = Gtk.Label(label="NYXUS Settings")
        hero.add_css_class("nyx-home-hero")
        hero.set_halign(Gtk.Align.CENTER)
        outer.append(hero)
        sub = Gtk.Label(label="Pick a category, or just start typing to search")
        sub.add_css_class("nyx-home-sub")
        sub.set_halign(Gtk.Align.CENTER)
        outer.append(sub)

        flow = Gtk.FlowBox()
        flow.set_valign(Gtk.Align.START)
        flow.set_halign(Gtk.Align.CENTER)
        flow.set_max_children_per_line(3)
        flow.set_min_children_per_line(2)
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        flow.set_row_spacing(18)
        flow.set_column_spacing(18)
        flow.add_css_class("nyx-home-grid")

        cats: list = []
        first_glyph: dict = {}
        counts: dict = {}
        for sec in SECTIONS:
            cat = sec.category or "Other"
            if cat not in counts:
                cats.append(cat)
                counts[cat] = 0
                first_glyph[cat] = sec.glyph
            counts[cat] += 1
        for cat in cats:
            tile = Gtk.Button()
            tile.add_css_class("nyx-home-tile")
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            g = Gtk.Label(label=GLYPHS.get(first_glyph[cat], "\u25c6"))
            g.add_css_class("nyx-home-glyph")
            g.set_halign(Gtk.Align.CENTER)
            box.append(g)
            name = Gtk.Label(label=cat)
            name.add_css_class("nyx-home-name")
            box.append(name)
            n = Gtk.Label(label=f"{counts[cat]} pages")
            n.add_css_class("nyx-home-count")
            box.append(n)
            tile.set_child(box)
            tile.connect("clicked",
                         lambda _b, c=cat: self._enter_category(c))
            flow.append(tile)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)
        scroll.set_child(flow)
        outer.append(scroll)
        return outer

    def _enter_category(self, cat: str) -> None:
        """Level 1 → Level 2: filter the sidebar to `cat` and land on its
        first page (spec §4.2)."""
        self._category_filter = cat
        self.search.set_text("")
        self.listbox.invalidate_filter()
        self.listbox.invalidate_headers()
        self.content_stack.set_transition_type(
            Gtk.StackTransitionType.SLIDE_LEFT)
        i = 0
        while True:
            row = self.listbox.get_row_at_index(i)
            if row is None:
                break
            if isinstance(row, SidebarRow) and                     (row.section.category or "Other") == cat:
                self.listbox.select_row(row)
                self._show_section(row.section)
                return
            i += 1

    def _go_home(self, *, animate: bool = True) -> None:
        """Back to Level 1. Never closes the window (spec §4.4)."""
        if animate:
            self.content_stack.set_transition_type(
                Gtk.StackTransitionType.SLIDE_RIGHT)
        nav = getattr(self, "nav_view", None)
        if nav is not None:
            try:
                nav.pop_to_tag("root")
            except Exception:
                pass
        self._category_filter = None
        self.search.set_text("")
        self.listbox.unselect_all()
        self.listbox.invalidate_filter()
        self.listbox.invalidate_headers()
        if self._current_key:
            prev = self._pages.get(self._current_key)
            if isinstance(prev, SectionPage):
                prev.stop_refresh()
            self._current_key = None
        self.content_stack.set_visible_child_name("__home__")
        self.content_page.set_title("Home")
        if hasattr(self, "_root_title"):
            self._root_title.set_title(APP_NAME)
        self.content_stack.set_transition_type(
            Gtk.StackTransitionType.SLIDE_LEFT)

    def _on_window_key(self, _ctrl, keyval, _kc, state) -> bool:
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        if ctrl and keyval in (Gdk.KEY_f, Gdk.KEY_F):
            self.search.grab_focus()
            return True
        if ctrl and keyval in (Gdk.KEY_l, Gdk.KEY_L):
            self.listbox.grab_focus()
            return True
        if ctrl and keyval in (Gdk.KEY_k, Gdk.KEY_K):
            self.open_command_palette()
            return True
        if ctrl and keyval in (Gdk.KEY_w, Gdk.KEY_W,
                               Gdk.KEY_q, Gdk.KEY_Q):
            self.close()
            return True
        if keyval == Gdk.KEY_Escape:
            # One level up per press: search → detail page → category → Home.
            if self.search.get_text():
                self.search.set_text("")
                self.listbox.grab_focus()
                return True
            nav = getattr(self, "nav_view", None)
            try:
                if nav is not None and nav.get_visible_page() is not None \
                        and nav.get_visible_page().get_tag() != "root":
                    nav.pop()
                    return True
            except Exception:
                pass
            if self._category_filter is not None or self._current_key:
                self._go_home()
                return True
        return False

    # ── Command palette ──────────────────────────────────────────────
    def open_command_palette(self) -> None:
        """Open a Spotlight-style overlay (Ctrl+K) to jump to any
        section by typing. Uses the same keyword/title index as the
        sidebar search but as a focused overlay window."""
        try:
            pal = CommandPalette(self)
            pal.present()
        except Exception as e:
            log.warning("command palette: %s", e)
            self.toast("Command palette unavailable")

    def _sidebar_header_func(self, row: Gtk.ListBoxRow,
                             before: Optional[Gtk.ListBoxRow]) -> None:
        """Show a small-caps category label above the first row of each
        category, like macOS System Settings. Hidden during search so
        filtered results stay tightly packed.
        """
        if not isinstance(row, SidebarRow):
            row.set_header(None)
            return
        if self.search.get_text().strip():
            row.set_header(None)
            return
        cat = row.section.category or ""
        prev_cat = ""
        if isinstance(before, SidebarRow):
            prev_cat = before.section.category or ""
        if cat and cat != prev_cat:
            lbl = Gtk.Label(label=cat.upper(), xalign=0.0)
            lbl.add_css_class("nyx-cat-header")
            row.set_header(lbl)
        else:
            row.set_header(None)

    # ── search filter ─────────────────────────────────────────────────
    def _on_search(self, _entry: Gtk.SearchEntry) -> None:
        self.listbox.invalidate_filter()
        # Headers are hidden while filtering; force a re-eval.
        self.listbox.invalidate_headers()
        # Update the live match counter
        q = self.search.get_text().strip()
        if not q:
            self.search_count.set_visible(False)
            return
        total = len(SECTIONS)
        shown = 0
        i = 0
        while True:
            row = self.listbox.get_row_at_index(i)
            if row is None:
                break
            if isinstance(row, SidebarRow) and self._filter_row(row):
                shown += 1
            i += 1
        self.search_count.set_text(f"{shown} of {total} match")
        self.search_count.set_visible(True)

    def _filter_row(self, row: Gtk.ListBoxRow) -> bool:
        q = self.search.get_text().strip().lower()
        if not isinstance(row, SidebarRow):
            return True
        if not q:
            # No search: Level 2 shows only the active category's pages.
            # Home (no filter) keeps the full list for keyboard users.
            if self._category_filter is not None and \
                    (row.section.category or "Other") != self._category_filter:
                return False
            return True
        # Search overrides the category filter — typing searches everything,
        # exactly as it does in Windows (spec §4.3).
        s = row.section
        haystack = f"{s.title} {s.subtitle} {s.keywords} {s.category}".lower()
        return all(part in haystack for part in q.split())

    # ── selection ─────────────────────────────────────────────────────
    def _on_row_selected(self, _lb: Gtk.ListBox,
                         row: Optional[Gtk.ListBoxRow]) -> None:
        if not isinstance(row, SidebarRow):
            return
        self._show_section(row.section)

    def _select_key(self, key: str) -> None:
        i = 0
        while True:
            row = self.listbox.get_row_at_index(i)
            if row is None:
                break
            if isinstance(row, SidebarRow) and row.section.key == key:
                self.listbox.select_row(row)
                self._show_section(row.section)
                return
            i += 1

    def _show_section(self, section: SectionDef) -> None:
        # Entering a page from Home slides forward; page→page crossfades.
        self.content_stack.set_transition_type(
            Gtk.StackTransitionType.SLIDE_LEFT
            if self.content_stack.get_visible_child_name() == "__home__"
            else Gtk.StackTransitionType.CROSSFADE)
        # Leaving a detail page open while the user picks another section
        # would strand them on unrelated content; return to the section root.
        nav = getattr(self, "nav_view", None)
        if nav is not None:
            try:
                nav.pop_to_tag("root")
            except Exception:
                pass
        if section.key not in self._pages:
            cls = PAGE_CLASSES.get(section.key, AboutPage)
            page = cls(self, section)
            self._pages[section.key] = page
            self.content_stack.add_named(page, section.key)
        self.content_stack.set_visible_child_name(section.key)
        self.content_page.set_title(section.title)
        if hasattr(self, "_root_title"):
            self._root_title.set_title(section.title)
        if self._current_key and self._current_key != section.key:
            prev = self._pages.get(self._current_key)
            if isinstance(prev, SectionPage):
                prev.stop_refresh()
        self._current_key = section.key
        # Persist last visited
        self.prefs["last_section"] = section.key
        save_prefs(self.prefs)

    # ── public API ────────────────────────────────────────────────────
    def toast(self, msg: str) -> None:
        try:
            t = Adw.Toast.new(msg)
            t.set_timeout(3)
            self.toast_overlay.add_toast(t)
        except Exception:
            log.info("toast: %s", msg)


# ──────────────────────────────────────────────────────────────────────
# Command palette — Ctrl+K Spotlight-style jump menu
# ──────────────────────────────────────────────────────────────────────
class CommandPalette(Adw.Window):
    """Modal overlay window. Type to fuzzy-match any section by title,
    keyword or category. Enter activates the highlighted row.
    Up/Down navigate; Esc dismisses; click selects.
    """

    def __init__(self, parent: "SettingsWindow"):
        super().__init__(transient_for=parent, modal=True,
                         title="NYXUS Quick Jump")
        self.parent = parent
        self.set_default_size(540, 420)
        self.set_resizable(False)
        self.add_css_class("nyx-palette-window")

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.set_margin_top(12); outer.set_margin_bottom(12)
        outer.set_margin_start(12); outer.set_margin_end(12)
        self.set_content(outer)

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        card.add_css_class("nyx-palette-card")
        outer.append(card)

        self.entry = Gtk.SearchEntry()
        self.entry.set_placeholder_text("Type to jump…   "
                                        "↑↓ navigate · Enter open · Esc close")
        self.entry.add_css_class("nyx-palette-entry")
        self.entry.connect("search-changed", lambda *_: self._refresh())
        self.entry.connect("activate", lambda *_: self._activate_selected())
        card.append(self.entry)

        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_min_content_height(320)
        card.append(scroll)

        self.listbox = Gtk.ListBox()
        self.listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.listbox.add_css_class("background")
        self.listbox.connect("row-activated",
                             lambda _lb, _row: self._activate_selected())
        scroll.set_child(self.listbox)

        hint = Gtk.Label(
            label="↵ open · ↑/↓ navigate · esc dismiss",
            xalign=0.0)
        hint.add_css_class("nyx-palette-hint")
        card.append(hint)

        # Window-level keyboard navigation
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._on_key)
        self.add_controller(kc)

        self._refresh()
        # Focus the entry so the user can type immediately.
        GLib.idle_add(self.entry.grab_focus)

    def _refresh(self) -> None:
        """Rebuild the rows from the current query."""
        # Clear
        child = self.listbox.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.listbox.remove(child)
            child = nxt
        q = self.entry.get_text().strip().lower()
        parts = [p for p in q.split() if p]
        for s in SECTIONS:
            hay = (f"{s.title} {s.subtitle} {s.keywords} "
                   f"{s.category}").lower()
            if parts and not all(p in hay for p in parts):
                continue
            row = Gtk.ListBoxRow()
            row.add_css_class("nyx-palette-row")
            row.section_key = s.key  # type: ignore[attr-defined]
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                          spacing=12)
            glyph = Gtk.Label(label=GLYPHS.get(s.glyph, ""))
            glyph.add_css_class("nyx-section-glyph")
            box.append(glyph)
            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                           spacing=0)
            t = Gtk.Label(label=s.title, xalign=0.0)
            t.add_css_class("body")
            text.append(t)
            sub_text = (f"{s.category} · {s.subtitle}"
                        if s.category else s.subtitle)
            sub = Gtk.Label(label=sub_text, xalign=0.0)
            sub.add_css_class("subtitle")
            sub.set_ellipsize(3)
            text.append(sub)
            text.set_hexpand(True)
            box.append(text)
            row.set_child(box)
            self.listbox.append(row)
        # Auto-select first row so Enter just works
        first = self.listbox.get_row_at_index(0)
        if first is not None:
            self.listbox.select_row(first)

    def _activate_selected(self) -> None:
        row = self.listbox.get_selected_row()
        if row is None:
            row = self.listbox.get_row_at_index(0)
        if row is None:
            return
        key = getattr(row, "section_key", None)
        if key:
            self.parent._select_key(key)
        self.close()

    def _on_key(self, _ctrl, keyval, _kc, _state) -> bool:
        if keyval == Gdk.KEY_Escape:
            self.close()
            return True
        if keyval in (Gdk.KEY_Down, Gdk.KEY_Up):
            cur = self.listbox.get_selected_row()
            cur_idx = cur.get_index() if cur is not None else -1
            new_idx = cur_idx + (1 if keyval == Gdk.KEY_Down else -1)
            new_row = self.listbox.get_row_at_index(max(0, new_idx))
            if new_row is not None:
                self.listbox.select_row(new_row)
                new_row.grab_focus()
            return True
        return False


# ──────────────────────────────────────────────────────────────────────
# Application
# ──────────────────────────────────────────────────────────────────────
class SettingsApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.FLAGS_NONE)
        # Force dark scheme — GALAXY is locked.
        sm = self.get_style_manager() if hasattr(self, "get_style_manager") else None
        if sm is None:
            sm = Adw.StyleManager.get_default()
        sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)

    def do_activate(self) -> None:
        install_css()
        win = self.get_active_window()
        if win is None:
            win = SettingsWindow(self)
            # Honour deep-link argv: `nyxus-settings sound`
            if self._initial_section:
                try:
                    win._select_key(self._initial_section)
                except Exception as e:
                    log.warning("deep-link %s: %s",
                                self._initial_section, e)
        win.present()

    # Set by main() before run()
    _initial_section: Optional[str] = None


def main() -> int:
    """Entry point. Supports a single positional argv:

        nyxus-settings              → open last visited section
        nyxus-settings sound        → jump straight to Sound
        nyxus-settings keyboard     → jump straight to Keyboard
        nyxus-settings --list       → print all section keys + exit

    Unknown keys print a hint to stderr and continue with default.
    """
    argv = list(sys.argv)
    initial: Optional[str] = None
    if len(argv) > 1 and argv[1] in ("--list", "-l"):
        for s in SECTIONS:
            print(f"  {s.key:14s}  — {s.title}")
        return 0
    if len(argv) > 1 and not argv[1].startswith("-"):
        cand = argv[1].strip().lower()
        # ⚠ The argument is popped WHETHER OR NOT it resolved (WIP-388).
        # It used to be popped only on a match, so an unknown key stayed in
        # argv, reached GApplication, and killed the app:
        #
        #   GLib-GIO-CRITICAL: This application can not open files
        #
        # — no window at all, where the docstring above says an unknown key
        # "prints a hint to stderr and continues with default". Found
        # 2026-08-12 by running the app rather than reading it.
        #
        # This is load-bearing beyond a typo. Every shell deep-link is data
        # (`cmd: ["nyxus-settings", "dock"]` in Bar.qml, SettingsCatalog and
        # SetPagePending), so the day a section is renamed or retired, the
        # menu entry that names it would take the whole app down instead of
        # landing on Home. Gate 13pr5 checks those keys are real; this makes
        # the failure survivable when a new surface outruns the gate.
        argv.pop(1)
        if cand in SECTIONS_BY_KEY:
            initial = cand
        else:
            print(f"nyxus-settings: unknown section '{cand}' "
                  f"(try --list); opening the default page", file=sys.stderr)
    app = SettingsApp()
    app._initial_section = initial
    return app.run(argv)


if __name__ == "__main__":
    raise SystemExit(main())
