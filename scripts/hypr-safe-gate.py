#!/usr/bin/env python3
"""hypr-safe-gate.py — mark the lines of a hyprland.conf that the Nyxus SAFE session leaves out.   Q-035

    hypr-safe-gate.py FILE [--check] [--write]

Each matched line is wrapped in a hyprlang env conditional, so it only runs when NYXUS_SAFE_MODE is NOT
set (nyxus-session-start exports it for the safe session, before Hyprland starts):

    # hyprlang if !NYXUS_SAFE_MODE
    exec-once = dex --autostart --environment Hyprland
    # hyprlang endif

Left out in safe mode: startup apps (dex XDG autostart, kdeconnect / nyxus-phone-link, easyeffects, the login sound, the
welcome, the tape resume) and the user's own additions (nyxus-user-binds / -rules, services, station,
and any `source =` outside conf.d's shipped nyxus-hyprland-* look files that the list below names).
The compositor, the shell supervisor, the polkit agent, hypridle, the cursor, the monitor and TV hardware
files (nyxus-monitors, nyxus-house-tv) and every look file stay.
Idempotent: a line that is already wrapped is left as it is. Default prints the result to stdout;
--write replaces FILE (temp + rename); --check exits 1 if FILE still has an unwrapped line.
"""
from __future__ import annotations

import os
import re
import sys

IF, END = "# hyprlang if !NYXUS_SAFE_MODE", "# hyprlang endif"
LEFT_OUT = [
    r"^exec-once\s*=.*\bkdeconnectd\b",
    r"^exec-once\s*=.*\bkdeconnect-indicator\b",
    r"^exec-once\s*=.*\bnyxus-phone-link start\b",            # Q-014: starts kdeconnectd + its tray icon
    r"^exec-once\s*=.*\beasyeffects\b",
    r"^exec-once\s*=.*nyxus-sound login",
    r"^exec-once\s*=.*\bdex --autostart\b",
    r"^exec-once\s*=.*nyxus-welcome",
    r"^exec-once\s*=.*nyxus-tape\"? --resume",
    r"^source\s*=.*/nyxus-user-binds\.conf\s*$",
    r"^source\s*=.*/nyxus-user-rules\.conf\s*$",
    r"^source\s*=.*/nyxus-services\.conf\s*$",
    r"^source\s*=.*/nyxus-station\.conf\s*$",
    r"^source\s*=.*/nyxus-machine\.conf\s*$",
    r"^source\s*=\s*~/\.config/hypr/[^/]+\.conf\s*$",          # a personal file next to hyprland.conf
]
# monitors are hardware, not an add-on; nyxus-house-tv.conf carries the TV's hardware-cursor fix
# (no_hardware_cursors on the NVIDIA HDMI output): without it clicks miss on the TV in safe mode
KEEP = [r"nyxus-monitors\.conf", r"nyxus-house-tv\.conf"]
PAT = [re.compile(p) for p in LEFT_OUT]
KEEPPAT = [re.compile(p) for p in KEEP]


def gate(lines: list[str]) -> tuple[list[str], int, int]:
    out, wrapped, already = [], 0, 0
    for i, line in enumerate(lines):
        s = line.strip()
        hit = any(p.search(s) for p in PAT) and not any(k.search(s) for k in KEEPPAT)
        if not hit:
            out.append(line)
            continue
        prev = out[-1].strip() if out else ""
        nxt = lines[i + 1].strip() if i + 1 < len(lines) else ""
        if prev == IF and nxt == END:
            already += 1
            out.append(line)
            continue
        out += [IF + "\n", line if line.endswith("\n") else line + "\n", END + "\n"]
        wrapped += 1
    return out, wrapped, already


def main(argv: list[str]) -> int:
    if not argv or argv[0].startswith("-"):
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    path = argv[0]
    with open(path, encoding="utf-8") as fh:
        lines = fh.readlines()
    new, wrapped, already = gate(lines)
    if "--check" in argv:
        print("%s: %d to wrap, %d already wrapped" % (path, wrapped, already))
        return 1 if wrapped else 0
    if "--write" in argv:
        if wrapped == 0:
            print("%s: nothing to do (%d already wrapped)" % (path, already))
            return 0
        tmp = path + ".q035-tmp"
        with open(tmp, "w", encoding="utf-8") as fh:
            fh.writelines(new)
        os.chmod(tmp, os.stat(path).st_mode & 0o7777)
        os.replace(tmp, path)
        print("%s: wrapped %d line(s)" % (path, wrapped))
        return 0
    sys.stdout.writelines(new)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
