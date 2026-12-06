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
    property bool carved: false
    property bool inkBody: true
    property bool ignite: true
    property bool sink: true
    property real spillA: 1
    property real roseRadius: Theme.rIn
    property real rimRest: f.heat ? 0.62 : Theme.rimRest
    property real litHover: f.heat ? 0.55 : Theme.litHover
    property real rimFloor: 0

    transform: Translate { y: Theme.rose && f.sink && !f.asField && f.pressed && !f.still ? 1 : 0 }
    // asWell: a surface that HOLDS data (a list, a page, a log): the carved well, light pooled on its floor
    property bool asWell: false
    property real poolA: 0.45
    // asField: a box you type in: the same well with a rim that wakes; `edgeInk` is its focus / error / chosen line
    property bool asField: false
    property color edgeInk: "transparent"
    property int edgeInkW: 1
    Loader {
        anchors.fill: parent
        active: Theme.rose && f.asWell
        sourceComponent: RoseWell { radius: f.roseRadius; poolA: f.poolA }
    }
    // asRow: a list row. Nothing at rest; hover = the lavender wash and the rim (HoverWash); chosen = the rim
    // and `rowLit` of the light, so the small print on the row still reads
    property bool asRow: false
    property real rowLit: 0.50
    property bool _woke: false
    onHotChanged: if (f.hot) f._woke = true
    onOnChanged: if (f.on) f._woke = true
    Component.onCompleted: if (f.hot || f.on) f._woke = true
    Loader {
        anchors.fill: parent
        active: Theme.rose && f.asRow && f._woke      // made the first time it is needed
        sourceComponent: Item {
            HoverWash { anchors.fill: parent; rose: true; radius: f.roseRadius; hovered: f.hot && !f.on; pressed: f.pressed }
            RimLight { visible: f.on; anchors.fill: parent; radius: f.roseRadius; small: true; spill: 0; ignite: false; hot: f.on; pressed: f.pressed; litHover: f.rowLit }
        }
    }
    Loader {
        anchors.fill: parent
        active: Theme.rose && !f.asRow && !f.asWell
        sourceComponent: RimLight {
            radius: f.roseRadius
            on: f.on; hot: f.hot; pressed: f.pressed; still: f.still; heat: f.heat
            small: f.small || f.asField; well: f.carved || f.asField; body: f.inkBody; ignite: f.ignite; spill: f.asField ? 0 : f.spillA
            rimRest: f.rimRest; litHover: f.asField ? 0 : f.litHover; rimFloor: f.asField ? 0.34 : f.rimFloor
        }
    }
    Loader {
        anchors.fill: parent
        active: Theme.rose && f.edgeInk.a > 0
        sourceComponent: SmoothRect { radius: f.roseRadius; color: "transparent"; border.width: f.edgeInkW; border.color: f.edgeInk }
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
