pragma ComponentBehavior: Bound
// Nyxus Suxyn — the little bar a SCROLLING capture shows while it grabs the page: how many frames and how tall the
// stitched picture is so far, and a Stop button. A layer surface above everything, at the top edge (or the bottom
// when the chosen region sits at the top) so it is never in the picture. `qs ipc call screenshot scrollstop` stops it too.
import Quickshell
import Quickshell.Wayland
import QtQuick

PanelWindow {
    id: sc

    property bool shown: false
    property int frames: 0
    property int height_: 0
    property bool atTop: true
    signal stopRequested()

    visible: sc.shown
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "nyxus-screenshot-scroll"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: sc.atTop; bottom: !sc.atTop }
    margins { top: Theme.s8; bottom: Theme.s8 }
    color: "transparent"
    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    Item {
        id: card
        anchors.fill: parent
        implicitWidth: 420
        implicitHeight: 64
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s3; radius: Theme.r3 - Theme.s3; pool: false }      // T-0218: the Board's line on the bar's glass
        Row {
            anchors.verticalCenter: parent.verticalCenter
            x: Theme.s6
            spacing: Theme.s4
            SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: "shot-scroll"; size: 20; color: Theme.mxBleed ? Theme.swText : Theme.weave }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    renderType: Theme.textCrisp
                    text: sc.frames <= 1 ? qsTr("Scroll the page down") : qsTr("%1 frames  ·  %2 px tall").arg(sc.frames).arg(sc.height_)
                    color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("It ends by itself when the page stops moving")
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                }
            }
        }
        SetButton {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Theme.s5
            text: qsTr("Stop")
            enabled: sc.frames > 1
            onClicked: sc.stopRequested()
        }
    }
}
