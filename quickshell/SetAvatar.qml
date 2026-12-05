// Nyxus Suxyn — the account picture (TRK-4300). The real ~/.face when there
// is one; otherwise the login name's initials on the look's own ice ramp.
// Never a stock silhouette pretending to be a photo.
import QtQuick

Item {
    id: av
    property int size: 44
    property string source: ""        // a file path, "" for initials
    property string initials: "?"
    implicitWidth: av.size
    implicitHeight: av.size

    Rectangle {
        id: disc
        anchors.fill: parent
        radius: width / 2
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.paintLayers.glacier[0] }
            GradientStop { position: 1; color: Theme.paintLayers.glacier[3] }
        }
        border.width: 1
        border.color: Theme.soften(Theme.lookSeam, 0.8)
        visible: pic.status !== Image.Ready
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: av.initials
            font.family: Theme.uiFont(Math.round(av.size * 0.42))
            font.pixelSize: Math.round(av.size * 0.42)
            font.weight: Font.Bold
            // the approved account row draws the initial in the text ink on the look's disc (it was
            // the near-black void colour, which the verifier read as a dark letter on the disc)
            color: Theme.textBase
        }
    }

    // Square-cropped inside a ring rather than masked to a circle: no
    // shader, no MultiEffect dependency for one small picture.
    Image {
        id: pic
        anchors.fill: parent
        anchors.margins: 2
        visible: status === Image.Ready
        source: av.source !== "" ? "file://" + av.source : ""
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(av.size * 2, av.size * 2)
        asynchronous: true
        cache: false
    }
    Rectangle {
        anchors.fill: parent
        visible: pic.visible
        radius: width / 2
        color: "transparent"
        border.width: 2
        border.color: Theme.soften(Theme.lookSeam, 0.8)
    }
}
