import ".."
import QtQuick
import QtQuick.Layouts

// A LIST THAT SHARES ITS CARD (T-0246): its lines stand evenly from the card's top to its foot, so a short list in a tall
// card is a list with air and not a heap at the top. A line is never taller than `most`; where the card is lower than its
// lines, they scroll, and the rail at the edge says so.
Item {
    id: rows
    default property alias lines: col.data
    property real most: 38
    property real gap: Theme.s1
    property bool rail: true                       // the rail at the edge, where the list is longer than its card
    readonly property int count: {
        var n = 0;
        for (var i = 0; i < col.children.length; i++)
            if (col.children[i].visible && col.children[i].implicitHeight > 0)
                n++;
        return n;
    }
    Layout.fillWidth: true
    Layout.fillHeight: true
    implicitHeight: col.implicitHeight
    Flickable {
        id: rowFlick
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: col.height
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height + 1
        ColumnLayout {
            id: col
            width: rowFlick.width
            height: Math.max(implicitHeight, Math.min(rowFlick.height, rows.count * (rows.most + rows.gap)))
            spacing: rows.gap
        }
    }
    ScrollRail { flick: rowFlick; visible: rows.rail && rowFlick.interactive; anchors.right: parent.right; anchors.rightMargin: -Theme.s4; anchors.top: parent.top; anchors.bottom: parent.bottom }
}
