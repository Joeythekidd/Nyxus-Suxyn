pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ═══ CPU ═════════════════════════════════════════════════
// T-0218: the page opens on its one large reading, as the Overview does: how busy the processor is, the highest and the
// mean of the range on show, the load and the busiest thread; the range is drawn under it, and where the work goes.
// Beside it what the processor is, and below one cell for each thread with its own figure and its own graph.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property var span: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf("cpu"); }
    readonly property bool has: smRoot.win.hasNum(smRoot.win.cpuPct)
    readonly property int grave: smRoot.win.gravity("cpu", smRoot.win.cpuPct)
    // the strip at the page's foot: one even row while every name fits its place; in a narrow window, or with larger text,
    // two rows, then four. Counted from the page's own width: the strip is not laid out while it is not shown.
    readonly property int faceCols: {
        var need = [qsTr("Average speed"), qsTr("Governor"), qsTr("Up for"), qsTr("Load 1·5·15"), qsTr("Processes"), qsTr("Switches"), qsTr("New processes"), qsTr("Kernel")]
            .reduce(function (w, t) { return Math.max(w, Math.ceil(faceM.advanceWidth(t)) + 2); }, 1);
        var fit = Math.floor((smRoot.width - 2 * Theme.s5 + Theme.s5) / (need + Theme.s5));
        return fit >= 8 ? 8 : fit >= 4 ? 4 : 2;
    }
    FontMetrics { id: faceM; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
    // a low window with no room for the strip at the page's foot: the same facts stand as lines in the processor's own card
    readonly property bool low: smRoot.faceCols < 8 && smRoot.height < Math.max(540, 48 * Theme.tMicro)
    anchors.fill: parent
    visible: win.tab === "CPU"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("CPU")
        sub: smRoot.win.cpuInfo.model || "—"
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        spacing: Theme.s3
        SmPanel {
            id: use
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: qsTr("UTILISATION")
            level: smRoot.grave
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Total"); value: smRoot.win.pct1(smRoot.win.cpuPct); swatch: smRoot.win.cTeal; line: 0; brief: use.brief },
                SmLegend { win: smRoot.win; label: qsTr("User"); value: smRoot.win.pct1(smRoot.win.split.user); swatch: smRoot.win.cIce; line: 1; brief: use.brief },
                SmLegend { win: smRoot.win; label: qsTr("System"); value: smRoot.win.pct1(smRoot.win.split.system); swatch: smRoot.win.cPlum; line: 2; brief: use.brief }
            ]
            SmReading {
                crown: Theme.s3          // T-0246: the figure's ink stands off the frame's line, as Condition's heads do
                px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(84), Math.round(Math.min(use.height * 0.22, use.width * 0.14))))
                text: smRoot.has ? smRoot.win.cpuPct.toFixed(0) : ""
                unit: "%"
                tone: smRoot.win.graveInk[smRoot.grave]
                facts: [smRoot.win.hasNum(smRoot.win.avgFreq) ? qsTr("%1 GHz avg").arg((smRoot.win.avgFreq / 1000).toFixed(2)) : "",
                        smRoot.win.hasNum(smRoot.win.cpuTempC) ? smRoot.win.tempText(smRoot.win.cpuTempC) : ""].filter(function (x) { return x.length; }).join(" · ")
                SmStats {
                    room: "88.88"
                    SmStat {
                        label: qsTr("Peak")
                        value: smRoot.span ? smRoot.span.peak.toFixed(0) + "%" : "—"
                        sub: smRoot.span && smRoot.span.n > 1 ? qsTr("avg %1").arg(smRoot.span.avg.toFixed(0) + "%") : ""
                    }
                    SmStat {
                        label: qsTr("Load 1·5·15")
                        value: smRoot.win.load.length ? Number(smRoot.win.load[0]).toFixed(2) : "—"
                        sub: smRoot.win.load.length >= 3 ? Number(smRoot.win.load[1]).toFixed(2) + " · " + Number(smRoot.win.load[2]).toFixed(2) : ""
                    }
                    SmStat {
                        label: qsTr("Busiest")
                        value: smRoot.win.busiestCore ? smRoot.win.busiestCore.pct.toFixed(0) + "%" : "—"
                        sub: smRoot.win.busiestCore ? qsTr("cpu%1").arg(smRoot.win.busiestCore.at) : ""
                    }
                }
            }
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "cpu", color: smRoot.win.cTeal, label: qsTr("Total") }, { key: "user", color: smRoot.win.cIce, label: qsTr("User"), fill: false }, { key: "sys", color: smRoot.win.cPlum, label: qsTr("System"), fill: false }]
            }
            SmStackBar { parts: smRoot.win.cpuParts }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s5
                Repeater {
                    model: smRoot.win.cpuParts
                    SmLegend { win: smRoot.win; required property var modelData; label: modelData.key; value: modelData.val.toFixed(1) + "%"; swatch: modelData.color }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            // T-0246 look pass: what the processor IS, in a few lines; under them two of the readings the window
            // has kept all along and no card drew (its speed and its PSI), each with its own graph, so a tall
            // window deepens the graphs instead of leaving the card's lower half bare. The counters that were
            // listed here (processes, switches, forks, uptime) are now the faces at the page's foot.
            title: qsTr("PROCESSOR")
            scroll: smRoot.low ? factList : null
            Flickable {
                id: factList
                visible: smRoot.low
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: factLines.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: factLines
                    width: parent.width
                    spacing: Theme.s1
                    SmInfoLine { label: qsTr("Model"); value: smRoot.win.cpuInfo.model || "—" }
                    SmInfoLine { label: qsTr("Cores"); value: qsTr("%1 cores · %2 threads").arg(smRoot.win.nn(smRoot.win.cpuInfo.physical)).arg(smRoot.win.ncpu) }
                    SmInfoLine { label: qsTr("Speed"); value: smRoot.win.hasNum(smRoot.win.avgFreq) ? qsTr("%1 GHz avg").arg((smRoot.win.avgFreq / 1000).toFixed(2)) : "—"
                        sub: smRoot.win.hasNum(smRoot.win.cpuInfo.maxMhz) ? qsTr("max %1 GHz").arg((smRoot.win.cpuInfo.maxMhz / 1000).toFixed(1)) : (smRoot.win.hasNum(smRoot.win.avgFreq) ? "" : smRoot.win.cpuInfo.freqReason || "") }
                    SmInfoLine { label: qsTr("Governor"); value: smRoot.win.nn(smRoot.win.cpuInfo.governor); sub: smRoot.win.cpuInfo.epp ? String(smRoot.win.cpuInfo.epp) : "" }
                    SmInfoLine { label: qsTr("Power cap"); value: smRoot.win.hasNum(smRoot.win.power.pl1W) ? qsTr("%1 W (PL1)").arg(smRoot.win.power.pl1W) : "—" }
                    SmInfoLine { label: qsTr("Processes"); value: smRoot.win.nproc !== null ? String(smRoot.win.nproc) : "—"; sub: smRoot.win.hasNum(smRoot.win.cpu.threads) ? qsTr("%1 threads").arg(smRoot.win.cpu.threads) : "" }
                    SmInfoLine { label: qsTr("Switches"); value: smRoot.win.hasNum(smRoot.win.cpu.ctxtPerSec) ? smRoot.win.kilo(smRoot.win.cpu.ctxtPerSec) + "/s" : "—"; sub: smRoot.win.hasNum(smRoot.win.cpu.intrPerSec) ? qsTr("%1 irq/s").arg(smRoot.win.kilo(smRoot.win.cpu.intrPerSec)) : "" }
                    SmInfoLine { label: qsTr("New processes"); value: smRoot.win.hasNum(smRoot.win.cpu.forkPerSec) ? smRoot.win.kilo(smRoot.win.cpu.forkPerSec) + "/s" : "—" }
                    SmInfoLine { label: qsTr("Waiting (PSI)"); value: smRoot.win.cpuPsi ? smRoot.win.pct1(smRoot.win.cpuPsi.some10) : "—"; sub: qsTr("time something waited for a CPU") }
                    SmInfoLine { label: qsTr("Up for"); value: smRoot.win.durText(smRoot.win.uptimeSecs > 0 ? smRoot.win.uptimeSecs : null) }
                    SmInfoLine { label: qsTr("Kernel"); value: smRoot.win.kernel.length ? smRoot.win.kernel : "—" }
                }
            }
            ColumnLayout {
                visible: !smRoot.low
                Layout.fillWidth: true
                spacing: Theme.s3
                SmInfoLine { label: qsTr("Model"); value: smRoot.win.cpuInfo.model || "—" }
                SmInfoLine { label: qsTr("Cores"); value: qsTr("%1 cores · %2 threads").arg(smRoot.win.nn(smRoot.win.cpuInfo.physical)).arg(smRoot.win.ncpu) }
                SmInfoLine { label: qsTr("Power cap"); value: smRoot.win.hasNum(smRoot.win.power.pl1W) ? qsTr("%1 W (PL1)").arg(smRoot.win.power.pl1W) : "—" }
            }
            SmTrend { win: smRoot.win
                visible: !smRoot.low
                Layout.fillHeight: true
                label: qsTr("Speed")
                value: smRoot.win.hasNum(smRoot.win.avgFreq) ? qsTr("%1 GHz").arg((smRoot.win.avgFreq / 1000).toFixed(2)) : "—"
                sub: smRoot.win.hasNum(smRoot.win.avgFreq) || smRoot.win.hasNum(smRoot.win.cpuInfo.maxMhz)
                     ? (smRoot.win.hasNum(smRoot.win.cpuInfo.maxMhz) ? qsTr("max %1 GHz").arg((smRoot.win.cpuInfo.maxMhz / 1000).toFixed(1)) : "")
                     : (smRoot.win.cpuInfo.freqReason || "")   // T-0145: no speed read says why
                series: [{ key: "freq", color: smRoot.win.cTeal, label: qsTr("Speed") }]
                floorMax: smRoot.win.hasNum(smRoot.win.cpuInfo.maxMhz) ? Number(smRoot.win.cpuInfo.maxMhz) : 4000
                fmt: function (v) { return (Number(v) / 1000).toFixed(1) + " GHz"; }
            }
            SmTrend { win: smRoot.win
                visible: !smRoot.low
                Layout.fillHeight: true
                label: qsTr("Waiting (PSI)")
                value: smRoot.win.cpuPsi ? smRoot.win.pct1(smRoot.win.cpuPsi.some10) : "—"
                sub: qsTr("time something waited for a CPU")
                series: [{ key: "cpupsi", color: smRoot.win.cPlum, label: qsTr("Waiting") }]
                floorMax: 10
                fmt: function (v) { return Number(v).toFixed(1) + "%"; }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        title: smRoot.win.perCore ? qsTr("LOGICAL PROCESSORS") : qsTr("LOAD AVERAGE")
        note: smRoot.win.perCore ? qsTr("%1 threads").arg(smRoot.win.cores.length) : ""
        GridLayout {
            id: coreGrid
            visible: smRoot.win.perCore
            Layout.fillWidth: true
            Layout.fillHeight: true
            // T-0218: full rows. Two rows when they fit, more when they do not, and one row more again when that leaves
            // fewer empty places after the last thread (16 threads stand 8 + 8, not 7 + 7 + 2). A place is wide enough
            // for its name, its speed and its share; past 48 threads, for its name and its share.
            columns: {
                var n = Math.max(1, smRoot.win.cores.length), least = (n > 48 ? 7 : 11) * Theme.tMicro;
                var most = Math.max(1, Math.floor((coreGrid.width + coreGrid.columnSpacing) / (least + coreGrid.columnSpacing)));
                var rows = Math.max(n > 2 ? 2 : 1, Math.ceil(n / most)), a = Math.ceil(n / rows), b = Math.ceil(n / (rows + 1));
                return n > 2 && b * (rows + 1) - n < a * rows - n ? b : a;
            }
            rowSpacing: Theme.s4
            columnSpacing: Theme.s6
            Repeater {
                model: smRoot.win.cores.length
                Item {
                    id: cc
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 34
                    readonly property var f: smRoot.win.cpuInfo.freqMhz ? smRoot.win.cpuInfo.freqMhz[cc.index] : null
                    readonly property bool busy: smRoot.win.hasNum(smRoot.win.cores[cc.index]) && smRoot.win.cores[cc.index] >= 85
                    // a cell with room tells its share as a figure of its own under its name; a low one keeps all three on
                    // one line, and drops the speed when that line is short of room
                    readonly property bool tall: cc.height >= 84
                    readonly property bool roomy: cc.width >= (cc.tall ? 8.4 : 11) * Theme.tMicro
                    RowLayout {
                        id: ccLbl
                        anchors.left: parent.left; anchors.right: parent.right
                        height: Theme.tMicro + 4
                        spacing: Theme.s2
                        Text {
                            textFormat: Text.PlainText
                            text: qsTr("cpu%1").arg(cc.index)
                            color: FaceKit.instDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: cc.roomy && smRoot.win.hasNum(cc.f)
                            textFormat: Text.PlainText
                            text: smRoot.win.hasNum(cc.f) ? (cc.f / 1000).toFixed(1) + " GHz" : ""
                            color: FaceKit.instDim
                            font.family: Theme.swaNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 })
                            renderType: Theme.textCrisp
                        }
                        Text {
                            visible: !cc.tall
                            textFormat: Text.PlainText
                            text: smRoot.win.pctInt(smRoot.win.cores[cc.index])
                            color: cc.busy ? smRoot.win.cWarmGlow : FaceKit.instMuted
                            font.family: Theme.swaNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 })
                            Layout.minimumWidth: 30
                            horizontalAlignment: Text.AlignRight
                            renderType: Theme.textCrisp
                        }
                    }
                    Text {
                        id: ccFig
                        visible: cc.tall
                        anchors.top: ccLbl.bottom
                        textFormat: Text.PlainText
                        text: smRoot.win.pctInt(smRoot.win.cores[cc.index])
                        color: cc.busy ? smRoot.win.cWarmGlow : Theme.swaText
                        font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                        font.pixelSize: Theme.tHead; font.weight: Theme.swaHeroW(Font.DemiBold)
                        renderType: Theme.textCrisp
                    }
                    SmChart { win: smRoot.win;
                        anchors.top: cc.tall ? ccFig.bottom : ccLbl.bottom
                        anchors.topMargin: Theme.s1
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        axis: false
                        series: [{ key: "core" + cc.index, color: smRoot.win.cTeal, label: qsTr("cpu%1").arg(cc.index) }]
                        emptyText: ""
                    }
                }
            }
        }
        SmChart { win: smRoot.win;
            visible: !smRoot.win.perCore
            Layout.fillWidth: true
            Layout.fillHeight: true
            series: [{ key: "load1", color: smRoot.win.cTeal, label: qsTr("1 min load") }]
            yMax: 0; floorMax: Math.max(1, smRoot.win.ncpu / 4)
            fmt: function (v) { return Number(v).toFixed(1); }
        }
    }
    // T-0246 look pass: the page's foot carries the machine's small faces in one even row, as the Overview's
    // SYSTEM card does, so the floor of the page is never bare — readings the app has gathered all along.
    SmPanel {
        visible: !smRoot.low
        Layout.fillWidth: true
        title: qsTr("ACTIVITY")
        GridLayout {
            Layout.fillWidth: true
            columns: smRoot.faceCols
            uniformCellWidths: true
            rowSpacing: Theme.s4
            columnSpacing: Theme.s5
            SmStatCell { label: qsTr("Average speed"); value: smRoot.win.hasNum(smRoot.win.avgFreq) ? qsTr("%1 GHz").arg((smRoot.win.avgFreq / 1000).toFixed(2)) : "—"
                sub: smRoot.win.hasNum(smRoot.win.cpuInfo.maxMhz) ? qsTr("max %1 GHz").arg((smRoot.win.cpuInfo.maxMhz / 1000).toFixed(1)) : (smRoot.win.hasNum(smRoot.win.avgFreq) ? "" : smRoot.win.cpuInfo.freqReason || "") }   // T-0145: no speed read says why
            SmStatCell { label: qsTr("Governor"); value: smRoot.win.nn(smRoot.win.cpuInfo.governor); sub: smRoot.win.cpuInfo.epp ? String(smRoot.win.cpuInfo.epp) : "" }
            SmStatCell { label: qsTr("Up for"); value: smRoot.win.durText(smRoot.win.uptimeSecs > 0 ? smRoot.win.uptimeSecs : null) }
            SmStatCell { label: qsTr("Load 1·5·15"); value: smRoot.win.load.length ? Number(smRoot.win.load[0]).toFixed(2) : "—"
                sub: smRoot.win.load.length >= 3 ? Number(smRoot.win.load[1]).toFixed(2) + " · " + Number(smRoot.win.load[2]).toFixed(2) : "" }
            SmStatCell { label: qsTr("Processes"); value: smRoot.win.nproc !== null ? String(smRoot.win.nproc) : "—"; sub: smRoot.win.hasNum(smRoot.win.cpu.threads) ? qsTr("%1 threads").arg(smRoot.win.cpu.threads) : "" }
            SmStatCell { label: qsTr("Switches"); value: smRoot.win.hasNum(smRoot.win.cpu.ctxtPerSec) ? smRoot.win.kilo(smRoot.win.cpu.ctxtPerSec) + "/s" : "—"; sub: smRoot.win.hasNum(smRoot.win.cpu.intrPerSec) ? qsTr("%1 irq/s").arg(smRoot.win.kilo(smRoot.win.cpu.intrPerSec)) : "" }
            SmStatCell { label: qsTr("New processes"); value: smRoot.win.hasNum(smRoot.win.cpu.forkPerSec) ? smRoot.win.kilo(smRoot.win.cpu.forkPerSec) + "/s" : "—" }
            SmStatCell { label: qsTr("Kernel"); value: smRoot.win.kernel.length ? smRoot.win.kernel : "—" }
        }
    }
}
