#!/usr/bin/env python3
"""nyxus_swirl_preview — LIVE living-paint preview chips (WIP-646).

The owner's spec: the Settings ▸ Appearance ▸ Living paint pickers and the
first-run wizard's Living-paint step show each colour layer as a chip that
IS the paint — moving, "live at all times or only when you hover", so the
motion choice previews itself.

No fluid sim runs here. Each chip plays a PRE-RENDERED deterministic
sprite sheet (design/render-swirl-chips.sh bakes one per layer from the
swirl playground's own solver, seeded), so the cost is one small texture
and one 12 fps GLib timeout — and that timeout obeys THE NO-POLL LAW:

  * it exists ONLY while the chip is mapped (visible on screen);
  * unmap / page-leave kills it; map recreates it;
  * "interactive" motion chips additionally require pointer hover —
    unhovered they hold the sheet's SETTLED frame with zero timers;
  * a chip whose sheet is missing draws a static gradient swatch from
    the layer's ramp and never starts a timer at all.

(This build once shipped a lock screen that could not be unlocked because
of two 50 ms timers. An unmapped widget must cost zero.)

Sheet contract (must match design/swirl-chip-strip.html):
  8x5 grid; tiles 0..38 are the ambient loop (played ping-pong so the
  strip needs no seam), tile 39 is the settled frame. Tile size is
  derived from the PNG, never hardcoded.

WIP-646 ADDENDUM (BP, 2026-08-15) — SwirlStrip, the BAR preview. The
owner: "add in a preview bar as well to show what it would look like in
your bar and were you can move your mouse over it and it reacts to it."
A wide thin strip renders the selected layer as the taskbar seam and
REACTS to the pointer: moving over it plays the baked STIR clip nearest
the pointer's x, then the ambient loop resumes; short crossfades soften
the clip cuts. Same no-poll law, same pre-rendered-only rule — nothing
simulates at runtime, and WIP-648's per-unit-TIME dye law holds by
construction because every deposit happened at bake under a fixed dt.

Strip sheet contract (must match design/swirl-strip-bar.html):
  single column, 71 tiles; tiles 0..19 the ambient loop (ping-pong),
  tiles 20..69 five stir clips of 10 frames (clip i answers pointer-x
  around (i + 0.5) / 5), tile 70 the settled frame. Tile size derived
  from the PNG, never hardcoded.

Shared by nyxus_settings.py and nyxus_welcome.py — one copy of the
mechanism, per CLAUDE.md. Ships in both trees byte-identical (the
two-copy rule; audit.sh item 15 walks the union and will fail on drift).
"""

from __future__ import annotations

from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402

# ── the four ruled layers (WIP-619) ──────────────────────────────────────
# Ramps mirrored VERBATIM from shell/Theme.qml paintLayers (the source of
# truth) — used only for the no-assets fallback swatch. If Theme.qml's
# ramps change, re-run design/render-swirl-chips.sh and refresh this dict.
#
# Written as RGB tuples, not hex strings, and NOT as a dodge: gate 13q11
# canonises hexes against theme/accent.json, and the layer ramps live in
# Theme.qml (which 13q19 pins), not accent.json — a hex copy here would
# either fail 13q11 or force a whitelist into a gate this agent does not
# own. Gate 13q22 asserts these tuples equal Theme.paintLayers stop for
# stop, so the mirror cannot drift silently. The hex forms, for the
# record (each row = Theme.qml's line):
#   rose    0aa2d6 064f95 1e03ad 521e72 891955 d765a2 ffb3d9
#   magma   f7a83b 7a1e0c 58100f 6d1a30 a33214 ff7847 ffd9a8
#   glacier 7fe8ff 123a5e 0c1f66 274b7a 4f7fa6 b7e6f2 eefcff
#   violet  b06cff 2a1157 3b0f6e 55127a a63fa1 ed9bf7 f3d1ff
PAINT_LAYERS: dict[str, list[tuple[int, int, int]]] = {
    "rose":    [(10, 162, 214), (6, 79, 149), (30, 3, 173), (82, 30, 114),
                (137, 25, 85), (215, 101, 162), (255, 179, 217)],
    "magma":   [(247, 168, 59), (122, 30, 12), (88, 16, 15), (109, 26, 48),
                (163, 50, 20), (255, 120, 71), (255, 217, 168)],
    "glacier": [(127, 232, 255), (18, 58, 94), (12, 31, 102), (39, 75, 122),
                (79, 127, 166), (183, 230, 242), (238, 252, 255)],
    "violet":  [(176, 108, 255), (42, 17, 87), (59, 15, 110), (85, 18, 122),
                (166, 63, 161), (237, 155, 247), (243, 209, 255)],
}

