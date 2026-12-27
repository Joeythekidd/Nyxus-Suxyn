import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: fiRoot
    required property var win
    property alias pickAcceptBtn: pickAcceptBtn
    visible: win.pickMode
    Layout.fillWidth: true
    spacing: Theme.s3
    Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: win.pickHint
        color: win.pickClash ? Theme.swaWeaveGlow : Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }
    SetButton {
        id: pickTypeBtn
        visible: win.pickFilters.length > 0
        icon: "filter"
        text: win.pickFilters[win.pickFilterAt] ? String(win.pickFilters[win.pickFilterAt].name) : qsTr("All files")
        onClicked: {
            var rows = [];
            for (var i = 0; i < win.pickFilters.length; i++)
                (function (n) {
                    var f = win.pickFilters[n];
                    rows.push({ label: String(f.name), check: n === win.pickFilterAt,
                                hint: f.globs.length && f.globs.length <= 3 ? f.globs.join(" ") : "",
                                action: function () { win.pickFilterAt = n; } });
                })(i);
            win.openMenuAt(pickTypeBtn, Qt.point(0, -8), rows, qsTr("File type"));
        }
    }
    SetButton {
        visible: win.pickKind !== "open"
        enabled: win.pickDir.length > 0
        icon: "plus"
        text: qsTr("New folder")
        onClicked: win.askNew("mkdir")
    }
    SetButton { text: qsTr("Cancel"); onClicked: win.finishPick(false) }
    SetButton {
        id: pickAcceptBtn
        text: win.pickButton
        primary: true
        // the name is already a file here: the red two-press button (the second press is the Yes)
        danger: win.pickClash
        confirmText: qsTr("Press again to replace")
        enabled: win.pickReady
        onClicked: win.pickAccepted(pickAcceptBtn.danger)
    }
}
