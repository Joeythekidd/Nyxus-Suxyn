#!/usr/bin/env python3
"""
NYXUS Crash Watcher — daemon that follows systemd-coredump events and
fires a notification when an app crashes.

How it works:
    journalctl -f --identifier=systemd-coredump --output=json
    → on each new MESSAGE_ID 'fc2e22bc6ee647b6b90729ab34a250b1', parse
      the COREDUMP_* fields, write a digest to ~/.cache/nyxus/crashes/,
      and call notify-send with two actions:
          • View report  →  spawns nyxus-crash-report
          • Dismiss      →  no-op

Disabled via Settings → Privacy → "Crash reports" toggle, which writes
~/.config/nyxus/crashd.disabled — the daemon checks for that file every
loop and exits cleanly when it appears.

Logs to ~/.cache/nyxus/crashd.log.
Wired as a user systemd unit: nyxus-crashd.service
"""
from __future__ import annotations

import json
import logging
import logging.handlers
import os
import select
import shutil
import signal
import subprocess
import threading
import sys
import time
from pathlib import Path

HOME = Path(os.path.expanduser("~"))
CACHE_DIR = HOME / ".cache" / "nyxus"
CACHE_DIR.mkdir(parents=True, exist_ok=True)
CRASH_DIR = CACHE_DIR / "crashes"
CRASH_DIR.mkdir(parents=True, exist_ok=True)
LOG_FILE = CACHE_DIR / "crashd.log"
DISABLE_FLAG = HOME / ".config" / "nyxus" / "crashd.disabled"

log = logging.getLogger("nyxus_crashd")
log.setLevel(logging.INFO)
_h = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=512_000,
                                          backupCount=3)
_h.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
log.addHandler(_h)

COREDUMP_MSG_ID = "fc2e22bc6ee647b6b90729ab34a250b1"


# 2026-12-02: crashes of AGENT TEST processes (nested Hyprland, fence shells,
# harness apps) must not toast the owner's real screen. Anything whose command
# line, working directory or executable is under ~/.nyxus/agent-state/ is logged
# quietly and gets a digest, but no notification.
AGENT_ROOT = str(HOME / ".nyxus" / "agent-state")
# 2026-12-19 (F-D5-08, T-0050): the same holds for the two other places agent work runs from. Every ticket is
# built in a worktree under ~/.nyxus/worktrees/, and an agent session keeps its scratch files under
# /tmp/claude-<uid>/. A test compositor started on a worktree file died three times on 2026-12-19 and one of
# them put "… crashed" on the owner's desktop; a nested Hyprland run from a session scratch folder did the
# same that night. Both are logged and digested like any crash, without the notification.
AGENT_ROOTS = (AGENT_ROOT, "~/.nyxus/agent-state",
               str(HOME / ".nyxus" / "worktrees"), "~/.nyxus/worktrees",
               "/tmp/claude-%d/" % os.getuid())


def _is_agent_test(payload: dict) -> bool:
    """True when the crashed process belongs to agent work (agent-state, a ticket worktree, session scratch)."""
    hay = []
    for k in ("COREDUMP_CMDLINE", "COREDUMP_CWD", "COREDUMP_EXE",
              "COREDUMP_ROOT"):
        v = payload.get(k)
        if isinstance(v, list):  # journald encodes non-UTF8 as a byte array
            try:
                v = bytes(v).decode("utf-8", "replace")
            except Exception:
                v = ""
        if v:
            hay.append(str(v))
    for root in AGENT_ROOTS:
        for h in hay:
            if root in h:
                return True
    # 2026-12-05: sealed fence/test shells run inside the agents' bwrap sandbox, which hides
    # the agent-state path (cwd = HOME, cmdline = /usr/bin/quickshell). systemd-coredump records
    # the sandbox in COREDUMP_CONTAINER_CMDLINE. The agents' sandbox cuts network, PID and
    # hostname together; Flatpak apps (also bwrap) never cut all three, so they still toast.
    c = payload.get("COREDUMP_CONTAINER_CMDLINE") or ""
    if isinstance(c, list):
        try:
            c = bytes(c).decode("utf-8", "replace")
        except Exception:
            c = ""
    c = str(c)
    if c.startswith("bwrap") and all(f in c for f in ("--unshare-net", "--unshare-pid", "--unshare-uts")):
        return True
    return False


