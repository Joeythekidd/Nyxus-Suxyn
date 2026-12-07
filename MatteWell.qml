pragma ComponentBehavior: Bound
// MatteWell.qml - the RECESSED material (Phase A, Joseph brief 3; visual reference: the "Midnight Ink" page, .well / .field).
// matteWell fill + a fine monochrome grain (Theme.matteGrainA, 2 to 3 %) + an inner shadow from the TOP (matteShadowInner)
// + a matteHairline edge. No outline, no glow. A well never moves. Grain and shadow are clipped to the rounded shape.
// `focused` = the thin ice ring (keyboard / typing focus only; the caller decides). `ringed` = a quiet ice-dim edge (an active pane).
// Put content inside (default slot) or put the well behind with anchors.fill. Use for content areas, inputs, grouped lists.
import QtQuick
import QtQuick.Effects

Item {
    id: w
    property real radius: Theme.rPlate
    property bool focused: false
    property bool ringed: false
    property bool grain: true
    // polish-1207 P1: a CONTROL-sized well (a switch track, a check box, a radio, a field, a seg track) wears the
    // mock's heavier `--hairStrong` edge; the big wells that hold data keep `--hair`. Default stays the big-well line
    // so every existing caller is unchanged.
    property bool strong: false
    default property alias content: inner.data

    Rectangle {                                    // the fill
        anchors.fill: parent
        radius: w.radius
        color: Theme.matteWell
        antialiasing: true
    }
    Item {                                         // grain + inner top shadow, clipped to the rounded shape
        id: tex
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        Image {
            visible: w.grain
            anchors.fill: parent
            source: Qt.resolvedUrl("textures/matte-grain.png")
            fillMode: Image.Tile; smooth: false; cache: true
            opacity: Theme.matteGrainA
        }
        Rectangle {                                // inset 0 2px 5px: a short fall from the top edge
            x: 0; y: 0; width: parent.width; height: 6
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.matteShadowInner }
                GradientStop { position: 0.35; color: Qt.rgba(Theme.matteShadowInner.r, Theme.matteShadowInner.g, Theme.matteShadowInner.b, Theme.matteShadowInner.a * 0.45) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0) }
            }
        }
    }
    Rectangle {                                    // the mask shape for the layer above
        id: mask
        anchors.fill: parent; radius: w.radius
        layer.enabled: true; visible: false
    }
    Rectangle {                                    // the hairline edge (inside the bounds, 1 px)
        anchors.fill: parent; radius: w.radius; antialiasing: true
        color: "transparent"
        border.width: 1
        border.color: w.strong ? Theme.matteHairStrong : Theme.matteHairline
    }
    Rectangle {                                    // an active pane: a quiet ice-dim edge
        anchors.fill: parent; radius: w.radius; antialiasing: true
        color: "transparent"
        border.width: 1; border.color: Theme.accentIceDim
        opacity: w.ringed ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    }
    Rectangle {                                    // the focus ring: one thin ice line + a soft halo (typing / keyboard focus only)
        anchors.fill: parent; radius: w.radius; antialiasing: true
        color: "transparent"
        border.width: 1; border.color: Theme.accentIce
        opacity: w.focused ? 0.75 : 0
        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
        Rectangle {
            anchors.fill: parent; anchors.margins: -3; radius: w.radius + 3; antialiasing: true
            color: "transparent"; border.width: 3; border.color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, 0.18)
        }
    }
    Item { id: inner; anchors.fill: parent }
}
