#!/usr/bin/env python3
"""
NYXUS Updater — pacman + AUR + flatpak system update GUI.

Single window. Lists pending updates from every backend, lets the user
review individual packages, runs `pacman -Syu` (and AUR/flatpak peers)
through pkexec and streams the live transaction into a native output
window — never a terminal (the owner's no-terminal rule; WIP-255).
Logs every run to ~/.cache/nyxus/updater.log + a shareable transcript
at ~/.cache/nyxus/updater-last.txt.

Launch:
    nyxus-updater                 # GUI
    nyxus-updater --check         # exit 0 if no updates, 10 if any (for tray)
    nyxus-updater --count         # print count of pending updates

Hyprland keybind: Super+Ctrl+U
"""
from __future__ import annotations

import json
import logging
import logging.handlers
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Optional

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
# ── GALAXY chrome: the shared NYXUS look on every window ──
# Must be imported BEFORE gi.repository — nyxus_chrome installs CHROME_CSS
# through a Gtk import hook, so importing Gtk first misses it. This app
# was one of 16 that never did, which is why it rendered in stock
# Adwaita grey while the rest of the desktop was galaxy glass.
try:
    import nyxus_chrome  # noqa: F401
    if nyxus_chrome is None:
        raise ImportError("nyxus_chrome")
except Exception as _nyx_chrome_err:  # pragma: no cover - cosmetic only
    import logging as _l
    _l.getLogger("nyxus").debug("nyxus_chrome unavailable: %s", _nyx_chrome_err)
# ─────────────────────────────────────────────────────────────────────────
from gi.repository import Adw, Gdk, GLib, Gtk  # noqa: E402

HOME = Path(os.path.expanduser("~"))
CACHE = HOME / ".cache" / "nyxus"
CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "updater.log"
TRANSCRIPT = CACHE / "updater-last.txt"
# TRK-3872 — the "last checked" record. Cache, not config: it is derived
# state, and losing it costs one re-check rather than a setting.
STATE_FILE = CACHE / "updater-state.json"

log = logging.getLogger("nyxus_updater")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=512_000,
                                          backupCount=3)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)


def root_owned(cmd: str) -> Optional[str]:
    """Absolute path of `cmd` in a root-only system folder, or None (audit S-1).

    Anything that will run as root (or that asks for root itself) is named by a
    path only root can change; never a PATH lookup, whose first entry is the
    user-writable ~/.local/bin."""
    for d in ("/usr/local/sbin", "/usr/local/bin", "/usr/bin", "/usr/sbin"):
        p = os.path.join(d, cmd)
        try:
            st, dst = os.stat(p), os.stat(d)
        except OSError:
            continue
        if (st.st_uid == 0 and dst.st_uid == 0 and os.access(p, os.X_OK)
                and not (st.st_mode & 0o022) and not (dst.st_mode & 0o022)):
            return p
    return None


def have(cmd: str) -> Optional[str]:
    return shutil.which(cmd)


AUR_HELPER = have("paru") or have("yay")
HAS_FLATPAK = bool(have("flatpak"))
HAS_CHECKUPDATES = bool(have("checkupdates"))
HAS_PACMAN = bool(have("pacman"))


# ---------- persisted state (atomic, degrades to nothing) ----------
def load_state() -> dict:
    """Never raises. A corrupt or missing state file means 'never checked'."""
    try:
        return json.loads(STATE_FILE.read_text())
    except Exception:
        return {}


def save_state(data: dict) -> None:
    """Atomic write — a half-written state file must never be readable.

    Same shape as nyxus_calendar.save_settings: temp beside the target in
    the same filesystem, then os.replace, which is atomic on Linux.
    """
    try:
        tmp = STATE_FILE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(data, indent=2))
        os.replace(tmp, STATE_FILE)
    except Exception as e:
        log.warning("state write: %s", e)


def human_size(kib: float) -> str:
    """KiB -> a short human string. The unit is stated, always."""
    if kib <= 0:
        return "0 KiB"
    if kib < 1024:
        return f"{kib:.0f} KiB"
    if kib < 1024 * 1024:
        return f"{kib / 1024:.1f} MiB"
    return f"{kib / (1024 * 1024):.2f} GiB"


def human_ago(ts: float) -> str:
    d = max(0.0, time.time() - ts)
    if d < 90:
        return "just now"
    if d < 3600:
        return f"{int(d // 60)} min ago"
    if d < 86400:
        h = int(d // 3600)
        return f"{h} hour{'s' if h != 1 else ''} ago"
    dd = int(d // 86400)
    return f"{dd} day{'s' if dd != 1 else ''} ago"


# ---------- model ----------
@dataclass
class Update:
    name: str
    cur: str
    new: str
    repo: str   # "official" | "AUR" | "flatpak"
    # Filled in lazily by `package_detail()` when a row is expanded, so a
    # 300-package list costs three subprocesses instead of three hundred.
    detail: dict = field(default_factory=dict)


def _run_capture(cmd: list[str], timeout: int = 30) -> tuple[int, str, str]:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True,
                             timeout=timeout, check=False)
        return res.returncode, res.stdout, res.stderr
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]}: timeout"
    except Exception as e:
        return 1, "", str(e)


class UpdateCheckError(RuntimeError):
    """Raised when an update backend fails so the caller never reports 'up to date'."""


def _err_detail(out: str, err: str) -> str:
    for text in (err, out):
        s = (text or "").strip()
        if s:
            return s.splitlines()[0]
    return ""


def fetch_official() -> list[Update]:
    if not HAS_CHECKUPDATES:
        return []
    rc, out, err = _run_capture(["checkupdates"], timeout=60)
    if rc == 2:  # 2 = no updates
        return []
    if rc != 0:
        detail = _err_detail(out, err)
        raise UpdateCheckError(
            f"Official repository check failed (exit {rc})"
            + (f": {detail}" if detail else ""))
    out_list: list[Update] = []
    for line in out.splitlines():
        # format: name cur -> new
        parts = line.split()
        if len(parts) >= 4 and parts[2] == "->":
            out_list.append(Update(parts[0], parts[1], parts[3], "official"))
    return out_list


