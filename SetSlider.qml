pragma ComponentBehavior: Bound
// Nyxus Suxyn — a settings SLIDER.
//
// Same two modes as `SetSwitch`: bind it to a store key and it saves itself,
// or drive it and answer `moved`. A slider adds two things a switch does not
// need, and both exist because of how sliders are actually used:
//
//   `live`      whether dragging emits continuously or only on release.
//               ON for anything you judge by eye or ear while you move it —
//               volume, text size, pointer speed. OFF for anything whose
//               application costs something (a resolution change, a command
//               per step), because a continuous drag would fire it sixty
//               times a second. The store's own write is debounced either
//               way, so `live: true` is not a file-write storm; it is a
//               binding storm, which is a different budget.
//
//   `snap`      step size. 0 is continuous. A slider with no step is why
//               people end up with a text scale of 1.0374.
//
// The readout is part of the control, not a label next to it. A slider whose
// value you cannot read is a guess, and "boring details" is the standard here:
// a font-size slider that does not say "14 pt" has not done its job.
// ── REDESIGN BUILD PHASE 2026-11-28 · the face ──────────────────────────────
// The slider now wears the approved one (.preview-home/shell/FxBar.qml, the volume and brightness
// bars of the approved flyout render): an 8 px groove, filled in the look's own gradient up to the
// value, and a 16 px round knob. It replaces the rail of 60-odd lit pips with a white bar for a thumb. The contract and the commit
// logic below are untouched - `key`, `value`, `from`/`to`/`snap`, `live`, `format`, `suffix`,
// `moved()`, `released()`, the arrow / Home / End keys - so no page changed.
// NEW (INTERACTION_GAPS 15): the wheel moves it, one step a notch.
import QtQuick

