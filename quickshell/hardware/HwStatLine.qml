import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Label on the left, value on the right — the spec-sheet row. Missing
// values fall to an em dash rather than an empty gap, so an absent field
// reads as "unavailable" and never as blank-that-might-be-zero.
RowLayout {
    required property var win
    id: statLine
    property string label: ""
    property string value: ""
    property color tone: Theme.swaText
    property bool strong: false
    // T-0246: where the line is long the value stands beside its name, in one column with the lines above and below it, as
    // on the Overview: a name at one end and its value at the other left a hole of half a window between them
    property bool near: statLine.width >= 300
    property real nameW: Math.min(Theme.typePx(132), statLine.width * 0.38)
    property bool shares: false                   // T-0246: a line of an HwRows that also holds meter rows: as high as they are
    Layout.fillWidth: true
    Layout.maximumHeight: statLine.shares ? Number.POSITIVE_INFINITY : -1
    spacing: Theme.s4
    // Phase 10: every figure can be copied (right-click)
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(statLine.label, win.n(statLine.value)) }
    Text {
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        text: statLine.label
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        elide: Text.ElideRight
        clip: true
        Layout.preferredWidth: statLine.near ? statLine.nameW : -1
        Layout.maximumWidth: statLine.near ? statLine.nameW : Number.POSITIVE_INFINITY
    }
    Text {
        renderType: Theme.textCrisp
        text: win.n(statLine.value)
        color: statLine.tone
        font.family: Theme.swaNum
        font.pixelSize: Theme.tCaption
        font.weight: statLine.strong ? Theme.wStrong : Font.Normal
        font.features: ({ "tnum": 1 })
        horizontalAlignment: statLine.near ? Text.AlignLeft : Text.AlignRight
        // T-0246: the value takes what its name leaves, and a long one goes on to a second line. It had a width of its own
        // that nothing could make smaller: in a narrow card one long address pushed every value of the list over the edge.
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        Layout.fillWidth: true
        Layout.minimumWidth: 0
    }
}
