import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── FANS ──────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    property alias fanChoice: fanChoice
    anchors.fill: parent
    visible: win.view === "Fans"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: qsTr("Fans")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        LiveMark {
            actual: HardwareCaps.fanMode === win.wantFan && win.wantFan.length > 0
            want: true
            armed: win.refFanMark.armed
            failed: win.refFanMark.failed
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
                    out.push({ value: m.value, label: win.fanLabel(m.value) });
                }
                return out;
            }
            onChosen: function (v) { win.setFan(v); }
        }
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        text: win.ecState
              ? qsTr("Speeds come from the embedded controller. Fan mode %1 · Cooler Boost %2 · Shift mode %3 · EC firmware %4.")
                  .arg(win.ecState.fan_mode || "—").arg(win.ecState.cooler_boost || "—").arg(win.ecState.shift_mode || "—").arg(win.ecState.fw_version || "—")
              : (HardwareCaps.canSetFan ? qsTr("Automatic hands the fans back to the firmware. The other steps are the speeds this controller can actually tell apart — not a percentage dial.")
                 : (HardwareCaps.pwm.length > 0 ? qsTr("This machine's PWM is read-only — the firmware owns the fans. Readings only.")
                    : qsTr("RPM only. This hardware does not expose fan control.")))
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
    }
    // the real fans — big
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 128
        Layout.maximumHeight: 128
        spacing: Theme.s4
        visible: win.mainFans.length > 0
        Repeater {
            model: win ? win.mainFans : []             // (the window may be let go while a tile is still updating)
            HwLiveTile { win: hw ? hw.win : null;
                required property var modelData
                kicker: String(modelData.name).toUpperCase()
                value: modelData.pct !== null ? String(Math.round(modelData.pct)) : String(Math.round(modelData.rpm))
                unit: modelData.pct !== null ? "%" : qsTr("rpm")
                sub: (modelData.rpm !== null && modelData.pct !== null ? Math.round(modelData.rpm) + qsTr(" rpm · ") : "")
                     + qsTr("from the %1").arg(modelData.src)
                series: win ? win.sensHist[modelData.id] || [] : []
                lo: 0
                hi: modelData.pct !== null ? 100 : Math.max(3000, (win ? win.sensHi[modelData.id] || 0 : 0) * 1.1)
                warn: modelData.pct !== null && modelData.pct >= 95
                tip: modelData.id
            }
        }
    }
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        visible: win.sensLoaded && win.mainFans.length === 0
        text: qsTr("No fan on this machine reports a speed that can be trusted.")
        color: Theme.swaText
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
    }
    HwPanel {
        id: fanHist
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 300
        kicker: qsTr("SPEED HISTORY · LAST 3 MINUTES")
        trailing: win.sensLoaded ? qsTr("updates every %1 s").arg(Math.round(win.pollMs / 1000)) : qsTr("reading…")
        pipKind: win.sensLoaded ? "ice" : "off"
        readonly property var rows: {
            var o = [];
            for (var i = 0; i < win.mainFans.length; i++)
                o.push({ id: win.mainFans[i].id, name: win.mainFans[i].name, kind: win.mainFans[i].pct !== null ? "pwm" : "fan",
                         v: win.mainFans[i].pct !== null ? win.mainFans[i].pct : win.mainFans[i].rpm, dim: false });
            for (var t = 0; t < win.tachFans.length; t++)
                o.push({ id: win.tachFans[t].id, name: qsTr("Tachometer · %1").arg(win.tachFans[t].label), kind: "fan", v: win.tachFans[t].rpm, dim: false, small: true });
            if (win.fanShowAll)
                for (var k = 0; k < win.hwFans.length; k++)
                    if (win.hwFans[k].bogus || win.hwFans[k].dead)
                        o.push({ id: win.hwFans[k].id, name: win.chipName(win.hwFans[k].chip) + " · " + win.hwFans[k].label, kind: "fan", v: win.hwFans[k].rpm, dim: true });
            return o;
        }
        Repeater {
            model: fanHist.rows
            RowLayout {
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.maximumHeight: modelData.dim ? 30 : (modelData.small ? 56 : 96)
                spacing: Theme.s4
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: win.copyMenu(modelData.name, win.fmtSens(modelData.kind, modelData.v))
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 190
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: modelData.dim ? FaceKit.instDim : Theme.swaText
                    font.family: Theme.fUi
                    font.pixelSize: modelData.dim ? Theme.tCaption : Theme.tLabel
                    elide: Text.ElideRight
                }
                SetSpark {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: values.length > 1
                    values: win ? win.sensHist[modelData.id] || [] : []        // (as above: the window may be let go first)
                    lo: 0
                    hi: modelData.kind === "pwm" ? 100 : NaN
                    on: modelData.dim ? FaceKit.instLine : FaceKit.instAcc
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.preferredWidth: 96
                    horizontalAlignment: Text.AlignRight
                    text: win.fmtSens(modelData.kind, modelData.v)
                    color: modelData.dim ? FaceKit.instDim : Theme.swaText
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tLabel
                    font.weight: modelData.dim ? Font.Normal : Theme.wStrong
                    font.features: ({ "tnum": 1 })
                }
            }
        }
        Item { Layout.fillHeight: true }
    }
    // firmware readings that cannot be the real speed, and channels nothing is plugged into
    HwPanel {
        Layout.fillWidth: true
        Layout.preferredHeight: fwCol.implicitHeight + 64
        Layout.maximumHeight: fwCol.implicitHeight + 64
        visible: win.hwFans.length > 0
        kicker: win.ecFans.length ? qsTr("FAN TACHOMETERS · FIRMWARE (%1)").arg(win.chipName(win.hwFans[0].chip)) : qsTr("OTHER FAN CHANNELS")
        pipKind: "off"
        ColumnLayout {
            id: fwCol
            Layout.fillWidth: true
            spacing: Theme.s2
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: win.ecFans.length
                      ? qsTr("Measured speeds from the firmware's tachometers — about 4,000 rpm in normal running, rising to about 8,600 rpm while Cooler Boost is on. The firmware does not say which physical fan each channel is, so they are numbered; the embedded controller's percentages above name them.")
                      : (win.hwFans.some(function (f) { return f.bogus; }) ? qsTr("Readings above 12,000 rpm are faults, not speeds — no laptop fan spins that fast.") : qsTr("Channels that read zero and never move have nothing plugged in."))
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: win.hwFans.filter(function (f) { return !f.dead || win.fanShowAll; })
                    HwChipTag {
                        required property var modelData
                        text: modelData.label + " · " + (modelData.dead ? qsTr("not connected") : (modelData.bogus ? qsTr("fault (%1 rpm)").arg(Math.round(modelData.rpm)) : Math.round(modelData.rpm).toLocaleString(Qt.locale(), "f", 0) + " rpm"))
                        on: !modelData.dead && !modelData.bogus
                    }
                }
            }
            HwIceBtn {
                visible: win.fanHidden > 0
                text: win.fanShowAll ? qsTr("Hide unconnected channels") : qsTr("Show all channels (%1 not connected)").arg(win.fanHidden)
                onTapped: win.fanShowAll = !win.fanShowAll
            }
        }
    }
}
