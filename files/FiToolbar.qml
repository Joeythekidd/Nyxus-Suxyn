import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// the toolbar
AppBar {
    id: tb
    required property var win
    Layout.fillWidth: true
    // Phase 10: the toolbar folds instead of overlapping (it did at the window's own 900 px minimum:
    // Search sat on "Columns" and New on its neighbours). Narrow: the view switch goes compact and
    // New shows its icon only. Tight: split view and the preview pane leave the bar — both stay in
    // the ⋯ menu (View section), so nothing becomes unreachable.
    readonly property bool narrow: tb.width < 900
    readonly property bool tight: tb.width < 800        // measured: the narrow bar needs 784 px, the tight one 636
    AppGhost { icon: "chevl"; tip: qsTr("Back"); keys: "Alt+←"; enabled: !!win.ap && win.ap.histIndex > 0; onTapped: win.ap.back() }
    AppGhost { icon: "chev"; tip: qsTr("Forward"); keys: "Alt+→"; enabled: !!win.ap && win.ap.histIndex < win.ap.history.length - 1; onTapped: win.ap.forward() }
    AppGhost { icon: "up"; tip: qsTr("Up one folder"); keys: "Alt+↑"; enabled: !!win.ap && win.ap.currentPath !== "/"; onTapped: win.ap.up() }
    AppDiv {}
    AppSeg {
        small: tb.narrow
        options: [{ value: "list", label: qsTr("List") }, { value: "grid", label: qsTr("Grid") },
                  { value: "columns", label: tb.tight ? qsTr("Cols") : qsTr("Columns") }]
        value: win.ap ? win.ap.viewMode : "list"
        onSelected: function (v) { if (win.ap) win.ap.setView(v); }
    }
    AppDiv {}
    AppGhost {
        id: newBtn
        icon: "plus"
        mark: tb.narrow ? "" : qsTr("New")
        tip: qsTr("New folder or file")
        enabled: !!win.ap && !win.ap.virtualView && !win.roPane(win.ap)
        onTapped: win.openMenuAt(newBtn, Qt.point(0, newBtn.height + 4), win.newEntries(), qsTr("New"))
    }
    trailing: [
        AppGhost {
            icon: "search"
            tip: qsTr("Search")
            keys: "Ctrl+F"
            on: !!win.ap && win.ap.searchMode
            checked: !!win.ap && win.ap.searchMode
            enabled: !!win.ap && !win.ap.inTrash
            onTapped: win.ap.searchMode ? win.ap.exitSearch() : win.ap.startSearch()
        },
        AppGhost {
            visible: !tb.tight
            icon: "window"
            tip: qsTr("Split view")
            keys: "F3"
            on: win.split
            checked: win.split
            enabled: !win.pickMode
            onTapped: win.toggleSplit()
        },
        AppGhost {
            visible: !tb.tight
            icon: "eye"
            tip: qsTr("Preview pane")
            keys: "Alt+P"
            on: win.previewPane
            checked: win.previewPane
            onTapped: win.togglePreviewPane()
        },
        AppDiv {},
        AppGhost {
            id: moreBtn
            icon: "more"
            tip: qsTr("More")
            onTapped: win.openMenuAt(moreBtn, Qt.point(0, moreBtn.height + 4), win.moreEntries(), qsTr("Files"))
        }
    ]
}
