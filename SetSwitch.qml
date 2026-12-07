// Nyxus Suxyn — SetSwitch (redesign build phase, 2026-11-28).
//
// The switch of the approved Settings renders (.preview-home/shell/StSwitch.qml; see
// StSettingsNetwork / StSettingsDisplay): a 44 x 24 pill, filled with the accent when on, with one
// round knob. It replaces the slotted, ribbed switch (five pips in a dark slot with a halo), which
// the approved pages do not have.
//
// The contract is the old one, to the letter, so the 93 switches on the pages did not change:
// `key` binds it to settings.json through SettingsStore, `checked` can be bound instead,
// `toggled(bool)` fires on every flip, Space / Enter flip it from the keyboard, and `pending` /
// `failed` still raise the status pip a page uses while an apply is in flight.
import QtQuick

Item {
    id: sw

    property string key: ""
    property bool defaultValue: false
    property bool checked: sw.key !== ""
                           ? SettingsStore.boolValue(sw.key, sw.defaultValue)
                           : false
    property real tone: 0.35
    signal toggled(bool value)
    property bool pending: false
    property bool failed: false

    implicitWidth: 44
    implicitHeight: 24
    opacity: sw.enabled ? 1.0 : 0.4

    function activate() {
        if (!sw.enabled)
            return;
        var next = !sw.checked;
        if (sw.key !== "")
            SettingsStore.setValue(sw.key, next);
        sw.toggled(next);
        DiagnosticBus.logSwitch(sw.key, next);
    }

    // ROSE (#97, PORT.md 3.2): a well with the rim at .56 + .44; ON = the light from below. The row it sits on wakes it
    // (`rowHot`: SetRow says `rowHover`).
    readonly property bool rowHot: Theme.rose && sw._row !== null && sw._row.rowHover === true
    property var _row: null
    function _findRow() {
        var p = sw.parent, k = "isSetRow", n = 0;
        while (p && n++ < 12) { if (p[k] === true) { sw._row = p; return; } p = p.parent; }
        sw._row = null;
    }
    Component.onCompleted: sw._findRow()
    onParentChanged: sw._findRow()
    // Midnight Ink: the track is a small matte well, the knob a raised tile, ON = accentIceDim
    Item {
        id: mtrack
        visible: Theme.rose
        anchors.fill: parent
        MatteWell { anchors.fill: parent; radius: height / 2; grain: false; ringed: hov.hovered || sw.rowHot }
        Rectangle { anchors.fill: parent; radius: height / 2; antialiasing: true; color: Theme.accentIceDim
            opacity: sw.checked ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } } }
        Rectangle {
            width: 16; height: 16; radius: 8; y: 4; antialiasing: true
            x: sw.checked ? mtrack.width - 16 - 4 : 4
            color: tap.pressed || hov.hovered ? Theme.matteControlHover : Theme.matteControl
            border.width: 1; border.color: sw.checked ? Theme.iceHi : Theme.matteHairline
            scale: tap.pressed ? 0.9 : 1.0
            Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
            Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
        }
    }
    RoseFace {
        id: track
        visible: !Theme.rose
        on: sw.checked
        hot: hov.hovered || sw.rowHot
        pressed: tap.pressed
        sink: false
        carved: true; small: true
        rimFloor: 0.56
        roseRadius: height / 2
        anchors.fill: parent
        radius: Theme.rFull
        // the pointer over it lights it in BOTH states (an on switch had no hover at all: KitTest, lane 1).
        // At rest the approved values (StSwitch: accent 0.85 / textDim 0.22); under the pointer one rung up.
        color: sw.checked ? Theme.soften(Theme.accent, hov.hovered ? Theme.aSolid : Theme.aFocus)
                          : Theme.soften(Theme.textLabel, hov.hovered ? Theme.aHover : Theme.aRim)
        border.width: 1
        border.color: sw.checked ? Theme.soften(Theme.weave, hov.hovered ? 0.95 : 0.75)     // copper weave: the rim of what is on
                                 : Theme.soften(Theme.lookSeam, hov.hovered ? Theme.aFocus : Theme.aStrong)
        Rectangle {
            id: knob
            width: 16; height: 16; radius: 8; y: 4
            x: sw.checked ? track.width - 16 - 4 : 4
            color: sw.checked ? Theme.textValue : Theme.textSoft
            gradient: Theme.rose ? knobG : null
            Gradient { id: knobG
                GradientStop { position: 0.3; color: sw.checked ? Theme.roseWhite : Theme.roseKnobTop }
                GradientStop { position: 1.0; color: sw.checked ? Theme.rosePearl : Theme.roseKnobFoot } }
            scale: tap.pressed ? 0.9 : 1.0
            antialiasing: true
            Behavior on x { NumberAnimation { duration: Theme.rose ? Theme.durBase : Theme.durQuick
                easing.type: Theme.rose ? Easing.BezierSpline : Easing.Linear; easing.bezierCurve: Theme.curveSnap } }
            Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
        }
    }

    HoverHandler {
        id: hov
        enabled: sw.enabled
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: sw.enabled
        onTapped: sw.activate()
    }

    focus: false
    activeFocusOnTab: sw.enabled
    // B7: "<row title>, check box, checked": the label is the row's, the state is ours.
    Accessible.role: Accessible.CheckBox
    Accessible.name: Theme.a11yLabel(sw)
    Accessible.checkable: true
    Accessible.checked: sw.checked
    Accessible.focusable: true
    Accessible.onToggleAction: sw.activate()
    Accessible.onPressAction: sw.activate()
    Keys.onSpacePressed: sw.activate()
    Keys.onReturnPressed: sw.activate()
    Keys.onEnterPressed: sw.activate()

    RoseRing {
        anchors.fill: parent
        shown: sw.activeFocus && sw.enabled
        gap: 3; ringRadius: Theme.rFull; roseRadius: sw.height / 2
        today: Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave: keyboard ring
    }

    StatusPip {
        color: Theme.pipInk(kind)
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -2
        anchors.topMargin: -3
        kind: sw.failed ? "amber" : (sw.pending ? "ice" : "off")
        pulse: sw.pending || sw.failed
        z: 8
    }
}
