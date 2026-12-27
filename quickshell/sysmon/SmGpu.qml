pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

// ═══ GPU ═════════════════════════════════════════════════
// T-0218: each graphics card opens on its one large reading (how busy it is, or that it sleeps), with its own memory
// beside it as a figure and as the system's meter; the range on show under that; and its heat, its power and its clock
// each with a graph of their own, for the window has always kept those too. Below, the programs that use it.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property var users: {
        if (!smRoot.visible) return [];
        var m = smRoot.win.gpuByPid, ks = Object.keys(m), out = [];
        for (var i = 0; i < ks.length; i++) out.push({ pid: Number(ks[i]), name: m[ks[i]].name, pct: m[ks[i]].pct, src: m[ks[i]].src, memMb: m[ks[i]].memMb });
        out.sort(function (a, b) { return b.pct - a.pct || a.pid - b.pid; });
        return out;
    }
    // how wide each column of the programs' table is now; short of room the least telling ones step aside
    readonly property var cols: smRoot.win.colWidths([{ id: "name", w: 0, min: 120 }, { id: "pid", w: 76 }, { id: "src", w: 120 }, { id: "bar", w: 160 }, { id: "pct", w: 72 }, { id: "vram", w: 100 }], usersCard.bodyW, ["src", "pid", "bar"])
    anchors.fill: parent
    visible: win.tab === "GPU"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("GPU")
        sub: smRoot.win.gpus.length ? qsTr("%1 GPU%2").arg(smRoot.win.gpus.length).arg(smRoot.win.gpus.length > 1 ? "s" : "") : qsTr("no readable GPU counters")
    }
    RowLayout {
        id: cards
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 7
        spacing: Theme.s3
        // the tallest reading of them all: every card gives its own that height, so the graphs start level
        readonly property real headH: cards.tallest(cards.children)
        function tallest(of) { var h = 0; for (var i = 0; i < of.length; i++) if (of[i].visible) h = Math.max(h, of[i].headH || 0); return h; }
        Repeater {
            model: smRoot.win.gpus
            SmPanel {
                id: gp
                required property var modelData
                readonly property real headH: head.implicitHeight
                readonly property bool asleep: gp.modelData.asleep === true
                function why(r) { return gp.asleep ? "" : String(r || ""); }          // one that sleeps gives no reading: it says so once, and not beside each of them
                readonly property string k: smRoot.win.gid(gp.modelData)
                readonly property bool busyKnown: !gp.modelData.asleep && smRoot.win.hasNum(gp.modelData.utilPct)
                readonly property bool memKnown: smRoot.win.hasNum(gp.modelData.memUsedMb) && Number(gp.modelData.memTotalMb) > 0
                readonly property real memShare: gp.memKnown ? Number(gp.modelData.memUsedMb) / Number(gp.modelData.memTotalMb) : 0
                markIcon: "video-display"
                markGlyph: "display"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                title: (gp.modelData.vendor === "nvidia" ? "NVIDIA · " : gp.modelData.vendor === "intel" ? "INTEL · " : "") + String(gp.modelData.name || "GPU").replace("NVIDIA ", "")
                note: gp.modelData.unreadable ? qsTr("no reading — %1").arg(gp.modelData.utilReason) : [gp.modelData.utilNote || "", gp.modelData.slot || gp.modelData.id || ""].filter(function (x) { return String(x).length > 0; }).join(" · ")
                SmReading {
                    id: head
                    Layout.minimumHeight: cards.headH
                    px: Math.max(Theme.typePx(48), Math.min(Theme.typePx(92), Math.round(Math.min(gp.height * 0.2, gp.width * 0.15))))
                    text: gp.busyKnown ? Number(gp.modelData.utilPct).toFixed(0) : ""
                    word: gp.asleep ? qsTr("asleep") : ""
                    unit: "%"
                    facts: gp.asleep ? qsTr("powered down, no work") : smRoot.visible && gp.busyKnown ? smRoot.win.spanText("gu:" + gp.k, "%", "") : ""
                    // its own memory: how much, of how much, and as the meter
                    SmStats {
                        visible: !gp.asleep          // one that sleeps has nothing to say beside its word, and no line for a key to name
                        room: "88.8 GiB"
                        SmStat {
                            label: qsTr("Memory")
                            value: gp.memKnown ? smRoot.win.sizeKb(Number(gp.modelData.memUsedMb) * 1024) : gp.modelData.memUsedReason ? "—" : qsTr("shared")
                            sub: gp.memKnown ? qsTr("of %1").arg(smRoot.win.sizeKb(Number(gp.modelData.memTotalMb) * 1024)) : gp.why(gp.modelData.memUsedReason)
                        }
                        SmStat {
                            visible: gp.memKnown
                            label: qsTr("In use")
                            value: Math.round(100 * gp.memShare) + "%"
                            sub: qsTr("%1 free").arg(smRoot.win.sizeKb(Math.max(0, Number(gp.modelData.memTotalMb) - Number(gp.modelData.memUsedMb)) * 1024))
                        }
                    }
                    MbBar {
                        visible: Theme.mxBleed && gp.memKnown
                        Layout.fillWidth: true
                        Layout.preferredHeight: 6
                        trackH: 4; meter: true
                        value: gp.memShare; full: gp.memShare >= 0.95
                    }
                    Flow {
                        visible: !gp.asleep
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        SmLegend { win: smRoot.win; label: qsTr("Busy"); swatch: gp.modelData.vendor === "nvidia" ? smRoot.win.cLav : smRoot.win.cTeal; line: 0 }
                        SmLegend { visible: gp.memKnown; win: smRoot.win; label: qsTr("Memory"); swatch: smRoot.win.cPlum; line: 1 }
                    }
                }
                SmChart { win: smRoot.win;
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 56
                    series: [{ key: "gu:" + gp.k, color: gp.modelData.vendor === "nvidia" ? smRoot.win.cLav : smRoot.win.cTeal, label: qsTr("Busy") }, { key: "gm:" + gp.k, color: smRoot.win.cPlum, label: qsTr("Memory"), fill: false }].slice(0, gp.memKnown ? 2 : 1)          // no line without its key
                    emptyText: gp.asleep ? qsTr("no reading while it sleeps") : gp.modelData.unreadable ? qsTr("No reading from this GPU — %1").arg(gp.modelData.utilReason) : qsTr("gathering…")
                }
                // its heat, its power and its clock, each over the same range
                RowLayout {
                    id: trio
                    Layout.fillWidth: true
                    readonly property bool lines: gp.width < Theme.typePx(480)          // too narrow for a name and its figure side by side: one over the other, in all three
                    readonly property int tall: Math.round(Math.max(lines ? Theme.typePx(64) : 48, Math.min(84, gp.height * 0.2)))
                    Layout.preferredHeight: tall; Layout.maximumHeight: tall
                    spacing: Theme.s6
                    SmTrend {
                        win: smRoot.win; lines: trio.lines
                        Layout.fillHeight: true
                        label: qsTr("Temperature")
                        value: smRoot.win.tempText(gp.modelData.tempC)
                        valueColor: smRoot.win.tempColor(gp.modelData.tempC)
                        sub: smRoot.win.hasNum(gp.modelData.tempC) ? "" : gp.why(gp.modelData.tempReason)
                        series: [{ key: "gt:" + gp.k, color: smRoot.win.cTeal, label: qsTr("Temperature") }]
                        yMax: 100
                        fmt: function (v) { return Math.round(v) + " °C"; }
                    }
                    SmTrend {
                        win: smRoot.win; lines: trio.lines
                        Layout.fillHeight: true
                        label: qsTr("Power")
                        value: smRoot.win.hasNum(gp.modelData.powerW) ? Number(gp.modelData.powerW).toFixed(1) + " W" : "—"
                        sub: smRoot.win.hasNum(gp.modelData.powerLimitW) ? qsTr("limit %1 W").arg(Number(gp.modelData.powerLimitW).toFixed(0)) : gp.why(gp.modelData.powerReason)
                        series: [{ key: "gp:" + gp.k, color: smRoot.win.cTeal, label: qsTr("Power") }]
                        floorMax: smRoot.win.hasNum(gp.modelData.powerLimitW) ? Number(gp.modelData.powerLimitW) : 10
                        fmt: function (v) { return Number(v).toFixed(1) + " W"; }
                    }
                    SmTrend {
                        win: smRoot.win; lines: trio.lines
                        Layout.fillHeight: true
                        label: qsTr("Clock")
                        value: smRoot.win.hasNum(gp.modelData.clockMhz) ? Math.round(gp.modelData.clockMhz) + " MHz" : "—"
                        sub: smRoot.win.hasNum(gp.modelData.maxClockMhz) ? qsTr("max %1 MHz").arg(Math.round(gp.modelData.maxClockMhz)) : gp.why(gp.modelData.clockReason)   // T-0145: no clock read says why, as its neighbours do
                        series: [{ key: "gc:" + gp.k, color: smRoot.win.cTeal, label: qsTr("Clock") }]
                        floorMax: smRoot.win.hasNum(gp.modelData.maxClockMhz) ? Number(gp.modelData.maxClockMhz) : 500
                        fmt: function (v) { return Math.round(v) + " MHz"; }
                    }
                }
            }
        }
        SmPanel {
            // T-0246: "no GPU counters" is a reading; before the first sample nothing is claimed
            visible: smRoot.win.gpus.length === 0 && smRoot.win.everLoaded
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: qsTr("NO GPU COUNTERS")
            Item { Layout.fillHeight: true }
            EmptyArt { visible: Theme.mxBleed; Layout.alignment: Qt.AlignHCenter; name: "search" }
            Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: smRoot.win.unavailable("gpu", smRoot.win.gpu.reason || "no readable GPU utilisation counter"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            Item { Layout.fillHeight: true }
        }
    }
    SmPanel {
        id: usersCard
        scroll: userList
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        title: qsTr("PROCESSES USING A GPU")
        note: smRoot.win.gpuProcData.asleep ? qsTr("NVIDIA asleep · Intel per-client stats") : qsTr("kernel per-client stats + NVIDIA driver")
        RowLayout {
            visible: smRoot.users.length > 0
            Layout.fillWidth: true
            spacing: 0
            SmCellText { Layout.preferredWidth: smRoot.cols.name; text: qsTr("Process"); dim: true; leftPadding: 6 }
            SmCellText { visible: smRoot.cols.pid > 0; Layout.preferredWidth: smRoot.cols.pid || 0; text: qsTr("PID"); dim: true; alignRight: true }
            SmCellText { visible: smRoot.cols.src > 0; Layout.preferredWidth: smRoot.cols.src || 0; text: qsTr("GPU"); dim: true; leftPadding: 16 }
            SmCellText { Layout.preferredWidth: (smRoot.cols.bar || 0) + smRoot.cols.pct; text: qsTr("Busy"); dim: true; alignRight: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.vram; text: qsTr("VRAM"); dim: true; alignRight: true; rightPadding: 6 }
        }
        ListView {
            id: userList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: smRoot.users
            delegate: Item {
                id: gr
                required property var modelData
                width: ListView.view.width
                height: 26
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: grHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { Layout.preferredWidth: smRoot.cols.name; leftPadding: 6; text: gr.modelData.name }
                    SmCellText { visible: smRoot.cols.pid > 0; Layout.preferredWidth: smRoot.cols.pid || 0; alignRight: true; mono: true; dim: true; text: String(gr.modelData.pid) }
                    SmCellText { visible: smRoot.cols.src > 0; Layout.preferredWidth: smRoot.cols.src || 0; leftPadding: 16; dim: true; text: gr.modelData.src }
                    Item {
                        visible: smRoot.cols.bar > 0
                        Layout.preferredWidth: smRoot.cols.bar || 0; Layout.preferredHeight: 6
                        MbBar { visible: Theme.mxBleed; anchors.fill: parent; anchors.leftMargin: Theme.s5; trackH: 4; meter: true; value: Math.max(0, Math.min(1, gr.modelData.pct / 100)) }
                    }
                    SmCellText { Layout.preferredWidth: smRoot.cols.pct; alignRight: true; mono: true; text: gr.modelData.pct.toFixed(1) + "%"; color: gr.modelData.pct >= 50 ? smRoot.win.cWarmGlow : Theme.swaText }
                    SmCellText { Layout.preferredWidth: smRoot.cols.vram; alignRight: true; mono: true; rightPadding: 6; dim: true; text: smRoot.win.hasNum(gr.modelData.memMb) ? Math.round(gr.modelData.memMb) + " MiB" : "—" }
                }
                HoverHandler { id: grHov; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: smRoot.win.showProcess(gr.modelData.pid) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: smRoot.win.openProcMenu(gr.modelData.pid) }
            }
            Text {
                anchors.centerIn: parent
                visible: userList.count === 0
                width: Math.min(implicitWidth, parent.width - 24)
                wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                // T-0246: "no program is using a GPU" is a reading. A helper that did not
                // answer, has not answered yet, or says why it cannot read, says THAT.
                textFormat: Text.PlainText
                text: smRoot.win.readFail("gpuprocs").length ? qsTr("The GPU figures could not be read.")
                      : smRoot.win.gpuProcData.ok === undefined ? qsTr("gathering…")
                      : smRoot.win.gpuProcData.available === false && smRoot.win.gpuProcData.reason ? qsTr("unavailable — %1").arg(smRoot.win.gpuProcData.reason)
                      : qsTr("No program of yours is using a GPU right now.")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
    }
}
