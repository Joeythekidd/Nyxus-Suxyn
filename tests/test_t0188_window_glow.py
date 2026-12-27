#!/usr/bin/env python3
"""T-0188: the compositor's glow round a window is the look's one dark wine, dim, and never violet.

The owner, 2026-12-24, about Settings on the desktop: a little lighter than the picture they had chosen. The glow is a setting
of its own (decoration:glow), apart from the shadow that T-0180 made black, and still carried the older plum.
Read from hypr/hyprland.conf: red leads blue (wine, not violet), green stays low, and the strength stays under a fifth.

Run: python3 tests/test_t0188_window_glow.py     (exit 0 = PASS)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
text = open(os.path.join(ROOT, "hypr/hyprland.conf"), encoding="utf-8").read()
text = "\n".join(line.split("#", 1)[0] for line in text.splitlines())
bad = 0
block = re.search(r"\bglow\s*\{([^}]*)\}", text)
for key in ("color", "color_inactive"):
    m = re.search(r"^\s*%s\s*=\s*rgba\(([0-9a-fA-F]{8})\)\s*$" % key, block.group(1) if block else "", re.M)
    if not m:
        print("FAIL  no %s in the glow block" % key)
        bad += 1
        continue
    r, g, b, a = (int(m.group(1)[i:i + 2], 16) for i in (0, 2, 4, 6))
    ok = b <= 0.8 * r and g <= 0.4 * r and a <= 0x33
    print("%s  %s is a dim wine: %d,%d,%d at %.2f" % ("ok  " if ok else "FAIL", key, r, g, b, a / 255))
    bad += not ok
print("test_t0188_window_glow: %s" % ("FAIL" if bad else "PASS"))
sys.exit(1 if bad else 0)
