import QtQuick
import "ShotDoc.js" as Doc

// One text mark of the Photos editor: laid out at the picture's own pixel size and scaled to the stage, so its
// lines break and sit where PhotoEditCore.py puts them in the saved file. `g` = { x, y, text, size, color, plate,
// w, h, rot } in picture pixels; with a plate the text stands on a rounded plate of its colour.
Item {
    id: tm
    property var g: null
    property real k: 1
    readonly property real padX: tm.g && tm.g.plate ? Math.round(tm.g.size * 0.45) : 0
    readonly property real padY: tm.g && tm.g.plate ? Math.round(tm.g.size * 0.22) : 0
    readonly property real textW: label.implicitWidth + 2 * tm.padX
    readonly property real textH: label.implicitHeight + 2 * tm.padY
    visible: tm.g !== null && tm.g !== undefined
    opacity: tm.g && tm.g.a !== undefined ? tm.g.a : 1
    x: tm.g ? tm.g.x * tm.k : 0
    y: tm.g ? tm.g.y * tm.k : 0
    width: tm.textW * tm.k
    height: tm.textH * tm.k
    rotation: tm.g && tm.g.rot ? tm.g.rot * 180 / Math.PI : 0
    Item {
        width: tm.textW
        height: tm.textH
        scale: tm.k
        transformOrigin: Item.TopLeft
        Rectangle {
            visible: tm.g !== null && tm.g !== undefined && tm.g.plate === true
            anchors.fill: parent
            radius: tm.g ? tm.g.size * 0.28 : 0
            color: tm.g ? tm.g.color : "transparent"
            antialiasing: true
        }
        Text {
            id: label
            x: tm.padX
            y: tm.padY
            textFormat: Text.PlainText
            text: tm.g ? tm.g.text : ""
            font.family: Theme.fUi
            font.weight: Font.DemiBold
            font.pixelSize: tm.g ? Math.max(6, Math.round(tm.g.size)) : 12
            font.hintingPreference: Font.PreferNoHinting
            color: tm.g ? (tm.g.plate ? Doc.contrast(tm.g.color) : tm.g.color) : "transparent"
            renderType: Text.QtRendering
        }
    }
}
