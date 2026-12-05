#!/usr/bin/env python3
"""check-a11y-names.py [ROOT] — fails when an interactive MouseArea/Button/TapHandler in the shared UI kit has no
Accessible.name (Q-015, a11y-names). A control passes when `Accessible.name` appears inside its own block, or
inside its parent item's block (the usual pattern: the row/button Item carries the Accessible group, the
MouseArea is its hit-target). A hit-target that is only a sub-part of an already named control (e.g. a slider
track) says so with `Accessible.ignored: true`. Exempt: pure-hover MouseAreas (no click/press/drag/wheel handler) and right-click-only TapHandlers (context menus have
the Menu key as their keyboard route).
Kit = the reusable component files listed in KIT (globs relative to ROOT). Prints `findings: N` and exits 1 if N>0.
"""
import fnmatch, os, re, sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
KIT = ["App*.qml", "Set[A-Z][a-z]*.qml", "Glass*.qml", "*Tile.qml", "TogglePill.qml", "SliderRow.qml",
       "WinCtl.qml", "ContextMenu.qml", "MenuCard.qml", "FlyCard.qml", "StartCard.qml", "SidePanel.qml",
       "MeterRow.qml", "ChipScroll.qml", "SwirlChip.qml", "PhotosBtn.qml", "PullDown.qml", "start/St*.qml",
       "appkit/*.qml", "storekit/*.qml"]
EXCLUDE = ["SetPage*.qml", "SetInst*.qml", "SetIcons.js", "SetDisc*.qml", "SetIceFace.qml"]
INTERACTIVE = re.compile(r"\b(onClicked|onPressed|onReleased|onTapped|onDoubleClicked|onPressAndHold|onWheel|onPositionChanged)\b|drag\.target|\btapped\b")
OPEN = re.compile(r"^\s*(?:[\w.]+\s*:\s*)?(MouseArea|Button|AbstractButton|TapHandler)\s*\{")

def block_end(text, i):
    d = 0
    while i < len(text):
        c = text[i]
        if c == "{": d += 1
        elif c == "}":
            d -= 1
            if d == 0: return i
        i += 1
    return len(text) - 1

def own_level(blk):
    """The block's own text with nested { } bodies removed (so a sibling's Accessible.name does not count)."""
    out = []; d = 0
    for c in blk:
        if c == "{": d += 1
        elif c == "}": d -= 1
        elif d <= 1: out.append(c)
    return "".join(out)

def enclosing(text, pos):
    d = 0; i = pos - 1
    while i >= 0:
        c = text[i]
        if c == "}": d += 1
        elif c == "{":
            if d == 0: return i
            d -= 1
        i -= 1
    return 0

files = []
for pat in KIT:
    d, p = os.path.split(pat)
    base = os.path.join(ROOT, d)
    if os.path.isdir(base):
        for f in sorted(os.listdir(base)):
            if fnmatch.fnmatch(f, p) and not any(fnmatch.fnmatch(f, e) for e in EXCLUDE):
                files.append(os.path.join(base, f))
files = sorted(set(f for f in files if f.endswith(".qml")))
n = 0; total = 0
for f in files:
    t = open(f, encoding="utf-8").read()
    for m in re.finditer(r"(?m)^[ \t]*(?:[\w.]+\s*:\s*)?(MouseArea|Button|AbstractButton|TapHandler)\s*\{", t):
        o = t.index("{", m.start()); e = block_end(t, o); blk = t[o:e]
        if not INTERACTIVE.search(blk): continue
        if re.search(r"acceptedButtons:\s*Qt\.RightButton\s*(?:$|[;}\n])", blk): continue   # context-menu trigger: the keyboard route is the Menu key, not a control
        total += 1
        po = enclosing(t, o)
        ok = any(k in own_level(blk + "}") or k in own_level(t[po:block_end(t, po) + 1])
                 for k in ("Accessible.name", "Accessible.ignored: true"))
        if ok: continue
        n += 1
        print("%s:%d: %s without Accessible.name" % (os.path.relpath(f, ROOT), t.count("\n", 0, m.start()) + 1, m.group(1)))
print("interactive controls: %d, findings: %d" % (total, n))
sys.exit(1 if n else 0)
