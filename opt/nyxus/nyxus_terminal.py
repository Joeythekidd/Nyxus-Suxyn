#!/usr/bin/env python3
# ============================================================
#  NYXUS TERMINAL — bare VTE (GALAXY rev 2026-05-07 r13)
#
#  Rewritten 2026-05-07: stripped every overlay, graffiti layer,
#  spray-can header, idle animation, and color palette. The window
#  is now just the VTE terminal widget on a dark-glass surface.
#
#  All visual presence (rim-light, glow, shadow, blur) is supplied
#  by Hyprland's system-wide GALAXY active-border gradient
#  (white -> off-white #edf1ff -> light grey #a9b3d9 -> faded
#  black -> ink black) defined in hyprland.conf. The terminal
#  itself contributes nothing — exactly what the user asked for.
#
#  © 2026 Joseph A. Sierengowski · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ============================================================
import gi, os, sys

# ── NYXUS palette (single source of truth · rev r13) ────────────────
try:
    from nyxus_palette import (
        WHITE_PURE, WHITE_OFF, GREY_LIGHT, GREY_MID, GREY_TERTIARY,
        INK_FADED, INK_BLACK,
        GLASS_DARK, GLASS_DEEPER, GLASS_DEEPEST,
        HAIRLINE_WHITE, HAIRLINE_INK,
        SHADOW_INK_ACTIVE, SHADOW_INK_INACTIVE,
        RADIUS_CARD, RADIUS_PILL, RADIUS_INPUT,
        FONT_UI, FONT_MONO, FONT_DISPLAY,
        format_css, assert_no_forbidden, app_accent,
        # ⚠ THE 16 ANSI CELL COLOURS, WHICH USED TO BE TYPED OUT HERE.
        # They are theme data — every slot is an accent.json ladder stop —
        # so they now live in nyxus_palette beside everything else the
        # build owns. See the block on ANSI_16 there for why the table is
        # EXEMPT from the chrome canon and must stay that way: these are
        # the colours `git diff`, `ls --color` and every TUI write CELLS
        # in, and sweeping them toward glacier does not theme the terminal,
        # it breaks the tools.
        ANSI_16,
    )
except Exception:
    # palette module is shipped alongside every NYXUS app via
    # nyxus_install.sh; if it's missing, fall back to literals so
    # the app still launches.
    WHITE_PURE='#ffffff'; WHITE_OFF='#edf1ff'; GREY_LIGHT='#c9d0e8'
    GREY_MID='#c9d0e8'; GREY_TERTIARY='#a8aecc'
    INK_FADED='#040b0e'; INK_BLACK='#000000'
    GLASS_DARK='rgba(5, 13, 17, 0.55)'
    GLASS_DEEPER='rgba(8, 22, 28, 0.72)'
    GLASS_DEEPEST='rgba(3, 8, 10, 0.92)'
    HAIRLINE_WHITE='rgba(255, 255, 255, 0.10)'
    HAIRLINE_INK='rgba(0, 0, 0, 0.45)'
    SHADOW_INK_ACTIVE='rgba(0, 0, 0, 0.65)'
    SHADOW_INK_INACTIVE='rgba(0, 0, 0, 0.20)'
    RADIUS_CARD=14; RADIUS_PILL=12; RADIUS_INPUT=10
    FONT_UI='Inter'; FONT_MONO='JetBrains Mono'; FONT_DISPLAY='Inter Display'
    # ⚠ THE ANSI TABLE HAS NO FALLBACK AND MUST NOT GET ONE. A second copy
    # here is how the 2026-08-11 monochrome ramp survived: the value that
    # ships and the value that is read drift, and a terminal whose red and
    # green are wrong is worse than one that refuses to start on a broken
    # install. `_ansi_rgba()` below raises, loudly, naming the cause.
    ANSI_16 = ()
    def format_css(t):
        _d = {
            'WHITE_PURE': WHITE_PURE, 'WHITE_OFF': WHITE_OFF,
            'GREY_LIGHT': GREY_LIGHT, 'GREY_MID': GREY_MID,
            'GREY_TERTIARY': GREY_TERTIARY,
            'INK_FADED': INK_FADED, 'INK_BLACK': INK_BLACK,
            'GLASS_DARK': GLASS_DARK, 'GLASS_DEEPER': GLASS_DEEPER,
            'GLASS_DEEPEST': GLASS_DEEPEST,
            'HAIRLINE_WHITE': HAIRLINE_WHITE, 'HAIRLINE_INK': HAIRLINE_INK,
            'SHADOW_INK_ACTIVE': SHADOW_INK_ACTIVE,
            'SHADOW_INK_INACTIVE': SHADOW_INK_INACTIVE,
            'RADIUS_CARD': RADIUS_CARD, 'RADIUS_PILL': RADIUS_PILL,
            'RADIUS_INPUT': RADIUS_INPUT,
            'FONT_UI': FONT_UI, 'FONT_MONO': FONT_MONO,
            'FONT_DISPLAY': FONT_DISPLAY,
        }
        return t.format_map(_d)
    def assert_no_forbidden(*a, **k): pass
    def app_accent(app_id: str) -> dict:
        return {"family": "gold", "deep": "#50310b", "base": "#9b621b",
                "glow": "#d8a464",
                "floor": "rgba(80, 49, 11, 0.18)",
                "wash": "rgba(155, 98, 27, 0.1)",
                "edge": "rgba(216, 164, 100, 0.55)"}
