#!/usr/bin/env python3
"""
Nyxus Weather — current conditions, the next 24 hours, and the week.

`nyxus-weather` shipped as a launcher pointing at /opt/nyxus-weather/main.py,
a directory that does not exist, so it was in the menu and did nothing.

Chrome is glacier ice (owner 2026-08-20), the same rungs Media locked, so
this window matches the desktop. The layout is the sky — one ice sky card
the temperature lives in (elevated body, seam bezel, peak crown, glacier[0]
ring), a 24-hour horizon with rain chance under each hour, a week of day
cards, saved places as chips — not Media's cover, not Files' crumb, not a
spreadsheet of numbers.

Uses Open-Meteo: no API key, no account, no tracking. Location comes from
~/.config/nyxus/weather.json, or is looked up by name through Open-Meteo's
geocoder. Everything is cached, so opening the window offline shows the last
reading with an honest timestamp rather than an error.

Built out 2026-08-11 (WIP-331). The app asked Open-Meteo for six fields and
drew a six-day strip. Open-Meteo serves all of the following on the SAME
free, keyless endpoint, so leaving them out was not a cost decision:

  · HOURLY. "Will it rain before I get home" is the actual question people
    open a weather app to answer, and a daily high/low cannot answer it.
    24 hours, with precipitation probability under each.
  · SAVED PLACES. One location meant re-searching every time you wanted to
    look at somewhere else. Places persist and switch in one click.
  · SUN TIMES, UV, PRESSURE, WIND DIRECTION, PRECIPITATION TOTALS.
  · AIR QUALITY, from Open-Meteo's air-quality endpoint — European AQI plus
    PM2.5/PM10, which on a bad day matters more than the temperature.
  · °C/°F and km/h/mph, converted server-side so the numbers never disagree.

Everything above is one request each for weather and air quality, both
cached, both off the UI thread. There is no second weather stack.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import math
import os
import sys
import threading
import time
import urllib.parse
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path

import cairo

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gtk, GLib, Gio, Gdk, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import apply_glass, head_rule, widget_face  # noqa: E402

# ══ EVERY THEME COLOUR IN THIS FILE COMES FROM `nyxus_palette` ══════════
#
# ⚠ THIS IMPORT MOVED UP HERE AND LOST ITS `except` BRANCH. It used to sit
# BELOW the chrome constants, wrapped in a `try`, so the ice rungs and the
# temperature bands had to be RETYPED as hexes — twenty-one of them — and the
# `except` then re-declared GREY_TERTIARY, VOID, the two font families and a
# whole violet accent as more literals. Both halves are the same defect: a
# copy of the palette cannot follow the original when the original moves, and
# a fallback that invents colours on a broken install means nobody ever sees
# the copy go stale. `nyxus_media.py` states the rule — there is no second
# copy of the palette in this file, by rule — and a missing palette is FATAL
# rather than silently rendering in some other product's colours.
#
# Everything below is therefore an ALIAS of a published name, not a value.
from nyxus_palette import (  # noqa: E402
    ACCENT_FAMILIES, GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE,
    GLACIER_INTERACTIVE, GLACIER_PEAK, GLACIER_PRIMARY,
    ELEVATED, SURFACE, VOID,
    TEAL_GLOW, GOLD_GLOW,
    WHITE_OFF, GREY_LIGHT, GREY_TERTIARY,
    FONT_UI, FONT_MONO,
    rgba_str, assert_no_forbidden, install_hud_css, app_accent, accent_depth,
)

# ── the live sky ──────────────────────────────────────────────────────
# ⚠ ONE DEFINITION, IMPORTED. `nyxus_sky` owns the weather-as-a-picture
# material and imports no GTK, so it is exercisable from a terminal
# (`python3 nyxus_sky.py`) and by a gate. Its header records what was
# searched before it was written and what was reused — in particular that
# `shell/shaders/lockweather.frag` already draws this scene in GLSL and
# CANNOT be reused from a GTK Cairo window, which is why a Cairo one
# exists at all. Do not grow a second copy of any of it in this file;
# that is precisely what TRK-3275/TRK-3371 had to remove from Media.
try:
    import nyxus_sky as SKY
except Exception as _e:                                   # pragma: no cover
    SKY = None
    print(f"nyxus-weather: live sky unavailable: {_e}", file=sys.stderr)

# ── the shared instrument ─────────────────────────────────────────────
# The segmented-cell graph language, defined once in `nyxus_cells` by the
# lane that owns it. Weather INHERITS it rather than drawing a second kind
# of chart: a build with two chart vocabularies is the same defect as a
# build with two glass recipes.
try:
    from nyxus_cells import cell_field, cell_mirror
except Exception:                                         # pragma: no cover
    cell_field = cell_mirror = None

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Weather has no destructive chrome, so no magma.
# ⚠ THESE ARE ALIASES NOW, NOT HEXES. Each line used to type the value of a
# rung that already had a published name, which is how this app could stop
# matching the desktop without anyone editing it. `GLACIER` IS
# `theme/accent.json` `_paint_layers.glacier`, so the rungs are reached by
# index or by their own constant and nothing here re-cuts them.
ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
ICE_NAV = GLACIER[1]              # glacier[1] — no separate constant, by index
ICE_DEEP = GLACIER_DEEP           # glacier[3]
ICE_SEAM = GLACIER_HAIRLINE       # glacier[4] · THE SEAM
ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
ICE_PEAK = GLACIER_PEAK           # glacier[6]
ICE_ELEVATED = ELEVATED   # accent.json elevated — card body, opaque, not a veil
ICE_SURFACE = SURFACE     # accent.json surface — the deck a card sits ON
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

# ══════════════════════════════════════════════════════════════════════
# DEPTH rule 4 — the temperature bands (TRK-3764)
# ══════════════════════════════════════════════════════════════════════
# ⚠ THE SAME VOCABULARY AS MONITOR, ON A DIFFERENT SCALE. The owner looked
# at Monitor on 2026-09-06 and said *"monitor looks great so far thats what
# ive been trying to say needed to hapopem"*, so `nyxus_sysmon_gtk.py` is
# the ratified reading of DESIGN_DEPTH and this file follows it rather than
# inventing a second interpretation.
#
# Monitor's `load_hex` steps calm -> busy -> hot at 60% and 85% and its
# `temp_color` reuses the SAME three colours at 60 C and 85 C, on the
# principle it states in as many words: *one vocabulary, two scales*.
# Weather is the third scale. Its edges are air temperature, where the
# meaning is not calm/busy/hot but cold/cool/warm/hot — and it needs a
# FOURTH rung below Monitor's three, because "below freezing" is a
# genuinely different fact from "cool" and it is the one thing people open
# a weather app to check in January.
#
# The rung added is azure #52a0ea, and it is added at the COLD end where
# the ladder still has room: azure is a deeper, colder blue than glacier
# (hue 211 against 194, 17 deg apart, rule 8 safe), so cold -> cool -> warm
# -> hot reads in one direction with no doubling back. The three rungs
# above it are Monitor's, unchanged, to the hex.
#
# The thresholds are the ones a person actually uses, not round numbers:
# 0 C is freezing and 32 F is the same fact; 15 C / 59 F is where a coat
# stops being optional; 27 C / 81 F is where heat is the story of the day.
# The definitions live in nyxus_sky.TEMP_BANDS so the picture and the
# numbers can never disagree — one table, two consumers.
# ⚠ NAMED, NOT TYPED — AND ONE OF THE NAMES IS NOT THE ONE THE OLD COMMENT
# CLAIMED. These four are SEMANTIC colours (a temperature is a fact, not
# chrome), so their VALUES are unchanged; what changed is that each now
# points at the palette row it was a copy of. Three are `ACCENT_FAMILIES`
# glow stops reached by name; gold and teal also have their own constants.
#
# ⚠ `BAND_COOL` IS TEAL GLOW, AND `LOAD_CALM` IS NOT. The line here used to
# read "Monitor's LOAD_CALM", but the palette's `LOAD_CALM` is
# `GLACIER_PRIMARY` #b7e6f2 (the widgets' own resting band, CellMeter.qml:76)
# — this is #5cc6ea, teal glow, a different blue. That claim was inherited
# from the same drifted copy `nyxus_sysmon_gtk.py` was just cleaned of. The
# value is LEFT ALONE here because a cool-air band is this app's own reading
# of the ladder and re-hueing the forecast is an owner call, not a rename —
# but the comment now names what the colour actually is.
BAND_FREEZING = ACCENT_FAMILIES["azure"][2]  # azure glow · below 0 C / 32 F
BAND_COOL = TEAL_GLOW       # accent.json teal_glow   · NOT LOAD_CALM, see above
BAND_WARM = GOLD_GLOW       # accent.json gold_glow   · Monitor's LOAD_BUSY
BAND_HOT = ACCENT_FAMILIES["magma"][2]  # magma glow  · Monitor's LOAD_HOT
#: Each band's own deep stop, so a cell fades to its own family and never
#: to whatever happens to be behind the card. Monitor's `LOAD_DEEP`, plus
#: azure's, read from the same `ACCENT_FAMILIES` rows.
#: Each deep stop is its OWN family's [0], read from ACCENT_FAMILIES rather
#: than retyped, so a retuned family carries its deep end along with it —
#: exactly the shape Monitor's `LOAD_DEEP` uses.
BAND_DEEP = {
    BAND_FREEZING: ACCENT_FAMILIES["azure"][0],
    BAND_COOL: ACCENT_FAMILIES["teal"][0],
    BAND_WARM: ACCENT_FAMILIES["gold"][0],
    BAND_HOT: ACCENT_FAMILIES["magma"][0],
}

# DEPTH rule 6 — paired opposites get two colours. A high and a low are the
# same shape of fact as a download and an upload, so this file takes a pair
# the same way Monitor does.
#
# ⚠ THE OLD COMMENT SAID "Monitor's PAIR_IN / PAIR_OUT to the hex" AND ONLY
# HALF OF THAT WAS TRUE. Monitor pairs teal glow with AZURE glow (two
# neighbours of one region of the wheel); this pairs teal glow with GOLD
# glow, because a high and a low are warm-against-cold and not two shades of
# the same errand. Values unchanged — only the names and the claim are fixed,
# and they are now the SAME rows the bands above use, so a warm day and the
# day's high cannot drift apart.
PAIR_HIGH = GOLD_GLOW       # the day's high — the warm half of the pair
PAIR_LOW = TEAL_GLOW        # the day's low  — the cold half


def _band_hex(celsius) -> str:
    """Air temperature in Celsius -> the band's glow hex. Steps, never
    interpolates (rule 8), and never mixes across the wheel."""
    if SKY is not None:
        return {"freezing": BAND_FREEZING, "cool": BAND_COOL,
                "warm": BAND_WARM, "hot": BAND_HOT}[SKY.temp_band_name(celsius)]
    try:
        c = float(celsius)
    except (TypeError, ValueError):
        return BAND_COOL
    return (BAND_FREEZING if c < 0 else BAND_COOL if c < 15
            else BAND_WARM if c < 27 else BAND_HOT)

# ── palette (single source of truth) ────────────────────────────────
# ⚠ THE IMPORT IS AT THE TOP OF THIS FILE NOW AND THE FALLBACK IS GONE.
# A second `from nyxus_palette import (...)` used to sit here inside a
# `try`, and its `except` re-declared GREY_TERTIARY, VOID, the two font
# families and a whole violet accent as literals while re-implementing
# `rgba_str`. That branch only ever fires on a broken install, so nobody
# sees it, and it quietly holds a private copy of theme values forever.
# The honest path — `nyxus_media.py`'s and now Monitor's — is that a
# missing palette is FATAL rather than rendered in invented colours.

# ── THIS APP'S IDENTITY, AND THE ONE THING IT IS NOT ALLOWED NEAR ────
# Weather is VIOLET — Store's family, "a picture of the sky", NOT Media's.
# It is grouped with browsing rather than with the player because what you
# do here is look at a forecast and choose a place, not play something.
#
# ⚠ THE ACCENT STOPS AT THE EDGE OF THE SCENE, AND THAT IS THE WHOLE RULE
# FOR THIS FILE. `SkyHero` draws live rain, snow, cloud, fog and stars in
# Cairo, and `_band_hex` already colours the objects by temperature — the
# owner's own ruling is that the sky stays a sky. When it is raining, THAT
# is the app's colour. So not one accent value reaches `SkyHero`, `DayArc`,
# `HourBand`, `RangeBar`, `.dayhi` / `.daylo` (Monitor's paired rungs) or
# `_band_hex`. The accent lives only where the app talks about ITSELF: the
# wordmark, the chip you have chosen, and the deck the cards stand on.
#
# ⚠ `.daycard.today` ALSO STAYS GLACIER. "Today" is a FACT about time, in
# the same class as a temperature — rule 4 outranks identity, and a violet
# "today" beside a violet "chosen place" would make one hue answer two
# different questions in one window.
ACCENT = app_accent("weather")
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]
# ⚠ NO DRAWN GROUND, AND THE ABSENCE IS THE RULING. This file wrapped its
# root in the `nyxus_appkit` ground installer for exactly one commit and the
# owner ruled against it: "change the material back to the same as widgets ...
# NOT THE MAIN MATERIAL". The window ground is the shared dark glass the
# desktop widgets wear, flat, and nothing overpaints it. Weather has the one
# drawn field it is allowed — `SkyHero`, which is a picture of the sky and
# not a ground — so a second field under the decks was two textures arguing.
# The work moved onto the readouts, the day strip and the chips.


DEPTH = accent_depth("weather")
# ⚠ `ground` IS DELIBERATELY NOT UNPACKED. The rung still exists in
# `accent_depth`, but nothing in this file may paint a ground any more
# (see the ruling at the top), and a name bound to a colour nobody
# paints is how the next reader re-introduces the thing that was ruled
# out. The accent reaches the OBJECTS: A_PANEL, A_CARD, A_CHOSEN, A_LIT.
# ⚠ `panel` IS ALSO NOT UNPACKED ANY MORE, FOR THE SAME REASON AS `ground`.
# It was the deck's fill and the deck is near-black now (see `.sky-deck`).
# Leaving the name bound to a colour nothing paints is how the wash comes
# back: the next reader finds a ready-made accent rung and a surface to put
# it on. The rungs that ARE painted, all of them on objects, are below.
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

GLib.set_application_name("Nyxus Weather")
GLib.set_prgname("nyxus-weather")

CONF = Path(os.path.expanduser("~/.config/nyxus/weather.json"))
CACHE = Path(os.path.expanduser("~/.cache/nyxus/weather-cache.json"))
UA = "nyxus-weather/1.0 (+https://github.com/Joeythekidd/Nyxus-Suxyn)"

# WMO weather codes -> (label, glyph). Open-Meteo speaks WMO, not words.
WMO = {
    0: ("Clear", "☀"), 1: ("Mostly clear", "🌤"), 2: ("Partly cloudy", "⛅"),
    3: ("Overcast", "☁"), 45: ("Fog", "🌫"), 48: ("Rime fog", "🌫"),
    51: ("Light drizzle", "🌦"), 53: ("Drizzle", "🌦"), 55: ("Heavy drizzle", "🌦"),
    61: ("Light rain", "🌧"), 63: ("Rain", "🌧"), 65: ("Heavy rain", "🌧"),
    66: ("Freezing rain", "🌧"), 67: ("Freezing rain", "🌧"),
    71: ("Light snow", "🌨"), 73: ("Snow", "🌨"), 75: ("Heavy snow", "🌨"),
    77: ("Snow grains", "🌨"), 80: ("Showers", "🌦"), 81: ("Showers", "🌦"),
    82: ("Violent showers", "⛈"), 85: ("Snow showers", "🌨"),
    86: ("Snow showers", "🌨"), 95: ("Thunderstorm", "⛈"),
    96: ("Thunderstorm, hail", "⛈"), 99: ("Thunderstorm, hail", "⛈"),
}

#: European AQI bands. Colour is carried by an existing palette class, never
#: a flat fill — see nyxus_glass's rules.
AQI_BANDS = [
    (20, "Good"), (40, "Fair"), (60, "Moderate"),
    (80, "Poor"), (100, "Very poor"),
]


def aqi_label(v) -> str:
    try:
        v = float(v)
    except (TypeError, ValueError):
        return "—"
    for hi, name in AQI_BANDS:
        if v <= hi:
            return name
    return "Extremely poor"


def compass(deg) -> str:
    """Wind direction as a person says it, not as a number of degrees."""
    try:
        deg = float(deg)
    except (TypeError, ValueError):
        return ""
    pts = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
           "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
    return pts[int((deg + 11.25) % 360 / 22.5)]


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
.sky-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.sky-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {A_LIT};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
.sky-find {{
    background-color: {rgba_str(VOID, 0.40)};
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 10px;
    color: {WHITE_OFF};
    min-height: 34px;
}}
.sky-find:focus {{ border-color: {ICE_FOCUS}; }}
.sky-desk .primary {{
    background-color: rgba(3, 7, 10, 0.46);
    background-image: none;
    box-shadow: inset 0 0 0 1px rgba(127, 232, 255, 0.55);
    color: {ICE_PEAK}; font-weight: 700;
    border: 1px solid {ICE_HOVER}; border-radius: 12px; padding: 8px 18px;
}}
.sky-desk .primary:hover {{
    /* TRK-3373 — the hover was a full BRIGHT ICE plate ({ICE_HOVER} as a
       fill), the exact vocabulary TRK-3366 retired; hover is the stone's own
       hover rung, the ring brightens, the plate never does. */
    background-image: none;
    background-color: rgba(3, 7, 10, 0.60);
    border-color: {ICE_HOVER};
}}
.sky-desk .ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid rgba(79, 127, 166, 0.45); border-radius: 12px; padding: 8px 16px;
}}
.sky-desk .ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
/* ── DEPTH rule 7 — a pill is an OBJECT, not a text style ──────────────
   Monitor's `.sort-btn` is the ratified shape: the real widget_face at a
   stadium radius, glow=False because it already sits inside a glowing
   pane and this build does not draw two shadows on one object. Before
   TRK-3763 this was `background: transparent` plus a border, which is
   not a pill — it is a rectangle with rounded ends. */
.placechip {{{widget_face(radius="999px", padding="3px 14px", glow=False)}
    color: {rgba_str(GREY_LIGHT, 0.88)};
    font-size: 12px;
    font-weight: 600;
    min-height: 26px;
}}
.placechip:hover {{
    border-color: {ICE_HOVER};
    color: {ICE_HOVER};
}}
.placechip.here {{
    /* WHICH PLACE AM I LOOKING AT — a standing choice, so it takes the
       app's `chosen` rung instead of borrowing the keyboard-focus ring.
       ⚠ The background is LAID ON the widget_face material, never restated
       as a flat fill: restating it is how `.card.selected` silently deleted
       four of the material's own layers (TRK-3372). */
    border-color: {A_LIT};
    color: {ICE_PEAK};
    background-color: {rgba_str(A_CHOSEN, 0.55)};
    box-shadow: inset 0 1px 0 {rgba_str(A_LIT, 0.28)};
}}
/* ── DEPTH rule 0 — do not hand-paint a card, call widget_face ────────
   ⚠ THIS WAS THE FLAT ONE. Until TRK-3763 the facts row was
   `background: rgba(ICE_NAV, 0.22)` with an even 1px border on all four
   sides — a hand-rolled fill, which is rule 0's named defect, wearing an
   outline, which is rule 2's ("a box outlined evenly on four sides reads
   as a table cell"). It is now the same material as every other surface
   in the build, and its look is varied by PARAMETERS, never by a copy of
   the recipe. glow=False: seven of these repeat in a row and seven outer
   glows is a smear, not a bloom (TRK-3371). */
.factcell {{{widget_face(radius="14px", padding="7px 11px", glow=False)}
    min-width: 96px;
}}
.factcell:hover {{ border-color: {ICE_HOVER}; }}
/* ── DEPTH rule 3 — the text ladder, Monitor's rungs to the value ─────
   value bright, units quieter, label dimmest, ONE bright thing per card.
   The label was ICE_HOVER — brighter than some of the values it names,
   which throws the hierarchy away. It is now the dim rung and gets out
   of the way, exactly as Monitor de-escalated its own card titles. */
.fact-title {{
    font-family: "{FONT_MONO}";
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.20em;
    color: {rgba_str(GREY_TERTIARY, 0.62)};
}}
.fact-value {{
    font-family: "{FONT_MONO}";
    font-size: 14px;
    font-weight: 700;
    color: {WHITE_OFF};
}}
.fact-units {{
    font-size: 11px;
    color: {rgba_str(GREY_LIGHT, 0.90)};
}}
/* The section deck. DEPTH rule 1 wants THREE grounds and this app had
   two — window and card, with nothing between them. The deck is the
   middle rung: cards sit on it, it sits on the window. */
.sky-deck {{
    /* ⚠ THE DECK IS NEAR-BLACK, AND THE ACCENT WASH THAT WAS HERE IS GONE.
       It carried `A_PANEL` at 0.55 as a middle ground — the reasoning being
       that tinting what sits BETWEEN window and card describes a LEVEL
       rather than an object, which is a fair argument and is still the wrong
       answer. Measured in the caged render, the deck body came out
       rgb(19, 10, 28): about four times the luminance of the window ground
       beside it and visibly violet, with red and blue up and green pushed
       down. That is a COLOURED WASH USED AS A SURFACE, which is the exact
       thing the owner rejected on 09-07 at window scale — it had simply
       moved down one level and kept going.

       The standing rule, from the same ruling: IF IT IS A SURFACE, IT IS
       NEAR-BLACK. Type, chips, meters and states may carry colour; the thing
       they stand on may not. So the deck keeps the only two things a level
       genuinely needs — a seam that says where it stops, and a lit top lip
       that says which way is up — and gives up the fill.

       Weather's identity did not go anywhere. It is on the wordmark, the
       chosen place chip and `.daycard.today`'s ring, which are objects. */
    background-color: transparent;
    border: 1px solid {rgba_str(ICE_SEAM, 0.28)};
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.10)};
    border-radius: 16px;
    padding: 7px 12px;
}}
.tiny {{ font-size: 11px; color: {GREY_TERTIARY}; }}
/* widget_face, glow=False — a row-repeat, same call as .factcell. */
.daycard {{{widget_face(radius="16px", padding="8px 10px", glow=False)}
    min-width: 84px;
}}
.daycard:hover {{ border-color: {ICE_HOVER}; }}
.daycard.today {{
    border-color: {ICE_HOVER};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}
.dayglyph {{ font-size: 19px; color: {ICE_HOVER}; }}
/* ── DEPTH rule 6 — paired opposites are not the same colour ──────────
   A high and a low are the purest pair in the app and they were both
   drawn in ice: the high in ICE_PEAK, the low in GREY_LIGHT, i.e. the
   same hue at two brightnesses, so you had to read the POSITION to know
   which was which. They are now Monitor's own PAIR_IN / PAIR_OUT rungs,
   14 deg apart, one family, and the eye separates them instantly. */
.dayhi {{
    font-family: "{FONT_MONO}";
    font-size: 16px;
    font-weight: 700;
    color: {PAIR_HIGH};
}}
.daylo {{
    font-family: "{FONT_MONO}";
    font-size: 13px;
    color: {PAIR_LOW};
}}
.sky-status {{
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_weather.py EXTRA_CSS")


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _sky_rect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = max(0.0, min(r, w / 2.0, h / 2.0))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _sky_type(cr, text: str, *, family: str, px: float, weight,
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
# Ice sky card — Weather's one signature object (TRK-943 / TRK-958)
# Elevated body, seam bezel, peak crown, glacier[0] ring around the
# temperature. Opaque card, not a CSS row of numbers and not a veil.
# ══════════════════════════════════════════════════════════════════════

class SkyHero(Gtk.DrawingArea):
    """The now-hero: one ice sky card the temperature lives in — and, since
    TRK-3763, a card you can SEE THE WEATHER IN.

    The scene itself is `nyxus_sky.SkyScene` and is not defined here. What
    IS defined here is the TIMER LAW, because a timer belongs to the widget
    that can see whether anyone is looking at it.

    ══════════════════════════════════════════════════════════════════════
    ⚠ THE TIMER LAW — copied from nyxus_swirl_preview.SwirlChip, which
    wrote it down after nyxus_cosmic_bg was caught breaking it
    ══════════════════════════════════════════════════════════════════════
    `nyxus_cosmic_bg.CosmicSceneArea.__init__` starts a
    `GLib.timeout_add(50, ...)` that repaints 180 Cairo stars 20 times a
    second FOREVER, in every window that has one, focused or not, visible
    or not. It ships DISABLED behind an env var for exactly that reason.
    `shell/Bar.qml` states the principle it broke: idle cost is the point
    of this build.

    So this widget ticks only when ALL of these are true, and the moment
    any one stops being true the source is REMOVED, not slowed:

      · the widget is mapped                     (`get_mapped`)
      · its window is active                     (`is-active`)
      · the weather actually has something moving to draw
      · the owner has not turned the sky off in Settings

    "Its window is active" is the one `SwirlChip` did not need and this
    does: a weather window left open behind a full-screen editor is the
    normal case, and map/unmap alone does not catch it. A covered or
    unfocused Weather costs ZERO — not a cheaper frame, no frame.

    The last clause is why a clear, still, cloudless day also costs zero:
    `SkyScene.is_animate` is false when there is no precipitation, no
    cloud drift and no storm, so a calm sky renders ONE frame and stops.
    """

    #: ⚠ 16, AND THE NUMBER WAS CHOSEN BY MEASUREMENT ON HIS MACHINE.
    #:
    #: Rain is legible far below the usual frame rates because a streak is
    #: its own motion blur — its LENGTH is what reads as speed, not the
    #: refresh — so the only question is what it costs. Measured on the
    #: owner's Alienware, heavy rain, focused, window at 900x760, CPU as a
    #: percentage of one core out of /proc:
    #:
    #:     60 fps   not tried; 24 was already too much
    #:     24 fps   36.5%
    #:     16 fps   13.3%   <- the shipped rate
    #:
    #: ⚠ THE BASELINE IS 0.0%, NOT THE 11.7% AN EARLIER READING GAVE, and
    #: the wrong one is named here rather than quietly dropped because it
    #: is the more instructive number. Weather is a single-instance
    #: `Gio.Application`: launching the old build to measure it, while a
    #: Weather was already alive, HANDED OFF AND EXITED, and the sampler
    #: read a dead pid. 11.7% was a settling window on the wrong process.
    #: The real baseline comes from toggling this app's own sky off and on
    #: in ONE process — 0.0% off, 13.3% on, 0.0% off again — so the whole
    #: 13.3% is the sky and none of it is the app.
    #:
    #: Cairo is only ~1.7 ms of each frame (nyxus_sky's own selftest, run
    #: on that machine); the rest is GTK/GSK recompositing the hero, which
    #: no amount of tuning inside the scene can reduce. The frame RATE is
    #: therefore the only real lever, and this is it.
    #:
    #: The lock screen is the precedent for taking this seriously: the
    #: owner killed its live weather shader outright with *"it's a live
    #: image and it's too much, it lags my system"*, and gate 13uv keeps
    #: it frozen. This is a much smaller surface in a window he chose to
    #: open, but the same complaint is one careless constant away.
    FPS = 16

    def __init__(self) -> None:
        super().__init__()
        self._glyph = "…"
        self._temp = "--°"
        self._place = ""
        self._cond = ""
        self._feels = ""
        self._wind = ""
        self._night = False
        self._hover = False
        self._kbd = False
        # ── the live sky ──
        self._scene = SKY.SkyScene() if SKY else None
        self._accent = None          # (r,g,b) temperature band, rule 4
        self._sky_on = True          # the Settings preference
        self._timer = None
        self._last_t = None
        self._win = None
        self._win_active = True
        # 172, down from the 196 this lane first tried. The sky needs
        # room to read as a sky, but not at the price of pushing THE
        # WEEK off the bottom of a 760px window — the panel budget is
        # in the class docstring of HourBand.
        self.set_content_height(158)
        self.set_hexpand(True)
        self.set_focusable(True)
        self.set_can_focus(True)
        self.add_css_class("sky-hero")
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
        # Visibility gates — this is the whole idle-cost story.
        self.connect("map", self._on_map)
        self.connect("unmap", lambda *_: self._sync_timer())
        self.connect("destroy", lambda *_: self._stop_timer())

    # ── the sky's inputs ─────────────────────────────────────────────
    def set_sky(self, state, accent=None) -> None:
        """Hand the scene a new reading. Called once per fetch, not per frame."""
        if self._scene is not None and state is not None:
            self._scene.set_state(state)
        self._accent = accent
        self._sync_timer()
        self.queue_draw()

    def set_sky_enabled(self, on: bool) -> None:
        self._sky_on = bool(on)
        self._sync_timer()
        self.queue_draw()

    # ── the timer law ────────────────────────────────────────────────
    def _on_map(self, *_a) -> None:
        # The window only exists once we are mapped, so this is where the
        # active-state hook can be attached.
        if self._win is None:
            root = self.get_root()
            if isinstance(root, Gtk.Window):
                self._win = root
                root.connect("notify::is-active", self._on_active)
                self._win_active = root.is_active()
        self._sync_timer()

    def _on_active(self, win, _p) -> None:
        self._win_active = win.is_active()
        self._sync_timer()

    def _should_play(self) -> bool:
        if self._scene is None or not self._sky_on:
            return False
        if not self.get_mapped():
            return False
        if not self._win_active:
            return False                  # covered or unfocused: no frame
        return self._scene.is_animate

    def _sync_timer(self) -> None:
        if self._should_play():
            if self._timer is None:
                self._last_t = time.monotonic()
                self._timer = GLib.timeout_add(1000 // self.FPS, self._on_tick)
        else:
            self._stop_timer()

    def _stop_timer(self) -> None:
        if self._timer is not None:
            GLib.source_remove(self._timer)
            self._timer = None
            self._last_t = None

    def _on_tick(self) -> bool:
        # Belt and braces: if we are somehow ticking while nobody is
        # looking, die rather than trust the gates above.
        if not self._should_play():
            self._timer = None
            return GLib.SOURCE_REMOVE
        now = time.monotonic()
        dt = now - (self._last_t or now)
        self._last_t = now
        self._scene.advance(dt)
        self.queue_draw()
        return GLib.SOURCE_CONTINUE

    def set_reading(self, *, glyph: str, temp: str, place: str, cond: str,
                    feels: str, wind: str, night: bool) -> None:
        self._glyph = glyph or "•"
        self._temp = temp or "--°"
        self._place = place or ""
        self._cond = cond or ""
        self._feels = feels or ""
        self._wind = wind or ""
        self._night = bool(night)
        bits = [self._temp, self._place, self._cond, self._feels, self._wind]
        spoken = " · ".join(x for x in bits if x) or "Weather"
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
        card_r = 18.0
        body = VOID if self._night else ICE_ELEVATED
        if self._kbd:
            edge, ea, lw = ICE_FOCUS, 1.0, 1.8
        elif self._hover:
            edge, ea, lw = ICE_HOVER, 0.95, 1.4
        else:
            edge, ea, lw = ICE_SEAM, 0.90, 1.2

        _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_source_rgba(*_ice_rgba(body, 1.0))
        cr.fill()
        # TRK-3373 — the widgets' two layers over the opaque floor, in cairo:
        # panelMid paint rgba(3,7,9,.34), then the swellGround ramp
        # .84/.89/.93 — the same values widget_face() emits, so this card
        # composites to the same colours as every slab beside it.
        _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_source_rgba(3 / 255.0, 7 / 255.0, 9 / 255.0, 0.34)
        cr.fill()
        ramp = cairo.LinearGradient(0, pad, 0, height - pad)
        ramp.add_color_stop_rgba(0.0, 2 / 255.0, 4 / 255.0, 5 / 255.0, 0.84)
        ramp.add_color_stop_rgba(0.5, 1 / 255.0, 3 / 255.0, 4 / 255.0, 0.89)
        ramp.add_color_stop_rgba(1.0, 1 / 255.0, 2 / 255.0, 4 / 255.0, 0.93)
        _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_source(ramp)
        cr.fill()
        # ══════════════════════════════════════════════════════════════
        # THE WEATHER ITSELF — over the material, under the readings
        # ══════════════════════════════════════════════════════════════
        # Order is the whole argument. The glass floor above is the card's
        # three-ground identity and must survive (DEPTH rule 1), so the
        # sky is composited ON it rather than instead of it, and it is
        # CLIPPED to the card so nothing leaks past the radius. The text
        # then goes on top of the sky, so a downpour never costs you the
        # temperature — which is the "measure BENEATH the mask" rule
        # applied while building rather than after being caught.
        if self._scene is not None and self._sky_on:
            cr.save()
            _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
            cr.clip()
            cr.translate(pad, pad)
            self._scene.paint(cr, width - 2 * pad, height - 2 * pad)
            cr.restore()

        if self._hover and not self._kbd:
            _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
            cr.set_source_rgba(*_ice_rgba(ICE_HOVER, 0.10))
            cr.fill()

        _sky_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_line_width(lw)
        cr.set_source_rgba(*_ice_rgba(edge, ea))
        cr.stroke()

        # Peak crown — top edge only, never a fill.
        cr.move_to(pad + card_r, pad + 1.0)
        cr.line_to(width - pad - card_r, pad + 1.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.50 if not self._night else 0.32))
        cr.stroke()

        temp_lo = _sky_type(cr, self._temp, family=FONT_MONO, px=56,
                            weight=Pango.Weight.BOLD)
        tw, th = temp_lo.get_pixel_size()
        ring_px, ring_py = 22.0, 14.0
        rw = tw + 2 * ring_px
        rh = th + 2 * ring_py
        rr = rh / 2.0

        glyph_lo = _sky_type(cr, self._glyph, family="sans-serif", px=40,
                             weight=Pango.Weight.NORMAL)
        gw, gh = glyph_lo.get_pixel_size()

        inner_l = pad + 22.0
        gx = inner_l
        rx = gx + gw + 14.0
        ry = (height - rh) / 2.0
        gy = ry + (rh - gh) / 2.0

        # ══════════════════════════════════════════════════════════════
        # DEPTH rule 4 — THE RING AND THE NUMERAL CARRY THE TEMPERATURE
        # ══════════════════════════════════════════════════════════════
        # This is the change the owner responded to in Monitor: *"CPU at
        # 11% and DISK at 85% are drawn in exactly the same colour"*. The
        # weather version of that defect was worse, because temperature
        # IS the subject: this app drew 87 F in July and -4 F in January
        # in the identical glacier, so its one headline number said
        # nothing until you read it.
        #
        # It is the ring and the numeral — objects with their own ground —
        # and NOT the card background, because the background version was
        # built first and measured brown. The arithmetic is in
        # `nyxus_sky._paint_air`'s docstring; the short form is that magma
        # over a near-black ground is mud at every alpha, and rule 8
        # predicts it.
        band = _ice_rgba(self._accent or ICE_FOCUS, 1.0)[:3]
        _sky_rect(cr, rx, ry, rw, rh, rr)
        cr.set_source_rgba(*band, 0.18)
        cr.fill()
        # The pill's own lit top edge (rule 2, Monitor's `ice_lens` at
        # ICE_PEAK 0.30) — top only, because light comes from above and a
        # four-sided outline reads as a table cell.
        cr.save()
        _sky_rect(cr, rx, ry, rw, rh, rr)
        cr.clip()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.30))
        cr.move_to(rx + rr * 0.6, ry + 0.75)
        cr.line_to(rx + rw - rr * 0.6, ry + 0.75)
        cr.stroke()
        cr.restore()
        _sky_rect(cr, rx, ry, rw, rh, rr)
        cr.set_line_width(2.0 if self._kbd else 1.6)
        cr.set_source_rgba(*band, 0.95)
        cr.stroke()

        cr.set_source_rgba(*band, 1.0)
        cr.move_to(gx, gy)
        PangoCairo.show_layout(cr, glyph_lo)

        cr.set_source_rgba(*band, 1.0)
        cr.move_to(rx + ring_px, ry + ring_py)
        PangoCairo.show_layout(cr, temp_lo)

        text_x = rx + rw + 22.0
        text_w = max(40.0, width - text_x - 22.0)
        place_lo = _sky_type(cr, self._place, family=FONT_UI, px=18,
                             weight=Pango.Weight.BOLD, width_px=text_w)
        cond_lo = _sky_type(cr, self._cond, family=FONT_UI, px=15,
                            weight=Pango.Weight.SEMIBOLD, width_px=text_w)
        feels_lo = _sky_type(cr, self._feels, family=FONT_UI, px=12,
                             weight=Pango.Weight.NORMAL, width_px=text_w)
        wind_lo = _sky_type(cr, self._wind, family=FONT_UI, px=12,
                            weight=Pango.Weight.NORMAL, width_px=text_w)
        _, ph = place_lo.get_pixel_size()
        _, ch = cond_lo.get_pixel_size()
        _, fh = feels_lo.get_pixel_size()
        _, wh = wind_lo.get_pixel_size()
        block_h = ph + 4 + ch + 8 + fh + 3 + wh
        ty = (height - block_h) / 2.0
        cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 1.0))
        cr.move_to(text_x, ty)
        PangoCairo.show_layout(cr, place_lo)
        cr.set_source_rgba(*_ice_rgba(ICE_HOVER, 1.0))
        cr.move_to(text_x, ty + ph + 4)
        PangoCairo.show_layout(cr, cond_lo)
        cr.set_source_rgba(*_ice_rgba(GREY_TERTIARY, 1.0))
        cr.move_to(text_x, ty + ph + 4 + ch + 8)
        PangoCairo.show_layout(cr, feels_lo)
        cr.move_to(text_x, ty + ph + 4 + ch + 8 + fh + 3)
        PangoCairo.show_layout(cr, wind_lo)


# ══════════════════════════════════════════════════════════════════════
# THE 24-HOUR BAND — the app's chart, in the build's ONE chart language
# ══════════════════════════════════════════════════════════════════════
class HourBand(Gtk.DrawingArea):
    """Twenty-four hours of temperature and rain chance, as one instrument.

    ⚠ WHAT THIS REPLACED, AND WHY IT IS SHORTER RATHER THAN TALLER. The
    app drew 24 separate `.hourcard` boxes in a HORIZONTALLY SCROLLING
    strip: about 110 px tall, five hours visible at a time, and the other
    nineteen behind a scrollbar. You could not see the shape of the day
    at all — which is the one thing an hourly forecast is for. This is
    ~92 px, shows all 24 hours at once, and needs no scrollbar, so the
    app gained information and LOST height. That matters: the owner
    reports Calculator and Calendar "open way to big", and the mechanism
    is GTK sizing a window to the natural height of its children
    (`nyxus_files.DISCOVERED_CAP` has the full story). Depth here had to
    be bought with density, not with pixels.

    ⚠ IT DOES NOT INVENT A CHART STYLE. `nyxus_cells` is this build's one
    segmented-cell instrument, defined by the lane that owns it, and the
    temperature field goes through `cell_field` with a `band_of` that is
    Weather's own temperature ladder. A second chart vocabulary is the
    same defect as a second glass recipe (TRK-3275/TRK-3371).
    """

    def __init__(self) -> None:
        super().__init__()
        self._temps = []          # display units, for the labels
        self._temps_c = []        # Celsius, for the bands — never mixed
        self._pop = []
        self._hours = []
        self._unit = "°"
        self.set_content_height(84)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)

    def set_hours(self, hours, temps, temps_c, pop, unit) -> None:
        self._hours = list(hours or [])
        self._temps = list(temps or [])
        self._temps_c = list(temps_c or [])
        self._pop = list(pop or [])
        self._unit = unit or "°"
        n = len(self._temps)
        if n:
            lo, hi = min(self._temps), max(self._temps)
            self.set_tooltip_text(
                f"Next {n} hours · {round(lo)}{unit} to {round(hi)}{unit}"
                + (f" · rain chance peaks at {max(self._pop)}%"
                   if self._pop else ""))
        self.queue_draw()

    def _draw(self, _a, cr, width: int, height: int) -> None:
        if width <= 8 or height <= 8 or not self._temps:
            return
        left, right, top = 6.0, 6.0, 16.0
        w = width - left - right
        # The rain-chance track sits under the temperature field, so the
        # two readings share an x axis and you can see that the cold hour
        # and the wet hour are the same hour.
        field_h = height - top - 26.0
        pop_y = top + field_h + 6.0

        # ── DEPTH rule 5 / Monitor's `graph_well` — the recess ──
        # A graph on a flat ground is the flattest thing on a screen. The
        # well is the inverse of a card: darkest at its own top lip, with
        # a catch-light at the FOOT, because a recess is lit from below by
        # whatever got past its lip. That is a third ground for the eye.
        _sky_rect(cr, left - 3, top - 3, w + 6, field_h + 6, 10.0)
        cr.set_source_rgba(*_ice_rgba(VOID, 0.55))
        cr.fill()
        lip = cairo.LinearGradient(0, top - 3, 0, top + field_h * 0.4)
        lip.add_color_stop_rgba(0.0, *_ice_rgba(VOID, 1.0)[:3], 0.45)
        lip.add_color_stop_rgba(1.0, *_ice_rgba(VOID, 1.0)[:3], 0.0)
        _sky_rect(cr, left - 3, top - 3, w + 6, field_h + 6, 10.0)
        cr.set_source(lip)
        cr.fill()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.10))
        cr.move_to(left + 4, top + field_h + 2.5)
        cr.line_to(left + w - 4, top + field_h + 2.5)
        cr.stroke()

        # ── the temperature field ──
        # ⚠ THE FIELD IS DRAWN FROM A FLOOR, NOT FROM ZERO. `cell_field`
        # scales its columns against `max_val` from zero, and a day
        # running 18-24 C drawn from 0 is six identical full columns —
        # the chart would be flat exactly when the day is interesting.
        # The values handed over are therefore the RISE ABOVE the day's
        # own minimum, and the labels below still say the real numbers.
        lo = min(self._temps)
        hi = max(self._temps)
        span = max(1.0, hi - lo)
        rise = [(t - lo) + span * 0.16 for t in self._temps]
        if cell_field is not None:
            cs = self._temps_c or self._temps
            # `cell_field` hands `band_of` the VALUE, not the index, so the
            # mapping is precomputed here. Equal rise values come from
            # equal temperatures and therefore always want the same band,
            # which is what makes a plain dict correct rather than merely
            # convenient — and it is a dict lookup per column instead of a
            # list scan, so the closed-set cost promise still holds.
            band_by_value = {}
            for i, v in enumerate(rise):
                if v not in band_by_value:
                    band_by_value[v] = _ice_rgba(
                        _band_hex(cs[i] if i < len(cs) else None), 1.0)[:3]

            def band_of(v):
                # Called once per COLUMN. Closed set of four, so the paint
                # cost is bounded — see nyxus_cells' own header.
                return band_by_value.get(v, _ice_rgba(BAND_COOL, 1.0)[:3])

            # `deep_of` keeps a cell's foot in its own family instead of
            # fading to whatever is behind the card — Monitor passes it at
            # every call site and this follows that.
            def deep_of(rgbv):
                for hexv, deep in BAND_DEEP.items():
                    if _ice_rgba(hexv, 1.0)[:3] == rgbv:
                        return _ice_rgba(deep, 1.0)[:3]
                return None

            try:
                cell_field(cr, left, top, w, field_h, rise, band_of,
                           max_val=span * 1.16, deep_of=deep_of)
            except TypeError:
                # The shared instrument is another lane's file and is
                # still moving; an older signature must not take the app
                # down with it.
                cell_field(cr, left, top, w, field_h, rise, band_of,
                           max_val=span * 1.16)

        # ── rain chance, under the same x axis ──
        step = w / max(1, len(self._temps))
        if self._pop:
            for i, p in enumerate(self._pop[:len(self._temps)]):
                if p is None or p <= 0:
                    continue
                bh = 5.0 * (float(p) / 100.0)
                cr.rectangle(left + i * step, pop_y + 5.0 - bh,
                             max(1.0, step - 1.4), bh)
            cr.set_source_rgba(*_ice_rgba(ICE_FOCUS, 0.80))
            cr.fill()

        # ── the ladder: hour labels dim, endpoints as values ──
        for i in range(0, len(self._hours), 6):
            lay = _sky_type(cr, self._hours[i], family=FONT_MONO, px=9,
                            weight=Pango.Weight.NORMAL)
            cr.set_source_rgba(*_ice_rgba(GREY_TERTIARY, 0.62))
            cr.move_to(left + i * step, height - 12.0)
            PangoCairo.show_layout(cr, lay)
        # The window's high and low, each in its own pair colour (rule 6),
        # placed at the height they actually describe: the high beside the
        # top of the field, the low beside its floor. That is the second
        # job the pair colours do — the colour says which is which, the
        # POSITION says where it sits, and the two agree.
        for val, col, y in ((hi, PAIR_HIGH, top - 13.0),
                            (lo, PAIR_LOW, top + field_h - 12.0)):
            lay = _sky_type(cr, f"{round(val)}{self._unit}", family=FONT_MONO,
                            px=10, weight=Pango.Weight.BOLD)
            tw, _ = lay.get_pixel_size()
            cr.set_source_rgba(*_ice_rgba(col, 0.95))
            cr.move_to(width - right - tw, y)
            PangoCairo.show_layout(cr, lay)


class RangeBar(Gtk.DrawingArea):
    """One day's high-to-low span, positioned inside the whole week's span.

    DEPTH rule 6 in its plainest form: the two ends of the bar are the two
    pair colours, so which end is the high is legible without reading a
    number or an arrow glyph. The track behind it is the week's full
    range, which is what makes the position mean something — a short bar
    high up and a short bar low down are different days, and seven bare
    number pairs cannot show that.
    """

    def __init__(self, lo, hi, wk_lo, wk_hi) -> None:
        super().__init__()
        self._lo, self._hi = lo, hi
        self._wlo, self._whi = wk_lo, wk_hi
        self.set_content_height(8)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)

    def _draw(self, _a, cr, width: int, height: int) -> None:
        if width <= 6 or self._lo is None or self._hi is None:
            return
        span = max(0.1, float(self._whi) - float(self._wlo))
        f0 = (float(self._lo) - self._wlo) / span
        f1 = (float(self._hi) - self._wlo) / span
        y = height / 2.0
        # The groove: the week's whole range, recessed.
        cr.set_line_width(4.0)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_source_rgba(*_ice_rgba(VOID, 0.75))
        cr.move_to(3, y); cr.line_to(width - 3, y)
        cr.stroke()
        # This day, low end cold, high end warm.
        x0 = 3 + (width - 6) * f0
        x1 = 3 + (width - 6) * f1
        g = cairo.LinearGradient(x0, 0, max(x1, x0 + 1.0), 0)
        g.add_color_stop_rgba(0.0, *_ice_rgba(PAIR_LOW, 0.95))
        g.add_color_stop_rgba(1.0, *_ice_rgba(PAIR_HIGH, 0.95))
        cr.set_source(g)
        cr.move_to(x0, y); cr.line_to(max(x1, x0 + 1.0), y)
        cr.stroke()


# ══════════════════════════════════════════════════════════════════════
# THE DAY ARC — sunrise, sunset, and where the sun actually is right now
# ══════════════════════════════════════════════════════════════════════
class DayArc(Gtk.DrawingArea):
    """Daylight as a shape rather than as two timestamps.

    The app already fetched `sunrise` and `sunset` and printed them as
    text in two of seven identical cells, which is the least a forecast
    can do with them. The same two numbers plus the clock answer the
    questions people actually have — how much daylight is left, and how
    far through the day we are — and answer them at a glance.

    Every quantity is real: the arc's ends are today's sunrise and sunset,
    the marker is now, and the filled portion is elapsed daylight.
    """

    def __init__(self) -> None:
        super().__init__()
        self._rise = self._set = None
        self._frac = 0.0
        self._is_day = True
        self._left = ""
        self.set_content_height(52)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)

    def set_day(self, rise, sset, frac, is_day, left_text) -> None:
        self._rise, self._set = rise, sset
        self._frac = max(0.0, min(1.0, frac))
        self._is_day = bool(is_day)
        self._left = left_text or ""
        self.set_tooltip_text(
            f"Sunrise {rise} · sunset {sset}"
            + (f" · {left_text}" if left_text else ""))
        self.queue_draw()

    def _draw(self, _a, cr, width: int, height: int) -> None:
        if width <= 20 or height <= 20 or not self._rise:
            return
        pad = 26.0
        base = height - 20.0
        span = width - 2 * pad
        rise_h = height - 40.0

        def arc_y(f):
            return base - rise_h * math.sin(math.pi * max(0.0, min(1.0, f)))

        # the horizon
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.34))
        cr.move_to(pad - 12, base + 0.5)
        cr.line_to(width - pad + 12, base + 0.5)
        cr.stroke()

        # the whole arc, dim — the day that is not yet spent
        cr.set_line_width(1.6)
        cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.55))
        cr.move_to(pad, arc_y(0.0))
        for k in range(1, 61):
            f = k / 60.0
            cr.line_to(pad + span * f, arc_y(f))
        cr.stroke()

        # the arc SO FAR, bright — DEPTH rule 3's one bright thing
        if self._is_day and self._frac > 0.0:
            cr.set_line_width(2.2)
            cr.set_source_rgba(*_ice_rgba(BAND_WARM, 0.92))
            cr.move_to(pad, arc_y(0.0))
            for k in range(1, 61):
                f = k / 60.0
                if f > self._frac:
                    break
                cr.line_to(pad + span * f, arc_y(f))
            cr.stroke()

        # where the sun is now
        if self._is_day:
            cx, cy = pad + span * self._frac, arc_y(self._frac)
            glow = cairo.RadialGradient(cx, cy, 0, cx, cy, 16.0)
            glow.add_color_stop_rgba(0.0, *_ice_rgba(BAND_WARM, 0.55))
            glow.add_color_stop_rgba(1.0, *_ice_rgba(BAND_WARM, 0.0))
            cr.set_source(glow)
            cr.rectangle(cx - 16, cy - 16, 32, 32)
            cr.fill()
            cr.arc(cx, cy, 4.0, 0, math.tau)
            cr.set_source_rgba(*_ice_rgba(ICE_PEAK, 0.95))
            cr.fill()

        for txt, x, al in ((self._rise, pad, 0), (self._set, width - pad, 1)):
            lay = _sky_type(cr, txt, family=FONT_MONO, px=10,
                            weight=Pango.Weight.NORMAL)
            tw, _ = lay.get_pixel_size()
            cr.set_source_rgba(*_ice_rgba(GREY_TERTIARY, 0.72))
            cr.move_to(x - (tw if al else 0), base + 4.0)
            PangoCairo.show_layout(cr, lay)
        if self._left:
            lay = _sky_type(cr, self._left, family=FONT_UI, px=11,
                            weight=Pango.Weight.SEMIBOLD)
            tw, _ = lay.get_pixel_size()
            cr.set_source_rgba(*_ice_rgba(GREY_LIGHT, 0.90))
            cr.move_to((width - tw) / 2.0, 2.0)
            PangoCairo.show_layout(cr, lay)


def _get(url: str, timeout: int = 8):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def load_conf() -> dict:
    try:
        return json.loads(CONF.read_text(encoding="utf-8"))
    except Exception:
        return {}


def save_conf(d: dict) -> None:
    try:
        CONF.parent.mkdir(parents=True, exist_ok=True)
        CONF.write_text(json.dumps(d, indent=2) + "\n", encoding="utf-8")
    except OSError:
        pass


class Weather(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Nyxus Weather")
        # ⚠ 900 -> 1020 IS ARITHMETIC, NOT TASTE. RIGHT NOW is a plain
        # horizontal box inside a scroller whose horizontal policy is
        # NEVER, so its minimum width IS the window's minimum width. With
        # WIND and GUST the row can hold nine `.factcell`s:
        #   9 x 96 (min-width) + 8 x 8 (spacing) + 2 x 12 (deck padding)
        #   + 2 x 22 (deck margin) = 996 px.
        # A default of 900 would have been silently enlarged to ~996 by
        # GTK on the first fetch — the window jumping size the moment data
        # arrives. 1020 is that minimum plus a hair, and it is well inside
        # the 1366x768 budget scripts/verify-window-size.sh enforces.
        self.set_default_size(1020, 740)
        self.conf = load_conf()
        # Places live in the same file. A list that starts empty is seeded
        # from the single location older versions saved, so upgrading does
        # not lose the city somebody already set.
        self.places = self.conf.get("places") or []
        if not self.places and self.conf.get("lat") is not None:
            self.places = [{"lat": self.conf["lat"], "lon": self.conf["lon"],
                            "name": self.conf.get("name", ""),
                            "admin": self.conf.get("admin", "")}]
        self.units = self.conf.get("units", "metric")

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("sky-desk")
        # ⚠ THE ROOT BOX IS THE WINDOW'S CHILD DIRECTLY. It was wrapped in a
        # drawn-ground overlay for one commit; see the ruling recorded at the
        # top of this file. The sky hero is this app's picture; the ground
        # under the decks is the shared flat material and stays that way.
        self.set_child(root)
        root.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(12)
        brand.set_margin_start(22)
        brand.set_margin_end(22)
        brand.set_margin_bottom(4)
        kicker = Gtk.Label(label="WEATHER", xalign=0)
        kicker.add_css_class("sky-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("sky-wordmark")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        head = Gtk.Box(spacing=8)
        head.set_margin_top(8); head.set_margin_start(22)
        head.set_margin_end(22); head.set_margin_bottom(6)
        self.search = Gtk.Entry(placeholder_text="City — e.g. Boston, or Kyoto")
        self.search.add_css_class("sky-find")
        self.search.set_hexpand(True)
        self.search.connect("activate", self._lookup)
        go = Gtk.Button(label="Search"); go.add_css_class("primary")
        go.connect("clicked", self._lookup)
        self.unit_btn = Gtk.Button(label="°F" if self.units == "metric" else "°C")
        self.unit_btn.add_css_class("ghost")
        self.unit_btn.set_tooltip_text("Switch between °C/km·h and °F/mph")
        self.unit_btn.connect("clicked", self._toggle_units)
        rf = Gtk.Button(label="Refresh"); rf.add_css_class("ghost")
        rf.set_tooltip_text("Fetch again now (F5)")
        rf.connect("clicked", lambda *_: self._fetch())
        head.append(self.search); head.append(go)
        head.append(self.unit_btn); head.append(rf)
        root.append(head)

        # saved places
        self.placebar = Gtk.Box(spacing=6)
        self.placebar.add_css_class("sky-places")
        self.placebar.set_margin_start(22); self.placebar.set_margin_end(22)
        self.placebar.set_margin_bottom(4)
        root.append(self.placebar)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)
        scroll.set_child(body)
        root.append(scroll)

        self.hero = SkyHero()
        self.hero.set_margin_start(22)
        self.hero.set_margin_end(22)
        self.hero.set_margin_top(2)
        self.hero.set_margin_bottom(6)
        body.append(self.hero)

        # ── DEPTH rule 1 — the middle ground this app did not have ──────
        # Cards used to sit straight on the window: two grounds, and the
        # doc asks for three. Each section is now a DECK at the `surface`
        # rung, cards sit on the deck, the deck sits on the void window.
        # Depth is the sequence, and two steps is the minimum that reads.
        self.facts = Gtk.Box(spacing=8)
        body.append(self._deck(self.facts, "RIGHT NOW"))

        self.hourband = HourBand()
        body.append(self._deck(self.hourband, "NEXT 24 HOURS"))

        self.dayarc = DayArc()
        body.append(self._deck(self.dayarc, "DAYLIGHT"))

        self.days = Gtk.Box(spacing=8, homogeneous=True)
        body.append(self._deck(self.days, "THE WEEK"))

        self.status = Gtk.Label(xalign=0); self.status.add_css_class("sky-status")
        self.status.set_margin_start(22); self.status.set_margin_top(6)
        self.status.set_margin_bottom(8)
        body.append(self.status)

        self._rebuild_places()
        self._show_cache()
        if self.conf.get("lat") is not None:
            self._fetch()
        else:
            self.status.set_text("Search for a city to begin.")

    def _section(self, text) -> Gtk.Label:
        l = Gtk.Label(label=text, xalign=0)
        l.add_css_class("sky-kicker")
        l.set_margin_start(22); l.set_margin_top(12); l.set_margin_bottom(4)
        return l

    def _deck(self, child, title: str) -> Gtk.Box:
        """One section: a `surface` deck, its name on the dim rung, and the
        content on top. This is the middle ground of DEPTH rule 1 and the
        reason a card in this app now reads as raised rather than as a
        rectangle drawn on the window."""
        deck = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        deck.add_css_class("sky-deck")
        deck.set_margin_start(22)
        deck.set_margin_end(22)
        deck.set_margin_bottom(6)
        lab = Gtk.Label(label=title, xalign=0)
        lab.add_css_class("fact-title")
        deck.append(lab)
        deck.append(child)
        return deck

    # ── saved places ─────────────────────────────────────────────────
    def _rebuild_places(self):
        while (c := self.placebar.get_first_child()):
            self.placebar.remove(c)
        cur = (self.conf.get("name"), self.conf.get("lat"))
        for p in self.places[:8]:
            here = (p.get("name"), p.get("lat")) == cur
            b = Gtk.Button(label=p.get("name") or "—")
            b.add_css_class("placechip")
            if here:
                b.add_css_class("here")
            else:
                b.add_css_class("ghost")
            b.set_tooltip_text(
                f"{p.get('name','')}, {p.get('admin','')} — "
                "middle-click or right-click to forget")
            b.connect("clicked", self._switch_place, p)

            # Right-click removes. A saved place you cannot remove is a
            # saved place that becomes clutter within a week.
            g = Gtk.GestureClick(button=3)
            g.connect("pressed", lambda *a, pp=p: self._forget_place(pp))
            b.add_controller(g)
            self.placebar.append(b)

    def _switch_place(self, _b, p):
        self.conf.update({"lat": p["lat"], "lon": p["lon"],
                          "name": p.get("name", ""),
                          "admin": p.get("admin", "")})
        self._persist()
        self._rebuild_places()
        self._fetch()

    def _forget_place(self, p):
        self.places = [q for q in self.places
                       if not (q.get("lat") == p.get("lat")
                               and q.get("lon") == p.get("lon"))]
        self._persist()
        self._rebuild_places()

    def _remember_place(self, p):
        if not any(q.get("lat") == p["lat"] and q.get("lon") == p["lon"]
                   for q in self.places):
            self.places.insert(0, p)
            del self.places[8:]

    def _persist(self):
        d = dict(self.conf)
        d["places"] = self.places
        d["units"] = self.units
        self.conf = d
        save_conf(d)

    def _toggle_units(self, *_):
        self.units = "imperial" if self.units == "metric" else "metric"
        self.unit_btn.set_label("°F" if self.units == "metric" else "°C")
        self._persist()
        self._fetch()

    # ── network, always off the UI thread ────────────────────────────
    def _lookup(self, *_):
        q = self.search.get_text().strip()
        if not q:
            return
        self.status.set_text(f"Looking up {q}…")
        threading.Thread(target=self._lookup_worker, args=(q,), daemon=True).start()

    def _lookup_worker(self, q):
        try:
            url = ("https://geocoding-api.open-meteo.com/v1/search?name="
                   + urllib.parse.quote(q) + "&count=1&language=en&format=json")
            res = _get(url).get("results") or []
            if not res:
                GLib.idle_add(self.status.set_text, f"No place called “{q}”.")
                return
            r = res[0]
            place = {"lat": r["latitude"], "lon": r["longitude"],
                     "name": r["name"],
                     "admin": r.get("admin1") or r.get("country") or ""}
            self.conf.update(place)
            self._remember_place(place)
            self._persist()
            GLib.idle_add(self._rebuild_places)
            GLib.idle_add(self._fetch)
        except Exception as e:
            GLib.idle_add(self.status.set_text, f"Lookup failed: {e}")

    def _fetch(self):
        if self.conf.get("lat") is None:
            return
        self.status.set_text("Updating…")
        threading.Thread(target=self._fetch_worker, daemon=True).start()

    def _fetch_worker(self):
        imperial = self.units == "imperial"
        try:
            # ⚠ EVERY FIELD ADDED HERE IS ON THE SAME REQUEST, THE SAME
            # FREE KEYLESS ENDPOINT, AND COSTS NOTHING EXTRA. No second
            # stack, no second account, no new dependency — this is one
            # `current=` list getting longer. Verified against the live
            # API before it was written (`render-scratch/probe-om.py`).
            #
            # What each new field is FOR, because a field with no consumer
            # is just a bigger response:
            #   cloud_cover     the cloud deck's opacity, and how many
            #                   stars are visible at night
            #   visibility      the fog banks — fog is a distance you can
            #                   see, not a word
            #   rain / showers  rain intensity, separately from the code,
            #   snowfall        and snow intensity, so the picture is the
            #                   RATE rather than a lookup on a label
            #   wind_gusts_10m  the snow's sway amplitude
            #   dew_point_2m    "muggy" as a number, which humidity alone
            #                   is not
            #   uv_index        the CURRENT uv, not just today's maximum
            # Hourly `cloud_cover` and `is_day` ride along for the band.
            url = ("https://api.open-meteo.com/v1/forecast"
                   f"?latitude={self.conf['lat']}&longitude={self.conf['lon']}"
                   "&current=temperature_2m,apparent_temperature,weather_code,"
                   "wind_speed_10m,wind_direction_10m,wind_gusts_10m,"
                   "relative_humidity_2m,dew_point_2m,precipitation,rain,"
                   "showers,snowfall,cloud_cover,visibility,pressure_msl,"
                   "uv_index,is_day"
                   "&hourly=temperature_2m,weather_code,"
                   "precipitation_probability,cloud_cover,is_day"
                   "&daily=weather_code,temperature_2m_max,temperature_2m_min,"
                   "sunrise,sunset,uv_index_max,precipitation_sum,"
                   "precipitation_probability_max,wind_speed_10m_max,"
                   "daylight_duration"
                   "&timezone=auto&forecast_days=7&forecast_hours=24")
            if imperial:
                url += "&temperature_unit=fahrenheit&wind_speed_unit=mph"
            data = _get(url)

            # Air quality is a second endpoint. It is allowed to fail on its
            # own — a missing AQI must never cost you the forecast.
            air = None
            try:
                aurl = ("https://air-quality-api.open-meteo.com/v1/air-quality"
                        f"?latitude={self.conf['lat']}&longitude={self.conf['lon']}"
                        "&current=european_aqi,pm2_5,pm10&timezone=auto")
                air = _get(aurl, timeout=6)
            except Exception as e:
                print(f"nyxus-weather: air quality unavailable: {e}",
                      file=sys.stderr)

            try:
                CACHE.parent.mkdir(parents=True, exist_ok=True)
                CACHE.write_text(json.dumps(
                    {"at": datetime.now().isoformat(timespec="minutes"),
                     "conf": self.conf, "data": data, "air": air}),
                    encoding="utf-8")
            except OSError:
                pass
            GLib.idle_add(self._render, data, None, air)
        except Exception as e:
            # Offline is not an error state worth a blank window — say when the
            # cached reading is from and leave it on screen.
            GLib.idle_add(self.status.set_text,
                          f"Offline — showing the last reading ({e})")

    def _show_cache(self):
        try:
            c = json.loads(CACHE.read_text(encoding="utf-8"))
            self.conf.update(c.get("conf") or {})
            self._render(c["data"], c.get("at"), c.get("air"))
        except Exception:
            pass

    # ── rendering ────────────────────────────────────────────────────
    def _fact(self, title, value, sub=""):
        """One fact, on the text ladder: label dimmest, value bright, its
        qualifier on the middle rung. DEPTH rule 3 — one bright thing."""
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        box.add_css_class("factcell")
        t = Gtk.Label(label=title, xalign=0)
        t.add_css_class("fact-title")
        v = Gtk.Label(label=value, xalign=0)
        v.add_css_class("fact-value")
        box.append(t); box.append(v)
        if sub:
            s = Gtk.Label(label=sub, xalign=0)
            s.add_css_class("fact-units")
            box.append(s)
        return box

    def _render(self, data, cached_at, air=None):
        cur = dict(data.get("current", {}))
        # ══════════════════════════════════════════════════════════════
        # THE TEST PATH (TRK-3766)
        # ══════════════════════════════════════════════════════════════
        # ⚠ IT FORCES THE DATA, NOT THE RENDER. Proving that rain draws
        # when it is raining requires it to be raining, and it was 67 F
        # and clear on the owner's machine the day this was built. The
        # honest way to photograph snow in September is to hand the app a
        # snowy READING and let the entire real render path run on it —
        # the same `_render`, the same `from_open_meteo`, the same scene.
        # A flag that reached into the scene and switched the picture on
        # would prove only that the picture exists, which is the thing
        # actually in doubt.
        #
        #   NYXUS_WEATHER_TEST='{"weather_code":75,"snowfall":3.0}'
        #
        # is merged over the live `current` block and nothing else in the
        # app is told. Absent or unparseable, it does nothing at all.
        _forced = os.environ.get("NYXUS_WEATHER_TEST")
        if _forced:
            try:
                cur.update(json.loads(_forced))
                print(f"nyxus-weather: TEST reading merged: {_forced}",
                      file=sys.stderr)
            except Exception as e:
                print(f"nyxus-weather: NYXUS_WEATHER_TEST ignored ({e})",
                      file=sys.stderr)
        code = int(cur.get("weather_code", 0))
        label, glyph = WMO.get(code, ("—", "•"))
        units = data.get("current_units", {})
        unit = units.get("temperature_2m", "°C")
        # Open-Meteo spells miles per hour "mp/h", which is not a unit
        # anybody writes. It was being printed raw — visible in the
        # before/after captures as "8.9 mp/h".
        wunit = units.get("wind_speed_10m", "km/h")
        wunit = {"mp/h": "mph", "km/h": "km/h"}.get(wunit, wunit)

        name = self.conf.get("name", "")
        admin = self.conf.get("admin", "")
        wd = compass(cur.get("wind_direction_10m"))
        self.hero.set_reading(
            glyph=glyph,
            temp=f"{round(cur.get('temperature_2m', 0))}{unit}",
            place=", ".join(x for x in (name, admin) if x),
            cond=label,
            feels=(f"Feels like {round(cur.get('apparent_temperature', 0))}{unit}"
                   f" · humidity {cur.get('relative_humidity_2m', '—')}%"),
            wind=(f"Wind {cur.get('wind_speed_10m', '—')} {wunit}"
                  + (f" from the {wd}" if wd else "")
                  # The gust carried no unit — "gusting 23" beside "10.7
                  # mph" reads as a different quantity. Same `wunit`.
                  + (f", gusting {round(cur['wind_gusts_10m'])} {wunit}"
                     if cur.get("wind_gusts_10m") else "")),
            night=int(cur.get("is_day", 1) or 0) == 0,
        )

        # ══════════════════════════════════════════════════════════════
        # DRIVE THE LIVE SKY FROM THE READING (TRK-3763)
        # ══════════════════════════════════════════════════════════════
        # Once per fetch. Nothing in the animation loop ever touches the
        # network, parses JSON, or allocates — see nyxus_sky's header.
        daily = data.get("daily", {})
        rise_dt = sset_dt = None
        try:
            rise_dt = datetime.fromisoformat(daily["sunrise"][0])
            sset_dt = datetime.fromisoformat(daily["sunset"][0])
        except Exception:
            pass
        now = datetime.now()
        frac = (SKY.day_fraction(now, rise_dt, sset_dt)
                if (SKY and rise_dt and sset_dt) else 0.5)
        if SKY is not None:
            state = SKY.from_open_meteo(cur, units, day_frac=frac)
            self.hero.set_sky(state, _band_hex(state.temp_c))
            self._sky_state = state
        else:
            self.hero.set_sky(None, None)

        # ── RIGHT NOW: the facts, on the material, with real units ──
        while (c := self.facts.get_first_child()):
            self.facts.remove(c)

        def d0(key, fmt="{}"):
            try:
                v = daily[key][0]
                return fmt.format(v)
            except Exception:
                return "—"

        def num(v, suffix="", nd=0):
            try:
                return f"{round(float(v), nd) if nd else round(float(v))}{suffix}"
            except (TypeError, ValueError):
                return "—"

        # ⚠ SUNRISE AND SUNSET ARE NOT IN THIS ROW ON PURPOSE. They became
        # the DAYLIGHT arc, where the same two numbers say something a
        # timestamp cannot. A fact that has a better home is not deleted,
        # it is promoted.
        #
        # ⚠ AND WIND WAS REQUESTED AND THROWN AWAY (TRK-3860). All three
        # of `wind_speed_10m`, `wind_direction_10m` and `wind_gusts_10m`
        # have been on the `current=` list above since the field sweep, and
        # `compass()` has existed the whole time to say "NW" instead of
        # "315". The only consumers were the hero's one-line reading and
        # the snow's sway amplitude, so the app was PAYING for wind on
        # every request and not putting it where a person looks for a
        # number — the RIGHT NOW row. Two cells, the same `_fact` helper,
        # the same `.factcell` material, and the unit comes from the same
        # server-side `wunit` the hero uses, so °C/°F cannot disagree.
        self.facts.append(self._fact("FEELS", num(
            cur.get("apparent_temperature"), unit)))
        self.facts.append(self._fact("HUMIDITY", num(
            cur.get("relative_humidity_2m"), "%"),
            sub=f"dew {num(cur.get('dew_point_2m'), unit)}"))
        self.facts.append(self._fact(
            "WIND", num(cur.get("wind_speed_10m"), f" {wunit}"),
            sub=(f"from the {wd}" if wd else "")))
        self.facts.append(self._fact(
            "GUST", num(cur.get("wind_gusts_10m"), f" {wunit}")))
        self.facts.append(self._fact("CLOUD", num(cur.get("cloud_cover"), "%")))
        vis = cur.get("visibility")
        self.facts.append(self._fact(
            "VISIBILITY",
            "—" if vis is None else (f"{vis / 1000.0:.1f} km" if vis < 20000
                                     else "clear")))
        self.facts.append(self._fact("UV NOW", num(cur.get("uv_index"), "", 1),
                                     sub=f"max {d0('uv_index_max')}"))
        self.facts.append(self._fact(
            "PRESSURE", num(cur.get("pressure_msl"), " hPa")))
        if air:
            a = air.get("current", {})
            aqi = a.get("european_aqi")
            self.facts.append(self._fact(
                "AIR", f"{aqi if aqi is not None else '—'}",
                sub=aqi_label(aqi)))

        # ── NEXT 24 HOURS: one instrument, all 24 hours, no scrollbar ──
        hourly = data.get("hourly", {})
        times = hourly.get("time", [])[:24]
        temps = (hourly.get("temperature_2m") or [])[:24]
        pops = (hourly.get("precipitation_probability") or [])[:24]
        hours_lbl = []
        for iso in times:
            try:
                hours_lbl.append(datetime.fromisoformat(iso).strftime("%H"))
            except Exception:
                hours_lbl.append("")
        # ⚠ THE BANDS ARE COMPUTED IN CELSIUS EVEN WHEN THE APP IS IN
        # FAHRENHEIT. A threshold of 15 compared against 59 F silently
        # puts a mild afternoon in the "freezing" band; converting at the
        # one place the comparison happens is what stops that.
        imperial = "F" in (unit or "")
        temps_c = [((t - 32.0) * 5.0 / 9.0 if imperial else t)
                   for t in temps if t is not None]
        self.hourband.set_hours(hours_lbl, [t for t in temps if t is not None],
                                temps_c, pops, unit)

        # ── DAYLIGHT ──
        def hhmm(dt):
            try:
                return dt.strftime("%H:%M")
            except Exception:
                return "—"

        if rise_dt and sset_dt:
            is_day = int(cur.get("is_day", 1) or 0) == 1
            # ⚠ `is_day` AND THE CLOCK CAN DISAGREE, and the first version
            # printed "0h 0m of daylight left" when they did. Open-Meteo's
            # `is_day` is a flag on a 15-minute observation and today's
            # `sunset` is a separate field; within a quarter hour of dusk
            # the flag can still say day while `now` is already past it,
            # and `max(0, ...)` turned that into a confident zero rather
            # than into the truth. If the clock is past sunset, the day is
            # over whatever the flag says — the clock is the better
            # witness for a question about the clock.
            if is_day and now < sset_dt:
                mins = int((sset_dt - now).total_seconds() // 60)
                left = f"{mins // 60}h {mins % 60}m of daylight left"
            elif is_day:
                left = "Sunset just passed"
            else:
                dl = daily.get("daylight_duration", [None])[0]
                left = (f"{int(dl // 3600)}h {int(dl % 3600 // 60)}m "
                        "of daylight today" if dl else "After sunset")
            self.dayarc.set_day(hhmm(rise_dt), hhmm(sset_dt), frac,
                                is_day, left)

        # ── THE WEEK ──
        # Each day gains a RANGE BAR: where this day's high and low sit
        # inside the week's whole span. Seven pairs of numbers do not
        # tell you that Thursday is the cold one; seven bars do it before
        # you have read a digit. The bar is drawn in the same two pair
        # colours as the numerals (DEPTH rule 6), so the colour and the
        # position say the same thing twice rather than once each.
        while (c := self.days.get_first_child()):
            self.days.remove(c)
        highs = daily.get("temperature_2m_max", [])[:7]
        lows = daily.get("temperature_2m_min", [])[:7]
        wk_hi = max([h for h in highs if h is not None] or [1.0])
        wk_lo = min([l for l in lows if l is not None] or [0.0])
        for i, iso in enumerate(daily.get("time", [])[:7]):
            d = datetime.fromisoformat(iso)
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            card.add_css_class("daycard")
            if i == 0:
                card.add_css_class("today")
            dl = Gtk.Label(label="Today" if i == 0 else d.strftime("%a"))
            dl.add_css_class("fact-title")
            dc = int(daily["weather_code"][i])
            g = Gtk.Label(label=WMO.get(dc, ("", "•"))[1])
            g.add_css_class("dayglyph")
            hi = Gtk.Label(label=f"{round(highs[i])}°")
            hi.add_css_class("dayhi")
            lo = Gtk.Label(label=f"{round(lows[i])}°")
            lo.add_css_class("daylo")
            bar = RangeBar(lows[i], highs[i], wk_lo, wk_hi)
            pp = daily.get("precipitation_probability_max") or []
            chance = pp[i] if i < len(pp) and pp[i] is not None else None
            card.set_tooltip_text(
                f"{d:%A} · high {round(highs[i])}{unit}, "
                f"low {round(lows[i])}{unit}"
                + (f" · {chance}% chance of rain" if chance else ""))
            # The pair sits on ONE row, warm on the left, cold on the
            # right, with the range bar under it running the same way.
            # Two reasons, and the second is the better one: it saves ~20px
            # of window height across seven cards, which is what brought
            # THE WEEK back above the fold — and a pair READS as a pair
            # when its two halves are side by side, which is what rule 6
            # is about in the first place.
            pair = Gtk.Box(spacing=6, halign=Gtk.Align.CENTER)
            pair.append(hi)
            pair.append(lo)
            for w in (dl, g, pair, bar):
                card.append(w)
            self.days.append(card)

        self.status.set_text(
            f"Cached reading from {cached_at}" if cached_at
            else f"Updated {datetime.now():%H:%M} · data by Open-Meteo "
                 "(no key, no account, no tracking)")


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Weather",
                         flags=Gio.ApplicationFlags.FLAGS_NONE)

    def do_activate(self):
        win = Weather(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="weather")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        # ══════════════════════════════════════════════════════════════
        # THE LIVE SKY IS A SETTING, BECAUSE IT IS A FEATURE (TRK-3765)
        # ══════════════════════════════════════════════════════════════
        # The standing mandate is that every system feature gets a real,
        # working, themed setting the owner never has to open a terminal
        # to reach. An animation that some people will want off — on a
        # laptop on battery, or simply because they want a still card —
        # is exactly that, and "set an environment variable" is not a
        # setting.
        #
        # It is also the FIRST live preference Weather has ever had.
        # `nyxus_app_specs.py` declared four keys for this app and marked
        # every one of them non-live, with a comment explaining that
        # `units` collides with the app's own store — so Settings showed
        # Weather a bare About page. Gate 13uq check 7 requires a live key
        # to have a real reader in the app's module, which this is:
        try:
            from nyxus_appkit import pref
            win.hero.set_sky_enabled(bool(pref("weather", "live_sky", True)))
        except Exception:
            pass

        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Weather", shortcuts=[
                ("Weather", [
                    Keys("F5", "Fetch the forecast again"),
                    Keys("Ctrl+L", "Jump to the city box"),
                    Keys("Ctrl+U", "Switch °C/km·h ↔ °F/mph"),
                    Keys("Right-click a place", "Forget that saved place"),
                ]),
            ], comments="Forecast, air quality and sun times from Open-Meteo.")
        except Exception:
            pass

        kc = Gtk.EventControllerKey()

        def _keys(_c, keyval, _kc, state):
            ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
            if keyval == Gdk.KEY_F5:
                win._fetch(); return True
            if ctrl and keyval in (Gdk.KEY_l, Gdk.KEY_L):
                win.search.grab_focus(); return True
            if ctrl and keyval in (Gdk.KEY_u, Gdk.KEY_U):
                win._toggle_units(); return True
            return False

        kc.connect("key-pressed", _keys)
        win.add_controller(kc)
        win.present()


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
