#!/usr/bin/env python3
# ============================================================================
# Nyxus Suxyn — Screensaver
#
# Fullscreen idle screen: the rose wall, a pane of glass, the time, the date,
# and one line in this build's voice. Owned and torn down by hypridle:
#
#     listener {
#       timeout    = 300
#       on-timeout = brightnessctl -s set 10% ; nyxus-screensaver &
#       on-resume  = brightnessctl -r ; pkill -f nyxus_screensaver
#     }
#
# So this process does NOT handle input itself — hypridle pkills it on wake.
#
# WIP-122. Two things this file used to say are gone, and both were wrong for
# this build rather than merely dated:
#
#   · It rendered the forked build's wordmark and tagline fullscreen on every
#     idle. See the note above _CSS.
#   · The header described on-resume spawning "the demon jumpscare overlay".
#     That is real — nyxus_demon_wake.py opens a fullscreen demon image and
#     plays an evil laugh — but hypridle no longer calls it, and in a build
#     whose brief is "an everyday system anyone can use" it never should. The
#     stale instruction is removed so nobody restores it from this comment.
#
# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ============================================================================
import gi
import os
import sys
import signal
import time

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
        format_css, assert_no_forbidden,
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
# ─────────────────────────────────────────────────────────────────────


gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")

# ── chrome intentionally NOT imported: this app runs fullscreen and the
#    chrome size-policy hook would unfullscreen it. The unified palette is
#    still applied via in-file CSS that uses nyxus_palette constants.
gi.require_version("Gdk", "4.0")
from gi.repository import Gtk, Gdk, GLib, Gio, Adw  # noqa: E402


# ── WIP-122 · this build's material, not the forked build's brand ─────────
#
# What was here rendered, fullscreen, every time the machine idled for five
# minutes: a `◤ X ◥` glyph, the wordmark `N Y X U S`, and the tagline
# `S I L E N T . D A R K . P U R E L Y   F U N C T I O N A L`.
#
# That is the parent build's identity, on the one surface guaranteed to be
# seen when nobody asked for anything — which is why it outlived both earlier
# sweeps. WIP-105 cleaned the lock screen and WIP-109 cleaned first login;
# neither looked at what runs after the idle timer.
#
# Nyxus Glass instead: the edges do the work, not cloudiness. A deep body, a
# lit lip, a top rule carrying the sweep's warm end, and nothing shouting a
# name at a room with nobody in it.
_CSS = b"""
window.nyx-screensaver { background: #020506; }
/* Scrim over the rose wall. Heavier than a lock screen's because nobody is
 * reading this one -- it is ambient, and the clock has to win at a glance
 * from across a room. */
.nyx-scrim { background: rgba(4, 6, 11, 0.62); }

/* The pane, seen face-on: THE WIDGET FACE -- swellGround ramp OVER the
 * panelMid paint, glacier[4] seam. Hand-transcribed from
 * nyxus_glass.widget_face() because this app stays deliberately
 * self-contained (the chrome size-policy hook would unfullscreen it, and
 * the sheet here is a bytes literal, not an f-string). The old rose lip
 * (#d765a2 family) is banned; the seam is glacier. TRK-3371. */
.nyx-card {
  background-color: transparent;
  background-image:
    linear-gradient(to bottom,
      rgba(2, 4, 5, 0.84) 0%,
      rgba(1, 3, 4, 0.89) 50%,
      rgba(1, 2, 4, 0.93) 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  border: 1px solid rgba(79, 127, 166, 0.45);
  border-radius: 18px;
  padding: 44px 72px;
  box-shadow: 0 0 20px rgba(79, 127, 166, 0.14);
}
/* The breathing climbs the glacier ladder - the seam brightens one rung
 * and settles back, never a second hue. Same gesture as hover everywhere
 * else in the build. */
.nyx-card.nyx-pulse-on { border-color: #b7e6f2; }

.nyx-clock {
  color: #edf1ff;
  font-family: 'Inter', sans-serif;
  font-size: 92px;
  font-weight: 200;
  letter-spacing: -0.02em;
}
.nyx-date {
  color: rgba(242, 244, 251, 0.62);
  font-family: 'Inter', sans-serif;
  font-size: 17px;
  font-weight: 400;
  letter-spacing: 0.18em;
}
/* The daily line, in the same voice as the lock screen and read from the
 * same file -- see the note on _daily_line(). */
.nyx-line {
  color: rgba(242, 244, 251, 0.40);
  font-family: 'Inter', sans-serif;
  font-size: 13px;
  font-style: italic;
  letter-spacing: 0.04em;
}
/* The rule between clock and line. A gradient rather than a row of dashes,
 * because the sweep IS the identity and a dashed line is just furniture. */
.nyx-rule {
  min-height: 1px;
  background-image: linear-gradient(to right,
      rgba(39, 181, 230, 0.00),
      rgba(69,  39, 230, 0.55),
      rgba(230, 39, 141, 0.75),
      rgba(39, 181, 230, 0.00));
}
.nyx-rule.nyx-pulse-on { opacity: 0.65; }
"""


