// MxLink.qml - THEME MASTER kit: a small text action inside a card. Quiet at rest (t2), soft white under the pointer
// with a hairline of the ONE light under it; `armed` (asking for its second press) = ember. It takes the click, so
// the card under it does not also act.
import QtQuick

MxT {
    id: lk
    signal tapped()
    signal pointerLeft()
    property bool armed: false
    px: 11
    color: lk.armed ? Theme.mxEmber : (lkArea.pressed || lkArea.containsMouse ? Theme.mxT1 : Theme.mxT2)
    Accessible.role: Accessible.Button
    Accessible.name: lk.text
    Rectangle { visible: !lk.armed && lkArea.containsMouse; x: 0; y: Math.round(lk.baselineOffset) + 2; width: Math.ceil(lk.implicitWidth); height: 1
        color: Theme.mxA(Theme.mxL, 0.75) }
    MouseArea { id: lkArea; anchors.fill: parent; anchors.margins: -Theme.s2; hoverEnabled: true
        acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onClicked: lk.tapped()
        onContainsMouseChanged: if (!containsMouse) lk.pointerLeft() }
}
