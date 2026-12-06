// RoseFace.qml - ONE face, two materials (rose-wide-1206, decision #97). A drop-in for the SmoothRect (or, `plain`,
// the Rectangle) a control used to wear:
//   Theme.rose off   the same SmoothRect / Rectangle with the same `color`, `radius` and `border`: today's look
//   Theme.rose on    the ROSE plate (RimLight): bind `hot`, `on`, `pressed`; `color` and `border` are not read
// Only ONE of the two exists at a time. Children sit on top, as they did on the SmoothRect. A press sinks the whole
// plate 1 px, content included (`sink`). Nothing runs per frame (RimLight: Behaviors on state changes only).
import QtQuick

Item {
    id: f
    // today's face
    property real radius: Theme.r1
    property color color: "transparent"
    readonly property SmoothBorder border: SmoothBorder {}
    property bool plain: false
    // the ROSE plate (RimLight's own words)
    property bool on: false
    property bool hot: false
    property bool pressed: false
    property bool still: false
    property bool heat: false
    property bool small: false
    property bool well: false
    property bool body: true
    property bool ignite: true
    property bool sink: true
    property real spill: 1
    property real roseRadius: Theme.rIn
    property real rimRest: f.heat ? 0.62 : Theme.rimRest
    property real litHover: f.heat ? 0.55 : Theme.litHover
    property real rimFloor: 0

    transform: Translate { y: Theme.rose && f.sink && f.pressed && !f.still ? 1 : 0 }
    Loader {
        anchors.fill: parent
        active: Theme.rose
        sourceComponent: RimLight {
            radius: f.roseRadius
            on: f.on; hot: f.hot; pressed: f.pressed; still: f.still; heat: f.heat
            small: f.small; well: f.well; body: f.body; ignite: f.ignite; spill: f.spill
            rimRest: f.rimRest; litHover: f.litHover; rimFloor: f.rimFloor
        }
    }
    Loader {
        anchors.fill: parent
        active: !Theme.rose
        sourceComponent: f.plain ? plainFace : smoothFace
    }
    Component { id: smoothFace
        SmoothRect { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
    Component { id: plainFace
        Rectangle { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
}
