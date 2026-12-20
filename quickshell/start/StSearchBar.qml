import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// ══ search ═══════════════════════════════════════════════════
StGlassChip {
    id: stRoot
    required property var root
    property alias search: search
    Layout.fillWidth: true
    Layout.preferredHeight: 48
    focusLevel: search.activeFocus ? 1.0 : 0.0
    edging: 0.70

    HoverHandler { id: sbHov; cursorShape: Qt.IBeamCursor }
    // field-rest-edge-1212: the search field shows its shape at rest (a white hairline); focus lights the chip as before
    FieldRim { visible: Theme.mxBleed && !search.activeFocus; radius: stRoot.radius; hot: sbHov.hovered; focused: search.activeFocus }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s6
        anchors.rightMargin: Theme.s6
        spacing: Theme.s5

        Text {
            renderType: Theme.textCrisp
            text: "\uf002"
            font.family: Theme.fIcon
            Layout.alignment: Qt.AlignVCenter
            color: search.activeFocus ? root.iceInteractive : Theme.swMuted
            font.pixelSize: Theme.tBody
        }
        TextInput {
            renderType: Theme.textCrisp
            id: search
            Accessible.role: Accessible.EditableText
            Accessible.name: qsTr("Search apps, settings and files")
            Accessible.searchEdit: true
            // the highlighted result moves with the arrow keys while focus stays here: say which
            Accessible.description: root.kbApp() ? qsTr("Selected: %1").arg(root.kbApp().name || "") : ""
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            color: Theme.swTx
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            verticalAlignment: TextInput.AlignVCenter
            selectByMouse: true
            selectionColor: Theme.soften(root.iceInteractive, 0.45)
            clip: true
            onTextChanged: root.query = text
            onAccepted: root.acceptSearch()
            // The menu is opened by pointer or Super, so nothing
            // else claims the keyboard — take it, or the first
            // keystroke goes nowhere. Conditional since WIP-199:
            // two fields with `focus: true` in one scope would
            // race, and Daily's field must win when Daily shows.
            focus: !root.daily
            cursorDelegate: Rectangle {
                width: 2
                color: root.iceInteractive
                SequentialAnimation on opacity {
                    running: search.activeFocus
                    loops: Animation.Infinite
                    NumberAnimation { to: 0; duration: Theme.durBase }
                    NumberAnimation { to: 1; duration: Theme.durBase }
                }
            }
            Text {
                renderType: Theme.textCrisp
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Search applications, files and settings…")
                color: Theme.swDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                visible: search.text.length === 0
            }
        }
        // Was a decorative sliders glyph that did nothing. It is
        // the count of what you are looking at now, which is the
        // one fact a search field can honestly volunteer.
        Text {
            renderType: Theme.textCrisp
            text: root.searchCountLabel
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.letterSpacing: Theme.trackMicro
        }
    }
}
