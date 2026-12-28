#!/usr/bin/env python3
"""T-0276 (PRP-0494), Screenshot: a failure never looks like "nothing there" or "done", judged by what the window shows.

A list of captures that cannot be read says so (never "your last captures stand here", never a nought) and keeps what was
read before; a setting that was not saved goes back and says so; a recording, a wallpaper or a capture that did not happen
is not told as one that did; the editor and a pin of a picture that is gone say that it is gone.

The window is the real one in a headless cage with a scratch HOME (t0265_room.py). Nothing is captured, recorded or set: the
recorder and the wallpaper setter are stand-ins here.

    python3 -B tests/test_t0276_screenshot_faults.py          T276_QS=<quickshell folder> looks at another tree
"""
import json, os, pathlib, struct, sys, zlib

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE)); sys.dont_write_bytecode = True
from t0265_room import Room

QS = pathlib.Path(os.environ.get("T276_QS", HERE.parent)).resolve()
BAD = []


def ok(good, what, seen=""):
    print(("ok    " if good else "FAIL  ") + what + ("" if good else "   " + str(seen)[:400]), flush=True)
    if not good:
        BAD.append(what)


def png(p, w, h):
    def part(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    p.write_bytes(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + b"\x50\x40\x60" * w) * h)) + part(b"IEND", b""))


