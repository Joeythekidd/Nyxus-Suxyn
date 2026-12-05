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
        x: Theme.px(b.bx - 0.75)
        y: Theme.px(b.dy > 0 ? b.by - 0.75 : b.by - b.len)
        width: Theme.px(1.5); height: Theme.px(b.len + 0.75)
        color: b.col
    }
    Rectangle {
        x: Theme.px(b.dx > 0 ? b.bx - 0.75 : b.bx - b.len)
        y: Theme.px(b.by - 0.75)
        width: Theme.px(b.len + 0.75); height: Theme.px(1.5)
        color: b.col
    }
}
