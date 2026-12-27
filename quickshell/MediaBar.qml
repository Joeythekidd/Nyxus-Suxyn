// MediaBar: how far down a long wall you are (T-0258). It can be dragged: with 30,000 songs the wheel alone is a long way.
// It shows while the wall moves or the pointer is at the edge.
import QtQuick

Item {
    id: bar
    property var view
    readonly property real room: Math.max(0, bar.view.contentHeight - bar.view.height)
    anchors.right: parent ? parent.right : undefined
    width: 14; height: parent ? parent.height : 0
    visible: bar.room > 1
    readonly property int thumb: Math.max(36, Math.round(bar.height * bar.view.height / Math.max(1, bar.view.contentHeight)))
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: hit.containsMouse || hit.pressed ? 6 : 3; radius: 3
        height: bar.thumb
        y: Math.max(0, Math.min(1, (bar.view.contentY - bar.view.originY) / Math.max(1, bar.room))) * (bar.height - bar.thumb)
        color: Theme.soften(Theme.swaW, hit.pressed ? 0.9 : 0.5)
        opacity: bar.view.moving || hit.containsMouse || hit.pressed ? 1 : 0.35
        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
        Behavior on width { NumberAnimation { duration: Theme.durHover } }
    }
    MouseArea {
        id: hit
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        function to(my) { bar.view.contentY = bar.view.originY + Math.max(0, Math.min(1, (my - bar.thumb / 2) / Math.max(1, bar.height - bar.thumb))) * bar.room; }
        onPressed: function (m) { to(m.y); }
        onPositionChanged: function (m) { if (pressed) to(m.y); }
    }
}
