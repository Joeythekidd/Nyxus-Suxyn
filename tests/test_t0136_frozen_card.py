#!/usr/bin/env python3
"""A frozen "shell stopped" card must not stop the supervisor restarting the shell.

The real supervisor runs with a stand-in shell, card and `qs`, its own runtime
folder and a plain socket for the compositor. The card here ignores SIGTERM, as
a hung one does.
"""
import os
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SUPERVISOR = REPO / "bin" / "nyxus-shell-supervisor"
FAILS = []


def check(cond, name):
    print(("ok    " if cond else "FAIL  ") + name)
    if not cond:
        FAILS.append(name)


def lines(path):
    try:
        return path.read_text().splitlines()
    except FileNotFoundError:
        return []


def wait_for(pred, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if pred():
            return True
        time.sleep(0.05)
    return pred()


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def script(path, body):
    path.write_text("#!/bin/bash\n" + body)
    path.chmod(0o755)


with tempfile.TemporaryDirectory(prefix="t36c-") as tmp:
    t = Path(tmp)
    for d in ("bin", "run", "cache", "state"):
        (t / d).mkdir(mode=0o700)
    sock = socket.socket(socket.AF_UNIX)
    here = os.getcwd()
    os.chdir(t / "run")            # a socket path has a short limit
    sock.bind("wayland-t36")
    os.chdir(here)
    script(t / "bin" / "qs", "exit 0\n")
    script(t / "bin" / "shell",
           f'echo $$ >> "{t}/starts"\n'
           f'[[ $(cat "{t}/mode") == crash ]] && {{ sleep 0.2; exit 139; }}\n'
           'exec sleep 60\n')
    script(t / "bin" / "card",
           f'trap "" TERM\necho $$ >> "{t}/cards"\nexec sleep 60\n')
    env = {
        "PATH": f"{t}/bin:/usr/bin:/bin", "HOME": str(t),
        "XDG_RUNTIME_DIR": str(t / "run"), "XDG_CACHE_HOME": str(t / "cache"),
        "XDG_STATE_HOME": str(t / "state"), "WAYLAND_DISPLAY": "wayland-t36",
        "NYXUS_TRANSLATOR_PLUGIN": "/nonexistent",
        "NYXUS_SHELL_FALLBACK": str(t / "bin" / "card"),
        "NYXUS_SHELL_BACKOFF_INITIAL": "1", "NYXUS_SHELL_BACKOFF_MAX": "2",
        "NYXUS_SHELL_FALLBACK_AFTER": "2", "NYXUS_SHELL_FALLBACK_HIDE_AFTER": "2",
        "NYXUS_SHELL_FALLBACK_KILL_AFTER": "1", "NYXUS_SHELL_HANG_SECS": "0",
    }
    log = t / "cache" / "nyxus" / "shell.log"
    (t / "mode").write_text("crash\n")
    sup = subprocess.Popen(["bash", str(SUPERVISOR), str(t / "bin" / "shell")], env=env,
                           start_new_session=True)
    try:
        check(wait_for(lambda: lines(t / "cards"), 15), "two quick crashes raise the card")
        (t / "mode").write_text("live\n")
        n = len(lines(t / "starts"))
        check(wait_for(lambda: len(lines(t / "starts")) > n, 10), "the next shell starts and stays up")
        card = int((lines(t / "cards") or ["0"])[-1])
        check(card and wait_for(lambda: not alive(card), 8),
              "a card that ignores SIGTERM is killed once the shell is healthy")
        n = len(lines(t / "starts"))
        os.kill(int(lines(t / "starts")[-1]), signal.SIGKILL)
        check(wait_for(lambda: len(lines(t / "starts")) > n, 8),
              "the shell is restarted when it crashes after that")

        # leaving with a frozen card up: the supervisor still ends, and takes it along
        (t / "mode").write_text("crash\n")
        had = len(lines(t / "cards"))
        os.kill(int(lines(t / "starts")[-1]), signal.SIGKILL)
        check(wait_for(lambda: len(lines(t / "cards")) > had, 20), "a new crash loop raises a card again")
        card = int((lines(t / "cards") or ["0"])[-1])
        sup.terminate()
        try:
            sup.wait(timeout=8)
        except subprocess.TimeoutExpired:
            pass
        check(sup.poll() is not None, "the supervisor exits although the card ignores SIGTERM")
        check(card and wait_for(lambda: not alive(card), 3), "no frozen card is left behind")
    finally:
        # everything started here is in the supervisor's own process group
        try:
            os.killpg(sup.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        sup.wait()
        sock.close()
    if FAILS and log.exists():
        print(log.read_text()[-2000:])

print("PASS" if not FAILS else f"{len(FAILS)} FAILED")
sys.exit(1 if FAILS else 0)
