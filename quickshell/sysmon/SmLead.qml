pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

// ═══ THE OVERVIEW'S ONE LARGE READING (T-0218) ═══════════════════════════════════════════════════════════════════
// The owner, 2026-12-24, of the drawing of this page ("i like those mockup", then "still needs more in them"): the
// page opens on ONE reading that can be read from across the room, and everything round it earns its place with a
// live figure. The processor is that reading:
//   - how busy it is now, the one large number of the page, with how fast and how warm it runs under it
//   - the load, what is running, and the highest and the mean of the range on show
//   - where the work goes (user, system, waiting), as one bar on a track that is the whole processor
//   - the range on show drawn under it, on the wine light every graph here stands on
//   - one small bar for each thread, wine at rest and copper as it fills, and which one is the busiest
// Every figure is one the window already keeps (cpuPct, load, split, cores, hist): nothing is read anew, there is no
// clock here, and a figure the machine does not give stays a dash.
// It is a button: it opens the CPU page (Enter and Space too).
Item {
    id: ld
    required property var win
    readonly property bool has: ld.win.hasNum(ld.win.cpuPct)
    readonly property int level: ld.win.gravity("cpu", ld.win.cpuPct)
    readonly property var span: { if (!ld.visible) return null; var _r = ld.win.histRev; return ld.win.spanOf("cpu"); }      // only while it is seen
    // where the work goes: the split without its last part (what is idle), and how much of the whole that is
    readonly property var work: ld.win.cpuParts.slice(0, Math.max(0, ld.win.cpuParts.length - 1))
    readonly property real workShare: {
        var t = 0, i;
        for (i = 0; i < ld.work.length; i++) t += Math.max(0, Number(ld.work[i].val) || 0);
        return Math.max(0, Math.min(1, t / 100));
    }

    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: qsTr("Processor") + ", " + ld.win.pctInt(ld.win.cpuPct)
    Accessible.focusable: true
    Accessible.onPressAction: ld.win.tab = "CPU"
    Keys.onPressed: function (ev) {
        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) { ld.win.tab = "CPU"; ev.accepted = true; }
    }
    HoverHandler { id: ldHov; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: ld.win.tab = "CPU" }

    SmPanel {
        anchors.fill: parent
        title: qsTr("Processor")
        note: qsTr("last %1").arg(ld.win.agoText(ld.win.rangeSecs))
        level: ld.level
        lit: ldHov.hovered || ld.activeFocus

        // ── the reading, and what stands beside it ───────────────────────────────────────────────────────────
        SmReading {
            id: head
            // as large as the card lets it be: it gives way to the graph in a short card and to the figures in a narrow one
            px: Math.max(Theme.typePx(56), Math.min(Theme.typePx(108), Math.round(Math.min(ld.height - Theme.typePx(196), ld.width * 0.2))))
            text: ld.has ? ld.win.cpuPct.toFixed(0) : ""
            unit: "%"
            tone: ld.win.graveInk[ld.level]
            facts: [ld.win.hasNum(ld.win.avgFreq) ? qsTr("%1 GHz avg").arg((ld.win.avgFreq / 1000).toFixed(2)) : "",
                    ld.win.hasNum(ld.win.cpuTempC) ? ld.win.tempText(ld.win.cpuTempC) : "",
                    ld.win.ncpu ? qsTr("%1 threads").arg(ld.win.ncpu) : ""].filter(function (x) { return x.length; }).join(" · ")
            SmStats {
                room: "88.88"
                SmStat {
                    label: qsTr("Load 1·5·15")
                    value: ld.win.load.length ? Number(ld.win.load[0]).toFixed(2) : "—"
                    sub: ld.win.load.length >= 3 ? Number(ld.win.load[1]).toFixed(2) + " · " + Number(ld.win.load[2]).toFixed(2) : ""
                }
                SmStat {
                    label: qsTr("Processes")
                    value: ld.win.nproc !== null && ld.win.nproc !== undefined ? String(ld.win.nproc) : "—"
                    sub: ld.win.hasNum(ld.win.cpu.threads) ? qsTr("%1 threads").arg(ld.win.cpu.threads) : ""
                }
                SmStat {
                    label: qsTr("Peak")
                    value: ld.span ? ld.span.peak.toFixed(0) + "%" : "—"
                    sub: ld.span && ld.span.n > 1 ? qsTr("avg %1").arg(ld.span.avg.toFixed(0) + "%") : ""
                }
            }
            // where the work goes: one bar on a track that is the whole processor
            Item {
                visible: ld.work.length > 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                implicitHeight: 4
                Rectangle { anchors.fill: parent; radius: 2; color: Theme.mxBleed ? Theme.mbTrk : Theme.swaMatteTrackOff }
                SmStackBar { visible: width >= 1; height: parent.height; width: Math.round(parent.width * ld.workShare); parts: ld.work }
            }
            // what the bar's colours are, on one line: a name that has no room steps aside, the line never wraps
            Row {
                id: key
                visible: ld.work.length > 0
                Layout.fillWidth: true
                spacing: Theme.s5
                SmLegend { id: keyUser; win: ld.win; label: qsTr("User"); value: ld.win.pctInt(ld.win.split.user); swatch: ld.work.length > 0 ? ld.work[0].color : Theme.swaW }
                SmLegend {
                    id: keySys
                    visible: keyUser.implicitWidth + key.spacing + keySys.implicitWidth <= head.sideWidth
                    win: ld.win; label: qsTr("System"); value: ld.win.pctInt(ld.win.split.system); swatch: ld.work.length > 1 ? ld.work[1].color : Theme.swaW
                }
                SmLegend {
                    id: keyWait
                    visible: keyUser.implicitWidth + keySys.implicitWidth + keyWait.implicitWidth + 2 * key.spacing <= head.sideWidth
                    win: ld.win; label: qsTr("I/O wait"); value: ld.win.pctInt(ld.win.split.iowait); swatch: ld.work.length > 3 ? ld.work[3].color : Theme.swaW
                }
            }
        }

        // ── the range on show ────────────────────────────────────────────────────────────────────────────────
        SmChart {
            win: ld.win
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 56
            series: [{ key: "cpu", color: ld.win.cTeal, label: qsTr("CPU") }]
            yMax: 0; floorMax: 25; most: 100
        }

        // ── one bar for each thread ──────────────────────────────────────────────────────────────────────────
        RowLayout {
            visible: ld.win.perCore && ld.win.cores.length > 0
            Layout.fillWidth: true
            spacing: Theme.s5
            Text {
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: qsTr("%1 threads").arg(ld.win.cores.length)
                font.capitalization: Font.AllUppercase
                color: FaceKit.instDim
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold; font.letterSpacing: Theme.trackMicro
            }
            Item {
                id: strip
                Layout.fillWidth: true
                implicitHeight: 16
                readonly property int n: ld.win.cores.length
                // closer together as there are more of them; a machine with more threads than can each have two
                // pixels shows none (the busiest one is still named beside it)
                readonly property int gap: strip.n <= 24 ? 3 : strip.n <= 48 ? 2 : 1
                readonly property int cell: Math.min(40, Math.floor((strip.width - (strip.n - 1) * strip.gap) / Math.max(1, strip.n)))
                clip: true
                Row {
                    visible: strip.cell >= 2
                    spacing: strip.gap
                    Repeater {
                        model: strip.cell >= 2 ? strip.n : 0
                        Item {
                            id: th
                            required property int index
                            readonly property real v: ld.win.hasNum(ld.win.cores[th.index]) ? Math.max(0, Math.min(1, Number(ld.win.cores[th.index]) / 100)) : 0
                            width: strip.cell; height: strip.height
                            Rectangle { anchors.fill: parent; radius: 2; color: Theme.mxBleed ? Theme.mbTrk : Theme.swaMatteTrackOff }
                            Rectangle {
                                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                height: Math.max(2, Math.round(parent.height * th.v))
                                radius: 2
                                gradient: Gradient {
                                    GradientStop { position: 0; color: Theme.mxBleed ? Theme.mix(Theme.meterWine, Theme.meterCopper, th.v) : ld.win.cTeal }
                                    GradientStop { position: 1; color: Theme.mxBleed ? Theme.meterWine : ld.win.cTeal }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                visible: ld.win.busiestCore !== null
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: ld.win.busiestCore ? qsTr("busiest %1 at %2").arg(qsTr("cpu%1").arg(ld.win.busiestCore.at)).arg(ld.win.busiestCore.pct.toFixed(0) + "%") : ""
                color: FaceKit.instMuted
                font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.tCaption
            }
        }
    }
    FocusRing { anchors.fill: parent; active: ld.activeFocus; radius: Theme.rPlate }
}
