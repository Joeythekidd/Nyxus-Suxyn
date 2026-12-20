#!/usr/bin/env python3
"""
NYXUS Network Usage — libadwaita live per-interface traffic monitor.

GALAXY rev r2

Reads /proc/net/dev directly (no daemon dependency):
    Rates           live RX/TX throughput per interface (1 s poll)
    Graph           the last two minutes of both rates, per interface
    Session         bytes moved and peak rate since this window opened
    Totals          bytes received / transmitted since boot
    Link state      operstate from /sys/class/net/<if>/operstate

Loopback is hidden by default. §9 empty states: if no non-loopback
interface exists the window shows an explicit "No network interfaces"
status page rather than a blank panel.

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import json
import math
import os
import sys
import time
from pathlib import Path

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, GLib, Adw  # noqa: E402
import cairo  # LinearGradient — rule 5 wants a fill, not a wire  # noqa: E402

# ── NYXUS shared chrome (rainbow titles + graffiti walls, system-wide) ──
sys.path.insert(0, str(Path.home() / ".local" / "bin"))
# The SERVED module dir must win: a dev machine can carry a stale root
# /opt/nyxus install that would otherwise shadow every shared module
# (rose-era chrome included). On the image NYXUS_APP_DIR is unset and
# this is /opt/nyxus exactly as before.
sys.path.insert(0, os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
try:
    from nyxus_chrome import install_chrome  # type: ignore
    HAS_CHROME = True
except Exception:
    HAS_CHROME = False

# ⚠ 2026-09-06, the depth ruling. This app was stock libadwaita and nothing
# else: an `Adw.PreferencesPage` of `Adw.PreferencesGroup`s, no `apply_glass`,
# no card class, and no Cairo of its own. Measured on the owner's live session
# before this change, its card sampled #030407 against the ground between two
# cards at #030508 — ΔRGB (0,1,1). That is the Settings defect exactly: a card
# and what it sits on differing by nothing, so the eye reads one sheet.
#
# It also shipped the single sharpest example in `DESIGN_DEPTH_2026-09-06`
# rule 6, and the doc quotes the owner on this very card: download rate,
# upload rate and both totals, four facts, ALL ONE CYAN, so you had to read
# the word "Download" to know which fact you were looking at.
#
# Nothing below hand-paints anything. `apply_glass` brings the widget
# material; `nyxus_appkit.install_depth` brings the panel ground, the ladder
# and the pill; `PAIR_IN` / `PAIR_OUT` are the ruling's two rungs.
# ⚠ THE CELL CONSTRUCTION, AND IT IS IMPORTED RATHER THAN COPIED. Brief §8.1:
# "a sparkline is NOT a polyline" -- `CellSpark` deliberately deleted the 1px
# line and bins by MAXIMUM. `nyxus_cells` is that component transcribed for
# Cairo, once, with the six-cell ceiling and the round-up-off-zero rule
# already in it. Degrading to no trace is the right failure: a graph with no
# marks is obviously broken, whereas a polyline that quietly disagrees with
# every other instrument in the build is the defect this replaces.
try:
    from nyxus_cells import cell_mirror                # noqa: E402
    HAS_CELLS = True
except Exception:                                      # pragma: no cover
    HAS_CELLS = False

try:
    from nyxus_glass import apply_glass, glass_stack  # type: ignore
    HAS_GLASS = True
except Exception:
    HAS_GLASS = False

    def glass_stack(over=()):
        # No material module, no material. An empty declaration block is the
        # right failure: the rules below still parse, the rows fall back to
        # whatever the stock theme paints, and nothing here invents a colour.
        return ""

try:
    from nyxus_appkit import (install_depth, value_label,
                              draw_face, face_rgba,
                              ICE_NAV, ICE_SEAM, ICE_HOVER, ICE_PEAK,
                              PAIR_IN, PAIR_OUT)
    HAS_DEPTH = True
except Exception:
    # ⚠ THE FALLBACK RESOLVES, IT DOES NOT RETYPE (2026-09-07). Six hexes
    # were spelled out here, so this app kept the ladder it was written
    # against after the theme moved. Losing `nyxus_appkit` is no reason to
    # also lose `nyxus_palette`: different module, and the one that owns
    # these values.
    #
    # ⚠ `PAIR_OUT` IS THE ONE THAT STAYS A LITERAL, and deliberately.
    # #52a0ea is `nyxus_appkit`'s own derived upload rung -- rule 6's second
    # colour, computed there from `PAIR_IN` -- and by construction a derived
    # rung is NOT a `theme/accent.json` member. There is no palette name to
    # resolve it to, so the honest fallback is the one rung the palette DOES
    # name, and the pair goes flat rather than the app inventing a colour
    # nobody can trace. A flatter window is the right failure (this file
    # already argues the same thing about the accent ladder).
    HAS_DEPTH = False
    from nyxus_palette import (                        # noqa: E402
        GLACIER, GLACIER_HAIRLINE as ICE_SEAM,
        GLACIER_PRIMARY as ICE_HOVER, GLACIER_PEAK as ICE_PEAK,
        TEAL_GLOW as PAIR_IN, GLACIER_INTERACTIVE as PAIR_OUT,
    )
    ICE_NAV = GLACIER[1]

# ── THE FIELD (2026-09-07) ─────────────────────────────────────────────────
# ⚠ THE DEFECT, MEASURED WITH THE LANE'S RULER — the share of window pixels
# within Manhattan distance 18 of VOID (2, 5, 6). This window scored 42.7%.
# The cause is not this file: `nyxus_glass.glass_stack()` paints `swellGround`
# rgba(2, 4, 5, 0.84) .. rgba(1, 2, 4, 0.93) OVER its own `elevated` floor, so
# ANY surface wearing the material composites to about (2, 4, 6) — Manhattan 2
# from the void. Recomputed here rather than taken on trust: elevated ->
# panelMid -> swellGroundMid lands at (1.5, 4.3, 5.6). That is correct for a
# 40 px chip with a lit edge and wrong for the `.boxed-list` that libadwaita
# hands this app for every interface.
#
# `nyxus_field` draws the window's ground instead: an opaque Cairo field on
# the void->elevated ladder, median exactly ELEVATED (7, 19, 24), floor
# (5, 14, 17) at Manhattan 23, ceiling (21, 33, 38) solved so GREY_TERTIARY
# keeps 7.51:1 against the BRIGHTEST pixel rather than the median. It carries
# NO accent, deliberately: teal_glow is this app's identity AND `PAIR_IN`,
# 0.0 deg apart, and rule 6 outranks identity — a field in the app's own hue
# would put DOWNLOAD's colour behind UPLOAD's trace.
#
# Degrades to a no-op that hands the content back, so a missing module costs
# the field and never the window.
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

# ── THIS APP'S IDENTITY, AND ITS DEPTH LADDER ──────────────────────────────
# Network Usage is TEAL — the SYSTEM family (`APP_ACCENTS["settings"]`), which
# it shares with Clock, Calendar, Reminders, Account, Updater, Clipboard and
# Battery. That is on purpose: the colour is not here to tell this app from
# Clock, it is here to tell all of Settings' small utilities from Files
# (azure), Notes (gold), Media (plum) and Monitor (indigo).
#
# ⚠ `accent_depth` is imported inside the same try as `app_accent`, with a
# hard-coded teal fallback, exactly as `nyxus_sysmon_gtk.py` does for
# `app_accent`: a host with an older `nyxus_palette` must still start the app.
# ⚠ THE GUARD IS NARROWED TO THE SYMBOLS IT IS ACTUALLY ABOUT (2026-09-07).
# It used to wrap the WHOLE palette import and restate six colours in its
# `except`, which meant this app carried a private #edf1ff that no theme
# change could reach -- the arrangement `verify-widget-match.sh` item 4
# exists to find, and a real cause of thirty windows drifting apart one hex
# at a time. The stated reason for the guard is "a host with an older
# nyxus_palette must still start this app", and that is only ever about a
# NEW name. These names are as old as the file.
from nyxus_palette import (                            # noqa: E402
    WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, ELEVATED,
    FONT_UI, FONT_MONO, rgba_str,
    # 2026-09-07 · §7.3's own tokens for a live identifier and micro type.
    # `GREEN_DIM` is the resting green the vitals widget puts on a network
    # name; `TRACK_MICRO` is the tracking every section head in the build
    # already uses. Both resolved, neither typed.
    GREEN_DIM, TRACK_MICRO,
)
import nyxus_palette as _pal                           # noqa: E402


def _fallback_app_accent(app_id: str) -> dict:
    """What an app gets from a palette too old to know `app_accent`.

    The three canonical stops of the family this app is assigned, read off
    the palette's own tables rather than typed. If even those are missing
    the accent degrades to the glacier seam already on every card -- a
    flatter window, which is the right failure. A hex invented here would be
    a colour nobody can trace, which gate 13q11 fails and is right to.
    """
    fam = getattr(_pal, "APP_ACCENTS", {}).get(app_id, "teal")
    ramp = getattr(_pal, "ACCENT_FAMILIES", {}).get(fam)
    if not ramp:
        seam = getattr(_pal, "GLACIER_HAIRLINE", ELEVATED)
        ramp = (seam, seam, seam)
    deep, base, glow = ramp[0], ramp[1], ramp[2]
    return {"family": fam, "deep": deep, "base": base, "glow": glow,
            "floor": rgba_str(deep, 0.18), "wash": rgba_str(base, 0.10),
            "edge": rgba_str(glow, 0.55)}


app_accent = getattr(_pal, "app_accent", _fallback_app_accent)


def _fallback_accent_depth(app_id: str) -> dict:
    """The ladder COLLAPSED TO THE THREE CANONICAL STOPS.

    ⚠ IT DOES NOT RESTATE THE DERIVED RUNGS, and that is the point. A
    derived rung is by construction NOT a `theme/accent.json` member -- that
    is what "make a new colour" means -- so typing one here would put an
    untraceable hex in the shipped tree. Re-deriving them locally would be a
    SECOND COPY of `_DEPTH_OFFSETS`, and a second copy of a rule is how the
    rules drift. Without the palette this app loses the two INTERMEDIATE
    rungs and keeps the ramp it has always had.
    """
    a = app_accent(app_id)
    deep, base, glow = a["deep"], a["base"], a["glow"]
    return {"family": a["family"],
            "ground": deep, "panel": deep, "card": deep,
            "chosen": base, "lit": glow,
            "floor": a["floor"], "wash": a["wash"], "edge": a["edge"]}


accent_depth = getattr(_pal, "accent_depth", _fallback_accent_depth)

# A gate helper, not a renderer. Without it the check simply does not run;
# it never changes a pixel.
assert_mixable = getattr(_pal, "assert_mixable",
                         lambda a, b, source="<inline>": None)

# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

ACCENT = _on_glass(app_accent("netusage"))
DEPTH = _on_glass(accent_depth("netusage"))
A_GROUND, A_PANEL = DEPTH["ground"], DEPTH["panel"]
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

# ⚠⚠ THE RULE-6 COLLISION, MEASURED, AND WHY NO TYPE IN THIS APP IS ACCENTED.
#
# `accent_depth("netusage")["lit"]` is #5cc6ea. `nyxus_appkit.PAIR_IN` is
# #5cc6ea. Byte-identical, `hue_delta` 0.0 — teal's glow stop IS the glacier
# that rule 6 names for "inbound". This app is the one the ruling was written
# about, so an identity that borrowed the same hex for a wordmark would put
# the app's name in DOWNLOAD's colour, on the very card whose defect was that
# two opposite facts wore one cyan.
#
# Meaning wins (rule 4/6 outrank the accent), and the identity moves in KIND
# rather than in hue — the resolution `nyxus_palette.GOLD_IDENT` already
# records for Notes. The accent is worn ONLY as a ground at alpha and as an
# edge, never as type: this build's own `alpha means seam, solid means state`
# discriminator (audit item 23) applied to a hue.
#
# The accent is exactly four surfaces here:
#   1. the masthead band's ground     rgba(A_PANEL, 0.55) -> void
#   2. the masthead's bottom hairline DEPTH["edge"]
#   3. the CHOSEN scale/filter button DEPTH["wash"] + DEPTH["edge"]
#      (`chosen` is the ladder rung for a standing choice; keyboard focus is
#       a different question and keeps the shared ring)
#   4. the graph's centre axis        rgba(A_LIT, 0.22), a 1px seam
# Both traces, both fills, both pills and both rate values stay PAIR_IN /
# PAIR_OUT and the accent never touches them.
#
def _resolve_masthead_seam(panel: str, seam: str, fallback: str,
                           source: str) -> str:
    """Resolve a masthead seam colour safe over `panel` without crashing import.

    Checks whether chrome's hairline (`seam`) is hue-mixable with this app's
    accent panel (`panel`). When the app accent (e.g. fresh-install jade) and
    the active chrome hairline exceed rule 8's 40 deg ceiling, log a concise
    warning to stderr and fall back to the app's hue-locked accent stop
    (`fallback`, i.e. `A_LIT`), which is guaranteed mixable with `panel`.
    """
    try:
        assert_mixable(panel, seam, source)
        return seam
    except RuntimeError as exc:
        print(
            f"[nyxus_netusage] warning: {exc}; "
            f"falling back to accent seam {fallback}",
            file=sys.stderr,
        )
        return fallback


# ⚠ The layering is CHECKED, not asserted in prose: the masthead composites
# the accent over chrome's seam, which IS a mix — when the active accent and
# chrome seam sit >40 deg apart, degrade cleanly to A_LIT.
A_SEAM = _resolve_masthead_seam(
    A_PANEL, ICE_SEAM, A_LIT, "nyxus_netusage masthead band over chrome"
)
MASTHEAD_SEAM = DEPTH["edge"] if A_SEAM == A_LIT else rgba_str(A_SEAM, 0.55)

LIT_TOP = "rgba(244, 240, 244, 0.055)"  # widget sheen (audit 2026-09-08)   # rule 2, the 1px catch-light

APP_ID = "io.nyxus.netusage"
PROC_NET_DEV = Path(os.environ.get("NYXUS_PROC_NET_DEV") or "/proc/net/dev")
SYS_CLASS_NET = Path(os.environ.get("NYXUS_SYS_CLASS_NET") or "/sys/class/net")
REFRESH_SECONDS = 1
TRACE_POINTS = 120        # two minutes of history at a 1 s poll


def _config_dir() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base) / "nyxus"


def load_settings() -> dict:
    try:
        raw = json.loads((_config_dir() / "netusage.json")
                         .read_text(encoding="utf-8"))
        return raw if isinstance(raw, dict) else {}
    except (OSError, ValueError):
        return {}


def save_settings(values: dict) -> None:
    """Atomic, and never fatal — the tmp+os.replace shape
    `nyxus_calendar.save_settings` and `nyxus_appkit.save_prefs` both use."""
    try:
        d = _config_dir()
        d.mkdir(parents=True, exist_ok=True)
        tmp = d / "netusage.json.tmp"
        tmp.write_text(json.dumps(values, indent=2, sort_keys=True) + "\n",
                       encoding="utf-8")
        os.replace(tmp, d / "netusage.json")
    except OSError:
        pass


def read_counters() -> dict[str, tuple[int, int]]:
    """iface -> (rx_bytes, tx_bytes) from /proc/net/dev; loopback skipped."""
    counters: dict[str, tuple[int, int]] = {}
    try:
        lines = PROC_NET_DEV.read_text().splitlines()[2:]
    except OSError:
        return counters
    for line in lines:
        if ":" not in line:
            continue
        name, rest = line.split(":", 1)
        name = name.strip()
        if name == "lo":
            continue
        fields = rest.split()
        if len(fields) >= 9:
            try:
                counters[name] = (int(fields[0]), int(fields[8]))
            except ValueError:
                continue
    return counters


def operstate(iface: str) -> str:
    try:
        return (SYS_CLASS_NET / iface / "operstate").read_text().strip()
    except OSError:
        return "unknown"


def human_bytes(n: float) -> str:
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if n < 1024:
            return f"{n:.1f} {unit}"
        n /= 1024
    return f"{n:.1f} PiB"


def human_rate(bps: float) -> str:
    return f"{human_bytes(bps)}/s"


def human_elapsed(secs: float) -> str:
    s = int(max(0.0, secs))
    if s < 60:
        return "%d s" % s
    if s < 3600:
        return "%d m %02d s" % (s // 60, s % 60)
    return "%d h %02d m" % (s // 3600, (s % 3600) // 60)


# ── the sheet, at PRIORITY_USER + 1 through `apply_glass(extra_css=...)` ────
# ⚠ CASCADE. `nyxus_chrome` loads at PRIORITY_USER (800), `apply_glass` at
# USER+1, `nyxus_appkit.install_depth` at USER+2, the skel gtk.css at USER. A
# rule installed at PRIORITY_APPLICATION (600) is read, honoured and silently
# overruled — `nyxus_clock.py` shipped a 52px `.digits` that rendered at 15px
# for exactly this reason. So this rides `apply_glass`, and it deliberately
# declares NOTHING `install_depth` already owns at USER+2 (`.nyx-value`,
# `.nyx-unit`, `.nyx-label`, `.nyx-calm/busy/hot`, `.nyx-in/out`, `.nyx-pill`,
# `.nyx-panel-ground`, the `row label.title` step-down) — a selector this file
# restated would lose and would look like a bug in this file.
#
# Class-only and descendant selectors on purpose: audit item 22 ratchets NEW
# `button.*` / `window` / `headerbar` rules against gtk.css.
#
# ── THE ROW LIFT, AND WHY IT IS GLACIER[1] AND NOT THIS APP'S ACCENT ────────
# The rows become the objects (see `.nyx-rowlist` below), so each row wears
# the material — and the material on its own is the void sheet the note at the
# top of this file measures. `glass_stack(over=...)` is the sanctioned way to
# put something ON the stack without deleting a layer of it, so the
# lift is passed IN rather than hand-rolled as a second background.
#
# ⚠ WHICH colour is a rule-6 question, not a taste one, and this app is the
# one the ruling was written about. `PAIR_IN` is teal_glow and so is this
# app's `lit` rung; a teal ground under the Download and Upload rows would put
# inbound's colour behind both of them, which is the two-opposite-facts-in-one
# -cyan defect with the hue moved to the ground. `ICE_NAV` is glacier[1],
# whose token role in this build is exactly "a quiet filled ground"; it is
# neither pair rung, and it is 0 deg from the glacier[4] seam already on every
# card, so rule 8 cannot be breached by the layering.
#
# The alpha is SOLVED, not chosen. Over the composited stack (1.5, 4.3, 5.6),
# glacier[1] at 0.42 lands (8.4, 26.9, 42.8): Manhattan 65 from the void
# (ruler radius 18), relative luminance 0.01005 against the field's own median
# 0.00577 — so the row is 1.7x the ground it stands on, which is rule 1 — and
# GREY_TERTIARY, the dimmest type this build puts on it, measures 7.99:1.
ROW_LIFT = rgba_str(ICE_NAV, 0.42)
ROW_FACE = glass_stack(
    over=["linear-gradient(to bottom, %s, %s)" % (ROW_LIFT, ROW_LIFT)])

EXTRA_CSS = f"""
.nyx-masthead {{
    /* RULE 1+2 — a band is a SURFACE on the void window and light comes from
     * above, so it gets a lit top edge and a seated foot rather than an even
     * four-sided outline. The accent is this band's GROUND; see the rule-6
     * collision note above for why it is never this app's type.
     *
     * ⚠ 2026-09-07, and it is the near-void ruler that moved this, not taste.
     * The base rung was SURFACE. SURFACE is (4, 11, 14) — Manhattan 16 from
     * the void, INSIDE the ruler's radius of 18 before anything is painted on
     * it — and the band's own foot stop, rgba(void, 0.30), took it to
     * (3.4, 9.2, 11.6) at Manhattan 11. So the bottom third of a band running
     * the full width of the window scored as void. The head was never the
     * problem: the teal panel at 0.55 measures Manhattan 113. Moving the base
     * one rung to ELEVATED leaves the head where it was (122) and lifts the
     * foot to (5.5, 14.8, 18.6), Manhattan 26 — clear of the ball with the
     * gradient, the light and the seam all untouched. */
    background-color: rgba(7, 6, 9, 0.46);
    background-image: linear-gradient(to bottom,
        {rgba_str(A_PANEL, 0.55)}, {rgba_str(VOID, 0.30)});
    border-top: 1px solid {LIT_TOP};
    border-bottom: 1px solid {MASTHEAD_SEAM};
    padding: 10px 18px;
}}
.nyx-kicker {{
    font-family: "{FONT_MONO}";
    font-size: 11px;
    font-weight: 700;
    color: {ICE_HOVER};
    letter-spacing: 0.28em;
}}
.nyx-wordmark {{
    font-family: "{FONT_UI}";
    font-size: 15px;
    font-weight: 700;
    color: {WHITE_OFF};
    letter-spacing: 0.04em;
}}
.nyx-caption {{
    font-family: "{FONT_UI}";
    font-size: 11px;
    color: {GREY_TERTIARY};
}}
.nyx-graph-head {{
    font-family: "{FONT_UI}";
    font-size: 12px;
    font-weight: 700;
    color: {GREY_LIGHT};
    letter-spacing: 0.10em;
}}
/* RULE 7 — a segment is an OBJECT: its own ground one rung off the panel,
 * its own top light, its own quiet seam. */
