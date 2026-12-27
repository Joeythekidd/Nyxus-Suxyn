import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// status line (what is chosen, and how big it is, stands in the foot strip right under it: Files.qml)
RowLayout {
    id: fiRoot
    required property var win
    Layout.fillWidth: true
    Layout.preferredHeight: 28
    spacing: Theme.s3
    Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: {
            var pn = win.ap;
            if (!pn) return "";
            var s;
            if (pn.searchMode) {
                s = pn.searching ? qsTr("Searching… %1 found").arg(pn.entries.length)
                                 : (pn.searchNote.length ? pn.searchNote : qsTr("Type at least two letters, or pick a kind or date"));
            } else if (pn.loadError.length) {
                s = "";                             // nothing was counted, and the well above says why
            } else if (pn.listing && pn.folderCount + pn.fileCount === 0) {
                s = qsTr("Reading this folder…");
            } else {
                s = (pn.folderCount === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(pn.folderCount)) + ", "
                    + (pn.fileCount === 1 ? qsTr("1 file") : qsTr("%1 files").arg(pn.fileCount));
                if (pn.filter.length) s += "  ·  " + qsTr("%1 shown").arg(pn.shown.length);
            }
            if (!pn.searchMode && pn.freeText.length && !pn.staged) s += "  ·  " + pn.freeText;      // (the stage tells the drive's room)
            if (win.roPane(pn)) s += "  ·  " + qsTr("Read-only");
            if (!pn.searchMode && !win.showHidden && pn.hiddenCount > 0) s += "  ·  " + qsTr("%1 hidden").arg(pn.hiddenCount);
            if (win.xferQueue.length && !win.xferShow) s += "  ·  " + qsTr("%1 queued").arg(win.xferQueue.length);
            if (win.notice.length) s += "  ·  " + win.notice;
            return s.replace(/^ {2}· {2}/, "");
        }
        color: Theme.swaTextLabel
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }
    AppGhost {
        visible: win.noticeUndo && win.undoLabel.length > 0 && !win.pickMode    // (undo is off in a dialog)
        compact: true
        icon: "undo"
        mark: qsTr("Undo")
        onTapped: { win.noticeUndo = false; win.undo(); }
    }
    AppGhost {
        visible: win.inTrash && !!win.ap && win.ap.selPaths.length > 0
        compact: true
        icon: "undo"
        mark: qsTr("Restore")
        onTapped: win.restorePaths(win.ap.selPaths)
    }
    AppGhost {
        visible: win.inTrash && !!win.ap && win.ap.selPaths.length > 0
        compact: true
        icon: "x"
        mark: qsTr("Delete…")
        onTapped: win.askDelPerm(win.ap.selPaths)
    }
    AppGhost {
        visible: win.inTrash
        compact: true
        icon: "trash"
        mark: qsTr("Empty Trash")
        enabled: !!win.ap && win.ap.entries.length > 0
        onTapped: win.askEmptyTrash()
    }
}
