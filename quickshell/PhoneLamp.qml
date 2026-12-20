// PhoneLamp.qml — phone-hub-1211: a status point in the look that is on. Theme Master = MxLamp; BLACK FROM THE GLASS
// (Theme.mxBleed) = MbDot: solid white = here, dimmer = in reach, a ring = away. Never a colour.
import QtQuick

Item {
    id: lp
    property bool hot: false
    property int quiet: 0                // 0 lit, 1 dim, 2 a ring
    width: 9; height: 9
    implicitWidth: 9; implicitHeight: 9
    Loader { active: !Theme.mxBleed; visible: active
        sourceComponent: MxLamp { hot: lp.hot; quiet: lp.quiet } }
    MbDot { visible: Theme.mxBleed; anchors.centerIn: parent; hollow: lp.quiet >= 2; opacity: lp.quiet === 1 ? 0.6 : 1 }
}
