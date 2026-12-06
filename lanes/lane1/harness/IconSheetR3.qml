// IconSheetR3 - HARNESS ONLY (lead/foundation-r3). Every icon drawing that differs between 72890fa (live) and this
// branch: per cell BEFORE (BaseGlyph = 72890fa's SetGlyph with 72890fa's icon libraries) at 16 · 20 · 32, then AFTER
// (SetGlyph, this branch) at 16 · 20 · 32, the names that draw it under them. PV_VIEW a | b | c picks the page.
// Flat Theme.surfaceBase ground; render in both looks.
import QtQuick
import Quickshell
import "iconsheet-r3.js" as Sheet
Item {
    id: k
    width: 1600; height: 1040
    readonly property string page: Quickshell.env("PV_VIEW") || "a"
    readonly property int perPage: 50
    readonly property int first: (page === "b" ? 1 : page === "c" ? 2 : 0) * perPage
    readonly property var groups: Sheet.GROUPS.slice(first, first + perPage)
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Text { renderType: Theme.textCrisp; x: 12; y: 6; color: Theme.textMuted; font.pixelSize: Theme.typePx(12)
        text: "IconSheetR3 " + k.page + " (" + (k.first + 1) + "-" + (k.first + k.groups.length) + " of " + Sheet.GROUPS.length
              + " changed drawings)   look " + (Theme.lookMagma ? "magma" : "ice")
              + "   each cell: BEFORE 72890fa 16 · 20 · 32  |  AFTER foundation-r3 16 · 20 · 32" }
    Grid {
        x: 12; y: 28; columns: 5; columnSpacing: 6; rowSpacing: 6
        Repeater {
            model: k.groups
            Item {
                id: cell
                required property var modelData
                readonly property string nm: modelData[0]
                width: 310; height: 92
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                Rectangle { x: 150; y: 4; width: 1; height: 50; color: Theme.soften(Theme.textDim, Theme.aRim) }
                BaseGlyph { x: 8; y: 20; name: cell.nm; size: 16 }
                BaseGlyph { x: 32; y: 18; name: cell.nm; size: 20 }
                BaseGlyph { x: 62; y: 12; name: cell.nm; size: 32 }
                Text { renderType: Theme.textCrisp; x: 100; y: 4; text: "before"; color: Theme.textDim; font.pixelSize: Theme.typePx(9) }
                SetGlyph { x: 160; y: 20; name: cell.nm; size: 16 }
                SetGlyph { x: 184; y: 18; name: cell.nm; size: 20 }
                SetGlyph { x: 214; y: 12; name: cell.nm; size: 32 }
                Text { renderType: Theme.textCrisp; x: 258; y: 4; text: "after"; color: Theme.textDim; font.pixelSize: Theme.typePx(9) }
                Text { renderType: Theme.textCrisp; x: 4; y: 56; width: 302; height: 34; wrapMode: Text.WrapAnywhere; elide: Text.ElideRight; maximumLineCount: 2
                    text: cell.modelData.join(" · "); color: Theme.textMuted; font.pixelSize: Theme.typePx(10) }
            }
        }
    }
}
