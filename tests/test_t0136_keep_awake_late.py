#!/usr/bin/env python3
"""T-0136 (VER-0336): Keep Awake takes its inhibitor when the surface has really drawn, and takes it again when it is lost.

Hyprland ignores an inhibitor made before its surface is on screen, and the first frame can come late. The compositor here
takes one at any time (and has no layer shell), so the order is read off the wire (WAYLAND_DEBUG): each surface's
inhibitor must be made after a first frame has gone out. Two runs of the real Sys, each with two screens:
  late    the first frame comes 6 s after the switch
  lost    every inhibitor is dropped behind the switch's back; an idle clock of 4 s (the lock's stand-in) must not run out
Run: python3 tests/test_t0136_keep_awake_late.py   (exit 0 = PASS)
"""
import concurrent.futures, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker  # noqa: E402

ENTRY = r'''
import Quickshell
import Quickshell.Wayland
import QtQuick
ShellRoot {
    id: root
    IdleMonitor { id: backstop; timeout: 4 }
    function say(step) { console.log("T0136 " + JSON.stringify({ step: step, awake: Sys.keepAwake, idle: backstop.isIdle })); }
    property int at: 0
    property var plan: [@PLAN@]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: { root.plan[root.at][1](); root.at++; if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); } else Qt.quit(); }
    }
}
'''
LATE = '''[1000, function () { root.say("before"); Sys.toggleKeepAwake(); }], [5000, function () { root.say("no-frame-yet"); }],
          [8000, function () { root.say("drawn"); }], [9000, function () { root.say("at-rest"); Sys.toggleKeepAwake(); }], [5500, function () { root.say("off"); }]'''
LOST = '''[1000, function () { Sys.toggleKeepAwake(); }], [6000, function () { root.say("on"); Sys.testDrop(); }],
          [3300, function () { root.say("dropped"); }], [6000, function () { root.say("later"); Sys.testDrop(); }], [6500, function () { root.say("dropped-again"); }]'''
NAME = 'WlrLayershell.namespace: "nyxus-keepawake"\n'
STUBS = {"systemd-inhibit": "#!/bin/sh\nexec sleep 600\n", "nyxus-sound": "#!/bin/sh\nexit 0\n"}


def late(text):
    return text.replace(NAME, NAME + "visible: false\nTimer { interval: 6000; running: true; onTriggered: awakeSurface.visible = true }\n"
                        "Item { id: testItem }\nConnections { target: testItem.Window.window; function onFrameSwapped() { console.log('T0136-FRAME') } }\n", 1)


def lost(text):
    text = text.replace(NAME, NAME + "Connections { target: sys; function onTestDrop() { awakeInhibit.enabled = false; } }\n", 1)
    return text.replace("    readonly property bool keepAwake:", "    signal testDrop()\n    readonly property bool keepAwake:", 1)


def go(a):
    plan, patch, env = a
    return run(ENTRY.replace("@PLAN@", plan), stubs=STUBS, patch={"Sys.qml": patch}, seconds=60, in_order=True, env=dict({"WLR_HEADLESS_OUTPUTS": "2"}, **env))


ok, finish = checker("test_t0136_keep_awake_late")
with concurrent.futures.ThreadPoolExecutor(2) as pool:
    r_late, r_lost = pool.map(go, [(LATE, late, {"WAYLAND_DEBUG": "client"}), (LOST, lost, {})])
if r_late[0] is None or r_lost[0] is None:
    ok(False, "the real run could not start: %s" % (r_late[1] or r_lost[1]))
    finish()

out, errs, log = r_late
g = lambda step: out.get(step) or {}
ok(errs == "", "late: no QML error %s" % errs)
lines = log.split("\n")
marks = {m.group(1): i for i, line in enumerate(lines) for m in [re.search(r'T0136 \{"step":"([^"]+)"', line)] if m}
frames = [i for i, line in enumerate(lines) if "T0136-FRAME" in line]
made = [i for i, line in enumerate(lines) if "create_inhibitor(" in line]
surfaces = {re.search(r"wl_surface[#@](\d+)\)", lines[i]).group(1): i for i in made}        # surface -> its last inhibitor
ok(len(surfaces) == 2, "an inhibitor on each of the two screens (surfaces %s)" % sorted(surfaces))
ok(bool(frames) and all(i > frames[0] for i in surfaces.values()), "and each made after a first frame has gone out (frames at %s, inhibitors at %s)" % (frames, sorted(surfaces.values())))
ok(bool(made) and all(i > marks.get("no-frame-yet", 1 << 30) for i in made), "none is made while there is no picture")
ok(g("no-frame-yet").get("idle") is True, "no frame yet, nothing holds (%s)" % g("no-frame-yet"))
ok(g("drawn").get("awake") is True and g("drawn").get("idle") is False, "the first frame came 6 s late: held (%s)" % g("drawn"))
ok(g("at-rest").get("idle") is False, "and 9 s later still (%s)" % g("at-rest"))
rest = [line for line in lines[marks.get("drawn", 0) + 1:marks.get("at-rest", 0)] if "inhibit" in line or any(re.search(r"wl_surface[#@]%s\." % s, line) for s in surfaces)]
ok("drawn" in marks and "at-rest" in marks and rest == [], "at rest nothing is asked of the compositor (%s)" % rest[:3])
ok(g("off").get("awake") is False and g("off").get("idle") is True, "switched off: idle comes as before (%s)" % g("off"))

out, errs, log = r_lost
ok(errs == "", "lost: no QML error %s" % errs)
ok(g("on").get("idle") is False, "on: held (%s)" % g("on"))
ok(g("dropped").get("idle") is False and g("later").get("idle") is False, "every inhibitor is lost: taken again before the lock's clock runs out (%s, %s)" % (g("dropped"), g("later")))
ok(g("dropped-again").get("awake") is True and g("dropped-again").get("idle") is False, "lost once more: again (%s)" % g("dropped-again"))
finish()
