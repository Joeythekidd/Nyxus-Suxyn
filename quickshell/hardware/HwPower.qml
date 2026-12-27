pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── POWER ─────────────────────────────────────────────────
// T-0246: the battery leads the page, large, with what it gives drawn over three minutes; beside it every control in one
// even list with its name in front of it and what it is set to (they stood in a heap at the left of a bare half); below it
// the cell itself, drawn, with its health, and what draws the power. On a machine without a battery the controls and the
// speed have the page.
HwSheet {
    id: hw
    page: "Power"
    property alias eppChoice: eppChoice
    property alias govChoice: govChoice
    property alias platChoice: platChoice
    readonly property var kept: hw.win.kept
    readonly property var b: hw.win.batt
    readonly property bool cell: !!hw.b.present
    readonly property bool drawn: { if (!hw.visible) return false; var r = hw.kept.histRev; return hw.kept.spanOf("draw") !== null; }
    readonly property bool low: hw.cell && hw.win.hasValue(hw.b.pct) && hw.b.pct <= 15
    readonly property string time: hw.win.hasValue(hw.b.time_min) ? (hw.b.time_kind === "full" ? qsTr("full in %1") : qsTr("%1 left")).arg(Math.floor(hw.b.time_min / 60) + "h " + (hw.b.time_min % 60) + "m")
                                  : /^(dis)?charging$/i.test(String(hw.b.status)) ? qsTr("time not reported") : qsTr("steady / not discharging")
    // the graphics cards that are awake and tell what they draw
    readonly property var cards: hw.win.gpus.filter(function (g) { return g.sleeping !== true && hw.win.hasValue(g.power_draw); })
    function told(v, digits, unit) { return hw.win.hasValue(v) ? Number(v).toFixed(digits) + " " + unit : qsTr("not reported"); }

    // one control: its name, then the control itself with its mark, in one column with the others
    component HwCtl: RowLayout {
        id: ctl
        property string label: ""
        Layout.fillWidth: true
        Layout.maximumHeight: Number.POSITIVE_INFINITY
        Layout.preferredHeight: Math.max(36, ctl.implicitHeight)      // every line as high as the next, whatever stands in it
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: Theme.typePx(108)
            textFormat: Text.PlainText
            text: ctl.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }
    component Word: Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
    }

    HwPageHead {
        title: qsTr("Power")
        line: !hw.win.snapLoaded ? (hw.win.snapFailed ? qsTr("The power readings could not be read.") : qsTr("Reading the machine's power state…"))
              : (!hw.cell ? qsTr("desktop — no battery") : hw.b.ac === true ? qsTr("connected to power") : hw.b.ac === false ? qsTr("on battery") : qsTr("battery present"))
                + (hw.win.profile.length ? " · " + qsTr("%1 mode").arg(hw.win.powerLabel(hw.win.profile)) : "")
    }
    // battery and controls beside each other, and under one another in a window too narrow for the controls' choices
    GridLayout {
        id: leadGrid
        readonly property bool stacked: hw.width < 760
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        Layout.minimumHeight: Math.ceil(leadGrid.stacked ? (hw.cell ? 230 : 100) + Theme.s4 + ctlPanel.snugH : Math.max(hw.cell ? 210 : 100, ctlPanel.snugH))
        columns: leadGrid.stacked ? 1 : 2
        columnSpacing: Theme.s4
        rowSpacing: Theme.s4
        HwPanel {
            id: batt
            Layout.fillHeight: true
            Layout.minimumHeight: leadGrid.stacked ? 230 : 0
            Layout.preferredWidth: 5
            visible: hw.cell
            kicker: qsTr("BATTERY")
            trailing: hw.drawn ? qsTr("power, last 3 min") : qsTr("charge, last 3 min")
            pipKind: hw.low ? "magma" : "ice"
            SmReading {
                crown: Theme.s2
                px: Math.max(Theme.typePx(40), Math.min(Theme.typePx(84), Math.round(Math.min(batt.height * 0.24, batt.width * 0.13))))
                text: hw.win.hasValue(hw.b.pct) ? String(hw.b.pct) : ""
                unit: "%"
                tone: hw.low ? hw.win.heatGlow : Theme.swaText
                facts: [hw.b.status ? String(hw.b.status) : "", hw.time].filter(function (x) { return x.length > 0; }).join(" · ")
                SmStats {
                    room: "18.88 Wh"
                    SmStat { label: qsTr("Draw"); value: hw.win.hasValue(hw.b.power_w) ? hw.told(hw.b.power_w, 1, "W") : "—" }     // full on the charger, a battery tells none
                    SmStat { label: qsTr("Voltage"); value: hw.told(hw.b.voltage_v, 2, "V") }
                    SmStat { label: qsTr("Charge"); value: hw.told(hw.b.now_wh, 1, "Wh") }
                }
                HwMeterRow { win: hw.win; labelW: 0; valueW: 0; fill: hw.win.frac(hw.b.pct, 100); warn: hw.low }
            }
            SmChart {
                win: hw.kept
                emptyText: hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : qsTr("gathering…")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 56
                Layout.topMargin: Theme.s2
                yMax: hw.drawn ? 0 : 100
                floorMax: 10
                fmt: function (v) { return hw.drawn ? Number(v).toFixed(1) + " W" : Math.round(v) + "%"; }
                series: hw.drawn ? [{ key: "draw", color: hw.kept.cTeal, label: qsTr("Draw") }] : [{ key: "batt", color: hw.kept.cTeal, label: qsTr("Charge") }]
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            visible: !hw.cell
            kicker: qsTr("BATTERY")
            pipKind: hw.win.snapFailed && !hw.win.snapLoaded ? "amber" : "off"
            Word {
                // "no battery" is the snapshot's answer; until a snapshot has really arrived the honest word
                // is that nothing has been read, not that the machine is a desktop
                text: hw.win.snapLoaded ? qsTr("No battery is present — this machine runs on AC only. Governor, boost and the power profile above are the levers that matter here.")
                                        : (hw.win.snapFailed ? qsTr("The power readings could not be read, so whether a battery is present is unknown.") : qsTr("Reading the machine's power state…"))
            }
            Item { Layout.fillHeight: true }
        }
        HwPanel {
            id: ctlPanel
            Layout.fillHeight: true
            Layout.minimumHeight: leadGrid.stacked ? Math.ceil(ctlPanel.snugH) : 0
            Layout.preferredWidth: 4
            kicker: qsTr("CONTROLS")
            trailing: hw.win.hasPower ? qsTr("via %1").arg(hw.win.power.via || "") : ""
            pipKind: hw.win.anyFailed ? "amber" : "ice"
            HwRows {
                most: 66
                gap: Theme.s1
                HwCtl {
                    label: qsTr("Power mode")
                    SetChoice {
                        visible: hw.win.hasPower
                        value: hw.win.power.active || ""
                        options: {
                            var out = [];
                            var modes = hw.win.power.modes || [];
                            for (var i = 0; i < modes.length; i++)
                                out.push({ value: modes[i], label: hw.win.powerLabel(modes[i]) });
                            return out;
                        }
                        onChosen: function (v) { hw.win.setPower(v); }
                    }
                    Item { visible: !hw.win.hasPower }
                    Word {
                        visible: !hw.win.hasPower
                        // the absence is a fact of the snapshot: a dead snapshot may not claim it
                        text: hw.win.snapLoaded ? qsTr("No power-profiles-daemon on this machine.")
                                                : (hw.win.snapFailed ? qsTr("The power readings could not be read.") : qsTr("Reading…"))
                    }
                    Item { visible: hw.win.hasPower; Layout.fillWidth: true }
                }
                HwCtl {
                    visible: HardwareCaps.canSetProfile && !hw.win.hasPower
                    label: qsTr("Firmware profile")
                    LiveMark {
                        actual: !!(HardwareCaps.platformProfile && HardwareCaps.platformProfile.value === hw.win.wantPlat)
                        want: true
                        armed: hw.win.refPlatMark.armed
                        failed: hw.win.refPlatMark.failed
                    }
                    SetChoice {
                        id: platChoice
                        value: HardwareCaps.platformProfile ? HardwareCaps.platformProfile.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.platformProfile ? (HardwareCaps.platformProfile.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: hw.win.powerLabel(ch[i]) });
                            return out;
                        }
                        onChosen: function (v) { hw.win.setPlat(v); }
                    }
                    Item { Layout.fillWidth: true }
                }
                HwCtl {
                    label: qsTr("CPU governor")
                    LiveMark {
                        actual: !!(HardwareCaps.governor && HardwareCaps.governor.value === hw.win.wantGov)
                        want: true
                        armed: hw.win.refGovMark.armed
                        failed: hw.win.refGovMark.failed
                    }
                    SetChoice {
                        id: govChoice
                        visible: HardwareCaps.canSetGovernor
                        value: HardwareCaps.governor ? HardwareCaps.governor.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: ch[i] });
                            return out;
                        }
                        onChosen: function (v) { hw.win.setGov(v); }
                    }
                    Word {
                        visible: !HardwareCaps.canSetGovernor
                        // "has no governor" is the probe's answer: before it answers (or when it died) that claim is a lie
                        text: HardwareCaps.hasGovernor
                              ? qsTr("%1, and nothing may write it.").arg(HardwareCaps.governor && HardwareCaps.governor.value ? String(HardwareCaps.governor.value) : hw.win.n(hw.win.cpu.governor))
                              : (hw.win.capsKnown ? qsTr("This machine has no cpufreq governor.") : hw.win.capsUnknownText())
                    }
                    Item { visible: HardwareCaps.canSetGovernor; Layout.fillWidth: true }
                }
                HwCtl {
                    visible: HardwareCaps.hasEpp
                    label: qsTr("Energy preference")
                    LiveMark {
                        actual: !!(HardwareCaps.epp && HardwareCaps.epp.value === hw.win.wantEpp)
                        want: true
                        armed: hw.win.refEppMark.armed
                        failed: hw.win.refEppMark.failed
                    }
                    SetChoice {
                        id: eppChoice
                        visible: HardwareCaps.canSetEpp
                        segmentLimit: 2
                        value: HardwareCaps.epp ? HardwareCaps.epp.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: String(ch[i]).replace(/_/g, " ") });
                            return out;
                        }
                        onChosen: function (v) { hw.win.setEpp(v); }
                    }
                    Word {
                        // a name with nothing after it said neither what is set nor why it cannot be changed
                        visible: !HardwareCaps.canSetEpp
                        text: HardwareCaps.epp && HardwareCaps.epp.value ? qsTr("%1, and nothing may write it.").arg(String(HardwareCaps.epp.value).replace(/_/g, " ")) : qsTr("not reported")
                    }
                    Item { visible: HardwareCaps.canSetEpp; Layout.fillWidth: true }
                }
                HwCtl {
                    label: qsTr("CPU Boost")
                    LiveMark {
                        actual: hw.win.boost === true
                        want: hw.win.wantBoost
                        armed: hw.win.refBoostMark.armed
                        failed: hw.win.refBoostMark.failed
                    }
                    SetSwitch {
                        checked: hw.win.boost === true
                        enabled: hw.win.hasBoost
                        pending: hw.win.refBoostMark.pending
                        failed: hw.win.refBoostMark.failed
                        onToggled: function (v) { hw.win.setBoost(v); }
                    }
                    Word {
                        visible: !hw.win.hasBoost
                        text: hw.win.snapLoaded ? qsTr("No cpufreq/boost and no intel_pstate/no_turbo on this kernel.") : hw.win.snapFailed ? qsTr("could not be read") : qsTr("Reading…")
                    }
                    Word { visible: hw.win.hasBoost; text: hw.win.boost === true ? qsTr("on") : hw.win.boost === false ? qsTr("off") : "—" }
                }
                HwCtl {
                    label: qsTr("Nyxus profile")
                    Item {}                             // where the others have their mark
                    Word { Layout.fillWidth: false; color: Theme.swaText; text: hw.win.profInUse >= 0 ? String(hw.win.profiles[hw.win.profInUse].name) : qsTr("Custom") }
                    HwIceBtn { text: qsTr("Open Profiles"); onTapped: { hw.win.query = ""; hw.win.tab = "Profiles"; } }
                    Item { Layout.fillWidth: true }
                }
                HwCtl { label: qsTr("Clock driver"); Item {} Word { text: hw.win.cpu.driver ? String(hw.win.cpu.driver) : qsTr("not reported") } }
                HwCtl { label: qsTr("Up for"); Item {} Word { text: (hw.win.uptime && hw.win.uptime.text) ? String(hw.win.uptime.text) : "—" } }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        Layout.minimumHeight: Math.ceil(Math.max(hw.cell ? health.snugH : 0, 150))
        spacing: Theme.s4
        HwPanel {
            id: health
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            visible: hw.cell
            kicker: qsTr("BATTERY HEALTH")
            trailing: hw.b.name ? String(hw.b.name) : ""
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s7
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    spacing: Theme.s4
                    SmReading {
                        crown: Theme.s2
                        px: Math.max(Theme.typePx(34), Math.min(Theme.typePx(60), Math.round(Math.min(health.height * 0.2, health.width * 0.08))))
                        room: "100.0"
                        text: hw.win.hasValue(hw.b.health_pct) ? String(hw.b.health_pct) : ""
                        unit: "%"
                        word: hw.win.hasValue(hw.b.health_pct) ? "" : qsTr("not reported")
                        tone: (hw.win.hasValue(hw.b.health_pct) && hw.b.health_pct < 80) ? Theme.swaWarnMi : Theme.swaText
                        facts: (hw.win.hasValue(hw.b.full_wh) && hw.win.hasValue(hw.b.design_wh))
                               ? qsTr("holds %1 of %2 Wh").arg(Number(hw.b.full_wh).toFixed(1)).arg(Number(hw.b.design_wh).toFixed(1)) : qsTr("Capacity") + " " + qsTr("not reported")
                    }
                    // the battery itself: the line along its foot is what it still holds of what it was built for
                    HwPartDraw { kind: "battery"; usage: false; most: 130; Layout.minimumHeight: 40; frac: hw.win.hasValue(hw.b.full_wh) && hw.win.hasValue(hw.b.design_wh) ? hw.win.frac(hw.b.full_wh, hw.b.design_wh) : -1 }
                }
                HwRows {
                    Layout.preferredWidth: 1
                    most: 46
                    HwStatLine { win: hw.win; label: qsTr("Cycles"); value: hw.win.hasValue(hw.b.cycle_count) ? String(hw.b.cycle_count) : qsTr("not reported") }
                    HwStatLine { win: hw.win
                        label: qsTr("AC adapter")
                        value: hw.b.ac === true ? qsTr("connected") : (hw.b.ac === false ? qsTr("not connected") : "—")
                        tone: hw.b.ac === true ? Theme.swaOkMi : Theme.swaText
                    }
                    HwStatLine { win: hw.win; label: qsTr("Technology"); value: hw.win.n(hw.b.technology) }
                    HwStatLine { win: hw.win; label: qsTr("Cell"); value: hw.win.n(hw.b.model) }
                    HwStatLine { win: hw.win; label: qsTr("Vendor"); value: hw.win.n(hw.b.manufacturer) }
                }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 4
            kicker: qsTr("WHAT DRAWS IT")
            trailing: qsTr("last 3 min")
            pipKind: hw.win.cpu.freq || hw.cards.length ? "ice" : "off"
            bodySpacing: Theme.s3
            SmTrend {
                win: hw.kept
                Layout.fillHeight: true
                label: qsTr("Processor clock")
                value: hw.win.cpu.freq ? hw.win.mhz(hw.win.cpu.freq.avg) : (hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : "—")
                sub: hw.win.cpu.freq ? hw.win.mhz(hw.win.cpu.freq.min) + " – " + hw.win.mhz(hw.win.cpu.freq.max) : ""
                series: [{ key: "freq", color: hw.kept.cTeal, label: qsTr("Processor clock") }]
                yMax: { var most = hw.win.hasValue(hw.win.cpu.hw_max_mhz) ? Number(hw.win.cpu.hw_max_mhz) : 0; return hw.visible ? hw.kept.topOf("freq", most) : most; }
                floorMax: 1000
                fmt: function (v) { return hw.win.mhz(v); }
            }
            SmTrend {
                win: hw.kept
                visible: hw.cards.length === 0
                Layout.fillHeight: true
                label: qsTr("Load")
                value: hw.win.cpu.load ? Number(hw.win.cpu.load[0]).toFixed(2) : "—"
                sub: hw.win.cpu.load && hw.win.cpu.n ? qsTr("of %1 threads").arg(hw.win.cpu.n) : ""
                series: [{ key: "load", color: hw.kept.cTeal, label: qsTr("Load") }]
                yMax: 0
                floorMax: 1
                fmt: function (v) { return Number(v).toFixed(2); }
            }
            Repeater {
                model: hw.cards.length
                SmTrend {
                    id: ct
                    required property int index
                    readonly property var g: hw.cards[ct.index] || ({ slot: "none" })
                    win: hw.kept
                    Layout.fillHeight: true
                    label: hw.win.gpuNameAt(ct.g.slot) || qsTr("Graphics")
                    value: hw.told(ct.g.power_draw, 1, "W")
                    sub: hw.win.hasValue(ct.g.power_limit) ? qsTr("of %1 W").arg(Number(ct.g.power_limit).toFixed(0)) : ""
                    series: [{ key: "gpuw:" + ct.g.slot, color: hw.kept.cTeal, label: ct.label }]
                    yMax: { var most = hw.win.hasValue(ct.g.power_limit) ? Number(ct.g.power_limit) : 0; return hw.visible ? hw.kept.topOf("gpuw:" + ct.g.slot, most) : most; }
                    floorMax: 10
                    fmt: function (v) { return Number(v).toFixed(1) + " W"; }
                }
            }
        }
    }
}
