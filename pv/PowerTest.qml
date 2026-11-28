import QtQuick
import QtTest
PreviewKit {
    id: kit
    name: "power test"; sceneW: 900; sceneH: 700
    property string ran: ""; property int closes: 0
    PowerCard { id: pc; anchors.centerIn: parent; shown: true
        actions: [
            { id: "lock", label: "Lock", icon: "lock", sub: "x", confirm: false },
            { id: "sleep", label: "Sleep", icon: "sleep", sub: "x", confirm: false },
            { id: "logout", label: "Log out", icon: "logout", sub: "x", confirm: true },
            { id: "restart", label: "Restart", icon: "restart", sub: "x", confirm: true },
            { id: "shutdown", label: "Shut down", icon: "shutdown", sub: "x", confirm: true } ]
        onRun: function (a) { kit.ran = a.id }
        onCloseRequested: kit.closes++ }
    TestCase { id: tc; name: "p"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    Timer { interval: 2500; running: true
        onTriggered: { try {
            pc.forceActiveFocus();
            tc.mouseClick(pc, pc.width / 2, 24 + 32 + 26); tc.wait(150);      // first row: Lock
            kit.say(kit.ran === "lock", "click Lock acts at once -> " + kit.ran);
            kit.ran = ""; pc.kb = 0;
            tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Return); tc.wait(100);
            kit.say(kit.ran === "sleep", "Down + Enter runs Sleep -> " + kit.ran);
            kit.ran = ""; tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Down); tc.keyClick(Qt.Key_Return);
            kit.say(kit.ran === "" && pc.pending === 3, "Enter on Restart only asks, pending=" + pc.pending);
            tc.keyClick(Qt.Key_Escape); kit.say(pc.pending === -1 && kit.closes === 0, "Esc cancels the question and does not close");
            tc.keyClick(Qt.Key_Escape); kit.say(kit.closes === 1, "Esc again asks to close");
            tc.keyClick(Qt.Key_End); tc.keyClick(Qt.Key_Space); kit.say(pc.pending === 4 && kit.ran === "", "End + Space on Shut down asks");
            tc.keyClick(Qt.Key_Return); tc.wait(100); kit.say(kit.ran === "shutdown", "Enter again confirms -> " + kit.ran);
            kit.ran = ""; pc.pending = -1; pc.activate(2);
            kit.say(pc.pending === 2, "pointer/Log out asks first");
            pc.step(1); kit.say(pc.pending === -1, "moving to another row drops the question");
            pc.activate(3); var btn = null; (function w(r){ var k=r.children||[]; for (var i=0;i<k.length;i++){ if (k[i].primary===true && k[i].visible && k[i].text==="Restart") btn=k[i]; w(k[i]); } })(pc);
            kit.say(!!btn, "the armed row shows a red Restart button");
            if (btn) { var p = btn.mapToItem(null, btn.width/2, btn.height/2); console.log("PV-INFO btn " + p.x + "," + p.y + " size " + btn.width + "x" + btn.height + " enabled " + btn.enabled + " pending " + pc.pending); tc.mouseClick(kit, p.x, p.y); tc.wait(150); kit.say(kit.ran === "restart", "clicking the red button runs Restart -> " + kit.ran); }
        } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
        console.log("PV-TEST END"); } }
}
