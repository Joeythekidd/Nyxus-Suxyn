#!/usr/bin/env python3
"""
NYXUS Glass — the shared eye-candy stylesheet every app wears.

One place that turns the galaxy palette into CSS, so an app gets the glass,
the sweep, the ramps and the hover behaviour with a single call instead of
each app hand-rolling its own and drifting.

    from nyxus_glass import apply_glass
    apply_glass(window)                     # in do_activate, after the window

⛔ THE RULES, enforced here so apps cannot forget them:

  · NO FLAT FILLS. Accents are ramps. `.primary` wears the glacier ice ramp,
    `.accent-purple` the purple ramp. A solid accent block is what makes a
    theme look like construction paper.
  · GOLD IS A POINT OF LIGHT, never a filled area. Blurring gold over purple
    gives olive — that is what wrecked the third swirl prototype.
  · COLOUR NEVER SITS BEHIND TEXT. Cards stay dark; the colour lives in the
    border and the glow. This is also what will let the reactive paint move
    under a panel later without making labels unreadable.
  · TRUE BLACK MATTERS. The owner's reference images are 28-60% near-black,
    and that is most of why they read as glowing rather than painted.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import os
import sys

# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")


try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, CYAN_FIXED, YELLOW_FIXED,
        GREEN_OK, RED_FIXED, VOID, HUD_CARD_BG, HUD_CARD_HOVER, HUD_VOID,
        HAIRLINE_WHITE, FONT_UI, FONT_MONO,
        RAMP_TEAL, RAMP_PURPLE, RAMP_GOLD, SWEEP, PLUM, INDIGO,
        TEAL_GLOW, GOLD_GLOW, SURFACE, ELEVATED, ORCHID, VIOLET,
        MAGMA_BASE, MAGMA_GLOW,
        # ── THE WIDGET MATERIAL (TRK-3270) ────────────────────────────────
        # One declaration, in nyxus_palette, lifted from shell/Theme.qml.
        # Gate 13ul resolves every one of these against that module, so a
        # rung cannot be renamed here and left dangling there.
        SWELL_GROUND_TOP, SWELL_GROUND_MID, SWELL_GROUND_FOOT,
        PANEL_MID, SHELF_DEEP,
        GLACIER_INTERACTIVE, GLACIER_DEEP, GLACIER_HAIRLINE,
        GLACIER_PRIMARY, GLACIER_PEAK,
        # !! THE CARD DROP-SHADOW TOKEN IS DELIBERATELY NOT IMPORTED
        # (2026-09-07), and its name is not written anywhere in this file
        # -- gate `verify-widget-match.sh` greps for it, and a gate you
        # can trip with a comment is the mirror of a gate you can satisfy
        # with one.
        # It is still a legal palette token and the shell may want it;
        # what it may not be is a DROP SHADOW UNDER AN APP CARD. Every
        # widget chip is `Pane.elevation: 1` and `Theme.e1Bloom` is 0, so
        # the widgets draw no shadow at all -- lift is the rim. Leaving
        # the name unimported means the next edit cannot quietly put one
        # back, which is the same reason `13q11` prefers derivation to a
        # membership check: a name in scope is a use waiting to happen.
        CARD_SEAM, CARD_RULE, CARD_GLOW,
        # ── THE GLASS EDGE, layer 3 of the canonical five (TRK-3372) ──────
        # `shell/GlassEdge.qml` with `body: 0`, transcribed. Same rule as
        # the block above: declared once in nyxus_palette, derived there
        # from shell/Theme.qml, never retyped at a call site.
        GLASS_CROWN, GLASS_LIP, GLASS_LIP_OUT,
        GLASS_SHEEN, GLASS_SHEEN_OUT,
        GLAZE_TOP, GLAZE_MID, GLAZE_FOOT,
        BLEED_A, BLEED_A_OUT, BLEED_B, BLEED_B_OUT, BLEED_C, BLEED_C_OUT,
        TRACK_MICRO, SIZE_MICRO, SIZE_CAPTION,
        # -- THE LOAD BANDS (brief sec.7.2 / sec.7.6) ----------------------
        # `shell/CellMeter.qml` colours a meter FROM ITS VALUE. Until these
        # had Python names GTK could not reach them, which is the whole
        # reason the GTK meter painted glacier at 8% and at 96% alike.
        GREY_MID, MAGMA_PEAK, GREEN_DIM,
        LOAD_CALM, LOAD_BUSY, LOAD_HOT,
        LOAD_CALM_PEAK, LOAD_BUSY_PEAK, LOAD_HOT_PEAK,
        LOAD_BUSY_AT, LOAD_HOT_AT, load_band,
    )
    PALETTE_OK = True
except ImportError as _palette_err:                   # pragma: no cover
    # !! THIS HANDLER USED TO BE `except Exception` AND IT USED TO BE SILENT.
    # Both are fixed here, 2026-09-07, and the reasoning is worth the lines
    # because the failure mode was invisible by construction.
    #
    # `except Exception` swallowed EVERYTHING -- a missing module, a typo in
    # `nyxus_palette`, a ValueError raised half-way through it. So a broken
    # palette did not produce a traceback: it produced A WORKING-LOOKING BUILD
    # THAT QUIETLY IGNORED THE THEME, every app repainting from a frozen copy
    # dating to whenever this block was last hand-edited. That is the shape
    # AGENTS.md records for `WIP-618` -- confidence rather than a missing
    # defect -- and for the Calamares stylesheet Qt discarded in full while
    # every static check passed.
    #
    # Narrowed to `ImportError`, so:
    #   · the palette is genuinely absent  -> fall back, LOUDLY, app opens
    #   · the palette is present and BROKEN -> the exception propagates, and
    #     somebody sees a traceback naming the real fault
    # A broken theme file is not a cosmetic problem and must not be handled.
    #
    # !! AND THE FALLBACK IS NOT DELETED, DELIBERATELY. Three modules import
    # this one from contexts that can legitimately lack the palette on the
    # path (`--check` runs, the tuning scripts, an app started with the
    # ambient PYTHONPATH pointing at the main checkout). A hard failure there
    # costs the app; a LOUD fallback costs a stderr line and is detectable.
    # `scripts/verify-palette-drift.py` now compares the two copies token by
    # token so this block cannot drift silently again.
    PALETTE_OK = False
    print("nyxus_glass: nyxus_palette did not import (%s) -- FALLING BACK TO "
          "A FROZEN COPY OF THE PALETTE. The theme you are seeing is not the "
          "build's theme." % _palette_err, file=sys.stderr)
    WHITE_OFF = "#f4f0f4"; GREY_LIGHT = "#d4cfd4"; GREY_TERTIARY = "#b2aeb3"
    CYAN_FIXED = "#99969a"; YELLOW_FIXED = "#9b621b"; GREEN_OK = "#2cf597"
    RED_FIXED = "#ff2d55"; VOID = "#050407"
    # !! THESE FOUR HAD DRIFTED. Measured 2026-09-07 by
    # `scripts/verify-palette-drift.py`: 61 of 65 tokens agreed with
    # `nyxus_palette` and these four did not --
    #     HUD_VOID        was "#020506"                 (an opaque hex where
    #                                                    the palette has a
    #                                                    0.97 wash)
    #     HUD_CARD_BG     was "rgba(7, 19, 24, 0.92)"
    #     HUD_CARD_HOVER  was "rgba(7, 19, 24, 0.98)"
    #     HAIRLINE_WHITE  was "rgba(237,241,255,0.12)"  (a DIFFERENT HUE: the
    #                                                    palette's is pure
    #                                                    white at 0.10)
    # Corrected to `nyxus_palette.py:211, 454-456`. The drift is the argument
    # for the `raise` above, not a reason to trust this block: a copy that was
    # right when it was written and wrong four months later is exactly what
    # CLAUDE.md means by "a second copy of a rule is how the rules drift".
    HUD_VOID = "rgba(5, 4, 7, 0.97)"
    HUD_CARD_BG = "rgba(11, 9, 13, 0.93)"
    HUD_CARD_HOVER = "rgba(19, 16, 21, 0.97)"
    HAIRLINE_WHITE = "rgba(255, 255, 255, 0.10)"
    FONT_UI = "Inter"; FONT_MONO = "JetBrains Mono"
    # Emission ladder (accent.json _swirl._emission) — applied 2026-08-04.
    RAMP_TEAL = ("#bcb8bd", "#99969a", "#5c5a5e")
    RAMP_INDIGO = ("#7c797d", "#343336", "#171418")
    RAMP_PURPLE = ("#89868a", "#39373a", "#5f5d61")
    RAMP_GOLD = ("#50310b", "#9b621b", "#d8a464")
    SWEEP = ("#99969a", "#514e52", "#343336", "#39373a", "#5f5d61")
    PLUM = "#5f5d61"; INDIGO = "#343336"
    ORCHID = "#89868a"; VIOLET = "#39373a"
    TEAL_GLOW = "#bcb8bd"; GOLD_GLOW = "#d8a464"
    # magma's base and glow, the two stops ACCENT_FAMILIES names.
    # Fallback only -- the real values arrive from nyxus_palette above.
    MAGMA_BASE = "#a33214"; MAGMA_GLOW = "#ff7847"
    SURFACE = "#0b090d"; ELEVATED = "#131015"
    SWELL_GROUND_TOP = "rgba(2, 4, 5, 0.84)"
    SWELL_GROUND_MID = "rgba(3, 2, 4, 0.89)"
    SWELL_GROUND_FOOT = "rgba(3, 2, 4, 0.93)"
    PANEL_MID = "rgba(6, 5, 8, 0.34)"; SHELF_DEEP = "rgba(7, 6, 9, 0.34)"
    GLACIER_INTERACTIVE = "#b5b2b7"; GLACIER_DEEP = "#3b393c"
    GLACIER_HAIRLINE = "#817e82"; GLACIER_PRIMARY = "#dcd8dc"
    GLACIER_PEAK = "#f8f6f8"
    CARD_SEAM = "rgba(129, 126, 130, 0.45)"   # widget border: glacier[4] @ 45%
    CARD_RULE = "rgba(129, 126, 130, 0.34)"
    CARD_GLOW = "rgba(129, 126, 130, 0.14)"
    GLASS_CROWN = "rgba(227, 222, 226, 0.38)"
    GLASS_LIP = "rgba(8, 6, 10, 0.52)"
    GLASS_LIP_OUT = "rgba(8, 6, 10, 0.00)"
    GLASS_SHEEN = "rgba(244, 240, 244, 0.055)"
    GLASS_SHEEN_OUT = "rgba(244, 240, 244, 0.000)"
    GLAZE_TOP = "rgba(244, 240, 244, 0.030)"   # widget: neutral lift, no teal glaze (audit 2026-09-08)
    GLAZE_MID = "rgba(244, 240, 244, 0.030)"
    GLAZE_FOOT = "rgba(244, 240, 244, 0.030)"
    BLEED_A = "rgba(85, 20, 75, 0.360)"; BLEED_A_OUT = "rgba(85, 20, 75, 0.000)"     # = nyxus_palette (P1-T7)
    BLEED_B = "rgba(122, 119, 123, 0.000)"; BLEED_B_OUT = "rgba(122, 119, 123, 0.000)"
    BLEED_C = "rgba(85, 20, 75, 0.260)"; BLEED_C_OUT = "rgba(85, 20, 75, 0.000)"
    TRACK_MICRO = "1.4px"; SIZE_MICRO = "9px"; SIZE_CAPTION = "10px"
    GREY_MID = "#d4cfd4"
    MAGMA_PEAK = "#f7a83b"; GREEN_DIM = "#09c36c"
    LOAD_CALM = "#dcd8dc"; LOAD_BUSY = "#d8a464"; LOAD_HOT = "#ff7847"
    LOAD_CALM_PEAK = "#f8f6f8"
    LOAD_BUSY_PEAK = LOAD_HOT_PEAK = "#f7a83b"
    LOAD_BUSY_AT = 60; LOAD_HOT_AT = 85

    def load_band(pct, *, banded=True, hot=False):
        if not banded:
            return ((LOAD_HOT, LOAD_HOT_PEAK) if hot
                    else (LOAD_CALM, LOAD_CALM_PEAK))
        if hot or pct >= LOAD_HOT_AT:
            return LOAD_HOT, LOAD_HOT_PEAK
        if pct >= LOAD_BUSY_AT:
            return LOAD_BUSY, LOAD_BUSY_PEAK
        return LOAD_CALM, LOAD_CALM_PEAK


def _grad(stops, angle="135deg"):
    return f"linear-gradient({angle}, " + ", ".join(stops) + ")"


# ══ THE SWIRL-WEIGHTED UI RAMPS — measured 2026-08-11 ═════════════════
#
# The owner: "the colors on the calculator need to match what the swirl's
# colors are exactly ... anytime we use the theme's colors they need to
# match exactly that."
#
# So it was measured rather than argued. Sampling the live panel band and a
# clear strip of wallpaper on his session (181,973 and 41,973 coloured
# pixels, near-black ground and greys excluded, bucketed to the five hue
# centres accent.json pins in _sweep_note):
#
#       hue      panel band   wallpaper
#       violet      62.5%       67.3%
#       plum        18.8%        9.2%
#       indigo       9.7%       23.0%
#       azure        8.8%        0.5%
#       teal         0.2%        0.0%     <-- effectively absent
#
# `.primary` -- the calculator's `=`, and the primary button in all 19
# apps -- was painted in RAMP_TEAL, the ONE hue the paint does not contain.
# That is the mismatch he could see and could not name.
#
# And RAMP_PURPLE was never a single ladder: its stops are violet.glow ->
# violet.accent -> PLUM.accent, so it crosses hue bands at 277 deg -> 328
# deg mid-gradient. That is why the operator keys read magenta rather than
# violet.
#
# Both ramps below are now exact, single-hue triples straight out of
# accent.json's `_swirl._emission.ladders`, taken glow -> body -> accent so
# they sit at the bright end of the emission model ("they almost glow,
# there not dull"). Nothing here is invented: every stop is a value the
# shader itself is specified against.
#
#   violet  haze #240338  deep #280c3a  body #6e14a6  accent #521e72  glow #aa6ece
#   indigo  haze #0b0338  deep #0e0153  body #2b14a6  accent #1e03ad  glow #7a63f0
#
VIOLET_BODY = "#4a484b"          # ladders.violet.body
INDIGO_BODY = "#383639"          # ladders.indigo.body
INDIGO_GLOW = "#7c797d"          # ladders.indigo.glow
RAMP_VIOLET_UI = (ORCHID, VIOLET_BODY, VIOLET)      # glow -> body -> accent
# v1.0, Black from the Glass (owner, 2026-12-18): app chrome is white-only. The three stops above are the hue-out,
# same-luminance values of the ladder rungs their comments name, and the ramp's dark end is INDIGO taken the same
# way: `.accent-purple` is still the heavier key, it is no longer a purple one.
RAMP_INDIGO_UI = (INDIGO_GLOW, INDIGO_BODY, "#343336")
# glacier[6] peak / glacier[5] primary / glacier[0] interactive — legal fills.
# By NAME since TRK-3270: these three were typed as literals here and in five
# other app-layer files, so a rung could move in one and not the others.
RAMP_GLACIER_UI = (GLACIER_PEAK, GLACIER_PRIMARY, GLACIER_INTERACTIVE)


# ══ MAKING THEM EMIT RATHER THAN SIT THERE ═══════════════════════════
#
# Getting the hue right did not stop them looking dull, and accent.json
# already says why. Its `_technique` measured the owner's references and
# found them "28-60% NEAR-BLACK, 4-9% blazing above 180, saturation peaks
# in the MID-tones, and the hot cores DESATURATE toward white (#ed9bf7 at
# sat 0.37 over a #6b23a9 mid at sat 0.79)", then names the failure mode
# outright: "a mid-value medium-saturation wash is the definition of dull
# no matter how it is tuned."
#
# A plain three-stop glow -> body -> accent gradient is exactly that wash.
# It runs DARKER across the button, so its mean lands at value 0.45 -- the
# `=` key measured #521d74 -- with no hot core and no bloom anywhere.
#
# So each accent surface is now built the way the references are built:
#   · the bright stop LEADS and owns the first half, instead of one third
#   · a white rim-light along the top edge -- the hot core desaturating
#     toward white, which is the single thing that reads as "lit"
#   · additive bloom in the surface's OWN hue, restrained, at the three
#     taps _rules pins: 0.10 / 0.14 / 0.12. "Fat taps are a luminance
#     smear, not a bloom."
# Ground stays near-black everywhere else, which is what these have to
# glow against.

def _rgba(hex_colour, alpha):
    """#rrggbb -> rgba(r, g, b, a). Lets the bloom take a surface's own hue
    without hard-coding a second copy of every colour as an rgba literal."""
    h = hex_colour.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
    return f"rgba({r}, {g}, {b}, {alpha})"


def _emissive(stops, sheen_hex=GLACIER_PEAK):
    """The background-image for an accent surface: a peak sheen over a
    hue ramp whose bright stop leads. sheen_hex is glacier[6] by default
    (TRK-3003); do not invent a colour."""
    glow, body, accent = stops
    sr, sg, sb = (int(sheen_hex.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
    sheen = (f"linear-gradient(180deg, rgba({sr}, {sg}, {sb}, 0.42) 0%, "
             f"rgba({sr}, {sg}, {sb}, 0.08) 46%, rgba({sr}, {sg}, {sb}, 0) 100%)")
    ramp = (f"linear-gradient(135deg, {glow} 0%, {body} 52%, {accent} 100%)")
    return f"{sheen}, {ramp}"


# The sweep the APPS wear, weighted the way the paint actually measures.
#
# ⚠ `SWEEP` itself is NOT touched and must not be. accent.json's `_live_in`
# names it as feeding `shell/shaders/swirl_paint.frag S0..S4`,
# `shell/shaders/pane.frag S0..S4` and `design/swirl-live.html` — editing it
# edits the swirl, and the owner said to leave the swirl alone. It is also
# Agent B's.
#
# So this is an app-side sweep only, built from the same ladders. The
# canonical SWEEP runs teal -> azure -> indigo -> violet -> plum, giving its
# first fifth to teal, which measures 0.2% of the panel band and 0.0% of the
# wallpaper. Dropping teal and letting violet — 62.5% / 67.3% — hold the
# middle two stops makes the 2px rule at the top of every window read as the
# same material as the paint behind it.
AZURE_ACCENT = "#514e52"         # ladders.azure.accent
SWEEP_UI = (AZURE_ACCENT, INDIGO, VIOLET_BODY, VIOLET, PLUM)


def _bloom(hex_colour, inset=True):
    """Three restrained additive taps in the surface's own hue, plus the
    rim-light along the top edge."""
    taps = ", ".join(
        f"0 0 {r}px {_rgba(hex_colour, a)}"
        for r, a in ((10, 0.10), (20, 0.14), (34, 0.12)))
    rim = (f"inset 0 1px 0 {_rgba(GLACIER_PEAK, 0.55)}, "
           f"inset 0 3px 0 {_rgba(GLACIER_INTERACTIVE, 0.16)}, ") if inset else ""
    return rim + taps


# ══ THE WIDGET FACE — "that exact look ... how they blend" ═══════════════
#
# Owner, 2026-08-27, on every NYXUS app: "I need all the Nyxus apps to carry
# the same look as the widgets -- that exact look, those colours, how they
# blend, however they're made. I think it's from the different layers or
# something."
#
# It IS the layers, and this function is the whole of it. The canonical stack
# is `shell/SetSlab.qml` -- five layers, in this order, and the count is not
# negotiable:
#
#     Rectangle { color: Theme.elevated }        0 · the OPAQUE FLOOR
#     Pane { fill: Theme.panelMid }              1 · the translucent PAINT
#       Rectangle { gradient: swellGround }      2 · the GROUND ramp, a child
#                                                    so it lies OVER the paint
#       GlassEdge { body: 0 }                    3 · edging only, NEVER a body
#     Rectangle { border: glacier[4] }           4 · the 1 px SEAM
#
# In GTK CSS the first `background-image` layer listed paints on TOP, so the
# order below is the QML stacking order transcribed, not reinvented: the edge
# cues first, then the swellGround ramp, then the panelMid paint, all of it
# standing on an opaque `background-color`.
#
# ⚠ WHAT TRK-3372 CHANGED HERE, and why. This function used to emit TWO of
# the five: the ramp and the paint. It had no floor -- `background-color:
# transparent` -- and no transcription of the GlassEdge at all, so a GTK card
# carried the widget's COLOUR and none of its edge. Meanwhile the chrome
# sheet's window ground carried the edge cues and the wrong paint. Neither
# was the material; each was a different half of it. They are one stack now,
# and `glass_stack()` below is the only place it is spelled.
#
# ⚠ THE FIVE WAYS TO GET THIS WRONG, all of them already photographed:
#   1. ONE FLAT FILL of the composited result. That is what `.card` carried
#      until 2026-08-27 (`rgba(7, 19, 24, 0.92)`) and it is the reason the
#      apps did not match: a flat fill cannot blend, so it reads as a sticker.
#   2. THE PAINT WITH NOTHING UNDER IT -- a translucent card over whatever
#      window happens to be behind it. Measured at 10.6% transmittance in
#      `shell/SetSlab.qml`; the floor takes it to 0.0%.
#   3. `GlassEdge.body` ON. WIP-259 photographed exactly that on exactly
#      these cards and it read as A DARK BOX ON THE WALLPAPER. There is no
#      body layer here and there must not be one.
#   4. A WHITE HAIRLINE. `HAIRLINE_WHITE` is white at 10%, which over a dark
#      ground is a GREY, banned by HORIZON sec.3.5. The seam is glacier[4].
#   5. DROPPING A LAYER FOR PERFORMANCE. There is no four-layer version of
#      this. A stack that cannot blend is a different object, whatever its
#      composited colour measures.
#
# Anything that needs the face takes it from here. Do not retype it.

# ── LAYER 3 · the GlassEdge, `body: 0`, as CSS ──────────────────────────────
# Five `background-image` layers because CSS has no child items; ONE component
# in QML. Sizes and positions are `Theme.glassLipTop` / `glassLipH` /
# `glassSheenH` -- pixel heights, never a fraction of the host, exactly as
# `GlassEdge.qml` insists ("3 px and 30 px on an 84 px bar and on an 840 px
# Swell"). The bleed pools are fractions of the host, as `bleed.frag` runs
# them, so they scale with the card instead of pooling in one corner of it.
GLASS_EDGE_LAYERS = f"""\
        linear-gradient(to bottom, {GLASS_CROWN}, {GLASS_CROWN}),
        linear-gradient(to bottom, {GLASS_LIP}, {GLASS_LIP_OUT}),
        linear-gradient(to bottom, {GLASS_SHEEN}, {GLASS_SHEEN_OUT}),
        linear-gradient(to bottom,
            {GLAZE_TOP}    0%,
            {GLAZE_MID}   30%,
            {GLAZE_FOOT} 100%),
        radial-gradient(ellipse 62% 48% at 17% 11%,
            {BLEED_A} 0%, {BLEED_A_OUT} 70%),
        radial-gradient(ellipse 44% 58% at 83% 74%,
            {BLEED_B} 0%, {BLEED_B_OUT} 72%),
        radial-gradient(ellipse 72% 38% at 52% 97%,
            {BLEED_C} 0%, {BLEED_C_OUT} 68%)"""
GLASS_EDGE_SIZE = ("100% 1px, 100% 3px, 100% 30px, 100% 100%, "
                   "100% 100%, 100% 100%, 100% 100%")
GLASS_EDGE_POS = "0 0, 0 1px, 0 4px, 0 0, 0 0, 0 0, 0 0"


def glass_stack(over=()) -> str:
    """Layers 0-3 of the canonical stack, as CSS declarations.

    Layer 4 -- the seam and its outer glow -- is `border` and `box-shadow`,
    which a caller sets according to whether the compositor is already
    drawing a rim around the surface. Everything ABOVE the floor is spelled
    once, here, and every NYXUS surface that is glass reads it from here.

    `over` is state, and state LAYERS ON the material -- it never replaces
    it. Pass full-height CSS gradient strings; they are listed first, which
    in CSS means on top. This parameter exists because the alternative is
    what `.card.selected` used to do: redeclare `background-image` with the
    wash plus a partial stack, which silently DELETES every layer it forgets
    to restate. It forgot four of them.
    """
    extra = "".join("        %s,\n" % g for g in over)
    sizes = "100% 100%, " * len(over)
    poss = "0 0, " * len(over)
    return f"""
    background-color: #070609;  /* widget panel base, not the teal ELEVATED (audit 2026-09-08) */
    background-image:
{extra}{GLASS_EDGE_LAYERS},
        linear-gradient(to bottom,
            {SWELL_GROUND_TOP}   0%,
            {SWELL_GROUND_MID}  50%,
            {SWELL_GROUND_FOOT} 100%),
        linear-gradient(to bottom, {PANEL_MID}, {PANEL_MID});
    background-size: {sizes}{GLASS_EDGE_SIZE}, 100% 100%, 100% 100%;
    background-position: {poss}{GLASS_EDGE_POS}, 0 0, 0 0;
    background-repeat: no-repeat;"""


def widget_face(radius="14px", padding="12px", seam=None,
                glow=False) -> str:
    """The desktop-widget face as CSS declarations, ready to drop into a rule.

    radius / padding tune the geometry only. `seam` overrides the resting
    glacier[4] edge (used by the hover and selected states, which move the
    seam UP the same ladder rather than to a second hue). `glow=False` drops
    the outer glow for surfaces the compositor already shadows -- a window,
    a popover -- so the build does not draw two shadows on one object.

    !! THE THREE DEFAULTS ALL MOVED ON 2026-09-07, brief sec.7.5 items 3-4,
    measured off `shell/Widgets.qml` and `shell/Theme.qml` rather than
    eyeballed. Every one of them was a place where a card was NEAR the widget
    instead of being it, and the owner's standard is "not even off a little":

      radius   16px -> 14px      `Theme.r2`
      padding  14px 18px -> 12px the chip's content inset
      glow     True -> False     the chips are `Pane.elevation: 1` and
                                 `Theme.e1Bloom` is 0, so NOTHING in the QML
                                 draws a drop shadow. Lift is the rim. The
                                 old default drew `0 8px 28px` under every
                                 card in the build, which is the single
                                 loudest thing a widget does not do.

    A caller that genuinely wants the old geometry passes it explicitly, and
    then owns the divergence.
    """
    edge = seam or WINE_SEAM
    # Neither branch is a DROP shadow any more (brief sec.7.5 item 4). The
    # widgets have no `0 8px 28px` under them and never did; what a chip has
    # is a rim. `glow=True` now means a wider soft rim for a card that is
    # genuinely floating over other content, not a cast shadow.
    shadow = (f"box-shadow: 0 0 20px {CARD_GLOW};" if glow
              else f"box-shadow: 0 0 0 1px {CARD_GLOW};")
    return f"""{glass_stack()}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    {shadow}"""


# == THE METER =============================================================
#
# ⚠ THIS FUNCTION HAS NOW BEEN CHANGED TWICE IN ONE EVENING AND IS BACK WHERE
# IT STARTED. The round trip is left on the record because the lesson is worth
# more than the diff, and it is a NEW failure class for this repository:
#
#     WE MEASURED THE RIGHT PROPERTY, ON THE RIGHT COMPONENT, OUT OF THE WRONG
#     SOURCE. `shell/CellMeter.qml` is in this repository, is correct, is
#     beautifully documented -- and IS NOT ON THE OWNER'S MACHINE.
#     `ls ~/.config/quickshell/CellMeter.qml` does not exist and
#     `grep -c CellMeter ~/.config/quickshell/MeterRow.qml` is 0. His running
#     shell predates it. The widget he photographed in `50.png` and asked us
#     to mirror draws A SOLID POURED BAR WITH A PALE CATCH-LIGHT ALONG ITS TOP
#     EDGE -- no capsules, no gaps -- and his sparkline is a thin polyline, not
#     binned cells.
#
# It is the same shape as `13ua` one layer up: the claim was true of the
# repository and false of the thing that ships. **A repo file is not evidence
# about the running system.** The proof is a capture of his live screen,
# `docs/proof/lane4-details-0907/cmp-widget-meters.png`.
#
# ⚠ AND THERE ARE NOW TWO WIDGET GENERATIONS IN PLAY -- his deployed
# solid-bar one and this repo's undeployed capsule one. Matching his screen
# today means the apps diverge again the day his shell updates. That is an
# owner ruling, not this lane's; until he makes it, MATCH WHAT HE SEES.
#
# ── WHAT SURVIVED THE ROUND TRIP, AND WHY IT IS THE HALF THAT MATTERED ────
#
# THE FORM went back: a solid bar, exactly the two gradients that were here
# before, and the catch-light is still the whole trick.
#
# THE COLOUR did not. The old fill painted `GLACIER_PRIMARY` at EVERY value,
# so a meter at 8% and a meter at 96% rendered identically -- which is the
# owner's "everything looks the same" complaint, in one function, and is
# independent of whether the bar is poured or counted. The body is now the
# band's rung and the catch-light is that band's peak, from
# `nyxus_palette.load_band()`, which owns the 60 / 85 thresholds. CSS cannot
# read a widget's fraction, so the band arrives as a class and `meter_band()`
# sets it; an app that never calls it keeps the calm rung, i.e. exactly what
# it had, so nothing regresses for anything unported.
#
# !! AND STILL NO `progressbar > trough > progress` RULE. It is more specific
# than `progressbar progress` and would silently outrank everything here.
# That mistake has been made twice on this file and caught twice.

#: The track height the shipped widget draws. It was briefly 12 on the same
#: bad reading that produced the capsules; 8 is what is on his screen.
METER_H = 8
#: The lit head of a GROOVE. Used by the control grooves below (`.nyx-seg`,
#: `.nyx-spin`), which are this lane's own shapes rather than a claim about
#: the widget, so it survives the revert.
METER_WELL = 4


def _meter_groove(height=None) -> str:
    """The dark groove a meter fill sits in — `Theme.shelfDeep`, exactly what
    `shell/MeterRow.qml` draws, with the void catch-shadow along its head."""
    return f"""
    background-color: {SHELF_DEEP};
    background-image: linear-gradient(to bottom,
        rgba(5, 4, 7, 0.55) 0%, rgba(5, 4, 7, 0) 60%);
    border: none;
    border-radius: 999px;
    min-height: {height or str(METER_H) + "px"};"""


# -- THE WINE LINE (T-0218, the owner 2026-12-24) ----------------------------
# His five-layer glass first, as built; then the Control Board's wine on it, and nothing shiny. The same three values as
# quickshell/Theme.qml: `wineLine` for an edge, `poolGlass` and `mxEmber` for the two ends of a usage bar.
WINE_LINE = "#701848"
WINE_SEAM = _rgba(WINE_LINE, 0.86)
METER_WINE = "#340e28"
METER_COPPER = "#e2733f"


def _meter_usage() -> str:
    """How much of something is used: wine at the start, copper at the head, matte (no catch-light)."""
    return f"""
    background-color: {METER_WINE};
    background-image: linear-gradient(to right, {METER_WINE} 0%, {METER_COPPER} 100%);
    border-radius: 999px;
    min-height: {METER_H}px;"""


def _meter_fill(body: str = LOAD_CALM, peak: str = LOAD_CALM_PEAK) -> str:
    """The pale-headed solid fill — `MeterRow` runs soften(band, 0.55) to the
    band rung, with that band's catch-light rung riding its head.

    ⚠ THE DEFAULT ARGUMENTS REPRODUCE THE ORIGINAL DECLARATION EXACTLY, and
    that is checkable rather than asserted: `LOAD_CALM` IS `GLACIER_PRIMARY`
    `#b7e6f2` and `LOAD_CALM_PEAK` IS `GLACIER_PEAK` `#eefcff`, so the two
    gradients below resolve to `rgba(238, 252, 255, 0.90) -> 0 at 46%` over
    `rgba(183, 230, 242, 0.55) -> #b7e6f2`, which is the pair the owner
    pointed at and said "see how good that looks flows together and its
    simple". Nothing about the FORM changed; only which rung fills it.
    """
    return f"""
    background-color: {body};
    background-image:
        linear-gradient(to bottom,
            {_rgba(peak, 0.90)} 0%, {_rgba(peak, 0.0)} 46%),
        linear-gradient(to right,
            {_rgba(body, 0.55)} 0%, {body} 100%);
    border-radius: 999px;
    min-height: {METER_H}px;"""


GLASS_CSS = f"""
/* ── surface: THE WIDGET FACE, AT WINDOW SIZE ────────────────────────
 * Was `background: HUD_VOID` -- one flat rgba(2, 5, 6, 0.97). That is the
 * defect the owner named on 2026-08-27: a flat fill is a different object
 * from a widget no matter how close its colour is, because the widget is
 * two layers and lets the desktop move under it.
 *
 * This sheet loads at PRIORITY_USER + 1, so it OUTRANKS nyxus_chrome's
 * seven-layer window rule and its own careful ground was being flattened
 * to a solid by the line above in all 20 apps that call apply_glass. It
 * now carries the same construction chrome does, at the widget's values.
 *
 * No border, no radius and no outer glow at window scale: Hyprland draws
 * the window's rim and its shadow, and two shadows on one object is what
 * made every app look like a sticker on the desktop. Layer 4's seam is the
 * compositor's here; layers 0-3 are the widget's, exactly.
 *
 * ⚠ TRK-3372. This rule and `nyxus_chrome.CHROME_CSS`'s window rule were
 * TWO MATERIALS until 2026-08-29 -- this one the widget paint with no edge
 * cues and no floor, that one the edge cues over the bar's shelf ladder --
 * and which of them an app wore depended on whether it called
 * `apply_glass()`. They are the same five layers now, so the question does
 * not arise: this sheet still WINS at PRIORITY_USER + 1, and winning no
 * longer changes anything about the ground. */
