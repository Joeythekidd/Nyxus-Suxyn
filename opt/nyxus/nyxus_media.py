#!/usr/bin/env python3
"""
NYXUS Media — the build's music player.

The desktop had a bar that shows Now Playing, a beat daemon that listens to
the sink, a lock screen that draws the current track's art, and no player to
put anything in any of them. Every one of those surfaces reads MPRIS, so the
single most important thing this app does is not the window: it is
`org.mpris.MediaPlayer2.nyxus` on the session bus. Open this player and the
bar, the flyout, the lock screen and `playerctl` all light up at once,
because they were already asking.

── what it is ─────────────────────────────────────────────────────────────
  · a library that finds your music, reads its tags, and sorts A→Z
  · duplicate care that does NOT delete anything on its own
  · a mix builder — playlists you make, save and play, written as .m3u8
  · output device + master volume; per-app Pulse sliders stay folded
  · a 10-band equaliser with presets, live on the playing stream
  · a spectrum analyser painted in glacier ice, behind the transport
  · Home as a record shelf: a 320 px hero cover over the same art blurred
    and darkened as the backdrop, fresh keeps, the album grid, the roster;
    Songs as dense rows with 44 px thumbs; an Albums grid; Queue; lyrics
    on the flip side of the Now Playing cover (L)
  · a live library: the Keeps folder and the tape's index are watched, so
    a kept song appears while the window is open

── the decisions, and why ─────────────────────────────────────────────────

**GStreamer, not mpv.** The ISO already ships gst-plugins-{good,bad,ugly} and
gst-libav for mpv's codec coverage, so the decoders are paid for. What that
buys us on top is `equalizer-10bands` and `spectrum` as pipeline elements —
the EQ and the visualiser are the SAME audio path as playback, not a
second process guessing at what the first one is doing. `nyxus-beatd` runs
cava against the sink monitor because it has to listen from outside; this
app is inside, so it does not.

**No new packages.** Tags come from GstPbutils.Discoverer (ships with
gst-plugins-base), art from GdkPixbuf, D-Bus from Gio, the mixer from
`pactl` — which is what `nyxus_settings.py`'s SoundPage already shells to.
Nothing here asks the profile for a dependency it does not already carry.

**Duplicates are shown, never silently removed.** The ask was to "get rid of
duplicates", and the literal reading — delete files at scan time — is how a
music tool eats somebody's only copy of something. So: the library COLLAPSES
duplicates on sight (you see one row, badged with how many copies back it),
and Care is where you can actually act. Removal goes through
`Gio.File.trash()`, never `unlink`, and never without a confirmation naming
the files. Nothing is deleted by a scan.

**"Alphabetical" means alphabetical to a person.** `sort_key()` folds case
and accents and drops a leading article, so "The Beatles" files under B,
"Ólafur" under O, and "a-ha" next to "Aaliyah". A raw codepoint sort is what
makes a music app look like a directory listing.

── where things live ──────────────────────────────────────────────────────
    ~/.config/nyxus/media.json                  settings, EQ, folders
    ~/.local/share/nyxus/media/library.json     tag cache (keyed by mtime+size)
    ~/.local/share/nyxus/media/art/             extracted cover art
    ~/.local/share/nyxus/media/mixes/*.m3u8     your mixes, in a standard format

The mixes are plain extended M3U on purpose. A playlist you cannot open in
anything else is a playlist you do not own.

    nyxus-media                 open the library
    nyxus-media <file|dir> …    play these now

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import random
import re
import shutil
import subprocess
import sys
import threading
import time
import unicodedata
from pathlib import Path

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Gst", "1.0")
gi.require_version("GstPbutils", "1.0")
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import (  # noqa: E402
    Gtk, Gdk, Gio, GLib, GObject, Gst, GstPbutils, GdkPixbuf, Pango,
    PangoCairo,
)

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
# ⛔ There is deliberately no network fallback here — see nyxus_chrome.py's
# header and gate 13q13. A missing module is a packaging bug to be fixed in
# the profile, not something to download at runtime.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE, ELEVATED,
        TEAL, AZURE, INDIGO, VIOLET, PLUM, SWEEP, GREEN_OK, RED_FIXED,
        RAMP_TEAL, RADIUS_CARD, RADIUS_PILL,
        FONT_UI, FONT_MONO, FONT_GRAFFITI, FONT_TECH, FONT_DISPLAY,
        PANEL_MID, GOLD_GLOW,
        ACCENT_PRIMARY, hex_to_rgba_tuple, rgba_str, assert_no_forbidden,
        install_hud_css, accent_family,
        # ⚠ THE SPRAY SET'S FIVE COLOURS, RESOLVED BY NAME. Four of them were
        # typed as hex literals down at `SPRAY_SET` — and every one of them
        # already had a published name here, so they were not new colours at
        # all, they were the palette RETYPED. That is the class of defect that
        # makes an app stop following the palette when it moves: rename or
        # retune ORCHID and this app keeps painting the old one forever.
        ORCHID, TEAL_GLOW, MARK_GLOW,
        # ⚠ THE SEVEN ICE RUNGS, FOR THE SAME REASON. `ICE_FOCUS` … `ICE_PEAK`
        # below used to type the glacier ladder out by hand even though this
        # very import was already open — the exact retyping the note above
        # describes, one screen further down. `GLACIER` is `theme/accent.json`
        # `_paint_layers.glacier`; the rungs with their own constants are
        # taken by name and glacier[1] by index, since it has none.
        GLACIER, GLACIER_DEEP, GLACIER_HAIRLINE, GLACIER_INTERACTIVE,
        GLACIER_PEAK, GLACIER_PRIMARY,
    )
except Exception as exc:                                  # pragma: no cover
    # There is no second copy of the palette in this file, by rule
    # ("Forbidden: per-app palettes anywhere else in the codebase"), so a
    # missing module is fatal and says so rather than quietly rendering in
    # some other product's colours.
    sys.stderr.write(
        f"nyxus-media: cannot import nyxus_palette ({exc}).\n"
        f"  It ships at /opt/nyxus/nyxus_palette.py. This app will not\n"
        f"  invent its own colours — fix the install instead.\n")
    sys.exit(1)

try:
    from nyxus_glass import apply_glass, head_rule, widget_face
except Exception:                                          # pragma: no cover
    def apply_glass(window, extra_css=""):                 # type: ignore
        prov = Gtk.CssProvider()
        prov.load_from_data(extra_css.encode())
        Gtk.StyleContext.add_provider_for_display(
            window.get_display(), prov,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    def head_rule():                                       # type: ignore
        return Gtk.Box()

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

# GStreamer is initialised HERE, at import, not in the Engine.
#
# The library scanner uses GstPbutils to read tags and it runs on a worker
# thread that can start before any Engine exists — which it did, and the
# scan died on the thread with `Couldn't create 'uridecodebin'` while the UI
# sat there showing an empty library and no error. Init is idempotent, so
# the honest fix is to stop making one component's correctness depend on
# another component's constructor having run first.
Gst.init(None)

# What this process calls itself to the rest of the system.
#
# pulsesink takes its PulseAudio client name from the GLib application
# name, and without this the player appeared in every mixer on the machine
# — its own Applications page, Settings' SoundPage, pavucontrol — as
# "python3". Photographed: the row read `python3 · 'a-ha moment' by 'a-ha'`.
# The stream description was already right; only the thing producing it was
# anonymous.
GLib.set_application_name("NYXUS Media")
GLib.set_prgname("nyxus-media")

APP_ID = "io.nyxus.Media"
MPRIS_NAME = "org.mpris.MediaPlayer2.nyxus"
MPRIS_PATH = "/org/mpris/MediaPlayer2"

CONF_DIR = Path(GLib.get_user_config_dir()) / "nyxus"
CONF_FILE = CONF_DIR / "media.json"
DATA_DIR = Path(GLib.get_user_data_dir()) / "nyxus" / "media"
CACHE_FILE = DATA_DIR / "library.json"
ART_DIR = DATA_DIR / "art"

# Extracted images proven NOT to be covers -- see Library._reject_source_icons.
# Process-lifetime, rebuilt from the library on every scan.
REJECTED_ART: set[str] = set()
# TRK-3960 — how many DIFFERENT records one image must turn up under
# before it is judged a player icon rather than a sleeve. Measured on
# the owner's 315 kept songs: source icons appear under 102 and 16
# albums, every real cover under exactly 1. The old bound was "more
# than one", which convicted four of his real covers.
# ⚠ `nyxus-tape.COVER_ICON_ALBUMS` is this same number applied at
# capture time. They must move together.
ICON_ALBUMS = 3
MIX_DIR = DATA_DIR / "mixes"

# TRK-3819 — where the tape writes what it keeps. It sits INSIDE ~/Music, so
# the library scanner already finds these files and there is no import step,
# no copy and no second index. Defined once: a second spelling of this path
# is exactly how two halves of one feature drift apart.
KEEPS_DIR = Path.home() / "Music" / "NYXUS Keeps"
# The scanner walks resolved paths (`_walk` calls os.path.realpath on every
# root), so the prefix a track is tested against must be resolved too — with
# a symlinked ~/Music a raw string compare would report every keep unkept.
KEEPS_PREFIX = os.path.realpath(str(KEEPS_DIR)) + os.sep

# TRK-3831 — the tape's armed state. Written ONLY by `nyxus-tape`, atomically
# (tmp + rename), so a reader never sees half a document. This app READS it
# and never writes it: one writer is the entire reason the bar lamp, Settings
# and this row cannot disagree. docs/CONTRACT_TAPE_CONTROL.md is the whole
# interface and nothing here needs to read nyxus-tape's source.
TAPE_STATE = CONF_DIR / "tape.json"
# ⚠ `armed` ALONE IS A LIE WAITING TO HAPPEN. A daemon SIGKILLed by an OOM, a
# reboot or a session teardown never gets to write `armed: false`, so a
# surface bound to the flag stays lit for ever describing a tape that does not
# exist. The daemon re-stamps `beat` every 10 s; 45 s is 4.5 missed beats.
# `shell/TapeState.qml` does exactly this and nothing else.
TAPE_STALE_SEC = 45

AUDIO_EXT = {
    ".mp3", ".flac", ".ogg", ".oga", ".opus", ".m4a", ".mp4", ".aac", ".wav",
    ".wma", ".aiff", ".aif", ".ape", ".wv", ".mpc", ".alac", ".m4b", ".spx",
}

# equalizer-10bands' own centre frequencies, labelled the way a person reads
# them. The element defines the values; this list only names them.
EQ_LABELS = ["30", "60", "120", "240", "470", "950", "1.9k", "3.8k", "7.5k", "15k"]

EQ_PRESETS: dict[str, list[float]] = {
    "Flat":        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    "Bass Boost":  [6.5, 5.5, 4.0, 2.0, 0, 0, 0, 0, 0, 0],
    "Bass Cut":    [-6.0, -5.0, -3.5, -1.5, 0, 0, 0, 0, 0, 0],
    "Vocal":       [-2.0, -1.5, 0, 2.5, 4.0, 4.0, 2.5, 1.0, 0, -1.0],
    "Rock":        [4.5, 3.0, 1.0, -1.0, -1.5, 0.5, 2.5, 4.0, 4.5, 4.0],
    "Pop":         [-1.0, 1.5, 3.0, 3.5, 2.5, 0, -1.0, -1.0, 0, 1.0],
    "Jazz":        [3.0, 2.0, 0.5, 1.5, -1.0, -1.0, 0, 1.0, 2.5, 3.5],
    "Classical":   [3.5, 2.5, 1.0, 0, 0, 0, -1.0, -1.5, -1.5, -2.5],
    "Electronic":  [4.5, 3.5, 0.5, -1.5, -2.0, 1.0, 0.5, 1.5, 4.0, 4.5],
    "Night":       [-3.0, -2.0, 0, 2.0, 3.0, 3.0, 1.5, 0, -1.5, -3.0],
}

REPEAT_MODES = ("off", "all", "one")

# ── the glyphs, and why they are not emoji ──────────────────────────────
# The first cut used 🔀 🔁 📊 🔊 🔇 ⏱. Photographed on the live session they
# render in the system's COLOUR emoji face — the shuffle and repeat buttons
# came out as orange rounded squares and the analyser toggle as a blue one,
# three off-palette colours the theme never chose, sitting in the middle of
# the transport. A colour emoji cannot be tinted by CSS, so `.transport.on`
# could not mark them active either.
#
# These are plain monochrome characters. They take the foreground colour,
# so the accent state actually shows, and they carry no colour of their own
# for the palette to disagree with. The transport triangles (▶ ⏸ ⏮ ⏭) are
# kept — those already render as text, and they are the one set everybody
# recognises instantly.
GLYPH_PLAY = "▶"
GLYPH_PAUSE = "⏸"
GLYPH_PREV = "⏮"
GLYPH_NEXT = "⏭"
GLYPH_SHUFFLE = "⇄"
GLYPH_REPEAT = "↻"
GLYPH_REPEAT_ONE = "↻₁"
GLYPH_VIS = "≋"
GLYPH_VOL = "♪"
GLYPH_MUTE = "✕"
GLYPH_SLEEP = "◷"
GLYPH_HEART = "♡"
GLYPH_HEART_ON = "♥"
GLYPH_BACK = "‹"

# Glacier ice chrome (owner 2026-08-20). These rungs live in
# theme/accent.json `_paint_layers.glacier`, so 13q11 accepts them.
# Hover is glacier[5], focus is glacier[0]. The spectrum uses this
# ice ramp, not the teal→plum sweep.
#
# ⚠ THESE ARE ALIASES, NOT VALUES. Every line here used to carry the hex of a
# rung that already had a published name in the import at the top of this
# file, so the ladder was being COPIED rather than referenced and a retune of
# glacier would have left this app painting the old ice forever. Values are
# byte-for-byte what they were; only the source moved.
ICE_FOCUS = GLACIER_INTERACTIVE   # glacier[0]
ICE_NAV = GLACIER[1]              # glacier[1] — no separate constant, by index
ICE_DEEP = GLACIER_DEEP           # glacier[3]
ICE_SEAM = GLACIER_HAIRLINE       # glacier[4] · THE SEAM
ICE_HOVER = GLACIER_PRIMARY       # glacier[5]
ICE_PEAK = GLACIER_PEAK           # glacier[6]
ICE_ELEVATED = ELEVATED   # accent.json elevated — face body, opaque, not a veil
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)

# ── THE GROUNDS — ONE PALETTE, NO SECOND WALL ─────────── redesign 09-08 ──
#
# ⚠ THIS BLOCK USED TO CARRY FIVE GREY HEXES MEASURED OFF A REFERENCE IMAGE
# (#323439 / #2b2c30 / #222222 / #2a2b2f / #3a3c41) AND A GREY TYPE LADDER
# (#f8f8f6 / #a5a6a8 / #9c9c9c). None of them is a palette constant, so the
# app was painting a second product's grounds inside this one. The owner's
# redesign law is ONE PALETTE: every colour below is a `nyxus_palette` name
# or an alpha of one. The floor is the shared chrome's near-black glass
# (`nyxus_glass.glass_stack`), the chips are PANEL_MID, the seams are
# glacier[4] at 45 %, and the type is the canon ladder.
#
# The old names are KEPT as aliases so nothing downstream has to move.
LIB_RAIL     = PANEL_MID                          # chip fill rgba(3,7,9,0.34)
LIB_CHROME   = PANEL_MID
LIB_GROUND   = "transparent"                      # the glass floor shows
LIB_STRIPE   = rgba_str(VOID, 0.34)               # a hover / odd-row wash
LIB_SEAM     = rgba_str(GLACIER_HAIRLINE, 0.45)   # 1 px glacier hairline
LIB_TEXT     = WHITE_OFF                          # #edf1ff primary
LIB_TITLE    = GREY_LIGHT                         # #c9d0e8 secondary
LIB_DIM      = GREY_TERTIARY                      # #a8aecc dim

# ── MARKS ────────────────────────────────────────────────────────────────
# The PLAYING mark is PLUM (#ae206c) -- a 3 px bar at the left of the row
# that is on, and nowhere else. The ACTIVE / hover mark is ICE
# (glacier[5] #b7e6f2) as a hairline or as type, never as a filled plate:
# the redesign law bans opaque teal plates, glows and shadows.
# GOLD_GLOW is a point of light only: the mono kicker over the hero and the
# duration of the row that is playing.
PLATE_DEEP = ICE_NAV
PLATE_BASE = PANEL_MID    # what used to be the solid plate is now the chip fill
PLATE_GLOW = ICE_HOVER    # the ring / seek fill / hover hairline = ice
MARK_PLUM = PLUM          # #ae206c -- the playing bar
KICKER_GOLD = GOLD_GLOW   # #d8a464 -- kickers and the playing duration

# How many spectrum bands the analyser asks for. 48 is enough to read as a
# spectrum at bar-strip size and cheap enough to repaint at 25 Hz.
SPECTRUM_BANDS = 48
SPECTRUM_INTERVAL_NS = 40_000_000   # 25 messages/sec

# ── the analyser's response curve, and why these numbers ────────────────
# Measured, not guessed. The first cut mapped raw dB from a -72 floor and
# then applied an exponent, and against PINK noise — the standard stand-in
# for music, because music and pink noise share the same roughly -3 dB per
# octave slope — every bar landed between 0.11 and 0.38 of the available
# height. A meter that uses the bottom fifth of itself on ordinary material
# is not a meter; it is a decoration that happens to twitch.
#
# `spectrum` reports LINEAR frequency bands, so band 47 covers 21–21.5 kHz
# where music has almost nothing, while band 0 holds the kick drum. TILT is
# a straight dB correction across that slope: +0.45 dB per band, ~+21 dB by
# the top. It is applied in dB rather than as a multiplier on the finished
# height because the slope it is cancelling is itself a dB slope — that is
# the whole reason the first attempt could not be fixed by tuning its
# multiplier.
#
# After the tilt, pink noise reads flat and lands mid-height, so a real
# track has room to move in both directions. FLOOR/CEIL then set what
# counts as silence and what counts as loud. THRESHOLD is what the element
# is told to bother reporting, and it sits below FLOOR on purpose: clamping
# at the display floor would throw away the difference between "quiet" and
# "silent" before it ever reached the drawing code.
SPECTRUM_THRESHOLD = -80      # dB the element reports down to
SPECTRUM_FLOOR = -62.0        # dB drawn as silence
SPECTRUM_CEIL = -20.0         # dB drawn as full height
SPECTRUM_TILT_DB = 0.45       # dB added per band, cancelling music's slope


# ═══════════════════════════════════════════════════════════════════════
#  small helpers
# ═══════════════════════════════════════════════════════════════════════

_ARTICLES = ("the ", "a ", "an ")


def sort_key(text: str) -> str:
    """Fold a string to something that sorts the way a person alphabetises.

    Case and accents are removed, a leading article is dropped, and anything
    that is not a letter or digit stops mattering. Without this, uppercase
    sorts before lowercase, "Ólafur" lands after "Z", and every album by
    "The ..." piles up under T.
    """
    if not text:
        return "￿"          # untitled sorts last, never first
    s = unicodedata.normalize("NFKD", text.casefold())
    s = "".join(c for c in s if not unicodedata.combining(c))
    for art in _ARTICLES:
        if s.startswith(art):
            s = s[len(art):]
            break
    s = re.sub(r"[^a-z0-9 ]+", " ", s)
    return re.sub(r"\s+", " ", s).strip() or "￿"


def plural(n: int, one: str, many: str | None = None) -> str:
    """`3 tracks` / `1 track`. Worth a helper because the alternative is
    "1 copy(ies)", which is what this app said in four places before
    somebody read a screenshot."""
    return f"{n} {one if n == 1 else (many or one + 's')}"


def clock(seconds: float) -> str:
    """Seconds → m:ss, or h:mm:ss once it earns the hour."""
    if seconds is None or seconds < 0 or seconds != seconds:
        return "0:00"
    s = int(seconds)
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h}:{m:02d}:{sec:02d}" if h else f"{m}:{sec:02d}"


def run(cmd: list[str], timeout: float = 3.0) -> tuple[int, str]:
    """Run a helper and return (rc, stdout). Never raises."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, p.stdout
    except Exception:
        return 127, ""


def have(binary: str) -> bool:
    return shutil.which(binary) is not None


def load_json(path: Path, default):
    try:
        with open(path, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return default


def save_json(path: Path, data) -> None:
    """Write atomically. A half-written library cache read at next launch is
    how a scan's worth of work disappears."""
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(path.suffix + ".tmp")
        with open(tmp, "w", encoding="utf-8") as fh:
            json.dump(data, fh, ensure_ascii=False, separators=(",", ":"))
        os.replace(tmp, path)
    except Exception:
        pass


def music_dirs() -> list[str]:
    """The folders scanned when the user has not chosen any."""
    out = []
    xdg = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_MUSIC)
    if xdg:
        out.append(xdg)
    home_music = str(Path.home() / "Music")
    if home_music not in out:
        out.append(home_music)
    return [d for d in out if os.path.isdir(d)] or out[:1]


# ═══════════════════════════════════════════════════════════════════════
#  settings
# ═══════════════════════════════════════════════════════════════════════

class Settings:
    """The app's own preferences. Deliberately a plain dict on disk — the
    desktop's accent and theme are owned elsewhere and are only READ here."""

    DEFAULTS = {
        "folders": [],
        "volume": 0.85,
        "shuffle": False,
        "repeat": "off",
        "eq_enabled": False,
        "eq_preset": "Flat",
        "eq_bands": [0.0] * 10,
        "sort": "title",
        "collapse_dupes": True,
        "visualiser": True,
        "last_track": "",
        "loved": [],
        "recent_paths": [],
        "volume_before_mute": 0.85,
        # redesign 09-08 · the Now Playing hero shows the LYRICS instead of
        # the art when this is on (the "L" key / the LYRICS kicker). Kept
        # here so the flip survives a restart.
        "lyrics_flip": False,
    }

    def __init__(self):
        self.data = dict(self.DEFAULTS)
        self.data.update(load_json(CONF_FILE, {}) or {})
        if not self.data.get("folders"):
            self.data["folders"] = music_dirs()
        # A stored EQ curve from an older shape must not crash the sliders.
        bands = self.data.get("eq_bands") or []
        if len(bands) != 10:
            self.data["eq_bands"] = [0.0] * 10
        if not isinstance(self.data.get("loved"), list):
            self.data["loved"] = []
        if not isinstance(self.data.get("recent_paths"), list):
            self.data["recent_paths"] = []

    def __getitem__(self, k):
        return self.data.get(k, self.DEFAULTS.get(k))

    def __setitem__(self, k, v):
        self.data[k] = v
        self.save()

    def save(self):
        save_json(CONF_FILE, self.data)


# ═══════════════════════════════════════════════════════════════════════
#  the library
# ═══════════════════════════════════════════════════════════════════════

class Track(GObject.Object):
    """One playable file. A GObject so a Gio.ListStore can hold it and
    GTK's list views can recycle rows against it."""

    __gtype_name__ = "NyxusMediaTrack"

    def __init__(self, path: str, meta: dict):
        super().__init__()
        self.path = path
        self.title = meta.get("title") or Path(path).stem
        self.artist = meta.get("artist") or ""
        self.album = meta.get("album") or ""
        self.genre = meta.get("genre") or ""
        self.year = meta.get("year") or 0
        self.track_no = meta.get("track") or 0
        self.duration = float(meta.get("duration") or 0.0)
        self.art = meta.get("art") or ""
        # TRK-3961 — true when `art` came off a SIBLING track of the same
        # record rather than out of this file. Nothing downstream may
        # present a borrowed cover as this file's own tag.
        self.art_borrowed = False
        self.size = int(meta.get("size") or 0)
        self.bitrate = int(meta.get("bitrate") or 0)
        self.mtime = int(meta.get("mtime") or 0)
        # filled in by the duplicate pass
        self.dupes: list[str] = []

        # TRK-3819 — answered once, at construction: the library filter runs
        # this per row on every keystroke, and a file cannot move while its
        # Track exists (a rescan builds new ones).
        self.kept = path.startswith(KEEPS_PREFIX)

        self.k_title = sort_key(self.title)
        self.k_artist = sort_key(self.artist)
        self.k_album = sort_key(self.album)
        self._haystack = " ".join(
            (self.title, self.artist, self.album, self.genre)).casefold()

    # What makes two files "the same recording" even when the bytes differ:
    # the same artist and title, at the same length to within a couple of
    # seconds. Encoder padding and a different rip of the same CD move the
    # duration by well under that; two different songs essentially never
    # collide on all three.
    def recording_key(self) -> str:
        return f"{self.k_artist}\x1f{self.k_title}\x1f{int(self.duration + 0.5) // 3}"

    def matches(self, needle: str) -> bool:
        return needle in self._haystack

    def uri(self) -> str:
        return Gst.filename_to_uri(self.path)

    def label(self) -> str:
        return f"{self.artist} — {self.title}" if self.artist else self.title


class Library(GObject.Object):
    """Scans folders, caches tags, and works out what is a duplicate.

    The scan runs on a worker thread and reports back through GLib.idle_add;
    the cache is keyed by (mtime, size) so a rescan of an unchanged library
    costs a stat() per file instead of a decode.
    """

    __gtype_name__ = "NyxusMediaLibrary"

    __gsignals__ = {
        "progress": (GObject.SignalFlags.RUN_FIRST, None, (int, int, str)),
        "loaded":   (GObject.SignalFlags.RUN_FIRST, None, ()),
    }

    def __init__(self, settings: Settings):
        super().__init__()
        self.settings = settings
        self.tracks: list[Track] = []
        self.dupe_groups: list[list[Track]] = []
        self._cache: dict = load_json(CACHE_FILE, {}) or {}
        self._scanning = False
        self._cancel = threading.Event()

    # ── scanning ──────────────────────────────────────────────────────
    def scan_async(self):
        if self._scanning:
            return
        self._scanning = True
        self._cancel.clear()
        threading.Thread(target=self._scan, daemon=True).start()

    def cancel(self):
        self._cancel.set()

    def _walk(self) -> list[str]:
        found: list[str] = []
        seen_dirs: set[str] = set()
        for folder in self.settings["folders"]:
            root = os.path.realpath(os.path.expanduser(folder))
            if not os.path.isdir(root):
                continue
            for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
                real = os.path.realpath(dirpath)
                # A symlink loop inside a music folder is not exotic — one
                # ~/Music/all -> ~/Music is enough to walk forever.
                if real in seen_dirs:
                    dirnames[:] = []
                    continue
                seen_dirs.add(real)
                dirnames[:] = [d for d in dirnames if not d.startswith(".")]
                for name in filenames:
                    if os.path.splitext(name)[1].lower() in AUDIO_EXT:
                        found.append(os.path.join(dirpath, name))
                if self._cancel.is_set():
                    return found
        return found

    def _scan(self):
        files = self._walk()
        total = len(files)
        disc = GstPbutils.Discoverer.new(8 * Gst.SECOND)
        out: list[Track] = []
        cache = self._cache
        dirty = False

        for i, path in enumerate(files):
            if self._cancel.is_set():
                break
            try:
                st = os.stat(path)
            except OSError:
                continue
            key = path
            ent = cache.get(key)
            if not (ent and ent.get("mtime") == int(st.st_mtime)
                    and ent.get("size") == st.st_size):
                ent = self._read_tags(disc, path, st)
                cache[key] = ent
                dirty = True
            out.append(Track(path, ent))
            if i % 25 == 0 or i == total - 1:
                GLib.idle_add(self.emit, "progress", i + 1, total,
                              os.path.basename(path))

        # Drop cache rows for files that are gone, so the cache tracks the
        # library rather than growing forever.
        live = {t.path for t in out}
        for stale in [k for k in cache if k not in live]:
            cache.pop(stale, None)
            dirty = True

        out.sort(key=lambda t: (t.k_title, t.k_artist))
        if dirty:
            save_json(CACHE_FILE, cache)

        def done():
            self.tracks = out
            self._reject_source_icons()
            self._find_duplicates()
            self._scanning = False
            self.emit("loaded")
            return False

        GLib.idle_add(done)

    def _read_tags(self, disc, path: str, st) -> dict:
        meta = {"mtime": int(st.st_mtime), "size": st.st_size}
        try:
            info = disc.discover_uri(Gst.filename_to_uri(path))
        except Exception:
            return meta
        dur = info.get_duration()
        meta["duration"] = (dur / Gst.SECOND) if dur > 0 else 0.0

        # Bitrate off the STREAM, not off the tags. Measured on a test
        # library: the tag is absent on most FLAC and MP3 files, so reading
        # it there returned 0 for eight files out of nine — and bitrate is
        # the first key in `_copy_rank`, which is how the duplicate pass
        # decides which copy of a song to keep. A dedupe that cannot tell a
        # FLAC from a 96 kbps re-encode is worse than none.
        try:
            audio = info.get_audio_streams()
            if audio:
                st_a = audio[0]
                meta["bitrate"] = (st_a.get_bitrate()
                                   or st_a.get_max_bitrate() or 0)
                meta["samplerate"] = st_a.get_sample_rate() or 0
                meta["depth"] = st_a.get_depth() or 0
        except Exception:
            pass

        tags = info.get_tags()
        if tags is None:
            return meta

        def s(tag):
            ok, val = tags.get_string(tag)
            return val.strip() if ok and val else ""

        def u(tag):
            ok, val = tags.get_uint(tag)
            return int(val) if ok else 0

        meta["title"] = s(Gst.TAG_TITLE)
        meta["artist"] = s(Gst.TAG_ARTIST) or s(Gst.TAG_ALBUM_ARTIST)
        meta["album"] = s(Gst.TAG_ALBUM)
        meta["genre"] = s(Gst.TAG_GENRE)
        meta["track"] = u(Gst.TAG_TRACK_NUMBER)
        # Only if the stream did not already give us a real number — the tag
        # is the weaker source and must not overwrite the measured one.
        meta["bitrate"] = meta.get("bitrate") or u(Gst.TAG_BITRATE)
        ok, dt = tags.get_date_time(Gst.TAG_DATE_TIME)
        if ok and dt:
            try:
                meta["year"] = dt.get_year()
            except Exception:
                pass
        art = self._extract_art(tags)
        if art:
            meta["art"] = art
        return meta

    # ── TRK-3832: art that is not art ─────────────────────────────────
    #
    # ⚠ THE BRIEF THAT OPENED THIS SAID THE OPPOSITE OF WHAT THE FILES SAY,
    # and the files are the authority. The brief: "21 of 22 carry EMBEDDED
    # COVER ART ... so each track already has its own real cover;
    # nyxus_media.py is not extracting it." Measured on his own 24 FLACs
    # with `ffmpeg -vcodec copy` and sha1, 2026-09-07:
    #
    #     dfe951bb13  120x120  16 files   a channel avatar ("JOSEPH PLAYLIST")
    #     8f322bfd2c  256x256   6 files   the CHROMIUM BROWSER LOGO
    #     none                  1 file    Planet Rock (Bonus Beats)
    #
    # TWO distinct images across twenty-three tagged files, spanning
    # Nicki Minaj, Travis Scott, Kendrick, Future, Rihanna, Vanilla Ice.
    # Extraction was never broken -- `_extract_art` had already pulled both
    # of these out correctly, which is exactly WHY every tile matched. The
    # recorder writes whatever MPRIS art the source exposed, and a browser
    # exposes its own icon. There is no per-track cover in these files to
    # recover, and no amount of ffmpeg or mutagen would produce one.
    #
    # So the discriminator is derived, not enumerated -- no digest list, no
    # size threshold, nothing that only describes the two icons somebody
    # happened to look at: AN IMAGE EMBEDDED IN FILES FROM MORE THAN ONE
    # ALBUM IS NOT AN ALBUM COVER. A real cover is shared by the tracks of
    # its own album and by nothing else. The next source icon, whatever it
    # looks like, fails the same test on the day it arrives.
    # ── TRK-3960 · the artist was never part of "which album" ─────────
    #
    # ⚠ THE KEY WAS `(k_artist, k_album)` AND THAT IS TWO BUGS IN ONE PAIR.
    # `nyxus-tape` ran the identical test at capture time against the
    # identical key and CONVICTED FOUR OF HIS REAL ALBUM COVERS with it --
    # Beam Me Up Scotty, Invasion of Privacy, The Pinkprint (Deluxe), Pink
    # Friday: Roman Reloaded The Re-Up. Measured in his cover-ledger against
    # the file mtimes: each conviction's timestamp equals the mtime of the
    # song being kept at that moment to the minute, so four songs were
    # written art-less as a direct result. `nyxus-tape`'s `album_key()`
    # carries the full receipt.
    #
    #   1 · the ARTIST. `xesam:artist` is a credit, not an identity. One
    #       album is "Nicki Minaj" on one track and "Nicki Minaj & Drake" on
    #       the next, and the pair key calls that two albums.
    #   2 · the EDITION. "The Pinkprint (Deluxe)" and "The Pinkprint
    #       (Deluxe Edition)" are one record spelled twice.
    #
    # This is the same discriminator as before -- an image under more than
    # one album is not a cover -- with the key it always meant.
    ALBUM_EDITION = re.compile(r"\s*[\(\[][^\)\]]*[\)\]]\s*")

    @staticmethod
    def _album_identity(t) -> str:
        """Which RECORD a track belongs to, for the icon test only.

        Deliberately NOT `t.k_album`: that is the SORT key and keeps the
        edition suffix, which is correct for sorting ("Deluxe" belongs after
        the plain issue) and wrong for identity.
        """
        return sort_key(Library.ALBUM_EDITION.sub(" ", t.album or ""))

    def _reject_source_icons(self):
        owners: dict[str, set] = {}
        for t in self.tracks:
            if t.art:
                owners.setdefault(t.art, set()).add(self._album_identity(t))
        # ⚠ THREE, NOT "more than one" -- and the threshold is measured, not
        # chosen. On his 315 kept songs the two populations do not overlap
        # or even approach each other: the Chromium logo turns up under 102
        # distinct albums, a YouTube channel avatar under 16, and EVERY real
        # cover under exactly 1. The old bound drew its line at 2, which is
        # inside the noise the tags produce; 3 sits in a gap 99 albums wide.
        # `nyxus-tape.COVER_ICON_ALBUMS` is the same number for the same
        # reason and the two must move together.
        junk = {a for a, albums in owners.items()
                if len(albums) >= ICON_ALBUMS}
        REJECTED_ART.update(junk)
        for t in self.tracks:
            if t.art in REJECTED_ART:
                # Cleared in memory only. The cache row keeps the extracted
                # path so a later ruling can re-admit it without a rescan,
                # and MPRIS stops handing the browser logo to the lock
                # screen and the bar.
                t.art = ""
        self._borrow_album_covers()

    # ── TRK-3961 · a blank row whose own album is sitting right there ──
    #
    # ⚠ THIS DOES NOT INVENT A COVER AND MUST NEVER BE MADE TO. It fetches
    # nothing, guesses nothing and looks at no other album: it takes the
    # cover THIS record already has, off a track of the same record in his
    # own library, for a track whose own copy was never embedded.
    #
    # Why it is needed: the tape embeds whatever the player exposed at the
    # moment of capture, and a browser does not always expose a cover. 305
    # of his 315 kept FLACs carry an embedded picture; 144 of those pictures
    # are a source icon and are refused above; that leaves 154 rows drawing
    # the blank plate. MEASURED: 10 of those 154 belong to a record another
    # kept track already carries a real cover for.
    #
    # ⚠ AND THE GUARD IS "EXACTLY ONE". If an album's surviving tracks carry
    # TWO different covers, this record has no single answer and borrowing
    # would be a coin-toss dressed as a fact -- a wrong cover is worse than
    # none, which is the ruling the whole icon test exists to serve. Unknown
    # and empty albums are skipped for the same reason: `Unknown album` is a
    # literal bucket holding unrelated singles, not a record.
    def _borrow_album_covers(self):
        have: dict[str, set] = {}
        for t in self.tracks:
            if t.art:
                have.setdefault(self._album_identity(t), set()).add(t.art)
        blank = sort_key("Unknown album")
        for t in self.tracks:
            if t.art:
                continue
            ident = self._album_identity(t)
            if not ident or ident == blank:
                continue
            found = have.get(ident)
            if found and len(found) == 1:
                t.art = next(iter(found))
                # Recorded so nothing downstream can mistake a borrowed
                # cover for one that came out of this file.
                t.art_borrowed = True

    def _extract_art(self, tags) -> str:
        """Pull the embedded cover out to a cache file and return its path.

        Art is written once and addressed by the hash of its own bytes, so
        an album's twelve tracks share one file instead of twelve copies.
        """
        try:
            ok, sample = tags.get_sample(Gst.TAG_IMAGE)
            if not ok:
                ok, sample = tags.get_sample(Gst.TAG_PREVIEW_IMAGE)
            if not ok or sample is None:
                return ""
            buf = sample.get_buffer()
            data = buf.extract_dup(0, buf.get_size())
            if not data:
                return ""
            digest = hashlib.sha1(data).hexdigest()[:20]
            ART_DIR.mkdir(parents=True, exist_ok=True)
            dest = ART_DIR / f"{digest}.img"
            if not dest.exists():
                dest.write_bytes(bytes(data))
            return str(dest)
        except Exception:
            return ""

    # ── duplicates ────────────────────────────────────────────────────
    def _file_fingerprint(self, path: str, size: int) -> str:
        """A cheap content fingerprint: size plus the head and tail of the
        file. Two files that agree on all three are the same file for every
        practical purpose, and it costs 128 KB of reads instead of hashing
        gigabytes of audio."""
        try:
            h = hashlib.sha1()
            h.update(str(size).encode())
            with open(path, "rb") as fh:
                h.update(fh.read(65536))
                if size > 131072:
                    fh.seek(-65536, os.SEEK_END)
                    h.update(fh.read(65536))
            return h.hexdigest()
        except OSError:
            return ""

    def _find_duplicates(self):
        """Group tracks that are the same recording, and mark all but the
        best copy of each group. NOTHING is deleted here."""
        groups: dict[str, list[Track]] = {}
        for t in self.tracks:
            groups.setdefault(t.recording_key(), []).append(t)

        # Only candidates get fingerprinted, so the expensive check runs on
        # the handful of files that already look alike rather than on all
        # of them.
        self.dupe_groups = []
        for key, members in groups.items():
            if len(members) < 2:
                continue
            for t in members:
                t.fp = self._file_fingerprint(t.path, t.size)  # type: ignore[attr-defined]
            members.sort(key=self._copy_rank)
            keeper = members[0]
            keeper.dupes = [m.path for m in members[1:]]
            self.dupe_groups.append(members)

    # Formats that threw nothing away. A lossless copy beats a lossy one
    # whatever the bitrate says, and this is checked FIRST because bitrate
    # is not always readable — a FLAC that reports 0 must still win against
    # a 320 kbps MP3 of the same song.
    LOSSLESS = {".flac", ".wav", ".alac", ".ape", ".wv", ".aiff", ".aif"}

    @classmethod
    def _copy_rank(cls, t: Track):
        """Which copy to keep: lossless first, then the highest bitrate,
        then the biggest file, then the shortest path — a file at the top of
        the library beats the same file three folders deep in
        `Downloads/new folder (2)`."""
        lossy = 0 if Path(t.path).suffix.lower() in cls.LOSSLESS else 1
        return (lossy, -t.bitrate, -t.size, len(t.path), t.path)

    def enrich_async(self, tracks: list[Track], on_update=None):
        """Read tags for tracks that were built from a path alone.

        Files handed in on the command line (or over MPRIS OpenUri) are
        turned into Tracks immediately so playback starts now, which means
        they start life carrying a filename where their title should be —
        `noise` instead of `Broadband Test`, and "Unknown artist". That
        string is not just in this window: it is what the whole desktop
        shows, because it goes straight out over MPRIS to the bar and the
        lock screen. So the tags are read behind the playback rather than
        in front of it, and the row is corrected in place when they land.
        """
        todo = [t for t in tracks if not t.artist and not t.album]
        if not todo:
            return

        def work():
            disc = GstPbutils.Discoverer.new(8 * Gst.SECOND)
            for t in todo:
                try:
                    st = os.stat(t.path)
                except OSError:
                    continue
                meta = self._read_tags(disc, t.path, st)
                if not meta.get("title") and not meta.get("artist"):
                    continue
                GLib.idle_add(self._apply_meta, t, meta, on_update)

        threading.Thread(target=work, daemon=True).start()

    @staticmethod
    def _apply_meta(track: Track, meta: dict, on_update):
        if meta.get("title"):
            track.title = meta["title"]
            track.k_title = sort_key(track.title)
        track.artist = meta.get("artist") or track.artist
        track.album = meta.get("album") or track.album
        track.genre = meta.get("genre") or track.genre
        track.art = meta.get("art") or track.art
        track.duration = float(meta.get("duration") or track.duration)
        track.bitrate = int(meta.get("bitrate") or track.bitrate)
        track.mtime = int(meta.get("mtime") or track.mtime)
        track.k_artist = sort_key(track.artist)
        track.k_album = sort_key(track.album)
        if on_update:
            on_update(track)
        return False

    def visible(self) -> list[Track]:
        """The library as the user sees it: one row per recording when
        duplicate collapsing is on."""
        if not self.settings["collapse_dupes"]:
            return self.tracks
        hidden: set[str] = set()
        for group in self.dupe_groups:
            hidden.update(group[0].dupes)
        return [t for t in self.tracks if t.path not in hidden]

    def albums(self) -> list[tuple[str, str, list[Track]]]:
        """Unique albums in the visible library, tracks in disc order."""
        groups: dict[tuple, list[Track]] = {}
        for t in self.visible():
            key = (t.k_album or "\uffff", t.k_artist)
            groups.setdefault(key, []).append(t)
        out: list[tuple[str, str, list[Track]]] = []
        for members in groups.values():
            members.sort(key=lambda t: (t.track_no or 9999, t.k_title))
            out.append((members[0].album or "Unknown album",
                        members[0].artist, members))
        out.sort(key=lambda a: (sort_key(a[0]), sort_key(a[1])))
        return out

    def recently_added(self, n: int = 12) -> list[Track]:
        return sorted(self.visible(), key=lambda t: t.mtime, reverse=True)[:n]


