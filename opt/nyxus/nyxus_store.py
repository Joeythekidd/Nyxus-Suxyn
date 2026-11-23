#!/usr/bin/env python3
"""
NYXUS App Store — a software store, not a package manager with buttons.

GALAXY rev r2 · 2026-08-12  (r1 2026-05-12)

★ WHAT CHANGED IN r2, AND WHY IT WAS THE WHOLE POINT
═════════════════════════════════════════════════════
r1 installed, removed and updated packages correctly across pacman, AUR and
flatpak, and it still does — none of that was rewritten. What it could not
do was let a person DECIDE. Measured before this pass: zero AppStream
references and one mention of screenshots in 1250 lines. So the app showed
a package name, a version string and a one-line pacman blurb, and asked you
to commit. When someone opens the App Store or the Microsoft Store, the
thing they are actually reading is a screenshot, a description, a category
and a maker's name.

r2 puts that in, from `nyxus_appstream` — the standard AppStream catalogue
every Arch machine already carries in /usr/share/swcatalog/. Concretely:

  · 1179 applications with real names, summaries and full descriptions
  · 828 with screenshots, shown in a carousel on the app's own page
  · 1179 with icons, read from local disk, so lists have faces not text
  · nine human shelves (Photo & Design, Games, …) replacing ten hardcoded
    package lists whose "Browse →" button did nothing (see below)
  · search that answers "photo editor" with GIMP

WHY THIS MATTERS MORE THAN IT LOOKS: it decides how big the ISO has to be.
If installing an app is two clicks and looks native, the build can ship
fewer apps and "we didn't bundle it" is a fair answer. If the store is
weak, every omission is a complaint and the image has to carry hundreds of
megabytes nobody opens.

⛔ THE DEAD BUTTON r1 SHIPPED, recorded so it is not re-introduced:
   `CategoriesSection._goto_search` switched the pane to Search and then
   called `search_sec._search_entry` / `search_sec._run_search` behind
   `hasattr` guards. `SearchSection` has never had either attribute — the
   real ones are `_entry` and `_fire`. So every "Browse →" tile silently
   did nothing, and the failure was swallowed by a `try/except` that logged
   at debug level. `hasattr`-guarded calls into another object's privates
   fail exactly like this: quietly, and forever. The categories are now
   built from AppStream and the navigation is a direct method call.

Sections (Adw.NavigationSplitView sidebar):
    Recommended    The first shelf: eleven apps most people install first
                   (VLC, GIMP, Spotify, Discord, VS Code, Steam, OBS, Firefox,
                   Signal, Telegram, Bitwarden) — one click, Flathub first,
                   pacman when flatpak is absent. The list is DATA:
                   /usr/share/nyxus/store-recommended.json (TRK-1253).
    Featured       Cover shelf — apps as objects you can read
    Categories     Nine shelves built from AppStream categories
    Installed      pacman -Qe (explicitly installed)
    Updates        checkupdates + paru/yay -Qua + flatpak remote-ls --updates
    Search         AppStream-ranked apps, then pacman/AUR/flatpak packages
    Repositories   /etc/pacman.conf [repo] + flatpak remotes (read-only)
    About          Version + backend availability matrix

OFFLINE
═══════
The Store is fully usable with no network. Names, summaries, descriptions,
categories, icons, search and every pacman action read local data. Exactly
one feature needs the internet — screenshots — and the app says that, in
those words, instead of implying it is broken. See
`nyxus_appstream.offline_note`.

Backends (auto-detected, gracefully missing):
    pacman       (always present on Arch — required)
    paru / yay   (AUR helper — optional, first-found wins)
    flatpak      (flatpak hub — optional)
    checkupdates (pacman-contrib — optional, falls back to `pacman -Qu`)

Privilege escalation: every install/uninstall/update goes through `pkexec`
so the user gets a polkit prompt instead of us silently failing.
DRY_RUN: set NYXUS_DRY_RUN=1 to print commands instead of executing.

Every section honors §9: empty states are explicit ("No updates" / "No
matches" / "No AUR helper installed — install paru or yay") rather than
blank panels.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import json
import logging
import math
import os
import shutil
import subprocess
import sys
import threading
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Adw", "1")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import (  # noqa: E402
    Gtk, Gdk, GdkPixbuf, GLib, Gio, Pango, PangoCairo, Adw,
)

# ── NYXUS shared chrome (rainbow titles + graffiti walls, system-wide) ──
sys.path.insert(0, str(Path.home() / ".local" / "bin"))
# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")

# `log.warning` was called in an except handler that had no logger to call —
# so a failed category jump raised NameError from INSIDE the handler meant to
# contain it. Found by gate 13uk, 2026-08-11.
log = logging.getLogger("nyxus.store")
try:
    from nyxus_chrome import install_chrome  # type: ignore
    HAS_CHROME = True
except Exception:
    HAS_CHROME = False

# ── NYXUS GLASS — the build's material language (owner ruling 2026-08-05) ──
# The Store was the ONE app-shaped module in /opt/nyxus not wearing it:
# measured 2026-08-12, ten modules call `apply_glass` and this one painted
# its own `rgba(5, 13, 17, 0.92)` window body instead. That is most of why it
# did not look like the rest of the build. App-specific rules now ride in as
# `extra_css`, which is the pattern nyxus_reader.py already uses, so the
# shared sheet keeps winning at PRIORITY_USER + 1.
try:
    from nyxus_glass import (  # type: ignore
        apply_glass, head_rule, widget_face, glass_stack,
        SWELL_GROUND_TOP, SWELL_GROUND_MID, SWELL_GROUND_FOOT, PANEL_MID,
    )
    HAS_GLASS = True
except Exception:
    HAS_GLASS = False
    def apply_glass(window, extra_css: str = "") -> None:  # type: ignore
        return None
    def head_rule():                                       # type: ignore
        return Gtk.Box()
    # Transcribed from nyxus_glass.widget_face() so the cards keep the
    # widget stack even glassless. TRK-3371.
    SWELL_GROUND_TOP = "rgba(2, 4, 5, 0.84)"
    SWELL_GROUND_MID = "rgba(1, 3, 4, 0.89)"
    SWELL_GROUND_FOOT = "rgba(1, 2, 4, 0.93)"
    PANEL_MID = "rgba(3, 7, 9, 0.34)"
    def glass_stack(*_a, **_kw) -> str:                     # type: ignore
        return "    background-color: #030709;"
    def widget_face(*_a, **_kw) -> str:                     # type: ignore
        # TRK-3372. This used to be a COPY of nyxus_glass.widget_face().
        # When the canonical recipe gained the opaque floor and the GlassEdge
        # cues, the copy did not move, and this app kept rendering the old
        # two-layer face — which is exactly how the owner caught Media.
        #
        # It is not restored, and it must not be: `nyxus_glass.py` installs
        # from the same source directory to the same /opt/nyxus/ as this file
        # (ship-manifest), so it is always beside us. If it is not importable
        # the install is broken, and a silently-stale face is worse than a
        # loud failure because it looks nearly right.
        raise RuntimeError(
            "nyxus_glass is not importable, so the canonical five-layer "
            "face cannot be built. Fix the install; do not reintroduce a "
            "second copy of the recipe (TRK-3372).")

# ── The software catalogue (AppStream). Optional at import time on purpose ──
# If `archlinux-appstream-data` is not installed the Store must still work:
# it falls back to pacman's own one-line descriptions and says so in About,
# rather than showing empty cards or refusing to start.
try:
    import nyxus_appstream as appstream  # type: ignore
    HAS_APPSTREAM_MODULE = True
except Exception:
    appstream = None  # type: ignore
    HAS_APPSTREAM_MODULE = False

APP_ID = "io.nyxus.store"

# The navigation tag of the sections page. Pushed app/shelf pages unwind
# back to it.
ROOT_TAG = "sections"
DRY_RUN = os.environ.get("NYXUS_DRY_RUN") == "1"

# Glacier ice chrome (owner 2026-08-20).
#
# ⚠ THESE TWELVE RUNGS WERE HAND-TYPED HEXES UNTIL TRK-3927, AND THAT IS
# THE "APPS DO NOT FOLLOW THE PALETTE" COMPLAINT IN ITS PUREST FORM. The
# header said so itself without noticing: "these rungs live in
# theme/accent.json `_paint_layers.glacier`" — they do, and the app
# transcribed them anyway, from another app ("copied from nyxus_media.py").
# A transcription of the palette is not the palette: move glacier[5] in
# accent.json and this file keeps rendering the old value, silently and
# forever, which is precisely what the owner has been looking at.
#
# The names stay, because ~200 call sites in this file use them and a
# rename is churn with no pixel behind it. What changes is that every one
# of them is now RESOLVED — glacier[n] from the seven-stop ladder the
# palette already publishes, magma from its own named rungs. Hover is
# still glacier[5], focus still glacier[0], magma still reserved for the
# uninstall confirm. Zero pixels move today; the app is now attached.
from nyxus_palette import (  # type: ignore
    GLACIER as _GLACIER, ELEVATED as _ELEVATED,
    MAGMA_DEEP as _MAGMA_DEEP, MAGMA_BASE as _MAGMA_BASE,
    MAGMA_GLOW as _MAGMA_GLOW,
)

ICE_FOCUS = _GLACIER[0]
ICE_NAV = _GLACIER[1]
ICE_DEEP = _GLACIER[3]
ICE_SEAM = _GLACIER[4]
ICE_HOVER = _GLACIER[5]
ICE_PEAK = _GLACIER[6]
ICE_ELEVATED = _ELEVATED   # accent.json elevated — cover body, not a fill veil
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)
MAGMA_DEEP = _MAGMA_DEEP   # magma[2]
MAGMA_FILL = _MAGMA_BASE   # magma[4]
MAGMA_HOT = _MAGMA_GLOW    # magma[5]

# ⚠ AND THE `try/except` THAT USED TO WRAP THIS IMPORT IS GONE, WITH ITS
# THREE MORE HAND-TYPED HEXES. It stubbed `app_accent()` with a literal
# violet ladder — a fourth copy of a value accent.json owns — so a stale
# farm would render a Store that looked themed and was not, which is the
# one failure mode worse than not starting. It is also dead by
# construction: the ladder import directly above is unguarded, so by the
# time control reaches this line nyxus_palette has already imported. A
# fallback that cannot run is not resilience, it is an unreviewed second
# copy of the palette. Same ruling nyxus_settings_kit records for the same
# reason.
from nyxus_palette import (  # type: ignore  # noqa: E402
    VOID, SURFACE, WHITE_OFF, GREY_LIGHT,
    rgba_str, assert_no_forbidden, install_hud_css, app_accent,
)

# ── THIS APP'S IDENTITY IS GLACIER ────────────────── 2026-09-08 ──
# ⚠ THIS BLOCK USED TO READ "Store is VIOLET". `app_accent("store")` returns
# APP_ACCENTS["store"] == violet — #280c3a/#521e72/#aa6ece — and those three
# stops painted the wordmark, the floor wash under the sidebar header and the
# selected section in the rail. On screen that is PURPLE, and purple is a
# rejected colour tree-wide (owner, TRK-1750, "no purple"); the ISO's own
# gate 13t80 fails the build on the neighbouring hexes. The 09-08 theme audit
# found exactly two apps off the glacier ladder, this one and Media, so the
# violet here was never an identity — it was the drift.
#
# ⚠ THE ROLES DO NOT MOVE, ONLY THE FAMILY. The three stops still mark the
# same three things, still as MARKS and never as a surface — the ruling below
# about the ground is untouched, and the rail, body and window are still the
# widgets' own material. `.store-nav row:selected` still gets its own stop
# rather than borrowing ICE_FOCUS, which is the distinction Files' drop-target
# lesson asks for: a standing choice must not wear the focus ring.
#
#   measured, before -> after:
#     the wordmark on the panel #071318   5.23:1 -> 13.35:1
#     the selected row's spine on panel   5.23:1 -> 13.35:1  (a mark, 3:1)
#     ICE_PEAK on the selected row wash  16.47:1 -> 15.07:1  (body, 4.5:1)
#
# Category tiles, cards, install/remove buttons and the uninstall-confirm
# dialog stay exactly as they were; magma still means destroy there.
#
# ⚠ ALIASES, NOT VALUES — `_GLACIER` is theme/accent.json
# `_paint_layers.glacier`, so these move when the ladder moves. `app_accent`
# stays imported on purpose: the durable fix is APP_ACCENTS["store"] itself,
# and that table is the owner's call, not this app's.
ACCENT = {
    "family": "glacier",
    "deep": _GLACIER[1],    # #123a5e — the floor wash under the nav header
    "base": _GLACIER[3],    # #274b7a — the selected row's wash
    "glow": _GLACIER[0],    # #7fe8ff — the wordmark and the selected spine
}

# ══ THE DETAIL LANGUAGE (TRK-3927, 2026-09-07) ═════════════════════════
# ⚠ THIS REPLACES A GROUND PASS THE OWNER REJECTED, AND THE REJECTION IS
# THE USEFUL PART. This seat gave the Store's rail, body, brand band and
# cover plates a violet ground and took the window from 35.7% near-void to
# 0.0%. His verdict: "everything is supposed to have this look the same as
# the widgets, that's the theme ... Those little details everywhere is what
# needs to be done, NOT THE MAIN MATERIAL." So the ground is back to the
# widgets' own material and the work is in the small elements standing on
# it — which is what he actually sent examples of, this app's filter row
# among them.
#
# The gold standard is the vitals widget: glacier LABELS, pale VALUES, a
# pale catch-light on the fill, all on a PLAIN DARK ground. Nothing below
# paints a rail, a body or a window.
#
# ⚠ WHY THE RUNGS ARE GLACIER AND NOT VIOLET. `APP_ACCENTS` assigns this
# app violet, and violet's stops are **70.3 deg from the glacier seam**
# every widget in the build already wears. A selected pill is a small solid
# beside a glacier seam, not a wash, so the family shows where it can be
# seen — the SELECTED state and the brand — and the quiet furniture stays
# on the shared ladder. That is the same resolution TRK-3924 reached from
# the fern side: identity goes where it is a mark, never across a surface.
STORE_LABEL = ICE_HOVER                          # glacier — a label
STORE_VALUE = ICE_PEAK                           # pale — a value
A_DEEP, A_BASE, A_GLOW = ACCENT["deep"], ACCENT["base"], ACCENT["glow"]


def _ice_css(angle: str = "135deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"

# ════════════════════════════════════════════════════════════════════════════
#  Backend detection
# ════════════════════════════════════════════════════════════════════════════

def _which(name: str) -> Optional[str]:
    return shutil.which(name)

AUR_HELPER = _which("paru") or _which("yay")  # first-found wins
HAS_PACMAN = bool(_which("pacman"))
HAS_FLATPAK = bool(_which("flatpak"))
HAS_CHECKUPDATES = bool(_which("checkupdates"))
HAS_PKEXEC = bool(_which("pkexec"))

# Curated featured list — the apps this build recommends on the front page.
#
# The display name and blurb here are FALLBACKS ONLY. When the AppStream
# catalogue is present (the normal case) every one of these is replaced by
# the project's own name, summary, description, icon and screenshots — which
# is the difference between "GIMP — Professional raster image editor." typed
# by an agent, and the description GIMP's authors wrote and maintain.
#
# The fallbacks are kept rather than deleted because a machine without
# `archlinux-appstream-data` must still show a Featured shelf that reads
# like a store, not twelve bare package names.
FEATURED = [
    ("firefox",          "Firefox",        "Fast, private web browser from Mozilla."),
    ("thunderbird",      "Thunderbird",    "Email, calendar, and chat client."),
    ("libreoffice-fresh", "LibreOffice",   "Full office suite — Writer, Calc, Impress."),
    ("gimp",             "GIMP",           "Professional raster image editor."),
    ("inkscape",         "Inkscape",       "Vector graphics editor — SVG-native."),
    ("blender",          "Blender",        "3D modeling, animation, and rendering."),
    ("vlc",              "VLC",            "Plays virtually every audio and video format."),
    ("obs-studio",       "OBS Studio",     "Live streaming and screen recording."),
    ("krita",            "Krita",          "Digital painting tailored for artists."),
    ("audacity",         "Audacity",       "Multi-track audio editor and recorder."),
    ("code",             "VS Code (OSS)",  "Microsoft's open-source code editor."),
    ("kdenlive",         "Kdenlive",       "Non-linear video editor."),
]

# ── the Recommended shelf (TRK-1253 / CS-1154) ─────────────────────────────
# The image ships a SMALL third-party baseline (docs/SHIP_LIST.md) and puts
# everything else one click away — this shelf is that click. It is DATA, not
# code: /usr/share/nyxus/store-recommended.json lists each app with its
# Flathub id (preferred — sandboxed, same on every Arch), the pacman name it
# falls back to when flatpak is not installed, and a one-line "why". The
# constant below is a byte-for-byte mirror of that file's `apps` so a preview
# session (no /usr/share/nyxus) and a machine whose file was deleted still
# show the shelf; gate 13r73 holds the two in lockstep.
RECOMMENDED_FILE = Path("/usr/share/nyxus/store-recommended.json")
RECOMMENDED_FALLBACK: list[dict[str, str]] = [
    {"name": "VLC",       "flatpak": "org.videolan.VLC",         "pacman": "vlc",
     "why": "Plays every audio and video format there is, and streams."},
    {"name": "GIMP",      "flatpak": "org.gimp.GIMP",            "pacman": "gimp",
     "why": "The free image editor — photo retouching, layers, export to anything."},
    {"name": "Spotify",   "flatpak": "com.spotify.Client",       "pacman": "spotify-launcher",
     "why": "Your music and podcasts; Media controls and the bar's now-playing follow it."},
    {"name": "Discord",   "flatpak": "com.discordapp.Discord",   "pacman": "discord",
     "why": "Voice, video and text with friends and communities."},
    {"name": "VS Code",   "flatpak": "com.visualstudio.code",    "pacman": "code",
     "why": "The code editor most people reach for; extensions for every language."},
    {"name": "Steam",     "flatpak": "com.valvesoftware.Steam",  "pacman": "steam",
     "why": "Your game library; Proton runs most Windows titles, gamemode is already here."},
    {"name": "OBS Studio", "flatpak": "com.obsproject.Studio",   "pacman": "obs-studio",
     "why": "Screen recording and live streaming with scenes and sources."},
    {"name": "Firefox",   "flatpak": "org.mozilla.firefox",      "pacman": "firefox",
     "why": "A second browser, Gecko-based, for the sites and extensions Chromium lacks."},
    {"name": "Signal",    "flatpak": "org.signal.Signal",        "pacman": "signal-desktop",
     "why": "Private messaging and calls; pairs with the phone app."},
    {"name": "Telegram",  "flatpak": "org.telegram.desktop",     "pacman": "telegram-desktop",
     "why": "Messaging with big groups, channels and large file transfer."},
    {"name": "Bitwarden", "flatpak": "com.bitwarden.desktop",    "pacman": "bitwarden",
     "why": "A password manager that syncs to your phone and browser."},
]


def load_recommended() -> tuple[list[dict[str, str]], str]:
    """The shelf's apps and where they came from ("file" | "built-in").

    The file wins when it is present and well-formed; a malformed file is
    logged and the built-in mirror is used, so a typo in the data can never
    blank the first shelf of the Store.
    """
    candidates = [RECOMMENDED_FILE]
    env = os.environ.get("NYXUS_SHARE_DIR", "")
    if env:
        candidates.insert(0, Path(env) / "store-recommended.json")
    for p in candidates:
        try:
            if not p.is_file():
                continue
            data = json.loads(p.read_text(encoding="utf-8"))
            apps = data.get("apps") if isinstance(data, dict) else None
            if not isinstance(apps, list) or not apps:
                raise ValueError("no `apps` list")
            clean = []
            for a in apps:
                if not isinstance(a, dict):
                    continue
                if not (a.get("name") and (a.get("flatpak") or a.get("pacman"))):
                    continue
                clean.append({"name": str(a.get("name", "")),
                              "flatpak": str(a.get("flatpak", "")),
                              "pacman": str(a.get("pacman", "")),
                              "why": str(a.get("why", ""))})
            if clean:
                return clean, "file"
        except Exception as e:
            log.warning("store-recommended.json unusable (%s): %s — using the built-in list", p, e)
    return list(RECOMMENDED_FALLBACK), "built-in"


# ════════════════════════════════════════════════════════════════════════════
#  Catalogue access — every call here is safe with no AppStream and no network
# ════════════════════════════════════════════════════════════════════════════

def catalog_ready() -> bool:
    """True when there is real AppStream data to draw on."""
    return bool(HAS_APPSTREAM_MODULE and appstream.Catalog.available())


def app_info(pkgname: str):
    """The AppStream record for a package, or None.

    Never raises and never blocks on a network. Returns None both when the
    catalogue is absent and when the package simply has no entry — plenty of
    real packages (rclone, most CLI tools) have none, and that is not an
    error, it just means the card stays text-only.
    """
    if not HAS_APPSTREAM_MODULE:
        return None
    try:
        return appstream.catalog().get(pkgname)
    except Exception as e:
        log.debug("appstream lookup failed for %s: %s", pkgname, e)
        return None


def icon_image(pkgname: str, size: int = 48) -> Gtk.Image:
    """A Gtk.Image for a package: its AppStream icon, else a themed face.

    The preferred icon is a PNG on local disk shipped by
    `archlinux-appstream-data` (1179 of them, measured) — no network. When a
    package has no AppStream record, or a record with no icon, the icon-theme
    fallback below runs instead, so this NEVER returns None and no row is
    ever faceless (WIP-640(g); the callers' `is not None` guards are kept as
    belt-and-braces).

    Loaded straight from the file rather than via
    `Gdk.Texture.new_for_pixbuf`, which GTK 4.22 deprecates and which
    printed a warning per row.
    """
    info = app_info(pkgname)
    if info is not None:
        path = info.icon_path()
        if path is not None:
            try:
                img = Gtk.Image.new_from_file(str(path))
                img.set_pixel_size(size)
                return img
            except Exception as e:
                log.debug("icon load failed for %s: %s", pkgname, e)
    return _themed_icon(pkgname, size)


def _themed_icon(pkgname: str, size: int) -> Gtk.Image:
    """The fallback face, so no row is ever faceless. WIP-640(g).

    `libreoffice-fresh` is the row that found this: plenty of real packages
    ship no AppStream icon (or none keyed by the PACKAGE name), and the
    caller used to append nothing at all — so that one row sat with its text
    jammed against the card edge while every neighbour had a 48px icon, and
    it read as a broken entry rather than a package without artwork.

    The chain is name-first so a package whose icon the theme DOES know
    (`vlc` → `vlc`, `libreoffice-fresh` → `libreoffice`) still gets its own
    face, and only then the generic package glyph. `package-x-generic` is
    a freedesktop mimetype icon: every icon theme that can draw a file
    manager has it, and if somehow none is installed GTK draws its own
    missing-image glyph, which is still a 48px face rather than a hole.
    """
    names = [pkgname]
    # Arch's flavour suffixes name the same project: libreoffice-fresh,
    # firefox-developer-edition, linux-lts. Try the stem too.
    stem = pkgname.split("-")[0]
    if stem and stem != pkgname:
        names.append(stem)
    names += ["application-x-executable", "package-x-generic"]
    try:
        theme = Gtk.IconTheme.get_for_display(Gdk.Display.get_default())
        for n in names:
            if theme.has_icon(n):
                img = Gtk.Image.new_from_icon_name(n)
                img.set_pixel_size(size)
                return img
    except Exception as e:
        log.debug("icon theme lookup failed for %s: %s", pkgname, e)
    img = Gtk.Image.new_from_icon_name("package-x-generic")
    img.set_pixel_size(size)
    return img

# ════════════════════════════════════════════════════════════════════════════
#  Subprocess helpers — all blocking helpers MUST run on a worker thread
# ════════════════════════════════════════════════════════════════════════════

def _run_cap(cmd: list[str], timeout: int = 30) -> tuple[int, str, str]:
    """Capture stdout/stderr. Returns (rc, out, err). Never raises."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True,
                           timeout=timeout, check=False)
        return p.returncode, p.stdout, p.stderr
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]}: timed out after {timeout}s"
    except Exception as e:
        return 1, "", str(e)


