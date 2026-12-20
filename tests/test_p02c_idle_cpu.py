#!/usr/bin/env python3
"""P0-2c (T-0004): the shell's idle CPU cuts, run in the real QML engine (qmltestrunner, offscreen).

The REAL quickshell/BorderPulse.qml and quickshell/Perf.qml are copied into a scratch dir beside stand-in
singletons (Theme, Prefs, Sys, Beat, HyprCompat) and stand-in Quickshell / Quickshell.Io / Quickshell.Hyprland
modules that RECORD every execDetached instead of running anything. Nothing touches Hyprland or the disk.

BorderPulse:
  · the still edge (_tone) sends ONE batch, then nothing however often write() runs (was: a hyprctl every 5 s);
  · configreloaded / monitoradded / activewindowv2 re-assert it: a burst settles into ONE forced write;
    other events (workspace, openlayer, ...) send nothing;
  · the glacier fade stops while locked or saving power (Sys.ambientSaving) after one write at the light end,
    and starts again when that ends; leaving the lock re-asserts;
  · the fade itself still runs on mains and unlocked (the owner's glow stays).
Perf:
  · without NYXUS_PERF_LOG=1: no timer runs, note() queues nothing, nothing is executed;
  · with NYXUS_PERF_LOG=1: the three timers run and the writer flushes, as before.

    python3 tests/test_p02c_idle_cpu.py [worktree]       exit 0 = PASS
"""
import os
import shutil
import subprocess
import sys
import tempfile

WT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
QS = os.path.join(WT, "quickshell")
# Qt 6 only: /usr/bin/qmltestrunner on Arch is qt5-declarative's
RUNNER = next((r for r in (shutil.which("qmltestrunner6"), "/usr/lib/qt6/bin/qmltestrunner") if r and os.access(r, os.X_OK)), None)

FILES = {
    "imports/Quickshell/qmldir": "module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\nScope 1.0 Scope.qml\n",
    "imports/Quickshell/Scope.qml": "import QtQuick\nItem { }\n",
    "imports/Quickshell/Quickshell.qml": """pragma Singleton
import QtQuick
QtObject {
    property var calls: []
    property var envs: ({})
    function env(n) { return envs[n] === undefined ? "" : envs[n]; }
    function execDetached(c) { calls = calls.concat([c]); }
}
""",
    "imports/Quickshell/Io/qmldir": "module Quickshell.Io\nProcess 1.0 Process.qml\nStdioCollector 1.0 StdioCollector.qml\nFileView 1.0 FileView.qml\n",
    "imports/Quickshell/Io/Process.qml": "import QtQuick\nQtObject { property bool running: false; property var command: []; property var stdout: null }\n",
    "imports/Quickshell/Io/StdioCollector.qml": "import QtQuick\nQtObject { property string text: \"\"; signal streamFinished() }\n",
    "imports/Quickshell/Io/FileView.qml": """import QtQuick
QtObject {
    property string path: ""
    property bool watchChanges: false
    property bool printErrors: true
    property bool blockLoading: false
    signal loaded()
    signal loadFailed()
    signal fileChanged()
    function text() { return ""; }
    function reload() { }
}
""",
    "imports/Quickshell/Hyprland/qmldir": "module Quickshell.Hyprland\nsingleton Hyprland 1.0 Hyprland.qml\n",
    "imports/Quickshell/Hyprland/Hyprland.qml": "pragma Singleton\nimport QtQuick\nQtObject { signal rawEvent(var event) }\n",
    "shell/qmldir": "singleton Theme 1.0 Theme.qml\nsingleton Prefs 1.0 Prefs.qml\nsingleton Sys 1.0 Sys.qml\n"
                    "singleton Beat 1.0 Beat.qml\nsingleton HyprCompat 1.0 HyprCompat.qml\nBorderPulse 1.0 BorderPulse.qml\nPerf 1.0 Perf.qml\n",
    "shell/Theme.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool mxBleed: false
    property bool lookMagma: false
    property bool rose: false
    property color windowRimA: "#7fe8ff"
    property color windowRimB: "#b7e6f2"
    property color windowRimDark: "#4f7fa6"
    property color windowGlowDeep: "#274b7a"
    property color windowGlowStrike: "#ffffff"
    property color windowGlow: "#b7e6f2"
    property color windowGlowCool: "#b7e6f2"
    property color windowGlowWarm: "#d765a2"
}
""",
    "shell/Prefs.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool reducedMotion: false }\n",
    "shell/Sys.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool ambientSaving: false }\n",
    "shell/Beat.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool enabled: false; property bool hot: false; property real kick: 0 }\n",
    "shell/HyprCompat.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool lua: false; function batchCommand(s) { return [\"hyprctl\", \"--batch\", s]; } }\n",
    "tests/tst_p02c.qml": r"""import QtQuick
import QtTest
import Quickshell
import Quickshell.Hyprland
import "../shell"

