import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A compact labelled statistic for the dense grids.
Item {
    id: sc
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: Theme.swaText
    property string tip: ""
    Layout.fillWidth: true
    Layout.alignment: Qt.AlignTop          // T-0218: names stand level, with a second line under them or not
    implicitHeight: scCol.implicitHeight
    ColumnLayout {
        id: scCol
        width: parent.width
        spacing: 0
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: sc.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: sc.value
            color: sc.valueColor
            font.family: Theme.swaNum
            font.pixelSize: Theme.tBody
            font.weight: Font.DemiBold
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: sc.sub.length > 0
            textFormat: Text.PlainText
            text: sc.sub
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
    }
}
