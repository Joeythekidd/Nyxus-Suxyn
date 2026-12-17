import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── DEEP components ─────────────────────────────────────────────
// A live tile: the figure, a line under it, and the last three minutes as
// a sparkline. Tap opens the page it summarises; right-click copies.
Item {
    required property var win
    id: lt
    property string kicker: ""
    property string value: "—"
    property string unit: ""
    property string sub: ""
    property var series: []
    property real lo: 0
    property real hi: 100
    property real meter: -1
    property bool warn: false
    property string go: ""
    property string tip: ""
    property bool lit: false                        // hw-hero-1212: lit from outside (its part in the drawing is pointed at)
    readonly property alias pointed: ltHov.hovered
    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.preferredWidth: 1
    HoverHandler { id: ltHov; cursorShape: lt.go.length ? Qt.PointingHandCursor : Qt.ArrowCursor }
    SetTooltip { mx: Theme.mx; visible: ltHov.hovered && lt.tip.length > 0; side: "above"; text: lt.tip; x: Theme.s4; y: -height - 6; z: 100 }
    TapHandler { onTapped: if (lt.go.length) { win.query = ""; win.tab = lt.go; } }
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(lt.kicker, lt.value + (lt.unit.length ? " " + lt.unit : "") + (lt.sub.length ? " · " + lt.sub : "")) }
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamfer
        edge: lt.warn ? win.heat : (ltHov.hovered || lt.lit ? FaceKit.instLine : FaceKit.instLineSoft)
        fill: ltHov.hovered || lt.lit ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34)
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s4
        anchors.leftMargin: Theme.s5
        spacing: Theme.s1
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: lt.kicker
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
            elide: Text.ElideRight
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            Text {
                renderType: Theme.textCrisp
                text: lt.value
                color: lt.warn ? win.heatGlow : Theme.swaText
                font.family: Theme.swaTech
                font.pixelSize: Theme.instTRead + 2
                font.weight: Theme.swaHeroW(Font.DemiBold)
                font.features: ({ "tnum": 1 })
            }
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignBaseline
                visible: lt.unit.length > 0
                text: lt.unit
                color: FaceKit.instMuted
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
            }
            Item { Layout.fillWidth: true }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: lt.sub
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 18
            SetSpark {
                anchors.fill: parent
                visible: !!lt.series && lt.series.length > 1
                values: lt.series
                lo: lt.lo
                hi: lt.hi
                hot: lt.warn
                on: lt.warn ? win.heat : FaceKit.instAcc
            }
            SetPips {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.instPipH
                visible: !!lt.series && lt.series.length < 2 && lt.meter >= 0
                frac: Math.max(0, Math.min(1, lt.meter))
                hot: lt.warn
            }
        }
    }
}