window, .background {{
    color: {WHITE_OFF};{glass_stack()}
}}

/* The signature rule every window wears at the top, so the whole system
 * reads as one product.
 *
 * ⚠ 2026-08-28 (TRK-3271): this was the five-stop `SWEEP_UI` -- azure,
 * indigo, violet, violet, plum. It is the loudest thing in an app window
 * and the widgets have no equivalent of it, so it was also the single
 * biggest reason an app did not read as one of them. The ELEMENT is kept
 * (it is the product signature) and only its hue moves, onto the ladder
 * the rest of this material is seamed with -- DESIGN_LANGUAGE's "never a
 * second hue". Reversing this is one line. */
.headrule {{
    background-image: linear-gradient(90deg,
        {GLACIER_DEEP} 0%, {GLACIER_HAIRLINE} 46%, {GLACIER_PRIMARY} 100%);
    min-height: 2px;
}}

/* ── cards: THE WIDGET, at any size ──────────────────────────────────
 * `widget_face()` above is the whole recipe and the whole rationale. Every
 * container family the app layer actually uses is listed here, so an app
 * gets the material by using the classes it already uses -- no app has to
 * be rewritten to wear it.
 *
 * Was: `background: HUD_CARD_BG` (one flat rgba(7, 19, 24, 0.92)) with a
 * HAIRLINE_WHITE edge -- white at 10%, which over a dark ground is the
 * grey HORIZON sec.3.5 bans outright. */
