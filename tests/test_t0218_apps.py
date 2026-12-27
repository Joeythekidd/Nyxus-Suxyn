#!/usr/bin/env python3
"""T-0218: the apps wear the Control Board's look on the black glass (Clock, Help, Store, Media, Archive, Calculator, Mail).

Reads the files; opens nothing. What it keeps: each app's first card is a BoardFrame, the shared stage lays no light over the
glass, the Calculator's keys are matte outlines, week and usage bars run wine to copper, and High contrast keeps its own edge.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QS = os.path.join(ROOT, "quickshell")
bad = 0


def src(name):
    with open(os.path.join(QS, name), encoding="utf-8") as f:
        return f.read()


def block(text, start):
    """The braces that open after `start`, matched."""
    i = text.index(start)
    j = text.index("{", i)
    depth = 0
    for k in range(j, len(text)):
        depth += {"{": 1, "}": -1}.get(text[k], 0)
        if depth == 0:
            return text[j:k + 1]
    raise AssertionError("no end for " + start)


def ok(cond, what):
    global bad
    print(("ok    " if cond else "FAIL  ") + what)
    bad += 0 if cond else 1


for name in ("storekit/AppStage.qml", "files/OwnKit.qml"):
    plate = block(src(name), "component Plate")
    ok("BoardFrame" in plate, name + ": the shared stage is the Board's frame")
    ok(re.search(r"RoseFace\s*\{[^}]*visible:\s*!", plate) or "!Theme.mxBleed" in plate, name + ": no plate of its own over the black glass")

for name, words in {"ClockApp.qml": ("Your time", "Your cities", "New timer"), "Help.qml": ("The apps in this book",),
                    "storekit/StoreHome.qml": ("Featured", "This computer"), "MediaHome.qml": ("Your library",),
                    "Archive.qml": ("Open or make", "Recent archives", "Keys")}.items():
    s = src(name)
    for w in words:
        ok(re.search(r'title:[^\n]*qsTr\("' + re.escape(w) + '"', s), "%s: \"%s\" stands in the frame's line" % (name, w))

calc = src("Calculator.qml")
key = block(calc, "component CalcKey")
wine = block(key[key.index("id: wineKey") - 40:], "Rectangle")
ok("gradient" not in wine.lower(), "Calculator: a key on the black glass is flat, with no gradient")
for part in ("opVelvet", "heroRing", "keyLight"):
    i = key.index("id: " + part)
    ok("!Theme.mxBleed" in key[i:i + 160], "Calculator: %s stays with the other looks" % part)
ok("Theme.highContrast" in wine and "Theme.hcEdge" in wine, "Calculator: High contrast draws the keys' edge")

week = src("AppWeek.qml")
ok("Theme.meterWine" in week and "Theme.meterCopper" in week, "the week's bars run wine to copper")
ok("Timer" not in week and "Animation" not in week, "the week's bars stand still")

mail = src("Mail.qml")
ok(mail.count("BoardFrame {") >= 3, "Mail: the list, the letter and the sheets stand in the frame")
ok(re.search(r"title:\s*win\.serverResults \? qsTr\(\"Search results\"\) : win\.folderLabel", mail), "Mail: the folder's name is in the list's line")

for name in ("MediaTone.qml", "MediaSources.qml"):
    card = block(src(name), "component Card")
    ok("BoardFrame" in card and re.search(r"SwaSlab\s*\{\s*visible:\s*!cardFrame\.on", card), name + ": its cards are framed, not slabs")

ok("level: dt.src === \"aur\" ? 1 : 0" in src("storekit/StoreDetail.qml"), "Store: a recipe from the AUR keeps its amber warning")
print("%d failure(s)" % bad)
sys.exit(1 if bad else 0)
