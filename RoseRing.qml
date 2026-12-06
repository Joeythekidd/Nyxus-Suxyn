// RoseRing.qml - keyboard focus (rose-wide-1206, PORT.md 3.6): a 2 px blush ring, 2 px off the control.
// Theme.rose off: the ring the control had (`radius`, `gap` and `today` are today's values).
import QtQuick

SmoothRect {
    property bool shown: false
    property real gap: 0                        // today: how far outside the control the ring sat
    property real ringRadius: Theme.r1          // today: the ring's radius
    property real roseRadius: Theme.rIn         // rose: the CONTROL's radius (the ring adds its own offset)
    property color today: Theme.soften(Theme.tokenAccentInteractive, Theme.focusA)
    property int todayW: Theme.focusW
    anchors.fill: parent
    anchors.margins: Theme.rose ? -(2 + Theme.focusW) : -gap
    radius: Theme.rose ? roseRadius + 2 + Theme.focusW : ringRadius
    visible: shown
    color: "transparent"
    border.width: Theme.rose ? Theme.focusW : todayW
    border.color: Theme.rose ? Theme.roseBlush : today
}
