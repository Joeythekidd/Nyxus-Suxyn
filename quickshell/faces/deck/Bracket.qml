// ENGINEERING DECK · one corner bracket: an L of 1.5 px, glacier[5] at 0.7.
import QtQuick
import "../.."

Item {
    id: b
    property real bx: 0
    property real by: 0
    property int dx: 1
    property int dy: 1
    property real len: 10
    readonly property color col: FaceKit.a(FaceKit.l5, 0.7)
    Rectangle {
        x: b.bx - 0.75
        y: b.dy > 0 ? b.by - 0.75 : b.by - b.len
        width: 1.5; height: b.len + 0.75
        color: b.col
    }
    Rectangle {
        x: b.dx > 0 ? b.bx - 0.75 : b.bx - b.len
        y: b.by - 0.75
        width: b.len + 0.75; height: 1.5
        color: b.col
    }
}
