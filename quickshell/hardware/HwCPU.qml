import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── CPU ────────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "CPU"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            text: qsTr("CPU")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: !!(win.cpu.driver)
            text: win.cpu.driver ? String(win.cpu.driver) : ""
            on: true
        }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: !!(win.cpu.epp)
            text: win.cpu.epp ? (qsTr("EPP ") + win.cpu.epp) : ""
            on: true
        }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: win.hasBoost
            text: win.boost ? qsTr("boost on") : qsTr("boost off")
            on: win.boost
            accent: win.boost
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: win.gridColumns(4, 220, width)
        rowSpacing: Theme.s4
        columnSpacing: Theme.s4
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("UTILISATION")
            value: win.cpu.pct !== undefined && win.cpu.pct !== null ? Number(win.cpu.pct).toFixed(0) : "—"
            unit: win.cpu.pct !== undefined && win.cpu.pct !== null ? "%" : ""
            telemetry: win.cpu.load ? qsTr("load %1").arg(Number(win.cpu.load[0]).toFixed(2)) : ""
            pipKind: Number(win.cpu.pct) >= 85 ? "magma" : "ice"
            fill: win.frac(win.cpu.pct, 100)
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("AVG CLOCK")
            value: win.cpu.freq ? (Number(win.cpu.freq.avg) / 1000).toFixed(2) : "—"
            unit: win.cpu.freq ? "GHz" : ""
            telemetry: win.cpu.freq ? qsTr("%1–%2").arg(win.mhz(win.cpu.freq.min)).arg(win.mhz(win.cpu.freq.max)) : ""
            pipKind: "ice"
            fill: win.cpu.freq ? win.frac(win.cpu.freq.avg, win.cpu.hw_max_mhz) : -1
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("GOVERNOR")
            value: win.cpu.governor ? String(win.cpu.governor) : "—"
            telemetry: win.cpu.hw_max_mhz ? qsTr("ceiling %1").arg(win.mhz(win.cpu.hw_max_mhz)) : ""
            pipKind: "ice"
            fill: -1
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("PACKAGE")
            value: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? String(win.toDisplay(win.findTemp(["k10temp", "tctl", "tdie", "package"]).c)) : "—"
            unit: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? win.degSuffix() : ""
            telemetry: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? String(win.findTemp(["k10temp", "tctl", "tdie", "package"]).name) : qsTr("no die sensor")
            pipKind: {
                var t = win.findTemp(["k10temp", "tctl", "tdie", "package"]);
                return (t && t.c >= win.warnTemp) ? "magma" : (t ? "ice" : "off");
            }
            fill: {
                var t = win.findTemp(["k10temp", "tctl", "tdie", "package"]);
                return t ? win.tempFill(t.c) : -1;
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            kicker: qsTr("PER-CORE FREQUENCY")
            trailing: win.cpu.n ? (String(win.cpu.n) + qsTr(" threads")) : ""
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: coreGrid.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                GridLayout {
                    id: coreGrid
                    width: parent.width
                    columns: win.gridColumns(2, 190, width)
                    rowSpacing: Theme.s2
                    columnSpacing: Theme.s5
                    Repeater {
                        model: win.cpu.cores || []
                        HwMeterRow { win: hw.win;
                            required property var modelData
                            labelW: 40
                            valueW: 74
                            label: "c" + modelData.i
                            value: win.mhz(modelData.mhz)
                            fill: win.frac(modelData.mhz, win.cpu.hw_max_mhz || 1)
                        }
                    }
                }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            kicker: qsTr("TOPOLOGY")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: topoCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: topoCol
                    width: parent.width
                    spacing: Theme.s2
                    HwStatLine { win: hw.win; label: qsTr("Model"); value: (win.inv.cpu && win.inv.cpu.model) ? win.inv.cpu.model : "—"; strong: true }
                    HwStatLine { win: hw.win; label: qsTr("Vendor"); value: (win.inv.cpu) ? win.n(win.inv.cpu.vendor) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Family"); value: (win.inv.cpu) ? win.n(win.inv.cpu.family) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Microcode"); value: (win.inv.cpu) ? win.n(win.inv.cpu.microcode) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Sockets"); value: (win.inv.cpu) ? win.n(win.inv.cpu.sockets) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Cores / threads"); value: (win.inv.cpu && win.inv.cpu.cores) ? (win.inv.cpu.cores + " / " + win.inv.cpu.threads) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Virtualisation"); value: (win.inv.cpu) ? win.n(win.inv.cpu.virt) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("L1 data"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L1d) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("L1 instr"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L1i) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("L2"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L2) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("L3"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L3) : "—" }
                    HwStatLine { win: hw.win; label: qsTr("Base clock"); value: win.cpu.base_mhz ? win.mhz(win.cpu.base_mhz) : qsTr("not exposed") }
                    HwStatLine { win: hw.win; label: qsTr("Max clock"); value: win.mhz(win.cpu.hw_max_mhz) }
                }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 1
        kicker: qsTr("INSTRUCTION SETS")
        pipKind: win.invLoaded ? "ice" : "off"
        live: !win.invLoaded
        Flow {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s2
            Repeater {
                model: (win.inv.cpu && win.inv.cpu.features) ? win.inv.cpu.features : []
                HwChipTag {
                    required property var modelData
                    text: modelData.label
                    on: modelData.on
                }
            }
        }
    }
}
