import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── OVERVIEW ──────────────────────────────────────────────
// msinfo32's System Summary + Device Manager at a glance + a health check,
// under the machine and its six live tiles. Fills the window at 1180×900 without scrolling; shorter, the tiles stand in a row.
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Overview"
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Overview")
        line: win.invLoaded ? win.boardLine + " · " + win.pl(win.devs.length, qsTr("device"), qsTr("devices")) + ((win.uptime && win.uptime.text) ? qsTr(" · up %1").arg(win.uptime.text) : "")
                            : qsTr("Reading this machine…")
        HwIceBtn {
            text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
            onTapped: win.rescan()
        }
    }
    // hw-hero-1212: the centre-piece. The machine drawn in the middle (the About page's portrait, drawing only), three
    // live tiles on each side, each wired to its part: point at a tile and its part lights; point at a part and its
    // tile lights; a click on either opens that page. Nothing was taken away: the same six tiles, now around the machine.
    // In a window too short for it (a saved size from before), the machine steps aside and the six tiles stand in
    // one row as they did, so the panels below never lose their room.
    GridLayout {
        id: hero
        readonly property bool tall: hw.height >= 760
        Layout.fillWidth: true
        Layout.preferredHeight: hero.tall ? 300 : 112
        Layout.maximumHeight: hero.tall ? 300 : 112
        columns: hero.tall ? 3 : 6
        rowSpacing: Theme.s3
        columnSpacing: hero.tall ? 0 : Theme.s3
        readonly property real tileH: (hero.height - 2 * Theme.s3) / 3
        function tileY(i) { return Math.round(i * (hero.tileH + Theme.s3) + hero.tileH / 2); }
            HwLiveTile { id: tCpu; win: hw.win;
                Layout.row: hero.tall ? 0 : 0; Layout.column: hero.tall ? 0 : 0
                lit: mach.hot === "cpu"
                kicker: qsTr("PROCESSOR")
                value: win.hasValue(win.cpu.pct) ? Number(win.cpu.pct).toFixed(0) : "—"
                unit: win.hasValue(win.cpu.pct) ? "%" : ""
                sub: win.cpu.freq ? qsTr("%1 average").arg(win.mhz(win.cpu.freq.avg)) : ""
                series: win.hist.cpu
                warn: Number(win.cpu.pct) >= 85
                go: "CPU"
            }
            HwLiveTile { id: tGpu; win: hw.win;
                Layout.row: hero.tall ? 1 : 0; Layout.column: hero.tall ? 0 : 1
                lit: mach.hot === "gpu"
                kicker: qsTr("GRAPHICS")
                value: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? Number(win.gpu.util).toFixed(0) : (win.gpu && win.gpu.detected ? qsTr("idle") : "—")
                unit: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? "%" : ""
                sub: win.displays.length ? win.shortGpu(win.displays[win.displays.length - 1].name).replace(/^GeForce /, "") : ((win.gpus && win.gpus.length > 1) ? qsTr("%1 GPUs").arg(win.gpus.length) : "")
                tip: win.displays.length ? win.displays.map(function (d) { return d.name; }).join(" + ") : ""
                series: win.hist.gpu
                go: "Graphics"
            }
            HwLiveTile { id: tHot; win: hw.win;
                Layout.row: hero.tall ? 2 : 0; Layout.column: hero.tall ? 0 : 4
                kicker: qsTr("HOTTEST")
                value: win.hot ? String(win.toDisplay(win.hot.c)) : "—"
                unit: win.hot ? win.degSuffix() : ""
                sub: win.hot ? win.sensorName(win.hot.name) : qsTr("no sensors")
                tip: win.hot ? qsTr("Sensor %1").arg(win.hot.name) : ""
                series: win.hist.hot
                lo: 30
                hi: Math.max(win.warnTemp + 10, 60)
                warn: win.hotWarn
                go: "Thermal"
            }
        Item {
            id: stage
            visible: hero.tall
            Layout.row: 0; Layout.column: 1; Layout.rowSpan: 3
            Layout.preferredWidth: mach.drawW + 2 * stage.lead
            Layout.fillHeight: true
            readonly property int lead: 44
            readonly property real machY: Math.round((stage.height - mach.drawH) / 2)
            SetMachinePortrait {
                id: mach
                labels: false
                x: stage.lead; y: stage.machY; width: mach.drawW; height: mach.drawH
                tower: win.invLoaded && !!win.batt && win.batt.present === false
                point: tCpu.pointed ? "cpu" : tGpu.pointed ? "gpu" : tMem.pointed ? "mem" : tDisk.pointed ? "disk" : tBatt.pointed ? "battery" : ""
                parts: ({ "display": { value: " ", link: "Graphics" }, "cpu": { value: " ", link: "CPU" }, "gpu": { value: " ", link: "Graphics" },
                          "mem": { value: " ", link: "Memory" }, "disk": { value: " ", link: "Storage" }, "net": { value: " ", link: "Network" },
                          "battery": win.batt && win.batt.present ? { value: " ", link: "Power", frac: win.hasValue(win.batt.pct) ? Number(win.batt.pct) / 100 : 0 } : ({}) })
                onOpened: function (link) { win.query = ""; win.tab = link; }
            }
            // the wires: from each tile's middle, round a corner, to its part
            Repeater {
                model: [{ id: "cpu", side: "l", slot: 0, bend: 28 }, { id: "gpu", side: "l", slot: 1, bend: 12 },
                        { id: "mem", side: "r", slot: 0, bend: 28 }, { id: "battery", side: "r", slot: 1, bend: 12 }, { id: "disk", side: "r", slot: 2, bend: 20 }]
                delegate: Item {
                    id: wire
                    required property var modelData
                    readonly property bool onLeft: wire.modelData.side === "l"
                    readonly property bool lit: mach.hot === wire.modelData.id || mach.point === wire.modelData.id
                    readonly property real yT: hero.tileY(wire.modelData.slot)
                    readonly property real y0: Math.abs(wire.yT - wire.y1) < 10 ? wire.y1 : wire.yT     // nearly level = level: no 6 px step in the wire
                    readonly property real y1: stage.machY + mach.rowOf(wire.modelData.id) + (wire.modelData.id === "battery" ? -58 : 0)
                    readonly property real xb: wire.onLeft ? wire.modelData.bend : stage.width - wire.modelData.bend
                    readonly property real xe: stage.lead + mach.edgeOf(wire.modelData.id, wire.onLeft ? "l" : "r") + (wire.onLeft ? -4 : 4)
                    readonly property color ink: Theme.mbA(wire.lit ? 0.85 : mach.inkLead)
                    visible: mach.rowOf(wire.modelData.id) >= 0 && mach.has(wire.modelData.id)
                    Rectangle { color: wire.ink; height: 1; y: wire.y0; x: wire.onLeft ? 0 : wire.xb; width: wire.onLeft ? wire.xb : stage.width - wire.xb }
                    Rectangle { color: wire.ink; width: 1; x: wire.xb; y: Math.min(wire.y0, wire.y1); height: Math.abs(wire.y1 - wire.y0) + 1 }
                    Rectangle { color: wire.ink; height: 1; y: wire.y1; x: Math.min(wire.xb, wire.xe); width: Math.abs(wire.xe - wire.xb) }
                    Rectangle { width: 5; height: 5; radius: 2.5; x: wire.xe - 2; y: wire.y1 - 2; color: Theme.mbA(wire.lit ? 1 : 0.70) }
                }
            }
        }
            HwLiveTile { id: tMem; win: hw.win;
                Layout.row: hero.tall ? 0 : 0; Layout.column: hero.tall ? 2 : 2
                lit: mach.hot === "mem"
                kicker: qsTr("MEMORY")
                value: win.mem.total ? (Number(win.mem.used) / 1073741824).toFixed(1) : "—"
                unit: win.mem.total ? "GiB" : ""
                sub: win.mem.total ? qsTr("%1% of %2").arg(Math.round(win.mem.pct)).arg(win.gib(win.mem.total)) : ""
                tip: sub
                series: win.hist.mem
                warn: Number(win.mem.pct) >= 90
                go: "Memory"
            }
            HwLiveTile { id: tBatt; win: hw.win;
                Layout.row: hero.tall ? 1 : 0; Layout.column: hero.tall ? 2 : 5
                lit: mach.hot === "battery"
                kicker: qsTr("BATTERY")
                value: win.batt.present ? (win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—") : (win.batt.ac === true ? qsTr("AC") : "—")
                unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
                sub: win.batt.present ? (win.n(win.batt.status) + (win.hasValue(win.batt.power_w) && Number(win.batt.power_w) > 0 ? " · " + Number(win.batt.power_w).toFixed(1) + " W" : "")) : qsTr("no battery")
                series: win.hist.batt
                warn: !!(win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= 15)
                go: "Power"
            }
            HwLiveTile { id: tDisk; win: hw.win;
                Layout.row: hero.tall ? 2 : 0; Layout.column: hero.tall ? 2 : 3
                lit: mach.hot === "disk"
                readonly property var root: win.mountByTarget("/")
                kicker: qsTr("DISK /")
                tip: root ? qsTr("%1 · %2 · %3 free of %4").arg(root.src).arg(root.fstype).arg(win.gib(root.avail)).arg(win.gib(root.size)) : ""
                value: root ? String(Math.round(root.pct)) : (win.invLoaded ? "—" : "…")
                unit: root ? "%" : ""
                sub: root ? qsTr("%1 free of %2").arg(win.gib(root.avail)).arg(win.gib(root.size)) : ""
                meter: root ? Number(root.pct) / 100 : -1
                warn: !!root && root.pct >= 90
                go: "Storage"
            }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 5
            kicker: qsTr("THIS COMPUTER")
            trailing: win.invLoaded ? "" : qsTr("reading…")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            bodySpacing: 1
            Repeater {
                model: win.facts
                HwFactLine { win: hw.win;
                    required property var modelData
                    label: modelData.l
                    value: modelData.v
                    go: modelData.tab || ""
                    cat: modelData.cat || ""
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.topMargin: Theme.s4
                visible: volRep.count > 0
                text: qsTr("VOLUMES")
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
            }
            Repeater {
                id: volRep
                model: (win.inv && win.inv.storage) ? (win.inv.storage.mounts || []) : []
                HwMeterRow { win: hw.win;
                    required property var modelData
                    labelW: 92
                    valueW: 150
                    label: String(modelData.target)
                    value: qsTr("%1 free · %2%").arg(win.gib(modelData.avail)).arg(Math.round(modelData.pct))
                    fill: Number(modelData.pct) / 100
                    warn: Number(modelData.pct) >= 90
                }
            }
            Item { Layout.fillHeight: true }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                HwIceBtn {
                    text: qsTr("Copy summary")
                    onTapped: {
                        var t = [];
                        for (var i = 0; i < win.facts.length; i++)
                            if (win.facts[i].v)
                                t.push(win.facts[i].l + ": " + win.facts[i].v);
                        win.copyText(t.join("\n"));
                        win.note = qsTr("Summary copied");
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            kicker: qsTr("COMPONENTS")
            trailing: win.devsLoaded ? String(win.devs.length) : "…"
            pipKind: win.problems > 0 ? "amber" : (win.devsLoaded ? "ice" : "off")
            bodySpacing: 0
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: compCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: compCol
                    width: parent.width
                    spacing: 0
                    Repeater {
                        model: win.cats
                        HwCompRow { win: hw.win;
                            required property var modelData
                            cat: modelData
                        }
                    }
                }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 4
            kicker: qsTr("HEALTH")
            trailing: {
                var w = 0;
                for (var i = 0; i < win.notices.length; i++)
                    if (win.notices[i].level >= 1)
                        w++;
                return w ? qsTr("%1 to look at").arg(w) : qsTr("all clear");
            }
            pipKind: {
                var lv = -1;
                for (var i = 0; i < win.notices.length; i++)
                    lv = Math.max(lv, win.notices[i].level);
                return lv >= 2 ? "magma" : (lv === 1 ? "amber" : "ice");
            }
            bodySpacing: Theme.s1
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: healthCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: healthCol
                    width: parent.width
                    spacing: Theme.s1
                    HwNoticeRow { win: hw.win;
                        visible: win.notices.length === 0
                        nt: ({ level: 0, icon: "check", text: qsTr("Nothing needs attention. Every device has a driver, the disks have room and nothing is running hot."), go: "" })
                    }
                    Repeater {
                        model: win.notices
                        HwNoticeRow { win: hw.win;
                            required property var modelData
                            nt: modelData
                        }
                    }
                }
            }
        }
    }
}
