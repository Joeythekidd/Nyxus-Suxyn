#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
NYXUS Stickies — minimal hand-drawn sticky notes on a dark canvas.

Just the notes. Nothing else.

  • Tilted Cairo paper notes with subtle shadow + folded corner
  • 7 store-bought colors: yellow, pink, blue, green, orange, purple, white
  • Click to select, double-click to edit text DIRECTLY ON THE NOTE
  • Color dot top-left to cycle, X top-right to delete (with fade)
  • Drag to move anywhere on the canvas
  • Auto-saved to ~/.config/nyxus-stickies/notes.db (sqlite3)
"""

from __future__ import annotations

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
    WHITE_PURE='#ffffff'; WHITE_OFF='#f4f0f4'; GREY_LIGHT='#dacdd8'
    GREY_MID='#dacdd8'; GREY_TERTIARY='#bea9bb'
    INK_FADED='#0b090d'; INK_BLACK='#000000'
    GLASS_DARK='rgba(13, 11, 15, 0.55)'
    GLASS_DEEPER='rgba(22, 19, 24, 0.72)'
    GLASS_DEEPEST='rgba(8, 7, 10, 0.92)'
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

# ── THE WIDGET GROUND, IN CAIRO ──────────────────────────────────────
# The board is a DrawingArea, not a GTK widget wearing `glass_stack()`, so
# it cannot inherit the shared material — it has to REPRODUCE it. These are
# the same tokens `nyxus_glass.glass_stack()` composites, read from the one
# palette so the board can never drift from the sheet.
#
# ⚠ IMPORTED SEPARATELY FROM THE BLOCK ABOVE ON PURPOSE. That block's
# fallback exists so the app still launches without the palette; these have
# their own fallback for the same reason, and adding them to the tuple
# above would have made ONE missing name cost the whole set.
try:
    from nyxus_palette import (
        ELEVATED as _P_ELEVATED,
        SWELL_GROUND_TOP as _P_SWELL_TOP,
        SWELL_GROUND_MID as _P_SWELL_MID,
        SWELL_GROUND_FOOT as _P_SWELL_FOOT,
        PANEL_MID as _P_PANEL_MID,
        GLASS_CROWN as _P_CROWN,
        GLASS_LIP as _P_LIP,
        GLASS_SHEEN as _P_SHEEN,
        GLACIER_HAIRLINE as _P_SEAM,
        GLACIER_PEAK as _P_GLACIER_PEAK,
    )
except Exception:                                    # pragma: no cover
    _P_ELEVATED = "#131015"
    _P_SWELL_TOP = "rgba(2, 4, 5, 0.84)"
    _P_SWELL_MID = "rgba(1, 3, 4, 0.89)"
    _P_SWELL_FOOT = "rgba(1, 2, 4, 0.93)"
    _P_PANEL_MID = "rgba(7, 6, 9, 0.34)"
    _P_CROWN = "rgba(230, 221, 228, 0.38)"
    _P_LIP = "rgba(10, 8, 12, 0.52)"
    _P_SHEEN = "rgba(244, 240, 244, 0.055)"
    _P_SEAM = "#867585"
    _P_GLACIER_PEAK = "#fbf9fa"


def _cairo_rgba(token, alpha=None):
    """One palette token -> a Cairo (r, g, b, a) tuple.

    Accepts `#rrggbb` and `rgba(r, g, b, a)`. This is why nothing in this
    file retypes a colour: the board draws from the same strings the
    stylesheet does. `alpha` overrides the token's own.
    """
    t = token.strip()
    if t.startswith("#"):
        r, g, b = (int(t[i:i + 2], 16) / 255.0 for i in (1, 3, 5))
        return (r, g, b, 1.0 if alpha is None else alpha)
    inner = t[t.index("(") + 1:t.rindex(")")]
    parts = [p.strip() for p in inner.split(",")]
    r, g, b = (int(float(p)) / 255.0 for p in parts[:3])
    a = float(parts[3]) if len(parts) > 3 else 1.0
    return (r, g, b, a if alpha is None else alpha)
# ─────────────────────────────────────────────────────────────────────


__nyxid__ = "4e59582d4a35572d323032362d414e54484f4e592d4c4f434b4544"

def _nyx_integrity():
    try:
        _s = open(__file__, encoding="utf-8").read()
        assert "ANTHONY" in _s, "NYXUS: tamper detected"
    except (OSError, AssertionError) as _e:
        import sys as _sys; print(f"NYXUS SECURITY: {_e}", file=_sys.stderr)
_nyx_integrity()

import logging
import os
import math
import random
import sqlite3
import sys
import time
import uuid
from pathlib import Path
from typing import Dict

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, Gdk, GLib, GObject, Gio, Pango, PangoCairo, Adw  # noqa: E402

# ── NYXUS shared chrome (rainbow titles + graffiti walls, system-wide) ──
def _nyxus_load_chrome():
    try:
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except ImportError:
        pass
    # ── local-only fallback (WIP-254, 2026-08-10) ─────────────────────────
    # This block used to urlretrieve nyxus_chrome.py from
    # https://nyxus-core.replit.app/api/download/nyxus/nyxus_chrome.py and
    # import it. That is remote code execution with no TLS pinning, no
    # checksum and no signature — against a host this repo's own source
    # calls retired ("the old production server is retired", nyxus_chrome.py).
    # A retired subdomain is one re-registration away from belonging to
    # somebody else, and whoever held it would have owned this app at the
    # next launch, as root's desktop user, on every installed machine.
    #
    # The ISO ships nyxus_chrome.py beside this file in /opt/nyxus, so an
    # ImportError here means sys.path is unusual, not that the module is
    # missing. Look where it actually lives, then degrade to no-op chrome.
    try:
        import os, sys
        _here = os.path.dirname(os.path.abspath(__file__))
        for _d in (_here, "/opt/nyxus"):
            if _d not in sys.path:
                sys.path.insert(0, _d)
        from nyxus_chrome import install_chrome, rainbow_markup
        return install_chrome, rainbow_markup
    except Exception:
        return (lambda *a, **kw: None), (lambda t: t)
_nyx_install_chrome, _nyx_rainbow = _nyxus_load_chrome()
import cairo  # noqa: E402

# ── paths ────────────────────────────────────────────────────────────────────
APP_ID    = "io.nyxus.stickies"
APP_NAME  = "NYXUS Stickies"
WIN_W, WIN_H = 1280, 800

CONFIG_DIR = Path.home() / ".config" / "nyxus-stickies"
CONFIG_DIR.mkdir(parents=True, exist_ok=True)
DB_PATH  = CONFIG_DIR / "notes.db"
_STATE_DIR = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "nyxus"
try:
    _STATE_DIR.mkdir(parents=True, exist_ok=True, mode=0o700)
except OSError:
    pass
LOG_PATH = _STATE_DIR / "stickies.log"   # S-17: per-user, not /tmp

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[logging.FileHandler(LOG_PATH, mode="a"), logging.StreamHandler()],
)
log = logging.getLogger("nyxus-stickies")

# ── GALAXY Cairo float tuples (rev r13) ────────────────────────────
# Names retained for call-site compatibility; values remapped to the
# locked monochrome palette. Authoritative source: nyxus_palette.py
# (NOTE_COLORS below remain colored — sticky-note paper colors are an
# inherent product identity, not a UI accent.)
# How far the board's ground ramp runs before it holds its foot value.
# A PIXEL HEIGHT, deliberately — see `_draw_bg`'s docstring for the seam a
# viewport-derived one drew across the board on the first frame.
BOARD_RAMP_H = 560

BG_DEEP    = (0.051, 0.043, 0.059)   # glass-dark base (#0D0B0F; was a cold (8, 12, 20); not used by any draw call today)
NEON_PINK  = (1.000, 1.000, 1.000)   # → WHITE_PURE
# 12-18: the three below were the old cool greys ((200,204,214) and (232,237,245)) as cairo floats; the same two
# colours had already been taken to the glass scale in this file's CSS strings. Same brightness, the glass's own hue.
NEON_GREEN = (0.839, 0.784, 0.831)   # → GREY_LIGHT on the glass (#D6C8D4)
INK_DIM    = (0.839, 0.784, 0.831)   # → GREY_LIGHT on the glass
DANGER_RED = (0.945, 0.922, 0.941)   # → WHITE_OFF on the glass (#F1EBF0; semantic only)

# ── store-bought sticky note colors ──────────────────────────────────────────
NOTE_COLORS = [
    {"key": "yellow", "name": "Yellow", "rgb": (0.99, 0.92, 0.42), "shadow": (0.40, 0.34, 0.10)},
    {"key": "pink",   "name": "Pink",   "rgb": (1.00, 0.55, 0.78), "shadow": (0.50, 0.10, 0.30)},
    {"key": "blue",   "name": "Blue",   "rgb": (0.55, 0.83, 1.00), "shadow": (0.10, 0.32, 0.50)},
    {"key": "green",  "name": "Green",  "rgb": (0.62, 0.95, 0.70), "shadow": (0.10, 0.40, 0.20)},
    {"key": "orange", "name": "Orange", "rgb": (1.00, 0.72, 0.32), "shadow": (0.50, 0.30, 0.05)},
    {"key": "purple", "name": "Purple", "rgb": (0.85, 0.72, 1.00), "shadow": (0.30, 0.18, 0.50)},
    {"key": "white",  "name": "White",  "rgb": (0.96, 0.96, 0.92), "shadow": (0.30, 0.30, 0.30)},
]
COLOR_BY_KEY = {c["key"]: c for c in NOTE_COLORS}


# ═══════════════════════════════════════════════════════════════════════════════
#  Sketch helpers
# ═══════════════════════════════════════════════════════════════════════════════
def _seed(*parts):
    import hashlib
    h = hashlib.md5(repr(parts).encode("utf-8")).digest()
    return random.Random(int.from_bytes(h[:8], "big"))

def sketch_line(cr, x1, y1, x2, y2, *, jitter=0.6, segments=10, key=None):
    rng = _seed(key or ("ln", round(x1,1), round(y1,1), round(x2,1), round(y2,1)))
    n = max(2, segments); cr.move_to(x1, y1)
    for i in range(1, n):
        t = i / (n - 1)
        x = x1 + (x2 - x1) * t + (rng.random() - 0.5) * jitter
        y = y1 + (y2 - y1) * t + (rng.random() - 0.5) * jitter
        cr.line_to(x, y)
    cr.line_to(x2, y2); cr.stroke()

def sketch_rect(cr, x, y, w, h, *, jitter=0.6, key=None):
    k = key or ("rc", round(x), round(y), round(w), round(h))
    sketch_line(cr, x, y, x+w, y,   jitter=jitter, key=(k, "t"))
    sketch_line(cr, x+w, y, x+w, y+h, jitter=jitter, key=(k, "r"))
    sketch_line(cr, x+w, y+h, x, y+h, jitter=jitter, key=(k, "b"))
    sketch_line(cr, x, y+h, x, y,    jitter=jitter, key=(k, "l"))

def draw_caveat(cr, x, y, text, *, size=16, color=(0,0,0,0.95),
                family="Inter Display", wrap_w=None):
    cr.save(); cr.set_source_rgba(*color)
    layout = PangoCairo.create_layout(cr)
    fd = Pango.FontDescription()
    fd.set_family(family); fd.set_size(int(size * Pango.SCALE))
    layout.set_font_description(fd)
    if wrap_w is not None:
        layout.set_width(int(wrap_w * Pango.SCALE))
        layout.set_wrap(Pango.WrapMode.WORD_CHAR)
    layout.set_text(text or "", -1)
    cr.move_to(x, y); PangoCairo.show_layout(cr, layout)
    cr.restore(); return layout


# ═══════════════════════════════════════════════════════════════════════════════
#  Database
# ═══════════════════════════════════════════════════════════════════════════════
class DB:
    def __init__(self, path: Path = DB_PATH):
        self.conn = sqlite3.connect(str(path), check_same_thread=False)
        self.conn.row_factory = sqlite3.Row
        self.conn.execute("""
            CREATE TABLE IF NOT EXISTS notes(
                id     TEXT PRIMARY KEY,
                body   TEXT DEFAULT '',
                color  TEXT DEFAULT 'yellow',
                x      REAL DEFAULT 100,
                y      REAL DEFAULT 100,
                w      REAL DEFAULT 220,
                h      REAL DEFAULT 200,
                tilt   REAL DEFAULT 0,
                created INTEGER NOT NULL,
                updated INTEGER NOT NULL
            )""")
        self.conn.commit()
        self._migrate()

    def _migrate(self):
        """Bring an OLD-SCHEMA database up to the soft-delete schema.

        ⚠ GUARDED AND IDEMPOTENT, because it has to survive the second
        launch. `ALTER TABLE ... ADD COLUMN` raises OperationalError on a
        column that already exists, and there are real notes in the owner's
        `~/.config/nyxus-stickies/notes.db` written by the old schema -- a
        migration that throws on the second start would take the app down
        for good and take the notes with it. So the column list is READ
        first (`PRAGMA table_info`) and the ALTER runs only when `deleted`
        is genuinely absent. A pre-migration db opens, gains the column with
        every existing note at deleted=0, and shows every note exactly as
        before; a migrated db takes this path as a no-op.

        `deleted` holds the unix time of the deletion, so 0 means live and
        the trash can be listed newest-first without a second column.
        """
        cols = {r["name"] for r in self.conn.execute("PRAGMA table_info(notes)")}
        if "deleted" not in cols:
            self.conn.execute(
                "ALTER TABLE notes ADD COLUMN deleted INTEGER NOT NULL "
                "DEFAULT 0")
            self.conn.commit()
            log.info("migrated notes.db: added soft-delete column")

    def list_notes(self):
        # COALESCE, not `deleted=0`: a row written before the migration by a
        # build that predates the DEFAULT would read NULL, and NULL=0 is NULL,
        # which would silently hide a live note.
        return list(self.conn.execute(
            "SELECT * FROM notes WHERE COALESCE(deleted, 0) = 0 "
            "ORDER BY updated ASC"))

    def list_trash(self):
        return list(self.conn.execute(
            "SELECT * FROM notes WHERE COALESCE(deleted, 0) <> 0 "
            "ORDER BY deleted DESC"))

    def get(self, nid):
        return self.conn.execute("SELECT * FROM notes WHERE id=?",
                                 (nid,)).fetchone()

    def create(self, color="yellow", x=120, y=120):
        nid = uuid.uuid4().hex[:12]; ts = int(time.time())
        self.conn.execute(
            "INSERT INTO notes(id,body,color,x,y,w,h,tilt,created,updated) "
            "VALUES(?,?,?,?,?,?,?,?,?,?)",
            (nid, "", color, x, y, 220, 200,
             random.uniform(-7, 7), ts, ts))
        self.conn.commit(); return nid

    def update(self, nid, **kw):
        if not kw: return
        cols = ", ".join(f"{k}=?" for k in kw)
        vals = list(kw.values()) + [int(time.time()), nid]
        self.conn.execute(f"UPDATE notes SET {cols}, updated=? WHERE id=?",
                          vals)
        self.conn.commit()

    def delete(self, nid):
        """SOFT delete -- the row survives, wearing a tombstone timestamp.

        ⚠ THIS USED TO BE AN UNCONDITIONAL `DELETE FROM notes`. One misclick
        of the small hand-drawn X in a note's top-right corner -- no
        confirmation, no trash, no undo -- and the writing was gone from the
        disk forever. Nothing else in this app can cost the owner anything
        irreversible; this could, silently, in one click, and the crumple
        animation made it look deliberate. It is now a tombstone: the row
        stays, `list_notes` stops returning it, and Undo or the Trash window
        puts it back. `purge` is the only thing left that really deletes,
        and it is only ever reached from a two-step confirm.
        """
        self.conn.execute("UPDATE notes SET deleted=? WHERE id=?",
                          (int(time.time()), nid))
        self.conn.commit()

    def restore(self, nid):
        self.conn.execute("UPDATE notes SET deleted=0 WHERE id=?", (nid,))
        self.conn.commit()

    def purge(self, nid):
        """The real DELETE. Two-step confirm at the call site, always."""
        self.conn.execute("DELETE FROM notes WHERE id=?", (nid,))
        self.conn.commit()


# ═══════════════════════════════════════════════════════════════════════════════
#  Sketch button (used only on the toolbar)
# ═══════════════════════════════════════════════════════════════════════════════
class SketchButton(Gtk.DrawingArea):
    __gsignals__ = {"clicked": (GObject.SignalFlags.RUN_FIRST, None, ())}

    def __init__(self, label, *, width=120, height=28, color=NEON_PINK,
                 tooltip=None, primary=False):
        super().__init__()
        self.label, self.color, self.primary = label, color, primary
        self._hover = False; self._press = False
        self.set_size_request(width, height)
        try: self.set_content_width(width); self.set_content_height(height)
        except Exception: pass
        self.set_draw_func(self._draw)
        if tooltip: self.set_tooltip_text(tooltip)
        # ⚠ THE KEYBOARD COULD NOT REACH THIS CONTROL AT ALL. A
        # DrawingArea is not focusable by default, so every button in this
        # window — New note, Trash, Undo, Restore, Delete forever — was
        # mouse-only, and `focus-visible` was not "dim", it was absent.
        # The brief lists hover AND keyboard focus together as the states
        # missing everywhere (sec.4); this is the harder half, because a
        # CSS ring cannot help a widget that never takes focus.
        self._kbd = False
        self.set_focusable(True)
        self.set_can_focus(True)
        self.update_property(
            [Gtk.AccessibleProperty.LABEL], [str(label)])
        fc = Gtk.EventControllerFocus()
        fc.connect("enter", lambda *a: (setattr(self, "_kbd", True),
                                        self.queue_draw()))
        fc.connect("leave", lambda *a: (setattr(self, "_kbd", False),
                                        self.queue_draw()))
        self.add_controller(fc)
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._on_key)
        self.add_controller(kc)
        gc = Gtk.GestureClick(); gc.set_button(1)
        gc.connect("pressed", lambda *a: (setattr(self,"_press",True), self.queue_draw()))
        gc.connect("released", self._release)
        self.add_controller(gc)
        mc = Gtk.EventControllerMotion()
        mc.connect("enter", lambda *a: (setattr(self,"_hover",True), self.queue_draw()))
        mc.connect("leave", lambda *a: (setattr(self,"_hover",False),
                                        setattr(self,"_press",False), self.queue_draw()))
        self.add_controller(mc)
        self.set_cursor(Gdk.Cursor.new_from_name("pointer"))

    def _release(self, *a):
        was = self._press; self._press = False; self.queue_draw()
        if was: self.emit("clicked")

    def _on_key(self, _c, keyval, _code, _state):
        """Space / Enter press this button, the way a GtkButton does."""
        if keyval in (Gdk.KEY_space, Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self.emit("clicked")
            return True
        return False

    def _draw(self, area, cr, w, h, _=None):
        c = self.color
        # ⚠ HOVER, PRESS AND FOCUS ALL MOVE THE ALPHA OF ONE RUNG. They do
        # not swap the colour, and none of them paints a filled plate: the
        # face stays near-black with the rung laid over it. That is the
        # widgets' own rule (`WidgetChip`: seam 0.45 -> 0.85 and nothing
        # else moves) and sec.8.1 of the brief states it outright — "a
        # state is a layer ON the material, never a replacement for it".
        a = 0.25 if self.primary else 0.10
        if self._press: a += 0.18
        elif self._hover: a += 0.10
        cr.set_source_rgba(*c, a); cr.rectangle(2, 2, w-4, h-4); cr.fill()
        edge = 0.95 if (self._hover or self._kbd) else 0.75
        cr.set_source_rgba(*c, edge)
        cr.set_line_width(1.4 if self.primary else 1.1)
        sketch_rect(cr, 1.5, 1.5, w-3, h-3, jitter=0.55,
                    key=("btn", id(self), w, h))
        layout = PangoCairo.create_layout(cr)
        fd = Pango.FontDescription()
        fd.set_family("Inter Display"); fd.set_size(int(14 * Pango.SCALE))
        fd.set_weight(Pango.Weight.BOLD if self.primary else Pango.Weight.NORMAL)
        layout.set_font_description(fd); layout.set_text(self.label, -1)
        tw, th = layout.get_pixel_size()
        cr.set_source_rgba(0.945, 0.922, 0.941,
                           1.0 if (self._hover or self._kbd) else 0.92)
        cr.move_to((w-tw)/2, (h-th)/2); PangoCairo.show_layout(cr, layout)
        # The keyboard's own mark, OUTSIDE the button's line so it reads as
        # a ring rather than as a second border. Glacier peak, the rung the
        # whole build rings focus at — resolved, never typed.
        if self._kbd:
            cr.set_line_width(2.0)
            cr.set_source_rgba(*_cairo_rgba(_P_GLACIER_PEAK))
            cr.rectangle(0.0, 0.0, w, h)
            cr.stroke()


# ═══════════════════════════════════════════════════════════════════════════════
#  Sticky note widget — Cairo paper + overlaid TextView for INLINE editing
# ═══════════════════════════════════════════════════════════════════════════════
class StickyNote(Gtk.Overlay):
    __gsignals__ = {
        "moved":       (GObject.SignalFlags.RUN_FIRST, None, (str, float, float)),
        "drag-step":   (GObject.SignalFlags.RUN_FIRST, None, (str, float, float)),
        "selected":    (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "delete":      (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "color-cycle": (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "text-saved":  (GObject.SignalFlags.RUN_FIRST, None, (str, str)),
    }

    PADDING = 18

    def __init__(self, note: sqlite3.Row):
        super().__init__()
        self.nid  = note["id"]
        self.note = dict(note)
        self.tilt_target = float(note["tilt"] or 0)
        self.tilt        = self.tilt_target
        self.w    = float(note["w"]); self.h = float(note["h"])
        self.editing  = False
        self.dragging = False
        self.hover    = False
        self.selected = False
        self.lift     = 0.0
        self.entrance = 0.0
        self.fade     = 1.0; self.crumple = 0.0
        self._press_x = 0.0; self._press_y = 0.0
        self._last_click_t = 0.0
        self._anim_lift = None
        self._anim_tilt = None

        self._refresh_size()

        # ── bottom layer: Cairo paper ──
        self.paper = Gtk.DrawingArea()
        self.paper.set_draw_func(self._draw)
        self.set_child(self.paper)

        # ── overlay: inline editor (hidden until double-clicked) ──
        self.tv = Gtk.TextView()
        self.tv.set_visible(False)
        self.tv.add_css_class("nyx-sticky-text")
        self.tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.tv.set_top_margin(8); self.tv.set_bottom_margin(8)
        self.tv.set_left_margin(6); self.tv.set_right_margin(6)
        self.tv.set_halign(Gtk.Align.CENTER)
        self.tv.set_valign(Gtk.Align.CENTER)
        self.tv.set_size_request(int(self.w - 36), int(self.h - 50))
        self.buf = self.tv.get_buffer()
        self.buf.set_text(self.note.get("body") or "")
        self.add_overlay(self.tv)

        fc = Gtk.EventControllerFocus()
        fc.connect("leave", lambda *a: self.end_edit())
        self.tv.add_controller(fc)
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed", self._key)
        self.tv.add_controller(kc)

        # ── paper gestures (drag handles both click + drag) ──
        gd = Gtk.GestureDrag(); gd.set_button(1)
        gd.connect("drag-begin",  self._drag_begin)
        gd.connect("drag-update", self._drag_update)
        gd.connect("drag-end",    self._drag_end)
        self.paper.add_controller(gd)
        mc = Gtk.EventControllerMotion()
        mc.connect("enter", self._enter); mc.connect("leave", self._leave)
        self.paper.add_controller(mc)
        self.paper.set_cursor(Gdk.Cursor.new_from_name("pointer"))
        self._drag_started = False
        self._suppress_click = False

        # entrance pop-in
        def step():
            self.entrance += 0.10
            if self.entrance >= 1: self.entrance = 1; self.paper.queue_draw(); return False
            self.paper.queue_draw(); return True
        GLib.timeout_add(16, step)

    # ── geometry ────────────────────────────────────────────────────────────
    def _refresh_size(self):
        slop = 36 + abs(math.sin(math.radians(max(7, abs(self.tilt_target)))))\
               * max(self.w, self.h)
        wx = int(self.w + slop * 2); wy = int(self.h + slop * 2)
        self.set_size_request(wx, wy)
        try: self.set_content_width(wx); self.set_content_height(wy)
        except Exception: pass

    def update_from_row(self, n):
        was_edit = self.editing
        self.note = dict(n); self.tilt_target = float(n["tilt"] or 0)
        if not was_edit: self.tilt = self.tilt_target
        self.w = float(n["w"]); self.h = float(n["h"])
        self._refresh_size()
        if not was_edit: self.buf.set_text(self.note.get("body") or "")
        self.paper.queue_draw()

    # ── animations ──────────────────────────────────────────────────────────
    def _set_lift(self, target):
        if self._anim_lift:
            try: GLib.source_remove(self._anim_lift)
            except Exception: pass
            self._anim_lift = None
        def step():
            d = target - self.lift
            if abs(d) < 0.02: self.lift = target; self.paper.queue_draw(); return False
            self.lift += d * 0.28; self.paper.queue_draw(); return True
        self._anim_lift = GLib.timeout_add(16, step)

    def _animate_tilt(self, target):
        if self._anim_tilt:
            try: GLib.source_remove(self._anim_tilt)
            except Exception: pass
            self._anim_tilt = None
        def step():
            d = target - self.tilt
            if abs(d) < 0.15:
                self.tilt = target; self.paper.queue_draw(); return False
            self.tilt += d * 0.30; self.paper.queue_draw(); return True
        self._anim_tilt = GLib.timeout_add(16, step)

    def start_fade(self, on_done):
        def step():
            self.crumple += 0.08; self.fade = max(0.0, 1.0 - self.crumple)
            if self.crumple >= 1: on_done(); return False
            self.paper.queue_draw(); return True
        GLib.timeout_add(16, step)

    # ── coord transforms ────────────────────────────────────────────────────
    def _local_to_note(self, lx, ly):
        cx = self.get_allocated_width()/2; cy = self.get_allocated_height()/2
        rad = -math.radians(self.tilt)
        sx = lx - cx; sy = ly - cy
        rx = sx*math.cos(rad) - sy*math.sin(rad)
        ry = sx*math.sin(rad) + sy*math.cos(rad)
        return rx + self.w/2, ry + self.h/2

    def _hits_note(self, lx, ly):
        nx, ny = self._local_to_note(lx, ly)
        return 0 <= nx <= self.w and 0 <= ny <= self.h

    def _hits_close(self, lx, ly):
        nx, ny = self._local_to_note(lx, ly)
        return math.hypot(nx - (self.w - 14), ny - 14) <= 12

    def _hits_color(self, lx, ly):
        nx, ny = self._local_to_note(lx, ly)
        return math.hypot(nx - 14, ny - 14) <= 10

    # ── events ──────────────────────────────────────────────────────────────
    def _enter(self, *a):
        self.hover = True; self._set_lift(1.0)
    def _leave(self, *a):
        self.hover = False; self._set_lift(0.0)

    def _key(self, ctrl, keyval, *a):
        if keyval == Gdk.KEY_Escape:
            self.end_edit(); return True
        return False

    def _drag_begin(self, ctrl, x, y):
        self._drag_started = False
        self._suppress_click = False
        self._press_x, self._press_y = x, y
        if self.editing:
            self._suppress_click = True; return
        if not self._hits_note(x, y):
            self._suppress_click = True; return
        # corner buttons handled on release (drag-end), not here, so a
        # tiny drag still counts as a click on them.
        if self._hits_close(x, y) or self._hits_color(x, y):
            return
        # bring this note to front + select on press start
        self.emit("selected", self.nid)

    def _drag_update(self, ctrl, dx, dy):
        if self._suppress_click: return
        # corner buttons: don't move the note
        if self._hits_close(self._press_x, self._press_y): return
        if self._hits_color(self._press_x, self._press_y): return
        if not self._drag_started and (abs(dx) + abs(dy)) > 4:
            self._drag_started = True
            self._drag_extra = random.uniform(-3, 3)
            self.tilt += self._drag_extra
            self.paper.queue_draw()
        if self._drag_started:
            self.emit("drag-step", self.nid, dx, dy)

    def _drag_end(self, ctrl, dx, dy):
        if self._suppress_click: return
        if self._drag_started:
            self.tilt -= getattr(self, "_drag_extra", 0)
            self.emit("moved", self.nid, dx, dy)
            self._drag_started = False
            self.paper.queue_draw()
            return
        # treated as a click
        x, y = self._press_x, self._press_y
        if self._hits_close(x, y):
            self.emit("delete", self.nid); return
        if self._hits_color(x, y):
            self.emit("color-cycle", self.nid); return
        # double-click → inline edit
        now = time.monotonic()
        if now - self._last_click_t < 0.35:
            self.begin_edit()
            self._last_click_t = 0; return
        self._last_click_t = now

    # ── inline editing ──────────────────────────────────────────────────────
    def begin_edit(self):
        if self.editing: return
        self.editing = True
        self._animate_tilt(0.0)
        self.tv.set_size_request(int(self.w - 36), int(self.h - 50))
        self.tv.set_visible(True)
        self.buf.set_text(self.note.get("body") or "")
        # focus next tick so animation can start
        GLib.idle_add(lambda: (self.tv.grab_focus(), False)[1])
        self.paper.queue_draw()

    def end_edit(self):
        if not self.editing: return
        self.editing = False
        body = self.buf.get_text(self.buf.get_start_iter(),
                                 self.buf.get_end_iter(), False)
        self.note["body"] = body
        self.tv.set_visible(False)
        self._animate_tilt(self.tilt_target)
        self.paper.queue_draw()
        self.emit("text-saved", self.nid, body)

    # ── draw ────────────────────────────────────────────────────────────────
    def _color_rgb(self):
        c = COLOR_BY_KEY.get(self.note.get("color"), COLOR_BY_KEY["yellow"])
        return c["rgb"]
    def _shadow_rgb(self):
        c = COLOR_BY_KEY.get(self.note.get("color"), COLOR_BY_KEY["yellow"])
        return c["shadow"]

    def _draw(self, area, cr, w, h, _=None):
        try: self._draw_inner(cr, w, h)
        except Exception as e: log.error("draw err: %s", e)

    def _draw_inner(self, cr, w, h):
        cx, cy = w/2, h/2
        cr.save()
        cr.translate(cx, cy)
        scale = 0.5 + 0.5 * self.entrance + 0.04 * self.lift
        if self.crumple > 0: scale *= (1.0 - self.crumple * 0.5)
        cr.scale(scale, scale)
        cr.rotate(math.radians(self.tilt))
        cr.translate(-self.w/2, -self.h/2)

        col = self._color_rgb(); sh = self._shadow_rgb()
        # drop shadow
        sh_off = 4 + 6 * self.lift
        cr.set_source_rgba(0, 0, 0, 0.45 * self.fade)
        cr.rectangle(sh_off, sh_off, self.w, self.h); cr.fill()
        cr.set_source_rgba(*sh, 0.30 * self.fade)
        cr.rectangle(sh_off+1, sh_off+1, self.w, self.h); cr.fill()
        # paper body
        cr.set_source_rgba(*col, self.fade)
        cr.rectangle(0, 0, self.w, self.h); cr.fill()
        # paper texture
        cr.set_source_rgba(0, 0, 0, 0.04 * self.fade); cr.set_line_width(0.6)
        rng = _seed("paper", self.nid)
        for _ in range(int(self.w * self.h / 2200)):
            x0 = rng.uniform(0, self.w); y0 = rng.uniform(0, self.h)
            cr.move_to(x0, y0)
            cr.line_to(x0 + rng.uniform(-3, 3), y0 + rng.uniform(-3, 3))
            cr.stroke()
        # folded corner
        fold = 22
        cr.set_source_rgba(*sh, 0.55 * self.fade)
        cr.move_to(self.w, self.h - fold); cr.line_to(self.w, self.h)
        cr.line_to(self.w - fold, self.h); cr.close_path(); cr.fill()
        cr.set_source_rgba(min(col[0]+0.10,1), min(col[1]+0.10,1),
                           min(col[2]+0.10,1), self.fade)
        cr.move_to(self.w-2, self.h - fold + 2)
        cr.line_to(self.w-2, self.h-2); cr.line_to(self.w-fold+2, self.h-2)
        cr.close_path(); cr.fill()
        # hand-drawn border
        cr.set_source_rgba(0, 0, 0, 0.55 * self.fade); cr.set_line_width(1.4)
        sketch_rect(cr, 1, 1, self.w-2, self.h-2, jitter=0.7,
                    key=("border", self.nid))

        # color dot (top-left)
        cr.save()
        cr.set_source_rgba(*col, 0.95)
        cr.arc(14, 14, 8, 0, math.pi*2); cr.fill()
        cr.set_source_rgba(0, 0, 0, 0.7); cr.set_line_width(1.2)
        cr.arc(14, 14, 8, 0, math.pi*2); cr.stroke()
        cr.restore()

        # close X (top-right)
        cr.save()
        close_alpha = 0.85 if self.hover else 0.45
        cr.set_source_rgba(*DANGER_RED, close_alpha * 0.30)
        cr.arc(self.w - 14, 14, 10, 0, math.pi*2); cr.fill()
        cr.set_source_rgba(0, 0, 0, close_alpha)
        cr.set_line_width(1.6); cr.set_line_cap(cairo.LINE_CAP_ROUND)
        sketch_line(cr, self.w-19, 9,  self.w-9, 19, jitter=0.4,
                    key=("x1", self.nid))
        sketch_line(cr, self.w-9,  9,  self.w-19, 19, jitter=0.4,
                    key=("x2", self.nid))
        cr.restore()

        # body text — drawn here ONLY when not editing (TextView shows it otherwise)
        if not self.editing:
            text_color = (0.10, 0.08, 0.14, 0.95 * self.fade)
            body = self.note.get("body") or "(double-click to write…)"
            if not (self.note.get("body") or "").strip():
                text_color = (0.10, 0.08, 0.14, 0.40 * self.fade)
            draw_caveat(cr, self.PADDING, self.PADDING + 14, body,
                        size=18, color=text_color,
                        wrap_w=self.w - self.PADDING * 2)

        # selection halo
        if self.selected and not self.editing:
            cr.set_source_rgba(*NEON_PINK, 0.85); cr.set_line_width(2.4)
            sketch_rect(cr, -4, -4, self.w + 8, self.h + 8, jitter=0.9,
                        key=("sel", self.nid))
        cr.restore()


# ═══════════════════════════════════════════════════════════════════════════════
#  Color picker (for "New note")
# ═══════════════════════════════════════════════════════════════════════════════
class ColorPicker(Gtk.Window):
    def __init__(self, win):
        super().__init__(transient_for=win, title="pick color")
        self.win = win
        self.set_default_size(380, -1); self.set_modal(True)
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        outer.set_margin_start(16); outer.set_margin_end(16)
        outer.set_margin_top(16); outer.set_margin_bottom(16)
        self.set_child(outer)
        outer.append(Gtk.Label(label="pick a color for your new note",
                               xalign=0))
        flow = Gtk.FlowBox(); flow.set_max_children_per_line(7)
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        outer.append(flow)
        for c in NOTE_COLORS:
            btn = Gtk.Button()
            da = Gtk.DrawingArea()
            da.set_size_request(48, 48)
            try: da.set_content_width(48); da.set_content_height(48)
            except Exception: pass
            def make_draw(rgb, name):
                def _d(area, cr, w, h, _=None):
                    cr.set_source_rgba(0, 0, 0, 0.4)
                    cr.rectangle(7, 7, w-10, h-10); cr.fill()
                    cr.set_source_rgb(*rgb)
                    cr.rectangle(4, 4, w-10, h-10); cr.fill()
                    cr.set_source_rgba(0, 0, 0, 0.7); cr.set_line_width(1.2)
                    sketch_rect(cr, 4, 4, w-10, h-10, jitter=0.5, key=("cs", name))
                return _d
            da.set_draw_func(make_draw(c["rgb"], c["key"]))
            btn.set_child(da)
            btn.set_tooltip_text(c["name"])
            btn.connect("clicked",
                        lambda _b, k=c["key"]:
                        (self.win.create_note(k), self.close()))
            flow.append(btn)


# ═══════════════════════════════════════════════════════════════════════════════
#  Canvas (scrollable Fixed)
# ═══════════════════════════════════════════════════════════════════════════════
class Canvas(Gtk.Box):
    CANVAS_W = 4000
    CANVAS_H = 3000

    def __init__(self, win):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.win = win
        self.notes: Dict[str, StickyNote] = {}
        self.bg = Gtk.DrawingArea()
        self.bg.set_content_width(self.CANVAS_W)
        self.bg.set_content_height(self.CANVAS_H)
        self.bg.set_draw_func(self._draw_bg)
        self.fixed = Gtk.Fixed()
        self.fixed.set_size_request(self.CANVAS_W, self.CANVAS_H)
        self.fixed.put(self.bg, 0, 0)
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        sw.set_hexpand(True); sw.set_vexpand(True)
        sw.set_child(self.fixed); self.append(sw)
        self.scroller = sw
        # click on bg to deselect / commit any open editor
        gc = Gtk.GestureClick(); gc.set_button(1)
        gc.connect("pressed", self._bg_click)
        self.bg.add_controller(gc)

    def _bg_click(self, *a):
        for sn in self.notes.values():
            if sn.editing: sn.end_edit()
            sn.selected = False; sn.paper.queue_draw()

    def load_all(self):
        for nid, w in list(self.notes.items()):
            try: self.fixed.remove(w)
            except Exception: pass
        self.notes.clear()
        for n in self.win.db.list_notes():
            self.add_row(n)

    def add_row(self, n):
        sn = StickyNote(n)
        self.notes[n["id"]] = sn
        sn.connect("moved",       self._on_moved)
        sn.connect("drag-step",   self._on_drag_step)
        sn.connect("selected",    self._on_selected)
        sn.connect("delete",      lambda _w, nid: self.win.delete_note(nid))
        sn.connect("color-cycle", lambda _w, nid: self.win.cycle_color(nid))
        sn.connect("text-saved",  self._on_text_saved)
        ax = float(n["x"]) - (sn.get_size_request()[0] - sn.w) / 2
        ay = float(n["y"]) - (sn.get_size_request()[1] - sn.h) / 2
        sn._anchor_x = ax; sn._anchor_y = ay
        self.fixed.put(sn, int(ax), int(ay))
        # The board's empty mark is part of the BACKGROUND's draw, so the
        # background has to be told when the board stops being empty.
        # Without this the "NOTHING PINNED YET" card stays under the first
        # note the owner creates until something else happens to repaint.
        self.bg.queue_draw()

    def update_note(self, nid):
        sn = self.notes.get(nid)
        if not sn: return
        row = self.win.db.get(nid)
        if not row: return
        sn.update_from_row(row)
        ax = float(row["x"]) - (sn.get_size_request()[0] - sn.w) / 2
        ay = float(row["y"]) - (sn.get_size_request()[1] - sn.h) / 2
        sn._anchor_x = ax; sn._anchor_y = ay
        self.fixed.move(sn, int(ax), int(ay))

    def _on_drag_step(self, sn, nid, dx, dy):
        # live cursor follow during drag (no DB write yet)
        ax = sn._anchor_x + dx; ay = sn._anchor_y + dy
        self.fixed.move(sn, int(ax), int(ay))

    def _on_moved(self, sn, nid, dx, dy):
        row = self.win.db.get(nid)
        if not row: return
        nx = float(row["x"]) + dx; ny = float(row["y"]) + dy
        self.win.db.update(nid, x=nx, y=ny); self.update_note(nid)

    def _on_selected(self, sn, nid):
        for k, w in self.notes.items():
            if k != nid and w.editing: w.end_edit()
            w.selected = (k == nid); w.paper.queue_draw()
        # bring selected note to front so it's not hidden behind others
        try: self.fixed.set_child_above_sibling(sn, None)
        except Exception:
            try:
                self.fixed.remove(sn)
                self.fixed.put(sn, int(sn._anchor_x), int(sn._anchor_y))
            except Exception: pass

    def _on_text_saved(self, sn, nid, body):
        self.win.db.update(nid, body=body)
        # the search filter matches on the body, so editing a note has to
        # re-run it -- otherwise typing the search term INTO a note leaves
        # that note dimmed, which reads as the search being broken.
        self.win.apply_filter()

    def save_all_open_editors(self):
        for sn in self.notes.values():
            if sn.editing: sn.end_edit()

    def _draw_bg(self, area, cr, w, h, _=None):
        """THE BOARD, and it is 80% of this window.

        ⚠ MEASURED BEFORE IT WAS TOUCHED. On a 1280x720 capture the board
        covered 80.08% of the window at a single median (7,12,19) — one
        flat `BG_DEEP` fill with a 60px lattice of 0.8px dots at 4% alpha
        over it, which is not structure, it is a fill with a rumour on it.
        This is the app: everything else in the window is a 40px toolbar.
        It is also, on the owner's machine, usually EMPTY.
        A board with nothing pinned to it should still look like a board.

        ⚠ AND THE ANSWER IS NOT A FIELD OF ITS OWN. It was, for one day: a
        warm gold ramp and two orthogonal combs, painted here to drive down
        a "near-void %" ruler that has since been RETIRED. The ruler
        counted a dark ground as a defect, and the vitals widget — the
        reference this whole build is measured against — IS flat dark
        ground, so it rewarded exactly the change the owner did not want.
        Removed 2026-09-07 per docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md
        §3 / §7.1 / §8.1.

        ⚠ WHAT REPLACES IT IS NOT A SECOND INVENTION — IT IS THE SHARED
        MATERIAL, REPRODUCED. Every other surface in the build gets the
        widget ground from `nyxus_glass.glass_stack()`. A DrawingArea
        cannot inherit CSS layers, so this method composites the SAME
        tokens in the SAME order out of `nyxus_palette`: elevated floor,
        the swell ground ramping DARKER DOWNWARD (0.84 -> 0.89 -> 0.93),
        then the panel paint. §8.1: copy the METHOD, not the appearance.
        The board and a desktop widget are now the same construction, and
        when the palette moves they move together.

        ⚠ THE RAMP IS A FIXED PIXEL HEIGHT, NOT A FRACTION OF THE CANVAS
        AND NOT THE VIEWPORT EITHER. Both wrong answers were tried in one
        hour. A fraction of the 4000x3000 canvas puts the whole gradient
        somewhere the owner is not looking. Measuring the scroller looks
        right and is not: on the FIRST draw the scroller is not allocated
        yet, so the ramp came out ~169px long, and a 0.84 -> 0.93 ramp
        compressed into 169px reads as a HORIZONTAL SEAM across the board
        — photographed at 15:27, edge to edge, a third of the way down. A
        seam in the middle of a surface is the one artifact that cannot be
        explained as design. `GlassEdge.qml` already states the rule this
        breaks: pixel heights, never a fraction of the host. So: one
        constant, EXTEND_PAD past it, deterministic on every draw.

        ⚠ THE 4000x3000 CANVAS IS ALSO WHY THERE IS NO NOISE SURFACE HERE.
        This area is TWELVE MEGAPIXELS. An ImageSurface keyed to widget
        size would be a 48 MB buffer built on the UI thread; cairo
        gradients and a lattice cost nothing per pixel and are clipped to
        the exposed region by the scroller.
        """
        # The visible surface. Only the EMPTY-BOARD HINT is placed against
        # it — the ground ramp is the constant above, for the reason in the
        # docstring.
        vw, vh = w, h
        try:
            vw = max(1, self.scroller.get_width() or w)
            vh = max(1, self.scroller.get_height() or h)
        except Exception:
            pass
        ramp_h = BOARD_RAMP_H

        # 1 · THE SHARED MATERIAL. `glass_stack()`'s floor and its two
        #     ground layers, composited bottom-up in Cairo. Nothing here is
        #     typed: every value is a `nyxus_palette` token.
        cr.set_source_rgba(*_cairo_rgba(_P_ELEVATED))
        cr.rectangle(0, 0, w, h)
        cr.fill()
        swell = cairo.LinearGradient(0, 0, 0, ramp_h)
        swell.add_color_stop_rgba(0.0, *_cairo_rgba(_P_SWELL_TOP))
        swell.add_color_stop_rgba(0.5, *_cairo_rgba(_P_SWELL_MID))
        swell.add_color_stop_rgba(1.0, *_cairo_rgba(_P_SWELL_FOOT))
        # ⚠ EXTEND_PAD EXPLICITLY. The ramp is sized to the VIEWPORT and the
        # canvas is 3000px tall, so everything below the fold is painted by
        # whatever cairo does past the last stop. PAD holds the foot value,
        # which is what "ramps darker downward and then stays there" means;
        # anything else draws a visible horizontal seam across the board at
        # the ramp's end, and a seam in the middle of a surface is the one
        # artifact that cannot be explained as design.
        swell.set_extend(cairo.EXTEND_PAD)
        cr.set_source(swell)
        cr.rectangle(0, 0, w, h)
        cr.fill()
        cr.set_source_rgba(*_cairo_rgba(_P_PANEL_MID))
        cr.rectangle(0, 0, w, h)
        cr.fill()

        # 2 · the pin lattice, kept — it is this app's own mark — but lit
        #     rather than whispered, and each dot now has a shadow under it
        #     so it reads as a hole in the board instead of a speck.
        for x in range(0, w, 60):
            for y in range(0, h, 60):
                cr.set_source_rgba(0, 0, 0, 0.30)
                cr.arc(x, y + 0.7, 1.5, 0, math.pi * 2)
                cr.fill()
                cr.set_source_rgba(*NEON_PINK, 0.13)
                cr.arc(x, y, 1.3, 0, math.pi * 2)
                cr.fill()

        # 3 · THE GLASS EDGE, at the head of the board — `GlassEdge.qml`'s
        #     crown / lip / sheen, the layers that give a widget its lift.
        #     ⚠ PIXEL HEIGHTS, NEVER A FRACTION OF THE HOST. That is the
        #     rule `GlassEdge.qml` states in as many words ("3 px and 30 px
        #     on an 84 px bar and on an 840 px Swell"), and it is why the
        #     invented white-to-black vignette that used to sit here is
        #     gone: that scaled with the surface, so it was a different
        #     object at every board size and matched no widget at any of
        #     them.
        cr.set_source_rgba(*_cairo_rgba(_P_CROWN))
        cr.rectangle(0, 0, w, 1)
        cr.fill()
        lip = cairo.LinearGradient(0, 1, 0, 4)
        lip.add_color_stop_rgba(0.0, *_cairo_rgba(_P_LIP))
        lip.add_color_stop_rgba(1.0, *_cairo_rgba(_P_LIP, 0.0))
        cr.set_source(lip)
        cr.rectangle(0, 1, w, 3)
        cr.fill()
        sheen = cairo.LinearGradient(0, 4, 0, 34)
        sheen.add_color_stop_rgba(0.0, *_cairo_rgba(_P_SHEEN))
        sheen.add_color_stop_rgba(1.0, *_cairo_rgba(_P_SHEEN, 0.0))
        cr.set_source(sheen)
        cr.rectangle(0, 4, w, 30)
        cr.fill()

        # 4 · WHAT BELONGS IN THE EMPTINESS. An empty board is the state
        #     the owner actually has, and until now it said nothing at all
        #     — 80% of a window with no message in it. A pinned card with
        #     no writing on it is the quietest way to say "one of these
        #     goes here": the shape of the thing that is missing, drawn in
        #     the ground's own values so it is furniture, not a control.
        #     ⚠ NOT a bright empty-state panel. This is a hint about a
        #     surface, and rule 3 gives the window one bright thing — which
        #     is the New note button, three inches above it.
        try:
            if not self.notes:
                cx, cy = vw * 0.5, min(h, vh) * 0.46
                cr.save()
                cr.translate(cx, cy)
                cr.rotate(-0.045)
                cr.set_source_rgba(0, 0, 0, 0.26)
                cr.rectangle(-84, -60, 168, 132)
                cr.fill()
                # ⚠ RESOLVED, NOT RETYPED. This used to be two loose warm
                #     float triples — a third colour family in a window
                #     that has one. The ghost card is the material plus the
                #     build's own seam, which is what a real card is.
                cr.set_source_rgba(*_cairo_rgba(_P_PANEL_MID))
                cr.rectangle(-80, -64, 160, 128)
                cr.fill()
                cr.set_line_width(1.2)
                cr.set_dash([5.0, 5.0])
                cr.set_source_rgba(*_cairo_rgba(_P_SEAM, 0.34))
                cr.rectangle(-80, -64, 160, 128)
                cr.stroke()
                cr.set_dash([])
                for i in range(4):
                    cr.set_source_rgba(1, 1, 1, 0.045)
                    cr.rectangle(-58, -30 + i * 20, 116 - i * 22, 5)
                    cr.fill()
                cr.restore()
                cr.select_font_face("Inter", cairo.FONT_SLANT_NORMAL,
                                    cairo.FONT_WEIGHT_NORMAL)
                cr.set_font_size(12.0)
                msg = "NOTHING PINNED YET"
                ext = cr.text_extents(msg)
                cr.move_to(cx - ext.width / 2.0, cy + 108)
                cr.set_source_rgba(0.745, 0.659, 0.733, 0.34)
                cr.show_text(msg)
        except Exception:
            pass


# ═══════════════════════════════════════════════════════════════════════════════
#  Trash — where a deleted note waits, and the only place it can really die
# ═══════════════════════════════════════════════════════════════════════════════
class TrashWindow(Gtk.Window):
    """Restore a deleted note, or remove it for good, with no terminal.

    The undo strip covers the misclick you notice immediately. This covers
    the one you notice tomorrow: nothing is auto-purged, so every note ever
    deleted is listed here until somebody presses the same button twice.
    """

    def __init__(self, win):
        super().__init__(transient_for=win, title="Deleted notes")
        self.win = win
        self.set_modal(True)
        self.set_default_size(560, 460)
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        outer.add_css_class("nyx-bg")
        outer.set_margin_start(18); outer.set_margin_end(18)
        outer.set_margin_top(16); outer.set_margin_bottom(16)
        self.set_child(outer)
        head = Gtk.Label(label="\U0001f5d1  Deleted notes", xalign=0)
        head.add_css_class("nyx-headline")
        outer.append(head)
        sub = Gtk.Label(xalign=0, label="NOTHING IS THROWN AWAY UNTIL YOU "
                                        "SAY SO HERE")
        sub.add_css_class("nyx-meta")
        outer.append(sub)
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_vexpand(True)
        self.list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        sw.set_child(self.list)
        outer.append(sw)
        self.reload()

    def reload(self):
        child = self.list.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.list.remove(child)
            child = nxt
        rows = self.win.db.list_trash()
        if not rows:
            empty = Gtk.Label(label="The trash is empty.", xalign=0)
            empty.add_css_class("nyx-meta")
            empty.set_margin_top(16)
            self.list.append(empty)
            return
        for r in rows:
            self.list.append(self._row(r))

    def _row(self, r):
        row = Gtk.Box(spacing=10)
        row.add_css_class("nyx-trashrow")

        col = COLOR_BY_KEY.get(r["color"], COLOR_BY_KEY["yellow"])["rgb"]
        swatch = Gtk.DrawingArea()
        swatch.set_size_request(22, 22)
        swatch.set_valign(Gtk.Align.CENTER)
        def _d(area, cr, w, h, _=None, rgb=col, key=r["id"]):
            cr.set_source_rgb(*rgb)
            cr.rectangle(2, 2, w - 4, h - 4); cr.fill()
            cr.set_source_rgba(0, 0, 0, 0.7); cr.set_line_width(1.1)
            sketch_rect(cr, 2, 2, w - 4, h - 4, jitter=0.5, key=("tr", key))
        swatch.set_draw_func(_d)
        row.append(swatch)

        col_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        col_box.set_hexpand(True)
        body = " ".join(((r["body"] or "").split())) or "(empty note)"
        lbl = Gtk.Label(label=body, xalign=0)
        lbl.add_css_class("nyx-trashbody")
        lbl.set_ellipsize(Pango.EllipsizeMode.END)
        lbl.set_max_width_chars(34)
        col_box.append(lbl)
        when = Gtk.Label(xalign=0, label="deleted " + time.strftime(
            "%b %d, %H:%M", time.localtime(int(r["deleted"] or 0))))
        when.add_css_class("nyx-trashwhen")
        col_box.append(when)
        row.append(col_box)

        rest = SketchButton("Restore", width=92, height=26,
                            color=NEON_GREEN, primary=True,
                            tooltip="Put this note back on the canvas")
        rest.connect("clicked", lambda _b, nid=r["id"]: self._restore(nid))
        rest.set_valign(Gtk.Align.CENTER)
        row.append(rest)

        # Two-step, because this is the only irreversible button in the app.
        forever = SketchButton("Delete forever", width=132, height=26,
                               color=DANGER_RED,
                               tooltip="Remove this note from the database")
        forever.set_valign(Gtk.Align.CENTER)
        forever._armed = False
        def on_forever(_b, btn=forever, nid=r["id"]):
            if not btn._armed:
                btn._armed = True
                btn.label = "Really? Click again"
                btn.queue_draw()
                GLib.timeout_add_seconds(6, lambda: (
                    setattr(btn, "_armed", False),
                    setattr(btn, "label", "Delete forever"),
                    btn.queue_draw(), False)[3])
                return
            self.win.db.purge(nid)
            self.win._refresh_count()
            self.reload()
        forever.connect("clicked", on_forever)
        row.append(forever)
        return row

    def _restore(self, nid):
        self.win.db.restore(nid)
        self.win.note_restored(nid)
        self.win._refresh_count()
        self.reload()


# ═══════════════════════════════════════════════════════════════════════════════
#  Main window
# ═══════════════════════════════════════════════════════════════════════════════
class StickiesWindow(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title=APP_NAME)
        self.set_default_size(WIN_W, WIN_H)
        self.db = DB()
        self._undo_stack = []
        self._undo_timer = 0
        self._build_css()
        self._build_layout()
        self.canvas.load_all()
        self.apply_filter()
        sc = Gtk.ShortcutController()
        sc.set_scope(Gtk.ShortcutScope.GLOBAL)
        sc.add_shortcut(Gtk.Shortcut.new(
            Gtk.ShortcutTrigger.parse_string("<Control>z"),
            Gtk.CallbackAction.new(lambda *_: self._undo_shortcut())))
        sc.add_shortcut(Gtk.Shortcut.new(
            Gtk.ShortcutTrigger.parse_string("<Control>f"),
            Gtk.CallbackAction.new(
                lambda *_: (self.search_e.grab_focus(), True)[1])))
        self.add_controller(sc)
        try: _nyx_install_chrome(self, page_key="_stickies")
        except Exception: pass
        self.connect("close-request", self._on_close)

    def _on_close(self, *a):
        # auto-save: commit any open editor before exit
        self.canvas.save_all_open_editors()
        return False

    def _build_css(self):
        # HOME HUD language + graffiti voice from the shared palette.
        # ══ THIS APP'S IDENTITY ═══════════════════════════════════════
        # Stickies is GOLD, with Terminal, Notes, Notepad and Calculator:
        # scraps of text you wrote, on paper.
        #
        # ⚠ IT WAS ALREADY GOLD, AND THAT IS THE FINDING RATHER THAN THE
        # FIX. This file reached into `HUD_PALETTE["gold"]` directly and got
        # ONE stop, #9b621b, which it then used for the headline, its glow
        # and the toolbar seam alike — one flat value doing three jobs,
        # which is precisely the "plain and bla stuck to a single color"
        # complaint. Routing it through `app_accent`/`accent_depth` changes
        # no family and every rung: the headline moves UP to `lit`, the seam
        # sits at `chosen`, and the band gets a `panel` ground it never had.
        #
        # ⚠ AND UNLIKE NOTES AND NOTEPAD, NOTHING HERE MEANS GOLD. A
        # sticky's colour is the PAPER (NOTE_COLORS), drawn in Cairo and
        # chosen per note by the owner; it is not a state and it is not on
        # the gold ramp. So Stickies, like Calculator, is free to put its
        # accent on type. That is the gold-on-gold ruling applied in the
        # direction where it costs nothing.
        try:
            from nyxus_palette import HUD_PALETTE as _hp, \
                install_hud_css as _ihc, neon_flicker_css as _nfc, \
                app_accent as _aa, accent_depth as _ad
        except Exception:
            _hp = {"pink": "#ae206c", "gold": "#9b621b"}
            _ihc = None
            def _nfc(): return ""
            def _aa(_i): return {"deep": "#50310b", "base": "#9b621b",
                                 "glow": "#d8a464"}
            # Degrades to the family's accent.json stops; the derived
            # rungs are computed, not literals (gate 13q11).
            def _ad(_i): return {"ground": "#50310b", "panel": "#50310b",
                                 "card": "#50310b", "chosen": "#9b621b",
                                 "lit": "#d8a464"}
        # `_hp` is defined in both branches of the import above and
        # always carries "pink", so the hex that used to sit here as a
        # second default was a LIVE retyped colour, not a fallback.
        pink = _hp["pink"]
        _d = _ad("stickies")
        a_panel, a_card = _d["panel"], _d["card"]
        a_lit = _d["lit"]
        css = f"""
