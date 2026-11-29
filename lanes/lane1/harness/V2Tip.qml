// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2Tip - VERIFIER L1 ROUND 2 HARNESS ONLY. The row tooltip left OPEN for the picture: pointer rested 10 px below the
// top of a row whose caption is cut (row "Protection"), the way a user's pointer lands on a row's upper half.
import QtQuick
import QtQuick.Layouts
import QtTest
PreviewKit {
    id: kit
    name: "V2Tip - tooltip, pointer 10 px below the row's top"
    StandInWindow {}
    StartSlab { x: 20; y: 20; width: 760; height: 420; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.surface }
    Item {
        id: stage; x: 0; y: 0; width: 1600; height: 1000
        ColumnLayout {
            x: 60; y: 60; width: 680; spacing: Theme.s2
            SetRow { title: "Storage"; sub: "496 of 953 GiB used"; valueText: "52%"; navigates: true }
            SetRow { id: r; title: "Protection"; sub: "Firewall on · Encrypted volumes: none on this machine · Secure Boot: firmware reports it is off · TPM present"; chip: "1 of 3 on"; chipTone: "warn"; navigates: true }
            SetRow { title: "Updates"; sub: "12 updates waiting"; navigates: true }
        }
    }
    TestCase { id: tc; name: "v2tip"; when: false }
    Timer { interval: 2500; running: true; onTriggered: {
        var p = r.mapToItem(stage, 220, 10); tc.mouseMove(stage, p.x, p.y); tc.wait(1100);
        console.log("V2TIP pointer " + Math.round(p.x) + "," + Math.round(p.y) + " row " + Math.round(r.mapToItem(stage,0,0).y) + "+" + r.height);
    } }
}
