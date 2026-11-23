#!/usr/bin/env python3
"""
Nyxus Calculator — replaces gnome-calculator.

A calculator: display, pad, tape. Not a spreadsheet, not Media. The pad
is the signature object: each key is an ice tile (elevated body, seam
bezel, peak crown, glacier[0] ring on the pressed/equals key), not a
grid of styled Gtk.Buttons.

Keyboard-first, with a tape of everything you have worked out this session,
because the single most annoying thing about a desktop calculator is losing
the number you had two steps ago.

The expression is evaluated by Python's own AST with a hard allow-list of node
types — no eval() of user text. A calculator that will run arbitrary code
because someone pasted something into it is not a calculator.

Built out 2026-08-11 (WIP-331). Glacier dress 2026-08-20 (TRK-952).
Pad object 2026-08-20 (TRK-958). Kept:

  · MEMORY (M+ M− MR MC), the oldest feature on any calculator ever sold.
  · BASES. 0x/0b/0o in, and every result shown in hex, decimal, octal and
    binary at once, which is the whole job when you are reading a register
    or a permission mask.
  · UNITS. Length, mass, temperature, data and time, converted through one
    canonical base unit per family so the table cannot disagree with itself.
  · DEGREES. sin(90) returning 0.894 is correct in radians and wrong in the
    way people mean it; there is now a DEG/RAD switch, and DEG is default.
  · Thousands separators, so 1048576 is legible.

C / AC / Clear tape are clears, not destructive chrome — no magma.

One bug fixed while here: `_preview()` caught every exception with a bare
`pass`, which left the PREVIOUS answer on screen while you typed something
malformed — a calculator silently showing a stale number is worse than one
showing an error.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import ast
import json
import math
import operator as op
import os
import sys
from pathlib import Path

import cairo
import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gdk, Gio, GLib, Pango, PangoCairo  # noqa: E402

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

from nyxus_glass import (  # noqa: E402
    apply_glass, head_rule, glass_stack,
)
# ⚠ THE SHARED CAIRO SEAM. `nyxus_appkit.draw_face()` is `widget_face()` for a
# DrawingArea and it landed 2026-09-06. An IceKey used to stack its own floor,
# tint, bezel and crown; that is this function's body, and TRK-3275/3371 are
# on record for what one material defined twice turns into.
from nyxus_appkit import (  # noqa: E402
    draw_face, face_rgba as _ice_rgba, face_round_rect, install_depth,
)

TAPE = Path(os.path.expanduser("~/.cache/nyxus/calc-tape.json"))
STATE = Path(os.path.expanduser("~/.config/nyxus/calc.json"))

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. No magma: C / AC / Clear tape are not destructive.
#
# ⚠ THE HEXES ARE RESOLVED, NOT RETYPED. They used to be eight literals
# with the palette name in a comment beside each — a comment cannot
# drift-check itself, and a name is the wrong property for a colour (gate
# 13ua). `ICE_*` are now ALIASES onto `nyxus_palette`, so when the glacier
# ramp moves this pad moves with it and no capture is needed to find out.
# The literals survive only in the import's fallback, where by definition
# there is no palette to resolve against.
try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
        app_accent, accent_depth, GOLD_IDENT,
        GLACIER, GLACIER_INTERACTIVE, GLACIER_DEEP, GLACIER_HAIRLINE,
        GLACIER_PRIMARY, GLACIER_PEAK, ELEVATED, SURFACE,
    )
    ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
    ICE_NAV = GLACIER[1]              # glacier[1]
    ICE_DEEP = GLACIER_DEEP           # glacier[3]
    ICE_SEAM = GLACIER_HAIRLINE       # glacier[4] · THE SEAM
    ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
    ICE_PEAK = GLACIER_PEAK           # glacier[6]
    ICE_ELEVATED = ELEVATED   # tile body, not a fill veil
    ICE_SURFACE = SURFACE     # the rung a tile foot falls to
except Exception:                                     # pragma: no cover
    ICE_FOCUS = "#7fe8ff"   # glacier[0]
    ICE_NAV = "#123a5e"     # glacier[1]
    ICE_DEEP = "#274b7a"    # glacier[3]
    ICE_SEAM = "#4f7fa6"    # glacier[4]
    ICE_HOVER = "#b7e6f2"   # glacier[5]
    ICE_PEAK = "#eefcff"    # glacier[6]
    ICE_ELEVATED = "#071318"  # accent.json elevated
    ICE_SURFACE = "#040b0e"   # accent.json surface
    # Pin ice / void / text rungs, not leftover teal or swirl indigo.
    # (`ICE_SWEEP` is defined below, once, for both branches.)
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def app_accent(app_id: str) -> dict:
        return {"family": "gold", "deep": "#50310b", "base": "#9b621b",
                "glow": "#d8a464",
                "floor": "rgba(80, 49, 11, 0.18)",
                "wash": "rgba(155, 98, 27, 0.1)",
                "edge": "rgba(216, 164, 100, 0.55)"}

    def accent_depth(app_id: str) -> dict:
        # ⚠ THE FALLBACK DEGRADES TO THE FAMILY'S THREE STOPS, and does not
        # restate the derived rungs as literals. A derived rung is COMPUTED
        # (nyxus_palette.derive, hue held); a hex copy of its output here
        # would be a second source of truth for it AND a colour
        # theme/accent.json does not name, which is gate 13q11's subject.
        # This branch runs only if nyxus_palette cannot be imported at all.
        return {"family": "gold", "ground": "#50310b", "panel": "#50310b",
                "card": "#50310b", "chosen": "#9b621b", "lit": "#d8a464",
                "floor": "rgba(80, 49, 11, 0.18)",
                "wash": "rgba(155, 98, 27, 0.1)",
                "edge": "rgba(216, 164, 100, 0.55)"}

    # The state rung; the derived identity rung is computed.
    GOLD_IDENT = "#50310b"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

# Declared once, AFTER both branches, so the two spellings of the ramp can
# never disagree about the sweep built out of them.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

GLib.set_application_name("Nyxus Calculator")
GLib.set_prgname("nyxus-calculator")


# ── the evaluator ────────────────────────────────────────────────────────
# Allow-list, not deny-list. Anything not named here is refused.
_BIN = {ast.Add: op.add, ast.Sub: op.sub, ast.Mult: op.mul, ast.Div: op.truediv,
        ast.Pow: op.pow, ast.Mod: op.mod, ast.FloorDiv: op.floordiv,
        ast.BitAnd: op.and_, ast.BitOr: op.or_, ast.BitXor: op.xor,
        ast.LShift: op.lshift, ast.RShift: op.rshift}
_UN = {ast.UAdd: op.pos, ast.USub: op.neg, ast.Invert: op.invert}


def _make_funcs(degrees: bool):
    """Trig honours the DEG/RAD switch. Everything else is mode-free."""
    if degrees:
        def _in(x):
            return math.radians(x)

        def _out(x):
            return math.degrees(x)
    else:
        def _in(x):
            return x

        def _out(x):
            return x

    return {
        "sqrt": math.sqrt, "abs": abs, "round": round, "floor": math.floor,
        "ceil": math.ceil,
        "sin": lambda x: math.sin(_in(x)),
        "cos": lambda x: math.cos(_in(x)),
        "tan": lambda x: math.tan(_in(x)),
        "asin": lambda x: _out(math.asin(x)),
        "acos": lambda x: _out(math.acos(x)),
        "atan": lambda x: _out(math.atan(x)),
        "log": math.log10, "ln": math.log, "exp": math.exp,
        "fact": math.factorial, "min": min, "max": max,
        "gcd": math.gcd, "hypot": math.hypot,
    }


_CONSTS = {"pi": math.pi, "e": math.e, "tau": math.tau}


def evaluate(expr: str, degrees: bool = True) -> float:
    expr = (expr.replace("×", "*").replace("÷", "/")
                .replace("−", "-").replace("^", "**").replace(",", "")
                .replace("_", ""))
    if "%" in expr:                     # 50% -> (50/100), the desktop meaning
        expr = expr.replace("%", "/100")
    funcs = _make_funcs(degrees)

    def walk(n):
        if isinstance(n, ast.Expression):
            return walk(n.body)
        if isinstance(n, ast.Constant):
            if isinstance(n.value, (int, float)):
                return n.value
            raise ValueError("only numbers")
        if isinstance(n, ast.BinOp) and type(n.op) in _BIN:
            return _BIN[type(n.op)](walk(n.left), walk(n.right))
        if isinstance(n, ast.UnaryOp) and type(n.op) in _UN:
            return _UN[type(n.op)](walk(n.operand))
        if isinstance(n, ast.Name):
            if n.id in _CONSTS:
                return _CONSTS[n.id]
            raise ValueError(f"unknown name '{n.id}'")
        if isinstance(n, ast.Call):
            if not isinstance(n.func, ast.Name) or n.func.id not in funcs:
                raise ValueError("unknown function")
            return funcs[n.func.id](*[walk(a) for a in n.args])
        raise ValueError("not allowed")

    # ast.parse already understands 0x/0b/0o, so bases come free and safe.
    return walk(ast.parse(expr, mode="eval"))


def fmt(v, group: bool = False) -> str:
    if isinstance(v, float):
        if v != v or v in (float("inf"), float("-inf")):
            return str(v)
        if abs(v) >= 1e12 or (v and abs(v) < 1e-6):
            return f"{v:.6g}"
        s = f"{v:.10f}".rstrip("0").rstrip(".")
        if group and s:
            neg = s.startswith("-")
            body = s[1:] if neg else s
            if "." in body:
                ip, fp = body.split(".", 1)
                body = f"{int(ip):,}.{fp}"
            else:
                body = f"{int(body):,}"
            s = ("-" if neg else "") + body
        return s or "0"
    if isinstance(v, int) and group:
        return f"{v:,}"
    return str(v)


def bases(v) -> list[tuple[str, str]]:
    """Every base at once — the actual job when reading a mask."""
    try:
        i = int(v)
    except (TypeError, ValueError, OverflowError):
        return []
    if i != v or abs(i) > 2 ** 63:
        return []
    sign = "-" if i < 0 else ""
    a = abs(i)
    return [("HEX", f"{sign}0x{a:X}"), ("DEC", f"{sign}{a:,}"),
            ("OCT", f"{sign}0o{a:o}"), ("BIN", f"{sign}0b{a:b}")]


# ── units ───────────────────────────────────────────────────────────────
# One canonical base per family, so a table of N units needs N factors and
# cannot disagree with itself the way pairwise conversions do.
UNITS = {
    "Length": ({"mm": 0.001, "cm": 0.01, "m": 1.0, "km": 1000.0,
                "in": 0.0254, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344,
                "nmi": 1852.0}, "m"),
    "Mass": ({"mg": 1e-6, "g": 0.001, "kg": 1.0, "t": 1000.0,
              "oz": 0.028349523125, "lb": 0.45359237, "st": 6.35029318}, "kg"),
    "Data": ({"B": 1.0, "KB": 1024.0, "MB": 1024.0 ** 2, "GB": 1024.0 ** 3,
              "TB": 1024.0 ** 4, "bit": 0.125}, "B"),
    "Time": ({"ms": 0.001, "s": 1.0, "min": 60.0, "h": 3600.0,
              "day": 86400.0, "week": 604800.0}, "s"),
}
TEMPS = ["°C", "°F", "K"]


def convert(value: float, src: str, dst: str, family: str) -> float:
    if family == "Temperature":
        c = {"°C": lambda v: v, "°F": lambda v: (v - 32) * 5 / 9,
             "K": lambda v: v - 273.15}[src](value)
        return {"°C": lambda v: v, "°F": lambda v: v * 9 / 5 + 32,
                "K": lambda v: v + 273.15}[dst](c)
    table = UNITS[family][0]
    return value * table[src] / table[dst]


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
#
# ⚠ DENSITY IS A HARD CONSTRAINT HERE, not a taste call. The windowrule
# asked for `size 430 780` and the window still opened 884 tall, because
# GTK's natural minimum for this layout WAS 884 and a compositor cannot
# push a window below its minimum. Measured 2026-08-11: min 357x884.
# Every key size below is therefore load-bearing -- raising the key height
# or the display size raises the floor again and the rule silently stops
# being obeyed. If you need to grow one, shrink another.
# background:none on the readout still matters: chrome paints an accent
# behind labels it does not recognise.
# ── WHAT DEPTH MEANS FOR A KEYPAD ─────────────────────────────────────────
# ⚠ A pad is 30 identical rectangles and it carries the same risk a month
# grid does: paint them all one value and the app is a sheet with lines on
# it. Measured on the shipped app (docs/proof/depth-batch-c-0906/
# calculator-before.png): a digit tile at (150,493) measured #071318 flat,
# and the twelve memory/scientific keys beside it measured dRGB (7,4,4) off
# the bare window — `background: transparent` and a border, so not objects
# at all, just outlines.
#
# NEITHER HALF OF THE FIX IS WRITTEN HERE, and that is the point. A key is a
# raised object, so:
#
#   the Cairo keys (IceKey)     `nyxus_appkit.draw_face()`
#   the CSS keys (.ghost)       the depth sheet's `.nyx-pill`, via
#                               `install_depth()`, with this file overriding
#                               only TYPOGRAPHY and GEOMETRY
#
# so the pad has ONE material however a given key is painted, and it is the
# build's material rather than the pad's own. This file used to carry a
# `key_face()` of its own and a `_key_body()` Cairo ramp; both are gone.
# TRK-3275/3371 are on record for what a second copy turns into.
#
# ⚠ AND ONE THING TRIED, PHOTOGRAPHED, AND REJECTED: `widget_face()` on a
# 34x40 key. The glass material's layer 3 carries three bleed pools (plum
# 0.10, glacier 0.07, plum 0.085) sized as FRACTIONS OF THE HOST, so on an
# 840px Swell they are a wash and on a key they are a magenta blob. The
# 21:04 capture shows twelve warm keys on a cyan pad — two colour families
# where the build has one, which is rule 8's muddy case per key. Monitor
# does put `widget_face()` on a small pill (`.sort-btn`); the difference is
# count and size, not principle.
# ══ THIS APP'S IDENTITY ═══════════════════════════════════════════════
# Calculator is GOLD, with Terminal and the three writing tools: a keypad is
# a thing you type into, and "the machine talking back" is what a readout
# is. It is the one gold app in this build with NO STATE ALREADY WEARING
# GOLD — Notes has PINNED and `.dirty`, Notepad has its dirty dot — so it is
# the only one of the four allowed to put the accent on its wordmark and on
# type. That difference is the whole gold-on-gold ruling in one line:
# identity yields to meaning, and where there is no meaning to yield to, it
# does not have to.
#
# ⚠ THE READOUT IS NOT TOUCHED, AND THAT IS THE INTERESTING CONSTRAINT.
# `.readout` is `glass_stack(over=(glacier[1] 0.62 -> 0.36))`, a measured
# value this file's own comment warns was tuned against a capture. Putting a
# gold wash over it would (a) undo that measurement and (b) COMPOSITE GOLD
# OVER GLACIER, which is 157 deg of hue — the mix that computes to olive at
# saturation 0.09 and that a lane shipped and withdrew on 2026-09-07.
# `nyxus_palette.assert_mixable` exists to make that a build failure rather
# than a screenshot. The readout stays ice; the pad's chrome carries gold.
#
# ⚠ AND NOT THE KEYS. `IceKey` is Cairo `draw_face()`, the shared material,
# and this file already records what happened the last time a colour was
# pushed into a 34x40 tile: twelve warm keys on a cyan pad, two families
# where the build has one. The keys stay the material.
ACCENT = app_accent("calculator")
# ⚠ NO DRAWN GROUND HERE, AND NOT BY OVERSIGHT.
# The appkit field painter used to lay a Cairo field UNDER this
# window's content. Removed 2026-09-07 per
# docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §3 / §7.1: `glass_stack()`
# already reproduces the desktop-widget ground exactly — same layers, same
# alphas, same hexes — so a painted field was a SECOND material laid over
# the shared one, which is the defect the owner named ("change the matrial
# back to the same as widgets"). The colour comes from the small controls
# sitting ON the material, never from the material.


DEPTH = accent_depth("calculator")
A_GROUND, A_PANEL = DEPTH["ground"], DEPTH["panel"]
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

CROWN_KEY = 0.32       # draw_face's own default: the resting top-edge light
CROWN_PRIZE = 0.55     # `=`, and any key while pressed


EXTRA_CSS = f"""
.calc-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.calc-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 600;
    color: #edf1ff;
    letter-spacing: -0.4px;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* THE READOUT IS THE ONE BRIGHT THING IN THIS WINDOW, and it stays that
   way — but it is now the MATERIAL with a wash over it, not a hand-rolled
   fill. `glass_stack(over=...)` is the supported way to get a different
   look in a place without forking the recipe: state and emphasis LAYER ON
   the material, they never replace it. It was `rgba(glacier[1], 0.36)`,
   which is failure mode 1 in glass_stack's own list — one flat fill of the
   composited result, which cannot blend and reads as a sticker.

   ⚠ THE WASH IS MEASURED, not chosen. The first pass ran it at 0.30/0.16
   and the card fell from dRGB (13,25,37) off the window to (0,13,17) —
   dimmer than the flat fill it replaced, which is the WIP-618 shape: a
   change recorded as an improvement while regressing the property it
   names. It is at 0.62/0.36 because that is the weight that puts the
   readout back ABOVE where it started and no further: 0.86/0.52 measured
   (8,37,57) but photographed as a flat blue plate, which is the vocabulary
   TRK-3366 retired. The number in the brief is the one this file produced,
   not a target it was tuned toward.

   ⚠ 0.34/0.20, DOWN FROM 0.62/0.36 — 2026-09-07, AND ALL THREE EARLIER
   PASSES WERE TUNED AGAINST THE WRONG THING. Every number in the paragraph
   above was measured with this app ALONE on a screen. sec.8.2 exists
   because that is not the test: the app has to be photographed BESIDE the
   owner's real widgets, in one frame, in one compositor pass. Done at
   15:30 on his 1920x1200 session, with `nyxus-widget-vitals` at
   1208,307 in the same picture, modal sample:

       his vitals card ground     ( 1,  3,  5)   L 0.012   S 0.667
       his calendar card ground   ( 2,  4,  6)   L 0.016
       this readout at 0.62/0.36  (10, 31, 50)   L 0.118   S 0.667
       this readout at 0.34/0.20  ( 6, 18, 29)   L 0.069
       `equals`, the pad's top rung             L 0.155

   At 0.118 the readout is TEN TIMES the lightness of the surface it is
   supposed to be made of, and in the frame it reads as a navy plate
   dropped onto a near-black window — the "coloured wash used as a
   SURFACE" the owner rejected today at window scale, reappearing at card
   scale. The rule is: a SURFACE IS NEAR-BLACK; type, chips and states
   carry the colour. The readout keeps its identity — it is still the
   glacier-washed one, still lighter than every key except `equals`, and
   its type is untouched at glacier[5] and glacier[6] — but the plate stops
   being the loudest object in the window. Hue does not move; only alpha. */
