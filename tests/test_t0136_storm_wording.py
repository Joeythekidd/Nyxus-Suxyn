#!/usr/bin/env python3
"""T-0136 (claim 1333): the lock screen's storm switch is about thunderstorms on the Earth, and its name says so."""
import pathlib, re, sys

page = re.sub(r"(?m)//[^\n]*", "", (pathlib.Path(__file__).resolve().parent.parent / "quickshell" / "SetPageScreenlock.qml").read_text(encoding="utf-8"))
row = next((r for r in page.split("SetRow {") if 'key: "lock_earth_bolts"' in r), "")
good = 'title: qsTr("Thunderstorms")' in row and re.search(r'sub: qsTr\("[^"]*thunderstorms', row) is not None
print(("PASS" if good else "FAIL") + " the switch for lock_earth_bolts is named and described as thunderstorms")
sys.exit(0 if good else 1)
