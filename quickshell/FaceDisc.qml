// Nyxus Suxyn — a radial-gradient disc (widget themes, 2026-11-20). Blooms,
// cores, coronas, sun glows. Three stops at 0 / `mid` / 1. The gradient is
// the GPU's; nothing here repaints per frame — pulse it with `opacity`.
import QtQuick
import QtQuick.Shapes

Shape {
    id: disc
    property real cx: 0
    property real cy: 0
    property real radius: 40
    property real fx: cx            // focal point (offset highlight)
    property real fy: cy
    property color c0: FaceKit.a(FaceKit.l0, 0.3)
    property color c1: FaceKit.a(FaceKit.l0, 0.1)
    property color c2: FaceKit.a(FaceKit.l0, 0)
    property real mid: 0.6
    property color stroke: "transparent"
    property real strokeW: 1
    // Draw only the stroke ring of radius `radius` (no fill) when true.
    x: 0; y: 0
    width: 1; height: 1
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: disc.stroke
        strokeWidth: disc.strokeW
        fillGradient: RadialGradient {
            centerX: disc.cx; centerY: disc.cy; centerRadius: disc.radius
            focalX: disc.fx; focalY: disc.fy; focalRadius: 0
            GradientStop { position: 0.0; color: disc.c0 }
            GradientStop { position: disc.mid; color: disc.c1 }
            GradientStop { position: 1.0; color: disc.c2 }
        }
        PathAngleArc {
            centerX: disc.cx; centerY: disc.cy
            radiusX: disc.radius; radiusY: disc.radius
            startAngle: 0; sweepAngle: 360
        }
    }
}
