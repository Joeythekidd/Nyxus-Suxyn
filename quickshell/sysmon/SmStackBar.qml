import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// A proportional bar built from {val, color} parts.
// T-0189 (the owner, 2026-12-24: "make sure the bars fade"): under the black glass each part runs from the meters' wine into
// its own colour, as every plain meter does; the part that is nothing (free, idle: Onyx) stays plain.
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
                    id: cut
                    readonly property color ink: seg.modelData.color
                    readonly property bool fades: Theme.mxBleed && !Qt.colorEqual(cut.ink, Theme.swaOnyx)
                    anchors.fill: parent
                    anchors.rightMargin: seg.index < sb.parts.length - 1 ? 1 : 0
                    gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: cut.fades ? Theme.meterWine : cut.ink } GradientStop { position: 0.65; color: cut.fades ? Theme.soften(cut.ink, 0.5) : cut.ink } GradientStop { position: 1; color: cut.ink } }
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
