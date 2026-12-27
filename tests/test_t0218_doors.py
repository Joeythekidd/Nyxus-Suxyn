#!/usr/bin/env python3
"""T-0218: the wine line on the lock screen, the sign-in screen and the desktop widgets is a drawing and nothing else.

  1. Lock.qml and LockMedia.qml load BoardFrame.qml by URL, switched off for keys and clicks, and never name it as a type:
     a file that is named and broken takes the whole lock down, one that is loaded by URL does not. That the password
     works with the file broken and missing is run in test_unlock_fingerprint_pin.py.
  2. Greeter.qml draws its line from plain Rectangles of its own (the kit's file list stays as it is), shows the swirl only
     when its picture has loaded, and keeps the old mark for when it has not.
  3. The start-up picture and the sign-in screen come from one renderer: ninety strips, and the marks beside them.
  4. Every widget face on the black glass gives the line its name and the width of what stands at its far end, and no card
     lights up under the pointer.
"""
import re
import struct
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
bad = 0


def ok(cond, what, got=""):
    global bad
    bad += not cond
    print(("ok   " if cond else "FAIL ") + what + ("" if cond else "  [%s]" % (got,)))


def code(rel):
    s = (QS / rel).read_text(encoding="utf-8")
    return re.sub(r"(?m)(^|\s)//.*$", r"\1", s)


def block(src, at):
    i = src.rindex("{", 0, at)
    depth = 0
    for k in range(i, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[i:k + 1]
    raise AssertionError("unclosed block")


def png(p):
    b = p.read_bytes()
    return struct.unpack(">II", b[16:24]) if b[:8] == b"\x89PNG\r\n\x1a\n" else None


for f in ("Lock.qml", "LockMedia.qml"):
    s = code(f)
    ok(re.search(r"\bBoardFrame\s*\{", s) is None, f + ": the line's file is not named as a type")
    hits = [m.start() for m in re.finditer(r'Qt\.resolvedUrl\("BoardFrame\.qml"\)', s)]
    ok(len(hits) == 1, f + ": the line is loaded by URL, once", len(hits))
    ok(hits and re.search(r"\benabled: false\b", block(s, hits[0])) is not None, f + ": it takes no key and no click")

g = code("greeter/Greeter.qml")
ok("BoardFrame" not in g, "sign-in: the line is drawn by the screen itself")
mark = re.search(r"id: swirlMark\s.*?\}", g, re.S)
ok(mark and "status === Image.Ready" in mark.group(0), "sign-in: the swirl shows only when its picture has loaded")
ok(re.search(r"Canvas \{\s*visible: !swirlMark\.visible", g) is not None, "sign-in: without it the old mark is drawn")
ok(png(QS / "greeter/nyxus-swirl.png") == (216, 120), "sign-in: the swirl is twice the size it is shown at", png(QS / "greeter/nyxus-swirl.png"))

theme = REPO / "boot/plymouth/nyxus-earth"
strips = sorted((theme / "strips").glob("s*.png"))
ok(len(strips) == 90 and len({png(p) for p in strips}) == 1, "start-up: ninety strips of one size", len(strips))
ok((REPO / "boot/render-earth-v6.py").is_file(), "start-up: the renderer of these pictures is in the tree")

wc = code("WidgetColumn.qml")
for name in ("Sticky", "Calendar", "Weather", "Photos"):
    ok('readonly property string headName: qsTr("%s")' % name in wc, "widgets: %s gives the line its name" % name)
ok(wc.count("readonly property string headName:") == 5 and wc.count("readonly property real headR:") == 5, "widgets: five faces here tell name and far end")
for f, name in (("MbClockFace.qml", "Clock"), ("MbVitalsFace.qml", "Vitals")):
    s = code(f)
    ok('headName: qsTr("%s")' % name in s and "readonly property real headR:" in s, "widgets: %s tells name and far end" % name)
frame = re.search(r"BoardFrame \{(.*?)\n        \}", wc, re.S)
ok(frame and re.search(r"\blit: card\.dragging\b", frame.group(1)) and "pool: false" in frame.group(1),
   "widgets: the line lifts while a card is carried, never under the pointer")

print("\ntest_t0218_doors: " + ("PASS" if not bad else "%d FAILED" % bad))
raise SystemExit(1 if bad else 0)
