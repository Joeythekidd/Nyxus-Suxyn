#!/usr/bin/env python3
"""
NYXUS Desktop — interactive layer-shell desktop client.

Replaces swaybg. Paints the wallpaper itself per-monitor at the `bottom`
layer-shell layer (under bars, under all windows). Catches mouse events
on the wallpaper and dispatches to nyxus-context-menu.sh.

Turn 1 scope (this file): wallpaper paint + click dispatch + multi-monitor
+ hot-plug + IPC socket hook for live wallpaper hot-swap. No icons yet
(those land in T2).

Config:  ~/.config/nyxus/desktop.toml  (wallpaper, fit, bg_color)
State:   ~/.config/nyxus/desktop-icons.json  (used by T2)
Log:     ~/.cache/nyxus/desktop.log
IPC:     $XDG_RUNTIME_DIR/nyxus-desktop.sock  (line protocol)
"""
from __future__ import annotations

import hashlib
import json
import logging
import logging.handlers
import os
import shlex
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Optional
from urllib.parse import unquote, urlparse
import xml.etree.ElementTree as ET

import gi

# --- hard-required deps -----------------------------------------------------
try:
    gi.require_version("Gtk", "4.0")
    gi.require_version("Gdk", "4.0")
    from gi.repository import Gdk, Gio, GLib, Gtk  # noqa: E402
except Exception as _gtk_err:
    sys.stderr.write(f"nyxus_desktop: GTK4 unavailable ({_gtk_err}); "
                     "falling back to swaybg.\n")
    os.execvp("swaybg", [
        "swaybg", "-i",
        "/usr/share/backgrounds/nyxus/nyxus-black-hole-4k.png",
        "-m", "fill", "-c", "#000000",
    ])

# --- soft-required: gtk4-layer-shell (no shell layer = no desktop) ---------
try:
    gi.require_version("Gtk4LayerShell", "1.0")
    from gi.repository import Gtk4LayerShell as LayerShell  # noqa: E402
except Exception as _ls_err:
    sys.stderr.write(f"nyxus_desktop: gtk4-layer-shell unavailable "
                     f"({_ls_err}); falling back to swaybg.\n")
    os.execvp("swaybg", [
        "swaybg", "-i",
        "/usr/share/backgrounds/nyxus/nyxus-black-hole-4k.png",
        "-m", "fill", "-c", "#000000",
    ])

# ---------- paths ----------
HOME = Path(os.path.expanduser("~"))
CFG_DIR = HOME / ".config" / "nyxus"
CACHE_DIR = HOME / ".cache" / "nyxus"
CFG_DIR.mkdir(parents=True, exist_ok=True)
CACHE_DIR.mkdir(parents=True, exist_ok=True)
CFG_FILE = CFG_DIR / "desktop.toml"
LOG_FILE = CACHE_DIR / "desktop.log"
SOCK_PATH = Path(
    os.environ.get("XDG_RUNTIME_DIR", "/tmp")
) / "nyxus-desktop.sock"

DEFAULT_WALL = Path("/usr/share/backgrounds/nyxus/nyxus-black-hole-4k.png")
# The code default must agree with what skel ships, and it did not. skel's
# desktop.toml says `bg_color = "transparent"` for a documented reason -- this
# client sits on the BOTTOM layer, one ABOVE the BACKGROUND layer where
# nyxus-ws-wallpaperd and nyxus-live-wallpaper paint, so an opaque fill here
# hides both. But load_config() seeds its dict with DEFAULT_BG *before* reading
# the file, so any user WITHOUT that file -- a home not built from skel, or one
# where it was deleted -- got the opaque "#040b0e" and a desktop that covered
# the wallpaper and every per-workspace still.
#
# That is not hypothetical: it is exactly what the preview session showed on
# 2026-08-08 once WIP-174 made the layer surface work at all -- a flat dark
# field over everything -- and it was briefly mistaken for a layer-ordering
# problem. There is no ordering problem. There was a default that disagreed
# with the shipped config. Opaque is now strictly opt-in, the way the skel
# comment always said it was.
DEFAULT_BG = "transparent"
CONTEXT_MENU = "nyxus-context-menu.sh"
CONTEXT_MENU_FALLBACK = Path("/usr/local/bin") / CONTEXT_MENU

# ── WIP-557 · ASK THE SHELL FIRST ─────────────────────────────────────────
# The script above draws rofi. rofi is a different toolkit, so the desktop's
# right-click menu never matched anything else on the screen, and the owner
# reported it as "the odd one that didnt belong and wasnt themed" more than
# once. WIP-126 built shell/ContextMenu.qml for exactly this and recorded the
# script as the FALLBACK -- but nothing ever asked the QML surface, so the
# fallback was the only path there was. This module is where that was decided,
# so this module is where it is fixed.
#
# `qs ipc call` prints "Target not found." and STILL EXITS 0 when there is no
# shell (measured 2026-08-10, and again 2026-08-12 against the live session),
# so the return code says nothing. The handler answers with a distinctive
# string and we match on THAT -- the same discipline nyxus-lock-guard uses
# against the `lock` target.
QS_BIN = "qs"
MENU_IPC_TARGET = "menu"
MENU_IPC_OK = "opened"
# Bounded because this runs on the GTK main loop: a shell that has wedged
# must cost one visibly slow right-click, not a frozen desktop. A healthy
# answer is single-digit milliseconds.
MENU_IPC_TIMEOUT = 1.0
# W2-17: Space on an icon shows the shell's one Quick Look (QuickLook.qml, the preview Files and Start use). Asked for the
# same way as the menu, and believed the same way: only when it says so.
LOOK_IPC_TARGET = "quicklook"
LOOK_IPC_OK = "shown"
THUMB_DIR = HOME / ".cache" / "thumbnails" / "normal"
THUMB_DIR.mkdir(parents=True, exist_ok=True)
THUMB_SIZE = 128
# Same XDG recents file GTK and Start already write. Do not invent a second
# store (Launcher.qml recentFiles reads this path).
XBEL = HOME / ".local" / "share" / "recently-used.xbel"
# The Recents and USB windows. Black, white and a little dark wine since T-0208 (the names are from the ice look).
ICE_FOCUS = "#f4f1f6"
ICE_HOVER = "#d0cdd4"
ICE_SEAM = "#5a565f"
VOID = "#050407"
ICE_PEAK = "#ffffff"
MAGMA_FILL = "#701848"
IMAGE_MIMES = {"image/png", "image/jpeg", "image/jpg", "image/webp",
               "image/gif", "image/bmp", "image/tiff"}

# ---------- logging ----------
log = logging.getLogger("nyxus_desktop")
log.setLevel(logging.INFO)
_handler = logging.handlers.RotatingFileHandler(
    LOG_FILE, maxBytes=512_000, backupCount=3
)
_handler.setFormatter(
    logging.Formatter("%(asctime)s %(levelname)s %(message)s")
)
log.addHandler(_handler)

# A native crash used to leave NOTHING readable: the 2026-11-24 SEGV was a stack
# overflow inside libgtk-4 (one function calling itself ~50 000 deep, leaf
# clock_gettime) and the core dump had no Python frames, so nobody could say
# which widget or icon triggered it. faulthandler writes the Python stack of
# every thread to this file at the moment of the crash, so the next one names
# its own cause. The launcher (nyxus-desktop) restarts us.
try:
    import faulthandler
    _crash_fh = open(CACHE_DIR / "desktop-crash.log", "a", buffering=1)
    _crash_fh.write(f"--- start pid={os.getpid()} {time.strftime('%F %T')}\n")
    faulthandler.enable(file=_crash_fh, all_threads=True)
except Exception:                                  # never block the desktop
    pass


# ---------- child environment ----------
# Q-031 r1 (D3): on a hybrid laptop bin/nyxus-igpu-env starts THIS process with NVIDIA's EGL vendor and Vulkan
# driver hidden, so the desktop layer itself renders on the integrated GPU. Those two variables are for this
# process only: an app launched from a desktop icon or through xdg-open (a game, Blender, `prime-run X`) must
# still be able to use the NVIDIA card. The wrapper marks what it set and keeps the originals; every child this
# file starts gets them restored (or removed when they were not set before).
_IGPU_VARS = (("__EGL_VENDOR_LIBRARY_FILENAMES", "NYXUS_IGPU_ORIG_EGL"),
              ("VK_LOADER_DRIVERS_DISABLE", "NYXUS_IGPU_ORIG_VK"))


def _child_env(base=None) -> dict:
    env = dict(os.environ if base is None else base)
    # bin/nyxus-desktop preloads GTK 4's layer-shell library, for this process only. In an app built on GTK 3 (Chromium,
    # Electron, Thunderbird) it brings GTK 4 in beside it, and the app aborts while it starts (T-0160).
    keep = [lib for lib in env.pop("LD_PRELOAD", "").replace(":", " ").split() if "gtk4-layer-shell" not in lib]
    if keep:
        env["LD_PRELOAD"] = ":".join(keep)
    if env.pop("NYXUS_IGPU_ENV", None) != "1":
        return env
    saved = env.pop("NYXUS_IGPU_SAVED", "").split()
    for var, orig_key in _IGPU_VARS:
        orig = env.pop(orig_key, None)
        if var in saved and orig is not None:
            env[var] = orig
        else:
            env.pop(var, None)
    return env


# ---------- child reaping ----------
def _spawn(argv, **kwargs) -> subprocess.Popen:
    """Popen + a daemon thread that wait()s on the child.

    Fire-and-forget Popen calls were never waited on, so every xdg-open /
    helper that exited stayed as a <defunct> zombie under this long-lived
    process. Waiting per-child (not SIGCHLD=SIG_IGN) keeps subprocess.run
    return codes intact elsewhere in this file.

    Every child gets `_child_env` (Q-031 r1): the integrated-GPU-only
    variables of this process never reach an app it launches.
    """
    kwargs["env"] = _child_env(kwargs.get("env"))
    proc = subprocess.Popen(argv, **kwargs)
    threading.Thread(target=proc.wait, name=f"reap-{proc.pid}",
                     daemon=True).start()
    return proc


# ---------- config ----------
def load_config() -> dict:
    """Return wallpaper config. TOML if available, else defaults."""
    cfg = {
        "wallpaper": str(DEFAULT_WALL),
        "fit": "fill",
        "bg_color": DEFAULT_BG,
    }
    if CFG_FILE.exists():
        try:
            import tomllib  # py 3.11+
            with CFG_FILE.open("rb") as f:
                data = tomllib.load(f)
            cfg.update({k: v for k, v in data.items() if k in cfg})
        except Exception as e:
            log.warning("config parse failed: %s", e)
    # resolve ~ in wallpaper
    cfg["wallpaper"] = os.path.expanduser(cfg["wallpaper"])
    return cfg


def paints_background(cfg: dict) -> bool:
    """True when this client owns the desktop background, false when it does
    not and is only a click/icon surface over somebody else's wallpaper.

    `bg_color` has been read out of desktop.toml and named in this file's
    docstring since it was written, but was never applied — the fill was a
    hardcoded `#040b0e` in the CSS blob, so the surface was always opaque.
    That matters, because this client sits on the BOTTOM layer-shell layer,
    one layer ABOVE the BACKGROUND layer where nyxus-ws-wallpaperd (awww,
    per-workspace stills) and nyxus-live-wallpaper (mpvpaper, the animated
    wall) paint. An opaque fill here hides both, so simply starting the
    desktop layer would have silently cost NYXUS per-workspace wallpapers and
    the living wallpaper — features that already work.

    `bg_color = "transparent"`, which is what skel ships, keeps those two
    painters authoritative and reduces this surface to the job nothing else
    does: catching right-clicks on the desktop and (from T2) holding icons.
    """
    return str(cfg.get("bg_color", DEFAULT_BG)).strip().lower() not in (
        "transparent", "none", "",
    )


# ── WIP-783 · WHY `bg_color = "transparent"` NEVER ONCE TOOK EFFECT ───────
# The class `window.nyx-transparent` is the opt-out that `etc/skel/.config/
# gtk-4.0/gtk.css` already ships, in its own words, "for the surfaces that
# genuinely want the wallpaper straight through". This surface is the largest
# one in the build and it was never given the class.
#
# The reason it needs one is a CASCADE PRIORITY, not a missing rule. GTK4
# loads the user's `gtk-4.0/gtk.css` at GTK_STYLE_PROVIDER_PRIORITY_USER (800)
# and `bg_css()` below installs at GTK_STYLE_PROVIDER_PRIORITY_APPLICATION
# (600). Priority outranks specificity in GTK's cascade, so
# `window { … ten-layer glass … }` in that sheet beat
# `window.background { background: transparent }` here every single time.
# `bg_color` was read, honoured, and overruled 500 lines away in another file.
#
# What that cost, measured on the live preview session 2026-08-17 with `grim`
# against the wallpaper file over the same 400x135 rectangle of bare desktop:
#
#     desktop layer running   gain 0.040  lift (7.7, 10.2, 23.2)  range  14.8
#     desktop layer stopped   gain 0.932  lift (5.9,  5.9, 13.6)  range 184.0
#
# i.e. 96% of the wallpaper was gone and 92% of its contrast range with it —
# the whole screen reduced to a flat near-black field whose median luminance
# was 12.5 of 255 where the wallpaper's own is 51.0. That is the "dull"
# the owner reported, and it is why every glass surface above it (bar,
# launcher, side panel, menus) reads flat too: they are translucent, so what
# they show through themselves was this veil and not his wallpaper. The
# first-boot wizard escaped it because the wizard is an ordinary GTK window,
# which is exactly what that glass stack is FOR and where it is correct.
#
# NOT the per-app tint. `nyxus-tintd` writes `general:col.active_border` and
# nothing else; measured with it off, the numbers above move by 0.001 of gain.
def transparent_css_class(cfg: dict) -> str | None:
    """The css class this surface needs, or None when it paints its own fill."""
    return None if paints_background(cfg) else "nyx-transparent"


def bg_css(cfg: dict) -> bytes:
    """CSS for the desktop's own background fill.

    The window itself has to be styled too, not just the child box: GTK's
    `window.background` paints an opaque theme fill regardless of what the
    child does, so a transparent box over an opaque window is still opaque.
    """
    fill = str(cfg.get("bg_color", DEFAULT_BG)).strip() \
        if paints_background(cfg) else "transparent"
    return (
        f"window.background {{ background: {fill}; }}\n"
        f".nyxus-desktop-bg {{ background: {fill}; }}\n"
    ).encode()


def save_config(cfg: dict) -> None:
    lines = [
        f'wallpaper = "{cfg["wallpaper"]}"',
        f'fit = "{cfg["fit"]}"',
        f'bg_color = "{cfg["bg_color"]}"',
    ]
    CFG_FILE.write_text("\n".join(lines) + "\n")


# ---------- thumbnail (XDG spec) ----------
def thumbnail_for(path: Path, mime: Optional[str]) -> Optional[Path]:
    """Return a cached thumbnail PNG path per XDG thumbnail spec, or None.

    Spec: ~/.cache/thumbnails/normal/<md5(file://uri)>.png  (128px max).
    Generates on demand for image MIMEs only (non-blocking from caller's
    perspective — caller decides when to invoke).
    """
    if not mime or mime not in IMAGE_MIMES:
        return None
    try:
        uri = "file://" + str(path.resolve())
        digest = hashlib.md5(uri.encode("utf-8")).hexdigest()
        thumb = THUMB_DIR / f"{digest}.png"
        # validate cache: regen if missing or older than source
        try:
            src_mtime = path.stat().st_mtime
        except OSError:
            return None
        if thumb.exists() and thumb.stat().st_mtime >= src_mtime:
            return thumb
        # generate via GdkPixbuf
        try:
            from gi.repository import GdkPixbuf
            pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                str(path), THUMB_SIZE, THUMB_SIZE, True)
            pb.savev(str(thumb), "png",
                     ["tEXt::Thumb::URI", "tEXt::Thumb::MTime"],
                     [uri, str(int(src_mtime))])
            return thumb
        except Exception as e:
            log.debug("thumbnail gen failed for %s: %s", path, e)
            return None
    except Exception:
        return None


def xdg_recents(limit: int = 16) -> list[Path]:
    """Recently opened files GTK already recorded. Missing files are dropped."""
    if not XBEL.is_file():
        return []
    try:
        root = ET.parse(XBEL).getroot()
    except (ET.ParseError, OSError):
        return []
    scored: list[tuple[str, Path]] = []
    for b in root.iter("bookmark"):
        href = b.get("href") or ""
        if not href.startswith("file://"):
            continue
        path = Path(unquote(href[7:]))
        if not path.is_file():
            continue
        scored.append((b.get("visited") or b.get("modified") or "", path))
    scored.sort(reverse=True)
    out: list[Path] = []
    seen: set[str] = set()
    for _, path in scored:
        key = str(path)
        if key in seen:
            continue
        seen.add(key)
        out.append(path)
        if len(out) >= limit:
            break
    return out


def removable_devices() -> list[dict]:
    """Same removable rule UsbWatch uses: rm / hotplug / usb / mmc + fstype."""
    try:
        rc = subprocess.run(
            ["lsblk", "-J", "-b", "-o",
             "NAME,PATH,SIZE,TYPE,RM,HOTPLUG,TRAN,FSTYPE,LABEL,MOUNTPOINT,"
             "VENDOR,MODEL"],
            capture_output=True, text=True, timeout=8)
        tree = json.loads(rc.stdout).get("blockdevices") or []
    except (OSError, json.JSONDecodeError, subprocess.TimeoutExpired):
        return []
    found: list[dict] = []

    def removable(d: dict) -> bool:
        rm = d.get("rm")
        hp = d.get("hotplug")
        return (rm is True or rm in (1, "1")
                or hp is True or hp in (1, "1")
                or d.get("tran") in ("usb", "mmc"))

    def visit(d: dict, parent: Optional[dict]) -> None:
        is_rm = removable(d) or (parent is not None and removable(parent))
        fstype = str(d.get("fstype") or "")
        if is_rm and fstype and fstype != "swap":
            label = d.get("label") or ""
            src = parent or d
            vm = " ".join(x for x in (src.get("vendor"), src.get("model"))
                          if x and str(x).strip())
            found.append({
                "name": str(label or vm or d.get("name") or d.get("path")),
                "path": str(d.get("path") or ""),
                "mount": str(d.get("mountpoint") or ""),
            })
        for kid in d.get("children") or []:
            visit(kid, d)

    for disk in tree:
        visit(disk, None)
    return [d for d in found if d.get("path")]


