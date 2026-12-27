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

    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): the track is a deep black pool, OFF = a hollow white ring knob,
    // ON = a lit (white-fading) track + a solid white knob. Hover deepens/spreads the pool, press settles the knob,
    // focus = the 1.5 px white ring. Eases off under Reduce motion (Theme.mbHoverMs = 0).
    readonly property bool bleed: Theme.mxBleed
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
    // Midnight Ink: the track is a small matte well, the knob a raised tile, ON = accentIceDim.
    // polish-1207 P2 — THE KNOB IS THE LIT PART. Rendered 12-07 04:00 (fence polish-a, Settings > Sound) the first
    // port had it backwards in both states: OFF was a flat `matteControl` knob on a `matteWell` track, ~1.1:1, so a
    // row with a switch in it looked like a row with nothing in it; ON was a near-BLACK knob punched out of a flat
    // ice slab, which reads as a hole rather than a control. The mock (`.tg`) is a lit track with a WHITE knob, both
    // with a top sheen and the knob casting a small shadow, and the track a 90deg ramp rather than one flat colour.
    Loader {
        active: sw.bleed; visible: active
        anchors.fill: parent
        sourceComponent: Item {
                id: bsw
                MbPool { id: bpool; anchors.fill: parent; kind: "deep"; radius: height / 2; wear: false
                    feather: [8, 3, 1]; hover: hov.hovered || sw.rowHot || tap.pressed; focused: sw.activeFocus && sw.enabled
                    strength: Theme.glassTone ? 0 : 1 }   // glass_tone (12-12): no feathered pool, the crisp plum pill below (as MbSwitch)
                Rectangle { visible: Theme.glassTone; anchors.fill: parent; radius: height / 2; antialiasing: true
                    color: hov.hovered || sw.rowHot ? Theme.swOffFillHot : Theme.swOffFill
                    border.width: 1; border.color: sw.checked ? Theme.swOnRim : Theme.mbA(hov.hovered || sw.rowHot || sw.activeFocus ? Theme.swOffRimHotA : Theme.swOffRimA)
                    Rectangle { anchors.fill: parent; anchors.margins: 1; radius: height / 2; antialiasing: true
                        opacity: sw.checked ? 1 : 0
                        Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.swOnFoot }      // ON = white light toward the knob (was plum, 12-12)
                            GradientStop { position: 1; color: Theme.swOnHead } } } }
                Rectangle { visible: !Theme.glassTone; anchors.fill: parent; radius: height / 2; antialiasing: true
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.mbA(0.04) }
                        GradientStop { position: 1; color: Theme.mbA(0.28) } }
                    opacity: sw.checked ? 1 : 0
                    Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } } }
                Rectangle {
                    id: bknob
                    width: 16; height: 16; radius: 8; y: 4; antialiasing: true
                    x: sw.checked ? bsw.width - 16 - 4 : 4
                    color: sw.checked ? Theme.mbW : Theme.swOffKnob
                    border.width: sw.checked ? 0 : Theme.swOffKnobRim; border.color: Theme.mbW
                    scale: tap.pressed ? 0.9 : 1.0
                    Behavior on x { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
                    Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } }
                    Behavior on scale { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.durInstant } }
                }
                Loader { active: sw.pending || sw.failed; visible: active; x: parent.width - 3; y: -3
                    sourceComponent: MbDot { hollow: sw.pending && !sw.failed } }
            }
    }
    // settings-freeze-1212: the two older looks of the switch are built only while one of them is on (110 hidden objects a switch)
    Loader {
        active: Theme.rose && !sw.bleed; visible: active
        anchors.fill: parent
        sourceComponent: Item {
                id: mtrack
                MatteWell { mx: Theme.mx; anchors.fill: parent; radius: height / 2; grain: false; strong: true; ringed: hov.hovered || sw.rowHot }
                // THEME ROLLOUT 12-11: the master's Deep well keeps only a shade line, which vanishes on the plum glass of the
                // flyout / Settings, so an OFF switch read as a lone knob. A warm hairline names the track (brighter on hover).
                Rectangle {
                    visible: Theme.mx && !sw.checked
                    anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"; border.width: 1
                    border.color: Theme.mxA(Theme.mxWarm, hov.hovered || sw.rowHot ? 0.24 : 0.13)
                }
                // 12-11 THE THREE BLACKS: OFF = the Deep groove (the MatteWell above) + a clear crystal knob + its hairline;
                // ON = the Raised track with the cream rim; the crystal knob catches the cream. Hover brightens the rim a little.
                // No colour anywhere. (12-11 Gate 2: the soft cream glow that rose from the track's foot is gone - it lifted the
                // black track above 17 sRGB; the rim carries ON.)
                Rectangle { visible: Theme.threeBlacks; anchors.fill: parent; radius: height / 2; antialiasing: true
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.tbRaisedTop }
                        GradientStop { position: 1; color: Theme.tbRaisedFoot } }
                    border.width: 1; border.color: hov.hovered || sw.rowHot ? Theme.tbOnFlatHot : Theme.tbOnFlat
                    opacity: sw.checked ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    LitRim { mx: Theme.mx; visible: Theme.litRims; anchors.fill: parent; radius: height / 2; on: true; hot: hov.hovered || sw.rowHot }
                }
                // ON: the track ramps across (deep teal into the ice), not one flat slab
                Rectangle { visible: !Theme.threeBlacks; anchors.fill: parent; radius: height / 2; antialiasing: true
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.matteTrackOnFoot }
                        GradientStop { position: 1; color: Theme.accentIceDim } }
                    opacity: sw.checked ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                    // the lit track's own 1 px top line
                    Rectangle { x: 3; y: 1; width: Math.max(0, parent.width - 6); height: 1; radius: 1
                        color: Qt.rgba(227/255, 250/255, 252/255, 0.20) }
                }
                CrystalCap {                                            // 12-11: the sapphire crystal knob
                    visible: Theme.threeBlacks
                    width: 16; height: 16; radius: 8; y: 4
                    x: sw.checked ? mtrack.width - 16 - 4 : 4
                    on: sw.checked; hot: hov.hovered || sw.rowHot; pressed: tap.pressed
                    scale: tap.pressed ? 0.9 : 1.0
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
                }
                Rectangle {                                             // the knob's contact shadow (0 1px 2px rgb(0 0 0/.6))
                    visible: !Theme.threeBlacks
                    width: 16; height: 16; radius: 8; y: 5; antialiasing: true
                    x: sw.checked ? mtrack.width - 16 - 4 : 4
                    color: Qt.rgba(0, 0, 0, 0.6)
                    scale: tap.pressed ? 0.9 : 1.0
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
                }
                Rectangle {
                    visible: !Theme.threeBlacks
                    width: 16; height: 16; radius: 8; y: 4; antialiasing: true
                    x: sw.checked ? mtrack.width - 16 - 4 : 4
                    gradient: Gradient {
                        GradientStop { position: 0; color: sw.checked ? Theme.matteKnobOnTop
                                                         : (tap.pressed || hov.hovered ? Theme.matteControlHover : Theme.matteKnobTop) }
                        GradientStop { position: 1; color: sw.checked ? Theme.matteKnobOnFoot : Theme.matteKnobFoot } }
                    scale: tap.pressed ? 0.9 : 1.0
                    Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveSnap } }
                    Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
                    // the knob's own top sheen (inset 0 1px 0 --sheenHi); on the lit knob it is already white, so it rests
                    Rectangle { visible: !sw.checked; x: 4; y: 1; width: parent.width - 8; height: 1; radius: 1
                        color: Theme.matteSheenHi }
                }
            }
    }
    Loader {
        active: !Theme.rose && !sw.bleed; visible: active
        anchors.fill: parent
        sourceComponent: RoseFace {
                id: track
                on: sw.checked
                hot: hov.hovered || sw.rowHot
                pressed: tap.pressed
                sink: false
                carved: true; small: true
                rimFloor: 0.56
                roseRadius: height / 2
                radius: Theme.rFull
                // the pointer over it lights it in BOTH states (an on switch had no hover at all: KitTest, lane 1).
                // At rest the approved values (StSwitch: accent 0.85 / textDim 0.22); under the pointer one rung up.
                color: sw.checked ? Theme.soften(Theme.accent, hov.hovered ? Theme.aSolid : Theme.aFocus)
                                  : Theme.soften(Theme.swLabel, hov.hovered ? Theme.aHover : Theme.aRim)
                border.width: 1
                border.color: sw.checked ? Theme.soften(Theme.weave, hov.hovered ? 0.95 : 0.75)     // copper weave: the rim of what is on
                                         : Theme.soften(Theme.uiSeam, hov.hovered ? Theme.aFocus : Theme.aStrong)
                Rectangle {
                    id: knob
                    width: 16; height: 16; radius: 8; y: 4
                    x: sw.checked ? track.width - 16 - 4 : 4
                    color: sw.checked ? Theme.swText : Theme.swBody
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
        shown: sw.activeFocus && sw.enabled && !sw.bleed
        gap: 3; ringRadius: Theme.rFull; roseRadius: sw.height / 2
        today: Theme.threeBlacks ? Theme.tbFocusRim : Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // 12-11: the cream focus rim (was the graphite weave)
    }

    Loader { active: !sw.bleed && (sw.failed || sw.pending); visible: active; anchors { right: parent.right; top: parent.top; rightMargin: -2; topMargin: -3 } z: 8
        sourceComponent: StatusPip { mx: Theme.mx
            tip: true
            color: Theme.pipInk(kind)
            kind: sw.failed ? "amber" : (sw.pending ? "ice" : "off")
            pulse: sw.pending || sw.failed
        } }
}
