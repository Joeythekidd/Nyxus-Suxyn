#!/usr/bin/env python3
"""
NYXUS Backup — the restore-point window.

Lists restore points, creates them, restores and deletes — through
`/usr/local/libexec/nyxus-backup-helper`, the whitelisted pkexec helper the
rest of this build already uses. The helper picks snapper first and timeshift
second, so this window works on the shipped image AND on a timeshift box
without knowing which it is until it asks.

Wired into Settings → System → Backup (page key "backup").
Keybind: Super+Ctrl+B (added in hyprland.conf).
Logs to ~/.cache/nyxus/backup.log.

── 2026-09-07 · THE APP WAS DEAD ON THE MACHINE IT SHIPS TO ──────────────────
Measured before anything was written, and it is the finding that shaped the
whole round:

  · `iso-builder/nyx-profile/packages.x86_64` line 816 packages **snapper**.
    **timeshift is in NEITHER package list.** So on the shipped image
    `HAS_TIMESHIFT` is False and this window drew one apology paragraph and
    nothing else — the flagship Backup app, empty, on every machine.
  · Every action it had (`create` / `restore` / `delete`) called
    `pkexec timeshift …` directly. On the image there is no timeshift, so all
    four were dead code behind a dead check.
  · `/usr/local/libexec/nyxus-backup-helper` — root-installed, subcommand
    whitelisted, snapper-first — has existed since 2026-08-04 r2, and
    `nyxus_settings_pages_personal.BackupPage` drives it correctly. **This app
    was the only snapshot surface in the build that did not know it existed.**
  · And the apology pointed at Settings, while Settings' own System card
    ("Restore points", `nyxus_settings_pages_system.py`) points back HERE with
    the note "State needs Backup to read". **A closed loop: each surface told
    the user to go to the other one.**

So the backend work here is not a new backend. It is wiring this window onto
the one the build already ratified, and deleting a second, wrong one. The
parsers below are the same contract `BackupPage` reads, kept deliberately
identical rather than tidier — two readers of one table that disagree is the
drift `TRK-3275` is on record about.

⚠ NOTHING HERE FABRICATES A NUMBER. Where a value needs root and root was
refused, the UI says so in words; it never guesses and never shows a plausible
zero. `snapshot_volume()` returns the path it measured so the figure carries
its own ruler.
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
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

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
from gi.repository import Adw, Gdk, GLib, Gio, Gtk  # noqa: E402

HOME = Path(os.path.expanduser("~"))
CACHE = HOME / ".cache" / "nyxus"
CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "backup.log"
TIMESHIFT_JSON = Path("/etc/timeshift/timeshift.json")

log = logging.getLogger("nyxus_backup")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=512_000,
                                          backupCount=3)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)


def have(cmd: str) -> str | None:
    return shutil.which(cmd)


# ── THE PRIVILEGED SEAM ────────────────────────────────────────────────────
# One helper, whitelisted subcommands, installed root-owned. `NYXUS_BACKUP_HELPER`
# overrides the path AND drops pkexec, because a gate running inside the nested
# capture harness has no polkit agent — the same shape as `NYXUS_APP_DIR`, which
# nyxus_glass documents for exactly this reason. It is a test seam, not a
# privilege hole: without it the path is fixed and pkexec is mandatory.
HELPER_DEFAULT = "/usr/local/libexec/nyxus-backup-helper"
HELPER_OVERRIDE = os.environ.get("NYXUS_BACKUP_HELPER") or ""
HELPER = HELPER_OVERRIDE or HELPER_DEFAULT
HAS_HELPER = bool(HELPER) and Path(HELPER).exists()
HAS_PKEXEC = os.access("/usr/bin/pkexec", os.X_OK)   # S-1
HAS_SNAPPER = bool(have("snapper"))
HAS_TIMESHIFT = bool(have("timeshift"))


def helper_argv(action: str, *args: str) -> list[str]:
    """The helper call, with pkexec unless the dev override is in force."""
    base = [HELPER, action, *args]
    if HELPER_OVERRIDE:
        return base
    return ["/usr/bin/pkexec", *base]


def backend_name() -> str:
    """Which engine will actually run, named honestly for the UI.

    The helper prefers snapper and falls back to timeshift; this mirrors that
    decision rather than asserting one, so the chip in the header can never
    claim an engine the helper would not have used.
    """
    if HAS_SNAPPER:
        return "snapper"
    if HAS_TIMESHIFT:
        return "timeshift"
    return ""


def root_fstype() -> str:
    rc, out, _ = _run_capture(["findmnt", "-no", "FSTYPE", "/"], timeout=3)
    return (out or "").strip() if rc == 0 else ""


@dataclass
class Snapshot:
    name: str          # what the row shows
    tag: str           # timeshift O/B/H/D/W/M, or snapper's type
    created: str       # raw date string as the backend printed it
    desc: str = ""
    sid: str = ""      # the id restore/delete must be given
    when: datetime | None = None      # parsed, or None if unparseable
    trigger: str = ""  # "before update" / "scheduled" / "manual" …
    engine: str = ""


# ---------- backend integration ----------
def _run_capture(cmd: list[str], timeout: int = 60) -> tuple[int, str, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True,
                           timeout=timeout, check=False)
        return r.returncode, r.stdout, r.stderr
    except FileNotFoundError:
        return 127, "", f"{cmd[0]} not found"
    except subprocess.TimeoutExpired:
        return 124, "", "timeout"
    except Exception as e:
        return 1, "", str(e)


# The trigger, from what the engine itself recorded. Lifted deliberately
# unchanged from `nyxus_settings_pages_personal.BackupPage._trigger_label` —
# snap-pac writes pre/post pacman pairs, the updater writes pre-update-<stamp>,
# the timeline timer writes cleanup=timeline, the helper writes the user's own
# comment. Two surfaces classifying one table by two rules is how the same
# snapshot ends up labelled two different things in two windows.
def trigger_label(kind: str, desc: str, cleanup: str = "") -> str:
    d = (desc or "").strip().lower()
    if "pre-update" in d or kind == "pre":
        return "before update"
    if kind == "post":
        return "after update"
    if cleanup.strip().lower() == "timeline" or d == "timeline":
        return "scheduled"
    if d.startswith("manual"):
        return "manual"
    return (desc or "").strip() or "manual"


# snapper prints a locale date ("Sat 30 Aug 2026 03:00:02 AM EDT"); timeshift
# names its snapshots "2026-09-06_03-00-01". Both are tried, and an
# unparseable date is None rather than now() — a wrong age is worse than none.
# snapper's `Type` column is single / pre / post. Truncating it to fit a chip
# produced "sing", which reads as a typo rather than a category — so the tags
# are MAPPED, not cut. PRE/POST are kept spelled because they are a pair and a
# single letter would make them one letter apart on the most important
# distinction in the list.
_SNAPPER_TAGS = {"single": "S", "pre": "PRE", "post": "POST"}


_SNAPPER_DATE_FORMATS = (
    "%a %d %b %Y %I:%M:%S %p %Z",
    "%a %d %b %Y %I:%M:%S %p",
    "%a %b %d %Y %I:%M:%S %p %Z",
    "%Y-%m-%d %H:%M:%S",
)


def _parse_when(text: str) -> datetime | None:
    t = (text or "").strip()
    if not t:
        return None
    m = re.match(r"^(\d{4}-\d{2}-\d{2})_(\d{2})-(\d{2})-(\d{2})$", t)
    if m:
        try:
            return datetime.strptime(
                f"{m.group(1)} {m.group(2)}:{m.group(3)}:{m.group(4)}",
                "%Y-%m-%d %H:%M:%S")
        except ValueError:
            return None
    for fmt in _SNAPPER_DATE_FORMATS:
        try:
            return datetime.strptime(t, fmt)
        except ValueError:
            continue
    # Trailing timezone abbreviations vary by locale; drop the last token once.
    parts = t.split()
    if len(parts) > 1:
        for fmt in _SNAPPER_DATE_FORMATS:
            try:
                return datetime.strptime(" ".join(parts[:-1]), fmt)
            except ValueError:
                continue
    return None


def parse_snapshots(out: str) -> list[Snapshot]:
    """Both table shapes, one list. Newest LAST, as both backends print them.

    ⚠ snapper's row 0 is a pseudo-snapshot for "current" with no date. It is
    not a restore point and is dropped — restoring to it is meaningless and
    counting it would inflate every tally on the deck by one.
    """
    snaps: list[Snapshot] = []
    for line in (out or "").splitlines():
        s = line.strip()
        if not s:
            continue
        # snapper: " 42 | single |  | Sat 30 Aug 2026 … | root | timeline | … "
        m_sp = re.match(r"^(\d+)\s*\|", s)
        # timeshift: "1  >  2026-05-13_07-30-01  D  description"
        m_ts = re.match(
            r"^(\d+)\s*[>\s]\s*(\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2})"
            r"\s+([A-Z])\s*(.*)$", s)
        if m_sp:
            sid = m_sp.group(1)
            parts = [p.strip() for p in s.split("|")]
            kind = parts[1] if len(parts) > 1 else ""
            when_s = parts[3] if len(parts) > 3 else ""
            cleanup = parts[5] if len(parts) > 5 else ""
            desc = parts[6] if len(parts) > 6 else ""
            if sid == "0" and not when_s:
                continue                     # the "current" pseudo-row
            parsed = _parse_when(when_s)
            # snapper prints a locale date ("Sat 30 Aug 2026 03:00:02 AM EDT").
            # Normalised for the row so the list reads as one column of
            # timestamps rather than a ragged sentence — and so a snapper row
            # and a timeshift row look like the same kind of thing.
            snaps.append(Snapshot(
                name=(parsed.strftime("%Y-%m-%d %H:%M:%S") if parsed
                      else (when_s or f"#{sid}")),
                tag=_SNAPPER_TAGS.get((kind or "").strip().lower(),
                                      (kind or "S").upper()[:4]),
                created=when_s, desc=desc, sid=sid,
                when=parsed,
                trigger=trigger_label(kind, desc, cleanup),
                engine="snapper"))
        elif m_ts:
            name = m_ts.group(2)
            tag = m_ts.group(3)
            desc = m_ts.group(4).strip()
            snaps.append(Snapshot(
                name=name, tag=tag, created=name, desc=desc, sid=name,
                when=_parse_when(name),
                # timeshift tags: O = on-demand, B/H/D/W/M = the ladder.
                trigger="manual" if tag == "O" else "scheduled",
                engine="timeshift"))
    return snaps


def list_snapshots() -> tuple[list[Snapshot], str]:
    """(snapshots, error). An empty list with an empty error means "none yet".

    The error string is shown to the user verbatim, because "pkexec denied" and
    "no engine installed" are different problems with different fixes and a
    single "no snapshots" would hide both.
    """
    if not backend_name():
        return [], "no snapshot engine installed"
    if HAS_HELPER:
        rc, out, err = _run_capture(helper_argv("list"), timeout=25)
        if rc == 0:
            return parse_snapshots(out), ""
        helper_err = (err or "").strip()
    else:
        helper_err = f"{HELPER} is not installed"
    # Unprivileged read — snapper allows it for members of its config's
    # ALLOW_GROUP, and it costs nothing to try before reporting failure.
    if HAS_SNAPPER:
        rc, out, err = _run_capture(["snapper", "list"], timeout=12)
        if rc == 0:
            return parse_snapshots(out), ""
    return [], helper_err or "could not read the snapshot list"


def load_schedule() -> dict[str, str]:
    """Read Timeshift schedule flags from its JSON config. Falls back to
    safe defaults so the UI never crashes when timeshift isn't yet
    initialized."""
    defaults = {"hourly": "false", "daily": "true",
                "weekly": "true", "monthly": "false", "boot": "true"}
    if not TIMESHIFT_JSON.exists():
        return defaults
    try:
        data = json.loads(TIMESHIFT_JSON.read_text())
        return {
            "hourly":  data.get("schedule_hourly",  defaults["hourly"]),
            "daily":   data.get("schedule_daily",   defaults["daily"]),
            "weekly":  data.get("schedule_weekly",  defaults["weekly"]),
            "monthly": data.get("schedule_monthly", defaults["monthly"]),
            "boot":    data.get("schedule_boot",    defaults["boot"]),
        }
    except Exception as e:
        log.warning("schedule read failed: %s", e)
        return defaults


# ---------- the volume the snapshots live on ----------
# ⚠ THE NUMBER CARRIES ITS RULER. This returns the path it measured, and the
# label prints it. A "94% full" with no statement of WHAT is 94% full is the
# unit-less percentage the 2026-08-17 ruling refused.
def snapshot_volume() -> tuple[Path, str]:
    """(path, how it was chosen). Never raises; "/" is the honest last resort."""
    ts_mount = Path("/run/timeshift/backup")
    if ts_mount.exists():
        return ts_mount, "timeshift backup mount"
    if TIMESHIFT_JSON.exists():
        try:
            data = json.loads(TIMESHIFT_JSON.read_text())
            uuid = (data.get("backup_device_uuid") or "").strip()
            if uuid:
                dev = Path("/dev/disk/by-uuid") / uuid
                rc, out, _ = _run_capture(
                    ["findmnt", "-no", "TARGET", str(dev)], timeout=3)
                tgt = (out or "").strip().splitlines()
                if rc == 0 and tgt and Path(tgt[0]).exists():
                    return Path(tgt[0]), f"backup_device_uuid {uuid[:8]}…"
        except Exception as e:
            log.debug("backup device lookup failed: %s", e)
    # snapper snapshots are btrfs subvolumes of the root filesystem, so the
    # root volume IS the volume they consume. That is a fact about the
    # engine, not a fallback.
    if HAS_SNAPPER:
        return Path("/"), "root volume (snapper subvolumes live here)"
    return Path("/"), "root volume"


def volume_usage(path: Path) -> tuple[int, int, float] | None:
    """(used, total, percent-used) or None when the volume cannot be read."""
    try:
        st = os.statvfs(str(path))
    except OSError as e:
        log.warning("statvfs %s failed: %s", path, e)
        return None
    total = st.f_blocks * st.f_frsize
    if total <= 0:
        return None
    # f_bavail, not f_bfree: the reserved blocks are not space the user has.
    avail = st.f_bavail * st.f_frsize
    used = total - avail
    return used, total, (used / total) * 100.0


def fmt_bytes(n: float) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024.0 or unit == "TB":
            return f"{n:.0f} {unit}" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024.0
    return f"{n:.1f} TB"


def fmt_age(when: datetime | None) -> str:
    """"3 days ago". Unknown stays unknown — never "just now" by default."""
    if when is None:
        return "unknown"
    secs = (datetime.now() - when).total_seconds()
    if secs < 0:
        return "in the future"
    if secs < 90:
        return "just now"
    if secs < 3600:
        return f"{int(secs // 60)} min ago"
    if secs < 86400:
        h = int(secs // 3600)
        return f"{h} hour{'s' if h != 1 else ''} ago"
    d = int(secs // 86400)
    if d < 31:
        return f"{d} day{'s' if d != 1 else ''} ago"
    mo = d // 30
    return f"{mo} month{'s' if mo != 1 else ''} ago"


# ---------- GUI ----------
# ⚠ 2026-08-28, THIS APP WORE NOTHING SHARED.
#
# It imported neither nyxus_glass nor nyxus_chrome and installed its own
# sheet at PRIORITY_APPLICATION, so it was the one window in the build that
# had never seen the material: a flat opaque `#040b0e` body, a plum heading,
# `#fff` and two off-palette greys (rgba(230,232,238,...)) that appear in no
# ladder this build owns. It now takes the widget face from `nyxus_glass`
# like every other app and keeps ONLY the rules that are its own.
try:
    from nyxus_palette import (WHITE_OFF as TXT, GREY_LIGHT, GREY_TERTIARY,
                               VOID, accent_depth, derive, rgba_str)
except Exception:                                      # pragma: no cover
    # ⚠ TWO GREYS, NOT THREE. TRK-3935. The secondary and the dim rung were
    # typed separately here purely to mirror the palette's shape, and this
    # branch runs only when the palette is GONE — at which point a
    # hand-maintained copy of a ladder is a liability, not a safety net.
    # `GREY_LIGHT` collapses onto the dim rung: one step of hierarchy lost
    # in a case where the whole material is already absent.
    TXT = "#f4f0f4"; GREY_TERTIARY = "#b2aeb3"; GREY_LIGHT = GREY_TERTIARY
    VOID = "#050407"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, {int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def derive(base_hex: str, light: float = 0.0, sat: float = 0.0) -> str:
        return base_hex

    def accent_depth(_app: str) -> dict:
        # ⚠ COLLAPSED TO THE THREE CANONICAL STOPS, and the two intermediate
        # rungs are deliberately absent. Gate 13q11's subject is that every
        # colour in the SHIPPED TREE is one `theme/accent.json` names, and a
        # derived rung is by construction not one -- that is what "a new
        # colour" means. The discriminator that resolves it (CHECKLIST,
        # 2026-09-07) is that a colour COMPUTED at runtime from palette
        # members is not a colour in the tree while a colour TYPED as a
        # constant is; and this branch runs only when `nyxus_palette` is
        # missing, so there is nothing here to compute from. Without the
        # palette the window degrades to the ramp it always had and loses the
        # two intermediate rungs. A flatter window is the right failure mode;
        # an untraceable hex is not.
        # `chosen` collapses onto `lit` for the same reason the two
        # intermediate rungs are already absent: two literals cannot be
        # kept honest against a palette that is not there to check them.
        _az_body, _az_lit = "#201f22", "#9e9a9f"
        return {"family": "azure",
                "ground": _az_body, "panel": _az_body,
                "card": _az_body, "chosen": _az_lit, "lit": _az_lit}

# ⚠ THE THRESHOLDS LIVE IN ONE PLACE NOW. TRK-3933. This app carried its own
# 60/85 ladder in `_update_deck` AND a second copy in this shim, so a move in
# the widgets' bands would have left the meter and the readout disagreeing
# about whether a volume is hot. `load_band()` in `nyxus_palette` is the
# `CellMeter.qml:75-87` ladder itself, and it returns the catch-light with
# the fill because a band is a PAIR in the widgets, never a single colour.
try:
    from nyxus_palette import (load_band, LOAD_CALM, LOAD_BUSY, LOAD_HOT,
                               LOAD_BUSY_AT, LOAD_HOT_AT)
except Exception:                                      # pragma: no cover
    LOAD_CALM, LOAD_BUSY, LOAD_HOT = "#e1dce1", "#d8a464", "#ff7847"
    LOAD_BUSY_AT, LOAD_HOT_AT = 60, 85

    def load_band(pct, *, banded=True, hot=False):
        if hot or pct >= LOAD_HOT_AT:
            return LOAD_HOT, LOAD_HOT
        if pct >= LOAD_BUSY_AT:
            return LOAD_BUSY, LOAD_BUSY
        return LOAD_CALM, LOAD_CALM

try:
    from nyxus_glass import glass_stack
except Exception:                                      # pragma: no cover
    def glass_stack(over=()) -> str:
        return ""

# ── THE LADDER, five levels, one family ────────────────────────────────────
# Owner, 2026-09-07: "everything needs in depths features with different
# colors at different levels and depths". `accent_depth()` returns the azure
# family's own five rungs, hue-locked at 209 deg — Backup is in the file
# family (Files, Archive, Backup, Drop) and wears its accent, not a second
# blue invented here.
# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

_D_AS_HANDED = accent_depth("backup")
_D = _on_glass(_D_AS_HANDED)
AZ_GROUND = _D["ground"]     # the window's own tint
AZ_PANEL = _D["panel"]       # a region OF the window: the deck, the well
AZ_CARD = _D["card"]         # an object standing on that region
AZ_CHOSEN = _D["chosen"]     # the one you picked
AZ_LIT = _D["lit"]           # reserved, see below

# ⚠ AZURE_IDENT — THE IDENTITY EDGE, WHICH IS NOT THE FAMILY'S `lit` RUNG.
# This rung exists for one measured reason, and it is the GOLD_IDENT ruling
# applied to the other end of the palette. `#52a0ea` — azure glow, which IS
# `accent_depth("backup")["lit"]` — is already spoken for build-wide as
# `nyxus_appkit.PAIR_OUT`, the "outbound / write" half of DEPTH rule 6's
# pair. Rule 4 outranks identity: outbound MEANS something and an app's name
# does not, so the identity is what moves.
#
# It moves UP the same ramp rather than sideways: same hue (209 deg, 0.32 deg
# off after HLS round-tripping), one notch lighter, slightly desaturated, so
# it reads as LIGHT falling on an edge rather than as a value someone chose.
# The alternative — a second hue for Backup — is what rule 8 exists to stop.
# Derived from the rung as the palette hands it out, and put on the glass
# after: `derive` holds a hue, and a rung already on the glass has none to hold.
AZURE_IDENT = _on_glass(derive(_D_AS_HANDED["lit"], 0.14, -0.12))

# And the other half of that ruling is not a colour: AZURE_IDENT is worn ONLY
# as an edge at alpha and as the wordmark, never as a fill and never on a
# number. The build's own discriminator — alpha means seam, solid means state
# (audit item 23) — applied to a hue, so no capture can confuse the two azures.
LIT_TOP = rgba_str(AZURE_IDENT, 0.16)
LIT_TOP_SOFT = rgba_str(AZURE_IDENT, 0.10)

# The load bands. These MEAN something (DEPTH rule 4) and they are the one
# thing in this window allowed to be brighter than the azure it sits in —
# a disk at 91% must be able to shout over the app's own identity.
BAND_CALM, BAND_CALM_PEAK = load_band(10)
BAND_BUSY, BAND_BUSY_PEAK = load_band(70)
BAND_HOT, BAND_HOT_PEAK = load_band(92)

CSS = f"""
/* ── L2 · PANEL — a region OF the window, not a card ───────────────────
 * DEPTH rule 1 wants a SEQUENCE: window, then panel, then card. The panel
 * is the rung this app never had — before today the list sat straight on
 * the window, measured (3,5,7) ground against (9,11,13) cards, two levels
 * where five were asked for.
 *
 * ⚠ THIS IS NOT A HAND-PAINTED CARD and the distinction is the whole of
 * DEPTH rule 0. A card is the widget face and comes from `widget_face()`;
 * a PANEL is a region, which rule 1 names in its own right. Painting one
 * is sanctioned; re-implementing the face is what TRK-3275 forbids. Note
 * what is absent here: no seam border, no outer glow, no radius from the
 * card ladder — because it is not pretending to be one. */