.nyx-seg {{
    background-color: rgba(7, 6, 9, 0.46);
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_PEAK, 0.08)} 0%, {rgba_str(VOID, 0.0)} 60%);
    border: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    box-shadow: inset 0 1px 0 {rgba_str(ICE_PEAK, 0.16)};
    border-radius: 999px;
    padding: 2px 12px;
    min-height: 0;
    font-family: "{FONT_MONO}";
    font-size: 11px;
    color: {GREY_LIGHT};
}}
.nyx-seg:hover {{ color: {WHITE_OFF}; }}
/* THE ACCENT, doing the one job `chosen` is for: a STANDING CHOICE. */
.nyx-seg-on {{
    background-image: linear-gradient(to bottom,
        {DEPTH["wash"]} 0%, {rgba_str(VOID, 0.0)} 90%);
    border-color: {DEPTH["edge"]};
    color: {WHITE_OFF};
}}
/* ── THE ROW LIST — THE BIG CONTAINER STOPS BEING ONE CARD ─────────────────
 *
 * This replaces `.boxed-list` on the Download/Upload card, once per
 * interface, and it is the largest single item in this window's 42.7%
 * near-void score. `.boxed-list` is in `nyxus_glass`'s card selector list, so
 * libadwaita's own listbox was wearing `widget_face()` at full page width.
 * The material is right and the SIZE is wrong: a 40 px object with a lit edge
 * composites to (1.5, 4.3, 5.6) and reads as a dark object; the same value
 * across a whole card region reads as an unpainted one, which is what the
 * ruler says.
 *
 * So the container keeps only what a recess is allowed to have — the inset
 * lip and the seam, which are the cues that do the work — and drops the FILL,
 * which at this size cost the whole area and bought a delta of (0, 1, 1)
 * against the window it stood on. The ROWS are the objects now: two lit
 * bands on the drawn field instead of one void sheet.
 *
 * Nothing here restates a layer: the five layers arrive from `glass_stack()`
 * and the divider hairline, the title step-down and the pills still come from
 * `install_depth` at USER + 2. */
