// R4Rings - HARNESS ONLY (round 4, G). The flyout's row glyphs (and a few Settings ones) in their DISCS, side by side:
// BEFORE (a0ce901, R4BaseGlyph) and AFTER (this branch: one optical size, DISC_FIT) at 28 and 32 px, then a strip of
// every AFTER disc at 28 px so their sizes can be compared in a line. Render ice AND magma.
import QtQuick
import Quickshell
Item {
    id: k
    width: 1600; height: 1040
    readonly property var names: ["wifi", "wifi-2", "wifi-off", "wifi-lock", "bt", "bt-off", "bell", "dnd", "night", "moon",
        "vol-high", "vol-muted", "mic", "mic-off", "airplane", "awake", "vpn", "bright", "play", "pause", "power", "restart",
        "sleep", "logout", "battery", "picker", "screen", "record", "app", "paste", "drive", "keyboard", "headphones",
        "speaker", "display", "gear", "home", "folder", "brush", "shield"]
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { renderType: Theme.textCrisp; x: 12; y: 6; color: Theme.textMuted; font.pixelSize: Theme.typePx(12)
        text: "R4Rings  look " + (Theme.lookMagma ? "magma" : "ice") + "   each cell: BEFORE a0ce901 28 · 32  |  AFTER 28 · 32 (one optical size)" }
    Grid {
        x: 12; y: 26; columns: 8; columnSpacing: 6; rowSpacing: 6
        Repeater { model: k.names
            Item { id: c; required property string modelData; width: 190; height: 92
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                R4BaseGlyph { x: 8; y: 14; name: c.modelData; size: 28 }
                R4BaseGlyph { x: 42; y: 12; name: c.modelData; size: 32 }
                Rectangle { x: 92; y: 6; width: 1; height: 50; color: Theme.soften(Theme.textDim, Theme.aRim) }
                SetGlyph { x: 102; y: 14; name: c.modelData; size: 28 }
                SetGlyph { x: 136; y: 12; name: c.modelData; size: 32 }
                Text { renderType: Theme.textCrisp; x: 6; y: 62; width: 178; text: c.modelData; color: Theme.textMuted; font.pixelSize: Theme.typePx(11); elide: Text.ElideRight } } } }
    Column { x: 12; y: 26 + 5 * 98 + 10; spacing: 8
        Text { renderType: Theme.textCrisp; text: "BEFORE, 28 px, in a line"; color: Theme.textMuted; font.pixelSize: Theme.typePx(11) }
        Row { spacing: 8; Repeater { model: k.names; R4BaseGlyph { required property string modelData; name: modelData; size: 28 } } }
        Text { renderType: Theme.textCrisp; text: "AFTER, 28 px, in a line"; color: Theme.textMuted; font.pixelSize: Theme.typePx(11) }
        Row { spacing: 8; Repeater { model: k.names; SetGlyph { required property string modelData; name: modelData; size: 28 } } } }
}
