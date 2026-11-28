// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head (one change: its picture path is the harness's own shots folder, from PV_OUT)
// V2Focus - VERIFIER L1 ROUND 2 HARNESS ONLY. Every focusable control, focused one at a time BY TAB from the one
// before it (the way a user reaches it), the stage grabbed each time and saved, so the focus ring can be looked at.
// Also logs the Tab chain. Pictures: pv-verify2/shots/V2Focus-<look>-<n>.png
import QtQuick
import QtQuick.Layouts
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "V2Focus"
    StandInWindow {}
    StartSlab { x: 20; y: 10; width: 1560; height: 980; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.surface }
    Item {
        id: stage; x: 0; y: 0; width: 1600; height: 1000
        Column {
            id: colA; x: 60; y: 40; spacing: 18
            SetSwitch { id: c0; checked: false }
            SetSwitch { id: c1; checked: true }
            SetChoice { id: c2; options: [ { value: "60", label: "60 Hz" }, { value: "144", label: "144 Hz" } ]; value: "60" }
            SetChoice { id: c3; options: [ "UTC", "Europe/Warsaw", "America/Detroit", "Asia/Tokyo" ]; value: "UTC"; segmentLimit: 2 }
            SetSlider { id: c4; width: 300; value: 0.4 }
            SetField { id: c5; width: 300; text: "nyx-cosmic" }
            SetButton { id: c6; text: "Apply" }
            SetButton { id: c7; text: "Save changes"; primary: true }
            SetButton { id: c8; text: "Details"; ghost: true }
            SetButton { id: c9; text: "Small"; small: true }
            SetButton { id: c10; text: "Forget network"; danger: true }
        }
        ColumnLayout {
            x: 700; y: 40; width: 680; spacing: Theme.s2
            SetRow { id: c11; title: "Navigates"; sub: "a row that opens a page"; navigates: true }
            SetRow { title: "Row with a switch"; SetSwitch { id: c12; checked: true } }
            SetRow { title: "Row with a value pill"; SetChoice { id: c13; options: [ "A", "B", "C", "D", "E" ]; value: "A"; segmentLimit: 3 } }
        }
    }
    TestCase { id: tc; name: "v2focus"; when: false }
    readonly property var order: [c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13]
    function out(n) { return String(Quickshell.env("PV_OUT")).replace(/[^/]*$/, "") + "V2Focus-" + (Theme.lookMagma ? "magma" : "ice") + "-" + n + ".png"; }
    function focusName() { var f = stage.Window.activeFocusItem; return f ? String(f).split("(")[0] : "none"; }
    Timer { interval: 2500; running: true; onTriggered: {
        tc.mouseMove(kit, 1590, 990); tc.wait(100);
        var g0 = tc.grabImage(stage); g0.save(kit.out("none"));
        c0.forceActiveFocus(); tc.wait(250);
        for (var i = 0; i < kit.order.length; i++) {
            var it = kit.order[i], p = it.mapToItem(stage, 0, 0);
            var g = tc.grabImage(stage); g.save(kit.out(i));
            console.log("V2FOCUS " + i + " box " + Math.round(p.x) + "," + Math.round(p.y) + " " + Math.round(it.width) + "x" + Math.round(it.height)
                        + " expected-focused " + (it.activeFocus || (it.inputItem && it.inputItem.activeFocus)) + " actual " + kit.focusName());
            tc.keyClick(Qt.Key_Tab); tc.wait(250);
        }
        console.log("V2FOCUS-END");
    } }
}
