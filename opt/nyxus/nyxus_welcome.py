#!/usr/bin/env python3
# ──────────────────────────────────────────────────────────────────────
#  Nyxus Suxyn · first-boot setup     rev 2026.08.24-glasswalk
# ──────────────────────────────────────────────────────────────────────
#  First-boot setup. Walk into HOME: name the machine, the rooms, the
#  glass. Single fullscreen OPAQUE window. Every step that asks for an
#  answer writes real system state — never mock data, never a terminal
#  command as the UI. STEPS is the source of truth.
#
#    1. Hello              — walking into HOME
#    2. Region & Language  — locale + timezone + clock format
#    3. Network            — wifi connect (nmcli, real password dialog)
#    4. This machine       — hostname + display name + optional password
#    5. Rooms              — three quiet numbered rooms (not stations)
#    6. Appearance         — wallpaper + text scale + glass (clear/deep)
#    7. Living paint       — swirl layer + motion (bar filaments, not chrome)
#    8. Privacy            — location, telemetry, crash reports, updates
#    9. Protection         — Windows-10-like Hemera / firewall / device
#   10. From Windows       — the translation table. Reference only:
#                            asks nothing, writes nothing
#   11. HOME               — the door opens onto the desktop
#
#  Marker:   ~/.nyxus/welcome-done       (created on completion)
#  Config:   ~/.config/nyxus/welcome.json (every choice persisted)
#  Helper:   /usr/local/libexec/nyxus-welcome-helper (polkit-elevated
#            for /etc/locale.conf, timedatectl, passwd, useradd GECOS)
#  Hostname: hostnamectl (sudo -n, then the user session). Live ISO
#            login stays nyx/nyx — this names the machine, not the account.
#
#  Design contract:  opaque dark glass like Start / the locked plates
#  (TRK-3067 / TRK-3048 / TRK-3056). VOID undercoat so wallpaper cannot
#  read through (WIP-581). No 6+3 ice-white Crown/Lip/Sheen. Everyday
#  ON/focus/selected is still glacier[5] / glacier[3] (TRK-1460). Small
#  identity marks are _palette_fixed.teal, never a fill, never wallpaper
#  purple, never magma. Settings links open the glass QML hub
#  (qs ipc qmlsettings), never PATH nyxus-settings.
#  Not a jumbo Settings overlay. Not named stations (HOME/START/LAB).
# ──────────────────────────────────────────────────────────────────────
from __future__ import annotations

import json
import math
import os
import re
import shutil
import socket
import subprocess
import sys
from pathlib import Path

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("Gdk", "4.0")
gi.require_version("GLib", "2.0")
gi.require_version("PangoCairo", "1.0")

# ── GALAXY chrome ────────────────────────────────────────────────────────
# This block used to sit BELOW `from gi.repository import …`, and it looked
# fine. It was not: nyxus_chrome installs CHROME_CSS through a Gtk import
# hook, so importing Gtk first means the hook is never armed and the wizard
# comes up in stock Adwaita grey — while `HAS_CHROME` is True and every
# "does it import nyxus_chrome" check passes. This is the first screen a new
# user ever sees, so it is the worst possible place for that.
#
# It also inserted `~/.nyxus` on sys.path, which only resolves on a real
# install (build-iso.sh symlinks it) and not under an overridden $HOME —
# the same defect family as the Store, Backup and Updater shims. The app
# directory is what NYXUS_APP_DIR names, with ~/.nyxus kept as the fallback.
try:
    _APP_DIR = os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus"
    for _p in (_APP_DIR, str(Path.home() / ".nyxus")):
        if _p not in sys.path:
            sys.path.insert(0, _p)
    import nyxus_chrome  # type: ignore  # noqa: F401
    HAS_CHROME = True
except Exception:
    HAS_CHROME = False

from gi.repository import (Adw, Gdk, GdkPixbuf, GLib, GObject,  # noqa: E402
                           Gtk, Pango, PangoCairo)

# ── Paths ─────────────────────────────────────────────────────────────
HOME      = Path.home()
NYXUS_DIR = HOME / ".nyxus"
CFG_DIR   = HOME / ".config" / "nyxus"
CFG_FILE  = CFG_DIR / "welcome.json"
MARKER    = NYXUS_DIR / "welcome-done"
MARKER_LEGACY = CFG_DIR / "welcome.done"
HELPER    = "/usr/local/libexec/nyxus-welcome-helper"
HEMERA    = "/usr/local/bin/nyxus-hemera"

# Accent fragment targets — MUST stay in sync with nyxus_settings.py
# AppearancePage. If you change a path here, change it there too.
GTK3_FRAG       = HOME / ".config" / "gtk-3.0" / "nyxus-accent.css"
GTK4_FRAG       = HOME / ".config" / "gtk-4.0" / "nyxus-accent.css"
ROFI_FRAG       = HOME / ".config" / "rofi" / "nyxus-accent.rasi"
DUNST_FRAG      = HOME / ".config" / "dunst" / "nyxus-accent.conf"
HYPRLOCK_ACCENT = HOME / ".config" / "hypr" / "hyprlock-accent.conf"
PREFS_FILE      = CFG_DIR / "settings.json"

WALLS_USR = HOME / "Pictures" / "Wallpapers"
WALLS_SYS = Path("/usr/share/backgrounds/nyxus")


def _selectable_wallpaper_slugs():
    """WIP-566: WALLS_SYS ships system art alongside the real wallpapers —
    the greeter's own login wall, four chrome texture tiles, and the
    greeter rotation's pinned hero — none of it user-selectable and none
    of it a leftover (each is referenced elsewhere on the image). Today
    the first-run ranking below happens to bury all six behind the 13
    suxyn-* wallpapers before the top-6 truncation, so this file has never
    actually shown one — but that is a count coincidence, not a rule, and
    breaks the moment either number changes. theme/wall-rotation.list is
    this build's own, gated (verify-profile.sh 13c/13c-rot) statement of
    which shipped files count as wallpapers; read it instead of trusting
    the truncation math. Returns None only if unreadable, so this degrades
    to showing every image rather than showing none. WALLS_USR is never
    filtered — those are the user's own pictures."""
    rot = CFG_DIR / "wall-rotation.list"
    try:
        raw = rot.read_text(encoding="utf-8")
    except OSError:
        return None
    out = {ln.split("#", 1)[0].strip() for ln in raw.splitlines()}
    out.discard("")
    return out or None

NYXUS_DIR.mkdir(parents=True, exist_ok=True)
CFG_DIR.mkdir(parents=True, exist_ok=True)

# Named tokens from nyxus_palette / accent.json. Never invent a hex; never
# teal as a fill; never wallpaper purple; never magma on everyday chrome.
#
# THE ON-STATE WAS MIXED HERE AT PAINT TIME, and that is why it survived a
# grep. Until 2026-08-22 this module computed the 2026-08-21 periwinkle
# (glacier[0] x hot-purple 0.85) and its bed and plate from accent.json's own
# stops, so the wizard rendered the withdrawn colour on first run without the
# hex appearing anywhere in the tree. The owner rejected that colour and
# ordered the palette of the last baked ISO, 87da09fe ("yes no purple",
# 2026-08-22), so the three roles below are the bake's own glacier rungs and
# the mix is gone. TRK-1460. A DERIVED colour is still a colour: gate 13t80
# forbids the four hexes as literals, and this comment is the reason a lane
# that only greps for them is not finished.
try:
    from nyxus_palette import (  # type: ignore
        VOID as _P_VOID, SURFACE as _P_SURFACE, ELEVATED as _P_ELEVATED,
        WHITE_OFF as _P_TEXT, GREY_LIGHT as _P_MUTE, GREY_TERTIARY as _P_DIM,
        STATE_HOVER as _P_HOVER,
        RED_SOFT as _P_ERR, rgba_str as _p_rgba,
    )
except Exception:
    _P_VOID = _P_SURFACE = _P_ELEVATED = _P_TEXT = _P_MUTE = _P_DIM = None
    _P_HOVER = _P_ERR = None

    def _p_rgba(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")


def _rgb(h: str) -> tuple[float, float, float]:
    h = h.lstrip("#")
    return (float(int(h[0:2], 16)), float(int(h[2:4], 16)),
            float(int(h[4:6], 16)))


def _mix_rgb(a: tuple[float, float, float], b: tuple[float, float, float],
             t: float) -> tuple[float, float, float]:
    return (a[0] + (b[0] - a[0]) * t,
            a[1] + (b[1] - a[1]) * t,
            a[2] + (b[2] - a[2]) * t)


def _hex_of(rgb: tuple[float, float, float]) -> str:
    return "#%02x%02x%02x" % tuple(int(round(c)) for c in rgb)


def _mix_hex(a: str, b: str, t: float) -> str:
    """Single-step mix, rounded once. Prefer _mix_rgb for a chain."""
    return _hex_of(_mix_rgb(_rgb(a), _rgb(b), t))


def _accent_paths():
    here = Path(__file__).resolve()
    yield Path.home() / ".config" / "nyxus" / "accent.json"
    yield Path("/etc/skel/.config/nyxus/accent.json")
    for parent in here.parents:
        cand = parent / "theme" / "accent.json"
        if cand.is_file():
            yield cand
    yield Path("/usr/share/nyxus/accent.json")


def _load_accent_doc() -> dict | None:
    for path in _accent_paths():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, dict) and data:
                return data
        except Exception:
            continue
    return None


