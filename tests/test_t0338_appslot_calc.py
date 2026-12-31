#!/usr/bin/env python3
"""T-0338: Regression tests for PRP-0581 (AppSlot sync Component.Ready stall) and
PRP-0421 (Calculator short-window layout at 860x560).

Both test suites run the REAL QML files offscreen in Quickshell (isolated temp HOME,
XDG_RUNTIME_DIR, sealed PATH, no session/system D-Bus):

  1. PRP-0581 (quickshell/AppSlot.qml):
     - Cold and pre-cached local QML loads where Qt.createComponent(src, Component.Asynchronous, ...)
       returns Component.Ready synchronously must NOT stall in slot._pend = true;
       slot.build() and slot.run(fn) reach ready === true and flush queued callbacks.
     - Synchronous Component.Error does not leave _pend stuck true or holdReason() === "building".
     - prepMs pre-compile timer and buildNow()/now() synchronous path stay healthy.

  2. PRP-0421 (quickshell/Calculator.qml):
     - At 860x560 (shortWin: win.height < 620):
         * Programmer mode folds baseBlock into one compact bar with all 4 base pills
           (HEX, DEC, OCT, BIN) clickable + active base value shown, raising Programmer
           keypad key heights from ~8 px to >= 22 px.
         * Scientific mode hides tapeRibbon so digit keys stay readable (>= 20 px).
         * Standard mode keeps its 1-row tapeRibbon visible.
     - At 400x560 (narrow + short):
         * Compact baseBlock pills + active value (including 64-bit BIN) fit cleanly
           without clipping outside bounds and Programmer keys stay >= 20 px.
     - At 400x720 (default / tall, !shortWin):
         * Programmer mode keeps the full 4-row stacked baseBlock and tall keys (>= 30 px).
         * Scientific mode keeps tapeRibbon visible and tall keys (>= 34 px).
"""
import json
import os
import pathlib
import re
import resource
import shutil
import subprocess
import tempfile
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def real_bin(tool):
    """Find the real executable, skipping TRIPWIRE test stubs."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin", "/usr/local/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as fh:
                    if b"TRIPWIRE" not in fh.read(256):
                        return p
        except OSError:
            pass
    return None


APPSLOT_SHELL_FILES = {
    "qmldir": (
        "singleton Bus 1.0 Bus.qml\n"
        "singleton AppPolicy 1.0 AppPolicy.qml\n"
        "AppSlot 1.0 AppSlot.qml\n"
    ),
    "Bus.qml": (
        "pragma Singleton\n"
        "import Quickshell\n"
        "Singleton {\n"
        "    property bool loginSkyWait: false\n"
        "    property bool fastOpen: false\n"
        "}\n"
    ),
    "AppPolicy.qml": (
        "pragma Singleton\n"
        "import Quickshell\n"
        "Singleton { property int idleMs: 900000 }\n"
    ),
    "FastApp.qml": (
        "import QtQuick\n"
        "import Quickshell\n"
        "Scope {\n"
        "    id: app\n"
        "    property string tag: \"fast-app\"\n"
        "    property bool slotReady: true\n"
        "    readonly property var ipcDoor: door\n"
        "    QtObject {\n"
        "        id: door\n"
        "        function ping(v) { return \"pong:\" + v; }\n"
        "    }\n"
        "}\n"
    ),
    "BrokenApp.qml": "import QtQuick\nItem { syntax error ((( }\n",
    "shell.qml": r"""import QtQuick
import Quickshell

