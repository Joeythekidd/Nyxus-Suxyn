// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2AuditTest - VERIFIER L1 ROUND 2 HARNESS ONLY. Cases the round-1 scenes did not make:
// false positives (P*: must be clean) and false negatives (N*: must be a fault): a Text clipping itself, opacity 0,
// visible false, an inactive Loader, a scale-down; rotation, opacity 0.3, Loader-loaded content, Repeater items, a
// clip container bigger than the card, a Flickable's content, a Shape drawn past its box, a Popup over a row, an item
// that declares auditTransient (the tooltip's skip flag) laid over a row.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Controls.Basic as QC
PreviewKit {
    id: kit
    name: "V2AuditTest"
    StandInWindow {}
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and a fourth part that keeps going on and on"
    Item {
        id: stage; x: 40; y: 20; width: 1520; height: 980
        ColumnLayout {
            id: colA; x: 0; y: 0; width: 680; spacing: Theme.s4
            SetRow { id: p1; title: "P1 good: a Text that clips itself (clip: true), its long text cut at its own box"
                lead: Text { renderType: Theme.textCrisp; y: 2; width: 200; height: 16; clip: true; text: kit.longCap + " " + kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption } }
            SetRow { id: p2; title: "P2 good: an overflowing bar at opacity 0"
                Rectangle { width: 900; height: 6; opacity: 0; color: Theme.accent } }
            SetRow { id: p3; title: "P3 good: an overflowing bar, visible false"
                Rectangle { width: 900; height: 6; visible: false; color: Theme.accent } }
            SetRow { id: p4; title: "P4 good: an inactive Loader"
                Loader { active: false; sourceComponent: Component { Rectangle { width: 900; height: 6; color: Theme.accent } } } }
            SetRow { id: p5; title: "P5 good: a 900 px bar scaled 0.1 (90 px drawn)"
                Item { width: 90; height: 6; Rectangle { width: 900; height: 6; color: Theme.accent; transform: Scale { xScale: 0.1 } } } }
            SetRow { id: p6; title: "P6 good: a transparent, borderless box past the card"
                Rectangle { width: 900; height: 6; color: "transparent" } }
            SetRow { id: n1; title: "N1 a 200x6 bar rotated 90 (draws 200 tall)"
                Item { width: 20; height: 20; Rectangle { anchors.centerIn: parent; width: 200; height: 6; rotation: 90; color: Theme.accent } } }
            SetRow { id: n2; title: "N2 an overflowing bar at opacity 0.3"
                Item { width: 40; height: 6; Rectangle { x: -500; width: 900; height: 6; opacity: 0.3; color: Theme.accent } } }
            SetRow { id: n3; title: "N3 Loader-loaded content past the card"
                Loader { sourceComponent: Component { Item { width: 40; height: 6; Rectangle { x: -500; width: 900; height: 6; color: Theme.accent } } } } }
            SetRow { id: n4; title: "N4 Repeater items running past the card"
                Row { spacing: 2; Repeater { model: 40; Rectangle { width: 20; height: 10; color: Theme.accent } } } }
        }
        ColumnLayout {
            id: colB; x: 760; y: 0; width: 680; spacing: Theme.s4
            SetRow { id: n5; title: "N5 a clip container taller than the card"
                Item { width: 60; height: 20; Item { width: 60; height: 300; clip: true; Rectangle { y: 120; width: 60; height: 20; color: Theme.accent } } } }
            SetRow { id: n5b; title: "N5 neighbour" }
            SetRow { id: n6; title: "N6 a Flickable's content past the card (no clip)"
                Flickable { width: 60; height: 20; contentWidth: 900; contentHeight: 20; interactive: false
                    Rectangle { x: -500; width: 900; height: 6; color: Theme.accent } } }
            SetRow { id: n7; title: "N7 a Shape whose path runs 600 px past its 20 px box"
                Shape { width: 20; height: 20; preferredRendererType: Shape.CurveRenderer
                    ShapePath { strokeColor: Theme.accent; strokeWidth: 3; fillColor: "transparent"; startX: 0; startY: 10; PathLine { x: -620; y: 10 } } } }
            SetRow { id: n8; title: "N8 TextInput with a 40 px font in a 16 px box"
                lead: TextInput { renderType: Theme.textCrisp; y: 8; width: 30; height: 16; readOnly: true; text: "Wg"; color: Theme.textMuted; font.pixelSize: 40 } }
            SetRow { id: n9a; title: "N9 a Popup (QtQuick.Controls) drawn over the next row" }
            SetRow { id: n9b; title: "N9 the row under the popup"; sub: "a caption" }
            SetRow { id: n10a; title: "N10 under an item that declares auditTransient"; sub: "covered by a 'heading' that is not a tooltip" }
            SetRow { id: n11; title: "N11 a TextEdit with a 40 px font in a 16 px box"
                lead: TextEdit { renderType: Theme.textCrisp; y: 8; width: 30; height: 16; readOnly: true; text: "Wg"; color: Theme.textMuted; font.pixelSize: 40 } }
        }
    }
    // N9: a real popup, open, over n9b
    QC.Popup { id: pop; parent: n9a; x: 120; y: n9a.height + 6; width: 300; height: 40; visible: true; closePolicy: QC.Popup.NoAutoClose
        background: Rectangle { color: Theme.elevated; border.width: 1; border.color: Theme.lookSeam }
        contentItem: Text { renderType: Theme.textCrisp; text: "a popup over the next row"; color: Theme.text; font.pixelSize: Theme.tBody } }
    // N10: a heading chip that is no row's, over n10a, flagged auditTransient (the property LayoutAudit.js:121 skips on)
    Item { id: fake; readonly property bool auditTransient: true; x: stage.x + 760 + 200; z: 50
        y: stage.y + n10a.y + 10; width: 300; height: 30
        Rectangle { anchors.fill: parent; color: Theme.elevated; border.width: 1; border.color: Theme.lookSeam }
        Text { renderType: Theme.textCrisp; x: 8; y: 6; text: "SECTION HEADING over a row"; color: Theme.text; font.pixelSize: Theme.tBody } }
    // N10 control: the same chip WITHOUT the flag
    Item { id: real; x: stage.x + 760 + 200; z: 50; visible: false
        y: stage.y + n10a.y + 10; width: 300; height: 30
        Rectangle { anchors.fill: parent; color: Theme.elevated }
        Text { renderType: Theme.textCrisp; x: 8; y: 6; text: "SECTION HEADING over a row"; color: Theme.text; font.pixelSize: Theme.tBody } }
    function a(id, r, expect) {
        var f = r.layoutFaults(), got = f !== "";
        console.log("V2AUD " + id + " expect=" + (expect ? "FAULT" : "clean") + " got=" + (got ? "FAULT" : "clean") + " " + (got === expect ? "OK" : "MISMATCH") + " | " + f);
    }
    Timer { interval: 3500; running: true; onTriggered: {
        try {
            a("P1", p1, false); a("P2", p2, false); a("P3", p3, false); a("P4", p4, false); a("P5", p5, false); a("P6", p6, false);
            a("N1", n1, true); a("N2", n2, true); a("N3", n3, true); a("N4", n4, true); a("N5", n5, true); a("N6", n6, true);
            a("N7", n7, true); a("N8", n8, true); a("N9a(popup is below it: clean)", n9a, false); a("N9b", n9b, true); a("N10-flagged", n10a, true); a("N11", n11, true);
            fake.visible = false; real.visible = true; t2.start();
        } catch (e) { console.log("V2AUD EXCEPTION " + e + " @" + e.lineNumber); console.log("V2AUD-END"); }
    } }
    Timer { id: t2; interval: 800; onTriggered: { a("N10-control-unflagged", n10a, true); fake.visible = true; real.visible = false; console.log("V2AUD-END"); } }
}
