pragma ComponentBehavior: Bound
import ".."
import QtQuick

// THE SIGN IN FRONT OF A NAME IN A GRAPH'S KEY (T-0218). Under the black glass a graph's lines are told apart by how
// they are drawn and not by colour, so the sign is a piece of the line itself: 0 the reading (solid), 1 dotted, 2 and 3
// sparser. Below 0 the name belongs to a share of a bar: a square in the share's own colour, and a hollow one for the
// share that is what is left (idle, free). The other looks keep their coloured square.
Item {
    id: sg
    property int line: -1
    property color swatch: Theme.swaText
    readonly property bool drawn: sg.line >= 0 && Theme.mxBleed
    readonly property bool hollow: Theme.mxBleed && Qt.colorEqual(sg.swatch, Theme.swaOnyx)
    readonly property int every: sg.line === 0 ? 1 : sg.line === 1 ? 4 : 7          // the graph's own dashes: a point of 2 and its gap
    implicitWidth: sg.drawn ? 16 : 8
    implicitHeight: 8
    Rectangle {
        visible: !sg.drawn
        anchors.fill: parent; radius: 2
        color: sg.hollow ? "transparent" : sg.swatch
        border.width: sg.hollow ? 1 : 0; border.color: Theme.mbT3
    }
    Rectangle { visible: sg.drawn && sg.line === 0; y: 3; width: 16; height: 2; radius: 1; color: Theme.mbW }
    Repeater {
        model: sg.drawn && sg.line > 0 ? Math.ceil(16 / sg.every) : 0
        Rectangle {
            id: pt
            required property int index
            x: pt.index * sg.every; y: 3          // the middle of the sign's 8; no anchor: a row that is just built has no parent yet
            width: 2; height: 2; radius: 1; antialiasing: true
            color: Theme.mbT2
        }
    }
}