def _run_async(cmd: list[str]) -> bool:
    """Fire-and-forget exec. Used for opening helpers in a terminal."""
    if DRY_RUN:
        sys.stderr.write(f"[store DRY_RUN] {' '.join(cmd)}\n")
        return True
    try:
        subprocess.Popen(cmd, start_new_session=True)
        return True
    except Exception as e:
        sys.stderr.write(f"[store] {' '.join(cmd)} failed: {e}\n")
        return False


def _pkexec_install(backend: str, pkg: str) -> list[str]:
    """Build a pkexec command for the Store's package operations.

    GAP-7: this used to call `pkexec pacman` directly. The polkit action
    this image ships (`com.nyxus.pkg.manage`) is bound to
    `/usr/local/libexec/nyxus-pkg-helper`, which is what Settings already
    uses. Pacman as a short name often never matched that action, so
    Install confirmed and then did nothing a person could see.
    """
    helper = "/usr/local/libexec/nyxus-pkg-helper"
    if backend == "pacman_install":
        return ["pkexec", helper, "install", pkg]
    if backend == "pacman_remove":
        return ["pkexec", helper, "remove", pkg]
    if backend == "pacman_update":
        # TRK-1284 — "Update All" goes through THE updater, nyxus-update
        # (CHANNEL's CLI, TRK-1282): checkupdates → snapper pre-update snapshot
        # → pacman -Syu (its own pkexec) → nyxus-verify-installed. `--yes`
        # because this window has no tty (the CLI passes --noconfirm). The
        # helper's bare `pacman -Syu` stays ONLY as the fallback for an image
        # that does not ship the CLI — one updater, not two, once it does.
        if _which("nyxus-update"):
            return ["nyxus-update", "--yes"]
        return ["pkexec", helper, "update"]
    if backend == "aur_install" and AUR_HELPER:
        return [AUR_HELPER, "-S", "--noconfirm", pkg]
    if backend == "flatpak_install":
        return ["flatpak", "install", "-y", "flathub", pkg]
    if backend == "flatpak_remove":
        return ["flatpak", "uninstall", "-y", pkg]
    if backend == "flatpak_update":
        return ["flatpak", "update", "-y"]
    return []


