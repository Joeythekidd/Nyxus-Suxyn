#!/usr/bin/env python3
"""
NYXUS Battery Health — libadwaita battery diagnostics panel.

GALAXY rev r2

Reads /sys/class/power_supply/* directly (no daemon dependency):
    Charge          capacity %, charging status, time estimates
    Health          energy_full vs energy_full_design wear level
    Cycles          cycle_count (when the firmware exposes it)
    Power           instantaneous draw (power_now / current*voltage)
    History         charge over time, recorded by this app (TRK, 2026-09-07)
    Wear trend      health now vs the earliest health this app ever recorded

Desktop-safe (§9 empty states): machines with no battery (towers on
ethernet, VMs) get an explicit "No battery detected" status page
instead of a blank window — the app never crashes on missing sysfs
attributes; every read degrades to "—".

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import json
import os
import sys
import time
from pathlib import Path

import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Gtk, GLib, Adw, Pango  # noqa: E402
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

# WARNING 2026-09-06, the depth ruling. Measured on the owner's live session
# before this change: the card sampled #030508 against a window ground of
# #08050a - deltaRGB (5,0,2), and the card was DARKER than the thing it stood
# on, which is depth inverted rather than merely absent. Six rows, six values,
# all one grey: "100 %", "Full", "100.0 %", "4", "0.01 W", "Li-ion" - nothing
# on the card was brighter than anything else, so rule 3's "one bright thing
# per card" had nothing to point at and the eye had no entry.
#
# The material comes from `nyxus_glass` and the rungs from
# `nyxus_appkit.install_depth`. Nothing here paints a fill.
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
    from nyxus_appkit import (install_depth, value_label, load_colour,
                              draw_face, face_rgba,
                              ICE_NAV, ICE_SEAM, ICE_HOVER, ICE_PEAK,
                              LOAD_CALM, LOAD_BUSY, LOAD_HOT)
    HAS_DEPTH = True
except Exception:
    # ⚠ THE FALLBACK RESOLVES, IT DOES NOT RETYPE (2026-09-07). It used to
    # spell seven hexes out, which meant this app kept the ladder it was
    # written against even after the theme moved -- and losing `nyxus_appkit`
    # is no reason to also lose `nyxus_palette`, which is a different module
    # and the one that actually owns these values. Same names, same values,
    # sourced from the one place that can change them.
    HAS_DEPTH = False
    from nyxus_palette import (                        # noqa: E402
        GLACIER, GLACIER_HAIRLINE as ICE_SEAM,
        GLACIER_PRIMARY as ICE_HOVER, GLACIER_PEAK as ICE_PEAK,
        TEAL_GLOW as LOAD_CALM, GOLD_GLOW as LOAD_BUSY,
        MAGMA_GLOW as LOAD_HOT,
    )
    ICE_NAV = GLACIER[1]

# ── THE SHARED BAND LADDER (brief §7.6, 2026-09-07) ────────────────────────
# `load_band()` is the widgets' own three-band ruler, and `banded=False` is
# the widgets' own override for an INVERTED scale -- which is what a battery
# is, and the reason this app cannot just reuse the load ladder. See
# `_charge_class` for the whole argument. The fallback is deliberately the
# same shape and takes no new colour: without the palette this app is calm
# until the caller says hot, which is the safe half of the rule.
try:
    from nyxus_palette import load_band, LOAD_HOT as BAND_HOT   # noqa: E402
except Exception:                                    # pragma: no cover
    BAND_HOT = LOAD_HOT

    def load_band(pct, *, banded=True, hot=False):
        if not banded:
            return (LOAD_HOT, LOAD_HOT) if hot else (LOAD_CALM, LOAD_CALM)
        if hot or pct >= 85:
            return LOAD_HOT, LOAD_HOT
        if pct >= 60:
            return LOAD_BUSY, LOAD_BUSY
        return LOAD_CALM, LOAD_CALM

# ── THE FIELD (2026-09-07) ─────────────────────────────────────────────────
# ⚠ THE DEFECT, MEASURED WITH THE LANE'S RULER — the share of window pixels
# within Manhattan distance 18 of VOID (2, 5, 6). This window scored 50.2%,
# with a single flat region worth 10.3% of it. The cause is not this file: it
# is that `nyxus_glass.glass_stack()` paints `swellGround`
# rgba(2, 4, 5, 0.84) .. rgba(1, 2, 4, 0.93) OVER its own `elevated` floor,
# so ANY surface wearing the material composites to about (2, 4, 6) —
# Manhattan 2 from the void. Recomputed here rather than taken on trust:
# elevated -> panelMid -> swellGroundMid lands at (1.5, 4.3, 5.6). At 40 px
# that is a dark object with a lit edge and it is correct; at 560x380, which
# is what a `.boxed-list` of eight rows is in this window, it is a void sheet.
#
# `nyxus_field` draws the window's ground instead: an opaque Cairo field on
# the void->elevated ladder, median exactly ELEVATED (7, 19, 24), floor
# (5, 14, 17) at Manhattan 23 and ceiling (21, 33, 38) solved so GREY_TERTIARY
# keeps 7.51:1 against the BRIGHTEST pixel, not the median. It carries NO
# accent, deliberately: teal_glow is this app's identity AND `LOAD_CALM`,
# 0.0 deg apart, and rule 4 outranks identity.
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
# Battery is TEAL. That is not "the colour left over": teal is the SYSTEM
# family (`APP_ACCENTS["settings"]`), and Battery, Clock, Calendar, Reminders,
# Account, Updater and Clipboard are Settings' own small utilities. The colour
# is not here to tell Battery from Clock — it is here to tell all of them from
# Files (azure), Notes (gold), Media (plum) and Monitor (indigo).
#
# ⚠ `accent_depth` is imported inside the same try as `app_accent` and has a
# hard-coded teal fallback, exactly as `nyxus_sysmon_gtk.py` does: a dev host
# with an older `nyxus_palette` must still start this app.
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

ACCENT = _on_glass(app_accent("battery"))
DEPTH = _on_glass(accent_depth("battery"))
A_GROUND, A_PANEL = DEPTH["ground"], DEPTH["panel"]
A_CARD, A_CHOSEN, A_LIT = DEPTH["card"], DEPTH["chosen"], DEPTH["lit"]

# ⚠⚠ THE RULE-4 COLLISION, MEASURED, AND WHY THE WORDMARK IS NOT ACCENT-TYPED.
#
# `accent_depth("battery")["lit"]` is #5cc6ea. `nyxus_appkit.LOAD_CALM` is
# #5cc6ea. They are not merely close — `hue_delta` is 0.0 and the hexes are
# byte-identical, because teal's glow stop IS the glacier the rule-4 band
# table names for "calm". Network Usage has the same collision from the other
# side: `PAIR_IN` is the same hex again.
#
# So on a teal app the identity's brightest rung and the meaning of "this
# number is fine" are one colour. The brief's ruling — rule 4 outranks the
# accent — decides it, and the fix is the one `nyxus_palette.GOLD_IDENT`
# already records for Notes: the identity moves in KIND, not in hue. It is
# worn as a GROUND AT ALPHA and as an EDGE, and NEVER as type. That is this
# build's own `alpha means seam, solid means state` discriminator (audit item
# 23) applied to a hue, so a capture can never confuse a wordmark with a
# charge reading.
#
# Concretely, the accent in this app is exactly four surfaces:
#   1. the masthead band's ground        rgba(A_PANEL, 0.55) -> void
#   2. the masthead's bottom hairline    DEPTH["edge"]
#   3. the CHOSEN range button           DEPTH["wash"] + DEPTH["edge"]
#      (`chosen` is the ladder's rung for a standing choice — Files' drop
#       target lesson: keyboard focus is a different question and keeps
#       ICE_FOCUS)
#   4. the graph's baseline rule         rgba(A_LIT, 0.22), a 1px seam
# The charge value, the pip, the graph stroke and the graph fill are all
# rule-4 colours and the accent never touches them.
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
            f"[nyxus_battery] warning: {exc}; "
            f"falling back to accent seam {fallback}",
            file=sys.stderr,
        )
        return fallback


# ⚠ And the layering is CHECKED rather than asserted in prose: the masthead
# ground composites the accent over chrome's seam, which IS a mix — when the
# active accent and chrome seam sit >40 deg apart, degrade cleanly to A_LIT.
A_SEAM = _resolve_masthead_seam(
    A_PANEL, ICE_SEAM, A_LIT, "nyxus_battery masthead band over chrome"
)
MASTHEAD_SEAM = DEPTH["edge"] if A_SEAM == A_LIT else rgba_str(A_SEAM, 0.55)

LIT_TOP = "rgba(244, 240, 244, 0.055)"  # widget sheen (audit 2026-09-08)   # rule 2, the 1px catch-light

APP_ID = "io.nyxus.battery"
# ⚠ A TEST HOOK, and it is the reason this app could be photographed at all.
# The owner's machine is a tower: `find_batteries()` returns [] there, so the
# populated window does not exist on his hardware and no capture of it can be
# taken without one. NYXUS_PSU_ROOT points the reader at a seeded tree under
# a scratch HOME. Unset — which is every shipped path — it is /sys exactly as
# before.
PSU_ROOT = Path(os.environ.get("NYXUS_PSU_ROOT") or "/sys/class/power_supply")
REFRESH_SECONDS = 5

# ── HISTORY (TRK, 2026-09-07) ──────────────────────────────────────────────
# Owner: the apps "need in depth features". A battery panel that cannot say
# what the battery did an hour ago is a live readout, not a battery app, and
# the data is free — this app is already awake every 5 s.
#
# One JSON object per line so a truncated tail costs one sample and never the
# file, and so appending is an append rather than a rewrite. Corrupt lines are
# skipped, a missing file is an empty history, and neither is an error.
SAMPLE_SECONDS = 60          # one point a minute; 5 s would be 12x the file
MAX_SAMPLES = 20160          # 14 days at one a minute
ROTATE_SLACK = 512           # rewrite only every 512 lines, not every append

RANGES = (("1 h", 3600), ("12 h", 43200), ("7 d", 604800))
DEFAULT_RANGE = "12 h"


def _cache_dir() -> Path:
    base = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    return Path(base) / "nyxus"


def _config_dir() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base) / "nyxus"


def history_path() -> Path:
    return _cache_dir() / "battery-history.jsonl"


def load_settings() -> dict:
    try:
        raw = json.loads((_config_dir() / "battery.json")
                         .read_text(encoding="utf-8"))
        return raw if isinstance(raw, dict) else {}
    except (OSError, ValueError):
        return {}


def save_settings(values: dict) -> None:
    """Atomic, and never fatal — the same tmp+os.replace shape
    `nyxus_calendar.save_settings` and `nyxus_appkit.save_prefs` use."""
    try:
        d = _config_dir()
        d.mkdir(parents=True, exist_ok=True)
        tmp = d / "battery.json.tmp"
        tmp.write_text(json.dumps(values, indent=2, sort_keys=True) + "\n",
                       encoding="utf-8")
        os.replace(tmp, d / "battery.json")
    except OSError:
        pass


_hist_cache: dict = {"key": None, "recs": []}


def load_history(name: str | None = None) -> list[dict]:
    """Every recorded sample, oldest first. A missing or corrupt file is an
    empty list; a corrupt LINE costs that line only.

    ⚠ CACHED ON (mtime, size). The window asks for history every 5 s and the
    file is capped at 20160 lines; re-parsing 20k lines twelve times a minute
    to redraw a graph that changed by one point is the kind of quiet cost
    that only shows up on someone's battery.
    """
    out: list[dict] = []
    p = history_path()
    try:
        st = p.stat()
        key = (st.st_mtime_ns, st.st_size)
    except OSError:
        _hist_cache["key"], _hist_cache["recs"] = None, []
        return out
    if _hist_cache["key"] == key:
        recs = _hist_cache["recs"]
        return [r for r in recs if name is None or r.get("n") == name]
    try:
        text = p.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return out
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        if not isinstance(rec, dict) or "t" not in rec:
            continue
        out.append(rec)
    out.sort(key=lambda r: r.get("t", 0))
    _hist_cache["key"], _hist_cache["recs"] = key, out
    return [r for r in out if name is None or r.get("n") == name]


def append_sample(snap: dict) -> None:
    """One line per battery per SAMPLE_SECONDS. Best effort, never fatal."""
    rec = {"t": int(time.time()), "n": snap.get("name"),
           "c": snap.get("capacity"), "s": (snap.get("status") or "?")[:1],
           "h": snap.get("health"), "w": snap.get("watts")}
    try:
        p = history_path()
        p.parent.mkdir(parents=True, exist_ok=True)
        with p.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(rec, separators=(",", ":")) + "\n")
    except OSError:
        return
    _rotate_if_needed()


def _rotate_if_needed() -> None:
    """Keep the tail. Rewritten through a tmp file so a crash mid-rotate
    cannot leave a half-file where the history was."""
    try:
        p = history_path()
        lines = p.read_text(encoding="utf-8").splitlines()
        if len(lines) <= MAX_SAMPLES + ROTATE_SLACK:
            return
        tmp = p.with_suffix(".jsonl.tmp")
        tmp.write_text("\n".join(lines[-MAX_SAMPLES:]) + "\n",
                       encoding="utf-8")
        os.replace(tmp, p)
    except (OSError, UnicodeDecodeError):
        pass


def _read(supply: Path, attr: str) -> str | None:
    try:
        return (supply / attr).read_text().strip()
    except OSError:
        return None


def _read_int(supply: Path, attr: str) -> int | None:
    raw = _read(supply, attr)
    if raw is None:
        return None
    try:
        return int(raw)
    except ValueError:
        return None


def find_batteries() -> list[Path]:
    if not PSU_ROOT.is_dir():
        return []
    out = []
    for supply in sorted(PSU_ROOT.iterdir()):
        if _read(supply, "type") == "Battery":
            out.append(supply)
    return out


def battery_snapshot(supply: Path) -> dict:
    """Collect one battery's stats; every field is optional."""
    snap: dict = {"name": supply.name}
    snap["status"] = _read(supply, "status") or "Unknown"
    snap["capacity"] = _read_int(supply, "capacity")
    snap["cycles"] = _read_int(supply, "cycle_count")
    snap["technology"] = _read(supply, "technology")
    snap["manufacturer"] = _read(supply, "manufacturer")
    snap["model"] = _read(supply, "model_name")

    # Health: full vs design, in either energy (µWh) or charge (µAh) units.
    full = _read_int(supply, "energy_full") or _read_int(supply, "charge_full")
    design = (_read_int(supply, "energy_full_design")
              or _read_int(supply, "charge_full_design"))
    snap["health"] = round(100 * full / design, 1) if full and design else None

    # Instantaneous draw: power_now (µW) or current_now*voltage_now (µA·µV).
    power = _read_int(supply, "power_now")
    if power is None:
        cur = _read_int(supply, "current_now")
        volt = _read_int(supply, "voltage_now")
        power = int(cur * volt / 1_000_000) if cur and volt else None
    snap["watts"] = round(power / 1_000_000, 2) if power else None

    # ── TIME TO EMPTY / TIME TO FULL ───────────────────────────────────────
    # The single most-asked question a battery panel can answer, and this app
    # could not. It is arithmetic on numbers already read above, so there is
    # no new dependency and nothing to install.
    #
    # ⚠ TWO UNIT SYSTEMS, NOT ONE. A laptop exposes EITHER energy (µWh, with
    # power_now in µW) OR charge (µAh, with current_now in µA) and the pair
    # must not be crossed — µWh/µA is not a time. So each system is resolved
    # whole, energy first because it is what modern firmware reports.
    now = _read_int(supply, "energy_now")
    rate = _read_int(supply, "power_now")
    if now is None or not rate:
        now = _read_int(supply, "charge_now")
        rate = _read_int(supply, "current_now")
        full = _read_int(supply, "charge_full")
    snap["hours"] = None
    snap["hours_kind"] = ""
    st = (snap["status"] or "").lower()
    if now is not None and rate:
        if st == "discharging":
            snap["hours"] = now / float(rate)
            snap["hours_kind"] = "empty"
        elif st == "charging" and full and full > now:
            snap["hours"] = (full - now) / float(rate)
            snap["hours_kind"] = "full"
    return snap


