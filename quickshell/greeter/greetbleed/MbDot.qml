// MbDot.qml - BLACK FROM THE GLASS kit: a status / legend dot. 5 px of solid white; `hollow` = a secondary or "off"
// thing: a 1 px ring in the label white, nothing inside. Never a colour, never a glow.
import QtQuick

Item {
    id: d
    property bool hollow: false
    width: 5; height: 5
    Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true
        color: d.hollow ? "transparent" : Theme.mbW
        border.width: d.hollow ? 1 : 0; border.color: Theme.mbT2 }
}
