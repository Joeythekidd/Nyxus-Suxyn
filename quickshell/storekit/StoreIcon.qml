// StoreIcon — an app's own icon (AppStream / theme / Flatpak export), and the
// kit's AppPlate with the category glyph while there is none or it cannot be
// decoded. Never a blank square.
import ".."
import QtQuick

Item {
    id: ic
    property string path: ""
    property string glyph: "box"
    property int size: 48
    implicitWidth: ic.size
    implicitHeight: ic.size
    width: ic.size
    height: ic.size
    readonly property bool hasImg: img.status === Image.Ready

    AppPlate {
        anchors.centerIn: parent
        size: ic.size
        glyph: ic.glyph.length ? ic.glyph : "box"
        visible: !ic.hasImg
    }
    Image {
        id: img
        anchors.fill: parent
        anchors.margins: Math.round(ic.size * 0.04)
        source: ic.path.length ? (ic.path.indexOf("file:") === 0 ? ic.path : "file://" + ic.path) : ""
        sourceSize: Theme.iconTex(Math.max(1, width))   // exactly the box it is shown in
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        visible: status === Image.Ready
    }
}
