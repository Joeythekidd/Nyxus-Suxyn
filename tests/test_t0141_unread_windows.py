#!/usr/bin/env python3
"""T-0141: Photos' two windows and a settings file that can not be read: nothing the window holds goes into it, also not
once it can be read again, and a refused change to the library folders is said and changes nothing.

The real Viewer and PhotosLib on the real helpers, off-screen, in a throwaway home (the harness of test_t0141_sheet_enter.py).
Run: python3 -B tests/test_t0141_unread_windows.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import json, os, pathlib, shutil, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0141_sheet_enter import A  # noqa: E402
from test_t0141_unreadable import PHOTOS, PNG, VIEWER  # noqa: E402


def room_of(w):
    h = w / "h"
    for d in ("Pictures", ".local/share/nyxus/photos"):
        (h / d).mkdir(parents=True)
    (h / "Pictures/p.png").write_bytes(PNG)
    v, p = h / ".config/nyxus/viewer.json", h / ".local/share/nyxus/photos/config.json"
    v.write_text(json.dumps(dict(VIEWER, rotations={str(h / "Pictures/p.png"): 90})))
    p.write_text(json.dumps(PHOTOS))
    A.link(w, "python3", "chmod", "nice", "ionice")
    return h, v, p


def viewer(P):
    body = r"""
    Viewer { id: pg; Component.onCompleted: Bus.viewerOpen = true }
    readonly property string home: Quickshell.env("HOME")
    property var plan: [
        [1500, function () { pg.openPath(root.home + "/Pictures/p.png"); }],
        [function () { return pg.current.length > 0; }, function () { }],
        [1500, function () { root.say("closed", { current: pg.current }); Quickshell.execDetached(["chmod", "600", root.home + "/.config/nyxus/viewer.json"]); }],
        [600, function () { pg.persistNow(); }],
        [1500, function () { root.say("saved", {}); pg.openPath(root.home + "/Pictures/p.png"); }],
        [1500, function () { root.say("again", { strip: pg.stripOn, info: pg.infoOn, zoom: pg.zoom, interval: pg.interval, rot: pg.rot }); pg.infoOn = false; pg.persistNow(); }],
        [1500, function () { root.say("end", {}); Qt.quit(); }]
    ]
"""
    with A.room("t141u") as w:
        h, v, _p = room_of(w)
        pic, was = str(h / "Pictures/p.png"), json.loads(v.read_text())
        v.chmod(0)
        rows, log = A.qml(w, "unread", body)
        v.chmod(0o600)
        if not A.got_all(P, rows, ["closed", "saved", "again", "end"], log, "the real Viewer"):
            return
        P.ok(rows["closed"]["current"] == pic, "the picture is shown although viewer.json can not be read", rows)
        a = rows["again"]
        P.ok((a["strip"], a["info"], a["interval"], a["rot"]) == (False, True, 8, 90), "readable again: a save from the window left every setting and the turn as they were", a)
        P.ok(json.loads(v.read_text()) == dict(was, info_visible=False, last_file=pic), "and from then on changes are saved again", v.read_text())
        P.ok("viewer.json" in (w / "calls").read_text(), "the person was told, with the file's name", (w / "calls").read_text())


def folders(P):
    body = r"""
    PhotosLib { id: lib; onNotice: function (t) { root.heard = t; } }
    property string heard: ""
    property var plan: [
        [1500, function () { root.heard = ""; lib.removeRoot("/mnt/other"); }],
        [1500, function () { root.say("refused", { heard: root.heard }); Quickshell.execDetached(["chmod", "600", Quickshell.env("HOME") + "/.local/share/nyxus/photos/config.json"]); }],
        [600, function () { root.heard = ""; lib.removeRoot("/mnt/other"); }],
        [1500, function () { root.say("done", { heard: root.heard, roots: lib.config.config.roots }); Qt.quit(); }]
    ]
"""
    with A.room("t141p") as w:
        _h, _v, p = room_of(w)
        p.chmod(0)
        rows, log = A.qml(w, "roots", body)
        p.chmod(0o600)
        if not A.got_all(P, rows, ["refused", "done"], log, "the real PhotosLib"):
            return
        P.ok("config.json" in rows["refused"]["heard"], "a library folder that could not be taken out: said, with the file's name", rows)
        P.ok(json.loads(p.read_text())["roots"][:1] == PHOTOS["roots"][:1] and "/mnt/other" not in json.loads(p.read_text())["roots"], "readable again: it is taken out, the other one stays", p.read_text())
        P.ok(json.loads(p.read_text())["exclude"] == PHOTOS["exclude"], "and the folders left out are still left out", p.read_text())


def main():
    A.TREE["qs"] = A.real("qs")
    if not A.TREE["qs"] or os.getuid() == 0:
        print("FAIL qs is not installed, or this is root, so it could not be tried")
        return 1
    work, P = pathlib.Path(tempfile.mkdtemp(prefix="t141-tree-")), A.Part("PRP-0346", "Photos windows")
    try:
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        viewer(P)
        folders(P)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\n".join(P.rows))
    print("test_t0141_unread_windows: %s" % ("PASS" if not P.bad else "FAIL (%d)" % P.bad))
    return 1 if P.bad else 0


if __name__ == "__main__":
    sys.exit(main())
