// PhoneTile.qml — phone-hub-1211: a card of the phone hub in the look that is on. Theme Master = MxTile (the middle
// black); BLACK FROM THE GLASS (Theme.mxBleed) = a tile pool, a chosen one goes to the deepest black and takes the
// white point. Same size and content either way, so `theme_bleed` switches it live.
import QtQuick

Item {
    id: t
    property real radius: Theme.r2
    property bool hot: false
    property bool lit: false
    property bool tight: false           // in a close grid: a short feather, no wear
    default property alias content: inner.data
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: MxTile { radius: t.radius; hot: t.hot; lit: t.lit } }
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: t.radius; hover: t.hot || t.lit
        wear: !t.tight; feather: t.tight ? Theme.mbRow : null }
    Item { id: inner; anchors.fill: parent }
    MbDot { visible: Theme.mxBleed && t.lit; x: t.width - 13; y: 8 }
}
