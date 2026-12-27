pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../storekit"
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
        sub: win.everLoaded ? qsTr("%1 · load %2").arg(win.cpuInfo.model || win.host).arg(win.load.length ? Number(win.load[0]).toFixed(2) : "—")
             : win.snapFailed ? qsTr("no reading") : qsTr("waiting for the first sample")
    }
    // ══ THE PAGE (T-0218) ════════════════════════════════════════════════════════════════════════════════════════
    // The owner chose this page from its drawing on 2026-12-24 ("i like those mockup", then "still needs more in them",
    // and yes to: more graphs and live readings inside each card, and no empty lower half). In a window with room:
    //   1. ONE LARGE READING, the processor (SmLead.qml), and beside it four cards that each carry a figure, a second
    //      figure in their line, their own reading over time and what fills (memory, graphics, storage, network)
    //   2. BUSIEST NOW as a list, each program with its mark, a small graph of its last readings, its share as the
    //      wine-into-copper bar and two figures; beside it what moves through (network and disk)
    //   3. the heat of each part, the alerts with the last hour drawn as a strip, and the facts of the system
    // Everything the page showed before is still on it: the Activity graph's three readings are now the graphs of the
    // large reading, the memory card and the graphics card. A card earns its place with a live reading, and with a
    // reading over time where the window keeps one. Nothing here has a clock: every figure follows the window's own
    // samples. In a small window (`roomy` false) the page is the one it was: the row of cards, Activity and
    // Throughput, Top consumers, Alerts and System.
    //
    // ══ BUSIEST NOW (T-0145) ══════════════════════════════════════════════════════════════════════════════════════
    // The programs that are using the machine this moment: each with the mark of the app it belongs to, in that
    // app's OWN colour (its light in the glass), so the answer to "what is my computer doing" is seen before it is
    // read. A program with no app behind it (a kernel thread, a service) gets a plain mark and the white light: it
    // is not given a colour it does not have. Every figure is the list the page already keeps (win.topRows, the same
    // six the Top consumers card lists); the CPU / Memory / Disk / GPU switch is that card's own. A row is a button:
    // it opens the program in Processes; right-click or the Menu key is its menu.
    // In a small window the list steps aside and the Top consumers card takes its place, as before.
    readonly property bool roomy: smRoot.height >= 620 && smRoot.width >= 860
    // WHAT THE CELLS STAND FOR. The cells are built once and each reads its row from this list (a list handed to the
    // Repeater as its model would rebuild every cell at every sample and throw the keyboard out of it).
    // While the keyboard is on a cell, the cells KEEP the programs they stand for and only their figures follow the
    // samples: a key press acts on the program that was read there, never on one a new sample moved into the cell.
    // A program that ended meanwhile says so and takes no key. When the keyboard leaves, the order is live again.
    // Only programs with a reading are listed (Disk: one whose disk figures cannot be read is not "busiest").
    property var leadRows: []
    property int leadKind: -1
    readonly property int leadFit: Math.max(3, Math.min(6, Math.floor((lead.height - leadFrame.capH - Theme.s2 - Theme.s3 + 1) / 21)))
    function leadNow(old) {
        var w = smRoot.win;
        if (w.topKind === 3) { var g = w.gpuByPid[String(old.pid)]; return g ? { pid: old.pid, name: g.name, gpu: g.pct } : null; }
        return w.findProc(old.pid);
    }
    function leadTake() {
        var w = smRoot.win, out = [], i;
        if (leadCells.activeFocus && smRoot.leadKind === w.topKind && smRoot.leadRows.length > 0) {
            for (i = 0; i < smRoot.leadRows.length; i++) {
                var old = smRoot.leadRows[i], now = smRoot.leadNow(old);
                out.push(now ? now : { pid: old.pid, name: old.name, cmd: old.cmd, gone: true });
            }
        } else {
            var rows = w.topRows || [];
            for (i = 0; i < rows.length && out.length < 5; i++)
                if (w.topKind !== 2 || w.hasNum(rows[i].rBps)) out.push(rows[i]);
        }
        smRoot.sparkNote(out, smRoot.leadKind !== w.topKind);
        smRoot.leadKind = w.topKind;
        smRoot.leadRows = out;
    }
    // A ROW'S SMALL GRAPH: the last readings of the kind on show, for the programs listed. They are noted here, once
    // for each of the window's samples (never by a clock), and forgotten when a program leaves the list or the kind
    // changes; a program that has just arrived has no line until it has two readings.
    property var sparks: ({})
    property int sparkRev: 0
    property int sparkAt: -1
    function sparkNote(rows, fresh) {
        var w = smRoot.win, had = fresh ? {} : smRoot.sparks, now = {}, i, p, v, a;
        if (!fresh && w.histRev === smRoot.sparkAt) return;
        for (i = 0; i < rows.length; i++) {
            p = rows[i];
            if (p.gone) { if (had[p.pid]) now[p.pid] = had[p.pid]; continue; }
            v = w.topKind === 0 ? Number(p.cpu) || 0 : w.topKind === 1 ? Number(p.rssKb) || 0
              : w.topKind === 2 ? (p.rBps || 0) + (p.wBps || 0) : Number(p.gpu) || 0;
            a = had[p.pid] ? had[p.pid].slice(-23) : [];
            a.push(v);
            now[p.pid] = a;
        }
        smRoot.sparkAt = w.histRev;
        smRoot.sparks = now;
        smRoot.sparkRev++;
    }
    // the points of one program's line in a box w x h: the newest at the right edge, nothing at the foot. The top is
    // twice the mean, or the tallest reading if that is more: a steady program's line then runs level with its name
    // and its bar, and a burst still reaches the top.
    function sparkPath(pid, w, h) {
        var a = smRoot.sparks[pid], out = [];
        if (!a || a.length < 2) return out;
        var hi = 0, sum = 0, i, step = w / 23;
        for (i = 0; i < a.length; i++) { hi = Math.max(hi, a[i]); sum += a[i]; }
        hi = Math.max(hi, 2 * sum / a.length);
        for (i = 0; i < a.length; i++)
            out.push(Qt.point(w - (a.length - 1 - i) * step, hi > 0 ? 1 + (h - 2) * (1 - a[i] / hi) : h - 1));
        return out;
    }
    Connections { target: smRoot.win; function onTopRowsChanged() { smRoot.leadTake(); } }
    Component.onCompleted: smRoot.leadTake()
    function topValue(p) {
        if (p.gone) return qsTr("not running");
        return win.topKind === 0 ? (Number(p.cpu) || 0).toFixed(1) + "%"
             : win.topKind === 1 ? win.sizeKb(p.rssKb)
             : win.topKind === 2 ? (win.hasNum(p.rBps) ? win.rateStr((p.rBps || 0) + (p.wBps || 0), false) : "—")
             : (Number(p.gpu) || 0).toFixed(1) + "%";
    }
    // how much of the bar is lit, 0..1: of one whole core (or of the busiest row when it uses more), of all memory,
    // of the GPU; disk is told against the busiest row
    function topShare(p) {
        if (p.gone) return 0;
        var first = win.topRows.length ? win.topRows[0] : null;
        if (win.topKind === 0) return Math.min(1, (Number(p.cpu) || 0) / Math.max(100, first ? Number(first.cpu) || 0 : 0));
        if (win.topKind === 1) return Math.min(1, (Number(p.rssKb) || 0) / Math.max(1, Number(win.mem.totalKb) || 1));
        if (win.topKind === 3) return Math.min(1, (Number(p.gpu) || 0) / 100);
        var top = first ? (first.rBps || 0) + (first.wBps || 0) : 0;
        return top > 0 ? Math.min(1, ((p.rBps || 0) + (p.wBps || 0)) / top) : 0;
    }
    // the second figure of a row: its memory beside its share of the processor, its share of the processor otherwise
    function topSecond(p) {
        if (!p || p.gone) return "";
        if (win.topKind === 0) return win.hasNum(p.rssKb) ? win.sizeKb(p.rssKb) : "";
        return win.hasNum(p.cpu) ? Number(p.cpu).toFixed(1) + "%" : "";
    }

    // ── what the four cards and the heat card read ───────────────────────────────────────────────────────────────
    // memory in use, by what holds it (the last part of memParts is what is free)
    readonly property var memWork: win.memParts.slice(0, Math.max(0, win.memParts.length - 1))
    readonly property real memShare: { var t = 0, i; for (i = 0; i < smRoot.memWork.length; i++) t += Math.max(0, Number(smRoot.memWork[i].val) || 0); return t / 100; }
    readonly property var rxWords: String(win.netStr(win.netRx)).split(" ")        // "2.4 MB/s": the figure, then its unit
    // THE WARM PARTS: every sensor belongs to a part of the machine (smRoot.win.partOf). A part is told once, by its warmest
    // sensor, and the parts stand warmest first. (Every sensor by its own name is on the Thermal page.)
    readonly property bool shown: smRoot.visible && smRoot.roomy          // the last row's lists are only kept while they are seen
    readonly property var heatRows: {
        if (!smRoot.shown) return [];
        var s = (win.temps && win.temps.sensors) ? win.temps.sensors : [], by = {}, out = [], i, name;
        for (i = 0; i < s.length; i++) {
            if (!win.hasNum(s[i].c)) continue;
            name = smRoot.win.partOf(s[i].chip, s[i].label);
            if (by[name] === undefined || Number(s[i].c) > by[name]) by[name] = Number(s[i].c);
        }
        for (i = 0; i < win.gpus.length; i++) {          // a graphics card that tells its heat itself
            if (!win.hasNum(win.gpus[i].tempC)) continue;
            name = qsTr("GPU");
            if (by[name] === undefined || Number(win.gpus[i].tempC) > by[name]) by[name] = Number(win.gpus[i].tempC);
        }
        var ks = Object.keys(by);
        for (i = 0; i < ks.length; i++) out.push({ name: ks[i], c: by[ks[i]] });
        out.sort(function (a, b) { return b.c - a.c; });
        return out;
    }
    // WHAT THE ALERTS WATCH, each as a reading against its own limit (the rules of win._conditions, the same figures)
    readonly property var watchRows: {
        if (!smRoot.visible) return [];
        var w = smRoot.win, out = [], f = smRoot.win.mainFs;
        out.push({ what: "cpu", name: qsTr("CPU"), v: w.hasNum(w.cpuPct) ? Number(w.cpuPct) : null, lim: w.cpuAlert, unit: "%" });
        out.push({ what: "mem", name: qsTr("Memory"), v: w.hasNum(w.memPct) ? Number(w.memPct) : null, lim: w.memAlert, unit: "%" });
        if (f) out.push({ what: "fs", name: qsTr("Storage"), v: Number(f.pct), lim: w.diskAlert, unit: "%" });
        if (w.hottest && w.hasNum(w.hottest.c)) out.push({ what: "temp", name: qsTr("Thermal"), v: Number(w.hottest.c), lim: w.tempAlert, unit: "°" });
        if (w.mem.swapTotalKb > 0 && w.hasNum(w.swapPct)) out.push({ what: "swap", name: qsTr("Swap"), v: Number(w.swapPct), lim: w.swapAlert, unit: "%" });
        return out;
    }
    // THE LAST HOUR OF ALERTS, as shares of the hour [from, to, how bad]: each start in the log runs to its own clear
    // (the log names the rule, `key`), and one that is still running runs to now. The window's last sample is "now".
    readonly property var alertSpans: {
        if (!smRoot.shown) return [];
        var now = win.histNow, from = now - 3600000, log = win.alertLog, open = {}, out = [], i, k, e;
        if (!(now > 0)) return out;
        for (i = log.length - 1; i >= 0; i--) {
            e = log[i];
            k = e.key !== undefined ? String(e.key) : String(e.tab);
            if (e.kind === "start") open[k] = e;
            else if (open[k]) {
                if (e.t > from) out.push({ a: Math.max(0, (open[k].t - from) / 3600000), b: Math.min(1, (e.t - from) / 3600000), sev: open[k].sev });
                delete open[k];
            }
        }
        var ks = Object.keys(open);
        for (i = 0; i < ks.length; i++) out.push({ a: Math.max(0, (open[ks[i]].t - from) / 3600000), b: 1, sev: open[ks[i]].sev });
        return out;
    }
    // cards of one row take one band for their line (BoardFrame): the tallest thing any of them carries in it
    readonly property int botCap: Math.max(tcPanel.visible ? tcPanel.capNow : 0, heatPanel.visible ? heatPanel.capNow : 0, alPanel.capNow, sysPanel.capNow)
    component Busy: Item {
        id: bz
        // the page it stands on, handed in (a part does not reach out of itself for it)
        property var page: null
        property var p: null
        property bool big: false
        // the program is no longer running (it ended while the keyboard held the row): nothing to open
        readonly property bool live: bz.p !== null && !bz.p.gone
        readonly property bool lit: bzHov.hovered || bz.activeFocus
        readonly property string who: bz.p ? String(bz.p.name || "?") : ""
        implicitHeight: 24
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 20
        Layout.maximumHeight: 28
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: bz.p ? bz.who + ", " + bz.page.topValue(bz.p) : ""
        Accessible.focusable: true
        Accessible.onPressAction: if (bz.live) bz.page.win.showProcess(bz.p.pid)
        Keys.onPressed: function (ev) {
            if (!bz.live) return;
            if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) { bz.page.win.showProcess(bz.p.pid); ev.accepted = true; }
            else if (ev.key === Qt.Key_Menu) { bz.page.win.openProcMenu(bz.p.pid); ev.accepted = true; }
        }
        HoverHandler { id: bzHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (bz.live) bz.page.win.showProcess(bz.p.pid) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (bz.live) bz.page.win.openProcMenu(bz.p.pid) }
        SmRowBg { win: bz.page.win; anchors.fill: parent; lit: bz.lit }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
            spacing: Theme.s4
            AppStage.Mark {
                id: bzMark
                size: 18
                icon: bz.page.win.procIcon(bz.p)
                name: bz.who
                glyph: "gear"
                glow: bz.lit ? 0.36 : 0.26
                reach: 3
            }
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 56
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: bz.who
                color: bz.lit || bz.big ? Theme.swaText : Theme.swaTextValue
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: bz.big ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }
            // its last readings, as a line (the newest at the right)
            Shape {
                id: bzSpark
                visible: bz.width >= 440
                Layout.preferredWidth: 64; Layout.preferredHeight: 14
                readonly property var pts: { var _r = bz.page.sparkRev; return bz.live ? bz.page.sparkPath(bz.p.pid, 64, 14) : []; }
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: bz.lit ? Theme.swaText : FaceKit.instMuted; strokeWidth: 1; fillColor: "transparent"
                    capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                    PathPolyline { path: bzSpark.pts }
                }
            }
            // its share, in its own colour (the white light for a program with no app behind it). T-0185: under the
            // black glass a share of the processor or the memory is the system's one meter fill, wine into copper.
            Rectangle {
                Layout.preferredWidth: Math.max(72, Math.round(bz.width * 0.27)); Layout.preferredHeight: 4
                radius: 2
                color: Theme.mxBleed ? Theme.mbTrk : Theme.mbA(0.10)
                Rectangle {
                    height: parent.height; radius: parent.radius
                    width: Math.max(parent.height, parent.width * (bz.p ? bz.page.topShare(bz.p) : 0))
                    color: bzMark.known ? bzMark.tint : Theme.swaW
                    gradient: Theme.mxBleed ? bzMeter : null
                    Gradient { id: bzMeter; orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.meterWine }
                        GradientStop { position: 0.65; color: Theme.soften(Theme.meterCopper, 0.5) }
                        GradientStop { position: 1; color: Theme.meterCopper } }
                    opacity: bz.lit ? 1 : 0.86
                    Behavior on width { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
                }
            }
            Text {
                Layout.preferredWidth: bz.live ? 66 : 132
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: bz.p ? bz.page.topValue(bz.p) : ""
                color: bz.live ? Theme.swaText : FaceKit.instMuted
                font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.tBody
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
            }
            Text {
                visible: bz.live && bz.width >= 380
                Layout.preferredWidth: 62
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: bz.page.topSecond(bz.p)
                color: FaceKit.instDim
                font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                font.pixelSize: Theme.tCaption
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
            }
        }
        FocusRing { anchors.fill: parent; active: bz.activeFocus; radius: Theme.r1 }
    }
    // ── 1. THE LARGE READING, and the four cards beside it ────────────────────────────────────────────────────
    RowLayout {
        visible: smRoot.roomy
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 30
        spacing: Theme.s3
        SmLead {
            win: smRoot.win
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 11
        }
        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 8
            columns: 2
            rowSpacing: Theme.s3
            columnSpacing: Theme.s3
            SmTile { win: smRoot.win; big: true
                Layout.fillHeight: true
                Layout.columnSpan: gfx.visible ? 1 : 2          // T-0218: a machine with no graphics card to read has no card for one: memory has its place
                kicker: qsTr("Memory")
                note: win.hasNum(win.memPct) ? win.pctInt(win.memPct) : ""
                value: win.mem.available ? win.gib(win.mem.usedKb) : "—"
                unit: win.mem.available ? "GiB" : ""
                sub: win.mem.available ? [qsTr("of %1").arg(win.gib(win.mem.totalKb) + " GiB"), win.mem.swapTotalKb > 0 ? qsTr("swap %1").arg(win.sizeKb(win.mem.swapUsedKb)) : ""].filter(function (x) { return x.length; }).join(" · ") : " "
                tid: "Memory"
                level: smRoot.win.gravity("mem", smRoot.win.memPct)
                series: [{ key: "mem", color: win.cPlum, label: qsTr("Memory") }]
                parts: smRoot.memWork
                partsShare: smRoot.memShare
            }
            SmTile { id: gfx; win: smRoot.win; big: true
                visible: smRoot.win.hasGpu || !smRoot.win.everLoaded
                Layout.fillHeight: true
                kicker: qsTr("GPU")
                note: win.hasNum(win.vramPct) ? qsTr("VRAM") + " " + win.pctInt(win.vramPct) : ""
                value: win.hasNum(win.gpuUtil) ? win.gpuUtil.toFixed(0) : "—"
                unit: win.gpuAsleep ? qsTr("asleep") : !win.hasNum(win.gpuUtil) ? ""
                    : "%" + (win.gpus.length ? " · " + win.gpus.map(function (g) { return g.vendor === "nvidia" ? "NVIDIA" : g.vendor === "intel" ? "Intel" : "AMD"; }).join(" · ") : "")
                sub: win.spanText("gpu", "%", !win.hasGpu ? qsTr("no GPU counter") : win.gpuAsleep ? "" : qsTr("gathering…"))
                tid: "GPU"
                series: [{ key: "gpu", color: win.cLav, label: qsTr("GPU") }]
                emptyText: !win.hasGpu ? qsTr("no GPU counter") : win.gpuAsleep ? qsTr("asleep") : qsTr("gathering…")
                meter: win.hasNum(win.vramPct) ? win.vramPct / 100 : -1
            }
            SmTile { win: smRoot.win; big: true
                Layout.fillHeight: true
                kicker: qsTr("Storage")
                note: smRoot.win.mainFs ? qsTr("%1 free").arg(win.sizeKb(smRoot.win.mainFs.freeKb)) : ""
                value: smRoot.win.mainFs ? Number(smRoot.win.mainFs.pct).toFixed(0) : "—"
                unit: smRoot.win.mainFs ? "%" + (String(smRoot.win.mainFs.mount) === "/" ? "" : " · " + smRoot.win.mainFs.mount) : ""
                sub: win.hasNum(win.diskR) || win.hasNum(win.diskW) ? qsTr("R %1 · W %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false)) : " "
                tid: "Storage"
                level: smRoot.win.mainFs ? smRoot.win.gravity("fs", smRoot.win.mainFs.pct) : 0
                series: [{ key: "dr", color: win.cTeal, label: qsTr("Read") }, { key: "dw", color: win.cPlum, label: qsTr("Write") }]
                yMax: 0; floorMax: 1048576
                fmt: function (v) { return win.rateStr(v, false); }
                meter: smRoot.win.mainFs ? Number(smRoot.win.mainFs.pct) / 100 : -1
                meterFull: smRoot.win.mainFs !== null && smRoot.win.gravity("fs", smRoot.win.mainFs.pct) === 2
            }
            SmTile { win: smRoot.win; big: true
                Layout.fillHeight: true
                kicker: qsTr("Network")
                note: !win.conns.available ? "" : win.conns.established === 1 ? qsTr("1 connection") : qsTr("%1 connections").arg(win.conns.established)
                value: smRoot.rxWords[0]
                unit: smRoot.rxWords.length > 1 ? smRoot.rxWords.slice(1).join(" ") : ""
                sub: win.hasNum(win.netTx) ? qsTr("down · up %1").arg(win.netStr(win.netTx)) : " "
                tid: "Network"
                series: [{ key: "rx", color: win.cTeal, label: qsTr("Down") }, { key: "tx", color: win.cPlum, label: qsTr("Up") }]
                yMax: 0; floorMax: 131072
                fmt: function (v) { return win.netStr(v); }
                emptyText: win.net.ratesReason ? qsTr("no network counters") : qsTr("gathering…")
            }
        }
    }
    // the small window's row of cards (the window's richer ones stand in it: Sysmon.qml, `vitals`)
    RowLayout {
        visible: !smRoot.roomy
        Layout.fillWidth: true
        spacing: Theme.s3
        SmTile { win: smRoot.win;
            kicker: qsTr("CPU")
            value: win.hasNum(win.cpuPct) ? win.cpuPct.toFixed(0) : "—"
            unit: "%"
            sub: win.hasNum(win.avgFreq) ? qsTr("%1 GHz · %2 threads").arg((win.avgFreq / 1000).toFixed(2)).arg(win.ncpu) : win.ncpu ? qsTr("%1 threads").arg(win.ncpu) : "—"
            tid: "CPU"
            level: smRoot.win.gravity("cpu", smRoot.win.cpuPct)
            series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") }]
        }
        SmTile { win: smRoot.win;
            kicker: qsTr("MEMORY")
            value: win.hasNum(win.memPct) ? win.memPct.toFixed(0) : "—"
            unit: "%"
            sub: win.mem.available ? (win.gib(win.mem.usedKb) + " / " + win.gib(win.mem.totalKb) + " GiB") : "—"
            tid: "Memory"
            level: smRoot.win.gravity("mem", smRoot.win.memPct)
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
    // ── 2. BUSIEST NOW (Activity in a small window), and what moves through ───────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: smRoot.roomy ? 16 : 3
        spacing: Theme.s3
        Item {
            id: lead
            visible: smRoot.roomy
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 11
            implicitHeight: 112
            HoverHandler { id: leadHov }
            // T-0215: the stage is the Board's frame under the black glass, its name and the switch of readings in the line
            AppStage.Plate { visible: !Theme.mxBleed; anchors.fill: parent; lit: leadHov.hovered }
            BoardFrame {
                id: leadFrame
                anchors.fill: parent
                title: qsTr("BUSIEST NOW")
                lit: leadHov.hovered
                capH: Math.max(Theme.lhLabel, leadHead.implicitHeight)
                gapRight: leadSeg.width
            }
            RowLayout {
                id: leadHead
                x: Theme.mxBleed ? leadFrame.lead : Theme.s5; y: Theme.mxBleed ? 0 : Theme.s4
                width: parent.width - 2 * x
                spacing: Theme.s3
                AppCap { Layout.fillWidth: true; label: qsTr("BUSIEST NOW"); opacity: Theme.mxBleed ? 0 : 1 }
                AppSeg {
                    id: leadSeg
                    small: true
                    options: [{ value: 0, label: qsTr("CPU") }, { value: 1, label: qsTr("Memory") }, { value: 2, label: qsTr("Disk") }, { value: 3, label: qsTr("GPU") }]
                    value: smRoot.win.topKind
                    onSelected: function (v) { smRoot.win.topKind = v; }
                }
            }
            FocusScope {
                id: leadCells
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: leadHead.bottom; anchors.bottom: parent.bottom
                anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
                anchors.topMargin: Theme.s2; anchors.bottomMargin: Theme.s3
                visible: smRoot.leadRows.length > 0
                onActiveFocusChanged: if (!leadCells.activeFocus) smRoot.leadTake()      // the keyboard left: the live order again
                ColumnLayout {
                    anchors.fill: parent
                    spacing: 1
                    Repeater {
                        model: Math.min(smRoot.leadRows.length, smRoot.leadFit)       // a number: a cell lives as long as its place does
                        Busy {
                            required property int index
                            page: smRoot
                            p: smRoot.leadRows[index] || null
                            big: index === 0
                        }
                    }
                    Item { Layout.fillHeight: true; Layout.preferredHeight: 0 }
                }
            }
            Text {
                visible: smRoot.leadRows.length === 0
                anchors.left: parent.left; anchors.leftMargin: Theme.s5
                anchors.top: leadHead.bottom; anchors.topMargin: Theme.s4
                textFormat: Text.PlainText
                // T-0246: a kind that could not be read says so, instead of "gathering…" forever
                text: smRoot.win.topKind === 3
                      ? (smRoot.win.readFail("gpuprocs").length ? qsTr("The GPU figures could not be read.")
                         : smRoot.win.gpuProcData.ok === undefined ? qsTr("gathering…")
                         : qsTr("Nothing is using a GPU you can measure right now."))
                      : smRoot.win.topKind === 2 && smRoot.win.everLoaded ? qsTr("No program shows a readable disk figure.")
                      : qsTr("gathering…")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
        SmPanel {
            visible: !smRoot.roomy
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            id: actPanel
            title: qsTr("ACTIVITY")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("CPU"); value: win.pctInt(win.cpuPct); swatch: win.cTeal; line: 0; brief: actPanel.brief },
                SmLegend { win: smRoot.win; label: qsTr("Memory"); value: win.pctInt(win.memPct); swatch: win.cPlum; line: 1; brief: actPanel.brief },
                SmLegend { win: smRoot.win; label: qsTr("GPU"); value: win.pctInt(win.gpuUtil); swatch: win.cLav; line: 2; brief: actPanel.brief; visible: smRoot.win.hasGpu }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") },
                         { key: "mem", color: win.cPlum, label: qsTr("Memory"), fill: false },
                         { key: "gpu", color: win.cLav, label: qsTr("GPU"), fill: false }].slice(0, smRoot.win.hasGpu ? 3 : 2)
            }
        }
        SmPanel {
            id: thrPanel
            capMin: smRoot.roomy ? leadFrame.capH : 0          // level with the list beside it, whose line carries the switch
            Layout.fillHeight: true
            Layout.preferredWidth: smRoot.roomy ? 8 : 2
            title: qsTr("THROUGHPUT")
            trailing: [
                SmLegend { win: smRoot.win; label: qsTr("Net"); value: win.hasNum(win.netRx) || win.hasNum(win.netTx) ? win.netStr((win.netRx || 0) + (win.netTx || 0)) : "—"; swatch: win.cTeal; line: 0; brief: thrPanel.brief },
                SmLegend { win: smRoot.win; label: qsTr("Disk"); value: win.hasNum(win.diskR) || win.hasNum(win.diskW) ? win.rateStr((win.diskR || 0) + (win.diskW || 0), false) : "—"; swatch: win.cAltGlow; line: 1; brief: thrPanel.brief }
            ]
            SmChart { win: smRoot.win;
                Layout.fillWidth: true
                Layout.fillHeight: true
                // T-0218: what the key tells is what is drawn, two sums; each direction has its own line on its own card
                series: Theme.mxBleed
                    ? [{ key: "net", keys: ["rx", "tx"], color: smRoot.win.cTeal, label: qsTr("Net") }, { key: "io", keys: ["dr", "dw"], color: smRoot.win.cAltGlow, label: qsTr("Disk"), fill: false }]
                    : [{ key: "rx", color: smRoot.win.cTeal, label: qsTr("Down") }, { key: "tx", color: smRoot.win.cIce, label: qsTr("Up"), fill: false },
                       { key: "dr", color: smRoot.win.cAltGlow, label: qsTr("Disk read"), fill: false }, { key: "dw", color: smRoot.win.cAlt, label: qsTr("Disk write"), fill: false }]
                yMax: 0; floorMax: 131072
                fmt: function (v) { return win.rateStr(v, false); }
            }
        }
    }
    // ── 3. heat (Top consumers in a small window), alerts, the system ─────────────────────────────────────────
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: smRoot.roomy ? 18 : 3
        spacing: Theme.s3
        SmPanel {
            Layout.fillHeight: true
            Layout.preferredWidth: 4.3          // the switch has its full width, with larger text too
            id: tcPanel
            visible: !smRoot.roomy
            capMin: smRoot.botCap          // T-0218: one row of cards, one line
            title: qsTr("TOP CONSUMERS")
            // T-0218: the switch stands under the line: in a card this narrow it took the place of the card's own name
            AppSeg {
                small: true
                options: [{ value: 0, label: qsTr("CPU") }, { value: 1, label: qsTr("Memory") }, { value: 2, label: qsTr("Disk") }, { value: 3, label: qsTr("GPU") }]
                value: win.topKind
                onSelected: function (v) { win.topKind = v; }
            }
            Item {
                id: tcRows
                visible: win.topRows.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                ColumnLayout {
                    width: parent.width
                    spacing: 0
                    Repeater {
                        model: win.topRows.slice(0, Math.max(1, Math.floor(tcRows.height / 24)))
                        Item {
                            id: tr
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            implicitHeight: 24
                            // monitor-topbars-1213: the processor bar agrees with the number beside it: full bar = one whole core, or the
                            // busiest row when a process uses more than one (the reading is the page's topShare, the stage's too)
                            readonly property var host: smRoot.win
                            readonly property real metric: tr.host.topKind === 2 ? 0 : smRoot.topShare(tr.modelData) * 100
                            readonly property int barW: Math.max(36, Math.min(90, Math.round(tr.width * 0.2)))          // a narrow row gives the name the room
                            SmRowBg { win: tr.host; anchors.fill: parent; lit: trHov.hovered }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6; anchors.rightMargin: 6
                                spacing: Theme.s3
                                SmCellText { Layout.preferredWidth: 16; text: String(tr.index + 1); dim: true; mono: true }
                                // the mark never costs the name its place: in a narrow card (a small window) the row is as it was
                                AppStage.Mark {
                                    visible: tr.width >= 340
                                    size: 16; glow: 0.26; reach: 3; glyph: "gear"; icon: tr.host.procIcon(tr.modelData); name: String(tr.modelData.name || "?")
                                }
                                SmCellText { Layout.fillWidth: true; text: String(tr.modelData.name || "?") }
                                // black look: the kit's reading bar (a track that can be seen, white light building along it)
                                MbBar {
                                    visible: Theme.mxBleed && win.topKind !== 2
                                    Layout.preferredWidth: tr.barW; Layout.preferredHeight: 4
                                    value: Math.min(1, tr.metric / 100); meter: true
                                }
                                Rectangle {
                                    visible: !Theme.mxBleed && win.topKind !== 2
                                    Layout.preferredWidth: tr.barW; Layout.preferredHeight: 4; radius: 2
                                    // polish-1207 P3: the one track token, so the consumer bars read like every other
                                    // groove in the system instead of a flat line of their own
                                    color: Theme.swaMatteTrackOff
                                    Rectangle { width: parent.width * Math.min(1, tr.metric / 100); height: parent.height; radius: 2; color: win.topKind === 1 ? win.cPlum : win.topKind === 3 ? win.cLav : win.cTeal }
                                }
                                SmCellText {
                                    Layout.preferredWidth: Theme.typePx(62)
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
                }
            }
            Text {
                visible: win.topRows.length === 0
                textFormat: Text.PlainText
                // T-0246: as the large list above — unread is said, not worn as "gathering…"
                text: win.topKind === 3
                      ? (win.readFail("gpuprocs").length ? qsTr("The GPU figures could not be read.")
                         : win.gpuProcData.ok === undefined ? qsTr("gathering…")
                         : qsTr("Nothing is using a GPU you can measure right now."))
                      : qsTr("gathering…")
                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
            Item { visible: !tcRows.visible; Layout.fillHeight: true }
        }
        // the heat of each part, warmest first; the word for the whole machine stands in the card's line
        SmPanel {
            id: heatPanel
            visible: smRoot.roomy
            capMin: smRoot.botCap
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("Thermal")
            note: smRoot.win.fansText
            level: Math.max(0, smRoot.win.heat)
            trailing: [ SmHeatPill { win: smRoot.win } ]
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: smRoot.win.tab = "Thermal" }
            Item {
                id: heatArea
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                Text {
                    visible: smRoot.heatRows.length === 0
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - 24)
                    textFormat: Text.PlainText
                    text: smRoot.win.temps.hottestReason || smRoot.win.temps.reason || qsTr("no reading")
                    color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    renderType: Theme.textCrisp
                }
                ColumnLayout {
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: Math.min(smRoot.heatRows.length, Math.max(1, Math.floor((heatArea.height + 2) / (Theme.typePx(16) + 2))))
                        SmGauge {
                            required property int index
                            readonly property var row: smRoot.heatRows[index] || null
                            win: smRoot.win
                            name: row ? row.name : ""
                            value: row ? row.c / 100 : 0
                            limit: smRoot.win.tempAlert / 100
                            reading: row ? smRoot.win.tempText(row.c) : ""
                            level: !row ? 0 : row.c >= smRoot.win.tempAlert ? 2 : row.c >= Math.min(75, smRoot.win.tempAlert - 10) ? 1 : 0
                        }
                    }
                }
            }
            Text {
                visible: smRoot.win.hottestNow !== null
                Layout.fillWidth: true
                textFormat: Text.PlainText
                // the highest and the mean of the range, and how far the warmest part is from the limit
                text: smRoot.win.hottestNow ? [smRoot.win.spanText("hot", "°", ""),
                                        smRoot.win.hottestNow.c < smRoot.win.tempAlert ? qsTr("%1° under the limit").arg(Math.round(smRoot.win.tempAlert - smRoot.win.hottestNow.c))
                                                                         : qsTr("over the limit of %1°").arg(smRoot.win.tempAlert)].filter(function (x) { return x.length; }).join(" · ")
                                     : ""
                color: FaceKit.instDim; font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
        }
        SmPanel {
            id: alPanel
            capMin: smRoot.botCap
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("ALERTS")
            // T-0218: an alert is raised once a reading has stood over its limit for a while; until then the card says that it does
            readonly property int over: smRoot.watchRows.filter(function (r) { return r.v !== null && r.v >= r.lim; }).length
            // T-0246: "all clear" is a reading, not a greeting — nothing read yet says "—"
            note: !win.everLoaded ? "—" : win.alerts.length ? qsTr("%1 active").arg(win.alerts.length) : alPanel.over > 0 ? qsTr("%1 over the limit").arg(alPanel.over) : qsTr("all clear")
            noteColor: !win.everLoaded ? FaceKit.instDim : win.anyHot ? win.cHot : win.alerts.length || alPanel.over > 0 ? win.cWarmGlow : win.cOk
            trailing: [ SmBtn { mark: qsTr("Rules"); icon: "gear"; onTapped: win.refAlertSheet.shown = true } ]
            // With room: what happened stands first (as many rows as still leave two readings their place; the rest
            // scrolls), and under it every rule as a live reading against its own limit, so the card is never a
            // sentence and an empty half. The small window shows the readings, or, once something happened, the log alone.
            ColumnLayout {
                id: alBody
                readonly property int logFit: Math.max(1, Math.floor((alBody.height - 42) / 24))
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3
                ListView {
                    id: alertRows
                    visible: win.alertLog.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: !smRoot.roomy
                    Layout.alignment: Qt.AlignTop
                    Layout.maximumHeight: Math.max(1, Math.floor((alBody.height + 2) / 24)) * 24 - 2          // whole rows; the rest scrolls
                    ScrollRail { flick: alertRows }
                    Layout.preferredHeight: smRoot.roomy ? Math.min(win.alertLog.length, alBody.logFit) * 24 - 2 : -1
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
                Item {
                    id: watchArea
                    visible: smRoot.roomy || smRoot.win.alertLog.length === 0
                    // the rows are figures against a mark; a screen reader is told what is watched in a sentence
                    Accessible.role: Accessible.StaticText
                    Accessible.name: smRoot.win.alertLog.length > 0 ? qsTr("ALERTS")
                                   : qsTr("No alerts this session. System Monitor watches CPU above %1%, memory above %2%, disks above %3% full, temperatures above %4 °C and a low battery, each held for %5 s.")
                                     .arg(smRoot.win.cpuAlert).arg(smRoot.win.memAlert).arg(smRoot.win.diskAlert).arg(smRoot.win.tempAlert).arg(smRoot.win.alertHold)
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    ColumnLayout {
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: Math.min(smRoot.watchRows.length, Math.max(0, Math.floor((watchArea.height + 2) / (Theme.typePx(16) + 2))))
                            SmGauge {
                                required property int index
                                readonly property var row: smRoot.watchRows[index] || null
                                win: smRoot.win
                                name: row ? row.name : ""
                                value: row && row.v !== null ? row.v / 100 : 0
                                limit: row ? row.lim / 100 : -1
                                reading: row && row.v !== null ? row.v.toFixed(0) + row.unit : "—"
                                aside: row && alPanel.bodyW >= Theme.typePx(220) ? "/ " + row.lim + row.unit : ""          // in a narrow card the mark on the meter says it
                                level: row ? smRoot.win.gravity(row.what, row.v) : 0
                            }
                        }
                    }
                }
            }
            // the last hour, drawn: when an alert ran, in its own colour, on a track that is the hour
            RowLayout {
                visible: smRoot.roomy
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    textFormat: Text.PlainText
                    text: "−" + smRoot.win.agoText(3600)
                    color: FaceKit.instDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                    renderType: Theme.textCrisp
                }
                Rectangle {
                    id: hourTrack
                    Layout.fillWidth: true
                    Layout.preferredHeight: 4
                    radius: 2
                    color: Theme.mxBleed ? Theme.mbTrk : Theme.swaMatteTrackOff
                    Repeater {
                        model: smRoot.alertSpans
                        Rectangle {
                            required property var modelData
                            x: Math.round(hourTrack.width * modelData.a)
                            width: Math.max(4, Math.round(hourTrack.width * (modelData.b - modelData.a)))
                            height: hourTrack.height; radius: 2
                            color: modelData.sev === "hot" ? Theme.lmBad : Theme.lmHot
                        }
                    }
                }
                Text {
                    textFormat: Text.PlainText
                    text: qsTr("now")
                    color: FaceKit.instDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                    renderType: Theme.textCrisp
                }
            }
        }
        SmPanel {
            id: sysPanel
            capMin: smRoot.botCap
            Layout.fillHeight: true
            Layout.preferredWidth: 3
            title: qsTr("SYSTEM")
            scroll: sysList; runOn: false
            Flickable {
                id: sysList
                Layout.fillWidth: true
                Layout.fillHeight: true
                // T-0218: it ends on a whole line: a line with no room is not cut through, it waits below
                Layout.alignment: Qt.AlignTop
                readonly property int pitch: 20 + sysInfoCol.spacing
                Layout.maximumHeight: Math.max(1, Math.floor((sysPanel.bodyH + sysInfoCol.spacing) / pitch)) * pitch - sysInfoCol.spacing
                clip: true
                contentWidth: width
                contentHeight: sysInfoCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: sysInfoCol
                    width: parent.width
                    spacing: smRoot.roomy ? Theme.s1 : 0
                    SmInfoLine { label: qsTr("Up for"); value: win.everLoaded ? win.durText(win.uptimeSecs) : "—" }
                    // with room, the load and what is running stand in the large reading; the card says how the processor is driven instead
                    SmInfoLine { visible: smRoot.roomy; label: qsTr("Governor"); value: smRoot.win.nn(smRoot.win.cpuInfo.governor); sub: smRoot.win.cpuInfo.epp ? String(smRoot.win.cpuInfo.epp) : "" }
                    SmInfoLine { visible: !smRoot.roomy; label: qsTr("Load 1·5·15"); value: win.load.length >= 3 ? win.load.map(function (x) { return Number(x).toFixed(2); }).join(" · ") : "—" }
                    SmInfoLine { visible: !smRoot.roomy; label: qsTr("Processes"); value: win.nproc !== null ? String(win.nproc) : "—"; sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : "" }
                    SmInfoLine {
                        label: qsTr("Battery")
                        // T-0246: "none" is a reading; before the first sample the answer is "—"
                        value: win.bat ? (win.pctInt(win.bat.pct) + " · " + win.bat.status) : !win.everLoaded ? "—" : (Sys.hasBattery ? Sys.batteryPercent + "%" : qsTr("none"))
                        sub: win.hasNum(win.batWatts) ? win.batWatts.toFixed(1) + " W" : ""
                    }
                    SmInfoLine { label: qsTr("Power"); value: (win.power.onAc === true ? qsTr("on AC") : win.power.onAc === false ? qsTr("on battery") : "—") + (win.power.profile ? " · " + win.power.profile : ""); sub: win.hasNum(win.power.pl1W) ? qsTr("cap %1 W").arg(win.power.pl1W) : "" }
                    SmInfoLine { label: qsTr("Swap"); value: !win.everLoaded ? "—" : win.mem.swapTotalKb > 0 ? win.sizeKb(win.mem.swapUsedKb) : qsTr("none"); sub: win.mem.swapTotalKb > 0 ? qsTr("of %1").arg(win.sizeKb(win.mem.swapTotalKb)) : "" }
                    SmInfoLine { label: qsTr("Kernel"); value: win.kernel }
                }
            }
        }
    }
}
