// copied unchanged from the round-1 verifier (verify1-work/scenes) to re-run its cases
// V1AuditTest2 - VERIFIER L1 HARNESS ONLY. Overflow that stays inside the card VERTICALLY, so only the
// painted extent (not the item box) is past the card: TextEdit, TextInput, a scaled Text, a Text in a scaled
// parent, an Image painted larger than its box (PreserveAspectCrop, no clip). Plus clean controls.
import QtQuick
import QtQuick.Layouts
PreviewKit {
    id: kit
    name: "V1AuditTest2"
    StandInWindow {}
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and a fourth part that keeps going on and on"
    Item {
        id: stage; x: 60; y: 20; width: 1500; height: 960
        ColumnLayout {
            id: colA; x: 0; y: 0; width: 680; spacing: Theme.s4
            SetRow { id: e1; title: "E1 TextEdit (read-only) caption, painted ~1000 px in a 200 px box"
                lead: TextEdit { renderType: Theme.textCrisp; y: 2; width: 200; height: 16; readOnly: true; text: kit.longCap + " " + kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption } }
            SetRow { id: e2; title: "E2 TextInput (read-only) caption, painted past its box"
                lead: TextInput { renderType: Theme.textCrisp; y: 2; width: 200; height: 16; readOnly: true; text: kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption } }
            SetRow { id: e3; title: "E3 Text xScale 16"
                lead: Text { renderType: Theme.textCrisp; y: 2; width: 120; text: "a caption"; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Theme.tCaption
                    transform: Scale { xScale: 16 } } }
            SetRow { id: e4; title: "E4 Text in a parent scaled x9"
                lead: Item { y: 2; width: 140; height: 14; transform: Scale { xScale: 9 }
                    Text { renderType: Theme.textCrisp; width: 140; text: "caption in a scaled parent"; elide: Text.ElideRight; color: Theme.textMuted; font.pixelSize: Theme.tCaption } } }
            SetRow { id: e5; title: "E5 a bar scaled x40 from a 24 px box"
                Rectangle { width: 24; height: 8; color: Theme.accent; transform: Scale { xScale: 40; origin.x: 24 } } }
            SetRow { id: e8; title: "E8 good: a cropped thumbnail (PreserveAspectCrop draws inside its box)"
                Image { width: 40; height: 40; source: "wall.png"; fillMode: Image.PreserveAspectCrop; sourceSize: Qt.size(320, 200) } }
            SetRow { id: e6; title: "E6 good: elided caption"; sub: kit.longCap + " " + kit.longCap; valueText: "52%" }
            SetRow { id: e7; title: "E7 good: switch on"; sub: "on"; SetSwitch { checked: true } }
        }
    }
    function a(id, r, expect) {
        var f = r.layoutFaults(), got = f !== "";
        console.log("V1AUD2 " + id + " expect=" + (expect ? "FAULT" : "clean") + " got=" + (got ? "FAULT" : "clean") + " " + (got === expect ? "OK" : "MISMATCH") + " | " + f);
    }
    Timer { interval: 3000; running: true; onTriggered: {
        try {
            a("E1", e1, true); a("E2", e2, true); a("E3", e3, true); a("E4", e4, true); a("E5", e5, true); a("E6", e6, false); a("E7", e7, false); a("E8", e8, false);
        } catch (e) { console.log("V1AUD2 EXCEPTION " + e + " @" + e.lineNumber); }
        console.log("V1AUD2-END");
    } }
}