.bk-panel {{
    background-color: {rgba_str(AZ_PANEL, 0.30)};
    background-image: linear-gradient(to bottom,
        {rgba_str(AZ_PANEL, 0.20)} 0%,
        {rgba_str(AZ_GROUND, 0.05)} 100%);
    border-top: 1px solid {LIT_TOP};
    border-radius: 14px;
    padding: 10px 12px;
}}

/* ── L3 · CARD, LIFTED INTO THE FAMILY ─────────────────────────────────
 * The shared material, with the azure wash composited ON it through
 * `glass_stack(over=…)` — the one sanctioned way to vary the face without
 * forking it. ⚠ A bare `.nyx-card` on an azure panel reads as a WELL: the
 * face's ground is neutral (7,19,24) and the panel beneath it is bluer, so
 * the card measures DARKER in blue than its container. That is the exact
 * defect this file's own 2026-09-06 note records for `.boxed-list`, one
 * level down, and the wash is what fixes it.
 *
 * Specificity 0,2,0 beats `.nyx-card` at 0,1,0, and `glass_stack` restates
 * the complete layer list, so nothing is dropped by varying it.
 *
 * ⚠ THE WASH IS THE FAMILY'S `chosen` RUNG, NOT ITS `card` RUNG, AND THAT IS
 * ARITHMETIC RATHER THAN TASTE. The first cut washed with `card` (#01203e),
 * which is DARKER than the neutral face beneath it — so the card measured
 * (2,19,33) against a panel at (12,22,33) and sank into a well, the precise
 * defect this file's `.boxed-list` note records one level down. A wash only
 * LIFTS if what it is made of is lighter than what it lands on. Measured
 * after the change in docs/proof/backup-depth-0907/. */