# ═══════════════════════════════════════════════════════════════════════
#  mixes — the user's own playlists
# ═══════════════════════════════════════════════════════════════════════

class Mixes:
    """Mixes on disk as extended M3U8.

    A format anything else can open, so a mix you build here is still yours
    if you stop using this player.
    """

    def __init__(self):
        MIX_DIR.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def _safe(name: str) -> str:
        s = re.sub(r"[^\w \-().]+", "_", name).strip() or "mix"
        return s[:80]

    def names(self) -> list[str]:
        out = []
        for p in sorted(MIX_DIR.glob("*.m3u8"), key=lambda q: sort_key(q.stem)):
            out.append(p.stem)
        return out

    def path_for(self, name: str) -> Path:
        return MIX_DIR / f"{self._safe(name)}.m3u8"

    def load(self, name: str) -> list[str]:
        path = self.path_for(name)
        out: list[str] = []
        try:
            for line in path.read_text(encoding="utf-8").splitlines():
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                out.append(line if os.path.isabs(line)
                           else str((path.parent / line).resolve()))
        except OSError:
            pass
        return out

    def save(self, name: str, tracks: list[Track]) -> None:
        path = self.path_for(name)
        lines = ["#EXTM3U", f"#PLAYLIST:{name}"]
        for t in tracks:
            lines.append(f"#EXTINF:{int(t.duration)},{t.label()}")
            lines.append(t.path)
        try:
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        except OSError:
            pass

    def delete(self, name: str) -> None:
        try:
            self.path_for(name).unlink()
        except OSError:
            pass

    def rename(self, old: str, new: str) -> None:
        try:
            self.path_for(old).rename(self.path_for(new))
        except OSError:
            pass


# ═══════════════════════════════════════════════════════════════════════
#  the engine
# ═══════════════════════════════════════════════════════════════════════

class Engine(GObject.Object):
    """playbin3 with our own audio filter chain hung off it.

        … decodebin ─▶ audioconvert ─▶ equalizer-10bands ─▶ spectrum ─▶ sink

    The EQ and the analyser are IN the playback path, which is the whole
    reason for using GStreamer rather than driving mpv from outside: the
    bars you see are the samples you hear, and a band you drag moves the
    sound now rather than at the next track.
    """

    __gsignals__ = {
        "state":     (GObject.SignalFlags.RUN_FIRST, None, (str,)),
        "track":     (GObject.SignalFlags.RUN_FIRST, None, (object,)),
        "spectrum":  (GObject.SignalFlags.RUN_FIRST, None, (object,)),
        "eos":       (GObject.SignalFlags.RUN_FIRST, None, ()),
        "error":     (GObject.SignalFlags.RUN_FIRST, None, (str,)),
    }

    def __init__(self, settings: Settings):
        super().__init__()
        self.settings = settings
        self.queue: list[Track] = []
        self.index = -1
        self.current: Track | None = None
        self.playing = False
        self._order: list[int] = []       # shuffle order, indices into queue
        self._order_pos = -1
        self._pending_next: Track | None = None

        self.player = Gst.ElementFactory.make("playbin3", "nyxus-media")
        if self.player is None:
            self.player = Gst.ElementFactory.make("playbin", "nyxus-media")
        self.eq_error = ""
        self._filter_bin = None
        self._eq_bands = self._clamp_bands(settings["eq_bands"])
        self._eq_enabled = bool(settings["eq_enabled"])
        self.eq = Gst.ElementFactory.make("equalizer-10bands", "nyx-eq")
        self.spectrum = Gst.ElementFactory.make("spectrum", "nyx-spectrum")
        self._force_audio_filters()
        self._build_filter()

        self.player.set_property("volume", float(settings["volume"]))
        bus = self.player.get_bus()
        bus.add_signal_watch()
        bus.connect("message", self._on_message)
        # Gapless: playbin asks for the next URI while the current one is
        # still feeding the sink, so the join has no silence in it.
        self.player.connect("about-to-finish", self._on_about_to_finish)

        self.apply_eq(self._eq_bands, self._eq_enabled)

    @staticmethod
    def _eq_log(msg: str) -> None:
        sys.stderr.write(f"nyxus-media: {msg}\n")
        sys.stderr.flush()

    @staticmethod
    def _clamp_bands(bands) -> list[float]:
        vals = [0.0] * 10
        for i in range(min(10, len(bands or []))):
            try:
                vals[i] = max(-24.0, min(12.0, float(bands[i])))
            except (TypeError, ValueError):
                vals[i] = 0.0
        return vals

    @staticmethod
    def _ghost_pad(name: str, target) -> Gst.Pad | None:
        if target is None:
            return None
        pad = Gst.GhostPad.new(name, target)
        if pad is None:
            return None
        pad.set_active(True)
        return pad

    def _force_audio_filters(self):
        """playsink applies audio-filter 'if possible' unless FORCE_FILTERS
        is set. PipeWire/pulsesink advertise compressed caps, and without
        the flag the equaliser is skipped with no error."""
        if self.player is None:
            return
        try:
            flags = self.player.get_property("flags")
            force = getattr(type(flags), "FORCE_FILTERS", None)
            if force is not None:
                self.player.set_property("flags", flags | force)
        except Exception as exc:
            self._eq_log(f"could not set FORCE_FILTERS ({exc})")

    def _build_filter(self):
        """Wrap the EQ (and the analyser, if it links) in a bin and hand it
        to playbin's `audio-filter`. audioconvert on both sides is required
        — the EQ only accepts S16/F32/F64, and a caps mismatch here used to
        drop the whole filter with no UI. Spectrum is optional: a missing
        analyser must not take the equaliser down with it."""
        self.eq_error = ""
        self._filter_bin = None
        if self.player is None:
            self.eq_error = (
                "GStreamer playbin is not available, so the equaliser "
                "cannot change the sound."
            )
            self._eq_log(self.eq_error)
            return
        if self.eq is None:
            self.eq_error = (
                "equalizer-10bands is not installed, so the equaliser "
                "cannot change the sound."
            )
            self._eq_log(self.eq_error)
            return

        pre = Gst.ElementFactory.make("audioconvert", "nyx-conv-in")
        post = Gst.ElementFactory.make("audioconvert", "nyx-conv-out")
        if pre is None or post is None:
            self.eq_error = (
                "audioconvert is missing, so the equaliser could not be "
                "linked into the audio path."
            )
            self._eq_log(self.eq_error)
            return

        if self.spectrum is not None:
            try:
                self.spectrum.set_property("bands", SPECTRUM_BANDS)
                self.spectrum.set_property("threshold", SPECTRUM_THRESHOLD)
                self.spectrum.set_property("interval", SPECTRUM_INTERVAL_NS)
                self.spectrum.set_property("post-messages", True)
                self.spectrum.set_property("message-magnitude", True)
                self.spectrum.set_property("message-phase", False)
            except Exception as exc:
                self._eq_log(
                    f"spectrum setup failed ({exc}); "
                    "equaliser continues without analyser"
                )
                self.spectrum = None

        chain = Gst.Bin.new("nyx-audio-filter")
        chain.add(pre)
        chain.add(self.eq)
        chain.add(post)
        if not pre.link(self.eq):
            self.eq_error = (
                "The equaliser could not be linked after audioconvert."
            )
            self._eq_log(self.eq_error)
            return

        linked_out = False
        if self.spectrum is not None:
            chain.add(self.spectrum)
            if self.eq.link(self.spectrum) and self.spectrum.link(post):
                linked_out = True
            else:
                chain.remove(self.spectrum)
                self._eq_log(
                    "spectrum failed to link; equaliser continues without "
                    "analyser"
                )
                self.spectrum = None
        if not linked_out and not self.eq.link(post):
            self.eq_error = (
                "The equaliser could not be linked into the audio path."
            )
            self._eq_log(self.eq_error)
            return

        sink_gp = self._ghost_pad("sink", pre.get_static_pad("sink"))
        src_gp = self._ghost_pad("src", post.get_static_pad("src"))
        if (sink_gp is None or src_gp is None
                or not chain.add_pad(sink_gp) or not chain.add_pad(src_gp)):
            self.eq_error = (
                "The equaliser bin failed to expose pads, so it was not "
                "attached."
            )
            self._eq_log(self.eq_error)
            return

        try:
            self.player.set_property("audio-filter", chain)
        except Exception as exc:
            self.eq_error = f"playbin rejected the equaliser ({exc})."
            self._eq_log(self.eq_error)
            return
        attached = self.player.get_property("audio-filter")
        if attached is None:
            self.eq_error = (
                "playbin dropped the equaliser (audio-filter is empty)."
            )
            self._eq_log(self.eq_error)
            return
        self._filter_bin = chain

    # ── EQ ────────────────────────────────────────────────────────────
    def apply_eq(self, bands: list[float], enabled: bool):
        self._eq_enabled = bool(enabled)
        self._eq_bands = self._clamp_bands(bands)
        if self.eq is None:
            if not self.eq_error:
                self.eq_error = (
                    "equalizer-10bands is not installed, so the equaliser "
                    "cannot change the sound."
                )
                self._eq_log(self.eq_error)
            return
        failed: list[str] = []
        for i in range(10):
            gain = self._eq_bands[i] if self._eq_enabled else 0.0
            try:
                self.eq.set_property(f"band{i}", gain)
            except Exception as exc:
                failed.append(f"band{i}: {exc}")
        if failed:
            self.eq_error = (
                "The equaliser is present but its bands could not be set: "
                + "; ".join(failed)
            )
            self._eq_log(self.eq_error)

    # ── transport ─────────────────────────────────────────────────────
    def set_queue(self, tracks: list[Track], start: int = 0):
        self.queue = list(tracks)
        self._reshuffle(start)
        self.index = start if 0 <= start < len(self.queue) else -1
        if self.index >= 0:
            self._load(self.queue[self.index], play=True)

    def _reshuffle(self, keep: int = -1):
        import random
        self._order = list(range(len(self.queue)))
        if self.settings["shuffle"]:
            random.shuffle(self._order)
            if 0 <= keep < len(self.queue) and keep in self._order:
                self._order.remove(keep)
                self._order.insert(0, keep)
        self._order_pos = self._order.index(keep) if keep in self._order else -1

    def _load(self, track: Track, play: bool):
        # Cancel any gapless prefetch first. Pressing Next in the last
        # seconds of a track meant `about-to-finish` had already queued the
        # following URI, so the explicit load emitted "track" and then
        # STREAM_START emitted it AGAIN for the same song — a double MPRIS
        # metadata update, and the shuffle cursor stepped twice for one
        # skip. Caught by the queue test: the emitted list read
        # ['Cold Start', 'Zero Hour', 'Zero Hour', 'Cold Start'].
        self._pending_next = None
        if self.settings["shuffle"] and 0 <= self.index < len(self.queue):
            if self.index in self._order:
                self._order_pos = self._order.index(self.index)
        self.current = track
        self.player.set_state(Gst.State.READY)
        self.player.set_property("uri", track.uri())
        self.player.set_state(Gst.State.PLAYING if play else Gst.State.PAUSED)
        self.playing = play
        # Re-stamp the curve after READY tore the audio chain down and
        # rebuilt it — otherwise a live band drag is lost on skip.
        self.apply_eq(self._eq_bands, self._eq_enabled)
        self.settings["last_track"] = track.path
        self.emit("track", track)
        self.emit("state", "playing" if play else "paused")

    def play(self):
        if self.current is None and self.queue:
            self.set_queue(self.queue, 0)
            return
        self.player.set_state(Gst.State.PLAYING)
        self.playing = True
        self.emit("state", "playing")

    def pause(self):
        self.player.set_state(Gst.State.PAUSED)
        self.playing = False
        self.emit("state", "paused")

    def toggle(self):
        self.pause() if self.playing else self.play()

    def stop(self):
        self.player.set_state(Gst.State.NULL)
        self.playing = False
        self.current = None
        self.emit("state", "stopped")
        self.emit("track", None)

    def _step(self, delta: int) -> int:
        """Next/previous index, honouring shuffle and repeat. Returns -1 at
        the end of the queue."""
        if not self.queue:
            return -1
        if self.settings["repeat"] == "one" and delta > 0:
            return self.index
        if self.settings["shuffle"]:
            if not self._order:
                self._reshuffle(self.index)
            pos = self._order_pos + delta
            if pos < 0 or pos >= len(self._order):
                if self.settings["repeat"] != "all":
                    return -1
                self._reshuffle()
                pos = 0 if delta > 0 else len(self._order) - 1
            self._order_pos = pos
            return self._order[pos]
        nxt = self.index + delta
        if nxt < 0 or nxt >= len(self.queue):
            if self.settings["repeat"] != "all":
                return -1
            nxt %= len(self.queue)
        return nxt

    def next(self):
        nxt = self._step(1)
        if nxt < 0:
            self.stop()
            return
        self.index = nxt
        self._load(self.queue[nxt], play=True)

    def previous(self):
        # The convention every player shares: "previous" within the first
        # few seconds means the previous track; after that it means the
        # start of this one.
        if self.position() > 4.0:
            self.seek(0)
            return
        prv = self._step(-1)
        if prv < 0:
            self.seek(0)
            return
        self.index = prv
        self._load(self.queue[prv], play=True)

    def _on_about_to_finish(self, _player):
        nxt = self._step(1)
        if nxt < 0 or nxt >= len(self.queue):
            return
        self._pending_next = self.queue[nxt]
        self.player.set_property("uri", self._pending_next.uri())

    # ── position ──────────────────────────────────────────────────────
    def position(self) -> float:
        ok, pos = self.player.query_position(Gst.Format.TIME)
        return (pos / Gst.SECOND) if ok and pos >= 0 else 0.0

    def duration(self) -> float:
        ok, dur = self.player.query_duration(Gst.Format.TIME)
        if ok and dur > 0:
            return dur / Gst.SECOND
        return self.current.duration if self.current else 0.0

    def seek(self, seconds: float):
        self.player.seek_simple(
            Gst.Format.TIME,
            Gst.SeekFlags.FLUSH | Gst.SeekFlags.KEY_UNIT,
            max(0, int(seconds * Gst.SECOND)))

    def volume(self) -> float:
        return float(self.player.get_property("volume"))

    def set_volume(self, v: float):
        v = max(0.0, min(1.0, v))
        self.player.set_property("volume", v)
        self.settings["volume"] = v

    def toggle_mute(self):
        cur = self.volume()
        if cur > 0.001:
            self.settings["volume_before_mute"] = cur
            self.set_volume(0.0)
        else:
            self.set_volume(float(self.settings["volume_before_mute"] or 0.85))

    def play_next(self, track: Track):
        """Insert after the current track so it plays next."""
        if track is None:
            return
        if not self.queue:
            self.set_queue([track], 0)
            return
        at = (self.index + 1) if self.index >= 0 else len(self.queue)
        self.queue.insert(at, track)
        if self._order:
            self._order = [i + 1 if i >= at else i for i in self._order]
            pos = self._order_pos + 1 if self._order_pos >= 0 else 0
            self._order.insert(max(0, min(pos, len(self._order))), at)
        if self.index >= at:
            self.index += 1

    def enqueue(self, tracks: list[Track]):
        """Append to Up Next. Does not start playback if the queue was empty
        and nothing is playing — Home / Songs still use set_queue for Play."""
        if not tracks:
            return
        if not self.queue:
            self.queue = list(tracks)
            self.index = -1
            self._reshuffle(-1)
            return
        for t in tracks:
            self.queue.append(t)
            if self._order is not None:
                self._order.append(len(self.queue) - 1)

    def jump_to(self, index: int):
        if 0 <= index < len(self.queue):
            self.index = index
            self._load(self.queue[index], play=True)

    # ── bus ───────────────────────────────────────────────────────────
    def _on_message(self, _bus, msg):
        t = msg.type
        if t == Gst.MessageType.ELEMENT:
            st = msg.get_structure()
            if st and st.get_name() == "spectrum":
                mags = self._magnitudes(st)
                if mags:
                    self.emit("spectrum", mags)
        elif t == Gst.MessageType.EOS:
            # With gapless the stream ends only when there was no next URI.
            self.emit("eos")
            self.stop()
        elif t == Gst.MessageType.ERROR:
            err, _dbg = msg.parse_error()
            self.emit("error", err.message if err else "playback failed")
            self.next()
        elif t == Gst.MessageType.STREAM_START:
            # Gapless handover: playbin has moved to the URI we queued in
            # about-to-finish, so the UI's idea of "current" catches up here
            # rather than guessing from a timer.
            if self._pending_next is not None:
                trk = self._pending_next
                self._pending_next = None
                if trk in self.queue:
                    self.index = self.queue.index(trk)
                    if self.settings["shuffle"] and self.index in self._order:
                        self._order_pos = self._order.index(self.index)
                self.current = trk
                self.settings["last_track"] = trk.path
                self.emit("track", trk)
            self.apply_eq(self._eq_bands, self._eq_enabled)

    @staticmethod
    def _magnitudes(st) -> list[float]:
        """Read the spectrum element's band magnitudes.

        `Gst.Structure.get_value("magnitude")` raises from Python — the
        value is a GstValueList and PyGObject has no mapping for it. The
        working path is `get_list()`, which hands back a GObject.ValueArray.
        `get_nth` carries a deprecation warning, so the string form of the
        structure is kept as a fallback: it is slower, but a deprecation
        that becomes a removal would otherwise take the visualiser out
        silently, and a dead visualiser looks like broken audio.
        """
        try:
            ok, arr = st.get_list("magnitude")
            if ok and arr is not None:
                return [arr.get_nth(i) for i in range(arr.n_values)]
        except Exception:
            pass
        try:
            text = st.to_string()
            body = text.split("magnitude=(float)", 1)[1]
            body = body[body.index("{") + 1:body.index("}")]
            return [float(x) for x in body.split(",")]
        except Exception:
            return []


# ═══════════════════════════════════════════════════════════════════════
#  MPRIS — why the bar knows what is playing
# ═══════════════════════════════════════════════════════════════════════

MPRIS_XML = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek"><arg direction="in" type="x" name="Offset"/></method>
    <method name="SetPosition">
      <arg direction="in" type="o" name="TrackId"/>
      <arg direction="in" type="x" name="Position"/>
    </method>
    <method name="OpenUri"><arg direction="in" type="s" name="Uri"/></method>
    <signal name="Seeked"><arg type="x" name="Position"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>
"""

_LOOP_TO_REPEAT = {"None": "off", "Playlist": "all", "Track": "one"}
_REPEAT_TO_LOOP = {v: k for k, v in _LOOP_TO_REPEAT.items()}


class Mpris:
    """org.mpris.MediaPlayer2.nyxus, spoken with Gio.

    Hand-rolled against GDBus rather than pulled from a library because the
    profile ships neither python-dbus nor pydbus, and adding a package to
    the ISO to publish six methods would be the wrong trade. Gio is already
    there — python-gobject is a hard dependency of every app in this build.
    """

    def __init__(self, engine: Engine, window):
        self.engine = engine
        self.window = window
        self.conn = None
        self.reg_ids: list[int] = []
        self._track_serial = 0
        self._last_status = ""

        try:
            node = Gio.DBusNodeInfo.new_for_xml(MPRIS_XML)
        except Exception:
            return
        self.ifaces = {i.name: i for i in node.interfaces}
        self.owner_id = Gio.bus_own_name(
            Gio.BusType.SESSION, MPRIS_NAME,
            Gio.BusNameOwnerFlags.NONE,
            self._on_bus_acquired, None, None)

        engine.connect("state", lambda *_: self.changed_status())
        engine.connect("track", lambda *_: self.changed_track())

    # ── registration ──────────────────────────────────────────────────
    def _on_bus_acquired(self, conn, _name):
        self.conn = conn
        for name, info in self.ifaces.items():
            try:
                rid = conn.register_object(
                    MPRIS_PATH, info,
                    self._on_call, self._on_get, self._on_set)
                self.reg_ids.append(rid)
            except Exception:
                pass

    def shutdown(self):
        try:
            for rid in self.reg_ids:
                self.conn.unregister_object(rid)
            Gio.bus_unown_name(self.owner_id)
        except Exception:
            pass

    # ── methods ───────────────────────────────────────────────────────
    def _on_call(self, _conn, _sender, _path, iface, method, params, inv):
        e = self.engine
        try:
            if iface == "org.mpris.MediaPlayer2":
                if method == "Raise":
                    self.window.present()
                elif method == "Quit":
                    self.window.close()
            else:
                if method == "Next":
                    e.next()
                elif method == "Previous":
                    e.previous()
                elif method == "Play":
                    e.play()
                elif method == "Pause":
                    e.pause()
                elif method == "PlayPause":
                    e.toggle()
                elif method == "Stop":
                    e.stop()
                elif method == "Seek":
                    e.seek(max(0.0, e.position() + params.unpack()[0] / 1e6))
                    self.emit_seeked()
                elif method == "SetPosition":
                    e.seek(params.unpack()[1] / 1e6)
                    self.emit_seeked()
                elif method == "OpenUri":
                    uri = params.unpack()[0]
                    if uri.startswith("file://"):
                        self.window.play_paths([GLib.filename_from_uri(uri)[0]])
            inv.return_value(None)
        except Exception as exc:
            inv.return_error_literal(Gio.dbus_error_quark(),
                                     Gio.DBusError.FAILED, str(exc))

    # ── properties ────────────────────────────────────────────────────
    def _metadata(self) -> GLib.Variant:
        t = self.engine.current
        if t is None:
            return GLib.Variant("a{sv}", {})
        meta = {
            "mpris:trackid": GLib.Variant(
                "o", f"/io/nyxus/media/track/{self._track_serial}"),
            "mpris:length": GLib.Variant("x", int(self.engine.duration() * 1e6)),
            "xesam:title": GLib.Variant("s", t.title),
            "xesam:artist": GLib.Variant("as", [t.artist] if t.artist else []),
            "xesam:album": GLib.Variant("s", t.album),
            "xesam:url": GLib.Variant("s", t.uri()),
        }
        if t.genre:
            meta["xesam:genre"] = GLib.Variant("as", [t.genre])
        if t.track_no:
            meta["xesam:trackNumber"] = GLib.Variant("i", t.track_no)
        if t.art and os.path.exists(t.art):
            meta["mpris:artUrl"] = GLib.Variant("s", Gst.filename_to_uri(t.art))
        return GLib.Variant("a{sv}", meta)

    def _status(self) -> str:
        if self.engine.current is None:
            return "Stopped"
        return "Playing" if self.engine.playing else "Paused"

    def _on_get(self, _conn, _sender, _path, iface, prop):
        e = self.engine
        if iface == "org.mpris.MediaPlayer2":
            return {
                "CanQuit": GLib.Variant("b", True),
                "CanRaise": GLib.Variant("b", True),
                "HasTrackList": GLib.Variant("b", False),
                "Identity": GLib.Variant("s", "NYXUS Media"),
                "DesktopEntry": GLib.Variant("s", "nyxus-media"),
                "SupportedUriSchemes": GLib.Variant("as", ["file"]),
                "SupportedMimeTypes": GLib.Variant(
                    "as", ["audio/mpeg", "audio/flac", "audio/ogg",
                           "audio/x-vorbis+ogg", "audio/mp4", "audio/x-wav",
                           "audio/opus", "audio/aac"]),
            }.get(prop)
        return {
            "PlaybackStatus": GLib.Variant("s", self._status()),
            "LoopStatus": GLib.Variant(
                "s", _REPEAT_TO_LOOP.get(e.settings["repeat"], "None")),
            "Rate": GLib.Variant("d", 1.0),
            "Shuffle": GLib.Variant("b", bool(e.settings["shuffle"])),
            "Metadata": self._metadata(),
            "Volume": GLib.Variant("d", e.volume()),
            "Position": GLib.Variant("x", int(e.position() * 1e6)),
            "MinimumRate": GLib.Variant("d", 1.0),
            "MaximumRate": GLib.Variant("d", 1.0),
            "CanGoNext": GLib.Variant("b", True),
            "CanGoPrevious": GLib.Variant("b", True),
            "CanPlay": GLib.Variant("b", True),
            "CanPause": GLib.Variant("b", True),
            "CanSeek": GLib.Variant("b", True),
            "CanControl": GLib.Variant("b", True),
        }.get(prop)

    def _on_set(self, _conn, _sender, _path, _iface, prop, value):
        e = self.engine
        if prop == "Volume":
            e.set_volume(value.get_double())
            self.window.sync_volume()
        elif prop == "Shuffle":
            self.window.set_shuffle(value.get_boolean())
        elif prop == "LoopStatus":
            self.window.set_repeat(
                _LOOP_TO_REPEAT.get(value.get_string(), "off"))
        return True

    # ── change notification ───────────────────────────────────────────
    def _emit_props(self, props: dict):
        if self.conn is None:
            return
        try:
            self.conn.emit_signal(
                None, MPRIS_PATH, "org.freedesktop.DBus.Properties",
                "PropertiesChanged",
                GLib.Variant("(sa{sv}as)",
                             ("org.mpris.MediaPlayer2.Player", props, [])))
        except Exception:
            pass

    def changed_status(self):
        status = self._status()
        if status == self._last_status:
            return
        self._last_status = status
        self._emit_props({"PlaybackStatus": GLib.Variant("s", status)})

    def changed_track(self):
        self._track_serial += 1
        self._emit_props({
            "Metadata": self._metadata(),
            "PlaybackStatus": GLib.Variant("s", self._status()),
        })

    def changed_options(self):
        self._emit_props({
            "Shuffle": GLib.Variant("b", bool(self.engine.settings["shuffle"])),
            "LoopStatus": GLib.Variant(
                "s", _REPEAT_TO_LOOP.get(self.engine.settings["repeat"], "None")),
            "Volume": GLib.Variant("d", self.engine.volume()),
        })

    def emit_seeked(self):
        if self.conn is None:
            return
        try:
            self.conn.emit_signal(
                None, MPRIS_PATH, "org.mpris.MediaPlayer2.Player", "Seeked",
                GLib.Variant("(x)", (int(self.engine.position() * 1e6),)))
        except Exception:
            pass


# ═══════════════════════════════════════════════════════════════════════
#  the system mixer — pactl, the same helper SoundPage already uses
# ═══════════════════════════════════════════════════════════════════════

class SystemMixer:
    """Output devices and per-application streams.

    `pactl` is the build's convention for this (nyxus_settings.py's
    SoundPage shells to it in a dozen places), and under pipewire-pulse it
    is talking to the same graph `wpctl` would. `wpctl` is the fallback for
    the master controls so the page is not empty on a system that shipped
    without libpulse's client tools.
    """

    def __init__(self):
        self.backend = "pactl" if have("pactl") else (
            "wpctl" if have("wpctl") else "")

    # ── sinks ─────────────────────────────────────────────────────────
    def sinks(self) -> list[dict]:
        if self.backend != "pactl":
            return []
        rc, out = run(["pactl", "list", "sinks"])
        if rc != 0:
            return []
        _, default = run(["pactl", "get-default-sink"], timeout=2)
        default = default.strip()
        sinks, cur = [], None
        for line in out.splitlines():
            s = line.strip()
            if s.startswith("Sink #"):
                cur = {"index": s.split("#", 1)[1], "name": "",
                       "desc": "", "volume": 0, "mute": False}
                sinks.append(cur)
            elif cur is None:
                continue
            elif s.startswith("Name:"):
                cur["name"] = s.split(":", 1)[1].strip()
            elif s.startswith("Description:"):
                cur["desc"] = s.split(":", 1)[1].strip()
            elif s.startswith("Mute:"):
                cur["mute"] = s.split(":", 1)[1].strip() == "yes"
            elif s.startswith("Volume:") and not cur["volume"]:
                cur["volume"] = self._first_percent(s)
        for s in sinks:
            s["default"] = (s["name"] == default)
        return sinks

    def set_default_sink(self, name: str):
        run(["pactl", "set-default-sink", name])

    def set_sink_volume(self, index: str, percent: int):
        if self.backend == "pactl":
            run(["pactl", "set-sink-volume", index, f"{int(percent)}%"])
        elif self.backend == "wpctl":
            run(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@",
                 f"{percent / 100:.2f}"])

    def set_sink_mute(self, index: str, mute: bool):
        if self.backend == "pactl":
            run(["pactl", "set-sink-mute", index, "1" if mute else "0"])
        elif self.backend == "wpctl":
            run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@",
                 "1" if mute else "0"])

    # ── per-application streams ───────────────────────────────────────
    def streams(self) -> list[dict]:
        if self.backend != "pactl":
            return []
        rc, out = run(["pactl", "list", "sink-inputs"])
        if rc != 0:
            return []
        streams, cur = [], None
        for line in out.splitlines():
            s = line.strip()
            if s.startswith("Sink Input #"):
                cur = {"index": s.split("#", 1)[1], "app": "",
                       "media": "", "volume": 0, "mute": False}
                streams.append(cur)
            elif cur is None:
                continue
            elif s.startswith("Mute:"):
                cur["mute"] = s.split(":", 1)[1].strip() == "yes"
            elif s.startswith("Volume:") and not cur["volume"]:
                cur["volume"] = self._first_percent(s)
            elif "application.name = " in s:
                cur["app"] = s.split("= ", 1)[1].strip().strip('"')
            elif "media.name = " in s and not cur["media"]:
                cur["media"] = s.split("= ", 1)[1].strip().strip('"')
        return streams

    def set_stream_volume(self, index: str, percent: int):
        run(["pactl", "set-sink-input-volume", index, f"{int(percent)}%"])

    def set_stream_mute(self, index: str, mute: bool):
        run(["pactl", "set-sink-input-mute", index, "1" if mute else "0"])

    @staticmethod
    def _first_percent(line: str) -> int:
        m = re.search(r"(\d+)%", line)
        return int(m.group(1)) if m else 0


# ═══════════════════════════════════════════════════════════════════════
#  the visualiser
# ═══════════════════════════════════════════════════════════════════════

class Visualiser(Gtk.DrawingArea):
    """The spectrum, painted across the transport in glacier ice.

    Hue follows horizontal position along ICE_SWEEP — left is glacier[0],
    right is glacier[6] — so the analyser reads as ice chrome, not as the
    teal→plum identity sweep.
    """

    def __init__(self):
        super().__init__()
        self.levels = [0.0] * SPECTRUM_BANDS
        self._peaks = [0.0] * SPECTRUM_BANDS
        self._rise = 0.55
        self._decay = 0.10
        self._peak_decay = 0.012
        self.active = False
        self.set_content_height(56)
        self.set_draw_func(self._draw)
        GLib.timeout_add(40, self._tick)

    def feed(self, mags: list[float]):
        n = min(len(mags), SPECTRUM_BANDS)
        span = SPECTRUM_CEIL - SPECTRUM_FLOOR
        for i in range(n):
            # Tilt in dB first (cancels music's own spectral slope), then
            # map the corrected level onto the drawn range. See the constant
            # block above for the measurements behind these numbers.
            db = mags[i] + SPECTRUM_TILT_DB * i
            v = (db - SPECTRUM_FLOOR) / span
            self.levels[i] = max(self.levels[i], max(0.0, min(1.0, v)))

    def _tick(self):
        moved = False
        for i in range(SPECTRUM_BANDS):
            if not self.active:
                target = 0.0
            else:
                target = self.levels[i]
            if self.levels[i] > target:
                self.levels[i] = max(target, self.levels[i] - self._decay)
                moved = True
            self.levels[i] *= (1.0 - self._decay) if self.active else 0.80
            if self.levels[i] > self._peaks[i]:
                self._peaks[i] = self.levels[i]
                moved = True
            else:
                self._peaks[i] = max(0.0, self._peaks[i] - self._peak_decay)
            if self.levels[i] > 0.002 or self._peaks[i] > 0.002:
                moved = True
        if moved or self.active:
            self.queue_draw()
        return True

    def _draw(self, _area, cr, width, height):
        if width <= 0 or height <= 0:
            return
        n = SPECTRUM_BANDS
        gap = 2.0
        bw = max(1.0, (width - gap * (n - 1)) / n)
        stops = [hex_to_rgba_tuple(c) for c in ICE_SWEEP]

        def sweep_at(f: float):
            """Ice ramp across the analyser, glacier[0] → glacier[6]."""
            f = max(0.0, min(1.0, f))
            x = f * (len(stops) - 1)
            i = int(x)
            if i >= len(stops) - 1:
                # [:3] because hex_to_rgba_tuple hands back RGBA and every
                # caller here unpacks three. Without the slice the last band
                # — and only the last band, at f == 1.0 — raised
                # "too many values to unpack" out of the draw handler, 25
                # times a second, silently: GTK swallows the traceback to
                # stderr and just leaves that bar unpainted.
                return stops[-1][:3]
            t = x - i
            a, b = stops[i], stops[i + 1]
            return (a[0] + (b[0] - a[0]) * t,
                    a[1] + (b[1] - a[1]) * t,
                    a[2] + (b[2] - a[2]) * t)

        for i in range(n):
            lvl = self.levels[i]
            if lvl <= 0.002 and self._peaks[i] <= 0.002:
                continue
            x = i * (bw + gap)
            f = i / max(1, n - 1)
            r, g, b = sweep_at(f)
            bar_h = max(1.0, lvl * (height - 4))
            y = height - bar_h

            # A vertical fade so the bar is brightest where it meets its
            # floor — the same construction as the bar's Shelf, and the
            # reason it reads as emitted rather than as a filled rectangle.
            grad = cairo_linear(cr, x, height, x, y)
            grad.add_color_stop_rgba(0.0, r, g, b, 0.95)
            grad.add_color_stop_rgba(0.7, r, g, b, 0.55)
            grad.add_color_stop_rgba(1.0, r, g, b, 0.20)
            cr.set_source(grad)
            rounded_rect(cr, x, y, bw, bar_h, min(bw / 2, 3))
            cr.fill()

            peak = self._peaks[i]
            if peak > 0.02:
                py = height - max(1.0, peak * (height - 4))
                cr.set_source_rgba(r, g, b, 0.55)
                rounded_rect(cr, x, max(0, py - 1.5), bw, 1.5, 0.75)
                cr.fill()


def cairo_linear(cr, x0, y0, x1, y1):
    import cairo
    return cairo.LinearGradient(x0, y0, x1, y1)


def rounded_rect(cr, x, y, w, h, r):
    import math
    r = max(0.0, min(r, w / 2, h / 2))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    r, g, b, _ = hex_to_rgba_tuple(h)
    return (r, g, b, a)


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


# ═══════════════════════════════════════════════════════════════════════
#  app CSS — glacier ice chrome, palette + named glacier rungs
# ═══════════════════════════════════════════════════════════════════════

def _ice_css(angle: str = "90deg") -> str:
    return f"linear-gradient({angle}, " + ", ".join(ICE_SWEEP) + ")"


# ── THE MATERIAL TOKENS THIS SHEET IS WRITTEN IN ─────────────────────────
# Every value is a palette constant or an alpha of one (law 1). The window
# floor is the shared chrome's glass; nothing here paints a ground of its
# own. Chips are PANEL_MID at radius 14, panels the same fill at radius 22,
# seams are glacier[4] at 45 %, and nothing casts a shadow or a glow (law 2).
HAIR = "rgba(255, 255, 255, 0.07)"           # hue-free; glacier boxes photograph teal
HAIR_SOFT = "rgba(255, 255, 255, 0.04)"
HAIR_LIT = "rgba(255, 255, 255, 0.14)"
CHIP = PANEL_MID                             # rgba(3, 7, 9, 0.34)
CHIP_DEEP = rgba_str(VOID, 0.55)             # a chip that must read over art
FONT_STACK_UI = f'"{FONT_UI}", sans-serif'
FONT_STACK_DISPLAY = f'"{FONT_DISPLAY}", "{FONT_UI}", sans-serif'
FONT_STACK_MONO = f'"{FONT_MONO}", monospace'
FONT_STACK_GRAFFITI = f'"{FONT_GRAFFITI}", "{FONT_DISPLAY}", sans-serif'

EXTRA_CSS = f"""
/* ═══ THE SHELF — hip-hop record shelf on the build's own glass ═══════
 * Type: Inter Display 800 for the hero, Inter for everything read, JetBrains
 * Mono uppercase letter-spaced for kickers, Permanent Marker ONLY for section
 * headers. Colour: the GALAXY palette and nothing else. Material: the shared
 * chrome floor, PANEL_MID chips, glacier hairlines, no plates, no glows.
 */

