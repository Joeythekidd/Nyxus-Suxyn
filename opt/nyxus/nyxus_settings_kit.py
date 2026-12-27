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
"""nyxus_settings_kit — THE ONE Settings layout, as widgets (WIP-651).

The owner's directive, verbatim: "can we some how up date the lay out of
setting and all its pages ECT to some how match the lay out or style of
the fluid swirls and the background image pages so everything will then
match correctly all pages and how they all lay out ... it wont feel like
thi sside is better then the other side and you cant favor it because it
will all then be uniform." He ordered the work split across agents with
"all the same exact layout" — so the layout is built ONCE, here, and the
section agents may only ASSEMBLE pages from these pieces. A page that
hand-rolls its own grid or card is the drift this module exists to end.

The design language (from the two pages he approved — the fluid-swirl
playground and the wallpaper review page):

  * near-black blue ground; items sit on a slightly lifted card surface
    with a subtle edge. The card's own edge is the interactive rung of
    the edge ladder (EDGE_IDLE) and the footer rule is the structural
    one (EDGE_STRUCTURAL) — NYXUS GLASS rev 3 §1.4. Both were the plum
    rim CHROME_BORDER until 2026-08-17; it measured 2.27:1 on the void,
    the dullest rung in the palette, and it was the reason the layout
    read magenta-outlined while the swirls behind it read bright
    (docs/ui/NYXUS_GLASS_ADDENDUM_SCREENS.md Part B defect 1);
  * every pickable item is a NAMED card — bold name, one-line dim note,
    small mono slug where a machine name exists;
  * grids of uniform cards with one consistent gap;
  * a 1px CARD_RULE hairline under headers — the widgets' own separator.
    ⚠ This WAS "the teal→plum sweep", the five SWEEP stops as a 2px bar.
    The owner ruled it out on 2026-09-07: it was the most saturated element
    in the window, and the widgets it is supposed to mirror carry no such
    object. See the .nyx-kit-sweep rule for the measurement;
  * numbered chips where order or choice matters;
  * a live preview chip where the content itself moves — supplied by
    nyxus_swirl_preview's visibility-gated player via live_paint_chip().
    This module NEVER duplicates that player; it only slots it in.

PURE PRESENTATION. Nothing here owns a preference, writes a file, or
spawns a process. Pages keep their existing save paths (settings.json
single-writer patterns, app prefs through nyxus_app_specs' seam — gate
13uq's contract is untouched). A NamedCard is a Gtk.Button: the page
connects "clicked" and does what it always did.

COLOURS. Everything is a token: the sweep, rim, ink and radius come from
nyxus_palette (13q11 canonises every hex against theme/accent.json), and
the surfaces come from the libadwaita named colours (@card_bg_color,
@window_fg_color) that nyxus_chrome / the host app's own sheet already
define from shell/Theme.qml's ladder — so this file holds no surface
value that could drift from the material (the 13vd trap).

PRIORITY. install_kit_css() registers at PRIORITY_USER + 3 — above
CHROME_CSS (USER), glass (USER+1) and the calendar (USER+2) — because a
kit class must mean the same thing in every window that uses it. Every
selector is scoped to .nyx-kit-* classes, so nothing outside the kit's
own widgets is touched at that rank.

Shared by nyxus_settings.py (and any future kit consumer — the wizard's
pickers are the intended next one). Ships in BOTH trees byte-identical
(the two-copy rule; audit.sh item 15 walks the union and fails on drift).
"""

from __future__ import annotations

import math
from typing import Callable, List, Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
from gi.repository import Adw, Gdk, Gtk, Pango  # noqa: E402

# ── tokens (single source: nyxus_palette ← theme/accent.json) ────────────
# The fallbacks mirror nyxus_settings.py's own fallback block — every hex
# is a stop accent.json names, because this file ships in airootfs and
# gate 13q11 scans it like everything else.
# ⚠ TEN HAND-TYPED HEXES USED TO SIT IN AN `except` UNDER THIS IMPORT,
# INCLUDING A WHOLE COPY OF `SWEEP`. Removed for the reason this module
# already states twice for other values: it refuses to run without
# nyxus_glass (see `widget_face` below, which RAISES), nyxus_palette
# installs from the same source directory to the same /opt/nyxus, and a
# fallback that cannot run is not resilience — it is an unreviewed second
# copy of the palette that looks live to every reader after it. Literal
# hexes in fallbacks are what took gate 13q11 from seven reds to fifteen.
from nyxus_palette import (  # type: ignore  # noqa: E402
    EDGE_STRUCTURAL,
    # v1.0, Black from the Glass (owner, 2026-12-18): app chrome is white-only. The kit no longer takes the
    # sweep or the mark from the palette; a badge that MEANS something takes the three meanings below.
    GREEN_OK, LOAD_BUSY, RED_SOFT,
    # The widgets' own hairline, soften(glacier[4], 0.34). Resolved, never
    # retyped: it is what `.nyx-kit-sweep` draws since the 2026-09-07 ruling.
    CARD_RULE,
    WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_TERTIARY,
    RADIUS_CARD, FONT_UI, FONT_DISPLAY,
    # sec.7.2's 60 / 85 ladder — the widgets' own, so a gauge in this kit
    # and a meter row on the desktop band at the same two thresholds.
    load_band,
)