.nyx-card.bk-lift {{{glass_stack(over=[
    f"linear-gradient(to bottom, {rgba_str(AZ_CHOSEN, 0.32)},"
    f" {rgba_str(AZ_CHOSEN, 0.22)})"])}
    border-top-color: {LIT_TOP};
}}

/* ── L4 · CHOSEN ───────────────────────────────────────────────────────
 * ⚠ REQUIRED, not decorative. `.nyx-card.selected` in the shared sheet is
 * also 0,2,0, and this file's rules load AFTER it in the same provider —
 * so `.nyx-card.bk-lift` alone would silently WIN over the selected state
 * and a chosen snapshot would look identical to an unchosen one. On the
 * window whose primary action is "Restore Selected" that is not cosmetic.
 * 0,3,0 restores the order, in the family's own `chosen` rung.
 *
 * ⚠ AND IT MUST BEAT `bk-lift`, NOT MERELY DIFFER FROM IT. A state rule
 * REPLACES the whole `over` list rather than adding to it, so the first cut
 * put `chosen` at 0.30 against a card already washed at 0.55 and the selected
 * row came out DARKER than an unselected one — (2,18,32) against (3,20,36).
 * It still looked right in the screenshot because the border carried it,
 * which is exactly why the pixels get sampled and not just the picture.
 * Same rung, higher alpha: selection is a step UP the one ladder. */