/* ── containers are transparent so the floor (and the art backdrop) show ── */
stack, scrolledwindow, viewport, grid, box, flowbox, flowboxchild, gridview,
listview, gridview > child, overlay {{
    background-color: transparent;
    background-image: none;
}}
.voidveil {{ background-color: transparent; background-image: none; }}

/* ── kickers: uppercase mono, letter-spaced, a point of gold light ── */
.kicker, .hero-kicker, .sectionhead, .panelhead {{
    font-family: {FONT_STACK_MONO};
    font-size: 10.5px;
    font-weight: 700;
    letter-spacing: 0.30em;
    color: {KICKER_GOLD};
}}
.panelhead {{ color: {GREY_TERTIARY}; margin: 0 0 6px 4px; }}
.sectionhead {{ color: {GREY_TERTIARY}; }}
.railgroup {{
    font-family: {FONT_STACK_MONO};
    font-size: 9.5px;
    font-weight: 700;
    letter-spacing: 0.28em;
    color: {GREY_TERTIARY};
    margin: 6px 0 1px 10px;
}}
.wordmark {{
    font-family: {FONT_STACK_DISPLAY};
    font-size: 17px;
    font-weight: 800;
    color: {WHITE_OFF};
    letter-spacing: -0.01em;
}}
.tech {{
    font-family: "{FONT_TECH}", {FONT_STACK_MONO};
    font-weight: 700;
    letter-spacing: 0.04em;
}}
/* the graffiti font: section headers ONLY, ice, ~22 px */
.graffiti, .libhead {{
    font-family: {FONT_STACK_GRAFFITI};
    font-size: 22px;
    font-weight: 400;
    color: {ICE_HOVER};
}}
.libsub {{
    font-family: {FONT_STACK_UI};
    font-size: 14px; font-weight: 600;
    color: {GREY_LIGHT};
}}
.statusline {{ font-family: {FONT_STACK_MONO}; font-size: 10px;
               color: {GREY_TERTIARY}; letter-spacing: 0.10em; }}

/* ── the rail ─────────────────────────────────────────────────────── */
.rail {{
    background-color: {rgba_str(VOID, 0.48)};
    border-right: 1px solid {HAIR};
    min-width: 186px;
    padding: 14px 10px 12px 10px;
}}
.railnav {{
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    border-radius: 10px;
    box-shadow: none;
    padding: 4px 12px;
    min-height: 26px;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_UI};
    font-size: 13px;
    font-weight: 600;
    letter-spacing: 0.02em;
}}
.railnav:hover {{
    background: {CHIP};
    background-image: none;
    border-color: {HAIR};
    color: {ICE_HOVER};
}}
.railnav:checked {{
    background: {CHIP};
    background-image: linear-gradient(to bottom, {rgba_str(ICE_HOVER, 0.10)}, {rgba_str(ICE_HOVER, 0.10)});
    border-color: {HAIR};
    box-shadow: none;
    color: {ICE_HOVER};
}}
.railsearch, .railsearch text {{
    background-color: {CHIP};
    background-image: none;
    color: {WHITE_OFF};
    font-family: {FONT_STACK_UI};
    font-size: 12.5px;
}}
.railsearch {{
    border: 1px solid {HAIR};
    border-radius: 12px;
    padding: 4px 8px;
    min-height: 26px;
    box-shadow: none;
}}
.railsearch:focus-within {{ border-color: {HAIR_LIT}; }}

/* ── chips, panels, tiles ─────────────────────────────────────────── */
.panel {{
    background-color: {CHIP};
    background-image: none;
    border: 1px solid {HAIR};
    border-radius: 22px;
    box-shadow: none;
}}
.glasspane {{
    background-color: {CHIP};
    background-image: none;
    border: 1px solid {HAIR};
    border-radius: {RADIUS_CARD}px;
    padding: 4px;
    box-shadow: none;
}}
.pill, .now-chip {{
    background-color: {CHIP};
    border: 1px solid {HAIR};
    border-radius: 8px;
    padding: 2px 8px;
    font-family: {FONT_STACK_MONO};
    font-size: 9.5px;
    font-weight: 700;
    letter-spacing: 0.12em;
    color: {GREY_TERTIARY};
}}
.now-chip.kept {{ color: {KICKER_GOLD}; border-color: {rgba_str(GOLD_GLOW, 0.45)}; }}

/* the tile: the art IS the tile. A hairline at rest, ice on hover. */
.tile, .libtile, .covercard {{
    background: transparent;
    background-image: none;
    border: none;
    box-shadow: none;
    padding: 0;
    min-height: 0;
    min-width: 0;
    border-radius: 14px;
}}
.tile:hover, .libtile:hover, .covercard:hover {{
    background: transparent;
    background-image: none;
    box-shadow: none;
}}
.sleeve {{
    border-radius: 14px;
    border: 1px solid {HAIR};
}}
.sleeve.thumb {{ border-radius: 6px; }}
.sleeve.hero {{ border-radius: 14px; border-color: {HAIR}; }}
.tile:hover .sleeve, .libtile:hover .sleeve, .covercard:hover .sleeve {{
    border-color: {HAIR_LIT};
}}
.coverart {{
    background-color: {CHIP_DEEP};
    background-image: none;
    border: none;
    box-shadow: none;
    border-radius: 0;
    padding: 0;
}}
.tilename {{
    font-family: {FONT_STACK_UI};
    font-size: 12.5px; font-weight: 700;
    color: {WHITE_OFF};
}}
.tilesub {{
    font-family: {FONT_STACK_UI};
    font-size: 11px; font-weight: 500;
    color: {GREY_TERTIARY};
}}

/* ── the hero: art left, big type right ───────────────────────────── */
.hero {{ padding: 8px 4px 20px 4px; }}
.hero-title, .now-title {{
    font-family: {FONT_STACK_DISPLAY};
    font-size: 32px; font-weight: 800;
    color: {WHITE_OFF};
    letter-spacing: -0.02em;
}}
.hero-artist, .now-artist {{
    font-family: {FONT_STACK_UI};
    font-size: 16px; font-weight: 600;
    color: {GREY_LIGHT};
}}
.hero-album, .now-album {{
    font-family: {FONT_STACK_UI};
    font-size: 13px; font-weight: 500;
    color: {GREY_TERTIARY};
}}
.playing-now {{ color: {WHITE_OFF}; }}
.shop-title {{
    font-family: {FONT_STACK_DISPLAY};
    font-size: 30px; font-weight: 800;
    color: {WHITE_OFF};
    letter-spacing: -0.02em;
}}
.shop-hint {{ font-family: {FONT_STACK_UI}; font-size: 14px; color: {GREY_LIGHT}; }}
.shopshelf {{ padding: 8px 0 18px 0; }}

/* ── buttons: chips, not blobs ────────────────────────────────────── */
/* ⚠ THE SHARED CHROME SAYS `* {{ color: WHITE_OFF }}`, and that rule lands on
 * the LABEL INSIDE every button, so a button's own `color` never reached
 * its text -- the LYRICS kicker read white, the rail rows read white. The
 * labels of this app's buttons inherit from the button, as they should. */
.kickerbtn label, .railnav label, .cta label, .hero-play label, .bar label,
.viewtab label, .seeall label, .lyricbtn label, .page-back label,
button.transport label, .playpause label, .bigplay label, .tile label,
dropdown.bar label {{
    color: inherit;
}}
.cta, .hero-play {{
    background: {CHIP};
    background-image: none;
    border: 1px solid {HAIR};
    border-radius: 12px;
    box-shadow: none;
    color: {WHITE_OFF};
    font-family: {FONT_STACK_UI};
    font-size: 13px; font-weight: 700;
    letter-spacing: 0.02em;
    padding: 8px 20px; min-height: 34px;
}}
.cta:hover, .hero-play:hover {{
    background: {CHIP_DEEP};
    background-image: none;
    border-color: {HAIR_LIT};
    color: {WHITE_OFF};
    box-shadow: none;
}}
button.ghost {{ border-radius: 12px; }}
button.ghost:hover {{ background: {CHIP}; background-image: none; }}
button.transport {{
    background: transparent; background-image: none;
    border: none; border-radius: 10px;
    box-shadow: none;
    padding: 6px 9px; color: {WHITE_OFF}; font-size: 15px;
    min-width: 20px;
}}
button.transport:hover {{ background: {CHIP}; }}
button.transport.on, .transport.plate {{
    background: {CHIP}; background-image: none;
    box-shadow: inset 0 0 0 1px {HAIR};
    color: {ICE_HOVER};
}}
.playpause {{
    background: {CHIP}; background-image: none;
    border: 1px solid {HAIR}; border-radius: 12px;
    box-shadow: none;
    color: {WHITE_OFF}; font-size: 17px;
    min-width: 42px; min-height: 42px; padding: 0;
}}
.playpause:hover {{ border-color: {HAIR_LIT}; color: {WHITE_OFF};
                    background: {CHIP_DEEP}; }}
.bigplay {{
    background: {CHIP}; background-image: none;
    border: 1px solid {HAIR}; border-radius: 14px;
    box-shadow: none;
    color: {WHITE_OFF};
    font-size: 22px;
    min-width: 60px; min-height: 60px; padding: 0;
}}
.bigplay:hover {{ border-color: {HAIR_LIT}; color: {WHITE_OFF};
                  background: {CHIP_DEEP}; }}
.viewtab {{
    background: transparent; background-image: none;
    border: 1px solid {HAIR};
    border-radius: 10px;
    box-shadow: none;
    padding: 5px 14px;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_UI};
    font-size: 12px; font-weight: 600;
}}
.viewtab:hover {{ background: {CHIP}; color: {ICE_HOVER}; }}
.viewtab:checked {{
    background: {CHIP};
    background-image: linear-gradient(to bottom, {rgba_str(ICE_HOVER, 0.10)}, {rgba_str(ICE_HOVER, 0.10)});
    border-color: {HAIR};
    box-shadow: none;
    color: {ICE_HOVER};
}}
.lyricbtn {{
    background: transparent; background-image: none;
    border: 1px solid {HAIR};
    border-radius: 10px;
    box-shadow: none;
    padding: 3px 12px;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_MONO};
    font-size: 10.5px; font-weight: 700; letter-spacing: 0.18em;
}}
.lyricbtn:hover {{ background: {CHIP}; color: {ICE_HOVER}; border-color: {HAIR_LIT}; }}
.page-back {{
    background: transparent; background-image: none; border: none;
    box-shadow: none;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_MONO};
    font-size: 11px; font-weight: 700; letter-spacing: 0.18em;
    padding: 4px 8px;
}}
.page-back:hover {{ color: {ICE_HOVER}; }}
/* toolbar chips: compact, hairline, no blob */
.bar {{
    background: transparent; background-image: none;
    border: 1px solid {HAIR}; border-radius: 10px;
    box-shadow: none;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_UI};
    font-size: 12px; font-weight: 600;
    padding: 5px 12px; min-height: 26px;
}}
.bar:hover {{ background: {CHIP}; color: {ICE_HOVER}; border-color: {HAIR_LIT}; }}
.bar.danger {{ color: {RED_FIXED}; border-color: {rgba_str(RED_FIXED, 0.55)}; }}
.bar.danger:hover {{ border-color: {RED_FIXED}; }}
.cta.bar {{ border-color: {HAIR}; color: {WHITE_OFF}; }}
dropdown.bar > button, dropdown.bar button {{
    background: transparent; background-image: none;
    border: none; box-shadow: none;
    padding: 0 4px; min-height: 0;
    color: {GREY_LIGHT};
    font-family: {FONT_STACK_UI}; font-size: 12px; font-weight: 600;
}}
.libsearch, .libsearch text {{
    background-color: {CHIP};
    background-image: none;
    color: {WHITE_OFF};
    font-family: {FONT_STACK_UI};
    font-size: 12.5px;
}}
.libsearch {{
    border: 1px solid {HAIR};
    border-radius: 10px;
    padding: 2px 8px;
    min-height: 28px;
    box-shadow: none;
}}
.libsearch:focus-within {{ border-color: {HAIR_LIT}; }}
.libsearch text {{ border: none; box-shadow: none; outline: none; }}
/* keyboard focus never rings a whole page or a scroll pane */
scrolledwindow:focus-visible, scrolledwindow:focus, viewport:focus-visible,
gridview:focus-visible, listview:focus-visible, listbox:focus-visible,
stack:focus-visible, .rail:focus-visible {{
    outline: none;
}}
gridview > child {{
    background: transparent; background-image: none;
    padding: 0; border-radius: 14px; outline: none;
    box-shadow: none;
}}
gridview > child:hover, gridview > child:selected, gridview > child:active {{
    background: transparent; background-image: none; box-shadow: none;
}}
gridview > child:hover .sleeve, gridview > child:focus-visible .sleeve {{
    border-color: {HAIR_LIT};
}}
.seeall {{
    background: transparent; background-image: none;
    border: 1px solid {HAIR}; border-radius: 10px;
    box-shadow: none;
    color: {GREY_TERTIARY};
    font-family: {FONT_STACK_MONO};
    font-size: 10px; font-weight: 700; letter-spacing: 0.22em;
    padding: 3px 10px;
}}
.seeall:hover {{ color: {ICE_HOVER}; border-color: {HAIR_LIT}; background: {CHIP}; }}

/* ── rows ─────────────────────────────────────────────────────────── */
.rowtitle {{ font-family: {FONT_STACK_UI}; font-size: 13px; font-weight: 700;
             color: {WHITE_OFF}; }}
.rowsub   {{ font-family: {FONT_STACK_UI}; font-size: 11px; font-weight: 500;
             color: {GREY_TERTIARY}; }}
.dur, .np-time {{ font-family: {FONT_STACK_MONO}; font-size: 11px;
                  color: {GREY_TERTIARY}; }}
.dur.on {{ color: {KICKER_GOLD}; font-weight: 700; }}
.qnum {{ font-family: {FONT_STACK_MONO}; font-size: 11px;
         color: {GREY_TERTIARY}; min-width: 20px; }}
.qnum.on, .queue-now {{ color: {KICKER_GOLD}; font-weight: 700; }}
.dupebadge {{
    background: {CHIP}; color: {GREY_LIGHT};
    border: 1px solid {HAIR};
    border-radius: 6px; padding: 0px 6px;
    font-family: {FONT_STACK_MONO}; font-size: 10px; font-weight: 700;
}}
/* the playing bar: 3 px of plum at the left of the row that is on */
.now-hair {{
    background: {MARK_PLUM};
    min-width: 3px;
    border-radius: 2px;
}}
.ice-hair {{ background: {HAIR}; min-height: 1px; }}
.tracklist, listbox.tracklist {{ background: transparent; background-image: none;
                                  border: none; box-shadow: none; padding: 0; }}
.tracklist row {{
    background: transparent; background-image: none;
    border-radius: 10px;
    border: 1px solid transparent;
    padding: 0;
    margin: 1px 0;
}}
.tracklist row:hover {{ background: {CHIP}; border-color: {HAIR_SOFT}; }}
.tracklist row:selected {{ background: {CHIP}; border-color: {HAIR}; }}
.tracklist row.playing {{ background: {CHIP}; }}
listview.trackbin {{ background: transparent; }}
listview.trackbin row {{ padding: 2px 2px; background: transparent; }}
listview.trackbin row:selected {{ background: transparent; }}

/* the dense table (Home's "latest" block keeps its column alignment) */
.thead {{ font-family: {FONT_STACK_MONO}; font-size: 9.5px; font-weight: 700;
          letter-spacing: 0.22em; color: {GREY_TERTIARY}; padding: 6px 8px; }}
.trow {{ background-color: transparent; border-radius: 6px; }}
.trow.odd {{ background-color: {LIB_STRIPE}; }}
.tcell {{ font-family: {FONT_STACK_UI}; font-size: 12.5px; color: {GREY_LIGHT};
          padding: 5px 8px; }}
.tcell.title {{ color: {WHITE_OFF}; font-weight: 700; }}
.tcell.dim {{ color: {GREY_TERTIARY}; font-size: 11.5px; }}
.tsep {{ background-color: {HAIR}; }}
.plrow {{ padding: 5px 6px; border-radius: 8px; }}
.plrow:hover {{ background-color: {CHIP}; }}
.plname {{ font-size: 12.5px; font-weight: 700; color: {WHITE_OFF}; }}
.plsub {{ font-size: 10.5px; color: {GREY_TERTIARY}; }}

/* ── the now bar ──────────────────────────────────────────────────── */
.nowbar {{
    background-color: {rgba_str(VOID, 0.62)};
    background-image: none;
    border-top: 1px solid {HAIR};
}}
.np-title {{ font-family: {FONT_STACK_DISPLAY}; font-size: 15px; font-weight: 800;
             color: {WHITE_OFF}; letter-spacing: -0.01em; }}
.np-artist {{ font-family: {FONT_STACK_UI}; font-size: 12px; font-weight: 500;
              color: {GREY_TERTIARY}; }}
.lyric {{ font-family: {FONT_STACK_UI}; font-size: 13px; font-weight: 600;
          color: {ICE_HOVER}; }}
.vis {{ background: transparent; }}
.emptynote {{ font-family: {FONT_STACK_UI}; color: {GREY_TERTIARY}; font-size: 13px; }}

/* ── scales: a hairline groove, an ice fill, a small knob ─────────── */
scale trough {{ background: {rgba_str(GLACIER_HAIRLINE, 0.28)}; min-height: 4px;
                border-radius: 2px; border: none; box-shadow: none; }}
scale highlight {{ background-color: {ICE_HOVER}; background-image: none;
                   box-shadow: none; border-radius: 2px; border: none; }}
scale slider {{ background: {WHITE_OFF}; background-image: none; border: none;
                box-shadow: none; border-radius: 999px;
                min-width: 10px; min-height: 10px; margin: -4px; }}
.seek trough, .nowseek trough {{ min-height: 4px; }}
.nowseek slider {{ min-width: 12px; min-height: 12px; margin: -5px; }}

/* ── EQ, lyrics, tape ─────────────────────────────────────────────── */
.eqvalue {{ font-family: {FONT_STACK_MONO}; font-size: 9px; color: {WHITE_OFF}; }}
.eqband  {{ font-family: {FONT_STACK_MONO}; font-size: 9px; color: {GREY_TERTIARY};
            letter-spacing: 0.06em; }}
/* THE FLIP. The hero is a Gtk.Stack: the art on one face, this card on the
 * other -- same 320 px square, same radius, same chip material. The line
 * being sung is ICE; everything else is dimmed. */
.lyriccard {{
    background-color: {CHIP_DEEP};
    background-image: none;
    border: 1px solid {HAIR};
    border-radius: 14px;
    box-shadow: none;
}}
.lyricline {{
    font-family: {FONT_STACK_UI};
    font-size: 13.5px; font-weight: 500;
    color: {GREY_TERTIARY};
    padding: 3px 12px;
    border-radius: 8px;
}}
.lyricline.past {{ color: {rgba_str(GREY_TERTIARY, 0.62)}; }}
.lyricline.on {{
    background-color: {CHIP};
    border-radius: 6px;
    color: {ICE_HOVER};
    font-size: 15px; font-weight: 700;
}}
/* the kicker BUTTON: a kicker you can press. Gold at rest like every
 * kicker; ice when the card is turned. */
.kickerbtn {{
    background: transparent; background-image: none;
    border: 1px solid {HAIR}; border-radius: 8px;
    box-shadow: none;
    padding: 2px 9px; min-height: 0; min-width: 0;
    font-family: {FONT_STACK_MONO};
    font-size: 10px; font-weight: 700; letter-spacing: 0.26em;
    color: {KICKER_GOLD};
}}
.kickerbtn:hover {{ background: {CHIP}; border-color: {HAIR_LIT}; color: {ICE_HOVER}; }}
.kickerbtn:checked {{ background: {CHIP}; border-color: {HAIR}; color: {ICE_HOVER}; }}
.kickerbtn.none {{ color: {GREY_TERTIARY}; border-color: {HAIR_SOFT}; }}
.tapelamp {{
    border-radius: 4px;
    min-width: 8px; min-height: 8px;
    background-color: transparent;
    box-shadow: inset 0 0 0 1px {GREY_TERTIARY};
}}
.tapelamp.armed {{ box-shadow: inset 0 0 0 1px {ICE_HOVER}; }}
.tapelamp.keeping {{ background-color: {RED_FIXED}; box-shadow: none; }}
.tapelamp.stopped {{ box-shadow: inset 0 0 0 1px {ICE_HOVER}; }}
.tapeword {{ font-family: {FONT_STACK_UI}; font-size: 11px; color: {GREY_TERTIARY}; }}
.tapeword.on {{ color: {WHITE_OFF}; }}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_media.py EXTRA_CSS")


# ═══════════════════════════════════════════════════════════════════════
#  UI — panels
# ═══════════════════════════════════════════════════════════════════════

def section(title: str) -> Gtk.Label:
    lbl = Gtk.Label(label=title.upper(), xalign=0)
    lbl.add_css_class("sectionhead")
    lbl.set_margin_top(6)
    return lbl


def icon_button(glyph: str, tooltip: str, css="transport") -> Gtk.Button:
    b = Gtk.Button(label=glyph)
    b.add_css_class(css)
    b.set_tooltip_text(tooltip)
    b.set_has_frame(False)
    return b


def resolve_art(track: Track) -> str:
    """Embedded cache first, then a cover file sitting beside the music."""
    path = track.art if track else ""
    if path and path not in REJECTED_ART and os.path.exists(path):
        return path
    if not track:
        return ""
    folder = Path(track.path).parent
    for name in ("cover.jpg", "cover.png", "folder.jpg", "folder.png",
                 "front.jpg", "album.jpg"):
        cand = folder / name
        if cand.exists():
            return str(cand)
    return ""


# ═══════════════════════════════════════════════════════════════════════
#  ART — one decode per cover, shared by every surface that shows it
# ═══════════════════════════════════════════════════════════════════════
#
# Three caches, all keyed on (path, mtime, size) of the IMAGE FILE so a
# cover re-muxed in place by `nyxus-keeps-art` (new bytes, same name for a
# sidecar cover.jpg; new hash name for an embedded one) is decoded again
# rather than served stale. Bounded, LRU-ish by dict order.
_TEX_CACHE: dict[tuple, "Gdk.Texture"] = {}
_THUMB_CACHE: dict[tuple, "GdkPixbuf.Pixbuf"] = {}
_BLUR_CACHE: dict[tuple, "GdkPixbuf.Pixbuf"] = {}
_ART_CACHE_MAX = 320
THUMB_PX = 96          # the 44 px row thumb, decoded at 2x for HiDPI
BLUR_SEED_PX = 20      # the "blur": scale down to this, back up bilinear


def _art_key(path: str) -> tuple | None:
    try:
        st = os.stat(path)
    except OSError:
        return None
    return (path, int(st.st_mtime), st.st_size)