def _fmt(value, suffix: str = "") -> str:
    return f"{value}{suffix}" if value is not None else "—"


def human_span(hours) -> str:
    """1.75 -> '1 h 45 m'. Nonsense in gives '—' out rather than '0 h 00 m':
    a firmware reporting a 400-hour estimate at 3 mA is not information."""
    try:
        h = float(hours)
    except (TypeError, ValueError):
        return "—"
    if h != h or h <= 0 or h > 72:
        return "—"
    whole = int(h)
    mins = int(round((h - whole) * 60))
    if mins == 60:
        whole, mins = whole + 1, 0
    return f"{whole} h {mins:02d} m" if whole else f"{mins} m"


def human_age(seconds: float) -> str:
    s = max(0.0, float(seconds))
    if s < 3600:
        return "%d min" % int(s // 60)
    if s < 172800:
        return "%.1f h" % (s / 3600.0)
    return "%.1f d" % (s / 86400.0)


# ── the sheet, at PRIORITY_USER + 1 through `apply_glass(extra_css=...)` ────
# ⚠ CASCADE, recorded three times in this tree and once in this very app's
# family: `nyxus_chrome` loads at PRIORITY_USER (800), `apply_glass` at
# USER+1, `nyxus_appkit.install_depth` at USER+2, the skel gtk.css at USER. A
# rule installed at PRIORITY_APPLICATION (600) is read, honoured and silently
# overruled — `nyxus_clock.py` shipped a 52px `.digits` that rendered at 15px
# for exactly this reason. So this rides `apply_glass`, and it deliberately
# declares NOTHING `install_depth` already owns at USER+2 (`.nyx-value`,
# `.nyx-unit`, `.nyx-label`, `.nyx-calm/busy/hot`, `.nyx-in/out`, `.nyx-pill`,
# `.nyx-panel-ground` and the `row label.title` step-down) — a selector this
# file re-declared would lose and look like a bug in this file.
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
# ⚠ WHICH colour is a rule-4 question, not a taste one. The accent is teal and
# `accent_depth("battery")["lit"]` is byte-identical to `LOAD_CALM`; a teal
# ground under every row would put the meaning of "this charge is fine" behind
# all eight of them at once. `ICE_NAV` is glacier[1], whose token role in this
# build is exactly "a quiet filled ground", it carries no load band and no
# pair, and it is 0 deg from the glacier[4] seam already on every card, so
# rule 8 cannot be breached by the layering.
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
    /* RULE 1+2 — a band is a SURFACE on the void window with light from
     * above, so it takes a lit top edge and a seated foot, not an even
     * four-sided outline. The accent is the band's GROUND (see the
     * rule-4 collision note above); no type in this app is accent-coloured.
     *
     * ⚠ 2026-09-07, and it is the near-void ruler that moved this, not taste.
     * The base rung was SURFACE. SURFACE is (4, 11, 14) — Manhattan 16 from
     * the void, INSIDE the ruler's radius of 18 before anything is painted on
     * it — and the band's own foot stop, rgba(void, 0.30), took it to
     * (3.4, 9.2, 11.6) at Manhattan 11. So the bottom third of a band that
     * runs the full width of the window scored as void. The head was never
     * the problem: the teal panel at 0.55 measures Manhattan 113. Moving the
     * base one rung to ELEVATED leaves the head where it was (122) and lifts
     * the foot to (5.5, 14.8, 18.6), Manhattan 26 — clear of the ball with
     * the gradient, the light and the seam all untouched. */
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
/* RULE 3 — a caption names things and gets out of the way. */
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
/* The range picker. A segment is an OBJECT (rule 7): its own ground one rung
 * off the panel, its own top light, its own quiet seam. */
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
/* THE ACCENT, doing the one job the ladder's `chosen` rung is for: a STANDING
 * CHOICE. Keyboard focus is a different question and keeps the shared ring —
 * Files' drop-target lesson, one ring must not answer two questions. */
.nyx-seg-on {{
    background-image: linear-gradient(to bottom,
        {DEPTH["wash"]} 0%, {rgba_str(VOID, 0.0)} 90%);
    border-color: {DEPTH["edge"]};
    color: {WHITE_OFF};
}}
/* ── THE ROW LIST — THE BIG CONTAINER STOPS BEING ONE CARD ─────────────────
 *
 * This replaces `.boxed-list` on the eight-row battery card, and it is the
 * single biggest item in this window's 50.2% near-void score. `.boxed-list`
 * is in `nyxus_glass`'s card selector list, so libadwaita's own listbox was
 * wearing `widget_face()` — the material — at 560x380. The material is right
 * and the SIZE is wrong: a 40 px object with a lit edge composites to
 * (1.5, 4.3, 5.6) and reads as a dark object; the same value across a third
 * of the window reads as an unpainted region, which is what the ruler says.
 *
 * So the container keeps only what a recess is allowed to have — the inset
 * lip and the seam, which are the cues that actually do the work — and drops
 * the FILL, which at this size cost the whole area and bought a delta of
 * (0, 2, 1) against the window. The ROWS are the objects now: each one takes
 * the same material, lifted by `ROW_FACE`, so the region is a stack of small
 * lit bands on the drawn field instead of one void sheet.
 *
 * Nothing here restates a layer: the five layers arrive from `glass_stack()`
 * and the divider hairline, the title step-down and the pill still come from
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

/* ── THE CHARGE GAUGE (2026-09-07) ───────────────────────────────────────
 * ⚠ GEOMETRY ONLY. There is deliberately no fill, no groove and no height
 * here. `nyxus_glass` holds the build's ONE
 * `progressbar progress, levelbar block.filled` declaration -- Lane 1 is
 * rebuilding it into `CellMeter`'s counted, load-banded capsules with the
 * 12px groove and the 4px inner well -- and a local opinion about any of
 * that would fork the meter. That file's own header records the lesson
 * being paid for twice already: a more specific `progressbar > trough >
 * progress` rule silently beats the shared one. So this rule sets where the
 * meter SITS and says nothing about what it looks like. */
.nyx-gauge {{
    margin: 2px 2px 0 2px;
}}
/* The state chip goes magma only in the state that means it -- low AND
 * discharging, decided once in `_charge_class`. An outlined pill the rest
 * of the time, which is `47.png`'s chip exactly. */
.nyx-pill.nyx-hot {{
    border-color: {rgba_str(LOAD_HOT, 0.55)};
    color: {LOAD_HOT};
}}
"""


class ChargeGraph(Gtk.DrawingArea):
    """Charge over time. Rule 5: a fill, not a wire; rule 4: the fill is the
    load colour, so a battery running down warms up on its own."""

    def __init__(self):
        super().__init__()
        self.set_content_height(150)
        self.set_hexpand(True)
        self.samples: list[dict] = []
        self.window_secs = 43200
        self.set_draw_func(self._draw)

    def set_data(self, samples: list[dict], window_secs: int) -> None:
        self.samples = samples
        self.window_secs = window_secs
        self.queue_draw()

    # -- helpers ---------------------------------------------------------
    def _text(self, cr, x, y, txt, colour, size=9.0, mono=True,
              align_right=False):
        cr.select_font_face(FONT_MONO if mono else FONT_UI,
                            cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL)
        cr.set_font_size(size)
        cr.set_source_rgba(*face_rgba(colour, 1.0))
        if align_right:
            x -= cr.text_extents(txt)[4]
        cr.move_to(x, y)
        cr.show_text(txt)

    def _draw(self, _area, cr, w, h):
        if not HAS_DEPTH:
            return
        draw_face(cr, 0, 0, w, h, radius=14,
                  ground="elevated", on="surface")

        pad_l, pad_r, pad_t, pad_b = 12, 34, 14, 18
        pw, ph = w - pad_l - pad_r, h - pad_t - pad_b
        if pw <= 8 or ph <= 8:
            return

        pts = [s for s in self.samples
               if isinstance(s.get("c"), (int, float))]
        now = time.time()
        t0 = now - self.window_secs
        pts = [s for s in pts if s.get("t", 0) >= t0]

        # gridlines — rule 3, "present, not read"
        cr.set_line_width(1.0)
        cr.set_source_rgba(*face_rgba(ICE_SEAM, 0.18))
        for frac in (0.0, 0.25, 0.5, 0.75, 1.0):
            y = pad_t + ph * frac
            cr.move_to(pad_l, y)
            cr.line_to(pad_l + pw, y)
            cr.stroke()
        for frac, lab in ((0.0, "100"), (0.5, "50"), (1.0, "0")):
            self._text(cr, w - 8, pad_t + ph * frac + 3, lab,
                       GREY_TERTIARY, align_right=True)

        if len(pts) < 2:
            self._text(cr, w / 2.0 - 92, h / 2.0,
                       "collecting — a point a minute", GREY_TERTIARY,
                       size=11.0, mono=False)
            return

        def px(rec):
            return pad_l + pw * max(0.0, min(1.0,
                                             (rec["t"] - t0) / float(self.window_secs)))

        def py(rec):
            return pad_t + ph * (1.0 - max(0.0, min(100.0,
                                                    float(rec["c"]))) / 100.0)

        colour = load_colour(100.0 - float(pts[-1]["c"]))

        # RULE 5 — the area under the line, so the trace reads as the top of
        # a volume rather than a wire on a flat ground.
        cr.new_path()
        cr.move_to(px(pts[0]), pad_t + ph)
        for rec in pts:
            cr.line_to(px(rec), py(rec))
        cr.line_to(px(pts[-1]), pad_t + ph)
        cr.close_path()
        grad = cairo.LinearGradient(0, pad_t, 0, pad_t + ph)
        grad.add_color_stop_rgba(0.0, *face_rgba(colour, 0.30)[:3], 0.30)
        grad.add_color_stop_rgba(1.0, *face_rgba(colour, 0.0)[:3], 0.0)
        cr.set_source(grad)
        cr.fill()

        cr.set_line_width(2.0)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        cr.set_source_rgba(*face_rgba(colour, 0.95))
        cr.new_path()
        for i, rec in enumerate(pts):
            (cr.move_to if i == 0 else cr.line_to)(px(rec), py(rec))
        cr.stroke()

        # Charging stretches, along the foot. Glacier, not the accent and not
        # a load colour: it is a fact about the mains, not about the number.
        cr.set_source_rgba(*face_rgba(ICE_HOVER, 0.26))
        for i in range(1, len(pts)):
            if str(pts[i].get("s", "")).upper() == "C":
                x0, x1 = px(pts[i - 1]), px(pts[i])
                cr.rectangle(x0, pad_t + ph + 3, max(1.0, x1 - x0), 3)
        cr.fill()

        # THE ACCENT, surface 4 of 4: a 1px baseline seam at alpha. An edge,
        # never type — see the rule-4 collision note at the top of this file.
        cr.set_line_width(1.0)
        cr.set_source_rgba(*face_rgba(A_LIT, 0.22))
        cr.move_to(pad_l, pad_t + ph + 0.5)
        cr.line_to(pad_l + pw, pad_t + ph + 0.5)
        cr.stroke()


class BatteryWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title="NYXUS Battery Health")
        self.set_default_size(600, 780)
        if HAS_CHROME:
            try:
                install_chrome(self, page_key="_battery")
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
        want = self._settings.get("range")
        self._range = want if want in dict(RANGES) else DEFAULT_RANGE
        self._last_sample = 0.0
        # ⚠ A SENTINEL, NOT (). Caught by a probe rather than by reading: the
        # first draft initialised this to the empty tuple, so on a machine
        # with NO BATTERY the first tick computed sig == () == self._sig,
        # `_build` never ran, and the window came up EMPTY — the explicit
        # "No battery detected" page silently gone on exactly the hardware
        # it exists for, which is every tower and VM. None can never equal a
        # tuple, so the first tick always builds.
        self._sig = None
        self._cards: dict = {}
        self._seg_buttons: list = []
        self._opened = time.time()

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
        self._tick()
        GLib.timeout_add_seconds(REFRESH_SECONDS, self._tick)

    # ── chrome ──────────────────────────────────────────────────────────
    def _masthead(self) -> Gtk.Widget:
        band = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        band.add_css_class("nyx-masthead")
        brand = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        kicker = Gtk.Label(label="BATTERY", xalign=0)
        kicker.add_css_class("nyx-kicker")
        word = Gtk.Label(label="Nyxus Suxyn", xalign=0)
        word.add_css_class("nyx-wordmark")
        brand.append(kicker)
        brand.append(word)
        band.append(brand)
        band.append(Gtk.Box(hexpand=True))
        self._summary = Gtk.Label(label="—", xalign=1)
        self._summary.add_css_class("nyx-pill")
        self._summary.set_valign(Gtk.Align.CENTER)
        band.append(self._summary)
        return band

    # ── the loop ────────────────────────────────────────────────────────
    def _tick(self) -> bool:
        snaps = [battery_snapshot(p) for p in find_batteries()]
        now = time.time()
        if snaps and now - self._last_sample >= SAMPLE_SECONDS:
            self._last_sample = now
            for snap in snaps:
                append_sample(snap)
        sig = tuple(s["name"] for s in snaps)
        if sig != self._sig:
            self._sig = sig
            self._build(snaps)
        self._update(snaps)
        return GLib.SOURCE_CONTINUE

    # ── build once ──────────────────────────────────────────────────────
    def _build(self, snaps: list[dict]):
        self._cards = {}
        self._seg_buttons = []
        if not snaps:
            # ⚠ THE LARGEST EMPTY REGION IN THE PRODUCT, and it is what this
            # app shows on the owner's own hardware: his machine is a tower,
            # so `find_batteries()` returns [] and THIS is the window he sees.
            # `Adw.StatusPage` is transparent — a symbolic icon and two lines
            # of type on 600x780 of whatever is underneath, which before the
            # field was the void. `empty_plate` is the same copy standing on a
            # bounded object, with the drawn field filling the region around
            # it. The copy is kept verbatim; only the ground changed.
            self._scroller.set_child(empty_plate(
                icon="▭",
                title=("No battery detected.\n\n"
                       "This machine has no battery exposed under "
                       "/sys/class/power_supply — desktops, servers and most "
                       "VMs land here. Nothing is wrong."),
            ))
            return
        page = Adw.PreferencesPage()
        for snap in snaps:
            page.add(self._battery_group(snap))
        page.add(self._graph_group())
        self._scroller.set_child(page)

    ROWS = (
        ("capacity", "Charge", "%", True),
        ("status", "Status", "", False),
        ("remaining", "Time remaining", "", False),
        ("health", "Health (full vs design)", "%", False),
        ("wear", "Wear since first record", "", False),
        ("cycles", "Cycle count", "", False),
        ("watts", "Power draw", "W", False),
        ("technology", "Technology", "", False),
    )

    def _battery_group(self, snap) -> Adw.PreferencesGroup:
        """One battery, as a raised object on a ground of its own.

        Rule 1 is why the `.nyx-panel-ground` box exists: libadwaita drops a
        boxed list straight onto the window, so the card and the window were
        one value. Rule 3 is why charge is built with `value_label` and the
        rest are not - charge is what you opened this app to read, so it is
        the one bright thing and everything else steps down.
        """
        group = Adw.PreferencesGroup()
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        if HAS_DEPTH:
            panel.add_css_class("nyx-panel-ground")

        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        pip = Gtk.Box()
        pip.add_css_class("nyx-section-pip")
        pip.set_valign(Gtk.Align.CENTER)
        head.append(pip)
        title = Gtk.Label(label=snap["name"], xalign=0)
        title.add_css_class("nyx-section")
        head.append(title)
        head.append(Gtk.Box(hexpand=True))
        model = " ".join(x for x in (snap["manufacturer"], snap["model"]) if x)
        if model:
            trail = Gtk.Label(label=model)
            trail.add_css_class("nyx-section-trail")
            trail.set_ellipsize(Pango.EllipsizeMode.END)
            head.append(trail)
        panel.append(head)

        # ── THE GAUGE (2026-09-07) ───────────────────────────────────────
        # ⚠ A BATTERY APP WITH NO METER IN IT. This window reported charge
        # as a number and nothing else, while the owner's vitals widget --
        # `50.png`, the reference for the whole build -- draws `Battery 97%
        # remaining · charging` as a METER with a pale catch-light on its
        # head, sitting in the same column as Processor, Memory and
        # Temperature. A battery is the most gauge-shaped fact a machine
        # has and this app was the one place in the build not drawing it.
        #
        # It is a stock `Gtk.ProgressBar` ON PURPOSE. `nyxus_glass` carries
        # exactly one `progressbar progress, levelbar block.filled` rule, so
        # every meter in the build is one declaration -- and Lane 1 is
        # rebuilding that declaration to `CellMeter`'s counted capsules.
        # Anything hand-drawn here would be a second meter that does not
        # follow it, which is the four-rival-ground-modules mistake wearing
        # different clothes.
        gauge = Gtk.ProgressBar()
        gauge.set_valign(Gtk.Align.CENTER)
        gauge.add_css_class("nyx-gauge")
        panel.append(gauge)
        gauge_cap = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        # LABEL / VALUE / CHIP -- the `47.png` hierarchy, which is the one
        # thing in this lane the owner said was close to right. Three
        # different treatments, never three greys.
        gcap_l = Gtk.Label(label="Charge", xalign=0)
        gcap_l.add_css_class("nyx-label")
        gauge_cap.append(gcap_l)
        gauge_cap.append(Gtk.Box(hexpand=True))
        gcap_v = Gtk.Label(label="—")
        gcap_v.add_css_class("nyx-value")
        gcap_v.add_css_class("nyx-calm")
        gauge_cap.append(gcap_v)
        gcap_c = Gtk.Label(label="")
        gcap_c.add_css_class("nyx-pill")
        gauge_cap.append(gcap_c)
        panel.append(gauge_cap)

        card = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        # ⚠ NOT `boxed-list` any more. That class is in `nyxus_glass`'s card
        # selector list, so this listbox wore `widget_face()` across the
        # largest region in the window — see `.nyx-rowlist` in EXTRA_CSS for
        # the measurement and the reasoning. The material did not go away; it
        # moved onto the rows, which are the size it is right at.
        card.add_css_class("nyx-rowlist")
        widgets: dict = {"pip": pip, "rows": {}, "gauge": gauge,
                         "gauge_value": gcap_v, "gauge_chip": gcap_c}
        for key, label, unit, bright in self.ROWS:
            row = Adw.ActionRow(title=label)
            if HAS_DEPTH and bright:
                suffix = value_label("—", unit=unit, css="nyx-calm")
            else:
                # Everything that is not the headline reads on the quiet rung.
                # This is the half of rule 3 that gets forgotten: making one
                # thing bright only works if the rest step DOWN.
                suffix = Gtk.Label(label="—")
                suffix.add_css_class("nyx-unit" if HAS_DEPTH else "dim-label")
            suffix.set_valign(Gtk.Align.CENTER)
            row.add_suffix(suffix)
            card.append(row)
            widgets["rows"][key] = (row, suffix, unit, bright)
        panel.append(card)
        group.add(panel)
        self._cards[snap["name"]] = widgets
        return group

    def _graph_group(self) -> Adw.PreferencesGroup:
        group = Adw.PreferencesGroup()
        panel = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        if HAS_DEPTH:
            panel.add_css_class("nyx-panel-ground")

        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        lab = Gtk.Label(label="CHARGE HISTORY", xalign=0)
        lab.add_css_class("nyx-graph-head")
        lab.set_valign(Gtk.Align.CENTER)
        head.append(lab)
        head.append(Gtk.Box(hexpand=True))
        for name, secs in RANGES:
            btn = Gtk.Button(label=name)
            btn.add_css_class("nyx-seg")
            btn.set_valign(Gtk.Align.CENTER)
            btn.set_tooltip_text("Show the last %s" % name)
            btn.connect("clicked", self._pick_range, name)
            if name == self._range:
                btn.add_css_class("nyx-seg-on")
            head.append(btn)
            self._seg_buttons.append((name, btn))
        panel.append(head)

        self._graph = ChargeGraph()
        panel.append(self._graph)
        self._graph_cap = Gtk.Label(label="", xalign=0)
        self._graph_cap.add_css_class("nyx-caption")
        self._graph_cap.set_wrap(True)
        panel.append(self._graph_cap)
        group.add(panel)
        return group

    def _pick_range(self, _btn, name: str):
        self._range = name
        self._settings["range"] = name
        save_settings(self._settings)
        for label, btn in self._seg_buttons:
            if label == name:
                btn.add_css_class("nyx-seg-on")
            else:
                btn.remove_css_class("nyx-seg-on")
        self._tick()

    # ── push values ─────────────────────────────────────────────────────
    #: When a discharging battery stops being calm and becomes the thing on
    #: screen that MATTERS. `Widgets.qml` gives the battery cell
    #: `banded: false` and decides `hot` itself; this is that decision, in
    #: one place, so the gauge, the value and the pip cannot disagree.
    LOW_AT = 20.0

    @staticmethod
    def _charge_class(snap) -> str:
        """Rule 4 - the colour says how much attention the number wants, and
        the machine generates it, so the screen changes through the day
        instead of being a painting of a battery.

        ⚠ 2026-09-07 -- THIS IS NOW THE WIDGETS' OWN RULE, NOT AN INVERSION
        OF THE LOAD LADDER, and the difference is not cosmetic.

        It used to feed `100 - capacity` into `load_colour`, which sounds
        right and produces a battery that turns GOLD at 40% and MAGMA at 15%
        **while it is plugged in and charging**. A machine on mains at 15%
        is not in any trouble; it is filling up. Colour that fires when
        nothing is wrong is how a build teaches its owner to ignore colour.

        `Widgets.qml` sets `banded: false` on the battery cell for exactly
        this reason: an inverted scale does not get to let the VALUE choose
        its band, so the caller chooses, and the caller's rule is "low AND
        not charging". `nyxus_palette.load_band(..., banded=False)` is that
        contract, shared, so the app and the widget cannot drift apart.
        """
        cap = snap.get("capacity")
        if cap is None or not HAS_DEPTH:
            return ""
        try:
            pct = float(cap)
        except (TypeError, ValueError):
            return ""
        charging = str(snap.get("status", "")).lower() in ("charging", "full")
        fill, _peak = load_band(
            pct, banded=False,
            hot=(pct <= BatteryWindow.LOW_AT and not charging))
        return "nyx-hot" if fill == BAND_HOT else "nyx-calm"

    @staticmethod
    def _set_suffix(suffix, text: str, unit: str, bright: bool, css: str):
        """`value_label` builds [value, unit]; updating in place keeps the
        shared helper as the single definition of the ladder instead of
        forking it here."""
        if not bright:
            suffix.set_label(("%s %s" % (text, unit)).strip())
            return
        v = suffix.get_first_child()
        if v is None:
            return
        v.set_label(text)
        for cls in ("nyx-calm", "nyx-busy", "nyx-hot"):
            v.remove_css_class(cls)
        if css:
            v.add_css_class(css)

    @staticmethod
    def _push_gauge(widgets, snap, cls: str) -> None:
        """The charge meter, its value and its state chip.

        Three treatments for three jobs, which is `47.png`'s whole lesson:
        the LABEL names the row and stays quiet, the VALUE is the number you
        came to read, and the CHIP is an outlined pill carrying the status.
        Three greys would be the defect; this is three different things.

        ⚠ THE METER IS FED A FRACTION AND NOTHING ELSE. It takes no colour
        from here: `nyxus_glass` holds the single `progressbar progress`
        declaration for the whole build and Lane 1 is rebuilding it to
        `CellMeter`'s banded capsules. Painting this one locally would fork
        the meter -- the exact mistake `_meter_fill()`'s own warning
        records, twice.
        """
        gauge = widgets.get("gauge")
        if gauge is None:
            return
        cap = snap.get("capacity")
        try:
            pct = float(cap)
        except (TypeError, ValueError):
            gauge.set_fraction(0.0)
            gauge.set_visible(False)
            return
        gauge.set_visible(True)
        gauge.set_fraction(max(0.0, min(1.0, pct / 100.0)))

        value = widgets.get("gauge_value")
        if value is not None:
            value.set_label("%d%%" % round(pct))
            for c in ("nyx-calm", "nyx-busy", "nyx-hot"):
                value.remove_css_class(c)
            value.add_css_class(cls or "nyx-calm")

        chip = widgets.get("gauge_chip")
        if chip is not None:
            status = str(snap.get("status") or "").strip().lower()
            chip.set_label(status or "unknown")
            chip.set_visible(bool(status))
            # Magma on the chip only when the state is the one that MATTERS
            # -- low and running down. Everywhere else it is an outlined
            # pill in the quiet rung, because "discharging" at 90% is not
            # news and colour that fires on non-news is colour nobody reads.
            chip.remove_css_class("nyx-hot")
            if cls == "nyx-hot":
                chip.add_css_class("nyx-hot")

    def _update(self, snaps: list[dict]):
        if not snaps:
            self._summary.set_label("no battery")
            return
        pack = []
        for snap in snaps:
            widgets = self._cards.get(snap["name"])
            if not widgets:
                continue
            cls = self._charge_class(snap)
            self._push_gauge(widgets, snap, cls)
            pip = widgets["pip"]
            pip.remove_css_class("alert")
            pip.remove_css_class("warn")
            if cls == "nyx-hot":
                pip.add_css_class("alert")
            elif cls == "nyx-busy":
                pip.add_css_class("warn")

            hist = load_history(snap["name"])
            values = {
                "capacity": _fmt(snap["capacity"]),
                "status": snap["status"],
                "remaining": human_span(snap.get("hours")),
                "health": _fmt(snap["health"]),
                "wear": self._wear_text(snap, hist),
                "cycles": _fmt(snap["cycles"]),
                "watts": _fmt(snap["watts"]),
                "technology": _fmt(snap["technology"]),
            }
            kind = snap.get("hours_kind")
            for key, (row, suffix, unit, bright) in widgets["rows"].items():
                if key == "remaining":
                    row.set_title("Time to full" if kind == "full"
                                  else "Time to empty" if kind == "empty"
                                  else "Time remaining")
                self._set_suffix(suffix, values[key], unit, bright,
                                 cls if bright else "")
            if snap["capacity"] is not None:
                pack.append("%s %s%%" % (snap["name"], snap["capacity"]))

        span = human_span(snaps[0].get("hours"))
        head = " · ".join(pack) if pack else "—"
        if span != "—":
            head += "  ·  %s to %s" % (span, snaps[0].get("hours_kind") or "go")
        self._summary.set_label(head)
        self._refresh_graph(snaps[0]["name"])

    @staticmethod
    def _wear_text(snap, hist: list[dict]) -> str:
        """Health now against the earliest health this app ever recorded.

        ⚠ It says "—" until there are two DIFFERENT health readings, and that
        is deliberate rather than a stub: firmware updates `energy_full` every
        few charge cycles, so a fresh install has one number and inventing a
        trend from it would be a confident wrong answer. What is on screen is
        always something that was measured."""
        now = snap.get("health")
        firsts = [r for r in hist if isinstance(r.get("h"), (int, float))]
        if now is None or not firsts:
            return "—"
        first = firsts[0]
        if abs(float(first["h"]) - float(now)) < 0.05:
            return "no change in %s" % human_age(time.time() - first["t"])
        delta = float(now) - float(first["h"])
        return "%+.1f pts over %s" % (delta,
                                      human_age(time.time() - first["t"]))

    def _refresh_graph(self, name: str):
        graph = getattr(self, "_graph", None)
        if graph is None:
            return
        secs = dict(RANGES).get(self._range, 43200)
        hist = load_history(name)
        graph.set_data(hist, secs)
        inwin = [r for r in hist
                 if r.get("t", 0) >= time.time() - secs
                 and isinstance(r.get("c"), (int, float))]
        if len(inwin) < 2:
            self._graph_cap.set_label(
                "%d point(s) in the last %s. This app records one a minute "
                "while it is open; the file is %s."
                % (len(inwin), self._range, history_path()))
            return
        lo = min(float(r["c"]) for r in inwin)
        hi = max(float(r["c"]) for r in inwin)
        charged = sum(1 for r in inwin if str(r.get("s", "")).upper() == "C")
        self._graph_cap.set_label(
            "%d points over %s · low %.0f%% · high %.0f%% · %d on mains"
            % (len(inwin), self._range, lo, hi, charged))


class NyxusBattery(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID)

    def do_activate(self):
        win = self.get_active_window() or BatteryWindow(self)
        win.present()


if __name__ == "__main__":
    sys.exit(NyxusBattery().run(sys.argv))
