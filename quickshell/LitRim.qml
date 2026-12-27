// LitRim.qml - THE EDGE OF THE KIT (crystal-over-1211): a 1 px rim that is LIT, not outlined.
// A uniform outline on black reads as a wireframe box. A real polished edge under one light (top-left, the system's
// only light) is bright where it faces the light and falls away where it does not, with a small counter-catch at the
// far corner. This draws exactly that: one even-odd ring filled with a conical gradient whose stops sit ON the four
// corners, so the brightness follows the edge's NORMAL (top / left / bottom / right), whatever the shape's aspect:
//   top-left corner   the peak (the light itself)
//   top edge          falls from the peak to about a fifth at the far end
//   left edge         falls to a sixth at the foot
//   bottom, right     a bare hairline (the edge is still there, all the way round)
//   bottom-right      a small counter-catch (light leaving through the far bevel)
// `on`    = the cream light, and a floor all the way round, so a chosen thing is unmistakable from every side.
// `hot`   = the pointer is over it: one step brighter.
// `inset` = a RECESS (a tray, a sub-dial, a track): the light lands on the far lip, so the profile turns half a turn.
// `gain`  = scales the whole rim (a quiet tray .5, a loud key 1).
// Static: nothing animates here (callers animate `gain` / swap `on`). One Shape, one path, no layer, no shader of its own.
import QtQuick
import QtQuick.Shapes

Item {
    id: lr
    property real radius: 8
    property bool on: false
    property bool hot: false
    property bool inset: false
    property real gain: 1
    property real weight: 1                       // the rim's width in px (1 everywhere; 1.5 on the Clock dial)
    // 12-11 THEME MASTER (opt-in; default false = unchanged): the rim is lit by the ONE light when ON (gold / cream), by
    // the room's warm white at rest
    property bool mx: false
    property color ink: lr.mx ? (lr.on ? Theme.mxA(Theme.mxL, lr.hot ? 1 : 0.92) : Theme.mxA(Theme.mxWarm, lr.hot ? 0.50 : 0.30))
                              : lr.on ? (lr.hot ? Theme.keepLitRimOnHot : Theme.keepLitRimOn) : (lr.hot ? Theme.litRimHot : Theme.litRim)
    readonly property real _r: Math.min(lr.radius, Math.min(lr.width, lr.height) / 2)
    // the corner angle seen from the centre, as a fraction of a full turn
    readonly property real _a: Math.atan2(Math.max(1, lr.height), Math.max(1, lr.width)) / (2 * Math.PI)
    readonly property real _t1: 2 * lr._a                 // top-left -> bottom-left (the left edge)
    readonly property real _t3: 0.5 + 2 * lr._a           // bottom-right -> top-right (the right edge)
    // the profile, as fractions of the peak: [top-left, left, bottom-left, bottom, bottom-right, right, top-right, top, top near the light]
    readonly property var _p: lr.on ? [1.0, 0.72, 0.50, 0.44, 0.62, 0.46, 0.52, 0.72, 0.92]
                                    : [1.0, 0.46, 0.16, 0.10, 0.30, 0.12, 0.20, 0.44, 0.80]
    function _c(f) { return Qt.rgba(lr.ink.r, lr.ink.g, lr.ink.b, Math.min(1, lr.ink.a * f * lr.gain)); }

    Loader { active: lr.width > 2 && lr.height > 2 && !(lr.mx && Theme.mxBleed); visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: ConicalGradient {
                    centerX: lr.width / 2; centerY: lr.height / 2
                    // turn 0 = the lit corner; the turn runs anticlockwise: left edge, foot, right edge, top edge
                    angle: (lr.inset ? 360 : 180) - lr._a * 360
                    GradientStop { position: 0.0; color: lr._c(lr._p[0]) }
                    GradientStop { position: lr._t1 * 0.55; color: lr._c(lr._p[1]) }
                    GradientStop { position: lr._t1; color: lr._c(lr._p[2]) }
                    GradientStop { position: (lr._t1 + 0.5) / 2; color: lr._c(lr._p[3]) }
                    GradientStop { position: 0.5; color: lr._c(lr._p[4]) }
                    GradientStop { position: (0.5 + lr._t3) / 2; color: lr._c(lr._p[5]) }
                    GradientStop { position: lr._t3; color: lr._c(lr._p[6]) }
                    GradientStop { position: lr._t3 + (1 - lr._t3) * 0.5; color: lr._c(lr._p[7]) }
                    GradientStop { position: lr._t3 + (1 - lr._t3) * 0.86; color: lr._c(lr._p[8]) }
                    GradientStop { position: 1.0; color: lr._c(lr._p[0]) }
                }
                PathRectangle { x: 0; y: 0; width: lr.width; height: lr.height; radius: lr._r }
                PathRectangle { x: lr.weight; y: lr.weight; width: Math.max(0, lr.width - 2 * lr.weight); height: Math.max(0, lr.height - 2 * lr.weight)
                    radius: Math.max(0, lr._r - lr.weight) }
            }
        } }
}