def _cache_put(cache: dict, key, value):
    if len(cache) >= _ART_CACHE_MAX:
        for old in list(cache)[: _ART_CACHE_MAX // 4]:
            cache.pop(old, None)
    cache[key] = value
    return value


def art_texture(path: str):
    """A Gdk.Texture for a cover file, decoded once."""
    key = _art_key(path) if path else None
    if key is None:
        return None
    tex = _TEX_CACHE.get(key)
    if tex is not None:
        return tex
    try:
        tex = Gdk.Texture.new_from_filename(path)
    except Exception:
        return None
    return _cache_put(_TEX_CACHE, key, tex)


def art_thumb(path: str):
    """A THUMB_PX square pixbuf for the Cairo-drawn track rows."""
    key = _art_key(path) if path else None
    if key is None:
        return None
    pb = _THUMB_CACHE.get(key)
    if pb is not None:
        return pb
    try:
        pb = GdkPixbuf.Pixbuf.new_from_file_at_scale(
            path, THUMB_PX, THUMB_PX, False)
    except Exception:
        return None
    return _cache_put(_THUMB_CACHE, key, pb)


def art_blur_seed(path: str):
    """The cover at BLUR_SEED_PX square. Scaling this back up with BILINEAR
    is the cheap blur the backdrop is made of -- no shader, no per-frame
    work, one tiny decode per cover."""
    key = _art_key(path) if path else None
    if key is None:
        return None
    pb = _BLUR_CACHE.get(key)
    if pb is not None:
        return pb
    try:
        big = GdkPixbuf.Pixbuf.new_from_file_at_scale(path, 160, 160, False)
        pb = big.scale_simple(BLUR_SEED_PX, BLUR_SEED_PX,
                              GdkPixbuf.InterpType.BILINEAR)
    except Exception:
        return None
    return _cache_put(_BLUR_CACHE, key, pb)


class ArtBackdrop(Gtk.DrawingArea):
    """The playing cover, scaled up soft and darkened, behind the view.

    Law 2 says the window keeps the shared glass floor and gets no nebula;
    this is not a nebula, it is the record that is on. It is drawn under
    {VOID} at 0.72 so the type ladder keeps its contrast, and it draws
    nothing at all when there is no art -- the floor is the fallback.
    """

    def __init__(self):
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_can_target(False)
        self._path = ""
        self._seed = None
        self._scaled = None
        self._scaled_key = None
        self.set_draw_func(self._draw)

    def set_art(self, path: str):
        path = path or ""
        seed = art_blur_seed(path) if path else None
        key = _art_key(path) if path else None
        if key == getattr(self, "_key", None) and seed is self._seed:
            return
        self._key = key
        self._path = path
        self._seed = seed
        self._scaled = None
        self._scaled_key = None
        self.queue_draw()

    def _draw(self, _area, cr, width, height):
        if width <= 0 or height <= 0 or self._seed is None:
            return
        # cover-fit: scale the square seed so it covers the widget
        side = max(width, height)
        key = (self._key, side)
        if self._scaled is None or self._scaled_key != key:
            try:
                self._scaled = self._seed.scale_simple(
                    side, side, GdkPixbuf.InterpType.BILINEAR)
            except Exception:
                self._scaled = None
            self._scaled_key = key
        if self._scaled is None:
            return
        ox = (width - side) / 2.0
        oy = (height - side) / 2.0
        Gdk.cairo_set_source_pixbuf(cr, self._scaled, ox, oy)
        cr.paint()
        r, g, b, _a = hex_to_rgba_tuple(VOID)
        cr.set_source_rgba(r, g, b, 0.72)
        cr.rectangle(0, 0, width, height)
        cr.fill()


def find_lrc(track: Track) -> str:
    """Local sidecar only. No network — audit item 15."""
    folder = Path(track.path).parent
    stem = Path(track.path).stem
    for name in (f"{stem}.lrc", f"{stem}.LRC", "lyrics.lrc"):
        cand = folder / name
        if cand.is_file():
            return str(cand)
    return ""


def parse_lrc(text: str) -> list[tuple[float, str]]:
    lines: list[tuple[float, str]] = []
    for raw in text.splitlines():
        m = re.match(r"\[(\d+):(\d+(?:\.\d+)?)\](.*)", raw)
        if not m:
            continue
        lines.append((int(m.group(1)) * 60 + float(m.group(2)),
                      m.group(3).strip()))
    lines.sort()
    return lines


def lrc_at(lines: list[tuple[float, str]], seconds: float) -> str:
    hit = ""
    for t, words in lines:
        if t > seconds:
            break
        hit = words
    return hit


def empty_note(text: str) -> Gtk.Label:
    lbl = Gtk.Label(label=text, xalign=0, wrap=True)
    lbl.add_css_class("emptynote")
    return lbl


def now_hair() -> Gtk.Box:
    """2px ice focus bar — playing identity, not a magenta wordmark."""
    hair = Gtk.Box()
    hair.add_css_class("now-hair")
    hair.set_valign(Gtk.Align.FILL)
    hair.set_size_request(2, 14)
    hair.set_visible(False)
    return hair


def ice_rule() -> Gtk.Box:
    rule = Gtk.Box()
    rule.add_css_class("ice-hair")
    rule.set_hexpand(True)
    rule.set_size_request(-1, 1)
    return rule


# ═══════════════════════════════════════════════════════════════════════
#  THE LYRIC BOOK — A CONSUMER, NOT A FETCHER            TRK-3858
# ═══════════════════════════════════════════════════════════════════════
#
# ⚠ NOTHING HERE TALKS TO THE NETWORK, AND THAT IS THE POINT. Synced lyrics
# on this machine are ALREADY solved: `nyxus-lyrics` holds the consent key
# (`lyrics_online` in the shell's settings), owns the only cache
# (~/.cache/nyxus/lyrics/*.json) and is the only thing that ever calls
# lrclib. The bar has read that cache since TRK-3812. A second fetcher in
# this app would be a second consent surface, a second cache and a second
# thing to keep in step with the schema -- which is precisely the drift the
# TWO-COPY RULE exists to stop.
#
# So this class does what `shell/MediaSource.qml` does, in Python: hand the
# helper three strings on argv, take the path it prints on stdout, read the
# document. Nothing waits on it; the answer arrives on the main loop
# whenever it arrives, and "no lyrics" is a state rather than an error.
#
# ⚠ THE SCHEMA NUMBER IS THE READER'S CONTRACT AND IT HAS ALREADY COST ONE
# ROUND IN THIS BUILD. MediaSource.qml pinned `v !== 1` after the writer had
# moved to 2 and every fetched document was silently refused as "this track
# has no lyrics". This reader pins 2 for the same reason the bar does -- the
# fifth field, `anchor`, is what marks the first word of a LINE, and a
# document without it cannot be split into lines at all.
#
# ⚠ A v1 DOCUMENT IN THE CACHE IS NOT A PROBLEM AND NEEDS NO HEURISTIC.
# `nyxus-lyrics`' own `cached()` refuses any document whose `v` is not the
# current SCHEMA, so running the helper over a stale v1 entry REWRITES it at
# v2 and prints the same path. The old documents upgrade themselves the
# first time a track is opened here; guessing at line breaks would have been
# a second, worse answer to a question the helper already answers.
LYRIC_HELPER = "nyxus-lyrics"


def lyric_lines(words) -> list[tuple[float, float, str]]:
    """Schema-2 words -> whole LINES, as (start, end, text).

    ⚠ THE BAR GROUPS THE SAME ARRAY INTO PHRASES; THIS GROUPS IT INTO LINES,
    AND THE DIFFERENCE IS THE SURFACE, NOT THE DATA. A bar has one line of
    room and shows four words at a time (shell/LyricPhrase.js `group`); a
    panel has a column and shows the song. Both split on `anchor`, which is
    the one thing in the document that says "a line starts here" -- so the
    two surfaces can never disagree about where a line begins.
    """
    out: list[tuple[float, float, str]] = []
    n = len(words or [])
    i = 0
    while i < n:
        j = i + 1
        while j < n and not (len(words[j]) > 4 and words[j][4] == 1):
            j += 1
        try:
            text = " ".join(str(w[2]) for w in words[i:j]).strip()
            if text:
                out.append((float(words[i][0]), float(words[j - 1][1]), text))
        except (IndexError, TypeError, ValueError):
            pass
        i = j
    return out


# ── ⚠ WHY THERE ARE NO WORDS, IN WORDS ─────────────────────── TRK-3981 ──
# Owner, 2026-09-08, four times in one night: "no lyrics still". Nothing was
# broken that he could see and nothing was working that he could see, because
# a track the catalogue has never heard of and a helper that fell over RENDER
# IDENTICALLY -- as an empty box -- and the only reading available for an
# empty box is "broken".
#
# ⚠ AND THE EMPTY CASE IS THE COMMON CASE, MEASURED. 25 of his cache's 702
# "no match" entries were re-asked against lrclib on 2026-09-08: 2 would now
# resolve, 1 has plain lyrics only, and 22 are genuinely absent from the
# catalogue. So most presses of a Lyrics button legitimately have nothing to
# show, and every one of them has to SAY SO rather than open a blank panel.
#
# ⚠ ONE WORDING, TWO SURFACES. `shell/MediaSource.qml`'s `lyricNote` is this
# same table in QML, keyed on the same strings out of the same document. The
# crest and this app are on his screen at the same time and must not describe
# one fact two ways.
LYRIC_NOTES = {
    "looking": "Looking for lyrics…",
    "instrumental": "Instrumental — there are no words",
    # The honest one. lrclib holds a plain sheet for this track and no
    # timings; this app shows timed lyrics. "No lyrics" here would be a lie
    # he could disprove in a browser in ten seconds.
    "no synced lines": "Only unsynced lyrics exist for this track",
    "no match": "No lyrics found for this track",
    "unreadable": "The lyrics helper answered in a format this build "
                  "cannot read",
    # About the BUILD, not about the song -- and the state the 2026-09-08
    # `--file` crash sat in all night while rendering as nothing at all.
    "helper": "The lyrics helper did not answer — nyxus-lyrics may not be "
              "installed",
    "untitled": "This track has no artist or title to look up",
    "silent": "Nothing playing",
}


class LyricBook:
    """Whole-song lyrics for one track, fetched once and then just read."""

    def __init__(self):
        self.lines: list[tuple[float, float, str]] = []
        self.state = "none"      # none | looking | ready | miss
        # ⚠ THE FETCHER'S OWN WORD, CARRIED VERBATIM. This class never
        # invents a reason: the difference between "the catalogue has never
        # heard of this track" and "it has the words but not the timings" is
        # known only to the thing that asked lrclib, and it is the difference
        # between a shrug and an answer.
        self.why = ""
        self.source = ""         # "" | sidecar | lrclib
        self.key = ""
        self._on_ready = None

    def note(self) -> str:
        """The one sentence a person reads. "" when the words are on screen."""
        if self.state == "ready" and self.lines:
            return ""
        if self.state == "looking":
            return LYRIC_NOTES["looking"]
        return LYRIC_NOTES.get(self.why, LYRIC_NOTES["no match"])

    def clear(self):
        self.lines = []
        self.state = "none"
        self.why = ""
        self.source = ""
        self.key = ""

    def load(self, track: "Track", on_ready) -> None:
        """Sidecar first, helper second. Both are local reads; only the
        helper can reach the network, and only with his consent key on."""
        self.clear()
        self._on_ready = on_ready
        if track is None:
            self.state = "miss"
            self.why = "silent"
            on_ready()
            return
        self.key = track.path

        # 1 · a .lrc sitting beside the file. `nyxus-tape` writes one for
        #     every track it keeps, so his own library is already covered
        #     without spawning anything at all.
        side = find_lrc(track)
        if side:
            try:
                stamped = parse_lrc(Path(side).read_text(
                    encoding="utf-8", errors="replace"))
            except OSError:
                stamped = []
            if stamped:
                self.lines = [
                    (t, (stamped[i + 1][0] if i + 1 < len(stamped)
                         else t + 6.0), words)
                    for i, (t, words) in enumerate(stamped) if words
                ]
                self.state = "ready"
                self.source = "sidecar"
                on_ready()
                return

        # 2 · the shared cache, through its owner.
        if not track.artist or not track.title:
            self.state = "miss"
            self.why = "untitled"
            on_ready()
            return
        self.state = "looking"
        self.why = "looking"
        on_ready()
        want = track.path
        try:
            proc = Gio.Subprocess.new(
                [LYRIC_HELPER, "--artist", track.artist, "--title", track.title,
                 "--duration", str(int(track.duration or 0))],
                Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE)
        except GLib.Error:
            # Not installed on this image. That is "no lyrics", not a fault --
            # but it is a fact about the BUILD and it now says which.
            self.state = "miss"
            self.why = "helper"
            on_ready()
            return
        proc.communicate_utf8_async(None, None, self._helper_done, want)

    def _helper_done(self, proc, res, want):
        if self.key != want:
            return                       # the track moved on; this is stale
        path = ""
        try:
            ok, out, _err = proc.communicate_utf8_finish(res)
            if ok:
                path = (out or "").strip()
        except GLib.Error:
            path = ""
        self.lines = self._read_doc(path)
        self.state = "ready" if self.lines else "miss"
        if self.lines:
            self.why = ""
            self.source = "lrclib"
        if self._on_ready:
            self._on_ready()

    def _read_doc(self, path: str) -> list[tuple[float, float, str]]:
        """The document -> lines, and `self.why` -> the reason there are none.

        ⚠ EVERY `return []` BELOW USED TO BE THE SAME SILENCE. A helper that
        printed nothing, a file that vanished, a schema this build cannot
        read and a track lrclib has never heard of all left the panel empty
        and identical, and that ambiguity is the whole of the owner's
        complaint. They are four different sentences now.
        """
        if not path.startswith("/") or not os.path.isfile(path):
            self.why = "helper"
            return []
        try:
            doc = json.loads(Path(path).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            self.why = "unreadable"
            return []
        if not isinstance(doc, dict) or doc.get("v") != 2:
            self.why = "unreadable"
            return []
        if doc.get("miss") is True or not doc.get("words"):
            # `instrumental` is carried as its own flag as well as in `why`,
            # and the flag is the one that cannot be reworded.
            self.why = ("instrumental" if doc.get("instrumental") is True
                        else str(doc.get("why") or "no match"))
            return []
        lines = lyric_lines(doc["words"])
        if not lines:
            self.why = "unreadable"
        return lines

    def index_at(self, seconds: float) -> int:
        """Which line is being sung, or -1 between lines / before the first."""
        hit = -1
        for i, (start, end, _t) in enumerate(self.lines):
            if start > seconds:
                break
            hit = i
        if hit >= 0 and seconds > self.lines[hit][1] + 4.0:
            return -1                     # a long instrumental: hold nothing
        return hit


# ── LIVE COVER ART OFF MPRIS, AND THE GUARD THAT MAKES IT SAFE ─────────
#                                                             TRK-3856
# Owner: "my media play that pops out the bottom bar shows music album art
# for each artist and i built that app so why cant we do that with the media
# app". He is right, and the mechanism is `mpris:artUrl` -- what
# shell/MediaSource.qml reads at line 107 and MediaCrest.qml renders at 242.
# Measured on his machine: playerctl returned
# file:///tmp/.org.chromium.Chromium.WPZR7r, a real 120x120 sleeve, while the
# same track's EMBEDDED tag was a channel avatar.
#
# ⚠ AND IT IS ONLY REACHED FOR WHEN THE LOCAL ART IS ALREADY GONE. The
# active MPRIS player is not necessarily this app: if Media is stopped and
# Chromium is playing something else, `artUrl` is a DIFFERENT SONG'S cover,
# and putting that on this track would be a worse defect than the blank
# plate -- the same "a wrong cover is worse than none" rule the cover
# rejection in `_reject_source_icons` already states. So the artist and
# title are checked against what the player publishes before a single byte
# is used, and a mismatch means no art.
# ⚠ AND IT IS ASYNCHRONOUS, WHICH IS NOT A REFINEMENT. The first cut ran
# `playerctl` through this file's own `run()` helper -- a blocking
# `subprocess.run` with a 2 s timeout -- from inside the track-changed
# handler, which is on the GTK main loop. Photographed in the capture
# harness: GTK put up **"Application Not Responding · Terminate / Wait"**
# over the app on the very first track change, because `playerctl` with no
# player on the bus does not return promptly and the main loop was sitting
# in `waitpid`. There is no timeout short enough to make a synchronous call
# on the main loop correct; the call has to not be on it.
ART_PROBE_FMT = ("{{xesam:artist}}\x1f{{xesam:title}}\x1f{{mpris:artUrl}}")


def mpris_art_async(artist: str, title: str, done) -> None:
    """Ask the system what cover is on screen; call `done(path)` later.

    `done` is invoked exactly once, on the main loop, with a local path or
    "". Callers must re-check that the track has not moved on before they
    use it -- the answer can arrive after the song has.
    """
    if not title or not have("playerctl"):
        GLib.idle_add(done, "")
        return
    try:
        proc = Gio.Subprocess.new(
            ["playerctl", "metadata", "--format", ART_PROBE_FMT],
            Gio.SubprocessFlags.STDOUT_PIPE | Gio.SubprocessFlags.STDERR_SILENCE)
    except GLib.Error:
        GLib.idle_add(done, "")
        return

    def finished(pr, res, _u):
        out = ""
        try:
            ok, out, _err = pr.communicate_utf8_finish(res)
            if not ok:
                out = ""
        except GLib.Error:
            out = ""
        done(_mpris_art_match(artist, title, out or ""))

    proc.communicate_utf8_async(None, None, finished, None)


def _mpris_art_match(artist: str, title: str, out: str) -> str:
    """The guard, split out so it is testable without a bus.

    ⚠ A MISMATCH MUST RETURN NOTHING. The active MPRIS player is not
    necessarily this app: with Media stopped and a browser playing, `artUrl`
    is a DIFFERENT SONG'S cover, and hanging that on this track is worse
    than the honest blank plate -- the same rule `_reject_source_icons`
    already states in the library.
    """
    parts = out.strip().split("\x1f")
    if len(parts) != 3:
        return ""
    p_artist, p_title, url = (x.strip() for x in parts)
    if not p_title or sort_key(p_title) != sort_key(title):
        return ""
    if artist and p_artist and sort_key(p_artist) != sort_key(artist):
        return ""
    if not url.startswith("file://"):
        # http(s) art is not fetched here. Audit item 15: this app makes no
        # network request of its own, and the one component that is allowed
        # to (nyxus-lyrics) is not in the business of pictures.
        return ""
    path = url[7:]
    return path if os.path.isfile(path) else ""


class Sleeve(Gtk.Overlay):
    """Square cover with an ice ring and a vinyl spindle hole.

    GTK/Cairo only — not MediaCrest.qml. The hole is a small void disc on
    the face so a shelf of these reads as records, not as a second player.
    """

    def __init__(self, size: int = 176, hole: bool = False, ring: bool = False,
                 kind: str = ""):
        super().__init__()
        self._size = size
        # Redesign 09-08: the art is the hero, so nothing is drawn OVER it.
        # The hairline is CSS (`.sleeve`), the spindle hole and the Cairo
        # ring stay as code paths but are off unless a caller asks.
        self._hole = hole and ring
        # ⚠ HIS TARGET'S COVERS HAVE NO RING AND NO SPINDLE HOLE. They are
        # plain squares of art. The glacier ring is this build's record-shop
        # idiom and it is what made the grid read as decorated rather than as
        # a library, so the library tiles ask for ring=False.
        self._ring = ring
        self.set_size_request(size, size)
        try:
            self.set_overflow(Gtk.Overflow.HIDDEN)
        except Exception:
            pass
        self.add_css_class("sleeve")
        if kind:
            self.add_css_class(kind)
        # TRK-3832: the plate is the BASE, the picture sits over it. A track
        # with real art hides the plate completely; a track with none shows
        # its own plate rather than the same blank square as everyone else.
        self._key = ""
        self.plate = Gtk.DrawingArea()
        self.plate.set_can_target(False)
        self.plate.set_hexpand(True)
        self.plate.set_vexpand(True)
        self.plate.set_draw_func(self._draw_plate)
        self.set_child(self.plate)
        self.pic = Gtk.Picture()
        self.pic.set_size_request(size, size)
        self.pic.set_content_fit(Gtk.ContentFit.COVER)
        self.pic.add_css_class("coverart")
        self.pic.set_hexpand(True)
        self.pic.set_vexpand(True)
        self.pic.set_halign(Gtk.Align.FILL)
        self.pic.set_valign(Gtk.Align.FILL)
        self.pic.set_visible(False)
        if hasattr(self.pic, "set_can_target"):
            self.pic.set_can_target(False)
        self.add_overlay(self.pic)
        self.ring = Gtk.DrawingArea()
        self.ring.set_can_target(False)
        self.ring.set_hexpand(True)
        self.ring.set_vexpand(True)
        self.ring.set_halign(Gtk.Align.FILL)
        self.ring.set_valign(Gtk.Align.FILL)
        self.ring.set_draw_func(self._draw_ring)
        self.add_overlay(self.ring)
        # ⚠ EXPLICIT, so the picture's own expand flags stop HERE. Without
        # this the sleeve inherited `vexpand` from its Gtk.Picture, the
        # now-bar's row inherited it from the sleeve, and the bar grew to
        # fill 440 px of the window on every page but Now Playing.
        self.set_hexpand(False)
        self.set_vexpand(False)

    # ⚠ A SQUARE, ALWAYS. Gtk.Picture reports the texture's own size as its
    # natural size (600 px for a re-muxed cover), and an Overlay takes the
    # largest natural of its children -- so a 320 px sleeve in a Box with
    # room to spare grew to the texture and stopped being square. The
    # sleeve's size is the sleeve's size.
    def do_measure(self, orientation, for_size):
        return (self._size, self._size, -1, -1)

    def set_art(self, path: str, key: str = ""):
        """`key` identifies the track/album for the no-cover plate. Callers
        that have nothing to identify pass nothing and get the bare plate."""
        if key != self._key:
            self._key = key
            self.plate.queue_draw()
        # One decode per cover, shared across every surface (art_texture);
        # keyed on the file's mtime+size so an in-place re-mux refreshes.
        tex = art_texture(path) if path else None
        if tex is not None:
            self.pic.set_paintable(tex)
            self.pic.set_visible(True)
            return
        self.pic.set_paintable(None)
        self.pic.set_visible(False)

    # ── the no-cover plate — TRK-3832 ─────────────────────────────────
    #
    # ⚠ HONESTY RULE. This must never be mistakable for a cover, and it must
    # never be a picture of anything. It is a tinted ground carrying the
    # track's own initials, which is a label, not an image. A generated
    # "album cover" would be a plausible-but-wrong picture and that is worse
    # than the bug it replaces.
    #
    # ⚠ HUE IS RESTRICTED TO THE GLACIER BAND (185-232 deg). A free hash of
    # the hue would put arbitrary greens and reds on the wall, and the
    # purple rung is a REJECTED colour on this build. Tiles separate on
    # value, chroma and initials inside one family instead -- the design
    # thesis is glacier for what a thing IS, and a plate is a statement of
    # what the thing is.
    #
    # Cost: two gradients and a text run per plate, drawn only on resize or
    # key change. No image decode, so a wall of them is cheaper than a wall
    # of covers.
    def _plate_ink(self) -> tuple:
        import colorsys
        h = hashlib.sha1((self._key or "").encode("utf-8", "replace")).digest()
        hue = (185.0 + (h[0] / 255.0) * 47.0) / 360.0
        sat = 0.30 + (h[1] / 255.0) * 0.26
        val = 0.16 + (h[2] / 255.0) * 0.13
        return colorsys.hsv_to_rgb(hue, sat, val)

    def _plate_initials(self) -> str:
        return self._plate_initials_of(self._key)

    @staticmethod
    def _plate_initials_of(key: str) -> str:
        words = [w for w in re.split(r"[^\w]+", key or "") if w]
        if not words:
            return ""
        if len(words) == 1:
            return words[0][:2].upper()
        return (words[0][:1] + words[1][:1]).upper()

    def _draw_plate(self, _area, cr, width, height):
        import cairo
        if width <= 0 or height <= 0:
            return
        r0, g0, b0 = self._plate_ink()
        void = hex_to_rgba_tuple(VOID)
        cr.set_source_rgb(*void[:3])
        cr.rectangle(0, 0, width, height)
        cr.fill()
        grad = cairo.LinearGradient(0, 0, width, height)
        grad.add_color_stop_rgba(0.0, r0, g0, b0, 0.96)
        grad.add_color_stop_rgba(1.0, r0 * 0.45, g0 * 0.45, b0 * 0.45, 0.96)
        cr.set_source(grad)
        cr.rectangle(0, 0, width, height)
        cr.fill()
        text = self._plate_initials()
        if not text or min(width, height) < 40:
            return
        seam = hex_to_rgba_tuple(ICE_SEAM)
        cr.select_font_face("Sans", cairo.FONT_SLANT_NORMAL,
                            cairo.FONT_WEIGHT_BOLD)
        cr.set_font_size(min(width, height) * 0.34)
        ext = cr.text_extents(text)
        cr.move_to(width / 2.0 - ext.width / 2.0 - ext.x_bearing,
                   height / 2.0 - ext.height / 2.0 - ext.y_bearing)
        cr.set_source_rgba(*seam[:3], 0.72)
        cr.show_text(text)
        if min(width, height) >= 96:
            cr.select_font_face("Sans", cairo.FONT_SLANT_NORMAL,
                                cairo.FONT_WEIGHT_NORMAL)
            cr.set_font_size(max(8.0, min(width, height) * 0.075))
            cap = "NO COVER"
            ext = cr.text_extents(cap)
            cr.move_to(width / 2.0 - ext.width / 2.0 - ext.x_bearing,
                       height * 0.86)
            cr.set_source_rgba(*seam[:3], 0.40)
            cr.show_text(cap)


    def _draw_ring(self, _area, cr, width, height):
        import math
        if width <= 0 or height <= 0 or not self._ring:
            return
        seam = hex_to_rgba_tuple(ICE_SEAM)
        peak = hex_to_rgba_tuple(ICE_PEAK)
        focus = hex_to_rgba_tuple(ICE_FOCUS)
        void = hex_to_rgba_tuple(VOID)
        pad = 2.5
        r = max(6.0, min(width, height) * 0.06)
        cr.set_line_width(1.0)
        cr.set_source_rgba(1.0, 1.0, 1.0, 0.07)
        rounded_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.stroke()
        if not self._hole:
            return
        cx, cy = width / 2.0, height / 2.0
        hole_r = max(5.0, min(width, height) * 0.075)
        cr.set_source_rgba(*void[:3], 0.94)
        cr.arc(cx, cy, hole_r, 0, 2 * math.pi)
        cr.fill()
        cr.set_line_width(1.2)
        cr.set_source_rgba(*focus[:3], 0.72)
        cr.arc(cx, cy, hole_r, 0, 2 * math.pi)
        cr.stroke()
        cr.set_source_rgba(*seam[:3], 0.55)
        cr.arc(cx, cy, hole_r * 0.32, 0, 2 * math.pi)
        cr.fill()


def _mix_hex(a: str, b: str, t: float = 0.5) -> str:
    """The midpoint of two named rungs, as a hex.

    ⚠ ONLY EVER CALLED ON TWO STOPS THAT ARE INSIDE RULE 8's 40 DEG CEILING.
    A cross-wheel mix loses 74-92% of its chroma and lands grey; this helper
    cannot check that for you, so the one call site records its measurement.
    """
    ar, ag, ab, _ = hex_to_rgba_tuple(a)
    br, bg, bb, _ = hex_to_rgba_tuple(b)
    return "#%02x%02x%02x" % tuple(
        int(round((x + (y - x) * t) * 255)) for x, y in
        ((ar, br), (ag, bg), (ab, bb)))


# ── THE SPRAY SET ───────────────────────────────────────────────────────
# ⚠ NOT ONE OF THESE IS A COLOUR THIS FILE OWNS. Each is an ALIAS for a rung
# that `nyxus_palette` already publishes, so the graffiti follows the palette
# when the palette moves. Four of the five used to be hex literals identical
# to the named rung beside them — the palette copied, not referenced.
SPRAY_GREEN = GREEN_OK          # galaxy green, the semantic ok rung
SPRAY_PURPLE = ORCHID           # violet[2] — the light end of the purple ramp
SPRAY_PINK = accent_family("plum")[2]   # plum[2], resolved not typed
                                # ⚠ THIS IS THE ONE PLACE PLUM SURVIVES THE
                                # 09-08 GLACIER RULING, AND IT IS ART, NOT
                                # CHROME. The spray set is a graffiti wall:
                                # five CANS, deliberately unlike each other
                                # (green, orange, purple, pink, ice). It
                                # marks no state and names no app. It used to
                                # alias the app accent; now that the accent
                                # is glacier that alias would have quietly
                                # turned the wall two-tone, so the can is
                                # bound to the palette family by name.
SPRAY_ICE = TEAL_GLOW           # teal[2] — the stop this build calls glacier
# ⚠ THE ONE COLOUR HERE WITH NO PALETTE NAME, AND IT IS DERIVED, NOT TYPED.
# gold + magma at the midpoint: 17 deg apart, rule 8 SAFE, 1% chroma lost.
# Mixing it here rather than writing #ec8e56 means it is still one expression
# of two named rungs, so it moves when either of them does.
SPRAY_ORANGE = _mix_hex(accent_family("gold")[2], accent_family("magma")[2])
SPRAY_SET = (SPRAY_GREEN, SPRAY_ORANGE, SPRAY_PURPLE, SPRAY_PINK, SPRAY_ICE)


def _rgb(h: str) -> tuple:
    r, g, b, _a = hex_to_rgba_tuple(h)
    return (r, g, b)



# ═══════════════════════════════════════════════════════════════════════
#  THE BACKDROP — TRK-3823
#
#  Owner, 2026-09-07, after accepting the library layout: "i still want
#  background images on theres even though most of it will be covered i still
#  want it to have that look regardless".
#
#  ⚠ READ THAT SENTENCE BEFORE CHANGING ANYTHING HERE. He is not asking for a
#  mural to be admired -- he is asking for the app to SIT ON SOMETHING WITH
#  CHARACTER, glimpsed through and around the panels. That is a different
#  problem from the one this lane already failed at, and it is the reachable
#  one.
#
#  ⚠ WHAT IS DELIBERATELY ABSENT, AND WHY. No letterforms, no spray cans, no
#  drawn props. An earlier cut had all three and the owner's verdict was
#  "cheesy and like a hobby" -- flat vector objects drawn in a toolkit read as
#  clip art at any size, and a wildstyle piece is an ILLUSTRATION problem that
#  no renderer here solves. Texture and depth are a rendering problem, which
#  is why this is texture and depth: concrete, coursing, layered overspray,
#  paint bleed, drips, staining, grain, age.
#
#  ── COST ───────────────────────────────────────────────────────────────
#  Drawn ONCE into a cairo.ImageSurface keyed on the widget size; every
#  repaint after that is a single set_source_surface + paint blit. No timer,
#  no animation, no shader, no per-frame work of any kind. A shader was
#  considered and rejected for this: it would buy weathering that varies over
#  time, and nothing here needs to vary, so it would be per-frame cost for a
#  still image. He killed a live wallpaper for lagging this machine and gate
#  13uv keeps it frozen.
#
#  ── ⚠ WHY THE WALL IS BUILT TO A MEAN OF #222222 ───────────────────────
#  The library grounds are matched NUMERICALLY to his target image
#  (spec.py: ground #222222, stripe #2a2b2f, a 13/255 delta) and he has
#  accepted them. Painting a backdrop under translucent grounds moves those
#  medians -- which would quietly unmatch the thing he just approved.
#  So the wall is constructed around the SAME mean value as his ground. The
#  composite median is then unchanged by construction and only the VARIANCE
#  goes up, which is exactly what "texture" means. It is checked, not
#  asserted: compose/spec.py --shot re-reads the rendered app.
# ═══════════════════════════════════════════════════════════════════════

# ── ⚠ THE BAND, AND WHY IT IS A CLAMP RATHER THAN AN ALPHA ─────────────
#
# The library grounds are matched NUMERICALLY to his target image and he has
# accepted them. A backdrop under them moves those numbers, so the backdrop
# is CONSTRUCTED to leave them where they are: it is compressed into a band
# centred on his ground before it is drawn, and the compression is a per-pixel
# clamp, not a translucency.
#
# ⚠ AN ALPHA CANNOT DO THIS AND THAT IS THE LESSON OF ROUND 1. A scrim moves
# the MEDIAN back to the ground while leaving the EXTREMES free, and the
# extreme is what breaks type: the brightest pixel under a 0.87 scrim measured
# 3.88:1 against the dim rung, below the 4.5:1 floor, with the scrim itself
# making the breach unobservable. A clamp bounds the extreme, which is the
# property the floor is actually about.
#
# WALL_CEIL is therefore DERIVED, not chosen: it is the brightest background
# the type ladder can stand, and LIB_DIM is in turn the lowest rung that
# clears 4.5:1 against it. The two move together or not at all.
WALL_GROUND = 0x22         # LIB_GROUND as a byte -- the centre of the band
WALL_CEIL = 52             # #343434; LIB_DIM #9c9c9c measures 4.53:1 on it
WALL_FLOOR = 18            # #121212; darker only ever helps light type
#
# ⚠ THE BAND WAS 22..46 AND IT WAS TOO NARROW TO SEE. Measured on the
# deployed build in his own window: the wall WAS drawing and reading at
# sd 4.8 inside a +/-12 band, which is legible across a big empty content
# area and invisible in the thin gutters between tiles -- which is all
# the wall a populated library actually shows. "I still dont see
# background art design on media", three times. A backdrop nobody can see
# is not a subtle backdrop, it is an absent one.
# So the band opened to 18..52 and LIB_DIM moved with it, because the two
# are the same decision: the ceiling is whatever the dim rung can sit on
# at 4.5:1, and the rung is whatever clears the ceiling.


class WallBackdrop(Gtk.DrawingArea):
    """An abstract weathered wall. Cached; see the cost note above.

    ⚠ RETIRED BY THE 09-08 REDESIGN AND NO LONGER INSTANTIATED. It painted a
    grey concrete band (#12..#34) and a five-can spray set, none of which is
    the GALAXY palette, under a window whose law is now the shared glass
    floor. `ArtBackdrop` (the playing cover, blurred and darkened) is what
    sits behind the app. The class is kept as a code path only.
    """

    def __init__(self):
        super().__init__()
        self.set_hexpand(True)
        self.set_vexpand(True)
        self.set_can_target(False)
        self.set_draw_func(self._draw)
        self._surf = None
        self._key = (0, 0)

    # ── the two primitives the whole wall is made of ───────────────────
    #
    # ⚠ EVERY SHAPE HERE IS A NOISE FIELD, NOT A DRAWN OUTLINE, AND THAT IS
    # THE POINT. Round 1 drew paint as 11-sided polygons with a soft edge and
    # it read as low-poly clip art -- the same verdict the owner already gave
    # once. A wall is a texture problem, and a texture is noise: interpolating
    # a small random grid up to the widget IS value noise, and it costs a
    # bytearray instead of a million Python loop iterations.

    @staticmethod
    def _noise(rnd, nw: int, nh: int):
        """A random-value field as an A8 surface, for use as a cairo mask.

        Returns (surface, backing) -- the backing bytearray MUST be kept
        alive by the caller, because create_for_data does not copy it and a
        collected buffer is a use-after-free inside cairo.
        """
        import cairo
        stride = cairo.ImageSurface.format_stride_for_width(cairo.FORMAT_A8, nw)
        data = bytearray(stride * nh)
        for y in range(nh):
            data[y * stride:y * stride + nw] = rnd.randbytes(nw)
        surf = cairo.ImageSurface.create_for_data(
            memoryview(data), cairo.FORMAT_A8, nw, nh, stride)
        return surf, data

    def _field(self, rnd, nw, nh, x, y, sw, sh, filt=None):
        """A noise field as a pattern covering (x, y, sw, sh)."""
        import cairo
        surf, backing = self._noise(rnd, nw, nh)
        self._keep.append(backing)
        pat = cairo.SurfacePattern(surf)
        pat.set_filter(filt or cairo.FILTER_BILINEAR)
        pat.set_extend(cairo.EXTEND_PAD)
        m = cairo.Matrix()
        m.scale(nw / sw, nh / sh)
        m.translate(-x, -y)
        pat.set_matrix(m)
        return pat

    @staticmethod
    def _power(cr, pat, power: int):
        """alpha = pat_alpha ** power, as an alpha group.

        Raising a soft field to a power is what turns a diffuse aerosol cloud
        into a body of paint with a bled edge: the high values stay, the skirt
        falls away, and the boundary is the shape of the noise rather than
        something a toolkit drew.
        """
        import cairo
        cr.push_group_with_content(cairo.CONTENT_ALPHA)
        cr.set_source(pat)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_IN)
        for _ in range(power - 1):
            cr.set_source(pat)
            cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return cr.pop_group()

    @staticmethod
    def _fit_to_band(surf):
        """Compress the finished wall into WALL_FLOOR..WALL_CEIL.

        A 256-entry lookup table applied with bytes.translate -- one C pass
        over the buffer, which is the per-pixel clamp cairo cannot express and
        Python cannot afford to loop. Returns the percentiles it used so the
        caller can print them.

        ⚠ THE SCALE COMES FROM PERCENTILES, NOT FROM MIN AND MAX. The first
        cut scaled by the extremes and a single bright drip bead set the scale
        for the entire wall: the factor fell to 0.131, the texture went
        invisible, and every number still looked right. p2/p98 scale what can
        actually be seen and let the tails clamp, which is what the clamp is
        for.
        """
        data = surf.get_data()
        raw = bytes(data)
        step = 4 * 29          # subsample: ~3% of the buffer, 3 channels
        sample = raw[0::step] + raw[1::step] + raw[2::step]
        hist = [sample.count(i) for i in range(256)]
        n = len(sample)

        def pct(f):
            want, run = f * n, 0
            for v, c in enumerate(hist):
                run += c
                if run >= want:
                    return v
            return 255

        # ⚠ p10/p90, NOT p2/p98, AND THE DIFFERENCE IS THE WHOLE READ.
        # Scaling the 2nd-to-98th percentile into the band puts almost
        # every pixel near the middle of it: measured sd 4.8 inside a band
        # 24 wide, so the wall used a fifth of the contrast it was allowed
        # and looked flat. Scaling the 10th-to-90th instead lets the tails
        # clamp against the rails -- which is what the clamp is FOR -- and
        # the same picture uses the whole band it is legally given.
        lo, mid, hi = pct(0.10), pct(0.5), pct(0.90)
        up = (WALL_CEIL - WALL_GROUND) / max(1.0, hi - mid)
        dn = (WALL_GROUND - WALL_FLOOR) / max(1.0, mid - lo)
        k = min(up, dn)
        lut = bytes(min(WALL_CEIL,
                        max(WALL_FLOOR,
                            int(WALL_GROUND + (v - mid) * k + 0.5)))
                    for v in range(256))
        data[:] = raw.translate(lut)
        surf.mark_dirty()
        return lo, mid, hi, k

    def _build(self, w: int, h: int):
        import cairo
        rnd = random.Random(20260907)
        self._keep: list = []
        # RGB24, not ARGB32: the wall is opaque, and the band clamp is a byte
        # translate over the whole buffer -- an alpha channel in it would be
        # remapped too.
        surf = cairo.ImageSurface(cairo.FORMAT_RGB24, w, h)
        cr = cairo.Context(surf)

        # 1 · the render coat. Four octaves of value noise, light and dark
        #     drawn separately because an A8 mask cannot be inverted in place.
        #     Drawn around mid grey and pulled down to his ground at the end,
        #     so the octaves have room to work before the band closes on them.
        cr.set_source_rgb(0.5, 0.5, 0.5)
        cr.paint()
        for cells, amp in ((6, 0.24), (13, 0.17), (29, 0.12), (67, 0.075)):
            nh = max(2, int(cells * h / w) or 2)
            for light in (1.0, 0.0):
                cr.set_source_rgba(light, light, light, amp)
                cr.mask(self._field(rnd, max(2, cells), nh, 0, 0, w, h))

        # 2 · coursing. STRUCTURE, not a brick motif: a mortar recess and the
        #     lit top arris of each course, then most of it buried under a
        #     patchy render coat so the courses read only where the plaster
        #     has come away. You should read "wall" and never count blocks.
        bh, bw = 52, 148
        y, row = -20.0, 0
        while y < h + bh:
            x = -bw + (bw / 2 if row % 2 else 0.0)
            while x < w + bw:
                j = rnd.uniform(-2.0, 2.0)
                cr.set_source_rgba(0, 0, 0, 0.16)
                cr.rectangle(x + bw - 6 + j, y, 6, bh)
                cr.rectangle(x, y + bh - 6, bw, 6)
                cr.fill()
                cr.set_source_rgba(1, 1, 1, 0.05)
                cr.rectangle(x, y + bh - 6, bw, 1.4)
                cr.rectangle(x + bw + j, y, 1.4, bh)
                cr.fill()
                x += bw
            y += bh
            row += 1
        for cells, amp in ((5, 0.55), (11, 0.35)):
            cr.set_source_rgba(0.5, 0.5, 0.5, amp)
            cr.mask(self._field(rnd, cells, max(2, int(cells * h / w)),
                                0, 0, w, h))

        # 3 · paint. Each mass is ONE noise field clipped by a soft radial,
        #     drawn three times at rising powers: the halo is the aerosol that
        #     missed, the body is where the can was pointed.
        #     ⚠ THREE COLOURS PER WALL, NOT FIVE. Five shipped stops at low
        #     alpha average to pastel mud -- measured, and it looked it.
        palette = rnd.sample(SPRAY_SET, 3)
        masses = []
        for i in range(9):
            colour = _rgb(palette[i % 3])
            cx = rnd.uniform(-w * 0.1, w * 1.1)
            cy = rnd.uniform(-h * 0.05, h * 1.05)
            r = rnd.uniform(min(w, h) * 0.18, min(w, h) * 0.55)
            npat = self._field(rnd, 9, 9, cx - r, cy - r, 2 * r, 2 * r)
            halo = cairo.RadialGradient(cx, cy, 0, cx, cy, r)
            halo.add_color_stop_rgba(0.0, 0, 0, 0, 1.0)
            halo.add_color_stop_rgba(0.55, 0, 0, 0, 0.62)
            halo.add_color_stop_rgba(1.0, 0, 0, 0, 0.0)
            # ⚠ CLIP TO THE MASS BEFORE PUSHING THE GROUP. Measured: without
            # this, each of the nine masses pushes three alpha groups the size
            # of the WHOLE WIDGET and paints into them up to six times over --
            # about 108 full-surface paints, and it was 80% of the build. A
            # mass covers a fraction of the wall, so the group only ever needs
            # to be that fraction. Same picture, and 1920x1080 fell from 2.7 s
            # to well under a second.
            cr.save()
            cr.rectangle(cx - r, cy - r, 2 * r, 2 * r)
            cr.clip()
            for power, alpha in ((1, 0.20), (3, 0.42), (6, 0.58)):
                cr.push_group_with_content(cairo.CONTENT_ALPHA)
                cr.set_source(self._power(cr, npat, power))
                cr.paint()
                cr.set_operator(cairo.OPERATOR_IN)
                cr.set_source(halo)
                cr.paint()
                cr.set_operator(cairo.OPERATOR_OVER)
                mask = cr.pop_group()
                cr.set_source_rgba(colour[0], colour[1], colour[2], alpha)
                cr.mask(mask)
            cr.restore()
            masses.append((cx, cy, r, colour))

        # 4 · drips, hung off the mass that made them. Wet paint under
        #     gravity: fat where it left the body, thinning as it runs, a bead
        #     at the end and a lit edge because it is still glossy.
        #     ⚠ ONLY FROM A MASS WHOSE BODY IS ON THE WALL. Round 1 dripped
        #     from masses centred off-canvas and they read as scratches --
        #     a run with no paint above it is not a drip.
        for cx, cy, r, colour in masses:
            if not (0 < cx < w and -h * 0.1 < cy < h):
                continue
            for _ in range(rnd.randint(1, 3)):
                x = cx + rnd.uniform(-r * 0.45, r * 0.45)
                y0 = cy + r * rnd.uniform(0.15, 0.6)
                if not (0 < x < w) or y0 > h:
                    continue
                length = rnd.uniform(40, 170)
                wd = rnd.uniform(4.0, 11.0)
                wob = rnd.uniform(-9, 9)
                g = cairo.LinearGradient(x, y0, x + wob, y0 + length)
                g.add_color_stop_rgba(0.0, colour[0], colour[1], colour[2],
                                      0.40)
                g.add_color_stop_rgba(0.75, colour[0], colour[1], colour[2],
                                      0.22)
                g.add_color_stop_rgba(1.0, colour[0], colour[1], colour[2],
                                      0.28)
                cr.set_source(g)
                cr.move_to(x - wd / 2, y0)
                cr.curve_to(x - wd / 2 + wob, y0 + length * 0.5,
                            x - wd * 0.24 + wob, y0 + length * 0.8,
                            x - wd * 0.26 + wob, y0 + length)
                cr.line_to(x + wd * 0.26 + wob, y0 + length)
                cr.curve_to(x + wd * 0.24 + wob, y0 + length * 0.8,
                            x + wd / 2 + wob, y0 + length * 0.5,
                            x + wd / 2, y0)
                cr.close_path()
                cr.fill()
                cr.arc(x + wob, y0 + length, wd * 0.62, 0, 6.2832)
                cr.fill()
                cr.set_source_rgba(1, 1, 1, 0.09)
                cr.set_line_width(1.1)
                cr.move_to(x - wd * 0.22, y0)
                cr.curve_to(x - wd * 0.22 + wob, y0 + length * 0.5,
                            x - wd * 0.1 + wob, y0 + length * 0.8,
                            x - wd * 0.12 + wob, y0 + length * 0.94)
                cr.stroke()

        # 5 · age. Water running down the wall, modulated by noise so the
        #     streaks are not a comb; then spatter, chips and grain.
        cr.set_source_rgba(0, 0, 0, 0.30)
        cr.mask(self._field(rnd, 40, 3, 0, 0, w, h))
        for _ in range(26):
            x = rnd.uniform(0, w)
            wd = rnd.uniform(14, 96)
            g = cairo.LinearGradient(x, 0, x, h)
            g.add_color_stop_rgba(0.0, 0, 0, 0, 0.0)
            g.add_color_stop_rgba(rnd.uniform(0.25, 0.65), 0, 0, 0,
                                  rnd.uniform(0.06, 0.15))
            g.add_color_stop_rgba(1.0, 0, 0, 0, 0.0)
            cr.set_source(g)
            cr.rectangle(x - wd / 2, 0, wd, h)
            cr.fill()
        for _ in range(700):
            colour = _rgb(rnd.choice(SPRAY_SET))
            cr.set_source_rgba(colour[0], colour[1], colour[2],
                               rnd.uniform(0.05, 0.26))
            cr.arc(rnd.uniform(0, w), rnd.uniform(0, h),
                   rnd.uniform(0.4, 1.9), 0, 6.2832)
            cr.fill()
        for _ in range(150):              # chips: a dark pit, lit above it
            x, y = rnd.uniform(0, w), rnd.uniform(0, h)
            s = rnd.uniform(2.0, 7.0)
            cr.set_source_rgba(0, 0, 0, 0.22)
            cr.arc(x, y, s, 0, 6.2832)
            cr.fill()
            cr.set_source_rgba(1, 1, 1, 0.06)
            cr.arc(x, y - s * 0.35, s * 0.8, 3.34, 6.08)
            cr.fill()
        for light, a in ((1, 0.05), (0, 0.05)):
            cr.set_source_rgba(light, light, light, a)
            cr.mask(self._field(rnd, max(2, w // 2), max(2, h // 2),
                                0, 0, w, h, cairo.FILTER_NEAREST))

        # 6 · the light. From above, deeper at the floor and into the corners
        #     -- the same rule the rest of the build follows, applied to a
        #     wall rather than to a widget.
        g = cairo.LinearGradient(0, 0, 0, h)
        g.add_color_stop_rgba(0.0, 1, 1, 1, 0.05)
        g.add_color_stop_rgba(0.45, 0, 0, 0, 0.0)
        g.add_color_stop_rgba(1.0, 0, 0, 0, 0.20)
        cr.set_source(g)
        cr.paint()
        vig = cairo.RadialGradient(w / 2, h / 2, min(w, h) * 0.30,
                                   w / 2, h / 2, max(w, h) * 0.78)
        vig.add_color_stop_rgba(0, 0, 0, 0, 0.0)
        vig.add_color_stop_rgba(1, 0, 0, 0, 0.30)
        cr.set_source(vig)
        cr.paint()

        # 7 · and only now, the band. Everything above was drawn with room to
        #     move; this is what puts it where the type can live on it.
        self._band = self._fit_to_band(surf)
        self._keep = []
        return surf

    def _draw(self, _area, cr, w, h):
        if w <= 0 or h <= 0:
            return
        if self._surf is None or self._key != (w, h):
            self._surf = self._build(w, h)
            self._key = (w, h)
        cr.set_source_surface(self._surf, 0, 0)
        cr.paint()


def shop_empty(title: str, hint: str, shelf: bool = True) -> Gtk.Widget:
    """A record shop with nothing in the bins — not an Adw status page."""
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
    box.set_valign(Gtk.Align.CENTER)
    box.set_margin_top(28)
    box.set_margin_bottom(20)
    kicker = Gtk.Label(label="NO STOCK", xalign=0)
    kicker.add_css_class("hero-kicker")
    box.append(kicker)
    t = Gtk.Label(label=title, xalign=0, wrap=True)
    t.add_css_class("shop-title")
    box.append(t)
    h = Gtk.Label(label=hint, xalign=0, wrap=True)
    h.add_css_class("shop-hint")
    box.append(h)
    if shelf:
        rack = Gtk.Box(spacing=12)
        rack.add_css_class("shopshelf")
        for _ in range(5):
            sl = Sleeve(96)
            sl.set_can_target(False)
            sl.set_sensitive(False)
            rack.append(sl)
        box.append(rack)
    return box


TILE_PX = 180      # library tiles: the brief's floor, exactly
TILE_GAP = 12


def cover_button(title: str, subtitle: str, art_path: str,
                 on_click, size: int = TILE_PX) -> Gtk.Button:
    """A library tile: the cover IS the tile, bold title under it, muted
    artist under that. Hover lifts the hairline to ice (CSS `.tile`)."""
    btn = Gtk.Button()
    btn.add_css_class("tile")
    btn.set_has_frame(False)
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
    box.set_size_request(size, -1)
    sleeve = Sleeve(size)
    sleeve.set_art(art_path, f"{title} {subtitle}")
    if hasattr(sleeve, "set_can_target"):
        sleeve.set_can_target(False)
    box.append(sleeve)
    t = Gtk.Label(label=title, xalign=0)
    t.add_css_class("tilename")
    t.set_ellipsize(Pango.EllipsizeMode.END)
    t.set_max_width_chars(18)
    box.append(t)
    s = Gtk.Label(label=subtitle or " ", xalign=0)
    s.add_css_class("tilesub")
    s.set_ellipsize(Pango.EllipsizeMode.END)
    s.set_max_width_chars(20)
    box.append(s)
    btn.set_child(box)
    btn.connect("clicked", lambda *_: on_click())
    return btn


ROW_THUMB = 44


def track_row(t: Track, *, playing: bool = False, index: int | None = None,
              sub: str | None = None) -> Gtk.Box:
    """One list row: plum bar (playing only) · 44 px cover · bold title over
    muted `artist · album` · mono duration, gold only when playing.

    Every ListBox in the app builds its rows here so a queue row, a mix row
    and an album row are the same object.
    """
    box = Gtk.Box(spacing=10)
    box.set_margin_top(3)
    box.set_margin_bottom(3)
    box.set_margin_start(6)
    box.set_margin_end(10)
    hair = now_hair()
    hair.set_visible(playing)
    box.append(hair)
    if index is not None:
        num = Gtk.Label(label=f"{index:>2}")
        num.add_css_class("qnum")
        if playing:
            num.add_css_class("on")
        box.append(num)
    sl = Sleeve(ROW_THUMB, kind="thumb")
    sl.set_art(resolve_art(t), f"{t.title} {t.artist}")
    sl.set_valign(Gtk.Align.CENTER)
    if hasattr(sl, "set_can_target"):
        sl.set_can_target(False)
    box.append(sl)
    text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
    text.set_valign(Gtk.Align.CENTER)
    title = Gtk.Label(label=t.title, xalign=0)
    title.add_css_class("rowtitle")
    title.set_ellipsize(Pango.EllipsizeMode.END)
    text.append(title)
    if sub is None:
        sub = (" · ".join(p for p in (t.artist, t.album) if p)
               or "Unknown artist · Unknown album")
    sl2 = Gtk.Label(label=sub or " ", xalign=0)
    sl2.add_css_class("rowsub")
    sl2.set_ellipsize(Pango.EllipsizeMode.END)
    text.append(sl2)
    text.set_hexpand(True)
    box.append(text)
    dur = Gtk.Label(label=clock(t.duration) if t.duration else "\u2014")
    dur.add_css_class("dur")
    if playing:
        dur.add_css_class("on")
    box.append(dur)
    box._nyx_hair = hair    # type: ignore[attr-defined]
    box._nyx_lbl = title    # type: ignore[attr-defined]
    box._nyx_dur = dur      # type: ignore[attr-defined]
    return box


def row_set_playing(box: Gtk.Widget, playing: bool) -> None:
    """Flip a `track_row` between resting and playing without rebuilding."""
    hair = getattr(box, "_nyx_hair", None)
    dur = getattr(box, "_nyx_dur", None)
    if hair is not None:
        hair.set_visible(playing)
    if dur is not None:
        if playing:
            dur.add_css_class("on")
        else:
            dur.remove_css_class("on")
    parent = box.get_parent()
    if isinstance(parent, Gtk.ListBoxRow):
        if playing:
            parent.add_css_class("playing")
        else:
            parent.remove_css_class("playing")


def clear_box(box: Gtk.Box):
    child = box.get_first_child()
    while child:
        nxt = child.get_next_sibling()
        box.remove(child)
        child = nxt


class TrackFace(Gtk.DrawingArea):
    """One song as a shelf row, drawn in Cairo so a 500-row list stays cheap.

    44 px cover thumb · bold title · muted artist · album · mono duration.
    Playing: a 3 px plum bar at the left and the duration in gold. Hover
    and selection are the chip fill with a glacier hairline -- no plate.
    """

    H = 56

    def __init__(self, panel: "LibraryPanel"):
        super().__init__()
        self._panel = panel
        self._track: Track | None = None
        self._selected = False
        self._hover = False
        self.set_content_height(self.H)
        self.set_hexpand(True)
        self.set_draw_func(self._draw)
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)

    def bind(self, track: Track, selected: bool) -> None:
        self._track = track
        self._selected = bool(selected)
        bits = [track.title]
        if track.artist:
            bits.append(track.artist)
        if track.album:
            bits.append(track.album)
        bits.append(clock(track.duration))
        self.set_tooltip_text(" — ".join(bits))
        try:
            self.update_property(
                [Gtk.AccessibleProperty.LABEL], [track.label()])
        except Exception:
            pass
        self.queue_draw()

    def set_selected(self, selected: bool) -> None:
        flag = bool(selected)
        if flag == self._selected:
            return
        self._selected = flag
        self.queue_draw()

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 8 or height <= 8 or self._track is None:
            return
        t = self._track
        pad = 1.0
        row_r = 10.0
        cur = self._panel.win.engine.current
        playing = bool(cur and getattr(cur, "path", None) == t.path)

        # the row ground: nothing at rest, the chip fill on hover/selected/on
        if self._selected or self._hover or playing:
            rounded_rect(cr, pad, pad, width - 2 * pad, height - 2 * pad, row_r)
            cr.set_source_rgba(3 / 255, 7 / 255, 9 / 255, 0.34)   # PANEL_MID
            cr.fill()
        if self._selected or self._hover:
            rounded_rect(cr, pad + 0.5, pad + 0.5, width - 2 * pad - 1,
                         height - 2 * pad - 1, row_r)
            cr.set_line_width(1.0)
            cr.set_source_rgba(1.0, 1.0, 1.0, 0.12 if self._selected else 0.07)
            cr.stroke()

        # the playing mark: 3 px of plum, full row height, left edge
        x = pad + 8.0
        if playing:
            rounded_rect(cr, pad + 4.0, pad + 8.0, 3.0, height - 2 * pad - 16.0, 1.5)
            cr.set_source_rgba(*_ice_rgba(MARK_PLUM, 1.0))
            cr.fill()
        x += 6.0

        # the 44 px thumb
        th = float(ROW_THUMB)
        ty = (height - th) / 2.0
        art = resolve_art(t)
        pb = art_thumb(art) if art else None
        cr.save()
        rounded_rect(cr, x, ty, th, th, 6.0)
        cr.clip()
        if pb is not None:
            cr.save()
            cr.translate(x, ty)
            cr.scale(th / pb.get_width(), th / pb.get_height())
            Gdk.cairo_set_source_pixbuf(cr, pb, 0, 0)
            cr.paint()
            cr.restore()
        else:
            cr.set_source_rgba(2 / 255, 5 / 255, 6 / 255, 0.55)   # VOID @ .55
            cr.paint()
            ini = Sleeve._plate_initials_of(f"{t.title} {t.artist}")
            if ini:
                lo = _ice_type(cr, ini, family=FONT_MONO, px=13,
                               weight=Pango.Weight.BOLD)
                w_, h_ = lo.get_pixel_size()
                cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.9))
                cr.move_to(x + (th - w_) / 2.0, ty + (th - h_) / 2.0)
                PangoCairo.show_layout(cr, lo)
        cr.restore()
        rounded_rect(cr, x + 0.5, ty + 0.5, th - 1.0, th - 1.0, 6.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.45))
        cr.stroke()
        x += th + 12.0

        # the duration, mono, right-aligned; gold only when this row is on
        dur = clock(t.duration) if t.duration else "\u2014"
        dur_lo = _ice_type(cr, dur, family=FONT_MONO, px=11,
                           weight=Pango.Weight.BOLD if playing
                           else Pango.Weight.NORMAL)
        dw, dh = dur_lo.get_pixel_size()
        dx = width - pad - 12.0 - dw
        cr.set_source_rgba(*_ice_rgba(KICKER_GOLD if playing else GREY_TERTIARY, 1.0))
        cr.move_to(dx, (height - dh) / 2.0)
        PangoCairo.show_layout(cr, dur_lo)

        # the dupe badge, a mono chip left of the duration
        badge = ""
        if t.dupes and self._panel.win.settings["collapse_dupes"]:
            badge = f"+{len(t.dupes)}"
        badge_w = 0.0
        if badge:
            badge_lo = _ice_type(cr, badge, family=FONT_MONO, px=10,
                                 weight=Pango.Weight.BOLD)
            bw, bh = badge_lo.get_pixel_size()
            badge_w = bw + 12.0
            bx = dx - 10.0 - badge_w
            by = (height - (bh + 6.0)) / 2.0
            rounded_rect(cr, bx, by, badge_w, bh + 6.0, 5.0)
            cr.set_source_rgba(3 / 255, 7 / 255, 9 / 255, 0.34)
            cr.fill()
            rounded_rect(cr, bx + 0.5, by + 0.5, badge_w - 1, bh + 5.0, 5.0)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*_ice_rgba(ICE_SEAM, 0.45))
            cr.stroke()
            cr.set_source_rgba(*_ice_rgba(GREY_LIGHT, 1.0))
            cr.move_to(bx + 6.0, by + 3.0)
            PangoCairo.show_layout(cr, badge_lo)

        # title over artist · album
        text_w = max(40.0, dx - 12.0 - x - (badge_w + 10.0 if badge else 0.0))
        title_lo = _ice_type(cr, t.title, family=FONT_UI, px=13.5,
                             weight=Pango.Weight.BOLD, width_px=text_w)
        _tw, th_ = title_lo.get_pixel_size()
        sub = (" · ".join(p for p in (t.artist, t.album) if p)
               or "Unknown artist · Unknown album")
        sub_lo = _ice_type(cr, sub, family=FONT_UI, px=11.5,
                           weight=Pango.Weight.MEDIUM, width_px=text_w)
        _sw, sh = sub_lo.get_pixel_size()
        stack = th_ + 2.0 + sh
        ty2 = (height - stack) / 2.0
        cr.set_source_rgba(*_ice_rgba(WHITE_OFF, 1.0))
        cr.move_to(x, ty2)
        PangoCairo.show_layout(cr, title_lo)
        cr.set_source_rgba(*_ice_rgba(GREY_TERTIARY, 1.0))
        cr.move_to(x, ty2 + th_ + 2.0)
        PangoCairo.show_layout(cr, sub_lo)


