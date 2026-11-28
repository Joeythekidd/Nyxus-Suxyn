// Nyxus Suxyn — a settings TEXT FIELD.
//
// The one-line input the Settings pages kept writing by hand (a Pane, a
// hairline that lights on focus, a TextInput, a placeholder). Lifted out of
// the Keyboard shortcuts search so the Drives format form, the shortcut
// editor and the Store search all draw the same field in both looks: the
// paint is Theme's, so glacier and magma both come for free.
//
//     SetField {
//         placeholder: qsTr("Search…")
//         onEdited: page.query = text
//     }
//
// `text` is two-way: set it to fill the field, read it (or `edited`) to hear
// the user. `accepted` fires on Enter. `invalid` draws the warning seam — for
// a field whose value would be refused, said BEFORE the button is pressed.
// ── REDESIGN BUILD PHASE 2026-11-28 · the face, and the right-click menu ────
// The field's well is now the Start search field's (approved StartCard): a rounded well on the
// card, a hairline that turns to the accent when it has the caret. It replaces the etched,
// chamfered well with its inner shadow.
// INTERACTION_GAPS 15 / "gaps not on his list" 1: a text field had no right-click menu on any
// Settings page. It has one now (Cut / Copy / Paste / Select all, appkit/FieldMenu), added HERE so
// all of them get it. A caller that already hangs its own FieldMenu on the field keeps that one.
import QtQuick
import QtQuick.Layouts
import "./appkit"

Item {
    id: field

    property alias text: input.text
    property string placeholder: ""
    property bool invalid: false
    property bool numeric: false          // ports, sizes, hex: the mono face (fNum), left to right
    property int maximumLength: 32767
    property alias inputItem: input
    readonly property bool editing: input.activeFocus
    // a control that answers the right button itself: the row it sits on leaves that click to it (SetRow)
    readonly property bool ownsContextMenu: true

    signal edited(string text)
    signal accepted()

    Layout.fillWidth: true
    Layout.preferredHeight: Theme.instBtnH
    implicitWidth: 220
    implicitHeight: Theme.instBtnH

    function focusField() { input.forceActiveFocus(); }

    // focus ring: a 2-hair gap and a 2-hair ring OUTSIDE the cut (mockup .field:focus)
    SmoothRect {
        anchors.fill: parent
        radius: Theme.r1
        color: Theme.soften(Theme.void_, Theme.aBorder)
        border.width: input.activeFocus || field.invalid ? 2 : 1
        border.color: field.invalid ? Theme.danger
                    : input.activeFocus ? Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                    : Theme.soften(Theme.lookSeam, hh.hovered ? Theme.aFocus : Theme.aStrong)
    }
    // the built-in right-click menu, unless the caller brought one
    property bool _ownMenu: false
    Component.onCompleted: {
        for (var i = 0; i < field.children.length; i++) {
            var c = field.children[i];
            if (c && c !== builtinMenu && c.target !== undefined && String(c).indexOf("FieldMenu") >= 0) {
                field._ownMenu = true;
                break;
            }
        }
    }
    Loader {
        id: builtinMenu
        anchors.fill: parent
        z: 10
        active: !field._ownMenu
        sourceComponent: FieldMenu { target: input }
    }
    HoverHandler { id: hh; cursorShape: Qt.IBeamCursor }

    TextInput {
        renderType: Theme.textCrisp
        id: input
        // Tab reaches every field (lane 1, 2026-11-28): a TextInput is not in the Tab chain by default,
        // so no Settings text field could be reached from the keyboard
        activeFocusOnTab: field.enabled
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s5
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.text
        selectionColor: Theme.soften(Theme.tokenAccentInteractive, 0.45)
        selectedTextColor: Theme.text
        font.family: field.numeric ? Theme.fNum : Theme.fUi
        font.pixelSize: field.numeric ? Theme.tLabel : Theme.tBody
        selectByMouse: true
        clip: true
        maximumLength: field.maximumLength
        onTextEdited: field.edited(input.text)
        onAccepted: field.accepted()
        // a field that is not being edited shows the START of its text, as a desktop field does (it showed
        // the end, its first letters cut: the caret sits at the end after the text is set; KitGallery, round 2)
        onActiveFocusChanged: if (!input.activeFocus) input.cursorPosition = 0
        onTextChanged: if (!input.activeFocus) input.cursorPosition = 0
        Component.onCompleted: input.cursorPosition = 0

        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: input.text === "" && !input.activeFocus
            text: field.placeholder
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            elide: Text.ElideRight
        }
    }
}
