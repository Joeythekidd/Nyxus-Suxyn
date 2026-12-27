#!/usr/bin/env python3
"""T-0218, the pop-up family: notices, menus, dialogs, tooltips and the volume pop-up are told by the wine line.

  text    what the files must say (no shell is started): the names of groups are offered for translation, the volume
          pop-up fills like everything that fills, a reply that is being written keeps the keyboard
  plain   the real notices, sheets, menus and tips are built from the tree in a throwaway home (Qt's offscreen platform:
          no display, no bus, no live compositor) and MEASURED, with real key presses and real clicks:
            - a reply can be TYPED: until T-0218 the field's words stood inside a face that is not shown under the black
              glass, so the box opened and took nothing
            - no answer's words are cut, however many there are ("Dis..." stood there for "Dismiss")
            - a very long sender's name leaves the line room to tell the time that is left
            - a task nobody knows the length of claims no share; under Reduce motion its light stands still
            - a question is written once: in the frame's line when it fits, inside the frame when it does not
            - the white answer is the one Enter gives; an answer that destroys is never white
            - a group's name in a menu is never the keyboard's; Down goes from row to row
  large   the same once more with larger text and High contrast

Run: python3 -I -B tests/test_t0218_popups.py [text|plain|large] [--tree DIR]     (exit 0 = PASS; under a minute)
"""
import importlib.util, pathlib, re, shutil, sys, tempfile, traceback

HERE = pathlib.Path(__file__).resolve().parent
ARGS = sys.argv[1:]
QS = pathlib.Path(ARGS[ARGS.index("--tree") + 1]).resolve() if "--tree" in ARGS else HERE.parent / "quickshell"
ONLY = [a for i, a in enumerate(ARGS) if not a.startswith("--") and (i == 0 or ARGS[i - 1] != "--tree")]
_spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(_spec)      # the bench: a sealed PATH, a home, one run of the real tree
_spec.loader.exec_module(B)

LOOK = '{"schema_version":5,"look_set":"ice","sky_glass":true,"glass_rich":true,"accent_tone":"orchid","theme_black_glass":true,"theme_wear":3%s}'

