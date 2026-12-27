#!/usr/bin/env python3
"""T-0117 (W2-32): multi-finger touchpad gestures, Settings > Mouse & touchpad.

The real functions are cut out of SetPageMouse.qml, HyprApply.qml and HyprCompat.qml and run under node, with
stand-ins for the settings store. No compositor, no live config, nothing written outside a temp folder.

  compat   the 0.56 `keyword gesture` lines and their 0.57 `hl.gesture` translation
  applier  which lines ride in the batch: nothing until chosen, unset before add, off, reset, restart, reload
  page     reading the config's gestures, what each switch shows, the picture board, the three presets
  wiring   the slot table against the shipped config, the commands the gestures run, the Reset row

Run: python3 -I -B tests/test_touchpad_gestures.py     (or pytest; needs node, a few seconds)
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
PAGE = (QS / "SetPageMouse.qml").read_text(encoding="utf-8")
APPLY = (QS / "HyprApply.qml").read_text(encoding="utf-8")
COMPAT = (QS / "HyprCompat.qml").read_text(encoding="utf-8")

SLOT_KEYS = ["touchpad_gesture_ws3", "touchpad_gesture_taskview", "touchpad_gesture_desktop",
             "touchpad_gesture_ws4", "touchpad_gesture_start"]
TASKVIEW = "qs ipc call nyxus taskview"
START = "qs ipc call nyxus launcher"


def function(src, name):
    """`function name(args) { … }` as written at the file's first indent level."""
    m = re.search(r"^    function %s\([^)\n]*\) \{.*$" % re.escape(name), src, re.M)
    if not m:
        raise AssertionError("function %s is not in the file" % name)
    line = m.group(0)
    if line.rstrip().endswith("}") and line.count("{") == line.count("}"):
        return line
    end = src.index("\n    }\n", m.end())
    return src[m.start():end + len("\n    }")]


def prop(src, name):
    """The value of `readonly property var name: …`, over as many lines as its brackets stay open."""
    m = re.search(r"^    (?:readonly )?property var %s: " % re.escape(name), src, re.M)
    if not m:
        raise AssertionError("property %s is not in the file" % name)
    depth = 0
    for i in range(m.end(), len(src)):
        c = src[i]
        depth += c in "([{"
        depth -= c in ")]}"
        if c == "\n" and depth == 0:
            return src[m.end():i]
    raise AssertionError("property %s never closes" % name)


def slots_js():
    return prop(APPLY, "gestureSlots")


PRELUDE = r"""
"use strict";
const assert = require("assert");
String.prototype.arg = function (v) { return this.replace(/%\d/, String(v)); };
const qsTr = (s) => s;
const warnings = [];
const log = console.log;
const quiet = { warn: (m) => warnings.push(String(m)), log: log };
let doc = {};
const SettingsStore = {
    value: (k, d) => (doc[k] === undefined || doc[k] === null ? d : doc[k]),
    boolValue: (k, d) => { const v = SettingsStore.value(k, d); return v === true || v === "true" || v === 1; },
    setValue: (k, v) => { doc[k] = v; },
    setValues: (o) => { Object.assign(doc, o); },
    clearValues: (keys) => { for (const k of keys) delete doc[k]; },
};
"""


def compat_js():
    names = ["luaStr", "luaValue", "_key", "_configStmts", "_num", "monitorTable", "animationTable", "_callStmt",
             "gestureKeyword", "gestureStmt", "batchCommand", "_ws", "_splitSel", "_win", "toLua"]
    body = "\n".join(function(COMPAT, n) for n in names)
    return ("const HyprCompat = (function (console) {\n"
            "const compat = { lua: false, _renames: %s, _monExtra: %s };\n%s\n"
            "Object.assign(compat, { %s });\nreturn compat;\n})(quiet);\n"
            % (prop(COMPAT, "_renames"), prop(COMPAT, "_monExtra"), body, ", ".join(names)))


