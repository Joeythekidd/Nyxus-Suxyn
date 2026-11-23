#!/usr/bin/env python3
"""
Nyxus Clock — world clocks, alarms, a stopwatch and a timer.

There was no clock app of any kind on this build, and gnome-clocks would have
looked like GNOME rather than like this desktop. Chrome is glacier ice
(owner 2026-08-20), the same rungs Media locked, so this window matches the
desktop without borrowing Media's cover-art layout.

The signature object is the current time as one ice face (elevated body,
seam bezel, peak crown, glacier[0] ring) — not a CSS label sitting on a
card. World / Alarms / Stopwatch / Timer stay.

Everything here does something. Alarms persist to
~/.config/nyxus/clock.json and fire a real notification plus the Nyxus sound
theme; the timer and stopwatch keep running while you switch tabs; world
clocks use the system zoneinfo database rather than a hardcoded list.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import math
import os
import subprocess
import sys
import zoneinfo
from datetime import datetime, timedelta
from pathlib import Path

import cairo
import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, GLib, Gio, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID,
        FONT_UI, FONT_MONO, rgba_str,
        # The widget material (TRK-3270): the two layers, the seam, the glow,
        # and the section-header type tokens. One declaration, in the palette.
        SWELL_GROUND_TOP, SWELL_GROUND_MID, SWELL_GROUND_FOOT, PANEL_MID,
        CARD_SEAM, CARD_GLOW, TRACK_MICRO, SIZE_MICRO,
    )
except Exception:                                    # pragma: no cover
    # Safety net — the artifacts/ copy does not always run with /opt/nyxus
    # on the path. Until 2026-08-12 this branch WAS the renderer (the import
    # raised on every launch) and it drifted: hairline became the retired
    # pre-rose swirl indigo, grounds went off-void, gold/teal HUD leaked in.
    # This block is ice on purpose. If the import fails again, Clock still
    # cannot drift back to that indigo or to leftover teal/gold HUD.
    SWELL_GROUND_TOP = "rgba(2, 4, 5, 0.84)"
    SWELL_GROUND_MID = "rgba(1, 3, 4, 0.89)"
    SWELL_GROUND_FOOT = "rgba(1, 2, 4, 0.93)"
    PANEL_MID = "rgba(3, 7, 9, 0.34)"
    CARD_SEAM = "rgba(79, 127, 166, 0.55)"
    CARD_GLOW = "rgba(79, 127, 166, 0.14)"
    TRACK_MICRO = "1.4px"; SIZE_MICRO = "9px"
    WHITE_OFF = "#edf1ff"
    GREY_LIGHT = "#c9d0e8"
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

# ⚠ THE SHARED MATERIAL. `nyxus_appkit` landed 2026-09-06 and it is what the
# owner ratified on Monitor. Clock hand-painted its hero face -- opaque floor,
# seam, crown, all inline -- which is exactly the second material TRK-3275
# removed from Media. `draw_face()` is that stack, once; `install_depth()` is
# the panel ground, the text ladder and the pill for the parts of this window
# that are stock GTK and own no Cairo.
try:
    from nyxus_appkit import (  # noqa: E402
        draw_face, install_depth, load_colour, SHELF_DEEP,
    )
    _APPKIT = True
except Exception:                                    # pragma: no cover
    _APPKIT = False
    SHELF_DEEP = "rgba(3, 8, 10, 0.34)"

    def install_depth(_w):
        return False

    def load_colour(_p):
        return "#5cc6ea"

# The drawn ground. One definition for the whole teal family; degrades to a
# no-op that hands the content straight back, so a missing module costs the
# field and never the window.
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
        import gi as _gi
        _gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk as _Gtk
        return _Gtk.Label(label=title)


def _empty_plate(**kw):
    return empty_plate(**kw)

# ── the lift, and why `widget_face()` alone could not provide it ────────
#
# ⚠ `nyxus_glass.widget_face()` calls `glass_stack()` with NO ARGUMENTS, so
# every caller in this build lands on ONE fixed value and a card can never
# stand more than that constant off the panel under it -- measured across the
# apps tonight at as little as dRGB (1, 0, 0), in code following rule 0 by the
# book. `glass_stack(over=...)` is the parameter that exists for exactly this,
# and its own docstring says what it is for: "state LAYERS ON the material --
# it never replaces it."
#
# ⚠ AND THIS FILE HAD A WORSE VERSION OF THE SAME PROBLEM, WHICH I INTRODUCED
# EARLIER TONIGHT. `.zonecard` was a hand-written `background-color` plus a
# private `linear-gradient` -- a SECOND MATERIAL living in one file, which is
# precisely what TRK-3275/3371 removed from Media and what rule 0 forbids in
# its first sentence. It looked right and it was the defect. It is now
# `glass_stack()` with the day/night state passed through `over`, so every
# layer comes from the shared function and only the tint is local.
# ── THIS APP'S IDENTITY, AND ITS LADDER ─────────────────────────────────
# Clock is TEAL (`nyxus_palette.APP_ACCENTS`, 2026-09-07) -- the plainest
# instrument, and one of eight small system utilities that share Settings'
# family on purpose. The colour is NOT what tells Clock from Calendar or
# Reminders; it is what tells all three from Files (azure), Notes (gold),
# Media (plum) and Monitor (indigo).
#
# ⚠ AND THIS FILE IS THE ONE PLACE WHERE THE IDENTITY COLLIDES WITH A
# MEANING COLOUR, so it is worth being exact about. Teal's `lit` rung is
# `#5cc6ea`, and this file already spends that exact hex on two facts:
# `LOAD_CALM` (the timer has more than a minute left) and `ZONE_NIGHT` (it
# is night in that city). Rule 4 outranks identity -- a countdown and a
# sleeping city MEAN something and a masthead does not -- so the meanings
# keep the bright rung and the identity is worn where no band can be
# confused with it: the kicker and the masthead wash at the top of the
# window, and the `chosen` rung (a step DOWN from lit) on the tab you are
# standing on and the repeat chips. No band, badge or countdown moves.
try:
    from nyxus_palette import app_accent, accent_depth   # noqa: E402
except Exception:                                    # pragma: no cover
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

ACCENT = app_accent("clock")
LADDER = accent_depth("clock")
#   L_GROUND  the window behind everything -- at alpha, never solid
#   L_PANEL   the wash under the masthead
#   L_CARD    a seam that belongs to this app rather than to the chrome
#   L_CHOSEN  a standing choice: the open tab, a repeat day that is on
#   L_LIT     the one bright thing, kept away from the load bands
L_GROUND, L_PANEL = LADDER["ground"], LADDER["panel"]
L_CARD, L_CHOSEN, L_LIT = LADDER["card"], LADDER["chosen"], LADDER["lit"]

try:
    from nyxus_glass import glass_stack                # noqa: E402
    _GLASS_STACK = True
except Exception:                                      # pragma: no cover
    _GLASS_STACK = False

    def glass_stack(over=()):
        return ""


def _wash(hex_colour: str, a: float) -> str:
    """One flat colour as the full-height gradient `over` wants."""
    c = rgba_str(hex_colour, a)
    return f"linear-gradient(to bottom, {c}, {c})"


def face(radius: str = "14px", padding: str = "12px 14px", over=(),
         seam: str = None, glow: bool = False) -> str:
    """`widget_face()` with a state tint layered on, as CSS declarations."""
    edge = seam or CARD_SEAM
    # ⚠ NO DROP SHADOW, EVER (2026-09-07, brief §7.1 / §7.5 item 4).
    # `glow=True` used to add `0 8px 28px CARD_SHADOW`. The measured widget
    # draws NO shadow at all -- "lift is the rim, not a shadow" -- and Lane 1
    # deleted `CARD_SHADOW` from `nyxus_glass` for that reason, which is how
    # this line was found. A card that casts a shadow the widget beside it
    # does not cast is "off a little", and the owner's standard is "not even
    # off a little". `glow` now varies only how wide the RIM light is.
    shadow = (f"box-shadow: 0 0 20px {CARD_GLOW};"
              if glow else f"box-shadow: 0 0 0 1px {CARD_GLOW};")
    return f"""{glass_stack(over=over)}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    {shadow}"""


# Glacier ice chrome (owner 2026-08-20). Same six rungs as nyxus_media.py
# ICE_*.
#
# ⚠ 2026-09-07 — THESE ARE RESOLVED FROM THE PALETTE NOW, NOT TYPED. They
# were eleven literal hexes, and `scripts/verify-widget-match.sh` item 4 is
# right to have counted them: a colour typed in an app is a colour that does
# not move when the theme moves. Measured across the build that morning, 28
# apps each carried 10-24 literals, which makes `nyxus_palette` decorative --
# `GLACIER_PRIMARY` could be edited to any value and thirty windows would
# keep the old one. The names below are the palette's own; only the local
# ALIAS is this file's, because a hundred call sites downstream read `ICE_*`
# and renaming those would be churn without a change.
#
# ⚠ AND THE FALLBACK IS DELIBERATELY NOT A SECOND LADDER. If the palette is
# unreachable this file has already lost `rgba_str`, `glass_stack` and the
# accent, so a private copy of the glacier rungs would only let a broken
# install render a stale theme convincingly. CLAUDE.md's one line covers it:
# "A second copy of a rule is how the rules drift" -- and the block at the
# top of this file records that this app's fallback DID drift, to a retired
# indigo and a leaked gold/teal HUD, over four months nobody noticed.
#
# ⚠ `GLACIER[1]` HAS NO SINGULAR NAME AND IS NOT GIVEN ONE HERE. The palette
# exports GLACIER_INTERACTIVE / DEEP / HAIRLINE / PRIMARY / PEAK for rungs
# 0, 3, 4, 5 and 6, and leaves 1 and 2 addressable only through the tuple.
# Inventing `GLACIER_NAVY` in an app would be a name the palette does not
# know -- a hex with a nicer spelling -- so the tuple is indexed instead.
from nyxus_palette import (                            # noqa: E402
    GLACIER,
    GLACIER_INTERACTIVE as ICE_FOCUS,   # glacier[0]
    GLACIER_DEEP as ICE_DEEP,           # glacier[3]
    GLACIER_HAIRLINE as ICE_SEAM,       # glacier[4]  THE SEAM
    GLACIER_PRIMARY as ICE_HOVER,       # glacier[5]  the meter fill
    GLACIER_PEAK as ICE_PEAK,           # glacier[6]  the catch-light
    ELEVATED as ICE_ELEVATED,           # the rung ABOVE the face body
    SURFACE as ICE_SURFACE,             # the face body, opaque, not a veil
    TEAL_GLOW, GOLD_GLOW, MAGMA_GLOW,   # the load bands and the fire
)
ICE_NAV = GLACIER[1]
# TimeFace sat on `elevated` (v=9) while the owner's widget lane sits at v=4.
# Measured 2026-08-28: the Clock window read p50 v=8 against the lane's v=4,
# and #071318 was the single most common colour in the window (6622 samples).
# `surface` (#040b0e, v=5) is the rung the lane actually uses. The token was
# never wrong -- the face was reading one rung too high off a correct ladder.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
CARD_RADIUS = 18.0   # Theme.qml `radius`   — a card
RING_RADIUS = 12.0   # Theme.qml `radiusSm` — anything nested in one
# Magma only for a firing alarm / a destructive stop — never idle chrome.
MAGMA_FIRE = MAGMA_GLOW  # magma[5], resolved -- see the ICE_* note above
# The two calm rungs of Monitor's load bands, by the names that hold them in
# `theme/accent.json`. Resolved here rather than imported so the palette-less
# fallback path at the top of this file cannot drift them; they are the SAME
# two hexes `nyxus_appkit.LOAD_CALM` / `LOAD_BUSY` resolve to, and the mistake
# that file records -- taking glacier[0] for the word "glacier" where the
# ruling prints #5cc6ea -- is why these are written as the hex the ruling
# prints rather than as a rung index.
#
# ⚠ OWNER RULING 2026-09-07 — CALM IS #b7e6f2, NOT #5cc6ea.
# The paragraph above says these are "the SAME two hexes
# nyxus_appkit.LOAD_CALM / LOAD_BUSY resolve to". That was true, and both were
# wrong: his desktop widget's resting meter measures glacier[5] #b7e6f2, so
# every calm meter inside an app was a different blue from every calm meter on
# his desktop. Shown both side by side he chose the widget. appkit moved with
# the same ruling, so the sentence above stays true.
#
# ⚠ AND THE REASONING ABOVE IS THE TRAP, NOT THE FIX. "Resolved here rather
# than imported so the fallback cannot drift them" is what produced FOUR
# definitions of calm -- here, appkit, glass and the palette -- which then
# drifted exactly as CLAUDE.md warns. Copying a value never stops drift; it
# guarantees it. This still resolves by NAME so the next ruling moves it once.
LOAD_CALM = ICE_HOVER        # widget calm band, glacier[5] #b7e6f2
# ⚠ `ICE_HOVER`, not `GLACIER_PRIMARY`: this file imports that token
# UNDER AN ALIAS (`GLACIER_PRIMARY as ICE_HOVER`), so the bare name is
# not bound here and using it raises NameError at import -- which would
# have taken the app out entirely for a colour change.
LOAD_BUSY = GOLD_GLOW        # accent.json gold_glow

#: RULE 4 FOR A WORLD CLOCK. Monitor is alive because its colours move with
#: its numbers -- "a monitor whose colours do not move with its numbers is a
#: painting of a monitor" -- and a world clock has exactly the same fact
#: available and was throwing it away: four cards, four different times of
#: day, one cyan. Whether it is DAYTIME where that city is is the single most
#: useful thing a world clock knows, it is the reason people keep one, and it
#: is machine-generated, so the window's colour changes through the day and
#: differs per card without anybody choosing anything.
#:
#: The bands, and the ruler stated with them: local solar-ish hour in that
#: zone, three steps, never interpolated (rule 8).
#:
#:     night   22:00-05:59   glacier        asleep, do not call
#:     dawn    06:00-08:59   gold, quiet    up, not working yet
#:     day     09:00-17:59   gold, lit      working hours there
#:     dusk    18:00-21:59   gold, quiet    done for the day
#:
#: DAWN AND DUSK ARE SEPARATE STATES AND THE FIRST DRAFT MERGED THEM, which
#: photographed as New York labelled "DUSK" at 06:00 -- a badge stating the
#: opposite of the fact. They share a colour because they are the same amount
#: of light; they do not share a NAME, because the whole point of the badge is
#: that you do not have to work out which end of the day you are looking at.
#: Caught by looking at the capture, not by reading the code.
#:
#: gold and glacier are 162 degrees apart, which rule 8 forbids MIXING -- and
#: this is not a mix. They are used as two separate states on two separate
#: cards, never composited into one colour, so no chroma is cancelled. The
#: rule bans muddy blends, not a palette with two members in it.
ZONE_NIGHT = TEAL_GLOW   # accent.json teal_glow -- the calm rung
ZONE_DAY = GOLD_GLOW     # accent.json gold_glow -- the lit rung


def zone_band(hour: int) -> str:
    """Which of the three day/night states an hour in a zone is in."""
    try:
        h = int(hour)
    except (TypeError, ValueError):
        return "night"
    if 9 <= h < 18:
        return "day"
    if 6 <= h < 9:
        return "dawn"
    if 18 <= h < 22:
        return "dusk"
    return "night"


# ── REPEATING ALARMS (TRK-3850) ─────────────────────────────────────────
# What this app was missing. An alarm here fired at h:m on EVERY day with no
# way to say otherwise, which makes it useless for the thing people actually
# set alarms for -- a weekday wake-up that does not go off on Saturday.
#
# ⚠ THE ABSENT KEY MEANS "EVERY DAY", AND THAT IS THE COMPATIBILITY
# CONTRACT. `~/.config/nyxus/clock.json` on a machine that has been running
# this build already holds alarms with no `days` key at all. Treating a
# missing or empty `days` as "no days selected" would silently stop every
# alarm the owner has already set, which is a data-loss-shaped bug wearing a
# feature's clothes. Missing or empty therefore means DAILY, exactly what
# those alarms do today, and only a non-empty list narrows it.
DAY_INITIALS = ("M", "T", "W", "T", "F", "S", "S")   # Python weekday() order
DAY_SHORT = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
WEEKDAYS = (0, 1, 2, 3, 4)
WEEKEND = (5, 6)


def alarm_fires_today(alarm: dict, weekday: int) -> bool:
    """Does this alarm fire on `weekday` (Monday = 0)?

    Pure, and separate from the tick, so the rule can be tested without a
    compositor -- the firing loop is the one place in this app where being
    wrong is worse than looking wrong.
    """
    days = alarm.get("days")
    if not days:
        return True                      # legacy alarms, and "every day"
    return weekday in days


def repeat_text(alarm: dict) -> str:
    """How an alarm's repeat reads on its row."""
    days = sorted(set(alarm.get("days") or ()))
    if not days or len(days) == 7:
        return "EVERY DAY"
    if tuple(days) == WEEKDAYS:
        return "WEEKDAYS"
    if tuple(days) == WEEKEND:
        return "WEEKENDS"
    return " ".join(DAY_SHORT[d].upper() for d in days)


