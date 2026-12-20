// FlatInset.qml: THE flat material (owner decision #96, 12-06). "Holds things = glass, sits inside = flat."
// Glass (StartSlab) is the shell; everything that SITS INSIDE it (icon chips, data wells, fields,
// buttons, switches, slider rails, segments, badges, small inner tiles) is this plate: the Start icon
// chip's plate (IconChip, decision #95): the NYXUS icon-set plate (Theme.chip*: ground, bloom, top arc, ring), and a soft contact shadow. ONE implementation:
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
import QtQuick.Shapes

Item {
    id: fi
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false
    property bool matte: false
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

    readonly property color _tint: fi.tint.a > 0 ? fi.tint : fi.checked ? Theme.soften((fi.mx ? Theme.accent : Theme.keepAccent), Theme.aRim) : "transparent"
    readonly property color _edge: fi.edge.a > 0 ? fi.edge
                                 : fi.focused ? Theme.soften((fi.mx ? Theme.weave : Theme.keepWeave), 0.9)
                                 : fi.checked ? Theme.soften((fi.mx ? Theme.accent : Theme.keepAccent), Theme.aFocus)
                                 : fi.hot ? Theme.soften(fi.litColor, Theme.aBorder)
                                 : (fi.matte ? Theme.chipMiRing : Theme.chipRing)
    readonly property int _edgeW: fi.edgeWidth > 0 ? fi.edgeWidth : fi.focused ? Theme.focusW : 1

    // contact shadow: a soft pool under the plate, in the deepest ground
    RectangularShadow {
        visible: fi.shadow
        anchors.centerIn: parent; anchors.verticalCenterOffset: Theme.s1
        width: fi.width; height: fi.height
        radius: Math.min(fi.radius, Math.min(fi.width, fi.height) / 2)
        blur: Theme.s2
        color: (fi.mx ? Theme.void_ : Theme.keepVoid_)
    }
    Item {
        visible: fi.plate
        anchors.fill: parent
        opacity: fi.pressed ? Theme.aLogo : 1
        // [barart-1206] the NYXUS icon-set plate (Theme.chip*): ground (diagonal in the art, here top-to-foot), the
        // edge ring, then (plates >= Theme.chipSmall high) the top bloom and the top arc line.
        CutRectFine {
            id: body
            anchors.fill: parent; radius: fi.radius
            gradTop: (fi.matte ? Theme.chipMiGroundTop : Theme.chipGroundTop)
            gradMid: Qt.tint((fi.matte ? Theme.chipMiGroundTop : Theme.chipGroundTop), Qt.rgba((fi.matte ? Theme.chipMiGroundFoot : Theme.chipGroundFoot).r, (fi.matte ? Theme.chipMiGroundFoot : Theme.chipGroundFoot).g, (fi.matte ? Theme.chipMiGroundFoot : Theme.chipGroundFoot).b, 0.5))
            gradFoot: (fi.matte ? Theme.chipMiGroundFoot : Theme.chipGroundFoot)
            borderWidth: fi._edgeW; borderColor: fi._edge
        }
        Shape {   // the top bloom: a static radial gradient, no per-frame work
            visible: fi.rule && fi.height >= Theme.chipSmall && fi.plate
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: fi.width * 0.5; centerY: fi.height * 0.16
                    focalX: centerX; focalY: centerY
                    centerRadius: Math.min(fi.width, fi.height) * 0.7
                    GradientStop { position: 0.0; color: (fi.matte ? Theme.chipMiBloom : Theme.chipBloom) }
                    GradientStop { position: 1.0; color: Theme.soften((fi.matte ? Theme.chipMiBloom : Theme.chipBloom), 0) }
                }
                PathRectangle { x: 0; y: 0; width: fi.width; height: fi.height; radius: Math.min(fi.radius, Math.min(fi.width, fi.height) / 2) }
            }
        }
        CutRectFine {
            visible: fi._tint.a > 0
            anchors.fill: parent; radius: fi.radius
            color: fi._tint
        }
        // the top arc line, as the art: inset and stroke scale with the plate (min 1 px); a wide control keeps it
        // as a line along its top edge, inset by the corner radius
        Rectangle {
            readonly property real k: Math.min(fi.width, fi.height)
            visible: fi.rule && fi.height >= Theme.chipSmall
            x: Math.max(Math.min(fi.width * Theme.chipArcInsetK, fi.radius), fi.radius * 0.5)
            y: Math.max(1, Math.round(fi.height * Theme.chipArcYK - height / 2))
            width: fi.width - 2 * x
            height: Math.max(1, Math.round(k * Theme.chipArcWK))
            radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: fi.hot ? fi.litColor : (fi.matte ? Theme.chipMiArcA : Theme.chipArcA) }
                GradientStop { position: 1.0; color: (fi.matte ? Theme.chipMiArcB : Theme.chipArcB) }
            }
        }
    }
}
