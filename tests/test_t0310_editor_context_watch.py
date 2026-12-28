#!/usr/bin/env python3
"""T-0310 regression tests for ContextMenu (PRP-0491), HardwareCaps (PRP-0480), and UpdateWatch (PRP-0482).

Runs real QML components under Qt 6 qmltestrunner (offscreen) with lightweight module stand-ins so no
external commands run and nothing touches the user's home or system state:
  1. ContextMenu.qml (PRP-0491):
     - Full-screen dismiss MouseArea accepts onPressed (swallowing the closing click) and closes ONLY on
       onReleased / onCanceled, keeping the input mask non-empty while the button is still held down so
       the Wayland button release is not lost and the next click underneath lands immediately.
  2. HardwareCaps.qml (PRP-0480):
     - Probe command is bounded by `timeout` and still includes `--json` (preserving PRP-0025 invariants).
     - After a successful probe, a later empty stdout, invalid JSON, non-zero exit, exit 124 timeout,
       exit 127 missing helper, or hung probe caught by the watchdog explicitly clears stale hardware state
       (`probed = false`, `doc = {}`, `busy = false`) and sets `lastError` instead of silently returning.
     - Subsequent refresh after a timeout/failure recovers cleanly.
  3. UpdateWatch.qml (PRP-0482):
     - `restartProc` command is bounded by `timeout`.
     - After a successful restart check (`restartNeeded = true`), a later unreadable/empty/bad-JSON answer,
       non-zero exit, exit 124 timeout, or hung process caught by `restartWatchdog` clears stale
       `restartNeeded` / `restartWhat` / `restartSig` / `restartReasons` and sets `restartFailed = true`.
     - Subsequent `checkRestart()` after a timeout recovers cleanly.

    python3 tests/test_t0310_editor_context_watch.py [worktree]    exit 0 = PASS
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

WT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
QS = os.path.join(WT, "quickshell")
RUNNER = next(
    (r for r in (shutil.which("qmltestrunner6"), "/usr/lib/qt6/bin/qmltestrunner") if r and os.access(r, os.X_OK)),
    None,
)

STATIC_OK = True


def check(cond, msg):
    global STATIC_OK
    print(("PASS  " if cond else "FAIL  ") + msg)
    if not cond:
        STATIC_OK = False


def run_static_checks():
    ctx = open(os.path.join(QS, "ContextMenu.qml"), encoding="utf-8").read()
    m = re.search(r"    MouseArea\s*\{.*?\n    \}", ctx, re.S)
    check(m is not None, "ContextMenu.qml: dismiss MouseArea found")
    if m:
        block = m.group(0)
        check("onPressed: Menu.close()" not in block, "ContextMenu.qml: does not close on press")
        check("onReleased: Menu.close()" in block, "ContextMenu.qml: closes on release")
        check("onCanceled: Menu.close()" in block, "ContextMenu.qml: closes on cancel")

    hw = open(os.path.join(QS, "HardwareCaps.qml"), encoding="utf-8").read()
    check('"timeout"' in hw and '"--json"' in hw, "HardwareCaps.qml: prober bounded with timeout and keeps --json")
    check("id: probeWatchdog" in hw, "HardwareCaps.qml: probeWatchdog timer present")

    uw = open(os.path.join(QS, "UpdateWatch.qml"), encoding="utf-8").read()
    m_rp = re.search(r"Process\s*\{\s*id:\s*restartProc.*?Timer\s*\{\s*id:\s*restartWatchdog", uw, re.S)
    check(m_rp is not None, "UpdateWatch.qml: restartProc paired with restartWatchdog timer")
    if m_rp:
        check('"timeout"' in m_rp.group(0), "UpdateWatch.qml: restartProc command bounded with timeout")


FILES = {
    "imports/Quickshell/qmldir": (
        "module Quickshell\n"
        "singleton Quickshell 1.0 Quickshell.qml\n"
        "Singleton 1.0 Singleton.qml\n"
        "Scope 1.0 Scope.qml\n"
        "PanelWindow 1.0 PanelWindow.qml\n"
        "Region 1.0 Region.qml\n"
        "ExclusionMode 1.0 ExclusionMode.qml\n"
        "singleton DesktopEntries 1.0 DesktopEntries.qml\n"
    ),
    "imports/Quickshell/Singleton.qml": "import QtQuick\nItem { }\n",
    "imports/Quickshell/Scope.qml": "import QtQuick\nItem { }\n",
    "imports/Quickshell/ExclusionMode.qml": "import QtQuick\nQtObject { enum Mode { Ignore = 0 } }\n",
    "imports/Quickshell/Region.qml": "import QtQuick\nQtObject { property real width: 0; property real height: 0 }\n",
    "imports/Quickshell/PanelWindow.qml": (
        "import QtQuick\n"
        "Item {\n"
        "    property color color: 'transparent'\n"
        "    property int exclusionMode: 0\n"
        "    property var mask: null\n"
        "}\n"
    ),
    "imports/Quickshell/DesktopEntries.qml": "pragma Singleton\nimport QtQuick\nQtObject { function byId(x) { return null; } }\n",
    "imports/Quickshell/Quickshell.qml": """pragma Singleton
