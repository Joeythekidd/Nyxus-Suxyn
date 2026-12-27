#!/usr/bin/env python3
"""check-fonts.py must FAIL on a planted face and PASS on a clean tree (not vacuous) - T-0253.

A made-up checkout (quickshell/, opt/nyxus/, bin/) with its own list: clean passes; every way a wrong face can come in is
red and is named with its line; the words a page compares with are not taken for a face; the list may not go stale.
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHECK = os.path.join(os.path.dirname(HERE), "scripts", "check-fonts.py")
fails = 0
QML = '''import QtQuick
Item {
    // font.family: "Orbitron" in a comment is nothing
    Text { font.family: Theme.fUi; text: "Orbitron is only a word here" }
    Text { font.family: Theme.fUiTitle }
    Text { font.family: kind === "code" ? Theme.fUi : Theme.swaNum; font.features: Theme.swaTnum }
    Text { font.family: "Inter" }
    readonly property string family: Store.stringValue("ui_font_family", "Inter")
    /* font.family: Theme.fScript */
}
'''
PY = '''# font-family: "Caveat" in a comment is nothing
CSS = f"""
/* .old {{ font-family: "Orbitron"; }} */
.a {{ font-family: "{FONT_UI}", sans-serif; }}
.b {{ font-family: "Inter Display", "Inter", sans-serif; }}
"""
def draw(cr):
    cr.select_font_face(FONT_UI, 0, 0)
'''


def tree(tmp, qml=QML, py=PY, tool="", allowed=None):
    shutil.rmtree(tmp, ignore_errors=True)
    for d in ("quickshell/scripts", "opt/nyxus", "bin"):
        os.makedirs(os.path.join(tmp, d))
    shutil.copy(CHECK, os.path.join(tmp, "quickshell/scripts/check-fonts.py"))
    for name, body in (("quickshell/Page.qml", qml), ("opt/nyxus/nyxus_app.py", py), ("bin/nyxus-tool", tool or "#!/bin/sh\n"),
                       ("quickshell/scripts/fonts-allowed.json", json.dumps(allowed or {"other": {}, "fixed": {}}))):
        with open(os.path.join(tmp, name), "w", encoding="utf-8") as fh:
            fh.write(body)
    return subprocess.run([sys.executable, "-I", "-B", os.path.join(tmp, "quickshell/scripts/check-fonts.py")], capture_output=True, text=True)


def expect(what, r, code, needle=""):
    global fails
    ok = r.returncode == code and needle in r.stdout and not r.stderr
    fails += not ok
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else " rc %d %s %s" % (r.returncode, r.stdout[-500:], r.stderr[-300:])))


def line(body, words):
    return body[:body.index(words)].count("\n") + 1


with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as top:
    tmp = os.path.join(top, "t")
    expect("a clean tree passes", tree(tmp), 0, "check-fonts: PASS")
    for what, old, new, named in (
            ("the display face by its token", "Theme.fUiTitle", "Theme.fTech", "Theme.fTech"),
            ("the handwriting by its token", "Theme.fUiTitle", "Theme.fScript", "Theme.fScript"),
            ("the marker by its token", "Theme.fUiTitle", "Theme.fMark", "Theme.fMark"),
            ("the look's own number face", "Theme.swaNum", "Theme.swaTech", "Theme.swaTech"),
            ("the fixed-width face", "Theme.fUiTitle", "Theme.fNum", "Theme.fNum"),
            ("a face by its name", '"Inter" }', '"Orbitron" }', "Orbitron"),
            ("a face by its name in a choice", "? Theme.fUi :", '? "Caveat" :', "Caveat"),
            ("a face nobody has heard of", '"Inter" }', '"Comic Neue" }', "Comic Neue"),
            ("a face on a drawn canvas", 'text: "Orbitron is only a word here"', 'function d(c) { c.font = "600 11px Orbitron" }', "Orbitron"),
            ("a face inside a span", 'text: "Orbitron is only a word here"', "text: \"<span style='font-family:Orbitron'>x</span>\"", "Orbitron")):
        body = QML.replace(old, new); assert body != QML, what
        expect("QML: %s is red, with its line" % what, tree(tmp, qml=body), 1, "Page.qml:%d  %s" % (line(body, new), named))
    for what, old, new, named in (
            ("a face by its name", '"Inter Display", "Inter"', '"Orbitron", "Inter"', '"Orbitron"'),
            ("a face that only stands in", '"Inter Display", "Inter"', '"Inter Display", "Caveat"', '"Caveat"'),
            ("the fixed-width face", '"{FONT_UI}"', '"{FONT_MONO}"', "FONT_MONO"),
            ("a face drawn by hand", "select_font_face(FONT_UI", 'select_font_face("Caveat"', '"Caveat"'),
            ("the fixed-width face drawn by hand", "select_font_face(FONT_UI", "select_font_face(FONT_MONO", "FONT_MONO")):
        body = PY.replace(old, new); assert body != PY, what
        expect("GTK: %s is red, with its line" % what, tree(tmp, py=body), 1, "nyxus_app.py:%d  " % line(body, new))
        expect("GTK: %s is named" % what, tree(tmp, py=body), 1, named)
    expect("a tool in bin is read too", tree(tmp, tool='#!/usr/bin/env python3\nCSS = "label { font-family: \'Orbitron\'; }"\n'), 1, "bin/nyxus-tool:2")
    one = QML.replace("Theme.fUiTitle", "Theme.fNum")
    listed = {"other": {}, "fixed": {"Page.qml": [1, "a path"]}}
    expect("a place on the list passes", tree(tmp, qml=one, allowed=listed), 0, "check-fonts: PASS")
    expect("a second one beside it is red", tree(tmp, qml=one.replace('"Inter" }', "Theme.fNum }"), allowed=listed), 1, "2 in the fixed-width face, 1 allowed")
    expect("the list may not say more than there is", tree(tmp, allowed=listed), 1, "take it down")
    expect("a file that is gone comes off the list", tree(tmp, allowed={"other": {"Gone.qml": [1, "x"]}, "fixed": {}}), 1, "does not exist")

here = subprocess.run([sys.executable, "-I", "-B", CHECK], capture_output=True, text=True)
expect("the real tree passes", here, 0, "check-fonts: PASS")
with open(os.path.join(os.path.dirname(CHECK), "fonts-allowed.json"), encoding="utf-8") as fh:
    listed = json.load(fh)
bare = [n for part in ("other", "fixed") for n, (c, why) in listed[part].items() if not why.strip() or c < 1]
fails += bool(bare)
print(("FAIL " if bare else "ok   ") + "every place on the list says why" + (": " + ", ".join(bare) if bare else ""))
print("check-fonts self-test: %s" % ("PASS" if not fails else "%d FAILED" % fails))
sys.exit(1 if fails else 0)
