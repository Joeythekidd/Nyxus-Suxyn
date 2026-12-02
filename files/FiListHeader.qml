import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// column header (list view): click to sort, again to reverse
Item {
    id: header
    required property var pn
    visible: pn.viewMode === "list"
    anchors.left: parent.left
    anchors.right: parent.right
    height: visible ? 30 : 0
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: Theme.hair
        color: Theme.soften(Theme.lookSeam, Theme.aRule)
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4 + 28 + Theme.s4
        anchors.rightMargin: Theme.s5
        spacing: Theme.s4
        FiHeadCell { pane: pn; label: qsTr("Name"); key: "name"; Layout.fillWidth: true }
        FiHeadCell {
            pane: pn
            visible: pn.showWhere
            label: pn.inTrash ? qsTr("Original location") : qsTr("Location")
            key: ""
            Layout.preferredWidth: 190
        }
        FiHeadCell { pane: pn; visible: pn.showSize; label: qsTr("Size"); key: "size"; Layout.preferredWidth: 84; alignRight: true }
        FiHeadCell { pane: pn; visible: pn.wide; label: qsTr("Kind"); key: "type"; Layout.preferredWidth: 112; Layout.leftMargin: Theme.s5 }
        FiHeadCell {
            pane: pn
            visible: pn.showDate
            label: pn.inTrash ? qsTr("Deleted") : (pn.inRecent ? qsTr("Last used") : qsTr("Modified"))
            key: "date"
            Layout.preferredWidth: 128
            alignRight: true
        }
    }
}
