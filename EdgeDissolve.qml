// Nyxus Suxyn — layer.effect that dissolves a layer into what is behind it at its top edge.
//   Pane { layer.enabled: true; layer.effect: EdgeDissolve { fadePx: 34 } }
// A custom shader and not MultiEffect's mask: no second texture, no orientation to get wrong, exact px.
import QtQuick

ShaderEffect {
    property var source
    property real fadePx: 34
    property real uPx: fadePx
    property real uH: Math.max(1, height)
    property real uW: Math.max(1, width)
    // optional soft hole: (x0, x1, yBottom, fade) in this item's own px; off unless holeOn
    property bool holeOn: false
    property vector4d hole: Qt.vector4d(0, 0, 0, 0)
    property vector4d uHole: hole
    property real uHoleOn: holeOn ? 1 : 0
    fragmentShader: Qt.resolvedUrl("shaders/edge_dissolve.frag.qsb")
}