.nyx-rowlist {{
    background-color: transparent;
    background-image: none;
    border: 1px solid {rgba_str(ICE_SEAM, 0.22)};
    border-radius: 14px;
    box-shadow: inset 0 2px 4px {rgba_str(VOID, 0.62)};
    padding: 0;
}}
.nyx-rowlist > row {{{ROW_FACE}
    border-radius: 0;
    padding: 4px 12px;
}}
/* The list's own corners, so the stack of bands still reads as one list. */
.nyx-rowlist > row:first-child {{ border-radius: 13px 13px 0 0; }}
.nyx-rowlist > row:last-child {{ border-radius: 0 0 13px 13px; }}

/* ── THE INTERFACE NAME (2026-09-07, second pass) ─────────────────────────
 * ⚠ IT WAS MAGENTA, AND NOT BY ANYONE'S DECISION. `nyxus_glass`'s semantic
 * layer paints `.nyx-section, .section-head, .grouphead` in PLUM -- a good
 * rule, aimed at section HEADINGS -- and this label is a section head by
 * class and an IDENTIFIER by job. So every interface in the window came out
 * in a hue the widget vocabulary has no role for (§7.3 lists none), and a
 * saturated pink identifier reads as an error state that is not occurring.
 *
 * The widget's own answer is in `50.png`: the network name
 * is GREEN when the link is ok and GREY_TERTIARY when it
 * is not. State-coloured when the colour MEANS something, muted when it does
 * not -- which is the build's standing rule for colour, applied to a name.
 *
 * `GREEN_DIM` (#09c36c) rather than `GREEN_OK` (#2cf597): §7.3 names the dim
 * rung for this element, and the bright one is the state light. */
