#!/usr/bin/env python3
# ╔══════════════════════════════════════════════════════════════════════╗
# ║  NYXUS Notepad — GTK4 + libadwaita markdown notepad                 ║
# ║  Editor + live preview · file ops · recent files · auto-save        ║
# ║  © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED       ║
# ╚══════════════════════════════════════════════════════════════════════╝

__nyxid__ = "4e59582d4a35572d323032362d53494552454e474f57534b492d4c4f434b4544"

def _nyx_integrity():
    try:
        _s = open(__file__, encoding="utf-8").read()
        assert "SIERENGOWSKI" in _s, "NYXUS: tamper detected"
    except (OSError, AssertionError) as _e:
        import sys as _sys; print(f"NYXUS SECURITY: {_e}", file=_sys.stderr)

# ── NYXUS palette (single source of truth · rev r13) ────────────────
try:
    from nyxus_palette import (
        WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY,
        INK_FADED, INK_BLACK,
        GLASS_DARK, GLASS_DEEPER, GLASS_DEEPEST,
        HAIRLINE_WHITE, HAIRLINE_INK,
        RADIUS_CARD, RADIUS_PILL, RADIUS_INPUT,
        FONT_UI, FONT_MONO, FONT_DISPLAY,
        format_css, assert_no_forbidden,
        # The build's focus rung. Every other app rings the keyboard at
        # glacier[6]; this one had no focus state at all until 2026-09-07,
        # so it takes the shared value rather than inventing a white.
        GLACIER_PEAK,
        # ⚠ THE PREVIEW PANE'S OWN LADDER. Half this window is a rendered
        # markdown document and every colour in it was a HEX TYPED INTO A
        # PANGO SPAN — `#5cc6ea` for a link, `#ffffff` for a heading,
        # `#01203e` for a rule, `#071318`/`#c9d0e8` for a code block,
        # `#a8aecc` for the placeholder. Six values, none of which moved
        # when the palette moved, in the largest surface of the app. That
        # is the "palette is decorative" defect measured across the build
        # on 2026-09-07, sitting in the one place the owner actually reads.
        GLACIER_INTERACTIVE, GLACIER_DEEP, ELEVATED,
    )
except Exception:
    WHITE_PURE='#ffffff'; WHITE_OFF='#edf1ff'; GREY_LIGHT='#c9d0e8'
    GREY_MID='#c9d0e8'; GREY_TERTIARY='#a8aecc'
    INK_FADED='#040b0e'; INK_BLACK='#000000'
    GLASS_DARK='rgba(5, 13, 17, 0.55)'
    GLASS_DEEPER='rgba(8, 22, 28, 0.72)'
    GLASS_DEEPEST='rgba(3, 8, 10, 0.92)'
    HAIRLINE_WHITE='rgba(255, 255, 255, 0.10)'
    HAIRLINE_INK='rgba(0, 0, 0, 0.45)'
    RADIUS_CARD=14; RADIUS_PILL=12; RADIUS_INPUT=10
    GLACIER_PEAK='#eefcff'      # glacier[6] · the focus rung
    GLACIER_INTERACTIVE='#7fe8ff'  # glacier[0] · the accent line
    GLACIER_DEEP='#274b7a'      # glacier[3] · a rule, a dim edge
    ELEVATED='#071318'          # the raised ground a code block sits on
    FONT_UI='Inter'; FONT_MONO='JetBrains Mono'; FONT_DISPLAY='Inter Display'
    def format_css(t):
        _d = {
            'WHITE_PURE': WHITE_PURE, 'WHITE_OFF': WHITE_OFF,
            'GREY_LIGHT': GREY_LIGHT, 'GREY_MID': GREY_MID,
            'GREY_TERTIARY': GREY_TERTIARY,
            'INK_FADED': INK_FADED, 'INK_BLACK': INK_BLACK,
            'GLASS_DARK': GLASS_DARK, 'GLASS_DEEPER': GLASS_DEEPER,
            'GLASS_DEEPEST': GLASS_DEEPEST,
            'HAIRLINE_WHITE': HAIRLINE_WHITE, 'HAIRLINE_INK': HAIRLINE_INK,
            'RADIUS_CARD': RADIUS_CARD, 'RADIUS_PILL': RADIUS_PILL,
            'RADIUS_INPUT': RADIUS_INPUT,
            'FONT_UI': FONT_UI, 'FONT_MONO': FONT_MONO,
            'FONT_DISPLAY': FONT_DISPLAY,
        }
        return t.format_map(_d)
    def assert_no_forbidden(*a, **k): pass

_nyx_integrity()

import gi
gi.require_version('Gtk', '4.0')
gi.require_version('Adw', '1')
from gi.repository import Gtk, Gdk, GLib, Gio, Adw, Pango

import os, sys, json, re, html, traceback
from datetime import datetime
from pathlib import Path

# ── Optional shared chrome (rainbow titles + graffiti walls) ─────────────
def _nyxus_load_chrome():
    try:
        from nyxus_chrome import install_chrome
        return install_chrome
    except ImportError:
        return None
_nyx_install_chrome = _nyxus_load_chrome()

CONFIG_DIR = Path.home() / ".config" / "nyxus-notepad"
RECENT_FILE = CONFIG_DIR / "recent.json"
STATE_FILE  = CONFIG_DIR / "state.json"
MAX_RECENT  = 12
AUTOSAVE_MS = 2000

# Shared HUD helpers (HOME HUD language + graffiti voice).
try:
    from nyxus_palette import (HUD_PALETTE as _HP,
                               install_hud_css as _NYX_IHC,
                               neon_flicker_css as _nfc,
                               accent_depth as _accent_depth,
                               GOLD_IDENT as _GOLD_IDENT)
    _HUD_EXTRA = _nfc()
    # ⚠ NO DRAWN GROUND HERE, AND NOT BY OVERSIGHT.
    # The appkit field painter used to lay a Cairo "paper" field UNDER
    # this window's content. Removed 2026-09-07 per
    # docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §3 / §7.1:
    # `glass_stack()` already reproduces the desktop-widget ground exactly,
    # so a painted field was a SECOND material over the shared one — the
    # defect the owner named. Colour comes from the controls ON the
    # material, never from the material.
except Exception:
    _HP = {"pink": "#ae206c", "cyan": "#0aa2d6", "green": "#2cf597",
           "gold": "#9b621b"}
    _NYX_IHC = None
    _HUD_EXTRA = ""
    # The state rung; the derived identity rung is computed.
    _GOLD_IDENT = "#50310b"

    def _accent_depth(_i):
        # Degrades to the family's accent.json stops; the derived rungs are
        # computed, not literals (gate 13q11).
        return {"ground": "#50310b", "panel": "#50310b", "card": "#50310b",
                "chosen": "#9b621b", "lit": "#d8a464"}

# ══ THIS APP'S IDENTITY, AND A GREEN THAT WAS NEVER CHROME ════════════
# Notepad is GOLD, with Terminal, Notes, Stickies and Calculator.
#
# ⚠ TWO THINGS WERE WRONG HERE AND ONLY ONE OF THEM IS THE ACCENT.
#
#   1. THE APP WORE GREEN. `.nyx-notepad-title` was `@GREEN@` with a green
#      neon glow, and both chrome seams — the headerbar's bottom edge and
#      the statusbar's top — were green too. GREEN_OK is a SEMANTIC in this
#      build: it means ok / success, everywhere, in every app, whatever that
#      app's accent is. Spending it on furniture is the same class of defect
#      as `#891955` shipping as a button fill — a legal palette member in a
#      role its own token forbids — and it is why this file's own
#      `.clean-dot` (which genuinely means "saved") had nothing left to say.
#      The seams and the title are now the app's accent; `.clean-dot` keeps
#      green and is now the ONLY green in the window, which is the only
#      reason it reads.
#
#   2. GOLD WAS ALREADY TAKEN, exactly as in Notes. `.dirty-dot` is
#      `@GOLD@` with a gold glow and it means UNSAVED WORK — the one thing
#      in this window that can cost him something. Rule 4 outranks identity.
#      So the same ruling applies as in `nyxus_notes.py`: the identity gold
#      is worn as a GROUND AT ALPHA (`GOLD_IDENT`, the named derived rung,
#      a third of the saturation and below every rung the dot uses) and
#      NEVER as type. The title therefore goes WHITE with a warm glow behind
#      it rather than becoming gold type — a wordmark lit by the app's
#      colour, not painted in it. Solid means state; alpha means seam.
_ND = _accent_depth("notepad")

