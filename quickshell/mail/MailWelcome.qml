// MailWelcome: Mail before there is an account, or when the list of accounts can not be used (T-0264): the drawing, what it is,
// the two ways on, and every provider by name, each one a door into the set-up.
//   app   the Mail window
pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

Item {
    id: wc
    property var app: null
    signal provider(string pid)
    readonly property bool wide: wc.width >= 820
    GridLayout {
        anchors.fill: parent
        anchors.margins: Theme.s8
        columns: wc.wide ? 2 : 1
        columnSpacing: Theme.s8; rowSpacing: Theme.s6
        MailEnvelope {
            id: env
            visible: wc.wide || wc.height >= 620
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.preferredWidth: 100
            lit: !wc.app.acctsLost
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 110
            Layout.alignment: Qt.AlignVCenter
            Layout.fillHeight: true
            // as tall as the drawing beside it, so that both ends of the page stand level
            Layout.maximumHeight: env.visible && wc.wide ? Math.max(told.implicitHeight, env.drawH) : -1
            id: told
            spacing: Theme.s4
            RowLayout {
                spacing: Theme.s4
                NyxIcon { visible: wc.app.acctsLost; name: "warn"; size: 28; color: Theme.swaWarnMi }
                MailText { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: wc.app.acctsClosed ? qsTr("Your accounts can't be read right now") : wc.app.acctsLost ? qsTr("Your list of accounts is damaged") : qsTr("All your mail, in Nyxus"); color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.swaHeroW(Font.Medium) }
            }
            MailText { Layout.fillWidth: true; wrapMode: Text.WordWrap; lineHeight: 1.2; text: wc.app.acctsLost ? wc.app.stores.map(wc.app.storeWords).join("\n\n") : qsTr("iCloud, Gmail, Outlook, Yahoo, AOL, Fastmail, Proton or any other address — as many as you like, side by side. Thunderbird keeps working too."); font.pixelSize: Theme.tBody }
            RowLayout {
                spacing: Theme.s4
                SetButton { visible: !wc.app.acctsClosed; text: qsTr("Add an account"); primary: true; onClicked: wc.app.openSheet("setup") }
                SetButton { visible: wc.app.acctsLost; text: qsTr("Try again"); onClicked: wc.app.checkStores() }
                AppGhost { compact: true; icon: "folder"; mark: qsTr("Open a saved message (.eml)"); onTapped: wc.app.openEml() }
            }
            MailProviders { visible: !wc.app.acctsLost && wc.app.presets.length > 0; Layout.fillWidth: true; Layout.fillHeight: true; Layout.topMargin: Theme.s4; app: wc.app; columns: 2; onPicked: function (pid) { wc.provider(pid); } }
            MailFacts { visible: !wc.app.acctsLost && wc.height >= 780; Layout.fillWidth: true; Layout.topMargin: Theme.s4 }
            Item { visible: wc.app.acctsLost; Layout.fillHeight: true }
        }
    }
}
