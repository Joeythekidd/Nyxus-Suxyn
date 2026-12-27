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
    property bool usage: false                   // T-0185: how much is used (a drive, memory, a processor): the one meter fill, its figure in the same copper
    property int labelW: 52
    property int valueW: 70
    property int labelElide: Text.ElideRight      // a path is cut in its middle: its end says which one it is
    Layout.fillWidth: true
    property bool shares: false                   // T-0246: a line of an HwRows, that takes its share of the list's height
    property bool quiet: false                    // the figure stays plain until the thing is nearly full
    property int step: 0                          // how it stands by the window's one rule (win.stepOf): 1 amber, 2 red
    // copper is the colour of what is used: a value that was not read, and a zero, stay plain
    readonly property bool calm: meterRow.quiet || meterRow.fill <= 0
    readonly property bool bad: meterRow.warn || meterRow.step === 2
    Layout.maximumHeight: meterRow.shares ? Number.POSITIVE_INFINITY : -1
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
        elide: meterRow.labelElide
        clip: true
    }
    SetPips {
        Layout.fillWidth: true
        Layout.preferredHeight: Theme.instPipH
        Layout.alignment: Qt.AlignVCenter
        frac: Math.max(0, Math.min(1, meterRow.fill))
        hot: meterRow.bad
        usage: meterRow.usage
    }
    Text {
        renderType: Theme.textCrisp
        Layout.preferredWidth: meterRow.valueW
        visible: meterRow.step === 0 && (!meterRow.calm || meterRow.warn)
        text: meterRow.value
        color: meterRow.usage && Theme.mxBleed ? (meterRow.warn ? Theme.lmBad : Theme.meterCopper) : meterRow.warn ? win.magma : FaceKit.instMuted
        font.family: Theme.swaNum
        font.pixelSize: Theme.tMicro
        font.features: ({ "tnum": 1 })
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        clip: true
    }
    // the same figure where it stands calm, and where it has reached its limit: then in the rule's own colour
    Text {
        renderType: Theme.textCrisp
        Layout.preferredWidth: meterRow.valueW
        visible: meterRow.step > 0 || (meterRow.calm && !meterRow.warn)
        text: meterRow.value
        color: meterRow.step === 2 ? Theme.swaDangerMi : meterRow.step === 1 ? Theme.swaWarnMi : FaceKit.instMuted
        font.family: Theme.swaNum
        font.pixelSize: Theme.tMicro
        font.features: ({ "tnum": 1 })
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        clip: true
    }
}
