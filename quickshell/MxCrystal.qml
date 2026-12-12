// MxCrystal.qml - THEME MASTER kit: clear crystal over a Deep well (the clock plate). The glass adds no fill and no
// fog; it shows only in how it handles light:
//   the bevel  a hairline along the top edge, brightest at its middle, gone before the corners
//   the glint  a faint warm catch in the top-left corner
//   the sweep  a slow band of light crossing the glass (`sweepT` 0..1 across; < 0 = parked, nothing drawn).
//              The CALLER drives sweepT (stepped, paused while hidden or locked, never under Reduce motion), so this
//              file owns no clock.
// Put it LAST in the well it covers and give it the well's radius. Reduce transparency: the bevel alone.
// One Shape + one Rectangle. No layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: cx
    property real radius: 8
    property real sweepT: -1
    property bool bare: Theme.reducedTransparency
    readonly property real _r: Math.max(0, Math.min(cx.radius, Math.min(cx.width, cx.height) / 2))
    // linear-gradient(115deg ...) on this box: the gradient line's direction and length, as CSS lays it
    readonly property real _dx: 0.9063
    readonly property real _dy: 0.4226
    readonly property real _len: cx._dx * cx.width + cx._dy * cx.height
    readonly property real _e: cx.sweepT <= 0 ? 0 : (cx.sweepT >= 1 ? 1 : (cx.sweepT < 0.5 ? 2 * cx.sweepT * cx.sweepT : 1 - 2 * (1 - cx.sweepT) * (1 - cx.sweepT)))
    readonly property real _shift: (-0.60 + 1.30 * cx._e) * cx.width
    // the top bevel
    Rectangle {
        x: Math.round(cx.width * 0.10); y: 0; width: Math.round(cx.width * 0.80); height: 1
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.mxA(Theme.mxBevel, 0) }
            GradientStop { position: 0.5; color: Theme.mxBevel }
            GradientStop { position: 1.0; color: Theme.mxA(Theme.mxBevel, 0) } }
    }
    Shape {
        visible: !cx.bare && cx.width > 8 && cx.height > 8
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        // the corner glint: radial-gradient(60px 26px at 0 0, .06, .03 at 45 %, transparent 70 %)
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: 0; centerY: 0; focalX: 0; focalY: 0; centerRadius: 1
                GradientStop { position: 0.0; color: Theme.mxGlintA }
                GradientStop { position: 0.45; color: Theme.mxGlintB }
                GradientStop { position: 0.70; color: Theme.mxA(Theme.mxGlintB, 0) }
                GradientStop { position: 1.0; color: Theme.mxA(Theme.mxGlintB, 0) } }
            fillTransform: PlanarTransform.fromAffineMatrix(60, 0, 0, 26, 0, 0)
            PathRectangle { x: 0; y: 0; width: Math.min(cx.width, 70); height: Math.min(cx.height, 40); topLeftRadius: cx._r }
        }
        // the sweep
        ShapePath {
            strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: cx.width / 2 - cx._dx * cx._len / 2 + cx._shift; y1: cx.height / 2 - cx._dy * cx._len / 2
                x2: cx.width / 2 + cx._dx * cx._len / 2 + cx._shift; y2: cx.height / 2 + cx._dy * cx._len / 2
                GradientStop { position: 0.0; color: Theme.mxA(Theme.mxSweepA, 0) }
                GradientStop { position: 0.30; color: Theme.mxA(Theme.mxSweepA, 0) }
                GradientStop { position: 0.41; color: Theme.mxA(Theme.mxSweepA, cx.sweepT >= 0 ? Theme.mxSweepA.a : 0) }
                GradientStop { position: 0.46; color: Theme.mxA(Theme.mxSweepB, cx.sweepT >= 0 ? Theme.mxSweepB.a : 0) }
                GradientStop { position: 0.52; color: Theme.mxA(Theme.mxSweepB, 0) }
                GradientStop { position: 1.0; color: Theme.mxA(Theme.mxSweepB, 0) } }
            PathRectangle { x: 0; y: 0; width: cx.width; height: cx.height; radius: cx._r }
        }
    }
}
