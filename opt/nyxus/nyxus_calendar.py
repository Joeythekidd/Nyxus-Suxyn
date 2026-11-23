#!/usr/bin/env python3
"""
Nyxus Calendar — month, week and day, with events you can actually plan.

Shares one store with NYXUS Reminders (~/.config/nyxus/agenda.json), so a
dated reminder shows up here and an event added here shows up there. Two
apps over one file, rather than two apps that each know half of your week.

Chrome is glacier ice (owner 2026-08-20), the same six rungs Media locked,
so this window matches the desktop without borrowing Media's cover-art
layout. The month grid is the signature object: each day is an ice cell
(elevated body, seam bezel, peak crown, glacier[0] ring on today), not a
table of numbers. Week strip and day column stay; they are not this object.

WHAT THE PALETTE RULES MEAN HERE, because a calendar is the app most likely
to break them: a category colour is a POINT OF LIGHT and a BORDER — the
2px spine down the left edge of an event chip, and the dot in a month cell.
It never becomes a filled block behind the event title. Cards stay dark.
That is nyxus_glass's third rule and it is why this reads as a NYXUS app
rather than a Google Calendar reskin.

Today is the prize stone: glacier[0] ring and peak type. Magma #ff7847 is
Delete only. Urgent stays a red spine (#ff2d55), never a fill.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import math
import os
import sys
from datetime import date, datetime, time, timedelta
from pathlib import Path

import cairo
import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib, Gdk, Pango, PangoCairo  # noqa: E402

# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
from nyxus_agenda import (  # noqa: E402
    CATEGORIES, REMIND_CHOICES, REPEATS, add_item, delete_item, due_alerts,
    items_between, load_agenda, mark_notified, notify, set_done, update_item,
)
from nyxus_glass import (  # noqa: E402
    apply_glass, head_rule, widget_face, glass_stack,
    CARD_SEAM as CARD_SEAM_LOCAL, CARD_GLOW as CARD_GLOW_LOCAL,
)
# ⚠ THE SHARED CAIRO SEAM. `nyxus_appkit.draw_face()` is `widget_face()` for a
# DrawingArea and it landed 2026-09-06, which is what a day tile now wears.
# Everything this file used to paint by hand -- opaque floor, glaze toward the
# ground below, state tint, seam, top-edge crown -- is that function's body,
# and TRK-3275/3371 are on record for what happens when a file keeps its own
# copy: one material defined twice becomes two that drift.
from nyxus_appkit import (  # noqa: E402
    draw_face, face_rgba as _ice_rgba, face_round_rect, install_depth,
    LOAD_CALM, LOAD_BUSY, LOAD_HOT,
)

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Magma[5] is Delete only. Urgent spines stay RED_FIXED,
# never a magma fill, never window chrome.
# ⚠ 2026-09-07 — THE GLACIER LADDER IS RESOLVED, NOT TYPED.
# These were literal hexes. `scripts/verify-widget-match.sh` item 4 counts
# them and it is right to: a hex typed in an app is a hex that does not move
# when the theme moves, and 28 apps were each carrying 10-24 of them, which
# makes `nyxus_palette` decorative. Same values, same local names, so no call
# site below changes -- only where the value comes FROM.
#
# `GLACIER[1]` is indexed rather than given a name: the palette exports
# singular names for rungs 0, 3, 4, 5 and 6 only, and inventing one here
# would be a hex with a nicer spelling.
from nyxus_palette import (                            # noqa: E402
    GLACIER,
    GLACIER_INTERACTIVE as ICE_FOCUS,   # glacier[0]
    GLACIER_DEEP as ICE_DEEP,           # glacier[3]
    GLACIER_HAIRLINE as ICE_SEAM,       # glacier[4]  THE SEAM
    GLACIER_PRIMARY as ICE_HOVER,       # glacier[5]  the meter fill
    GLACIER_PEAK as ICE_PEAK,           # glacier[6]  the catch-light
    ELEVATED as ICE_ELEVATED,
    SURFACE as ICE_SURFACE,
    MAGMA_GLOW, TEAL,
)
ICE_NAV = GLACIER[1]
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
MAGMA_HOT = MAGMA_GLOW  # magma[5] — Delete only

# ── THE WIDGET'S TODAY RING, TRANSCRIBED (brief §7.4, 2026-09-07) ────────
# `shell/MonthCalendar.qml` draws today as a 20x20 circle, r10, filled
# `elevated`, 1px `glacier[0]`, with an 8x1 catch bar 3px down from its head
# in teal at 0.38 (0.70 on hover). §8 raised the standard from "matches the
# palette" to "reproduces the construction", so these are the widget's own
# numbers by name rather than a CSS approximation of the look.
RING_D = 20.0          # the circle
RING_CATCH_W = 8.0     # the catch bar across its head
RING_CATCH_Y = 3.0     # how far down from the ring's top edge it sits
# `theme/accent.json` teal_base — the colour the widget names for the catch
# bar and for a holiday. It is ALSO `CATEGORY_COLOUR["General"]`, which is
# fine here: the ring is a date mark, never a category swatch, and the two
# never appear in the same 20px.
# `theme/accent.json` teal_base — the colour the widget names for the catch
# bar and for a holiday, and also `CATEGORY_COLOUR["General"]`. That overlap
# is fine: the ring is a date mark, never a category swatch, and the two
# never appear inside the same 20 px.
TEAL_HOLIDAY = TEAL

# ⚠ THE PALETTE IS A HARD DEPENDENCY OF THIS FILE AND THE FALLBACK WAS DEAD
# CODE (2026-09-07). This was a `try: ... except Exception:` that restated
# ten hexes -- seven of them the category colours -- so "a failed import
# cannot drift the window back to gold / teal HUD". The glacier ladder forty
# lines above is now an UNCONDITIONAL `from nyxus_palette import ...`, so a
# missing palette raises before this block is ever reached: the safety net
# could no longer catch anything, and a safety net that cannot catch is
# worse than none, because it is the reason nobody checks.
#
# It was also a second copy of the category assignment, and the file's own
# ruling elsewhere is that a flatter failure beats an untraceable one: "a
# flatter window is the right failure; a new hex nobody can trace is not."
# So the dependency is stated plainly instead of pretended around.
from nyxus_palette import (                            # noqa: E402
    AZURE, CYAN_FIXED, GREEN_OK, GREY_TERTIARY, GREY_MID,
    INDIGO, ORCHID, PLUM, RED_FIXED, VOID, WHITE_OFF,
    rgba_str, install_hud_css,
)

# ── THIS APP'S IDENTITY, AND ITS LADDER ─────────────────────────────────
# Calendar is TEAL (`nyxus_palette.APP_ACCENTS`, 2026-09-07) -- "the same job
# as Clock at a different scale". Seven other small utilities share teal on
# purpose: it is not what tells Calendar from Clock, it is what tells both
# from Files (azure), Notes (gold), Media (plum) and Monitor (indigo).
#
# ⚠ THIS WINDOW HAS MORE MEANING-COLOUR IN IT THAN ANY OTHER IN MY SET, AND
# RULE 4 OUTRANKS IDENTITY IN EVERY ONE OF THE COLLISIONS. Measured before
# anything was painted:
#
#   CATEGORY_COLOUR["General"] IS `#0aa2d6` -- byte-identical to teal's
#   `base` / `chosen` rung. So a solid `chosen` swatch anywhere on a grid
#   would be indistinguishable from a General category spine. The identity
#   therefore never appears as a SOLID on any surface a chip can stand on:
#   it is a wash at alpha in the header band, a ring on the view segment,
#   and type in the kicker. `alpha means seam, solid means state` -- audit
#   item 23's own discriminator, applied to a hue.
#
#   The day-load bands (`LOAD_CALM` / `LOAD_BUSY` / `LOAD_HOT`) and the
#   seven category colours are untouched. Not one of them moves.
try:
    from nyxus_palette import app_accent, accent_depth   # noqa: E402
except Exception:                                     # pragma: no cover
    def app_accent(app_id: str) -> dict:
        return {"family": "teal", "deep": "#026282", "base": "#0aa2d6",
                "glow": "#5cc6ea", "floor": "rgba(2, 98, 130, 0.18)",
                "wash": "rgba(10, 162, 214, 0.1)",
                "edge": "rgba(92, 198, 234, 0.55)"}

    def accent_depth(app_id: str) -> dict:
        # ⚠ THE FALLBACK COLLAPSES TO THE THREE CANONICAL STOPS AND DOES NOT
        # RESTATE THE DERIVED RUNGS, and `audit.sh` 13q11 is why. A derived
        # rung is BY CONSTRUCTION not a member of `theme/accent.json` -- that
        # is what "make a new colour" means -- so hard-coding one here types a
        # literal into the shipped tree that no palette file names, and 13q11
        # fails it. Correctly: it is not a false positive. The gate's subject
        # is "every colour in the tree is one accent.json names", and a
        # fallback constant IS a colour in the tree, whereas a value computed
        # at runtime from two palette members is not.
        #
        # So without the palette this app degrades to the ramp it has always
        # had -- deep / base / glow, every one an accent.json member -- and
        # loses only the two INTERMEDIATE rungs. A flatter window is the right
        # failure; a new hex nobody can trace is not.
        deep, base, glow = "#026282", "#0aa2d6", "#5cc6ea"
        return {"family": "teal",
                "ground": deep, "panel": deep, "card": deep,
                "chosen": base, "lit": glow,
                "floor": "rgba(2, 98, 130, 0.18)",
                "wash": "rgba(10, 162, 214, 0.1)",
                "edge": "rgba(92, 198, 234, 0.55)"}

# The drawn ground. Degrades to a no-op that hands the content straight
# back, so a missing module costs the field and never the window.
try:
    # ⚠ THE FIELD PAINTER IS NOT IMPORTED HERE ANY MORE (2026-09-07).
    # Brief §7.1: `glass_stack()` already reproduces the widget ground
    # exactly, and the field painted a LIGHTER one underneath it. The
    # call is gone; so is the import, because an imported painter is one
    # edit away from being a called painter and that is how four rival
    # ground modules happened. `empty_plate` stays -- it is a bounded
    # empty-state object that stands ON the ground, not a ground.
    from nyxus_field import empty_plate               # noqa: E402
except Exception:                                    # pragma: no cover

    def empty_plate(*, icon="\u25c7", title, action_label="", on_action=None):
        return Gtk.Label(label=title)

ACCENT = app_accent("calendar")
LADDER = accent_depth("calendar")
L_GROUND, L_PANEL = LADDER["ground"], LADDER["panel"]
L_CARD, L_CHOSEN, L_LIT = LADDER["card"], LADDER["chosen"], LADDER["lit"]

#: Category -> palette colour. Names come from nyxus_agenda so the reminder
#: daemon can validate a category without importing a display palette.
#: These are spines and dots, never a filled title block, never window chrome.
CATEGORY_COLOUR = {
    "General":  CYAN_FIXED,
    "Work":     INDIGO,
    "Personal": ORCHID,
    "Health":   GREEN_OK,
    "Birthday": PLUM,
    "Travel":   AZURE,
    "Urgent":   RED_FIXED,
}


# ── the lift, and why `widget_face()` alone could not provide it ────────
#
# ⚠ `nyxus_glass.widget_face()` calls `glass_stack()` with NO ARGUMENTS. Read
# the source: every caller in this build therefore lands on ONE fixed value,
# so a card standing on a `surface` panel can never be more than that constant
# above it however correctly it asks for the material. Measured across the
# apps tonight at as little as dRGB (1, 0, 0) -- a step nobody can see, in
# code that is following rule 0 by the book. That is arithmetic, not taste.
#
# `glass_stack(over=...)` is the parameter that exists for exactly this, and
# `nyxus_glass` says what it is for in its own docstring: "state LAYERS ON the
# material -- it never replaces it." So this is `widget_face()`'s body with
# `over` threaded through, and it is NOT the second material TRK-3275/3371
# removed from Media: every layer still comes from `glass_stack()`, the floor,
# the edge layers, the swell and the panel are untouched, and the only thing
# added is a tint that the shared function composites itself.
#
# The tints below are glacier[1] and glacier[3] -- rungs already in the
# palette, at alpha. No new colour enters the build.


def _wash(hex_colour: str, a: float) -> str:
    """One flat colour as the full-height gradient `over` wants."""
    c = rgba_str(hex_colour, a)
    return f"linear-gradient(to bottom, {c}, {c})"


def face(radius: str = "12px", padding: str = "8px 10px", over=(),
         seam: str = None, glow: bool = False) -> str:
    """`widget_face()` with a state tint layered on, as CSS declarations."""
    edge = seam or CARD_SEAM_LOCAL
    # ⚠ NO DROP SHADOW, EVER (2026-09-07, brief §7.1 / §7.5 item 4).
    # `glow=True` used to add `0 8px 28px CARD_SHADOW`. The measured widget
    # draws NO shadow at all -- "lift is the rim, not a shadow" -- and Lane 1
    # deleted `CARD_SHADOW` from `nyxus_glass` for that reason, which is how
    # this line was found. A card that casts a shadow the widget beside it
    # does not cast is "off a little", and the owner's standard is "not even
    # off a little". `glow` now varies only how wide the RIM light is.
    shadow = (f"box-shadow: 0 0 20px {CARD_GLOW_LOCAL};" if glow
              else f"box-shadow: 0 0 0 1px {CARD_GLOW_LOCAL};")
    return f"""{glass_stack(over=over)}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    {shadow}"""


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"

#: How far the Agenda view looks ahead, in days. Two weeks is the horizon a
#: person plans over; a month of headings is a month view with worse density
#: and a week is what the Week view already is.
AGENDA_SPAN = 14

SETTINGS = Path(os.path.expanduser("~/.config/nyxus/calendar.json"))

DEFAULTS = {
    "week_start": 0,          # 0 = Monday, 6 = Sunday
    "default_view": "month",  # month | week | day
    "default_duration": 60,   # minutes
    "default_remind": -1,     # minutes before, -1 = no alert
    "time_24h": True,
    "show_week_numbers": True,
    "day_start_hour": 7,
    "day_end_hour": 22,
    "hidden_categories": [],
}


def load_settings() -> dict:
    """Preferences, with every missing key filled from DEFAULTS. A settings
    file written by an older build must never leave a key unset -- that is
    a KeyError in the middle of a redraw."""
    cfg = dict(DEFAULTS)
    try:
        raw = json.loads(SETTINGS.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            for k in DEFAULTS:
                if k in raw:
                    cfg[k] = raw[k]
    except (FileNotFoundError, json.JSONDecodeError, OSError):
        pass
    return cfg


def save_settings(cfg: dict) -> None:
    try:
        SETTINGS.parent.mkdir(parents=True, exist_ok=True)
        tmp = SETTINGS.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, SETTINGS)          # atomic, same as the agenda store
    except OSError as e:
        print(f"nyxus-calendar: could not save settings: {e}", file=sys.stderr)


EXTRA_CSS = f"""
/* Ice window chrome. Same provider as nyxus_glass, concatenated AFTER it,
   so equal-specificity later rules (headrule, primary, ghost hover) win
   over the shared plum / cyan / gold HUD without editing nyxus_glass.py. */
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
button.primary {{
    background-color: rgba(3, 7, 10, 0.46);
    background-image: none;
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK}; font-weight: 700; border: 1px solid {ICE_HOVER}; border-radius: 12px;
    padding: 8px 18px; box-shadow: none;
}}
button.primary:hover {{
    filter: brightness(1.08); box-shadow: none;
}}
button.ghost:hover {{
    border-color: {ICE_HOVER};
    background: rgba(3, 7, 9, 0.34);
}}
button.danger {{
    color: {MAGMA_HOT}; border: 1px solid {MAGMA_HOT};
    background: transparent; border-radius: 12px; padding: 6px 14px;
}}
button.danger:hover {{ background: {rgba_str(MAGMA_HOT, 0.14)}; }}
.card:hover {{ border-color: {ICE_HOVER}; }}
.card.selected {{ border-color: {ICE_FOCUS}; }}
entry:focus, spinbutton:focus, textview:focus {{
    border-color: {ICE_FOCUS};
}}

