#!/usr/bin/env python3
"""PRP-0025 / T-0029: HardwareCaps may poll `nyxus-hwcaps --json` only while a surface that shows it can be seen.

The live shell was caught starting `python3 /usr/local/bin/nyxus-hwcaps --json` every 4 s with no Settings
page on screen: the watch was an integer counter (watch() +1 / unwatch() -1), and one unpaired call kept it
above zero for ever. It is now an id-keyed set, and each Settings page holds its own key in a "caps-watch"
block bound to the page's visibility AND its destruction.

Part 1 runs the REAL quickshell/HardwareCaps.qml in the real QML engine (qmltestrunner, offscreen), with the
caps-watch block CUT OUT OF the real SetPagePower.qml and SetPageHardware.qml, beside stand-ins for Bus and the
Quickshell / Quickshell.Io modules. The stand-in Process counts every probe it is asked to start and runs
nothing, so no helper ever runs and nothing touches the disk. Proved there:
  · nothing watches -> nothing runs;
  · watch(key) twice is one watcher; unwatch(key) of a key not held does nothing; the count never goes
    below zero; the empty key (a block that has not taken its key yet) does nothing;
  · the legacy no-key watch()/unwatch() is idempotent too (the open replayed twice, closed once: 0 left);
  · the timer stops the moment the last key leaves: no probe after that;
  · two copies of a page hold two keys: closing one never stops the other; a key is taken once;
  · 25 hide/show cycles of a page leave one key when shown and none when hidden; shown again probes at once;
  · destruction drops the key whether the page was shown or hidden, and only its own key;
  · inside a real Window: hiding the window (Settings keeps its page 30 s) or the page drops the key;
  · the diagnostic: keys held while neither Settings nor Hardware is open -> ONE warning naming them; none
    while an owner is open.
Part 2 reads the tree: both pages carry the one caps-watch block (identical but for its name), and every other
HardwareCaps.watch / unwatch / want call in quickshell/ is the one reviewed legacy caller.

    python3 tests/test_prp0025_hwcaps_watchers.py [worktree]       exit 0 = PASS
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

WT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
QS = os.path.join(WT, "quickshell")
# Qt 6 only: /usr/bin/qmltestrunner on Arch is qt5-declarative's
RUNNER = next((r for r in (shutil.which("qmltestrunner6"), "/usr/lib/qt6/bin/qmltestrunner") if r and os.access(r, os.X_OK)), None)

# The binding the caps-watch block uses: Part 1 runs it against a real Window, Part 2 checks the pages carry it.
SHOWN = "page.visible && page.Window.window !== null && page.Window.window.visible"

FILES = {
    "imports/Quickshell/qmldir": "module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\nSingleton 1.0 Singleton.qml\n",
    "imports/Quickshell/Singleton.qml": "import QtQuick\nItem { }\n",
    "imports/Quickshell/Quickshell.qml": """pragma Singleton