class LibraryPanel(Gtk.Box):
    """The whole library, alphabetical, searchable, duplicate-collapsed."""

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        self.needle = ""
        # TRK-3819 — "all" is the whole library, "kept" is only what the tape
        # wrote under KEEPS_DIR. Read by _filter_func, set from the rail.
        self.scope = "all"
        self.set_margin_start(20)
        self.set_margin_end(14)
        self.set_margin_top(10)
        self.set_margin_bottom(8)

        self.status = Gtk.Label(xalign=1)
        self.status.add_css_class("statusline")
        self.head = shelf_head("Library", "All Songs", self.status)
        self.append(self.head)
        self._head_title = self.head.get_last_child().get_first_child()

        bar = Gtk.Box(spacing=6)
        self.search = Gtk.SearchEntry()
        self.search.add_css_class("libsearch")
        self.search.set_placeholder_text("Search title, artist, album, genre…")
        self.search.set_hexpand(True)
        self.search.connect("search-changed", self._on_search)
        bar.append(self.search)

        self.sort_dd = Gtk.DropDown.new_from_strings(
            ["Title A→Z", "Artist A→Z", "Album A→Z", "Longest", "Shortest"])
        # TRK-3819 — artist → album → track number → title is how a music
        # library is ordered everywhere else, and it is still alphabetical:
        # it alphabetises by artist first, so an album arrives as an album
        # instead of scattered across the letters. Set BEFORE the notify
        # handler is connected — _resort() touches self.sorter, which does
        # not exist yet at this point in __init__.
        self.sort_dd.set_selected(1)
        self.sort_dd.set_tooltip_text("Sort order")
        self.sort_dd.add_css_class("bar")
        self.sort_dd.connect("notify::selected", lambda *_: self._resort())
        bar.append(self.sort_dd)

        self.collapse = Gtk.ToggleButton(label="Dupes")
        self.collapse.add_css_class("viewtab")
        self.collapse.set_active(bool(win.settings["collapse_dupes"]))
        self.collapse.set_tooltip_text(
            "Show one row per recording. Nothing is deleted.")
        self.collapse.connect("toggled", self._on_collapse)
        bar.append(self.collapse)

        rescan = Gtk.Button(label="Rescan")
        rescan.add_css_class("bar")
        rescan.connect("clicked", lambda *_: win.rescan())
        bar.append(rescan)

        folders = Gtk.Button(label="Folders…")
        folders.add_css_class("bar")
        folders.connect("clicked", lambda *_: win.choose_folder())
        bar.append(folders)
        self.append(bar)

        self.store = Gio.ListStore(item_type=Track)
        self.filter = Gtk.CustomFilter.new(self._filter_func)
        fm = Gtk.FilterListModel(model=self.store, filter=self.filter)
        self.sorter = Gtk.CustomSorter.new(self._sort_func)
        sm = Gtk.SortListModel(model=fm, sorter=self.sorter)
        self.selection = Gtk.MultiSelection(model=sm)

        factory = Gtk.SignalListItemFactory()
        factory.connect("setup", self._face_setup)
        factory.connect("bind", self._face_bind)
        self.view = Gtk.ListView(model=self.selection, factory=factory)
        self.view.add_css_class("trackbin")
        self.view.set_vexpand(True)
        self.view.connect("activate", self._on_activate)
        sw = Gtk.ScrolledWindow()
        sw.set_child(self.view)
        sw.set_vexpand(True)
        self.lib_sw = sw
        self.append(sw)

        self.empty_host = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        self.empty_host.set_vexpand(True)
        self.empty_host.set_visible(False)
        self.append(self.empty_host)

        act = Gtk.Box(spacing=6)
        play = Gtk.Button(label="Play selection")
        play.add_css_class("bar")
        play.add_css_class("cta")
        play.connect("clicked", lambda *_: self._play_selected())
        act.append(play)
        nxt = Gtk.Button(label="Play next")
        nxt.add_css_class("bar")
        nxt.connect("clicked", lambda *_: self._play_next())
        act.append(nxt)
        qadd = Gtk.Button(label="Queue")
        qadd.add_css_class("bar")
        qadd.set_tooltip_text("Add the selection to the queue")
        qadd.connect("clicked", lambda *_: self._add_queue())
        act.append(qadd)
        love = Gtk.Button(label="Love")
        love.add_css_class("bar")
        love.connect("clicked", lambda *_: self._love_selected())
        act.append(love)
        queue = Gtk.Button(label="To mix…")
        queue.add_css_class("bar")
        queue.set_tooltip_text("Add the selection to a mix")
        queue.connect("clicked", lambda *_: win.add_selection_to_mix(
            self.selected_tracks()))
        act.append(queue)
        playall = Gtk.Button(label="Play all")
        playall.add_css_class("bar")
        playall.connect("clicked", lambda *_: self._play_all())
        act.append(playall)
        self.append(act)

    def _face_setup(self, _f, list_item):
        face = TrackFace(self)
        list_item.set_child(face)
        list_item.connect(
            "notify::selected",
            lambda li, _ps, f=face: f.set_selected(li.get_selected()))

    def _face_bind(self, _f, list_item):
        face = list_item.get_child()
        track = list_item.get_item()
        if isinstance(face, TrackFace) and isinstance(track, Track):
            face.bind(track, bool(list_item.get_selected()))

    def _filter_func(self, track) -> bool:
        # TRK-3819 — scope is ANDed in ahead of the search text so the Kept
        # rail row reuses this list, its sorter and its search box.
        if self.scope == "kept" and not track.kept:
            return False
        return track.matches(self.needle) if self.needle else True

    def _sort_func(self, a, b, _data=None) -> int:
        mode = self.sort_dd.get_selected() if hasattr(self, "sort_dd") else 0
        if mode == 1:
            ka = (a.k_artist, a.k_album, a.track_no, a.k_title)
            kb = (b.k_artist, b.k_album, b.track_no, b.k_title)
        elif mode == 2:
            ka = (a.k_album, a.track_no, a.k_title)
            kb = (b.k_album, b.track_no, b.k_title)
        elif mode == 3:
            ka, kb = (-a.duration, a.k_title), (-b.duration, b.k_title)
        elif mode == 4:
            ka, kb = (a.duration, a.k_title), (b.duration, b.k_title)
        else:
            ka, kb = (a.k_title, a.k_artist), (b.k_title, b.k_artist)
        return -1 if ka < kb else (1 if ka > kb else 0)

    def _resort(self):
        self.sorter.changed(Gtk.SorterChange.DIFFERENT)

    def _on_search(self, entry):
        self.needle = entry.get_text().strip().casefold()
        self.filter.changed(Gtk.FilterChange.DIFFERENT)
        self._update_status()
        self._update_empty()

    def set_scope(self, scope: str):
        """Show the whole library, or only what the tape kept. TRK-3819."""
        scope = "kept" if scope == "kept" else "all"
        if scope == self.scope:
            return
        self.scope = scope
        try:
            self._head_title.set_text("Kept Tapes" if scope == "kept" else "All Songs")
        except Exception:
            pass
        self.filter.changed(Gtk.FilterChange.DIFFERENT)
        self._update_status()
        self._update_empty()

    def _update_empty(self):
        """Swap the list for the empty state — and pick the true one.

        TRK-3819: an empty library and an empty Kept shelf are different
        facts with different fixes, so they do not share a sentence. A
        search that matched nothing is neither, and keeps the list.
        """
        if self.scope == "kept":
            empty = (not self.needle
                     and self.selection.get_model().get_n_items() == 0)
            title = "Nothing kept yet"
            hint = ("Keeps land in ~/Music/NYXUS Keeps while the tape is "
                    "armed. Arm it, play a song through, and it shows up "
                    "here with its cover and its lyrics.")
        else:
            empty = self.store.get_n_items() == 0
            title = "The bins are empty"
            hint = "Drop records on this window, or Folders… on the rail."
        if empty:
            clear_box(self.empty_host)
            self.empty_host.append(shop_empty(title, hint))
            self.empty_host.set_visible(True)
            self.lib_sw.set_visible(False)
        else:
            self.empty_host.set_visible(False)
            self.lib_sw.set_visible(True)

    def _on_collapse(self, btn):
        self.win.settings["collapse_dupes"] = btn.get_active()
        self.win.refresh_library_view()

    def reload(self, tracks: list[Track]):
        self.store.remove_all()
        for t in tracks:
            self.store.append(t)
        self._update_status()
        self._update_empty()

    def mark_playing(self):
        """Repaint visible ice plates so the playing ring follows the engine."""
        def walk(widget: Gtk.Widget):
            if isinstance(widget, TrackFace):
                widget.queue_draw()
            child = widget.get_first_child()
            while child:
                walk(child)
                child = child.get_next_sibling()
        walk(self.view)

    def _update_status(self):
        model = self.selection.get_model()
        shown = model.get_n_items()
        total = len(self.win.library.tracks)
        dupes = sum(len(g) - 1 for g in self.win.library.dupe_groups)
        bits = [f"{shown} shown", f"{total} in library"]
        if dupes:
            bits.append(plural(dupes, "duplicate file"))
        self.status.set_text("  ·  ".join(bits))

    # ── selection ─────────────────────────────────────────────────────
    def selected_tracks(self) -> list[Track]:
        model = self.selection.get_model()
        out = []
        bitset = self.selection.get_selection()
        for i in range(bitset.get_size()):
            idx = bitset.get_nth(i)
            item = model.get_item(idx)
            if item:
                out.append(item)
        return out

    def all_tracks(self) -> list[Track]:
        model = self.selection.get_model()
        return [model.get_item(i) for i in range(model.get_n_items())]

    def _on_activate(self, _view, position):
        tracks = self.all_tracks()
        if 0 <= position < len(tracks):
            self.win.play_tracks(tracks, position)

    def _play_selected(self):
        sel = self.selected_tracks()
        if sel:
            self.win.play_tracks(sel, 0)
        else:
            self._play_all()

    def _play_all(self):
        tracks = self.all_tracks()
        if tracks:
            self.win.play_tracks(tracks, 0)

    def _play_next(self):
        sel = self.selected_tracks()
        if not sel:
            self.win.toast("Select a track first")
            return
        self.win.engine.play_next(sel[0])
        self.win.toast(f"Playing next: {sel[0].title}")
        self.win.p_queue.reload()

    def _add_queue(self):
        sel = self.selected_tracks()
        if not sel:
            self.win.toast("Select a track first")
            return
        self.win.engine.enqueue(sel)
        self.win.toast(f"Queued {plural(len(sel), 'track')}")
        self.win.p_queue.reload()

    def _love_selected(self):
        sel = self.selected_tracks()
        if not sel:
            self.win.toast("Select a track first")
            return
        for t in sel:
            self.win.toggle_love(t)
        self.win.toast("Loved list updated")


class MixesPanel(Gtk.Box):
    """Build a mix, save it, play it.

    Left: your mixes. Right: what is in the selected one, in the order it
    will play, with the controls to change that order.
    """

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        self.mixes = Mixes()
        self.current: str | None = None
        self.items: list[Track] = []
        self.set_margin_start(20)
        self.set_margin_end(14)
        self.set_margin_top(10)
        self.set_margin_bottom(8)

        split = Gtk.Box(spacing=12)
        split.set_vexpand(True)

        # ── left: the mixes ────────────────────────────────────────
        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        left.set_size_request(200, -1)
        left.append(section("Your mixes"))
        self.list = Gtk.ListBox()
        self.list.add_css_class("tracklist")
        self.list.connect("row-selected", self._on_select)
        lsw = Gtk.ScrolledWindow()
        lsw.add_css_class("glasspane")
        lsw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        lsw.set_child(self.list)
        lsw.set_vexpand(True)
        left.append(lsw)
        row = Gtk.Box(spacing=6)
        newb = Gtk.Button(label="New mix")
        newb.add_css_class("bar")
        newb.add_css_class("cta")
        newb.connect("clicked", lambda *_: self._new_mix())
        row.append(newb)
        ren = Gtk.Button(label="Rename")
        ren.add_css_class("bar")
        ren.connect("clicked", lambda *_: self._rename_mix())
        row.append(ren)
        dele = Gtk.Button(label="Delete")
        dele.add_css_class("bar")
        dele.add_css_class("danger")
        dele.connect("clicked", lambda *_: self._delete_mix())
        row.append(dele)
        left.append(row)
        split.append(left)

        # ── right: the tracks ──────────────────────────────────────
        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        right.set_hexpand(True)
        self.head = Gtk.Label(xalign=0)
        self.head.add_css_class("graffiti")
        self.head.set_ellipsize(Pango.EllipsizeMode.END)
        right.append(self.head)
        self.tracks_box = Gtk.ListBox()
        self.tracks_box.add_css_class("tracklist")
        self.tracks_box.connect("row-activated", self._on_row_activated)
        rsw = Gtk.ScrolledWindow()
        rsw.add_css_class("glasspane")
        rsw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        rsw.set_child(self.tracks_box)
        rsw.set_vexpand(True)
        right.append(rsw)

        act = Gtk.Box(spacing=6)
        play = Gtk.Button(label="Play mix")
        play.add_css_class("bar")
        play.add_css_class("cta")
        play.connect("clicked", lambda *_: self._play())
        act.append(play)
        up = Gtk.Button(label="↑")
        up.add_css_class("bar")
        up.set_tooltip_text("Move selected track up")
        up.connect("clicked", lambda *_: self._move(-1))
        act.append(up)
        down = Gtk.Button(label="↓")
        down.add_css_class("bar")
        down.set_tooltip_text("Move selected track down")
        down.connect("clicked", lambda *_: self._move(1))
        act.append(down)
        rm = Gtk.Button(label="Remove")
        rm.add_css_class("bar")
        rm.connect("clicked", lambda *_: self._remove())
        act.append(rm)
        shuf = Gtk.Button(label="Shuffle")
        shuf.add_css_class("bar")
        shuf.set_tooltip_text("Permanently reorder this mix at random")
        shuf.connect("clicked", lambda *_: self._shuffle())
        act.append(shuf)
        self.info = Gtk.Label(xalign=1)
        self.info.add_css_class("statusline")
        self.info.set_hexpand(True)
        self.info.set_ellipsize(Pango.EllipsizeMode.END)
        act.append(self.info)
        right.append(act)
        split.append(right)
        self.append(split)

        self.reload_mixes()

    # ── mixes list ────────────────────────────────────────────────────
    def reload_mixes(self, select: str | None = None):
        child = self.list.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.list.remove(child)
            child = nxt
        names = self.mixes.names()
        for name in names:
            row = Gtk.ListBoxRow()
            lbl = Gtk.Label(label=name, xalign=0)
            lbl.add_css_class("rowtitle")
            lbl.set_margin_top(8)
            lbl.set_margin_bottom(8)
            lbl.set_margin_start(12)
            lbl.set_ellipsize(Pango.EllipsizeMode.END)
            row.set_child(lbl)
            row.mix_name = name          # type: ignore[attr-defined]
            self.list.append(row)
        if not names:
            self.head.set_text("No mixes yet — make one")
            self.current = None
            self.items = []
            self._reload_tracks()
            return
        target = select or self.current or names[0]
        index = next((i for i, n in enumerate(names) if n == target), 0)
        self.list.select_row(self.list.get_row_at_index(index))
        # Always reload the contents, even when the selected row did not
        # change. This panel is built before the library scan finishes, so
        # its first load resolved every path against an EMPTY library and
        # fell through to the filename fallback — the mix listed
        # "01 Nebula Drift / Unknown artist / 0:00" for a track the library
        # knew everything about. `row-selected` does not fire when the
        # selection is already where you are putting it, so relying on it
        # to refresh meant the stale rows survived the scan completing.
        self.current = names[index]
        self._load_current()

    def _on_select(self, _box, row):
        if row is None:
            return
        self.current = getattr(row, "mix_name", None)
        self._load_current()

    def _load_current(self):
        if not self.current:
            return
        paths = self.mixes.load(self.current)
        by_path = {t.path: t for t in self.win.library.tracks}
        items = []
        for p in paths:
            t = by_path.get(p)
            if t is None and os.path.exists(p):
                # A track that is on disk but not in a scanned folder still
                # plays — a mix is allowed to reach outside the library.
                t = Track(p, {"title": Path(p).stem})
            if t is not None:
                items.append(t)
        self.items = items
        self.head.set_text(self.current)
        self._reload_tracks()
        # A mix may legitimately point outside every scanned folder, so
        # those entries have no library row to borrow tags from. Read them
        # directly rather than showing the user a filename.
        self.win.library.enrich_async(
            items, lambda _t: self._reload_tracks())

    def _reload_tracks(self):
        child = self.tracks_box.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.tracks_box.remove(child)
            child = nxt
        total = 0.0
        cur = self.win.engine.current
        for i, t in enumerate(self.items):
            total += t.duration
            row = Gtk.ListBoxRow()
            playing = bool(cur and cur.path == t.path)
            row.set_child(track_row(t, playing=playing, index=i + 1))
            if playing:
                row.add_css_class("playing")
            self.tracks_box.append(row)
        self.info.set_text(
            f"{plural(len(self.items), 'track')}  ·  {clock(total)}" if self.items
            else "empty — add tracks from the Library")

    # ── actions ───────────────────────────────────────────────────────
    def _selected_index(self) -> int:
        row = self.tracks_box.get_selected_row()
        return row.get_index() if row else -1

    def _persist(self):
        if self.current:
            self.mixes.save(self.current, self.items)

    def _on_row_activated(self, _box, row):
        idx = row.get_index()
        if 0 <= idx < len(self.items):
            self.win.play_tracks(self.items, idx)

    def _play(self):
        if self.items:
            self.win.play_tracks(self.items, 0)

    def _move(self, delta: int):
        i = self._selected_index()
        j = i + delta
        if i < 0 or not (0 <= j < len(self.items)):
            return
        self.items[i], self.items[j] = self.items[j], self.items[i]
        self._persist()
        self._reload_tracks()
        self.tracks_box.select_row(self.tracks_box.get_row_at_index(j))

    def _remove(self):
        i = self._selected_index()
        if 0 <= i < len(self.items):
            self.items.pop(i)
            self._persist()
            self._reload_tracks()

    def _shuffle(self):
        import random
        random.shuffle(self.items)
        self._persist()
        self._reload_tracks()

    def add_tracks(self, tracks: list[Track], mix_name: str):
        existing = self.mixes.load(mix_name)
        by_path = {t.path: t for t in self.win.library.tracks}
        items = [by_path[p] for p in existing if p in by_path]
        have_paths = {t.path for t in items}
        for t in tracks:
            if t.path not in have_paths:
                items.append(t)
                have_paths.add(t.path)
        self.mixes.save(mix_name, items)
        self.reload_mixes(select=mix_name)
        self._load_current()

    def _new_mix(self):
        self.win.ask_text("New mix", "Name this mix", "My mix",
                          lambda name: self._create(name))

    def _create(self, name: str):
        if not name.strip():
            return
        self.mixes.save(name.strip(), [])
        self.reload_mixes(select=name.strip())

    def _rename_mix(self):
        if not self.current:
            return
        old = self.current
        self.win.ask_text("Rename mix", "New name", old,
                          lambda new: self._do_rename(old, new))

    def _do_rename(self, old: str, new: str):
        if not new.strip() or new.strip() == old:
            return
        self.mixes.rename(old, new.strip())
        self.current = new.strip()
        self.reload_mixes(select=self.current)

    def _delete_mix(self):
        if not self.current:
            return
        name = self.current
        self.win.confirm(
            f"Delete the mix “{name}”?",
            "The mix file is removed. The music files are not touched.",
            "Delete", lambda: self._do_delete(name))

    def _do_delete(self, name: str):
        self.mixes.delete(name)
        self.current = None
        self.reload_mixes()