BODY = r"""
    function shown(i) { for (var p = i; p; p = p.parent) if (!p.visible || p.opacity === 0) return false; return true; }
    function walk(i, f) { if (!i) return; f(i); var c = i.children || []; for (var k = 0; k < c.length; k++) root.walk(c[k], f); }
    function all(top, test) { var o = []; root.walk(top, function (i) { try { if (root.shown(i) && test(i)) o.push(i); } catch (e) {} }); return o; }
    function isText(i) { return i.text !== undefined && i.font !== undefined && i.elide !== undefined; }
    // a text that is cut: it ends in dots, or it is one line that is wider than its place
    function cut(i) { return i.truncated === true || (i.lineCount === 1 && Math.ceil(i.implicitWidth) > Math.ceil(i.width) + 1); }
    function spot(i, top) { var p = i.mapToItem(top, 0, 0); return { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(i.width), h: Math.round(i.height) }; }
    function hit(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
    function buttons(top) { return root.all(top, function (i) { return i.clicked !== undefined && i.text !== undefined && String(i.text).length > 0 && i.width > 0 && i.elide === undefined; }); }
    function words(b) { return root.all(b, root.isText).filter(function (t) { return String(t.text) === String(b.text); }); }
    TestEvent { id: ev }
    function click(i) { var p = i.mapToItem(win.contentItem, i.width / 2, i.height / 2); ev.mouseClick(win.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1); }
    function key(k, m) { ev.keyClick(k, m || Qt.NoModifier, -1); }

    QtObject { id: hostO
        property var sent: []
        function resolve(summary, appName, remId) {
            var a = function (t) { return { text: t, invoke: function () {} }; };
            if (appName === "Chat") return { iconSrc: "", acts: [], defaultAct: null, canReply: true, replyHint: "" };
            return { iconSrc: "", acts: [a("Remind me later"), a("Dismiss"), a("Open the calendar")], defaultAct: null };
        }
        function sendReply(summary, appName, text) { hostO.sent = hostO.sent.concat([[summary, appName, text]]); }
    }
    property var said: []
    FloatingWindow { id: win; visible: true; implicitWidth: 1500; implicitHeight: 1000
        ToastStack { id: ts; width: 380; atTop: true; host: hostO; maxCards: 6; stayMs: 9000000; still: true }
        Item { id: layer; anchors.fill: parent
            MenuCard { id: mc; x: 400; y: 8; hostX: 400; hostY: 8; boundsW: 1500; boundsFloor: 990; subLayer: layer; title: "notes.txt"
                entries: [ { separator: true, label: "Sort by" }, { label: "Name", check: true, action: function () {} }, { label: "Size", check: false, action: function () {} },
                           { separator: true }, { separator: true, label: "Order" }, { label: "Smallest first", action: function () {} },
                           { separator: true }, { label: "Delete", danger: true, action: function () { root.said = root.said.concat(["deleted"]); } }, { separator: true, label: "Nothing here" } ] } }
        Item { x: 700; y: 0; width: 700; height: 240; AppSheet { id: asBody; shown: true; title: "Leave without saving?"; body: "Two files have changes."; primaryText: "Save"; secondaryText: "Leave" } }
        Item { x: 700; y: 240; width: 700; height: 200; AppSheet { id: asBare; shown: true; title: "Leave without saving?"; primaryText: "Save"; onPrimary: root.said = root.said.concat(["saved"]) } }
        Item { x: 700; y: 440; width: 700; height: 260
            AppSheet { id: asLong; shown: true; title: "Delete “Holiday pictures from the summer of 2026 (copy, the second one).zip” for good?"; body: "Nothing can bring it back."; primaryText: "Delete"; primaryDanger: true } }
        Item { x: 700; y: 700; width: 700; height: 300; AskSheet { id: ask; anchors.fill: parent } }
        Item { x: 400; y: 700; width: 280; height: 280
            SetTooltip { id: tip1; text: "New window"; kbd: "Ctrl+Shift+N" }
            SetTooltip { id: tip2; y: 60; text: "Larger"; kbd: "Ctrl++" }
            SetTooltip { id: tip3; y: 120; text: "No keys" } }
    }
    function sheet(s) {
        var t = root.all(s, root.isText).filter(function (x) { return String(x.text) === s.title; });
        var b = root.all(s, function (i) { return i._bSolid !== undefined && String(i.text).length > 0; });
        var fr = root.all(s, function (i) { return i.inLine !== undefined && i.question !== undefined; })[0];
        return { times: t.length, cut: t.some(root.cut), inLine: fr ? fr.inLine : null, frame: fr ? fr.on === true : null,
                 white: b.filter(function (x) { return x._bSolid; }).map(function (x) { return String(x.text); }), answers: b.map(function (x) { return String(x.text); }),
                 cutAnswers: b.filter(function (x) { return root.words(x).some(root.cut); }).map(function (x) { return String(x.text); }) };
    }
    function card(c) {
        var bs = root.buttons(c), rs = bs.map(function (b) { return root.spot(b, c); }), over = 0, out = 0;
        for (var i = 0; i < rs.length; i++) {
            if (rs[i].x < 0 || rs[i].x + rs[i].w > c.width || rs[i].y + rs[i].h > c.height) out++;
            for (var k = i + 1; k < rs.length; k++) if (root.hit(rs[i], rs[k])) over++;
        }
        var line = root.all(c, function (i) { return i.midY !== undefined && i.from !== undefined && i.to !== undefined; })[0];
        var busy = root.all(c, function (i) { return i.room !== undefined && i.at !== undefined && i.radius !== undefined; })[0];
        var bar = root.all(c, function (i) { return i.trackH !== undefined && i.meter !== undefined; })[0];
        return { buttons: bs.map(function (b) { return String(b.text); }), cut: bs.filter(function (b) { return root.words(b).some(root.cut); }).map(function (b) { return String(b.text); }), over: over, out: out,
                 line: line ? Math.round(line.to - line.from) : -1, room: line ? Math.round(line.width) : -1, busy: busy ? busy.at : null, share: bar ? bar.value : null, counted: c.counted === true };
    }
    function field() { return root.all(ts, function (i) { return i.selectByMouse === true && i.cursorPosition !== undefined; })[0] || null; }
    function openReply() { var r = root.buttons(ts.cardAt(0)).filter(function (b) { return b.text === "Reply"; })[0]; if (r) root.click(r); }
    property var plan: [
        [400, function () {
            var now = new Date(2026, 11, 24, 23, 45).getTime();
            ts.push({ summary: "Mika", body: "Are we still on?", appName: "Chat", remId: "1", at: now });
            ts.push({ summary: "Dentist at 9:30", body: "Tomorrow", appName: "A calendar with a very long name of its own", remId: "2", at: now });
            ts.progress("upd", "Getting updates", "", -1, null);
            ts.progress("dl", "Downloading", "1.3 of 2.1 GB", 0.64, null);
            ask.show({ title: "Keep both files?", body: "There is one of that name already.", choices: [{ id: "both", label: "Keep both" }, { id: "over", label: "Replace", danger: true }], defaultId: "both" }, null); }],
        [1500, function () {
            root.say("cards", { got: [0, 1, 2, 3].map(function (i) { return root.card(ts.cardAt(i)); }) });
            root.say("sheets", { body: root.sheet(asBody), bare: root.sheet(asBare), long: root.sheet(asLong), ask: root.sheet(ask) });
            root.say("tips", { one: tip1.keys, two: tip2.keys, none: tip3.keys, caps: [tip1, tip2, tip3].map(function (t) { return root.all(t, function (i) { return i.text !== undefined && i.border !== undefined; }).length; }) });
            var rows = mc.rows, groups = rows.filter(function (e) { return e.separator === true; }).map(function (e) { return String(e.label || ""); });
            var names = root.all(mc, root.isText).filter(function (t) { return groups.indexOf(String(t.text)) >= 0 && String(t.text) !== ""; });
            root.say("menu", { groups: groups, named: names.map(function (t) { return String(t.text); }), cut: names.some(root.cut), high: mc.sepH !== undefined ? [mc.sepH({ separator: true, label: "x" }), mc.sepH({ separator: true })] : null }); }],
        [100, function () { mc.forceActiveFocus(); mc.setCurrent(-1); var seen = [];
            for (var i = 0; i < 5; i++) { mc.handleKey(Qt.Key_Down, "", 0); seen.push(mc.currentIndex >= 0 ? String(mc.rows[mc.currentIndex].label || "") + (mc.rows[mc.currentIndex].separator ? " (a separator)" : "") : "-"); }
            root.say("down", { seen: seen }); }],
        [100, function () { root.openReply(); }],
        [400, function () { root.say("open", { field: !!root.field(), focus: root.field() ? root.field().activeFocus : false, replies: ts.replies });
            [Qt.Key_S, Qt.Key_E, Qt.Key_E, Qt.Key_Space, Qt.Key_Y, Qt.Key_O, Qt.Key_U].forEach(function (k) { root.key(k); }); }],
        [200, function () { root.say("typed", { text: root.field() ? root.field().text : null }); root.key(Qt.Key_Escape); }],
        [200, function () { root.say("escaped", { field: !!root.field(), replies: ts.replies, cards: ts.count }); root.openReply(); }],
        [400, function () { [Qt.Key_O, Qt.Key_K].forEach(function (k) { root.key(k); }); root.key(Qt.Key_Return); }],
        [900, function () { root.say("sent", { sent: hostO.sent, replies: ts.replies, cards: ts.count }); }],
        [100, function () { asBare.forceActiveFocus(); asBare.enter(); root.say("enter", { said: root.said }); }],
        [200, function () { Qt.quit(); }]
    ]
"""