class ScreensaverWindow(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="NYXUS Screensaver")
        self.add_css_class("nyx-screensaver")
        self.set_decorated(False)
        self.fullscreen()

        css = Gtk.CssProvider()
        css.load_from_data(_CSS)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(),
            css,
            Gtk.STYLE_PROVIDER_PRIORITY_USER,
        )

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=22)
        card.set_halign(Gtk.Align.CENTER)
        card.set_valign(Gtk.Align.CENTER)
        card.add_css_class("nyx-card")

        self.clock = Gtk.Label(label=self._clock_text())
        self.clock.add_css_class("nyx-clock")

        self.date = Gtk.Label(label=self._date_text())
        self.date.add_css_class("nyx-date")

        # A Box, not a Label of dashes: the rule is a gradient of the sweep,
        # and a run of `\u2500` cannot carry a gradient. It also stops the width
        # of the rule being a function of the font, which is how the old one
        # ended up a different length to the card it sat in.
        self.sep = Gtk.Box()
        self.sep.add_css_class("nyx-rule")
        self.sep.set_hexpand(True)

        line = Gtk.Label(label=self._daily_line())
        line.add_css_class("nyx-line")
        line.set_wrap(True)
        line.set_justify(Gtk.Justification.CENTER)
        line.set_max_width_chars(46)

        for w in (self.clock, self.date, self.sep, line):
            card.append(w)

        # Outer centering box \u2014 the card hugs its content; this fills/centers it.
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_halign(Gtk.Align.CENTER)
        box.set_valign(Gtk.Align.CENTER)
        box.set_hexpand(True)
        box.set_vexpand(True)
        box.append(card)
        self._card = card
        self._pulse_on = False

        # Alien-wallpaper backdrop (rev 2026-07-21): the idle screen shows one
        # of the NYXUS alien walls behind the clock instead of flat black.
        # Falls back to the CSS base colour if no wallpaper resolves, so the
        # saver never fails to open. Override with NYXUS_SCREENSAVER_WALL.
        import os
        overlay = Gtk.Overlay()
        wall = os.environ.get("NYXUS_SCREENSAVER_WALL", "")
        candidates = [wall] if wall else []
        candidates += [
            "/usr/share/backgrounds/nyxus/suxyn-voyage-galaxy.png",
            "/usr/share/backgrounds/nyxus/nyxus-login-wall.png",
            "/usr/share/backgrounds/nyxus/nyxus-desktop-hero.png",
            os.path.expanduser("~/.config/hypr/walls/suxyn-voyage-galaxy.png"),
        ]
        picked = next((p for p in candidates if p and os.path.isfile(p)), None)
        if picked:
            try:
                pic = Gtk.Picture.new_for_filename(picked)
                pic.set_content_fit(Gtk.ContentFit.COVER)
                pic.set_can_shrink(True)
                pic.set_hexpand(True)
                pic.set_vexpand(True)
                overlay.set_child(pic)
                scrim = Gtk.Box()
                scrim.add_css_class("nyx-scrim")
                scrim.set_hexpand(True)
                scrim.set_vexpand(True)
                overlay.add_overlay(scrim)
            except Exception:
                pass
        overlay.add_overlay(box)
        self.set_child(overlay)
        GLib.timeout_add_seconds(10, self._tick_clock)
        # Slow violet<->magenta breathing glow on the card's top rule + the
        # hairline separators — the one bit of ambient motion on an
        # otherwise static idle screen, matching the "living" feel of the
        # reactive layer on the main desktop.
        GLib.timeout_add_seconds(2, self._tick_pulse)

    # ── the three strings, and where each one comes from ──────────────
    #
    # WIP-108 is the standing rule that this build is one system rather than a
    # drawer of applets: one fact, one writer, and no surface keeping a private
    # copy of something another surface already owns. These three honour it.

    def _clock_text(self):
        """The time, in the format the user actually chose.

        `~/.config/nyxus/settings.json` is written by NYXUS Settings and read
        by the shell (`shell/Prefs.qml` → `clock_24h`). The bar clock, the
        flyout clock and this screen therefore agree by construction. Hard-
        coding `%H:%M` here — which is what it did before — meant a user who
        set 12-hour time got it everywhere except the one screen that is
        nothing but a clock.

        Read-only, deliberately: Prefs is documented single-writer, and a
        second writer would strip every other section of the file on save.
        """
        fmt = "%H:%M"
        try:
            import json
            p = os.path.expanduser("~/.config/nyxus/settings.json")
            with open(p, "r", encoding="utf-8") as fh:
                if json.load(fh).get("clock_24h", True) is False:
                    fmt = "%-I:%M"
        except Exception:
            # No file yet on a fresh install, or it does not parse. Neither is
            # a reason to show no clock — fall through to the 24h default,
            # which is what the shell falls back to as well.
            pass
        return time.strftime(fmt)

    def _date_text(self):
        return time.strftime("%A · %d %B").upper()

    def _daily_line(self):
        """One line of this build's voice, from the file that already owns it.

        `nyxus-daily-line.sh` is the lock screen's line source, and it carries
        the rule learned in WIP-105 in its own header: nothing that could be
        mistaken for the machine describing its own state. Calling it rather
        than keeping a second list here means the screensaver cannot drift
        into a different voice, and cannot re-acquire a line that the lock
        screen has already had removed for being ambiguous.

        Called by ABSOLUTE PATH, because it is not on PATH — it ships to
        `~/.config/hypr/scripts/`, which is exactly how hyprlock.conf:356
        invokes it. A bare name here would raise FileNotFoundError, be
        swallowed by the except below, and leave the line permanently blank
        with nothing to explain why.

        Silent on failure. A missing line costs an empty row; a traceback on
        the idle path costs the screensaver.
        """
        try:
            import subprocess
            script = os.path.expanduser(
                "~/.config/hypr/scripts/nyxus-daily-line.sh")
            if not os.path.isfile(script):
                return ""
            out = subprocess.run([script], capture_output=True,
                                 text=True, timeout=3)
            if out.returncode == 0 and out.stdout.strip():
                return out.stdout.strip()
        except Exception:
            pass
        return ""

    def _tick_clock(self):
        try:
            self.clock.set_text(self._clock_text())
            self.date.set_text(self._date_text())
        except Exception:
            pass
        return True

    def _tick_pulse(self):
        try:
            self._pulse_on = not self._pulse_on
            for w in (self._card, self.sep):
                if self._pulse_on:
                    w.add_css_class("nyx-pulse-on")
                else:
                    w.remove_css_class("nyx-pulse-on")
        except Exception:
            pass
        return True


