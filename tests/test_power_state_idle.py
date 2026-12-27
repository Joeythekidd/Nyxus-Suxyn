#!/usr/bin/env python3
"""T-0116 (audit W2-02): ambient motion goes through one gate, quickshell/PowerState.qml, and rests when it should.

  Source   PowerState is registered, ticks nothing itself, and the sky, its window and the widgets ask it.
  Engine   the REAL PowerState.qml and HeadlinerSky.qml in Qt's own test runner (offscreen), beside stand-in singletons
           the test can set: the levels, the rates, the covered-by-windows geometry, and the sky's counted steps.
  Shell    the REAL shell tree in a headless compositor (cage), sealed: own HOME and runtime folder, no bus, nothing on
           PATH. Widgets.qml and Headliner.qml follow the real PowerState, WinCtl and AwayWatch, whose idle comes from
           the compositor itself (NYXUS_AWAY_TEST_SECS makes five minutes two seconds).

Not checked here: CPU, GPU and frames on the owner's screen. Those need the live desktop.

    python3 tests/test_power_state_idle.py        (or pytest)
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import time
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def code(name):
    """A QML file without its comments."""
    t = re.sub(r"/\*.*?\*/", "", (QS / name).read_text(encoding="utf-8"), flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line).rstrip() for line in t.split("\n"))


def real(tool, *more):
    """The program itself: scripts/run-tests.sh puts stand-ins that only print TRIPWIRE first on PATH."""
    for p in list(more) + [os.path.join(d or ".", tool) for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep)]:
        if os.path.isfile(p) and os.access(p, os.X_OK):
            with open(p, "rb") as f:
                if b"TRIPWIRE" not in f.read(256):
                    return p
    return None


class Source(unittest.TestCase):
    def test_registered_once_as_a_singleton(self):
        lines = [x.split() for x in (QS / "qmldir").read_text(encoding="utf-8").splitlines() if "PowerState" in x and not x.startswith("#")]
        self.assertEqual(lines, [["singleton", "PowerState", "1.0", "PowerState.qml"]])
        self.assertTrue((QS / "PowerState.qml").read_text(encoding="utf-8").startswith("pragma Singleton\n"))

    def test_the_gate_costs_nothing_itself(self):
        src = code("PowerState.qml")
        for bad in ("Timer", "FrameAnimation", "Animation", "Process", "execDetached", "FileView", "IdleMonitor"):
            self.assertNotIn(bad, src, "the gate must only follow events")

    def test_the_consumers_ask_it(self):
        sky, head, wid = code("HeadlinerSky.qml"), code("Headliner.qml"), code("Widgets.qml")
        self.assertIn("running: sky.stepping", sky)
        self.assertNotIn("running: sky.running", sky)
        self.assertRegex(sky, r"_hz: Math\.max\(1, Math\.min\(PowerState\.skyHz,")
        self.assertIn("active: root.windowExposed && !root.coveredByViewport && !root.coveredByWindows", head)
        self.assertIn("restWhenAway: true", head)
        self.assertIn('Binding { target: PowerState; property: "locked"; value: root.locked }', wid)
        # each one-second (or faster) tick in Widgets.qml follows `live`
        ticks = re.findall(r"Timer \{\s*running: ([^\n]+)\s*interval: 1000;", wid)
        self.assertEqual(len(ticks), 2, ticks)
        for t in ticks:
            self.assertTrue(t.rstrip().endswith("&& root.live"), t)

    def test_the_screensaver_does_not_rest_when_away(self):
        self.assertIn("property bool restWhenAway: false", code("HeadlinerSky.qml"))
        self.assertNotIn("restWhenAway", code("Screensaver.qml"))


STUBS = {
    "imports/Quickshell/qmldir": "module Quickshell\nSingleton 1.0 Singleton.qml\n",
    "imports/Quickshell/Singleton.qml": "import QtQuick\nItem { }\n",
    "shell/qmldir": "".join("singleton %s 1.0 %s.qml\n" % (n, n) for n in ("PowerState", "Sys", "AwayWatch", "Prefs", "Theme", "WinCtl"))
                    + "HeadlinerSky 1.0 HeadlinerSky.qml\n",
    "shell/Sys.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool hasBattery: false
    property bool batteryCharging: false
    property bool isPowerSaver: false
    readonly property bool ambientSaving: (hasBattery && !batteryCharging) || isPowerSaver
    property int swirlGpuStep: 0
}
""",
    "shell/AwayWatch.qml": """pragma Singleton
import QtQuick
QtObject {
    property bool inputIdle: false
    property bool audible: false
    readonly property bool away: inputIdle && !audible
}
""",
    "shell/Prefs.qml": "pragma Singleton\nimport QtQuick\nQtObject { property bool reducedMotion: false }\n",
    "shell/Theme.qml": """pragma Singleton
import QtQuick
QtObject {
    property var qualityCfg: ({ "sky_hz": 25 })
    property string swirlTierDefault: "full"
    property int swirlTierBatteryStepDown: 1
    property var swirlTierOrder: ["full", "low", "floor"]
    property var swirlTiers: ({ "full": { "step_hz": 60 }, "low": { "step_hz": 15 }, "floor": { "step_hz": 10 } })
}
""",
    "shell/WinCtl.qml": """pragma Singleton
import QtQuick
QtObject {
    property var mons: []
    property var wins: []
    property var bars: ({})
    function topInset(a) { return bars[a] || 0; }
}
""",
    "tests/tst_power.qml": r"""import QtQuick
import QtTest
import "../shell"
Item {
    id: top
    width: 200; height: 100
    readonly property var scr: ({ name: "DP-2" })
    HeadlinerSky { id: desk; width: 100; height: 100; restWhenAway: true }
    HeadlinerSky { id: saver; x: 100; width: 100; height: 100 }
    function reset() {
        Sys.hasBattery = false; Sys.batteryCharging = false; Sys.isPowerSaver = false;
        AwayWatch.inputIdle = false; AwayWatch.audible = false; Prefs.reducedMotion = false; PowerState.locked = false;
        desk.active = true; desk.batterySaver = true;
        Theme.qualityCfg = { "sky_hz": 25 };
        WinCtl.bars = {}; WinCtl.wins = [];
        // the second screen of a pair, so global and screen-local px are not the same thing
        WinCtl.mons = [{ id: 0, name: "DP-1", x: 0, y: 0, w: 1920, h: 1080, wx: 0, wy: 0, ww: 1920, wh: 996, wsId: 1, special: "" },
                       { id: 1, name: "DP-2", x: 1920, y: 100, w: 1920, h: 1080, wx: 1920, wy: 100, ww: 1920, wh: 996, wsId: 5, special: "" }];
    }
    // a window on DP-2, in that screen's own px
    function w(x, y, ww, h, more) {
        return Object.assign({ address: "0x1", mon: 1, wsId: 5, wsName: "5", vis: true, mini: false, special: false, pinned: false, fs: 0,
                               x: 1920 + x, y: 100 + y, w: ww, h: h }, more || {});
    }
    function covered(list) { WinCtl.wins = list; return PowerState.screenCovered(top.scr); }
    function uTime(sky) { return sky.children[0].uTime; }

    TestCase {
        name: "PowerState"
        when: windowShown
        function init() { top.reset(); }

        function test_levels_data() {
            return [
                { tag: "desktop",            level: "full", sky: 15, widget: 1, fog: 72, max: 15 },
                { tag: "plugged in",         bat: true, chg: true, level: "full", sky: 15, widget: 1, fog: 72, max: 15 },
                { tag: "on battery",         bat: true, level: "calm", sky: 0, widget: 1, fog: 30, max: 1 },
                { tag: "saver on mains",     bat: true, chg: true, sav: true, level: "calm", sky: 0, widget: 1, fog: 30, max: 1 },
                { tag: "nobody there",       idle: true, level: "rest", sky: 0, widget: 0, fog: 0, max: 0 },
                { tag: "idle, music plays",  idle: true, aud: true, level: "full", sky: 15, widget: 1, fog: 72, max: 15 },
                { tag: "locked",             lock: true, level: "rest", sky: 0, widget: 0, fog: 0, max: 0 },
                { tag: "locked, music plays", lock: true, aud: true, level: "rest", sky: 0, widget: 0, fog: 0, max: 0 },
                { tag: "idle on battery",    bat: true, idle: true, level: "rest", sky: 0, widget: 0, fog: 0, max: 0 },
                { tag: "Reduce motion",      still: true, level: "full", sky: 0, widget: 1, fog: 0, max: 1 }
            ];
        }
        function test_levels(d) {
            Sys.hasBattery = !!d.bat; Sys.batteryCharging = !!d.chg; Sys.isPowerSaver = !!d.sav;
            AwayWatch.inputIdle = !!d.idle; AwayWatch.audible = !!d.aud; PowerState.locked = !!d.lock; Prefs.reducedMotion = !!d.still;
            compare(PowerState.level, d.level);
            compare(PowerState.maxHz, d.max);
            compare(PowerState.maxHzFor("sky"), d.sky);
            compare(PowerState.maxHzFor("widget"), d.widget);
            compare(PowerState.maxHzFor("fog"), d.fog);
            compare(PowerState.maxHzFor("something new"), d.max);
            compare(PowerState.mayAnimate("sky"), d.sky > 0);
            compare(PowerState.ambientActive, d.level === "full" && !d.still);
            compare(PowerState.onBattery, !!d.bat && !d.chg);
            compare(PowerState.powerSaver, !!d.sav);
            compare(PowerState.idle, !!d.idle && !d.aud);
            compare(PowerState.mediaPlaying, !!d.aud);
        }

        function test_covered_data() {
            const L = w(20, 20, 930, 956), R = w(970, 20, 930, 956);
            return [
                { tag: "no window", wins: [], want: false },
                { tag: "one tiled window, with the gaps", wins: [w(20, 20, 1880, 956)], want: true },
                { tag: "two tiled side by side", wins: [L, R], want: true },
                { tag: "only the left one", wins: [L], want: false },
                { tag: "three, one column stacked", wins: [L, w(970, 20, 930, 468), w(970, 508, 930, 468)], want: true },
                { tag: "the lower right one missing", wins: [L, w(970, 20, 930, 468)], want: false },
                { tag: "a hole in the middle", wins: [w(0, 0, 1920, 300), w(0, 700, 1920, 296), w(0, 300, 700, 400), w(1200, 300, 720, 400)], want: false },
                { tag: "a small floating window", wins: [w(400, 200, 800, 600)], want: false },
                { tag: "the other one is on another desktop", wins: [L, Object.assign({}, R, { wsId: 6, wsName: "6" })], want: false },
                { tag: "the other one is pinned", wins: [L, Object.assign({}, R, { wsId: 6, wsName: "6", pinned: true })], want: true },
                { tag: "the other one is minimised", wins: [L, Object.assign({}, R, { mini: true })], want: false },
                { tag: "the other one is not in view", wins: [L, Object.assign({}, R, { vis: false })], want: false },
                { tag: "the same rectangle, belonging to the other screen", wins: [w(20, 20, 1880, 956, { mon: 0 })], want: false },
                { tag: "true fullscreen", wins: [w(0, 0, 10, 10, { fs: 2 })], want: true },
                { tag: "a special desktop that is not open", wins: [w(20, 20, 1880, 956, { special: true, wsName: "special:x" })], want: false },
                { tag: "50 px short at the foot", wins: [w(20, 20, 1880, 926)], want: false }
            ];
        }
        function test_covered(d) { compare(covered(d.wins), d.want); }

        function test_covered_details() {
            const low = w(20, 54, 1880, 922, { address: "0xb" });
            verify(!covered([low]), "a window that starts lower does not cover");
            WinCtl.bars = { "0xb": 34 };
            verify(covered([low]), "its title bar above it counts");
            WinCtl.wins = [w(20, 20, 1880, 956)];
            verify(PowerState.mayAnimate("sky")); verify(!PowerState.mayAnimate("sky", top.scr));
            verify(!PowerState.screenCovered({ name: "DP-1" })); verify(!PowerState.screenCovered({ name: "gone" })); verify(!PowerState.screenCovered(null));
            // a piece of the screen: the widget column at the right edge
            WinCtl.wins = [w(1400, 0, 520, 996)];
            verify(PowerState.rectCovered(top.scr, 1548, 24, 348, 900, 12));
            verify(!PowerState.rectCovered(top.scr, 24, 24, 348, 900, 12));
            verify(!PowerState.rectCovered(top.scr, 1548, 24, 348, 0, 12), "nothing to cover is not covered");
        }

        // the steps the sky really takes, counted off the shader's own clock
        function rate(sky, ms) { const t0 = uTime(sky), a = Date.now(); wait(ms); return (uTime(sky) - t0) * sky._hz / ((Date.now() - a) / 1000); }
        function test_sky_is_capped() {
            compare(desk._hz, 15);
            const r = rate(desk, 1500);
            verify(r > 8 && r < 17, "about 15 steps a second, got " + r);
            Theme.qualityCfg = { "sky_hz": 12 }; compare(desk._hz, 12, "a slower tier keeps its own rate");
        }
        function test_sky_rests_data() {
            return [ { tag: "covered", set: () => { desk.active = false; }, saverToo: false },
                     { tag: "nobody there", set: () => { AwayWatch.inputIdle = true; }, saverToo: false },
                     { tag: "locked", set: () => { PowerState.locked = true; }, saverToo: false },
                     { tag: "battery", set: () => { Sys.hasBattery = true; }, saverToo: true },
                     { tag: "power saver", set: () => { Sys.isPowerSaver = true; }, saverToo: true },
                     { tag: "Reduce motion", set: () => { Prefs.reducedMotion = true; }, saverToo: true } ];
        }
        function test_sky_rests(d) {
            verify(desk.stepping);
            d.set();
            verify(!desk.stepping);
            compare(saver.stepping, !d.saverToo, "the screensaver's sky (no restWhenAway)");
            const t = uTime(desk); wait(400);
            compare(uTime(desk), t, "not one step");
            top.reset();
            verify(desk.stepping);
            tryVerify(() => uTime(desk) > t, 1000, "and it carries on from where it stopped");
        }
        function test_media_keeps_the_sky_awake() {
            AwayWatch.inputIdle = true; AwayWatch.audible = true; verify(desk.stepping);
            AwayWatch.audible = false; verify(!desk.stepping);
        }
        function test_opted_out_of_the_battery_rule_is_still_capped() {
            Sys.hasBattery = true; desk.batterySaver = false;
            verify(desk.stepping); verify(desk._hz >= 1 && desk._hz <= 15);
        }
    }
}
""",
}


