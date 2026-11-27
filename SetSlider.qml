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
    readonly property color markOn: FaceKit.l5
    readonly property color markFocus: FaceKit.l0
    readonly property color markPeak: FaceKit.l6
    readonly property color markHairline: FaceKit.seam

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
        text: FaceKit.zero(sld.format(sld._shown) + sld.suffix)
        color: drag.active || hov.hovered || sld.activeFocus ? FaceKit.text : FaceKit.muted
        font.family: FaceKit.fTech
        font.weight: Font.Bold
        font.pixelSize: Theme.tHead
        horizontalAlignment: Text.AlignRight
        width: Math.max(34, metrics.width)
        Behavior on color { ColorAnimation { duration: Theme.durQuick } }

        TextMetrics {
            id: metrics
            font: readout.font
            text: FaceKit.zero(sld.format(sld.to) + sld.suffix)
        }
    }

    // PIP SLIDER: a strip of 4px pips with 2px gaps; the lit ones are the value;
    // a tall bar is the thumb.
    Item {
        id: trackArea
        anchors.left: parent.left
        anchors.right: readout.left
        anchors.rightMargin: Theme.s5
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height

        readonly property int pipN: Math.max(4, Math.floor((width + 2) / 6))
        readonly property int litN: Math.round(sld._frac * pipN)

        Row {
            id: rail
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                model: trackArea.pipN
                delegate: Rectangle {
                    required property int index
                    width: Math.max(2, (trackArea.width - (trackArea.pipN - 1) * 2) / trackArea.pipN)
                    height: 10
                    color: index < trackArea.litN
                           ? (drag.active ? sld.markPeak : sld.markOn)
                           : FaceKit.a(FaceKit.seam, 0.30)
                }
            }
        }

        Rectangle {
            id: thumb
            width: 3
            height: parent.height - 6
            radius: 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(trackArea.width - width, sld._frac * trackArea.width - width / 2))
            color: FaceKit.white
            opacity: sld.enabled ? 1 : 0.5
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 6
                height: parent.height + 4
                radius: 4
                color: "transparent"
                border.width: 2
                border.color: FaceKit.a(sld.markOn, drag.active || hov.hovered ? 0.30 : 0.14)
            }
        }

        Repeater {
            model: (sld.snap > 0 && sld._span / sld.snap <= 12)
                   ? Math.round(sld._span / sld.snap) + 1 : 0
            delegate: Rectangle {
                required property int index
                width: 2
                height: 2
                radius: 1
                color: sld.markHairline
                x: (trackArea.width - 2) * (index / Math.max(1, Math.round(sld._span / sld.snap)))
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 10
            }
        }

        HoverHandler { id: hov; enabled: sld.enabled; cursorShape: Qt.PointingHandCursor }

        TapHandler {
            enabled: sld.enabled
            onTapped: function (point) {
                sld._commit(sld.from + (point.position.x / trackArea.width) * sld._span, true);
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
                            + (drag.centroid.position.x / trackArea.width) * sld._span,
                            false);
            }
            onActiveChanged: if (!drag.active) sld._commit(sld._shown, true)
        }
    }

    activeFocusOnTab: true
    readonly property real _kbStep: sld.snap > 0 ? sld.snap : sld._span / 100
    Keys.onLeftPressed:  sld._commit(sld._shown - sld._kbStep, true)
    Keys.onRightPressed: sld._commit(sld._shown + sld._kbStep, true)
    Keys.onPressed: function (e) {
        if (e.key === Qt.Key_Home) { sld._commit(sld.from, true); e.accepted = true; }
        else if (e.key === Qt.Key_End) { sld._commit(sld.to, true); e.accepted = true; }
    }


    Rectangle {
        anchors.fill: parent
        anchors.margins: -2
        radius: 4
        color: "transparent"
        visible: sld.activeFocus && sld.enabled
        border.width: 2
        border.color: FaceKit.a(sld.markFocus, 0.8)
    }
}
