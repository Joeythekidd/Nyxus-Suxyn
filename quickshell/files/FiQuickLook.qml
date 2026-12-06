import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── QUICK LOOK (Space) ───────────────────────────────────────────
Item {
    id: previewLayer
    required property var win
    anchors.fill: parent
    visible: win.previewPath.length > 0
    Rectangle { anchors.fill: parent; radius: Theme.r1; color: Theme.soften(Theme.void_, 0.62) }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: win.closePreview()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: pcard
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 880)
        height: Math.min(parent.height - 48, 640)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4
            FiInfoView { win: previewLayer.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                big: true
                d: win.previewData.ok === undefined ? ({ "loading": true, "name": win.baseName(win.previewPath) }) : win.previewData
                pane: win.ap
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    text: qsTr("Click the picture to see it full size  ·  arrow keys step to the next file  ·  Enter opens  ·  Space or Esc closes")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                SetButton { text: qsTr("Open"); primary: true; onClicked: { var p = win.previewPath; win.closePreview(); win.runOp(["open", p], null); } }
                SetButton { text: qsTr("Close"); onClicked: win.closePreview() }
            }
        }
    }
}
