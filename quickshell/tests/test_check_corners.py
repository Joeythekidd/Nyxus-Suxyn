#!/usr/bin/env python3
"""check-corners.py must FAIL on a planted square-backed corner and PASS on a clean tree (not vacuous) - corners-1212.
A synthetic tree: clean passes; each kind planted fails and is named; a count that goes DOWN passes; a new file
starts at zero. The radius case is the power-menu tile as it was on 12-12 (a floor and a shadow at r3 under an r2 pane)."""
import os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(os.path.dirname(HERE), "scripts", "check-corners.py")
fails = 0


def run(root, *flags):
    return subprocess.run([sys.executable, "-I", CHECK, root] + list(flags), capture_output=True, text=True)


def expect(root, code, what, needle=None):
    global fails
    r = run(root)
    ok = r.returncode == code and (needle is None or needle in r.stdout)
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else "  rc %d %s %s" % (r.returncode, r.stdout[-500:], r.stderr[-200:])))
    fails += 0 if ok else 1


CLEAN = """import QtQuick
Item {
    DeepShadow { anchors.fill: parent; radius: Theme.r2 }
    SeptPane {
        SurfaceFloor { cornerRadius: Theme.r2 }
        radius: Theme.r2; elevation: 3; bloomAtRest: false
        Rectangle { radius: Theme.r2 }               // rounded, not clipped
        Rectangle { clip: true }                     // clipped, not rounded
    }
    StartSlab { cornerRadius: Theme.r3; level: 2 }   // bloomAtRest: true in a comment is not counted
}
"""
PLANTS = (
    ("shadow", "    RectangularShadow { blur: 28 }\n"),
    ("bloom", "    StartSlab { level: 2; bloomAtRest: true }\n"),
    ("raised", "    SeptPane { radius: Theme.r2; elevation: 3 }\n"),
    ("raised", "    Pane {\n        elevation: 2\n        Item { bloomAtRest: false }\n    }\n"),
    ("clip", "    Rectangle { radius: 8; clip: true }\n"),
    ("clip", "    SmoothRect { topLeftRadius: 8; clip: true }\n"),
    ("radius", "    SeptPane {\n        SurfaceFloor { cornerRadius: Theme.r3 }\n        radius: Theme.r2\n        bloomPx: 0\n    }\n"),
    ("radius", "    Item {\n        DeepShadow { anchors.fill: parent; radius: Theme.r3 }\n        SeptPane { radius: Theme.r2 }\n    }\n"),
)
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    os.makedirs(d + "/scripts"); open(d + "/shell.qml", "w").write("import QtQuick\nItem {}\n")
    page = d + "/Page.qml"
    open(page, "w").write(CLEAN)
    expect(d, 2, "no baseline is refused")
    assert run(d, "--update-baseline").returncode == 0
    expect(d, 0, "a clean page passes (matching radii, a stated bloom, an unrounded clip and a comment are not counted)")
    for kind, text in PLANTS:
        open(page, "w").write(CLEAN[:-2] + text + "}\n")
        expect(d, 1, "planted %s fails and is named: %s" % (kind, " ".join(text.split())[:70]), "Page.qml: %s 1 > 0" % kind)
    open(page, "w").write(CLEAN[:-2] + "    Rectangle { radius: 8; clip: true }\n    Rectangle { radius: 6; clip: true }\n}\n")
    assert run(d, "--update-baseline").returncode == 0
    open(page, "w").write(CLEAN[:-2] + "    Rectangle { radius: 8; clip: true }\n}\n")
    expect(d, 0, "a count that goes down passes")
    new = d + "/New.qml"; open(new, "w").write("import QtQuick\nItem { RectangularShadow { blur: 4 } }\n")
    expect(d, 1, "a new file starts at zero", "New.qml: shadow 1 > 0")
    own = d + "/DeepShadow.qml"; os.remove(new); open(own, "w").write("import QtQuick\nItem { RectangularShadow { blur: 4 } }\n")
    expect(d, 0, "DeepShadow.qml itself may draw the shadow")
print("check-corners self-test: %s" % ("PASS" if not fails else "%d FAILED" % fails))
sys.exit(1 if fails else 0)