.card, .nyx-card, .nyx-panel, .nyx-frosted, .nyx-hero,
frame, .boxed-list, .toolbar-card {{{widget_face()}
    transition: border-color 140ms ease, box-shadow 140ms ease;
}}

/* Hover is LIGHT, never a second outline colour (`shell/Pane.qml` sec.4.4:
 * "Never a blue outline"). Same object, more light.
 *
 * !! 2026-09-07, brief sec.7.5 item 5. This used to jump the border to solid
 * `GLACIER_PRIMARY` -- a different RUNG of the ladder, which is a hue change
 * at hover. `Widgets.qml:587-595` does not do that: the seam keeps
 * glacier[4] and only its ALPHA moves, 0.55 -> 0.85. Matched. The 28 px drop
 * shadow went with it for the reason in `widget_face()`: the chips draw no
 * shadow at all. */
.card:hover, .nyx-card:hover, .nyx-panel:hover, .nyx-frosted:hover {{
    border-color: {_rgba(GLACIER_HAIRLINE, 0.85)};
    box-shadow: 0 0 0 1px {_rgba(GLACIER_HAIRLINE, 0.24)};
}}

/* ON / selected = A FILLED GROUND (DESIGN_LANGUAGE standing ruling 2), not
 * a brighter line. The ground is glacier[4] at low alpha laid OVER the whole
 * stack -- so a selected card is the same material lit from inside, and the
 * seam takes the peak rung.
 *
 * ⚠ TRK-3372: this used to restate the layer list by hand -- wash, ramp,
 * paint -- which meant selecting a card DELETED its crown, lip, sheen, glaze
 * and bleed, because a second `background-image` replaces the first list
 * entirely rather than adding to it. That is the whole stack collapsing on a
 * state change, and it is exactly the failure `glass_stack(over=...)` exists
 * to make unwritable: the wash is passed IN, the five layers come from the
 * one definition, and a state cannot drop a layer by forgetting to retype
 * it. */
