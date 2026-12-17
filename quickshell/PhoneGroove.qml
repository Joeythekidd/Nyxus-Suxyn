// PhoneGroove.qml — phone-hub-1211: a reading as a bar in the look that is on. Theme Master = MxGroove (the light in a
// groove); BLACK FROM THE GLASS (Theme.mxBleed) = MbBar, white building from faint to solid at the value.
import QtQuick

Item {
    id: g
    property real value: 0
    property bool hot: false
    property bool tip: false
    property bool dim: false             // paused: the reading holds, the light steps back
    implicitHeight: 4
    Loader { active: !Theme.mxBleed; visible: active; width: g.width; height: g.height
        sourceComponent: MxGroove { value: g.value; hot: g.hot; tip: g.tip
            tone: g.hot ? Theme.mxEmber : g.dim ? Theme.mxL2 : Theme.mxL } }
    MbBar { visible: Theme.mxBleed; width: g.width; height: g.height; value: g.value; full: g.hot; knob: g.tip; opacity: g.dim ? 0.55 : 1 }
}
