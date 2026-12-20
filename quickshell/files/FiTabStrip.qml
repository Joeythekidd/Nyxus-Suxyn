import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// tabs (shown once there is more than one)
Item {
    id: tabStrip
    required property var win
    required property var body
    visible: win.tabs.length > 1 && !win.pickMode       // a dialog shows one folder view, not his tabs
    Layout.fillWidth: true
    Layout.preferredHeight: 32
    // Reorder by dragging a tab. While the drag is on, the tabs array is NOT touched (a Repeater would rebuild
    // every chip and the drag would die with its chip): the dragged chip follows the pointer, the others slide
    // aside to show where it will land, and only the release moves the tab (win.moveTab).
    property int dragFrom: -1
    property real dragDx: 0
    readonly property real slot: tabRow.chipW + tabRow.spacing
    readonly property int dragTo: tabStrip.dragFrom < 0 ? -1
        : Math.max(0, Math.min(win.tabs.length - 1, Math.round((tabStrip.dragFrom * tabStrip.slot + tabStrip.dragDx) / tabStrip.slot)))
    function endDrag(commit) {
        var f = tabStrip.dragFrom, t = tabStrip.dragTo;
        tabStrip.dragFrom = -1;
        tabStrip.dragDx = 0;
        if (commit && f >= 0 && t >= 0 && t !== f) Qt.callLater(function () { win.moveTab(f, t); });
    }
    // the tabs changed under a held tab (Ctrl+W, a tab opened from elsewhere): the drag is off, nothing stays shifted
    Connections {
        target: win
        function onTabsChanged() { tabStrip.dragFrom = -1; tabStrip.dragDx = 0; }
    }
    Row {
        id: tabRow
        spacing: Theme.s2
        readonly property real chipW: Math.min(240, Math.floor((tabStrip.width - 40 - (win.tabs.length - 1) * Theme.s2) / Math.max(1, win.tabs.length)))
        Repeater {
            model: win.tabs
            delegate: FiTabChip { win: body.win; strip: tabStrip;
                required property var modelData
                required property int index
                tab: modelData
                idx: index
                width: tabRow.chipW
            }
        }
        AppGhost {
            compact: true
            icon: "plus"
            onTapped: win.newTab(win.ap && !win.ap.virtualView ? win.ap.currentPath : win.homePath)
        }
    }
}
