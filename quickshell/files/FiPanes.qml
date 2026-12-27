import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// panes (+ the preview pane)
RowLayout {
    id: fiRoot
    required property var win
    required property var body
    property alias paneRow: paneRow
    Layout.fillWidth: true
    Layout.fillHeight: true
    spacing: Theme.s4
    RowLayout {
        id: paneRow
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0
    }
    Item {
        visible: win.previewPane
        Layout.preferredWidth: 288
        Layout.fillHeight: true
        // T-0218: under the black glass the pane is a card beside the list, in the same line and named in it
        BoardFrame { id: previewFrame; anchors.fill: parent; title: qsTr("Preview"); pool: false }
        RoseFace {
            visible: !Theme.mxBleed
            asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.swaVoid, 0.26)
            border.width: Theme.hair
            border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
        }
        FiInfoView { win: body.win;
            anchors.fill: parent
            anchors.margins: Theme.s5
            anchors.topMargin: Theme.mxBleed ? previewFrame.inset + Theme.s3 : Theme.s5
            d: win.infoData
            pane: win.ap
        }
    }
}