# ── the widget face (TRK-3371) ──────────────────────────────────────────
# The two-layer stack every desktop widget wears: swellGround ramp OVER the
# panelMid paint, glacier[4] seam. Imported so the kit card cannot drift
# from the canonical recipe; the fallback is a transcription of
# nyxus_glass.widget_face() for the same reason the palette fallbacks exist.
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

# ══ THE DETAIL LANGUAGE (TRK-3927, 2026-09-07) ═════════════════════════
#
# ⚠ THIS BLOCK REPLACES A GROUND PASS THE OWNER REJECTED, AND THE REJECTION
# IS THE MOST IMPORTANT THING IN IT. On 2026-09-07 this seat gave Settings'
# rail, pane, header band and cards a lit accent ground and measured the
# window from 55-63% near-void down to 0.1-1.0%. He looked at it and said:
#
#   "everything is supposed to have this look the same as the widgets,
#    that's the theme ... that's why I'm not seeing any change. Those
#    little details everywhere is what needs to be done, NOT THE MAIN
#    MATERIAL. So change the material back to the same as widgets and only
#    change those type of areas that I sent to you."
#
# ⚠ SO "NEAR-VOID PERCENTAGE" WAS THE WRONG METRIC AND IT IS RETIRED HERE.
# A window that measures 60% near-void can be exactly right, because the
# desktop widgets themselves are mostly flat dark ground — that IS the
# material. Lighting the ground did not make the app look more like a
# widget; it made it look less like one, which is why he could not see the
# change he asked for even though every number moved.
#
# ⚠ THE GOLD STANDARD IS THE VITALS WIDGET, and it is worth stating what it
# actually does, because it is the opposite of a ground pass: glacier
# LABELS, pale VALUES, a pale catch-light riding the meter fill, sparklines
# — every one of them a small element, all of them on a PLAIN DARK GROUND.
# The clock widget is huge pale numerals over a glacier progress bar. The
# calendar widget is a glacier ring on today and glacier weekend numbers on
# a flat dark ground. In all three the ground is dark and flat and the life
# comes entirely from the details.
#
# ── ⚠ WHY THESE RULES ARE HERE AND NOT IN THE HOST APP'S SHEET ────────
#
# Not tidiness — cascade. `etc/skel/.config/gtk-4.0/gtk.css` paints
# `button`, `switch`, `check` and `radio` at PRIORITY_USER (800), and
# `nyxus_settings.py` installs at PRIORITY_APPLICATION + 100 = 700. IN GTK
# PRIORITY BEATS SPECIFICITY, so a `button` or `switch` rule written in
# that sheet is read, honoured and silently overruled from another file:
# `scripts/audit.sh` item 22 fails exactly that and it is right.
#
# This module installs at USER + 3 — above the skel sheet, nyxus_chrome
# (USER) and nyxus_glass (USER + 1) — so it is the ONE rank in this app's
# stack where a control rule actually reaches a pixel. Every selector below
# is a descendant rooted at a class the Settings window already carries, so
# nothing outside that window is touched at that rank.
from nyxus_palette import (accent_depth, rgba_str, hex_to_rgba_tuple,
                           GLACIER, WHITE_PURE as _WP)

#: The app whose family the kit's own widgets wear. This IS the Settings
#: layout kit, and its other consumers (the wizard's pickers, the wallpaper
#: studio) are Settings-adjacent surfaces, so its details take Settings'
#: family rather than inventing a neutral one.
#: ⚠ AND THIS IS THE FIRST TIME ANYTHING IN THE SETTINGS STACK ACTUALLY
#: RESOLVES ITS ACCENT. `nyxus_palette.APP_ACCENTS` has assigned Settings
#: teal since the map was written; the app mentioned teal in prose fourteen
#: times and called `app_accent()` zero times, so not one pixel of it was
#: ever derived from that assignment.
KIT_ACCENT_ID = "settings"
_ACC = accent_depth(KIT_ACCENT_ID)