* {{ font-family: 'Inter Display', 'Inter Display', cursive; }}
/* ⚠ 2026-08-28, THE BODY IS TWO LAYERS, NOT ONE FILL.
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
window, .nyx-bg {{
    background-color: rgba(1, 3, 4, 0.98);
    background-image:
        linear-gradient(to bottom,
            rgba(2, 4, 5, 0.84)   0%,
            rgba(1, 3, 4, 0.89)  50%,
            rgba(1, 2, 4, 0.93) 100%),
        linear-gradient(to bottom, rgba(7, 6, 9, 0.34), rgba(7, 6, 9, 0.34));
    color: #f4f0f4;
}}
/* THE LADDER, not one stop three times. The band stands on `panel`, its
   seam is `lit`, and the headline is `lit` too but as TYPE rather than as
   an edge — three depths of one hue, which is the difference between an app
   with a colour and an app dipped in one. */
/* ⚠ 0.26, DOWN FROM 0.72 — 2026-09-07. MEASURED over this band's own
   ground rgba(3, 7, 9), against the widget card body ELEVATED (7, 19, 24),
   which is what a raised surface in this build looks like:

       alpha   composited     HLS L   HLS S
       0.72    (58, 37, 10)   0.133   0.706    <- shipped
       0.26    (23, 18, 10)   0.065   0.394    <- now
       ELEVATED (7, 19, 24)   0.061     —      <- the reference

   The owner's ruling today: A SURFACE IS NEAR-BLACK, and the colour lives
   on the things standing on it — "the other colors break it all up" is
   about the details, not the ground. At 0.72 this band was a brown plate,
   which is the window-scale defect he rejected today reappearing at band
   scale. At 0.26 it sits at the material's own lightness with a warm cast.
   The identity did not get quieter, it MOVED: the seam below is still
   `lit`, the headline is still `lit` type with its glow, and this app is
   free to spend the accent on type because nothing here MEANS gold.
   Hue unchanged; only the alpha moved. Notes and Notepad's identity bands
   moved the same way in the same pass. */
