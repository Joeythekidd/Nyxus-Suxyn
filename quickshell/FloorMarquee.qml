pragma ComponentBehavior: Bound
import QtQuick

// NOW PLAYING board: movies left, games right, clock in the middle.
Rectangle {
    id: board
    width: 1024
    height: 220
    color: ContentPalette.violetNight14
    border.width: 6
    border.color: ContentPalette.magentaNeon2

    Row {
        anchors.fill: parent
        anchors.margins: 14
        spacing: 12

        Rectangle {
            width: 380
            height: parent.height
            color: ContentPalette.magentaNight
            border.color: ContentPalette.magentaNeon2
            border.width: 3
            Column {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    renderType: Theme.textCrisp
                    text: "LEFT SIDE"
                    color: ContentPalette.magentaNeon2
                    font.pixelSize: 22
                    font.letterSpacing: 3
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    text: "FOR MOVIES"
                    color: ContentPalette.pinkPale1
                    font.pixelSize: 28
                    font.bold: true
                    font.letterSpacing: 2
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }

        Rectangle {
            width: 196
            height: parent.height
            color: ContentPalette.indigoDustyNight2
            border.color: ContentPalette.cyanNeon1
            border.width: 3
            radius: 8
            Column {
                anchors.centerIn: parent
                spacing: 4
                Text {
                    renderType: Theme.textCrisp
                    id: clk
                    text: Qt.formatTime(new Date(), "hh:mm")
                    color: ContentPalette.cyanNeon1
                    font.pixelSize: 44
                    font.bold: true
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    text: "NOW"
                    color: ContentPalette.yellowNeon1
                    font.pixelSize: Theme.typePx(16)
                    font.letterSpacing: 4
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
            Timer {
                interval: 15000
                running: true
                repeat: true
                onTriggered: clk.text = Qt.formatTime(new Date(), "hh:mm")
            }
        }

        Rectangle {
            width: 380
            height: parent.height
            color: ContentPalette.skyNight1
            border.color: ContentPalette.cyanNeon1
            border.width: 3
            Column {
                anchors.centerIn: parent
                spacing: 6
                Text {
                    renderType: Theme.textCrisp
                    text: "RIGHT SIDE"
                    color: ContentPalette.cyanNeon1
                    font.pixelSize: 22
                    font.letterSpacing: 3
                    anchors.horizontalCenter: parent.horizontalCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    text: "FOR ARCADE GAMES"
                    color: ContentPalette.cyanPale
                    font.pixelSize: 26
                    font.bold: true
                    font.letterSpacing: 1
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}