def fetch_aur() -> list[Update]:
    if not AUR_HELPER:
        return []
    rc, out, err = _run_capture([AUR_HELPER, "-Qua"], timeout=60)
    if rc == 1 and not (out or "").strip() and not (err or "").strip():
        # paru / yay -Qua exits 1 with no output when no AUR updates exist.
        return []
    if rc != 0:
        detail = _err_detail(out, err)
        raise UpdateCheckError(
            f"AUR check failed (exit {rc})"
            + (f": {detail}" if detail else ""))
    res: list[Update] = []
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[2] == "->":
            res.append(Update(parts[0], parts[1], parts[3], "AUR"))
    return res


def fetch_flatpak() -> list[Update]:
    if not HAS_FLATPAK:
        return []
    rc, out, err = _run_capture(
        ["flatpak", "remote-ls", "--updates",
         "--columns=application,version"],
        timeout=60)
    if rc != 0:
        detail = _err_detail(out, err)
        raise UpdateCheckError(
            f"Flatpak check failed (exit {rc})"
            + (f": {detail}" if detail else ""))
    res: list[Update] = []
    for line in out.splitlines():
        parts = line.split(maxsplit=1)
        if len(parts) >= 1:
            name = parts[0]
            new = parts[1] if len(parts) > 1 else "?"
            res.append(Update(name, "?", new, "flatpak"))
    return res


def fetch_all_checked() -> tuple[list[Update], list[str]]:
    """Query every enabled update backend and return (updates, errors).

    Backend failures are collected honestly instead of being swallowed into [],
    so callers never mistake a failed check for an up-to-date system.
    """
    out: list[Update] = []
    errors: list[str] = []
    for fn in (fetch_official, fetch_aur, fetch_flatpak):
        try:
            out += fn()
        except (UpdateCheckError, OSError) as e:
            log.error("update check error: %s", e)
            errors.append(str(e))
    return out, errors


def fetch_all() -> list[Update]:
    out, errors = fetch_all_checked()
    if errors:
        raise UpdateCheckError("; ".join(errors))
    return out


# ── TRK-3873 · WHAT AM I ABOUT TO DOWNLOAD? ─────────────────────────────────
# `pacman -Si` reads the LOCAL sync database. It is read-only, it touches no
# network and it needs no privilege, which is why it is safe to call from a
# GUI that must never run a transaction by accident. One invocation takes
# every name, so a full summary is one subprocess and not one per package.
_SIZE_RE = re.compile(r"^Download Size\s*:\s*([\d.]+)\s*(\w+)")
_INST_RE = re.compile(r"^Installed Size\s*:\s*([\d.]+)\s*(\w+)")
_UNIT_KIB = {"B": 1 / 1024.0, "KiB": 1.0, "MiB": 1024.0, "GiB": 1024.0 * 1024.0}


def _to_kib(value: str, unit: str) -> float:
    try:
        return float(value) * _UNIT_KIB.get(unit, 0.0)
    except Exception:
        return 0.0


def download_kib(names: list[str]) -> float:
    """Total download size, in KiB, for repo packages. 0.0 when unknown.

    Returns a number whose UNIT IS IN THE NAME — the build's rule about
    quoting a metric without its ruler, applied to a function signature.
    """
    if not HAS_PACMAN or not names:
        return 0.0
    total = 0.0
    for i in range(0, len(names), 200):     # keep the argv sane
        rc, out, _ = _run_capture(
            ["pacman", "-Si"] + names[i:i + 200], timeout=60)
        if rc != 0:
            continue
        for line in out.splitlines():
            m = _SIZE_RE.match(line)
            if m:
                total += _to_kib(m.group(1), m.group(2))
    return total


def package_detail(name: str, repo: str) -> dict:
    """Description / repo / sizes for ONE package. Read-only, no network."""
    out_d: dict = {}
    if repo == "flatpak":
        rc, out, _ = _run_capture(["flatpak", "info", name], timeout=20)
        if rc == 0:
            for line in out.splitlines():
                if ":" in line:
                    k, _, v = line.partition(":")
                    k = k.strip().lower()
                    if k in ("description", "origin", "installed"):
                        out_d[k] = v.strip()
        return out_d
    if not HAS_PACMAN:
        return out_d
    rc, out, _ = _run_capture(["pacman", "-Si", name], timeout=20)
    if rc != 0:
        # AUR packages are not in any sync db; fall back to what is installed.
        rc, out, _ = _run_capture(["pacman", "-Qi", name], timeout=20)
        if rc != 0:
            return out_d
    for line in out.splitlines():
        if line.startswith("Description"):
            out_d["description"] = line.split(":", 1)[1].strip()
        elif line.startswith("Repository"):
            out_d["repository"] = line.split(":", 1)[1].strip()
        elif line.startswith("URL"):
            out_d["url"] = line.split(":", 1)[1].strip()
        else:
            m = _SIZE_RE.match(line)
            if m:
                out_d["download"] = human_size(_to_kib(m.group(1), m.group(2)))
                continue
            m = _INST_RE.match(line)
            if m:
                out_d["installed"] = human_size(_to_kib(m.group(1), m.group(2)))
    return out_d


