pragma ComponentBehavior: Bound
import QtQuick

// Original 80s-style poster card. Not a studio one-sheet.
Rectangle {
    id: card
    property string title: "STARLIGHT"
    property color neon: ContentPalette.magentaNeon2
    width: 320
    height: 480
    color: ContentPalette.purpleNight3
    border.color: card.neon
    border.width: 8

    Rectangle {
        anchors.fill: parent
        anchors.margins: 18
        color: Qt.rgba(card.neon.r, card.neon.g, card.neon.b, 0.18)
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.purpleNight1 }
            GradientStop { position: 1.0; color: card.neon }
        }
        Column {
            anchors.centerIn: parent
            spacing: 14
            Text {
                renderType: Theme.textCrisp
                text: card.title
                color: ContentPalette.magentaPale2
                font.pixelSize: 28
                font.letterSpacing: 3
                font.bold: true
                width: 260
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
            }
            Rectangle {
                width: 80
                height: 80
                radius: 40
                color: "transparent"
                border.color: ContentPalette.yellowNeon1
                border.width: 4
                anchors.horizontalCenter: parent.horizontalCenter
            }
        }
    }
}
