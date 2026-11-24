// MONOLITH · the machined ruler down the left edge (mockup railRuler()).
import QtQuick
import "../.."

Item {
    id: rr
    property real y0: 20
    property real y1: 296
    Repeater {
        model: Math.max(0, Math.ceil((rr.y1 - rr.y0) / 6))
        Rectangle {
            required property int index
            readonly property bool major: (index * 6) % 30 === 0
            x: 11; y: rr.y0 + index * 6
            width: major ? 7 : 4; height: 1
            color: FaceKit.a(FaceKit.l4, major ? 0.7 : 0.35)
        }
    }
}
