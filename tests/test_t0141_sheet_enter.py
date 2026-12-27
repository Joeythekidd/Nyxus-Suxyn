#!/usr/bin/env python3
"""T-0141, PRP-0334: Enter never says yes to a dangerous question. Fixed once, in AppSheet; every page that asks with it follows.

Screenshot (Move to Trash), Phone settings (Forget) and Photos (Delete permanently, Delete album) ask with the red button.
Enter on such a question took it at once, without the second press the button itself wants, and no key reached a button.

The real AppSheet and the real pages with real key events, off-screen, on stand-in helpers and in throwaway homes.
Run: python3 -B tests/test_t0141_sheet_enter.py     (exit 0 = PASS)     T141_TREE=<checkout> tests another tree
"""
import concurrent.futures, json, os, pathlib, shutil, sys, tempfile, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, the real shell off-screen and the plan runner)

A.QS = pathlib.Path(os.environ.get("T141_TREE") or A.REPO) / "quickshell"
KEYS = r"""
    property var keys: null
    property var over: null
    function key(k) { if (!root.keys) root.keys = Qt.createQmlObject("import QtTest; TestEvent { }", root.over); root.keys.keyClick(k, 0, -1); }
    function press(list) { list.forEach(function (k) { root.key(k); }); }
"""


def part_sheet(P):
    body = KEYS + r"""
    property var log: []
    FloatingWindow { id: fw; implicitWidth: 900; implicitHeight: 600; visible: true
        Row { SetButton { id: b1; text: "behind"; onClicked: root.log.push("behind") } SetButton { text: "behind"; onClicked: root.log.push("behind") } }
        AppSheet { id: s; title: "Question"; body: "Text"; onPrimary: root.did("primary"); onSecondary: root.did("secondary"); onCancelled: root.did("cancel") } }
    function did(what) { root.log.push(what); s.shown = false; }
    function ask(o) { root.log = []; s.primaryDanger = o.danger === true; s.password = o.field === true; s.secondaryText = o.second || ""; s.secondaryDanger = o.second !== undefined; s.shown = true; }
    function told(step) { root.say(step, { did: root.log.slice(), shown: s.shown, focus: s.activeFocus }); }
    property var plan: [
        [600, function () { root.over = s; root.ask({ danger: true }); }],
        [500, function () { root.press([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Return]); root.told("danger"); root.press([Qt.Key_Tab, Qt.Key_Return]); }],
        [200, function () { root.told("tab"); root.ask({ danger: true }); }],
        [500, function () { root.press([Qt.Key_Tab, Qt.Key_Tab, Qt.Key_Return]); root.told("armed"); root.key(Qt.Key_Escape); }],
        [200, function () { root.told("esc"); root.ask({ danger: true }); }],                                    // at once again: nothing is armed or focused any more
        [300, function () { root.press([Qt.Key_Return]); root.told("again"); root.press([Qt.Key_Left, Qt.Key_Return]); root.told("again2"); root.key(Qt.Key_Return); }],
        [200, function () { root.told("yes"); root.ask({ danger: true }); }],
        [500, function () { var on = [], i; for (i = 0; i < 7; i++) { root.key(Qt.Key_Tab); on.push(s.activeFocus); } for (i = 0; i < 7; i++) { root.key(Qt.Key_Backtab); on.push(s.activeFocus); }
                          root.say("round", { on: on }); root.press([Qt.Key_Right, Qt.Key_X]); root.told("round2"); root.key(Qt.Key_Escape); }],
        [200, function () { root.ask({}); }],
        [500, function () { root.key(Qt.Key_Return); }],
        [200, function () { root.told("plain"); root.ask({ field: true }); }],
        [500, function () { root.press([Qt.Key_A, Qt.Key_B, Qt.Key_Left, Qt.Key_C]); root.say("typed", { value: s.value }); root.key(Qt.Key_Return); }],
        [200, function () { root.told("field"); root.ask({ field: true, danger: true }); }],
        [500, function () { root.press([Qt.Key_A, Qt.Key_Return]); root.told("fielddanger"); root.press([Qt.Key_Tab, Qt.Key_Tab, Qt.Key_Tab, Qt.Key_B]); root.say("back", { value: s.value }); root.key(Qt.Key_Escape); }],
        [200, function () { root.ask({ second: "Discard" }); }],
        [500, function () { root.press([Qt.Key_Tab, Qt.Key_Tab, Qt.Key_Return]); root.told("second"); root.key(Qt.Key_Return); }],
        [200, function () { root.told("second2"); Qt.quit(); }]
    ]
"""
    with A.room("t141s") as w:
        rows, log = A.qml(w, "sheet", body)
        steps = ["danger", "tab", "armed", "esc", "again", "again2", "yes", "round", "round2", "plain", "typed", "field", "fielddanger", "back", "second", "second2"]
        if not A.got_all(P, rows, steps, log, "the real AppSheet"):
            return
        did = lambda k: rows[k]["did"]                                          # noqa: E731
        P.ok(did("danger") == [] and rows["danger"]["shown"], "a dangerous question: Enter three times does nothing, it still stands", rows["danger"])
        P.ok(did("tab") == ["cancel"], "Tab, Enter: that is Cancel", rows["tab"])
        P.ok(did("armed") == [] and did("esc") == ["cancel"], "the red button: the first Enter only arms it; Escape still cancels", (rows["armed"], rows["esc"]))
        P.ok(did("again") == [] and did("again2") == [] and rows["again2"]["shown"], "asked again at once: no button is left armed or focused", (rows["again"], rows["again2"]))
        P.ok(did("yes") == ["primary"], "Enter, and Enter again on the red button: done, once", rows["yes"])
        P.ok(all(rows["round"]["on"]) and rows["round2"]["focus"] and did("round2") == [], "however often Tab is pressed, the keyboard stays with the question", (rows["round"], rows["round2"]))
        P.ok(did("plain") == ["primary"], "a question about something harmless keeps its Enter", rows["plain"])
        P.ok(rows["typed"]["value"] == "acb" and did("field") == ["primary"], "a field: the arrows are the caret's, Enter answers, once", (rows["typed"], rows["field"]))
        P.ok(did("fielddanger") == [] and rows["back"]["value"] == "ab", "a field under a red button: Enter in it is no yes; Tab comes round to it", (rows["fielddanger"], rows["back"]))
        P.ok(did("second") == [] and did("second2") == ["secondary"], "the second choice can be reached with Tab too, and asks twice when it is red", (rows["second"], rows["second2"]))


