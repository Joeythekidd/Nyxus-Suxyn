pragma ComponentBehavior: Bound
import QtQuick

// Four corners for a photographed page: each handle is dragged onto a corner of the page, in the frame's own
// space (shares of the frame). Nothing is warped while they are placed; "Straighten the page" does it.
Item {
    id: q
    required property var ed
    readonly property var pts: q.ed.quadDraft
    function px(i) { return q.pts[2 * i] * q.width; }
    function py(i) { return q.pts[2 * i + 1] * q.height; }
    onPtsChanged: line.requestPaint()
    onWidthChanged: line.requestPaint()
    onHeightChanged: line.requestPaint()
    Canvas {
        id: line
        anchors.fill: parent
        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            ctx.fillStyle = "rgba(0,0,0,0.45)";
            ctx.beginPath();
            ctx.rect(0, 0, width, height);
            ctx.moveTo(q.px(0), q.py(0));
            for (let i = 3; i >= 1; i--) ctx.lineTo(q.px(i), q.py(i));      // the other way round: the page itself stays clear
            ctx.closePath();
            ctx.fill();
            ctx.lineWidth = 2;
            ctx.strokeStyle = "#ffffff";
            ctx.beginPath();
            ctx.moveTo(q.px(0), q.py(0));
            for (let j = 1; j < 4; j++) ctx.lineTo(q.px(j), q.py(j));
            ctx.closePath();
            ctx.stroke();
        }
    }
    Repeater {
        model: 4
        delegate: Rectangle {
            id: knob
            required property int index
            width: 22; height: 22; radius: 11
            x: q.px(knob.index) - 11
            y: q.py(knob.index) - 11
            color: grab.pressed ? Theme.swaAccInk : "#ffffff"
            border.width: 2
            border.color: Qt.rgba(0, 0, 0, 0.7)
            Accessible.role: Accessible.Button
            Accessible.name: [qsTr("Top left corner"), qsTr("Top right corner"), qsTr("Bottom right corner"), qsTr("Bottom left corner")][knob.index]
            MouseArea {
                id: grab
                anchors.fill: parent
                anchors.margins: -8
                cursorShape: Qt.SizeAllCursor
                onPositionChanged: function (m) {
                    if (!pressed) return;
                    var p = mapToItem(q, m.x, m.y);
                    q.ed.moveQuad(knob.index, Math.max(0, Math.min(1, p.x / q.width)), Math.max(0, Math.min(1, p.y / q.height)));
                }
            }
        }
    }
}