def apply_js():
    return ("const applier = { gestureSlots: %s, _gestureSent: {}, _lastBatch: '', _batchDirty: false };\n"
            "%s\n%s\n" % (slots_js(), function(APPLY, "_gestureBatch"), function(APPLY, "_flushBatch")))


def page_js():
    names = ["_gestureWords", "_gestureHow", "_inConfig", "_blocked", "_isOurs", "_slotOn", "_paused",
             "_slotShort", "_slotCaption", "_setAll", "_asShipped"]
    body = "\n".join(function(PAGE, n) for n in names)
    return ("const HyprApply = { gestureSlots: %s };\n"
            "const page = { gestures: [], _dirNames: %s };\n%s\n"
            "Object.assign(page, { %s });\n"
            "function board() %s\n"
            "const slot = (key) => HyprApply.gestureSlots.find((s) => s.key === 'touchpad_gesture_' + key);\n"
            "const config = (...lines) => { page.gestures = lines.map((l) => page._gestureWords(l)).filter(Boolean); };\n"
            % (slots_js(), prop(PAGE, "_dirNames"), body, ", ".join(names), prop(PAGE, "gestureBoard")))


class Node(unittest.TestCase):
    parts = ()

    def node(self, script):
        node = shutil.which("node")
        if not node:
            self.skipTest("node is not installed")
        src = PRELUDE + "".join(p() for p in self.parts) + script
        with tempfile.TemporaryDirectory() as d:
            f = os.path.join(d, "t.js")
            with open(f, "w", encoding="utf-8") as fh:
                fh.write(src)
            r = subprocess.run([node, f], capture_output=True, text=True, timeout=30, cwd=d)
        self.assertEqual(r.returncode, 0, r.stderr[-3000:])
        return r.stdout


