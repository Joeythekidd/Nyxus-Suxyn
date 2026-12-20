import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ OVERVIEW ════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Overview"
    spacing: Theme.s4
    SmPageHead { win: smRoot.win;
        title: qsTr("Overview")
        sub: win.everLoaded ? qsTr("%1 · load %2").arg(win.cpuInfo.model || win.host).arg(win.load.length ? Number(win.load[0]).toFixed(2) : "—") : qsTr("waiting for the first sample")
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        SmTile { win: smRoot.win;
            kicker: qsTr("CPU")
            value: win.hasNum(win.cpuPct) ? win.cpuPct.toFixed(0) : "—"
            unit: "%"
            sub: win.hasNum(win.avgFreq) ? qsTr("%1 GHz · %2 threads").arg((win.avgFreq / 1000).toFixed(2)).arg(win.ncpu) : qsTr("%1 threads").arg(win.ncpu)
            tid: "CPU"
            level: win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert ? 2 : 0
            series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") }]
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("MEMORY")
            value: win.hasNum(win.memPct) ? win.memPct.toFixed(0) : "—"
            unit: "%"
            sub: win.mem.available ? (win.gib(win.mem.usedKb) + " / " + win.gib(win.mem.totalKb) + " GiB") : "—"
            tid: "Memory"
            level: win.hasNum(win.memPct) && win.memPct >= win.memAlert ? 1 : 0
            series: [{ key: "mem", color: win.cPlum, label: qsTr("Memory") }]
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("DISK")
            value: win.hasNum(win.diskBusy) ? win.diskBusy.toFixed(0) : "—"
            unit: qsTr("% busy")
            sub: qsTr("R %1 · W %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))
            tid: "Storage"
            series: [{ key: "dr", color: win.cTeal, label: qsTr("Read") }, { key: "dw", color: win.cPlum, label: qsTr("Write") }]
            yMax: 0; floorMax: 1048576
            fmt: function (v) { return win.rateStr(v, false); }
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("NETWORK")
            value: win.netStr(win.netRx)
            sub: qsTr("down · up %1").arg(win.netStr(win.netTx))
            tid: "Network"
            series: [{ key: "rx", color: win.cTeal, label: qsTr("Down") }, { key: "tx", color: win.cPlum, label: qsTr("Up") }]
            yMax: 0; floorMax: 131072
            fmt: function (v) { return win.netStr(v); }
            emptyText: win.net.ratesReason ? qsTr("no network counters") : qsTr("gathering…")
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("GPU")
            value: win.hasNum(win.gpuUtil) ? win.gpuUtil.toFixed(0) : "—"
            unit: "%"
            sub: win.gpus.length ? win.gpus.map(function (g) { return (g.vendor === "nvidia" ? "NVIDIA" : g.vendor === "intel" ? "Intel" : "AMD") + (g.asleep ? qsTr(" asleep") : " " + win.pctInt(g.utilPct)); }).join(" · ") : qsTr("no GPU counter")
            tid: "GPU"
            series: win.gpus.map(function (g, i) { return { key: "gu:" + win.gid(g), color: i === 0 ? win.cLav : win.cTeal, label: g.vendor }; })
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("THERMAL")
            value: win.hasNum(win.cpuTempC) ? win.cpuTempC.toFixed(0) : "—"
            unit: "°C"
            sub: win.fanList.length ? qsTr("fans %1 rpm").arg(win.fanList.filter(function (f) { return f.rpm > 0; }).map(function (f) { return f.rpm; }).join(" · ") || "0") : (win.hottest ? win.hottest.name : "—")
            tid: "Thermal"
            level: win.hasNum(win.cpuTempC) && win.cpuTempC >= win.tempAlert ? 2 : (win.hasNum(win.cpuTempC) && win.cpuTempC >= 75 ? 1 : 0)
            series: [{ key: "cpuT", color: win.cWarmGlow, label: qsTr("CPU") }]
            fmt: function (v) { return Math.round(v) + " °C"; }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("ACTIVITY")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("CPU"); value: win.pctInt(win.cpuPct); swatch: win.cTeal },
                SmLegend { win: smRoot.win; label: qsTr("Memory"); value: win.pctInt(win.memPct); swatch: win.cPlum },
                SmLegend { win: smRoot.win; label: qsTr("GPU"); value: win.pctInt(win.gpuUtil); swatch: win.cLav }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") },
                         { key: "mem", color: win.cPlum, label: qsTr("Memory"), fill: false },
                         { key: "gpu", color: win.cLav, label: qsTr("GPU"), fill: false }]
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 2
            title: qsTr("THROUGHPUT")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Net"); value: win.netStr((win.netRx || 0) + (win.netTx || 0)); swatch: win.cTeal },
                SmLegend { win: smRoot.win; label: qsTr("Disk"); value: win.rateStr((win.diskR || 0) + (win.diskW || 0), false); swatch: win.cAltGlow }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "rx", color: win.cTeal, label: qsTr("Down") }, { key: "tx", color: win.cIce, label: qsTr("Up"), fill: false },
                         { key: "dr", color: win.cAltGlow, label: qsTr("Disk read"), fill: false }, { key: "dw", color: win.cAlt, label: qsTr("Disk write"), fill: false }]
                yMax: 0; floorMax: 131072
                fmt: function (v) { return win.rateStr(v, false); }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 4
            id: tcPanel
            title: qsTr("TOP CONSUMERS")
            trailing: [
                AppSeg {
                    small: true
                    options: [{ value: 0, label: qsTr("CPU") }, { value: 1, label: qsTr("Memory") }, { value: 2, label: qsTr("Disk") }, { value: 3, label: qsTr("GPU") }]
                    value: win.topKind
                    onSelected: function (v) { win.topKind = v; }
                }
            ]
            Repeater {
                model: win.topRows.slice(0, Math.max(1, Math.floor((tcPanel.height - 2 * Theme.s5 - 34) / 26)))
                Item {
                    id: tr
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: 24
                    // monitor-topbars-1213: the processor bar now agrees with the number beside it. The figure is a share of
                    // ONE core ("42.5%"), but the bar was drawn as a share of every core (42.5 / 20 = a 2 px tick), so on a
                    // many-core machine the bars were always empty. Full bar = one whole core, or the busiest row when a
                    // process uses more than one.
                    readonly property real cpuTop: Math.max(100, win.topRows.length > 0 ? Number(win.topRows[0].cpu) || 0 : 0)
                    readonly property real metric: win.topKind === 0 ? (Number(tr.modelData.cpu) || 0) / tr.cpuTop * 100
                                                  : win.topKind === 1 ? (Number(tr.modelData.rssKb) || 0) / Math.max(1, Number(win.mem.totalKb) || 1) * 100
                                                  : win.topKind === 3 ? Number(tr.modelData.gpu) || 0 : 0
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: trHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6; anchors.rightMargin: 6
                        spacing: Theme.s3
                        SmCellText { Layout.preferredWidth: 16; text: String(tr.index + 1); dim: true; mono: true }
                        SmCellText { Layout.fillWidth: true; text: String(tr.modelData.name || "?") }
                        // black look: the kit's reading bar (a track that can be seen, white light building along it)
                        MbBar {
                            visible: Theme.mxBleed && win.topKind !== 2
                            Layout.preferredWidth: 90; Layout.preferredHeight: 4
                            value: Math.min(1, tr.metric / 100)
                        }
                        Rectangle {
                            visible: !Theme.mxBleed && win.topKind !== 2
                            Layout.preferredWidth: 90; Layout.preferredHeight: 4; radius: 2
                            // polish-1207 P3: the one track token, so the consumer bars read like every other
                            // groove in the system instead of a flat line of their own
                            color: Theme.swaMatteTrackOff
                            Rectangle { width: parent.width * Math.min(1, tr.metric / 100); height: parent.height; radius: 2; color: win.topKind === 1 ? win.cPlum : win.topKind === 3 ? win.cLav : win.cTeal }
                        }
                        SmCellText {
                            Layout.preferredWidth: 92
                            alignRight: true; mono: true
                            text: win.topKind === 0 ? (Number(tr.modelData.cpu) || 0).toFixed(1) + "%"
                                  : win.topKind === 1 ? win.sizeKb(tr.modelData.rssKb)
                                  : win.topKind === 2 ? (win.hasNum(tr.modelData.rBps) ? win.rateStr((tr.modelData.rBps || 0) + (tr.modelData.wBps || 0), false) : "—")
                                  : (Number(tr.modelData.gpu) || 0).toFixed(1) + "%"
                        }
                    }
                    HoverHandler { id: trHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.showProcess(tr.modelData.pid) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openProcMenu(tr.modelData.pid) }
                }
            }
            Text {
                visible: win.topRows.length === 0
                text: win.topKind === 3 ? qsTr("Nothing is using a GPU you can measure right now.") : qsTr("gathering…")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Item { Layout.fillHeight: true }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("ALERTS")
            note: win.alerts.length ? qsTr("%1 active").arg(win.alerts.length) : qsTr("all clear")
            noteColor: win.anyHot ? win.cHot : win.alerts.length ? win.cWarmGlow : win.cOk
            trailing: [ SmBtn { mark: qsTr("Rules"); icon: "gear"; onTapped: win.refAlertSheet.shown = true } ]
            Text {
                visible: win.alertLog.length === 0
                Layout.fillWidth: true
                text: qsTr("No alerts this session. System Monitor watches CPU above %1%, memory above %2%, disks above %3% full, temperatures above %4 °C and a low battery, each held for %5 s.")
                      .arg(win.cpuAlert).arg(win.memAlert).arg(win.diskAlert).arg(win.tempAlert).arg(win.alertHold)
                wrapMode: Text.WordWrap
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Item { visible: win.alertLog.length === 0; Layout.fillHeight: true }
            ListView {
                visible: win.alertLog.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                model: win.alertLog
                delegate: Item {
                    id: al
                    required property var modelData
                    width: ListView.view.width
                    height: 22
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: alHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 4
                        spacing: Theme.s3
                        StatusPip { mx: Theme.mx; color: Theme.swaPipInk(kind); kind: al.modelData.sev === "hot" ? "magma" : al.modelData.sev === "ok" ? "ice" : "amber" }
                        SmCellText { Layout.preferredWidth: 54; text: win.clockText(al.modelData.t); dim: true; mono: true }
                        SmCellText { Layout.fillWidth: true; text: al.modelData.label; color: al.modelData.kind === "clear" ? FaceKit.instMuted : Theme.swaText }
                    }
                    HoverHandler { id: alHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.tab = al.modelData.tab }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("SYSTEM")
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: sysInfoCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: sysInfoCol
                    width: parent.width
                    spacing: Theme.s3
                    SmInfoLine { label: qsTr("Up for"); value: win.durText(win.uptimeSecs) }
                    SmInfoLine { label: qsTr("Load 1·5·15"); value: win.load.length >= 3 ? win.load.map(function (x) { return Number(x).toFixed(2); }).join(" · ") : "—" }
                    SmInfoLine { label: qsTr("Processes"); value: win.nproc !== null ? String(win.nproc) : "—"; sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : "" }
                    SmInfoLine {
                        label: qsTr("Battery")
                        value: win.bat ? (win.pctInt(win.bat.pct) + " · " + win.bat.status) : (Sys.hasBattery ? Sys.batteryPercent + "%" : qsTr("none"))
                        sub: win.hasNum(win.batWatts) ? win.batWatts.toFixed(1) + " W" : ""
                    }
                    SmInfoLine { label: qsTr("Power"); value: (win.power.onAc === true ? qsTr("on AC") : win.power.onAc === false ? qsTr("on battery") : "—") + (win.power.profile ? " · " + win.power.profile : ""); sub: win.hasNum(win.power.pl1W) ? qsTr("cap %1 W").arg(win.power.pl1W) : "" }
                    SmInfoLine { label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? (win.sizeKb(win.mem.swapUsedKb) + " / " + win.sizeKb(win.mem.swapTotalKb)) : qsTr("none") }
                    SmInfoLine { label: qsTr("Kernel"); value: win.kernel }
                }
            }
        }
    }
}
