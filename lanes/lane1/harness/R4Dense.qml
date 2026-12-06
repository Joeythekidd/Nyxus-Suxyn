// R4Dense - HARNESS ONLY (round 4). The disc glyphs that measure densest (ink / convex hull at 24 px, fit/density.py),
// in their discs at 22 · 24 · 28 · 32: BEFORE (a0ce901) and AFTER, to judge by eye which read FILLED (a solid
// silhouette with knock-outs) and which read as outline drawings. Render ice AND magma.
import QtQuick
import Quickshell
Item {
    id: k
    width: 1600; height: 1040
    readonly property var names: ["preferences-system", "preferences-desktop-locale", "globe", "battery", "pen", "rocket",
        "picker", "pause", "brain", "pad", "network-vpn", "doc", "window", "grid", "eye", "chip", "trash", "printer",
        "sheet", "widget", "save", "layers", "network-wired-disconnected", "dialog-error", "vol-high", "usb", "wifi-lock",
        "speaker", "go-home", "folder-pictures-symbolic"]
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { renderType: Theme.textCrisp; x: 12; y: 6; color: Theme.textMuted; font.pixelSize: Theme.typePx(12)
        text: "R4Dense  look " + (Theme.lookMagma ? "magma" : "ice") + "   BEFORE a0ce901 22 · 24 · 28 · 32  |  AFTER 22 · 24 · 28 · 32" }
    Grid { x: 12; y: 26; columns: 5; columnSpacing: 6; rowSpacing: 6
        Repeater { model: k.names
            Item { id: c; required property string modelData; width: 310; height: 160
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                Row { x: 8; y: 10; spacing: 6
                    Repeater { model: [22, 24, 28, 32]; R4BaseGlyph { required property int modelData; name: c.modelData; size: modelData; anchors.verticalCenter: parent.verticalCenter } } }
                Row { x: 8; y: 60; spacing: 6
                    Repeater { model: [22, 24, 28, 32]; SetGlyph { required property int modelData; name: c.modelData; size: modelData; anchors.verticalCenter: parent.verticalCenter } } }
                SetGlyph { x: 200; y: 30; name: c.modelData; size: 80 }
                Text { renderType: Theme.textCrisp; x: 6; y: 120; width: 298; text: c.modelData; color: Theme.textMuted; font.pixelSize: Theme.typePx(11); elide: Text.ElideRight } } } }
}