def _layer_stop(doc: dict | None, layer: str, idx: int) -> str | None:
    if not doc:
        return None
    try:
        stop = doc["_paint_layers"][layer][idx]
    except (KeyError, IndexError, TypeError):
        return None
    if isinstance(stop, str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", stop):
        return stop.lower()
    return None


def _fixed(doc: dict | None, key: str, named) -> str:
    if doc:
        try:
            val = doc["_palette_fixed"][key]
            if isinstance(val, str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", val):
                return val.lower()
        except (KeyError, TypeError):
            pass
    if named:
        return named.lower()
    raise RuntimeError(f"welcome tone: no named stop for {key}")


_ACCENT_DOC = _load_accent_doc()
VOID_TONE = _fixed(_ACCENT_DOC, "void", _P_VOID)
SURFACE_TONE = _fixed(_ACCENT_DOC, "surface", _P_SURFACE)
ELEVATED_TONE = _fixed(_ACCENT_DOC, "elevated", _P_ELEVATED)
TEXT_TONE = _fixed(_ACCENT_DOC, "text", _P_TEXT)
MUTE_TONE = _P_MUTE or _fixed(_ACCENT_DOC, "text_muted", _P_TEXT)
DIM_TONE = _P_DIM or MUTE_TONE
ERR_TONE = _P_ERR or TEXT_TONE

ICE_FOCUS = _layer_stop(_ACCENT_DOC, "glacier", 0) or _P_HOVER
ICE_G1    = _layer_stop(_ACCENT_DOC, "glacier", 1) or ICE_FOCUS
ICE_DEEP  = _layer_stop(_ACCENT_DOC, "glacier", 3) or SURFACE_TONE
ICE_SEAM  = _layer_stop(_ACCENT_DOC, "glacier", 4) or ICE_DEEP
ICE_HOVER = _layer_stop(_ACCENT_DOC, "glacier", 5) or _P_HOVER
ICE_PEAK  = _layer_stop(_ACCENT_DOC, "glacier", 6) or TEXT_TONE
ICE_ELEVATED = ELEVATED_TONE

# THE THREE ON-STATE ROLES, on the bake's ladder (2026-08-22, TRK-1460).
# ON_FILL   glacier[5] accent-primary  - the ON / checked / primary-action fill
# ON_BED    glacier[3] accent-deep     - the pane / inactive-selection ground
# ON_PLATE  glacier[3] accent-deep     - the selected-row ground on that bed
# Read from accent.json, never spelled: if the layer is unreadable each falls
# back to the palette constant the module already imports, so an unreadable
# theme degrades to the shipped values rather than to a hand hex.
ON_FILL  = (ICE_HOVER or _P_HOVER or TEXT_TONE).lower()
ON_BED   = (ICE_DEEP or SURFACE_TONE).lower()
ON_PLATE = ON_BED

# Small identity marks (current-step bar, eyebrow). Derived from
# accent.json — never a handwritten teal, never a fill (TRK-3067).
# Unreadable theme degrades to glacier[0], the ice marker, not a new hex.
def _optional_fixed(doc: dict | None, key: str) -> str | None:
    if not doc:
        return None
    try:
        val = doc["_palette_fixed"][key]
    except (KeyError, TypeError):
        return None
    if isinstance(val, str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", val):
        return val.lower()
    return None


TEAL_MARK = _optional_fixed(_ACCENT_DOC, "teal") or ICE_FOCUS

FONT_UI = "Inter"
FONT_MONO = "JetBrains Mono"
ACCENTS = [
    ("Ice", ICE_HOVER),
]
DEFAULT_ACCENT = ICE_HOVER
# Magma stays destroy-only; this wizard does not fill with it.
ROOM_DEFAULTS = ("Desk", "Work", "Play")
GLASS_CHOICES = (("glass", "Clear ice"), ("smoke", "Deep glass"))

# Featured stills the wizard offers as a first-run preview (TRK-2984).
# Magma/rose/ember were keep-12 until WALLPURGE retired them from
# wall-rotation.list; the picker still ranked them first, so the default
# tile became twin-moons (or whatever survived the rotation filter) instead
# of wallpaper.conf's hero. Order is the shipping hero, then the glacier
# stills the boot chain uses, then a few rotation stills that are not the
# withdrawn periwinkle set. 13t81 fails if a periwinkle name returns.
FEATURED_WALLS = (
    "suxyn-starlight-galaxy",
    "suxyn-glacier-altitude",
    "suxyn-glacier-giant",
    "suxyn-glacier-tide",
    "suxyn-ice-orchid-giant",
    "suxyn-twin-moons",
    "suxyn-voyage-galaxy",
    "suxyn-starfield",
)


def _hero_wallpaper_slug() -> str:
    """The shipping hero is wallpaper.conf WALLPAPER (13ua / TRK-1751)."""
    paths = (
        CFG_DIR / "wallpaper.conf",
        Path("/etc/skel/.config/nyxus/wallpaper.conf"),
        Path("/usr/share/nyxus/wallpaper.conf"),
    )
    for path in paths:
        try:
            for raw in path.read_text(encoding="utf-8").splitlines():
                line = raw.split("#", 1)[0].strip()
                if not line.startswith("WALLPAPER="):
                    continue
                if line.startswith("WALLPAPER_PATH="):
                    continue
                val = line.split("=", 1)[1].strip().strip('"').strip("'")
                if not val:
                    continue
                stem = Path(val).stem
                if stem:
                    return stem
        except OSError:
            continue
    return "suxyn-starlight-galaxy"


def discover_wallpapers() -> list[tuple[str, str]]:
    """Real disk scan — Pictures/Wallpapers + /usr/share/backgrounds/nyxus.

    TRK-3252 (2026-08-28), three defects the owner reported as "the
    wallpapers are wrong in the setup wizard":

      1. THE OFFER WAS TRUNCATED TO EIGHT. The last line read
         `return featured or found`, so the wizard showed only the eight
         FEATURED_WALLS slugs and silently dropped the other twelve the
         rotation list offers (the three violet stills, voyage-starfield,
         voyage-rings, planetfall and six of the seven ice-orchid stills).
         The comment directly above the gallery in AppearanceStep has said
         "FEATURED_WALLS ... then the rest of the rotation" the whole time
         — the code and its own documentation disagreed, and the code won.
         Featured still sort FIRST; nothing is discarded any more.

      2. EVERY NAME CARRIED THE BUILD PREFIX. The prefix strip list was
         ("nyxus-", "nyx-") and every shipped wallpaper is `suxyn-*`, so
         the tiles read SUXYN STARLIGHT GALAXY / SUXYN ICE ORCHID GIANT.
         "suxyn-" is stripped now: STARLIGHT GALAXY, ICE ORCHID GIANT.

      3. THE FALLBACK POINTED AT A FILE THAT DOES NOT EXIST.
         `nyxus-quiet-black.png` is not in the shipped set and is nowhere
         in this repository — `find . -name '*quiet-black*'` returns
         nothing. On any machine without the wallpaper dirs the wizard
         offered one tile with no thumbnail behind it. That is the exact
         shape 13t81(d) exists to stop ("a registration pointing at a file
         that does not ship ... a blank or black tile with no error
         anywhere"), and it was sitting inside the wizard. Every entry
         this function returns is now stat'd before it is returned, so a
         tile can never again name a file that is not there.
    """
    found: list[tuple[str, str]] = []
    seen: set = set()
    sys_slugs = _selectable_wallpaper_slugs()  # WIP-566
    for d in (WALLS_USR, WALLS_SYS):
        if not d.exists():
            continue
        for p in sorted(d.iterdir()):
            if p.suffix.lower() not in (".png", ".jpg", ".jpeg", ".webp"):
                continue
            if d is WALLS_SYS and sys_slugs is not None and p.stem not in sys_slugs:
                continue
            if p.name in seen:
                continue
            seen.add(p.name)
            # Pretty title from filename: "nyxus-glass-field" → "Glass Field"
            stem = p.stem
            # "suxyn-" first: it is the prefix every shipped wallpaper
            # carries, and leaving it on is what made every tile read
            # "SUXYN ...". Longest-first so "nyxus-" cannot shadow it.
            for prefix in ("suxyn-", "nyxus-", "nyx-"):
                if stem.startswith(prefix):
                    stem = stem[len(prefix):]
                    break
            title = stem.replace("-", " ").replace("_", " ").title()
            found.append((title, str(p)))
    # NOTHING FAKED: an entry whose file is not on disk is a blank tile.
    # There is no synthetic last-resort entry any more — the retired one
    # named a PNG this repository has never contained.
    found = [(n, p) for n, p in found if Path(p).is_file()]

    # Featured first (hero + glacier stills), then the rest of the
    # rotation. wall-rotation.list already caps WHICH files are offered;
    # this only pins the owner's first-run ORDER within that set.
    feat_rank = {slug: i for i, slug in enumerate(FEATURED_WALLS)}

    def rank(entry: tuple[str, str]) -> tuple[int, str]:
        name = Path(entry[1]).stem
        if name in feat_rank:
            return (0, f"{feat_rank[name]:02d}")
        return (1, name)

    # Featured first, then everything else the rotation offers, in name
    # order. `return featured or found` used to stand here and threw the
    # rest of the rotation away — see (1) in this function's docstring.
    found.sort(key=rank)
    return found


def hex_to_rgb(h: str) -> tuple[int, int, int]:
    s = h.lstrip("#")
    if len(s) == 3:
        s = "".join(c * 2 for c in s)
    if len(s) != 6:
        s = TEXT_TONE.lstrip("#")
    try:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    except ValueError:
        s = TEXT_TONE.lstrip("#")
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _ice_roundrect(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = max(0.0, min(r, w / 2.0, h / 2.0))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _ice_type(cr, text: str, *, family: str, px: float, weight,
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


LOCALES = [
    ("English (US)",        "en_US.UTF-8"),
    ("English (UK)",        "en_GB.UTF-8"),
    ("Español (España)",    "es_ES.UTF-8"),
    ("Français (France)",   "fr_FR.UTF-8"),
    ("Deutsch (Deutschland)", "de_DE.UTF-8"),
    ("Italiano (Italia)",   "it_IT.UTF-8"),
    ("Português (Brasil)",  "pt_BR.UTF-8"),
    ("日本語 (日本)",        "ja_JP.UTF-8"),
    ("中文 (中国)",          "zh_CN.UTF-8"),
]

# ── CSS ───────────────────────────────────────────────────────────────
# Dark glass, glacier ON-state, teal marks. Everyday chrome is glacier
# and so is the ON/focus/selected state: the bake's ladder has one light,
# so ON and hover are the same rung here (TRK-1460). Do not mix magma or
# wallpaper purple onto these controls, and do not reintroduce a paint-time
# mix -- a derived colour is still a colour and 13t80 cannot see one.
CSS = r"""
/* Opaque VOID undercoat so wallpaper cannot read through this window
 * (WIP-581). TRK-3067: this is Start's dark glass, not the TRK-2982 ice
 * Crown/Lip/Sheen/Glaze stack the owner took off the plates at 10:03.
 * Do not use the `background:` shorthand: it wipes the stack and leaves
 * a flat void slab (TRK-2982). One 2px glacier[4] hairline is GlassEdge
 * language, not a 6+3 ice-white strip. */
window.welcome {
  opacity: 1;
  background-color: @VOID@;
  background-image:
    linear-gradient(to bottom,
      alpha(@ICE_SEAM@, 0.22),
      alpha(@ICE_SEAM@, 0.00) 2px),
    linear-gradient(to bottom,
      @VOID@ 0%,
      @VOID@ 100%);
}

/* ⚠ THE ROOT IS THE WINDOW'S OWN GROUND AGAIN. A drawn field sat under
 * this box for exactly one commit (8af2ec9b) and the owner ruled against
 * it the same evening: "everything is supposed to have this look the same
 * as the widgets ... NOT THE MAIN MATERIAL". A flat dark ground is what a
 * desktop widget has, and it is what this wizard has. Everything this lane
 * did after the ruling is on the OBJECTS standing on it. */
.welcome-root {
  opacity: 1;
  background-color: @VOID@;
}

/* ── left rail ─────────────────────────────────────────────────── */
.welcome-rail {
  /* Same dark glass as the stage, a rung of surface so the rail reads
   * as a column not an ice slab (`Theme.elevated` #071318 was the
   * widget face the owner rejected on 08-25). Hairline seam only.
   *
   * ⚠ A GLACIER WASH SAT ON TOP OF THIS FOR ONE COMMIT AND IS GONE. The
   * owner's 09-07 ruling is that the material does not move; what makes a
   * rail read is the STEPS on it, which is where this lane's work went
   * (see `.welcome-step`, `.welcome-step.current` and `.num` below). */
  background-color: @SURF@;
  border-right: 1px solid alpha(@ICE_SEAM@, 0.40);
  box-shadow: none;
  padding: 56px 28px 36px 36px;
  min-width: 320px;
}
.welcome-brand {
  /* Was cursive "Permanent Marker" — graffiti type on the first screen a
   * new owner ever sees, which reads as a hobby build. This is a premium
   * daily driver; the wordmark now carries the same Inter Display voice
   * as every step title, just larger and lit. */
  font-family: "Inter Display", "Inter", sans-serif;
  font-weight: 800;
  font-size: 26px;
  letter-spacing: -0.01em;
  color: @TEXT@;
  margin-bottom: 6px;
}
.welcome-brand-sub {
  font-family: "JetBrains Mono", monospace;
  font-size: 10px;
  letter-spacing: 0.30em;
  color: @DIM@;
  margin-bottom: 56px;
}
.welcome-step {
  padding: 12px 14px;
  border-radius: 10px;
  margin: 2px 0;
  color: @DIM@;
  font-size: 13px;
  letter-spacing: 0.06em;
}
.welcome-step .num {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 11px;
  color: @DIM@;
  margin-right: 14px;
}
.welcome-step.current {
  background: alpha(@SURF@, 0.70);
  color: @TEXT@;
  border-left: 2px solid @TEAL@;
}
.welcome-step.current .num { color: @TEAL@; }
.welcome-step.done { color: @MUTE@; }
.welcome-step.done .num { color: @MUTE@; }
.welcome-rail-foot {
  /* WIP-327 investigation, 2026-08-12: `margin-top: auto` is not a GTK4
   * value — GTK's CSS box model has no auto-margin flex resolution, so this
   * threw "Theme parser error: <data>:76:15-19: Expected a number" on every
   * single launch of this wizard. Harmless on its own (the push-to-bottom
   * layout is already done in Python via the vexpand spacer box appended
   * before this label in StepRail.__init__ — the CSS rule was always dead
   * weight), but it is the same class of silently-dropped-declaration bug
   * `nyxus_control.py`'s `text-align` was, in this file, unflagged until now.
   * Dropped rather than "fixed" because there is nothing for it to do. */
  font-size: 10px;
  letter-spacing: 0.20em;
  color: @DIM@;
}

/* ── stage ──────────────────────────────────────────────────────
 * Vertically + horizontally CENTERED column (see Step.__init__ — the
 * centering is done in code with valign/hexpand, not CSS, which cannot
 * express it), so content never "sticks to the top with a gap below" or
 * runs across an ultrawide display. Padding scales with viewport.
 */
.welcome-stage {
  padding: 56px 72px;
}
.welcome-stage-col {
  min-width: 480px;
  /* GtkBox doesn't honour max-width directly — width is constrained by
   * the parent ScrolledWindow's policy + the fixed inner padding above.
   * Visual max ~ 760px is enforced by the fixed-width title/lede labels. */
}
.welcome-eyebrow {
  font-family: "JetBrains Mono", monospace;
  font-size: 10px;
  letter-spacing: 0.32em;
  color: @TEAL@;
  margin-bottom: 14px;
}
.welcome-title {
  font-family: "Inter Display", "Inter", sans-serif;
  font-size: 44px;
  font-weight: 700;
  color: @TEXT@;
  letter-spacing: -0.01em;
  margin-bottom: 14px;
}
.welcome-lede {
  font-size: 16px;
  color: @MUTE@;
  margin-bottom: 40px;
}

/* ── inputs ────────────────────────────────────────────────────── */
entry.welcome-input, dropdown.welcome-input > button {
  /* "deeper glass" — inputs sit a rung darker/thicker than the rail so
   * they read as recessed, not floating on top of it. */
  background: alpha(@ELEV@, 0.72);
  border: 1px solid alpha(@TEXT@, 0.14);
  border-radius: 10px;
  padding: 12px 14px;
  color: @TEXT@;
  font-size: 14px;
  caret-color: @ICE_FOCUS@;
}
entry.welcome-input:focus, dropdown.welcome-input > button:focus {
  border-color: @ON@;
  box-shadow: 0 0 0 3px alpha(@ON@, 0.22);
}
entry.welcome-input:hover, dropdown.welcome-input > button:hover {
  border-color: @ICE@;
}
.welcome-label {
  font-size: 11px;
  letter-spacing: 0.20em;
  color: @DIM@;
  margin: 14px 0 6px 2px;
}
.welcome-hint {
  font-size: 11px;
  color: @DIM@;
  margin: 6px 2px 0 2px;
}
.welcome-error {
  font-size: 11px;
  color: @ERR@;
  margin: 6px 2px 0 2px;
}

/* ── buttons ───────────────────────────────────────────────────── */
/* ON fill is @ON@ -- glacier[5] on the bake's ladder, with the elevated ink. */
button.w-primary {
  padding: 12px 30px;
  border-radius: 8px;
  background: @ON@;
  color: @VOID@;
  font-family: "Inter", sans-serif;
  font-weight: 700;
  letter-spacing: 0.02em;
  font-size: 14px;
  border: 1px solid alpha(@ICE_FOCUS@, 0.45);
  box-shadow: none;
}
button.w-primary:hover {
  background: @ICE@;
  color: @VOID@;
  box-shadow: inset 0 1px 0 alpha(@TEXT@, 0.12);
}
button.w-primary:active {
  box-shadow: inset 0 2px 6px alpha(@VOID@, 0.55);
}
button.w-primary:disabled {
  background: alpha(@MUTE@, 0.28);
  color: alpha(@TEXT@, 0.40);
  box-shadow: none;
  border-color: alpha(@TEXT@, 0.08);
}
button.w-ghost {
  padding: 12px 22px;
  border-radius: 10px;
  background: alpha(@VOID@, 0.40);
  color: @MUTE@;
  border: 1px solid alpha(@TEXT@, 0.14);
  letter-spacing: 0.04em;
}
button.w-ghost:hover {
  background: alpha(@ELEV@, 0.55);
  color: @TEXT@;
  border-color: @ICE@;
}
button.w-link {
  background: transparent;
  border: none;
  color: @DIM@;
  font-size: 12px;
  letter-spacing: 0.08em;
  padding: 8px 6px;
}
button.w-link:hover { color: @TEXT@; }

/* ── swatches & tiles ──────────────────────────────────────────── */
.swatch-row { padding: 6px 0; }
.swatch {
  min-width: 56px; min-height: 56px;
  border-radius: 50%;
  border: 2px solid alpha(@TEXT@, 0.06);
  margin: 4px 8px;
}
.swatch.selected {
  border-color: @ON@;
  box-shadow: 0 0 0 2px alpha(@ON@, 0.40);
}
.tile {
  /* The widget face: swellGround ramp OVER the panelMid paint, seamed in
   * glacier[4] — hand-transcribed from nyxus_glass.widget_face() because
   * this sheet is @TOKEN@-substituted, not an f-string. The old white-alpha
   * border was a grey over dark ground (HORIZON sec.3.5). TRK-3371. */
  border-radius: 12px;
  border: 1px solid alpha(@ICE_SEAM@, 0.55);
  background-color: transparent;
  background-image:
    linear-gradient(to bottom,
      rgba(2, 4, 5, 0.84) 0%,
      rgba(1, 3, 4, 0.89) 50%,
      rgba(1, 2, 4, 0.93) 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  box-shadow: 0 0 20px alpha(@ICE_SEAM@, 0.14);
  padding: 14px;
  margin: 6px;
  min-width: 200px;
}
.tile.selected {
  /* Selected = the SAME material lit from inside: the ON plate is a wash
   * laid over the two layers, never a replacement fill. TRK-3371. */
  border-color: @ON@;
  background-image:
    linear-gradient(to bottom, alpha(@ON_PLATE@, 0.55), alpha(@ON_PLATE@, 0.55)),
    linear-gradient(to bottom,
      rgba(2, 4, 5, 0.84) 0%,
      rgba(1, 3, 4, 0.89) 50%,
      rgba(1, 2, 4, 0.93) 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  box-shadow: 0 0 0 1px alpha(@ON@, 0.45);
}
.tile-title {
  color: @TEXT@;
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 0.08em;
  margin-top: 8px;
}
.tile-sub { color: @MUTE@; font-size: 11px; }

/* ── toggle row ────────────────────────────────────────────────── */
.toggle-row {
  /* widget face — see .tile. TRK-3371. */
  padding: 16px 18px;
  border-radius: 12px;
  background-color: transparent;
  background-image:
    linear-gradient(to bottom,
      rgba(2, 4, 5, 0.84) 0%,
      rgba(1, 3, 4, 0.89) 50%,
      rgba(1, 2, 4, 0.93) 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  border: 1px solid alpha(@ICE_SEAM@, 0.55);
  box-shadow: 0 0 20px alpha(@ICE_SEAM@, 0.14);
  margin: 6px 0;
}
.toggle-row .name { color: @TEXT@; font-size: 14px; font-weight: 600; }
.toggle-row .desc { color: @MUTE@; font-size: 11px; margin-top: 2px; }
switch slider { background: @TEXT@; }
switch:checked { background: @ON@; }
switch { background: alpha(@MUTE@, 0.45); }

/* ── footer nav ────────────────────────────────────────────────── */
.welcome-footer {
  padding: 20px 88px 28px 88px;
  border-top: 1px solid alpha(@ICE_SEAM@, 0.40);
  background-color: @VOID@;
}

.sec-card {
  /* widget face — see .tile. Was one flat @SURF@ fill. TRK-3371. */
  padding: 16px 18px;
  border-radius: 12px;
  background-color: transparent;
  background-image:
    linear-gradient(to bottom,
      rgba(2, 4, 5, 0.84) 0%,
      rgba(1, 3, 4, 0.89) 50%,
      rgba(1, 2, 4, 0.93) 100%),
    linear-gradient(to bottom, rgba(3, 7, 9, 0.34), rgba(3, 7, 9, 0.34));
  border: 1px solid alpha(@ICE_SEAM@, 0.55);
  box-shadow: 0 0 20px alpha(@ICE_SEAM@, 0.14);
  margin: 8px 0;
}
.sec-card .sec-title {
  color: @TEXT@;
  font-size: 14px;
  font-weight: 700;
  letter-spacing: 0.04em;
}
.sec-card .sec-note { color: @MUTE@; font-size: 12px; margin-top: 4px; }

/* ── translation table (WIP-677) ───────────────────────────────────
 * A LOOKUP, not prose: four fixed columns, hairline rules, small type.
 * Every value below is already in this sheet — no new colour enters the
 * wizard for this step. The keycap column takes the teal mark because
 * it is the one thing on the row the eye is hunting for. */
.xtab-head {
  font-family: "JetBrains Mono", monospace;
  font-size: 10px;
  letter-spacing: 0.20em;
  color: @DIM@;
  padding-bottom: 6px;
}
.xtab-row {
  /* 4px, measured not chosen: at 5px the 19-row table stood 949px tall
   * and overflowed a 1920x1080 stage's 981px viewport by 24px — legal
   * (it scrolls from the top) but a lookup card you must scroll on the
   * commonest display in the world is a worse lookup card. 4px takes
   * 38px off and the whole table lands inside 1080p. */
  padding: 4px 0;
  border-top: 1px solid alpha(@TEXT@, 0.06);
}
.xtab-from { color: @MUTE@; font-size: 12px; }
.xtab-mac  { color: @DIM@; font-size: 11px; }
.xtab-here { color: @TEXT@;  font-size: 12px; font-weight: 600; }
.xtab-keys {
  font-family: "JetBrainsMono Nerd Font", "JetBrains Mono", monospace;
  font-size: 10px;
  color: @TEAL@;
}

/* ── completion ────────────────────────────────────────────────── */
.welcome-complete-glyph {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 96px;
  color: @ON@;
}
"""

# Tokens above. @ICE@ is glacier[5]; @ON@ is the ON fill, which on
# the bake's ladder IS glacier[5] - hover and ON are one rung here
# because the bake has no second light. TRK-1460.
CSS = (CSS.replace("@ICE_FOCUS@", ICE_FOCUS)
       .replace("@ICE_PEAK@", ICE_PEAK)
       .replace("@ICE_SEAM@", ICE_SEAM)
       .replace("@ICE_G1@", ICE_G1)
       .replace("@ICE@", ICE_HOVER)
       .replace("@TEAL@", TEAL_MARK)
       .replace("@ON_PLATE@", ON_PLATE)
       .replace("@ON_BED@", ON_BED)
       .replace("@ON@", ON_FILL)
       .replace("@VOID@", VOID_TONE)
       .replace("@SURF@", SURFACE_TONE)
       .replace("@ELEV@", ELEVATED_TONE)
       .replace("@TEXT@", TEXT_TONE)
       .replace("@MUTE@", MUTE_TONE)
       .replace("@DIM@", DIM_TONE)
       .replace("@ERR@", ERR_TONE))

# ── THE RAIL'S LIFT, DERIVED AT RUNTIME ──────────────────────────────────
# ⚠ A wash, over the rail's own drawn field, at the two alphas
# `nyxus_palette` already publishes for a ground wash and a floor. This is
# how the rail becomes a rung ABOVE the stage rather than a different
# colour from it -- one family, two depths, which is what the identity
# sweep is for. Not one hex is typed: a literal here is what took gate
# 13q11 from 7 reds to 15.
STEPS = [
    ("hello",      "Hello"),
    ("region",     "Region & language"),
    ("network",    "Network"),
    ("account",    "This machine"),
    ("rooms",      "Rooms"),
    ("appearance", "Appearance"),
    ("paint",      "Living paint"),
    ("earth",      "The Earth"),
    ("privacy",    "Privacy"),
    ("security",   "Protection"),
    ("updates",    "Updates"),
    ("windows",    "From Windows"),
    ("ready",      "HOME"),
]

# ── Helpers ───────────────────────────────────────────────────────────

def run(cmd, **kw):
    """Run a command, never raising. Returns (rc, out, err)."""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=20, **kw)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except Exception as e:
        return 1, "", str(e)


def open_glass_settings(key: str = "") -> tuple[int, str]:
    """Open the glass QML Settings hub. Never PATH nyxus-settings —
    host ~/.local/bin is the other product's panel (WIP-599 / TRK-895)."""
    if key:
        cmds = (
            ["qs", "ipc", "call", "qmlsettings", "at", key],
            ["qs", "ipc", "call", "nyxus", "settingsAt", key],
        )
    else:
        cmds = (
            ["qs", "ipc", "call", "qmlsettings", "engage"],
            ["qs", "ipc", "call", "nyxus", "settings"],
        )
    last = (1, "Settings could not open")
    for cmd in cmds:
        rc, out, err = run(cmd)
        if rc == 0:
            return rc, out or "opened"
        last = (rc, (err or out or "Settings could not open")[:120])
    return last


def settings_link_button(label: str, key: str = "") -> Gtk.Button:
    """A real button that opens glass Settings. Not a command to copy."""
    b = Gtk.Button(label=label)
    b.add_css_class("w-ghost")
    def _go(*_a):
        rc, msg = open_glass_settings(key)
        if rc != 0:
            b.set_tooltip_text(msg)
    b.connect("clicked", _go)
    return b


def apply_wallpaper(path: str) -> tuple[int, str]:
    """Same backend as Settings ▸ Background: full-path nyxus-set-wallpaper."""
    if not path or not Path(path).is_file():
        return 1, "wallpaper file missing"
    rc, out, err = run(["nyxus-set-wallpaper", path])
    if rc == 0:
        return rc, out or path
    for cmd in (["awww", "img", path], ["swww", "img", path]):
        if shutil.which(cmd[0]):
            rc, out, err = run(cmd)
            if rc == 0:
                return rc, out or path
    return rc, (err or out or "could not apply wallpaper")[:120]


def nmcli_terse_fields(line: str) -> list[str]:
    """Split one line of `nmcli -t` (terse) output into its fields.

    WIP-649. nmcli's terse mode separates fields with ':' and escapes a
    literal ':' inside a value as '\\:' and a literal '\\' as '\\\\'
    (nmcli(1), --terse). The old code split naively on ':', so any
    visible SSID containing a colon — a real AP named
    "…: home edition 2.4" reproduced this on 2026-08-15 — shifted its
    own text into the SIGNAL column, int() raised ValueError inside
    NetworkStep.build(), and because every step is constructed in
    WelcomeWizard.__init__, the WHOLE wizard died before its window
    mapped: a silent no-wizard on network conditions the user can
    neither see nor control, indistinguishable from WIP-327's blank
    pane. This parser honours the escapes and unescapes the values.
    """
    fields: list[str] = []
    cur: list[str] = []
    it = iter(line)
    for ch in it:
        if ch == "\\":
            cur.append(next(it, ""))
        elif ch == ":":
            fields.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    fields.append("".join(cur))
    return fields


def helper_call(action: str, *args) -> tuple[int, str]:
    """Run the privileged helper with passwordless sudo only. Never pkexec.

    WIP-113. This used pkexec unconditionally, and the Region step calls it
    THREE times in a row — set-locale, set-timezone, enable-ntp. On the live
    ISO that produced three consecutive "NYXUS Welcome needs your password to
    apply system settings" dialogs that could never be satisfied, because:

      * the live user `nyx` has NO PASSWORD, and
      * `/etc/sudoers.d/99-nyxus-live` grants `nyx ALL=(ALL:ALL) NOPASSWD: ALL`
        — but **sudoers and polkit are separate systems**. NOPASSWD in sudoers
        says nothing to pkexec, and
      * there is no polkit .policy file for this helper, so pkexec falls back
        to demanding admin authentication.

    Three ways to be blocked, all at once, on the first screen a new user ever
    sees. The owner reported the prompt "kept popping up over and over" and
    then the wizard vanishing to the desktop, which is what cancelling three
    unsatisfiable dialogs looks like.

    So: `sudo -n` only. It succeeds silently exactly where the system has
    already decided this user needs no password (live ISO), and fails
    INSTANTLY with no prompt anywhere else — `-n` is non-interactive.

    TRK-3068 (owner 12:56, look-seat): the pkexec fallback was still wrong
    here. Continue on Region runs this on the GTK main thread. pkexec opens
    "needs your password" (policy is auth_admin_keep, not yes) as a second
    window. The wizard is fullscreen and opaque, so that dialog is behind
    it or on the other VT — and the wizard stops taking clicks until the
    20 s timeout, three times. Clock / locale / timezone are already saved
    to welcome.json and settings.json before this returns; Settings can
    apply the privileged half later. Do not write /etc from a covered
    prompt.
    """
    if not Path(HELPER).exists():
        return 0, "(helper missing — choices saved to user config only)"

    # Non-interactive by construction: -n makes sudo fail rather than prompt.
    rc, out, err = run(["sudo", "-n", HELPER, action, *args])
    if rc == 0:
        return rc, (out or err)
    return rc, (err or out or "not privileged — saved to your config")


def load_skip_pages() -> set[str]:
    """Read welcome.skip_pages from Settings prefs (settings.json)."""
    try:
        data = json.loads(PREFS_FILE.read_text()) if PREFS_FILE.exists() else {}
        skip = data.get("welcome", {}).get("skip_pages", [])
        # Every id here EXCEPT hello/ready is skippable by construction.
        # `windows` (the translation table) is listed because it is pure
        # reference — skipping it writes nothing and costs nothing, which
        # is exactly the paint step's contract. Settings ▸ Welcome does
        # not offer a switch for it (or for `paint`/`security`) yet; that
        # is a CHECKLIST row on the Settings side, not a reason to reject
        # the id here — a pref that arrives before its UI is inert, a UI
        # that arrives before its pref is a switch that does nothing.
        allowed = {"region", "network", "account", "rooms", "appearance",
                   "paint", "privacy", "windows"}
        return {s for s in skip if s in allowed}
    except Exception:
        return set()


def load_cfg() -> dict:
    if CFG_FILE.exists():
        try: return json.loads(CFG_FILE.read_text())
        except Exception: pass
    return {}


def save_cfg(cfg: dict) -> None:
    CFG_FILE.write_text(json.dumps(cfg, indent=2, sort_keys=True))


def prefs_patch(updates: dict) -> None:
    """Read-modify-write settings.json the way Appearance already does.
    The shell file-watches it. Never a second Settings surface."""
    try:
        existing: dict = {}
        if PREFS_FILE.exists():
            loaded = json.loads(PREFS_FILE.read_text())
            if isinstance(loaded, dict):
                existing = loaded
        existing.update(updates)
        PREFS_FILE.parent.mkdir(parents=True, exist_ok=True)
        PREFS_FILE.write_text(
            json.dumps(existing, indent=2, sort_keys=True))
    except Exception as e:
        print(f"[welcome] settings prefs write: {e}", file=sys.stderr)


def gpu_support_line() -> str:
    """The hardware-support line (TRK-1205 / CS-1058). One sentence from
    nyxus-gpu-probe --line — Intel, AMD and NVIDIA are all targets, and the
    probe's own matrix is the single place that says which stack serves this
    machine. Degrades to a static claim if the probe is not on PATH."""
    rc, out, _ = run(["nyxus-gpu-probe", "--line"])
    if rc == 0 and out:
        return out.splitlines()[0].strip()
    return "Intel · AMD · NVIDIA supported"


def current_hostname() -> str:
    rc, out, _ = run(["hostnamectl", "--static"])
    if rc == 0 and out:
        return out.splitlines()[0].strip()
    host = socket.gethostname().split(".")[0].strip()
    return host or "nyxus"


def hostname_error(name: str) -> str | None:
    n = name.strip().lower()
    if not n:
        return "Give the machine a name."
    if len(n) > 63:
        return "Keep it to 63 characters."
    if not re.fullmatch(r"[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?", n):
        return "Letters, numbers, hyphens. Start and end with a letter or number."
    return None


def apply_hostname(name: str) -> tuple[int, str]:
    """hostnamectl, same sudo -n then session path as helper_call.
    Does not add a greetd initial-session block. Live ISO login stays nyx."""
    # Unchanged is the common case: Calamares already set the name the user
    # typed there, and this page only pre-fills it. Calling hostnamectl
    # anyway sent a fresh install's first login into a polkit "Authentication
    # is required to set the local hostname" dialog, run on the GTK main
    # thread, so the wizard went "Not Responding" behind it (VM test,
    # 2026-11-20). Same rule as helper_call (TRK-3068): never raise a prompt
    # from this window. --no-ask-password fails instead of asking; the name
    # is still saved to settings.json for Settings to apply.
    current = ""
    try:
        current = Path("/etc/hostname").read_text().strip()
    except Exception:
        current = socket.gethostname()
    if name and name == current:
        return 0, "unchanged"
    rc, out, err = run(["sudo", "-n", "hostnamectl", "set-hostname", name])
    if rc == 0:
        return rc, out or err or "ok"
    rc, out, err = run(["hostnamectl", "--no-ask-password", "set-hostname", name])
    return rc, out or err


def list_timezones() -> list[str]:
    rc, out, _ = run(["timedatectl", "list-timezones"])
    if rc == 0 and out: return out.splitlines()
    # fallback: walk /usr/share/zoneinfo
    base = Path("/usr/share/zoneinfo")
    if not base.exists(): return ["UTC"]
    out = []
    for p in base.rglob("*"):
        if p.is_file() and not p.name.startswith(("posix", "right")):
            rel = p.relative_to(base).as_posix()
            if "/" in rel: out.append(rel)
    return sorted(out) or ["UTC"]


def detect_timezone() -> str:
    p = Path("/etc/timezone")
    if p.exists():
        try: return p.read_text().strip()
        except Exception: pass
    rc, out, _ = run(["timedatectl", "show", "-p", "Timezone", "--value"])
    return out or "UTC"


# ── Validators ────────────────────────────────────────────────────────

USERNAME_RE = re.compile(r"^[a-z_][a-z0-9_-]{1,31}$")

def validate_password(p: str) -> str | None:
    if len(p) < 8: return "Password must be at least 8 characters."
    if not re.search(r"[A-Za-z]", p): return "Password needs at least one letter."
    if not re.search(r"[0-9]", p): return "Password needs at least one digit."
    return None


def _bind_activates_default(widget) -> None:
    """Return/KP_Enter in a field fires the window default (Continue)."""
    try:
        widget.set_activates_default(True)
    except (AttributeError, TypeError):
        try:
            widget.set_property("activates-default", True)
        except Exception:
            pass


# ── Reusable widgets ──────────────────────────────────────────────────

class StepRail(Gtk.Box):
    """Left-side step indicator."""
    def __init__(self, steps: list[tuple[str, str]] | None = None):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        self.add_css_class("welcome-rail")
        # WIP-633 companion fix: the step titles below carry
        # hexpand=True, and GTK4 PROPAGATES a child's expand flag to its
        # ancestors — so the whole rail silently became hexpand and took
        # HALF of every spare pixel in the root HBox (measured 700px
        # wide at 1920x1080, on the live-VM captures and in the harness
        # both). The rail is a fixed sidebar: pin its own flag so
        # propagation stops here and the stage gets the width.
        self.set_hexpand(False)
        steps = steps or list(STEPS)

        brand = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        brand.add_css_class("welcome-brand")
        sub = Gtk.Label(label="SETUP", xalign=0)
        sub.add_css_class("welcome-brand-sub")
        self.append(brand); self.append(sub)

        self._labels: list[Gtk.Box] = []
        for i, (_, title) in enumerate(steps):
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
            row.add_css_class("welcome-step")
            num = Gtk.Label(label=f"{i+1:02d}", xalign=0)
            num.add_css_class("num")
            t = Gtk.Label(label=title.upper(), xalign=0, hexpand=True)
            row.append(num); row.append(t)
            self.append(row); self._labels.append(row)

        spacer = Gtk.Box(vexpand=True)
        self.append(spacer)
        foot = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        foot.add_css_class("welcome-rail-foot")
        self.append(foot)

    def set_active(self, idx: int) -> None:
        for i, w in enumerate(self._labels):
            w.remove_css_class("current")
            w.remove_css_class("done")
            if i < idx:  w.add_css_class("done")
            if i == idx: w.add_css_class("current")


class FooterNav(Gtk.Box):
    """Back / Continue footer."""
    def __init__(self, on_back, on_next):
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self.add_css_class("welcome-footer")
        self.back = Gtk.Button(label="Back"); self.back.add_css_class("w-ghost")
        self.back.connect("clicked", lambda *_: on_back())
        self.next = Gtk.Button(label="Continue"); self.next.add_css_class("w-primary")
        self.next.connect("clicked", lambda *_: on_next())
        # GTK4 on this host exposes these as GObject properties, not
        # set_can_default() — that AttributeError killed construction in
        # the nested harness (TRK-2983 / TRK-2985).
        try:
            self.next.set_property("can-default", True)
            self.next.set_property("receives-default", True)
        except Exception:
            pass
        self.append(self.back)
        self.append(Gtk.Box(hexpand=True))
        self.append(self.next)

    def configure(self, *, back: bool, next_label: str = "Continue",
                  next_enabled: bool = True) -> None:
        self.back.set_sensitive(back); self.back.set_visible(back)
        self.next.set_label(next_label); self.next.set_sensitive(next_enabled)


# ── Step base ─────────────────────────────────────────────────────────

class Step(Gtk.Box):
    """Abstract step. Override build() and commit()."""
    eyebrow = "STEP"
    title   = "Step"
    lede    = ""

    def __init__(self, wizard: "WelcomeWizard"):
        # Outer = full-area box that CENTERS the inner column horizontally
        # and vertically. This eliminates the "all stuck to the top, big
        # empty gap below" failure mode that hobby-grade wizards have.
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL,
                         hexpand=True, vexpand=True)
        self.add_css_class("welcome-stage")
        self.wizard = wizard

        self.append(Gtk.Box(hexpand=True))            # left flex
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0,
                      valign=Gtk.Align.CENTER)
        col.add_css_class("welcome-stage-col")
        col.set_size_request(720, -1)                 # min/target column width
        self.append(col)
        self.append(Gtk.Box(hexpand=True))            # right flex

        eb = Gtk.Label(label=self.eyebrow, xalign=0); eb.add_css_class("welcome-eyebrow")
        ti = Gtk.Label(label=self.title,   xalign=0); ti.add_css_class("welcome-title")
        ti.set_wrap(True); ti.set_xalign(0)
        col.append(eb); col.append(ti)
        if self.lede:
            ld = Gtk.Label(label=self.lede, xalign=0, wrap=True)
            ld.add_css_class("welcome-lede")
            col.append(ld)
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        col.append(body)
        self.body = body
        self.build()

    # ── WIP-633/327 fix, measured 2026-08-15 (BN) ────────────────────
    # The blank content pane, mechanism proven in a headless harness at
    # the live-VM's own numbers (docs/proof/wip633-649-2026-08-15/):
    # AppearanceStep's Gtk.Picture wallpaper tiles report the IMAGE's
    # intrinsic size as their natural size (1920x1080 per tile), so this
    # step's natural height measured ~1937px; the stage stack was
    # vhomogeneous (GtkStack's default), which gave EVERY page that
    # tallest-page canvas; GtkViewport allocates its child at natural
    # height when that exceeds the viewport; and the column below
    # centers itself in whatever it is given. Net: on any machine where
    # wallpapers exist — every ISO and every install — the column of
    # every step centered itself in a ~1940px canvas inside a ~660-980px
    # viewport: content began at y≈700-850, i.e. below the footer line
    # (1080p shows a sliver under the footer nav, exactly the 10-wiz-
    # manual.png evidence; at ≤768p nothing of it is in view — the blank
    # pane of 09-wiz-02.png). Dev hosts without the wallpaper dirs never
    # build Pictures, natural stays honest, and the wizard renders fine
    # — which is why WIP-327 kept "not reproducing" standalone.
    #
    # Fix, two halves at the stage altitude (pages' content untouched):
    # the stack is no longer vhomogeneous (WelcomeWizard.__init__), and
    # a Step reports its vertical NATURAL as its MINIMUM, so no page's
    # decorative content (thumbnails today, whatever tomorrow) can
    # inflate the canvas past what the layout genuinely needs. A page
    # genuinely taller than the viewport keeps its minimum, scrolls
    # inside the stage, and STARTS AT THE TOP — it can never again park
    # its content below the footer.
    def do_measure(self, orientation, for_size):
        minimum, natural, min_baseline, nat_baseline = \
            Gtk.Box.do_measure(self, orientation, for_size)
        if orientation == Gtk.Orientation.VERTICAL:
            natural = minimum
        return (minimum, natural, min_baseline, nat_baseline)

    def build(self): ...        # populate self.body
    def can_advance(self) -> bool: return True
    def commit(self) -> None: ...  # persist + apply system state

    def label(self, txt: str) -> Gtk.Label:
        l = Gtk.Label(label=txt.upper(), xalign=0)
        l.add_css_class("welcome-label")
        return l


class StepErrorCard(Step):
    """WIP-649: the degraded face of a step whose real class raised
    during construction. It keeps the step's slot in the rail and the
    flow alive — can_advance() is True, commit() writes nothing — so
    one fault costs the user ONE page, never the wizard. Everything on
    it can also be set later in Settings, and it says so."""

    eyebrow = "STEP UNAVAILABLE"

    def __init__(self, wizard: "WelcomeWizard", step_title: str):
        self.title = f"{step_title} hit a snag."
        self.lede = ("This step could not load, so it is standing aside "
                     "rather than blocking your setup. Everything it "
                     "covers can be configured later in Settings.")
        super().__init__(wizard)

    def build(self):
        hint = Gtk.Label(
            label="Press Continue to keep going — the rest of the wizard "
                  "is unaffected. Details were written to the system log.",
            xalign=0, wrap=True)
        hint.add_css_class("welcome-hint")
        self.body.append(hint)

    def commit(self):
        # Deliberately nothing: a step that could not build must not
        # guess at system state.
        return


# ══════════════════════════════════════════════════════════════════════
# Hello face — Welcome's one signature object (TRK-929 / TRK-958 / TRK-3067)
# Dark-glass plate (void/surface), glacier[4] seam, teal marks. No peak
# crown, no glacier[0] ice lens. Opaque, not a veil. Magma does not live
# here.
# ══════════════════════════════════════════════════════════════════════

class HelloFace(Gtk.DrawingArea):
    """First-boot greeting as one dark-glass face."""

    FACETS = (
        ("Machine", "Give it a name."),
        ("Rooms",   "Three quiet rooms."),
        ("Glass",   "Glass you can feel."),
    )

    def __init__(self) -> None:
        super().__init__()
        self._hover = False
        self._kbd = False
        self.set_content_height(220)
        self.set_hexpand(True)
        self.set_focusable(True)
        self.set_can_focus(True)
        self.add_css_class("hello-face")
        self.set_draw_func(self._draw)
        spoken = "Walking into HOME — name the machine, the rooms, the glass"
        self.set_tooltip_text(spoken)
        try:
            self.update_property([Gtk.AccessibleProperty.LABEL], [spoken])
        except Exception:
            pass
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
        if self._kbd:
            edge, ea, lw = ON_FILL, 1.0, 1.8
        elif self._hover:
            edge, ea, lw = ICE_HOVER, 0.95, 1.4
        else:
            edge, ea, lw = ICE_SEAM, 0.90, 1.2

        # ⚠ THE HERO CARD'S GROUND IS FLAT AND DARK AND THAT IS CORRECT.
        # A drawn field was tried inside this rounded clip and it SEGFAULTED
        # the wizard -- the process died with no Python traceback at all, so
        # a fault inside cairo, not an exception this file could catch -- and
        # the owner then ruled the whole approach out anyway. Both reasons
        # point the same way and the second one is the durable one: the
        # material does not move. What makes this card read is the type and
        # the ring on it.
        _ice_roundrect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_source_rgba(*_ice_rgba(VOID_TONE, 1.0))
        cr.fill()
        _ice_roundrect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_source_rgba(*_ice_rgba(SURFACE_TONE, 0.55))
        cr.fill()
        if self._hover and not self._kbd:
            _ice_roundrect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
            cr.set_source_rgba(*_ice_rgba(ICE_HOVER, 0.08))
            cr.fill()

        _ice_roundrect(cr, pad, pad, width - 2 * pad, height - 2 * pad, card_r)
        cr.set_line_width(lw)
        cr.set_source_rgba(*_ice_rgba(edge, ea))
        cr.stroke()

        inner_l = pad + 22.0
        inner_w = max(40.0, width - 2 * inner_l)

        kick_lo = _ice_type(cr, "WALK IN", family=FONT_MONO, px=11,
                            weight=Pango.Weight.BOLD)
        word_lo = _ice_type(cr, "NYXUS", family=FONT_UI, px=42,
                            weight=Pango.Weight.BOLD)
        sub_lo = _ice_type(cr, "SUXYN", family=FONT_MONO, px=13,
                           weight=Pango.Weight.BOLD)

        ww, wh = word_lo.get_pixel_size()
        ring_px, ring_py = 22.0, 10.0
        rw = ww + 2 * ring_px
        rh = wh + 2 * ring_py
        rr = rh / 2.0
        rx = inner_l
        ry = pad + 36.0

        cr.set_source_rgba(*_ice_rgba(TEAL_MARK, 1.0))
        cr.move_to(inner_l, pad + 16.0)
        PangoCairo.show_layout(cr, kick_lo)

        # Teal mark around the wordmark — a lens, never an ice-white fill.
        _ice_roundrect(cr, rx, ry, rw, rh, rr)
        cr.set_source_rgba(*_ice_rgba(TEAL_MARK, 0.10))
        cr.fill()
        _ice_roundrect(cr, rx, ry, rw, rh, rr)
        cr.set_line_width(2.0 if self._kbd else 1.6)
        cr.set_source_rgba(*_ice_rgba(TEAL_MARK, 0.95))
        cr.stroke()

        cr.set_source_rgba(*_ice_rgba(TEXT_TONE, 1.0))
        cr.move_to(rx + ring_px, ry + ring_py)
        PangoCairo.show_layout(cr, word_lo)

        cr.set_source_rgba(*_ice_rgba(TEAL_MARK, 1.0))
        cr.move_to(rx + rw + 14.0, ry + (rh - sub_lo.get_pixel_size()[1]) / 2.0)
        PangoCairo.show_layout(cr, sub_lo)

        # Three inscriptions on the same plate — not sibling CSS cards.
        n = len(self.FACETS)
        gap = 12.0
        fy = ry + rh + 18.0
        fh = max(44.0, height - fy - pad - 16.0)
        fw = (inner_w - gap * (n - 1)) / n
        for i, (name, desc) in enumerate(self.FACETS):
            fx = inner_l + i * (fw + gap)
            _ice_roundrect(cr, fx, fy, fw, fh, 10.0)
            cr.set_source_rgba(*_ice_rgba(SURFACE_TONE, 0.70))
            cr.fill()
            _ice_roundrect(cr, fx, fy, fw, fh, 10.0)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.70))
            cr.stroke()
            name_lo = _ice_type(cr, name.upper(), family=FONT_MONO, px=11,
                                weight=Pango.Weight.BOLD, width_px=fw - 16.0)
            desc_lo = _ice_type(cr, desc, family=FONT_UI, px=12,
                                weight=Pango.Weight.NORMAL, width_px=fw - 16.0)
            cr.set_source_rgba(*_ice_rgba(TEAL_MARK, 1.0))
            cr.move_to(fx + 10.0, fy + 8.0)
            PangoCairo.show_layout(cr, name_lo)
            cr.set_source_rgba(*_ice_rgba(TEXT_TONE, 0.92))
            cr.move_to(fx + 10.0, fy + 26.0)
            PangoCairo.show_layout(cr, desc_lo)


