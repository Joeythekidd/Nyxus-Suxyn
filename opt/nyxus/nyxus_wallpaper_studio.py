#!/usr/bin/env python3
"""
NYXUS Wallpaper Studio (GTK4)

Dedicated wallpaper app with:
- left category browser
- center thumbnail grid
- right preview + controls
- live wallpaper presets (swww transitions)
- day-part scheduling (systemd --user timer)
"""
from __future__ import annotations

import hashlib
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import gi
from PIL import Image, ImageEnhance, ImageFilter

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
# ── GALAXY chrome: the shared NYXUS look on every window ──
# Must be imported BEFORE gi.repository — nyxus_chrome installs CHROME_CSS
# through a Gtk import hook, so importing Gtk first misses it. This app
# was one of 16 that never did, which is why it rendered in stock
# Adwaita grey while the rest of the desktop was galaxy glass.
try:
    import nyxus_chrome  # noqa: F401
except Exception as _nyx_chrome_err:  # pragma: no cover - cosmetic only
    import logging as _l
    _l.getLogger("nyxus").debug("nyxus_chrome unavailable: %s", _nyx_chrome_err)
# ─────────────────────────────────────────────────────────────────────────
from gi.repository import Adw, Gdk, Gio, GLib, Gtk

# ── WIP-650 — the named-card gallery, from the ONE Settings kit ──────────
# The owner, verbatim, after reviewing the picker pages: "i like how its
# set up and it has a name for each one and how it shows you ... i want
# both done how i viewed them". Settings ▸ Wallpaper already wears it
# (WIP-651 group 3); this app is the last surface still on its own grid.
# It assembles the SAME nyxus_settings_kit CardGrid/NamedCard — never a
# second card vocabulary, because the desktop is one system. A missing
# kit (a stale ~/.nyxus farm seeded before it existed) degrades to the
# original tile grid: a plainer gallery, never an empty window.
try:
    import nyxus_settings_kit as _KIT
except Exception as _nyx_kit_err:  # pragma: no cover - degradation only
    _KIT = None
    import logging as _lk
    _lk.getLogger("nyxus").debug("nyxus_settings_kit unavailable: %s",
                                 _nyx_kit_err)


HOME = Path.home()
CFG_DIR = HOME / ".config" / "nyxus"
CACHE_DIR = HOME / ".cache" / "nyxus" / "wallpaper-studio"
CFG_PATH = CFG_DIR / "wallpaper.json"
CATS_PATH = CFG_DIR / "wallpaper-categories.json"
SYS_DIR = Path("/usr/share/backgrounds/nyxus")
USR_DIR = HOME / ".local" / "share" / "backgrounds" / "nyxus"
HYPR_DIR = HOME / ".config" / "hypr" / "walls"
# Host /usr/share/backgrounds/nyxus is often the leftover NYXUS set (TRK-915).
# Preview HOME writes WALLPAPER_PATH at the repo airootfs copy; NYXUS_WALLS
# is set by suxyn-session. Prefer those so Studio lists the TRK-915 stills
# without writing /usr.
WALLS_ROOT = SYS_DIR
# WIP-566 — WALLS_ROOT ships system art that is NOT a user-selectable
# wallpaper alongside the real ones: nyxus-login-wall.png is the greeter's
# own background (3 refs elsewhere on the image), nyxus-frost-tile-grid.png
# / nyxus-frost-tile-glyphs.png / nyxus-rose-tile.png / nyxus-rose-tile-deep
# .png are chrome texture tiles, and nyxus-desktop-hero.png is the greeter
# rotation's pinned hero (2 refs). None of the six is a leftover — deleting
# them breaks the login screen and chrome — so the fix has to be in what
# the picker OFFERS, not in the file list. theme/wall-rotation.list is
# already this build's own, gated (verify-profile.sh 13c/13c-rot) statement
# of exactly which shipped files count as wallpapers, and it lands here on
# every bake — read that instead of hardcoding six names to skip in a loop.
ROTATION_LIST = CFG_DIR / "wall-rotation.list"


def _conf_walls_dir() -> Optional[Path]:
    """Directory of WALLPAPER_PATH in wallpaper.conf, if that file exists.

    Preview `--repair-hypr` used to nest airootfs in the path because WALLS
    itself ends in /usr/share/backgrounds/nyxus. Skip a nested wreck so we
    do not scan a directory that is not there."""
    conf = CFG_DIR / "wallpaper.conf"
    try:
        for ln in conf.read_text(encoding="utf-8").splitlines():
            if not ln.startswith("WALLPAPER_PATH="):
                continue
            raw = ln.split("=", 1)[1].strip().strip('"')
            p = Path(raw).expanduser()
            d = p.parent if p.suffix else p
            s = str(d)
            if s.count("/iso-builder/nyx-profile/airootfs") > 1:
                return None
            if d.is_dir():
                return d
    except Exception:
        return None
    return None


def _sys_walls() -> Path:
    env = os.environ.get("NYXUS_WALLS", "").strip()
    if env:
        p = Path(env).expanduser()
        if p.is_dir():
            return p
    conf_d = _conf_walls_dir()
    if conf_d is not None:
        return conf_d
    return SYS_DIR
# WIP-555 — the shell's settings.json, NOT this app's own wallpaper.json.
# shell/Prefs.qml watches settings.json for "sky_mode" (top-level key, flat,
# same as every other shell-reactive pref) — this is the single file both
# Wallpaper Studio and Settings > Wallpaper Studio must write to for a
# wallpaper to actually reach the screen while a shader sky is selected.
SETTINGS_PATH = CFG_DIR / "settings.json"
SCHED_SCRIPT = HOME / ".local" / "share" / "nyxus" / "wallpaper-studio-scheduler.sh"
SCHED_UNIT_DIR = HOME / ".config" / "systemd" / "user"
SCHED_SERVICE = SCHED_UNIT_DIR / "nyxus-wallpaper-studio.service"
SCHED_TIMER = SCHED_UNIT_DIR / "nyxus-wallpaper-studio.timer"


