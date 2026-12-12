import QtQuick

// KitTip — the hover tooltip every icon-only control of the shared kit uses (B-F16).
// Drop it inside a button and bind `hovered` to the button's HoverHandler:
//   KitTip { hovered: hh.hovered; text: qsTr("Close"); kbd: "Ctrl+W" }
// It shows the SetTooltip (name + optional key-cap) after 550 ms of hover, below the control (or above with
// side: "above"), centred on it and nudged back inside the window. Nothing is built until it is shown.
Item {
    id: kt
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false
    property bool hovered: false
    property string text: ""
    property string kbd: ""
    property string side: "below"
    property bool alignEnd: false          // control sits at the window's right edge: right-align the tip with it
    property bool _done: false

    anchors.fill: parent
    z: 1000

    Timer {
        id: delay
        interval: 550
        running: kt.hovered && kt.text.length > 0
        onTriggered: kt._done = true
    }
    onHoveredChanged: if (!kt.hovered) kt._done = false

    Loader {
        active: kt.hovered && kt._done && kt.text.length > 0
        sourceComponent: SetTooltip { mx: kt.mx
            side: kt.side
            alignEnd: kt.alignEnd
            text: kt.text
            kbd: kt.kbd
            x: kt.alignEnd ? kt.width - width : Math.round(kt.width / 2 - 16)
            y: kt.side === "above" ? -height - 6 : kt.height + 6
        }
    }
}