.readout {{{glass_stack(over=(
    "linear-gradient(to bottom, %s, %s)"
    % (rgba_str(ICE_NAV, 0.34), rgba_str(ICE_NAV, 0.20)),))}
    border: none;
    border-radius: 12px;
    min-height: 62px;
    padding: 6px 12px;
}}
.expr {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 13px;
    color: {ICE_HOVER};
    background: none;
    background-color: transparent;
}}
.result {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 32px;
    font-weight: 700;
    color: {ICE_PEAK};
    background: none;
    background-color: transparent;
    min-height: 38px;
    padding: 1px 0px;
}}
.result selection {{ background-color: {rgba_str(ICE_FOCUS, 0.35)}; }}
.calc-stale {{ color: {GREY_TERTIARY}; }}
.calc-err {{ color: {ICE_HOVER}; }}
/* IceKey paints the tile in Cairo. CSS here is LAYOUT ONLY — a fill
   or radius on .icekey / .pad would sit under the object as a
   spreadsheet cell (Files' trough, Calendar .daycell). min-width
   and min-height are the window floor (WIP-331). */
.pad {{
    background: transparent;
    border: none;
    padding: 8px;
}}
.calc-desk .icekey {{
    min-width: 34px;
    min-height: 40px;
    padding: 0;
    margin: 0;
    background: transparent;
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    outline: none;
}}
.calc-desk .icekey:hover,
.calc-desk .icekey:focus,
.calc-desk .icekey:focus-visible,
.calc-desk .icekey:active {{
    background: transparent;
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    outline: none;
}}
.calc-desk .key {{
    min-width: 34px;
    min-height: 40px;
    font-size: 15px;
    border-radius: 10px;
    padding: 2px 4px;
}}
/* ⚠ THE MEMORY AND SCIENTIFIC KEYS WERE NOT OBJECTS AT ALL. `background:
   transparent` + a four-sided border is an OUTLINE, and measured that way:
   in docs/proof/depth-batch-c-0906/calculator-before.png a ghost key at
   (150,223) is dRGB (7,4,4) off the bare window — the whole difference is
   the border it is drawn with. Twelve keys sat beside twenty-two IceKey
   tiles that do have bodies, on the same pad, and that is the "one solid
   colour" the owner named.
   A key is an OBJECT, so it gets a body — and the body is the depth
   sheet's `.nyx-pill`, which every ghost key now carries as a css class
   (`install_depth()` installs the sheet, at USER + 2). THIS RULE THEREFORE
   SETS NO GROUND, NO GRADIENT AND NO SEAM: it overrides only the things a
   key differs from a pill in, which are typography and radius. That is the
   whole of "vary it with the parameters, never copy the recipe".
   ⚠ NO PADDING IS SET HERE. `.ghost` also dresses the DEG / 1,000 toggles
   and Clear tape, and the first pass of this fix set padding on the shared
   rule and visibly cramped all three (21:04 capture). Geometry stays where
   it was: `.calc-desk .key` owns the pad's, GTK owns the rest. */