# ---------- in-app output runner ----------
#
# ★ THE OWNER'S NO-TERMINAL RULE (absolute): a user must be able to do
#   everything from a UI and must never be dropped into a shell.
#
# WIP-255 (2026-08-10). This was `_terminal_run`, and it did exactly what the
# rule forbids: walked alacritty/kitty/foot/wezterm/xterm/konsole, spawned the
# first one it found with `-e sh -c ...`, and ended the payload with
# `echo 'Press Enter to close.'; read _`. Settings had already been converted
# — nyxus_settings.open_terminal's docstring says "Show the result of `cmd`
# INSIDE Settings — never in a terminal" — and gate `item 14` enforces it, but
# it only ever looked at the two Settings trees, so this file sat one directory
# away from a gate that would have failed it. The module docstring advertised
# the violation in its third sentence ("through pkexec in a real terminal") and
# the toast told the user "Update started in terminal."
#
# Output now streams into a native window: same transcript file, same pkexec
# prompt (hyprpolkitagent presents it — see REL-2), no shell in the user's face.
# stdin is closed, so a backend that unexpectedly tries to prompt fails fast
# instead of hanging forever behind a window with no keyboard.
class OutputWindow(Adw.Window):
    """Live output of a privileged command, rendered in-app."""

    def __init__(self, parent: Optional[Gtk.Window], title: str,
                 sh_cmd: str, on_done=None) -> None:
        super().__init__(title=title, modal=False)
        self.set_default_size(760, 520)
        if parent is not None:
            self.set_transient_for(parent)
        self._on_done = on_done
        self._proc: Optional[subprocess.Popen] = None

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        hdr = Adw.HeaderBar()
        hdr.set_title_widget(Adw.WindowTitle(title=title, subtitle="running…"))
        self._hdr_title = hdr.get_title_widget()
        box.append(hdr)

        self._buf = Gtk.TextBuffer()
        tv = Gtk.TextView(buffer=self._buf, editable=False,
                          monospace=True, cursor_visible=False)
        tv.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        tv.set_margin_top(8); tv.set_margin_bottom(8)
        tv.set_margin_start(12); tv.set_margin_end(12)
        self._sw = Gtk.ScrolledWindow(vexpand=True)
        self._sw.set_child(tv)
        box.append(self._sw)

        foot = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        foot.set_margin_top(8); foot.set_margin_bottom(12)
        foot.set_margin_start(12); foot.set_margin_end(12)
        self._spinner = Gtk.Spinner()
        self._spinner.start()
        foot.append(self._spinner)
        self._status = Gtk.Label(label="Working…", xalign=0.0, hexpand=True)
        foot.append(self._status)
        self._btn_close = Gtk.Button(label="Close")
        self._btn_close.set_sensitive(False)
        self._btn_close.connect("clicked", lambda *_: self.close())
        foot.append(self._btn_close)
        box.append(foot)

        self.set_content(box)
        self.connect("close-request", self._on_close_request)
        self._start(sh_cmd)

    # -- lifecycle ------------------------------------------------------
    def _start(self, sh_cmd: str) -> None:
        try:
            self._tf = TRANSCRIPT.open("a", buffering=1)
        except Exception:
            self._tf = None
        try:
            self._proc = subprocess.Popen(
                ["sh", "-c", sh_cmd],
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL, text=True, bufsize=1,
                start_new_session=True)
        except Exception as e:
            self._append(f"failed to start: {e}\n")
            self._finish(-1)
            return
        threading.Thread(target=self._pump, daemon=True).start()

    def _pump(self) -> None:
        assert self._proc is not None and self._proc.stdout is not None
        for line in self._proc.stdout:
            GLib.idle_add(self._append, line)
        rc = self._proc.wait()
        GLib.idle_add(self._finish, rc)

    def _append(self, text: str) -> bool:
        self._buf.insert(self._buf.get_end_iter(), text)
        if self._tf is not None:
            try: self._tf.write(text)
            except Exception: pass
        adj = self._sw.get_vadjustment()
        if adj is not None:
            adj.set_value(adj.get_upper() - adj.get_page_size())
        return False

    def _finish(self, rc: int) -> bool:
        self._spinner.stop()
        self._spinner.set_visible(False)
        ok = (rc == 0)
        self._status.set_text("Finished successfully."
                              if ok else f"Finished with errors (exit {rc}).")
        if self._hdr_title is not None:
            self._hdr_title.set_subtitle("done" if ok else f"exit {rc}")
        self._btn_close.set_sensitive(True)
        if self._tf is not None:
            try: self._tf.close()
            except Exception: pass
            self._tf = None
        if self._on_done is not None:
            try: self._on_done(rc)
            except Exception as e: log.warning("on_done: %s", e)
        return False

    def _on_close_request(self, *_a) -> bool:
        # Never leave a half-finished pacman transaction behind a closed
        # window: refuse to close while the child is alive.
        if self._proc is not None and self._proc.poll() is None:
            self._status.set_text("Still running — please wait for it to finish.")
            return True   # stop the close
        return False


def _run_in_app(parent: Optional[Gtk.Window], title: str, sh_cmd: str,
                on_done=None) -> None:
    """Run sh_cmd, streaming its output into a native window."""
    OutputWindow(parent, title, sh_cmd, on_done=on_done).present()


# ---------- GUI ----------
#
# ⚠ 2026-09-07, TRK-3871 — THIS APP WORE THE WRONG FAMILY'S COLOUR.
# The import here read `ACCENT_PRIMARY`, which resolves to `#ae206c` — PLUM,
# the global mark and MEDIA's family. It painted `.updater-header` (the
# "System Updates" masthead) and `.updater-ver` (the version delta on EVERY
# row). Updater is assigned TEAL in `nyxus_palette.APP_ACCENTS` ("the system
# tray of small utilities: Settings' own teal"), so the two most visible
# pieces of type in a teal system utility were announcing a different app
# family. Nothing about the old value was a decision; `ACCENT_PRIMARY` is
# just what the global mark happens to be.
#
# ⚠ AND THE ACCENT IS AN IDENTITY, NOT A REPAINT. `.updater-ver` is DATA —
# a version delta repeated on every row — so it does not get the accent back
# in teal either. It is neutral secondary type now. The identity lives on the
# four surfaces that answer "which app am I in / which thing did I pick":
# the masthead wash, the masthead title, the pending count, and the filter
# chip you are standing on.
try:
    from nyxus_palette import (WHITE_OFF as TXT, GREY_LIGHT, rgba_str,
                               app_accent, accent_depth, install_hud_css)