#: ⚠ TEAL IS 0.0 DEG FROM THE BUILD'S CALM COLOUR AND ITS `lit` STOP IS
#: GLACIER — #5cc6ea, 11.7 deg from the glacier seam every widget in the
#: build already wears. So for this app the accent is not a second hue laid
#: over the material; it IS the material's own light, which is exactly why
#: the details below read as "the same look as the widgets".
DETAIL_LIT = _ACC["lit"]            # the glacier rung — labels, rings, fills
DETAIL_STATE = _ACC["card"]         # solid, for a control that IS selected
DETAIL_PEAK = GLACIER[6]            # #fbf4ff — the catch-light, never a fill
DETAIL_LABEL = GLACIER[5]           # #d9d5ff — a label, per the vitals widget
DETAIL_EDGE = rgba_str(_ACC["lit"], 0.55)
DETAIL_SEAM = rgba_str(_ACC["lit"], 0.22)
DETAIL_QUIET = rgba_str(GREY_TERTIARY, 0.78)
DETAIL_WASH = rgba_str(_ACC["lit"], 0.12)


def _hex255(h: str):
    """`hex_to_rgba_tuple` returns 0..1 floats for Cairo; contrast work is
    done in 0..255 because that is the space a capture is in."""
    return tuple(v * 255.0 for v in hex_to_rgba_tuple(h)[:3])


def _luminance(c):
    def ch(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = (ch(x) for x in c)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b) -> float:
    la, lb = _luminance(a), _luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def assert_detail_legible() -> None:
    """Every DETAIL rung clears its floor against the ground it lands on.

    ⚠ COMPUTED, not stated beside the values, and it has already earned its
    place: the confirming pill's first fill was `chosen` #0aa2d6, against
    which WHITE_PURE measures 2.94:1 — under the 4.5:1 text floor, on the
    most-clicked control on a Settings page. That is the #891955 shape
    exactly, a legal member of the palette in the one role its own numbers
    forbid. `card` #026282 measures 6.84:1 and is what ships.

    The ground here is the widgets' own material, which composites to
    (3, 6, 7) at its head — measured off a rendered capture, not assumed.
    """
    ground = (3, 6, 7)
    for name, value, floor, on in (
            ("DETAIL_LABEL", DETAIL_LABEL, 4.5, ground),
            ("DETAIL_PEAK", DETAIL_PEAK, 4.5, ground),
            ("DETAIL_LIT", DETAIL_LIT, 4.5, ground),
            ("pill type on DETAIL_STATE", _WP, 4.5, _hex255(DETAIL_STATE)),
    ):
        got = contrast(_hex255(value) if isinstance(value, str) else value,
                       on if isinstance(on, tuple) else _hex255(on))
        if got < floor:
            raise RuntimeError(
                "detail rung %s measures %.2f:1 against %s — under the "
                "%.1f:1 floor" % (name, got, on, floor))


assert_detail_legible()

# The one gap every CardGrid uses. Change it here or nowhere.
GRID_GAP = 12