/* THE HEADER IS A SURFACE, NOT A ROW OF CONTROLS ON GLASS. It carries the
   month name -- the single largest piece of type in the window -- plus the
   view segments, search and New event, and it was floating on the window with
   no ground of its own. Given a band with the only lit top edge above the
   grid, the window now reads head / grid / rail instead of one sheet with
   widgets scattered on it. */
/* 2026-09-07 -- the band is where this window says WHICH APP IT IS. The
   identity is a wash ADDED to the ramp already here (the peak crown and
   the falloff are untouched, and it is listed first so it composites on
   top), never a ground of its own and never a solid: `chosen` solid is
   byte-identical to the General category colour, so a filled swatch here
   would read as a category. */
.cal-headband {{
{glass_stack()}
    border-top: none;
    border-bottom: 1px solid rgba(183, 230, 242, 0.45);
    padding: 8px 12px;
}}

/* The one piece of type that names the app, so it is the one place the
   identity is a VALUE. It was glacier[5] -- the same rung as half the
   chrome. */
.cal-kicker {{
    font-family: "JetBrains Mono";
    font-size: 11px; font-weight: 700;
    color: {L_LIT}; letter-spacing: 0.28em;
}}
/* One bright thing per surface (rule 3), and on the header band it is the
   month. 22px was the same weight as the segment labels beside it, so the
   header had no subject. */
.cal-range {{
    font-size: 27px; font-weight: 700;
    color: {ICE_PEAK}; letter-spacing: 0.01em;
}}
.icefg {{ color: {ICE_PEAK}; }}

/* ── THE AGENDA VIEW (TRK-3854) ────────────────────────────────────────
   A day heading is a BAND, not a bold line of text: it is the thing that
   makes a flat list read as groups. It takes the app's own ladder --
   `panel` at alpha for the ground, `card` for the seam -- so the agenda is
   visibly the same window as the header band above it, and its lit top
   edge is the only accent value on it. Today gets a step UP the same hue
   rather than a second colour. */
.ag-dayhead {{
    background-color: {rgba_str(L_PANEL, 0.26)};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.06)} 0%, {rgba_str(VOID, 0.30)} 100%);
    border: 1px solid {rgba_str(L_CARD, 0.55)};
    border-top-color: {rgba_str(L_LIT, 0.26)};
    border-radius: 10px;
    padding: 4px 10px;
    margin-top: 10px;
}}
.ag-dayhead.today {{
    background-color: {rgba_str(L_CHOSEN, 0.22)};
    border-color: {rgba_str(L_LIT, 0.50)};
    box-shadow: inset 0 1px 0 {rgba_str(L_LIT, 0.30)};
}}
.ag-dayname {{
    font-size: 12px; font-weight: 700;
    letter-spacing: 0.10em;
    color: {WHITE_OFF};
}}
.ag-todaypill {{
    background-color: {rgba_str(L_CHOSEN, 0.34)};
    border: 1px solid {rgba_str(L_LIT, 0.55)};
    border-radius: 999px;
    padding: 0 8px;
    font-family: "JetBrains Mono"; font-size: 9px; font-weight: 700;
    letter-spacing: 0.16em;
    color: {ICE_PEAK};
}}
/* A chip in the agenda has room a month cell does not, so it gets it. */
.ag-chip {{ padding: 3px 8px; margin: 1px 4px 1px 14px; }}
/* ── THE TOOLBAR (2026-09-07, screenshot `48.png`) ──────────────────────
   The owner photographed this row and the complaint is one sentence: every
   control on it is the same weight. `‹`, `›`, `Today`, four view segments,
   a search field, `New event` and a gear -- nine controls, one treatment,
   so the row reads as a fence and you have to read every label to find the
   one you want.

   There are three JOBS in that row and they now look like three things:

     NAVIGATION   `‹ › Today`      quiet. You use them constantly and you
                                   already know where they are.
     STATE        the view segment ONE recessed track with one filled
                                   segment -- the `49.png` pattern, which
                                   is the whole reason he sent that shot.
     ACTION       `New event`      the one thing on the row that CREATES
                                   something, and therefore the one thing
                                   allowed to be loud.

   ⚠ AND THE SEGMENT IS ONE OBJECT, NOT FOUR. It was four separately
   bordered pills inside `.linked`, which is why nothing about it said
   "pick one of these". A segmented control is a TRACK cut into the
   material with a raised body sliding in it; that shape is the affordance,
   and no amount of border colour substitutes for it. */
.cal-segbar {{
    background-color: {rgba_str(VOID, 0.62)};
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    border-radius: 999px;
    padding: 2px;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.80)};
}}
.viewseg {{
    padding: 3px 14px;
    border-radius: 999px;
    border: 1px solid transparent;
    background: transparent;
    background-image: none;
    box-shadow: none;
    color: {GREY_TERTIARY};
    font-size: 12px;
    transition: background-color 120ms ease, color 120ms ease;
}}
/* ⚠ HOVER RAISES THE ALPHA OF THE RUNG SELECTED FILLS, IT DOES NOT JUMP TO
   A SECOND HUE (§8.1, and `WidgetChip`'s only state is exactly this: seam
   0.45 -> 0.85 plus light). My first draft hovered in `chosen` while
   selected filled in glacier, which is two hues for one control's two
   states -- the thing the rule exists to stop. */
.viewseg:hover {{
    border-color: {rgba_str(ICE_HOVER, 0.30)};
    color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
}}
/* `‹` and `›` are a PAIR and they are navigation, so they are the quietest
   thing on the band: a glyph on a seam, no body until you touch it. */
.cal-nav {{
    min-width: 26px;
    padding: 3px 0;
    border-radius: 999px;
    background: transparent;
    background-image: none;
    border: 1px solid {rgba_str(ICE_SEAM, 0.26)};
    box-shadow: none;
    color: {GREY_TERTIARY};
    font-size: 14px;
}}
.cal-nav:hover {{ color: {ICE_PEAK}; border-color: {rgba_str(L_LIT, 0.55)};
                  background-color: {rgba_str(L_CHOSEN, 0.18)}; }}
/* `Today` is navigation too, but it is the one that has a NAME, so it gets
   a readable seam and glacier type -- a step above the arrows, a step
   below the action. Three weights, which is the point. */
.cal-today {{
    padding: 3px 14px;
    border-radius: 999px;
    background: transparent;
    background-image: none;
    border: 1px solid {rgba_str(ICE_SEAM, 0.44)};
    box-shadow: none;
    color: {ICE_HOVER};
    font-size: 12px; font-weight: 600;
}}
/* Alpha of the same rung, not a jump to the solid -- `Today` is a button,
   not a latch, and only a LATCHED control earns the filled body. */
.cal-today:hover {{
    color: {ICE_PEAK};
    background-color: rgba(3, 7, 9, 0.34);
    border-color: {rgba_str(ICE_HOVER, 0.85)};
}}
/* The gear is a destination, not an action. Quietest rung, same as the
   arrows, so it stops competing with `New event` beside it. */
.cal-gear {{
    min-width: 26px; padding: 3px 0;
    border-radius: 999px;
    background: transparent; background-image: none;
    border: 1px solid {rgba_str(ICE_SEAM, 0.26)};
    box-shadow: none;
    color: {GREY_TERTIARY};
}}
.cal-gear:hover {{ color: {ICE_PEAK}; border-color: {rgba_str(L_LIT, 0.55)}; }}
/* The one ACTION on the band. `button.primary` gives it the stone body and
   the glacier[0] seam; this adds the two things that make an action look
   like one -- a crown on its head and a little light around it -- without
   touching the shared primary, which four other buttons in this app wear
   in places where loud would be wrong. */
.cal-new {{
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.34)},
                0 0 14px {rgba_str(ICE_FOCUS, 0.22)};
}}
.cal-new:hover {{
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.55)},
                0 0 22px {rgba_str(ICE_FOCUS, 0.34)};
}}
.viewseg:checked {{
    /* TRK-3373 — checked was a full BRIGHT ICE plate ({ICE_FOCUS} fill with
       void text): the vocabulary TRK-3366 retired. Checked = the stone's
       checked ground, glacier ring, peak-ice text.
       2026-09-07 — and the ring is now this APP's lit rung rather than the
       shared glacier[0]. Which view you are in is a STANDING CHOICE, which
       is the one question an app accent is allowed to answer (Monitor's
       sort column made the same move). The ground stays the stone's: a
       filled `chosen` would be the General category colour. */
    /* 2026-09-07, `48.png` -- and the ground moves one more time, to a
       FILLED GLACIER BODY WITH VOID TYPE. `#0e1f2e` is a dark plate: at
       the size of a segment label, against three unselected neighbours
       that are also dark, "which one is on" was a border-colour question
       and the owner could not answer it from the photograph.

       ⚠ AND THE FIRST FIX OVERSHOT. I made it a POURED glacier body with
       void type, which photographed as the most saturated object in the
       window -- a different design language, not a quieter version of the
       same one. §7.4 is the correction, measured: `WidgetChip` has no
       latched state at all, and its only state raises the ALPHA OF THE SAME
       RUNG rather than jumping hue. `49.png`, the pattern the owner
       actually sent, is not a fill either: `ALL 732` is a DARK pill with a
       glacier ring and glacier type, on the same near-black as its
       neighbours. So selected is a low-alpha glacier wash ON the material,
       the seam raised to near-solid, and the type at the peak.

       ⚠ GLACIER AND NOT `chosen` EITHER WAY: `chosen` solid is
       byte-identical to `CATEGORY_COLOUR["General"]`, so anything filled in
       it here would read as a category swatch. */
    background: rgba(3, 7, 9, 0.34);
    background-image: none;
    color: {ICE_PEAK};
    font-weight: 700;
    border-color: {rgba_str(ICE_HOVER, 0.85)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
}}
.viewseg:checked:hover {{ background: rgba(3, 7, 9, 0.34); }}
/* The agenda rail is a PANEL, so it takes the panel ground — `surface`.
   It was a glacier[1] wash at 0.22, which is a hand-rolled fill, and it
   left the rail BRIGHTER than the cards standing on it. Three grounds, in
   sequence: window glass, rail `surface`, event rows `widget_face()`.

   ⚠ 2026-09-07 — AND IT IS A RECESS, NOT A SHELF. `surface` alone is a flat
   plate the same five points off the window that DESIGN_DEPTH's diagnosis
   calls out; the rail read as part of the window with a line down its left.
   `nyxus_appkit._DEPTH_CSS` already settled which way a middle rung goes
   (Monitor's depth comes from wells cut INTO cards, never shelves stacked
   under them), so the rail catches shade on its top lip and the event rows
   standing in it are the only lit things in the panel. */
.cal-side {{
    /* ⚠ THE FLAT `surface` PLATE IS GONE. `#040b0e` measures Manhattan 16
       from void -- INSIDE the near-void radius -- so a rail painted in it
       is a dead region by the ruler however correctly it is seamed, and
       this rail is a fifth of the window. The lip shade and the left seam
       stay, because they are what say "panel"; the field behind them is
       what makes the panel visible. */
    background-image: linear-gradient(to bottom,
        {rgba_str(VOID, 0.42)} 0%, {rgba_str(VOID, 0.0)} 84px);
    border-left: 1px solid rgba(79, 127, 166, 0.45);
    box-shadow: inset 1px 1px 3px {rgba_str(VOID, 0.72)};
    padding: 10px 0 0 12px;
}}

/* ── the month's own chrome: a header band and a well ─────────────────
   The grid needed something to STAND ON. Forty-two tiles floating directly
   on the window is a two-rung ladder (rule 1) however well each tile is
   built, and it is why the previous round's per-cell gains did not show:
   they were happening inside a group that had no ground of its own.

   `.cal-dowband` is the day-name row as a real object — the one lit top
   edge above the grid — and `.cal-grid-well` is the recess the tiles sit
   in. Together they are the third rung, and every state inside the grid is
   now read against a ground instead of against the window. */
.cal-dowband {{
    background-color: {ICE_SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.05)} 0%, {rgba_str(VOID, 0.30)} 100%);
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.14)};
    border-radius: 12px 12px 0 0;
    padding: 6px 8px 5px 8px;
}}
.cal-grid-well {{
    /* ⚠ NO FILL. It was rgba(void, 0.62) -- and over a drawn ground that is
       a 62% void wash across the largest region in the app, which is
       precisely the "one solid colour" the owner photographed. The recess
       is the LIP and the SEAM; the fill was the only part of it covering
       real area, and the only part doing no work. */
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-top: none;
    border-radius: 0 0 14px 14px;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.85)};
    padding: 8px;
}}