DEFAULT_CATEGORIES: Dict[str, List[str]] = {
    "All": ["*"],
    "Dark & Moody": ["dark-moody"],
    "Cosmic & Psychedelic": ["cosmic-psychedelic"],
    "Eyes": ["eyes"],
    "Nature & Landscapes": ["nature-landscapes"],
    "Abstract & Geometric": ["abstract-geometric"],
    "Urban & Atmospheric": ["urban-atmospheric"],
    "Art & Portraits": ["art-portraits"],
    "Live Wallpapers": ["live-wallpapers"],
}

LIVE_PRESETS = {
    "Particle Drift": ("outer", 1.8),
    "Rain Overlay": ("wipe", 1.5),
    "Code Rain": ("random", 1.5),
    "Slow Zoom": ("grow", 2.2),
    "Aurora Shimmer": ("any", 1.6),
}
MORNING_START_HOUR = 5
AFTERNOON_START_HOUR = 12
EVENING_START_HOUR = 17
NIGHT_START_HOUR = 21
TINT_OVERLAY_ALPHA = 56  # 0-255 alpha channel value (~22% opacity)

SLOTS = ("morning", "afternoon", "evening", "night")
FIT_MODES = ("Fill", "Fit", "Stretch", "Center", "Tile")


def _run(cmd: List[str], timeout: int = 10) -> Tuple[int, str, str]:
    try:
        p = subprocess.run(
            cmd,
            text=True,
            capture_output=True,
            timeout=timeout,
            check=False,
        )
        return p.returncode, p.stdout or "", p.stderr or ""
    except Exception as e:
        return 1, "", str(e)


def _safe_write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def _load_json(path: Path, fallback: dict) -> dict:
    if not path.exists():
        return fallback
    try:
        val = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(val, dict):
            return val
    except Exception:
        pass
    return fallback


def _get_sky_mode() -> str:
    return str(_load_json(SETTINGS_PATH, {}).get("sky_mode", "headliner"))


def _set_sky_mode(mode: str) -> None:
    """Flip the shell's desktop-ground source (WIP-555). Read-modify-write
    on the WHOLE file — settings.json belongs to Settings/Prefs.qml too, so
    this must never clobber keys another page owns. shell/Prefs.qml watches
    this exact file; the write IS the apply, no shell restart needed."""
    data = _load_json(SETTINGS_PATH, {})
    data["sky_mode"] = mode
    _safe_write_json(SETTINGS_PATH, data)


def _collect_images(root: Path) -> List[Path]:
    if not root.exists():
        return []
    exts = {".png", ".jpg", ".jpeg", ".webp"}
    out: List[Path] = []
    for p in root.rglob("*"):
        if p.is_file() and p.suffix.lower() in exts:
            out.append(p)
    return sorted(out)


def _selectable_slugs() -> Optional[set]:
    """WIP-566: bare filenames (e.g. 'suxyn-galaxy-sky') this build
    declares as real, user-selectable wallpapers, read from
    theme/wall-rotation.list as staged at ROTATION_LIST. Returns None only
    if the list cannot be read at all — every real account gets it via
    /etc/skel, so an unreadable list means something else is already
    broken, and callers should fall back to showing every image rather
    than silently showing none."""
    try:
        raw = ROTATION_LIST.read_text(encoding="utf-8")
    except Exception:
        return None
    out = {ln.split("#", 1)[0].strip() for ln in raw.splitlines()}
    out.discard("")
    return out or None


def _manifest_names() -> Dict[str, str]:
    """slug → display name, read from the shipped manifest.tsv (gate 13c
    holds file↔manifest 1:1, so this is the build's own statement of what
    each wallpaper is CALLED). The same read Settings ▸ Wallpaper makes —
    one source of names, so the two galleries can never disagree. An
    unreadable manifest degrades to the humanised stem at the call site,
    never to a nameless card."""
    out: Dict[str, str] = {}
    roots = [_sys_walls(), USR_DIR, HYPR_DIR, SYS_DIR]
    seen: set = set()
    for root in roots:
        man = root / "manifest.tsv"
        key = str(man)
        if key in seen or not man.is_file():
            continue
        seen.add(key)
        try:
            raw = man.read_text(encoding="utf-8")
        except Exception:
            continue
        for ln in raw.splitlines():
            ln = ln.strip()
            if not ln or ln.startswith("#"):
                continue
            slug, _, disp = ln.partition("\t")
            if slug.strip() and disp.strip() and slug.strip() not in out:
                out[slug.strip()] = disp.strip()
    return out


@dataclass
class TargetOutput:
    label: str
    output: Optional[str] = None


