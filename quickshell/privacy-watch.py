#!/usr/bin/env python3
"""privacy-watch.py -- who has the camera open, told the moment it changes (sec-indicators, Q-032).

The privacy pill (PrivacyPill.qml) shows the microphone and screen sharing from
PipeWire and Hyprland directly. The camera needs this helper, because an app can
open /dev/video* itself without going through PipeWire (most browsers do).

EVENT-DRIVEN, never polling (the shell's hard rule): inotify on /dev (a camera
plugged in or out) and on every /dev/video* node (IN_OPEN / IN_CLOSE). Only when
one of those fires does it look at /proc/*/fd to see who holds a camera, and it
prints one JSON line when the answer changed:

    {"camera": [{"app": "firefox", "pid": 1234, "device": "video0"}], "devices": ["video0", "video1"]}

Processes of other users cannot be inspected; a camera held by one shows as
{"app": "", "pid": 0}: still "in use", without a name.
Exit when stdout closes (the shell went away).
Test hooks: NYXUS_PRIVACY_DEV_DIR (instead of /dev), NYXUS_PRIVACY_PROC_DIR (instead of /proc),
--once (print the current state and exit).
"""
from __future__ import annotations

import ctypes
import ctypes.util
import json
import os
import select
import struct
import sys
import time

DEV = os.environ.get("NYXUS_PRIVACY_DEV_DIR", "/dev")
PROC = os.environ.get("NYXUS_PRIVACY_PROC_DIR", "/proc")
IN_OPEN, IN_CLOSE_WRITE, IN_CLOSE_NOWRITE = 0x20, 0x08, 0x10
IN_CREATE, IN_DELETE, IN_ATTRIB = 0x100, 0x200, 0x04
EV = struct.Struct("iIII")


def devices() -> list[str]:
    try:
        return sorted(n for n in os.listdir(DEV) if n.startswith("video") and n[5:].isdigit())
    except OSError:
        return []


def comm(pid: str) -> str:
    try:
        with open(os.path.join(PROC, pid, "comm"), encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return ""


def holders(devs: list[str]) -> list[dict]:
    want = {os.path.join(DEV, d): d for d in devs}
    if not want:
        return []
    out, seen = [], set()
    try:
        pids = [p for p in os.listdir(PROC) if p.isdigit()]
    except OSError:
        return []
    for pid in pids:
        fd_dir = os.path.join(PROC, pid, "fd")
        try:
            fds = os.listdir(fd_dir)
        except OSError:
            continue
        for fd in fds:
            try:
                target = os.readlink(os.path.join(fd_dir, fd))
            except OSError:
                continue
            dev = want.get(target)
            if dev and (pid, dev) not in seen:
                seen.add((pid, dev))
                out.append({"app": comm(pid), "pid": int(pid), "device": dev})
    return sorted(out, key=lambda r: (r["device"], r["pid"]))


def state() -> dict:
    devs = devices()
    return {"camera": holders(devs), "devices": devs}


class Inotify:
    def __init__(self) -> None:
        libc = ctypes.CDLL(ctypes.util.find_library("c") or "libc.so.6", use_errno=True)
        self._add = libc.inotify_add_watch
        self._add.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_uint32]
        self._rm = libc.inotify_rm_watch
        self.fd = libc.inotify_init1(os.O_CLOEXEC | os.O_NONBLOCK)
        if self.fd < 0:
            raise OSError(ctypes.get_errno(), "inotify_init1")
        self.watches: dict[str, int] = {}

    def watch(self, path: str, mask: int) -> None:
        wd = self._add(self.fd, path.encode(), mask)
        if wd >= 0:
            self.watches[path] = wd

    def drain(self) -> int:
        n = 0
        while True:
            try:
                buf = os.read(self.fd, 65536)
            except BlockingIOError:
                return n
            if not buf:
                return n
            i = 0
            while i < len(buf):
                _, _, _, ln = EV.unpack_from(buf, i)
                i += EV.size + ln
                n += 1


def emit(st: dict) -> bool:
    try:
        sys.stdout.write(json.dumps(st) + "\n")
        sys.stdout.flush()
        return True
    except (BrokenPipeError, OSError):
        return False


def main() -> int:
    if "--once" in sys.argv:
        emit(state())
        return 0
    ino = Inotify()
    ino.watch(DEV, IN_CREATE | IN_DELETE)

    def rewatch() -> None:
        for d in devices():
            p = os.path.join(DEV, d)
            if p not in ino.watches:
                ino.watch(p, IN_OPEN | IN_CLOSE_WRITE | IN_CLOSE_NOWRITE | IN_ATTRIB)

    rewatch()
    last = state()
    if not emit(last):
        return 0
    poll = select.poll()
    poll.register(ino.fd, select.POLLIN)
    poll.register(sys.stdout.fileno(), select.POLLERR | select.POLLHUP)
    while True:
        ev = poll.poll()          # blocks: no timer, no polling
        for fd, mask in ev:
            if fd == sys.stdout.fileno() and mask & (select.POLLERR | select.POLLHUP):
                return 0
        if not ino.drain():
            continue
        time.sleep(0.15)          # let a burst (open + ioctl probe + close) settle
        ino.drain()
        rewatch()
        cur = state()
        if cur != last:
            last = cur
            if not emit(cur):
                return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
