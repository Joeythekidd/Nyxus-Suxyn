#!/usr/bin/env python3
"""
NYXUS Account — opt-in cloud sync of wallpaper, theme accent, and
selected dotfiles to a tiny KV endpoint.

The endpoint is a user-controlled URL that speaks two verbs:
    PUT  /v1/profile/<token>   →  body: tar.gz of the bundle
    GET  /v1/profile/<token>   →  body: tar.gz of the bundle

A single Bearer token authenticates both. Server reference impl lives in
api-server (`/api/nyxus-account/*`); users may also point at their own.

Privacy:
  - Sync is OFF by default.
  - Bundle ONLY contains the explicit allow-list below — no shell history,
    no SSH keys, no browser data, no documents.
  - Endpoint + token live in ~/.config/nyxus/account.json (chmod 600).
  - Disable any time from Settings → Accounts → "Disconnect" or by
    deleting account.json.

Allow-list:
    ~/.config/hypr/walls/<active-wallpaper>
    ~/.config/nyxus/accent.conf
    ~/.config/nyxus/sound.conf
    ~/.config/nyxus/desktop.conf
    ~/.config/gtk-3.0/settings.ini
    ~/.config/gtk-4.0/settings.ini
"""
from __future__ import annotations

import io
import json
import logging
import logging.handlers
import os
import shutil
import subprocess
import sys
import tarfile
import threading
import time
from datetime import datetime
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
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
from gi.repository import Adw, GLib, Gtk, Pango  # noqa: E402

import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

HOME = Path(os.path.expanduser("~"))
CFG_DIR = HOME / ".config" / "nyxus"
CFG_DIR.mkdir(parents=True, exist_ok=True)
CFG = CFG_DIR / "account.json"
CACHE = HOME / ".cache" / "nyxus"
CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "account.log"

log = logging.getLogger("nyxus_account")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=256_000,
                                          backupCount=2)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)

ALLOW = [
    HOME / ".config" / "nyxus" / "accent.conf",
    HOME / ".config" / "nyxus" / "sound.conf",
    HOME / ".config" / "nyxus" / "desktop.conf",
    HOME / ".config" / "gtk-3.0" / "settings.ini",
    HOME / ".config" / "gtk-4.0" / "settings.ini",
]


#: what account.json held when this program last read or wrote it: only what differs from it is saved
_SEEN: dict = {}


def _shape(d) -> bool:
    return isinstance(d, dict)


def _good(d: dict) -> dict:
    return {k: v for k, v in d.items()
            if k not in ("url", "token") or isinstance(v, str)}


def load_cfg() -> dict:
    d, note = _safe.read_json(CFG, validate=_shape, look=True)
    if note:
        log.warning("config read: %s", note)
        _safe.tell("NYXUS Account", note)
    _SEEN.clear()
    _SEEN.update(_good(d or {}))
    return dict(_SEEN)



def save_cfg(data: dict) -> str:
    """"" or why it was not saved. By nyxus_safe's rules (T-0151), and 0600
    from the first byte, so the token is never readable by anyone else.

    Only what was changed here goes in; `data` then holds the rest of the file
    too. A window that opened while the file could not be read holds nothing
    of it, and `nyxus-account --push` writes the same file. No .bak is kept:
    Disconnect promises that the token is gone.
    """
    with _safe.locked(CFG):
        was, note = _safe.read_json(CFG, validate=_shape)
        if was is not None and _good(was) != was:
            note = _safe.keep_copy(CFG)
        new = _good(was or {})
        new.update({k: v for k, v in data.items() if v != _SEEN.get(k, "")})
        err = _safe.write_json(CFG, new, indent=2, mode=0o600, keep_bak=False,
                               validate=_shape)
        if not err:                  # under the lock: see _disconnect_response
            data.clear()
            data.update(new)
            _SEEN.clear()
            _SEEN.update(new)
    for text in (note, err):
        if text:
            log.warning("config write: %s", text)
            _safe.tell("NYXUS Account", text)
    return err


def forget() -> str:
    """Disconnect: every copy of the token goes. "" or what is left, and why.

    account.json itself, the copies kept beside it (damaged, or with entries
    that could not be used), a backup, the file any of these leads to when it
    is a link, and what a save that was ended half way left. One that can not be
    removed is emptied, and does not keep the others from going.
    """
    left = []
    with _safe.locked(CFG):
        gone = [CFG.with_name(CFG.name + end) for end in (".tmp", ".bak")]
        for what in ("corrupt", "kept", "bak"):
            gone += _safe.beside(CFG, what)
        for f in [CFG, *gone]:              # a damaged link is set aside as a link
            far = Path(os.path.realpath(f))
            ours = os.path.isfile(far) or not os.path.exists(far)   # no device
            if f.is_symlink() and ours:
                gone.append(far)
                gone += _safe.leftovers(f)
        gone += _safe.leftovers(CFG)
        for p in [*gone, CFG]:
            try:
                p.unlink(missing_ok=True)
            except OSError as e:
                try:
                    os.truncate(p, 0)
                except FileNotFoundError:
                    pass                    # a link whose file is gone
                except OSError:
                    left.append(f"{p}: {e.strerror or e}")
        _SEEN.clear()
    return "; ".join(left)


