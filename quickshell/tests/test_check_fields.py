#!/usr/bin/env python3
"""check-fields.py must FAIL on a text field with no rest rim and PASS on a clean tree (not vacuous) - field-rest-edge-1212.
A synthetic tree: clean passes; a raw TextInput with no rim fails and is named; a bare `field-rest-ok:` (no reason) still fails;
a TextInput with a FieldRim / a reason passes; a raw TextInput inside greeter/Greeter.qml is skipped (lock-screen rule) while a normal QML file still fails; losing the rim from SetField / RoseFace, or a too-faint rest alpha, fails;
and the REAL tree passes."""
import os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
CHECK = os.path.join(ROOT, "scripts", "check-fields.py")
fails = 0


def run(root):
    return subprocess.run([sys.executable, "-I", "-B", CHECK, root], capture_output=True, text=True)


def expect(root, code, what, needle=None):
    global fails
    r = run(root)
    ok = r.returncode == code and (needle is None or needle in r.stdout)
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else "  rc %d %s %s" % (r.returncode, r.stdout[-500:], r.stderr[-200:])))
    fails += 0 if ok else 1


THEME = """import QtQuick
QtObject {
    readonly property real fieldRimRest: 0.42
    readonly property real fieldRimHover: 0.66
    readonly property real fieldRimFocus: 1.0
    function fieldRimInk(h, f) { return Qt.rgba(1, 1, 1, 0.4); }
}
"""
GOOD = {
    "SetField.qml": "import QtQuick\nItem { FieldRim { radius: 10 } TextInput { id: input } }\n",
    "RoseFace.qml": "import QtQuick\nItem { FieldRim { visible: asField } }\n",
    "FieldRim.qml": "import QtQuick\nRectangle { border.color: Theme.fieldRimInk(hot, focused) }\n",
}
PAGE = "import QtQuick\nItem {\n    Rectangle { radius: 8; color: 'black' }\n    TextInput { id: bare }\n}\n"
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    open(d + "/shell.qml", "w").write("import QtQuick\nItem {}\n")
    open(d + "/Theme.qml", "w").write(THEME)
    for n, t in GOOD.items():
        open(d + "/" + n, "w").write(t)
    page = d + "/Page.qml"
    open(page, "w").write("import QtQuick\nItem { SetField { placeholder: 'x' } }\n")
    expect(d, 0, "a clean tree passes (a SetField call site has the shared rim)")
    open(page, "w").write(PAGE)
    expect(d, 1, "a planted raw TextInput with no rest rim fails and is named", "Page.qml:4: raw TextInput")
    open(page, "w").write(PAGE.replace("TextInput { id: bare }", "FieldRim { radius: 8 }\n    TextInput { id: bare }"))
    expect(d, 0, "the same field with a FieldRim beside it passes")
    open(page, "w").write(PAGE.replace("    TextInput", "    // field-rest-ok:\n    TextInput"))
    expect(d, 1, "a marker with no reason still fails")
    open(page, "w").write(PAGE.replace("    TextInput", "    // field-rest-ok: read-only readout on a card that draws its own rim\n    TextInput"))
    expect(d, 0, "a marker with a reason passes")
    open(page, "w").write(PAGE.replace("TextInput", "TextField"))
    expect(d, 1, "a planted TextField fails too", "raw TextField")
    open(page, "w").write(PAGE.replace("TextInput { id: bare }", "RoseFace { asField: true; TextInput { id: bare } }"))
    expect(d, 0, "a field in a RoseFace asField box passes")
    greeter_dir = os.path.join(d, "greeter")
    os.makedirs(greeter_dir, exist_ok=True)
    open(os.path.join(greeter_dir, "Greeter.qml"), "w").write(PAGE)
    expect(d, 0, "a raw TextInput inside greeter/Greeter.qml is skipped (lock-screen rule)")
    open(page, "w").write(PAGE)
    expect(d, 1, "a raw TextInput in a normal QML file still fails with greeter/ present (not vacuous)", "Page.qml:4: raw TextInput")
    shutil.rmtree(greeter_dir)
    os.remove(page)
    open(d + "/SetField.qml", "w").write("import QtQuick\nItem { TextInput { id: input } }\n")
    expect(d, 1, "SetField losing its rim fails", "SetField.qml: no longer draws")
    open(d + "/SetField.qml", "w").write(GOOD["SetField.qml"])
    open(d + "/Theme.qml", "w").write(THEME.replace("0.42", "0.12"))
    expect(d, 1, "a rest alpha too faint to see (0.12) fails", "rest >= 0.30")
    open(d + "/Theme.qml", "w").write(THEME.replace("fieldRimHover: 0.66", "fieldRimHover: 0.30"))
    expect(d, 1, "hover not between rest and focus fails", "rest >= 0.30")
    open(d + "/Theme.qml", "w").write(THEME.replace("    readonly property real fieldRimFocus: 1.0\n", ""))
    expect(d, 1, "a missing token fails", "must all be defined")
r = run(ROOT)
ok = r.returncode == 0
print(("ok   " if ok else "FAIL ") + "the real tree passes" + ("" if ok else "  " + r.stdout[-600:]))
fails += 0 if ok else 1
sys.exit(1 if fails else 0)
