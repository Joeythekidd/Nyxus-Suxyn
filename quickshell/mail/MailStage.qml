// MailStage: the reading side while nothing is chosen (T-0264): the open folder's one large figure, the envelope with what is
// known about its mail, what still waits for an answer and what carries files, and how the days have been. Every number is
// counted from the messages in the list; with none there it says so and shows no number.
//   app   the Mail window
pragma ComponentBehavior: Bound
import ".."
import "../MailLogic.js" as ML
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: st
    property var app: null
    property string title: ""
    property int unread: 0
    property string note: ""
    readonly property var rows: st.app ? st.app.msgs : []
    readonly property bool any: st.rows.length > 0
    readonly property bool wide: st.width >= 860
    readonly property var wait: st.visible && st.any ? ML.waiting(st.rows, st.app.nowMs, st.app.accounts.map(function (a) { return a.email; })) : []
    readonly property var files: st.visible ? st.rows.filter(function (m) { return m.attach; }) : []
    readonly property var stars: st.visible ? st.rows.filter(function (m) { return m.flagged || (st.app.marks.flags || {})[m.mid] !== undefined; }) : []
    readonly property var today: st.visible ? ML.dayMarks(st.rows, st.app.nowMs) : []
    readonly property var days: st.visible && st.any ? ML.counts(st.rows, st.app.nowMs, 1, 28) : []
    readonly property bool letters: ["sent", "drafts", "trash", "junk", "localdrafts"].indexOf(st.app ? st.app.folderUse : "") < 0      // a place where mail arrives
    readonly property bool lists: st.any
    spacing: Theme.s5

    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 200
        Layout.minimumHeight: 150
        Layout.maximumHeight: st.lists ? Math.max(170, Math.min(300, st.height * 0.32)) : -1
        spacing: Theme.s6
        ColumnLayout {
            Layout.fillWidth: false
            Layout.preferredWidth: st.width < 420 ? 116 : Math.max(150, Math.min(300, st.width * 0.27))
            Layout.alignment: Qt.AlignVCenter
            spacing: Theme.s2
            AppCap { Layout.fillWidth: true; label: st.title }
            MailText {
                Layout.fillWidth: true
                text: !st.any ? "–" : st.letters ? String(st.unread) : String(st.rows.length)
                color: Theme.swaTextValue; font.family: Theme.swaNum; font.pixelSize: Theme.tJumbo; font.weight: Theme.swaHeroW(Font.DemiBold)
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: Theme.tDisplay
                Layout.preferredHeight: Math.round(Theme.tJumbo * 1.1); verticalAlignment: Text.AlignVCenter
            }
            MailText { Layout.fillWidth: true; font.pixelSize: Theme.tBody; color: Theme.swaTextValue; text: !st.any ? qsTr("No messages to count here yet") : st.letters ? qsTr("unread of %1").arg(st.rows.length) : qsTr("messages"); wrapMode: Text.WordWrap; maximumLineCount: 2 }
            MailText { Layout.fillWidth: true; visible: st.any && !st.app.virtualFolder; text: st.note; wrapMode: Text.WordWrap; maximumLineCount: 2 }
        }
        MailEnvelope {
            Layout.fillWidth: true
            Layout.fillHeight: true
            lit: st.any && st.unread > 0
            notes: !st.any ? [] : (st.letters ? [
                { value: String(st.today.length), word: st.today.length ? qsTr("today, last %1").arg(st.app.when(st.rows.reduce(function (n, m) { return Math.max(n, m.date || 0); }, 0))) : qsTr("today") },
                { value: String(st.wait.length), word: qsTr("not answered yet") }] : [{ value: String(st.today.length), word: qsTr("today") }]).concat([
                { value: String(st.files.length), word: qsTr("with files") },
                { value: String(st.stars.length), word: qsTr("flagged") }])
        }
    }
    GridLayout {
        visible: st.lists
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 380
        columns: st.wide ? 2 : 1
        columnSpacing: Theme.s7
        rowSpacing: Theme.s5
        MailLines { app: st.app; names: st.letters; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100; label: st.letters ? qsTr("Not answered yet") : qsTr("Newest"); rows: st.letters ? st.wait : st.rows; none: qsTr("No letter here from the last two weeks waits for an answer."); onPicked: function (m) { st.app.showRow(m); } }
        ColumnLayout {
            visible: st.files.length > 0 || st.wide && st.letters
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100
            spacing: Theme.s5
            MailLines { visible: st.files.length > 0; app: st.app; Layout.fillWidth: true; Layout.fillHeight: true; Layout.maximumHeight: st.wide ? Math.max(120, most) : -1; label: qsTr("With files"); rows: st.files; onPicked: function (m) { st.app.showRow(m); } }
            MailPeople { visible: st.wide && st.letters; Layout.fillWidth: true; Layout.fillHeight: true; rows: visible ? st.rows : [] }
        }
    }
    ColumnLayout {
        visible: st.days.length > 1
        Layout.fillWidth: true
        spacing: Theme.s2
        AppCap { Layout.fillWidth: true; ruled: true; label: qsTr("Day by day") }
        MailTrend {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(64, Math.min(120, st.height * 0.12))
            counts: st.days
            from: st.days.length > 1 ? Qt.formatDate(new Date(st.app.nowMs - (st.days.length - 1) * 86400000), "ddd d MMM") : ""
            to: qsTr("Today")
        }
    }
}
