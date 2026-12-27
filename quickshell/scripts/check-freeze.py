#!/usr/bin/env python3
"""check-freeze.py [ROOT]

NOTHING FREEZES THE SHELL WHEN SETTINGS OPENS OR CHANGES PAGE (the owner 2026-12-12 11:53 AM, settings-freeze-1212:
"when i open it or switch to a different page in settings everything freezes ... my swirls in the bar go from swirling
around to still"). Measured in the fence (eu-stack samples of the shell's main thread during each stall):

  1. PAGE SWITCH, 3-16 s: tearing down an item that reads a `Screen.` attached property runs
     QQuickScreenInfo::setWrappedScreen -> QScreen::disconnect(item), which walks EVERY connection on the QScreen.
     Each such item costs O(all Screen attachments in the shell): quadratic. The kit (MbT text, SetGlyph, SetDisc,
     SetRow, MatteTile, ...) had one per item, thousands in all. The shell runs one ratio per machine: read
     Theme.dpr / Theme.fontDpi instead.
  2. OPEN, 3-4 s: a Canvas that paints a software shadow blur (`shadowBlur`) on the GUI thread painted while HIDDEN
     (MxShadow under the black glass). A blurred Canvas must ask for a paint only while it is visible, AND its onPaint
     must return early while hidden: Qt repaints a Canvas on every resize by itself.
  3. The Settings page Loader must stay `asynchronous: true` (pages build off the UI thread).
  4. THE KIT BUILDS ONLY WHAT IT DRAWS. Every row, switch and button built the parts of every other look too, hidden: one
     SetRow was 450 objects, the Network page 36,000, made in one go. Other-look and not-now parts live in a Loader. BUDGET
     below is the number of objects one of each is born with; it may go down, never up without a reason.
  5. A PAGE IS BUILT ON THE FRAME CLOCK. quickshell builds an asynchronous Loader in slices, but with no animation running it
     posts the slices back to back and no frame fits between them. BuildPace.qml (one running animation while the page
     builds) goes with every page Loader; PageLoader.qml has it built in, and the Store and Media pages use that.
  6. THE BAR KEEPS ITS TILES. A Repeater over Tasks.entries rebuilt every tile on the bar at each open, close and focus change:
     the model is the COUNT, each tile reads its own entry.
  7. FACES COME IN A FEW AT A TIME. RoseFace makes its face when it is first seen; a window's content going in made every one at once
     (the calendar: 89 faces, 30 ms). FacePace.make() spreads them over the frames.

Fails when:
  - a shell .qml reads `Screen.<property>` (the attached object) outside ALLOW below, without a
    `// screen-attach-ok: <reason>` marker on the same line (the reason is mandatory);
  - a .qml that sets `shadowBlur` calls requestPaint() anywhere except through a visibility guard
    (`if (<id>.visible) <id>.requestPaint()`), unless listed in ALLOW_BLUR with a reason that the checker re-proves;
  - Settings.qml's page Loader (id: pageLoader) is not `asynchronous: true`, or has no BuildPace;
  - PageLoader.qml loses either, or a page of Store.qml / Media.qml goes back to a plain Loader;
  - a file in BUDGET is born with more objects than its number;
  - a Repeater's model is the bare Tasks.entries list;
  - RoseFace.qml sets _made itself when it comes on screen instead of asking FacePace.
A planted-fault self-test runs first: the checker must catch a planted fault of each kind, or it fails.
Not judged: lanes/, tests/, archive/, backups. Exit 0 = clean, 1 = a hole.
"""
import os
import re
import sys
import tempfile

