import ".."
import QtQuick
import QtQuick.Layouts

// WHERE A LIST WOULD STAND (T-0246): what became of it, in the middle of the room it would take. Still being read, could
// not be read, or read and empty: the page gives the sentence.
Item {
    id: wait
    property string text: ""
    Layout.fillWidth: true
    Layout.fillHeight: true
    implicitHeight: said.implicitHeight + 2 * Theme.s2
    Text {
        id: said
        renderType: Theme.textCrisp
        anchors.centerIn: parent
        width: Math.max(0, Math.min(wait.width - Theme.s5, Theme.typePx(420)))
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: wait.text
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
    }
}
