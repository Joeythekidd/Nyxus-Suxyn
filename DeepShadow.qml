// DeepShadow.qml - the Midnight Ink deep layered shadow of a SHELL window / floating card (Settings, Calculator, Start,
// the flyout, toasts): a faint 1 px ice edge, a deep soft black fall (0 26px 60px -18px .8) and a quiet ice glow
// (0 0 28px -6px .10). Put it as the FIRST child, anchors.fill the frame it sits under. `crit` adds the critical toast's
// amber edge. Outside app windows keep Hyprland's single shadow. Static: no animation, no per-frame work.
import QtQuick
import QtQuick.Effects

Item {
    id: ds
    property real radius: Theme.r3
    property bool crit: false
    RectangularShadow { anchors.fill: parent; radius: ds.radius; spread: 0; blur: 28
        color: Qt.rgba(Theme.accentIce.r, Theme.accentIce.g, Theme.accentIce.b, 0.10) }
    RectangularShadow { anchors.fill: parent; anchors.topMargin: 26; anchors.leftMargin: 18; anchors.rightMargin: 18; anchors.bottomMargin: -26
        radius: ds.radius; blur: 60; color: Qt.rgba(0, 0, 0, 0.8) }
    SmoothRect { visible: ds.crit; anchors.fill: parent; anchors.margins: -1; radius: ds.radius + 1; color: "transparent"
        border.width: 1; border.color: Qt.rgba(Theme.matteCrit.r, Theme.matteCrit.g, Theme.matteCrit.b, 0.35) }
}
