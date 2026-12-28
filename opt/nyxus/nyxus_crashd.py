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
# 2026-12-25 (T-0249): and ~/.nyx-test, where scripts/run-tests.sh and the agents' sealed desktops run their copies.
AGENT_ROOTS = (AGENT_ROOT, "~/.nyxus/agent-state",
               str(HOME / ".nyxus" / "worktrees"), "~/.nyxus/worktrees",
               str(HOME / ".nyx-test"), "~/.nyx-test",
               "/tmp/claude-%d/" % os.getuid())


def _text(payload: dict, key: str) -> str:
    """One field of the record as text; journald gives what is not UTF-8 as a list of bytes."""
    v = payload.get(key)
    if isinstance(v, list):
        try:
            v = bytes(v).decode("utf-8", "replace")
        except Exception:
            v = ""
    return str(v or "")


def _env(payload: dict) -> dict:
    """The few variables that say where a program ran. The rest of its environment is not looked at."""
    pairs = (line.split("=", 1) for line in _text(payload, "COREDUMP_ENVIRON").split("\n") if "=" in line)
    return {k: v for k, v in pairs if k in ("HOME", "PWD", "TMPDIR", "XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "DISPLAY")}


def _is_agent_test(payload: dict) -> bool:
    """True when the crashed process belongs to agent work (agent-state, a ticket worktree, ~/.nyx-test, session scratch)."""
    hay = [_text(payload, k) for k in ("COREDUMP_CMDLINE", "COREDUMP_CWD", "COREDUMP_EXE", "COREDUMP_ROOT")]
    # a test's helper often names no such folder itself ("python3 -c …"); the home or runtime folder it was given does
    env = _env(payload)
    hay += [env[k] for k in ("HOME", "PWD", "TMPDIR", "XDG_RUNTIME_DIR") if k in env]
    for root in AGENT_ROOTS:
        for h in hay:
            if root in h:
                return True
    # 2026-12-05: sealed fence/test shells run inside the agents' bwrap sandbox, which hides
    # the agent-state path (cwd = HOME, cmdline = /usr/bin/quickshell). systemd-coredump records
    # the sandbox in COREDUMP_CONTAINER_CMDLINE. The agents' sandbox cuts network, PID and
    # hostname together; Flatpak apps (also bwrap) never cut all three, so they still toast.
    c = _text(payload, "COREDUMP_CONTAINER_CMDLINE")
    if c.startswith("bwrap") and all(f in c for f in ("--unshare-net", "--unshare-pid", "--unshare-uts")):
        return True
    return False


# 2026-12-25 (T-0249, the owner: "they dont go away either the notifications dont unless i click them"). Every crash
# was sent as critical, and a critical card waits for a click. Now only a crash that takes the desktop itself away
# from the person using it does:
#   Hyprland                the session: every window is gone with it
#   the desktop shell       qs with the desktop's own config: the bar, Start, the notices and the side panel
#   the lock screen         qs lock-shell.qml: the computer is locked with nothing to type the password into
# Everything else, the password prompt's helper, one app, a tool, the sound server, is an ordinary notice: it leaves
# the screen by itself and stays in the notification list with its report. A Hyprland inside a window, and a qs that
# shows some other file, are programs like any other.
def _hurts_desktop(payload: dict) -> bool:
    env = _env(payload)
    if env.get("HOME", str(HOME)) != str(HOME) or env.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()) != "/run/user/%d" % os.getuid():
        return False                                    # somebody's sandbox, not this session
    # the program itself, not a script or a thread of that name
    exe = os.path.basename(_text(payload, "COREDUMP_EXE").replace(" (deleted)", ""))
    if exe == "Hyprland":
        return not (env.get("WAYLAND_DISPLAY") or env.get("DISPLAY"))
    if exe not in ("quickshell", "qs"):
        return False
    words = _text(payload, "COREDUMP_CMDLINE").split()[1:]
    if any(w in ("ipc", "msg", "kill", "list", "log") for w in words):
        return False                                    # a question to the desktop, not the desktop
    shown = [words[i + 1] for i, w in enumerate(words[:-1]) if w in ("-p", "--path")]
    if not shown:
        return not any(w in ("-c", "--config", "-m", "--manifest") for w in words)     # plain `qs` is the desktop
    folder, name = os.path.split(os.path.normpath(shown[-1].replace("~", str(HOME), 1)))
    homes = (str(HOME / ".config" / "quickshell"), "/etc/xdg/quickshell", "/usr/share/nyxus/quickshell")     # nyxus-shell-path
    return os.path.join(folder, name) in homes or (folder in homes and name in ("shell.qml", "lock-shell.qml"))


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


# 2026-11-18 tuning (see ~/system-audit-2026-11-18/opt-nyxus.md P3): few waiting notify-send processes.
# 2026-12-25 (T-0249): a notice that is no longer on the screen is opened from the notification list, maybe hours
# later, and "View report" only works while its notify-send still listens. So it waits as long as the list keeps a
# notice (a day, Sys.qml notifMaxAgeMs); it ends by itself when the notice is cleared. What keeps them few is the
# number: when NOTIFY_WAITING are listening, the oldest is let go (its notice stays, its report is in Settings >
# Recovery). It used to be the NEW crash that was not told at all.
NOTIFY_WAIT_S = 24 * 3600
NOTIFY_WAITING = 6
NOTIFY_SETTLE_S = 10         # one that has only just started may not have shown its notice yet: it is not let go
NOTIFY_DEDUPE_S = 60
NOTIFY_RETRY_S = (2, 4, 8, 15, 30)      # nobody took it: after a crash of the desktop shell it is just starting again
_LAST_NOTIFY: dict = {}
_LISTENING: list = []
_LISTEN_LOCK = threading.Lock()


def _notify_send(argv: list) -> tuple:
    """Run one notify-send and wait for its answer → (exit code, answer). Let go by a later one: (0, "")."""
    proc = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    old = []
    with _LISTEN_LOCK:
        _LISTENING.append((time.monotonic(), proc))
        while len(_LISTENING) > NOTIFY_WAITING and time.monotonic() - _LISTENING[0][0] > NOTIFY_SETTLE_S:
            old.append(_LISTENING.pop(0)[1])
    for p in old:
        p.kill()            # not SIGTERM / SIGINT: on those notify-send may take its notice back
    try:
        out = proc.communicate(timeout=NOTIFY_WAIT_S)[0].strip()
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        raise
    finally:
        with _LISTEN_LOCK:
            _LISTENING[:] = [e for e in _LISTENING if e[1] is not proc]
    return (0 if proc.returncode < 0 else proc.returncode), out


def _notify(comm: str, pid: str, digest_path: Path, critical: bool = False) -> None:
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
    # cards ~2 s apart). T-0249: the desktop's own crash is told even when
    # another qs crashed a moment before.
    now = time.monotonic()
    key = (comm or "?", critical)
    if now - _LAST_NOTIFY.get(key, -1e9) < NOTIFY_DEDUPE_S:
        log.info("suppressed duplicate notification for %s pid=%s", comm, pid)
        return
    _LAST_NOTIFY[key] = now
    when = _crash_time(digest_path)
    viewer = have("nyxus-crash-view") or os.path.expanduser("~/.local/bin/nyxus-crash-view")

    def _run() -> None:
        try:
            argv = [
                "notify-send",
                "--app-name=NYXUS",
                "--icon=dialog-error",
                "--urgency=" + ("critical" if critical else "normal"),
                "--action=default=View report",
                "--action=view=View report",
                "--action=dismiss=Dismiss",
                f"{comm or 'A program'} crashed",
                f"Crashed at {when} · PID {pid}. Click to open the crash report.",
            ]
            for pause in NOTIFY_RETRY_S + (None,):
                rc, out = _notify_send(argv)
                if rc == 0 or pause is None:
                    break
                time.sleep(pause)
            if out in ("default", "view"):
                subprocess.Popen([viewer, str(digest_path)], start_new_session=True,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                log.info("opened report for %s pid=%s", comm, pid)
        except subprocess.TimeoutExpired:
            log.info("crash notification for %s pid=%s not clicked within %ds",
                     comm, pid, NOTIFY_WAIT_S)
        except Exception as e:
            log.warning("notify failed: %s", e)

    threading.Thread(target=_run, daemon=True).start()
    log.info("notified for %s pid=%s digest=%s%s", comm, pid, digest_path, " (critical)" if critical else "")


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
                        digest, _hurts_desktop(payload))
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
