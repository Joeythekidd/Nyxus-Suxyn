#!/usr/bin/env python3
"""
NYXUS Drop — branded share dialog over kdeconnect-cli.

Lists paired KDE Connect devices (phones, tablets, other Linux/Mac/Win
boxes running KDE Connect) and lets the user push files or text. Plain
wrapper — no daemon of our own. The KDE Connect daemon (`kdeconnectd`)
must be running in the user session; we start it on demand.

Wired:
    Super+Shift+D            → opens Drop with a file picker
    nyxus-drop --send <path> → headless send to first paired device
    nyxus-drop --text "..."  → send text/clipboard to first paired device

── 2026-09-07 · WHAT A PERSON EXPECTS FROM A SEND WINDOW ────────────────────
Owner: "they all need to feel like more of a app them self and well featured
not plan and basic". Measured against that, the shipped app did ONE thing:
pick one file, pick a device, press Send, get a toast. Four things were
missing that a person would notice absent, and all four are built here:

  · a QUEUE. One file per trip is not how anyone shares holiday photos.
  · PROGRESS, and a CANCEL that actually kills the child. `send_file` was a
    blocking `subprocess.run` on the UI thread, so a 2 GB video froze the
    window with no way out but the window manager.
  · a HISTORY of what was sent. The app already knew every fact worth
    keeping and threw all of them away into a toast.
  · a way back to what was RECEIVED. KDE Connect drops incoming files in
    the XDG download dir and nothing in this window ever said so.

⚠ EVERY ONE OF THOSE IS DATA THIS MACHINE ALREADY HAS. Nothing here invents
a service, a daemon or a protocol — the history is written by this app's own
sends, so it is real on the first run rather than a demo pane.
"""
from __future__ import annotations

import argparse
import json
import logging
import logging.handlers
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
from dataclasses import dataclass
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
from gi.repository import Adw, Gdk, GLib, Gtk  # noqa: E402

HOME = Path(os.path.expanduser("~"))
CACHE = HOME / ".cache" / "nyxus"; CACHE.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE / "drop.log"

log = logging.getLogger("nyxus_drop")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=256_000,
                                          backupCount=2)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)


def have(cmd: str) -> str | None:
    return shutil.which(cmd)


HAS_KDECONNECT = bool(have("kdeconnect-cli"))


@dataclass
class Device:
    id: str
    name: str
    type: str          # phone | tablet | desktop | laptop | tv | unknown
    reachable: bool
    paired: bool


def ensure_daemon() -> None:
    if not HAS_KDECONNECT:
        return
    # KDE Connect daemon is started on-demand by D-Bus activation when
    # `kdeconnect-cli --list-devices` is called, but on minimal sessions
    # we hint systemd to start its user unit if available.
    if have("systemctl"):
        subprocess.Popen(["systemctl", "--user", "start",
                          "kdeconnectd.service"],
                         stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL)


# kdeconnect-cli ends every listing with its own summary line, e.g.
# "0 devices found" / "1 device found". It is NOT a device. Parsing it as one
# produced a phantom row literally named "devices found", id "0", and -- because
# the same line comes back from --list-available and split() scattered it into
# {"0","devices","found"} -- that phantom was also marked reachable, so the app
# claimed "1 paired . 1 reachable" with nothing paired and --send targeted it.
_KDE_SUMMARY_RE = re.compile(r"^\d+\s+devices?\s+found\.?$", re.IGNORECASE)


def _kdeconnect_rows(out: str) -> list[str]:
    """The listing lines only, with the trailing summary line dropped."""
    return [ln.strip() for ln in out.splitlines()
            if ln.strip() and not _KDE_SUMMARY_RE.match(ln.strip())]


def list_devices() -> list[Device]:
    if not HAS_KDECONNECT:
        return []
    ensure_daemon()
    rc, out = subprocess.getstatusoutput(
        "kdeconnect-cli --list-devices --id-name-only")
    if rc != 0:
        return []
    rc2, paired = subprocess.getstatusoutput(
        "kdeconnect-cli --list-available --id-only")
    paired_ids = (set(_kdeconnect_rows(paired)) if rc2 == 0 else set())
    devs: list[Device] = []
    for line in _kdeconnect_rows(out):
        if " " not in line:
            continue
        did, name = line.split(" ", 1)
        name = name.strip()
        if not did or not name:
            continue
        devs.append(Device(id=did, name=name,
                           type="unknown",
                           reachable=did in paired_ids,
                           paired=True))
    return devs


def send_file(device_id: str, path: Path) -> tuple[int, str]:
    """Blocking single send. Kept for the headless `--send` path.

    The GUI does NOT use this — it needs the child's handle so Cancel can
    terminate it, which `subprocess.run` never gives you back. See
    `Transfer.share_file`.
    """
    if not HAS_KDECONNECT:
        return 127, "kdeconnect-cli not installed"
    cmd = ["kdeconnect-cli", "-d", device_id, "--share", str(path)]
    log.info("send: %s", " ".join(cmd))
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    return r.returncode, (r.stderr or r.stdout or "").strip()


def send_text(device_id: str, text: str) -> tuple[int, str]:
    if not HAS_KDECONNECT:
        return 127, "kdeconnect-cli not installed"
    cmd = ["kdeconnect-cli", "-d", device_id, "--share-text", text]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    return r.returncode, (r.stderr or r.stdout or "").strip()


# ---------------------------------------------------------------------------
# HISTORY — the app's own record of what it sent
# ---------------------------------------------------------------------------
# Every fact in a record is one this app already had in hand at the moment of
# the send and used to throw away into a toast that lives four seconds. The
# file is a plain JSON list, newest first, capped — a log that grows without
# bound in a cache dir is a different kind of defect.
#
# ⚠ A CORRUPT OR ABSENT FILE MUST NOT BE ABLE TO STOP THE APP OPENING. Every
# read goes through `load_history()` and every failure mode there returns an
# empty list. That is not defensive padding: a half-written JSON file after a
# power cut is the ordinary case for a cache, and "my share window won't
# start" would be a worse bug than the one it was protecting.
HISTORY_FILE = CACHE / "drop-history.json"
HISTORY_CAP = 60


def load_history() -> list[dict]:
    try:
        raw = json.loads(HISTORY_FILE.read_text(encoding="utf-8"))
    except Exception:
        return []
    if not isinstance(raw, list):
        return []
    return [r for r in raw if isinstance(r, dict)][:HISTORY_CAP]


def save_history(rows: list[dict]) -> None:
    try:
        HISTORY_FILE.write_text(
            json.dumps(rows[:HISTORY_CAP], indent=1), encoding="utf-8")
    except OSError as e:                              # pragma: no cover
        log.warning("history write failed: %s", e)


def record_send(device: str, item: str, size: int,
                ok: bool, error: str = "", kind: str = "file") -> list[dict]:
    """Append one outcome and return the whole list, newest first."""
    rows = load_history()
    rows.insert(0, {
        "when": datetime.now().astimezone().isoformat(timespec="seconds"),
        "device": device,
        "item": item,
        "kind": kind,
        "bytes": int(size or 0),
        "ok": bool(ok),
        "error": (error or "")[:400],
    })
    save_history(rows)
    return rows


def human_bytes(n: float) -> str:
    n = float(n or 0)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return ("%d %s" % (int(n), unit) if unit == "B"
                    else "%.1f %s" % (n, unit))
        n /= 1024.0
    return "%.1f TB" % n