def page_margins(widget: Gtk.Widget) -> None:
    """The inset every list page shares."""
    widget.set_margin_start(20)
    widget.set_margin_end(14)
    widget.set_margin_top(10)
    widget.set_margin_bottom(8)


class MixerPanel(Gtk.Box):
    """The system mixer and the equaliser, on one page.

    Refreshed only while visible — polling `pactl` every two seconds behind
    a hidden page is exactly the kind of thing that made the old lock
    screen unusable (two labels spawning subprocesses at 50 ms starved the
    event loop and the password field stopped accepting input).
    """

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.win = win
        page_margins(self)
        self.mixer = SystemMixer()
        self._timer = 0
        self._syncing = False

        sw = Gtk.ScrolledWindow()
        sw.set_vexpand(True)
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        body.set_margin_end(6)
        sw.set_child(body)

        # The three blocks are built here and APPENDED at the bottom of this
        # method, in a different order from the one they are constructed in.
        # Photographed on real hardware, this machine reports eleven sinks —
        # every HDMI and DisplayPort output the GPU can name, plugged in or
        # not — and with Output first the equaliser started two screens
        # below the fold. The page is ordered by what you came here to do:
        # the EQ is this app's own, the per-app sliders are the mixer people
        # actually want, and picking an output device is the rarest of the
        # three (and is also in Settings' SoundPage).
        self.out_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.out_card.add_css_class("card")
        self.streams_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                    spacing=8)
        self.streams_card.add_css_class("card")

        # ── equaliser ──────────────────────────────────────────────
        eq_card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        eq_card.add_css_class("card")

        head = Gtk.Box(spacing=8)
        self.eq_toggle = Gtk.Switch()
        self.eq_toggle.set_active(bool(win.settings["eq_enabled"]))
        # notify::active, not state-set: a state-set handler that returns
        # True (or raises) eats the default handler and the switch snaps
        # back, so the engine never sees enabled=True.
        self.eq_toggle.connect("notify::active", self._on_eq_enabled)
        head.append(self.eq_toggle)
        lbl = Gtk.Label(label="Equaliser", xalign=0)
        lbl.add_css_class("rowtitle")
        lbl.set_hexpand(True)
        head.append(lbl)
        names = list(EQ_PRESETS.keys())
        self.preset_dd = Gtk.DropDown.new_from_strings(names)
        try:
            self.preset_dd.set_selected(names.index(win.settings["eq_preset"]))
        except ValueError:
            self.preset_dd.set_selected(0)
        self.preset_dd.connect("notify::selected", self._on_preset)
        head.append(self.preset_dd)
        # Labelled "Reset", not "Flat": the dropdown beside it already shows
        # the current preset, so when that preset was Flat the header read
        # "Flat  Flat" and neither one told you which was the button.
        reset = Gtk.Button(label="Reset")
        reset.add_css_class("ghost")
        reset.set_tooltip_text("Set every band back to 0 dB")
        reset.connect("clicked", lambda *_: self._apply_preset("Flat"))
        head.append(reset)
        eq_card.append(head)
        self.eq_status = Gtk.Label(xalign=0, wrap=True)
        self.eq_status.add_css_class("emptynote")
        self.eq_status.set_visible(False)
        eq_card.append(self.eq_status)

        bands = Gtk.Box(spacing=4)
        bands.set_homogeneous(True)
        self.sliders: list[Gtk.Scale] = []
        self.band_vals: list[Gtk.Label] = []
        stored = list(win.settings["eq_bands"])
        for i, label in enumerate(EQ_LABELS):
            col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            val = Gtk.Label(label=f"{stored[i]:+.0f}")
            val.add_css_class("eqvalue")
            col.append(val)
            sc = Gtk.Scale.new_with_range(Gtk.Orientation.VERTICAL, -12, 12, 0.5)
            sc.set_inverted(True)
            sc.set_draw_value(False)
            sc.set_value(stored[i])
            sc.set_size_request(-1, 130)
            sc.connect("value-changed", self._on_band, i)
            col.append(sc)
            name = Gtk.Label(label=label)
            name.add_css_class("eqband")
            col.append(name)
            bands.append(col)
            self.sliders.append(sc)
            self.band_vals.append(val)
        eq_card.append(bands)

        note = Gtk.Label(
            label="The equaliser runs inside this player's audio path, so it "
                  "changes what you hear now. It does not touch the system "
                  "EQ (EasyEffects) or any other app.",
            xalign=0, wrap=True)
        note.add_css_class("rowsub")
        eq_card.append(note)

        body.append(section("Equaliser"))
        body.append(eq_card)
        body.append(section("This output"))
        body.append(self.out_card)
        apps_note = Gtk.Label(
            label="Per-app mixers belong in Settings → Sound. Folded here "
                  "so the equaliser stays the point of Tone.",
            xalign=0, wrap=True)
        apps_note.add_css_class("rowsub")
        body.append(apps_note)
        self.apps_exp = Gtk.Expander(label="Other apps on this output")
        self.apps_exp.set_expanded(False)
        self.apps_exp.set_child(self.streams_card)
        self.apps_exp.connect("notify::expanded", lambda *_: self.refresh())
        body.append(self.apps_exp)

        self.append(sw)
        self._refresh_eq_status()

        if not self.mixer.backend:
            warn = Gtk.Label(
                label="pactl and wpctl are both missing — device and "
                      "per-app volume are unavailable. The equaliser and the "
                      "player's own volume still work.",
                xalign=0, wrap=True)
            warn.add_css_class("emptynote")
            self.out_card.append(warn)

    # ── visibility-gated polling ──────────────────────────────────────
    def start(self):
        self._refresh_eq_status()
        if self._timer or not self.mixer.backend:
            self.refresh()
            return
        self.refresh()
        self._timer = GLib.timeout_add_seconds(2, self._tick)

    def stop(self):
        if self._timer:
            GLib.source_remove(self._timer)
            self._timer = 0

    def _tick(self):
        self.refresh()
        return True

    def refresh(self):
        if not self.mixer.backend:
            return
        self._syncing = True
        try:
            self._rebuild(self.out_card, self._sink_rows())
            if getattr(self, "apps_exp", None) is None or self.apps_exp.get_expanded():
                self._rebuild(self.streams_card, self._stream_rows())
        finally:
            self._syncing = False

    @staticmethod
    def _rebuild(container: Gtk.Box, rows: list[Gtk.Widget]):
        child = container.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            container.remove(child)
            child = nxt
        if not rows:
            empty = Gtk.Label(label="nothing here right now", xalign=0)
            empty.add_css_class("emptynote")
            container.append(empty)
            return
        for r in rows:
            container.append(r)

    def _slider_row(self, title: str, subtitle: str, percent: int,
                    muted: bool, on_vol, on_mute,
                    extra: Gtk.Widget | None = None) -> Gtk.Box:
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        head = Gtk.Box(spacing=8)
        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        t = Gtk.Label(label=title, xalign=0)
        t.add_css_class("rowtitle")
        t.set_ellipsize(Pango.EllipsizeMode.END)
        text.append(t)
        if subtitle:
            s = Gtk.Label(label=subtitle, xalign=0)
            s.add_css_class("rowsub")
            s.set_ellipsize(Pango.EllipsizeMode.END)
            text.append(s)
        text.set_hexpand(True)
        head.append(text)
        if extra is not None:
            head.append(extra)
        mute = Gtk.ToggleButton(label=GLYPH_MUTE if muted else GLYPH_VOL)
        mute.add_css_class("transport")
        mute.set_active(muted)
        mute.set_tooltip_text("Mute")
        mute.connect("toggled", lambda b: (not self._syncing) and on_mute(b.get_active()))
        head.append(mute)
        pct = Gtk.Label(label=f"{percent}%")
        pct.add_css_class("np-time")
        head.append(pct)
        box.append(head)
        sc = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL, 0, 150, 1)
        sc.set_draw_value(False)
        sc.set_value(percent)
        sc.connect("value-changed", lambda s: (not self._syncing) and (
            on_vol(int(s.get_value())), pct.set_text(f"{int(s.get_value())}%")))
        box.append(sc)
        return box

    def _sink_rows(self) -> list[Gtk.Widget]:
        rows = []
        for s in self.mixer.sinks():
            pick = Gtk.CheckButton(label="Default")
            pick.set_active(bool(s.get("default")))
            pick.set_tooltip_text("Send audio to this device")
            pick.connect(
                "toggled",
                lambda b, name=s["name"]: (not self._syncing) and b.get_active()
                and self.mixer.set_default_sink(name))
            rows.append(self._slider_row(
                s["desc"] or s["name"], s["name"], s["volume"], s["mute"],
                lambda v, i=s["index"]: self.mixer.set_sink_volume(i, v),
                lambda m, i=s["index"]: self.mixer.set_sink_mute(i, m),
                extra=pick))
        return rows

    def _stream_rows(self) -> list[Gtk.Widget]:
        rows = []
        for st in self.mixer.streams():
            rows.append(self._slider_row(
                st["app"] or "Application", st["media"], st["volume"],
                st["mute"],
                lambda v, i=st["index"]: self.mixer.set_stream_volume(i, v),
                lambda m, i=st["index"]: self.mixer.set_stream_mute(i, m)))
        return rows

    # ── EQ ────────────────────────────────────────────────────────────
    def _bands(self) -> list[float]:
        return [s.get_value() for s in self.sliders]

    def _refresh_eq_status(self):
        err = (getattr(self.win.engine, "eq_error", None) or "").strip()
        self.eq_status.set_text(err)
        self.eq_status.set_visible(bool(err))

    def _set_eq_enabled(self, on: bool):
        on = bool(on)
        self.win.settings["eq_enabled"] = on
        if self.eq_toggle.get_active() == on:
            return
        self._syncing = True
        try:
            self.eq_toggle.set_active(on)
        finally:
            self._syncing = False

    def _on_band(self, scale, index):
        self.band_vals[index].set_text(f"{scale.get_value():+.0f}")
        if self._syncing:
            return
        bands = self._bands()
        self.win.settings["eq_bands"] = bands
        # A drag with the switch off used to write the sliders and then
        # apply_eq(..., False), which zeroed the engine — the band moved,
        # the sound did not. Turning the equaliser on is the audible path.
        self._set_eq_enabled(True)
        self.win.engine.apply_eq(bands, True)
        self._refresh_eq_status()

    def _on_eq_enabled(self, sw, _pspec=None):
        if self._syncing:
            return
        state = bool(sw.get_active())
        self.win.settings["eq_enabled"] = state
        self.win.engine.apply_eq(self._bands(), state)
        self._refresh_eq_status()

    def _on_preset(self, dd, _p):
        names = list(EQ_PRESETS.keys())
        idx = int(dd.get_selected())
        if 0 <= idx < len(names):
            self._apply_preset(names[idx], from_dropdown=True)

    def _apply_preset(self, name: str, from_dropdown: bool = False):
        vals = EQ_PRESETS.get(name)
        if not vals:
            return
        # Non-Flat modes turn the equaliser on so the curve actually
        # reaches the stream. Flat / Reset only writes 0 dB.
        enable = name != "Flat" or bool(self.win.settings["eq_enabled"])
        self._syncing = True
        try:
            for i, v in enumerate(vals):
                self.sliders[i].set_value(v)
                self.band_vals[i].set_text(f"{v:+.0f}")
            if enable and not self.eq_toggle.get_active():
                self.eq_toggle.set_active(True)
            if not from_dropdown:
                names = list(EQ_PRESETS.keys())
                try:
                    self.preset_dd.set_selected(names.index(name))
                except ValueError:
                    pass
        finally:
            self._syncing = False
        self.win.settings["eq_preset"] = name
        self.win.settings["eq_bands"] = list(vals)
        self.win.settings["eq_enabled"] = bool(self.eq_toggle.get_active())
        self.win.engine.apply_eq(list(vals), bool(self.win.settings["eq_enabled"]))
        self._refresh_eq_status()


class DuplicatesPanel(Gtk.Box):
    """Every group of duplicate files, and the only place anything is
    removed — through the trash, after a confirmation that names the
    files."""

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        page_margins(self)

        head = Gtk.Box(spacing=8)
        self.summary = Gtk.Label(xalign=0)
        self.summary.add_css_class("graffiti")
        self.summary.set_hexpand(True)
        head.append(self.summary)
        trash_all = Gtk.Button(label="Trash every extra copy…")
        trash_all.add_css_class("bar")
        trash_all.add_css_class("danger")
        trash_all.connect("clicked", lambda *_: self._trash_all())
        head.append(trash_all)
        self.append(head)

        note = Gtk.Label(
            label="A scan never deletes anything. These are the extra copies "
                  "the library hides; the copy it keeps is the highest "
                  "bitrate, then the largest file, then the shortest path. "
                  "Removal moves files to the trash, so it is undoable.",
            xalign=0, wrap=True)
        note.add_css_class("rowsub")
        self.append(note)

        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        sw = Gtk.ScrolledWindow()
        sw.set_child(self.box)
        sw.set_vexpand(True)
        self.append(sw)

    def reload(self):
        child = self.box.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.box.remove(child)
            child = nxt

        groups = self.win.library.dupe_groups
        extra = sum(len(g) - 1 for g in groups)
        wasted = sum(sum(t.size for t in g[1:]) for g in groups)
        self.summary.set_text(
            f"{plural(len(groups), 'duplicated recording')} · "
            f"{plural(extra, 'extra file')} · "
            f"{wasted / (1024 * 1024):.1f} MB"
            if groups else "No duplicates found.")
        if not groups:
            empty = Gtk.Label(
                label="Nothing is duplicated in your library.", xalign=0)
            empty.add_css_class("emptynote")
            self.box.append(empty)
            return

        for group in groups:
            card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            card.add_css_class("card")
            title = Gtk.Label(label=group[0].label(), xalign=0)
            title.add_css_class("title")
            title.set_ellipsize(Pango.EllipsizeMode.END)
            card.append(title)
            for i, t in enumerate(group):
                row = Gtk.Box(spacing=8)
                tag = Gtk.Label(label="KEEP" if i == 0 else "EXTRA")
                tag.add_css_class("chip")
                if i == 0:
                    tag.add_css_class("done")
                row.append(tag)
                path = Gtk.Label(label=t.path, xalign=0)
                path.add_css_class("rowsub")
                path.set_ellipsize(Pango.EllipsizeMode.MIDDLE)
                path.set_hexpand(True)
                path.set_tooltip_text(t.path)
                row.append(path)
                meta = Gtk.Label(
                    label=f"{t.size / (1024 * 1024):.1f} MB"
                          + (f" · {t.bitrate // 1000} kbps" if t.bitrate else ""))
                meta.add_css_class("np-time")
                row.append(meta)
                if i > 0:
                    btn = Gtk.Button(label="Trash")
                    btn.add_css_class("danger")
                    btn.connect("clicked",
                                lambda _b, p=t.path: self._trash_one(p))
                    row.append(btn)
                card.append(row)
            keep_btn = Gtk.Button(label="Trash the " + plural(len(group) - 1, "extra copy",
                                                        "extra copies"))
            keep_btn.add_css_class("ghost")
            keep_btn.connect(
                "clicked",
                lambda _b, g=group: self._confirm_trash([t.path for t in g[1:]]))
            card.append(keep_btn)
            self.box.append(card)

    def _trash_one(self, path: str):
        self._confirm_trash([path])

    def _trash_all(self):
        paths = [t.path for g in self.win.library.dupe_groups for t in g[1:]]
        self._confirm_trash(paths)

    def _confirm_trash(self, paths: list[str]):
        if not paths:
            return
        preview = "\n".join(paths[:8])
        if len(paths) > 8:
            preview += f"\n… and {len(paths) - 8} more"
        self.win.confirm(
            f"Move {plural(len(paths), 'file')} to the trash?",
            preview, "Move to trash", lambda: self._do_trash(paths))

    def _do_trash(self, paths: list[str]):
        moved, failed = 0, 0
        for p in paths:
            try:
                # Gio.File.trash, never unlink: this has to be undoable.
                if Gio.File.new_for_path(p).trash(None):
                    moved += 1
                else:
                    failed += 1
            except Exception:
                failed += 1
        self.win.toast(
            f"Moved {plural(moved, 'file')} to the trash"
            + (f", {failed} could not be moved" if failed else ""))
        self.win.rescan()


# ═══════════════════════════════════════════════════════════════════════
#  Home / album / queue
# ═══════════════════════════════════════════════════════════════════════

def shelf_head(kicker: str, title: str, trailing: Gtk.Widget | None = None) -> Gtk.Box:
    """A section header: mono kicker in gold over a graffiti title in ice.
    The graffiti face appears here and nowhere else."""
    col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
    k = Gtk.Label(label=kicker.upper(), xalign=0)
    k.add_css_class("hero-kicker")
    col.append(k)
    row = Gtk.Box(spacing=12)
    t = Gtk.Label(label=title, xalign=0)
    t.add_css_class("graffiti")
    t.set_hexpand(True)
    row.append(t)
    if trailing is not None:
        trailing.set_valign(Gtk.Align.END)
        row.append(trailing)
    col.append(row)
    col.set_margin_top(6)
    return col


def tile_flow(max_per_line: int = 8) -> Gtk.FlowBox:
    flow = Gtk.FlowBox()
    flow.set_max_children_per_line(max_per_line)
    flow.set_min_children_per_line(2)
    flow.set_selection_mode(Gtk.SelectionMode.NONE)
    flow.set_homogeneous(True)
    flow.set_column_spacing(TILE_GAP)
    flow.set_row_spacing(TILE_GAP + 2)
    flow.set_halign(Gtk.Align.START)
    return flow


class HomePanel(Gtk.Box):
    """The shelf. Hero cover + the record on, then what the tape kept, the
    albums, the artists and the latest rows. The now-bar is the same object,
    smaller."""

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.win = win
        sw = Gtk.ScrolledWindow()
        sw.set_vexpand(True)
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=22)
        self.body.set_margin_start(28)
        self.body.set_margin_end(28)
        self.body.set_margin_top(14)
        self.body.set_margin_bottom(24)
        sw.set_child(self.body)
        self.append(sw)
        self._latest_rows: list[Gtk.Widget] = []

    HERO = 320       # the hero cover, the brief's floor exactly

    def reload(self):
        clear_box(self.body)
        self._latest_rows = []
        lib = self.win.library
        if not lib.tracks:
            if getattr(lib, "_scanning", False):
                self.body.append(shop_empty("Shelving\u2026",
                                            "Looking through your folders."))
            else:
                self.body.append(shop_empty(
                    "The bins are empty",
                    "Drop records on this window, or Folders\u2026 on the rail."))
            return

        cur = self.win.engine.current
        self.body.append(self._hero(cur, lib))

        kept = self._kept_tracks()
        if kept:
            self.body.append(shelf_head("From the tape", "Fresh Keeps"))
            flow = tile_flow()
            for t in kept[:8]:
                flow.append(cover_button(
                    t.title, t.artist or "Unknown artist", resolve_art(t),
                    lambda tr=t, ts=kept: self._play_from(ts, tr)))
            self.body.append(flow)

        albums = lib.albums()
        if albums:
            more = Gtk.Button(label="ALL %d \u2192" % len(albums))
            more.add_css_class("seeall")
            more.connect("clicked", lambda *_: self.win.show_page("albums"))
            self.body.append(shelf_head("Albums", "On the Shelf", more))
            self.body.append(self._album_flow(albums[:8]))

        artists = self._artists()
        if artists:
            self.body.append(shelf_head("Artists", "The Roster"))
            flow = tile_flow()
            for name, ts in artists[:8]:
                flow.append(cover_button(
                    name, plural(len(ts), "track"), resolve_art(ts[0]),
                    lambda tt=ts: self.win.play_tracks(tt, 0)))
            self.body.append(flow)

        latest = lib.recently_added(8)
        if latest:
            self.body.append(shelf_head("Latest", "Just Landed"))
            self.body.append(self._track_rows(latest))

    def _kept_tracks(self) -> list[Track]:
        return sorted((t for t in self.win.library.visible() if t.kept),
                      key=lambda t: t.mtime, reverse=True)

    def _artists(self):
        """(name, tracks) most-stocked first."""
        seen = {}
        for t in self.win.library.visible():
            seen.setdefault(t.artist or "Unknown artist", []).append(t)
        return sorted(seen.items(), key=lambda kv: -len(kv[1]))

    def _track_rows(self, tracks: list[Track]) -> Gtk.Widget:
        lb = Gtk.ListBox()
        lb.add_css_class("tracklist")
        lb.set_selection_mode(Gtk.SelectionMode.NONE)
        cur = self.win.engine.current
        for t in tracks:
            row = Gtk.ListBoxRow()
            playing = bool(cur and cur.path == t.path)
            body = track_row(t, playing=playing)
            row.set_child(body)
            row._nyx_path = t.path      # type: ignore[attr-defined]
            lb.append(row)
            self._latest_rows.append(row)
            if playing:
                row.add_css_class("playing")
        lb.connect("row-activated",
                   lambda _lb, r, ts=tracks: self._play_from(ts, ts[r.get_index()]))
        return lb

    def mark_playing(self):
        cur = self.win.engine.current
        for row in self._latest_rows:
            path = getattr(row, "_nyx_path", None)
            body = row.get_child()
            if body is not None:
                row_set_playing(body, bool(cur and path == cur.path))

    def _tile_row(self, items, size: int) -> Gtk.Widget:
        """A row of square art tiles with a name and a subtitle under each."""
        row = tile_flow()
        for name, subtitle, art, cb in items:
            row.append(cover_button(name, subtitle, art, cb, size))
        return row

    def _track_table(self, tracks: list[Track]) -> Gtk.Widget:
        """The dense table: index, art, title, artist, length, album, plays.
        Kept as a code path; the shelf now uses `track_row` rows."""
        grid = Gtk.Grid()
        grid.set_column_spacing(0)
        grid.set_row_spacing(0)
        grid.set_hexpand(True)
        heads = ("#", "", "Title", "Artist", "Length", "Album", "Plays")
        for c, h in enumerate(heads):
            lbl = Gtk.Label(label=h.upper(), xalign=0 if c != 4 else 1)
            lbl.add_css_class("thead")
            grid.attach(lbl, c, 0, 1, 1)
        sep = Gtk.Box()
        sep.add_css_class("tsep")
        sep.set_size_request(-1, 1)
        sep.set_hexpand(True)
        grid.attach(sep, 0, 1, len(heads), 1)

        recent = set(self.win.settings["recent_paths"] or [])
        for r, t in enumerate(tracks):
            row = r + 2
            cells = []
            n = Gtk.Label(label=str(r + 1), xalign=0)
            n.add_css_class("tcell")
            n.add_css_class("dim")
            cells.append(n)
            sl = Sleeve(26, kind="thumb")
            sl.set_art(resolve_art(t), f"{t.title} {t.artist}")
            sl.set_margin_top(3)
            sl.set_margin_bottom(3)
            sl.set_margin_end(8)
            cells.append(sl)
            for text, extra, grow in (
                    (t.title or "Unknown", "title", True),
                    (t.artist or "Unknown artist", "", True),
                    (clock(t.duration) if t.duration else "\u2014", "dim", False),
                    (t.album or "\u2014", "dim", True),
                    ("1" if t.path in recent else "0", "dim", False)):
                lbl = Gtk.Label(label=text, xalign=0)
                lbl.add_css_class("tcell")
                if extra:
                    lbl.add_css_class(extra)
                lbl.set_ellipsize(Pango.EllipsizeMode.END)
                if grow:
                    lbl.set_hexpand(True)
                    lbl.set_max_width_chars(28)
                cells.append(lbl)
            for c, w in enumerate(cells):
                if r % 2 == 0:
                    w.add_css_class("trow")
                    w.add_css_class("odd")
                grid.attach(w, c, row, 1, 1)
        return grid

    def _hero(self, cur: Track | None, lib: Library) -> Gtk.Widget:
        """The hero: a 320 px cover at left, the record's name in Inter
        Display 800 at right, a mono kicker in gold over it. When nothing is
        on, the latest keep takes the stage so the shelf is never blank."""
        wrap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        wrap.add_css_class("hero")
        stage = Gtk.Box(spacing=26)
        stage.set_valign(Gtk.Align.START)

        subject = cur
        kicker_text = "NOW PLAYING"
        if subject is None:
            kept = self._kept_tracks()
            if kept:
                subject = kept[0]
                kicker_text = "LATEST KEEP"
            elif lib.tracks:
                subject = lib.recently_added(1)[0]
                kicker_text = "JUST LANDED"

        sleeve = Sleeve(self.HERO, kind="hero")
        sleeve.set_art(resolve_art(subject) if subject else "",
                       f"{subject.title} {subject.artist}" if subject else "")
        stage.append(sleeve)

        copy = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        copy.set_valign(Gtk.Align.CENTER)
        copy.set_hexpand(True)
        kicker = Gtk.Label(label=kicker_text if subject else "THE FLOOR", xalign=0)
        kicker.add_css_class("hero-kicker")
        kicker.set_margin_bottom(6)
        copy.append(kicker)
        title = Gtk.Label(
            label=(subject.title if subject else "Put something on"), xalign=0)
        title.add_css_class("hero-title")
        title.set_wrap(True)
        title.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        title.set_lines(3)
        title.set_ellipsize(Pango.EllipsizeMode.END)
        title.set_max_width_chars(24)
        if cur:
            title.add_css_class("playing-now")
        copy.append(title)
        artist = Gtk.Label(
            label=((subject.artist or "Unknown artist") if subject else
                   plural(len(lib.tracks), "record in the bins",
                          "records in the bins")),
            xalign=0)
        artist.add_css_class("hero-artist")
        artist.set_ellipsize(Pango.EllipsizeMode.END)
        copy.append(artist)
        if subject:
            album = Gtk.Label(label=subject.album or "Unknown album", xalign=0)
            album.add_css_class("hero-album")
            album.set_ellipsize(Pango.EllipsizeMode.END)
            copy.append(album)
            chips = Gtk.Box(spacing=6)
            chips.set_margin_top(10)
            bits = [Path(subject.path).suffix.lstrip(".").upper() or "AUDIO"]
            if subject.year:
                bits.append(str(subject.year))
            if subject.duration:
                bits.append(clock(subject.duration))
            if subject.kept:
                bits.append("KEPT")
            for b in bits[:5]:
                c = Gtk.Label(label=b)
                c.add_css_class("now-chip")
                if b == "KEPT":
                    c.add_css_class("kept")
                chips.append(c)
            copy.append(chips)
        row = Gtk.Box(spacing=8)
        row.set_margin_top(14)
        play = Gtk.Button(
            label=("Pause" if (cur and self.win.engine.playing) else "Play"))
        play.add_css_class("hero-play")
        play.connect("clicked", lambda *_: self._hero_play(cur or subject, lib, cur))
        row.append(play)
        if cur:
            nxt = Gtk.Button(label="Next")
            nxt.add_css_class("ghost")
            nxt.connect("clicked", lambda *_: self.win.engine.next())
            row.append(nxt)
        if subject and subject.album:
            alb = Gtk.Button(label="Open album")
            alb.add_css_class("ghost")
            alb.connect("clicked", lambda *_, sj=subject: self._open_album_of(sj))
            row.append(alb)
        copy.append(row)
        stage.append(copy)
        wrap.append(stage)
        return wrap

    def _open_album_of(self, t: Track):
        for name, artist, tracks in self.win.library.albums():
            if any(x.path == t.path for x in tracks):
                self.win.open_album(name, artist, tracks)
                return

    def _hero_play(self, subject: Track | None, lib: Library, cur: Track | None):
        if cur:
            self.win.engine.toggle()
            return
        if subject:
            vis = lib.visible()
            self._play_from(vis if subject in vis else [subject], subject)
            return
        vis = lib.visible()
        if vis:
            self.win.play_tracks(vis, 0)

    def _album_flow(self, albums) -> Gtk.FlowBox:
        flow = tile_flow()
        for name, artist, tracks in albums:
            art = resolve_art(tracks[0]) if tracks else ""
            flow.append(cover_button(
                name, artist or plural(len(tracks), "track"), art,
                lambda n=name, a=artist, ts=tracks: self.win.open_album(n, a, ts)))
        return flow

    def _track_flow(self, tracks: list[Track], kind: str) -> Gtk.FlowBox:
        flow = tile_flow()
        for t in tracks:
            flow.append(cover_button(
                t.title, t.artist, resolve_art(t),
                lambda tr=t, ts=tracks: self._play_from(ts, tr)))
        return flow

    def _play_from(self, tracks: list[Track], track: Track):
        paths = [t.path for t in tracks]
        idx = paths.index(track.path) if track.path in paths else 0
        self.win.play_tracks(tracks, idx)

    def _recent_tracks(self) -> list[Track]:
        by_path = {t.path: t for t in self.win.library.tracks}
        out = []
        for p in (self.win.settings["recent_paths"] or []):
            t = by_path.get(p)
            if t:
                out.append(t)
            if len(out) >= 12:
                break
        return out

    def _loved_tracks(self) -> list[Track]:
        loved = set(self.win.settings["loved"] or [])
        return [t for t in self.win.library.visible() if t.path in loved]


class AlbumItem(GObject.Object):
    """One album for the grid's list model."""

    __gtype_name__ = "NyxusMediaAlbumItem"

    def __init__(self, name: str, artist: str, tracks: list[Track]):
        super().__init__()
        self.name = name
        self.artist = artist
        self.tracks = tracks