ShellRoot {
    id: root
    settings.watchFiles: false

    // prepMs huge so prepMs Timer does NOT pre-compile before build()/run() are called
    AppSlot { id: fast1;   target: "fast1";   src: "FastApp.qml";   prepMs: 999999 }
    AppSlot { id: fast2;   target: "fast2";   src: "FastApp.qml";   prepMs: 999999 }
    AppSlot { id: fast3;   target: "fast3";   src: "FastApp.qml";   prepMs: 999999 }
    AppSlot { id: prepped; target: "prepped"; src: "FastApp.qml";   prepMs: 20 }
    AppSlot { id: synced;  target: "synced";  src: "FastApp.qml";   prepMs: 999999 }
    AppSlot { id: broken;  target: "broken";  src: "BrokenApp.qml"; prepMs: 999999 }
    AppSlot { id: broken2; target: "broken2"; src: "BrokenApp.qml"; prepMs: 999999 }

    property var seen: ({
        fast1Cb: "",
        fast2Cb: "",
        probeSyncReady: false,
        fast2CompWasNull: false,
        fast2PendAfterBuild: false,
        fast3Built: false,
        preppedCompReadyBeforeBuild: false,
        preppedBuilt: false,
        syncedReply: "",
        brokenStatusError: false,
        brokenPendAfterError: true,
        brokenHoldAfterError: "unset",
        brokenPendAfterSecond: true,
        broken2StatusError: false,
        broken2PendAfterBuild: true,
        brokenBuildNowBuilt: true,
        brokenPendAfterNow: true
    })

    function report(name, payload) {
        console.log("T338_SLOT " + JSON.stringify({ step: name, data: payload }));
    }

    property int stage: 0
    property int ticks: 0

    Timer {
        id: driver
        interval: 25
        repeat: true
        running: true
        onTriggered: {
            root.ticks += 1;
            if (root.ticks > 400) {
                root.report("timeout", {
                    stage: root.stage,
                    fast1: { built: fast1.built, ready: fast1.ready, pend: fast1._pend },
                    fast2: { built: fast2.built, ready: fast2.ready, pend: fast2._pend },
                    fast3: { built: fast3.built, ready: fast3.ready, pend: fast3._pend },
                    prepped: { built: prepped.built, ready: prepped.ready, pend: prepped._pend },
                    seen: root.seen
                });
                Qt.exit(2);
                return;
            }

            if (root.stage === 0) {
                // Stage 0: cold run() on fast1 before prepMs fires
                fast1.run(function (it) { root.seen.fast1Cb = it.tag + ":1"; });
                root.stage = 1;
                return;
            }
            if (root.stage === 1) {
                if (!fast1.ready || root.seen.fast1Cb === "") return;
                root.report("fast1", {
                    built: fast1.built,
                    ready: fast1.ready,
                    pend: fast1._pend,
                    cb: root.seen.fast1Cb
                });

                // Prove Qt.createComponent(src, Component.Asynchronous, ...) now returns
                // Component.Ready synchronously (cached compilation unit)
                const probe = Qt.createComponent("FastApp.qml", Component.Asynchronous, root);
                root.seen.probeSyncReady = (probe.status === Component.Ready);
                probe.destroy();

                // Stage 2: fresh AppSlot fast2 loads cached FastApp.qml via run() -> build() -> prepare(false)
                root.seen.fast2CompWasNull = (fast2._comp === null);
                fast2.run(function (it) { root.seen.fast2Cb = it.tag + ":2"; });
                root.seen.fast2PendAfterBuild = fast2._pend;

                // Stage 2b: fresh AppSlot fast3 loads cached FastApp.qml via direct build()
                fast3.build();
                root.stage = 2;
                return;
            }
            if (root.stage === 2) {
                if (!fast2.ready || root.seen.fast2Cb === "" || !fast3.ready) return;
                root.seen.fast3Built = fast3.built;
                root.report("cached_sync_ready", {
                    probeSyncReady: root.seen.probeSyncReady,
                    fast2CompWasNull: root.seen.fast2CompWasNull,
                    fast2PendAfterBuild: root.seen.fast2PendAfterBuild,
                    fast2Built: fast2.built,
                    fast2Ready: fast2.ready,
                    fast2PendNow: fast2._pend,
                    fast2Cb: root.seen.fast2Cb,
                    fast3Built: fast3.built,
                    fast3Ready: fast3.ready,
                    fast3PendNow: fast3._pend,
                    fast3Hold: fast3.holdReason()
                });
                root.stage = 3;
                return;
            }
            if (root.stage === 3) {
                // Stage 3: wait for prepped's prepMs timer (20 ms) to pre-compile _comp
                if (prepped._comp === null || prepped._comp.status !== Component.Ready) return;
                root.seen.preppedCompReadyBeforeBuild = true;
                prepped.build();
                root.stage = 4;
                return;
            }
            if (root.stage === 4) {
                if (!prepped.ready) return;
                root.seen.preppedBuilt = prepped.built;

                // Stage 4b: synchronous now() / buildNow() path
                root.seen.syncedReply = synced.now("ping", ["ok"]);

                // Stage 4c: broken component Error handling (start async compile, wait for Component.Error)
                broken.build();
                root.stage = 5;
                return;
            }
            if (root.stage === 5) {
                if (broken._comp === null || broken._comp.status === Component.Loading) return;
                root.seen.brokenStatusError = (broken._comp.status === Component.Error);
                root.seen.brokenPendAfterError = broken._pend;
                root.seen.brokenHoldAfterError = broken.holdReason();

                // Second build() on already-errored slot must keep _pend === false
                broken.build();
                root.seen.brokenPendAfterSecond = broken._pend;

                // Fresh slot loading already-errored BrokenApp.qml
                broken2.build();
                root.stage = 6;
                return;
            }
            if (root.stage === 6) {
                if (broken2._comp === null || broken2._comp.status === Component.Loading) return;
                root.seen.broken2StatusError = (broken2._comp.status === Component.Error);
                root.seen.broken2PendAfterBuild = broken2._pend;

                broken.buildNow();
                root.seen.brokenBuildNowBuilt = broken.built;
                root.seen.brokenPendAfterNow = broken._pend;

                root.report("all_done", {
                    preppedCompReadyBeforeBuild: root.seen.preppedCompReadyBeforeBuild,
                    preppedBuilt: root.seen.preppedBuilt,
                    preppedPend: prepped._pend,
                    syncedReply: root.seen.syncedReply,
                    syncedBuilt: synced.built,
                    syncedPend: synced._pend,
                    brokenBuilt: broken.built,
                    brokenStatusError: root.seen.brokenStatusError,
                    brokenPendAfterError: root.seen.brokenPendAfterError,
                    brokenHoldAfterError: root.seen.brokenHoldAfterError,
                    brokenPendAfterSecond: root.seen.brokenPendAfterSecond,
                    broken2StatusError: root.seen.broken2StatusError,
                    broken2PendAfterBuild: root.seen.broken2PendAfterBuild,
                    brokenBuildNowBuilt: root.seen.brokenBuildNowBuilt,
                    brokenPendAfterNow: root.seen.brokenPendAfterNow
                });
                driver.stop();
                Qt.exit(0);
            }
        }
    }
}
""",
}


CALC_PROBE_QML = r"""import Quickshell
import Quickshell.Io
import QtQuick

