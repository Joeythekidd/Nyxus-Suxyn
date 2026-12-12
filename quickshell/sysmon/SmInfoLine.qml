import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes


Item {
    id: il
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: Theme.swaText
    property int labelW: 112
    Layout.fillWidth: true
    implicitHeight: 20
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: il.labelW
            Layout.maximumWidth: il.labelW
            textFormat: Text.PlainText
            text: il.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: il.value
            color: il.valueColor
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            elide: Text.ElideMiddle
        }
        Text {
            renderType: Theme.textCrisp
            visible: il.sub.length > 0
            Layout.maximumWidth: 200
            textFormat: Text.PlainText
            text: il.sub
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
    }
}
