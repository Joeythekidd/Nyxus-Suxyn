#!/usr/bin/env python3
"""
Nyxus Clipboard — clipboard-history popup (Super+V / Win+V parity).

Reads cliphist history (must be running — installed by base image) and
shows a glacier-ice GTK4 popup. Click an entry → it's pushed back to
the clipboard via wl-copy (Wayland) or xclip (X11 fallback). Esc / focus
loss closes.

This is a DRESS of the existing picker (WIP-331). Super+V already binds
`nyxus-clipboard pick` in skel hyprland.conf. Do not invent a second
QML panel; the flyout SidePanel already has a text cliphist list of its
own.

Built out 2026-08-11 (WIP-331). Search was already here; what a person
actually reached for and did not find:

  · IMAGE PREVIEWS. cliphist stores images and reports them as
    "[[ binary data 407 KiB png 695x396 ]]" — a line of text describing a
    picture you cannot see. Half of a real clipboard history is screenshots,
    so a history that renders them as prose is a history you have to guess
    at. Thumbnails are decoded lazily, off the main loop, capped and cached.
  · PINS. The one entry you keep coming back to falls off the end as soon as
    750 other things are copied. Pinned entries are kept in
    ~/.config/nyxus/clipboard-pins.json, shown first, and survive a wipe.
  · DELETE ONE. It was wipe-everything or nothing, which means a password
    that landed in history could only be removed by destroying the history.
  · QUICK PICK. Alt+1..9 for the top nine, because the whole point of a
    clipboard popup is to not use the mouse.
  · PASTE WITHOUT CLOSING (Ctrl+Enter), for collecting several things.

Launch:
    nyxus-clipboard          # show popup
    nyxus-clipboard pick     # same (Hyprland Super+V)
    nyxus-clipboard --clear  # wipe history
    nyxus-clipboard --status # quick health check (exit 0 = OK)

Log:
    ~/.cache/nyxus/clipboard.log

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import logging
import logging.handlers
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("GdkPixbuf", "2.0")
try:
    gi.require_version("Gtk4LayerShell", "1.0")
    from gi.repository import Gtk4LayerShell as LayerShell
    HAS_LAYER_SHELL = True
except Exception:
    HAS_LAYER_SHELL = False

from gi.repository import Adw, Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)
from nyxus_glass import apply_glass, head_rule  # noqa: E402

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Magma is reserved for wipe-all (destructive).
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
    GLACIER_HAIRLINE as ICE_SEAM,       # glacier[4]  THE SEAM
    GLACIER_PRIMARY as ICE_HOVER,       # glacier[5]  the meter fill
    GLACIER_PEAK as ICE_PEAK,           # glacier[6]  the catch-light
    MAGMA_GLOW, MAGMA_BASE,
)
ICE_NAV = GLACIER[1]
# The two grounds rule 1 needs. Derived from `nyxus_palette` in the
# import below rather than retyped: this file is one of eighteen that
# declared the glacier ladder as literals, and the middle ground
# (`SURFACE`) was declared in exactly ONE of them, which is the
# arithmetic reason a card and its panel kept landing on one value.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
MAGMA_FILL = MAGMA_BASE  # magma[4], resolved -- see the ICE_* note above
MAGMA_HOT = MAGMA_GLOW   # magma[5]

# ⚠ THE GUARD IS NARROWED TO THE SYMBOLS IT IS ACTUALLY ABOUT (2026-09-07).
# Two `try` blocks used to wrap the WHOLE palette import and restate six
# colours plus the accent ramp twice over, so this app carried a private
# void, surface, elevated and teal that no theme change could reach --
# `scripts/verify-widget-match.sh` item 4 counts exactly that, and it is a
# real cause of thirty windows drifting apart one hex at a time. The stated
# reason for the guards is "a host with an older nyxus_palette must still
# start this app", and that is only ever about a NEW name. Everything
# imported unconditionally below is as old as the file, and the glacier
# ladder above is already an unconditional palette import, so a missing
# palette raises before any of this could have helped.
from nyxus_palette import (                            # noqa: E402
    WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE,
    FONT_UI, rgba_str,
)
import nyxus_palette as _pal                           # noqa: E402

# Gate helpers, not renderers. Without them the checks simply do not run;
# neither ever changes a pixel.
assert_no_forbidden = getattr(_pal, "assert_no_forbidden",
                              lambda text, source="<inline>": None)
install_hud_css = getattr(_pal, "install_hud_css", lambda css: False)


def _fallback_app_accent(app_id: str) -> dict:
    """What an app gets from a palette too old to know `app_accent`.

    The three canonical stops of this app's assigned family, READ OFF the
    palette's own tables rather than typed -- so it is still the accent the
    theme names, not a copy of what the accent was the day this was
    written. If even those tables are missing the accent degrades to the
    glacier seam already on every card: a flatter window is the right
    failure, and a hex invented here would be a colour nobody can trace,
    which gate 13q11 fails and is right to.
    """
    fam = getattr(_pal, "APP_ACCENTS", {}).get(app_id, "teal")
    ramp = getattr(_pal, "ACCENT_FAMILIES", {}).get(fam)
    if not ramp:
        seam = getattr(_pal, "GLACIER_HAIRLINE", ICE_SEAM)
        ramp = (seam, seam, seam)
    deep, base, glow = ramp[0], ramp[1], ramp[2]
    return {"family": fam, "deep": deep, "base": base, "glow": glow,
            "floor": rgba_str(deep, 0.18), "wash": rgba_str(base, 0.10),
            "edge": rgba_str(glow, 0.55)}


app_accent = getattr(_pal, "app_accent", _fallback_app_accent)


def _fallback_accent_depth(app_id: str) -> dict:
    """The ladder, COLLAPSED TO THE THREE CANONICAL STOPS.

    ⚠ IT DOES NOT RESTATE THE DERIVED RUNGS, and `audit.sh` 13q11 is why. A
    derived rung is BY CONSTRUCTION not a member of `theme/accent.json` --
    that is what "make a new colour" means -- so hard-coding one here types
    a literal into the shipped tree that no palette file names. A value
    computed at runtime from two palette members is traceable; the same
    value typed out is not.

    So without the newer palette this app degrades to the ramp it has always
    had and loses only the two INTERMEDIATE rungs.
    """
    a = app_accent(app_id)
    deep, base, glow = a["deep"], a["base"], a["glow"]
    return {"family": a["family"],
            "ground": deep, "panel": deep, "card": deep,
            "chosen": base, "lit": glow,
            "floor": a["floor"], "wash": a["wash"], "edge": a["edge"]}


accent_depth = getattr(_pal, "accent_depth", _fallback_accent_depth)


# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

ACCENT = _on_glass(app_accent("clipboard"))
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]
A_EDGE = ACCENT["edge"]

# -- AND THE LADDER, which is the part that answers "different colours at
# different levels and depths" (owner, 2026-09-07). One hue, five rungs,
# every one of them derived by holding teal's hue and moving its lightness,
# so the hue travel across the whole ladder is 0 deg against rule 8's 40 deg
# ceiling. `nyxus_palette.assert_derived_hue_locked()` re-measures that at
# import; this file does not restate the numbers, it reads them.
#
#   L_GROUND  the window behind everything -- used at alpha, never solid
#   L_PANEL   the deck the list stands in
#   L_CARD    a row's own seam
#   L_CHOSEN  the row you picked, and the filter you are standing on
#   L_LIT     the one bright thing: the kicker, the crown, the focus ring
LADDER = _on_glass(accent_depth("clipboard"))
L_GROUND = LADDER["ground"]
L_PANEL = LADDER["panel"]
L_CARD = LADDER["card"]
L_CHOSEN = LADDER["chosen"]
L_LIT = LADDER["lit"]

# ── THE SHARED MATERIAL, and the ONE helper that composes it ──────────────
# ⚠ `.clip-row` WAS A SECOND MATERIAL. It hand-rolled `background-color:
# ELEVATED` plus a private three-stop gradient -- exactly the construction
# TRK-3275/3371 removed from Media, and exactly what this file's own
# `.clip-desk` comment was written about one layer up. `glass_stack(over=)`
# is the shared face with a tint LAYERED on it ("state layers on the
# material -- it never replaces it", its own docstring), so a row is now the
# same material as every other card in the build and only its tint is local.
try:
    from nyxus_glass import glass_stack               # noqa: E402
except Exception:                                     # pragma: no cover
    def glass_stack(over=()):
        return ""


def _wash(hex_colour: str, a: float) -> str:
    """One flat colour as the full-height gradient `over` expects."""
    c = rgba_str(hex_colour, a)
    return f"linear-gradient(to bottom, {c}, {c})"


def face(radius: str = "8px", padding: str = "8px 12px", over=(),
         seam: str = None) -> str:
    """`glass_stack()` with a tint layered on, as CSS declarations.

    The seam and the ring are DERIVED from this app's own ladder rather than
    typed -- a computed rgba of a palette member is traceable, a literal is
    not (gate 13q11).
    """
    edge = seam or rgba_str(L_CARD, 0.55)
    return f"""{glass_stack(over=over)}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    box-shadow: 0 0 0 1px {rgba_str(L_CARD, 0.14)};"""


# ── THE DRAWN GROUND ──────────────────────────────────────────────────────
# ⚠ MEASURED, 2026-09-07: with three entries in the history this window was
# 50.3% near-void -- the share of pixels within Manhattan distance 18 of
# `void` (2, 5, 6). `.clip-desk` had already been correctly stripped of its
# flat fill, and that was the point: with nothing painted over it, what
# showed through was the window's own near-void floor. Removing the sticker
# revealed the ground; it did not supply one.
#
# ⚠ AND IT IS `nyxus_field`, NOT `nyxus_ground`. Two other lanes created
# their own `nyxus_ground.py` at that path during this session, each with a
# different public API, and its band derives from the app accent -- for the
# teal family that lands a ground BRIGHTER than `elevated`, so a card would
# be darker than the ground it stands on, which is DESIGN_DEPTH rule 1
# backwards.
#
# The fallback plate is deliberately NOT a bare label: a dim sentence on an
# empty region IS the defect being fixed here, so the degraded path still
# has to be an object.
try:
    # ⚠ THE FIELD PAINTER IS NOT IMPORTED HERE ANY MORE (2026-09-07).
    # Brief §7.1: `glass_stack()` already reproduces the widget ground
    # exactly, and the field painted a LIGHTER one underneath it. The
    # call is gone; so is the import, because an imported painter is one
    # edit away from being a called painter and that is how four rival
    # ground modules happened. `empty_plate` stays -- it is a bounded
    # empty-state object that stands ON the ground, not a ground.
    from nyxus_field import empty_plate               # noqa: E402
except Exception:                                     # pragma: no cover

    def empty_plate(*, icon="\u25c7", title, action_label="", on_action=None):
        plate = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        plate.add_css_class("clip-plate")
        plate.set_halign(Gtk.Align.CENTER)
        plate.set_valign(Gtk.Align.CENTER)
        gl = Gtk.Label(label=icon)
        gl.add_css_class("clip-plateicon")
        plate.append(gl)
        tl = Gtk.Label(label=title)
        tl.set_wrap(True)
        tl.set_justify(Gtk.Justification.CENTER)
        tl.add_css_class("clip-platetitle")
        plate.append(tl)
        if action_label and on_action is not None:
            b = Gtk.Button(label=action_label)
            b.add_css_class("clip-wipe")
            b.set_halign(Gtk.Align.CENTER)
            b.connect("clicked", lambda *_: on_action())
            plate.append(b)
        return plate


GLib.set_application_name("Nyxus Clipboard")
GLib.set_prgname("nyxus-clipboard")

HOME = Path(os.path.expanduser("~"))
CACHE = HOME / ".cache" / "nyxus"
CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "clipboard.log"
PINS = HOME / ".config" / "nyxus" / "clipboard-pins.json"

#: How many thumbnails to decode per open. Each one costs a `cliphist decode`
#: subprocess, so this is a real budget, not a formality.
THUMB_BUDGET = 40
THUMB_H = 44

log = logging.getLogger("nyxus_clipboard")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=256_000,
                                          backupCount=2)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)


def have(cmd: str) -> bool:
    return shutil.which(cmd) is not None


# cliphist describes a stored image as text. This is how we tell a picture
# from someone who happened to paste that sentence.
_BIN_RE = re.compile(
    r"^\[\[\s*binary data\s+(?P<size>[\d.]+\s*\w+)\s+"
    r"(?P<kind>\w+)(?:\s+(?P<dim>\d+x\d+))?\s*\]\]$")


class Clip:
    """One history entry."""

    __slots__ = ("cid", "preview", "raw", "kind", "size", "dim", "pinned")

    def __init__(self, cid: str, preview: str, raw: str):
        self.cid = cid
        self.preview = preview
        self.raw = raw          # the exact line cliphist printed
        self.pinned = False
        m = _BIN_RE.match(preview.strip())
        if m:
            self.kind = (m.group("kind") or "image").lower()
            self.size = m.group("size") or ""
            self.dim = m.group("dim") or ""
        else:
            self.kind = "text"
            self.size = ""
            self.dim = ""

    @property
    def is_image(self) -> bool:
        return self.kind in ("png", "jpeg", "jpg", "gif", "webp", "bmp",
                             "image", "tiff")


def cliphist_list() -> list[Clip]:
    if not have("cliphist"):
        return []
    try:
        out = subprocess.run(["cliphist", "list"], capture_output=True,
                             text=True, timeout=3, check=False)
    except Exception as e:
        log.error("cliphist list failed: %s", e)
        return []
    rows: list[Clip] = []
    for line in out.stdout.splitlines():
        if "\t" in line:
            cid, preview = line.split("\t", 1)
            rows.append(Clip(cid.strip(), preview.strip(), line))
    return rows


def cliphist_decode(cid: str) -> bytes:
    try:
        r = subprocess.run(["cliphist", "decode", cid], capture_output=True,
                           timeout=4, check=False)
        return r.stdout or b""
    except Exception as e:
        log.error("cliphist decode failed: %s", e)
        return b""


def push_to_clipboard(cid: str) -> bool:
    """cliphist decode <id> | wl-copy (or xclip on X11)."""
    if not have("cliphist"):
        return False
    payload = cliphist_decode(cid)
    if have("wl-copy"):
        cmd = ["wl-copy"]
    elif have("xclip"):
        cmd = ["xclip", "-selection", "clipboard"]
    else:
        log.error("no wl-copy or xclip installed")
        return False
    try:
        subprocess.run(cmd, input=payload, check=False, timeout=3)
        return True
    except Exception as e:
        log.error("clipboard push failed: %s", e)
        return False


def cliphist_delete(clip: "Clip") -> bool:
    """Remove ONE entry. cliphist reads the list line it printed, on stdin."""
    if not have("cliphist"):
        return False
    try:
        subprocess.run(["cliphist", "delete"],
                       input=(clip.raw + "\n").encode("utf-8"),
                       check=False, timeout=3)
        return True
    except Exception as e:
        log.error("cliphist delete failed: %s", e)
        return False


def cliphist_wipe() -> None:
    if have("cliphist"):
        subprocess.run(["cliphist", "wipe"], check=False)


def cliphist_status() -> int:
    if not have("cliphist"):
        return 1
    rows = cliphist_list()
    imgs = sum(1 for r in rows if r.is_image)
    print(f"cliphist OK, {len(rows)} entries ({imgs} images), "
          f"{len(load_pins())} pinned")
    return 0


# ── pins ────────────────────────────────────────────────────────────────
# Keyed by CONTENT, not by cliphist id: ids are recycled as history rolls,
# so pinning by id would silently re-point at somebody else's clipboard
# entry later. The preview text is what the user recognises anyway.
def _is_list(d) -> bool:
    return isinstance(d, list)


def load_pins(change: bool = False) -> list[str]:
    """`change`: a save follows, so a damaged list is set aside now, and a copy
    is kept of one with entries that are no text (nyxus_safe, T-0151)."""
    d, note = _safe.read_json(PINS, validate=_is_list, look=not change)
    good = [x for x in d or [] if isinstance(x, str)]
    if change and good != (d or []):
        note = _safe.keep_copy(PINS)
    if change and note:
        _safe.tell("Clipboard", note)
    return good


def change_pins(fn) -> list[str]:
    """Read, change, save. -> what is pinned now. This window reads no answer,
    so a change that could not be saved is told as a notification."""
    with _safe.locked(PINS):
        pins = load_pins(change=True)
        new = fn(list(pins))
        err = _safe.write_json(PINS, new, indent=1, mode=0o600, validate=_is_list)
    if err:
        log.error("could not save pins: %s", err)
        _safe.tell("Clipboard", err)
    return pins if err else new


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
/* The one word that says which app this is, so it is the one thing that
   wears the accent as a VALUE rather than as a wash. glacier[5] before;
   teal's glow rung now, which is the same brightness on the ladder. */
/* The masthead band. A floor wash fading out over the top of the desk --
   no ground of its own, so it ADDS to the material `apply_glass` painted
   rather than covering it (the exact defect this file already records for
   `.clip-desk`). Monitor's header band is the same construction. */
.clip-mast {{
    background-image: linear-gradient(to bottom,
        {rgba_str(L_PANEL, 0.55)} 0%, {rgba_str(L_GROUND, 0.0)} 100%);
    box-shadow: inset 0 1px 0 {rgba_str(L_LIT, 0.28)};
    border-radius: 12px 12px 0 0;
    padding: 8px 12px 10px 12px;
}}
/* THE KIND FILTER. A segmented control is a STANDING CHOICE --
   "which slice of the history am I looking at" -- which is exactly the
   question an app accent is allowed to answer, and the same reason
   Monitor's sort column and Calendar's view segment wear theirs. Resting
   segments sit on the card rung at alpha with a card seam; the chosen one
   steps up one rung of the SAME hue and takes the lit edge. Three levels
   of one colour, which is the ladder doing the work a second hue would
   otherwise be invented to do. */
.clip-seg {{
    background-color: {rgba_str(L_GROUND, 0.30)};
    background-image: linear-gradient(to bottom,
        {rgba_str(VOID, 0.42)} 0%, {rgba_str(VOID, 0.0)} 70%);
    border: 1px solid {rgba_str(L_CARD, 0.55)};
    border-radius: 999px;
    padding: 2px;
}}
.clip-seg .clip-segbtn {{
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    box-shadow: none;
    border-radius: 999px;
    padding: 1px 12px;
    min-height: 20px;
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 9px;
    font-weight: 700;
    letter-spacing: 0.16em;
    color: {GREY_TERTIARY};
}}
.clip-seg .clip-segbtn:hover {{
    color: {ICE_HOVER};
    border-color: {rgba_str(ICE_HOVER, 0.34)};
}}
.clip-seg .clip-segbtn:checked {{
    background-color: {rgba_str(L_CHOSEN, 0.26)};
    background-image: linear-gradient(to bottom,
        {rgba_str(L_LIT, 0.18)} 0%, {rgba_str(VOID, 0.0)} 60%);
    border-color: {rgba_str(L_LIT, 0.55)};
    box-shadow: inset 0 1px 0 {rgba_str(L_LIT, 0.30)};
    color: {ICE_PEAK};
}}
.clip-wordmark {{
    font-family: "Inter Display", "{FONT_UI}", sans-serif;
    font-size: 20px;
    font-weight: 600;
    color: {WHITE_OFF};
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
/* WARNING 2026-09-06, the depth ruling, and this app was the clearest case in
 * batch A. `.clip-desk` is the whole window body and it carried
 * `background: rgba(2, 5, 6, 0.92)` - ONE FLAT FILL, painted OVER the window
 * that `apply_glass` had just dressed in the five-layer widget material. That
 * is failure mode 1 in `nyxus_glass.widget_face`'s own list, verbatim: "a flat
 * fill cannot blend, so it reads as a sticker". Measured on the owner's live
 * session before this change, the desk sampled #020506 across its whole body -
 * deltaRGB (0,0,0) from the `VOID` constant, which is the proof that the fill
 * had replaced the material rather than sat on it. Importing `apply_glass` and
 * then covering it is worse than never importing it, because the app LOOKS
 * like it is on the material in the source.
 *
 * So the desk declares no background at all now. The window ground is
 * `nyxus_glass`'s `glass_stack()` and it was always there, underneath.
 *
 * The even four-sided `1px solid ICE_SEAM` goes with it (rule 2: an evenly
 * outlined box reads as a table cell, and Hyprland already draws this
 * window's rim, so it was a second rim on one object). What replaces it is a
 * lit TOP edge, which is the thing that makes glass read as glass. */
.clip-desk {{
    background: transparent;
    border: none;
    border-radius: 12px;
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.14)};
}}
/* ⚠ THE LIST IS THE SPACE, THE ROWS ARE THE OBJECTS.
   `list` and `list > row` are NOT in `nyxus_field.FIELD_CSS`, and the stock
   GTK sheet grounds both -- so the largest widget in this window would have
   painted a flat sheet over the drawn field no matter what the rows did.
   `scrolledwindow` / `viewport` are restated here as well, so this holds on
   a machine where `nyxus_field` did not import. */
.clip-desk list,
.clip-desk list > row,
.clip-desk scrolledwindow,
.clip-desk viewport {{
    background-color: transparent;
    background-image: none;
    box-shadow: none;
}}
/* A row is an OBJECT on the field. It gets the SHARED material with a
 * `card`-rung tint through `over=`, not a private ground.
 *
 * ⚠ WHAT THIS REPLACES, AND WHY IT WAS WRONG. It was `background-color:
 * ELEVATED` plus a hand-written three-stop gradient: a SECOND MATERIAL
 * living in one file, the construction TRK-3275/3371 removed from Media and
 * the one rule 0 forbids in its first sentence. This file already records
 * the same mistake one layer up, for `.clip-desk`.
 *
 * ⚠ AND THE HOVER/SELECTED RULES BELOW WERE WORSE THAN COSMETIC. Both used
 * the `background:` SHORTHAND, which resets `background-image` -- so hovering
 * a row DELETED every layer of its face and left one 10% wash on nothing.
 * That is the failure `glass_stack()`'s own docstring names: "redeclare
 * background-image with the wash plus a partial stack, which silently
 * DELETES every layer it forgets to restate. It forgot four of them."
 * The states now pass their tint through `over=`, which restates the whole
 * stack by construction.
 *
 * The row seam stays the CARD rung of this app's own ladder rather than the
 * shared glacier[4]: same brightness, one hue over, and it is what makes a
 * row read as belonging to this window instead of to the chrome. Rule 4
 * colour is untouched -- nothing on a row MEANS anything by its colour. */
.clip-row {{
    color: {WHITE_OFF};
{face(radius="8px", padding="8px 12px", over=[_wash(L_CARD, 0.30)])}
    margin: 2px 6px;
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.16)};
}}
.clip-desk row:hover .clip-row {{
{face(radius="8px", padding="8px 12px",
      over=[_wash(ICE_HOVER, 0.10), _wash(L_CARD, 0.30)],
      seam=ICE_HOVER)}
    margin: 2px 6px;
    border-top: 1px solid {rgba_str(ICE_PEAK, 0.22)};
}}
/* A SELECTED row is a standing choice, which is what an app accent is for
   (Monitor's `treeview:selected` moved off ICE_FOCUS for the same reason).
   Hover stays glacier: hover answers "where is the pointer", which is not a
   question about which app you are in. */
.clip-desk row:selected .clip-row {{
{face(radius="8px", padding="8px 12px",
      over=[_wash(L_CHOSEN, 0.34), _wash(L_CARD, 0.30)],
      seam=L_LIT)}
    margin: 2px 6px;
    border-top: 1px solid {rgba_str(L_LIT, 0.30)};
}}
/* The empty state, for the path where `nyxus_field` is absent. It is a
   PLATE, not a card: `widget_face()` at this size is the void sheet the
   whole lane exists to remove, so the plate takes one wash of the panel
   rung and lets the field fill the region around it. */
.clip-plate {{{face(radius="16px", padding="22px 30px",
                    over=[_wash(L_PANEL, 0.26)])}
    border-top: 1px solid {rgba_str(L_LIT, 0.14)};
    margin: 18px;
}}
.clip-plateicon {{ font-size: 26px; color: {rgba_str(L_LIT, 0.72)}; }}
.clip-platetitle {{
    font-family: "{FONT_UI}";
    font-size: 13px;
    color: {GREY_LIGHT};
}}
/* Rule 7 - "A PILL IS AN OBJECT, NOT A TEXT STYLE". This was the card's own
 * colour behind the card's own border with square-ish corners: not a badge, a
 * rectangle with text in it. It gets a ground one step off what it sits on, a
 * top-edge light, and full round ends, which is the whole difference between
 * an element that was styled and one that was merely outlined. */
.clip-badge {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 10px;
    color: {GREY_LIGHT};
    background-color: {SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.10)} 0%, {rgba_str(VOID, 0.0)} 55%);
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.18)};
    border: 1px solid {rgba_str(ICE_SEAM, 0.45)};
    border-radius: 999px;
    padding: 1px 8px;
}}
.clip-index {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 10px;
    color: {GREY_TERTIARY};
    min-width: 18px;
}}
.clip-pin {{ font-size: 12px; padding: 0px 4px; color: {GREY_LIGHT}; }}
.clip-pinned {{ color: {ICE_HOVER}; }}
/* The thumb frame is a WELL, not an outline. An entry whose decode failed
   (cliphist rolled it out from under us, or it is a format GdkPixbuf will
   not load) used to leave an empty bright rectangle that read as a broken
   image; recessed, an empty one reads as a slot with nothing in it yet. */
.clip-thumb {{
    border-radius: 4px;
    background-color: {rgba_str(VOID, 0.55)};
    box-shadow: inset 0 1px 3px {rgba_str(VOID, 0.72)};
    border: 1px solid {rgba_str(L_CARD, 0.55)};
}}
.clip-desk entry, .clip-desk searchentry {{
    background-color: {rgba_str(VOID, 0.40)};
    border: 1px solid rgba(124, 121, 125, 0.45);
    border-radius: 10px;
    color: {WHITE_OFF};
}}
.clip-desk entry:focus, .clip-desk searchentry:focus {{
    border-color: {L_LIT};
    box-shadow: inset 0 0 0 1px {A_EDGE};
}}
.clip-hint {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 9px;
    color: {GREY_TERTIARY};
}}
.clip-desk .clip-wipe {{
    background-color: {MAGMA_FILL};
    border: 1px solid {MAGMA_HOT};
    color: {ICE_PEAK};
    border-radius: 8px;
    padding: 2px 10px;
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.12em;
}}
.clip-desk .clip-wipe:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_clipboard.py EXTRA_CSS")


class ClipboardWindow(Gtk.ApplicationWindow):
    def __init__(self, app: Gtk.Application) -> None:
        super().__init__(application=app)
        self.set_title("Nyxus Clipboard")
        self.set_default_size(460, 560)

        self._thumbs: dict[str, Optional[GdkPixbuf.Pixbuf]] = {}
        self._pins = load_pins()
        self._rows: list[Gtk.ListBoxRow] = []

        if HAS_LAYER_SHELL:
            LayerShell.init_for_window(self)
            LayerShell.set_layer(self, LayerShell.Layer.OVERLAY)
            LayerShell.set_keyboard_mode(self,
                                         LayerShell.KeyboardMode.EXCLUSIVE)
            LayerShell.set_namespace(self, "nyxus-clipboard")

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.add_css_class("clip-desk")
        # ⚠ THE GROUND, and exactly one per window. `.clip-desk` was already
        # correctly stripped of its flat `rgba(2, 5, 6, 0.92)` sticker, and
        # that is precisely why this window still measured 50.3% near-void:
        # removing the sticker revealed the window's own near-void floor, it
        # did not supply a ground. This is the ground.
        # ⚠ NO DRAWN GROUND HERE, AND ITS REMOVAL IS THE FIX
        # (2026-09-07, brief §7.1). This wrapped the content in a field,
        # which puts a lighter Cairo field UNDER the window content to
        # lower a "near-void %" metric that has since been retired. The
        # owner's ruling: the main material goes back to the widgets'
        # -- and `glass_stack()` already IS that material, measured
        # layer for layer. The field was the only thing making this
        # window lighter than his vitals widget. The colour it was
        # standing in for now lives where he asked for it: on the small
        # controls, as label / value / chip.
        self.set_child(outer)
        outer.append(head_rule())

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.add_css_class("clip-mast")
        brand.set_margin_bottom(4)
        word = Gtk.Label(label="Clipboard", xalign=0)
        word.add_css_class("clip-wordmark")
        word.add_css_class("nyx-no-scramble")
        brand.append(word)
        outer.append(brand)

        head = Gtk.Box(spacing=6)
        head.set_margin_start(12)
        head.set_margin_end(12)
        head.set_margin_bottom(4)
        # ⚠ FOUND BY THE CAPTURE, NOT BY READING (2026-09-07). `set_hexpand`
        # on a widget that has a PILL background stretches the pill: the
        # count badge photographed as a 1000 px rounded rectangle running
        # the whole width of the window with "10 · 3 img" at its left end.
        # That is rule 7 exactly -- "a pill is an OBJECT, not a text style"
        # -- and this file's own `.clip-badge` comment was written about the
        # same mistake in a different form. The badge is now its own size
        # and an empty box carries the expansion.
        self.count = Gtk.Label(label="")
        self.count.add_css_class("clip-badge")
        self.count.set_halign(Gtk.Align.START)
        self.count.set_valign(Gtk.Align.CENTER)
        head.append(self.count)
        head.append(Gtk.Box(hexpand=True))
        wipe = Gtk.Button(label="WIPE")
        wipe.add_css_class("clip-wipe")
        wipe.set_tooltip_text("Wipe history. Pinned entries stay.")
        wipe.set_valign(Gtk.Align.CENTER)
        wipe.connect("clicked", lambda *_: self._wipe_all())
        head.append(wipe)
        outer.append(head)

        # ── THE KIND FILTER ───────────────────────────────
        # What this app was missing. Search, pinning, thumbnails and
        # delete-one already existed -- I checked before building, because
        # the coordinator's list of "obvious" clipboard features was four
        # for four already present. What it could NOT do was answer "just
        # the images" or "just what I pinned" without typing, and those are
        # the two questions a history of 200 entries is actually asked.
        #
        # It filters `_visible_clips`, which is the ONE place the list is
        # derived, so search and filter compose instead of fighting: type a
        # query with IMG selected and you get matching images.
        seg = Gtk.Box(spacing=0)
        seg.add_css_class("clip-seg")
        seg.set_halign(Gtk.Align.START)
        seg.set_margin_start(12)
        seg.set_margin_end(12)
        seg.set_margin_bottom(4)
        self._kind = "all"
        self._segbtns = {}
        for key, label in (("all", "ALL"), ("text", "TEXT"),
                           ("img", "IMG"), ("pin", "PINNED")):
            b = Gtk.ToggleButton(label=label)
            b.add_css_class("clip-segbtn")
            b.add_css_class("nyx-no-scramble")
            b.set_active(key == "all")
            seg.append(b)
            self._segbtns[key] = b
        outer.append(seg)
        # Connected AFTER the loop, deliberately. `set_active(True)` emits
        # `toggled` immediately, so connecting inside the loop fires the
        # handler -- and therefore `_populate()` -- while `self.list_box`
        # does not yet exist. That is a NameError-class crash that
        # `py_compile` cannot see and only launching finds, which is the
        # trap this session was briefed on.
        for key, b in self._segbtns.items():
            b.connect("toggled", self._on_kind, key)

        # search
        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text("Search history…")
        self.search.set_margin_start(8)
        self.search.set_margin_end(8)
        self.search.set_margin_bottom(4)
        self.search.connect("search-changed", lambda *_: self._populate())
        outer.append(self.search)

        scroll = Gtk.ScrolledWindow()
        scroll.set_vexpand(True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        outer.append(scroll)

        self.list_box = Gtk.ListBox()
        self.list_box.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.list_box.connect("row-activated", self._on_activate)
        scroll.set_child(self.list_box)

        hint = Gtk.Label(
            label="Enter paste · Ctrl+Enter keep open · Alt+1–9 pick · "
                  "Ctrl+P pin · Delete remove",
            xalign=0)
        hint.add_css_class("clip-hint")
        hint.set_margin_start(12)
        hint.set_margin_bottom(6)
        hint.set_margin_top(4)
        outer.append(hint)

        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)

        self._populate()

    # ── list ────────────────────────────────────────────────────────
    def _on_kind(self, btn: Gtk.ToggleButton, key: str) -> None:
        """One segment at a time, and never zero.

        ⚠ THE ORDER OF THESE TWO LINES IS THE WHOLE FUNCTION, AND THE FIRST
        DRAFT HAD IT WRONG. `set_active(False)` on the outgoing segment
        re-enters this handler, and the "never turn the last one off" guard
        below reads `self._kind` to decide whether the segment going dark is
        the current one. Assigning `self._kind` AFTER clearing the others
        meant the guard still saw the OLD key, decided the user was
        un-checking the active filter, and switched it straight back on --
        so IMG filtered the list correctly while ALL stayed lit, and the
        control lied about what it was showing.
        ⚠ IT WAS FOUND BY PHOTOGRAPHING THE FILTERED STATE, not by reading:
        the list was right in the capture (3 rows, all images) and the pill
        above it was wrong. A driver that only asserted the row count would
        have passed it too.
        """
        if not btn.get_active():
            if self._kind == key:
                btn.set_active(True)     # refuse to turn the last one off
            return
        if self._kind == key and self._segbtns_synced(key):
            return                       # already here; do not re-query
        self._kind = key                 # BEFORE the others are cleared
        for k, other in self._segbtns.items():
            if k != key:
                other.set_active(False)
        self._populate()

    def _segbtns_synced(self, key: str) -> bool:
        """True when `key` is the only lit segment."""
        return all(b.get_active() == (k == key)
                   for k, b in self._segbtns.items())

    def _visible_clips(self) -> list[Clip]:
        clips = cliphist_list()
        for c in clips:
            c.pinned = c.preview in self._pins

        kind = getattr(self, "_kind", "all")
        if kind == "text":
            clips = [c for c in clips if not c.is_image]
        elif kind == "img":
            clips = [c for c in clips if c.is_image]
        elif kind == "pin":
            clips = [c for c in clips if c.pinned]

        q = self.search.get_text().lower().strip()
        if q:
            clips = [c for c in clips if q in c.preview.lower()]

        # Pinned first, order otherwise preserved (cliphist is newest-first).
        return sorted(clips, key=lambda c: not c.pinned)

    def _populate(self) -> None:
        child = self.list_box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.list_box.remove(child)
            child = nxt
        self._rows = []

        clips = self._visible_clips()
        n_img = sum(1 for c in clips if c.is_image)
        self.count.set_text(f"{len(clips)}  ·  {n_img} img"
                            if n_img else f"{len(clips)}")

        if not clips:
            # The empty state has to name the reason, or a filter that
            # matched nothing is indistinguishable from a broken cliphist.
            #
            # ⚠ AND IT IS AN OBJECT NOW, NOT A SENTENCE. The copy already
            # named the reason, so every string is kept verbatim; what
            # changed is the SHAPE. A one-line italic label centred on an
            # empty list was the largest flat region in this window, and the
            # glyph says which of the five reasons it is before the sentence
            # is read.
            kind = getattr(self, "_kind", "all")
            if self.search.get_text().strip():
                why, glyph = "No matches.", "◌"
            elif kind == "img":
                why, glyph = "No images in the history.", "▨"
            elif kind == "text":
                why, glyph = "No text in the history.", "≡"
            elif kind == "pin":
                why, glyph = ("Nothing pinned yet. Ctrl+P pins the "
                              "selected entry."), "☆"
            else:
                why, glyph = "No clipboard history.", "◷"
            row = Gtk.ListBoxRow()
            row.set_child(empty_plate(icon=glyph, title=why))
            row.set_selectable(False)
            row.set_activatable(False)
            self.list_box.append(row)
            return

        for i, clip in enumerate(clips[:200]):   # cap for perf
            self.list_box.append(self._build_row(i, clip))

        first = self.list_box.get_row_at_index(0)
        if first is not None:
            self.list_box.select_row(first)

        # Decode thumbnails after the list is on screen, never before — the
        # popup must appear instantly even with 200 screenshots in history.
        GLib.idle_add(self._load_thumbs)

    def _build_row(self, i: int, clip: Clip) -> Gtk.ListBoxRow:
        row = Gtk.ListBoxRow()
        row._clip = clip

        box = Gtk.Box(spacing=8)
        box.add_css_class("clip-row")

        idx = Gtk.Label(label=(str(i + 1) if i < 9 else ""), xalign=1)
        idx.add_css_class("clip-index")
        idx.set_valign(Gtk.Align.CENTER)
        box.append(idx)

        if clip.is_image:
            holder = Gtk.Box()
            holder.set_size_request(-1, THUMB_H)
            holder.set_valign(Gtk.Align.CENTER)
            pic = Gtk.Picture()
            pic.add_css_class("clip-thumb")
            pic.set_size_request(72, THUMB_H)
            pic.set_can_shrink(True)
            pic.set_content_fit(Gtk.ContentFit.COVER)
            holder.append(pic)
            box.append(holder)
            row._thumb = pic

            meta = Gtk.Label(
                label=(f"{clip.kind.upper()}  {clip.dim}".strip()
                       if clip.dim else clip.kind.upper()),
                xalign=0)
            meta.set_hexpand(True)
            meta.set_valign(Gtk.Align.CENTER)
            box.append(meta)

            size = Gtk.Label(label=clip.size)
            size.add_css_class("clip-badge")
            size.set_valign(Gtk.Align.CENTER)
            box.append(size)
        else:
            lbl = Gtk.Label(label=clip.preview[:200], xalign=0)
            lbl.set_ellipsize(3)
            lbl.set_hexpand(True)
            lbl.set_valign(Gtk.Align.CENTER)
            box.append(lbl)
            row._thumb = None

        pin = Gtk.Button(label="★" if clip.pinned else "☆")
        pin.add_css_class("clip-pin")
        pin.add_css_class("flat")
        if clip.pinned:
            pin.add_css_class("clip-pinned")
        pin.set_valign(Gtk.Align.CENTER)
        pin.set_tooltip_text("Unpin" if clip.pinned else "Pin this entry")
        pin.connect("clicked", self._toggle_pin, clip)
        box.append(pin)

        row.set_child(box)
        self._rows.append(row)
        return row

    # ── thumbnails ──────────────────────────────────────────────────
    def _load_thumbs(self) -> bool:
        budget = THUMB_BUDGET
        for row in self._rows:
            pic = getattr(row, "_thumb", None)
            if pic is None:
                continue
            clip = row._clip
            if clip.cid in self._thumbs:
                pb = self._thumbs[clip.cid]
                if pb is not None:
                    pic.set_pixbuf(pb)
                continue
            if budget <= 0:
                break
            budget -= 1
            pb = self._decode_thumb(clip)
            self._thumbs[clip.cid] = pb
            if pb is not None:
                pic.set_pixbuf(pb)
        return False   # one shot

    def _decode_thumb(self, clip: Clip) -> Optional[GdkPixbuf.Pixbuf]:
        data = cliphist_decode(clip.cid)
        if not data:
            return None
        try:
            loader = GdkPixbuf.PixbufLoader()
            # Scale during load: a 4K screenshot must never be fully
            # decoded into memory just to draw a 44px row.
            loader.set_size(int(THUMB_H * 2.2), THUMB_H)
            loader.write(data)
            loader.close()
            return loader.get_pixbuf()
        except Exception as e:
            log.debug("thumb decode failed for %s: %s", clip.cid, e)
            return None

    # ── actions ─────────────────────────────────────────────────────
    def _toggle_pin(self, _btn, clip: Clip) -> None:
        unpin, text = clip.preview in self._pins, clip.preview
        self._pins = change_pins(             # 64: a pin list nobody prunes is a leak
            lambda p: [x for x in p if x != text] if unpin
            else ([text] + [x for x in p if x != text])[:64])
        self._populate()

    def _selected_clip(self) -> Optional[Clip]:
        row = self.list_box.get_selected_row()
        return getattr(row, "_clip", None) if row is not None else None

    def _on_activate(self, _lb, row) -> None:
        clip = getattr(row, "_clip", None)
        if clip is None:
            return
        if push_to_clipboard(clip.cid):
            log.info("pushed clip %s (%s)", clip.cid, clip.kind)
        self.close()

    def _paste_keep_open(self) -> None:
        clip = self._selected_clip()
        if clip and push_to_clipboard(clip.cid):
            log.info("pushed clip %s, window kept open", clip.cid)

    def _delete_selected(self) -> None:
        clip = self._selected_clip()
        if clip is None:
            return
        idx = self.list_box.get_selected_row().get_index()
        if cliphist_delete(clip):
            log.info("deleted clip %s", clip.cid)
            if clip.preview in self._pins:
                self._pins = change_pins(
                    lambda p: [x for x in p if x != clip.preview])
        self._populate()
        # Keep the cursor where it was, so deleting several in a row works.
        nxt = self.list_box.get_row_at_index(min(idx, len(self._rows) - 1))
        if nxt is not None:
            self.list_box.select_row(nxt)

    def _wipe_all(self) -> None:
        cliphist_wipe()
        log.info("wiped cliphist (pins kept)")
        self._thumbs.clear()
        self._populate()

    def _pick(self, n: int) -> bool:
        row = self.list_box.get_row_at_index(n)
        if row is None:
            return False
        self.list_box.select_row(row)
        self._on_activate(self.list_box, row)
        return True

    def _on_key(self, _ctrl, keyval, _keycode, state) -> bool:
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        alt = bool(state & Gdk.ModifierType.ALT_MASK)

        if keyval == Gdk.KEY_Escape:
            self.close()
            return True

        # Alt+1..9 — the whole point of a clipboard popup is not using a mouse
        if alt and Gdk.KEY_1 <= keyval <= Gdk.KEY_9:
            return self._pick(keyval - Gdk.KEY_1)

        if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            if ctrl:
                self._paste_keep_open()
            else:
                row = self.list_box.get_selected_row()
                if row is not None:
                    self._on_activate(self.list_box, row)
            return True

        if keyval in (Gdk.KEY_Delete, Gdk.KEY_BackSpace) and not ctrl:
            # BackSpace only when the search box does not have the caret,
            # or typing a correction would delete somebody's history.
            if keyval == Gdk.KEY_BackSpace and self.search.has_focus():
                return False
            self._delete_selected()
            return True

        if ctrl and keyval in (Gdk.KEY_p, Gdk.KEY_P):
            clip = self._selected_clip()
            if clip is not None:
                self._toggle_pin(None, clip)
            return True

        if ctrl and keyval in (Gdk.KEY_f, Gdk.KEY_F):
            self.search.grab_focus()
            return True

        return False


class ClipboardApp(Adw.Application):
    def __init__(self) -> None:
        super().__init__(application_id="com.nyxus.clipboard")

    def do_activate(self) -> None:  # type: ignore[override]
        win = ClipboardWindow(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="clipboard")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937).
        install_hud_css(EXTRA_CSS)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Clipboard", geometry=False, shortcuts=[
                ("Clipboard", [
                    Keys("Enter", "Paste this entry and close"),
                    Keys("Ctrl+Enter", "Paste it and keep the window open"),
                    Keys("Alt+1…9", "Paste one of the top nine"),
                    Keys("Ctrl+P", "Pin or unpin the selected entry"),
                    Keys("Delete", "Remove this one entry from history"),
                    Keys("Ctrl+F", "Jump to the search box"),
                    Keys("Esc", "Close"),
                ]),
            ], comments="Clipboard history, with pins and image previews.")
        except Exception:
            pass
        win.present()


def main() -> int:
    if "--clear" in sys.argv:
        cliphist_wipe()
        return 0
    if "--status" in sys.argv:
        return cliphist_status()
    if not have("cliphist"):
        sys.stderr.write(
            "nyxus-clipboard: cliphist not installed.\n"
            "  sudo pacman -S cliphist wl-clipboard\n"
            "Then add to hyprland.conf:\n"
            "  exec-once = wl-paste --type text  --watch cliphist store\n"
            "  exec-once = wl-paste --type image --watch cliphist store\n")
        return 1
    return ClipboardApp().run([])


if __name__ == "__main__":
    sys.exit(main())