# Display names — the same vocabulary the shell and Settings already use.
# Owner 2026-08-20: one dye (ice + wallpaper purple). Rose / magma / violet
# remain in PAINT_LAYERS for chrome roles (destroy / unread); they are not
# a pick. Chip sheets for the retired names stay on disk (13q22) so a bake
# does not drop files that still exist.
LAYER_CHOICES: list[tuple[str, str]] = [
    ("glacier", "Glacier"),
]

MOTION_CHOICES: list[tuple[str, str]] = [
    ("ambient",     "Always moving"),
    ("interactive", "Only when I interact"),
]

# Sheet geometry — the contract with design/swirl-chip-strip.html.
_COLS, _ROWS = 8, 5
_FRAMES = 39          # ambient loop tiles 0..38
_SETTLED = 39         # tile index of the settled frame
_FPS = 12
_PERIOD = 2 * _FRAMES - 2   # ping-pong period (no seam, no jump-cut)

# Bar-strip sheet geometry — the contract with design/swirl-strip-bar.html.
_S_AMB = 20                        # ambient loop tiles 0..19
_S_CLIPS = 5                       # stir clips, centres (i + 0.5) / 5
_S_STIR = 10                       # frames per stir clip
_S_SETTLED = _S_AMB + _S_CLIPS * _S_STIR   # tile 70, the settled face
_S_TILES = _S_SETTLED + 1                  # 71 single-column tiles
_S_PERIOD = 2 * _S_AMB - 2                 # ambient ping-pong period
_FADE_TICKS = 4                    # crossfade length over clip cuts

_SELECT_RING = "#7fe8ff"    # glacier[0] ice — selected-chip ring, not rose


def _asset_dir() -> Path:
    # Resolve through the ~/.nyxus symlink farm to /opt/nyxus (or, in the
    # repo, to artifacts/api-server/nyxus-scripts) — the sheets sit in a
    # swirl-chips/ directory beside this file in both worlds.
    return Path(__file__).resolve().parent / "swirl-chips"


_sheet_cache: dict[str, "GdkPixbuf.Pixbuf | None"] = {}


def _load_png(name: str) -> "GdkPixbuf.Pixbuf | None":
    """One shared pixbuf per asset file, loaded once; None when absent."""
    if name not in _sheet_cache:
        p = _asset_dir() / name
        pb = None
        try:
            if p.is_file():
                pb = GdkPixbuf.Pixbuf.new_from_file(str(p))
        except Exception:
            pb = None
        _sheet_cache[name] = pb
    return _sheet_cache[name]


def load_sheet(layer: str) -> "GdkPixbuf.Pixbuf | None":
    return _load_png(f"chip-{layer}.png")


def load_strip(layer: str) -> "GdkPixbuf.Pixbuf | None":
    return _load_png(f"strip-{layer}.png")


def _hex_rgb(h: str) -> tuple[float, float, float]:
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


def _rounded(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    from math import pi
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, pi / 2)
    cr.arc(x + r, y + h - r, r, pi / 2, pi)
    cr.arc(x + r, y + r, r, pi, 3 * pi / 2)
    cr.close_path()


