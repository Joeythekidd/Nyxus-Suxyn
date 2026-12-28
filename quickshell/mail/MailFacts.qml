// MailFacts: what Mail does with an account, in the words that are true of it (T-0264). It stands under the set-up's form.
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: side
    spacing: Theme.s4
    AppCap { Layout.fillWidth: true; ruled: true; label: qsTr("What Mail does") }
    Repeater {
        model: [
            { icon: "lock", text: qsTr("Keeps the password in the system keyring, or in a private file only you can read.") },
            { icon: "shield", text: qsTr("Blocks pictures from the internet until you ask, so senders can't see you opened a message.") },
            { icon: "disk", text: qsTr("Keeps a copy of the lists on this computer, so you can look things up offline.") }
        ]
        RowLayout {
            id: fact
            required property var modelData
            Layout.fillWidth: true
            spacing: Theme.s4
            NyxIcon { name: fact.modelData.icon; size: 16; color: Theme.swaTextSoft; Layout.alignment: Qt.AlignTop }
            MailText { Layout.fillWidth: true; text: fact.modelData.text; wrapMode: Text.WordWrap }
        }
    }
}
