// REACTOR · a straight segment bar (Storage / Battery / day band): `n` cells
// across `width`, lit up to `frac`.
import QtQuick
import "../.."

Item {
    id: bar
    property int n: 48
    property real frac: 0
    property real gapPx: 1.5
    property color on: FaceKit.l5
    property color off: FaceKit.a(FaceKit.l4, 0.18)
    Repeater {
        model: bar.n
        Rectangle {
            required property int index
            readonly property real sw: bar.width / bar.n
            x: Theme.px(index * sw)
            width: Math.max(Theme.hair, Theme.px((index + 1) * sw) - Theme.px(index * sw) - Theme.px(bar.gapPx))
            height: bar.height
            color: (index + 0.5) / bar.n <= bar.frac ? bar.on : bar.off
        }
    }
}
