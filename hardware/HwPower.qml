import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── POWER ─────────────────────────────────────────────────
Flickable {
    id: pwrFlick
    required property var win
    property alias eppChoice: eppChoice
    property alias govChoice: govChoice
    property alias platChoice: platChoice
    anchors.fill: parent
    visible: win.view === "Power"
    clip: true
    contentWidth: width
    contentHeight: pwrCol.height
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height + 1
ColumnLayout {
    id: pwrCol
    width: pwrFlick.width
    height: Math.max(pwrFlick.height, implicitHeight)
    spacing: Theme.s4
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        text: qsTr("Power")
        color: Theme.text
        font.family: Theme.fUiTitle
        font.pixelSize: Theme.tDisplay
        font.weight: Font.DemiBold
        elide: Text.ElideRight
        clip: true
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Power mode")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        SetChoice {
            visible: win.hasPower
            value: win.power.active || ""
            options: {
                var out = [];
                var modes = win.power.modes || [];
                for (var i = 0; i < modes.length; i++)
                    out.push({ value: modes[i], label: win.powerLabel(modes[i]) });
                return out;
            }
            onChosen: function (v) { win.setPower(v); }
        }
        Text {
            renderType: Theme.textCrisp
            visible: !win.hasPower
            text: qsTr("No power-profiles-daemon on this machine.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        Text {
            renderType: Theme.textCrisp
            visible: win.hasPower
            text: qsTr("via %1").arg(win.power.via || "")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            elide: Text.ElideRight
            clip: true
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        visible: HardwareCaps.canSetProfile && !win.hasPower
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Firmware profile")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        LiveMark {
            actual: !!(HardwareCaps.platformProfile && HardwareCaps.platformProfile.value === win.wantPlat)
            want: true
            armed: win.refPlatMark.armed
            failed: win.refPlatMark.failed
        }
        SetChoice {
            id: platChoice
            value: HardwareCaps.platformProfile ? HardwareCaps.platformProfile.value : ""
            options: {
                var out = [];
                var ch = HardwareCaps.platformProfile ? (HardwareCaps.platformProfile.choices || []) : [];
                for (var i = 0; i < ch.length; i++)
                    out.push({ value: ch[i], label: win.powerLabel(ch[i]) });
                return out;
            }
            onChosen: function (v) { win.setPlat(v); }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        Text {
            renderType: Theme.textCrisp
            text: qsTr("CPU governor")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        LiveMark {
            actual: !!(HardwareCaps.governor && HardwareCaps.governor.value === win.wantGov)
            want: true
            armed: win.refGovMark.armed
            failed: win.refGovMark.failed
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
            onChosen: function (v) { win.setGov(v); }
        }
        Text {
            renderType: Theme.textCrisp
            visible: !HardwareCaps.canSetGovernor
            text: HardwareCaps.hasGovernor
                  ? qsTr("Governor is exposed but nothing may write it.")
                  : qsTr("This machine has no cpufreq governor.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        visible: HardwareCaps.hasEpp
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Energy preference")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        LiveMark {
            actual: !!(HardwareCaps.epp && HardwareCaps.epp.value === win.wantEpp)
            want: true
            armed: win.refEppMark.armed
            failed: win.refEppMark.failed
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
            onChosen: function (v) { win.setEpp(v); }
        }
        Item { Layout.fillWidth: true }
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s5
        Text {
            renderType: Theme.textCrisp
            text: qsTr("CPU Boost")
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        LiveMark {
            actual: win.boost === true
            want: win.wantBoost
            armed: win.refBoostMark.armed
            failed: win.refBoostMark.failed
        }
        SetSwitch {
            checked: win.boost === true
            enabled: win.hasBoost
            pending: win.refBoostMark.pending
            failed: win.refBoostMark.failed
            onToggled: function (v) { win.setBoost(v); }
        }
        Text {
            renderType: Theme.textCrisp
            visible: !win.hasBoost
            text: qsTr("No cpufreq/boost and no intel_pstate/no_turbo on this kernel.")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: win.gridColumns(3, 220, width)
        rowSpacing: Theme.s4
        columnSpacing: Theme.s4
        AppCard {
            kicker: qsTr("GOVERNOR")
            value: (HardwareCaps.governor && HardwareCaps.governor.value)
                   ? String(HardwareCaps.governor.value) : (win.cpu.governor || "—")
            telemetry: win.cpu.driver || ""
            pipKind: "ice"
        }
        AppCard {
            kicker: qsTr("BOOST")
            value: win.hasBoost ? (win.boost ? qsTr("ON") : qsTr("OFF")) : "—"
            telemetry: qsTr("turbo")
            pipKind: win.boost ? "ice" : "off"
        }
        AppCard {
            kicker: qsTr("UPTIME")
            value: (win.uptime && win.uptime.text) ? String(win.uptime.text) : "—"
            pipKind: "off"
        }
        AppCard {
            kicker: qsTr("PER-CORE FREQ")
            value: win.cpu.freq ? String(win.cpu.freq.avg) : "—"
            unit: win.cpu.freq ? qsTr("MHz") : ""
            telemetry: win.cpu.freq ? (Math.round(win.cpu.freq.min) + "–" + Math.round(win.cpu.freq.max)) : ""
            pipKind: "ice"
            fill: win.cpu.freq && win.cpu.freq.max ? Math.max(0, Math.min(1, Number(win.cpu.freq.avg) / Number(win.cpu.freq.max))) : -1
        }
        AppCard {
            kicker: qsTr("BATTERY")
            value: win.batt.present && win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—"
            unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
            telemetry: win.batt.present ? win.n(win.batt.status) : qsTr("desktop — no battery")
            pipKind: (win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= BatteryWatch.lowPercent) ? "magma" : (win.batt.present ? "ice" : "off")
            fill: win.batt.present ? win.frac(win.batt.pct, 100) : -1
        }
        AppCard {
            kicker: win.profile.length ? qsTr("POWER PROFILE") : qsTr("NYXUS PROFILE")
            value: win.profile.length ? win.powerLabel(win.profile)
                   : (win.profInUse >= 0 ? String(win.profiles[win.profInUse].name) : qsTr("Custom"))
            telemetry: win.profile.length ? qsTr("daemon") : qsTr("Nyxus")
            pipKind: "ice"
            onActivated: { win.query = ""; win.tab = "Profiles"; }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 2
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            visible: !!win.batt.present
            kicker: qsTr("BATTERY HEALTH")
            trailing: win.batt.name ? String(win.batt.name) : ""
            HwMeterRow { win: pwrFlick.win;
                labelW: 64
                valueW: 96
                label: qsTr("Capacity")
                value: (win.hasValue(win.batt.full_wh) && win.hasValue(win.batt.design_wh))
                       ? (Number(win.batt.full_wh).toFixed(1) + " / " + Number(win.batt.design_wh).toFixed(1) + " Wh")
                       : qsTr("not reported")
                fill: win.frac(win.batt.full_wh, win.batt.design_wh)
            }
            HwStatLine { win: pwrFlick.win;
                label: qsTr("Health")
                value: win.hasValue(win.batt.health_pct) ? (win.batt.health_pct + "%") : qsTr("not reported")
                tone: (win.hasValue(win.batt.health_pct) && win.batt.health_pct < 80) ? Theme.warn : Theme.text
            }
            HwStatLine { win: pwrFlick.win; label: qsTr("Cycles"); value: (win.batt.cycle_count !== null && win.batt.cycle_count !== undefined) ? String(win.batt.cycle_count) : qsTr("not reported") }
            HwStatLine { win: pwrFlick.win; label: qsTr("Charge now"); value: win.hasValue(win.batt.now_wh) ? (Number(win.batt.now_wh).toFixed(1) + " Wh") : qsTr("not reported") }
            HwStatLine { win: pwrFlick.win; label: qsTr("Technology"); value: win.n(win.batt.technology) }
            HwStatLine { win: pwrFlick.win; label: qsTr("Cell"); value: win.n(win.batt.model) }
            Item { Layout.fillHeight: true }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            visible: !!win.batt.present
            kicker: qsTr("POWER FLOW")
            pipKind: win.batt.ac ? "ice" : "magma"
            HwStatLine { win: pwrFlick.win;
                label: qsTr("Status")
                value: win.batt.status ? String(win.batt.status) : "—"
                strong: true
            }
            HwStatLine { win: pwrFlick.win;
                label: qsTr("AC adapter")
                value: win.batt.ac === true ? qsTr("connected") : (win.batt.ac === false ? qsTr("on battery") : "—")
                tone: win.batt.ac === true ? Theme.ok : Theme.text
            }
            HwStatLine { win: pwrFlick.win;
                label: qsTr("Draw")
                value: (win.batt.power_w !== null && win.batt.power_w !== undefined) ? (Number(win.batt.power_w).toFixed(2) + " W") : qsTr("not reported")
            }
            HwStatLine { win: pwrFlick.win;
                label: qsTr("Voltage")
                value: win.hasValue(win.batt.voltage_v) ? (Number(win.batt.voltage_v).toFixed(2) + " V") : qsTr("not reported")
            }
            HwStatLine { win: pwrFlick.win;
                label: (win.batt.time_kind === "full") ? qsTr("To full") : qsTr("Remaining")
                value: win.hasValue(win.batt.time_min) ? (Math.floor(win.batt.time_min / 60) + "h " + (win.batt.time_min % 60) + "m") : qsTr("steady / not discharging")
            }
            HwStatLine { win: pwrFlick.win; label: qsTr("Vendor"); value: win.n(win.batt.manufacturer) }
            Item { Layout.fillHeight: true }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            visible: !win.batt.present
            kicker: qsTr("BATTERY")
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: qsTr("No battery is present — this machine runs on AC only. Governor, boost and the power profile above are the levers that matter here.")
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
            }
            Item { Layout.fillHeight: true }
        }
    }
}

}
