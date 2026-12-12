pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: ticker
    property var items: []
    property color rim: CardsTheme.neonCyan
    implicitHeight: 86
    clip: true
    signal activated(var item)

    SequentialAnimation on rim {
        running: !Prefs.reducedMotion && Bus.cardsOpen
        loops: Animation.Infinite
        ColorAnimation { to: CardsTheme.neonCyan; duration: 1600 }
        ColorAnimation { to: CardsTheme.neonMagenta; duration: 1600 }
        ColorAnimation { to: CardsTheme.neonAmber; duration: 1600 }
    }

    Rectangle {
        anchors.fill: parent
        radius: CardsTheme.radius
        color: CardsTheme.cardBackground
        border.width: CardsTheme.borderW
        border.color: ticker.rim
        Behavior on border.color { ColorAnimation { duration: 180 } }
    }

    Text {
        renderType: Theme.textCrisp
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: 8
        text: "WHAT'S HOT"
        color: CardsTheme.neonCyan
        font.pixelSize: Theme.typePx(10)
        font.letterSpacing: 2
        font.bold: true
        z: 2
    }

    ListView {
        id: rail
        anchors.fill: parent
        anchors.topMargin: 24
        anchors.margins: 8
        orientation: ListView.Horizontal
        spacing: 10
        clip: true
        model: ticker.items
        boundsBehavior: Flickable.StopAtBounds
        interactive: true

        Timer {
            interval: 28
            running: Bus.cardsOpen && rail.contentWidth > rail.width && ticker.items && ticker.items.length > 2
            repeat: true
            onTriggered: {
                rail.contentX += 0.55;
                if (rail.contentX >= rail.contentWidth - rail.width)
                    rail.contentX = 0;
            }
        }

        delegate: Rectangle {
            id: chip
            required property var modelData
            required property int index
            width: 228
            height: 48
            radius: 8
            clip: true
            color: Qt.rgba(0, 0, 0, 0.28)
            property color edge: CardsTheme.neonAmber
            border.width: 2
            border.color: chip.edge

            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: ticker.activated(chip.modelData) }

            SequentialAnimation on edge {
                running: !Prefs.reducedMotion && Bus.cardsOpen
                loops: Animation.Infinite
                PauseAnimation { duration: (chip.index % 5) * 180 }
                ColorAnimation { to: CardsTheme.neonCyan; duration: 1400 }
                ColorAnimation { to: CardsTheme.neonMagenta; duration: 1400 }
                ColorAnimation { to: CardsTheme.neonAmber; duration: 1400 }
            }

            RowLayout {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 8
                Image {
                    source: chip.modelData.image_small || ""
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 44
                    Layout.maximumWidth: 32
                    Layout.maximumHeight: 44
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    clip: true
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: chip.modelData.name || ""
                        color: CardsTheme.textPrimary
                        font.pixelSize: Theme.typePx(12)
                        font.bold: true
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: "$" + Number(chip.modelData.raw_market || 0).toFixed(2)
                              + (chip.modelData.pct_7d != null
                                 ? ("  " + (chip.modelData.pct_7d > 0 ? "+" : "")
                                    + Number(chip.modelData.pct_7d).toFixed(1) + "%")
                                 : "")
                        color: (chip.modelData.pct_7d || 0) > 0.05 ? CardsTheme.successGreen
                             : ((chip.modelData.pct_7d || 0) < -0.05 ? CardsTheme.dangerRed : CardsTheme.textMuted)
                        font.pixelSize: Theme.typePx(11)
                    }
                }
            }
        }
    }
}
