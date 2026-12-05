// Nyxus Suxyn - the bar's OWN glass body (owner 2026-11-30: "someone faked it instead of it really being layered").
//
// WHY THIS EXISTS. The bar used to have no body of its own: BarSeam drew a dark floor and the living Swirl, and Bar.qml
// (a second window ABOVE it) tinted that with translucent shelf gradients. So the bar was two colours stacked across
// two windows, and with the paint off (or in the open-top "bar" mode, which hid the plate) nothing solid was left.
//
// NOW: ONE surface, in ONE window (the seam's - the same one that holds the paint and the glass tiles). Bottom to top:
//   1. body   - solid plum-black glass, its own colour, fully standing without any paint        (gloss: false)
//   2. paint  - the Swirl (BarSeam) drawn over it, in the same plum/teal palette
//   3. gloss  - the same glass again ABOVE the paint, so the swirl is seen THROUGH the glass     (gloss: true)
//   4. tiles  - BarInlay
// Content palette (never themed): Nyxus-Alien plum #AA50D0 / teal #20BBED / lavender #E69BF0.
import QtQuick

Item {
    id: body
    property bool gloss: false
    readonly property color deep: Theme.glassBodyDeep       // foot: the near-black plum of the widget cards
    readonly property color mid: Theme.glassBodyMid        // body
    readonly property color high: Theme.glassBodyHigh       // upper body, where the glass catches light

    // 1. the body
    Rectangle {
        visible: !body.gloss
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.00; color: Qt.rgba(body.high.r, body.high.g, body.high.b, 0.00) }
            GradientStop { position: 0.30; color: Qt.rgba(body.high.r, body.high.g, body.high.b, 0.80) }
            GradientStop { position: 0.62; color: Qt.rgba(body.mid.r, body.mid.g, body.mid.b, 0.96) }
            GradientStop { position: 1.00; color: Qt.rgba(body.deep.r, body.deep.g, body.deep.b, 1.00) }
        }
    }
    // the Alien palette carried through the body: teal left, plum right (quiet, so the paint owns the colour)
    Rectangle {
        visible: !body.gloss
        anchors.fill: parent
        // feathered top like the body gradient above: a flat tint is a hard line at the bar top
        // (measured 0 -> 10.6 in one row on black, bar-live-fix 2026-11-30); the bar has no ceiling.
        layer.enabled: visible
        layer.textureSize: Theme.texSize(width, height)
        layer.effect: EdgeDissolve { fadePx: body.height * 0.45 }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(0.125, 0.733, 0.929, 0.07) }
            GradientStop { position: 0.5; color: Qt.rgba(0.667, 0.314, 0.816, 0.05) }
            GradientStop { position: 1.0; color: Qt.rgba(0.667, 0.314, 0.816, 0.09) }
        }
    }

    // 3. the gloss, above the paint: a soft sheen band where glass reads as glass, and a foot light.
    Rectangle {
        visible: body.gloss
        anchors { left: parent.left; right: parent.right }
        y: Theme.px(parent.height * 0.14)
        height: Theme.px(parent.height * 0.42)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.90, 0.61, 0.94, 0.00) }
            GradientStop { position: 0.5; color: Qt.rgba(0.90, 0.61, 0.94, 0.075) }
            GradientStop { position: 1.0; color: Qt.rgba(0.90, 0.61, 0.94, 0.00) }
        }
    }
    Rectangle {
        visible: body.gloss
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Theme.px(parent.height * 0.30)
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.125, 0.733, 0.929, 0.00) }
            GradientStop { position: 1.0; color: Qt.rgba(0.125, 0.733, 0.929, 0.07) }
        }
    }
}
