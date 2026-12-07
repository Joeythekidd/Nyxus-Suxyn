import QtQuick

// RoseAct — a small action that used to be a bare word (the bar clock's card, the USB dock).
// Rose on: a small SetButton (a plate, hover, press, keyboard). Rose off: the same word as before, pixel for pixel.
//   RoseAct { text: qsTr("Open"); ink: Theme.litLook[0]; onTapped: ... }
Item {
    id: act
    property string text: ""
    property color ink: Theme.textValue            // the word's colours when rose is off
    property color inkHover: act.ink
    property string family: Qt.application.font.family
    property int px: 0                        // 0 = the default text size
    property int weight: Font.Normal
    property bool hand: true
    signal tapped()
    implicitWidth: face.item ? face.item.implicitWidth : 0
    implicitHeight: face.item ? face.item.implicitHeight : 0

    Loader {
        id: face
        sourceComponent: Theme.rose ? plate : word
    }
    Component { id: plate
        SetButton { small: true; text: act.text; onClicked: act.tapped() } }
    Component { id: word
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: act.text
            color: wordHov.hovered ? act.inkHover : act.ink
            font.family: act.family
            font.weight: act.weight
            Component.onCompleted: if (act.px > 0) font.pixelSize = Qt.binding(function () { return act.px; })
            HoverHandler { id: wordHov; enabled: act.hand; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: act.tapped() }
        } }
}
