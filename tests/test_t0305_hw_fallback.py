#!/usr/bin/env python3
"""T-0305: Hardware.qml pauses background polling when hidden (PRP-0531) and
nyxus-shell-fallback reports exit 255 / non-signal codes honestly (PRP-0532).

Part 1 — bin/nyxus-shell-fallback (PRP-0532):
  · reason_line() treats ONLY 129 <= rc <= 192 as Linux signals (1..64);
  · rc == 255 reports a startup / load failure ("could not start"), never "signal 127";
  · rc > 192 (193, 200, 254, ...) report "exited with code <rc>", never fake signals;
  · rc in {0, 1, 2, 127, 128, 129, 130, 137, 138, 139, 143, 192} keep their exact wording;
  · CLI `--print-reason --state FILE` matches for rc 255, 192 and 193.

Part 2 — quickshell/Hardware.qml (PRP-0531):
  · Extracts the real `awayHidden`, `live`, `onLiveChanged`, `Component.onDestruction`,
    `onOpenChanged`, and poll `Timer` straight out of `quickshell/Hardware.qml` and runs
    them beside the real `quickshell/HardwareCaps.qml` under Qt 6 `qmltestrunner`
    (offscreen) with stand-in Process / Bus / PowerState / WinCtl modules.
  · Proves: polling runs while visible; stops (0 snapshot & 0 nyxus-hwcaps spawns) when
    minimised (special:minimized / hyprWin.mini), hidden (hyprWin.vis === false), on
    another desktop (hyprTop or WinCtl fallback), screens off (PowerState.allScreensOff),
    or closed; stays live when pinned on another desktop (unless screens are off); fires
    one immediate refresh + HardwareCaps watch the moment it becomes visible again.

Run: python3 -B tests/test_t0305_hw_fallback.py [worktree]    (exit 0 = PASS)
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

WT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
QS = os.path.join(WT, "quickshell")
CARD_PATH = os.path.join(WT, "bin", "nyxus-shell-fallback")
HW_PATH = os.path.join(QS, "Hardware.qml")
RUNNER = next(
    (r for r in (shutil.which("qmltestrunner6"), "/usr/lib/qt6/bin/qmltestrunner") if r and os.access(r, os.X_OK)),
    None,
)

PASS = 0
FAIL = 0


def check(cond, what, detail=""):
    global PASS, FAIL
    if cond:
        PASS += 1
        print("ok    " + what)
    else:
        FAIL += 1
        extra = (" — " + str(detail)) if detail else ""
        print("FAIL  " + what + extra)


# ── Part 1: bin/nyxus-shell-fallback (PRP-0532) ─────────────────────────────

def test_fallback_reason():
    loader = importlib.machinery.SourceFileLoader("nyxus_shell_fallback_t0305", CARD_PATH)
    spec = importlib.util.spec_from_loader("nyxus_shell_fallback_t0305", loader)
    card = importlib.util.module_from_spec(spec)
    loader.exec_module(card)

    check(card.reason_line({}) == "The desktop shell is not running.", "fallback: empty state")

    cases = [
        (0, "quit unexpectedly", ("signal",)),
        (1, "stopped with an error", ("signal",)),
        (2, "exited with code 2", ("signal",)),
        (127, "exited with code 127", ("signal",)),
        (128, "exited with code 128", ("signal",)),
        (129, "ended on signal 1", ("exited with code",)),
        (130, "was interrupted", ("signal 2",)),
        (137, "was killed (out of memory or forced)", ("signal 9",)),
        (138, "ended on signal 10", ("exited with code",)),
        (139, "crashed (memory fault)", ("signal 11",)),
        (143, "was stopped", ("signal 15",)),
        (192, "ended on signal 64", ("exited with code",)),
        (193, "exited with code 193", ("signal", "65")),
        (200, "exited with code 200", ("signal", "72")),
        (254, "exited with code 254", ("signal", "126")),
        (255, "could not start", ("signal", "127")),
    ]
    for rc, want, forbid in cases:
        line = card.reason_line({"rc": rc, "ran": 3, "streak": 1})
        ok = (want in line) and all(bad not in line for bad in forbid)
        check(ok, f"fallback: rc={rc} -> {want!r}", f"got {line!r}")

    # Exhaustive guard: NO exit code > 192 may ever mention "signal".
    bad_high = [rc for rc in range(193, 256) if "signal" in card.reason_line({"rc": rc, "ran": 1, "streak": 1}).lower()]
    check(not bad_high, "fallback: no rc in 193..255 claims a signal", bad_high)

    # Streak + sub-second wording on rc=255
    r255 = card.reason_line({"rc": 255, "ran": 0, "streak": 3})
    check(
        "could not start" in r255 and "3 times in a row" in r255 and "less than a second" in r255 and "signal" not in r255,
        "fallback: rc=255 streak=3 ran=0 wording",
        r255,
    )

    # CLI `--print-reason --state FILE`
    with tempfile.TemporaryDirectory(prefix="t0305-fb.") as td:
        for rc, want, forbid in (
            (255, "could not start", "signal"),
            (192, "ended on signal 64", "exited with code"),
            (193, "exited with code 193", "signal"),
        ):
            st = os.path.join(td, f"state-{rc}.json")
            with open(st, "w", encoding="utf-8") as fh:
                json.dump({"rc": rc, "ran": 0, "streak": 2, "phase": "waiting", "next_at": 0, "sup": 0}, fh)
            res = subprocess.run(
                [sys.executable, "-B", CARD_PATH, "--print-reason", "--state", st],
                capture_output=True,
                text=True,
                timeout=15,
            )
            first = (res.stdout.splitlines() or [""])[0]
            check(
                res.returncode == 0 and want in first and forbid not in first,
                f"fallback CLI --print-reason rc={rc}",
                f"rc={res.returncode} out={res.stdout!r} err={res.stderr!r}",
            )


# ── Part 2: quickshell/Hardware.qml (PRP-0531) ──────────────────────────────

def extract_brace_block(src, pattern):
    """Return full matched declaration including its balanced `{ ... }` block."""
    m = re.search(pattern, src)
    if not m:
        return ""
    a = src.index("{", m.end() - 1)
    deep = 0
    tok = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|(?<=[(,=:])\s*/(?:\\.|[^/\\\n])+/|[{}]', re.S)
    for t in tok.finditer(src[a:]):
        if t.group() == "{":
            deep += 1
        elif t.group() == "}":
            deep -= 1
            if deep == 0:
                return src[m.start():a + t.end()]
    return ""


def test_hardware_pause():
    src = open(HW_PATH, encoding="utf-8").read()
    code_only = re.sub(r"//[^\n]*", "", src)

    away_blk = extract_brace_block(src, r"readonly property bool awayHidden\s*:\s*\{")
    live_m = re.search(r"readonly property bool live\s*:[^\n]+", src)
    on_live_blk = extract_brace_block(src, r"onLiveChanged\s*:\s*\{")
    on_open_blk = extract_brace_block(src, r"onOpenChanged\s*:\s*\{")
    timer_blk = extract_brace_block(src, r"Timer\s*\{")
    destr_m = re.search(r"Component\.onDestruction\s*:[^\n]+", src)

    check(bool(away_blk) and "PowerState.allScreensOff" in away_blk, "Hardware.qml: awayHidden checks PowerState.allScreensOff")
    check(bool(away_blk) and "special:minimized" in away_blk and "win.hyprWin" in away_blk and "win.hyprTop" in away_blk,
          "Hardware.qml: awayHidden checks minimised / inactive workspace via hyprTop and hyprWin")
    check(bool(live_m) and "win.open" in live_m.group(0) and "win.visible" in live_m.group(0) and "!win.awayHidden" in live_m.group(0),
          "Hardware.qml: live requires open && visible && !awayHidden", live_m.group(0) if live_m else "")
    check(bool(on_live_blk) and "HardwareCaps.watch()" in on_live_blk and "win.refresh()" in on_live_blk and "HardwareCaps.unwatch()" in on_live_blk,
          "Hardware.qml: onLiveChanged refreshes + watches when live, unwatches when hidden")
    check(bool(destr_m) and "HardwareCaps.unwatch()" in destr_m.group(0), "Hardware.qml: Component.onDestruction unwatches HardwareCaps")
    check(bool(timer_blk) and "running: win.live" in timer_blk and "running: win.open" not in code_only,
          "Hardware.qml: poll Timer runs on win.live (never bare win.open)", timer_blk)

    if not RUNNER:
        print("SKIP  qmltestrunner (Qt 6) not installed: skipping Hardware.qml runtime QML check")
        return

    if not (away_blk and live_m and on_live_blk and on_open_blk and timer_blk and destr_m):
        return

    # Host the EXACT extracted QML blocks from Hardware.qml inside a real QML component
    # alongside the real quickshell/HardwareCaps.qml.
    hw_harness = "\n".join([
        "import QtQuick",
        "import Quickshell",
        "import Quickshell.Io",
        "",
        "Item {",
        "    id: win",
        "    property bool open: false",
        "    visible: win.open",
        "    property int pollMs: 120",
        "    property string tab: 'Overview'",
        "    property bool propsOpen: false",
        "    property bool landed: false",
        "    property string hyprAddress: ''",
        "    readonly property var hyprWin: (win.hyprAddress !== '' && WinCtl.byAddr[win.hyprAddress]) ? WinCtl.byAddr[win.hyprAddress] : null",
        "    readonly property var hyprTop: win.hyprAddress !== '' ? WinCtl.topFor(win.hyprAddress) : null",
        "    readonly property bool pollRunning: pollTimer.running",
        "    property int refreshCount: 0",
        "    property int snapKicks: 0",
        "    property var snap: QtObject { property bool running: false }",
        "    property var invSnap: QtObject { property bool running: false }",
        "    property var rgbList: QtObject { property bool running: false }",
        "    property var profList: QtObject { property bool running: false }",
        "    property var procSnap: QtObject { property bool running: false }",
        "    property var devSnap: QtObject { property bool running: false }",
        "    property var sensSnap: QtObject { property bool running: false }",
        "    function kick(p) { if (p === snap) win.snapKicks++; }",
        "    function refresh() { win.refreshCount++; win.kick(snap); }",
        "    " + away_blk,
        "    " + live_m.group(0),
        "    " + on_live_blk,
        "    " + destr_m.group(0),
        "    " + on_open_blk,
        "    " + timer_blk,
        "}",
        "",
    ])

    files = {
        "imports/Quickshell/qmldir": "module Quickshell\nsingleton Quickshell 1.0 Quickshell.qml\nSingleton 1.0 Singleton.qml\n",
        "imports/Quickshell/Singleton.qml": "import QtQuick\nItem { }\n",
        "imports/Quickshell/Quickshell.qml": """pragma Singleton
