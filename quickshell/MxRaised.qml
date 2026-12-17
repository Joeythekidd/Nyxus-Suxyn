// MxRaised.qml - THEME MASTER kit: RAISED, the top black (a control: a chip, a key, a chosen segment).
// A short top-lit gradient, a brighter inset line along its top edge (the light catching its lip) and a small shadow
// under it. `hot` = under the pointer, `on` = chosen: the line brightens (on: it takes the ONE light).
// `round` = a disc. Static. No layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: k
    property real radius: 7
    property bool hot: false
    property bool on: false
    property bool pressed: false
    property bool shadow: true
    property color light: Theme.mxL              // the ON line's colour (ember for a warning)
    // 2a: the etched plate (SetEtch through RimLight) keeps its 45 degree cuts under the master; 0 = the rounded shape
    property real cutTL: 0
    property real cutBR: 0
    readonly property bool _cut: k.cutTL > 0 || k.cutBR > 0
    function _poly(d) {   // the cut outline inset by d px (a 45 degree cut moves 0.414 d along each edge)
        var w = k.width, h = k.height, a = Math.max(0, Math.min(k.cutTL, w / 2, h / 2)), b = Math.max(0, Math.min(k.cutBR, w / 2, h / 2));
        var ea = a > 0 ? a + 0.414 * d : d, eb = b > 0 ? b + 0.414 * d : d;
        return "M " + ea + " " + d + " L " + (w - d) + " " + d + " L " + (w - d) + " " + (h - eb) + " L " + (w - eb) + " " + (h - d)
             + " L " + d + " " + (h - d) + " L " + d + " " + ea + " Z";
    }
    default property alias content: inner.data
    readonly property real _r: Math.max(0, Math.min(k.radius, Math.min(k.width, k.height) / 2))
    // 12-11 BLACK FROM THE GLASS (sw-apps-1211): the raised key is a pool: it deepens and spreads under the pointer, the deepest when on
    readonly property bool bleed: Theme.mxBleed
    Loader { active: k.bleed; anchors.fill: parent; anchors.topMargin: k.pressed ? 1 : 0
        sourceComponent: MbPool { kind: k.on ? "deep" : "tile"; plain: k.width >= 120 && k.height >= 64 && !k.on; radius: Math.max(6, k._r); hover: k.hot; reading: false; wear: false; feather: Theme.mbRow } }
    readonly property color _line: k.on ? k.light : Theme.mxWarm
    readonly property real _la: k.on ? 0.55 : (k.hot ? Theme.mxRaisedLineHot : Theme.mxRaisedLine)
    Loader { active: !k.bleed && k.shadow && !k.pressed && k.width > 4 && k.height > 4; visible: active
        sourceComponent: MxShadow { bw: k.width; bh: k.height; radius: k._r; kind: "raised"; cutTL: k.cutTL; cutBR: k.cutBR } }
    Loader { active: !k._cut && !k.bleed; visible: active; anchors.fill: parent
        sourceComponent: Rectangle {
            radius: k._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0; color: (k.hot || k.on) && !k.pressed ? Theme.mxRaisedHotTop : Theme.mxRaisedTop }
                GradientStop { position: 1; color: (k.hot || k.on) && !k.pressed ? Theme.mxRaisedHotBot : Theme.mxRaisedBot } }
        } }
    // the etched plate: the same top-lit fill and lit lip, in the cut outline
    Loader { active: !k.bleed && k._cut && k.width > 4 && k.height > 4; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: k.height
                    GradientStop { position: 0; color: (k.hot || k.on) && !k.pressed ? Theme.mxRaisedHotTop : Theme.mxRaisedTop }
                    GradientStop { position: 1; color: (k.hot || k.on) && !k.pressed ? Theme.mxRaisedHotBot : Theme.mxRaisedBot } }
                PathSvg { path: k._poly(0) }
            }
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: Math.max(2, Math.min(k.height, k.cutTL + 3))
                    GradientStop { position: 0.0; color: Theme.mxA(k._line, k._la) }
                    GradientStop { position: 1.0; color: Theme.mxA(k._line, k.on ? 0.16 : 0) } }
                PathSvg { path: k._poly(0) + " " + k._poly(1) }
            }
        } }
    // inset 0 1px 0: the lit lip, following the top edge round both corners and dying down the sides
    Loader { active: !k.bleed && !k._cut && k.width > 4 && k.height > 4; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: Math.max(2, Math.min(k.height, k._r + 3))
                    GradientStop { position: 0.0; color: Theme.mxA(k._line, k._la) }
                    GradientStop { position: 1.0; color: Theme.mxA(k._line, k.on ? 0.16 : 0) } }
                PathRectangle { x: 0; y: 0; width: k.width; height: k.height; radius: k._r }
                PathRectangle { x: 1; y: 1; width: Math.max(0, k.width - 2); height: Math.max(0, k.height - 2); radius: Math.max(0, k._r - 1) }
            }
        } }
    Item { id: inner; anchors.fill: parent }
}
