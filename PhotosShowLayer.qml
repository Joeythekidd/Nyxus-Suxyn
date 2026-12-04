import QtQuick

// One of the slideshow's two picture layers (PhotosShow.qml): it decodes its picture while hidden, says
// `ready`, then fades (or slides) in on top and drifts slowly (Ken Burns) for as long as it is shown.
Item {
    id: ly
    property string src: ""
    property string path: ""
    property bool onTop: false
    property real drift: 0
    property string transition: "kenburns"
    property int every: 5
    signal ready()
    signal failed()                            // the picture could not be decoded: the show drops it

    opacity: ly.onTop ? 1 : 0
    z: ly.onTop ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: ly.transition === "slide" ? 650 : 1100; easing.type: Easing.InOutQuad } }
    transform: Translate {
        x: ly.transition === "slide" ? (1 - ly.opacity) * (ly.onTop ? ly.width * 0.06 : -ly.width * 0.06) : 0
    }
    Image {
        anchors.fill: parent
        source: ly.src
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
        smooth: true
        sourceSize: Qt.size(ly.width * 1.25, ly.height * 1.25)
        scale: ly.transition === "kenburns" ? 1.0 + 0.08 * ly.drift : 1.0
        transformOrigin: Item.Center
        onStatusChanged: {
            if (status === Image.Ready && !ly.onTop) ly.ready();
            else if (status === Image.Error && ly.src.length) ly.failed();
        }
    }
    NumberAnimation on drift {
        id: kb
        running: false
        from: 0; to: 1
        duration: ly.every * 1000 + 1200
    }
    function begin() { ly.drift = 0; if (ly.transition === "kenburns") kb.restart(); }
}
