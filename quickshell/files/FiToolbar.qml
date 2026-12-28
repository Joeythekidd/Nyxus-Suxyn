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
    // T-0317: the two groups of tiles, for the sky behind the window's corner: it is not drawn under them (Files.qml skyCovers)
    readonly property Item leadGroup: newBtn.parent
    readonly property Item tailGroup: searchBtn.parent
    FiTile { win: tb.win; icon: "chevl"; tip: qsTr("Back"); keys: "Alt+←"; enabled: !!win.ap && win.ap.histIndex > 0; onTapped: win.ap.back() }
    FiTile { win: tb.win; icon: "chev"; tip: qsTr("Forward"); keys: "Alt+→"; enabled: !!win.ap && win.ap.histIndex < win.ap.history.length - 1; onTapped: win.ap.forward() }
    FiTile { win: tb.win; icon: "up"; tip: qsTr("Up one folder"); keys: "Alt+↑"; enabled: !!win.ap && win.ap.currentPath !== "/"; onTapped: win.ap.up() }
    AppDiv {}
    FiTile { win: tb.win; icon: "list"; tip: qsTr("List"); on: !win.ap || win.ap.viewMode === "list"; tabHome: on; onTapped: { if (win.ap) win.ap.setView("list"); } }
    FiTile { win: tb.win; icon: "grid"; tip: qsTr("Grid"); on: !!win.ap && win.ap.viewMode === "grid"; tabHome: on; onTapped: { if (win.ap) win.ap.setView("grid"); } }
    FiTile { win: tb.win; icon: "window"; tip: qsTr("Columns"); on: !!win.ap && win.ap.viewMode === "columns"; tabHome: on; onTapped: { if (win.ap) win.ap.setView("columns"); } }
    AppDiv {}
    FiTile {
        win: tb.win
        id: newBtn
        icon: "plus"
        mark: tb.narrow ? "" : qsTr("New")
        tip: qsTr("New folder or file")
        enabled: !!win.ap && !win.ap.virtualView && !win.roPane(win.ap)
        onTapped: win.openMenuAt(newBtn, Qt.point(0, newBtn.height + 4), win.newEntries(), qsTr("New"))
    }
    trailing: [
        FiTile {
            id: searchBtn
            win: tb.win
            icon: "search"
            tip: qsTr("Search")
            keys: "Ctrl+F"
            on: !!win.ap && win.ap.searchMode
            checked: !!win.ap && win.ap.searchMode
            enabled: !!win.ap && !win.ap.inTrash
            onTapped: win.ap.searchMode ? win.ap.exitSearch() : win.ap.startSearch()
        },
        FiTile {
            win: tb.win
            visible: !tb.tight
            icon: "window"
            tip: qsTr("Split view")
            keys: "F3"
            on: win.split
            checked: win.split
            enabled: !win.pickMode
            onTapped: win.toggleSplit()
        },
        FiTile {
            win: tb.win
            visible: !tb.tight
            icon: "eye"
            tip: qsTr("Preview pane")
            keys: "Alt+P"
            on: win.previewPane
            checked: win.previewPane
            onTapped: win.togglePreviewPane()
        },
        AppDiv {},
        FiTile {
            win: tb.win
            id: moreBtn
            icon: "more"
            tip: qsTr("More")
            onTapped: win.openMenuAt(moreBtn, Qt.point(0, moreBtn.height + 4), win.moreEntries(), qsTr("Files"))
        }
    ]
}
