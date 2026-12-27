// PhoneRaised.qml — phone-hub-1211: a chip, or the picked row's plate, in the look that is on. Theme Master = MxRaised;
// BLACK FROM THE GLASS (Theme.mxBleed) = a pool that answers the pointer, the chosen one the deepest with the white
// point on its right (`point`), as the Settings sidebar does (SetNavItem).
import QtQuick

Item {
    id: k
    property real radius: Theme.r1
    property bool hot: false
    property bool on: false
    property bool point: false
    default property alias content: inner.data
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: MxRaised { radius: k.radius; hot: k.hot; on: k.on } }
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: k.on ? "deep" : "soft"; radius: k.radius; wear: false
        feather: Theme.mbRow; hover: k.hot && !k.on }
    Item { id: inner; anchors.fill: parent }
    MbDot { visible: Theme.mxBleed && k.on && k.point; anchors.verticalCenter: parent.verticalCenter; x: k.width - 17 }
}
