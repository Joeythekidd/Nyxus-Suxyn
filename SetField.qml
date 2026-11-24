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
import QtQuick
import QtQuick.Layouts

Pane {
    id: field

    property alias text: input.text
    property string placeholder: ""
    property bool invalid: false
    property int maximumLength: 32767
    property alias inputItem: input
    readonly property bool editing: input.activeFocus

    signal edited(string text)
    signal accepted()

    Layout.fillWidth: true
    Layout.preferredHeight: 30
    implicitWidth: 220
    implicitHeight: 30
    elevation: 1
    radius: Theme.r1
    fill: Theme.soften(Theme.void_, 0.50)
    focusLevel: input.activeFocus ? 1.0 : 0.0

    function focusField() { input.forceActiveFocus(); }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        color: "transparent"
        border.width: 1
        border.color: field.invalid ? Theme.warn
                      : input.activeFocus ? Theme.paintLayers.glacier[0]
                      : Theme.soften(Theme.text, 0.14)
    }

    TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s4
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.text
        selectionColor: Theme.soften(Theme.tokenAccentInteractive, 0.45)
        selectedTextColor: Theme.text
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        selectByMouse: true
        clip: true
        maximumLength: field.maximumLength
        onTextEdited: field.edited(input.text)
        onAccepted: field.accepted()

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: input.text === "" && !input.activeFocus
            text: field.placeholder
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
            elide: Text.ElideRight
        }
    }
}
