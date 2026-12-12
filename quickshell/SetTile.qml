// Nyxus Suxyn — a Settings HOME quick tile (v2 instrument family, 2026-11-25;
// mockup .tile): an etched plate cut 12 at TL/BR, a 32 px icon plate, a square
// 4 px status pip (lit = on), title, one dim line, optional pip meter.
//   SetTile { icon: "wifi"; title: "Wi-Fi"; value: "Home"; on: true; onActivated: ... }
// `icon` is a NyxIcon name; `glyph` (Font Awesome code point) still works when
// `icon` is empty.
import QtQuick
import QtQuick.Layouts

Item {
    id: tile
    property string icon: ""
    property string glyph: ""
    property string title: ""
    property string value: ""
    property bool on: true
    property real meter: -1            // 0..1 shows a bar
    signal activated()

    Layout.fillWidth: true
    Layout.preferredHeight: 112
    implicitWidth: 160
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: tile.title + " " + tile.value

    SetEtch { mx: Theme.mx
        anchors.fill: parent
        anchors.margins: -(Theme.hair * 4)
        cut: Theme.instChamferTile + Theme.hair * 4
        visible: tile.activeFocus
        edge: FaceKit.instFocus
        edgeWidth: Theme.hair * 2
        fill: "transparent"
        hi: "transparent"; lip: "transparent"
    }
    SetEtch { mx: Theme.mx
        anchors.fill: parent
        cut: Theme.instChamferTile
        fill: tileHov.hovered ? FaceKit.instWash : Qt.rgba(0, 0, 0, 0.20)
        edge: tileHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
    }
    HoverHandler { id: tileHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: { tile.forceActiveFocus(); tile.activated(); } }
    Keys.onReturnPressed: tile.activated()
    Keys.onSpacePressed: tile.activated()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s6
        spacing: Theme.s4

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Item {
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                SetEtch { mx: Theme.mx
                    anchors.fill: parent
                    cut: Theme.instChamferSm
                    edge: tile.on ? FaceKit.instLine : FaceKit.instLineSoft
                    fill: tile.on ? FaceKit.instWashHot : "transparent"
                    hi: "transparent"; lip: "transparent"
                }
                NyxIcon {
                    visible: tile.icon !== ""
                    anchors.centerIn: parent
                    name: tile.icon; size: 16
                    color: tile.on ? FaceKit.instLit : FaceKit.instMuted
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: tile.icon === ""
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: tile.glyph
                    font.family: Theme.fIcon
                    font.pixelSize: Theme.tBody
                    color: tile.on ? FaceKit.instLit : FaceKit.instMuted
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                visible: tile.meter < 0
                implicitWidth: Theme.px(4); implicitHeight: Theme.px(4)
                color: tile.on ? Theme.okMi : FaceKit.instDim
            }
        }

        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: tile.title
            font.family: Theme.fUi
            font.pixelSize: Theme.instTBody
            font.weight: Font.DemiBold
            color: FaceKit.text
            renderType: Theme.textRender
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            text: tile.value
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            color: FaceKit.instDim
            renderType: Theme.textRender
            elide: Text.ElideRight
        }
        SetPips {
            visible: tile.meter >= 0
            Layout.fillWidth: true
            pipH: 4
            frac: Math.max(0, Math.min(1, tile.meter))
            hot: tile.meter > 0.85
        }
    }
}