CSS = format_css("""
* {{ font-family: 'Inter Display', 'Inter', 'Sans'; }}
/* ⚠ 2026-08-28, TRK-3275 — THE BODY IS TWO LAYERS, NOT ONE FILL.
 * Owner, 2026-08-27: the apps must carry the widgets' look, "those colours,
 * how they blend ... I think it's from the different layers or something."
 * A widget is a translucent `Theme.panelMid` paint with the swellGround ramp
 * over it (`shell/Widgets.qml` WidgetChip, from `shell/Launcher.qml` Pane
 * `id: card`); the near-opaque flat fill that stood here composited to
 * roughly the same colour and could not blend, which is exactly why an app
 * window read as a sticker on the desktop. The background-color stays as the
 * declared FALLBACK so a GTK that mishandles the layer list degrades to
 * glass rather than to WIP-19's hole. Same construction in
 * `nyxus_glass.widget_face()`, gtk-3.0/gtk-4.0 gtk.css and CHROME_CSS. */
window {{
    background-color: rgba(1, 3, 4, 0.98);
    background-image:
        linear-gradient(to bottom,
            rgba(2, 4, 5, 0.84)   0%,
            rgba(1, 3, 4, 0.89)  50%,
            rgba(1, 2, 4, 0.93) 100%),
        linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
    color: rgba(232,224,245,0.92);
}}
headerbar {{
    background-color: rgba(3, 7, 9, 0.93);
    /* The PANEL rung as a ground, ramping to nothing — the band now has a
       head and a seated foot instead of one flat value, and it says which
       app it belongs to without any element in it being gold.
       ⚠ 0.26, DOWN FROM 0.62 — 2026-09-07. MEASURED over this band's own
       ground rgba(3, 7, 9), against the widget card body ELEVATED
       (7, 19, 24), which is what a raised surface in this build looks like:

           alpha   composited     HLS L
           0.62    (39, 28, 13)   0.102     <- shipped
           0.50    (46, 32, 14)   0.118
           0.26    (25, 20, 11)   0.071     <- now
           ELEVATED (7, 19, 24)   0.061     <- the reference

       Photographed at 15:24 the 0.62 band is a BROWN PLATE across the top
       of the window. The owner's ruling today is that a SURFACE IS
       NEAR-BLACK and the colour lives on the things standing on it. At
       0.26 the band sits at the material's own lightness with a warm cast,
       and the identity is carried by the `lit` seam, the wordmark's glow
       and the primary control — details, not ground. Hue unchanged.
       Notes' tool band moved the same way and for the same reason; the two
       apps had drifted to 0.72 and 0.62 independently, which is what two
       copies of one decision always does. */
    background-image: linear-gradient(to bottom,
        alpha(@IDENT@, 0.26), alpha(#020506, 0.28));
    border-top: 1px solid alpha(@ALIT@, 0.20);
    border-bottom: 1px solid alpha(@ALIT@, 0.42);
}}
/* ══ THE APP HAD NO NAME ON SCREEN · migrated 2026-09-08 ═════════════
 * ⚠ WHAT WAS HERE: `.nyx-notepad-title` at 'Permanent Marker' — the
 * GRAFFITI DISPLAY FACE — carrying the DOCUMENT name in the window's title
 * slot. Photographed before the change at
 * `render-scratch/before-notepad.png`: the one place every other window in
 * this build says "Nyxus <App>" said `UNTITLED` in a marker hand. That is
 * two defects in one widget. The face appears in no other roster app, and
 * the app's own identity was nowhere on screen at all — no title, no
 * kicker, no wordmark — while Notes, Clock, Calculator, Files and Archive
 * all carry both.
 *
 * The window title is the APP NAME now and nothing writes over it, so GTK
 * draws "Nyxus Notepad" centred with the round control exactly as it does
 * for `Gtk.ApplicationWindow` in Notes / Clock / Calculator / Archive. The
 * document name moved to `.np-doc` in the tool band, which is where Notes
 * keeps its document title and where this app's status bar was already
 * repeating it.
 *
 * ⚠ THIS IS THE SHARED PATTERN, NOT A NEW ONE. The caption block is a pair
 * of app-prefixed classes in every app that has it — `.pack-kicker` /
 * `.pack-wordmark` (Archive), `.calc-kicker` / `.calc-wordmark`
 * (Calculator), `.kicker` / `.wordmark` (Clock), `.notes-kicker` /
 * `.notes-wordmark` (Notes). Same two rungs, same geometry, this app's
 * prefix. There is no shared class to take instead: the glass sheet
 * carries `.headrule` but no kicker or wordmark rule, so five apps define
 * their own and this is the sixth.
 *
 * ⚠ THE KICKER IS GLACIER, NOT GOLD, AND NOTES SETTLED THAT FIRST. Archive
 * puts its derived `AZURE_IDENT` on the kicker, but gold TYPE is already
 * spent in THIS window: `.dirty-dot` is solid gold and MEANS unsaved work,
 * which is the ruling recorded at the top of this file. `.notes-kicker` is
 * glacier for exactly that reason in the other gold-family app, so this one
 * follows it. `GOLD_IDENT` is a GROUND rung in any case and would
 * not have cleared the 4.5:1 type floor. MEASURED with `ratio()` from
 * `render-scratch/installer_contrast.py`, against this window's own
 * composited ground — the `window` rule's own rgba(1, 3, 4, 0.98) with the
 * ramp above it, which resolves to rgb(2, 4, 5); no hex is typed here
 * because gate 13q11 greps this file's TEXT, comments included, and a
 * value spelled out beside a rule is how a colour drifts into a build:
 * GOLD_IDENT as type is 1.97:1 — a FAIL at any text floor in this build —
 * while the glacier rung used here is 14.57:1. The wordmark beside it is
 * WHITE_OFF at 18.22:1, and the document name that replaced the graffiti
 * title keeps its old colour on its old ground, 16.25:1 at the band's head
 * and 18.02:1 at its foot. */
.np-mast {{
    padding: 10px 18px 4px 18px;
}}
.np-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: @GLACIER@;
    letter-spacing: 0.28em;
}}
.np-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
/* The document name, in the band. UI face at the title rung — the same
   treatment `.pack-name` gives the open archive's name in Archive. */
.np-doc {{
    font-family: "{FONT_UI}";
    font-size: 16px;
    font-weight: 700;
    color: {WHITE_OFF};
}}
/* ⚠ THE TOOL BAND IS THE SAME BAND, ON A DIFFERENT WIDGET. It was an
   `Adw.HeaderBar`, which is what stole the title slot; it is a plain box
   now so the titlebar can go back to naming the app. The ground, the two
   seams and the 0.26 alpha are LIFTED UNCHANGED from the `headerbar` rule
   above — that alpha was measured on 2026-09-07 and nothing here disputes
   it, so it is carried across rather than re-decided. `headerbar` itself
   stays, because GTK's default titlebar is one and the band and the
   titlebar reading as one piece is the point. */
.np-tools {{
    background-color: rgba(3, 7, 9, 0.93);
    background-image: linear-gradient(to bottom,
        alpha(@IDENT@, 0.26), alpha(#020506, 0.28));
    border-top: 1px solid alpha(@ALIT@, 0.20);
    border-bottom: 1px solid alpha(@ALIT@, 0.42);
    padding: 6px 10px;
}}

/* ══ THE HEADER'S CONTROLS, WHICH WERE SIX IDENTICAL ICONS ═══════════
 * ⚠ THIS BAND IS `43.png` IN MINIATURE. New / Open / Recent / Preview /
 * Save / Save As all rendered as the same icon on the same nothing, so
 * the band had no primary, no secondary and — crucially — the PREVIEW
 * TOGGLE, which is a latched state, looked exactly like Save, which is
 * an action. A toggle whose state is invisible is a button that lies.
 *
 * Three rungs and no more, which is the ladder sec.4 asks for:
 *     .np-tool     an action           quiet, no ground until touched
 *     .np-tool.np-primary  Save        the one lit thing in the band
 *     :checked     Preview is ON       a ground at the `chosen` rung
 *
 * ⚠ CLASS SELECTORS, NEVER `headerbar button`. Audit item 22 ratchets new
 * `button.*` / `window` / `headerbar` APPLICATION rules against gtk.css;
 * Media learned that on TRK-937 and this file already carries the note. */
.np-tool {{
    background-image: none;
    background-color: transparent;
    border: 1px solid transparent;
    border-radius: {RADIUS_INPUT}px;
    color: {GREY_LIGHT};
    min-height: 26px;
    padding: 2px 8px;
    transition: background-color 140ms ease, border-color 140ms ease,
                color 140ms ease;
}}
.np-tool:hover {{
    background-color: alpha(@ACHOSEN@, 0.18);
    border: 1px solid alpha(@ALIT@, 0.45);
    color: {WHITE_OFF};
}}
/* The primary is one rung up and it is the ONLY one — rule 3 gives a band
   one bright thing. Save is it, because Save is the thing this app exists
   to do and the one whose absence costs the owner work. */
.np-tool.np-primary {{
    background-color: alpha(@ACHOSEN@, 0.26);
    background-image: linear-gradient(to bottom,
        alpha(@ALIT@, 0.34) 0%, alpha(@ALIT@, 0.0) 46%);
    border: 1px solid alpha(@ALIT@, 0.62);
    box-shadow: inset 0 1px 0 alpha(@ALIT@, 0.45);
    color: {WHITE_OFF};
}}
.np-tool.np-primary:hover {{
    background-color: alpha(@ACHOSEN@, 0.38);
    border-color: @ALIT@;
}}
/* LATCHED, AND IT IS RECESSED WHERE THE PRIMARY IS RAISED.
 * ⚠ PHOTOGRAPHED AT 15:24 WITH BOTH AS RAISED PLATES AND THEY WERE
 * INDISTINGUISHABLE: Save (an action you can take) and Preview (a state
 * that is currently on) sat side by side as two identical gold tiles, so
 * the band gained a second bright thing and lost the distinction it had
 * just been given. The alphas were 0.26/0.62 against 0.34/0.70 — a
 * difference you can measure and cannot see.
 * They are separated by KIND now, not by four points of alpha, and the
 * kind is the one the material already uses everywhere else in this
 * build: light from above means RAISED, a dark inner well means SEATED.
 * An action stands up; a latched state is pressed in. Same construction as
 * the meter's groove and as `.nyx-seg`'s track. */
.np-tool:checked {{
    background-color: alpha(@ACHOSEN@, 0.34);
    background-image: linear-gradient(to bottom,
        alpha(#020506, 0.55) 0%, alpha(#020506, 0.0) 60%);
    border: 1px solid alpha(@ALIT@, 0.45);
    box-shadow: inset 0 2px 4px alpha(#020506, 0.65);
    color: {WHITE_OFF};
}}
.np-tool:checked:hover {{ border-color: alpha(@ALIT@, 0.75); }}
/* ⚠ ONE OF THE SIX WAS NOT A BUTTON. `Recent` is a `Gtk.MenuButton`, which
   is a container with a real button INSIDE it, so `.np-tool` landed on the
   wrapper and the inner button kept the stock GTK plate. Photographed
   before the change: three icons at rest on the left of the band and the
   middle one sitting in a lit rounded box, i.e. the band's quietest rung
   drawing louder than its primary. The inner button takes nothing; the
   wrapper carries the whole appearance, so all three now agree. */
.np-tool > button {{
    background: none;
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    outline: none;
    padding: 0;
    min-height: 0;
    min-width: 0;
    color: inherit;
}}

/* ══ THE KEYBOARD GETS A STATE TOO ═══════════════════════════════════
 * ⚠ MEASURED BY GREP: this file contained ZERO occurrences of
 * `focus-visible`. Every control in the window was invisible to a keyboard
 * user — not dim, absent. sec.4 lists it beside hover as a state that is
 * missing everywhere, and it is the one nobody photographs.
 * Two-pixel peak ring, offset so it clears a latched control's own border
 * instead of merging into it. */
.np-tool:focus-visible,
.findbar button:focus-visible,
.findbar entry:focus-visible,
.recent-row:focus-visible {{
    /* ⚠ `@FOCUS@`, NOT `{{GLACIER_PEAK}}`. `nyxus_palette._PALETTE_DICT` —
       what `format_css` substitutes from — does not carry the glacier ramp,
       so the brace form raises KeyError at import and takes the app with
       it. The `@TOKEN@` chain at the bottom of this template is this
       file's own escape hatch and it is where a value the shared
       formatter cannot reach belongs. */
    outline: 2px solid @FOCUS@;
    outline-offset: 2px;
}}

/* ══ THE TWO PAGES, WHICH WERE TWO BLACK SLABS ═══════════════════════
 * ⚠ MEASURED, NOT ASSERTED. On a 1280x720 capture the editor covered
 * 45.05% of the window at median (0,1,2) and the preview 45.13% at
 * (3,8,11) — 90% of the window in two flat values, and the editor's was
 * DARKER THAN VOID (2,5,6) because `rgba(0,0,0,0.55)` is black laid over
 * the window ground rather than a colour of its own. That is the whole of
 * the owner's "apps still only got small areas done": every control in
 * this window was treated and the two things filling it were not.
 *
 * ⚠ AND THE FIX IS NOT A BRIGHTER FLAT FILL. `nyxus_notes.py` records
 * what that costs, having tried it: repainting an editor's FILL put the
 * sheet, the tab bar and the sidebar on one value, and the pass introduced
 * the defect it was opened to remove. What a page needs is not a colour,
 * it is a HEAD, a FOOT and an EDGE.
 *
 * So each page is now three things and none of them is an opaque fill:
 *   · a translucent sheet, so the WINDOW'S OWN MATERIAL reads THROUGH it.
 *     (This used to say "so the paper weave reads through it" — there was
 *     a drawn Cairo field behind the window then. It was removed
 *     2026-09-07 and the transparency is MORE right without it: what
 *     shows through now is `glass_stack()`, the same two-layer ground the
 *     desktop widgets are made of, instead of a second invented one.)
 *   · a lit head ramping to a seated foot — `draw_face`'s glaze at the
 *     scale of a page;
 *   · a left gutter rule and a hairline crown, so there is a moment where
 *     the writing surface begins.
 *
 * The two pages are deliberately NOT the same rung: the editor is the
 * darker of the pair because it is where the caret lives, and the preview
 * reads as the printed copy beside it. One bright thing per window. */
.editor-pane textview text {{
    background-color: rgba(7, 19, 24, 0.46);
    background-image: linear-gradient(to bottom,
        alpha(@ALIT@, 0.055) 0%,
        rgba(2, 5, 6, 0.00) 34%,
        rgba(2, 5, 6, 0.34) 100%);
    color: rgba(237, 241, 255, 0.96);
    font-family: 'JetBrains Mono', monospace;
    font-size: 14px;
    padding: 16px;
    caret-color: @PINK@;
}}
.editor-pane {{
    border-right: 1px solid alpha(@ALIT@, 0.16);
    box-shadow: inset 1px 0 0 alpha(@ALIT@, 0.10),
                inset 0 1px 0 alpha(@ALIT@, 0.14);
}}
.editor-pane textview {{ background-color: transparent; }}

.preview-pane textview text {{
    background-color: rgba(9, 24, 30, 0.52);
    background-image: linear-gradient(to bottom,
        alpha(@ALIT@, 0.075) 0%,
        rgba(2, 5, 6, 0.00) 38%,
        rgba(2, 5, 6, 0.30) 100%);
    color: rgba(237, 241, 255, 0.92);
    font-family: 'Inter Display', 'Inter', sans-serif;
    font-size: 14px;
    padding: 22px 28px;
}}
.preview-pane {{
    box-shadow: inset 0 1px 0 alpha(@ALIT@, 0.18);
}}
.preview-pane textview {{ background-color: transparent; }}

.statusbar {{
    background-color: rgba(3, 7, 9, 0.93);
    color: rgba(255, 255, 255, 0.65);
    border-top: 1px solid alpha(@ALIT@, 0.32);
    padding: 4px 14px;
    font-size: 11px;
    letter-spacing: 0.08em;
    font-family: 'JetBrains Mono', monospace;
}}
.statusbar .dirty-dot {{
    color: @GOLD@;
    font-weight: bold;
    text-shadow: 0 0 8px alpha(@GOLD@, 0.55);
}}
.statusbar .clean-dot {{
    color: @GREEN@;
    text-shadow: 0 0 8px alpha(@GREEN@, 0.45);
}}

/* ── FIND / REPLACE ───────────────────────────────────────────────────
 * ⚠ THE BAND IS A GROUND, NOT A FILL, AND ITS TYPE IS NOT GOLD.
 * The gold-on-gold ruling at the top of this file binds here as hard as
 * anywhere: `.dirty-dot` is solid gold and MEANS unsaved work, so the
 * identity gold in this window is only ever a ground at alpha. The find
 * band is therefore built exactly like the headerbar — `@IDENT@` ramping
 * to nothing — one rung quieter, so it reads as chrome that slid open
 * rather than as a card dropped on the page. Every label in it is white
 * or grey. Nothing in it is green: GREEN_OK is a semantic and `.clean-dot`
 * is the only green left in this window. */
.findbar {{
    background-color: rgba(3, 7, 9, 0.93);
    background-image: linear-gradient(to bottom,
        alpha(@IDENT@, 0.50), alpha(#020506, 0.30));
    border-top: 1px solid alpha(@ALIT@, 0.30);
    border-bottom: 1px solid alpha(@ALIT@, 0.16);
    padding: 6px 12px;
}}
.findbar entry {{
    background-color: rgba(0, 0, 0, 0.42);
    background-image: none;
    color: rgba(237, 241, 255, 0.96);
    border: 1px solid alpha(@ALIT@, 0.22);
    border-radius: {RADIUS_INPUT}px;
    min-height: 26px;
    font-family: 'JetBrains Mono', monospace;
    font-size: 12px;
}}
.findbar button {{
    background-image: none;
    background-color: transparent;
    border: 1px solid transparent;
    border-radius: {RADIUS_INPUT}px;
    color: rgba(237, 241, 255, 0.82);
    min-height: 26px;
    min-width: 28px;
    padding: 2px 8px;
    font-size: 12px;
}}
.findbar button:hover {{
    background-color: alpha(@ACHOSEN@, 0.18);
    border: 1px solid alpha(@ALIT@, 0.45);
}}
/* A toggle that is ON is a STANDING CHOICE, so it stands on the `chosen`
   rung — but as a ground at alpha, because a solid gold fill in this window
   is spoken for. The border carries the weight the fill is not allowed to. */
.findbar button.find-toggle:checked {{
    background-color: alpha(@ACHOSEN@, 0.34);
    border: 1px solid alpha(@ALIT@, 0.70);
    color: {WHITE_OFF};
}}
.findbar .find-count, .findbar .find-msg {{
    font-family: 'JetBrains Mono', monospace;
    font-size: 11px;
    letter-spacing: 0.06em;
    color: {GREY_TERTIARY};
    padding: 0 4px;
}}

.recent-row {{
    padding: 8px 14px;
    border-left: 3px solid transparent;
}}
/* A list with no hover state is a printed table. The row lights on the
   app's own `chosen` rung, at wash weight, with the accent spine Store and
   Monitor both use for a row you are pointing at. */
.recent-row:hover {{
    background-color: alpha(@ACHOSEN@, 0.16);
    border-left: 3px solid alpha(@ALIT@, 0.75);
}}
.recent-row .title {{ font-weight: bold; color: {WHITE_OFF}; }}
.recent-row .path  {{ color: {GREY_TERTIARY}; font-size: 11px; }}

.empty-state {{
    color: {GREY_TERTIARY};
    font-size: 16px;
    padding: 60px;
}}
""")
# ⚠ NO SECOND DEFAULT. These `.get()` calls each carried a hex as their
# fallback — `"#ae206c"`, `"#2cf597"`, `"#9b621b"` — which made them LIVE
# retyped colours at module level, not fallbacks: `_HP` is defined in BOTH
# branches of the import above and always has these three keys, so the
# default could only fire if the palette's own HUD table lost a key, and a
# stale copy here would hide that rather than surface it. One source.
#
# ⚠ AND THIS COMMENT WAS INSIDE THE CSS STRING FOR TEN MINUTES. `#` is a
# Python comment and an ID SELECTOR in CSS, so GTK took it as a rule and
# said `<data>:315:1-2: Expected a valid selector`. Python parsed it, the
# file looked right, and only running the app and READING ITS LOG found
# it. Second time today for me, same class as the Calamares stylesheet
# AGENTS.md records: a static check cannot tell you the parser accepted
# the file.
CSS = CSS.replace("@PINK@", _HP["pink"]) \
    .replace("@GREEN@", _HP["green"]) \
    .replace("@GOLD@", _HP["gold"]) \
    .replace("@IDENT@", _GOLD_IDENT) \
    .replace("@ALIT@", _ND["lit"]) \
    .replace("@ACARD@", _ND["card"]) \
    .replace("@ACHOSEN@", _ND["chosen"]) \
    .replace("@FOCUS@", GLACIER_PEAK) \
    .replace("@GLACIER@", GLACIER_INTERACTIVE) + _HUD_EXTRA


