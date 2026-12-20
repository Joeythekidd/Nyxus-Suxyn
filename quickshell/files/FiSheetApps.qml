import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// open with
Column {
    id: fiRoot
    required property var win
    required property var sheetCol
    visible: win.sheet === "apps"
    Layout.fillWidth: true
    spacing: Theme.s1
    Text {
        visible: !!win.sheetData.loading || (win.sheetData.apps || []).length === 0
        text: win.sheetData.loading ? qsTr("Looking for apps…") : qsTr("No app is registered for %1").arg(win.sheetData.mime || qsTr("this file"))
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }
    Repeater {
        model: win.sheetData.apps || []
        delegate: Item {
            id: appRow
            required property var modelData
            width: sheetCol.width
            height: 40
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: appHov.hovered }
            Image {
                id: appIcon
                anchors.left: parent.left
                anchors.leftMargin: Theme.s4
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22
                sourceSize.width: 44
                sourceSize.height: 44
                source: Quickshell.iconPath(String(appRow.modelData.id).replace(/\.desktop$/, ""), "application-x-executable")
            }
            Text {
                anchors.left: appIcon.right
                anchors.leftMargin: Theme.s4
                anchors.right: parent.right
                anchors.rightMargin: Theme.s4
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: appRow.modelData.name + (appRow.modelData["default"] ? "  ·  " + qsTr("default") : "")
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            HoverHandler { id: appHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.launchWith(appRow.modelData.id) }
        }
    }
    FiCheck {
        visible: !win.sheetData.loading && (win.sheetData.apps || []).length > 0
        label: qsTr("Always use this app for %1").arg(win.sheetData.mime || qsTr("this type of file"))
        checked: !!win.sheetData.always
        onToggled: win.toggleAlways()
    }
}
