pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ═══ MEMORY ══════════════════════════════════════════════
// T-0218: the page opens on how full the memory is, as one large reading, with what is left, what can be given back and
// the swap beside it; the range on show under it, and what holds it. Beside it who holds it, each program with its
// share, as many as the card has room for; and the whole breakdown below, in small print.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property bool has: smRoot.win.hasNum(smRoot.win.memPct)
    readonly property int grave: smRoot.win.gravity("mem", smRoot.win.memPct)
    readonly property bool swapOn: Number(smRoot.win.mem.swapTotalKb) > 0
    // who holds it: read once for each of the window's samples, and only while the page is seen
    readonly property var holders: { if (!smRoot.visible) return []; var _r = smRoot.win.histRev; return smRoot.win.topBy(1, 16); }
    readonly property real holderTop: smRoot.holders.length ? Math.max(1, Number(smRoot.holders[0].rssKb) || 1) : 1
    anchors.fill: parent
    visible: win.tab === "Memory"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Memory")
        sub: smRoot.win.mem.available ? qsTr("%1 of %2 in use · %3 available").arg(smRoot.win.sizeKb(smRoot.win.mem.usedKb)).arg(smRoot.win.sizeKb(smRoot.win.mem.totalKb)).arg(smRoot.win.sizeKb(smRoot.win.mem.availKb)) : "—"
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s3
        SmPanel {
            id: use
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: qsTr("USAGE")
            level: smRoot.grave
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Memory"); value: smRoot.win.pct1(smRoot.win.memPct); swatch: smRoot.win.cPlum; line: 0; brief: use.brief },
                SmLegend { win: smRoot.win; label: qsTr("Swap"); value: smRoot.swapOn ? smRoot.win.pct1(smRoot.win.swapPct) : qsTr("none"); swatch: smRoot.win.cAltGlow; line: 1; brief: use.brief }
            ]
            SmReading {
                px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(92), Math.round(Math.min(use.height * 0.22, use.width * 0.15))))
                text: smRoot.has ? smRoot.win.memPct.toFixed(0) : ""
                unit: "%"
                tone: smRoot.win.graveInk[smRoot.grave]
                facts: smRoot.visible ? smRoot.win.spanText("mem", "%", "") : ""
                SmStats {
                    room: "88.8 GiB"
                    SmStat { label: qsTr("Available"); value: smRoot.win.sizeKb(smRoot.win.mem.availKb); sub: smRoot.win.hasNum(smRoot.win.mem.totalKb) ? qsTr("of %1").arg(smRoot.win.sizeKb(smRoot.win.mem.totalKb)) : "" }
                    SmStat { label: qsTr("Cached"); value: smRoot.win.sizeKb(smRoot.win.mem.cachedKb); sub: qsTr("reclaimable") }
                    SmStat { label: qsTr("Swap"); value: smRoot.swapOn ? smRoot.win.sizeKb(smRoot.win.mem.swapUsedKb) : qsTr("none"); sub: smRoot.swapOn ? qsTr("of %1").arg(smRoot.win.sizeKb(smRoot.win.mem.swapTotalKb)) : "" }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "mem", color: smRoot.win.cPlum, label: qsTr("Memory") }, { key: "swap", color: smRoot.win.cAltGlow, label: qsTr("Swap"), fill: false }]
            }
            SmStackBar { parts: smRoot.win.memParts }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s5
                Repeater {
                    model: smRoot.win.memParts
                    SmLegend { win: smRoot.win; required property var modelData; label: modelData.key; value: smRoot.win.sizeKb(modelData.kb); swatch: modelData.color }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("TOP MEMORY USERS")
            Item {
                id: holderBox
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                readonly property int fit: Math.max(3, Math.min(16, Math.floor(holderBox.height / 26)))
                ColumnLayout {
                    width: parent.width
                    spacing: 0
                    Repeater {
                        model: holderBox.fit
                        SmProgram {
                            id: hold
                            required property int index
                            win: smRoot.win
                            p: smRoot.holders[hold.index] || null
                            share: hold.p ? Number(hold.p.rssKb) / smRoot.holderTop : 0
                            figure: hold.p ? smRoot.win.sizeKb(hold.p.rssKb) : ""
                        }
                    }
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        title: qsTr("BREAKDOWN")
        note: qsTr("from /proc/meminfo")
        GridLayout {
            Layout.fillWidth: true
            columns: 6
            rowSpacing: Theme.s4
            columnSpacing: Theme.s4
            SmStatCell { label: qsTr("In use"); value: smRoot.win.sizeKb(smRoot.win.mem.usedKb) }
            SmStatCell { label: qsTr("Available"); value: smRoot.win.sizeKb(smRoot.win.mem.availKb) }
            SmStatCell { label: qsTr("Cached"); value: smRoot.win.sizeKb(smRoot.win.mem.cachedKb); sub: qsTr("reclaimable") }
            SmStatCell { label: qsTr("Buffers"); value: smRoot.win.sizeKb(smRoot.win.mem.buffersKb) }
            SmStatCell { label: qsTr("Free"); value: smRoot.win.sizeKb(smRoot.win.mem.freeKb) }
            SmStatCell { label: qsTr("Shared"); value: smRoot.win.sizeKb(smRoot.win.mem.shmemKb) }
            SmStatCell { label: qsTr("Committed"); value: smRoot.win.sizeKb(smRoot.win.mem.committedKb); sub: smRoot.win.hasNum(smRoot.win.mem.commitLimitKb) ? qsTr("of %1 limit").arg(smRoot.win.sizeKb(smRoot.win.mem.commitLimitKb)) : "" }
            SmStatCell { label: qsTr("Active pages"); value: smRoot.win.sizeKb(smRoot.win.mem.activeKb); sub: smRoot.win.sizeKb(smRoot.win.mem.inactiveKb) + qsTr(" inactive") }
            SmStatCell { label: qsTr("Kernel slab"); value: smRoot.win.sizeKb(smRoot.win.mem.slabKb); sub: smRoot.win.hasNum(smRoot.win.mem.sunreclaimKb) ? qsTr("%1 pinned").arg(smRoot.win.sizeKb(smRoot.win.mem.sunreclaimKb)) : "" }
            SmStatCell { label: qsTr("Page tables"); value: smRoot.win.sizeKb(smRoot.win.mem.pageTablesKb); sub: smRoot.win.hasNum(smRoot.win.mem.kernelStackKb) ? qsTr("stacks %1").arg(smRoot.win.sizeKb(smRoot.win.mem.kernelStackKb)) : "" }
            SmStatCell { label: qsTr("Dirty pages"); value: smRoot.win.sizeKb(smRoot.win.mem.dirtyKb); sub: smRoot.win.hasNum(smRoot.win.mem.writebackKb) ? qsTr("%1 writeback").arg(smRoot.win.sizeKb(smRoot.win.mem.writebackKb)) : "" }
            SmStatCell { label: qsTr("Mapped files"); value: smRoot.win.sizeKb(smRoot.win.mem.mappedKb) }
            SmStatCell { label: qsTr("Swap"); value: smRoot.swapOn ? smRoot.win.sizeKb(smRoot.win.mem.swapUsedKb) : qsTr("none"); sub: smRoot.swapOn ? qsTr("of %1").arg(smRoot.win.sizeKb(smRoot.win.mem.swapTotalKb)) : ""; valueColor: smRoot.win.swapPct >= smRoot.win.swapAlert ? smRoot.win.cWarmGlow : Theme.swaText }
            SmStatCell { label: qsTr("Swap cached"); value: smRoot.win.sizeKb(smRoot.win.mem.swapCachedKb) }
            SmStatCell { label: qsTr("zram"); value: smRoot.win.zram.present ? smRoot.win.sizeKb(smRoot.win.zram.usedKb) : qsTr("none"); sub: smRoot.win.zram.present ? qsTr("%1 · %2× ratio").arg(smRoot.win.zram.algo).arg(smRoot.win.zram.ratio) : "" }
            SmStatCell { label: qsTr("Huge pages"); value: smRoot.win.hasNum(smRoot.win.mem.hugeTotal) && smRoot.win.mem.hugeTotal > 0 ? qsTr("%1 of %2 free").arg(smRoot.win.mem.hugeFree).arg(smRoot.win.mem.hugeTotal) : qsTr("none") }
            SmStatCell { label: qsTr("Memory stalls"); value: smRoot.win.memPsi ? smRoot.win.pct1(smRoot.win.memPsi.some10) : "—"; sub: qsTr("PSI, 10 s") }
            SmStatCell { label: qsTr("Anonymous"); value: smRoot.win.sizeKb(smRoot.win.mem.anonKb); sub: qsTr("program data") }
        }
    }
}
