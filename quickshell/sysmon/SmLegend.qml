import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A legend row for a chart: swatch · label · live value.
RowLayout {
    id: lg
    required property var win
    property string label: ""
    property string value: ""
    property color swatch: win.cTeal
    spacing: Theme.s2
    Rectangle {
        Layout.preferredWidth: 8
        Layout.preferredHeight: 8
        radius: 2
        color: lg.swatch
        Layout.alignment: Qt.AlignVCenter
    }
    Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: lg.label
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
    }
    Text {
        renderType: Theme.textCrisp
        visible: lg.value.length > 0
        text: lg.value
        color: Theme.swaText
        font.family: Theme.swaNum
        font.pixelSize: Theme.tCaption
        font.features: ({ "tnum": 1 })
    }
}