.nyx-toolbar {{
    background-color: rgba(7, 6, 9, 0.93);
    background-image: linear-gradient(to bottom,
        alpha({a_card}, 0.26), alpha(#050407, 0.30));
    padding: 4px 10px;
    border-top: 1px solid alpha({a_lit}, 0.20);
    border-bottom: 1px solid alpha({a_lit}, 0.45); }}
.nyx-headline {{ font-family: 'Permanent Marker', cursive; color: {a_lit};
    text-shadow: 0 0 10px alpha({a_lit}, 0.55), 0 0 24px alpha({a_card}, 0.45);
    font-size: 18px; }}
.nyx-meta {{ font-family: 'JetBrains Mono', monospace;
    color: rgba(241, 236, 240,0.45); font-size: 10px;
    letter-spacing: 0.14em; }}
.nyx-sticky-text, .nyx-sticky-text text {{
    background-color: transparent;
    background-image: none;
    color: #131015;
    caret-color: #131015;
    font-family: 'Caveat', 'Inter Display', cursive;
    font-size: 20px;
}}
.nyx-sticky-text {{ border: none; }}
/* ── SEARCH, UNDO, TRASH ─────────────────────────────────────────────
 * Stickies is free to put the accent on TYPE (nothing in this window means
 * gold -- a sticky's colour is the paper, drawn in Cairo), so the undo
 * strip says what it has to say in `lit` instead of whispering it in grey.
 * The strip is built like the toolbar one rung down, so it reads as the
 * same band opening rather than as a card landing on the canvas. */
.nyx-search {{
    background-color: rgba(0, 0, 0, 0.42);
    background-image: none;
    color: #f4f0f4;
    border: 1px solid alpha({a_lit}, 0.24);
    border-radius: 10px;
    min-height: 26px;
    font-family: 'Inter Display', 'Inter', sans-serif;
    font-size: 13px;
}}
.nyx-search:focus-within {{ border-color: alpha({a_lit}, 0.55); }}
.nyx-undobar {{
    background-color: rgba(7, 6, 9, 0.93);
    background-image: linear-gradient(to bottom,
        alpha({a_panel}, 0.55), alpha(#050407, 0.30));
    border-bottom: 1px solid alpha({a_lit}, 0.35);
    padding: 6px 12px;
}}
.nyx-undotext {{
    color: {a_lit};
    font-family: 'JetBrains Mono', monospace;
    font-size: 11px;
    letter-spacing: 0.10em;
}}
.nyx-trashrow {{
    padding: 8px 6px;
    border-bottom: 1px solid alpha({a_lit}, 0.16);
}}
.nyx-trashbody {{
    color: #f4f0f4;
    font-family: 'Caveat', 'Inter Display', cursive;
    font-size: 17px;
}}
.nyx-trashwhen {{
    color: rgba(241, 236, 240, 0.45);
    font-family: 'JetBrains Mono', monospace;
    font-size: 10px;
    letter-spacing: 0.08em;
}}
scrollbar slider {{ background-color: alpha({pink}, 0.35);
    border-radius: 6px;
    min-width: 6px; min-height: 6px; }}
scrollbar {{ background-color: transparent; }}
""" + _nfc()
        if _ihc is None or not _ihc(css):
            prov = Gtk.CssProvider()
            prov.load_from_data(css.encode())
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)

    def _build_layout(self):
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        root.add_css_class("nyx-bg"); self.set_child(root)
        # toolbar
        bar = Gtk.Box(spacing=10); bar.add_css_class("nyx-toolbar")
        root.append(bar)
        logo = Gtk.Label(label="🗒  Stickies"); logo.add_css_class("nyx-headline")
        logo.add_css_class("neon-flicker")
        bar.append(logo)
        new = SketchButton("＋ New note", width=120, height=28,
                           color=NEON_GREEN, primary=True,
                           tooltip="Create a new sticky note")
        new.connect("clicked", lambda _b: ColorPicker(self).present())
        bar.append(new)
        # ⚠ SEARCH. Up to 2026-09-07 this toolbar held the logo, "New note"
        # and a count, and there was no way at all to find a note -- on a
        # 4000x3000 canvas, with the notes scattered where they were dropped,
        # that means scrolling and reading every one. The bodies were already
        # in SQLite the whole time.
        self.search_e = Gtk.SearchEntry()
        self.search_e.set_placeholder_text("Search notes")
        self.search_e.add_css_class("nyx-search")
        self.search_e.set_hexpand(True)
        self.search_e.set_tooltip_text(
            "Show only the notes whose text contains this")
        self.search_e.connect("search-changed", lambda *_: self.apply_filter())
        bar.append(self.search_e)

        self.trash_btn = SketchButton("Trash", width=104, height=28,
                                      color=NEON_GREEN,
                                      tooltip="Deleted notes -- restore them "
                                              "or remove them for good")
        self.trash_btn.connect("clicked", lambda _b: TrashWindow(self).present())
        bar.append(self.trash_btn)

        self.count_lbl = Gtk.Label(label=""); self.count_lbl.add_css_class("nyx-meta")
        bar.append(self.count_lbl)

        # undo strip -- hidden until something is deleted
        self.undo_bar = Gtk.Box(spacing=10)
        self.undo_bar.add_css_class("nyx-undobar")
        self.undo_lbl = Gtk.Label(label="", xalign=0)
        self.undo_lbl.add_css_class("nyx-undotext")
        self.undo_lbl.set_hexpand(True)
        self.undo_bar.append(self.undo_lbl)
        undo_b = SketchButton("Undo", width=86, height=26, color=NEON_PINK,
                              primary=True,
                              tooltip="Put that note back (Ctrl+Z)")
        undo_b.connect("clicked", lambda _b: self.undo_delete())
        self.undo_bar.append(undo_b)
        dismiss_b = SketchButton("Dismiss", width=86, height=26,
                                 color=INK_DIM,
                                 tooltip="Hide this -- the note stays in "
                                         "the Trash either way")
        dismiss_b.connect("clicked", lambda _b: self._hide_undo())
        self.undo_bar.append(dismiss_b)
        self.undo_bar.set_visible(False)
        root.append(self.undo_bar)

        # canvas
        self.canvas = Canvas(self); root.append(self.canvas)
        self._refresh_count()

    def _refresh_count(self):
        """What is SHOWING against what EXISTS, plus how full the trash is.

        A count that says "12 notes" while nine of them are dimmed by a
        search is a lie about the canvas, so while a query is active the
        label states both numbers.
        """
        total = len(self.db.list_notes())
        q = (self.search_e.get_text() or "").strip().lower()
        if q:
            shown = sum(1 for sn in self.canvas.notes.values()
                        if q in (sn.note.get("body") or "").lower())
            self.count_lbl.set_text(f"{shown} of {total} showing")
        else:
            self.count_lbl.set_text(f"{total} note{'s' if total != 1 else ''}")
        n_tr = len(self.db.list_trash())
        self.trash_btn.label = f"Trash ({n_tr})" if n_tr else "Trash"
        self.trash_btn.queue_draw()

    def apply_filter(self):
        """Dim every note whose body does not contain the query.

        Dim rather than hide: the notes keep their places on the canvas, so
        clearing the box does not reshuffle the desk, and you can still see
        the shape of where things are. Non-matches also go insensitive --
        a note you cannot read is a note you must not accidentally edit or
        delete.
        """
        if not hasattr(self, "canvas"):
            return
        q = (self.search_e.get_text() or "").strip().lower()
        for sn in self.canvas.notes.values():
            hit = (not q) or (q in (sn.note.get("body") or "").lower())
            sn.set_opacity(1.0 if hit else 0.15)
            sn.set_sensitive(hit)
            if not hit and sn.editing:
                sn.end_edit()
        self._refresh_count()

    # ── undo the delete ────────────────────────────────────────────────────
    def _hide_undo(self):
        if self._undo_timer:
            try: GLib.source_remove(self._undo_timer)
            except Exception: pass
            self._undo_timer = 0
        self.undo_bar.set_visible(False)

    def _offer_undo(self, nid, body):
        """Show the undo strip for this deletion.

        ⚠ THE STRIP TIMING OUT IS NOT THE NOTE EXPIRING. The strip hides
        after 45s because a permanent bar is furniture, but the note stays in
        the Trash until somebody removes it deliberately -- there is no
        auto-purge in this app and there should not be one.
        """
        self._undo_stack.append(nid)
        snippet = " ".join((body or "").split())[:44] or "(empty note)"
        self.undo_lbl.set_text(f"DELETED  \u2014  {snippet}")
        self.undo_bar.set_visible(True)
        if self._undo_timer:
            try: GLib.source_remove(self._undo_timer)
            except Exception: pass
        self._undo_timer = GLib.timeout_add_seconds(
            45, lambda: (self.undo_bar.set_visible(False),
                         setattr(self, "_undo_timer", 0), False)[2])

    def undo_delete(self):
        """Put the most recently deleted note back on the canvas."""
        while self._undo_stack:
            nid = self._undo_stack.pop()
            row = self.db.get(nid)
            if row is None:          # purged from the Trash meanwhile
                continue
            self.db.restore(nid)
            row = self.db.get(nid)
            if nid not in self.canvas.notes:
                self.canvas.add_row(row)
            self.apply_filter()
            self._hide_undo()
            return True
        self._hide_undo()
        return False

    def _undo_shortcut(self):
        # Ctrl+Z belongs to the TextView while a note is open for editing.
        # Returning False here leaves the key to it instead of stealing it.
        if any(sn.editing for sn in self.canvas.notes.values()):
            return False
        return self.undo_delete()

    def note_restored(self, nid):
        """Called by the Trash window after a restore."""
        row = self.db.get(nid)
        if row is not None and nid not in self.canvas.notes:
            self.canvas.add_row(row)
        self.apply_filter()

    # ── operations ─────────────────────────────────────────────────────────
    def create_note(self, color):
        adj_h = self.canvas.scroller.get_hadjustment()
        adj_v = self.canvas.scroller.get_vadjustment()
        cx = adj_h.get_value() + adj_h.get_page_size() / 2
        cy = adj_v.get_value() + adj_v.get_page_size() / 2
        nid = self.db.create(color=color, x=cx - 110, y=cy - 100)
        self.canvas.add_row(self.db.get(nid))
        # a brand new note is empty, so an active query would dim it the
        # instant it appeared. Clear the query instead of hiding his note.
        if (self.search_e.get_text() or "").strip():
            self.search_e.set_text("")
        self.apply_filter()
        self._refresh_count()
        # immediately enter inline edit mode so user can type
        sn = self.canvas.notes.get(nid)
        if sn: GLib.timeout_add(180, lambda: (sn.begin_edit(), False)[1])

    def delete_note(self, nid):
        row = self.db.get(nid)
        body = (row["body"] if row is not None else "") or ""
        sn = self.canvas.notes.get(nid)
        if not sn:
            self.db.delete(nid)
            self._refresh_count()
            self._offer_undo(nid, body)
            return
        if sn.editing:
            sn.end_edit()
            body = sn.note.get("body") or body
        def done():
            try: self.canvas.fixed.remove(sn)
            except Exception: pass
            self.canvas.notes.pop(nid, None)
            # Deleting the LAST note is the moment the board's empty mark
            # has to come back; the mark lives in the background's draw.
            self.canvas.bg.queue_draw()
            self.db.delete(nid)
            self._refresh_count()
            self._offer_undo(nid, body)
        sn.start_fade(done)

    def cycle_color(self, nid):
        row = self.db.get(nid)
        if not row: return
        keys = [c["key"] for c in NOTE_COLORS]
        i = keys.index(row["color"]) if row["color"] in keys else 0
        new = keys[(i + 1) % len(keys)]
        self.db.update(nid, color=new)
        self.canvas.update_note(nid)


# ═══════════════════════════════════════════════════════════════════════════════
#  App
# ═══════════════════════════════════════════════════════════════════════════════
class StickiesApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.FLAGS_NONE)
        try: Adw.init()
        except Exception: pass
    def do_activate(self):
        # Force dark theme to match NYXUS GALAXY aesthetic
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass
        win = self.props.active_window or StickiesWindow(self)
        win.present()


def main():
    log.info("starting %s", APP_NAME)
    sys.exit(StickiesApp().run(sys.argv))


if __name__ == "__main__":
    main()
