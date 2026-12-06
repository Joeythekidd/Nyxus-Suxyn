// RoseGroove.qml - the ROSE meter / slider groove (decision #97, PORT.md 3.3): a carved groove (ink .70, a shaded top
// line, a 1 px lavender floor) and the fill: the whole rose ramp across the FILL's own width (cobalt at its root, rose
// at its tip, however long it is), ending on a whole pixel, a 6 px white tip and (meters) a 16 px bloom at .60.
// `warm` = a heat reading (fans, temperatures): the copper ramp instead. A SLIDER's lit end is copper (decision #99: the
// lit end of a slider has always been copperGlow), so the light you hold is warm.
// Static: no animation clock. `fillW` is set by the caller (Math.round so it ends on a whole pixel).
import QtQuick
import QtQuick.Shapes

Item {
    id: g
    property real fillW: 0                  // px, whole
    property bool warm: false
    property bool slider: false             // a slider's groove: no bloom (the thumb is the light), fill radius 4
    property color tint: "transparent"      // a reading near or at its limit: the band's own colour (the meter's warning)
    readonly property bool tinted: g.tint.a > 0
    readonly property var stops: g.tinted ? [Theme.soften(g.tint, 0.55), Theme.soften(g.tint, 0.70), Theme.soften(g.tint, 0.85), g.tint, g.tint]
                               : g.warm ? [Theme.copperDeep, Theme.copper, Theme.copperGlow, Theme.copperGlow, Theme.copperGlow]
                                        : g.slider ? [Theme.roseCobalt, Theme.roseIndigo, Theme.roseViolet, Theme.rosePink, Theme.copperGlow]
                                                   : Theme.roseRamp
    // the groove
    SmoothRect { anchors.fill: parent; radius: height / 2; color: Theme.roseGroove }
    Rectangle { x: g.height / 2; y: 0; width: Math.max(0, g.width - g.height); height: 1; color: Theme.soften(Theme.roseInk, 0.9) }
    Rectangle { x: g.height / 2; y: g.height - 1; width: Math.max(0, g.width - g.height); height: 1; color: Theme.soften(Theme.roseLavender, 0.14) }
    // the fill: the ramp across its own width
    Rectangle {
        id: fill
        visible: g.fillW > 0
        x: g.slider ? 0 : 1; y: g.slider ? 0 : 1
        width: Math.max(0, Math.round(g.fillW) - (g.slider ? 0 : 2)); height: g.height - (g.slider ? 0 : 2)
        radius: g.slider ? height / 2 : Math.min(2, height / 2); antialiasing: true
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: g.stops[0] }
            GradientStop { position: g.warm ? 0.50 : 0.24; color: g.stops[1] }
            GradientStop { position: g.warm ? 1.00 : 0.50; color: g.stops[2] }
            GradientStop { position: 0.76; color: g.warm ? g.stops[2] : g.stops[3] }
            GradientStop { position: 1.00; color: g.stops[4] } }
        // the lit tip
        Rectangle { visible: fill.width >= 8; anchors.right: parent.right; width: 6; height: parent.height; radius: parent.radius
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.roseWhite, 0) }
                GradientStop { position: 1; color: Theme.soften(Theme.roseWhite, 0.82) } } }
    }
    // the bloom at the tip, in the tip's own colour (meters only)
    Shape {
        visible: !g.slider && g.fillW > 2
        x: fill.x + fill.width - 8; y: g.height / 2 - 8; width: 16; height: 16
        opacity: 0.60
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient { centerX: 8; centerY: 8; focalX: 8; focalY: 8; centerRadius: 8
                GradientStop { position: 0.0; color: g.stops[4] }
                GradientStop { position: 1.0; color: Theme.soften(g.stops[4], 0) } }
            PathRectangle { x: 0; y: 0; width: 16; height: 16; radius: 8 }
        }
    }
}
