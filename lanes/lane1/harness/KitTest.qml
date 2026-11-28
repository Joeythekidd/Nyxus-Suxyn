// KitTest - HARNESS ONLY (lane 1). Proves every shared control WORKS, with the pointer AND the keyboard:
// toggle, choose, drag, type, activate, right-click menu, focus ring, hover. "No disabled rows, no dead
// ends." Each check prints PV-TEST PASS|FAIL; a focus ring and a hover are proven by PIXELS (the
// control grabbed before and after must differ), not by a property. Run in both looks.
import QtQuick
import QtQuick.Layouts
import QtTest

PreviewKit {
    id: kit
    name: "KitTest - pointer and keyboard on every shared control"
    StandInWindow {}
    property int toggles: 0
    property var lastToggle: null
    property string chosen: ""
    property real moved: -1
    property string edited: ""
    property int accepted: 0
    property int clicks: 0
    property int dangerClicks: 0
    property int busyClicks: 0
    property int activated: 0
    property int tapped: 0
    Item {
        id: stage; x: 40; y: 40; width: 1500; height: 900
        Column {
            id: colA; x: 0; y: 0; width: 680; spacing: Theme.s2
            SetField { id: f0; width: 300; placeholder: "start here" }
            SetSwitch { id: sw; checked: false; onToggled: function (v) { kit.toggles++; kit.lastToggle = v; sw.checked = v; } }
            SetChoice { id: seg; options: [ { value: "a", label: "Alpha" }, { value: "b", label: "Beta" }, { value: "c", label: "Gamma" } ]; value: "a"
                onChosen: function (v) { kit.chosen = v; } }
            SetChoice { id: pill; options: [ "UTC", "Europe/Warsaw", "America/Detroit", "Asia/Tokyo", "Australia/Perth" ]; value: "UTC"; segmentLimit: 3
                onChosen: function (v) { kit.chosen = v; } }
            SetChoice { id: pillEmpty; options: []; segmentLimit: 0; emptyText: "No printers found" }
            SetSlider { id: sld; width: 300; from: 0; to: 1; value: 0.5; onMoved: function (v) { kit.moved = v; sld.value = v; } onReleased: function (v) { kit.moved = v; sld.value = v; } }
            SetField { id: fld; width: 300; text: ""; onEdited: function (t) { kit.edited = t; } onAccepted: kit.accepted++ }
            SetButton { id: btn; text: "Apply"; onClicked: kit.clicks++ }
            SetButton { id: dbtn; text: "Delete snapshot"; danger: true; confirmText: "Delete 4 snapshots"; onClicked: kit.dangerClicks++ }
            SetButton { id: bbtn; text: "Run"; busy: true; onClicked: kit.busyClicks++ }
        }
        ColumnLayout {
            id: colB; x: 760; y: 0; width: 680; spacing: Theme.s2
            SetRow { id: row; title: "Storage"; sub: "496 of 953 GiB used"; valueText: "52%"; navigates: true; onActivated: kit.activated++ }
            SetRow { id: swRow; title: "Night light"; sub: "Warmer colours after sunset"
                SetSwitch { id: sw2; checked: true } }
            SetRow { id: fldRow; title: "Name"
                SetField { id: fld2; width: 220; text: "nyx-cosmic" } }
            SetIndexRow { id: idx; Layout.preferredWidth: 240; disc: "go-home"; glyph: "home"; label: "Home"; onTapped: kit.tapped++ }
        }
    }
    TestCase { id: tc; name: "kittest"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function at(it, fx, fy) { return it.mapToItem(stage, it.width * (fx === undefined ? 0.5 : fx), it.height * (fy === undefined ? 0.5 : fy)); }
    function click(it, button, fx, fy) { var p = at(it, fx, fy); tc.mouseClick(stage, p.x, p.y, button === undefined ? Qt.LeftButton : button); tc.wait(120); }
    function away() { tc.mouseMove(stage, 1490, 890); tc.wait(200); }
    function labels() { var n = []; for (var i = 0; i < Menu.last.length; i++) n.push(Menu.last[i].separator ? "|" : Menu.last[i].label); return n.join(" "); }
    // pixels: does the control look different in state B than in state A? The whole stage is grabbed and
    // the control's box plus 8 px all round compared (focus rings and halos are drawn outside the box).
    function region(it) { var p = it.mapToItem(stage, 0, 0); return { x: p.x - 8, y: p.y - 8, w: it.width + 16, h: it.height + 16 }; }
    function changed(a, b, r) {
        var k = a.width / stage.width, n = 0;
        for (var y = Math.max(0, Math.floor(r.y * k)); y < Math.min(a.height, Math.ceil((r.y + r.h) * k)); y++)
            for (var x = Math.max(0, Math.floor(r.x * k)); x < Math.min(a.width, Math.ceil((r.x + r.w) * k)); x++) {
                var A = a.pixel(x, y), B = b.pixel(x, y);
                if (Math.abs(A.r - B.r) + Math.abs(A.g - B.g) + Math.abs(A.b - B.b) > 0.06) n++;
            }
        return n;
    }
    function differs(it, setA, setB, what) {
        setA(); tc.wait(400); var a = tc.grabImage(stage);
        setB(); tc.wait(400); var b = tc.grabImage(stage);
        var n = kit.changed(a, b, kit.region(it));
        kit.say(n > 4, what + " (" + n + " device px change)");
    }
    function focusName() { var f = stage.Window.activeFocusItem; return f ? String(f).split("(")[0] : "none"; }
    function tabFrom(prev, target, what) {
        prev.forceActiveFocus(); tc.wait(50); tc.keyClick(Qt.Key_Tab); tc.wait(80);
        kit.say(target.activeFocus, what + " (focus now on " + kit.focusName() + ")");
    }
    Timer {
        interval: 2500; running: true
        onTriggered: {
            try {
                // ── SWITCH ──
                kit.click(sw);
                kit.say(kit.toggles === 1 && kit.lastToggle === true && sw.checked, "switch: a click turns it on");
                kit.tabFrom(f0.inputItem, sw, "switch: Tab reaches it from the field before it");
                tc.keyClick(Qt.Key_Space); tc.wait(80);
                kit.say(kit.toggles === 2 && sw.checked === false, "switch: Space toggles it");
                tc.keyClick(Qt.Key_Return); tc.wait(80);
                kit.say(kit.toggles === 3 && sw.checked === true, "switch: Enter toggles it");
                tc.keyClick(Qt.Key_Enter); tc.wait(80); tc.keyClick(Qt.Key_Enter); tc.wait(80);
                kit.say(kit.toggles === 5 && sw.checked === true, "switch: keypad Enter toggles it (twice: off, on)");
                kit.differs(sw, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { sw.forceActiveFocus(); }, "switch: a focus ring is drawn");
                kit.differs(sw, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(sw); tc.mouseMove(stage, p.x, p.y); }, "switch: the pointer over it changes its look");
                kit.away();
                // ── SEGMENTED PILL ──
                kit.click(seg, Qt.LeftButton, 0.5, 0.5);
                kit.say(kit.chosen === "b" && seg.value === "b", "segmented: a click on the middle segment chooses it, got " + kit.chosen);
                kit.tabFrom(sw, seg, "segmented: Tab reaches it");
                tc.keyClick(Qt.Key_Right); tc.wait(80);
                kit.say(seg.value === "c", "segmented: Right steps to the next, got " + seg.value);
                tc.keyClick(Qt.Key_Left); tc.keyClick(Qt.Key_Left); tc.wait(80);
                kit.say(seg.value === "a", "segmented: Left steps back, got " + seg.value);
                kit.differs(seg, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { seg.forceActiveFocus(); }, "segmented: a focus ring is drawn");
                kit.differs(seg, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(seg, 0.85, 0.5); tc.mouseMove(stage, p.x, p.y); }, "segmented: the pointer over a segment lights it");
                kit.away();
                // ── VALUE PILL (drop-down) ──
                kit.click(pill);
                kit.tabFrom(seg, pill, "value pill: Tab reaches it");
                tc.keyClick(Qt.Key_Escape); tc.wait(80);
                tc.keyClick(Qt.Key_Space); tc.wait(150);
                tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.wait(60);
                tc.keyClick(Qt.Key_Return); tc.wait(150);
                kit.say(pill.value === "America/Detroit", "value pill: Space opens the list, Down Down, Enter picks the third option, got " + pill.value);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_End); tc.keyClick(Qt.Key_Return); tc.wait(150);
                kit.say(pill.value === "Australia/Perth", "value pill: End in the open list picks the last, got " + pill.value);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_Home); tc.keyClick(Qt.Key_Return); tc.wait(150);
                kit.say(pill.value === "UTC", "value pill: Home in the open list picks the first, got " + pill.value);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_PageDown); tc.keyClick(Qt.Key_Return); tc.wait(150);
                kit.say(pill.value === "Australia/Perth", "value pill: PageDown moves five (to the last here), got " + pill.value);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_PageUp); tc.keyClick(Qt.Key_Return); tc.wait(150);
                kit.say(pill.value === "UTC", "value pill: PageUp moves five back, got " + pill.value);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Return); tc.wait(150);
                tc.keyClick(Qt.Key_Space); tc.wait(150); tc.keyClick(Qt.Key_Up); tc.keyClick(Qt.Key_Escape); tc.wait(150);
                kit.say(pill.value === "America/Detroit", "value pill: Esc closes the list without choosing, got " + pill.value);
                tc.keyClick(Qt.Key_Down); tc.wait(80);
                kit.say(pill.value === "Asia/Tokyo", "value pill: Down with the list closed steps the value, got " + pill.value);
                kit.click(pill); tc.wait(200);
                var lp = pill.mapToItem(stage, pill.width - 120, pill.height + 4 + 4 + 15);   // first option row of the list under the pill
                tc.mouseClick(stage, lp.x, lp.y); tc.wait(200);
                kit.say(pill.value === "UTC", "value pill: a click opens the list and a click on an option picks it, got " + pill.value);
                kit.differs(pill, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { pill.forceActiveFocus(); }, "value pill: a focus ring or lit label is drawn");
                kit.away();
                // ── SLIDER ──
                var s0 = sld.value;
                var a = kit.at(sld, 0.5, 0.5), b = kit.at(sld, 0.9, 0.5);
                tc.mousePress(stage, a.x, a.y); tc.mouseMove(stage, (a.x + b.x) / 2, a.y); tc.mouseMove(stage, b.x, b.y); tc.mouseRelease(stage, b.x, b.y); tc.wait(150);
                kit.say(kit.moved > 0.75, "slider: a drag to the right raises it, " + s0 + " -> " + kit.moved);
                kit.click(sld, Qt.LeftButton, 0.2, 0.5);
                kit.say(kit.moved < 0.4, "slider: a click on the track sets it there, got " + kit.moved);
                var cc = kit.at(sld); tc.mouseWheel(stage, cc.x, cc.y, 0, 120); tc.wait(120);
                kit.say(kit.moved > 0.2 && sld.value > 0.2, "slider: the wheel moves it, got " + kit.moved);
                kit.tabFrom(pill, sld, "slider: Tab reaches it, passing over the EMPTY value pill (no dead Tab stop)");
                kit.say(!pillEmpty.activeFocusOnTab, "an empty value pill is not a Tab stop");
                var k0 = kit.moved; tc.keyClick(Qt.Key_Right); tc.wait(80);
                kit.say(kit.moved > k0, "slider: Right raises it, " + k0 + " -> " + kit.moved);
                tc.keyClick(Qt.Key_End); tc.wait(80);
                kit.say(Math.abs(kit.moved - 1) < 1e-6, "slider: End goes to the top, got " + kit.moved);
                tc.keyClick(Qt.Key_Home); tc.wait(80);
                kit.say(Math.abs(kit.moved) < 1e-6, "slider: Home goes to the bottom, got " + kit.moved);
                tc.keyClick(Qt.Key_Up); tc.wait(80);
                kit.say(kit.moved > 0 && kit.moved < 0.05, "slider: Up steps it up, got " + kit.moved);
                tc.keyClick(Qt.Key_PageUp); tc.wait(80);
                kit.say(kit.moved > 0.1, "slider: PageUp moves a tenth, got " + kit.moved);
                var pg = kit.moved; tc.keyClick(Qt.Key_PageDown); tc.wait(80);
                kit.say(kit.moved < pg - 0.05, "slider: PageDown moves back, got " + kit.moved);
                var dn = kit.moved; tc.keyClick(Qt.Key_Down); tc.wait(80);
                kit.say(kit.moved < dn, "slider: Down steps it down, got " + kit.moved);
                kit.differs(sld, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { sld.forceActiveFocus(); }, "slider: a focus ring is drawn");
                kit.differs(sld, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(sld); tc.mouseMove(stage, p.x, p.y); }, "slider: the pointer over it changes its look");
                kit.away();
                // ── TEXT FIELD ──
                kit.click(fld);
                kit.say(fld.editing, "field: a click puts the caret in it");
                tc.keyClick(Qt.Key_H); tc.keyClick(Qt.Key_I); tc.wait(80);
                kit.say(fld.text === "hi" && kit.edited === "hi", "field: typing enters text and fires edited, got '" + fld.text + "' / '" + kit.edited + "'");
                tc.keyClick(Qt.Key_Return); tc.wait(80);
                kit.say(kit.accepted === 1, "field: Enter fires accepted, got " + kit.accepted);
                var o = Menu.opens; kit.click(fld, Qt.RightButton);
                kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Paste") >= 0, "field: right-click opens its Cut / Copy / Paste menu, got '" + kit.labels() + "'");
                kit.tabFrom(sld, fld.inputItem, "field: Tab reaches it");
                tc.keyClick(Qt.Key_X); tc.wait(80);
                kit.say(fld.text === "hix", "field: typing after Tab goes at the END of the value (not in front), got '" + fld.text + "'");
                o = Menu.opens; tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(80);
                kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Paste") >= 0, "field: Shift+F10 opens the field's own menu, got '" + kit.labels() + "'");
                o = Menu.opens; tc.keyClick(Qt.Key_Menu); tc.wait(80);
                kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Paste") >= 0, "field: the Menu key opens the field's own menu, got '" + kit.labels() + "'");
                kit.differs(fld, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { fld.focusField(); }, "field: a focus ring is drawn");
                kit.differs(fld, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(fld); tc.mouseMove(stage, p.x, p.y); }, "field: the pointer over it changes its look");
                kit.away();
                // ── BUTTONS ──
                kit.click(btn);
                kit.say(kit.clicks === 1, "button: a click activates it");
                kit.tabFrom(fld.inputItem, btn, "button: Tab reaches it");
                tc.keyClick(Qt.Key_Space); tc.wait(80);
                kit.say(kit.clicks === 2, "button: Space activates it, got " + kit.clicks);
                tc.keyClick(Qt.Key_Return); tc.wait(80);
                kit.say(kit.clicks === 3, "button: Enter activates it, got " + kit.clicks);
                tc.keyClick(Qt.Key_Enter); tc.wait(80);
                kit.say(kit.clicks === 4, "button: keypad Enter activates it, got " + kit.clicks);
                kit.differs(btn, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { btn.forceActiveFocus(); }, "button: a focus ring is drawn");
                kit.differs(btn, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(btn); tc.mouseMove(stage, p.x, p.y); }, "button: the pointer over it changes its look");
                kit.away();
                kit.click(dbtn);
                kit.say(kit.dangerClicks === 0 && dbtn._armed, "destructive: the first click only arms it (label: '" + dbtn._label + "')");
                kit.click(dbtn);
                kit.say(kit.dangerClicks === 1 && !dbtn._armed, "destructive: the second click acts");
                dbtn.forceActiveFocus(); tc.keyClick(Qt.Key_Space); tc.wait(60); tc.keyClick(Qt.Key_Space); tc.wait(60);
                kit.say(kit.dangerClicks === 2, "destructive: Space twice arms then acts, got " + kit.dangerClicks);
                kit.click(bbtn);
                kit.say(kit.busyClicks === 0, "busy: a click does nothing while it runs (it says '" + bbtn._label + "')");
                // ── ROWS ──
                kit.away();
                kit.click(row, Qt.LeftButton, 0.3, 0.5);
                kit.say(kit.activated === 1, "row: a click opens it");
                row.forceActiveFocus(); tc.keyClick(Qt.Key_Return); tc.wait(60);
                kit.say(kit.activated === 2, "row: Enter opens it");
                o = Menu.opens; kit.click(row, Qt.RightButton, 0.3, 0.5);
                kit.say(Menu.opens === o + 1 && kit.labels() === "Open | Copy", "row: right-click -> Open | Copy, got '" + kit.labels() + "'");
                o = Menu.opens; row.forceActiveFocus(); tc.keyClick(Qt.Key_Menu); tc.wait(60);
                kit.say(Menu.opens === o + 1, "row: the Menu key opens the same menu");
                o = Menu.opens; row.forceActiveFocus(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(60);
                kit.say(Menu.opens === o + 1, "row: Shift+F10 opens the same menu, +" + (Menu.opens - o));
                var ra = kit.activated; row.forceActiveFocus(); tc.keyClick(Qt.Key_Enter); tc.wait(60);
                kit.say(kit.activated === ra + 1, "row: keypad Enter opens it");
                kit.differs(row, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { row.forceActiveFocus(); }, "row: a focus ring is drawn");
                kit.differs(row, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(row, 0.4, 0.5); tc.mouseMove(stage, p.x, p.y); }, "row: the pointer over it lights it");
                kit.away();
                o = Menu.opens; kit.click(sw2, Qt.RightButton);
                kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Copy") >= 0, "row: right-click on its SWITCH opens the row's menu (not a dead end), got '" + kit.labels() + "'");
                o = Menu.opens; fld2.focusField(); kit.click(fld2, Qt.RightButton);
                kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Paste") >= 0, "row: right-click on its TEXT FIELD opens the field's menu only, got '" + kit.labels() + "' +" + (Menu.opens - o));
                // ── INDEX ROW ──
                kit.click(idx);
                kit.say(kit.tapped === 1, "index row: a click opens its section");
                kit.differs(idx, function () { kit.away(); f0.inputItem.forceActiveFocus(); }, function () { var p = kit.at(idx); tc.mouseMove(stage, p.x, p.y); }, "index row: the pointer over it lights it");
                kit.differs(idx, function () { idx.focusRing = false; }, function () { idx.focusRing = true; }, "index row: its focus ring (driven by the index list) is drawn");
            } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
            console.log("PV-TEST END");
        }
    }
}
