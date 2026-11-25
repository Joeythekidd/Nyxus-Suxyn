import QtQuick

// SetPips — the read-only PIP BAR of the instrument language (redesign
// 2026-11-22). 4px pips, 2px gaps; the lit share is `frac`; `hot` turns the
// lit pips the warning colour. Pure drawing — no input.
Item {
    id: pb
    property real frac: 0
    property bool hot: false
    property color on: FaceKit.l5
    property int pipH: 8
    implicitHeight: pipH
    implicitWidth: 120

    readonly property int n: Math.max(4, Math.floor((width + 2) / 6))
    readonly property int lit: Math.round(Math.max(0, Math.min(1, frac)) * n)

    Row {
        spacing: 2
        Repeater {
            model: pb.n
            delegate: Rectangle {
                required property int index
                width: Math.max(2, (pb.width - (pb.n - 1) * 2) / pb.n)
                height: pb.pipH
                color: index < pb.lit ? (pb.hot ? FaceKit.warn : pb.on)
                                      : FaceKit.a(FaceKit.seam, 0.28)
            }
        }
    }
}
