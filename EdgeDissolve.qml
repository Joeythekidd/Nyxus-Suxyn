// Nyxus Suxyn — layer.effect that dissolves a layer into what is behind it at its top edge.
//   Pane { layer.enabled: true; layer.effect: EdgeDissolve { fadePx: 34 } }
// A custom shader and not MultiEffect's mask: no second texture, no orientation to get wrong, exact px.
import QtQuick

ShaderEffect {
    property var source
    property real fadePx: 34
    property real uPx: fadePx
    property real uH: Math.max(1, height)
    fragmentShader: Qt.resolvedUrl("shaders/edge_dissolve.frag.qsb")
}
