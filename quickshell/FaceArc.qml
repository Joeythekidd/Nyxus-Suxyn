// Nyxus Suxyn — a segmented ring (widget themes, 2026-11-20). Reactor's
// load / time / day rings and every other arc gauge in the faces.
//
// Angles are degrees, clockwise from 3 o'clock (the canvas convention the
// mockup is written in). `n` segments over `sweep`, lit up to `frac`
// (quantised to whole segments, as the mockup does); `n: 0` draws one
// continuous arc. The geometry only re-tessellates when the LIT COUNT
// changes, never per frame — a spinning ring rotates this whole item.
import QtQuick
import QtQuick.Shapes

Shape {
    id: arc
    property real cx: width / 2
    property real cy: height / 2
    property real r: 40
    property real lw: 6
    property real a0: -90
    property real sweep: 360
    property int n: 0
    property real frac: 0
    property real gapDeg: 1.2
    property color on: FaceKit.l5
    property color off: FaceKit.a(FaceKit.l4, 0.16)
    // > 0 lays a soft halo under the lit run (stands in for shadowBlur).
    property real glow: 0
    property int capStyle: ShapePath.FlatCap

    readonly property int lit: n > 0 ? Math.max(0, Math.min(n, Math.floor(frac * n + 0.5)))
                                     : 0
    readonly property real litSweep: n > 0 ? sweep * lit / n
                                           : sweep * Math.max(0, Math.min(1, frac))
    readonly property real segLen: n > 0 ? r * (sweep / n) * Math.PI / 180 : 0
    readonly property real gapLen: r * gapDeg * Math.PI / 180
    readonly property var dash: n > 0 ? [Math.max(0.01, (segLen - gapLen) / lw), gapLen / lw] : [1, 0]

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeColor: arc.off
        strokeWidth: arc.lw
        fillColor: "transparent"
        capStyle: arc.capStyle
        strokeStyle: arc.n > 0 ? ShapePath.DashLine : ShapePath.SolidLine
        dashPattern: arc.dash
        dashOffset: arc.n > 0 ? -(arc.gapLen / 2) / arc.lw : 0
        PathAngleArc {
            centerX: arc.cx; centerY: arc.cy
            radiusX: arc.r; radiusY: arc.r
            startAngle: arc.a0; sweepAngle: arc.sweep
        }
    }
    ShapePath {
        strokeColor: arc.glow > 0 && arc.litSweep > 0 ? FaceKit.a(arc.on, arc.glow) : "transparent"
        strokeWidth: arc.lw + 6
        fillColor: "transparent"
        capStyle: ShapePath.FlatCap
        PathAngleArc {
            centerX: arc.cx; centerY: arc.cy
            radiusX: arc.r; radiusY: arc.r
            startAngle: arc.a0; sweepAngle: Math.max(0.001, arc.litSweep)
        }
    }
    ShapePath {
        strokeColor: arc.litSweep > 0 ? arc.on : "transparent"
        strokeWidth: arc.lw
        fillColor: "transparent"
        capStyle: arc.capStyle
        strokeStyle: arc.n > 0 ? ShapePath.DashLine : ShapePath.SolidLine
        dashPattern: arc.dash
        dashOffset: arc.n > 0 ? -(arc.gapLen / 2) / arc.lw : 0
        PathAngleArc {
            centerX: arc.cx; centerY: arc.cy
            radiusX: arc.r; radiusY: arc.r
            startAngle: arc.a0; sweepAngle: Math.max(0.001, arc.litSweep)
        }
    }
}