class AlbumsPanel(Gtk.Box):
    """THE LIBRARY GRID. Every album as a 180 px cover tile in a recycling
    Gtk.GridView, so a 460-album shelf decodes only the covers on screen.
    Section header in the graffiti face; hover lifts the hairline to ice."""

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.win = win
        self._sig = None
        self.set_margin_start(24)
        self.set_margin_end(16)
        self.set_margin_top(10)
        self.count = Gtk.Label(label="", xalign=1)
        self.count.add_css_class("statusline")
        self.append(shelf_head("Albums", "The Shelf", self.count))
        self.store = Gio.ListStore(item_type=AlbumItem)
        self.filter = Gtk.CustomFilter.new(self._filter_func)
        fm = Gtk.FilterListModel(model=self.store, filter=self.filter)
        self.needle = ""
        factory = Gtk.SignalListItemFactory()
        factory.connect("setup", self._setup)
        factory.connect("bind", self._bind)
        self.grid = Gtk.GridView(model=Gtk.NoSelection(model=fm), factory=factory)
        self.grid.add_css_class("shelfgrid")
        self.grid.set_min_columns(2)
        self.grid.set_max_columns(8)
        self.grid.set_single_click_activate(True)
        self.grid.connect("activate", self._on_activate)
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_child(self.grid)
        sw.set_vexpand(True)
        self.append(sw)

    def _filter_func(self, item) -> bool:
        if not self.needle:
            return True
        hay = f"{item.name} {item.artist}".casefold()
        return self.needle in hay

    def set_needle(self, text: str):
        self.needle = (text or "").strip().casefold()
        self.filter.changed(Gtk.FilterChange.DIFFERENT)

    def _setup(self, _f, item):
        cell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        cell.add_css_class("tile")
        cell.set_margin_start(TILE_GAP // 2)
        cell.set_margin_end(TILE_GAP // 2)
        cell.set_margin_bottom(TILE_GAP)
        sl = Sleeve(TILE_PX)
        sl.set_can_target(False)
        cell.append(sl)
        n = Gtk.Label(xalign=0)
        n.add_css_class("tilename")
        n.set_ellipsize(Pango.EllipsizeMode.END)
        n.set_max_width_chars(18)
        cell.append(n)
        a = Gtk.Label(xalign=0)
        a.add_css_class("tilesub")
        a.set_ellipsize(Pango.EllipsizeMode.END)
        a.set_max_width_chars(20)
        cell.append(a)
        cell._sl, cell._n, cell._a = sl, n, a     # type: ignore[attr-defined]
        item.set_child(cell)

    def _bind(self, _f, item):
        cell = item.get_child()
        alb = item.get_item()
        if not isinstance(alb, AlbumItem):
            return
        art = resolve_art(alb.tracks[0]) if alb.tracks else ""
        cell._sl.set_art(art, f"{alb.name} {alb.artist}")
        cell._n.set_text(alb.name)
        cell._a.set_text(alb.artist or plural(len(alb.tracks), "track"))

    def _on_activate(self, _grid, position):
        model = self.grid.get_model()
        alb = model.get_item(position)
        if isinstance(alb, AlbumItem):
            self.win.open_album(alb.name, alb.artist, alb.tracks)

    def reload(self):
        albums = self.win.library.albums()
        sig = tuple((n, a, len(ts), ts[0].art if ts else "")
                    for n, a, ts in albums)
        if sig == self._sig:
            return
        self._sig = sig
        self.store.remove_all()
        for name, artist, tracks in albums:
            self.store.append(AlbumItem(name, artist, tracks))
        self.count.set_text(plural(len(albums), "album").upper())


class AlbumPanel(Gtk.Box):
    """Big cover + track list. Back returns to where you came from."""

    ART = 320

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        self.win = win
        self.tracks: list[Track] = []
        self._rows: list[Gtk.ListBoxRow] = []
        head = Gtk.Box(spacing=8)
        head.set_margin_start(14)
        head.set_margin_top(6)
        back = Gtk.Button(label=f"{GLYPH_BACK}  BACK")
        back.add_css_class("page-back")
        back.set_has_frame(False)
        back.connect("clicked", lambda *_: self.win.show_page(
            getattr(self, "_from", "home")))
        head.append(back)
        self.append(head)

        split = Gtk.Box(spacing=24)
        split.set_vexpand(True)
        split.set_margin_start(24)
        split.set_margin_end(20)
        split.set_margin_bottom(12)
        left = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        left.set_valign(Gtk.Align.START)
        self.sleeve = Sleeve(self.ART, kind="hero")
        self.sleeve.set_margin_bottom(12)
        left.append(self.sleeve)
        kicker = Gtk.Label(label="ALBUM", xalign=0)
        kicker.add_css_class("hero-kicker")
        left.append(kicker)
        self.title = Gtk.Label(xalign=0)
        self.title.add_css_class("hero-title")
        self.title.set_wrap(True)
        self.title.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self.title.set_lines(2)
        self.title.set_ellipsize(Pango.EllipsizeMode.END)
        self.title.set_max_width_chars(18)
        left.append(self.title)
        self.sub = Gtk.Label(xalign=0)
        self.sub.add_css_class("hero-artist")
        self.sub.set_ellipsize(Pango.EllipsizeMode.END)
        self.sub.set_max_width_chars(28)
        left.append(self.sub)
        self.meta = Gtk.Label(xalign=0)
        self.meta.add_css_class("hero-album")
        left.append(self.meta)
        play = Gtk.Button(label="Play album")
        play.add_css_class("hero-play")
        play.set_halign(Gtk.Align.START)
        play.set_margin_top(12)
        play.connect("clicked", lambda *_: self._play(0))
        left.append(play)
        split.append(left)

        self.list = Gtk.ListBox()
        self.list.add_css_class("tracklist")
        self.list.set_selection_mode(Gtk.SelectionMode.NONE)
        self.list.connect("row-activated", self._on_row)
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_child(self.list)
        sw.set_hexpand(True)
        sw.set_vexpand(True)
        split.append(sw)
        self.append(split)

    def show_album(self, name: str, artist: str, tracks: list[Track]):
        self.tracks = list(tracks)
        self._from = self.win.stack.get_visible_child_name() or "home"
        if self._from == "album":
            self._from = "home"
        self.title.set_text(name)
        self.sub.set_text(artist or "Unknown artist")
        total = sum(t.duration for t in tracks)
        year = next((t.year for t in tracks if t.year), 0)
        self.meta.set_text(" · ".join(
            x for x in ((str(year) if year else ""),
                        plural(len(tracks), "track"), clock(total)) if x))
        path = resolve_art(tracks[0]) if tracks else ""
        self.sleeve.set_art(path, f"{name} {artist}")
        child = self.list.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.list.remove(child)
            child = nxt
        self._rows = []
        cur = self.win.engine.current
        for i, t in enumerate(self.tracks):
            row = Gtk.ListBoxRow()
            playing = bool(cur and cur.path == t.path)
            body = track_row(t, playing=playing, index=(t.track_no or i + 1),
                             sub=t.artist or "Unknown artist")
            row.set_child(body)
            row._nyx_path = t.path  # type: ignore[attr-defined]
            if playing:
                row.add_css_class("playing")
            self.list.append(row)
            self._rows.append(row)

    def mark_playing(self):
        cur = self.win.engine.current
        for row in self._rows:
            path = getattr(row, "_nyx_path", None)
            body = row.get_child()
            if body is not None:
                row_set_playing(body, bool(cur and path and cur.path == path))

    def _on_row(self, _box, row):
        self._play(row.get_index())

    def _play(self, index: int):
        if self.tracks:
            self.win.play_tracks(self.tracks, index)


class QueuePanel(Gtk.Box):
    """Up Next — the engine queue, click to jump."""

    def __init__(self, win: "MediaWindow"):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self.win = win
        page_margins(self)
        head = Gtk.Box(spacing=8)
        head.set_margin_start(8)
        head.set_margin_top(8)
        head.set_margin_end(8)
        self.summary = Gtk.Label(xalign=0)
        self.summary.add_css_class("graffiti")
        self.summary.set_hexpand(True)
        head.append(self.summary)
        clear = Gtk.Button(label="Clear upcoming")
        clear.add_css_class("bar")
        clear.connect("clicked", lambda *_: self._clear_upcoming())
        head.append(clear)
        self.append(head)
        self.list = Gtk.ListBox()
        self.list.add_css_class("tracklist")
        self.list.set_selection_mode(Gtk.SelectionMode.NONE)
        self.list.set_margin_start(8)
        self.list.set_margin_end(8)
        self.list.connect("row-activated", self._on_row)
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sw.set_child(self.list)
        sw.set_vexpand(True)
        self.append(sw)

    def reload(self):
        child = self.list.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.list.remove(child)
            child = nxt
        q = self.win.engine.queue
        idx = self.win.engine.index
        self.summary.set_text(
            f"Up Next  ·  {plural(len(q), 'track')}" if q else "Nothing on the platter")
        if not q:
            row = Gtk.ListBoxRow()
            row.set_activatable(False)
            row.set_child(shop_empty(
                "Nothing on the platter",
                "Play something from Home, Songs, or Mixes — or drop a file here.",
                shelf=False))
            self.list.append(row)
            return
        for i, t in enumerate(q):
            row = Gtk.ListBoxRow()
            playing = i == idx
            row.set_child(track_row(t, playing=playing, index=i + 1))
            if playing:
                row.add_css_class("playing")
            self.list.append(row)

    def _on_row(self, _box, row):
        self.win.engine.jump_to(row.get_index())
        self.reload()

    def _clear_upcoming(self):
        e = self.win.engine
        if e.index < 0 or not e.queue:
            return
        e.queue = e.queue[: e.index + 1]
        e._reshuffle(e.index)
        self.reload()
        self.win.toast("Upcoming tracks cleared")


# ═══════════════════════════════════════════════════════════════════════
#  the window
# ═══════════════════════════════════════════════════════════════════════

def panel(title: str, child: Gtk.Widget, grow: bool = False) -> Gtk.Box:
    """A heading standing ABOVE a bordered region -- his reference's one
    structural idea, in one function so a fourth panel cannot invent a
    fifth style.

    ⚠ The heading is OUTSIDE the frame on purpose. In 39-grind-audio-full.png
    every label ("NOW PLAYING & MEDIA", "LYRICS", "UP NEXT") sits on the
    ground above its box, which is what makes the boxes read as regions of
    one screen rather than as separate cards floating on it.
    """
    wrap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
    head = Gtk.Label(label=title.upper(), xalign=0)
    head.add_css_class("panelhead")
    wrap.append(head)
    frame = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    frame.add_css_class("panel")
    frame.append(child)
    frame.set_vexpand(grow)
    wrap.append(frame)
    wrap.set_vexpand(grow)
    return wrap


class NowPanel(Gtk.Box):
    """NOW PLAYING · LYRICS · UP NEXT — the centrepiece.     TRK-3856

    Built off render-scratch/media-refs/39-grind-audio-full.png and
    40-grind-audio-layout.png. Three panelled regions on one page: a large
    artwork block with the full transport under it, the song's own lyrics
    scrolling beside it, and the numbered queue under those.

    ⚠ THE BOTTOM NOW-BAR IS NOT REPLACED, AND THAT IS DELIBERATE. It is the
    transport for the OTHER six pages -- you must be able to pause without
    leaving the library -- and it is part of the chrome he measured and
    approved on 37-professional-library-TARGET.png. This page is the one his
    reference actually draws; the bar is what the reference does not have to
    solve because its screenshot only ever shows one page.
    """

    ART = 320          # the artwork block -- the brief's floor, exactly. See _measure note in the brief:
    #                    bigger reads better and costs natural width, and
    #                    verify-window-size is the thing that decides.

    def __init__(self, win: "MediaWindow"):
        super().__init__(spacing=14)
        self.win = win
        self.set_margin_start(14)
        self.set_margin_end(14)
        self.set_margin_top(10)
        self.set_margin_bottom(10)
        self.book = LyricBook()
        self._lyric_rows: list[Gtk.Label] = []
        self._lyric_on = -2
        self._track_key = ""

        self.append(self._build_player())
        right = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        right.set_hexpand(True)
        # A floor, not a size: the column may grow to fill the window and may
        # not shrink below something a queue row can be read in.
        right.set_size_request(250, -1)
        # ⚠ LYRICS ARE NOT A PANEL ANY MORE (owner, 09-08: "lyrics must not
        # take their own permanent area"). They are the other face of the
        # hero -- see `_build_lyrics`, which now builds the flip card the
        # player's Gtk.Stack holds. The right column is Up Next alone.
        right.append(self._build_upnext())
        self.append(right)

    # ── the NOW PLAYING panel ─────────────────────────────────────────
    def _build_player(self) -> Gtk.Widget:
        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        body.set_margin_start(14)
        body.set_margin_end(14)
        body.set_margin_top(14)
        body.set_margin_bottom(14)

        self.sleeve = Sleeve(self.ART, kind="hero")
        # ── THE FLIP ────────────────────────────────────────────────────
        # A Gtk.Stack with the art on one face and the lyric card on the
        # other, the same 320 px square. ROTATE_LEFT_RIGHT is the closest
        # GTK4 gets to a card turning without a shader; 220 ms.
        self.hero = Gtk.Stack()
        self.hero.set_hhomogeneous(True)
        self.hero.set_vhomogeneous(True)
        self.hero.set_transition_type(Gtk.StackTransitionType.ROTATE_LEFT_RIGHT)
        self.hero.set_transition_duration(220)
        self.hero.set_halign(Gtk.Align.CENTER)
        self.hero.set_size_request(self.ART, self.ART)
        self.hero.add_named(self.sleeve, "art")
        self.hero.add_named(self._build_lyrics(), "lyrics")
        self.hero.set_visible_child_name("art")
        body.append(self.hero)

        self.kicker = Gtk.Label(label="NOW PLAYING", xalign=0)
        self.kicker.add_css_class("hero-kicker")
        self.kicker.set_hexpand(True)
        # the kicker you can press: turns the hero over to the lyrics
        self.b_flip = Gtk.ToggleButton(label="LYRICS")
        self.b_flip.add_css_class("kickerbtn")
        self.b_flip.set_has_frame(False)
        self.b_flip.set_valign(Gtk.Align.CENTER)
        self.b_flip.set_tooltip_text("Turn the cover over for the lyrics  (L)")
        self.b_flip.set_active(bool(self.win.settings["lyrics_flip"]))
        self.b_flip.connect("toggled", self._on_flip)
        kickrow = Gtk.Box(spacing=8)
        kickrow.set_margin_top(6)
        kickrow.append(self.kicker)
        kickrow.append(self.b_flip)
        self.title = Gtk.Label(label="Nothing on the platter", xalign=0)
        self.title.add_css_class("now-title")
        self.title.set_ellipsize(Pango.EllipsizeMode.END)
        self.title.set_max_width_chars(16)
        self.artist = Gtk.Label(label="", xalign=0)
        self.artist.add_css_class("now-artist")
        self.artist.set_ellipsize(Pango.EllipsizeMode.END)
        self.artist.set_max_width_chars(22)
        self.album = Gtk.Label(label="", xalign=0)
        self.album.add_css_class("now-album")
        self.album.set_ellipsize(Pango.EllipsizeMode.END)
        self.album.set_max_width_chars(26)

        namerow = Gtk.Box(spacing=8)
        names = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        names.set_hexpand(True)
        names.append(kickrow)
        names.append(self.title)
        names.append(self.artist)
        names.append(self.album)
        namerow.append(names)
        self.b_love = icon_button(GLYPH_HEART, "Love this track")
        self.b_love.set_valign(Gtk.Align.CENTER)
        self.b_love.connect("clicked", lambda *_: self.win._love_current())
        namerow.append(self.b_love)
        body.append(namerow)

        # the scrub bar, with elapsed and total either side of it
        seekrow = Gtk.Box(spacing=8)
        self.l_pos = Gtk.Label(label="0:00")
        self.l_pos.add_css_class("np-time")
        seekrow.append(self.l_pos)
        self.seek = Gtk.Scale.new_with_range(Gtk.Orientation.HORIZONTAL,
                                             0, 1000, 1)
        self.seek.add_css_class("nowseek")
        self.seek.set_draw_value(False)
        self.seek.set_hexpand(True)
        gest = Gtk.GestureClick()
        gest.connect("pressed", lambda *_: setattr(self.win, "_seeking", True))
        gest.connect("released", lambda *_: self._commit_seek())
        self.seek.add_controller(gest)
        seekrow.append(self.seek)
        self.l_dur = Gtk.Label(label="0:00")
        self.l_dur.add_css_class("np-time")
        seekrow.append(self.l_dur)
        body.append(seekrow)

        # the transport: shuffle · prev · [ PLAY ] · next · repeat
        tr = Gtk.Box(spacing=10)
        tr.set_halign(Gtk.Align.CENTER)
        tr.set_margin_top(2)
        self.b_shuffle = self._captioned(GLYPH_SHUFFLE, "Shuffle",
                                         lambda: self.win.set_shuffle(
                                             not self.win.settings["shuffle"]))
        tr.append(self.b_shuffle[0])
        tr.append(self._captioned(GLYPH_PREV, "Prev",
                                  self.win.engine.previous)[0])
        self.b_play = Gtk.Button(label=GLYPH_PLAY)
        self.b_play.add_css_class("bigplay")
        self.b_play.set_valign(Gtk.Align.CENTER)
        self.b_play.set_tooltip_text("Play / pause  (Space)")
        self.b_play.connect("clicked", lambda *_: self.win.engine.toggle())
        tr.append(self.b_play)
        tr.append(self._captioned(GLYPH_NEXT, "Next", self.win.engine.next)[0])
        self.b_repeat = self._captioned(GLYPH_REPEAT, "Repeat",
                                        self.win._cycle_repeat)
        tr.append(self.b_repeat[0])
        body.append(tr)

        # ── the depth his brief asks for: what this file actually IS ──
        # Not decoration. Every chip is a fact about the recording that the
        # library already read off the file and had nowhere to show.
        self.chips = Gtk.Box(spacing=6)
        self.chips.set_halign(Gtk.Align.START)
        self.chips.set_margin_top(2)
        body.append(self.chips)

        # ⚠ THE PLAYER PANEL GROWS WITH ITS NEIGHBOURS. Photographed on his
        # machine at round 4: the Lyrics and Up Next panels reached the
        # bottom of the window and this one stopped ~170 px short, leaving a
        # bare strip of wall under it that read as an unfinished column. In
        # his reference all three regions are the same height. The CONTENT
        # is centred rather than stretched -- artwork, name, scrub and
        # transport are one group and pulling them apart to fill the box
        # would break the thing they are.
        body.set_valign(Gtk.Align.CENTER)
        return panel("Now Playing", body, grow=True)

    def _captioned(self, glyph: str, caption: str, action):
        """A transport button with its name under it, the way his reference
        labels Shuffle / Prev / Next / Repeat."""
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        col.set_valign(Gtk.Align.CENTER)
        btn = icon_button(glyph, caption)
        btn.connect("clicked", lambda *_: action())
        col.append(btn)
        cap = Gtk.Label(label=caption)
        cap.add_css_class("tilesub")
        col.append(cap)
        return col, btn, cap

    # ── LYRICS: the other face of the hero ────────────────────────────
    def _build_lyrics(self) -> Gtk.Widget:
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        col.add_css_class("lyriccard")
        try:
            col.set_overflow(Gtk.Overflow.HIDDEN)
        except Exception:
            pass
        # TRK-3981 · the provenance caption. Hidden when there is nothing to
        # say, so the panel is quiet on the common path.
        self.lyric_src = Gtk.Label(label="", xalign=0)
        self.lyric_src.add_css_class("tilesub")
        self.lyric_src.set_ellipsize(Pango.EllipsizeMode.END)
        self.lyric_src.set_visible(False)
        # Photographed on his machine 2026-09-08: without these the caption
        # sat hard against the panel's top-left corner while the lyric lines
        # below it were inset, and the two read as belonging to different
        # boxes. 11/12 is the lyric labels' own inset.
        self.lyric_src.set_margin_start(11)
        self.lyric_src.set_margin_end(11)
        self.lyric_src.set_margin_top(8)
        self.lyric_src.set_margin_bottom(2)
        self.lyric_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                 spacing=1)
        self.lyric_box.set_margin_top(8)
        self.lyric_box.set_margin_bottom(8)
        self.lyric_sw = Gtk.ScrolledWindow()
        self.lyric_sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.lyric_sw.set_child(self.lyric_box)
        self.lyric_sw.set_vexpand(True)
        # ⚠ A ScrolledWindow's NATURAL size is its own minimum unless it is
        # told to propagate, and this one is not told to. That is what keeps
        # a 90-line lyric sheet from setting the window's opening height --
        # the defect verify-window-size.sh exists to catch.
        self.lyric_sw.set_size_request(-1, 150)
        col.append(self.lyric_src)
        col.append(self.lyric_sw)
        col.set_vexpand(True)
        return col

    # ── the flip itself ───────────────────────────────────────────────
    def _on_flip(self, btn):
        want = bool(btn.get_active())
        if bool(self.win.settings["lyrics_flip"]) != want:
            self.win.settings["lyrics_flip"] = want     # saved to media.json
        self._apply_flip()

    def toggle_flip(self):
        self.b_flip.set_active(not self.b_flip.get_active())

    def set_flip(self, on: bool):
        self.b_flip.set_active(bool(on))

    def _apply_flip(self):
        """Show the face the preference asks for -- when there is a face to
        show. No lyrics: the art stays up and the kicker says so, rather
        than turning over to an empty card."""
        want = bool(self.win.settings["lyrics_flip"])
        have = bool(self.book.state == "ready" and self.book.lines
                    and self.win.engine.current is not None)
        if have:
            self.b_flip.set_label("LYRICS")
            self.b_flip.remove_css_class("none")
        else:
            self.b_flip.set_label("NO LYRICS" if self.win.engine.current
                                  else "LYRICS")
            self.b_flip.add_css_class("none")
        face = "lyrics" if (want and have) else "art"
        if self.hero.get_visible_child_name() != face:
            self.hero.set_visible_child_name(face)

    # ── UP NEXT ───────────────────────────────────────────────────────
    def _build_upnext(self) -> Gtk.Widget:
        self.queue_box = Gtk.ListBox()
        self.queue_box.add_css_class("upnext")
        self.queue_box.add_css_class("tracklist")
        self.queue_box.set_selection_mode(Gtk.SelectionMode.NONE)
        self.queue_box.set_margin_start(6)
        self.queue_box.set_margin_end(6)
        self.queue_box.set_margin_top(6)
        self.queue_box.connect("row-activated", self._on_queue_row)
        self.queue_sw = Gtk.ScrolledWindow()
        self.queue_sw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.queue_sw.set_child(self.queue_box)
        self.queue_sw.set_vexpand(True)
        self.queue_sw.set_size_request(-1, 130)
        return panel("Up Next", self.queue_sw, grow=True)

    def _on_queue_row(self, _box, row):
        idx = getattr(row, "_qindex", -1)
        if idx >= 0:
            self.win.engine.jump_to(idx)
            self.reload()

    def _commit_seek(self):
        dur = self.win.engine.duration()
        if dur > 0:
            self.win.engine.seek(self.seek.get_value() / 1000.0 * dur)
            self.win.mpris.emit_seeked()
        self.win._seeking = False

    # ── what the window calls ─────────────────────────────────────────
    def reload(self):
        t = self.win.engine.current
        self._fill_queue()
        if t is None:
            self.kicker.set_text("THE FLOOR")
            self.title.set_text("Nothing on the platter")
            self.artist.set_text("Play something from Songs, Home or Mixes")
            self.album.set_text("")
            self.sleeve.set_art("")
            self.l_dur.set_text("0:00")
            clear_box(self.chips)
            self.book.clear()
            self._set_lyrics([], "Nothing playing")
            self._sync_lyric_source()      # TRK-3981 — never a stale caption
            self._track_key = ""
            self._apply_flip()
            return
        self.kicker.set_text("NOW PLAYING")
        self.title.set_text(t.title)
        self.artist.set_text(t.artist or "Unknown artist")
        self.album.set_text(t.album or "Unknown album")
        self.l_dur.set_text(clock(t.duration))
        self._fill_chips(t)
        if t.path != self._track_key:
            self._track_key = t.path
            self.set_art(t)
            self._set_lyrics([], "Looking for lyrics…")
            self.book.load(t, self._lyrics_arrived)
            self._apply_flip()
        self.sync_love()
        self.sync_toggles()

    def set_art(self, track: "Track"):
        """Local art if there is any; otherwise what the SYSTEM says is
        playing, guarded by an artist/title match. See mpris_art_async."""
        key = f"{track.title} {track.artist}"
        path = resolve_art(track)
        self.sleeve.set_art(path, key)
        if path:
            return
        want = track.path

        def landed(found):
            # ⚠ the answer can outlive the song it was asked about
            if found and self._track_key == want:
                self.sleeve.set_art(found, key)
            return False

        mpris_art_async(track.artist, track.title, landed)

    def _fill_chips(self, t: "Track"):
        clear_box(self.chips)
        bits = [Path(t.path).suffix.lstrip(".").upper() or "AUDIO"]
        if t.bitrate:
            bits.append("%d KBPS" % round(t.bitrate / 1000.0))
        if t.size:
            bits.append("%.1f MB" % (t.size / 1048576.0))
        if t.year:
            bits.append(str(t.year))
        if t.genre:
            bits.append(t.genre.upper()[:14])
        if t.kept:
            bits.append("KEPT")
        for b in bits[:6]:
            lbl = Gtk.Label(label=b)
            lbl.add_css_class("now-chip")
            if b == "KEPT":
                lbl.add_css_class("kept")
            self.chips.append(lbl)

    def _lyrics_arrived(self):
        # ⚠ ONE LINE, AND IT USED TO BE THREE GUESSES. This read
        # "No timed lyrics for this track" for EVERY failure -- a helper that
        # is not installed, a document this build cannot parse, an
        # instrumental and a track lrclib has never heard of, all under one
        # sentence that was only true for the last of them. `LyricBook.note()`
        # answers from the fetcher's own word. TRK-3981.
        self._set_lyrics(self.book.lines if self.book.state == "ready" else [],
                         self.book.note())
        self._sync_lyric_source()
        self._apply_flip()

    def _sync_lyric_source(self):
        """The caption under the panel head: WHERE these words came from and
        how well they are timed.

        Not decoration. A sidecar `.lrc` beside his own FLAC is read offline
        and is exact to the line; an lrclib record is timed per LINE and this
        build SPREADS the words across it by syllable count. He listens to
        fast hip-hop, he WILL see an estimated line drift, and a panel that
        did not say so would be read as broken rather than as approximate.
        """
        if self.book.state == "ready" and self.book.lines:
            self.lyric_src.set_text(
                "from the .lrc beside the file"
                if self.book.source == "sidecar"
                else "from lrclib · timings estimated per line")
        else:
            self.lyric_src.set_text("")
        self.lyric_src.set_visible(bool(self.lyric_src.get_text()))

    def _set_lyrics(self, lines, note: str):
        clear_box(self.lyric_box)
        self._lyric_rows = []
        self._lyric_on = -2
        if not lines:
            n = empty_note(note or "No lyrics")
            n.set_margin_start(12)
            n.set_margin_top(6)
            self.lyric_box.append(n)
            return
        for _start, _end, text in lines:
            lbl = Gtk.Label(label=text, xalign=0, wrap=True)
            lbl.add_css_class("lyricline")
            lbl.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            # ⚠ WITHOUT THIS THE PANEL CANNOT SHRINK, AND IT WAS PHOTOGRAPHED
            # OVERFLOWING HIS WINDOW. A wrapping Gtk.Label reports the width
            # of its longest WORD as its minimum and roughly the whole line
            # as its natural; a column of 109 of them inside a
            # PolicyType.NEVER ScrolledWindow makes that the panel's minimum,
            # and GTK cannot honour it in a 1080 px window, so it clips. The
            # right-hand lyrics and the Up Next rows were both cut off at the
            # window edge on his 2026-09-07 capture. `max_width_chars` is
            # what pins the minimum somewhere a small panel can afford; the
            # label still fills whatever width it is given.
            lbl.set_max_width_chars(24)
            self.lyric_box.append(lbl)
            self._lyric_rows.append(lbl)

    def _fill_queue(self):
        child = self.queue_box.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.queue_box.remove(child)
            child = nxt
        q = self.win.engine.queue
        idx = self.win.engine.index
        upcoming = [(i, t) for i, t in enumerate(q) if i > idx]
        if not upcoming:
            row = Gtk.ListBoxRow()
            row.set_activatable(False)
            row.set_child(empty_note("Nothing queued after this one"))
            self.queue_box.append(row)
            return
        for n, (i, t) in enumerate(upcoming[:40], start=1):
            row = Gtk.ListBoxRow()
            row._qindex = i
            box = track_row(t, index=n, sub=t.artist or "Unknown artist")
            # see the lyric label note: pin the minimum so the panel can shrink
            box._nyx_lbl.set_max_width_chars(14)
            row.set_child(box)
            self.queue_box.append(row)

    def sync_toggles(self):
        on = bool(self.win.settings["shuffle"])
        self.b_shuffle[1].set_css_classes(
            ["transport", "plate"] if on else ["transport"])
        mode = self.win.settings["repeat"]
        self.b_repeat[1].set_label(
            GLYPH_REPEAT_ONE if mode == "one" else GLYPH_REPEAT)
        self.b_repeat[1].set_css_classes(
            ["transport", "plate"] if mode != "off" else ["transport"])

    def sync_love(self):
        t = self.win.engine.current
        on = bool(t and self.win.is_loved(t.path))
        self.b_love.set_label(GLYPH_HEART_ON if on else GLYPH_HEART)
        self.b_love.set_css_classes(
            ["transport", "plate"] if on else ["transport"])

    def set_state(self, state: str):
        self.b_play.set_label(GLYPH_PAUSE if state == "playing" else GLYPH_PLAY)

    def tick(self, pos: float, dur: float):
        self.l_pos.set_text(clock(pos))
        if dur > 0:
            self.l_dur.set_text(clock(dur))
            if not self.win._seeking:
                self.seek.set_value(max(0, min(1000, pos / dur * 1000)))
        if not self._lyric_rows:
            return
        i = self.book.index_at(pos)
        if i == self._lyric_on:
            return
        self._lyric_on = i
        for n, lbl in enumerate(self._lyric_rows):
            cls = ["lyricline"]
            if n < i:
                cls.append("past")
            elif n == i:
                cls.append("on")
            lbl.set_css_classes(cls)
        if 0 <= i < len(self._lyric_rows):
            self._scroll_to(self._lyric_rows[i])

    def _scroll_to(self, widget: Gtk.Widget):
        """Keep the sung line in view without yanking the panel about.

        ⚠ `translate_coordinates` IS NOT USED, AND THAT COST A CAPTURE. It
        returned a 2-tuple on the owner's GTK/pygobject and a 3-tuple here,
        so `ok, _x, y = ...` raised ValueError on HIS machine and nowhere
        else -- found only because the shot was taken on his session rather
        than on this one. `compute_bounds` has one shape everywhere and
        hands back the height as well, which this needs anyway.
        """
        adj = self.lyric_sw.get_vadjustment()
        if adj is None:
            return
        try:
            ok, rect = widget.compute_bounds(self.lyric_box)
        except Exception:
            return
        if not ok:
            return
        y = rect.origin.y
        want = y - adj.get_page_size() / 2.0 + rect.get_height() / 2.0
        want = max(adj.get_lower(),
                   min(want, adj.get_upper() - adj.get_page_size()))
        adj.set_value(want)


class MediaWindow(Gtk.ApplicationWindow):

    # ⚠ FIVE DESTINATIONS IN HIS REFERENCE, SEVEN HERE, AND THE EXTRA TWO
    # ARE NOT PADDING. 39-grind-audio-full.png draws HOME / BROWSE / DISCOVER
    # / LIBRARY / PROFILE, which are a streaming service's destinations. This
    # is a local player: it has no catalogue to browse, no recommender to
    # discover with and no account to have a profile on. What it does have --
    # a tone stage and a duplicate cleaner -- that reference has no reason to
    # draw. The STRUCTURE is his (a grouped rail, a logo block above it, a
    # search field under that, one accent on the active row); the roster is
    # what this app actually contains. Inventing a PROFILE page to hit a
    # count of five would be the cheesy-hobby answer he has already rejected
    # once.                                                       TRK-3856
    RAIL = (
        ("now", "Now Playing", "Playing"),
        ("home", "Home", "Playing"),
        ("songs", "Songs", "Library"),
        ("albums", "Albums", "Library"),   # redesign 09-08 -- the cover grid
        ("kept", "Kept", "Library"),   # TRK-3819 — what the tape kept
        ("mixes", "Mixes", "Library"),
        ("queue", "Queue", "Library"),
        ("tone", "Tone", "Sound"),
        ("care", "Care", "Sound"),
    )

    def __init__(self, app, settings: Settings):
        super().__init__(application=app, title="Media")
        self.settings = settings
        self.set_default_size(1200, 760)
        self.set_size_request(880, 560)

        self.library = Library(settings)
        self.engine = Engine(settings)
        self.mpris = Mpris(self.engine, self)
        self._seeking = False
        self._sleep_timer = 0
        self._lrc: list[tuple[float, str]] = []

        overlay = Gtk.Overlay()
        self.set_child(overlay)

        # Redesign 09-08: the thing behind the app is THE RECORD THAT IS ON --
        # its cover scaled up soft and darkened (ArtBackdrop), over the shared
        # chrome's glass floor. The concrete WallBackdrop is retired (its class
        # stays as a code path; it painted off-palette greys).
        self.backdrop = ArtBackdrop()
        overlay.set_child(self.backdrop)

        veil = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        veil.add_css_class("voidveil")
        veil.set_hexpand(True)
        veil.set_vexpand(True)
        overlay.add_overlay(veil)
        veil.append(head_rule())

        body = Gtk.Box(spacing=0)
        body.set_vexpand(True)
        veil.append(body)
        body.append(self._build_rail())

        main = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        main.set_hexpand(True)
        body.append(main)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.stack.set_transition_duration(150)
        self.stack.set_vexpand(True)
        # ⚠ NOT HOMOGENEOUS. The Now page carries a 320 px cover and a full
        # transport and needs ~650 px; with homogeneous heights every OTHER
        # page inherited that minimum, and with the now-bar under it the
        # window overflowed his forced 720 by 30 px. Only the visible page
        # sets the height now.
        self.stack.set_vhomogeneous(False)
        self.stack.set_hhomogeneous(False)

        self.p_home = HomePanel(self)
        self.p_library = LibraryPanel(self)
        self.p_mixes = MixesPanel(self)
        self.p_queue = QueuePanel(self)
        self.p_mixer = MixerPanel(self)
        self.p_dupes = DuplicatesPanel(self)
        self.p_album = AlbumPanel(self)
        self.p_albums = AlbumsPanel(self)
        self.p_now = NowPanel(self)
        for page, name in ((self.p_now, "now"), (self.p_home, "home"),
                           (self.p_library, "songs"), (self.p_albums, "albums"),
                           (self.p_mixes, "mixes"),
                           (self.p_queue, "queue"), (self.p_mixer, "tone"),
                           (self.p_dupes, "care"), (self.p_album, "album")):
            self.stack.add_named(self._paged(page), name)
        self.stack.connect("notify::visible-child-name", self._on_page)
        main.append(self.stack)
        self.nowbar = self._build_now_playing()
        main.append(self.nowbar)

        self._wire_engine()
        self._install_shortcuts()
        self._install_drop()
        GLib.timeout_add(500, self._tick)
        self.connect("close-request", self._on_close)

        self.library.connect("progress", self._on_scan_progress)
        self.library.connect("loaded", self._on_scan_done)
        self.library.scan_async()
        self._install_keeps_watch()
        # ⚠ THE APP OPENS ON ITS PLAYER. His reference draws exactly one
        # screen and this is it; three rounds of "media is done" were
        # reported against a build whose player was a 90 px strip at the
        # bottom that he had to already be on the right page to notice.
        # Home is one click away and is still where the covers live.
        self.show_page("now")
        # ⚠ AND THEN RUN THE PAGE-CHANGED WORK BY HAND, ONCE. `_on_page` is
        # driven by `notify::visible-child-name`, and "now" is the FIRST page
        # added to the stack, so it was already the visible child and the
        # notify never fired -- the bottom bar stayed on screen under the
        # Now Playing panel in the first capture on his machine, showing the
        # same cover, the same title and a second identical transport.
        self._on_page()

    # ⚠ EVERY PAGE GOES IN ONE OF THESE, AND IT IS NOT A TIDY-UP.
    # Measured on his machine with the windowrule that forces Media to
    # 1080x720: the stack's minimum width is the MAXIMUM over all its pages
    # (964 px, from `p_mixes`), and a Gtk.Stack hands that width to whichever
    # child is visible. So NowPanel -- minimum 616 -- was allocated 964
    # inside an 841 px viewport and lost 123 px off its right edge, which is
    # the clipped lyrics and the clipped Up Next rows in the round-3
    # capture. One wide page was cutting the side off every other page, and
    # it had been doing so before tonight.
    #
    # A ScrolledWindow reports a minimum of its own instead of its child's,
    # so wrapping each page breaks that coupling: a page that needs more room
    # scrolls inside itself. VERTICAL IS `NEVER` ON PURPOSE -- the panels
    # already own their own vertical scrolling and a second one nested inside
    # would make the wheel ambiguous.
    @staticmethod
    def _paged(page: Gtk.Widget) -> Gtk.Widget:
        sw = Gtk.ScrolledWindow()
        sw.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER)
        sw.set_child(page)
        sw.set_hexpand(True)
        sw.set_vexpand(True)
        return sw

    # ── rail ──────────────────────────────────────────────────────────
    def _build_rail(self) -> Gtk.Widget:
        rail = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        rail.add_css_class("rail")
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        brand.set_margin_start(6)
        brand.set_margin_bottom(14)
        kicker = Gtk.Label(label="MEDIA", xalign=0)
        kicker.add_css_class("kicker")
        brand.append(kicker)
        mark = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        mark.add_css_class("wordmark")
        brand.append(mark)
        rail.append(brand)

        # The search field his reference puts directly under the logo block.
        # ⚠ IT DRIVES THE LIBRARY'S OWN SEARCH ENTRY rather than filtering
        # anything itself -- one search index, one filter function, one place
        # a bug can live. Typing here goes to Songs and types there.
        self.rail_search = Gtk.SearchEntry()
        self.rail_search.set_placeholder_text("Search")
        self.rail_search.add_css_class("railsearch")
        self.rail_search.set_margin_bottom(4)
        self.rail_search.connect("search-changed", self._on_rail_search)
        rail.append(self.rail_search)

        # ⚠ THE NAV ROWS LIVE IN A ScrolledWindow AND THE FOOTER DOES NOT.
        # A rail that grows a row grows the window's MINIMUM height, and his
        # windowrule forces 720 -- measured, the eight rows and three group
        # captions took the rail from 522 to 704 and the Sleep button went
        # off the bottom edge of his window. A ScrolledWindow reports a
        # minimum of its own rather than its child's, so the rail's floor no
        # longer depends on how many destinations there are; Folders and
        # Sleep stay pinned below it where they can always be reached.
        navbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.rail_btns: dict[str, Gtk.ToggleButton] = {}
        first = None
        group = ""
        for key, label, cap in self.RAIL:
            if cap != group:
                group = cap
                gl = Gtk.Label(label=cap.upper(), xalign=0)
                gl.add_css_class("railgroup")
                navbox.append(gl)
            btn = Gtk.ToggleButton()
            lbl = Gtk.Label(label=label, xalign=0)
            btn.set_child(lbl)
            btn.add_css_class("railnav")
            btn.set_has_frame(False)
            if first is None:
                first = btn
                btn.set_active(True)
            else:
                btn.set_group(first)
            btn.connect("toggled", self._on_rail, key)
            navbox.append(btn)
            self.rail_btns[key] = btn
        navsw = Gtk.ScrolledWindow()
        navsw.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        navsw.set_child(navbox)
        navsw.set_vexpand(True)
        rail.append(navsw)
        self.scan_label = Gtk.Label(xalign=0, wrap=True)
        self.scan_label.add_css_class("statusline")
        rail.append(self.scan_label)
        rail.append(self._build_tape_row())
        folders = Gtk.Button(label="Folders…")
        folders.add_css_class("ghost")
        folders.connect("clicked", lambda *_: self.choose_folder())
        rail.append(folders)
        sleep = Gtk.MenuButton(label=f"{GLYPH_SLEEP}  Sleep")
        sleep.add_css_class("ghost")
        sleep.set_tooltip_text("Sleep timer")
        menu = Gio.Menu()
        for mins in (15, 30, 45, 60, 90):
            menu.append(f"Stop in {mins} minutes", f"win.sleep::{mins}")
        menu.append("Cancel sleep timer", "win.sleep::0")
        sleep.set_menu_model(menu)
        rail.append(sleep)
        act = Gio.SimpleAction.new("sleep", GLib.VariantType.new("s"))
        act.connect("activate", self._on_sleep)
        self.add_action(act)
        return rail

    # ══ THE TAPE ROW ══════════════════════════════════════════ TRK-3831 ══
    #
    # The third surface, after the bar lamp (TRK-3830) and Settings > Sound
    # (TRK-3821), and the one he is most likely to be looking at -- it sits
    # directly under the rail row that filters the library to what the tape
    # kept. `docs/CONTRACT_TAPE_CONTROL.md` is the whole interface and
    # nothing here reads nyxus-tape's source.
    #
    # ⚠ EVERY WORD HERE IS COMPUTED FROM THE DAEMON'S OWN FILE. Nothing is
    # hardcoded, nothing is remembered from a press, and no settings key is
    # involved. The owner's complaint on 2026-09-08 was precisely that he
    # could not tell whether it was on; an indicator that said "On" because
    # a preference said so would be a worse answer than none at all.
    #
    # ⚠ AND IT DOES NOT MOVE OPTIMISTICALLY. The press spawns `--toggle` and
    # the WATCHED FILE moves the visual. If arming fails the row stays off --
    # the difference between a control and a dead toggle, which
    # `HardwareCaps.qml` carries as a standing mandate for this build.
    def _build_tape_row(self) -> Gtk.Widget:
        self.tape_btn = Gtk.Button()
        self.tape_btn.add_css_class("ghost")
        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.tape_lamp = Gtk.Box()
        self.tape_lamp.add_css_class("tapelamp")
        self.tape_lamp.set_valign(Gtk.Align.CENTER)
        box.append(self.tape_lamp)
        self.tape_word = Gtk.Label(xalign=0)
        self.tape_word.add_css_class("tapeword")
        self.tape_word.set_ellipsize(Pango.EllipsizeMode.END)
        box.append(self.tape_word)
        self.tape_btn.set_child(box)
        self.tape_btn.connect("clicked", self._on_tape_toggle)
        self._tape_tick = 0

        # ⚠ GATED ON THE TOOLS, AND IT SAYS WHY WHEN THEY ARE MISSING. A
        # control that is present and does nothing is worse than one that
        # explains itself. The same binaries `nyxus-tape --probe` reports on,
        # tested the way it tests them, with no process spawned.
        missing = [t for t in ("parec", "playerctl", "ffmpeg", "nyxus-tape")
                   if shutil.which(t) is None]
        if missing:
            self.tape_btn.set_sensitive(False)
            self.tape_word.set_text("Keeping unavailable")
            self.tape_btn.set_tooltip_text(
                "Cannot keep songs on this machine: %s not installed."
                % ", ".join(missing))
            return self.tape_btn

        # ⚠ WATCHED, NOT POLLED -- the contract asks for that in as many
        # words. The timer below is NOT a poll of the file: it re-tests the
        # HEARTBEAT against the clock, which no file change can announce,
        # because a killed daemon stops writing rather than writing
        # something. It runs only while the file claims armed, so an idle
        # library with the tape off ticks nothing at all.
        try:
            gfile = Gio.File.new_for_path(str(TAPE_STATE))
            self._tape_mon = gfile.monitor_file(Gio.FileMonitorFlags.NONE,
                                                None)
            self._tape_mon.connect("changed", lambda *_: self._tape_refresh())
        except Exception:
            self._tape_mon = None
        self._tape_refresh()
        return self.tape_btn

    def _tape_read(self) -> dict:
        """The daemon's state, corrected against its heartbeat.

        Never raises and never warns. A missing file means OFF -- the shipped
        state of a fresh machine, not an error, and the contract says it must
        not print.
        """
        doc = {}
        try:
            with open(TAPE_STATE, encoding="utf-8") as fh:
                doc = json.load(fh)
            if not isinstance(doc, dict):
                doc = {}
        except Exception:
            doc = {}
        flag = doc.get("armed") is True
        beat = float(doc.get("beat") or 0)
        beating = beat > 0 and (time.time() - beat) < TAPE_STALE_SEC
        armed = flag and beating
        taping = (doc.get("taping") or "") if armed else ""
        if armed:
            phase = "keeping" if taping else "waiting"
        else:
            # ⚠ THE FOURTH STATE, AND IT IS THE ONE THAT BIT HIM. The flag
            # still says armed and the heartbeat is dead: the tape was left
            # ON and its daemon is gone. Drawing that as a plain "off" is
            # exactly what stopped him working out why a song he played on
            # 2026-09-07 was never kept -- the machine had rebooted at 03:09
            # and nothing restarts the daemon (TRK-3959 adds `--resume`).
            phase = "stopped" if flag else "off"
        return {"phase": phase, "taping": taping,
                "kept": int(doc.get("kept") or 0),
                "last": doc.get("last") or "",
                "dir": doc.get("dir") or str(KEEPS_DIR)}

    # ⚠ ONE SPELLING OF THESE WORDS, SHARED WITH THE OTHER TWO SURFACES.
    # `shell/TapeState.qml` publishes the identical four, and the contract
    # asks for the same sentence rather than a third description of one fact.
    TAPE_WORDS = {
        "keeping": "Keeping this song",
        "waiting": "On \u2014 starts with the next song",
        "stopped": "Off \u2014 the tape stopped on its own",
        "off":     "Keep the songs I play",
    }

    def _tape_refresh(self) -> bool:
        st = self._tape_read()
        phase = st["phase"]
        for cls in ("armed", "keeping", "stopped"):
            self.tape_lamp.remove_css_class(cls)
        if phase == "keeping":
            self.tape_lamp.add_css_class("keeping")
        elif phase == "waiting":
            self.tape_lamp.add_css_class("armed")
        elif phase == "stopped":
            self.tape_lamp.add_css_class("stopped")
        self.tape_word.set_text(self.TAPE_WORDS[phase])
        if phase in ("keeping", "waiting"):
            self.tape_word.add_css_class("on")
        else:
            self.tape_word.remove_css_class("on")

        # The tooltip carries what the contract asks a surface to show and a
        # rail row has no width for: the count, the last song, the folder.
        tip = [self.TAPE_WORDS[phase]]
        if phase == "keeping" and st["taping"]:
            tip[0] = "Keeping: %s" % st["taping"]
        if phase == "stopped":
            tip.append("Press to start keeping again.")
        if st["kept"]:
            tip.append("%d kept since it was last armed." % st["kept"])
        if st["last"]:
            tip.append("Last kept: %s" % st["last"])
        tip.append(st["dir"])
        self.tape_btn.set_tooltip_text("\n".join(tip))

        want = phase in ("keeping", "waiting")
        if want and not self._tape_tick:
            self._tape_tick = GLib.timeout_add_seconds(5, self._tape_refresh)
            return GLib.SOURCE_REMOVE
        if not want and self._tape_tick:
            GLib.source_remove(self._tape_tick)
            self._tape_tick = 0
            return GLib.SOURCE_REMOVE
        return GLib.SOURCE_CONTINUE if want else GLib.SOURCE_REMOVE

    def _on_tape_toggle(self, *_a):
        # ⚠ `--toggle`, NEVER --arm/--disarm. The daemon decides which way the
        # press goes from the state IT published, so a surface a second out of
        # date cannot drive the tape into the wrong state. The bar lamp and
        # Settings spawn this identical line. And nothing here writes
        # tape.json -- one writer is why the three surfaces agree.
        try:
            subprocess.Popen(["nyxus-tape", "--toggle"],
                             stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
        except Exception:
            pass

    # TRK-3819 — "kept" is a rail row, not a stack page: it is the Songs page
    # with the library scoped to what the tape kept. Same list, same sorter,
    # same search box — a second list is how two views of one library start
    # disagreeing about what is in it.
    @staticmethod
    def _rail_target(key: str) -> tuple[str, str]:
        return ("songs", "kept") if key == "kept" else (key, "all")

    def _on_rail_search(self, entry):
        text = entry.get_text()
        if self.stack.get_visible_child_name() == "albums":
            # on the shelf, the rail search narrows the shelf
            self.p_albums.set_needle(text)
            return
        if not text:
            return
        self.p_library.search.set_text(text)
        self.show_page("songs")

    def _on_rail(self, btn, key):
        if btn.get_active():
            page, scope = self._rail_target(key)
            if page == "songs":
                self.p_library.set_scope(scope)
            self.stack.set_visible_child_name(page)

    def show_page(self, name: str):
        if name in {k for k, _l, _g in self.RAIL}:
            page, scope = self._rail_target(name)
            if page == "songs":
                self.p_library.set_scope(scope)
            self.stack.set_visible_child_name(page)
            btn = self.rail_btns.get(name)
            if btn and not btn.get_active():
                btn.set_active(True)
        else:
            self.stack.set_visible_child_name(name)

    def open_album(self, name: str, artist: str, tracks: list[Track]):
        self.p_album.show_album(name, artist, tracks)
        self.stack.set_visible_child_name("album")

    def _on_page(self, *_a):
        name = self.stack.get_visible_child_name()
        if name == "tone":
            self.p_mixer.start()
        else:
            self.p_mixer.stop()
        if name == "care":
            self.p_dupes.reload()
        if name == "mixes":
            self.p_mixes.reload_mixes()
        if name == "queue":
            self.p_queue.reload()
        if name == "home":
            self.p_home.reload()
        if name == "albums":
            self.p_albums.reload()
        if name == "now":
            self.p_now.reload()
        # The art backdrop belongs to the pages that are ABOUT the record:
        # the player, the shelf and an album. The list pages keep the floor.
        self.backdrop.set_visible(name in ("now", "home", "album"))
        # ⚠ THE BOTTOM BAR HIDES ON THIS PAGE AND ONLY ON THIS PAGE.
        # Photographed on his machine 2026-09-07: the Now Playing panel and
        # the bar underneath it showed the SAME cover, the SAME title and
        # TWO identical transports, one above the other. The bar exists so
        # you can pause without leaving the library; on the page whose whole
        # subject is the transport it is a duplicate, and it was eating
        # ~110 px of the height the artwork and the lyrics wanted.
        self.nowbar.set_visible(name != "now")

    # ── now playing ───────────────────────────────────────────────────
    def _build_now_playing(self) -> Gtk.Widget:
        wrap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        wrap.add_css_class("nowbar")

        self.vis = Visualiser()
        self.vis.add_css_class("vis")
        self.vis.set_visible(bool(self.settings["visualiser"]))
        wrap.append(self.vis)

        self.lyric = Gtk.Label(label="", xalign=0.5)
        self.lyric.add_css_class("lyric")
        self.lyric.set_ellipsize(Pango.EllipsizeMode.END)
        self.lyric.set_visible(False)
        wrap.append(self.lyric)

        # ⚠ THE BAR'S MINIMUM WIDTH IS THE WINDOW'S MINIMUM WIDTH. Measured on
        # his forced 1080 px window: rail 220 + this row at 903 = 1123, and
        # the whole content column was clipped 43 px off the right edge --
        # the album grid's fourth tile, the header's count, all of it. Every
        # fixed width in here is sized so the row fits in 820.
        row = Gtk.Box(spacing=10)
        row.set_margin_start(12)
        row.set_margin_end(12)
        row.set_margin_top(8)
        row.set_margin_bottom(10)

        self.np_sleeve = Sleeve(52)
        self.np_sleeve.set_valign(Gtk.Align.CENTER)
        row.append(self.np_sleeve)

        text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        text.set_valign(Gtk.Align.CENTER)
        text.set_size_request(150, -1)
        self.np_title = Gtk.Label(label="Nothing on the platter", xalign=0)
        self.np_title.add_css_class("np-title")
        self.np_title.set_ellipsize(Pango.EllipsizeMode.END)
        self.np_title.set_max_width_chars(18)
        text.append(self.np_title)
        self.np_artist = Gtk.Label(label="", xalign=0)
        self.np_artist.add_css_class("np-artist")
        self.np_artist.set_ellipsize(Pango.EllipsizeMode.END)
        self.np_artist.set_max_width_chars(22)
        text.append(self.np_artist)
        row.append(text)

        centre = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        centre.set_hexpand(True)
        centre.set_valign(Gtk.Align.CENTER)

        controls = Gtk.Box(spacing=2)
        controls.set_halign(Gtk.Align.CENTER)
        self.b_shuffle = icon_button(GLYPH_SHUFFLE, "Shuffle")
        self.b_shuffle.connect(
            "clicked", lambda *_: self.set_shuffle(not self.settings["shuffle"]))
        controls.append(self.b_shuffle)
        prev = icon_button(GLYPH_PREV, "Previous")
        prev.connect("clicked", lambda *_: self.engine.previous())
        controls.append(prev)
        self.b_play = Gtk.Button(label=GLYPH_PLAY)
        self.b_play.add_css_class("playpause")
        self.b_play.set_tooltip_text("Play / pause  (Space)")
        self.b_play.connect("clicked", lambda *_: self.engine.toggle())
        controls.append(self.b_play)
        nxt = icon_button(GLYPH_NEXT, "Next")
        nxt.connect("clicked", lambda *_: self.engine.next())
        controls.append(nxt)
        self.b_repeat = icon_button(GLYPH_REPEAT, "Repeat")
        self.b_repeat.connect("clicked", lambda *_: self._cycle_repeat())
        controls.append(self.b_repeat)
        self.b_love = icon_button(GLYPH_HEART, "Love this track")
        self.b_love.connect("clicked", lambda *_: self._love_current())
        controls.append(self.b_love)

        # ══ THE LYRICS BUTTON ═══════════════════════════════ TRK-3981 ══
        #
        # Owner, 2026-09-08, after a night of looking for lyrics that were
        # never anywhere he could press: "well i want a button on the music
        # pop up and app". This is the app half; MediaCrest.qml is the popup.
        #
        # ⚠ IT IS ON THE BAR, WHICH IS THE ONE PIECE OF CHROME ON EVERY
        # OTHER PAGE. The lyric sheet has existed on Now Playing since
        # TRK-3856 and he never found it, because reaching it meant knowing
        # that a page called "Now Playing" is also where lyrics live. The
        # bar is visible on Home, Songs, Albums, Queue, Mixes, Tone and
        # Care -- every page except the one this button goes to, which is
        # exactly the set of places from which it is worth pressing.
        #
        # ⚠ AND IT IS NOT A TOGGLE. It goes somewhere; it does not hold a
        # state. `show_page` already handles the rail button and the page
        # switch together, so this cannot leave the rail pointing at a page
        # the stack is not showing.
        self.b_lyrics = Gtk.Button(label="Lyrics")
        self.b_lyrics.add_css_class("lyricbtn")
        self.b_lyrics.set_has_frame(False)
        self.b_lyrics.set_valign(Gtk.Align.CENTER)
        self.b_lyrics.set_tooltip_text(
            "Show the lyrics for what is playing")
        self.b_lyrics.connect("clicked", lambda *_: self._flip_lyrics(True))
        controls.append(self.b_lyrics)
        centre.append(controls)

        seekrow = Gtk.Box(spacing=8)
        self.l_pos = Gtk.Label(label="0:00")
        self.l_pos.add_css_class("np-time")
        seekrow.append(self.l_pos)
        self.seek = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 0, 1000, 1)
        self.seek.add_css_class("seek")
        self.seek.set_draw_value(False)
        self.seek.set_hexpand(True)
        gest = Gtk.GestureClick()
        gest.connect("pressed", lambda *_: setattr(self, "_seeking", True))
        gest.connect("released", lambda *_: self._commit_seek())
        self.seek.add_controller(gest)
        seekrow.append(self.seek)
        self.l_dur = Gtk.Label(label="0:00")
        self.l_dur.add_css_class("np-time")
        seekrow.append(self.l_dur)
        centre.append(seekrow)
        row.append(centre)

        volbox = Gtk.Box(spacing=6)
        volbox.set_valign(Gtk.Align.CENTER)
        self.b_vis = Gtk.ToggleButton(label=GLYPH_VIS)
        self.b_vis.add_css_class("transport")
        self.b_vis.set_active(bool(self.settings["visualiser"]))
        self.b_vis.set_tooltip_text("Spectrum analyser")
        self.b_vis.connect("toggled", self._on_vis_toggle)
        volbox.append(self.b_vis)
        self.b_mute = icon_button(GLYPH_VOL, "Mute")
        self.b_mute.connect("clicked", lambda *_: self._toggle_mute())
        volbox.append(self.b_mute)
        self.vol = Gtk.Scale.new_with_range(
            Gtk.Orientation.HORIZONTAL, 0, 100, 1)
        self.vol.set_draw_value(False)
        self.vol.set_size_request(84, -1)
        self.vol.set_value(self.engine.volume() * 100)
        self.vol.connect("value-changed", self._on_volume)
        volbox.append(self.vol)
        row.append(volbox)

        wrap.append(row)
        self._sync_toggles()
        self._sync_mute()
        return wrap

    # ── engine wiring ─────────────────────────────────────────────────
    def _wire_engine(self):
        self.engine.connect("track", self._on_track)
        self.engine.connect("state", self._on_state)
        self.engine.connect("spectrum", lambda _e, mags: self.vis.feed(mags))
        self.engine.connect("error", lambda _e, msg: self.toast(msg))

    def _on_track(self, _engine, track):
        if track is None:
            self.np_title.set_text("Nothing on the platter")
            self.np_title.remove_css_class("playing-now")
            self.np_artist.set_text("")
            self.np_sleeve.set_art("")
            self.backdrop.set_art("")
            self.l_dur.set_text("0:00")
            self._lrc = []
            self.lyric.set_visible(False)
            self._sync_love()
            self._mark_playing()
            self.p_now.reload()
            return
        self.np_title.set_text(track.title)
        self.np_title.add_css_class("playing-now")
        self.np_artist.set_text(
            " — ".join(x for x in (track.artist, track.album) if x)
            or "Unknown artist")
        self.set_title(f"{track.label()} — Media")
        self._load_art(track)
        self._load_lyrics(track)
        self.remember_recent(track)
        self._sync_love()
        self.p_queue.reload()
        self._mark_playing()
        self.p_now.reload()
        if self.stack.get_visible_child_name() == "home":
            self.p_home.reload()

    def _load_art(self, track: Track):
        path = resolve_art(track)
        self.np_sleeve.set_art(path, f"{track.title} {track.artist}")
        self.backdrop.set_art(path)

    def _mark_playing(self):
        self.p_library.mark_playing()
        self.p_album.mark_playing()
        self.p_home.mark_playing()
        if self.stack.get_visible_child_name() == "queue":
            self.p_queue.reload()

    def _load_lyrics(self, track: Track):
        self._lrc = []
        path = find_lrc(track)
        if not path:
            self.lyric.set_visible(False)
            return
        try:
            self._lrc = parse_lrc(Path(path).read_text(encoding="utf-8",
                                                       errors="replace"))
        except OSError:
            self._lrc = []
        self.lyric.set_visible(bool(self._lrc))

    def _on_state(self, _engine, state):
        self.b_play.set_label(GLYPH_PAUSE if state == "playing" else GLYPH_PLAY)
        self.p_now.set_state(state)
        self.vis.active = (state == "playing")

    # ── periodic ──────────────────────────────────────────────────────
    def _tick(self):
        dur = self.engine.duration()
        pos = self.engine.position()
        self.l_pos.set_text(clock(pos))
        self.l_dur.set_text(clock(dur))
        if not self._seeking and dur > 0:
            self.seek.set_value(max(0, min(1000, pos / dur * 1000)))
        if self._lrc:
            line = lrc_at(self._lrc, pos)
            self.lyric.set_text(line)
            self.lyric.set_visible(bool(line))
        # ⚠ ONLY WHEN IT IS THE VISIBLE PAGE. The lyric cursor walks a list
        # of labels and the queue redraw is not free; doing either for a page
        # nobody is looking at is the kind of cost that shows up as a stutter
        # in the library six weeks later.
        if self.stack.get_visible_child_name() == "now":
            self.p_now.tick(pos, dur)
        return True

    def _commit_seek(self):
        dur = self.engine.duration()
        if dur > 0:
            self.engine.seek(self.seek.get_value() / 1000.0 * dur)
            self.mpris.emit_seeked()
        self._seeking = False

    # ── controls ──────────────────────────────────────────────────────
    def _on_volume(self, scale):
        self.engine.set_volume(scale.get_value() / 100.0)
        self._sync_mute()
        self.mpris.changed_options()

    def sync_volume(self):
        self.vol.set_value(self.engine.volume() * 100)
        self._sync_mute()

    def _toggle_mute(self):
        self.engine.toggle_mute()
        self.sync_volume()
        self.mpris.changed_options()

    def _sync_mute(self):
        muted = self.engine.volume() <= 0.001
        self.b_mute.set_label(GLYPH_MUTE if muted else GLYPH_VOL)
        self.b_mute.set_tooltip_text("Unmute" if muted else "Mute")

    def _on_vis_toggle(self, btn):
        self.settings["visualiser"] = btn.get_active()
        self.vis.set_visible(btn.get_active())

    def set_shuffle(self, on: bool):
        self.settings["shuffle"] = bool(on)
        self.engine._reshuffle(self.engine.index)
        self._sync_toggles()
        self.mpris.changed_options()

    def _cycle_repeat(self):
        cur = self.settings["repeat"]
        nxt = REPEAT_MODES[(REPEAT_MODES.index(cur) + 1) % len(REPEAT_MODES)]
        self.set_repeat(nxt)

    def set_repeat(self, mode: str):
        self.settings["repeat"] = mode if mode in REPEAT_MODES else "off"
        self._sync_toggles()
        self.mpris.changed_options()

    def _sync_toggles(self):
        shuffle_on = bool(self.settings["shuffle"])
        self.b_shuffle.set_css_classes(
            ["transport", "on"] if shuffle_on else ["transport"])
        mode = self.settings["repeat"]
        self.b_repeat.set_label(
            GLYPH_REPEAT_ONE if mode == "one" else GLYPH_REPEAT)
        self.b_repeat.set_css_classes(
            ["transport", "on"] if mode != "off" else ["transport"])
        self.b_repeat.set_tooltip_text(
            {"off": "Repeat: off", "all": "Repeat: all",
             "one": "Repeat: this track"}[mode])
        if hasattr(self, "p_now"):
            self.p_now.sync_toggles()

    def is_loved(self, path: str) -> bool:
        return path in (self.settings["loved"] or [])

    def toggle_love(self, track: Track):
        if not track:
            return
        loved = list(self.settings["loved"] or [])
        if track.path in loved:
            loved.remove(track.path)
        else:
            loved.insert(0, track.path)
        self.settings["loved"] = loved
        self._sync_love()

    def _love_current(self):
        if self.engine.current:
            self.toggle_love(self.engine.current)
            self.toast("Loved" if self.is_loved(self.engine.current.path)
                       else "Unloved")
            if self.stack.get_visible_child_name() == "home":
                self.p_home.reload()

    def _sync_love(self):
        t = self.engine.current
        on = bool(t and self.is_loved(t.path))
        self.b_love.set_label(GLYPH_HEART_ON if on else GLYPH_HEART)
        self.b_love.set_css_classes(
            ["transport", "on"] if on else ["transport"])
        if hasattr(self, "p_now"):
            self.p_now.sync_love()

    def remember_recent(self, track: Track):
        if not track:
            return
        paths = [p for p in (self.settings["recent_paths"] or [])
                 if p != track.path]
        paths.insert(0, track.path)
        self.settings["recent_paths"] = paths[:24]

    def _on_sleep(self, _action, param):
        mins = int(param.get_string())
        if self._sleep_timer:
            GLib.source_remove(self._sleep_timer)
            self._sleep_timer = 0
        if mins <= 0:
            self.toast("Sleep timer cancelled")
            return
        self._sleep_timer = GLib.timeout_add_seconds(
            mins * 60, self._sleep_fire)
        self.toast(f"Playback will stop in {mins} minutes")

    def _sleep_fire(self):
        self.engine.pause()
        self.toast("Sleep timer — playback stopped")
        self._sleep_timer = 0
        return False

    # ── shortcuts + drop ──────────────────────────────────────────────
    def _install_shortcuts(self):
        ctl = Gtk.ShortcutController()
        ctl.set_scope(Gtk.ShortcutScope.GLOBAL)

        def add(accel, fn):
            ctl.add_shortcut(Gtk.Shortcut.new(
                Gtk.ShortcutTrigger.parse_string(accel),
                Gtk.CallbackAction.new(lambda *_: (fn(), True)[1])))

        add("space", self.engine.toggle)
        add("<Control>Right", self.engine.next)
        add("<Control>Left", self.engine.previous)
        add("Right", lambda: self.engine.seek(self.engine.position() + 5))
        add("Left", lambda: self.engine.seek(max(0, self.engine.position() - 5)))
        add("<Control>m", self._toggle_mute)
        add("<Control>h", self._love_current)
        add("<Control>f", lambda: (
            self.show_page("songs"),
            self.p_library.search.grab_focus()))
        add("<Control>r", self.rescan)
        add("<Control>s", lambda: self.set_shuffle(not self.settings["shuffle"]))
        add("<Control>l", self._cycle_repeat)
        add("l", self._flip_lyrics)
        add("<Control>q", self.close)
        # TRK-3819 — derived from RAIL rather than a second copy of it. The
        # hand-written tuple that used to sit here went stale the instant a
        # rail row was added: Alt+3 would still have opened Mixes while the
        # third row on the rail was Kept.
        for i, (key, _label, _group) in enumerate(self.RAIL):
            add(f"<Alt>{i + 1}", lambda n=key: self.show_page(n))
        self.add_controller(ctl)

    def _install_drop(self):
        drop = Gtk.DropTarget.new(Gio.File, Gdk.DragAction.COPY)
        try:
            drop.set_gtypes([Gdk.FileList.__gtype__, Gio.File.__gtype__])
        except Exception:
            pass
        drop.connect("drop", self._on_drop)
        self.add_controller(drop)

    def _on_drop(self, _t, value, _x, _y):
        paths: list[str] = []
        files = []
        if hasattr(value, "get_files"):
            try:
                files = list(value.get_files() or [])
            except Exception:
                files = []
        elif isinstance(value, Gio.File):
            files = [value]
        for f in files:
            try:
                p = f.get_path()
            except Exception:
                p = None
            if p:
                paths.append(p)
        if paths:
            self.play_paths(paths)
            return True
        return False

    def _flip_lyrics(self, force_on: bool = False):
        """`L` / the bar's Lyrics button: turn the Now Playing hero over.
        From another page it goes to Now Playing first, so the flip is seen."""
        on_now = self.stack.get_visible_child_name() == "now"
        if not on_now:
            self.show_page("now")
        if force_on or not on_now:
            self.p_now.set_flip(True)
        else:
            self.p_now.toggle_flip()

    # ── library ───────────────────────────────────────────────────────
    def rescan(self):
        self.scan_label.set_text("scanning…")
        if getattr(self.library, "_scanning", False):
            # A scan is already running; run another when it lands so a keep
            # that arrived mid-scan is not missed.
            self._rescan_pending = True
            return
        self.library.scan_async()

    # ── LIVE LIBRARY ──────────────────────────────────── redesign 09-08 ──
    # The app used to scan at launch and on Rescan only, so a song the tape
    # kept while the window was open did not exist until a relaunch. GTK's
    # file monitor is not recursive, so two things are watched: the Keeps
    # root (new artist folders land there) and the tape's own index,
    # keeps.json, which it rewrites on EVERY keep -- plus the cover ledger
    # nyxus-keeps-art writes when it re-muxes art in place. Any of them
    # moving schedules ONE rescan 3 s later; a burst collapses into one.
    # The rescan is the existing path: library.json is keyed on mtime+size,
    # so a re-muxed file is re-read and its new cover re-extracted under a
    # new hash, and `resolve_art()` follows the Track's fresh `art`.
    KEEPS_DEBOUNCE_S = 3

    def _install_keeps_watch(self):
        self._keeps_mons = []
        self._keeps_timer = 0
        self._rescan_pending = False
        targets = [
            (KEEPS_DIR, True),
            (DATA_DIR / "keeps.json", False),
            (DATA_DIR / "cover-ledger.json", False),
        ]
        for path, is_dir in targets:
            try:
                gfile = Gio.File.new_for_path(str(path))
                if is_dir:
                    if not path.is_dir():
                        continue
                    mon = gfile.monitor_directory(Gio.FileMonitorFlags.NONE, None)
                else:
                    mon = gfile.monitor_file(Gio.FileMonitorFlags.NONE, None)
                mon.connect("changed", self._on_keeps_changed)
                self._keeps_mons.append(mon)
            except Exception:
                continue

    def _on_keeps_changed(self, _mon, gfile, _other, event):
        # Only events that mean "the library is different now". A hint that
        # the tape is still writing a file is not one of them.
        if event not in (Gio.FileMonitorEvent.CHANGES_DONE_HINT,
                         Gio.FileMonitorEvent.CREATED,
                         Gio.FileMonitorEvent.DELETED,
                         Gio.FileMonitorEvent.MOVED_IN,
                         Gio.FileMonitorEvent.MOVED_OUT,
                         Gio.FileMonitorEvent.RENAMED,
                         Gio.FileMonitorEvent.ATTRIBUTE_CHANGED):
            return
        try:
            name = gfile.get_basename() or ""
        except Exception:
            name = ""
        # the tape writes `.tmp` then renames; the rename is what counts
        if name.endswith(".tmp") and event != Gio.FileMonitorEvent.RENAMED:
            return
        if self._keeps_timer:
            GLib.source_remove(self._keeps_timer)
        self._keeps_timer = GLib.timeout_add_seconds(
            self.KEEPS_DEBOUNCE_S, self._keeps_fire)

    def _keeps_fire(self):
        self._keeps_timer = 0
        if os.environ.get("NYXUS_MEDIA_DEBUG"):
            print("live-library: change under Keeps -> rescan", file=sys.stderr)
        self.rescan()
        return GLib.SOURCE_REMOVE

    def _on_scan_progress(self, _lib, done, total, name):
        self.scan_label.set_text(f"scanning {done}/{total} · {name[:28]}")

    def _on_scan_done(self, _lib):
        self.scan_label.set_text("")
        # ⚠ A LIVE RESCAN MUST NOT YANK THE PAGE YOU ARE ON. The watch fires
        # for every keep and every cover re-mux; if nothing the views show
        # has changed, the lists keep their scroll and their selection.
        sig = tuple((t.path, t.mtime, t.size, t.art)
                    for t in self.library.tracks)
        changed = sig != getattr(self, "_lib_sig", None)
        self._lib_sig = sig
        if changed:
            self.refresh_library_view()
            self.p_dupes.reload()
            self.p_mixes.reload_mixes()
            self.p_home.reload()
            self.p_albums.reload()
            self.p_queue.reload()
        else:
            self._mark_playing()
        if self.engine.current is not None:
            # a re-muxed cover: follow the fresh art everywhere it shows
            fresh = next((t for t in self.library.tracks
                          if t.path == self.engine.current.path), None)
            if fresh is not None and fresh.art != self.engine.current.art:
                self.engine.current.art = fresh.art
                self._load_art(self.engine.current)
                self.p_now._track_key = ""
                self.p_now.reload()
        if getattr(self, "_rescan_pending", False):
            self._rescan_pending = False
            GLib.idle_add(lambda: (self.rescan(), False)[1])
        n = len(self.library.tracks)
        if n == 0:
            self.toast("No music found. Use Folders… to point at your library.")
            return
        if not self.engine.queue:
            self.engine.queue = self.library.visible()
            self.engine.index = -1
            self.engine._reshuffle(-1)

    def refresh_library_view(self):
        self.p_library.reload(self.library.visible())
        # a rebuilt store is a rebuilt view: force the next scan to compare
        # against what is actually on screen
        self._lib_sig = tuple((t.path, t.mtime, t.size, t.art)
                              for t in self.library.tracks)

    def choose_folder(self):
        dialog = Gtk.FileDialog()
        dialog.set_title("Add a music folder")

        def done(dlg, res):
            try:
                folder = dlg.select_folder_finish(res)
            except GLib.Error:
                return
            if folder is None:
                return
            path = folder.get_path()
            folders = list(self.settings["folders"])
            if path and path not in folders:
                folders.append(path)
                self.settings["folders"] = folders
                self.rescan()

        dialog.select_folder(self, None, done)

    # ── playback entry points ─────────────────────────────────────────
    def play_tracks(self, tracks: list[Track], index: int):
        if not tracks:
            return
        self.engine.set_queue(tracks, index)
        self.p_queue.reload()

    def play_paths(self, paths: list[str]):
        """Play files or folders handed in on the command line, over
        MPRIS OpenUri, or dropped on the window."""
        files: list[str] = []
        for p in paths:
            p = os.path.abspath(os.path.expanduser(p))
            if os.path.isdir(p):
                for dirpath, _d, names in os.walk(p):
                    files += [os.path.join(dirpath, n) for n in sorted(names)
                              if os.path.splitext(n)[1].lower() in AUDIO_EXT]
            elif os.path.splitext(p)[1].lower() in AUDIO_EXT:
                files.append(p)
        if not files:
            return
        known = {t.path: t for t in self.library.tracks}
        tracks = [known.get(f) or Track(f, {"title": Path(f).stem})
                  for f in files]
        self.play_tracks(tracks, 0)
        self.library.enrich_async(tracks, self._on_track_enriched)

    def _on_track_enriched(self, track: Track):
        if self.engine.current is track:
            self._on_track(self.engine, track)
            self.mpris.changed_track()

    # ── mixes integration ─────────────────────────────────────────────
    def add_selection_to_mix(self, tracks: list[Track]):
        if not tracks:
            self.toast("Select some tracks first")
            return
        names = self.p_mixes.mixes.names()
        if not names:
            self.ask_text(
                "New mix", f"Name a mix for {plural(len(tracks), 'track')}",
                "My mix",
                lambda name: self._add_to_new_mix(name, tracks))
            return

        dialog = Gtk.AlertDialog()
        dialog.set_message(f"Add {plural(len(tracks), 'track')} to which mix?")
        dialog.set_buttons(names + ["New mix…", "Cancel"])
        dialog.set_cancel_button(len(names) + 1)
        dialog.set_default_button(0)

        def chosen(dlg, res):
            try:
                idx = dlg.choose_finish(res)
            except GLib.Error:
                return
            if idx < len(names):
                self.p_mixes.add_tracks(tracks, names[idx])
                self.toast(f"Added {plural(len(tracks), 'track')} to “{names[idx]}”")
            elif idx == len(names):
                self.ask_text(
                    "New mix", f"Name a mix for {plural(len(tracks), 'track')}",
                    "My mix", lambda name: self._add_to_new_mix(name, tracks))

        dialog.choose(self, None, chosen)

    def _add_to_new_mix(self, name: str, tracks: list[Track]):
        name = (name or "").strip()
        if not name:
            return
        self.p_mixes.mixes.save(name, [])
        self.p_mixes.add_tracks(tracks, name)
        self.toast(f"Created “{name}” with {plural(len(tracks), 'track')}")

    # ── small dialogs ─────────────────────────────────────────────────
    def ask_text(self, title: str, prompt: str, default: str, on_ok):
        dlg = Gtk.Window(transient_for=self, modal=True, title=title)
        dlg.set_default_size(380, -1)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.set_margin_top(16)
        box.set_margin_bottom(16)
        box.set_margin_start(16)
        box.set_margin_end(16)
        lbl = Gtk.Label(label=prompt, xalign=0)
        lbl.add_css_class("subtitle")
        box.append(lbl)
        entry = Gtk.Entry()
        entry.set_text(default)
        entry.select_region(0, -1)
        box.append(entry)
        row = Gtk.Box(spacing=8)
        row.set_halign(Gtk.Align.END)
        cancel = Gtk.Button(label="Cancel")
        cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: dlg.close())
        row.append(cancel)
        ok = Gtk.Button(label="OK")
        ok.add_css_class("cta")

        def accept(*_a):
            text = entry.get_text()
            dlg.close()
            on_ok(text)

        ok.connect("clicked", accept)
        entry.connect("activate", accept)
        row.append(ok)
        box.append(row)
        dlg.set_child(box)
        apply_glass(dlg, EXTRA_CSS)
        dlg.present()

    def confirm(self, message: str, detail: str, ok_label: str, on_ok):
        dialog = Gtk.AlertDialog()
        dialog.set_message(message)
        dialog.set_detail(detail)
        dialog.set_buttons(["Cancel", ok_label])
        dialog.set_cancel_button(0)
        dialog.set_default_button(0)

        def chosen(dlg, res):
            try:
                if dlg.choose_finish(res) == 1:
                    on_ok()
            except GLib.Error:
                pass

        dialog.choose(self, None, chosen)

    def toast(self, text: str):
        self.scan_label.set_text(text)
        GLib.timeout_add_seconds(
            5, lambda: (self.scan_label.set_text("")
                        if self.scan_label.get_text() == text else None) or False)

    def _on_close(self, *_a):
        self.library.cancel()
        try:
            self.engine.player.set_state(Gst.State.NULL)
        except Exception:
            pass
        self.mpris.shutdown()
        self.settings.save()
        return False


