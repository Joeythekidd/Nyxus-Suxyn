import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A proportional bar built from {val, color} parts.
Item {
    id: sb
    property var parts: []
    readonly property real total: {
        var t = 0;
        for (var i = 0; i < sb.parts.length; i++)
            t += Math.max(0, Number(sb.parts[i].val) || 0);
        return t > 0 ? t : 1;
    }
    Layout.fillWidth: true
    implicitHeight: 12
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.5); SwaPool {}
        anchors.fill: parent
        radius: height / 2
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.5)
    }
    Row {
        anchors.fill: parent
        Repeater {
            model: sb.parts
            delegate: Item {
                id: seg
                required property var modelData
                required property int index
                height: sb.height
                width: sb.width * (Math.max(0, Number(seg.modelData.val) || 0) / sb.total)
                Rectangle {
                    anchors.fill: parent
                    anchors.rightMargin: seg.index < sb.parts.length - 1 ? 1 : 0
                    color: seg.modelData.color
                }
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "transparent"
        border.width: 1
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.4)
    }
}
