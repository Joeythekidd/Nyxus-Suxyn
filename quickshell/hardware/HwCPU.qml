import ".."
import "../appkit"
import "../sysmon"
import QtQuick
import QtQuick.Layouts

// ── CPU ────────────────────────────────────────────────────
// T-0246: the page opens on its one large reading and three minutes of it, as System Monitor's does; beside it the speed
// and the heat, below one cell for every thread with its own speed and its own graph, then what the processor is and what
// it understands. The graphs take the height there is, so no part of the page is bare in a tall window.
HwSheet {
    id: hw
    page: "CPU"
    readonly property var kept: hw.win.kept
    readonly property var cpu: hw.win.cpu
    readonly property var chip: hw.win.inv.cpu || null
    readonly property var die: hw.win.cpuTemp
    readonly property bool has: hw.win.hasValue(hw.cpu.pct)
    readonly property int dieStep: hw.die ? hw.win.stepOf("heat", hw.die.c) : 0
    readonly property var cores: hw.cpu.cores || []
    readonly property var span: { if (!hw.visible) return null; var r = hw.kept.histRev; return hw.kept.spanOf("cpu"); }
    readonly property real most: hw.win.hasValue(hw.cpu.hw_max_mhz) ? Number(hw.cpu.hw_max_mhz) : 0          // the fastest it is built for
    readonly property string gone: hw.win.snapLoaded ? "—" : hw.win.snapFailed ? qsTr("could not be read") : "—"
    // the fastest and the slowest thread of this answer
    readonly property var ends: {
        var lo = null, hi = null;
        for (var i = 0; i < hw.cores.length; i++) {
            var c = hw.cores[i];
            if (!hw.win.hasValue(c.mhz)) continue;
            if (!hi || c.mhz > hi.mhz) hi = c;
            if (!lo || c.mhz < lo.mhz) lo = c;
        }
        return hi ? ({ hi: hi, lo: lo }) : null;
    }
    function ghz(v) { return hw.win.hasValue(v) ? qsTr("%1 GHz").arg((Number(v) / 1000).toFixed(2)) : "—"; }
    function spec(key) { return hw.chip ? hw.win.n(hw.chip[key]) : "—"; }
    function cache(key) { return hw.chip && hw.chip.cache ? hw.win.cacheStr(hw.chip.cache[key]) : "—"; }

    HwPageHead {
        title: qsTr("CPU")
        line: hw.chip && hw.chip.model ? String(hw.chip.model)
              : hw.win.invLoaded ? qsTr("The processor gives no name.") : hw.win.invFailed ? qsTr("The processor's details could not be read.") : qsTr("Reading the processor…")
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: !!(hw.cpu.driver)
            text: hw.cpu.driver ? String(hw.cpu.driver) : ""
            on: true
        }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: !!(hw.cpu.epp)
            text: hw.cpu.epp ? (qsTr("EPP ") + String(hw.cpu.epp).replace(/_/g, " ")) : ""
            on: true
        }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: hw.win.hasBoost
            text: hw.win.boost ? qsTr("boost on") : qsTr("boost off")
            on: hw.win.boost
            accent: hw.win.boost
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        Layout.minimumHeight: 186
        spacing: Theme.s4
        HwPanel {
            id: use
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            kicker: qsTr("UTILISATION")
            trailing: qsTr("last 3 min")
            pipKind: hw.has ? "ice" : "off"          // full load alone is no fault
            SmReading {
                crown: Theme.s2
                px: Math.max(Theme.typePx(40), Math.min(Theme.typePx(84), Math.round(Math.min(use.height * 0.24, use.width * 0.13))))
                text: hw.has ? Number(hw.cpu.pct).toFixed(0) : ""
                unit: "%"
                SmStats {
                    room: "188.88"
                    SmStat { label: qsTr("Highest"); value: hw.span ? hw.span.hi.toFixed(0) + "%" : "—" }
                    SmStat { label: qsTr("Mean"); value: hw.span ? hw.span.avg.toFixed(0) + "%" : "—" }
                    SmStat { label: qsTr("Load"); value: hw.cpu.load ? Number(hw.cpu.load[0]).toFixed(2) : hw.gone; sub: hw.cpu.load && hw.cpu.n ? (hw.width < 760 ? qsTr("of %1") : qsTr("of %1 threads")).arg(hw.cpu.n) : "" }
                }
                // the figure as a bar, without saying it twice
                HwMeterRow { win: hw.win; labelW: 0; valueW: 0
                    fill: win.frac(win.cpu.pct, 100); usage: true }
            }
            SmChart {
                win: hw.kept
                emptyText: hw.win.snapFailed && !hw.win.snapLoaded ? qsTr("could not be read") : qsTr("gathering…")
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 56
                Layout.topMargin: Theme.s2
                series: [{ key: "cpu", color: hw.kept.cTeal, label: qsTr("Busy") }]
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            kicker: qsTr("SPEED AND HEAT")
            pipKind: hw.dieStep > 0 ? "magma" : hw.die || hw.cpu.freq ? "ice" : "off"
            bodySpacing: Theme.s3
            SmTrend {
                win: hw.kept
                Layout.fillHeight: true
                label: qsTr("Average clock")
                value: hw.cpu.freq ? hw.ghz(hw.cpu.freq.avg) : hw.gone
                series: [{ key: "freq", color: hw.kept.cTeal, label: qsTr("Average clock") }]
                yMax: hw.visible ? hw.kept.topOf("freq", hw.most) : hw.most
                floorMax: 1000
                fmt: function (v) { return hw.ghz(v); }
            }
            SmTrend {
                win: hw.kept
                Layout.fillHeight: true
                label: qsTr("Package")
                value: hw.die ? hw.win.tempText(hw.die.c) : (hw.win.snapLoaded ? qsTr("no die sensor") : hw.gone)
                valueColor: hw.win.toneOf("heat", hw.die ? hw.die.c : null)
                sub: hw.die ? hw.win.sensorName(hw.die.name) : ""
                series: [{ key: "die", color: hw.kept.cTeal, label: qsTr("Package") }]
                yMax: 110
                fmt: function (v) { return hw.win.tempText(v); }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        Layout.minimumHeight: 34 + coreGrid.rowsN * 42
        kicker: qsTr("PER-CORE FREQUENCY")
        trailing: hw.cpu.n ? (String(hw.cpu.n) + qsTr(" threads")) : ""
        pipKind: hw.cores.length ? "ice" : "off"
        GridLayout {
            id: coreGrid
            Layout.fillWidth: true
            Layout.fillHeight: true
            // full rows: 16 threads stand 8 + 8, not 7 + 7 + 2
            columns: {
                var n = Math.max(1, hw.cores.length), least = (n > 48 ? 8 : 9) * Theme.tMicro;
                var most = Math.max(1, Math.floor((coreGrid.width + coreGrid.columnSpacing) / (least + coreGrid.columnSpacing)));
                var rows = Math.max(n > 2 ? 2 : 1, Math.ceil(n / most)), a = Math.ceil(n / rows), b = Math.ceil(n / (rows + 1));
                return n > 2 && b * (rows + 1) - n < a * rows - n ? b : a;
            }
            readonly property int rowsN: Math.ceil(Math.max(1, hw.cores.length) / Math.max(1, coreGrid.columns))
            uniformCellWidths: true
            uniformCellHeights: true
            rowSpacing: Theme.s4
            columnSpacing: Theme.s5
            Repeater {
                model: hw.cores.length
                HwCell {
                    required property int index
                    readonly property var core: hw.cores[index] || ({})
                    win: hw.win
                    label: "c" + core.i
                    key: "core" + core.i
                    value: hw.ghz(core.mhz)
                    yMax: hw.visible ? hw.kept.topOf("core" + core.i, hw.most) : hw.most
                    floorMax: 1000
                    fmt: function (v) { return hw.ghz(v); }
                }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.preferredHeight: snugH
        Layout.minimumHeight: snugH
        kicker: qsTr("TOPOLOGY")
        trailing: hw.win.invLoaded ? "" : hw.win.invFailed ? qsTr("could not be read") : qsTr("reading…")
        pipKind: hw.win.invLoaded ? "ice" : hw.win.invFailed ? "amber" : "off"
        live: !hw.win.invLoaded && !hw.win.invFailed
        GridLayout {
            id: topo
            Layout.fillWidth: true
            columns: topo.width >= 78 * Theme.tMicro ? 8 : 4
            uniformCellWidths: true
            rowSpacing: Theme.s4
            columnSpacing: Theme.s5
            HwFace { win: hw.win; label: qsTr("Cores / threads"); value: hw.chip && hw.chip.cores ? hw.chip.cores + " / " + hw.chip.threads : "—" }
            HwFace { win: hw.win; label: qsTr("Vendor"); value: hw.spec("vendor"); sub: hw.chip && hw.chip.arch ? String(hw.chip.arch) : "" }
            HwFace { win: hw.win; label: qsTr("Family"); value: hw.spec("family"); sub: hw.chip && hw.chip.microcode ? qsTr("µcode %1").arg(hw.chip.microcode) : "" }
            HwFace { win: hw.win; label: qsTr("Virtualisation"); value: hw.spec("virt") }
            HwFace { win: hw.win; label: qsTr("L1 data"); value: hw.cache("L1d") }
            HwFace { win: hw.win; label: qsTr("L1 instr"); value: hw.cache("L1i") }
            HwFace { win: hw.win; label: qsTr("L2"); value: hw.cache("L2") }
            HwFace { win: hw.win; label: qsTr("L3"); value: hw.cache("L3") }
            HwFace { win: hw.win; label: qsTr("Governor"); value: hw.cpu.governor ? String(hw.cpu.governor) : "—" }
            HwFace { win: hw.win; label: qsTr("Base clock"); value: hw.cpu.base_mhz ? hw.win.mhz(hw.cpu.base_mhz) : qsTr("not exposed") }
            HwFace { win: hw.win; label: qsTr("Max clock"); value: hw.win.mhz(hw.cpu.hw_max_mhz); sub: hw.win.hasValue(hw.cpu.hw_min_mhz) ? qsTr("lowest %1").arg(hw.win.mhz(hw.cpu.hw_min_mhz)) : "" }
            HwFace { win: hw.win; label: qsTr("Fastest now"); value: hw.ends ? hw.ghz(hw.ends.hi.mhz) : "—"; sub: hw.ends ? "c" + hw.ends.hi.i : "" }
            HwFace { win: hw.win; label: qsTr("Slowest now"); value: hw.ends ? hw.ghz(hw.ends.lo.mhz) : "—"; sub: hw.ends ? "c" + hw.ends.lo.i : "" }
            HwFace { win: hw.win; label: qsTr("Load 5 · 15 min"); value: hw.cpu.load && hw.cpu.load.length >= 3 ? Number(hw.cpu.load[1]).toFixed(2) + " · " + Number(hw.cpu.load[2]).toFixed(2) : "—" }
            HwFace { win: hw.win; label: qsTr("Sockets"); value: hw.spec("sockets") }
            HwFace { win: hw.win; label: qsTr("Up for"); value: hw.win.uptime && hw.win.uptime.text ? String(hw.win.uptime.text) : "—" }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.preferredHeight: snugH
        Layout.minimumHeight: snugH
        kicker: qsTr("INSTRUCTION SETS")
        trailing: hw.chip && hw.chip.features ? qsTr("%1 of %2").arg(hw.chip.features.filter(function (f) { return f.on; }).length).arg(hw.chip.features.length) : ""
        pipKind: hw.win.invLoaded ? "ice" : hw.win.invFailed ? "amber" : "off"
        live: !hw.win.invLoaded && !hw.win.invFailed
        // the marks fill their line from edge to edge
        GridLayout {
            id: sets
            Layout.fillWidth: true
            readonly property int n: hw.chip && hw.chip.features ? hw.chip.features.length : 0
            columns: Math.max(1, sets.n * 74 <= sets.width ? sets.n : Math.ceil(sets.n / Math.ceil(sets.n * 74 / Math.max(74, sets.width))))
            uniformCellWidths: true
            rowSpacing: Theme.s2
            columnSpacing: Theme.s2
            Repeater {
                model: sets.n ? hw.chip.features : []
                HwChipTag {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.label
                    on: modelData.on
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: sets.n === 0
            text: hw.win.invLoaded ? qsTr("The processor names no instruction sets.") : hw.win.invFailed ? qsTr("The processor's details could not be read.") : qsTr("Reading the processor…")
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
    }
}