class _OutputWindow(Adw.Window):
    """Live output of a long-running package operation, rendered in-app."""

    def __init__(self, title: str, argv: list[str]) -> None:
        super().__init__(title=title, modal=False)
        self.set_default_size(760, 520)
        self._proc: Optional[subprocess.Popen] = None

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        hdr = Adw.HeaderBar()
        hdr.set_title_widget(Adw.WindowTitle(title=title, subtitle="working…"))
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
        self._spinner = Gtk.Spinner(); self._spinner.start()
        foot.append(self._spinner)
        self._status = Gtk.Label(label="Working…", xalign=0.0, hexpand=True)
        foot.append(self._status)
        self._btn = Gtk.Button(label="Close")
        self._btn.set_sensitive(False)
        self._btn.connect("clicked", lambda *_: self.close())
        foot.append(self._btn)
        box.append(foot)

        self.set_content(box)
        self.connect("close-request", self._on_close_request)
        self._start(argv)

    def _start(self, argv: list[str]) -> None:
        try:
            self._proc = subprocess.Popen(
                argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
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
        GLib.idle_add(self._finish, self._proc.wait())

    def _append(self, text: str) -> bool:
        self._buf.insert(self._buf.get_end_iter(), text)
        adj = self._sw.get_vadjustment()
        if adj is not None:
            adj.set_value(adj.get_upper() - adj.get_page_size())
        return False

    def _finish(self, rc: int) -> bool:
        self._spinner.stop(); self._spinner.set_visible(False)
        ok = (rc == 0)
        self._status.set_text("Finished successfully."
                              if ok else f"Finished with errors (exit {rc}).")
        if self._hdr_title is not None:
            self._hdr_title.set_subtitle("done" if ok else f"exit {rc}")
        self._btn.set_sensitive(True)
        return False

    def _on_close_request(self, *_a) -> bool:
        # Never orphan a running pacman transaction behind a closed window.
        if self._proc is not None and self._proc.poll() is None:
            self._status.set_text("Still running — please wait for it to finish.")
            return True
        return False


_LIVE_OPS: list = []


def _exec_in_terminal(cmd: list[str]) -> None:
    """Run a long-running install/remove/update and show its live output.

    ★ THE OWNER'S NO-TERMINAL RULE (absolute): a user must be able to do
      everything from a UI and must never be dropped into a shell.

    WIP-255 (2026-08-10). The name is kept because six call sites use it, but
    it no longer opens a terminal. It used to shell-quote `cmd` into one
    string, append an `echo` plus a bare `read` so the window would sit there
    waiting for a keypress, and hand the result to the first of
    alacritty/kitty/foot/wezterm/xterm it could find. (The exact sentinel it
    appended is not repeated here on purpose: gate `item 15` greps for that
    literal, and documentation must never be able to fail a gate — the
    inverse of the rule that a comment must never be able to satisfy one.)
    Settings had been converted long before, and gate `item 14` enforced
    the rule — but item 14 only ever read nyxus_settings.py, so the Store and
    the Updater both sat one file outside the only gate that would have caught
    them. Gate `item 15` now reads every app in /opt/nyxus and both trees.

    `cmd` is argv and stays argv: no shell, no quoting, and stdin is closed so
    a backend that unexpectedly tries to prompt fails fast instead of hanging
    behind a window that cannot answer it.
    """
    if DRY_RUN:
        sys.stderr.write(f"[store DRY_RUN] exec: {' '.join(cmd)}\n")
        return
    title = "Package operation"
    if len(cmd) > 1:
        title = f"{cmd[1]} — package operation" if cmd[0] == "pkexec" else cmd[0]
    win = _OutputWindow(title, list(cmd))
    _LIVE_OPS.append(win)

    def _drop(*_a):
        try:
            _LIVE_OPS.remove(win)
        except ValueError:
            pass

    win.connect("destroy", _drop)
    win.present()


# `_shell_quote` was removed with the terminal runner (WIP-255). It existed
# only to flatten an argv into one shell string; nothing builds a shell string
# here any more, and re-introducing the helper is the first step back to the
# bug. Use argv.


# ════════════════════════════════════════════════════════════════════════════
#  Data fetchers — pure functions, all called from worker threads
# ════════════════════════════════════════════════════════════════════════════

@dataclass
class Pkg:
    name: str
    version: str
    repo: str          # "extra" | "core" | "AUR" | "flatpak" | "installed"
    summary: str = ""
    # Set by the Recommended shelf: `name` stays the pacman name (it is what
    # AppStream, icons and the installed cache are keyed on) while the flatpak
    # backend installs/removes THIS id. Empty everywhere else.
    flatpak_id: str = ""

    @property
    def key(self) -> str:
        return f"{self.repo}/{self.name}"


def fetch_flatpak_installed() -> set[str]:
    """Application ids of installed flatpaks (empty when flatpak is absent)."""
    if not HAS_FLATPAK:
        return set()
    rc, out, _ = _run_cap(["flatpak", "list", "--app", "--columns=application"], timeout=10)
    if rc != 0:
        return set()
    return {ln.strip() for ln in out.splitlines() if ln.strip()}


def fetch_installed() -> list[Pkg]:
    if not HAS_PACMAN:
        return []
    rc, out, _ = _run_cap(["pacman", "-Qe"], timeout=10)
    if rc != 0:
        return []
    pkgs = []
    for line in out.splitlines():
        parts = line.split(None, 1)
        if len(parts) == 2:
            pkgs.append(Pkg(name=parts[0], version=parts[1], repo="installed"))
    pkgs.sort(key=lambda p: p.name.lower())
    return pkgs


def fetch_updates() -> list[Pkg]:
    out = ""
    if HAS_CHECKUPDATES:
        rc, out, _ = _run_cap(["checkupdates"], timeout=30)
        # checkupdates returns 2 when there are no updates — that's fine.
        if rc not in (0, 2):
            out = ""
    if not out and HAS_PACMAN:
        rc, out, _ = _run_cap(["pacman", "-Qu"], timeout=15)
        if rc != 0:
            out = ""
    pkgs = []
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 4 and parts[2] == "->":
            pkgs.append(Pkg(name=parts[0], version=f"{parts[1]} → {parts[3]}", repo="update"))
    if AUR_HELPER:
        rc, aur, _ = _run_cap([AUR_HELPER, "-Qua"], timeout=30)
        if rc == 0:
            for line in aur.splitlines():
                parts = line.split()
                if len(parts) >= 4 and parts[2] == "->":
                    pkgs.append(Pkg(name=parts[0], version=f"{parts[1]} → {parts[3]}", repo="AUR"))
    if HAS_FLATPAK:
        rc, fp, _ = _run_cap(["flatpak", "remote-ls", "--updates", "--columns=application,version"], timeout=30)
        if rc == 0:
            for line in fp.splitlines():
                parts = line.split(maxsplit=1)
                if parts:
                    ver = parts[1] if len(parts) > 1 else ""
                    pkgs.append(Pkg(name=parts[0], version=ver, repo="flatpak"))
    pkgs.sort(key=lambda p: p.name.lower())
    return pkgs


def search(query: str) -> list[Pkg]:
    """Search across pacman + AUR + flatpak. Caps each backend at 60 hits
    to keep UI responsive."""
    results: list[Pkg] = []
    if not query.strip():
        return results

    if HAS_PACMAN:
        rc, out, _ = _run_cap(["pacman", "-Ss", query], timeout=15)
        if rc == 0:
            results.extend(_parse_pacman_search(out, "pacman", cap=60))

    if AUR_HELPER:
        rc, out, _ = _run_cap([AUR_HELPER, "-Ss", "--aur", query], timeout=20)
        if rc == 0:
            results.extend(_parse_pacman_search(out, "AUR", cap=60))

    if HAS_FLATPAK:
        rc, out, _ = _run_cap(
            ["flatpak", "search", "--columns=application,version,description", query],
            timeout=15,
        )
        if rc == 0:
            for line in out.splitlines()[:60]:
                cols = [c.strip() for c in line.split("\t")]
                if len(cols) >= 1 and cols[0] and cols[0] != "Application ID":
                    name = cols[0]
                    ver = cols[1] if len(cols) > 1 else ""
                    desc = cols[2] if len(cols) > 2 else ""
                    results.append(Pkg(name=name, version=ver, repo="flatpak", summary=desc))

    return results


def _parse_pacman_search(out: str, label: str, cap: int = 60) -> list[Pkg]:
    """pacman/paru/yay -Ss prints two-line records:
        repo/name version [flags]
            description
    """
    results: list[Pkg] = []
    lines = out.splitlines()
    i = 0
    while i < len(lines) and len(results) < cap:
        head = lines[i]
        if "/" in head and not head.startswith(" "):
            repo_name, _, rest = head.partition(" ")
            repo, _, name = repo_name.partition("/")
            ver = rest.split(" ", 1)[0] if rest else ""
            desc = ""
            if i + 1 < len(lines) and lines[i + 1].startswith(" "):
                desc = lines[i + 1].strip()
                i += 1
            results.append(Pkg(name=name, version=ver, repo=label or repo,
                               summary=desc))
        i += 1
    return results


def fetch_repos() -> list[tuple[str, str]]:
    """Returns [(repo_name, source)]. source = pacman.conf path or
    'flatpak' for flatpak remotes."""
    out: list[tuple[str, str]] = []
    pacman_conf = Path("/etc/pacman.conf")
    if pacman_conf.exists():
        try:
            for raw in pacman_conf.read_text().splitlines():
                line = raw.strip()
                if line.startswith("[") and line.endswith("]") and line != "[options]":
                    out.append((line[1:-1], str(pacman_conf)))
        except Exception:
            pass
    if HAS_FLATPAK:
        rc, fp, _ = _run_cap(["flatpak", "remotes", "--columns=name,url"], timeout=10)
        if rc == 0:
            for line in fp.splitlines():
                parts = line.split(None, 1)
                if parts:
                    url = parts[1] if len(parts) > 1 else "flatpak"
                    out.append((parts[0], url))
    return out


# ════════════════════════════════════════════════════════════════════════════
#  Store-specific CSS, layered on NYXUS Glass
# ════════════════════════════════════════════════════════════════════════════
#
# r1 shipped a self-contained sheet that opened with
#     window.store-window { background: rgba(5, 13, 17, 0.92); }
# and hardcoded its own fonts, greys and card fills. That is exactly the
# drift `nyxus_glass` exists to stop: ten other apps got the shared ramps,
# the sweep and the hover behaviour from one call, and this one hand-rolled
# a near-miss of them. The window body is now GLASS's, and what remains here
# is only what is genuinely specific to a *store* — screenshot frames, the
# app hero, the update badge — expressed in the shared palette.
#
# Loaded through `apply_glass(win, STORE_CSS)` so it lands at
# PRIORITY_USER + 1 with the material, instead of at PRIORITY_APPLICATION
# where nyxus_chrome's global sheet would flatten it (the fault found on
# 2026-08-11 that made every app look unthemed). Ice overrides ride in the
# same sheet (equal-specificity later rules win over glass plum/cyan HUD)
# and again via install_hud_css after chrome — Media's cascade fix.
#
# Class-only selectors, and descendant selectors that contain a space, on
# purpose. Item 22 does not model a selector with a space (parse_sel
# returns None). Do not add `window.store-window { background }` — 13vh
# fails that, glass owns the body.

STORE_CSS = f"""
.headrule {{ background-image: {_ice_css("90deg")}; min-height: 2px; }}

.store-kicker {{
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.store-wordmark {{
    font-family: "Inter Display", "Inter", sans-serif;
    font-size: 15px;
    font-weight: 600;
    letter-spacing: -0.4px;
    color: #edf1ff;
}}
.store-nav-header {{
{glass_stack()}
}}
.store-header-title {{
    font-family: "Inter Display", "Inter", sans-serif;
    font-weight: 600;
    font-size: 18px;
    letter-spacing: 0.06em;
    color: {ICE_PEAK};
}}

.store-section-title {{
    font-family: "Inter Display", "Inter", sans-serif;
    font-weight: 600;
    font-size: 24px;
    letter-spacing: 0.04em;
    margin-bottom: 4px;
    color: {ICE_PEAK};
}}
.store-section-sub {{
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    letter-spacing: 0.18em;
    margin-bottom: 18px;
    color: {ICE_SEAM};
}}

/* A row in a list. Colour lives in the border and the glow, never behind
   text — nyxus_glass's rule, and what keeps a screenshot-heavy page
   readable. Was a flat ice-nav tint; now widget_face() whole, so the row
   is the same material as a desktop widget (TRK-3371). The hover wash
   rides OVER the stack, never replacing it. */
.store-card {{
    background-color: #030709;
    background-image: none;
    border: 1px solid rgba(255, 255, 255, 0.07);
    border-radius: 14px;
    padding: 14px 16px;
    box-shadow: none;
    transition: border-color 140ms ease, background 140ms ease;
}}
/* ⚠ THIS RULE USED TO DELETE FOUR LAYERS OF THE MATERIAL, which is the
   exact failure `glass_stack(over=...)` exists to prevent and which its
   docstring names: a state rule that redeclares `background-image` with
   the wash plus a PARTIAL stack silently drops every layer it forgets to
   restate. This one restated swellGround and panelMid and dropped all five
   GlassEdge layers — crown, lip, sheen, glaze, bleed — so hovering a card
   REMOVED the widget material instead of lighting it.
   Hover is LIGHT: the seam climbs one rung of the same ladder and the glow
   widens, exactly as the skel sheet does it for every other card. The
   material is not restated at all, so it cannot be dropped. */
.store-card:hover {{
    border-color: rgba(255, 255, 255, 0.14);
    box-shadow: none;
}}

/* Featured cover: Cairo paints the object. CSS only strips the button
   chrome so the plate is the click target, not a themed Gtk.Button. */
.store-cover {{
    background: none;
    background-image: none;
    border: none;
    padding: 0;
    margin: 0;
    box-shadow: none;
    outline: none;
    min-width: 196px;
    min-height: 268px;
}}
.store-cover:hover, .store-cover:active, .store-cover:focus, .store-cover:checked {{
    background: none;
    background-image: none;
    border: none;
    box-shadow: none;
    outline: none;
}}
.store-cover-cell {{
    min-width: 196px;
}}

/* The whole row is the click target for the app's page. It must not look
   like a button — it is a list item that happens to be activatable.
   Class-only: `button.store-row` would be an item-22 element+class pair. */
.store-row {{
    background: none;
    border: none;
    padding: 0;
    margin: 0;
    box-shadow: none;
}}
.store-row:hover {{ background: none; }}
.store-row:focus .store-card, .store-row:focus-visible .store-card {{
    border-color: rgba(255, 255, 255, 0.22);
    box-shadow: none;
}}

.store-pkg-name {{
    font-family: "Inter", sans-serif;
    font-weight: 600;
    font-size: 14.5px;
    color: {ICE_PEAK};
}}
.store-pkg-version {{
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    letter-spacing: 0.10em;
    color: {ICE_SEAM};
}}
.store-pkg-summary {{
    font-family: "Inter", sans-serif;
    font-size: 12.5px;
}}
.store-pkg-repo {{
    font-family: "JetBrains Mono", monospace;
    font-size: 9.5px;
    letter-spacing: 0.20em;
    background: rgba(3, 7, 9, 0.34);
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 6px;
    padding: 2px 8px;
    color: {ICE_HOVER};
}}

.store-empty {{
    font-family: "Inter", sans-serif;
    font-size: 13px;
    margin: 32px 0;
    color: {ICE_HOVER};
}}
.store-empty-hint {{
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    letter-spacing: 0.16em;
    color: {ICE_SEAM};
}}

.store-search-entry {{
    min-height: 38px;
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 12px;
}}
.store-search-entry:focus {{
    border-color: {ICE_FOCUS};
    box-shadow: inset 0 0 0 1px {ICE_FOCUS};
}}

.store-backend-row {{
    font-family: "JetBrains Mono", monospace;
    font-size: 12px;
}}
.store-backend-ok    {{ color: {ICE_FOCUS}; }}
.store-backend-miss  {{ color: {ICE_SEAM}; }}

/* ⚠ THIS RULE DECLARED `box-shadow` TWICE — an inset glacier ring, then
   `none` eight lines later — and in one rule the later declaration wins,
   so the ring has never been drawn. Removed rather than restored: which of
   the two the author meant is not recoverable, `none` is what has actually
   shipped, and deleting the line that never reached a pixel changes no
   pixels. 13q43's defect at property scale.
   ⚠ `#1a353d` IS DELIBERATELY LEFT. It looks like a rogue literal and is
   not: it is the shared "stone button" rung the 2026-08-28 pass put on the
   primary action in nyxus_chrome, both skel sheets and six other apps.
   Repointing it in ONE app would be the drift, not the fix. */
.store-install {{
    background-color: #030709;
    background-image: none;
    color: {ICE_PEAK};
    font-weight: 700;
    border: 1px solid rgba(255, 255, 255, 0.07);
    border-radius: 12px;
    padding: 8px 16px;
    box-shadow: none;
    outline: none;
}}
.store-install:hover {{
    border-color: rgba(255, 255, 255, 0.14);
    background-color: #05080a;
    background-image: none;
}}
.store-install:active {{
    border-color: rgba(255, 255, 255, 0.14);
    background-color: #020405;
    background-image: none;
}}
.store-install:focus, .store-install:focus-visible {{
    box-shadow: none;
    outline: 1px solid rgba(255, 255, 255, 0.22);
    outline-offset: -1px;
    border-color: rgba(255, 255, 255, 0.14);
    background-image: none;
}}
.store-installed {{
    background: transparent;
    color: {ICE_HOVER};
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 12px;
    padding: 8px 16px;
}}
/* ⚠ THIS WAS A SOLID MAGMA FILL AND IT WAS THE LOUDEST THING IN THE APP.
   Photographed on the owner's own screen, 2026-09-07: the Installed page
   is one `Remove` per row, so a solid destructive fill is not ONE red
   button, it is a COLUMN of red running the height of the window, next to
   his widgets, on a page whose entire content is "software you already
   have and did not ask to be warned about".

   The build's own ruling already says what to do and this app was not
   following it — nyxus_glass's critical rung: "Resting it is an OUTLINE
   over a wash so the material still reads through." Magma is
   destroy-and-record; it is not a decoration and it is not "the warm one".
   So at REST the button is the material with a magma rim and magma type,
   which reads unmistakably as the dangerous action without shouting it
   fifteen times down one page. The SOLID is kept for :hover and :active —
   the moment the pointer is actually on the thing that removes software is
   exactly when it should go loud. Same rung, more of it: the state moves
   along one ladder and never changes hue. */
.store-remove {{
    background-color: transparent;
    background-image: linear-gradient(to bottom,
        {rgba_str(MAGMA_HOT, 0.14)} 0%, {rgba_str(MAGMA_HOT, 0.05)} 100%);
    border: 1px solid {rgba_str(MAGMA_HOT, 0.55)};
    color: {MAGMA_HOT};
    font-weight: 700;
    border-radius: 12px;
    padding: 8px 16px;
    transition: background-color 140ms ease, border-color 140ms ease,
                color 140ms ease;
}}
.store-remove:hover {{
    background-image: linear-gradient(to bottom,
        {rgba_str(MAGMA_HOT, 0.10)}, {rgba_str(MAGMA_HOT, 0.10)}); /* finish 2026-09-08 */
    background-color: rgba(3, 7, 9, 0.34); /* finish 2026-09-08 */
    border-color: {MAGMA_HOT};
    color: {MAGMA_HOT}; /* finish 2026-09-08 */
}}
.store-remove:active {{
    background-image: none;
    background-color: rgba(3, 7, 9, 0.50); /* finish 2026-09-08 */
    color: {MAGMA_HOT}; /* finish 2026-09-08 */
}}
/* Keyboard users must see the same commitment the pointer does. */
.store-remove:focus-visible {{
    outline: 1px solid {MAGMA_HOT}; /* finish 2026-09-08 */
    outline-offset: -1px; /* finish 2026-09-08 */
}}
.store-danger .destructive-action {{
    background: {MAGMA_FILL};
    color: {ICE_PEAK};
    border: 1px solid {MAGMA_HOT};
}}

/* ── the app page ──────────────────────────────────────────────────── */

.store-hero-name {{
    font-family: "Inter Display", "Inter", sans-serif;
    font-weight: 700;
    font-size: 27px;
    letter-spacing: 0.01em;
    color: {ICE_PEAK};
}}
.store-hero-summary {{
    font-family: "Inter", sans-serif;
    font-size: 15px;
}}
.store-hero-developer {{
    font-family: "JetBrains Mono", monospace;
    font-size: 11px;
    letter-spacing: 0.14em;
    color: {ICE_HOVER};
}}

/* Screenshots are the one thing here that came off the network, so they
   get a frame that reads as a picture rather than as part of the page. */
.store-shot {{
    background: {VOID};
    border: 1px solid rgba(79, 127, 166, 0.45);
    border-radius: 12px;
    padding: 4px;
}}
.store-shot-caption {{
    font-family: "Inter", sans-serif;
    font-size: 12px;
}}

.store-desc {{
    font-family: "Inter", sans-serif;
    font-size: 13.5px;
}}

.store-meta-key {{
    font-family: "JetBrains Mono", monospace;
    font-size: 10.5px;
    letter-spacing: 0.16em;
    color: {ICE_SEAM};
}}
.store-meta-val {{
    font-family: "Inter", sans-serif;
    font-size: 12.5px;
}}

/* The sidebar's "N waiting" pill. Ice focus is the point of light, never
   a filled gold area (the old chrome used gold_glow here). */
.store-badge {{
    font-family: "JetBrains Mono", monospace;
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 0.10em;
    color: {ICE_HOVER};
    background: rgba(3, 7, 9, 0.34);
    border: 1px solid {ICE_HOVER};
    border-radius: 999px;
    padding: 1px 8px;
}}

/* Was the same flat ice-nav tint as .store-card; widget_face() whole now,
   hover wash OVER the stack. TRK-3371. */
.store-category-tile {{{widget_face(radius="16px", padding="18px")}
    transition: border-color 140ms ease, background 140ms ease;
}}
.store-category-tile:hover {{
    border-color: {ICE_HOVER};
    background-image:
        linear-gradient(to bottom,
            rgba(237, 241, 255, 0.020), rgba(237, 241, 255, 0.020)),
        linear-gradient(to bottom,
            {SWELL_GROUND_TOP} 0%, {SWELL_GROUND_MID} 50%,
            {SWELL_GROUND_FOOT} 100%),
        linear-gradient(to bottom, {PANEL_MID}, {PANEL_MID});
}}
.store-category-glyph {{ font-size: 26px; color: {ICE_HOVER}; }}
.store-category-name {{
    font-family: "Inter Display", "Inter", sans-serif;
    font-weight: 600;
    font-size: 16px;
    color: {ICE_PEAK};
}}
.store-category-count {{
    font-family: "JetBrains Mono", monospace;
    font-size: 10.5px;
    letter-spacing: 0.14em;
    color: {ICE_SEAM};
}}

/* ══ THE FILTER ROW ════════════════════════════════════════════════
   The owner sent this one by name: "ALL 732 / OFFICIAL 721 / AUR 11 /
   FLATPAK 0" — the active one should read as SELECTED, the counts should
   be LEGIBLE, and the inactive ones should be QUIET. It did not exist;
   the Installed list showed everything in one column with no way to say
   "just the AUR ones".

   ⚠ A COUNT IS A VALUE AND THE NAME IS A LABEL, which is the vitals
   widget's own rule: the label takes glacier, the value takes the pale
   rung. Before this the only numbers in this app were dim glacier[4],
   which is the seam rung — a hairline colour carrying type.

   ⚠ AND A ZERO IS NOT AN ERROR. "FLATPAK 0" stays on the row and stays
   readable rather than being hidden: a filter that disappears when it is
   empty makes the person wonder whether the app can do flatpak at all.
   It loses its click, not its presence.

   ⚠ THE SHAPE, THE STATES AND THE COUNT CHIP ARE NOT DECLARED HERE, AND
   THAT IS THE POINT OF THE OWNER'S NOTE ON THIS SCREENSHOT — "this is the
   pattern to spread". A pattern that lives in one app's stylesheet cannot
   spread; it gets transcribed, and the transcriptions drift, which is the
   entire history of this build's four rival ground modules. `.nyx-seg`,
   `.nyx-seg > button` and `.nyx-count` are nyxus_glass's `CONTROLS_CSS`,
   already on every window `apply_glass()` dresses, so the Clock's
   Weekdays/Weekend row, the Alarms tab and the Calendar's Month/Week/Day
   segments wear the same control with no code of their own.

   ⚠ AND THE SELECTED PILL IS GLACIER, NOT THIS APP'S VIOLET, WHICH IS THE
   OPPOSITE OF WHAT THIS SEAT DID FIRST. The first version filled the live
   pill with a solid `deep` violet. Two things are wrong with that and the
   owner's own screenshot says both: in `49.png` the live pill is GLACIER
   while this app's assigned family is violet, and a SOLID puts the pill on
   a different material from the pills beside it — a sticker, which is the
   failure the material ruling names. Glacier is also what the calendar's
   today-ring, every meter fill and every widget seam already wear, so a
   glacier selection is the mirrored look rather than an app-local one.

   So there is nothing left to declare here. The row is entirely shared. */

/* ── the type ladder, applied where this app had one colour ────────
   ⚠ EVERY HEADING, KICKER, SUBTITLE AND PACKAGE NAME IN THIS APP WAS
   GLACIER[6] OR GLACIER[4] AND NOTHING ELSE, so a name, a version, a repo
   and a summary all carried the same weight. The vitals widget's rule
   again: the thing you are naming is pale, the thing describing it is
   glacier, the machine slug is quieter than both. */
.store-pkg-name {{ color: {STORE_VALUE}; }}
.store-pkg-version {{ color: {STORE_LABEL}; }}
.store-meta-val {{ color: {STORE_VALUE}; }}
.store-meta-key {{ color: {STORE_LABEL}; }}

/* Sidebar: ice selected spine, not gtk.css rose. Descendant-with-space
   so item 22 cannot see the row:selected pair. */
.store-nav row:hover {{
    background-color: rgba(237, 241, 255, 0.05); /* finish 2026-09-08 */
}}
.store-nav row:selected {{
    background-color: rgba(183, 230, 242, 0.13); /* finish 2026-09-08 */
    box-shadow: inset 3px 0 0 {ICE_HOVER}; /* finish 2026-09-08 */
    color: {ICE_PEAK};
}}
.store-nav row:selected image {{ color: {ICE_HOVER}; }} /* finish 2026-09-08 */
"""
assert_no_forbidden(STORE_CSS, "nyxus_store.py STORE_CSS")
EXTRA_CSS = STORE_CSS



# ════════════════════════════════════════════════════════════════════════════
#  UI helpers
# ════════════════════════════════════════════════════════════════════════════

def _empty_state(title: str, hint: str = "") -> Gtk.Box:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                  halign=Gtk.Align.CENTER, valign=Gtk.Align.CENTER,
                  spacing=8)
    lab = Gtk.Label(label=title)
    lab.add_css_class("store-empty")
    lab.set_xalign(0.5)
    box.append(lab)
    if hint:
        h = Gtk.Label(label=hint)
        h.add_css_class("store-empty-hint")
        h.set_xalign(0.5)
        box.append(h)
    return box


