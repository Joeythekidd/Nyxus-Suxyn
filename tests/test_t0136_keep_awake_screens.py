#!/usr/bin/env python3
"""T-0136 (PRP-0294): Keep Awake holds until it is switched off: any screen unplugged and plugged in again, every screen
gone and back, the shell reloaded.

The real Screensaver, SidePanel (it hands the switch over a reload) and Sys in a headless compositor with two screens and nobody at it. The compositor here cannot
unplug a screen, so the list of screens the hold follows is changed instead; the surfaces, their inhibitors and the idle
clocks are real. An idle monitor of its own stands for the lock process's backstop, which hears the inhibitor only.
Run: python3 tests/test_t0136_keep_awake_screens.py   (exit 0 = PASS)
"""
import concurrent.futures, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker, QS  # noqa: E402

ENTRY = r'''
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
ShellRoot {
    id: root
    settings.watchFiles: false
    PersistentProperties { id: kept; reloadableId: "zzPlan"; property int at: 0; onLoaded: tick.start() }
    Screensaver { id: ss }
    SidePanel {}
    IdleMonitor { id: backstop; timeout: 3 }
    readonly property var s: Quickshell.screens
    function say(step) {
        holds.step = step;
        holds.running = true;
    }
    Process {
        id: holds
        property string step: ""
        command: ["sh", "-c", "n=0; for p in $(cat \"$HOME\"/holds); do kill -0 $p && n=$((n+1)); done; echo $n $(wc -w < \"$HOME\"/holds)"]
        stdout: StdioCollector {
            onStreamFinished: console.log("T0136 " + JSON.stringify({ step: holds.step, awake: Sys.keepAwake, lock: ss.lockFired, backstop: backstop.isIdle,
                                                                      screens: root.s.length, holds: text.trim() }))
        }
    }
    property var plan: [@PLAN@]
    Timer {
        id: tick
        interval: kept.at < root.plan.length ? root.plan[kept.at][0] : 0
        onTriggered: {
            var f = root.plan[kept.at][1]; kept.at++;
            f();
            if (kept.at < root.plan.length) tick.restart();
        }
    }
}
'''
SCREENS = '''
        [1200, function () { Sys.toggleKeepAwake(); }],
        [4800, function () { root.say("two"); }],
        [200,  function () { Sys.testScreens = [root.s[1]]; }],
        [4800, function () { root.say("first-gone"); }],
        [200,  function () { Sys.testScreens = [root.s[1], root.s[0]]; }],
        [1500, function () { Sys.testScreens = [root.s[0]]; }],
        [4800, function () { root.say("back-and-other-gone"); }],
        [200,  function () { Sys.testScreens = []; }],
        [4800, function () { root.say("none"); }],
        [200,  function () { Sys.testScreens = [root.s[1]]; }],
        [5500, function () { root.say("one-back"); }],
        [200,  function () { Sys.toggleKeepAwake(); }],
        [4800, function () { root.say("off"); }],
        [400,  function () { Qt.quit(); }]
'''
RELOAD = '''
        [1200, function () { Sys.toggleKeepAwake(); }],
        [4800, function () { root.say("on"); }],
        [300,  function () { Quickshell.reload(false); }],
        [5500, function () { root.say("reloaded"); }],
        [300,  function () { Quickshell.reload(false); }],
        [5500, function () { root.say("reloaded-again"); }],
        [200,  function () { Sys.toggleKeepAwake(); }],
        [4800, function () { root.say("off"); }],
        [300,  function () { Quickshell.reload(false); }],
        [4800, function () { root.say("reloaded-off"); }],
        [400,  function () { Qt.quit(); }]
'''
# every hold on logind writes its process id down; `holds` is then "<how many are alive> <how many there ever were>"
STUBS = {"systemd-inhibit": "#!/bin/sh\necho $$ >> \"$HOME/holds\"\nexec sleep 600\n",
         "nyxus-lock-guard": "#!/bin/sh\necho LOCKGUARD-RAN >&2\n", "nyxus-sound": "#!/bin/sh\nexit 0\n", "nyxus-lock-weather": "#!/bin/sh\nexit 0\n"}
MODEL = "model: Quickshell.screens\n                PanelWindow {\n                    id: awakeSurface"


def follow_test_list(text):
    text = text.replace(MODEL, MODEL.replace("Quickshell.screens", "sys.testScreens"))
    return text.replace("    readonly property bool keepAwake:", "    property var testScreens: Quickshell.screens\n    readonly property bool keepAwake:", 1)


def go(plan, patch=None):
    return run(ENTRY.replace("@PLAN@", plan), settings={"power": {"saver_on": 0, "saver_secs": 300, "lock_secs": 3}}, files={"holds": ""},
               stubs=STUBS, patch=patch, seconds=70, env={"WLR_HEADLESS_OUTPUTS": "2"})


ok, finish = checker("test_t0136_keep_awake_screens")
ok(MODEL in (QS / "Sys.qml").read_text(encoding="utf-8"), "the hold has a surface on every screen, made and dropped with it")
with concurrent.futures.ThreadPoolExecutor(2) as pool:
    screens, reload_ = pool.submit(go, SCREENS, {"Sys.qml": follow_test_list}), pool.submit(go, RELOAD)
    screens, reload_ = screens.result(), reload_.result()
if screens[0] is None or reload_[0] is None:
    ok(False, "the real run could not start: %s" % (screens[1] or reload_[1]))
    finish()


def held(d):
    return d.get("awake") is True and d.get("backstop") is False and d.get("lock") is False


out, errs, log = screens
g = lambda step: out.get(step) or {}
ok(errs == "", "screens: no QML error %s" % errs)
ok(held(g("two")) and g("two").get("screens") == 2, "on, two screens: held (%s)" % g("two"))
ok(held(g("first-gone")), "the first screen unplugged: still held (%s)" % g("first-gone"))
ok(held(g("back-and-other-gone")), "it is plugged in again and the other one goes: still held (%s)" % g("back-and-other-gone"))
ok(g("none").get("awake") is True and g("none").get("lock") is False, "no screen at all: the idle lock still does not run (%s)" % g("none"))
ok(held(g("one-back")), "a screen comes back: held there again (%s)" % g("one-back"))
ok(g("off").get("awake") is False and g("off").get("backstop") is True and g("off").get("lock") is True, "switched off: idle and the lock come as before (%s)" % g("off"))

out, errs, log = reload_
ok(errs == "", "reload: no QML error %s" % errs)
ok(held(g("on")) and g("on").get("holds") == "1 1", "on: held (%s)" % g("on"))
ok(held(g("reloaded")) and held(g("reloaded-again")), "the shell reloaded, twice: still on and still held (%s, %s)" % (g("reloaded"), g("reloaded-again")))
ok(g("reloaded-again").get("holds") == "1 3", "with one hold on logind, not one more for every reload (%s)" % g("reloaded-again").get("holds"))
ok(g("off").get("awake") is False and g("off").get("backstop") is True and g("off").get("holds") == "0 3", "switched off: let go (%s)" % g("off"))
ok(g("reloaded-off").get("awake") is False and g("reloaded-off").get("backstop") is True, "off stays off over a reload (%s)" % g("reloaded-off"))
finish()
