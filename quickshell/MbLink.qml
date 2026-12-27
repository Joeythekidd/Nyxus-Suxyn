// MbLink.qml - BLACK FROM THE GLASS kit: a small text action inside a card. Label white at rest, pure white under the
// pointer with a 1 px white line under it; `armed` (asking for its second press) = white, semibold. It takes the
// click, so the card under it does not also act. No colour: a warning is told by its words.
import QtQuick

MbT {
    id: lk
    signal tapped()
    signal pointerLeft()
    property bool armed: false
    px: 10.5
    tone: lk.armed || lkArea.pressed || lkArea.containsMouse ? 0 : 2
    font.weight: lk.armed ? Font.DemiBold : Font.Normal
    Accessible.role: Accessible.Button
    Accessible.name: lk.text
    Rectangle { visible: lkArea.containsMouse; x: 0; y: Math.round(lk.baselineOffset) + 2; width: Math.ceil(lk.implicitWidth); height: 1; color: Theme.mbW }
    MouseArea { id: lkArea; anchors.fill: parent; anchors.margins: -Theme.s2; hoverEnabled: true
        acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onClicked: lk.tapped()
        onContainsMouseChanged: if (!containsMouse) lk.pointerLeft() }
}
