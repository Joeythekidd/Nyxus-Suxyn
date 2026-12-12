import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// The family's quiet card (Weather's Panel): caption + optional note.
Item {
    id: pnl
    property string title: ""
    property string note: ""
    property color noteColor: Theme.swaTextDim
    property int pad: Theme.s5
    default property alias body: inner.data
    property alias trailing: trail.data
    Layout.fillWidth: true
    clip: true
    implicitHeight: pnl.pad * 2 + head.height + Theme.s3 + inner.implicitHeight
    RoseFace {
        asWell: true; roseRadius: Theme.rPlate
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
        border.width: 1
        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
    }
    RowLayout {
        id: head
        x: pnl.pad; y: pnl.pad
        width: parent.width - 2 * pnl.pad
        height: Math.max(Theme.lhLabel, trail.implicitHeight)
        spacing: Theme.s3
        AppCap { Layout.fillWidth: true; label: pnl.title }
        Text {
            visible: pnl.note.length > 0
            textFormat: Text.PlainText
            text: pnl.note
            color: pnl.noteColor
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
            elide: Text.ElideRight
            Layout.maximumWidth: 260
        }
        RowLayout { id: trail; spacing: Theme.s2 }
    }
    ColumnLayout {
        id: inner
        x: pnl.pad
        y: pnl.pad + head.height + Theme.s3
        width: parent.width - 2 * pnl.pad
        height: Math.max(0, pnl.height - 2 * pnl.pad - head.height - Theme.s3)
        spacing: Theme.s3
    }
}
