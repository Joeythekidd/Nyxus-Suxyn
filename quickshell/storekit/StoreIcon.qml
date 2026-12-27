// StoreIcon — an app's own icon (AppStream / theme / Flatpak export), and the
// kit's AppPlate with the category glyph while there is none or it cannot be
// decoded. Never a blank square.
// T-0145: an app carries its OWN colour. It is read from the icon (AppStage.Own) and stands behind it as a soft light
// in the glass, so VLC is VLC at a glance wherever the Store shows it. `glow` 0 = the icon alone; `tint` is the colour
// for a line or a point that belongs to the same app. An icon with no colour in it gets no light.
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
    property real glow: 0.26               // the strength of the app's own light behind the icon
    property real restGlow: 0              // the white light an icon with no colour of its own stands in (the Home window's)
    property real reach: 2.3               // how far it goes, in icons
    readonly property color tint: icOwn.tint
    readonly property bool known: icOwn.known

    AppStage.Own { id: icOwn; source: ic.hasImg ? String(img.source) : "" }
    AppStage.Light {
        visible: !Theme.mxBleed && ic.hasImg && (icOwn.known ? ic.glow > 0 : ic.restGlow > 0)
        anchors.centerIn: parent
        width: Math.round(ic.size * ic.reach); height: width
        tone: icOwn.tint
        level: icOwn.known ? ic.glow : ic.restGlow
    }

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
        sourceSize.width: ic.size * 2
        sourceSize.height: ic.size * 2
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        visible: status === Image.Ready
    }
}
