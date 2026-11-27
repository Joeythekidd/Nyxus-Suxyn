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

Item {
    id: field

    property alias text: input.text
    property string placeholder: ""
    property bool invalid: false
    property bool numeric: false          // ports, sizes, hex: the mono face (fNum), left to right
    property int maximumLength: 32767
    property alias inputItem: input
    readonly property bool editing: input.activeFocus

    signal edited(string text)
    signal accepted()

    Layout.fillWidth: true
    Layout.preferredHeight: Theme.instBtnH
    implicitWidth: 220
    implicitHeight: Theme.instBtnH

    function focusField() { input.forceActiveFocus(); }

    // focus ring: a 2-hair gap and a 2-hair ring OUTSIDE the cut (mockup .field:focus)
    SetEtch {
        anchors.fill: parent
        anchors.margins: -(Theme.hair * 4)
        cut: 8 + Theme.hair * 4
        visible: input.activeFocus
        edge: FaceKit.a(FaceKit.instFocus, 0.70)
        edgeWidth: Theme.hair * 2
        fill: "transparent"
        hi: "transparent"; lip: "transparent"
    }
    SetEtch {
        anchors.fill: parent
        cut: 8
        fill: Qt.rgba(0, 0, 0, 0.32)
        edge: field.invalid ? Theme.danger
              : input.activeFocus ? FaceKit.instLit
              : hh.hovered ? FaceKit.a(FaceKit.instAcc, 0.60) : FaceKit.instLine
        hi: "transparent"; lip: "transparent"
    }
    // the well: a 2-hair dark shadow under the top edge
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 8; anchors.topMargin: Theme.hair
        height: Theme.hair * 2
        color: Qt.rgba(0, 0, 0, 0.45)
    }
    HoverHandler { id: hh; cursorShape: Qt.IBeamCursor }

    TextInput {
        renderType: Theme.textCrisp
        id: input
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s5
        verticalAlignment: TextInput.AlignVCenter
        color: FaceKit.text
        selectionColor: Theme.soften(Theme.tokenAccentInteractive, 0.45)
        selectedTextColor: Theme.text
        font.family: field.numeric ? Theme.fNum : Theme.fUi
        font.pixelSize: field.numeric ? Theme.instTCap : Theme.instTBody
        selectByMouse: true
        clip: true
        maximumLength: field.maximumLength
        onTextEdited: field.edited(input.text)
        onAccepted: field.accepted()

        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            visible: input.text === "" && !input.activeFocus
            text: field.placeholder
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTBody
            elide: Text.ElideRight
        }
    }
}
