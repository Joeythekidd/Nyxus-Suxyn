// RoseNow.qml - a ROSE hero floor's light (decision #97, PORT.md 3.4): the floor lit (2 px, the ramp squeezed so it ends
// copper at the tip, a violet glow) from the left edge up to `nowX`, and the bright 6 px point that is "now". Lay it over a
// hero well (anchors.fill). Static: it moves only when `nowX` changes (the clock once a minute, the weather per reading).
import QtQuick
import QtQuick.Effects

Item {
    id: n
    property real nowX: 0
    readonly property int litW: Math.max(0, Math.round(n.nowX))
    // the lit floor
    RectangularShadow { x: 0; y: n.height - 2; width: n.litW; height: 2; radius: 1; blur: 8; color: Theme.soften(Theme.roseViolet, 0.60)
        visible: n.litW > 0 }
    Rectangle {
        x: 0; y: n.height - 2; width: n.litW; height: 2; topRightRadius: 1; bottomRightRadius: 1
        visible: n.litW > 0
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: Theme.roseCobalt }
            GradientStop { position: 0.24; color: Theme.roseIndigo }
            GradientStop { position: 0.50; color: Theme.roseViolet }
            GradientStop { position: 0.76; color: Theme.rosePink }
            GradientStop { position: 1.00; color: Theme.copperGlow } }
    }
    // now: a white point with an ink ring and a copper glow (decision #99: copper marks what is now)
    RectangularShadow { x: n.litW - 3 - 2; y: n.height + 2 - 6 - 2; width: 10; height: 10; radius: 5; blur: 9; color: Theme.soften(Theme.copperGlow, 0.90) }
    Rectangle { x: n.litW - 4; y: n.height + 2 - 6 - 1; width: 8; height: 8; radius: 4; color: Theme.soften(Theme.roseInk, 0.60) }
    Rectangle { x: n.litW - 3; y: n.height + 2 - 6; width: 6; height: 6; radius: 3; color: Theme.roseWhite }
}
