import ".."
import QtQuick

// ── the sizing grip on a list column's left edge: drag left = wider, right = narrower; double-click = default ──
// (the Name column fills what is left, so every other column sizes from its left edge; the width kept is the one at the normal
// text size: a larger text widens every column by as much, so its words keep their room)
Item {
    id: grip
    required property var win
    required property string col
    anchors.left: parent.left
    anchors.leftMargin: -Theme.s2 - 4
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: 10
    z: 2
    property real startW: 0
    property real startX: 0
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.hair
        height: parent.height - 12
        color: Theme.swaSeam(gripMouse.containsMouse || gripMouse.pressed ? 0.9 : Theme.aRule)
    }
    MouseArea {
        id: gripMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        preventStealing: true
        Accessible.name: qsTr("Resize column")
        onPressed: function (mouse) {
            grip.startW = grip.win.colW[grip.col];
            grip.startX = mapToItem(null, mouse.x, 0).x;
        }
        onPositionChanged: function (mouse) {
            if (!pressed) return;
            var gx = mapToItem(null, mouse.x, 0).x;
            grip.win.setColW(grip.col, grip.startW - (gx - grip.startX) / Theme.typeScale);
        }
        onDoubleClicked: grip.win.setColW(grip.col, grip.win.colDefault[grip.col])
    }
}
