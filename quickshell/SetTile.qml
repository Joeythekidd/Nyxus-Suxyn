// Nyxus Suxyn — a Settings HOME quick tile on the real SetSlab material.
import QtQuick
import QtQuick.Layouts

Item {
    id: tile
    property string glyph: ""
    property string title: ""
    property string value: ""
    property bool on: true
    property real meter: -1            // 0..1 shows a bar
    signal activated()

    Layout.fillWidth: true
    Layout.preferredHeight: 112
    implicitWidth: 160

    SetSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1 }
    Rectangle {
        anchors.fill: parent
        radius: Theme.r2
        color: "transparent"
        border.width: 1
        border.color: Theme.soften(Theme.tokenAccentInteractive, tileHov.hovered ? 0.55 : 0)
        Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }
    }
    HoverHandler { id: tileHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: tile.activated() }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s6
        spacing: Theme.s3

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Rectangle {
                implicitWidth: 30; implicitHeight: 30
                radius: Theme.r1
                color: tile.on ? Theme.soften(Theme.paintLayers.glacier[3], 0.45)
                               : Theme.soften(Theme.text, 0.06)
                border.width: 1
                border.color: tile.on ? Theme.soften(Theme.tokenAccentInteractive, 0.55)
                                      : Theme.soften(Theme.lookSeam, 0.35)
                Text {
                    anchors.centerIn: parent
                    text: tile.glyph
                    font.family: Theme.fIcon
                    font.pixelSize: Theme.tBody
                    font.weight: Font.Black
                    color: tile.on ? Theme.tokenAccentPeak : Theme.textDim
                }
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                visible: tile.meter < 0
                implicitWidth: 8; implicitHeight: 8; radius: 4
                color: tile.on ? Theme.ok : Theme.textDim
            }
        }

        Text {
            Layout.fillWidth: true
            text: tile.title
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: Font.DemiBold
            color: Theme.text
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            text: tile.value
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            color: Theme.textDim
            elide: Text.ElideRight
        }
        Rectangle {
            visible: tile.meter >= 0
            Layout.fillWidth: true
            implicitHeight: 4
            radius: 2
            color: Theme.soften(Theme.text, 0.08)
            Rectangle {
                width: parent.width * Math.max(0, tile.meter)
                height: parent.height
                radius: 2
                color: tile.meter > 0.85 ? Theme.warn : Theme.tokenAccentInteractive
            }
        }
    }
}