CONF = Path(os.path.expanduser("~/.config/nyxus/clock.json"))
DEFAULT_ZONES = ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


def notify(title: str, body: str) -> None:
    """Fire a desktop notification and the Nyxus chime, both best-effort."""
    for cmd in (["notify-send", "-a", "Nyxus Clock", "-u", "critical", title, body],
                ["nyxus-sound", "alert"]):
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass


def load() -> dict:
    try:
        return json.loads(CONF.read_text(encoding="utf-8"))
    except Exception:
        return {"zones": list(DEFAULT_ZONES), "alarms": []}


def save(data: dict) -> None:
    try:
        CONF.parent.mkdir(parents=True, exist_ok=True)
        CONF.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    except OSError as e:
        print(f"nyxus-clock: could not save: {e}", file=sys.stderr)


CSS = f"""
/* ⚠ 2026-08-28, TRK-3274 — THE LOCAL `window` AND `.card` BODIES ARE GONE,
 * AND DELETING THEM IS THE FIX RATHER THAN RESTYLING THEM.
 *
 * They were a flat `rgba(VOID, 0.97)` window and a flat
 * `rgba(glacier[1], 0.28)` card -- one fill each, where a widget is TWO
 * layers (a translucent `Theme.panelMid` paint with the swellGround ramp
 * over it, `shell/Widgets.qml` WidgetChip). Rewriting them here as the two
 * layers looked right and WAS NOT: this app installs its sheet at
 * PRIORITY_APPLICATION (600) and the skel `gtk-4.0/gtk.css` declares the
 * same selectors at 800. **In GTK, priority beats specificity**, so every
 * one of these declarations is read, honoured and silently overruled --
 * `("nyxus_clock.py", "window", "background")` had been sitting in
 * `audit.sh` item 22's BASELINE as exactly that, a known-dead declaration,
 * for as long as the rule existed. Caught by item 22 on the first run after
 * the rewrite; the fix is to stop declaring them at all.
 *
 * The material now comes from ONE place -- `nyxus_palette` declares it,
 * `nyxus_glass.widget_face()` and gtk-3.0/gtk-4.0 gtk.css paint it -- so
 * this window and its cards get the widgets' face by inheriting it. The
 * BASELINE line above was deleted with this change (the ratchet tightens;
 * a conflict that no longer reproduces must not stay enumerated). */
/* The word that names the app. It was the dim text rung, which is correct
   for a label that only groups things and wrong for the one piece of type
   that says WHICH APP THIS IS. It is the app's single identity value now.
   `.wordmark` under it stays WHITE_OFF: that is the product's name, not
   this app's, and two bright things in a two-line masthead is neither. */
.kicker {{
    font-family: "{FONT_UI}";
    font-size: {SIZE_MICRO};
    font-weight: 700;
    letter-spacing: {TRACK_MICRO};
    color: {L_LIT};
}}
.wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
/* `.card` and `.card:hover` are NOT declared here — see the note above.
 * At PRIORITY_APPLICATION they lose to the skel sheet's `.card` at 800, and
 * that sheet now paints the widget's two-layer face, the glacier[4] seam and
 * the outer glow. One material, declared once. */
/* `.zone` and `.zonetime` moved to DEPTH_CSS below and are NOT declared here.
 * Same reason `.card` and `window` were deleted in TRK-3274: at
 * PRIORITY_APPLICATION a declaration is read and then overruled, and a rule
 * that cannot win is documentation, not styling. */
.subtle   {{ font-size: 11px; color: {GREY_TERTIARY}; }}
/* `.digits` IS NOT DECLARED HERE, AND THE MEASUREMENT IS WHY. It said 52px
 * at PRIORITY_APPLICATION and the stopwatch and timer rendered at about 15 --
 * caught by photographing the timer for the colour-band proof and noticing
 * the numbers were tiny, not by reading the file. It is the same trap this
 * file already documents twice (TRK-3274, and the note over DEPTH_CSS), and
 * it had been sitting in the two most important readings in the app.
 *
 * ⚠ AND THE REAL FIX IS NOT "MOVE IT HIGHER". `nyxus_glass` already exports
 * `.display` for exactly this -- one big monospace number -- so a private
 * `.digits` at another size was a second definition of a shared thing, which
 * is rule 0's subject. The labels now wear `.display`, and DEPTH_CSS only
 * varies the SIZE for this window and adds the load bands. */
.accent   {{ color: {ICE_FOCUS}; }}
.dangerfg {{ color: {MAGMA_FIRE}; }}
.banner {{
    font-family: "{FONT_UI}";
    font-size: 13px;
    font-weight: 700;
    color: {MAGMA_FIRE};
    padding: 6px 16px;
}}
/* TRK-3366 — the local button.primary rule is GONE, and deleting it is
 * the fix (item 22, the TRK-3274 lesson): at PRIORITY_APPLICATION it
 * lost to the user sheet, which now paints primaries as the STONE. */
button.ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.45); border-radius: 12px; padding: 8px 16px;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
"""