class Engine(unittest.TestCase):
    def test_in_the_real_qml_engine(self):
        runner = real("qmltestrunner6", "/usr/lib/qt6/bin/qmltestrunner")
        if not runner:
            self.skipTest("Qt 6 qmltestrunner is not installed")
        with tempfile.TemporaryDirectory(prefix="t0116.") as t:
            root = pathlib.Path(t)
            for rel, body in STUBS.items():
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                (root / rel).write_text(body, encoding="utf-8")
            for name in ("PowerState.qml", "HeadlinerSky.qml"):
                shutil.copy(QS / name, root / "shell" / name)
            shutil.copytree(QS / "shaders", root / "shell" / "shaders", ignore=lambda d, n: [x for x in n if not x.startswith("headliner")])
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QML_IMPORT_PATH="", QML2_IMPORT_PATH="")
            r = subprocess.run([runner, "-import", str(root / "imports"), "-input", str(root / "tests/tst_power.qml")],
                               env=env, capture_output=True, text=True, timeout=120)
        out = r.stdout + r.stderr
        self.assertEqual(r.returncode, 0, out[-6000:])
        passed = re.search(r"Totals: (\d+) passed, 0 failed, 0 skipped", out)
        self.assertIsNotNone(passed, out[-3000:])
        self.assertGreaterEqual(int(passed.group(1)), 35, "every case ran")
        self.assertNotRegex(out, r"(ReferenceError|TypeError|Binding loop)")