PAGES = {
    "Screenshot: Move to Trash": ("shot", 'ShotHub { id: pg; Component.onCompleted: Bus.screenshotOpen = true }', 'pg.askTrash = "/x/shot.png"', ["trash", "/x/shot.png"]),
    "Phone: Forget": ("phone", 'property alias pg: ld.item\n    FloatingWindow { implicitWidth: 1000; implicitHeight: 700; visible: true; Loader { id: ld; anchors.fill: parent; source: "SetPagePhone.qml" } }', 'pg.forgetAsk = "0011"', ["forget", "0011"]),
    "Photos: Delete permanently": ("purge", None, 'pg.askPurge(["a.jpg"])', ["purge", "a.jpg"]),
}
PHOTOS = r"""FloatingWindow { implicitWidth: 1100; implicitHeight: 760; visible: true
        QtObject { id: wn; property string notice: ""; property var noticeRun: null; property bool active: true; property real x: 0; property real y: 0; function say(t) { } function holdNotice() { } function runNoticeUndo() { } }
        PhotosLib { id: pl }
        PhotosLibrary { id: pg; anchors.fill: parent; lib: pl; win: wn } }"""


def page(title):
    def part(P):
        name, make, ask, want = PAGES[title]
        body = KEYS + "    %s\n" % (make or PHOTOS) + r"""
    function up() { var h = root.over && root.over.shown ? root.over : root.sheetUp(pg); return !!h; }
    function sheetUp(top) { var hit = null; (function walk(o, d) { if (!o || hit || d > 60) return; if (o.primaryDanger === true && o.shown === true) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(top, 0); if (hit) root.over = hit; return hit; }
    property var plan: [
        [1500, function () { %s; }],
        [700, function () { root.say("up", { up: root.up() }); if (!root.over) { Qt.quit(); return; } root.press([Qt.Key_Return, Qt.Key_Enter, Qt.Key_Return]); }],
        [300, function () { root.say("enter", { up: root.up() }); root.press([Qt.Key_Tab, Qt.Key_Tab, Qt.Key_Return]); root.say("armed", { up: root.up() }); root.key(Qt.Key_Return); }],
        [900, function () { root.say("done", { up: root.up() }); Qt.quit(); }]
    ]
""" % ask
        with A.room("t141p") as w:
            A.link(w, "python3")
            A.stub(w, "nyxus-phone-usb", "echo '{}'")
            rows, log = A.qml(w, name, body, NYXUS_PHONE_USB=w / "bin/nyxus-phone-usb")
            if not A.got_all(P, rows, ["up", "enter", "armed", "done"], log, title):
                return
            f = w / "out/io.log"
            did = [json.loads(ln) for ln in f.read_text().splitlines()] if f.exists() else []
            did += [ln.split()[1:] for ln in A.calls(w, "nyxus-phone-usb")]
            did = [d for d in did if d[:1] == want[:1]]
            P.ok(rows["up"]["up"] and rows["enter"]["up"], "%s: Enter three times, and the question still stands" % title, (rows, did))
            P.ok(rows["armed"]["up"] and not rows["done"]["up"] and did == [want], "   Tab to the red button, Enter arms it, Enter again does it, once", (rows, did, log[-600:]))
    return part


STAND_IN = """import json, os, sys
with open(os.environ["T90_OUT"] + "/io.log", "a") as fh: fh.write(json.dumps(sys.argv[1:]) + "\\n")
print(json.dumps({"ok": True, "items": [], "shots": [], "purged": 1, "sections": {}, "albums": [], "count": 0}))
"""


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t141-tree-")), 0
    try:
        A.TREE["qs"] = A.real("qs")
        if not A.TREE["qs"]:
            print("FAIL qs is not installed, so the real QML could not be run")
            return 1
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        for n in ("photos-io.py", "screenshot-io.py"):
            (A.TREE["dir"] / n).write_text(STAND_IN)

        def one(job):
            P = A.Part("PRP-0334", job[0])
            try:
                job[1](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(2) as ex:                # two shells at once at most
            parts = list(ex.map(one, [("the sheet", part_sheet)] + [(t, page(t)) for t in PAGES]))
        for P in parts:
            print("\n%s: %s\n%s" % (P.name, P.title, "\n".join(P.rows)))
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0141_sheet_enter: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