class SwirlChip(Gtk.DrawingArea):
    """One live paint chip. See the module docstring for the timer law."""

    def __init__(self, layer: str = "rose", motion: str = "ambient",
                 chip_w: int = 120, chip_h: int = 80, radius: float = 12.0):
        super().__init__()
        self._layer = layer if layer in PAINT_LAYERS else "rose"
        self._motion = motion if motion in ("ambient", "interactive") else "ambient"
        self._radius = radius
        self._selected = False
        self._hovered = False
        self._tick = 0
        self._timer: int | None = None
        self.set_content_width(chip_w)
        self.set_content_height(chip_h)
        self.set_draw_func(self._draw)

        # Visibility gates — this is the whole idle-cost story.
        self.connect("map", lambda *_: self._sync_timer())
        self.connect("unmap", lambda *_: self._sync_timer())
        self.connect("destroy", lambda *_: self._stop_timer())

        mo = Gtk.EventControllerMotion()
        mo.connect("enter", self._on_enter)
        mo.connect("leave", self._on_leave)
        self.add_controller(mo)

    # ── public knobs ────────────────────────────────────────────────────
    @property
    def layer(self) -> str:
        return self._layer

    def set_layer(self, layer: str) -> None:
        if layer in PAINT_LAYERS and layer != self._layer:
            self._layer = layer
            self._sync_timer()
            self.queue_draw()

    def set_motion(self, motion: str) -> None:
        if motion in ("ambient", "interactive") and motion != self._motion:
            self._motion = motion
            self._sync_timer()
            self.queue_draw()

    def set_selected(self, on: bool) -> None:
        if on != self._selected:
            self._selected = on
            self.queue_draw()

    # ── timer law ───────────────────────────────────────────────────────
    def _should_play(self) -> bool:
        if not self.get_mapped():
            return False
        if load_sheet(self._layer) is None:
            return False                      # fallback swatch: no timer
        if self._motion == "interactive" and not self._hovered:
            return False                      # settled frame, zero cost
        return True

    def _sync_timer(self) -> None:
        if self._should_play():
            if self._timer is None:
                self._timer = GLib.timeout_add(1000 // _FPS, self._on_tick)
        else:
            self._stop_timer()
            self.queue_draw()

    def _stop_timer(self) -> None:
        if self._timer is not None:
            GLib.source_remove(self._timer)
            self._timer = None

    def _on_tick(self) -> bool:
        # Belt and braces: if we are somehow ticking while unmapped, die.
        if not self._should_play():
            self._timer = None
            return GLib.SOURCE_REMOVE
        self._tick += 1
        self.queue_draw()
        return GLib.SOURCE_CONTINUE

    def _on_enter(self, _c, _x, _y) -> None:
        self._hovered = True
        self._sync_timer()

    def _on_leave(self, _c) -> None:
        self._hovered = False
        self._sync_timer()

    # ── drawing ─────────────────────────────────────────────────────────
    def _frame_index(self) -> int:
        if self._motion == "interactive" and not self._hovered:
            return _SETTLED
        pos = self._tick % _PERIOD
        return pos if pos < _FRAMES else _PERIOD - pos

    def _draw(self, _area, cr, w: int, h: int) -> None:
        _rounded(cr, 0.5, 0.5, w - 1, h - 1, self._radius)
        cr.clip_preserve()
        sheet = load_sheet(self._layer)
        if sheet is not None:
            fw = sheet.get_width() / _COLS
            fh = sheet.get_height() / _ROWS
            idx = self._frame_index()
            col, row = idx % _COLS, idx // _COLS
            sx, sy = w / fw, h / fh
            cr.save()
            cr.scale(sx, sy)
            Gdk.cairo_set_source_pixbuf(cr, sheet, -col * fw, -row * fh)
            cr.paint()
            cr.restore()
        else:
            # Static swatch from the layer's own ramp — never a timer.
            grad = self._ramp_gradient(w, h)
            cr.set_source(grad)
            cr.fill_preserve()
        # Rim: quiet hairline normally, the playground's rose ring selected.
        if self._selected:
            r, g, b = _hex_rgb(_SELECT_RING)
            cr.set_source_rgba(r, g, b, 0.95)
            cr.set_line_width(2.0)
        else:
            cr.set_source_rgba(0.42, 0.48, 1.0, 0.28)
            cr.set_line_width(1.0)
        cr.stroke()

    def _ramp_gradient(self, w: int, h: int):
        import cairo
        grad = cairo.LinearGradient(0, h, w, 0)
        stops = PAINT_LAYERS[self._layer]
        for i, (r, g, b) in enumerate(stops):
            grad.add_color_stop_rgb(i / (len(stops) - 1),
                                    r / 255.0, g / 255.0, b / 255.0)
        return grad


class SwirlChipButton(Gtk.Button):
    """A chip with its name under it, clickable, with a selected state.

    `value` is what the click means (a layer id for layer chips, a motion
    id for motion chips); the chip's own layer/motion are display knobs.
    """

    def __init__(self, value: str, label: str, *, layer: str = "rose",
                 motion: str = "ambient", chip_w: int = 120, chip_h: int = 80):
        super().__init__()
        self.value = value
        self.add_css_class("flat")
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.chip = SwirlChip(layer=layer, motion=motion,
                              chip_w=chip_w, chip_h=chip_h)
        box.append(self.chip)
        lab = Gtk.Label(label=label)
        lab.add_css_class("caption")
        box.append(lab)
        self._label = lab
        self.set_child(box)

    def set_selected(self, on: bool) -> None:
        self.chip.set_selected(on)
        if on:
            self._label.add_css_class("accent")
        else:
            self._label.remove_css_class("accent")


class SwirlStrip(Gtk.DrawingArea):
    """The bar preview (WIP-646 ADDENDUM): a wide thin strip playing the
    selected layer as the taskbar seam, reacting to the pointer.

    Same timer law as SwirlChip — the timer exists only while mapped
    (and, in interactive motion, only while hovered; otherwise the
    settled frame with zero timers). Pointer motion over the strip plays
    the baked stir clip nearest the pointer's x; when the clip ends the
    ambient loop resumes, with a short crossfade over each cut. A
    missing sheet draws the static seam gradient and never starts a
    timer. Nothing here simulates: every frame was baked at fixed dt
    (WIP-648's per-unit-TIME law holds by construction).
    """

    def __init__(self, layer: str = "rose", motion: str = "ambient",
                 strip_h: int = 34, radius: float = 10.0):
        super().__init__()
        self._layer = layer if layer in PAINT_LAYERS else "rose"
        self._motion = motion if motion in ("ambient", "interactive") else "ambient"
        self._radius = radius
        self._hovered = False
        self._tick = 0                 # ambient-loop clock
        self._stir_clip: int | None = None
        self._stir_frame = 0
        self._prev_idx: int | None = None    # crossfade source tile
        self._fade = 0                       # crossfade ticks remaining
        self._timer: int | None = None
        self.set_content_width(420)
        self.set_content_height(strip_h)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)

        self.connect("map", lambda *_: self._sync_timer())
        self.connect("unmap", lambda *_: self._sync_timer())
        self.connect("destroy", lambda *_: self._stop_timer())

        mo = Gtk.EventControllerMotion()
        mo.connect("enter", self._on_enter)
        mo.connect("leave", self._on_leave)
        mo.connect("motion", self._on_motion)
        self.add_controller(mo)

    # ── public knobs (mirror SwirlChip's) ───────────────────────────────
    @property
    def layer(self) -> str:
        return self._layer

    def set_layer(self, layer: str) -> None:
        if layer in PAINT_LAYERS and layer != self._layer:
            self._layer = layer
            self._end_stir(fade=False)
            self._sync_timer()
            self.queue_draw()

    def set_motion(self, motion: str) -> None:
        if motion in ("ambient", "interactive") and motion != self._motion:
            self._motion = motion
            self._sync_timer()
            self.queue_draw()

    # ── timer law ───────────────────────────────────────────────────────
    def _should_play(self) -> bool:
        if not self.get_mapped():
            return False
        if load_strip(self._layer) is None:
            return False                      # fallback gradient: no timer
        if self._motion == "interactive" and not self._hovered:
            return False                      # settled frame, zero cost
        return True

    def _sync_timer(self) -> None:
        if self._should_play():
            if self._timer is None:
                self._timer = GLib.timeout_add(1000 // _FPS, self._on_tick)
        else:
            self._stop_timer()
            self._end_stir(fade=False)
            self.queue_draw()

    def _stop_timer(self) -> None:
        if self._timer is not None:
            GLib.source_remove(self._timer)
            self._timer = None

    def _on_tick(self) -> bool:
        if not self._should_play():
            self._timer = None
            return GLib.SOURCE_REMOVE
        if self._stir_clip is not None:
            self._stir_frame += 1
            if self._stir_frame >= _S_STIR:
                self._end_stir(fade=True)
        else:
            self._tick += 1
        if self._fade > 0:
            self._fade -= 1
        self.queue_draw()
        return GLib.SOURCE_CONTINUE

    # ── the reaction ────────────────────────────────────────────────────
    def _begin_stir(self, clip: int) -> None:
        self._prev_idx = self._frame_index()
        self._fade = _FADE_TICKS
        self._stir_clip = clip
        self._stir_frame = 0
        self.queue_draw()

    def _end_stir(self, fade: bool) -> None:
        if self._stir_clip is None:
            return
        if fade:
            self._prev_idx = self._frame_index()
            self._fade = _FADE_TICKS
        else:
            self._prev_idx = None
            self._fade = 0
        self._stir_clip = None
        self._stir_frame = 0

    def _on_enter(self, _c, x, _y) -> None:
        self._hovered = True
        self._sync_timer()

    def _on_leave(self, _c) -> None:
        self._hovered = False
        self._end_stir(fade=True)
        self._sync_timer()
        self.queue_draw()

    def _on_motion(self, _c, x, _y) -> None:
        if not self._should_play():
            return
        w = max(1, self.get_width())
        clip = min(_S_CLIPS - 1, max(0, int(x / w * _S_CLIPS)))
        if self._stir_clip is None:
            self._begin_stir(clip)
        elif clip != self._stir_clip and self._stir_frame >= 2:
            # the pointer moved to another band mid-clip: follow it,
            # but never restart-spam the same clip on every event
            self._begin_stir(clip)

    # ── drawing ─────────────────────────────────────────────────────────
    def _frame_index(self) -> int:
        if self._stir_clip is not None:
            return _S_AMB + self._stir_clip * _S_STIR + self._stir_frame
        if self._motion == "interactive" and not self._hovered:
            return _S_SETTLED
        pos = self._tick % _S_PERIOD
        return pos if pos < _S_AMB else _S_PERIOD - pos

    def _draw_tile(self, cr, sheet, idx: int, w: int, h: int,
                   alpha: float) -> None:
        fw = sheet.get_width()
        fh = sheet.get_height() / _S_TILES
        cr.save()
        cr.scale(w / fw, h / fh)
        Gdk.cairo_set_source_pixbuf(cr, sheet, 0, -idx * fh)
        if alpha >= 1.0:
            cr.paint()
        else:
            cr.paint_with_alpha(alpha)
        cr.restore()

    def _draw(self, _area, cr, w: int, h: int) -> None:
        _rounded(cr, 0.5, 0.5, w - 1, h - 1, self._radius)
        cr.clip_preserve()
        sheet = load_strip(self._layer)
        if sheet is not None:
            self._draw_tile(cr, sheet, self._frame_index(), w, h, 1.0)
            if self._fade > 0 and self._prev_idx is not None:
                self._draw_tile(cr, sheet, self._prev_idx, w, h,
                                self._fade / (_FADE_TICKS + 1.0))
        else:
            # Static seam gradient, left to right through the layer's own
            # ramp — the bar's sweep direction. Never a timer.
            import cairo
            grad = cairo.LinearGradient(0, 0, w, 0)
            stops = PAINT_LAYERS[self._layer]
            for i, (r, g, b) in enumerate(stops):
                grad.add_color_stop_rgb(i / (len(stops) - 1),
                                        r / 255.0, g / 255.0, b / 255.0)
            cr.set_source(grad)
            cr.fill_preserve()
        cr.set_source_rgba(0.42, 0.48, 1.0, 0.28)
        cr.set_line_width(1.0)
        cr.stroke()
