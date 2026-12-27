#!/usr/bin/env python3
"""check-app-doors.py [ROOT] — AppDoors.qml matches the apps' own IpcHandlers, and no app window is built at login outside an
AppSlot (perf-memory-1212: 21 always-built apps were two thirds of the shell's memory). Gated in scripts/check-all.sh."""
import os, re, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__)); root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "..")
bad = []
r = subprocess.run([sys.executable, "-I", os.path.join(here, "gen-app-doors.py"), "--check", root], capture_output=True, text=True)
if r.returncode: bad.append((r.stdout + r.stderr).strip())
shell = open(os.path.join(root, "shell.qml"), encoding="utf-8").read()
for m in re.finditer(r"^    ([A-Z]\w+) \{", shell, re.M):
    p = os.path.join(root, m.group(1) + ".qml")
    if os.path.exists(p) and re.search(r"^(AppWindow|FloatingWindow) \{", open(p, encoding="utf-8").read(), re.M):
        bad.append("shell.qml: %s is an app window built at login; put it in an AppSlot (AppSlot.qml says how)" % m.group(1))
print("\n".join(bad) if bad else r.stdout.strip())
sys.exit(1 if bad else 0)
