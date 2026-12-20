import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ GPU ═════════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "GPU"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("GPU")
        sub: win.gpus.length ? qsTr("%1 GPU%2").arg(win.gpus.length).arg(win.gpus.length > 1 ? "s" : "") : qsTr("no readable GPU counters")
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 6
        spacing: Theme.s3
        Repeater {
            model: win.gpus
            SmPanel {
                id: gp
                required property var modelData
                readonly property string k: win.gid(gp.modelData)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                title: (gp.modelData.vendor === "nvidia" ? "NVIDIA · " : gp.modelData.vendor === "intel" ? "INTEL · " : "") + String(gp.modelData.name || "GPU").replace("NVIDIA ", "")
                note: gp.modelData.asleep ? qsTr("asleep — powered down, no work") : gp.modelData.unreadable ? qsTr("no reading — %1").arg(gp.modelData.utilReason) : win.pct1(gp.modelData.utilPct)
                noteColor: gp.modelData.asleep ? win.cLav : Theme.swaTextDim
                SmChart { win: smRoot.win;
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    series: [{ key: "gu:" + gp.k, color: gp.modelData.vendor === "nvidia" ? win.cLav : win.cTeal, label: qsTr("Busy") }, { key: "gm:" + gp.k, color: win.cPlum, label: qsTr("Memory"), fill: false }]
                    emptyText: gp.modelData.unreadable ? qsTr("No reading from this GPU — %1").arg(gp.modelData.utilReason) : qsTr("gathering…")
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 3
                    rowSpacing: Theme.s3
                    columnSpacing: Theme.s4
                    SmStatCell { label: qsTr("Busy"); value: gp.modelData.asleep ? qsTr("asleep") : win.pct1(gp.modelData.utilPct); sub: gp.modelData.utilNote || "" }
                    SmStatCell { label: qsTr("Memory"); value: win.hasNum(gp.modelData.memUsedMb) ? qsTr("%1 / %2 MiB").arg(Math.round(gp.modelData.memUsedMb)).arg(Math.round(gp.modelData.memTotalMb)) : qsTr("shared"); sub: win.hasNum(gp.modelData.memUsedMb) ? "" : (gp.modelData.memUsedReason || "") }
                    SmStatCell { label: qsTr("Temperature"); value: win.tempText(gp.modelData.tempC); valueColor: win.tempColor(gp.modelData.tempC); sub: win.hasNum(gp.modelData.tempC) ? "" : (gp.modelData.tempReason || "") }
                    SmStatCell { label: qsTr("Power"); value: win.hasNum(gp.modelData.powerW) ? Number(gp.modelData.powerW).toFixed(1) + " W" : "—"; sub: win.hasNum(gp.modelData.powerLimitW) ? qsTr("limit %1 W").arg(Number(gp.modelData.powerLimitW).toFixed(0)) : (gp.modelData.powerReason || "") ; valueColor: win.cWarmGlow }
                    SmStatCell { label: qsTr("Clock"); value: win.hasNum(gp.modelData.clockMhz) ? Math.round(gp.modelData.clockMhz) + " MHz" : "—"; sub: win.hasNum(gp.modelData.maxClockMhz) ? qsTr("max %1 MHz").arg(Math.round(gp.modelData.maxClockMhz)) : "" }
                    SmStatCell { label: qsTr("Bus"); value: gp.modelData.slot || gp.modelData.id || "—" }
                }
            }
        }
        SmPanel {
            visible: win.gpus.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: qsTr("NO GPU COUNTERS")
            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: win.unavailable("gpu", win.gpu.reason || "no readable GPU utilisation counter"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 4
        title: qsTr("PROCESSES USING A GPU")
        note: win.gpuProcData.asleep ? qsTr("NVIDIA asleep · Intel per-client stats") : qsTr("kernel per-client stats + NVIDIA driver")
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            SmCellText { Layout.fillWidth: true; text: qsTr("Process"); dim: true; leftPadding: 6 }
            SmCellText { Layout.preferredWidth: 70; text: qsTr("PID"); dim: true; alignRight: true }
            SmCellText { Layout.preferredWidth: 120; text: qsTr("GPU"); dim: true; leftPadding: 16 }
            SmCellText { Layout.preferredWidth: 80; text: qsTr("Busy"); dim: true; alignRight: true }
            SmCellText { Layout.preferredWidth: 90; text: qsTr("VRAM"); dim: true; alignRight: true; rightPadding: 6 }
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: {
                var m = win.gpuByPid, ks = Object.keys(m), out = [];
                for (var i = 0; i < ks.length; i++) out.push({ pid: Number(ks[i]), name: m[ks[i]].name, pct: m[ks[i]].pct, src: m[ks[i]].src, memMb: m[ks[i]].memMb });
                out.sort(function (a, b) { return b.pct - a.pct || a.pid - b.pid; });
                return out;
            }
            delegate: Item {
                id: gr
                required property var modelData
                width: ListView.view.width
                height: 24
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: grHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { Layout.fillWidth: true; leftPadding: 6; text: gr.modelData.name }
                    SmCellText { Layout.preferredWidth: 70; alignRight: true; mono: true; dim: true; text: String(gr.modelData.pid) }
                    SmCellText { Layout.preferredWidth: 120; leftPadding: 16; dim: true; text: gr.modelData.src }
                    SmCellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: gr.modelData.pct.toFixed(1) + "%"; color: gr.modelData.pct >= 50 ? win.cWarmGlow : Theme.swaText }
                    SmCellText { Layout.preferredWidth: 90; alignRight: true; mono: true; rightPadding: 6; dim: true; text: win.hasNum(gr.modelData.memMb) ? Math.round(gr.modelData.memMb) + " MiB" : "—" }
                }
                HoverHandler { id: grHov; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: win.showProcess(gr.modelData.pid) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openProcMenu(gr.modelData.pid) }
            }
            Text {
                anchors.centerIn: parent
                visible: parent.count === 0
                text: qsTr("No program of yours is using a GPU right now.")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
    }
}
