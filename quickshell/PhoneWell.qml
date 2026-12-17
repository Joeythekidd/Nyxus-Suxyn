// PhoneWell.qml — phone-hub-1211: a well of the phone hub in the look that is on. Theme Master = MxWell (sunken);
// BLACK FROM THE GLASS (Theme.mxBleed) = a deep pool (a small disc or strip = a chip pool).
import QtQuick

Item {
    id: w
    property real radius: Theme.r1
    default property alias content: inner.data
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: MxWell { radius: w.radius } }
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: w.height <= 40 ? "chip" : "deep"; plain: w.width >= 120 && w.height >= 64; radius: w.radius; wear: w.height > 40 }
    Item { id: inner; anchors.fill: parent }
}