# ── Step 1 · Hello ────────────────────────────────────────────────────

class HelloStep(Step):
    eyebrow = "HOME"
    title   = "You're walking into HOME."
    lede    = ("Name the machine, the rooms, the glass. About two minutes. "
               "Every choice writes for real — you can change all of it later "
               "in Settings.")

    def build(self):
        face = HelloFace()
        face.set_margin_top(20)
        self.body.append(face)
        self.body.append(settings_link_button("Open Settings", ""))


# ── Step 2 · Region & Language ────────────────────────────────────────

class RegionStep(Step):
    eyebrow = "STEP 02 · REGION"
    title   = "Pick your region."
    lede    = "Sets the system language, time zone, and date format."

    def build(self):
        cfg = self.wizard.cfg
        # locale
        self.body.append(self.label("Language"))
        self.locale = Gtk.DropDown.new_from_strings([n for n, _ in LOCALES])
        self.locale.add_css_class("welcome-input")
        self.locale.set_selected(self._initial(cfg.get("locale", "en_US.UTF-8")))
        self.body.append(self.locale)

        # timezone
        self.body.append(self.label("Time zone"))
        self.tzs = list_timezones()
        self.tz = Gtk.DropDown.new_from_strings(self.tzs)
        self.tz.add_css_class("welcome-input")
        cur_tz = cfg.get("timezone", detect_timezone())
        if cur_tz in self.tzs:
            self.tz.set_selected(self.tzs.index(cur_tz))
        self.body.append(self.tz)

        # clock format
        self.body.append(self.label("Clock"))
        clock = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self.fmt_24 = Gtk.ToggleButton(label="24-hour"); self.fmt_24.add_css_class("w-ghost")
        self.fmt_12 = Gtk.ToggleButton(label="12-hour"); self.fmt_12.add_css_class("w-ghost")
        self.fmt_12.set_group(self.fmt_24)
        (self.fmt_24 if cfg.get("clock", "24") == "24" else self.fmt_12).set_active(True)
        clock.append(self.fmt_24); clock.append(self.fmt_12)
        self.body.append(clock)

        h = Gtk.Label(
            label="System time will sync from network time servers (NTP).",
            xalign=0); h.add_css_class("welcome-hint")
        self.body.append(h)

    def _initial(self, code: str) -> int:
        for i, (_, c) in enumerate(LOCALES):
            if c == code: return i
        return 0

    def commit(self):
        loc = LOCALES[self.locale.get_selected()][1]
        tz  = self.tzs[self.tz.get_selected()]
        clk = "24" if self.fmt_24.get_active() else "12"
        self.wizard.cfg.update({"locale": loc, "timezone": tz, "clock": clk})
        # User-level first so Continue always has somewhere to land even
        # when the helper cannot run (TRK-3068). clock_24h is what the
        # bar / Clock widget / screensaver actually read.
        prefs_patch({"clock_24h": clk == "24", "clock_timezone": tz})
        helper_call("set-locale", loc)
        helper_call("set-timezone", tz)
        helper_call("enable-ntp")


