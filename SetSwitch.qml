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

    SmoothRect {
        id: track
        anchors.fill: parent
        radius: Theme.rFull
        // the pointer over it lights it in BOTH states (an on switch had no hover at all: KitTest, lane 1).
        // At rest the approved values (StSwitch: accent 0.85 / textDim 0.22); under the pointer one rung up.
        color: sw.checked ? Theme.soften(Theme.accent, hov.hovered ? Theme.aSolid : Theme.aFocus)
                          : Theme.soften(Theme.textDim, hov.hovered ? Theme.aHover : Theme.aRim)
        border.width: 1
        border.color: sw.checked ? Theme.soften(Theme.copper, hov.hovered ? 0.95 : 0.75)     // copper weave: the rim of what is on
                                 : Theme.soften(Theme.lookSeam, hov.hovered ? Theme.aFocus : Theme.aStrong)
        Rectangle {
            // pressed sinks sharp: the knob's real size in whole pixels, about its centre
            property real hv: tap.pressed ? 0.9 : 1.0
            readonly property int inset: (16 - width) / 2
            width: 2 * Math.round(Theme.grow(16, hv) / 2); height: width; radius: width / 2; y: 4 + inset
            x: (sw.checked ? track.width - 16 - 4 : 4) + inset
            color: sw.checked ? Theme.text : Theme.textMuted
            antialiasing: true
            Behavior on x { NumberAnimation { duration: Theme.durQuick } }
            Behavior on hv { NumberAnimation { duration: Theme.durInstant } }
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

    SmoothRect {
        anchors.fill: track
        anchors.margins: -3
        visible: sw.activeFocus && sw.enabled
        radius: Theme.rFull
        color: "transparent"
        border.width: Theme.focusW
        border.color: Theme.soften(Theme.copper, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave: keyboard ring
    }

    StatusPip {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -2
        anchors.topMargin: -3
        kind: sw.failed ? "amber" : (sw.pending ? "ice" : "off")
        pulse: sw.pending || sw.failed
        z: 8
    }
}
