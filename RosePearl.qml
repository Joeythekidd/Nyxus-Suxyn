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
    Rectangle { anchors.fill: parent; radius: 8; antialiasing: true
        color: (pr.hot || pr.held) ? Theme.matteControlHover : Theme.matteControl
        border.width: 1; border.color: (pr.hot || pr.held) ? Theme.accentIceDim : Theme.matteHairline
        Rectangle { x: 4; y: 1; width: parent.width - 8; height: 1; color: Qt.rgba(1, 1, 1, 0.14) } }
}