Item {
    id: sld

    property string key: ""
    // Log this name on the diagnostic bus without binding the store.
    property string logAs: ""
    property real defaultValue: 1.0

    property real from: 0.0
    property real to: 1.0
    property real snap: 0.0

    property real value: sld.key !== ""
                         ? SettingsStore.numberValue(sld.key, sld.defaultValue)
                         : sld.defaultValue

    property bool live: true

    // How the number is shown. Return a string; the default prints sensible
    // precision rather than "0.6000000000000001".
    property var format: function (v) {
        var span = Math.abs(sld.to - sld.from);
        if (sld.snap >= 1 || span >= 50)
            return String(Math.round(v));
        return v.toFixed(2);
    }

    property string suffix: ""
    // Kept so SetPage* callers (`tone: page.tone`) do not break. Paint is
    // the SliderRow light-bar: primary fill, interactive cap. Never sweepAt.
    property real tone: 0.35

    signal moved(real value)
    signal released(real value)

    implicitWidth: 200
    implicitHeight: 32
    opacity: sld.enabled ? 1.0 : 0.4

    readonly property real _span: Math.max(1e-6, sld.to - sld.from)
    readonly property real _frac: Math.max(0, Math.min(1, (sld._shown - sld.from) / sld._span))

    function _quantise(v) {
        var c = Math.max(sld.from, Math.min(sld.to, v));
        if (sld.snap > 0)
            c = sld.from + Math.round((c - sld.from) / sld.snap) * sld.snap;
        return Math.max(sld.from, Math.min(sld.to, c));
    }

    // TRK-3462: `_commit` used to do `sld.value = q`, and a JS assignment
    // DESTROYS the `value:` binding — the default store binding in key-bound
    // mode, the host's own (`value: Sys.volume`) in driven mode. After the
    // first touch the slider stopped following anything: a Reset of the page,
    // a volume moved by the media keys, brightness moved from the flyout —
    // none of them moved the handle again until the page was reloaded.
    // The fix is an OVERLAY: while interacting, `_pending` is what is shown;
    // the binding underneath is never written to. It reconciles the moment
    // the bound value changes, or after a short settle when it does not —
    // so the control ends on the truth, not on the wish.
    property real _pending: 0
    property bool _overlay: false
    readonly property real _shown: sld._overlay ? sld._pending : sld.value

    onValueChanged: { sld._overlay = false; overlaySettle.stop(); }

    Timer {
        id: overlaySettle
        interval: 400
        repeat: false
        onTriggered: sld._overlay = false
    }

    function _commit(v, final) {
        var q = sld._quantise(v);
        if (q === sld._shown && !final)
            return;
        sld._pending = q;
        sld._overlay = true;
        overlaySettle.restart();
        if (sld.key !== "" && (sld.live || final))
            SettingsStore.setValue(sld.key, q);
        if (sld.live || final)
            sld.moved(q);
        if (final) {
            sld.released(q);
            DiagnosticBus.logSlider(sld.logAs !== "" ? sld.logAs : sld.key, q, sld.from, sld.to);
        }
    }

    // ── the readout ─────────────────────────────────────────────────────
    Text {
        renderType: Theme.textCrisp
        id: readout
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: sld.format(sld._shown) + sld.suffix
        color: drag.active || hov.hovered || sld.activeFocus ? Theme.text : Theme.textMuted
        font.family: Theme.fNum
        font.pixelSize: Theme.tLabel
        horizontalAlignment: Text.AlignRight
        // Wide enough for the widest label the slider can show: either end AND the default, which
        // may be a word ("Default", "Par défaut") wider than any number (Q-023: it ran into the track).
        // Each is measured as a hidden Text in the readout's own renderer (Q-042: TextMetrics measures the
        // unhinted outline, 1 to 3 px short of the hinted line, so the value spilled past its box).
        width: Math.max(34, Math.ceil(widest.implicitWidth), Math.ceil(widestFrom.implicitWidth),
                        Math.ceil(widestDef.implicitWidth), Math.ceil(implicitWidth))
        Text {
            id: widest
            visible: false
            renderType: readout.renderType
            font: readout.font
            text: sld.format(sld.to) + sld.suffix
        }
        Text {
            id: widestFrom
            visible: false
            renderType: readout.renderType
            font: readout.font
            text: sld.format(sld.from) + sld.suffix
        }
        Text {
            id: widestDef
            visible: false
            renderType: readout.renderType
            font: readout.font
            text: sld.format(sld.defaultValue) + sld.suffix
        }
    }

    Item {
        Accessible.ignored: true
        id: trackArea
        anchors.left: parent.left
        anchors.right: readout.left
        anchors.rightMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height

        SmoothRect {
            id: rail
            anchors.verticalCenter: parent.verticalCenter
            x: 8; width: parent.width - 16; height: 8; radius: 4
            color: Theme.soften(Theme.void_, 0.9)
            border.width: 1; border.color: Theme.soften(Theme.text, Theme.aFaint)
            Rectangle {
                x: 1; y: 1; antialiasing: true
                width: Math.round(Math.max(parent.height - 2, (parent.width - 2) * sld._frac)); height: parent.height - 2
                radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.lookLayer[3] }
                    GradientStop { position: 1; color: Theme.lookLayer[5] }
                }
            }
            // copper weave: the lit end of the filled track (a thin warm tip, never a fill)
            Rectangle {
                visible: sld._frac > 0.001
                antialiasing: true
                width: 3; height: parent.height - 2; y: 1
                radius: 1.5
                x: Math.round(Math.max(parent.height - 2, (parent.width - 2) * sld._frac)) + 1 - width
                color: Theme.copperGlow
                opacity: drag.active || hov.hovered || sld.activeFocus ? 1.0 : 0.8
            }
            // detents, when there are few enough to mean something
            Repeater {
                model: (sld.snap > 0 && sld._span / sld.snap <= 12)
                       ? Math.round(sld._span / sld.snap) + 1 : 0
                delegate: Rectangle {
                    required property int index
                    width: 2; height: 2; radius: 1
                    color: Theme.soften(Theme.lookSeam, Theme.aStrong)
                    x: Theme.px((rail.width - 2) * (index / Math.max(1, Math.round(sld._span / sld.snap))))
                    y: 12
                }
            }
        }
        SmoothRect {
            id: thumb
            // dragging grows sharp: the thumb's real size in whole pixels
            property real hv: drag.active ? 1.12 : 1.0
            Behavior on hv { NumberAnimation { duration: Theme.durInstant } }
            width: Theme.grow(16, hv); height: Theme.grow(16, hv); radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(Math.min(rail.x + rail.width - width, Math.max(rail.x, rail.x + sld._frac * rail.width - width / 2)))
            color: Theme.text
            border.width: 1
            border.color: drag.active || hov.hovered ? Theme.copper : Theme.lookSeam
        }

        HoverHandler { id: hov; enabled: sld.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            enabled: sld.enabled
            onTapped: function (point) {
                sld._commit(sld.from + ((point.position.x - rail.x) / rail.width) * sld._span, true);
            }
        }
        DragHandler {
            id: drag
            enabled: sld.enabled
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            onCentroidChanged: {
                if (!drag.active)
                    return;
                sld._commit(sld.from
                            + ((drag.centroid.position.x - rail.x) / rail.width) * sld._span,
                            false);
            }
            onActiveChanged: if (!drag.active) sld._commit(sld._shown, true)
        }
        // the wheel: one keyboard step a notch, committed at once
        WheelHandler {
            enabled: sld.enabled
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (event) {
                var dir = event.angleDelta.y > 0 ? 1 : (event.angleDelta.y < 0 ? -1 : 0);
                if (dir !== 0)
                    sld._commit(sld._shown + dir * sld._kbStep, true);
            }
        }
    }

    activeFocusOnTab: true
    // B7: "<row title>, slider, 40" ; a reader's increase / decrease actions step like Left / Right
    Accessible.role: Accessible.Slider
    Accessible.name: Theme.a11yLabel(sld)
    Accessible.description: String(Math.round(sld._shown * 100) / 100)
    Accessible.focusable: true
    Accessible.onIncreaseAction: sld._commit(sld._shown + sld._kbStep, true)
    Accessible.onDecreaseAction: sld._commit(sld._shown - sld._kbStep, true)
    readonly property real _kbStep: sld.snap > 0 ? sld.snap : sld._span / 100
    Keys.onLeftPressed:  sld._commit(sld._shown - sld._kbStep, true)
    Keys.onRightPressed: sld._commit(sld._shown + sld._kbStep, true)
    // Up / Down step like Right / Left, PageUp / PageDown move a tenth of the range, as a desktop
    // slider does (verifier round 2, F5.3: they did nothing)
    Keys.onUpPressed:   sld._commit(sld._shown + sld._kbStep, true)
    Keys.onDownPressed: sld._commit(sld._shown - sld._kbStep, true)
    Keys.onPressed: function (e) {
        var page = Math.max(sld._kbStep, sld._span / 10);
        if (e.key === Qt.Key_Home) { sld._commit(sld.from, true); e.accepted = true; }
        else if (e.key === Qt.Key_End) { sld._commit(sld.to, true); e.accepted = true; }
        else if (e.key === Qt.Key_PageUp) { sld._commit(sld._shown + page, true); e.accepted = true; }
        else if (e.key === Qt.Key_PageDown) { sld._commit(sld._shown - page, true); e.accepted = true; }
    }

    SmoothRect {
        anchors.fill: parent
        anchors.margins: -2
        radius: Theme.r1
        color: "transparent"
        visible: sld.activeFocus && sld.enabled
        border.width: Theme.focusW
        border.color: Theme.soften(Theme.copper, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave: keyboard ring
    }
}