_KIT_CSS = f"""
/* ── nyxus_settings_kit — every rule scoped to .nyx-kit-* ───────────── */

/* ── THE RULE UNDER A HEADER — OWNER RULING, 2026-09-07 ───────────────
   It WAS the five SWEEP stops at full strength across a 2px line, and
   measured on his own screen
   (docs/proof/rulings-0907/rul0907-before-settings.png, y=302) it rendered
   rgb(10,161,213) -> rgb(7,77,150) -> rgb(28,10,171) -> rgb(72,25,126) ->
   rgb(145,31,110): chroma (S x V) 0.796 at its teal end and a saturated
   magenta at the other, the most saturated element anywhere in that window
   and the widest one. WIP-651 put it there as "the identity as a 2px line";
   the identity is now the MATERIAL, and the widgets carry no such object.

   The owner's ruling is that it goes. What replaces it is the widgets' own
   rule and nothing invented: `MonthCalendar.qml` / `Widgets.qml` separate
   with `CARD_RULE` = soften(glacier[4], 0.34), one pixel, no gradient
   (brief sec.7.4, "Rules: 1px CARD_RULE"). Settings' app accent is the teal
   family, so this is also the quiet end of its own accent ladder rather
   than a foreign colour: `app_accent("settings")["base"]` IS #0aa2d6, the
   stop this gradient used to START at before it ran to magenta.

   `SWEEP` WAS still imported for the badge KINDS until 2026-12-18 (white-only chrome) —
   those are semantic stops on small chips, not a bar. The class keeps its
   name because it is the one implementation and every consumer calls
   `SweepRule()`; renaming it in six places is how a second one gets made. */
.nyx-kit-sweep {{
    background: {CARD_RULE};
    min-height: 1px;
    border-radius: 0;
}}

/* Page headers that adopted the sweep drop their old flat underline. */
.nyx-page-header.nyx-kit-underlined {{
    border-bottom-color: transparent;
    box-shadow: none;
}}

/* Section headers (PageScaffold / SectionHeader). */
.nyx-kit-sec-title {{
    font-family: '{FONT_DISPLAY}', '{FONT_UI}', sans-serif;
    font-size: 15px;
    font-weight: 700;
    letter-spacing: 0.3px;
    color: {WHITE_PURE};
}}
.nyx-kit-sec-note {{
    font-size: 12px;
    color: {GREY_TERTIARY};
}}

/* The named card. Overrides every property the host app's generic
   `button` rule sets, because a card is not a pill. It stays a BUTTON —
   only its face changes: the flat @card_bg_color + `background-image:
   none` pair explicitly killed the widget stack, so the card read as a
   sticker next to every widget. Now it wears widget_face() whole
   (TRK-3371); states lay light OVER that stack, never a new fill. */
button.nyx-kit-card {{{widget_face(radius=f"{RADIUS_CARD}px", padding="0")}
    color: @window_fg_color;
    transition: border-color 160ms ease, box-shadow 160ms ease;
}}
button.nyx-kit-card:hover {{{widget_face(radius=f"{RADIUS_CARD}px",
                                         padding="0", seam=GREY_LIGHT)}
    color: @window_fg_color;
}}
/* Selected ring — 0-blur, edges do the work, halos are banned (§12.2). */
button.nyx-kit-card.selected {{
    border-color: {WHITE_PURE};   /* selected is the one light (was the rose mark) */
    box-shadow: 0 0 0 1px {WHITE_PURE};
}}
.nyx-kit-card-foot {{
    /* A divider inside a card is STRUCTURAL, and §1.4 says structural is
       neutral, not accent. Was the plum rim at full strength; the card
       keeps its definition from its own EDGE_IDLE border above, so this
       rule can be as quiet as a divider is meant to be. WIP-520's point
       — that a long line must never take the plum at full weight — is
       preserved and generalised: no structural line takes it at all. */
    border-top: 1px solid {EDGE_STRUCTURAL};
    padding: 7px 10px 8px;
}}
.nyx-kit-card-name {{
    font-size: 13px;
    font-weight: 700;
    color: {WHITE_OFF};
}}
.nyx-kit-card.selected .nyx-kit-card-name {{
    color: {WHITE_PURE};
}}
.nyx-kit-card-note {{
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
.nyx-kit-card-slug {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 10px;
    letter-spacing: 0.06em;
    color: {GREY_TERTIARY};
}}

/* The number chip — where order or choice position matters. */
.nyx-kit-numchip {{
    font-family: "{FONT_UI}", sans-serif; font-feature-settings: "tnum";
    font-size: 10px;
    font-weight: 700;
    color: {WHITE_OFF};
    background-color: alpha(#c2bec3, 0.30);   /* the label tone (was the rose mark) */
    /* The chip's FILL stays the mark (owner's ruling: pinning is
       legitimate and it clears the 3:1 floor for fills). Only its edge
       moves, and a badge is not interactive, so it takes structural. */
    border: 1px solid {EDGE_STRUCTURAL};
    border-radius: 999px;
    padding: 0px 7px;
}}

/* ══ THE SETTINGS DETAIL PASS (TRK-3927) ════════════════════════════
   Everything below is a SMALL ELEMENT on the widgets' own flat dark
   ground. No rule here paints a rail, a pane, a page body or a window:
   that material is the theme and it is not this pass's to touch.

   ⚠ Descendant selectors throughout, rooted at classes the Settings window
   already carries. Two reasons and both matter: at USER + 3 a bare
   `button` rule would reach every window in the process, and `audit.sh`
   item 22 deliberately does not model a combinator, so a descendant
   selector is skipped on both sides rather than guessed at. */

/* ── the confirming pill ────────────────────────────────────────────
   "Apply", "Enable", "Turn it on".
   ⚠ THE CLASS `nyx-pill-ok` WAS APPLIED AT NINE SITES ACROSS
   nyxus_settings.py AND nyxus_settings_pages_system.py AND DECLARED IN NO
   FILE IN THIS TREE — passed as `css=` to `action_row()` as if it were a
   state style, doing nothing at all, so the most-clicked control on a page
   fell through to the generic button for as long as the class has
   existed. Grepped across every .py and .css here: applied, never
   declared.
   A pill reports a STATE, so it is a SOLID with no alpha — audit item 23's
   own discriminator, alpha means seam and solid means state. */
button.nyx-kit-pill-ok,
button.nyx-pill-ok {{
    background-image: none;
    background-color: rgba(7, 6, 9, 0.34); /* finish 2026-09-08 */
    border: 1px solid {DETAIL_LABEL}; /* finish 2026-09-08 */
    border-radius: 999px;
    color: {DETAIL_LABEL}; /* finish 2026-09-08 */
    font-weight: 700;
    padding: 4px 14px;
    box-shadow: none; /* finish 2026-09-08 */
}}
button.nyx-kit-pill-ok:hover,
button.nyx-pill-ok:hover {{
    border-color: #dcd8dc; /* finish 2026-09-08 */
    background-image: linear-gradient(to bottom, rgba(244, 240, 244, 0.06), rgba(244, 240, 244, 0.06)); /* finish 2026-09-08 */
    box-shadow: none; /* finish 2026-09-08 */
}}
/* ⚠ DISABLED IS NOT "INVISIBLE". libadwaita's default is `opacity: 0.45`,
   which over the widgets' dark ground takes a control to within a point or
   two of the window — an unavailable control and a hole in the page looked
   the same. A disabled control keeps its SHAPE and loses its LIFE. */
button.nyx-kit-pill-ok:disabled,
button.nyx-pill-ok:disabled {{
    background-image: none;
    background-color: transparent;
    border-color: {EDGE_STRUCTURAL};
    color: {DETAIL_QUIET};
    opacity: 1;
}}

/* ⚠ THE SEGMENTED SELECTOR, THE SWITCH, THE TOOLBAR BUTTON, THE SECTION
   HEADS, THE ROW TYPE LADDER, THE EMPTY ROW AND THE DISABLED RULE WERE ALL
   WRITTEN HERE AND HAVE BEEN WITHDRAWN. They are not missing work; they
   are another lane's work, and leaving mine in would have deleted theirs.

   `nyxus_settings.py` was found at 15:10 being rewritten by a concurrent
   seat doing this same pass: it resolves `app_accent("settings")` into
   SET_LIT / SET_STATE / SET_EDGE / SET_FOCUS, gives `switch:checked` the
   meter's pale catch-light, moves the row's three states onto alpha of one
   rung, and makes keyboard focus visible. This module installs at
   PRIORITY_USER + 3 and that sheet at 700, so every rule here naming the
   same control would have WON — and their work would have sat in the file,
   correct, and never reached a pixel. That is the WIP-783 shape and it does
   not stop being it because my copy is the one that renders.

   ⚠ THE FINDING I OWE THEM IS THE OPPOSITE ONE, AND IT IS WORTH MORE THAN
   THE RULES: their pass is at 700 and the skel sheet paints `switch`,
   `button`, `check` and `radio` at PRIORITY_USER. `scripts/audit.sh` item
   22 has already failed two of their declarations by name -- the
   background-color and the background-image on `switch:checked`.
   Priority beats specificity, so that pass cannot reach a pixel from where
   it is written — it needs a second provider above 800, exactly as the
   pill below does. Filed in CHECKLIST.md rather than fixed in their file. */

/* Kit groups keep libadwaita's own structure; the kit only sets the
   uniform breathing room so every page carries the same rhythm. */
preferencesgroup.nyx-kit-group > box > label.title {{
    letter-spacing: 0.3px;
}}
"""

