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
        textFormat: Text.PlainText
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
            // T-0218: an app of this list is a stop for the keyboard (only the mouse could pick one); Space or Enter opens with it
            function press() { fiRoot.win.launchWith(appRow.modelData.id); }
            activeFocusOnTab: true
            Keys.onSpacePressed: appRow.press()
            Keys.onReturnPressed: appRow.press()
            Keys.onEnterPressed: appRow.press()
            Accessible.role: Accessible.Button
            Accessible.name: appName.text
            Accessible.focusable: true
            Accessible.onPressAction: appRow.press()
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: appHov.hovered }
            FocusRing { anchors.fill: parent; radius: Theme.r2; active: appRow.activeFocus }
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
                id: appName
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
            TapHandler { onTapped: appRow.press() }
        }
    }
    FiCheck {
        visible: !win.sheetData.loading && (win.sheetData.apps || []).length > 0
        width: Math.min(implicitWidth, fiRoot.width)
        label: qsTr("Always use this app for %1").arg(win.sheetData.mime || qsTr("this type of file"))
        checked: !!win.sheetData.always
        onToggled: win.toggleAlways()
    }
}
