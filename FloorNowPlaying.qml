pragma ComponentBehavior: Bound
import QtQuick

// Nyxus Media now-playing card — texture for the lobby screens.
Rectangle {
    id: card
    width: 640
    height: 360
    color: ContentPalette.violetNight14

    Image {
        anchors.fill: parent
        source: MediaSource.artUrl
        fillMode: Image.PreserveAspectCrop
        opacity: MediaSource.artUrl.length > 0 ? 0.55 : 0
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: ContentPalette.violetNightAAA }
            GradientStop { position: 1.0; color: ContentPalette.violetNightAEE }
        }
    }

    Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28
        spacing: 8
        Text {
            renderType: Theme.textCrisp
            text: "NYXUS MEDIA"
            color: ContentPalette.cyanNeon1
            font.pixelSize: Theme.typePx(18)
            font.letterSpacing: 4
        }
        Text {
            renderType: Theme.textCrisp
            text: MediaSource.displayTitle.length ? MediaSource.displayTitle : "Library"
            color: ContentPalette.yellowNeon1
            font.pixelSize: 32
            font.bold: true
            width: parent.width
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            text: MediaSource.displaySubtitle
            color: ContentPalette.amberDustyPale
            font.pixelSize: Theme.typePx(18)
            width: parent.width
            elide: Text.ElideRight
        }
    }
}