.card.selected, .nyx-card.selected {{{glass_stack(over=[
    "linear-gradient(to bottom, rgba(124, 121, 125, 0.16),"
    " rgba(124, 121, 125, 0.16))"])}
    border-color: {GLACIER_PEAK};
}}

/* ── the section header the reference capture shows on every card ─────
 * A small uppercase letterspaced title with a coloured pip at the leading
 * edge, and an optional dimmed trailing readout. `Widgets.qml` ChipHead:
 * a 7 px pip, then the title at Theme.tMicro / wStrong / trackMicro in
 * textDim, a spacer, then the trail in textMuted.
 *
 * The pip is also the build's ATTENTION cue -- "attention/busy = a small
 * filled pip at the leading edge" -- so it is one element doing both jobs
 * rather than two that can disagree. */
.nyx-section {{
    font-family: "{FONT_UI}";
    font-size: {SIZE_MICRO};
    font-weight: 700;
    letter-spacing: {TRACK_MICRO};
    text-transform: uppercase;
    color: {GREY_TERTIARY};
}}
.nyx-section-trail {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: {SIZE_MICRO};
    color: {GREY_LIGHT};
}}
.nyx-section-pip {{
    background-color: {GLACIER_INTERACTIVE};
    border-radius: 999px;
    min-width: 7px; min-height: 7px;
}}
.nyx-section-pip.ok    {{ background-color: {GREEN_OK}; }}
.nyx-section-pip.warn  {{ background-color: {GOLD_GLOW}; }}
.nyx-section-pip.alert {{ background-color: {RED_FIXED}; }}

/* The hairline between a head and its body. ALPHA on glacier[4], therefore
 * a SEAM and exempt from the 3:1 mark floor by `_tokens.edges.seams.idle`.
 * `Theme.soften(glacier[4], 0.34)` exactly -- Widgets.qml ChipRule. */
.nyx-rule {{
    background-color: {CARD_RULE};
    min-height: 1px;
}}

