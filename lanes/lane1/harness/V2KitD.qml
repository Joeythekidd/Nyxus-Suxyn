// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2KitD - VERIFIER L1 ROUND 2 HARNESS ONLY. Which menu opens from the keyboard (Shift+F10, Menu key) with the caret
// in a text field inside a row, compared with the right-click on the same field; and on a field NOT in a row.
import QtQuick
import QtQuick.Layouts
import QtTest
PreviewKit {
    id: kit
    name: "V2KitD"
    StandInWindow {}
    Item {
        id: stage; x: 0; y: 0; width: 1600; height: 1000
        ColumnLayout { x: 40; y: 40; width: 680; spacing: Theme.s2
            SetRow { id: rFld; title: "Computer name"; SetField { id: fld; width: 220; text: "nyx-cosmic" } } }
        SetField { id: loose; x: 900; y: 60; width: 260; text: "a loose field" }
    }
    TestCase { id: tc; name: "v2kitd"; when: false }
    function labels() { var n = []; for (var i = 0; i < Menu.last.length; i++) n.push(Menu.last[i].separator ? "|" : Menu.last[i].label); return n.join(" "); }
    function say(ok, what) { console.log("V2KD " + (ok ? "PASS " : "FAIL ") + what); }
    Timer { interval: 2500; running: true; onTriggered: {
        try {
            var p = fld.mapToItem(stage, fld.width / 2, fld.height / 2), o;
            o = Menu.opens; tc.mouseClick(stage, p.x, p.y, Qt.RightButton); tc.wait(200);
            var rc = kit.labels(); console.log("V2KD right-click on the field in a row: +" + (Menu.opens - o) + " '" + rc + "'");
            o = Menu.opens; fld.focusField(); tc.wait(80); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(200);
            var sf = kit.labels(); kit.say(Menu.opens === o + 1 && sf === rc, "Shift+F10 with the caret in the field opens the SAME menu as its right-click: +" + (Menu.opens - o) + " '" + sf + "'");
            o = Menu.opens; fld.focusField(); tc.keyClick(Qt.Key_Menu); tc.wait(200);
            var mk = kit.labels(); kit.say(Menu.opens === o + 1 && mk === rc, "Menu key with the caret in the field opens the SAME menu as its right-click: +" + (Menu.opens - o) + " '" + mk + "'");
            var q = loose.mapToItem(stage, loose.width / 2, loose.height / 2);
            o = Menu.opens; tc.mouseClick(stage, q.x, q.y, Qt.RightButton); tc.wait(200); var rc2 = kit.labels();
            console.log("V2KD right-click on a loose field: +" + (Menu.opens - o) + " '" + rc2 + "'");
            o = Menu.opens; loose.focusField(); tc.keyClick(Qt.Key_F10, Qt.ShiftModifier); tc.wait(200);
            kit.say(Menu.opens === o + 1, "Shift+F10 in a loose field opens a menu: +" + (Menu.opens - o) + " '" + kit.labels() + "'");
            o = Menu.opens; loose.focusField(); tc.keyClick(Qt.Key_Menu); tc.wait(200);
            kit.say(Menu.opens === o + 1, "Menu key in a loose field opens a menu: +" + (Menu.opens - o) + " '" + kit.labels() + "'");
            // Tab INTO a field that holds a value, then type: where does the typing go?
            fld.focusField(); tc.wait(50); loose.focusField(); tc.wait(50);
            var before = fld.text;
            rFld.forceActiveFocus(); tc.wait(50);
            var guard = 0; while (!fld.inputItem.activeFocus && guard++ < 6) { tc.keyClick(Qt.Key_Tab); tc.wait(80); }
            console.log("V2KD after Tab into the row field: focus=" + fld.inputItem.activeFocus + " cursor " + fld.inputItem.cursorPosition + " selected '" + fld.inputItem.selectedText + "'");
            tc.keyClick(Qt.Key_X); tc.wait(80);
            var after = fld.text;
            kit.say(after === "x" || after === before + "x", "typing after Tab into a field replaces it (Windows/macOS select all) or appends: '" + before + "' -> '" + after + "'");
            fld.text = before;
            var c = fld.inputItem.mapToItem(stage, fld.inputItem.width - 4, fld.inputItem.height / 2);
            loose.focusField(); tc.wait(50); tc.mouseClick(stage, c.x, c.y, Qt.LeftButton); tc.wait(120);
            console.log("V2KD click at the END of the field: cursor " + fld.inputItem.cursorPosition + " of " + fld.text.length);
        } catch (e) { console.log("V2KD FAIL exception " + e); }
        console.log("V2KD END");
    } }
}