import QtQuick
QtObject {
    property int hwcapsSpawns: 0
    function env(n) { return n === "PATH" ? "/usr/bin" : ""; }
}
""",
        "imports/Quickshell/Io/qmldir": "module Quickshell.Io\nProcess 1.0 Process.qml\nStdioCollector 1.0 StdioCollector.qml\n",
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
        if (!p.running) return;
        if (p.command.indexOf("--json") >= 0)
            Quickshell.hwcapsSpawns = Quickshell.hwcapsSpawns + 1;
        Qt.callLater(function () {
            if (p.stdout) { p.stdout.text = '{"machine": {}}'; p.stdout.streamFinished(); }
            p.running = false;
            p.exited(0);
        });
    }
}
""",
        "imports/Quickshell/Io/StdioCollector.qml": 'import QtQuick\nQtObject { property string text: ""; signal streamFinished() }\n',
        "shell/qmldir": (
            "singleton HardwareCaps 1.0 HardwareCaps.qml\n"
            "singleton Bus 1.0 Bus.qml\n"
            "singleton PowerState 1.0 PowerState.qml\n"
            "singleton WinCtl 1.0 WinCtl.qml\n"
            "HwHarness 1.0 HwHarness.qml\n"
        ),
        "shell/Bus.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool settingsOpen: false; property bool hardwareOpen: false }\n",
        "shell/PowerState.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool allScreensOff: false }\n",
        "shell/WinCtl.qml": """pragma Singleton
import QtQuick
QtObject {
    id: ctl
    property var byAddr: ({})
    property var tops: ({})
    property var mons: []
    function topFor(a) { return ctl.tops[a] || null; }
    function monById(id) {
        for (var i = 0; i < ctl.mons.length; i++)
            if (ctl.mons[i].id === id) return ctl.mons[i];
        return ctl.mons.length ? ctl.mons[0] : null;
    }
}
""",
        "shell/HwHarness.qml": hw_harness,
        "tests/tst_t0305.qml": """import QtQuick
import QtTest
import Quickshell
import "../shell"

Item {
    id: root
    width: 64; height: 64
    Component { id: hwC; HwHarness { } }

    TestCase {
        name: "HardwarePauseWhenHidden"
        when: windowShown

        function resetEnv() {
            var ks = HardwareCaps.watcherKeys();
            for (var i = 0; i < ks.length; i++) HardwareCaps.unwatch(ks[i]);
            HardwareCaps.pollMs = 120;
            PowerState.allScreensOff = false;
            WinCtl.byAddr = ({});
            WinCtl.tops = ({});
            WinCtl.mons = [{ id: 0, wsId: 1 }];
            Quickshell.hwcapsSpawns = 0;
        }

        function test_01_minimise_and_restore_pauses_and_refreshes_immediately() {
            resetEnv();
            var w = hwC.createObject(root, { open: false, hyprAddress: "0xabc" });
            WinCtl.byAddr = { "0xabc": { mini: false, vis: true, pinned: false, special: false, mon: 0, wsId: 1 } };
            WinCtl.tops = { "0xabc": { workspace: { name: "1", active: true } } };

            // Closed -> nothing polls
            compare(w.live, false);
            compare(w.pollRunning, false);
            compare(HardwareCaps.watchers, 0);
            wait(300);
            compare(w.snapKicks, 0, "closed: zero snapshot kicks");
            compare(Quickshell.hwcapsSpawns, 0, "closed: zero hwcaps probes");

            // Open on active workspace -> live, immediate refresh + periodic polling
            w.open = true;
            compare(w.live, true);
            compare(w.pollRunning, true);
            compare(HardwareCaps.watchers, 1);
            verify(w.snapKicks >= 1, "open: immediate snapshot kick");
            wait(420);
            verify(w.snapKicks >= 3, "open: periodic snapshot polling (" + w.snapKicks + ")");
            verify(Quickshell.hwcapsSpawns >= 2, "open: periodic hwcaps polling (" + Quickshell.hwcapsSpawns + ")");

            // Minimised (special:minimized) -> pauses BOTH 2s snapshot Timer AND HardwareCaps watch
            WinCtl.byAddr = { "0xabc": { mini: true, vis: true, pinned: false, special: true, mon: 0, wsId: -98 } };
            WinCtl.tops = { "0xabc": { workspace: { name: "special:minimized", active: false } } };
            compare(w.awayHidden, true);
            compare(w.live, false);
            compare(w.pollRunning, false);
            compare(HardwareCaps.watchers, 0);
            wait(40);
            var s0 = w.snapKicks, c0 = Quickshell.hwcapsSpawns;
            wait(450);
            compare(w.snapKicks, s0, "minimised: zero background snapshot polls");
            compare(Quickshell.hwcapsSpawns, c0, "minimised: zero background hwcaps probes");

            // Restored -> ONE immediate refresh before next timer interval, then polling resumes
            WinCtl.byAddr = { "0xabc": { mini: false, vis: true, pinned: false, special: false, mon: 0, wsId: 1 } };
            WinCtl.tops = { "0xabc": { workspace: { name: "1", active: true } } };
            compare(w.awayHidden, false);
            compare(w.live, true);
            compare(w.pollRunning, true);
            compare(HardwareCaps.watchers, 1);
            compare(w.snapKicks, s0 + 1, "restored: immediate snapshot refresh (no stale numbers)");
            verify(Quickshell.hwcapsSpawns > c0, "restored: immediate hwcaps refresh");
            wait(320);
            verify(w.snapKicks > s0 + 1, "restored: periodic snapshot polling resumed");

            w.destroy();
            wait(30);
            compare(HardwareCaps.watchers, 0, "destroyed: HardwareCaps watcher released");
        }

        function test_02_screens_off_other_desktop_pinned_and_fullscreen_occluded() {
            resetEnv();
            var w = hwC.createObject(root, { open: true, hyprAddress: "0xdef" });
            WinCtl.byAddr = { "0xdef": { mini: false, vis: true, pinned: false, special: false, mon: 0, wsId: 1 } };
            WinCtl.tops = { "0xdef": { workspace: { name: "1", active: true } } };
            compare(w.live, true);

            // Switched to another desktop (via hyprTop)
            WinCtl.tops = { "0xdef": { workspace: { name: "1", active: false } } };
            compare(w.awayHidden, true, "other desktop (hyprTop): hidden");
            compare(w.live, false);
            compare(w.pollRunning, false);
            compare(HardwareCaps.watchers, 0);

            // Same when pinned -> stays live on screen
            WinCtl.byAddr = { "0xdef": { mini: false, vis: true, pinned: true, special: false, mon: 0, wsId: 1 } };
            compare(w.awayHidden, false, "pinned window on another desktop stays visible");
            compare(w.live, true);

            // Screens off overrides even a pinned visible window
            PowerState.allScreensOff = true;
            compare(w.awayHidden, true, "PowerState.allScreensOff pauses even pinned window");
            compare(w.live, false);
            compare(w.pollRunning, false);
            compare(HardwareCaps.watchers, 0);
            wait(40);
            var s0 = w.snapKicks, c0 = Quickshell.hwcapsSpawns;
            wait(400);
            compare(w.snapKicks, s0, "screens off: zero snapshot polls");
            compare(Quickshell.hwcapsSpawns, c0, "screens off: zero hwcaps probes");

            // Screens wake -> immediate refresh
            PowerState.allScreensOff = false;
            compare(w.live, true);
            compare(w.snapKicks, s0 + 1, "screens wake: immediate snapshot refresh");
            verify(Quickshell.hwcapsSpawns > c0, "screens wake: immediate hwcaps refresh");

            // Fallback path when hyprTop is absent: WinCtl.byAddr + WinCtl.mons
            WinCtl.tops = ({});
            WinCtl.byAddr = { "0xdef": { mini: false, vis: true, pinned: false, special: false, mon: 0, wsId: 1 } };
            WinCtl.mons = [{ id: 0, wsId: 2 }];
            compare(w.awayHidden, true, "other desktop (WinCtl fallback): hidden");
            compare(w.live, false);

            // Back on desktop 1, then hidden behind fullscreen (vis === false)
            WinCtl.mons = [{ id: 0, wsId: 1 }];
            compare(w.live, true);
            WinCtl.byAddr = { "0xdef": { mini: false, vis: false, pinned: false, special: false, mon: 0, wsId: 1 } };
            compare(w.awayHidden, true, "occluded (vis === false): hidden");
            compare(w.live, false);

            // Closing drops watcher
            w.open = false;
            compare(w.live, false);
            compare(HardwareCaps.watchers, 0);
            w.destroy();
        }
    }
}
""",
    }

    with tempfile.TemporaryDirectory(prefix="t0305-qml.") as td:
        for rel, body in files.items():
            p = os.path.join(td, rel)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(body)
        shutil.copy(os.path.join(QS, "HardwareCaps.qml"), os.path.join(td, "shell", "HardwareCaps.qml"))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
        r = subprocess.run(
            [RUNNER, "-import", os.path.join(td, "imports"), "-input", os.path.join(td, "tests", "tst_t0305.qml")],
            env=env,
            capture_output=True,
            text=True,
            timeout=120,
        )
        out = r.stdout + r.stderr
        ok = r.returncode == 0 and "Totals:" in out and " 0 failed" in out
        check(ok, "Hardware.qml + HardwareCaps.qml runtime pause/resume under qmltestrunner", out[-1200:] if not ok else "")
        if ok:
            for line in out.splitlines():
                if line.startswith(("PASS ", "Totals:")):
                    print("      " + line)


def main():
    test_fallback_reason()
    test_hardware_pause()
    print(f"---- {PASS} passed, {FAIL} failed")
    print("PASS" if FAIL == 0 else "FAIL")
    return 0 if FAIL == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
