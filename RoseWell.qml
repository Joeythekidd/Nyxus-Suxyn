// RoseWell.qml - the ROSE well: what holds data (decision #97, PORT.md 3.3). Carved: wellTop -> wellFoot, an inset
// shade along the top, a 1 px inner ring (lavender .085), a pool of light on the floor and a 1 px floor line
// (cobalt .62 -> violet .40 -> rose .62). `water` (the weather banner): azure line and pool. `nowX` >= 0 adds the hero
// glow under "now" (the clock / weather floor). Static: no animation clock, no per-frame work.
import QtQuick
import QtQuick.Shapes

Item {
    id: w
    property int radius: Theme.rIn
    property bool water: false
    property bool floorLine: true
    property bool pool: true
    property real poolA: 1                  // the pool's strength (hero wells carry a fainter wide pool + the now glow)
    property real nowX: -1                  // the hero's "now" glow centre (px), -1 = none
    property color ring: Theme.soften(w.water ? Theme.roseAzure : Theme.roseLavender, w.water ? 0.13 : 0.085)
    // body
    CutRectFine { anchors.fill: parent; radius: w.radius; gradTop: Theme.wellTop; gradMid: Qt.tint(Theme.wellTop, Theme.soften(Theme.wellFoot, 0.5)); gradFoot: Theme.wellFoot
        borderWidth: 1; borderColor: w.ring }
    // the pool: radial 72 % x 130 % at the floor's middle (water: 60 % x 140 % at 14 %)
    Shape {
        visible: w.pool
        anchors.fill: parent
        opacity: w.poolA
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: w.water ? w.width * 0.14 : w.width * 0.5; centerY: w.height
                focalX: centerX; focalY: centerY
                centerRadius: Math.max(w.width * (w.water ? 0.60 : 0.72), w.height * (w.water ? 1.40 : 1.30)) * 0.5 + Math.min(w.width, w.height) * 0.5
                GradientStop { position: 0.0; color: w.water ? Theme.roseWaterPool : Theme.rosePool }
                GradientStop { position: 1.0; color: Theme.soften(w.water ? Theme.roseAzure : Theme.rosePool, 0) }
            }
            PathRectangle { x: 0; y: 0; width: w.width; height: w.height; radius: w.radius }
        }
    }
    // the hero's now glow: 84 x 46 at now, on the floor (rgba(150,90,255,.44))
    Shape {
        visible: w.nowX >= 0
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: "transparent"
            fillGradient: RadialGradient { centerX: w.nowX; centerY: w.height; focalX: centerX; focalY: centerY; centerRadius: 64
                GradientStop { position: 0.0; color: Theme.roseNowGlow }
                GradientStop { position: 1.0; color: Theme.soften(Theme.roseNowGlow, 0) } }
            PathRectangle { x: 0; y: 0; width: w.width; height: w.height; radius: w.radius }
        }
    }
    // the inset shade: 0 1px 2px black .90 along the top
    Rectangle { x: w.radius; y: 1; width: Math.max(0, w.width - 2 * w.radius); height: 2
        gradient: Gradient { GradientStop { position: 0; color: Theme.soften(Theme.roseInk, 0.9) } GradientStop { position: 1; color: Theme.soften(Theme.roseInk, 0) } } }
    // the floor line
    Rectangle {
        visible: w.floorLine
        x: Math.round(w.radius * 0.6); y: w.height - 1; width: w.width - 2 * x; height: 1
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: w.water ? Theme.soften(Theme.roseAzure, 0.90) : Theme.soften(Theme.roseCobalt, 0.62) }
            GradientStop { position: 0.5; color: w.water ? Theme.soften(Theme.roseAzure, 0.54) : Theme.soften(Theme.roseViolet, 0.40) }
            GradientStop { position: 1.0; color: w.water ? Theme.soften(Theme.roseAzure, 0.18) : Theme.soften(Theme.rosePink, 0.62) } }
    }
}