import QtQuick
QtObject {
    property var nextReply: ({})        // { mode: "ok"|"empty"|"badjson"|"exit"|"hang"|"nostart", code: 0, text: "" }
    property var lastCommand: []
    property int spawns: 0
    function env(n) { return n === "PATH" ? "/usr/bin" : n === "HOME" ? "/tmp" : ""; }
    function shellPath(rel) { return "/tmp/" + rel; }
    function execDetached(cmd) { }
}
""",
    "imports/Quickshell/Io/qmldir": (
        "module Quickshell.Io\n"
        "Process 1.0 Process.qml\n"
        "StdioCollector 1.0 StdioCollector.qml\n"
        "SplitParser 1.0 SplitParser.qml\n"
        "FileView 1.0 FileView.qml\n"
        "IpcHandler 1.0 IpcHandler.qml\n"
    ),
    "imports/Quickshell/Io/Process.qml": """import QtQuick
import Quickshell
QtObject {
    id: p
    property bool running: false
    property var command: []
    property var stdout: null
    property var stderr: null
    signal exited(int code)
    onRunningChanged: {
        if (!p.running)
            return;
        var cmd = p.command || [];
        var isHw = cmd.indexOf("--json") >= 0;
        var isRestart = cmd.indexOf("restartneeded") >= 0;
        if (!isHw && !isRestart) {
            Qt.callLater(function () { p.running = false; p.exited(0); });
            return;
        }
        Quickshell.spawns = Quickshell.spawns + 1;
        Quickshell.lastCommand = cmd;
        var rep = Quickshell.nextReply || { mode: "ok", code: 0, text: "{}" };
        if (rep.mode === "hang")
            return;                     // stays running until watchdog stops it
        if (rep.mode === "nostart") {
            Qt.callLater(function () { p.running = false; });   // drops running without exited
            return;
        }
        Qt.callLater(function () {
            if (!p.running)
                return;
            if (p.stdout) {
                p.stdout.text = rep.text !== undefined ? String(rep.text) : "";
                p.stdout.streamFinished();
            }
            p.running = false;
            p.exited(rep.code !== undefined ? rep.code : 0);
        });
    }
}
""",
    "imports/Quickshell/Io/StdioCollector.qml": "import QtQuick\nQtObject { property string text: ''; signal streamFinished() }\n",
    "imports/Quickshell/Io/SplitParser.qml": "import QtQuick\nQtObject { signal read(string text) }\n",
    "imports/Quickshell/Io/FileView.qml": (
        "import QtQuick\n"
        "QtObject {\n"
        "    property string path: ''\n"
        "    property bool blockLoading: false\n"
        "    property bool printErrors: false\n"
        "    property bool watchChanges: false\n"
        "    signal loaded()\n"
        "    signal loadFailed()\n"
        "    signal fileChanged()\n"
        "    function reload() {}\n"
        "    function text() { return ''; }\n"
        "    function setText(t) {}\n"
        "}\n"
    ),
    "imports/Quickshell/Io/IpcHandler.qml": "import QtQuick\nQtObject { property string target: '' }\n",
    "imports/Quickshell/Wayland/qmldir": (
        "module Quickshell.Wayland\n"
        "WlrLayershell 1.0 WlrLayershell.qml\n"
        "WlrLayer 1.0 WlrLayer.qml\n"
        "WlrKeyboardFocus 1.0 WlrKeyboardFocus.qml\n"
        "IdleMonitor 1.0 IdleMonitor.qml\n"
    ),
    "imports/Quickshell/Wayland/WlrLayershell.qml": """import QtQuick