import QtQuick
QtObject {
    property int spawns: 0          // probes the stand-in Process was asked to start
    function env(n) { return n === "PATH" ? "/usr/bin" : ""; }
}
""",
    "imports/Quickshell/Io/qmldir": "module Quickshell.Io\nProcess 1.0 Process.qml\nStdioCollector 1.0 StdioCollector.qml\n",
    # Runs nothing. A probe "finishes" on the next turn of the event loop with a small document.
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
        if (p.command.indexOf("--json") >= 0)
            Quickshell.spawns = Quickshell.spawns + 1;
        Qt.callLater(function () {
            if (p.stdout) { p.stdout.text = '{"machine": {}}'; p.stdout.streamFinished(); }
            p.running = false;
            p.exited(0);
        });
    }
}
""",
    "imports/Quickshell/Io/StdioCollector.qml": "import QtQuick\nQtObject { property string text: \"\"; signal streamFinished() }\n",
    "shell/qmldir": "singleton HardwareCaps 1.0 HardwareCaps.qml\nsingleton Bus 1.0 Bus.qml\n"
                    "PowerPage 1.0 PowerPage.qml\nHardwarePage 1.0 HardwarePage.qml\n",
    "shell/Bus.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool settingsOpen: true; property bool hardwareOpen: false }\n",
    "tests/tst_prp0025.qml": """import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    id: top
    width: 64; height: 64

    Component { id: powerC; PowerPage { } }
    Component { id: hwC; HardwarePage { } }
    Component {
        id: winC
        Window {
            id: win
            width: 64; height: 64
            visible: true
            property alias pg: pp
            PowerPage { id: pp; anchors.fill: parent }
        }
    }

    function spawns() { return Quickshell.spawns; }

    TestCase {
        name: "HwCapsWatchers"
        when: windowShown

        function init() {
            var keys = HardwareCaps.watcherKeys();
            for (var i = 0; i < keys.length; i++)
                HardwareCaps.unwatch(keys[i]);
            HardwareCaps.pollMs = 120;
            HardwareCaps.leakGraceMs = 300;
            HardwareCaps._hiddenSince = 0;
            HardwareCaps._leakWarned = false;
            HardwareCaps.leakNote = "";
            Bus.settingsOpen = true;
            Bus.hardwareOpen = false;
            wait(60);
            Quickshell.spawns = 0;
        }

        function test_01_nothing_watches_nothing_runs() {
            compare(HardwareCaps.watchers, 0);
            wait(600);
            compare(spawns(), 0, "no watcher: no probe");
        }

        function test_02_watch_is_idempotent() {
            verify(HardwareCaps.watch("a"), "first watch adds the key");
            verify(!HardwareCaps.watch("a"), "second watch of the same key adds nothing");
            compare(HardwareCaps.watchers, 1);
            verify(HardwareCaps.unwatch("a"));
            verify(!HardwareCaps.unwatch("a"), "unwatch of a key not held does nothing");
            verify(!HardwareCaps.unwatch("never-held"));
            compare(HardwareCaps.watchers, 0, "never below zero");
            verify(HardwareCaps.watch("b"));
            compare(HardwareCaps.watchers, 1, "a stray unwatch earlier cannot eat a later watcher");
            HardwareCaps.unwatch("b");
            verify(!HardwareCaps.watch(""), "the empty key (not taken yet) adds nothing");
            verify(!HardwareCaps.want("", true));
            compare(HardwareCaps.watchers, 0);
        }

        function test_03_legacy_unkeyed_pair_is_exact() {
            // Hardware.qml's onOpenChanged: an open replayed twice (AppWindow.replayOpen), then one close.
            HardwareCaps.watch();
            HardwareCaps.watch();
            compare(HardwareCaps.watchers, 1);
            HardwareCaps.unwatch();
            compare(HardwareCaps.watchers, 0, "the old counter was left at 1 here and polled for ever");
            var s = spawns();
            wait(600);
            compare(spawns(), s, "and nothing polls afterwards");
        }

        function test_04_timer_polls_then_stops_at_zero() {
            HardwareCaps.watch("p");
            wait(700);
            verify(spawns() >= 3, "polls while watched (" + spawns() + ")");
            HardwareCaps.unwatch("p");
            wait(50);
            var s = spawns();
            wait(700);
            compare(spawns(), s, "the last key left: the timer stopped");
        }

        function test_05_two_copies_hold_two_keys() {
            var a = powerC.createObject(top);
            var b = powerC.createObject(top);
            verify(a.key !== "" && b.key !== "" && a.key !== b.key, a.key + " / " + b.key);
            verify(a.key.indexOf("settings-power#") === 0, a.key);
            compare(HardwareCaps.watchers, 2);
            var bKey = b.key;
            a.destroy();
            wait(30);
            compare(HardwareCaps.watchers, 1);
            verify(HardwareCaps.watching(bKey), "closing one copy kept the other's readings");
            var c = hwC.createObject(top);
            verify(c.key.indexOf("settings-hardware#") === 0, c.key);
            compare(b.key, bKey, "a key is taken once: another page arriving does not move it");
            compare(HardwareCaps.watchers, 2);
            b.destroy(); c.destroy();
            wait(30);
            compare(HardwareCaps.watchers, 0);
        }

        function test_06_hide_show_cycles_leave_nothing() {
            var comps = [powerC, hwC];
            for (var j = 0; j < comps.length; j++) {
                var w = comps[j].createObject(top);
                compare(HardwareCaps.watchers, 1);
                for (var i = 0; i < 25; i++) {
                    w.visible = false;
                    compare(HardwareCaps.watchers, 0, "hidden, cycle " + i);
                    w.visible = true;
                    compare(HardwareCaps.watchers, 1, "shown, cycle " + i);
                }
                w.visible = false;
                wait(50);
                var s = spawns();
                wait(600);
                compare(spawns(), s, "hidden: nothing polls");
                w.visible = true;
                verify(spawns() > s, "shown again: a fresh probe at once, not a reading from before");
                w.destroy();
                wait(30);
                compare(HardwareCaps.watchers, 0);
            }
        }

        function test_07_destroy_drops_only_its_own_key() {
            HardwareCaps.watch("other-surface");
            var shown = powerC.createObject(top);
            var hidden = hwC.createObject(top, { visible: false });
            compare(HardwareCaps.watchers, 2, "a page built hidden holds nothing");
            shown.destroy(); hidden.destroy();
            wait(30);
            compare(HardwareCaps.watchers, 1);
            verify(HardwareCaps.watching("other-surface"));
            HardwareCaps.unwatch("other-surface");
        }

        function test_08_page_in_a_real_window() {
            var win = winC.createObject(top);
            tryCompare(win, "visible", true);
            tryCompare(HardwareCaps, "watchers", 1);
            win.visible = false;
            tryCompare(HardwareCaps, "watchers", 0, 2000, "window hidden (Settings keeps its page 30 s): no watcher");
            var s = spawns();
            wait(500);
            compare(spawns(), s, "nothing polls behind the hidden window");
            win.visible = true;
            tryCompare(HardwareCaps, "watchers", 1, 2000, "window shown again");
            win.pg.visible = false;
            tryCompare(HardwareCaps, "watchers", 0, 2000, "the page itself hidden (another page chosen)");
            win.pg.visible = true;
            tryCompare(HardwareCaps, "watchers", 1);
            win.destroy();
            tryCompare(HardwareCaps, "watchers", 0, 2000, "destroyed while shown");
        }

        function test_09_diagnostic_when_no_owner_is_open() {
            Bus.settingsOpen = false;
            Bus.hardwareOpen = false;
            ignoreWarning(new RegExp("HardwareCaps: still polling .*forgotten#"));
            var k = HardwareCaps.newKey("forgotten");
            HardwareCaps.watch(k);
            tryVerify(function () { return HardwareCaps.leakNote !== ""; }, 3000, "the leak is reported");
            verify(HardwareCaps.leakNote.indexOf(k) >= 0, HardwareCaps.leakNote);
            verify(HardwareCaps.leakNote.indexOf("PRP-0025") >= 0);
            HardwareCaps.leakNote = "";
            wait(700);
            compare(HardwareCaps.leakNote, "", "said ONCE, not every poll");
            HardwareCaps.unwatch(k);
        }

        function test_10_no_diagnostic_while_an_owner_is_open() {
            Bus.settingsOpen = false;
            Bus.hardwareOpen = true;
            HardwareCaps.watch("hardware-app");
            wait(900);
            compare(HardwareCaps.leakNote, "", "the Hardware app is open: polling is wanted");
            HardwareCaps.unwatch("hardware-app");
        }
    }
}
""",
}