# ─────────────────────────────────────────────────────────────────────

# ── THIS APP'S IDENTITY ──────────────────────────────────────────────
# Terminal is GOLD — "the machine talking back" — and gold is spelled out
# in nyxus_palette.py as sparks and points of light ONLY, never a filled
# area (blurred gold over purple turns olive). This app already has no
# chrome of its own to paint: TRK-3371 deliberately killed its one CSS
# rule, and every frame/glow/blur comes from Hyprland's border gradient.
# So the identity touches the two things that ARE this app's own and
# ARE points, not fields: the caret (the one thing always lit and always
# moving) and the text-selection wash (present only while selecting,
# never a resting fill). Nothing else here changes colour.
ACCENT = app_accent("terminal")
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]

gi.require_version("Gtk",  "4.0")
gi.require_version("Gdk",  "4.0")
gi.require_version("Adw",  "1")
try:
    gi.require_version("Vte", "3.91")  # GTK4 build
    from gi.repository import Vte
    HAS_VTE = True
except (ValueError, ImportError):
    HAS_VTE = False

from gi.repository import Gtk, Gdk, Gio, GLib, Pango, Adw

APP_ID  = "io.nyxus.terminal"
WIN_W   = 700
WIN_H   = 480

# GALAXY palette
# ⚠ THE THREE VALUES BELOW WERE HAND-TYPED HEXES AND ARE NOW RESOLVED.
# They are CHROME, not cell colour — the default foreground, the caret and
# the ink under a selection — so unlike the ANSI table they follow the
# palette, which is the whole distinction this pass is drawing.
BG_RGBA       = (0.031, 0.047, 0.078, 0.55)   # rgba(5, 13, 17, 0.55) dark glass
FG_HEX        = WHITE_OFF                     # off-white text
CURSOR_HEX    = A_GLOW                        # the caret is the one lit spark
SELECT_BG_HEX = A_BASE                        # selection wash — present, not resting
SELECT_FG_HEX = INK_BLACK                     # ink on selection

# 16-color VTE palette — pure monochrome ramp, no neon
def _hex(h: str) -> Gdk.RGBA:
    r = Gdk.RGBA()
    r.parse(h)
    return r

