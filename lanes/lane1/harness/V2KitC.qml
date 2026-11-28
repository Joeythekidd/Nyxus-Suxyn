// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2KitC - VERIFIER L1 ROUND 2 HARNESS ONLY. QtTest cases KitTest and V1KitB do not make:
// value pill Home/End/type-ahead/keypad Enter/pointer pick/closed Up-Down; Menu key + Shift+F10 with focus ON a control
// inside a row; Space and keypad Enter on buttons; the destructive button's two-click confirm and its disarm (timer,
// and what a third press does); slider Up/Down, PageUp/PageDown, drag, track click; text field typing, Shift+Left
// selection, Ctrl+A, Backspace, the start of a long value when idle (after Tab-out and after a programmatic set);
// an empty value pill (chevron, Tab stop, Space/Enter, click); the row tooltip (delay, leave, click, own row, edges).
import QtQuick
import QtQuick.Layouts
import QtTest
PreviewKit {
    id: kit
    name: "V2KitC"
    StandInWindow {}
    property int clicks: 0
    property int dclicks: 0
    property int toggles: 0
    property real moved: -1
    property string chosen: ""
    property string edited: ""
    property int rowAct: 0
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and a fourth part that keeps going on and on and on"
    Item {
        id: stage; x: 0; y: 0; width: 1600; height: 1000
        ColumnLayout {
            id: col; x: 40; y: 30; width: 680; spacing: Theme.s2
            SetRow { id: rPill; title: "Time zone"
                SetChoice { id: pill; options: [ "UTC", "Europe/Warsaw", "America/Detroit", "Asia/Tokyo", "Australia/Perth", "Africa/Cairo" ]; value: "Europe/Warsaw"; segmentLimit: 3
                    onChosen: function (v) { kit.chosen = v; } } }
            SetRow { id: rEmpty; title: "Printer"
                SetChoice { id: empty; options: []; value: "" } }
            SetRow { id: rSw; title: "Night light"
                SetSwitch { id: sw; checked: true; onToggled: function (v) { kit.toggles++; sw.checked = v; } } }
            SetRow { id: rSld; title: "Brightness"
                SetSlider { id: sld; width: 240; from: 0; to: 1; value: 0.5; onMoved: function (v) { kit.moved = v; sld.value = v; } onReleased: function (v) { kit.moved = v; sld.value = v; } } }
            SetRow { id: rBtn; title: "Updates"
                SetButton { id: btn; text: "Check"; onClicked: kit.clicks++ } }
            SetRow { id: rDng; title: "Snapshots"
                SetButton { id: dbtn; text: "Delete"; danger: true; confirmText: "Delete 4 snapshots"; onClicked: kit.dclicks++ } }
            SetRow { id: rFld; title: "Computer name"
                SetField { id: fld; width: 220; text: "nyx-cosmic-workstation-with-a-very-long-hostname.local"; onEdited: function (t) { kit.edited = t; } } }
            SetRow { id: rTip; title: "Protection"; sub: kit.longCap; navigates: false }
            SetRow { id: rTip2; title: "Under the tip"; sub: "a caption" }
        }
        // a row at the RIGHT edge and one at the BOTTOM edge of the window, for the tooltip's placement
        SetRow { id: rRight; x: 1600 - 500; y: 600; width: 500; title: "Right edge"; sub: kit.longCap }
        SetRow { id: rBottom; x: 800; y: 1000 + 34 - 60; width: 600; title: "Bottom edge"; sub: kit.longCap }
    }
    TestCase { id: tc; name: "v2kitc"; when: false }
    function say(ok, what) { console.log("V2KC " + (ok ? "PASS " : "FAIL ") + what); }
    function note(what) { console.log("V2KC NOTE " + what); }
    function at(it, fx, fy) { return it.mapToItem(stage, it.width * (fx === undefined ? 0.5 : fx), it.height * (fy === undefined ? 0.5 : fy)); }
    function click(it, button, fx, fy) { var p = at(it, fx, fy); tc.mouseClick(stage, p.x, p.y, button === undefined ? Qt.LeftButton : button); tc.wait(150); }
    function away() { tc.mouseMove(stage, 760, 990); tc.wait(250); }
    function listOpen() { var w = stage.Window.contentItem; if (!w) return false; var k = w.children;
        for (var i = 0; i < k.length; i++) if (k[i].menuWidth !== undefined && k[i].visible) return true; return false; }
    function listItem() { var w = stage.Window.contentItem; var k = w.children;
        for (var i = 0; i < k.length; i++) if (k[i].menuWidth !== undefined && k[i].visible) return k[i]; return null; }
    function focusName() { var f = stage.Window.activeFocusItem; if (!f) return "none"; var p = f, path = String(f).split("(")[0];
        while (p && p.title === undefined) p = p.parent; return path + (p && p.title !== undefined ? " in row '" + p.title + "'" : ""); }
    function tipOf(r) { var w = stage.Window.contentItem; var k = w.children;
        for (var i = 0; i < k.length; i++) if (k[i].auditTransient === true && k[i].ownerRow === r) return k[i]; return null; }
    function rectOf(it) { var w = stage.Window.contentItem; var p = it.mapToItem(w, 0, 0); return { x: p.x, y: p.y, w: it.width, h: it.height }; }
    function inter(a, b) { var x0 = Math.max(a.x, b.x), y0 = Math.max(a.y, b.y), x1 = Math.min(a.x + a.w, b.x + b.w), y1 = Math.min(a.y + a.h, b.y + b.h);
        return (x1 > x0 && y1 > y0) ? Math.round(x1 - x0) + "x" + Math.round(y1 - y0) : ""; }
    function r2s(r) { return Math.round(r.x) + "," + Math.round(r.y) + " " + Math.round(r.w) + "x" + Math.round(r.h); }
    function tipCase(r, fy, what) {
        kit.away(); tc.wait(300);
        var p = kit.at(r, 0.4, fy); tc.mouseMove(stage, p.x, p.y); tc.wait(350);
        var t = kit.tipOf(r), early = t ? t.visible : false;
        tc.wait(600);
        t = kit.tipOf(r);
        var vis = t ? t.visible : false;
        if (!t || !vis) { kit.say(false, what + ": tip not shown after 950 ms (found " + (t !== null) + ")"); return null; }
        var W = stage.Window.contentItem, tr = kit.rectOf(t), rr = kit.rectOf(r), ov = kit.inter(tr, rr);
        var inside = tr.x >= 0 && tr.y >= 0 && tr.x + tr.w <= W.width + 0.5 && tr.y + tr.h <= W.height + 0.5;
        console.log("V2KC TIP " + what + " pointer " + Math.round(p.x) + "," + Math.round(p.y) + " tip " + kit.r2s(tr) + " row " + kit.r2s(rr) + " window " + W.width + "x" + W.height);
        kit.say(!early, what + ": not shown before the delay (at 350 ms visible=" + early + ")");
        kit.say(ov === "", what + ": the tip does not cover the row it describes (overlap " + (ov || "none") + ")");
        kit.say(inside, what + ": the tip stays inside the window");
        return t;
    }
    Timer { interval: 2500; running: true; onTriggered: {
        try {
            // ── VALUE PILL ──
            pill.forceActiveFocus(); tc.wait(60);
            tc.keyClick(Qt.Key_Enter); tc.wait(200);
            kit.say(kit.listOpen(), "pill: keypad Enter opens the list");
            tc.keyClick(Qt.Key_End); tc.wait(120);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(pill.value === "Africa/Cairo", "pill: End in the open list then Return picks the LAST option, got " + pill.value);
            tc.keyClick(Qt.Key_Space); tc.wait(200);
            tc.keyClick(Qt.Key_Home); tc.wait(120);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(pill.value === "UTC", "pill: Home in the open list then Return picks the FIRST option, got " + pill.value);
            if (kit.listOpen()) { tc.keyClick(Qt.Key_Escape); tc.wait(150); }
            pill.select("Europe/Warsaw"); tc.wait(100);
            tc.keyClick(Qt.Key_Space); tc.wait(200);
            tc.keyClick(Qt.Key_A); tc.wait(150);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.note("pill type-ahead (not claimed by KIT.md): 'A' then Return gave " + pill.value + " (Asia/Tokyo, America/Detroit or Africa/Cairo = type-ahead; Europe/Warsaw = none)");
            if (kit.listOpen()) { tc.keyClick(Qt.Key_Escape); tc.wait(150); }
            pill.select("Europe/Warsaw"); tc.wait(100);
            tc.keyClick(Qt.Key_Down); tc.wait(150);
            kit.say(pill.value === "America/Detroit" && !kit.listOpen(), "pill closed: Down steps to the next value without opening, got " + pill.value + " open=" + kit.listOpen());
            tc.keyClick(Qt.Key_Up); tc.wait(150);
            kit.say(pill.value === "Europe/Warsaw", "pill closed: Up steps back, got " + pill.value);
            kit.click(pill); tc.wait(200);
            kit.say(kit.listOpen(), "pill: a click opens the list");
            var L = kit.listItem();
            if (L) { var q = L.mapToItem(stage, L.width / 2, 4 + 30 * 3 + 15); tc.mouseClick(stage, q.x, q.y, Qt.LeftButton); tc.wait(250); }
            kit.say(pill.value === "Asia/Tokyo" && !kit.listOpen(), "pill: a click on the 4th option picks it and closes, got " + pill.value + " open=" + kit.listOpen());
            kit.say(pill.activeFocus, "pill: focus on the pill after a pointer pick (focus on " + kit.focusName() + ")");
            kit.click(pill); tc.wait(200);
            tc.mouseClick(stage, 1200, 300, Qt.LeftButton); tc.wait(250);
            kit.say(!kit.listOpen() && pill.value === "Asia/Tokyo", "pill: a click outside the list closes it without picking, open=" + kit.listOpen() + " value " + pill.value);
            kit.away();
            // ── EMPTY VALUE PILL ──
            var chevVisible = false, kids = [];
            function walk(it) { if (!it) return; if (it.text === "⌄") { chevVisible = chevVisible || it.visible; } for (var i = 0; i < it.children.length; i++) walk(it.children[i]); }
            walk(empty);
            kit.say(!chevVisible, "empty pill: no chevron drawn (chevron visible=" + chevVisible + ")");
            pill.forceActiveFocus(); tc.wait(60); tc.keyClick(Qt.Key_Tab); tc.wait(100);
            var emptyTab = empty.activeFocus;
            kit.say(!emptyTab, "empty pill: not a Tab stop that does nothing (Tab from the pill lands on " + kit.focusName() + ")");
            empty.forceActiveFocus(); tc.keyClick(Qt.Key_Space); tc.wait(150); var o1 = kit.listOpen(); tc.keyClick(Qt.Key_Return); tc.wait(150); var o2 = kit.listOpen();
            kit.note("empty pill: Space opened=" + o1 + ", Return opened=" + o2 + " (nothing to open, nothing happens)");
            kit.click(empty); tc.wait(150);
            kit.note("empty pill: a click opened=" + kit.listOpen() + " (the pill draws a pill outline and border; a click does nothing)");
            if (kit.listOpen()) { tc.keyClick(Qt.Key_Escape); tc.wait(100); }
            kit.away();
            // ── MENU KEY / SHIFT+F10 WITH FOCUS ON A CONTROL INSIDE A ROW ──
            var o;
            o = Menu.opens; sw.forceActiveFocus(); tc.wait(50); tc.keyClick(Qt.Key_Menu); tc.wait(100);
            kit.say(Menu.opens === o + 1, "Menu key with focus on a switch in a row opens the row's menu, opens +" + (Menu.opens - o));
            o = Menu.opens; sw.forceActiveFocus(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(100);
            kit.say(Menu.opens === o + 1, "Shift+F10 with focus on a switch in a row opens the row's menu, opens +" + (Menu.opens - o));
            o = Menu.opens; sld.forceActiveFocus(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(100);
            kit.say(Menu.opens === o + 1, "Shift+F10 with focus on a slider in a row opens the row's menu, opens +" + (Menu.opens - o));
            o = Menu.opens; btn.forceActiveFocus(); tc.keyClick(Qt.Key_Menu); tc.wait(100);
            kit.say(Menu.opens === o + 1, "Menu key with focus on a button in a row opens the row's menu, opens +" + (Menu.opens - o));
            o = Menu.opens; pill.forceActiveFocus(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(100);
            kit.say(Menu.opens === o + 1 && !kit.listOpen(), "Shift+F10 with focus on a value pill in a row opens the row's menu, opens +" + (Menu.opens - o));
            o = Menu.opens; fld.focusField(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(150);
            kit.note("Shift+F10 in a text field: row-menu opens +" + (Menu.opens - o) + " (a field's own Cut/Copy/Paste menu would be the native answer)");
            // ── BUTTONS: Space, keypad Enter ──
            var c0 = kit.clicks; btn.forceActiveFocus(); tc.keyClick(Qt.Key_Space); tc.wait(100);
            kit.say(kit.clicks === c0 + 1, "Space on a button presses it once, " + c0 + " -> " + kit.clicks);
            c0 = kit.clicks; tc.keyClick(Qt.Key_Enter); tc.wait(100);
            kit.say(kit.clicks === c0 + 1, "keypad Enter on a button presses it once, " + c0 + " -> " + kit.clicks);
            c0 = kit.clicks; kit.click(btn); tc.wait(100);
            kit.say(kit.clicks === c0 + 1, "a click on a button presses it once, " + c0 + " -> " + kit.clicks);
            // ── DESTRUCTIVE BUTTON ──
            dbtn.forceActiveFocus(); tc.keyClick(Qt.Key_Return); tc.wait(150);
            kit.say(kit.dclicks === 0 && dbtn._armed && dbtn._label === "Delete 4 snapshots", "danger: first Return arms only (clicks " + kit.dclicks + ", label '" + dbtn._label + "')");
            tc.keyClick(Qt.Key_Return); tc.wait(150);
            kit.say(kit.dclicks === 1 && !dbtn._armed && dbtn._label === "Delete", "danger: second Return acts once and disarms (clicks " + kit.dclicks + ", label '" + dbtn._label + "')");
            kit.click(dbtn); tc.wait(100);
            kit.say(kit.dclicks === 1 && dbtn._armed, "danger: a click arms (clicks " + kit.dclicks + ")");
            tc.wait(4400);
            kit.say(!dbtn._armed && dbtn._label === "Delete", "danger: left alone 4.4 s it disarms (armed " + dbtn._armed + ", label '" + dbtn._label + "')");
            kit.click(dbtn); tc.wait(100);
            kit.say(kit.dclicks === 1 && dbtn._armed, "danger: after disarming, the next click arms again and does not act (clicks " + kit.dclicks + ")");
            kit.click(dbtn); tc.wait(100);
            kit.say(kit.dclicks === 2, "danger: the confirming click acts (clicks " + kit.dclicks + ")");
            kit.away();
            // ── SLIDER ──
            sld.value = 0.5; sld.forceActiveFocus(); tc.wait(50);
            tc.keyClick(Qt.Key_Right); tc.wait(80); var vR = sld.value;
            tc.keyClick(Qt.Key_Left); tc.keyClick(Qt.Key_Left); tc.wait(80); var vL = sld.value;
            kit.say(Math.abs(vR - 0.51) < 1e-6 && Math.abs(vL - 0.49) < 1e-6, "slider: Right +1 step, Left -1 step (" + vR + ", " + vL + ")");
            tc.keyClick(Qt.Key_Home); tc.wait(80); var vH = sld.value; tc.keyClick(Qt.Key_End); tc.wait(80); var vE = sld.value;
            kit.say(vH === 0 && vE === 1, "slider: Home = from, End = to (" + vH + ", " + vE + ")");
            sld.value = 0.5; tc.keyClick(Qt.Key_Up); tc.wait(80); var vU = sld.value; tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.wait(80); var vD = sld.value;
            kit.say(vU > 0.5 && vD < vU, "slider: Up / Down move it as on Windows and macOS (Up " + vU + ", then Down x2 " + vD + ")");
            sld.value = 0.5; tc.keyClick(Qt.Key_PageUp); tc.wait(80); var vPU = sld.value; tc.keyClick(Qt.Key_PageDown); tc.wait(80); var vPD = sld.value;
            kit.say(vPU > 0.5 && vPD < vPU, "slider: PageUp / PageDown move it a big step (" + vPU + ", " + vPD + ")");
            var a0 = kit.at(sld, 0.5, 0.5), a1 = kit.at(sld, 0.9, 0.5);
            sld.value = 0.5; tc.wait(100);
            tc.mousePress(stage, a0.x, a0.y, Qt.LeftButton); tc.wait(50);
            for (var s = 1; s <= 10; s++) { tc.mouseMove(stage, a0.x + (a1.x - a0.x) * s / 10, a0.y); tc.wait(20); }
            tc.mouseRelease(stage, a1.x, a1.y, Qt.LeftButton); tc.wait(150);
            kit.say(sld.value > 0.75, "slider: a drag from the middle to 90% moves the value up, got " + sld.value);
            var tq = kit.at(sld, 0.2, 0.5); tc.mouseClick(stage, tq.x, tq.y, Qt.LeftButton); tc.wait(150);
            kit.say(sld.value < 0.35, "slider: a click on the track at 20% jumps there, got " + sld.value);
            kit.away();
            // ── TEXT FIELD ──
            var inp = fld.inputItem;
            kit.say(inp.positionToRectangle(0).x >= -0.5 && inp.positionToRectangle(0).x <= 1, "field idle: the START of a long value is shown (first char at x " + inp.positionToRectangle(0).x.toFixed(1) + ")");
            fld.focusField(); tc.wait(80); tc.keyClick(Qt.Key_End); tc.wait(60);
            tc.keyClick(Qt.Key_X); tc.keyClick(Qt.Key_Y); tc.wait(80);
            kit.say(inp.text.slice(-2) === "xy" && kit.edited === inp.text, "field: typing appends at the caret and emits edited ('" + inp.text.slice(-6) + "')");
            tc.keyClick(Qt.Key_Backspace); tc.wait(60);
            kit.say(inp.text.slice(-1) === "x", "field: Backspace deletes ('" + inp.text.slice(-6) + "')");
            tc.keyClick(Qt.Key_Left, Qt.ShiftModifier); tc.keyClick(Qt.Key_Left, Qt.ShiftModifier); tc.wait(60);
            kit.say(inp.selectedText === "lx", "field: Shift+Left x2 selects the last two characters ('" + inp.selectedText + "')");
            tc.keyClick(Qt.Key_A, Qt.ControlModifier); tc.wait(60);
            kit.say(inp.selectedText === inp.text, "field: Ctrl+A selects all (" + inp.selectedText.length + " of " + inp.text.length + ")");
            tc.keyClick(Qt.Key_Tab); tc.wait(120);
            kit.say(!inp.activeFocus && inp.positionToRectangle(0).x >= -0.5, "field after Tab-out: the START is shown again (first char at x " + inp.positionToRectangle(0).x.toFixed(1) + ", focus on " + kit.focusName() + ")");
            fld.text = "another-very-long-value-set-from-code-while-idle-0123456789-abcdefghijklmnop"; tc.wait(120);
            kit.say(inp.positionToRectangle(0).x >= -0.5, "field: a long value set while idle shows its START (first char at x " + inp.positionToRectangle(0).x.toFixed(1) + ")");
            // ── TOOLTIP ──
            var t = kit.tipCase(rTip, 0.15, "tip, pointer near the TOP of the row");
            kit.tipCase(rTip, 0.5, "tip, pointer at the MIDDLE of the row");
            kit.tipCase(rTip, 0.85, "tip, pointer near the BOTTOM of the row");
            var p = kit.at(rTip, 0.4, 0.5); tc.mouseMove(stage, p.x, p.y); tc.wait(900);
            t = kit.tipOf(rTip);
            if (t && t.visible) {
                tc.mouseClick(stage, p.x, p.y, Qt.LeftButton); tc.wait(200);
                kit.say(!t.visible, "tip: a click on the row hides it (visible after click: " + t.visible + ")");
                tc.wait(900);
                kit.note("tip: 900 ms after the click, pointer still on the row, visible=" + t.visible);
            } else kit.say(false, "tip: not shown before the click test");
            kit.away(); tc.wait(200);
            kit.say(!t || !t.visible, "tip: the pointer leaving the row hides it (visible " + (t ? t.visible : "n/a") + ")");
            var tr2 = kit.tipCase(rRight, 0.5, "tip at the RIGHT edge (pointer 40% across a row ending at the window edge)");
            kit.away();
            var pr = rRight.mapToItem(stage, rRight.width - 6, rRight.height / 2); tc.mouseMove(stage, pr.x, pr.y); tc.wait(1000);
            var tr = kit.tipOf(rRight); if (tr && tr.visible) { var R = kit.rectOf(tr); kit.say(R.x + R.w <= stage.Window.contentItem.width, "tip with the pointer 6 px from the window's right edge stays inside (" + kit.r2s(R) + ")"); }
            kit.tipCase(rBottom, 0.5, "tip at the BOTTOM edge");
            kit.away();
        } catch (e) { console.log("V2KC FAIL exception " + e + " @" + e.lineNumber); }
        console.log("V2KC END");
    } }
}
