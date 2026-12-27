pragma ComponentBehavior: Bound
// Nyxus Suxyn — recording chip. WIP-464.
//
// Visible while nyxus-record holds its pid file, even after the Capture
// flyout closes. Not the swirl bar (BQ). Magma is the stop control
// (owner: magma = record / destructive).
import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-record-hud"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    visible: RecordWatch.active
    mask: Region { item: RecordWatch.active ? chip : null }

    anchors { top: true; right: true }
    margins.top: Theme.s5
    margins.right: Theme.s5
    implicitWidth: 220
    implicitHeight: 44

    readonly property color magmaHot: Theme.swLit0
    readonly property color icePeak: Theme.swLit6

    // one-glass-builder-1212: stands on the one shared slab (was its own pane, paint, swell, edge, mirror and seam; same values)
    StartSlab {
        id: chip
        anchors.fill: parent
        cornerRadius: Theme.r2; level: 2; seam: !Theme.mxBleed
        floorOn: true; floorAlpha: 1; ground: Theme.elevated
        bloomAtRest: !Theme.mxBleed   // corners-1212: this window is exactly the pill, so a 20 px bloom is cut square at its edge
        edgeEdging: 0.70
        mirrorDepth: 12; mirrorStrength: 0.62
        focusLevel: stopHov.hovered ? 0.55 : 0.35
        // ROSE: the whole HUD is the Stop key, so the light on it is the warm one
        RimLight { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; radius: Theme.r2; heat: true; body: false; spill: 0; hot: stopHov.hovered; pressed: stopTap.pressed }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s3
            spacing: Theme.s3

            Rectangle {
                Layout.preferredWidth: 8
                Layout.preferredHeight: 8
                radius: 4
                color: root.magmaHot
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("Recording")
                color: root.icePeak
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                text: qsTr("Stop")
                color: stopHov.hovered ? root.magmaHot : Theme.swBody
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Font.Medium
            }
        }
        HoverHandler { id: stopHov; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: stopTap
            onTapped: RecordWatch.stop()
        }
    }
}