except Exception:
    # `accent_depth` is newer than `app_accent`; a checkout that has one and
    # not the other must still start, so BOTH are covered by this fallback
    # and the values below are the teal family verbatim.
    TXT = "#f4f0f4"; GREY_LIGHT = "#d4cfd4"

    def rgba_str(h, a=1.0):
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, {int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def app_accent(app_id: str) -> dict:
        return {"family": "teal", "deep": "#5c5a5e", "base": "#99969a",
                "glow": "#bcb8bd",
                "floor": "rgba(92, 90, 94, 0.18)",
                "wash": "rgba(153, 150, 154, 0.1)",
                "edge": "rgba(188, 184, 189, 0.55)"}

    def accent_depth(app_id: str) -> dict:
        # ⚠ THE FALLBACK LADDER COLLAPSES TO THE THREE CANONICAL STOPS, and
        # that is a gate requirement rather than laziness. A DERIVED rung is
        # by construction not a `theme/accent.json` member — being a new
        # colour is the whole point of `derive()` — so typing one here as a
        # LITERAL would put a hex in the shipped tree that audit item 13q11
        # cannot trace to the palette, and it would be right to fail it. A
        # rung COMPUTED at runtime from two palette members is fine; a
        # constant is not. Without nyxus_palette the app therefore degrades
        # to the ramp it has always had and loses only the two intermediate
        # rungs: a flatter window is the correct failure, an untraceable
        # colour is not.
        deep, base, glow = "#5c5a5e", "#99969a", "#bcb8bd"
        return {"family": "teal",
                "ground": deep, "panel": deep, "card": deep,
                "chosen": base, "lit": glow,
                "floor": "rgba(92, 90, 94, 0.18)",
                "wash": "rgba(153, 150, 154, 0.1)",
                "edge": "rgba(188, 184, 189, 0.55)"}

    def install_hud_css(css: str) -> bool:
        return False

# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

ACCENT = _on_glass(app_accent("updater"))
DEPTH = _on_glass(accent_depth("updater"))
A_PANEL, A_CARD = DEPTH["panel"], DEPTH["card"]
A_CHOSEN, A_LIT = DEPTH["chosen"], DEPTH["lit"]

# ── THE FIELD ────────────────────────────────────────────────────────────
# The drawn ground under the window content. `nyxus_field` owns the band and
# the ruler; nothing about either is restated here. It degrades to a no-op
# that hands the content straight back, so a missing module costs the field
# and never the window.
#
# ⚠ MEASURED, AND IT IS WHY THE LIST BELOW IS LEFT ALONE. The near-void
# ruler (share of window pixels within Manhattan 18 of VOID) put this app at
# 8.5% with 83 packages listed — the best score in the build — because its
# `.boxed-list` is NOT on `nyxus_glass.widget_face()`. This app never calls
# `apply_glass`, so the list wears `nyxus_chrome`'s `.card` rule, whose layer
# 0 is an OPAQUE `elevated` floor at Manhattan 33 from the void: outside the
# radius, by construction. The states that fail are the ones with NO list —
# "up to date" and a filter that matches nothing — and those are what the
# plate below is for.
try:
    # ⚠ THE FIELD PAINTER IS NOT IMPORTED HERE ANY MORE (2026-09-07).
    # Brief §7.1: `glass_stack()` already reproduces the widget ground
    # exactly, and the field painted a LIGHTER one underneath it. The
    # call is gone; so is the import, because an imported painter is one
    # edit away from being a called painter and that is how four rival
    # ground modules happened. `empty_plate` stays -- it is a bounded
    # empty-state object that stands ON the ground, not a ground.
    from nyxus_field import empty_plate               # noqa: E402
except Exception:                                    # pragma: no cover

    def empty_plate(*, icon="◇", title, action_label="", on_action=None):
        import gi as _gi
        _gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk as _Gtk
        return _Gtk.Label(label=title)

# ⚠ NO `.updater-window` BODY RULE, and this is a deletion with a measured
# reason rather than a taste call. The file used to declare
# `.updater-window { background: #040b0e }` — a flat opaque fill of exactly
# the kind `.clip-desk` in nyxus_clipboard.py was stripped of. It was ALSO a
# dead declaration: the sheet installed at PRIORITY_APPLICATION (600) while
# both nyxus_chrome and the skel `gtk-4.0/gtk.css` paint `window` at
# PRIORITY_USER (800), and in GTK priority outranks specificity. So it was
# read, honoured and silently overruled — the WIP-786 class, one file over.
# Moving this sheet to USER + 1 (below) would have brought it back to LIFE
# and put the flat fill on the screen for the first time. It is deleted.
CSS = f"""
/* ── the masthead: the one surface that says WHICH APP this is ────────── */
.updater-masthead {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.18)} 0%,
        {rgba_str(A_PANEL, 0.05)} 70%,
        rgba(0, 0, 0, 0) 100%);
    border-bottom: 1px solid {rgba_str(A_LIT, 0.22)};
    padding: 10px 14px 12px 14px;
    margin-bottom: 10px;
}}
.updater-name {{
    color: {TXT}; font-family: "Inter Display", "Inter", sans-serif;
    font-size: 20px; font-weight: 600;
}}
.updater-header {{
    color: {A_LIT}; font-weight: 700; font-size: 16px;
    letter-spacing: 0.04em;
}}
.updater-count {{
    color: {A_LIT}; font-weight: 700; font-size: 26px;
    letter-spacing: -0.01em;
}}
.updater-count-unit {{
    color: {rgba_str(A_LIT, 0.62)}; font-size: 11px;
    letter-spacing: 0.14em; font-weight: 700;
}}
.updater-summary {{
    color: rgba(243, 238, 242, 0.8);
}}
.updater-stamp {{
    color: rgba(243, 238, 242, 0.45); font-size: 11px;
}}

/* ── the filter bar. The CHOSEN chip is the app's `chosen` rung; the
 *    resting chips are neutral, so exactly one thing on the row is teal
 *    and it is the one you picked. */
.updater-filters {{ padding: 0 2px 10px 2px; }}
.updater-chip {{
    background-image: none;
    background-color: rgba(255, 255, 255, 0.04);
    color: rgba(243, 238, 242, 0.72);
    border: 1px solid rgba(255, 255, 255, 0.09);
    border-radius: 999px; padding: 3px 12px;
    font-size: 11px; font-weight: 700; letter-spacing: 0.06em;
    box-shadow: none; min-height: 0;
}}
.updater-chip:hover {{
    color: {TXT};
    border-color: {rgba_str(A_LIT, 0.35)};
}}
.updater-chip:checked {{
    background-color: {rgba_str(A_CHOSEN, 0.18)};
    color: {A_LIT};
    border-color: {rgba_str(A_LIT, 0.55)};
    box-shadow: inset 0 0 0 1px {rgba_str(A_LIT, 0.18)};
}}
/* ⚠ AND THE LABEL EXPLICITLY. Measured, not assumed: with only the rule
 * above, the chosen chip's ground and ring went teal and its TEXT stayed
 * #edf1ff in three separate captures, so the inherited `color` was not
 * reaching the button's internal GtkLabel. A descendant selector names the
 * label itself and settles it. Reported as a finding rather than left as a
 * near-miss - "the border went teal" is not the claim. */
.updater-chip:checked label {{ color: {A_LIT}; }}
.updater-chip:disabled {{
    color: rgba(243, 238, 242, 0.28);
    border-color: rgba(255, 255, 255, 0.05);
}}
.updater-search {{ min-height: 30px; }}
.updater-search:focus-within {{
    border-color: {rgba_str(A_LIT, 0.55)};
    box-shadow: 0 0 0 2px {rgba_str(A_LIT, 0.22)};
}}

/* ── the rows. DATA, not identity: the version delta is neutral. ─────── */
.updater-row {{ padding: 8px 12px; }}
.updater-pkg {{ color: #ffffff; font-weight: 500; }}
.updater-ver {{
    /* Was the accent slot, in the wrong family. A delta printed on every
     * single row is DATA; painting it the accent - in any family - would
     * spend the identity colour on the one thing that is not identity. */
    color: rgba(212, 207, 212, 0.78);
    font-family: "Inter", sans-serif; font-feature-settings: "tnum"; font-size: 11px;
}}
.updater-ver-new {{ color: {TXT}; font-family: "Inter", sans-serif; font-feature-settings: "tnum"; font-size: 11px; }}
.updater-repo {{
    /* The widget face — swellGround ramp over the panelMid paint,
     * glacier[4] seam; transcribed from nyxus_glass.widget_face()
     * (glow=False: the tag repeats on every row). Was a flat ACCENT
     * violet fill. TRK-3371. */
    color: {TXT};
    background-color: transparent;
    background-image:
        linear-gradient(to bottom,
            rgba(2, 4, 5, 0.84) 0%,
            rgba(1, 3, 4, 0.89) 50%,
            rgba(1, 2, 4, 0.93) 100%),
        linear-gradient(to bottom, rgba(7, 6, 9, 0.34), rgba(7, 6, 9, 0.34));
    border: 1px solid rgba(124, 121, 125, 0.45);
    box-shadow: 0 0 0 1px rgba(124, 121, 125, 0.14);
    border-radius: 4px; padding: 1px 6px; font-size: 10px;
    font-weight: 700;
}}
/* The opened row's detail sheet: the `card` rung standing on the window,
 * so an expanded package is visibly one step nearer than the list. */
.updater-detail {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_CARD, 0.16)}, {rgba_str(A_CARD, 0.08)});
    border-top: 1px solid {rgba_str(A_LIT, 0.16)};
    padding: 10px 14px;
}}
.updater-detail-key {{
    color: {rgba_str(A_LIT, 0.72)}; font-size: 10px;
    font-weight: 700; letter-spacing: 0.12em;
}}
.updater-detail-val {{ color: rgba(243, 238, 242, 0.86); font-size: 12px; }}
/* ── THE EMPTY STATES, AND WHY THE LIST CARD GETS OUT OF THE WAY ────────
 * Was `.updater-empty`: an italic dim label with 60 px of padding, centred
 * on the list card. With no packages that label WAS the window — a sentence
 * floating on a flat sheet, which is the defect this round exists to
 * remove. The label is now `nyxus_field.empty_plate()`, a bounded object
 * standing on the drawn field.
 *
 * The card underneath has to stand down for it, or the plate sits on a
 * second plate. `.is-empty` is added by `_render_rows` for exactly the two
 * states that have no packages in them and removed the moment one appears,
 * so the 83-package state is byte-for-byte the material it already had.
 * This sheet installs at PRIORITY_USER + 1 and `nyxus_chrome`'s
 * `.boxed-list` rule at PRIORITY_USER, so the reset lands. */
.updater-list.is-empty {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
}}
.updater-list.is-empty > row {{
    background-color: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    min-height: 0;
    padding: 0;
}}
.updater-action {{
    /* THE STONE (accent.json _stone_2026_08_28, TRK-3366): dark derived
     * ground, glacier[0] ring, peak-ice text — the same primary-button
     * language nyxus_chrome's suggested-action rule carries. Was a flat
     * ACCENT violet fill. TRK-3371. */
    background-color: rgba(7, 6, 9, 0.46);
    background-image: none;
    color: #f8f6f8;
    border: 1px solid #dcd8dc;
    box-shadow:
        inset 0 0 0 1px rgba(220, 216, 220, 0.55),
        inset 0 1px 0 rgba(251, 249, 250, 0.30);
    border-radius: 6px; padding: 6px 14px;
    font-weight: 700;
}}
.updater-action:hover {{
    background-color: rgba(7, 6, 9, 0.60);
    border-color: #fbf9fa;
    box-shadow:
        inset 0 0 0 1px rgba(251, 249, 250, 0.45),
        0 0 0 2px rgba(220, 216, 220, 0.30);
}}
.updater-action:active {{
    background-color: #1e1d20;
    box-shadow:
        inset 0 4px 10px rgba(5, 4, 7, 0.72),
        inset 0 0 0 1px rgba(220, 216, 220, 0.40);
}}
.updater-action:disabled {{
    background-color: rgba(50, 49, 52, 0.35);
    color: rgba(251, 249, 250, 0.35);
    border-color: rgba(225, 220, 225, 0.22);
    box-shadow: none;
}}
"""

REPOS = ("official", "AUR", "flatpak")


class UpdaterWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application) -> None:
        super().__init__(application=app)
        self.set_title("NYXUS Updater")
        self.set_default_size(760, 620)
        self.updates: list[Update] = []
        self._errors: list[str] = []
        self._busy = False
        self._filter = "all"
        self._query = ""
        self._dl_kib = 0.0
        self.state = load_state()

        toolbar = Adw.ToolbarView()

        header = Adw.HeaderBar()
        toolbar.add_top_bar(header)
        name = Gtk.Label(label="Updater")
        name.add_css_class("updater-name")
        header.set_title_widget(name)

        self.btn_refresh = Gtk.Button.new_from_icon_name("view-refresh-symbolic")
        self.btn_refresh.set_tooltip_text("Re-check for updates (F5)")
        self.btn_refresh.connect("clicked", lambda *_: self.refresh())
        header.pack_start(self.btn_refresh)

        self.btn_run = Gtk.Button(label="Update All")
        self.btn_run.add_css_class("updater-action")
        self.btn_run.add_css_class("suggested-action")
        self.btn_run.set_sensitive(False)
        self.btn_run.connect("clicked", lambda *_: self.run_all())
        header.pack_end(self.btn_run)

        # body
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.set_margin_start(16); outer.set_margin_end(16)
        outer.set_margin_top(4); outer.set_margin_bottom(12)
        #
        # TRK-3870 is the reason that sentence is spelled out. This app
        # shipped as a COMPLETELY BLANK WINDOW because one widget was
        # parented twice and libadwaita silently refused the second call, and
        # `verify-app-launch.sh` reports OK for a blank window because it
        # asserts a toplevel is MAPPED. Nothing here adds a second parent to
        # anything.
        # ⚠ NO DRAWN GROUND HERE, AND ITS REMOVAL IS THE FIX
        # (2026-09-07, brief §7.1). This wrapped the content in a field,
        # which puts a lighter Cairo field UNDER the window content to
        # lower a "near-void %" metric that has since been retired. The
        # owner's ruling: the main material goes back to the widgets'
        # -- and `glass_stack()` already IS that material, measured
        # layer for layer. The field was the only thing making this
        # window lighter than his vitals widget. The colour it was
        # standing in for now lives where he asked for it: on the small
        # controls, as label / value / chip.
        toolbar.set_content(outer)

        # ── masthead: the identity surface ────────────────────────────
        mast = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
        mast.add_css_class("updater-masthead")
        outer.append(mast)

        counter = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        counter.set_valign(Gtk.Align.CENTER)
        self.count_lbl = Gtk.Label(label="—", xalign=0.5)
        self.count_lbl.add_css_class("updater-count")
        counter.append(self.count_lbl)
        unit = Gtk.Label(label="PENDING", xalign=0.5)
        unit.add_css_class("updater-count-unit")
        counter.append(unit)
        mast.append(counter)

        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        titles.set_valign(Gtk.Align.CENTER); titles.set_hexpand(True)
        title = Gtk.Label(label="System Updates", xalign=0)
        title.add_css_class("updater-header")
        titles.append(title)
        self.summary = Gtk.Label(label="Checking…", xalign=0)
        self.summary.add_css_class("updater-summary")
        self.summary.set_wrap(True)
        titles.append(self.summary)
        self.stamp = Gtk.Label(label="", xalign=0)
        self.stamp.add_css_class("updater-stamp")
        titles.append(self.stamp)
        mast.append(titles)

        # ── filter bar: chips + search ────────────────────────────────
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        bar.add_css_class("updater-filters")
        outer.append(bar)

        self.chips: dict[str, Gtk.ToggleButton] = {}
        first: Optional[Gtk.ToggleButton] = None
        for key, label in (("all", "ALL"), ("official", "OFFICIAL"),
                           ("AUR", "AUR"), ("flatpak", "FLATPAK")):
            b = Gtk.ToggleButton(label=label)
            b.add_css_class("updater-chip")
            if first is None:
                first = b
                b.set_active(True)
            else:
                b.set_group(first)
            b.connect("toggled", self._on_chip, key)
            bar.append(b)
            self.chips[key] = b

        self.search = Gtk.SearchEntry()
        self.search.add_css_class("updater-search")
        self.search.set_placeholder_text("Filter packages…")
        self.search.set_hexpand(True)
        self.search.connect("search-changed", self._on_search)
        bar.append(self.search)

        scroll = Gtk.ScrolledWindow()
        scroll.set_vexpand(True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        outer.append(scroll)

        self.list_box = Gtk.ListBox()
        self.list_box.set_selection_mode(Gtk.SelectionMode.NONE)
        self.list_box.add_css_class("boxed-list")
        self.list_box.add_css_class("updater-list")
        scroll.set_child(self.list_box)

        # ⚠ THE BLANK-WINDOW BUG, fixed here. TRK-3870: this used to call
        # `self.set_content(toolbar)` and THEN `self.toast.set_child(toolbar)`.
        # The second call fails — libadwaita asserts
        # `gtk_widget_get_parent (child) == NULL` and refuses — so the overlay
        # stayed EMPTY, and `set_content(self.toast)` then put that empty
        # overlay in the window. NYXUS Updater has been opening as a completely
        # blank window. `verify-app-launch.sh` reported OK the whole time,
        # because it asserts a toplevel is MAPPED and a blank window maps fine.
        # The content is parented exactly once now.
        self.toast = Adw.ToastOverlay()
        self.toast.set_child(toolbar)
        self.set_content(self.toast)

        # F5 keyboard
        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)

        self._render_stamp()
        GLib.idle_add(self.refresh)

    # ── input ──────────────────────────────────────────────────────────
    def _on_key(self, ctrl, keyval, keycode, state) -> bool:
        if keyval == Gdk.KEY_F5:
            self.refresh()
            return True
        return False

    def _on_chip(self, btn: Gtk.ToggleButton, key: str) -> None:
        if btn.get_active():
            self._filter = key
            self._render_rows()

    def _on_search(self, entry: Gtk.SearchEntry) -> None:
        self._query = entry.get_text().strip().lower()
        self._render_rows()

    # ── refresh, off the main thread ───────────────────────────────────
    #
    # ⚠ THIS USED TO BLOCK THE UI. `fetch_all()` runs `checkupdates` (which
    # syncs a temp db) and `paru -Qua` (which queries the AUR over the
    # network) — both from the main loop, with the comment "the dialog stays
    # responsive enough". It does not: on this machine the AUR leg alone
    # takes several seconds, during which the window does not redraw, does
    # not move and does not close. The work runs on a worker now and the
    # result comes back through GLib.idle_add.
    def refresh(self) -> bool:
        if self._busy:
            return False
        self._busy = True
        self.btn_refresh.set_sensitive(False)
        self.btn_run.set_sensitive(False)
        self.summary.set_label("Checking for updates…")
        threading.Thread(target=self._refresh_worker, daemon=True).start()
        return False

    def _refresh_worker(self) -> None:
        updates: list[Update] = []
        errors: list[str] = []
        try:
            updates, errors = fetch_all_checked()
        except Exception as e:
            log.error("fetch failed: %s", e)
            errors = [str(e)]
        try:
            kib = download_kib([u.name for u in updates
                                if u.repo == "official"])
        except Exception as e:
            log.warning("size probe: %s", e)
            kib = 0.0
        GLib.idle_add(self._refresh_done, updates, kib, errors)

    def _refresh_done(self, updates: list[Update], kib: float,
                      errors: list[str] | None = None) -> bool:
        self.updates = updates
        self._errors = list(errors or [])
        self._dl_kib = kib
        if not self._errors:
            self.state["last_checked"] = time.time()
            self.state["last_count"] = len(updates)
            self.state["last_download_kib"] = round(kib, 2)
            save_state(self.state)
        self._render_counts()
        self._render_rows()
        self._render_stamp()
        self.btn_refresh.set_sensitive(True)
        self.btn_run.set_sensitive(bool(updates))
        self._busy = False
        return False

    # ── render ─────────────────────────────────────────────────────────
    def _render_stamp(self) -> None:
        ts = self.state.get("last_checked")
        if isinstance(ts, (int, float)) and ts > 0:
            when = datetime.fromtimestamp(ts).strftime("%a %d %b, %H:%M")
            self.stamp.set_label(f"Last checked {human_ago(ts)}  ·  {when}")
        else:
            self.stamp.set_label("Never checked on this machine.")

    def _render_counts(self) -> None:
        counts = {r: 0 for r in REPOS}
        for u in self.updates:
            counts[u.repo] = counts.get(u.repo, 0) + 1
        self.count_lbl.set_label("!" if (self._errors and not self.updates)
                                 else str(len(self.updates)))
        self.chips["all"].set_label(f"ALL {len(self.updates)}")
        for r in REPOS:
            self.chips[r].set_label(f"{r.upper()} {counts[r]}")
            self.chips[r].set_sensitive(counts[r] > 0)
        if not self.updates:
            if self._errors:
                self.summary.set_label(
                    "Could not check for updates: " + "; ".join(self._errors))
            else:
                self.summary.set_label("Your system is up to date.")
            return
        bits = [f"{counts[r]} {r}" for r in REPOS if counts[r]]
        line = f"{len(self.updates)} package(s) — " + ", ".join(bits)
        if self._dl_kib > 0:
            line += f"  ·  {human_size(self._dl_kib)} to download"
        if self._errors:
            line += "  ·  check incomplete: " + "; ".join(self._errors)
        self.summary.set_label(line)

    def _visible(self) -> list[Update]:
        out = self.updates
        if self._filter != "all":
            out = [u for u in out if u.repo == self._filter]
        if self._query:
            out = [u for u in out if self._query in u.name.lower()]
        return out

    def _render_rows(self) -> None:
        child = self.list_box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.list_box.remove(child)
            child = nxt
        vis = self._visible()
        if not vis:
            # ⚠ THREE DIFFERENT EMPTIES, AND THEY ARE NOT THE SAME EVENT.
            # "Could not check" is a failure (never claim up to date);
            # "Nothing to update" is the good outcome; "your filter matched
            # nothing" is a dead end the user can get out of.
            if not self.updates and self._errors:
                plate = empty_plate(
                    icon="!",
                    title="Could not check for updates. "
                          + "; ".join(self._errors),
                    action_label="Try again",
                    on_action=lambda *_: self.refresh())
            elif not self.updates:
                plate = empty_plate(
                    icon="✓",
                    title="Everything is up to date. No packages are "
                          "waiting on this machine.",
                    action_label="Check again",
                    on_action=lambda *_: self.refresh())
            else:
                who = ("this search" if self._query
                       else f"the {self._filter.upper()} filter")
                plate = empty_plate(
                    icon="◇",
                    title=f"No package matches {who}. "
                          f"{len(self.updates)} package(s) are pending "
                          f"in total.",
                    action_label="Show all packages",
                    # ⚠ DEFERRED. `_clear_filters` re-runs `_render_rows`,
                    # which removes the very row this button is sitting in.
                    # Doing that inside the button's own `clicked` emission
                    # is destroying the emitter mid-signal; `idle_add` puts
                    # it in the next main-loop turn instead.
                    on_action=lambda *_: GLib.idle_add(self._clear_filters))
            self.list_box.add_css_class("is-empty")
            row = Gtk.ListBoxRow()
            row.set_child(plate)
            row.set_selectable(False)
            row.set_activatable(False)
            self.list_box.append(row)
            return
        self.list_box.remove_css_class("is-empty")
        for u in vis:
            self.list_box.append(self._make_row(u))

    def _clear_filters(self) -> bool:
        """Back to every pending package — the way out of a dead filter.

        Returns False so `GLib.idle_add` runs it exactly once.
        """
        self.search.set_text("")
        self._query = ""
        self.chips["all"].set_active(True)
        self._filter = "all"
        self._render_rows()
        return False

    def _make_row(self, u: Update) -> Gtk.Widget:
        """One package: a summary line that opens onto its own detail sheet."""
        row = Adw.ExpanderRow()
        row.set_title(GLib.markup_escape_text(u.name))
        row.add_css_class("updater-row")

        ver = Gtk.Label(label=f"{u.cur} → {u.new}", xalign=1)
        ver.add_css_class("updater-ver")
        ver.set_valign(Gtk.Align.CENTER)
        row.add_suffix(ver)

        rep = Gtk.Label(label=u.repo)
        rep.add_css_class("updater-repo")
        rep.set_valign(Gtk.Align.CENTER)
        row.add_suffix(rep)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        body.add_css_class("updater-detail")
        spin = Gtk.Label(label="Reading package information…", xalign=0)
        spin.add_css_class("updater-detail-val")
        body.append(spin)
        holder = Gtk.ListBoxRow()
        holder.set_activatable(False); holder.set_selectable(False)
        holder.set_child(body)
        row.add_row(holder)

        # Lazily, and exactly once: a 300-row list must not run 300
        # subprocesses to draw itself.
        def on_expand(*_a) -> None:
            if not row.get_expanded() or u.detail.get("_loaded"):
                return
            u.detail["_loaded"] = True

            def work() -> None:
                d = package_detail(u.name, u.repo)
                GLib.idle_add(fill, d)

            def fill(d: dict) -> bool:
                u.detail.update(d)
                child = body.get_first_child()
                while child is not None:
                    nxt = child.get_next_sibling()
                    body.remove(child)
                    child = nxt
                pairs = [
                    ("DESCRIPTION", d.get("description")),
                    ("REPOSITORY", d.get("repository") or d.get("origin")
                     or u.repo),
                    ("VERSION", f"{u.cur}  →  {u.new}"),
                    ("DOWNLOAD", d.get("download")),
                    ("INSTALLED", d.get("installed")),
                    ("UPSTREAM", d.get("url")),
                ]
                shown = 0
                for k, v in pairs:
                    if not v:
                        continue
                    shown += 1
                    line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                                   spacing=10)
                    kl = Gtk.Label(label=k, xalign=0)
                    kl.add_css_class("updater-detail-key")
                    kl.set_valign(Gtk.Align.START)
                    kl.set_size_request(110, -1)
                    line.append(kl)
                    vl = Gtk.Label(label=str(v), xalign=0)
                    vl.add_css_class("updater-detail-val")
                    vl.set_wrap(True); vl.set_hexpand(True)
                    vl.set_selectable(True)
                    line.append(vl)
                    body.append(line)
                if not shown:
                    nl = Gtk.Label(
                        label="No package database entry — this is an AUR "
                              "or remote build and its details arrive with "
                              "the update itself.", xalign=0)
                    nl.add_css_class("updater-detail-val")
                    nl.set_wrap(True)
                    body.append(nl)
                return False

            threading.Thread(target=work, daemon=True).start()

        row.connect("notify::expanded", on_expand)
        return row

    # ── the transaction ────────────────────────────────────────────────
    def run_all(self) -> None:
        if not self.updates:
            return
        cmds: list[str] = []
        # ONE updater (TRK-1282 / CS-1074): the snapshot + `pacman -Syu` +
        # post-update self-check live in /usr/local/bin/nyxus-update, which
        # Settings ▸ Updates and the update-check timer also call. This window
        # only streams its output. The in-file fallback below survives for a
        # checkout where nyxus-update is not on PATH (a dev preview), and is
        # the same sequence the CLI runs.
        #
        # ⚠ AND IT IS DELIBERATELY ALL-OR-NOTHING. Per-package selection was
        # asked for and is NOT here: on Arch, upgrading a subset of the repo
        # packages IS a partial upgrade, which is unsupported and is the
        # documented way to break a machine. A checkbox column would be a
        # control that works exactly as designed and destroys the system,
        # which is worse than a dead toggle. The review this app owes the
        # user is therefore READ-only — filter, search, sizes, per-package
        # detail — and the transaction stays whole.
        helper = "/usr/local/libexec/nyxus-backup-helper"
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
        # S-1: every program here is named by a root-owned absolute path.
        nyxus_update = root_owned("nyxus-update")
        snapper = root_owned("snapper")
        if nyxus_update:
            if any(u.repo == "official" for u in self.updates):
                cmds.append(f"{nyxus_update} --yes")
        else:
            # Pre-update restore point when snapper is available — the one-click
            # answer to "an update broke my machine" lives in Settings → Backup.
            if Path(helper).exists():
                cmds.append(
                    f"/usr/bin/pkexec {helper} create pre-update-{stamp} || true")
            elif snapper:
                cmds.append(
                    f"/usr/bin/pkexec {snapper} create -d pre-update-{stamp} || true")
            if any(u.repo == "official" for u in self.updates):
                cmds.append("/usr/bin/pkexec /usr/bin/pacman -Syu --noconfirm")
        # S-3: AUR packages are NOT part of "update all". An AUR update runs a new
        # community build script; the Store updates them one at a time after the
        # build script has been shown and its hash pinned.
        if AUR_HELPER and any(u.repo == "AUR" for u in self.updates):
            self.toast.add_toast(Adw.Toast.new(
                "AUR packages are updated one at a time in the Store, after you review each build script."))
        if HAS_FLATPAK and any(u.repo == "flatpak" for u in self.updates):
            cmds.append("flatpak update -y")
        if not cmds:
            self.toast.add_toast(Adw.Toast.new("No applicable backend"))
            return
        sh = " && ".join(cmds)
        log.info("running: %s", sh)
        with TRANSCRIPT.open("w") as f:
            f.write(f"NYXUS Updater run @ {datetime.now().isoformat()}\n")
            f.write(f"Cmd: {sh}\n\n")
        _run_in_app(self, "System Update", sh, on_done=self._after_run)
        self.toast.add_toast(Adw.Toast.new(
            "Updating — progress is shown in the output window."))

    def _after_run(self, rc: int) -> None:
        self.state["last_run"] = time.time()
        self.state["last_run_rc"] = int(rc)
        save_state(self.state)
        GLib.timeout_add_seconds(1, lambda: (self.refresh(), False)[1])


