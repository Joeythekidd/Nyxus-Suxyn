import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Label · segmented meter · readout, in one aligned row.
Item {
    id: mt
    property string label: ""
    property real value: 0
    property string readout: ""
    property bool useOverride: false
    property color overrideColor: "transparent"
    property int labelW: 92
    property int readW: 84
    Layout.fillWidth: true
    implicitHeight: 20
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: mt.labelW
            Layout.maximumWidth: mt.labelW
            textFormat: Text.PlainText
            text: mt.label
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        SetPips {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.instPipH
            Layout.alignment: Qt.AlignVCenter
            frac: Math.max(0, Math.min(1, mt.value))
            hot: !mt.useOverride && mt.value >= 0.85
            on: mt.useOverride ? mt.overrideColor : FaceKit.instAcc
        }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: mt.readW
            Layout.maximumWidth: mt.readW
            textFormat: Text.PlainText
            text: mt.readout
            color: Theme.swaText
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
        }
    }
}