.nyx-card.bk-lift.selected {{{glass_stack(over=[
    f"linear-gradient(to bottom, {rgba_str(AZ_CHOSEN, 0.55)},"
    f" {rgba_str(AZ_CHOSEN, 0.40)})"])}
    border-color: {rgba_str(AZURE_IDENT, 0.55)};
}}

/* ── L5 · THE ONE LIT THING ────────────────────────────────────────────
 * DEPTH rule 3: one bright thing per card. The wordmark is the app saying
 * its own name and is the only place AZURE_IDENT appears as type. */
.bk-wordmark {{
    color: {TXT};
    font-family: "Inter Display", "Inter", sans-serif;
    font-size: 20px;
    font-weight: 600;
}}

/* The text ladder, DEPTH rule 3. The value is the thing you came to read,
   its unit is quieter, the label names it and gets out of the way. */
.bk-stat-value {{ color: {TXT}; font-size: 22px; font-weight: 700; }}
.bk-stat-unit  {{ color: {GREY_LIGHT}; font-size: 12px; }}
.bk-stat-label {{ color: {GREY_TERTIARY}; font-size: 10px;
                  font-weight: 700; letter-spacing: 0.12em; }}

/* ── the capacity meter · DEPTH RULE 4, AND IT OUTRANKS THE IDENTITY ───
 * The groove is the shared one (`progressbar trough` in nyxus_glass, the
 * same object `shell/MeterRow.qml` draws). Only the FILL is overridden,
 * and only to the band the number itself selected. This is the one element
 * in the window allowed to be brighter than the azure around it: a volume
 * at 91% has to be able to shout over an app's name.
 *
 * ⚠ AND THIS FILE NO LONGER DECLARES THE FILL AT ALL. TRK-3933. It used to
 * carry three `progressbar.bk-meter.<band> progress` rules, each a FLAT
 * `background-color` with `background-image: none` — which is a poured bar,
 * a generation behind the vitals widget, and (being two classes deep) it
 * OUTRANKED the shared cell-meter sheet, so this one window would have gone
 * on pouring while every other meter in the build counted capsules. The
 * band classes `busy` / `hot` are the SHARED ones in `nyxus_glass`, so the
 * groove, the 4 px well, the capsule pitch and the per-cell catch-light are
 * all the widgets' own construction and none of them is decided here. Only
 * the READOUT's colour is this file's, because it is type and not a meter. */
progressbar.bk-meter trough {{ min-height: 12px; }}
.bk-meter-calm {{ color: {BAND_CALM}; }}
.bk-meter-busy {{ color: {BAND_BUSY}; }}
/* §7.3 — the meter value goes to the HOT CATCH-LIGHT when it is hot, not to
   the fill colour. That is what the vitals widget puts on `75°C`. */
.bk-meter-hot  {{ color: {BAND_HOT_PEAK}; font-weight: 700; }}

.snap-name      {{ color: {TXT}; font-family: "Inter", sans-serif; font-feature-settings: "tnum"; font-weight: 500; }}
/* ⚠ TRK-3780, DEPTH 2026-09-06 rule 0. `.snap-tag` used to be spelled
   out here -- a glacier ground, a CARD_SEAM edge, a 999px radius and 1px 8px of
   padding. Every one of those values is `.chip` in nyxus_glass, which is
   the SAME object at the same rungs, so this file was carrying a second
   pill recipe for no reason but that it was written first. The rows ask
   for `.chip` now; nothing about how a pill looks is decided in this
   file. Same lesson as TRK-3275/TRK-3371 and `_glass_edge`, one layer
   down: a duplicate does not have to be wrong to be a liability, it only
   has to be a duplicate.
   `.snap-row` went the same way -- its 10px 12px padding is what
   widget_face() already gives a card, and the rows carry .nyx-card. */
.snap-desc      {{ color: {GREY_TERTIARY}; font-size: 11px; }}
.snap-trigger   {{ color: {GREY_LIGHT}; font-size: 11px; }}
.snap-age       {{ color: {GREY_TERTIARY}; font-size: 11px;
                   font-family: "Inter", sans-serif; font-feature-settings: "tnum"; }}
/* ⚠ NO DRAWN GROUND. TRK-3931. This region carried a derived
 * `nyxus_bench` field to drive down a retired near-void metric. The
 * owner's ruling: the widgets' FLAT dark ground IS the theme, one
 * shared material, nobody paints a field. What stays is the clearing
 * of GTK's own opaque `@view_bg_color` sheets, so the SHARED material
 * is what shows — the colour belongs on the controls, not the ground. */
.bk-well, .bk-well viewport, .bk-well list, .bk-well > * {{
    background: transparent;
    background-image: none;
    background-color: transparent;
}}
/* ⚠ AN EMPTY LIST IS A DESIGNED SURFACE, NOT AN ABSENCE. This was italic
 * grey type floating on a black field — the exact thing the owner named.
 * It keeps the field behind it and gains the one thing type on a large
 * empty area needs: room, and a rule that says the region is deliberate. */