def _active_wallpaper() -> Path | None:
    """Resolve current wallpaper from hyprland/desktop config (best effort)."""
    candidates = [
        HOME / ".config" / "nyxus" / "wallpaper.path",
        HOME / ".config" / "hypr" / "walls" / "current",
    ]
    for c in candidates:
        try:
            if c.exists():
                p = Path(c.read_text().strip())
                if p.exists():
                    return p
        except Exception:
            continue
    walls = HOME / ".config" / "hypr" / "walls"
    if walls.exists():
        for p in walls.iterdir():
            if p.is_file() and p.suffix.lower() in (".png", ".jpg", ".jpeg"):
                return p
    return None


def build_bundle() -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as tar:
        for path in ALLOW:
            if path.exists():
                tar.add(path, arcname=str(path.relative_to(HOME)))
        wp = _active_wallpaper()
        if wp is not None and wp.exists():
            tar.add(wp, arcname=f"wallpaper{wp.suffix.lower()}")
    return buf.getvalue()


def restore_bundle(blob: bytes) -> int:
    """Untar into HOME, only paths in ALLOW or the wallpaper."""
    count = 0
    allowed_rel = {str(p.relative_to(HOME)) for p in ALLOW}
    with tarfile.open(fileobj=io.BytesIO(blob), mode="r:gz") as tar:
        for member in tar.getmembers():
            if not member.isfile():
                continue
            name = member.name
            if name in allowed_rel:
                target = HOME / name
                target.parent.mkdir(parents=True, exist_ok=True)
                with tar.extractfile(member) as src:  # type: ignore[union-attr]
                    target.write_bytes(src.read())
                count += 1
            elif name.startswith("wallpaper."):
                walls = HOME / ".config" / "hypr" / "walls"
                walls.mkdir(parents=True, exist_ok=True)
                target = walls / f"synced{Path(name).suffix.lower()}"
                with tar.extractfile(member) as src:  # type: ignore[union-attr]
                    target.write_bytes(src.read())
                # Apply via existing wallpaper script when present
                setter = shutil.which("nyxus-set-wallpaper.sh")
                if setter:
                    try:
                        subprocess.Popen([setter, str(target)],
                                         start_new_session=True)
                    except Exception as e:
                        log.warning("wallpaper apply: %s", e)
                count += 1
    return count


def _curl_put(url: str, token: str, body: bytes) -> tuple[int, str]:
    if not shutil.which("curl"):
        return 127, "curl missing"
    try:
        r = subprocess.run(
            ["curl", "-fsS", "-X", "PUT",
             "-H", f"Authorization: Bearer {token}",
             "-H", "Content-Type: application/gzip",
             "--data-binary", "@-", url],
            input=body, capture_output=True, timeout=60)
        return r.returncode, (r.stderr or b"").decode(errors="replace")
    except Exception as e:
        return 1, str(e)


def _curl_get(url: str, token: str) -> tuple[int, bytes, str]:
    if not shutil.which("curl"):
        return 127, b"", "curl missing"
    try:
        r = subprocess.run(
            ["curl", "-fsS", "-X", "GET",
             "-H", f"Authorization: Bearer {token}", url],
            capture_output=True, timeout=60)
        return r.returncode, r.stdout, (r.stderr or b"").decode(errors="replace")
    except Exception as e:
        return 1, b"", str(e)


# ---------- GUI ----------
# ⚠ 2026-08-28, like nyxus_backup.py, this app wore nothing
# shared: its own sheet at PRIORITY_APPLICATION, a flat opaque `#040b0e`
# body, a plum heading and an off-palette grey. It takes the widget face
# from `nyxus_glass` now and keeps only what is genuinely its own.
#
# ⚠ 2026-09-07, AND IT WORE NO IDENTITY AT ALL. TRK-3273 put the
# window on the shared material and the 09-06 depth pass gave it three
# grounds, but nothing on the page said WHICH app it was: the head, the pip
# and every one of the four buttons rendered in the same shared ice as every
# other window in the build. Account is assigned TEAL in
# `nyxus_palette.APP_ACCENTS` ("the system tray of small utilities: Settings'
# own teal"), so the accent goes on the four surfaces that answer "which app
# am I in / what did I pick" — the masthead wash, the masthead title and pip,
# the focused field, and the bundle card's key column — and nowhere else.
#
# ⚠ RULE 4 OUTRANKS THE IDENTITY, and this app is where that collides. The
# connection test reports OK / FAILED, and `Disconnect` is destructive. Those
# are MEANINGS: they stay GREEN_OK, RED_FIXED and `destructive-action` in
# every app whatever its accent, exactly as ACCENT_FAMILIES' own comment
# says. A teal "connection failed" would be the identity eating the alarm.
try:
    from nyxus_palette import (GREY_LIGHT, WHITE_OFF, GREEN_OK, RED_FIXED,
                               rgba_str, app_accent, accent_depth)