QtObject {
    id: wlr
    property int layer: 0
    property int keyboardFocus: 0
    property string namespace: ""
    function qmlAttachedProperties(obj) { return wlr; }
}
""",
    "imports/Quickshell/Wayland/WlrLayer.qml": "pragma Singleton\nimport QtQuick\nQtObject { readonly property int Overlay: 3 }\n",
    "imports/Quickshell/Wayland/WlrKeyboardFocus.qml": "pragma Singleton\nimport QtQuick\nQtObject { readonly property int None: 0; readonly property int Exclusive: 1 }\n",
    "imports/Quickshell/Wayland/IdleMonitor.qml": "import QtQuick\nQtObject { property int timeout: 300; property bool respectInhibitors: true; property bool isIdle: false }\n",
    "imports/Quickshell/Hyprland/qmldir": "module Quickshell.Hyprland\nsingleton Hyprland 1.0 Hyprland.qml\n",
    "imports/Quickshell/Hyprland/Hyprland.qml": "pragma Singleton\nimport QtQuick\nQtObject { signal rawEvent(var event) }\n",
    # Shell stand-ins alongside real HardwareCaps.qml, UpdateWatch.qml, ContextMenu.qml, MenuModel.js
    "shell/qmldir": (
        "singleton HardwareCaps 1.0 HardwareCaps.qml\n"
        "singleton UpdateWatch 1.0 UpdateWatch.qml\n"
        "singleton Bus 1.0 Bus.qml\n"
        "singleton Prefs 1.0 Prefs.qml\n"
        "singleton SettingsStore 1.0 SettingsStore.qml\n"
        "singleton Theme 1.0 Theme.qml\n"
        "singleton Menu 1.0 Menu.qml\n"
        "singleton Tasks 1.0 Tasks.qml\n"
        "MenuCard 1.0 MenuCard.qml\n"
        "ContextMenu 1.0 ContextMenu.qml\n"
    ),
    "shell/Bus.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool settingsOpen: true
    property bool hardwareOpen: false
    property bool launcherOpen: false
    signal sessionEndSkipped(string id, var names, string why)
    function openSettings(k) {}
    function togglePower() {}
    function addToDesktop(a, b, c) {}
    function announceWith(a, b, c, d, e, f, g) {}
    function toastProgress(a, b, c, d, e) {}
    function requestSessionEnd(id) {}
    function requestSessionEndPlanned(id) {}
}
""",
    "shell/Prefs.qml": "pragma Singleton\nimport QtQuick\nQtObject { property string timeFmt: 'HH:mm' }\n",
    "shell/SettingsStore.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool loaded: true
    property var vals: ({})
    function boolValue(k, d) { return vals[k] !== undefined ? !!vals[k] : d; }
    function numberValue(k, d) { return vals[k] !== undefined ? Number(vals[k]) : d; }
    function stringValue(k, d) { return vals[k] !== undefined ? String(vals[k]) : d; }
    function setValue(k, v) { var n = Object.assign({}, vals); n[k] = v; vals = n; }
}
""",
    "shell/Theme.qml": """pragma Singleton
