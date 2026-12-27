#!/usr/bin/env python3
"""T-0136 (PRP-0294): Keep Awake holds off the screensaver and the idle lock too.

The real Screensaver and Sys in a headless compositor with nobody at it, short timers (the screensaver's floor is 15 s), and stand-ins for the
lock guard, the sounds and systemd-inhibit. A third idle monitor stands for the lock process's backstop.
Run: python3 tests/test_t0136_keep_awake.py   (exit 0 = PASS)
"""
import pathlib, re, shutil, subprocess, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker, real, QS  # noqa: E402

ENTRY = r'''
import Quickshell
import Quickshell.Wayland
import QtQuick
ShellRoot {
    id: root
    Screensaver { id: ss }
    IdleMonitor { id: backstop; timeout: 4 }
    function say(step) {
        console.log("T0136 " + JSON.stringify({ step: step, saver: ss.shown, lock: ss.lockFired, backstop: backstop.isIdle, awake: Sys.keepAwake }));
    }
    property var plan: [
        [1500, function () { Sys.toggleKeepAwake(); }],
        [19000, function () { root.say("held"); Sys.toggleKeepAwake(); }],
        [19000, function () { root.say("released"); Qt.quit(); }]
    ]
    property int at: 0
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            f();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''

ok, finish = checker("test_t0136_keep_awake")
out, errs, log = run(ENTRY, settings={"power": {"saver_on": 1, "saver_secs": 15, "lock_secs": 600}}, seconds=90, stubs={
    "systemd-inhibit": "#!/bin/sh\nexec sleep 600\n",
    "nyxus-lock-guard": "#!/bin/sh\necho LOCKGUARD-RAN >&2\n",
    "nyxus-sound": "#!/bin/sh\nexit 0\n",
    "nyxus-lock-weather": "#!/bin/sh\nexit 0\n",
})
if out is None:
    ok(False, "the real run could not start: %s" % errs)
    finish()
ok(errs == "", "no QML error %s" % errs)
held, free = out.get("held") or {}, out.get("released") or {}
ok(held.get("awake") is True, "Keep Awake is on (%s)" % held)
ok(held.get("saver") is False, "19 idle seconds with it on and a 15 s screensaver: none")
ok(held.get("backstop") is False, "and the lock process's idle clock does not run out")
ok(free.get("awake") is False and free.get("saver") is True, "switched off: the screensaver comes as before (%s)" % free)
ok(free.get("backstop") is True, "and so does the lock clock")
# The headless compositor here takes an inhibitor made with its surface; Hyprland (0.56.2 and 0.57.2, checked on a
# nested one) ignores it, so it has to be taken after the surface is up.
sysq = (QS / "Sys.qml").read_text(encoding="utf-8")
ok("IdleInhibitor { id: awakeInhibit; window: awakeSurface; enabled: false }" in sysq and "awakeInhibit.enabled = true" in sysq,
   "the inhibitor is taken after its surface is up, never at creation (Hyprland)")
panel = (QS / "SidePanel.qml").read_text(encoding="utf-8")
ok(re.search(r'case "keepawake": return Sys\.keepAwake;', panel) is not None and re.search(r'case "keepawake": Sys\.toggleKeepAwake\(\)', panel) is not None,
   "the flyout's Keep Awake tile is this switch")

# the main shell's own idle lock, with a three-second timer
out, errs, log2 = run(ENTRY, settings={"power": {"saver_on": 0, "saver_secs": 300, "lock_secs": 3}}, seconds=90, stubs={
    "systemd-inhibit": "#!/bin/sh\nexec sleep 600\n",
    "nyxus-lock-guard": "#!/bin/sh\necho LOCKGUARD-RAN >&2\n",
    "nyxus-sound": "#!/bin/sh\nexit 0\n",
    "nyxus-lock-weather": "#!/bin/sh\nexit 0\n",
})
held, free = (out or {}).get("held") or {}, (out or {}).get("released") or {}
ok(held.get("lock") is False, "idle with it on and a three-second lock: the idle lock does not fire (%s)" % held)
ok(free.get("lock") is True and "LOCKGUARD-RAN" in log2, "switched off: it locks again (%s)" % free)
# every Settings page reads Sys, and some checks build them with no compositor at all: Sys must still load there
qs = real("qs")
with tempfile.TemporaryDirectory(prefix="t36o-", dir=str(pathlib.Path.home() / ".cache"), ignore_cleanup_errors=True) as w:
    w = pathlib.Path(w)
    tree = w / "tree"
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git"))
    (tree / "zz_t0136.qml").write_text('''import Quickshell
import QtQuick
ShellRoot { Timer { interval: 1500; running: true; onTriggered: { console.log("T0136-OFF " + Sys.keepAwake); Qt.quit(); } } }
''')
    (w / "r").mkdir(mode=0o700)
    r = subprocess.run(["timeout", "-k", "5", "60", qs, "-p", str(tree / "zz_t0136.qml")], capture_output=True, text=True,
                       env={"PATH": "/usr/bin", "LANG": "C.UTF-8", "HOME": str(w), "XDG_RUNTIME_DIR": str(w / "r"), "QT_QPA_PLATFORM": "offscreen",
                            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent"})
ok("T0136-OFF false" in r.stdout + r.stderr, "Sys loads off screen, where there is no panel backend")
finish()
