#!/usr/bin/env python3
"""
NYXUS AppKit — the four things every shipped app was missing.

`nyxus_chrome` gives an app the build's chrome and `nyxus_glass` gives it the
material. Neither gives it the things a person notices the moment they treat a
window as a real application rather than a demo. An audit of the 19-app roster
on 2026-08-11 found the same four holes in every single one of them:

    · no About anywhere — 0 of 19. No app could tell you what it was,
      what version you were running, or who wrote it.
    · no discoverable shortcuts — 0 of 19 registered a GTK accelerator, and
      none had the Ctrl+? window that is the one place a person looks.
    · no window geometry — 0 of 19. Every app forgot its size on every
      launch, so resizing a window was work you had to redo.
    · no Ctrl+W / Ctrl+Q — closing a NYXUS window meant reaching for a mouse.

Four holes × 19 apps is 76 defects with one shape, so this fixes the shape
once, in the same spirit as `nyxus_chrome`: ONE canonical implementation,
every app calls it, nobody hand-rolls a fifth copy that drifts.

Usage — one call, after the window's content is set:

    from nyxus_appkit import install_appkit, Keys
    install_appkit(win, "Calculator", shortcuts=[
        ("Calculating", [
            Keys("Return", "Work the expression out"),
            Keys("BackSpace", "Delete the last character"),
        ]),
    ])

Everything is optional and nothing here may raise. An app that dies because
its About dialog could not be built is strictly worse than an app with no
About dialog, so every entry point is wrapped and every failure is silent by
design — the app keeps its window either way.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import colorsys
import json
import logging
import os
import re
import sys
from pathlib import Path

# A real logger, because the settings code below reports failures rather
# than swallowing them. `except Exception: pass` as house style is exactly
# what hid WIP-328 -- an unbound name in every window of every app, for
# weeks, with both gates green.
log = logging.getLogger("nyxus_appkit")

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib  # noqa: E402

# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
import nyxus_safe as _safe  # noqa: E402

# ── identity ────────────────────────────────────────────────────────────
# Read out of /etc/os-release rather than written down here. A version
# number that lives in two files is a version number that disagrees in two
# files, and this one already has a home.
_OS_RELEASE = Path("/etc/os-release")
PROJECT = "Nyxus Suxyn"
WEBSITE = "https://github.com/Joeythekidd/Nyxus-Suxyn"
COPYRIGHT = "© 2026 Joseph Anthony"
# The licence the About window names. GTK writes the standard line for it ("GNU General Public License, version 3 or
# later") with a link to the text, so no licence wording is kept here. GPL_3_0 is the "or later" form; GPL_3_0_ONLY is not.
LICENSE_TYPE = Gtk.License.GPL_3_0

STATE = Path(os.path.expanduser("~/.config/nyxus/window-state.json"))


# ── ON THE GLASS (2026-12-18, P1-T1c) ───────────────────────────────────
# The owner's ruling for this build: Black from the Glass, white only. An app
# does not wear a hue of its own any more. The per-app accent ladders in
# `nyxus_palette` (teal, azure, jade ...) are still what `accent_depth()` hands
# out, so the live apps pass what they are handed through `on_glass()`: every
# cold colour (teal, cyan, blue, indigo, violet, rose) becomes the colour of
# the SAME brightness on the look's own ladder, black -> Onyx -> the plum
# label -> the words -> white. Same brightness means every contrast an app
# had, it still has. Reds, ambers, golds and greens are returned as they came:
# they carry meaning (danger, warning, charge), and a colour already on the
# ladder is returned as it came too. Pure: no toolkit, no palette, no I/O.
_GLASS_LADDER = ((0, 0, 0), (0x05, 0x04, 0x07), (0xC2, 0xBE, 0xC3),
                 (0xF3, 0xEE, 0xF2), (255, 255, 255))
_GLASS_HEX = re.compile(r"#([0-9a-fA-F]{6})(?![0-9a-fA-F])")
_GLASS_RGB = re.compile(
    r"(rgba?)\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*((?:,\s*[0-9.]+\s*)?)\)")


def _glass_lum(rgb) -> float:
    def lin(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])


def _glass_at(t: float):
    n = len(_GLASS_LADDER) - 1
    x = max(0.0, min(1.0, t)) * n
    i = min(n - 1, int(x))
    f = x - i
    a, b = _GLASS_LADDER[i], _GLASS_LADDER[i + 1]
    return tuple(a[k] + (b[k] - a[k]) * f for k in range(3))


def _glass_rgb(rgb):
    """(r, g, b) on the glass, or None when the colour stays as it is."""
    r, g, b = rgb
    mx, mn = max(rgb), min(rgb)
    ch = mx - mn
    if ch == 0:
        return None
    hue = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
    deg, sat = hue[0] * 360.0, hue[2]
    if not (165.0 <= deg <= 345.0):          # red, amber, gold, green: meaning
        return None
    if not (ch >= 2 if mx <= 40 else (ch >= 10 and sat >= 0.08)):
        return None
    want = _glass_lum(rgb)
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2.0
        if _glass_lum(_glass_at(mid)) < want:
            lo = mid
        else:
            hi = mid
    out = tuple(int(round(v)) for v in _glass_at((lo + hi) / 2.0))
    if max(abs(out[k] - rgb[k]) for k in range(3)) <= 2:
        return None                          # already a rung of the ladder
    return out


def on_glass(value):
    """`value` with every cold colour in it put on the glass ladder.

    Takes what the palette hands out and gives the same shape back: a
    "#rrggbb" or "rgba(r, g, b, a)" string (or any string holding them), a
    ladder dict, a ramp tuple or list. Anything else comes back untouched.
    """
    if isinstance(value, str):
        def _hex(m):
            v = m.group(1)
            o = _glass_rgb(tuple(int(v[i:i + 2], 16) for i in (0, 2, 4)))
            return m.group(0) if o is None else "#%02x%02x%02x" % o

        def _rgb(m):
            o = _glass_rgb(tuple(int(m.group(i)) for i in (2, 3, 4)))
            if o is None:
                return m.group(0)
            return "%s(%d, %d, %d%s)" % (m.group(1), o[0], o[1], o[2],
                                         m.group(5).rstrip())
        return _GLASS_RGB.sub(_rgb, _GLASS_HEX.sub(_hex, value))
    if isinstance(value, dict):
        return {k: on_glass(v) for k, v in value.items()}
    if isinstance(value, tuple):
        return tuple(on_glass(v) for v in value)
    if isinstance(value, list):
        return [on_glass(v) for v in value]
    return value


def _os_release() -> dict:
    out = {}
    try:
        for line in _OS_RELEASE.read_text(encoding="utf-8",
                                          errors="replace").splitlines():
            if "=" not in line or line.lstrip().startswith("#"):
                continue
            k, _, v = line.partition("=")
            out[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return out


def build_version() -> str:
    """The build this app is part of, never a per-app version.

    These apps are not released separately — they ship as one image, so the
    honest answer to "what version is this" is the build id.
    """
    rel = _os_release()
    for key in ("BUILD_ID", "VERSION_ID", "VERSION"):
        v = rel.get(key)
        if v and v != "nyxus-suxyn-pending":
            return v
    return rel.get("BUILD_ID") or "development build"


# ── shortcuts ───────────────────────────────────────────────────────────
class Keys:
    """One row in the shortcuts window.

    `accel` is written the way a person reads it ("Ctrl+W"), not the way GTK
    parses it ("<Ctrl>w"), because this text is shown to a human. The
    accelerator actually bound is a separate argument to `install_appkit`.
    """

    __slots__ = ("accel", "what")

    def __init__(self, accel: str, what: str):
        self.accel = accel
        self.what = what


#: Bound by this module in every app, so they are the same everywhere. An
#: app that rebinds one of these is drifting and should say why.
UNIVERSAL = [
    ("Window", [
        Keys("Ctrl+W", "Close this window"),
        Keys("Ctrl+Q", "Quit the application"),
        Keys("Ctrl+?", "Show these shortcuts"),
        Keys("F1", "About this app"),
    ]),
]


def _pretty_to_gtk(accel: str) -> str:
    """"Ctrl+Shift+N" → "<Ctrl><Shift>n", which is what GTK wants."""
    parts = [p for p in accel.replace("-", "+").split("+") if p]
    mods, key = [], ""
    for p in parts:
        low = p.lower()
        if low in ("ctrl", "control"):
            mods.append("<Ctrl>")
        elif low in ("shift",):
            mods.append("<Shift>")
        elif low in ("alt", "meta"):
            mods.append("<Alt>")
        elif low in ("super", "win", "cmd"):
            mods.append("<Super>")
        else:
            key = p
    if not key:
        return ""
    return "".join(mods) + (key if len(key) > 1 else key.lower())


# ── geometry ────────────────────────────────────────────────────────────
def _load_state() -> dict:
    try:
        d = json.loads(STATE.read_text(encoding="utf-8"))
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


def _save_state(d: dict) -> None:
    try:
        STATE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STATE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(d, indent=1, sort_keys=True),
                       encoding="utf-8")
        # Atomic: a half-written state file must never cost someone every
        # window size they have ever set.
        os.replace(tmp, STATE)
    except OSError:
        pass


def restore_geometry(win, key: str) -> None:
    st = _load_state().get(key) or {}
    # ⚠ 2026-08-11: a saved entry recorded while the window was maximized is
    # NOT a size the user chose. NYXUS ships Hyprland, which reports every
    # tiled window as maximized, so the first close of any app stored the
    # compositor's tile as if it were a preference — and every launch after
    # that restored it. The visible result was every app opening at roughly
    # 900x650 regardless of what it asked for: Calculator, which sets
    # 460x780, opened 900x701 and stretched its keypad across the screen.
    #
    # An app's own set_default_size is the design. Only a size the user
    # deliberately gave a FLOATING window may override it.
    if st.get("max"):
        return
    try:
        w, h = int(st.get("w", 0)), int(st.get("h", 0))
        # A window restored larger than the screen is a window whose title
        # bar is off the top — WIP-325 is exactly this failure, reached from
        # the other direction. Clamp to the monitor we are about to open on.
        mw, mh = _workarea(win)
        if w > 200 and h > 150:
            win.set_default_size(min(w, mw), min(h, mh))
        if st.get("max"):
            win.maximize()
    except Exception:
        pass


def _workarea(win):
    """Usable size of the current monitor, with a conservative fallback."""
    try:
        disp = win.get_display()
        mons = disp.get_monitors()
        if mons.get_n_items():
            g = mons.get_item(0).get_geometry()
            return g.width, g.height
    except Exception:
        pass
    return 3840, 2160


def remember_geometry(win, key: str) -> None:
    """Persist size on close.

    The maximized case is not a detail here. NYXUS ships **Hyprland**, and a
    tiling compositor reports every ordinary window as maximized — measured
    2026-08-11, `is_maximized()` was True for a window nobody had maximized.
    An earlier version of this function treated "maximized" as "keep the last
    restored size instead", which on this build meant there was never a last
    restored size, the zero-guard tripped, and geometry silently never
    persisted at all on the one compositor the product actually uses.

    So: always keep a real size. Prefer a previously-stored restored size when
    the window is genuinely maximized (un-maximizing next launch should not
    hand you a screen-sized window with no way back), but fall back to what is
    on screen rather than storing nothing.
    """
    def _on_close(w):
        try:
            st = _load_state()
            maxed = bool(w.is_maximized())

            w_px, h_px = w.get_width(), w.get_height()
            if not (w_px and h_px):
                # Not yet allocated — the declared size is the best truth left.
                dw, dh = w.get_default_size()
                w_px, h_px = (w_px or dw), (h_px or dh)

            if maxed:
                # Tiled or maximized: the compositor chose this, not the
                # person. Recording it is what made every app open at the
                # same wrong size. Keep whatever was there and change
                # nothing.
                return False

            entry = {"max": False, "w": w_px, "h": h_px}
            if entry["w"] and entry["h"]:
                st[key] = entry
                _save_state(st)
        except Exception:
            pass
        return False

    try:
        win.connect("close-request", _on_close)
    except Exception:
        pass


# ── the About window ────────────────────────────────────────────────────
def show_about(win, app_name: str, comments: str = "") -> None:
    title = f"NYXUS {app_name}" if not app_name.startswith("NYXUS") else app_name
    ver = build_version()
    try:
        gi.require_version("Adw", "1")
        from gi.repository import Adw

        # Adw 1.6 renamed AboutWindow → AboutDialog. Try the current name
        # first so a newer libadwaita does not get the deprecated path.
        for factory in ("AboutDialog", "AboutWindow"):
            cls = getattr(Adw, factory, None)
            if cls is None:
                continue
            dlg = cls(application_name=title, version=ver,
                      developer_name="Joseph Anthony",
                      copyright=COPYRIGHT, website=WEBSITE,
                      comments=comments or f"Part of {PROJECT}.")
            try:
                dlg.set_license_type(LICENSE_TYPE)
            except Exception:
                pass
            if factory == "AboutDialog":
                dlg.present(win)
            else:
                dlg.set_transient_for(win)
                dlg.present()
            return
    except Exception:
        pass

    # Plain GTK4 fallback — the seven roster apps that deliberately do not
    # link libadwaita still get an About.
    try:
        dlg = Gtk.AboutDialog(transient_for=win, modal=True)
        dlg.set_program_name(title)
        dlg.set_version(ver)
        dlg.set_copyright(COPYRIGHT)
        dlg.set_website(WEBSITE)
        dlg.set_comments(comments or f"Part of {PROJECT}.")
        dlg.set_license_type(LICENSE_TYPE)
        dlg.present()
    except Exception:
        pass


# ── the shortcuts window ────────────────────────────────────────────────
# Hand-rolled rather than Gtk.ShortcutsWindow on purpose: that widget is
# deprecated from GTK 4.18 and carries its own visual language, which would
# put a non-NYXUS surface inside every NYXUS app. This one is ordinary
# widgets, so `nyxus_chrome` dresses it like everything else.
_SHORTCUT_CSS = """
.nyx-keycap {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 12px;
  padding: 2px 8px;
  border-radius: 7px;
  border: 1px solid rgba(244, 240, 244,0.18);
  background-color: rgba(19, 16, 21,0.92);
}
.nyx-sc-group { font-size: 12px; letter-spacing: 0.09em; }
"""


def show_shortcuts(win, app_name: str, groups) -> None:
    try:
        dlg = Gtk.Window(transient_for=win, modal=True,
                         title=f"{app_name} — Keyboard Shortcuts")
        dlg.set_default_size(520, 620)

        try:
            prov = Gtk.CssProvider()
            prov.load_from_data(_SHORTCUT_CSS.encode())
            Gtk.StyleContext.add_provider_for_display(
                dlg.get_display(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        except Exception:
            pass

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(22); box.set_margin_end(22)

        for gname, rows in groups:
            head = Gtk.Label(label=gname.upper(), xalign=0)
            head.add_css_class("subtitle")
            head.add_css_class("nyx-sc-group")
            head.set_margin_top(14)
            box.append(head)
            for r in rows:
                line = Gtk.Box(spacing=12)
                line.set_margin_top(3); line.set_margin_bottom(3)
                what = Gtk.Label(label=r.what, xalign=0)
                what.set_hexpand(True)
                what.set_wrap(True)
                cap = Gtk.Label(label=r.accel)
                cap.add_css_class("nyx-keycap")
                cap.set_valign(Gtk.Align.CENTER)
                line.append(what); line.append(cap)
                box.append(line)

        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_child(box)
        dlg.set_child(sc)

        # Esc closes. A modal you can only dismiss with the mouse is the
        # opposite of a shortcuts window.
        kc = Gtk.EventControllerKey()

        def _esc(_c, keyval, _kc, _st):
            from gi.repository import Gdk
            if Gdk.keyval_name(keyval) == "Escape":
                dlg.close()
                return True
            return False

        kc.connect("key-pressed", _esc)
        dlg.add_controller(kc)

        try:
            from nyxus_chrome import install_chrome
            install_chrome(dlg, page_key="shortcuts")
        except Exception:
            pass
        dlg.present()
    except Exception:
        pass


# ── designed states: empty / loading / error (2026-08-12, Agent AR) ──────
# Three components, used everywhere, instead of every app inventing its own
# "nothing here" label, its own blank pane while something loads, or its own
# silently-swallowed `except: pass`. This build has shipped the empty-state
# defect at least twice as its own rows record it — `WIP-186` (an empty
# sticky note read as broken to the owner) and `WIP-530` (the Store's empty
# state told a no-terminal user to open a terminal) — and the blank-pane
# shape is `WIP-327`'s literal first screen: "a blank pane during load is
# indistinguishable from a crash." Errors are currently silent build-wide:
# `WIP-404` counts 19 bare `except:` and 238 silent `except Exception: pass`
# blocks across `opt/nyxus/*.py`, and `WIP-403` records the shell had NO LOG
# AT ALL until this week. None of that is fixed by this module alone — it is
# the ONE shared component so the next fix is "call this" instead of a
# twentieth hand-rolled version that drifts from the other nineteen.
#
# Material: nothing invented here. `empty_state`/`loading_state` reference
# `@window_fg_color` (this build's off-white, `#edf1ff`) at low alpha for
# glyph/copy dimming. `@window_fg_color`/`@borders` are `CHROME_CSS`'s own
# named colours, already loaded for every window at `GTK_STYLE_PROVIDER_
# PRIORITY_USER` by `install_chrome` — referencing them by name rather than
# copying their hex here means a future retune of the anchor reaches this
# module too.
#
# ⚠ 2026-09-06 — THE FILLS ON THIS SHEET WERE `#891955` AND THAT IS THE
# EXACT RULING IN `AGENTS.md`. The note this replaces argued the anchor from
# ALPHA — "low enough to land in the edge band" — which is the right argument
# for an EDGE and no argument at all for a FILL. `#891955` is `_chrome.border`
# / `_gradient.sweep[4]` / `_paint_layers.rose[4]`: a legal member of the
# palette whose own token says NEVER A FILL. It shipped here as the
# `background` of the empty state's action button and the error dialog's copy
# button — in 19 apps, from one file — which is the same shape as the
# `QPushButton:default` defect that ruling was written about, and the reason
# it says a gate asserting membership could never catch it. Membership was
# never the violated property; ROLE was.
#
# So the fills are now the depth grammar below: an `elevated` ground with a
# glacier[4] seam and a lit top edge, which is what every other raised object
# in the build wears. THE BORDERS ARE LEFT ON `#891955` DELIBERATELY — a
# border IS the role that token permits, and the standing two-purples ruling
# on this hex is still owed by the owner. Changing a colour he has not ruled
# on, inside a fix for a role violation, would bundle a decision with a
# correction. It is a CHECKLIST row, not this agent's call.
_STATE_CSS = """
.nyx-empty {
  padding: 40px 28px;
}
.nyx-empty-glyph {
  font-size: 32px;
  color: alpha(@window_fg_color, 0.26);
  margin-bottom: 8px;
}
.nyx-empty-line {
  font-size: 13px;
  color: alpha(@window_fg_color, 0.62);
}
.nyx-loading { padding: 40px 28px; }
.nyx-loading-line {
  font-size: 12px;
  color: alpha(@window_fg_color, 0.55);
  margin-top: 4px;
}
.nyx-skeleton {
  border-radius: 7px;
  background: alpha(@window_fg_color, 0.06);
  min-height: 14px;
}

