pragma ComponentBehavior: Bound
// ShotPanel — a panel of the Screenshot app (T-0266): a card of the Board; where the look draws no lines on the glass, the kit's own plate
// It says in `need` how high its content is, and is given more when its row has more.
import QtQuick

BoardFrame {
    id: pan
    default property alias inside: panBody.data
    property alias body: panBody
    readonly property int pad: pan.on ? pan.lead : Theme.s5
    readonly property int over: (pan.on ? pan.inset : Theme.lhLabel) + Theme.s4
    property int need: 0                      // what stands in it needs this much height
    implicitHeight: pan.need + pan.over + Theme.s5
    SetEtch { visible: !pan.on; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
    AppCap { visible: !pan.on && pan.title !== ""; x: Theme.s5; y: Theme.s3; label: pan.title }
    Item { id: panBody; x: pan.pad; y: pan.over; width: pan.width - 2 * pan.pad; height: pan.height - pan.over - Theme.s5 }
}
