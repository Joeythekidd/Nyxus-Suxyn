// V4Sel - HARNESS ONLY (lead/foundation-r3, round 4). A text field's right-click Copy and Cut WORK when the menu is a
// separate window that takes the keyboard (the real ContextMenu is a layer-shell window with exclusive keyboard
// focus): the selection must survive the field's window losing the keyboard, the menu's row must act on it, and
// coming back must leave the field as it was. Another window is opened here to take the keyboard, as the menu does.
// Also: a field left for another item of the SAME window goes idle and shows its start (round 2 rule kept).
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "V4Sel - right-click Copy / Cut with the keyboard in another window"
    StandInWindow {}
    Item { id: stage; x: 0; y: 0; width: 1600; height: 1000
        SetField { id: fld; x: 200; y: 200; width: 320; text: "nyx-cosmic-workstation" }
        SetField { id: f2; x: 200; y: 280; width: 320; text: "" }
        SetField { id: f3; x: 200; y: 360; width: 320; text: "" }
        SetSwitch { id: elsewhere; x: 200; y: 440 } }
    TestCase { id: tc; name: "v4sel"; when: false }
    property var other: null
    function say(ok, what) { console.log("V4SEL " + (ok ? "PASS " : "FAIL ") + what); }
    function st(tag) { var i = fld.inputItem; console.log("V4SEL state " + tag + ": window.active=" + kit.Window.active + " focus=" + i.activeFocus
        + " selected='" + i.selectedText + "' cursor=" + i.cursorPosition + " text='" + i.text + "'"); }
    function row(label) { for (var k = 0; k < Menu.last.length; k++) if (Menu.last[k].label === label) return Menu.last[k]; return null; }
    function away(on) {
        if (on) { kit.other = Qt.createQmlObject('import Quickshell; import QtQuick; FloatingWindow { visible: true; implicitWidth: 260; implicitHeight: 160; color: "#334455" }', kit); tc.wait(1200); }
        else { kit.other.visible = false; kit.other.destroy(); kit.other = null; tc.wait(1200); }
    }
    Timer { interval: 2500; running: true; onTriggered: {
        try {
            var i = fld.inputItem, p = fld.mapToItem(stage, 40, fld.height / 2);
            // control: does the clipboard work in this harness at all (focused copy, paste into another field)?
            tc.mouseClick(stage, p.x, p.y, Qt.LeftButton); tc.wait(150); i.select(4, 10); i.copy(); tc.wait(100);
            f2.focusField(); tc.wait(100); f2.inputItem.paste(); tc.wait(100);
            var clipOk = f2.text === "cosmic";
            console.log("V4SEL control: a focused copy + paste gives '" + f2.text + "' (clipboard " + (clipOk ? "works" : "NOT available") + " in this harness)");
            // the clipboard now holds "zzz", so a Copy that copies nothing cannot pass by finding the control's text
            f2.text = "zzz"; f2.inputItem.selectAll(); f2.inputItem.copy(); tc.wait(100); f2.text = "";
            // ── COPY from the right-click menu while another window has the keyboard ──
            tc.mouseClick(stage, p.x, p.y, Qt.LeftButton); tc.wait(150); i.select(4, 10); tc.wait(100);
            var o = Menu.opens; tc.mouseClick(stage, p.x + 60, p.y, Qt.RightButton); tc.wait(200);
            kit.say(Menu.opens === o + 1 && kit.row("Copy") !== null && kit.row("Cut") !== null, "right-click on a selection opens Cut / Copy / Paste / Select all");
            kit.away(true); kit.st("1 another window has the keyboard");
            kit.say(!kit.Window.active && !i.activeFocus, "the field's window has lost the keyboard");
            kit.say(i.selectedText === "cosmic", "the selection survives (got '" + i.selectedText + "')");
            kit.row("Copy").action(); tc.wait(100);
            kit.away(false); kit.st("2 back");
            kit.say(i.activeFocus && i.selectedText === "cosmic" && i.cursorPosition === 10, "coming back leaves the field as it was (selection 'cosmic', caret 10), got '" + i.selectedText + "' / " + i.cursorPosition);
            f2.focusField(); tc.wait(100); f2.inputItem.selectAll(); f2.inputItem.paste(); tc.wait(100);
            if (clipOk) kit.say(f2.text === "cosmic", "the menu's Copy copied the selection (pasted '" + f2.text + "')");
            else console.log("V4SEL NOTE clipboard not available: Copy judged by the selection it ran on (above)");
            // ── CUT from the right-click menu while another window has the keyboard ──
            tc.mouseClick(stage, p.x, p.y, Qt.LeftButton); tc.wait(150); i.select(0, 4); tc.wait(100);
            o = Menu.opens; tc.mouseClick(stage, p.x + 60, p.y, Qt.RightButton); tc.wait(200);
            kit.away(true); kit.st("3 another window has the keyboard (Cut)");
            kit.say(i.selectedText === "nyx-", "the selection survives for Cut (got '" + i.selectedText + "')");
            kit.row("Cut").action(); tc.wait(100);
            kit.say(fld.text === "cosmic-workstation", "the menu's Cut removed the selection (text '" + fld.text + "')");
            kit.away(false); kit.st("4 back after Cut");
            f3.focusField(); tc.wait(100); f3.inputItem.paste(); tc.wait(100);
            if (clipOk) kit.say(f3.text === "nyx-", "the menu's Cut put the selection on the clipboard (pasted '" + f3.text + "')");
            // ── focus moved to another item of the SAME window: the field is idle and shows its start ──
            fld.focusField(); tc.wait(150); kit.say(i.cursorPosition === i.text.length, "focus from code puts the caret at the end (" + i.cursorPosition + ")");
            elsewhere.forceActiveFocus(); tc.wait(150);
            kit.say(!i.activeFocus && i.cursorPosition === 0, "left for another item of the same window: the field shows its start (caret " + i.cursorPosition + ")");
            // ── away, and the window comes back with the keyboard on ANOTHER item: idle, start ──
            fld.focusField(); tc.wait(150); i.select(2, 6); kit.away(true);
            elsewhere.focus = true;            // the window's focus item becomes the switch while the window is away
            kit.away(false); tc.wait(200); kit.st("5 back, keyboard on another item");
            kit.say(!i.activeFocus && i.cursorPosition === 0, "back with the keyboard elsewhere: the field shows its start (caret " + i.cursorPosition + ")");
        } catch (e) { console.log("V4SEL FAIL exception " + e + " @" + e.lineNumber); }
        console.log("V4SEL END");
    } }
}
