pragma ComponentBehavior: Bound
// SetBalance.qml - sound-balance-1212: left / right balance, on the page's one glass surface.
//
// A rail with its centre marked. The light runs from the centre out to the knob, so "centred" is no light at all
// and a lean to one side is seen at a glance. It snaps to the centre. It only asks: `moved(b)`, b = -1 (all left)
// … 0 (centred) … +1 (all right); the page hands the answer to the sound system and feeds `value` back.
import QtQuick

Item {
    id: bl
    property real value: 0
    signal moved(real b)

    property real _pending: 0
    readonly property real _shown: Math.max(-1, Math.min(1, ma.pressed ? bl._pending : bl.value))
    readonly property int railX: Theme.s6 + Theme.s4
    readonly property int railW: Math.max(40, bl.width - 2 * bl.railX)
    readonly property real knobX: bl.railX + bl.railW * (bl._shown + 1) / 2
    readonly property int midY: Math.round(bl.height / 2)
    function _snap(b) { b = Math.round(Math.max(-1, Math.min(1, b)) * 20) / 20; return Math.abs(b) < 0.075 ? 0 : b; }
    function _ask(b) { b = bl._snap(b); bl._pending = b; bl.moved(b); }

    implicitWidth: 240; implicitHeight: 32
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: qsTr("Balance")
    Keys.onLeftPressed: bl._ask(bl.value - 0.05)
    Keys.onRightPressed: bl._ask(bl.value + 0.05)
    Keys.onPressed: function (e) { if (e.key === Qt.Key_Home || e.key === Qt.Key_0) { bl._ask(0); e.accepted = true; } }

    MbT { x: 0; y: bl.midY - Math.round(height / 2); text: qsTr("L"); px: 10.5; tone: bl._shown < 0 ? 0 : 2; track: 0.1; font.weight: Font.Medium }
    MbT { x: bl.width - width; y: bl.midY - Math.round(height / 2); text: qsTr("R"); px: 10.5; tone: bl._shown > 0 ? 0 : 2; track: 0.1; font.weight: Font.Medium }
    // the rail, its centre mark, and the light from the centre to the knob
    Rectangle { x: bl.railX; y: bl.midY - 1; width: bl.railW; height: 2; radius: 1; color: Theme.mbA(Theme.swOffRimA) }
    Rectangle { x: bl.railX + Math.round(bl.railW / 2); y: bl.midY - 5; width: 1; height: 10; color: Theme.mbA(0.70) }
    Rectangle {
        visible: bl._shown !== 0
        x: Math.min(bl.knobX, bl.railX + bl.railW / 2); y: bl.midY - 1; height: 2; radius: 1
        width: Math.abs(bl.knobX - (bl.railX + bl.railW / 2))
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: bl._shown < 0 ? Theme.mbW : Theme.mbA(0.35) }
            GradientStop { position: 1; color: bl._shown < 0 ? Theme.mbA(0.35) : Theme.mbW } }
    }
    // the knob: a white point (no dark ring: nothing on this glass draws a fill of its own)
    Rectangle { x: Math.round(bl.knobX) - (ma.pressed ? 8 : 7); y: bl.midY - (ma.pressed ? 8 : 7); width: ma.pressed ? 16 : 14; height: width; radius: width / 2; antialiasing: true; color: Theme.mbW }
    Rectangle { visible: bl.activeFocus; x: Math.round(bl.knobX) - 12; y: bl.midY - 12; width: 24; height: 24; radius: 12; antialiasing: true
                color: "transparent"; border.width: 1; border.color: Theme.mbA(0.80) }

    MouseArea {
        id: ma
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        function at(mx) { return (mx - bl.railX) / bl.railW * 2 - 1; }
        onPressed: function (e) { bl.forceActiveFocus(); bl._ask(ma.at(e.x)); }
        onPositionChanged: function (e) { if (ma.pressed) bl._ask(ma.at(e.x)); }
        onDoubleClicked: bl._ask(0)
        // the wheel belongs to the page until this rail has been picked (clicked or reached with Tab: the ring shows it);
        // then one notch is one step, up = towards the right
        onWheel: function (w) {
            if (!bl.activeFocus || w.angleDelta.y === 0) { w.accepted = false; return; }
            bl._ask(bl.value + (w.angleDelta.y > 0 ? 0.05 : -0.05));
        }
    }
}