_kit_provider: Optional[Gtk.CssProvider] = None


def install_kit_css() -> None:
    """Register the kit stylesheet once per display. Idempotent."""
    global _kit_provider
    if _kit_provider is not None:
        return
    display = Gdk.Display.get_default()
    if display is None:
        return
    prov = Gtk.CssProvider()
    try:
        prov.load_from_data(_KIT_CSS.encode("utf-8"))
    except Exception:
        return
    Gtk.StyleContext.add_provider_for_display(
        display, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
    _kit_provider = prov


# ──────────────────────────────────────────────────────────────────────
# Widgets
# ──────────────────────────────────────────────────────────────────────
class SweepRule(Gtk.Box):
    """The 1px CARD_RULE hairline. Use under headers; never as a box edge.

    ⚠ The name is historical and the class name with it: this drew the
    teal→plum SWEEP until the owner ruled it out on 2026-09-07. Both are
    kept because six call sites name them and a rename is how a second
    implementation gets made. What it paints is in `.nyx-kit-sweep`.
    """

    def __init__(self) -> None:
        super().__init__()
        self.add_css_class("nyx-kit-sweep")
        self.set_hexpand(True)


class SectionHeader(Gtk.Box):
    """Title (+ optional one-line note) over the sweep rule."""

    def __init__(self, title: str, note: str = "") -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        t = Gtk.Label(label=title, xalign=0)
        t.add_css_class("nyx-kit-sec-title")
        self.append(t)
        if note:
            n = Gtk.Label(label=note, xalign=0, wrap=False)
            n.set_ellipsize(Pango.EllipsizeMode.END)
            n.add_css_class("nyx-kit-sec-note")
            self.append(n)
        self.append(SweepRule())


class PageScaffold(Gtk.Box):
    """The uniform page rhythm for kit consumers OUTSIDE SectionPage
    (dialogs, the wizard). Inside nyxus_settings, SectionPage already IS
    the scaffold — header, scroll, footer trio — and pages must not wrap
    it in a second one."""

    MARGIN_SIDE = 28
    MARGIN_TOP = 22
    MARGIN_BOTTOM = 24
    SPACING = 20

    def __init__(self) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL,
                         spacing=self.SPACING)
        self.set_margin_start(self.MARGIN_SIDE)
        self.set_margin_end(self.MARGIN_SIDE)
        self.set_margin_top(self.MARGIN_TOP)
        self.set_margin_bottom(self.MARGIN_BOTTOM)

    def add_header(self, title: str, note: str = "") -> SectionHeader:
        h = SectionHeader(title, note)
        self.append(h)
        return h

    def add(self, widget: Gtk.Widget) -> None:
        self.append(widget)


