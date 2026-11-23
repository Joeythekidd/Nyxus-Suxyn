// Nyxus Suxyn — a moon-phase disc (widget themes, 2026-11-20, Orrery).
// `phase` 0..1 through the synodic month (0 new, 0.5 full). The lit limb
// is one path: the bright half-circle closed by the terminator ellipse.
// Pure date math, recomputed when `phase` changes (once a day at most).
import QtQuick
import QtQuick.Shapes

Shape {
    id: moon
    property real cx: 0
    property real cy: 0
    property real r: 10
    property real phase: 0
    property color lit: FaceKit.l6
    property color dark: FaceKit.a(FaceKit.l4, 0.35)
    preferredRendererType: Shape.CurveRenderer

    readonly property real k: Math.cos(phase * 2 * Math.PI)
    readonly property real rx: Math.max(0.01, Math.abs(k) * r)
    readonly property int sweep: k > 0 ? 0 : 1
    readonly property string litPath: {
        var x = cx, y = cy, R = r;
        if (phase < 0.5)
            return "M " + x + " " + (y - R) + " A " + R + " " + R + " 0 0 1 " + x + " " + (y + R)
                 + " A " + rx + " " + R + " 0 0 " + sweep + " " + x + " " + (y - R) + " Z";
        return "M " + x + " " + (y + R) + " A " + R + " " + R + " 0 0 1 " + x + " " + (y - R)
             + " A " + rx + " " + R + " 0 0 " + sweep + " " + x + " " + (y + R) + " Z";
    }
    ShapePath {
        strokeColor: "transparent"
        fillColor: moon.dark
        PathAngleArc { centerX: moon.cx; centerY: moon.cy; radiusX: moon.r; radiusY: moon.r; startAngle: 0; sweepAngle: 360 }
    }
    ShapePath {
        strokeColor: "transparent"
        fillColor: moon.lit
        PathSvg { path: moon.litPath }
    }
}
