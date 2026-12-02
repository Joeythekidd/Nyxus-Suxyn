// Presence — open/close for a surface: a short fade and rise (Theme.durOpen, 160 ms), no bounce.
// Wrap content: `Presence { shown: Bus.xOpen; ... children ... }`. Opening rises with curveRise, closing
// sinks with curveSink; `visible` drops only after the fade finishes. Reduced motion zeroes durations.
import QtQuick

Item {
    id: pr
    property bool shown: false
    property real _p: shown ? 1 : 0
    default property alias content: holder.data
    Behavior on _p {
        NumberAnimation {
            duration: Theme.durOpen
            easing.type: Easing.Bezier
            easing.bezierCurve: pr.shown ? Theme.curveRise : Theme.curveSink
        }
    }
    visible: _p > 0.001
    opacity: _p
    Item {
        id: holder
        width: pr.width; height: pr.height
        y: (1 - pr._p) * Theme.openRisePx
    }
}
