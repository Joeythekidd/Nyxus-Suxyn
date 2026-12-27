#!/usr/bin/env python3
"""check-settings-index.py (the check-all gate) must PASS on the real tree and FAIL on a planted unindexed control, a
planted stale index entry and a grown prose baseline - lint-debt-1212. Works on a scratch copy; nothing in the tree is touched."""
import glob, os, shutil, subprocess, sys, tempfile

TREE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fails = 0


def gate(root):
    return subprocess.run([sys.executable, "-I", os.path.join(root, "scripts", "check-settings-index.py")],
                          capture_output=True, text=True)


def expect(root, code, what, needle=None):
    global fails
    r = gate(root)
    ok = r.returncode == code and (needle is None or needle in r.stdout)
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else "  rc %d %s %s" % (r.returncode, r.stdout[-400:], r.stderr[-200:])))
    fails += 0 if ok else 1


def fresh():
    d = tempfile.mkdtemp(prefix="sidx-")
    os.makedirs(d + "/scripts")
    for f in ("SettingsIndex.qml", "SettingsCatalog.qml"):
        shutil.copy(os.path.join(TREE, f), d)
    for f in glob.glob(os.path.join(TREE, "SetPage*.qml")):
        shutil.copy(f, d)
    for f in ("check-settings-index.py", "settings-index-baseline.json"):
        shutil.copy(os.path.join(TREE, "scripts", f), d + "/scripts")
    return d


def edit(path, fn):
    s = open(path, encoding="utf-8").read()
    open(path, "w", encoding="utf-8").write(fn(s))


root = fresh()
expect(root, 0, "real tree passes the gate", "gate OK")

# planted control: a SetRow on the Mouse page with a label nobody indexed
edit(root + "/SetPageMouse.qml", lambda s: s.replace("SetRow {", 'SetRow { title: qsTr("Zorblax planted control"); sub: qsTr("x") }\n        SetRow {', 1))
expect(root, 1, "unindexed control fails", "component-level controls")
shutil.rmtree(root)

# planted stale entry: an index entry whose label is nowhere on its page
root = fresh()
edit(root + "/SettingsIndex.qml", lambda s: s.replace("readonly property var controls: [",
     'readonly property var controls: [\n        { key: "mouse", kind: "control", label: qsTranslate("SetPageMouse", "Vanished stale label"), sub: "" },', 1))
expect(root, 1, "stale entry fails", "stale index entries")
shutil.rmtree(root)

# prose baseline: lowering it below today's count must fail (the ratchet works)
root = fresh()
open(root + "/scripts/settings-index-baseline.json", "w").write('{"prose_missing_max": 1}')
expect(root, 1, "grown prose count fails", "prose-only")
shutil.rmtree(root)
sys.exit(1 if fails else 0)
