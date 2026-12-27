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
    // how tall this page must be to show the machine and every line of "This computer" down to its button: the vitals
    // stage over the pages takes its height from what the window has beyond this (Hardware.qml, vitalsStage.fullH).
    // It answers to the page's WIDTH alone (a narrow page wraps its facts onto more lines), never to its height and
    // never to whether the stage is up (the stage's height is worked out from this: it must not read the stage back).
    readonly property int stageHeroH: 264               // the machine's height under the stage (the drawing's own)
    readonly property real needTall: overHead.implicitHeight + hw.spacing + hw.stageHeroH + hw.spacing + factsPanel.needH
    // the same for the short form (the six tiles in one row, 112 px, over the lists): the stage stacks its cards in
    // two rows only where this much is left under them (Hardware.qml, vitalsStage.form)
    readonly property real needFlat: overHead.implicitHeight + hw.spacing + 112 + hw.spacing + factsPanel.needH
    // what the health card looked at, each with the reading it went by. A thing that has not been read, or could not be,
    // says that and never a good answer.
    readonly property var checked: {
        var w = hw.win, o = [], i;
        function wait(failed) { return failed ? qsTr("could not be read") : qsTr("reading…"); }
        o.push({ l: qsTr("Drivers"), tab: "Devices", v: !w.devsLoaded ? wait(w.devsFailed) : w.problems > 0 ? qsTr("%1 of %2 devices have one").arg(w.devs.length - w.problems).arg(w.devs.length)
                                                                                                             : qsTr("all %1 devices have one").arg(w.devs.length) });
        var ms = w.inv.storage ? (w.inv.storage.mounts || []) : [], full = null;
        for (i = 0; i < ms.length; i++)
            if (w.hasValue(ms[i].pct) && (!full || Number(ms[i].pct) > Number(full.pct)))
                full = ms[i];
        o.push({ l: qsTr("Space"), tab: "Storage", v: full ? qsTr("fullest is %1, %2%").arg(full.target).arg(Math.round(full.pct)) : w.invLoaded ? qsTr("no volumes") : wait(w.invFailed) });
        // the hottest of all that was read: a graphics card's own reading is not in the system's list of sensors
        var top = w.gpuRows.reduce(function (m, r) { return r.temp > m ? r.temp : m; }, w.hot ? Number(w.hot.c) : -1);
        o.push({ l: qsTr("Heat"), tab: "Thermal", v: top >= 0 ? qsTr("%1 of %2 at most").arg(w.tempText(top)).arg(w.tempText(w.warnTemp)) : w.snapLoaded ? qsTr("no sensors") : wait(w.snapFailed) });
        o.push({ l: qsTr("Memory"), tab: "Memory", v: w.mem.total ? qsTr("%1 available").arg(w.gib(w.mem.available)) : wait(w.snapFailed) });
        if (w.batt.present)
            o.push({ l: qsTr("Battery"), tab: "Power", v: w.hasValue(w.batt.health_pct) ? qsTr("holds %1% of its design").arg(Math.round(w.batt.health_pct)) : qsTr("health not reported") });
        o.push({ l: qsTr("Kernel"), tab: "Drivers", v: w.kern.running ? (w.kern.pending ? qsTr("restart to use %1").arg(w.kern.pending) : qsTr("the installed one is running")) : wait(w.invFailed) });
        o.push({ l: qsTr("Readings"), tab: "", v: w.lastGoodAt > 0 ? qsTr("every %1 s, last at %2").arg(Math.round(w.pollMs / 1000)).arg(Qt.formatTime(new Date(w.lastGoodAt), "hh:mm:ss")) : wait(w.snapFailed) });
        return o;
    }
    // T-0246: two notices spoke the machine's language. They say what it means for the person, and the machine's own words
    // stand small under it. The heaviest mark on the kernel is the one that is told.
    function plain(nt) {
        // a heat is told with the limit it has reached
        if (nt.heat !== undefined) {
            var who = nt.card ? qsTr("The %1").arg(nt.who) : nt.who;
            return Object.assign({}, nt, { text: Number(nt.heat) !== Number(hw.win.warnTemp) ? qsTr("%1 is at %2, over its limit of %3.").arg(who).arg(hw.win.tempText(nt.heat)).arg(hw.win.tempText(hw.win.warnTemp))
                                                                           : qsTr("%1 is at its limit of %2.").arg(who).arg(hw.win.tempText(hw.win.warnTemp)) });
        }
        var t = "", f = nt.flags || [];
        if (nt.kind === "nolimit")
            t = qsTr("The charge of this battery cannot be limited.");
        else if (nt.kind === "flags")
            t = f.indexOf("M") >= 0 ? qsTr("The processor reported a hardware error since the last start.")
              : f.indexOf("B") >= 0 ? qsTr("A bad spot in the memory was found since the last start.")
              : f.indexOf("D") >= 0 ? qsTr("A part of the system failed since the last start. Restart when you can.")
              : f.indexOf("L") >= 0 ? qsTr("The system hung for a moment since the last start.")
              : f.indexOf("W") >= 0 ? qsTr("The system logged a warning about itself since the last start.")
              : f.indexOf("U") >= 0 ? qsTr("A program left a mark on the running system. A restart clears it.")
              : qsTr("The running system carries a mark since the last start.");
        return t.length ? Object.assign({}, nt, { text: t, sub: nt.text }) : nt;
    }
    HwPageHead {
        id: overHead
        title: qsTr("Overview")
        // the device count is claimed only from a good devices read: "0 devices" over a dead read was a lie,
        // and a dead inventory must not leave "Reading this machine…" standing forever
        line: {
            if (!hw.win.invLoaded)
                return hw.win.invFailed ? qsTr("This machine could not be read.") : qsTr("Reading this machine…");
            var bits = [hw.win.boardLine];
            if (hw.win.devsLoaded)
                bits.push(hw.win.pl(hw.win.devs.length, qsTr("device"), qsTr("devices")));
            else if (hw.win.devsFailed)
                bits.push(qsTr("the devices could not be read"));
            if (hw.win.uptime && hw.win.uptime.text)
                bits.push(qsTr("up %1").arg(hw.win.uptime.text));
            return bits.join(" · ");
        }
        HwIceBtn {
            text: hw.win.invLoaded ? qsTr("Re-scan") : (hw.win.invFailed ? qsTr("Retry") : qsTr("Scanning…"))
            onTapped: hw.win.rescan()
        }
    }
    // hw-hero-1212: the centre-piece. The machine drawn in the middle (the About page's portrait, drawing only), three
    // live tiles on each side, each wired to its part: point at a tile and its part lights; point at a part and its
    // tile lights; a click on either opens that page. Nothing was taken away: the same six tiles, now around the machine.
    // In a window too short for it (a saved size from before), the machine steps aside and the six tiles stand in
    // one row as they did, so the panels below never lose their room.
    GridLayout {
        id: hero
        // under the vitals stage the hero gives back the air round the drawing (which is 264 tall) and the lists under
        // it stand a little closer (HwCompRow), so the machine stays in view from 752 px: the stage takes its height
        // from what the window has beyond that (Hardware.qml, vitalsStage.fullH)
        readonly property bool tall: hw.height >= (hw.win.stageOn ? 752 : 760)
        Layout.fillWidth: true
        readonly property int tallH: hw.win.stageOn ? hw.stageHeroH : 300
        Layout.preferredHeight: hero.tall ? hero.tallH : 112
        Layout.maximumHeight: hero.tall ? hero.tallH : 112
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
                sub: win.cpu.freq ? (hw.width < 760 ? "%1" : qsTr("%1 average")).arg(win.mhz(win.cpu.freq.avg)) : (win.snapFailed && !win.snapLoaded ? qsTr("could not be read") : "")
                series: win.hist.cpu
                go: "CPU"
            }
            HwLiveTile { id: tGpu; win: hw.win;
                Layout.row: hero.tall ? 1 : 0; Layout.column: hero.tall ? 0 : 1
                lit: mach.hot === "gpu"
                kicker: qsTr("GRAPHICS")
                // the figure and the name under it are the SAME graphics card's (win.gpuHead, one entry of the list): the
                // name used to be the last adapter of the inventory, beside the headline card's load (VER-0246 c)
                value: win.gpuHead && win.gpuHead.util >= 0 ? win.gpuHead.util.toFixed(0) : (win.gpuHead && win.gpuHead.asleep ? qsTr("asleep") : "—")
                unit: win.gpuHead && win.gpuHead.util >= 0 ? "%" : ""
                sub: win.gpuHead ? win.gpuHead.name + (win.gpuHead.util >= 0 || win.gpuHead.asleep ? "" : " · " + qsTr("load not reported"))
                                 : (win.displays.length === 1 ? win.shortGpu(win.displays[0].name).replace(/^GeForce /, "") : ((win.gpus && win.gpus.length > 1) ? qsTr("%1 GPUs").arg(win.gpus.length) : (win.snapFailed && !win.snapLoaded ? qsTr("could not be read") : "")))
                tip: win.displays.length ? win.displays.map(function (d) { return d.name; }).join(" + ") : ""
                series: win.gpuHead ? (win.hist["gpu:" + win.gpuHead.slot] || []) : []
                go: "Graphics"
            }
            HwLiveTile { id: tHot; win: hw.win;
                Layout.row: hero.tall ? 2 : 0; Layout.column: hero.tall ? 0 : 4
                kicker: qsTr("HOTTEST")
                value: win.hot ? String(win.toDisplay(win.hot.c)) : "—"
                unit: win.hot ? win.degSuffix() : ""
                sub: hw.win.hot ? hw.win.sensorName(hw.win.hot.name)
                                : (hw.win.snapLoaded ? qsTr("no sensors") : (hw.win.snapFailed ? qsTr("could not be read") : "—"))
                tip: win.hot ? qsTr("Sensor %1").arg(win.hot.name) : ""
                series: win.hist.hot
                lo: 30
                hi: Math.max(win.warnTemp + 10, 60)
                step: hw.win.hot ? hw.win.stepOf("heat", hw.win.hot.c) : 0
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
                sub: win.mem.total ? qsTr("%1% of %2").arg(Math.round(win.mem.pct)).arg(win.gib(win.mem.total)) : (win.snapFailed && !win.snapLoaded ? qsTr("could not be read") : "")
                tip: sub
                series: win.hist.mem
                step: hw.win.stepOf("fill", hw.win.mem.pct)
                go: "Memory"
            }
            HwLiveTile { id: tBatt; win: hw.win;
                Layout.row: hero.tall ? 1 : 0; Layout.column: hero.tall ? 2 : 5
                lit: mach.hot === "battery"
                kicker: qsTr("BATTERY")
                value: win.batt.present ? (win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—") : (win.batt.ac === true ? qsTr("AC") : "—")
                unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
                sub: hw.win.batt.present ? (hw.win.n(hw.win.batt.status) + (hw.win.hasValue(hw.win.batt.power_w) && Number(hw.win.batt.power_w) > 0 ? " · " + Number(hw.win.batt.power_w).toFixed(1) + " W" : ""))
                                         : (hw.win.snapLoaded ? qsTr("no battery") : (hw.win.snapFailed ? qsTr("could not be read") : "—"))
                series: win.hist.batt
                warn: !!(win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= 15)
                go: "Power"
            }
            HwLiveTile { id: tDisk; win: hw.win;
                Layout.row: hero.tall ? 2 : 0; Layout.column: hero.tall ? 2 : 3
                lit: mach.hot === "disk"
                readonly property var root: win.mountByTarget("/")
                kicker: qsTr("DISK /")
                tip: root ? qsTr("%1 · %2 · %3 free of %4").arg(root.src).arg(root.fstype).arg(win.room(root.avail)).arg(win.room(root.size)) : ""
                value: root ? String(Math.round(root.pct)) : (win.invLoaded || win.invFailed ? "—" : "…")
                unit: root ? "%" : ""
                sub: root ? (hw.width < 760 ? qsTr("%1 free").arg(win.room(root.avail)) : qsTr("%1 free of %2").arg(win.room(root.avail)).arg(win.room(root.size))) : (win.invFailed && !win.invLoaded ? qsTr("could not be read") : "")
                meter: root ? Number(root.pct) / 100 : -1
                usage: true
                step: root ? hw.win.stepOf("fill", root.pct) : 0
                go: "Storage"
            }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        HwPanel {
            id: factsPanel
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 5
            kicker: qsTr("THIS COMPUTER")
            trailing: hw.win.invLoaded ? "" : (hw.win.invFailed ? qsTr("could not be read") : qsTr("reading…"))
            pipKind: hw.win.invLoaded ? "ice" : (hw.win.invFailed ? "amber" : "off")
            live: !hw.win.invLoaded && !hw.win.invFailed
            bodySpacing: Theme.s2
            // T-0246: the facts and the volumes share the card's height evenly, from its top to its button
            HwRows {
                gap: 1
                most: 36
                Repeater {
                    model: hw.win.facts
                    HwFactLine {
                        required property var modelData
                        win: hw.win
                        Layout.fillHeight: true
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
                    model: (hw.win.inv && hw.win.inv.storage) ? (hw.win.inv.storage.mounts || []) : []
                    HwMeterRow {
                        required property var modelData
                        win: hw.win
                        labelW: Math.max(92, Math.min(180, Math.round(factsPanel.width * 0.26)))
                        quiet: true
                        labelElide: Text.ElideMiddle
                        valueW: 126
                        label: String(modelData.target)
                        value: qsTr("%1 free · %2").arg(hw.win.room(modelData.avail)).arg(hw.win.pctText(hw.win.fullOf(modelData)))
                        fill: Number(modelData.pct) / 100
                        step: hw.win.stepOf("fill", modelData.pct)
                        usage: true
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                HwIceBtn {
                    text: qsTr("Copy summary")
                    onTapped: {
                        var t = [];
                        for (var i = 0; i < hw.win.facts.length; i++)
                            if (hw.win.facts[i].v)
                                t.push(hw.win.facts[i].l + ": " + hw.win.facts[i].v);
                        hw.win.copyText(t.join("\n"), qsTr("Summary copied"));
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
            trailing: hw.win.devsLoaded ? String(hw.win.devs.length) : (hw.win.devsFailed ? "—" : "…")
            pipKind: hw.win.problems > 0 || hw.win.devsFailed ? "amber" : (hw.win.devsLoaded ? "ice" : "off")
            bodySpacing: 0
            HwWait {
                visible: !hw.win.devsLoaded
                text: hw.win.devsFailed ? qsTr("The devices could not be read.") : qsTr("Reading every device…")
            }
            HwRows {
                visible: hw.win.devsLoaded
                gap: 0
                most: 36
                Repeater {
                    model: hw.win.cats
                    HwCompRow {
                        required property var modelData
                        win: hw.win
                        Layout.fillHeight: true
                        cat: modelData
                    }
                }
            }
        }
        HwPanel {
            id: healthPanel
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 4
            kicker: qsTr("HEALTH")
            // "all clear" is a verdict on three reads — devices, inventory, the live snapshot. It may be said
            // only once all three have really answered; before that the panel says what it has not seen.
            readonly property bool checksReady: hw.win.devsLoaded && hw.win.invLoaded && hw.win.snapLoaded
            readonly property bool checksBroken: hw.win.devsFailed || hw.win.invFailed || hw.win.snapFailed
            readonly property var checksMissing: {
                var m = [];
                if (!hw.win.devsLoaded)
                    m.push(hw.win.devsFailed ? qsTr("the devices could not be read") : qsTr("the devices are still being read"));
                if (!hw.win.invLoaded)
                    m.push(hw.win.invFailed ? qsTr("the inventory could not be read") : qsTr("the inventory is still being read"));
                if (!hw.win.snapLoaded)
                    m.push(hw.win.snapFailed ? qsTr("the live readings could not be read") : qsTr("the live readings are still arriving"));
                return m;
            }
            trailing: {
                var w = 0;
                for (var i = 0; i < hw.win.notices.length; i++)
                    if (hw.win.notices[i].level >= 1)
                        w++;
                if (w)
                    return qsTr("%1 to look at").arg(w);
                if (healthPanel.checksReady)
                    return qsTr("all clear");
                return healthPanel.checksBroken ? qsTr("could not run") : qsTr("checking…");
            }
            pipKind: {
                var lv = -1;
                for (var i = 0; i < hw.win.notices.length; i++)
                    lv = Math.max(lv, hw.win.notices[i].level);
                if (lv >= 2)
                    return "magma";
                if (lv === 1)
                    return "amber";
                if (healthPanel.checksReady)
                    return "ice";
                return healthPanel.checksBroken ? "amber" : "off";
            }
            bodySpacing: Theme.s1
            HwRows {
                id: healthRows
                gap: Theme.s1
                most: 36
                HwNoticeRow {
                    win: hw.win
                    visible: hw.win.notices.length === 0 && healthPanel.checksReady
                    nt: ({ level: 0, icon: "check", text: qsTr("Nothing needs attention. Every device has a driver, the disks have room and nothing is running hot."), go: "" })
                }
                HwNoticeRow {
                    win: hw.win
                    visible: hw.win.notices.length === 0 && !healthPanel.checksReady
                    nt: ({ level: healthPanel.checksBroken ? 1 : -1,
                           icon: healthPanel.checksBroken ? "warn" : "info",
                           text: (healthPanel.checksBroken ? qsTr("The checks could not be run — %1.") : qsTr("The checks are still running — %1."))
                                     .arg(healthPanel.checksMissing.join(", ")),
                           go: "" })
                }
                Repeater {
                    model: hw.win.notices
                    HwNoticeRow {
                        required property var modelData
                        win: hw.win
                        nt: hw.plain(modelData)
                    }
                }
                // T-0246: what was looked at, and what it said: the card used to end under its notices
                Text {
                    renderType: Theme.textCrisp
                    Layout.topMargin: Theme.s4
                    text: qsTr("CHECKED")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
                Repeater {
                    model: hw.checked
                    HwFactLine {
                        required property var modelData
                        win: hw.win
                        Layout.fillHeight: true
                        label: modelData.l
                        value: modelData.v
                        go: modelData.tab || ""
                        cat: modelData.cat || ""
                    }
                }
            }
        }
    }
}