# Part 2 ------------------------------------------------------------------------------------------------------------
BLOCK = re.compile(r"    // caps-watch: begin\..*?    // caps-watch: end\n", re.S)
PAGES = {"SetPagePower.qml": "settings-power", "SetPageHardware.qml": "settings-hardware"}
CALL = re.compile(r"HardwareCaps\.(watch|unwatch|want)\s*\(([^)]*)\)")
# Reviewed callers outside the caps-watch blocks. Hardware.qml (the Hardware app) pairs a no-key watch() on open with a
# no-key unwatch() on close; both map to the one idempotent "anonymous" key, so an open replayed twice cannot leak.
LEGACY = {"Hardware.qml": {("watch", ""), ("unwatch", "")}}


def page_blocks():
    """{page file: its caps-watch block}, or raise AssertionError naming what is wrong."""
    out = {}
    for page, name in PAGES.items():
        with open(os.path.join(QS, page), encoding="utf-8") as f:
            found = BLOCK.findall(f.read())
        assert len(found) == 1, f"quickshell/{page}: expected one caps-watch block, found {len(found)}"
        assert f'HardwareCaps.newKey("{name}")' in found[0], f"quickshell/{page}: the block's key is not named {name!r}"
        out[page] = found[0]
    return out


def static_checks():
    fails = []
    try:
        blocks = page_blocks()
        norm = {p: b.replace(PAGES[p], "@NAME@") for p, b in blocks.items()}
        if len(set(norm.values())) != 1:
            fails.append("quickshell/SetPagePower.qml / SetPageHardware.qml: the caps-watch blocks differ (other than the name)")
        if ("readonly property bool shown: " + SHOWN) not in blocks["SetPagePower.qml"]:
            fails.append(f"caps-watch: `shown` is not `{SHOWN}`")
        for need in ("Component.onDestruction: HardwareCaps.unwatch(capsWatch.key)",
                     "onShownChanged: HardwareCaps.want(capsWatch.key, capsWatch.shown)"):
            if need not in blocks["SetPagePower.qml"]:
                fails.append(f"caps-watch: missing `{need}`")
    except AssertionError as e:
        fails.append(str(e))
    for root, dirs, files in os.walk(QS):
        dirs[:] = [d for d in dirs if d not in ("tests", "i18n", "__pycache__")]
        for name in files:
            if not name.endswith(".qml") or name == "HardwareCaps.qml":
                continue
            path = os.path.join(root, name)
            with open(path, encoding="utf-8") as f:
                text = f.read()
            if name in PAGES:
                text = BLOCK.sub(lambda m: "\n" * m.group(0).count("\n"), text)
            for m in CALL.finditer(text):
                call = (m.group(1), m.group(2).strip())
                if call not in LEGACY.get(name, set()):
                    line = text.count("\n", 0, m.start()) + 1
                    fails.append(f"{os.path.relpath(path, WT)}:{line}: HardwareCaps.{call[0]}({call[1]}) outside a caps-watch "
                                 "block: hold the watch with the block (own key, dropped when hidden and on destruction)")
    with open(os.path.join(QS, "HardwareCaps.qml"), encoding="utf-8") as f:
        caps = f.read()
    if re.search(r"watchers\s*\+=|watchers\s*-\s*1|watchers\s*=\s*Math\.max", caps):
        fails.append("quickshell/HardwareCaps.qml: the integer watcher counter is back")
    if not re.search(r"running:\s*caps\.watchers\s*>\s*0", caps):
        fails.append("quickshell/HardwareCaps.qml: the poll timer must run only while watchers > 0")
    return fails