# ⚠ THIS WAS A MONOCHROME RAMP AND IT BROKE THE TERMINAL — fixed 2026-08-11.
#
# Every one of red, green, blue, magenta and cyan mapped to the SAME two
# greys. ANSI colour is not decoration: it is the only channel `git diff`,
# `ls --color`, a compiler and every TUI have to tell you what a thing is.
# With this ramp a diff had no red and no green, an error was the same
# colour as a path, and a symlink looked like an executable. The 2026-05
# header calls it "pure monochrome ramp, no neon", which was a deliberate
# choice about NEON — but it took the semantics with it.
#
# The owner's own brief asks, in as many words, to "map the terminal's
# standard 16-color ANSI palette to the master colors". So each slot now
# takes the master colour of the RIGHT HUE, at a value that stays legible on
# the dark glass: normal slots from each ladder's `body`, bright slots from
# its `glow`. Every hex is one theme/accent.json names — gate 13q11 checks.
#
# ⚠ AND THE TABLE ITSELF MOVED OUT OF THIS FILE (TRK-3927, 2026-09-07).
# Sixteen hand-typed hexes here were, on any audit that counts hexes, the
# single largest block of "this app does not follow the palette" in the
# build — and they were the one block that MUST NOT follow it, because
# they are cell colour rather than chrome. Leaving them inline made the
# exemption invisible: an audit cannot tell a colour that is deliberately
# exempt from a colour somebody typed.
#
# `nyxus_palette.ANSI_16` is the same sixteen values, in the same order,
# with the exemption stated and a duplicate-slot check that would have
# caught the 2026-08-11 monochrome ramp on import. This file now RESOLVES
# them like every other colour it uses; what changed is where they live
# and what can review them, not one pixel of what a shell renders.
def _ansi_rgba() -> list:
    """The sixteen cell colours as Gdk.RGBA, resolved from the palette.

    Raises rather than falling back. A terminal that starts with the wrong
    ANSI table is worse than one that does not start: the failure is
    silent, it lands in `git diff` and a compiler's error output, and it
    is exactly what shipped for three months in 2026.
    """
    if len(ANSI_16) != 16:
        raise RuntimeError(
            "nyxus_palette.ANSI_16 is unavailable or malformed (%d slots), "
            "so this terminal has no ANSI colour table. Fix the install — "
            "do not reintroduce a copy of the table here." % len(ANSI_16))
    return [_hex(c) for c in ANSI_16]


VTE_PALETTE = _ansi_rgba()

# TRK-3371 — the flat `window { background: rgba(5, 13, 17, 0.55) }` rule
# that lived here was DEAD on every real install and misleading everywhere
# else: GTK loads ~/.config/gtk-4.0/gtk.css (the skel material sheet) at
# PRIORITY_USER (800), which outranks this app's PRIORITY_APPLICATION (600)
# provider, so the widget-material window rule always won. A rule that only
# fires when the material is absent — and then paints a flat fill that
# contradicts it — is worse than no rule. The VTE background is set through
# set_colors() below, not CSS, and is unaffected.