# ═══════════════════════════════════════════════════════════════════════
#  application
# ═══════════════════════════════════════════════════════════════════════

class App(Gtk.Application):

    def __init__(self):
        super().__init__(application_id=APP_ID,
                         flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.win: MediaWindow | None = None

    def do_command_line(self, cl):
        args = cl.get_arguments()[1:]
        if self.win is None:
            settings = Settings()
            CONF_DIR.mkdir(parents=True, exist_ok=True)
            DATA_DIR.mkdir(parents=True, exist_ok=True)
            self.win = MediaWindow(self, settings)
            apply_glass(self.win, EXTRA_CSS)
            try:
                from nyxus_chrome import install_chrome
                install_chrome(self.win, page_key="media")
            except Exception:
                pass
            # ⚠ ORDER AND PRIORITY BOTH MATTER, and this cost a screenshot.
            #
            # `apply_glass` loads at PRIORITY_APPLICATION; `install_chrome`
            # loads the universal glass layer at PRIORITY_USER, which is
            # HIGHER. So every rule of ours that names a plain element —
            # `button.playpause`, `.railnav:checked` — was being overruled
            # by the shared layer, and the player rendered with flat dark
            # buttons instead of glacier ice. Photographed before and after.
            #
            # nyxus_palette.install_hud_css exists for exactly this and says
            # so in its own docstring ("outranks the universal nyxus_chrome
            # glass layer ... exactly how nyxus-home/style.py wins the
            # cascade"). Re-installing the SAME string one rung above the
            # chrome is the sanctioned fix; it is not a second stylesheet.
            install_hud_css(EXTRA_CSS)
            self.win.present()
        else:
            self.win.present()
        if args:
            self.win.play_paths(args)
        return 0


def main() -> int:
    return App().run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
