import ".."
import QtQuick

// ── inline name editor (Explorer / Finder): F2, Rename… and New folder / New file edit the name IN the row ──
// Enter or Tab keeps it, Esc puts the old name back, a click on another row or the empty well keeps it.
// A refused name (taken, "/", no permission) stays open with the reason under the box. The text being typed
// lives on the pane (pn.editText), so a folder refresh that rebuilds the row never loses it.
SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.92); SwaPool {}
    id: ne
    required property var win
    required property var pn
    required property string path
    property bool centred: false             // grid view: the name sits centred under the tile
    readonly property bool on: pn.editPath.length > 0 && pn.editPath === ne.path
    visible: ne.on
    z: 10
    height: 28
    radius: Theme.r1
    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.92)
    border.width: Theme.hair
    border.color: Theme.mxBleed ? Theme.swaRing(pn.editErr.length ? Theme.soften(Theme.swaDangerMi, 0.9) : Theme.soften(Theme.swaAccFill, Theme.aFocus)) : pn.editErr.length ? Theme.soften(Theme.swaDangerMi, 0.9) : Theme.soften(Theme.swaAccFill, Theme.aFocus)
    Accessible.role: Accessible.EditableText
    Accessible.name: qsTr("New name")
    onOnChanged: if (ne.on) Qt.callLater(ne.begin)
    Component.onCompleted: if (ne.on) Qt.callLater(ne.begin)
    function begin() {
        if (!ne.on) return;
        if (!pn.editText.length) pn.editText = win.baseName(ne.path);
        neInput.text = pn.editText;
        neInput.forceActiveFocus();
        // a file: the name without its extension is selected (type to replace, the ".txt" stays); a folder: all of it
        var t = neInput.text, dot = t.lastIndexOf(".");
        var e = pn.entryOf(ne.path);
        if (pn.editFresh && dot > 0 && !(e && e.dir)) neInput.select(0, dot);
        else if (pn.editFresh) neInput.selectAll();
        pn.editFresh = false;
    }
    // field-rest-ok: the inline rename box is only open while editing and draws its own ring (border.color swaRing) the whole time
    TextInput {
        id: neInput
        anchors.fill: parent
        anchors.leftMargin: Theme.s2
        anchors.rightMargin: Theme.s2
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: ne.centred ? TextInput.AlignHCenter : TextInput.AlignLeft
        color: Theme.swaTextValue
        selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
        selectedTextColor: Theme.swaTextValue
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
        clip: true
        selectByMouse: true
        onTextEdited: { pn.editText = neInput.text; pn.editErr = ""; }
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Tab) {
                win.commitInline(pn); ev.accepted = true;
            } else if (ev.key === Qt.Key_Escape) {
                win.cancelInline(pn); ev.accepted = true;
            }
        }
    }
    // why the name was refused, right under the box
    SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.96); SwaPool {}
        visible: ne.on && pn.editErr.length > 0
        anchors.top: parent.bottom
        anchors.topMargin: 2
        anchors.left: parent.left
        width: Math.max(parent.width, neErr.implicitWidth + 2 * Theme.s3)
        height: neErr.implicitHeight + Theme.s2 * 2
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.96)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaDangerMi, 0.7)
        Text {
            id: neErr
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: pn.editErr
            color: Theme.swaDangerMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
    }
}
