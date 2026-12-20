// MxGroove.qml - THEME MASTER kit: a READING as a bar. A Deep groove (sunken, a lit lip under it) and the ONE light
// running in it: the fill is the light itself (deep end at its root, full at the value) in its own soft glow.
//   `value`  0..1 (the caller eases it; nothing animates in here)      `fillW` px, when the caller knows it
//   `hot`    the reading runs hot: ember instead of the light
//   `tip`    the round bright tip at the value (the day's progress): core, ring and a glow; `breath` 0..1 swells it
//   `ticks`  marks across the groove (fractions 0..1): sunrise and sunset on the day bar
// The glow is three pieces that share one profile (a strip and two half-rounds), so it is even along the fill and
// round at both ends. No layer, no shader.
import QtQuick
import QtQuick.Shapes

Item {
    id: g
    property real value: 0
    property real fillW: -1
    property bool hot: false
    property bool tip: false
    property real breath: 0
    property var ticks: []
    // 12-11 BLACK FROM THE GLASS: an Onyx groove with no lip, white fading up to solid at the reading, no glow; hot = full white
    readonly property bool bleed: Theme.mxBleed
    property color tone: g.bleed ? Theme.mbW : g.hot ? Theme.mxEmber : Theme.mxL
    property color tone2: g.bleed ? Theme.mbA(g.hot ? 1 : Theme.mbBarFade[0]) : g.hot ? Theme.mxEmber2 : Theme.mxL2
    height: 4
    readonly property real _v: Math.max(0, Math.min(1, g.value))
    readonly property real fw: g.fillW >= 0 ? Math.max(0, Math.min(g.width, g.fillW)) : (g._v > 0 ? Math.max(g.height, Math.round(g.width * g._v)) : 0)
    readonly property real _R: g.height / 2 + 8                 // the glow's reach from the fill's centre line
    readonly property real _pk: g.bleed ? 0 : Theme.mxGlowA * 0.34            // its peak (a thin bar under an 8 px blur)
    function _c(f) { return Qt.rgba(g.tone.r, g.tone.g, g.tone.b, Math.max(0, Math.min(1, g._pk * f))); }

    // the lit lip under the groove
    Rectangle { x: 0; y: 1; width: g.width; height: g.height; radius: g.height / 2; antialiasing: true; color: Theme.mxA(Theme.mxWarm, Theme.mxLip); visible: !g.bleed }
    Rectangle { anchors.fill: parent; radius: g.height / 2; antialiasing: true; color: g.bleed ? Theme.mbK0 : Theme.mxDeep }
    Rectangle { x: g.height / 2; y: 0; width: Math.max(0, g.width - g.height); height: 1; color: Theme.mxA(Theme.mxShade, 0.85); visible: !g.bleed }
    // the ticks (rgba(255,236,210,.14), 1 x 10)
    Repeater {
        model: g.ticks
        delegate: Rectangle {
            required property var modelData
            x: Math.round(g.width * Math.max(0, Math.min(1, Number(modelData)))); y: -3; width: 1; height: g.height + 6
            color: g.bleed ? Theme.mbTrk : Theme.mxA(Theme.mxWarm, 0.14)
        }
    }
    // the glow
    Item {
        visible: g.fw > 0 && g._pk > 0.004
        y: g.height / 2 - g._R; width: g.fw; height: 2 * g._R
        Rectangle {
            x: g.height / 2; width: Math.max(0, g.fw - g.height); height: parent.height
            gradient: Gradient {
                GradientStop { position: 0.0; color: g._c(0) }
                GradientStop { position: 0.15; color: g._c(0.12) }
                GradientStop { position: 0.30; color: g._c(0.45) }
                GradientStop { position: 0.5; color: g._c(1) }
                GradientStop { position: 0.70; color: g._c(0.45) }
                GradientStop { position: 0.85; color: g._c(0.12) }
                GradientStop { position: 1.0; color: g._c(0) } }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient { centerX: g.height / 2; centerY: g._R; focalX: centerX; focalY: centerY; centerRadius: g._R
                    GradientStop { position: 0.0; color: g._c(1) }
                    GradientStop { position: 0.40; color: g._c(0.45) }
                    GradientStop { position: 0.70; color: g._c(0.12) }
                    GradientStop { position: 1.0; color: g._c(0) } }
                PathRectangle { x: g.height / 2 - g._R; y: 0; width: g._R; height: 2 * g._R }
            }
            ShapePath {
                strokeColor: "transparent"
                fillGradient: RadialGradient { centerX: g.fw - g.height / 2; centerY: g._R; focalX: centerX; focalY: centerY; centerRadius: g._R
                    GradientStop { position: 0.0; color: g._c(1) }
                    GradientStop { position: 0.40; color: g._c(0.45) }
                    GradientStop { position: 0.70; color: g._c(0.12) }
                    GradientStop { position: 1.0; color: g._c(0) } }
                PathRectangle { x: g.fw - g.height / 2; y: 0; width: g._R; height: 2 * g._R }
            }
        }
    }
    // the fill: the light itself
    Rectangle {
        visible: g.fw > 0
        x: 0; y: 0; width: g.fw; height: g.height; radius: g.height / 2; antialiasing: true
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: g.tone2 }
            GradientStop { position: 1; color: g.tone } }
    }
    // the tip
    Item {
        visible: g.tip && g.fw > 0
        x: g.fw; y: g.height / 2
        Loader { active: !g.bleed; visible: active; x: -(13 + 5 * g.breath); y: x; width: 2 * (13 + 5 * g.breath); height: width
            sourceComponent: MxGlow { tone: g.tone; strength: 0.80 + 0.35 * g.breath } }
        Rectangle { x: -5.5; y: -5.5; width: 11; height: 11; radius: 5.5; antialiasing: true; color: g.bleed ? Theme.mbK0 : Theme.mxA(g.tone, 0.25 - 0.07 * g.breath) }
        Rectangle { x: -3.5; y: -3.5; width: 7; height: 7; radius: 3.5; antialiasing: true; color: g.hot ? Qt.lighter(g.tone, 1.5) : Theme.mxLcore }
    }
}
