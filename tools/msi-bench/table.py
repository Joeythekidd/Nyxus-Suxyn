#!/usr/bin/env python3
"""table.py FILE.jsonl... - the readings of measure.py as a table."""
import json, sys
print("%-16s %6s %6s %6s %7s %7s %7s %6s %6s %6s  %s" % ("case", "total", "shell", "hypr", "gpu-sh", "gpu-hy", "awake", "wakes", "helper", "forks", "quiet / shell threads"))
for f in sys.argv[1:]:
    for l in open(f):
        d = json.loads(l)
        g = d["gpu_ms_s"]
        print("%-16s %6.2f %6.1f %6.1f %7.1f %7.1f %7.1f %6d %6.1f %6.1f  %s %s" % (
            d["label"], d["total_pct"], d["cpu"].get("shell", 0), d["cpu"].get("hyprland", 0), g.get("shell", 0), g.get("hyprland", 0),
            d.get("gpu_awake_pct", 0), d["wakes_s"].get("shell", 0), d["helpers"].get("shell", 0), d["forks_s"],
            ("NO" if not d["quiet"] else "REST" if d["scene"].get("away") else "yes") + " away=%s win=%s" % (d["scene"].get("away"), d["scene"].get("windows")), " ".join("%s=%s" % kv for kv in list(d.get("shell_threads", {}).items())[:5])))
