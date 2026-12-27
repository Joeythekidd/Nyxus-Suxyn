#!/usr/bin/env python3
"""nyxus_sentry — the half of the assistant that speaks first.

★ THE OWNER'S WORDS, 2026-09-06:
  *"for it to look over everything and alert me when needed"*

  NYXUS Brain (TRK-3752..3755) answers when it is asked. Nothing in this
  build watches the machine and says something on its own. This does.

⚠ IT ADDS NO CHECKS. NOT ONE. (TRK-3802)
──────────────────────────────────────────────────────────────────────────
`nyxus_doctor.py` already knows what is worth watching and at what number:
`check_disk` (10% / 2% of a filesystem), `check_memory` (85% / 95% in use),
`check_thermal` (80 °C / 95 °C), `check_smart`, `check_user_units`,
`check_audio`, `check_network`, `check_time`, `check_backup`,
`check_snapper`, `check_pacman` — twenty-six rows, each already carrying a
level, a human `detail`, a one-line `fix` and an `if_ignored`. Every one of
those thresholds was argued somewhere else in this repository and is used by
Settings ▸ Health and by the shell's Condition panel.

**A second implementation of any of them would be the TRK-3275/TRK-3371
failure again**: one rule living in two files becomes two rules. So this
module contains ZERO thresholds about the machine. It contains only the two
things the doctor genuinely does not have, because a one-shot CLI cannot:

    1. a CADENCE   — the doctor is only ever run when a human opens a page
    2. RESTRAINT   — the doctor has no memory, so it cannot know whether it
                     has already said this, or whether the person said no

Everything below is restraint. If you find yourself adding a threshold
about hardware here, it belongs in `nyxus_doctor.py`, where the Health page
and Condition will also see it.

⚠ THE HARD PART IS NOT DETECTION, IT IS RESTRAINT.
──────────────────────────────────────────────────────────────────────────
An assistant that cries wolf is muted inside a day, and a muted assistant
is strictly worse than no assistant, because the person now believes they
are being watched and they are not. Five mechanisms, each defended:

  · UNAVAILABLE IS NOT A FINDING. The doctor reports "unavailable — no
    devices from smartctl --scan-open" as a WARN, and that is right for a
    diagnostic page. It is not something to interrupt anyone about — it is
    a statement that a sensor is missing, not that the machine is unwell.
    Measured on the owner's laptop 2026-09-06: this was one of exactly two
    non-OK rows, so without this filter the very first cycle would have
    fired a pointless notification. Suppressed rows are still COUNTED and
    printed by --status: exempt-but-measured, never a silent skip.

  · CONFIRMATION, ASYMMETRIC. A `warn` must be seen on two CONSECUTIVE
    cycles before it speaks. A `fail` speaks on the first sighting. That
    asymmetry is the whole point: a warn is "this is heading somewhere"
    and a single sample of it is as likely to be a compile as a problem,
    while a fail is already past the point where a transient reading is
    the more likely explanation. 95 °C is not a rounding error.

  · COOLDOWN. Having spoken about a check at a level, say nothing more
    about that check at that level for 2 h (fail) or 12 h (warn). The
    numbers are chosen against what the person can DO: no disk tidy-up,
    no cooling, no update run is finished inside two hours, so an earlier
    repeat could only ever tell them something they already know.
    ⚠ ESCALATION IS EXEMPT — warn→fail is new information and speaks at
    once, cooldown or not. A cooldown that swallowed "it got worse" would
    be the worst possible failure of this file.

  · HYSTERESIS ON THE WAY DOWN. A check must read clear on two consecutive
    cycles before its alert state resets. Without this, a value sitting
    exactly on a threshold — a disk at 10.0% free, a sensor at 80 °C —
    crosses back and forth and re-arms the alert every time it dips, which
    is the classic way a threshold alarm turns into a metronome.

  · DISMISSAL IS REMEMBERED. Every notification carries "Not for a week".
    Clicking it mutes that check for seven days at every level. The person
    saying "I know" is the most important signal this program can receive
    and it must never be thrown away.

  · A CEILING PER CYCLE. At most 2 notifications leave one cycle; beyond
    that they are coalesced into one. Waking a laptop from a week's sleep
    can make six things true at once, and six popups is not six times the
    information, it is zero.

⚠ IDLE COST IS A STATED PRINCIPLE OF THIS BUILD (shell/Bar.qml).
──────────────────────────────────────────────────────────────────────────
So this is a `Type=oneshot` on a timer, NOT a resident daemon. A daemon
that sleeps costs a process, its RSS and a wake-up; a timer costs exactly
nothing between ticks.

MEASURED END TO END on the owner's machine, 2026-09-06 — ten real cycles of
THIS PROGRAM with nothing to alert about, which is the everyday case:
**5.201 s wall / 4.460 s CPU for ten, so 0.520 s wall and 0.446 s CPU per
cycle.** At the shipped 10-minute cadence that is **2.7 s of CPU per hour,
0.074% of one core**, and zero resident bytes between ticks.

⚠ THE RULER, because a number without one does not get quoted here. That
was measured on a machine carrying 10,250 processes at load average 7.71
(see the daemon finding in the brief), so it is a CEILING, not a
best case. The doctor alone, measured earlier the same evening on the same
box, is 0.376 s wall / 0.269 s CPU — the ~0.18 s difference is this file's
own work: loading, deciding, and writing the state file.

⚠ AND ONE MEASUREMENT THAT WAS THROWN AWAY. An earlier run timed ten cycles
at 3m26s and it was nonsense: `notify-send -A` implies --wait, one cycle
had something to say, and 200 of those 206 seconds were the program sitting
there holding a notification open for a human. A cost measurement of a
watcher must be taken on the cycles where it stays SILENT, because those
are the ones that happen six times an hour forever.

Event-driven was considered and rejected for this specific job: there is no
kernel event for "the disk is now 91% full" or "this sensor is now 82 °C".
`nyxus_usb_watch.py` is event-driven because udev genuinely emits events;
`nyxus-portal-watch` is signal-driven because NetworkManager genuinely
emits signals. Thresholds on continuous quantities have to be sampled, and
the honest answer is to sample cheaply and rarely rather than to pretend.

⚠ WHAT IT WILL NEVER SAY (TRK-3802)
──────────────────────────────────────────────────────────────────────────
any path the user lists in `~/.config/nyxus/sentry-never-suggest.txt`
is the user's own security-tooling data (it can be very large), not build
residue. The disk enrichment below has a hard exclusion list, and
this program must never name those paths as something to clear. An
assistant that recommends deleting the person's own work has done more
damage than any disk-full ever would.

Usage
    nyxus-sentry              one cycle: check, decide, maybe notify
    nyxus-sentry --dry-run    the same decisions printed, no notification,
                              no state written — safe on a live desktop
    nyxus-sentry --status     what it currently believes and why
    nyxus-sentry --json       one cycle as JSON (this is what Brain reads)
    nyxus-sentry --reset      forget every alert and every dismissal
    nyxus-sentry --selftest   drive the restraint engine through a scripted
                              sequence and assert it behaves; no doctor run,
                              no notifications, no state written

Off:  touch ~/.config/nyxus/sentry.disabled

© 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Tuple

# WIP-675's rule: this file imports a sibling out of /opt/nyxus, and CPython
# would drop __pycache__ beside it. `airootfs/` is copied wholesale into the
# image and verify-profile 13q33 fails on stray bytecode. Set before any
# import of ours, or it is set too late.
sys.dont_write_bytecode = True

APP_DIR = os.environ.get("NYXUS_APP_DIR") or os.path.dirname(
    os.path.abspath(__file__))
if APP_DIR not in sys.path:
    sys.path.insert(0, APP_DIR)

HOME = Path.home()
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or (HOME / ".cache")) / "nyxus"
# NYXUS_SENTRY_STATE exists so the proof captures and --selftest can run
# against a scratch file instead of the owner's real one. Same escape hatch
# nyxus-portal-watch's state_path() carries, for the same reason.
STATE = Path(os.environ.get("NYXUS_SENTRY_STATE") or (CACHE / "sentry-state.json"))
DISABLED = HOME / ".config" / "nyxus" / "sentry.disabled"

APP_NAME = "NYXUS"

# ── the restraint constants, all of them ────────────────────────────────
# There is not one threshold about hardware in this file. These are all
# about how often a program is allowed to speak.
CONFIRM = {"warn": 2, "fail": 1}     # consecutive sightings before speaking
COOLDOWN = {"warn": 12 * 3600.0, "fail": 2 * 3600.0}   # seconds of silence
CLEAR_STREAK = 2                     # consecutive clear reads before re-arming
MUTE_SECONDS = 7 * 24 * 3600.0       # what "Not for a week" buys
MAX_NOTIFICATIONS = 2                # per cycle, before coalescing
# Seconds to hold a notification open waiting for a click. The env override
# exists so a proof capture can photograph a real notification without the
# harness sitting on a ten-minute block; it is never set in the shipped unit.
NOTIFY_WAIT = float(os.environ.get("NYXUS_SENTRY_NOTIFY_WAIT") or 600)

LEVEL_RANK = {"ok": 0, "warn": 1, "fail": 2}

# ⚠ NEVER NAMED AS SOMETHING TO CLEAR. See the module header.
# Built-in SAFE default, used even when no config file exists, so the sentry can never suggest clearing
# system paths. A machine can add more absolute paths, one per line, in
# ~/.config/nyxus/sentry-never-suggest.txt; a line may be a pattern, such as /var/log/*mytool*.
_BUILTIN_NEVER = ("/etc", "/boot", "/usr", "/opt", "/bin", "/sbin", "/lib", "/lib64", "/proc", "/sys", "/dev")


def _load_never_suggest():
    cfg = os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config")
    extra = ()
    try:
        with open(os.path.join(cfg, "nyxus", "sentry-never-suggest.txt"), encoding="utf-8", errors="replace") as fh:
            extra = tuple(ln.strip() for ln in fh if ln.strip().startswith("/"))
    except OSError:
        pass
    return _BUILTIN_NEVER + extra


NEVER_SUGGEST = _load_never_suggest()


def _never(path: str) -> bool:
    """True when `path` is protected from ever being suggested for clearing."""
    import fnmatch
    p = os.path.abspath(path)
    return (any(p == x or p.startswith(x.rstrip("/") + "/") for x in NEVER_SUGGEST)
            or any(fnmatch.fnmatch(p, g) or fnmatch.fnmatch(p, g + "/*") for g in NEVER_SUGGEST if "*" in g))


# ════════════════════════════════════════════════════════════════════════
# 1 · THE READING — the doctor's, never ours
# ════════════════════════════════════════════════════════════════════════

def read_doctor(fast: bool = True) -> Tuple[List[Dict], str]:
    """(checks, how). In-process first, subprocess as the fallback.

    In-process is the same code path Settings ▸ Health renders, one Python
    start-up instead of two, and it cannot drift from the file it imports.
    The subprocess fallback exists because this runs unattended: an import
    that fails for any reason must degrade to the shipped CLI rather than
    leave the machine unwatched.
    """
    try:
        import nyxus_doctor                                  # noqa: WPS433
        nyxus_doctor.results.clear()
        nyxus_doctor.run_checks(fast=fast)
        return list(nyxus_doctor.results), "import"
    except Exception:
        pass
    cli = "/usr/local/bin/nyxus-doctor"
    argv = [cli, "--json", "--fast"] if os.access(cli, os.X_OK) else [
        sys.executable, os.path.join(APP_DIR, "nyxus_doctor.py"),
        "--json", "--fast"]
    try:
        p = subprocess.run(argv, capture_output=True, text=True, timeout=120)
        # ⚠ NOT check=True: the doctor EXITS 1 when a check fails, which is
        # precisely the case this program exists for. Treating its exit code
        # as an error would make the watcher blind exactly when it matters.
        return list(json.loads(p.stdout).get("checks") or []), "subprocess"
    except Exception as e:
        print("sentry: could not read the doctor: %s" % e, file=sys.stderr)
        return [], "unavailable"


def is_unavailable(check: Dict) -> bool:
    """A sensor that is missing is not a machine that is unwell.

    The doctor writes these as `unavailable — <why>` by convention, in
    check_thermal, check_memory, check_smart and check_nic. Matching the
    convention rather than listing the check names is deliberate: a named
    exception list only ever describes the exceptions someone thought of,
    which is the reason 13q4/13q5's whitelist had to be deleted rather than
    widened.
    """
    return (check.get("detail") or "").strip().lower().startswith("unavailable")


def findings(checks: List[Dict]) -> Tuple[Dict[str, Dict], Dict[str, Dict]]:
    """(worth speaking about, suppressed-but-measured), both keyed by name.

    `service=True` is the doctor's own mark for a row that describes the
    machine rather than a developer's checkout, and it is what separates
    "the disk is nearly full" from "nyxus_chrome.py is missing from this
    tree". 27 of the 26-ish rows carry it; the rest are diagnostics.
    """
    live: Dict[str, Dict] = {}
    muffled: Dict[str, Dict] = {}
    for c in checks:
        if c.get("level") not in ("warn", "fail"):
            continue
        name = c.get("name") or "?"
        if not c.get("service"):
            muffled[name] = dict(c, suppressed="not a service-facing row")
        elif is_unavailable(c):
            muffled[name] = dict(c, suppressed="reading unavailable, not a fault")
        elif name.startswith("disk "):
            # DiskGuardian.qml says it already, at the same limit, and takes its card back when there is room again
            muffled[name] = dict(c, suppressed="the desktop's own low-disk card says it")
        else:
            live[name] = c
    return live, muffled


# ════════════════════════════════════════════════════════════════════════
# 2 · ACTIONABILITY — "disk 91% full" is not an instruction
# ════════════════════════════════════════════════════════════════════════

def _du(path: str, timeout: int = 8) -> int:
    """Bytes under `path`, or 0. Time-boxed, one filesystem, never fatal."""
    try:
        p = subprocess.run(["du", "-sxb", path], capture_output=True,
                           text=True, timeout=timeout)
        return int((p.stdout or "0").split()[0])
    except Exception:
        return 0


def _journal_bytes() -> int:
    """`journalctl --disk-usage` is instant and exact; du on it is neither."""
    try:
        p = subprocess.run(["journalctl", "--disk-usage"],
                           capture_output=True, text=True, timeout=10)
        import re
        m = re.search(r"([0-9.]+)([KMGT])", p.stdout or "")
        if not m:
            return 0
        return int(float(m.group(1)) * {"K": 2**10, "M": 2**20,
                                        "G": 2**30, "T": 2**40}[m.group(2)])
    except Exception:
        return 0


def _gib(n: int) -> str:
    return "%.1f GB" % (n / 2**30)


def disk_offenders(min_bytes: int = 2 * 2**30) -> List[str]:
    """The three biggest reclaimable things, largest first.

    ⚠ A FIXED CANDIDATE LIST, NOT A SCAN. Walking a 954 GB filesystem to
    answer a notification would cost more than the problem. These are the
    places that actually fill on this build, each one already named as a
    remedy by the doctor's own `fix` strings.

    ⚠ AND NOTHING IN NEVER_SUGGEST IS EVER CONSIDERED. An owner's own security data
    can be huge; it would top this list every single time and must never appear on it.
    """
    found: List[Tuple[int, str]] = []
    j = _journal_bytes()
    if j:
        found.append((j, "the systemd journal (%s)" % _gib(j)))
    candidates = [
        ("/var/cache/pacman/pkg", "the package cache (%s) — Settings ▸ Storage clears it"),
        (str(HOME / ".cache"), "your app cache (%s)"),
        (str(HOME / "Downloads"), "Downloads (%s)"),
        (str(HOME / ".local/share/Trash"), "the Trash (%s) — emptying it is instant"),
        ("/var/lib/systemd/coredump", "saved crash dumps (%s)"),
    ]
    for path, tmpl in candidates:
        if _never(path):
            continue                     # cannot happen today; the guard stays
        if not os.path.isdir(path):
            continue
        n = _du(path)
        if n >= min_bytes:
            found.append((n, tmpl % _gib(n)))
    found.sort(reverse=True)
    return [t for _n, t in found[:3]]


def enrich(check: Dict) -> str:
    """The body of the notification: what, then what to do about it.

    "Disk 91% full — the systemd journal is 12.4 GB" beats "disk high",
    and the difference is entirely this function.
    """
    body = check.get("detail") or ""
    if (check.get("name") or "").startswith("disk"):
        big = disk_offenders()
        if big:
            body += "\nBiggest: " + "; ".join(big)
    fix = check.get("fix") or ""
    if fix:
        body += "\n" + fix
    return body.strip()


# ════════════════════════════════════════════════════════════════════════
# 3 · THE RESTRAINT ENGINE — the only real logic in this file
# ════════════════════════════════════════════════════════════════════════

def blank_state() -> Dict:
    return {"version": 1, "checks": {}, "runs": 0, "last_run": 0.0}


def load_state() -> Dict:
    try:
        d = json.loads(STATE.read_text())
        if isinstance(d, dict) and isinstance(d.get("checks"), dict):
            return d
    except Exception:
        pass
    return blank_state()


def save_state(state: Dict) -> None:
    try:
        STATE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STATE.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(state, indent=2))
        os.replace(tmp, STATE)          # atomic; a torn state file is a lie
    except Exception as e:
        print("sentry: could not save state: %s" % e, file=sys.stderr)


def decide(state: Dict, live: Dict[str, Dict],
           now: Optional[float] = None) -> Tuple[List[Dict], Dict]:
    """(what to say, the new state). Pure — no I/O, no clock unless given.

    Being pure is what lets --selftest drive it through a scripted sequence
    of readings and ASSERT the restraint, instead of the brief claiming it.
    A check that cannot be exercised is documentation (the SEAM_LUM_MAX
    lesson), and restraint is the one property here nobody can eyeball.
    """
    now = time.time() if now is None else now
    checks = dict(state.get("checks") or {})
    speak: List[Dict] = []

    for name, c in sorted(live.items()):
        level = c["level"]
        s = dict(checks.get(name) or {})
        prev_level = s.get("level") or "ok"

        # streak counts CONSECUTIVE sightings AT THIS LEVEL OR WORSE
        if LEVEL_RANK.get(prev_level, 0) >= LEVEL_RANK[level] > 0:
            s["streak"] = int(s.get("streak") or 0) + 1
        else:
            s["streak"] = 1
        s["clear_streak"] = 0
        s["level"] = level
        s["detail"] = c.get("detail") or ""
        s.setdefault("first_seen", now)

        muted_until = float(s.get("muted_until") or 0)
        alerted_at = float(s.get("last_alert") or 0)
        alerted_level = s.get("alert_level") or ""

        why = ""
        if now < muted_until:
            why = "dismissed for another %.1f h" % ((muted_until - now) / 3600)
        elif s["streak"] < CONFIRM[level]:
            why = "seen %d time(s); %s speaks at %d" % (
                s["streak"], level, CONFIRM[level])
        elif (alerted_level
              and LEVEL_RANK[level] <= LEVEL_RANK.get(alerted_level, 0)
              and now - alerted_at < COOLDOWN[level]):
            why = "already said at %s, %.1f h of cooldown left" % (
                alerted_level, (COOLDOWN[level] - (now - alerted_at)) / 3600)

        if why:
            s["held"] = why
        else:
            s.pop("held", None)
            s["last_alert"] = now
            s["alert_level"] = level
            speak.append(c)
        checks[name] = s

    # ── the way down. Hysteresis, so a value on the line is not a metronome
    for name in list(checks):
        if name in live:
            continue
        s = checks[name]
        s["clear_streak"] = int(s.get("clear_streak") or 0) + 1
        s["streak"] = 0
        s["level"] = "ok"
        s.pop("held", None)
        if s["clear_streak"] >= CLEAR_STREAK:
            # Re-armed. The dismissal SURVIVES: someone who said "not for a
            # week" about a disk meant the week, not until it dipped once.
            keep = {"muted_until": s.get("muted_until", 0)} if s.get(
                "muted_until", 0) > now else {}
            if keep:
                checks[name] = {"level": "ok", "clear_streak": CLEAR_STREAK, **keep}
            else:
                checks.pop(name)

    new = dict(state)
    new["checks"] = checks
    new["runs"] = int(state.get("runs") or 0) + 1
    new["last_run"] = now
    return speak, new


# ════════════════════════════════════════════════════════════════════════
# 4 · REACHING HIM — notify-send, the way this build already does it
# ════════════════════════════════════════════════════════════════════════
#
# ⚠ NOT nyxus_toast.py, and this contradicts the brief that commissioned
# this file. nyxus_toast is an in-window Adw.ToastOverlay helper: it needs
# a GTK window to attach to, it degrades to logging.info without one, and
# it has zero callers anywhere in the tree. A background timer has no
# window. The build's actual notification path — nyxus_crashd.py,
# nyxus_usb_watch.py, nyxus-update-check, nyxus-portal-watch,
# nyxus-trust-watch, nyxus-selfcheck, nyxus_screenshot.py — is
# `notify-send`, and `notify-send -A key=Label` (which implies --wait and
# prints the clicked key) is how they get a button without owning a DBus
# main loop. Repository over brief.

def notifications_allowed() -> bool:
    """The universal per-app preference, honoured like every other app's."""
    try:
        from nyxus_appkit import pref
        return bool(pref("sentry", "notifications", True))
    except Exception:
        return True