def have(cmd: str) -> str | None:
    return shutil.which(cmd)


def _crash_time(digest_path: Path) -> str:
    """The time the crash happened, as the user reads a clock ("1:32 AM")."""
    try:
        ts = json.loads(digest_path.read_text()).get("timestamp")
        t = time.localtime(int(ts) / 1e6) if ts else time.localtime()
    except Exception:
        t = time.localtime()
    return time.strftime("%I:%M %p", t).lstrip("0")


# 2026-11-18 tuning (see ~/system-audit-2026-11-18/opt-nyxus.md P3)
NOTIFY_WAIT_S = 600          # was 12 h per waiting notify-send
NOTIFY_DEDUPE_S = 60
_LAST_NOTIFY: dict = {}
_NOTIFY_SLOTS = threading.BoundedSemaphore(4)


def _notify(comm: str, pid: str, digest_path: Path) -> None:
    """Notify, then WAIT for the click and act on it.

    2026-11-13: this used to Popen notify-send and walk away, so "View report"
    and a click on the card both did nothing — notify-send prints the chosen
    action on stdout and nobody was reading it. Each notification now gets a
    small thread that reads it. `default` is the freedesktop name for "the
    user clicked the notification itself"; `view` is the button. Both open
    the report (nyxus-crash-view). The crash TIME is in the text because a
    queued notification can reach the screen long after the crash."""
    if not have("notify-send"):
        return
    # 2026-11-18: one card per program per minute (a crash storm made 15
    # cards ~2 s apart), and at most a few waiting notify-send processes.
    now = time.monotonic()
    key = comm or "?"
    if now - _LAST_NOTIFY.get(key, -1e9) < NOTIFY_DEDUPE_S:
        log.info("suppressed duplicate notification for %s pid=%s", comm, pid)
        return
    _LAST_NOTIFY[key] = now
    if not _NOTIFY_SLOTS.acquire(blocking=False):
        log.info("too many open crash notifications; skipped %s pid=%s", comm, pid)
        return
    when = _crash_time(digest_path)
    viewer = have("nyxus-crash-view") or os.path.expanduser("~/.local/bin/nyxus-crash-view")

    def _run() -> None:
        try:
            out = subprocess.run([
                "notify-send",
                "--app-name=NYXUS",
                "--icon=dialog-error",
                "--urgency=critical",
                "--action=default=View report",
                "--action=view=View report",
                "--action=dismiss=Dismiss",
                f"{comm or 'A program'} crashed",
                f"Crashed at {when} · PID {pid}. Click to open the crash report.",
            ], capture_output=True, text=True, timeout=NOTIFY_WAIT_S).stdout.strip()
            if out in ("default", "view"):
                subprocess.Popen([viewer, str(digest_path)], start_new_session=True,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                log.info("opened report for %s pid=%s", comm, pid)
        except subprocess.TimeoutExpired:
            log.info("crash notification for %s pid=%s not clicked within %ds",
                     comm, pid, NOTIFY_WAIT_S)
        except Exception as e:
            log.warning("notify failed: %s", e)
        finally:
            _NOTIFY_SLOTS.release()

    threading.Thread(target=_run, daemon=True).start()
    log.info("notified for %s pid=%s digest=%s", comm, pid, digest_path)


def _record(payload: dict) -> Path:
    """Persist a stripped digest of the coredump event for the reporter."""
    ts = time.strftime("%Y%m%d-%H%M%S")
    comm = payload.get("COREDUMP_COMM", "unknown")
    safe = "".join(c if c.isalnum() or c in "._-" else "_" for c in comm)
    out = CRASH_DIR / f"{ts}-{safe}.json"
    digest = {
        "timestamp": payload.get("__REALTIME_TIMESTAMP"),
        "comm":      payload.get("COREDUMP_COMM"),
        "exe":       payload.get("COREDUMP_EXE"),
        "pid":       payload.get("COREDUMP_PID"),
        "uid":       payload.get("COREDUMP_UID"),
        "signal":    payload.get("COREDUMP_SIGNAL_NAME")
                  or payload.get("COREDUMP_SIGNAL"),
        "cmdline":   payload.get("COREDUMP_CMDLINE"),
        "hostname":  payload.get("_HOSTNAME"),
        "boot_id":   payload.get("_BOOT_ID"),
        "message":   payload.get("MESSAGE"),
    }
    try:
        out.write_text(json.dumps(digest, indent=2))
    except Exception as e:
        log.error("write digest failed: %s", e)
    return out


def main() -> int:
    if not have("journalctl"):
        log.error("journalctl missing — cannot watch coredumps")
        return 2
    log.info("nyxus-crashd starting (pid=%d)", os.getpid())

    # Honor systemctl stop / SIGTERM cleanly so the user can disable us
    # without waiting for a coredump event to unblock the read loop.
    stop_requested = {"flag": False}
    def _on_signal(signum, _frame):
        log.info("signal %s received — exiting", signum)
        stop_requested["flag"] = True
    signal.signal(signal.SIGTERM, _on_signal)
    signal.signal(signal.SIGINT,  _on_signal)
    signal.signal(signal.SIGHUP,  _on_signal)

    proc = subprocess.Popen(
        ["journalctl", "-f", "--lines=0",
         "--identifier=systemd-coredump", "--output=json"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    assert proc.stdout is not None
    fd = proc.stdout.fileno()
    # 2026-11-18: raw os.read + our own line split. select() on the fd with a
    # buffered readline() left a second record stuck in Python's buffer until
    # journalctl wrote again.
    buf = b""
    rc = 0

    try:
        while not stop_requested["flag"]:
            # 2-second poll: even when journalctl is silent we wake up
            # often enough to honor the disable flag promptly.
            ready, _, _ = select.select([fd], [], [], 2.0)
            if DISABLE_FLAG.exists():
                log.info("disable flag present — exiting")
                break
            if not ready:
                if proc.poll() is not None:
                    if not stop_requested["flag"]:
                        # Non-zero so Restart=on-failure brings us back
                        # (it used to return 0 and stay dead).
                        log.warning("journalctl exited (rc=%s) — exiting 1 for restart",
                                    proc.returncode)
                        rc = 1
                    break
                continue
            chunk = os.read(fd, 65536)
            if not chunk:
                if not stop_requested["flag"]:
                    log.warning("journalctl closed its output — exiting 1 for restart")
                    rc = 1
                break
            buf += chunk
            *lines, buf = buf.split(b"\n")
            for raw in lines:
                raw = raw.strip()
                if not raw:
                    continue
                try:
                    payload = json.loads(raw)
                except (json.JSONDecodeError, UnicodeDecodeError):
                    continue
                mid = payload.get("MESSAGE_ID")
                if mid and str(mid).lower() == COREDUMP_MSG_ID:
                    digest = _record(payload)
                    if _is_agent_test(payload):
                        log.info("agent test crash (quiet, no toast): %s pid=%s digest=%s",
                                 payload.get("COREDUMP_COMM"),
                                 payload.get("COREDUMP_PID"), digest)
                        continue
                    _notify(
                        payload.get("COREDUMP_COMM", "Application"),
                        str(payload.get("COREDUMP_PID", "?")),
                        digest)
    finally:
        try: proc.terminate()
        except Exception: pass
        try: proc.wait(timeout=3)
        except Exception:
            try: proc.kill()
            except Exception: pass
    return rc


if __name__ == "__main__":
    sys.exit(main())
