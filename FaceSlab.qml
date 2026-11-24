// Nyxus Suxyn — the ground of a themed widget card (widget themes,
// 2026-11-20). The mockup's slab(): a near-opaque plate from the elevated
// ground to the surface ground, a seam rim, and a pale crown hairline.
// `r` rounds the corners; `cut` > 0 chamfers them instead (Engineering
// Deck): `cut` on the top-left / bottom-right, 5 px on the other two.
import QtQuick
import QtQuick.Shapes

Item {
    id: slab
    property real r: 8
    property real cut: 0
    anchors.fill: parent

    readonly property color topC: FaceKit.a(FaceKit.elev, 0.94)
    readonly property color footC: FaceKit.a(FaceKit.surface, 0.96)
    readonly property color rimC: FaceKit.a(FaceKit.seam, FaceKit.magma ? 0.95 : 0.7)

    Rectangle {
        visible: slab.cut <= 0
        anchors.fill: parent
        anchors.margins: 0.5
        radius: slab.r
        border.width: 1
        border.color: slab.rimC
        gradient: Gradient {
            GradientStop { position: 0.0; color: slab.topC }
            GradientStop { position: 1.0; color: slab.footC }
        }
    }
    Shape {
        visible: slab.cut > 0
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            readonly property real x0: 0.5
            readonly property real y0: 0.5
            readonly property real w: slab.width - 1
            readonly property real h: slab.height - 1
            readonly property real c1: slab.cut
            readonly property real c2: 5
            strokeColor: slab.rimC
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: slab.height
                GradientStop { position: 0.0; color: slab.topC }
                GradientStop { position: 1.0; color: slab.footC }
            }
            startX: x0 + c1; startY: y0
            PathLine { x: slab.width - 0.5 - 5; y: 0.5 }
            PathLine { x: slab.width - 0.5; y: 0.5 + 5 }
            PathLine { x: slab.width - 0.5; y: slab.height - 0.5 - slab.cut }
            PathLine { x: slab.width - 0.5 - slab.cut; y: slab.height - 0.5 }
            PathLine { x: 0.5 + 5; y: slab.height - 0.5 }
            PathLine { x: 0.5; y: slab.height - 0.5 - 5 }
            PathLine { x: 0.5; y: 0.5 + slab.cut }
            PathLine { x: 0.5 + slab.cut; y: 0.5 }
        }
    }
    // The crown: one pale hairline, faded at both ends.
    Rectangle {
        x: 14; y: 0.5
        width: Math.max(0, parent.width - 28)
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: FaceKit.a(FaceKit.l5, 0) }
            GradientStop { position: 0.5; color: FaceKit.a(FaceKit.l5, 0.6) }
            GradientStop { position: 1.0; color: FaceKit.a(FaceKit.l5, 0) }
        }
    }
}
