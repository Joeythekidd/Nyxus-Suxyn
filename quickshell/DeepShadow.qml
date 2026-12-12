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
    // ── corners-1212: a shadow may never be cut ──────────────────────────────────────────────────────────────────────
    // Both falls need room around the frame: the pale glow reaches 28 px, the black fall 86 px down and 42 px sideways.
    // No host has that: the pop-up windows carry 24 px at most and 0 px on the side they are docked to, Settings is its
    // own window (0 px), and the power tiles sat inside a clip. The cut-off glow is what showed as a SQUARE plate behind
    // every rounded panel ("the corners show rounded AND squared", the owner 12-12). So under the look:
    //   * the pale glow is gone (Theme.dsGlowA = 0): the reference card has none, and white is only ever light ON the glass;
    //   * the black fall is drawn only when the host says how much clear room it has on EVERY side (`room`), and it is
    //     sized to end inside that room (offset room/3, blur the rest). room 0 (the default) draws nothing.
    // Outside the look both are drawn as they always were.
    property real room: 0
    readonly property bool fit: Theme.mxBleed
    readonly property real fallDrop: ds.fit ? Math.round(ds.room / 3) : 26
    readonly property real fallBlur: ds.fit ? Math.max(0, ds.room - ds.fallDrop) : 60
    readonly property real fallSide: ds.fit ? 0 : 18
    RectangularShadow { visible: Theme.dsGlowA > 0; anchors.fill: parent; radius: ds.radius; spread: 0; blur: 28
        color: Qt.rgba(Theme.accentIce.r, Theme.accentIce.g, Theme.accentIce.b, Theme.dsGlowA) }
    RectangularShadow { visible: !ds.fit || ds.room > 0
        anchors.fill: parent; anchors.topMargin: ds.fallDrop; anchors.leftMargin: ds.fallSide; anchors.rightMargin: ds.fallSide; anchors.bottomMargin: -ds.fallDrop
        radius: ds.radius; blur: ds.fallBlur; color: Qt.rgba(0, 0, 0, 0.8) }
    SmoothRect { visible: ds.crit; anchors.fill: parent; anchors.margins: -1; radius: ds.radius + 1; color: "transparent"
        border.width: 1; border.color: (Theme.mxBleed ? Qt.rgba(Theme.mbW.r, Theme.mbW.g, Theme.mbW.b, 0.35) : Qt.rgba(Theme.matteCrit.r, Theme.matteCrit.g, Theme.matteCrit.b, 0.35)) }
}
