import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ MEMORY ══════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Memory"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Memory")
        sub: win.mem.available ? qsTr("%1 of %2 in use · %3 available").arg(win.sizeKb(win.mem.usedKb)).arg(win.sizeKb(win.mem.totalKb)).arg(win.sizeKb(win.mem.availKb)) : "—"
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: qsTr("USAGE")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Memory"); value: win.pct1(win.memPct); swatch: win.cPlum },
                SmLegend { win: smRoot.win; label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? win.pct1(win.swapPct) : qsTr("none"); swatch: win.cWarmGlow }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "mem", color: win.cPlum, label: qsTr("Memory") }, { key: "swap", color: win.cWarmGlow, label: qsTr("Swap"), fill: false }]
            }
            SmStackBar { parts: win.memParts }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s5
                Repeater {
                    model: win.memParts
                    SmLegend { win: smRoot.win; required property var modelData; label: modelData.key; value: win.sizeKb(modelData.kb); swatch: modelData.color }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("TOP MEMORY USERS")
            Repeater {
                model: { var _r = win.histRev; return win.topBy(1, 9); }
                Item {
                    id: mu
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 22
                    SmRowBg { win: smRoot.win; anchors.fill: parent; lit: muHov.hovered }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
                        SmCellText { Layout.fillWidth: true; text: mu.modelData.name }
                        SmCellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(mu.modelData.rssKb) }
                    }
                    HoverHandler { id: muHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.showProcess(mu.modelData.pid) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openProcMenu(mu.modelData.pid) }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        title: qsTr("BREAKDOWN")
        note: qsTr("from /proc/meminfo")
        GridLayout {
            Layout.fillWidth: true
            columns: 6
            rowSpacing: Theme.s4
            columnSpacing: Theme.s4
            SmStatCell { label: qsTr("In use"); value: win.sizeKb(win.mem.usedKb); valueColor: win.cPlum }
            SmStatCell { label: qsTr("Available"); value: win.sizeKb(win.mem.availKb); valueColor: win.cTeal }
            SmStatCell { label: qsTr("Cached"); value: win.sizeKb(win.mem.cachedKb); sub: qsTr("reclaimable") }
            SmStatCell { label: qsTr("Buffers"); value: win.sizeKb(win.mem.buffersKb) }
            SmStatCell { label: qsTr("Free"); value: win.sizeKb(win.mem.freeKb) }
            SmStatCell { label: qsTr("Shared"); value: win.sizeKb(win.mem.shmemKb) }
            SmStatCell { label: qsTr("Committed"); value: win.sizeKb(win.mem.committedKb); sub: win.hasNum(win.mem.commitLimitKb) ? qsTr("of %1 limit").arg(win.sizeKb(win.mem.commitLimitKb)) : "" }
            SmStatCell { label: qsTr("Active / inactive"); value: win.sizeKb(win.mem.activeKb); sub: win.sizeKb(win.mem.inactiveKb) + qsTr(" inactive") }
            SmStatCell { label: qsTr("Kernel slab"); value: win.sizeKb(win.mem.slabKb); sub: win.hasNum(win.mem.sunreclaimKb) ? qsTr("%1 pinned").arg(win.sizeKb(win.mem.sunreclaimKb)) : "" }
            SmStatCell { label: qsTr("Page tables"); value: win.sizeKb(win.mem.pageTablesKb); sub: win.hasNum(win.mem.kernelStackKb) ? qsTr("stacks %1").arg(win.sizeKb(win.mem.kernelStackKb)) : "" }
            SmStatCell { label: qsTr("Dirty / writeback"); value: win.sizeKb(win.mem.dirtyKb); sub: win.sizeKb(win.mem.writebackKb) }
            SmStatCell { label: qsTr("Mapped files"); value: win.sizeKb(win.mem.mappedKb) }
            SmStatCell { label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? win.sizeKb(win.mem.swapUsedKb) : qsTr("none"); sub: win.mem.swapTotalKb > 0 ? qsTr("of %1").arg(win.sizeKb(win.mem.swapTotalKb)) : "" ; valueColor: win.cWarmGlow }
            SmStatCell { label: qsTr("Swap cached"); value: win.sizeKb(win.mem.swapCachedKb) }
            SmStatCell { label: qsTr("zram"); value: win.zram.present ? win.sizeKb(win.zram.usedKb) : qsTr("none"); sub: win.zram.present ? qsTr("%1 · %2× ratio").arg(win.zram.algo).arg(win.zram.ratio) : "" }
            SmStatCell { label: qsTr("Huge pages"); value: win.hasNum(win.mem.hugeTotal) && win.mem.hugeTotal > 0 ? qsTr("%1 of %2 free").arg(win.mem.hugeFree).arg(win.mem.hugeTotal) : qsTr("none") }
            SmStatCell { label: qsTr("Memory stalls"); value: win.memPsi ? win.pct1(win.memPsi.some10) : "—"; sub: qsTr("PSI, 10 s") }
            SmStatCell { label: qsTr("Anonymous"); value: win.sizeKb(win.mem.anonKb); sub: qsTr("program data") }
        }
        Item { Layout.fillHeight: true }
    }
}
