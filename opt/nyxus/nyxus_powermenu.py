#!/usr/bin/env python3
"""
Nyxus Power — six-tile power card. Replaces the leftover HUD overlay.

A power card: six ice plates, not a row of stock buttons, not Sysmon.

    Lock      Sleep     Log out
    Restart   Shut down Cancel

Each tile is an ice plate (elevated body, seam bezel, peak crown).
Destructive actions (Log out, Restart, Shut down) wear magma on that
plate and gate behind an Adw.MessageDialog confirm so a misclick cannot
nuke an unsaved session. Lock / Sleep / Cancel stay ice.

Backends:
    Lock      → hyprlock                   (or `loginctl lock-session`)
    Sleep     → systemctl suspend
    Log out   → hyprctl dispatch exit      (or `loginctl terminate-user`)
    Restart   → systemctl reboot
    Shut down → systemctl poweroff

Esc cancels the window. Honors $NYXUS_DRY_RUN=1 for safe local testing.

Glacier dress 2026-08-20 (TRK-954). Ice plates 2026-08-20 (TRK-958).
Hero wall is suxyn-starlight-galaxy (or $NYXUS_POWERMENU_WALL). Does not
paint `window` (item 22 / WIP-470).

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import math
import os
import shutil
import signal
import subprocess
import sys
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, Gdk, GLib, Gio, Adw, Pango, PangoCairo  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import apply_glass, head_rule  # noqa: E402

APP_ID = "io.nyxus.powermenu"
DRY_RUN = os.environ.get("NYXUS_DRY_RUN") == "1"

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Magma is reserved for Log out / Restart / Shut down.
ICE_FOCUS = "#cba0ff"     # glacier[0]
ICE_NAV = "#1f1258"       # glacier[1]
ICE_DEEP = "#3a268a"      # glacier[3]
ICE_SEAM = "#7c70e0"      # glacier[4]
ICE_HOVER = "#d9d5ff"     # glacier[5]
ICE_PEAK = "#fbf4ff"      # glacier[6]
ICE_ELEVATED = "#100b26"  # ROSE ink ground (Theme chipGroundTop) — plate body, not a fill veil; was #071318
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
MAGMA_HOT = "#ff7847"     # magma[5] — Log out / Restart / Shut down only

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
    )
except Exception:                                     # pragma: no cover
    # Pin ice / void / text rungs, not leftover HUD rose or teal.
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

GLib.set_application_name("Nyxus Power")
GLib.set_prgname("nyxus-powermenu")

# ── Action table ────────────────────────────────────────────────────────────
# (key, label, glyph, css-class, requires-confirm, primary-cmd, fallback-cmd)
# css-class is "magma" only on Log out / Restart / Shut down. Ice plates
# paint the chrome; the class is the magma marker, not a CSS fill.
ACTIONS = [
    ("lock",     "Lock",      "\uf023",  "ice",   False,
     ["hyprlock"],            ["loginctl", "lock-session"]),
    ("suspend",  "Sleep",     "\uf186",  "ice",   False,
     ["systemctl", "suspend"], None),
    ("logout",   "Log out",   "\uf08b",  "magma", True,
     ["hyprctl", "dispatch", "exit"],
     ["loginctl", "terminate-user", os.environ.get("USER", "")]),
    ("restart",  "Restart",   "\uf021",  "magma", True,
     ["systemctl", "reboot"], None),
    ("shutdown", "Shut down", "\uf011",  "magma", True,
     ["systemctl", "poweroff"], None),
    ("cancel",   "Cancel",    "\uf00d",  "ice",   False,
     None, None),
]


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """Closed roundrect path. Power plates, not Files' chamfered facets."""
    r = min(r, w * 0.42, h * 0.42)
    if r < 0.5:
        cr.rectangle(x, y, w, h)
        return
    cr.new_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW type+class APPLICATION rules against gtk.css —
