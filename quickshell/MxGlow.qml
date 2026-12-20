// MxGlow.qml - THEME MASTER kit: the soft glow of the ONE light round a point (a tip, a lamp) or, stretched, behind a
// run of type. A radial that is all light at its centre and gone at its edge (a Gaussian's shape, so it reads as a
// blur, not a disc). `strength` scales it (a caller may breathe it); Theme.mxGlowA is the light's own glow (0 under
// Reduce transparency: the light alone). Static. One Shape, no layer, no shader.
import QtQuick
import QtQuick.Shapes

Shape {
    id: gw
    property color tone: Theme.mxL
    property real strength: 1
    property real peak: Theme.mxGlowA
    visible: gw.peak * gw.strength > 0.004 && width > 0 && height > 0
    preferredRendererType: Shape.CurveRenderer
    function _c(f) { return Qt.rgba(gw.tone.r, gw.tone.g, gw.tone.b, Math.max(0, Math.min(1, gw.peak * gw.strength * f))); }
    ShapePath {
        strokeColor: "transparent"
        fillGradient: RadialGradient {
            centerX: 0; centerY: 0; focalX: 0; focalY: 0; centerRadius: 1
            GradientStop { position: 0.0; color: gw._c(1) }
            GradientStop { position: 0.22; color: gw._c(0.78) }
            GradientStop { position: 0.45; color: gw._c(0.40) }
            GradientStop { position: 0.70; color: gw._c(0.12) }
            GradientStop { position: 1.0; color: gw._c(0) } }
        fillTransform: PlanarTransform.fromAffineMatrix(gw.width / 2, 0, 0, gw.height / 2, gw.width / 2, gw.height / 2)
        PathRectangle { x: 0; y: 0; width: gw.width; height: gw.height }
    }
}
