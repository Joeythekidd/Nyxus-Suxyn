import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// the system file picker's bar (another app asked to open or save)
RowLayout {
    id: fiRoot
    required property var win
    required property var pickAcceptBtn
    property alias pickNameField: pickNameField
    visible: win.pickMode && win.pickKind === "save"
    Layout.fillWidth: true
    spacing: Theme.s3
    Text {
        textFormat: Text.PlainText
        text: qsTr("Name")
        color: Theme.textMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
    }
    SetField {
        id: pickNameField
        Layout.fillWidth: true
        placeholder: qsTr("File name")
        text: win.pickName
        invalid: win.pickMode && win.pickKind === "save" && win.pickName.indexOf("\n") >= 0
        onEdited: function (t) { win.pickName = t; }
        onAccepted: pickAcceptBtn.press()
    }
}
