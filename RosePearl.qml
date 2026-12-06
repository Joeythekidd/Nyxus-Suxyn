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
    // lit from below: 0 5px 9px -2px rose .80
    RectangularShadow { anchors.centerIn: parent; anchors.verticalCenterOffset: 5; width: 12; height: 12; radius: 6
        blur: 9; color: Theme.soften(Theme.rosePink, pr.held ? 1 : pr.hot ? 0.95 : 0.80) }
    // the hover / drag ring
    Rectangle { anchors.centerIn: parent; width: 16 + 2 * (pr.held ? 4 : 3); height: width; radius: width / 2
        color: Theme.soften(Theme.rosePink, pr.held ? 0.22 : 0.16); opacity: (pr.hot || pr.held) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
    Rectangle { anchors.fill: parent; anchors.margins: -1; radius: 9; color: Theme.soften(Theme.roseInk, 0.90) }
    Rectangle { anchors.fill: parent; radius: 8; antialiasing: true; color: (pr.hot || pr.held) ? Theme.copperGlow : Theme.copper
        Behavior on color { ColorAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: 7; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.roseWhite }
            GradientStop { position: 0.3; color: Theme.roseWhite }
            GradientStop { position: 1.0; color: Theme.rosePearl } } }
}