def relative_age(iso: str) -> str:
    """'4 min ago' / 'yesterday'. An unparseable stamp says so rather than
    guessing — a wrong time on a receipt is worse than a missing one."""
    try:
        then = datetime.fromisoformat(iso)
    except Exception:
        return "unknown time"
    now = datetime.now(then.tzinfo) if then.tzinfo else datetime.now()
    secs = (now - then).total_seconds()
    if secs < 0:
        return "just now"
    if secs < 45:
        return "just now"
    if secs < 3600:
        m = int(secs // 60)
        return "%d min ago" % max(1, m)
    if secs < 86400:
        h = int(secs // 3600)
        return "%d hour%s ago" % (h, "" if h == 1 else "s")
    days = int(secs // 86400)
    if days == 1:
        return "yesterday"
    if days < 30:
        return "%d days ago" % days
    months = days // 30
    if months < 12:
        return "%d month%s ago" % (months, "" if months == 1 else "s")
    return then.strftime("%Y-%m-%d")


def last_sent_to(rows: list[dict], device: str) -> str:
    for r in rows:
        if r.get("device") == device and r.get("ok"):
            return relative_age(str(r.get("when", "")))
    return ""


def received_dir() -> Path | None:
    """Where KDE Connect puts what a phone sends US, or None.

    ⚠ THIS RETURNS None RATHER THAN A GUESS, and the button that uses it is
    only built when it does not. KDE Connect's share plugin writes to the
    XDG download directory; a per-device override exists in its own settings
    and is NOT read here, so this is the default and nothing more. A button
    that opens a folder the files are not in would be worse than no button.
    """
    try:
        d = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD)
    except Exception:
        return None
    if not d:
        return None
    p = Path(d)
    return p if p.is_dir() else None


def open_in_files(path: Path) -> bool:
    for fm in ("nyxus-files", "nautilus", "thunar", "xdg-open"):
        if shutil.which(fm):
            try:
                subprocess.Popen([fm, str(path)], start_new_session=True)
                return True
            except Exception as e:                    # pragma: no cover
                log.warning("open %s via %s failed: %s", path, fm, e)
    return False


# ---------------------------------------------------------------------------
# TRANSFER — one queue, one worker thread, one killable child
# ---------------------------------------------------------------------------
class Transfer:
    """The state of one run through the queue.

    ⚠ WHY A Popen HANDLE AND NOT `subprocess.run`. Cancel has to be able to
    do two separate things: stop the queue advancing, and stop the file that
    is already in flight. `run()` gives back only a finished result, so the
    second half is unimplementable with it — and a Cancel button that only
    stops the NEXT file is the dead toggle this build bans. The handle is
    held on the instance, terminated by `cancel()`, and cleared in a
    `finally` so a stale handle can never be signalled after it exits.

    ⚠ AND EVERY GTK TOUCH FROM THE WORKER GOES THROUGH GLib.idle_add. The
    worker thread never calls a widget method directly.
    """

    def __init__(self) -> None:
        self.cancelled = False
        self.proc: subprocess.Popen | None = None
        self._lock = threading.Lock()

    @staticmethod
    def _signal_group(proc: subprocess.Popen, sig: int) -> None:
        """Signal the child's whole process GROUP, not just the child.

        ⚠ `proc.terminate()` ALONE DOES NOT CANCEL, and a test caught it doing
        nothing. `kdeconnect-cli` is a process that can have children, and a
        grandchild inherits our stdout/stderr pipes — so killing only the
        direct child leaves `communicate()` blocked on pipes that are still
        open, and Cancel becomes exactly the dead toggle this build bans.
        Measured before the fix: cancel returned after the full 10 s the
        child was going to take anyway. After: 1.6 s.
        """
        try:
            os.killpg(os.getpgid(proc.pid), sig)
        except Exception:
            try:
                proc.send_signal(sig)
            except Exception as e:                    # pragma: no cover
                log.warning("signal %s failed: %s", sig, e)

    def cancel(self) -> None:
        self.cancelled = True
        with self._lock:
            proc = self.proc
        if proc is None:
            return
        self._signal_group(proc, signal.SIGTERM)

        # SIGTERM is a request. Escalate on a timer so a child that ignores it
        # cannot hold the window hostage; 1.5 s is short enough that the person
        # who pressed Cancel does not wonder whether it worked.
        #
        # ⚠ THE poll() GUARD IS NOT DEFENSIVE PADDING. Without it this timer
        # fires 1.5 s later and signals a process GROUP by an id that may by
        # then belong to somebody else's process — killing a stranger because
        # our child exited promptly is a far worse bug than the one being
        # fixed. Only signal while we can see the child is still running.
        def _escalate() -> None:
            if proc.poll() is None:
                self._signal_group(proc, signal.SIGKILL)
        t = threading.Timer(1.5, _escalate)
        t.daemon = True
        t.start()

    def share_file(self, device_id: str, path: Path) -> tuple[int, str]:
        if not HAS_KDECONNECT:
            return 127, "kdeconnect-cli not installed"
        cmd = ["kdeconnect-cli", "-d", device_id, "--share", str(path)]
        log.info("send: %s", " ".join(cmd))
        try:
            # start_new_session puts the child in its own process group, which
            # is what makes killpg above reach everything it spawns.
            proc = subprocess.Popen(cmd, stdout=subprocess.PIPE,
                                    stderr=subprocess.PIPE, text=True,
                                    start_new_session=True)
        except Exception as e:
            return 1, str(e)
        with self._lock:
            self.proc = proc
        try:
            out, err = proc.communicate(timeout=600)
        except subprocess.TimeoutExpired:
            self._signal_group(proc, signal.SIGKILL)
            try:
                out, err = proc.communicate(timeout=10)
            except Exception:                         # pragma: no cover
                out, err = "", ""
            return 124, "timed out after 10 minutes"
        finally:
            with self._lock:
                self.proc = None
        if self.cancelled:
            return 130, "cancelled"
        return proc.returncode, (err or out or "").strip()


# ---------- GUI ----------
# ⚠ TRK-3779, DEPTH 2026-09-06 rule 0 — DO NOT HAND-PAINT.
#
# Four of the five rules that lived here were the app inventing values the
# shared sheet already owns, and one was the flat fill the ruling is about:
#
#   .drop-window { background: #040b0e }
#       A FLAT FILL AT WINDOW SCALE, and dead as well as wrong. This
#       provider registered at PRIORITY_APPLICATION (600) while
#       nyxus_chrome loads at PRIORITY_USER (800) and nyxus_glass at
#       USER+1 (801), both painting the window with the five-layer
#       material -- so the rule could only ever fire on a machine with no
#       material at all, and would then contradict it. Exactly the shape
#       TRK-3371 removed from nyxus_terminal.py.
#   .dev-name { color: #fff }
#       Pure white, which nyxus_chrome's own palette note reserves for
#       "hover halos + selected pip".
#   rgba(230,232,238,0.55), twice
#       An off-palette grey invented in this file. The text ladder has a
#       rung for each of these jobs and they are read from it now.
#
# .drop-header went with them: the 18 px accent heading is now the build's
# one section head (pip + .nyx-section), the same element Backup wears,
# assembled in __init__ rather than styled here.
try:
    from nyxus_palette import (WHITE_OFF, GREY_LIGHT, GREY_TERTIARY,
                               accent_depth, derive, rgba_str,
                               assert_no_forbidden)
except Exception:                                     # pragma: no cover
    WHITE_OFF = "#f4f0f4"; GREY_LIGHT = "#d4cfd4"; GREY_TERTIARY = "#b2aeb3"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return ("rgba(%d, %d, %d, %s)"
                % (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a))

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def derive(base_hex: str, light: float = 0.0, sat: float = 0.0) -> str:
        return base_hex

    def accent_depth(app_id: str) -> dict:
        # ⚠ COLLAPSED TO THE THREE CANONICAL STOPS. Gate 13q11's subject is
        # that every colour in the SHIPPED TREE is one `theme/accent.json`
        # names, and a derived rung is by construction not one. The
        # discriminator (CHECKLIST, 2026-09-07) is that a colour COMPUTED at
        # runtime from palette members is not a colour in the tree while a
        # colour TYPED as a constant is -- and this branch runs only when
        # `nyxus_palette` is missing, so there is nothing to compute from.
        # `ground` and `panel` therefore fall back onto `deep`: without the
        # palette the deck and its cards land on one value and the window
        # goes flat. That is the right failure mode, and it is the same
        # degradation every other app in this family takes.
        return {"family": "azure", "ground": "#201f22", "panel": "#201f22",
                "card": "#201f22", "chosen": "#514e52", "lit": "#9e9a9f",
                "floor": "rgba(28, 24, 29, 0.18)",
                "wash": "rgba(81, 78, 82, 0.1)",
                "edge": "rgba(158, 154, 159, 0.55)"}

try:
    from nyxus_glass import glass_stack
except Exception:                                     # pragma: no cover
    def glass_stack(over=()) -> str:
        return ""

# ── THE LADDER, five levels, one hue ────────────────────────────────────────
# Owner, 2026-09-07: "we can make new color with those colors and the hue so
# lets use them so everything can get brought to life more the hierichy
# everything needs in depths features with different colors at different
# levels and depths".
#
# `accent_depth()` is the shared machinery for exactly that and Drop is in the
# AZURE family with Files, Archive and Backup. Five rungs, all one hue, so
# nothing here is a second colour:
#
#   ground  #071421   the window behind everything
#   panel   #051a2f   a region OF the window — the two decks in this app
#   card    #01203e   a device, a queued file, a receipt
#   chosen  #064f95   the device you picked
#   lit     #52a0ea   the one bright edge
# P1-T1c (2026-12-18): this app wears the glass, not a hue of its own. What the
# palette hands out is passed through `nyxus_appkit.on_glass` (same brightness,
# hue out). Without the kit the app keeps the palette's colours and still runs.
try:
    from nyxus_appkit import on_glass as _on_glass      # noqa: E402
except Exception:                                       # pragma: no cover
    def _on_glass(value):
        return value

_DEPTH_AS_HANDED = accent_depth("drop")
DEPTH = _on_glass(_DEPTH_AS_HANDED)

# ⚠ RULE 4 OUTRANKS IDENTITY, AND THIS IS THE COLLISION IT SETTLES.
# `DEPTH["lit"]` is #52a0ea, and #52a0ea is ALREADY SPOKEN FOR build-wide:
# `nyxus_appkit.PAIR_OUT` is that exact hex and it means OUTBOUND / WRITE /
# SENT (DESIGN_DEPTH rule 6 — "anything that comes in pairs gets two
# colours"). In this app that meaning is not a clash, it is the subject: the
# whole window is outbound. So the hex stays spent on the OUTBOUND FACT — the
# transfer meter, the sending line — and the app's own identity edge is a
# derived rung instead. Spending one hex on both "sent" and "this is Drop"
# would make "sent" mean nothing, which is the failure rule 4 names.
#
# AZURE_IDENT — the identity light for the azure file family.
#   FOR: the lit top edge of a deck, the section pips, the seam of a chosen
#        card, the wordmark. Never a fill, never a value.
#   HOW: derive() holds the hue and moves lightness/saturation only, so this
#        is 0.3 deg off its parent — one notch UP the same ramp and slightly
#        desaturated, which is what makes it read as LIGHT rather than as a
#        number. Rule 8 cannot be violated by construction here.
#   WHY NOT glacier[5]: #b7e6f2 is 17 deg away and is the shared HOVER rung.
#        Borrowing it would put Drop's resting state on another element's
#        interactive state.
# Derived from the rung AS THE PALETTE HANDS IT OUT and put on the glass after:
# `derive` holds a hue, and a rung already on the glass has almost none to
# hold (it came out a flat grey, 54 deg from its own ladder by the hue
# measure, and the rule-8 check below stopped the app at start-up).
AZURE_IDENT = _on_glass(derive(_DEPTH_AS_HANDED["lit"], 0.14, -0.12))
AZURE_LIP = rgba_str(AZURE_IDENT, 0.16)   # rule 2: the lit TOP edge, only
AZURE_SEAM = rgba_str(AZURE_IDENT, 0.34)  # a chosen card's edge
PAIR_OUT = DEPTH["lit"]                   # outbound. The meter, and nothing else.

# ── THE WASHES, AND THE ARITHMETIC THAT CHOSE THEM ─────────────────────────
# These go through glass_stack(over=...) and NOT through a fill of our own: a
# second `background-image` would delete the five layers under it, which is
# TRK-3372 exactly. `widget_face()` with no arguments cannot separate a card
# from the thing it stands on -- that is the measured defect this round is
# fixing -- so the separation is composited ON, at this app's own hue.
#
# ⚠ THE FIRST NUMBERS WERE WRONG AND ONLY A CAPTURE SAID SO. A single 0.55
# wash of the `card` rung composited to rgb(3,22,39) against a deck at
# rgb(7,20,33): the card cleared its own container by dL 1.0, which is not a
# level, it is a rounding error -- and it is WORSE than the dL 1.6 the flat
# version had. Reading the CSS could not have told anyone that, because the
# result depends on what the five glass layers underneath composite to.
#
# So the glass base was SOLVED FOR from two measured composites (a resting
# card and a selected one), giving base ~= rgb(7,9,12), and these alphas were
# then computed against it rather than guessed:
#
#   deck            rgb(7,20,33)    L 18.2
#   card            rgb(4,27,50)    L 24.1     +5.9 over the deck
#   chosen          rgb(5,41,77)    L 36.0    +11.9 over the card
#
# The card is `card` at 0.55 with a thin `chosen` lift on top; the chosen
# state is the same base with a much heavier lift. Same two rungs, same hue,
# different amounts -- so a state cannot become a second colour.
CARD_WASH = rgba_str(DEPTH["card"], 0.55)
CARD_LIFT = rgba_str(DEPTH["chosen"], 0.10)
CHOSEN_LIFT = rgba_str(DEPTH["chosen"], 0.34)

# ⚠ RULE 8, COMPUTED RATHER THAN ASSERTED. Everything layered here is azure
# over azure over the glacier material. A comment saying "same hue" cannot
# notice the day someone edits a rung; `assert_mixable` fails the import.
try:
    from nyxus_palette import assert_mixable as _mixable, TEAL_GLOW
    _mixable(DEPTH["card"], DEPTH["chosen"], "nyxus_drop card/chosen wash")
    # The rung being checked against is `TEAL_GLOW`, resolved rather than
    # typed: an assertion that names a colour by its literal stops checking
    # the thing it was written about the moment that rung moves.
    _mixable(DEPTH["card"], _on_glass(TEAL_GLOW),
             "nyxus_drop wash over the glass rung")
    _mixable(AZURE_IDENT, DEPTH["lit"], "nyxus_drop identity vs PAIR_OUT")
except ImportError:                                   # pragma: no cover
    pass

CSS = f"""
/* ── A DISABLED CONTROL LOOKED EXACTLY LIKE A LIVE ONE ──────
 * Measured on the owner's machine, this app open with an empty queue: `Clear` and `Send`
 * are both insensitive and render with the same frame and seam as
 * `Add files…` and `Send text…`, which are live. Four buttons, one
 * appearance, two entirely different answers to "can I press this". That is the `48.png` complaint — a band of controls all the same
 * weight — arriving through availability rather than through hierarchy.
 *
 * ⚠ AND IT IS NOT THIS APP'S BUG. `nyxus_glass.py` carries no `:disabled`
 * declaration at all, so EVERY button in the build has this defect; a rule
 * belongs in that sheet and this one is scoped to this app's own root
 * pending it (reported to the material lane).
 *
 * Built the widgets' way: disabled is the SAME control at a LOWER ALPHA of
 * the SAME rungs — the seam and the type both step down, the fill and the
 * hue do not move at all. It is the hover ramp run backwards, which is why
 * a disabled control still reads as the object it is. */
.drop-body button:disabled,
.drop-body button:disabled:hover {{
    opacity: 1;
    background-image: none;
    border-color: {rgba_str(AZURE_IDENT, 0.08)};
    color: {rgba_str(GREY_TERTIARY, 0.34)};
    box-shadow: none;
}}
/* ── LEVEL 2 · a DECK: a region of the window, not an object on it ──────
 * DEPTH rule 1 wants a SEQUENCE — window, deck, card — and rule 2 gives
 * every raised surface a lit TOP edge and nothing on the other three sides
 * (light comes from above; a box outlined evenly reads as a table cell).
 * This is a GROUND, so it is a flat colour on purpose: the thing the ruling
 * bans is hand-painting a CARD, and a card in this window is `.nyx-card`
 * and comes from the shared material below.
 *
 * ⚠ THE RUNG HERE IS `ground`, NOT `panel`, AND THAT WAS DECIDED BY A
 * MEASUREMENT THAT CONTRADICTED THE OBVIOUS CHOICE. The `panel` rung is
 * the rung whose NAME fits a deck, and painting the deck with it put the
 * deck at rgb(5,26,47) with the cards standing on it at rgb(4,24,41) --
 * the card DARKER than its own container, which is the sign inversion
 * DESIGN_DEPTH rule 1 exists to stop, and it is not visible by reading.
 * The cause is arithmetic, not taste: a `.nyx-card` is the five-layer glass
 * material, which is dark, and a 0.55 wash of the `card` rung over it can
 * only reach so far. So the deck takes `ground` and the sequence
 * measures monotonic. `panel` is the rung this window has no room for, and
 * saying that is better than using it and being wrong. */
.drop-deck {{
    background-color: {DEPTH["ground"]};
    border-top: 1px solid {AZURE_LIP};
    border-radius: 14px;
    padding: 2px 6px 6px 6px;
}}
/* ⚠ NO DRAWN GROUND. TRK-3931. The decks carried a derived
 * `nyxus_bench` field to drive down a retired near-void metric. The
 * owner's ruling: the widgets' FLAT dark ground IS the theme, one
 * shared material, nobody paints a field. The deck keeps its own rung,
 * its lit top edge and its radius; the scroller inside it keeps having
 * GTK's opaque `@view_bg_color` sheets cleared so the deck is what
 * shows and not three stacked grounds. */
.deck-well, .deck-well viewport, .deck-well list, .deck-well > * {{
    background: transparent;
    background-image: none;
    background-color: transparent;
}}

/* ── LEVEL 3 · a CARD on that deck ──────────────────────────────────────
 * The shared five-layer face, with this app's own rung composited OVER it.
 * Scoped to `.drop-body` so it is Drop's variation of the one material and
 * not a change to everybody's card. */
.drop-body .nyx-card {{{glass_stack(over=[
    f"linear-gradient(to bottom, {CARD_LIFT}, {CARD_LIFT})",
    f"linear-gradient(to bottom, {CARD_WASH}, {CARD_WASH})"])}
    border: 1px solid {AZURE_LIP};
    border-radius: 12px;
    padding: 10px 12px;
}}

/* ── LEVEL 4 · CHOSEN ───────────────────────────────────────────────────
 * A standing choice, not keyboard focus. Same material lit from inside —
 * the wash climbs to the `chosen` rung and the seam takes the identity
 * light. Nothing is redeclared by hand, so no layer is dropped. */
.drop-body .nyx-card.selected {{{glass_stack(over=[
    f"linear-gradient(to bottom, {CHOSEN_LIFT}, {CHOSEN_LIFT})",
    f"linear-gradient(to bottom, {CARD_WASH}, {CARD_WASH})"])}
    border: 1px solid {AZURE_SEAM};
    border-radius: 12px;
    padding: 10px 12px;
}}

/* ── LEVEL 5 · the one lit thing ────────────────────────────────────────*/
.drop-mark  {{ color: {WHITE_OFF}; font-family: "Inter Display", "Inter", sans-serif;
               font-weight: 600; font-size: 20px; }}
.drop-pip   {{ background-color: {AZURE_IDENT}; }}

/* Text takes the LADDER, never the accent (DEPTH rule 3). One bright thing
 * per card: the name. Everything else steps down. */
.dev-name   {{ color: {WHITE_OFF}; font-weight: 600; }}
.dev-meta   {{ color: {GREY_TERTIARY}; font-size: 11px; }}
.dev-note   {{ color: {GREY_LIGHT}; font-size: 11px; }}
.dev-err    {{ color: {GREY_LIGHT}; font-size: 11px;
               font-family: "Inter", sans-serif; font-feature-settings: "tnum"; }}
.drop-empty {{ color: {GREY_LIGHT}; padding: 44px 24px;
               font-size: 14px; }}

/* ── the transfer meter · rule 6, OUTBOUND ──────────────────────────────
 * The one place PAIR_OUT is spent, and it is spent on the fact it names:
 * bytes leaving this machine. The groove is the deck's own ground so the
 * meter reads as a channel cut into the deck rather than a sticker on it.
 *
 * ⚠ AND THIS FILE WROTE THE ONE SELECTOR THE BRIEF FORBIDS. TRK-3934.
 * `.xfer > trough > progress` is a CHILD chain, which outranks the shared
 * sheet's `progressbar progress` outright — so this meter went on pouring
 * one flat `PAIR_OUT` bar at every value while every other meter in the
 * build counted capsules. A gauge that is the same colour at 4% and at 96%
 * is the "everything looks the same" complaint in a single widget.
 *
 * The FILL is gone from this file entirely: the capsules, the pitch, the
 * per-cell catch-light and the 4 px well are `nyxus_glass`'s and are not
 * restated here. The GROOVE stays, because the deck's own ground and its
 * azure lip are what make this read as a channel cut into the deck rather
 * than a sticker on it — and it is a DESCENDANT selector now, one rung of
 * specificity, so it can be overruled by the sheet that owns meters if
 * that sheet ever needs to.
 *
 * ⚠ THE BAND IS NOT READ OFF THE FRACTION HERE, and that is deliberate.
 * `load_band()`'s `banded=False` exists for exactly this case: a transfer's
 * value is PROGRESS, not load, so 96% sent is the best state this window
 * can be in, and a ladder that turned it magma would be telling the
 * opposite of the truth. The caller decides, the way the battery row does
 * in the widgets — calm while it is working, hot the moment something in
 * the run fails, for the rest of the run. */
.xfer {{ min-height: 12px; }}
.xfer trough {{
    background-color: {DEPTH["ground"]};
    border: 1px solid {AZURE_LIP};
    border-radius: 999px;
    min-height: 12px;
}}
.xfer-line {{ color: {GREY_LIGHT}; font-size: 11px;
              font-family: "Inter", sans-serif; font-feature-settings: "tnum"; }}

/* GEOMETRY ONLY. The row's remove control keeps the shared button ramp --
 * its fill, its seam, its lip all still come from nyxus_glass -- and this
 * rule changes nothing but its size, which is the variation widget_face()'s
 * contract explicitly allows ("radius / padding tune the geometry only").
 * Without it a 56x40 pill sat inside a 44 px row and read as the loudest
 * object on a card whose subject is the file name. */
.drop-body .rowbtn {{
    padding: 4px 6px;
    min-width: 22px; min-height: 22px;
    border-radius: 999px;
}}
"""

assert_no_forbidden(CSS, "nyxus_drop.CSS")


def _pip() -> Gtk.Box:
    pip = Gtk.Box()
    pip.add_css_class("nyx-section-pip")
    pip.add_css_class("drop-pip")
    pip.set_valign(Gtk.Align.CENTER)
    return pip


def _section(title: str) -> tuple[Gtk.Box, Gtk.Label]:
    """The build's one section head: pip, uppercase micro title, trailing
    readout. Backup and the shell's ChipHead wear the same element; an
    18 px accent heading here made the same job look like a different
    product one window over."""
    head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
    head.set_margin_top(2); head.set_margin_bottom(6)
    head.append(_pip())
    lbl = Gtk.Label(label=title, xalign=0)
    lbl.add_css_class("nyx-section")
    head.append(lbl)
    trail = Gtk.Label(label="", xalign=1)
    trail.add_css_class("nyx-section-trail")
    trail.set_hexpand(True)
    trail.set_halign(Gtk.Align.END)
    head.append(trail)
    return head, trail


def _deck(min_height: int) -> tuple[Gtk.Box, Gtk.ListBox]:
    """A deck: level 2 ground, with a list of cards standing on it.

    ⚠ NOT .boxed-list. That class is in nyxus_glass's card list, so the LIST
    was the card and the devices inside it were transparent -- measured
    2026-09-06 at rgb(3,5,7) for the list against rgb(7,5,10) for the window,
    i.e. the container read as a well and no device read as an object at all.
    DEPTH rule 1 wants the SEQUENCE -- window, deck, card -- and putting the
    face on the container spends the one step on the wrong element.
    """
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
    box.add_css_class("drop-deck")
    scroll = Gtk.ScrolledWindow()
    scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
    # ⚠ An explicit minimum. A zero-minimum ScrolledWindow is what ate the
    # breadcrumb in Files on 2026-09-07; a deck with no floor collapses to
    # nothing the moment its list is empty and the window looks broken.
    scroll.set_min_content_height(min_height)
    scroll.set_vexpand(True)
    lb = Gtk.ListBox()
    lb.set_selection_mode(Gtk.SelectionMode.NONE)
    # ⚠ `.background` REMOVED, AND IT IS NOT A TIDY-UP. TRK-3938.
    # `nyxus_glass.py` styles `window, .background` together -- one rule,
    # carrying the full five-layer WINDOW material. So this class asked a
    # ListBox sitting two levels deep inside a deck to wear the window's own
    # ground: a second material inside the app, which is the exact thing the
    # owner rejected, arriving through a class name rather than through a
    # painter.
    #
    # It survives today only because `.deck-well list` in this file is more
    # specific AND lands later in the same sheet (`apply_glass(win, CSS)`
    # appends), so it happens to win by two accidents at once. Neither is a
    # property anyone should have to preserve. The class did nothing this
    # app wanted in the first place -- it is libadwaita's marker for "this
    # widget IS the window ground" -- so it goes.
    scroll.set_child(lb)
    scroll.add_css_class("deck-well")

    box.append(scroll)
    return box, lb


def _clear(box: Gtk.ListBox) -> None:
    c = box.get_first_child()
    while c is not None:
        n = c.get_next_sibling(); box.remove(c); c = n


class DropWindow(Adw.ApplicationWindow):
    def __init__(self, app, initial_paths: list[Path] | None = None,
                 page: str = "send"):
        super().__init__(application=app)
        self.set_title("NYXUS Drop")
        # ⚠ 480 IS NOT A PREFERENCE, IT IS THE CEILING. nyxus_chrome patches
        # Gtk.Window.set_default_size and clamps every window in the build to
        # NYXUS_MAX_DEFAULT 700x480, so asking for 640 here would be silently
        # cut to 480 and the source would be claiming a size it never gets.
        # Measured natural height with both decks built: 531 px, inside the
        # 1366x768 budget verify-window-size.sh enforces.
        self.set_default_size(620, 480)

        self.queue: list[Path] = []
        for p in (initial_paths or []):
            if p.is_file() and p not in self.queue:
                self.queue.append(p)
        self.history: list[dict] = load_history()
        self.transfer: Transfer | None = None
        self._sending = False
        self._chosen_dev: Device | None = None

        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        toolbar.add_top_bar(header)

        mark = Gtk.Label(label="Drop")
        mark.add_css_class("drop-mark")
        header.pack_start(mark)

        refresh = Gtk.Button.new_from_icon_name("view-refresh-symbolic")
        refresh.set_tooltip_text("Rescan for paired devices")
        refresh.connect("clicked", lambda *_: self.refresh_devices())
        header.pack_end(refresh)

        # ⚠ BUILT ONLY IF THE FOLDER RESOLVES. `received_dir()` returns None
        # rather than guessing, and no button is created for a None -- the
        # build's standing rule is that a control that cannot do its job must
        # not be on screen (NEVER A DEAD TOGGLE).
        self.inbox = received_dir()
        if self.inbox is not None and HAS_KDECONNECT:
            recv = Gtk.Button.new_from_icon_name("folder-download-symbolic")
            recv.set_tooltip_text("Open %s — where KDE Connect puts what "
                                  "your devices send here" % self.inbox)
            recv.connect("clicked", lambda *_: self.open_inbox())
            header.pack_end(recv)

        self.stack = Adw.ViewStack()
        switcher = Adw.ViewSwitcher(stack=self.stack,
                                    policy=Adw.ViewSwitcherPolicy.WIDE)
        header.set_title_widget(switcher)

        self.stack.add_titled_with_icon(
            self._build_send_page(), "send", "Send",
            "send-to-symbolic")
        self.stack.add_titled_with_icon(
            self._build_recent_page(), "recent", "Recent",
            "document-open-recent-symbolic")
        toolbar.set_content(self.stack)

        self.toast = Adw.ToastOverlay()
        self.toast.set_child(toolbar)
        self.set_content(self.toast)

        GLib.idle_add(self.refresh_devices)
        self.refresh_queue()
        self.refresh_history()
        # `--page recent` deep-links straight to the receipts, the same
        # convention `nyxus-settings --page backup` already uses in this
        # build. Unknown names fall back rather than raising: a bad argument
        # must not be the thing that stops the window opening.
        if page in ("send", "recent"):
            self.stack.set_visible_child_name(page)

    # ── page: SEND ──────────────────────────────────────────────────────
    def _build_send_page(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        outer.add_css_class("drop-body")
        outer.set_margin_start(16); outer.set_margin_end(16)
        outer.set_margin_top(8); outer.set_margin_bottom(12)

        head, self.dev_trail = _section("Devices")
        outer.append(head)
        dev_deck, self.list_box = _deck(126)
        self.list_box.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self.list_box.connect("row-selected", self._on_device_selected)
        outer.append(dev_deck)

        head2, self.queue_trail = _section("Queue")
        head2.set_margin_top(10)
        outer.append(head2)
        q_deck, self.queue_box = _deck(112)
        outer.append(q_deck)

        pick = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        pick.set_margin_top(8)
        outer.append(pick)
        add = Gtk.Button(label="Add files…")
        add.connect("clicked", lambda *_: self.choose_files())
        pick.append(add)
        text_btn = Gtk.Button(label="Send text…")
        text_btn.connect("clicked", lambda *_: self.send_text_dialog())
        pick.append(text_btn)
        self.clear_btn = Gtk.Button(label="Clear")
        self.clear_btn.set_tooltip_text("Empty the queue")
        self.clear_btn.connect("clicked", lambda *_: self.clear_queue())
        pick.append(self.clear_btn)

        # The meter and its line live in a revealer so an idle window is not
        # carrying an empty progress bar pretending to be a control.
        self.xfer_wrap = Gtk.Revealer()
        self.xfer_wrap.set_transition_type(
            Gtk.RevealerTransitionType.SLIDE_DOWN)
        xbox = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        xbox.set_margin_top(10)
        self.xfer = Gtk.ProgressBar()
        self.xfer.add_css_class("xfer")
        xbox.append(self.xfer)
        self.xfer_line = Gtk.Label(label="", xalign=0)
        self.xfer_line.add_css_class("xfer-line")
        self.xfer_line.set_ellipsize(3)
        xbox.append(self.xfer_line)
        self.xfer_wrap.set_child(xbox)
        outer.append(self.xfer_wrap)

        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.set_margin_top(10)
        outer.append(bar)
        pair = Gtk.Button(label="Pair new device…")
        pair.connect("clicked", lambda *_: self.open_pair())
        bar.append(pair)
        spacer = Gtk.Box(); spacer.set_hexpand(True); bar.append(spacer)
        self.send_btn = Gtk.Button(label="Send")
        # ⚠ `.suggested-action` is libadwaita's class and nyxus_chrome styles
        # it at PRIORITY_USER (800). nyxus_glass's generic `button` rule sits
        # at USER+1, and GTK resolves provider priority BEFORE specificity --
        # so the moment this app started wearing the material, its primary
        # action would have gone flat and looked exactly like "Pair new
        # device…". `.primary` is the material's own emphatic button (the
        # glacier ice ramp; Reminders' Add wears it) and it is what keeps
        # DEPTH rule 3's one-bright-thing true in this window.
        self.send_btn.add_css_class("suggested-action")
        self.send_btn.add_css_class("primary")
        self.send_btn.connect("clicked", lambda *_: self.on_send_clicked())
        bar.append(self.send_btn)
        return outer

    # ── page: RECENT ────────────────────────────────────────────────────
    def _build_recent_page(self) -> Gtk.Widget:
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        outer.add_css_class("drop-body")
        outer.set_margin_start(16); outer.set_margin_end(16)
        outer.set_margin_top(8); outer.set_margin_bottom(12)

        head, self.hist_trail = _section("Recent")
        outer.append(head)
        deck, self.hist_box = _deck(320)
        outer.append(deck)

        bar = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        bar.set_margin_top(10)
        outer.append(bar)
        note = Gtk.Label(label="Kept on this machine only · last %d"
                               % HISTORY_CAP, xalign=0)
        note.add_css_class("dev-meta")
        note.set_hexpand(True)
        bar.append(note)
        self.hist_clear = Gtk.Button(label="Clear history")
        self.hist_clear.connect("clicked", lambda *_: self.clear_history())
        bar.append(self.hist_clear)
        return outer

    # ── devices ─────────────────────────────────────────────────────────
    def refresh_devices(self) -> bool:
        _clear(self.list_box)
        devs = list_devices()
        if not HAS_KDECONNECT:
            self._empty(self.list_box,
                        "KDE Connect is not installed.\n\n"
                        "Install:  pacman -S kdeconnect")
            self.dev_trail.set_text("unavailable")
            self._sync_send()
            return False
        if not devs:
            self._empty(self.list_box,
                        "No paired devices.\n"
                        "Click Pair new device… to add a phone or another "
                        "computer.")
            self.dev_trail.set_text("0")
            self._sync_send()
            return False
        live = sum(1 for d in devs if d.reachable)
        self.dev_trail.set_text("%d paired · %d reachable" % (len(devs), live))
        for d in devs:
            row = Gtk.ListBoxRow()
            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            # DEPTH rule 0: the device IS the card, so it asks for the shared
            # face by the class nyxus_glass already routes through
            # widget_face(). The only thing this file adds is the azure rung
            # composited over it, and that is done in CSS through
            # glass_stack(over=...) -- never a fill retyped here.
            box.add_css_class("nyx-card")
            box.set_margin_top(4); box.set_margin_bottom(4)
            n = Gtk.Label(label=d.name, xalign=0); n.add_css_class("dev-name")
            box.append(n)

            # DEPTH rule 4: colour means something. Reachable and offline are
            # the only two facts this row carries and they were drawn in the
            # same grey, so the word was the whole signal. `.chip` is the
            # shared pill (its own ground, its own seam) and `.done` is the
            # shared green rung -- neither is invented here.
            meta = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            state = Gtk.Label(label="reachable" if d.reachable else "offline")
            state.add_css_class("chip")
            if d.reachable:
                state.add_css_class("done")
            state.set_halign(Gtk.Align.START)
            meta.append(state)
            # The history the app already keeps, put where it is useful:
            # "which of these did I last actually reach" is the question you
            # ask when two phones are listed and one has been off for a week.
            seen = last_sent_to(self.history, d.name)
            sub = Gtk.Label(label=("last sent %s" % seen) if seen
                                  else "nothing sent yet", xalign=0)
            sub.add_css_class("dev-meta")
            sub.set_valign(Gtk.Align.CENTER)
            meta.append(sub)
            box.append(meta)

            row.set_child(box); row.dev = d  # type: ignore[attr-defined]
            self.list_box.append(row)
        first = self.list_box.get_row_at_index(0)
        for i in range(len(devs)):
            r = self.list_box.get_row_at_index(i)
            if getattr(r, "dev", None) is not None and r.dev.reachable:
                first = r
                break
        if first is not None:
            self.list_box.select_row(first)
        self._sync_send()
        return False

    def _empty(self, box: Gtk.ListBox, msg: str) -> None:
        row = Gtk.ListBoxRow(); row.set_selectable(False)
        lbl = Gtk.Label(label=msg, xalign=0)
        lbl.add_css_class("drop-empty"); lbl.set_wrap(True)
        row.set_child(lbl); box.append(row)

    def _on_device_selected(self, _lb, row) -> None:
        """Move the shared `.selected` state onto whichever card is chosen.

        ⚠ nyxus_chrome rules that a selected row is a SOLID ground
        (`listbox > row:selected`, #274b7a) and that ruling stands. It just
        cannot be seen any more: the card is a child of the row and paints
        over its fill, so without this the only surviving cue is the 3 px
        marker peeking out at the leading edge. `.nyx-card.selected` is the
        SAME decision one node down -- glass_stack(over=[azure chosen wash])
        with the seam at the identity rung -- so the state still reads, still
        comes from the shared sheet, and still is not a second hue.
        """
        child = self.list_box.get_first_child()
        while child is not None:
            box = child.get_child()
            if box is not None:
                box.remove_css_class("selected")
            child = child.get_next_sibling()
        self._chosen_dev = None
        if row is not None:
            box = row.get_child()
            if box is not None:
                box.add_css_class("selected")
            self._chosen_dev = getattr(row, "dev", None)
        self._sync_send()

    # ── queue ───────────────────────────────────────────────────────────
    def refresh_queue(self) -> None:
        _clear(self.queue_box)
        if not self.queue:
            self._empty(self.queue_box,
                        "Nothing queued.\nAdd files, or drop one on this "
                        "window from Files.")
            self.queue_trail.set_text("empty")
            self._sync_send()
            return
        total = 0
        for p in self.queue:
            try:
                total += p.stat().st_size
            except OSError:
                pass
        self.queue_trail.set_text(
            "%d file%s · %s" % (len(self.queue),
                                "" if len(self.queue) == 1 else "s",
                                human_bytes(total)))
        for p in self.queue:
            row = Gtk.ListBoxRow(); row.set_selectable(False)
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            box.add_css_class("nyx-card")
            box.set_margin_top(4); box.set_margin_bottom(4)
            inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            inner.set_hexpand(True)
            n = Gtk.Label(label=p.name, xalign=0)
            n.add_css_class("dev-name"); n.set_ellipsize(3)
            inner.append(n)
            try:
                size = human_bytes(p.stat().st_size)
            except OSError:
                size = "missing"
            sub = Gtk.Label(label="%s · %s" % (size, str(p.parent)), xalign=0)
            sub.add_css_class("dev-meta"); sub.set_ellipsize(3)
            inner.append(sub)
            box.append(inner)
            # ⚠ NOT `list-remove-symbolic`, AND NOT `window-close-symbolic`.
            # BOTH DRAW NOTHING IN THIS BUILD'S ICON THEME, and that was found
            # by a capture after `Gtk.IconTheme.has_icon()` had said True for
            # every one of them. A probe rendering eight candidates side by
            # side (docs/proof/drop-depth-0907/icon-probe.png) is the evidence:
            # `list-remove-symbolic`, `window-close-symbolic` and
            # `edit-clear-symbolic` come back as EMPTY IMAGES at any pixel
            # size, while `edit-delete-symbolic`, `user-trash-symbolic`,
            # `process-stop-symbolic` and `view-refresh-symbolic` draw. So
            # `has_icon` is not the property that matters -- "does a glyph
            # arrive on screen" is -- and no static check can tell you that.
            # ⚠ This is NOT local to Drop. Any app in this build reaching for
            # those three names is drawing a blank control right now.
            rm = Gtk.Button.new_from_icon_name("edit-delete-symbolic")
            rm.add_css_class("rowbtn")
            rm.set_tooltip_text("Take %s out of the queue" % p.name)
            rm.set_valign(Gtk.Align.CENTER)
            rm.connect("clicked", lambda _b, q=p: self.drop_from_queue(q))
            box.append(rm)
            row.set_child(box)
            self.queue_box.append(row)
        self._sync_send()

    def drop_from_queue(self, p: Path) -> None:
        if self._sending:
            self.toast.add_toast(Adw.Toast.new(
                "Cancel the run before changing the queue"))
            return
        self.queue = [q for q in self.queue if q != p]
        self.refresh_queue()

    def clear_queue(self) -> None:
        if self._sending:
            self.toast.add_toast(Adw.Toast.new(
                "Cancel the run before changing the queue"))
            return
        self.queue = []
        self.refresh_queue()

    def choose_files(self) -> None:
        dlg = Gtk.FileDialog()
        dlg.set_title("Add files to the queue")
        dlg.open_multiple(self, None, self._on_files_chosen)

    def _on_files_chosen(self, dialog, res):
        try:
            got = dialog.open_multiple_finish(res)
        except GLib.Error:
            return
        if got is None:
            return
        added = 0
        for i in range(got.get_n_items()):
            f = got.get_item(i)
            path = f.get_path() if f is not None else None
            if not path:
                continue
            p = Path(path)
            if p.is_file() and p not in self.queue:
                self.queue.append(p)
                added += 1
        self.refresh_queue()
        if added:
            self.toast.add_toast(Adw.Toast.new(
                "Queued %d file%s" % (added, "" if added == 1 else "s")))

    # ── the button that is Send, then Cancel ────────────────────────────
    def _sync_send(self) -> None:
        """One place decides what the primary button says and whether it
        works, so the two can never disagree. NEVER A DEAD TOGGLE: the
        button is insensitive whenever pressing it could not do anything."""
        if self._sending:
            self.send_btn.set_label("Cancel")
            self.send_btn.remove_css_class("primary")
            self.send_btn.add_css_class("destructive-action")
            self.send_btn.set_sensitive(True)
            self.clear_btn.set_sensitive(False)
            return
        self.send_btn.set_label("Send")
        self.send_btn.remove_css_class("destructive-action")
        self.send_btn.add_css_class("primary")
        ready = bool(HAS_KDECONNECT and self._chosen_dev and self.queue)
        self.send_btn.set_sensitive(ready)
        self.clear_btn.set_sensitive(bool(self.queue))

    def on_send_clicked(self) -> None:
        if self._sending:
            self.cancel_send()
            return
        self.send_now()

    def cancel_send(self) -> None:
        t = self.transfer
        if t is None:
            return
        t.cancel()
        self.xfer_line.set_text("Cancelling…")

    def send_now(self) -> None:
        dev = self._chosen_dev
        if dev is None:
            self.toast.add_toast(Adw.Toast.new("Pick a device first"))
            return
        items = [p for p in self.queue if p.exists()]
        if not items:
            self.toast.add_toast(Adw.Toast.new("Add a file first"))
            return
        self.transfer = Transfer()
        self._sending = True
        self._sync_send()
        self.xfer.set_fraction(0.0)
        # A fresh run starts calm. The class is the SHARED band class from
        # `nyxus_glass` (`progressbar.hot progress`), not a private one, so
        # this meter and the vitals widget answer "is this bad" the same way.
        self.xfer.remove_css_class("hot")
        self._xfer_hot = False
        self.xfer_wrap.set_reveal_child(True)
        self.xfer_line.set_text("Starting…")
        threading.Thread(target=self._send_worker,
                         args=(self.transfer, dev, items),
                         daemon=True).start()

    def _send_worker(self, t: Transfer, dev: Device,
                     items: list[Path]) -> None:
        total = len(items)
        ok_count = 0
        for i, p in enumerate(items):
            if t.cancelled:
                break
            GLib.idle_add(self._on_progress, i, total, p.name)
            try:
                size = p.stat().st_size
            except OSError:
                size = 0
            rc, err = t.share_file(dev.id, p)
            if rc == 0:
                ok_count += 1
            if rc != 130:
                GLib.idle_add(self._on_one_done, dev.name, p.name,
                              size, rc == 0, err)
            GLib.idle_add(self._on_progress, i + 1, total, p.name)
        GLib.idle_add(self._on_run_done, ok_count, total, t.cancelled)

    def _on_progress(self, done: int, total: int, name: str) -> bool:
        if total:
            self.xfer.set_fraction(min(1.0, done / float(total)))
        shown = min(done + 1, total)
        self.xfer_line.set_text("Sending %d of %d — %s" % (shown, total, name))
        return False

    def _on_one_done(self, device: str, item: str, size: int,
                     ok: bool, err: str) -> bool:
        # ⚠ THE METER WAS THE SAME COLOUR WHETHER THE RUN WORKED OR NOT.
        # TRK-3934. A failure landed in the history list and nowhere else,
        # so the one large element on screen during a send reported success
        # by default. `load_band(banded=False, hot=...)` is the widgets' own
        # override for a scale whose value is not a load — the caller says
        # what is bad, and here what is bad is a file that did not arrive.
        if not ok and not getattr(self, "_xfer_hot", False):
            self._xfer_hot = True
            self.xfer.add_css_class("hot")
        self.history = record_send(device, item, size, ok, err)
        self.refresh_history()
        return False

    def _on_run_done(self, ok_count: int, total: int,
                     cancelled: bool) -> bool:
        self._sending = False
        self.transfer = None
        self.xfer_wrap.set_reveal_child(False)
        self.xfer_line.set_text("")
        if cancelled:
            msg = "Cancelled after %d of %d" % (ok_count, total)
        elif ok_count == total:
            msg = "Sent %d file%s" % (total, "" if total == 1 else "s")
            self.queue = []
            self.refresh_queue()
        else:
            msg = "Sent %d of %d — see Recent" % (ok_count, total)
        self.toast.add_toast(Adw.Toast.new(msg))
        self.refresh_devices()
        self._sync_send()
        return False

    # ── history ─────────────────────────────────────────────────────────
    def refresh_history(self) -> None:
        _clear(self.hist_box)
        rows = self.history
        if not rows:
            self._empty(self.hist_box,
                        "Nothing sent from this machine yet.\n"
                        "Sends are recorded here as they happen.")
            self.hist_trail.set_text("empty")
            self.hist_clear.set_sensitive(False)
            return
        good = sum(1 for r in rows if r.get("ok"))
        self.hist_trail.set_text("%d · %d delivered" % (len(rows), good))
        self.hist_clear.set_sensitive(True)
        for r in rows:
            row = Gtk.ListBoxRow(); row.set_selectable(False)
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            box.add_css_class("nyx-card")
            box.set_margin_top(4); box.set_margin_bottom(4)
            inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            inner.set_hexpand(True)
            n = Gtk.Label(label=str(r.get("item", "?")), xalign=0)
            n.add_css_class("dev-name"); n.set_ellipsize(3)
            inner.append(n)
            size = r.get("bytes") or 0
            bits = [relative_age(str(r.get("when", "")))]
            bits.append("to %s" % r.get("device", "?"))
            if size:
                bits.append(human_bytes(size))
            elif r.get("kind") == "text":
                bits.append("text")
            sub = Gtk.Label(label=" · ".join(bits), xalign=0)
            sub.add_css_class("dev-note"); sub.set_ellipsize(3)
            inner.append(sub)
            if not r.get("ok") and r.get("error"):
                e = Gtk.Label(label=str(r["error"]).splitlines()[0][:120],
                              xalign=0)
                e.add_css_class("dev-err"); e.set_ellipsize(3)
                inner.append(e)
            box.append(inner)
            # `.chip` is the shared pill; `.done` is the shared green rung
            # and `.urgent` the shared red one. The outcome is the one thing
            # on this card that carries meaning, so it gets the colour and
            # the identity light stays off it (rule 4).
            chip = Gtk.Label(label="sent" if r.get("ok") else "failed")
            chip.add_css_class("chip")
            chip.add_css_class("done" if r.get("ok") else "urgent")
            chip.set_valign(Gtk.Align.CENTER)
            box.append(chip)
            row.set_child(box)
            self.hist_box.append(row)

    def clear_history(self) -> None:
        d = Adw.MessageDialog.new(
            self, "Clear the send history?",
            "This removes %d record%s from this machine. Nothing is "
            "un-sent." % (len(self.history),
                          "" if len(self.history) == 1 else "s"))
        d.add_response("cancel", "Cancel")
        d.add_response("clear", "Clear")
        d.set_response_appearance("clear", Adw.ResponseAppearance.DESTRUCTIVE)
        d.set_default_response("cancel")

        def _resp(_dialog, resp):
            if resp != "clear":
                return
            self.history = []
            save_history([])
            self.refresh_history()
            self.refresh_devices()
        d.connect("response", _resp)
        d.present()

    # ── text, pairing, inbox ────────────────────────────────────────────
    def send_text_dialog(self) -> None:
        d = Adw.MessageDialog.new(self, "Send text",
                                   "Type or paste, then Send.")
        entry = Gtk.Entry(); entry.set_hexpand(True)
        d.set_extra_child(entry)
        d.add_response("cancel", "Cancel")
        d.add_response("send", "Send")
        d.set_default_response("send")
        d.set_response_appearance("send", Adw.ResponseAppearance.SUGGESTED)

        def _resp(dialog, resp):
            if resp != "send":
                return
            text = entry.get_text().strip()
            if not text:
                return
            dev = self._chosen_dev
            if dev is None:
                self.toast.add_toast(Adw.Toast.new("Pick a device first"))
                return
            rc, err = send_text(dev.id, text)
            self.history = record_send(
                dev.name, text[:60] + ("…" if len(text) > 60 else ""),
                0, rc == 0, err, kind="text")
            self.refresh_history()
            self.toast.add_toast(Adw.Toast.new(
                "Text sent." if rc == 0 else "Failed: %s" % err))
        d.connect("response", _resp); d.present()

    def open_pair(self) -> None:
        for app in ("kdeconnect-app", "kdeconnect-settings"):
            if have(app):
                subprocess.Popen([app], start_new_session=True)
                return
        self.toast.add_toast(Adw.Toast.new(
            "Pair using:  kdeconnect-cli --pair --device <id>"))

    def open_inbox(self) -> None:
        if self.inbox is None:
            return
        if not open_in_files(self.inbox):
            self.toast.add_toast(Adw.Toast.new(
                "No file manager available to open %s" % self.inbox))


class DropApp(Adw.Application):
    def __init__(self, initial: list[Path] | None = None,
                 page: str = "send"):
        super().__init__(application_id="com.nyxus.drop")
        self._initial = initial or []
        self._page = page

    def do_activate(self):  # type: ignore[override]
        try: Adw.StyleManager.get_default().set_color_scheme(
            Adw.ColorScheme.FORCE_DARK)
        except Exception: pass
        win = DropWindow(self, self._initial, self._page)
        # ⚠ THE MATERIAL, AND THE PRIORITY THAT MADE THIS APP'S OWN SHEET
        # INERT. Drop never called apply_glass, so .nyx-card, .chip and
        # .nyx-section were undefined in this process -- the app could not
        # have worn the material even by asking for it. And its own rules
        # were registered at PRIORITY_APPLICATION (600), below nyxus_chrome
        # at PRIORITY_USER (800), so anything chrome also spelled won.
        # apply_glass takes app CSS as its second argument and appends it to
        # GLASS_CSS inside the ONE provider at USER+1, which is both the
        # sanctioned extension point (nyxus_backup.py does the same) and the
        # only way an app rule reliably beats chrome.
        try:
            from nyxus_glass import apply_glass
            apply_glass(win, CSS)
        except Exception:                             # pragma: no cover
            prov = Gtk.CssProvider()
            try: prov.load_from_data(CSS.encode("utf-8"))
            except Exception:
                try: prov.load_from_string(CSS)
                except Exception: pass
            Gtk.StyleContext.add_provider_for_display(
                Gdk.Display.get_default(), prov,
                Gtk.STYLE_PROVIDER_PRIORITY_USER + 1)
        # NYXUS glass chrome (2026-08-08) — Drop was the third app missing it.
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="drop")
        except Exception:
            pass
        win.present()


def main() -> int:
    ap = argparse.ArgumentParser(description="NYXUS Drop")
    ap.add_argument("--send", metavar="PATH",
                    help="headless send file to first paired device")
    ap.add_argument("--text", metavar="STR",
                    help="headless send text to first paired device")
    ap.add_argument("--history", action="store_true",
                    help="print what this machine has sent, newest first")
    ap.add_argument("--page", choices=("send", "recent"), default="send",
                    help="open the GUI on this page")
    # nargs="*" because the queue is the point: a file manager's "Send to…"
    # hands over everything that was selected, and the old signature took the
    # first one and silently dropped the rest.
    ap.add_argument("path", nargs="*",
                    help="prefill the queue with these files")
    args = ap.parse_args()
    if args.history:
        rows = load_history()
        if not rows:
            print("no sends recorded")
            return 0
        for r in rows:
            print("%-14s  %-18s  %-9s  %s"
                  % (relative_age(str(r.get("when", ""))),
                     str(r.get("device", "?"))[:18],
                     "sent" if r.get("ok") else "FAILED",
                     r.get("item", "?")))
        return 0
    if args.send or args.text:
        devs = [d for d in list_devices() if d.reachable]
        if not devs:
            print("no reachable paired devices", file=sys.stderr); return 2
        target = devs[0]
        if args.send:
            p = Path(args.send)
            rc, err = send_file(target.id, p)
            try:
                size = p.stat().st_size
            except OSError:
                size = 0
            # The headless path writes history too. A send is a send; a
            # receipt that only exists when a window happened to be open is
            # a receipt you cannot trust.
            record_send(target.name, p.name, size, rc == 0, err)
        else:
            rc, err = send_text(target.id, args.text)
            record_send(target.name,
                        args.text[:60] + ("…" if len(args.text) > 60 else ""),
                        0, rc == 0, err, kind="text")
        if rc != 0: print(err, file=sys.stderr)
        return rc
    initial = [Path(p) for p in (args.path or [])]
    return DropApp(initial, args.page).run([])


if __name__ == "__main__":
    sys.exit(main())
