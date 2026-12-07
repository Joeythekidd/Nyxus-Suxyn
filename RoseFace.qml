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

    // The shell builds every app window at start-up. The faces (either look) are made the first time they can be SEEN (the item
    // and its window are both up) and then kept: thousands of plates for windows nobody opened cost 200 MB.
    readonly property bool _onScreen: f.visible && f.Window.window !== null && f.Window.window.visible
    property bool _made: false
    on_OnScreenChanged: if (f._onScreen) f._made = true

    transform: Translate { y: Theme.rose && f.sink && !f.asField && f.pressed && !f.still ? 1 : 0 }
    // asWell: a surface that HOLDS data (a list, a page, a log): the carved well, light pooled on its floor
    property bool asWell: false
    property real poolA: 0.45
    // asField: a box you type in: the same well with a rim that wakes; `edgeInk` is its focus / error / chosen line
    property bool asField: false
    property color edgeInk: "transparent"
    property int edgeInkW: 1
    // asRow: a list row. Nothing at rest; hover = the lavender wash and the rim (HoverWash); chosen = the rim
    // and `rowLit` of the light, so the small print on the row still reads
    property bool asRow: false
    property bool rowMarker: true           // the chosen row's thin ice marker on its left edge
    property real rowLit: 0.50
    property bool _woke: false
    onHotChanged: if (f.hot) f._woke = true
    onOnChanged: if (f.on) f._woke = true
    Component.onCompleted: {
        if (f.hot || f.on) f._woke = true;
        if (f._onScreen) f._made = true;
    }
    // ONE loader holds whichever face is worn
    Loader {
        anchors.fill: parent
        active: f._made && (!Theme.rose || !f.asRow || f._woke)       // a rose row has nothing until it is first touched
        sourceComponent: !Theme.rose ? (f.plain ? plainFace : smoothFace) : f.asRow ? rowFace : f.asWell ? wellFace : (f.carved || f.asField) ? inputFace : plateFace
    }
    Loader {
        anchors.fill: parent
        active: Theme.rose && f._made && f.edgeInk.a > 0 && !f.asRow
        sourceComponent: edgeFace
    }
    Component { id: smoothFace
        SmoothRect { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
    Component { id: plainFace
        Rectangle { radius: f.radius; color: f.color; border.width: f.border.width; border.color: f.border.color } }
    Component { id: wellFace
        RoseWell { radius: f.roseRadius; poolA: f.poolA } }
    // Midnight Ink: a list / menu row is a tile row: hover brightens it to matteControlHover (no rim, no glow); the chosen row is
    // the same brighter tile with a thin ice marker on its left edge
    Component { id: rowFace
        Item {
            Rectangle { anchors.fill: parent; radius: f.roseRadius; antialiasing: true
                color: Theme.matteControlHover
                opacity: f.on ? 1 : (f.hot ? (f.pressed ? 0.7 : 1) : 0)
                Behavior on opacity { NumberAnimation { duration: Theme.durHover } } }
            Rectangle { visible: f.on && f.rowMarker; x: 0; y: Math.min(8, parent.height / 4); width: 2; height: parent.height - 2 * y; radius: 1; color: Theme.accentIceDim }
        } }
    // Midnight Ink: what you type in or toggle is a small matte well; the caret / hover wakes its quiet ice edge
    // polish-1207 P1: a field / carved control is CONTROL-sized, so it takes the mock's `--hairStrong` edge
    // (`.field`, `.cb`, `.radio`); the big data wells keep `--hair`. Before this a Filter box read as empty space.
    Component { id: inputFace
        MatteWell { radius: f.roseRadius; grain: false; strong: true; ringed: f.hot && !f.asField; focused: f.asField && f.hot } }
    Component { id: plateFace
        RimLight {
            radius: f.roseRadius
            on: f.on; hot: f.hot; pressed: f.pressed; still: f.still; heat: f.heat
            small: f.small || f.asField; well: f.carved || f.asField; body: f.inkBody; ignite: f.ignite; spill: f.asField ? 0 : f.spillA
            rimRest: f.rimRest; litHover: f.asField ? 0 : f.litHover; rimFloor: f.asField ? 0.34 : f.rimFloor
        } }
    Component { id: edgeFace
        SmoothRect { radius: f.roseRadius; color: "transparent"; border.width: f.edgeInkW; border.color: f.edgeInk } }
}