class KitGroup(Adw.PreferencesGroup):
    """The one way a Settings page declares a group: title + one-line
    note, libadwaita structure (search and a11y intact), kit rhythm."""

    def __init__(self, title: str = "", note: str = "") -> None:
        super().__init__(title=title, description=note)
        self.add_css_class("nyx-kit-group")


class NumberChip(Gtk.Label):
    """Small round position marker for ordered cards."""

    def __init__(self, number: int) -> None:
        super().__init__(label=str(number))
        self.add_css_class("nyx-kit-numchip")
        self.set_valign(Gtk.Align.CENTER)


class ColorSwatch(Gtk.DrawingArea):
    """A flat colour preview for NamedCard, drawn by cairo — no per-hex
    CSS providers, no priority games. `hex_color` must be a palette stop
    (the caller's data already is; this widget just paints it)."""

    def __init__(self, hex_color: str, w: int = 108, h: int = 56) -> None:
        super().__init__()
        self._rgb = self._parse(hex_color)
        self.set_content_width(w)
        self.set_content_height(h)
        self.set_draw_func(self._draw)

    @staticmethod
    def _parse(h: str):
        s = h.lstrip("#")
        if len(s) == 3:
            s = "".join(c * 2 for c in s)
        try:
            return tuple(int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
        except ValueError:
            return (0.953, 0.933, 0.949)   # #f3eef2, the words

    def _draw(self, _area, cr, w: int, h: int) -> None:
        r, g, b = self._rgb
        cr.set_source_rgb(r, g, b)
        cr.rectangle(0, 0, w, h)
        cr.fill()


class RadialGauge(Gtk.DrawingArea):
    """One reading as a dial: a track ring, a value arc, a number inside.

    The owner, 2026-08-16, sent fourteen references (the IQON dashboard,
    the Steam client, three glassmorphism kits) and every one of them puts
    a DIAL where this build put a text pill. A dial is read at a glance;
    a pill has to be parsed. Same data, less work for the person.

    ⚠ `pct=None` IS NOT ZERO AND IS NOT DRAWN AS ONE. An empty dial and a
    dial reading 0% look identical, and "0% used" is a reassuring thing to
    show someone whose disk you actually failed to read. Unknown draws the
    track alone with `?` inside and takes the `unknown` colour, which is
    the same rule `read_vitals()` and every Home verdict already follow:
    never fake green. The one image the owner sent that was about design
    rather than looks — "users don't remember beautiful interfaces, they
    remember easy experiences" — is the argument for the dial AND for the
    refusal to draw one when there is nothing true to put in it.

    Cairo's toy text API is used deliberately: a Pango layout per gauge
    would be three more objects on a page that rebuilds its whole strip on
    every map, and the centre string here is never longer than `100%`.
    """

    #: ⚠ THE ARC'S COLOUR IS NOW DECIDED BY ITS VALUE, NOT BY THE CALLER.
    #: This table used to be the whole answer and it produced the defect a
    #: caged capture caught on 2026-09-07: the HOME deck showed Memory at
    #: 67% in teal and Storage at 81% in `danger` PINK — a reading two
    #: thirds of the way up drawn as calm, a reading four fifths of the way
    #: up drawn in the rose the owner has complained about by name, and the
    #: two gauges telling opposite stories about comparable loads because
    #: two different call sites happened to pass different `kind` strings.
    #:
    #: sec.7.2 is explicit and it is the widgets' own construction: a meter
    #: bands off ITS VALUE at 60 and 85 — glacier calm, gold busy, magma
    #: hot — and `nyxus_palette.load_band()` is that ladder. A gauge is a
    #: meter bent into a circle, so it gets the same ladder rather than a
    #: second opinion about what a number means. This is also the rule that
    #: keeps a dial quiet: pink at 81% is a loud detail AND a wrong one.
    #:
    #: The table survives for the two cases that genuinely are not loads:
    #: `unknown`, and any caller that has a semantic the value cannot carry.
    KINDS = {
        # v1.0, Black from the Glass (owner, 2026-12-18): app chrome is white-only.
        # ok / warn / danger are meanings and keep a colour each (green, amber, the look's red); info is not one.
        "ok":      GREEN_OK,
        "info":    GREY_LIGHT,
        "warn":    LOAD_BUSY,
        "danger":  RED_SOFT,
        "unknown": GREY_TERTIARY,
    }

    def __init__(self, pct: Optional[float], center: str = "",
                 kind: str = "ok", size: int = 84,
                 banded: bool = True) -> None:
        super().__init__()
        # Clamped, not trusted: a load average over ncpu can exceed 1.0 and
        # an arc drawn past a full turn overlaps itself and reads as a
        # SMALLER value than a saturated one.
        self._pct = (None if pct is None
                     else max(0.0, min(100.0, float(pct))))
        self._center = center if center else ("?" if pct is None else "")
        if self._pct is None:
            hexc = self.KINDS["unknown"]
        elif banded:
            # `hot=` carries the caller's semantic INTO the ladder instead
            # of around it: an inverted scale (battery, free space) says so
            # and still lands on one of the three shared rungs, so there is
            # never a fourth colour on a dial.
            hexc, _peak = load_band(self._pct,
                                    hot=(kind == "danger"))
        else:
            hexc = self.KINDS.get(kind, GREY_LIGHT)
        self._rgb = ColorSwatch._parse(hexc)
        self.set_content_width(size)
        self.set_content_height(size)
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, w: int, h: int) -> None:
        cx, cy = w / 2.0, h / 2.0
        rad = min(w, h) / 2.0 - 7.0
        if rad <= 0:
            return
        cr.set_line_width(6.0)

        # The track is always drawn, including for unknown — a card with no
        # ring at all reads as "this card is broken" rather than "this
        # reading is unavailable".
        # ⚠ new_path() BEFORE EVERY arc(), and this is not defensive noise.
        # cairo's arc() appends a LINE from the current point to the arc's
        # start whenever a current point exists, and show_text() leaves
        # one. Drawing several gauges through a single reused context —
        # which is exactly what the proof harness does, and what any future
        # caller sharing a snapshot would do — therefore drew a hairline
        # THROUGH the dials. Caught by looking at the rendered PNG, not by
        # a gate: the laws all passed while the picture was wrong.
        cr.new_path()
        cr.set_source_rgba(0.702, 0.686, 0.706, 0.22)   # the same grey, hue out
        cr.arc(cx, cy, rad, 0.0, 2.0 * math.pi)
        cr.stroke()

        if self._pct is not None:
            r, g, b = self._rgb
            cr.set_source_rgb(r, g, b)
            start = -math.pi / 2.0          # twelve o'clock, clockwise
            cr.new_path()
            cr.arc(cx, cy, rad, start,
                   start + 2.0 * math.pi * (self._pct / 100.0))
            cr.stroke()

        if self._center:
            r, g, b = ColorSwatch._parse(
                WHITE_OFF if self._pct is not None else GREY_TERTIARY)
            cr.set_source_rgb(r, g, b)
            cr.select_font_face(FONT_UI)
            cr.set_font_size(max(11.0, rad * 0.62))
            ext = cr.text_extents(self._center)
            cr.move_to(cx - ext.width / 2.0 - ext.x_bearing,
                       cy - ext.height / 2.0 - ext.y_bearing)
            cr.show_text(self._center)