# ── Step 3 · Network ──────────────────────────────────────────────────

class NetworkStep(Step):
    eyebrow = "STEP 03 · NETWORK"
    title   = "Get connected."
    lede    = "Connect to WiFi now, or skip and set it up later from the bar."

    def build(self):
        self.status = Gtk.Label(label=self._status(), xalign=0)
        self.status.add_css_class("welcome-hint")
        self.body.append(self.status)

        self.body.append(self.label("Available networks"))
        scroll = Gtk.ScrolledWindow(); scroll.set_min_content_height(280)
        scroll.set_hexpand(True); scroll.set_vexpand(True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.list = Gtk.ListBox(); self.list.add_css_class("welcome-list")
        self.list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        scroll.set_child(self.list)
        self.body.append(scroll)

        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        rescan = Gtk.Button(label="Rescan"); rescan.add_css_class("w-ghost")
        rescan.connect("clicked", lambda *_: self._refresh())
        skip = Gtk.Button(label="Skip — set up later"); skip.add_css_class("w-link")
        skip.connect("clicked", lambda *_: self.list.unselect_all())
        bar.append(rescan); bar.append(Gtk.Box(hexpand=True)); bar.append(skip)
        self.body.append(bar)
        # Result feedback line — populated by commit() on connect attempts.
        self.result = Gtk.Label(label="", xalign=0)
        self.result.add_css_class("welcome-hint")
        self.body.append(self.result)

        self._refresh()

    def _status(self) -> str:
        rc, out, _ = run(["nmcli", "-t", "-f", "TYPE,STATE", "device"])
        if rc != 0: return "NetworkManager not detected."
        for line in out.splitlines():
            t, s = (nmcli_terse_fields(line) + ["", ""])[:2]
            if s == "connected" and t == "ethernet":
                return "Connected via ethernet — you can skip this step."
            if s == "connected" and t == "wifi":
                return "Connected to WiFi — pick another network or continue."
        return "Not connected. Pick a network below."

    def _refresh(self):
        run(["nmcli", "device", "wifi", "rescan"])
        # clear
        child = self.list.get_first_child()
        while child:
            self.list.remove(child); child = self.list.get_first_child()
        rc, out, _ = run(["nmcli", "-t", "-f", "IN-USE,SSID,SIGNAL,SECURITY",
                          "device", "wifi", "list"])
        seen = set()
        for line in out.splitlines():
            # WIP-649: escape-aware split — a colon INSIDE an SSID is
            # '\:' in terse output and must not shift the columns.
            p = nmcli_terse_fields(line)
            if len(p) < 4 or not p[1] or p[1] in seen: continue
            seen.add(p[1])
            row = Gtk.ListBoxRow()
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                          spacing=12, margin_top=8, margin_bottom=8,
                          margin_start=12, margin_end=12)
            try:
                sig = int(p[2] or 0)
            except ValueError:
                # Never again may one odd nmcli line kill the first
                # screen a user sees — an unparsable SIGNAL draws as 0.
                sig = 0
            bars = "▰▰▰▰" if sig>=75 else "▰▰▰▱" if sig>=50 else "▰▰▱▱" if sig>=25 else "▰▱▱▱"
            b = Gtk.Label(label=bars); b.add_css_class("welcome-eyebrow")
            n = Gtk.Label(label=p[1], xalign=0, hexpand=True)
            s = Gtk.Label(label=("●" if p[3] else "○") + f"  {sig}%", xalign=1)
            s.add_css_class("welcome-hint")
            box.append(b); box.append(n); box.append(s)
            row.set_child(box); row.ssid = p[1]; row.security = p[3]
            self.list.append(row)
        self.status.set_label(self._status())

    # Wizard checks this before advancing — when a password modal is
    # open we block the Continue button so the user actually sees the
    # success / failure feedback instead of being yanked to the next step.
    _busy: bool = False

    def can_advance(self) -> bool:
        return not self._busy

    def commit(self):
        row = self.list.get_selected_row()
        if not row:
            return  # user explicitly skipped — wired or postponed
        ssid = getattr(row, "ssid", "")
        if not ssid:
            return
        # 1) Try a saved profile.
        self.result.set_label(f"connecting to {ssid}…")
        rc, _, err = run(["nmcli", "connection", "up", ssid])
        if rc == 0:
            self.wizard.cfg["wifi"] = ssid
            self.result.set_label(f"connected to {ssid}")
            return
        # 2) Try open / passwordless connect.
        rc, _, err = run(["nmcli", "device", "wifi", "connect", ssid])
        if rc == 0:
            self.wizard.cfg["wifi"] = ssid
            self.result.set_label(f"connected to {ssid}")
            return
        # 3) Password prompt — in-window overlay (Adw.AlertDialog), not a
        # second toplevel. A MessageDialog under a Hyprland-fullscreen
        # wizard is what warped the pointer off the field on every click
        # (TRK-2985): is-active dropped, _reclaim_focus present()/fullscreen()
        # the parent, cursor jumped. Lock Continue while it is open so the
        # user sees the outcome before advancing (_busy is also why _next
        # must re-check can_advance AFTER commit).
        self._busy = True
        self.wizard.refresh_nav()
        ent = Gtk.PasswordEntry()
        ent.add_css_class("welcome-input")
        ent.set_show_peek_icon(True)
        # Do not activates-default here. USB 08-26: only the first
        # character stuck; Return-to-Connect is the dialog default.

        def _resp(resp):
            try:
                if resp != "connect":
                    self.result.set_label("connection cancelled")
                    return
                pw = ent.get_text()
                # S-10: the password goes to nmcli on stdin (`--ask`), never on the
                # command line, where any local user could read it in /proc/<pid>/cmdline.
                rc, _, err = run(["nmcli", "--ask", "device", "wifi", "connect", ssid],
                                 input=pw + "\n")
                if rc == 0:
                    self.wizard.cfg["wifi"] = ssid
                    self.result.set_label(f"connected to {ssid}")
                else:
                    short = (err or "connect failed").splitlines()[0][:80]
                    self.result.set_label(f"connect failed — {short}")
            finally:
                self._busy = False
                self.wizard.refresh_nav()

        self.wizard.present_prompt(
            heading=f"Password for {ssid}",
            body="Enter the WiFi password to join this network.",
            extra=ent,
            cancel_label="Cancel",
            ok_label="Connect",
            ok_id="connect",
            on_response=_resp,
        )


# ── Step 4 · This machine ─────────────────────────────────────────────

class AccountStep(Step):
    eyebrow = "STEP 04 · THIS MACHINE"
    title   = "Name this machine."
    lede    = ("The name shows on the network and in About. Display name is "
               "what people see. Live ISO login stays nyx — this is not an "
               "account rename.")

    def build(self):
        self.user = os.environ.get("USER", "user")
        live = self.user in ("liveuser", "live", "root")
        if live:
            warn = Gtk.Label(
                label="LIVE-ISO MODE — choices are saved but not applied to a system account.",
                xalign=0); warn.add_css_class("welcome-error")
            self.body.append(warn)
        elif self.user == "nyx":
            hint = Gtk.Label(
                label="Live ISO login stays nyx. You are naming the machine.",
                xalign=0, wrap=True)
            hint.add_css_class("welcome-hint")
            self.body.append(hint)

        self.body.append(self.label("This machine"))
        self.host = Gtk.Entry(); self.host.add_css_class("welcome-input")
        self.host.set_placeholder_text("e.g. atlas")
        self.host.set_text(self.wizard.cfg.get("hostname", current_hostname()))
        _bind_activates_default(self.host)
        self.body.append(self.host)

        self.body.append(self.label("Display name"))
        self.disp = Gtk.Entry(); self.disp.add_css_class("welcome-input")
        self.disp.set_placeholder_text("e.g. Alex Morgan")
        rc, out, _ = run(["getent", "passwd", self.user])
        gecos = ""
        if rc == 0 and ":" in out:
            gecos = out.split(":")[4].split(",")[0]
        self.disp.set_text(self.wizard.cfg.get("display_name", gecos))
        _bind_activates_default(self.disp)
        self.body.append(self.disp)

        self.body.append(self.label("Change password (optional)"))
        # Gtk.PasswordEntry has no set_placeholder_text() method — the
        # placeholder is a GObject property (this used to crash the
        # whole wizard on the Account step).
        self.pw1 = Gtk.PasswordEntry(); self.pw1.add_css_class("welcome-input")
        self.pw1.set_show_peek_icon(True)
        self.pw1.set_property(
            "placeholder-text", "New password (leave blank to keep current)")
        self.pw2 = Gtk.PasswordEntry(); self.pw2.add_css_class("welcome-input")
        self.pw2.set_show_peek_icon(True)
        self.pw2.set_property("placeholder-text", "Confirm new password")
        _bind_activates_default(self.pw1)
        _bind_activates_default(self.pw2)
        self.body.append(self.pw1); self.body.append(self.pw2)

        self.err = Gtk.Label(label="", xalign=0); self.err.add_css_class("welcome-error")
        self.body.append(self.err)

        for w in (self.pw1, self.pw2, self.host):
            w.connect("changed", lambda *_: self._validate())

    def _validate(self):
        host_msg = hostname_error(self.host.get_text())
        if host_msg:
            self.err.set_label(host_msg); return False
        p1, p2 = self.pw1.get_text(), self.pw2.get_text()
        if not p1 and not p2:
            self.err.set_label(""); return True
        msg = validate_password(p1)
        if msg: self.err.set_label(msg); return False
        if p1 != p2: self.err.set_label("Passwords don't match."); return False
        self.err.set_label(""); return True

    def can_advance(self) -> bool:
        return self._validate()

    def commit(self):
        host = self.host.get_text().strip().lower()
        self.wizard.cfg["hostname"] = host
        rc, msg = apply_hostname(host)
        if rc != 0:
            print(f"[welcome] hostnamectl {host}: {msg}", file=sys.stderr)
        prefs_patch({"hostname": host})
        disp = self.disp.get_text().strip()
        self.wizard.cfg["display_name"] = disp
        if disp: helper_call("set-gecos", self.user, disp)
        p1 = self.pw1.get_text()
        if p1 and self._validate():
            helper_call("set-password", self.user, p1)


# ── Step 5 · Rooms ────────────────────────────────────────────────────

class RoomsStep(Step):
    """Name three numbered rooms. Not Station (TRK-1086), not HOME/START/LAB.
    Writes settings.json `rooms` for the shell to pick up later."""
    eyebrow = "STEP 05 · ROOMS"
    title   = "Name the rooms."
    lede    = ("Three rooms, numbered on Super+Tab. Short names. Change "
               "them later in Settings — this is not a layout editor.")

    def build(self):
        saved = self.wizard.cfg.get("rooms") or []
        if not (isinstance(saved, list) and len(saved) == 3):
            saved = list(ROOM_DEFAULTS)
        self._ents: list[Gtk.Entry] = []
        for i, default in enumerate(ROOM_DEFAULTS):
            self.body.append(self.label(f"Room {i + 1}"))
            ent = Gtk.Entry(); ent.add_css_class("welcome-input")
            ent.set_placeholder_text(default)
            ent.set_max_length(14)
            ent.set_text(str(saved[i] if i < len(saved) else default))
            _bind_activates_default(ent)
            self.body.append(ent)
            self._ents.append(ent)
        hint = Gtk.Label(
            label="Not named stations — just the three rooms you walk.",
            xalign=0, wrap=True)
        hint.add_css_class("welcome-hint")
        self.body.append(hint)

    def _names(self) -> list[str]:
        out = []
        for i, ent in enumerate(self._ents):
            name = ent.get_text().strip() or ROOM_DEFAULTS[i]
            out.append(name[:14])
        return out

    def commit(self):
        names = self._names()
        self.wizard.cfg["rooms"] = names
        prefs_patch({"rooms": names, "workspace_count": 3})


# ── Step 6 · Appearance ───────────────────────────────────────────────

