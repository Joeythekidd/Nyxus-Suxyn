#!/usr/bin/env python3
"""check-scale.py must FAIL on a planted hand-set gap / text size / transition time and PASS on a clean tree
(not vacuous) - one-surface-1212. A synthetic tree: clean passes; each kind planted fails and is named; a count that
goes DOWN passes; scale values and Theme tokens pass."""
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(os.path.dirname(HERE), "scripts", "check-scale.py")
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
Column { spacing: Theme.s4; anchors.margins: 8; padding: 0
    Text { font.pixelSize: Theme.tBody }   // pixelSize: 17 in a comment is not counted
    Rectangle { Behavior on opacity { NumberAnimation { duration: Theme.durQuick } } }
    SequentialAnimation on x { loops: Animation.Infinite; NumberAnimation { duration: 700 } }
}
"""
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    os.makedirs(d + "/scripts"); open(d + "/shell.qml", "w").write("import QtQuick\nItem {}\n")
    page = d + "/Page.qml"
    open(page, "w").write(CLEAN)
    expect(d, 2, "no baseline is refused")
    assert run(d, "--update-baseline").returncode == 0
    expect(d, 0, "a clean page passes (scale gaps, tokens, a comment and an art loop are not counted)")
    for kind, line in (("gap", "    Row { spacing: 14 }\n"), ("gap", "    Item { anchors.leftMargin: 5 }\n"),
                       ("type", "    Text { font.pixelSize: 22 }\n"),
                       ("time", "    Item { Behavior on x { NumberAnimation { duration: 180 } } }\n")):
        open(page, "w").write(CLEAN.replace("}\n", line + "}\n", 1) if False else CLEAN[:-2] + line + "}\n")
        expect(d, 1, "planted %s fails and is named: %s" % (kind, line.strip()), "Page.qml: %s 1 > 0" % kind)
    open(page, "w").write(CLEAN[:-2] + "    Row { spacing: 14 }\n    Row { spacing: 10 }\n}\n")
    assert run(d, "--update-baseline").returncode == 0
    open(page, "w").write(CLEAN[:-2] + "    Row { spacing: 14 }\n}\n")
    expect(d, 0, "a count that goes down passes")
    new = d + "/New.qml"; open(new, "w").write("import QtQuick\nRow { spacing: 3 }\n")
    expect(d, 1, "a new file starts at zero", "New.qml: gap 1 > 0")
print("check-scale self-test: %s" % ("PASS" if not fails else "%d FAILED" % fails))
sys.exit(1 if fails else 0)