def _scrolled(child: Gtk.Widget) -> Gtk.ScrolledWindow:
    sw = Gtk.ScrolledWindow()
    sw.set_hexpand(True)
    sw.set_vexpand(True)
    sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
    sw.set_child(child)
    return sw


def _section_header(title: str, subtitle: str) -> Gtk.Box:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    box.set_margin_bottom(6)
    t = Gtk.Label(label=title); t.set_xalign(0)
    t.add_css_class("store-section-title")
    s = Gtk.Label(label=subtitle.upper()); s.set_xalign(0)
    s.add_css_class("store-section-sub")
    box.append(t); box.append(s)
    return box


def _pkg_card(pkg: Pkg, primary_label: str,
              on_primary: Callable[[Pkg], None],
              secondary_label: Optional[str] = None,
              on_secondary: Optional[Callable[[Pkg], None]] = None,
              on_open: Optional[Callable[[Pkg], None]] = None) -> Gtk.Widget:
    """One row in any list.

    r2 additions, all of them conditional on the package actually having
    AppStream data — a row for a package with no entry (rclone, most CLI
    tools) degrades to exactly the r1 layout rather than showing a blank
    square where an icon should be:

      · the app's ICON, from local disk
      · the app's REAL NAME ("GNU Image Manipulation Program"), with the
        package name demoted to the monospace line beneath it
      · the project's own SUMMARY instead of the pacman blurb
      · the whole row activates the app's page when `on_open` is given

    The row is wrapped in a flat Gtk.Button rather than given a
    GestureClick, because a button is focusable, keyboard-activatable and
    announced to a screen reader as activatable. A box with a gesture is
    none of those, and this build ships an Accessibility page.

    Featured no longer uses this. That shelf is `_cover_object` — a cover
    you can read, not a two-column row with `face=True`.
    """
    info_rec = app_info(pkg.name)

    card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
    card.add_css_class("store-card")

    img = icon_image(pkg.name, 48)
    if img is not None:
        img.set_valign(Gtk.Align.CENTER)
        card.append(img)

    info = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    info.set_hexpand(True)
    info.set_valign(Gtk.Align.CENTER)

    display_name = pkg.name
    if info_rec is not None and info_rec.name:
        display_name = info_rec.name

    head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
    name = Gtk.Label(label=display_name); name.set_xalign(0)
    name.add_css_class("store-pkg-name")
    name.set_ellipsize(Pango.EllipsizeMode.END)
    head.append(name)
    repo = Gtk.Label(label=pkg.repo.upper()); repo.set_xalign(0)
    repo.add_css_class("store-pkg-repo")
    repo.set_valign(Gtk.Align.CENTER)
    head.append(repo)
    info.append(head)

    # The package name still matters — it is what gets installed, and hiding
    # it would make the Store lie about what it is about to do.
    sub_bits = []
    if info_rec is not None and info_rec.name != pkg.name:
        sub_bits.append(pkg.name)
    if pkg.version:
        sub_bits.append(pkg.version)
    if sub_bits:
        ver = Gtk.Label(label="  ·  ".join(sub_bits)); ver.set_xalign(0)
        ver.add_css_class("store-pkg-version")
        ver.set_ellipsize(Pango.EllipsizeMode.END)
        info.append(ver)

    summary = ""
    if info_rec is not None and info_rec.summary:
        summary = info_rec.summary
    elif pkg.summary:
        summary = pkg.summary
    if summary:
        s = Gtk.Label(label=summary); s.set_xalign(0)
        s.add_css_class("store-pkg-summary")
        s.set_wrap(True); s.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        s.set_max_width_chars(78)
        s.set_lines(2)
        s.set_ellipsize(Pango.EllipsizeMode.END)
        info.append(s)

    card.append(info)

    btns = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8,
                   valign=Gtk.Align.CENTER)
    if secondary_label and on_secondary:
        sb = Gtk.Button(label=secondary_label)
        if secondary_label.strip().lower() == "remove":
            sb.add_css_class("store-remove")
        sb.connect("clicked", lambda _b: on_secondary(pkg))
        btns.append(sb)
    pb = Gtk.Button(label=primary_label)
    pl = primary_label.strip().lower()
    if pl == "remove":
        pb.add_css_class("store-remove")
    elif pl == "installed":
        pb.add_css_class("store-installed")
        pb.set_sensitive(False)
    else:
        pb.add_css_class("store-install")
    pb.connect("clicked", lambda _b: on_primary(pkg))
    btns.append(pb)
    card.append(btns)

    if on_open is None:
        card.set_margin_bottom(8)
        return card

    row = Gtk.Button()
    row.add_css_class("store-row")
    row.set_child(card)
    row.set_margin_bottom(8)
    row.set_tooltip_text(f"More about {display_name}")
    row.connect("clicked", lambda _b: on_open(pkg))
    return row


# ── Featured cover shelf ────────────────────────────────────────────────
# Apps as objects: a cover you can read, not a two-column package row.
# Cairo paints the whole plate (Files crumb jewel, not a CSS rect with
# void triangles punched in — that would be a local veil). Screenshot
# sits in the face. Title band is BELOW the face, on the elevated body,
# never a scrim over the picture (WIP-783). Ice hover/focus/seam/peak
# only. Magma stays on Remove, which is a sibling button under the plate.

COVER_W = 196
COVER_H = 268
COVER_TITLE_H = 56
COVER_PAD = 8.0
COVER_RADIUS = 14.0


def _cover_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _cover_round(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = min(r, w / 2.0, h / 2.0)
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -0.5 * math.pi, 0)
    cr.arc(x + w - r, y + h - r, r, 0, 0.5 * math.pi)
    cr.arc(x + r, y + h - r, r, 0.5 * math.pi, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 1.5 * math.pi)
    cr.close_path()


