import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ── notice strip (export saved, action results) ───────────
Rectangle {
    id: notice
    required property var win
    visible: win.actMsg.length > 0
    z: 60
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Theme.s5
    width: Math.min(parent.width - 40, noticeRow.implicitWidth + 28)
    height: 38
    radius: Theme.r2
    color: Theme.elevated
    border.width: 1
    border.color: Theme.soften(win.accentFocus, 0.5)
    RowLayout {
        id: noticeRow
        anchors.fill: parent
        anchors.leftMargin: 14; anchors.rightMargin: 8
        spacing: Theme.s4
        Text {
            Layout.fillWidth: true
            text: win.actMsg
            color: Theme.text
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        SmBtn { visible: win.noticePath.length > 0; mark: qsTr("Show in Files"); onTapped: win.openInFiles(String(win.noticePath).replace(/\/[^\/]*$/, "")) }
        SmBtn { mark: ""; icon: "x"; onTapped: { win.actMsg = ""; win.noticePath = ""; } }
    }
}
