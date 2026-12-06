// FlatInset.qml: THE flat material (owner decision #96, 12-06). "Holds things = glass, sits inside = flat."
// Glass (StartSlab) is the shell; everything that SITS INSIDE it (icon chips, data wells, fields,
// buttons, switches, slider rails, segments, badges, small inner tiles) is this plate: the Start icon
// chip's plate (IconChip, decision #95): a CutRectFine Theme.plateTop/Mid/Foot gradient, a 1 px
// Theme.plateEdge border, a fine top-highlight rule, and a soft contact shadow. ONE implementation:
// IconChip's plate is a FlatInset.
//
//   FlatInset { anchors.fill: parent }                                     // a well / field / button face
//   FlatInset { anchors.fill: parent; radius: Theme.rFull; shadow: false } // a pill (no shadow at 8 px)
//
// States (bindings only, no animation clock, no per-frame work):
//   hot      the edge lights in `litColor`                         (IconChip's rule)
//   pressed  the plate dims a step (opacity Theme.aLogo)       (IconChip's rule)
//   checked  `tint` (default accent at aRim) over the plate; the edge lights in accent at aFocus
//   focused  the keyboard edge: copper at 0.9, Theme.focusW wide (what SetButton's face showed)
// `edge` (when its alpha > 0) replaces the computed edge colour; `edgeWidth` the width: for a control
// with its own special edge (invalid, armed) without a second background. `tint` paints over the
// plate inside its shape. `plate: false` draws only the shadow (art that carries its own plate).
import QtQuick
import QtQuick.Effects

Item {
    id: fi
    property int radius: Theme.rPlate        // the Start chip's radius; wide shapes pass their own (it is capped at half the short side)
    property color litColor: Qt.color(Theme.lookLayer[0])
    property bool hot: false
    property bool pressed: false
    property bool checked: false
    property bool focused: false
    property bool shadow: true
    property bool rule: true
    property bool plate: true
    property color tint: "transparent"       // painted over the plate; empty = none (checked supplies its own)
    property color edge: "transparent"       // an explicit edge colour; alpha 0 = computed from the states
    property int edgeWidth: 0                // 0 = the computed width (1 px; Theme.focusW on focus)

    readonly property color _tint: fi.tint.a > 0 ? fi.tint : fi.checked ? Theme.soften(Theme.accent, Theme.aRim) : "transparent"
    readonly property color _edge: fi.edge.a > 0 ? fi.edge
                                 : fi.focused ? Theme.soften(Theme.copper, 0.9)
                                 : fi.checked ? Theme.soften(Theme.accent, Theme.aFocus)
                                 : fi.hot ? Theme.soften(fi.litColor, Theme.aBorder)
                                 : Theme.plateEdge
    readonly property int _edgeW: fi.edgeWidth > 0 ? fi.edgeWidth : fi.focused ? Theme.focusW : 1

    // contact shadow: a soft pool under the plate, in the deepest ground
    RectangularShadow {
        visible: fi.shadow
        anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1
        width: fi.width; height: fi.height
        radius: Math.min(fi.radius, Math.min(fi.width, fi.height) / 2)
        blur: Theme.s2
        color: Theme.void_
    }
    Item {
        visible: fi.plate
        anchors.fill: parent
        opacity: fi.pressed ? Theme.aLogo : 1
        CutRectFine {
            id: body
            anchors.fill: parent; radius: fi.radius
            gradTop: Theme.plateTop; gradMid: Theme.plateMid; gradFoot: Theme.plateFoot
            borderWidth: fi._edgeW; borderColor: fi._edge
        }
        CutRectFine {
            visible: fi._tint.a > 0
            anchors.fill: parent; radius: fi.radius
            color: fi._tint
        }
        // the fine top highlight: a 1 px rule a hair inside the top edge, fading out at both ends
        Rectangle {
            visible: fi.rule && fi.height >= Theme.s6
            x: Theme.s4; y: Theme.s1; width: parent.width - 2 * Theme.s4; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(fi.litColor, 0) }
                GradientStop { position: 0.5; color: Theme.soften(fi.litColor, Theme.aFocus) }
                GradientStop { position: 1.0; color: Theme.soften(fi.litColor, 0) }
            }
        }
    }
}