class Compat(Node):
    parts = (compat_js,)

    def test_056_lines(self):
        self.node(r"""
const g = { fingers: 3, dir: "up", action: "exec", command: "qs ipc call nyxus taskview" };
assert.strictEqual(HyprCompat.gestureKeyword(g, true),
    "keyword gesture 3, up, dispatcher, exec, qs ipc call nyxus taskview");
assert.strictEqual(HyprCompat.gestureKeyword(g, false), "keyword gesture 3, up, unset");
assert.strictEqual(HyprCompat.gestureKeyword({ fingers: 4, dir: "horizontal", action: "workspace" }, true),
    "keyword gesture 4, horizontal, workspace");
const batch = HyprCompat.gestureKeyword(g, false) + " ; " + HyprCompat.gestureKeyword(g, true);
assert.deepStrictEqual(HyprCompat.batchCommand(batch), ["hyprctl", "--batch", batch]);
""")

    def lua_chunk(self):
        return self.node(r"""
HyprCompat.lua = true;
const g = { fingers: 3, dir: "up", action: "exec", command: "qs ipc call nyxus taskview" };
const w = { fingers: 4, dir: "horizontal", action: "workspace" };
const argv = HyprCompat.batchCommand(["keyword input:sensitivity 0.000", HyprCompat.gestureKeyword(g, false),
    HyprCompat.gestureKeyword(g, true), HyprCompat.gestureKeyword(w, true)].join(" ; "));
assert.strictEqual(argv.length, 3);
assert.ok(argv[2].startsWith("eval "), argv[2]);
log(argv[2].slice(5));
""").strip()

    def test_057_translation(self):
        lua = self.lua_chunk()
        self.assertNotIn(";", lua, "a ';' would split the chunk inside hyprctl --batch")
        self.assertNotIn("keyword", lua)
        self.assertNotIn('["gesture"]', lua, "gesture is a call, not a config option")
        unset = 'pcall(hl.gesture, { fingers = 3, direction = "up", action = "unset" })'
        add = 'action = function() hl.exec_cmd("%s") end }' % TASKVIEW
        self.assertIn(unset, lua)
        self.assertIn(add, lua)
        self.assertLess(lua.index(unset), lua.index(add), "unset has to run before the add")
        self.assertNotIn("local ok, m = " + unset, lua, "an empty slot's unset must not count as a failure")
        self.assertIn('{ fingers = 4, direction = "horizontal", action = "workspace" }', lua)
        self.assertIn('["input.sensitivity"] = 0.000', lua)

    def test_057_chunk_compiles(self):
        luac = shutil.which("luac")
        if not luac:
            self.skipTest("luac is not installed")
        with tempfile.TemporaryDirectory() as d:
            f = os.path.join(d, "chunk.lua")
            with open(f, "w", encoding="utf-8") as fh:
                fh.write(self.lua_chunk())
            r = subprocess.run([luac, "-p", f], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_unknown_action_is_dropped_and_said(self):
        self.node(r"""
assert.strictEqual(HyprCompat.gestureStmt("3, up, teleport"), "");
assert.strictEqual(HyprCompat.gestureStmt("nonsense"), "");
assert.strictEqual(warnings.length, 2);
""")


class Applier(Node):
    parts = (compat_js, apply_js)

    HELPERS = r"""
const lines = () => { const s = _gestureBatch(); return s === "" ? [] : s.split(" ; ").map((l) => l.replace("keyword gesture ", "")); };
const UP = "3, up, dispatcher, exec, qs ipc call nyxus taskview";
const WS3 = "3, horizontal, workspace";
"""

    def run_js(self, script):
        self.node(self.HELPERS + script)

    def test_nothing_until_chosen(self):
        self.run_js(r"""
assert.deepStrictEqual(lines(), []);
doc = { touchpad_natural_scroll: true, mouse_sensitivity: 0.5 };
assert.deepStrictEqual(lines(), []);
""")

    def test_on_unsets_then_adds_and_is_repeatable(self):
        self.run_js(r"""
doc = { touchpad_gesture_taskview: true };
assert.deepStrictEqual(lines(), ["3, up, unset", UP]);
assert.deepStrictEqual(lines(), ["3, up, unset", UP]);
""")

    def test_all_slots(self):
        self.run_js(r"""
for (const s of applier.gestureSlots) doc[s.key] = true;
assert.deepStrictEqual(lines(), [
    "3, horizontal, unset", WS3,
    "3, up, unset", UP,
    "3, down, unset", "3, down, dispatcher, exec, nyxus-show-desktop",
    "4, horizontal, unset", "4, horizontal, workspace",
    "4, pinch, unset", "4, pinch, dispatcher, exec, qs ipc call nyxus launcher"]);
""")

    def test_off_only_unsets(self):
        self.run_js(r"""
doc = { touchpad_gesture_ws3: false, touchpad_gesture_start: false };
assert.deepStrictEqual(lines(), ["3, horizontal, unset", "4, pinch, unset"]);
""")

    def test_reset_takes_ours_away_and_puts_the_shipped_one_back(self):
        self.run_js(r"""
doc = { touchpad_gesture_ws3: false, touchpad_gesture_taskview: true };
lines();
doc = {};
assert.deepStrictEqual(lines(), ["3, horizontal, unset", WS3, "3, up, unset"]);
assert.deepStrictEqual(lines(), [], "once");
assert.deepStrictEqual(applier._gestureSent, {});
""")

    def test_reset_after_a_shell_restart(self):
        self.run_js(r"""
// a new shell knows nothing: the stored choice is applied at start-up, so a later Reset can still undo it
doc = { touchpad_gesture_desktop: true };
applier._gestureSent = {};
lines();
doc = {};
assert.deepStrictEqual(lines(), ["3, down, unset"]);
""")

    def test_reload_forgets(self):
        handler = APPLY[APPLY.index('event.name === "configreloaded"'):]
        self.assertIn("applier._gestureSent = ({});", handler[:handler.index("applier.apply();")])

    def test_batch_carries_the_lines_and_is_not_resent(self):
        self.run_js(r"""
const sent = [];
const batch = { running: false, set command(c) { sent.push(c[2]); } };
applier._batch = () => "keyword input:sensitivity 0.000";
applier._gestureBatch = _gestureBatch;
const flush = () => { batch.running = false; _flushBatch(); };
flush();
assert.deepStrictEqual(sent, ["keyword input:sensitivity 0.000"]);
doc = { touchpad_gesture_ws4: true };
flush();
flush();
assert.deepStrictEqual(sent.slice(1),
    ["keyword input:sensitivity 0.000 ; keyword gesture 4, horizontal, unset ; keyword gesture 4, horizontal, workspace"]);
""")

    def test_keys_are_ones_the_applier_reapplies_for(self):
        prefixes = json.loads(re.sub(r"\s+", " ", prop(APPLY, "_ownPrefixes").rstrip(";")))
        for key in SLOT_KEYS:
            self.assertTrue(any(key.startswith(p) for p in prefixes), key)


class Page(Node):
    parts = (page_js,)

    def test_reads_config_lines(self):
        self.node(r"""
const w = (l) => page._gestureWords(l);
assert.strictEqual(w("gesture = 3, horizontal, workspace").title, "3-finger swipe sideways");
assert.strictEqual(w("  gesture = 3, horiz, workspace  # the shipped one").dir, "horizontal");
assert.strictEqual(w("gesture = 3, u, fullscreen").dir, "up");
const m = w("gesture = 3, up, mod:SUPER, close");
assert.strictEqual(m.mod, true);
assert.strictEqual(m.act, "close");
assert.strictEqual(w("gesture = 4, down, scale:1.5, float").scaled, true);
assert.strictEqual(w("gesture = 3, up, dispatcher, exec, qs ipc call nyxus taskview").command, "qs ipc call nyxus taskview");
for (const bad of ["gesture = 3, up, unset", "gesture = 3, up", "gesture = x, up, close", ""])
    assert.strictEqual(w(bad), null, bad);
""")

    def test_switches_show_the_config_until_something_is_chosen(self):
        self.node(r"""
config("gesture = 3, horizontal, workspace");
assert.deepStrictEqual(HyprApply.gestureSlots.map((s) => page._slotOn(s)), [true, false, false, false, false]);
doc = { touchpad_gesture_ws3: false, touchpad_gesture_start: true };
assert.deepStrictEqual(HyprApply.gestureSlots.map((s) => page._slotOn(s)), [false, false, false, false, true]);
doc = {};
config("gesture = 3, up, dispatcher, exec, qs ipc call nyxus taskview");
assert.strictEqual(page._slotOn(slot("taskview")), true);
config("gesture = 3, up, close");
assert.strictEqual(page._slotOn(slot("taskview")), false);
assert.strictEqual(page._slotCaption(slot("taskview")), "Your configuration sets this to: Closes the window");
""")

    def test_a_config_gesture_that_cannot_be_replaced(self):
        self.node(r"""
const blocked = () => HyprApply.gestureSlots.map((s) => page._blocked(s));
config("gesture = 3, vertical, fullscreen");
assert.deepStrictEqual(blocked(), [false, true, true, false, false]);
config("gesture = 3, swipe, move");
assert.deepStrictEqual(blocked(), [true, true, true, false, false]);
config("gesture = 4, pinch, scale:2, close");
assert.deepStrictEqual(blocked(), [false, false, false, false, true]);
config("gesture = 3, vertical, mod:SUPER, close", "gesture = 3, horizontal, workspace");
assert.deepStrictEqual(blocked(), [false, false, false, false, false]);
config("gesture = 3, vertical, fullscreen");
doc = { touchpad_gesture_taskview: true };
assert.strictEqual(page._slotOn(slot("taskview")), false);
assert.match(page._slotCaption(slot("taskview")), /own configuration already uses/);
""")

    def test_three_finger_drag_pauses_three_finger_swipes(self):
        self.node(r"""
doc = { touchpad_drag_3fg: true, touchpad_gesture_taskview: true, touchpad_gesture_ws4: true };
assert.strictEqual(page._slotCaption(slot("taskview")), "Paused while Three-finger drag is on");
assert.strictEqual(page._slotCaption(slot("ws4")), "Switches workspace");
assert.deepStrictEqual(board().filter((t) => t.on).map((t) => t.title), ["4-finger swipe sideways"]);
""")

    def test_board(self):
        self.node(r"""
const on = () => board().filter((t) => t.on).map((t) => t.n + " " + t.dir);
config("gesture = 3, horizontal, workspace");
assert.strictEqual(board().length, 5);
assert.deepStrictEqual(on(), ["3 horizontal"]);
page._setAll(true);
assert.deepStrictEqual(on(), ["3 horizontal", "3 up", "3 down", "4 horizontal", "4 pinch"]);
page._setAll(false);
assert.deepStrictEqual(on(), []);
doc = {};
config("gesture = 3, horizontal, workspace", "gesture = 3, up, close", "gesture = 2, pinch, float");
assert.strictEqual(board().length, 6, "a config gesture on a slot is shown once; any other is added");
assert.strictEqual(board().find((t) => t.dir === "up").sub, "Closes the window");
assert.strictEqual(board().find((t) => t.n === 2).on, true);
""")

    def test_presets(self):
        self.node(r"""
page._setAll(true);
assert.deepStrictEqual(Object.keys(doc), %s);
assert.ok(Object.values(doc).every((v) => v === true));
page._setAll(false);
assert.ok(Object.values(doc).every((v) => v === false));
doc.touchpad_dwt = true;
page._asShipped();
assert.deepStrictEqual(doc, { touchpad_dwt: true });
""" % json.dumps(SLOT_KEYS))


class Wiring(Node):
    parts = ()

    def slots(self):
        return json.loads(self.node("console.log(JSON.stringify(%s));" % slots_js()))

    def test_the_presets_are_the_specified_ones(self):
        got = {s["key"]: (s["fingers"], s["dir"], s["action"], s["command"], s["shipped"]) for s in self.slots()}
        self.assertEqual(got, {
            "touchpad_gesture_ws3": (3, "horizontal", "workspace", "", True),
            "touchpad_gesture_taskview": (3, "up", "exec", TASKVIEW, False),
            "touchpad_gesture_desktop": (3, "down", "exec", "nyxus-show-desktop", False),
            "touchpad_gesture_ws4": (4, "horizontal", "workspace", "", False),
            "touchpad_gesture_start": (4, "pinch", "exec", START, False),
        })

    def test_shipped_slot_matches_the_config(self):
        conf = (REPO / "hypr" / "hyprland.conf").read_text(encoding="utf-8")
        in_conf = [re.sub(r"\s+", "", l.split("=", 1)[1]) for l in conf.splitlines() if re.match(r"\s*gesture\s*=", l)]
        shipped = ["%d,%s,%s" % (s["fingers"], s["dir"], s["action"]) for s in self.slots() if s["shipped"]]
        self.assertEqual(in_conf, shipped)

    def test_the_commands_exist(self):
        shell = (QS / "shell.qml").read_text(encoding="utf-8")
        for s in self.slots():
            command = s["command"]
            if not command:
                continue
            self.assertNotRegex(command, r"[;,]")
            ipc = re.fullmatch(r"qs ipc call nyxus (\w+)", command)
            if ipc:
                self.assertRegex(shell, r"function %s\(\)" % ipc.group(1))
            else:
                self.assertTrue(os.access(REPO / "bin" / command, os.X_OK), command)

    def test_reset_row_covers_the_gestures(self):
        keys = re.search(r"SetResetRow\s*\{[^}]*keys:\s*\[([^\]]+)\]", PAGE, re.S).group(1)
        for key in SLOT_KEYS + ["touchpad_natural_scroll"]:
            self.assertIn('"%s"' % key, keys)

    def test_the_page_is_interactive_and_writes_no_config(self):
        self.assertIn("model: HyprApply.gestureSlots", PAGE)
        self.assertIn("SettingsStore.setValue(slotRow.modelData.key, v)", PAGE)
        self.assertRegex(PAGE, r'SetSwitch \{ key: "touchpad_natural_scroll"; defaultValue: false')
        self.assertNotRegex(PAGE, r'"keyword"|hyprctl keyword|"--batch"')


if __name__ == "__main__":
    unittest.main()
