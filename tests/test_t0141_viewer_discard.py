#!/usr/bin/env python3
"""T-0141, PRP-0359: Enter on "Discard your changes?" in Photos' viewer keeps the edits.

The question was not marked dangerous, so one Enter was a yes and the edits, which exist nowhere else, were gone. The real
Viewer with real key events, off-screen, in a throwaway home (the harness of test_t0141_sheet_enter.py).
Run: python3 -B tests/test_t0141_viewer_discard.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import pathlib, shutil, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0141_sheet_enter import A, KEYS, STAND_IN  # noqa: E402


def ask(P):
    body = KEYS + r"""
    Viewer { id: pg; Component.onCompleted: Bus.viewerOpen = true }
    function sheet(top) { var hit = null; (function walk(o, d) { if (!o || hit || d > 60) return; if (o.primaryDanger !== undefined && o.shown === true) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(top, 0); return hit; }
    function told(step) { root.say(step, { asks: pg.discardOn, rot: pg.rot, found: !!root.over }); }
    property var plan: [
        [1500, function () { pg.rot = 90; pg.askDiscard("stay"); }],
        [function () { root.over = root.sheet(pg); return !!root.over; }, function () { }],
        [500, function () { root.told("up"); if (!root.over) { Qt.quit(); return; } root.press([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Return]); }],
        [300, function () { root.told("enter"); root.key(Qt.Key_Escape); }],
        [300, function () { root.told("esc"); pg.askDiscard("stay"); }],
        [700, function () { root.press([Qt.Key_Tab, Qt.Key_Return]); }],
        [300, function () { root.told("keep"); pg.askDiscard("stay"); }],
        [700, function () { root.press([Qt.Key_Tab, Qt.Key_Tab, Qt.Key_Return]); root.told("armed"); root.key(Qt.Key_Return); }],
        [300, function () { root.told("yes"); Qt.quit(); }]
    ]
"""
    with A.room("t141v") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "viewer", body)
        if not A.got_all(P, rows, ["up", "enter", "esc", "keep", "armed", "yes"], log, "the real Viewer"):
            return
        at = lambda k: (rows[k]["asks"], rows[k]["rot"])                        # noqa: E731
        P.ok(at("up") == (True, 90) and at("enter") == (True, 90), "Discard your changes?: Enter three times keeps the edits, and it still asks", rows)
        P.ok(at("esc") == (False, 90) and at("keep") == (False, 90), "   Escape, or Tab and Enter (Keep editing), keep them too", rows)
        P.ok(at("armed") == (True, 90) and at("yes") == (False, 0), "   the red button discards them, on its second press", rows)


def main():
    A.TREE["qs"] = A.real("qs")
    if not A.TREE["qs"]:
        print("FAIL qs is not installed, so the real QML could not be run")
        return 1
    work, P = pathlib.Path(tempfile.mkdtemp(prefix="t141-tree-")), A.Part("PRP-0359", "Viewer")
    try:
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        for n in ("photos-io.py", "viewer-io.py"):
            (A.TREE["dir"] / n).write_text(STAND_IN)
        ask(P)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\n".join(P.rows))
    print("test_t0141_viewer_discard: %s" % ("PASS" if not P.bad else "FAIL (%d)" % P.bad))
    return 1 if P.bad else 0


if __name__ == "__main__":
    sys.exit(main())
