import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// column header (list view): click to sort, again to reverse; drag a column's left edge to size it;
// right-click to show / hide columns, reset widths or sort (Explorer / Finder)
Item {
    id: header
    required property var pn
    required property var win
    visible: pn.viewMode === "list"
    anchors.left: parent.left
    anchors.right: parent.right
    height: visible ? 30 : 0
    FiHair { anchors.bottom: parent.bottom }
    // right-click anywhere on the header: the column menu
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: function (mouse) { win.openMenuAt(header, Qt.point(mouse.x, mouse.y), win.headerEntries(pn), qsTr("Columns")); }
    }
    RowLayout {
        anchors.fill: parent
        // the rows' own margins, and the s2 the list stands in from the well: a head stands right over what it heads
        anchors.leftMargin: Theme.s2 + Theme.s4 + 28 + Theme.s4
        anchors.rightMargin: Theme.s2 + Theme.s5
        spacing: Theme.s4
        FiHeadCell { pane: pn; label: qsTr("Name"); key: "name"; Layout.fillWidth: true }
        FiHeadCell {
            pane: pn
            visible: pn.showWhere
            label: pn.inTrash ? qsTr("Original location") : qsTr("Location")
            key: ""
            Layout.preferredWidth: Theme.typePx(190)
        }
        FiHeadCell { pane: pn; visible: pn.showSize; label: qsTr("Size"); key: "size"; Layout.preferredWidth: Theme.typePx(win.colW.size); alignRight: true
            FiColGrip { win: header.win; col: "size" } }
        FiHeadCell { pane: pn; visible: pn.showKind; label: qsTr("Kind"); key: "type"; Layout.preferredWidth: Theme.typePx(win.colW.kind); Layout.leftMargin: Theme.s5
            FiColGrip { win: header.win; col: "kind" } }
        FiHeadCell {
            pane: pn
            visible: pn.showDate
            label: pn.dateWord
            key: "date"
            Layout.preferredWidth: Theme.typePx(win.colW.date)
            alignRight: true
            FiColGrip { win: header.win; col: "date" }
        }
    }
}