def eject_device(path: str) -> None:
    """udisksctl unmount + power-off — same chain as UsbWatch.eject."""
    _spawn(
        ["sh", "-c",
         'p="$1"; '
         'udisksctl unmount --no-user-interaction -b "$p" 2>/dev/null; '
         'disk=$(lsblk -no PKNAME "$p" 2>/dev/null); '
         '[ -n "$disk" ] && p="/dev/$disk"; '
         'exec udisksctl power-off --no-user-interaction -b "$p"',
         "sh", path],
        start_new_session=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


# The chrome of Recents / USB. Never a
# Gtk.MessageDialog as the only UI (TRK-3188).
ICE_PANE_CSS = f"""
.desk-ice {{ background-color: {VOID}; color: {ICE_PEAK}; }}
.desk-ice-kicker {{
    font-size: 11px; letter-spacing: 2px; color: {ICE_FOCUS};
}}
.desk-ice-word {{ font-size: 22px; font-weight: 700; color: {ICE_PEAK}; }}
.desk-ice-hint {{ font-size: 13px; color: {ICE_HOVER}; }}
.desk-ice-row {{
    padding: 8px 10px;
    border: 1px solid {ICE_SEAM};
    border-radius: 10px;
}}
.ice-cta {{
    background-color: {ICE_FOCUS}; border: 1px solid {ICE_FOCUS};
    color: {VOID}; font-weight: 700;
}}
.ice-cta:hover {{
    background-color: {ICE_HOVER}; border-color: {ICE_HOVER};
    color: {VOID};
}}
.ice-cta:active {{
    background-color: {ICE_SEAM}; border-color: {ICE_FOCUS};
    color: {ICE_PEAK};
}}
.ghost {{
    background-color: transparent; border: 1px solid {ICE_SEAM};
    color: {ICE_PEAK};
}}
.ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(244, 241, 246, 0.10);
    color: {ICE_HOVER};
}}
.magma {{
    background-color: {MAGMA_FILL};
    border: 1px solid {MAGMA_FILL};
    color: {ICE_PEAK};
}}
"""


def apply_ice(window) -> None:
    for extra in (Path("/opt/nyxus"), Path(__file__).resolve().parent.parent):
        s = str(extra)
        if s not in sys.path:
            sys.path.insert(0, s)
    try:
        from nyxus_glass import apply_glass
        apply_glass(window, ICE_PANE_CSS)
        return
    except Exception:
        pass
    provider = Gtk.CssProvider()
    provider.load_from_data(ICE_PANE_CSS.encode())
    Gtk.StyleContext.add_provider_for_display(
        window.get_display(), provider,
        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
    )


def _open_path(path: Path) -> None:
    _spawn(
        ["xdg-open", str(path)],
        start_new_session=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def _copy_text(text: str) -> None:
    try:
        subprocess.run(
            ["wl-copy"], input=text.encode("utf-8"),
            timeout=3, check=False)
    except (OSError, subprocess.TimeoutExpired):
        pass


def _usb_via_watch(fn: str, path: str) -> bool:
    """Prefer live UsbWatch IPC; False means the caller should udisksctl."""
    try:
        rc = subprocess.run(
            ["qs", "ipc", "call", "usb", fn, path],
            capture_output=True, text=True, timeout=4)
    except (OSError, subprocess.TimeoutExpired):
        return False
    out = (rc.stdout or "") + (rc.stderr or "")
    if "Target not found" in out:
        return False
    return "ejecting" in out or "unmounting" in out


class IceRecents(Gtk.ApplicationWindow):
    """XDG recently-used.xbel — the file Start already reads. Honest empty."""

    def __init__(self, app: Gtk.Application) -> None:
        super().__init__(application=app, title="Recents")
        self.set_default_size(560, 520)
        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        desk.add_css_class("desk-ice")
        self.set_child(desk)
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        card.set_margin_top(16)
        card.set_margin_bottom(16)
        card.set_margin_start(18)
        card.set_margin_end(18)
        desk.append(card)
        kicker = Gtk.Label(label="RECENTS", xalign=0)
        kicker.add_css_class("desk-ice-kicker")
        word = Gtk.Label(label="Recently opened", xalign=0)
        word.add_css_class("desk-ice-word")
        hint = Gtk.Label(
            label="The same list Start already reads (~/.local/share/recently-used.xbel).",
            xalign=0, wrap=True)
        hint.add_css_class("desk-ice-hint")
        card.append(kicker)
        card.append(word)
        card.append(hint)
        self._list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_min_content_height(280)
        sc.set_child(self._list)
        card.append(sc)
        hop = Gtk.Button(label="Today's screenshots")
        hop.add_css_class("ghost")
        hop.connect("clicked", self._shots)
        card.append(hop)
        self._fill()
        apply_ice(self)
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed",
                   lambda *a: self.close() if a[1] == Gdk.KEY_Escape else False)
        kc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        self.add_controller(kc)

    def _shots(self, *_a) -> None:
        _spawn(
            ["nyxus-screenshot", "recents"],
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    def _fill(self) -> None:
        while (c := self._list.get_first_child()):
            self._list.remove(c)
        paths = xdg_recents()
        if not paths:
            lab = Gtk.Label(
                label="Nothing recent. Open a file and it will appear here.",
                xalign=0, wrap=True)
            lab.add_css_class("desk-ice-hint")
            self._list.append(lab)
            return
        for path in paths:
            self._list.append(self._row(path))

    def _row(self, path: Path) -> Gtk.Widget:
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        row.add_css_class("desk-ice-row")
        name = Gtk.Label(label=path.name, xalign=0)
        name.set_hexpand(True)
        sub = path.parent.name or str(path.parent)
        stack = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        stack.set_hexpand(True)
        stack.append(name)
        where = Gtk.Label(label=sub, xalign=0)
        where.add_css_class("desk-ice-hint")
        stack.append(where)
        row.append(stack)
        op = Gtk.Button(label="Open")
        op.add_css_class("ice-cta")
        op.connect("clicked", lambda *_: _open_path(path))
        cp = Gtk.Button(label="Copy path")
        cp.add_css_class("ghost")
        cp.connect("clicked", lambda *_: _copy_text(str(path)))
        row.append(op)
        row.append(cp)
        return row


class IceUsb(Gtk.ApplicationWindow):
    """Removable drives + Eject through UsbWatch or the same udisksctl chain."""

    def __init__(self, app: Gtk.Application) -> None:
        super().__init__(application=app, title="Eject USB")
        self.set_default_size(520, 420)
        desk = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        desk.add_css_class("desk-ice")
        self.set_child(desk)
        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        card.set_margin_top(16)
        card.set_margin_bottom(16)
        card.set_margin_start(18)
        card.set_margin_end(18)
        desk.append(card)
        kicker = Gtk.Label(label="REMOVABLE", xalign=0)
        kicker.add_css_class("desk-ice-kicker")
        word = Gtk.Label(label="Eject a drive", xalign=0)
        word.add_css_class("desk-ice-word")
        hint = Gtk.Label(
            label="Wait until it disappears, then unplug. Same udisksctl chain as Settings ▸ USB.",
            xalign=0, wrap=True)
        hint.add_css_class("desk-ice-hint")
        card.append(kicker)
        card.append(word)
        card.append(hint)
        self._list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_min_content_height(220)
        sc.set_child(self._list)
        card.append(sc)
        self._fill()
        apply_ice(self)
        kc = Gtk.EventControllerKey()
        kc.connect("key-pressed",
                   lambda *a: self.close() if a[1] == Gdk.KEY_Escape else False)
        kc.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        self.add_controller(kc)

    def _fill(self) -> None:
        while (c := self._list.get_first_child()):
            self._list.remove(c)
        devices = removable_devices()
        if not devices:
            lab = Gtk.Label(
                label="Nothing removable is connected.",
                xalign=0, wrap=True)
            lab.add_css_class("desk-ice-hint")
            self._list.append(lab)
            return
        for dev in devices:
            self._list.append(self._row(dev))

    def _row(self, dev: dict) -> Gtk.Widget:
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        row.add_css_class("desk-ice-row")
        stack = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        stack.set_hexpand(True)
        name = Gtk.Label(label=str(dev.get("name") or dev.get("path")), xalign=0)
        stack.append(name)
        mount = str(dev.get("mount") or "")
        where = Gtk.Label(
            label=mount if mount else "Not opened yet",
            xalign=0)
        where.add_css_class("desk-ice-hint")
        stack.append(where)
        row.append(stack)
        ej = Gtk.Button(label="Eject")
        ej.add_css_class("magma")
        ej.connect("clicked", lambda *_: self._eject(str(dev.get("path") or "")))
        row.append(ej)
        return row

    def _eject(self, path: str) -> None:
        if not path:
            return
        if not _usb_via_watch("ejectDev", path):
            eject_device(path)
        GLib.timeout_add(900, self._refill)

    def _refill(self) -> bool:
        self._fill()
        return False


def unique_dest(directory: Path, name: str) -> Path:
    """directory/name, or "stem (2).ext", "stem (3).ext"... never an existing
    path: a drop or a paste must never overwrite anything."""
    dest = directory / name
    if not dest.exists() and not dest.is_symlink():
        return dest
    stem, suffix = os.path.splitext(name)
    if name.startswith(".") and not suffix:
        stem, suffix = name, ""
    if os.path.isdir(directory / name):      # a folder: the whole name is the stem
        stem, suffix = name, ""
    n = 2
    while True:
        cand = directory / f"{stem} ({n}){suffix}"
        if not cand.exists() and not cand.is_symlink():
            return cand
        n += 1


def place_on_desktop(src: Path, move: bool = False,
                     desktop: Optional[Path] = None) -> Optional[Path]:
    """Copy (or move) one file or folder onto the desktop folder.

    Returns the new path, or None when there was nothing to do (the source is
    already on the desktop, or it is missing). Never overwrites.
    """
    desktop = desktop or DESKTOP_DIR
    try:
        src = Path(src)
        if not (src.exists() or src.is_symlink()):
            log.warning("place_on_desktop: missing %s", src)
            return None
        if src.resolve().parent == desktop.resolve():
            return None
        desktop.mkdir(parents=True, exist_ok=True)
        dest = unique_dest(desktop, src.name)
        if move:
            shutil.move(str(src), str(dest))
        elif src.is_dir() and not src.is_symlink():
            shutil.copytree(src, dest, symlinks=True)
        else:
            shutil.copy2(src, dest, follow_symlinks=False)
        log.info("%s %s -> %s", "moved" if move else "copied", src, dest)
        return dest
    except Exception as e:
        log.warning("place_on_desktop failed %s: %s", src, e)
        return None


def drop_cli(args: list) -> int:
    """nyxus_desktop.py --drop copy|move PATH_OR_URI...  (used by the shell's
    LiveWall when a file is dropped on empty desktop)."""
    if not args or args[0] not in ("copy", "move"):
        sys.stderr.write("usage: --drop copy|move PATH...\n")
        return 2
    move = args[0] == "move"
    for a in args[1:]:
        paths = uris_to_paths(a) if a.startswith("file://") else [Path(a)]
        for src in paths:
            r = place_on_desktop(src, move)
            print(f"ok {src} -> {r}" if r else f"skip {src}")
    ipc_send("REFRESH")
    return 0


# ---------- Phase 10 (2026-12-01): Ctrl+C / Ctrl+X / Ctrl+V on the desktop ----------
# The Files app's own engine (files-io.py in the shell tree) does the work, so the desktop and Files agree on
# everything: Copy = text/uri-list, Cut = x-special/gnome-copied-files "cut" (what every file manager reads as
# a move), Paste = a copy, or for a cut a VERIFIED move (rename on one drive; copy -> verify -> remove across
# drives), never overwriting ("name (2)"), one Ctrl+Z step in Files; a finished cut empties the clipboard.
# Without the shell tree the old in-process paths below still work.
# The account's own copy of the shell, else the system's (T-0159: an account made from the 2.0 image has no copy).
FILES_IO = next((p for p in (HOME / ".config" / "quickshell" / "files-io.py", Path("/usr/share/nyxus/quickshell/files-io.py")) if p.is_file()),
                HOME / ".config" / "quickshell" / "files-io.py")


def _files_io_ok() -> bool:
    """files-io.py is there AND new enough (has `pasteto` and the cut format). An older shell tree
    (a machine not synced yet) falls back to the in-process paths instead of half-working."""
    try:
        return FILES_IO.is_file() and "def cmd_pasteto" in FILES_IO.read_text(errors="replace")
    except OSError:
        return False


def clip_set(op: str, paths: "list[Path]") -> bool:
    """Put files on the clipboard: op "copy" or "cut"."""
    paths = [str(Path(p)) for p in paths]
    if not paths:
        return False
    if _files_io_ok():
        try:
            r = subprocess.run(["python3", str(FILES_IO), "clipset", op, *paths],
                               capture_output=True, text=True, timeout=6)
            return '"ok": true' in (r.stdout or "")
        except Exception as e:
            log.warning("clip_set via files-io failed: %s", e)
    uris = [Path(p).absolute().as_uri() for p in paths]
    if op == "cut":
        mime, data = "x-special/gnome-copied-files", "cut\n" + "\n".join(uris)
    else:
        mime, data = "text/uri-list", "\r\n".join(uris) + "\r\n"
    try:
        subprocess.run(["wl-copy", "--type", mime], input=data.encode("utf-8"), timeout=3, check=False)
        return True
    except Exception as e:
        log.warning("clip_set failed: %s", e)
        return False


def paste_to_desktop() -> "tuple[bool, str]":
    """Paste the clipboard's files onto the desktop. (ok, a line to show)."""
    if _files_io_ok():
        try:
            DESKTOP_DIR.mkdir(parents=True, exist_ok=True)
            r = subprocess.run(["python3", str(FILES_IO), "pasteto", str(DESKTOP_DIR)],
                               capture_output=True, text=True, timeout=3600)
            res = None
            for line in reversed((r.stdout or "").strip().splitlines()):
                try:
                    j = json.loads(line)
                except ValueError:
                    continue
                if j.get("done"):
                    res = j
                    break
            if res is None:
                return False, "Paste did not finish"
            n = len(res.get("made") or [])
            if res.get("ok"):
                what = "Moved" if res.get("op") == "move" else "Pasted"
                return True, f"{what} {n} item{'s' if n != 1 else ''}" + (f" — {res['summary']}" if res.get("summary") else "")
            return False, res.get("summary") or res.get("error") or "Nothing was pasted"
        except Exception as e:
            log.warning("paste via files-io failed: %s", e)
    op, paths = clipboard_files()
    if not paths:
        return False, "There are no files on the clipboard"
    n = sum(1 for src in paths if place_on_desktop(src, move=(op == "move")))
    return n > 0, f"{n} item(s)"


def clipboard_files() -> "tuple[str, list[Path]]":
    """(op, paths) of files on the Wayland clipboard: ("copy"|"move", [...]).

    Understands what Files and the desktop menu put there (text/uri-list and
    x-special/gnome-copied-files, whose first line is copy or cut). Empty list
    when the clipboard holds no files.
    """
    wlp = shutil.which("wl-paste")
    if not wlp:
        return "copy", []
    try:
        types = subprocess.run([wlp, "--list-types"], capture_output=True,
                               text=True, timeout=3).stdout.split()
    except Exception:
        return "copy", []
    for mime in ("x-special/gnome-copied-files", "text/uri-list"):
        if mime not in types:
            continue
        try:
            txt = subprocess.run([wlp, "--no-newline", "--type", mime],
                                 capture_output=True, text=True,
                                 timeout=3).stdout
        except Exception:
            continue
        lines = [ln.strip() for ln in txt.replace("\r", "").split("\n")
                 if ln.strip()]
        op = "copy"
        if mime.startswith("x-special") and lines and not lines[0].startswith("file:"):
            op = "move" if lines[0] == "cut" else "copy"
            lines = lines[1:]
        paths = uris_to_paths("\n".join(lines))
        if paths:
            return op, paths
    return "copy", []


def paste_cli(args: list) -> int:
    """nyxus_desktop.py --paste : the desktop menu's Paste (Phase 10: through files-io.py when present)."""
    ok, line = paste_to_desktop()
    ipc_send("REFRESH")
    _spawn(["notify-send", "Pasted to the desktop" if ok else "Paste", line])
    return 0 if ok else 1


def uris_to_paths(uri_list: str) -> list[Path]:
    """Parse text/uri-list payload into local Paths, dropping non-file URIs."""
    out: list[Path] = []
    for line in uri_list.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        try:
            parsed = urlparse(line)
            if parsed.scheme == "file":
                out.append(Path(unquote(parsed.path)))
        except Exception:
            continue
    return out


# ---------- icon model ----------
# 12-11 (desk-icons-1211): smaller, like macOS/Windows. A medium tile is 76 x 92 (48 px picture, 2-line label);
# with the gaps below a grid cell is 82 x 100. Before: 96 x 96 tile, 56 px picture, 120 x 124 cell.
ICON_W = 76
ICON_H = 92
ICON_PAD_X = 6
ICON_PAD_Y = 8
ICON_GRID_W = ICON_W + ICON_PAD_X
ICON_GRID_H = ICON_H + ICON_PAD_Y
DESKTOP_DIR = HOME / "Desktop"
# Who takes a click on EMPTY desktop.
#   icons (default): this surface sits on the BOTTOM layer and accepts input
#     ONLY over the icons. Empty desktop falls through to the shell's LiveWall,
#     which owns the right-click menu, the swirl under the cursor and file
#     drops. This is the arrangement that survives a shell restart: LiveWall
#     re-maps on the BACKGROUND layer and can never end up above the icons.
#   full: legacy. One BACKGROUND surface over the whole output that takes every
#     click itself (right-click menu, rubber-band, drops). Only correct when
#     nothing else is mapped later on the BACKGROUND layer.
INPUT_MODE = os.environ.get("NYXUS_DESKTOP_INPUT", "icons")
ICON_STATE_FILE = CFG_DIR / "desktop-icons.json"

# ---------- VIEW state, icon sizes and the undo journal (2026-12-02) ----------
# The desktop menu's View / Sort by / Undo rows (shell ContextMenu.qml) write VIEW commands to this
# program's socket; the state lives in desktop-icons.json beside `sort`, `snap_to_grid`, `positions`:
#   icon_size    small | medium | large        (medium = the icons as they always were)
#   auto_arrange true: the icons are always laid out in order and saved places are ignored
#   hide_icons   true: the icons are not drawn (the files are untouched)
# UNDO: the last few moves, renames, new items, moves to the Trash and arrangements are kept in
# desktop-undo.json (newest last); Undo takes the newest one back. Nothing is ever deleted: undoing a
# "new item" moves it to the Trash, undoing a Trash puts the file back where it was.
UNDO_FILE = HOME / ".local" / "state" / "nyxus" / "desktop-undo.json"
UNDO_MAX = 20
ICON_SIZES = {"small": (64, 80, 36), "medium": (76, 92, 48), "large": (104, 124, 72)}   # tile width, tile height, picture size
ICON_IMG = 48


def read_state() -> dict:
    try:
        d = json.loads(ICON_STATE_FILE.read_text())
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}


def write_state(data: dict) -> None:
    try:
        tmp = ICON_STATE_FILE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(data, indent=2))
        os.replace(tmp, ICON_STATE_FILE)
    except Exception as e:
        log.warning("icon state write failed: %s", e)


def apply_icon_size(name: str) -> None:
    global ICON_W, ICON_H, ICON_GRID_W, ICON_GRID_H, ICON_IMG
    w, h, img = ICON_SIZES.get(name, ICON_SIZES["medium"])
    ICON_W, ICON_H = w, h
    ICON_IMG = img
    ICON_GRID_W = ICON_W + ICON_PAD_X
    ICON_GRID_H = ICON_H + ICON_PAD_Y


def undo_load() -> list:
    try:
        d = json.loads(UNDO_FILE.read_text())
        return d if isinstance(d, list) else []
    except Exception:
        return []


def undo_save(items: list) -> None:
    try:
        UNDO_FILE.parent.mkdir(parents=True, exist_ok=True)
        UNDO_FILE.write_text(json.dumps(items[-UNDO_MAX:], indent=1))
    except Exception as e:
        log.warning("undo journal write failed: %s", e)


def undo_push(kind: str, label: str, data: dict) -> None:
    items = undo_load()
    items.append({"kind": kind, "label": label, "data": data, "at": time.time()})
    undo_save(items)


def trash_restore(orig: Path) -> bool:
    """Put a file the desktop moved to the Trash back where it was (the newest trashinfo for that path)."""
    base = Path(os.environ.get("XDG_DATA_HOME", str(HOME / ".local" / "share"))) / "Trash"
    best = None
    try:
        for info in (base / "info").glob("*.trashinfo"):
            try:
                txt = info.read_text(errors="replace")
            except Exception:
                continue
            path = date = None
            for line in txt.splitlines():
                if line.startswith("Path="):
                    path = unquote(line[5:].strip())
                elif line.startswith("DeletionDate="):
                    date = line[13:].strip()
            if path == str(orig) and (best is None or (date or "") > best[1]):
                best = (info, date or "")
    except Exception as e:
        log.warning("trash scan failed: %s", e)
        return False
    if best is None:
        return False
    info = best[0]
    src = base / "files" / info.name[:-len(".trashinfo")]
    if not src.exists() or orig.exists():
        return False
    try:
        orig.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(src), str(orig))
        info.unlink()
        return True
    except Exception as e:
        log.warning("trash restore failed: %s", e)
        return False