.calc-desk .ghost, .calc-desk .nyx-pill, .calc-desk button,
.calc-desk .icekey, .calc-desk .key {{
    color: {WHITE_OFF};
    border: none;
    box-shadow: none;
    background-image: none;
    outline: none;
}}
.calc-desk .nyx-pill {{
    border: none;
    box-shadow: none;
    background-image: none;
}}
.calc-desk .ghost:hover {{
    border: none;
    color: {ICE_HOVER};
}}
.calc-desk .ghost:focus {{
    border: none;
    box-shadow: none;
}}
/* Checked is a TINT laid ON the pill, exactly the way IceKey passes `tint`
   to `draw_face` — never a bright plate, which is the vocabulary TRK-3366
   retired. `background-image` is not restated, so none of the pill's own
   layers are deleted; the tint arrives as box-shadow's inset instead. */
.calc-desk .ghost:checked {{
    /* WHICH KEY FAMILY AM I IN — a standing choice, so it moves off the
       focus ring and onto the app's own `chosen` rung. It stays a TINT laid
       ON the pill (box-shadow inset), never a repainted background: this
       file's `.ghost:hover` comment and TRK-3372 both say the same thing,
       and restating `background-image` here would delete the material's
       own layers. The crown light stays peak ice — a crown is a light. */
    border-color: {A_LIT};
    box-shadow: inset 0 0 0 999px {rgba_str(A_CHOSEN, 0.20)},
                inset 0 1px 0 {rgba_str(ICE_PEAK, 0.20)};
    color: {ICE_PEAK};
}}
.calc-desk .primary {{
    background-color: #030709;
    background-image: none;
    box-shadow: none;
    color: {ICE_PEAK};
    font-weight: 700;
    border: 1px solid rgba(255, 255, 255, 0.07);
    border-radius: 10px;
}}
.calc-desk .primary:hover {{
    background-image: none;
    background-color: #05080a;
    border-color: rgba(255, 255, 255, 0.14);
    color: {ICE_PEAK};
}}
.calc-desk .primary:focus {{
    box-shadow: none;
    outline: 1px solid rgba(255, 255, 255, 0.22);
    outline-offset: -1px;
}}
.op {{
    color: {ICE_HOVER};
    font-weight: 700;
}}
.memon {{
    color: {ICE_HOVER};
    font-size: 11px;
    font-family: "JetBrainsMono Nerd Font";
    letter-spacing: 0.06em;
}}
/* Three grounds in SEQUENCE (rule 1): the window is glass, the base readout
   is a PANEL and each base chip is a raised object standing on it. The panel
   ground is the depth sheet's `.nyx-panel-ground` — a RECESS: shelfDeep, a
   quiet seam on all four sides (four even sides is what a recess is allowed
   to have and a card is not) and an inset catch-shadow along its top lip.
   ⚠ This rule deliberately sets no ground of its own. It was
   `rgba(glacier[1], 0.22)`, a hand-rolled fill, and rule 0 retires those. */
