// REACTOR · a ring of `n` slanted ticks plus its hairline, centred on 0,0 —
// the fan rotor rings round the core. Fixed path; rotate the whole thing.
import QtQuick
import QtQuick.Shapes
import "../.."

Shape {
    id: tk
    property real r: 114
    property int n: 30
    property real len: 7
    property color color: FaceKit.a(FaceKit.l5, 0.75)
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: tk.color
        strokeWidth: 1.6   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
        fillColor: "transparent"
        PathSvg {
            path: {
                var p = "";
                for (var i = 0; i < tk.n; i++) {
                    var a = i * 2 * Math.PI / tk.n;
                    p += "M " + (Math.cos(a) * (tk.r - tk.len)).toFixed(2) + " " + (Math.sin(a) * (tk.r - tk.len)).toFixed(2)
                       + " L " + (Math.cos(a + 0.05) * tk.r).toFixed(2) + " " + (Math.sin(a + 0.05) * tk.r).toFixed(2) + " ";
                }
                return p;
            }
        }
    }
    ShapePath {
        strokeColor: FaceKit.a(FaceKit.l4, 0.25)
        strokeWidth: 1
        fillColor: "transparent"
        PathAngleArc { centerX: 0; centerY: 0; radiusX: tk.r + 1.5; radiusY: tk.r + 1.5; startAngle: 0; sweepAngle: 360 }
    }
}