SKIP = ("lanes/", "tests/", "archive/", ".git/", ".claude/", "node_modules/", "fixtures/", ".setpage-bak", ".tape-bak")
SCREEN = re.compile(r"(?<![\w.])Screen\.(\w+)")
MARK = re.compile(r"screen-attach-ok:\s*(\S.*)")
# one instance each, read per window on purpose; not built per row
ALLOW = {
    "HeadlinerSky.qml": "reads its own window's ratio (Theme.dpr's comment names it); one per bar window",
    "BarSpectrum.qml": "a fallback for the bar window's own screen size; one per bar",
}
# file -> (reason, proof): proof(root) returns "" when the reason still holds
ALLOW_BLUR = {
    "MagmaAppSeal.qml": ("not instantiated anywhere in the tree",
                         lambda root: "" if not _used(root, "MagmaAppSeal") else "MagmaAppSeal is now used: guard its paint"),
}
GUARD = re.compile(r"if\s*\(\s*(\w+)\.visible\s*\)\s*\1\.requestPaint\(\)")


def _files(root):
    for d, dirs, fs in os.walk(root):
        rel = os.path.relpath(d, root)
        rel = "" if rel == "." else rel + "/"
        if any(rel.startswith(s) or ("/" + s) in ("/" + rel) for s in SKIP):
            dirs[:] = []
            continue
        for f in fs:
            if f.endswith(".qml") and not any(s in f for s in (".bak", ".orig")):
                yield rel + f, os.path.join(d, f)


def _used(root, name):
    pat = re.compile(r"(?<![\w.])" + name + r"\s*\{")
    for rel, p in _files(root):
        if os.path.basename(rel) == name + ".qml":
            continue
        try:
            if pat.search(open(p, encoding="utf-8", errors="replace").read()):
                return True
        except OSError:
            pass
    return False


# file -> most objects one instance may be born with (those inside a Component / sourceComponent are built later, if ever)
BUDGET = {"SetRow.qml": 37, "MbPool.qml": 5, "MatteWell.qml": 4, "SetSwitch.qml": 8, "SetChoice.qml": 9, "SetButton.qml": 19, "SetSlider.qml": 20,
          "SetField.qml": 12, "SetEtch.qml": 5, "HoverWash.qml": 8, "LitRim.qml": 2, "SetIceFace.qml": 5, "SetCard.qml": 11, "RoseFace.qml": 6, "BoardFrame.qml": 13}
# T-0215: SetCard 10 -> 11. A section under the black glass is the Control Board's frame: one Loader more, and the
# frame behind it (BoardFrame.qml) has a budget of its own: its breath and its state are made only when they are drawn.
# T-0209: MbPool 4 -> 5. High contrast draws an outline round each tile/control; the pool carries it in one more Loader
# (id: hcRim), whose rectangle is built only when it is drawn (active: highContrast and hovered/pressed/a tile kind).
CODE = re.compile(r'"(?:[^"\\\n]|\\.)*"|//[^\n]*|/\*.*?\*/', re.S)
OBJ = re.compile(r"(?<![\w.])((?:\w+\s*:\s*)?)([A-Z]\w*(?:\.[A-Z]\w*)?)(?:\s+on\s+\w+)?\s*\{")


def born(text):
    """how many objects the file's root object creates with itself"""
    t = CODE.sub(lambda m: " " * len(m.group(0)) if m.group(0)[0] != '"' else '"' + " " * (len(m.group(0)) - 2) + '"', text)
    n, i = 0, 0
    while True:
        m = OBJ.search(t, i)
        if not m:
            return n
        lazy = m.group(2) == "Component" or re.match(r"(sourceComponent|delegate|contentItem)\s*:", m.group(1)) \
            or re.search(r"(sourceComponent|delegate)\s*:\s*$", t[:m.start()]) or re.search(r"\bcomponent\s+\w+\s*:\s*$", t[:m.start()][-60:]) \
            or re.match(r"component", t[max(0, m.start() - 60):m.start()].split("\n")[-1].strip())
        if not lazy:
            n, i = n + 1, m.end()
            continue
        d, j = 1, m.end()
        while j < len(t) and d:
            d += {"{": 1, "}": -1}.get(t[j], 0)
            j += 1
        i = j


