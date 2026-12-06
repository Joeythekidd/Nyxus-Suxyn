// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2AuditTestB - VERIFIER L1 ROUND 2 HARNESS ONLY. The V2AuditTest cases again, laid out so no case's overflow can
// land on another case's row (cards 360 wide, 64 px apart, every overflow runs right into empty space). Each line
// prints the row's own faults; "foreign" faults (another row's part) would show the layout is still contaminated.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Controls.Basic as QC
PreviewKit {
    id: kit
    name: "V2AuditTestB"
    StandInWindow {}
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and more"
    Item {
        id: stage; x: 20; y: 20; width: 1560; height: 980
        ColumnLayout {
            id: colA; x: 0; y: 0; width: 360; spacing: 64
            SetRow { id: p1; title: "P1 Text clip:true"
                lead: Text { renderType: Theme.textCrisp; y: 2; width: 30; height: 16; clip: true; text: kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption } }
            SetRow { id: p2; title: "P2 opacity 0"
                Rectangle { width: 300; height: 6; opacity: 0; color: Theme.accent } }
            SetRow { id: p6; title: "P6 transparent Rectangle"
                Rectangle { width: 300; height: 6; color: "transparent" } }
            SetRow { id: p7; title: "P7 transparent, border 0"
                Rectangle { width: 300; height: 6; color: "transparent"; border.width: 0 } }
            SetRow { id: p5; title: "P5 300 bar scaled 0.1"
                Item { width: 30; height: 6; Rectangle { width: 300; height: 6; color: Theme.accent; transform: Scale { xScale: 0.1 } } } }
            SetRow { id: n1; title: "N1 rotated 90"
                Item { width: 20; height: 20; Rectangle { anchors.centerIn: parent; width: 120; height: 6; rotation: 90; color: Theme.accent } } }
            SetRow { id: n7; title: "N7 Shape past its box"
                Shape { width: 20; height: 20
                    ShapePath { strokeColor: Theme.accent; strokeWidth: 3; fillColor: "transparent"; startX: 10; startY: 10; PathLine { x: 320; y: 10 } } } }
            SetRow { id: n12; title: "N12 Canvas-free: Text with a Translate" 
                lead: Text { renderType: Theme.textCrisp; y: 2; text: "caption"; color: Theme.textMuted; font.pixelSize: Theme.tCaption; transform: Translate { x: 400 } } }
        }
        ColumnLayout {
            id: colB; x: 800; y: 0; width: 360; spacing: 64
            SetRow { id: n10a; title: "N10 under a flagged item"; sub: "a caption" }
            SetRow { id: n10b; title: "N10 control: under an unflagged item"; sub: "a caption" }
            SetRow { id: n2; title: "N2 opacity 0.3 overflow"
                Item { width: 40; height: 6; Rectangle { width: 340; height: 6; opacity: 0.3; color: Theme.accent } } }
            SetRow { id: n13; title: "N13 a Text at opacity 0.004 parent 0.5"
                Item { width: 40; height: 14; opacity: 0.5; Text { renderType: Theme.textCrisp; text: kit.longCap; color: Theme.text; font.pixelSize: Theme.tCaption } } }
        }
    }
    Item { id: fake; readonly property bool auditTransient: true; x: stage.x + 800 + 120; z: 50; y: stage.y + n10a.y + 10; width: 200; height: 30
        Rectangle { anchors.fill: parent; color: Theme.elevated; border.width: 1; border.color: Theme.lookSeam }
        Text { renderType: Theme.textCrisp; x: 8; y: 6; text: "SECTION HEADING"; color: Theme.text; font.pixelSize: Theme.tBody } }
    Item { id: real; x: stage.x + 800 + 120; z: 50; y: stage.y + n10b.y + 10; width: 200; height: 30
        Rectangle { anchors.fill: parent; color: Theme.elevated; border.width: 1; border.color: Theme.lookSeam }
        Text { renderType: Theme.textCrisp; x: 8; y: 6; text: "SECTION HEADING"; color: Theme.text; font.pixelSize: Theme.tBody } }
    function a(id, r, expect) {
        var f = r.layoutFaults(), got = f !== "";
        console.log("V2AUDB " + id + " expect=" + (expect ? "FAULT" : "clean") + " got=" + (got ? "FAULT" : "clean") + " " + (got === expect ? "OK" : "MISMATCH") + " | " + f);
    }
    Timer { interval: 3500; running: true; onTriggered: {
        try {
            a("P1", p1, false); a("P2", p2, false); a("P6", p6, false); a("P7", p7, false); a("P5", p5, false);
            a("N1", n1, true); a("N7", n7, true); a("N12", n12, true); a("N10-flagged", n10a, true); a("N10-control", n10b, true); a("N2", n2, true); a("N13", n13, true);
        } catch (e) { console.log("V2AUDB EXCEPTION " + e + " @" + e.lineNumber); }
        console.log("V2AUDB-END");
    } }
}
