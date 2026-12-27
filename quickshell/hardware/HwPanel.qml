import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── shared instrument panel ─────────────────────────────────────────
// The same glass body AppCard wears, but with a header and a content slot
// instead of one big number — so every dense section on every tab is cut
// from one cloth and follows both looks for free. Children fill `body`.
Item {
    id: panel
    property string kicker: ""
    property string trailing: ""
    property string pipKind: ""
    property bool live: false
    property bool bare: false                      // only a sentence in it (nothing was read): the body takes the rest, else the header drifts
    property real bodySpacing: Theme.s2
    default property alias content: bodyCol.data
    Layout.fillWidth: true
    implicitHeight: 120
    clip: true
    readonly property bool hot: panelHov.hovered
    // how tall the panel must be to show everything in it (a list that scrolls counts as nothing: it scrolls)
    readonly property real needH: panelCol.implicitHeight + 2 * Theme.s5
    // the same without a pixel over, for a card that is to be exactly as tall as what it holds (T-0246: a frame's name
    // stands in its line, so nothing is kept free above it)
    readonly property real snugH: panelCol.implicitHeight + Theme.s5 + (panel.headed ? 0 : Theme.s5)
    HoverHandler { id: panelHov }
    // T-0215: under the black glass the card is the Control Board's frame on the window's one glass: its name and its
    // trailing word stand in the line, its state light before the name. The other looks keep the etched plate.
    readonly property bool framed: Theme.mxBleed
    readonly property bool headed: panel.framed && panel.kicker.length > 0
    BoardFrame {
        id: panelFrame
        anchors.fill: parent
        title: panel.kicker
        note: panel.trailing
        lit: panel.hot
        titleIndent: panel.kicker.length > 0 && panel.pipKind.length > 0 ? panelPip.width + Theme.s3 : 0
    }
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        visible: !panel.framed
        anchors.fill: parent
        cut: Theme.instChamfer
        edge: panel.hot ? FaceKit.instLine : FaceKit.instLineSoft
        fill: FaceKit.a(Theme.swaVoid, 0.34)
    }
    ColumnLayout {
        id: panelCol
        anchors.fill: parent
        anchors.margins: Theme.s5
        anchors.topMargin: panel.headed ? 0 : Theme.s5
        spacing: Theme.s3
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: false                    // never taller than its line: the mark stands beside the name
            Layout.preferredHeight: panel.headed ? panelFrame.capH : -1
            Layout.leftMargin: panel.headed ? panelFrame.lead - Theme.s5 : 0
            visible: panel.kicker.length > 0
            spacing: Theme.s3
            StatusPip { mx: Theme.mx
                id: panelPip
                color: Theme.swaPipInk(kind)
                visible: panel.pipKind.length > 0
                kind: panel.pipKind
                pulse: panel.live
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                opacity: panel.framed ? 0 : 1
                text: panel.kicker
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                visible: panel.trailing.length > 0
                opacity: panel.framed ? 0 : 1
                text: panel.trailing
                color: FaceKit.instMuted
                font.family: Theme.swaNum
                font.pixelSize: Theme.tMicro
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                clip: true
            }
        }
        ColumnLayout {
            id: bodyCol
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.maximumHeight: panel.bare ? Number.POSITIVE_INFINITY : -1
            spacing: panel.bodySpacing
        }
    }
}