class NyxusTerminal(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try: Adw.init()
        except Exception: pass

    def do_activate(self):
        # Force dark theme to match NYXUS GALAXY aesthetic
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass

        win = Gtk.ApplicationWindow(application=self, title="NYXUS Terminal")
        win.set_default_size(WIN_W, WIN_H)
        win.set_decorated(False)            # no titlebar — Hyprland glow IS the frame
        win.set_resizable(True)
        win.add_css_class("background")

        if not HAS_VTE:
            # WIP-319: this message used to read "install vte3 / vte-2.91-gtk4",
            # which named the package that was ALREADY installed and is not the
            # one this app can use. `vte3` provides Vte-2.91 (GTK3); the
            # require_version above asks for 3.91, which only `vte4` provides.
            # An error message that sends you to the wrong package costs more
            # than no message at all — the 08-11 ISO shipped with vte3 present,
            # this label showing, and nothing to suggest what was actually
            # missing.
            lbl = Gtk.Label(label="VTE not available — install the vte4 package "
                                  "(GTK4 build; vte3 provides Vte-2.91 and will not work)")
            lbl.set_margin_top(40); lbl.set_margin_bottom(40)
            lbl.set_margin_start(40); lbl.set_margin_end(40)
            win.set_child(lbl)
            win.present()
            return

        vte = Vte.Terminal()
        vte.set_hexpand(True)
        vte.set_vexpand(True)

        # Colors
        bg = Gdk.RGBA(); bg.red, bg.green, bg.blue, bg.alpha = BG_RGBA
        fg = _hex(FG_HEX)
        vte.set_colors(fg, bg, VTE_PALETTE)
        vte.set_color_cursor(_hex(CURSOR_HEX))
        # The glyph UNDER the caret — ink, resolved, not a typed black.
        vte.set_color_cursor_foreground(_hex(INK_BLACK))
        vte.set_color_highlight(_hex(SELECT_BG_HEX))
        vte.set_color_highlight_foreground(_hex(SELECT_FG_HEX))

        # Font and scrollback come from this app's own settings panel
        # (SPEC §3.1) via the shared app-prefs store, so a change made in
        # NYXUS Settings and a change made here are the same change.
        try:
            from nyxus_appkit import pref
            _fsize = int(pref("terminal", "font_size", 11))
            _scroll = int(pref("terminal", "scrollback", 10000))
            _blink = bool(pref("terminal", "cursor_blink", True))
        except Exception:
            _fsize, _scroll, _blink = 11, 10000, True
        self._fsize = _fsize
        self._vte = vte
        vte.set_font(Pango.FontDescription(f"JetBrains Mono {_fsize}"))
        vte.set_cursor_blink_mode(
            Vte.CursorBlinkMode.ON if _blink else Vte.CursorBlinkMode.OFF)
        vte.set_cursor_shape(Vte.CursorShape.BLOCK)
        vte.set_scrollback_lines(_scroll)
        vte.set_mouse_autohide(True)
        vte.set_allow_hyperlink(True)

        # Modest inner padding so the dark glass shows around the text
        vte.set_margin_top(12); vte.set_margin_bottom(12)
        vte.set_margin_start(14); vte.set_margin_end(14)

        # Spawn the user's shell
        shell = os.environ.get("SHELL", "/bin/bash")
        vte.spawn_async(
            Vte.PtyFlags.DEFAULT,
            os.environ.get("HOME", "/"),
            [shell],
            [], GLib.SpawnFlags.DEFAULT,
            None, None, -1, None, None,
        )
        vte.connect("child-exited", lambda *_: win.close())

        # ── Clipboard helpers ──────────────────────────────────────────
        def _do_copy(*_a):
            try:
                if vte.get_has_selection():
                    vte.copy_clipboard_format(Vte.Format.TEXT)
                    return True
            except Exception:
                pass
            return False

        def _do_paste(*_a):
            try:
                vte.paste_clipboard()
                return True
            except Exception:
                return False

        def _do_select_all(*_a):
            try:
                vte.select_all()
                return True
            except Exception:
                return False

        # ── Keyboard: Ctrl+Shift+C/V (and X11 Ctrl+Insert/Shift+Insert)
        def _zoom(step):
            """Ctrl +/- resize, Ctrl+0 back to the configured size."""
            base = self._fsize
            cur = getattr(self, "_zoomed", base)
            new = base if step == 0 else max(6, min(40, cur + step))
            self._zoomed = new
            vte.set_font(Pango.FontDescription(f"JetBrains Mono {new}"))

        def _apply_prefs(values):
            try:
                self._fsize = int(values.get("font_size", self._fsize))
                self._zoomed = self._fsize
                vte.set_font(
                    Pango.FontDescription(f"JetBrains Mono {self._fsize}"))
                vte.set_scrollback_lines(int(values.get("scrollback", 10000)))
                vte.set_cursor_blink_mode(
                    Vte.CursorBlinkMode.ON if values.get("cursor_blink", True)
                    else Vte.CursorBlinkMode.OFF)
                vte.set_mouse_autohide(bool(values.get("autohide", True)))
            except Exception:
                pass

        def _open_settings():
            try:
                from nyxus_appkit import show_app_settings, UNIVERSAL_PREFS
                show_app_settings(win, "Terminal", "terminal", [
                    ("Text", [
                        ("font_size", "Font size", "int", 11, (6, 40, 1)),
                        ("cursor_blink", "Blink the cursor", "bool",
                         True, None),
                    ]),
                    ("Behaviour", [
                        ("scrollback", "Scrollback lines", "int", 10000,
                         (1000, 200000, 1000)),
                        ("autohide", "Hide the pointer while typing", "bool",
                         True, None),
                    ]),
                ] + UNIVERSAL_PREFS, on_changed=_apply_prefs)
            except Exception:
                pass

        # Must use CAPTURE phase — VTE handles key-pressed first and
        # stops propagation by default, so a window controller in the
        # default BUBBLE phase never sees the keystroke. That's why
        # copy/paste appeared "broken" in r13. r14 captures first.
        kc = Gtk.EventControllerKey()
        kc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)

        def _on_key(_c, keyval, _kc, state):
            ctrl  = bool(state & Gdk.ModifierType.CONTROL_MASK)
            shift = bool(state & Gdk.ModifierType.SHIFT_MASK)
            # Ctrl+Shift+C : copy   ·  Ctrl+Shift+V : paste
            if ctrl and shift:
                if keyval in (Gdk.KEY_c, Gdk.KEY_C):
                    return _do_copy()
                if keyval in (Gdk.KEY_v, Gdk.KEY_V):
                    return _do_paste()
                if keyval in (Gdk.KEY_a, Gdk.KEY_A):
                    return _do_select_all()
                if keyval in (Gdk.KEY_q, Gdk.KEY_Q):
                    win.close(); return True
                if keyval in (Gdk.KEY_n, Gdk.KEY_N):
                    # Ctrl+Shift+N — new terminal
                    try:
                        GLib.spawn_async([sys.argv[0]],
                                         flags=GLib.SpawnFlags.SEARCH_PATH)
                    except Exception:
                        pass
                    return True
            # Zoom. Every terminal has this and its absence is felt the
            # first time someone plugs into a 4K screen.
            if ctrl and keyval in (Gdk.KEY_plus, Gdk.KEY_equal,
                                   Gdk.KEY_KP_Add):
                _zoom(1); return True
            if ctrl and keyval in (Gdk.KEY_minus, Gdk.KEY_KP_Subtract):
                _zoom(-1); return True
            if ctrl and keyval in (Gdk.KEY_0, Gdk.KEY_KP_0):
                _zoom(0); return True
            if ctrl and keyval == Gdk.KEY_comma:
                _open_settings(); return True
            # X11-style: Ctrl+Insert copy / Shift+Insert paste
            if keyval == Gdk.KEY_Insert:
                if ctrl  and not shift: return _do_copy()
                if shift and not ctrl:  return _do_paste()
            return False
        kc.connect("key-pressed", _on_key)
        win.add_controller(kc)

        # ── Right-click context menu — Copy / Paste / Select All / New
        # Many users right-click before they learn the Ctrl+Shift pair.
        # This menu makes the operation discoverable without docs.
        menu = Gio.Menu()
        section = Gio.Menu()
        section.append("Copy",        "win.copy")
        section.append("Paste",       "win.paste")
        section.append("Select all",  "win.select-all")
        menu.append_section(None, section)
        section2 = Gio.Menu()
        section2.append("New terminal", "win.new")
        section2.append("Settings\u2026",  "win.settings")
        section2.append("Close",        "win.close")
        menu.append_section(None, section2)

        # Bind the menu actions to the same helpers used by the keys.
        def _add_action(name, fn):
            act = Gio.SimpleAction.new(name, None)
            act.connect("activate", lambda *_: fn())
            win.add_action(act)
        _add_action("copy",       _do_copy)
        _add_action("paste",      _do_paste)
        _add_action("select-all", _do_select_all)
        _add_action("close",      win.close)
        _add_action("settings",   _open_settings)
        _add_action("new",
                    lambda: GLib.spawn_async([sys.argv[0]],
                                             flags=GLib.SpawnFlags.SEARCH_PATH))

        popover = Gtk.PopoverMenu.new_from_model(menu)
        popover.set_has_arrow(False)
        popover.set_parent(vte)

        gesture = Gtk.GestureClick()
        gesture.set_button(3)  # right click
        def _on_right_click(_g, _n, x, y):
            try:
                popover.set_pointing_to(Gdk.Rectangle(x=int(x), y=int(y),
                                                     width=1, height=1))
            except Exception:
                pass
            popover.popup()
        gesture.connect("pressed", _on_right_click)
        vte.add_controller(gesture)

        # ── Middle-click paste (X11 PRIMARY selection convention)
        gesture_mid = Gtk.GestureClick()
        gesture_mid.set_button(2)
        def _on_middle_click(*_a):
            try:
                vte.paste_primary()
            except Exception:
                _do_paste()
        gesture_mid.connect("pressed", _on_middle_click)
        vte.add_controller(gesture_mid)

        win.set_child(vte)
        win.present()
        vte.grab_focus()


# ── Try to apply unified GALAXY chrome (no-op if unavailable) ──────────
try:
    sys.path.insert(0, os.path.expanduser("~/.nyxus"))
    from nyxus_chrome import install_chrome as _nyx_install_chrome  # noqa
except Exception:
    pass


def main():
    app = NyxusTerminal()
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