class UpdaterApp(Adw.Application):
    def __init__(self) -> None:
        super().__init__(application_id="com.nyxus.updater")

    def do_activate(self) -> None:  # type: ignore[override]
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception:
            pass
        # ⚠ PRIORITY, NOT SPECIFICITY. This sheet used to install at
        # STYLE_PROVIDER_PRIORITY_APPLICATION (600) while nyxus_chrome and the
        # skel gtk-4.0/gtk.css both paint at PRIORITY_USER (800) — so every
        # rule here that collided with the shared chrome (`.updater-action` on
        # a `button`, `.updater-window` on a `window`) was read, honoured and
        # silently overruled. That is the recorded cascade trap: nyxus_clock's
        # 52px `.digits` rendering at ~15px, and WIP-786's transparent desktop.
        # `install_hud_css` exists for exactly this and installs at USER + 1.
        if not install_hud_css(CSS):
            prov = Gtk.CssProvider()
            try: prov.load_from_data(CSS.encode("utf-8"))
            except Exception:
                try: prov.load_from_string(CSS)
                except Exception: pass
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
        win = UpdaterWindow(self)
        win.present()


def main() -> int:
    if "--check" in sys.argv:
        try:
            n = len(fetch_all())
        except UpdateCheckError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        print(n)
        return 0 if n == 0 else 10
    if "--count" in sys.argv:
        try:
            print(len(fetch_all()))
        except UpdateCheckError as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
        return 0
    return UpdaterApp().run([])


if __name__ == "__main__":
    sys.exit(main())