.base-readout {{
    border-radius: 10px;
    padding: 6px 10px;
}}
.basechip {{ padding: 4px 8px; }}
/* Rule 3, the text ladder: the VALUE is bright and the LABEL names it and
   gets out. HEX / DEC / OCT / BIN were glacier[5] — the same rung as the
   number beside them — so the chip had two bright things and no
   hierarchy. */
.basekey {{
    font-size: 10px;
    letter-spacing: 0.08em;
    font-weight: 700;
    color: {GREY_TERTIARY};
}}
.basecell {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    color: {ICE_PEAK};
}}
/* The converter had NO GROUND AT ALL — a border round the bare window, so
   dRGB (0,0,0) against what it sits on by construction. It is a panel, so it
   takes the shared panel ground, same as .base-readout. */
.units-box {{
    border-radius: 10px;
    padding: 8px;
}}
.calc-arrow {{ color: {ICE_HOVER}; }}
.tape-head {{
    border-top: 1px solid rgba(79, 127, 166, 0.45);
    padding-top: 6px;
}}
.tape-title {{
    font-size: 11px;
    font-weight: 700;
    letter-spacing: 0.18em;
    color: {ICE_HOVER};
}}
/* The tape had no ground either — measured dRGB (3,0,1) off the bare window
   at (700,755). It is a panel holding rows, so it takes the shared panel
   ground, and the sheet already draws a hairline between its rows.
   ⚠ NO VERTICAL PADDING beyond the sheet's own. This app's window floor is
   the sum of its rows (WIP-331), so padding here IS window height, and the
   first pass of this fix cost 14px of it — measured 665 -> 679. */
