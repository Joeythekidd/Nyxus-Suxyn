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
    property real bodySpacing: Theme.s2
    default property alias content: bodyCol.data
    Layout.fillWidth: true
    implicitHeight: 120
    clip: true
    readonly property bool hot: panelHov.hovered
    HoverHandler { id: panelHov }
    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamfer
        edge: panel.hot ? FaceKit.instLine : FaceKit.instLineSoft
        fill: FaceKit.a(Theme.swaVoid, 0.34)
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s5
        spacing: Theme.s3
        RowLayout {
            Layout.fillWidth: true
            visible: panel.kicker.length > 0
            spacing: Theme.s3
            StatusPip { mx: Theme.mx
                color: Theme.swaPipInk(kind)
                visible: panel.pipKind.length > 0
                kind: panel.pipKind
                pulse: panel.live
                Layout.alignment: Qt.AlignVCenter
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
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
            spacing: panel.bodySpacing
        }
    }
}
