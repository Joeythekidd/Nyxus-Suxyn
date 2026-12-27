// MbSwitch.qml - BLACK FROM THE GLASS kit (sw-shell-1211): the switch of the spec page (.sw). A deep black pool; ON = the
// track lights from faint to white on the right and the knob is a SOLID white disc; OFF = a hollow white ring knob.
// Hover deepens the pool, focus is a 1.5 px white ring, disabled = lower white. Eases are Theme.mbHoverMs (0 = Reduce motion).
import QtQuick

Item {
    id: s
    property bool on: false
    property bool focused: false
    property bool hovered: false
    property bool enabled2: true
    width: 40; height: 22
    opacity: s.enabled2 ? 1 : 0.45
    MbPool { anchors.fill: parent; kind: "deep"; radius: height / 2; hover: s.hovered; focused: s.focused; reading: false; wear: false; feather: Theme.mbRow
        // glass_tone (12-12, the owner: "the black bleeds over it a little"): no feathered pool, a crisp pill (below)
        strength: Theme.glassTone ? 0 : 1 }
    // glass_tone: a crisp pill with a defined edge. OFF = a dark plum track, ON = white light rising toward the knob and
    // a brighter rim (was a plum ramp until 12-12: the owner's look has white as the only light).
    Rectangle {
        visible: Theme.glassTone
        anchors.fill: parent; radius: height / 2; antialiasing: true
        color: s.hovered ? Theme.swOffFillHot : Theme.swOffFill
        border.width: 1; border.color: s.on ? Theme.swOnRim : Theme.mbA(s.hovered || s.focused ? Theme.swOffRimHotA : Theme.swOffRimA)
        Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs } }
        Rectangle {
            anchors.fill: parent; anchors.margins: 1; radius: height / 2; antialiasing: true
            opacity: s.on ? 1 : 0
            Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs } }
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.swOnFoot }
                GradientStop { position: 1; color: Theme.swOnHead } }
        }
    }
    Rectangle {
        visible: !Theme.glassTone
        anchors.fill: parent; radius: height / 2; antialiasing: true
        opacity: s.on ? 1 : 0
        Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs } }
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.mbA(0.04) }
            GradientStop { position: 1; color: Theme.mbA(0.28) } }
    }
    Rectangle {
        id: knob
        width: 14; height: 14; radius: 7; antialiasing: true; y: 4
        x: s.on ? 22 : 4
        color: s.on ? Theme.mbW : Theme.swOffKnob
        border.width: s.on ? 0 : Theme.swOffKnobRim; border.color: Theme.mbW
        Behavior on x { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
        Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs } }
    }
}