def scan(root):
    errs = []
    for f, most in BUDGET.items():
        p = os.path.join(root, f)
        if os.path.exists(p):
            n = born(open(p, encoding="utf-8").read())
            if n > most:
                errs.append("%s: born with %d objects, more than its budget of %d: put what is not drawn now (another look, a tooltip, a focus "
                            "ring, an empty slot) in a Loader" % (f, n, most))
    for f, a, b in (("Store.qml", "StoreHome {", "StoreDetail {"), ("Media.qml", "MediaHome {", "MediaSources {")):
        p = os.path.join(root, f)
        if os.path.exists(p):
            t = open(p, encoding="utf-8").read()
            i, j = t.find(a), t.find(b)
            i = t.rfind("\n", 0, t.rfind("Loader {", 0, i)) if i > 0 else -1
            if i < 0 or j < 0 or re.search(r"(?<![\w])Loader \{", t[i:j]):
                errs.append(f + ": every page Loader here must be a PageLoader (a plain Loader builds the whole page in one go)")
    p = os.path.join(root, "RoseFace.qml")
    if os.path.exists(p):
        t = re.sub(r"//[^\n]*", "", open(p, encoding="utf-8").read())
        if not re.search(r"on_OnScreenChanged:[^\n]*FacePace\.make\(", t):
            errs.append("RoseFace.qml: a face that comes on screen must ask FacePace.make() (a whole window's faces in one go hold the shell still)")
    p = os.path.join(root, "PageLoader.qml")
    if os.path.exists(p):
        t = open(p, encoding="utf-8").read()
        if not re.search(r"^\s*asynchronous:\s*true", t, re.M) or not re.search(r"BuildPace\s*\{\s*on:", t):
            errs.append("PageLoader.qml: must be `asynchronous: true` and hold a BuildPace")
    for rel, p in _files(root):
        try:
            lines = open(p, encoding="utf-8", errors="replace").read().split("\n")
        except OSError:
            continue
        base = os.path.basename(rel)
        for n, ln in enumerate(lines, 1):
            code = ln.split("//", 1)[0]
            if re.search(r"\bmodel:\s*Tasks\.entries\s*(;|$|\})", code):
                errs.append("%s:%d: a Repeater over the bare Tasks.entries list rebuilds every tile at each open, close and focus change: "
                            "use `model: Tasks.entries.length` and read Tasks.entries[index]" % (rel, n))
            if SCREEN.search(code) and base not in ALLOW:
                m = MARK.search(ln)
                if not m:
                    errs.append("%s:%d: reads the Screen attached object (%s); use Theme.dpr / Theme.fontDpi, or mark "
                                "'// screen-attach-ok: <reason>' (its teardown walks every QScreen connection)"
                                % (rel, n, SCREEN.search(code).group(0)))
        body = "\n".join(lines)
        if re.search(r"\bshadowBlur\s*=", body):
            if base in ALLOW_BLUR:
                why = ALLOW_BLUR[base][1](root)
                if why:
                    errs.append(rel + ": " + why)
                continue
            for n, ln in enumerate(lines, 1):
                code = ln.split("//", 1)[0]
                if "requestPaint()" in code and not GUARD.search(code):
                    errs.append("%s:%d: a blurred Canvas asks for a paint without a visibility guard "
                                "(write `if (<id>.visible) <id>.requestPaint()`, and repaint on visibleChanged)" % (rel, n))
            if not re.search(r"onVisibleChanged", body):
                errs.append(rel + ": a blurred Canvas must repaint on onVisibleChanged (it skips paints while hidden)")
            m = re.search(r"onPaint\s*:\s*\{(.{0,400})", body, re.S)
            if not m or not re.search(r"if\s*\(\s*!\s*\w+\.visible\b[^)]*\)\s*return", m.group(1)):
                errs.append(rel + ": a blurred Canvas's onPaint must return early while hidden (`if (!<id>.visible ...) return;`): "
                            "Qt repaints a Canvas on every resize by itself, a guard on requestPaint() alone does not stop the blur")
    sp = os.path.join(root, "Settings.qml")
    try:
        s = open(sp, encoding="utf-8").read()
        m = re.search(r"id:\s*pageLoader\b(.{0,1200})", s, re.S)
        if not m or not re.search(r"\basynchronous:\s*true\b", m.group(1)):
            errs.append("Settings.qml: the page Loader (id: pageLoader) must be `asynchronous: true`")
        if not re.search(r"^\s*BuildPace\s*\{[^}]*pageLoader\.status\s*===\s*Loader\.Loading", s, re.M):
            errs.append("Settings.qml: the page Loader needs `BuildPace { on: pageLoader.status === Loader.Loading }` (without a running "
                        "animation its slices run back to back and the shell stands still)")
    except OSError:
        errs.append("Settings.qml not found under " + root)
    return errs


