// copied from the round-1 verifier (verify1-work/scenes); ONE change: its method Quickshell_env_out (an upper-case method name stopped the scene loading) renamed, and its picture path pointed at this harness
// V1KitB - VERIFIER L1 HARNESS ONLY (part B, 204bd50). QtTest cases KitTest does not make:
// pill list by keyboard inside a row (Return opens, Up/Down, Enter/keypad Enter picks, Esc closes, focus stays),
// Tab / Shift+Tab order through rows with a field, right-click on switch / button / slider / pill / segmented
// inside rows (row menu once, control unchanged), hover on an ON and an OFF switch (pixels), keypad Enter.
import QtQuick
import QtQuick.Layouts
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "V1KitB"
    StandInWindow {}
    property int toggles: 0
    property int clicks: 0
    property int rowAct: 0
    property real moved: -1
    property string chosen: ""
    Item {
        id: stage; x: 40; y: 40; width: 1500; height: 900
        ColumnLayout {
            id: col; x: 0; y: 0; width: 680; spacing: Theme.s2
            SetRow { id: rNav; title: "Storage"; sub: "nav row"; navigates: true; onActivated: kit.rowAct++ }
            SetRow { id: rFld; title: "Name"; SetField { id: fld; width: 220; text: "nyx" } }
            SetRow { id: rSw; title: "Night light"; SetSwitch { id: sw; checked: true; onToggled: function (v) { kit.toggles++; sw.checked = v; } } }
            SetRow { id: rSwOff; title: "Bluetooth"; SetSwitch { id: swOff; checked: false; onToggled: function (v) { kit.toggles++; swOff.checked = v; } } }
            SetRow { id: rBtn; title: "Updates"; SetButton { id: btn; text: "Check"; onClicked: kit.clicks++ } }
            SetRow { id: rSld; title: "Brightness"; SetSlider { id: sld; width: 200; from: 0; to: 1; value: 0.5; onMoved: function (v) { kit.moved = v; sld.value = v; } onReleased: function (v) { kit.moved = v; sld.value = v; } } }
            SetRow { id: rPill; title: "Time zone"
                SetChoice { id: pill; options: [ "UTC", "Europe/Warsaw", "America/Detroit", "Asia/Tokyo", "Australia/Perth" ]; value: "UTC"; segmentLimit: 3
                    onChosen: function (v) { kit.chosen = v; } } }
            SetRow { id: rSeg; title: "Refresh"
                SetChoice { id: seg; options: [ { value: "60", label: "60 Hz" }, { value: "144", label: "144 Hz" } ]; value: "144"; onChosen: function (v) { kit.chosen = v; } } }
        }
    }
    TestCase { id: tc; name: "v1kitb"; when: false }
    function say(ok, what) { console.log("V1KB " + (ok ? "PASS " : "FAIL ") + what); }
    function at(it, fx, fy) { return it.mapToItem(stage, it.width * (fx === undefined ? 0.5 : fx), it.height * (fy === undefined ? 0.5 : fy)); }
    function click(it, button, fx, fy) { var p = at(it, fx, fy); tc.mouseClick(stage, p.x, p.y, button === undefined ? Qt.LeftButton : button); tc.wait(150); }
    function away() { tc.mouseMove(stage, 1490, 890); tc.wait(250); }
    function labels() { var n = []; for (var i = 0; i < Menu.last.length; i++) n.push(Menu.last[i].separator ? "|" : Menu.last[i].label); return n.join(" "); }
    function focusName() { var f = stage.Window.activeFocusItem; if (!f) return "none"; var p = f, path = String(f).split("(")[0];
        while (p && p.title === undefined) p = p.parent; return path + (p && p.title !== undefined ? " in row '" + p.title + "'" : ""); }
    function listOpen() { var w = stage.Window.contentItem; if (!w) return false; var k = w.children;
        for (var i = 0; i < k.length; i++) if (k[i].menuWidth !== undefined && k[i].visible) return true; return false; }
    function region(it) { var p = it.mapToItem(stage, 0, 0); return { x: p.x - 8, y: p.y - 8, w: it.width + 16, h: it.height + 16 }; }
    function changed(a, b, r) { var k = a.width / stage.width, n = 0;
        for (var y = Math.max(0, Math.floor(r.y * k)); y < Math.min(a.height, Math.ceil((r.y + r.h) * k)); y++)
            for (var x = Math.max(0, Math.floor(r.x * k)); x < Math.min(a.width, Math.ceil((r.x + r.w) * k)); x++) {
                var A = a.pixel(x, y), B = b.pixel(x, y);
                if (Math.abs(A.r - B.r) + Math.abs(A.g - B.g) + Math.abs(A.b - B.b) > 0.06) n++; }
        return n; }
    function hoverDiff(it, what) {
        kit.away(); fld.inputItem.forceActiveFocus(); tc.wait(300); var a = tc.grabImage(stage);
        var p = kit.at(it); tc.mouseMove(stage, p.x, p.y); tc.wait(400); var b = tc.grabImage(stage);
        var n = kit.changed(a, b, kit.region(it)); kit.say(n > 4, what + " (" + n + " device px change)"); kit.away();
    }
    Timer { interval: 2500; running: true; onTriggered: {
        try {
            // ── PILL IN A ROW, KEYBOARD ONLY ──
            pill.forceActiveFocus(); tc.wait(60);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(kit.listOpen(), "pill in a row: Return opens the list");
            tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.wait(80);
            tc.keyClick(Qt.Key_Enter); tc.wait(200);   // keypad Enter
            kit.say(pill.value === "Asia/Tokyo" && !kit.listOpen(), "pill: Down x3 then keypad Enter picks the 4th and closes, got " + pill.value + " open=" + kit.listOpen());
            kit.say(pill.activeFocus, "pill: focus stays on the pill after picking (focus on " + kit.focusName() + ")");
            tc.keyClick(Qt.Key_Space); tc.wait(200);
            for (var d = 0; d < 8; d++) tc.keyClick(Qt.Key_Down); tc.wait(80);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(pill.value === "Australia/Perth", "pill: Down past the end stops on the last, got " + pill.value);
            tc.keyClick(Qt.Key_Space); tc.wait(200);
            for (d = 0; d < 8; d++) tc.keyClick(Qt.Key_Up); tc.wait(80);
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(pill.value === "UTC", "pill: Up past the top stops on the first, got " + pill.value);
            tc.keyClick(Qt.Key_Space); tc.wait(200); tc.keyClick(Qt.Key_Down); tc.wait(60);
            tc.keyClick(Qt.Key_Escape); tc.wait(200);
            kit.say(pill.value === "UTC" && !kit.listOpen(), "pill: Esc closes without picking, got " + pill.value + " open=" + kit.listOpen());
            kit.say(pill.activeFocus, "pill: focus stays on the pill after Esc (focus on " + kit.focusName() + ")");
            tc.keyClick(Qt.Key_Space); tc.wait(200);
            tc.keyClick(Qt.Key_Tab); tc.wait(200);
            kit.say(!kit.listOpen(), "pill: Tab away closes the open list (focus on " + kit.focusName() + ")");
            // pointer hover in the open list vs the keyboard highlight: picture left for the eye
            pill.forceActiveFocus(); tc.keyClick(Qt.Key_Space); tc.wait(200); tc.keyClick(Qt.Key_Down); tc.wait(60);
            var lp = pill.mapToItem(stage, pill.width - 120, pill.height + 8 + 3 * 30 + 15); tc.mouseMove(stage, lp.x, lp.y); tc.wait(300);
            var g1 = tc.grabImage(stage); g1.save(quickshellEnvOut());
            tc.keyClick(Qt.Key_Return); tc.wait(200);
            kit.say(true, "pill: pointer on option 4 while keyboard highlight on option 2, Enter picked '" + pill.value + "' (picture saved)");
            kit.away();
            // ── TAB ORDER ──
            rNav.forceActiveFocus(); tc.wait(60);
            var seq = [kit.focusName()];
            for (var t = 0; t < 9; t++) { tc.keyClick(Qt.Key_Tab); tc.wait(60); seq.push(kit.focusName()); }
            console.log("V1KB TAB order: " + seq.join(" -> "));
            kit.say(seq[1].indexOf("Name") >= 0, "Tab from the Storage row lands in the Name row's field, got " + seq[1]);
            var back = [kit.focusName()];
            for (t = 0; t < 9; t++) { tc.keyClick(Qt.Key_Backtab); tc.wait(60); back.push(kit.focusName()); }
            console.log("V1KB SHIFT+TAB order: " + back.join(" -> "));
            // ── RIGHT-CLICK ON CONTROLS IN ROWS ──
            var o, s0, v0;
            o = Menu.opens; s0 = sw.checked; kit.click(sw, Qt.RightButton);
            kit.say(Menu.opens === o + 1 && sw.checked === s0 && kit.toggles === 0, "right-click on an ON switch: row menu once (" + (Menu.opens - o) + "), switch unchanged (" + sw.checked + "), toggles " + kit.toggles + ", menu '" + kit.labels() + "'");
            o = Menu.opens; kit.click(btn, Qt.RightButton);
            kit.say(Menu.opens === o + 1 && kit.clicks === 0, "right-click on a button: row menu once (" + (Menu.opens - o) + "), button not pressed (clicks " + kit.clicks + ")");
            o = Menu.opens; v0 = sld.value; kit.click(sld, Qt.RightButton, 0.85, 0.5);
            kit.say(Menu.opens === o + 1 && Math.abs(sld.value - v0) < 1e-9, "right-click on a slider track: row menu once (" + (Menu.opens - o) + "), value unchanged " + v0 + " -> " + sld.value);
            o = Menu.opens; v0 = pill.value; kit.click(pill, Qt.RightButton);
            kit.say(Menu.opens === o + 1 && pill.value === v0 && !kit.listOpen(), "right-click on a value pill: row menu once (" + (Menu.opens - o) + "), list not opened (" + kit.listOpen() + ")");
            o = Menu.opens; v0 = seg.value; kit.click(seg, Qt.RightButton, 0.2, 0.5);
            kit.say(Menu.opens === o + 1 && seg.value === v0, "right-click on a segmented choice: row menu once (" + (Menu.opens - o) + "), value unchanged " + v0 + " -> " + seg.value);
            o = Menu.opens; kit.click(fld, Qt.RightButton);
            kit.say(Menu.opens === o + 1 && kit.labels().indexOf("Paste") >= 0, "right-click on a field in a row: the field's menu only (" + (Menu.opens - o) + "), '" + kit.labels() + "'");
            // ── HOVER ──
            kit.hoverDiff(sw, "hover on an ON switch changes its look");
            kit.hoverDiff(swOff, "hover on an OFF switch changes its look");
            // ── KEYPAD ENTER ──
            var c0 = kit.clicks; btn.forceActiveFocus(); tc.keyClick(Qt.Key_Enter); tc.wait(80);
            kit.say(kit.clicks === c0 + 1, "keypad Enter on a button in a row presses it once, clicks " + c0 + " -> " + kit.clicks);
            var tg = kit.toggles; sw.forceActiveFocus(); tc.keyClick(Qt.Key_Enter); tc.wait(80);
            kit.say(kit.toggles === tg + 1, "keypad Enter on a switch toggles it, toggles " + tg + " -> " + kit.toggles);
            var ra = kit.rowAct; rNav.forceActiveFocus(); tc.keyClick(Qt.Key_Enter); tc.wait(80);
            kit.say(kit.rowAct === ra + 1, "keypad Enter on a navigating row opens it, " + ra + " -> " + kit.rowAct);
            o = Menu.opens; rNav.forceActiveFocus(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(80);
            kit.say(Menu.opens === o + 1, "Shift+F10 on a row opens its menu (SetRow.qml comment says it does), opens +" + (Menu.opens - o));
            o = Menu.opens; rNav.forceActiveFocus(); tc.keyClick(Qt.Key_Menu); tc.wait(80);
            kit.say(Menu.opens === o + 1, "Menu key on a row opens its menu, opens +" + (Menu.opens - o));
        } catch (e) { console.log("V1KB FAIL exception " + e + " @" + e.lineNumber); }
        console.log("V1KB END");
    } }
    function quickshellEnvOut() { return String(Quickshell.env("PV_OUT")).replace(/[^/]*$/, "") + "V1KitB-pill-hover-" + (Theme.lookMagma ? "magma" : "ice") + ".png"; }
}