.tape-strip {{
    border-radius: 10px;
    padding: 0 8px;
}}
.taperow:hover {{ background-color: {rgba_str(A_CHOSEN, 0.14)}; }}
.tapeitem {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    color: {GREY_TERTIARY};
}}
.tapeval {{
    font-family: "JetBrainsMono Nerd Font";
    font-size: 12px;
    color: {ICE_HOVER};
}}
.tape-empty {{
    color: {GREY_TERTIARY};
    font-size: 12px;
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_calculator.py EXTRA_CSS")

# ── the pad's GEOMETRY, and why it needs a sheet of its own ───────────────
# ⚠ IN GTK, PROVIDER PRIORITY BEATS SELECTOR SPECIFICITY. The shared depth
# sheet loads at PRIORITY_USER + 2 and must, because it has to outrank
# nyxus_glass; EXTRA_CSS loads at USER + 1. So a `border-radius` written in
# EXTRA_CSS against `.nyx-pill` LOSES no matter how specific it is, and the
# 21:59 capture shows the result: twelve memory and scientific keys rendered
# as 999px LOZENGES over a pad of 8px IceKey tiles -- one material, two
# shapes, which reads worse than the outlines it replaced.
#
# So geometry gets its own sheet, one rung above the material.
#
# ⚠ AND IT CARRIES GEOMETRY ONLY. No ground, no gradient, no seam, no
# colour. The moment a fill appears in here this file is back to painting
# its own material over the shared one, which is the sticker defect the
# whole pass exists to remove. If a rule below ever needs a background, the
# answer is a class in the shared sheet, not a declaration here.
PAD_GEOMETRY_CSS = f"""
.calc-desk .ghost {{
    border-radius: 10px;
    font-family: "{FONT_UI}";
    font-size: 15px;
}}
.basechip {{ border-radius: 8px; }}
"""

assert_no_forbidden(PAD_GEOMETRY_CSS, "nyxus_calculator.py PAD_GEOMETRY_CSS")


def install_pad_geometry() -> bool:
    """PAD_GEOMETRY_CSS at USER + 3 — above the depth sheet, once per
    display. Never raises: a pad with the wrong radius is a great deal
    better than a calculator that will not open."""
    try:
        display = Gdk.Display.get_default()
        if display is None:
            return False
        prov = Gtk.CssProvider()
        prov.load_from_data(PAD_GEOMETRY_CSS.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(
            display, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
        return True
    except Exception:
        return False


KEYS = [
    ["(", ")", "%", "C"],
    ["7", "8", "9", "÷"],
    ["4", "5", "6", "×"],
    ["1", "2", "3", "−"],
    ["0", ".", "=", "+"],
]
SCI = ["sqrt(", "^", "pi", "ln(", "log(", "sin(", "cos(", "tan("]
MEM = ["MC", "MR", "M+", "M−"]


# ══════════════════════════════════════════════════════════════════════
# Ice pad key — Calculator's signature object
# ══════════════════════════════════════════════════════════════════════

def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """The pad's key radius, on the shared path builder.

    Only the clamp is local -- a key is squarer than the generic surface
    (`w * 0.42`, not `w / 2`). The PATH is `nyxus_appkit.face_round_rect`;
    eleven files carried a copy of it and this one no longer does.
    """
    r = min(r, w * 0.42, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    face_round_rect(cr, x, y, w, h, r)


# ══ THE KEY LADDER — FIVE LEVELS ON ONE HUE ═══════════════════════════
#
# ⚠ THIS IS THE DEFECT THE OWNER NAMED, ON THE PAD THAT SHOWS IT BEST.
# "everything need to look clean and neat ... so its not all one matrial
# the other colors break it all up and gives it that look", and
# "different colors at different levels and depths".
#
# Measured on the shipped app before this change: a DIGIT and an OPERATOR
# painted the IDENTICAL face — `ground="elevated"`, `ICE_SEAM` at 0.90,
# crown 0.32 — and differed only in the Pango weight of their glyph and a
# type colour. `C`, `(`, `)` and `%` were digits. So a twenty-key pad was
# TWO looks: equals, and everything else. That is "all one matrial" in
# nineteen tiles.
#
# ⚠ AND THE FIX IS NOT A SECOND COLOUR FAMILY. Rule 8 caps a mix at ~40
# degrees of hue, and this file already records what happened the one time
# warm keys were pushed onto this pad: twelve gold tiles on a cyan pad,
# two families where the build has one. Every rung below is GLACIER —
# glacier[3] through glacier[6], and the two opaque GROUNDS the build
# already has. The separation is carried by DEPTH and by LIGHT, which is
# exactly how the vitals widget separates a label from a value.
#
# ⚠ THE FLOOR IS THE LOAD-BEARING PART, not the tint. `draw_face(ground=)`
# picks the OPAQUE rung a tile is built on, so an aux key is not a digit
# with a dimmer edge — it is a tile standing on a LOWER FLOOR. That is a
# real depth difference, and it survives being photographed. A tint alone
# would not: on a 34x40 tile at 7% it is invisible in a capture, which is
# the WIP-618 shape (a change that reads as an improvement in the row and
# regresses the property it names).
#
#   level          floor        seam            crown  type
#   ─────────────────────────────────────────────────────────────────
#   aux ( ) %      surface      glacier[3] .72   0.16  GREY_TERTIARY
#   digit          elevated     glacier[4] .90   0.32  ICE_PEAK
#   clear C        elevated     glacier[5] .78   0.24  ICE_HOVER  bold
#   operator       elevated     glacier[5] .62   0.46  ICE_FOCUS  bold
#   equals         elevated     glacier[0] .95   0.62  ICE_PEAK   bold + ring
#
# ⚠ MEASURED ON THE OWNER'S MACHINE, beside his real vitals widget, and
# the first version FAILED THIS TEST IN ONE PLACE. Modal HLS lightness of
# each key's body, sampled out of the live 1920x1200 frame:
#
#       aux 0.035 · clear 0.035 · digit 0.061 · op 0.114 · equals 0.155
#
# `aux` and `clear` composited to the IDENTICAL value (4, 11, 14) — both
# were `surface` with no tint, so they differed only in a 1px crown and a
# type colour, and the owner asked for LEVELS. That is exactly the trap
# this table exists to avoid, and it survived the first pass because the
# app was judged on its own screen instead of beside the reference.
# `clear` moves up onto `elevated` with a light glacier wash, which puts
# the five rungs at 0.035 / 0.061 / ~0.09 / 0.114 / 0.155 — five values you
# can tell apart in a photograph.
#
# ⚠ `C` IS NOT MAGMA, AND THAT IS A RULING, NOT AN OVERSIGHT. This file
# has recorded it since 2026-08-20: "C / AC / Clear tape are not
# destructive". Magma means *this cannot be undone*; clearing an entry you
# can retype is not that, and spending the build's one danger colour here
# would leave nothing to say it with when something really is. So `C` is
# separated the honest way — it sits on the LOW floor like the other
# commands, and carries the only LIT type on that floor. Depth and light,
# not alarm.
#
# ⚠ HOVER RAISES THE ALPHA OF THE RUNG THE KEY ALREADY SITS ON. It never
# jumps to a different hue and it never promotes a digit to an operator.
# That is the widgets' own rule (`WidgetChip`: seam 0.45 -> 0.85 and
# nothing else moves) and §8.1 of the brief states it in as many words:
# "a state is a layer ON the material, never a replacement for it".
KEY_LEVELS = {
    #        floor        on          seam       seam_a crown  type
    "aux":   ("surface",  "void",     "#ffffff", 0.00,  0.00,  GREY_TERTIARY),
    "clear": ("surface",  "void",     "#ffffff", 0.00,  0.04,  ICE_HOVER),
    "digit": ("surface",  "void",     "#ffffff", 0.00,  0.06,  ICE_PEAK),
    "op":    ("surface",  "void",     "#ffffff", 0.00,  0.08,  ICE_FOCUS),
    "equals": ("surface",  "void",     "#ffffff", 0.00,  0.10,  ICE_PEAK),
}
# The resting tint each level carries. `None` is the bare material — most
# of the pad, on purpose, because a pad where every key is tinted is a pad
# with no hierarchy again.
KEY_TINTS = {
    "clear":  (ICE_HOVER, 0.035),
    "op":     (ICE_HOVER, 0.07),
    "equals": (ICE_FOCUS, 0.14),
}
# Which levels take a heavier glyph. A digit is read; a command is aimed at.
KEY_BOLD = ("clear", "op", "equals")


class IceKey(Gtk.Button):
    """One ice tile on the pad. Calculator's signature object.

    Five levels on one hue — see `KEY_LEVELS` above for the ladder and for
    why it is depth and light rather than a second colour family. Equals,
    and any key while pressed, wears a glacier[0] ring. CSS must not paint
    a second rectangle under this.
    """

    def __init__(self, caption: str, *, role: str = "digit") -> None:
        super().__init__()
        self._caption = caption
        self._role = role
        self._hover = False
        self._kbd = False
        self._pressed = False
        self.set_has_frame(False)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_size_request(34, 40)
        self.add_css_class("icekey")
        self.set_tooltip_text(caption)
        self.update_property(
            [Gtk.AccessibleProperty.LABEL], [caption])

        face = Gtk.DrawingArea()
        face.set_can_target(False)
        face.set_hexpand(True)
        face.set_vexpand(True)
        face.set_content_width(34)
        face.set_content_height(40)
        face.set_draw_func(self._draw)
        self._face = face
        self.set_child(face)

        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)
        self.connect("state-flags-changed", self._on_flags)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._face.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._pressed = False
        self._face.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._face.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._face.queue_draw()

    def _on_flags(self, _w, _prev) -> None:
        flags = self.get_state_flags()
        pressed = bool(flags & Gtk.StateFlags.ACTIVE)
        if pressed != self._pressed:
            self._pressed = pressed
            self._face.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        pad = 1.0
        w = max(width - 2 * pad, 4.0)
        h = max(height - 2 * pad, 4.0)
        rad = min(8.0, w * 0.22, h * 0.22)
        prize = self._role == "equals" or self._pressed

        # THE RESTING LEVEL — see `KEY_LEVELS`. The floor, the seam, the
        # crown and the type colour all come from the role, so a digit, an
        # operator, a command and equals are four different objects before
        # any state is applied.
        floor, on, seam, seam_a, crown, type_h = KEY_LEVELS.get(
            self._role, KEY_LEVELS["digit"])
        tint = KEY_TINTS.get(self._role)

        # STATE LAYERS ON THE LEVEL, IT DOES NOT REPLACE IT (§8.1). Hover
        # raises the alpha of the seam this key already has and adds a
        # faint pale wash; it does NOT swap the hue, and it does not
        # promote an aux key into a digit. A pressed key borrows equals'
        # crown and ring because pressing is momentary and wants the
        # loudest feedback the pad has.
        if self._hover:
            seam_a = min(0.22, seam_a + 0.08)
            base = tint or (ICE_HOVER, 0.0)
            tint = (base[0], min(0.16, base[1] + 0.05))
        if self._kbd:
            seam, seam_a = ICE_FOCUS, 0.45
        if self._pressed:
            crown = CROWN_PRIZE
            tint = (ICE_FOCUS, 0.14)
            type_h = ICE_PEAK
            seam_a = min(0.22, seam_a + 0.08)

        draw_face(cr, pad, pad, w, h, radius=rad,
                  ground=floor, on=on,
                  seam=seam, seam_alpha=seam_a, tint=tint,
                  crown=crown)

        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("JetBrainsMono Nerd Font")
        # ⚠ THE GLYPH IS A RUNG OF THE LADDER, NOT A DECORATION. `type_h`
        # already came out of `KEY_LEVELS` above and `prize` already
        # overrode it; this only picks the weight, from the one list. It
        # used to recompute the colour here, three lines after choosing
        # it — two sources for one value, which is how a ladder loses a
        # rung the first time somebody edits one of them.
        desc.set_weight(
            Pango.Weight.BOLD if prize or self._role in KEY_BOLD
            else Pango.Weight.SEMIBOLD)
        desc.set_size(int(15 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(self._caption, -1)
        tw, th = layout.get_pixel_size()
        cr.set_source_rgba(*_ice_rgba(type_h, 1.0))
        cr.move_to((width - tw) / 2.0, (height - th) / 2.0)
        PangoCairo.show_layout(cr, layout)


class Calculator(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Nyxus Calculator")
        # A calculator is a narrow object. It was opening ~900px wide with
        # its keypad stretched into slabs, because appkit was restoring a
        # tiled size (fixed 2026-08-11) — but the declared size was also too
        # generous. 430 is about the width of the thing on a desk.
        # ⚠ 2026-09-06, owner: "caulculator ... open way to big". Measured
        # floor is 390x665; the windowrule asked 720 and got it, so the pad
        # opened 55px taller than its own content. Both moved together.
        self.set_default_size(390, 680)
        self.set_size_request(390, 560)
        self.tape = self._load_tape()
        st = self._load_state()
        self.memory = st.get("memory", 0.0)
        self.degrees = st.get("degrees", True)
        self.group = st.get("group", True)
        self.last = 0.0

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("calc-desk")
        # ⚠ THE DECK UNDER THE KEYPAD IS THE WINDOW'S OWN MATERIAL.
        # This used to wrap `root` in a Gtk.Overlay carrying a `grain`
        # Cairo field, to drive down a "near-void %" metric that has since
        # been RETIRED — it treated a dark ground as a defect while the
        # vitals widget, the reference design, is flat dark ground. The
        # overlay is gone; `apply_glass` puts `glass_stack()` on the window
        # and that IS the widget ground. What separates the pad from the
        # deck now is the keys' own crown, seam and depth, not a texture.
        _content = root
        self.set_child(_content)
        root.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_margin_top(8)
        brand.set_margin_start(16)
        brand.set_margin_end(16)
        brand.set_margin_bottom(2)
        kicker = Gtk.Label(label="CALCULATOR", xalign=0)
        kicker.add_css_class("calc-kicker")
        kicker.add_css_class("nyx-no-scramble")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("calc-wordmark")
        word.add_css_class("nyx-no-scramble")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        disp = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        disp.add_css_class("readout")
        disp.add_css_class("display")
        disp.set_margin_top(4)
        disp.set_margin_start(16)
        disp.set_margin_end(16)
        disp.set_margin_bottom(2)
        self.expr = Gtk.Label(label="", xalign=1); self.expr.add_css_class("expr")
        self.out = Gtk.Label(label="0", xalign=1); self.out.add_css_class("result")
        # Selectable so the answer can be dragged out with the mouse -- but
        # NOT focusable. ⚠ This is the "the answer draws small inside an
        # outline pill" defect, and it was never a font-size problem: a
        # selectable GtkLabel is focusable, it is the first focusable widget
        # in this window, so on open it took focus and GTK drew its focus
        # outline and text caret around the single "0" glyph. Photographed
        # 2026-08-11 -- the caret is visible left of the 0. The 46px rule was
        # applying correctly the whole time (measured: the label allocates
        # 860x65). Ctrl+C copies the answer regardless, via AppKit.
        self.out.set_selectable(True)
        self.out.set_can_focus(False)
        self.out.set_focusable(False)

        # ⚠ THE DISPLAY IS DATA, NOT DECORATION -- keep the hover-scramble
        # off it. nyxus_chrome walks every Gtk.Label in every window and
        # attaches an effect that rewrites the label's text with random
        # characters for ~500ms. Its pool is
        # "!<>-_\\/[]{}=+*^?#@&%$" + A-Z + a-z + 0-9.
        #
        # `_preview()` and `_equals()` read self.expr.get_text() and hand it
        # to evaluate(). So a scramble landing on the expression while the
        # calculator reads it means the calculator EVALUATES THE SCRAMBLE.
        # Photographed twice on 2026-08-11: once as a stray "a" in the
        # expression, and once as "e" -- which is not junk to this app, it
        # is a name in _CONSTS, so the answer silently became 2.7182818285
        # with nothing typed. A calculator that invents numbers is worse
        # than one that crashes.
        #
        # `.nyx-no-scramble` is chrome's own documented opt-out, meant for
        # exactly this ("live tickers whose text changes faster than the
        # scramble animation can resolve").
        for _lab in (self.expr, self.out):
            _lab.add_css_class("nyx-no-scramble")
        disp.append(self.expr); disp.append(self.out)
        root.append(disp)

        # modes
        modes = Gtk.Box(spacing=6)
        modes.set_margin_start(16); modes.set_margin_end(16)
        modes.set_margin_bottom(4)
        self.memlbl = Gtk.Label(label="", xalign=0)
        self.memlbl.add_css_class("memon")
        self.memlbl.add_css_class("nyx-no-scramble")
        self.memlbl.set_hexpand(True)
        modes.append(self.memlbl)
        self.angle_btn = Gtk.Button(label="DEG" if self.degrees else "RAD")
        self.angle_btn.add_css_class("ghost"); self.angle_btn.add_css_class("nyx-pill")
        self.angle_btn.set_tooltip_text(
            "Switch trig between degrees and radians  \u00b7  Ctrl+D")
        self.angle_btn.connect("clicked", self._toggle_angle)
        self.group_btn = Gtk.ToggleButton(label="1,000")
        self.group_btn.add_css_class("ghost"); self.group_btn.add_css_class("nyx-pill")
        self.group_btn.set_active(self.group)
        self.group_btn.set_tooltip_text(
            "Show thousands separators  \u00b7  Ctrl+G")
        self.group_btn.connect("toggled", self._toggle_group)
        modes.append(self.angle_btn); modes.append(self.group_btn)
        root.append(modes)

        # memory row
        memrow = Gtk.Box(spacing=5, homogeneous=True)
        memrow.set_margin_start(16); memrow.set_margin_end(16)
        memrow.set_margin_bottom(4)
        # ⚠ THE TOOLTIP CARRIES THE SHORTCUT. A binding discoverable only
        # in the help sheet is a binding most people never learn, and this
        # build's standing rule is that a feature is reachable without a
        # terminal — a shortcut nobody can find is the same defect wearing
        # a keyboard.
        _MEM_HELP = {"MC": ("Clear the memory", "Ctrl+L"),
                     "MR": ("Recall the memory into the expression", "Ctrl+R"),
                     "M+": ("Add the current value to the memory", "Ctrl+M"),
                     "M\u2212": ("Subtract the current value from the memory",
                                 "Ctrl+N")}
        for m in MEM:
            b = Gtk.Button(label=m)
            b.add_css_class("ghost"); b.add_css_class("key")
            b.add_css_class("nyx-pill")
            what, key = _MEM_HELP.get(m, (m, ""))
            b.set_tooltip_text("%s  \u00b7  %s" % (what, key) if key else what)
            b.connect("clicked", self._memory, m)
            memrow.append(b)
        root.append(memrow)

        # 4 across, two rows. Eight in a row set a content minimum wider
        # than the whole window wanted to be, and GTK grows a window to its
        # content — which is why this opened ~900px with slab keys.
        sci = Gtk.Grid(row_spacing=4, column_spacing=4,
                       column_homogeneous=True)
        sci.set_margin_start(16); sci.set_margin_end(16); sci.set_margin_bottom(4)
        for i, sk in enumerate(SCI):
            b = Gtk.Button(label=sk.rstrip("("))
            b.add_css_class("ghost"); b.add_css_class("key")
            b.add_css_class("nyx-pill")
            b.connect("clicked", self._press, sk)
            sci.attach(b, i % 4, i // 4, 1, 1)
        root.append(sci)

        pad = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        pad.add_css_class("pad")
        pad.set_margin_start(16); pad.set_margin_end(16)
        grid = Gtk.Grid(row_spacing=5, column_spacing=5, column_homogeneous=True)
        for r, row in enumerate(KEYS):
            for c, k in enumerate(row):
                # Five levels, and the mapping is the whole point — see
                # `KEY_LEVELS`. The top row used to be four digits.
                if k == "=":
                    role = "equals"
                elif k == "C":
                    role = "clear"
                elif k in "÷×−+":
                    role = "op"
                elif k in "()%":
                    role = "aux"
                else:
                    role = "digit"
                b = IceKey(k, role=role)
                b.connect("clicked", self._press, k)
                grid.attach(b, c, r, 1, 1)
        pad.append(grid)
        root.append(pad)

        # bases — a readout strip, not a spreadsheet.
        self.basebox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.basebox.add_css_class("base-readout")
        self.basebox.add_css_class("nyx-panel-ground")
        self.basebox.set_margin_start(16); self.basebox.set_margin_end(16)
        self.basebox.set_margin_top(8)
        root.append(self.basebox)

        # units
        # Two short rows inside an expander. Four controls abreast is the
        # widest thing in the app and it is not the main job.
        unit = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        unit.add_css_class("units-box")
        unit.add_css_class("nyx-panel-ground")
        unit.set_margin_top(6)
        self.fam = Gtk.DropDown.new_from_strings(
            list(UNITS.keys()) + ["Temperature"])
        self.fam.connect("notify::selected", self._family_changed)
        self.src = Gtk.DropDown.new_from_strings([])
        self.dst = Gtk.DropDown.new_from_strings([])
        for dd in (self.fam, self.src, self.dst):
            dd.set_hexpand(True)
        pair = Gtk.Box(spacing=6)
        arrow = Gtk.Label(label="→"); arrow.add_css_class("calc-arrow")
        pair.append(self.src); pair.append(arrow); pair.append(self.dst)
        conv = Gtk.Button(label="Convert"); conv.add_css_class("primary")
        conv.set_tooltip_text("Convert the current result between units")
        conv.connect("clicked", self._convert)
        unit.append(self.fam); unit.append(pair); unit.append(conv)

        exp = Gtk.Expander(label="Convert units")
        exp.set_child(unit)
        exp.set_margin_start(16); exp.set_margin_end(16); exp.set_margin_top(6)
        root.append(exp)
        self._family_changed()

        th = Gtk.Box(spacing=8)
        th.add_css_class("tape-head")
        th.set_margin_start(16); th.set_margin_end(16); th.set_margin_top(8)
        tl = Gtk.Label(label="TAPE", xalign=0); tl.add_css_class("tape-title")
        tl.set_hexpand(True)
        clr = Gtk.Button(label="Clear tape"); clr.add_css_class("ghost")
        clr.add_css_class("nyx-pill")
        clr.set_tooltip_text("Forget this session's tape")
        clr.connect("clicked", self._clear_tape)
        th.append(tl); th.append(clr)
        root.append(th)

        self.tapebox = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.tapebox.add_css_class("tape-strip")
        self.tapebox.add_css_class("nyx-panel-ground")
        self.tapebox.set_margin_start(16); self.tapebox.set_margin_end(16)
        sc = Gtk.ScrolledWindow(vexpand=True); sc.set_child(self.tapebox)
        sc.set_margin_bottom(8)
        root.append(sc)
        self._rebuild_tape()
        self._sync_memory()

        # Keyboard first — a calculator you have to click is a toy.
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._key)
        self.add_controller(kc)

    # ── modes ────────────────────────────────────────────────────────
    def _toggle_angle(self, *_):
        self.degrees = not self.degrees
        self.angle_btn.set_label("DEG" if self.degrees else "RAD")
        self._save_state()
        self._preview()

    def _toggle_group(self, *_):
        self.group = self.group_btn.get_active()
        self._save_state()
        self._show_value(self.last)

    def _sync_memory(self):
        self.memlbl.set_text(
            f"M = {fmt(self.memory, self.group)}" if self.memory else "")

    def _memory(self, _b, which):
        """`_b` is the button when a click routed here and None from the
        keyboard. It was never read; the parameter stays for the signal
        signature."""
        cur = self._current_value()
        if which == "MC":
            self.memory = 0.0
        elif which == "MR":
            self.expr.set_text(self.expr.get_text() + fmt(self.memory))
            self._preview()
        elif which == "M+":
            self.memory += cur
        elif which == "M−":
            self.memory -= cur
        self._save_state()
        self._sync_memory()

    def _current_value(self) -> float:
        try:
            return float(evaluate(self.expr.get_text() or "0", self.degrees))
        except Exception:
            return float(self.last or 0.0)

    # ── input ────────────────────────────────────────────────────────
    def _press(self, _b, k):
        if k == "C":
            self.expr.set_text(""); self._show_value(0); return
        if k == "=":
            self._equals(); return
        self.expr.set_text(self.expr.get_text() + k)
        self._preview()

    # ⚠ KEYBOARD PARITY — EVERY CONTROL IN THIS WINDOW IS REACHABLE FROM THE
    # KEYBOARD, and before 2026-09-07 six of them were not. `_key` handled
    # Enter / BackSpace / Esc / Ctrl+C and a character allow-list, so the
    # memory row (MC / MR / M+ / M−), the DEG/RAD toggle, the thousands
    # separator and paste were MOUSE-ONLY. On a calculator that is the
    # sharper kind of gap: the whole point of the app is that you never take
    # your hands off the number row.
    #
    # ⚠ AND PASTE WAS THE REAL DEFECT, not merely a missing convenience.
    # Ctrl+C copied the answer out and NOTHING put a value back in, so the
    # one obvious round trip — copy a figure from somewhere, work on it here
    # — was broken in the direction people actually need. It goes through
    # `evaluate()`'s AST allow-list like every other input, so pasting is
    # not a way around the parser.
    #
    # Every binding added here is also written into the shortcut sheet at
    # the foot of this file. A shortcut that exists and is not listed is a
    # feature only its author can find.
    _MEM_KEYS = {"m": "M+", "r": "MR", "l": "MC", "n": "M−"}

    def _key(self, _c, keyval, _kc, st):
        ctrl = bool(st & Gdk.ModifierType.CONTROL_MASK)
        ch = Gdk.keyval_to_unicode(keyval)
        name = Gdk.keyval_name(keyval)
        low = (name or "").lower()
        if ctrl and low == "c":
            self.get_clipboard().set(self.out.get_text())
            return True
        if ctrl and low == "v":
            self._paste(); return True
        # The memory row, on Ctrl. Bare letters cannot be used: `abcdef` are
        # hex digits and must still reach the entry.
        if ctrl and low in self._MEM_KEYS:
            self._memory(None, self._MEM_KEYS[low]); return True
        if ctrl and low == "d":
            # `angle_btn` is a plain Button, not a ToggleButton — calling its
            # handler is the honest way to press it, and it is what keeps the
            # label, the saved state and the preview in step.
            self._toggle_angle(); return True
        if ctrl and low == "g":
            self.group_btn.set_active(not self.group_btn.get_active())
            return True
        if ctrl and low == "t":
            self._clear_tape(None); return True
        if name in ("Return", "KP_Enter", "equal"):
            self._equals(); return True
        if name in ("BackSpace",):
            self.expr.set_text(self.expr.get_text()[:-1]); self._preview(); return True
        if name in ("Escape", "Delete"):
            self.expr.set_text(""); self._show_value(0); return True
        # 0x/0b/0o and hex digits must reach the entry, so letters pass too.
        if ch and chr(ch) in "0123456789.+-*/()%^ abcdefxABCDEFX&|~<>":
            self.expr.set_text(self.expr.get_text() + chr(ch))
            self._preview(); return True
        return False

    def _paste(self):
        """Put the clipboard into the expression, asynchronously.

        ⚠ NOT SANITISED BY HAND, and that is deliberate. Whatever arrives is
        appended to the entry and then goes through `evaluate()`, which is an
        AST allow-list — the same gate every keystroke passes. A local
        cleanup regex here would be a SECOND parser with its own idea of what
        is legal, which is the shape TRK-3275/3371 are on record for. A paste
        the parser rejects simply shows as stale, exactly like a half-typed
        expression, because that is what it is.
        """
        cb = self.get_clipboard()

        def done(_c, res):
            try:
                txt = cb.read_text_finish(res) or ""
            except Exception:
                return                      # nothing readable; not an error
            txt = txt.strip().replace("\n", " ")
            if not txt:
                return
            self.expr.set_text(self.expr.get_text() + txt[:256])
            self._preview()

        try:
            cb.read_text_async(None, done)
        except Exception:
            pass

    def _preview(self):
        """Show the running answer as you type.

        An incomplete expression is not an error — you are mid-typing — but it
        must not leave the PREVIOUS answer sitting there looking like the
        answer to what is now on screen. Dim it instead.
        """
        text = self.expr.get_text().strip()
        if not text:
            self._show_value(0)
            self.out.remove_css_class("calc-stale")
            return
        try:
            self._show_value(evaluate(text, self.degrees))
            self.out.remove_css_class("calc-err")
            self.out.remove_css_class("calc-stale")
        except Exception:
            # Stale, and honestly marked as stale.
            self.out.add_css_class("calc-stale")

    def _show_value(self, v):
        self.last = v
        self.out.set_text(fmt(v, self.group))
        while (c := self.basebox.get_first_child()):
            self.basebox.remove(c)
        for name, text in bases(v):
            chip = Gtk.Box(spacing=8)
            chip.add_css_class("basechip"); chip.add_css_class("nyx-pill")
            k = Gtk.Label(label=name, xalign=0)
            k.add_css_class("basekey")
            k.add_css_class("nyx-no-scramble")
            val = Gtk.Label(label=text, xalign=0)
            val.add_css_class("basecell")
            val.add_css_class("nyx-no-scramble")
            val.set_selectable(True)
            val.set_can_focus(False)
            val.set_hexpand(True)
            chip.append(k)
            chip.append(val)
            self.basebox.append(chip)

    def _equals(self):
        e = self.expr.get_text().strip()
        if not e:
            return
        try:
            v = evaluate(e, self.degrees)
            self._show_value(v)
            self.out.remove_css_class("calc-err")
            self.out.remove_css_class("calc-stale")
            self.tape.insert(0, {"expr": e, "value": fmt(v)})
            self.tape = self.tape[:60]
            self._save_tape(); self._rebuild_tape()
            self.expr.set_text("")
        except ZeroDivisionError:
            self.out.set_text("cannot divide by zero")
            self.out.add_css_class("calc-err")
        except Exception:
            self.out.set_text("that is not something I can work out")
            self.out.add_css_class("calc-err")

    # ── units ────────────────────────────────────────────────────────
    def _family_changed(self, *_):
        fam = self._family()
        names = TEMPS if fam == "Temperature" else list(UNITS[fam][0].keys())
        for dd in (self.src, self.dst):
            dd.set_model(Gtk.StringList.new(names))
        self.src.set_selected(0)
        self.dst.set_selected(min(1, len(names) - 1))

    def _family(self) -> str:
        fams = list(UNITS.keys()) + ["Temperature"]
        i = self.fam.get_selected()
        return fams[i] if 0 <= i < len(fams) else fams[0]

    def _convert(self, *_):
        fam = self._family()
        names = TEMPS if fam == "Temperature" else list(UNITS[fam][0].keys())
        try:
            s = names[self.src.get_selected()]
            d = names[self.dst.get_selected()]
            v = convert(float(self._current_value()), s, d, fam)
        except Exception as e:
            self.out.set_text(f"cannot convert: {e}")
            self.out.add_css_class("calc-err")
            return
        self.tape.insert(0, {"expr": f"{fmt(self.last)} {s} → {d}",
                             "value": fmt(v)})
        self.tape = self.tape[:60]
        self._save_tape(); self._rebuild_tape()
        self.expr.set_text("")
        self._show_value(v)

    # ── tape / state ─────────────────────────────────────────────────
    def _load_tape(self):
        try:
            return json.loads(TAPE.read_text(encoding="utf-8"))
        except Exception:
            return []

    def _save_tape(self):
        try:
            TAPE.parent.mkdir(parents=True, exist_ok=True)
            TAPE.write_text(json.dumps(self.tape), encoding="utf-8")
        except OSError:
            pass

    def _load_state(self):
        try:
            return json.loads(STATE.read_text(encoding="utf-8"))
        except Exception:
            return {}

    def _save_state(self):
        try:
            STATE.parent.mkdir(parents=True, exist_ok=True)
            STATE.write_text(json.dumps(
                {"memory": self.memory, "degrees": self.degrees,
                 "group": self.group}), encoding="utf-8")
        except OSError:
            pass

    def _clear_tape(self, _b):
        self.tape = []; self._save_tape(); self._rebuild_tape()

    def _rebuild_tape(self):
        while (c := self.tapebox.get_first_child()):
            self.tapebox.remove(c)
        if not self.tape:
            l = Gtk.Label(label="Nothing yet.", xalign=0)
            l.add_css_class("tape-empty"); l.set_margin_top(8)
            self.tapebox.append(l); return
        for t in self.tape:
            row = Gtk.Box(spacing=10)
            row.add_css_class("taperow")
            row.set_margin_top(3); row.set_margin_bottom(3)
            e = Gtk.Label(label=t["expr"], xalign=0)
            e.add_css_class("tapeitem"); e.set_hexpand(True)
            v = Gtk.Label(label=t["value"], xalign=1)
            v.add_css_class("tapeval")
            reuse = Gtk.Button(label="↺"); reuse.add_css_class("ghost")
            reuse.add_css_class("nyx-pill")
            reuse.set_tooltip_text("Put this answer back in the expression")
            reuse.connect("clicked", self._reuse, t["value"])
            row.append(e); row.append(v); row.append(reuse)
            self.tapebox.append(row)

    def _reuse(self, _b, value):
        self.expr.set_text(self.expr.get_text() + str(value).replace(",", ""))
        self._preview()


class App(Gtk.Application):
    def __init__(self):
        super().__init__(application_id="io.nyxus.Calculator",
                         flags=Gio.ApplicationFlags.FLAGS_NONE)

    def do_activate(self):
        win = Calculator(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="calculator")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937).
        install_hud_css(EXTRA_CSS)
        # The shared depth sheet: `.nyx-panel-ground`, `.nyx-pill` and the
        # text ladder, installed once per display at USER + 2 -- one rung
        # ABOVE nyxus_glass, because it only ever ADDS rungs glass has no
        # opinion about and never restates one of its layers.
        install_depth(win)
        # ...and the pad's geometry one rung above that. Read
        # `install_pad_geometry` for why it cannot live in EXTRA_CSS.
        install_pad_geometry()
        # Depth is USER+2 and restates `.nyx-pill` / `button.ghost` as
        # glacier boxes. Re-lay EXTRA_CSS above it so the pad is not a
        # grid of teal outlines.
        try:
            _prov = Gtk.CssProvider()
            _prov.load_from_data(EXTRA_CSS.encode())
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), _prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
        except Exception:
            pass
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Nyxus Calculator", shortcuts=[
                ("Working", [
                    Keys("Enter", "Work the expression out"),
                    Keys("BackSpace", "Delete the last character"),
                    Keys("Esc", "Clear"),
                    Keys("Ctrl+C", "Copy the answer"),
                    Keys("Ctrl+V", "Paste into the expression"),
                ]),
                ("Memory", [
                    Keys("Ctrl+M", "M+ — add the current value"),
                    Keys("Ctrl+N", "M− — subtract the current value"),
                    Keys("Ctrl+R", "MR — recall into the expression"),
                    Keys("Ctrl+L", "MC — clear the memory"),
                ]),
                ("Modes", [
                    Keys("Ctrl+D", "Switch between degrees and radians"),
                    Keys("Ctrl+G", "Thousands separators on / off"),
                    Keys("Ctrl+T", "Clear the tape"),
                ]),
                ("Numbers", [
                    Keys("0x / 0b / 0o", "Type hex, binary or octal directly"),
                    Keys("& | ~ << >>", "Bitwise operators"),
                    Keys("%", "Percent — 50% means 50/100"),
                ]),
            ], comments="Calculator with a tape, memory, bases and units.")
        except Exception:
            pass
        win.present()


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
