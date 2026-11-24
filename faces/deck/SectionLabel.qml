// ENGINEERING DECK · "01 · LOAD" section label with its rule and end tick.
import QtQuick
import "../.."

Item {
    id: sl
    property real ly: 0
    property string text: ""
    FaceLabel {
        id: t
        bx: 22; by: sl.ly
        text: sl.text; fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
    }
    Rectangle {
        x: 22 + t.width + 8; y: sl.ly - 3
        width: Math.max(0, 304 - t.width - 8); height: 1
        color: FaceKit.a(FaceKit.seam, 0.45)
    }
    Rectangle { x: 325; y: sl.ly - 6; width: 1; height: 6; color: FaceKit.a(FaceKit.seam, 0.45) }
}