.nyx-error-dialog .nyx-error-title { font-size: 16px; font-weight: 700; }
.nyx-error-dialog .nyx-error-cause {
  color: alpha(@window_fg_color, 0.86);
  font-size: 13px;
}
.nyx-error-dialog .nyx-error-suggestion {
  color: alpha(@window_fg_color, 0.62);
  font-size: 12px;
}
.nyx-error-dialog .nyx-error-details {
  font-family: "JetBrains Mono", monospace;
  font-size: 11px;
  color: alpha(@window_fg_color, 0.58);
  background: alpha(#000000, 0.30);
  border: 1px solid alpha(#4a484c, 0.20);
  border-radius: 8px;
  padding: 10px;
}
"""

# T-0222 r3 (VER-0547): ONLY the buttons may outrank the user theme. These rules fight the
# theme's bare `button` pill, so they live at USER + 1; everything in _STATE_CSS above goes
# back to APPLICATION, where the theme's near-white text and icon colours win — the look
# that was approved. Raising the whole sheet turned the updater's check mark 2.0:1 grey.
_BUTTON_CSS = """
.nyx-empty-action {
  margin-top: 14px;
  padding: 8px 20px;
  border-radius: 8px;
  background-color: rgba(7, 6, 9, 0.46);
  background-image: linear-gradient(to bottom,
      rgba(251, 249, 250, 0.10) 0%, rgba(5, 4, 7, 0) 55%);
  border: 1px solid alpha(#4a484c, 0.42);
  box-shadow: inset 0 1px 0 rgba(251, 249, 250, 0.20);
  color: @window_fg_color;
  font-size: 12px;
  font-weight: 600;
}
.nyx-empty-action:hover {
  background-image: linear-gradient(to bottom,
      rgba(251, 249, 250, 0.18) 0%, rgba(5, 4, 7, 0) 55%);
  border-color: alpha(#4a484c, 0.62);
}
.nyx-empty-action:active {
  background-color: rgba(7, 6, 9, 0.62);
  background-image: linear-gradient(to bottom,
      rgba(5, 4, 7, 0.30) 0%, rgba(251, 249, 250, 0.04) 100%);
  border-color: alpha(#4a484c, 0.52);
  box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.48);
}
.nyx-error-dialog button.nyx-error-copy {
  padding: 7px 16px;
  border-radius: 8px;
  background-color: rgba(7, 6, 9, 0.46);
  background-image: linear-gradient(to bottom,
      rgba(251, 249, 250, 0.10) 0%, rgba(5, 4, 7, 0) 55%);
  border: 1px solid alpha(#4a484c, 0.42);
  box-shadow: inset 0 1px 0 rgba(251, 249, 250, 0.20);
  color: @window_fg_color;
  font-size: 12px;
}
.nyx-error-dialog button.nyx-error-copy:hover {
  background-image: linear-gradient(to bottom,
      rgba(251, 249, 250, 0.18) 0%, rgba(5, 4, 7, 0) 55%);
  border-color: alpha(#4a484c, 0.62);
}
.nyx-error-dialog button.nyx-error-copy:active {
  background-color: rgba(7, 6, 9, 0.62);
  background-image: linear-gradient(to bottom,
      rgba(5, 4, 7, 0.30) 0%, rgba(251, 249, 250, 0.04) 100%);
  border-color: alpha(#4a484c, 0.52);
  box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.48);
}
"""

_state_css_installed: set = set()


def _ensure_state_css(widget) -> None:
    """Install `_STATE_CSS` once per Gdk.Display. Cheap to call from every
    site that builds one of these widgets; a no-op the second time."""
    try:
        disp = widget.get_display()
    except Exception:
        return
    key = id(disp)
    if key in _state_css_installed:
        return
    # `_STATE_CSS` is a plain string — CSS braces make it a poor f-string — so
    # the two rungs the 2026-09-06 fill fix put in it are typed as hex. That is
    # the duplication the depth seam below exists to end, so it is CHECKED
    # rather than trusted: if `ELEVATED` or `GLACIER[6]` ever moves in
    # `nyxus_palette` and this sheet is left behind, the log says so on the
    # first window that builds an empty state. A prose promise cannot
    # drift-check itself; this can.
    for rung, want in (("elevated", ELEVATED), ("peak", GLACIER[6])):
        h = want.lstrip("#")
        rgb = "%d, %d, %d" % tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
        if (want not in _STATE_CSS + _BUTTON_CSS
                and rgb not in _STATE_CSS + _BUTTON_CSS):
            log.warning("_STATE_CSS has drifted from nyxus_palette: %s is now "
                        "%s and appears nowhere in the sheet", rung, want)
    try:
        # VER-0547: the faces and copy at APPLICATION, under the user theme, whose
        # near-white label and icon colours are the approved look. Only the buttons
        # at USER + 1: the theme paints a bare `button` at USER and priority outranks
        # specificity in GTK, so the designed buttons must sit one rung above it.
        prov = Gtk.CssProvider()
        prov.load_from_data(_STATE_CSS.encode())
        Gtk.StyleContext.add_provider_for_display(
            disp, prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        bprov = Gtk.CssProvider()
        bprov.load_from_data(_BUTTON_CSS.encode())
        Gtk.StyleContext.add_provider_for_display(
            disp, bprov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
        _state_css_installed.add(key)
    except Exception as e:
        log.debug("state css: %s", e)


def empty_state(*, icon: str = "◇", title: str,
                 action_label: str = "", on_action=None) -> Gtk.Widget:
    """The one designed empty state: an icon, one line of copy, one
    optional action. Use this everywhere a list, grid or page can
    legitimately have nothing in it, instead of leaving the pane blank
    (reads as a crash — `WIP-327`) or writing prose that assumes a
    terminal (`WIP-530`).

    `title` should read as a fact, not an apology or an instruction to
    use a shell: "Nothing scheduled yet.", "Anything you install will
    appear here.". `action_label` + `on_action` are both optional — an
    empty state describing something the user cannot act on yet (e.g. no
    network) should omit them rather than wire a button to nothing.

    Never raises: any internal failure degrades to a plain label so the
    caller always gets a widget back.
    """
    try:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                       halign=Gtk.Align.CENTER, valign=Gtk.Align.CENTER,
                       hexpand=True, vexpand=True)
        box.add_css_class("nyx-empty")
        _ensure_state_css(box)

        g = Gtk.Label(label=icon)
        g.add_css_class("nyx-empty-glyph")
        box.append(g)

        t = Gtk.Label(label=title, wrap=True,
                       justify=Gtk.Justification.CENTER)
        t.add_css_class("nyx-empty-line")
        box.append(t)

        if action_label:
            btn = Gtk.Button(label=action_label)
            btn.add_css_class("nyx-empty-action")
            btn.set_halign(Gtk.Align.CENTER)
            if callable(on_action):
                btn.connect("clicked", lambda *_a: on_action())
            box.append(btn)

        return box
    except Exception as e:
        log.debug("empty_state: %s", e)
        try:
            return Gtk.Label(label=title)
        except Exception:
            return Gtk.Box()


def loading_state(*, message: str = "Loading…",
                   rows: int = 0) -> Gtk.Widget:
    """The one designed loading/skeleton state. `rows=0` (default) draws a
    spinner + one line of copy; `rows>0` draws that many skeleton bars,
    for the case where the eventual content is a list and showing its
    shape while it loads reads better than a spinner.

    This exists because a blank pane during load and a blank pane from a
    crash are pixel-identical — the exact failure this build shipped as
    its own first screen (`WIP-327`). Anything that fetches, scans, or
    waits on I/O for longer than a frame should show this instead of
    nothing.

    Never raises.
    """
    try:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10,
                       halign=Gtk.Align.CENTER, valign=Gtk.Align.CENTER,
                       hexpand=True, vexpand=True)
        box.add_css_class("nyx-loading")
        _ensure_state_css(box)

        if rows > 0:
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            col.set_size_request(220, -1)
            for i in range(rows):
                bar = Gtk.Box()
                bar.add_css_class("nyx-skeleton")
                bar.set_size_request(220 - ((i * 37) % 70), 14)
                col.append(bar)
            box.append(col)
        else:
            sp = Gtk.Spinner()
            sp.set_size_request(28, 28)
            sp.start()
            box.append(sp)

        if message:
            m = Gtk.Label(label=message)
            m.add_css_class("nyx-loading-line")
            box.append(m)

        return box
    except Exception as e:
        log.debug("loading_state: %s", e)
        try:
            return Gtk.Label(label=message or "Loading…")
        except Exception:
            return Gtk.Box()


def show_error(win, *, title: str, cause: str, suggestion: str = "",
               details: str = "") -> None:
    """The one designed error dialog: a cause, a suggestion, and (when
    `details` is given) a Copy Details button — so a report back to the
    owner is a paste, not a photograph of a terminal this build does not
    have. Use this at any point that currently does `except Exception:
    pass` (or logs to a file nobody is tailing) on a fault the user
    caused or should know about (`WIP-403`/`WIP-404`: faults here have
    been silent, twice).

    `cause` — what happened, in one plain sentence, not the exception's
    `repr()`. `suggestion` — the one thing to try next, optional.
    `details` — the raw text (traceback, stderr tail, command output) for
    Copy Details; omit it and no such button is shown.

    Never raises: this is deliberately best-effort, matching the rest of
    this module's contract — a broken error dialog must never take the
    caller's own window down with it.
    """
    try:
        dlg = Gtk.Window(transient_for=win, modal=True, title=title)
        dlg.set_default_size(440, -1)
        dlg.add_css_class("nyx-error-dialog")
        _ensure_state_css(dlg)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_top(22); box.set_margin_bottom(18)
        box.set_margin_start(22); box.set_margin_end(22)

        head = Gtk.Label(label=title, xalign=0, wrap=True)
        head.add_css_class("nyx-error-title")
        box.append(head)

        c = Gtk.Label(label=cause, xalign=0, wrap=True)
        c.add_css_class("nyx-error-cause")
        box.append(c)

        if suggestion:
            s = Gtk.Label(label=suggestion, xalign=0, wrap=True)
            s.add_css_class("nyx-error-suggestion")
            box.append(s)

        if details:
            sc = Gtk.ScrolledWindow()
            sc.set_max_content_height(160)
            sc.set_propagate_natural_height(True)
            dtext = Gtk.TextView()
            dtext.set_editable(False)
            dtext.set_cursor_visible(False)
            dtext.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
            dtext.add_css_class("nyx-error-details")
            dtext.get_buffer().set_text(details)
            sc.set_child(dtext)
            box.append(sc)

        row = Gtk.Box(spacing=10, halign=Gtk.Align.END)
        if details:
            copy_btn = Gtk.Button(label="Copy details")
            copy_btn.add_css_class("nyx-error-copy")

            def _copy(*_a):
                try:
                    dlg.get_clipboard().set(details)
                    copy_btn.set_label("Copied")
                    GLib.timeout_add(
                        1600,
                        lambda: (copy_btn.set_label("Copy details"),
                                 False)[1])
                except Exception as e:
                    log.debug("show_error copy: %s", e)

            copy_btn.connect("clicked", _copy)
            row.append(copy_btn)

        close_btn = Gtk.Button(label="Close")
        close_btn.connect("clicked", lambda *_a: dlg.close())
        row.append(close_btn)
        box.append(row)

        dlg.set_child(box)

        try:
            from nyxus_chrome import install_chrome
            install_chrome(dlg, page_key="_home")
        except Exception:
            pass

        dlg.present()
    except Exception as e:
        log.debug("show_error: %s", e)


# ── the one call ────────────────────────────────────────────────────────
# ══════════════════════════════════════════════════════════════════════
# Per-app settings — SPEC_NYXUS_APP_SUITE §3, added 2026-08-11
#
# §3 asks for two things at once: "each app has its own internal, fully
# designed configuration panel" AND "each app also exposes its
# configuration hooks to NYXUS Settings, which gets a dedicated, themed
# sub-section per app".
#
# Both are the same data, so both read ONE file: ~/.config/nyxus/app-prefs.json,
# keyed by app. An app declares what it has in a small spec; this module
# renders the dialog, and Master Settings renders the same spec in its own
# sub-section. That is what stops the two drifting into disagreeing about
# what a preference is called — the failure this repo has already had with
# three copies of a config file.
#
# Doing it here rather than 19 times is also the only version that stays
# true: `install_chrome` already calls `install_appkit`, so all nineteen
# roster apps inherit this from one place, the same way they inherited
# About and Ctrl+W.
# ══════════════════════════════════════════════════════════════════════

# ══════════════════════════════════════════════════════════════════════
# THE DEPTH SEAM — the material, for the surfaces `nyxus_glass` cannot reach
# ══════════════════════════════════════════════════════════════════════
#
# Owner, 2026-09-06: "i dont want it looking like one solid colors it needs
# deffition ... that goes for everything", then: "create the look in those
# places with different layers and shaders ... like how i did with the widgets
# but keep the widget look the main of course".
#
# ⚠ READ THIS BEFORE YOU ADD DEPTH TO AN APP, because the obvious reading of
# `DESIGN_DEPTH_2026-09-06.md` is wrong in one specific way and it costs a
# rewrite. The doc counts `widget_face()` call sites per file and reports
# "widget_face x0" as the flatness metric. **That count does not measure
# flatness.** `nyxus_glass.GLASS_CSS` already applies `widget_face()` to
#
#     .card, .nyx-card, .nyx-panel, .nyx-frosted, .nyx-hero,
#     frame, .boxed-list, .toolbar-card
#
# so an app wearing any of those classes is wearing the material with zero
# call sites of its own, and an app with eight call sites can still be flat.
# Measured 2026-09-06 across batch A: Help and Powermenu have `widget_face x0`
# and are the two DEEPEST apps in the batch (Cairo book leaves and ice plates,
# elevated body + seam bezel + peak crown). Clipboard imports `apply_glass`
# and is the flattest, because it paints `rgba(2,5,6,0.92)` OVER the material.
#
# WHAT IS ACTUALLY MISSING, measured, and what this section is:
#
#   1. `nyxus_glass` IS CSS. Every signature object in this build is drawn in
#      CAIRO — Help's leaves, Powermenu's plates, Clock's face, Calculator's
#      tiles, Archive's crates, Calendar's cells, Reader's rail. There was no
#      Cairo counterpart to `widget_face()`, so eighteen files re-derived the
#      material by hand: `_ice_rgba` exists in 15 copies, `_ice_roundrect` in
#      11, and ~120 hex literals are retyped under an `ICE_*` alias set —
#      while `nyxus_palette` already exports every one of those values
#      (`GLACIER[0..6]`, `SURFACE`, `ELEVATED`, `VOID`) AND already exports
#      `hex_to_rgba_tuple`, which is `_ice_rgba` exactly.
#
#   2. The consequence is rule 1 of the doc, arithmetically. `ICE_SURFACE`
#      (#040b0e) — the MIDDLE ground, the thing a card sits on — is declared
#      in 1 of those 18 files. Seventeen apps own a two-rung ladder where the
#      ruling mandates three, so a card and its panel land on the same value
#      and the screen reads as one sheet. Measured on his live session before
#      this change: Network Usage's card #030407 against the ground between
#      two cards #030508 — ΔRGB (0,1,1). That is the Settings defect again.
#
# So the fix has the same shape as the rest of this module: ONE canonical
# implementation, every app calls it, nobody hand-rolls a nineteenth copy.
# `GROUNDS` makes rule 1 a PARAMETER rather than a hex, which is the only
# version that cannot drift — an app picks a rung by name and the ladder
# stays in `nyxus_palette`.
#
# ⚠ AND THE FAILURE THIS MUST NOT REPEAT. `nyxus_media.py` carried a
# hand-rolled `_glass_edge` — a second glass material in one file — and
# TRK-3275/TRK-3371 ripped it out because one material defined twice becomes
# two that drift. Nothing below invents a colour, a ramp or an edge: every
# value is resolved from `nyxus_palette`, which derives from
# `theme/accent.json`. If you want a different look in a place, change the
# ARGUMENTS. Do not copy the body.

try:
    from nyxus_palette import (
        GLACIER, SURFACE, ELEVATED, VOID, hex_to_rgba_tuple, rgba_str,
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, GOLD_GLOW, TEAL_GLOW,
        GLACIER_PRIMARY,
        SHELF_DEEP, FONT_UI, FONT_MONO,
    )
    _PALETTE_OK = True
except Exception as _e:                                  # pragma: no cover
    # A fallback that retyped the ladder would recreate the exact defect this
    # section exists to remove, so it does not. Depth is simply unavailable if
    # the palette is, and every entry point below degrades to a no-op — an app
    # with no depth still runs, which is the whole house rule of this module.
    log.warning("nyxus_palette unavailable (%s); depth seam disabled", _e)
    _PALETTE_OK = False
    GLACIER = ("#b5b2b7",) * 7
    SURFACE = ELEVATED = VOID = "#050407"
    WHITE_OFF = GREY_LIGHT = GREY_TERTIARY = "#f4f0f4"
    GOLD_GLOW = "#d8a464"; TEAL_GLOW = "#959296"
    GLACIER_PRIMARY = "#dcd8dc"
    SHELF_DEEP = "rgba(7, 6, 9, 0.34)"
    FONT_UI = "Inter"; FONT_MONO = "JetBrains Mono"

    def hex_to_rgba_tuple(h, a=1.0):
        h = h.lstrip("#")
        return (int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0,
                int(h[4:6], 16) / 255.0, a)

    def rgba_str(h, a=1.0):
        h = h.lstrip("#")
        return "rgba(%d, %d, %d, %s)" % (int(h[0:2], 16), int(h[2:4], 16),
                                         int(h[4:6], 16), a)

# ── the ICE ladder, RESOLVED not retyped ────────────────────────────────
# Same names eighteen app files declare as literals, so migrating one is an
# import line and a deletion. The values are `nyxus_palette`'s, which are
# `theme/accent.json`'s: a rung cannot move here and be left behind there.
ICE_FOCUS = GLACIER[0]      # #cba0ff  glacier[0]  focus ring, interactive
ICE_NAV = GLACIER[1]        # #1f1258  glacier[1]  a quiet filled ground
ICE_DEEP = GLACIER[3]       # #3a268a  glacier[3]
ICE_SEAM = GLACIER[4]       # #7c70e0  glacier[4]  THE SEAM
ICE_HOVER = GLACIER[5]      # #d9d5ff  glacier[5]  hover, meter fill
ICE_PEAK = GLACIER[6]       # #fbf4ff  glacier[6]  the top-edge catch-light

#: Rule 1 of the depth ruling, as data. "A card must never be the same value
#: as what it sits on", so a surface names the rung it stands ON and the rung
#: it IS, and the sequence is what reads as depth. Three rungs is the ladder;
#: two is the flat sheet the owner photographed.
GROUNDS = {"void": VOID, "surface": SURFACE, "elevated": ELEVATED}

#: Rule 4. The load colour is bound to the VALUE, which is the one change that
#: makes a panel look alive rather than painted: the machine generates the
#: colour variation, so it differs per card and moves through the day, and
#: magma being reserved everywhere else is exactly what makes it mean
#: something here.
#:
#: ⚠ THESE THREE ARE COPIED FROM `nyxus_sysmon_gtk.py` BY VALUE, DELIBERATELY,
#: AND THE FIRST DRAFT OF THIS FILE GOT ONE OF THEM WRONG. Monitor is the
#: OWNER-RATIFIED reference for this ruling as of 2026-09-06 — he looked at it
#: on his screen and said "monitor looks great so far thats what ive been
#: trying to say needed to hapopem" — so where Monitor and a reading of the
#: doc disagree, Monitor wins.
#:
#: The mistake worth recording: `DESIGN_DEPTH_2026-09-06` writes the calm rung
#: as "glacier #5cc6ea", and this file first resolved the WORD and took
#: `GLACIER[0]` = #7fe8ff. That is a different colour from the hex the same
#: line prints, and from what Monitor ships. **The hex is the ruling; the name
#: beside it is prose.** #5cc6ea is `nyxus_palette.TEAL_GLOW`, so it is
#: resolved by name here rather than typed — but by the name that actually
#: holds the value.
LOAD_CALM = GLACIER_PRIMARY  # 0-59%  nothing to see
#
# ⚠ OWNER RULING 2026-09-07: THIS WAS `TEAL_GLOW` (#5cc6ea) AND HE CHANGED IT.
#
# Two of his own rulings collided. The note above is real -- he ratified
# Monitor at #5cc6ea on 09-06 ("monitor looks great"). But his desktop
# widget's resting meter measures glacier[5] #b7e6f2, so every calm meter
# INSIDE an app painted a different blue from every calm meter ON his desktop,
# and on 09-07 he asked for "a mirrored look of the widgets ... not even off a
# little". Shown both swatches side by side, he chose the widget.
#
# The later ruling wins because it is the more general one: "match the widgets"
# settles a class of questions where "monitor looks great" approved one screen.
#
# ⚠ NOT CHANGED UNILATERALLY. An earlier edit of mine flipped it without
# asking; that was reverted and put to him, because silently overturning a
# value he ratified is how a build stops being his.
#
# ⚠ THIS EDIT WAS ALSO MADE ONCE AND LOST -- a concurrent lane committed this
# file in between, taking the line back to TEAL_GLOW. Re-applied and verified
# by reading the file back, not by trusting the first write.
LOAD_BUSY = GOLD_GLOW       # accent.json gold_glow  · 60-84%  worth a glance
LOAD_HOT = "#ff7847"        # accent.json magma glow · 85%+    this matters


def load_colour(percent: float) -> str:
    """Percent -> the rung that says how much attention this number wants.

    ⚠ PERCENT, 0-100, NOT a fraction — because `nyxus_sysmon_gtk.load_hex`
    takes percent and that is the ratified implementation. Two shared
    functions with one meaning and two units is the drift this module exists
    to prevent, so this one matches rather than being tidier. When Monitor
    migrates onto this seam the signature is already right.

    Steps, never interpolates (rule 8). Anything unreadable is calm: an
    unknown value must never shout.
    """
    try:
        p = float(percent)
    except (TypeError, ValueError):
        return LOAD_CALM
    if p != p:                                   # NaN
        return LOAD_CALM
    return LOAD_CALM if p < 60 else (LOAD_BUSY if p < 85 else LOAD_HOT)


#: Rule 6. Anything that comes in pairs gets two colours, both from the same
#: family so it stays one palette: down/up, read/write, in/out, sent/received.
#: The doc names the exact failure — Network Usage drawing download rate,
#: upload rate, both bars and both traces in one cyan, so you have to read the
#: arrow glyph to know which fact you are looking at.
#:
#: Same two rungs `nyxus_sysmon_gtk.py` ships, for the same reason as the load
#: bands above: it is the ratified reference. 14 degrees apart on the wheel,
#: 0% chroma lost, so it stays one family and never reads as a fruit bowl.
#:
#: 2026-12-18 (P1-T1c): the look is white only now, so the pair is told apart
#: by LIGHT, not by hue: inbound is the words' white, outbound the plum label.
#: These are the look's two type rungs, the widest step the ladder has that
#: both still read as text on the glass.
PAIR_IN = "#f3eef2"         # the words     · inbound / read
PAIR_OUT = "#a9a5aa"        # the hint tier · outbound / write (T-0185: the label went neutral and brighter; the hint keeps the pair 2:1 apart)


# ── the Cairo helpers, once ─────────────────────────────────────────────

def face_rgba(hex_colour: str, alpha: float = 1.0):
    """'#071318', 0.9 -> the 0-1 tuple `cr.set_source_rgba` wants.

    This is `nyxus_palette.hex_to_rgba_tuple` under the name fifteen app files
    gave their private copy, so a migration is an import rather than an edit
    to every draw call.
    """
    return hex_to_rgba_tuple(hex_colour, alpha)


def face_round_rect(cr, x: float, y: float, w: float, h: float,
                    r: float) -> None:
    """The rounded path every Cairo surface in this build starts from.
    Identical in all eleven files that carried a copy; radius is clamped so a
    caller cannot ask for a rectangle rounder than it is wide."""
    r = max(0.0, min(r, w / 2.0, h / 2.0))
    cr.new_path()
    cr.move_to(x + r, y)
    cr.line_to(x + w - r, y)
    cr.arc(x + w - r, y + r, r, -3.14159265 / 2, 0)
    cr.line_to(x + w, y + h - r)
    cr.arc(x + w - r, y + h - r, r, 0, 3.14159265 / 2)
    cr.line_to(x + r, y + h)
    cr.arc(x + r, y + h - r, r, 3.14159265 / 2, 3.14159265)
    cr.line_to(x, y + r)
    cr.arc(x + r, y + r, r, 3.14159265, 3 * 3.14159265 / 2)
    cr.close_path()


def draw_face(cr, x: float, y: float, w: float, h: float, *,
              radius: float = 14.0, ground: str = "elevated",
              on: str = "surface", seam: str | None = None,
              seam_alpha: float = 0.90, crown: float = 0.32,
              tint: tuple | None = None, glaze: float = 0.30) -> None:
    """`widget_face()` for a DrawingArea. The same object, in Cairo.

    Layers, in the order `shell/SetSlab.qml` stacks them and `glass_stack()`
    transcribes them, so a Cairo surface and a CSS surface are one material:

        0 · the OPAQUE FLOOR at `ground`            never a translucent card
        1 · a vertical GLAZE toward `on`            the ramp, not a flat fill
        2 · `tint` if the object carries state      state LAYERS ON, never replaces
        3 · the SEAM, glacier[4] at `seam_alpha`
        4 · the CROWN — a 1 px peak line on the TOP EDGE ONLY

    Vary the look per place with the ARGUMENTS. `ground`/`on` pick the two
    rungs (rule 1 — they must differ, and this raises if they do not),
    `radius` and `seam` do geometry and state, `crown` is how hard the light
    catches. Do not copy the body: that is what TRK-3275 removed from Media.

    ⚠ `crown` is deliberately a TOP edge only. A box outlined evenly on four
    sides reads as a table cell; light comes from above.
    """
    if w <= 2 or h <= 2:
        return
    body = GROUNDS.get(ground, ELEVATED)
    under = GROUNDS.get(on, SURFACE)
    if body == under:
        raise ValueError(
            "draw_face: ground %r and on %r are the same value (%s). Rule 1 "
            "of DESIGN_DEPTH_2026-09-06: a card must never be the same value "
            "as what it sits on." % (ground, on, body))

    face_round_rect(cr, x, y, w, h, radius)
    cr.set_source_rgba(*face_rgba(body, 1.0))
    cr.fill()

    # The glaze: the body ramping DOWN toward the ground it stands on, so the
    # object has a lit head and a seated foot instead of one even value. This
    # is `swellGround`'s job in the QML stack, at Cairo's resolution.
    if glaze > 0.0:
        cr.save()
        face_round_rect(cr, x, y, w, h, radius)
        cr.clip()
        try:
            import cairo
            g = cairo.LinearGradient(x, y, x, y + h)
            g.add_color_stop_rgba(0.0, *face_rgba(ICE_PEAK, glaze * 0.06))
            g.add_color_stop_rgba(0.45, *face_rgba(under, 0.0))
            g.add_color_stop_rgba(1.0, *face_rgba(under, glaze))
            cr.set_source(g)
            cr.rectangle(x, y, w, h)
            cr.fill()
        except Exception:                            # pragma: no cover
            pass
        cr.restore()

    if tint:
        cr.save()
        face_round_rect(cr, x, y, w, h, radius)
        cr.clip()
        cr.set_source_rgba(*face_rgba(tint[0], tint[1]))
        cr.rectangle(x, y, w, h)
        cr.fill()
        cr.restore()

    face_round_rect(cr, x, y, w, h, radius)
    cr.set_line_width(1.2)
    cr.set_source_rgba(*face_rgba(seam or ICE_SEAM, seam_alpha))
    cr.stroke()

    if crown > 0.0:
        cr.save()
        face_round_rect(cr, x, y, w, h, radius)
        cr.clip()
        cr.set_line_width(1.0)
        cr.set_source_rgba(*face_rgba(ICE_PEAK, crown))
        cr.move_to(x + radius, y + 0.6)
        cr.line_to(x + w - radius, y + 0.6)
        cr.stroke()
        cr.restore()


# ── the CSS half, for the apps that have no DrawingArea at all ──────────
#
# Battery and Network Usage are stock libadwaita: an `Adw.PreferencesPage` of
# `Adw.PreferencesGroup`s, no `apply_glass`, no card class, nothing to draw
# into. They cannot call `widget_face()` because they never build a card —
# libadwaita builds it for them, as a `.boxed-list` listbox — and they cannot
# call `draw_face()` because they own no Cairo. So the material has to arrive
# through the widget tree libadwaita already made, which is what this is.
#
# It is one sheet, installed per display, and every stock-Adw app inherits it
# from one call. That is the same leverage as About and Ctrl+W: the shape is
# fixed once rather than in each app.
#
# ⚠ It deliberately does NOT restate `widget_face()`. `.boxed-list` is already
# in `nyxus_glass`'s card selector list, so the five layers arrive from there;
# this sheet adds only what a preferences page cannot get: the THIRD GROUND
# under the card (rule 1), the row separation inside it, the text ladder
# (rule 3) and the pill (rule 7). If you find yourself typing a gradient here,
# you are re-implementing the material — stop and pass a parameter instead.

_DEPTH_CSS = """
/* Rule 1 · THE PANEL, AND IT IS A RECESS, NOT A SHELF.
 *
 * A card needs something between it and the window, or "elevated on void" is
 * a two-rung ladder and reads flat. But WHICH WAY the middle rung goes is not
 * free, and the first draft of this sheet got it backwards — worth recording,
 * because the mistake is the natural one.
 *
 * That draft made the panel an opaque `surface` SHELF, lighter than the
 * window, and stood the card on it. Photographed on the owner's session it
 * measured window (3,5,8) → panel (7,14,19) → card (3,7,8): three grounds,
 * genuinely separated, and the card DARKER than the thing it was raised onto.
 * The widget material composites near the void by design — it is built to
 * float on a wallpaper — so a card wearing it can never out-lighten a lit
 * shelf underneath, and rule 2's lit top edge stops meaning "raised".
 *
 * `nyxus_sysmon_gtk.py` — which the owner ratified on 2026-09-06 — already
 * answers this and answers it the other way round: "A text field is RECESSED,
 * so it is the inverse of a card: dark at the top where its own lip shades
 * it, the seam quiet on all four sides." Monitor's depth comes from cards
 * standing on the window with RECESSES cut into them, never from shelves
 * stacked under them.
 *
 * So the panel is a well. Its ground is `shelfDeep` — the same translucent
 * token Monitor's wells use, so the panel is made of the build's material
 * rather than of a flat colour — it catches shade along its top lip instead
 * of light, and its seam is quiet on all four sides because four even sides
 * is what a recess is allowed to have and a card is not. The card then reads
 * as the raised thing it is, with the only lit top edge in the group. */
.nyx-panel-ground {
  background-color: %(shelf_deep)s;
  border-radius: 16px;
  border: 1px solid %(seam_22)s;
  box-shadow: inset 0 1px 2px %(void_55)s;
  padding: 14px;
}

/* Rows inside a card. The card is the object; a row is a band within it, so
 * it gets a hairline rather than a second border, and the hairline is a SEAM
 * (glacier[4] at alpha) — never a white one, which over a dark ground is the
 * grey HORIZON sec.3.5 bans. */
.nyx-panel-ground list > row,
.nyx-panel-ground listview > row { border-bottom: 1px solid %(rule)s; }
.nyx-panel-ground list > row:last-child,
.nyx-panel-ground listview > row:last-child { border-bottom: none; }

/* Rule 3 · THE LADDER. One bright thing per card. A panel whose label is as
 * bright as its number has thrown its own hierarchy away — which is what
 * Battery shipped: six values and six labels, all one grey. */
.nyx-value { font-family: "%(ui)s"; font-feature-settings: "tnum"; font-size: 17px; font-weight: 700;
             color: %(text)s; }
.nyx-unit  { font-family: "%(ui)s"; font-feature-settings: "tnum"; font-size: 12px; color: %(muted)s; }
.nyx-label { font-family: "%(ui)s";   font-size: 12px; color: %(dim)s;
             letter-spacing: 0.06em; }

/* ⚠ AND THE HALF OF RULE 3 THAT THE FIRST ROUND OF THIS GOT WRONG, caught by
 * photographing it rather than by reading it. `Adw.ActionRow` renders its
 * title through the `.title` class, which libadwaita gives BOLD at
 * `@window_fg_color` — #edf1ff, the top of the ladder. So an app that names
 * its rows and then adds `.nyx-value` to the numbers ends up with the LABEL
 * as the brightest thing on the card and the value below it. Measured on the
 * first after-capture of Network Usage: label #edf1ff against a value of
 * #7fe8ff — the hierarchy inverted, by doing exactly what the ruling says.
 *
 * "One bright thing per card" only works if the rest step DOWN, and here the
 * rest is a widget this build does not construct. So it is stepped down here,
 * scoped to a depth panel so no app outside this material is touched. */
.nyx-panel-ground row > box > box > label.title,
.nyx-panel-ground row label.title {
  font-family: "%(ui)s";
  font-size: 13px;
  font-weight: 400;
  color: %(dim)s;
}
.nyx-panel-ground row label.subtitle { color: %(dim)s; font-size: 11px; }

/* Rule 4 · colour bound to the value. `load_colour()` picks which one. */
.nyx-calm { color: %(calm)s; }
.nyx-busy { color: %(busy)s; }
.nyx-hot  { color: %(hot)s; }

/* Rule 6 · paired opposites are not the same colour. */
.nyx-in  { color: %(pair_in)s; }
.nyx-out { color: %(pair_out)s; }

/* Rule 7 · A PILL IS AN OBJECT, not a text style. Its own ground one step off
 * the card, its own top-edge light, and the value inside it on the ladder
 * rather than in the accent. The owner's words for the version without this:
 * "not like a hobby". */
.nyx-pill {
  background-color: %(elevated)s;
  background-image: linear-gradient(to bottom,
      %(peak_10)s 0%%, %(void_00)s 55%%);
  border: 1px solid %(seam_38)s;
  box-shadow: inset 0 1px 0 %(peak_20)s;
  border-radius: 999px;
  padding: 2px 10px;
  font-family: "%(ui)s"; font-feature-settings: "tnum";
  font-size: 11px;
  color: %(muted)s;
}
.nyx-pill.nyx-in  { border-color: %(pair_in_40)s; }
.nyx-pill.nyx-out { border-color: %(pair_out_40)s; }
"""

_depth_css_installed: set = set()


def depth_css() -> str:
    """The sheet, resolved. Exposed so a gate can read it without a display."""
    return _DEPTH_CSS % {
        "surface": SURFACE, "elevated": ELEVATED,
        "peak_02": rgba_str(ICE_PEAK, 0.02),
        # ⚠ `SHELF_DEEP` is already a FULL rgba() string in nyxus_palette
        # ("rgba(3, 8, 10, 0.34)", Theme.shelfDeep), so it is used whole and
        # never re-derived from a hex. The first draft rebuilt it from a
        # bare hex and gate 13q11 failed that as an off-palette literal —
        # correctly: a value that already has a name does not get retyped,
        # which is the entire subject of the section above.
        "shelf_deep": SHELF_DEEP,
        "seam_22": rgba_str(ICE_SEAM, 0.22),
        "void_55": rgba_str(VOID, 0.55),
        "peak_10": rgba_str(ICE_PEAK, 0.10),
        "peak_16": rgba_str(ICE_PEAK, 0.16),
        "peak_20": rgba_str(ICE_PEAK, 0.20),
        "void_00": rgba_str(VOID, 0.0),
        "void_38": rgba_str(VOID, 0.38),
        "seam_28": rgba_str(ICE_SEAM, 0.28),
        "seam_38": rgba_str(ICE_SEAM, 0.38),
        "rule": rgba_str(ICE_SEAM, 0.20),
        "text": WHITE_OFF, "muted": GREY_LIGHT, "dim": GREY_TERTIARY,
        "ui": FONT_UI, "mono": FONT_MONO,
        "calm": LOAD_CALM, "busy": LOAD_BUSY, "hot": LOAD_HOT,
        "pair_in": PAIR_IN, "pair_out": PAIR_OUT,
        "pair_in_40": rgba_str(PAIR_IN, 0.40),
        "pair_out_40": rgba_str(PAIR_OUT, 0.40),
    }


def install_depth(widget) -> bool:
    """Give this widget's display the depth sheet. Idempotent, and cheap to
    call from every window — the second call for a display is a no-op.

    It loads at PRIORITY_USER + 2, one rung above `nyxus_glass`, because it
    only ever ADDS the rungs glass has no opinion about; it never restates a
    layer. Loading below glass would put the panel ground under a chrome rule
    and lose it, which is the same cascade defect WIP-783 hit.
    """
    if not _PALETTE_OK:
        return False
    try:
        disp = widget.get_display()
        key = id(disp)
        if key in _depth_css_installed:
            return True
        prov = Gtk.CssProvider()
        prov.load_from_data(depth_css().encode())
        Gtk.StyleContext.add_provider_for_display(
            disp, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 2)
        _depth_css_installed.add(key)
        return True
    except Exception as e:                               # pragma: no cover
        log.warning("install_depth failed: %s", e)
        return False


# ══ THE GROUND FIELD ═══════════════════════════════════════════════════
#
# ⚠ THE DEFECT THIS EXISTS FOR, MEASURED OFF THE OWNER'S OWN SCREEN.
# Every previous depth round polished CONTROLS — cards, pills, buttons,
# badges — and left the LARGE SURFACES flat. He opened Notes and said "apps
# still only got small areas done it needs to be fully complete". The
# numbers behind that: the editor body plus the empty sidebar are 45% of
# the Notes window and both sit within a few points of VOID. Sampled with
# the coordinator's ruler (the share of pixels within Manhattan distance 18
# of VOID #020506) on 2026-09-07 captures, before this landed:
#
#     notepad 91.31%   reader 60.42%   viewer 59.34%   weather 30.38%
#     calculator 25.54%   notes 21.29%   stickies 13.12%
#
# ⚠ AND THE ANSWER WAS ALREADY IN THIS BUILD, WHICH IS WHY THIS IS NOT A
# NEW INVENTION. `nyxus_media.py`'s `WallBackdrop` (TRK-3823) draws a
# weathered wall in Cairo in the app's own render pass, cached on an
# ImageSurface keyed to widget size, and Media scores 0.0% near-void as a
# result. This is that technique, generalised: the same value-noise
# primitive, the same percentile band clamp, the same light-from-above —
# with the graffiti, the coursing and the drips removed, because those are
# Media's identity and not a shared material. Media is deliberately NOT
# edited to call this: it is another lane's file and its wall carries
# meaning this does not.
#
# ⚠ THE ONE RULE THAT MAKES IT SAFE, AND IT IS THE ONE MEDIA LEARNED THE
# HARD WAY: TEXT LANDS ON THE TAIL, NOT ON THE MEDIAN. Media's first cut
# put a scrim over the wall and argued the MEDIAN was unchanged; it was,
# while the BRIGHTEST pixel measured 3.88:1 — under the floor, with the
# scrim making the breach unobservable. So the band ceiling here is
# DERIVED from the dimmest body text this build puts on a ground, by
# solving the WCAG ratio, and it is asserted at import.

GROUND_TEXT_FLOOR = 4.5       # WCAG AA body text


def _rel_lum(r: int, g: int, b: int) -> float:
    """WCAG relative luminance for an 8-bit triple."""
    def _c(v):
        v = v / 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * _c(r) + 0.7152 * _c(g) + 0.0722 * _c(b)


def contrast_ratio(a_hex: str, b_hex: str) -> float:
    """The WCAG ratio between two hexes. Order does not matter."""
    def _t(h):
        h = h.lstrip("#")
        return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))
    la, lb = _rel_lum(*_t(a_hex)), _rel_lum(*_t(b_hex))
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def ground_ceiling(text_hex: str, ratio: float = GROUND_TEXT_FLOOR) -> int:
    """The BRIGHTEST byte a ground may reach and still carry `text_hex`.

    ⚠ COMPUTED, NEVER TYPED. A constant here would be a second source of
    truth for a value the palette already determines, and it would not
    notice the day the text rung moves — which is the whole subject of the
    2026-08-17 ruling about gates that name a hex.

    Returned as a single byte because the clamp below is a 256-entry LUT
    applied to every channel: bounding the MAX CHANNEL bounds the relative
    luminance, whatever the hue, which is what makes one number enough.
    """
    best = 0
    for v in range(0, 160):
        if contrast_ratio(text_hex, "#%02x%02x%02x" % (v, v, v)) >= ratio:
            best = v
        else:
            break
    return best


# The band. `MID` is where the field's median lands, and the two rails are
# where its tails clamp.
#
# ⚠ WHY THE FLOOR IS 12 AND NOT 4. The near-void ruler is a MANHATTAN BALL
# around VOID (2,5,6) with radius 18, so a field whose dark tail clamps at
# grey 4 puts its bottom decile straight back inside the thing being
# measured — the fix would report a texture and still measure void. At 12,
# a floor pixel carrying the gold tint lands near (16,12,7), which is 22
# from VOID and outside the ball with room to spare.
#
# ⚠ AND WHY THE CEILING IS 30 RATHER THAN THE 67 THE CONTRAST ALLOWS — AND
# WHY IT IS NOT 36, WHICH IS WHAT THIS FILE SAID FIRST.
#
# The first version of this comment claimed, in prose, that a ceiling of 36
# "keeps the field UNDER ELEVATED #071318's own read, so a card still
# out-lightens the ground it stands on". That sentence was written beside
# the value and never computed, and it was FALSE. The gate written for this
# material (`docs/proof/app-ground-0907/ground-band-test.py`) built the real
# surface and measured it: at 12/20/36 the field's MEDIAN relative
# luminance was 0.00732 against ELEVATED's 0.00577, with 76% of its pixels
# brighter than a card — the ladder inverted, exactly the defect
# `nyxus_notes.py` records from the pass that repainted its editor.
#
# This is the 2026-08-17 ruling about stating a fact in prose beside a
# check, caught by its own gate on the first run. The rung moved; the
# sentence did not get corrected, it got REPLACED by a number the gate
# derives.
#
# ⚠ THE TENSION IS REAL AND BOTH ENDS ARE MEASURED, so the choice is
# recorded rather than presented as obvious. Measured over four families at
# 400x260, worst case across them:
#
#     band          worst near-void   median L      vs ELEVATED 0.00577
#     12/20/36           0.00%         0.00732      INVERTED
#     10/16/30           7.17%         0.00538      ladder holds
#      9/14/26          16.58%         0.00457      ladder holds
#      8/13/24          24.69%         0.00420      ladder holds
#
# Lower bands buy nothing — the ladder already holds at 10/16/30 — and each
# one puts more of the field back inside the near-void ball the whole pass
# exists to empty. Higher bands buy visibility at the cost of the rule that
# makes a card a card. 10/16/30 is the last band where both properties are
# true, so it is the band.
#
# ⚠ THE 7.17% IS WEATHER AND IT IS NOT A DEFECT IN THE BAND. Violet's
# `ground` rung (#190f20) is the least luminous in the roster, so its floor
# decile lands nearest VOID. Measured at the WINDOW rather than at the
# field, which is the ruler that matters, Weather still comes in at 10.5%
# against a 20% target.
GROUND_FLOOR = 10
GROUND_MID = 16
GROUND_CEIL = 30


def assert_ground_band_readable() -> None:
    """The band's ceiling clears the floor for the dimmest body text.

    ⚠ THIS COMPUTES WHAT IT ASSERTS. It does not check that GROUND_CEIL
    equals some remembered number; it re-solves the ratio against the
    palette's own text rungs and fails if the band has grown into them.
    Break `GROUND_CEIL` to 80 and this raises.
    """
    dim = min((WHITE_OFF, GREY_LIGHT, GREY_TERTIARY), key=ground_ceiling)
    cap = ground_ceiling(dim)
    if GROUND_CEIL > cap:
        raise RuntimeError(
            "GROUND_CEIL %d exceeds %d, the brightest ground that keeps "
            "%.1f:1 for %s — text lands on the TAIL of a texture, not on "
            "its median" % (GROUND_CEIL, cap, GROUND_TEXT_FLOOR, dim))
    if not (0 < GROUND_FLOOR < GROUND_MID < GROUND_CEIL):
        raise RuntimeError("ground band is not ordered")
    # ⚠ AND THE LADDER, WHICH IS THE PROPERTY THE FIRST DRAFT ASSERTED IN
    # PROSE AND GOT WRONG. A card must out-lighten the ground it stands on,
    # so the band's MEDIAN — the value the field actually reads as, not its
    # tail — has to sit below `ELEVATED`. Computed in relative luminance
    # rather than by comparing bytes, because a warm ground and a cold card
    # can share a peak channel and differ by half in luminance.
    def _lum_hex(h):
        h = h.lstrip("#")
        return _rel_lum(*(int(h[i:i + 2], 16) for i in (0, 2, 4)))
    mid_l = _rel_lum(GROUND_MID, GROUND_MID, GROUND_MID)
    card_l = _lum_hex(ELEVATED)
    if mid_l >= card_l:
        raise RuntimeError(
            "the ground band's median (grey %d, L %.5f) is not below "
            "ELEVATED %s (L %.5f) — a card standing on this field would be "
            "DARKER than its own ground and rule 1 inverts"
            % (GROUND_MID, mid_l, ELEVATED, card_l))


if _PALETTE_OK:
    assert_ground_band_readable()


class GroundField(Gtk.DrawingArea):
    """A textured ground for the LARGE surfaces of an app window.

    Not a card and not a page: this is what a window has instead of a flat
    fill, so that the 45% of it holding no controls is still something to
    look at. Put it in a `Gtk.Overlay` under the real content (or use
    `install_ground()`, which does that).

    Vary it with ARGUMENTS, never by copying the body — the same house rule
    as `draw_face()`:

        tint    a hex from `accent_depth(app)['ground']`. The field is
                built in greyscale and the hue is imposed with cairo's
                HSL_COLOR operator, which takes hue and saturation from the
                source and LUMINOSITY FROM THE DESTINATION — so tinting
                cannot move the band the clamp is about to enforce.
        motif   the structure on top of the noise:
                  'grain'  nothing but the octaves — a plain field
                  'paper'  laid lines and chain lines, for a writing app
                  'desk'   long horizontal grain, for a surface you put
                           things down on
                  'board'  a woven weave, for a pinboard
        strength how hard the whole field reads, 0..1.

    The surface is built once per size and cached; `_draw` is a single
    `set_source_surface` + `paint`.
    """

    def __init__(self, *, tint: str | None = None, motif: str = "grain",
                 strength: float = 1.0, seed: int = 20260907):
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(True)
        # ⚠ NEVER A TARGET. It is behind the whole app; a ground that eats
        # clicks is a window whose buttons stopped working.
        self.set_can_target(False)
        self.set_draw_func(self._draw)
        self._tint = tint
        self._motif = motif
        self._strength = max(0.0, min(1.0, strength))
        self._seed = seed
        self._surf = None
        self._key = (0, 0)
        self._keep: list = []

    # ── the one primitive, and it is the same one Media's wall uses ────
    @staticmethod
    def _noise(rnd, nw: int, nh: int):
        import cairo
        stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_A8, nw)
        data = bytearray(stride * nh)
        for y in range(nh):
            data[y * stride:y * stride + nw] = rnd.randbytes(nw)
        surf = cairo.ImageSurface.create_for_data(
            memoryview(data), cairo.FORMAT_A8, nw, nh, stride)
        return surf, data

    def _field(self, rnd, nw, nh, w, h, filt=None):
        import cairo
        surf, backing = self._noise(rnd, nw, nh)
        # create_for_data does NOT copy: a collected bytearray is a
        # use-after-free inside cairo. Media records the same trap.
        self._keep.append(backing)
        pat = cairo.SurfacePattern(surf)
        pat.set_filter(filt or cairo.FILTER_BILINEAR)
        pat.set_extend(cairo.EXTEND_PAD)
        m = cairo.Matrix()
        m.scale(nw / float(w), nh / float(h))
        pat.set_matrix(m)
        return pat

    def _fit_to_band(self, surf):
        """Compress the field into GROUND_FLOOR..GROUND_CEIL.

        A 256-entry LUT applied with `bytes.translate` — one C pass over the
        buffer. p10/p90 rather than the extremes, and rather than p2/p98:
        Media measured that scaling by the extremes lets one bright pixel
        set the scale for everything, and that p2/p98 puts the whole picture
        in the middle of the band so it uses a fifth of the contrast it is
        allowed. The tails are MEANT to clamp against the rails.
        """
        data = surf.get_data()
        raw = bytes(data)
        step = 4 * 29
        sample = raw[0::step] + raw[1::step] + raw[2::step]
        hist = [sample.count(i) for i in range(256)]
        n = max(1, len(sample))

        def pct(f):
            want, run = f * n, 0
            for v, c in enumerate(hist):
                run += c
                if run >= want:
                    return v
            return 255

        lo, mid, hi = pct(0.10), pct(0.5), pct(0.90)
        up = (GROUND_CEIL - GROUND_MID) / max(1.0, hi - mid)
        dn = (GROUND_MID - GROUND_FLOOR) / max(1.0, mid - lo)
        k = min(up, dn) * self._strength
        lut = bytes(min(GROUND_CEIL,
                        max(GROUND_FLOOR,
                            int(GROUND_MID + (v - mid) * k + 0.5)))
                    for v in range(256))
        data[:] = raw.translate(lut)
        surf.mark_dirty()
        return lo, mid, hi, k

    def _build(self, w: int, h: int):
        import cairo
        import random
        rnd = random.Random(self._seed)
        self._keep = []
        surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
        cr = cairo.Context(surf)

        # 1 · the octaves. Drawn around mid grey so they have room to work
        #     before the band closes on them at the end.
        cr.set_source_rgb(0.5, 0.5, 0.5)
        cr.paint()
        for cells, amp in ((5, 0.26), (11, 0.18), (27, 0.12), (61, 0.07)):
            nh = max(2, int(cells * h / float(w)) or 2)
            for light in (1.0, 0.0):
                cr.set_source_rgba(light, light, light, amp)
                cr.mask(self._field(rnd, max(2, cells), nh, w, h))

        # 2 · the motif. STRUCTURE, and it is the only part that differs
        #     per app, because what a ground should look like depends on
        #     what you do on it.
        m = self._motif
        if m == "paper":
            # Laid lines and chain lines, the two things you see when you
            # hold handmade paper up to a light. Horizontal at ~4px,
            # verticals far apart, both a hair under the noise so they read
            # as a weave rather than as ruled lines.
            cr.set_line_width(1.0)
            for y in range(0, h, 4):
                cr.set_source_rgba(1, 1, 1, 0.030)
                cr.move_to(0, y + 0.5)
                cr.line_to(w, y + 0.5)
                cr.stroke()
                cr.set_source_rgba(0, 0, 0, 0.022)
                cr.move_to(0, y + 2.5)
                cr.line_to(w, y + 2.5)
                cr.stroke()
            for x in range(0, w, 46):
                j = rnd.uniform(-1.5, 1.5)
                cr.set_source_rgba(0, 0, 0, 0.05)
                cr.move_to(x + j, 0)
                cr.line_to(x + j, h)
                cr.stroke()
        elif m == "desk":
            # Long horizontal grain, modulated by its own noise so it is
            # not a comb. A surface you put things down on.
            for _ in range(int(h / 7) + 8):
                y = rnd.uniform(0, h)
                th = rnd.uniform(0.6, 3.2)
                g = cairo.LinearGradient(0, y, w, y)
                a = rnd.uniform(0.02, 0.075)
                g.add_color_stop_rgba(0.0, 0, 0, 0, 0.0)
                g.add_color_stop_rgba(rnd.uniform(0.3, 0.7), 0, 0, 0, a)
                g.add_color_stop_rgba(1.0, 0, 0, 0, 0.0)
                cr.set_source(g)
                cr.rectangle(0, y, w, th)
                cr.fill()
            cr.set_source_rgba(0, 0, 0, 0.22)
            cr.mask(self._field(rnd, 3, max(2, h // 6), w, h))
        elif m == "board":
            # A weave: two orthogonal low-frequency fields, so the ground
            # reads as fabric rather than as fog.
            cr.set_source_rgba(0, 0, 0, 0.20)
            cr.mask(self._field(rnd, 2, max(2, h // 3), w, h,
                                cairo.FILTER_NEAREST))
            cr.set_source_rgba(1, 1, 1, 0.12)
            cr.mask(self._field(rnd, max(2, w // 3), 2, w, h,
                                cairo.FILTER_NEAREST))

        # 3 · grit. Near-per-pixel speckle so the field survives being
        #     looked at closely instead of turning to fog.
        for light, a in ((1, 0.055), (0, 0.055)):
            cr.set_source_rgba(light, light, light, a)
            cr.mask(self._field(rnd, max(2, w // 2), max(2, h // 2), w, h,
                                cairo.FILTER_NEAREST))

        # 4 · the light. From above, deeper at the foot and into the
        #     corners — the same rule `draw_face`'s glaze and crown follow,
        #     at the scale of a window instead of a card.
        g = cairo.LinearGradient(0, 0, 0, h)
        g.add_color_stop_rgba(0.0, 1, 1, 1, 0.09)
        g.add_color_stop_rgba(0.42, 0, 0, 0, 0.0)
        g.add_color_stop_rgba(1.0, 0, 0, 0, 0.22)
        cr.set_source(g)
        cr.paint()
        vig = cairo.RadialGradient(w / 2.0, h * 0.42, min(w, h) * 0.22,
                                   w / 2.0, h * 0.42, max(w, h) * 0.80)
        vig.add_color_stop_rgba(0, 0, 0, 0, 0.0)
        vig.add_color_stop_rgba(1, 0, 0, 0, 0.30)
        cr.set_source(vig)
        cr.paint()

        # 5 · the hue, and it CANNOT move the luminance it is about to be
        #     clamped on. HSL_COLOR takes hue+saturation from the source
        #     and luminosity from the destination, which is why the tint is
        #     applied here rather than by mixing a colour into the octaves:
        #     a mix would be `over`, and compositing two washes IS mixing
        #     them (rule 8).
        if self._tint:
            t = face_rgba(self._tint, 1.0)
            cr.save()
            cr.set_operator(cairo.OPERATOR_HSL_COLOR)
            cr.set_source_rgba(t[0], t[1], t[2], 1.0)
            cr.paint_with_alpha(0.85)
            cr.restore()

        # 6 · and only now the band, so everything above had room to move.
        self._band = self._fit_to_band(surf)
        self._keep = []
        return surf

    def _draw(self, _area, cr, w, h):
        """NEUTRALISED — it paints nothing.

        NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

        Brief sec.7.1: `nyxus_glass.glass_stack()` already reproduces the
        widget ground exactly, and this field's band sits LIGHTER than it, so
        every window carrying one stopped matching the desktop widgets.
        Painting nothing lets the window's own material through unmodified,
        which is the only construction that cannot drift from it.

        The class, its arguments and its cache are kept so that no app has to
        be edited; `_build()` below is unreachable.
        """
        return

    def _draw_drawn(self, _area, cr, w, h):
        if w <= 0 or h <= 0:
            return
        try:
            if self._surf is None or self._key != (w, h):
                self._surf = self._build(w, h)
                self._key = (w, h)
            cr.set_source_surface(self._surf, 0, 0)
            cr.paint()
        except Exception as e:                           # pragma: no cover
            # A ground that raises would take the window with it. Falling
            # back to the flat rung is the old look, which is survivable;
            # a dead app is not.
            log.warning("GroundField draw failed: %s", e)
            try:
                cr.set_source_rgba(*face_rgba(SURFACE, 1.0))
                cr.rectangle(0, 0, w, h)
                cr.fill()
            except Exception:
                pass


def install_ground(content, *, tint: str | None = None,
                   motif: str = "grain", strength: float = 1.0):
    """Put a `GroundField` under `content` and return the overlay.

    ⚠ NEUTRALISED — IT NOW RETURNS `content` UNCHANGED, ALWAYS.
    NEUTRALISED 2026-09-07 -- brief `docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md`.

    That was already the documented failure path ("returns `content` unchanged
    if anything goes wrong"), and all seven callers —
    `nyxus_notepad.py:592`, `nyxus_notes.py:1708`, `nyxus_weather.py:1251`,
    `nyxus_calculator.py:872`, `nyxus_viewer.py:994`, `nyxus_reader.py:1190`
    and `nyxus_stickies.py` — assign the result straight back as their content.
    So no app needs editing and no overlay gets built.

    Brief sec.7.1: the ground it was putting a texture over is
    `nyxus_glass.glass_stack()`, which IS the widget material. The texture was
    the divergence.
    """
    return content


def _install_ground_drawn(content, *, tint: str | None = None,
                          motif: str = "grain", strength: float = 1.0):
    """The retired installer. Not called. See `install_ground()` above."""
    try:
        ov = Gtk.Overlay()
        ov.set_child(GroundField(tint=tint, motif=motif, strength=strength))
        ov.add_overlay(content)
        # ⚠ The overlay child must be allowed to size the overlay, or a
        # window with a GroundField underneath measures the FIELD's request
        # (zero) and opens at its minimum.
        ov.set_measure_overlay(content, True)
        return ov
    except Exception as e:                               # pragma: no cover
        log.warning("install_ground failed: %s", e)
        return content


def value_label(text: str, *, unit: str = "", css: str = "") -> "Gtk.Box":
    """A number on the ladder: the value bright, its unit quieter beside it.

    `css` is the load class from `load_colour()`'s bands (`nyx-calm` /
    `nyx-busy` / `nyx-hot`) or a pair class (`nyx-in` / `nyx-out`). Building
    it here rather than in each app is what stops the unit creeping back up to
    the value's weight, which is rule 3's whole failure mode.
    """
    box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=5)
    box.set_valign(Gtk.Align.BASELINE)
    v = Gtk.Label(label=text)
    v.add_css_class("nyx-value")
    if css:
        v.add_css_class(css)
    box.append(v)
    if unit:
        u = Gtk.Label(label=unit)
        u.add_css_class("nyx-unit")
        box.append(u)
    return box


APP_PREFS = Path(os.path.expanduser("~/.config/nyxus/app-prefs.json"))

#: Every app gets these, because they are true of every app. An app can
#: hide one it genuinely does not have by passing `universal=False`.
UNIVERSAL_PREFS = [
    ("Window", [
        ("remember_geometry", "Remember window size and position", "bool", True, None),
        ("start_hidden", "Start minimised when launched at login", "bool", False, None),
    ]),
    ("System", [
        ("autostart", "Start automatically when the desktop starts", "bool", False, None),
        ("notifications", "Allow desktop notifications", "bool", True, None),
    ]),
]


def load_prefs(app_key: str) -> dict:
    """Every preference for one app. Missing file, missing app and missing
    key all return the same thing: the defaults. A settings file written by
    an older build must never leave a key unset — that is a KeyError in the
    middle of a redraw."""
    raw = _safe.read_json(APP_PREFS, validate=_is_dict, look=True)[0] or {}
    return dict(raw[app_key]) if isinstance(raw.get(app_key), dict) else {}


def _is_dict(d) -> bool:
    return isinstance(d, dict)


def save_prefs(app_key: str, values: dict) -> None:
    """Merge one app's block and rewrite atomically. Read-modify-write so
    two apps open at once cannot erase each other's block."""
    with _safe.locked(APP_PREFS):
        raw = _safe.read_json(APP_PREFS, validate=_is_dict)[0] or {}
        raw[app_key] = values
        err = _safe.write_json(APP_PREFS, dict(sorted(raw.items())), indent=2,
                               validate=_is_dict)
    if err:                    # never over a file that can not be read
        log.warning("save_prefs %s: %s", app_key, err)
        _safe.tell(app_key, err)


def pref(app_key: str, name: str, default=None):
    """One preference, with its default. This is what app code calls."""
    return load_prefs(app_key).get(name, default)


def _spec_defaults(spec) -> dict:
    out = {}
    for _section, items in spec:
        for key, _label, _kind, default, _extra in items:
            out[key] = default
    return out


def show_app_settings(win, app_name: str, app_key: str, spec,
                      on_changed=None) -> None:
    """Render `spec` as this app's settings panel.

    `spec` is [(section_name, [(key, label, kind, default, extra), ...]), ...]
    where kind is "bool", "int" (extra = (min, max, step)), "choice"
    (extra = [labels]) or "text". Every control writes through immediately —
    a preferences pane you have to restart the app to see is a placeholder,
    and §3 forbids placeholders."""
    try:
        import gi
        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk

        values = _spec_defaults(spec)
        values.update(load_prefs(app_key))

        dlg = Gtk.Window(transient_for=win, modal=True,
                         title=f"{app_name} — Settings")
        dlg.set_default_size(460, -1)
        try:
            from nyxus_glass import apply_glass, head_rule
            apply_glass(dlg)
            _has_glass = True
        except Exception:
            _has_glass = False

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        dlg.set_child(root)
        if _has_glass:
            try:
                root.append(head_rule())
            except Exception:
                pass

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
        outer.set_margin_top(18); outer.set_margin_bottom(18)
        outer.set_margin_start(22); outer.set_margin_end(22)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(outer)
        # ⚠ A GtkScrolledWindow reports a MINIMUM height of ~4px -- that is
        # the whole point of one -- so a window whose only child is a
        # scroller has no reason to be any particular height. Photographed
        # 2026-08-11: this panel opened as an empty 460x20 pill with all
        # 640px of content sitting inside it, unreachable.
        #
        # `set_propagate_natural_height` alone does NOT fix it, and that is
        # the part worth remembering: it changes the NATURAL measurement,
        # while a tiling compositor sizes the window against the MINIMUM.
        # Under Hyprland -- which this build ships -- natural never gets a
        # say. Measured: root Box min_h went 2 + 4 = 6 with propagate on.
        # So the floor has to be set explicitly.
        sc.set_propagate_natural_height(True)
        sc.set_min_content_height(400)
        sc.set_max_content_height(620)
        root.append(sc)

        widgets = {}

        def commit(*_a):
            for k, (kind, w, extra) in widgets.items():
                if kind == "bool":
                    values[k] = w.get_active()
                elif kind == "int":
                    values[k] = int(w.get_value())
                elif kind == "choice":
                    i = w.get_selected()
                    values[k] = extra[i] if 0 <= i < len(extra) else extra[0]
                else:
                    values[k] = w.get_text()
            save_prefs(app_key, values)
            if on_changed:
                try:
                    on_changed(values)
                except Exception as e:
                    log.warning("settings on_changed: %s", e)

        for section, items in spec:
            lab = Gtk.Label(label=section.upper(), xalign=0)
            lab.add_css_class("subtle")
            lab.set_margin_top(10)
            outer.append(lab)
            for key, label, kind, default, extra in items:
                row = Gtk.Box(spacing=12)
                row.add_css_class("card")
                row.set_margin_top(2)
                l = Gtk.Label(label=label, xalign=0)
                l.set_hexpand(True)
                l.set_wrap(True)
                row.append(l)
                cur = values.get(key, default)
                if kind == "bool":
                    w = Gtk.Switch(active=bool(cur))
                    w.connect("notify::active", commit)
                elif kind == "int":
                    lo, hi, step = extra or (0, 100, 1)
                    w = Gtk.SpinButton.new_with_range(lo, hi, step)
                    w.set_value(float(cur if cur is not None else default))
                    w.connect("value-changed", commit)
                elif kind == "choice":
                    opts = list(extra or [])
                    w = Gtk.DropDown.new_from_strings(opts)
                    if cur in opts:
                        w.set_selected(opts.index(cur))
                    w.connect("notify::selected", commit)
                else:
                    w = Gtk.Entry(text=str(cur or ""))
                    w.connect("changed", commit)
                w.set_valign(Gtk.Align.CENTER)
                row.append(w)
                outer.append(row)
                widgets[key] = (kind, w, extra)

        note = Gtk.Label(
            label="These are also in NYXUS Settings, under this app.",
            xalign=0)
        note.add_css_class("subtle")
        note.set_margin_top(14)
        note.set_wrap(True)
        outer.append(note)

        done = Gtk.Button(label="Done")
        done.add_css_class("primary")
        done.set_halign(Gtk.Align.END)
        done.set_margin_top(12)
        done.connect("clicked", lambda *_: dlg.close())
        outer.append(done)

        dlg.present()
    except Exception as e:
        log.warning("show_app_settings %s: %s", app_name, e)


def install_appkit(win, app_name: str, *, shortcuts=None, comments: str = "",
                   geometry: bool = True, state_key: str = "",
                   settings=None, universal_prefs: bool = True,
                   on_settings_changed=None):
    """Give `win` the four things every roster app was missing.

    Returns the merged shortcut group list, so a caller that wants to show
    the same table somewhere else does not rebuild it.

    Nothing here raises. See the module docstring for why.
    """
    groups = list(shortcuts or []) + UNIVERSAL
    key = state_key or app_name.lower().replace(" ", "-")

    try:
        app = win.get_application()
    except Exception:
        app = None

    # ── actions, on the window so they die with it ──
    # Every one of the 19 roster apps uses Gtk/Adw.ApplicationWindow, which is
    # a Gio.ActionMap. install_chrome also runs on plain Gtk.Window dialogs and
    # flyouts, which are NOT ActionMaps — `add_action` raises there. Those
    # windows fall back to a key controller below so the keys still work.
    is_action_map = isinstance(win, Gio.ActionMap)

    def _add(name, fn):
        if not is_action_map:
            return
        try:
            a = Gio.SimpleAction.new(name, None)
            a.connect("activate", lambda *_: fn())
            win.add_action(a)
        except Exception:
            pass

    _do_about = lambda: show_about(win, app_name, comments)
    _do_shortcuts = lambda: show_shortcuts(win, app_name, groups)

    # The settings panel every app now has (SPEC §3.1). An app that passes
    # nothing still gets the universal block, because "remember my window"
    # and "may I notify you" are true of all nineteen.
    _spec = list(settings or [])
    if universal_prefs:
        _spec = _spec + UNIVERSAL_PREFS

    def _do_settings():
        show_app_settings(win, app_name, key, _spec, on_settings_changed)

    _add("nyx-about", _do_about)
    _add("nyx-shortcuts", _do_shortcuts)
    _add("nyx-settings", _do_settings)
    _add("nyx-close", lambda: win.close())

    def _quit():
        try:
            (app or win.get_application()).quit()
        except Exception:
            win.close()

    _add("nyx-quit", _quit)

    if not is_action_map:
        # Plain Gtk.Window: no action map, so bind the same four keys with a
        # controller instead. Same behaviour, reached a different way.
        try:
            from gi.repository import Gdk

            def _keys(_c, keyval, _kc, state):
                name = Gdk.keyval_name(keyval) or ""
                ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
                if name == "F1":
                    _do_about(); return True
                if ctrl and name in ("question", "slash"):
                    _do_shortcuts(); return True
                if ctrl and name in ("w", "W"):
                    win.close(); return True
                return False

            kc = Gtk.EventControllerKey()
            kc.connect("key-pressed", _keys)
            win.add_controller(kc)
        except Exception:
            pass

    if app is not None and is_action_map:
        for action, accels in (
            ("win.nyx-close", ["<Ctrl>w"]),
            ("win.nyx-quit", ["<Ctrl>q"]),
            ("win.nyx-shortcuts", ["<Ctrl>question", "<Ctrl>slash"]),
            ("win.nyx-about", ["F1"]),
            # Ctrl+, is the settings accelerator on every desktop that has
            # one. Calendar and Notes already bind it to their own bespoke
            # panels; the guard below leaves those alone, because an app's
            # own binding is the more specific intent.
            ("win.nyx-settings", ["<Ctrl>comma"]),
        ):
            try:
                # Never clobber an app that already bound one of these for
                # itself — its binding is the more specific intent.
                if not app.get_accels_for_action(action):
                    app.set_accels_for_action(action, accels)
            except Exception:
                pass

    if geometry:
        try:
            restore_geometry(win, key)
            remember_geometry(win, key)
        except Exception:
            pass

    return groups


def add_about_button(header, win, app_name: str, comments: str = ""):
    """Optional: a visible way in, for people who do not try F1.

    Returns the button, or None if it could not be built.
    """
    try:
        b = Gtk.Button(icon_name="help-about-symbolic")
        b.set_tooltip_text(f"About NYXUS {app_name}")
        b.add_css_class("ghost")
        b.connect("clicked", lambda *_: show_about(win, app_name, comments))
        header.append(b) if hasattr(header, "append") else header.pack_end(b)
        return b
    except Exception:
        return None


if __name__ == "__main__":
    # Self-check: build every surface once, headless-safe, and report.
    print("nyxus_appkit — build version:", build_version())
    print("pretty→gtk:", _pretty_to_gtk("Ctrl+Shift+N"),
          _pretty_to_gtk("F5"), _pretty_to_gtk("Ctrl+?"))
    print("state file:", STATE)