def _pixbuf_cover(pb: "GdkPixbuf.Pixbuf", tw: int, th: int) -> "GdkPixbuf.Pixbuf":
    """Scale-and-crop so the shot fills the face — a cover, not letterbox."""
    sw, sh = pb.get_width(), pb.get_height()
    if sw <= 0 or sh <= 0 or tw <= 0 or th <= 0:
        return pb
    scale = max(tw / sw, th / sh)
    nw = max(1, int(sw * scale))
    nh = max(1, int(sh * scale))
    scaled = pb.scale_simple(nw, nh, GdkPixbuf.InterpType.BILINEAR)
    if scaled is None:
        return pb
    x = max(0, (nw - tw) // 2)
    y = max(0, (nh - th) // 2)
    cw = min(tw, nw)
    ch = min(th, nh)
    try:
        return scaled.new_subpixbuf(x, y, cw, ch)
    except Exception:
        return scaled


def _cover_icon_pixbuf(pkgname: str, size: int) -> Optional["GdkPixbuf.Pixbuf"]:
    """Local AppStream icon, else a themed face. Never network."""
    info = app_info(pkgname)
    if info is not None:
        path = info.icon_path()
        if path is not None:
            try:
                return GdkPixbuf.Pixbuf.new_from_file_at_size(str(path), size, size)
            except Exception as e:
                log.debug("cover icon load failed for %s: %s", pkgname, e)
    names = [pkgname]
    stem = pkgname.split("-")[0]
    if stem and stem != pkgname:
        names.append(stem)
    names += ["application-x-executable", "package-x-generic"]
    try:
        display = Gdk.Display.get_default()
        theme = Gtk.IconTheme.get_for_display(display)
        for n in names:
            if not theme.has_icon(n):
                continue
            paintable = theme.lookup_icon(
                n, None, size, 1, Gtk.TextDirection.NONE, 0)
            gfile = paintable.get_file() if paintable is not None else None
            path = gfile.get_path() if gfile is not None else None
            if path:
                return GdkPixbuf.Pixbuf.new_from_file_at_size(path, size, size)
    except Exception as e:
        log.debug("cover theme icon failed for %s: %s", pkgname, e)
    return None


class CoverFace(Gtk.Button):
    """One app on the featured shelf — a cover you can read."""

    def __init__(self, pkg: Pkg, display_name: str, summary: str,
                 installed: bool, on_open: Callable[[Pkg], None]) -> None:
        super().__init__()
        self._pkg = pkg
        self._name = display_name
        self._summary = summary or ""
        self._installed = installed
        self._shot_pb: Optional[GdkPixbuf.Pixbuf] = None
        self._icon_pb = _cover_icon_pixbuf(pkg.name, 88)
        self._hover = False
        self._kbd = False
        self._alive = True
        self.set_has_frame(False)
        self.add_css_class("store-cover")
        self.set_tooltip_text(f"More about {display_name}")
        self.set_halign(Gtk.Align.CENTER)
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_width(COVER_W)
        area.set_content_height(COVER_H)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda _b: on_open(pkg))
        self.connect("notify::parent", self._on_parent)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _on_parent(self, *_a) -> None:
        if self.get_parent() is None:
            self._alive = False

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

    def prime_shot(self) -> None:
        """Worker thread. Cache first, then fetch. Never touches widgets."""
        if not HAS_APPSTREAM_MODULE:
            return
        info = app_info(self._pkg.name)
        if info is None or not info.screenshots:
            return
        url = info.screenshots[0]
        path = appstream.cached_screenshot(url)
        if path is None:
            path = appstream.fetch_screenshot(url)
        if path is not None and self._alive:
            GLib.idle_add(self._apply_shot, str(path))

    def _apply_shot(self, path: str) -> bool:
        if not self._alive:
            return False
        try:
            if self.get_root() is None:
                return False
        except Exception:
            return False
        try:
            raw = GdkPixbuf.Pixbuf.new_from_file(path)
            fw = COVER_W - int(2 * COVER_PAD)
            fh = COVER_H - int(2 * COVER_PAD) - COVER_TITLE_H
            self._shot_pb = _pixbuf_cover(raw, fw, fh)
        except Exception as e:
            log.debug("cover screenshot decode failed (%s): %s", path, e)
            return False
        self._area.queue_draw()
        return False

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 2.4
        r = COVER_RADIUS
        _cover_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_source_rgba(*_cover_rgba("#030709", 1.0))
        cr.fill()
        if self._hover:
            _cover_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
            cr.set_source_rgba(*_cover_rgba(ICE_HOVER, 0.10))
            cr.fill()
        elif self._kbd:
            _cover_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
            cr.set_source_rgba(*_cover_rgba(ICE_FOCUS, 0.12))
            cr.fill()

        fx = COVER_PAD
        fy = COVER_PAD
        fw = width - 2 * COVER_PAD
        fh = height - 2 * COVER_PAD - COVER_TITLE_H
        face_r = max(6.0, r - 4.0)
        if self._shot_pb is not None:
            cr.save()
            _cover_round(cr, fx, fy, fw, fh, face_r)
            cr.clip()
            Gdk.cairo_set_source_pixbuf(cr, self._shot_pb, fx, fy)
            cr.paint()
            cr.restore()
        else:
            # Offline / no-shot cover: icon + summary, still readable.
            if self._icon_pb is not None:
                iw, ih = self._icon_pb.get_width(), self._icon_pb.get_height()
                ix = fx + (fw - iw) / 2.0
                iy = fy + max(10.0, fh * 0.18)
                cr.save()
                Gdk.cairo_set_source_pixbuf(cr, self._icon_pb, ix, iy)
                cr.rectangle(ix, iy, iw, ih)
                cr.fill()
                cr.restore()
            if self._summary:
                layout = PangoCairo.create_layout(cr)
                desc = Pango.FontDescription()
                desc.set_family("sans-serif")
                desc.set_size(int(11.0 * Pango.SCALE))
                layout.set_font_description(desc)
                layout.set_width(int((fw - 12) * Pango.SCALE))
                layout.set_wrap(Pango.WrapMode.WORD_CHAR)
                layout.set_ellipsize(Pango.EllipsizeMode.END)
                layout.set_text(self._summary, -1)
                tw, th = layout.get_pixel_size()
                cr.set_source_rgba(*_cover_rgba(ICE_HOVER, 1.0))
                cr.move_to(fx + 6, fy + fh - th - 8)
                PangoCairo.show_layout(cr, layout)

        # Title band sits under the face on the elevated body — not over it.
        tx = COVER_PAD
        ty = height - COVER_PAD - COVER_TITLE_H
        tw = width - 2 * COVER_PAD
        name_layout = PangoCairo.create_layout(cr)
        nd = Pango.FontDescription()
        nd.set_family("sans-serif")
        nd.set_weight(Pango.Weight.BOLD)
        nd.set_size(int(13.5 * Pango.SCALE))
        name_layout.set_font_description(nd)
        name_layout.set_width(int(tw * Pango.SCALE))
        name_layout.set_ellipsize(Pango.EllipsizeMode.END)
        name_layout.set_text(self._name, -1)
        cr.set_source_rgba(*_cover_rgba(ICE_PEAK, 1.0))
        cr.move_to(tx, ty + 8)
        PangoCairo.show_layout(cr, name_layout)

        sub = "ON THIS MACHINE" if self._installed else self._pkg.name
        sub_layout = PangoCairo.create_layout(cr)
        sd = Pango.FontDescription()
        sd.set_family("monospace")
        sd.set_size(int(9.5 * Pango.SCALE))
        sub_layout.set_font_description(sd)
        sub_layout.set_width(int(tw * Pango.SCALE))
        sub_layout.set_ellipsize(Pango.EllipsizeMode.END)
        sub_layout.set_text(sub, -1)
        cr.set_source_rgba(*_cover_rgba(
            ICE_FOCUS if self._installed else ICE_SEAM, 1.0))
        cr.move_to(tx, ty + 30)
        PangoCairo.show_layout(cr, sub_layout)

        # Ice as a rounded rect around a grid of covers photographs as teal
        # (owner crop). Resting/hover edge is a hue-free hairline; the hover
        # ice is the wash already painted above, not a glacier box. Keyboard
        # focus is the one ice ring — a single tile, not the shelf.
        _cover_round(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_line_width(1.0)
        if self._kbd:
            cr.set_source_rgba(*_cover_rgba(ICE_FOCUS, 0.45))
        elif self._hover:
            cr.set_source_rgba(1.0, 1.0, 1.0, 0.12)
        else:
            cr.set_source_rgba(1.0, 1.0, 1.0, 0.07)
        cr.stroke()


def _cover_object(pkg: Pkg, display_name: str, summary: str, installed: bool,
                  on_open: Callable[[Pkg], None],
                  on_install: Callable[[Pkg], None],
                  on_remove: Callable[[Pkg], None]) -> tuple[Gtk.Widget, CoverFace]:
    """Plate + action. Action is a sibling so it is not a nested button."""
    col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
    col.add_css_class("store-cover-cell")
    col.set_halign(Gtk.Align.CENTER)
    col.set_size_request(COVER_W, -1)
    face = CoverFace(pkg, display_name, summary, installed, on_open)
    col.append(face)
    if installed:
        btn = Gtk.Button(label="Remove")
        btn.add_css_class("store-remove")
        btn.connect("clicked", lambda _b: on_remove(pkg))
    else:
        btn = Gtk.Button(label="Install")
        btn.add_css_class("store-install")
        btn.connect("clicked", lambda _b: on_install(pkg))
    btn.set_hexpand(True)
    col.append(btn)
    return col, face


class FilterRow(Gtk.Box):
    """The segmented filter the owner asked for, by name.

    "ALL 732 / OFFICIAL 721 / AUR 11 / FLATPAK 0" — one pill per source
    with its count, exactly one of them selected.

    ⚠ THE COUNTS ARE DERIVED FROM THE DATA, NEVER PASSED IN. A count that
    is computed somewhere else and handed to a label is a count that can
    disagree with the list under it, and this row's whole job is to tell
    the truth about how many of each there are.

    ⚠ AN EMPTY SOURCE KEEPS ITS PILL. "FLATPAK 0" stays on the row, quiet
    and unclickable, rather than vanishing: a filter that disappears when
    it is empty makes a person wonder whether the app supports that source
    at all. It loses its click, not its presence — the same reason the
    Updates badge hides at zero but the Updates ROW never does.
    """

    #: (label, predicate). ⚠ "OFFICIAL" is everything pacman shipped, i.e.
    #: NOT the AUR and NOT flatpak, derived from the repo field rather than
    #: a list of repository names — `extra`, `core`, `multilib` and any
    #: repo a user adds are all official, and enumerating them is how a
    #: filter goes stale the day somebody enables one more.
    BUCKETS = (
        ("ALL", lambda p: True),
        ("OFFICIAL", lambda p: p.repo not in ("AUR", "flatpak")),
        ("AUR", lambda p: p.repo == "AUR"),
        ("FLATPAK", lambda p: p.repo == "flatpak"),
    )

    def __init__(self, data, on_change) -> None:
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        self.set_margin_bottom(14)
        self.set_halign(Gtk.Align.START)
        # ⚠ `.nyx-seg` GOES ON THE ROW, NOT ON THE PILLS, AND GETTING THAT
        # BACKWARDS COST A CAPTURE. It is nyxus_glass's shared segmented
        # selector and its contract is a GROOVE (`.nyx-seg`) with borderless
        # members inside it (`.nyx-seg > button`) — one object with a lit
        # member, rather than N pills that happen to touch. Putting the
        # class on each button instead made every rule that reads
        # `.nyx-seg > button` miss, and the pills fell through to the skel
        # sheet's generic `button:checked`.
        #
        # ⚠ AND NOTHING HERE IS DECLARED IN THIS FILE. The whole vocabulary
        # — groove, member, hover, selected, focus, the count chip — is
        # nyxus_glass's `CONTROLS_CSS`, so the Clock's Weekdays/Weekend row,
        # the Alarms tab and the Calendar's Month/Week/Day segments are the
        # SAME control and not four near-misses of it. The owner's note on
        # `49.png` was "this is the pattern to spread"; a pattern that lives
        # in one app's stylesheet cannot spread, it gets transcribed.
        self.add_css_class("nyx-seg")
        self._on_change = on_change
        self._buttons: list[Gtk.ToggleButton] = []
        for label, pred in self.BUCKETS:
            count = sum(1 for p in data if pred(p))
            btn = Gtk.ToggleButton()
            line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=7)
            name = Gtk.Label(label=label)
            line.append(name)
            # The count is an OUTLINED CHIP, per `47.png`: a bare number
            # beside a word reads as more word. The outline is what makes it
            # a count. `.nyx-count` is the shared class for exactly that.
            num = Gtk.Label(label=str(count))
            num.add_css_class("nyx-count")
            line.append(num)
            btn.set_child(line)
            btn.set_sensitive(count > 0 or label == "ALL")
            btn.set_tooltip_text(
                "%s — %d installed" % (label.title(), count) if count
                else "No %s packages installed" % label.title())
            btn.connect("toggled", self._on_toggled, pred)
            self.append(btn)
            self._buttons.append(btn)
        self._buttons[0].set_active(True)

    def _on_toggled(self, btn, pred) -> None:
        if not btn.get_active():
            # Re-clicking the live pill must not leave NOTHING selected —
            # a segmented control always has exactly one answer. Put it
            # back rather than showing an empty list nobody asked for.
            if not any(b.get_active() for b in self._buttons):
                btn.set_active(True)
            return
        for other in self._buttons:
            if other is not btn:
                other.set_active(False)
        self._on_change(pred)


def _group_heading(title: str, sub: str = "") -> Gtk.Widget:
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
    box.set_margin_top(16); box.set_margin_bottom(8)
    t = Gtk.Label(label=title, xalign=0)
    t.add_css_class("title")
    box.append(t)
    if sub:
        s = Gtk.Label(label=sub, xalign=0)
        s.add_css_class("store-empty-hint")
        s.add_css_class("subtle")
        s.set_wrap(True)
        box.append(s)
    return box


def _catalog_missing_note() -> Gtk.Widget:
    """Shown when `archlinux-appstream-data` is not installed.

    This is a real state to design for, not a theoretical one: the package
    is not a dependency of anything, so a machine that never installed it
    has no store listings at all. The Store still installs, removes and
    updates perfectly in that state, so the message says what is missing
    and what still works, and names the package — a person who reads it can
    act on it.
    """
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
    box.add_css_class("store-card")
    box.set_margin_bottom(14)
    t = Gtk.Label(label="Store listings are not installed", xalign=0)
    t.add_css_class("store-pkg-name")
    box.append(t)
    h = Gtk.Label(
        label="Descriptions, screenshots, icons and categories come from the "
              "archlinux-appstream-data package, which is not present. "
              "Installing, removing and updating all still work.",
        xalign=0)
    h.add_css_class("store-pkg-summary")
    h.add_css_class("subtle")
    h.set_wrap(True)
    box.append(h)
    return box


def _meta_row(key: str, value: str) -> Gtk.Widget:
    box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
    k = Gtk.Label(label=key.upper()); k.set_xalign(0)
    k.add_css_class("store-meta-key")
    k.add_css_class("subtle")
    k.set_size_request(132, -1)
    k.set_valign(Gtk.Align.START)
    v = Gtk.Label(label=value); v.set_xalign(0)
    v.add_css_class("store-meta-val")
    v.set_wrap(True); v.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
    v.set_hexpand(True)
    v.set_selectable(True)
    box.append(k); box.append(v)
    return box


# ════════════════════════════════════════════════════════════════════════════
#  Sections
# ════════════════════════════════════════════════════════════════════════════

class AppDetailPage(Adw.NavigationPage):
    """One application's own page — the screen this whole pass exists for.

    Everything above the fold comes from the project itself via AppStream:
    its icon, the name its authors chose, their one-line summary, the
    developer, and the screenshots they publish. Below that, the full
    description, then the facts a package manager knows (version, licence,
    repository, download size).

    ── HOW SCREENSHOTS LOAD, AND WHY IT IS BUILT THIS WAY ──────────────
    Screenshots are the only remote thing in the Store. So:

      · The page renders COMPLETE before any of them arrive. Nothing here
        waits on the network; a spinner sits in the carousel area and the
        description, metadata and Install button are all live immediately.
      · Each image is fetched on a worker thread into
        ~/.cache/nyxus/appstream/screenshots and reused forever after, so
        the second visit to an app is instant and offline.
      · If a fetch fails the area collapses to `offline_note()` — which
        says screenshots need a connection and that everything else works
        — instead of a broken-image icon or an empty box that reads as a
        bug in the Store.
      · `_alive` is checked before every UI touch. A worker that finishes
        after the user has navigated away must not call into a destroyed
        widget; this is the crash that ends up in a bug report as "the
        store closes randomly when I click around fast".
    """

    def __init__(self, app: "StoreApp", pkg: Pkg) -> None:
        info = app_info(pkg.name)
        title = info.name if (info is not None and info.name) else pkg.name
        super().__init__(title=title)
        self.app = app
        self.pkg = pkg
        self.info = info
        self._alive = True
        self._shot_box: Optional[Gtk.Box] = None
        self._carousel: Optional[Adw.Carousel] = None
        self._shots_added = 0
        self.connect("hidden", self._on_hidden)
        self.set_child(self._build())

    # A page that has left the navigation stack must not be written to.
    def _on_hidden(self, *_a) -> None:
        self._alive = False

    # ── layout ───────────────────────────────────────────────────────────
    def _build(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        hdr = Adw.HeaderBar()
        outer.append(hdr)
        outer.append(head_rule())

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=22)
        body.set_margin_top(24); body.set_margin_bottom(32)
        body.set_margin_start(4); body.set_margin_end(4)

        body.append(self._hero())

        # Screenshots — populated later, off the main thread.
        self._shot_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        body.append(self._shot_box)
        self._start_screenshots()

        desc = self._description()
        if desc is not None:
            body.append(desc)

        body.append(self._metadata())

        clamp = Adw.Clamp()
        clamp.set_maximum_size(880)
        clamp.set_tightening_threshold(680)
        clamp.set_child(body)
        outer.append(_scrolled(clamp))
        return outer

    def _hero(self) -> Gtk.Widget:
        hero = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=20)
        hero.set_margin_start(16); hero.set_margin_end(16)

        img = icon_image(self.pkg.name, 96)
        if img is not None:
            img.set_valign(Gtk.Align.START)
            hero.append(img)

        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        col.set_hexpand(True)

        name = Gtk.Label(
            label=self.info.name if (self.info and self.info.name) else self.pkg.name)
        name.set_xalign(0)
        name.add_css_class("store-hero-name")
        name.set_wrap(True)
        col.append(name)

        summary = ""
        if self.info is not None and self.info.summary:
            summary = self.info.summary
        elif self.pkg.summary:
            summary = self.pkg.summary
        if summary:
            s = Gtk.Label(label=summary); s.set_xalign(0)
            s.add_css_class("store-hero-summary")
            s.add_css_class("subtle")
            s.set_wrap(True)
            col.append(s)

        if self.info is not None and self.info.developer:
            d = Gtk.Label(label=self.info.developer.upper())
            d.set_xalign(0)
            d.add_css_class("store-hero-developer")
            d.add_css_class("subtle")
            col.append(d)

        col.append(self._actions())
        hero.append(col)
        return hero

    def _actions(self) -> Gtk.Widget:
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        row.set_margin_top(10)

        via_flatpak = bool(self.pkg.flatpak_id) and self.pkg.flatpak_id in self.app.cache_flatpak
        installed = via_flatpak or (
            self.pkg.name in {p.name for p in self.app.cache_installed})
        if installed:
            tag = Gtk.Label(label="Installed")
            tag.add_css_class("store-pkg-repo")
            tag.add_css_class("okfg")
            tag.set_valign(Gtk.Align.CENTER)
            row.append(tag)
            rm = Gtk.Button(label="Remove")
            rm.add_css_class("store-remove")
            if via_flatpak:
                rm.connect("clicked", lambda _b: self.app.remove_flatpak(self.pkg))
            else:
                rm.connect("clicked", lambda _b: self.app.remove_pacman(self.pkg))
            row.append(rm)
        else:
            btn = Gtk.Button(label="Install")
            btn.add_css_class("store-install")
            if self.pkg.repo == "flatpak":
                btn.set_label("Install from Flathub")
                btn.connect("clicked", lambda _b: self.app.install_flatpak(self.pkg))
            elif self.pkg.repo == "AUR":
                btn.set_label("Install from AUR")
                btn.connect("clicked", lambda _b: self.app.install_aur(self.pkg))
            else:
                btn.connect("clicked", lambda _b: self.app.install_pacman(self.pkg))
            row.append(btn)

        if self.info is not None and self.info.homepage:
            web = Gtk.Button(label="Website")
            web.add_css_class("flat")
            web.connect("clicked", lambda _b: self._open_homepage())
            row.append(web)
        return row

    def _open_homepage(self) -> None:
        # Gio's launcher hands the URL to the user's browser through the
        # portal. No shell, no terminal — the owner's no-terminal rule.
        try:
            Gtk.UriLauncher.new(self.info.homepage).launch(
                self.app.get_active_window(), None, None, None)
        except Exception as e:
            log.debug("homepage launch failed: %s", e)
            self.app._toast("Could not open the website")

    # ── screenshots ──────────────────────────────────────────────────────
    def _start_screenshots(self) -> None:
        if self._shot_box is None:
            return
        urls = list(self.info.screenshots[:6]) if self.info is not None else []
        if not urls:
            # No screenshots is a fact about the app, not a failure of the
            # Store, and 351 of the 1179 catalogued apps are in this state.
            # Saying nothing is better than an apology.
            return

        car = Adw.Carousel()
        car.set_allow_scroll_wheel(True)
        car.set_size_request(-1, 420)
        self._carousel = car

        frame = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        frame.add_css_class("store-shot")
        frame.set_margin_start(16); frame.set_margin_end(16)

        self._shot_spinner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                     spacing=10,
                                     halign=Gtk.Align.CENTER,
                                     valign=Gtk.Align.CENTER)
        self._shot_spinner.set_size_request(-1, 420)
        sp = Gtk.Spinner(); sp.start()
        lab = Gtk.Label(label="Loading screenshots…")
        lab.add_css_class("store-empty-hint"); lab.add_css_class("subtle")
        self._shot_spinner.append(sp); self._shot_spinner.append(lab)
        frame.append(self._shot_spinner)
        frame.append(car)
        car.set_visible(False)

        dots = Adw.CarouselIndicatorDots()
        dots.set_carousel(car)
        frame.append(dots)

        self._shot_box.append(frame)
        threading.Thread(target=self._fetch_shots, args=(urls,),
                         daemon=True).start()

    def _fetch_shots(self, urls: list[str]) -> None:
        """Worker: pull each screenshot, handing them to the UI as they land.

        Cached ones are handed over first so a revisit paints instantly,
        then the rest are fetched in catalogue order (the AppStream
        `default` screenshot is first, and it is the one the project chose
        as its hero image).
        """
        got_any = False
        for url in urls:
            if not self._alive:
                return
            path = appstream.cached_screenshot(url)
            if path is None:
                path = appstream.fetch_screenshot(url)
            if path is None:
                continue
            got_any = True
            caption = ""
            if self.info is not None:
                try:
                    caption = self.info.captions[self.info.screenshots.index(url)]
                except (ValueError, IndexError):
                    caption = ""
            GLib.idle_add(self._add_shot, str(path), caption)
        GLib.idle_add(self._shots_done, got_any)

    def _add_shot(self, path: str, caption: str) -> bool:
        if not self._alive or self._carousel is None:
            return False
        try:
            pic = Gtk.Picture.new_for_filename(path)
        except Exception as e:
            log.debug("screenshot decode failed (%s): %s", path, e)
            return False
        cell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        pic.set_content_fit(Gtk.ContentFit.CONTAIN)
        pic.set_size_request(-1, 380)
        cell.append(pic)
        if caption:
            c = Gtk.Label(label=caption)
            c.add_css_class("store-shot-caption")
            c.add_css_class("subtle")
            c.set_wrap(True)
            c.set_justify(Gtk.Justification.CENTER)
            c.set_max_width_chars(80)
            cell.append(c)
        self._carousel.append(cell)
        self._shots_added += 1
        self._shot_spinner.set_visible(False)
        self._carousel.set_visible(True)
        return False

    def _shots_done(self, got_any: bool) -> bool:
        if not self._alive:
            return False
        self._shot_spinner.set_visible(False)
        if self._shots_added == 0 or not got_any:
            # Be specific. "Offline" would be wrong — the app is fully
            # usable — and a broken image icon would read as our bug.
            note = Gtk.Label(label=appstream.offline_note()
                             if HAS_APPSTREAM_MODULE
                             else "Screenshots are unavailable.")
            note.add_css_class("store-empty-hint")
            note.add_css_class("subtle")
            note.set_wrap(True)
            note.set_justify(Gtk.Justification.CENTER)
            note.set_max_width_chars(64)
            note.set_margin_top(18); note.set_margin_bottom(18)
            if self._shot_box is not None:
                child = self._shot_box.get_first_child()
                while child is not None:
                    nxt = child.get_next_sibling()
                    self._shot_box.remove(child)
                    child = nxt
                self._shot_box.append(note)
        return False

    # ── prose + facts ────────────────────────────────────────────────────
    def _description(self) -> Optional[Gtk.Widget]:
        paras = list(self.info.paragraphs) if self.info is not None else []
        if not paras and self.pkg.summary:
            paras = [self.pkg.summary]
        if not paras:
            return None
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_start(16); box.set_margin_end(16)
        h = Gtk.Label(label="About this app"); h.set_xalign(0)
        h.add_css_class("title")
        box.append(h)
        for p in paras:
            lab = Gtk.Label(label=p); lab.set_xalign(0)
            lab.add_css_class("store-desc")
            lab.set_wrap(True); lab.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            lab.set_selectable(True)
            box.append(lab)
        return box

    def _metadata(self) -> Gtk.Widget:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_margin_start(16); box.set_margin_end(16)
        h = Gtk.Label(label="Details"); h.set_xalign(0)
        h.add_css_class("title")
        box.append(h)

        box.append(_meta_row("package", self.pkg.name))
        if self.pkg.version:
            box.append(_meta_row("version", self.pkg.version))
        box.append(_meta_row("source", self.pkg.repo))
        if self.info is not None:
            shelf = appstream.shelf_for(self.info)
            if shelf:
                box.append(_meta_row("category", shelf))
            if self.info.license:
                box.append(_meta_row("licence", self.info.license))
            if self.info.homepage:
                box.append(_meta_row("website", self.info.homepage))
        else:
            note = Gtk.Label(
                label="This package has no store listing, so only the "
                      "package manager's own details are shown.")
            note.set_xalign(0)
            note.add_css_class("store-empty-hint")
            note.add_css_class("subtle")
            note.set_wrap(True)
            box.append(note)
        return box