/* ── month grid ───────────────────────────────────────────────────── */
/* IceDay paints the tile in Cairo. CSS here is LAYOUT ONLY — a fill or
   radius on .daycell would sit under the object as a spreadsheet cell
   (Files' trough lesson). ⚠ min-width is the window floor: seven of
   these plus the sidebar. Measured 2026-08-11 at 92px the floor was
   1184, wider than the 1080 default (WIP-339). 74px stays under it. */
.daycell {{
    min-width: 74px; min-height: 78px;
    padding: 0; background: transparent; border: none; box-shadow: none;
}}
.daynum  {{ font-family: "JetBrainsMono Nerd Font"; font-size: 15px; }}
.weeknum {{ font-family: "JetBrainsMono Nerd Font"; font-size: 10px;
           color: {GREY_TERTIARY}; }}
/* The current week's number, so the band is legible on an EMPTY month too.
   A state that only shows when there is data is a state that vanishes exactly
   when the user is least oriented. */
.weeknum.nowweek {{ color: {ICE_PEAK}; font-weight: 700; }}
.dowhead {{ font-size: 11px; color: {GREY_TERTIARY};
           font-weight: 700; letter-spacing: 0.16em; }}
/* Rule 4 applied to a week: the two names that mean "not a working day" are
   the only two that change colour, so the week's shape is legible from the
   header alone and not only from the tiles. glacier[3] is two rungs down
   from the weekday grey — same family, no new colour. */
.dowhead.rest {{ color: {ICE_DEEP}; }}

/* ── event chips ──────────────────────────────────────────────────────
   The category colour is a 2px SPINE on the left edge, never a fill
   behind the text. nyxus_glass rule 3. Default seam is ice; _spine()
   paints the category member on top. */
/* An event chip is an OBJECT with its own ground, not a text style
   (DESIGN_DEPTH rule 7). It was `rgba(void, 0.92)` — a hand-rolled flat
   fill, which rule 0 retires: `widget_face()` IS the material and nothing
   may re-implement it. The parameters are what varies per place; the
   recipe never is. `glow=False` because a chip lives inside a day tile,
   and two shadows on one object is what made these apps read as stickers.
   The category SPINE survives: widget_face sets the seam on all four
   edges, and the declaration after it widens and recolours the left one,
   which `Calendar._spine` then overrides per category at USER + 2. */
.evchip {{{face(radius="9px", padding="2px 7px",
                over=[_wash(ICE_NAV, 0.42), _wash(ICE_DEEP, 0.16)])}
    border-left: 3px solid rgba(79, 127, 166, 0.45);
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.16)};
    font-size: 11px;
    margin: 1px 0;
}}
.evchip:hover {{ border-color: {ICE_HOVER}; }}
.evchip.done  {{ opacity: 0.45; }}
/* An urgent chip is the ONE place magma is a border in this window, and it is
   allowed here for the same reason `load_colour`'s hot band is allowed on
   Monitor: it is bound to a value the user set, not to chrome. It is still an
   EDGE and never a fill -- `#ff7847` as a background would put the loudest
   colour in the palette behind body text. */
.evchip.urgent {{ border-color: {rgba_str(MAGMA_HOT, 0.65)}; }}
.chipdot {{ min-width: 7px; min-height: 7px; border-radius: 999px; }}
.evmore {{ font-size: 10px; color: {GREY_TERTIARY}; padding-left: 4px; }}

/* ── week / day grids ─────────────────────────────────────────────── */
.hourlab {{ font-family: "JetBrainsMono Nerd Font"; font-size: 10px;
           color: {GREY_TERTIARY}; padding: 2px 8px 0 0; }}
.hourrow {{ border-top: 1px solid {rgba_str(ICE_SEAM, 0.35)};
           min-height: 46px; padding: 2px; }}
.hourrow.working {{ background: rgba(3, 7, 9, 0.34); }}
.hourrow.now     {{
    border-top-color: {ICE_HOVER};
    background: rgba(3, 7, 9, 0.34);
}}
.daycol  {{ border-left: 1px solid {rgba_str(ICE_SEAM, 0.35)}; }}
.daycol.today {{ background: rgba(3, 7, 9, 0.34); }}
.allday  {{ min-height: 30px; padding: 3px; }}
.colhead {{ padding: 4px 0; }}
.colhead.today .daynum {{ color: {ICE_PEAK}; }}

/* ── side panel ───────────────────────────────────────────────────── */
/* The same object one size up, standing on the rail's `surface` ground. */
.evrow {{{face(radius="12px", padding="8px 10px",
              over=[_wash(ICE_NAV, 0.46), _wash(ICE_DEEP, 0.18)])}
    border-left: 3px solid rgba(79, 127, 166, 0.45);
}}
.evrow:hover {{ border-color: {ICE_HOVER}; }}
.evtime {{ font-family: "JetBrainsMono Nerd Font"; font-size: 12px; }}

/* The agenda list is the rail's CONTENT, so it needs a ground of its own
   between the rail and the event rows -- otherwise the rail is one rung and
   the rows are the next, which is rule 1's two-rung ladder again, one level
   in. It is the same well the month grid stands in, at the sidebar's scale,
   and it is what makes "Nothing scheduled." read as an empty container
   rather than as blank window. */
.cal-agenda-well {{
    /* Same ruling as `.cal-grid-well`: the recess is the lip and the seam. */
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-radius: 14px;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.85)};
    padding: 8px;
}}
/* The selected day's name is the rail's ONE BRIGHT THING (rule 3), and it
   gets a band with a lit top edge so the panel has a head instead of
   starting with a floating label. */
.cal-dayband {{
    background-color: rgba(3, 7, 9, 0.34);
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.06)} 0%, {rgba_str(VOID, 0.34)} 100%);
    border: 1px solid {rgba_str(ICE_SEAM, 0.26)};
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.16)};
    border-radius: 12px;
    padding: 8px 12px;
}}
.cal-dayband label {{ color: {ICE_PEAK}; font-weight: 700; font-size: 17px; }}
/* The rail's own count, on the same three bands the tiles use, so the number
   in the sidebar and the pill on the tile can never disagree about how busy a
   day is -- they are one function, `day_load()`. */
.daycount {{
    border-radius: 999px;
    padding: 1px 9px;
    font-family: "JetBrains Mono"; font-size: 11px; font-weight: 700;
    color: {VOID};
}}
.daycount.some  {{ background-color: {LOAD_CALM}; }}
.daycount.full  {{ background-color: {LOAD_BUSY}; }}
.daycount.heavy {{ background-color: {LOAD_HOT}; }}
.daycount.quiet {{
    background-color: transparent;
    border: 1px solid {rgba_str(ICE_SEAM, 0.38)};
    color: {GREY_TERTIARY}; font-weight: 400;
}}
/* An agenda row is the biggest object in the rail, so it gets the widest
   category edge in the window and a lit top of its own. */
.evrow {{ box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.14)}; }}
.evrow.urgent {{ border-color: {rgba_str(MAGMA_HOT, 0.65)}; }}
/* CATEGORIES is a section label, so it is the DIMMEST rung, not a second
   heading competing with the day name. */
.cal-legend-head {{ font-family: "JetBrains Mono"; font-size: 10px;
                    font-weight: 700; letter-spacing: 0.24em;
                    color: {GREY_TERTIARY}; }}
