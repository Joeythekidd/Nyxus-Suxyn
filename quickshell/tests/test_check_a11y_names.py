#!/usr/bin/env python3
"""The a11y checker must FAIL on a planted unnamed MouseArea and PASS once it is named (not vacuous)."""
import os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(HERE, "..", "scripts", "check-a11y-names.py")

def run(root):
    return subprocess.run([sys.executable, CHECK, root], capture_output=True, text=True)

with tempfile.TemporaryDirectory() as d:
    qml = os.path.join(d, "AppPlanted.qml")
    open(qml, "w").write("import QtQuick\nItem {\n    MouseArea {\n        anchors.fill: parent\n        onClicked: console.log(1)\n    }\n}\n")
    r = run(d)
    assert r.returncode == 1 and "without Accessible.name" in r.stdout, ("planted unnamed MouseArea not caught", r.stdout, r.stderr)
    open(qml, "w").write("import QtQuick\nItem {\n    MouseArea {\n        Accessible.name: \"Go\"\n        anchors.fill: parent\n        onClicked: console.log(1)\n    }\n}\n")
    r = run(d)
    assert r.returncode == 0, ("named MouseArea wrongly failed", r.stdout, r.stderr)
print("test_check_a11y_names: PASS (planted unnamed MouseArea fails, named passes)")
