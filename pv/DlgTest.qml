// DlgTest - HARNESS ONLY. Lane 4: dialogs (AppSheet, AskSheet) size parity, clicks, keys.
import QtQuick
import QtTest
import "appkit"
PreviewKit {
    id: kit
    name: "dialogs"
    sceneW: 1600; sceneH: 1000
    property string got: ""
    Rectangle { x: 20; y: 20; width: 760; height: 460; color: Theme.surface
        AppSheet { id: a3; shown: true; title: qsTr("Replace the file?"); body: qsTr("A file with this name exists.")
            primaryText: qsTr("Replace"); secondaryText: qsTr("Keep both"); tertiaryText: qsTr("Skip")
            onPrimary: kit.got = "a-primary"; onSecondary: kit.got = "a-second"; onTertiary: kit.got = "a-third"; onCancelled: kit.got = "a-cancel" } }
    Rectangle { x: 800; y: 20; width: 760; height: 460; color: Theme.surface
        AskSheet { id: k3; anchors.fill: parent
            Component.onCompleted: k3.show({ title: "End task?", body: "chromium has 14 windows.", choices: [{ id: "term", label: "End task" }, { id: "kill", label: "Force quit" }, { id: "x", label: "Other" }], defaultId: "term" }, function (id) { kit.got = "k-" + id }) } }
    Rectangle { x: 20; y: 520; width: 760; height: 460; color: Theme.surface
        AppSheet { id: a2; shown: true; title: qsTr("Open archive"); body: qsTr("Type the password."); password: true; primaryText: qsTr("Open")
            onPrimary: kit.got = "p-" + a2.value; onCancelled: kit.got = "p-cancel" } }
    Rectangle { x: 800; y: 520; width: 760; height: 460; color: Theme.surface
        AskSheet { id: k2; anchors.fill: parent
            Component.onCompleted: k2.show({ title: "Delete?", body: "This cannot be undone.", choices: [{ id: "del", label: "Delete" }], defaultId: "del" }, function (id) { kit.got = "k2-" + id }) } }
    TestCase { id: tc; name: "dlg"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function btns(root, out) { var k = root.children || []; for (var i = 0; i < k.length; i++) { if (k[i].primary !== undefined && k[i].ghost !== undefined && k[i].visible && k[i].width > 0) out.push(k[i]); btns(k[i], out); } return out; }
    function press(b) { var p = b.mapToItem(null, b.width / 2, b.height / 2); tc.mouseClick(kit, p.x, p.y); tc.wait(200); }
    Timer { interval: 2500; running: true
        onTriggered: { try {
            var A = btns(a3, []), K = btns(k3, []), K2 = btns(k2, []), P = btns(a2, []);
            console.log("PV-INFO appsheet3 " + A.map(function (b) { return b.text + ":" + Math.round(b.width) + "x" + Math.round(b.height) + "@" + Math.round(b.mapToItem(null, 0, 0).x) + "," + Math.round(b.mapToItem(null, 0, 0).y) }).join(" "));
            console.log("PV-INFO asksheet3 " + K.map(function (b) { return b.text + ":" + Math.round(b.width) + "x" + Math.round(b.height) + "@" + Math.round(b.mapToItem(null, 0, 0).x) + "," + Math.round(b.mapToItem(null, 0, 0).y) }).join(" "));
            kit.say(A.length === 4 && K.length === 4 && K2.length === 2, "button counts 4/4/2, got " + A.length + "/" + K.length + "/" + K2.length);
            var h = {}; A.concat(K, K2, P).forEach(function (b) { h[Math.round(b.height)] = 1; });
            kit.say(Object.keys(h).length === 1, "every dialog button has one height: " + Object.keys(h).join(","));
            var inCard = true; A.forEach(function (b) { var p = b.mapToItem(null, 0, 0); if (p.x < 20 || p.x + b.width > 780) inCard = false; });
            kit.say(inCard, "all four AppSheet buttons inside the window");
            press(A[0]); kit.say(kit.got === "a-primary", "primary click -> " + kit.got);
            a3.shown = true; press(A[1]); kit.say(kit.got === "a-second", "second -> " + kit.got);
            a3.shown = true; press(A[2]); kit.say(kit.got === "a-third", "third -> " + kit.got);
            a3.shown = true; press(A[3]); kit.say(kit.got === "a-cancel", "cancel -> " + kit.got);
            press(K[1]); kit.say(kit.got === "k-kill", "ask choice 2 -> " + kit.got);
        } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
        console.log("PV-TEST END"); } }
}
