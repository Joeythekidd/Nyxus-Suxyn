// copied unchanged from the fr3 verifier (lead/vfr3/V3Sel.qml), to re-run its case at the new head
// V3Sel - VERIFIER fr3 HARNESS ONLY. A text field's SELECTION when its window loses keyboard focus to another window
// (what the real context menu does: ContextMenu.qml is a layer-shell window with Exclusive keyboard focus), and the
// field's right-click "Copy" / "Cut" rows run after that. Same scene in the base tree (72890fa) and the judged tree.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "V3Sel"
    StandInWindow {}
    Item { id: stage; x: 0; y: 0; width: 1600; height: 1000
        SetField { id: fld; x: 200; y: 200; width: 320; text: "nyx-cosmic-workstation" } }
    TestCase { id: tc; name: "v3sel"; when: false }
    property var other: null
    function st(tag) { var i = fld.inputItem; console.log("V3SEL " + tag + ": window.active=" + kit.Window.active + " input.activeFocus=" + i.activeFocus
        + " selected='" + i.selectedText + "' cursor=" + i.cursorPosition + "/" + i.text.length); }
    Timer { interval: 2500; running: true; onTriggered: {
        try {
            var i = fld.inputItem;
            var p = fld.mapToItem(stage, 40, fld.height / 2); tc.mouseClick(stage, p.x, p.y, Qt.LeftButton); tc.wait(150);
            i.select(4, 10); tc.wait(100); kit.st("1 selected 'cosmic' with the field focused");
            // the field's own right-click menu (the harness Menu stand-in records its rows)
            var o = Menu.opens; tc.mouseClick(stage, p.x + 60, p.y, Qt.RightButton); tc.wait(200);
            var lab = []; for (var k = 0; k < Menu.last.length; k++) lab.push(Menu.last[k].separator ? "|" : Menu.last[k].label);
            console.log("V3SEL right-click menu +" + (Menu.opens - o) + " '" + lab.join(" ") + "'"); kit.st("2 after the right-click");
            // another window takes the keyboard, as the real menu window does
            kit.other = Qt.createQmlObject('import Quickshell; import QtQuick; FloatingWindow { visible: true; implicitWidth: 260; implicitHeight: 160; color: "#334455" }', kit);
            tc.wait(1200); kit.st("3 another window has the keyboard");
            // the user picks "Copy" in the menu: the row's action runs now
            var copyRow = null; for (k = 0; k < Menu.last.length; k++) if (Menu.last[k].label === "Copy") copyRow = Menu.last[k];
            console.log("V3SEL the selection the Copy row would copy right now: '" + i.selectedText + "' (Copy row present: " + (copyRow !== null) + ")");
            kit.other.visible = false; tc.wait(1200); kit.st("4 the other window is gone, the field's window has the keyboard again");
        } catch (e) { console.log("V3SEL EXCEPTION " + e + " @" + e.lineNumber); }
        console.log("V3SEL-END");
    } }
}
