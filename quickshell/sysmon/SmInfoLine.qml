import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "SmFit.js" as Fit

// One fact of a list: its name, what it is, and what else there is to say about it.
// T-0218: what it is comes first. In a narrow card a value made of parts tells those that fit, and what is said beside it
// stands there whole or not at all; the pointer over the line then tells all of it.
Item {
    id: il
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: Theme.swaText
    property int labelW: Math.round(Math.min(Theme.typePx(112), Math.max(Theme.typePx(84), il.width * 0.4)))
    readonly property bool less: val.truncated || val.text !== il.value || il.sub.length > 0 && !more.visible
    HoverHandler { id: ilHov; enabled: il.less }
    FontMetrics { id: valM; font: val.font }
    Layout.fillWidth: true
    implicitHeight: 20
    z: ilHov.hovered ? 1 : 0          // its hint stands over the lines beside it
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
            id: val
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: Fit.parts(il.value, il.width - il.labelW - Theme.s3, valM)
            color: il.valueColor
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            elide: Text.ElideMiddle
        }
        Text {
            id: more
            renderType: Theme.textCrisp
            visible: il.sub.length > 0 && more.implicitWidth + 2 <= il.width - il.labelW - val.implicitWidth - 2 * Theme.s3          // 2: the layout sets whole pixels, and a value a hair short of room would lose its end
            textFormat: Text.PlainText
            text: il.sub
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
    }
    SmToolTipLite {
        // under the line, or over it where the list ends
        y: il.y + il.height + height + 8 > il.parent.height ? -height - 4 : il.height + 4
        text: il.sub.length ? il.value + " · " + il.sub : il.value
        shown: ilHov.hovered && il.less
    }
}