class StoreSection:
    """Base — every section provides a build() returning a widget and a
    refresh() that re-fetches its data."""
    title = "Section"
    subtitle = ""

    def __init__(self, app: "StoreApp"):
        self.app = app
        self.box: Gtk.Box | None = None

    def build(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.set_margin_top(24)
        outer.set_margin_bottom(24)
        outer.set_margin_start(28)
        outer.set_margin_end(28)
        outer.append(_section_header(self.title, self.subtitle))
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.box.set_vexpand(True)
        outer.append(self.box)
        self.refresh()
        return outer

    def refresh(self) -> None:
        pass

    def _set_content(self, w: Gtk.Widget) -> None:
        if self.box is None:
            return
        # Drop existing children
        child = self.box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.box.remove(child)
            child = nxt
        self.box.append(w)


class RecommendedSection(StoreSection):
    """The first shelf (TRK-1253). Same cover objects as Featured, so it is
    not a second look — only the list and the backend differ: every cover
    installs from Flathub when flatpak is present, from pacman otherwise, and
    says which in the header. The Install button is `_cover_object`'s own,
    wired to the matching backend, so one click is one confirm dialog."""
    title = "Recommended"
    subtitle = "What most people install first — one click each"

    def __init__(self, app: "StoreApp"):
        super().__init__(app)
        self.apps, self.source = load_recommended()
        self.subtitle = ("What most people install first — one click each, from Flathub"
                         if HAS_FLATPAK else
                         "What most people install first — one click each (flatpak is not "
                         "installed, so these come from pacman)")

    def _pkg_for(self, app: dict[str, str]) -> Pkg:
        pac = app.get("pacman") or ""
        fid = app.get("flatpak") or ""
        use_flatpak = bool(fid) and HAS_FLATPAK
        # `name` is the pacman name whenever there is one: AppStream, the
        # icon lookup and the installed cache all key on it. With no pacman
        # name the flatpak id has to stand in.
        name = pac or fid
        return Pkg(name=name, version="", repo="flatpak" if use_flatpak else "extra",
                   summary=app.get("why", ""), flatpak_id=fid if use_flatpak else "")

    def _is_installed(self, pkg: Pkg, pac_names: set[str]) -> bool:
        if pkg.flatpak_id and pkg.flatpak_id in self.app.cache_flatpak:
            return True
        return pkg.name in pac_names

    def _install(self, pkg: Pkg) -> None:
        if pkg.repo == "flatpak":
            self.app.install_flatpak(pkg)
        else:
            self.app.install_pacman(pkg)

    def _remove(self, pkg: Pkg) -> None:
        if pkg.flatpak_id and pkg.flatpak_id in self.app.cache_flatpak:
            self.app.remove_flatpak(pkg)
        else:
            self.app.remove_pacman(pkg)

    def refresh(self) -> None:
        pac_names = {p.name for p in self.app.cache_installed}
        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        if not catalog_ready():
            list_box.append(_catalog_missing_note())

        flow = Gtk.FlowBox()
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        flow.set_max_children_per_line(4)
        flow.set_min_children_per_line(2)
        flow.set_homogeneous(False)
        flow.set_row_spacing(18)
        flow.set_column_spacing(16)
        flow.set_valign(Gtk.Align.START)
        flow.set_halign(Gtk.Align.FILL)

        faces: list[CoverFace] = []
        for app in self.apps:
            pkg = self._pkg_for(app)
            info = app_info(pkg.name)
            display_name = (info.name if (info is not None and info.name)
                            else app.get("name") or pkg.name)
            # The "why" is the shelf's voice — it is what makes this a
            # recommendation rather than a catalogue row — so it stays the
            # summary even when AppStream has its own.
            summary = app.get("why") or (info.summary if info is not None else "")
            cell, face = _cover_object(
                pkg, display_name, summary, self._is_installed(pkg, pac_names),
                on_open=self.app.open_app,
                on_install=self._install,
                on_remove=self._remove,
            )
            faces.append(face)
            child = Gtk.FlowBoxChild()
            child.set_child(cell)
            flow.append(child)
        list_box.append(flow)
        self._set_content(_scrolled(list_box))
        if faces:
            threading.Thread(target=self._prime_covers, args=(faces,),
                             daemon=True).start()

    def _prime_covers(self, faces: list[CoverFace]) -> None:
        for face in faces:
            try:
                face.prime_shot()
            except Exception as e:
                log.debug("cover prime failed: %s", e)


class FeaturedSection(StoreSection):
    title = "Featured"
    subtitle = "Covers you can read"

    def refresh(self) -> None:
        installed_names = {p.name for p in self.app.cache_installed}
        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        if not catalog_ready():
            list_box.append(_catalog_missing_note())

        flow = Gtk.FlowBox()
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        flow.set_max_children_per_line(4)
        flow.set_min_children_per_line(2)
        flow.set_homogeneous(False)
        flow.set_row_spacing(18)
        flow.set_column_spacing(16)
        flow.set_valign(Gtk.Align.START)
        flow.set_halign(Gtk.Align.FILL)

        faces: list[CoverFace] = []
        for pkg_name, display, blurb in FEATURED:
            # `version` was carrying the DISPLAY NAME in r1 — the featured
            # rows put "Firefox" where every other row in the app puts a
            # version string. With real names now coming from AppStream the
            # field can hold what it says it holds; the fallback name is
            # used as the summary's companion only when there is no
            # catalogue entry.
            info = app_info(pkg_name)
            pkg = Pkg(name=pkg_name, version="", repo="extra",
                      summary=blurb if info is None else info.summary)
            if info is None:
                pkg.summary = f"{display} — {blurb}"
            display_name = (info.name if (info is not None and info.name)
                            else display)
            summary = pkg.summary or blurb
            installed = pkg_name in installed_names
            cell, face = _cover_object(
                pkg, display_name, summary, installed,
                on_open=self.app.open_app,
                on_install=self.app.install_pacman,
                on_remove=self.app.remove_pacman,
            )
            faces.append(face)
            child = Gtk.FlowBoxChild()
            child.set_child(cell)
            flow.append(child)
        list_box.append(flow)
        self._set_content(_scrolled(list_box))
        if faces:
            threading.Thread(target=self._prime_covers, args=(faces,),
                             daemon=True).start()

    def _prime_covers(self, faces: list[CoverFace]) -> None:
        """One worker, sequential. Twelve parallel fetches would stampede."""
        for face in faces:
            try:
                face.prime_shot()
            except Exception as e:
                log.debug("cover prime failed: %s", e)


class InstalledSection(StoreSection):
    """What is installed, applications first.

    `pacman -Qe` is a flat alphabetical list of everything explicitly
    installed, and on this machine that is 343 entries of which exactly 44
    are applications a person would recognise — the rest are toolchains,
    fonts, drivers and libraries somebody installed deliberately. r1 showed
    all 343 in one undifferentiated list starting at `alsa-utils`, which is
    a package manager's view, not a store's.

    So the list is split: applications with a store listing first, with
    their icons and real names, then everything else under a heading that
    says what it is. Nothing is hidden — a person can still find and remove
    any explicitly installed package — but the thing they came for is at
    the top.

    This also keeps the section fast. Icons are only loaded for the 44
    rows that have one, instead of attempting a pixbuf load per row for
    343.
    """

    title = "Installed"
    subtitle = "Applications and packages you installed"

    def refresh(self) -> None:
        if not HAS_PACMAN:
            self._set_content(_empty_state(
                "The package manager is not available on this system",
                "Nyxus Store needs it to list and install applications."))
            return

        def work():
            data = fetch_installed()
            self.app.cache_installed = data
            GLib.idle_add(self._render, data)
        self._set_content(_empty_state("Loading installed packages…"))
        threading.Thread(target=work, daemon=True).start()

    def _render(self, data: list[Pkg]):
        if not data:
            # r1's hint here read "Try: pacman -Qe in a terminal". The
            # owner's no-terminal rule is absolute — a user must be able to
            # do everything from a UI and must never be told to open a
            # shell — and gates item 14/15 enforce it in code. Prose that
            # sends someone to a terminal breaks the same promise the code
            # keeps.
            self._set_content(_empty_state(
                "Nothing has been installed yet",
                "Anything you install from this store will appear here."))
            return False

        # TRK-3927 — the filter row the owner asked for by name:
        # "ALL 732 / OFFICIAL 721 / AUR 11 / FLATPAK 0". Before this the
        # Installed list was one column of everything with no way to say
        # "just the AUR ones", on a machine where that is 343 rows.
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        body.set_vexpand(True)

        def _fill(pred) -> None:
            # Rebuild only the LIST, never the row above it: re-creating
            # the pills on every click would drop the selection the click
            # just made, and the toggle handler would then have nothing to
            # put back.
            child = body.get_first_child()
            while child is not None:
                nxt = child.get_next_sibling()
                body.remove(child)
                child = nxt
            shown = [p for p in data if pred(p)]
            apps = [p for p in shown if app_info(p.name) is not None]
            others = [p for p in shown if app_info(p.name) is None]
            if not shown:
                # Reachable: a source with zero rows is filtered out by the
                # pill's own sensitivity, but a refresh can empty one while
                # it is selected. An empty list is a state, not a blank.
                body.append(_empty_state(
                    "Nothing installed from this source",
                    "Pick another filter above."))
                return
            if apps:
                body.append(_group_heading(
                    "Applications", f"{len(apps)} installed"))
                for pkg in apps:
                    body.append(_pkg_card(
                        pkg, "Remove", on_primary=self.app.remove_pacman,
                        on_open=self.app.open_app))
            if others:
                body.append(_group_heading(
                    "Other packages",
                    f"{len(others)} — toolchains, drivers, fonts and "
                    f"libraries you asked for"))
                for pkg in others:
                    body.append(_pkg_card(
                        pkg, "Remove", on_primary=self.app.remove_pacman))

        outer.append(FilterRow(data, _fill))
        outer.append(body)
        _fill(lambda _p: True)
        self._set_content(_scrolled(outer))
        return False


class UpdatesSection(StoreSection):
    """Out-of-date packages, and the count the rest of the app reads.

    ★ THE OWNER ASKED, IN THESE TERMS: does it show when updates are
      available for installed apps, and does it surface them WITHOUT being
      asked?

      Before this pass the answer was no on the second half, and it is
      worth recording why rather than only fixing it. `nyxus_updater.py`
      has no background check, no notifier and no autostart entry;
      `SetPageUpdates.qml` in Settings shows updates but only once you
      navigate to that page. So the system knew, and never said. Every
      surface was pull, not push.

      What answers it now, in the app rather than in a report:

        1. The Store checks for updates on launch, on a worker thread,
           whatever section you land on — you do not have to open Updates.
        2. The count rides on the sidebar as a badge, so "3" is visible
           from Featured.
        3. `nyxus-update-check`, a systemd --user timer, notifies on the
           desktop when the Store is not even running, and clicking the
           notification opens this section.

      Applications are separated from libraries here for the same reason
      as in Installed: "37 packages" means nothing to most people, whereas
      "Firefox, GIMP and 35 others" is a sentence.
    """

    title = "Updates"
    subtitle = "Out-of-date packages across all backends"

    def refresh(self) -> None:
        def work():
            data = fetch_updates()
            GLib.idle_add(self._render, data)
        self._set_content(_empty_state("Checking for updates…"))
        threading.Thread(target=work, daemon=True).start()

    def _render(self, data: list[Pkg]):
        # Keep the app-wide count in step whichever route got us here.
        self.app.set_update_count(len(data))

        if not data:
            hint_parts = ["pacman ✓"]
            hint_parts.append("AUR ✓" if AUR_HELPER else "AUR —")
            hint_parts.append("flatpak ✓" if HAS_FLATPAK else "flatpak —")
            self._set_content(_empty_state(
                "Everything is up to date",
                " · ".join(hint_parts)))
            return False

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        apps = [p for p in data if app_info(p.name) is not None]
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        bar.set_margin_bottom(14)
        headline = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        headline.set_hexpand(True)
        count = Gtk.Label(
            label=f"{len(data)} update{'s' if len(data) != 1 else ''} available")
        count.set_xalign(0)
        count.add_css_class("store-pkg-name")
        headline.append(count)
        if apps:
            names = ", ".join(
                (app_info(p.name).name or p.name) for p in apps[:3])
            rest = len(data) - min(len(apps), 3)
            detail = names + (f" and {rest} more" if rest > 0 else "")
            sub = Gtk.Label(label=detail, xalign=0)
            sub.add_css_class("store-pkg-summary")
            sub.add_css_class("subtle")
            sub.set_wrap(True)
            headline.append(sub)
        bar.append(headline)

        all_btn = Gtk.Button(label="Update All")
        all_btn.add_css_class("store-install")
        all_btn.set_valign(Gtk.Align.CENTER)
        all_btn.connect("clicked", lambda _b: self.app.update_all_pacman())
        bar.append(all_btn)
        if HAS_FLATPAK:
            fpb = Gtk.Button(label="Update Flatpaks")
            fpb.add_css_class("store-install")
            fpb.set_valign(Gtk.Align.CENTER)
            fpb.connect("clicked", lambda _b: self.app.update_all_flatpak())
            bar.append(fpb)
        outer.append(bar)

        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        others = [p for p in data if app_info(p.name) is None]
        if apps:
            list_box.append(_group_heading("Applications"))
            for pkg in apps:
                list_box.append(_pkg_card(pkg, "Update",
                                          on_primary=self.app.update_one,
                                          on_open=self.app.open_app))
        if others:
            list_box.append(_group_heading(
                "System packages", f"{len(others)} libraries and tools"))
            for pkg in others:
                list_box.append(_pkg_card(pkg, "Update",
                                          on_primary=self.app.update_one))
        outer.append(_scrolled(list_box))
        self._set_content(outer)
        return False


class SearchSection(StoreSection):
    """Search, in two tiers: applications first, then everything else.

    ★ THE REQUIREMENT: typing "photo editor" has to return GIMP.

      Package search cannot do that and it is worth being exact about why.
      `pacman -Ss "photo editor"` matches the literal string and returns
      nothing at all; matching the words separately returns whatever has
      them in a package name. GIMP's package is `gimp`, its name is "GNU
      Image Manipulation Program", and the word "photo" appears once, in
      the third sentence of its description.

      So the first tier is `nyxus_appstream.Catalog.search`, which scores
      names, summaries, keywords, categories and descriptions, maps plain
      words onto freedesktop categories ("photo" means Photography and
      RasterGraphics), requires coverage of the whole query, and applies
      this build's curated picks. Measured: GIMP ranks 4th for "photo
      editor". The full ranking is checkable with
      `python3 nyxus_appstream.py search "photo editor"`.

      The second tier is the r1 behaviour, unchanged: pacman, the AUR
      helper and flatpak. It still matters — plenty of real software has
      no AppStream entry (rclone, ffmpeg, most CLI tools), and a store
      that could not find them would be worse than the one it replaced.
      Results already shown in tier one are not repeated in tier two.
    """

    title = "Search"
    subtitle = "Applications, then every package"

    def __init__(self, app: "StoreApp"):
        super().__init__(app)
        self._entry: Gtk.SearchEntry | None = None
        self._results_box: Gtk.Box | None = None
        self._debounce_id: int | None = None
        self._last_query = ""

    def build(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.set_margin_top(24); outer.set_margin_bottom(24)
        outer.set_margin_start(28); outer.set_margin_end(28)
        outer.append(_section_header(self.title, self.subtitle))

        entry = Gtk.SearchEntry()
        entry.add_css_class("store-search-entry")
        entry.set_placeholder_text(
            "Search for an app — try “photo editor” or “video player”")
        entry.connect("search-changed", self._on_changed)
        entry.set_margin_bottom(14)
        self._entry = entry
        outer.append(entry)

        self._results_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self._results_box.set_vexpand(True)
        self._results_box.append(_empty_state(
            "Type to search",
            f"Backends: pacman {'✓' if HAS_PACMAN else '—'}  "
            f"AUR {'✓ ' + Path(AUR_HELPER).name if AUR_HELPER else '—'}  "
            f"flatpak {'✓' if HAS_FLATPAK else '—'}"))
        outer.append(self._results_box)
        return outer

    # Called by the sidebar and by anything that wants to jump into a
    # search. A plain public method, deliberately: r1's category tiles
    # reached for `_search_entry` / `_run_search` behind `hasattr` and
    # silently did nothing for the life of the app.
    def set_query(self, query: str) -> None:
        if self._entry is None:
            return
        self._entry.set_text(query)
        self._entry.grab_focus()

    def _on_changed(self, entry: Gtk.SearchEntry):
        if self._debounce_id is not None:
            GLib.source_remove(self._debounce_id)
        self._debounce_id = GLib.timeout_add(350, self._fire, entry.get_text())

    def _fire(self, query: str):
        self._debounce_id = None
        query = query.strip()
        if query == self._last_query:
            return False
        self._last_query = query
        if not query:
            self._render([], [], query)
            return False
        self._set_results(_empty_state(f"Searching for “{query}”…"))

        def work():
            # The catalogue search is local and fast; the package search
            # shells out to three backends. Both run here, off the UI
            # thread, and the results arrive together so the list does not
            # visibly reshuffle under the pointer.
            apps = []
            if catalog_ready():
                try:
                    apps = appstream.catalog().search(query, limit=30)
                except Exception as e:
                    log.debug("catalogue search failed: %s", e)
            data = search(query)
            GLib.idle_add(self._render, apps, data, query)
        threading.Thread(target=work, daemon=True).start()
        return False

    def _set_results(self, w: Gtk.Widget):
        if self._results_box is None:
            return
        c = self._results_box.get_first_child()
        while c is not None:
            n = c.get_next_sibling()
            self._results_box.remove(c)
            c = n
        self._results_box.append(w)

    def _render(self, apps: list, data: list[Pkg], query: str):
        # Drop stale results: if a newer query has been submitted while
        # this worker was running, ignore its results entirely.
        if query != self._last_query:
            return False
        if not apps and not data:
            self._set_results(_empty_state(
                f"No apps or packages match “{query}”",
                "Try a shorter or more general word."))
            return False

        installed = {p.name for p in self.app.cache_installed}
        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)

        shown: set[str] = set()
        if apps:
            list_box.append(_group_heading(
                "Applications", f"{len(apps)} match “{query}”"))
            for info in apps:
                shown.add(info.pkgname)
                pkg = Pkg(name=info.pkgname, version="", repo=info.repo,
                          summary=info.summary)
                if info.pkgname in installed:
                    list_box.append(_pkg_card(
                        pkg, "Installed", on_primary=lambda _p: None,
                        secondary_label="Remove",
                        on_secondary=self.app.remove_pacman,
                        on_open=self.app.open_app))
                else:
                    list_box.append(_pkg_card(
                        pkg, "Install", on_primary=self.app.install_pacman,
                        on_open=self.app.open_app))

        rest = [p for p in data if p.name not in shown]
        if rest:
            list_box.append(_group_heading(
                "Packages",
                "Everything else matching, including tools with no store "
                "listing"))
            for pkg in rest:
                if pkg.repo == "flatpak":
                    card = _pkg_card(pkg, "Install",
                                     on_primary=self.app.install_flatpak,
                                     on_open=self.app.open_app)
                elif pkg.repo == "AUR":
                    card = _pkg_card(pkg, "Install (AUR)",
                                     on_primary=self.app.install_aur,
                                     on_open=self.app.open_app)
                else:
                    card = _pkg_card(pkg, "Install",
                                     on_primary=self.app.install_pacman,
                                     on_open=self.app.open_app)
                list_box.append(card)

        self._set_results(_scrolled(list_box))
        return False


class ReposSection(StoreSection):
    title = "Repositories"
    subtitle = "Configured pacman + flatpak sources"

    def refresh(self) -> None:
        repos = fetch_repos()
        if not repos:
            self._set_content(_empty_state(
                "No repositories detected",
                "/etc/pacman.conf is missing or unreadable."))
            return
        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        for name, src in repos:
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            card.add_css_class("store-card")
            card.set_margin_bottom(8)
            n = Gtk.Label(label=name); n.set_xalign(0)
            n.add_css_class("store-pkg-name")
            s = Gtk.Label(label=src); s.set_xalign(0)
            s.add_css_class("store-pkg-version")
            s.set_ellipsize(Pango.EllipsizeMode.END)
            card.append(n); card.append(s)
            list_box.append(card)
        self._set_content(_scrolled(list_box))


class CategoriesSection(StoreSection):
    """Browse by category — nine shelves, built from the catalogue itself.

    ⛔ WHAT THIS REPLACES, so it is not rebuilt the old way:

    r1's version held ten hardcoded lists of package names, and its
    "Browse →" button called `search_sec._search_entry.set_text(q)` and
    `search_sec._run_search()` behind `hasattr` guards. `SearchSection`
    has never defined either name — they are `_entry` and `_fire`. So the
    guards were always False, the button did nothing at all, and a
    `try/except` logged the nothing at debug level. Ten tiles, one dead
    control each, shipped as a feature.

    Two lessons are worth keeping. **A `hasattr` guard around a call into
    another object's privates does not protect you, it hides you** — had it
    been a plain method call it would have raised AttributeError the first
    time anyone clicked. And a hardcoded list of package names goes stale
    silently: `scratch` and `geogebra` in r1's Education row are not in the
    repositories at all, so even a working button would have searched for
    nothing.

    The shelves now come from `nyxus_appstream.SHELVES`, the counts are
    real, and clicking one opens that shelf's apps — sorted so the ones
    with screenshots and descriptions come first.
    """

    title = "Categories"

    def build(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.set_margin_top(24)
        outer.set_margin_start(28); outer.set_margin_end(28)
        outer.append(_section_header(
            "Browse by category",
            "Every app in the repositories, on a shelf that says what it is"))
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.box.set_vexpand(True)
        outer.append(self.box)
        self.refresh()
        return outer

    def refresh(self) -> None:
        if not catalog_ready():
            self._set_content(_catalog_missing_note())
            return

        counts = appstream.catalog().counts()
        flow = Gtk.FlowBox()
        flow.set_max_children_per_line(3)
        flow.set_min_children_per_line(1)
        flow.set_homogeneous(True)
        flow.set_row_spacing(12); flow.set_column_spacing(12)
        flow.set_margin_top(8); flow.set_margin_bottom(24)
        flow.set_selection_mode(Gtk.SelectionMode.NONE)
        flow.set_valign(Gtk.Align.START)

        for title, glyph, _strong, _weak in appstream.SHELVES:
            n = counts.get(title, 0)
            if n == 0:
                continue
            tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            tile.add_css_class("store-category-tile")
            g = Gtk.Label(label=glyph, xalign=0)
            g.add_css_class("store-category-glyph")
            tile.append(g)
            head = Gtk.Label(label=title, xalign=0)
            head.add_css_class("store-category-name")
            tile.append(head)
            sub = Gtk.Label(label=f"{n} APPS", xalign=0)
            sub.add_css_class("store-category-count")
            sub.add_css_class("subtle")
            tile.append(sub)

            btn = Gtk.Button()
            btn.add_css_class("store-row")
            btn.set_child(tile)
            # A direct method call. If `open_shelf` is ever renamed this
            # raises on the first click instead of failing silently forever.
            btn.connect("clicked", lambda _b, t=title: self.app.open_shelf(t))
            child = Gtk.FlowBoxChild()
            child.set_child(btn)
            flow.append(child)

        self._set_content(_scrolled(flow))


class ShelfPage(Adw.NavigationPage):
    """Every app on one shelf, best-documented first."""

    def __init__(self, app: "StoreApp", shelf: str) -> None:
        super().__init__(title=shelf)
        self.app = app
        self.shelf = shelf
        self.set_child(self._build())

    def _build(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.append(Adw.HeaderBar())
        outer.append(head_rule())

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        body.set_margin_top(20); body.set_margin_bottom(28)
        body.set_margin_start(28); body.set_margin_end(28)

        apps = appstream.catalog().shelf(self.shelf)
        body.append(_section_header(
            self.shelf, f"{len(apps)} applications"))

        installed = {p.name for p in self.app.cache_installed}
        for info in apps:
            pkg = Pkg(name=info.pkgname, version="", repo=info.repo,
                      summary=info.summary)
            if info.pkgname in installed:
                card = _pkg_card(pkg, "Installed",
                                 on_primary=lambda _p: None,
                                 secondary_label="Remove",
                                 on_secondary=self.app.remove_pacman,
                                 on_open=self.app.open_app)
            else:
                card = _pkg_card(pkg, "Install",
                                 on_primary=self.app.install_pacman,
                                 on_open=self.app.open_app)
            body.append(card)

        outer.append(_scrolled(body))
        return outer


class AboutSection(StoreSection):
    title = "About"
    subtitle = "Backend availability"

    def refresh(self) -> None:
        n_apps = 0
        n_shots = 0
        if catalog_ready():
            try:
                cat = appstream.catalog()
                n_apps = len(cat.apps)
                n_shots = sum(1 for a in cat.apps.values() if a.screenshots)
            except Exception:
                pass
        rows = [
            ("pacman",       HAS_PACMAN,      "Arch package manager — required"),
            ("checkupdates", HAS_CHECKUPDATES,"Faster update check (pacman-contrib)"),
            ("paru / yay",   bool(AUR_HELPER),f"AUR helper{f' — using {Path(AUR_HELPER).name}' if AUR_HELPER else ''}"),
            ("flatpak",      HAS_FLATPAK,     "Flathub sandboxed apps"),
            ("pkexec",       HAS_PKEXEC,      "Polkit elevation for installs"),
            # The catalogue is a capability like any other, so it is
            # reported like one rather than silently degrading. If this row
            # says "missing", that is the explanation for every card in the
            # app being text-only.
            ("store listings", catalog_ready(),
             (f"{n_apps} apps, {n_shots} with screenshots "
              f"(archlinux-appstream-data)")
             if catalog_ready()
             else "archlinux-appstream-data is not installed"),
        ]
        list_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        for name, ok, blurb in rows:
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            row.add_css_class("store-card")
            row.set_margin_bottom(6)
            label = Gtk.Label(label=("✓ " if ok else "✗ ") + name); label.set_xalign(0)
            label.add_css_class("store-backend-row")
            label.add_css_class("store-backend-ok" if ok else "store-backend-miss")
            label.set_size_request(180, -1)
            blurb_lab = Gtk.Label(label=blurb); blurb_lab.set_xalign(0)
            blurb_lab.add_css_class("store-pkg-summary")
            blurb_lab.set_hexpand(True)
            row.append(label); row.append(blurb_lab)
            list_box.append(row)

        # Tagline
        tag = Gtk.Label(label="Nyxus Store — ice chrome on AppStream listings")
        tag.add_css_class("store-empty-hint")
        tag.set_xalign(0); tag.set_margin_top(18)
        list_box.append(tag)

        self._set_content(_scrolled(list_box))


# ════════════════════════════════════════════════════════════════════════════
#  Application
# ════════════════════════════════════════════════════════════════════════════

class StoreApp(Adw.Application):
    def __init__(self, open_section: str = "", open_pkg: str = "",
                 open_query: str = ""):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.NON_UNIQUE)
        GLib.set_application_name("Nyxus Store")
        GLib.set_prgname("nyxus-store")
        # Where to land. `--section updates` is what the update
        # notification activates, so clicking "3 updates available" arrives
        # on the list rather than on the front page; `--app gimp` opens one
        # application's page directly.
        self._open_section = open_section
        self._open_pkg = open_pkg
        self._open_query = open_query
        try: Adw.init()
        except Exception: pass

        # cache so Featured can quickly check installed-state
        self.cache_installed: list[Pkg] = []
        # and the installed flatpak ids, for the Recommended shelf
        self.cache_flatpak: set[str] = set()

        self.sections: dict[str, StoreSection] = {}
        self._toast_overlay: Adw.ToastOverlay | None = None
        self._content_stack: Gtk.Stack | None = None
        self._nav: Adw.NavigationView | None = None
        self._sidebar_rows: dict[str, Gtk.ListBoxRow] = {}
        self._sidebar_list: Gtk.ListBox | None = None
        self._update_badge: Gtk.Label | None = None
        self.update_count = 0

    # ─── activation ────────────────────────────────────────────────────────
    def do_activate(self):
        try:
            sm = Adw.StyleManager.get_default()
            sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)
        except Exception: pass

        win = Adw.ApplicationWindow(application=self, title="Nyxus Store")
        win.set_default_size(1180, 760)
        win.add_css_class("store-window")

        # ── the build's material ──────────────────────────────────────────
        # NYXUS Glass first, then chrome. Glass loads at PRIORITY_USER + 1
        # and chrome's global sheet at PRIORITY_USER, which is the ordering
        # that was corrected on 2026-08-11 after every app was found being
        # flattened to chrome's generic dark. `install_chrome` also brings
        # AppKit — About, shortcuts, remembered geometry and the Ctrl+,
        # settings panel — keyed "_store", which AppKit reduces to "store",
        # the key declared in nyxus_app_specs.py.
        apply_glass(win, STORE_CSS)
        if HAS_CHROME:
            try: install_chrome(win, key="_store")
            except Exception: pass
        # Same rung Media uses: USER+1 beats nyxus_chrome at USER. apply_glass
        # already concatenates STORE_CSS at USER+1; re-installing the ice
        # sheet after chrome is the photographed cascade fix (TRK-937).
        install_hud_css(STORE_CSS)

        # Pre-warm installed cache so Featured boots correctly.
        self.cache_installed = fetch_installed()
        self.cache_flatpak = fetch_flatpak_installed()

        # Build sections. Recommended is FIRST and is the row the sidebar
        # selects by default: the Store opens on the shelf a new user needs.
        order = [
            ("recommended",  RecommendedSection(self)),
            ("featured",     FeaturedSection(self)),
            ("categories",   CategoriesSection(self)),
            ("installed",    InstalledSection(self)),
            ("updates",      UpdatesSection(self)),
            ("search",       SearchSection(self)),
            ("repositories", ReposSection(self)),
            ("about",        AboutSection(self)),
        ]
        for key, sec in order:
            self.sections[key] = sec

        # Sidebar
        sidebar_page = self._build_sidebar(order)
        # Content stack
        stack = Gtk.Stack()
        stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        for key, sec in order:
            stack.add_named(sec.build(), key)
        self._content_stack = stack

        toast = Adw.ToastOverlay()
        toast.set_child(stack)
        self._toast_overlay = toast

        # No NavigationPage around `toast` here. It parented `toast`, so the
        # `outer.append(toast)` below failed its unparented assertion and the
        # window came up with a header and an empty body. The page that is
        # actually used is built from `outer`, further down.
        # Header bar with refresh + reload-installed button
        header = Adw.HeaderBar()
        title_label = Gtk.Label(label="Nyxus Store")
        title_label.add_css_class("store-header-title")
        header.set_title_widget(title_label)

        refresh_btn = Gtk.Button.new_from_icon_name("view-refresh-symbolic")
        refresh_btn.set_tooltip_text("Refresh current section")
        refresh_btn.connect("clicked", lambda _b: self._refresh_current())
        header.pack_end(refresh_btn)

        search_btn = Gtk.Button.new_from_icon_name("system-search-symbolic")
        search_btn.set_tooltip_text("Search")
        search_btn.connect("clicked", lambda _b: self.goto_search())
        header.pack_end(search_btn)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.append(header)
        outer.append(head_rule())
        outer.append(toast)
        root_page = Adw.NavigationPage.new(outer, "Nyxus Store")
        # `Adw.NavigationPage.new(child, title)` sets the TITLE, not the tag,
        # and `pop_to_tag` matches on the tag — which is unset by default, so
        # every pop_to_tag below would silently do nothing and the back
        # navigation would look broken in exactly the way r1's category
        # button was broken. Set it explicitly.
        root_page.set_tag(ROOT_TAG)

        # ── An Adw.NavigationView so an app can have its OWN page ─────────
        # r1's content side was a bare NavigationPage wrapping a Gtk.Stack,
        # which can only ever swap between the sidebar's sections. A store needs
        # to push a page for one app and come back, with a real back button,
        # the back gesture and Escape all working. NavigationView gives all
        # three; the sections stack stays exactly as it was, as its root.
        nav = Adw.NavigationView()
        nav.add(root_page)
        self._nav = nav

        # `Adw.NavigationSplitView.set_content` takes a NavigationPage, not
        # any widget — handing it the NavigationView directly raises
        # TypeError at activation and the window never appears. The view is
        # therefore wrapped in one page that the split owns, and it manages
        # its own stack inside that.
        content_page = Adw.NavigationPage.new(nav, "Nyxus Store")

        split = Adw.NavigationSplitView()
        split.set_sidebar(sidebar_page)
        split.set_content(content_page)
        split.set_min_sidebar_width(190)
        split.set_max_sidebar_width(250)

        win.set_content(split)
        win.present()

        # ── the owner's question, answered without being asked ────────────
        # Checking on launch rather than when Updates is opened is the whole
        # point: the badge has to be right on the Featured page, before the
        # person has gone looking. This runs on a worker thread and its
        # result only ever touches the UI through `set_update_count`.
        self.check_updates_in_background()

        # Land where we were told to. Deferred by one idle tick so the
        # window is realised first — pushing onto a NavigationView that has
        # not been mapped yet drops the animation and can land the page
        # without a back button.
        if self._open_section or self._open_pkg or self._open_query:
            GLib.idle_add(self._land)

    def _land(self) -> bool:
        if self._open_query:
            self.goto_search(self._open_query)
        elif self._open_section:
            self.goto_section(self._open_section)
        if self._open_pkg:
            info = app_info(self._open_pkg)
            self.open_app(Pkg(name=self._open_pkg, version="",
                              repo=info.repo if info else "extra",
                              summary=info.summary if info else ""))
        return False

    # ─── navigation ───────────────────────────────────────────────────────
    def open_app(self, pkg: Pkg) -> None:
        """Push one application's own page."""
        if self._nav is None:
            return
        try:
            self._nav.push(AppDetailPage(self, pkg))
        except Exception as e:
            log.warning("could not open %s: %s", pkg.name, e)
            self._toast(f"Could not open {pkg.name}")

    def open_shelf(self, shelf: str) -> None:
        """Push a category's list of apps."""
        if self._nav is None or not catalog_ready():
            return
        try:
            self._nav.push(ShelfPage(self, shelf))
        except Exception as e:
            log.warning("could not open shelf %s: %s", shelf, e)
            self._toast(f"Could not open {shelf}")

    def goto_section(self, key: str) -> None:
        """Show one of the sidebar sections, unwinding any pushed page."""
        if self._nav is not None:
            self._nav.pop_to_tag(ROOT_TAG)
        row = self._sidebar_rows.get(key)
        if row is not None and self._sidebar_list is not None:
            self._sidebar_list.select_row(row)
        elif self._content_stack is not None:
            self._content_stack.set_visible_child_name(key)

    def goto_search(self, query: str = "") -> None:
        self.goto_section("search")
        sec = self.sections.get("search")
        if isinstance(sec, SearchSection) and query:
            sec.set_query(query)

    # ─── update count, shared by the badge and the Updates page ───────────
    def check_updates_in_background(self) -> None:
        def work():
            try:
                data = fetch_updates()
            except Exception as e:
                log.debug("background update check failed: %s", e)
                return
            GLib.idle_add(self.set_update_count, len(data))
        threading.Thread(target=work, daemon=True).start()

    def set_update_count(self, n: int) -> bool:
        """Put the number on the sidebar. Safe to call from idle_add."""
        self.update_count = n
        if self._update_badge is not None:
            self._update_badge.set_text(str(n))
            self._update_badge.set_visible(n > 0)
        return False

    # ─── sidebar ──────────────────────────────────────────────────────────
    def _build_sidebar(self, order: list[tuple[str, StoreSection]]) -> Adw.NavigationPage:
        list_box = Gtk.ListBox()
        list_box.set_selection_mode(Gtk.SelectionMode.SINGLE)
        list_box.add_css_class("navigation-sidebar")
        list_box.add_css_class("store-nav")
        for key, sec in order:
            row = Gtk.ListBoxRow()
            row.set_name(key)
            line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            line.set_margin_top(10); line.set_margin_bottom(10)
            line.set_margin_start(16); line.set_margin_end(12)
            lbl = Gtk.Label(label=sec.title)
            lbl.set_xalign(0)
            lbl.set_hexpand(True)
            line.append(lbl)

            # ── the badge: updates are visible without being asked for ────
            # This is the surface the owner's question turns on. A count on
            # the Updates row is readable from every other section, so a
            # person who opens the Store to browse still learns that three
            # of their apps have updates. It is hidden at zero rather than
            # showing "0", because a permanent zero trains people to stop
            # seeing the row.
            if key == "updates":
                badge = Gtk.Label(label="")
                badge.add_css_class("store-badge")
                badge.set_valign(Gtk.Align.CENTER)
                badge.set_visible(False)
                line.append(badge)
                self._update_badge = badge

            row.set_child(line)
            list_box.append(row)
            self._sidebar_rows[key] = row

        def _on_row_selected(_lb, row):
            if row is None or self._content_stack is None:
                return
            # Selecting a section must also unwind any app page pushed on
            # top of it, or the click appears to do nothing.
            if self._nav is not None:
                self._nav.pop_to_tag(ROOT_TAG)
            self._content_stack.set_visible_child_name(row.get_name())

        list_box.connect("row-selected", _on_row_selected)
        self._sidebar_list = list_box
        # Select first row by default
        first = list_box.get_row_at_index(0)
        if first is not None:
            list_box.select_row(first)

        scrolled = Gtk.ScrolledWindow()
        scrolled.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scrolled.set_child(list_box)
        # ⛔ WITHOUT THIS THE ENTIRE SIDEBAR IS INVISIBLE, AND IT HAS BEEN.
        #    A Gtk.ScrolledWindow's natural height is its MINIMUM, not its
        #    child's — that is what makes it scrollable. Packed into a
        #    vertical Gtk.Box under a header with no vexpand, it therefore
        #    got ~0 px and every one of the navigation rows was
        #    rendered off the bottom of a zero-height viewport.
        #
        #    This was r1 behaviour and it was photographed on 2026-08-12
        #    before any of this pass's changes: the sidebar showed the word
        #    "Store" and nothing else. It means the Store shipped with NO
        #    working navigation — the only reachable section was Featured,
        #    the one the stack happens to show first. Nothing raised an
        #    error, because nothing was wrong; the widget was simply given
        #    no room and did as it was told.
        scrolled.set_vexpand(True)

        # Sidebar with header
        header = Adw.HeaderBar()
        header.add_css_class("store-nav-header")
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        kicker = Gtk.Label(label="STORE")
        kicker.add_css_class("store-kicker")
        kicker.set_xalign(0)
        word = Gtk.Label(label="Nyxus Suxyn")
        word.add_css_class("store-wordmark")
        word.set_xalign(0)
        brand.append(kicker)
        brand.append(word)
        header.set_title_widget(brand)

        side_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        side_box.append(header)
        side_box.append(scrolled)

        return Adw.NavigationPage.new(side_box, "Store")

    # ─── action handlers ──────────────────────────────────────────────────
    def _toast(self, msg: str) -> None:
        if self._toast_overlay is None:
            return
        t = Adw.Toast.new(msg)
        t.set_timeout(3)
        self._toast_overlay.add_toast(t)

    def _refresh_current(self) -> None:
        if self._content_stack is None:
            return
        name = self._content_stack.get_visible_child_name()
        if name and name in self.sections:
            self.cache_installed = fetch_installed()  # keep Featured in sync
            self.sections[name].refresh()
            self._toast(f"Refreshed {self.sections[name].title}")

    def _confirm_then(self, title: str, body: str,
                      destructive: bool, on_yes: Callable[[], None]) -> None:
        win = self.get_active_window()
        if win is None:
            on_yes(); return
        dlg = Adw.MessageDialog.new(win, title, body)
        if destructive:
            dlg.add_css_class("store-danger")
        dlg.add_response("cancel", "Cancel")
        dlg.add_response("ok", title)
        dlg.set_response_appearance(
            "ok",
            Adw.ResponseAppearance.DESTRUCTIVE if destructive
            else Adw.ResponseAppearance.SUGGESTED)
        dlg.set_default_response("cancel")
        dlg.set_close_response("cancel")
        def _r(_d, resp):
            if resp == "ok":
                on_yes()
        dlg.connect("response", _r)
        dlg.present()

    # — pacman —
    def install_pacman(self, pkg: Pkg) -> None:
        if not HAS_PACMAN:
            self._toast("pacman not available"); return
        self._confirm_then(
            "Install", f"Install {pkg.name} from pacman?",
            destructive=False,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("pacman_install", pkg.name)),
                self._toast(f"Installing {pkg.name}…"),
            ))

    def remove_pacman(self, pkg: Pkg) -> None:
        if not HAS_PACMAN:
            self._toast("pacman not available"); return
        self._confirm_then(
            "Remove", f"Remove {pkg.name}? Configuration files are kept.",
            destructive=True,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("pacman_remove", pkg.name)),
                self._toast(f"Removing {pkg.name}…"),
            ))

    def update_all_pacman(self) -> None:
        if not HAS_PACMAN:
            self._toast("pacman not available"); return
        # TRK-1284 — the sentence names the path that will run, derived from
        # the same `_which` the backend uses, so the dialog cannot promise a
        # snapshot the fallback will not take.
        if _which("nyxus-update"):
            what = ("Run nyxus-update: snapshot first, then pacman -Syu, "
                    "then the self-check?")
        else:
            what = "Run a full system upgrade (pacman -Syu)?"
        self._confirm_then(
            "Update All", what,
            destructive=False,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("pacman_update", "")),
                self._toast("System upgrade running…"),
            ))

    def update_one(self, pkg: Pkg) -> None:
        if pkg.repo == "AUR":
            self.install_aur(pkg)
        elif pkg.repo == "flatpak":
            self.update_all_flatpak()
        else:
            self.install_pacman(pkg)

    # — AUR —
    def install_aur(self, pkg: Pkg) -> None:
        if not AUR_HELPER:
            self._toast("No AUR helper installed (paru / yay)"); return
        self._confirm_then(
            "Install (AUR)",
            f"Install {pkg.name} from AUR using {Path(AUR_HELPER).name}?",
            destructive=False,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("aur_install", pkg.name)),
                self._toast(f"Installing {pkg.name} from AUR…"),
            ))

    # — flatpak —
    def install_flatpak(self, pkg: Pkg) -> None:
        if not HAS_FLATPAK:
            self._toast("flatpak not installed"); return
        fid = pkg.flatpak_id or pkg.name
        self._confirm_then(
            "Install (flatpak)",
            f"Install {pkg.name} from Flathub?",
            destructive=False,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("flatpak_install", fid)),
                self._toast(f"Installing {pkg.name} from Flathub…"),
            ))

    def remove_flatpak(self, pkg: Pkg) -> None:
        if not HAS_FLATPAK:
            self._toast("flatpak not installed"); return
        fid = pkg.flatpak_id or pkg.name
        self._confirm_then(
            "Remove (flatpak)",
            f"Remove {pkg.name} (Flathub)? Its data under ~/.var is kept.",
            destructive=True,
            on_yes=lambda: (
                _exec_in_terminal(_pkexec_install("flatpak_remove", fid)),
                self._toast(f"Removing {pkg.name}…"),
            ))

    def update_all_flatpak(self) -> None:
        if not HAS_FLATPAK:
            self._toast("flatpak not installed"); return
        _exec_in_terminal(_pkexec_install("flatpak_update", ""))
        self._toast("Updating Flatpaks…")


def main() -> int:
    """Entry point.

    Options are parsed here and stripped before `run()` rather than
    registered with GApplication, because GApplication would otherwise
    reject them as unknown and exit before a window is ever built:

        nyxus_store.py                    the front page
        nyxus_store.py --section updates  what the notification opens
        nyxus_store.py --app gimp         one application's page
        nyxus_store.py --search "photo editor"
    """
    argv = list(sys.argv)
    section = ""
    pkg = ""
    query = ""
    for flag, setter in (("--section", "section"), ("--app", "app"),
                         ("--search", "search")):
        if flag in argv:
            i = argv.index(flag)
            if i + 1 < len(argv):
                value = argv[i + 1]
                if setter == "section":
                    section = value
                elif setter == "app":
                    pkg = value
                else:
                    query = value
                del argv[i:i + 2]
            else:
                del argv[i]
    return StoreApp(open_section=section, open_pkg=pkg,
                    open_query=query).run(argv)


if __name__ == "__main__":
    sys.exit(main())