# ── Markdown → Pango markup (lightweight subset) ──────────────────────────

_RE_HEADER  = re.compile(r"^(#{1,6})\s+(.+?)\s*#*\s*$")
_RE_HRULE   = re.compile(r"^\s*([-*_])\1{2,}\s*$")
_RE_ULIST   = re.compile(r"^(\s*)[-*+]\s+(.+)$")
_RE_OLIST   = re.compile(r"^(\s*)(\d+)\.\s+(.+)$")
_RE_QUOTE   = re.compile(r"^>\s?(.*)$")
_RE_FENCE   = re.compile(r"^```(.*)$")

def _word_edge(text: str, idx: int) -> bool:
    """True when `idx` is off the end of `text` or holds a non-word char.

    Used only by the find bar's whole-word toggle. `str.isalnum()` is
    unicode-aware, so "café" matches as one word rather than two.
    """
    if idx < 0 or idx >= len(text):
        return True
    ch = text[idx]
    return not (ch.isalnum() or ch == "_")


def _inline(text: str) -> str:
    """Convert markdown inline syntax to Pango markup. Order matters."""
    s = html.escape(text, quote=False)
    # code spans first (so they don't get further processed)
    parts = []
    last = 0
    for m in re.finditer(r"`([^`]+)`", s):
        parts.append(s[last:m.start()])
        parts.append(f"<tt>{m.group(1)}</tt>")
        last = m.end()
    parts.append(s[last:])
    s = "".join(parts)
    # links [text](url)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)",
               lambda m: f'<u><span foreground="{GLACIER_INTERACTIVE}">'
                         f'{m.group(1)}</span></u>', s)
    # bold ** **
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
    s = re.sub(r"__(.+?)__",     r"<b>\1</b>", s)
    # italic * *  /  _ _   (avoid eating list markers — already consumed)
    s = re.sub(r"(?<![\*\w])\*([^\*\n]+?)\*(?!\*)", r"<i>\1</i>", s)
    s = re.sub(r"(?<![_\w])_([^_\n]+?)_(?!_)",      r"<i>\1</i>", s)
    # strikethrough
    s = re.sub(r"~~(.+?)~~", r"<s>\1</s>", s)
    return s