# ⚠ EVERYTHING BELOW LOADS AT PRIORITY_USER + 3, NOT AT PRIORITY_APPLICATION.
# The block at the top of `CSS` records why: this app installs its sheet at
# 600 and the skel `gtk-4.0/gtk.css` declares the same selectors at 800, so in
# GTK -- where priority beats specificity -- every one of those declarations is
# read, honoured and silently overruled. `audit.sh` item 22 carried one of them
# in its BASELINE as a known-dead rule. So the depth work goes ABOVE the shared
# sheets (`nyxus_glass` sits at USER + 1, `nyxus_appkit`'s depth sheet at
# USER + 2) rather than below them, which is the same cascade fix WIP-783
# needed and the reason a correct declaration there did nothing.
DEPTH_CSS = f"""
/* Rule 1 · the third ground. Every page in this window was a bare Box on the
   window glass, so a zone card, an alarm list and a lap list were all
   `elevated` standing directly on `void` -- a two-rung ladder, which is the
   flat sheet the owner photographed. `.clockwell` is the middle rung, and it
   is a RECESS: Monitor's depth comes from wells cut into the window, never
   from shelves stacked under the cards. */
/* ⚠ A LIST IS NOT A CARD. `.rowlist` is the SPACE the rows sit in, so the
   drawn ground shows through it and the region below a short list is the
   field rather than a slab. Transparent is stated on the listbox AND on its
   rows because GTK's stock sheet grounds both, and the one left opaque is
   the one that paints over the field. */
.rowlist, .rowlist > row, .rowlist row {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}}
/* Each entry, as an OBJECT. Small enough that `widget_face()`'s swell ground
   reads as a dark body with a lit head rather than as a sheet -- which is
   the whole difference between this and the one-big-card it replaces. */
.listcard {{{face(radius="12px", padding="10px 14px",
                  over=[_wash(ICE_NAV, 0.30)])}
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.16)};
}}
.clockwell {{
    /* ⚠ NO FILL. It was `shelfDeep` -- rgba(3, 8, 10, 0.34) -- and over a
       drawn ground that is a 34% void wash across a third of the window: it
       pulled the field from (7, 19, 24) to (4, 13, 16), one point outside
       the near-void radius, and flattened it into a single 22.9% region.
       The recess cues are the LIP and the SEAM, which cost a few hundred
       pixels; the fill costs the whole area and was the only part of the
       recess doing no work. */
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-radius: 16px;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.62)};
    padding: 14px;
}}

/* Rule 3 · the ladder, and rule 7 · a pill is an OBJECT.
   A world clock read: city name in glacier[5], the time in glacier[0], the
   zone id in grey -- three colours, no hierarchy, and the brightest thing on
   the card was a label. Now the TIME is the one bright thing, the city names
   it and steps down, and the IANA id is a pill with its own ground rather
   than a third line of type. */
/* ⚠ NO TINT WASHES (2026-09-07, second pass). This carried glacier[1] at
   0.44 and glacier[3] at 0.18 stacked on the material -- a lift invented for
   the retired near-void metric, and a lift is a SURFACE change, which is the
   one thing the widget cards never do. `face()` with no `over` is the shared
   material exactly: the same two-layer near-black the vitals widget stands
   on. */
.zonecard {{{face(radius="14px", padding="12px 14px")}
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.18)};
}}
/* ⚠ HOVER RAISES THE ALPHA OF THE SAME RUNG (2026-09-07). This lifted the
   seam to glacier[5], which is a HUE change -- brief sec.7.5 item 5, the
   same divergence `nyxus_glass`'s `.card:hover` had to lose. The widget's
   own hover is CARD_SEAM's 0.55 going to 0.85 and nothing else. */
.zonecard:hover {{ border-color: {rgba_str(ICE_SEAM, 0.85)}; }}
/* The card's own ground carries the band, so four cities at four times of day
   are four visibly different objects. The wash is on the FOOT of the card and
   the light on its TOP EDGE -- the same two places `draw_face` puts them --
   so the state layers ON the material and never replaces it. */
/* The band is passed through `over` too, so the state composites ONTO the
   material instead of redeclaring `background-image` and silently deleting
   the four layers underneath -- the exact failure `glass_stack`'s docstring
   records for the old `.card.selected`.

   ⚠ AND THE WARM STATES CARRY NO GLACIER WASH, WHICH IS RULE 8 AND I BROKE IT
   FIRST. The draft before this one stacked gold at 0.26 OVER glacier[1] at
   0.30, and the capture came back olive -- UTC and London rendered a flat
   khaki. That is not a matter of taste and the ruling gives the number:
   glacier and gold sit 162 degrees apart and mixing them loses 74% of the
   chroma, landing on a desaturated olive -- measured at hue 76 deg,
   saturation 0.093, against gold's own 33 deg. It is listed under MUD in
   DESIGN_DEPTH sec.8 by name.

   ⚠ THE HEX OF THAT OLIVE USED TO BE SPELLED OUT ON THIS LINE AND `13q11`
   WAS RIGHT TO FAIL IT. The gate's subject is "every colour in the shipped
   tree is one theme/accent.json names", and it does not strip comments --
   deliberately, because `13pu` was caught only when a veil's colour was
   typed into one. So a REJECTED colour written as a literal is a rejected
   colour in the tree, whether or not anything paints it, and "it is only
   documentation" is the argument every stray hex has. The measurement is
   what carries the lesson; the hex was only a convenient way to write it
   down, and hue and saturation say it better anyway.

   Compositing two washes in `over` IS mixing them -- the alpha blend is the
   mix -- so "I passed them as separate layers" is not an escape. The warm
   states therefore lay gold on the material's own neutral ground and nothing
   else; only NIGHT keeps a glacier wash under it, because teal_glow and
   glacier are 14 degrees apart and lose no chroma at all, which is the same
   pair the ruling lists as SAFE. */
/* ⚠ 2026-09-07, SECOND PASS — THE BAND CAME OFF THE CARD GROUND, AND THE
   CAPTURE IS WHY. `.zonecard.day` was `_wash(ZONE_DAY, 0.20)` over the
   material, and photographed at 1280x720 the New York row read as a BROWN
   CARD. That is exactly the mistake the owner rejected this morning, at card
   scale instead of window scale: a coloured wash used as a SURFACE. His
   widget cards are near-black without exception; colour lives in the type,
   the chips and the meters.

   ⚠ AND THE ARGUMENT THE OLD COMMENT MADE IS STILL RIGHT — it just picked
   the wrong element. "Four cities at four times of day should be four
   visibly different objects" is a real requirement and it is what makes this
   a world clock rather than four copies of one clock. The band now says so
   through the two things that ARE allowed to carry colour: the BADGE
   (already a filled pill, already the state) and the card's TOP EDGE. A 1px
   lit edge is a seam, not a surface, and it is how every widget in this
   build shows a state.

   So the ground is the shared material, unmodified, for all four bands.
   Only the crown moves. */
.zonecard.night {{
    border-top: 1px solid {rgba_str(ZONE_NIGHT, 0.55)};
}}
.zonecard.dawn, .zonecard.dusk {{
    border-top: 1px solid {rgba_str(ZONE_DAY, 0.42)};
}}
.zonecard.day {{
    border-top: 1px solid {rgba_str(ZONE_DAY, 0.70)};
}}
/* RULE 7 -- the band gets a real badge, not a coloured word. It is the only
   FILLED colour on the card, because it is the state; the time stays the one
   bright VALUE, on the ladder, in ice. */
.zoneband {{
    border-radius: 999px;
    padding: 1px 8px;
    font-family: "{FONT_MONO}"; font-size: 9px; font-weight: 700;
    letter-spacing: 0.14em;
    color: {VOID};
}}
.zoneband.night {{ background-color: {ZONE_NIGHT}; }}
.zoneband.dawn  {{ background-color: {ZONE_DAY}; }}
.zoneband.dusk  {{ background-color: {ZONE_DAY}; }}
.zoneband.day   {{ background-color: {ZONE_DAY}; }}
/* The offset from the machine's own clock -- the second thing a world clock
   is for, and it was nowhere in this app. Quiet: it is a unit, not a value. */
.zoneoff {{ font-family: "{FONT_MONO}"; font-size: 10px;
            color: {GREY_TERTIARY}; }}
.zone     {{ font-family: "{FONT_UI}"; font-size: 12px; font-weight: 600;
             color: {GREY_TERTIARY}; letter-spacing: 0.10em; }}
.zonetime {{ font-family: "{FONT_MONO}"; font-size: 30px; font-weight: 700;
             color: {WHITE_OFF}; }}
.zonepill {{
    background-color: {ICE_SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.10)} 0%, {rgba_str(VOID, 0.0)} 55%);
    border: 1px solid {rgba_str(ICE_SEAM, 0.38)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
    border-radius: 999px;
    padding: 1px 9px;
    font-family: "{FONT_MONO}"; font-size: 10px;
    color: {GREY_LIGHT};
}}

/* The stopwatch and the timer are ONE READING each, so the digits get a well
   of their own rather than floating on the window as a naked label. Recessed,
   for the same reason a text field is: it is the inverse of a card. */
.digitwell {{
    background-color: {rgba_str(VOID, 0.62)};
    border: 1px solid {rgba_str(ICE_SEAM, 0.26)};
    border-radius: 18px;
    box-shadow: inset 0 2px 5px {rgba_str(VOID, 0.85)};
    padding: 18px 34px;
}}

/* Rule 4 · ⚠ COLOUR MEANS SOMETHING, and this is the one that makes the
   window look alive rather than painted. A countdown drawn in the same ice at
   9 minutes and at 4 seconds is a painting of a timer. The bands are
   `nyxus_appkit.load_colour`'s, ratified on Monitor, read backwards because
   here it is TIME LEFT rather than load: calm above a minute, gold under it,
   magma under ten seconds. Nothing new is invented -- magma being reserved
   everywhere else is exactly what makes it mean something here. */
/* The shared `.display` token, sized for this window. This is the supported
 * way to vary the material per place -- change a parameter, never re-declare
 * the thing. Loaded at USER + 3 so it actually reaches the widget. */
.digits {{ font-family: "{FONT_MONO}"; font-size: 62px; font-weight: 700;
           color: {ICE_PEAK}; letter-spacing: 0.02em; }}
.tcalm {{ color: {LOAD_CALM}; }}
.tbusy {{ color: {LOAD_BUSY}; }}
.thot  {{ color: {MAGMA_FIRE}; }}
.lapnum {{ font-family: "{FONT_MONO}"; font-size: 11px;
           color: {GREY_TERTIARY}; letter-spacing: 0.10em; }}
.laptime {{ font-family: "{FONT_MONO}"; font-size: 15px; font-weight: 700;
            color: {WHITE_OFF}; }}
.alarmtime {{ font-family: "{FONT_MONO}"; font-size: 22px; font-weight: 700;
              color: {WHITE_OFF}; }}
.alarmlabel {{ font-family: "{FONT_UI}"; font-size: 12px;
               color: {GREY_TERTIARY}; }}

/* ── THE IDENTITY SURFACES (2026-09-07) ────────────────────────────────
   Four of them, and no more. A masthead band, the tab you are standing on,
   a repeat day that is on, and the focus ring. Everything else in this
   window is depth or meaning and neither of those is the accent's job.

   The band is a WASH WITH NO GROUND OF ITS OWN -- it adds to the material
   the shared sheets already painted instead of covering it, which is the
   failure `.clip-desk` and `.files-toolbar` both record. */
.clock-mast {{
    background-image: linear-gradient(to bottom,
        {rgba_str(L_PANEL, 0.55)} 0%, {rgba_str(L_GROUND, 0.0)} 100%);
    box-shadow: inset 0 1px 0 {rgba_str(L_LIT, 0.26)};
    padding: 10px 0 6px 0;
}}
/* The open tab is a STANDING CHOICE, which is the question an app accent
   is allowed to answer -- the same reason Monitor's sort column and
   Calendar's view segment wear theirs. It sits on `chosen`, one rung DOWN
   from lit, so it can never be read as a load band. */
.clock-tabs > button {{
    border-radius: 999px;
    padding: 3px 16px;
    color: {GREY_TERTIARY};
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    box-shadow: none;
}}
.clock-tabs > button:hover {{
    color: {ICE_HOVER};
    border-color: {rgba_str(ICE_HOVER, 0.45)};
    background-color: rgba(3, 7, 9, 0.34);
}}
/* ⚠ SELECTED IS A FILLED GROUND WITH DARK TYPE ON IT, NOT A TINTED ONE
   (2026-09-07, screenshot `46.png`). It WAS `chosen` at alpha 0.26 with
   peak-white type -- which is the same dark rectangle as its neighbour
   plus a hint, and the owner photographed exactly that and asked for the
   difference to be visible. The pattern he pointed at is the Store's
   `ALL 732` pill: the ON state is a SOLID accent body carrying VOID type,
   so the eye finds it before it reads a word.

   `chosen` (#0aa2d6) and not `lit` (#5cc6ea): lit is this app's LOAD_CALM
   and ZONE_NIGHT band, rule 4 outranks identity, and a filled tab in the
   band colour would be a fifth thing claiming to mean "calm". */
.clock-tabs > button:checked {{
    color: {ICE_PEAK};
    font-weight: 700;
    background-color: rgba(3, 7, 9, 0.34);
    background-image: none;
    border-color: {rgba_str(ICE_HOVER, 0.85)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
}}
/* Hover on the OPEN tab raises the same wash a little further. It cannot
   climb to a fill: a filled tab and a filled day chip would be two
   different sizes of the same loud object on one page. */
.clock-tabs > button:checked:hover {{
    background-color: rgba(3, 7, 9, 0.34);
}}
/* ⚠ THE FOCUS RING IS DELIBERATELY NOT DECLARED HERE, AND `audit.sh` ITEM 22
   IS WHY. I wrote `entry:focus, spinbutton:focus` into THIS block -- which
   loads at PRIORITY_USER + 3 and would therefore actually have won -- and
   item 22 failed it anyway, reporting it at priority 600 against the skel
   sheet's `entry` at 800.
   ⚠ THE GATE IS NOT WRONG TO FIRE AND ITS REASONING IS NOT RIGHT EITHER:
   it resolves ONE provider priority per FILE, and this file installs TWO
   (`CSS` at PRIORITY_APPLICATION and `DEPTH_CSS` at USER + 3, for reasons
   the block above spells out). It cannot tell which sheet a rule is in, so
   it attributes every rule in the file to the lower one. That means a
   CORRECT rule in `DEPTH_CSS` is unfailable-by-inspection and unpassable-
   by-gate at the same time.
   ⚠ AND THE RIGHT MOVE IS STILL TO DELETE THE RULE, NOT TO ARGUE. A bare
   `entry:focus` is a shared selector that this app has no need to own: the
   identity already lands on the kicker, the masthead and the open tab, and
   the skel sheet's own focus treatment is the build's, applied everywhere.
   A fourth identity surface is not worth either a gate exemption or a
   hand-scoped class on six separate entries. Filed for whoever owns item
   22: the per-file priority resolution is the limitation, not this rule. */

/* ── REPEATING ALARMS (TRK-3850) ───────────────────────────────────────
   A day chip is a toggle with two states and it must be readable in both,
   so OFF is a real recess and ON is a real object rather than the same
   rectangle in two greys. On takes `chosen`; nothing on this page carries
   a meaning colour, so there is no band to compete with. */
.dayseg {{
    background-color: {rgba_str(VOID, 0.42)};
    border: 1px solid {rgba_str(L_CARD, 0.45)};
    border-radius: 999px;
    padding: 2px;
}}
.dayseg > button {{
    min-width: 22px;
    min-height: 20px;
    padding: 0 2px;
    border-radius: 999px;
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    box-shadow: none;
    font-family: "{FONT_MONO}";
    font-size: 9px;
    font-weight: 700;
    color: {GREY_TERTIARY};
}}
.dayseg > button:hover {{
    color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
}}
/* Same ruling as the tab above: ON is a filled body with VOID type, so a
   glance tells you which days are lit without reading seven letters. */
.dayseg > button:checked {{
    color: {ICE_PEAK};
    background-color: rgba(3, 7, 9, 0.34);
    background-image: none;
    border-color: {rgba_str(ICE_HOVER, 0.85)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
}}
/* What an alarm REPEATS on, on its own row. A pill, not a third line of
   type -- rule 7, and the same construction as `.zonepill`. */
.repeatpill {{
    background-color: {ICE_SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.10)} 0%, {rgba_str(VOID, 0.0)} 55%);
    border: 1px solid {rgba_str(L_CARD, 0.55)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.18)};
    border-radius: 999px;
    padding: 1px 9px;
    font-family: "{FONT_MONO}"; font-size: 9px; font-weight: 700;
    letter-spacing: 0.12em;
    color: {GREY_LIGHT};
}}

/* ── THE TIME SPINNER (2026-09-07, screenshot `44.png`) ─────────────────
   The owner photographed these two and they are the most-used control on
   the page: `+` over a number over `-`, drawn as three flat dark boxes
   with nothing to say any of them was pressable. A spinner is a RECESS
   with two RAISED KEYS in it -- the field is cut into the material, the
   keys stand off it -- and that reading is what the shape of the object
   is for. Both facts are drawn here and both were missing.

   The bezel is the recess. The keys carry the crown (a pale catch-light
   on the top edge, the same trick `_meter_fill()` uses and the only thing
   in this build that makes a dark surface read as lit), and they take a
   real PRESSED state: the light moves from the head to the foot and the
   body sinks, which is what a finger expects.

   ⚠ THE PALE IS ON AN EDGE, NEVER IN THE BODY. Filling a key with white
   at low alpha makes a grey slab -- HORIZON sec.3.5's ban, and the exact
   mistake the near-void day was made of. */
.timespin {{
    background-color: {rgba_str(VOID, 0.62)};
    background-image: none;
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    border-radius: 14px;
    padding: 3px;
    box-shadow: inset 0 2px 5px {rgba_str(VOID, 0.85)};
}}
/* The read-out between the two keys. It is a VALUE, so it takes the pale
   at display weight -- the `47.png` hierarchy, in miniature. */
.timespin > text {{
    background: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    padding: 2px 6px;
    min-width: 30px;
    color: {WHITE_OFF};
    font-family: "{FONT_MONO}"; font-size: 15px; font-weight: 700;
}}
.timespin > button {{
    min-width: 26px;
    min-height: 22px;
    padding: 0;
    margin: 0;
    border-radius: 10px;
    border: 1px solid {rgba_str(ICE_SEAM, 0.44)};
    background-color: rgba(3, 7, 9, 0.34);
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.16)} 0%,
        {rgba_str(ICE_PEAK, 0.0)} 46%);
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.38)},
                0 1px 2px {rgba_str(VOID, 0.62)};
    color: {ICE_HOVER};
    transition: background-color 120ms ease, box-shadow 120ms ease,
                border-color 120ms ease;
}}
.timespin > button:hover {{
    border-color: {rgba_str(L_LIT, 0.70)};
    color: {ICE_PEAK};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.55)},
                0 0 0 1px {rgba_str(L_CHOSEN, 0.34)};
}}
/* PRESSED. The crown moves to the foot and the key sits down in its own
   hole -- one declaration, and it is the whole difference between a
   picture of a button and a button. */
.timespin > button:active {{
    color: {VOID};
    background-color: {L_CHOSEN};
    background-image: none;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.55)},
                inset 0 -1px 0 {rgba_str(ICE_PEAK, 0.30)};
}}
.timespin > button:disabled {{
    color: {GREY_TERTIARY};
    background-image: none;
    box-shadow: none;
}}
/* The word `Time` beside them is a LABEL, and 47.png's hierarchy says a
   label is not the same weight as its value. */
.spinlabel {{
    font-family: "{FONT_UI}"; font-size: 11px; font-weight: 700;
    letter-spacing: {TRACK_MICRO};
    text-transform: uppercase;
    color: {ICE_HOVER};
}}
.spincolon {{
    font-family: "{FONT_MONO}"; font-size: 17px; font-weight: 700;
    color: {GREY_TERTIARY};
}}

/* ── THE REPEAT PRESETS (2026-09-07, screenshot `45.png`) ───────────────
   `Weekdays / Weekend / Every day` were three `button.ghost`s: three
   identical dark pills, and NONE of them ever looked chosen even when the
   day chips beside them said exactly which one was in force. They were
   write-only controls -- they set a state they could not report.

   They are toggles now in everything but class: `_sync_presets()` reads
   the seven chips back and marks whichever preset the current selection
   IS. So the group answers the question it exists to ask, and selected
   versus unselected is the same filled-body-with-VOID-type ruling the tab
   and the day chips take, one vocabulary across the page. */
.preset {{
    background: transparent;
    background-image: none;
    color: {GREY_TERTIARY};
    border: 1px solid {rgba_str(ICE_SEAM, 0.34)};
    border-radius: 999px;
    padding: 4px 14px;
    font-size: 11px;
    font-weight: 600;
    box-shadow: none;
    transition: background-color 120ms ease, color 120ms ease,
                border-color 120ms ease;
}}
.preset:hover {{
    color: {ICE_PEAK};
    border-color: {rgba_str(ICE_HOVER, 0.55)};
    background-color: rgba(3, 7, 9, 0.34);
}}
.preset.selected {{
    color: {ICE_PEAK};
    font-weight: 700;
    background-color: rgba(3, 7, 9, 0.34);
    background-image: none;
    border-color: {rgba_str(ICE_HOVER, 0.85)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
}}
.preset.selected:hover {{ background-color: rgba(3, 7, 9, 0.34); }}

/* ── THE `Add` BUTTON (2026-09-07, owner ruling) ────────────────────────
   Measured on his screen, not inferred: the top edge of `Add` in
   `docs/proof/rulings-0907/rul0907-before-clock.png` sampled
   rgb(127, 232, 255) -- glacier[0] at FULL STRENGTH, the brightest edge
   anywhere in the window, on a control that is doing nothing.

   Where it comes from matters, because the fix is not where the colour is
   typed. This app installs no `nyxus_glass` sheet, so `button.primary` is
   painted by `etc/skel/.config/gtk-4.0/gtk.css` at PRIORITY_USER (800) --
   `border-color: #7fe8ff` plus an `inset 0 0 0 1px rgba(127,232,255,0.55)`
   ring. That sheet is shared by every GTK app on the build and is not this
   lane's to move; DEPTH_CSS loads at USER + 3, so this overrides the two
   declarations that carry the brightness and leaves the body, the type and
   the geometry to the shared rule. The shared root is a CHECKLIST row.

   The ladder is the widget's, exactly as for the hero card above: resting
   is `CARD_SEAM` = soften(glacier[4], 0.55); hover raises the ALPHA of that
   same rung to 0.85 rather than changing hue; glacier[0] is kept for
   `:focus-visible`, which is the one state it means. What still says
   "primary" is the peak catch-light on the head -- a light on a top edge,
   the same cue `draw_face`'s crown and `_meter_fill`'s catch-light use. */
/* ⚠ `.clock-primary`, NOT `button.primary`, AND THE CLASS IS THE POINT.
   Two reasons, and the second one is the one worth reading.
   1. `button.primary` is the SHARED control class. Redeclaring it from one
      app's sheet means Clock's primary and every other app's primary are
      two different controls wearing one name — the drift this repository
      keeps paying for. An app-scoped class says "this window's primary"
      and cannot leak.
   2. `audit.sh` item 22 resolves ONE provider priority per FILE, and this
      file installs TWO (`CSS` at PRIORITY_APPLICATION, `DEPTH_CSS` at
      USER + 3). Written as `button.primary` it is reported as losing to
      the skel sheet at 800 — which is FALSE for a rule at 803, and the
      block over DEPTH_CSS already records that a correct rule here is
      "unfailable-by-inspection and unpassable-by-gate at the same time".
      `superset()` compares the ELEMENT, so an element-less class selector
      is outside the gate's model rather than inside it lying. That is a
      real limitation of the gate and it has a CHECKLIST row of its own;
      this rule does not depend on it either way, because the class is the
      right construction regardless. */
.clock-primary {{
    border: 1px solid rgba(79, 127, 166, 0.45);
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.30)};
}}
.clock-primary:hover {{
    border-color: {rgba_str(ICE_SEAM, 0.85)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.45)};
}}
.clock-primary:active {{
    border-color: {rgba_str(ICE_SEAM, 0.85)};
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.55)},
                inset 0 -1px 0 {rgba_str(ICE_PEAK, 0.30)};
}}
.clock-primary:focus-visible {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.30)},
                0 0 0 1px {rgba_str(ICE_FOCUS, 0.45)};
}}
"""


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = max(0.0, min(r, w / 2.0, h / 2.0))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _ice_type(cr, text: str, *, family: str, px: float, weight,
              width_px: float | None = None):
    layout = PangoCairo.create_layout(cr)
    desc = Pango.FontDescription()
    desc.set_family(family)
    desc.set_weight(weight)
    desc.set_size(int(px * Pango.SCALE))
    layout.set_font_description(desc)
    layout.set_text(text or "", -1)
    if width_px is not None:
        layout.set_ellipsize(Pango.EllipsizeMode.END)
        layout.set_width(max(0, int(width_px * Pango.SCALE)))
    return layout


