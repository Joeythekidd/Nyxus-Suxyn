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
            Menu.openAtPointer([
                { label: qsTr("Cut"), enabled: has && !ro, action: function () { t.cut(); } },
                { label: qsTr("Copy"), enabled: has, action: function () { t.copy(); } },
                { label: qsTr("Paste"), enabled: !ro, action: function () { t.paste(); } },
                { separator: true },
                { label: qsTr("Select all"), enabled: String(t.text || "").length > 0, action: function () { t.selectAll(); } }
            ], null, "", 0, 0);
        }
    }
}
