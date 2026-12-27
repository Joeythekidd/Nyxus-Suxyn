import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "SmFit.js" as Fit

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
    // T-0215, the Overview beside its one large reading: a card there has room for more than a figure and a line.
    // `big` gives the figure the size of a card twice as tall; `note` is a second reading set at the far end of the
    // frame's line (memory: its share; graphics: its own memory); `meter` (0..1, below 0 = none) and `parts` draw
    // what fills under the graph, on a track that is the whole of it, wine into copper as every meter does (`parts`
    // are the shares that are in use, `partsShare` how much of the whole they are). All rest unless the page asks.
    property bool big: false
    property string note: ""
    property color noteColor: Theme.swaTextLabel
    property real meter: -1
    property bool meterFull: false
    property var parts: []
    property real partsShare: 0
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitHeight: 118
    readonly property bool hot: tlHov.hovered || tl.activeFocus
    // T-0218: a card that leads somewhere is a button, for the keyboard and a screen reader as for the pointer: it
    // says what it reads (its name, its figure, the second reading in its line), and Enter or Space opens its page.
    activeFocusOnTab: tl.tid.length > 0
    Accessible.role: tl.tid.length > 0 ? Accessible.Button : Accessible.StaticText
    Accessible.name: [tl.kicker, (tl.value + " " + tl.unit).trim(), tl.note].filter(function (x) { return x.length > 0; }).join(", ")
    Accessible.focusable: tl.tid.length > 0
    Accessible.onPressAction: if (tl.tid.length) tl.win.tab = tl.tid
    Keys.onPressed: function (ev) {
        if (tl.tid.length && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space)) { tl.win.tab = tl.tid; ev.accepted = true; }
    }
    // T-0215: the card is the Board's frame under the black glass: its name stands in the line, and the line takes the
    // state's colour when the reading needs attention. `frameGap` / `frameCapH` make room in the line for a thing of
    // the caller's own at its far end (the Overview's COOL / WARM / HOT word).
    readonly property bool framed: Theme.mxBleed
    property real frameGap: 0
    property int frameCapH: Theme.lhLabel
    readonly property alias frame: tlFrame
    FontMetrics { id: noteM; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
    BoardFrame {
        id: tlFrame
        anchors.fill: parent
        title: tl.kicker
        note: Fit.whole(tl.note, tlFrame.noteRoom - 1, noteM)          // whole, or not at all
        noteColor: tl.noteColor
        lit: tl.hot
        level: tl.level
        gapRight: tl.frameGap
        capH: tl.frameCapH
    }
    // T-0218: a framed card is its line and nothing else, as every framed card is; it answers the pointer by the line
    // alone. The plate drew its hover pool over the line and the card's name, so the card under the pointer lost both
    // (and in High contrast the plate's own edge stood inside the frame as a second outline).
    RoseFace { bare: Theme.mxBleed; SwaPlate {}
        visible: !tl.framed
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
        anchors.topMargin: tl.framed ? tlFrame.inset + Theme.s2 : Theme.s4
        spacing: 2
        AppCap { Layout.fillWidth: true; label: tl.kicker; visible: !tl.framed }
        RowLayout {
            spacing: 4
            Layout.fillWidth: true
            Text {
                Layout.alignment: Qt.AlignBaseline
                textFormat: Text.PlainText
                text: tl.value
                color: tl.level === 2 ? win.cHot : tl.level === 1 ? win.cWarmGlow : Theme.swaText
                font.family: Theme.swaNum
                font.pixelSize: Theme.tHead + (Theme.mxBleed ? (tl.big ? 19 : 9) : 5)
                font.weight: Theme.swaHeroW(Font.DemiBold)
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
            }
            Text {
                Layout.alignment: Qt.AlignBaseline
                Layout.fillWidth: true
                visible: tl.unit.length > 0
                textFormat: Text.PlainText
                text: tl.unit
                color: tl.big ? FaceKit.instMuted : FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: tl.big ? Theme.tBody : Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
        }
        SmParts {
            Layout.fillWidth: true
            all: tl.sub
            color: FaceKit.instMuted
            font.family: Theme.swaNum
            font.pixelSize: tl.big ? Theme.tCaption : Theme.tMicro
            font.features: ({ "tnum": 1 })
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
        MbBar {
            visible: tl.framed && tl.meter >= 0
            Layout.fillWidth: true
            Layout.preferredHeight: 6
            trackH: 4; meter: true
            value: Math.max(0, Math.min(1, tl.meter)); full: tl.meterFull
        }
        Item {
            visible: tl.framed && tl.parts.length > 0
            Layout.fillWidth: true
            implicitHeight: 6
            Rectangle { y: 1; width: parent.width; height: 4; radius: 2; color: Theme.mbTrk }
            SmStackBar { y: 1; visible: width >= 1; height: 4; width: Math.round(parent.width * Math.max(0, Math.min(1, tl.partsShare))); parts: tl.parts }
        }
    }
    FocusRing { anchors.fill: parent; active: tl.activeFocus; radius: Theme.rPlate }
}