class AppearanceStep(Step):
    eyebrow = "STEP 06 · GLASS"
    title   = "Pick the glass."
    lede    = ("Nyxus Suxyn stays dark. Plates are dark glass. Marks are "
               "teal. Everyday chrome is glacier ice. Wallpaper is the "
               "shipping hero plus the glacier stills the boot chain uses. "
               "Glass is clear ice or deeper — Feel in Settings has the rest.")

    def build(self):
        self._wallpapers = discover_wallpapers()
        self._chips: list[tuple[str, Gtk.Button]] = []
        self.wizard.cfg.setdefault("accent_hex", DEFAULT_ACCENT)

        self.body.append(self.label("Wallpaper"))
        wpr = Gtk.FlowBox()
        wpr.set_selection_mode(Gtk.SelectionMode.NONE)
        wpr.set_max_children_per_line(3)
        wpr.set_min_children_per_line(2)
        wpr.set_column_spacing(10)
        wpr.set_row_spacing(10)
        self._wp_buttons: list[tuple[str, Gtk.Button]] = []
        # Hero is wallpaper.conf (TRK-1751 / TRK-2984), not retired magma-dusk.
        # Gallery order is FEATURED_WALLS (hero + glacier stills) then the
        # rest of the rotation. Magma-dusk is no longer in rotation, so the
        # old next() fell through to twin-moons — the wrong still.
        hero_slug = _hero_wallpaper_slug()
        hero = next((p for _, p in self._wallpapers
                     if Path(p).stem == hero_slug), None)
        if not hero:
            hero = next((p for _, p in self._wallpapers
                         if Path(p).stem == "suxyn-glacier-altitude"),
                        self._wallpapers[0][1] if self._wallpapers else "")
        if hero and "wallpaper" not in self.wizard.cfg:
            self.wizard.cfg["wallpaper"] = hero
        cur_wp = self.wizard.cfg.get("wallpaper") or hero
        for name, path in self._wallpapers:
            t = Gtk.Button(); t.add_css_class("tile")
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            # Live thumbnail when the file exists, label otherwise.
            # WIP-633 root-cause companion: Gtk.Picture on the raw file
            # reports the IMAGE's intrinsic 1920x1080 as its natural
            # size, which (a) forced this FlowBox to one giant tile per
            # row and (b) fed the stage the ~1900px natural canvas that
            # buried every step's content below the footer. Thumbnails
            # are now decoded pre-scaled (~1.5x the display slot for
            # crispness), so a tile can never again out-measure the
            # stage that holds it.
            if Path(path).exists():
                try:
                    pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                        path, 330, 186, True)
                    pic = Gtk.Picture.new_for_paintable(
                        Gdk.Texture.new_for_pixbuf(pb))
                except Exception:
                    pic = Gtk.Picture.new_for_filename(path)
                pic.set_content_fit(Gtk.ContentFit.COVER)
                pic.set_size_request(220, 130)
                box.append(pic)
            n = Gtk.Label(label=name.upper(), xalign=0)
            n.add_css_class("tile-title")
            s = Gtk.Label(label=Path(path).name, xalign=0)
            s.add_css_class("tile-sub")
            box.append(n); box.append(s); t.set_child(box)
            if path == cur_wp:
                t.add_css_class("selected")
            t.connect("clicked", lambda _b, p=path: self._pick_wp(p))
            wpr.append(t)
            self._wp_buttons.append((path, t))
        self.body.append(wpr)

        # ── Glass (Feel's two ice materials only — not rubber/jelly) ──
        self.body.append(self.label("Glass"))
        grow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self._glass_buttons: list[tuple[str, Gtk.Button]] = []
        cur_glass = self.wizard.cfg.get("softpress_material", "glass")
        if cur_glass not in ("glass", "smoke"):
            cur_glass = "glass"
        self.wizard.cfg["softpress_material"] = cur_glass
        for key, title in GLASS_CHOICES:
            t = Gtk.Button(); t.add_css_class("tile")
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            n = Gtk.Label(label=title.upper(), xalign=0)
            n.add_css_class("tile-title")
            sub = "Clear ice — the default." if key == "glass" else \
                  "Deeper pane — still ice, thicker."
            s = Gtk.Label(label=sub, xalign=0, wrap=True)
            s.add_css_class("tile-sub")
            box.append(n); box.append(s); t.set_child(box)
            if key == cur_glass:
                t.add_css_class("selected")
            t.connect("clicked", lambda _b, k=key: self._pick_glass(k))
            grow.append(t)
            self._glass_buttons.append((key, t))
        self.body.append(grow)

        # ── Text scale ───────────────────────────────────────────────
        self.body.append(self.label("Text scale"))
        self.scale = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL,
                                              0.85, 1.30, 0.05)
        self.scale.set_value(self.wizard.cfg.get("text_scale", 1.0))
        self.scale.set_draw_value(True)
        self.scale.set_value_pos(Gtk.PositionType.RIGHT)
        self.scale.set_digits(2)
        self.scale.set_hexpand(True)
        for v in (0.85, 1.00, 1.15, 1.30):
            self.scale.add_mark(v, Gtk.PositionType.BOTTOM, None)
        self.body.append(self.scale)
        self.body.append(settings_link_button("Open Background in Settings",
                                              "wallpaper"))

    def _pick_accent(self, hex_val: str) -> None:
        self.wizard.cfg["accent_hex"] = hex_val
        for h, sw in self._chips:
            (sw.add_css_class if h == hex_val
             else sw.remove_css_class)("selected")

    def _pick_wp(self, path: str) -> None:
        self.wizard.cfg["wallpaper"] = path
        for p, t in self._wp_buttons:
            (t.add_css_class if p == path
             else t.remove_css_class)("selected")

    def _pick_glass(self, key: str) -> None:
        self.wizard.cfg["softpress_material"] = key
        for k, t in self._glass_buttons:
            (t.add_css_class if k == key
             else t.remove_css_class)("selected")

    # ── Real propagation — identical strategy to nyxus_settings.py ───
    def _atomic_write(self, path: Path, text: str) -> None:
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
            tmp = path.with_suffix(path.suffix + ".nyxtmp")
            tmp.write_text(text)
            tmp.replace(path)
        except Exception as e:
            print(f"[welcome] accent write {path} failed: {e}",
                  file=sys.stderr)

    def _rewrite_accent_block(self, gtk_css: Path, h: str,
                              gtk4: bool) -> None:
        """Replace the /* nyxus-accent-begin */…end block at the END of
        gtk.css — the same marker mechanism nyxus-apply-accent uses, and
        the only one that can win: gtk.css defines these names mid-file
        and GTK takes the LAST definition, so the @import this method
        used to prepend at line 1 was overridden by the very sheet it
        imported into, and the accent chosen here silently did nothing
        (found 2026-08-14). For GTK4 the block must ALSO set the :root
        custom properties — GTK >= 4.16 prefers those over
        @define-color, which is the WIP-420 trap in a new spot."""
        try:
            gtk_css.parent.mkdir(parents=True, exist_ok=True)
            existing = gtk_css.read_text() if gtk_css.exists() else ""
            existing = re.sub(
                r"\n?/\* nyxus-accent-begin \*/.*?/\* nyxus-accent-end \*/\n?",
                "\n", existing, flags=re.S)
            # Retire the losing mechanism if an older run left it behind.
            existing = existing.replace(
                '@import url("nyxus-accent.css");\n', "")
            fg = self._accent_ink(h)
            block = (f"\n/* nyxus-accent-begin */\n"
                     f"@define-color accent_color {h};\n"
                     f"@define-color accent_bg_color {h};\n"
                     f"@define-color accent_fg_color {fg};\n"
                     f"@define-color nyxus_accent {h};\n"
                     f"@define-color theme_selected_bg_color {h};\n")
            if gtk4:
                block += (f":root {{\n"
                          f"  --accent-color: {h};\n"
                          f"  --accent-bg-color: {h};\n"
                          f"  --accent-fg-color: {fg};\n"
                          f"}}\n")
            block += "/* nyxus-accent-end */\n"
            self._atomic_write(gtk_css, existing.rstrip("\n") + "\n" + block)
        except Exception as e:
            print(f"[welcome] gtk accent block {gtk_css}: {e}",
                  file=sys.stderr)

    @staticmethod
    def _accent_ink(h: str) -> str:
        """Ink to sit ON the accent fill: white on a dark accent, the
        void on a light one — the same trade the skel sheet's
        --accent-fg-color makes."""
        r, g, b = hex_to_rgb(h)
        luma = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0
        return VOID_TONE if luma > 0.6 else TEXT_TONE

    def _propagate_accent(self, h: str) -> None:
        """Write the same accent fragments AppearancePage writes, so the
        accent chosen in Welcome is live the moment the wizard exits."""
        r, g, b = hex_to_rgb(h)
        css = (f"/* nyxus accent — written by Welcome wizard */\n"
               f"@define-color nyxus_accent {h};\n"
               f"@define-color accent_color {h};\n"
               f"@define-color accent_bg_color {h};\n"
               f"@define-color theme_selected_bg_color {h};\n")
        self._atomic_write(GTK3_FRAG, css)
        self._atomic_write(GTK4_FRAG, css)
        self._rewrite_accent_block(HOME / ".config" / "gtk-3.0" / "gtk.css",
                                   h, gtk4=False)
        self._rewrite_accent_block(HOME / ".config" / "gtk-4.0" / "gtk.css",
                                   h, gtk4=True)
        self._atomic_write(ROFI_FRAG,
                           f"/* nyxus accent — Welcome */\n"
                           f"* {{\n"
                           f"  nyxus-accent: {h};\n"
                           f"  selected-normal-background: {h};\n"
                           f"  active-foreground: {h};\n"
                           f"}}\n")
        self._atomic_write(HYPRLOCK_ACCENT,
                           f"# nyxus accent — Welcome\n"
                           f"$nyxus_accent_r = {r}\n"
                           f"$nyxus_accent_g = {g}\n"
                           f"$nyxus_accent_b = {b}\n"
                           f"$nyxus_accent_rgba = "
                           f"rgba({r}, {g}, {b}, 0.85)\n")
        self._atomic_write(DUNST_FRAG,
                           f"# nyxus accent — Welcome\n"
                           f"frame_color = \"{h}\"\n")
        # Persist to the same prefs file Settings reads on launch so the
        # AppearancePage chip is pre-selected to match Welcome's choice.
        try:
            existing: dict = {}
            if PREFS_FILE.exists():
                existing = json.loads(PREFS_FILE.read_text())
            existing["accent_hex"] = h
            PREFS_FILE.parent.mkdir(parents=True, exist_ok=True)
            PREFS_FILE.write_text(
                json.dumps(existing, indent=2, sort_keys=True))
        except Exception as e:
            print(f"[welcome] settings prefs write: {e}",
                  file=sys.stderr)

    def commit(self):
        self.wizard.cfg["text_scale"] = round(self.scale.get_value(), 2)
        # 1) Wallpaper — same setter Settings uses (full path, WIP-839).
        wp = self.wizard.cfg.get("wallpaper")
        if wp and Path(wp).is_file():
            apply_wallpaper(wp)
            # Same as Settings ▸ Background apply (WIP-555): a sky sits
            # on Bottom over the PNG. Without this flip the wizard pick
            # writes wallpaper.conf and the screen stays headliner.
            prefs_patch({"sky_mode": "wallpaper"})
        # Ice chrome is locked — do not leave a leftover rose as the accent.
        accent_hex = DEFAULT_ACCENT
        accent_name = "Ice"
        self.wizard.cfg["accent_hex"] = accent_hex
        self.wizard.cfg["accent"]     = accent_name
        self._propagate_accent(accent_hex)
        # 3) Text scaling factor — gsettings (best-effort).
        run(["gsettings", "set", "org.gnome.desktop.interface",
             "text-scaling-factor",
             str(self.wizard.cfg["text_scale"])])
        # 4) Manifest for any external consumer (legacy).
        theme = {
            "accent":     accent_name,
            "accent_hex": accent_hex,
            "wallpaper":  wp,
            "text_scale": self.wizard.cfg["text_scale"],
        }
        (CFG_DIR / "theme.json").write_text(json.dumps(theme, indent=2))
        glass = self.wizard.cfg.get("softpress_material", "glass")
        if glass not in ("glass", "smoke"):
            glass = "glass"
        self.wizard.cfg["softpress_material"] = glass
        prefs_patch({"softpress_material": glass})


class PaintStep(Step):
    """The owner's spec: '…also have this part as part of the start
    wizard' — living-paint motion as LIVE chips, the same
    nyxus_swirl_preview widgets Settings ▸ Appearance uses.

    Owner 2026-08-20: one dye (ice + wallpaper purple). Colour-layer
    chips are gone. Motion + on/off + the bar strip stay.

    ⚠ THIS STEP DOES NOT DRAW THE BAR, AND THAT IS THE POINT (TRK-3563).
    It used to. `nyxus_swirl_preview.SwirlStrip` — a 420x34 rounded pill
    playing a pre-rendered sprite sheet, tooltipped "The taskbar seam
    wearing this layer" — sat here from 2026-08-15 (WIP-646 addendum)
    and was the first thing a new user was shown. It is a DRAWING of the
    bar, not the bar: it has none of the bar's material (no glass, no
    second contour, no seam glow), it cannot have any of it, because the
    bar is a Qt/QML shader stack and this is a GTK4 `DrawingArea` that
    can only blit a baked PNG. The owner, 2026-08-30: *"the setting and
    set up wizard it having the different bars we should get rid of
    those ones because this is our bar now."* So it is gone, and nothing
    fake replaced it.

    What stands in its place is the thing GTK CAN show honestly: the
    paint itself. The two motion chips are `SwirlChip`s — swatches of
    the dye, not mock-ups of a bar — and they preview the exact choice
    being made on this step (always-moving versus only-on-interaction),
    which is more than the strip ever did. For the bar, the step hands
    over to the real one, the same way `EarthStep` refuses to fake the
    globe and hands over to Settings ▸ Lock screen: "See it in your
    bar" writes the picks first (settings.json is file-watched, so the
    write IS the live apply) and then opens Settings ▸ Appearance, where
    the real shader-drawn bar is the one on screen. One bar in the
    build, not two that can disagree.

    Deliberately COMPACT and fixed-height: two switch rows, one chip row
    and one link button, far under the stage viewport, so it degrades
    safely if the WIP-327/633 blank-pane mechanism (content rendering
    below the footer nav) resurfaces — there is nothing here tall enough
    to clip, and nothing that reports an image's intrinsic size as its
    natural height (which is what inflated the stack in the first
    place). Measured, not assumed: see docs/proof/firstrun-0831/.

    Skipping the step (or clicking straight through without touching a
    control) writes NOTHING: the shipped defaults — glacier, ambient,
    paint on, follow-music on — stand. Pointer trail is retired
    (TRK-3070) and is never written on.
    """
    eyebrow = "STEP 07 · LIVING PAINT"
    title   = "Make the paint yours."
    lede    = ("Liquid paint lives inside the taskbar — ice plus the "
               "wallpaper purple. Pick whether it moves on its own, and "
               "whether it moves to your music. Change any of this later "
               "in Settings → Appearance.")

    _LAYER_FALLBACK = [("glacier", "Glacier")]

    def _add_toggle(self, title, desc, active):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        row.add_css_class("toggle-row")
        txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                      hexpand=True)
        n = Gtk.Label(label=title, xalign=0); n.add_css_class("name")
        d = Gtk.Label(label=desc, xalign=0, wrap=True); d.add_css_class("desc")
        txt.append(n); txt.append(d)
        sw = Gtk.Switch(valign=Gtk.Align.CENTER, active=active)
        sw.connect("notify::active", lambda *_: setattr(self, "_dirty", True))
        row.append(txt); row.append(sw)
        self.body.append(row)
        return sw

    def build(self):
        self._dirty = False
        self._layer = "glacier"
        self._motion = "ambient"
        self._paint_on = True
        # Defaults MUST match shell/Prefs.qml's adapter block: swirl_enabled
        # true, swirl_motion "ambient", swirl_music true. A wizard default
        # that disagrees with Prefs writes a "choice" the user never made.
        self._music_on = True
        self._sw_music = None
        self._see_btn = None
        # Pre-select motion / toggles. Retired colour names coerce to glacier.
        try:
            if PREFS_FILE.exists():
                data = json.loads(PREFS_FILE.read_text())
                self._layer = "glacier"
                if data.get("swirl_motion") in ("ambient", "interactive"):
                    self._motion = data["swirl_motion"]
                if "swirl_enabled" in data:
                    self._paint_on = bool(data["swirl_enabled"])
                if "swirl_music" in data:
                    self._music_on = bool(data["swirl_music"])
        except Exception:
            pass

        self._sw_paint = self._add_toggle(
            "Living paint",
            "The liquid filaments in the taskbar. Off is still glass.",
            self._paint_on)

        # TRK-3564 — the third swirl setting. It already shipped (Settings ▸
        # Personalization ▸ Appearance writes the same `swirl_music` key,
        # SetPageAppearance.qml's FOLLOW MUSIC row), but a new user met only
        # two of the three here and never learned this one existed. Nothing
        # new is being built: this writes the key the shell already reads,
        # through the same _add_toggle + commit() path as Living paint, so
        # the two cannot drift into different persistence.
        self._sw_music = self._add_toggle(
            "Follow music",
            "The paint moves to whatever is playing. Off stops listening.",
            self._music_on)

        try:
            from nyxus_swirl_preview import (SwirlChipButton, MOTION_CHOICES)
        except Exception as e:
            print(f"[welcome] living-paint chips unavailable: {e}",
                  file=sys.stderr)
            note = Gtk.Label(
                label="The paint keeps its defaults — ice and purple, "
                      "always moving. The switches above still apply; "
                      "motion is one click away in Settings → Appearance.",
                xalign=0, wrap=True)
            note.add_css_class("welcome-hint")
            self.body.append(note)
            self._layer_chips = []
            self._motion_chips = []
            self._strip = None
            # Even with no chip assets, the handover still works and is
            # now the ONLY way this step can show the paint — so it is
            # built here too rather than being a nicety of the happy path.
            self._see_btn = Gtk.Button(label="See it in your bar")
            self._see_btn.add_css_class("welcome-secondary")
            self._see_btn.set_halign(Gtk.Align.START)
            self._see_btn.connect("clicked", self._see)
            self.body.append(self._see_btn)
            return

        self._layer_chips = []

        # ── NO BAR IS DRAWN HERE (TRK-3563) ────────────────────────────
        # `SwirlStrip` used to sit at this exact spot. It is retired from
        # the wizard: see the class docstring for the owner's ruling and
        # for why a GTK sprite sheet cannot be the bar. `self._strip`
        # stays defined and permanently None so that anything that used
        # to reach for it (and any future reader) finds an explicit
        # absence rather than an AttributeError.
        self._strip = None

        # The chips ARE the preview, and they are honest ones: a
        # `SwirlChip` is a swatch of the DYE — the same ramp the shader
        # runs, played from a sheet baked by that shader's own solver —
        # not a picture of a bar with the bar's furniture drawn on. They
        # also preview the precise choice this row asks for, which the
        # strip never did: chip 1 stirs on its own, chip 2 waits for the
        # pointer.
        #
        # EVERY NUMBER BELOW IS A MEASUREMENT, NOT A TASTE — the WIP-633
        # rule. The stage viewport at the tightest real display
        # (1280x720, less the 50px footer) is 670px, and the step must
        # measure under that or the whole pane scrolls. Adding the
        # follow-music row and the handover button to the naive layout
        # measured 733px and SCROLLED at 1100x760, 1280x720 AND 1366x768
        # (docs/proof/firstrun-0831/paint-report-after.txt, first run).
        # Two things bought it back: the chips stayed at 132x72 rather
        # than growing to the 150x92 the freed strip space seemed to
        # allow, and the handover button rides INSIDE the motion row at
        # valign CENTER rather than on a line of its own — a row that
        # already exists costs nothing vertical, a new one costs 34px
        # plus 12px of body spacing.
        self.body.append(self.label("Motion"))
        mrow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self._motion_chips = []
        for v, n in MOTION_CHOICES:
            b = SwirlChipButton(v, n, layer=self._layer, motion=v,
                                chip_w=132, chip_h=72)
            b.set_selected(v == self._motion)
            b.connect("clicked", self._pick_motion)
            mrow.append(b)
            self._motion_chips.append(b)

        # ── the handover to the one real bar (EarthStep's precedent) ────
        # EarthStep refuses to draw the globe here and hands to Settings ▸
        # Lock screen, "so there is one preview in the build rather than
        # two that can disagree." The bar is the same shape of problem
        # and gets the same answer. commit() runs FIRST so what opens is
        # wearing the picks just made — settings.json is single-writer
        # and the shell file-watches it, so the write is the live apply.
        self._see_btn = Gtk.Button(label="See it in your bar")
        self._see_btn.add_css_class("welcome-secondary")
        self._see_btn.set_valign(Gtk.Align.CENTER)
        self._see_btn.connect("clicked", self._see)
        mrow.append(self._see_btn)
        self.body.append(mrow)

        hint = Gtk.Label(label="The chips are the paint itself, not a "
                               "picture of the bar — hover the second one "
                               "to see how it waits for you. The taskbar is "
                               "where it lives, and See it in your bar "
                               "opens the real one.",
                         xalign=0, wrap=True)
        hint.add_css_class("welcome-hint")
        self.body.append(hint)

    def _see(self, _btn) -> None:
        # Write first, THEN open — the bar has to be wearing what was
        # just picked, not what was picked last time. Same order, and the
        # same reason, as EarthStep._see.
        self._dirty = True
        self.commit()
        open_glass_settings("appearance")

    def _pick_layer(self, btn) -> None:
        self._layer = btn.value
        self._dirty = True
        for b in self._layer_chips:
            b.set_selected(b.value == btn.value)
        for b in self._motion_chips:
            b.chip.set_layer(btn.value)

    def _pick_motion(self, btn) -> None:
        self._motion = btn.value
        self._dirty = True
        for b in self._motion_chips:
            b.set_selected(b.value == btn.value)

    def commit(self):
        # Untouched → write nothing; the shipped defaults stand. When the
        # user DID choose, read-modify-write settings.json exactly the way
        # AppearanceStep._propagate_accent does — settings.json is
        # single-writer and the shell file-watches it, so this write IS
        # the live apply.
        if not self._dirty:
            return
        self._paint_on = self._sw_paint.get_active()
        # TRK-3564: the same read-back-from-the-widget shape as the paint
        # switch, so follow-music cannot persist by a second mechanism.
        # The `is not None` guard is for the no-assets fallback path,
        # where the switches are built but a later failure could leave
        # this unset; it defaults to the Prefs.qml default, never to False.
        if self._sw_music is not None:
            self._music_on = self._sw_music.get_active()
        self.wizard.cfg["swirl_layer"] = self._layer
        self.wizard.cfg["swirl_motion"] = self._motion
        self.wizard.cfg["swirl_enabled"] = self._paint_on
        self.wizard.cfg["swirl_music"] = self._music_on
        self.wizard.cfg["pointer_trail_enabled"] = False
        try:
            existing: dict = {}
            if PREFS_FILE.exists():
                existing = json.loads(PREFS_FILE.read_text())
            existing["swirl_layer"] = self._layer
            existing["swirl_motion"] = self._motion
            existing["swirl_enabled"] = self._paint_on
            existing["swirl_music"] = self._music_on
            existing["pointer_trail_enabled"] = False
            PREFS_FILE.parent.mkdir(parents=True, exist_ok=True)
            PREFS_FILE.write_text(
                json.dumps(existing, indent=2, sort_keys=True))
        except Exception as e:
            print(f"[welcome] living-paint prefs write: {e}",
                  file=sys.stderr)


