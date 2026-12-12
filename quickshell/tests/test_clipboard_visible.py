#!/usr/bin/env python3
"""Q-039e: Clipboard actions must follow what is visible (static guard; the behaviour is proven in the fence)."""
import pathlib, re, sys
src = (pathlib.Path(__file__).resolve().parent.parent / "Clipboard.qml").read_text()
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m)
    bad += 0 if c else 1
def body(name):
    i = src.index("function " + name)
    j = src.find("\n    function ", i + 10)
    j = len(src) if j < 0 else j
    return src[i:j]
# 12-12: visCur became actRef; curEntry itself only returns an entry the current search/filter still lists
ok("readonly property string actRef: win.curEntry ? win.cur : \"\"" in src, "actRef (the ref every action acts on) gated on curEntry")
ok(re.search(r"readonly property var curEntry:\s*\{[^}]*win\.shown\[i\]\.ref === win\.cur", src) is not None, "curEntry only picks from the visible (shown) list")
for fn in ("copyCurrent", "pasteCurrent", "targets", "deleteKey", "saveCurrent"):
    b = body(fn)
    ok(not re.search(r"win\.cur\b(?!Entry|Idx)", b), fn + " never reads the raw win.cur")
for m in re.finditer(r"AppGhost \{[^\n]*enabled: ([^;]*);", src):
    ok(re.search(r"win\.cur\b(?!Entry|Idx)", m.group(1)) is None, "header button enabled uses visible state: " + m.group(1))
ok("win.copyRef(win.cur," not in src, "no direct copyRef(win.cur")
# range select (Shift+Up/Down/PageUp/PageDown/Home/End extend the selection over win.shown only)
hk = body("handleKey")
for key in ("Key_Up", "Key_Down", "Key_PageUp", "Key_PageDown", "Key_Home", "Key_End"):
    ok(re.search(r"case Qt\." + key + r":[^\n]*shift \? Qt\.ShiftModifier : 0", hk) is not None, key + " passes Shift to the selection")
sc = body("setCur")
ok("win.shown[k].ref" in sc and "win.entries" not in sc, "range walks the visible list, never hidden entries")
sys.exit(1 if bad else 0)
