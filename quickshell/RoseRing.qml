pragma ComponentBehavior: Bound
// RoseRing.qml - keyboard focus (rose-wide-1206, PORT.md 3.6): a 2 px copper ring, 2 px off the control.
// Theme.rose off: the ring the control had (`radius`, `gap` and `today` are today's values).
// settings-freeze-1212: the ring itself is built only while it is shown (one focused control, not every control of a page).
import QtQuick

Item {
    id: rr
    property bool shown: false
    property real gap: 0                        // today: how far outside the control the ring sat
    property real ringRadius: Theme.r1          // today: the ring's radius
    property real roseRadius: Theme.rIn         // rose: the CONTROL's radius (the ring adds its own offset)
    property color today: Theme.soften(Theme.tokenAccentInteractive, Theme.focusA)
    property int todayW: Theme.focusW
    property real radius: Theme.rose ? rr.roseRadius + 2 + Theme.focusW : rr.ringRadius
    anchors.fill: parent
    anchors.margins: Theme.rose ? -(2 + Theme.focusW) : -rr.gap
    visible: rr.shown
    Loader {
        active: rr.shown
        anchors.fill: parent
        // 12-11 black from the glass: focus = the one white ring every control wears (FocusRing.qml, T-0187)
        sourceComponent: Theme.mxBleed ? oneRing : ownRing
    }
    Component { id: oneRing; FocusRing { active: true; radius: rr.radius } }
    Component {
        id: ownRing
        SmoothRect {
            radius: rr.radius
            color: "transparent"
            border.width: Theme.rose ? Theme.focusW : rr.todayW
            border.color: Theme.rose ? Theme.ringInk : rr.today
        }
    }
}