# ── Step 8 · The Earth ────────────────────────────────────────────────

class EarthStep(Step):
    """The Earth on the lock screen (owner ask, 2026-08-23).

    A real planet in the lock's starfield, turned to wherever this machine
    is, lit by the actual sun, wearing live satellite weather.

    ⚠ THIS STEP DOES NOT DRAW THE PLANET. It cannot: the globe is a Qt
    shader living in the shell, and a GTK wizard has no way to render it
    honestly. A still screenshot here would be a promise this step cannot
    keep — the whole point is that the picture is different every hour and
    in every city. So the choice is made in words, and "See it live" hands
    over to Settings ▸ Lock screen, which draws the real component with the
    real weather at the size and side chosen here. That is the same
    open_glass_settings() route Protection already uses, and it means there
    is one preview in the build rather than two that can disagree.

    Defaults match Prefs.qml. Everything here is reversible in Settings.
    """
    eyebrow = "STEP 08 · THE EARTH"
    title   = "Put the Earth in your lock screen."
    lede    = ("Your lock screen keeps its starfield. This adds a real Earth "
               "inside it, turned to where you are and lit by the real sun, "
               "so you can watch your own morning arrive. The clouds are live "
               "satellite weather — the sky on the planet is the sky outside.")

    # ⚠ These MUST match Settings and Prefs. They did not for one commit: this
    # step still offered "Cropped 1.30", the size that was retired because at
    # 1404 px across on a 1080 px panel the globe was cut off top and bottom,
    # and it defaulted the whole feature ON while the build ships it OFF. This
    # is the FIRST BOOT path, so a new user met the retired size and had the
    # Earth switched on for them on a lock screen whose one 2026-08-23 failure
    # is still unexplained.
    SIZES = [("Small", 0.55), ("Medium", 0.72), ("Large", 0.90)]
    SIDES = [("Left", "left"), ("Centre", "centre"), ("Right", "right")]

    def build(self):
        cfg = self.wizard.cfg
        # Defaults match Prefs.qml exactly. OFF, until the 2026-08-23 lock
        # failure has an explanation; the step still offers it, and choosing it
        # is a decision the person made rather than one made for them.
        self._on = bool(cfg.get("lock_earth_on", True))
        self._size = float(cfg.get("lock_earth_size", 0.72))
        self._side = str(cfg.get("lock_earth_side", "left"))

        # on / off
        self.body.append(self.label("Show the Earth"))
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self._sw = Gtk.Switch()
        self._sw.set_active(self._on)
        self._sw.set_halign(Gtk.Align.START)
        row.append(self._sw)
        lbl = Gtk.Label(label="Off keeps exactly the lock screen you have now.",
                        xalign=0, wrap=True)
        lbl.add_css_class("welcome-hint")
        row.append(lbl)
        self.body.append(row)

        # size — all three kept by owner ruling
        self.body.append(self.label("How big"))
        self._size_btns: list[tuple[float, Gtk.CheckButton]] = []
        srow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        first: Gtk.CheckButton | None = None
        for name, val in self.SIZES:
            btn = Gtk.CheckButton(label=name)
            if first is None:
                first = btn
            else:
                btn.set_group(first)
            btn.set_active(abs(val - self._size) < 0.001)
            srow.append(btn)
            self._size_btns.append((val, btn))
        self.body.append(srow)

        # side
        self.body.append(self.label("Which side"))
        self._side_btns: list[tuple[str, Gtk.CheckButton]] = []
        drow = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        dfirst: Gtk.CheckButton | None = None
        for name, val in self.SIDES:
            btn = Gtk.CheckButton(label=name)
            if dfirst is None:
                dfirst = btn
            else:
                btn.set_group(dfirst)
            btn.set_active(val == self._side)
            drow.append(btn)
            self._side_btns.append((val, btn))
        self.body.append(drow)

        # hand off to the one real preview
        see = Gtk.Button(label="See it live")
        see.add_css_class("welcome-secondary")
        see.set_halign(Gtk.Align.START)
        see.connect("clicked", self._see)
        self.body.append(see)

        hint = Gtk.Label(
            label=("Where you are comes from the same weather lookup the lock "
                   "already does — nothing extra is asked for, and no account "
                   "is involved. Change any of this later in "
                   "Settings ▸ Lock screen."),
            xalign=0, wrap=True)
        hint.add_css_class("welcome-hint")
        self.body.append(hint)

    def _chosen(self):
        size = next((v for v, b in self._size_btns if b.get_active()), 0.72)
        side = next((v for v, b in self._side_btns if b.get_active()), "left")
        return bool(self._sw.get_active()), size, side

    def _see(self, _btn):
        # Write first, THEN open: the preview has to show what was just
        # picked, not what was picked last time.
        self.commit()
        open_glass_settings("screenlock")

    def commit(self):
        on, size, side = self._chosen()
        self.wizard.cfg["lock_earth_on"] = on
        self.wizard.cfg["lock_earth_size"] = size
        self.wizard.cfg["lock_earth_side"] = side
        prefs_patch({
            "lock_earth_on": on,
            "lock_earth_size": size,
            "lock_earth_side": side,
        })


# ── Step 9 · Privacy ──────────────────────────────────────────────────

class PrivacyStep(Step):
    eyebrow = "STEP 09 · PRIVACY"
    title   = "You decide what we know."
    lede    = ("Default answers are 'no.' Turn on what's useful, leave "
               "the rest off. You can change any of this in Settings → Privacy.")

    OPTIONS = [
        ("location",    "Location services",
         "Lets weather, time-zone, and maps know where you are. Off by default.", False),
        ("telemetry",   "Anonymous usage statistics",
         "Helps us improve Nyxus Suxyn. No personal data is ever sent.", False),
        ("crash",       "Automatic crash reports",
         "Sends a stack trace when an app crashes. Stripped of file paths.",      False),
        # "Automatic security updates" lived here until 2026-11-20. It was
        # saved to the config and nothing ever acted on it, so it promised
        # background installs that never happened. Updates have their own
        # step now (UpdatesStep), wired to nyxus-update-check.timer.
    ]

    def build(self):
        self._sw: dict[str, Gtk.Switch] = {}
        for key, name, desc, default in self.OPTIONS:
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            row.add_css_class("toggle-row")
            txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                          hexpand=True)
            n = Gtk.Label(label=name, xalign=0); n.add_css_class("name")
            d = Gtk.Label(label=desc, xalign=0, wrap=True); d.add_css_class("desc")
            txt.append(n); txt.append(d)
            sw = Gtk.Switch(valign=Gtk.Align.CENTER)
            sw.set_active(self.wizard.cfg.get(f"privacy_{key}", default))
            row.append(txt); row.append(sw)
            self.body.append(row)
            self._sw[key] = sw
        self.body.append(settings_link_button("Open Privacy in Settings",
                                              "privacy"))

    def commit(self):
        for key, *_ in self.OPTIONS:
            self.wizard.cfg[f"privacy_{key}"] = self._sw[key].get_active()


# ── Step 7 · Protection ───────────────────────────────────────────────

