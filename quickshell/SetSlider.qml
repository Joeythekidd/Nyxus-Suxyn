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

    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a 2 px black track, white fading up to the value, a white knob ringed
    // in black (MbBar). The readout is white, light weight, tabular. Hover/drag grow the knob; focus = a white ring.
    readonly property bool bleed: Theme.mxBleed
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
        color: sld.bleed ? (drag.active || hov.hovered || sld.activeFocus ? Theme.mbW : Theme.mbT1)
             : drag.active || hov.hovered || sld.activeFocus ? Theme.textValue : Theme.textSoft
        font.family: sld.bleed ? Theme.fUi : Theme.fNum
        font.features: sld.bleed ? ({ "tnum": 1 }) : ({})
        font.weight: sld.bleed ? Font.Light : Font.Normal
        font.pixelSize: sld.bleed ? Theme.typePx(13) : Theme.tLabel
        horizontalAlignment: Text.AlignRight
        width: Math.max(34, metrics.width)
        TextMetrics {
            id: metrics
            font: readout.font
            text: sld.format(sld.to) + sld.suffix
        }
    }

    Item {
        id: trackArea
        anchors.left: parent.left
        anchors.right: readout.left
        anchors.rightMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height

        MbBar {
            id: bbar
            visible: sld.bleed
            x: 8; width: parent.width - 16; y: Math.round((parent.height - 14) / 2); height: 14
            value: sld._frac; knob: true; knobD: drag.active ? 16 : (hov.hovered || sld.activeFocus ? 15 : 14)
            marks: (sld.snap > 0 && sld._span / sld.snap <= 12) ? (function () { var n = Math.round(sld._span / sld.snap), a = []; for (var i = 0; i <= n; i++) a.push(i / n); return a; })() : []
            Behavior on knobD { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuad } }
        }
        // keyboard focus: a 1.5 px white ring round the knob
        Rectangle { visible: sld.bleed && sld.activeFocus && sld.enabled; width: 26; height: 26; radius: 13; antialiasing: true
            color: "transparent"; border.width: 1.5; border.color: Theme.mbW
            x: bbar.x + bbar.width * sld._frac - 13; y: Math.round((parent.height - 26) / 2) }
        // settings-freeze-1212: the groove look is built only where it is drawn (a hidden groove was 130 objects a slider);
        // `rail` and `thumb` stay as plain items, because the pointer's maths reads their places
        Item { id: rail; visible: !sld.bleed; anchors.verticalCenter: parent.verticalCenter; x: 8; width: parent.width - 16; height: 8
          Loader { active: !sld.bleed; anchors.fill: parent; sourceComponent: SmoothRect {
            radius: 4
            color: Theme.rose ? "transparent" : Theme.soften(Theme.void_, 0.9)
            border.width: Theme.rose ? 0 : 1; border.color: Theme.soften(Theme.swText, Theme.aFaint)
            // ROSE (PORT.md 3.3): the carved groove, the ramp across the fill up to the pearl
            RoseGroove { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; slider: true
                fillW: sld._frac > 0.001 ? Math.round(Math.max(8, thumb.x - rail.x + 8)) : 0 }
            // THEME ROLLOUT 12-11: a warm hairline names the empty groove on the plum glass (the master well's shade line vanishes there)
            Rectangle { visible: Theme.rose && Theme.mx; anchors.fill: parent; radius: height / 2; antialiasing: true; color: "transparent"; border.width: 1
                border.color: Theme.mxA(Theme.mxWarm, 0.12) }
            Loader { active: !Theme.rose; visible: active; x: 1; y: 1; width: Math.round(Math.max(parent.height - 2, (parent.width - 2) * sld._frac)); height: parent.height - 2
                sourceComponent: Rectangle {
                    antialiasing: true
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.lookLayer[3] }
                        GradientStop { position: 1; color: Theme.lookLayer[5] }
                    }
                } }
            // copper weave: the lit end of the filled track (a thin warm tip, never a fill)
            Rectangle {
                visible: !Theme.rose && sld._frac > 0.001
                antialiasing: true
                width: 3; height: parent.height - 2; y: 1
                radius: 1.5
                x: Math.round(Math.max(parent.height - 2, (parent.width - 2) * sld._frac)) + 1 - width
                color: Theme.weaveGlow
                opacity: drag.active || hov.hovered || sld.activeFocus ? 1.0 : 0.8
            }
            // detents, when there are few enough to mean something
            Repeater {
                model: (sld.snap > 0 && sld._span / sld.snap <= 12)
                       ? Math.round(sld._span / sld.snap) + 1 : 0
                delegate: Rectangle {
                    required property int index
                    width: 2; height: 2; radius: 1
                    color: Theme.rose ? Theme.soften(Theme.roseLavender, 0.45) : Theme.soften(Theme.uiSeam, Theme.aStrong)
                    x: (rail.width - 2) * (index / Math.max(1, Math.round(sld._span / sld.snap)))
                    y: 12
                }
            }
          } }
        }
        Item {
            id: thumb
            visible: !sld.bleed
            width: 16; height: 16
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(Math.min(rail.x + rail.width - width, Math.max(rail.x, rail.x + sld._frac * rail.width - width / 2)))
            scale: !Theme.rose && drag.active ? 1.12 : 1.0
            Behavior on scale { NumberAnimation { duration: Theme.durInstant } }
            Loader { active: !sld.bleed; anchors.fill: parent; sourceComponent: SmoothRect {
                radius: 8
                color: Theme.rose ? "transparent" : Theme.swText
                border.width: Theme.rose ? 0 : 1
                border.color: drag.active || hov.hovered ? Theme.weave : Theme.uiSeam
                RosePearl { visible: Theme.rose; hot: hov.hovered || sld.activeFocus; held: drag.active }
            } }
        }

        HoverHandler { id: hov; enabled: sld.enabled; cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) sld._pageScrolls = sld._inScrollingPage() }
        TapHandler {
            enabled: sld.enabled
            onTapped: function (point) {
                sld.forceActiveFocus();     // a click picks this slider: from now on the wheel moves it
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
            onActiveChanged: { if (drag.active) sld.forceActiveFocus(); else sld._commit(sld._shown, true); }
        }
        // the wheel: one keyboard step a notch, committed at once. On a page that scrolls, the wheel belongs to the
        // page: turning it with the pointer passing over a slider must not change a setting by accident. It moves
        // this slider only once the slider has been picked (clicked, dragged or reached with Tab), which the white
        // ring round the knob shows. Where nothing can scroll (a sheet, a panel) the wheel moves it as before.
        WheelHandler {
            enabled: sld.enabled && (sld.activeFocus || !sld._pageScrolls)
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: function (event) {
                var dir = event.angleDelta.y > 0 ? 1 : (event.angleDelta.y < 0 ? -1 : 0);
                if (dir !== 0)
                    sld._commit(sld._shown + dir * sld._kbStep, true);
            }
        }
    }

    // true while this slider sits in something the wheel can scroll right now (read each time the pointer arrives;
    // true until then, so an unread state never changes a value)
    property bool _pageScrolls: true
    function _inScrollingPage() {
        for (var p = sld.parent; p; p = p.parent)
            if (p instanceof Flickable && p.interactive && p.contentHeight > p.height + 1)
                return true;
        return false;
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

    RoseRing {
        shown: sld.activeFocus && sld.enabled && !sld.bleed
        gap: 2; ringRadius: Theme.r1
        today: Theme.soften(Theme.weave, Theme.focusA > 0.85 ? Theme.focusA : 0.85)     // copper weave: keyboard ring
    }
}
