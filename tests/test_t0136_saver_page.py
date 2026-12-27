#!/usr/bin/env python3
"""T-0136 (rows 889/913): the screensaver is one place, Settings > Wallpaper.

On/off, the delay, the style and its preview are all on Wallpaper; Lock screen and Keep awake only lead there. The two real pages are loaded in a headless compositor. Every program they would run is a stand-in.
Run: python3 tests/test_t0136_saver_page.py   (exit 0 = PASS)
"""
import pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker, QS  # noqa: E402

STYLES = ["Classic Headliner Sky", "OLED Obsidian Clock"]
ENTRY = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    FloatingWindow {
        implicitWidth: 1200; implicitHeight: 700
        Loader { id: wall; width: 1200; height: 700; source: "SetPageWallpaper.qml" }
        Loader { id: lock; width: 1200; height: 700; source: "SetPageScreenlock.qml" }
    }
    function walk(o, out) {
        if (!o) return out;
        var t = o.title, h = o.heading;
        if (typeof h === "string" && h !== "") out.push("card:" + h);
        else if (typeof t === "string" && t !== "") out.push("row:" + t);
        var kids = o.children || [];
        for (var i = 0; i < kids.length; i++) root.walk(kids[i], out);
        return out;
    }
    function say(step) {
        console.log("T0136 " + JSON.stringify({ step: step, wall: root.walk(wall.item, []), lock: root.walk(lock.item, []),
            style: wall.item && wall.item.saverStyle !== undefined ? wall.item.saverStyle : "",
            stored: SettingsStore.stringValue("saver_style", ""),
            note: wall.item && wall.item.saverNote !== undefined ? wall.item.saverNote : "" }));
    }
    property var plan: [
        [2500, function () { root.say("open"); wall.item.useSaver("obsidian-clock"); }],
        [1500, function () { root.say("chosen"); wall.item.previewSaver(); }],
        [2500, function () { root.say("previewed"); Qt.quit(); }]
    ]
    property int at: 0
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            try { f(); } catch (e) { console.log("T0136 " + JSON.stringify({ step: "threw", what: String(e) })); Qt.quit(); }
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''

ok, finish = checker("test_t0136_saver_page")
out, errs, log = run(ENTRY, seconds=60,
                     settings={"saver_style": "velvet-aurora"},     # one of the three taken out on 2026-12-24 (T-0199)
                     stubs={
                         "nyxus-screensaver": '#!/bin/sh\n# knows --preview\necho "SAVERSTUB $*" >&2\nexit 3\n',
                         "nyxus-wallpaper-ctl": "#!/bin/sh\nexit 0\n",
                         "nyxus-lock-guard": "#!/bin/sh\nexit 0\n",
                         "nyxus-lock-weather": "#!/bin/sh\nexit 0\n",
                         "nyxus-sound": "#!/bin/sh\nexit 0\n",
                         "notify-send": "#!/bin/sh\nexit 0\n",
                     },
                     env={"NYXUS_BIN_DIR": "@BIN@"},
                     # the page puts the installed helpers ahead of PATH: not in this copy
                     patch={"SetPageWallpaper.qml": lambda t: t.replace('PATH="$HOME/.local/bin:/usr/local/bin:$PATH"; ', "")})
if out is None:
    ok(False, "the real run could not start: %s" % errs)
    finish()
ok(errs == "" and "threw" not in out, "both pages load and answer %s %s" % (errs, out.get("threw", "")))
first = out.get("open") or {}
wall, lock = first.get("wall") or [], first.get("lock") or []
for name in ["card:Screensaver", "row:Screensaver", "row:Start after", "card:Screensaver style", "row:Preview"] + ["row:" + s for s in STYLES]:
    ok(name in wall, "Wallpaper has %s" % name)
ok(wall.count("row:Preview") == 1, "one Preview for the screensaver, not two (%d)" % wall.count("row:Preview"))
ok(bool(lock) and not [n for n in lock if n.split(":", 1)[1] in STYLES + ["Screensaver style", "Screensaver"]],
   "Lock screen has no screensaver choice of its own")
ok("row:Wallpaper" in lock, "it leads to Wallpaper")
ok(first.get("style") == "headliner-stars", "a stored style that is gone shows as the default, with no error (%s)" % first.get("style"))
ok(not [n for n in wall if n.startswith("row:4K ")], "the three 4K styles are not offered any more")
ok("row:Glass planet" not in wall, "nor is the glass planet, which comes after 2.0")
chosen = out.get("chosen") or {}
ok(chosen.get("stored") == "obsidian-clock" and chosen.get("style") == "obsidian-clock", "choosing there writes the same key, saver_style (%s)" % chosen.get("stored"))
note = (out.get("previewed") or {}).get("note", "")
ok("SAVERSTUB --preview --style obsidian-clock" in note, "Preview shows the chosen style, and the row says what the helper said (%s)" % note)

code = lambda n: re.sub(r"(?m)//[^\n]*", "", (QS / n).read_text(encoding="utf-8"))
ok("saver_style" not in code("SetPageScreenlock.qml") and "saver_style" not in code("SetPageIdle.qml"), "no other page writes or resets the style")
ok(re.search(r'keys: \[[^\]]*"saver_style"', code("SetPageWallpaper.qml")) is not None, "Wallpaper's Reset gives the style back")
for n in ("SetPageScreenlock.qml", "SetPageIdle.qml"):
    ok('Bus.openSettings("wallpaper")' in code(n), "%s keeps a link to Wallpaper" % n)
finish()