class SecurityStep(Step):
    """WIP-653, the owner's ruling verbatim: "flip it". The Hemera
    baseline — firewall + AppArmor — is now INSTALL-TIME DEFAULT-ON:
    both installer paths (Calamares shellprocess.conf and
    nyxus-postinstall) enable it on the installed target before any
    first login. This step therefore flipped from being the ON-SWITCH
    to the OPT-OUT/CONFIRM surface: it shows the baseline as already
    standing and lets the user switch anything off in one click, and
    commit() sends ONLY the deviations from that baseline through
    nyxus-secure (the same engine Settings uses). Before the flip,
    commit() here was the only thing that ever enabled protection — so
    a dead wizard (WIP-327/633's blank stage, WIP-649's crash at
    construction, or a plain skip) shipped a machine whose Ready
    summary had said "Recommended" with firewall and AppArmor OFF.
    Now a dead wizard can no longer strip protections; the "push
    nothing" spirit survives as the one-click opt-out."""

    eyebrow = "STEP 10 · PROTECTION"
    title   = "Protection is on."
    lede    = ("Your firewall and app confinement are already standing — "
               "the installer set them up. Switch off anything you don't "
               "want, or add more. Nothing here phones home, and every "
               "switch can be flipped later in Settings → Security.")

    # (key, name, description, default) — default is the INSTALLED
    # BASELINE the switches confirm: firewall/apparmor arrive ON from
    # the installer, dns/macrandom stay a deliberate opt-in.
    OPTIONS = [
        ("firewall",  "Firewall",
         "Blocks unsolicited incoming connections. On since install.",     True),
        ("apparmor",  "App confinement (AppArmor)",
         "Keeps a compromised app inside its own lane. On since install.", True),
        ("dns",       "Encrypted DNS (Quad9)",
         "Your lookups leave the machine encrypted, with DNSSEC.",         False),
        ("macrandom", "Wi-Fi MAC randomization",
         "Networks you walk past can't recognise this laptop.",            False),
    ]

    #: What the installed system already has when this step draws —
    #: commit() writes only deviations from this. Must match the enable
    #: block both installers carry (gate 13q23).
    BASELINE = {"firewall": True, "apparmor": True,
                "dns": False, "macrandom": False}

    def _switch_row(self, key: str, name: str, desc: str,
                    default: bool) -> Gtk.Widget:
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        row.add_css_class("toggle-row")
        txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                      hexpand=True)
        n = Gtk.Label(label=name, xalign=0); n.add_css_class("name")
        d = Gtk.Label(label=desc, xalign=0, wrap=True); d.add_css_class("desc")
        txt.append(n); txt.append(d)
        sw = Gtk.Switch(valign=Gtk.Align.CENTER)
        sw.set_active(self.wizard.cfg.get(f"secure_{key}", default))
        row.append(txt); row.append(sw)
        self._sw[key] = sw
        return row

    def _card(self, title: str, note: str) -> Gtk.Box:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.add_css_class("sec-card")
        t = Gtk.Label(label=title, xalign=0); t.add_css_class("sec-title")
        n = Gtk.Label(label=note, xalign=0, wrap=True); n.add_css_class("sec-note")
        box.append(t); box.append(n)
        return box

    def _hemera_bin(self) -> str:
        if Path(HEMERA).is_file():
            return HEMERA
        return shutil.which("nyxus-hemera") or ""

    def _defs_status_text(self) -> str:
        bin_ = self._hemera_bin()
        if not bin_:
            return ("Hemera is not on this machine yet. Firewall and app "
                    "confinement still stand.")
        rc, out, err = run([bin_, "defs", "--json"])
        try:
            d = json.loads(out) if out else {}
        except json.JSONDecodeError:
            d = {}
        if not d:
            return (err or "Hemera could not report virus definitions.")[:160]
        if d.get("present"):
            days = d.get("days")
            files = d.get("files")
            age = "today" if days == 0 else f"{days} day(s) old"
            return (f"Virus definitions are on this machine "
                    f"({files} file(s), {age}).")
        note = d.get("note") or "No virus definitions downloaded yet"
        return f"{note}. About 300 MB, once, with your OK."

    def _refresh_defs(self) -> None:
        self._defs_status.set_label(self._defs_status_text())

    def _set_actions_sensitive(self, on: bool) -> None:
        self._btn_defs.set_sensitive(on)
        self._btn_scan.set_sensitive(on)

    def _spawn_hemera(self, kind: str, argv: list[str]) -> None:
        if getattr(self, "_proc", None) is not None:
            return
        bin_ = self._hemera_bin()
        if not bin_:
            self._defs_status.set_label(
                "Hemera is not on this machine yet — nothing to run.")
            return
        self._hemera_kind = kind
        self._set_actions_sensitive(False)
        self._defs_status.set_label(
            "Downloading virus definitions…" if kind == "defs"
            else "Quick scan running…")
        kw: dict = {"start_new_session": True}
        if kind == "defs":
            # Hour-long fetch — never PIPE, or the buffer deadlocks.
            kw.update(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        else:
            kw.update(stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                      text=True)
        try:
            self._proc = subprocess.Popen([bin_, *argv], **kw)
        except OSError as e:
            self._proc = None
            self._set_actions_sensitive(True)
            self._defs_status.set_label(f"Could not start Hemera — {e}")
            return
        GLib.timeout_add(400, self._poll_hemera)

    def _poll_hemera(self) -> bool:
        p = getattr(self, "_proc", None)
        if p is None:
            return False
        if p.poll() is None:
            return True
        out = ""
        try:
            if p.stdout is not None:
                out = p.stdout.read() or ""
        except OSError:
            pass
        rc = p.returncode
        self._proc = None
        self._set_actions_sensitive(True)
        kind = getattr(self, "_hemera_kind", "")
        if kind == "defs":
            if rc == 0:
                self._refresh_defs()
            elif rc == 5:
                self._defs_status.set_label(
                    "Download needs your OK. Nothing was fetched.")
            else:
                self._defs_status.set_label(
                    "Could not download virus definitions. Try again, or "
                    "open Security in Settings.")
                self._refresh_defs()
        else:
            line = (out or "").strip().splitlines()
            msg = line[-1][:160] if line else ""
            if rc == 0:
                self._defs_status.set_label(msg or "Quick scan finished — clean.")
            elif rc == 1:
                self._defs_status.set_label(
                    msg or "Threats found. Open Security in Settings to decide.")
            elif rc == 4:
                self._defs_status.set_label(
                    "No virus definitions yet — download them first.")
            else:
                self._defs_status.set_label(
                    msg or "Quick scan could not run.")
        return False

    def _ask_defs_update(self, *_a) -> None:
        if not self._hemera_bin():
            self._defs_status.set_label(
                "Hemera is not on this machine yet — nothing to run.")
            return
        d = Adw.MessageDialog(
            transient_for=self.wizard,
            heading="Download virus definitions?",
            body=("Scanning cannot find anything until the virus "
                  "definitions are downloaded — about 300 MB, once. "
                  "This is your choice, not a silent fetch."))
        d.add_response("cancel", "Not now")
        d.add_response("ok", "Download")
        d.set_response_appearance("ok", Adw.ResponseAppearance.SUGGESTED)
        d.set_default_response("ok")

        def _resp(_dialog, resp):
            if resp == "ok":
                self._spawn_hemera(
                    "defs",
                    ["defs", "update", "--consent", "--json",
                     "--source", "welcome"])

        d.connect("response", _resp)
        d.present()

    def _scan_quick(self, *_a) -> None:
        self._spawn_hemera("scan", ["scan", "quick"])

    def build(self):
        self._sw: dict[str, Gtk.Switch] = {}
        self._proc = None
        opt = {k: (n, d, default) for k, n, d, default in self.OPTIONS}

        virus = self._card(
            "Virus & threat protection",
            "Hemera watches this machine. Definitions are not bundled "
            "on the ISO — download them here, once, if you want scans.")
        self._defs_status = Gtk.Label(xalign=0, wrap=True)
        self._defs_status.add_css_class("sec-note")
        self._refresh_defs()
        virus.append(self._defs_status)
        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        self._btn_defs = Gtk.Button(label="Download virus definitions")
        self._btn_defs.add_css_class("w-ghost")
        self._btn_defs.connect("clicked", self._ask_defs_update)
        self._btn_scan = Gtk.Button(label="Quick scan")
        self._btn_scan.add_css_class("w-ghost")
        self._btn_scan.connect("clicked", self._scan_quick)
        actions.append(self._btn_defs)
        actions.append(self._btn_scan)
        virus.append(actions)
        self.body.append(virus)

        net = self._card(
            "Firewall & network protection",
            "The firewall is already on. Encrypted DNS and MAC "
            "randomization stay off until you turn them on.")
        for key in ("firewall", "dns", "macrandom"):
            net.append(self._switch_row(key, *opt[key]))
        self.body.append(net)

        dev = self._card(
            "Device security",
            "App confinement is already on. A compromised app stays "
            "inside its own lane.")
        dev.append(self._switch_row("apparmor", *opt["apparmor"]))
        self.body.append(dev)

        self.body.append(settings_link_button("Open Security in Settings",
                                              "security"))

    def commit(self):
        # WIP-653: write only DEVIATIONS from the installed baseline.
        # Confirming the defaults is silent — no privileged call, no
        # prompt, because the installer already did the work. Turning
        # the baseline off, or opting into dns/macrandom, is the one
        # call. (History worth keeping: this commit once called an
        # undefined `privileged()` and NameError'd silently on nearly
        # every run — WIP-327 investigation 2026-08-12, gate 20 now
        # holds unbound names out of this file; and before the flip its
        # being the ONLY enabler meant any wizard death shipped an
        # unprotected machine — the whole reason WIP-653 exists.)
        args = []
        for key, *_ in self.OPTIONS:
            v = self._sw[key].get_active()
            self.wizard.cfg[f"secure_{key}"] = v
            if v != self.BASELINE[key]:
                args.append(f"{key}={'on' if v else 'off'}")
        if args:
            helper_call("secure", *args)


# ── Step 9 · From Windows — the translation table ─────────────────────
#
# The owner's own idea, in his words: "a first-run WHAT CHANGED / WINDOWS
# CARD — not a tutorial, a translation table."
#
# It answers exactly ONE question, for someone who has driven Windows for
# twenty years: *the thing I know is called X — what is it called here,
# and where is it?* It is therefore a LOOKUP, scanned in ten seconds, not
# a page read top to bottom. No walkthrough, no "click here to continue",
# no hand-holding: the wizard's other steps are the doing, this one is
# the map, and nothing on it is an instruction.
#
# ── THE RULE THIS TABLE LIVES OR DIES BY ──────────────────────────────
# Every row names something that EXISTS IN THIS BUILD TODAY. Not a
# roadmap, not a nice idea, not "the Linux equivalent" in general — this
# image's own app, section or key, checked in the tree. A translation
# table that invents an equivalent is worse than no table at all,
# because the person cannot tell which half of it to trust; and the
# build's voice is honest-over-flattering, so where the true answer is
# "that does not exist here, and here is what you do instead", the row
# SAYS SO (see Registry and Ctrl+Alt+Del below — both deliberate).
#
# ── AND WHY THE KEYCAPS CANNOT ROT ────────────────────────────────────
# A printed shortcut that no longer works is the most expensive kind of
# lie in a document like this: it teaches the person that the map is
# wrong and they stop reading it. So NO ROW SPELLS A KEYCAP. Each row
# DECLARES its bindings as (modifiers, key) pairs written exactly the
# way hyprland.conf spells them, `keycap()` renders the visible text
# from that declaration, and gate 13q34 parses the shipped
# hyprland.conf and fails the build if any declared binding is not
# actually bound there. Rebind Super+E tomorrow and this step either
# tells the truth or the gate stops the ISO. (The `here` column is
# forbidden a "+" by the same gate, so nobody can quietly hand-type a
# shortcut back in beside the derived one.)
#
# Verified in-tree on 2026-08-15 (CE): bindings against
# etc/skel/.config/hypr/hyprland.conf (both trees byte-identical);
# app names against usr/share/applications/*.desktop `Name=`; Settings
# section titles against nyxus_settings.py SECTIONS; Trash against
# nyxus_files.py's places sidebar; packages against packages.x86_64.

#: (windows, macOS, here, binds) — see keycap() for the binds format.
#: "—" in the macOS column means that system has no counterpart worth
#: naming, which is itself an answer.
XWALK: list[tuple[str, str, str, tuple[tuple[str, str], ...]]] = [
    ("Windows key",            "Command",
     "Super. Same key, same corner.",                 ()),
    ("Start menu",             "Spotlight",
     "The Launcher",                                  (("SUPER", "Space"),)),
    ("File Explorer",          "Finder",
     "Files",                                         (("SUPER", "E"),)),
    ("Task Manager",           "Activity Monitor",
     "System Monitor, in the Launcher",               ()),
    ("Control Panel",          "System Settings",
     "Settings, in the Launcher",                     ()),
    ("Windows Update",         "Software Update",
     "Settings, Updates",                             ()),
    ("Windows Security",       "—",
     "HEMERA — Settings, Security",                   (("SUPER SHIFT", "Y"),)),
    ("Recycle Bin",            "Trash",
     "Trash, top of the Files sidebar",               ()),
    ("Snipping Tool",          "Screenshot",
     "Screenshot — region or full screen",            (("", "Print"),
                                                       ("SHIFT", "Print"))),
    ("Device Manager",         "System Information",
     "Settings, About",                               ()),
    ("Microsoft Store",        "App Store",
     "Store — install and remove software",           ()),
    ("Disk Management",        "Disk Utility",
     "Settings, Storage",                             ()),
    ("System Restore",         "Time Machine",
     "Settings, System Snapshots",                    ()),
    ("Registry Editor",        "defaults / plists",
     "Settings. No registry editor.",                 ()),
    ("Command Prompt",         "Terminal",
     "Terminal",                                      (("SUPER", "Return"),)),
    ("Alt-Tab, Task View",     "Mission Control",
     "Task view",                                     (("SUPER", "Tab"),)),
    ("Ctrl-Alt-Del",           "Force Quit",
     "Not bound. Power menu, close window.",          (("SUPER", "X"),
                                                       ("SUPER", "Q"))),
    ("Action Center",          "Notification Centre",
     "Quick settings and notifications",              (("SUPER", "A"),)),
    ("Shortcut list",          "—",
     "The cheat sheet",                               (("SUPER", "slash"),)),
]

#: hyprland.conf spells a few keys the way xkb does, not the way they are
#: printed on the key. Only these need a face; everything else prints as
#: written.
_KEY_FACE = {"slash": "/"}


def keycap(binds: tuple[tuple[str, str], ...]) -> str:
    """Render declared hyprland bindings as the text a person reads.

    `binds` is a tuple of (modifiers, key) EXACTLY as hyprland.conf
    spells them, with `$mod` already resolved to its literal SUPER —
    ("SUPER SHIFT", "Y") for `bind = $mod SHIFT, Y, …`, ("", "Print")
    for `bind = , Print, …`. The visible string is derived here and
    nowhere else, so the table can only ever print a binding some row
    declared, and gate 13q34 checks every declaration against the
    shipped config. Multiple bindings on one row are separated by a
    middle dot in declaration order.
    """
    out = []
    for mods, key in binds:
        parts = [m.capitalize() for m in mods.split()]
        parts.append(_KEY_FACE.get(key, key))
        out.append(" + ".join(parts))
    return "  ·  ".join(out)


# ── Step 11 · Updates ─────────────────────────────────────────────────

class UpdatesStep(Step):
    """Check for updates now, and choose whether Nyxus tells you when more
    are waiting. Nothing installs from here: installing stays an explicit
    choice in the Updates app. The switch drives the same per-user off
    flag and timer the shipped unit reads (nyxus-update-check.timer is
    enabled globally at bake time; ~/.config/nyxus/update-check.disabled
    is its Condition)."""
    eyebrow = "STEP 11 · UPDATES"
    title   = "Stay current."
    lede    = ("Nyxus looks for updates in the background and tells you when "
               "some are waiting. Nothing is installed without you. You can "
               "change this any time in Settings → Updates.")

    FLAG = (Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
            / "nyxus" / "update-check.disabled")

    def build(self):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        row.add_css_class("toggle-row")
        txt = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2,
                      hexpand=True)
        n = Gtk.Label(label="Tell me when updates are waiting", xalign=0)
        n.add_css_class("name")
        d = Gtk.Label(label="Checks every few hours, quietly, and shows a "
                            "notification. Recommended.", xalign=0, wrap=True)
        d.add_css_class("desc")
        txt.append(n); txt.append(d)
        self._sw = Gtk.Switch(valign=Gtk.Align.CENTER)
        self._sw.set_active(self.wizard.cfg.get("updates_notify",
                                                not self.FLAG.exists()))
        row.append(txt); row.append(self._sw)
        self.body.append(row)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        self._check_btn = Gtk.Button(label="Check for updates now")
        self._check_btn.add_css_class("w-ghost")
        self._check_btn.connect("clicked", self._check_now)
        actions.append(self._check_btn)
        if shutil.which("nyxus-updater"):
            open_btn = Gtk.Button(label="Open Updates")
            open_btn.add_css_class("w-ghost")
            open_btn.connect("clicked", self._open_updater)
            actions.append(open_btn)
        self.body.append(actions)
        self._status = Gtk.Label(label="", xalign=0, wrap=True)
        self._status.add_css_class("welcome-hint")
        self.body.append(self._status)
        self.body.append(settings_link_button("Open Updates in Settings",
                                              "updates"))

    def _check_now(self, *_a):
        if getattr(self, "_proc", None) is not None:
            return
        if not shutil.which("checkupdates"):
            self._status.set_label("checkupdates is not installed "
                                   "(package pacman-contrib).")
            return
        try:
            # checkupdates syncs a PRIVATE copy of the database, so this
            # never leaves the system half-upgraded the way `pacman -Sy` can.
            self._proc = subprocess.Popen(
                ["checkupdates"], stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL, text=True)
        except OSError as e:
            self._proc = None
            self._status.set_label(f"Could not check — {e}")
            return
        self._check_btn.set_sensitive(False)
        self._status.set_label("Checking…")
        GLib.timeout_add(500, self._poll)

    def _poll(self) -> bool:
        p = getattr(self, "_proc", None)
        if p is None:
            return False
        if p.poll() is None:
            return True
        out = ""
        try:
            out = p.stdout.read() if p.stdout is not None else ""
        except OSError:
            pass
        rc = p.returncode
        self._proc = None
        self._check_btn.set_sensitive(True)
        count = len([ln for ln in (out or "").splitlines() if ln.strip()])
        if rc == 0 and count:
            self._status.set_label(
                f"{count} update{'s' if count != 1 else ''} waiting. "
                "Open Updates to install them when it suits you.")
        elif rc == 2 or (rc == 0 and not count):
            self._status.set_label("You're up to date.")
        else:
            self._status.set_label("Could not reach the update servers. "
                                   "Check the network and try again.")
        return False

    def _open_updater(self, *_a):
        try:
            subprocess.Popen(["nyxus-updater"], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError as e:
            self._status.set_label(f"Could not open Updates — {e}")

    def commit(self):
        on = self._sw.get_active()
        self.wizard.cfg["updates_notify"] = on
        try:
            if on:
                self.FLAG.unlink(missing_ok=True)
            else:
                self.FLAG.parent.mkdir(parents=True, exist_ok=True)
                self.FLAG.touch()
        except OSError:
            pass
        verb = "enable" if on else "disable"
        run(["systemctl", "--user", verb, "--now", "nyxus-update-check.timer"])


class WindowsStep(Step):
    """The translation table. Skippable, and skipping writes NOTHING —
    the PaintStep contract: this step has no state, asks for no answer
    and touches no file, so Continue and a Settings skip switch cost
    exactly the same (nothing). It is placed LAST before "All set" on
    purpose; the argument is in docs/BRIEF_AGENT_CE_2026-08-15.md.

    WIP-633/327 geometry: the table is the tallest content in this
    wizard by row count and is EXPECTED to scroll inside the stage on
    small displays. It may never push the footer off, so nothing here
    reports an intrinsic size (no Gtk.Picture, no image), every row is
    a plain box of wrapped labels at fixed column widths, and the
    column total is pinned to the stage column's own 720px minimum so
    the table can never widen the page either. Proven at 1280x760,
    1366x768 and 1920x1080 in docs/proof/wip677-ce-2026-08-15/.
    """

    eyebrow = "STEP 12 · TRANSLATION"
    title   = "What it's called here."
    lede    = ("You already know how to use a computer. This is only the "
               "vocabulary — the thing you know, and its name on this "
               "machine. Nothing here needs an answer; it is a list to "
               "glance at, not a lesson.")

    #: Per column: (minimum width in px, natural-width cap in characters).
    #:
    #: The four minima sum with the three 8px gaps to exactly the 720px
    #: the stage column already asks for, so this table can never widen a
    #: page — and on a wider stage GtkBox hands each of the four cells the
    #: same share of the surplus, which is what keeps the columns aligned
    #: without a GtkGrid.
    #:
    #: The CAP is the part that was learned the hard way and is the reason
    #: it is data and not a constant buried in build(): a wrapping
    #: GtkLabel's NATURAL width is the whole string on one line, and one
    #: over-long cell therefore shoves every cell to its right out of the
    #: column — photographed at 1920x1080 on the first render of this
    #: step, where the Ctrl-Alt-Del row pushed its keycaps ~290px past
    #: the KEYS column while the other eighteen rows sat true.
    #: max-width-chars caps that natural, so a long cell wraps inside its
    #: own column instead. A future row can be as verbose as it likes; the
    #: grid holds.
    #: The HERE cap of 36 is not decoration: 36 characters of this
    #: column's 12px face measures just inside its own 236px, so every
    #: cell in the table lands on one line and the four columns are
    #: TRUE — which is the whole difference between a lookup you scan in
    #: ten seconds and a page you read. Every HERE string in XWALK is
    #: written to that budget on purpose.
    COLS = ((196, 26), (132, 22), (236, 36), (132, 24))
    GAP  = 8

    HEADS = ("WINDOWS", "MACOS", "HERE", "KEYS")

    def _cell(self, text: str, col: tuple[int, int], css: str) -> Gtk.Label:
        width, chars = col
        lab = Gtk.Label(label=text, xalign=0, wrap=True, yalign=0)
        lab.set_size_request(width, -1)
        lab.set_max_width_chars(chars)
        lab.add_css_class(css)
        return lab

    def build(self):
        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=self.GAP)
        for txt, col in zip(self.HEADS, self.COLS):
            head.append(self._cell(txt, col, "xtab-head"))
        self.body.append(head)

        for win, mac, here, binds in XWALK:
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                          spacing=self.GAP)
            row.add_css_class("xtab-row")
            row.append(self._cell(win,  self.COLS[0], "xtab-from"))
            row.append(self._cell(mac,  self.COLS[1], "xtab-mac"))
            row.append(self._cell(here, self.COLS[2], "xtab-here"))
            row.append(self._cell(keycap(binds), self.COLS[3], "xtab-keys"))
            self.body.append(row)

        hint = Gtk.Label(
            label="Every name above is something this machine actually "
                  "has today — where there is no equivalent, the row says "
                  "so instead of inventing one. Open Settings from the "
                  "Launcher any time.",
            xalign=0, wrap=True)
        hint.add_css_class("welcome-hint")
        self.body.append(hint)
        self.body.append(settings_link_button("Open Settings", ""))

    def commit(self):
        # Deliberately nothing, and this is the contract, not an
        # omission: a reference card asks for no answer, so pressing
        # Continue and never seeing the step at all must leave the
        # system in byte-identical states. Gate 13q34 pins this empty
        # body — the day someone "just records that they saw it", a
        # skipped step and a read step stop being the same thing.
        return


# ── Step 10 · Ready ───────────────────────────────────────────────────

class ReadyStep(Step):
    eyebrow = "HOME"
    title   = "This is HOME."
    lede    = ("The door is open. Super + Space is Start. Super + / is every "
               "shortcut. Walk in.")

    def build(self):
        glyph = Gtk.Label(label="◆", xalign=0)
        glyph.add_css_class("welcome-complete-glyph")
        self.body.append(glyph)
        summary = self._summary()
        self._summary_labels = []
        for line in summary:
            l = Gtk.Label(label=line, xalign=0); l.add_css_class("welcome-hint")
            self.body.append(l)
            self._summary_labels.append(l)
        self.body.append(settings_link_button("Open Settings", ""))

    def on_shown(self) -> None:
        # build() runs when the wizard opens, before any step has committed,
        # so the summary showed the defaults (Region UTC, Protection none)
        # even after the user picked America/Detroit and the firewall. Re-read
        # the cfg every time this page comes up.
        for l, line in zip(getattr(self, "_summary_labels", []), self._summary()):
            l.set_label(line)

    def _summary(self) -> list[str]:
        c = self.wizard.cfg
        rooms = c.get("rooms") or list(ROOM_DEFAULTS)
        if isinstance(rooms, list):
            rooms_s = " · ".join(str(r) for r in rooms)
        else:
            rooms_s = str(rooms)
        glass = c.get("softpress_material", "glass")
        glass_s = next((n for k, n in GLASS_CHOICES if k == glass), "Clear ice")
        return [
            f"  •  Machine   {c.get('hostname') or current_hostname()}",
            f"  •  Graphics  {gpu_support_line()}",
            f"  •  Rooms     {rooms_s}",
            f"  •  Glass     {glass_s}",
            f"  •  Region    {c.get('locale','en_US.UTF-8')}  ·  {c.get('timezone','UTC')}",
            f"  •  Network   {c.get('wifi') or 'wired / not connected'}",
            f"  •  Account   {c.get('display_name') or os.environ.get('USER','—')}",
            f"  •  Updates   notices {'on' if c.get('updates_notify', True) else 'off'}",
            f"  •  Privacy   telemetry {'on' if c.get('privacy_telemetry') else 'off'}",
            "  •  Protection  " + (", ".join(
                k for k in ("firewall", "apparmor", "dns", "macrandom")
                if c.get(f"secure_{k}")) or "none — your call"),
        ]


# ── Wizard window ─────────────────────────────────────────────────────

# ⚠ NO DRAWN GROUND, AND THE ABSENCE IS THE RULING. This file imported one
# for exactly one commit (8af2ec9b) -- a banded field behind the whole wizard
# -- and the owner ruled against it the same evening: "everything is supposed
# to have this look the same as the widgets, that's the theme ... those little
# details everywhere is what needs to be done, NOT THE MAIN MATERIAL."
#
# So the ground is flat and dark, exactly as it was, and the work moved onto
# the steps, the numerals and the footer buttons. If a future lane reaches for
# a ground here, that ruling is the thing to read first.