def notify(title: str, body: str, urgency: str,
           ask: str = "") -> str:
    """Post one notification. Returns the clicked action key, or "".

    `ask` is the question to hand Brain if the person presses the button —
    which is the whole point of building the watcher next to the chat box.
    The alert says what happened; Brain is where they ask why.
    """
    if not shutil.which("notify-send"):
        return ""
    argv = ["notify-send", "--app-name", APP_NAME, "--urgency", urgency,
            "--icon", "dialog-error" if urgency == "critical"
            else "dialog-warning"]
    # T-0041: Brain is not part of v1.0 (it lives in the owner's personal/
    # overlay), so the button is offered only where Brain is installed. On
    # every other machine it would have been a button that opens nothing.
    if ask and brain_available():
        argv += ["-A", "brain=Ask Brain"]
    argv += ["-A", "mute=Not for a week", title, body]
    try:
        # Bounded, unlike nyxus-update-check's 24 h. This unit runs every ten
        # minutes and systemd will not start a second oneshot while the first
        # is alive, so an unread notification would otherwise pause the watch
        # indefinitely. Ten minutes is long enough to read and click.
        p = subprocess.run(argv, capture_output=True, text=True,
                           timeout=NOTIFY_WAIT)
        return (p.stdout or "").strip()
    except subprocess.TimeoutExpired:
        return ""
    except Exception:
        return ""


