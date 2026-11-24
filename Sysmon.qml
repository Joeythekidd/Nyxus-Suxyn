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
        return Theme.textDim;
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
    component TabChip: Item {
        id: chip
        property string tid: ""
        property string label: ""
        property string badge: ""
        property string badgeSev: "warn"
        Layout.fillWidth: true
        Layout.preferredHeight: 34
        readonly property bool on: win.tab === chip.tid
        scale: tabTap.pressed ? 0.985 : (tabHov.hovered ? 1.012 : 1.0)
        Behavior on scale {
            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r1
            color: chip.on ? Theme.elevated : "transparent"
            borderWidth: (chip.on || tabHov.hovered) ? 1 : 0
            borderColor: tabHov.hovered ? win.accentFocus : Theme.soften(win.accentHair, 0.85)
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s4
            spacing: Theme.s3
            Text {
                Layout.fillWidth: true
                text: chip.label
                color: chip.on ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                font.weight: chip.on ? Theme.wStrong : Font.Normal
                elide: Text.ElideRight
                clip: true
                verticalAlignment: Text.AlignVCenter
            }
            Rectangle {
                visible: chip.badge.length > 0
                Layout.preferredHeight: 16
                Layout.preferredWidth: bdg.implicitWidth + Theme.s4
                radius: 8
                color: Theme.soften(chip.badgeSev === "hot" ? win.magma : win.busyTone, 0.28)
                Text {
                    id: bdg
                    anchors.centerIn: parent
                    text: chip.badge
                    color: chip.badgeSev === "hot" ? win.magma : win.busyTone
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                }
            }
        }
        HoverHandler { id: tabHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: tabTap; onTapped: win.tab = chip.tid }
    }

    // A small pill toggle/action button, from Hardware's IceBtn but honouring
    // `enabled` so a disabled sort/action greys out honestly.
    component Btn: Item {
        id: ib
        property string text: ""
        property bool primary: false
        signal tapped()
        implicitWidth: ibLab.implicitWidth + 2 * Theme.s5
        implicitHeight: 28
        opacity: ib.enabled ? 1.0 : 0.4
        scale: (ib.enabled && ibTap.pressed) ? 0.985 : ((ib.enabled && ibHov.hovered) ? 1.012 : 1.0)
        Behavior on scale {
            NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r1
            color: ib.primary ? Theme.tokenAccentGround : Theme.soften(Theme.void_, 0.34)
            borderWidth: 1
            borderColor: (ib.enabled && ibHov.hovered) ? win.accentFocus
                       : Theme.soften(win.accentHair, ib.primary ? 0.85 : 0.50)
        }
        Text {
            id: ibLab
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 8)
            text: ib.text
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: Theme.wStrong
            elide: Text.ElideRight
            clip: true
        }
        HoverHandler { id: ibHov; enabled: ib.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: ibTap; enabled: ib.enabled; onTapped: ib.tapped() }
    }

    // Alert pill: gold for warn, magma for hot. Only ever shown for a real
    // condition (see `alerts`).
    component AlertChip: Item {
        id: al
        property string label: ""
        property string sev: "warn"
        readonly property color tone: al.sev === "hot" ? win.magma : win.busyTone
        implicitHeight: 22
        implicitWidth: alRow.implicitWidth + 2 * Theme.s4
        CutRect {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(al.tone, 0.16)
            borderWidth: 1
            borderColor: Theme.soften(al.tone, 0.55)
        }
        Row {
            id: alRow
            anchors.centerIn: parent
            spacing: Theme.s3
            Rectangle {
                width: 6; height: 6; radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: al.tone
            }
            Text {
                text: al.label
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
            }
        }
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
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.elevated
        }
        Pane {
            anchors.fill: parent
            elevation: 1
            bloomAtRest: false
            fill: Theme.panelMid
            radius: Theme.r2
            focusLevel: inst.hot ? 0.55 : 0.12
            crown: inst.hot ? 0.90 : 0.68
            CutRect {
                anchors.fill: parent
                radius: Theme.r2
                gradTop: Theme.swellGroundTop
                gradMid: Theme.swellGroundMid
                gradFoot: Theme.swellGroundFoot
            }
            GlassEdge {
                anchors.fill: parent
                radiusTL: Theme.r2; radiusTR: Theme.r2
                radiusBR: Theme.r2; radiusBL: Theme.r2
                body: 0
                wash: 0
                edging: 0.70
            }
            CutRect {
                anchors.fill: parent
                radius: Theme.r2
                color: "transparent"
                borderWidth: Theme.lookOutlineW
                borderColor: Theme.soften(Theme.lookSeam, inst.hot ? 0.85 : 0.50)
                Behavior on borderColor { ColorAnimation { duration: Theme.durQuick } }
            }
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
                        Layout.fillWidth: true
                        text: inst.kicker
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        visible: inst.telemetry.length > 0
                        text: inst.telemetry
                        color: Theme.textMuted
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
                    Text {
                        id: instVal
                        text: inst.value
                        color: Theme.text
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tTitle
                        font.weight: Font.DemiBold
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, parent.width - instUnit.implicitWidth - 8)
                        clip: true
                    }
                    Text {
                        id: instUnit
                        anchors.baseline: instVal.baseline
                        visible: inst.unit.length > 0
                        text: inst.unit
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                }
                Item { Layout.fillHeight: true; Layout.fillWidth: true }
                CellSpark {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 22
                    visible: inst.samples.length > 0
                    samples: inst.samples
                    maxValue: inst.sampleMax
                    banded: inst.sampleBanded
                    plainColor: inst.samplePlain
                }
                Text {
                    Layout.fillWidth: true
                    visible: inst.samples.length === 0
                    text: inst.emptyText
                    color: Theme.textDim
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
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.elevated
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            gradTop: Theme.swellGroundTop
            gradMid: Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r2
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.lookSeam, 0.50)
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
                    text: pnl.title
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                    elide: Text.ElideRight
                    clip: true
                }
                Item { Layout.fillWidth: true }
                Text {
                    visible: pnl.hint.length > 0
                    text: pnl.hint
                    color: pnl.hintSev === "hot" ? win.magma
                         : pnl.hintSev === "warn" ? win.busyTone : Theme.textMuted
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
                Layout.preferredWidth: mt.labelW
                Layout.maximumWidth: mt.labelW
                text: mt.label
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                clip: true
            }
            CellMeter {
                Layout.fillWidth: true
                Layout.preferredHeight: 10
                Layout.alignment: Qt.AlignVCenter
                value: mt.value
                useOverride: mt.useOverride
                overrideColor: mt.overrideColor
            }
            Text {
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
                Layout.fillWidth: true
                text: sc.label
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
                clip: true
            }
            Text {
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
                Layout.fillWidth: true
                visible: sc.sub.length > 0
                text: sc.sub
                color: Theme.textMuted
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
                Layout.preferredWidth: 118
                Layout.maximumWidth: 118
                text: il.label
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
                clip: true
            }
            Text {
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
                visible: il.sub.length > 0
                Layout.maximumWidth: 220
                text: il.sub
                color: Theme.textMuted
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
            text: lg.label
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
        }
        Text {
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
                Row {
                    spacing: Theme.s3
                    StatusPip { kind: win.anyHot ? "magma" : "ice"; pulse: win.open }
                    Text {
                        text: qsTr("MONITOR")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: win.host.length ? win.host : qsTr("This machine")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    clip: true
                    wrapMode: Text.NoWrap
                }
                Text {
                    Layout.fillWidth: true
                    text: win.everLoaded
                          ? qsTr("up %1 · %2").arg(win.uptime.length ? win.uptime : "—")
                            .arg(win.nproc !== null ? qsTr("%1 proc").arg(win.nproc)
                                 : win.unavailable("processes", "process count not sampled"))
                          : qsTr("connecting…")
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    clip: true
                }
                Item { Layout.preferredHeight: Theme.s3 }
                Repeater {
                    model: win.tabs
                    TabChip {
                        required property var modelData
                        tid: modelData.id
                        label: modelData.label
                    }
                }
                Item { Layout.fillHeight: true }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Theme.soften(win.accentHair, 0.5)
                    visible: win.alerts.length > 0
                }
                Row {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    visible: win.alerts.length > 0
                    StatusPip { kind: win.anyHot ? "magma" : "amber"; pulse: true }
                    Text {
                        text: win.alerts.length === 1 ? qsTr("1 alert")
                              : qsTr("%1 alerts").arg(win.alerts.length)
                        color: win.anyHot ? win.magma : win.busyTone
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: win.actMsg.length > 0
                    text: win.actMsg
                    color: Theme.textMuted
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
                        text: win.everLoaded
                              ? qsTr("dt %1s · every %2s").arg(win.dt.toFixed(2)).arg(win.refreshSecs.toFixed(0))
                              : qsTr("waiting for first sample")
                        color: Theme.textDim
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
                                    Layout.fillWidth: true
                                    visible: win.gaps.length === 0
                                    text: qsTr("Every source this app claims to read returned real data. Zeroes below are measured zeroes, not placeholders.")
                                    color: Theme.textMuted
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
                                            Layout.fillWidth: true
                                            text: String(gapRow.modelData)
                                            color: Theme.textMuted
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
                        text: qsTr("Processes")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Theme.wTitle
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        text: win.everLoaded && win.nproc !== null ? qsTr("%1 total · %2 shown").arg(win.nproc).arg(win.shownProcs.length)
                              : win.unavailable("processes", "process table has not been sampled")
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    Btn { text: qsTr("active only"); primary: win.procActiveOnly; onTapped: win.procActiveOnly = !win.procActiveOnly }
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
                            anchors.fill: filtField
                            visible: filtField.text.length === 0 && !filtField.activeFocus
                            text: qsTr("Filter name, PID, user, command…")
                            color: Theme.textDim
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
                            primary: win.procSort === modelData.id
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
                    Text { Layout.preferredWidth: 58; text: qsTr("PID"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { Layout.fillWidth: true; text: qsTr("COMMAND"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { Layout.preferredWidth: 78; text: qsTr("USER"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { Layout.preferredWidth: 54; text: qsTr("STATE"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro }
                    Text { Layout.preferredWidth: 54; text: qsTr("CPU"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                    Text { Layout.preferredWidth: 78; text: qsTr("RSS"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                    Text { Layout.preferredWidth: 170; text: qsTr("I/O RATE"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: Theme.trackMicro; horizontalAlignment: Text.AlignRight }
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: procCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: procCol
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: win.shownProcs
                            Item {
                                id: pr
                                required property var modelData
                                width: procCol.width
                                height: 34
                                readonly property bool on: win.selPid === Number(modelData.pid)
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
                                    color: win.stateColor(pr.modelData.state)
                                    opacity: 0.85
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s3
                                    Text { Layout.preferredWidth: 50; text: String(pr.modelData.pid); color: Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); elide: Text.ElideRight; clip: true }
                                    Text { Layout.fillWidth: true; text: String(pr.modelData.cmd || pr.modelData.name || ""); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { Layout.preferredWidth: 78; text: String(pr.modelData.user || "?"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { Layout.preferredWidth: 54; text: String(pr.modelData.stateName || pr.modelData.state || "?"); color: win.stateColor(pr.modelData.state); font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
                                    Text { Layout.preferredWidth: 54; text: win.hasNum(pr.modelData.cpu) ? Number(pr.modelData.cpu).toFixed(1) : qsTr("unavailable"); color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                    Text { Layout.preferredWidth: 78; text: win.mib(pr.modelData.rssKb); color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                    Text { Layout.preferredWidth: 170; text: win.procIoText(pr.modelData); color: win.hasNum(pr.modelData.rBps) ? Theme.textMuted : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 }); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight; clip: true }
                                }
                                HoverHandler { id: prHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: prTap; onTapped: win.selPid = Number(pr.modelData.pid) }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        text: win.selProc
                              ? qsTr("selected PID %1 · %2 · nice %3 · started %4")
                                .arg(win.selProc.pid).arg(win.selProc.name).arg(win.selProc.nice).arg(win.startText(win.selProc.startEpoch))
                              : qsTr("Select a row to signal or renice. PID 1 is refused by the backend.")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                    Btn { text: qsTr("TERM"); primary: true; enabled: win.selPid > 1; onTapped: win.doAction(["signal", String(win.selPid), "TERM"], qsTr("SIGTERM PID %1").arg(win.selPid)) }
                    Btn { text: qsTr("KILL"); enabled: win.selPid > 1; onTapped: win.doAction(["kill", String(win.selPid), "KILL"], qsTr("SIGKILL PID %1").arg(win.selPid)) }
                    Btn { text: qsTr("HUP"); enabled: win.selPid > 1; onTapped: win.doAction(["signal", String(win.selPid), "HUP"], qsTr("SIGHUP PID %1").arg(win.selPid)) }
                    Btn { text: qsTr("nice +5"); enabled: win.selPid > 1; onTapped: win.doAction(["renice", String(win.selPid), "5"], qsTr("renice PID %1 to 5").arg(win.selPid)) }
                    Btn { text: qsTr("nice 0"); enabled: win.selPid > 1; onTapped: win.doAction(["renice", String(win.selPid), "0"], qsTr("renice PID %1 to 0").arg(win.selPid)) }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "CPU"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: qsTr("CPU"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hasNum(win.cpuPct) ? win.pct1(win.cpuPct) : win.unavailable("cpu", win.cpu.reason || "CPU counters are not readable"); color: win.hasNum(win.cpuPct) ? win.bandColor(win.cpuPct) : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tHead; font.features: ({ "tnum": 1 }) }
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
                            StatCell { label: qsTr("Idle"); value: win.hasNum(win.split.idle) ? win.pct1(win.split.idle) : qsTr("unavailable"); valueColor: Theme.textMuted }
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
                    Text { text: qsTr("Memory"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hasNum(win.memPct) ? win.pct1(win.memPct) : win.unavailable("memory", win.mem.reason || "memory counters are not readable"); color: win.hasNum(win.memPct) ? win.bandColor(win.memPct) : win.busyTone; font.family: Theme.fNum; font.pixelSize: Theme.tHead; font.features: ({ "tnum": 1 }) }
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
                    Text { text: qsTr("Storage"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hasNum(win.diskR) ? (qsTr("read %1 · write %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))) : win.unavailable("diskRates", win.disk.ratesReason || "disk counters are not readable"); color: Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }) }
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
                                Text { Layout.fillWidth: true; visible: win.devList.length === 0; text: win.unavailable("diskRates", win.disk.ratesReason || "no disk counters returned"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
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
                                Text { Layout.fillWidth: true; visible: win.fsList.length === 0; text: win.unavailable("filesystems", win.disk.reason || "no /dev-backed writable filesystems"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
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
                    Text { text: qsTr("Network"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hasNum(win.netRx) ? qsTr("down %1 · up %2").arg(win.netStr(win.netRx)).arg(win.netStr(win.netTx)) : win.unavailable("netRates", win.net.ratesReason || "network counters are not readable"); color: Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }) }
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
                                Text { Layout.fillWidth: true; visible: win.ifaceList.length === 0; text: win.unavailable("netRates", win.net.ratesReason || "no non-loopback interfaces returned"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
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
                    Text { text: qsTr("Thermal"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hottest ? qsTr("hottest %1 %2").arg(win.hottest.name).arg(win.tempText(win.hottest.c)) : win.unavailable("temps", win.temps.reason || "thermal sensors are not readable"); color: win.hottest && Number(win.hottest.c) >= win.tempAlert ? win.magma : Theme.textDim; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; font.features: ({ "tnum": 1 }); elide: Text.ElideRight; clip: true }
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
                                Text { Layout.fillWidth: true; visible: !win.temps || !win.temps.sensors || win.temps.sensors.length === 0; text: win.unavailable("temps", win.temps.reason || "no readable hwmon temperature sensors"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; wrapMode: Text.WordWrap }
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
                    Text { text: qsTr("GPU"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tDisplay; font.weight: Theme.wTitle }
                    Item { Layout.fillWidth: true }
                    Text { text: win.hasGpu ? String(win.gpu.name || win.gpu.vendor || qsTr("GPU")) : win.unavailable("gpu", win.gpu.reason || "GPU utilisation is unavailable"); color: Theme.textDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; elide: Text.ElideRight; clip: true }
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
}