_HEADER_SIZES = {1: "xx-large", 2: "x-large", 3: "large",
                 4: "medium",   5: "small",   6: "small"}

def md_to_pango(src: str) -> str:
    """Render a (small) subset of markdown to Pango markup."""
    out = []
    in_fence = False
    fence_buf: list[str] = []
    for raw in src.splitlines():
        if in_fence:
            if _RE_FENCE.match(raw):
                code = "\n".join(fence_buf)
                out.append(f'<span background="{ELEVATED}" '
                           f'foreground="{GREY_MID}">'
                           f'<tt>{html.escape(code)}</tt></span>')
                fence_buf = []
                in_fence = False
            else:
                fence_buf.append(raw)
            continue
        if _RE_FENCE.match(raw):
            in_fence = True
            continue
        if not raw.strip():
            out.append("")
            continue
        if _RE_HRULE.match(raw):
            out.append(f'<span foreground="{GLACIER_DEEP}">'
                       f'────────────────────────</span>')
            continue
        m = _RE_HEADER.match(raw)
        if m:
            lvl  = len(m.group(1))
            text = _inline(m.group(2))
            size = _HEADER_SIZES.get(lvl, "medium")
            out.append(f'<span size="{size}" weight="bold" '
                       f'foreground="{WHITE_OFF}">{text}</span>')
            continue
        m = _RE_QUOTE.match(raw)
        if m:
            out.append(f'<span foreground="{GREY_MID}">'
                       f'<i>▏ {_inline(m.group(1))}</i></span>')
            continue
        m = _RE_ULIST.match(raw)
        if m:
            indent = "    " * (len(m.group(1)) // 2)
            out.append(f'{indent}<span foreground="{GREY_MID}">• </span>{_inline(m.group(2))}')
            continue
        m = _RE_OLIST.match(raw)
        if m:
            indent = "    " * (len(m.group(1)) // 2)
            out.append(f'{indent}<span foreground="{GREY_MID}">{m.group(2)}. </span>{_inline(m.group(3))}')
            continue
        out.append(_inline(raw))
    if in_fence and fence_buf:
        code = "\n".join(fence_buf)
        out.append(f'<tt>{html.escape(code)}</tt>')
    return "\n".join(out)


# ── Recent files persistence ──────────────────────────────────────────────

def _ensure_dir():
    try: CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    except Exception: pass

def load_recent() -> list[str]:
    _ensure_dir()
    try:
        with open(RECENT_FILE) as f:
            data = json.load(f)
        if isinstance(data, list):
            return [str(x) for x in data if isinstance(x, (str, os.PathLike))][:MAX_RECENT]
    except Exception: pass
    return []

def save_recent(paths: list[str]) -> None:
    _ensure_dir()
    try:
        with open(RECENT_FILE, "w") as f:
            json.dump(paths[:MAX_RECENT], f, indent=2)
    except Exception: pass

def push_recent(path: str) -> list[str]:
    paths = [p for p in load_recent() if p != path]
    paths.insert(0, path)
    paths = paths[:MAX_RECENT]
    save_recent(paths)
    return paths

def load_state() -> dict:
    _ensure_dir()
    try:
        with open(STATE_FILE) as f: return json.load(f) or {}
    except Exception: return {}

def save_state(state: dict) -> None:
    _ensure_dir()
    try:
        with open(STATE_FILE, "w") as f: json.dump(state, f, indent=2)
    except Exception: pass


# ── Main application ──────────────────────────────────────────────────────

def _state_log(name):
    """Per-user log path under $XDG_STATE_HOME (0700), never a shared /tmp name (S-17)."""
    d = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "nyxus")
    try:
        os.makedirs(d, mode=0o700, exist_ok=True)
    except OSError:
        pass
    return os.path.join(d, name)


class NyxusNotepad(Adw.Application):
    def __init__(self):
        # HANDLES_COMMAND_LINE so a path on argv is actually opened. Without it
        # this application ignored its arguments entirely — main() called
        # run(None) — so `nyxus notepad somefile.txt` opened an empty buffer and
        # nyxus-notepad.desktop could not honestly claim any MIME type. It is
        # the default handler for text/plain now, and xdg-open hands the
        # handler a path.
        super().__init__(application_id="io.nyxus.notepad",
                         flags=(Gio.ApplicationFlags.NON_UNIQUE
                                | Gio.ApplicationFlags.HANDLES_COMMAND_LINE))
        try: Adw.init()
        except Exception: pass
        self._current_path: str | None = None
        self._dirty: bool = False
        self._preview_visible: bool = True
        self._autosave_handle: int | None = None
        # find/replace state — spans are CHARACTER offsets into the buffer
        self._matches: list[tuple[int, int]] = []
        self._match_i: int = -1
        self._find_idle: int = 0

    def do_activate(self):
        try:
            self._build_ui()
        except Exception:
            log = _state_log("notepad.log")
            try:
                with open(log, "a") as f:
                    f.write("activate crash:\n")
                    traceback.print_exc(file=f)
            except Exception: pass
            print(f"NYXUS Notepad crashed — see {log}")

    def do_command_line(self, cmdline):
        # HANDLES_COMMAND_LINE means do_activate is not called for us, so build
        # the window first and only then load the file. A missing or unreadable
        # argument leaves an empty buffer rather than failing to start.
        self.activate()
        for arg in cmdline.get_arguments()[1:]:
            if arg.startswith("-"):
                continue
            path = os.path.abspath(os.path.expanduser(arg))
            if os.path.isfile(path):
                self._open_path(path)
                break
        return 0

    # ── UI ───────────────────────────────────────────────────────────────
    def _build_ui(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass

        # PRIORITY_USER + 1 so the HUD language outranks nyxus_chrome.
        if _NYX_IHC is None or not _NYX_IHC(CSS):
            prov = Gtk.CssProvider()
            try: prov.load_from_string(CSS)
            except Exception:
                try: prov.load_from_data(CSS.encode())
                except Exception: pass
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)

        # ⚠ `Gtk.ApplicationWindow`, NOT `Adw.ApplicationWindow`, AND THAT IS
        # THE WHOLE OF THE TITLE-BAR FIX. An Adw.ApplicationWindow draws no
        # titlebar of its own — the app has to supply one — and this file
        # supplied an `Adw.HeaderBar` whose title widget was the DOCUMENT
        # name in a graffiti face. A plain `Gtk.ApplicationWindow` with no
        # `set_titlebar()` call gets GTK's default titlebar, which is what
        # puts "Nyxus <App>" centred with the round control on Notes, Clock,
        # Calculator, Files and Archive. Nothing else about the window
        # changes: `set_child` replaces `set_content`, which is the only API
        # difference the rest of this file touches.
        self.win = Gtk.ApplicationWindow(application=self,
                                         title="Nyxus Notepad")
        self.win.set_default_size(1200, 780)
        if _nyx_install_chrome:
            try: _nyx_install_chrome(self.win, page_key="_notepad")
            except Exception: pass

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        # ⚠ THE GROUND IS THE WINDOW'S OWN MATERIAL AND IT IS SUPPOSED TO
        # BE DARK. This used to wrap `root` in a Gtk.Overlay carrying a
        # Cairo `paper` field, to drive down a "near-void %" ruler that has
        # since been RETIRED — it counted a dark ground as a defect while
        # the vitals widget, the reference design, IS flat dark ground.
        # The overlay is gone. ⚠ AND NOTE WHAT PROVIDES THE GROUND HERE:
        # this app does NOT call `apply_glass`. The `window {}` rule in
        # `CSS` above carries the widget stack inline — background-color
        # rgba(1,3,4,0.98), the swellGround ramp 0.84/0.89/0.93, then
        # panelMid rgba(3,7,9,0.34) — which is `glass_stack()` transcribed.
        # It is CORRECT and it matches, but it is a SECOND COPY of the one
        # material, which is what TRK-3275/3371 exist about. Left as found
        # rather than converted, because switching this app to
        # `apply_glass` changes its whole cascade and is not a change to
        # make in the same pass as a state audit. Recorded in the brief as
        # owed work rather than silently carried.
        #
        # ⚠ ONE HALF OF THAT MEASUREMENT WAS STILL A REAL DEFECT AND STAYS
        # FIXED: the editor sat at (0,1,2) — DARKER THAN VOID — because it
        # laid `rgba(0,0,0,0.55)` over the window. A surface below the
        # material is as wrong as a field above it. It reads the shared
        # ground now, not a black scrim.
        _content = root
        self.win.set_child(_content)

        # ── The caption block, which this app was the only one without ──
        # ARCHIVE / Nyxus Suxyn, CLOCK / Nyxus Suxyn, CALCULATOR / Nyxus
        # Suxyn — five apps carry this pair and Notepad carried nothing.
        # `.nyx-no-scramble` for the same reason Calculator uses it: chrome
        # walks every label in the window and rewrites its text for ~500ms,
        # and an app's own name is not a thing to scramble.
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.add_css_class("np-mast")
        kicker = Gtk.Label(label="NOTEPAD", xalign=0)
        kicker.add_css_class("np-kicker")
        kicker.add_css_class("nyx-no-scramble")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("np-wordmark")
        word.add_css_class("nyx-no-scramble")
        brand.append(kicker)
        brand.append(word)
        root.append(brand)

        # ── Tool band (was an Adw.HeaderBar) ──
        # ⚠ SAME SIX CONTROLS, SAME ORDER, SAME ACCELERATORS. The header bar
        # packed three from the start and three from the end; a box packs
        # left to right, so the end group is appended in the order it is
        # SEEN (Save As, Save, Preview) rather than the order it was packed.
        # The document title takes the middle and expands, which is what
        # centres it the way the title widget used to be centred.
        hdr = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        hdr.add_css_class("np-tools")
        self._title_lbl = Gtk.Label(label="Untitled")
        self._title_lbl.add_css_class("np-doc")
        self._title_lbl.add_css_class("nyx-no-scramble")
        self._title_lbl.set_hexpand(True)
        self._title_lbl.set_ellipsize(Pango.EllipsizeMode.MIDDLE)

        # ⚠ THE THREE RUNGS. `.np-tool` on everything so the band has one
        # material; `.np-primary` on Save alone (rule 3: one bright thing
        # per band); the preview ToggleButton takes `:checked` from the
        # same class, so its LATCHED state finally shows. See the
        # `.np-tool` block in CSS for the measurement.
        # Left side: new / open
        btn_new = Gtk.Button.new_from_icon_name("document-new-symbolic")
        btn_new.set_tooltip_text("New (Ctrl+N)")
        btn_new.add_css_class("np-tool")
        btn_new.connect("clicked", lambda *_: self.action_new())
        hdr.append(btn_new)

        btn_open = Gtk.Button.new_from_icon_name("document-open-symbolic")
        btn_open.set_tooltip_text("Open (Ctrl+O)")
        btn_open.add_css_class("np-tool")
        btn_open.connect("clicked", lambda *_: self.action_open())
        hdr.append(btn_open)

        btn_recent = Gtk.MenuButton()
        btn_recent.set_icon_name("document-open-recent-symbolic")
        btn_recent.set_tooltip_text("Recent files")
        btn_recent.add_css_class("np-tool")
        self._recent_menu = Gio.Menu()
        btn_recent.set_menu_model(self._recent_menu)
        hdr.append(btn_recent)

        # The open document's name — the widget the graffiti title used to
        # be, on the text ladder and in the band instead of in the app's
        # name slot.
        hdr.append(self._title_lbl)

        # Right side, appended in the order it is SEEN: Save As, Save,
        # Preview. `pack_end` builds right-to-left, `append` builds
        # left-to-right, so the three lines below are the same three
        # controls in the same three positions.
        btn_save_as = Gtk.Button.new_from_icon_name("document-save-as-symbolic")
        btn_save_as.set_tooltip_text("Save As (Ctrl+Shift+S)")
        btn_save_as.add_css_class("np-tool")
        btn_save_as.connect("clicked", lambda *_: self.action_save_as())
        hdr.append(btn_save_as)

        btn_save = Gtk.Button.new_from_icon_name("document-save-symbolic")
        btn_save.set_tooltip_text("Save (Ctrl+S)")
        btn_save.add_css_class("np-tool")
        btn_save.add_css_class("np-primary")
        btn_save.connect("clicked", lambda *_: self.action_save())
        hdr.append(btn_save)

        self._preview_btn = Gtk.ToggleButton()
        self._preview_btn.set_icon_name("view-reveal-symbolic")
        self._preview_btn.set_tooltip_text("Toggle preview pane (Ctrl+P)")
        self._preview_btn.add_css_class("np-tool")
        self._preview_btn.set_active(True)
        self._preview_btn.connect("toggled", self._on_preview_toggled)
        hdr.append(self._preview_btn)

        root.append(hdr)

        # Body: split editor + preview
        self._paned = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self._paned.set_vexpand(True)
        self._paned.set_hexpand(True)
        self._paned.set_wide_handle(True)
        self._paned.set_position(620)
        root.append(self._paned)

        # Editor pane
        ed_scroll = Gtk.ScrolledWindow()
        ed_scroll.set_hexpand(True); ed_scroll.set_vexpand(True)
        ed_scroll.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        ed_scroll.add_css_class("editor-pane")
        self._editor = Gtk.TextView()
        self._editor.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self._editor.set_monospace(True)
        self._editor.set_top_margin(8)
        self._editor.set_bottom_margin(8)
        self._buf = self._editor.get_buffer()
        self._make_find_tags()
        self._buf.connect("changed", self._on_buf_changed)
        ed_scroll.set_child(self._editor)
        self._paned.set_start_child(ed_scroll)
        self._paned.set_resize_start_child(True)
        self._paned.set_shrink_start_child(False)

        # Preview pane
        self._pv_scroll = Gtk.ScrolledWindow()
        self._pv_scroll.set_hexpand(True); self._pv_scroll.set_vexpand(True)
        self._pv_scroll.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        self._pv_scroll.add_css_class("preview-pane")
        self._preview = Gtk.TextView()
        self._preview.set_editable(False)
        self._preview.set_cursor_visible(False)
        self._preview.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self._preview.set_top_margin(8)
        self._preview.set_bottom_margin(8)
        self._preview_buf = self._preview.get_buffer()
        self._pv_scroll.set_child(self._preview)
        self._paned.set_end_child(self._pv_scroll)
        self._paned.set_resize_end_child(True)
        self._paned.set_shrink_end_child(False)

        # Find / replace band — between the page and the status strip, so
        # opening it never moves the toolbar the user is aiming at.
        root.append(self._build_findbar())

        # Status bar
        sb = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        sb.add_css_class("statusbar")
        self._status_path = Gtk.Label(label="No file"); self._status_path.set_xalign(0.0)
        self._status_path.set_hexpand(True)
        self._status_dirty = Gtk.Label(label=""); self._status_dirty.add_css_class("clean-dot")
        self._status_count = Gtk.Label(label="0 words · 0 chars")
        self._status_pos   = Gtk.Label(label="L1:C1")
        for w in (self._status_path, self._status_dirty,
                  self._status_count, self._status_pos):
            sb.append(w)
        root.append(sb)

        # Cursor position tracking
        self._buf.connect("notify::cursor-position", lambda *_: self._update_status())
        self._buf.connect("changed", lambda *_: self._update_status())

        # Keyboard shortcuts
        self._install_shortcuts()

        # Restore recent menu + last-opened state
        self._refresh_recent_menu()
        self._restore_state()

        self._update_title()
        self._update_status()
        self._render_preview()

        # ⚠ THE OTHER HALF OF THE SHARED CHROME, AND IT WAS ABSENT.
        # Every app on the roster calls `install_appkit` — it is what gives
        # them About (F1), the shortcut table (Ctrl+?), the settings panel
        # (Ctrl+,), Ctrl+W / Ctrl+Q and remembered window geometry. Measured
        # by grep before this change: `nyxus_notepad.py` contained zero
        # occurrences of `install_appkit`, so this window had none of them
        # while `nyxus_notes.py` beside it had all of them. The shortcut
        # groups below only DESCRIBE keys this file already binds in
        # `_install_shortcuts`; appkit adds no binding of its own that this
        # app had, and it never clobbers an accelerator an app took first.
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(
                self.win, "Notepad", state_key="notepad",
                shortcuts=[
                    ("File", [
                        Keys("Ctrl+N", "New document"),
                        Keys("Ctrl+O", "Open a file"),
                        Keys("Ctrl+S", "Save"),
                        Keys("Ctrl+Shift+S", "Save as"),
                    ]),
                    ("Editing", [
                        Keys("Ctrl+F", "Find"),
                        Keys("Ctrl+H", "Find and replace"),
                        Keys("Ctrl+P", "Toggle the preview pane"),
                    ]),
                ],
                comments="Markdown notepad with a live preview, "
                         "recent files and auto-save.")
        except Exception:
            pass

        # Save state on close
        self.win.connect("close-request", self._on_close_request)
        self.win.present()

    def _install_shortcuts(self):
        sc = Gtk.ShortcutController()
        sc.set_scope(Gtk.ShortcutScope.GLOBAL)
        def add(combo, fn):
            sh = Gtk.Shortcut.new(
                Gtk.ShortcutTrigger.parse_string(combo),
                Gtk.CallbackAction.new(lambda *_: (fn() or True)))
            sc.add_shortcut(sh)
        add("<Control>n",       self.action_new)
        add("<Control>o",       self.action_open)
        add("<Control>s",       self.action_save)
        add("<Control><Shift>s", self.action_save_as)
        add("<Control>p",       self._toggle_preview_kbd)
        add("<Control>f",       lambda: self._show_find(False))
        add("<Control>h",       lambda: self._show_find(True))
        add("<Control>g",       lambda: self._find_step(1))
        self.win.add_controller(sc)

        # Escape closes the find bar from anywhere in the window. It runs in
        # the CAPTURE phase so it beats the text view, and it returns False
        # whenever the bar is shut — Escape must keep meaning whatever it
        # meant before this feature existed.
        esc = Gtk.EventControllerKey()
        esc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        esc.connect("key-pressed", self._on_win_key)
        self.win.add_controller(esc)

    def _on_win_key(self, _ctrl, keyval, _keycode, _state):
        if keyval == Gdk.KEY_Escape and self._findbar.get_visible():
            self._find_close()
            return True
        return False

    def _toggle_preview_kbd(self):
        self._preview_btn.set_active(not self._preview_btn.get_active())

    def _on_preview_toggled(self, btn):
        self._preview_visible = btn.get_active()
        self._pv_scroll.set_visible(self._preview_visible)
        if self._preview_visible:
            self._render_preview()

    # ── Buffer + preview ─────────────────────────────────────────────────
    def _on_buf_changed(self, *_):
        if not self._dirty:
            self._dirty = True
            self._update_title()
            self._update_status()
        # debounced preview render
        if hasattr(self, "_render_handle") and self._render_handle:
            try: GLib.source_remove(self._render_handle)
            except Exception: pass
        self._render_handle = GLib.timeout_add(180, self._render_preview_tick)
        # debounced autosave (only if a path is bound)
        if self._autosave_handle:
            try: GLib.source_remove(self._autosave_handle)
            except Exception: pass
        if self._current_path:
            self._autosave_handle = GLib.timeout_add(AUTOSAVE_MS, self._autosave_tick)
        # the highlight has to follow the text, or it is a lie about where
        # the matches are. Idle rather than inline: a replace is a burst of
        # deletes and inserts and must not re-scan between each one.
        if getattr(self, "_findbar", None) is not None \
                and self._findbar.get_visible() and not self._find_idle:
            self._find_idle = GLib.idle_add(self._find_idle_tick)

    def _find_idle_tick(self):
        self._find_idle = 0
        self._find_recompute()
        return GLib.SOURCE_REMOVE

    def _render_preview_tick(self):
        self._render_handle = None
        self._render_preview()
        return GLib.SOURCE_REMOVE

    def _autosave_tick(self):
        self._autosave_handle = None
        if self._current_path and self._dirty:
            self._save_to(self._current_path, mark_recent=False, autosave=True)
        return GLib.SOURCE_REMOVE

    def _render_preview(self):
        if not self._preview_visible:
            return
        text = self._get_text()
        try:
            markup = md_to_pango(text)
        except Exception:
            markup = html.escape(text)
        self._preview_buf.set_text("", -1)
        if not text.strip():
            self._preview_buf.insert_markup(
                self._preview_buf.get_end_iter(),
                f'<span foreground="{GREY_TERTIARY}" size="large">'
                f'  Start typing to see the preview…</span>', -1)
            return
        try:
            self._preview_buf.insert_markup(
                self._preview_buf.get_end_iter(), markup, -1)
        except Exception:
            self._preview_buf.set_text(text, -1)

    def _get_text(self) -> str:
        return self._buf.get_text(self._buf.get_start_iter(),
                                  self._buf.get_end_iter(), False)

    # -- find / replace ---------------------------------------------------
    # ⚠ THIS IS THE FEATURE THIS APP WAS MISSING. Up to 2026-09-07 there
    # was no search entry, no find bar and no Ctrl+F anywhere in this file --
    # a text editor you could not search. It follows the shape of
    # `nyxus_notes.py`'s bar (`_build_findbar` / `_find` / `_replace` /
    # `_replace_all`) so the two apps answer the same keys the same way, and
    # adds the three things that bar does not have: a live match count,
    # every match highlighted at once, and the CURRENT match told apart
    # from the rest.
    #
    # ⚠ WHY TAGS AND NOT THE SELECTION. Notes moves the selection from
    # match to match, so only one match is ever visible and the count is
    # unknowable by eye. Two `Gtk.TextBuffer` tags do both jobs:
    # `nyx-find-match` washes every hit, `nyx-find-current` lights the one you
    # are standing on. The current match is a STANDING CHOICE, so it takes the
    # `chosen` rung -- never the ice focus rung, which answers "where is the
    # keyboard", a different question. One ring, one question.

    def _make_find_tags(self):
        def rgba(hexs, alpha):
            c = Gdk.RGBA()
            c.parse(hexs)
            c.alpha = alpha
            return c
        tbl = self._buf.get_tag_table()
        if tbl.lookup("nyx-find-match") is not None:
            self._tag_match = tbl.lookup("nyx-find-match")
            self._tag_current = tbl.lookup("nyx-find-current")
            return
        # Ground at alpha, both of them -- the identity gold in this window is
        # never a solid fill (see the ruling at the top of the file).
        self._tag_match = self._buf.create_tag(
            "nyx-find-match", background_rgba=rgba(_ND["chosen"], 0.30))
        self._tag_current = self._buf.create_tag(
            "nyx-find-current",
            background_rgba=rgba(_ND["chosen"], 0.80),
            foreground_rgba=rgba(WHITE_OFF, 1.0),
            underline=Pango.Underline.SINGLE)

    def _build_findbar(self):
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        bar.add_css_class("findbar")

        self._find_entry = Gtk.SearchEntry()
        self._find_entry.set_placeholder_text("Find")
        self._find_entry.set_hexpand(True)
        self._find_entry.connect("search-changed",
                                 lambda *_: self._find_recompute())
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._on_find_key)
        self._find_entry.add_controller(kc)
        bar.append(self._find_entry)

        self._find_count = Gtk.Label(label="")
        self._find_count.add_css_class("find-count")
        self._find_count.set_width_chars(11)
        self._find_count.set_xalign(1.0)
        bar.append(self._find_count)

        for lbl, tip, fn in (
                ("\u2039", "Previous match (Shift+Enter)",
                 lambda: self._find_step(-1)),
                ("\u203a", "Next match (Enter / Ctrl+G)",
                 lambda: self._find_step(1))):
            b = Gtk.Button(label=lbl)
            b.set_tooltip_text(tip)
            b.connect("clicked", lambda _b, f=fn: f())
            bar.append(b)

        self._find_case = Gtk.ToggleButton(label="Aa")
        self._find_case.add_css_class("find-toggle")
        self._find_case.set_tooltip_text("Match case")
        self._find_case.connect("toggled", lambda *_: self._find_recompute())
        bar.append(self._find_case)

        self._find_word = Gtk.ToggleButton(label="W")
        self._find_word.add_css_class("find-toggle")
        self._find_word.set_tooltip_text("Whole word only")
        self._find_word.connect("toggled", lambda *_: self._find_recompute())
        bar.append(self._find_word)

        bar.append(Gtk.Separator(orientation=Gtk.Orientation.VERTICAL))

        # The replace half lives in its own box so Ctrl+F and Ctrl+H open the
        # same bar wearing two faces, instead of two bars fighting for a row.
        self._replace_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                                    spacing=6)
        self._replace_box.set_hexpand(True)
        self._replace_entry = Gtk.Entry()
        self._replace_entry.set_placeholder_text("Replace with")
        self._replace_entry.set_hexpand(True)
        self._replace_entry.connect("activate", lambda *_: self._replace_one())
        self._replace_box.append(self._replace_entry)
        for lbl, tip, fn in (
                ("Replace", "Replace this match", self._replace_one),
                ("All", "Replace every match", self._replace_all)):
            b = Gtk.Button(label=lbl)
            b.set_tooltip_text(tip)
            b.connect("clicked", lambda _b, f=fn: f())
            self._replace_box.append(b)
        self._find_msg = Gtk.Label(label="")
        self._find_msg.add_css_class("find-msg")
        self._find_msg.set_width_chars(13)
        self._find_msg.set_xalign(1.0)
        self._replace_box.append(self._find_msg)
        bar.append(self._replace_box)

        close = Gtk.Button(label="\u2715")
        close.set_tooltip_text("Close find bar (Esc)")
        close.connect("clicked", lambda *_: self._find_close())
        bar.append(close)

        self._findbar = bar
        bar.set_visible(False)
        return bar

    def _on_find_key(self, _ctrl, keyval, _keycode, state):
        if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_ISO_Enter):
            back = bool(state & Gdk.ModifierType.SHIFT_MASK)
            self._find_step(-1 if back else 1)
            return True
        if keyval == Gdk.KEY_Escape:
            self._find_close()
            return True
        return False

    def _show_find(self, replace=False):
        self._findbar.set_visible(True)
        self._replace_box.set_visible(replace)
        self._find_msg.set_text("")
        if self._buf.get_has_selection():
            s, e = self._buf.get_selection_bounds()
            sel = self._buf.get_text(s, e, False)
            if sel and "\n" not in sel and len(sel) <= 200:
                self._find_entry.set_text(sel)
        self._find_recompute()
        self._find_entry.grab_focus()
        self._find_entry.select_region(0, -1)

    def _find_close(self):
        self._findbar.set_visible(False)
        self._find_clear_tags()
        self._matches = []
        self._match_i = -1
        self._find_msg.set_text("")
        self._editor.grab_focus()

    def _find_clear_tags(self):
        s, e = self._buf.get_bounds()
        self._buf.remove_tag(self._tag_match, s, e)
        self._buf.remove_tag(self._tag_current, s, e)

    def _find_scan(self, text, needle):
        """Every match, as (start, end) character offsets. Never regex."""
        if not needle:
            return []
        cased = self._find_case.get_active()
        hay = text if cased else text.lower()
        ndl = needle if cased else needle.lower()
        whole = self._find_word.get_active()
        n = len(ndl)
        out = []
        i = hay.find(ndl)
        while i >= 0:
            if not whole or (_word_edge(hay, i - 1) and _word_edge(hay, i + n)):
                out.append((i, i + n))
            i = hay.find(ndl, i + 1)
        return out

    def _find_recompute(self):
        if not self._findbar.get_visible():
            return
        text = self._get_text()
        self._matches = self._find_scan(text, self._find_entry.get_text())
        self._find_clear_tags()
        for a, b in self._matches:
            self._buf.apply_tag(self._tag_match,
                                self._buf.get_iter_at_offset(a),
                                self._buf.get_iter_at_offset(b))
        if self._matches:
            cur = self._buf.get_iter_at_mark(
                self._buf.get_insert()).get_offset()
            self._match_i = 0
            for k, (a, _b) in enumerate(self._matches):
                if a >= cur:
                    self._match_i = k
                    break
        else:
            self._match_i = -1
        self._find_mark_current(scroll=False)
        self._find_update_count()

    def _find_mark_current(self, scroll=True):
        s, e = self._buf.get_bounds()
        self._buf.remove_tag(self._tag_current, s, e)
        if not (0 <= self._match_i < len(self._matches)):
            return
        a, b = self._matches[self._match_i]
        ia = self._buf.get_iter_at_offset(a)
        ib = self._buf.get_iter_at_offset(b)
        self._buf.apply_tag(self._tag_current, ia, ib)
        if scroll:
            self._buf.place_cursor(ia)
            self._editor.scroll_to_iter(ia, 0.20, False, 0.0, 0.0)

    def _find_step(self, direction=1):
        if not self._findbar.get_visible():
            self._show_find(False)
            return
        if not self._matches:
            self._find_recompute()
        if not self._matches:
            self._find_update_count()
            return
        # wrap around, in both directions -- Python's % does the wrapping
        self._match_i = (self._match_i + direction) % len(self._matches)
        self._find_mark_current(scroll=True)
        self._find_update_count()

    def _find_update_count(self):
        n = len(self._matches)
        if not self._find_entry.get_text():
            self._find_count.set_text("")
        elif n == 0:
            self._find_count.set_text("No results")
        else:
            self._find_count.set_text("%d of %d" % (self._match_i + 1, n))

    def _replace_one(self):
        if not self._matches or not (0 <= self._match_i < len(self._matches)):
            self._find_step(1)
            return
        a, b = self._matches[self._match_i]
        rep = self._replace_entry.get_text()
        self._buf.begin_user_action()
        self._buf.delete(self._buf.get_iter_at_offset(a),
                         self._buf.get_iter_at_offset(b))
        self._buf.insert(self._buf.get_iter_at_offset(a), rep)
        self._buf.end_user_action()
        self._buf.place_cursor(self._buf.get_iter_at_offset(a + len(rep)))
        self._find_recompute()
        self._find_mark_current(scroll=True)
        self._find_update_count()
        self._find_msg.set_text("Replaced 1")

    def _replace_all(self):
        if not self._find_entry.get_text():
            return
        self._find_recompute()
        spans = list(self._matches)
        if not spans:
            self._find_msg.set_text("Nothing to replace")
            return
        rep = self._replace_entry.get_text()
        # BACKWARDS: replacing from the end keeps every earlier offset valid,
        # so no bookkeeping is needed and a replacement containing the needle
        # cannot be re-matched by this pass.
        self._buf.begin_user_action()
        for a, b in reversed(spans):
            self._buf.delete(self._buf.get_iter_at_offset(a),
                             self._buf.get_iter_at_offset(b))
            self._buf.insert(self._buf.get_iter_at_offset(a), rep)
        self._buf.end_user_action()
        self._find_recompute()
        self._find_msg.set_text("Replaced %d" % len(spans))

    # ── File actions ─────────────────────────────────────────────────────
    def action_new(self):
        self._maybe_confirm_discard(lambda: self._reset_to_blank())

    def _reset_to_blank(self):
        self._buf.set_text("", -1)
        self._current_path = None
        self._dirty = False
        self._update_title()
        self._update_status()
        self._render_preview()

    def action_open(self):
        dlg = Gtk.FileDialog.new()
        dlg.set_title("Open file")
        f = Gtk.FileFilter()
        f.set_name("Markdown / text")
        for pat in ("*.md", "*.markdown", "*.txt", "*.rst", "*.org", "*.log"):
            f.add_pattern(pat)
        all_f = Gtk.FileFilter(); all_f.set_name("All files"); all_f.add_pattern("*")
        store = Gio.ListStore.new(Gtk.FileFilter)
        store.append(f); store.append(all_f)
        dlg.set_filters(store)
        dlg.set_default_filter(f)
        def cb(dialog, res):
            try:
                file = dialog.open_finish(res)
                if file: self._open_path(file.get_path())
            except GLib.Error: pass
        dlg.open(self.win, None, cb)

    def _open_path(self, path: str):
        try:
            with open(path, encoding="utf-8") as f:
                content = f.read()
        except Exception as e:
            self._show_error(f"Could not open {path}", str(e))
            return
        self._buf.set_text(content, -1)
        self._current_path = path
        self._dirty = False
        push_recent(path)
        self._refresh_recent_menu()
        self._update_title()
        self._update_status()
        self._render_preview()

    def action_save(self):
        if self._current_path:
            self._save_to(self._current_path)
        else:
            self.action_save_as()

    def action_save_as(self):
        dlg = Gtk.FileDialog.new()
        dlg.set_title("Save as")
        if self._current_path:
            try: dlg.set_initial_name(os.path.basename(self._current_path))
            except Exception: pass
        else:
            dlg.set_initial_name("untitled.md")
        def cb(dialog, res):
            try:
                file = dialog.save_finish(res)
                if file: self._save_to(file.get_path())
            except GLib.Error: pass
        dlg.save(self.win, None, cb)

    def _save_to(self, path: str, mark_recent: bool = True, autosave: bool = False):
        try:
            with open(path, "w", encoding="utf-8") as f:
                f.write(self._get_text())
        except Exception as e:
            self._show_error(f"Could not save {path}", str(e))
            return
        self._current_path = path
        self._dirty = False
        if mark_recent:
            push_recent(path)
            self._refresh_recent_menu()
        self._update_title()
        # status hint for autosave
        suffix = " · autosaved" if autosave else " · saved"
        self._status_path.set_text(self._display_path(path) + suffix)
        GLib.timeout_add(1500, lambda: (self._update_status() or False))

    def _display_path(self, path: str) -> str:
        try:
            home = str(Path.home())
            if path.startswith(home):
                return "~" + path[len(home):]
        except Exception: pass
        return path

    def _show_error(self, heading: str, body: str):
        try:
            dlg = Adw.MessageDialog.new(self.win, heading, body)
            dlg.add_response("ok", "OK")
            dlg.set_default_response("ok")
            dlg.set_close_response("ok")
            dlg.present()
        except Exception:
            print(f"NYXUS Notepad: {heading}: {body}", file=sys.stderr)

    def _maybe_confirm_discard(self, cont):
        if not self._dirty:
            cont(); return
        try:
            dlg = Adw.MessageDialog.new(
                self.win, "Discard unsaved changes?",
                "You have unsaved changes that will be lost.")
            dlg.add_response("cancel", "Cancel")
            dlg.add_response("discard", "Discard")
            dlg.set_response_appearance("discard", Adw.ResponseAppearance.DESTRUCTIVE)
            dlg.set_default_response("cancel")
            dlg.set_close_response("cancel")
            def on_resp(d, response_id):
                if response_id == "discard":
                    cont()
            dlg.connect("response", on_resp)
            dlg.present()
        except Exception:
            cont()

    def _on_close_request(self, *_):
        # Save app state (current path, window size) for next launch.
        try:
            state = {
                "last_path": self._current_path or "",
                "preview_visible": self._preview_visible,
                "paned_pos": self._paned.get_position(),
            }
            save_state(state)
        except Exception: pass
        if not self._dirty:
            return False  # allow close
        # Confirm discard, then explicitly close.
        def discard():
            try: self.win.destroy()
            except Exception: pass
        self._maybe_confirm_discard(discard)
        return True  # block default close until confirmed

    def _restore_state(self):
        st = load_state()
        try:
            if st.get("paned_pos"):
                self._paned.set_position(int(st["paned_pos"]))
        except Exception: pass
        try:
            pv = st.get("preview_visible", True)
            self._preview_btn.set_active(bool(pv))
        except Exception: pass
        last = st.get("last_path") or ""
        if last and os.path.isfile(last):
            try: self._open_path(last)
            except Exception: pass

    # ── Recent menu ──────────────────────────────────────────────────────
    def _refresh_recent_menu(self):
        self._recent_menu.remove_all()
        recent = load_recent()
        # Per §9 we never leave the menu blank — always offer at least one item.
        if not recent:
            item = Gio.MenuItem.new("No recent files", "app.noop")
            self._recent_menu.append_item(item)
            self._ensure_action("noop", lambda *_: None, enabled=False)
            return
        for i, path in enumerate(recent):
            label = self._display_path(path)
            action_id = f"open-recent-{i}"
            self._ensure_action(action_id,
                                lambda *_a, p=path: self._open_path(p))
            item = Gio.MenuItem.new(label, f"app.{action_id}")
            self._recent_menu.append_item(item)
        # Trailing clear option
        self._ensure_action("clear-recent", lambda *_: self._clear_recent())
        self._recent_menu.append_item(
            Gio.MenuItem.new("Clear recent", "app.clear-recent"))

    def _ensure_action(self, name: str, cb, enabled: bool = True):
        existing = self.lookup_action(name)
        if existing is None:
            act = Gio.SimpleAction.new(name, None)
            act.connect("activate", cb)
            act.set_enabled(enabled)
            self.add_action(act)
        else:
            try: existing.set_enabled(enabled)
            except Exception: pass

    def _clear_recent(self):
        save_recent([])
        self._refresh_recent_menu()

    # ── Title + status ───────────────────────────────────────────────────
    def _update_title(self):
        name = (os.path.basename(self._current_path)
                if self._current_path else "Untitled")
        marker = " •" if self._dirty else ""
        self._title_lbl.set_text(f"{name}{marker}")
        # ⚠ THE WINDOW TITLE IS THE APP NAME AND NOTHING WRITES OVER IT.
        # This line used to set `"<file> • — NYXUS Notepad"`, which is why
        # the centred slot never said what the app was: the document won it
        # on every keystroke. Archive keeps "Nyxus Archive" with an archive
        # open and puts the archive's name in the bar below; Notes does the
        # same. The file name is on screen twice as it is — `.np-doc` in the
        # band and the full path in the status bar — so nothing is lost.

    def _update_status(self):
        # Path + dirty dot
        if self._current_path:
            self._status_path.set_text(self._display_path(self._current_path))
        else:
            self._status_path.set_text("No file (unsaved)")
        if self._dirty:
            self._status_dirty.set_text("●")
            self._status_dirty.remove_css_class("clean-dot")
            self._status_dirty.add_css_class("dirty-dot")
        else:
            self._status_dirty.set_text("○")
            self._status_dirty.remove_css_class("dirty-dot")
            self._status_dirty.add_css_class("clean-dot")
        # Cursor position
        try:
            ins = self._buf.get_iter_at_mark(self._buf.get_insert())
            line = ins.get_line() + 1
            col  = ins.get_line_offset() + 1
            self._status_pos.set_text(f"L{line}:C{col}")
        except Exception: pass
        # Word/char count
        try:
            text = self._get_text()
            words = len(re.findall(r"\S+", text))
            chars = len(text)
            self._status_count.set_text(f"{words} words · {chars} chars")
        except Exception: pass


# ── main ──────────────────────────────────────────────────────────────────

if __name__ == "__main__":
    try:
        NyxusNotepad().run(sys.argv)
    except Exception:
        log = _state_log("notepad.log")
        try:
            with open(log, "w") as f: traceback.print_exc(file=f)
        except Exception: pass
        print(f"NYXUS Notepad crashed — see {log}")
        sys.exit(1)

# ── palette guard (rev r13) ───────────────────────────────────────────────
try: assert_no_forbidden(CSS, __file__)
except Exception as _e: import sys; sys.stderr.write(str(_e) + chr(10))
