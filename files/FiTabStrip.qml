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
    Row {
        id: tabRow
        spacing: Theme.s2
        readonly property real chipW: Math.min(240, Math.floor((tabStrip.width - 40 - (win.tabs.length - 1) * Theme.s2) / Math.max(1, win.tabs.length)))
        Repeater {
            model: win.tabs
            delegate: FiTabChip { win: body.win;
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