ShellRoot {
    id: root
    settings.watchFiles: false

    // Separate FloatingWindow instances so each opens cleanly at its exact target size
    // (Quickshell FloatingWindow applies implicitWidth/implicitHeight while hidden before open).
    property bool openShortWide: false
    property bool openShortNarrow: false
    property bool openTall: false

    Calculator {
        id: calcShortWide
        open: root.openShortWide
        minimumSize: Qt.size(360, 480)
    }
    Calculator {
        id: calcShortNarrow
        open: root.openShortNarrow
        minimumSize: Qt.size(360, 480)
    }
    Calculator {
        id: calcTall
        open: root.openTall
    }

    function walkAll(it, fn) {
        if (!it) return;
        fn(it);
        for (var i = 0; i < it.children.length; ++i) walkAll(it.children[i], fn);
    }

    function findObj(winObj, name) {
        var found = null;
        root.walkAll(winObj.contentItem, function (it) {
            if (!found && it.objectName === name) found = it;
        });
        return found;
    }

    function gridKeyStats(winObj, gridName) {
        var g = root.findObj(winObj, gridName);
        if (!g) return null;
        var heights = [], widths = [], outOfBounds = 0, count = 0;
        var cw = winObj.contentItem.width, ch = winObj.contentItem.height;
        for (var i = 0; i < g.children.length; ++i) {
            var k = g.children[i];
            if (k && k.caption !== undefined && k.visible !== false) {
                count++;
                heights.push(Math.round(k.height));
                widths.push(Math.round(k.width));
                var p = k.mapToItem(winObj.contentItem, 0, 0);
                if (p.x < -1 || p.y < -1 || p.x + k.width > cw + 1 || p.y + k.height > ch + 1) {
                    outOfBounds++;
                }
            }
        }
        return {
            visible: g.visible,
            gridW: Math.round(g.width),
            gridH: Math.round(g.height),
            count: count,
            minH: heights.length ? Math.min.apply(null, heights) : 0,
            maxH: heights.length ? Math.max.apply(null, heights) : 0,
            minW: widths.length ? Math.min.apply(null, widths) : 0,
            outOfBounds: outOfBounds
        };
    }

    function basePillStats(winObj) {
        var names = ["HEX", "DEC", "OCT", "BIN"];
        var out = {};
        var block = root.findObj(winObj, "baseBlock");
        for (var i = 0; i < names.length; ++i) {
            var p = root.findObj(winObj, "basePill_" + names[i]);
            if (!p) { out[names[i]] = null; continue; }
            var pt = block ? p.mapToItem(block, 0, 0) : { x: p.x, y: p.y };
            out[names[i]] = {
                visible: p.visible,
                picked: p.picked === true,
                x: Math.round(pt.x),
                y: Math.round(pt.y),
                w: Math.round(p.width),
                h: Math.round(p.height)
            };
        }
        return out;
    }

    function clickBasePill(winObj, name) {
        var p = root.findObj(winObj, "basePill_" + name);
        if (!p) return false;
        var res = p.resources;
        for (var i = 0; i < res.length; ++i) {
            var r = res[i];
            if (r && r.acceptedButtons === Qt.LeftButton && typeof r.tapped === "function") {
                r.tapped(null, Qt.LeftButton);
                return true;
            }
        }
        return false;
    }

    property var clickResults: ({})

    function clickAndRecord(winObj, name) {
        var ok = root.clickBasePill(winObj, name);
        root.clickResults[name] = ok;
        return ok;
    }

    function snapshot(winObj, tag) {
        var tape = root.findObj(winObj, "tapeRibbon");
        var bb = root.findObj(winObj, "baseBlock");
        var bstack = root.findObj(winObj, "baseStack");
        var bcomp = root.findObj(winObj, "baseCompact");
        var bval = root.findObj(winObj, "baseActiveVal");
        var btxt = root.findObj(winObj, "baseActiveText");
        var stackRows = 0;
        if (bstack) {
            for (var i = 0; i < bstack.children.length; ++i) {
                var c = bstack.children[i];
                if (c && c.picked !== undefined && c.visible !== false) stackRows++;
            }
        }
        var data = {
            tag: tag,
            winW: Math.round(winObj.width),
            winH: Math.round(winObj.height),
            contentW: Math.round(winObj.contentItem.width),
            contentH: Math.round(winObj.contentItem.height),
            mode: winObj.mode,
            shortWin: winObj.shortWin,
            tapeLen: winObj.tape.length,
            tapeMax: winObj.tapeMax,
            tapeVisible: tape ? tape.visible : null,
            tapeH: tape ? Math.round(tape.height) : null,
            pgBase: winObj.pgBase,
            pgWord: winObj.pgWord,
            baseBlockVisible: bb ? bb.visible : null,
            baseBlockW: bb ? Math.round(bb.width) : null,
            baseBlockH: bb ? Math.round(bb.height) : null,
            baseStackVisible: bstack ? bstack.visible : null,
            baseStackRows: stackRows,
            baseCompactVisible: bcomp ? bcomp.visible : null,
            basePills: root.basePillStats(winObj),
            baseActiveValW: bval ? Math.round(bval.width) : null,
            baseActiveValH: bval ? Math.round(bval.height) : null,
            baseActiveText: btxt ? String(btxt.text) : "",
            baseActiveTextW: btxt ? Math.round(btxt.width) : null,
            baseActiveTextContentW: btxt ? Math.round(btxt.contentWidth) : null,
            baseActiveTextContentH: btxt ? Math.round(btxt.contentHeight) : null,
            baseActiveTextTruncated: btxt ? (btxt.truncated === true) : null,
            clickResults: root.clickResults,
            progPad: root.gridKeyStats(winObj, "progPad"),
            mainGrid: root.gridKeyStats(winObj, "mainGrid"),
            sciGrid: root.gridKeyStats(winObj, "sciGrid")
        };
        console.log("T338_CALC " + JSON.stringify(data));
    }

    function openAt(winObj, flagSetter, w, h) {
        // Set exact target size before showing (clearing fitToScreen's offscreen-monitor cap)
        winObj._fitW = 0;
        winObj._fitH = 0;
        winObj._fitMinOn = false;
        winObj.implicitWidth = w;
        winObj.implicitHeight = h;
        flagSetter(true);
    }

    function seedTape(winObj) {
        winObj.setMode("standard");
        winObj.press("C"); winObj.press("2"); winObj.press("+"); winObj.press("2"); winObj.press("=");
        winObj.press("3"); winObj.press("\u00D7"); winObj.press("5"); winObj.press("=");
    }

    property int stepIdx: 0
    property var plan: [
        // 1. Short/wide 860x560 window: Programmer + Scientific + Standard
        [150, function () {
            root.openAt(calcShortWide, function (v) { root.openShortWide = v; }, 860, 560);
            root.seedTape(calcShortWide);
            calcShortWide.setMode("programmer");
            calcShortWide.pgSetWord(64);
            calcShortWide.pgSetBase(16);
            calcShortWide.pgClear();
            calcShortWide.press("F"); calcShortWide.press("F");
        }],
        [300, function () {
            root.snapshot(calcShortWide, "short_860x560_prog_hex");
            root.clickAndRecord(calcShortWide, "DEC");
        }],
        [150, function () {
            root.snapshot(calcShortWide, "short_860x560_prog_dec");
            root.clickAndRecord(calcShortWide, "OCT");
        }],
        [150, function () {
            root.snapshot(calcShortWide, "short_860x560_prog_oct");
            root.clickAndRecord(calcShortWide, "BIN");
        }],
        [150, function () {
            root.snapshot(calcShortWide, "short_860x560_prog_bin");
            root.clickAndRecord(calcShortWide, "HEX");
        }],
        [150, function () {
            root.snapshot(calcShortWide, "short_860x560_prog_back_hex");
            calcShortWide.setMode("scientific");
        }],
        [200, function () {
            root.snapshot(calcShortWide, "short_860x560_sci");
            calcShortWide.setMode("standard");
        }],
        [200, function () {
            root.snapshot(calcShortWide, "short_860x560_std");
            root.openShortWide = false;
        }],

        // 2. Narrow + short 400x560 window: Programmer mode BIN fit
        [150, function () {
            root.openAt(calcShortNarrow, function (v) { root.openShortNarrow = v; }, 400, 560);
            calcShortNarrow.setMode("programmer");
            calcShortNarrow.pgSetWord(64);
            calcShortNarrow.pgSetBase(16);
            calcShortNarrow.pgClear();
            calcShortNarrow.press("F"); calcShortNarrow.press("F");
        }],
        [250, function () {
            root.clickBasePill(calcShortNarrow, "BIN");
        }],
        [150, function () {
            root.snapshot(calcShortNarrow, "short_400x560_prog_bin");
            root.openShortNarrow = false;
        }],

        // 3. Tall/default 400x720 window: Programmer + Scientific
        [150, function () {
            root.openAt(calcTall, function (v) { root.openTall = v; }, 400, 720);
            root.seedTape(calcTall);
            calcTall.setMode("programmer");
            calcTall.pgSetBase(16);
        }],
        [300, function () {
            root.snapshot(calcTall, "tall_400x720_prog");
            calcTall.setMode("scientific");
        }],
        [200, function () {
            root.snapshot(calcTall, "tall_400x720_sci");
            Qt.exit(0);
        }]
    ]

    Timer {
        id: runner
        interval: root.plan[0][0]
        running: true
        onTriggered: {
            var fn = root.plan[root.stepIdx][1];
            fn();
            root.stepIdx += 1;
            if (root.stepIdx < root.plan.length) {
                runner.interval = root.plan[root.stepIdx][0];
                runner.restart();
            }
        }
    }
}
"""


@unittest.skipUnless(real_bin("qs"), "Quickshell (qs) is not installed")
class TestAppSlotSyncReady(unittest.TestCase):
    """PRP-0581: AppSlot.qml must not stall when Qt.createComponent returns Component.Ready synchronously."""

    def test_appslot_sync_ready_and_error_offscreen(self):
        qs = real_bin("qs")
        with tempfile.TemporaryDirectory(prefix="t0338-slot-") as tmp:
            top = pathlib.Path(tmp)
            tree = top / "s"
            tree.mkdir()
            for name in ("home", "x"):
                (top / name).mkdir(mode=0o700)
            for name, text in APPSLOT_SHELL_FILES.items():
                (tree / name).write_text(text, encoding="utf-8")
            for name in ("AppSlot.qml", "AppSlotKeep.js"):
                shutil.copy(QS / name, tree / name)

            env = {
                "HOME": str(top / "home"),
                "XDG_RUNTIME_DIR": str(top / "x"),
                "PATH": "/nonexistent",
                "LANG": "C.UTF-8",
                "QT_QPA_PLATFORM": "offscreen",
                "QT_QUICK_BACKEND": "software",
                "QS_NO_RELOAD_POPUP": "1",
                "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
                "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
            }
            r = subprocess.run(
                [qs, "-p", str(tree / "shell.qml")],
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=30,
                preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (1, 1)),
            )
            log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout.decode("utf-8", "replace"))

        self.assertEqual(r.returncode, 0, f"AppSlot harness failed (rc={r.returncode}):\n{log[-3000:]}")
        events = {}
        for m in re.finditer(r"T338_SLOT (\{.*\})", log):
            obj = json.loads(m.group(1))
            events[obj["step"]] = obj["data"]

        self.assertNotIn("timeout", events, f"AppSlot stalled:\n{events.get('timeout')}\n{log[-2000:]}")
        self.assertIn("fast1", events, log[-2000:])
        self.assertIn("cached_sync_ready", events, log[-2000:])
        self.assertIn("all_done", events, log[-2000:])

        # Cold fast1
        f1 = events["fast1"]
        self.assertTrue(f1["built"])
        self.assertTrue(f1["ready"])
        self.assertFalse(f1["pend"])
        self.assertEqual(f1["cb"], "fast-app:1")

        # Cached synchronous Component.Ready (the exact PRP-0581 bug scenario)
        cs = events["cached_sync_ready"]
        self.assertTrue(
            cs["probeSyncReady"],
            "Expected Qt.createComponent(..., Component.Asynchronous, ...) to return Component.Ready synchronously for cached QML",
        )
        self.assertTrue(cs["fast2CompWasNull"])
        self.assertFalse(cs["fast2PendAfterBuild"], "build() must NOT set _pend=true when prepare(false) succeeds synchronously")
        self.assertTrue(cs["fast2Built"])
        self.assertTrue(cs["fast2Ready"])
        self.assertFalse(cs["fast2PendNow"])
        self.assertEqual(cs["fast2Cb"], "fast-app:2")
        self.assertTrue(cs["fast3Built"])
        self.assertTrue(cs["fast3Ready"])
        self.assertFalse(cs["fast3PendNow"])
        self.assertEqual(cs["fast3Hold"], "")

        # prepMs timer, buildNow/now, and Component.Error clean handling
        ad = events["all_done"]
        self.assertTrue(ad["preppedCompReadyBeforeBuild"])
        self.assertTrue(ad["preppedBuilt"])
        self.assertFalse(ad["preppedPend"])
        self.assertEqual(ad["syncedReply"], "pong:ok")
        self.assertTrue(ad["syncedBuilt"])
        self.assertFalse(ad["syncedPend"])
        self.assertFalse(ad["brokenBuilt"])
        self.assertTrue(ad["brokenStatusError"])
        self.assertFalse(ad["brokenPendAfterError"], "Component.Error must NOT leave _pend stuck true")
        self.assertEqual(ad["brokenHoldAfterError"], "", "Component.Error must NOT report holdReason() === 'building'")
        self.assertFalse(ad["brokenPendAfterSecond"])
        self.assertTrue(ad["broken2StatusError"])
        self.assertFalse(ad["broken2PendAfterBuild"], "Second slot on broken src must NOT leave _pend stuck true")
        self.assertFalse(ad["brokenBuildNowBuilt"])
        self.assertFalse(ad["brokenPendAfterNow"])
        self.assertIn("[AppSlot] broken:", log)


@unittest.skipUnless(real_bin("qs"), "Quickshell (qs) is not installed")
class TestCalculatorShortWindow(unittest.TestCase):
    """PRP-0421: Calculator short-window layout at 860x560 vs normal 400x720."""

    def test_calculator_short_and_tall_window_offscreen(self):
        qs = real_bin("qs")
        with tempfile.TemporaryDirectory(prefix="t0338-calc-") as tmp:
            top = pathlib.Path(tmp)
            tree = top / "quickshell"
            shutil.copytree(
                QS,
                tree,
                ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"),
            )
            home = top / "home"
            rt = top / "x"
            bin_dir = top / "bin"
            for d in (
                home / ".config/nyxus",
                home / ".local/state/nyxus",
                home / ".cache/nyxus",
                rt,
                bin_dir,
            ):
                d.mkdir(parents=True, exist_ok=True)
            rt.chmod(0o700)
            (home / ".config/nyxus/settings.json").write_text(
                '{"schema_version":5,"look_set":"ice"}', encoding="utf-8"
            )
            for tool in ("sh", "bash", "mkdir", "mv", "rm", "true"):
                p = real_bin(tool)
                if p:
                    (bin_dir / tool).symlink_to(p)
            for stub in ("hyprctl", "wl-copy", "wl-paste", "notify-send", "qs"):
                sp = bin_dir / stub
                sp.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
                sp.chmod(0o755)

            entry = tree / "zz_t0338_calc_probe.qml"
            entry.write_text(CALC_PROBE_QML, encoding="utf-8")

            env = {
                "HOME": str(home),
                "XDG_CACHE_HOME": str(home / ".cache"),
                "XDG_RUNTIME_DIR": str(rt),
                "TMPDIR": str(rt),
                "PATH": str(bin_dir),
                "LANG": "C.UTF-8",
                "PYTHONDONTWRITEBYTECODE": "1",
                "QT_QPA_PLATFORM": "offscreen",
                "QT_QUICK_BACKEND": "software",
                "QS_NO_RELOAD_POPUP": "1",
                "NYXUS_LOOK": "ice",
                "NYXUS_LOOK_SOCK": str(top / "no-look.sock"),
                "NYXUS_LOOK_FILE": str(top / "no-look/look"),
                "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
                "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
            }
            r = subprocess.run(
                [qs, "-p", str(entry)],
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                timeout=60,
                preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_CORE, (1, 1)),
            )
            log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout.decode("utf-8", "replace"))

        self.assertEqual(r.returncode, 0, f"Calculator probe failed (rc={r.returncode}):\n{log[-3000:]}")
        snaps = {}
        for m in re.finditer(r"T338_CALC (\{.*\})", log):
            obj = json.loads(m.group(1))
            snaps[obj["tag"]] = obj

        expected = (
            "short_860x560_prog_hex",
            "short_860x560_prog_dec",
            "short_860x560_prog_oct",
            "short_860x560_prog_bin",
            "short_860x560_prog_back_hex",
            "short_400x560_prog_bin",
            "short_860x560_sci",
            "short_860x560_std",
            "tall_400x720_prog",
            "tall_400x720_sci",
        )
        for tag in expected:
            self.assertIn(tag, snaps, f"Missing snapshot {tag}\n{log[-2500:]}")

        # 1. 860x560 Programmer mode (HEX -> DEC -> OCT -> BIN -> HEX)
        p_hex = snaps["short_860x560_prog_hex"]
        self.assertEqual((p_hex["winW"], p_hex["winH"]), (860, 560), p_hex)
        self.assertTrue(p_hex["shortWin"], p_hex)
        self.assertEqual(p_hex["mode"], "programmer")
        self.assertTrue(p_hex["baseBlockVisible"])
        self.assertFalse(p_hex["baseStackVisible"])
        self.assertTrue(p_hex["baseCompactVisible"])
        self.assertLessEqual(p_hex["baseBlockH"], 44, f"Compact baseBlock should be folded (<=44px): {p_hex}")
        self.assertGreaterEqual(p_hex["baseBlockH"], 28, p_hex)

        # All 4 base pills visible, well-sized, ordered left-to-right without overlap
        pills = p_hex["basePills"]
        prev_right = -1
        for name in ("HEX", "DEC", "OCT", "BIN"):
            pill = pills[name]
            self.assertIsNotNone(pill, f"Missing pill {name}")
            self.assertTrue(pill["visible"], f"Pill {name} hidden: {pill}")
            self.assertGreaterEqual(pill["w"], 30, f"Pill {name} too narrow: {pill}")
            self.assertGreaterEqual(pill["h"], 24, f"Pill {name} too short: {pill}")
            self.assertGreater(pill["x"], prev_right, f"Pill {name} overlaps previous pill: {pills}")
            prev_right = pill["x"] + pill["w"]
        self.assertLess(prev_right, p_hex["baseBlockW"], pills)
        self.assertTrue(pills["HEX"]["picked"])
        self.assertFalse(pills["DEC"]["picked"])
        self.assertEqual(p_hex["baseActiveText"], "FF")

        # Programmer keypad keys at 860x560 must be comfortably readable (>= 20 px, up from 8 px!)
        pp = p_hex["progPad"]
        self.assertTrue(pp["visible"])
        self.assertEqual(pp["count"], 29, pp)
        self.assertGreaterEqual(pp["minH"], 22, f"Programmer keys at 860x560 too short: {pp}")
        self.assertEqual(pp["outOfBounds"], 0, f"Programmer keys clipped out of bounds: {pp}")

        # Verify clicking each base pill switches pgBase and updates active value
        p_dec = snaps["short_860x560_prog_dec"]
        self.assertEqual(p_dec["pgBase"], 10)
        self.assertTrue(p_dec["basePills"]["DEC"]["picked"])
        self.assertFalse(p_dec["basePills"]["HEX"]["picked"])
        self.assertEqual(p_dec["baseActiveText"], "255")

        p_oct = snaps["short_860x560_prog_oct"]
        self.assertEqual(p_oct["pgBase"], 8)
        self.assertTrue(p_oct["basePills"]["OCT"]["picked"])
        self.assertEqual(p_oct["baseActiveText"], "377")

        p_bin = snaps["short_860x560_prog_bin"]
        self.assertEqual(p_bin["pgBase"], 2)
        self.assertTrue(p_bin["basePills"]["BIN"]["picked"])
        self.assertIn("1111 1111", p_bin["baseActiveText"])
        self.assertFalse(p_bin["baseActiveTextTruncated"], f"BIN should fit whole at 860px wide: {p_bin}")
        self.assertLessEqual(
            p_bin["baseActiveTextContentW"],
            p_bin["baseActiveTextW"] + 1,
            f"BIN text overflows baseActiveVal horizontally at 860px: {p_bin}",
        )
        self.assertLessEqual(
            p_bin["baseActiveTextContentH"],
            p_bin["baseActiveValH"] + 2,
            f"BIN text overflows compact baseActiveVal vertically: {p_bin}",
        )

        p_back = snaps["short_860x560_prog_back_hex"]
        self.assertEqual(p_back["pgBase"], 16)
        self.assertTrue(p_back["basePills"]["HEX"]["picked"])
        self.assertEqual(p_back["baseActiveText"], "FF")
        for bname in ("DEC", "OCT", "BIN", "HEX"):
            self.assertTrue(p_back["clickResults"].get(bname), f"TapHandler did not fire for {bname}: {p_back['clickResults']}")

        # 2. Narrow + short 400x560 Programmer mode: pills + active value fit cleanly (BIN elides without bleeding over pills)
        p_narrow = snaps["short_400x560_prog_bin"]
        self.assertEqual((p_narrow["winW"], p_narrow["winH"]), (400, 560), p_narrow)
        self.assertTrue(p_narrow["shortWin"])
        self.assertGreaterEqual(p_narrow["baseActiveValW"], 120, f"Active value box starved at 400px wide: {p_narrow}")
        self.assertLessEqual(
            p_narrow["baseActiveTextContentW"],
            p_narrow["baseActiveTextW"] + 1,
            f"BIN text bleeds outside baseActiveVal at 400px wide: {p_narrow}",
        )
        self.assertTrue(p_narrow["baseActiveTextTruncated"], f"Expected 64-bit BIN to elide cleanly at 400px wide: {p_narrow}")
        self.assertGreaterEqual(p_narrow["progPad"]["minH"], 22, p_narrow["progPad"])
        self.assertEqual(p_narrow["progPad"]["outOfBounds"], 0, p_narrow["progPad"])

        # 3. 860x560 Scientific mode with tape: tapeRibbon hidden, digit keys >= 20 px
        s_short = snaps["short_860x560_sci"]
        self.assertEqual((s_short["winW"], s_short["winH"]), (860, 560), s_short)
        self.assertTrue(s_short["shortWin"])
        self.assertGreaterEqual(s_short["tapeLen"], 2)
        self.assertFalse(s_short["tapeVisible"], f"tapeRibbon must hide in Scientific at 860x560: {s_short}")
        self.assertGreaterEqual(s_short["mainGrid"]["minH"], 20, f"Sci digit keys too short at 860x560: {s_short}")
        self.assertGreaterEqual(s_short["sciGrid"]["minH"], 22, f"Sci fun keys too short at 860x560: {s_short}")
        self.assertEqual(s_short["mainGrid"]["outOfBounds"], 0, s_short["mainGrid"])

        # 4. 860x560 Standard mode with tape: tapeRibbon remains visible (1 line)
        std_short = snaps["short_860x560_std"]
        self.assertTrue(std_short["tapeVisible"], f"Standard mode keeps 1-row tapeRibbon at 860x560: {std_short}")
        self.assertEqual(std_short["tapeMax"], 1)
        self.assertEqual(std_short["tapeH"], 24)

        # 5. 400x720 Tall/default Programmer mode: full 4-row stacked baseBlock + tall keys (>= 30 px)
        p_tall = snaps["tall_400x720_prog"]
        self.assertEqual((p_tall["winW"], p_tall["winH"]), (400, 720), p_tall)
        self.assertFalse(p_tall["shortWin"], p_tall)
        self.assertTrue(p_tall["baseStackVisible"], p_tall)
        self.assertFalse(p_tall["baseCompactVisible"], p_tall)
        self.assertEqual(p_tall["baseStackRows"], 4, p_tall)
        self.assertEqual(p_tall["baseBlockH"], 124, p_tall)
        self.assertGreaterEqual(p_tall["progPad"]["minH"], 30, f"400x720 Programmer keys regressed: {p_tall}")
        self.assertEqual(p_tall["progPad"]["outOfBounds"], 0, p_tall["progPad"])

        # 6. 400x720 Tall/default Scientific mode with tape: tapeRibbon visible + tall keys (>= 34 px)
        s_tall = snaps["tall_400x720_sci"]
        self.assertEqual((s_tall["winW"], s_tall["winH"]), (400, 720), s_tall)
        self.assertFalse(s_tall["shortWin"])
        self.assertTrue(s_tall["tapeVisible"], f"tapeRibbon must stay visible in Scientific at 400x720: {s_tall}")
        self.assertGreaterEqual(s_tall["mainGrid"]["minH"], 34, f"400x720 Sci digit keys regressed: {s_tall}")
        self.assertGreaterEqual(s_tall["sciGrid"]["minH"], 30, f"400x720 Sci fun keys regressed: {s_tall}")
        self.assertEqual(s_tall["mainGrid"]["outOfBounds"], 0, s_tall["mainGrid"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
