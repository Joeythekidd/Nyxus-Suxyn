import QtQuick
import ".."

// FieldMenu: the standard right-click menu for a text field (Cut, Copy, Paste,
// Select all). Put it INSIDE the field and point `target` at its TextInput /
// TextEdit:   SetField { FieldMenu { target: parent.inputItem } }
// Ctrl+A / C / V / X / Z already work in a focused TextInput; this adds the mouse route.
Item {
    id: fm
    property var target: null
    anchors.fill: parent
    z: 10
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: {
            var t = fm.target;
            if (!t) return;
            t.forceActiveFocus();
            var has = String(t.selectedText || "").length > 0;
            var ro = t.readOnly === true;
            // NO DISABLED ROWS (grammar 9c, owner ruling 2026-11-28): an action that cannot run
            // right now is not shown. Cut and Copy need a selection, Cut and Paste a field that
            // can be written, Select all something to select.
            var some = String(t.text || "").length > 0;
            var rows = [];
            if (has && !ro) rows.push({ label: qsTr("Cut"), action: function () { t.cut(); } });
            if (has)        rows.push({ label: qsTr("Copy"), action: function () { t.copy(); } });
            if (!ro)        rows.push({ label: qsTr("Paste"), action: function () { t.paste(); } });
            if (some) {
                if (rows.length > 0) rows.push({ separator: true });
                rows.push({ label: qsTr("Select all"), action: function () { t.selectAll(); } });
            }
            if (rows.length > 0)
                Menu.openAtPointer(rows, null, "", 0, 0);
        }
    }
}
