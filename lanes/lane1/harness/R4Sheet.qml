// R4Sheet - HARNESS ONLY (lead/foundation-r3, round 4). The names round 4 changed or added, BEFORE (a0ce901:
// R4BaseGlyph with the a0ce901 libraries) and AFTER (SetGlyph, this branch) at 16 · 20 · 32, one row per name,
// on a flat Theme.surfaceBase ground and on the Settings glass. Render ice AND magma.
import QtQuick
import Quickshell
Item {
    id: k
    width: 1600; height: 1040
    readonly property var names: ["preferences-desktop-theme", "brush", "security-high", "shield", "shieldok",
                                  "security-medium", "security-low", "security-medium-symbolic", "security-low-symbolic",
                                  "network-vpn", "network-wireless-encrypted"]
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { x: 16; y: 8; color: Theme.textMuted; font.pixelSize: 13
        text: "R4Sheet  look " + (Theme.lookMagma ? "magma" : "ice") + "   BEFORE a0ce901 16 · 20 · 32   |   AFTER round 4 16 · 20 · 32   (the last two rows: unchanged, the locks keep Theme.ok)" }
    Column {
        x: 16; y: 36; spacing: 6
        Repeater {
            model: k.names
            Item {
                id: row
                required property string modelData
                width: 900; height: 80
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                Text { x: 10; y: 30; width: 250; text: row.modelData; color: Theme.textMuted; font.pixelSize: 13 }
                R4BaseGlyph { x: 270; y: 32; name: row.modelData; size: 16 }
                R4BaseGlyph { x: 300; y: 30; name: row.modelData; size: 20 }
                R4BaseGlyph { x: 334; y: 24; name: row.modelData; size: 32 }
                Text { x: 380; y: 8; text: "before"; color: Theme.textDim; font.pixelSize: 10 }
                Rectangle { x: 440; y: 6; width: 1; height: 68; color: Theme.soften(Theme.textDim, Theme.aRim) }
                SetGlyph { x: 470; y: 32; name: row.modelData; size: 16 }
                SetGlyph { x: 500; y: 30; name: row.modelData; size: 20 }
                SetGlyph { x: 534; y: 24; name: row.modelData; size: 32 }
                Text { x: 580; y: 8; text: "after"; color: Theme.textDim; font.pixelSize: 10 }
                // the same AFTER glyphs at 2x size for reading the drawing
                SetGlyph { x: 640; y: 16; name: row.modelData; size: 48 }
                SetGlyph { x: 720; y: 24; name: row.modelData; size: 32; color: Theme.textMuted }
                Text { x: 760; y: 30; text: "48 · 32 muted"; color: Theme.textDim; font.pixelSize: 10 }
            }
        }
    }
}
