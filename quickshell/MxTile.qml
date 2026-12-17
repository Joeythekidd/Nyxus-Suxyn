// MxTile.qml - THEME MASTER kit: BODY, the middle black (a card or tile sitting on the glass).
// A black lit softly from the top:
//   the fill    a top-lit gradient (Theme.mxBodyTop -> mxBodyBot)
//   the sheen   a faint warm radial from above the top edge (it lifts the top centre a few levels; never past ~sRGB 21)
//   the rim     1 px, a GRADIENT: bright where it faces the light (the top), all but gone down the sides, a breath of
//               return light along the foot. Lit, never outlined.
//   the shadow  a soft fall below it + a contact shadow (MxShadow)
// `hot` = under the pointer / chosen: the rim answers (one step brighter all round). `lit` = the ONE light on the rim
// (a chosen thing: today, the picked city). Static: nothing animates. No layer, no shader.
// Reduce transparency: the sheen stands down (the fill, rim and shadow are opaque constructions already).
import QtQuick
import QtQuick.Shapes

Item {
    id: t
    property real radius: 10
    property bool shadow: true
    property bool sheen: true
    property bool hot: false
    property bool lit: false
    property real rimGain: 1
    property color fillTop: Theme.mxBodyTop
    property color fillBot: Theme.mxBodyBot
    default property alias content: inner.data
    readonly property real _r: Math.max(0, Math.min(t.radius, Math.min(t.width, t.height) / 2))
    readonly property color _ink: t.lit ? Theme.mxL : Theme.mxRimTop
    readonly property real _g: t.rimGain * (t.hot ? 1.55 : 1) * (t.lit ? 1.6 : 1)
    function _c(a) { return Qt.rgba(t._ink.r, t._ink.g, t._ink.b, Math.min(1, a * t._g)); }

    // 12-11 BLACK FROM THE GLASS (sw-apps-1211): the body tile is a pool (no rim, no sheen, no lit foot)
    readonly property bool bleed: Theme.mxBleed
    Loader { active: t.bleed; anchors.fill: parent
        sourceComponent: MbPool { kind: t.lit ? "deep" : "tile"; radius: Math.max(6, t._r); hover: t.hot; reading: false; wear: t.width >= 160 && t.height >= 64; feather: t.height < 72 ? Theme.mbRow : null } }
    Loader { active: !t.bleed && t.shadow && t.width > 4 && t.height > 4; visible: active
        sourceComponent: MxShadow { bw: t.width; bh: t.height; radius: t._r; kind: "tile" } }
    Loader { active: !t.bleed; visible: active; anchors.fill: parent
        sourceComponent: Rectangle {
            radius: t._r; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0; color: t.fillTop }
                GradientStop { position: 1; color: t.fillBot } }
        } }
    // the foot's inner shade (inset 0 -1px 0 rgba(0,0,0,.6)): the rim's return light sits on it
    Rectangle { visible: !t.bleed && t.width > 2 * t._r + 2; x: t._r; y: t.height - 1; width: t.width - 2 * t._r; height: 1; color: Theme.mxA(Theme.mxShade, 0.6) }
    Loader { active: !t.bleed && t.width > 4 && t.height > 4; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            // the sheen: radial-gradient(120% 55% at 50% -12%, warm, transparent 62%), inside the tile's own shape
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient {
                    centerX: 0; centerY: 0; focalX: 0; focalY: 0; centerRadius: 1
                    GradientStop { position: 0.0; color: Theme.mxA(Theme.mxWarm, t.sheen ? Theme.mxSheen : 0) }
                    GradientStop { position: 0.31; color: Theme.mxA(Theme.mxWarm, t.sheen ? Theme.mxSheen * 0.5 : 0) }
                    GradientStop { position: 0.62; color: Theme.mxA(Theme.mxWarm, 0) }
                    GradientStop { position: 1.0; color: Theme.mxA(Theme.mxWarm, 0) } }
                fillTransform: PlanarTransform.fromAffineMatrix(t.width * 1.2, 0, 0, Math.max(1, t.height * 0.55), t.width * 0.5, -t.height * 0.12)
                PathRectangle { x: 0; y: 0; width: t.width; height: t.height; radius: t._r }
            }
            // the rim
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: 0; y2: t.height
                    GradientStop { position: 0.0; color: t._c(Theme.mxRimTop.a) }
                    GradientStop { position: 0.55; color: t._c(Theme.mxRimMid.a) }
                    GradientStop { position: 1.0; color: t._c(Theme.mxRimBot.a) } }
                PathRectangle { x: 0; y: 0; width: t.width; height: t.height; radius: t._r }
                PathRectangle { x: 1; y: 1; width: Math.max(0, t.width - 2); height: Math.max(0, t.height - 2); radius: Math.max(0, t._r - 1) }
            }
        } }
    Item { id: inner; anchors.fill: parent }
}