import QtQuick
QtObject {
    property int durQuick: 120
    property int wMenu: 220
    property int s2: 8
    property int s5: 20
    property int chromeH: 48
    function openMs(o) { return 80; }
    function openCurve(o) { return [0.2, 0.0, 0.0, 1.0, 1.0, 1.0]; }
}
""",
    "shell/Menu.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool open: false
    property var items: []
    property real anchorX: 100
    property real anchorY: 100
    property string title: ""
    property string titleIcon: ""
    property int nonce: 0
    function openAt(x, y, entries, screen, label, icon) {
        items = entries || []; anchorX = x; anchorY = y; title = label || ""; titleIcon = icon || "";
        nonce += 1; open = true;
    }
    function close() { open = false; }
}
""",
    "shell/Tasks.qml": "pragma Singleton\nimport QtQuick\nQtObject {}\n",
    "shell/MenuCard.qml": """import QtQuick
Item {
    width: 180; height: 120
    property var entries: []
    property string title: ""
    property string titleIcon: ""
    property real hostX: 0
    property real hostY: 0
    property real boundsW: 0
    property real boundsFloor: 0
    property real edgeGap: 0
    property real maxHeight: 0
    property var subLayer: null
    property var rows: []
    property int currentIndex: -1
    property var sub: null
    signal picked(var entry)
    signal trailPicked(var entry)
    signal dismissRequested()
    function reset() {}
    function handleKey(k, t, m, r) { return false; }
    MouseArea { anchors.fill: parent }
}
""",
    "tests/tst_t0310.qml": """import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    id: root
    width: 480; height: 320

    // Underlying target button sitting behind the overlay (at 20, 20)
    property int underPresses: 0
    property int underClicks: 0
    MouseArea {
        id: underArea
        x: 10; y: 10; width: 60; height: 60
        onPressed: root.underPresses += 1
        onClicked: root.underClicks += 1
    }

    // Real ContextMenu overlay (with WlrLayershell stripped for offscreen Item test)
    ContextMenu {
        id: ctx
        anchors.fill: parent
    }

    TestCase {
        name: "T0310"
        when: windowShown

        function test_01_contextmenu_dismiss_on_release_not_press() {
            root.underPresses = 0;
            root.underClicks = 0;
            Menu.openAt(200, 140, [{ label: "Copy" }], null, "Test");
            verify(Menu.open, "menu is open");
            verify(ctx.mask.width > 0 && ctx.mask.height > 0, "input mask active while open");

            // Press outside the card (directly over underArea at 30, 30):
            // menu MUST stay open while button is down, keeping mask active AND swallowing the press
            mousePress(root, 30, 30, Qt.LeftButton);
            verify(Menu.open, "PRP-0491: menu stays open during press so button release is not dropped");
            verify(ctx.mask.width > 0 && ctx.mask.height > 0, "mask stays mapped until button release");
            compare(root.underPresses, 0, "closing press is swallowed and does not hit underneath");

            // Release: now menu closes and mask drops to 0
            mouseRelease(root, 30, 30, Qt.LeftButton);
            verify(!Menu.open, "menu closes on release");
            compare(ctx.mask.width, 0, "mask cleared after release");
            compare(root.underClicks, 0, "closing click still swallowed on release");

            // Next click at 30, 30 reaches the underlying window immediately (no lost click!)
            // Wait for lingerT fade-out (durQuick + 80 = 200ms) or check mask=0 right away:
            // under Qt Quick visibility, wait for ctx.visible to drop or verify mask is 0
            tryCompare(ctx, "visible", false, 1000);
            mouseClick(root, 30, 30, Qt.LeftButton);
            compare(root.underClicks, 1, "next click after release-dismiss arrives cleanly");
        }

        function test_02_contextmenu_right_button_and_cancel() {
            Menu.openAt(200, 140, [{ label: "Copy" }], null, "Test");
            mousePress(root, 30, 30, Qt.RightButton);
            verify(Menu.open, "right-click press keeps menu open until release");
            mouseRelease(root, 30, 30, Qt.RightButton);
            verify(!Menu.open, "right-click release closes menu");

            // Find the dismiss MouseArea and emit canceled() to verify onCanceled closes the menu
            Menu.openAt(200, 140, [{ label: "Copy" }], null, "Test");
            var dismiss = null;
            for (var i = 0; i < ctx.children.length; i++) {
                var ch = ctx.children[i];
                if (ch && ch.acceptedButtons !== undefined && typeof ch.canceled === "function") {
                    dismiss = ch;
                    break;
                }
            }
            verify(dismiss !== null, "dismiss MouseArea located");
            dismiss.canceled();
            verify(!Menu.open, "onCanceled closes menu");
        }

        function test_03_hwcaps_timeout_and_failure_clears_stale_state() {
            HardwareCaps.probeWatchdogMs = 120;
            var goodDoc = JSON.stringify({
                machine: { vendor: "Test", product: "Box" },
                cpufreq: { epp: "balance_performance", epp_available: ["performance", "balance_performance"], writable: true },
                tools: { pkexec: true }
            });

            // 1. Good probe populates state and verifies timeout + --json in command
            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000);
            compare(HardwareCaps.lastError, "");
            verify(HardwareCaps.canSetEpp, "good probe enables EPP");
            verify(Quickshell.lastCommand.indexOf("timeout") >= 0, "PRP-0480: prober command uses timeout");
            verify(Quickshell.lastCommand.indexOf("--json") >= 0, "PRP-0025: prober command retains --json");

            // 2. Later probe returns EMPTY stdout (exit 0) -> must clear stale state, not silently return
            Quickshell.nextReply = { mode: "empty", code: 0, text: "" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", false, 1000);
            verify(!HardwareCaps.canSetEpp, "empty probe clears stale switches");
            verify(HardwareCaps.lastError.length > 0, "empty probe records error");
            compare(HardwareCaps.busy, false, "busy cleared");

            // 3. Re-probe good, then fail with non-zero exit (1)
            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000);

            Quickshell.nextReply = { mode: "exit", code: 1, text: "" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", false, 1000);
            verify(!HardwareCaps.canSetEpp, "exit 1 after good probe clears stale switches");
            verify(HardwareCaps.lastError.indexOf("1") >= 0, "exit code named in lastError: " + HardwareCaps.lastError);

            // 4. Re-probe good, then timeout exit code 124
            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000);

            Quickshell.nextReply = { mode: "exit", code: 124, text: "" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", false, 1000);
            verify(HardwareCaps.lastError.indexOf("time") >= 0, "exit 124 reports timeout: " + HardwareCaps.lastError);

            // 5. Re-probe good, then invalid JSON
            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000);

            Quickshell.nextReply = { mode: "badjson", code: 0, text: "{broken" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", false, 1000);
            verify(!HardwareCaps.canSetEpp, "bad JSON clears stale switches");
            verify(HardwareCaps.lastError.indexOf("JSON") >= 0, "bad JSON sets lastError");

            // 6. Re-probe good, then HANG -> watchdog aborts, clears stale state, and subsequent probe recovers
            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000);

            Quickshell.nextReply = { mode: "hang" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", false, 1500, "watchdog clears stale state on hung probe");
            compare(HardwareCaps.busy, false, "watchdog clears busy");
            verify(HardwareCaps.lastError.indexOf("time") >= 0, "watchdog sets timeout error");

            Quickshell.nextReply = { mode: "ok", code: 0, text: goodDoc };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "probed", true, 1000, "recovers cleanly after timeout");
            compare(HardwareCaps.lastError, "");

            // 7. Exit 127 sets helperMissing
            Quickshell.nextReply = { mode: "exit", code: 127, text: "" };
            HardwareCaps.refresh();
            tryCompare(HardwareCaps, "helperMissing", true, 1000);
            compare(HardwareCaps.probed, false);
        }

        function test_04_updatewatch_restart_timeout_and_no_stale_state() {
            UpdateWatch.restartWatchdogMs = 120;
            var needDoc = JSON.stringify({
                ok: true,
                needed: true,
                what: "the kernel",
                sig: "linux-6.12",
                reasons: [{ what: "the kernel", detail: "updated" }],
                shell_only: false
            });

            // 1. Good check sets restartNeeded and uses timeout in command
            Quickshell.nextReply = { mode: "ok", code: 0, text: needDoc };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartNeeded", true, 1000);
            compare(UpdateWatch.restartWhat, "the kernel");
            compare(UpdateWatch.restartChecked, true);
            compare(UpdateWatch.restartFailed, false);
            verify(Quickshell.lastCommand.indexOf("timeout") >= 0, "PRP-0482: restartProc command uses timeout");

            // 2. Unreadable answer ({ ok: false }) clears stale state instead of preserving it
            ignoreWarning(new RegExp("\\\\[UpdateWatch\\\\] restart check"));
            Quickshell.nextReply = { mode: "ok", code: 0, text: JSON.stringify({ ok: false }) };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartFailed", true, 1000);
            compare(UpdateWatch.restartNeeded, false, "unreadable answer clears stale restartNeeded");
            compare(UpdateWatch.restartWhat, "", "clears stale restartWhat");
            compare(UpdateWatch.restartReasons.length, 0, "clears stale restartReasons");
            compare(UpdateWatch.restartChecked, false);

            // 3. Good check again, then exit 124 timeout -> clears stale state
            Quickshell.nextReply = { mode: "ok", code: 0, text: needDoc };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartNeeded", true, 1000);

            ignoreWarning(new RegExp("\\\\[UpdateWatch\\\\] restart check"));
            Quickshell.nextReply = { mode: "exit", code: 124, text: "" };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartFailed", true, 1000);
            compare(UpdateWatch.restartNeeded, false, "exit 124 clears stale restartNeeded");

            // 4. Good check again, then HANG -> restartWatchdog aborts and clears stale state; recovery works
            Quickshell.nextReply = { mode: "ok", code: 0, text: needDoc };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartNeeded", true, 1000);

            ignoreWarning(new RegExp("\\\\[UpdateWatch\\\\] restart check"));
            Quickshell.nextReply = { mode: "hang" };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartFailed", true, 1500, "watchdog fires on hung restartProc");
            compare(UpdateWatch.restartNeeded, false, "watchdog clears stale restartNeeded");
            compare(UpdateWatch.restartWhat, "");

            // 5. Subsequent checkRestart succeeds cleanly (process not stuck)
            Quickshell.nextReply = { mode: "ok", code: 0, text: needDoc };
            UpdateWatch.checkRestart();
            tryCompare(UpdateWatch, "restartNeeded", true, 1000, "recovers cleanly after watchdog timeout");
            compare(UpdateWatch.restartFailed, false);
            compare(UpdateWatch.restartChecked, true);
        }
    }
}
""",
}