def read(p):
    return (QS / p).read_text(encoding="utf-8")


def code(text):
    return re.sub(r"(?m)(^|\s)//[^\n]*", r"\1", text)


def part_text(P):
    named = [(f.name, ln.strip()) for f in sorted(QS.rglob("*.qml")) if "tests" not in f.parts and "tools" not in f.parts
             for ln in code(f.read_text(encoding="utf-8")).splitlines() if re.search(r"\bseparator: true, label:", ln)]
    P.ok(len(named) >= 15, "menus name their groups (%d of them)" % len(named), named)
    bare = [n for n in named if re.search(r"separator: true, label: (?!qsTr\(\"|isDir \? qsTr\(\")", n[1])]
    P.ok(not bare, "every group's name is offered for translation", bare)
    ctx = code(read("ContextMenu.qml"))
    bare = re.findall(r'label: "[^"]+"', ctx)
    P.ok(not bare, "every row of the desktop's menus is offered for translation", bare)
    osd = re.search(r"MbBar \{[^}]*\}", code(read("OsdCard.qml")))
    P.ok(osd and "meter: true" in osd.group(0) and "knob" not in osd.group(0),
         "the volume pop-up's bar shows a level: it fills wine into copper and has no knob to pull", osd and osd.group(0))
    toasts = code(read("Toasts.qml"))
    P.ok(len(re.findall(r"keyboardFocus: (\w+)\.hovered \|\| \1\.replies > 0 \? WlrKeyboardFocus\.OnDemand : WlrKeyboardFocus\.None", toasts)) == 2,
         "both windows of notices keep the keyboard while a reply is being written, wherever the pointer goes")
    stack = code(read("ToastStack.qml"))
    P.ok("onReplyOpenChanged: stack.replies += tc.replyOpen ? 1 : -1" in stack and "Component.onDestruction: if (tc.replyOpen) stack.replies -= 1" in stack,
         "a card that goes with its reply open gives the keyboard back")
    card = code(read("ToastCard.qml"))
    P.ok(card.count("card.height - 5") == 0, "under the black glass the time that is left runs on the head line, not along the card's foot")
    P.ok(re.search(r"running: walk\.visible && !card\.still", card) is not None, "the busy light stands still under Reduce motion")
    frame = code(read("BoardFrame.qml"))
    P.ok("font.capitalization: bf.sentence ? Font.MixedCase : Font.AllUppercase" in frame, "a question in the frame's line is written as it was asked, not in capitals")


