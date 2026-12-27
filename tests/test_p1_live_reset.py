#!/usr/bin/env python3
"""T-0044 / PRP-0059: a Reset reaches the running shell, not only settings.json.

SettingsStore.clearValues() and resetAll() take keys OUT of the file. Prefs reads the file through a JsonAdapter, which
only assigns the keys it finds, so a removed key kept its old value until the shell was restarted.

The real Prefs and SettingsStore run headless (Qt's offscreen platform, own HOME and runtime folder, no window). Every
key Prefs declares is set to something else, read back through Prefs, and reset, so a key added later is covered too.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

ENTRY = r"""
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var first: ({})
    property var other: ({})
    function snap(o) { var r = {}; for (var k in o) if (k !== "objectName" && typeof o[k] !== "function") r[k] = (o[k] !== null && typeof o[k] === "object") ? root.snap(o[k]) : o[k]; return r; }
    function change(o) { var r = {}; for (var k in o) { var v = o[k], t = typeof v;
        r[k] = t === "boolean" ? !v : t === "number" ? v + 1 : t === "string" ? v + "x" : t === "object" && v !== null ? root.change(v) : v; } return r; }
    function diff(a, b) { var out = []; for (var k in b) if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) out.push(k); return out; }
    function now() { return root.snap(Prefs._stored); }
    function say(step, o) { o.step = step; console.log("RESET " + JSON.stringify(o)); }
    function put(text) { raw.setText(text); }
    FileView { id: raw; path: Quickshell.env("HOME") + "/.config/nyxus/settings.json"; printErrors: false; blockWrites: true }
    property var plan: [
        function () { root.first = root.now(); root.other = root.change(root.first);
                      root.say("start", { keys: Object.keys(root.first).length, font: root.first.font_scale }); SettingsStore.boolValue("x", false); },
        function () { var n = root.now(); root.say("own-file", { font: n.font_scale, lock: n.power.lock_secs }); SettingsStore.setValues(root.other); },
        function () { root.say("set", { read: Prefs._settingsRead, notSet: root.diff(root.now(), root.other) }); SettingsStore.clearValues(["font_scale", "power"]); },
        function () { var n = root.now(); root.say("two", { font: [n.font_scale, root.first.font_scale], power: root.diff(n.power, root.first.power),
                          lost: root.diff(n, root.other).filter(k => k !== "font_scale" && k !== "power") });
                      SettingsStore.clearValues(Object.keys(root.first)); },
        function () { root.say("cleared", { left: root.diff(root.now(), root.first) }); SettingsStore.setValues(root.other); },
        function () { root.say("set-again", { notSet: root.diff(root.now(), root.other) }); SettingsStore.resetAll(); },
        function () { root.say("reset-all", { left: root.diff(root.now(), root.first) });
                      root.put(JSON.stringify({ schema_version: 5, font_scale: 1.2, power: { lock_secs: 77 } })); },
        function () { var n = root.now(); root.say("by-hand", { font: n.font_scale, lock: n.power.lock_secs, saver: [n.power.saver_secs, root.first.power.saver_secs] });
                      root.put("{ damaged"); },
        function () { var n = root.now(); root.say("damaged", { font: n.font_scale, lock: n.power.lock_secs }); root.put(JSON.stringify({ schema_version: 5, font_scale: null })); },
        function () { var n = root.now(); root.say("null", { font: [n.font_scale, root.first.font_scale] }); },
        function () { Qt.quit(); }
    ]
    property int at: 0
    Timer { interval: 1300; running: true; repeat: true; onTriggered: root.plan[root.at++]() }
}
"""

def main() -> int:
    qs = next((p for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) for p in [os.path.join(d or ".", "qs")]
               if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256)), None)
    if not qs:
        ok(False, "qs is not installed, so nothing could be run"); return 1
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1rs-"))
    try:
        tree = work / "tree"
        shutil.copytree(repo / "quickshell", tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_reset.qml").write_text(ENTRY, encoding="utf-8")
        (work / "h/.config/nyxus").mkdir(parents=True); (work / "r").mkdir(mode=0o700)
        # as on every real desktop, the shell starts with a settings file that is not all defaults
        (work / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "font_scale": 1.4, "power": {"lock_secs": 55}}))
        env = {"PATH": os.environ.get("PATH", "/usr/bin"), "LANG": "C.UTF-8", "HOME": str(work / "h"), "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen",
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look")}   # PRP-0102
        r = subprocess.run(["timeout", "-k", "5", "50", qs, "-p", str(tree / "zz_reset.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    o = {d["step"]: d for d in (json.loads(m.group(1)) for m in re.finditer(r"RESET (\{.*\})", log))}
    if len(o) != 10:
        ok(False, "all 10 readings came back (%d)\n%s" % (len(o), log[-1500:])); return 1
    src = (repo / "quickshell/Prefs.qml").read_text(encoding="utf-8")
    declared = len(re.findall(r"(?m)^            property \w+\s+\w+:", src[src.index("JsonAdapter {"):]))
    ok(o["start"]["keys"] == declared > 100 and o["set"]["read"] is True, "all %d keys Prefs declares are tried (%d)" % (declared, o["start"]["keys"]))
    ok(o["start"]["font"] == 1 and o["own-file"]["font"] == 1.4 and o["own-file"]["lock"] == 55, "it is built on the shipped defaults and then reads a file that differs from them, so a saved value is never taken for a default (%s)" % o["own-file"])
    ok(o["set"]["notSet"] == [], "every key Prefs declares follows a change (%s)" % o["set"]["notSet"])
    ok(o["two"]["font"][0] == o["two"]["font"][1] and o["two"]["power"] == [], "a page's Reset: its keys are back to their defaults in the running shell, a group (`power`) too (%s)" % o["two"])
    ok(o["two"]["lost"] == [], "and no other key moved (%s)" % o["two"]["lost"])
    ok(o["cleared"]["left"] == [], "every key comes back to its default when it is cleared (%s)" % o["cleared"]["left"])
    ok(o["set-again"]["notSet"] == [] and o["reset-all"]["left"] == [], "Reset all settings: the same, after everything was changed again (%s)" % o["reset-all"]["left"])
    ok(o["by-hand"]["font"] == 1.2 and o["by-hand"]["lock"] == 77 and o["by-hand"]["saver"][0] == o["by-hand"]["saver"][1], "half a group in the file: what is there counts, the rest is default (%s)" % o["by-hand"])
    ok(o["damaged"]["font"] == 1.2 and o["damaged"]["lock"] == 77, "a damaged file changes nothing in the running shell (%s)" % o["damaged"])
    ok(o["null"]["font"][0] == o["null"]["font"][1], "null counts as not set, as it does in SettingsStore.value() (%s)" % o["null"])
    return 1 if bad else 0

rc = main()
print("\ntest_p1_live_reset: %s" % ("PASS" if rc == 0 else "FAIL (%d)" % bad))
sys.exit(rc)