/* ── type ────────────────────────────────────────────────────────── */
.title    {{ font-family: "{FONT_UI}"; font-size: 19px; font-weight: 700; color: {WHITE_OFF}; }}
.subtitle {{ font-family: "{FONT_UI}"; font-size: 13px; color: {GREY_LIGHT}; }}
.subtle   {{ font-size: 11px; color: {GREY_TERTIARY}; }}
.mono     {{ font-family: "{FONT_MONO}"; }}
.display  {{ font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum"; font-size: 54px; font-weight: 700; color: {WHITE_OFF}; }}

.accent   {{ color: {GLACIER_INTERACTIVE}; }}   /* 14.50:1 on the void */
.purplefg {{ color: #c2bec3; }}  /* was PLUM; the label tone (Theme.swaT2) */
.goldfg   {{ color: {GOLD_GLOW}; }}
.okfg     {{ color: {GREEN_OK}; }}
.dangerfg {{ color: {RED_FIXED}; }}

/* ══ THE SEMANTIC LAYER — colour that lands WITHOUT a per-app edit ═══════
 *
 * Owner, 2026-09-07: "go through and add glacier plum magma and one other
 * color on each app in places that matter". Measured first, because the
 * shape of the gap decides the fix: the five classes ABOVE have existed
 * for months and **31 of 36 windowed apps use none of them**. The five
 * that use anything use only `.dangerfg`, once or twice each. Not one app
 * in the build wears glacier, plum or gold as a semantic colour.
 *
 * So the palette was never missing — it was unreachable, because every one
 * of those classes needs an app to call `add_css_class()` by hand, 36
 * times over. This block instead colours the states GTK RAISES BY ITSELF,
 * so an app gets them for free the moment it selects a row or shows a
 * progress bar.
 *
 * ⚠ THE ASSIGNMENT IS THE BUILD'S OWN, NOT A NEW ONE. nyxus_palette's
 * ruling stands verbatim: "red stays error, green stays ok, magma stays
 * destroy-and-record -- in every app, whatever its accent." So:
 *
 *     GLACIER   what a thing IS        selection, focus, progress
 *     PLUM      the app's own voice    section heads, secondary emphasis
 *     GOLD      worth a glance         pending, unsaved, warning
 *     MAGMA     this matters           destructive, over-threshold
 *
 * ⚠ GOLD IS A POINT OF LIGHT, NEVER A FILLED AREA — this file's own header
 * says so, and the rule is why gold appears below only as type, a 2 px
 * edge, or a pip. A filled gold panel is the construction paper the header
 * warns about.
 *
 * ⚠ AND THE ACCENT IS NEVER A SOLID BLOCK. Every coloured ground here is
 * an alpha wash over the material, so `glass_stack()`'s five layers still
 * read through it. That is the same distinction audit item 23 draws:
 * alpha means seam, solid means state.
 */

/* ── GLACIER · what a thing IS ──────────────────────────────────────── */
row:selected, list > row:selected, .card:selected,
row.activatable:selected {{
    background-color: {_rgba(GLACIER_PRIMARY, 0.13)}; /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 {GLACIER_PRIMARY}; /* finish 2026-09-08 */
}}
*:focus-visible, entry:focus-within, button:focus-visible {{
    outline: 1px solid {GLACIER_PRIMARY}; /* finish 2026-09-08 */
    outline-offset: -1px; /* finish 2026-09-08 */
}}
/* ⚠ NO progressbar RULE HERE, DELIBERATELY, AND THIS IS THE SECOND TIME
 * THE LESSON HAS BEEN PAID FOR. I first wrote
 *     progressbar > trough > progress {{ ...glacier gradient... }}
 * which is MORE SPECIFIC than `progressbar progress` below, so it silently
 * won — and what it beat is `_meter_fill()`, the pale-white-into-glacier
 * catch-light the owner pointed at and said "see how good that looks flows
 * together and its simple". The meter language was already right; a second
 * opinion about it could only make it worse. Removed before it shipped.
 *
 * `_meter_fill()` at the bottom of this sheet is the one declaration.
 * Anything wanting a meter uses `progressbar` or `levelbar` and inherits it.
 */
scale > trough > highlight {{
    background-image:
        linear-gradient(to bottom,
            rgba(251, 249, 250, 0.90) 0%, rgba(251, 249, 250, 0) 46%),
        linear-gradient(to right,
            rgba(225, 220, 225, 0.55) 0%, {GLACIER_PRIMARY} 100%);
}}
checkbutton:checked > check, radiobutton:checked > radio {{
    background-color: rgba(7, 6, 9, 0.50); /* finish 2026-09-08 */
    border-color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
    color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
}}

/* ── THE PALE, USED THE WAY THE VITALS WIDGET USES IT ────────────────
 * Owner, 2026-09-07, holding up the vitals widget: "see how good that
 * looks flows together and its simple" — then: "use a lot of that pale
 * white we use in widgets because that looks good with it glacier magma".
 *
 * What that widget actually does, read off `_meter_fill()` rather than
 * guessed: a PALE catch-light riding the head of a glacier body, over a
 * dark groove. Two rungs of one hue plus white — that is the whole trick,
 * and it is why it reads as simple rather than as four colours.
 *
 * ⚠ SO THE PALE IS A HIGHLIGHT, NOT A FILL. `#edf1ff` is canon text and
 * `GLASS_CROWN` is described in nyxus_palette as "light, never a hue".
 * Painting an area in it makes a grey slab; riding it along the TOP EDGE
 * of something is what makes glass look lit. Every rule below puts it on
 * an edge or a head, never in a body.
 */
.title, .display, .value {{ color: {WHITE_OFF}; }}
.card > .head, .panel > .head, .sectionhead {{
    box-shadow: inset 0 1px 0 {GLASS_CROWN};
}}
headerbar, .toolbar, .actionbar {{
    box-shadow: inset 0 1px 0 {GLASS_CROWN},
                inset 0 -1px 0 {_rgba(VOID, 0.55)};
}}
/* ⚠ GLASS_CROWN and GLASS_SHEEN are ALREADY `rgba(...)` strings, not
 * hexes — `_rgba()` parses hex and raised ValueError on them. Their alphas
 * are the widget's own and are not ours to vary, so they are used as-is
 * and the one gradient that genuinely needs a fading alpha states its
 * channels literally, from GLASS_CROWN's own 209/224/255. */
entry, spinbutton, textview {{
    box-shadow: none; /* finish 2026-09-08 */
}}
separator, .nyx-rule {{
    background-image: linear-gradient(to right,
        rgba(227, 222, 226, 0.00), rgba(227, 222, 226, 0.38),
        rgba(227, 222, 226, 0.00));
}}

/* ── the app's own voice. Was PLUM (a rose-purple). v1.0, Black from the Glass (owner, 2026-12-18): app chrome is white-only:
 *    a section head is told by its caps and tracking and wears the label tone (Theme.swaT2), a lit chip the words'
 *    white on a wash of that tone. ── */
.nyx-section, .section-head, .grouphead {{
    color: #c2bec3;
    letter-spacing: 0.10em;
}}
switch:checked {{
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    border-color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
}}
.pill.on, .chip.on, .tag {{
    background-color: rgba(194, 190, 195, 0.16);
    box-shadow: inset 0 1px 0 rgba(243, 238, 242, 0.24);
    color: {WHITE_OFF};
}}

/* ── GOLD · worth a glance. Type, edge and pip only. ─────────────────── */
.warn, .pending, .dirty, .unsaved {{ color: {GOLD_GLOW}; }}
.warn-edge, row.warn {{ box-shadow: inset 2px 0 0 {GOLD_GLOW}; }}

/* ── MAGMA · this matters ───────────────────────────────────────────── */
.critical, .overheat, .over-threshold {{ color: {MAGMA_GLOW}; }}
button.destructive-action {{
    background-image: none; /* finish 2026-09-08 */
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    border: 1px solid {_rgba(MAGMA_BASE, 0.65)}; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
    color: {MAGMA_GLOW};
}}
row.critical, .card.critical {{
    box-shadow: inset 2px 0 0 {MAGMA_GLOW},
                inset 0 1px 0 {_rgba(MAGMA_GLOW, 0.18)};
    background-color: {_rgba(MAGMA_BASE, 0.10)};
}}

/* ── buttons: ramps, never flat ──────────────────────────────────── */
button {{
    background: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    color: {WHITE_OFF};
    border: 1px solid rgba(124, 121, 125, 0.45); /* finish 2026-09-08 */
    border-radius: 12px; padding: 8px 16px;
    box-shadow: none; /* finish 2026-09-08 */
    text-shadow: none; /* finish 2026-09-08 */
    transition: background-image 140ms ease, box-shadow 140ms ease, border-color 140ms ease;
}}
button:hover {{
    border-color: {GLACIER_INTERACTIVE}; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}}
button:active {{ background-image: none; background-color: rgba(7, 6, 9, 0.50); }} /* finish 2026-09-08 */
button.primary {{
    background-image: none; /* finish 2026-09-08 */
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
    color: {GLACIER_PRIMARY}; font-weight: 700; /* finish 2026-09-08 */
    border: 1px solid {GLACIER_PRIMARY}; border-radius: 12px; padding: 8px 18px; /* finish 2026-09-08 */
    transition: background-image 140ms ease, box-shadow 140ms ease;
}}
button.primary:hover {{
    filter: none; /* finish 2026-09-08 */
    border-color: {GLACIER_INTERACTIVE}; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom,
        rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}}

button.accent-purple {{
    background-image: {_emissive(RAMP_INDIGO_UI)};
    box-shadow: {_bloom(INDIGO_GLOW)};
    color: {WHITE_OFF}; font-weight: 700;
    border: none; border-radius: 12px; padding: 8px 18px;
    transition: filter 140ms ease, box-shadow 140ms ease;
}}
button.accent-purple:hover {{
    filter: brightness(1.14);
    box-shadow: {_bloom(INDIGO_GLOW)}, 0 0 46px {_rgba(INDIGO_GLOW, 0.16)};
}}

/* A resting control edge "is STILL A SEAM" (`_tokens.edges.seams.idle
 * ._role`), so a ghost button rests on glacier[4] at alpha and lights to
 * glacier[5] -- one ladder, not a teal outline on hover. */
button.ghost {{
    background: transparent; color: {WHITE_OFF};
    border: 1px solid {WINE_SEAM}; border-radius: 12px; padding: 8px 16px;
    transition: border-color 140ms ease, background 140ms ease;
}}
button.ghost:hover {{ border-color: {GLACIER_PRIMARY}; background: {ELEVATED}; }}

button.danger {{
    background: transparent; color: {RED_FIXED};
    border: 1px solid {RED_FIXED}; border-radius: 12px; padding: 6px 14px;
}}
button.danger:hover {{ background: rgba(255, 45, 85, 0.12); }}

/* ── inputs ──────────────────────────────────────────────────────── */
entry, spinbutton, textview {{
    background: rgba(7, 6, 9, 0.34); color: {WHITE_OFF}; /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border: 1px solid rgba(124, 121, 125, 0.45); border-radius: 12px; /* finish 2026-09-08 */
    padding: 7px 12px; caret-color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}}
entry:hover, spinbutton:hover {{ border-color: {_rgba(GLACIER_INTERACTIVE, 0.45)}; }} /* finish 2026-09-08 */
entry:focus, spinbutton:focus, textview:focus,
entry:focus-within, spinbutton:focus-within, textview:focus-within {{
    border-color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
    outline: none; /* finish 2026-09-08 */
}}
entry placeholder {{ color: {GREY_TERTIARY}; }}

/* ── lists ───────────────────────────────────────────────────────── */
list, listview {{ background: transparent; }}
row {{ border-radius: 12px; padding: 4px 6px; }}
row:hover {{ background: rgba(244, 240, 244, 0.05); }} /* finish 2026-09-08 */
/* ON / selected = the ice wash, one rung, plus the 3 px ice bar. */
row:selected {{
    background-color: {_rgba(GLACIER_PRIMARY, 0.13)}; /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 {GLACIER_PRIMARY}; /* finish 2026-09-08 */
    color: {WHITE_OFF};
}}
row:selected image {{ color: {GLACIER_PRIMARY}; }} /* finish 2026-09-08 */
/* focus-visible = a 1px INNER ring in ice, never a 2px glow. */
*:focus-visible {{ outline: 1px solid {GLACIER_PRIMARY}; outline-offset: -1px; }} /* finish 2026-09-08 */

/* ── chips: gold appears only here, as a small point of light ────── */
.chip {{
    background: {ELEVATED}; color: {GREY_LIGHT};
    border: 1px solid {WINE_SEAM};
    border-radius: 999px; padding: 2px 10px; font-size: 11px;
}}
.chip.today  {{ border-color: {GOLD_GLOW}; color: {GOLD_GLOW}; }}
.chip.urgent {{ border-color: {RED_FIXED}; color: {RED_FIXED}; }}
.chip.done   {{ border-color: {GREEN_OK}; color: {GREEN_OK}; }}

/* ── switches / meters ───────────────────────────────────────────────
 * The reference capture's meters are "pale glacier fills in dark grooves",
 * and that is `shell/MeterRow.qml` exactly: a `Theme.shelfDeep` groove with
 * a void catch-shadow along its head, filled soften(glacier[5], 0.55) ->
 * glacier[5] with a glacier[6] catch-light on top.
 *
 * `progressbar progress` was `SWEEP_UI` -- azure through plum, a five-hue
 * ramp on the one element in an app that is most often read next to a
 * widget showing the SAME quantity in ice. Both now read as one build.
 * `levelbar` keeps its semantic low/high rungs: those report a STATE, and
 * state is the one thing allowed a second hue. */
switch:checked {{
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    background-image: none; /* finish 2026-09-08 */
    border-color: {GLACIER_PRIMARY}; /* finish 2026-09-08 */
}}
switch:checked > slider {{ background-color: {WHITE_OFF}; }} /* finish 2026-09-08 */
progressbar trough, levelbar trough {{{_meter_groove()}}}
progressbar progress, levelbar block.filled {{{_meter_usage()}}}
/* The two loaded bands. A class, because CSS cannot read a fraction --
 * `meter_band(bar, pct)` sets it and `load_band()` in nyxus_palette owns the
 * 60 / 85 thresholds, so the GTK meter and `CellMeter.qml` cannot answer "is
 * this hot" differently. */
progressbar.busy progress,
levelbar.busy block.filled {{{_meter_fill(LOAD_BUSY, LOAD_BUSY_PEAK)}}}
progressbar.hot progress,
levelbar.hot block.filled {{{_meter_fill(LOAD_HOT, LOAD_HOT_PEAK)}}}
levelbar block.low  {{ background-color: {YELLOW_FIXED}; border-radius: 999px; }}
levelbar block.high,
levelbar block.full {{ background-color: {GREEN_OK}; border-radius: 999px; }}

/* ⚠ No `scrollbar slider` rule lives here, and that is deliberate.
 *
 * This file used to carry `scrollbar slider {{ background: {{INDIGO}};
 * border-radius: 999px; min-width: 6px; }}`, which broke in two ways once
 * this sheet was raised to USER + 1 and started winning over nyxus_chrome:
 *
 * 1. Adwaita gives a slider a 6 px transparent border on each side, and GTK
 *    reads min-width as the visual size PLUS both borders. Declaring
 *    `min-width: 6px` without also declaring the border asks for 6 - 12 =
 *    -6 px, so GTK refused to draw the slider at all and every app logged
 *    "reported min width -6, but sizes must be >= 0". Measured 2026-08-11:
 *    chrome's sheet alone is clean, this sheet alone reproduces it.
 * 2. It split the build's one scrollbar in two -- indigo pills inside every
 *    app, plum rungs on the desktop -- which is the exact "everything looks
 *    different" complaint nyxus_chrome's scrollbar comment was written to
 *    settle.
 *
 * nyxus_chrome holds the single definition, it does the border arithmetic
 * (12 - 2 - 2 = the 8 px bar intended), and it matches gtk.css. Leave it
 * there. If the scrollbar needs to change, change it in that one place. */
"""


# ══════════════════════════════════════════════════════════════════════════
# THE CONTROL VOCABULARY — what lanes 2-6 apply
# ══════════════════════════════════════════════════════════════════════════
#
# Brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md` sec.4 and sec.7.4.
#
# The measured gap, and it is the whole of the owner's complaint: MOST APPS
# HAVE EXACTLY ONE BUTTON STYLE. Selected does not differ from unselected, a
# count chip is the same weight as the value beside it, and keyboard focus is
# invisible. `43.png` is a window full of identical dark rectangles.
#
# ⚠ THERE IS NOTHING IN THE WIDGETS TO COPY FOR THIS, AND sec.7.4 SAYS SO
# OUTRIGHT: `WidgetChip` has no latched state at all -- only hover, and hover
# raises the ALPHA OF THE SAME RUNG (seam 0.55 -> 0.85). So the selected state
# is built from the palette rather than transcribed, and it follows the
# widgets' PRINCIPLE instead of their pixels:
#
#     A STATE IS A LAYER ON THE MATERIAL, NEVER A REPLACEMENT FOR IT, AND A
#     STATE CHANGE MOVES ALPHA ALONG ONE LADDER, NOT ACROSS HUES.
#
# ⚠ ORDERING IS LOad-BEARING IN THIS BLOCK. `:hover` counts as a class in CSS
# specificity, so `.nyx-seg > button:hover` and `.nyx-seg > button:checked`
# tie -- and a tie is broken by SOURCE ORDER. Every hover rule therefore comes
# BEFORE its selected rule, so hovering a selected pill does not strip the
# fill off it. The alternative was `:not(:checked):not(.selected)` on every
# hover selector, which is more fragile and harder to read.
#
# ⚠ AND NO RULE HERE TOUCHES `progressbar`. See the meter's own comment.

CONTROLS_CSS = f"""
/* ── 1 · QUIET — unselected, and unmistakably still a control ────────
 * `45.png`'s three identical dark pills are the defect. A quiet control is
 * LOW CONTRAST, not INVISIBLE: it keeps a seam, a sheen along its head and
 * secondary type, so it reads as a thing you can press. */
button.quiet, .nyx-pill {{
    background-color: transparent;
    background-image: none;
    color: {GREY_MID};
    border: 1px solid {CARD_RULE};
    border-radius: 999px;
    padding: 5px 14px;
    box-shadow: inset 0 1px 0 {GLASS_SHEEN};
    transition: border-color 140ms ease, background-color 140ms ease,
                color 140ms ease;
}}

/* ── 2 · SEGMENTED SELECTOR — `46.png`, `48.png`, `49.png` ───────────
 * The GROOVE is the container and the members are borderless inside it, so
 * the group reads as one object with a lit member rather than as N pills
 * that happen to touch. Same construction as the meter's track: shelfDeep
 * with a 4 px well along its head, in PIXELS, not a fraction. */
.nyx-seg {{
    background-color: {SHELF_DEEP};
    background-image: linear-gradient(to bottom,
        {_rgba(VOID, 0.55)} 0%, {_rgba(VOID, 0.0)} 100%);
    background-size: 100% {METER_WELL}px;
    background-position: 0 0;
    background-repeat: no-repeat;
    border: 1px solid {CARD_RULE};
    border-radius: 999px;
    padding: 3px;
}}
.nyx-seg > button {{
    background-color: transparent;
    background-image: none;
    border: none;
    border-radius: 999px;
    padding: 4px 16px;
    margin: 0;
    color: {GREY_MID};
    box-shadow: none;
    transition: background-color 140ms ease, color 140ms ease;
}}

/* ── 3 · COUNT CHIPS — `47.png`'s `10.3 MiB total` ──────────────────
 * OUTLINED and MUTED, mono, one size down. The hierarchy sec.6 item 3 asks
 * for is three different things, not three greys: the label is UI type at
 * secondary, the value is mono at the glacier rung, the chip is an outline
 * at the dim rung. `.chip` above keeps its filled `ELEVATED` ground; this is
 * the outlined form and they are different objects on purpose. */
.nyx-count {{
    background-color: transparent;
    background-image: none;
    border: 1px solid {CARD_RULE};
    border-radius: 999px;
    padding: 0 8px;
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: {SIZE_CAPTION};
    color: {GREY_TERTIARY};
}}
.nyx-count.on   {{ border-color: {WINE_SEAM}; color: {GLACIER_PRIMARY}; }}
.nyx-count.busy {{ border-color: {_rgba(LOAD_BUSY, 0.55)}; color: {LOAD_BUSY}; }}
.nyx-count.hot  {{ border-color: {_rgba(LOAD_HOT, 0.55)};  color: {LOAD_HOT}; }}

/* ── 4 · SPINNER +/- — `44.png` ─────────────────────────────────────
 * "Plain dark rounded rectangles" is the complaint. A pressable control is
 * LIT ALONG ITS HEAD and goes DARK AND INSET when it is pressed -- the crown
 * going out is the whole of the press. `spinbutton > button` is included so
 * a stock GtkSpinButton gets it with no app edit at all. */
.nyx-spin {{
    background-color: {SHELF_DEEP};
    border: 1px solid {CARD_RULE};
    border-radius: 14px;
    padding: 3px;
}}
.nyx-spin button, button.spin, spinbutton > button {{
    min-width: 34px;
    min-height: 26px;
    padding: 0;
    margin: 0;
    border: 1px solid {CARD_RULE};
    border-radius: 10px;
    background-color: {ELEVATED};
    background-image: linear-gradient(to bottom,
        {_rgba(GLACIER_PEAK, 0.22)} 0%, {_rgba(GLACIER_PEAK, 0.0)} 46%);
    box-shadow: inset 0 1px 0 {_rgba(GLACIER_PEAK, 0.34)};
    color: {GLACIER_PRIMARY};
    font-weight: 700;
    transition: background-color 90ms ease, box-shadow 90ms ease;
}}
.nyx-spin button:active, button.spin:active, spinbutton > button:active {{
    background-color: {SHELF_DEEP};
    background-image: none;
    box-shadow: inset 0 2px 4px {_rgba(VOID, 0.65)};
    color: {GLACIER_PEAK};
}}

/* ── 5 · TOOLBAR ITEM — `48.png` ────────────────────────────────────
 * A toolbar of twelve equally-weighted buttons is a toolbar with no
 * hierarchy. This is the LIGHTEST rung: no ground and no seam until it is
 * touched. Depth in a group is three rungs and no more --
 *     .nyx-toolbtn  <  button.quiet / .nyx-pill  <  button  <  button.primary
 * -- which is the ladder Calculator's digits / operators / equals wants. */
.nyx-toolbtn {{
    background-color: transparent;
    background-image: none;
    border: 1px solid transparent;
    border-radius: 10px;
    padding: 4px 10px;
    color: {GREY_MID};
    box-shadow: none;
    transition: background-color 140ms ease, border-color 140ms ease;
}}

/* ── 6 · HOVER — the alpha of one rung, never a second hue ──────────
 * `Widgets.qml:587-595`: the seam stays glacier[4] and only its alpha moves.
 * MUST stay above the selected block; see this section's header. */
button.quiet:hover, .nyx-pill:hover, .nyx-seg > button:hover,
.nyx-toolbtn:hover, .nyx-count:hover,
.nyx-spin button:hover, button.spin:hover, spinbutton > button:hover {{
    background-color: {_rgba(GLACIER_HAIRLINE, 0.16)};
    border-color: {_rgba(GLACIER_HAIRLINE, 0.85)};
    color: {WHITE_OFF};
}}

/* ── 7 · SELECTED / ACTIVE — `49.png` `ALL 732`, `46.png` `Alarms` ──
 *
 * ⚠ THIS BLOCK POURED A SOLID GLACIER FILL WITH VOID TYPE ON IT, AND THAT
 * WAS WRONG IN THE ONE DIRECTION THE OWNER HAS ALREADY REJECTED TODAY.
 * Corrected 2026-09-07 by the seat that owns `49.png`, after the same fill
 * shipped to a capture on Clock's Alarms tab and read as the most saturated
 * object on the screen.
 *
 * Three reasons, and the first one settles it on its own:
 *
 *   1. THE REFERENCE SCREENSHOT DISAGREES. `49.png` is the picture the
 *      owner sent OF A CORRECT SELECTED STATE. `ALL 732` in it is a DARK
 *      pill with a glacier ring and glacier type — the same near-black
 *      material as its three neighbours, lit rather than replaced. It is
 *      not a bright cyan lozenge and never was. This block described the
 *      screenshot it cites and then built the opposite of it.
 *   2. sec.7.4 SAYS THERE IS NOTHING TO POUR. `WidgetChip` has no latched
 *      state at all; its hover raises the seam's ALPHA 0.45 -> 0.85 and
 *      moves nothing else. A solid fill is not a louder version of that,
 *      it is a different construction.
 *   3. THE STANDING RULE, WHICH THIS IS A SCALE-MODEL OF: if it is a
 *      SURFACE it is near-black. A selected pill's body is a surface. The
 *      day's whole lesson was that a coloured wash used as a surface is
 *      the defect — the ground pass proved it at window scale, and a
 *      poured fill is the same error at control scale.
 *
 * So the state is a LAYER: a low-alpha glacier wash over whatever material
 * the control already has, the pale catch-light the meter capsules carry,
 * and the seam taken to the top of its own ladder. The type stays glacier
 * and stays legible. Selected is unmistakable AND quiet — those are only in
 * tension if the state is built as a fill.
 *
 * The list is long because it has to beat section 6 at equal specificity in
 * every combination a lane might write -- `.selected` and `:checked`, on a
 * bare button, a quiet one, a pill, a segment member or a toolbar item. */
button.selected, button:checked, button.on,
button.quiet.selected, button.quiet:checked, button.quiet.on,
togglebutton:checked, togglebutton.selected, togglebutton.on,
.nyx-pill.selected, .nyx-pill:checked, .nyx-pill.on,
.nyx-seg > button.selected, .nyx-seg > button:checked, .nyx-seg > button.on,
.nyx-toolbtn.selected, .nyx-toolbtn:checked, .nyx-toolbtn.on {{
    /* transparent, not a colour: the layers below ride ON the material the
     * control already wears instead of deleting it. */
    background-color: transparent;
    background-image:
        linear-gradient(to bottom,
            {_rgba(GLACIER_PEAK, 0.22)} 0%, {_rgba(GLACIER_PEAK, 0.0)} 46%),
        linear-gradient(to bottom,
            {_rgba(GLACIER_PRIMARY, 0.16)} 0%,
            {_rgba(GLACIER_PRIMARY, 0.07)} 100%);
    color: {GLACIER_PEAK};
    /* The seam at the TOP OF ITS OWN LADDER — the same 0.85 WidgetChip
     * reaches on hover. The rung does not change; only the alpha does. */
    border: 1px solid {_rgba(GLACIER_PRIMARY, 0.85)};
    border-radius: 999px;
    font-weight: 700;
    box-shadow: inset 0 1px 0 {_rgba(GLACIER_PEAK, 0.20)};
}}
button.selected label, button:checked label, button.on label,
.nyx-pill.selected label, .nyx-pill.on label,
.nyx-seg > button:checked label, .nyx-seg > button.on label,
.nyx-toolbtn:checked label, .nyx-toolbtn.on label {{
    color: {GLACIER_PEAK};
}}
/* Hover ON a selected control is MORE LIGHT, not another colour. */
button.selected:hover, button:checked:hover, button.on:hover,
.nyx-pill.selected:hover, .nyx-pill.on:hover,
.nyx-seg > button:checked:hover, .nyx-seg > button.on:hover,
.nyx-toolbtn:checked:hover, .nyx-toolbtn.on:hover {{
    border-color: {GLACIER_PEAK};
}}
/* A count riding inside a selected pill -- `49.png` `ALL 732`. It climbs
 * with the pill: same rung, more alpha. It does NOT invert onto the void —
 * that was the old poured fill's consequence, and with the fill gone there
 * is no bright ground to invert against. */
button.selected .nyx-count, button:checked .nyx-count,
button.on .nyx-count, .nyx-pill.on .nyx-count,
.nyx-pill.selected .nyx-count, .nyx-seg > button:checked .nyx-count,
.nyx-seg > button.on .nyx-count {{
    border-color: {_rgba(GLACIER_PRIMARY, 0.55)};
    color: {GLACIER_PRIMARY};
}}

/* ── 8 · FOCUS-VISIBLE — the keyboard gets a state too ──────────────
 * A 2 px OUTER ring at the peak rung, offset 2 px so it clears the glacier
 * fill of a selected control instead of vanishing into it. The sheet already
 * carries a global `*:focus-visible`; these restate it at the offset these
 * shapes need. */
button.quiet:focus-visible, .nyx-pill:focus-visible,
.nyx-seg > button:focus-visible, .nyx-count:focus-visible,
.nyx-toolbtn:focus-visible, .nyx-spin button:focus-visible,
button.spin:focus-visible, spinbutton > button:focus-visible {{
    outline: 2px solid {GLACIER_PEAK};
    outline-offset: 2px;
}}

/* ── 9 · CRITICAL — magma, and ONLY where it means it ───────────────
 * nyxus_palette's standing ruling: magma is destroy-and-record, in every app,
 * whatever its accent. It is not a decoration and it is not "the warm one".
 * Resting it is an OUTLINE over a wash so the material still reads through;
 * only the latched state is a fill, because that is the one moment the
 * control is claiming the window. */
button.critical, .nyx-pill.critical {{
    background-color: transparent;
    background-image: linear-gradient(to bottom,
        {_rgba(MAGMA_GLOW, 0.16)} 0%, {_rgba(MAGMA_BASE, 0.26)} 100%);
    border: 1px solid {_rgba(MAGMA_GLOW, 0.55)};
    border-radius: 999px;
    padding: 5px 14px;
    color: {MAGMA_GLOW};
}}
button.critical:hover, .nyx-pill.critical:hover {{
    background-image: linear-gradient(to bottom,
        {_rgba(MAGMA_GLOW, 0.26)} 0%, {_rgba(MAGMA_BASE, 0.38)} 100%);
    border-color: {MAGMA_GLOW};
    color: {MAGMA_PEAK};
}}
button.critical:checked, button.critical.selected,
.nyx-pill.critical.selected, .nyx-pill.critical:checked {{
    background-color: {MAGMA_GLOW};
    background-image: linear-gradient(to bottom,
        {_rgba(MAGMA_PEAK, 0.72)} 0%, {_rgba(MAGMA_PEAK, 0.0)} 34%);
    border-color: {MAGMA_PEAK};
    color: {VOID};
}}

/* ── 10 · THE ROW, as the vitals widget writes it — brief sec.7.3 ───
 * `50.png` is three type roles on one line and that is what makes it read.
 * Sizes are the widget's own tokens, not new numbers.
 *
 * ⚠ `.nyx-rowvalue` is GLACIER, `.nyx-readout` is PALE. They are different
 * roles: a meter's percentage is an identity ("what this is"), a throughput
 * or a clock is a reading. sec.7.3 lists them separately and the vitals
 * widget uses both, one above the other. */
.nyx-rowlabel {{
    font-family: "{FONT_UI}";
    font-size: {SIZE_CAPTION};
    color: {GREY_MID};
}}
.nyx-rowvalue {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: {SIZE_MICRO};
    color: {GLACIER_PRIMARY};
}}
.nyx-rowvalue.busy {{ color: {LOAD_BUSY}; }}
.nyx-rowvalue.hot  {{ color: {MAGMA_PEAK}; }}
.nyx-readout {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: {SIZE_MICRO};
    color: {WHITE_OFF};
}}
/* The resting green of `50.png`'s network name. sec.7.6: it had no
 * Python name until today, so no app could reach it. */
.nyx-ok {{ color: {GREEN_DIM}; }}
"""

# ── THE SHORT NAMES, AND WHY THEY ARE DERIVED RATHER THAN WRITTEN ─────────
#
# Measured 2026-09-07 by `scripts/verify-widget-match.sh`: 28 apps retype
# between 10 and 24 distinct hexes each (Control 24, Weather 21, Calendar 21,
# Sysmon 20, Terminal 19). An earlier audit called this "two apps hardcode".
# It is essentially all of them.
#
# That number is what decides the shape of this vocabulary rather than my
# taste in names. Five lanes are about to rewrite ~30 files against it, and
#
#     IF ADOPTING A CLASS IS MORE WORK THAN TYPING A HEX, IT WILL NOT BE
#     ADOPTED, AND WE COME BACK HERE.
#
# So every class answers to a short name as well: `.pill`, `.seg`, `.count`,
# `.spin`, `.toolbtn`, `.label`, `.rowvalue`, `.readout`, `.ok`.
#
# ⚠ DERIVED BY PREFIX STRIP, NOT RETYPED. The alias sheet IS this sheet with
# `.nyx-` removed from the names below, so the long and short forms cannot
# disagree about a declaration, and a rule added to one is in the other with
# no second edit. Retyping them is how `13ua`'s one blanket sentence ended up
# covering two opposite truths in a single working day.
#
# ⚠ ONE DELIBERATE COLLISION, DISCLOSED. `.pill.on` ALREADY MEANS SOMETHING:
# the semantic layer above gives `.pill.on, .chip.on, .tag` a PLUM wash. The
# alias sheet loads after it, so on a `.pill` the glacier selected state now
# wins. That is the intended outcome — `49.png`'s selected `ALL 732` is
# glacier, not plum — but it is a silent change of meaning for any app already
# wearing `.pill.on`, and a silent change nobody wrote down is the thing this
# repository keeps getting burned by. `.chip.on` and `.tag` are untouched.
#
# ⚠ `.value` IS NOT ALIASED ONTO `.nyx-rowvalue`. `.value` already exists in
# the pale block and resolves to `WHITE_OFF`; that is the READOUT role (a
# clock, a throughput). `.nyx-rowvalue` is GLACIER, the identity role (a
# meter's percentage). Brief sec.7.3 lists them as two rows and `50.png` uses
# both, one above the other, so collapsing them would delete a distinction the
# reference design makes.
_ALIASES = (
    ("nyx-pill", "pill"),
    ("nyx-seg", "seg"),
    ("nyx-count", "count"),
    ("nyx-spin", "spin"),
    ("nyx-toolbtn", "toolbtn"),
    ("nyx-rowlabel", "label"),
    ("nyx-rowvalue", "rowvalue"),
    ("nyx-readout", "readout"),
    ("nyx-ok", "ok"),
)

CONTROLS_ALIAS_CSS = CONTROLS_CSS
for _long, _short in _ALIASES:
    CONTROLS_ALIAS_CSS = CONTROLS_ALIAS_CSS.replace("." + _long, "." + _short)

GLASS_CSS = GLASS_CSS + CONTROLS_CSS + CONTROLS_ALIAS_CSS


# ── THE BOARD'S WINE LINE, SAID LAST (T-0218, the owner's look of 2026-12-24) ──
# The glass first, exactly as built; then the wine line round a card, matte.
# The shell draws it with BoardFrame.qml; this is the same card for the GTK
# tools: no sheen, no lit head, no body of its own over the window's glass,
# one hairline in the wine, and a meter that runs from the wine into copper.
#
# It is a sheet of its own on a rung above the tools' own sheets (the highest
# of those is USER + 3), because a plate is drawn in three shared places and in
# most tools' own style too, and in GTK the higher rung wins whatever the
# selector weighs. It says nothing about size, type or spacing, and nothing
# about a state: a chosen card, a hot meter and a destructive button keep the
# edge and the colour that tell it.
BOARD_PRIORITY_STEP = 4
_BOARD_CARDS = (
    ".card, .nyx-card, .nyx-panel, .nyx-frosted, .nyx-hero, frame, .boxed-list, "
    ".toolbar-card, .nyx-panel-ground, .nyx-field-host .nyx-panel-ground, "
    ".acct-bundle, .bk-well, .clip-plate, .clip-row, .deck-well, .editor-pane, .preview-pane, "
    ".nyx-plate, .rem-plate, .rem-rowlist, .updater-list, .updater-detail")
_BOARD_HEADS = (
    ".nyx-masthead, .acct-masthead, .clip-mast, .rem-mast, .np-mast, "
    ".updater-masthead, .np-tools, .nyx-toolbar, .nyx-undobar, headerbar, .titlebar")
BOARD_CSS = f"""
{_BOARD_CARDS} {{
    background-color: rgba(7, 6, 9, 0.30);
    background-image: none;
    border: 1px solid {WINE_SEAM};
    box-shadow: none;
}}
.nyx-card:hover, .card:hover, .clip-row:hover {{
    background-color: rgba(244, 240, 244, 0.04);
    border-color: {_rgba("#9d3a6f", 0.90)};
}}
.card.selected, .nyx-card.selected, .clip-row:selected {{ border-color: {GLACIER_PEAK}; }}
/* a list inside a card is the card's own table: one line round both */
.nyx-panel-ground .boxed-list, .nyx-panel-ground .nyx-rowlist, .nyx-panel-ground frame,
.nyx-card frame, .bk-panel, .bk-panel .boxed-list, .rem-rowlist .nyx-plate, .updater-list .nyx-plate, .drop-deck, .drop-empty,
.editor-pane textview text, .preview-pane textview text {{
    background-color: transparent;
    background-image: none;
    border-color: transparent;
    box-shadow: none;
}}
.nyx-rowlist > row, .boxed-list > row {{
    background-color: transparent;
    background-image: none;
    border-bottom: 1px solid {_rgba(WINE_LINE, 0.42)};
}}
.nyx-rowlist > row:last-child, .boxed-list > row:last-child {{ border-bottom-color: transparent; }}
.nyx-rowlist > row:hover, .boxed-list > row:hover {{ background-color: rgba(244, 240, 244, 0.05); }}
.nyx-rowlist > row:selected, .boxed-list > row:selected {{ background-color: rgba(244, 240, 244, 0.08); }}
/* the head of a window: the window's glass goes on under it, with the line at its foot */
{_BOARD_HEADS} {{
    background-color: transparent;
    background-image: none;
    border-top-color: transparent;
    border-bottom: 1px solid {WINE_SEAM};
    box-shadow: none;
}}
.headrule {{ background-image: none; background-color: {WINE_SEAM}; min-height: 1px; }}
.nyx-rule {{ background-color: {WINE_SEAM}; }}
.nyx-pill, .nyx-seg, .np-tool, .np-tool.np-primary, .np-tool:checked {{ background-image: none; box-shadow: none; }}
.bk-well, .deck-well, .rem-rowlist, .updater-list {{ border-radius: 14px; }}
paned > separator {{ background-color: {WINE_SEAM}; background-image: none; }}
progressbar > trough, levelbar > trough {{ background-color: {_rgba(METER_WINE, 0.45)}; background-image: none; box-shadow: none; }}
.nyx-seg-on {{ background-color: rgba(244, 240, 244, 0.12); }}
progressbar:not(.busy):not(.hot) > trough > progress,
levelbar:not(.busy):not(.hot) > trough > block.filled {{
    {_meter_usage()}
}}
"""
_board_displays: set = set()


def wear_board(display) -> bool:
    """Put `BOARD_CSS` on this display, once. Never raises: a tool without it still opens."""
    try:
        from gi.repository import Gtk
        if id(display) in _board_displays:
            return True
        provider = Gtk.CssProvider()
        provider.load_from_data(BOARD_CSS.encode())
        Gtk.StyleContext.add_provider_for_display(
            display, provider,
            Gtk.STYLE_PROVIDER_PRIORITY_USER + BOARD_PRIORITY_STEP)
        _board_displays.add(id(display))
        return True
    except Exception:                                    # pragma: no cover
        return False


def meter_band(bar, pct: float, *, banded: bool = True,
               hot: bool = False) -> str:
    """Put the load band on a GtkProgressBar or GtkLevelBar. Returns its name.

        pb.set_fraction(v / 100.0)
        nyxus_glass.meter_band(pb, v)

    CSS cannot read a widget's fraction, so the band has to arrive as a class.
    The THRESHOLDS are not restated here -- `nyxus_palette.load_band()` owns
    them, the same function `shell/CellMeter.qml` mirrors, so the GTK meter and
    the widget meter cannot answer "is this hot" differently.

    `banded=False` is for a scale that is not a load: battery is the standing
    example, where 95% is good and 8% is the emergency, so colouring it by
    magnitude states the rule backwards.
    """
    fill, _peak = load_band(pct, banded=banded, hot=hot)
    name = "hot" if fill == LOAD_HOT else ("busy" if fill == LOAD_BUSY
                                           else "calm")
    for cls in ("busy", "hot"):
        try:
            bar.remove_css_class(cls)
        except Exception:                                # pragma: no cover
            pass
    if name != "calm":
        bar.add_css_class(name)
    return name


# ⚠ `cell_meter()` WAS HERE AND HAS BEEN REMOVED, 2026-09-07, in the same
# reversal as the capsules above. It was a GtkProgressBar drop-in that drew
# through `nyxus_cells.cell_bar()`, and it was a faithful mirror of a widget
# THE OWNER DOES NOT HAVE. Shipping it would have put a second, different
# meter in the build for lanes to choose between, which is the "four rival
# grounds" mistake at instrument scale.
#
# `nyxus_cells.py` itself is untouched and still correct: Monitor and Control
# draw counted cells on purpose, and that is their own design decision rather
# than a claim about the vitals widget.

def apply_glass(window, extra_css: str = "") -> None:
    """Attach the shared stylesheet (plus any app-specific rules) to a window."""
    import gi
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gtk

    provider = Gtk.CssProvider()
    provider.load_from_data((GLASS_CSS + "\n" + extra_css).encode())
    # ⚠ Priority matters more than it looks. This used to load at
    # PRIORITY_APPLICATION (600) while nyxus_chrome loads its global sheet at
    # PRIORITY_USER (800) and says so out loud: "overrides each app's own".
    # So every rule in this file lost. The ramps on .primary and
    # .accent-purple, the 42px .result, the .key sizing — all of it was
    # being flattened into chrome's generic dark button, which is why the
    # apps looked basic and unthemed when the owner opened them on
    # 2026-08-11 and said so.
    #
    # Glass IS the material language (owner ruling, 2026-08-05: "make sure
    # everything gets this glass look, apps and all"). Chrome is the shared
    # frame around it. So the material wins: USER + 1.
    Gtk.StyleContext.add_provider_for_display(
        window.get_display(), provider,
        Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
    wear_board(window.get_display())


def head_rule():
    """The 2px sweep every NYXUS window wears at the top."""
    import gi
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gtk

    b = Gtk.Box()
    b.add_css_class("headrule")
    return b
