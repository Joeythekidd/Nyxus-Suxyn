// RosePearl.qml - the ROSE slider thumb (decision #97, PORT.md 3.3): a 16 px pearl (white -> lavender pearl, a 1 px ink
// ring, a 1 px burnt copper collar as the knob has always worn) lit from below in rose. Hover: scale 1.125 + a 3 px rose .16 ring; held (drag): 1.25 + 4 px .22.
// Behaviors on state changes only (durQuick, curveSnap); nothing per frame.
import QtQuick
import QtQuick.Effects

Item {
    id: pr
    property bool hot: false
    property bool held: false
    width: 16; height: 16
    readonly property real k: pr.held ? 1.25 : pr.hot ? 1.125 : 1
    scale: pr.k
    Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
    // Midnight Ink: the knob is a raised matte tile with a hairline; hover / drag wake an ice ring
    Rectangle { anchors.centerIn: parent; width: 16 + 2 * (pr.held ? 4 : 3); height: width; radius: width / 2
        color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, pr.held ? 0.22 : 0.16); opacity: (pr.hot || pr.held) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
    // polish-1207: the thumb is the PEARL, not a dark tile. The Ink port painted it `matteControl` (#15151F), so the
    // one part of a slider you are meant to grab rendered as a black disc sitting on its own lit fill (fence
    // polish-ab, Settings > Sound "Voice volume"). Same mistake as the switch knob. The mock's `.sl .th` is a
    // near-white pearl seated by a DARK collar, with a contact shadow — the light is on the thing you touch.
    Rectangle { anchors.centerIn: parent; width: 16; height: 16; radius: 8; antialiasing: true
        color: Qt.rgba(0, 0, 0, 0.6); y: 1 }
    Rectangle { anchors.fill: parent; radius: 8; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.matteThumbTop }
            GradientStop { position: 1; color: Theme.matteThumbFoot } }
        border.width: 1; border.color: Theme.matteThumbRing }
}
