import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: fiRoot
    required property var win
    required property var promptInput
    property alias cnPassField: cnPassField
    property alias cnUserField: cnUserField
    visible: win.sheet === "prompt" && win.sheetAction === "connect"
    Layout.fillWidth: true
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        Text { Layout.preferredWidth: 88; text: qsTr("User name"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
        SetField { id: cnUserField; Layout.fillWidth: true; placeholder: qsTr("optional"); text: win.cnUser
            Component.onCompleted: { inputItem.KeyNavigation.tab = cnPassField.inputItem; inputItem.KeyNavigation.backtab = promptInput; }
            onEdited: function (t) { win.cnUser = t; } onAccepted: win.connectServer(promptInput.text) }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        Text { Layout.preferredWidth: 88; text: qsTr("Password"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
        SetField { id: cnPassField; Layout.fillWidth: true; placeholder: qsTr("optional"); text: win.cnPass; invalid: win.cnErr.length > 0 && win.cnLogin
            Component.onCompleted: { inputItem.echoMode = TextInput.Password; inputItem.KeyNavigation.tab = cnDomainField.visible ? cnDomainField.inputItem : promptInput; inputItem.KeyNavigation.backtab = cnUserField.inputItem; }
            onEdited: function (t) { win.cnPass = t; } onAccepted: win.connectServer(promptInput.text) }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s4
        visible: /^smb:/i.test(promptInput.text.trim()) || win.cnDomain.length > 0
        Text { Layout.preferredWidth: 88; text: qsTr("Domain"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
        SetField { id: cnDomainField; Layout.fillWidth: true; placeholder: qsTr("WORKGROUP"); text: win.cnDomain
            Component.onCompleted: { inputItem.KeyNavigation.tab = promptInput; inputItem.KeyNavigation.backtab = cnPassField.inputItem; }
            onEdited: function (t) { win.cnDomain = t; } onAccepted: win.connectServer(promptInput.text) }
    }
    FiCheck { label: qsTr("Remember this password in the keyring"); checked: win.cnRemember; onToggled: win.cnRemember = !win.cnRemember }
}
