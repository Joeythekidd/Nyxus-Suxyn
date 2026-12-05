pragma ComponentBehavior: Bound
import QtQuick

// Kid-pack glow stickers. Vinyl pale green, the ones that go on a bedroom ceiling.
Rectangle {
    id: g
    property string kind: "star"
    width: 256
    height: 256
    color: ContentPalette.blackA00

    Text {
        renderType: Theme.textCrisp
        anchors.centerIn: parent
        text: g.kind === "moon" ? "☽"
            : (g.kind === "planet" ? "●"
            : (g.kind === "shoot" ? "✦" : "★"))
        color: ContentPalette.limeLight2
        font.pixelSize: g.kind === "planet" ? 160 : 200
        style: Text.Outline
        styleColor: ContentPalette.limeDeep
    }
    Text {
        renderType: Theme.textCrisp
        visible: g.kind === "planet"
        anchors.centerIn: parent
        text: "○"
        color: ContentPalette.limeLight1
        font.pixelSize: 230
        opacity: 0.7
    }
    Text {
        renderType: Theme.textCrisp
        visible: g.kind === "shoot"
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 28
        text: "—"
        color: ContentPalette.limeLight2
        font.pixelSize: 90
        rotation: -28
    }
}
