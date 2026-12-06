// copied unchanged from the round-1 verifier (verify1-work/scenes) to re-run its cases
// V1AuditTest - VERIFIER L1 HARNESS ONLY. Broken rows the builder did not write, and good rows, through
// SetRow.layoutFaults() (LayoutAudit.js) and LayoutAudit.page(). Prints V1AUD <case> <expect> | <faults>.
import QtQuick
import QtQuick.Layouts
import "LayoutAudit.js" as LayoutAudit
PreviewKit {
    id: kit
    name: "V1AuditTest"
    StandInWindow {}
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and a fourth part that keeps going"
    Item {
        id: stage; x: 60; y: 20; width: 1500; height: 960
        // ---- column A: broken rows ----
        ColumnLayout {
            id: colA; x: 0; y: 0; width: 680; spacing: Theme.s2
            // B1 trailing chip drawn one row low by a Translate transform (item box unmoved)
            SetRow { id: b1; title: "B1 chip translated low"; sub: "box in the slot"; SetChip { text: "On"; tone: "ok"; transform: Translate { y: 56 } } }
            SetRow { id: b1n; title: "B1 neighbour"; sub: "the chip lands here" }
            // B2 trailing chip drawn 4 px low, still inside its own card (off-centre only)
            SetRow { id: b2; title: "B2 chip 4 px low"; sub: "inside the card"; SetChip { text: "Warn"; tone: "warn"; transform: Translate { y: 4 } } }
            // B3 trailing chip drawn 1 px low (inside the 1.5 px tolerance: no fault expected)
            SetRow { id: b3; title: "B3 chip 1 px low"; sub: "inside tolerance"; SetChip { text: "Ok"; tone: "ok"; transform: Translate { y: 1 } } }
            // C1 caption painted past its card: a read-only TextEdit (no elide), its box 220 wide
            SetRow { id: c1; title: "C1 TextEdit caption"
                lead: TextEdit { renderType: Theme.textCrisp; y: 30; width: 220; readOnly: true; text: kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption + 1 } }
            // C2 caption painted past its card by scale (item box small, drawn 3x)
            SetRow { id: c2; title: "C2 scaled caption"
                lead: Text { renderType: Theme.textCrisp; y: 30; width: 200; text: "short caption here"; elide: Text.ElideRight; color: Theme.textMuted; scale: 3; transformOrigin: Item.TopLeft; font.pixelSize: Theme.tCaption + 1 } }
            // C3 a caption with 4 wrapped lines in a 16 px box (painted below the card)
            SetRow { id: c3; title: "C3 wrapped caption"
                lead: Text { renderType: Theme.textCrisp; y: 30; width: 160; height: 16; wrapMode: Text.Wrap; text: kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption + 1 } }
            // Z1 a row whose height resolves to 0 (layout max 0) while it still draws
            SetRow { id: z1; title: "Z1 zero height"; sub: "still drawn"; chip: "On"; chipTone: "ok"; Layout.maximumHeight: 0; Layout.preferredHeight: 0 }
            // Z2 a row whose height token is undefined (what a lost Theme token does)
            SetRow { id: z2; title: "Z2 undefined height token"; sub: "implicitHeight: Theme.noSuchToken"; implicitHeight: Theme.noSuchRowToken; Layout.maximumHeight: implicitHeight }
            // Z3 a row 3 px high
            SetRow { id: z3; title: "Z3 three px"; sub: "still drawn"; Layout.maximumHeight: 3; Layout.preferredHeight: 3 }
            SetRow { id: zn; title: "Z neighbour"; sub: "under the collapsed rows" }
        }
        // ---- column B: more broken, then good ----
        ColumnLayout {
            id: colB; x: 760; y: 0; width: 680; spacing: Theme.s2
            // M1 a meter (track + fill) in the lead slot, 1100 wide in a 680 row
            SetRow { id: m1; title: "M1 meter too wide"; sub: "lead meter"
                lead: Item { y: 44; width: 1100; height: 4
                    Rectangle { width: parent.width; height: 4; radius: 2; color: Theme.soften(Theme.textDim, Theme.aRim) }
                    Rectangle { width: parent.width * 0.7; height: 4; radius: 2; color: Theme.accent } } }
            // M2 a trailing meter wider than the row: a 760 wide bar in the trailing slot
            SetRow { id: m2; title: "M2 trailing meter"; Item { width: 760; height: 6; Rectangle { anchors.fill: parent; radius: 3; color: Theme.accent } } }
            // H1 text hidden under a neighbouring card: an opaque card (not a row) laid over H1's caption, above it
            SetRow { id: h1; title: "H1 caption under a card"; sub: "this caption is covered by the card on top" }
            SetRow { id: h1n; title: "H1 neighbour"; sub: "fine" }
            // H2 two rows overlapping (negative spacing in an inner layout): the second card covers the first's caption
            ColumnLayout { Layout.fillWidth: true; spacing: -24
                SetRow { id: h2a; Layout.fillWidth: true; title: "H2 first"; sub: "covered by the next row" }
                SetRow { id: h2b; Layout.fillWidth: true; title: "H2 second"; sub: "drawn over the first" } }
            // G good rows
            SetRow { id: g1; title: "G1 good"; sub: "496 of 953 GiB used"; valueText: "52%"; chip: "On"; chipTone: "ok"; navigates: true; meter: 0.52 }
            SetRow { id: g2; title: "G2 good long caption"; sub: kit.longCap + " " + kit.longCap; navigates: true }
            SetRow { id: g3; title: "G3 good switch"; sub: "Night light"; SetSwitch { checked: true } }
            SetRow { id: g4; title: "G4 good title only"; valueText: "nyx" }
        }
        // H1's cover: an opaque elevated card above row h1, owned by no row
        Rectangle { id: cover; z: 5; color: Theme.elevated; radius: 8; border.width: 1; border.color: Theme.lookSeam
            x: colB.x + 60; width: 300; height: 26; y: colB.y + h1.y + 30 }
    }
    function a(id, r, expect) {
        var f = r.layoutFaults();
        var got = f !== "";
        console.log("V1AUD " + id + " expect=" + (expect ? "FAULT" : "clean") + " got=" + (got ? "FAULT" : "clean") + " " + (got === expect ? "OK" : "MISMATCH") + " h=" + Math.round(r.height) + " | " + f);
    }
    Timer { interval: 3000; running: true; onTriggered: {
        try {
            a("B1", b1, true); a("B1n", b1n, true); a("B2", b2, true); a("B3", b3, false);
            a("C1", c1, true); a("C2", c2, true); a("C3", c3, true);
            a("Z1", z1, true); a("Z2", z2, true); a("Z3", z3, true); a("Zn", zn, true);
            a("M1", m1, true); a("M2", m2, true);
            a("H1", h1, true); a("H2a", h2a, true); a("H2b", h2b, true);
            a("G1", g1, false); a("G2", g2, false); a("G3", g3, false); a("G4", g4, false);
            var p = LayoutAudit.page(stage);
            console.log("V1AUD-PAGE rows " + p.rows + " faults " + p.faults.length + " pending " + p.pending.length);
            for (var i = 0; i < p.faults.length; i++) console.log("V1AUD-PF " + p.faults[i]);
        } catch (e) { console.log("V1AUD EXCEPTION " + e + " @" + e.lineNumber); }
        console.log("V1AUD-END");
    } }
}