def sort_entries(paths: "list[Path]", mode: str = "name") -> "list[Path]":
    """Order for the auto-laid-out icons. The desktop menu's Sort icons writes
    `sort` (name | kind | mtime | size) into desktop-icons.json; this reads it,
    which nothing did before (the choice only cleared the saved positions).
    Folders always come first, as on a regular desktop."""
    def name_key(p: Path):
        return p.name.lower()

    def stat_of(p: Path):
        try:
            return p.stat()
        except OSError:
            return None

    if mode == "kind":
        key = lambda p: (not p.is_dir(), p.suffix.lower(), name_key(p))
    elif mode == "mtime":                       # newest first
        key = lambda p: (not p.is_dir(),
                         -(stat_of(p).st_mtime if stat_of(p) else 0), name_key(p))
    elif mode == "size":                        # biggest first
        key = lambda p: (not p.is_dir(),
                         -(stat_of(p).st_size if stat_of(p) else 0), name_key(p))
    else:
        key = lambda p: (not p.is_dir(), name_key(p))
    return sorted(paths, key=key)


_ICON_THEME = None


_ADW_SYM: Optional[dict] = None


def line_glyph(entry: "DesktopEntry") -> Optional[str]:
    """12-09: the path of a one-colour line glyph for this item, from Adwaita's symbolic set.
    T-0171: drawn only while "White app icons" is on (white_icons_on); otherwise the item wears its own
    colour icon. And the glyph is never a guess from the item's NAME: a launcher called "Steam" was a gamepad.

    The session icon theme (NYXUS-Rose) ships its "-symbolic" names as full-colour tiles with a
    blue-violet-pink rim, which GTK flattens into a blob; Adwaita's are true line glyphs that take
    the CSS colour. None = no sensible glyph (the item keeps its colour icon)."""
    global _ADW_SYM
    if _ADW_SYM is None:
        _ADW_SYM = {}
        root = Path("/usr/share/icons/Adwaita/symbolic")
        try:
            for f in root.glob("*/*-symbolic.svg"):
                _ADW_SYM.setdefault(f.name[:-len("-symbolic.svg")], str(f))
        except Exception:
            pass
    def pick(*names):
        for n in names:
            if n and n in _ADW_SYM:
                return _ADW_SYM[n]
        return None
    if entry.is_dir:
        return pick("folder")
    if entry.is_launcher:
        return pick(entry.icon_name, "application-x-executable")
    m = entry.mime or ""
    major = m.split("/")[0] if "/" in m else ""
    return pick(entry.icon_name,
                {"image": "image-x-generic", "video": "video-x-generic", "audio": "audio-x-generic",
                 "font": "font-x-generic"}.get(major),
                "x-office-document" if m in ("application/pdf", "application/msword") else None,
                "package-x-generic" if any(k in m for k in ("zip", "tar", "compressed", "archive")) else None,
                "text-x-generic")


def icon_candidates(entry: "DesktopEntry") -> "list[str]":
    """T-0171: the theme names an item may be drawn with, its own first, then what KIND of thing it is.

    A launcher: the icon its file names, then "a program". A folder: the folder. A file: the names its kind
    carries, narrow to wide (application-zip, then package-x-generic), then the plain sheet. Never a path (a
    path is not a theme name), never a one-colour "-symbolic" twin, and never a guess from the item's name."""
    names = list(getattr(entry, "icon_names", None) or [entry.icon_name])
    if entry.is_dir:
        names.append("folder")
    elif entry.is_launcher:
        names.append("application-x-executable")
    names.append("text-x-generic")
    out: "list[str]" = []
    for n in names:
        n = str(n or "")
        if n and "/" not in n and not n.endswith("-symbolic") and n not in out:
            out.append(n)
    return out


def pick_icon_name(entry: "DesktopEntry", has) -> str:
    """The first of icon_candidates() that `has(name)` says the theme draws; the plain sheet when none."""
    for n in icon_candidates(entry):
        try:
            if has(n):
                return n
        except Exception:
            continue
    return "text-x-generic"


def safe_icon_name(entry: "DesktopEntry") -> str:
    """A theme icon name that exists, or a generic one that does.

    Only names that the theme really has reach GtkImage, so a missing or odd
    name never sends the theme code down its fallback-chopping path.
    """
    global _ICON_THEME
    try:
        if _ICON_THEME is None:
            _ICON_THEME = Gtk.IconTheme.get_for_display(
                Gdk.Display.get_default())
        return pick_icon_name(entry, _ICON_THEME.has_icon)
    except Exception as e:                      # theme not ready: be generic
        log.debug("icon theme check failed: %s", e)
    return "text-x-generic"


# --- icon-theme guard (crash 2026-12-04 00:02, SIGSEGV) ---------------------
# GTK's real_choose_icon() falls back to "image-missing" for any icon it can't
# find -- and if the *current theme itself* has no "image-missing" (e.g. the
# cursor-only NYXUS-Aurora/Magma themes, or a half-written theme dir during a
# look/theme change) that fallback calls itself with the same arguments
# forever: ~52 000 nested frames, stack overflow, SIGSEGV.  So never let the
# display's icon theme be one that lacks image-missing.
_ICON_FALLBACKS = ("NYXUS-Dark", "Adwaita", "Papirus-Dark", "breeze")
_ICON_GUARD_BUSY = False


def theme_has_fallback_icon(settings, theme_name: str) -> bool:
    """True if `theme_name` can resolve "image-missing" (so GTK can't loop)."""
    try:
        probe = Gtk.IconTheme.new()
        probe.set_theme_name(theme_name)
        return bool(probe.has_icon("image-missing"))
    except Exception as e:
        log.warning("icon theme probe for %r failed: %s", theme_name, e)
        return False


def guard_icon_theme(settings) -> bool:
    """Make sure GTK's current icon theme has image-missing; else switch to a
    sane one.  Returns True if it had to switch."""
    global _ICON_GUARD_BUSY
    if _ICON_GUARD_BUSY:
        return False
    cur = settings.get_property("gtk-icon-theme-name") or ""
    if cur and theme_has_fallback_icon(settings, cur):
        return False
    _ICON_GUARD_BUSY = True
    try:
        for cand in _ICON_FALLBACKS:
            if cand != cur and theme_has_fallback_icon(settings, cand):
                log.warning("icon theme %r has no image-missing (GTK would "
                            "recurse to a crash); using %r", cur, cand)
                settings.set_property("gtk-icon-theme-name", cand)
                return True
        log.error("no icon theme with image-missing found (current %r)", cur)
    finally:
        _ICON_GUARD_BUSY = False
    return False


def install_icon_theme_guard(display) -> None:
    settings = Gtk.Settings.get_for_display(display)
    guard_icon_theme(settings)
    settings.connect("notify::gtk-icon-theme-name",
                     lambda s, _p: guard_icon_theme(s))


