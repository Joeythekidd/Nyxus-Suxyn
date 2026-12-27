// SetIdleLine.qml - settings-hub-1211: an untouched computer, drawn as time: awake, then the screensaver, then the lock,
// on one line, so the two sliders below read as one story. The order is the real one (a lock set before the
// screensaver stands before it). Nothing here counts; it shows what is set.
import QtQuick
import QtQuick.Layouts

Item {
    id: l
    property int saver: 0                // seconds; 0 = off
    property int lock: 0
    Layout.fillWidth: true
    implicitHeight: 52
    readonly property int span: Math.max(l.saver, l.lock, 300) * 1.18
    function at(s) { return Math.round(6 + (l.width - 12) * s / l.span); }
    function mins(s) { var m = Math.round(s / 60); return m < 60 ? qsTr("%1 min").arg(m) : qsTr("%1 h").arg(Math.round(m / 6) / 10); }
    readonly property var stops: [{ s: l.saver, t: qsTr("Screensaver") }, { s: l.lock, t: qsTr("Locks") }].filter(function (x) { return x.s > 0; }).sort(function (a, b) { return a.s - b.s; })
    Accessible.role: Accessible.StaticText
    Accessible.name: l.stops.map(function (x) { return x.t + " " + l.mins(x.s); }).join(", ")
    Rectangle { x: 6; y: 22; width: parent.width - 12; height: 4; radius: 2; color: Theme.mbTrk }
    Rectangle { visible: l.stops.length > 0; x: 6; y: 22; height: 4; radius: 2; width: l.stops.length > 0 ? l.at(l.stops[l.stops.length - 1].s) - 6 : 0
        gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Theme.mbA(0.08) } GradientStop { position: 0.55; color: Theme.mbA(0.4) } GradientStop { position: 1; color: Theme.mbW } } }
    MbT { x: 6; y: 0; px: 11; tone: 2; text: qsTr("You stop") }
    MbDot { x: 3; y: 21; hollow: true }
    MbT { visible: l.stops.length === 0; anchors.right: parent.right; anchors.rightMargin: 6; y: 36; px: 11; tone: 2; text: qsTr("and it stays as it is") }
    Repeater {
        model: l.stops
        delegate: Item {
            id: st
            required property var modelData
            required property int index
            readonly property bool last: index === l.stops.length - 1
            x: l.at(modelData.s)
            Rectangle { x: -7; y: 17; width: 14; height: 14; radius: 7; color: st.last ? Theme.mbW : Theme.mbK0; border.width: st.last ? 0 : 1.5; border.color: Theme.mbW }
            // the two labels part when the two moments are close together
            MbT { id: lab; y: st.index === 0 && l.stops.length > 1 ? 0 : 36; px: 11; tone: 0; text: st.modelData.t + " · " + l.mins(st.modelData.s)
                x: Math.max(6 - st.x, Math.min(l.width - 6 - st.x - width, -width / 2)) }
        }
    }
}
