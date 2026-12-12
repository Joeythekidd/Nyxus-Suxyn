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
    Layout.fillWidth: true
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
    }
    Item { Layout.fillWidth: true; Layout.minimumWidth: Theme.s4 }
    Text {
        renderType: Theme.textCrisp
        text: win.n(statLine.value)
        color: statLine.tone
        font.family: Theme.swaNum
        font.pixelSize: Theme.tCaption
        font.weight: statLine.strong ? Theme.wStrong : Font.Normal
        font.features: ({ "tnum": 1 })
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        clip: true
        // Keep the value column bounded without binding its maximum back
        // to the RowLayout width; that self-reference causes recursive
        // layout recalculation in Qt Quick Layouts.
        Layout.maximumWidth: 320
    }
}
