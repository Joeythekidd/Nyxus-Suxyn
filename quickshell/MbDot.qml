// MbDot.qml - BLACK FROM THE GLASS kit: a status / legend dot. 5 px of solid white; `hollow` = a secondary or "off"
// thing: a 1 px ring in the label white, nothing inside. Never a colour, never a glow.
import QtQuick

Item {
    id: d
    property bool hollow: false
    // light-meaning-1212: what the dot says. "live" (on / connected / chosen / new) is the accent; "hot" and "bad" are
    // the two status colours; "plain" is the white light (a hand's pivot, a count).
    property string tone: "live"
    width: 5; height: 5
    Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true
        color: d.hollow ? "transparent" : d.tone === "bad" ? Theme.lmBad : d.tone === "hot" ? Theme.lmHot : d.tone === "plain" ? Theme.mbW : Theme.lmLive
        border.width: d.hollow ? 1 : 0; border.color: Theme.mbT2 }
}
