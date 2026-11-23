// REACTOR · a fan rotor (the mockup's rotor()), centred on 0,0. A fixed path;
// the caller turns it with `rotation`.
import QtQuick
import QtQuick.Shapes
import "../.."

Shape {
    id: ro
    property real r: 12
    property int blades: 5
    property color color: FaceKit.l5
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: "transparent"
        fillColor: ro.color
        PathSvg {
            path: {
                var p = "", r = ro.r;
                for (var i = 0; i < ro.blades; i++) {
                    var a = (i + 1) * 2 * Math.PI / ro.blades, c = Math.cos(a), s = Math.sin(a);
                    function X(x, y) { return (x * c - y * s).toFixed(2); }
                    function Y(x, y) { return (x * s + y * c).toFixed(2); }
                    p += "M 0 0 Q " + X(r * 0.85, -r * 0.42) + " " + Y(r * 0.85, -r * 0.42)
                       + " " + X(r, r * 0.02) + " " + Y(r, r * 0.02)
                       + " Q " + X(r * 0.5, r * 0.22) + " " + Y(r * 0.5, r * 0.22) + " 0 0 Z ";
                }
                return p;
            }
        }
    }
    ShapePath {
        strokeColor: "transparent"
        fillColor: ro.color
        PathAngleArc { centerX: 0; centerY: 0; radiusX: ro.r * 0.18; radiusY: ro.r * 0.18; startAngle: 0; sweepAngle: 360 }
    }
}