def strip_wlr_attached(src):
    # PanelWindow stub is an Item; strip layer-shell-only lines (WlrLayershell.* and boolean anchors)
    # so the real ContextMenu.qml runs inside offscreen qmltestrunner.
    out = []
    skip = False
    for line in src.splitlines(keepends=True):
        if re.match(r"\s*anchors\s*\{\s*top:\s*true;", line):
            continue
        if re.match(r"\s*WlrLayershell\.", line):
            rhs = line.split(":", 1)[1] if ":" in line else ""
            skip = "?" in rhs and ":" not in rhs
            continue
        if skip:
            skip = False
            continue
        out.append(line)
    return "".join(out)


def main():
    run_static_checks()
    rc = 0 if STATIC_OK else 1
    if not RUNNER:
        print("FAIL  qmltestrunner (Qt 6) not installed")
        return 1
    with tempfile.TemporaryDirectory(prefix="t0310.", dir=os.environ.get("TMPDIR")) as td:
        for rel, body in FILES.items():
            p = os.path.join(td, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w", encoding="utf-8") as f:
                f.write(body)
        for name in ("HardwareCaps.qml", "UpdateWatch.qml", "MenuModel.js"):
            shutil.copy(os.path.join(QS, name), os.path.join(td, "shell", name))
        ctx_src = open(os.path.join(QS, "ContextMenu.qml"), encoding="utf-8").read()
        with open(os.path.join(td, "shell", "ContextMenu.qml"), "w", encoding="utf-8") as f:
            f.write(strip_wlr_attached(ctx_src))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
        r = subprocess.run(
            [RUNNER, "-import", os.path.join(td, "imports"), "-input", os.path.join(td, "tests", "tst_t0310.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=120,
        )
        out = r.stdout + r.stderr
        print(out)
        ok = r.returncode == 0 and "Totals:" in out and " 0 failed" in out
        print(("PASS" if ok else f"FAIL (rc={r.returncode})") + "  engine: ContextMenu + HardwareCaps + UpdateWatch under qmltestrunner")
        if not ok:
            rc = 1
    print("PASS" if rc == 0 else "FAIL")
    return rc


if __name__ == "__main__":
    sys.exit(main())
