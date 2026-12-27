// CARD LOADER (settings-freeze-1212, 2026-12-12). A Loader for one card of a Repeater: the cards of a page fill in a few ms per
// frame instead of all in one go when their list arrives. Give the delegate itself its size (so nothing moves while the cards fill
// in) and put what it draws in here. All the cards of one page share one clock:
//   BuildPace { id: cardPace; on: cardPace.want > 0 }
//   delegate: Item { ...size...; CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item { ... } } }
import QtQuick

Loader {
    id: cl
    required property var pace
    property bool made: false
    asynchronous: true
    readonly property int seedPass: 2       // MbPool: neither this Loader nor the Item in it counts when a pool is seeded
    active: cl.made || cl.pace.up
    onLoaded: if (!cl.made) { cl.made = true; cl.pace.want--; }
    Component.onCompleted: if (!cl.made) cl.pace.want++
    Component.onDestruction: if (!cl.made && cl.pace) cl.pace.want--
}
