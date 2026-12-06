// HoverWash — rows and tiles: a soft lit wash and a faint 1 px sheen fading in over Theme.durHover (120 ms);
// a press adds a slight dim. No jumps. Put it as the first child of a row/tile (anchors.fill) and bind
// `hovered` / `pressed` from the surface's HoverHandler / MouseArea. Never draws a second outline.
// ROSE (decision #97, PORT.md 3.6): a call site in the widget column / flyout sets `rose: Theme.rose`; the wash is
// then lavender (.085 top -> .035 foot) and the sheen becomes the rose rim at .62 (press: wash .55, rim .95).
// Everywhere else `rose` stays false and nothing changes.
pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: hw
    property real radius: Theme.r1
    property real radiusL: -1        // ROSE: the left corners when they differ (the flyout's avatar: round on its side)
    property bool hovered: false
    property bool pressed: false
    property bool rose: false

    property real _lit: hovered ? 1 : 0
    Behavior on _lit { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    property real _dim: pressed ? 1 : 0
    Behavior on _dim { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }

    SmoothRect {
        visible: !hw.rose
        anchors.fill: parent
        radius: hw.radius
        color: Theme.hoverWash
        opacity: hw._lit
    }
    // ROSE: the lavender wash and the rim (no sheen, no dim plate: the press is the wash .55 + rim .95)
    Loader {
        active: hw.rose
        anchors.fill: parent
        sourceComponent: Item {
            CutRectFine {
                visible: hw.radiusL < 0
                anchors.fill: parent; radius: hw.radius
                gradTop: Theme.soften(Theme.roseLavender, 0.085)
                gradMid: Theme.soften(Theme.roseLavender, 0.06)
                gradFoot: Theme.soften(Theme.roseLavender, 0.035)
                opacity: hw._lit * (1 - 0.45 * hw._dim)
            }
            Rectangle {
                visible: hw.radiusL >= 0
                anchors.fill: parent; antialiasing: true
                topLeftRadius: Math.max(0, hw.radiusL); bottomLeftRadius: topLeftRadius; topRightRadius: hw.radius; bottomRightRadius: hw.radius
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften(Theme.roseLavender, 0.085) }
                    GradientStop { position: 1; color: Theme.soften(Theme.roseLavender, 0.035) } }
                opacity: hw._lit * (1 - 0.45 * hw._dim)
            }
            RimLight {
                anchors.fill: parent; radius: hw.radius; radiusL: hw.radiusL
                body: false; spill: 0; ignite: false; still: true
                rimRest: 1
                opacity: hw._lit * (0.62 + 0.33 * hw._dim)
            }
        }
    }
    // sheen: a 1 px rule across the top, fading to nothing at both ends
    Rectangle {
        visible: !hw.rose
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
        visible: !hw.rose
        anchors.fill: parent
        radius: hw.radius
        color: Theme.pressDim
        opacity: hw._dim
    }
}
