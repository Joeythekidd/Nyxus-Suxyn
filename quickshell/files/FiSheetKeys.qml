import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// keyboard shortcuts
GridLayout {
    id: fiRoot
    required property var win
    visible: win.sheet === "keys"
    Layout.fillWidth: true
    columns: 4
    columnSpacing: Theme.s5
    rowSpacing: Theme.s2
    Repeater {
        model: ["Enter", qsTr("Open"), "Ctrl+Enter", qsTr("Open folder in new tab"),
                "Space", qsTr("Quick look"), "Alt+P", qsTr("Preview pane"),
                "F2", qsTr("Rename (many: batch)"), "Del / Shift+Del", qsTr("Trash / delete for good"),
                "Ctrl+C / X / V", qsTr("Copy / cut / paste"), "Ctrl+Z / Shift+Z", qsTr("Undo / redo"),
                "Ctrl+T / W", qsTr("New / close tab"), "Ctrl+Shift+T", qsTr("Reopen closed tab"),
                "Ctrl+Tab", qsTr("Next tab"), "Ctrl+Shift+PgUp / PgDn", qsTr("Move tab left / right"), "F6", qsTr("Other pane"), "F3 / Tab", qsTr("Split view / other pane"),
                "Ctrl+1 / 2 / 3", qsTr("List / grid / columns"), "Ctrl + / -", qsTr("Zoom"),
                "Ctrl+L", qsTr("Type a path (Tab completes)"), "Ctrl+F", qsTr("Search"),
                "Ctrl+A / Shift+I", qsTr("Select all / invert"), "Ctrl+H", qsTr("Hidden files"),
                "Ctrl+Shift+N", qsTr("New folder"), "Ctrl+M", qsTr("Make link"),
                "Alt+Enter", qsTr("Properties"), "Menu / Shift+F10", qsTr("Context menu"),
                "Alt+← → ↑", qsTr("Back / forward / up"), "Backspace", qsTr("Up one folder"), "Ctrl+D", qsTr("Bookmark folder")]
        delegate: Text {
            required property var modelData
            required property int index
            textFormat: Text.PlainText
            text: modelData
            color: index % 2 === 0 ? Theme.swaAccInk : Theme.swaTextSoft
            font.family: index % 2 === 0 ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
    }
}