.catdot {{ min-width: 8px; min-height: 8px; border-radius: 999px; }}
.emptyday {{ color: {GREY_TERTIARY}; font-size: 12px; }}
"""

DOW_FULL = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday",
            "Saturday", "Sunday")
DOW_SHORT = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")


def fmt_time(dt, cfg) -> str:
    """Clock string honouring the 24h/12h preference."""
    if cfg.get("time_24h", True):
        return dt.strftime("%H:%M")
    return dt.strftime("%-I:%M %p").lower()


# ══════════════════════════════════════════════════════════════════════
# The event wizard
# ══════════════════════════════════════════════════════════════════════

class EventDialog(Gtk.Window):
    """Create or edit one event. Used for both, because a create dialog and
    an edit dialog that drift apart is how a field ends up saveable but not
    editable."""

    def __init__(self, parent, cfg, when: date, item: dict | None = None,
                 on_saved=None):
        title = "Edit event" if item else "New event"
        super().__init__(transient_for=parent, modal=True, title=title)
        self.set_default_size(460, -1)
        self.cfg, self.item, self.on_saved = cfg, item, on_saved
        apply_glass(self, EXTRA_CSS)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.set_child(root)
        root.append(head_rule())

        form = Gtk.Grid(row_spacing=10, column_spacing=12)
        form.set_margin_top(18); form.set_margin_bottom(14)
        form.set_margin_start(20); form.set_margin_end(20)
        root.append(form)

        r = 0

        def label(text):
            l = Gtk.Label(label=text, xalign=1)
            l.add_css_class("subtle")
            return l

        self.title_e = Gtk.Entry(placeholder_text="What is it?")
        self.title_e.set_hexpand(True)
        self.title_e.connect("activate", lambda *_: self._save())
        form.attach(label("Title"), 0, r, 1, 1)
        form.attach(self.title_e, 1, r, 3, 1); r += 1

        # date + all-day
        self.date_e = Gtk.Entry(); self.date_e.set_max_width_chars(12)
        self.date_e.set_tooltip_text("YYYY-MM-DD")
        self.allday_sw = Gtk.Switch(); self.allday_sw.set_valign(Gtk.Align.CENTER)
        self.allday_sw.connect("notify::active", lambda *_: self._sync_times())
        drow = Gtk.Box(spacing=10)
        drow.append(self.date_e)
        adl = Gtk.Label(label="All day"); adl.add_css_class("subtle")
        drow.append(adl); drow.append(self.allday_sw)
        form.attach(label("Date"), 0, r, 1, 1)
        form.attach(drow, 1, r, 3, 1); r += 1

        # start / end
        self.start_e = Gtk.Entry(); self.start_e.set_max_width_chars(7)
        self.start_e.set_tooltip_text("HH:MM")
        self.end_e = Gtk.Entry(); self.end_e.set_max_width_chars(7)
        self.end_e.set_tooltip_text("HH:MM")
        trow = Gtk.Box(spacing=8)
        trow.append(self.start_e)
        arrow = Gtk.Label(label="→"); arrow.add_css_class("subtle")
        trow.append(arrow); trow.append(self.end_e)
        form.attach(label("Time"), 0, r, 1, 1)
        form.attach(trow, 1, r, 3, 1); r += 1

        # category
        self.cat_dd = Gtk.DropDown.new_from_strings(list(CATEGORIES))
        form.attach(label("Category"), 0, r, 1, 1)
        form.attach(self.cat_dd, 1, r, 3, 1); r += 1

        # repeat
        self.rep_dd = Gtk.DropDown.new_from_strings(
            [x.capitalize() for x in REPEATS])
        form.attach(label("Repeat"), 0, r, 1, 1)
        form.attach(self.rep_dd, 1, r, 3, 1); r += 1

        # reminder
        self.rem_dd = Gtk.DropDown.new_from_strings(
            [lbl for lbl, _ in REMIND_CHOICES])
        form.attach(label("Alert"), 0, r, 1, 1)
        form.attach(self.rem_dd, 1, r, 3, 1); r += 1

        self.loc_e = Gtk.Entry(placeholder_text="Where? (optional)")
        form.attach(label("Location"), 0, r, 1, 1)
        form.attach(self.loc_e, 1, r, 3, 1); r += 1

        self.notes_tv = Gtk.TextView()
        self.notes_tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        nsc = Gtk.ScrolledWindow(); nsc.set_child(self.notes_tv)
        nsc.set_size_request(-1, 78)
        nsc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        form.attach(label("Notes"), 0, r, 1, 1)
        form.attach(nsc, 1, r, 3, 1); r += 1

        self.err = Gtk.Label(xalign=0)
        self.err.add_css_class("dangerfg")
        self.err.set_margin_start(20); self.err.set_margin_end(20)
        root.append(self.err)

        # buttons
        btns = Gtk.Box(spacing=8)
        btns.set_margin_top(6); btns.set_margin_bottom(16)
        btns.set_margin_start(20); btns.set_margin_end(20)
        btns.set_halign(Gtk.Align.END)
        if item:
            dele = Gtk.Button(label="Delete"); dele.add_css_class("danger")
            dele.connect("clicked", self._delete)
            dele.set_halign(Gtk.Align.START); dele.set_hexpand(True)
            btns.append(dele)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: self.close())
        save = Gtk.Button(label="Save"); save.add_css_class("primary")
        save.connect("clicked", lambda *_: self._save())
        btns.append(cancel); btns.append(save)
        root.append(btns)

        self._fill(when)

        esc = Gtk.EventControllerKey()
        esc.connect("key-pressed", self._key)
        self.add_controller(esc)

    def _key(self, _c, keyval, _kc, _st):
        if keyval == Gdk.KEY_Escape:
            self.close()
            return True
        return False

    def _fill(self, when: date):
        it = self.item
        if it:
            start = datetime.fromisoformat(it["due"])
            self.title_e.set_text(it.get("title", ""))
            self.date_e.set_text(start.date().isoformat())
            self.start_e.set_text(start.strftime("%H:%M"))
            end = it.get("end")
            if end:
                try:
                    self.end_e.set_text(
                        datetime.fromisoformat(end).strftime("%H:%M"))
                except (ValueError, TypeError):
                    pass
            self.loc_e.set_text(it.get("location", "") or "")
            self.notes_tv.get_buffer().set_text(it.get("notes", "") or "")
            self.allday_sw.set_active(bool(it.get("all_day")))
            cat = it.get("category", "General")
            if cat in CATEGORIES:
                self.cat_dd.set_selected(list(CATEGORIES).index(cat))
            rep = (it.get("repeat") or "none").lower()
            if rep in REPEATS:
                self.rep_dd.set_selected(list(REPEATS).index(rep))
            lead = it.get("remind", -1)
            for i, (_l, m) in enumerate(REMIND_CHOICES):
                if m == lead:
                    self.rem_dd.set_selected(i)
                    break
        else:
            self.date_e.set_text(when.isoformat())
            nxt = (datetime.now() + timedelta(hours=1)).replace(
                minute=0, second=0, microsecond=0)
            self.start_e.set_text(nxt.strftime("%H:%M"))
            dur = int(self.cfg.get("default_duration", 60))
            self.end_e.set_text((nxt + timedelta(minutes=dur)).strftime("%H:%M"))
            lead = self.cfg.get("default_remind", -1)
            for i, (_l, m) in enumerate(REMIND_CHOICES):
                if m == lead:
                    self.rem_dd.set_selected(i)
                    break
        self._sync_times()

    def _sync_times(self):
        on = self.allday_sw.get_active()
        self.start_e.set_sensitive(not on)
        self.end_e.set_sensitive(not on)

    @staticmethod
    def _hhmm(text, fallback):
        try:
            h, m = (int(x) for x in text.strip().split(":", 1))
            if 0 <= h <= 23 and 0 <= m <= 59:
                return h, m
        except (ValueError, AttributeError):
            pass
        return fallback

    def _save(self):
        title = self.title_e.get_text().strip()
        if not title:
            self.err.set_text("Give the event a title.")
            return
        try:
            d = date.fromisoformat(self.date_e.get_text().strip())
        except ValueError:
            self.err.set_text("Date must look like 2026-08-11.")
            return

        all_day = self.allday_sw.get_active()
        if all_day:
            sh, sm = 0, 0
        else:
            sh, sm = self._hhmm(self.start_e.get_text(), (9, 0))
        start = datetime.combine(d, time(sh, sm))

        end_iso = None
        if not all_day:
            eh, em = self._hhmm(self.end_e.get_text(), (None, None))
            if eh is not None:
                end = datetime.combine(d, time(eh, em))
                if end <= start:
                    # An end before the start is the single most common typo
                    # in every calendar ever shipped. Roll to the next day
                    # rather than refusing to save what the user typed.
                    end += timedelta(days=1)
                end_iso = end.isoformat(timespec="minutes")

        buf = self.notes_tv.get_buffer()
        notes = buf.get_text(buf.get_start_iter(), buf.get_end_iter(), False)
        cat = list(CATEGORIES)[self.cat_dd.get_selected()]
        rep = list(REPEATS)[self.rep_dd.get_selected()]
        lead = REMIND_CHOICES[self.rem_dd.get_selected()][1]

        fields = dict(
            title=title, due=start.isoformat(timespec="minutes"),
            end=end_iso, notes=notes, category=cat, repeat=rep,
            remind=lead, location=self.loc_e.get_text().strip(),
            all_day=all_day,
        )
        if self.item:
            # Changing the time means the old alert no longer applies.
            if fields["due"] != self.item.get("due"):
                fields["notified"] = False
            update_item(self.item["id"], **fields)
        else:
            add_item(kind="event", **fields)
        if self.on_saved:
            self.on_saved()
        self.close()

    def _delete(self, _b):
        if self.item:
            delete_item(self.item["id"])
        if self.on_saved:
            self.on_saved()
        self.close()


# ══════════════════════════════════════════════════════════════════════
# The in-app settings panel (SPEC §3.1)
# ══════════════════════════════════════════════════════════════════════

class SettingsDialog(Gtk.Window):
    """Calendar's own preferences. Every control here writes straight to
    ~/.config/nyxus/calendar.json and calls back so the grid redraws --
    a preferences pane you have to restart the app to see is a placeholder."""

    def __init__(self, parent, cfg, on_changed):
        super().__init__(transient_for=parent, modal=True,
                         title="Nyxus Calendar — Settings")
        self.set_default_size(440, -1)
        self.cfg, self.on_changed = cfg, on_changed
        apply_glass(self, EXTRA_CSS)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.set_child(root)
        root.append(head_rule())

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(22); box.set_margin_end(22)
        root.append(box)

        def section(name):
            l = Gtk.Label(label=name.upper(), xalign=0)
            l.add_css_class("subtle")
            l.set_margin_top(10)
            box.append(l)

        def row(text, widget):
            r = Gtk.Box(spacing=12)
            lb = Gtk.Label(label=text, xalign=0); lb.set_hexpand(True)
            widget.set_valign(Gtk.Align.CENTER)
            r.append(lb); r.append(widget)
            r.add_css_class("card")
            r.set_margin_top(2)
            box.append(r)

        section("View")
        self.view_dd = Gtk.DropDown.new_from_strings(["Month", "Week", "Day"])
        self.view_dd.set_selected(
            {"month": 0, "week": 1, "day": 2}.get(cfg["default_view"], 0))
        self.view_dd.connect("notify::selected", self._changed)
        row("Open on", self.view_dd)

        self.ws_dd = Gtk.DropDown.new_from_strings(["Monday", "Sunday"])
        self.ws_dd.set_selected(0 if cfg["week_start"] == 0 else 1)
        self.ws_dd.connect("notify::selected", self._changed)
        row("Week starts on", self.ws_dd)

        self.wn_sw = Gtk.Switch(active=bool(cfg["show_week_numbers"]))
        self.wn_sw.connect("notify::active", self._changed)
        row("Show week numbers", self.wn_sw)

        self.t24_sw = Gtk.Switch(active=bool(cfg["time_24h"]))
        self.t24_sw.connect("notify::active", self._changed)
        row("24-hour clock", self.t24_sw)

        section("Day and week grids")
        self.dstart = Gtk.SpinButton.new_with_range(0, 23, 1)
        self.dstart.set_value(cfg["day_start_hour"])
        self.dstart.connect("value-changed", self._changed)
        row("Working day starts at", self.dstart)

        self.dend = Gtk.SpinButton.new_with_range(1, 24, 1)
        self.dend.set_value(cfg["day_end_hour"])
        self.dend.connect("value-changed", self._changed)
        row("Working day ends at", self.dend)

        section("New events")
        self.dur = Gtk.SpinButton.new_with_range(5, 480, 5)
        self.dur.set_value(cfg["default_duration"])
        self.dur.connect("value-changed", self._changed)
        row("Default length (minutes)", self.dur)

        self.rem_dd = Gtk.DropDown.new_from_strings(
            [lbl for lbl, _ in REMIND_CHOICES])
        for i, (_l, m) in enumerate(REMIND_CHOICES):
            if m == cfg["default_remind"]:
                self.rem_dd.set_selected(i)
                break
        self.rem_dd.connect("notify::selected", self._changed)
        row("Default alert", self.rem_dd)

        close = Gtk.Button(label="Done"); close.add_css_class("primary")
        close.set_halign(Gtk.Align.END); close.set_margin_top(14)
        close.connect("clicked", lambda *_: self.close())
        box.append(close)

    def _changed(self, *_a):
        c = self.cfg
        c["default_view"] = ["month", "week", "day"][self.view_dd.get_selected()]
        c["week_start"] = 0 if self.ws_dd.get_selected() == 0 else 6
        c["show_week_numbers"] = self.wn_sw.get_active()
        c["time_24h"] = self.t24_sw.get_active()
        c["day_start_hour"] = int(self.dstart.get_value())
        c["day_end_hour"] = int(self.dend.get_value())
        c["default_duration"] = int(self.dur.get_value())
        c["default_remind"] = REMIND_CHOICES[self.rem_dd.get_selected()][1]
        save_settings(c)
        self.on_changed()


# ══════════════════════════════════════════════════════════════════════
# Ice day cell — Calendar's signature object
# ══════════════════════════════════════════════════════════════════════

# ── WHAT DEPTH MEANS FOR A GRID ───────────────────────────────────────────
# ⚠ A month is 42 cells and it is the flattest shape in the build if every
# one of them is painted identically. Measured on the shipped app
# (docs/proof/depth-batch-c-0906/calendar-before.png):
# a plain Tuesday at (250,290) and a Saturday at (760,290) both measured
# #071318 — **dRGB (0, 0, 0)**. Forty-two boxes, one value, one outline.
# That is a spreadsheet, and it is what the owner meant by "one solid
# colours it needs deffition".
#
# So the grid does NOT get a card recipe wrapped round each cell. It gets a
# ladder of GROUNDS that carries the one thing a calendar grid actually
# knows — which days are which:
#
#     today / selected      the tile plus its glacier[0] tint and ring
#     a weekday             CELL_CROWN -> CELL_FOOT   (elevated ladder)
#     a weekend             one rung DOWN, so the week's shape is visible
#                           before you read a single letter
#     another month         the same, at 0.42 alpha, as before
#
# Every stop is derived from the shipped `elevated` / `surface` rungs by
# `_mix`, and the ramp runs the same direction the canonical stack runs —
# lit at the crown, falling to the foot. It is NOT a second glass recipe:
# `nyxus_glass` owns the material, and TRK-3275/3371 removed the last
# hand-rolled copy of it. A Cairo DrawingArea cannot take a CSS
# declaration, so the ladder is what a tile can wear.
# The construction is the one the owner APPROVED in Monitor on 2026-09-06
# ("monitor looks great so far thats what ive been trying to say needed to
# hapopem"): an opaque `elevated` floor with a LIFT of glacier[3] falling
# off downward — `nyxus_sysmon_gtk.LIFT_PILL`, at a lighter weight, because
# Monitor lifts a handful of badges and a month lifts forty-two tiles at
# once. Monitor's `ice_pill` states the rule for Cairo objects outright:
# "deliberately NOT the glass material ... built from two palette rungs and
# nothing else. If it ever needs the real face, the fix is to make it a
# widget, not to copy the recipe."
# ── THE LADDER, and it is the whole of "more in depth" for a month ────────
# Owner, 2026-09-06: "calander need more in depth in the design and look as
# well". A grid gets depth from the STATES IT ACTUALLY HAS, each landing on
# its own rung of `nyxus_appkit.GROUNDS`, not from forty-two identical cards:
#
#   rung  ground / on          what it is           why it sits there
#   ----  -------------------  -------------------  ----------------------
#    4    elevated / surface   a day with events    it has something in it
#    3    elevated / surface   an ordinary weekday  the working default
#    2    surface  / void      a weekend            the week's shape, read
#                                                   before a single letter
#    1    (rung 2/3) x0.42     another month        present, not yours
#
# The rungs differ by GROUND and by CROWN, and `draw_face` refuses a pair
# that is the same value, so rule 1 is enforced by the API rather than by
# my remembering it. today and selected sit above all four on their own
# glacier[0] tint and ring, which they already had.
# ⚠ 2026-09-07 — WIDENED. With the resting seam dropped to a hairline (see
# `IceDay._draw`) the crown is now the ONLY light on a resting tile, so the
# distance between these four numbers is the distance between the states. The
# old spread was 0.20..0.58, and 0.20 against 0.30 is not a difference anyone
# finds without a colour picker. Before -> after: rest 0.20 -> 0.10, day
# 0.30 -> 0.26, busy 0.42 -> 0.72, today 0.58 -> 0.95.
#: RULE 4, AND IT IS THE ONE THE OWNER NOTICED ON MONITOR. "CPU at 11% and
#: DISK at 85% are drawn in exactly the same colour" was the whole diagnosis
#: there, and a calendar has the identical defect in a different costume: an
#: empty Tuesday and a Tuesday with six things on it were the same colour, so
#: the month told you nothing until you read it. Monitor's answer was to bind
#: the colour to the number, and this is that answer for a day.
#:
#: The rungs are `nyxus_appkit.LOAD_CALM / LOAD_BUSY / LOAD_HOT` -- the SAME
#: three hexes Monitor ships, resolved through the shared module rather than
#: retyped, so a rung cannot move there and be left behind here.
#:
#: The denominator is a COUNT, not a percentage, and it is stated because the
#: ruler rule applies to it: 1-2 things is a normal day, 3-4 is a full one,
#: 5+ is a day someone should look at. An URGENT event jumps straight to hot
#: regardless of count, because one urgent thing IS the day.
LOAD_QUIET = 0         # nothing scheduled -- no colour, no pill
LOAD_SOME = 1          # 1-2  glacier
LOAD_FULL = 3          # 3-4  gold
LOAD_HEAVY = 5         # 5+   magma


def day_load(count: int, urgent: bool = False):
    """(colour, band-name) for a day carrying `count` things.

    Steps, never interpolates (rule 8), and an unreadable count is quiet --
    an unknown day must never shout, which is `load_colour`'s own rule.
    """
    if urgent and count:
        return LOAD_HOT, "heavy"
    try:
        n = int(count)
    except (TypeError, ValueError):
        return None, "quiet"
    if n <= LOAD_QUIET:
        return None, "quiet"
    if n < LOAD_FULL:
        return LOAD_CALM, "some"
    if n < LOAD_HEAVY:
        return LOAD_BUSY, "full"
    return LOAD_HOT, "heavy"


CROWN_BUSY = 0.72      # a full day catches the most light
CROWN_DAY = 0.26
CROWN_REST = 0.10      # a weekend, quieter
CROWN_TODAY = 0.95


def _cell_face(cr, x: float, y: float, w: float, h: float, rad: float, *,
               rest: bool, tint, seam: str, seam_a: float,
               crown: float, alpha: float) -> None:
    """One day tile, through the shared seam.

    `alpha` is the other-month rung and is applied to the WHOLE object at
    once through a Cairo group, rather than by fading each layer -- fading
    the layers individually is how a stack stops compositing the way the
    material does.
    """
    # ⚠ A WEEKEND IS QUIETER, NOT DEADER, AND THE DIFFERENCE IS MEASURABLE.
    # This read ("surface", "void") for a rest day -- and `surface` is
    # #040b0e, Manhattan 16 from void, INSIDE the near-void radius, before
    # the glaze pulls it further down. Photographed, a Saturday tile
    # measured (2, 6, 8): fourteen dead rectangles in the middle of the
    # month grid. The weekend already says it is a weekend through its
    # CROWN -- CROWN_REST 0.10 against CROWN_DAY 0.26, a light difference,
    # which is the right channel for "quieter" -- so the ground goes up to
    # the rung every other tile stands on and the distinction is unchanged.
    ground, under = "elevated", "surface"
    del rest                    # the signature keeps it; the ground no longer varies
    if alpha >= 0.999:
        draw_face(cr, x, y, w, h, radius=rad, ground=ground, on=under,
                  seam=seam, seam_alpha=seam_a, crown=crown, tint=tint)
        return
    cr.push_group()
    draw_face(cr, x, y, w, h, radius=rad, ground=ground, on=under,
              seam=seam, seam_alpha=seam_a, crown=crown, tint=tint)
    cr.pop_group_to_source()
    cr.paint_with_alpha(alpha)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """Calendar's tile radius, on the shared path builder.

    The clamp is the only thing local: a day tile is squarer than the generic
    surface (`w * 0.42`, not `w / 2`), which is what stops a 74px cell reading
    as a lozenge. The PATH itself is `nyxus_appkit.face_round_rect` — eleven
    files carried a copy of it and this one no longer does.
    """
    r = min(r, w * 0.42, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    face_round_rect(cr, x, y, w, h, r)


class IceDay(Gtk.Overlay):
    """One ice day cell. Calendar's signature object.

    Elevated body, seam bezel, peak crown; today wears a glacier[0] ring.
    Event chips stay GTK children (2px category spines), so they stay
    clickable. CSS must not paint a second rectangle under this.
    """

    def __init__(self, day: date, *, today: bool, selected: bool,
                 outside: bool, rest: bool = False, events: int = 0,
                 overflow: bool = False, urgent: bool = False,
                 this_week: bool = False) -> None:
        super().__init__()
        self._day = day
        self._today = today
        self._selected = selected
        self._outside = outside
        # `rest` is Saturday/Sunday, `events` is how many things are in the
        # day and `overflow` is whether more of them exist than fit. All
        # three are RUNGS on the lift ladder above — a grid's depth is the
        # states it has, not a card round every cell.
        self._rest = rest
        self._events = events
        self._overflow = overflow
        # `urgent` is rule 4's top band and `this_week` is the row the owner
        # is actually standing in. The week band is the change that reads from
        # across the room: seven tiles lift together, so the eye finds NOW
        # before it finds a single digit.
        self._urgent = urgent
        self._this_week = this_week
        self._load, self._band = day_load(events, urgent)
        self._hover = False
        self._kbd = False
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_size_request(74, 78)
        self.set_focusable(True)
        self.add_css_class("daycell")
        self.set_tooltip_text(day.strftime("%A, %-d %B %Y"))

        face = Gtk.DrawingArea()
        face.set_can_target(False)
        face.set_hexpand(True)
        face.set_vexpand(True)
        face.set_content_width(74)
        face.set_content_height(78)
        face.set_draw_func(self._draw)
        self._face = face
        self.set_child(face)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        body.set_hexpand(True)
        body.set_vexpand(True)
        # Top margin clears the Cairo day number. Side inset keeps chips
        # inside the roundrect so they do not square off the ice.
        # ⚠ 22 DID NOT CLEAR IT. The number is drawn at y=5 in a 15px face,
        # so it occupies to about y=26, and the first chip landed across
        # its baseline on every day that had one — visible on ten cells in
        # `calendar-after.png` at 21:20. An empty month cannot show this,
        # which is why the capture is seeded.
        body.set_margin_start(7)
        body.set_margin_end(6)
        body.set_margin_top(27)
        body.set_margin_bottom(6)
        self._body = body
        self.add_overlay(body)
        self.set_measure_overlay(body, True)

        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def add_chip(self, widget) -> None:
        self._body.append(widget)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._face.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._face.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._face.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._face.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        pad = 1.0
        w = max(width - 2 * pad, 4.0)
        h = max(height - 2 * pad, 4.0)
        rad = min(11.0, w * 0.18, h * 0.22)
        alpha = 0.42 if self._outside else 1.0

        # State is a TINT and a SEAM, layered ON the material -- never a
        # repaint of it. Exactly what `draw_face`'s `tint` / `seam` arguments
        # are for, and the reason this file no longer stacks its own fills.
        # ⚠ 2026-09-07, THE OWNER LOOKED AT THE PREVIOUS ROUND AND SAID IT
        # STILL NEEDED THE MONITOR LOOK. The states below were all present and
        # all MEASURABLE -- and none of them was visible across a room. A
        # distinction the eye cannot find in half a second has not been made
        # (DESIGN_DEPTH "The test"). Every alpha here was raised until the
        # state reads at a glance; the mechanism did not change, only how far
        # each rung is from its neighbour.
        #   today     0.12 -> 0.26   the one lit tile in the month
        #   selected  0.10 -> 0.18
        #   hover     0.10 -> 0.16
        #   has-events 0.14 -> 0.30  a full day is FULLER, not a shade darker
        #   weekend    none -> void 0.55   the week's shape, seen before a
        #                                  single letter is read
        # ⚠ TODAY IS NOT A LIT TILE, 2026-09-07 (owner ruling on
        # docs/proof/rulings-0907/rul0907-before-calendar.png). The tile
        # carried glacier[0] at 0.30 AND the ring around the number, so today
        # was said twice and the louder half was the one his widget does not
        # do at all: `MonthCalendar.qml` rings today on a DARK tile and that
        # is the whole statement. The ring below is untouched -- what goes is
        # the lift under it, and `self._today` no longer appears in the tint,
        # seam or crown ladders. `and not self._today` on `_selected` is the
        # load-bearing half: today opens SELECTED, so leaving the selected
        # rung in the chain would have re-lit exactly the tile this ruling
        # removes and the capture would have looked unchanged.
        if self._selected and not self._today:
            tint = (ICE_FOCUS, 0.20)
        elif self._hover:
            tint = (ICE_HOVER, 0.18)
        elif self._load:
            # THE DAY'S OWN COLOUR, AND IT IS THE POINT OF THIS ROUND. The
            # previous pass tinted every busy day the same glacier[3], which
            # said "something is here" and nothing else -- the DISK-at-85%-in-
            # idle-cyan defect, one domain over. The tile now wears the band
            # its own contents earn, so the month gains colour variation THE
            # DATA generates: different every month, different every week, and
            # magma being reserved everywhere else is exactly what makes a red
            # day mean something.
            tint = (self._load, 0.34 if self._band == "heavy" else 0.26)
        elif self._events:
            # ⚠ A DAY WITH SOMETHING IN IT IS ITS OWN RUNG, and `glaze` alone
            # cannot express it: glaze only deepens the fall TOWARD the ground
            # below, so a busier glaze makes a cell DARKER, not fuller.
            # Measured at 21:59 with glaze 0.42 against 0.30 the difference was
            # dRGB (1,1,1) -- invisible, and the same (0,0,0)-shaped defect
            # this pass exists to remove, one step milder.
            # A glacier[3] tint is the argument that does express it, and it
            # is an ARGUMENT rather than a recipe: the material is still
            # `draw_face`'s, laid on rather than replaced.
            tint = (ICE_DEEP, 0.30)
        elif self._rest and not self._this_week:
            # The weekend column, sunk. `rest` already picks the lower pair of
            # grounds (surface on void), but surface and elevated are FIVE
            # POINTS of RGB apart -- the exact quantity DESIGN_DEPTH's
            # diagnosis names as "not enough value to read as a distinct
            # surface". Sinking it toward void is what turns the pair into a
            # difference you can see, and it costs no new colour: void is the
            # rung already under everything.
            tint = (VOID, 0.70)
        elif self._rest:
            tint = (VOID, 0.34)
        elif self._this_week:
            # The current week is LIFTED, not tinted a colour: it must not
            # compete with the load bands above it for meaning. Peak ice at a
            # low alpha raises the whole row a rung without saying anything
            # the load colours are already saying.
            tint = (ICE_PEAK, 0.05)
        else:
            tint = None

        # ⚠ RULE 2, AND IT IS WHY THE GRID READ AS A SPREADSHEET. Every one
        # of the forty-two tiles carried a glacier[4] seam at 0.90 on ALL FOUR
        # SIDES, so the month was forty-two evenly outlined boxes -- which is
        # the shape DESIGN_DEPTH rule 2 names in as many words: "A box
        # outlined evenly on four sides reads as a table cell." The light in
        # this build comes from the CROWN, which is a top edge only.
        #
        # So the resting seam drops to a hairline and the crown does the work.
        # The bright ring is then RESERVED for the states that mean something
        # -- today, selected, hover, keyboard focus -- and because only those
        # four are outlined, an outline in this grid now carries information
        # instead of being the wallpaper.
        # ⚠ AND TODAY IS NOT A RINGED TILE EITHER (2026-09-07, same ruling).
        # A glacier[0] outline on the tile is a SECOND ring around the same
        # day, one shape out from the circle, and it is the shape hover and
        # keyboard focus already use. Today's tile now takes whatever rung
        # its own contents earn; keyboard focus keeps glacier[0], which is
        # the state that rung is for.
        if self._kbd:
            seam, seam_a = ICE_FOCUS, 0.95
        elif self._selected and not self._today:
            seam, seam_a = ICE_FOCUS, 0.88
        elif self._hover:
            seam, seam_a = ICE_HOVER, 0.95
        elif self._load:
            # The seam is the load colour as well, so a heavy day is ringed in
            # its own band rather than in the generic glacier hairline. This
            # is still an ARGUMENT to `draw_face`, never a second recipe.
            seam, seam_a = self._load, 0.72 if self._band == "heavy" else 0.52
        elif self._rest:
            seam, seam_a = ICE_SEAM, 0.16
        elif self._this_week:
            seam, seam_a = ICE_SEAM, 0.38
        else:
            seam, seam_a = ICE_SEAM, 0.22

        # The crown is the OVERFLOW cue as well as the light: a day carrying
        # more than its three chips catches more of it, so the "+2 more"
        # label is not the only thing that says so.
        # ⚠ CROWN_TODAY IS GONE FROM THE LADDER (2026-09-07, same ruling) and
        # it was the third lift: 0.95 against CROWN_DAY's 0.26 put the
        # brightest top-edge light in the month on today's tile. The constant
        # is kept DEFINED and unused so the value the widget does not have is
        # still findable; nothing reads it.
        if self._band == "heavy":
            crown = 0.90
        elif self._band == "full":
            crown = CROWN_BUSY
        elif self._band == "some":
            crown = 0.50
        elif self._rest:
            crown = CROWN_REST if not self._this_week else 0.22
        elif self._this_week:
            crown = 0.52
        else:
            crown = CROWN_DAY

        _cell_face(cr, pad, pad, w, h, rad,
                   rest=self._rest, tint=tint,
                   seam=seam, seam_a=seam_a, crown=crown, alpha=alpha)

        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("JetBrainsMono Nerd Font")
        desc.set_weight(
            Pango.Weight.BOLD if (self._today or self._selected)
            else Pango.Weight.SEMIBOLD)
        desc.set_size(int(15 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(str(self._day.day), -1)
        # Rule 3, the text ladder, applied to a grid: ONE BRIGHT THING per
        # cell. Every day number was glacier[5] before this, so forty-two
        # numbers were all the brightest thing on screen at once and none
        # of them meant anything. A number is a LABEL on an empty day and
        # the day's own reading on a full one.
        # ⚠ TODAY'S NUMBER IS TEAL, AND THE TILE RULING IS WHAT MADE THAT
        # POSSIBLE (2026-09-07). A previous lane measured this against
        # sec.7.3 -- "day numbers: GREY_MID; today TEAL #0aa2d6" -- and shipped
        # peak white anyway, because on the LIT glacier[0] tile the teal
        # number and the tile under it were the same hue at similar value and
        # the digit half-disappeared. With the lift removed the number sits on
        # `elevated` inside a glacier[0] ring: measured 6.4:1, and the teal now
        # reads as the widget's own "today" colour instead of a fourth
        # peak-white numeral competing with the ring around it. Re-tested both
        # ways side by side, see docs/proof/rulings-0907/.
        if self._today:
            type_h = TEAL_HOLIDAY
        elif self._selected:
            type_h = ICE_PEAK
        elif self._load:
            type_h = self._load
        elif self._hover:
            type_h = ICE_HOVER
        elif self._outside:
            type_h = GREY_TERTIARY
        else:
            type_h = GREY_TERTIARY
        # ── TODAY IS A RING AROUND THE NUMBER (2026-09-07, brief §7.4) ────
        # It was a second rounded rectangle inset 2.4px inside the whole
        # tile, stroked 1.4px in glacier[0]. That is not what the owner's
        # calendar widget does and `52.png` shows the difference plainly:
        # the widget draws a 20x20 CIRCLE, r10, around the DAY NUMBER --
        # fill `elevated`, a 1px glacier[0] border, and an 8x1 catch bar
        # across the top at y=3 in teal at 0.38 (0.70 on hover).
        #
        # Ringing the tile and ringing the number are different statements.
        # The tile ring competes with the hover and keyboard rings, which
        # are also tile-shaped, so three different meanings arrived in one
        # shape; the circle is unmistakably "this day" and nothing else in
        # the grid is round. §8's standard is the construction, not an
        # approximation of it, so this is `MonthCalendar.qml`'s geometry
        # transcribed -- the same 20/10/8/1/3 numbers, and TEAL rather than
        # glacier for the catch bar because that is the colour it names.
        tw, th = layout.get_pixel_size()
        num_x, num_y = 8.0, 5.0
        if self._today:
            cx = num_x + tw / 2.0
            cy = num_y + th / 2.0
            cr.save()
            cr.new_sub_path()
            cr.arc(cx, cy, RING_D / 2.0, 0, 2 * math.pi)
            cr.set_source_rgba(*_ice_rgba(ICE_ELEVATED, alpha))
            cr.fill_preserve()
            cr.set_line_width(1.0)
            cr.set_source_rgba(*_ice_rgba(ICE_FOCUS, alpha))
            cr.stroke()
            # The catch bar: 8 wide, 1 tall, 3 down from the ring's head.
            # Same trick as `_meter_fill()`'s catch-light and the crown --
            # a light on the TOP EDGE is what makes a dark disc read as an
            # object rather than as a hole.
            cr.rectangle(cx - RING_CATCH_W / 2.0,
                         cy - RING_D / 2.0 + RING_CATCH_Y, RING_CATCH_W, 1.0)
            cr.set_source_rgba(*_ice_rgba(
                TEAL_HOLIDAY,
                (0.70 if self._hover else 0.38) * alpha))
            cr.fill()
            cr.restore()

        cr.set_source_rgba(*_ice_rgba(type_h, alpha))
        cr.move_to(num_x, num_y)
        PangoCairo.show_layout(cr, layout)

        # RULE 7 -- THE COUNT IS AN OBJECT, NOT A TEXT STYLE, and it is the
        # second thing that makes a day announce itself. Before this round a
        # busy day said so only through a "+2 more" label BELOW three chips,
        # i.e. only on days too full to draw, and only if you read it. A
        # filled pill in the day's own band colour is legible at the size the
        # month is actually looked at, and it is the one place in this build
        # where the band is a FILL rather than an edge -- because here the
        # pill IS the value, the way Monitor's meter is.
        if self._load and not self._outside:
            n = str(self._events if self._events < 100 else "99+")
            plo = PangoCairo.create_layout(cr)
            pd = Pango.FontDescription()
            pd.set_family("JetBrainsMono Nerd Font")
            pd.set_weight(Pango.Weight.BOLD)
            pd.set_size(int(10 * Pango.SCALE))
            plo.set_font_description(pd)
            plo.set_text(n, -1)
            pw, ph = plo.get_pixel_size()
            pill_w = max(pw + 12.0, ph + 10.0)
            pill_h = ph + 5.0
            px = pad + w - pill_w - 7.0
            py = pad + 7.0
            _ice_roundrect(cr, px, py, pill_w, pill_h, pill_h / 2.0)
            cr.set_source_rgba(*_ice_rgba(self._load, 0.95 * alpha))
            cr.fill()
            # Void text on the band, because the band at 0.95 is the brightest
            # thing on the tile and anything but the ground under everything
            # would be a second bright value on one card (rule 3).
            cr.set_source_rgba(*_ice_rgba(VOID, 0.96 * alpha))
            cr.move_to(px + (pill_w - pw) / 2.0, py + 2.0)
            PangoCairo.show_layout(cr, plo)


# ══════════════════════════════════════════════════════════════════════
# Main window
# ══════════════════════════════════════════════════════════════════════

class Calendar(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Nyxus Calendar")
        # Wide and data-dense, per SPEC §1: a calendar is not a utility
        # window. This is the size a month of seven columns stops feeling
        # cramped at, measured rather than guessed.
        # ⚠ 2026-09-06, owner: "calander ... open way to big". Measured
        # floor is 1000x606 (docs/proof/depth-batch-c-0906/), so 1100x740
        # was reserving 100px of height the layout had already given back
        # when the grid was re-measured. This sits just above the floor,
        # and the matching windowrule in nyxus-hyprland-rules.conf — which
        # is what the compositor actually obeys — moved with it.
        self.set_default_size(1020, 640)

        self.cfg = load_settings()
        self.today = date.today()
        self.selected = self.today
        self.view = self.cfg.get("default_view", "month")
        self.anchor = date(self.today.year, self.today.month, 1)
        self.search = ""

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        # ⚠ NO DRAWN GROUND HERE, AND ITS REMOVAL IS THE FIX (2026-09-07).
        # This wrapped `root` in a drawn field before setting it -- a
        # Cairo ground behind the whole window, to lower a "near-void %"
        # metric
        # that has since been retired. The owner's calendar WIDGET -- the
        # reference for this app, `52.png` -- is flat dark ground with a
        # glacier ring on today and weekend numbers in their own colour.
        # That is the whole design: one shared material, and every bit of
        # colour spent on the small things standing on it.
        self.set_child(root)
        root.append(head_rule())
        root.append(self._build_header())

        body = Gtk.Box(spacing=14)
        body.set_margin_start(18); body.set_margin_end(18)
        body.set_margin_bottom(16)
        body.set_vexpand(True)
        root.append(body)

        self.stack = Gtk.Stack()
        self.stack.set_hexpand(True); self.stack.set_vexpand(True)
        self.month_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.week_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.day_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        # THE AGENDA VIEW (TRK-3854). What this app could not do: answer
        # "what is coming up" across more than one day. Month shows density
        # and hides detail; week and day both stop at their own edge; the
        # rail lists exactly ONE day. So the question everybody actually
        # asks a calendar -- what is next -- had no view.
        self.agenda_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.stack.add_named(self.month_box, "month")
        self.stack.add_named(self.week_box, "week")
        self.stack.add_named(self.day_box, "day")
        self.stack.add_named(self.agenda_box, "agenda")
        body.append(self.stack)
        body.append(self._build_side())

        self._install_keys()
        self._rebuild()

        # Reminder alerts. 30s is frequent enough that a "5 minutes before"
        # alert is never more than half a minute late, and cheap: the store
        # is a small JSON file and due_alerts() short-circuits on the
        # remind == -1 default that most items carry.
        GLib.timeout_add_seconds(30, self._tick_alerts)

    # ── chrome ────────────────────────────────────────────────────────
    def _build_header(self):
        head = Gtk.Box(spacing=8)
        head.add_css_class("cal-headband")
        head.set_margin_bottom(8)

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        brand.set_valign(Gtk.Align.CENTER)
        kicker = Gtk.Label(label="CALENDAR", xalign=0)
        kicker.add_css_class("cal-kicker")
        brand.append(kicker)
        head.append(brand)

        # `48.png` -- three JOBS on this band, three weights. See the
        # `.cal-nav` / `.cal-today` / `.viewseg` block in CSS: navigation is
        # quiet, the view segment is the one piece of STATE, and `New event`
        # is the only action loud enough to be found without reading.
        prev = Gtk.Button(label="‹"); prev.add_css_class("cal-nav")
        prev.set_tooltip_text("Previous")
        prev.connect("clicked", lambda *_: self._shift(-1))
        nxt = Gtk.Button(label="›"); nxt.add_css_class("cal-nav")
        nxt.set_tooltip_text("Next")
        nxt.connect("clicked", lambda *_: self._shift(1))
        tod = Gtk.Button(label="Today"); tod.add_css_class("cal-today")
        tod.set_tooltip_text("Jump back to today")
        tod.connect("clicked", lambda *_: self._go_today())
        head.append(prev); head.append(nxt); head.append(tod)

        self.range_lbl = Gtk.Label(xalign=0)
        self.range_lbl.add_css_class("cal-range")
        self.range_lbl.set_hexpand(True)
        self.range_lbl.set_margin_start(6)
        head.append(self.range_lbl)

        # segmented view switcher
        # ⚠ ONE OBJECT, NOT FOUR. `.linked` alone drew four separately
        # bordered pills; `.cal-segbar` is the recessed track they slide in,
        # which is the shape that says "pick one of these". `.ghost` is gone
        # from the buttons because a ghost has its own border and the track
        # already provides the only one this control gets.
        seg = Gtk.Box(); seg.add_css_class("linked")
        seg.add_css_class("cal-segbar")
        seg.set_valign(Gtk.Align.CENTER)
        self.seg_btns = {}
        for key, lbl in (("month", "Month"), ("week", "Week"), ("day", "Day"),
                         ("agenda", "Agenda")):
            b = Gtk.ToggleButton(label=lbl)
            b.add_css_class("viewseg")
            b.connect("toggled", self._seg_toggled, key)
            seg.append(b)
            self.seg_btns[key] = b
        head.append(seg)

        self.search_e = Gtk.SearchEntry()
        self.search_e.set_placeholder_text("Search events")
        self.search_e.set_max_width_chars(18)
        self.search_e.connect("search-changed", self._on_search)
        head.append(self.search_e)

        new = Gtk.Button(label="＋ New event"); new.add_css_class("primary")
        new.set_tooltip_text("Create an event (Ctrl+N)")
        new.connect("clicked", lambda *_: self._new_event())
        head.append(new)

        new.set_valign(Gtk.Align.CENTER)
        gear = Gtk.Button(label="⚙"); gear.add_css_class("cal-gear")
        gear.set_tooltip_text("Nyxus Calendar settings")
        gear.connect("clicked", lambda *_: self._open_settings())
        head.append(gear)
        return head

    def _build_side(self):
        side = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        side.add_css_class("cal-side")
        side.set_size_request(258, -1)

        self.daytitle = Gtk.Label(xalign=0)
        self.daytitle.add_css_class("title")
        band = Gtk.Box(spacing=8)
        band.add_css_class("cal-dayband")
        self.daytitle.set_hexpand(True)
        band.append(self.daytitle)
        # The rail's own load pill, on `day_load()`'s bands -- the SAME
        # function the tiles use, so the sidebar and the grid can never
        # disagree about how busy a day is.
        self.daycount = Gtk.Label(label="0")
        self.daycount.add_css_class("daycount")
        self.daycount.add_css_class("quiet")
        self.daycount.set_valign(Gtk.Align.CENTER)
        self._daycount_band = "quiet"
        band.append(self.daycount)
        side.append(band)

        addrow = Gtk.Box(spacing=6)
        self.quick = Gtk.Entry(placeholder_text="Quick add an event…")
        self.quick.set_hexpand(True)
        self.quick.connect("activate", lambda *_: self._quick_add())
        ab = Gtk.Button(label="Add"); ab.add_css_class("primary")
        ab.set_tooltip_text("Add to the selected day")
        ab.connect("clicked", lambda *_: self._quick_add())
        addrow.append(self.quick); addrow.append(ab)
        side.append(addrow)

        self.daylist = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.daylist.add_css_class("navigation-sidebar")
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(self.daylist)
        agenda = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, vexpand=True)
        agenda.add_css_class("cal-agenda-well")
        agenda.append(sc)
        side.append(agenda)

        # category legend / filter
        leg = Gtk.Label(label="CATEGORIES", xalign=0)
        leg.add_css_class("cal-legend-head")
        side.append(leg)
        self.cat_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        side.append(self.cat_box)
        self._build_legend()
        return side

    def _build_legend(self):
        while (c := self.cat_box.get_first_child()):
            self.cat_box.remove(c)
        hidden = set(self.cfg.get("hidden_categories", []))
        for cat in CATEGORIES:
            row = Gtk.Box(spacing=8)
            chk = Gtk.CheckButton(active=cat not in hidden)
            chk.set_tooltip_text(f"Show {cat} events")
            chk.connect("toggled", self._toggle_cat, cat)
            dot = Gtk.Box(); dot.add_css_class("catdot")
            dot.set_valign(Gtk.Align.CENTER)
            self._paint(dot, CATEGORY_COLOUR.get(cat, ICE_SEAM))
            lb = Gtk.Label(label=cat, xalign=0); lb.set_hexpand(True)
            row.append(chk); row.append(dot); row.append(lb)
            self.cat_box.append(row)

    # ⚠ Both of these load at USER + 2, and the +2 is the whole point.
    # Category colour is DATA -- one of seven per event -- so it is applied
    # per widget rather than as seven near-identical rules in EXTRA_CSS.
    # The first attempt used PRIORITY_APPLICATION + 10 (610), which loses to
    # nyxus_glass at USER + 1 (801), and every category dot rendered
    # invisible. Photographed 2026-08-11. Anything that must beat the shared
    # sheets has to sit above them, not above the app default.
    @staticmethod
    def _paint(widget, colour):
        prov = Gtk.CssProvider()
        prov.load_from_data(
            ("* { background-color: %s; }" % colour).encode())
        widget.get_style_context().add_provider(
            prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 2)

    @staticmethod
    def _spine(widget, colour):
        prov = Gtk.CssProvider()
        prov.load_from_data(
            ("* { border-left-color: %s; }" % colour).encode())
        widget.get_style_context().add_provider(
            prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 2)

    def _toggle_cat(self, btn, cat):
        hidden = set(self.cfg.get("hidden_categories", []))
        if btn.get_active():
            hidden.discard(cat)
        else:
            hidden.add(cat)
        self.cfg["hidden_categories"] = sorted(hidden)
        save_settings(self.cfg)
        self._rebuild()

    def _install_keys(self):
        k = Gtk.EventControllerKey()
        k.connect("key-pressed", self._key)
        self.add_controller(k)

    def _key(self, _c, keyval, _kc, state):
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        if ctrl and keyval in (Gdk.KEY_n, Gdk.KEY_N):
            self._new_event(); return True
        if ctrl and keyval in (Gdk.KEY_f, Gdk.KEY_F):
            self.search_e.grab_focus(); return True
        if ctrl and keyval in (Gdk.KEY_comma,):
            self._open_settings(); return True

        # ⚠ Everything below is a BARE letter. Without this guard, typing
        # "meeting" into the search box or the quick-add entry would jump to
        # Month view on the m, Week on the... every calendar that binds bare
        # keys gets this wrong once. Only act when focus is not in a text
        # surface.
        focus = self.get_focus()
        if isinstance(focus, (Gtk.Entry, Gtk.SearchEntry, Gtk.TextView,
                              Gtk.SpinButton, Gtk.EditableLabel)):
            return False
        if keyval == Gdk.KEY_m:
            self._set_view("month"); return True
        if keyval == Gdk.KEY_w:
            self._set_view("week"); return True
        if keyval == Gdk.KEY_d:
            self._set_view("day"); return True
        if keyval == Gdk.KEY_a:
            self._set_view("agenda"); return True
        if keyval == Gdk.KEY_t:
            self._go_today(); return True
        if keyval == Gdk.KEY_Left:
            self._shift(-1); return True
        if keyval == Gdk.KEY_Right:
            self._shift(1); return True
        return False

    # ── navigation ────────────────────────────────────────────────────
    def _seg_toggled(self, btn, key):
        if btn.get_active() and self.view != key:
            self._set_view(key)
        elif not btn.get_active() and self.view == key:
            btn.set_active(True)          # a segmented control cannot be empty

    def _set_view(self, key):
        self.view = key
        self._rebuild()

    def _shift(self, n):
        if self.view == "agenda":
            # A page of the agenda is its own span, so the arrows page
            # through what is coming rather than doing nothing (a control
            # that is present and inert is the dead-toggle defect).
            self.selected += timedelta(days=AGENDA_SPAN * n)
            self.anchor = self.selected
            self._rebuild()
            return
        if self.view == "month":
            y, m = self.anchor.year, self.anchor.month + n
            y += (m - 1) // 12
            m = (m - 1) % 12 + 1
            self.anchor = date(y, m, 1)
        elif self.view == "week":
            self.selected += timedelta(weeks=n)
            self.anchor = self.selected
        else:
            self.selected += timedelta(days=n)
            self.anchor = self.selected
        self._rebuild()

    def _go_today(self):
        self.today = date.today()
        self.selected = self.today
        self.anchor = date(self.today.year, self.today.month, 1) \
            if self.view == "month" else self.today
        # In the agenda `selected` is the START of the page, so "today"
        # means "start the list here" rather than "highlight a cell".
        self._rebuild()

    def _on_search(self, entry):
        self.search = entry.get_text().strip().lower()
        self._rebuild()

    # ── data ──────────────────────────────────────────────────────────
    def _visible(self, item) -> bool:
        if item.get("category", "General") in \
                set(self.cfg.get("hidden_categories", [])):
            return False
        if self.search:
            hay = " ".join((
                item.get("title", "") or "", item.get("notes", "") or "",
                item.get("location", "") or "",
                item.get("category", "") or "")).lower()
            if self.search not in hay:
                return False
        return True

    def _events(self, start: date, end: date):
        return [(w, i) for w, i in items_between(start, end) if self._visible(i)]

    def _week_start(self, d: date) -> date:
        """Monday-first or Sunday-first, honouring the preference."""
        if self.cfg.get("week_start", 0) == 0:
            return d - timedelta(days=d.weekday())
        return d - timedelta(days=(d.weekday() + 1) % 7)

    def _dow_names(self):
        if self.cfg.get("week_start", 0) == 0:
            return DOW_SHORT
        return DOW_SHORT[6:] + DOW_SHORT[:6]

    # ── rendering ─────────────────────────────────────────────────────
    def _rebuild(self):
        for key, b in self.seg_btns.items():
            b.handler_block_by_func(self._seg_toggled)
            b.set_active(key == self.view)
            b.handler_unblock_by_func(self._seg_toggled)
        self.stack.set_visible_child_name(self.view)
        if self.view == "month":
            self._build_month()
        elif self.view == "week":
            self._build_week()
        elif self.view == "agenda":
            self._build_agenda()
        else:
            self._build_day()
        self._build_side_list()

    @staticmethod
    def _clear(box):
        while (c := box.get_first_child()):
            box.remove(c)

    def _chip(self, when, item, show_time=True):
        """One event chip: category spine, time, title. Click opens the
        editor -- every event on every grid is editable, which is what
        stops this being a read-only picture of a calendar."""
        chip = Gtk.Box(spacing=5)
        chip.add_css_class("evchip")
        cat_col = CATEGORY_COLOUR.get(item.get("category", "General"), ICE_SEAM)
        if item.get("done"):
            chip.add_css_class("done")
        if item.get("category") == "Urgent":
            chip.add_css_class("urgent")
        self._spine(chip, cat_col)
        # RULE 6/7 -- the category was a 2 PIXEL EDGE and nothing else, which
        # at the size a month cell is actually looked at is not a colour, it
        # is an artefact. A filled dot is the same information at a size the
        # eye resolves, and it costs no new hue: it is the identical
        # `CATEGORY_COLOUR` member the spine was already using.
        dot = Gtk.Box()
        dot.add_css_class("chipdot")
        dot.set_valign(Gtk.Align.CENTER)
        self._paint(dot, cat_col)
        chip.append(dot)
        if show_time and not item.get("all_day"):
            t = Gtk.Label(label=fmt_time(when, self.cfg))
            t.add_css_class("evtime"); t.add_css_class("subtle")
            chip.append(t)
        ttl = Gtk.Label(label=item.get("title", ""), xalign=0)
        ttl.set_ellipsize(Pango.EllipsizeMode.END)
        ttl.set_hexpand(True)
        chip.append(ttl)
        chip.set_tooltip_text(self._tooltip(when, item))
        click = Gtk.GestureClick()
        click.connect("released", lambda *_a, it=item: self._edit_event(it))
        chip.add_controller(click)
        return chip

    def _tooltip(self, when, item):
        bits = [item.get("title", "")]
        if item.get("all_day"):
            bits.append("All day")
        else:
            line = fmt_time(when, self.cfg)
            if item.get("end"):
                try:
                    line += " – " + fmt_time(
                        datetime.fromisoformat(item["end"]), self.cfg)
                except (ValueError, TypeError):
                    pass
            bits.append(line)
        bits.append(item.get("category", "General"))
        if item.get("location"):
            bits.append("📍 " + item["location"])
        if item.get("notes"):
            bits.append("")
            bits.append(item["notes"][:160])
        return "\n".join(b for b in bits if b)

    # ── month ─────────────────────────────────────────────────────────
    def _build_month(self):
        self._clear(self.month_box)
        self.range_lbl.set_text(self.anchor.strftime("%B %Y"))

        show_wn = bool(self.cfg.get("show_week_numbers", True))
        col0 = 1 if show_wn else 0

        dow = Gtk.Grid(column_homogeneous=False, column_spacing=6)
        dow.add_css_class("cal-dowband")
        if show_wn:
            sp = Gtk.Label(label="wk"); sp.add_css_class("weeknum")
            dow.attach(sp, 0, 0, 1, 1)
        # `_dow_names()` honours the week-start preference, so "which two are
        # the weekend" is a position that MOVES. It is derived from the same
        # rotation the names come from rather than assumed to be the last two.
        names = list(self._dow_names())
        first_dow = 0 if self.cfg.get("week_start", 0) == 0 else 6
        for i, d in enumerate(names):
            l = Gtk.Label(label=d.upper()); l.add_css_class("dowhead")
            if (first_dow + i) % 7 >= 5:
                l.add_css_class("rest")
            l.set_hexpand(True)
            dow.attach(l, col0 + i, 0, 1, 1)
        self.month_box.append(dow)

        grid = Gtk.Grid(column_homogeneous=False, column_spacing=6,
                        row_spacing=6)
        grid.add_css_class("cal-grid-well")
        grid.set_vexpand(True)
        self.month_box.append(grid)

        first = date(self.anchor.year, self.anchor.month, 1)
        start = self._week_start(first)
        end = start + timedelta(days=41)
        by_day: dict[date, list] = {}
        for when, it in self._events(start, end):
            by_day.setdefault(when.date(), []).append((when, it))

        # The week the owner is standing in, computed from the SAME
        # `_week_start` the grid is laid out with, so it cannot disagree with
        # the rows on screen when the week-start preference changes.
        week_start = self._week_start(self.today)
        week_end = week_start + timedelta(days=6)

        for idx in range(42):
            d = start + timedelta(days=idx)
            row, col = idx // 7, idx % 7
            if show_wn and col == 0:
                wn = Gtk.Label(label=str(d.isocalendar()[1]))
                wn.add_css_class("weeknum")
                if week_start <= d <= week_start + timedelta(days=6):
                    # The gutter says which row is NOW as well, so the week
                    # band is legible even on a month with nothing scheduled
                    # in it -- the state must not depend on the data.
                    wn.add_css_class("nowweek")
                wn.set_valign(Gtk.Align.START)
                grid.attach(wn, 0, row, 1, 1)

            todays_all = by_day.get(d, [])
            # "Urgent" is a CATEGORY the user picks in the editor, so the top
            # band is the user's own judgement rather than a heuristic this
            # file invents. `nyxus_agenda.CATEGORIES` is the authority for the
            # spelling; a category that is filtered out of the view is filtered
            # out of the count too, because a colour must describe what is on
            # screen and not what is hidden behind a checkbox.
            cell = IceDay(
                d,
                today=(d == self.today),
                selected=(d == self.selected),
                outside=(d.month != self.anchor.month),
                rest=(d.weekday() >= 5),
                events=len(todays_all),
                overflow=len(todays_all) > 3,
                urgent=any(i.get("category") == "Urgent"
                           for _w, i in todays_all),
                this_week=(week_start <= d <= week_end),
            )
            todays = todays_all
            for when, it in todays[:3]:
                cell.add_chip(self._chip(when, it))
            if len(todays) > 3:
                more = Gtk.Label(label=f"+{len(todays) - 3} more", xalign=0)
                more.add_css_class("evmore")
                cell.add_chip(more)

            click = Gtk.GestureClick()
            click.connect("released", self._pick_day, d)
            cell.add_controller(click)

            dbl = Gtk.GestureClick()
            dbl.set_button(1)
            dbl.connect("pressed", self._maybe_new, d)
            cell.add_controller(dbl)

            grid.attach(cell, col0 + col, row, 1, 1)

    def _maybe_new(self, gesture, n_press, _x, _y, d):
        if n_press == 2:
            self.selected = d
            self._new_event()

    def _pick_day(self, _g, _n, _x, _y, d):
        self.selected = d
        if self.view == "month" and d.month != self.anchor.month:
            self.anchor = date(d.year, d.month, 1)
            self._rebuild()
        else:
            self._rebuild()

    # ── week ──────────────────────────────────────────────────────────
    def _build_week(self):
        self._clear(self.week_box)
        # ⚠ `selected`, NOT `anchor`, AND THE ASYMMETRY IS THE BUG.
        # `_build_day` already reads `self.selected`; this read `self.anchor`,
        # which the Month view keeps pinned to the FIRST OF THE MONTH. So
        # switching Month -> Week showed the week containing the 1st rather
        # than the week containing today: photographed 2026-09-07 with today
        # Monday 7 September and three events on it, and the header read
        # "31 Aug - 6 Sep 2026" over an empty grid.
        #
        # It hid because it self-corrects: `_shift` and `_go_today` both set
        # `anchor = selected` for the non-month views, so ONE arrow press or
        # one Today click makes it right and it never looks wrong twice. The
        # states where it bites are the two nobody tests -- the first render
        # after switching from Month, and a launch with `default_view: week`,
        # where the app opens on an empty week.
        #
        # ⚠ It reproduces identically against HEAD's committed copy, so it is
        # NOT from tonight's Agenda work; verified by rendering both builds
        # from the same seeded store (`calendar-week-before.png`).
        start = self._week_start(self.selected)
        days = [start + timedelta(days=i) for i in range(7)]
        if start.month == days[6].month:
            self.range_lbl.set_text(
                f"{start.strftime('%-d')}–{days[6].strftime('%-d %B %Y')}")
        else:
            self.range_lbl.set_text(
                f"{start.strftime('%-d %b')} – {days[6].strftime('%-d %b %Y')}")

        by_day: dict[date, list] = {}
        for when, it in self._events(days[0], days[6]):
            by_day.setdefault(when.date(), []).append((when, it))

        # column headers
        head = Gtk.Grid(column_homogeneous=False, column_spacing=0)
        spacer = Gtk.Label(label=""); spacer.set_size_request(52, -1)
        head.attach(spacer, 0, 0, 1, 1)
        for i, d in enumerate(days):
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
            col.add_css_class("colhead")
            col.set_hexpand(True)
            if d == self.today:
                col.add_css_class("today")
            nm = Gtk.Label(label=DOW_SHORT[d.weekday()].upper())
            nm.add_css_class("dowhead")
            num = Gtk.Label(label=str(d.day))
            num.add_css_class("daynum")
            if d == self.today:
                num.add_css_class("icefg")
            col.append(nm); col.append(num)
            click = Gtk.GestureClick()
            click.connect("released", self._pick_day, d)
            col.add_controller(click)
            head.attach(col, i + 1, 0, 1, 1)
        self.week_box.append(head)

        # all-day band
        band = Gtk.Grid(column_homogeneous=False, column_spacing=0)
        lb = Gtk.Label(label="all day"); lb.add_css_class("hourlab")
        lb.set_size_request(52, -1)
        band.attach(lb, 0, 0, 1, 1)
        any_allday = False
        for i, d in enumerate(days):
            cellb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            cellb.add_css_class("allday"); cellb.add_css_class("daycol")
            cellb.set_hexpand(True)
            for when, it in by_day.get(d, []):
                if it.get("all_day"):
                    cellb.append(self._chip(when, it, show_time=False))
                    any_allday = True
            band.attach(cellb, i + 1, 0, 1, 1)
        if any_allday:
            self.week_box.append(band)

        # hour grid
        grid = Gtk.Grid(column_homogeneous=False, column_spacing=0)
        h0 = int(self.cfg.get("day_start_hour", 7))
        h1 = int(self.cfg.get("day_end_hour", 22))
        now = datetime.now()
        for r, hour in enumerate(range(24)):
            hl = Gtk.Label(label=f"{hour:02d}", xalign=1)
            hl.add_css_class("hourlab")
            hl.set_size_request(52, -1)
            hl.set_valign(Gtk.Align.START)
            grid.attach(hl, 0, r, 1, 1)
            for i, d in enumerate(days):
                cellb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
                cellb.add_css_class("hourrow"); cellb.add_css_class("daycol")
                cellb.set_hexpand(True)
                if h0 <= hour < h1:
                    cellb.add_css_class("working")
                if d == self.today:
                    cellb.add_css_class("today")
                    if hour == now.hour:
                        cellb.add_css_class("now")
                for when, it in by_day.get(d, []):
                    if not it.get("all_day") and when.hour == hour:
                        cellb.append(self._chip(when, it))
                g = Gtk.GestureClick()
                g.connect("pressed", self._slot_new, d, hour)
                cellb.add_controller(g)
                grid.attach(cellb, i + 1, r, 1, 1)

        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(grid)
        self.week_box.append(sc)
        GLib.idle_add(self._scroll_to_hour, sc, h0)

    def _slot_new(self, gesture, n_press, _x, _y, d, hour):
        """Double-click an empty hour to create an event already filled in
        with that day and that time -- the single most-used gesture in every
        week view there is."""
        if n_press != 2:
            return
        self.selected = d
        dlg = EventDialog(self, self.cfg, d, None, self._rebuild)
        dlg.start_e.set_text(f"{hour:02d}:00")
        dur = int(self.cfg.get("default_duration", 60))
        endt = (datetime.combine(d, time(hour, 0)) + timedelta(minutes=dur))
        dlg.end_e.set_text(endt.strftime("%H:%M"))
        dlg.present()

    @staticmethod
    def _scroll_to_hour(sc, hour):
        """Open the week/day grid on the working day rather than at 00:00."""
        try:
            adj = sc.get_vadjustment()
            adj.set_value(min(adj.get_upper(), hour / 24.0 * adj.get_upper()))
        except Exception:
            pass
        return False

    # ── day ───────────────────────────────────────────────────────────
    def _build_day(self):
        self._clear(self.day_box)
        d = self.selected
        self.range_lbl.set_text(d.strftime("%A %-d %B %Y"))
        evs = self._events(d, d)

        band = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        band.add_css_class("allday")
        allday = [(w, i) for w, i in evs if i.get("all_day")]
        if allday:
            hdr = Gtk.Label(label="ALL DAY", xalign=0)
            hdr.add_css_class("dowhead")
            band.append(hdr)
            for when, it in allday:
                band.append(self._chip(when, it, show_time=False))
            self.day_box.append(band)

        grid = Gtk.Grid(column_homogeneous=False, column_spacing=0)
        h0 = int(self.cfg.get("day_start_hour", 7))
        h1 = int(self.cfg.get("day_end_hour", 22))
        now = datetime.now()
        for r, hour in enumerate(range(24)):
            hl = Gtk.Label(label=f"{hour:02d}:00", xalign=1)
            hl.add_css_class("hourlab")
            hl.set_size_request(64, -1)
            hl.set_valign(Gtk.Align.START)
            grid.attach(hl, 0, r, 1, 1)
            cellb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
            cellb.add_css_class("hourrow")
            cellb.set_hexpand(True)
            if h0 <= hour < h1:
                cellb.add_css_class("working")
            if d == self.today and hour == now.hour:
                cellb.add_css_class("now")
            for when, it in evs:
                if not it.get("all_day") and when.hour == hour:
                    cellb.append(self._chip(when, it))
            g = Gtk.GestureClick()
            g.connect("pressed", self._slot_new, d, hour)
            cellb.add_controller(g)
            grid.attach(cellb, 1, r, 1, 1)

        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(grid)
        self.day_box.append(sc)
        GLib.idle_add(self._scroll_to_hour, sc, h0)

    # ── side panel ────────────────────────────────────────────────────
    def _build_agenda(self):
        """The next `AGENDA_SPAN` days, grouped by day, empty days omitted.

        ⚠ EMPTY DAYS ARE OMITTED AND THAT IS THE WHOLE POINT. A list with a
        heading for every date is a month view with worse density; what makes
        an agenda useful is that it is exactly as long as you are busy. The
        span is stated on the range label so a short list reads as "nothing
        booked" rather than as a truncated one.
        """
        self._clear(self.agenda_box)
        start = self.selected
        end = start + timedelta(days=AGENDA_SPAN - 1)
        self.range_lbl.set_text(
            "%s – %s" % (start.strftime("%-d %b"), end.strftime("%-d %b %Y")))

        evs = self._events(start, end)
        by_day = {}
        for when, it in evs:
            by_day.setdefault(when.date(), []).append((when, it))

        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        col.set_margin_end(6)
        sc.set_child(col)
        well = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        well.add_css_class("cal-grid-well")
        well.set_vexpand(True)
        well.append(sc)
        self.agenda_box.append(well)

        if not by_day:
            # ⚠ THIS IS THE STATE HIS CALENDAR IS ACTUALLY IN -- his agenda
            # store is empty -- so it is the state that had the whole window
            # to itself, and it spent it on one dim label pinned to the top
            # left corner. An empty state is an OBJECT.
            col.append(empty_plate(
                icon="\u25f7",
                title="Nothing in the next %d days." % AGENDA_SPAN))
            return

        for d in sorted(by_day):
            rows = sorted(by_day[d], key=lambda p: p[0])
            urgent = any(i.get("category") == "Urgent" for _w, i in rows)
            _c, band = day_load(len(rows), urgent)

            head = Gtk.Box(spacing=8)
            head.add_css_class("ag-dayhead")
            if d == self.today:
                head.add_css_class("today")
            name = Gtk.Label(label=d.strftime("%a %-d %B"), xalign=0)
            name.add_css_class("ag-dayname")
            name.set_hexpand(True)
            head.append(name)
            if d == self.today:
                now = Gtk.Label(label="TODAY")
                now.add_css_class("ag-todaypill")
                now.set_valign(Gtk.Align.CENTER)
                head.append(now)
            # ⚠ RULE 4, AND IT OUTRANKS THE ACCENT. This count wears the
            # SAME load band the month grid and the rail already use, not
            # the app's identity teal: how busy a day is MEANS something
            # and which app you are in does not. `day_load` is the one
            # place those bands are decided and it is not touched here.
            cnt = Gtk.Label(label=str(len(rows)))
            cnt.add_css_class("daycount")
            cnt.add_css_class(band)
            cnt.set_valign(Gtk.Align.CENTER)
            head.append(cnt)
            col.append(head)

            for when, it in rows:
                chip = self._chip(when, it, show_time=True)
                chip.add_css_class("ag-chip")
                col.append(chip)

    def _build_side_list(self):
        self.daytitle.set_text(self.selected.strftime("%A %-d %B"))
        self._clear(self.daylist)
        evs = self._events(self.selected, self.selected)
        urgent = any(i.get("category") == "Urgent" for _w, i in evs)
        _col, band = day_load(len(evs), urgent)
        self.daycount.set_text(str(len(evs)))
        if band != self._daycount_band:
            self.daycount.remove_css_class(self._daycount_band)
            self.daycount.add_css_class(band)
            self._daycount_band = band
        if not evs:
            self.daylist.append(empty_plate(
                icon="\u25f7", title="Nothing scheduled."))
            return
        for when, it in evs:
            row = Gtk.Box(spacing=10)
            row.add_css_class("evrow")
            if it.get("category") == "Urgent":
                row.add_css_class("urgent")
            row.set_margin_top(3); row.set_margin_bottom(3)
            self._spine(row, CATEGORY_COLOUR.get(
                it.get("category", "General"), ICE_SEAM))

            done = Gtk.CheckButton(active=bool(it.get("done")))
            done.set_valign(Gtk.Align.CENTER)
            done.set_tooltip_text("Mark done")
            done.connect("toggled", self._toggle_done, it)
            row.append(done)

            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            col.set_hexpand(True)
            ttl = Gtk.Label(label=it.get("title", ""), xalign=0)
            ttl.set_ellipsize(Pango.EllipsizeMode.END)
            ttl.add_css_class("subtitle")
            if it.get("done"):
                ttl.set_markup(
                    f"<s>{GLib.markup_escape_text(it.get('title', ''))}</s>")
            col.append(ttl)

            meta = Gtk.Box(spacing=6)
            if it.get("all_day"):
                w = Gtk.Label(label="All day")
            else:
                txt = fmt_time(when, self.cfg)
                if it.get("end"):
                    try:
                        txt += " – " + fmt_time(
                            datetime.fromisoformat(it["end"]), self.cfg)
                    except (ValueError, TypeError):
                        pass
                w = Gtk.Label(label=txt)
            w.add_css_class("evtime"); w.add_css_class("subtle")
            meta.append(w)
            dot = Gtk.Box(); dot.add_css_class("catdot")
            dot.set_valign(Gtk.Align.CENTER)
            self._paint(dot, CATEGORY_COLOUR.get(
                it.get("category", "General"), ICE_SEAM))
            meta.append(dot)
            cat = Gtk.Label(label=it.get("category", "General"))
            cat.add_css_class("subtle")
            meta.append(cat)
            col.append(meta)

            if it.get("location"):
                loc = Gtk.Label(label="📍 " + it["location"], xalign=0)
                loc.add_css_class("subtle")
                loc.set_ellipsize(Pango.EllipsizeMode.END)
                col.append(loc)
            row.append(col)

            edit = Gtk.Button(label="✎"); edit.add_css_class("ghost")
            edit.set_valign(Gtk.Align.CENTER)
            edit.set_tooltip_text("Edit this event")
            edit.connect("clicked", lambda _b, i=it: self._edit_event(i))
            row.append(edit)

            rm = Gtk.Button(label="✕"); rm.add_css_class("danger")
            rm.set_valign(Gtk.Align.CENTER)
            rm.set_tooltip_text("Delete this event")
            rm.connect("clicked", self._delete, it)
            row.append(rm)
            self.daylist.append(row)

    # ── actions ───────────────────────────────────────────────────────
    def _new_event(self):
        EventDialog(self, self.cfg, self.selected, None, self._rebuild).present()

    def _edit_event(self, item):
        EventDialog(self, self.cfg, self.selected, item, self._rebuild).present()

    def _open_settings(self):
        SettingsDialog(self, self.cfg, self._settings_changed).present()

    def _settings_changed(self):
        self._build_legend()
        self._rebuild()

    def _quick_add(self):
        title = self.quick.get_text().strip()
        if not title:
            return
        nxt = (datetime.now() + timedelta(hours=1)).replace(
            minute=0, second=0, microsecond=0)
        start = datetime.combine(self.selected, time(nxt.hour, 0))
        dur = int(self.cfg.get("default_duration", 60))
        add_item(kind="event", title=title,
                 due=start.isoformat(timespec="minutes"),
                 end=(start + timedelta(minutes=dur)).isoformat(
                     timespec="minutes"),
                 remind=self.cfg.get("default_remind", -1))
        self.quick.set_text("")
        self._rebuild()

    def _toggle_done(self, btn, it):
        set_done(it["id"], btn.get_active())
        self._rebuild()

    def _delete(self, _b, it):
        delete_item(it["id"])
        self._rebuild()

    # ── alerts ────────────────────────────────────────────────────────
    def _tick_alerts(self):
        try:
            for it, when in due_alerts():
                body = it.get("title", "")
                if not it.get("all_day"):
                    body = f"{fmt_time(when, self.cfg)} — {body}"
                if it.get("location"):
                    body += f"\n📍 {it['location']}"
                notify("Nyxus Calendar", body,
                       "critical" if it.get("category") == "Urgent"
                       else "normal")
                mark_notified(it["id"])
        except Exception as e:                       # never kill the timer
            print(f"nyxus-calendar: alert scan failed: {e}", file=sys.stderr)
        return True


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Calendar",
                         flags=Gio.ApplicationFlags.FLAGS_NONE)
        GLib.set_application_name("Nyxus Calendar")

    def do_activate(self):
        win = Calendar(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="calendar")
        except Exception:
            pass
        # Same rung Media uses: USER+1 beats nyxus_chrome at USER. apply_glass
        # already concatenates EXTRA_CSS at USER+1; re-installing the ice
        # sheet after chrome is the photographed cascade fix (TRK-937).
        install_hud_css(EXTRA_CSS)
        # The shared depth sheet: `.nyx-panel-ground`, `.nyx-pill` and the
        # text ladder, installed once per display at USER + 2 -- one rung
        # ABOVE nyxus_glass, because it only ever ADDS rungs glass has no
        # opinion about and never restates one of its layers.
        install_depth(win)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Calendar", shortcuts=[
                ("Views", [
                    Keys("M", "Month view"),
                    Keys("W", "Week view"),
                    Keys("D", "Day view"),
                    Keys("A", "Agenda — the next 14 days, grouped"),
                    Keys("T", "Jump to today"),
                    Keys("← / →",
                         "Previous / next month, week, day or agenda page"),
                ]),
                ("Events", [
                    Keys("Ctrl+N", "New event"),
                    Keys("Double-click", "New event on that day or hour"),
                    Keys("Ctrl+F", "Search events"),
                ]),
                ("App", [
                    Keys("Ctrl+,", "Nyxus Calendar settings"),
                ]),
            ], comments="Month, week, day and agenda, sharing one store "
                        "with Reminders.")
        except Exception:
            pass
        win.present()


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