Item {
    id: top
    width: 10; height: 10
    property var pulse: null
    property var perf: null
    Component { id: pulseC; BorderPulse { } }
    Component { id: perfC; Perf { } }

    function hyprCalls() {
        let n = 0;
        for (const c of Quickshell.calls) if (c[0] === "hyprctl") n++;
        return n;
    }
    function fresh(tone) {
        if (top.pulse) top.pulse.destroy();
        Theme.mxBleed = tone; Sys.ambientSaving = false; Prefs.reducedMotion = false;
        Quickshell.calls = [];
        top.pulse = pulseC.createObject(top);
        return top.pulse;
    }

    TestCase {
        name: "BorderPulse"
        when: windowShown

        function test_1_still_edge_sends_once() {
            const p = fresh(true);
            compare(hyprCalls(), 1, "the start write");
            for (let i = 0; i < 20; i++) p.write();
            wait(5600);                               // the old 5 s re-assert timer would have fired once
            compare(hyprCalls(), 1, "an unchanged still edge is never re-sent");
            compare(p.writes, 1);
        }
        function test_2_events_reassert_once() {
            const p = fresh(true);
            Hyprland.rawEvent({ name: "configreloaded" });
            Hyprland.rawEvent({ name: "configreloaded" });
            Hyprland.rawEvent({ name: "activewindowv2" });
            compare(hyprCalls(), 1, "not before the burst settles");
            wait(900);
            compare(hyprCalls(), 2, "a reload burst → ONE forced re-assert");
            Hyprland.rawEvent({ name: "monitoradded" }); wait(900);
            compare(hyprCalls(), 3, "monitoradded re-asserts");
            for (const n of ["workspacev2", "openlayer", "closelayer", "focusedmon", "activewindow"]) Hyprland.rawEvent({ name: n });
            wait(900);
            compare(hyprCalls(), 3, "other events send nothing");
        }
        function test_3_fade_runs_on_mains() {
            const p = fresh(false);
            wait(2600);
            verify(hyprCalls() >= 3, "the glacier fade still writes while visible on mains: " + hyprCalls());
        }
        function test_4_rest_when_saving() {
            const p = fresh(false);
            wait(1100);
            Sys.ambientSaving = true;
            wait(700);
            const n = hyprCalls();
            compare(p.iceT, 0, "rests at the light end");
            wait(3000);
            compare(hyprCalls(), n, "no write while saving power");
            Sys.ambientSaving = false;
            wait(1600);
            verify(hyprCalls() > n, "the fade comes back when saving ends");
        }
        function test_5_rest_when_locked_and_reassert_after() {
            const p = fresh(false);
            wait(600);
            p.locked = true;
            wait(700);
            const n = hyprCalls();
            wait(3000);
            compare(hyprCalls(), n, "no write behind the lock");
            p.locked = false;
            wait(800);
            verify(hyprCalls() > n, "unlock: written again");
        }
        function test_6_still_edge_locked_is_silent_too() {
            const p = fresh(true);
            p.locked = true; wait(1500);
            compare(hyprCalls(), 1, "nothing new to say: nothing sent");
            p.locked = false; wait(900);
            compare(hyprCalls(), 2, "the unlock re-assert is forced");
        }
    }

    TestCase {
        name: "Perf"
        when: windowShown
        function test_1_off_by_default() {
            Quickshell.envs = ({}); Quickshell.calls = [];
            const p = perfC.createObject(top);
            verify(!p.enabled);
            p.note("stall", 999, "x");
            compare(p.pending.length, 0, "note() queues nothing when off");
            wait(5600);
            compare(Quickshell.calls.length, 0, "no writer, no sh -c, no timer: nothing executed");
            p.destroy();
        }
        function test_2_on_with_env() {
            Quickshell.envs = ({ "NYXUS_PERF_LOG": "1", "HOME": "/nonexistent-home" }); Quickshell.calls = [];
            const p = perfC.createObject(top);
            verify(p.enabled);
            p.note("stall", 999, "x");
            wait(5600);
            verify(Quickshell.calls.length >= 1, "the writer flushes when NYXUS_PERF_LOG=1");
            compare(Quickshell.calls[0][0], "sh");
            p.destroy();
        }
    }
}
""",
}


def main():
    if not RUNNER:
        print("SKIP  qmltestrunner not installed")
        return 0
    with tempfile.TemporaryDirectory(prefix="p02c.") as t:
        for rel, body in FILES.items():
            path = os.path.join(t, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as f:
                f.write(body)
        for name in ("BorderPulse.qml", "Perf.qml"):
            shutil.copy(os.path.join(QS, name), os.path.join(t, "shell", name))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
        r = subprocess.run([RUNNER, "-import", os.path.join(t, "imports"), "-input", os.path.join(t, "tests", "tst_p02c.qml")],
                           env=env, capture_output=True, text=True, timeout=180)
        out = r.stdout + r.stderr
        print(out)
        ok = r.returncode == 0 and "Totals:" in out and " 0 failed" in out
        print("PASS" if ok else f"FAIL (rc={r.returncode})")
        return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