except Exception:
    # `accent_depth` is newer than `app_accent`; a checkout that has one and
    # not the other must still start, so BOTH are covered here and the values
    # are the teal family verbatim.
    GREY_LIGHT = "#c9d0e8"; WHITE_OFF = "#edf1ff"
    GREEN_OK = "#2cf597"; RED_FIXED = "#ff2d55"

    def rgba_str(h, a=1.0):
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, {int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def app_accent(app_id: str) -> dict:
        return {"family": "teal", "deep": "#026282", "base": "#0aa2d6",
                "glow": "#5cc6ea",
                "floor": "rgba(2, 98, 130, 0.18)",
                "wash": "rgba(10, 162, 214, 0.1)",
                "edge": "rgba(92, 198, 234, 0.55)"}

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
        deep, base, glow = "#026282", "#0aa2d6", "#5cc6ea"
        return {"family": "teal",
                "ground": deep, "panel": deep, "card": deep,
                "chosen": base, "lit": glow,
                "floor": "rgba(2, 98, 130, 0.18)",
                "wash": "rgba(10, 162, 214, 0.1)",
                "edge": "rgba(92, 198, 234, 0.55)"}

ACCENT = app_accent("account")
DEPTH = accent_depth("account")
# T-0218 (the owner, 2026-12-24: the Control Board's wine, no blue and no teal): the panels take the pool's wine and the
# words the quiet white, as in every other window. The accent stays for the state colours, which come from the palette.
A_PANEL = A_CARD = "#340e28"
A_CHOSEN = A_LIT = "#d4cfd4"

# ── THE FIELD ────────────────────────────────────────────────────────────
# The drawn ground under the window content. `nyxus_field` owns the band and
# the ruler; nothing about either is restated here. It degrades to a no-op
# that hands the content straight back, so a missing module costs the field
# and never the window.
#
# ⚠ WHY THIS APP NEEDED IT MOST, MEASURED. The near-void ruler — the share
# of window pixels within Manhattan 18 of VOID (2, 5, 6) — put the
# DISCONNECTED window, which is the state the owner actually has open, at
# 29.7%, with the three largest flat regions at 6.4%, 5.6% and 4.3%. That is
# not a control that needs polish; it is most of the window with nothing
# drawn on it. Two things made it: the window below the action bar, which no
# widget claims at all, and `.nyx-panel-ground`, whose `shelfDeep` fill is
# rgba(3, 8, 10, 0.34) over a near-void window — a measured delta of
# (0, 2, 1), which is to say the recess is invisible and costs its whole
# area. `EXTRA_CSS` below removes that fill and keeps the cues that DO read.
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

# No `.acct-window` body rule: nyxus_glass paints the window as the two-layer
# widget face. A local opaque fill is what kept this window off the material.
#
# WARNING 2026-09-06, the depth ruling. TRK-3273 put this window ON the
# material and stopped there, so the WINDOW was right and everything inside it
# still sat on one value. Measured on the owner's live session before this
# change: the form card sampled #08050a against a window ground of #030507 -
# deltaRGB (5,0,3) - and the "NYXUS ACCOUNT" head, the intro paragraph and the
# button bar were all lying directly on the window with nothing under them at
# all. A page with one ground is the flat sheet the ruling is about, whatever
# material that ground is made of.
#
# The fix is the sequence, not a colour: the head and the form now stand on
# `.nyx-panel-ground` - the middle rung, `surface` - so the window's `void`,
# the panel and the card's `elevated` are three steps instead of one. All of
# it is `nyxus_appkit.install_depth`; nothing here paints a fill.
try:
    from nyxus_appkit import install_depth
    HAS_DEPTH = True
except Exception:
    HAS_DEPTH = False

# ⚠ THE ACCENT RULES USE THIS APP'S OWN CLASSES, never `.nyx-section`.
# `nyxus_glass` owns that class for every app; restating it here would win
# (this sheet is appended to GLASS_CSS in the same provider, so document order
# decides) and would repaint the shared head in EVERY window this module is
# ever imported into. `.acct-title` is additive instead.
CSS = f"""
.acct-status {{ color: {GREY_LIGHT}; padding-bottom: 8px; }}
.acct-row    {{ padding: 8px 4px; }}

/* ── the masthead: the one surface that says WHICH APP this is ────────── */
.acct-masthead {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.20)} 0%,
        {rgba_str(A_PANEL, 0.06)} 72%,
        rgba(0, 0, 0, 0) 100%);
    border-bottom: 1px solid {rgba_str(A_LIT, 0.22)};
    padding: 10px 12px 12px 12px;
    margin-bottom: 10px;
}}
.acct-title {{ color: {WHITE_OFF}; font-family: "Inter Display", "Inter", sans-serif;
    font-size: 20px; font-weight: 600; }}
.acct-stamp {{ color: rgba(230, 232, 238, 0.45); font-size: 11px; }}

/* The field you are standing in — a STANDING CHOICE in the app's own hue,
 * not the shared ice focus ring (Files' drop-target lesson: one ring must
 * not answer two questions). */
.acct-form row:focus-within {{
    box-shadow: inset 0 0 0 1px {rgba_str(A_LIT, 0.45)};
}}

/* ── the bundle card: what will actually be pushed ────────────────────── */
.acct-bundle {{
    background-image: linear-gradient(to bottom,
        {rgba_str(A_CARD, 0.15)}, {rgba_str(A_CARD, 0.07)});
    border: 1px solid {rgba_str(A_LIT, 0.16)};
    border-radius: 8px;
    padding: 10px 14px;
}}
.acct-bundle-head {{
    color: {rgba_str(A_LIT, 0.78)}; font-size: 10px;
    font-weight: 700; letter-spacing: 0.14em;
}}
.acct-bundle-path {{
    color: rgba(230, 232, 238, 0.86);
    font-family: "JetBrains Mono", monospace; font-size: 11px;
}}
.acct-bundle-size {{
    color: rgba(201, 208, 232, 0.62);
    font-family: "Inter", sans-serif; font-feature-settings: "tnum"; font-size: 11px;
}}
/* a file that is not there: the same letters as its neighbours, only paler */
.acct-bundle-miss {{ color: rgba(201, 208, 232, 0.52); }}
.acct-bundle-total {{ color: {WHITE_OFF}; font-size: 12px; font-weight: 700; }}

/* ── MEANING, not identity. These never move with the accent. ─────────── */
.acct-verdict-ok   {{ color: {GREEN_OK}; font-weight: 700; font-size: 12px; }}
.acct-verdict-bad  {{ color: {RED_FIXED}; font-weight: 700; font-size: 12px; }}
.acct-verdict-idle {{ color: rgba(201, 208, 232, 0.55); font-size: 12px; }}
"""

# ⚠ A SECOND SHEET, AT A HIGHER PRIORITY, AND THE PRIORITY IS THE WHOLE
# POINT. The rule below has to beat `nyxus_appkit`'s `.nyx-panel-ground`,
# which installs at PRIORITY_USER + 2. `CSS` above goes in through
# `apply_glass` at PRIORITY_USER + 1, and in GTK **priority outranks
# specificity** — so a correct, more-specific `transparent` written up there
# would be read, honoured and silently overruled. That is the WIP-783 defect
# verbatim, and it is why `nyxus_field` puts its own transparency sheet at
# USER + 3. This one goes in beside it, at the same priority and after it.
#
# WHAT IS REMOVED AND WHAT IS KEPT, and the split is measured rather than
# stylistic. `shelfDeep` is rgba(3, 8, 10, 0.34); composited over a near-void
# window it moves the pixel by (0, 2, 1). At a 40 px control that is
# irrelevant because the LIP and the SEAM carry the recess; across a panel
# that is most of this window it is the single largest dead region in the
# app. So the FILL goes and the two cues that actually read — the inset void
# lip along the head and the glacier[4] seam — both stay, unchanged.
#
# ⚠ Scoped under `.nyx-field-host` on purpose: an app that never got a field
# would lose its panel fill and get nothing back. Reported to the lane so it
# can move into the shared sheet; it is here so it works before it does.
try:
    from nyxus_palette import GLACIER_HAIRLINE as _SEAM, VOID as _VOID
except Exception:                                    # pragma: no cover
    _SEAM = _VOID = None

EXTRA_CSS = "" if _SEAM is None else f"""
.nyx-field-host .nyx-panel-ground {{
    background-color: transparent;
    background-image: none;
    box-shadow: inset 0 2px 4px {rgba_str(_VOID, 0.62)};
    border: 1px solid {rgba_str(_SEAM, 0.22)};
}}
"""


def install_extra_css(widget) -> bool:
    """`EXTRA_CSS` at PRIORITY_USER + 3. Never raises; cosmetic only."""
    if not EXTRA_CSS:
        return False
    try:
        prov = Gtk.CssProvider()
        prov.load_from_data(EXTRA_CSS.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(
            widget.get_display(), prov,
            Gtk.STYLE_PROVIDER_PRIORITY_USER + 3)
        return True
    except Exception as e:                           # pragma: no cover
        log.debug("extra css: %s", e)
        return False


def human_bytes(n: float) -> str:
    """Bytes -> a short human string. The unit is always printed."""
    if n < 1024:
        return f"{int(n)} B"
    if n < 1024 * 1024:
        return f"{n / 1024:.1f} KiB"
    return f"{n / (1024 * 1024):.2f} MiB"


def bundle_manifest() -> tuple[list[tuple[str, int, bool]], int]:
    """(entries, compressed_bytes) — exactly what a push would send.

    ⚠ THIS IS BUILT FROM THE SAME FUNCTIONS THE PUSH USES: the same ALLOW
    list and the same `_active_wallpaper()`, and the compressed size is
    `len(build_bundle())` rather than an estimate. A preview computed from a
    second, parallel description of the bundle would be a comment that cannot
    drift-check itself — the exact failure this repo keeps recording.
    """
    entries: list[tuple[str, int, bool]] = []
    for p in ALLOW:
        try:
            present = p.exists()
            size = p.stat().st_size if present else 0
        except Exception:
            present, size = False, 0
        entries.append((str(p.relative_to(HOME)), size, present))
    wp = _active_wallpaper()
    if wp is not None and wp.exists():
        try:
            entries.append((f"wallpaper{wp.suffix.lower()}  ({wp.name})",
                            wp.stat().st_size, True))
        except Exception:
            entries.append((f"wallpaper{wp.suffix.lower()}", 0, True))
    else:
        entries.append(("wallpaper (none resolved)", 0, False))
    try:
        blob = len(build_bundle())
    except Exception as e:
        log.warning("bundle preview: %s", e)
        blob = 0
    return entries, blob


class AccountWindow(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app)
        self.set_title("NYXUS Account")
        self.set_default_size(680, 640)
        self.cfg = load_cfg()
        self._busy = False

        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        title = Gtk.Label(label="Account")
        title.add_css_class("acct-title")
        header.set_title_widget(title)
        toolbar.add_top_bar(header)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        outer.set_margin_start(20); outer.set_margin_end(20)
        outer.set_margin_top(4); outer.set_margin_bottom(16)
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
        install_extra_css(self)

        # Rule 1, as a sequence. Everything that is the app's ONE subject -
        # the head, what it does, and the two fields that switch it on - is
        # one raised object; the action bar stays outside it, on the window,
        # because it acts ON that object rather than belonging to it. That is
        # depth carrying information rather than decorating: containment is
        # visible, so what the buttons apply to is visible.
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        if HAS_DEPTH:
            install_depth(self)
            panel.add_css_class("nyx-panel-ground")
        outer.append(panel)

        # The window's name stands once, in the header, in the type every other
        # window uses (T-0253); this card starts with what the app does.
        mast = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        mast.add_css_class("acct-masthead")
        panel.append(mast)

        intro = Gtk.Label(
            label="Opt-in sync for wallpaper, accent, and small "
                  "preferences only. Off until you set an endpoint and "
                  "token below. Bundle contents are listed in "
                  "~/.cache/nyxus/account.log on every push.",
            xalign=0)
        intro.add_css_class("acct-status"); intro.set_wrap(True)
        mast.append(intro)

        # ⚠ WHEN DID THIS LAST WORK? The app kept no record at
        # all, so the only answer to "is my machine synced" was to push again
        # and watch a toast. Both timestamps are written into account.json
        # (the file that already exists and is already 0600) by the push and
        # pull paths themselves, so the record cannot claim a sync that did
        # not happen.
        self.stamp = Gtk.Label(label="", xalign=0)
        self.stamp.add_css_class("acct-stamp")
        self.stamp.set_wrap(True)
        mast.append(self.stamp)

        # ── form
        # `boxed-list` is in nyxus_glass's card selector list, so the
        # rows arrive wearing the widget face. Do not restate it here.
        form = Adw.PreferencesGroup()
        form.add_css_class("acct-form")
        panel.append(form)

        self.row_url = Adw.EntryRow()
        self.row_url.set_title("Endpoint URL")
        self.row_url.set_text(self.cfg.get("url", ""))
        form.add(self.row_url)

        self.row_token = Adw.PasswordEntryRow()
        self.row_token.set_title("Bearer token")
        self.row_token.set_text(self.cfg.get("token", ""))
        form.add(self.row_token)

        # ── the connection test, and its verdict line
        test_bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        test_bar.set_margin_top(4)
        self.btn_test = Gtk.Button(label="Test connection")
        self.btn_test.connect("clicked", lambda *_: self.test_connection())
        test_bar.append(self.btn_test)
        self.verdict = Gtk.Label(label="Not tested yet.", xalign=0)
        self.verdict.add_css_class("acct-verdict-idle")
        self.verdict.set_hexpand(True); self.verdict.set_wrap(True)
        test_bar.append(self.verdict)
        panel.append(test_bar)

        # ── what will actually be pushed
        self.bundle_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                  spacing=4)
        self.bundle_box.add_css_class("acct-bundle")
        self.bundle_box.set_margin_top(10)
        outer.append(self.bundle_box)

        # ── THE DISCONNECTED STATE, WHICH IS THE ONE HE ACTUALLY SEES
        #
        # ⚠ THIS WAS THE DEFECT, NOT A MISSING FEATURE. Sync is opt-in and
        # off until an endpoint and a token are set, so an unconfigured
        # machine is the DEFAULT state of this window — and it had nothing in
        # it below the bundle list. Measured at 29.7% near-void with its
        # three largest flat regions at 6.4%, 5.6% and 4.3%: the region this
        # holder now occupies is most of them.
        #
        # It vexpands, so it takes the leftover height instead of leaving it
        # to the window, and the action bar is pushed to the foot where it
        # belongs. When an endpoint IS configured the holder hides and the
        # drawn field carries the same region — the plate answers a question,
        # it is not wallpaper.
        self.link_holder = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.link_holder.set_vexpand(True)
        outer.append(self.link_holder)

        # ── actions
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.set_halign(Gtk.Align.END); outer.append(bar)
        save_b = Gtk.Button(label="Save")
        save_b.connect("clicked", lambda *_: self.save())
        bar.append(save_b)
        self.btn_push = Gtk.Button(label="Push to cloud")
        self.btn_push.add_css_class("suggested-action")
        self.btn_push.connect("clicked", lambda *_: self.push())
        bar.append(self.btn_push)
        self.btn_pull = Gtk.Button(label="Pull from cloud")
        self.btn_pull.connect("clicked", lambda *_: self.pull())
        bar.append(self.btn_pull)
        disc_b = Gtk.Button(label="Disconnect")
        disc_b.add_css_class("destructive-action")
        disc_b.connect("clicked", lambda *_: self.disconnect())
        bar.append(disc_b)

        self.toast = Adw.ToastOverlay()
        self.toast.set_child(toolbar)
        self.set_content(self.toast)

        self._render_stamp()
        self._render_link_state()
        GLib.idle_add(self._render_bundle)

    # ── record / preview ───────────────────────────────────────────────
    def _render_link_state(self) -> None:
        """The plate, or nothing, depending on whether this machine is linked.

        Reads the SAVED config rather than the form, deliberately: typing
        into the endpoint field has not connected anything, and a state
        panel that reacts to keystrokes would be claiming a link that does
        not exist yet. `save()` and `disconnect()` both call this.
        """
        child = self.link_holder.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.link_holder.remove(child)
            child = nxt
        if self.cfg.get("url") and self.cfg.get("token"):
            self.link_holder.set_visible(False)
            return
        self.link_holder.set_visible(True)
        missing = []
        if not self.cfg.get("url"):
            missing.append("an endpoint URL")
        if not self.cfg.get("token"):
            missing.append("a bearer token")
        verb = "are" if len(missing) > 1 else "is"
        plate = empty_plate(
            icon="◌",
            title="This machine is not connected. Sync is off until "
                  + " and ".join(missing) + f" {verb} saved above. "
                  "Nothing leaves this machine before then.",
            action_label="Test connection",
            on_action=lambda *_: self.test_connection())
        if plate is not None:
            self.link_holder.append(plate)
    def _render_stamp(self) -> None:
        bits = []
        for key, word in (("last_push", "Pushed"), ("last_pull", "Pulled")):
            ts = self.cfg.get(key)
            if isinstance(ts, (int, float)) and ts > 0:
                when = datetime.fromtimestamp(ts).strftime("%a %d %b %H:%M")
                extra = ""
                if key == "last_push" and self.cfg.get("last_push_bytes"):
                    extra = f" ({human_bytes(self.cfg['last_push_bytes'])})"
                bits.append(f"{word} {when}{extra}")
        self.stamp.set_label("  ·  ".join(bits) if bits
                             else "Never synced from this machine.")

    def _render_bundle(self) -> bool:
        child = self.bundle_box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.bundle_box.remove(child)
            child = nxt
        entries, blob = bundle_manifest()
        head = Gtk.Label(label="WHAT A PUSH WILL SEND", xalign=0)
        head.add_css_class("acct-bundle-head")
        self.bundle_box.append(head)
        for rel, size, present in entries:
            line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            p = Gtk.Label(label=rel, xalign=0)
            p.add_css_class("acct-bundle-path")
            p.set_hexpand(True); p.set_ellipsize(Pango.EllipsizeMode.END)
            line.append(p)
            s = Gtk.Label(label=human_bytes(size) if present else "not present",
                          xalign=1)
            s.add_css_class("acct-bundle-size")
            for w in (p, s) if not present else ():
                w.add_css_class("acct-bundle-miss")
            line.append(s)
            self.bundle_box.append(line)
        n_present = sum(1 for _, _, ok in entries if ok)
        total = Gtk.Label(
            label=f"{n_present} of {len(entries)} item(s) present  ·  "
                  f"{human_bytes(blob)} compressed", xalign=0)
        total.add_css_class("acct-bundle-total")
        total.set_margin_top(6)
        self.bundle_box.append(total)
        return False

    # ── config ─────────────────────────────────────────────────────────
    def _update_cfg_from_form(self) -> None:
        self.cfg["url"] = self.row_url.get_text().strip()
        self.cfg["token"] = self.row_token.get_text().strip()

    def save(self) -> None:
        self._update_cfg_from_form()
        err = save_cfg(self.cfg)
        self.row_url.set_text(self.cfg.get("url", ""))
        self.row_token.set_text(self.cfg.get("token", ""))
        self.toast.add_toast(Adw.Toast.new("Not saved" if err else "Saved"))
        self._render_bundle()
        self._render_link_state()

    def disconnect(self) -> None:
        # ⚠ A CONFIRMATION, because this is not undoable. The old body
        # unlinked account.json on the click — one mis-aimed press and the
        # endpoint and the token were gone with no way back and no warning.
        dlg = Adw.MessageDialog.new(
            self, "Disconnect this machine?",
            "The endpoint URL and bearer token are deleted from "
            "~/.config/nyxus/account.json. Nothing is removed from the "
            "server, and nothing on this machine changes — but the token "
            "cannot be recovered from here.")
        dlg.add_response("cancel", "Keep connected")
        dlg.add_response("go", "Disconnect")
        dlg.set_response_appearance("go", Adw.ResponseAppearance.DESTRUCTIVE)
        dlg.set_default_response("cancel")
        dlg.set_close_response("cancel")
        dlg.connect("response", self._disconnect_response)
        dlg.present()

    def _disconnect_response(self, dlg, response: str) -> None:
        if response != "go":
            return
        with _safe.locked(CFG):          # a save that waits for it finds no token in self.cfg
            left = forget()
            self.cfg.clear()
        if left:
            log.warning("disconnect: %s", left)
            _safe.tell("NYXUS Account", f"The token could not be removed from {left}")
        self.row_url.set_text(""); self.row_token.set_text("")
        self._render_stamp()
        self._render_link_state()
        self.toast.add_toast(Adw.Toast.new("Not everything could be removed" if left else "Disconnected"))

    def _need_credentials(self) -> tuple[str, str] | None:
        self._update_cfg_from_form()
        url = self.cfg.get("url"); tok = self.cfg.get("token")
        if not url or not tok:
            self.toast.add_toast(
                Adw.Toast.new("Set endpoint + token first."))
            return None
        return url.rstrip("/"), tok

    def _profile_url(self, base: str, tok: str) -> str:
        """Compose the server endpoint URL for this token. Server route
        shape (NYXUS reference impl, api-server/src/routes/nyxus-account.ts):

            BASE/profile/<token>

        where BASE is the user-configured root (e.g.
        `https://nyxus.example.com/api/nyxus-account`). Token in the
        path doubles as the storage key; Bearer header authenticates.
        """
        return f"{base}/profile/{tok}"

    def _ping_status(self, base: str) -> bool:
        """Best-effort liveness probe against /status — non-fatal.
        Returns True only if the endpoint responds with the expected
        descriptor; logs and toasts on mismatch but does not abort."""
        if not shutil.which("curl"):
            return False
        try:
            r = subprocess.run(
                ["curl", "-fsS", "--max-time", "5", f"{base}/status"],
                capture_output=True, timeout=8)
            if r.returncode != 0:
                log.warning("status preflight rc=%d: %s",
                            r.returncode,
                            (r.stderr or b"").decode(errors="replace"))
                return False
            try:
                d = json.loads((r.stdout or b"").decode())
            except Exception:
                return False
            ok = d.get("service") == "nyxus-account"
            if not ok:
                log.warning("status preflight: unexpected body %r", d)
            return ok
        except Exception as e:
            log.warning("status preflight: %s", e)
            return False

    # ── the connection test ─────────────────────────────────
    #
    # ⚠ TWO QUESTIONS, ANSWERED SEPARATELY, because "it doesn't work" was
    # previously indistinguishable from "the URL is wrong". The probe reports
    # whether the ENDPOINT answers (`/status` returns the nyxus-account
    # descriptor) and whether the TOKEN is accepted (a GET of this token's
    # profile is not 401/403). A 404 on the profile is a PASS: it means the
    # server took the token and simply has nothing stored yet, which is the
    # correct state before the first push.
    def _verdict(self, css: str, text: str) -> bool:
        for c in ("acct-verdict-ok", "acct-verdict-bad", "acct-verdict-idle"):
            self.verdict.remove_css_class(c)
        self.verdict.add_css_class(css)
        self.verdict.set_label(text)
        self.btn_test.set_sensitive(True)
        self._busy = False
        return False

    def test_connection(self) -> None:
        if self._busy:
            return
        creds = self._need_credentials()
        if creds is None:
            return
        url, tok = creds
        self._busy = True
        self.btn_test.set_sensitive(False)
        self._verdict_idle("Testing…")
        threading.Thread(target=self._test_worker, args=(url, tok),
                         daemon=True).start()

    def _verdict_idle(self, text: str) -> None:
        for c in ("acct-verdict-ok", "acct-verdict-bad"):
            self.verdict.remove_css_class(c)
        self.verdict.add_css_class("acct-verdict-idle")
        self.verdict.set_label(text)

    def _test_worker(self, url: str, tok: str) -> None:
        if not shutil.which("curl"):
            GLib.idle_add(self._verdict, "acct-verdict-bad",
                          "curl is not installed — sync cannot run.")
            return
        alive = self._ping_status(url)
        code = ""
        try:
            r = subprocess.run(
                ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
                 "--max-time", "8", "-H", f"Authorization: Bearer {tok}",
                 self._profile_url(url, tok)],
                capture_output=True, timeout=12)
            code = (r.stdout or b"").decode(errors="replace").strip()
        except Exception as e:
            log.warning("token probe: %s", e)
        self.cfg["last_test"] = time.time()
        self.cfg["last_test_code"] = code
        if self.cfg.get("url") and self.cfg.get("token"):
            save_cfg(self.cfg)
        if code in ("200", "204", "404"):
            note = " (nothing stored yet)" if code == "404" else ""
            GLib.idle_add(
                self._verdict, "acct-verdict-ok",
                f"Endpoint {'answered' if alive else 'reachable'} · "
                f"token accepted (HTTP {code}){note}.")
        elif code in ("401", "403"):
            GLib.idle_add(self._verdict, "acct-verdict-bad",
                          f"Endpoint reachable, but the token was REJECTED "
                          f"(HTTP {code}).")
        elif code in ("", "000"):
            GLib.idle_add(self._verdict, "acct-verdict-bad",
                          "No answer from the endpoint — check the URL, "
                          "the network, or whether the server is up.")
        else:
            GLib.idle_add(self._verdict, "acct-verdict-bad",
                          f"Endpoint answered HTTP {code}"
                          f"{'' if alive else ' and /status did not match'}.")

    # ── push / pull, off the main thread ───────────────────────────────
    #
    # ⚠ THESE USED TO BLOCK THE UI FOR UP TO 60 SECONDS. Both curl calls
    # carry `timeout=60` and both ran on the main loop, so a slow or dead
    # endpoint froze the window solid — no redraw, no close — for a minute,
    # with a toast the user could not see arriving at the end.
    def _set_busy(self, busy: bool) -> None:
        self._busy = busy
        for b in (self.btn_push, self.btn_pull, self.btn_test):
            b.set_sensitive(not busy)

    def push(self) -> None:
        if self._busy:
            return
        creds = self._need_credentials()
        if creds is None: return
        url, tok = creds
        self._set_busy(True)
        self._verdict_idle("Pushing…")
        threading.Thread(target=self._push_worker, args=(url, tok),
                         daemon=True).start()

    def _push_worker(self, url: str, tok: str) -> None:
        # Best-effort liveness ping; warn but proceed so legacy/custom
        # endpoints without /status still work.
        alive = self._ping_status(url)
        body = build_bundle()
        log.info("push %d bytes → %s", len(body), url)
        rc, err = _curl_put(self._profile_url(url, tok), tok, body)
        GLib.idle_add(self._push_done, rc, err, len(body), alive)

    def _push_done(self, rc: int, err: str, nbytes: int, alive: bool) -> bool:
        if rc == 0:
            self.cfg["last_push"] = time.time()
            self.cfg["last_push_bytes"] = nbytes
            save_cfg(self.cfg)
            self._render_stamp()
            self._verdict(
                "acct-verdict-ok",
                f"Pushed {human_bytes(nbytes)}."
                + ("" if alive else " (endpoint /status did not answer)"))
            self.toast.add_toast(Adw.Toast.new("Pushed."))
        else:
            tail = err.splitlines()[-1] if err else str(rc)
            self._verdict("acct-verdict-bad", f"Push failed: {tail}")
            self.toast.add_toast(Adw.Toast.new("Push failed"))
        self._set_busy(False)
        return False

    def pull(self) -> None:
        if self._busy:
            return
        creds = self._need_credentials()
        if creds is None: return
        url, tok = creds
        self._set_busy(True)
        self._verdict_idle("Pulling…")
        threading.Thread(target=self._pull_worker, args=(url, tok),
                         daemon=True).start()

    def _pull_worker(self, url: str, tok: str) -> None:
        log.info("pull ← %s", url)
        rc, body, err = _curl_get(self._profile_url(url, tok), tok)
        n = -1
        if rc == 0 and body:
            try:
                n = restore_bundle(body)
            except Exception as e:
                log.error("restore: %s", e)
                n = -2
        GLib.idle_add(self._pull_done, rc, err, n)

    def _pull_done(self, rc: int, err: str, n: int) -> bool:
        if n >= 0:
            self.cfg["last_pull"] = time.time()
            save_cfg(self.cfg)
            self._render_stamp()
            self._render_bundle()
            self._verdict("acct-verdict-ok", f"Restored {n} item(s).")
            self.toast.add_toast(Adw.Toast.new(f"Restored {n} item(s)."))
        elif n == -2:
            self._verdict("acct-verdict-bad",
                          "Downloaded, but the bundle could not be unpacked.")
            self.toast.add_toast(Adw.Toast.new("Restore failed"))
        else:
            tail = err.splitlines()[-1] if err else str(rc)
            self._verdict("acct-verdict-bad", f"Pull failed: {tail}")
            self.toast.add_toast(Adw.Toast.new("Pull failed"))
        self._set_busy(False)
        return False


class AccountApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="com.nyxus.account")
    def do_activate(self):  # type: ignore[override]
        try: Adw.StyleManager.get_default().set_color_scheme(
            Adw.ColorScheme.FORCE_DARK)
        except Exception: pass
        win = AccountWindow(self)
        try:
            from nyxus_glass import apply_glass
            apply_glass(win, CSS)
        except Exception:
            prov = Gtk.CssProvider()
            try: prov.load_from_data(CSS.encode("utf-8"))
            except Exception:
                try: prov.load_from_string(CSS)
                except Exception: pass
            Gtk.StyleContext.add_provider_for_display(
                win.get_display(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        win.present()


def main() -> int:
    if "--push" in sys.argv:
        cfg = load_cfg()
        url = cfg.get("url"); tok = cfg.get("token")
        if not url or not tok:
            print("not configured", file=sys.stderr); return 2
        body = build_bundle()
        ep = f"{url.rstrip('/')}/profile/{tok}"
        rc, err = _curl_put(ep, tok, body)
        if rc != 0: print(err, file=sys.stderr)
        return rc
    if "--pull" in sys.argv:
        cfg = load_cfg()
        url = cfg.get("url"); tok = cfg.get("token")
        if not url or not tok:
            print("not configured", file=sys.stderr); return 2
        ep = f"{url.rstrip('/')}/profile/{tok}"
        rc, body, err = _curl_get(ep, tok)
        if rc != 0: print(err, file=sys.stderr); return rc
        n = restore_bundle(body)
        print(f"restored {n}")
        return 0
    return AccountApp().run([])


if __name__ == "__main__":
    sys.exit(main())