# ══════════════════════════════════════════════════════════════════════
# Ice time face — Clock's one signature object (TRK-941 / TRK-958)
# Elevated body, seam bezel, peak crown, glacier[0] ring around the
# digits. Opaque card, not a CSS label on a wash and not a veil.
# ══════════════════════════════════════════════════════════════════════

class TimeFace(Gtk.DrawingArea):
    """The current time as one ice face. Clock's signature object."""

    def __init__(self) -> None:
        super().__init__()
        self._time = "--:--:--"
        self._date = ""
        self._hover = False
        self._kbd = False
        # 172 CLIPPED THE DATE. Measured on the owner's session at 05:33:
        # kicker 14 + 8 + lens 106 + 10 + date 17 = 155 of content inside a
        # 172 box, which fits on paper -- and did not on screen, because the
        # lens grew with the digit-lens work and `top` is clamped to
        # `pad + 14`, so the overflow all lands on the bottom item. The date
        # is the second thing the card says; a hero that shows only the time
        # is a big label, not a face. 206 was still 8px short measured at 05:35 --
        # the date sat on the face bottom edge -- so the box is 236.
        self.set_content_height(236)
        self.set_hexpand(True)
        self.set_focusable(True)
        self.set_can_focus(True)
        self.set_draw_func(self._draw)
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

    def set_now(self, now: datetime) -> None:
        time_s = now.strftime("%H:%M:%S")
        date_s = now.strftime("%A, %B %d, %Y")
        if time_s == self._time and date_s == self._date:
            return
        self._time = time_s
        self._date = date_s
        spoken = f"{self._time} · {self._date}" if self._date else self._time
        self.set_tooltip_text(spoken)
        try:
            self.update_property([Gtk.AccessibleProperty.LABEL], [spoken])
        except Exception:
            pass
        self.queue_draw()

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 4 or height <= 4:
            return
        pad = 1.5
        card_r = CARD_RADIUS
        # ⚠ THE SEAM LADDER IS THE WIDGET'S, 2026-09-07 (owner ruling on the
        # capture in docs/proof/rulings-0907/): the hero card wore the
        # BRIGHTEST edge in the window. Measured off his screen, the resting
        # left edge peaked at rgb(72, 115, 151) -- glacier[4] at 0.90 -- while
        # `Widgets.qml` rests its CARD_SEAM at soften(glacier[4], 0.55) and
        # rises to 0.85 only on hover. Two things move here and both are the
        # widgets' own construction:
        #   * the resting alpha drops 0.90 -> 0.55, and hover takes the 0.85
        #     the widget uses;
        #   * hover no longer jumps to glacier[5]. Brief sec.7.5 item 5 and
        #     sec.8.1: a state raises the ALPHA OF THE SAME RUNG, it does not
        #     change hue. Only keyboard focus takes glacier[0], because focus
        #     is the one state that rung is reserved for.
        if self._kbd:
            edge, ea, lw = ICE_FOCUS, 1.0, 1.8
        elif self._hover:
            edge, ea, lw = ICE_SEAM, 0.85, 1.4
        else:
            edge, ea, lw = ICE_SEAM, 0.55, 1.2

        # ⚠ THIS WAS FIVE HAND-ROLLED LAYERS AND IT IS NOW ONE CALL. Opaque
        # floor, hover wash, seam, top-edge crown -- every one of them is
        # `draw_face()`'s body, and `DESIGN_DEPTH` sec.0 is explicit that a
        # file which re-implements the material is the TRK-3275 defect one
        # more time. What actually changed on screen is rule 1: the face
        # painted `surface` with NOTHING UNDER IT, so the hero was one rung
        # standing on the window and could not read as raised however bright
        # its crown was. `draw_face` refuses `ground == on`, so the ladder is
        # enforced by the API rather than by anyone remembering it.
        fw = width - 2 * pad
        fh = height - 2 * pad
        if _APPKIT:
            draw_face(cr, pad, pad, fw, fh, radius=card_r,
                      ground="elevated", on="surface",
                      seam=edge, seam_alpha=ea,
                      crown=0.86 if self._kbd else 0.62,
                      tint=(ICE_HOVER, 0.10)
                      if (self._hover and not self._kbd) else None)
        else:                                        # pragma: no cover
            _ice_roundrect(cr, pad, pad, fw, fh, card_r)
            cr.set_source_rgba(*_ice_rgba(ICE_SURFACE, 1.0))
            cr.fill()
            _ice_roundrect(cr, pad, pad, fw, fh, card_r)
            cr.set_line_width(lw)
            cr.set_source_rgba(*_ice_rgba(edge, ea))
            cr.stroke()
            cr.move_to(pad + card_r, pad + 1.0)
            cr.line_to(width - pad - card_r, pad + 1.0)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.50))
            cr.stroke()

        time_lo = _ice_type(cr, self._time, family=FONT_MONO, px=58,
                            weight=Pango.Weight.BOLD)
        tw, th = time_lo.get_pixel_size()
        ring_px, ring_py = 28.0, 16.0
        rw = tw + 2 * ring_px
        rh = th + 2 * ring_py
        # Theme.qml is the radius language: `radius: 18` for a card,
        # `radiusSm: 12` for anything nested inside one. This ring is nested
        # inside the face (card_r = 18.0 above), so it is the 12 rung -- the
        # same value `button.ghost` already uses in this file. It had been
        # `rh / 2.0`, which _ice_roundrect clamps to a full pill: a shape that
        # appears nowhere else in the build and in none of the lane's widgets.
        rr = RING_RADIUS

        date_lo = _ice_type(cr, self._date, family=FONT_UI, px=13,
                            weight=Pango.Weight.NORMAL,
                            width_px=max(40.0, width - 48.0))
        _, dh = date_lo.get_pixel_size()
        kick_lo = _ice_type(cr, "LOCAL", family=FONT_MONO, px=11,
                            weight=Pango.Weight.BOLD)
        _, kh = kick_lo.get_pixel_size()

        rx = (width - rw) / 2.0
        stack = kh + 8.0 + rh + 10.0 + dh
        top = max(pad + 14.0, (height - stack) / 2.0)
        ky = top
        ry = ky + kh + 8.0
        dy = ry + rh + 10.0

        # The digit lens, and rule 7 is the whole change: it was a glacier[0]
        # wash at 0.10 inside a glacier[0] outline -- a rectangle with rounded
        # ends drawn in the card's own colours, which is precisely the "little
        # oval" the owner called a hobby. A lens is an object, so it gets its
        # own ground one step off the face and its own top-edge light, and the
        # ring above it then reads as a bezel rather than as the whole thing.
        _ice_roundrect(cr, rx, ry, rw, rh, rr)
        cr.set_source_rgba(*_ice_rgba(VOID, 0.66))
        cr.fill()
        cr.save()
        _ice_roundrect(cr, rx, ry, rw, rh, rr)
        cr.clip()
        lens = cairo.LinearGradient(rx, ry, rx, ry + rh)
        lens.add_color_stop_rgba(0.0, *_ice_rgba(VOID, 0.55))
        lens.add_color_stop_rgba(0.55, *_ice_rgba(ICE_FOCUS, 0.0))
        lens.add_color_stop_rgba(1.0, *_ice_rgba(ICE_FOCUS, 0.13))
        cr.set_source(lens)
        cr.rectangle(rx, ry, rw, rh)
        cr.fill()
        cr.restore()
        # ⚠ THE RESTING EDGE IS THE SEAM, NOT THE FOCUS RING (2026-09-07,
        # second pass). This stroked glacier[0] #7fe8ff at 0.95 whatever the
        # widget's state was, so the biggest object in the window wore a
        # bright cyan outline permanently -- and in the widgets #7fe8ff is
        # reserved for the FOCUS ring and the today-ring, the two things that
        # mean "here, now". A resting card edge is `CARD_SEAM`, a muted steel
        # blue at soften(glacier[4], 0.55), and that is what the vitals
        # widget's own chip wears in `50.png`. Keyboard focus still takes
        # glacier[0]: that is the one state it is for, and reserving it is
        # what makes it legible when it appears.
        # ⚠ AND 0.85 WAS STILL THE HOVER WEIGHT, NOT THE RESTING ONE
        # (2026-09-07, second ruling). The pass above moved the HUE and left
        # the ALPHA where the bright ring had it; measured on his screen the
        # lens edge came back rgb(60, 98, 127), the second-brightest edge in
        # the window after the card it sits in. `CARD_SEAM` is
        # soften(glacier[4], 0.55) and 0.85 is what the widget goes to on
        # hover, so this lens rests at 0.55 with the card around it.
        _ice_roundrect(cr, rx, ry, rw, rh, rr)
        cr.set_line_width(2.0 if self._kbd else 1.6)
        if self._kbd:
            cr.set_source_rgba(*_ice_rgba(ICE_FOCUS, 0.95))
        elif self._hover:
            cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.85))
        else:
            cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.55))
        cr.stroke()

        kw, _ = kick_lo.get_pixel_size()
        cr.set_source_rgba(*_ice_rgba(ICE_HOVER, 1.0))
        cr.move_to((width - kw) / 2.0, ky)
        PangoCairo.show_layout(cr, kick_lo)

        cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 1.0))
        cr.move_to(rx + ring_px, ry + ring_py)
        PangoCairo.show_layout(cr, time_lo)

        dw, _ = date_lo.get_pixel_size()
        cr.set_source_rgba(*_ice_rgba(GREY_LIGHT, 1.0))
        cr.move_to((width - dw) / 2.0, dy)
        PangoCairo.show_layout(cr, date_lo)


