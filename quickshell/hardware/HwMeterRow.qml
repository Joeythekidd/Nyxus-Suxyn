import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Label · bar · value. The bar track is the accent at low alpha so an
// empty run reads as the channel the fill runs in, not a scuff — the same
// reasoning AppCard's meter carries (TRK-4149).
RowLayout {
    required property var win
    id: meterRow
    property string label: ""
    property string value: ""
    property real fill: 0
    property bool warn: false
    property int labelW: 52
    property int valueW: 70
    Layout.fillWidth: true
    spacing: Theme.s3
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(meterRow.label, meterRow.value) }
    Text {
        renderType: Theme.textCrisp
        Layout.preferredWidth: meterRow.labelW
        textFormat: Text.PlainText
        text: meterRow.label
        color: FaceKit.instDim
        font.family: Theme.swaNum
        font.pixelSize: Theme.tMicro
        font.features: ({ "tnum": 1 })
        elide: Text.ElideRight
        clip: true
    }
    SetPips {
        Layout.fillWidth: true
        Layout.preferredHeight: Theme.instPipH
        Layout.alignment: Qt.AlignVCenter
        frac: Math.max(0, Math.min(1, meterRow.fill))
        hot: meterRow.warn
    }
    Text {
        renderType: Theme.textCrisp
        Layout.preferredWidth: meterRow.valueW
        text: meterRow.value
        color: meterRow.warn ? win.magma : FaceKit.instMuted
        font.family: Theme.swaNum
        font.pixelSize: Theme.tMicro
        font.features: ({ "tnum": 1 })
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        clip: true
    }
}
