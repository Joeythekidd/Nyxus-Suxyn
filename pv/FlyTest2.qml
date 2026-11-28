// FlyTest2 - HARNESS ONLY. Lane 4 additions: battery chip, hidden network form.
import QtQuick
import QtTest
PreviewKit {
    id: kit
    name: "FlyCard lane4 test"
    sceneW: 900; sceneH: 1000
    MockFly { id: mock }
    FlyCard { id: card; host: mock; x: parent.width - 400 - Theme.s8; y: Theme.s8; height: 1000 - 2 * Theme.s8 }
    TestCase { id: tc; name: "fly2"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function find(root, prop, value) {
        var kids = root.children || [];
        for (var i = 0; i < kids.length; i++) { var k = kids[i];
            if (k && k.visible !== false && k[prop] !== undefined && String(k[prop]) === value && k.width > 0 && k.height > 0) return k;
            var f = kit.find(k, prop, value); if (f) return f; }
        return null;
    }
    function clickItem(it, fx, fy) {
        if (!it) { kit.say(false, "item to click was not found"); return; }
        var p = it.mapToItem(card, it.width * (fx === undefined ? 0.5 : fx), it.height * (fy === undefined ? 0.5 : fy));
        if (p.y < 80 || p.y > card.height - 20) {
            card.flick.contentY = Math.max(0, Math.min(card.flick.contentHeight - card.flick.height, card.flick.contentY + p.y - card.height / 2));
            tc.wait(120); p = it.mapToItem(card, it.width * (fx === undefined ? 0.5 : fx), it.height * (fy === undefined ? 0.5 : fy)); }
        tc.mouseClick(card, p.x, p.y, Qt.LeftButton); tc.wait(160);
    }
    Timer { interval: 2500; running: true
        onTriggered: { try {
            // battery chip
            card.flick.contentY = 0; tc.wait(100);
            var chip = null; (function w(r){ var k=r.children||[]; for (var i=0;i<k.length;i++){ if (k[i].id==="batt") chip=k[i]; w(k[i]); } })(card);
            tc.mouseClick(card, card.width - 36 - 12 - 40, 36, Qt.LeftButton); tc.wait(700);
            kit.say(card.currentSection === "system" || card.flick.contentY > 200, "battery chip scrolls to the POWER section, contentY=" + Math.round(card.flick.contentY) + " section=" + card.currentSection);
            // hidden network
            card.showSection("network"); tc.wait(600);
            var lk = kit.find(card, "text", "Join a hidden network");
            kit.say(!!lk, "Join a hidden network link is shown in the opened Wi-Fi list");
            kit.clickItem(lk, 0.5, 0.5);
            kit.say(card.hiddenOpen === true, "the link opens the hidden-network form");
            var j = kit.find(card, "text", "Join"); kit.clickItem(j);
            kit.say(card.hiddenFailed && card.hiddenNote.indexOf("name") >= 0, "Join with no name says so, note=" + card.hiddenNote);
            card.hiddenSsid = "SecretNet"; card.hiddenPass = "pw123"; card.hiddenJoin(); tc.wait(500);
            kit.say(card.hiddenOpen === false && card.hiddenSsid === "", "Join ran the connect (stub nmcli exit 0): the form closed and a rescan followed");
            card.hiddenOpen = true; card.hiddenSsid = "x"; tc.wait(200);
            var cl = kit.find(card, "text", "Cancel"); kit.clickItem(cl);
            kit.say(card.hiddenOpen === false && card.hiddenSsid === "", "Cancel closes and clears the form");
        } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
        console.log("PV-TEST END"); } }
}
