// Nyxus Suxyn - BarFiveLayer: the bar body as EXACTLY the glass the desktop Clock widget wears (r3, 2026-12-06).
// Every layer, component, parameter and token below is Clock.qml:297-395 (69d8ca9), nothing added, nothing dropped, same Theme.r3
// radii on all four corners. The one structural fact: Clock draws these as children of ONE Pane over its text; the bar has to
// put its living paint (Swirl) between the glass body and the glass front face, so the same layers are split in two Items,
// with identical geometry (front: false = Pane, SkyBehind, swell; front: true = GlassEdge, ReactiveEdge, MirrorEdge, seam).
// Used only when `bar_five_layer` = "on" (BarSeam.qml); then GlassBody's body/veil/gloss and Bar.qml's own GlassEdge are not drawn.
import QtQuick

Item {
    id: fl
    property bool front: false
    property real paneScreenY: 0
    property int screenW: 1920
    property int screenH: 1080

    Pane {
        id: pane
        visible: !fl.front
        anchors.fill: parent
        elevation: 2
        bloomAtRest: false
        fill: Theme.panelMid
        radiusTL: Theme.r3
        radiusTR: Theme.r3
        radiusBL: Theme.r3
        radiusBR: Theme.r3

        SkyBehind {
            z: -1
            anchors.fill: parent
            live: true
            paneScreenX: 0
            paneScreenY: fl.paneScreenY
            screenW: fl.screenW
            screenH: fl.screenH
            radius: Theme.r3
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.r3
            gradient: Gradient {
                GradientStop { position: 0.00; color: Theme.swellGroundTop }
                GradientStop { position: 0.50; color: Theme.swellGroundMid }
                GradientStop { position: 1.00; color: Theme.swellGroundFoot }
            }
        }
    }

    Item {
        visible: fl.front
        anchors.fill: parent

        GlassEdge {
            anchors.fill: parent
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBL: Theme.r3
            radiusBR: Theme.r3
            body: 0
            wash: 0
            edging: 0.85
        }
        ReactiveEdge {
            haloAtRest: false
            radiusTL: Theme.r3
            radiusTR: Theme.r3
            radiusBL: Theme.r3
            radiusBR: Theme.r3
        }
        MirrorEdge {
            radiusTL: Theme.r3; radiusTR: Theme.r3
            radiusBL: Theme.r3; radiusBR: Theme.r3
            depth: 10
            strength: 0.46
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            antialiasing: true
            border.width: 1
            border.color: Theme.soften(Theme.lookSeam, 0.45)
        }
    }
}
