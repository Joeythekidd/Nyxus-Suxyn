// MailNext: under a short letter in a wide window, where its writer stands beside it (T-0264): what else in this list still
// waits for an answer, and what carries files, each with how it begins.
//   app   the Mail window
import ".."
import "../MailLogic.js" as ML
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: nx
    property var app: null
    readonly property var rest: nx.visible ? nx.app.msgs.filter(function (m) { return nx.app.keyOf(m) !== nx.app.curKey; }) : []
    readonly property var wait: ML.waiting(nx.rest, nx.app.nowMs, nx.app.accounts.map(function (a) { return a.email; }))
    readonly property var files: nx.rest.filter(function (m) { return m.attach; })
    spacing: Theme.s7
    MailLines { visible: nx.wait.length > 0; app: nx.app; Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100; label: qsTr("Not answered yet"); rows: nx.wait; onPicked: function (m) { nx.app.showRow(m); } }
    ColumnLayout {
        visible: nx.files.length > 0 || nx.height >= 420
        Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: 100
        spacing: Theme.s5
        MailLines { visible: nx.files.length > 0; app: nx.app; Layout.fillWidth: true; Layout.fillHeight: true; Layout.maximumHeight: people.visible ? Math.max(120, most) : -1; label: qsTr("With files"); rows: nx.files; onPicked: function (m) { nx.app.showRow(m); } }
        MailPeople { id: people; visible: nx.height >= 420; Layout.fillWidth: true; Layout.fillHeight: true; rows: nx.visible ? nx.app.msgs : [] }
    }
}
