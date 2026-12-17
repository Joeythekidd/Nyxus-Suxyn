// CrystalCover.qml - the sapphire crystal laid OVER a black surface (crystal-over-1211; owner 12-11 ~2:40 AM: "they have
// to be black - and layer real glass over some of that stuff"). A watch: the black dial (Body or Raised) under its crystal.
// Put it LAST in the surface it covers (it draws over the content, as real glass does) and give it the surface's radius.
// Used sparingly: the Weather hero, its Right Now tiles, the hour that is now, the picked city, the Clock face, the
// chosen segment of a segmented control. Nowhere else.
//
// The crystal is fully clear - no fog, no tint, no gloss arc. It reads as glass only through the way it handles LIGHT:
//   the rim      LitRim: a polished 1 px edge that follows the one light (peak top-left, a hairline round the far
//                sides, a small counter-catch bottom-right). Lit, never outlined.
//   the bloom    the light that enters through the lit edge and dies inside the glass: a soft warm glow hugging the
//                top-left edge, gone within a few px, so the face stays black and text keeps its contrast
//   the bevel    a hair line just inside the rim: shade top-left, a faint light catch bottom-right (the glass's thickness)
//   the foot     the room's warm light reflected faintly along the very bottom edge (neutral-warm, never plum)
//   the glint    one tiny warm prismatic catch on the rim beside the lit corner (a cut edge's dispersion: copper,
//                amber, straw - the warm half of the spectrum only)
// ON (`on`): the rim catches the cream light all the way round and the bloom warms (selected / now).
// Reduce transparency: the rim alone. Static: nothing animates, so Reduce motion changes nothing.
// Cheap: three Shapes + three Rectangles, no layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: cv
    property real radius: 8
    property bool on: false
    property bool hot: false                   // the pointer is over the surface: the rim answers
    property real sweepDepth: 0.55             // how far down the bloom reaches (fraction of the height)
    property real sweepX: 0.22                 // where along the top edge the light enters (fraction of the width)
    property real rimGain: 1
    property bool rimOnly: Theme.reducedTransparency
    property bool sweepOn: true                // false = no bloom (rim, bevel, foot and glint only)
    // 12-11 THEME MASTER (opt-in; default false = unchanged): over an Mx surface the crystal keeps only what glass adds -
    // the faint bloom of light entering at the top-left and, when ON, the rim in the ONE light. At rest it draws no rim
    // (the Mx surface has its own lit edge) and no bevel / foot / prism lines.
    property bool mx: false
    visible: Theme.crystalCover
    readonly property real _r: Math.min(cv.radius, Math.min(cv.width, cv.height) / 2)
    // THEME MASTER: over an Mx surface the bloom is the kit's sheen (a surface never reads above ~sRGB 20); ON = a
    // breath of the ONE light. Both are zero under Reduce transparency.
    readonly property color _bloom: cv.mx ? (cv.on ? Theme.mxA(Theme.mxL, Theme.mxSheen * 2.4) : Theme.mxA(Theme.mxWarm, Theme.mxSheen * 1.6))
                                          : cv.on ? Theme.coverBloomOn : Theme.coverBloom
    readonly property real _bx: Math.max(30, Math.min(230, cv.width * 0.62))     // the bloom's reach along the edge ...
    readonly property real _by: Math.max(10, Math.min(34, cv.height * cv.sweepDepth))   // ... and into the glass
    function _a(c, f) { return Qt.rgba(c.r, c.g, c.b, c.a * f); }

    // the bloom: light entering through the lit edge. An ellipse hung on the top edge (centre at `sweepX`), clipped
    // to the crystal's shape; `sweepDepth` is how far down it reaches (fraction of the height)
    Shape {
        visible: cv.sweepOn && !cv.rimOnly && cv.width > 4 && cv.height > 4
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: 0; centerY: 0; focalX: 0; focalY: 0; centerRadius: 1
                GradientStop { position: 0.0; color: cv._bloom }
                GradientStop { position: 0.16; color: cv._a(cv._bloom, 0.56) }
                GradientStop { position: 0.40; color: cv._a(cv._bloom, 0.20) }
                GradientStop { position: 0.70; color: cv._a(cv._bloom, 0.05) }
                GradientStop { position: 1.0; color: cv._a(cv._bloom, 0) } }
            fillTransform: PlanarTransform.fromAffineMatrix(cv._bx, 0, 0, cv._by, cv.width * cv.sweepX, 0)
            PathRectangle { x: 1; y: 1; width: Math.max(0, cv.width - 2); height: Math.max(0, cv.height - 2); radius: Math.max(0, cv._r - 1) }
        }
    }
    // the light caught in the foot: one hair line just above the bottom rim, tapering out at both ends
    Loader { active: !cv.rimOnly && !cv.mx && cv.width > 2 * cv._r + 4; visible: active; x: cv._r; y: cv.height - 2; width: cv.width - 2 * cv._r; height: 1
        sourceComponent: Rectangle {
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: cv._a(Theme.coverFoot, 0) }
                GradientStop { position: 0.6; color: Theme.coverFoot }
                GradientStop { position: 1.0; color: cv._a(Theme.coverFoot, 0) } }
        } }
    // the rim: lit, all the way round
    LitRim { visible: !cv.mx || cv.on; anchors.fill: parent; radius: cv._r; on: cv.on; hot: cv.hot; gain: cv.rimGain; mx: cv.mx }
    // the bevel (the 1 px just inside the rim)
    Loader { active: !cv.rimOnly && !cv.mx; visible: active; anchors.fill: parent
        sourceComponent: Shape {
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillRule: ShapePath.OddEvenFill
                fillGradient: LinearGradient {
                    x1: 0; y1: 0; x2: cv.width; y2: cv.height
                    GradientStop { position: 0.0; color: Theme.coverBevelDark }
                    GradientStop { position: 0.5; color: "transparent" }
                    GradientStop { position: 1.0; color: Theme.coverBevelLit } }
                PathRectangle { x: 1; y: 1; width: Math.max(0, cv.width - 2); height: Math.max(0, cv.height - 2); radius: Math.max(0, cv._r - 1) }
                PathRectangle { x: 2; y: 2; width: Math.max(0, cv.width - 4); height: Math.max(0, cv.height - 4); radius: Math.max(0, cv._r - 2) }
            }
        } }
    // the dispersion glint: a short prismatic catch on the top rim near the lit corner, and a shorter one down the left
    Loader { active: !cv.rimOnly && !cv.mx && cv.width > 2 * cv._r + 40; visible: active; x: cv._r + 6; y: 0; width: Math.min(34, cv.width * 0.16); height: 1
        sourceComponent: Rectangle {
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: cv._a(Theme.coverPrismCopper, 0) }
                GradientStop { position: 0.3; color: Theme.coverPrismCopper }
                GradientStop { position: 0.6; color: Theme.coverPrismAmber }
                GradientStop { position: 0.85; color: Theme.coverPrismStraw }
                GradientStop { position: 1.0; color: cv._a(Theme.coverPrismStraw, 0) } }
        } }
    Loader { active: !cv.rimOnly && !cv.mx && cv.height > 2 * cv._r + 24; visible: active; x: 0; y: cv._r + 3; width: 1; height: Math.min(16, cv.height * 0.22)
        sourceComponent: Rectangle {
            gradient: Gradient {
                GradientStop { position: 0.0; color: cv._a(Theme.coverPrismCopper, 0) }
                GradientStop { position: 0.35; color: cv._a(Theme.coverPrismCopper, 0.7) }
                GradientStop { position: 0.7; color: cv._a(Theme.coverPrismAmber, 0.6) }
                GradientStop { position: 1.0; color: cv._a(Theme.coverPrismStraw, 0) } }
        } }
}
