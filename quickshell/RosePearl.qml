// RosePearl.qml - the ROSE slider thumb (decision #97, PORT.md 3.3): a 16 px pearl (white -> lavender pearl, a 1 px ink
// ring, a 1 px burnt copper collar as the knob has always worn) lit from below in rose. Hover: scale 1.125 + a 3 px rose .16 ring; held (drag): 1.25 + 4 px .22.
// Behaviors on state changes only (durQuick, curveSnap); nothing per frame.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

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
        color: Theme.threeBlacks ? Qt.rgba(Theme.cream.r, Theme.cream.g, Theme.cream.b, pr.held ? 0.16 : 0.10)
                                 : Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, pr.held ? 0.22 : 0.16); opacity: (pr.hot || pr.held) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } } }
    // polish-1207: the thumb is the PEARL, not a dark tile. The Ink port painted it `matteControl` (#15151F), so the
    // one part of a slider you are meant to grab rendered as a black disc sitting on its own lit fill (fence
    // polish-ab, Settings > Sound "Voice volume"). Same mistake as the switch knob. The mock's `.sl .th` is a
    // near-white pearl seated by a DARK collar, with a contact shadow — the light is on the thing you touch.
    // 12-09: a real cast shadow (soft, falls below) under the contact shadow
    // castShadow: a soft shadow falls below the pearl BY DESIGN, so it is not part of what "centred" means
    // (LayoutAudit rule (c) skips it; it still counts for "drawn outside the card"). p-2: it made 26 slider rows
    // read as centred 3 px low although the rail and the pearl sit exactly on the row's centre.
    // 12-11 CRYSTAL (three-blacks-1211): the thumb is a clear sapphire crystal (the groove and the fill show through),
    // its rim bright top-left; held = it catches the cream light. Reduce transparency = the solid pearl (CrystalCap).
    // BLACK VALUES + Reduce transparency: the same thumb made opaque - a Raised black disc under the crystal's rim (nothing
    // shows through it), holding the same point of light. Not a pearl disc: the light stays a point.
    readonly property bool lamp: Theme.blackValues && Theme.threeBlacks && Theme.rose
    Rectangle { visible: pr.lamp && Theme.reducedTransparency; anchors.fill: parent; radius: 8; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.tbRaisedTop }
            GradientStop { position: 1; color: Theme.tbRaisedFoot } } }
    CrystalCap { visible: Theme.threeBlacks; anchors.fill: parent; radius: 8; on: pr.held; hot: pr.hot
        solid: Theme.reducedTransparency && !pr.lamp }
    // 12-11 BLACK VALUES: the slider's fill is black now, so the thumb HOLDS the light - a point of warm cream in the heart of
    // the crystal (with a small halo), where a meter has its cap. It is what you read the setting by, and what you grab.
    Shape {
        visible: pr.lamp
        anchors.centerIn: parent; width: 14; height: 14
        opacity: pr.held ? 0.70 : pr.hot ? 0.58 : Theme.bvBloom
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient { centerX: 7; centerY: 7; focalX: 7; focalY: 7; centerRadius: 7
                GradientStop { position: 0.0; color: Theme.bvLight }
                GradientStop { position: 0.45; color: Theme.soften(Theme.bvLight, 0.30) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.bvLight, 0) } }
            PathRectangle { x: 0; y: 0; width: 14; height: 14; radius: 7 }
        }
    }
    Rectangle { visible: pr.lamp; anchors.centerIn: parent; width: 4; height: 4; radius: 2; antialiasing: true; color: Theme.bvLight }
    Rectangle { property bool castShadow: true; visible: !Theme.threeBlacks
        anchors.horizontalCenter: parent.horizontalCenter; y: 2; width: 20; height: 20; radius: 10; antialiasing: true
        color: Qt.rgba(0, 0, 0, 0.22) }
    Rectangle { visible: !Theme.threeBlacks; anchors.centerIn: parent; width: 16; height: 16; radius: 8; antialiasing: true
        color: Qt.rgba(0, 0, 0, 0.6); y: 1 }
    Rectangle { visible: !Theme.threeBlacks; anchors.fill: parent; radius: 8; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.matteThumbTop }
            GradientStop { position: 1; color: Theme.matteThumbFoot } }
        border.width: 1; border.color: Theme.matteThumbRing }
    // the pearl's specular hotspot, up and to the left (the light is above)
    Shape {
        visible: !Theme.threeBlacks
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient { centerX: 6; centerY: 5; focalX: 6; focalY: 4.5; centerRadius: 6
                GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.95) }
                GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.30) }
                GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0) } }
            PathAngleArc { centerX: 8; centerY: 8; radiusX: 7.5; radiusY: 7.5; startAngle: 0; sweepAngle: 360 }
        }
    }
}