class DesktopEntry:
    """One thing on the desktop: file, folder, .desktop launcher, or symlink.

    Resolves: display name, icon name (XDG icon-theme lookup), launch command.
    """

    __slots__ = ("path", "name", "is_dir", "is_launcher",
                 "app_info", "icon_name", "icon_names", "icon_file", "mime")

    def __init__(self, path: Path) -> None:
        self.path = path
        self.is_launcher = path.suffix == ".desktop" and path.is_file()
        self.is_dir = path.is_dir()
        self.name = path.name
        self.app_info: Optional[Gio.DesktopAppInfo] = None
        self.icon_name = "text-x-generic"
        # T-0171: every name the item's kind carries, narrow to wide (a file's content type gives several);
        # None = only icon_name. See icon_candidates().
        self.icon_names: "Optional[list]" = None
        # An icon that is a picture FILE (a launcher's Icon=/path/x.png). It
        # must never be handed to the icon THEME as a "name": the theme lookup
        # treats the path as a name to chop and fall back on, and that code
        # path is where the 2026-11-24 libgtk-4 stack overflow lived.
        self.icon_file: Optional[str] = None
        self.mime: Optional[str] = None
        self._resolve()

    def _resolve(self) -> None:
        if self.is_launcher:
            self._parse_desktop_file()
            return
        if self.is_dir:
            self.icon_name = "folder"
            return
        # regular file: query MIME + icon via Gio
        try:
            gfile = Gio.File.new_for_path(str(self.path))
            info = gfile.query_info(
                "standard::display-name,standard::icon,standard::content-type",
                Gio.FileQueryInfoFlags.NONE,
                None,
            )
            disp = info.get_display_name()
            if disp:
                self.name = disp
            self.mime = info.get_content_type()
            gicon = info.get_icon()
            if isinstance(gicon, Gio.ThemedIcon):
                names = gicon.get_names()
                if names:
                    self.icon_name = names[0]
                    self.icon_names = list(names)
        except Exception as e:
            log.debug("MIME query failed for %s: %s", self.path, e)

    def _parse_desktop_file(self) -> None:
        # Use Gio.DesktopAppInfo -- handles Type/Terminal/TryExec/Exec field
        # codes correctly and never shell-evals the Exec line. It returns NULL
        # for files it refuses (steam.desktop here), and then the icon used to
        # be a text file named "steam.desktop"; a plain KeyFile read of Name=
        # and Icon= is the fallback so a launcher always looks like itself.
        try:
            self.app_info = Gio.DesktopAppInfo.new_from_filename(
                str(self.path))
        except Exception as e:
            log.warning("DesktopAppInfo build failed for %s: %s",
                        self.path, e)
            self.app_info = None
        icon_str = ""
        if self.app_info is not None:
            n = self.app_info.get_display_name() or self.app_info.get_name()
            if n:
                self.name = n
            icon = self.app_info.get_icon()
            if isinstance(icon, Gio.ThemedIcon):
                names = icon.get_names()
                if names:
                    icon_str = names[0]
            elif icon is not None:
                try:
                    icon_str = icon.to_string() or ""
                except Exception:
                    icon_str = ""
        else:
            try:
                kf = GLib.KeyFile()
                kf.load_from_file(str(self.path), GLib.KeyFileFlags.NONE)
                try:
                    n = kf.get_locale_string("Desktop Entry", "Name", None)
                    if n:
                        self.name = n
                except Exception:
                    pass
                try:
                    icon_str = kf.get_string("Desktop Entry", "Icon") or ""
                except Exception:
                    icon_str = ""
            except Exception as e:
                log.debug("KeyFile read failed for %s: %s", self.path, e)
        self._set_icon(icon_str)
        if self.icon_file is None and self.icon_name == "text-x-generic":
            # a launcher whose Icon= is missing or was a path to a deleted file:
            # a program icon, not a text document
            self.icon_name = "application-x-executable"

    def _set_icon(self, icon_str: str) -> None:
        """Split an Icon= value into FILE (kept apart) or theme NAME."""
        icon_str = (icon_str or "").strip()
        if not icon_str:
            return
        if icon_str.startswith("file://"):
            icon_str = unquote(icon_str[7:])
        if icon_str.startswith("/") or icon_str.startswith("~"):
            fp = os.path.expanduser(icon_str)
            if os.path.isfile(fp):
                self.icon_file = fp
            # a path is never a theme name, found or not
            return
        self.icon_name = icon_str

    def _trust(self) -> None:
        # GLib refuses Gio.DesktopAppInfo.launch() for ~/Desktop/*.desktop
        # that are not marked trusted (no dialog on a layer-shell surface,
        # so the click is a silent no-op — WIP-660). chmod +x is necessary
        # and not sufficient; gio metadata is the other half.
        try:
            mode = self.path.stat().st_mode
            if not (mode & 0o111):
                self.path.chmod(mode | 0o111)
        except OSError as e:
            log.debug("chmod +x %s: %s", self.path, e)
        try:
            subprocess.run(
                ["gio", "set", str(self.path), "metadata::trusted", "true"],
                check=False, timeout=2,
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        except Exception as e:
            log.debug("gio trusted %s: %s", self.path, e)

    def _exec_argv(self) -> Optional[list[str]]:
        cmdline = None
        if self.app_info is not None:
            try:
                cmdline = self.app_info.get_commandline()
            except Exception:
                cmdline = None
        if not cmdline:
            # an entry GLib will not start: its Exec= read as a key file, escapes and all
            kf = GLib.KeyFile()
            try:
                kf.load_from_file(str(self.path), GLib.KeyFileFlags.NONE)
            except GLib.Error:               # not even that: the first Exec= line, as it is written
                try:
                    lines = self.path.read_text(encoding="utf-8", errors="replace").splitlines()
                except OSError:
                    return None
                cmdline = next((ln[5:] for ln in lines if ln.startswith("Exec=")), None)
            else:
                for read in (kf.get_string, kf.get_value):       # get_value: with an escape that is none
                    try:
                        cmdline = read("Desktop Entry", "Exec")
                        break
                    except GLib.Error:
                        pass
        cmdline = (cmdline or "").strip()
        if not cmdline:
            return None
        # pygobject returns (ok, argv) — a 2-tuple. list() of that tuple is
        # [True, ['pkexec', ...]] and Popen TypeErrors, which is a silent
        # no-op for Install Nyxus Suxyn (WIP-660). Unpack, then shlex.
        argv = None
        try:
            parsed = GLib.shell_parse_argv(cmdline)
            if (isinstance(parsed, tuple) and len(parsed) >= 2
                    and parsed[0] and parsed[1]
                    and isinstance(parsed[1][0], str)):
                argv = [str(x) for x in parsed[1]]
            elif (isinstance(parsed, list) and parsed
                  and isinstance(parsed[0], str)):
                argv = [str(x) for x in parsed]
        except Exception as e:
            log.warning("Exec parse failed for %s (%r): %s",
                        self.path, cmdline, e)
        if not argv:
            try:
                argv = shlex.split(cmdline)
            except ValueError as e:
                log.warning("Exec shlex failed for %s (%r): %s",
                            self.path, cmdline, e)
        # The field codes last, when the words are apart: %% is a percent sign, the others stand for files nobody
        # gave (T-0141, PRP-0336: "100%%free" lost its "%f" and opened another name).
        import re
        out = []
        for arg in argv or []:
            bare = re.sub(r"%([%fFuUdDnNickvm])", lambda m: "%" if m[1] == "%" else "", arg)
            if bare or not arg:
                out.append(bare)
        return out or None

    def _spawn_exec(self) -> bool:
        argv = self._exec_argv()
        if not argv:
            return False
        log.info("spawning Exec %s", argv)
        _spawn(argv, start_new_session=True, env=_child_env())
        return True

    def launch(self) -> bool:
        try:
            if self.is_launcher:
                self._trust()
                # USB 08-26: Gio.DesktopAppInfo.launch returned True five
                # times for Install Nyxus (`launched via Gio`) and
                # journalctl -b had zero pkexec / nyxus-install-live /
                # calamares lines. True-from-Gio is not a running installer.
                # Spawn the Exec line. Do not return on Gio success.
                if self._spawn_exec():
                    return True
                log.error("launch produced no process for %s", self.path)
                return False
            _spawn(["xdg-open", str(self.path)],
                   start_new_session=True)
            return True
        except Exception as e:
            log.error("launch failed for %s: %s", self.path, e)
            return False


# ---------- "black from the glass" switch (12-11) ----------
# settings key `theme_bleed` in ~/.config/nyxus/settings.json, default true. false = the icons look exactly as before
# (the old stylesheet, byte for byte). Read at start and again whenever settings.json changes.
def _setting_on(key: str, default: bool = True) -> bool:
    """A yes/no settings key, falling back to `default` when missing or unreadable."""
    try:
        d = json.loads((CFG_DIR / "settings.json").read_text())
        if not isinstance(d, dict) or key not in d:
            return default
        v = d[key]
        if v is None:
            return default
        if isinstance(v, bool):
            return v
        s = str(v).lower()
        if s in ("false", "0", "off", "no"):
            return False
        if s in ("true", "1", "on", "yes"):
            return True
        return default
    except Exception:
        return default


def glass_rich_on() -> bool:
    return _setting_on("glass_rich", False)


def glass_tone_on() -> bool:
    return _setting_on("glass_tone")


def white_icons_on() -> bool:
    """T-0171: "White app icons" (Appearance; settings key `icons_white`, off unless the owner turns it on, and
    only in the black-from-the-glass look, as in the shell: Theme.whiteIcons). On = the one-colour line glyphs
    the desktop drew before; off = every item wears its own colour icon."""
    try:
        d = json.loads((CFG_DIR / "settings.json").read_text())
        v = d.get("icons_white", False) if isinstance(d, dict) else False
        return (v is True or str(v).lower() in ("true", "1", "on", "yes")) and theme_bleed_on()
    except Exception:
        return False


def theme_bleed_on() -> bool:
    try:
        d = json.loads((CFG_DIR / "settings.json").read_text())
        v = d.get("theme_bleed", True) if isinstance(d, dict) else True
        return not (v is False or str(v).lower() in ("false", "0", "off", "no"))
    except Exception:
        return True


BLEED = theme_bleed_on()
RICH = glass_rich_on()
TONE = glass_tone_on()
WHITE = white_icons_on()

# ---------- the usable area (12-11): never behind the bar, never under the widget column ----------
GRID_X0 = 16          # left margin of the first column
GRID_Y0 = 24          # top margin of the first row
GRID_PAD_R = 12       # clear gap kept to the widget column / the right edge
GRID_PAD_B = 16       # clear gap kept above the bar (the brief asks for >= 12 px)


def hypr_json(*args) -> object:
    """`hyprctl -j <args>` as parsed JSON, or None (not Hyprland, no hyprctl, error). Logged, never raised."""
    try:
        out = subprocess.run(["hyprctl", "-j", *args], capture_output=True, text=True, timeout=2)
        if out.returncode != 0:
            log.debug("hyprctl %s: rc=%s %s", args, out.returncode, out.stderr.strip())
            return None
        return json.loads(out.stdout or "null")
    except Exception as e:
        log.debug("hyprctl %s: %s", args, e)
        return None


def usable_area(connector: str, surf_w: int, surf_h: int, mon_w: int, mon_h: int) -> dict:
    """Where icons may go, in this surface's own coordinates.

    The desktop surface is anchored to all four edges, so the compositor already shrinks it by every exclusive zone
    (the bar's 84 px): its real size IS the area the bar leaves. The bar's glass is drawn taller than its exclusive
    zone, so Hyprland's own list of layers is read as well: the bar's real top edge and the widget column's real left
    edge are taken from it. Nothing is hard-coded here; with no hyprctl the surface size alone is used.
    """
    w = surf_w if surf_w > 0 else mon_w
    h = surf_h if surf_h > 0 else mon_h
    src = "surface" if surf_w > 0 and surf_h > 0 else "monitor"
    off_x = off_y = 0
    bar_top = None
    col_left = None
    layers = hypr_json("layers")
    if isinstance(layers, dict):
        levels = (layers.get(connector) or {}).get("levels") or {}
        for lvl in levels.values():
            for l in lvl or []:
                ns = l.get("namespace", "")
                if ns == "nyxus-desktop":
                    off_x, off_y = int(l.get("x", 0)), int(l.get("y", 0))
                elif ns == "nyxus-bar":
                    bar_top = int(l.get("y", 0)) if bar_top is None else min(bar_top, int(l.get("y", 0)))
                elif ns == "nyxus-widget-column":
                    col_left = int(l.get("x", 0))
    if src == "monitor":
        mons = hypr_json("monitors")
        if isinstance(mons, list):
            for m in mons:
                if m.get("name") == connector:
                    rs = m.get("reserved") or [0, 0, 0, 0]       # left, top, right, bottom as Hyprland reports them
                    try:
                        h = h - int(rs[3]) - int(rs[1])
                        w = w - int(rs[0]) - int(rs[2])
                        src = "monitor-reserved"
                    except Exception:
                        pass
    x1 = w - GRID_PAD_R
    y1 = h - GRID_PAD_B
    if bar_top is not None:
        y1 = min(y1, bar_top - off_y - GRID_PAD_B)
    if col_left is not None and col_left - off_x > GRID_X0 + ICON_W:
        x1 = min(x1, col_left - off_x - GRID_PAD_R)
    cols = max(1, (x1 - GRID_X0 + ICON_PAD_X) // ICON_GRID_W)
    rows = max(1, (y1 - GRID_Y0 + ICON_PAD_Y) // ICON_GRID_H)
    return {"x0": GRID_X0, "y0": GRID_Y0, "x1": x1, "y1": y1, "cols": int(cols), "rows": int(rows),
            "src": src, "bar_top": bar_top, "col_left": col_left, "w": w, "h": h}


class IconWidget(Gtk.Box):
    """A single desktop icon: image + label, selectable, draggable, renameable."""

    def __init__(
        self,
        entry: DesktopEntry,
        on_open,        # callable(entry)
        on_select,      # callable(IconWidget, additive)
        on_context,     # callable(entry)
        on_drag_begin,  # callable() -> list[IconWidget] to include in drag
        on_drag_end,    # callable(IconWidget)
        on_rename,      # callable(IconWidget, new_name)
        on_drag_started=None,  # callable(IconWidget): the drag really began (the surface remembers the grab point)
    ) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.entry = entry
        self._on_open = on_open
        self._on_select = on_select
        self._on_context = on_context
        self._on_drag_begin = on_drag_begin
        self._on_drag_end = on_drag_end
        self._on_rename = on_rename
        self._on_drag_started = on_drag_started or (lambda _i: None)
        self._selected = False
        self._renaming = False
        self._last_primary = 0.0
        self._pending_collapse = False     # pressed an icon that is part of a multi-selection: collapse only if no drag follows
        self._drag_active = False
        self._press_xy = (0.0, 0.0)        # where inside the tile the press landed (the drag carries the tile by that point)
        self.sel_count = lambda: 1         # set by the surface: how many icons are selected right now

        self.set_size_request(ICON_W, ICON_H)
        self.add_css_class("nyxus-desktop-icon")
        self.set_halign(Gtk.Align.CENTER)
        self.set_valign(Gtk.Align.START)
        self.set_focusable(True)

        # icon image — thumbnail if available, else themed icon
        self.image = Gtk.Image()
        self.image.set_pixel_size(ICON_IMG)
        self.image.set_halign(Gtk.Align.CENTER)
        thumb = None
        if entry.icon_file:
            thumb = Path(entry.icon_file)
        else:
            thumb = thumbnail_for(entry.path, entry.mime)
        # 12-09: a themed glyph sits on a glass plate (CSS .is-glyph) at a smaller size, so the plate
        # fills the same ICON_IMG box; a real thumbnail keeps the whole box and its own colour (.is-thumb)
        def _glyph():
            # T-0171 (the owner, Dec 23: a real thing shows its real icon in its own colour, the same everywhere):
            # the item's OWN icon from the icon theme, in colour, the size a launcher's own picture file has
            # always had here (the whole ICON_IMG box in the black-glass looks; on the older bordered plate a
            # step inside it). Only with "White app icons" on is it the one-colour line glyph of before.
            self.image.set_size_request(ICON_IMG, ICON_IMG)
            self.image.add_css_class("is-glyph")
            path = line_glyph(entry) if WHITE else None
            if path:
                self.image.set_from_gicon(Gio.FileIcon.new(Gio.File.new_for_path(path)))
                self.image.set_pixel_size(max(16, round(ICON_IMG * 0.40)))
                self.image.add_css_class("is-sym")
            else:
                self.image.set_from_icon_name(safe_icon_name(entry))
                self.image.set_pixel_size(ICON_IMG if BLEED else max(20, round(ICON_IMG * 0.72)))
                self.image.add_css_class("is-own")
        if thumb is not None:
            try:
                self.image.set_from_file(str(thumb))
                self.image.add_css_class("is-thumb")
            except Exception:
                _glyph()
        else:
            _glyph()
        self.dot = None
        if BLEED:
            # black-from-the-glass look: the picture sits in an overlay so a selected icon can show its one white point
            ov = Gtk.Overlay()
            ov.set_halign(Gtk.Align.CENTER)
            ov.set_child(self.image)
            self.dot = Gtk.Box()
            self.dot.add_css_class("nyxus-desktop-dot")
            self.dot.set_size_request(5, 5)
            self.dot.set_halign(Gtk.Align.END)
            self.dot.set_valign(Gtk.Align.START)
            self.dot.set_margin_top(3)
            self.dot.set_margin_end(3)
            self.dot.set_can_target(False)
            ov.add_overlay(self.dot)
            self.append(ov)
        else:
            self.append(self.image)

        # label (swapped with Entry on rename)
        self.label_box = Gtk.Box()
        self.label_box.set_halign(Gtk.Align.CENTER)
        self.label = Gtk.Label(label=entry.name)
        self.label.set_max_width_chars(10)
        self.label.set_wrap(True)
        self.label.set_wrap_mode(2)
        self.label.set_lines(2)
        self.label.set_ellipsize(3)
        self.label.set_justify(Gtk.Justification.CENTER)
        self.label.set_halign(Gtk.Align.CENTER)
        self.label.add_css_class("nyxus-desktop-icon-label")
        self.label_box.append(self.label)
        self.append(self.label_box)

        # click gesture
        click = Gtk.GestureClick()
        click.set_button(0)
        click.connect("pressed", self._on_press)
        click.connect("released", self._on_release)
        self.add_controller(click)

        # drag source — produces text/uri-list for external drops
        # (file managers, mail composers, etc.)
        drag = Gtk.DragSource()
        drag.set_actions(Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drag.connect("prepare", self._on_drag_prepare)
        drag.connect("drag-begin", self._on_drag_begin_evt)
        drag.connect("drag-end", self._on_drag_end_evt)
        self.add_controller(drag)

    # -- click --
    def _on_press(self, gesture: Gtk.GestureClick, n: int,
                  x: float, y: float) -> None:
        if self._renaming:
            return
        button = gesture.get_current_button()
        # 12-11 ROOT CAUSE of "I cannot move the icons": this handler used to CLAIM every press. A claimed press
        # sequence denies the other gestures on the widget, and the DragSource below is one of them, so a drag could
        # never start (the press was always eaten by this click gesture). Only the right button is claimed now; a left
        # press is left unclaimed so the DragSource can take the sequence once the pointer has moved.
        if button != Gdk.BUTTON_PRIMARY:
            gesture.set_state(Gtk.EventSequenceState.CLAIMED)
        event = gesture.get_last_event(None)
        modifiers = event.get_modifier_state() if event else 0
        additive = bool(modifiers & (Gdk.ModifierType.CONTROL_MASK
                                     | Gdk.ModifierType.SHIFT_MASK))
        self.grab_focus()
        if button == Gdk.BUTTON_SECONDARY:
            if not self._selected:
                self._on_select(self, False)
            self._on_context(self.entry)
            return
        if button == Gdk.BUTTON_PRIMARY:
            self._press_xy = (x, y)
            # pressing one icon of a multi-selection must NOT drop the others yet: they are about to be dragged
            # together. If no drag follows, the release collapses the selection to this icon (like Windows).
            if (self._selected and not additive and self.sel_count() > 1
                    and (time.monotonic() - self._last_primary) > self.DOUBLE_CLICK_S and n < 2):
                self._pending_collapse = True
                self._last_primary = time.monotonic()
                return
            self._pending_collapse = False
            self.primary_click(additive, n)

    def _on_release(self, gesture: Gtk.GestureClick, n: int, x: float, y: float) -> None:
        if self._pending_collapse:
            self._pending_collapse = False
            if not self._drag_active and not self._renaming:
                self._on_select(self, False)

    DOUBLE_CLICK_S = 0.45

    def primary_click(self, additive: bool, n_press: int = 1,
                      now: Optional[float] = None) -> str:
        """One left press on this icon. Returns what it did, for the tests.

        Select on the first click, open on the second (a normal desktop).
        Hyprland + GTK4 can report n_press=1 for both halves of a double-click
        (the DragSource eats the second), so the second click is ALSO
        recognised by time: same icon, within DOUBLE_CLICK_S. Ctrl/Shift only
        toggles the selection and never opens.
        """
        now = time.monotonic() if now is None else now
        if additive:
            self._last_primary = 0.0
            self._on_select(self, True)
            return "toggle"
        second = (n_press >= 2
                  or (now - self._last_primary) <= self.DOUBLE_CLICK_S)
        if second:
            self._last_primary = 0.0
            self._on_open(self.entry)
            return "open"
        self._last_primary = now
        self._on_select(self, False)
        return "select"

    # -- drag source --
    def _on_drag_prepare(self, src: Gtk.DragSource, x: float, y: float):
        # If this icon isn't selected, select it exclusively first.
        if not self._selected:
            self._on_select(self, False)
        self._pending_collapse = False
        self._press_xy = (x, y)
        # Build URI list for all currently selected icons.
        try:
            members = self._on_drag_begin() or [self]
        except Exception:
            members = [self]
        uris = "\r\n".join(
            "file://" + str(m.entry.path.resolve()) for m in members
        ) + "\r\n"
        return Gdk.ContentProvider.new_for_bytes(
            "text/uri-list", GLib.Bytes.new(uris.encode("utf-8")))

    def _on_drag_begin_evt(self, src: Gtk.DragSource,
                           drag: Gdk.Drag) -> None:
        # Visual: the whole tile rides under the pointer, held by the point where it was grabbed (best-effort)
        self._drag_active = True
        try:
            paintable = Gtk.WidgetPaintable.new(self)
            src.set_icon(paintable, int(self._press_xy[0]), int(self._press_xy[1]))
        except Exception:
            pass
        self.add_css_class("dragging")
        self._on_drag_started(self)

    def _on_drag_end_evt(self, src: Gtk.DragSource,
                        drag: Gdk.Drag, deleted: bool) -> None:
        self.remove_css_class("dragging")
        self._drag_active = False
        self._on_drag_end(self)

    # -- selection state --
    def set_selected(self, val: bool) -> None:
        if val == self._selected:
            return
        self._selected = val
        if val:
            self.add_css_class("selected")
        else:
            self.remove_css_class("selected")

    @property
    def is_selected(self) -> bool:
        return self._selected

    # -- inline rename --
    def begin_rename(self) -> None:
        if self._renaming:
            return
        self._renaming = True
        self.label_box.remove(self.label)
        self._entry = Gtk.Entry()
        self._entry.set_text(self.entry.name)
        self._entry.set_max_width_chars(10)
        self._entry.set_halign(Gtk.Align.CENTER)
        self._entry.add_css_class("nyxus-desktop-icon-rename")
        self._entry.connect("activate", self._commit_rename)
        key = Gtk.EventControllerKey()
        key.connect("key-pressed", self._on_rename_key)
        self._entry.add_controller(key)
        # commit on focus loss too
        focus = Gtk.EventControllerFocus()
        focus.connect("leave", lambda *_: self._commit_rename(self._entry))
        self._entry.add_controller(focus)
        self.label_box.append(self._entry)
        self._entry.grab_focus()
        # select stem (no extension) for fast typing
        name = self.entry.name
        dot = name.rfind(".")
        if 0 < dot < len(name) - 1 and not self.entry.is_dir:
            self._entry.select_region(0, dot)
        else:
            self._entry.select_region(0, -1)

    def _on_rename_key(self, ctrl, keyval, keycode, state) -> bool:
        if keyval == Gdk.KEY_Escape:
            self._cancel_rename()
            return True
        return False

    def _cancel_rename(self) -> None:
        if not self._renaming:
            return
        self._renaming = False
        try:
            self.label_box.remove(self._entry)
        except Exception:
            pass
        self.label_box.append(self.label)

    def _commit_rename(self, entry: Gtk.Entry) -> None:
        if not self._renaming:
            return
        new = entry.get_text().strip()
        self._cancel_rename()
        if not new or new == self.entry.name:
            return
        self._on_rename(self, new)


# ---------- desktop window per monitor ----------
class DesktopSurface(Gtk.ApplicationWindow):
    """One layer-shell window per monitor."""

    def __init__(
        self,
        app: Gtk.Application,
        monitor: Gdk.Monitor,
        cfg: dict,
    ) -> None:
        super().__init__(application=app)
        self.monitor = monitor
        self.cfg = cfg
        # WIP-783 — before any content exists, so there is never a frame of
        # the app-window glass on the desktop. See transparent_css_class().
        _tcls = transparent_css_class(cfg)
        if _tcls:
            self.add_css_class(_tcls)
        self.icons: list[IconWidget] = []
        self._build_layer()
        self._build_content()
        self._build_input()
        # icons (filesystem watch is owned by DesktopApp, not per-window)
        DESKTOP_DIR.mkdir(parents=True, exist_ok=True)
        self._populate_icons()
        self.connect("map", lambda *_: self._queue_region())
        # the surface only gets its real size (the monitor minus the bar) after it maps: lay out again if it differs
        self.connect("map", lambda *_: [GLib.timeout_add(t, self.relayout_if_changed) for t in (250, 900, 2500)])
        # ensure we tear down cleanly on close (hot-unplug etc.)
        self.connect("close-request", self._on_close)

    def _on_close(self, *_: object) -> bool:
        for ico in self.icons:
            try:
                self.icon_layer.remove(ico)
            except Exception:
                pass
        self.icons.clear()
        return False

    # -- layer-shell config --
    def _build_layer(self) -> None:
        LayerShell.init_for_window(self)
        # BACKGROUND, not BOTTOM. Widgets are BOTTOM. On the same layer this
        # fullscreen window is mapped last and takes the click, so the note,
        # the calendar and a right-click never reach the widget. Background
        # sits under those cards. Empty desktop still hits this window, so
        # the right-click menu and the icons keep working. Wallpaper stays
        # under it because this process starts after the wallpaper.
        self._input_mode = INPUT_MODE
        LayerShell.set_layer(
            self, LayerShell.Layer.BOTTOM if self._input_mode == "icons"
            else LayerShell.Layer.BACKGROUND)
        LayerShell.set_monitor(self, self.monitor)
        for edge in (
            LayerShell.Edge.TOP,
            LayerShell.Edge.LEFT,
            LayerShell.Edge.RIGHT,
            LayerShell.Edge.BOTTOM,
        ):
            LayerShell.set_anchor(self, edge, True)
        # 0, not -1. A negative exclusive zone on a fullscreen surface
        # reserves the whole output and pushes every other layer aside.
        LayerShell.set_exclusive_zone(self, 0)
        LayerShell.set_namespace(self, "nyxus-desktop")
        # ⚠ NONE AT REST. This line used to be an unconditional ON_DEMAND with
        # a comment claiming it worked "without ever stealing focus from real
        # app windows". That was a stated fact beside a check, and it was
        # false. MEASURED on the live machine (2026-09-01), one variable
        # changed, same session, same test:
        #
        #   ON_DEMAND   open a terminal, no pointer motion   -> focused
        #               move the pointer over this layer,
        #               then open a terminal                 -> NO FOCUS
        #               every subsequent open                -> NO FOCUS
        #   NONE        all three                            -> focused
        #
        # Once a layer surface holds keyboard focus, Hyprland does not hand it
        # to a newly mapped window, and clicking the window is the only way
        # back. This surface is the WHOLE OUTPUT at the BOTTOM layer, so it
        # sits under the pointer essentially all the time — which is why the
        # owner reported it as a terminal bug: "usually when i open a terminal
        # i can start typing this dosent do that it make me clickon it first".
        # It was never the terminal. It was the desktop holding the keyboard.
        #
        # The keyboard is still needed for icon nav, F2 rename and Delete, so
        # the mode is RAISED while an icon is selected and DROPPED the moment
        # the selection empties — the same conditional shape the QML surfaces
        # already use (Widgets.qml `wantsKeys ? OnDemand : None`,
        # SidePanel.qml on `expanded`, ContextMenu.qml on `Menu.open`). This
        # layer was the only always-on grabber in the build.
        self._kb_on = False
        self._take_source = 0
        LayerShell.set_keyboard_mode(self, LayerShell.KeyboardMode.NONE)

    # -- input region: icons only (INPUT_MODE == "icons") --
    def update_input_region(self, full: bool = False) -> None:
        """Make this surface take input only where an icon is.

        `full` (used while an icon is being dragged, so the drop lands here and
        not on the surface under the pointer) restores the whole surface. Safe
        to call at any time; before the surface exists it is a no-op and the
        `map` handler calls it again.
        """
        if getattr(self, "_input_mode", "full") != "icons":
            return
        surface = self.get_surface()
        if surface is None:
            return
        try:
            if full:
                surface.set_input_region(None)
                self.queue_draw()
                self._region_rects = None
                return
            import cairo
            region = cairo.Region()
            rects = []
            for ico in self.icons:
                x, y = getattr(ico, "_pos", (0, 0))
                r = (max(0, int(x) - 4), max(0, int(y) - 4),
                     ICON_W + 8, ICON_H + 8)
                rects.append(r)
                region.union(cairo.RectangleInt(*r))
            surface.set_input_region(region)
            # The compositor hears of it with the next frame, and a desktop at rest draws none: a new icon let clicks
            # through to the wallpaper until something else changed (T-0160).
            self.queue_draw()
            self._region_rects = rects
        except Exception as e:             # never let this take the desktop down
            log.warning("input region failed: %s", e)

    def _queue_region(self) -> None:
        if getattr(self, "_region_queued", False):
            return
        self._region_queued = True

        def run() -> bool:
            self._region_queued = False
            self.update_input_region()
            return False
        GLib.idle_add(run)

    def _set_keyboard(self, want: bool) -> None:
        """Raise/drop keyboard interactivity. Idempotent, and cheap enough to
        call from every selection change."""
        if want == self._kb_on:
            return
        self._kb_on = want
        try:
            LayerShell.set_keyboard_mode(
                self,
                LayerShell.KeyboardMode.ON_DEMAND if want
                else LayerShell.KeyboardMode.NONE,
            )
        except Exception as e:      # never let chrome take the desktop down
            log.warning("keyboard mode %s failed: %s", want, e)
        self._cancel_take()
        if want:
            self._take_source = GLib.timeout_add(40, self._take_keyboard)

    # Hyprland gives an ON_DEMAND layer the keyboard at a click or when the pointer moves over it. The click that selects an
    # icon comes BEFORE the mode is raised, so with the mouse held still Space, F2 and the arrows went to the window that
    # had the keyboard before (measured in a sandboxed Hyprland 0.56.2, T-0119). An EXCLUSIVE layer gets it at once, so
    # this is one for a moment, and then ON_DEMAND again, as if the pointer had moved.
    def _take_keyboard(self) -> bool:
        self._take_source = 0
        if self._kb_on:
            try:
                LayerShell.set_keyboard_mode(self, LayerShell.KeyboardMode.EXCLUSIVE)
                self._take_source = GLib.timeout_add(80, self._took_keyboard)
            except Exception as e:
                log.warning("taking the keyboard failed: %s", e)
        return False

    def _took_keyboard(self) -> bool:
        self._take_source = 0
        if self._kb_on:
            LayerShell.set_keyboard_mode(self, LayerShell.KeyboardMode.ON_DEMAND)
        return False

    def _cancel_take(self) -> None:
        if self._take_source:
            GLib.source_remove(self._take_source)
            self._take_source = 0

    # -- content (wallpaper + future icon layer) --
    def _build_content(self) -> None:
        self.overlay = Gtk.Overlay()
        self.set_child(self.overlay)

        # background fill (always covers, even before image loads)
        bg = Gtk.Box()
        bg.add_css_class("nyxus-desktop-bg")
        self.overlay.set_child(bg)

        # wallpaper picture
        self.picture = Gtk.Picture()
        self.picture.set_can_shrink(True)
        self.picture.set_keep_aspect_ratio(False)  # fit=fill
        self._apply_wallpaper(self.cfg.get("wallpaper", ""))
        self.overlay.add_overlay(self.picture)

        # icon layer (populated in T2). Transparent, swallows nothing.
        self.icon_layer = Gtk.Fixed()
        self.icon_layer.add_css_class("nyxus-desktop-icons")
        self.overlay.add_overlay(self.icon_layer)

    def _apply_wallpaper(self, path: str) -> None:
        # When bg_color is transparent another daemon owns the BACKGROUND
        # layer under us. Painting here would cover it — including the
        # per-workspace switch and the animated wall — so hot-swaps that
        # arrive over IPC are persisted by the caller and ignored here.
        if not paints_background(self.cfg):
            return
        p = Path(os.path.expanduser(path or ""))
        if not p.exists():
            log.warning("wallpaper missing: %s", p)
            return
        try:
            self.picture.set_filename(str(p))
            log.info("wallpaper applied on %s: %s",
                     self.monitor.get_connector(), p.name)
        except Exception as e:
            log.error("set wallpaper failed: %s", e)

    # -- input: right/left click on bare desktop, rubber-band, keyboard --
    def _build_input(self) -> None:
        # right-click + bare-area left-click → menu / dismiss
        click = Gtk.GestureClick()
        click.set_button(0)
        click.set_propagation_phase(Gtk.PropagationPhase.BUBBLE)
        click.connect("pressed", self._on_click)
        self.overlay.add_controller(click)

        # left-button drag on bare desktop → rubber-band selection rect
        self._rb_active = False
        self._rb_start = (0.0, 0.0)
        self._rb_box: Optional[Gtk.Box] = None
        drag = Gtk.GestureDrag()
        drag.set_button(Gdk.BUTTON_PRIMARY)
        drag.set_propagation_phase(Gtk.PropagationPhase.BUBBLE)
        drag.connect("drag-begin", self._rb_begin)
        drag.connect("drag-update", self._rb_update)
        drag.connect("drag-end", self._rb_end)
        self.overlay.add_controller(drag)

        # keyboard navigation across icons
        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)

        # drop target on icon_layer — accepts files dragged from
        # external apps (browser, file manager, mail).
        drop = Gtk.DropTarget.new(GLib.Bytes.__gtype__,
                                  Gdk.DragAction.COPY | Gdk.DragAction.MOVE)
        drop.set_gtypes([Gdk.FileList.__gtype__,
                         GLib.Bytes.__gtype__, str])
        drop.connect("drop", self._on_drop)
        drop.connect("motion", self._on_drop_motion)
        drop.connect("leave", lambda *_: self._hide_drop_pool())
        self.icon_layer.add_controller(drop)
        self._drag_ctx = None
        self._drop_pool = None

    def _hit_is_icon(self, x: float, y: float) -> bool:
        """True if (x,y) lands inside an icon widget on the icon layer."""
        try:
            target = self.overlay.pick(x, y, Gtk.PickFlags.DEFAULT)
        except Exception:
            return False
        w = target
        while w is not None:
            if w is self.icon_layer:
                # bare icon_layer (no child) = bare desktop, treat as bg
                return target is not self.icon_layer
            w = w.get_parent()
        return False

    def _on_click(self, gesture: Gtk.GestureClick, n: int,
                  x: float, y: float) -> None:
        hit = self._hit_is_icon(x, y)
        button = gesture.get_current_button()
        # WIP-39: right-click produced nothing on a booted image and there was
        # no way to tell whether the press ever reached this handler. Log every
        # press, so an empty desktop.log means the click never arrived (another
        # surface above BOTTOM, or the layer not focusable) while a logged
        # press with an empty context-menu.log means the dispatch is at fault.
        log.info("click button=%s at (%.0f, %.0f) icon_hit=%s",
                 button, x, y, hit)
        if hit:
            return  # icon handler owns it
        if button == Gdk.BUTTON_SECONDARY:
            # The layer surface spans the whole output at the BOTTOM layer
            # with no margins, so these surface-local coordinates ARE screen
            # coordinates -- which is what the menu needs to open at the
            # pointer instead of in the middle of the screen.
            self._open_menu("main", int(x), int(y))
        elif button == Gdk.BUTTON_PRIMARY:
            # Bare-area left-click clears selection; menus dismissed via Esc
            # or by clicking outside. Don't fire dismiss every press — that
            # made T3 rubber-band feel wrong.
            self._clear_selection()

    # -- rubber-band selection --
    def _rb_begin(self, gesture: Gtk.GestureDrag, x: float, y: float) -> None:
        if self._hit_is_icon(x, y):
            # let icon's drag source own this gesture
            gesture.set_state(Gtk.EventSequenceState.DENIED)
            return
        self._rb_active = True
        self._rb_start = (x, y)
        # additive only if Ctrl/Shift held
        event = gesture.get_last_event(None)
        mods = event.get_modifier_state() if event else 0
        if not (mods & (Gdk.ModifierType.CONTROL_MASK
                        | Gdk.ModifierType.SHIFT_MASK)):
            self._clear_selection()
        # spawn marquee
        self._rb_box = Gtk.Box()
        self._rb_box.add_css_class("nyxus-desktop-marquee")
        self._rb_box.set_can_target(False)
        self.icon_layer.put(self._rb_box, int(x), int(y))
        self._rb_box.set_size_request(1, 1)

    def _rb_update(self, gesture: Gtk.GestureDrag,
                   ox: float, oy: float) -> None:
        if not self._rb_active or self._rb_box is None:
            return
        sx, sy = self._rb_start
        x = int(min(sx, sx + ox))
        y = int(min(sy, sy + oy))
        w = int(max(1, abs(ox)))
        h = int(max(1, abs(oy)))
        self.icon_layer.move(self._rb_box, x, y)
        self._rb_box.set_size_request(w, h)
        # live-select icons inside the rect
        for ico in self.icons:
            ix, iy = self._icon_position(ico)
            inside = (ix + ICON_W >= x and ix <= x + w
                      and iy + ICON_H >= y and iy <= y + h)
            ico.set_selected(inside)
        # Same rule as a click-select: the keyboard follows the selection, so a
        # marquee that caught something arms F2/Delete and an empty one does not.
        self._set_keyboard(any(i.is_selected for i in self.icons))

    def _rb_end(self, gesture: Gtk.GestureDrag,
                ox: float, oy: float) -> None:
        if self._rb_box is not None:
            try:
                self.icon_layer.remove(self._rb_box)
            except Exception:
                pass
            self._rb_box = None
        self._rb_active = False

    def _icon_position(self, ico: IconWidget) -> tuple[int, int]:
        try:
            child = self.icon_layer.get_first_child()
            while child is not None:
                if child is ico:
                    # Gtk.Fixed exposes per-child x/y via a ChildIter or
                    # we re-read from the layout-manager; simplest: track
                    # via stored attribute we set in _populate_icons / move.
                    break
                child = child.get_next_sibling()
        except Exception:
            pass
        return getattr(ico, "_pos", (0, 0))

    # -- keyboard nav --
    def _on_key(self, ctrl, keyval: int, keycode: int,
                state: Gdk.ModifierType) -> bool:
        if not self.icons:
            return False
        # Ctrl+A → select all
        if (state & Gdk.ModifierType.CONTROL_MASK) and keyval in (
                Gdk.KEY_a, Gdk.KEY_A):
            for ico in self.icons:
                ico.set_selected(True)
            return True
        sel = [i for i in self.icons if i.is_selected]
        if (state & Gdk.ModifierType.CONTROL_MASK) and keyval in (Gdk.KEY_z, Gdk.KEY_Z) and _APP is not None:
            GLib.idle_add(_APP.undo_last)          # Ctrl+Z: take the last desktop change back
            return True
        if keyval == Gdk.KEY_F5 and _APP is not None:
            GLib.idle_add(_APP.refresh_all)
            return True
        if keyval == Gdk.KEY_Escape:
            self._clear_selection()
            return True
        if keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            for ico in sel:
                self._open_entry(ico.entry)
            return True
        if keyval == Gdk.KEY_F2 and len(sel) == 1:
            sel[0].begin_rename()
            return True
        # Space: Quick Look. While a name is being typed a space is a space.
        if keyval in (Gdk.KEY_space, Gdk.KEY_KP_Space) and sel and not (state & (
                Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SUPER_MASK)):
            if any(i._renaming for i in self.icons):
                return False
            self.quick_look(sel)
            return True
        if keyval == Gdk.KEY_Delete and sel:
            self.ask_and_trash([ico.entry.path for ico in sel])
            return True
        # Phase 10: Ctrl+C copy · Ctrl+X cut · Ctrl+V paste, like every desktop
        if state & Gdk.ModifierType.CONTROL_MASK:
            if keyval in (Gdk.KEY_c, Gdk.KEY_C) and sel:
                n = len(sel)
                if clip_set("copy", [ico.entry.path for ico in sel]):
                    _spawn(["notify-send", "-a", "Desktop", "Copied", f"{n} item{'s' if n != 1 else ''}"])
                return True
            if keyval in (Gdk.KEY_x, Gdk.KEY_X) and sel:
                n = len(sel)
                if clip_set("cut", [ico.entry.path for ico in sel]):
                    _spawn(["notify-send", "-a", "Desktop", "Cut", f"{n} item{'s' if n != 1 else ''} — paste to move"])
                return True
            if keyval in (Gdk.KEY_v, Gdk.KEY_V):
                def work():
                    ok, line = paste_to_desktop()
                    _spawn(["notify-send", "-a", "Desktop", "Pasted to the desktop" if ok else "Paste", line])
                    GLib.idle_add(lambda: (self.refresh_icons(), False)[1])
                threading.Thread(target=work, name="desktop-paste", daemon=True).start()
                return True
        # arrow keys: move selection to spatial neighbor
        if keyval in (Gdk.KEY_Left, Gdk.KEY_Right,
                      Gdk.KEY_Up, Gdk.KEY_Down):
            self._move_selection(keyval, sel)
            return True
        return False

    def quick_look(self, sel: "list[IconWidget]") -> bool:
        """Show the selected icon in the shell's Quick Look. True when the shell shows it.

        With one icon selected the arrow keys go on through the whole desktop, column by column as it is read; with
        several they stay among those.
        """
        among = sel if len(sel) > 1 else self.icons
        among = sorted(among, key=self._icon_position)
        files = [str(i.entry.path) for i in among]
        at = files.index(str(sel[0].entry.path)) if len(sel) == 1 else 0
        qs = shutil.which(QS_BIN)
        out = f"no {QS_BIN} on PATH"
        if qs is not None:
            try:
                r = subprocess.run(
                    [qs, "ipc", "call", LOOK_IPC_TARGET, "preview",
                     json.dumps({"files": files, "at": at, "screen": self.monitor.get_connector() or ""})],
                    capture_output=True, text=True, timeout=MENU_IPC_TIMEOUT, check=False)
                out = (r.stdout or "").strip()
            except Exception as e:
                out = str(e)
        if out == LOOK_IPC_OK:
            log.info("quick look: %s", files[at])
            return True
        log.info("the shell did not show quick look (%r)", out)
        _spawn(["notify-send", "-a", "Desktop", "Quick Look", "The preview is not available right now."])
        return False

    def _move_selection(self, keyval: int,
                        sel: list[IconWidget]) -> None:
        if not sel:
            sel = [self.icons[0]]
        anchor = sel[-1]
        ax, ay = self._icon_position(anchor)
        best: Optional[IconWidget] = None
        best_d = float("inf")
        for ico in self.icons:
            if ico is anchor:
                continue
            ix, iy = self._icon_position(ico)
            dx, dy = ix - ax, iy - ay
            ok = False
            if keyval == Gdk.KEY_Left and dx < 0 and abs(dy) <= ICON_GRID_H / 2:
                ok = True
            elif keyval == Gdk.KEY_Right and dx > 0 and abs(dy) <= ICON_GRID_H / 2:
                ok = True
            elif keyval == Gdk.KEY_Up and dy < 0 and abs(dx) <= ICON_GRID_W / 2:
                ok = True
            elif keyval == Gdk.KEY_Down and dy > 0 and abs(dx) <= ICON_GRID_W / 2:
                ok = True
            if ok:
                d = dx * dx + dy * dy
                if d < best_d:
                    best, best_d = ico, d
        if best is not None:
            self._on_icon_select(best, additive=False)
            best.grab_focus()

    # -- drop target on icon_layer (external drops) --
    def _on_drop(self, target: Gtk.DropTarget, value, x: float, y: float):
        paths: list[Path] = []
        if isinstance(value, Gdk.FileList):
            for f in value.get_files():
                p = f.get_path()
                if p:
                    paths.append(Path(p))
        elif isinstance(value, GLib.Bytes):
            try:
                txt = value.get_data().decode("utf-8", "ignore")
                paths = uris_to_paths(txt)
            except Exception:
                paths = []
        elif isinstance(value, str):
            paths = uris_to_paths(value)
        if not paths:
            return False
        ctx = self._drag_ctx
        self._hide_drop_pool()
        moved_internal = False
        for src in paths:
            try:
                if src.resolve().parent == DESKTOP_DIR.resolve():
                    if ctx is not None and not moved_internal:
                        # an icon of this desktop dropped on this desktop: the whole dragged group moves together,
                        # the grabbed icon landing where the pointer let go (held by the point it was grabbed at)
                        anchor = ctx["anchor"]
                        ox, oy = ctx["grab"]
                        self._apply_moves(ctx["members"], anchor, int(x - ox), int(y - oy))
                        moved_internal = True
                    continue
                act = Gdk.DragAction(0)
                try:
                    drop = target.get_current_drop()
                    act = drop.get_actions() if drop else act
                except Exception:
                    pass
                # MOVE only when the source offers nothing but a move
                only_move = bool(act & Gdk.DragAction.MOVE) and not (
                    act & Gdk.DragAction.COPY)
                place_on_desktop(src, move=only_move)
            except Exception as e:
                log.warning("drop copy failed %s → %s: %s", src, DESKTOP_DIR, e)
        return True

    def _clear_selection(self) -> None:
        for ico in self.icons:
            ico.set_selected(False)
        # Nothing is selected, so nothing here wants the keyboard. Dropping it
        # is what hands focus back to whatever window opens next.
        self._set_keyboard(False)

    def ask_and_trash(self, paths: "list[Path]") -> None:
        """Ask first, then move to the Trash (never a permanent delete).

        The question runs in a worker thread (zenity blocks), and the trash
        happens back on the main loop only on a "yes". ASK_CMD lets the tests
        stand in for the dialog.
        """
        if not paths:
            return
        names = ", ".join(p.name for p in paths[:3])
        if len(paths) > 3:
            names += f" and {len(paths) - 3} more"
        text = f"Move {names} to the Trash?"

        def work() -> None:
            ask = os.environ.get("NYXUS_DESKTOP_ASK_CMD")
            argv = (shlex.split(ask) if ask else
                    ["zenity", "--question", "--title=Move to Trash",
                     f"--text={text}", "--ok-label=Move to Trash",
                     "--cancel-label=Cancel"])
            try:
                rc = subprocess.run(argv, check=False, timeout=300).returncode
            except Exception as e:
                log.warning("trash question failed (%s): not trashing", e)
                return
            if rc == 0:
                GLib.idle_add(self._do_trash, list(paths))
            else:
                log.info("trash cancelled for %d item(s)", len(paths))
        threading.Thread(target=work, name="ask-trash", daemon=True).start()

    def _do_trash(self, paths: "list[Path]") -> bool:
        done = []
        for p in paths:
            self._trash_path(p)
            if not p.exists():
                done.append(str(p))
        if done:
            if _APP is not None:
                for d in done:
                    _APP.expect(Path(d))
            names = Path(done[0]).name + (f" and {len(done) - 1} more" if len(done) > 1 else "")
            undo_push("trash", f"Undo delete of {names}", {"paths": done})
        return False

    def _trash_path(self, path: Path) -> None:
        try:
            subprocess.run(["gio", "trash", "--", str(path)],
                           check=False)
        except Exception as e:
            log.error("trash failed: %s", e)

    def _open_menu(self, mode: str, x: int, y: int, *args: str) -> None:
        """Draw the context menu -- in the shell if it answers, else rofi.

        This is the WIP-557 choke point. Every right-click on the desktop
        (bare wallpaper AND an icon) comes through here, and the ONLY way
        to reach the rofi script is for the shell to fail to answer within
        MENU_IPC_TIMEOUT. Icon mode asks `menu icon` (TRK-1510); wallpaper
        mode asks `menu desktop`.
        """
        if mode == "main" and self._shell_menu(x, y):
            return
        if mode == "icon" and self._shell_icon_menu(x, y, *args):
            return
        self._spawn_menu(mode, *args)

    def _shell_menu(self, x: int, y: int) -> bool:
        """True when the Quickshell menu drew it. False means fall back.

        Never raises. A right-click that throws here would take the menu away
        entirely, which is worse than the unthemed one.
        """
        qs = shutil.which(QS_BIN)
        if qs is None:
            log.info("no %s on PATH — rofi fallback", QS_BIN)
            return False
        try:
            r = subprocess.run(
                [qs, "ipc", "call", MENU_IPC_TARGET, "desktop",
                 str(int(x)), str(int(y))],
                capture_output=True, text=True,
                timeout=MENU_IPC_TIMEOUT, check=False)
        except Exception as e:
            log.info("shell menu unreachable (%s) — rofi fallback", e)
            return False
        out = (r.stdout or "").strip()
        if out == MENU_IPC_OK:
            log.info("menu drawn by the shell at (%d, %d)", x, y)
            return True
        # "Target not found." lands here, and so does a shell running an
        # older ContextMenu.qml with no `menu` target. Both mean: no themed
        # menu available, use the one that is.
        log.info("shell did not draw the menu (rc=%s, out=%r) — rofi fallback",
                 r.returncode, out)
        return False

    def _shell_icon_menu(self, x: int, y: int, *args: str) -> bool:
        """True when the Quickshell ICON menu drew it. False means fall back.

        Same OUTPUT-match as `_shell_menu`: `qs ipc call` prints
        "Target not found." and still exits 0, so the return code is not a
        signal. A session whose shell failed still reaches `_spawn_menu`
        (WIP-126).
        """
        path = args[0] if args else ""
        kind = args[1] if len(args) > 1 else "file"
        if not path:
            return False
        qs = shutil.which(QS_BIN)
        if qs is None:
            log.info("no %s on PATH — rofi fallback (icon)", QS_BIN)
            return False
        try:
            r = subprocess.run(
                [qs, "ipc", "call", MENU_IPC_TARGET, "icon",
                 str(int(x)), str(int(y)), path, kind],
                capture_output=True, text=True,
                timeout=MENU_IPC_TIMEOUT, check=False)
        except Exception as e:
            log.info("shell icon menu unreachable (%s) — rofi fallback", e)
            return False
        out = (r.stdout or "").strip()
        if out == MENU_IPC_OK:
            log.info("icon menu drawn by the shell at (%d, %d) for %s",
                     x, y, path)
            return True
        log.info(
            "shell did not draw the icon menu (rc=%s, out=%r) — rofi fallback",
            r.returncode, out)
        return False

    def _spawn_menu(self, mode: str, *args: str) -> None:
        """The FALLBACK front end. Draws rofi. Do not call this directly for
        a desktop right-click -- call `_open_menu`, which asks the shell
        first. It stays reachable on purpose: a session whose shell failed to
        load still gets a menu (WIP-126), it is just not the pretty one.
        """
        # The layer client inherits its PATH from the compositor, which is not
        # the login shell's. Resolve on PATH first, then fall back to the
        # absolute location build-iso.sh installs the script to, so a thin
        # inherited PATH cannot silently make right-click a no-op.
        exe = shutil.which(CONTEXT_MENU) or (
            str(CONTEXT_MENU_FALLBACK)
            if CONTEXT_MENU_FALLBACK.exists() else None
        )
        if exe is None:
            log.error("context menu script not found on PATH (%s) nor at %s",
                      os.environ.get("PATH", ""), CONTEXT_MENU_FALLBACK)
            return
        try:
            proc = _spawn(
                [exe, mode, *args],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
            log.info("menu spawned: %s %s (pid %s)", exe, mode, proc.pid)
        except Exception as e:
            log.error("menu spawn failed (%s): %s", exe, e)

    # -- public: hot-swap wallpaper --
    def set_wallpaper(self, path: str) -> None:
        self.cfg["wallpaper"] = path
        self._apply_wallpaper(path)

    # ============ icons ============
    def _sort_mode(self) -> str:
        try:
            if ICON_STATE_FILE.exists():
                m = json.loads(ICON_STATE_FILE.read_text()).get("sort", "name")
                if m in ("name", "kind", "mtime", "size"):
                    return m
        except Exception:
            pass
        return "name"

    def _load_positions(self) -> dict:
        if not ICON_STATE_FILE.exists():
            return {}
        try:
            data = json.loads(ICON_STATE_FILE.read_text())
            return data.get("positions", {})
        except Exception as e:
            log.warning("icon state read failed: %s", e)
            return {}

    def _save_positions(self, positions: dict) -> None:
        existing = read_state()
        existing["positions"] = positions
        write_state(existing)           # atomic (tmp + rename)

    def _populate_icons(self) -> None:
        # tear down previous icons
        for ico in self.icons:
            self.icon_layer.remove(ico)
        self.icons.clear()

        state = read_state()
        apply_icon_size(state.get("icon_size", "medium"))
        if state.get("hide_icons") is True:
            log.info("icons hidden (View > Show desktop icons)")
            self._queue_region()
            return
        positions = {} if state.get("auto_arrange") is True else self._load_positions()
        a = self._area()
        max_rows, max_cols = a["rows"], a["cols"]
        self._area_sig = self._sig(a)

        try:
            entries = sort_entries(
                [p for p in DESKTOP_DIR.iterdir()
                 if not p.name.startswith(".")],
                self._sort_mode())
        except Exception as e:
            log.error("scan ~/Desktop failed: %s", e)
            entries = []

        built: list = []
        for path in entries:
            try:
                entry = DesktopEntry(path)
            except Exception as e:
                log.warning("entry build failed for %s: %s", path, e)
                continue
            ico = IconWidget(
                entry,
                on_open=self._open_entry,
                on_select=self._on_icon_select,
                on_context=self._on_icon_context,
                on_drag_begin=self._collect_selected_for_drag,
                on_drag_end=self._on_icon_drag_end,
                on_rename=self._on_icon_rename,
                on_drag_started=self._on_icon_drag_started,
            )
            ico.sel_count = lambda: sum(1 for i in self.icons if i.is_selected)
            built.append(ico)
        snap = self._snap_enabled()
        taken: set = set()
        spots: dict = {}
        saved_items, fresh_items = [], []
        for ico in built:
            saved = positions.get(str(ico.entry.path))
            if saved and isinstance(saved, list) and len(saved) == 2:
                try:
                    saved_items.append((ico, int(saved[0]), int(saved[1])))
                    continue
                except Exception:
                    pass
            fresh_items.append(ico)
        saved_items.sort(key=lambda t: (t[1], t[2]))
        overflow = 0
        for ico, x, y in saved_items:
            if snap:
                cell = self._cell_of(x, y, a)
                if cell in taken:
                    cell = self._nearest_free(cell, taken, a)
                if cell is None:
                    overflow += 1
                    cell = (max_cols - 1, max_rows - 1)
                taken.add(cell)
                spots[ico] = self._cell_xy(*cell)
            else:                      # free placement (View > snap off): kept where it was, but never off the usable area
                spots[ico] = self._clamp_free(x, y, a)
                taken.add(self._cell_of(x, y, a))
        # new items: fill a column top to bottom, then the next column (wrap, like Windows)
        scan = [(c, r) for c in range(max_cols) for r in range(max_rows)]
        k = 0
        for ico in fresh_items:
            while k < len(scan) and scan[k] in taken:
                k += 1
            if k < len(scan):
                cell = scan[k]
                k += 1
            else:                      # more icons than cells: stack on the last cell, never off screen
                overflow += 1
                cell = (max_cols - 1, max_rows - 1)
            taken.add(cell)
            spots[ico] = self._cell_xy(*cell)
        for ico in built:
            x, y = spots[ico]
            self.icon_layer.put(ico, x, y)
            ico._pos = (x, y)
            self.icons.append(ico)
        log.info("populated %d icons on %s (grid=%dx%d, area %d,%d..%d,%d via %s, bar_top=%s column_left=%s%s)",
                 len(self.icons), self.monitor.get_connector(), max_cols, max_rows,
                 a["x0"], a["y0"], a["x1"], a["y1"], a["src"], a["bar_top"], a["col_left"],
                 f", {overflow} stacked" if overflow else "")
        self._queue_region()

    # -- the grid --
    def _area(self) -> dict:
        try:
            geom = self.monitor.get_geometry()
            mw, mh = geom.width, geom.height
        except Exception:
            mw, mh = 1920, 1080
        try:
            sw, sh = self.get_width(), self.get_height()
        except Exception:
            sw = sh = 0
        a = usable_area(self.monitor.get_connector() or "", sw, sh, mw, mh)
        self._grid_a = a
        return a

    @staticmethod
    def _sig(a: dict) -> tuple:
        return (a["x1"], a["y1"], a["cols"], a["rows"], ICON_GRID_W, ICON_GRID_H)

    def _cell_xy(self, c: int, r: int) -> tuple:
        return GRID_X0 + c * ICON_GRID_W, GRID_Y0 + r * ICON_GRID_H

    def _cell_of(self, x: int, y: int, a: Optional[dict] = None) -> tuple:
        a = a or getattr(self, "_grid_a", None) or self._area()
        c = int(round((x - GRID_X0) / ICON_GRID_W))
        r = int(round((y - GRID_Y0) / ICON_GRID_H))
        return max(0, min(a["cols"] - 1, c)), max(0, min(a["rows"] - 1, r))

    def _nearest_free(self, want: tuple, taken: set, a: Optional[dict] = None) -> Optional[tuple]:
        """The free cell closest to `want` (straight-line distance; ties go to the one lower in the column, then left)."""
        a = a or getattr(self, "_grid_a", None) or self._area()
        best = None
        for c in range(a["cols"]):
            for r in range(a["rows"]):
                if (c, r) in taken:
                    continue
                d = (c - want[0]) ** 2 + (r - want[1]) ** 2
                key = (d, c, r)
                if best is None or key < best[0]:
                    best = (key, (c, r))
        return best[1] if best else None

    def _clamp_free(self, x: int, y: int, a: Optional[dict] = None) -> tuple:
        a = a or getattr(self, "_grid_a", None) or self._area()
        return (max(a["x0"], min(x, a["x1"] - ICON_W)), max(a["y0"], min(y, a["y1"] - ICON_H)))

    def relayout_if_changed(self) -> bool:
        """The bar, the widget column or the surface changed size: lay the icons out again (only when the area moved)."""
        try:
            a = self._area()
            if getattr(self, "_area_sig", None) != self._sig(a) and self.get_mapped():
                log.info("usable area changed %s -> %s: laying the icons out again", getattr(self, "_area_sig", None), self._sig(a))
                self._populate_icons()
        except Exception as e:
            log.warning("relayout failed: %s", e)
        return False

    def refresh_icons(self) -> None:
        """Public hook called by DesktopApp when ~/Desktop changes."""
        self._populate_icons()

    def align_icons(self) -> bool:
        """View > Align icons to grid: every icon goes to its nearest free cell (nothing overlaps)."""
        a = self._area()
        taken: set = set()
        before = self._load_positions()
        after = {}
        for ico in sorted(self.icons, key=lambda i: (getattr(i, "_pos", (0, 0))[0], getattr(i, "_pos", (0, 0))[1])):
            x, y = getattr(ico, "_pos", (GRID_X0, GRID_Y0))
            want = self._cell_of(x, y, a)
            cell = want if want not in taken else self._nearest_free(want, taken, a)
            if cell is None:
                continue
            taken.add(cell)
            after[str(ico.entry.path)] = list(self._cell_xy(*cell))
        merged = dict(before)
        merged.update(after)
        self._save_positions(merged)
        self.refresh_icons()
        return True

    def _open_entry(self, entry: DesktopEntry) -> None:
        entry.launch()

    def _on_icon_select(self, ico: IconWidget, additive: bool) -> None:
        if not additive:
            for other in self.icons:
                other.set_selected(other is ico)
        else:
            ico.set_selected(not ico._selected)
        # An icon is selected, so arrow-key nav, F2 and Delete are now live
        # and this surface needs the keyboard. It gives it back in
        # `_clear_selection`, which every bare-desktop click runs.
        self._set_keyboard(any(i.is_selected for i in self.icons))

    def _pointer_xy(self) -> tuple[int, int]:
        """Screen coordinates of the pointer on this layer surface.

        Icon right-click used to skip the shell menu and so never needed a
        position. The themed menu opens AT the pointer (WIP-557 / TRK-1510).
        Never raises: a (0, 0) fallback still draws a menu.
        """
        try:
            display = Gdk.Display.get_default()
            seat = display.get_default_seat()
            pointer = seat.get_pointer()
            surface = self.get_surface()
            if surface is None:
                return 0, 0
            ok, px, py, _ = surface.get_device_position(pointer)
            if ok:
                return int(px), int(py)
        except Exception as e:
            log.debug("pointer for icon menu: %s", e)
        return 0, 0

    def _on_icon_context(self, entry: DesktopEntry) -> None:
        # TRK-1510: same pre-flight as bare-desktop right-click. The shell
        # draws the themed icon menu; `_spawn_menu("icon", …)` is the
        # fallback when it does not answer (WIP-126). Pickers for Open with /
        # Rename / Delete stay in `nyxus-context-menu.sh act`, which both
        # front ends call — they are not a reason to keep the whole menu on
        # rofi.
        self._cancel_take()       # the menu takes the keyboard for itself
        x, y = self._pointer_xy()
        kind = "image" if (entry.mime or "").startswith("image/") else "file"
        self._open_menu("icon", x, y, str(entry.path), kind)

    def _collect_selected_for_drag(self) -> list[IconWidget]:
        # a drag may leave the icon's own rectangle: take the whole surface
        # for its duration so the drop (and the final pointer position) land
        # here instead of on whatever is under the pointer.
        self.update_input_region(full=True)     # NOTE: kept from before; see the 12-11 notes in the hand-back
        sel = [i for i in self.icons if i.is_selected]
        return sel if sel else []

    def _snap_enabled(self) -> bool:
        try:
            if not ICON_STATE_FILE.exists():
                return True          # 12-11: icons snap to the grid unless View > snap is switched off
            data = json.loads(ICON_STATE_FILE.read_text())
            return data.get("snap_to_grid", True) is True
        except Exception:
            return True

    def _snap(self, x: int, y: int) -> tuple[int, int]:
        if not self._snap_enabled():
            return x, y
        gx = 16
        gy = 48
        col = round((x - gx) / ICON_GRID_W)
        row = round((y - gy) / ICON_GRID_H)
        return gx + col * ICON_GRID_W, gy + row * ICON_GRID_H

    def _on_icon_drag_started(self, ico: IconWidget) -> None:
        members = [i for i in self.icons if i.is_selected] or [ico]
        if ico not in members:
            members.append(ico)
        self._drag_ctx = {"anchor": ico, "members": members, "grab": tuple(ico._press_xy),
                          "origin": {id(m): tuple(getattr(m, "_pos", (0, 0))) for m in members}}
        log.info("drag started: %s (+%d)", ico.entry.name, len(members) - 1)

    def _on_icon_drag_end(self, ico: IconWidget) -> None:
        # The move itself happens in _on_drop (it knows where the pointer let go). Here: put the surface back.
        log.info("drag ended: %s", ico.entry.name)
        self._hide_drop_pool()
        self._drag_ctx = None
        self._queue_region()
        if read_state().get("auto_arrange") is True:
            GLib.idle_add(lambda: (self.refresh_icons(), False)[1])   # the order wins: the icon returns to its slot

    # -- the drop-target pool: where the grabbed icon will land --
    def _target_cell_for(self, x: float, y: float):
        ctx = self._drag_ctx
        if ctx is None:
            return None
        ox, oy = ctx["grab"]
        a = getattr(self, "_grid_a", None) or self._area()
        tx, ty = int(x - ox), int(y - oy)
        if not self._snap_enabled():
            return self._clamp_free(tx, ty, a)
        moving = set(ctx["members"])
        taken = {self._cell_of(*i._pos, a) for i in self.icons if i not in moving}
        want = self._cell_of(tx, ty, a)
        cell = want if want not in taken else self._nearest_free(want, taken, a)
        return self._cell_xy(*cell) if cell else None

    def _on_drop_motion(self, target, x: float, y: float):
        pos = self._target_cell_for(x, y)
        if pos is None:
            self._hide_drop_pool()
        else:
            if self._drop_pool is None:
                self._drop_pool = Gtk.Box()
                self._drop_pool.add_css_class("nyxus-desktop-drop")
                self._drop_pool.set_can_target(False)
                self._drop_pool.set_size_request(ICON_W, ICON_H)
                self.icon_layer.put(self._drop_pool, pos[0], pos[1])
                try:                       # under the icons, not over them
                    self._drop_pool.insert_before(self.icon_layer, self.icon_layer.get_first_child())
                except Exception:
                    pass
            else:
                self.icon_layer.move(self._drop_pool, pos[0], pos[1])
        return Gdk.DragAction.MOVE

    def _hide_drop_pool(self) -> None:
        if getattr(self, "_drop_pool", None) is not None:
            try:
                self.icon_layer.remove(self._drop_pool)
            except Exception:
                pass
            self._drop_pool = None

    def _apply_moves(self, members: list, anchor: "IconWidget", tx: int, ty: int) -> None:
        """The dragged group landed with the grabbed icon's top-left at (tx, ty). Every member moves by the same
        distance, snaps to its grid cell and is bumped to the nearest free cell if that one is taken; nothing
        overlaps. Every icon's place is saved (not only the moved ones), so the rest of the desktop stays put on
        the next start."""
        a = self._area()
        ax, ay = getattr(anchor, "_pos", (tx, ty))
        dx, dy = tx - ax, ty - ay
        snap = self._snap_enabled()
        moving = set(members)
        old = {}
        if snap:
            # the group moves as one block, by whole cells; the block is held inside the usable area as a whole
            # (it never folds against an edge), and only the icons NOT being moved can make one bump.
            dc = int(round(dx / ICON_GRID_W))
            dr = int(round(dy / ICON_GRID_H))
            cells = {m: self._cell_of(*m._pos, a) for m in members}
            dc = max(-min(c for c, _ in cells.values()), min(a["cols"] - 1 - max(c for c, _ in cells.values()), dc))
            dr = max(-min(r for _, r in cells.values()), min(a["rows"] - 1 - max(r for _, r in cells.values()), dr))
            taken = {self._cell_of(*i._pos, a) for i in self.icons if i not in moving}
            order = [anchor] + sorted([m for m in members if m is not anchor], key=lambda m: (cells[m][1], cells[m][0]))
            for m in order:
                want = (cells[m][0] + dc, cells[m][1] + dr)
                cell = want if want not in taken else self._nearest_free(want, taken, a)
                if cell is None:
                    continue
                taken.add(cell)
                nx, ny = self._cell_xy(*cell)
                if (nx, ny) != tuple(m._pos):
                    old[str(m.entry.path)] = list(m._pos)
                    self.icon_layer.move(m, nx, ny)
                    m._pos = (nx, ny)
        else:
            for m in members:
                nx, ny = self._clamp_free(m._pos[0] + dx, m._pos[1] + dy, a)
                if (nx, ny) != tuple(m._pos):
                    old[str(m.entry.path)] = list(m._pos)
                    self.icon_layer.move(m, nx, ny)
                    m._pos = (nx, ny)
        positions = self._load_positions()
        for i in self.icons:
            positions[str(i.entry.path)] = list(i._pos)
        self._save_positions(positions)
        if old:
            undo_push("moves", f"Undo move of {len(old)} item{'s' if len(old) != 1 else ''}",
                      {"items": [{"path": k, "old": v} for k, v in old.items()]})
        log.info("moved %d icon(s); %s now at %s", len(old), anchor.entry.name, anchor._pos)
        self._queue_region()

    def _persist_position(self, path: Path, x: int, y: int) -> None:
        positions = self._load_positions()
        old = positions.get(str(path))
        if old is None:
            old = list(getattr(self, "_drag_from", {}).get(str(path), [])) or None
        if old != [x, y]:
            undo_push("move", f"Undo move of {path.name}", {"path": str(path), "old": old})
        positions[str(path)] = [x, y]
        self._save_positions(positions)

    def _on_icon_rename(self, ico: IconWidget, new_name: str) -> None:
        # Validate: no slashes, no leading dot abuse
        if "/" in new_name or new_name in (".", ".."):
            log.warning("invalid rename target: %r", new_name)
            return
        old = ico.entry.path
        new = old.parent / new_name
        if new.exists():
            log.warning("rename target exists: %s", new)
            return
        try:
            gfile = Gio.File.new_for_path(str(old))
            gfile.set_display_name(new_name, None)
            log.info("renamed %s → %s", old.name, new_name)
            if _APP is not None:
                _APP.expect(new)
            pos = self._load_positions()
            if str(old) in pos:                      # the icon keeps its place under the new name
                pos[str(new)] = pos.pop(str(old))
                self._save_positions(pos)
            undo_push("rename", f"Undo rename of {old.name}", {"old": str(old), "new": str(new)})
        except Exception as e:
            log.error("rename failed: %s", e)


# ---------- IPC server (live wallpaper hot-swap from any process) ----------
class IPCServer(threading.Thread):
    """Tiny line-protocol Unix socket. Commands:
        WALLPAPER <abs-path>\n   -> swap on all monitors
        RELOAD\n                 -> re-read config
        PING\n                   -> reply PONG
        RECENTS\n                -> ice Recents (XDG xbel)
        USB\n                    -> ice USB eject (no MessageDialog)
        OPEN <abs-path>\n        -> open that desktop icon, as a double-click does (Quick Look's Enter)
    """

    def __init__(self, app: "DesktopApp") -> None:
        super().__init__(daemon=True)
        self.app = app

    def run(self) -> None:
        try:
            if SOCK_PATH.exists():
                SOCK_PATH.unlink()
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(str(SOCK_PATH))
            os.chmod(SOCK_PATH, 0o600)
            srv.listen(4)
            log.info("ipc listening on %s", SOCK_PATH)
            while True:
                conn, _ = srv.accept()
                try:
                    raw = conn.recv(4096)
                    data = raw.decode("utf-8", "ignore").strip()
                    if data.startswith("SHORTCUT "):         # its command is kept as it came, or not at all
                        if len(raw) == 4096 and not raw.endswith(b"\n"):
                            conn.sendall(b"ERR too long\n")
                            continue
                        data = raw.decode("utf-8", "surrogateescape").strip()
                    self._handle(conn, data)
                finally:
                    conn.close()
        except Exception as e:
            log.error("ipc crashed: %s", e)

    def _handle(self, conn: socket.socket, data: str) -> None:
        if not data:
            return
        if data == "PING":
            conn.sendall(b"PONG\n")
            return
        if data.startswith("WALLPAPER "):
            path = data[len("WALLPAPER "):].strip()
            GLib.idle_add(self.app.set_wallpaper_all, path)
            conn.sendall(b"OK\n")
            return
        if data in ("RELOAD", "REFRESH"):
            GLib.idle_add(self.app.refresh_all)
            conn.sendall(b"OK\n")
            return
        if data.startswith("SHORTCUT "):
            payload = data[len("SHORTCUT "):].strip()
            parts = payload.split("|", 2)
            exec_line = parts[0] if parts else ""
            name = parts[1] if len(parts) > 1 else ""
            icon = parts[2] if len(parts) > 2 else ""
            ok, msg = write_desktop_shortcut(exec_line, name, icon)
            if ok:
                GLib.idle_add(self.app.refresh_all)
                conn.sendall(b"OK\n")
            else:
                conn.sendall(f"ERR {msg}\n".encode())
            return
        if data.startswith("VIEW "):
            parts = data.split(None, 2)
            ok = self.app.view_command(parts[1] if len(parts) > 1 else "", parts[2].strip() if len(parts) > 2 else "")
            conn.sendall(b"OK\n" if ok else b"ERR bad view command\n")
            return
        if data.startswith("OPEN "):
            GLib.idle_add(self.app.open_icon, data[len("OPEN "):])
            conn.sendall(b"OK\n")
            return
        if data == "UNDO":
            GLib.idle_add(self.app.undo_last)
            conn.sendall(b"OK\n")
            return
        if data == "CLEAR":
            GLib.idle_add(self.app.clear_selection_all)
            conn.sendall(b"OK\n")
            return
        if data == "STATUS":
            mons = ",".join(self.app.windows_by_monitor.keys()) or "none"
            n = sum(len(w.icons) for w in self.app.windows_by_monitor.values())
            conn.sendall(f"OK monitors={mons} icons={n}\n".encode())
            return
        if data == "RECENTS":
            GLib.idle_add(self.app.show_recents)
            conn.sendall(b"OK\n")
            return
        if data == "USB":
            GLib.idle_add(self.app.show_usb)
            conn.sendall(b"OK\n")
            return
        conn.sendall(b"ERR unknown command\n")


# ---------- application ----------
_APP: "Optional[DesktopApp]" = None
DESK_ICON_CSS = b"""
/* 12-09 VELVET & METAL (the owner: "the glass look really showing", stock icons read as another OS).
 * A themed icon sits on its own small plate of smoked plum glass: lit from the top (a pearl top edge),
 * a breath of copper in its floor, a soft contact shadow under it. The stock glyph is toned into the
 * palette with -gtk-icon-filter (the plate is not filtered); photo thumbnails keep their true colour.
 * Hover catches a champagne edge; the selected icon is the bronze jewel. Labels are ivory. */
.nyxus-desktop-icon {
    padding: 6px;
    border-radius: 14px;
    border: 1px solid transparent;
    background: none;
    transition: background-color 160ms ease, border-color 160ms ease, box-shadow 160ms ease;
}
.nyxus-desktop-icon image.is-glyph {
    padding: 0;
    border-radius: 16px;
    background-color: rgba(14, 12, 17, 0.78);   /* jet */
    background-image: linear-gradient(to bottom,
        rgba(255, 250, 242, 0.11) 0%,
        rgba(255, 250, 242, 0.025) 46%,
        rgba(0, 0, 0, 0.00) 62%,
        rgba(5, 4, 7, 0.30) 100%);
    border: 1px solid rgba(212, 215, 220, 0.14);
    box-shadow: inset 0 1px rgba(255, 246, 234, 0.22),
                inset 0 -1px rgba(0, 0, 0, 0.40),
                0 3px 9px rgba(0, 0, 0, 0.50);
    transition: border-color 160ms ease, box-shadow 160ms ease;
}
/* a line glyph: platinum ink with a pressed-in shadow, no filter (it is already one colour) */
.nyxus-desktop-icon image.is-glyph.is-sym {
    color: #DCDFE4;
}
.nyxus-desktop-icon:hover image.is-glyph.is-sym { color: #F2EDE5; }
.nyxus-desktop-icon.selected image.is-glyph.is-sym { color: #FFFFFF; }
.nyxus-desktop-icon image.is-thumb {
    box-shadow: 0 0 0 1px rgba(212, 215, 220, 0.18), 0 3px 9px rgba(0, 0, 0, 0.50);
}
.nyxus-desktop-icon:hover {
    background-color: rgba(255, 248, 236, 0.04);
    border-color: rgba(212, 215, 220, 0.08);
}
.nyxus-desktop-icon:hover image.is-glyph {
    border-color: rgba(220, 218, 224, 0.34);
    box-shadow: inset 0 1px rgba(255, 246, 234, 0.32),
                inset 0 -1px rgba(0, 0, 0, 0.40),
                0 4px 12px rgba(0, 0, 0, 0.55),
                0 0 12px rgba(0, 0, 0, 0.45);
}
.nyxus-desktop-icon.selected {
    background-color: rgba(26, 23, 29, 0.72);   /* smoke */
    background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.04) 0%, rgba(5, 4, 7, 0.40) 100%);
    border-color: rgba(220, 218, 224, 0.40);
    box-shadow: inset 0 1px rgba(255, 246, 234, 0.18);
}
.nyxus-desktop-icon.selected image.is-glyph {
    border-color: rgba(220, 218, 224, 0.55);
}

.nyxus-desktop-icon-label {
    color: #F2EDE5;
    font-size: 11px;
    font-weight: 500;
    text-shadow: 0 1px 2px rgba(0, 0, 0, 0.92),
                 0 0 6px rgba(0, 0, 0, 0.65);
    padding: 1px 5px;
    background: none;
    border-radius: 6px;
}
.nyxus-desktop-icon.selected .nyxus-desktop-icon-label {
    color: #FFFFFF;
    background: rgba(5, 4, 7, 0.70);
    text-shadow: none;
}
"""

# 12-11 BLACK FROM THE GLASS (theme_bleed, default true). the owner: "make sure those get same treatment".
# The system look (memory black-on-black-no-grey, shell Theme.mb*): every tile is a black POOL bleeding out of
# the glass, no rim / border / hairline / highlight, and no grey, cream, gold or purple. Blacks are only Onyx
# #050407 (deep) and Jet #0E0C11 (body); white is the only light. The feather is a wide soft box-shadow (GTK has
# no radial-bleed primitive, so a blurred shadow with a spread is the cheap equivalent of MbPool).
#   rest      picture on a Jet pool, feathered ~14 px
#   hover     the pool deepens to #000 and spreads
#   selected  the deepest pool + one 5 px white point
#   focus     a 1.5 px white ring (keyboard focus only)
# Loaded INSTEAD of DESK_ICON_CSS above (never on top of it) only while theme_bleed is on; with it off DESK_ICON_CSS is
# loaded alone, exactly as before.
DESK_ICON_CSS_BLEED = b"""
/* 12-11: the user gtk.css (USER 800) still carries the Sept "crystal well" rule: every desktop-icon
   image min 72x72 + 8px padding + a well texture. That made the medium tile's picture 88px tall and
   the labels ran under the next icon. This sheet sits above USER, so it takes those back. */
.nyxus-desktop-icon image {
    min-width: 0;
    min-height: 0;
    padding: 0;
    background-image: none;
}
.nyxus-desktop-icon {
    padding: 4px;
    border-radius: 14px;
    border: none;
    background: none;
    outline: none;
    box-shadow: none;
    transition: background-color 220ms ease, box-shadow 220ms ease;
}
.nyxus-desktop-icon:focus-visible {
    outline: 1.5px solid #FFFFFF;
    outline-offset: -2px;
}
.nyxus-desktop-icon image.is-glyph {
    padding: 0;
    border: none;
    border-radius: 14px;
    background-color: #0E0C11;
    background-image: none;
    box-shadow: 0 0 14px 5px rgba(5, 4, 7, 0.90);
    transition: background-color 220ms ease, box-shadow 220ms ease;
}
.nyxus-desktop-icon image.is-glyph.is-sym { color: #F3EEF2; }
.nyxus-desktop-icon image.is-thumb {
    border-radius: 10px;
    border: none;
    box-shadow: 0 0 14px 5px rgba(5, 4, 7, 0.85);
    transition: box-shadow 220ms ease;
}
.nyxus-desktop-icon:hover image.is-glyph {
    background-color: #000000;
    box-shadow: 0 0 20px 9px rgba(0, 0, 0, 0.95);
}
.nyxus-desktop-icon:hover image.is-glyph.is-sym { color: #FFFFFF; }
.nyxus-desktop-icon:hover image.is-thumb { box-shadow: 0 0 20px 9px rgba(0, 0, 0, 0.92); }
.nyxus-desktop-icon.selected image.is-glyph {
    background-color: #000000;
    box-shadow: 0 0 22px 11px #000000;
}
.nyxus-desktop-icon.selected image.is-glyph.is-sym { color: #FFFFFF; }
.nyxus-desktop-icon.selected image.is-thumb { box-shadow: 0 0 22px 11px #000000; }
.nyxus-desktop-dot {
    background-color: transparent;
    border-radius: 3px;
    min-width: 5px;
    min-height: 5px;
}
.nyxus-desktop-icon.selected .nyxus-desktop-dot { background-color: #FFFFFF; }

.nyxus-desktop-icon-label {
    color: #F3EEF2;
    font-size: 11px;
    font-weight: 500;
    text-shadow: 0 0 5px rgba(5, 4, 7, 0.95), 0 1px 2px rgba(5, 4, 7, 0.90);
    padding: 1px 4px;
    background: none;
    border-radius: 7px;
    box-shadow: none;
    transition: background-color 220ms ease, box-shadow 220ms ease;
}
.nyxus-desktop-icon:hover .nyxus-desktop-icon-label {
    background-color: rgba(0, 0, 0, 0.70);
    box-shadow: 0 0 8px 3px rgba(0, 0, 0, 0.70);
}
.nyxus-desktop-icon.selected .nyxus-desktop-icon-label {
    color: #FFFFFF;
    background-color: #000000;
    box-shadow: 0 0 9px 4px #000000;
    text-shadow: none;
}
/* the rename field and the rubber band, in the same language (the base sheet's cyan/magenta is the old look) */
.nyxus-desktop-icon-rename {
    background-color: #050407;
    background-image: none;
    color: #FFFFFF;
    border: none;
    border-radius: 7px;
    box-shadow: 0 0 9px 3px rgba(5, 4, 7, 0.95);
}
.nyxus-desktop-icon-rename:focus-within { outline: 1.5px solid #FFFFFF; outline-offset: -1px; }
.nyxus-desktop-drop {
    background-color: #000000;
    border-radius: 14px;
    border: none;
    box-shadow: 0 0 18px 8px rgba(0, 0, 0, 0.80);
}
.nyxus-desktop-marquee {
    background: rgba(5, 4, 7, 0.55);
    border: none;
    border-radius: 6px;
    box-shadow: 0 0 12px 3px rgba(5, 4, 7, 0.55);
}
"""

# richglass-1212 (the owner 12-12: no boxes or shapes in the black, the glass tone = dark rich plum). Laid ON TOP of the bleed
# sheet while settings key `glass_rich` is on (default false, matching Prefs.qml T-0180; false = the icons exactly as before). At rest an icon is its
# glyph and its name on the wallpaper, no tile and no shade; under the pointer and selected it is a plum lift, a step over the shell's so it shows on the wallpaper's own plum.
DESK_ICON_CSS_RICH = b"""
.nyxus-desktop-icon image.is-glyph { background-color: transparent; box-shadow: none; }
.nyxus-desktop-icon image.is-thumb { box-shadow: none; }
.nyxus-desktop-icon:hover image.is-glyph,
.nyxus-desktop-icon.selected image.is-glyph { background-color: #260C1D; box-shadow: 0 0 10px 4px rgba(38, 12, 29, 0.90); }
.nyxus-desktop-icon:hover image.is-thumb,
.nyxus-desktop-icon.selected image.is-thumb { box-shadow: 0 0 10px 4px rgba(38, 12, 29, 0.90); }
.nyxus-desktop-icon:hover .nyxus-desktop-icon-label,
.nyxus-desktop-icon.selected .nyxus-desktop-icon-label { background-color: #260C1D; box-shadow: 0 0 7px 3px rgba(38, 12, 29, 0.90); }
.nyxus-desktop-icon-rename { background-color: #260C1D; box-shadow: 0 0 9px 3px rgba(38, 12, 29, 0.95); }
.nyxus-desktop-drop { background-color: #260C1D; box-shadow: 0 0 14px 6px rgba(38, 12, 29, 0.80); }
.nyxus-desktop-marquee { background: rgba(38, 12, 29, 0.60); box-shadow: 0 0 10px 3px rgba(38, 12, 29, 0.60); }
"""

# glass_tone (12-12 1:20 AM, the owner: "i dont wanna see that grey stuff coming through"): COLOUR only, same tiles and
# shapes. The Jet tile #0E0C11 is blue-grey and read as a grey box on the darker plum glass: the plum's own darkest hue.
DESK_ICON_CSS_TONE = b"""
.nyxus-desktop-icon image.is-glyph { background-color: #080207; box-shadow: 0 0 14px 5px rgba(0, 0, 0, 0.90); }
.nyxus-desktop-icon image.is-thumb { box-shadow: 0 0 14px 5px rgba(0, 0, 0, 0.85); }
"""

CSS = b"""
.nyxus-desktop-icons { background: transparent; }

/* -- the desktop icon wears NYXUS GLASS ------------------------------------ *
 * The owner: "apply the glass look like on the bottom bar". This surface was
 * the last one in the build not speaking the material at all -- a flat rounded
 * rect with a single tinted wash on hover, which is the "worse than basic" the
 * widgets were called out for before `WIP-128` fixed them.
 *
 * These are the same four cues as `shell/GlassEdge.qml` and the same CSS idiom
 * as `etc/skel/.config/gtk-4.0/gtk.css` -- layered background-images sized and
 * positioned per layer, first listed painting on top:
 *
 *   the Crown  a 1 px hairline of the sweep along the top edge
 *   the Lip    a 3 px TINTED band under it -- the pane seen edge-on, the one
 *              cue that gives a surface thickness
 *   the Sheen  light lying on the upper face
 *   the Glaze  light standing IN the pane, brightest where it enters
 *
 * TWO deliberate departures from the full-pane recipe, both from the spec:
 *
 * 1. A RESTING ICON WEARS NOTHING. `WIP-128` sec.11: glass marks what is live or
 *    actionable. A desktop is wallpaper with icons on it -- dressing forty
 *    resting tiles in glass makes a grid of boxes, not a desktop, and it would
 *    hide the wallpaper this build is built around. The material arrives on
 *    hover and stays for selection, so the glass IS the affordance.
 *
 * 2. THE SHEEN IS 14 px, NOT 30. GlassEdge documents `edging` for exactly this:
 *    a chip is a chip of the same glass, not another slab. The Crown and Lip
 *    are fixed at 1 px and 3 px because they describe an EDGE and an edge does
 *    not scale, but the Sheen is a fraction of the face and an icon's face is a
 *    fraction of a panel's. 30 px of sheen on a ~90 px tile is a lit tile.
 *
 * The body stays light (0.30 hover / 0.42 selected) rather than the 0.66 a full
 * pane carries. sec.4.4: a body heavy enough to hide the wallpaper is not glass --
 * and on the desktop specifically, the wallpaper is the point. */
.nyxus-desktop-icon.dragging {
    opacity: 0.55;
}
/* The rename field was a WHITE box with near-black text -- stock Adwaita, and
 * the one material sec.3.5 says this palette does not contain. On a near-black
 * desktop it read as a hole punched in the wallpaper. It is a text field the
 * user is actively typing into, so by sec.11 it is exactly the kind of live
 * surface that SHOULD carry the material: the pane body plus the Crown, at
 * entry scale. */
.nyxus-desktop-icon-rename {
    min-height: 22px;
    padding: 1px 4px;
    background-color: rgba(5, 4, 7, 0.82);
    background-image:
        linear-gradient(to right,
            rgba(255, 255, 255, 0.60)   0%,
            rgba(255, 255, 255, 0.10)  56%,
            rgba(157,  58, 111, 0.85) 100%);
    background-size: 100% 1px;
    background-position: 0 0;
    background-repeat: no-repeat;
    color: #f4f1f6;
    border: 1px solid rgba(157, 58, 111, 0.55);
    border-radius: 4px;
    font-size: 11px;
}
.nyxus-desktop-marquee {
    background: rgba(112, 24, 72, 0.22);
    border: 1px solid rgba(244, 241, 246, 0.60);
    border-radius: 2px;
}
"""


class DesktopApp(Gtk.Application):
    def __init__(self) -> None:
        super().__init__(
            application_id="com.nyxus.desktop",
            flags=Gio.ApplicationFlags.DEFAULT_FLAGS,
        )
        self.windows_by_monitor: dict[str, DesktopSurface] = {}
        self.cfg: dict = load_config()
        # single shared filesystem watcher (no per-monitor duplication)
        self._desktop_monitor: Optional[Gio.FileMonitor] = None
        self._refresh_pending = False
        self._refresh_source_id: int = 0
        self._ice: list[Gtk.Window] = []
        # names on the desktop as of the last scan, to notice a NEW item (Undo > moves it to the Trash)
        self._known: Optional[set] = None
        self._expected: set = set()
        global _APP
        _APP = self

    def expect(self, path: Path) -> None:
        """A change the desktop made itself (rename, trash, undo): not a 'new item'."""
        self._expected.add(path.name)

    def _scan_new(self) -> None:
        try:
            now = {p.name: p for p in DESKTOP_DIR.iterdir() if not p.name.startswith(".")}
        except Exception:
            return
        if self._known is None:
            self._known = set(now)
            return
        fresh = [n for n in now if n not in self._known and n not in self._expected]
        self._known = set(now)
        self._expected.clear()
        made = []
        t = time.time()
        for n in fresh:
            p = now[n]
            try:
                st = p.lstat()
                if n.endswith((".part", ".crdownload", ".tmp")) or t - st.st_mtime > 5:
                    continue
                if p.is_dir() or st.st_size <= 65536:
                    made.append(str(p))
            except Exception:
                continue
        if made:
            names = Path(made[0]).name + (f" and {len(made) - 1} more" if len(made) > 1 else "")
            undo_push("create", f"Undo new {names}", {"paths": made})

    def view_command(self, key: str, value: str) -> bool:
        """VIEW <key> <value>: icon_size small|medium|large · sort name|kind|mtime|size · auto_arrange on|off|toggle
        · hide_icons on|off|toggle · snap_to_grid on|off|toggle · align · refresh. Changes are kept for Undo."""
        st = read_state()
        before = {k: st.get(k) for k in ("icon_size", "sort", "auto_arrange", "hide_icons", "snap_to_grid", "positions")}
        label = None
        def flag(cur):
            return (not cur) if value in ("toggle", "") else value in ("on", "true", "1")
        if key == "icon_size" and value in ICON_SIZES:
            st["icon_size"] = value; label = "Undo icon size"
        elif key == "sort" and value in ("name", "kind", "mtime", "size"):
            st["sort"] = value; st.pop("positions", None); label = "Undo sort"
        elif key == "auto_arrange":
            st["auto_arrange"] = flag(st.get("auto_arrange") is True)
            if st["auto_arrange"]:
                st.pop("positions", None)
            label = "Undo auto-arrange"
        elif key == "hide_icons":
            st["hide_icons"] = flag(st.get("hide_icons") is True); label = "Undo show/hide icons"
        elif key == "snap_to_grid":
            st["snap_to_grid"] = flag(st.get("snap_to_grid", True) is True); label = "Undo grid setting"
        elif key == "align":
            if st.get("auto_arrange") is True or st.get("hide_icons") is True:
                return True
            GLib.idle_add(self._align_all, before)
            return True
        elif key == "refresh":
            GLib.idle_add(self.refresh_all)
            return True
        else:
            return False
        write_state(st)
        undo_push("state", label, {"before": before})
        GLib.idle_add(self.refresh_all)
        return True

    def _align_all(self, before: dict) -> bool:
        for win in self.windows_by_monitor.values():
            win.align_icons()
        undo_push("state", "Undo align to grid", {"before": before})
        return False

    def undo_last(self) -> bool:
        items = undo_load()
        if not items:
            return False
        it = items.pop()
        undo_save(items)
        kind, d = it.get("kind"), it.get("data", {})
        try:
            if kind == "move":
                st = read_state(); pos = st.get("positions", {})
                if d.get("old"):
                    pos[d["path"]] = d["old"]
                else:
                    pos.pop(d["path"], None)
                st["positions"] = pos; write_state(st)
            elif kind == "moves":          # one drag of several icons: all of them go back
                st = read_state(); pos = st.get("positions", {})
                for it2 in d.get("items", []):
                    if it2.get("old"):
                        pos[it2["path"]] = it2["old"]
                    else:
                        pos.pop(it2["path"], None)
                st["positions"] = pos; write_state(st)
            elif kind == "rename":
                old, new = Path(d["old"]), Path(d["new"])
                if new.exists() and not old.exists():
                    new.rename(old)
                    self.expect(old)
                    st = read_state(); pos = st.get("positions", {})
                    if str(new) in pos:
                        pos[str(old)] = pos.pop(str(new)); st["positions"] = pos; write_state(st)
            elif kind == "trash":
                for p in d.get("paths", []):
                    self.expect(Path(p))
                    trash_restore(Path(p))
            elif kind == "create":
                for p in d.get("paths", []):
                    if Path(p).exists():
                        self.expect(Path(p))
                        subprocess.run(["gio", "trash", "--", p], check=False)
            elif kind == "state":
                st = read_state()
                for k, v in d.get("before", {}).items():
                    if v is None:
                        st.pop(k, None)
                    else:
                        st[k] = v
                write_state(st)
        except Exception as e:
            log.warning("undo %s failed: %s", kind, e)
        self.refresh_all()
        return False

    def do_startup(self) -> None:  # type: ignore[override]
        Gtk.Application.do_startup(self)
        try:
            install_icon_theme_guard(Gdk.Display.get_default())
        except Exception as e:                  # never block startup on this
            log.warning("icon theme guard not installed: %s", e)
        provider = Gtk.CssProvider()
        provider.load_from_data(bg_css(self.cfg) + CSS)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
        )
        # 12-09: the icon plates + platinum glyphs sit above the user's gtk.css (image { color } at USER 800)
        self._icon_providers: list = []
        self.apply_icon_css()
        # theme_bleed lives in settings.json: follow it live (the one-step undo needs no restart)
        try:
            self._settings_mon = Gio.File.new_for_path(str(CFG_DIR / "settings.json")).monitor_file(
                Gio.FileMonitorFlags.NONE, None)
            self._settings_mon.connect("changed", lambda *_: GLib.timeout_add(300, self._on_settings_changed))
        except Exception as e:
            log.warning("settings watch not installed: %s", e)

    def apply_icon_css(self) -> None:
        """Load the icon stylesheet for the current theme_bleed: DESK_ICON_CSS (the old look, unchanged, the one
        provider exactly as before) when it is off, DESK_ICON_CSS_BLEED (self-contained) when it is on."""
        global BLEED, RICH, TONE, WHITE
        BLEED = theme_bleed_on()
        RICH = glass_rich_on()
        TONE = glass_tone_on()
        WHITE = white_icons_on()
        disp = Gdk.Display.get_default()
        for prov in getattr(self, "_icon_providers", []):
            try:
                Gtk.StyleContext.remove_provider_for_display(disp, prov)
            except Exception:
                pass
        self._icon_providers = []
        for i, data in enumerate(((DESK_ICON_CSS_BLEED + DESK_ICON_CSS_RICH,) if RICH else (DESK_ICON_CSS_BLEED + DESK_ICON_CSS_TONE,) if TONE else (DESK_ICON_CSS_BLEED,)) if BLEED else (DESK_ICON_CSS,)):
            prov = Gtk.CssProvider()
            prov.load_from_data(data)
            Gtk.StyleContext.add_provider_for_display(
                disp, prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 10 + i)
            self._icon_providers.append(prov)
        log.info("icon css: theme_bleed=%s (%d sheet%s)", BLEED, len(self._icon_providers),
                 "" if len(self._icon_providers) == 1 else "s")

    def _on_settings_changed(self) -> bool:
        if theme_bleed_on() != BLEED or glass_rich_on() != RICH or glass_tone_on() != TONE or white_icons_on() != WHITE:
            self.apply_icon_css()
            self.refresh_all()
        return False

    def do_activate(self) -> None:  # type: ignore[override]
        display = Gdk.Display.get_default()
        if display is None:
            log.error("no Gdk display; bailing")
            return
        self._spawn_for_all_monitors(display)
        # hot-plug
        monitors = display.get_monitors()
        monitors.connect("items-changed", self._on_monitors_changed, display)
        # one shared filesystem watcher for ~/Desktop, fans out to surfaces
        self._start_desktop_watch()
        self._scan_new()          # what is on the desktop now, so a later new item is noticed (Undo)
        # ipc
        IPCServer(self).start()
        # keep this surface above later background-layer surfaces
        self._raise_source_id: int = 0
        threading.Thread(target=self._watch_background_layers,
                         name="hypr-layer-watch", daemon=True).start()
        GLib.timeout_add(1500, self._raise_if_covered)

    # -- background-layer stacking --
    # This window lives on the BACKGROUND layer (see _build_layer) so the
    # widget chips on BOTTOM keep their clicks. Within one layer the
    # compositor stacks by map order, and the "starts after the wallpaper"
    # assumption does not hold: Quickshell's opaque LiveWall
    # (nyxus-livewall) and its Headliner/Starlight surfaces map whenever the
    # QML finishes loading, usually after this process's fixed `sleep 2`, and
    # whenever the living wallpaper is toggled back on. They then covered the
    # desktop entirely: no icons (the live stick's Install icon included), on
    # a fresh install and on the owner's machine alike. This surface is
    # transparent apart from its icons, so the fix is to be the TOP surface
    # of the background layer: watch Hyprland's openlayer events and re-map
    # whenever another surface lands above it.
    def _watch_background_layers(self) -> None:
        sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
        rt = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
        path = os.path.join(rt, "hypr", sig, ".socket2.sock")
        while True:
            try:
                with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
                    s.connect(path)
                    buf = b""
                    while True:
                        chunk = s.recv(4096)
                        if not chunk:
                            break
                        buf += chunk
                        *lines, buf = buf.split(b"\n")
                        for ln in lines:
                            if ln.startswith(b"openlayer>>") and \
                                    ln[len(b"openlayer>>"):] != b"nyxus-desktop":
                                GLib.idle_add(self._schedule_raise)
                            if ln.startswith((b"openlayer>>", b"closelayer>>")):
                                GLib.idle_add(self._schedule_relayout)
            except Exception as e:
                log.debug("layer watch: %s", e)
            time.sleep(5)

    def _schedule_relayout(self) -> bool:
        """The bar or the widget column came or went: after a moment, lay the icons out again if the area changed."""
        if getattr(self, "_relayout_id", 0):
            GLib.source_remove(self._relayout_id)
        def run() -> bool:
            self._relayout_id = 0
            for win in list(self.windows_by_monitor.values()):
                win.relayout_if_changed()
            return False
        self._relayout_id = GLib.timeout_add(700, run)
        return False

    def _schedule_raise(self) -> bool:
        if self._raise_source_id:
            GLib.source_remove(self._raise_source_id)
        self._raise_source_id = GLib.timeout_add(400, self._raise_if_covered)
        return False

    def _raise_if_covered(self) -> bool:
        self._raise_source_id = 0
        try:
            out = subprocess.run(["hyprctl", "-j", "layers"], capture_output=True,
                                 text=True, timeout=3).stdout
            data = json.loads(out or "{}")
        except Exception as e:
            log.debug("hyprctl layers: %s", e)
            return False
        for key, win in list(self.windows_by_monitor.items()):
            bg = ((data.get(key) or {}).get("levels") or {}).get("0") or []
            names = [l.get("namespace", "") for l in bg]
            if "nyxus-desktop" not in names:
                continue
            if names[-1] != "nyxus-desktop":
                above = names[names.index("nyxus-desktop") + 1:]
                log.info("re-mapping desktop on %s above %s", key, above)
                try:
                    win.set_visible(False)
                    win.set_visible(True)
                except Exception as e:
                    log.warning("re-map failed on %s: %s", key, e)
        return False

    def _start_desktop_watch(self) -> None:
        try:
            DESKTOP_DIR.mkdir(parents=True, exist_ok=True)
            gfile = Gio.File.new_for_path(str(DESKTOP_DIR))
            self._desktop_monitor = gfile.monitor_directory(
                Gio.FileMonitorFlags.WATCH_MOVES, None)
            self._desktop_monitor.connect(
                "changed", self._on_desktop_changed)
            log.info("watching %s", DESKTOP_DIR)
        except Exception as e:
            log.warning("desktop watcher failed: %s", e)

    def _on_desktop_changed(self, monitor, gfile, other,
                            event_type) -> None:
        # debounce: coalesce bursts (cp -r, mv, etc.) into one refresh.
        # Cancel any pending source so we restart the 150ms window.
        if self._refresh_source_id:
            try:
                GLib.source_remove(self._refresh_source_id)
            except Exception:
                pass
            self._refresh_source_id = 0
        self._refresh_source_id = GLib.timeout_add(
            150, self._do_debounced_refresh)

    def _do_debounced_refresh(self) -> bool:
        self._refresh_source_id = 0
        self._scan_new()
        for win in self.windows_by_monitor.values():
            try:
                win.refresh_icons()
            except Exception as e:
                log.warning("refresh failed on %s: %s",
                            win.monitor.get_connector(), e)
        return False  # one-shot

    # -- monitors --
    def _spawn_for_all_monitors(self, display: Gdk.Display) -> None:
        monitors = display.get_monitors()
        for i in range(monitors.get_n_items()):
            monitor = monitors.get_item(i)
            if monitor is None:
                continue
            self._spawn_for_monitor(monitor)

    def _spawn_for_monitor(self, monitor: Gdk.Monitor) -> None:
        key = monitor.get_connector() or f"mon{id(monitor)}"
        if key in self.windows_by_monitor:
            return
        win = DesktopSurface(self, monitor, dict(self.cfg))
        win.present()
        self.windows_by_monitor[key] = win
        log.info("desktop spawned on %s", key)

    def _on_monitors_changed(
        self,
        monitors,
        position: int,
        removed: int,
        added: int,
        display: Gdk.Display,
    ) -> None:
        # rebuild known set
        present = set()
        for i in range(monitors.get_n_items()):
            mon = monitors.get_item(i)
            if mon is None:
                continue
            key = mon.get_connector() or f"mon{id(mon)}"
            present.add(key)
            if key not in self.windows_by_monitor:
                self._spawn_for_monitor(mon)
        # close stale
        for key in list(self.windows_by_monitor.keys()):
            if key not in present:
                self.windows_by_monitor[key].close()
                del self.windows_by_monitor[key]
                log.info("desktop closed on %s (unplugged)", key)

    # -- public hooks for IPC --
    def set_wallpaper_all(self, path: str) -> bool:
        self.cfg["wallpaper"] = path
        save_config(self.cfg)
        for win in self.windows_by_monitor.values():
            win.set_wallpaper(path)
        return False  # one-shot idle

    def reload_config(self) -> bool:
        self.cfg = load_config()
        for win in self.windows_by_monitor.values():
            win.set_wallpaper(self.cfg["wallpaper"])
        return False

    def clear_selection_all(self) -> bool:
        for win in self.windows_by_monitor.values():
            win._clear_selection()
        return False

    def open_icon(self, path: str) -> bool:
        """Open the icon with this path. Only what is on the desktop right now: this is not a way to run anything else."""
        for win in self.windows_by_monitor.values():
            for ico in win.icons:
                if str(ico.entry.path) == path:
                    win._open_entry(ico.entry)
                    return False
        log.info("open: %s is not on the desktop", path)
        return False

    def refresh_all(self) -> bool:
        # Reload wallpaper config + repopulate every surface's icons
        self.cfg = load_config()
        for win in self.windows_by_monitor.values():
            try:
                win.set_wallpaper(self.cfg["wallpaper"])
                win.refresh_icons()
            except Exception as e:
                log.warning("refresh_all on %s: %s",
                            win.monitor.get_connector(), e)
        return False

    def show_recents(self) -> bool:
        win = IceRecents(self)
        self._ice.append(win)
        win.connect("close-request", lambda w: self._ice.remove(w)
                    if w in self._ice else None)
        win.present()
        return False

    def show_usb(self) -> bool:
        win = IceUsb(self)
        self._ice.append(win)
        win.connect("close-request", lambda w: self._ice.remove(w)
                    if w in self._ice else None)
        win.present()
        return False


def write_desktop_shortcut(exec_line: str, name: str = "", icon: str = "") -> tuple[bool, str]:
    """Drop a trusted .desktop on ~/Desktop. Does not start GTK. (True, its path) or (False, why not): it never raises.
    Name and icon are plain text. The command comes as it stands in an entry (Tasks.openEntry has already doubled its
    backslashes), so an escape stays one and only a backslash that begins none is doubled. Whatever is passed, it is
    one value each: a line break can not begin a new line of the entry (T-0141, PRP-0336).
    An entry is UTF-8. A name with other bytes gets a mark in their place; a command with them would start something
    else than was asked for, so there is no shortcut then."""
    import os, re                                    # noqa: E401  (with the function: its tests take it out of this file)

    def text(s: str) -> str:
        return re.sub(r"[\x00-\x1f\x7f]+", " ", s).strip().replace("\\", "\\\\")

    def command(s: str) -> str:
        s = re.sub(r"\\([sntr\\]?)", lambda m: m[0] if m[1] else "\\\\", s)
        return s.replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")

    no_text = re.compile("[\ud800-\udfff]+")        # how Python holds bytes that are no UTF-8
    exec_line = (exec_line or "").strip()
    if not exec_line:
        return False, "no exec"
    if "\0" in exec_line or no_text.search(exec_line):
        return False, "the command has characters that can not be kept in a shortcut"
    label = no_text.sub("\ufffd", (name or "").strip() or exec_line.split("/")[-1].strip() or "App")
    icon = "" if no_text.search(icon or "") else (icon or "")
    safe = "".join(c if c.isalnum() or c in "-_ " else "-" for c in label).strip() or "app"
    body = (
        "[Desktop Entry]\n"
        "Type=Application\n"
        f"Name={text(label)}\n"
        f"Exec={command(exec_line)}\n"
        f"Icon={text(icon) or 'application-x-executable'}\n"
        "Terminal=false\n"
        "StartupNotify=true\n"
    ).encode("utf-8")
    dest = None
    try:
        DESKTOP_DIR.mkdir(parents=True, exist_ok=True)
        # The file name has a limit in BYTES (255, less on an encrypted home); "-12" and ".desktop" must fit too.
        room = max(16, os.pathconf(DESKTOP_DIR, "PC_NAME_MAX") - len("-99999.desktop"))
        safe = safe.encode("utf-8")[:room].decode("utf-8", "ignore").rstrip() or "app"
        n = 1
        while True:
            cand = DESKTOP_DIR / (f"{safe}.desktop" if n == 1 else f"{safe}-{n}.desktop")
            try:
                # O_EXCL: only ever a new file. A link of that name, also one that leads nowhere, is a name taken.
                fd = os.open(cand, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC, 0o666)
                break
            except FileExistsError:
                n += 1
        dest = cand
        with os.fdopen(fd, "wb") as fh:
            fh.write(body)
            fh.flush()
            try:
                os.fchmod(fh.fileno(), os.fstat(fh.fileno()).st_mode & 0o777 | 0o111)
            except OSError:
                pass
    except OSError as e:
        if dest is not None:                         # a full disk: no half an entry stays behind
            try:
                dest.unlink()
            except OSError:
                pass
        log.warning("desktop shortcut failed: %s", e.strerror)
        return False, f"the shortcut could not be written ({e.strerror})"
    try:
        subprocess.run(
            ["gio", "set", str(dest), "metadata::trusted", "true"],
            check=False, timeout=2,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    except Exception:
        pass
    log.info("desktop shortcut %s -> %s", dest.name, exec_line)
    return True, str(dest)


def ipc_send(cmd: str) -> bool:
    if not SOCK_PATH.exists():
        return False
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(1.5)
        s.connect(str(SOCK_PATH))
        s.sendall((cmd.strip() + "\n").encode())
        s.recv(256)
        s.close()
        return True
    except Exception as e:
        log.warning("ipc send failed: %s", e)
        return False


def add_shortcut_cli(args: list[str]) -> int:
    exec_line = args[0] if args else ""
    name = args[1] if len(args) > 1 else ""
    icon = args[2] if len(args) > 2 else ""
    ok, msg = write_desktop_shortcut(exec_line, name, icon)
    if not ok:
        sys.stderr.write(f"nyxus-desktop: {msg}\n")
        try:                                     # the menu that asked does not read this
            _spawn(["notify-send", "-a", "Desktop", "No shortcut was made", msg[:1].upper() + msg[1:] + "."])
        except OSError:
            pass
        return 1
    if not ipc_send("REFRESH"):
        log.warning("shortcut written; desktop not listening for refresh")
    print(msg)
    return 0


def _ice_only(kind: str) -> int:
    """Standalone ice pane when the desktop socket is not listening."""
    app = Gtk.Application(
        application_id=f"com.nyxus.desktop.ice.{kind}",
        flags=Gio.ApplicationFlags.NON_UNIQUE,
    )

    def activate(_a) -> None:
        win = IceRecents(app) if kind == "recents" else IceUsb(app)
        win.present()

    app.connect("activate", activate)
    return app.run([sys.argv[0]])


def _opened_by(path):
    """The icon that this shortcut opens (its Exec is `nyxus-desktop --open ...`), or None for every other file."""
    try:
        kf = GLib.KeyFile()
        kf.load_from_file(str(path), GLib.KeyFileFlags.NONE)
        argv = GLib.shell_parse_argv(kf.get_string("Desktop Entry", "Exec"))[1]
    except GLib.Error:
        return None
    if len(argv) < 3 or os.path.basename(argv[0]) != "nyxus-desktop" or argv[1] != "--open":
        return None
    return Path(unquote(argv[2][7:]) if argv[2].startswith("file://") else argv[2])


def _goes_in_circles(path) -> bool:
    """A shortcut renamed to the name it opens would start itself for ever."""
    seen = set()
    while path is not None:
        real = os.path.realpath(path)
        if real in seen:
            return True
        seen.add(real)
        path = _opened_by(path)
    return False


def open_cli(args: list) -> int:
    """`nyxus-desktop --open PATH`: what a double-click on that icon does (the right-click menu's Open)."""
    arg = args[0] if args else ""
    path = Path(unquote(arg[7:]) if arg.startswith("file://") else arg) if arg else None
    if path is None or not path.exists():
        print("nyxus-desktop: nothing to open", file=sys.stderr)
        return 1
    if _goes_in_circles(path):
        print("nyxus-desktop: this shortcut only opens itself", file=sys.stderr)
        return 1
    return 0 if DesktopEntry(path.absolute()).launch() else 1


def main() -> int:
    if len(sys.argv) >= 2 and sys.argv[1] == "--open":
        return open_cli(sys.argv[2:])
    if len(sys.argv) >= 2 and sys.argv[1] == "--paste":
        return paste_cli(sys.argv[2:])
    if len(sys.argv) >= 2 and sys.argv[1] == "--drop":
        return drop_cli(sys.argv[2:])
    if len(sys.argv) >= 2 and sys.argv[1] == "--add-shortcut":
        return add_shortcut_cli(sys.argv[2:])
    if len(sys.argv) >= 2 and sys.argv[1] in ("recents", "usb"):
        return _ice_only(sys.argv[1])
    app = DesktopApp()
    try:
        return app.run(sys.argv)
    except KeyboardInterrupt:
        return 0


if __name__ == "__main__":
    sys.exit(main())
