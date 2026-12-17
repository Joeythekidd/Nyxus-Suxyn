// FocusRing — search/field focus: a thin lit ring (1 device-snapped px) plus a faint outer halo ring,
// fading in/out over Theme.durQuick. Place it over the field (anchors.fill) with `active: field.activeFocus`.
import QtQuick

Item {
    id: fr
    property bool active: false
    property real radius: Theme.r1
    property real _a: active ? 1 : 0
    Behavior on _a { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.Bezier; easing.bezierCurve: Theme.curveMove } }
    visible: _a > 0.001
    opacity: _a
    Loader { active: !Theme.rose; visible: active; anchors.fill: parent; anchors.margins: -Theme.focusRingGap
        sourceComponent: SmoothRect {
            radius: fr.radius + Theme.focusRingGap
            color: "transparent"
            border.width: Theme.focusRingW
            border.color: Theme.focusRingHalo
        } }
    SmoothRect {
        anchors.fill: parent
        anchors.margins: Theme.rose ? -2 : 0          // ROSE: one copper ring, just outside the rim
        radius: fr.radius + (Theme.rose ? 2 : 0)
        color: "transparent"
        border.width: Theme.mxBleed ? 1.5 : Theme.rose ? 2 : Theme.focusRingW
        border.color: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.ringInk : Theme.focusRing
    }
}
