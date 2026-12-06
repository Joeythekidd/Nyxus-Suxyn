import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A small hover hint (no new window: drawn in the app's own layer).
Rectangle {
    id: tt
    property string text: ""
    property bool shown: false
    visible: tt.shown && tt.text.length > 0 && ttDelay.ready
    z: 50
    x: 0
    y: parent ? parent.height + 4 : 0
    width: Math.min(300, ttText.implicitWidth + 16)
    height: ttText.implicitHeight + 10
    radius: Theme.r1
    color: Theme.soften(Theme.void_, 0.94)
    border.width: 1
    border.color: Theme.soften(Theme.washInk, 0.16)
    Text {
        id: ttText
        x: 8; y: 5
        width: 284
        textFormat: Text.PlainText
        text: tt.text
        wrapMode: Text.WordWrap
        color: Theme.text
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        renderType: Theme.textCrisp
    }
    Timer { id: ttDelay; property bool ready: false; interval: 600; running: tt.shown; onRunningChanged: if (!running) ready = false; onTriggered: ready = true }
}