class WallpaperStudio(Adw.Application):
    def __init__(self) -> None:
        super().__init__(application_id="io.nyxus.wallpaperstudio")
        self.cfg = self._load_cfg()
        self.cat_map = self._load_categories()
        self.current_category = "All"
        self.selected_wallpaper: Optional[Path] = None
        self.wallpapers: List[Path] = []
        self.visible_wallpapers: List[Path] = []
        self.tile_btns: Dict[str, Gtk.Button] = {}
        self.outputs: List[TargetOutput] = [TargetOutput("All Monitors", None)]
        self.preview_pic: Optional[Gtk.Picture] = None
        self.grid_flow: Optional[Gtk.FlowBox] = None
        self.monitor_combo: Optional[Gtk.DropDown] = None
        self.monitor_model: Optional[Gtk.StringList] = None
        self.fit_combo: Optional[Gtk.DropDown] = None
        self.fit_model: Optional[Gtk.StringList] = None
        self.live_combo: Optional[Gtk.DropDown] = None
        self.live_model: Optional[Gtk.StringList] = None
        self.schedule_rows: Dict[str, Gtk.DropDown] = {}
        self.schedule_models: Dict[str, Gtk.StringList] = {}
        self.category_rows: Dict[Gtk.ListBoxRow, str] = {}

    def _load_cfg(self) -> dict:
        defaults = {
            "wallpaper": "",
            "favorites": [],
            "monitor_target": "All Monitors",
            "brightness": 1.0,
            "saturation": 1.0,
            "contrast": 1.0,
            "tint_enabled": False,
            "tint_color": "#521e72",
            "blur": 0.0,
            "fit_mode": "Fill",
            "live_preset": "Particle Drift",
            "schedule": {k: "" for k in SLOTS},
            "shuffle_enabled": False,
            "shuffle_interval_minutes": 30,
        }
        cur = _load_json(CFG_PATH, defaults.copy())
        merged = defaults.copy()
        merged.update(cur)
        if not isinstance(merged.get("schedule"), dict):
            merged["schedule"] = {k: "" for k in SLOTS}
        return merged

    def _save_cfg(self) -> None:
        _safe_write_json(CFG_PATH, self.cfg)

    def _load_categories(self) -> Dict[str, List[str]]:
        base = {"categories": DEFAULT_CATEGORIES}
        data = _load_json(CATS_PATH, base)
        cats = data.get("categories", DEFAULT_CATEGORIES)
        if not isinstance(cats, dict):
            cats = DEFAULT_CATEGORIES
        norm: Dict[str, List[str]] = {}
        for k, v in cats.items():
            if isinstance(k, str) and isinstance(v, list):
                norm[k] = [str(x) for x in v if str(x).strip()]
        for k, v in DEFAULT_CATEGORIES.items():
            norm.setdefault(k, v)
        _safe_write_json(CATS_PATH, {"categories": norm})
        return norm

    def do_activate(self) -> None:
        self.outputs = self._detect_outputs()
        self.wallpapers = self._scan_wallpapers()
        self.visible_wallpapers = self._filter_wallpapers(self.current_category)
        self._build_window()

    def _detect_outputs(self) -> List[TargetOutput]:
        out = [TargetOutput("All Monitors", None)]
        if shutil.which("swww"):
            rc, stdout, _ = _run(["swww", "query"], timeout=3)
        else:
            rc, stdout = 1, ""
        if rc == 0:
            names: List[str] = []
            for ln in stdout.splitlines():
                ln = ln.strip()
                if not ln:
                    continue
                name = ln.split(":")[0].strip()
                if name:
                    names.append(name)
            for i, name in enumerate(names, start=1):
                out.append(TargetOutput(f"Monitor {i}", name))
        else:
            out.extend([TargetOutput("Monitor 1", "1"), TargetOutput("Monitor 2", "2")])
        return out

    def _scan_wallpapers(self) -> List[Path]:
        slugs = _selectable_slugs()  # WIP-566
        out: List[Path] = []
        seen: set = set()
        sys_dir = _sys_walls()
        # HYPR_DIR / USR_DIR are how the preview session lists TRK-915 stills
        # when host /usr/share/backgrounds/nyxus is still the leftover NYXUS
        # set. user_pack skips the rotation filter so a stale wall-rotation.list
        # cannot hide files we just linked into this HOME.
        for d, user_pack in ((sys_dir, False), (HYPR_DIR, True), (USR_DIR, True)):
            if not d.exists():
                continue
            for p in _collect_images(d):
                if p.stem in seen:
                    continue
                if user_pack or slugs is None or p.stem in slugs:
                    seen.add(p.stem)
                    out.append(p)
        return out

    def _filter_wallpapers(self, category: str) -> List[Path]:
        if category == "All":
            return list(self.wallpapers)
        folders = self.cat_map.get(category, [])
        if not folders:
            return []
        wanted = {f.lower() for f in folders}
        out: List[Path] = []
        for p in self.wallpapers:
            try:
                rel = p.relative_to(_sys_walls())
            except ValueError:
                try:
                    rel = p.relative_to(USR_DIR)
                except ValueError:
                    try:
                        rel = p.relative_to(HYPR_DIR)
                    except ValueError:
                        out.append(p)
                        continue
            folder = rel.parts[0].lower() if len(rel.parts) > 1 else ""
            if "*" in wanted or folder in wanted:
                out.append(p)
        return out

    def _build_window(self) -> None:
        win = Adw.ApplicationWindow(application=self)
        win.set_title("NYXUS Wallpaper Studio")
        win.set_default_size(1460, 900)

        # ⚠ TRK-3781, DEPTH 2026-09-06
        # THIS APP HAD NEVER SEEN THE MATERIAL.
        #
        # It imports nyxus_chrome (the frame) and nyxus_settings_kit (the
        # gallery) but never nyxus_glass, so `.nyx-card`, `.chip` and
        # `.nyx-section` were UNDEFINED in this process: the app could not
        # have worn the widget face even by asking for it, which is the
        # whole diagnosis in DESIGN_DEPTH_2026-09-06 §0. That is why its
        # right-hand column measured rgb(3,10,13) for a control row against
        # rgb(2,13,16) for the panel behind it -- a delta of 3, the "one
        # solid colour" the owner named.
        #
        # The sheet below also loaded at PRIORITY_APPLICATION (600), under
        # nyxus_chrome at PRIORITY_USER (800), so `.nyx-tile`'s border lost
        # to chrome's `button` rule anyway. apply_glass appends app CSS to
        # GLASS_CSS inside the ONE provider at USER+1 -- the sanctioned
        # extension point, and the only priority at which an app rule
        # reliably wins.
        #
        # What the CSS itself stopped doing:
        #   rgba(255,255,255,0.10) as a tile edge -- white at 10% over a
        #   dark ground is the grey HORIZON sec.3.5 bans outright, and it
        #   is the exact value nyxus_glass removed from `.card` when the
        #   cards became the widget face. The tile takes widget_face() at
        #   its own geometry now: same material, different radius and
        #   padding, which is how DESIGN_DEPTH says to vary it.
        try:
            from nyxus_glass import apply_glass, widget_face
            # The two hover/selected rungs are IMPORTED, never retyped.
            # A hex copied into an app file is a rung that can be renamed
            # in nyxus_palette and left dangling here -- the rule audit
            # item 44 exists to enforce one class of.
            from nyxus_palette import (
                GLACIER_PRIMARY, GLACIER_PEAK, GREY_LIGHT as GLACIER_LABEL,
            )
            _tile = widget_face(radius="12px", padding="4px", glow=False)
            app_css = f"""
.nyx-tile {{{_tile}
    transition: border-color 140ms ease;
}}
.nyx-tile:hover {{ border-color: {GLACIER_PRIMARY}; }}
.nyx-tile.selected {{ border-color: {GLACIER_PEAK}; }}
/* ── THE CATEGORY RAIL ──────────────────────────────────────────────
 * ⚠ NO GROUND ON IT. A banded field lived here for one commit (8af2ec9b)
 * and the owner ruled against it the same evening: the material is the
 * material. The rail gets a SEAM -- a boundary, not a surface -- and
 * everything else below is the ROWS, which is what he asked for. */
.nyx-sidebar {{
    padding: 10px;
    border-right: 1px solid alpha({GLACIER_PRIMARY}, 0.18);
}}
.nyx-sidebar list {{ background: none; }}

/* ⚠ A CATEGORY ROW WAS A BARE LABEL AND THE SELECTED ONE WAS THE TOOLKIT'S
 * BLUE BAR. Eleven identical lines of type, with the one that matters
 * marked by libadwaita rather than by this build. It is an OBJECT now:
 * padding, a radius, and on the chosen one a lit LEFT edge plus the pale
 * rung of type -- which is exactly the mark the calendar widget puts on
 * today, and the same discriminator audit item 23 rules for edges:
 * alpha means seam, solid means state. */
.nyx-sidebar row {{
    border-radius: 10px;
    padding: 2px 4px;
    color: {GLACIER_LABEL};
    background: none;
}}
.nyx-sidebar row:hover {{ background-color: alpha({GLACIER_PRIMARY}, 0.10);
                          color: {GLACIER_PEAK}; }}
.nyx-sidebar row:selected {{
    background-color: alpha({GLACIER_PRIMARY}, 0.14);
    border-left: 2px solid {GLACIER_PEAK};
    color: {GLACIER_PEAK};
    font-weight: 700;
}}
.nyx-sidebar row:selected:hover {{
    background-color: alpha({GLACIER_PRIMARY}, 0.18); }}
.nyx-sidebar row:focus-visible {{ outline: 2px solid {GLACIER_PEAK};
                                  outline-offset: -2px; }}

/* DEPTH rule 7 -- a control row is an OBJECT, not a label next to a
 * widget. Twelve of these stacked straight on the panel is what made the
 * right-hand column read as one sheet. `.nyx-card` is the shared face;
 * only the geometry is tuned here, because a settings row is shorter than
 * a content card and widget_face's 14px/18px would run the stack off the
 * bottom of the panel. */
.wp-row {{ padding: 4px 12px; border-radius: 12px; }}
"""
            apply_glass(win, app_css)
        except Exception:                             # pragma: no cover
            css = Gtk.CssProvider()
            css.load_from_data(
                b""".nyx-sidebar { padding: 8px; }"""
            )
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), css,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1
            )
        # WIP-650: the kit's own sheet (PRIORITY_USER + 3, every selector
        # .nyx-kit-*-scoped). Idempotent, and it is what makes the cards
        # here identical to the ones in Settings.
        if _KIT is not None:
            _KIT.install_kit_css()

        root = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        root.set_margin_top(10)
        root.set_margin_bottom(10)
        root.set_margin_start(10)
        root.set_margin_end(10)
        # ── THE WINDOW HAD NO TITLE BAR AND THEREFORE NO WAY OUT ─────────
        # `Adw.ApplicationWindow.set_content()` REPLACES the titlebar; it
        # does not sit under one the way `Gtk.ApplicationWindow` does. So
        # handing it a bare box — which this did — mapped a 1460x900 window
        # with no header, no close control and no drag handle. Nothing else
        # in this app draws chrome either: the three panel headers are the
        # kit's SectionHeaders, which are content.
        # The fix is the route every other Adw window here already takes
        # (Files 4992, Help 989, Battery 831): an Adw.ToolbarView whose top
        # bar is an Adw.HeaderBar. The bar takes its label from the title
        # set two lines above ("NYXUS Wallpaper Studio"), so the name has
        # one spelling and cannot drift.
        shell = Adw.ToolbarView()
        shell.add_top_bar(Adw.HeaderBar())
        shell.set_content(root)
        win.set_content(shell)

        root.append(self._build_left_sidebar())
        root.append(self._build_center_grid())
        root.append(self._build_right_panel())

        self._refresh_grid()
        self._refresh_preview()
        win.present()

    def _panel_header(self, title: str, note: str = "") -> Gtk.Widget:
        """WIP-650: a panel title over the teal→plum sweep rule — the kit's
        SectionHeader, the same one every Settings page wears. Without the
        kit it is the app's original title-3 label."""
        if _KIT is not None:
            return _KIT.SectionHeader(title, note)
        lbl = Gtk.Label(label=title)
        lbl.set_xalign(0.0)
        lbl.add_css_class("title-3")
        return lbl

    def _build_left_sidebar(self) -> Gtk.Widget:
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        panel.set_size_request(240, -1)
        panel.add_css_class("nyx-sidebar")

        panel.append(self._panel_header("Categories",
                                        "Filter the gallery"))

        listbox = Gtk.ListBox()
        listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        for cat in self.cat_map.keys():
            row = Gtk.ListBoxRow()
            lbl = Gtk.Label(label=cat)
            lbl.set_xalign(0.0)
            lbl.set_margin_top(8)
            lbl.set_margin_bottom(8)
            lbl.set_margin_start(8)
            lbl.set_margin_end(8)
            row.set_child(lbl)
            self.category_rows[row] = cat
            listbox.append(row)
            if cat == self.current_category:
                listbox.select_row(row)

        def _on_select(_lb: Gtk.ListBox, row: Optional[Gtk.ListBoxRow]) -> None:
            if row is None:
                return
            self.current_category = self.category_rows.get(row, "All")
            self.visible_wallpapers = self._filter_wallpapers(self.current_category)
            self._refresh_grid()

        listbox.connect("row-selected", _on_select)
        panel.append(listbox)
        return panel

    def _build_center_grid(self) -> Gtk.Widget:
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        panel.set_hexpand(True)

        panel.append(self._panel_header(
            "Wallpaper Library",
            "Every wallpaper this build ships — click one to preview it"))

        scroll = Gtk.ScrolledWindow()
        scroll.set_vexpand(True)
        # WIP-650: the kit's ONE grid (homogeneous, GRID_GAP, no FlowBox
        # selection — the card ring is the selection language). CardGrid
        # IS a Gtk.FlowBox, so everything downstream is unchanged.
        if _KIT is not None:
            flow = _KIT.CardGrid(max_per_line=4, min_per_line=2)
        else:
            flow = Gtk.FlowBox()
            flow.set_selection_mode(Gtk.SelectionMode.NONE)
            flow.set_column_spacing(10)
            flow.set_row_spacing(10)
            flow.set_max_children_per_line(4)
            flow.set_min_children_per_line(3)
            flow.set_homogeneous(True)
            flow.set_margin_top(8)
            flow.set_margin_bottom(8)
            flow.set_margin_start(8)
            flow.set_margin_end(8)
        self.grid_flow = flow
        scroll.set_child(flow)
        panel.append(scroll)
        return panel

    def _build_right_panel(self) -> Gtk.Widget:
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        panel.set_size_request(460, -1)

        panel.append(self._panel_header("Preview & Controls",
                                        "The wallpaper you picked, and "
                                        "what to do with it"))

        frame = Gtk.Frame()
        frame.set_hexpand(True)
        frame.set_vexpand(False)
        pic = Gtk.Picture()
        pic.set_content_fit(Gtk.ContentFit.COVER)
        pic.set_size_request(430, 240)
        frame.set_child(pic)
        self.preview_pic = pic
        panel.append(frame)

        stack = Gtk.Stack()
        switcher = Gtk.StackSwitcher(stack=stack)
        panel.append(switcher)
        # ⚠ THE STACK SCROLLS NOW. Giving every control row the widget face
        # adds a padding box and a seam to each of the twelve rows, and this
        # column had no scroller: the extra height went straight into the
        # window's minimum size, which grew it from 968 px to 1148 px and
        # pushed its head off the top of a 1080 p screen (measured on the
        # owner's session, 2026-09-06). A settings column that cannot scroll
        # makes its own content a constraint on the window, which was always
        # true here and only became visible when the content got taller.
        stack_scroll = Gtk.ScrolledWindow()
        stack_scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        stack_scroll.set_vexpand(True)
        stack_scroll.set_child(stack)
        panel.append(stack_scroll)

        stack.add_titled(self._build_adjustments_page(), "adjustments", "Adjustments")
        stack.add_titled(self._build_live_page(), "live", "Live Wallpapers")
        stack.add_titled(self._build_schedule_page(), "schedule", "Scheduling")
        return panel

    def _build_adjustments_page(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)

        # WIP-555 — REACH. A shader sky (shell.qml's `voyageSky`) sits on
        # the Bottom layer, above the wallpaper's Background layer, so
        # every image below was unreachable while a sky was selected:
        # Apply wrote wallpaper.conf and nothing on screen moved. This is
        # the live, reversible way off — it does NOT touch which sky is
        # the default, only whether a sky or the wallpaper wins the pixel
        # right now. Apply (below) also flips this on automatically, so
        # applying a wallpaper always means seeing it.
        sky_toggle = Gtk.Switch(active=(_get_sky_mode() != "wallpaper"))
        sky_toggle.connect(
            "notify::active",
            lambda sw, _ps: _set_sky_mode(
                "headliner" if sw.get_active() else "wallpaper"))
        box.append(self._labeled_row("Live shader sky", sky_toggle))

        self.monitor_model = Gtk.StringList()
        for tgt in self.outputs:
            self.monitor_model.append(tgt.label)
        self.monitor_combo = Gtk.DropDown(model=self.monitor_model)
        self.monitor_combo.set_selected(self._label_index(self.monitor_model, self.cfg.get("monitor_target", "All Monitors")))
        self.monitor_combo.connect("notify::selected", lambda *_: self._on_monitor_changed())
        box.append(self._labeled_row("Apply to", self.monitor_combo))

        b = self._slider("Brightness", self.cfg.get("brightness", 1.0), 0.2, 2.0, lambda v: self._set_cfg("brightness", v))
        s = self._slider("Saturation", self.cfg.get("saturation", 1.0), 0.2, 2.0, lambda v: self._set_cfg("saturation", v))
        c = self._slider("Contrast", self.cfg.get("contrast", 1.0), 0.2, 2.0, lambda v: self._set_cfg("contrast", v))
        blur = self._slider("Blur Amount", self.cfg.get("blur", 0.0), 0.0, 20.0, lambda v: self._set_cfg("blur", v))
        box.append(b)
        box.append(s)
        box.append(c)
        box.append(blur)

        tint_toggle = Gtk.Switch(active=bool(self.cfg.get("tint_enabled", False)))
        tint_toggle.connect("notify::active", lambda sw, _ps: self._set_cfg("tint_enabled", sw.get_active()))
        box.append(self._labeled_row("Color Tint", tint_toggle))

        if hasattr(Gtk, "ColorButton"):
            color_btn = Gtk.ColorButton()
            rgba = Gdk.RGBA()
            rgba.parse(self.cfg.get("tint_color", "#521e72"))
            color_btn.set_rgba(rgba)
            color_btn.connect("color-set", self._on_tint_color)
            box.append(self._labeled_row("Tint Color", color_btn))
        else:
            tint_entry = Gtk.Entry()
            tint_entry.set_text(self.cfg.get("tint_color", "#521e72"))
            tint_entry.set_placeholder_text("#521e72")
            tint_entry.connect("activate", self._on_tint_entry)
            box.append(self._labeled_row("Tint Color", tint_entry))

        self.fit_model = Gtk.StringList.new(FIT_MODES)
        self.fit_combo = Gtk.DropDown(model=self.fit_model)
        self.fit_combo.set_selected(self._label_index(self.fit_model, self.cfg.get("fit_mode", "Fill")))
        self.fit_combo.connect("notify::selected", lambda *_: self._on_fit_mode_changed())
        box.append(self._labeled_row("Fit Mode", self.fit_combo))

        star = Gtk.ToggleButton(label="★ Favorite")
        star.set_active(self._is_favorite(self.cfg.get("wallpaper", "")))
        star.connect("toggled", self._on_favorite_toggled)
        box.append(star)

        apply_btn = Gtk.Button(label="Apply")
        # ⚠ `.suggested-action` is chrome's, at PRIORITY_USER (800); the
        # material's generic `button` rule sits at USER+1 and GTK resolves
        # provider priority BEFORE specificity, so wearing the material
        # would otherwise have flattened this window's primary action into
        # every other button. `.primary` is the material's own emphatic
        # button and keeps DEPTH rule 3 true here.
        apply_btn.add_css_class("suggested-action")
        apply_btn.add_css_class("primary")
        apply_btn.connect("clicked", lambda *_: self._apply_selected())
        box.append(apply_btn)
        return box

    def _build_live_page(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.live_model = Gtk.StringList.new(list(LIVE_PRESETS.keys()))
        self.live_combo = Gtk.DropDown(model=self.live_model)
        self.live_combo.set_selected(self._label_index(self.live_model, self.cfg.get("live_preset", "Particle Drift")))
        self.live_combo.connect("notify::selected", lambda *_: self._on_live_preset_changed())
        box.append(self._labeled_row("Effect", self.live_combo))
        hint = Gtk.Label(
            label="Uses swww transition presets:\nParticle Drift, Rain Overlay, Code Rain, Slow Zoom, Aurora Shimmer"
        )
        hint.set_xalign(0.0)
        hint.set_wrap(True)
        box.append(hint)
        btn = Gtk.Button(label="Apply Live Effect")
        btn.connect("clicked", lambda *_: self._apply_selected(use_live=True))
        box.append(btn)
        return box

    def _build_schedule_page(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        for slot in SLOTS:
            model = Gtk.StringList()
            model.append("(Keep current)")
            for p in self.wallpapers:
                model.append(str(p))
            dd = Gtk.DropDown(model=model)
            cur = self.cfg.get("schedule", {}).get(slot, "")
            dd.set_selected(self._label_index(model, cur) if cur else 0)
            self.schedule_rows[slot] = dd
            self.schedule_models[slot] = model
            box.append(self._labeled_row(slot.capitalize(), dd))

        shuffle_sw = Gtk.Switch(active=bool(self.cfg.get("shuffle_enabled", False)))
        shuffle_sw.connect("notify::active", lambda sw, _ps: self._set_cfg("shuffle_enabled", sw.get_active()))
        box.append(self._labeled_row("Shuffle mode", shuffle_sw))

        interval_model = Gtk.StringList.new(["15", "30", "60", "120"])
        interval_dd = Gtk.DropDown(model=interval_model)
        interval_dd.set_selected(self._label_index(interval_model, str(self.cfg.get("shuffle_interval_minutes", 30))))
        interval_dd.connect("notify::selected", lambda *_: self._on_interval_changed(interval_model, interval_dd))
        box.append(self._labeled_row("Shuffle interval (minutes)", interval_dd))

        save_btn = Gtk.Button(label="Save Scheduling")
        save_btn.add_css_class("suggested-action")
        save_btn.add_css_class("primary")
        save_btn.connect("clicked", lambda *_: self._save_schedule())
        box.append(save_btn)
        return box

    def _card_note(self, wp: Path) -> str:
        """The card's one line: which category the file sits in, in the
        sidebar's own words. Read from the same cat_map the filter uses,
        so the note can never name a category the browser does not."""
        try:
            rel = wp.relative_to(_sys_walls())
        except ValueError:
            try:
                rel = wp.relative_to(USR_DIR)
            except ValueError:
                try:
                    rel = wp.relative_to(HYPR_DIR)
                except ValueError:
                    return "System pack"
        folder = rel.parts[0].lower() if len(rel.parts) > 1 else ""
        if not folder:
            return "System pack"
        for cat, folders in self.cat_map.items():
            if cat == "All":
                continue
            if folder in {f.lower() for f in folders}:
                return cat
        return folder.replace("-", " ").replace("_", " ").title()

    def _refresh_grid(self) -> None:
        if not self.grid_flow:
            return
        child = self.grid_flow.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.grid_flow.remove(child)
            child = nxt
        if _KIT is not None:
            # CardGrid tracks its own cards for select_value(); the
            # rebuild has to clear that list too or rings would be driven
            # on widgets that no longer exist.
            self.grid_flow.cards.clear()
        self.tile_btns.clear()
        current = str(self.cfg.get("wallpaper", ""))
        # WIP-650: numbered named cards — bold display name from
        # manifest.tsv, a one-line note, the slug in small mono over the
        # plum-rim footer, the kit ring on the wallpaper actually applied.
        # The listing is the WIP-566 rotation-filtered scan verbatim and
        # clicking a card is the same _on_tile_clicked path as before:
        # this row changed the surface, not what the app does.
        names = _manifest_names() if _KIT is not None else {}
        for i, wp in enumerate(self.visible_wallpapers, start=1):
            pic = Gtk.Picture.new_for_filename(str(wp))
            pic.set_content_fit(Gtk.ContentFit.COVER)
            if _KIT is not None:
                # 180×110 is the kit contract's size for wallpaper-class
                # art (BE's §5.4) — the same preview Settings ▸ Wallpaper
                # uses, so the two galleries are the same gallery.
                pic.set_size_request(180, 110)
                btn = _KIT.NamedCard(
                    names.get(wp.stem,
                              wp.stem.replace("-", " ")
                              .replace("_", " ").title()),
                    note=self._card_note(wp),
                    slug=wp.stem, value=str(wp), preview=pic, number=i)
                btn.set_selected(str(wp) == current)
                btn.set_tooltip_text(wp.name)
                self.grid_flow.add_card(
                    btn, lambda _b, p=wp: self._on_tile_clicked(_b, p))
            else:
                btn = Gtk.Button()
                btn.add_css_class("nyx-tile")
                btn.set_tooltip_text(wp.name)
                if str(wp) == current:
                    btn.add_css_class("selected")
                pic.set_size_request(220, 130)
                btn.set_child(pic)
                btn.connect("clicked", self._on_tile_clicked, wp)
                self.grid_flow.append(btn)
            self.tile_btns[str(wp)] = btn
        if self.visible_wallpapers and not self.selected_wallpaper:
            self.selected_wallpaper = self.visible_wallpapers[0]
        self._refresh_preview()

    def _refresh_preview(self) -> None:
        if not self.preview_pic:
            return
        if self.selected_wallpaper and self.selected_wallpaper.exists():
            self.preview_pic.set_file(Gio.File.new_for_path(str(self.selected_wallpaper)))

    def _on_tile_clicked(self, _btn: Gtk.Button, wp: Path) -> None:
        self.selected_wallpaper = wp
        self._refresh_preview()

    def _label_index(self, model: Gtk.StringList, val: str) -> int:
        n = model.get_n_items()
        for i in range(n):
            if model.get_string(i) == val:
                return i
        return 0

    def _labeled_row(self, title: str, widget: Gtk.Widget) -> Gtk.Widget:
        # DEPTH rules 1 and 7: every control in the right-hand column comes
        # through here, so this is the one place that decides whether that
        # column is a stack of objects or a sheet with text on it. `.nyx-card`
        # asks nyxus_glass for the shared face; `.wp-row` tunes only the
        # padding and radius. No fill and no border is spelled in this file.
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        row.add_css_class("nyx-card")
        row.add_css_class("wp-row")
        lab = Gtk.Label(label=title)
        lab.set_xalign(0.0)
        lab.set_hexpand(True)
        # Rule 3, the ladder: the row's LABEL names the control and gets out
        # of the way; the control itself is the bright thing. `.subtitle` and
        # not `.subtle` -- these labels are the only thing naming what a
        # slider does, so they take the MIDDLE rung, not the dimmest.
        lab.add_css_class("subtitle")
        row.append(lab)
        row.append(widget)
        return row

    def _slider(self, title: str, value: float, lo: float, hi: float, on_change) -> Gtk.Widget:
        adj = Gtk.Adjustment(value=float(value), lower=lo, upper=hi, step_increment=0.05)
        scale = Gtk.Scale(orientation=Gtk.Orientation.HORIZONTAL, adjustment=adj)
        scale.set_digits(2)
        scale.set_draw_value(True)
        scale.connect("value-changed", lambda s: on_change(float(s.get_value())))
        return self._labeled_row(title, scale)

    def _set_cfg(self, key: str, value) -> None:
        self.cfg[key] = value
        self._save_cfg()

    def _on_monitor_changed(self) -> None:
        if not self.monitor_combo or not self.monitor_model:
            return
        idx = self.monitor_combo.get_selected()
        label = self.monitor_model.get_string(idx) if idx >= 0 else "All Monitors"
        self._set_cfg("monitor_target", label)

    def _on_fit_mode_changed(self) -> None:
        if not self.fit_combo or not self.fit_model:
            return
        idx = self.fit_combo.get_selected()
        val = self.fit_model.get_string(idx) if idx >= 0 else "Fill"
        self._set_cfg("fit_mode", val)

    def _on_live_preset_changed(self) -> None:
        if not self.live_combo or not self.live_model:
            return
        idx = self.live_combo.get_selected()
        val = self.live_model.get_string(idx) if idx >= 0 else "Particle Drift"
        self._set_cfg("live_preset", val)

    def _on_tint_color(self, btn) -> None:
        rgba = btn.get_rgba()
        color = "#{:02X}{:02X}{:02X}".format(
            int(rgba.red * 255), int(rgba.green * 255), int(rgba.blue * 255)
        )
        self._set_cfg("tint_color", color)

    def _on_tint_entry(self, entry: Gtk.Entry) -> None:
        val = (entry.get_text() or "").strip()
        if len(val) == 7 and val.startswith("#"):
            self._set_cfg("tint_color", val)

    def _is_favorite(self, path: str) -> bool:
        return path in set(self.cfg.get("favorites", []))

    def _on_favorite_toggled(self, btn: Gtk.ToggleButton) -> None:
        if not self.selected_wallpaper:
            return
        p = str(self.selected_wallpaper)
        favs = set(self.cfg.get("favorites", []))
        if btn.get_active():
            favs.add(p)
        else:
            favs.discard(p)
        self.cfg["favorites"] = sorted(favs)
        self._save_cfg()

    def _processed_path(self, src: Path) -> Path:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        key = json.dumps(
            {
                "src": str(src),
                "b": self.cfg.get("brightness", 1.0),
                "s": self.cfg.get("saturation", 1.0),
                "c": self.cfg.get("contrast", 1.0),
                "t": self.cfg.get("tint_enabled", False),
                "tc": self.cfg.get("tint_color", "#521e72"),
                "bl": self.cfg.get("blur", 0.0),
            },
            sort_keys=True,
        )
        digest = hashlib.sha256(key.encode("utf-8")).hexdigest()[:24]
        return CACHE_DIR / f"processed-{digest}.png"

    def _apply_adjustments(self, src: Path) -> Path:
        out = self._processed_path(src)
        if out.exists() and out.stat().st_size > 0:
            return out
        img = Image.open(src).convert("RGBA")
        img = ImageEnhance.Brightness(img).enhance(float(self.cfg.get("brightness", 1.0)))
        img = ImageEnhance.Color(img).enhance(float(self.cfg.get("saturation", 1.0)))
        img = ImageEnhance.Contrast(img).enhance(float(self.cfg.get("contrast", 1.0)))
        if self.cfg.get("tint_enabled", False):
            tint = self.cfg.get("tint_color", "#521e72").lstrip("#")
            if len(tint) == 6:
                r = int(tint[0:2], 16)
                g = int(tint[2:4], 16)
                b = int(tint[4:6], 16)
                overlay = Image.new("RGBA", img.size, (r, g, b, TINT_OVERLAY_ALPHA))
                img = Image.alpha_composite(img, overlay)
        blur = float(self.cfg.get("blur", 0.0))
        if blur > 0:
            img = img.filter(ImageFilter.GaussianBlur(radius=blur))
        out.parent.mkdir(parents=True, exist_ok=True)
        img.save(out, format="PNG")
        return out

    def _target_output_name(self) -> Optional[str]:
        label = self.cfg.get("monitor_target", "All Monitors")
        for tgt in self.outputs:
            if tgt.label == label:
                return tgt.output
        return None

    def _apply_selected(self, use_live: bool = False) -> None:
        if not self.selected_wallpaper or not self.selected_wallpaper.exists():
            return
        src = self.selected_wallpaper
        apply_img = self._apply_adjustments(src)
        # WIP-555 — Apply is the whole point of this window; make sure it
        # actually reaches the screen even if a shader sky is currently
        # selected. See the toggle at the top of the Adjustments page for
        # the way back.
        _set_sky_mode("wallpaper")
        if shutil.which("swww"):
            preset_name = self.cfg.get("live_preset", "Particle Drift")
            tr_type, tr_duration = LIVE_PRESETS.get(preset_name, ("any", 1.2))
            if not use_live:
                tr_type, tr_duration = ("any", 1.0)
            cmd = [
                "swww",
                "img",
                str(apply_img),
                "--transition-type",
                tr_type,
                "--transition-duration",
                str(tr_duration),
            ]
            out_name = self._target_output_name()
            if out_name:
                cmd.extend(["-o", out_name])
            _run(cmd, timeout=10)
        elif shutil.which("nyxus-set-wallpaper.sh"):
            _run(["nyxus-set-wallpaper.sh", str(apply_img)], timeout=12)
        self.cfg["wallpaper"] = str(src)
        self._save_cfg()
        self._refresh_grid()

    def _on_interval_changed(self, model: Gtk.StringList, dd: Gtk.DropDown) -> None:
        idx = dd.get_selected()
        val = model.get_string(idx) if idx >= 0 else "30"
        self._set_cfg("shuffle_interval_minutes", int(val))

    def _save_schedule(self) -> None:
        sched = self.cfg.get("schedule", {})
        for slot, dd in self.schedule_rows.items():
            model = self.schedule_models[slot]
            idx = dd.get_selected()
            val = model.get_string(idx) if idx >= 0 else "(Keep current)"
            sched[slot] = "" if val == "(Keep current)" else val
        self.cfg["schedule"] = sched
        self._save_cfg()
        self._write_scheduler_units()

    def _write_scheduler_units(self) -> None:
        SCHED_SCRIPT.parent.mkdir(parents=True, exist_ok=True)
        SCHED_UNIT_DIR.mkdir(parents=True, exist_ok=True)
        script = f"""#!/usr/bin/env bash
set -euo pipefail
CFG="{CFG_PATH}"
if [[ ! -f "$CFG" ]]; then exit 0; fi
readarray -t vals < <(python3 - <<'PYTHON_SCRIPT'
import datetime
import json
import pathlib
import random
p=pathlib.Path("{CFG_PATH}")
cfg=json.loads(p.read_text(encoding="utf-8"))
hour=datetime.datetime.now().hour
morning_start, afternoon_start, evening_start, night_start = {(
    MORNING_START_HOUR,
    AFTERNOON_START_HOUR,
    EVENING_START_HOUR,
    NIGHT_START_HOUR,
)}
if morning_start <= hour < afternoon_start:
    slot = "morning"
elif afternoon_start <= hour < evening_start:
    slot = "afternoon"
elif evening_start <= hour < night_start:
    slot = "evening"
else:
    slot = "night"
sched=cfg.get("schedule",{{}})
shuffle=bool(cfg.get("shuffle_enabled",False))
target=sched.get(slot,"")
walls=[x for x in sched.values() if isinstance(x,str) and x]
if shuffle and walls:
    target=random.choice(walls)
print(target)
print(cfg.get("monitor_target","All Monitors"))
PYTHON_SCRIPT
)
IMG="${{vals[0]:-}}"
OUT="${{vals[1]:-All Monitors}}"
[[ -n "$IMG" && -f "$IMG" ]] || exit 0
if command -v swww >/dev/null 2>&1; then
  if [[ "$OUT" == "All Monitors" ]]; then
    swww img "$IMG" --transition-type any --transition-duration 1.0 >/dev/null 2>&1 || true
  else
    swww img "$IMG" --transition-type any --transition-duration 1.0 -o "$OUT" >/dev/null 2>&1 || true
  fi
elif command -v nyxus-set-wallpaper.sh >/dev/null 2>&1; then
  nyxus-set-wallpaper.sh "$IMG" >/dev/null 2>&1 || true
fi
"""
        SCHED_SCRIPT.write_text(script, encoding="utf-8")
        SCHED_SCRIPT.chmod(0o755)

        service = f"""[Unit]
Description=NYXUS Wallpaper Studio schedule service
[Service]
Type=oneshot
ExecStart={SCHED_SCRIPT}
"""
        interval = int(self.cfg.get("shuffle_interval_minutes", 30))
        timer = f"""[Unit]
Description=NYXUS Wallpaper Studio schedule timer
[Timer]
OnBootSec=2min
OnUnitActiveSec={interval}min
Persistent=true
[Install]
WantedBy=timers.target
"""
        SCHED_SERVICE.write_text(service, encoding="utf-8")
        SCHED_TIMER.write_text(timer, encoding="utf-8")
        _run(["systemctl", "--user", "daemon-reload"], timeout=5)
        _run(["systemctl", "--user", "enable", "--now", "nyxus-wallpaper-studio.timer"], timeout=8)


def main() -> int:
    app = WallpaperStudio()
    return int(app.run([]))


if __name__ == "__main__":
    raise SystemExit(main())
