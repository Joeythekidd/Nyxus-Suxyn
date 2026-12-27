#!/usr/bin/env python3
"""T-0181: the glass's corner plum is the owner's pick of 12-12 again (peak 16.5, 4.4, 15.3 = #11040F, reach 1).
The owner, 12-23 11:00 PM: "get my layed glass color back". The 12-18 lift (20.6, 5.5, 19.1 and 1.3) is gone; nothing else moved."""
import os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# T-0209: a token's high-contrast value stands before its usual one (`highContrast ? strong : usual`); the usual one is read here
theme = re.sub(r'highContrast \? (?:"[^"]*"|[\w.]+|Qt\.rgba\([^)]*\)|\[[^\]]*\]) : ', "", open(os.path.join(ROOT, "quickshell", "Theme.qml"), encoding="utf-8").read())
slab = open(os.path.join(ROOT, "quickshell", "StartSlab.qml"), encoding="utf-8").read()
edge = open(os.path.join(ROOT, "quickshell", "SeptGlassEdge.qml"), encoding="utf-8").read()
fails = 0
def ok(c, m):
    global fails
    print(("PASS " if c else "FAIL ") + m); fails += 0 if c else 1
lines = [l for l in theme.splitlines() if re.match(r"\s*readonly property (color|real)\s+(glassRichPlum|glassCornerGain):", l)]
ok(len(lines) == 2, "Theme.qml sets glassRichPlum and glassCornerGain once each (%d lines)" % len(lines))
ok(any("glassRichPlum: Qt.rgba(16.5/255, 4.4/255, 15.3/255, 1)" in l for l in lines), "the corner pools' peak is 16.5, 4.4, 15.3 (#11040F), the 12-12 pick")
ok(any(re.search(r"glassCornerGain: 1\.0\s*$", l) for l in lines), "a card's reach is 1.0, as on 12-12")
ok("20.6/255" not in "".join(lines) and "1.3" not in "".join(lines), "the 12-18 lift (20.6, 5.5, 19.1 and 1.3) is in neither line")
ok("property real richGain: Theme.glassCornerGain" in slab and "Theme.glassRichPlum.r, Theme.glassRichPlum.g, Theme.glassRichPlum.b" in edge,
   "the glass still reads both from the theme: StartSlab's reach and SeptGlassEdge's plum (one place to turn)")
print("test_t0181_glass_corner: " + ("PASS" if not fails else "FAIL (%d)" % fails)); sys.exit(1 if fails else 0)
