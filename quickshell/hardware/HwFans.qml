pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── FANS ──────────────────────────────────────────────────
// T-0246: every fan has a card of its own that takes the page's height, with its speed and its three minutes (the speed
// and its history stood in two places before, and the lower half of the page was bare); below them the heat they work
// against, and the firmware's other channels where there are any.
HwSheet {
    id: hw
    page: "Fans"
    property alias fanChoice: fanChoice
    readonly property var kept: hw.win.kept
    readonly property var fans: hw.win.mainFans
    // the channels that are not a card above: tachometers beside a controller's percentages, faults, and (asked for) empty ones
    readonly property var others: hw.win.hwFans.filter(function (f) { return hw.win.ecFans.length || f.dead || f.bogus; })
    // readings that stopped must not look as if they still moved
    readonly property string stateWord: !hw.win.sensLoaded ? (hw.win.sensFailed ? qsTr("could not be read") : qsTr("reading…"))
                  : (hw.win.sensFailed ? qsTr("readings stopped — showing the last ones") : qsTr("updates every %1 s").arg(Math.round(hw.win.pollMs / 1000)))
    // what the fans cool: the processor's own sensor, and each graphics card that is awake and tells its heat
    readonly property var heats: {
        var o = [], w = hw.win, ct = w.cpuTemp;
        if (ct)
            o.push({ l: qsTr("Processor"), v: w.tempText(ct.c), k: "die", c: ct.c, s: w.sensorName(ct.name) });
        for (var i = 0; i < w.gpus.length; i++)
            if (w.gpus[i].sleeping !== true && w.hasValue(w.gpus[i].temp))
                o.push({ l: w.gpuNameAt(w.gpus[i].slot) || qsTr("Graphics"), v: w.tempText(w.gpus[i].temp), k: "gput:" + w.gpus[i].slot, c: w.gpus[i].temp, s: "" });
        return o;
    }
    HwPageHead {
        title: qsTr("Fans")
        line: hw.fans.length ? hw.win.pl(hw.fans.length, qsTr("fan"), qsTr("fans")) + " · " + hw.stateWord : hw.stateWord
        LiveMark {
            actual: HardwareCaps.fanMode === hw.win.wantFan && hw.win.wantFan.length > 0
            want: true
            armed: hw.win.refFanMark.armed
            failed: hw.win.refFanMark.failed
        }
        SetChoice {
            id: fanChoice
            visible: HardwareCaps.canSetFan
            value: HardwareCaps.fanMode
            segmentLimit: 4
            options: {
                var out = [];
                for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
                    var m = HardwareCaps.fanModes[i];
                    out.push({ value: m.value, label: hw.win.fanLabel(m.value) });
                }
                return out;
            }
            onChosen: function (v) { hw.win.setFan(v); }
        }
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        // "does not expose fan control" is the capability probe's answer: a probe that has not answered
        // (or died) may not make that claim — it says the probe's own state instead
        text: hw.win.ecState
              ? qsTr("Speeds come from the embedded controller. Fan mode %1 · Cooler Boost %2 · Shift mode %3 · EC firmware %4.")
                  .arg(hw.win.ecState.fan_mode || "—").arg(hw.win.ecState.cooler_boost || "—").arg(hw.win.ecState.shift_mode || "—").arg(hw.win.ecState.fw_version || "—")
              : (HardwareCaps.canSetFan ? qsTr("Automatic hands the fans back to the firmware. The other steps are the speeds this controller can actually tell apart — not a percentage dial.")
                 : (!hw.win.capsKnown ? hw.win.capsUnknownText()
                    : (HardwareCaps.pwm.length > 0 ? qsTr("This machine's PWM is read-only — the firmware owns the fans. Readings only.")
                       : qsTr("RPM only. This hardware does not expose fan control."))))
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
    }
    // the real fans
    GridLayout {
        id: fanGrid
        readonly property int cols: Math.max(1, Math.min(hw.fans.length, Math.floor(fanGrid.width / 360)))
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        Layout.minimumHeight: Math.ceil(hw.fans.length / fanGrid.cols) * (210 + Theme.s4) - Theme.s4
        visible: hw.fans.length > 0
        columns: fanGrid.cols
        columnSpacing: Theme.s4
        rowSpacing: Theme.s4
        Repeater {
            model: hw.fans.length
            HwFanCard {
                required property int index
                win: hw.win
                fan: hw.fans[index] || null
                pipKind: hw.win.sensFailed ? "amber" : "ice"
                trailing: hw.win.sensFailed ? hw.stateWord : qsTr("last 3 min")
                Layout.preferredWidth: 1
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 90
        visible: hw.fans.length === 0
        kicker: qsTr("FANS")
        trailing: hw.stateWord
        pipKind: hw.win.sensFailed ? "amber" : "off"
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: hw.win.sensLoaded ? qsTr("No fan on this machine reports a speed that can be trusted.") : hw.win.sensFailed ? qsTr("The fan speeds could not be read.") : qsTr("Reading the fans…")
            color: Theme.swaText
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            wrapMode: Text.WordWrap
        }
        Item { Layout.fillHeight: true }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        Layout.minimumHeight: 104
        visible: hw.heats.length > 0
        kicker: qsTr("WHAT THEY COOL")
        trailing: qsTr("last 3 min")
        pipKind: hw.heats.some(function (h) { return hw.win.stepOf("heat", h.c) > 0; }) ? "magma" : "ice"
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s7
            Repeater {
                model: hw.heats.length
                SmTrend {
                    id: ht
                    required property int index
                    readonly property var it: hw.heats[ht.index] || ({ l: "", v: "", k: "none", hot: false, s: "" })
                    win: hw.kept
                    Layout.fillHeight: true
                    label: ht.it.l
                    value: ht.it.v
                    sub: ht.it.s
                    valueColor: hw.win.toneOf("heat", ht.it.c)
                    series: [{ key: ht.it.k, color: hw.kept.cTeal, label: ht.it.l }]
                    yMax: 110
                    fmt: function (v) { return hw.win.tempText(v); }
                }
            }
        }
    }
    // firmware readings that cannot be the real speed, and channels nothing is plugged into
    HwPanel {
        id: fw
        Layout.fillWidth: true
        Layout.preferredHeight: Math.ceil(fw.snugH)
        Layout.minimumHeight: Math.ceil(fw.snugH)
        Layout.maximumHeight: Math.ceil(fw.snugH)
        visible: hw.others.length > 0
        kicker: hw.win.ecFans.length ? qsTr("FAN TACHOMETERS · FIRMWARE (%1)").arg(hw.win.chipName(hw.win.hwFans[0].chip)) : qsTr("OTHER FAN CHANNELS")
        pipKind: "off"
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: hw.win.ecFans.length
                  ? qsTr("Measured speeds from the firmware's tachometers — about 4,000 rpm in normal running, rising to about 8,600 rpm while Cooler Boost is on. The firmware does not say which physical fan each channel is, so they are numbered; the embedded controller's percentages above name them.")
                  : (hw.others.some(function (f) { return f.bogus; }) ? qsTr("Readings above 12,000 rpm are faults, not speeds — no laptop fan spins that fast.") : qsTr("Channels that read zero and never move have nothing plugged in."))
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WordWrap
        }
        GridLayout {
            id: otherGrid
            readonly property var shown: hw.others.filter(function (f) { return !f.dead || hw.win.fanShowAll; })
            Layout.fillWidth: true
            visible: otherGrid.shown.length > 0
            columns: Math.max(1, Math.min(otherGrid.shown.length, Math.floor(fw.width / 400)))
            columnSpacing: Theme.s7
            rowSpacing: Theme.s2
            Repeater {
                model: otherGrid.shown.length
                RowLayout {
                    id: oc
                    required property int index
                    readonly property var f: otherGrid.shown[oc.index] || ({ id: "", chip: "", label: "", rpm: null, dead: true, bogus: false })
                    readonly property string said: oc.f.dead ? qsTr("not connected") : (oc.f.bogus ? qsTr("fault (%1 rpm)").arg(Math.round(oc.f.rpm)) : Math.round(oc.f.rpm).toLocaleString(Qt.locale(), "f", 0) + " rpm")
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 26
                    spacing: Theme.s4
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: hw.win.copyMenu(oc.f.label, oc.said) }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: (hw.win.ecFans.length ? "" : hw.win.chipName(oc.f.chip) + " · ") + oc.f.label
                        color: oc.f.dead || oc.f.bogus ? FaceKit.instDim : Theme.swaText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        Layout.maximumWidth: 190
                    }
                    SetSpark {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        opacity: !oc.f.dead && values.length > 1 ? 1 : 0
                        values: hw.win.sensHist[oc.f.id] || []
                        lo: 0
                        on: oc.f.bogus ? FaceKit.instLine : FaceKit.instAcc
                    }
                    Text {
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: oc.said
                        color: oc.f.dead || oc.f.bogus ? FaceKit.instDim : Theme.swaText
                        font.family: Theme.fUi; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tCaption
                    }
                }
            }
        }
        HwIceBtn {
            visible: hw.win.fanHidden > 0
            text: hw.win.fanShowAll ? qsTr("Hide unconnected channels") : qsTr("Show all channels (%1 not connected)").arg(hw.win.fanHidden)
            onTapped: hw.win.fanShowAll = !hw.win.fanShowAll
        }
    }
}