def live(P, name, more):
    with B.room(name) as w:
        (w / "h/.config/nyxus/settings.json").write_text(LOOK % more)
        rows, log = B.qml(w, name, BODY, 60)
        if not B.got_all(P, rows, ("cards", "sheets", "tips", "menu", "down", "open", "typed", "escaped", "sent", "enter"), log, name):
            return
        chat, many, busy, load = rows["cards"]["got"]
        P.ok(many["buttons"] == ["Remind me later", "Dismiss", "Open the calendar"] and not many["cut"] and not many["over"] and not many["out"],
             "three long answers stand whole, beside or under each other, inside the card", many)
        P.ok(many["line"] >= many["room"] * 0.25 and chat["line"] > many["line"], "a very long sender's name leaves the line a quarter of the way", (chat, many))
        P.ok(busy["share"] == 0 and busy["busy"] == 0.5 and not busy["counted"], "a task of unknown length claims no share, and its light stands still when motion is reduced", busy)
        P.ok(load["counted"] and abs(load["share"] - 0.64) < 0.001 and load["busy"] is None, "a known share is the card's large figure and its bar", load)
        s = rows["sheets"]
        P.ok(s["body"]["frame"] and s["body"]["inLine"] and s["body"]["times"] == 1 and not s["body"]["cut"], "a short question with something under it stands in the frame's line, once", s["body"])
        P.ok(s["bare"]["frame"] and s["bare"]["inLine"] is False and s["bare"]["times"] == 1, "a question alone stands inside a whole frame, once", s["bare"])
        P.ok(s["long"]["inLine"] is False and s["long"]["times"] == 1 and not s["long"]["cut"], "a question too long for the line is wrapped inside, uncut", s["long"])
        P.ok(s["body"]["white"] == ["Save"] and s["bare"]["white"] == ["Save"] and s["ask"]["white"] == ["Keep both"], "the white answer is the one Enter gives", s)
        P.ok(s["long"]["white"] == [] and "Delete" in s["long"]["answers"], "an answer that destroys is never the white one", s["long"])
        P.ok(not any(s[k]["cutAnswers"] for k in ("body", "bare", "long", "ask")), "no answer's words are cut", s)
        P.ok(rows["enter"]["said"] == ["saved"], "Enter gives the white answer, and nothing in the menu was run on the way", rows["enter"])
        t = rows["tips"]
        P.ok(t["one"] == ["Ctrl", "Shift", "N"] and t["two"] == ["Ctrl", "+"] and t["none"] == [] and t["caps"] == [3, 2, 0], "a tip's shortcut is drawn key by key, \"+\" too", t)
        m = rows["menu"]
        P.ok(m["groups"] == ["Sort by", "Order", ""] and m["named"] == ["Sort by", "Order"] and not m["cut"], "a menu shows its groups' names; an empty group and a line at the end are not drawn", m)
        P.ok(m["high"] and m["high"][0] > m["high"][1] > 1, "a group's name has its own height, a plain line is thin", m)
        P.ok(rows["down"]["seen"][:4] == ["Name", "Size", "Smallest first", "Delete"] and not any("separator" in x for x in rows["down"]["seen"]), "Down goes from row to row and never stands on a group's name", rows["down"])
        P.ok(rows["open"]["field"] and rows["open"]["focus"] and rows["open"]["replies"] == 1, "Reply opens a field that has the keyboard", rows["open"])
        P.ok((rows["typed"]["text"] or "").lower() == "see you", "what is typed stands in it", rows["typed"])
        P.ok(not rows["escaped"]["field"] and rows["escaped"]["replies"] == 0 and rows["escaped"]["cards"] == 4, "Escape closes the field and keeps the notice", rows["escaped"])
        got = rows["sent"]
        P.ok([[a, b, c.lower()] for a, b, c in got["sent"]] == [["Mika", "Chat", "ok"]] and got["replies"] == 0 and got["cards"] == 3, "Enter sends the reply once, to its sender, and the card goes", got)


def part_plain(P):
    live(P, "plain", "")


def part_large(P):
    live(P, "large", ',"high_contrast":true,"font_scale":1.25')


ALL = {"text": part_text, "plain": part_plain, "large": part_large}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t218-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        B.TREE["dir"] = work / "tree"
        if B.TREE["qs"]:
            shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        B.HEAD = B.HEAD.replace('import QtQuick\n', 'import QtQuick\nimport QtTest\n', 1)
        for name, fn in ALL.items():
            if ONLY and name not in ONLY:
                continue
            P = B.Part(name, name)
            try:
                if fn is part_text or B.TREE["qs"]:
                    fn(P)
                else:
                    P.skip("Quickshell is not installed")
            except Exception:
                P.ok(False, "the part ran to its end", traceback.format_exc())
            print("== " + name + "\n" + "\n".join(P.rows), flush=True)
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0218_popups: %s (%d failed)" % ("PASS" if not bad else "FAIL", bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