.backup-empty   {{ color: {GREY_LIGHT}; padding: 60px 24px;
                   font-size: 14px; }}
.bk-note        {{ color: {GREY_TERTIARY}; font-size: 11px; }}
.bk-fact-key    {{ color: {GREY_TERTIARY}; font-size: 11px;
                   font-weight: 700; letter-spacing: 0.08em; }}
.bk-fact-val    {{ color: {GREY_LIGHT}; font-size: 12px;
                   font-family: "Inter", sans-serif; font-feature-settings: "tnum"; }}
"""


def _stat_card(label: str, value: str, unit: str = "") -> tuple:
    """One deck tile: LABEL over a big value over a quiet unit.

    Returns (card, value_label, unit_label) so the caller can update the two
    live parts without rebuilding the tile.
    """
    card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    card.add_css_class("nyx-card")
    card.add_css_class("bk-lift")
    card.set_hexpand(True)
    lab = Gtk.Label(label=label, xalign=0)
    lab.add_css_class("bk-stat-label")
    card.append(lab)
    val = Gtk.Label(label=value, xalign=0)
    val.add_css_class("bk-stat-value")
    val.set_ellipsize(3)
    card.append(val)
    sub = Gtk.Label(label=unit, xalign=0)
    sub.add_css_class("bk-stat-unit")
    sub.set_ellipsize(3)
    card.append(sub)
    # ⚠ WIDTH IS A LAYOUT INPUT, NOT A CONSEQUENCE. An ellipsizing label still
    # reports its FULL text as its natural width, so the longest string these
    # tiles ever hold — "807.3 GB of 936.8 GB · /run/timeshift/backup" — would
    # set the window's opening width. That is the recorded `propagate_natural_
    # width` regression in nyxus_files (1027px -> 1947px) arriving by a
    # different route: a deck of three tiles that grows with the disk's name.
    # Capping the request makes ellipsize actually do its job.
    for lbl in (val, sub):
        lbl.set_max_width_chars(22)
        lbl.set_width_chars(10)
    return card, val, sub


class BackupWindow(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application) -> None:
        super().__init__(application=app)
        self.set_title("NYXUS Backup")
        self.set_default_size(880, 620)
        self.snapshots: list[Snapshot] = []
        self.list_error = ""
        self._filter = ""

        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        toolbar.add_top_bar(header)

        btn_new = Gtk.Button.new_from_icon_name("list-add-symbolic")
        btn_new.set_tooltip_text("Create a restore point now")
        btn_new.connect("clicked", lambda *_: self.create_snapshot())
        header.pack_start(btn_new)

        btn_refresh = Gtk.Button.new_from_icon_name("view-refresh-symbolic")
        btn_refresh.set_tooltip_text("Refresh snapshot list (F5)")
        btn_refresh.connect("clicked", lambda *_: self.refresh())
        header.pack_start(btn_refresh)

        wordmark = Gtk.Label(label="Backup")
        wordmark.add_css_class("bk-wordmark")
        header.set_title_widget(wordmark)

        btn_settings = Gtk.Button.new_from_icon_name(
            "preferences-system-symbolic")
        btn_settings.set_tooltip_text("Schedule (open in Settings)")
        btn_settings.connect("clicked", lambda *_: self.open_schedule())
        header.pack_end(btn_settings)

        # Time Machine — open the snapshot scrubber on the selected
        # snapshot. Discoverable from the main backup window AND it's
        # the same Adw.Window pattern as Restore so users build muscle
        # memory.
        btn_scrub = Gtk.Button.new_from_icon_name(
            "document-open-recent-symbolic")
        btn_scrub.set_tooltip_text(
            "Browse files inside selected snapshot (Time Machine)")
        btn_scrub.connect("clicked", lambda *_: self.open_snapshot_browser())
        header.pack_end(btn_scrub)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        outer.set_margin_start(16); outer.set_margin_end(16)
        outer.set_margin_top(8); outer.set_margin_bottom(12)
        toolbar.set_content(outer)

        # The build's one section header: a pip at the leading edge, then a
        # small uppercase letterspaced title (`nyxus_glass` .nyx-section,
        # from `shell/Widgets.qml` ChipHead). Was an 18 px plum heading --
        # the only plum in the window, on the one element the eye lands on.
        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        head.set_margin_top(4); head.set_margin_bottom(10)
        self.pip = Gtk.Box()
        self.pip.add_css_class("nyx-section-pip")
        self.pip.set_valign(Gtk.Align.CENTER)
        head.append(self.pip)
        title = Gtk.Label(label="System Snapshots", xalign=0)
        title.add_css_class("nyx-section")
        head.append(title)
        spacer = Gtk.Box(); spacer.set_hexpand(True); head.append(spacer)
        # The engine, named. Nobody should have to guess which of two very
        # different tools is about to roll their machine back.
        self.engine_chip = Gtk.Label(label="—")
        self.engine_chip.add_css_class("chip")
        self.engine_chip.set_valign(Gtk.Align.CENTER)
        head.append(self.engine_chip)
        outer.append(head)

        # ── THE DECK · L2 panel holding three L3 cards ───────────────────
        deck = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        deck.add_css_class("bk-panel")
        deck.set_margin_bottom(10)
        outer.append(deck)

        c1, self.last_val, self.last_sub = _stat_card(
            "LAST RESTORE POINT", "—", "")
        deck.append(c1)
        c2, self.count_val, self.count_sub = _stat_card("RESTORE POINTS",
                                                        "—", "")
        # The tag breakdown is a row of shared chips, not a sentence: they
        # are categories, and a chip is what this build draws a category as.
        self.tag_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                               spacing=4)
        self.tag_box.set_margin_top(2)
        c2.append(self.tag_box)
        deck.append(c2)

        c3, self.space_val, self.space_sub = _stat_card("SPACE", "—", "")
        self.space_card = c3
        self.meter = None
        self._meter_band = None
        self._set_meter(0.0, "calm")
        deck.append(c3)

        # Search. A list of 200 restore points with no filter is a list you
        # scroll past, not one you use.
        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text(
            "Filter by date, description or trigger…")
        self.search.connect("search-changed", self._on_search)
        self.search.set_margin_bottom(8)
        outer.append(self.search)

        scroll = Gtk.ScrolledWindow()
        scroll.set_vexpand(True)
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.add_css_class("bk-well")

        outer.append(scroll)

        self.list_box = Gtk.ListBox()
        self.list_box.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.list_box.connect("row-selected", self._mark_selection)
        # ⚠ NOT .boxed-list -- that class is in nyxus_glass's card list, so
        # the CONTAINER was wearing the widget face and the snapshots inside
        # it were transparent. Measured 2026-09-06 on the live session: the
        # list at rgb(3,5,7) against a window ground of rgb(10,12,15), i.e.
        # the card was DARKER than what it sat on and read as a well. DEPTH
        # rule 1 wants the sequence window -> card, and the one step of
        # depth available has to be spent on the thing you are looking at.
        scroll.set_child(self.list_box)

        # bottom action bar
        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.set_halign(Gtk.Align.END)
        bar.set_margin_top(10)
        outer.append(bar)
        self.status_lbl = Gtk.Label(label="", xalign=0)
        self.status_lbl.add_css_class("bk-note")
        self.status_lbl.set_hexpand(True)
        self.status_lbl.set_halign(Gtk.Align.START)
        self.status_lbl.set_ellipsize(3)
        bar.append(self.status_lbl)
        self.btn_restore = Gtk.Button(label="Restore Selected")
        self.btn_restore.connect("clicked",
                                  lambda *_: self.restore_selected())
        self.btn_restore.add_css_class("destructive-action")
        bar.append(self.btn_restore)
        self.btn_delete = Gtk.Button(label="Delete")
        self.btn_delete.connect("clicked",
                                 lambda *_: self.delete_selected())
        bar.append(self.btn_delete)

        self.toast = Adw.ToastOverlay()
        self.toast.set_child(toolbar)
        self.set_content(self.toast)

        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)

        GLib.idle_add(self.refresh)

    def _on_key(self, c, kv, kc, st):
        if kv == Gdk.KEY_F5:
            self.refresh(); return True
        return False

    def _on_search(self, entry) -> None:
        self._filter = entry.get_text().strip().lower()
        self._render_rows()

    def _set_meter(self, fraction: float, band: str) -> None:
        """Show the capacity meter in `band`, rebuilding it if the band moved.

        ⚠ THE BAND CLASS CANNOT BE ADDED TO A REALIZED PROGRESSBAR. GTK does
        not re-resolve the style of the `progress` CHILD NODE when a class
        changes on the `progressbar` node above it, so
        `progressbar.bk-meter.hot progress` never took effect and the fill
        kept the shared glacier — DEPTH rule 4 silently absent on the one
        element in this window whose whole job is to change colour with its
        value.

        It is worth recording how this was found, because every static check
        passed and the app LOOKED right: the CSS parsed with zero errors, the
        classes were present on the widget at screenshot time, and a swatch
        probe of the exact selector rendered orange. A four-way structural
        probe (docs/proof/backup-depth-0907/probe-structure.png) separated
        them — identical widget, identical sheet, four nestings; the only one
        that failed was the one whose class was added AFTER realize, which is
        precisely what a refresh does. Rebuilding the leaf is cheap and makes
        the resolution deterministic instead of order-dependent.
        """
        if self.meter is not None and band == self._meter_band:
            self.meter.set_fraction(fraction)
            return
        if self.meter is not None:
            self.space_card.remove(self.meter)
        pb = Gtk.ProgressBar()
        pb.add_css_class("bk-meter")
        if band:
            pb.add_css_class(band)
        pb.set_margin_top(6)
        pb.set_valign(Gtk.Align.CENTER)
        pb.set_fraction(fraction)
        self.space_card.append(pb)
        self.meter = pb
        self._meter_band = band

    # ── the deck ────────────────────────────────────────────────────────
    def _update_deck(self) -> None:
        engine = backend_name()
        self.engine_chip.set_label(engine or "no engine")
        self.pip.remove_css_class("ok")
        self.pip.remove_css_class("warn")
        self.pip.remove_css_class("alert")

        # LAST RESTORE POINT — the newest by parsed date where dates parse,
        # else the last row the backend printed (both engines print oldest
        # first). Never a guessed timestamp.
        dated = [s for s in self.snapshots if s.when is not None]
        newest = (max(dated, key=lambda s: s.when) if dated
                  else (self.snapshots[-1] if self.snapshots else None))
        if newest is None:
            self.last_val.set_label("none")
            self.last_sub.set_label(
                self.list_error or "no restore points yet")
            self.pip.add_css_class("alert" if not engine else "warn")
        else:
            self.last_val.set_label(fmt_age(newest.when))
            self.last_sub.set_label(newest.trigger or newest.name)
            self.pip.add_css_class("ok")

        # RESTORE POINTS — the tally, and what kind they are.
        self.count_val.set_label(str(len(self.snapshots)))
        self.count_sub.set_label("on this system")
        child = self.tag_box.get_first_child()
        while child is not None:
            nxt = child.get_next_sibling()
            self.tag_box.remove(child)
            child = nxt
        tally: dict[str, int] = {}
        for s in self.snapshots:
            tally[s.tag] = tally.get(s.tag, 0) + 1
        for tag, n in sorted(tally.items()):
            chip = Gtk.Label(label=f"{tag} {n}" if n > 1 else tag)
            chip.add_css_class("chip")
            self.tag_box.append(chip)

        # SPACE — a real capacity meter, carrying the path it measured.
        vol, why = snapshot_volume()
        usage = volume_usage(vol)
        if usage is None:
            for cls in ("bk-meter-calm", "bk-meter-busy", "bk-meter-hot"):
                self.space_val.remove_css_class(cls)
            self.space_val.set_label("unknown")
            self.space_sub.set_label(f"could not read {vol}")
            self._set_meter(0.0, "calm")
            self.space_card.set_tooltip_text(
                f"statvfs on {vol} failed — the volume may not be mounted.")
        else:
            used, total, pct = usage
            self.space_val.set_label(f"{pct:.0f}%")
            self.space_sub.set_label(
                f"{fmt_bytes(used)} of {fmt_bytes(total)} · {vol}")
            # ⚠ THE 60/85 WERE TYPED HERE AS WELL AS IN THE SHIM ABOVE, so
            # this window held two copies of one ladder. They come off
            # `nyxus_palette` now, which is the same source `CellMeter.qml`
            # was transcribed from, so the bar's colour, the readout's
            # colour and the band's NAME cannot drift apart.
            band = ("hot" if pct >= LOAD_HOT_AT
                    else "busy" if pct >= LOAD_BUSY_AT else "calm")
            self._set_meter(min(1.0, max(0.0, pct / 100.0)), band)
            # ⚠ `.bk-meter-calm/busy/hot` HAVE BEEN IN THIS SHEET AND ON
            # NOTHING. Three declarations, no `add_css_class` anywhere in
            # the file, so the READOUT stayed one grey at 4% and at 94%
            # while the bar beside it changed colour — the number and its
            # own meter disagreeing, which is exactly the vitals widget's
            # `75°C` rule inverted. It wears its band now.
            for cls in ("bk-meter-calm", "bk-meter-busy", "bk-meter-hot"):
                self.space_val.remove_css_class(cls)
            self.space_val.add_css_class("bk-meter-" + band)
            self.space_card.set_tooltip_text(
                f"Measured with statvfs on {vol} — chosen as the {why}. "
                f"{fmt_bytes(total - used)} available.")

    # ── the list ────────────────────────────────────────────────────────
    def _visible(self) -> list[Snapshot]:
        if not self._filter:
            return list(reversed(self.snapshots))
        f = self._filter
        return [s for s in reversed(self.snapshots)
                if f in s.name.lower() or f in s.desc.lower()
                or f in s.trigger.lower() or f in s.tag.lower()]

    def _render_rows(self) -> None:
        child = self.list_box.get_first_child()
        while child is not None:
            n = child.get_next_sibling(); self.list_box.remove(child); child = n

        rows = self._visible()
        if not rows:
            row = Gtk.ListBoxRow()
            if self.snapshots and self._filter:
                msg = f"Nothing matches “{self._filter}”."
            elif self.list_error:
                msg = self._empty_message()
            else:
                msg = ("No restore points yet.\n"
                       "Click + above to create one.")
            empty = Gtk.Label(label=msg, xalign=0)
            empty.add_css_class("backup-empty")
            empty.set_wrap(True)
            row.set_child(empty); row.set_selectable(False)
            self.list_box.append(row)
            self.btn_restore.set_sensitive(False)
            self.btn_delete.set_sensitive(False)
            self.status_lbl.set_text("")
            return

        for s in rows:
            row = Gtk.ListBoxRow()
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            # DEPTH rule 0/1: a snapshot is a card, and it asks for the
            # shared face by name rather than declaring a fill of its own.
            # `bk-lift` composites the family wash ON that face so the card
            # stands above the azure panel instead of sinking into it.
            box.add_css_class("nyx-card")
            box.add_css_class("bk-lift")
            box.set_margin_top(5); box.set_margin_bottom(5)
            tag_lbl = Gtk.Label(label=s.tag); tag_lbl.add_css_class("chip")
            tag_lbl.set_valign(Gtk.Align.CENTER)
            box.append(tag_lbl)
            inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            n = Gtk.Label(label=s.name, xalign=0); n.add_css_class("snap-name")
            inner.append(n)
            sub = s.desc or s.trigger
            if sub:
                d = Gtk.Label(label=sub, xalign=0)
                d.add_css_class("snap-desc"); inner.append(d)
            inner.set_hexpand(True); box.append(inner)
            age = Gtk.Label(label=fmt_age(s.when))
            age.add_css_class("snap-age")
            age.set_valign(Gtk.Align.CENTER)
            box.append(age)
            row.set_child(box); row.snap = s  # type: ignore[attr-defined]
            self.list_box.append(row)

        self.btn_restore.set_sensitive(True)
        self.btn_delete.set_sensitive(True)
        # Preselect the newest. `nyxus_drop.py` does exactly this with its
        # device list and it is the same argument here: the window opens with
        # "Restore Selected" and "Delete" already enabled, so leaving nothing
        # selected arms two buttons at nothing and makes the first click a
        # wasted one. The newest restore point is also the one a person
        # reaching for this window almost always wants.
        first = self.list_box.get_row_at_index(0)
        if first is not None:
            self.list_box.select_row(first)
        shown, total = len(rows), len(self.snapshots)
        self.status_lbl.set_text(
            f"{shown} of {total} shown" if shown != total
            else f"{total} restore point{'s' if total != 1 else ''}")

    def _empty_message(self) -> str:
        """The apology, but ACCURATE and ACTIONABLE.

        ⚠ The old text said "This image ships snapper, not Timeshift, so this
        window has nothing to drive" and sent the reader to Settings — which
        sends them back here. Both halves were wrong: snapper IS what the
        image ships and this window drives it now, and the round trip was a
        closed loop. What is left says what is actually missing on THIS
        machine and what would fix it.
        """
        fs = root_fstype()
        if not backend_name():
            if fs and fs != "btrfs":
                return ("No snapshot engine, and no filesystem for one.\n\n"
                        f"The root filesystem is {fs}. Restore points come "
                        "with the btrfs layout NYXUS installs by default — "
                        "on this system they are not available.")
            return ("No snapshot engine installed.\n\n"
                    "NYXUS packages snapper for Btrfs restore points.\n"
                    "Install it with:  sudo pacman -S snapper snap-pac")
        if not HAS_HELPER:
            return (f"The privileged helper is missing.\n\n{HELPER} is not "
                    "installed, so this window cannot run snapshot commands.\n"
                    "Reinstall the nyxus-scripts package to restore it.")
        return (f"Could not read the snapshot list.\n\n{self.list_error}\n\n"
                "This usually means the authorisation prompt was dismissed. "
                "Press F5 to try again.")

    def refresh(self) -> bool:
        self.snapshots, self.list_error = list_snapshots()
        if self.list_error:
            log.info("list failed: %s", self.list_error)
        self._update_deck()
        self._render_rows()
        return False

    def _mark_selection(self, _lb, row) -> None:
        """Move the shared `.selected` state onto whichever card is chosen.

        ⚠ nyxus_chrome's ruled solid selected-row ground (#274b7a) still
        applies to the ListBoxRow, but the card is a child of that row and
        paints over it, so the fill is no longer visible. `.nyx-card.selected`
        is the same decision one node down and comes from the same sheet:
        glass_stack(over=[glacier wash]) with the seam at the peak rung.
        Without this, choosing a snapshot before pressing Restore would give
        no feedback at all -- which on THIS window is not a cosmetic point.
        """
        child = self.list_box.get_first_child()
        while child is not None:
            box = child.get_child()
            if box is not None:
                box.remove_css_class("selected")
            child = child.get_next_sibling()
        if row is not None:
            box = row.get_child()
            if box is not None:
                box.add_css_class("selected")

    def _selected_snapshot(self) -> Snapshot | None:
        row = self.list_box.get_selected_row()
        if row is None: return None
        return getattr(row, "snap", None)

    def create_snapshot(self) -> None:
        if not backend_name():
            self.toast.add_toast(Adw.Toast.new(
                "No snapshot engine installed"))
            return
        if not HAS_HELPER:
            self.toast.add_toast(Adw.Toast.new(f"{HELPER} is missing"))
            return
        # ⚠ The helper validates the comment against
        # ^[A-Za-z0-9._ -]{1,80}$ and REJECTS anything else. The old code
        # sent "NYXUS · <iso timestamp>" — the middot and the colons are all
        # outside that class, so every create this app ever issued would
        # have been refused as "invalid comment".
        stamp = datetime.now().strftime("%Y%m%dT%H%M%S")
        comment = f"manual-{stamp}"
        log.info("create snapshot: %s", comment)
        self._run_async(helper_argv("create", comment), "Creating…",
                        "Restore point created.", "Create failed.")

    def restore_selected(self) -> None:
        snap = self._selected_snapshot()
        if snap is None:
            self.toast.add_toast(Adw.Toast.new("Select a snapshot first"))
            return
        dialog = Adw.MessageDialog.new(
            self, "Roll back to this restore point?",
            "Everything changed since this point will be undone.")
        # ⚠ THE FACTS, IN THE DESTRUCTIVE DIALOG. A warning with no numbers
        # is a warning nobody can act on: how old is this, and is there room?
        # Both are read here, and the one that needs root says so instead of
        # inventing a size.
        facts = Gtk.Grid(column_spacing=14, row_spacing=6)
        facts.set_margin_top(6)
        vol, why = snapshot_volume()
        usage = volume_usage(vol)
        rows = [
            ("TAKEN", snap.name),
            ("AGE", fmt_age(snap.when)),
            ("TRIGGER", snap.trigger or "—"),
            ("ENGINE", snap.engine or backend_name() or "—"),
            ("FREE ON " + str(vol),
             fmt_bytes(usage[1] - usage[0]) if usage else "unknown"),
            ("SIZE", "—"),
        ]
        for i, (k, v) in enumerate(rows):
            kl = Gtk.Label(label=k, xalign=0); kl.add_css_class("bk-fact-key")
            vl = Gtk.Label(label=v, xalign=0); vl.add_css_class("bk-fact-val")
            vl.set_ellipsize(3)
            facts.attach(kl, 0, i, 1, 1)
            facts.attach(vl, 1, i, 1, 1)
        # The one honest "—" on the grid gets its reason on hover rather than
        # a made-up number in the cell.
        facts.set_tooltip_text(
            "SIZE is blank because a snapshot's exclusive size needs root "
            "(btrfs qgroups / `timeshift --list-devices`), and this window "
            "will not ask for a password just to draw a dialog.")
        dialog.set_extra_child(facts)
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("restore", "Roll back")
        dialog.set_response_appearance(
            "restore", Adw.ResponseAppearance.DESTRUCTIVE)
        dialog.set_default_response("cancel")
        dialog.connect("response", self._on_restore_resp, snap)
        dialog.present()

    def _on_restore_resp(self, dialog, response, snap):
        if response != "restore": return
        self._run_async(helper_argv("restore", snap.sid or snap.name),
                        "Rolling back…",
                        "Rollback queued — reboot to complete it.",
                        "Rollback failed.")

    def delete_selected(self) -> None:
        snap = self._selected_snapshot()
        if snap is None:
            self.toast.add_toast(Adw.Toast.new("Select a snapshot first"))
            return
        self._run_async(helper_argv("delete", snap.sid or snap.name),
                        "Deleting…",
                        "Restore point deleted.", "Delete failed.")

    def _run_async(self, cmd: list[str], busy: str,
                   ok: str, err: str) -> None:
        self.toast.add_toast(Adw.Toast.new(busy))
        log.info("run: %s", " ".join(cmd))
        def done(proc, res):
            detail = ""
            try:
                _, _stdout, _stderr = proc.communicate_utf8_finish(res)
                rc = proc.get_exit_status()
                lines = (_stderr or "").strip().splitlines()
                detail = lines[-1] if lines else ""
            except Exception as e:
                log.error("async wait failed: %s", e); rc = 1
            if rc == 0:
                self.toast.add_toast(Adw.Toast.new(ok))
            else:
                # The helper's own refusal is more useful than our label.
                self.toast.add_toast(Adw.Toast.new(
                    f"{err} {detail}".strip()[:120]))
                log.error("%s rc=%s %s", err, rc, detail)
            self.refresh()
        try:
            proc = Gio.Subprocess.new(
                cmd, Gio.SubprocessFlags.STDOUT_PIPE
                | Gio.SubprocessFlags.STDERR_PIPE)
            proc.communicate_utf8_async(None, None, done)
        except Exception as e:
            log.error("spawn failed: %s", e)
            self.toast.add_toast(Adw.Toast.new(err))

    def open_schedule(self) -> None:
        try:
            subprocess.Popen(
                ["nyxus-settings", "--page", "backup"],
                start_new_session=True)
        except Exception:
            self.toast.add_toast(Adw.Toast.new(
                "Open Settings → System → Backup to schedule."))

    # ─────────────────────────────────────────────────────────────────
    # Time Machine snapshot scrubber.
    #
    # macOS Time Machine lets the user "fly" through past snapshots and
    # browse files at that point in time. We surface the same idea with
    # a list of snapshots + their actual mounted paths. Timeshift mounts
    # under /run/timeshift/backup/snapshots/<id>/localhost/; snapper puts
    # its read-only subvolumes at /.snapshots/<id>/snapshot. When the user
    # picks one, we open that path in the file manager — same navigation,
    # same file metadata, copy-out works exactly like Finder Time Machine.
    # ─────────────────────────────────────────────────────────────────
    SNAP_ROOT = Path("/run/timeshift/backup/snapshots")
    SNAPPER_ROOT = Path("/.snapshots")

    def _mount_for(self, s: Snapshot) -> Path:
        """Where this snapshot's read-only copy is, per its own engine.

        ⚠ The old code used the timeshift path for every snapshot. On the
        shipped image every row is a snapper subvolume, so every row would
        have reported "not mounted" and the scrubber would have been a list
        of dashes.
        """
        if s.engine == "snapper":
            return self.SNAPPER_ROOT / (s.sid or s.name) / "snapshot"
        return self.SNAP_ROOT / s.name / "localhost"

    def open_snapshot_browser(self) -> None:
        snap = self._selected_snapshot()
        if snap is None:
            self.toast.add_toast(Adw.Toast.new(
                "Select a snapshot first to browse its files"))
            return
        self._present_scrubber(snap)

    def _present_scrubber(self, focus_snap) -> None:
        win = Adw.Window(transient_for=self, modal=True)
        win.set_title("Time Machine — Snapshot Scrubber")
        win.set_default_size(720, 480)
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        win.set_content(outer)

        header = Adw.HeaderBar()
        outer.append(header)

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        body.set_margin_start(16); body.set_margin_end(16)
        body.set_margin_top(12); body.set_margin_bottom(12)
        outer.append(body)

        intro = Gtk.Label(
            label="Pick a moment in time. Each snapshot mounts a "
                  "complete read-only copy of the system at that "
                  "instant — copy any file out to restore it without "
                  "touching the live disk.",
            xalign=0)
        intro.set_wrap(True)
        intro.add_css_class("dim-label")
        body.append(intro)

        listbox = Gtk.ListBox()
        listbox.set_selection_mode(Gtk.SelectionMode.SINGLE)
        listbox.add_css_class("boxed-list")
        scroll = Gtk.ScrolledWindow()
        scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroll.set_vexpand(True)
        scroll.set_child(listbox)
        body.append(scroll)

        if not self.snapshots:
            empty = Gtk.Label(
                label="No snapshots — create one from the main window first.",
                xalign=0.5)
            empty.add_css_class("backup-empty")
            listbox.append(empty)
        else:
            for s in reversed(self.snapshots):
                mount = self._mount_for(s)
                mounted = mount.exists()
                row = Adw.ActionRow(
                    title=f"{s.name}  ·  {fmt_age(s.when)}",
                    subtitle=(str(mount) if mounted
                              else f"not mounted ({s.engine or 'engine'} "
                                   "mounts on demand)"))
                if mounted:
                    btn = Gtk.Button(label="Browse")
                    # ⚠ `.suggested-action` WAS HERE AND DID NOTHING.
                    # TRK-3938. It is libadwaita's class; `nyxus_chrome`
                    # styles it at PRIORITY_USER (800) while `nyxus_glass`'s
                    # generic `button` rule sits at USER+1, and GTK resolves
                    # PROVIDER PRIORITY BEFORE SPECIFICITY -- so from the
                    # moment this app started wearing the material the class
                    # was overruled and this button rendered exactly like a
                    # plain one. Drop records the same trap and answers it by
                    # adding `.primary` alongside.
                    #
                    # ⚠ AND `.primary` IS DELIBERATELY *NOT* ADDED HERE.
                    # Drop's `Send` is one emphatic action at the foot of a
                    # window; this is a suffix button on a LIST ROW, repeated
                    # once per mounted snapshot. Promoting it would put the
                    # brightest rung in the app on every row of a list --
                    # the saturation the owner rejected today, arriving as a
                    # bug fix. The dead class goes and the button stays quiet.
                    btn.connect(
                        "clicked",
                        lambda _b, m=str(mount): self._open_in_files(m))
                    row.add_suffix(btn)
                else:
                    note = Gtk.Label(label="—")
                    note.add_css_class("dim-label")
                    row.add_suffix(note)
                listbox.append(row)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        actions.set_halign(Gtk.Align.END)
        body.append(actions)
        close_btn = Gtk.Button(label="Close")
        close_btn.connect("clicked", lambda *_: win.close())
        actions.append(close_btn)

        win.present()

    def _open_in_files(self, path: str) -> None:
        for fm in ("nyxus-files", "nautilus", "thunar", "xdg-open"):
            if shutil.which(fm):
                try:
                    subprocess.Popen([fm, path], start_new_session=True)
                    return
                except Exception as e:
                    log.warning("scrubber open via %s failed: %s", fm, e)
                    continue
        self.toast.add_toast(Adw.Toast.new(
            f"No file manager available to open {path}"))


class BackupApp(Adw.Application):
    def __init__(self):
        super().__init__(application_id="com.nyxus.backup")
    def do_activate(self):  # type: ignore[override]
        try:
            Adw.StyleManager.get_default().set_color_scheme(
                Adw.ColorScheme.FORCE_DARK)
        except Exception: pass
        win = BackupWindow(self)
        # The material first, this app's own handful of rules appended to it,
        # both at nyxus_glass's PRIORITY_USER + 1. Installing them separately
        # at PRIORITY_APPLICATION is how this app's sheet used to win over a
        # material it had never loaded.
        try:
            from nyxus_glass import apply_glass
            apply_glass(win, CSS)
        except Exception as e:
            log.warning("backup: shared glass unavailable (%s)", e)
            prov = Gtk.CssProvider()
            try: prov.load_from_data(CSS.encode("utf-8"))
            except Exception:
                try: prov.load_from_string(CSS)
                except Exception: pass
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        win.present()


def main() -> int:
    return BackupApp().run([])


if __name__ == "__main__":
    sys.exit(main())