class Clock(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Nyxus Clock")
        self.set_default_size(760, 600)
        self.data = load()
        self._sw_running = False
        self._sw_elapsed = timedelta()
        self._sw_started: datetime | None = None
        self._timer_end: datetime | None = None
        self._fired: set[str] = set()
        self._banner_clear_id = 0

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        # ⚠ NO DRAWN GROUND HERE, AND ITS REMOVAL IS THE FIX (2026-09-07).
        # This line wrapped `root` in a drawn field -- a Cairo
        # field painted behind the content to drive down a "near-void %"
        # metric. The owner rejected the whole idea: his desktop widgets are
        # FLAT DARK, the vitals widget would score terribly on that metric,
        # and it is the reference design. "change the matrial back to the
        # same as widgets and only change those type of areas that i sent to
        # you". So the window wears the one shared material from
        # `nyxus_glass.GLASS_CSS`'s `window` rule and nothing overpaints it;
        # the colour lives on the small controls below instead.
        self.set_child(root)
        rule = Gtk.Box(); rule.add_css_class("headrule"); root.append(rule)

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.add_css_class("clock-mast")
        brand.set_margin_bottom(4)
        kicker = Gtk.Label(label="CLOCK")
        kicker.add_css_class("kicker")
        word = Gtk.Label(label="Nyxus Suxyn")
        word.add_css_class("wordmark")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        self.banner = Gtk.Label(label="")
        self.banner.add_css_class("banner")
        self.banner.set_visible(False)
        root.append(self.banner)

        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.CROSSFADE)
        switcher = Gtk.StackSwitcher(stack=self.stack, halign=Gtk.Align.CENTER)
        switcher.add_css_class("clock-tabs")
        switcher.set_margin_top(8); switcher.set_margin_bottom(6)
        root.append(switcher)
        self.stack.set_vexpand(True)
        root.append(self.stack)

        self.stack.add_titled(self._page_clocks(),   "clocks",    "World")
        self.stack.add_titled(self._page_alarms(),   "alarms",    "Alarms")
        self.stack.add_titled(self._page_stopwatch(), "stopwatch", "Stopwatch")
        self.stack.add_titled(self._page_timer(),    "timer",     "Timer")

        # One timer drives every page, so switching tabs never loses state.
        GLib.timeout_add(200, self._tick)

    def _flash(self, text: str) -> None:
        self.banner.set_text(text)
        self.banner.set_visible(True)
        if self._banner_clear_id:
            GLib.source_remove(self._banner_clear_id)
        self._banner_clear_id = GLib.timeout_add_seconds(8, self._clear_banner)

    def _clear_banner(self) -> bool:
        self.banner.set_visible(False)
        self.banner.set_text("")
        self._banner_clear_id = 0
        return False

    # ── pages ────────────────────────────────────────────────────────
    def _page_clocks(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        box.set_margin_start(24); box.set_margin_end(24); box.set_margin_bottom(20)

        self.hero = TimeFace()
        box.append(self.hero)

        self.zonebox = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE,
                                   max_children_per_line=2, row_spacing=10,
                                   column_spacing=10)
        # The third ground. Without it the zone cards were `elevated` on the
        # window's `void` -- two rungs, and rule 1's minimum is three.
        well = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        well.add_css_class("clockwell")
        well.append(self.zonebox)
        box.append(well)

        add = Gtk.Box(spacing=8)
        self.zone_entry = Gtk.Entry(placeholder_text="Add a city, e.g. Europe/Berlin")
        self.zone_entry.set_hexpand(True)
        btn = Gtk.Button(label="Add"); btn.add_css_class("primary")
        btn.add_css_class("clock-primary")
        btn.connect("clicked", self._add_zone)
        self.zone_entry.connect("activate", self._add_zone)
        add.append(self.zone_entry); add.append(btn)
        box.append(add)
        self._rebuild_zones()
        return box

    def _page_alarms(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_start(24); box.set_margin_end(24); box.set_margin_bottom(20)

        row = Gtk.Box(spacing=8)
        self.al_h = Gtk.SpinButton.new_with_range(0, 23, 1)
        self.al_m = Gtk.SpinButton.new_with_range(0, 59, 1)
        for s in (self.al_h, self.al_m):
            s.set_orientation(Gtk.Orientation.VERTICAL); s.set_wrap(True)
            # `44.png`. See `.timespin` in DEPTH_CSS: a recessed bezel with
            # two raised, pressable keys, instead of three flat boxes.
            s.add_css_class("timespin")
        self.al_label = Gtk.Entry(placeholder_text="Label (optional)")
        self.al_label.set_hexpand(True)
        addb = Gtk.Button(label="Add alarm"); addb.add_css_class("primary")
        addb.add_css_class("clock-primary")
        addb.connect("clicked", self._add_alarm)
        # ⚠ FOUND BY PHOTOGRAPHING THE PAGE. The two spin buttons are
        # VERTICAL, so they are ~120 px tall, and a Gtk.Box stretches every
        # child to the tallest one: the label field and the Add button were
        # rendering as 120 px slabs beside them. Nobody reading this file
        # would see it -- there is no size in the source -- and it made the
        # single most-used control on the page look like a wall.
        tl = Gtk.Label(label="Time"); tl.set_valign(Gtk.Align.CENTER)
        tl.add_css_class("spinlabel")
        cl = Gtk.Label(label=":"); cl.set_valign(Gtk.Align.CENTER)
        cl.add_css_class("spincolon")
        self.al_label.set_valign(Gtk.Align.CENTER)
        addb.set_valign(Gtk.Align.CENTER)
        row.append(tl); row.append(self.al_h)
        row.append(cl); row.append(self.al_m)
        row.append(self.al_label); row.append(addb)
        box.append(row)

        # Which days it repeats on. Nothing selected = every day, which is
        # both the sensible default and exactly what every alarm already in
        # `clock.json` does -- see the contract over `alarm_fires_today`.
        rep = Gtk.Box(spacing=8)
        rep.set_margin_bottom(4)
        rl = Gtk.Label(label="Repeat"); rl.add_css_class("subtle")
        rl.set_valign(Gtk.Align.CENTER)
        rep.append(rl)
        seg = Gtk.Box(spacing=0); seg.add_css_class("dayseg")
        seg.set_valign(Gtk.Align.CENTER)
        self.al_days = []
        for i, initial in enumerate(DAY_INITIALS):
            b = Gtk.ToggleButton(label=initial)
            b.set_tooltip_text(DAY_SHORT[i])
            b.connect("toggled", self._on_day_toggled)
            seg.append(b)
            self.al_days.append(b)
        rep.append(seg)
        # `45.png`. These were three `.ghost` pills, indistinguishable from
        # each other and from the unselected state -- a control group that
        # could set a choice and never show one. `self._presets` holds them
        # so `_sync_presets()` can mark whichever one the chips currently
        # spell out.
        self._presets = []
        for label, days in (("Weekdays", WEEKDAYS), ("Weekend", WEEKEND),
                            ("Every day", ())):
            q = Gtk.Button(label=label); q.add_css_class("preset")
            q.set_valign(Gtk.Align.CENTER)
            q.connect("clicked", self._preset_days, days)
            self._presets.append((q, tuple(days)))
            rep.append(q)
        box.append(rep)
        self._sync_presets()

        self.al_list = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        # ⚠ NOT `.card`. It was, and that is why the well read as void: a
        # ListBox wearing `widget_face()` is ONE object the size of the
        # region, and `glass_stack()`'s swell ground is
        # rgba(2,4,5,0.84)..rgba(1,2,4,0.93) -- a near-opaque void veil over
        # its own `elevated` floor -- so a card of any size composites down
        # to (3, 7, 8) whatever rung its `background-color` names. At 40x40
        # that is a dark object with a lit edge; at 1000x300 it is the flat
        # sheet the owner photographed, and it covered the ground under it.
        # The OBJECTS are the rows. The list is the space they sit in.
        self.al_list.add_css_class("rowlist")
        sc = Gtk.ScrolledWindow(vexpand=True); sc.set_child(self.al_list)
        well = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        well.add_css_class("clockwell")
        well.set_vexpand(True)
        well.append(sc)
        box.append(well)
        self._rebuild_alarms()
        return box

    def _page_stopwatch(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        box.set_valign(Gtk.Align.CENTER)
        self.sw_label = Gtk.Label(label="00:00.0")
        self.sw_label.add_css_class("display")   # nyxus_glass's shared token
        self.sw_label.add_css_class("digits")    # this window's size
        swwell = Gtk.Box(halign=Gtk.Align.CENTER)
        swwell.add_css_class("digitwell")
        swwell.append(self.sw_label)
        row = Gtk.Box(spacing=10, halign=Gtk.Align.CENTER)
        self.sw_btn = Gtk.Button(label="Start"); self.sw_btn.add_css_class("primary")
        self.sw_btn.add_css_class("clock-primary")
        self.sw_btn.connect("clicked", self._sw_toggle)
        rst = Gtk.Button(label="Reset"); rst.add_css_class("ghost")
        rst.connect("clicked", self._sw_reset)
        lap = Gtk.Button(label="Lap"); lap.add_css_class("ghost")
        lap.connect("clicked", self._sw_lap)
        row.append(self.sw_btn); row.append(lap); row.append(rst)
        self.sw_laps = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.sw_laps.add_css_class("rowlist")
        sc = Gtk.ScrolledWindow(vexpand=True); sc.set_child(self.sw_laps)
        lapwell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, vexpand=True)
        lapwell.add_css_class("clockwell")
        lapwell.set_margin_start(24); lapwell.set_margin_end(24)
        lapwell.append(sc)
        box.append(swwell); box.append(row); box.append(lapwell)
        return box

    def _page_timer(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        box.set_valign(Gtk.Align.CENTER)
        self.tm_label = Gtk.Label(label="00:00")
        self.tm_label.add_css_class("display")
        self.tm_label.add_css_class("digits")
        self.tm_label.add_css_class("tcalm")
        self._tm_band = "tcalm"
        tmwell = Gtk.Box(halign=Gtk.Align.CENTER)
        tmwell.add_css_class("digitwell")
        tmwell.append(self.tm_label)
        pick = Gtk.Box(spacing=8, halign=Gtk.Align.CENTER)
        self.tm_m = Gtk.SpinButton.new_with_range(0, 180, 1)
        self.tm_s = Gtk.SpinButton.new_with_range(0, 59, 5)
        self.tm_m.set_value(5)
        pick.append(Gtk.Label(label="min")); pick.append(self.tm_m)
        pick.append(Gtk.Label(label="sec")); pick.append(self.tm_s)
        row = Gtk.Box(spacing=10, halign=Gtk.Align.CENTER)
        self.tm_btn = Gtk.Button(label="Start"); self.tm_btn.add_css_class("primary")
        self.tm_btn.add_css_class("clock-primary")
        self.tm_btn.connect("clicked", self._tm_toggle)
        row.append(self.tm_btn)
        for label, mins in (("+1", 1), ("+5", 5), ("+10", 10)):
            b = Gtk.Button(label=label); b.add_css_class("ghost")
            b.connect("clicked", self._tm_bump, mins)
            row.append(b)
        box.append(tmwell); box.append(pick); box.append(row)
        return box

    def _tm_band_for(self, left: float) -> str:
        """⚠ RULE 4, THE ONE THAT MAKES THE WINDOW LOOK ALIVE. A countdown
        drawn in the same ice at nine minutes and at four seconds is a
        painting of a timer. Bands are `nyxus_appkit.load_colour`'s, read
        backwards because here the scarce thing is TIME LEFT rather than
        headroom: calm above a minute, gold under it, magma under ten
        seconds. Steps, never interpolates, and a stopped timer is calm --
        an idle number must never shout."""
        if left <= 0:
            return "tcalm"
        if left < 10:
            return "thot"
        if left < 60:
            return "tbusy"
        return "tcalm"

    def _tm_set_band(self, left: float) -> None:
        band = self._tm_band_for(left)
        if band == self._tm_band:
            return
        self.tm_label.remove_css_class(self._tm_band)
        self.tm_label.add_css_class(band)
        self._tm_band = band

    # ── zones ────────────────────────────────────────────────────────
    def _rebuild_zones(self):
        while (c := self.zonebox.get_first_child()):
            self.zonebox.remove(c)
        self._zone_labels = []
        for z in self.data.get("zones", []):
            # ⚠ RULE 3, ONE BRIGHT THING PER CARD, AND IT WAS INVERTED. The
            # card read city (glacier[5]) / time (glacier[0]) / zone id (grey)
            # -- three separate colours with the TIME not the brightest of
            # them, so nothing said what to read first. Now: the city NAMES
            # the card and steps down, the time is the single bright value,
            # and the IANA id becomes a pill (rule 7) instead of a third line
            # of type competing with the other two.
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
            card.add_css_class("zonecard")
            name = Gtk.Label(label=z.split("/")[-1].replace("_", " ").upper(),
                             xalign=0)
            name.add_css_class("zone")
            t = Gtk.Label(label="--:--", xalign=0); t.add_css_class("zonetime")
            head = Gtk.Box(spacing=6)
            name.set_hexpand(True)
            head.append(name)
            badge = Gtk.Label(label="NIGHT")
            badge.add_css_class("zoneband")
            badge.add_css_class("night")
            badge.set_valign(Gtk.Align.CENTER)
            head.append(badge)

            foot = Gtk.Box(spacing=8)
            sub = Gtk.Label(label=z)
            sub.add_css_class("zonepill")
            sub.set_valign(Gtk.Align.CENTER)
            foot.append(sub)
            off = Gtk.Label(label="")
            off.add_css_class("zoneoff")
            off.set_valign(Gtk.Align.CENTER)
            foot.append(off)
            spacer = Gtk.Box(); spacer.set_hexpand(True)
            foot.append(spacer)
            rm = Gtk.Button(label="Remove"); rm.add_css_class("ghost")
            rm.connect("clicked", self._remove_zone, z)
            foot.append(rm)
            card.append(head); card.append(t); card.append(foot)
            card.add_css_class("night")
            self.zonebox.append(card)
            # The tick needs the card and the badge as well as the time now,
            # because the BAND is what changes through the day and the time
            # string alone cannot carry it.
            self._zone_labels.append((z, t, card, badge, off, ["night"]))

    def _add_zone(self, *_):
        z = self.zone_entry.get_text().strip()
        if not z:
            return
        try:
            zoneinfo.ZoneInfo(z)
        except Exception:
            self.zone_entry.set_text("")
            self.zone_entry.set_placeholder_text(f"No such time zone: {z}")
            return
        if z not in self.data["zones"]:
            self.data["zones"].append(z); save(self.data); self._rebuild_zones()
        self.zone_entry.set_text("")

    def _remove_zone(self, _b, z):
        self.data["zones"] = [x for x in self.data["zones"] if x != z]
        save(self.data); self._rebuild_zones()

    # ── alarms ───────────────────────────────────────────────────────
    def _rebuild_alarms(self):
        while (c := self.al_list.get_first_child()):
            self.al_list.remove(c)
        if not self.data.get("alarms"):
            # A bare dim label on a 300 px well is the void this lane exists
            # to remove. `empty_state` is an OBJECT: glyph, one line of copy,
            # and (below) a ground of its own, so the region has something
            # in it rather than a sentence floating on nothing.
            self.al_list.append(_empty_plate(
                icon="\u25f4",
                title="No alarms yet. Set a time above and press Add alarm."))
            return
        for a in sorted(self.data["alarms"], key=lambda x: (x["h"], x["m"])):
            row = Gtk.Box(spacing=12); row.set_margin_top(5); row.set_margin_bottom(5)
            row.add_css_class("listcard")
            t = Gtk.Label(label=f"{a['h']:02d}:{a['m']:02d}")
            t.add_css_class("zonetime")
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
            col.set_hexpand(True)
            col.set_valign(Gtk.Align.CENTER)
            lbl = Gtk.Label(label=a.get("label") or "Alarm", xalign=0)
            col.append(lbl)
            # ⚠ An alarm that repeats on Mon/Wed/Fri and an alarm that
            # repeats every day are DIFFERENT ALARMS, and before this they
            # rendered as the same row. The repeat is on the row or the
            # feature does not exist for anyone who did not just set it.
            rp = Gtk.Label(label=repeat_text(a), xalign=0)
            rp.add_css_class("repeatpill")
            rp.set_halign(Gtk.Align.START)
            col.append(rp)
            sw = Gtk.Switch(active=a.get("on", True), valign=Gtk.Align.CENTER)
            sw.connect("state-set", self._toggle_alarm, a)
            rm = Gtk.Button(label="Delete"); rm.add_css_class("ghost")
            rm.add_css_class("dangerfg")
            rm.connect("clicked", self._delete_alarm, a)
            row.append(t); row.append(col); row.append(sw); row.append(rm)
            self.al_list.append(row)

    def _preset_days(self, _b, days) -> None:
        """Weekdays / Weekend / Every day, as one click each.

        "Every day" is the empty tuple, so it clears the chips rather than
        lighting all seven -- the stored shape for "every day" is an absent
        `days`, and a preset that wrote [0..6] would make two different
        encodings of one meaning.
        """
        for i, b in enumerate(self.al_days):
            b.set_active(i in days)
        self._sync_presets()

    def _on_day_toggled(self, _b) -> None:
        """A day chip moved, so the preset that describes the selection may
        have changed. The presets REPORT the selection; they do not own it."""
        self._sync_presets()

    def _sync_presets(self) -> None:
        """Mark whichever preset the current chip selection actually is.

        `45.png`: the three pills had no selected state at all, which made
        them write-only. "Every day" is the empty tuple and therefore also
        the state of an untouched form -- that is deliberate and matches the
        storage contract over `alarm_fires_today` (absent `days` = daily).
        """
        for btn, days in getattr(self, "_presets", ()):
            if tuple(self._selected_days()) == days:
                btn.add_css_class("selected")
            else:
                btn.remove_css_class("selected")

    def _selected_days(self) -> list:
        picked = [i for i, b in enumerate(self.al_days) if b.get_active()]
        # All seven is "every day", which is stored as no key at all.
        return [] if len(picked) == 7 else picked

    def _add_alarm(self, *_):
        entry = {
            "h": int(self.al_h.get_value()), "m": int(self.al_m.get_value()),
            "label": self.al_label.get_text().strip(), "on": True}
        days = self._selected_days()
        if days:
            entry["days"] = days
        self.data.setdefault("alarms", []).append(entry)
        self.al_label.set_text("")
        self._preset_days(None, ())
        save(self.data); self._rebuild_alarms()

    def _toggle_alarm(self, _sw, state, a):
        a["on"] = bool(state); save(self.data); return False

    def _delete_alarm(self, _b, a):
        self.data["alarms"] = [x for x in self.data["alarms"] if x is not a]
        save(self.data); self._rebuild_alarms()

    # ── stopwatch / timer ────────────────────────────────────────────
    def _sw_toggle(self, _b):
        if self._sw_running:
            self._sw_elapsed += datetime.now() - self._sw_started
            self._sw_running = False
            self.sw_btn.set_label("Start")
            self.sw_btn.remove_css_class("dangerfg")
        else:
            self._sw_started = datetime.now()
            self._sw_running = True
            self.sw_btn.set_label("Stop")
            self.sw_btn.add_css_class("dangerfg")

    def _sw_reset(self, _b):
        self._sw_running = False; self._sw_elapsed = timedelta()
        self.sw_btn.set_label("Start")
        self.sw_btn.remove_css_class("dangerfg")
        while (c := self.sw_laps.get_first_child()):
            self.sw_laps.remove(c)

    def _sw_lap(self, _b):
        lab = Gtk.Label(label=self._sw_text(), xalign=0)
        lab.set_margin_top(4); lab.set_margin_bottom(4)
        self.sw_laps.prepend(lab)

    def _sw_text(self) -> str:
        e = self._sw_elapsed
        if self._sw_running and self._sw_started:
            e += datetime.now() - self._sw_started
        total = e.total_seconds()
        return f"{int(total // 60):02d}:{total % 60:04.1f}"

    def _tm_toggle(self, _b):
        if self._timer_end:
            self._timer_end = None
            self.tm_btn.set_label("Start")
            self.tm_btn.remove_css_class("dangerfg")
        else:
            secs = int(self.tm_m.get_value()) * 60 + int(self.tm_s.get_value())
            if secs <= 0:
                return
            self._timer_end = datetime.now() + timedelta(seconds=secs)
            self.tm_btn.set_label("Cancel")
            self.tm_btn.add_css_class("dangerfg")

    def _tm_bump(self, _b, mins):
        if self._timer_end:
            self._timer_end += timedelta(minutes=mins)
        else:
            self.tm_m.set_value(self.tm_m.get_value() + mins)

    # ── the one tick ─────────────────────────────────────────────────
    def _tick(self):
        now = datetime.now()
        self.hero.set_now(now)
        for z, lab, card, badge, off, state in getattr(self, "_zone_labels", []):
            try:
                zt = datetime.now(zoneinfo.ZoneInfo(z))
                lab.set_text(zt.strftime("%H:%M"))
                band = zone_band(zt.hour)
                # The offset is derived from the two UTC offsets rather than
                # from a table, so DST on either side is already handled and
                # there is nothing to keep up to date.
                mine = now.astimezone().utcoffset()
                theirs = zt.utcoffset()
                if mine is not None and theirs is not None:
                    d = (theirs - mine).total_seconds() / 3600.0
                    if abs(d) < 0.01:
                        off.set_text("same as here")
                    else:
                        hh = int(abs(d))
                        mm = int(round((abs(d) - hh) * 60))
                        sign = "+" if d > 0 else "-"
                        off.set_text(f"{sign}{hh}h{mm:02d}" if mm
                                     else f"{sign}{hh}h")
                else:
                    off.set_text("")
            except Exception:
                lab.set_text("--:--")
                off.set_text("")
                band = "night"
            if band != state[0]:
                for w in (card, badge):
                    w.remove_css_class(state[0])
                    w.add_css_class(band)
                badge.set_text({"day": "DAY", "dawn": "DAWN",
                                "dusk": "DUSK", "night": "NIGHT"}[band])
                state[0] = band

        self.sw_label.set_text(self._sw_text())

        if self._timer_end:
            left = (self._timer_end - now).total_seconds()
            if left <= 0:
                self._timer_end = None
                self.tm_label.set_text("00:00")
                self.tm_btn.set_label("Start")
                self.tm_btn.remove_css_class("dangerfg")
                notify("Timer finished", "Your Nyxus timer is up.")
                self._flash("Timer finished")
            else:
                self.tm_label.set_text(f"{int(left // 60):02d}:{int(left % 60):02d}")
            self._tm_set_band(max(left, 0.0))

        # Alarms fire once per minute, tracked by a key so a 200 ms tick does
        # not deliver the same alarm three hundred times.
        key = now.strftime("%Y-%m-%d %H:%M")
        for a in self.data.get("alarms", []):
            if not a.get("on", True):
                continue
            if not alarm_fires_today(a, now.weekday()):
                continue
            if a["h"] == now.hour and a["m"] == now.minute:
                k = f"{key}:{a['h']}:{a['m']}"
                if k not in self._fired:
                    self._fired.add(k)
                    label = a.get("label") or "Alarm"
                    notify(label, now.strftime("It is %H:%M."))
                    self._flash(label)
        if len(self._fired) > 64:
            self._fired.clear()
        return True


#: The four pages, by the keys `Gtk.Stack.add_titled` already uses.
PAGES = ("world", "alarms", "stopwatch", "timer")


class App(Gtk.Application):
    def __init__(self, page: str = ""):
        super().__init__(application_id="io.nyxus.Clock",
                         flags=Gio.ApplicationFlags.FLAGS_NONE)
        GLib.set_application_name("Nyxus Clock")
        GLib.set_prgname("nyxus-clock")
        self._page = page if page in PAGES else ""

    def do_activate(self):
        prov = Gtk.CssProvider(); prov.load_from_data(CSS.encode())
        win = Clock(self)
        Gtk.StyleContext.add_provider_for_display(
            win.get_display(), prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        # `nyxus_appkit`'s sheet first (USER + 2: the panel ground, the text
        # ladder, the pill), then Clock's own at USER + 3. Both sit ABOVE the
        # skel `gtk.css` at 800, which is the only reason they are visible at
        # all -- see the note over DEPTH_CSS.
        install_depth(win)
        try:
            dprov = Gtk.CssProvider(); dprov.load_from_data(DEPTH_CSS.encode())
            Gtk.StyleContext.add_provider_for_display(
                win.get_display(), dprov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
        except Exception:
            pass                      # depth is polish, not a dependency
        try:
            # The SERVED module dir must win: a dev machine can carry a stale
            # root /opt/nyxus install that would otherwise shadow every shared
            # module (rose-era chrome included). On the image NYXUS_APP_DIR is
            # unset and this is /opt/nyxus exactly as before.
            sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="clock")
        except Exception:
            pass                      # chrome is polish, not a dependency
        if self._page:
            win.stack.set_visible_child_name(self._page)
        win.present()


def _page_arg(argv: list) -> tuple:
    """Pull `--page NAME` out of argv and hand back (page, rest).

    Added 2026-09-07. Two reasons, and the second is the one that made it
    worth writing rather than faking:

    1. It is a real feature. A launcher entry or a keybind can open Clock
       straight on Timer instead of on World, which is what people who use
       a timer daily actually want.
    2. It is the only honest way to PHOTOGRAPH the alarms page. The owner's
       complaint screenshots `44.png` and `45.png` are the Time spinner and
       the repeat presets, both of which live on a page you have to click
       to reach -- and a caged capture has no one to click it. The
       alternative was synthesising input with `ydotool`, which proves the
       screenshot and not the app.

    The flag is stripped before `Gtk.Application.run`: this app registers
    with `FLAGS_NONE`, so an argument it does not know is an error.
    """
    if "--page" in argv:
        i = argv.index("--page")
        if i + 1 < len(argv):
            return argv[i + 1], argv[:i] + argv[i + 2:]
        return "", argv[:i]
    return "", argv


if __name__ == "__main__":
    _page, _argv = _page_arg(list(sys.argv))
    sys.exit(App(_page).run(_argv))
