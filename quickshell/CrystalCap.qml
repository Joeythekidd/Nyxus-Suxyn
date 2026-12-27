// CrystalCap.qml - the sapphire crystal for the SMALL controls (three-blacks-1211; owner 12-11 ~2:05 AM: "real clear glass,
// like the quartz/sapphire crystal on watches"). Switch knobs, slider thumbs and Raised buttons wear it; cards, tiles and rows
// do NOT (they stay the three blacks, for reading).
//
// The crystal has no fill colour: the black / plum glass under it shows straight through. What makes it read as a
// solid piece of glass is all edge and light:
//   the bevel   a 1 px rim, brightest top-left (the system's one light direction), fading to the bottom-right
//   the face    barely-there light at the top to a faint shade at the foot (its thickness)
//   the spec    one thin specular arc (round) or line (a plate) across the top
//   the foot    a faint inner shadow along the bottom edge
// ON: the crystal catches the cream light (#EDE3D1-based rim and a soft cream inside), never a colour. `hot` brightens the
// rim a little. Reduce transparency (Theme.reducedTransparency) makes it an opaque pearl (`solid`), as the knob was.
// Cheap: Rectangles + one Shape ring (no ShaderEffect, no layer), nothing animates per frame.
import QtQuick
import QtQuick.Shapes

Item {
    id: cc
    property real radius: Math.min(width, height) / 2
    property bool on: false
    property bool hot: false
    property bool pressed: false
    property bool solid: Theme.reducedTransparency
    property bool spec: true                       // the specular arc / line
    readonly property bool round: Math.abs(cc.width - cc.height) < 1 && cc.radius >= cc.width / 2 - 0.5
    readonly property real _r: Math.min(cc.radius, Math.min(cc.width, cc.height) / 2)

    // Reduce transparency: an opaque pearl knob (the pre-crystal look), rim kept
    Rectangle {
        visible: cc.solid
        anchors.fill: parent; radius: cc._r; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.crystalSolidTop }
            GradientStop { position: 1; color: Theme.crystalSolidFoot } }
    }
    // the clear face: light at the top, a shade at the foot; ON adds the cream caught inside
    Rectangle {
        visible: !cc.solid
        x: 1; y: 1; width: Math.max(0, cc.width - 2); height: Math.max(0, cc.height - 2)
        radius: Math.max(0, cc._r - 1); antialiasing: true
        gradient: Gradient {
            // 12-11 Gate 2: on a PLATE (a Raised button) the face's top light stays a breath, so the button stays black
            // (<= 17 sRGB); the rim and the spec line make it glass. Round knobs keep the full bead face.
            GradientStop { position: 0.0; color: cc.round ? (cc.on ? Theme.crystalOnFace : Theme.crystalFaceTop) : (cc.on ? Theme.crystalPlateOnFace : Theme.crystalPlateFace) }
            GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0) }
            GradientStop { position: 1.0; color: Theme.crystalFaceFoot } }
        opacity: cc.pressed ? 0.8 : 1
    }
    // the foot: a faint inner shadow along the bottom edge (thickness)
    Rectangle {
        visible: !cc.solid && cc.height >= 10
        x: Math.max(2, cc._r * 0.75); y: cc.height - 2.5; width: Math.max(0, cc.width - 2 * x); height: 1.5; radius: 1
        color: Theme.crystalFootLine
    }
    // the bevel: a 1 px ring, top-left bright to bottom-right faint (an even-odd ring, so the middle stays clear)
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: cc.width; y2: cc.height
                GradientStop { position: 0.0; color: cc.on ? Theme.crystalOnLit : Theme.crystalRimLit }
                GradientStop { position: 0.45; color: cc.on ? Theme.crystalOnMid : (cc.hot ? Theme.crystalRimLit : Theme.crystalRimMid) }
                GradientStop { position: 1.0; color: cc.on ? Theme.crystalOnFoot : (cc.hot ? Theme.crystalRimMid : Theme.crystalRimFoot) } }
            PathRectangle { x: 0; y: 0; width: cc.width; height: cc.height; radius: cc._r }
            PathRectangle { x: 1; y: 1; width: Math.max(0, cc.width - 2); height: Math.max(0, cc.height - 2); radius: Math.max(0, cc._r - 1) }
        }
    }
    // the specular: one thin arc across the top (round), or a 1 px line fading at both ends (a plate)
    Shape {
        visible: cc.spec && cc.round
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.crystalSpec; strokeWidth: 1; fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: cc.width / 2; centerY: cc.height / 2; radiusX: cc.width / 2 - 2.5; radiusY: cc.height / 2 - 2.5
                startAngle: 215; sweepAngle: 70 }
        }
    }
    Rectangle {
        visible: cc.spec && !cc.round
        x: Math.max(3, cc._r); y: 2; width: Math.max(0, cc.width - 2 * x); height: 1
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0) }
            GradientStop { position: 0.3; color: cc.on ? Theme.crystalOnMid : Theme.crystalSpec }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0) } }
        opacity: cc.hot || cc.on ? 0.85 : 0.55
    }
}
