import ".."
import QtQuick
import QtQuick.Layouts

// One reading over time inside a larger card (T-0218): its name and its figure on one line, its own graph under them,
// and one more word where the reading has one (its limit, or why there is none). No frame of its own: the card has one.
ColumnLayout {
    id: tr
    required property var win
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: Theme.swaText
    property bool lines: false              // a narrow card stands the name over the figure; the page says so to all that stand side by side
    property var series: []
    property real yMax: 0
    property real floorMax: 1
    property var fmt: null
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    spacing: Theme.s1
    GridLayout {
        id: line
        Layout.fillWidth: true
        columns: tr.lines ? 1 : 3
        columnSpacing: Theme.s3; rowSpacing: 0
        readonly property bool fits: !tr.lines && more.implicitWidth <= line.width - nameT.implicitWidth - fig.implicitWidth - 2 * line.columnSpacing
        HoverHandler { id: lineHov }
        Text {
            id: nameT
            Layout.alignment: Qt.AlignBaseline
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: tr.label
            font.capitalization: Font.AllUppercase
            color: FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold; font.letterSpacing: Theme.trackMicro
            SmToolTipLite { y: -height - 4; text: tr.sub; shown: lineHov.hovered && !line.fits && tr.sub.length > 0 }
        }
        Text {
            id: more
            visible: !tr.lines
            Layout.alignment: Qt.AlignBaseline
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            opacity: line.fits ? 1 : 0          // whole, or not at all: then it is told under the pointer
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: tr.sub
            color: FaceKit.instDim
            font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
        Text {
            id: fig
            Layout.alignment: Qt.AlignBaseline
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: tr.value
            color: tr.valueColor
            font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
            font.pixelSize: Theme.tHead; font.weight: Theme.swaHeroW(Font.DemiBold)
        }
    }
    SmChart {
        win: tr.win
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 24
        axis: false
        series: tr.series
        yMax: tr.yMax; floorMax: tr.floorMax
        fmt: tr.fmt
        emptyText: ""
    }
}
