// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2All - VERIFIER L1 ROUND 2 HARNESS ONLY. One cell per DISTINCT drawing (181: the first name of each small/disc
// pair of SetIcons.names()): the small tier at 16 and the disc at 32, side by side, name under them.
import QtQuick
import "allnames.js" as AN
Item {
    id: k
    width: 1600; height: 1040
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Grid {
        x: 6; y: 6; columns: 10; columnSpacing: 2; rowSpacing: 2
        Repeater {
            model: AN.LIST
            Item {
                id: c
                required property string modelData
                required property int index
                width: 157; height: 52
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aWash) }
                SetGlyph { x: 8; y: 10; name: c.modelData; size: 16 }
                SetGlyph { x: 34; y: 2; name: c.modelData; size: 32 }
                Text { renderType: Theme.textCrisp; x: 72; y: 4; width: 82; height: 44; wrapMode: Text.WrapAnywhere; text: c.index + " " + c.modelData; color: Theme.textDim; font.pixelSize: Theme.typePx(9); maximumLineCount: 4; elide: Text.ElideRight }
            }
        }
    }
}
