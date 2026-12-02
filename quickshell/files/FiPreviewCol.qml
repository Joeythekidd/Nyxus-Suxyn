import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// columns view: what is selected, beside the columns
Item {
    id: previewCol
    required property var win
    required property var pn
    readonly property var selEnt: pn.selPaths.length === 1 ? pn.entryOf(pn.selPaths[0]) : null
    visible: pn.viewMode === "columns" && !win.previewPane && pn.isActive && previewCol.selEnt !== null && !previewCol.selEnt.dir
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.minimumWidth: 220
    Rectangle {
        anchors.left: parent.left
        width: Theme.hair
        height: parent.height
        color: Theme.soften(Theme.lookSeam, Theme.aRule)
    }
    FiInfoView { win: pn.win;
        anchors.fill: parent
        anchors.margins: Theme.s5
        d: win.infoData
        pane: pn
    }
}
