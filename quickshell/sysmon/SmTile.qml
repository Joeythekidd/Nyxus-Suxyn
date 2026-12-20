import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// Overview tile: what, how much now, a sub line, and the range's history.
Item {
    id: tl
    required property var win
    property string kicker: ""
    property string value: ""
    property string unit: ""
    property string sub: ""
    property string tid: ""
    property var series: []
    property real yMax: 100
    property real floorMax: 1
    property var fmt: null
    property int level: 0
    property string emptyText: qsTr("gathering…")
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitHeight: 118
    readonly property bool hot: tlHov.hovered
    RoseFace { bare: Theme.mxBleed; SwaPlate {}
        roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: tl.hot; heat: tl.level > 0
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaText, tl.hot ? Theme.aWash : Theme.aFaint)
        border.width: 1
        border.color: tl.level === 2 ? Theme.soften(win.cHot, 0.6) : tl.level === 1 ? Theme.soften(win.cWarmGlow, 0.5)
                    : Theme.soften(tl.hot ? win.accentFocus : Theme.swaText, tl.hot ? 0.5 : Theme.aWash)
    }
    HoverHandler { id: tlHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { id: rfTap1; onTapped: if (tl.tid.length) win.tab = tl.tid }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s4
        spacing: 2
        AppCap { Layout.fillWidth: true; label: tl.kicker }
        RowLayout {
            spacing: 4
            Layout.fillWidth: true
            Text {
                Layout.alignment: Qt.AlignBaseline
                text: tl.value
                color: tl.level === 2 ? win.cHot : tl.level === 1 ? win.cWarmGlow : Theme.swaText
                font.family: Theme.swaNum
                font.pixelSize: Theme.tHead + (Theme.mxBleed ? 9 : 5)
                font.weight: Theme.swaHeroW(Font.DemiBold)
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
            }
            Text {
                Layout.alignment: Qt.AlignBaseline
                Layout.fillWidth: true
                visible: tl.unit.length > 0
                text: tl.unit
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: tl.sub
            color: FaceKit.instMuted
            font.family: Theme.swaNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        SmChart { win: tl.win;
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 2
            axis: false
            series: tl.series
            yMax: tl.yMax
            floorMax: tl.floorMax
            fmt: tl.fmt
            emptyText: tl.emptyText
        }
    }
}
