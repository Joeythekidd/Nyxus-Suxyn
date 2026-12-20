import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ CPU ═════════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "CPU"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("CPU")
        sub: win.hasNum(win.cpuPct) ? qsTr("%1 · %2").arg(win.pct1(win.cpuPct)).arg(win.cpuInfo.model || "") : "—"
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 5
            title: qsTr("UTILISATION")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Total"); value: win.pct1(win.cpuPct); swatch: win.cTeal },
                SmLegend { win: smRoot.win; label: qsTr("User"); value: win.pct1(win.split.user); swatch: win.cIce },
                SmLegend { win: smRoot.win; label: qsTr("System"); value: win.pct1(win.split.system); swatch: win.cPlum }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "cpu", color: win.cTeal, label: qsTr("Total") }, { key: "user", color: win.cIce, label: qsTr("User"), fill: false }, { key: "sys", color: win.cPlum, label: qsTr("System"), fill: false }]
            }
            SmStackBar { parts: win.cpuParts }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s5
                Repeater {
                    model: win.cpuParts
                    SmLegend { win: smRoot.win; required property var modelData; label: modelData.key; value: modelData.val.toFixed(1) + "%"; swatch: modelData.color }
                }
            }
        }
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("PROCESSOR")
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: cpuInfoCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: cpuInfoCol
                    width: parent.width
                    spacing: Theme.s3
                    SmInfoLine { label: qsTr("Model"); value: win.cpuInfo.model || "—" }
                    SmInfoLine { label: qsTr("Cores"); value: qsTr("%1 cores · %2 threads").arg(win.nn(win.cpuInfo.physical)).arg(win.ncpu) }
                    SmInfoLine { label: qsTr("Speed"); value: win.hasNum(win.avgFreq) ? qsTr("%1 GHz avg").arg((win.avgFreq / 1000).toFixed(2)) : "—"; sub: win.hasNum(win.cpuInfo.maxMhz) ? qsTr("max %1 GHz").arg((win.cpuInfo.maxMhz / 1000).toFixed(1)) : "" }
                    SmInfoLine { label: qsTr("Governor"); value: win.nn(win.cpuInfo.governor); sub: win.cpuInfo.epp ? String(win.cpuInfo.epp) : "" }
                    SmInfoLine { label: qsTr("Power cap"); value: win.hasNum(win.power.pl1W) ? qsTr("%1 W (PL1)").arg(win.power.pl1W) : "—" }
                    SmInfoLine { label: qsTr("Load 1·5·15"); value: win.load.length >= 3 ? win.load.map(function (x) { return Number(x).toFixed(2); }).join(" · ") : "—" }
                    SmInfoLine { label: qsTr("Processes"); value: win.nproc !== null ? String(win.nproc) : "—"; sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : "" }
                    SmInfoLine { label: qsTr("Switches"); value: win.hasNum(win.cpu.ctxtPerSec) ? win.kilo(win.cpu.ctxtPerSec) + "/s" : "—"; sub: win.hasNum(win.cpu.intrPerSec) ? qsTr("%1 irq/s").arg(win.kilo(win.cpu.intrPerSec)) : "" }
                    SmInfoLine { label: qsTr("New processes"); value: win.hasNum(win.cpu.forkPerSec) ? win.kilo(win.cpu.forkPerSec) + "/s" : "—" }
                    SmInfoLine { label: qsTr("Waiting (PSI)"); value: win.cpuPsi ? win.pct1(win.cpuPsi.some10) : "—"; sub: qsTr("time something waited for a CPU") }
                    SmInfoLine { label: qsTr("Up for"); value: win.durText(win.uptimeSecs) }
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 5
        title: win.perCore ? qsTr("LOGICAL PROCESSORS") : qsTr("LOAD AVERAGE")
        note: win.perCore ? qsTr("%1 threads").arg(win.cores.length) : ""
        GridLayout {
            visible: win.perCore
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: Math.max(2, Math.min(win.cores.length || 1, Math.floor(width / 140)))
            rowSpacing: Theme.s2
            columnSpacing: Theme.s3
            Repeater {
                model: win.cores.length
                Item {
                    id: cc
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 34
                    readonly property var f: win.cpuInfo.freqMhz ? win.cpuInfo.freqMhz[cc.index] : null
                    // each cell owns its header row: name | % | GHz, with a gap between each, so a narrow
                    // cell never runs one core's numbers into the next core's name. GHz drops when the cell is narrow.
                    readonly property bool roomy: cc.width >= 132
                    RowLayout {
                        id: ccLbl
                        anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 2; anchors.rightMargin: 2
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
                            visible: cc.roomy && win.hasNum(cc.f)
                            textFormat: Text.PlainText
                            text: win.hasNum(cc.f) ? (cc.f / 1000).toFixed(1) + " GHz" : ""
                            color: FaceKit.instDim
                            font.family: Theme.swaNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 })
                            renderType: Theme.textCrisp
                        }
                        Text {
                            textFormat: Text.PlainText
                            text: win.pctInt(win.cores[cc.index])
                            color: win.hasNum(win.cores[cc.index]) && win.cores[cc.index] >= 85 ? win.cWarmGlow : FaceKit.instMuted
                            font.family: Theme.swaNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 })
                            Layout.minimumWidth: 30
                            horizontalAlignment: Text.AlignRight
                            renderType: Theme.textCrisp
                        }
                    }
                    SmChart { win: smRoot.win;
                        anchors.top: ccLbl.bottom
                        anchors.topMargin: 3
                        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                        axis: false
                        series: [{ key: "core" + cc.index, color: win.cTeal, label: qsTr("cpu%1").arg(cc.index) }]
                        emptyText: ""
                    }
                }
            }
        }
        SmChart { win: smRoot.win;
            visible: !win.perCore
            Layout.fillWidth: true
            Layout.fillHeight: true
            series: [{ key: "load1", color: win.cTeal, label: qsTr("1 min load") }]
            yMax: 0; floorMax: Math.max(1, win.ncpu / 4)
            fmt: function (v) { return Number(v).toFixed(1); }
        }
    }
}