# Media learned this on TRK-937. Do not paint the window widget (WIP-470):
# chrome's ramp is the fallback; the glacier wall rides a Gtk.Picture overlay.
# `.pm-tile` is layout only — Cairo paints the plate; a CSS fill here would
# be a second rectangle under the object.
EXTRA_CSS = f"""
.power-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.power-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 22px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}
.pm-scrim {{
    background: linear-gradient(to bottom,
                {rgba_str(VOID, 0.88)}   0%,
                {rgba_str(VOID, 0.38)}  24%,
                {rgba_str(VOID, 0.38)}  72%,
                {rgba_str(VOID, 0.90)} 100%);
}}
.power-hint {{
    font-family: "{FONT_MONO}";
    font-size: 9px;
    color: {GREY_TERTIARY};
    letter-spacing: 0.18em;
    margin-top: 18px;
    margin-bottom: 12px;
}}
.power-desk .pm-tile {{
    min-width: 180px;
    min-height: 160px;
    padding: 0;
    border: none;
    border-radius: 0;
    background: transparent;
    box-shadow: none;
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_powermenu.py EXTRA_CSS")

# Magma-dusk hero (TRK-1028 keep-12 index 1). Same resolution order as the screensaver
# plus the offline cache dir nyxus_chrome uses. `/usr/share/backgrounds/nyxus`
# is the shipped location; `~/.config/hypr/walls` is where a live install
# keeps it, and on a dev box only the latter exists.
_WALL_CANDIDATES = (
    "/usr/share/backgrounds/nyxus/suxyn-starlight-galaxy.png",
    os.path.expanduser("~/.config/hypr/walls/suxyn-starlight-galaxy.png"),
    "/opt/nyxus-cache/hypr-walls/suxyn-starlight-galaxy.png",
)


def _find_wall() -> str | None:
    override = os.environ.get("NYXUS_POWERMENU_WALL", "")
    for p in ((override,) if override else ()) + _WALL_CANDIDATES:
        try:
            if p and os.path.isfile(p):
                return p
        except Exception:
            continue
    return None


def _run(cmd: list[str]) -> bool:
    """Best-effort exec. Returns True on success or DRY_RUN."""
    if DRY_RUN:
        sys.stderr.write(f"[powermenu DRY_RUN] {' '.join(cmd)}\n")
        return True
    if not cmd or not shutil.which(cmd[0]):
        return False
    try:
        subprocess.Popen(cmd, start_new_session=True)
        return True
    except Exception as e:
        sys.stderr.write(f"[powermenu] {' '.join(cmd)} failed: {e}\n")
        return False


def _do_action(key: str, primary: list[str] | None,
               fallback: list[str] | None) -> bool:
    if primary and _run(primary):
        return True
    if fallback and _run(fallback):
        return True
    sys.stderr.write(f"[powermenu] no working backend for '{key}'\n")
    return False


class IcePlate(Gtk.Button):
    """One power action. Power's signature object.

    Elevated body, seam bezel, peak crown. Magma plates (Log out /
    Restart / Shut down) keep that ice body and wear magma on the ring
    and type. Lock / Sleep / Cancel stay ice. CSS must not paint a
    second rectangle under this.
    """

    TILE_W = 180
    TILE_H = 160

    def __init__(self, key: str, label: str, glyph: str, css: str,
                 on_click) -> None:
        super().__init__()
        self._key = key
        self._label = label
        self._glyph = glyph
        self._magma = css == "magma"
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.set_can_focus(True)
        self.add_css_class("pm-tile")
        self.add_css_class(css)
        self.set_tooltip_text(label)
        self.set_size_request(self.TILE_W, self.TILE_H)

        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_hexpand(True)
        area.set_vexpand(True)
        area.set_content_width(self.TILE_W)
        area.set_content_height(self.TILE_H)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)

        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)
        self.connect("clicked", lambda _b: on_click())

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 1.2
        w = max(width - 2 * pad, 4.0)
        h = max(height - 2 * pad, 4.0)
        rad = min(14.0, w * 0.12, h * 0.16)

        _ice_roundrect(cr, pad, pad, w, h, rad)
        cr.set_source_rgba(*_ice_rgba(ICE_ELEVATED, 1.0))
        cr.fill()

        # Local tint on the object, not a full-surface veil.
        if self._kbd:
            _ice_roundrect(cr, pad, pad, w, h, rad)
            cr.set_source_rgba(*_ice_rgba(ICE_FOCUS, 0.12))
            cr.fill()
        elif self._hover:
            _ice_roundrect(cr, pad, pad, w, h, rad)
            tint = MAGMA_HOT if self._magma else ICE_HOVER
            cr.set_source_rgba(*_ice_rgba(tint, 0.12 if self._magma else 0.10))
            cr.fill()

        if self._kbd:
            edge, ea, lw = ICE_FOCUS, 0.95, 1.8
        elif self._hover:
            edge = MAGMA_HOT if self._magma else ICE_HOVER
            ea, lw = 0.95, 1.5
        elif self._magma:
            edge, ea, lw = MAGMA_HOT, 0.92, 1.4
        else:
            edge, ea, lw = ICE_SEAM, 0.90, 1.2
        _ice_roundrect(cr, pad, pad, w, h, rad)
        cr.set_line_width(lw)
        cr.set_source_rgba(*_ice_rgba(edge, ea))
        cr.stroke()

        if self._magma:
            inset = 3.0
            inner_r = max(rad - inset, 4.0)
            _ice_roundrect(cr, pad + inset, pad + inset,
                           w - 2 * inset, h - 2 * inset, inner_r)
            cr.set_line_width(1.4)
            cr.set_source_rgba(*_ice_rgba(MAGMA_HOT, 0.95))
            cr.stroke()

        # Peak crown — top straight edge only.
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(
            ICE_PEAK, 0.55 if (self._kbd or self._magma) else 0.32))
        cr.move_to(pad + rad, pad)
        cr.line_to(pad + w - rad, pad)
        cr.stroke()

        if self._magma:
            type_h = MAGMA_HOT if self._hover else ICE_PEAK
        elif self._kbd:
            type_h = ICE_PEAK
        elif self._hover:
            type_h = ICE_HOVER
        else:
            type_h = ICE_FOCUS

        glyph = PangoCairo.create_layout(cr)
        gd = Pango.FontDescription()
        gd.set_family("Symbols Nerd Font")
        gd.set_size(int(36 * Pango.SCALE))
        glyph.set_font_description(gd)
        glyph.set_text(self._glyph, -1)
        gw, gh = glyph.get_pixel_size()

        label = PangoCairo.create_layout(cr)
        ld = Pango.FontDescription()
        ld.set_family(FONT_MONO)
        ld.set_weight(Pango.Weight.BOLD)
        ld.set_size(int(11 * Pango.SCALE))
        label.set_font_description(ld)
        label.set_text(self._label.upper(), -1)
        tw, th = label.get_pixel_size()

        gap = 14.0
        block = gh + gap + th
        gy = pad + (h - block) / 2.0
        cr.set_source_rgba(*_ice_rgba(type_h, 1.0))
        cr.move_to(pad + (w - gw) / 2.0, gy)
        PangoCairo.show_layout(cr, glyph)
        cr.move_to(pad + (w - tw) / 2.0, gy + gh + gap)
        PangoCairo.show_layout(cr, label)


class PowermenuWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title="Nyxus Power")
        self.set_default_size(680, 540)
        self.set_resizable(False)

        controller = Gtk.EventControllerKey()
        controller.connect("key-pressed", self._on_key)
        self.add_controller(controller)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                       halign=Gtk.Align.CENTER,
                       valign=Gtk.Align.CENTER)
        root.add_css_class("power-desk")
        root.set_margin_top(20)
        root.set_margin_bottom(20)
        root.set_margin_start(24)
        root.set_margin_end(24)

        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        brand.set_halign(Gtk.Align.CENTER)
        brand.set_margin_bottom(18)
        kicker = Gtk.Label(label="POWER", xalign=0.5)
        kicker.add_css_class("power-kicker")
        kicker.add_css_class("nyx-no-scramble")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0.5)
        word.add_css_class("power-wordmark")
        word.add_css_class("nyx-no-scramble")
        brand.append(kicker)
        brand.append(word)

        grid = Gtk.Grid()
        grid.set_row_spacing(16)
        grid.set_column_spacing(16)
        grid.set_halign(Gtk.Align.CENTER)

        for idx, (key, label, glyph, css, confirm, primary, fb) in enumerate(ACTIONS):
            row = idx // 3
            col = idx % 3
            tile = self._make_tile(key, label, glyph, css, confirm, primary, fb)
            grid.attach(tile, col, row, 1, 1)

        hint = Gtk.Label(label="Esc cancels", xalign=0.5)
        hint.add_css_class("power-hint")
        hint.add_css_class("nyx-no-scramble")

        root.append(head_rule())
        root.append(brand)
        root.append(grid)
        root.append(hint)

        wall = _find_wall()
        if wall:
            try:
                overlay = Gtk.Overlay()
                pic = Gtk.Picture.new_for_filename(wall)
                pic.set_content_fit(Gtk.ContentFit.COVER)
                pic.set_can_shrink(True)
                pic.set_hexpand(True)
                pic.set_vexpand(True)
                overlay.set_child(pic)
                scrim = Gtk.Box()
                scrim.add_css_class("pm-scrim")
                scrim.set_hexpand(True)
                scrim.set_vexpand(True)
                overlay.add_overlay(scrim)
                overlay.add_overlay(root)
                # Without this the overlay measures only the Picture, which is
                # set_can_shrink(True) and therefore asks for nothing — the
                # window collapses to set_default_size and clips the outer
                # tiles and the Esc hint clean off. Measure the tile grid.
                overlay.set_measure_overlay(root, True)
                self.set_content(overlay)
                return
            except Exception:
                pass
        self.set_content(root)

    def _make_tile(self, key, label, glyph, css, confirm, primary, fb):
        def _clicked():
            if key == "cancel":
                self.close()
                return
            if confirm:
                self._confirm_then(key, label, primary, fb)
            else:
                _do_action(key, primary, fb)
                self.close()

        return IcePlate(key, label, glyph, css, _clicked)

    def _confirm_then(self, key, label, primary, fb):
        body = {
            "logout":   "End your session and return to the login screen?",
            "restart":  "Restart the system now?",
            "shutdown": "Power off the system now?",
        }.get(key, f"Confirm {label}?")

        dlg = Adw.MessageDialog.new(self, label.upper(), body)
        dlg.add_response("cancel",  "Cancel")
        dlg.add_response("confirm", label)
        dlg.set_response_appearance(
            "confirm", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.set_close_response("cancel")

        def _on_resp(_d, resp):
            if resp == "confirm":
                _do_action(key, primary, fb)
            self.close()
        dlg.connect("response", _on_resp)
        dlg.present()

    def _on_key(self, _ctrl, keyval, _kc, _state):
        if keyval == Gdk.KEY_Escape:
            self.close()
            return True
        return False


class PowermenuApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        try:
            Adw.init()
        except Exception:
            pass

    def do_activate(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception:
            pass

        win = PowermenuWindow(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, key="_powermenu")
        except Exception:
            pass
        # apply_glass is USER+1 with glass+extra; install_chrome is USER
        # and would flatten ice, so install_hud_css re-lays EXTRA_CSS
        # one rung above chrome (Media TRK-937).
        install_hud_css(EXTRA_CSS)
        win.present()


def main() -> int:
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    signal.signal(signal.SIGINT,  lambda *_: sys.exit(0))
    return PowermenuApp().run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