ENTRY = r"""
import QtQuick
import Quickshell
ShellRoot {
    id: root
    property bool lock: false
    Loader { id: hostLd; active: SettingsStore.loaded; sourceComponent: Widgets { locked: root.lock } }
    Loader { id: skyLd; active: SettingsStore.loaded; sourceComponent: Headliner { } }
    readonly property var h: hostLd.item
    readonly property var scr: Prefs.deskScreen
    // what a face reads (host.live), counted: each time it goes up, a dial reads the clock
    property int pulses: 0
    Connections { target: root.h; function onLiveChanged() { if (root.h.live) root.pulses += 1; } }
    function snap(step) {
        console.log("T0116 " + JSON.stringify({ step: step, up: h.up, live: h.live, covered: h.covered, resting: h.resting, on: h.on("clock"),
            tick: h.clockTickMs, age: Date.now() - h.clockTickMs, pulses: root.pulses, clockIdle: h.clockIdle, vitals: Sys.vitalsActive, col: !!h.column,
            level: PowerState.level, idle: PowerState.idle, locked: PowerState.locked, skyCovered: skyLd.item.coveredByWindows }));
    }
    function win(x, y, w, hh) {
        return { address: "0x1", cls: "t", title: "t", mon: 7, wsId: 1, wsName: "1", vis: true, mini: false, special: false, pinned: false, fs: 0,
                 floating: false, xw: false, x: x, y: y, w: w, h: hh };
    }
    property var steps: [
        [2500, () => { root.snap("start"); }],
        [1300, () => { root.snap("ticking");
                       WinCtl.mons = [{ id: 7, name: root.scr.name, x: 0, y: 0, w: root.scr.width, h: root.scr.height, wx: 0, wy: 0,
                                        ww: root.scr.width, wh: root.scr.height - 84, wsId: 1, special: "" }];
                       WinCtl.wins = [root.win(20, 20, 200, 200)]; root.snap("smallWindow");
                       // cage has no layer shell: the board's window stays 0 x 0 there, so its column is given a height here and
                       // starts at the screen's right edge; the window on top reaches past it
                       h.column.height = 560;
                       WinCtl.wins = [root.win(20, 20, root.scr.width + 600, root.scr.height - 124)]; root.snap("covered"); }],
        [2300, () => { root.snap("coveredLater"); root.lock = true; root.lock = false; }],
        // unlocked under the window: the minute timer starts again and fires at once, as it does on each minute
        [150,  () => { root.snap("coveredMinute"); }],
        [1500, () => { root.snap("coveredHolds"); WinCtl.wins = []; }],
        [300,  () => { root.snap("uncovered"); root.lock = true; root.snap("locked"); }],
        [200,  () => { root.lock = false; root.snap("unlocked"); }],
        [200,  () => { root.snap("end"); Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: stepT; onTriggered: { try { root.steps[root.at++][1](); } catch (e) { console.log("T0116-THREW " + e); Qt.quit(); return; } root.next(); } }
    function next() { if (root.at < root.steps.length) { stepT.interval = root.steps[root.at][0]; stepT.restart(); } }
    // the idle run only looks, once a second
    readonly property bool watchIdle: Quickshell.env("T0116_MODE") === "idle"
    property int looks: 0
    Timer { interval: 1000; repeat: true; running: root.watchIdle; onTriggered: { if (root.h) root.snap("look" + root.looks); if (++root.looks >= 9) Qt.quit(); } }
    Component.onCompleted: if (!root.watchIdle) root.next()
}
"""