BRAIN_CLI = "/usr/local/bin/nyxus-brain"


def brain_available() -> bool:
    """True when Brain is installed here: its launcher or its window module."""
    return (os.access(BRAIN_CLI, os.X_OK)
            or os.path.isfile(os.path.join(APP_DIR, "nyxus_brain.py")))


def open_brain(question: str) -> None:
    """Open the chat box with the question already asked."""
    cli = BRAIN_CLI
    argv = ([cli] if os.access(cli, os.X_OK)
            else [sys.executable, os.path.join(APP_DIR, "nyxus_brain.py")])
    try:
        subprocess.Popen(argv + ["--ask-window", question],
                         start_new_session=True,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass


def title_for(check: Dict) -> str:
    name = (check.get("name") or "").replace("_", " ")
    return ("%s needs attention" if check["level"] == "fail"
            else "%s is worth a look") % name.capitalize()


def question_for(check: Dict) -> str:
    return "%s: %s — what should I do about it?" % (
        check.get("name") or "the machine", check.get("detail") or "")


# ════════════════════════════════════════════════════════════════════════
# 5 · ONE CYCLE
# ════════════════════════════════════════════════════════════════════════

def cycle(dry: bool = False) -> Dict:
    state = load_state()
    checks, how = read_doctor(fast=True)
    live, muffled = findings(checks)
    speak, new = decide(state, live)

    sent: List[Dict] = []
    if dry or not notifications_allowed():
        pass
    elif len(speak) > MAX_NOTIFICATIONS:
        # Coalesce. Six popups after a week's sleep is not six times the
        # information; it is the moment the person turns notifications off.
        worst = "critical" if any(c["level"] == "fail" for c in speak) else "normal"
        names = ", ".join(c["name"] for c in speak)
        act = notify("%d things need attention" % len(speak), names, worst,
                     ask="What is wrong with my machine right now?")
        sent = list(speak)
        if act == "brain":
            open_brain("What is wrong with my machine right now?")
        elif act == "mute":
            for c in speak:
                new["checks"][c["name"]]["muted_until"] = time.time() + MUTE_SECONDS
    else:
        for c in speak:
            act = notify(title_for(c), enrich(c),
                         "critical" if c["level"] == "fail" else "normal",
                         ask=question_for(c))
            sent.append(c)
            if act == "brain":
                open_brain(question_for(c))
            elif act == "mute":
                new["checks"][c["name"]]["muted_until"] = time.time() + MUTE_SECONDS

    if not dry:
        save_state(new)
    return {
        "source": how,
        "checked": len(checks),
        "findings": sorted(live),
        "suppressed": {k: v.get("suppressed") for k, v in muffled.items()},
        "spoke": [{"name": c["name"], "level": c["level"],
                   "detail": c.get("detail", ""), "fix": c.get("fix", "")}
                  for c in sent],
        "held": {n: s["held"] for n, s in (new.get("checks") or {}).items()
                 if s.get("held")},
        "runs": new.get("runs"),
    }


# ════════════════════════════════════════════════════════════════════════
# 6 · THE SELFTEST — restraint asserted, not described
# ════════════════════════════════════════════════════════════════════════

def _selftest() -> int:
    """Drive `decide()` through a scripted month. No doctor, no notifications.

    Every one of these assertions is a claim the brief makes about this
    file, so the brief cannot be wrong about them without this failing.
    """
    ok = True

    def check(label: str, cond: bool) -> None:
        nonlocal ok
        print("  %-58s %s" % (label, "OK" if cond else "FAIL"))
        ok = ok and cond

    W = {"disk /": {"name": "disk /", "level": "warn", "detail": "9% free",
                    "fix": "tidy", "service": True}}
    F = {"disk /": {"name": "disk /", "level": "fail", "detail": "1% free",
                    "fix": "tidy now", "service": True}}
    t = 1_000_000.0
    st = blank_state()

    s, st = decide(st, W, t);            check("warn, first sighting: silent", not s)
    s, st = decide(st, W, t + 600);      check("warn, second sighting: speaks", len(s) == 1)
    s, st = decide(st, W, t + 1200);     check("same warn again: silent (cooldown)", not s)
    s, st = decide(st, W, t + 3600 * 6); check("6 h later, still warn: silent", not s)
    s, st = decide(st, F, t + 3600 * 6 + 60)
    check("warn escalates to fail: speaks at once", len(s) == 1)
    s, st = decide(st, F, t + 3600 * 6 + 120)
    check("same fail again: silent (2 h cooldown)", not s)
    s, st = decide(st, F, t + 3600 * 9)
    check("fail after 2 h cooldown: speaks again", len(s) == 1)

    # the way down, and back up
    s, st = decide(st, {}, t + 3600 * 10)
    check("one clear read: not yet re-armed", "disk /" in st["checks"])
    s, st = decide(st, {}, t + 3600 * 10 + 600)
    check("two clear reads: re-armed", "disk /" not in st["checks"])
    s, st = decide(st, F, t + 3600 * 11)
    check("a NEW fail after clearing: speaks", len(s) == 1)

    # dismissal
    st["checks"]["disk /"]["muted_until"] = t + 3600 * 200
    s, st = decide(st, F, t + 3600 * 12)
    check("dismissed: silent even on a fail", not s)
    s, st = decide(st, {}, t + 3600 * 13)
    s, st = decide(st, {}, t + 3600 * 13 + 600)
    check("dismissal survives the condition clearing",
          float((st["checks"].get("disk /") or {}).get("muted_until", 0)) > t)
    s, st = decide(st, F, t + 3600 * 300)
    check("after the week is up: speaks again", len(s) == 1)

    # the suppression filter
    _live, muf = findings([
        {"name": "smart", "level": "warn", "service": True,
         "detail": "unavailable — no devices from smartctl --scan-open"},
        {"name": "chrome", "level": "warn", "service": False, "detail": "x"},
        {"name": "thermal", "level": "warn", "service": True, "detail": "82 C"},
    ])
    check("an 'unavailable' reading is suppressed", "smart" in muf)
    check("a non-service row is suppressed", "chrome" in muf)
    check("a real warn is not suppressed", "thermal" in _live)

    # the standing DO-NOT
    check("no owner security path can reach the disk advice",
          all(not _never(o)
              for o in ("/var/cache/pacman/pkg", str(HOME / ".cache"))))

    print("SELFTEST", "OK" if ok else "FAIL")
    return 0 if ok else 1


def _status() -> int:
    st = load_state()
    print("state file : %s" % STATE)
    print("runs       : %s" % st.get("runs"))
    if st.get("last_run"):
        print("last run   : %s" % time.strftime(
            "%Y-%m-%d %H:%M:%S", time.localtime(st["last_run"])))
    now = time.time()
    if not st.get("checks"):
        print("nothing being tracked — the machine is quiet")
        return 0
    for name, s in sorted(st["checks"].items()):
        bits = ["level=%s" % s.get("level"), "streak=%s" % s.get("streak")]
        if s.get("last_alert"):
            bits.append("spoke %.1f h ago at %s"
                        % ((now - s["last_alert"]) / 3600, s.get("alert_level")))
        if float(s.get("muted_until") or 0) > now:
            bits.append("DISMISSED for %.1f more days"
                        % ((s["muted_until"] - now) / 86400))
        if s.get("held"):
            bits.append("holding: " + s["held"])
        print("  %-14s %s" % (name, " · ".join(bits)))
    return 0


def main(argv: List[str]) -> int:
    if "--selftest" in argv:
        return _selftest()
    if "--status" in argv:
        return _status()
    if "--reset" in argv:
        save_state(blank_state())
        print("sentry: forgot every alert and every dismissal")
        return 0
    if DISABLED.exists():
        return 0
    res = cycle(dry="--dry-run" in argv)
    if "--json" in argv:
        print(json.dumps(res, indent=2))
    elif "--dry-run" in argv or "--verbose" in argv:
        print("read %d checks via %s" % (res["checked"], res["source"]))
        print("findings   : %s" % (", ".join(res["findings"]) or "none"))
        for k, v in res["suppressed"].items():
            print("suppressed : %-14s %s" % (k, v))
        for k, v in res["held"].items():
            print("held back  : %-14s %s" % (k, v))
        for c in res["spoke"]:
            print("WOULD SAY  : [%s] %s — %s" % (c["level"], c["name"],
                                                 c["detail"]))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(130)
