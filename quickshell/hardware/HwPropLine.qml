import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// A property row in a detail pane: label column, value that wraps, right-click copies.
Item {
    required property var win
    id: pl
    property string label: ""
    property string value: ""
    property bool warn: false
    // T-0246: a line given more height than its words need keeps them in its middle
    readonly property real air: Math.max(2, Math.round((pl.height - plVal.implicitHeight) / 2))
    Layout.fillWidth: true
    implicitHeight: Math.max(20, plVal.implicitHeight + 4)
    HoverHandler { id: plHov }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(pl.label, pl.value) }
    TapHandler { onDoubleTapped: win.copyText(pl.value) }
    RoseFace {
        plain: true; asRow: true; hot: plHov.hovered
        anchors.fill: parent
        anchors.leftMargin: -Theme.s2
        anchors.rightMargin: -Theme.s2
        radius: 3
        color: plHov.hovered ? FaceKit.instWash : "transparent"
    }
    Text {
        renderType: Theme.textCrisp
        id: plLab
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.topMargin: pl.air
        width: Math.min(150, parent.width * 0.36)
        textFormat: Text.PlainText
        text: pl.label
        color: FaceKit.instDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        // beside a value of two lines a long name has two lines as well
        wrapMode: Text.WordWrap
        maximumLineCount: Math.min(2, plVal.lineCount)
        elide: Text.ElideRight
    }
    Text {
        renderType: Theme.textCrisp
        id: plVal
        anchors.left: plLab.right
        anchors.leftMargin: Theme.s3
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: pl.air
        text: win.n(pl.value)
        color: pl.warn ? win.heatGlow : Theme.swaText
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: Theme.tCaption
        wrapMode: Text.Wrap                       // between words; only a word longer than the line is broken
    }
}
