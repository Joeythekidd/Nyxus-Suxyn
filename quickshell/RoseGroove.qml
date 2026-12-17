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
    // 12-11 BLACK VALUES: the fill is a black construction (LitFill): a Raised band in this Deep channel, a lit edge, and
    // (a reading) the point of light at the value. `glow` scales that point's halo - the hook for a live reading.
    readonly property bool bv: Theme.blackValues && Theme.threeBlacks && Theme.rose && !g.mx
    // 12-11 THEME MASTER (opt-in; default false = unchanged): the reading as the Mx kit draws it - a Deep groove and the
    // ONE light running in it (ember when it runs hot or carries a warning tint). A slider keeps a bright tip to hold.
    property bool mx: false
    property bool mxTip: false               // (mx) a reading that ends in the bright tip, as the day-progress bar does
    property real glow: 1
    property bool rest: false               // a READING that shows its point of light at rest (dim, at the root) when it is at zero
    property bool heat: true                // a load warms with its value; false = a progress (time, a place in a range): cream always
    // 12-10: a READING (not a slider) ends in the colour of its own value - it warms as it rises (Theme.heatAt);
    // a slider is smoke into cream (the light you hold).
    readonly property real v: g.width > 0 ? Math.max(0, Math.min(1, g.fillW / g.width)) : 0
    readonly property var stops: Theme.mxBleed ? [Theme.mbA(0.30), Theme.mbA(0.50), Theme.mbA(0.70), Theme.mbA(0.88), Theme.mbW]     // 12-11 black from the glass: white fading up, never gold
                               : g.tinted ? [Theme.soften(g.tint, 0.55), Theme.soften(g.tint, 0.70), Theme.soften(g.tint, 0.85), g.tint, g.tint]
                               : (g.slider || !Theme.rose) ? Theme.roseRamp
                                   : [Theme.heatAt(0), Theme.heatAt(g.v * 0.25), Theme.heatAt(g.v * 0.5), Theme.heatAt(g.v * 0.75), Theme.heatAt(g.v)]
    // the groove.
    // polish-1207 P3: it was `Theme.roseGroove`, rgba(10,10,18,.8) — all but black. On a card that is itself nearly
    // black that is not a groove, it is nothing, and the fill starting at #244B51 meant a slider at 20 % and a slider
    // at 0 looked the same (fence polish-a, Settings > Sound "Voice volume", and Monitor's consumer bars). The mock's
    // `--trackOff` is the other way round: a LIGHT translucent track, cut by the dark inner shadow from its top edge
    // (which the next line already draws). Same recipe, visible reading.
    MxGroove {
        visible: g.mx
        x: 0; y: Math.round((g.height - height) / 2); width: g.width; height: Math.min(4, g.height)
        fillW: Math.round(g.fillW); tip: g.slider || g.mxTip
        hot: g.tinted || (g.heat && !g.slider && g.v >= Theme.mxHotAt)
    }
    Loader { active: !g.mx; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect { radius: height / 2; color: Theme.matteTrackOff } }
    // 12-09 (the owner "real, not fake"): carved - shade falls from the top edge into the channel, light returns at the floor
    Loader { active: !g.mx; visible: active; anchors.fill: parent
        sourceComponent: Rectangle { radius: height / 2; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.10) }
                GradientStop { position: 1.0; color: Qt.rgba(Theme.roseBlush.r, Theme.roseBlush.g, Theme.roseBlush.b, 0.05) } } } }
    Rectangle { visible: !g.mx; x: g.height / 2; y: 0; width: Math.max(0, g.width - g.height); height: 1; color: Theme.soften(Theme.roseInk, 0.9) }
    Rectangle { visible: !Theme.threeBlacks && !g.mx; x: g.height / 2; y: g.height - 1; width: Math.max(0, g.width - g.height); height: 1; color: Theme.soften(Theme.roseLavender, 0.14) }
    // 12-11 Gate 2 (three blacks): a recessed channel you can see on a black card - a hairline round its mouth, a lit floor lip
    Loader { active: Theme.threeBlacks && !g.mx; visible: active; anchors.fill: parent
        sourceComponent: SmoothRect { radius: height / 2; color: "transparent"; border.width: 1; border.color: Theme.tbGrooveRim } }
    Rectangle { visible: Theme.threeBlacks && !g.mx; x: g.height / 2; y: g.height - 1; width: Math.max(0, g.width - g.height); height: 1; color: Theme.tbGrooveLip }
    // the fill: the ramp across its own width
    Rectangle {
        id: fill
        visible: g.fillW > 0 && !g.bv && !g.mx
        x: g.slider ? 0 : 1; y: g.slider ? 0 : 1
        width: Math.max(0, Math.round(g.fillW) - (g.slider ? 0 : 2)); height: g.height - (g.slider ? 0 : 2)
        radius: g.slider ? height / 2 : Math.min(2, height / 2); antialiasing: true
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: g.stops[0] }
            GradientStop { position: 0.25; color: g.stops[1] }
            GradientStop { position: 0.50; color: g.stops[2] }
            GradientStop { position: 0.75; color: g.stops[3] }
            GradientStop { position: 1.00; color: g.stops[4] } }
        // polished metal: a specular streak along the top half, the underside in shade (one light, from above)
        Rectangle { anchors.fill: parent; radius: parent.radius; antialiasing: true
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(1, 0.97, 0.92, 0.42) }
                GradientStop { position: 0.32; color: Qt.rgba(1, 0.97, 0.92, 0.10) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.28) } } }
        // the lit tip
        Rectangle { visible: fill.width >= 8; anchors.right: parent.right; width: 6; height: parent.height; radius: parent.radius
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.roseWhite, 0) }
                GradientStop { position: 1; color: Theme.soften(Theme.roseWhite, 0.82) } } }
    }
    // the bloom at the tip, in the tip's own colour (meters only)
    Loader { active: !g.slider && g.fillW > 2 && !g.bv && !g.mx; visible: active; x: fill.x + fill.width - 8; y: g.height / 2 - 8; width: 16; height: 16
        sourceComponent: Shape {
            opacity: 0.60
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient { centerX: 8; centerY: 8; focalX: 8; focalY: 8; centerRadius: 8
                    GradientStop { position: 0.0; color: g.stops[4] }
                    GradientStop { position: 1.0; color: Theme.soften(g.stops[4], 0) } }
                PathRectangle { x: 0; y: 0; width: 16; height: 16; radius: 8 }
            }
        } }
    // BLACK VALUES: the same fill as a black construction. A reading's light takes the colour of its value (cream, copper
    // when it runs hot, ember at the limit; a warning's own colour at its limit); a slider's is the cream you hold.
    LitFill {
        visible: g.bv && g.fillW > 0
        x: fill.x; y: fill.y; width: fill.width; height: fill.height; radius: fill.radius
        tone: g.tinted ? g.tint : (g.slider || !g.heat ? Theme.bvLight : Theme.bvAt(g.v))
        cap: !g.slider; bloom: !g.slider; capOver: g.slider ? 0 : 1; glow: g.glow
        rootA: g.slider ? Theme.bvHeld : Theme.bvEdgeRoot
    }
    // a reading at zero is not an empty channel: its point of light rests at the root, dim, with no halo
    Rectangle {
        visible: g.bv && g.rest && !g.slider && fill.width < 2
        x: 2; y: 1; width: 2; height: Math.max(0, g.height - 2); radius: 1; antialiasing: true
        color: Theme.soften(g.tinted ? g.tint : Theme.bvLight, Theme.bvRest)
    }
}