def gauge_preview(pct: Optional[float], center: str = "",
                  kind: str = "ok") -> Gtk.Widget:
    """A RadialGauge centred in NamedCard's preview slot.

    Mirrors the home module's own `_pill_preview` margins exactly, so a
    card carrying a dial and a card carrying a pill line up in the same
    grid row rather than sitting at two different heights.
    """
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    box.set_halign(Gtk.Align.CENTER)
    box.set_valign(Gtk.Align.CENTER)
    box.set_margin_top(14)
    box.set_margin_bottom(6)
    box.append(RadialGauge(pct, center, kind))
    return box


class NamedCard(Gtk.Button):
    """One pickable item: optional preview on top, then the named footer
    (bold name · one-line dim note · small mono slug) over the plum rim.

    `value` is what a click means; the page connects "clicked" and keeps
    its existing save path. `set_selected` drives the ring. `preview` is
    any Gtk widget — a Gtk.Picture, a ColorSwatch, or the live paint chip
    from live_paint_chip(); the kit never animates anything itself.
    """

    def __init__(self, name: str, note: str = "", slug: str = "",
                 value: str = "", preview: Optional[Gtk.Widget] = None,
                 number: Optional[int] = None) -> None:
        super().__init__()
        self.value = value or slug or name
        self.preview = preview
        self.add_css_class("nyx-kit-card")
        self.set_overflow(Gtk.Overflow.HIDDEN)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        if preview is not None:
            preview.set_hexpand(True)
            body.append(preview)

        foot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        foot.add_css_class("nyx-kit-card-foot")

        name_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        if number is not None:
            name_row.append(NumberChip(number))
        nl = Gtk.Label(label=name, xalign=0)
        nl.set_ellipsize(Pango.EllipsizeMode.END)
        nl.add_css_class("nyx-kit-card-name")
        nl.set_hexpand(True)
        name_row.append(nl)
        foot.append(name_row)

        if note:
            sub = Gtk.Label(label=note, xalign=0)
            sub.set_ellipsize(Pango.EllipsizeMode.END)
            sub.add_css_class("nyx-kit-card-note")
            foot.append(sub)
        if slug:
            sl = Gtk.Label(label=slug, xalign=0)
            sl.set_ellipsize(Pango.EllipsizeMode.END)
            sl.add_css_class("nyx-kit-card-slug")
            foot.append(sl)

        body.append(foot)
        self.set_child(body)

    def set_selected(self, on: bool) -> None:
        # The card's own ring IS the selection language. A preview that
        # can draw its own ring (SwirlChip) is deliberately NOT told to —
        # two rings on one card is the double-divider defect (WIP-520)
        # in miniature.
        if on:
            self.add_css_class("selected")
        else:
            self.remove_css_class("selected")