WRAP = """import QtQuick
import Quickshell
Scope {
    id: w
    property alias app: shot
    readonly property var hub: shot.hubWindow
    readonly property var ed: shot.editorWindow
    readonly property var contentItem: w.ed && w.ed.visible ? w.ed.contentItem : w.hub.contentItem
    property bool visible: true
    property var pinned: null
    function pin(p) { w.pinned = card.createObject(w.hub.contentItem, { path: p, width: 320, height: 120 }); }
    function facts() { return { fault: w.hub.libFault, n: w.hub.shots.length, status: w.hub.status, pending: w.hub.pending, sound: w.hub.pref("sound"), cursor: w.hub.pref("cursor"), sel: w.hub.selPath }; }
    Component { id: card; ShotPinCard {} }
    Screenshot { id: shot }
}
"""
room = Room(QS, app="T276Shot", opened="Bus.screenshotOpen = true")
try:
    (room.tree / "T276Shot.qml").write_text(WRAP)
    with open(room.tree / "qmldir", "a") as f:
        f.write("\nT276Shot 1.0 T276Shot.qml\n")
    pics = room.home / "Pictures/Screenshots"
    pics.mkdir(parents=True)
    for i in (1, 2):
        png(pics / f"nyxus-{i}.png", 320, 200)
    prefs = room.home / ".config/nyxus/screenshot.json"
    prefs.write_text('{"copy": false}')
    for t in ("nyxus-record", "nyxus-set-wallpaper"):
        (room.bin / t).write_text('#!/bin/sh\n[ "$(cat "$ST/%s" 2>/dev/null)" = bad ] && exit 2\nexit 0\n' % t)
        (room.bin / t).chmod(0o755)
    (room.st / "mode").write_text("dead")
    (room.st / "only").write_text("recents")

    def fails(what, how="dead"): return f"printf {how} > $ST/mode; printf '%s' '{what}' > $ST/only"
    F, OK = "win.facts()", "printf ok > $ST/mode"
    step = lambda n, js="0", until="true", sh="true", most=5000, hold=500: {"n": n, "js": js, "until": until, "sh": sh, "most": most, "hold": hold, "get": F}
    said = room.run([
        step("unread", until="win.hub.libFault", hold=1500),
        step("unread-list", "win.hub.page = 'recents'", hold=900),
        step("back", "win.hub.refresh()", "win.hub.shots.length === 2", OK),
        step("hang", "win.hub.refresh()", "win.hub.libFault", fails("recents", "hang"), most=24000),
        step("again", "win.hub.refresh()", "win.hub.libFault === ''", OK),
        step("folder", "win.hub.refresh()", "win.hub.libFault", OK + f"; /usr/bin/chmod 0 '{pics}'"),
        step("folder-back", "win.hub.refresh()", "win.hub.libFault === ''", f"/usr/bin/chmod 755 '{pics}'"),
        step("pref-dead", "win.hub.setPref('sound', true)", "win.hub.status !== ''", fails("setpref")),
        step("pref-two", "win.hub.status = ''; win.hub.setPref('sound', true); win.hub.setPref('cursor', true)", "win.hub.saving === false", OK, hold=1500),
        step("pref-shut", "win.hub.setPref('sound', false)", "win.hub.status !== ''", f"cp '{prefs}' $ST/before; /usr/bin/chmod 0 '{prefs}'"),
        step("rec-bad", "win.hub.status = ''; win.hub.rec('fullscreen')", "/error/.test(win.hub.status)", f"/usr/bin/chmod 644 '{prefs}'; printf bad > $ST/nyxus-record"),
        step("rec-good", "win.hub.status = ''; win.hub.rec('fullscreen')", sh="printf good > $ST/nyxus-record", hold=2500),
        step("cap-dead", "win.hub.status = ''; win.hub.shoot('fullscreen', 0)", "win.hub.pending === ''", fails("fullscreen"), hold=1200),
        step("scroll-dead", "win.hub.status = ''; win.hub.shoot('scroll', 0)", "win.hub.pending === ''", fails("scroll"), hold=1200),
        step("wall-bad", "win.hub.pending = ''; win.hub.shotEntries(win.hub.latest).filter(function (e) { return e.label === 'Set as wallpaper'; })[0].action()", "/not set/.test(win.hub.status)", OK + "; printf bad > $ST/nyxus-set-wallpaper"),
        step("wall-good", "win.hub.shotEntries(win.hub.latest).filter(function (e) { return e.label === 'Set as wallpaper'; })[0].action()", "win.hub.status === 'Wallpaper set'", "printf good > $ST/nyxus-set-wallpaper"),
        step("trash-dead", "win.hub.selPath = win.hub.latest.path; win.hub.trashShot(win.hub.selPath)", sh=fails("trash"), hold=1200),
        step("pin", "win.pin('/nonexistent/gone.png')", sh=OK, hold=900),
        step("edit", "win.pinned.destroy(); win.app.annotate('/nonexistent/gone.png')", "win.ed && win.ed.visible", hold=1200)], secs=170)
    ok(room.done(), "every step is walked", room.log[-900:])
    got = lambda n: (said.get(n) or {}).get("got") or {}
    text = lambda n: " \n ".join((said.get(n) or {}).get("texts", []))
    t = text("unread")
    ok("could not be read" in t and "Your last captures stand here" not in t and "Try again" in t, "a list that cannot be read says so on the Capture page", t)
    t = text("unread-list")
    ok("could not be read" in t and "No shots" not in t and "0 shots" not in t and "Try again" in t, "and on the Recents page, without a nought", t)
    ok(got("back").get("n") == 2 and got("back").get("fault") == "", "another try brings the captures", got("back"))
    ok(bool(got("hang").get("fault")) and got("hang").get("n") == 2, "a helper that hangs is given up, what was read before stays", got("hang"))
    ok("can not be read" in str(got("folder").get("fault")) and got("folder").get("n") == 2, "a folder that cannot be read is named", got("folder"))
    ok(got("pref-dead").get("sound") is False and "Not saved" in str(got("pref-dead").get("status")), "a setting that was not saved goes back and says so", got("pref-dead"))
    now = json.loads(prefs.read_text())
    before = room.st / "before"
    ok(now.get("sound") is True and now.get("cursor") is True and now.get("copy") is False, "two settings one after the other are both saved", now)
    ok(got("pref-shut").get("sound") is True and "can not be read" in str(got("pref-shut").get("status")), "a settings file that cannot be read is not written over, and it is said", got("pref-shut"))
    ok(before.exists() and prefs.read_bytes() == before.read_bytes(), "that file is as it was")
    ok("error" in str(got("rec-bad").get("status")) and "Recording…" not in text("rec-bad"), "a recorder that ends at once is told", got("rec-bad"))
    ok(got("rec-good").get("status") == "", "a recording is told by the recorder's own mark only", got("rec-good"))
    for n in ("cap-dead", "scroll-dead"):
        ok(got(n).get("pending") == "" and "did not finish" in str(got(n).get("status")), n + ": a capture without an answer ends and says so", got(n))
    ok("not set" in str(got("wall-bad").get("status")), "a wallpaper that was not set is not told as set", got("wall-bad"))
    ok(got("wall-good").get("status") == "Wallpaper set", "one that was set is", got("wall-good"))
    ok(str(got("trash-dead").get("sel")).endswith(".png"), "a capture that was not trashed stays chosen", got("trash-dead"))
    ok("This picture cannot be shown" in text("pin") and "gone.png" in text("pin"), "a pin of a picture that is gone says so", text("pin"))
    ok("This picture cannot be shown" in text("edit") and "Nothing to annotate" not in text("edit"), "the editor says that the picture cannot be shown", text("edit"))
    ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
finally:
    if (room.home / "Pictures/Screenshots").exists():
        (room.home / "Pictures/Screenshots").chmod(0o755)
    room.close()
print("%d FAILED" % len(BAD) if BAD else "all passed")
sys.exit(1 if BAD else 0)
