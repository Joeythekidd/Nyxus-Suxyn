// MailFoot: the foot of the rail (T-0264): the week in the open list, the figure first, then a column a day. It stands at the
// rail's bottom edge and grows with the room that is left.
import ".."
import QtQuick
import QtQuick.Layouts

Item {
    id: mf
    property var app: null
    property bool any: false
    implicitHeight: 150
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4; anchors.rightMargin: Theme.s4
        spacing: Theme.s2
        AppCap { Layout.fillWidth: true; ruled: true; label: qsTr("This week") }
        MailFigure {
            Layout.fillWidth: true
            size: Theme.tDisplay
            value: mf.any ? String(mf.app.weekTotal) : "–"
            word: mf.app.weekTotal === 1 ? qsTr("message") : qsTr("messages")
            sub: mf.app.unreadHere > 0 ? qsTr("%1 unread").arg(mf.app.unreadHere) : ""
        }
        AppWeek { Layout.leftMargin: 0; Layout.rightMargin: 0; Layout.fillWidth: true; counts: mf.app.weekCounts; Accessible.name: mf.app.weekNote }
        Item { Layout.fillHeight: true }
    }
}
