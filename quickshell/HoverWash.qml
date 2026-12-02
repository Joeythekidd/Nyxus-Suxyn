// HoverWash — rows and tiles: a soft lit wash and a faint 1 px sheen fading in over Theme.durHover (120 ms);
// a press adds a slight dim. No jumps. Put it as the first child of a row/tile (anchors.fill) and bind
// `hovered` / `pressed` from the surface's HoverHandler / MouseArea. Never draws a second outline.
import QtQuick

Item {
    id: hw
    property real radius: Theme.r1
    property bool hovered: false
    property bool pressed: false

    property real _lit: hovered ? 1 : 0
    Behavior on _lit { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    property real _dim: pressed ? 1 : 0
    Behavior on _dim { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }

    SmoothRect {
        anchors.fill: parent
        radius: hw.radius
        color: Theme.hoverWash
        opacity: hw._lit
    }
    // sheen: a 1 px rule across the top, fading to nothing at both ends
    Rectangle {
        x: hw.radius; y: 1
        width: Math.max(0, hw.width - 2 * hw.radius); height: 1
        opacity: hw._lit
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.soften(Theme.hoverSheen, 0) }
            GradientStop { position: 0.5; color: Theme.hoverSheen }
            GradientStop { position: 1.0; color: Theme.soften(Theme.hoverSheen, 0) }
        }
    }
    SmoothRect {
        anchors.fill: parent
        radius: hw.radius
        color: Theme.pressDim
        opacity: hw._dim
    }
}