# The saver ignores input for this long after it maps.
#
# Without it, "any input dismisses" is one stray event away from being the
# 'screensaver pops and vanishes' fault the owner already reported (WIP-157):
# a synthetic key, a queued pointer motion, or the click that was still in
# flight when the idle timer fired would close the saver on the frame it
# appeared, and it would look like the saver had crashed rather than like it
# had been dismissed. Every screensaver ever written has this grace period.
_GRACE_MS = 900


def _dismiss(win):
    """Close the saver. Safe to call from any handler, and idempotent.

    Refuses while the grace period is still running — see _GRACE_MS.
    """
    if not getattr(win, "_nyx_armed", False):
        return True
    try:
        win.close()
    except Exception:
        pass
    return True


def _arm_dismiss(win):
    """Any key, click or scroll closes the screensaver.

    ⚠ This did not exist until 2026-08-10, and THREE shipped config files
    claimed it did — `conf.d/nyxus-hyprland-rules.conf` says "It quits on any
    input, so fullscreening it is safe" twice, and the opacity rules lean on
    the same idea. The payload's own header said the opposite and was right:
    "this process does NOT handle input itself — hypridle pkills it on wake."

    While the only launcher was hypridle that was merely untidy: hypridle's
    on-resume `pkill`s it on the first input, so it looked like it quit on
    input. But Settings ▸ Screensaver ▸ "Preview screensaver" runs it with no
    idle timer involved — a fullscreen, undecorated, always-on-top window with
    NO WAY OUT except knowing the compositor's kill-window keybind. Handing a
    user a button that takes their whole screen hostage is not acceptable, and
    the comments describing the fix that was never written are how it survived.

    hypridle's `pkill` still works and is still the normal path; this is the
    floor underneath it.
    """
    # ⚠ CAPTURE, not the default BUBBLE. A bubble-phase controller on the
    # WINDOW only sees a key event after some focused child widget has had it,
    # and this window has no focusable children at all — it is a wallpaper, a
    # clock and two labels. Measured 2026-08-10: with the default phase the
    # saver was the focused window (`hyprctl activewindow` confirmed it) and
    # still ignored every keypress. CAPTURE runs the controller on the way
    # DOWN, before focus routing, which is what "any input dismisses this"
    # actually requires.
    keys = Gtk.EventControllerKey()
    keys.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
    keys.connect("key-pressed", lambda *_: _dismiss(win))
    win.add_controller(keys)

    click = Gtk.GestureClick()
    click.set_button(0)                      # any button
    click.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
    click.connect("pressed", lambda *_: _dismiss(win))
    win.add_controller(click)

    scroll = Gtk.EventControllerScroll(flags=Gtk.EventControllerScrollFlags.BOTH_AXES)
    scroll.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
    scroll.connect("scroll", lambda *_: _dismiss(win))
    win.add_controller(scroll)

    win._nyx_armed = False
    GLib.timeout_add(_GRACE_MS, lambda: (setattr(win, "_nyx_armed", True), False)[1])


def _on_activate(app):
    win = ScreensaverWindow(app)
    _arm_dismiss(win)
    win.present()
    # Re-assert fullscreen AFTER the surface is mapped. The fullscreen() call
    # in __init__ runs before the wayland surface exists and wlroots drops it,
    # so on its own the saver maps as a 900x650 floating window with the
    # desktop showing all around it. The window rules cannot rescue this:
    # `pin on` forces the window floating, which defeats `fullscreen on`.
    # nyxus_matrix_saver.py already carries this same idle_add for the same
    # reason -- measured on a live session 2026-07-30.
    GLib.idle_add(win.fullscreen)


def main():
    # hypridle on-resume sends `pkill -f nyxus_screensaver`; honor SIGTERM cleanly.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    signal.signal(signal.SIGINT, lambda *_: sys.exit(0))

    try: Adw.init()
    except Exception: pass
    app = Adw.Application(
        application_id="app.nyxus.Screensaver",
        flags=Gio.ApplicationFlags.FLAGS_NONE,
    )
    def _on_activate_dark(_app):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass
        _on_activate(_app)
    app.connect("activate", _on_activate_dark)
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
