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
        x: Theme.px(ly.transition === "slide" ? (1 - ly.opacity) * (ly.onTop ? ly.width * 0.06 : -ly.width * 0.06) : 0)
    }
    // Hand this layer its next picture. When it already holds that very picture (stepping back one, or the
    // second picture of a two-picture album) the source does not change, so no status change would ever say
    // `ready`: say it here, or the show would freeze.
    function put(p, s) {
        ly.path = p;
        if (ly.src === s) {
            if (img.status === Image.Ready) ly.ready();
            else if (img.status === Image.Error) ly.failed();
            return;                            // still decoding: its own status change will say ready
        }
        ly.src = s;
    }
    Image {
        id: img
        anchors.fill: parent
        source: ly.src
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        autoTransform: true
        smooth: true
        sourceSize: Qt.size(ly.width * 1.25, ly.height * 1.25)
        scale: ly.transition === "kenburns" ? 1.0 + 0.08 * ly.drift : 1.0   // pixel-lint: motion — the slow zoom of a slideshow photo is the effect itself; it never rests and a photo is content, not interface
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