def shell_run(mode):
    """The real tree in a private cage; {step: what the shell said}, log."""
    cage, qs = real("cage"), real("qs")
    if not cage or not qs:
        raise unittest.SkipTest("cage and quickshell are needed for the real-shell run")
    work = pathlib.Path(tempfile.mkdtemp(prefix="t0116-"))
    try:
        tree = work / "tree"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git", "archive"))
        (tree / "zz_t0116.qml").write_text(ENTRY, encoding="utf-8")
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True)
        rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
        env = {"LANG": "C.UTF-8", "PATH": "/nonexistent-t0116", "HOME": str(home), "XDG_RUNTIME_DIR": str(rt), "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0116-a", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0116-b",
               "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland",
               "LIBGL_ALWAYS_SOFTWARE": "1", "T0116_MODE": mode, "NYXUS_FORECAST_NOFETCH": "1"}
        if mode == "idle":
            env["NYXUS_AWAY_TEST_SECS"] = "4"
        # a resting clock reads the time once on each minute; a run (about 10 s) must not have that minute in the middle of it
        if time.time() % 60 > 42:
            time.sleep(61 - time.time() % 60)
        r = subprocess.run(["/usr/bin/timeout", "-k", "5", "40", cage, "--", qs, "-p", str(tree / "zz_t0116.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("T0116_LOG"):
            pathlib.Path(os.environ["T0116_LOG"] + "-" + mode).write_text(log)
        said = [json.loads(m) for m in re.findall(r"T0116 (\{.*\})", log)]
        return {d["step"]: d for d in said}, log
    finally:
        shutil.rmtree(work, ignore_errors=True)


class Shell(unittest.TestCase):
    def clean(self, log):
        bad = [x for x in log.split("\n") if re.search(r"(PowerState|HeadlinerSky|Headliner|Widgets|zz_t0116)\.qml", x)
               and re.search(r"ReferenceError|TypeError|is not a type|is not defined|Cannot|Unable to assign|Binding loop", x)]
        self.assertEqual(bad, [])

    def test_widgets_and_sky_follow_the_gate(self):
        s, log = shell_run("steps")
        self.assertIn("end", s, log[-4000:])
        self.clean(log)
        self.assertTrue(s["start"]["up"] and s["start"]["live"] and s["start"]["col"] and s["start"]["on"], s["start"])
        self.assertGreater(s["ticking"]["tick"], s["start"]["tick"], "in view the clock ticks")
        self.assertFalse(s["smallWindow"]["covered"] or s["smallWindow"]["skyCovered"])
        c = s["covered"]
        self.assertTrue(c["covered"] and c["skyCovered"] and c["resting"] and c["up"] and c["on"], c)
        self.assertFalse(c["live"])
        self.assertTrue(c["vitals"], "Sys keeps its readings: the health notes need them")
        self.assertEqual(s["coveredLater"]["tick"], c["tick"], "2.3 s under a window: not one tick")
        self.assertEqual(s["coveredLater"]["pulses"], c["pulses"])
        m = s["coveredMinute"]
        self.assertEqual(m["pulses"], c["pulses"] + 1, "on the minute every face reads the clock once")
        self.assertLess(m["age"], 1000, "so the time under a see-through window is right")
        self.assertGreater(m["tick"], c["tick"])
        self.assertFalse(m["live"], "and it holds again")
        self.assertEqual((s["coveredHolds"]["tick"], s["coveredHolds"]["pulses"]), (m["tick"], m["pulses"]))
        self.assertTrue(s["uncovered"]["live"])
        self.assertLess(s["uncovered"]["age"], 1200, "uncovered: right at once")
        k = s["locked"]
        self.assertTrue(k["locked"] and k["level"] == "rest" and not k["up"] and not k["live"] and not k["on"], k)
        self.assertTrue(s["unlocked"]["level"] == "full" and s["unlocked"]["live"], s["unlocked"])

    def test_nobody_there_from_the_compositor_itself(self):
        s, log = shell_run("idle")
        looks = [v for k, v in s.items() if k.startswith("look")]
        self.assertGreaterEqual(len(looks), 5, log[-4000:])
        self.clean(log)
        awake, away = [x for x in looks if not x["idle"]], [x for x in looks if x["idle"]]
        self.assertTrue(awake and awake[0]["live"] and awake[0]["level"] == "full", looks)
        self.assertGreaterEqual(len(away), 2, "the compositor said idle")
        for x in away:
            self.assertTrue(x["level"] == "rest" and x["up"] and not x["live"], x)
        self.assertEqual(away[0]["tick"], away[1]["tick"], "nobody there: the seconds do not tick")


if __name__ == "__main__":
    unittest.main(verbosity=2)