def page_stub(block):
    # The block as it sits in the page: a child of the page root, which is `id: page`.
    return ("import QtQuick\n\nItem {\n    id: page\n    width: 32; height: 32\n"
            "    readonly property string key: capsWatch.key\n\n" + block + "}\n")


def main():
    rc = 0
    fails = static_checks()
    for f in fails:
        print("FAIL  " + f)
    print(("FAIL" if fails else "PASS") + f"  static: callers and page bindings ({len(fails)} problem(s))")
    if fails:
        rc = 1
    if not RUNNER:
        print("SKIP  qmltestrunner (Qt 6) not installed: the engine part did not run")
        return rc
    with tempfile.TemporaryDirectory(prefix="prp0025.") as t:
        for rel, body in FILES.items():
            path = os.path.join(t, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as f:
                f.write(body)
        shutil.copy(os.path.join(QS, "HardwareCaps.qml"), os.path.join(t, "shell", "HardwareCaps.qml"))
        try:
            blocks = page_blocks()
        except AssertionError as e:
            print(f"FAIL  engine: {e}")
            return 1
        for stub, page in (("PowerPage.qml", "SetPagePower.qml"), ("HardwarePage.qml", "SetPageHardware.qml")):
            with open(os.path.join(t, "shell", stub), "w", encoding="utf-8") as f:
                f.write(page_stub(blocks[page]))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
        r = subprocess.run([RUNNER, "-import", os.path.join(t, "imports"), "-input", os.path.join(t, "tests", "tst_prp0025.qml")],
                           env=env, capture_output=True, text=True, timeout=180)
        out = r.stdout + r.stderr
        print(out)
        ok = r.returncode == 0 and "Totals:" in out and " 0 failed" in out
        print(("PASS" if ok else f"FAIL (rc={r.returncode})") + "  engine: HardwareCaps + the pages' caps-watch blocks under qmltestrunner")
        if not ok:
            rc = 1
    print("PASS" if rc == 0 else "FAIL")
    return rc


if __name__ == "__main__":
    sys.exit(main())
