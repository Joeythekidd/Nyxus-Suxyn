// MailSender: under a letter (or beside it, in a wide window): who wrote it, as far as the mail kept on this computer knows,
// and what is still unread (T-0264). It fills what a short letter would leave bare.
//   app    the Mail window     who   the letter's From     rows   every letter from that address that is kept here, newest first
//   ready  they have been read (before that nothing is said about them)
pragma ComponentBehavior: Bound
import ".."
import "../MailLogic.js" as ML
import QtQuick
import QtQuick.Layouts

Item {
    id: sd
    property var app: null
    property var who: null
    property var rows: []
    property bool ready: false
    property bool side: false
    readonly property var others: sd.rows.filter(function (m) { return sd.app.keyOf(m) !== sd.app.curKey; })
    readonly property var unread: sd.visible ? sd.app.msgs.filter(function (m) { return !m.seen && sd.app.keyOf(m) !== sd.app.curKey; }) : []
    readonly property var weeks: sd.visible && sd.rows.length > 1 ? ML.counts(sd.rows, sd.app.nowMs, 7, 26) : []
    readonly property real oldest: sd.rows.length ? sd.rows[sd.rows.length - 1].date || 0 : 0
    readonly property bool two: !sd.side && sd.width >= 520 && sd.unread.length > 0
    implicitHeight: 260
    GridLayout {
        anchors.fill: parent
        columns: sd.two ? 2 : 1
        columnSpacing: Theme.s7
        rowSpacing: Theme.s5
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100
            Layout.alignment: Qt.AlignTop
            
            visible: sd.ready && sd.rows.length > 0
            spacing: Theme.s3
            AppCap { Layout.fillWidth: true; ruled: true; label: sd.app.who(sd.who) }
            MailFigure {
                Layout.fillWidth: true
                size: sd.side ? Theme.tJumbo : Theme.tDisplay
                value: String(sd.rows.length)
                word: sd.rows.length === 1 ? qsTr("letter from this address") : qsTr("letters from this address")
                sub: sd.rows.length > 1 ? qsTr("kept here since %1").arg(sd.app.fmtStamp(sd.oldest, "d MMM yyyy")) : qsTr("the only one kept on this computer")
            }
            // what those letters are, in four plain lines
            Repeater {
                model: !sd.side || !sd.rows.length ? [] : [
                    { word: qsTr("Last one"), value: sd.app.when(sd.rows[0].date) },
                    { word: qsTr("Unread"), value: String(sd.rows.filter(function (m) { return !m.seen; }).length) },
                    { word: qsTr("Answered"), value: String(sd.rows.filter(function (m) { return m.answered; }).length) },
                    { word: qsTr("With files"), value: String(sd.rows.filter(function (m) { return m.attach; }).length) }]
                Item {
                    id: ft
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 26
                    MailText { anchors.verticalCenter: parent.verticalCenter; text: ft.modelData.word }
                    MailText { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: ft.modelData.value; color: Theme.swaTextValue }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                }
            }
            MailTrend {
                visible: sd.weeks.length > 1 && (sd.side || sd.height >= 330)
                Layout.fillWidth: true
                Layout.topMargin: Theme.s3
                Layout.fillHeight: sd.side      // beside a letter the line takes what the lists leave
                Layout.preferredHeight: sd.side ? 110 : 64
                Layout.minimumHeight: 64
                counts: sd.weeks
                from: sd.weeks.length === 2 ? qsTr("Last week") : sd.weeks.length > 2 ? qsTr("%1 weeks ago").arg(sd.weeks.length - 1) : ""; to: qsTr("This week")
            }
            MailLines { visible: sd.others.length > 0; app: sd.app; names: false; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredHeight: sd.side ? Math.min(most, sd.height * 0.3) : -1; Layout.maximumHeight: sd.side ? most : -1; Layout.topMargin: Theme.s4; label: qsTr("Earlier and later"); rows: sd.others; onPicked: function (m) { sd.app.showRow(m); } }
            Item { visible: !sd.others.length && sd.two; Layout.fillHeight: true }
        }
        MailLines {
            visible: sd.unread.length > 0 && (sd.side || sd.two || !sd.ready || sd.rows.length < 2)
            app: sd.app
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100
            Layout.maximumHeight: sd.side ? most : -1
            Layout.preferredHeight: sd.side ? Math.min(most, sd.height * 0.3) : -1
            label: qsTr("Still unread")
            rows: sd.unread
            onPicked: function (m) { sd.app.showRow(m); }
        }
    }
}