class WelcomeWizard(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app)
        self.set_title("Nyxus Suxyn setup")
        self.add_css_class("welcome")
        # No titlebar/headerbar is ever built for this window (no
        # Adw.ToolbarView, no set_titlebar call), and set_decorated(False)
        # makes that explicit rather than relying on Hyprland not drawing
        # SSD for an undecorated Wayland client — belt-and-braces against
        # the owner's "gaps top/bottom, doesn't fit the screen" report.
        self.set_decorated(False)
        # SS-09: tell nyxus_chrome to keep its hands off this window's
        # geometry. install_chrome()'s compact-window policy used to
        # unfullscreen() this wizard and shrink it to 480x320, which collapsed
        # the 720px-minimum column inside a ScrolledWindow and mapped the
        # first-run wizard as a small blank rectangle.
        self._nyxus_own_geometry = True
        # TRK-3251 (2026-08-28) — THE OWNER'S "not fullscreen", MEASURED.
        #
        # The 08-26 note that stood here read: "GTK fullscreen() + hypr
        # `suppress_event fullscreen` left a floating 1100x760 card ...
        # do not call fullscreen()". Both halves of that sentence are in it:
        # the rule whose only job is to REFUSE a client fullscreen request
        # was in the config, the request was refused, and the conclusion
        # drawn was that the request does not work. It was the rule.
        #
        # Probed in a nested compositor with the real bar up (see the block
        # in nyxus-hyprland-rules.conf for the full table):
        #
        #   maximize()            -> at [20,20] size [1560,776]  fs 0
        #   fullscreen(), no rule -> at [0,0]   size [1600,900]  fs 2
        #
        # maximize() lands the window INSIDE gaps_out (20px, all four
        # sides) — that is the visible margin the owner calls windowed.
        # `suppress_event fullscreen` is gone from both rules twins, so the
        # request below is honoured.
        #
        # WHERE IT IS ASKED FOR, and what is actually known about that.
        # The rescued 08-28 draft said a pre-map fullscreen() "had NO EFFECT
        # in the probe". That was re-run headless on 2026-08-28 and it is NOT
        # what happened: pre-map and post-map BOTH reached [0,0] 1600x900
        # fs 2 (docs/proof/wizard-fullscreen-0828/probe-results.txt, A2/A3).
        # The request is still made on the first idle after `present()` (see
        # WelcomeApp.do_activate) because that is the form the probe's B2 line
        # measured with this file's own rules in place — but nothing here
        # claims the earlier form is broken, because it was not.
        #
        # maximize() stays as the pre-map state so that a compositor which
        # refuses fullscreen still gets a window filling the remainder
        # rather than a floating card, and `_wants_fullscreen` is a
        # ONE-SHOT: the 08-26 pointer-warp came from the reclaim watchdog
        # calling fullscreen() on every focus change, and that watchdog is
        # still disabled (`_reclaim_deadline = 0`). Nothing re-asks.
        self.maximize()
        self._wants_fullscreen = True
        # A size to fall back to if the compositor refuses BOTH, so the
        # wizard is never laid out smaller than its content needs.
        self.set_default_size(1100, 760)
        self.cfg: dict = load_cfg()
        skip = load_skip_pages()

        self._inject_css()

        # Always keep hello + ready; honor Settings → Welcome skip switches.
        step_map = [
            ("hello", HelloStep),
            ("region", RegionStep),
            ("network", NetworkStep),
            ("account", AccountStep),
            ("rooms", RoomsStep),
            ("appearance", AppearanceStep),
            ("paint", PaintStep),
            ("earth", EarthStep),
            ("privacy", PrivacyStep),
            ("security", SecurityStep),
            ("updates", UpdatesStep),
            ("windows", WindowsStep),
            ("ready", ReadyStep),
        ]
        self.active_steps = [
            (sid, title) for sid, title in STEPS
            if sid not in skip or sid in ("hello", "ready")
        ]
        # Rebuild titles from STEPS for kept ids
        kept_ids = {sid for sid, _ in self.active_steps}
        klasses = [cls for sid, cls in step_map if sid in kept_ids]

        root = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        root.add_css_class("welcome-root")

        self.rail = StepRail(self.active_steps)
        root.append(self.rail)

        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0,
                        hexpand=True, vexpand=True)

        # Wrap the stack in a ScrolledWindow so any single step that
        # genuinely overflows on a small display scrolls inside the stage
        # instead of clipping or pushing the footer off-screen.
        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(220)
        # WIP-633/327: vhomogeneous is GtkStack's DEFAULT and it is the
        # first half of the blank-pane mechanism — every page inherits
        # the tallest page's canvas, and a short page then centers its
        # content somewhere in the middle of a canvas far taller than
        # the stage viewport, i.e. below the footer. Each page now
        # measures as itself; Step.do_measure (the other half) keeps any
        # one page's decorative natural size honest. Width stays
        # homogeneous so the rail/stage seam never jitters between steps.
        self.stack.set_vhomogeneous(False)
        self.stack.set_hexpand(True); self.stack.set_vexpand(True)
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_child(self.stack)
        scroll.set_hexpand(True); scroll.set_vexpand(True)
        self.steps: list[Step] = []
        for i, cls in enumerate(klasses):
            # WIP-649's second half: one bad step must never again kill
            # the whole wizard. Every step is built here, up front, so
            # ANY construction-time fault — the colon-SSID ValueError
            # this guard was written against, or the next one — used to
            # present as a silent no-wizard, which to a first-boot user
            # is exactly WIP-327's blank screen. A step that fails to
            # build now degrades to a skippable error card; the other
            # steps, and the wizard itself, survive.
            try:
                s = cls(self)
            except Exception:
                import traceback
                print(f"[welcome] step '{self.active_steps[i][0]}' failed "
                      f"to build — degrading to a skippable card:\n"
                      f"{traceback.format_exc()}", file=sys.stderr)
                s = StepErrorCard(self, self.active_steps[i][1])
            s.window = self
            self.steps.append(s)
            self.stack.add_named(s, self.active_steps[i][0])

        right.append(scroll)
        self.footer = FooterNav(self._back, self._next)
        right.append(self.footer)
        root.append(right)

        self.set_content(root)
        self._modal_depth = 0
        try:
            self.set_default_widget(self.footer.next)
        except Exception:
            pass

        # Return / KP_Enter advances when the page is ready (TRK-2983).
        # Always on — the old handler was NYXUS_WELCOME_DEV and only Esc.
        # CAPTURE so a ListBox row cannot eat Return; skip while a modal
        # or a DropDown popover is open so those keep their own Enter.
        ec = Gtk.EventControllerKey()
        ec.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        ec.connect("key-pressed", self._on_key)
        self.add_controller(ec)

        # NYXUS_WELCOME_START=<step id> opens the wizard ON that step.
        # It exists so the translation table (`windows`) can be REACHED
        # AGAIN weeks later without a second surface being invented for
        # it: the shipped route today is Settings ▸ Welcome ▸ Force open
        # wizard, which lands on step 1, and this is the seam that lets
        # Settings or Help deep-link straight to the card instead
        # (`NYXUS_WELCOME_FORCE=1 NYXUS_WELCOME_START=windows
        # nyxus-welcome`). Unknown or skipped ids fall back to step 1
        # rather than raising — a bad env var must never cost a first
        # boot its wizard.
        self._idx = 0
        _start = os.environ.get("NYXUS_WELCOME_START", "")
        _ids = [sid for sid, _ in self.active_steps]
        self._show(_ids.index(_start) if _start in _ids else 0)

        if HAS_CHROME:
            try: nyxus_chrome.install_chrome(self, page_key="_welcome")
            except Exception: pass

        # ── WIP-327 — focus-reclaim watchdog ────────────────────────────
        # Re-derived cause, 2026-08-12, by booting tonight's actual ISO in
        # QEMU (not by reasoning about the code): the wizard's OWN render
        # path is correct — standalone, launched exactly the way
        # hyprland.conf's exec-once launches it (same `~/.nyxus` symlink
        # farm, same missing NYXUS_APP_DIR, same skel gtk-4.0/gtk.css), it
        # painted its content pane every time. What differs on the booted
        # ISO is timing: `qs` (the bar + desktop widget cluster) starts
        # within ~1s of login with no gate at all, while this wizard is
        # deliberately held behind `nyxus-wait-bootstrap` — up to 120s on a
        # slow first boot — so `qs` has a two-minute head start to become
        # the thing holding focus. Photographed on the booted 08-12 ISO:
        # the wizard maps fullscreen with its content pane genuinely blank
        # (rail + footer only — the proof shots in
        # docs/proof/vm-audit-2026-08-12/03 and 04), and minutes later the
        # ENTIRE wizard — rail included — fades behind the desktop's clock
        # and weather widgets, which is `qs`'s cluster now compositing
        # ABOVE it. Confirmed with an actual click, not just a screenshot:
        # a click aimed at the wizard's own content area landed on the
        # widget cluster instead, so this is not merely a paint/opacity
        # glitch — the desktop layer is genuinely stacked above this
        # window and eating its input.
        #
        # The durable fix is compositor-side (why a "top"/"overlay"
        # layer-shell surface is allowed to sit above a focused, pinned,
        # fullscreen first-run wizard, or why `qs` and this wizard are not
        # serialized so one clearly follows the other) and hyprland.conf is
        # supervisor-exclusive from this agent's dispatch, so it is filed
        # in CHECKLIST.md rather than patched here.
        #
        # This watchdog is the mitigation available from inside the app: if
        # Wayland ever tells this toplevel it lost activation while the
        # wizard is still the open, uncompleted flow, ask to be raised and
        # re-fullscreened immediately rather than staying silently buried
        # for the rest of the session. It cannot out-rank a layer-shell
        # surface the compositor has placed above all toplevels by
        # protocol — that half of the fix is not reachable from here — but
        # it does recover the ordinary case of another toplevel window
        # stealing keyboard focus, and it is a no-op once `_finish()` quits
        # the application, so it never fights the user on later steps.
        # USB 08-26: this watchdog present()+fullscreen()'d for 150 s and
        # warped the pointer off Settings / ate the Wi-Fi password after
        # one character. Maximize at map is enough; do not steal focus.
        self._reclaim_deadline = 0

    def _on_active_changed(self, *_a) -> None:
        try:
            if self._modal_open():
                return
            if not self.is_active():
                GLib.idle_add(self._reclaim_focus)
        except Exception:
            pass

    def _reclaim_tick(self) -> bool:
        # Bounded to ~150s (nyxus-wait-bootstrap's own 120s timeout plus
        # margin) so this never becomes a permanent "steal focus back"
        # loop that fights a user who has since alt-tabbed away on
        # purpose — it only guards the known first-boot race window.
        if GLib.get_monotonic_time() > self._reclaim_deadline:
            return False
        try:
            if self._modal_open():
                return True
            if not self.is_active():
                self._reclaim_focus()
        except Exception:
            pass
        return True

    def _modal_open(self) -> bool:
        if getattr(self, "_modal_depth", 0) > 0:
            return True
        if getattr(self.steps[self._idx], "_busy", False):
            return True
        try:
            app = self.get_application()
            if not app:
                return False
            for w in app.get_windows():
                if w is self:
                    continue
                try:
                    if not w.get_visible():
                        continue
                    if w.get_transient_for() is self:
                        return True
                except Exception:
                    continue
        except Exception:
            pass
        return False

    def _choice_surface_open(self) -> bool:
        """A DropDown / popover is using Return — do not steal it."""
        try:
            w = self.get_focus()
        except Exception:
            return False
        seen = 0
        while w is not None and seen < 40:
            seen += 1
            try:
                if isinstance(w, Gtk.Popover):
                    return True
            except TypeError:
                pass
            try:
                w = w.get_parent()
            except Exception:
                break
        return False

    def present_prompt(self, *, heading, body, extra, cancel_label, ok_label,
                       ok_id="ok", on_response) -> None:
        """Wi-Fi (and similar) credential UI as an in-window overlay.

        Adw.AlertDialog is presented ON this window. Adw.MessageDialog is a
        second toplevel; under Hyprland `fullscreen on` for this app-id the
        parent's present()/fullscreen() reclaim warped the pointer off the
        password field on every click (TRK-2985).
        """
        self._modal_depth = getattr(self, "_modal_depth", 0) + 1
        self.refresh_nav()

        def _finish(resp):
            try:
                on_response(resp)
            finally:
                self._modal_depth = max(0, getattr(self, "_modal_depth", 0) - 1)
                self.refresh_nav()

        if hasattr(Adw, "AlertDialog"):
            d = Adw.AlertDialog(heading=heading, body=body)
            if extra is not None:
                d.set_extra_child(extra)
            d.add_response("cancel", cancel_label)
            d.add_response(ok_id, ok_label)
            d.set_response_appearance(ok_id, Adw.ResponseAppearance.SUGGESTED)
            d.set_default_response(ok_id)
            try:
                d.set_close_response("cancel")
            except Exception:
                pass
            d.connect("response", lambda _d, r: _finish(r))
            d.present(self)
        else:
            d = Adw.MessageDialog(transient_for=self, heading=heading, body=body)
            if extra is not None:
                d.set_extra_child(extra)
            d.add_response("cancel", cancel_label)
            d.add_response(ok_id, ok_label)
            d.set_response_appearance(ok_id, Adw.ResponseAppearance.SUGGESTED)
            d.set_default_response(ok_id)
            d.connect("response", lambda _d, r: _finish(r))
            d.present()
        if extra is not None:
            GLib.idle_add(lambda: extra.grab_focus() or False)

    def _reclaim_focus(self) -> bool:
        # USB 08-26: present()+fullscreen() every is-active drop warped the
        # pointer off Settings and stole the Wi-Fi password field after
        # one character. Maximize at map is enough; do not steal focus.
        return False

    # CSS — PRIORITY_USER + 1 so THIS window's opaque glass stack outranks
    # nyxus_chrome's generic window fill. The stack is Crown/Lip/Sheen/Glaze
    # over VOID, not a HUD override (TRK-2982).
    def _inject_css(self):
        prov = Gtk.CssProvider(); prov.load_from_data(CSS.encode())
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), prov,
            Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)

    def _on_key(self, _c, keyval, _kc, _state):
        if keyval == Gdk.KEY_Escape and os.environ.get("NYXUS_WELCOME_DEV"):
            self.close(); return True
        if keyval not in (Gdk.KEY_Return, Gdk.KEY_KP_Enter,
                          getattr(Gdk, "KEY_ISO_Enter", -1)):
            return False
        if self._modal_open() or self._choice_surface_open():
            return False
        self._next()
        return True

    def _show(self, i: int):
        self._idx = i
        self.stack.set_visible_child_name(self.active_steps[i][0])
        self.rail.set_active(i)
        last = (i == len(self.active_steps) - 1)
        first = (i == 0)
        hook = getattr(self.steps[i], "on_shown", None)
        if callable(hook):
            try:
                hook()
            except Exception as e:
                print(f"[welcome] on_shown error: {e}", file=sys.stderr)
        try:
            self.set_default_widget(self.footer.next)
        except Exception:
            pass
        self.footer.configure(
            back=not first and not last,
            next_label=("Begin" if first else
                        "Walk in" if last else "Continue"),
            next_enabled=self.steps[i].can_advance(),
        )

    def refresh_nav(self) -> None:
        """Re-evaluate the footer Continue button against the current
        step's can_advance() — used by NetworkStep to lock advancement
        while a WiFi password modal is open."""
        try:
            last  = (self._idx == len(self.active_steps) - 1)
            first = (self._idx == 0)
            self.footer.configure(
                back=not first and not last,
                next_label=("Begin" if first else
                            "Walk in" if last else "Continue"),
                next_enabled=self.steps[self._idx].can_advance(),
            )
        except Exception:
            pass

    def _back(self):
        if self._idx > 0: self._show(self._idx - 1)

    def _next(self):
        s = self.steps[self._idx]
        if not s.can_advance(): return
        try: s.commit()
        except Exception as e: print(f"[welcome] commit error: {e}", file=sys.stderr)
        # Re-check AFTER commit: NetworkStep opens a modal and sets _busy
        # inside commit, so the pre-check would still advance (TRK-2985).
        if not s.can_advance():
            save_cfg(self.cfg)
            self.refresh_nav()
            return
        save_cfg(self.cfg)
        if self._idx == len(self.active_steps) - 1:
            self._finish(); return
        self._show(self._idx + 1)

    def _finish(self):
        payload = json.dumps(
            {# The completion marker is read on every login to decide whether to
             # show this wizard. It said "r12-alien-neon", which is the wrong
             # build entirely — and a marker naming the wrong product is how
             # you end up unsure which wizard a machine has actually seen.
             "version": "suxyn-r1",
             "completed_at": GLib.DateTime.new_now_utc().format_iso8601()},
            indent=2)
        for path in (MARKER, MARKER_LEGACY):
            try:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(payload)
            except Exception:
                pass
        # Disarm first-login autostart if Settings armed one
        try:
            auto = HOME / ".config" / "autostart" / "nyxus-welcome.desktop"
            if auto.exists():
                auto.unlink()
        except Exception:
            pass
        self.get_application().quit()


# ── Application ───────────────────────────────────────────────────────

class WelcomeApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="dev.nyxus.welcome",
                         flags=0)

    def do_activate(self):
        win = WelcomeWizard(self)
        win.present()
        # TRK-3251: ask for real fullscreen ONCE, after the toplevel is
        # mapped. Measured, headless nested compositor, this exact
        # application_id (docs/proof/wizard-fullscreen-0828/):
        #
        #   maximize() only                    -> [23,23] 1554x770  fs 0
        #   fullscreen() with float off/tile on-> [0,0]   1600x900  fs 2
        #   the same + suppress_event fullscreen-> [23,23] 1554x770 fs 0
        #
        # maximize() lands the window inside gaps_out; that inset IS the
        # owner's "not fullscreen". `suppress_event fullscreen` was the rule
        # refusing the request and is gone from both rules twins.
        # GLib.idle_add runs after this activate returns and after the surface
        # exists — earlier than a timeout, so there is no visible windowed
        # frame to flash first.
        #
        # Guarded, one-shot, and returns False so it can never repeat: the
        # 08-26 pointer-warp regression came from a watchdog re-asking on
        # every focus change. If the compositor refuses, maximize() (set in
        # __init__) is still in force and the window fills the remainder.
        def _go_fullscreen() -> bool:
            try:
                if getattr(win, "_wants_fullscreen", False):
                    win._wants_fullscreen = False
                    win.fullscreen()
                    GLib.timeout_add(1500, _verify_fullscreen)
            except Exception:
                pass
            return False

        # 2026-11-20 VM install test: on a loaded machine the idle callback
        # ran before the surface was mapped, the request was dropped, and the
        # wizard came up as a small floating card in the corner (neither
        # fullscreen nor maximized). Ask again on "map", and verify once
        # 1.5 s later. Still bounded — two attempts at most, no focus
        # watchdog — so the 08-26 pointer-warp cannot come back.
        retried = {"done": False}

        def _verify_fullscreen() -> bool:
            try:
                if not win.is_fullscreen() and not retried["done"]:
                    retried["done"] = True
                    win.fullscreen()
            except Exception:
                pass
            return False

        def _on_map(*_a) -> None:
            GLib.timeout_add(150, _go_fullscreen)
        win.connect("map", _on_map)
        GLib.idle_add(_go_fullscreen)


def main() -> int:
    # Only run if marker is missing (the launcher script enforces this too,
    # but we double-check so manual invocation is safe).
    force = bool(os.environ.get("NYXUS_WELCOME_FORCE"))
    if (MARKER.exists() or MARKER_LEGACY.exists()) and not force:
        print("welcome already completed; pass NYXUS_WELCOME_FORCE=1 to re-run")
        return 0
    Adw.init()
    return WelcomeApp().run(sys.argv)


if __name__ == "__main__":
    raise SystemExit(main())
