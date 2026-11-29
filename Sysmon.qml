pragma ComponentBehavior: Bound
// Nyxus Suxyn — SYSTEM MONITOR. What the machine is *doing over time*: CPU
// with its full breakdown and per-core split, scheduler counters, pressure
// stall information, memory with swap and zram, per-device disk throughput,
// per-interface network, GPU utilisation, thermals, and a process table you
// can search, sort and act on.
//
// This is the counterpart to Hardware.qml (what the machine *is*). It shares
// its chrome — AppWindow, the left tab rail, the AppCard instrument, the
// CellMeter/CellSpark materials — so the two apps read as one shell. The
// backend is sysmon-io.py, which the shell spawns once per refresh; it keeps
// its own counters on disk so every rate is a true average over the refresh
// interval rather than a quarter-second burst. See that file's header.
//
// ── HONESTY ─────────────────────────────────────────────────────────────
// The backend degrades every absent source to a null, never a zero that
// reads as real: no PSI on an old kernel, no GPU counter, per-process I/O the
// kernel refuses, inode counts a filesystem does not keep, a power limit a
// laptop does not expose. This file renders those as "—"/"unavailable", and
// a history only draws once it has real samples. A graph that shows a
// plausible line it cannot actually read is the one thing this must never do.
//
// ── COST ────────────────────────────────────────────────────────────────
// A monitor must not itself be the load. The poll Timer runs ONLY while the
// window is open (`running: win.open`), so a closed window costs nothing and
// no live timer is left in a never-unmapped window (the crash class this
// project has hit before). The charts are retained scene-graph Rectangles,
// not a Canvas, so a frame in which nothing moved does no work. The process
// table is only re-read on the Processes tab; the summary polls the light
// `snapshot` at the user's cadence.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Monitor")
    iconName: "nyxus-sysmon-gtk"
    subtitleText: win.host.length ? (win.host + " · " + win.kernel) : qsTr("System activity")
    open: Bus.sysmonOpen
    onDismissed: Bus.sysmonOpen = false
    implicitWidth: 1200
    implicitHeight: 780
    minimumSize: Qt.size(880, 580)

    // ── raw sections, exactly as sysmon-io.py names them ──────────────
    property string tab: "Overview"
    property string host: ""
    property string kernel: ""
    property string uptime: ""
    property int ncpu: 0
    property var nproc: null
    property real dt: 0
    property var cpu: ({})
    property var mem: ({})
    property var psi: ({})
    property var disk: ({})
    property var net: ({})
    property var gpu: ({})
    property var temps: ({})
    property var reasons: ({})
    property var procs: []
    property bool landed: false
    property bool everLoaded: false

    // ── process table controls ────────────────────────────────────────
    property string procFilter: ""
    property string procSort: SettingsStore.stringValue("app_mon_proc_sort", "cpu")
    property bool procActiveOnly: false
    property int selPid: 0
    property string actMsg: ""
    property string actVerb: ""

    // ── convenience readouts (guarded — a missing field stays absent) ──
    readonly property var split: win.cpu.split || ({})
    readonly property var zram: win.mem.zram || ({})
    readonly property var conns: win.net.conns || ({})
    readonly property var hottest: win.temps.hottest || null
    readonly property var devList: (win.disk.devices || [])
    readonly property var fsList: (win.disk.fs || [])
    readonly property var ifaceList: (win.net.ifaces || [])
    readonly property var cores: (win.cpu.cores || [])
    readonly property var load: (win.cpu.load || [])
    readonly property var cpuPct: win.numOrNull(win.cpu.pct)
    readonly property var memPct: win.numOrNull(win.mem.pct)
    readonly property var swapPct: win.numOrNull(win.mem.swapPct)
    readonly property var netRx: win.numOrNull(win.net.rxBps)
    readonly property var netTx: win.numOrNull(win.net.txBps)
    readonly property var diskR: win.numOrNull(win.disk.rBps)
    readonly property var diskW: win.numOrNull(win.disk.wBps)
    readonly property bool hasGpu: !!(win.gpu && win.gpu.present)
    readonly property var gpuUtil: win.numOrNull(win.gpu.utilPct)
    readonly property var cpuTempC: (win.temps && win.temps.cpuC !== undefined && win.temps.cpuC !== null)
                                    ? Number(win.temps.cpuC) : null
    readonly property var ioPsi: (win.psi && win.psi.io) ? win.psi.io : null
    readonly property var memPsi: (win.psi && win.psi.memory) ? win.psi.memory : null
    readonly property var cpuPsi: (win.psi && win.psi.cpu) ? win.psi.cpu : null
    readonly property real diskBusy: {
        var m = 0;
        for (var i = 0; i < win.devList.length; i++)
            if (win.hasNum(win.devList[i].busyPct))
                m = Math.max(m, Number(win.devList[i].busyPct));
        return win.devList.length ? m : null;
    }

    // ── settings ──────────────────────────────────────────────────────
    readonly property real refreshSecs: Math.max(1, SettingsStore.numberValue("app_mon_refresh_secs", 2))
    readonly property int pollMs: Math.round(win.refreshSecs * 1000)
    readonly property int graphSpan: SettingsStore.numberValue("app_mon_graph_span", 60)
    readonly property bool perCore: SettingsStore.boolValue("app_mon_per_core", true)
    readonly property bool netBits: SettingsStore.stringValue("app_mon_net_unit", "byte/s") === "bit/s"
    readonly property int procLimit: Math.round(SettingsStore.numberValue("app_mon_proc_limit", 160))
    readonly property real cpuAlert: SettingsStore.numberValue("app_mon_cpu_alert", 90)
    readonly property real memAlert: SettingsStore.numberValue("app_mon_mem_alert", 85)
    readonly property real tempAlert: SettingsStore.numberValue("app_mon_temp_alert", 85)
    // Samples needed to cover the requested span at the current cadence. The
    // charts bin down to their own pixel width, so a generous cap costs only
    // array memory, not draw time; clamp keeps it sane across extreme settings.
    readonly property int histCap: Math.max(20, Math.min(600, Math.round(win.graphSpan / win.refreshSecs)))

    // ── palette ───────────────────────────────────────────────────────
    readonly property color accentIce: Theme.tokenAccentPrimary
    readonly property color accentHair: Theme.tokenAccentHairline
    readonly property color accentFocus: Theme.tokenAccentInteractive
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property color calm: Theme.paintLayers.glacier[5]
    readonly property color busyTone: Theme.goldGlow

    // ── helpers ───────────────────────────────────────────────────────
    function io() {
        return (Quickshell.env("HOME") || "") + "/.config/quickshell/sysmon-io.py";
    }
    function kick(proc) {
        proc.running = false;
        proc.running = true;
    }
    // QA 2026-11-20: kicking a snapshot that was still running killed it
    // mid-write, and the truncated JSON logged "snapshot parse failed".
    // A refresh during a run now waits for it and runs once more after.
    property bool snapPending: false
    function refresh() {
        if (snap.running) {
            win.snapPending = true;
            return;
        }
        win.kick(snap);
    }
    function land() {
        var want = SettingsStore.stringValue("app_mon_default_tab", "Overview");
        var ok = false;
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === want)
                ok = true;
        win.tab = ok ? want : "Overview";
        win.landed = true;
    }
    function hasNum(v) {
        return v !== null && v !== undefined && v !== "" && !isNaN(Number(v));
    }
    function numOrNull(v) {
        return win.hasNum(v) ? Number(v) : null;
    }
    function reason(key, fallback) {
        if (win.reasons && win.reasons[key])
            return String(win.reasons[key]);
        return fallback && fallback.length ? fallback : qsTr("source did not report a reason");
    }
    function unavailable(key, fallback) {
        return qsTr("unavailable — %1").arg(win.reason(key, fallback));
    }
    function valueOrUnavailable(v, decimals, key, fallback) {
        if (!win.hasNum(v))
            return qsTr("unavailable");
        return Number(v).toFixed(decimals);
    }
    function statusFor(v, key, fallback) {
        return win.hasNum(v) ? "" : win.unavailable(key, fallback);
    }
    // Null/absent → em dash. This is the honest-degradation primitive: a
    // source the backend could not read arrives as null and must READ as
    // absent, never as a zero the user would trust.
    function nn(v) {
        return (v === null || v === undefined || v === "") ? "—" : v;
    }
    function pctInt(v) {
        return win.hasNum(v) ? (Number(v).toFixed(0) + "%") : qsTr("unavailable");
    }
    function pct1(v) {
        return win.hasNum(v) ? (Number(v).toFixed(1) + "%") : qsTr("unavailable");
    }
    // Thousands separators for counts that get large (context switches,
    // interrupts). Kept plain so the number stays a number.
    function kilo(v) {
        var n = Math.round(Number(v) || 0);
        if (n < 1000)
            return String(n);
        if (n < 1000000)
            return (n / 1000).toFixed(n < 10000 ? 1 : 0) + "k";
        return (n / 1000000).toFixed(1) + "M";
    }
    function gib(kb) {
        if (!win.hasNum(kb))
            return qsTr("unavailable");
        var x = Number(kb) / (1024 * 1024);
        return x.toFixed(x >= 100 ? 0 : 1);
    }
    function mib(kb) {
        if (!win.hasNum(kb))
            return qsTr("unavailable");
        var x = Number(kb) / 1024;
        if (x >= 1024)
            return (x / 1024).toFixed(1) + " GiB";
        return x.toFixed(0) + " MiB";
    }
    // A byte OR bit rate, honouring the app_mon_net_unit setting. Disk always
    // passes asBits=false; network passes win.netBits.
    function rateStr(bps, asBits) {
        if (!win.hasNum(bps))
            return qsTr("unavailable");
        var v = Number(bps) * (asBits ? 8 : 1);
        var suf = asBits ? ["bit/s", "kbit/s", "Mbit/s", "Gbit/s"]
                         : ["B/s", "KB/s", "MB/s", "GB/s"];
        var i = 0;
        while (v >= 1000 && i < suf.length - 1) {
            v /= 1000;
            i++;
        }
        return v.toFixed(v >= 100 || i === 0 ? 0 : 1) + " " + suf[i];
    }
    function netStr(bps) {
        return win.rateStr(bps, win.netBits);
    }
    function startText(epoch) {
        if (!epoch)
            return "—";
        var d = new Date(Number(epoch) * 1000);
        var now = new Date();
        var sameDay = d.toDateString() === now.toDateString();
        var hh = ("0" + d.getHours()).slice(-2);
        var mm = ("0" + d.getMinutes()).slice(-2);
        if (sameDay)
            return hh + ":" + mm;
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + hh + ":" + mm;
    }
    function stateColor(st) {
        var s = String(st || "");
        if (s === "R")
            return Theme.paintLayers.glacier[5];
        if (s === "D")
            return Theme.goldGlow;
        if (s === "Z")
            return Theme.paintLayers.magma[5];
        return FaceKit.instDim;
    }
    // Band a raw load/temperature reading the same way CellMeter does, so a
    // number beside a meter agrees with the meter's colour.
    function bandColor(v) {
        var n = win.hasNum(v) ? Number(v) : 0;
        return n < 60 ? win.calm : (n < 85 ? win.busyTone : win.magma);
    }

    // ── retained history ──────────────────────────────────────────────
    // Each is a rolling window of the last `histCap` samples, newest last.
    // Percentages feed CellSpark at its default scale of 100; the unbounded
    // rates (bytes/s) feed it with maxValue:0 + banded:false so they scale to
    // their own peak. A series stays EMPTY until the first real sample, so a
    // freshly opened window shows nothing rather than a flat fake line.
    property var cpuHist: []
    property var memHist: []
    property var swapHist: []
    property var gpuHist: []
    property var gpuTempHist: []
    property var cpuTempHist: []
    property var diskBusyHist: []
    property var ioPsiHist: []
    property var netRxHist: []
    property var netTxHist: []
    property var diskRHist: []
    property var diskWHist: []
    property var loadHist: []

    function _push(arr, v) {
        var a = arr.slice();
        a.push(v);
        if (a.length > win.histCap)
            a = a.slice(a.length - win.histCap);
        return a;
    }
    function _trim(arr) {
        return arr.length > win.histCap ? arr.slice(arr.length - win.histCap) : arr;
    }
    onHistCapChanged: {
        win.cpuHist = win._trim(win.cpuHist);
        win.memHist = win._trim(win.memHist);
        win.swapHist = win._trim(win.swapHist);
        win.gpuHist = win._trim(win.gpuHist);
        win.gpuTempHist = win._trim(win.gpuTempHist);
        win.cpuTempHist = win._trim(win.cpuTempHist);
        win.diskBusyHist = win._trim(win.diskBusyHist);
        win.ioPsiHist = win._trim(win.ioPsiHist);
        win.netRxHist = win._trim(win.netRxHist);
        win.netTxHist = win._trim(win.netTxHist);
        win.diskRHist = win._trim(win.diskRHist);
        win.diskWHist = win._trim(win.diskWHist);
        win.loadHist = win._trim(win.loadHist);
    }
    // Fold one parsed snapshot into the live state and push every history.
    // Only real readings are pushed: a null GPU/temp/PSI leaves its series
    // untouched so the chart never gains a fabricated point.
    function ingest(j) {
        win.host = j.host || win.host;
        win.kernel = j.kernel || win.kernel;
        win.uptime = j.uptime || "";
        win.ncpu = j.ncpu || win.ncpu;
        win.nproc = (j.nproc === undefined || j.nproc === null) ? null : Number(j.nproc);
        win.dt = Number(j.dt) || 0;
        win.cpu = j.cpu || ({});
        win.mem = j.mem || ({});
        win.psi = j.psi || ({});
        win.disk = j.disk || ({});
        win.net = j.net || ({});
        win.gpu = j.gpu || ({});
        win.temps = j.temps || ({});
        win.reasons = j.reasons || ({});
        if (j.procs !== undefined && j.procs !== null)
            win.procs = j.procs;

        if (win.hasNum(win.cpuPct))
            win.cpuHist = win._push(win.cpuHist, win.cpuPct);
        if (win.hasNum(win.memPct))
            win.memHist = win._push(win.memHist, win.memPct);
        if (win.hasNum(win.swapPct))
            win.swapHist = win._push(win.swapHist, win.swapPct);
        if (win.hasNum(win.diskBusy))
            win.diskBusyHist = win._push(win.diskBusyHist, win.diskBusy);
        if (win.hasNum(win.netRx))
            win.netRxHist = win._push(win.netRxHist, win.netRx);
        if (win.hasNum(win.netTx))
            win.netTxHist = win._push(win.netTxHist, win.netTx);
        if (win.hasNum(win.diskR))
            win.diskRHist = win._push(win.diskRHist, win.diskR);
        if (win.hasNum(win.diskW))
            win.diskWHist = win._push(win.diskWHist, win.diskW);
        if (win.load.length > 0)
            win.loadHist = win._push(win.loadHist, Number(win.load[0]));
        if (win.cpuTempC !== null)
            win.cpuTempHist = win._push(win.cpuTempHist, win.cpuTempC);
        if (win.ioPsi && win.ioPsi.some10 !== undefined && win.ioPsi.some10 !== null)
            win.ioPsiHist = win._push(win.ioPsiHist, Number(win.ioPsi.some10) || 0);
        if (win.hasGpu) {
            if (win.hasNum(win.gpuUtil))
                win.gpuHist = win._push(win.gpuHist, win.gpuUtil);
            if (win.gpu.tempC !== undefined && win.gpu.tempC !== null)
                win.gpuTempHist = win._push(win.gpuTempHist, Number(win.gpu.tempC) || 0);
        }
        win.everLoaded = true;
    }

    // ── derived model ─────────────────────────────────────────────────
    readonly property var tabs: {
        var t = [
            { id: "Overview", label: qsTr("Overview") },
            { id: "Processes", label: qsTr("Processes") },
            { id: "CPU", label: qsTr("CPU") },
            { id: "Memory", label: qsTr("Memory") },
            { id: "Storage", label: qsTr("Storage") },
            { id: "Network", label: qsTr("Network") },
            { id: "Thermal", label: qsTr("Thermal") },
            { id: "GPU", label: qsTr("GPU") }
        ];
        return t;
    }

    // Only genuinely-wrong conditions raise a chip. "hot" is magma, "warn" is
    // gold; nothing here fires on a number the user has not asked to watch.
    readonly property var alerts: {
        var a = [];
        if (win.everLoaded) {
            if (win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert)
                a.push({ label: qsTr("CPU %1%").arg(win.cpuPct.toFixed(0)), sev: "hot" });
            if (win.hasNum(win.memPct) && win.memPct >= win.memAlert)
                a.push({ label: qsTr("Memory %1%").arg(win.memPct.toFixed(0)), sev: win.memPct >= 95 ? "hot" : "warn" });
            if (win.hasNum(win.swapPct) && win.swapPct >= 50)
                a.push({ label: qsTr("Swap %1%").arg(win.swapPct.toFixed(0)), sev: "warn" });
            for (var i = 0; i < win.fsList.length; i++) {
                var f = win.fsList[i];
                if (Number(f.pct) >= 90)
                    a.push({ label: qsTr("%1 %2%").arg(f.mount).arg(Number(f.pct).toFixed(0)), sev: "hot" });
                else if (Number(f.pct) >= 80)
                    a.push({ label: qsTr("%1 %2%").arg(f.mount).arg(Number(f.pct).toFixed(0)), sev: "warn" });
            }
            if (win.ioPsi && win.ioPsi.some10 !== null && win.ioPsi.some10 !== undefined) {
                var iop = Number(win.ioPsi.some10) || 0;
                if (iop >= 60)
                    a.push({ label: qsTr("I/O stall %1%").arg(iop.toFixed(0)), sev: "hot" });
                else if (iop >= 40)
                    a.push({ label: qsTr("I/O stall %1%").arg(iop.toFixed(0)), sev: "warn" });
            }
            if (win.hottest && win.hasNum(win.hottest.c) && Number(win.hottest.c) >= win.tempAlert)
                a.push({ label: qsTr("%1 %2°").arg(win.hottest.name).arg(Number(win.hottest.c).toFixed(0)), sev: "hot" });
        }
        return a;
    }
    readonly property var gaps: {
        var g = [];
        if (win.everLoaded) {
            if (!win.hasNum(win.cpuPct))
                g.push(win.unavailable("cpu", win.cpu.reason || "CPU counters are not readable"));
            if (!(win.mem && win.mem.available))
                g.push(win.unavailable("memory", win.mem.reason || "memory counters are not readable"));
            if (!win.psi || win.psi.available === false)
                g.push(win.unavailable("psi", win.psi && win.psi.reason ? win.psi.reason : "pressure stall information is unavailable"));
            if (!win.hasGpu)
                g.push(win.unavailable("gpu", win.gpu && win.gpu.reason ? win.gpu.reason : "GPU utilisation is unavailable"));
            if (!win.temps || win.temps.available === false)
                g.push(win.unavailable("temps", win.temps && win.temps.reason ? win.temps.reason : "thermal sensors are unavailable"));
            if (win.disk && win.disk.ratesReason)
                g.push(win.unavailable("diskRates", win.disk.ratesReason));
            if (win.net && win.net.ratesReason)
                g.push(win.unavailable("netRates", win.net.ratesReason));
        }
        return g;
    }
    readonly property bool anyHot: {
        for (var i = 0; i < win.alerts.length; i++)
            if (win.alerts[i].sev === "hot")
                return true;
        return false;
    }

    // CPU time composition, already summing to ~100 in the backend split.
    readonly property var cpuParts: {
        var s = win.split;
        if (!s || !win.hasNum(s.idle))
            return [];
        return [
            { key: "user", val: Number(s.user) || 0, color: win.accentIce },
            { key: "sys", val: Number(s.system) || 0, color: win.busyTone },
            { key: "nice", val: Number(s.nice) || 0, color: Theme.tokenAccentDeep },
            { key: "iowait", val: Number(s.iowait) || 0, color: win.magma },
            { key: "irq", val: (Number(s.irq) || 0) + (Number(s.steal) || 0), color: Theme.paintLayers.magma[3] },
            { key: "idle", val: Math.max(0, Number(s.idle) || 0), color: Theme.soften(win.accentHair, 0.55) }
        ];
    }
    // Memory composition as classic four parts that sum to total.
    readonly property var memParts: {
        var m = win.mem;
        if (!m || !win.hasNum(m.totalKb))
            return [];
        var total = Number(m.totalKb) || 1;
        var free = Number(m.freeKb) || 0;
        var buf = Number(m.buffersKb) || 0;
        var cache = Number(m.cachedKb) || 0;
        var app = Math.max(0, total - free - buf - cache);
        return [
            { key: "used", val: app / total * 100, color: win.accentIce },
            { key: "cache", val: cache / total * 100, color: win.busyTone },
            { key: "buffers", val: buf / total * 100, color: Theme.tokenAccentDeep },
            { key: "free", val: free / total * 100, color: Theme.soften(win.accentHair, 0.55) }
        ];
    }

    readonly property var shownProcs: {
        var q = win.procFilter.trim().toLowerCase();
        var src = win.procs || [];
        var out = [];
        for (var i = 0; i < src.length; i++) {
            var p = src[i];
            if (win.procActiveOnly && p.state !== "R" && p.state !== "D")
                continue;
            if (q.length) {
                var hay = (String(p.name) + " " + String(p.pid) + " "
                           + String(p.user) + " " + String(p.cmd)).toLowerCase();
                if (hay.indexOf(q) < 0)
                    continue;
            }
            out.push(p);
        }
        var key = win.procSort;
        out.sort(function (a, b) {
            if (key === "name") {
                var an = String(a.name).toLowerCase();
                var bn = String(b.name).toLowerCase();
                return an < bn ? -1 : (an > bn ? 1 : 0);
            }
            if (key === "pid")
                return (a.pid || 0) - (b.pid || 0);
            if (key === "mem")
                return (b.rssKb || 0) - (a.rssKb || 0);
            if (key === "io")
                return ((Number(b.rBps) || 0) + (Number(b.wBps) || 0))
                     - ((Number(a.rBps) || 0) + (Number(a.wBps) || 0));
            return (b.cpu || 0) - (a.cpu || 0);
        });
        return out;
    }
    ListModel { id: procModel }
    function _procRow(p) {
        var c = Number(p.cpu), rb = Number(p.rBps), wb = Number(p.wBps);
        return {
            pid: Number(p.pid) || 0, name: String(p.name || ""), cmd: String(p.cmd || ""),
            user: String(p.user || ""), state: String(p.state || ""), stateName: String(p.stateName || ""),
            cpu: (p.cpu === null || p.cpu === undefined || isNaN(c)) ? -1 : c,
            rssKb: Number(p.rssKb) || 0,
            rBps: (p.rBps === null || p.rBps === undefined || isNaN(rb)) ? -1 : rb,
            wBps: (p.wBps === null || p.wBps === undefined || isNaN(wb)) ? -1 : wb,
            ioReason: String(p.ioReason || "")
        };
    }
    // Reconcile procModel with shownProcs by PID: drop rows that are gone, move/insert the
    // rest into order, and `set` only the fields that changed (ListModel skips equal values).
    function syncProcs() {
        if (win.tab !== "Processes" || !win.open) {
            if (procModel.count) procModel.clear();
            return;
        }
        var src = win.shownProcs, want = {}, i, j;
        for (i = 0; i < src.length; i++) want[src[i].pid] = true;
        for (i = procModel.count - 1; i >= 0; i--)
            if (!want[procModel.get(i).pid]) procModel.remove(i);
        for (i = 0; i < src.length; i++) {
            var row = win._procRow(src[i]);
            if (i < procModel.count && procModel.get(i).pid === row.pid) {
                procModel.set(i, row);
                continue;
            }
            var found = -1;
            for (j = i + 1; j < procModel.count; j++)
                if (procModel.get(j).pid === row.pid) { found = j; break; }
            if (found >= 0) { procModel.move(found, i, 1); procModel.set(i, row); }
            else procModel.insert(i, row);
        }
        while (procModel.count > src.length) procModel.remove(procModel.count - 1);
    }
    onShownProcsChanged: win.syncProcs()
    onTabChanged: win.syncProcs()
    readonly property var selProc: {
        if (!win.selPid)
            return null;
        for (var i = 0; i < win.procs.length; i++)
            if (win.procs[i].pid === win.selPid)
                return win.procs[i];
        return null;
    }

    // ── lifecycle ─────────────────────────────────────────────────────
    onOpenChanged: {
        if (win.open) {
            win.refresh();
        } else {
            // Drop the process table when hidden so a closed window holds no
            // stale 160-row model, and reset landing so the next open honours
            // the default-tab setting again.
            win.landed = false;
            win.procs = [];
        }
    }
    onTabsChanged: {
        if (!win.open)
            return;
        var ok = false;
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === win.tab)
                ok = true;
        if (!ok)
            win.tab = "Overview";
    }

    Timer {
        interval: win.pollMs
        running: win.open
        repeat: true
        onTriggered: win.refresh()
    }

    IpcHandler {
        target: "sysmon"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.sysmonOpen = true;
            win.refresh();
            return "sysmon";
        }
        function dismiss(): string { Bus.sysmonOpen = false; return "hidden"; }
        // test hooks (drive the Processes tab without a pointer)
        function selectPid(pid: string): string { win.tab = "Processes"; win.selPid = Number(pid); return String(win.selPid); }
        function askAction(kind: string): string { win.askAction(kind); return ask.shown ? ask.title : "no-sheet"; }
        function sortBy(k: string): string { win.procSort = k; return k; }
        function procState(): string { var a = []; for (var i = 0; i < Math.min(4, procModel.count); i++) a.push(procModel.get(i).pid + ":" + procModel.get(i).cpu.toFixed(1)); return "n=" + procModel.count + " sel=" + win.selPid + " first=" + a.join(",") + " selProc=" + (win.selProc ? win.selProc.pid : "none"); }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
    }

    // The full reading with the process table. QML always calls `snapshot`
    // (never `metrics`) so the per-process CPU% delta and the aggregate share
    // one interval — see sysmon-io.py's header on why that matters.
    Process {
        id: snap
        running: false
        command: ["python3", win.io(), "snapshot",
                  String(win.tab === "Processes" ? win.procLimit : 48)]
        onExited: {
            if (win.snapPending) {
                win.snapPending = false;
                win.kick(snap);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j || j.ok === false)
                        return;
                    win.ingest(j);
                    if (!win.landed)
                        win.land();
                } catch (e) {
                    console.warn("[Sysmon] snapshot parse failed: " + e);
                }
            }
        }
    }

    // Kill / signal / renice. The command is rewritten per call because the
    // pid and verb vary; actions return {ok, error} and we surface the error
    // verbatim ("denied"/"gone"/"refused") rather than pretending it worked.
    Process {
        id: act
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok)
                        win.actMsg = win.actVerb + qsTr(" — done");
                    else
                        win.actMsg = win.actVerb + " — " + (j && j.error ? j.error : qsTr("failed"));
                } catch (e) {
                    win.actMsg = win.actVerb + qsTr(" — no response");
                }
                win.selPid = 0;
                win.refresh();
            }
        }
    }
    function doAction(args, verb) {
        win.actVerb = verb;
        act.command = ["python3", win.io()].concat(args);
        win.kick(act);
    }
    // ── ask before acting (fix-apps) ──────────────────────────────────
    // Every signal / renice is confirmed first, with the process name and PID
    // on the sheet. "End task" = TERM (polite); "Force quit" = KILL (cannot be
    // refused, loses unsaved work). Parts of the running desktop get a second,
    // louder warning.
    readonly property var criticalNames: ["hyprland", "start-hyprland", "qs", "quickshell", "systemd",
        "nyxus-shell-supervisor", "greetd", "sddm", "dbus-daemon", "dbus-broker", "systemd-logind",
        "pipewire", "wireplumber", "xdg-desktop-portal-hyprland", "nyxus-supervisor"]
    function isCritical(p) {
        if (!p) return false;
        var n = String(p.name || "").toLowerCase();
        var c = String(p.cmd || "").toLowerCase();
        for (var i = 0; i < win.criticalNames.length; i++)
            if (n === win.criticalNames[i]) return true;
        return c.indexOf("nyxus-shell-supervisor") >= 0 || c.indexOf("quickshell") >= 0
               || c.indexOf("hyprland") >= 0 && c.indexOf("hyprctl") < 0 && n.indexOf("hypr") === 0;
    }
    function procLabel(p) {
        return p ? (String(p.name || "?") + "  (PID " + p.pid + ")") : "";
    }
    // kind: term | kill | hup | nice5 | nice0
    function askAction(kind) {
        var p = win.selProc;
        if (!p || win.selPid <= 1) return;
        var pid = String(p.pid), lbl = win.procLabel(p);
        var spec = { detail: lbl, cancelLabel: qsTr("Keep running") };
        var args, verb;
        if (kind === "term") {
            spec.title = qsTr("End this task?");
            spec.body = qsTr("It will be asked to close. Unsaved work in it may be lost. If it does not respond you can Force quit it afterwards.");
            spec.choices = [{ id: "go", label: qsTr("End task") }, { id: "force", label: qsTr("Force quit"), danger: true }];
            spec.defaultId = "go";
        } else if (kind === "kill") {
            spec.title = qsTr("Force quit this task?");
            spec.body = qsTr("It is stopped immediately and cannot save anything. Use End task first if you can.");
            spec.choices = [{ id: "force", label: qsTr("Force quit"), danger: true }];
            spec.defaultId = "";
            spec.cancelLabel = qsTr("Keep running");
        } else if (kind === "hup") {
            spec.title = qsTr("Send a reload signal?");
            spec.body = qsTr("HUP asks the program to re-read its settings. Some programs quit instead.");
            spec.choices = [{ id: "go", label: qsTr("Send reload") }];
            spec.defaultId = "go";
        } else {
            var nv = kind === "nice5" ? 5 : 0;
            spec.title = nv === 0 ? qsTr("Give it normal priority?") : qsTr("Give it lower priority?");
            spec.body = nv === 0 ? qsTr("It will compete for the processor like any normal program.")
                                 : qsTr("It will yield to other programs, so it may run slower.");
            spec.choices = [{ id: "go", label: qsTr("Change priority") }];
            spec.defaultId = "go";
        }
        if (kind !== "nice5" && kind !== "nice0" && win.isCritical(p))
            spec.warn = qsTr("This is part of your running desktop. Ending it can close every window or log you out.");
        ask.show(spec, function (id) {
            if (id === "") return;
            var sig = (kind === "kill" || id === "force") ? "KILL" : (kind === "hup" ? "HUP" : "TERM");
            var finish = function () {
                if (kind === "nice5") win.doAction(["renice", pid, "5"], qsTr("Priority of %1 lowered").arg(lbl));
                else if (kind === "nice0") win.doAction(["renice", pid, "0"], qsTr("Priority of %1 set to normal").arg(lbl));
                else win.doAction([sig === "KILL" ? "kill" : "signal", pid, sig],
                                  (sig === "KILL" ? qsTr("Force quit %1") : (sig === "HUP" ? qsTr("Reload sent to %1") : qsTr("End task sent to %1"))).arg(lbl));
            };
            if (spec.warn && spec.warn.length && kind !== "nice5" && kind !== "nice0") {
                ask.show({ title: qsTr("Really end %1?").arg(String(p.name || pid)), detail: lbl,
                           body: qsTr("This runs your desktop. If it stops, windows close and you may have to sign in again."),
                           warn: qsTr("This cannot be undone."),
                           choices: [{ id: "yes", label: qsTr("Yes, end it"), danger: true }], defaultId: "",
                           cancelLabel: qsTr("No, keep it running") },
                         function (id2) { if (id2 === "yes") finish(); });
            } else finish();
        });
    }
    function procIoText(p) {
        if (!p)
            return win.unavailable("processes", "no process selected");
        if (win.hasNum(p.rBps) || win.hasNum(p.wBps))
            return "↓ " + win.rateStr(p.rBps || 0, false) + "  ↑ " + win.rateStr(p.wBps || 0, false);
        return win.unavailable("processIo", p.ioReason || "per-process /proc I/O is not readable");
    }
    function loadText() {
        if (win.load.length >= 3)
            return Number(win.load[0]).toFixed(2) + " · " + Number(win.load[1]).toFixed(2) + " · " + Number(win.load[2]).toFixed(2);
        return win.unavailable("load", "load averages are not readable");
    }
    function ifaceSpeedText(iface) {
        if (iface && win.hasNum(iface.speedMbps) && Number(iface.speedMbps) > 0)
            return String(iface.speedMbps) + " Mb/s";
        return win.unavailable("ifaceSpeed", iface && iface.speedReason ? iface.speedReason : "interface speed is not exposed by sysfs");
    }
    function connText() {
        if (win.conns && win.conns.available !== false)
            return qsTr("est %1 · listen %2 · wait %3")
                   .arg(win.conns.established || 0).arg(win.conns.listen || 0).arg(win.conns.timewait || 0);
        return win.unavailable("connections", win.conns && win.conns.reason ? win.conns.reason : "TCP tables are not readable");
    }
    function tempText(c) {
        return win.hasNum(c) ? (Number(c).toFixed(1) + "°C") : qsTr("unavailable");
    }
    function primaryFsText() {
        if (win.hasNum(win.disk.pct))
            return win.gib(win.disk.usedKb) + " / " + win.gib(win.disk.totalKb) + " GiB";
        return win.unavailable("filesystems", win.disk.reason || "no filesystem summary");
    }

    // ── components ────────────────────────────────────────────────────
    // The left-rail tab, identical in behaviour to Hardware's so the two
    // apps navigate the same way.
    component TabChip: AppNav {
        id: chip
        property string tid: ""
        property string label2: ""
        property string badge: ""
        property string badgeSev: "warn"
        label: chip.label2
        count: chip.badge
        current: win.tab === chip.tid
        icon: ({ Overview: "apps", Processes: "list", CPU: "chip", Memory: "layers", Storage: "disk",
                 Network: "net", Thermal: "temp", GPU: "display" })[chip.tid] || "chip"
        onTapped: win.tab = chip.tid
    }

    // A small pill toggle/action button, from Hardware's IceBtn but honouring
    // `enabled` so a disabled sort/action greys out honestly.
    component Btn: SetButton {
        id: ib
        signal tapped()
        small: true
        ghost: !ib.primary
        onClicked: ib.tapped()
    }

    // Alert pill: gold for warn, magma for hot. Only ever shown for a real
    // condition (see `alerts`).
    component AlertChip: SetPill {
        id: al
        property string label: ""
        property string sev: "warn"
        text: al.label
        level: al.sev === "hot" ? 2 : 1
    }

    // The glass instrument card, reproducing AppCard's recipe but taller and
    // carrying a CellSpark history so the summary strip is dense, not a row of
    // single numbers. Tapping it jumps to the matching tab.
    component Instrument: Item {
        id: inst
        property string kicker: ""
        property string value: ""
        property string unit: ""
        property string telemetry: ""
        property string pipKind: "off"
        property bool live: false
        property string tid: ""
        property var samples: []
        property real sampleMax: 100
        property bool sampleBanded: true
        property color samplePlain: Theme.paintLayers.glacier[5]
        property string emptyText: qsTr("gathering…")
        readonly property bool hot: instHov.hovered
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: 132
        implicitWidth: 200
        clip: true
        scale: instTap.pressed ? 0.99 : (instHov.hovered ? 1.01 : 1.0)
        Behavior on scale {
            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
        }
        HoverHandler { id: instHov; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: instTap
            onTapped: {
                if (inst.tid.length)
                    win.tab = inst.tid;
            }
        }
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamferTile
            edge: inst.hot ? FaceKit.instLine : FaceKit.instLineSoft
            fill: inst.hot ? FaceKit.instWashHot : FaceKit.instWash
        }
        Item {
            anchors.fill: parent
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    StatusPip {
                        kind: inst.pipKind
                        pulse: inst.live
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: inst.kicker
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: inst.telemetry.length > 0
                        text: inst.telemetry
                        color: FaceKit.instMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        Layout.maximumWidth: 108
                        clip: true
                    }
                }
                Row {
                    spacing: 6
                    Layout.fillWidth: true
                    clip: true
                    SetNum {
                        id: instVal
                        text: inst.value
                        size: Theme.instTRead
                        weight: Font.Bold
                        lineHeight: 24
                    }
                    Text {
                        renderType: Theme.textCrisp
                        id: instUnit
                        anchors.bottom: parent.bottom
                        visible: inst.unit.length > 0
                        text: inst.unit
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                }
                Item { Layout.fillHeight: true; Layout.fillWidth: true }
                SetSpark {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 24
                    visible: inst.samples.length > 1
                    values: inst.samples
                    lo: 0
                    hi: inst.sampleMax
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: inst.samples.length === 0
                    text: inst.emptyText
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                }
            }
        }
    }

    // A framed region for tables and breakdowns. Header row + a fill body the
    // caller pours content into. `fillBody` lets a caller opt the body into
    // filling the panel's height (tables) vs sizing to content (stat grids).
    component Panel: Item {
        id: pnl
        property string title: ""
        property string hint: ""
        property string hintSev: "muted"
        default property alias content: pbody.data
        Layout.fillWidth: true
        implicitHeight: pcol.implicitHeight + 2 * Theme.s5
        clip: true
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: FaceKit.instLineSoft
            fill: FaceKit.a(Theme.void_, 0.34)
        }
        ColumnLayout {
            id: pcol
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: pnl.title.length > 0 || pnl.hint.length > 0
                Text {
                    renderType: Theme.textCrisp
                    text: pnl.title
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                    elide: Text.ElideRight
                    clip: true
                }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    visible: pnl.hint.length > 0
                    text: pnl.hint
                    color: pnl.hintSev === "hot" ? win.magma
                         : pnl.hintSev === "warn" ? win.busyTone : FaceKit.instMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    Layout.maximumWidth: 220
                    clip: true
                }
            }
            ColumnLayout {
                id: pbody
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3
            }
        }
    }

    // Label · segmented meter · readout, in one aligned row.
    component Meter: Item {
        id: mt
        property string label: ""
        property real value: 0
        property string readout: ""
        property bool useOverride: false
        property color overrideColor: "transparent"
        property int labelW: 92
        Layout.fillWidth: true
        implicitHeight: 20
        RowLayout {
            anchors.fill: parent
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: mt.labelW
                Layout.maximumWidth: mt.labelW
                text: mt.label
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                clip: true
            }
            SetPips {
                Layout.fillWidth: true
                Layout.preferredHeight: Theme.instPipH
                Layout.alignment: Qt.AlignVCenter
                frac: Math.max(0, Math.min(1, mt.value))
                hot: !mt.useOverride && mt.value >= 0.85
                on: mt.useOverride ? mt.overrideColor : FaceKit.instAcc
            }
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: 78
                Layout.maximumWidth: 78
                text: mt.readout
                color: Theme.text
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                clip: true
            }
        }
    }

    // A compact labelled statistic for the dense grids.
    component StatCell: Item {
        id: sc
        property string label: ""
        property string value: ""
        property string sub: ""
        property color valueColor: Theme.text
        Layout.fillWidth: true
        implicitHeight: scCol.implicitHeight
        ColumnLayout {
            id: scCol
            width: parent.width
            spacing: 1
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sc.label
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sc.value
                color: sc.valueColor
                font.family: Theme.fNum
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: sc.sub.length > 0
                text: sc.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
                clip: true
            }
        }
    }

    component InfoLine: Item {
        id: il
        property string label: ""
        property string value: ""
        property string sub: ""
        property color valueColor: Theme.text
        Layout.fillWidth: true
        implicitHeight: Math.max(24, ilRow.implicitHeight)
        RowLayout {
            id: ilRow
            anchors.fill: parent
            spacing: Theme.s3
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: 118
                Layout.maximumWidth: 118
                text: il.label
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: il.value
                color: il.valueColor
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                clip: true
            }
            Text {
                renderType: Theme.textCrisp
                visible: il.sub.length > 0
                Layout.maximumWidth: 220
                text: il.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
                clip: true
            }
        }
    }

    // Legend swatch + label + value, for the stacked-bar keys.
    component Legend: RowLayout {
        id: lg
        property string label: ""
        property string value: ""
        property color swatch: win.accentIce
        spacing: Theme.s3
        Rectangle {
            Layout.preferredWidth: 8
            Layout.preferredHeight: 8
            radius: 2
            color: lg.swatch
            Layout.alignment: Qt.AlignVCenter
        }
        Text {
            renderType: Theme.textCrisp
            text: lg.label
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
        }
        Text {
            renderType: Theme.textCrisp
            visible: lg.value.length > 0
            text: lg.value
            color: Theme.text
            font.family: Theme.fNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
        }
    }

    // A horizontal proportional bar built from a `parts` model of
    // {val, color}. `val` is a percentage; segments are laid out to their
    // share of the total, so a composition reads at a glance.
    component StackBar: Item {
        id: sb
        property var parts: []
        readonly property real total: {
            var t = 0;
            for (var i = 0; i < sb.parts.length; i++)
                t += Math.max(0, Number(sb.parts[i].val) || 0);
            return t > 0 ? t : 1;
        }
        Layout.fillWidth: true
        implicitHeight: 14
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.soften(Theme.void_, 0.5)
        }
        Row {
            anchors.fill: parent
            Repeater {
                model: sb.parts
                delegate: Item {
                    id: seg
                    required property var modelData
                    required property int index
                    height: sb.height
                    width: sb.width * (Math.max(0, Number(seg.modelData.val) || 0) / sb.total)
                    Rectangle {
                        anchors.fill: parent
                        anchors.rightMargin: seg.index < sb.parts.length - 1 ? 1 : 0
                        color: seg.modelData.color
                        Behavior on width {
                            NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint }
                        }
                    }
                }
            }
        }
        layer.enabled: false
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(Theme.lookSeam, 0.4)
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── left rail ─────────────────────────────────────────────────
        Item {
            Layout.preferredWidth: 192
            Layout.maximumWidth: 192
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.rightMargin: Theme.s5
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("MONITOR")
                        color: FaceKit.instDim
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill { text: win.anyHot ? qsTr("Hot") : qsTr("Live"); level: win.anyHot ? 2 : 0 }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.host.length ? win.host : qsTr("This machine")
                    color: FaceKit.text
                    font.family: FaceKit.fTech
                    font.pixelSize: Theme.instTTitle
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.everLoaded
                          ? qsTr("up %1 · %2").arg(win.uptime.length ? win.uptime : "—")
                            .arg(win.nproc !== null ? qsTr("%1 proc").arg(win.nproc)
                                 : win.unavailable("processes", "process count not sampled"))
                          : qsTr("connecting…")
                    color: FaceKit.instDim
                    font.family: FaceKit.fNum
                    font.pixelSize: Theme.instTCap
                    elide: Text.ElideRight
                }
                Item { Layout.preferredHeight: Theme.s3 }
                Repeater {
                    model: win.tabs
                    TabChip {
                        required property var modelData
                        tid: modelData.id
                        label2: modelData.label
                    }
                }
                Item { Layout.fillHeight: true }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: FaceKit.instLineSoft
                    visible: win.alerts.length > 0
                }
                Row {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    visible: win.alerts.length > 0
                    StatusPip { kind: win.anyHot ? "magma" : "amber"; pulse: true }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.alerts.length === 1 ? qsTr("1 alert")
                              : qsTr("%1 alerts").arg(win.alerts.length)
                        color: win.anyHot ? win.magma : win.busyTone
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.actMsg.length > 0
                    text: win.actMsg
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    clip: true
                }
            }
        }

        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Overview"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Overview")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Theme.wTitle
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    Repeater {
                        model: win.alerts.slice(0, 3)
                        AlertChip {
                            required property var modelData
                            label: modelData.label
                            sev: modelData.sev
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.everLoaded
                              ? qsTr("dt %1s · every %2s").arg(win.dt.toFixed(2)).arg(win.refreshSecs.toFixed(0))
                              : qsTr("waiting for first sample")
                        color: FaceKit.instDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        clip: true
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 294
                    Layout.fillHeight: true
                    columns: width > 860 ? 3 : 2
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4

                    Instrument {
                        kicker: qsTr("CPU")
                        value: win.valueOrUnavailable(win.cpuPct, 1, "cpu", win.cpu.reason)
                        unit: win.hasNum(win.cpuPct) ? "%" : ""
                        telemetry: win.hasNum(win.cpuPct) ? win.loadText()
                                   : win.unavailable("cpu", win.cpu.reason || "CPU counters are not readable")
                        pipKind: win.hasNum(win.cpuPct) ? (win.cpuPct >= win.cpuAlert ? "magma" : "ice") : "off"
                        live: win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert
                        tid: "CPU"
                        samples: win.cpuHist
                        emptyText: win.statusFor(win.cpuPct, "cpu", win.cpu.reason || "CPU counters are not readable")
                    }
                    Instrument {
                        kicker: qsTr("MEMORY")
                        value: win.valueOrUnavailable(win.memPct, 1, "memory", win.mem.reason)
                        unit: win.hasNum(win.memPct) ? "%" : ""
                        telemetry: (win.mem && win.mem.available)
                                   ? (win.gib(win.mem.usedKb) + " / " + win.gib(win.mem.totalKb) + " GiB")
                                   : win.unavailable("memory", win.mem.reason || "memory counters are not readable")
                        pipKind: win.hasNum(win.memPct) ? (win.memPct >= win.memAlert ? "magma" : "ice") : "off"
                        live: win.hasNum(win.memPct) && win.memPct >= win.memAlert
                        tid: "Memory"
                        samples: win.memHist
                        emptyText: win.statusFor(win.memPct, "memory", win.mem.reason || "memory counters are not readable")
                    }
                    Instrument {
                        kicker: qsTr("STORAGE")
                        value: win.valueOrUnavailable(win.disk.pct, 1, "filesystems", win.disk.reason)
                        unit: win.hasNum(win.disk.pct) ? "%" : ""
                        telemetry: win.primaryFsText()
                        pipKind: win.hasNum(win.disk.pct) ? (Number(win.disk.pct) >= 90 ? "magma" : "ice") : "off"
                        live: win.hasNum(win.disk.pct) && Number(win.disk.pct) >= 90
                        tid: "Storage"
                        samples: win.diskBusyHist
                        emptyText: win.statusFor(win.diskBusy, "diskRates", win.disk.ratesReason || "disk busy counters are not readable")
                    }
                    Instrument {
                        kicker: qsTr("NETWORK")
                        value: win.hasNum(win.netRx) ? win.netStr(win.netRx) : qsTr("unavailable")
                        unit: ""
                        telemetry: win.hasNum(win.netTx) ? (qsTr("up %1").arg(win.netStr(win.netTx)))
                                   : win.unavailable("netRates", win.net.ratesReason || "network byte counters are not readable")
                        pipKind: (win.hasNum(win.netRx) || win.hasNum(win.netTx)) ? "ice" : "off"
                        tid: "Network"
                        samples: win.netRxHist
                        sampleMax: 0
                        sampleBanded: false
                        samplePlain: win.accentIce
                        emptyText: win.statusFor(win.netRx, "netRates", win.net.ratesReason || "network byte counters are not readable")
                    }
                    Instrument {
                        kicker: qsTr("THERMAL")
                        value: win.tempText(win.cpuTempC)
                        telemetry: win.cpuTempC !== null ? qsTr("CPU package")
                                   : win.unavailable("temps", win.temps.cpuReason || win.temps.reason || "CPU temperature is unavailable")
                        pipKind: win.cpuTempC !== null ? (win.cpuTempC >= win.tempAlert ? "magma" : "ice") : "off"
                        live: win.cpuTempC !== null && win.cpuTempC >= win.tempAlert
                        tid: "Thermal"
                        samples: win.cpuTempHist
                        sampleMax: 100
                        emptyText: win.statusFor(win.cpuTempC, "temps", win.temps.cpuReason || win.temps.reason || "CPU temperature is unavailable")
                    }
                    Instrument {
                        kicker: qsTr("GPU")
                        value: win.hasGpu && win.hasNum(win.gpuUtil) ? Number(win.gpuUtil).toFixed(0) : qsTr("unavailable")
                        unit: win.hasGpu && win.hasNum(win.gpuUtil) ? "%" : ""
                        telemetry: win.hasGpu ? String(win.gpu.name || win.gpu.vendor || qsTr("GPU"))
                                   : win.unavailable("gpu", win.gpu.reason || "GPU utilisation is unavailable")
                        pipKind: win.hasGpu ? "ice" : "off"
                        tid: "GPU"
                        samples: win.gpuHist
                        emptyText: win.hasGpu ? qsTr("gathering…")
                                   : win.unavailable("gpu", win.gpu.reason || "GPU utilisation is unavailable")
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("LOAD + SCHEDULER")
                        hint: win.loadText()
                        Meter { label: qsTr("CPU"); value: win.hasNum(win.cpuPct) ? win.cpuPct / 100 : 0; readout: win.pct1(win.cpuPct) }
                        InfoLine { label: qsTr("Run queue"); value: win.hasNum(win.cpu.running) ? String(win.cpu.running) : qsTr("unavailable"); sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : win.reason("load", "thread count unavailable") }
                        InfoLine { label: qsTr("Blocked"); value: win.hasNum(win.cpu.blocked) ? String(win.cpu.blocked) : qsTr("unavailable"); sub: win.hasNum(win.cpu.blocked) ? qsTr("from /proc/stat") : win.reason("cpu", "blocked count unavailable") }
                        InfoLine { label: qsTr("Context"); value: win.hasNum(win.cpu.ctxtPerSec) ? (win.kilo(win.cpu.ctxtPerSec) + "/s") : qsTr("unavailable"); sub: win.hasNum(win.cpu.ctxtPerSec) ? qsTr("scheduler switches") : win.reason("cpu", "context-switch counter unavailable") }
                        InfoLine { label: qsTr("Interrupts"); value: win.hasNum(win.cpu.intrPerSec) ? (win.kilo(win.cpu.intrPerSec) + "/s") : qsTr("unavailable"); sub: win.hasNum(win.cpu.intrPerSec) ? qsTr("hardware + softirq") : win.reason("cpu", "interrupt counter unavailable") }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("PRESSURE")
                        hint: (win.psi && win.psi.available === false) ? qsTr("unavailable") : qsTr("10s avg")
                        hintSev: (win.ioPsi && win.ioPsi.some10 >= 40) ? "warn" : "muted"
                        InfoLine { label: qsTr("CPU some"); value: win.cpuPsi && win.hasNum(win.cpuPsi.some10) ? win.pct1(win.cpuPsi.some10) : qsTr("unavailable"); sub: win.cpuPsi ? qsTr("runnable stalls") : win.reason("psi", win.psi && win.psi.reason ? win.psi.reason : "CPU PSI unavailable") }
                        InfoLine { label: qsTr("Mem some"); value: win.memPsi && win.hasNum(win.memPsi.some10) ? win.pct1(win.memPsi.some10) : qsTr("unavailable"); sub: win.memPsi ? qsTr("reclaim stalls") : win.reason("psi", win.psi && win.psi.reason ? win.psi.reason : "memory PSI unavailable") }
                        InfoLine { label: qsTr("Mem full"); value: win.memPsi && win.hasNum(win.memPsi.full10) ? win.pct1(win.memPsi.full10) : qsTr("unavailable"); sub: win.memPsi ? qsTr("all tasks stalled") : win.reason("psi", win.psi && win.psi.reason ? win.psi.reason : "memory PSI unavailable") }
                        InfoLine { label: qsTr("I/O some"); value: win.ioPsi && win.hasNum(win.ioPsi.some10) ? win.pct1(win.ioPsi.some10) : qsTr("unavailable"); sub: win.ioPsi ? qsTr("storage wait") : win.reason("psi", win.psi && win.psi.reason ? win.psi.reason : "I/O PSI unavailable") }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: win.gaps.length ? qsTr("UNAVAILABLE SOURCES") : qsTr("HONEST SOURCES")
                        hint: win.gaps.length ? qsTr("%1 noted").arg(win.gaps.length) : qsTr("all read")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: gapCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: gapCol
                                width: parent.width
                                spacing: Theme.s3
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: win.gaps.length === 0
                                    text: qsTr("Every source this app claims to read returned real data. Zeroes below are measured zeroes, not placeholders.")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.WordWrap
                                }
                                Repeater {
                                    model: win.gaps
                                    RowLayout {
                                        id: gapRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        StatusPip { kind: "amber"; Layout.alignment: Qt.AlignTop; Layout.topMargin: 4 }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: String(gapRow.modelData)
                                            color: FaceKit.instMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Processes"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Processes")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Theme.wTitle
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.everLoaded && win.nproc !== null ? qsTr("%1 total · %2 shown").arg(win.nproc).arg(win.shownProcs.length)
                              : win.unavailable("processes", "process table has not been sampled")
                        color: FaceKit.instDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    Btn { text: qsTr("active only"); checked: win.procActiveOnly; onTapped: win.procActiveOnly = !win.procActiveOnly }
                    Btn { text: qsTr("refresh"); primary: true; onTapped: win.refresh() }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    CutRect {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: Theme.r1
                        color: Theme.soften(Theme.void_, 0.62)
                        borderWidth: 1
                        borderColor: Theme.soften(filtHov.hovered ? win.accentFocus : win.accentHair, filtHov.hovered ? 0.85 : 0.45)
                        TextInput {
                            renderType: Theme.textCrisp
                            id: filtField
                            anchors.fill: parent
                            anchors.margins: Theme.s4
                            color: Theme.text
                            selectedTextColor: Theme.void_
                            selectionColor: Theme.tokenAccentPrimary
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            clip: true
                            onTextChanged: win.procFilter = text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.fill: filtField
                            visible: filtField.text.length === 0 && !filtField.activeFocus
                            text: qsTr("Filter name, PID, user, command…")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            enabled: false
                        }
                        HoverHandler { id: filtHov }
                    }
                    Repeater {
                        model: [
                            { id: "cpu", label: qsTr("CPU") },
                            { id: "mem", label: qsTr("MEM") },
                            { id: "io", label: qsTr("I/O") },
                            { id: "pid", label: qsTr("PID") },
                            { id: "name", label: qsTr("Name") }
                        ]
                        Btn {
                            required property var modelData
                            text: modelData.label
                            checked: win.procSort === modelData.id
                            onTapped: {
                                win.procSort = modelData.id;
                                SettingsStore.setValue("app_mon_proc_sort", modelData.id);
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 58; text: qsTr("PID"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: qsTr("COMMAND"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 78; text: qsTr("USER"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 54; text: qsTr("STATE"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 54; text: qsTr("CPU"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 78; text: qsTr("RSS"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 170; text: qsTr("I/O RATE"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                }
                ListView {
                    id: procFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    reuseItems: true
                    cacheBuffer: 200
                    // Only the rows on screen exist; the model is updated IN PLACE by PID
                    // (see syncProcs), never replaced, so a refresh touches the few rows that
                    // changed instead of destroying and rebuilding all 160 (fix-apps 2026-11-27:
                    // that rebuild grew the shell by ~100 MB a second).
                    model: procModel
                    Keys.onDeletePressed: function (ev) { if (win.selPid > 1) { win.askAction("term"); ev.accepted = true; } }
                    delegate:
                            Item {
                                id: pr
                                required property int pid
                                required property string name
                                required property string cmd
                                required property string user
                                required property string state
                                required property string stateName
                                required property real cpu
                                required property real rssKb
                                required property real rBps
                                required property real wBps
                                required property string ioReason
                                required property int index
                                width: procFlick.width
                                height: 34
                                readonly property var ioObj: ({ rBps: pr.rBps >= 0 ? pr.rBps : undefined, wBps: pr.wBps >= 0 ? pr.wBps : undefined, ioReason: pr.ioReason })
                                readonly property bool on: win.selPid === pr.pid
                                scale: prTap.pressed ? 0.986 : (prHov.hovered ? 1.006 : 1.0)
                                Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint } }
                                CutRect {
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: pr.on ? Theme.elevated : Theme.soften(Theme.void_, prHov.hovered ? 0.22 : 0.08)
                                    borderWidth: (pr.on || prHov.hovered) ? 1 : 0
                                    borderColor: prHov.hovered ? win.accentFocus : Theme.soften(win.accentHair, 0.72)
                                }
                                Rectangle {
                                    width: 3
                                    height: parent.height - Theme.s3
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: 1
                                    color: win.stateColor(pr.state)
                                    opacity: 0.85
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s3
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 50; text: String(pr.pid); color: FaceKit.instDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: String(pr.cmd || pr.name || ""); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 78; text: String(pr.user || "?"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 54; text: String(pr.stateName || pr.state || "?"); color: win.stateColor(pr.state); font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 54; text: pr.cpu >= 0 ? pr.cpu.toFixed(1) : qsTr("unavailable"); color: FaceKit.instMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 78; text: win.mib(pr.rssKb); color: FaceKit.instMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                    Text { renderType: Theme.textCrisp; Layout.preferredWidth: 170; text: win.procIoText(pr.ioObj); color: pr.rBps >= 0 ? FaceKit.instMuted : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                }
                                HoverHandler { id: prHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: prTap; onTapped: { win.selPid = pr.pid; procFlick.forceActiveFocus(); } }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: {
                                        win.selPid = pr.pid;
                                        procFlick.forceActiveFocus();
                                        var pid = pr.pid;
                                        Menu.openAtPointer([
                                            { label: qsTr("End task"), enabled: pid > 1, action: function () { win.askAction("term"); } },
                                            { label: qsTr("Force quit"), enabled: pid > 1, action: function () { win.askAction("kill"); } },
                                            { separator: true },
                                            { label: qsTr("Lower priority"), enabled: pid > 1, action: function () { win.askAction("nice5"); } },
                                            { label: qsTr("Normal priority"), enabled: pid > 1, action: function () { win.askAction("nice0"); } },
                                            { separator: true },
                                            { label: qsTr("Copy PID"), action: function () { Quickshell.execDetached(["wl-copy", "-n", "--", String(pid)]); } },
                                            { label: qsTr("Copy command"), action: function () { Quickshell.execDetached(["wl-copy", "-n", "--", String(pr.cmd || pr.name || "")]); } }
                                        ], null, String(pr.name || pid), 0, 0);
                                    }
                                }
                            }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.selProc
                              ? qsTr("selected PID %1 · %2 · nice %3 · started %4")
                                .arg(win.selProc.pid).arg(win.selProc.name).arg(win.selProc.nice).arg(win.startText(win.selProc.startEpoch))
                              : qsTr("Select a program, then End task. You are always asked first.")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                    Btn { text: qsTr("End task"); primary: true; enabled: win.selPid > 1; onTapped: win.askAction("term") }
                    Btn { text: qsTr("Force quit"); enabled: win.selPid > 1; onTapped: win.askAction("kill") }
                    Btn { text: qsTr("Reload"); enabled: win.selPid > 1; onTapped: win.askAction("hup") }
                    Btn { text: qsTr("Lower priority"); enabled: win.selPid > 1; onTapped: win.askAction("nice5") }
                    Btn { text: qsTr("Normal priority"); enabled: win.selPid > 1; onTapped: win.askAction("nice0") }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "CPU"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("CPU"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hasNum(win.cpuPct) ? win.pct1(win.cpuPct) : win.unavailable("cpu", win.cpu.reason || "CPU counters are not readable"); color: win.hasNum(win.cpuPct) ? win.bandColor(win.cpuPct) : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tHead; font.features: ({ "tnum": 1 }) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("TIME BREAKDOWN")
                        hint: win.hasNum(win.cpuPct) ? win.pct1(win.cpuPct) : qsTr("unavailable")
                        StackBar { parts: win.cpuParts }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: width > 540 ? 3 : 2
                            rowSpacing: Theme.s3
                            columnSpacing: Theme.s3
                            StatCell { label: qsTr("User"); value: win.hasNum(win.split.user) ? win.pct1(win.split.user) : qsTr("unavailable"); valueColor: win.accentIce }
                            StatCell { label: qsTr("System"); value: win.hasNum(win.split.system) ? win.pct1(win.split.system) : qsTr("unavailable"); valueColor: win.busyTone }
                            StatCell { label: qsTr("Nice"); value: win.hasNum(win.split.nice) ? win.pct1(win.split.nice) : qsTr("unavailable"); valueColor: Theme.tokenAccentDeep }
                            StatCell { label: qsTr("I/O wait"); value: win.hasNum(win.split.iowait) ? win.pct1(win.split.iowait) : qsTr("unavailable"); valueColor: win.magma }
                            StatCell { label: qsTr("IRQ/steal"); value: (win.hasNum(win.split.irq) || win.hasNum(win.split.steal)) ? win.pct1((win.split.irq || 0) + (win.split.steal || 0)) : qsTr("unavailable"); valueColor: Theme.paintLayers.magma[3] }
                            StatCell { label: qsTr("Idle"); value: win.hasNum(win.split.idle) ? win.pct1(win.split.idle) : qsTr("unavailable"); valueColor: FaceKit.instMuted }
                        }
                        CellSpark {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 68
                            samples: win.cpuHist
                            maxValue: 100
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("COUNTERS")
                        hint: win.loadText()
                        InfoLine { label: qsTr("Load"); value: win.loadText(); sub: qsTr("1 · 5 · 15 min") }
                        InfoLine { label: qsTr("Running"); value: win.hasNum(win.cpu.running) ? String(win.cpu.running) : qsTr("unavailable"); sub: win.hasNum(win.cpu.threads) ? qsTr("%1 kernel threads").arg(win.cpu.threads) : win.reason("load", "thread count unavailable") }
                        InfoLine { label: qsTr("Blocked"); value: win.hasNum(win.cpu.blocked) ? String(win.cpu.blocked) : qsTr("unavailable"); sub: win.reason("cpu", "from /proc/stat") }
                        InfoLine { label: qsTr("Forks"); value: win.hasNum(win.cpu.forkPerSec) ? (win.kilo(win.cpu.forkPerSec) + "/s") : qsTr("unavailable"); sub: win.hasNum(win.cpu.forkPerSec) ? qsTr("processes counter") : win.reason("cpu", "fork counter unavailable") }
                        InfoLine { label: qsTr("Context"); value: win.hasNum(win.cpu.ctxtPerSec) ? (win.kilo(win.cpu.ctxtPerSec) + "/s") : qsTr("unavailable"); sub: win.hasNum(win.cpu.ctxtPerSec) ? qsTr("ctxt") : win.reason("cpu", "context-switch counter unavailable") }
                        InfoLine { label: qsTr("Interrupts"); value: win.hasNum(win.cpu.intrPerSec) ? (win.kilo(win.cpu.intrPerSec) + "/s") : qsTr("unavailable"); sub: win.hasNum(win.cpu.intrPerSec) ? qsTr("intr") : win.reason("cpu", "interrupt counter unavailable") }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    title: qsTr("PER CORE")
                    hint: win.cores.length ? qsTr("%1 cores").arg(win.cores.length) : win.reason("cores", "per-core counters unavailable")
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: coreGrid.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        GridLayout {
                            id: coreGrid
                            width: parent.width
                            columns: Math.max(2, Math.floor(width / 156))
                            rowSpacing: Theme.s3
                            columnSpacing: Theme.s4
                            Repeater {
                                model: win.cores.length ? win.cores : [null]
                                Meter {
                                    required property var modelData
                                    required property int index
                                    label: modelData === null ? qsTr("cores") : qsTr("cpu%1").arg(index)
                                    value: win.hasNum(modelData) ? Number(modelData) / 100 : 0
                                    readout: win.hasNum(modelData) ? win.pct1(modelData) : win.unavailable("cores", "per-core counters unavailable")
                                    labelW: 58
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Memory"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("Memory"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hasNum(win.memPct) ? win.pct1(win.memPct) : win.unavailable("memory", win.mem.reason || "memory counters are not readable"); color: win.hasNum(win.memPct) ? win.bandColor(win.memPct) : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tHead; font.features: ({ "tnum": 1 }) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("RAM")
                        hint: win.mem && win.mem.available ? (win.gib(win.mem.usedKb) + " / " + win.gib(win.mem.totalKb) + " GiB") : qsTr("unavailable")
                        StackBar { parts: win.memParts }
                        Meter { label: qsTr("Used"); value: win.hasNum(win.memPct) ? win.memPct / 100 : 0; readout: win.pct1(win.memPct) }
                        Meter { label: qsTr("Swap"); value: win.hasNum(win.swapPct) ? win.swapPct / 100 : 0; readout: win.mem && win.mem.swapReason ? win.unavailable("swap", win.mem.swapReason) : win.pct1(win.swapPct) }
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 68; samples: win.memHist; maxValue: 100 }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("DETAILS")
                        hint: win.mem && win.mem.available ? qsTr("from /proc/meminfo") : qsTr("unavailable")
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            rowSpacing: Theme.s3
                            columnSpacing: Theme.s3
                            StatCell { label: qsTr("Available"); value: win.gib(win.mem.availKb) + " GiB" }
                            StatCell { label: qsTr("Free"); value: win.gib(win.mem.freeKb) + " GiB" }
                            StatCell { label: qsTr("Cache"); value: win.gib(win.mem.cachedKb) + " GiB" }
                            StatCell { label: qsTr("Buffers"); value: win.gib(win.mem.buffersKb) + " GiB" }
                            StatCell { label: qsTr("Shmem"); value: win.gib(win.mem.shmemKb) + " GiB" }
                            StatCell { label: qsTr("Dirty"); value: win.mib(win.mem.dirtyKb) }
                        }
                        InfoLine {
                            label: qsTr("zram")
                            value: win.zram.present ? (win.mib(win.zram.usedKb) + " used") : qsTr("unavailable")
                            sub: win.zram.present ? (win.zram.algo + " · " + win.zram.ratio + "×") : win.reason("zram", win.zram.reason || "zram is not configured")
                        }
                        InfoLine {
                            label: qsTr("Swap cached")
                            value: win.hasNum(win.mem.swapCachedKb) ? win.mib(win.mem.swapCachedKb) : qsTr("unavailable")
                            sub: win.mem.swapReason || qsTr("from /proc/meminfo")
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Storage"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("Storage"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hasNum(win.diskR) ? (qsTr("read %1 · write %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))) : win.unavailable("diskRates", win.disk.ratesReason || "disk counters are not readable"); color: FaceKit.instDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("DEVICE RATES")
                        hint: win.devList.length ? qsTr("%1 devices").arg(win.devList.length) : qsTr("unavailable")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: devCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: devCol
                                width: parent.width
                                spacing: Theme.s3
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: win.devList.length === 0; text: win.unavailable("diskRates", win.disk.ratesReason || "no disk counters returned"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                                Repeater {
                                    model: win.devList
                                    ColumnLayout {
                                        id: devRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        InfoLine { label: String(devRow.modelData.name); value: qsTr("R %1 · W %2").arg(win.rateStr(devRow.modelData.rBps, false)).arg(win.rateStr(devRow.modelData.wBps, false)); sub: qsTr("%1% busy").arg(Number(devRow.modelData.busyPct).toFixed(1)) }
                                        Meter { label: qsTr("busy"); value: win.hasNum(devRow.modelData.busyPct) ? Number(devRow.modelData.busyPct) / 100 : 0; readout: win.pct1(devRow.modelData.busyPct); labelW: 58 }
                                    }
                                }
                            }
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("FILESYSTEMS")
                        hint: win.fsList.length ? qsTr("%1 mounts").arg(win.fsList.length) : qsTr("unavailable")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: fsCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: fsCol
                                width: parent.width
                                spacing: Theme.s3
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: win.fsList.length === 0; text: win.unavailable("filesystems", win.disk.reason || "no /dev-backed writable filesystems"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                                Repeater {
                                    model: win.fsList
                                    ColumnLayout {
                                        id: fsRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        InfoLine { label: String(fsRow.modelData.mount); value: qsTr("%1% · %2/%3 GiB").arg(Number(fsRow.modelData.pct).toFixed(1)).arg(win.gib(fsRow.modelData.usedKb)).arg(win.gib(fsRow.modelData.totalKb)); sub: String(fsRow.modelData.fstype) }
                                        Meter { label: qsTr("space"); value: Number(fsRow.modelData.pct) / 100; readout: win.pct1(fsRow.modelData.pct); labelW: 58 }
                                        InfoLine { label: qsTr("inodes"); value: win.hasNum(fsRow.modelData.inodePct) ? win.pct1(fsRow.modelData.inodePct) : qsTr("unavailable"); sub: win.hasNum(fsRow.modelData.inodePct) ? qsTr("fixed inode table") : win.reason("inodes", fsRow.modelData.inodeReason || "filesystem does not report inodes") }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Network"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("Network"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hasNum(win.netRx) ? qsTr("down %1 · up %2").arg(win.netStr(win.netRx)).arg(win.netStr(win.netTx)) : win.unavailable("netRates", win.net.ratesReason || "network counters are not readable"); color: FaceKit.instDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("INTERFACES")
                        hint: win.ifaceList.length ? qsTr("%1 links").arg(win.ifaceList.length) : qsTr("unavailable")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: ifaceCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: ifaceCol
                                width: parent.width
                                spacing: Theme.s3
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: win.ifaceList.length === 0; text: win.unavailable("netRates", win.net.ratesReason || "no non-loopback interfaces returned"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                                Repeater {
                                    model: win.ifaceList
                                    ColumnLayout {
                                        id: ifaceRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        InfoLine {
                                            label: String(ifaceRow.modelData.name)
                                            value: qsTr("↓ %1 · ↑ %2").arg(win.netStr(ifaceRow.modelData.rxBps)).arg(win.netStr(ifaceRow.modelData.txBps))
                                            sub: (ifaceRow.modelData.up ? qsTr("up") : qsTr("down")) + " · " + String(ifaceRow.modelData.kind) + " · " + win.ifaceSpeedText(ifaceRow.modelData)
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s3
                                            Meter { Layout.fillWidth: true; label: qsTr("rx"); value: win.hasNum(ifaceRow.modelData.rxBps) ? Math.min(1, Number(ifaceRow.modelData.rxBps) / Math.max(1, (ifaceRow.modelData.speedMbps || 1000) * 125000)) : 0; readout: win.netStr(ifaceRow.modelData.rxBps); useOverride: true; overrideColor: win.accentIce; labelW: 36 }
                                            Meter { Layout.fillWidth: true; label: qsTr("tx"); value: win.hasNum(ifaceRow.modelData.txBps) ? Math.min(1, Number(ifaceRow.modelData.txBps) / Math.max(1, (ifaceRow.modelData.speedMbps || 1000) * 125000)) : 0; readout: win.netStr(ifaceRow.modelData.txBps); useOverride: true; overrideColor: win.busyTone; labelW: 36 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("TCP + HISTORY")
                        hint: win.connText()
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 82; samples: win.netRxHist; maxValue: 0; banded: false; plainColor: win.accentIce }
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 82; samples: win.netTxHist; maxValue: 0; banded: false; plainColor: win.busyTone }
                        InfoLine { label: qsTr("Totals"); value: win.hasNum(win.netRx) ? qsTr("↓ %1").arg(win.netStr(win.netRx)) : qsTr("unavailable"); sub: win.hasNum(win.netTx) ? qsTr("↑ %1").arg(win.netStr(win.netTx)) : win.reason("netRates", win.net.ratesReason || "network rates unavailable") }
                        InfoLine { label: qsTr("TCP"); value: win.connText(); sub: win.conns && win.conns.available !== false ? qsTr("from /proc/net/tcp*") : win.reason("connections", win.conns && win.conns.reason ? win.conns.reason : "connection table unavailable") }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Thermal"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("Thermal"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hottest ? qsTr("hottest %1 %2").arg(win.hottest.name).arg(win.tempText(win.hottest.c)) : win.unavailable("temps", win.temps.reason || "thermal sensors are not readable"); color: win.hottest && Number(win.hottest.c) >= win.tempAlert ? win.magma : FaceKit.instDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); elide: Text.ElideRight; clip: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("CPU + HOTTEST")
                        hint: win.cpuTempC !== null ? win.tempText(win.cpuTempC) : qsTr("unavailable")
                        Meter { label: qsTr("CPU"); value: win.cpuTempC !== null ? Math.min(1, win.cpuTempC / 100) : 0; readout: win.cpuTempC !== null ? win.tempText(win.cpuTempC) : win.unavailable("temps", win.temps.cpuReason || "CPU temperature unavailable") }
                        Meter { label: qsTr("Hottest"); value: win.hottest ? Math.min(1, Number(win.hottest.c) / 100) : 0; readout: win.hottest ? win.tempText(win.hottest.c) : win.unavailable("temps", win.temps.hottestReason || "hottest sensor unavailable") }
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 96; samples: win.cpuTempHist; maxValue: 100 }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("SENSORS")
                        hint: win.temps && win.temps.sensors ? qsTr("%1 readings").arg(win.temps.sensors.length) : qsTr("unavailable")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: tempCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: tempCol
                                width: parent.width
                                spacing: Theme.s3
                                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: !win.temps || !win.temps.sensors || win.temps.sensors.length === 0; text: win.unavailable("temps", win.temps.reason || "no readable hwmon temperature sensors"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
                                Repeater {
                                    model: win.temps && win.temps.sensors ? win.temps.sensors : []
                                    Meter {
                                        required property var modelData
                                        label: String(modelData.chip)
                                        value: win.hasNum(modelData.c) ? Math.min(1, Number(modelData.c) / 100) : 0
                                        readout: win.hasNum(modelData.c) ? (String(modelData.label) + " · " + win.tempText(modelData.c)) : win.unavailable("temps", "sensor value missing")
                                        labelW: 104
                                    }
                                }
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "GPU"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { renderType: Theme.textCrisp; text: qsTr("GPU"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { renderType: Theme.textCrisp; text: win.hasGpu ? String(win.gpu.name || win.gpu.vendor || qsTr("GPU")) : win.unavailable("gpu", win.gpu.reason || "GPU utilisation is unavailable"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("UTILISATION")
                        hint: win.hasGpu && win.hasNum(win.gpuUtil) ? win.pct1(win.gpuUtil) : qsTr("unavailable")
                        Meter { label: qsTr("GPU"); value: win.hasGpu && win.hasNum(win.gpuUtil) ? win.gpuUtil / 100 : 0; readout: win.hasGpu && win.hasNum(win.gpuUtil) ? win.pct1(win.gpuUtil) : win.unavailable("gpu", win.gpu.reason || "GPU utilisation unavailable") }
                        Meter { label: qsTr("Memory"); value: win.hasGpu && win.hasNum(win.gpu.memUsedMb) && win.hasNum(win.gpu.memTotalMb) && win.gpu.memTotalMb > 0 ? Number(win.gpu.memUsedMb) / Number(win.gpu.memTotalMb) : 0; readout: win.hasGpu && win.hasNum(win.gpu.memUsedMb) && win.hasNum(win.gpu.memTotalMb) ? qsTr("%1 / %2 MiB").arg(win.gpu.memUsedMb).arg(win.gpu.memTotalMb) : win.unavailable("gpuMemory", win.gpu.memUsedReason || win.gpu.memTotalReason || "GPU memory accounting unavailable") }
                        Meter { label: qsTr("Temp"); value: win.hasGpu && win.hasNum(win.gpu.tempC) ? Math.min(1, Number(win.gpu.tempC) / 100) : 0; readout: win.hasGpu && win.hasNum(win.gpu.tempC) ? win.tempText(win.gpu.tempC) : win.unavailable("gpuTemp", win.gpu.tempReason || "GPU temperature unavailable") }
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 90; samples: win.gpuHist; maxValue: 100 }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("DETAILS")
                        hint: win.hasGpu ? String(win.gpu.vendor).toUpperCase() : qsTr("unavailable")
                        InfoLine { label: qsTr("Name"); value: win.hasGpu ? String(win.gpu.name || win.gpu.vendor) : qsTr("unavailable"); sub: win.hasGpu ? qsTr("detected") : win.reason("gpu", win.gpu.reason || "no GPU counter") }
                        InfoLine { label: qsTr("Clock"); value: win.hasGpu && win.hasNum(win.gpu.clockMhz) ? (Math.round(win.gpu.clockMhz) + " MHz") : qsTr("unavailable"); sub: win.hasGpu && win.hasNum(win.gpu.clockMhz) ? qsTr("SM clock") : win.reason("gpuClock", win.gpu.clockReason || "GPU clock unavailable") }
                        InfoLine { label: qsTr("Power"); value: win.hasGpu && win.hasNum(win.gpu.powerW) ? (Number(win.gpu.powerW).toFixed(1) + " W") : qsTr("unavailable"); sub: win.hasGpu && win.hasNum(win.gpu.powerLimitW) ? qsTr("limit %1 W").arg(Number(win.gpu.powerLimitW).toFixed(1)) : win.reason("gpuPower", win.gpu.powerLimitReason || win.gpu.powerReason || "GPU power limit unavailable") }
                        CellSpark { Layout.fillWidth: true; Layout.preferredHeight: 90; samples: win.gpuTempHist; maxValue: 100 }
                    }
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
