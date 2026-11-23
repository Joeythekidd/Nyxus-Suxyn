// ENGINEERING DECK · a chamfered box (mockup chamfer(): c1 on the top-left
// and bottom-right corners, c2 on the other two). Geometry is fixed per
// size; only its colours follow values.
import QtQuick
import QtQuick.Shapes

Shape {
    id: ch
    property real c1: 4
    property real c2: 0
    property color fill: "transparent"
    property color stroke: "transparent"
    property real strokeW: 1
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        fillColor: ch.fill
        strokeColor: ch.stroke
        strokeWidth: ch.strokeW
        joinStyle: ShapePath.MiterJoin
        startX: ch.c1; startY: 0
        PathLine { x: ch.width - ch.c2; y: 0 }
        PathLine { x: ch.width; y: ch.c2 }
        PathLine { x: ch.width; y: ch.height - ch.c1 }
        PathLine { x: ch.width - ch.c1; y: ch.height }
        PathLine { x: ch.c2; y: ch.height }
        PathLine { x: 0; y: ch.height - ch.c2 }
        PathLine { x: 0; y: ch.c1 }
        PathLine { x: ch.c1; y: 0 }
    }
}