.net-iface {{
    color: {GREY_TERTIARY};
    letter-spacing: {TRACK_MICRO};
}}
.net-iface.ok {{ color: {GREEN_DIM}; }}
"""


class RateGraph(Gtk.DrawingArea):
    """Both rates, on one mirrored axis. RULE 6 is the entire point: download
    reads UP in PAIR_IN, upload reads DOWN in PAIR_OUT, so the two facts are
    separable without reading a word. RULE 5 gives each one a fill."""

    def __init__(self):
        super().__init__()
        self.set_content_height(120)
        self.set_hexpand(True)
        self.rx: list[float] = []
        self.tx: list[float] = []
        self.log_scale = False
        self.set_draw_func(self._draw)

    def set_data(self, rx, tx, log_scale: bool) -> None:
        self.rx, self.tx, self.log_scale = rx, tx, log_scale
        self.queue_draw()

    def _text(self, cr, x, y, txt, colour, size=9.0, align_right=False):
        cr.select_font_face(FONT_MONO, cairo.FONT_SLANT_NORMAL,
                            cairo.FONT_WEIGHT_NORMAL)
        cr.set_font_size(size)
        cr.set_source_rgba(*face_rgba(colour, 1.0))
        if align_right:
            x -= cr.text_extents(txt)[4]
        cr.move_to(x, y)
        cr.show_text(txt)

    def _draw(self, _area, cr, w, h):
        if not HAS_DEPTH:
            return
        draw_face(cr, 0, 0, w, h, radius=14, ground="elevated", on="surface")

        pad_l, pad_r, pad_t, pad_b = 12, 12, 12, 12
        pw, ph = w - pad_l - pad_r, h - pad_t - pad_b
        if pw <= 8 or ph <= 8:
            return
        mid = pad_t + ph / 2.0

        peak = max([0.0] + self.rx + self.tx)
        if peak <= 0:
            peak = 1.0

        def scale(v):
            """Linear by default. The log option is not decoration: a link
            idling at 2 KiB/s with one 40 MiB/s burst draws a flat line and
            one spike under a linear scale, and the idle shape is exactly
            what someone watching a network wants to see."""
            if v <= 0:
                return 0.0
            if not self.log_scale:
                return min(1.0, v / peak)
            return min(1.0, math.log10(1.0 + v) / math.log10(1.0 + peak))

        # gridlines — rule 3, present, not read
        cr.set_line_width(1.0)
        cr.set_source_rgba(*face_rgba(ICE_SEAM, 0.18))
        for frac in (0.0, 0.5, 1.0):
            y = pad_t + ph * frac
            cr.move_to(pad_l, y)
            cr.line_to(pad_l + pw, y)
            cr.stroke()

        # ══ THE TRACE IS CELLS, NOT A POLYLINE (2026-09-07, second pass) ══
        #
        # ⚠ THIS WAS A 1.8 px STROKED PATH WITH A GRADIENT UNDER IT, AND THE
        # WIDGETS DELETED EXACTLY THAT. `shell/CellSpark.qml` says why in its
        # own comment -- "a 1px line on a flat ground is the flattest thing on
        # the screen" -- and §8.1 asks for the METHOD, not for something that
        # looks similar: binned columns of lit cells, aggregated by MAXIMUM
        # (never average, or a burst disappears into its neighbours), at most
        # six cells down a column, lit count rounding UP off zero so a link
        # moving 2 KiB/s does not render identically to one moving nothing.
        #
        # ⚠ AND IT IS `nyxus_cells.cell_mirror`, NOT A LOCAL COPY OF THAT
        # ARITHMETIC. That module is the transcription of `CellSpark` /
        # `CellMeter` for Cairo, it already carries the `_fit` maximum-binning
        # and the `spark_cells` six-cell ceiling, and a second implementation
        # here is how the four rival ground modules happened. `cell_mirror` is
        # also this exact form: one series above a centre line, one below.
        #
        # RULE 6 SURVIVES INTACT, which is the thing worth checking. Download
        # is still PAIR_IN above the axis and upload still PAIR_OUT below, so
        # the two facts are still separable without reading a word -- the
        # colours did not move, only the marks they are painted on.
        #
        # `max_val` is passed so both halves share one scale (a mirror with
        # two scales is two charts), and the log option keeps working by
        # pre-scaling the series rather than by teaching the cell module about
        # logarithms: a display scale is this app's business, cells are not.
        #
        # ⚠ THE TRACE OCCUPIES THE WIDTH ITS SAMPLES HAVE EARNED, ANCHORED
        # RIGHT, AND THE FIRST DRAFT DID NOT -- caught by looking at the
        # capture, not by reading the code. Handing `cell_mirror` the full
        # `pw` with three seconds of history in the buffer asks it to spread
        # three columns across 520 px, so each "column" came out 170 px wide
        # and the graph rendered as three horizontal stripes. The old
        # polyline never showed that because it computed its own `x0` from
        # `TRACE_POINTS`; the same arithmetic is kept here.
        #
        # Right-anchored because time runs left-to-right into NOW: a graph
        # that grows from the left would slide every reading sideways as the
        # buffer fills, which is the one thing a live trace must not do.
        if HAS_CELLS and (self.rx or self.tx):
            up = [scale(v) for v in self.rx]
            dn = [scale(v) for v in self.tx]
            n = max(len(up), len(dn), 1)
            used = pw * min(1.0, n / float(max(1, TRACE_POINTS)))
            used = max(6.0, used)
            cell_mirror(cr, pad_l + pw - used, pad_t, used, ph, up, dn,
                        face_rgba(PAIR_IN, 1.0)[:3],
                        face_rgba(PAIR_OUT, 1.0)[:3],
                        max_val=1.0, bloom=0.10)

        # THE ACCENT, surface 4 of 4: the centre axis, a 1px seam at alpha.
        # An edge, never type — see the rule-6 collision note at the top.
        cr.set_line_width(1.0)
        cr.set_source_rgba(*face_rgba(A_LIT, 0.22))
        cr.move_to(pad_l, mid + 0.5)
        cr.line_to(pad_l + pw, mid + 0.5)
        cr.stroke()

        self._text(cr, pad_l + 4, pad_t + 11, "▲ %s" % human_rate(peak),
                   GREY_TERTIARY)
        self._text(cr, w - pad_r - 4, pad_t + ph - 3,
                   "log" if self.log_scale else "linear",
                   GREY_TERTIARY, align_right=True)


class NetUsageWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title="NYXUS Network Usage")
        self.set_default_size(640, 800)
        if HAS_CHROME:
            try:
                install_chrome(self, page_key="_netusage")
            except Exception:
                pass
        if HAS_GLASS:
            try:
                apply_glass(self, EXTRA_CSS)
            except Exception:
                pass
        if HAS_DEPTH:
            install_depth(self)

        self._settings = load_settings()
        self._log = bool(self._settings.get("log_scale", False))
        self._hide_down = bool(self._settings.get("hide_down", False))
        self._opened = time.monotonic()
        self._sig: tuple = ()
        self._cards: dict = {}
        # session state, per interface: (rx0, tx0, peak_rx, peak_tx)
        self._session: dict[str, list] = {}
        self._trace: dict[str, tuple[list, list]] = {}
        self._last_rates: dict[str, tuple[float, float]] = {}

        toolbar = Adw.ToolbarView()
        toolbar.add_top_bar(Adw.HeaderBar())
        toolbar.add_top_bar(self._masthead())
        self.set_content(toolbar)

        self._scroller = Gtk.ScrolledWindow(vexpand=True)
        # ⚠ THE FIELD WENT UNDER THE CONTENT, never under the
        # CONTENT rather than under the whole toolbar view: the masthead and
        # the header bar are bars with grounds of their own, and a field
        # behind them would be a full-surface element over the thing it is
        # meant to sit beneath — WIP-783's shape.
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
        toolbar.set_content(self._scroller)

        self._prev = read_counters()
        self._prev_t = time.monotonic()
        for name, (rx, tx) in self._prev.items():
            self._session[name] = [rx, tx, 0.0, 0.0]
        self._apply({name: (0.0, 0.0) for name in self._prev})
        GLib.timeout_add_seconds(REFRESH_SECONDS, self._tick)

    # ── chrome ──────────────────────────────────────────────────────────
    def _masthead(self) -> Gtk.Widget:
        band = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        band.add_css_class("nyx-masthead")
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        kicker = Gtk.Label(label="NETWORK", xalign=0)
        kicker.add_css_class("nyx-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("nyx-wordmark")
        brand.append(kicker)
        brand.append(word)
        band.append(brand)
        band.append(Gtk.Box(hexpand=True))

        # RULE 6 — the session totals are a PAIR, so they are two pills in the
        # two pair colours, never one number and an arrow glyph.
        self._pill_in = Gtk.Label(label="↓ —")
        self._pill_out = Gtk.Label(label="↑ —")
        for pill, side in ((self._pill_in, "nyx-in"),
                           (self._pill_out, "nyx-out")):
            pill.add_css_class("nyx-pill")
            if HAS_DEPTH:
                pill.add_css_class(side)
            pill.set_valign(Gtk.Align.CENTER)
            band.append(pill)
        return band

    def _controls(self) -> Gtk.Widget:
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        lab = Gtk.Label(label="THIS SESSION", xalign=0)
        lab.add_css_class("nyx-graph-head")
        lab.set_valign(Gtk.Align.CENTER)
        bar.append(lab)
        bar.append(Gtk.Box(hexpand=True))

        self._btn_scale = Gtk.Button(label="log scale")
        self._btn_scale.add_css_class("nyx-seg")
        self._btn_scale.set_valign(Gtk.Align.CENTER)
        self._btn_scale.set_tooltip_text(
            "Log scale — keeps an idle link readable beside one big burst")
        if self._log:
            self._btn_scale.add_css_class("nyx-seg-on")
        self._btn_scale.connect("clicked", self._toggle_scale)
        bar.append(self._btn_scale)

        self._btn_down = Gtk.Button(label="hide down")
        self._btn_down.add_css_class("nyx-seg")
        self._btn_down.set_valign(Gtk.Align.CENTER)
        self._btn_down.set_tooltip_text(
            "Hide interfaces whose link is not up")
        if self._hide_down:
            self._btn_down.add_css_class("nyx-seg-on")
        self._btn_down.connect("clicked", self._toggle_down)
        bar.append(self._btn_down)
        return bar

    def _toggle_scale(self, _b):
        self._log = not self._log
        self._settings["log_scale"] = self._log
        save_settings(self._settings)
        if self._log:
            self._btn_scale.add_css_class("nyx-seg-on")
        else:
            self._btn_scale.remove_css_class("nyx-seg-on")
        self._apply(self._last_rates)

    def _toggle_down(self, _b):
        self._hide_down = not self._hide_down
        self._settings["hide_down"] = self._hide_down
        save_settings(self._settings)
        if self._hide_down:
            self._btn_down.add_css_class("nyx-seg-on")
        else:
            self._btn_down.remove_css_class("nyx-seg-on")
        self._sig = ()          # force a rebuild: the visible set changed
        self._apply(self._last_rates)

    # ── the loop ────────────────────────────────────────────────────────
    def _tick(self) -> bool:
        now_counters = read_counters()
        now_t = time.monotonic()
        dt = max(now_t - self._prev_t, 1e-6)
        rates: dict[str, tuple[float, float]] = {}
        for name, (rx, tx) in now_counters.items():
            prx, ptx = self._prev.get(name, (rx, tx))
            r_rx, r_tx = max(rx - prx, 0) / dt, max(tx - ptx, 0) / dt
            rates[name] = (r_rx, r_tx)
            # SESSION — the baseline is captured the first time an interface
            # is seen, so a link that appears mid-session counts from there
            # rather than from boot. A counter that goes BACKWARDS (a driver
            # reload resets /proc/net/dev) re-baselines instead of printing a
            # negative total.
            base = self._session.get(name)
            if base is None or rx < base[0] or tx < base[1]:
                base = [rx, tx, 0.0, 0.0]
                self._session[name] = base
            base[2] = max(base[2], r_rx)
            base[3] = max(base[3], r_tx)
            trace = self._trace.setdefault(name, ([], []))
            trace[0].append(r_rx)
            trace[1].append(r_tx)
            del trace[0][:-TRACE_POINTS]
            del trace[1][:-TRACE_POINTS]
        self._prev, self._prev_t = now_counters, now_t
        self._last_rates = rates
        self._apply(rates)
        return GLib.SOURCE_CONTINUE

    def _visible(self) -> list[str]:
        names = sorted(self._prev)
        if self._hide_down:
            up = [n for n in names if operstate(n) == "up"]
            # ⚠ Never filter the list down to nothing. "Hide down" that
            # empties the window looks like the app broke; if no link is up
            # the honest thing is to show them all and let the pips say so.
            if up:
                return up
        return names

    def _apply(self, rates: dict[str, tuple[float, float]]):
        if not self._prev:
            self._sig = ()
            self._cards = {}
            # ⚠ THE LARGEST EMPTY REGION THIS APP CAN SHOW, and it is the one
            # state it reaches before any sample exists. `Adw.StatusPage` is
            # transparent — a symbolic icon and two lines of type on 640x800
            # of whatever is underneath, which before the field was the void.
            # `empty_plate` is the same copy standing on a bounded object,
            # with the drawn field filling the region around it. The copy is
            # kept verbatim; only the ground changed.
            self._scroller.set_child(empty_plate(
                icon="◌",
                title=("No network interfaces.\n\n"
                       "No non-loopback interfaces found in /proc/net/dev. "
                       "Check cabling, drivers, or NetworkManager "
                       "(nmtui / nm-connection-editor)."),
            ))
            self._pill_in.set_label("↓ —")
            self._pill_out.set_label("↑ —")
            return
        names = self._visible()
        if tuple(names) != self._sig:
            self._sig = tuple(names)
            self._build(names)
        self._update(names, rates)

    # ── build once ──────────────────────────────────────────────────────
    def _build(self, names: list[str]):
        self._cards = {}
        page = Adw.PreferencesPage()
        group = Adw.PreferencesGroup()
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        if HAS_DEPTH:
            panel.add_css_class("nyx-panel-ground")
        panel.append(self._controls())
        self._session_cap = Gtk.Label(label="", xalign=0)
        self._session_cap.add_css_class("nyx-caption")
        self._session_cap.set_wrap(True)
        panel.append(self._session_cap)
        group.add(panel)
        page.add(group)
        for name in names:
            page.add(self._interface_group(name))
        self._scroller.set_child(page)

    def _interface_group(self, name: str) -> Adw.PreferencesGroup:
        """One interface, as an object with a floor rather than two grey lines.

        Rule 1 is the reason for the wrapper: libadwaita gives a group ONE
        surface — the boxed list — and drops it straight onto the window, so
        the card and the window were the same value. The `.nyx-panel-ground`
        box is the middle rung, which makes the sequence void → surface →
        elevated that the ruling calls the minimum that reads.

        Rule 6 is the reason download and upload are not the same colour any
        more, and rule 3 is why the rate is the bright thing and the total is
        not: one bright thing per card.
        """
        group = Adw.PreferencesGroup()
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        if HAS_DEPTH:
            panel.add_css_class("nyx-panel-ground")

        # The head: a pip that reports link state (the build's one attention
        # cue, doing both jobs rather than two elements that can disagree),
        # the interface name, and the link word dimmest on the ladder.
        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        pip = Gtk.Box()
        pip.add_css_class("nyx-section-pip")
        pip.set_valign(Gtk.Align.CENTER)
        head.append(pip)
        title = Gtk.Label(label=name, xalign=0)
        title.add_css_class("nyx-section")
        # See `.net-iface` in EXTRA_CSS. `nyxus_glass`'s semantic layer paints
        # `.nyx-section` in PLUM, so every interface name in this window
        # rendered MAGENTA -- and §7.3 gives no magenta role anywhere in the
        # widget vocabulary. At a glance it reads as an error state that is
        # not occurring. The widget's equivalent element is the vitals row's
        # network name (in `50.png`): green when the link
        # is ok, muted when it is not.
        title.add_css_class("net-iface")
        head.append(title)
        head.append(Gtk.Box(hexpand=True))
        link = Gtk.Label(label="—")
        link.add_css_class("nyx-section-trail")
        head.append(link)
        panel.append(head)

        card = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        # ⚠ NOT `boxed-list` any more. That class is in `nyxus_glass`'s card
        # selector list, so this listbox wore `widget_face()` across the
        # largest region in the window — see `.nyx-rowlist` in EXTRA_CSS for
        # the measurement and the reasoning. The material did not go away; it
        # moved onto the rows, which are the size it is right at.
        card.add_css_class("nyx-rowlist")
        rows = {}
        for label, side in (("Download", "nyx-in"), ("Upload", "nyx-out")):
            row = Adw.ActionRow(title=label)
            suffix = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            suffix.set_valign(Gtk.Align.CENTER)
            if HAS_DEPTH:
                # The rate is the value you came to read, so it takes the
                # bright rung and its own pair colour.
                rate_box = value_label("0.0", unit="B/s", css=side)
            else:
                rate_box = Gtk.Label(label="0.0 B/s")
            suffix.append(rate_box)
            # Rule 7: the total is a PILL — its own ground, its own top-edge
            # light — not the same text in a lighter grey.
            pill = Gtk.Label(label="—")
            pill.add_css_class("nyx-pill")
            if HAS_DEPTH:
                pill.add_css_class(side)
            pill.set_valign(Gtk.Align.CENTER)
            suffix.append(pill)
            # SESSION — a second pill, because "since boot" and "since you
            # opened this" are two different facts and one number cannot be
            # both. Two pills of the same kind sit side by side rather than
            # one number changing meaning.
            spill = Gtk.Label(label="—")
            spill.add_css_class("nyx-pill")
            if HAS_DEPTH:
                spill.add_css_class(side)
            spill.set_valign(Gtk.Align.CENTER)
            spill.set_tooltip_text("Moved since this window opened")
            suffix.append(spill)
            row.add_suffix(suffix)
            card.append(row)
            rows[label] = (rate_box, pill, spill)
        panel.append(card)

        graph = RateGraph()
        panel.append(graph)
        cap = Gtk.Label(label="", xalign=0)
        cap.add_css_class("nyx-caption")
        cap.set_wrap(True)
        panel.append(cap)

        group.add(panel)
        self._cards[name] = {"pip": pip, "link": link, "title": title,
                             "rows": rows,
                             "graph": graph, "cap": cap}
        return group

    # ── push values ─────────────────────────────────────────────────────
    @staticmethod
    def _set_rate(box, bps: float):
        num, _, unit = human_rate(bps).partition(" ")
        if isinstance(box, Gtk.Label):
            box.set_label(human_rate(bps))
            return
        v = box.get_first_child()
        if v is None:
            return
        v.set_label(num)
        u = v.get_next_sibling()
        if u is not None:
            u.set_label(unit)

    def _update(self, names: list[str], rates):
        tot_rx = tot_tx = 0.0
        for name in names:
            entry = self._cards.get(name)
            if entry is None:
                continue
            rx_total, tx_total = self._prev.get(name, (0, 0))
            rx_rate, tx_rate = rates.get(name, (0.0, 0.0))
            state = operstate(name)
            entry["link"].set_label(state)
            pip = entry["pip"]
            title = entry.get("title")
            if state == "up":
                pip.remove_css_class("alert")
                if title is not None:
                    title.add_css_class("ok")
            else:
                pip.add_css_class("alert")
                if title is not None:
                    title.remove_css_class("ok")

            base = self._session.get(name) or [rx_total, tx_total, 0.0, 0.0]
            s_rx = max(0, rx_total - base[0])
            s_tx = max(0, tx_total - base[1])
            tot_rx += s_rx
            tot_tx += s_tx

            for label, total, rate, sess in (
                    ("Download", rx_total, rx_rate, s_rx),
                    ("Upload", tx_total, tx_rate, s_tx)):
                rate_box, pill, spill = entry["rows"][label]
                self._set_rate(rate_box, rate)
                pill.set_label("%s total" % human_bytes(total))
                spill.set_label("%s session" % human_bytes(sess))

            trace = self._trace.get(name, ([], []))
            entry["graph"].set_data(trace[0], trace[1], self._log)
            entry["cap"].set_label(
                "peak ↓ %s · peak ↑ %s · %d s of trace"
                % (human_rate(base[2]), human_rate(base[3]),
                   len(trace[0])))

        elapsed = time.monotonic() - self._opened
        self._pill_in.set_label("↓ %s" % human_bytes(tot_rx))
        self._pill_out.set_label("↑ %s" % human_bytes(tot_tx))
        cap = getattr(self, "_session_cap", None)
        if cap is not None:
            hidden = len(self._prev) - len(names)
            cap.set_label(
                "open %s · %s down, %s up across %d interface(s)%s"
                % (human_elapsed(elapsed), human_bytes(tot_rx),
                   human_bytes(tot_tx), len(names),
                   " · %d hidden" % hidden if hidden > 0 else ""))


class NyxusNetUsage(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID)

    def do_activate(self):
        win = self.get_active_window() or NetUsageWindow(self)
        win.present()


if __name__ == "__main__":
    sys.exit(NyxusNetUsage().run(sys.argv))
