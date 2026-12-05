// ENGINEERING DECK · dot leaders between a key and its value.
import QtQuick
import "../.."

Item {
    id: ld
    property real x0: 0
    property real x1: 0
    property real ly: 0
    Repeater {
        model: Math.max(0, Math.ceil((ld.x1 - ld.x0) / 4))
        Rectangle {
            required property int index
            x: ld.x0 + index * 4; y: ld.ly - 2
            width: Theme.px(1.2); height: Theme.px(1.2)
            color: FaceKit.a(FaceKit.seam, 0.7)
        }
    }
}