class CardGrid(Gtk.FlowBox):
    """The one grid. Uniform gap, homogeneous cells, no FlowBox selection
    (the ring is the selection language, driven by the page)."""

    def __init__(self, max_per_line: int = 6, min_per_line: int = 2) -> None:
        super().__init__()
        self.set_selection_mode(Gtk.SelectionMode.NONE)
        self.set_homogeneous(True)
        self.set_valign(Gtk.Align.START)
        self.set_max_children_per_line(max_per_line)
        self.set_min_children_per_line(min_per_line)
        self.set_column_spacing(GRID_GAP)
        self.set_row_spacing(GRID_GAP)
        for m in ("top", "bottom", "start", "end"):
            getattr(self, f"set_margin_{m}")(8)
        self.cards: List[NamedCard] = []

    def add_card(self, card: NamedCard,
                 on_click: Optional[Callable] = None) -> NamedCard:
        if on_click is not None:
            card.connect("clicked", on_click)
        self.append(card)
        self.cards.append(card)
        return card

    def select_value(self, value: str) -> None:
        """Put the ring on the card whose value matches, off the rest."""
        for c in self.cards:
            c.set_selected(c.value == value)


def grid_row(grid: CardGrid) -> Adw.PreferencesRow:
    """Wrap a CardGrid so it slots into a KitGroup as one wide row."""
    row = Adw.PreferencesRow()
    row.set_activatable(False)
    row.set_selectable(False)
    row.set_child(grid)
    return row


def live_paint_chip(layer: str, motion: str = "ambient",
                    w: int = 108, h: int = 72) -> Optional[Gtk.Widget]:
    """The live-preview integration point (WIP-646). Returns the shipped
    visibility-gated SwirlChip, or None when nyxus_swirl_preview is
    unavailable — the caller falls back to its non-live construction.
    The player is NEVER duplicated here."""
    try:
        from nyxus_swirl_preview import SwirlChip
    except Exception:
        return None
    return SwirlChip(layer=layer, motion=motion, chip_w=w, chip_h=h)
