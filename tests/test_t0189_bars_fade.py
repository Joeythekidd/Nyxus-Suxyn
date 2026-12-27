#!/usr/bin/env python3
"""T-0189: every usage bar fades from the meters' wine into its colour, the bars made of parts too.

The owner, 2026-12-24, on the picture of the meters: "make sure the bars fade like thw ones on top". The plain meters did
(T-0185); the bars made of parts (System Monitor's memory and processor, Hardware's memory, the disk once it is measured),
Start's readings and the Store's download did not. Read from the source; the older looks keep their own colours.

Run: python3 tests/test_t0189_bars_fade.py     (exit 0 = PASS)
"""
import pathlib
import re
import sys

QS = pathlib.Path(__file__).resolve().parent.parent / "quickshell"
bad = 0


def ok(cond, text):
    global bad
    print(("ok    " if cond else "FAIL  ") + text)
    bad += not cond


def code(name):
    return re.sub(r"//[^\n]*", "", (QS / name).read_text(encoding="utf-8"))


FADE = r"GradientStop \{ position: 0(?:\.0)?; color: (?:[\w.]+ \? )?Theme\.meterWine\b"
for name in ("sysmon/SmStackBar.qml", "hardware/HwStackBar.qml", "SetStorageBar.qml", "storekit/StoreTx.qml"):
    ok(re.search(FADE, code(name)) is not None, "%s: a part starts in the meters' wine" % name)
ok(len(re.findall(FADE, code("SetStorageBar.qml"))) == 2, "SetStorageBar.qml: the whole bar and each measured part both fade")
ok("!Qt.colorEqual(cut.ink, Theme.swaOnyx)" in code("sysmon/SmStackBar.qml"), "SmStackBar.qml: the free or idle part stays plain black")
hw = code("hardware/HwStackBar.qml")
ok("SwaPool" not in hw.split("Repeater", 1)[1], "HwStackBar.qml: no pool is drawn over the parts")
mem = code("hardware/HwMemory.qml")
ok(mem.count("Theme.mxBleed ? Theme.meterCopper : Theme.swaIcePrime") == 2 and mem.count("Theme.mxBleed ? Theme.wineGraph : Theme.soften(Theme.swaIcePrime, 0.45)") == 2,
   "HwMemory.qml: the bar and its legend carry the same copper and wine")
row = code("MeterRow.qml")
ok(re.search(r"MbBar \{ visible: Theme\.mxBleed;[^}]*meter: true; full: mrow\.hot \}", row) is not None, "MeterRow.qml: Start's readings are the one meter fill")
ok("visible: Theme.rose && !Theme.mxBleed" in row and row.count("active: !Theme.rose && !Theme.mxBleed") == 2, "MeterRow.qml: the older looks' fills are not drawn under it")
# T-0191: five more places the independent check found before the bake, held the same way
pips, card = code("SetPips.qml"), code("AppCard.qml")
ok("meter: pb.usage && !pb.thumb" in pips, "SetPips.qml: a usage reading is drawn as the one meter fill")
ok("property bool usage: false" in card and "usage: card.usage" in card, "AppCard.qml: a card can say its fill is a usage, and hands that to its bar")
ok(len(re.findall(r"fill: [^\n]*win\.mem\.(?:used|cached|swap)[^\n]*; usage: true", mem)) == 3, "HwMemory.qml: In use, Cache and Swap fade (Available is not a usage and stays white)")
ok(re.search(r"fill: win\.frac\(win\.cpu\.pct, 100\); usage: true", code("hardware/HwCPU.qml")) is not None, "HwCPU.qml: the processor's load fades")
hwq = code("Hardware.qml")
ok(re.search(r"MbBar \{\s*visible: Theme\.mxBleed && !vcTrace\.visible && vc\.meter >= 0[^}]*meter: true; full: Qt\.colorEqual\(vc\.posture, Theme\.swaDangerMi\)", hwq) is not None
   and "visible: !Theme.mxBleed && !vcTrace.visible && vc.meter >= 0" in hwq,
   "Hardware.qml: the bar of a header card (Storage) is the meter fill, red only at the danger tier; the flat posture bar is the older looks' only")
port = code("SetMachinePortrait.qml")
ok(re.search(r"MbBar \{ visible: Theme\.mxBleed;[^}]*meter: true \}", port) is not None and "Rectangle { visible: !Theme.mxBleed; y: 3; height: 2" in port,
   "SetMachinePortrait.qml: a part's bar (memory, storage) fades; the flat white bar is the older looks' only")
ok("Theme.soften(Theme.sbPlum" not in code("SetPageAppearance.qml") and "Theme.mxBleed ? Theme.wineLine : Theme.sbPlum" in code("SetPageAppearance.qml"),
   "SetPageAppearance.qml: the small desktop picture's sky is the wine, not the violet plum")
wall = code("SetPageWallpaper.qml")
ok("color: Theme.plum }" not in wall and wall.count("Theme.mxBleed ? Theme.wineLine : Theme.plum") == 2, "SetPageWallpaper.qml: the short rule under the chosen picture is the wine line")
ok("Theme.mxBleed ? Theme.wineLine : Theme.plumGlow" in code("start/StCrystalChip.qml"), "StCrystalChip.qml: a chip under the pointer has a wine seam, not the orchid")
# T-0209: a token's high-contrast value stands before its usual one (`highContrast ? strong : usual`); the usual one is read here
theme = re.sub(r'highContrast \? (?:"[^"]*"|[\w.]+|Qt\.rgba\([^)]*\)|\[[^\]]*\]) : ', "", code("Theme.qml"))
for tok in ("swaLow", "swaHair"):
    m = re.search(r"readonly property color %s:\s*Qt\.rgba\((\d+)/255, (\d+)/255, (\d+)/255," % tok, theme)
    ok(m is not None and max(int(v) for v in m.groups()) - min(int(v) for v in m.groups()) <= 6, "Theme.%s is a neutral grey (it was the plum label 185,162,182)" % tok)
print("test_t0189_bars_fade: %s" % ("FAIL" if bad else "PASS"))
sys.exit(1 if bad else 0)
