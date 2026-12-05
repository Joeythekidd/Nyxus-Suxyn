pragma ComponentBehavior: Bound
import QtQuick

// NYXUS ARCADE — hero marquee over the island.
Rectangle {
    id: hero
    width: 1024
    height: 280
    color: ContentPalette.violetNight14
    border.width: 8
    border.color: ContentPalette.magentaNeon2

    Rectangle {
        anchors.fill: parent
        anchors.margins: 10
        color: "transparent"
        border.width: 3
        border.color: ContentPalette.cyanNeon1
    }

    Column {
        anchors.centerIn: parent
        spacing: 6
        Text {
            renderType: Theme.textCrisp
            text: "BLAST"
            color: ContentPalette.magentaNeon2
            font.pixelSize: 92
            font.letterSpacing: 18
            font.bold: true
            anchors.horizontalCenter: parent.horizontalCenter
            style: Text.Outline
            styleColor: ContentPalette.pinkDark2
        }
        Text {
            renderType: Theme.textCrisp
            text: "FROM THE PAST"
            color: ContentPalette.yellowNeon1
            font.pixelSize: 48
            font.letterSpacing: 10
            font.bold: true
            anchors.horizontalCenter: parent.horizontalCenter
            style: Text.Outline
            styleColor: ContentPalette.amberDark
        }
    }
}