def self_test():
    with tempfile.TemporaryDirectory(prefix="check-freeze-") as t:
        open(os.path.join(t, "Settings.qml"), "w").write("Loader {\n id: pageLoader\n asynchronous: false\n}\n")
        open(os.path.join(t, "Planted.qml"), "w").write("Text { property real d: Screen.devicePixelRatio }\n")
        open(os.path.join(t, "Marked.qml"), "w").write("Text { property real d: Screen.devicePixelRatio  // screen-attach-ok: per window\n}\n")
        open(os.path.join(t, "Blur.qml"), "w").write("Canvas { id: c\n onWidthChanged: requestPaint()\n"
                                                     " onPaint: { var g = getContext('2d'); g.shadowBlur = 9 }\n}\n")
        open(os.path.join(t, "Good.qml"), "w").write("Canvas { id: c\n onWidthChanged: if (c.visible) c.requestPaint()\n"
                                                     " onVisibleChanged: if (c.visible) c.requestPaint()\n"
                                                     " onPaint: { var g = getContext('2d'); if (!c.visible) return; g.shadowBlur = 9 }\n}\n")
        open(os.path.join(t, "SetRow.qml"), "w").write("Item {\n" + "Rectangle { }\n" * 99 + "Loader { active: false; sourceComponent: Item { Item {} } }\n}\n")
        open(os.path.join(t, "Dock.qml"), "w").write("Repeater {\n model: Tasks.entries\n}\nRepeater {\n model: Tasks.entries.length\n}\n")
        open(os.path.join(t, "RoseFace.qml"), "w").write("Item {\n    on_OnScreenChanged: if (f._onScreen) f._made = true   // FacePace.make(f)\n}\n")
        open(os.path.join(t, "PageLoader.qml"), "w").write("Loader {\n asynchronous: true\n}\n")
        open(os.path.join(t, "Store.qml"), "w").write("Item {\n Loader { sourceComponent: StoreHome { } }\n Loader { sourceComponent: StoreDetail { } }\n}\n")
        e = scan(t)
        want = [any("born with 101 objects" in x for x in e), any(x.startswith("Dock.qml:2") for x in e), not any(x.startswith("Dock.qml:5") for x in e),
                any(x.startswith("PageLoader.qml") for x in e), any(x.startswith("Store.qml") for x in e), any(x.startswith("RoseFace.qml: a face") for x in e), any("needs `BuildPace" in x for x in e),
                any(x.startswith("Planted.qml:1") for x in e), any(x.startswith("Blur.qml:2") for x in e),
                any("onVisibleChanged" in x and x.startswith("Blur.qml") for x in e), any("return early" in x and x.startswith("Blur.qml") for x in e),
                any(x.startswith("Settings.qml") for x in e),
                not any(x.startswith("Marked.qml") or x.startswith("Good.qml") for x in e)]
        return all(want), e


def main():
    root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    ok, e = self_test()
    if not ok:
        print("check-freeze: SELF-TEST FAILED (a planted fault was not caught, or a clean file was flagged):")
        for x in e:
            print("   " + x)
        return 1
    errs = scan(root)
    for x in errs:
        print("check-freeze: " + x)
    if errs:
        print("check-freeze: FAIL (%d)" % len(errs))
        return 1
    print("check-freeze: PASS (no per-item Screen attachment; blurred canvases paint only while shown; the kit builds only what it draws; pages are built on the frame clock; faces come in a few per frame; self-test caught 11/11 planted faults)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
