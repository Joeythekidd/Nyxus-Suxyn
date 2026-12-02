// REACTOR · a right-aligned run of coloured segments (the mockup's rowR()).
// `segs`: [{ t, fam: ui|num|tech, px, w, c, gap }] — gap is the space before
// the NEXT segment. Positioned by baseline `by`, right edge `right`.
import QtQuick
import "../.."

Row {
    id: rr
    property real rightX: 326
    property real by: 0
    property var segs: []
    x: rightX - width
    y: 0
    spacing: 0
    Repeater {
        model: rr.segs
        Text {
            renderType: Theme.textCrisp
            required property var modelData
            required property int index
            text: modelData.t
            color: modelData.c
            font.family: modelData.fam === "num" ? FaceKit.fNum : modelData.fam === "tech" ? FaceKit.fTech : FaceKit.fUi
            font.pixelSize: Math.round(modelData.px || 10)
            font.weight: modelData.w || 400
            font.features: modelData.fam === "num" ? { "tnum": 1 } : ({})
            textFormat: Text.PlainText
            y: rr.by - baselineOffset
            rightPadding: index < rr.segs.length - 1 ? (modelData.gap !== undefined ? modelData.gap : 7) : 0
        }
    }
}
