pragma ComponentBehavior: Bound
// Nyxus Suxyn — SYSTEM MONITOR. What the machine is *doing*, the way Task
// Manager, Activity Monitor and GNOME System Monitor show it: live graphs with
// a 1 min / 5 min / 1 h history, a process table you can sort by any column,
// filter, view as a tree and act on (end, force quit, end tree, pause, resume,
// priority, CPU affinity, open file location, details), per-core CPU, a memory
// breakdown, disks with free space and I/O, every network interface with its
// connections, every GPU with per-process use, thermals and fans, battery and
// power draw, startup apps, and a read-only services overview.
//
// Counterpart to Hardware.qml (what the machine *is*). Backend: sysmon-io.py,
// spawned once per refresh; it keeps its counters on disk so every rate is a
// true average over the refresh interval (see its header).
//
// ── HONESTY ─────────────────────────────────────────────────────────────
// Every source the backend cannot read arrives as null and is drawn as "—" /
// "unavailable", never as a plausible zero. A chart line breaks across a gap
// (window minimised, paused) instead of inventing the samples in between.
// Per-process network BANDWIDTH needs root on Linux, so the Net column shows
// what a user can honestly read: the process's open connections.
//
// ── COST ────────────────────────────────────────────────────────────────
// Polling runs only while the window is open AND actually on screen: closed,
// minimised (special:minimized) or on another desktop, the timers stop. The
// helper calls that are only needed by one page (services, connections,
// addresses, per-process GPU, process details) run only while that page is
// showing. Charts are retained Shapes rebuilt only while visible.
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import QtQuick.Shapes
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
    minimumSize: Qt.size(940, 620)

    // ── raw sections, exactly as sysmon-io.py names them ──────────────
    property string tab: "Overview"
    property string host: ""
    property string kernel: ""
    property string uptime: ""
    property real uptimeSecs: 0
    property int ncpu: 0
    property var nproc: null
    property real dt: 0
    property var cpu: ({})
    property var mem: ({})
    property var psi: ({})
    property var disk: ({})
    property var net: ({})
    property var gpu: ({})
    property var gpus: []
    property var temps: ({})
    property var fans: ({})
    property var power: ({})
    property var cpuInfo: ({})
    property var diskInfo: ({})
    property var reasons: ({})
    property var procs: []
    property bool landed: false
    property bool everLoaded: false
    property string me: Quickshell.env("USER") || ""
    readonly property string homeDir: Quickshell.env("HOME") || ""

    // ── on-demand sections (only fetched while their page shows) ──────
    property var svc: ({ rows: [] })
    property var startupApps: ({ rows: [] })
    property var session: ({ rows: [] })
    property var addrs: ({})
    property var connData: ({ rows: [], byPid: {} })
    property var gpuProcData: ({ procs: [], drm: { rows: [] } })
    property var detail: null
    property int detailPid: 0

    // ── process table controls ────────────────────────────────────────
    property string procFilter: ""
    property string procScope: SettingsStore.stringValue("app_mon_proc_scope", "all")   // all | mine | active
    property string procView: SettingsStore.stringValue("app_mon_proc_view", "list")    // list | tree
    property string procSort: SettingsStore.stringValue("app_mon_proc_sort", "cpu")
    property bool procDesc: SettingsStore.boolValue("app_mon_proc_desc", true)
    property var procColsOn: {
        var raw = SettingsStore.stringValue("app_mon_proc_cols", "");
        return raw.length ? raw.split(",") : ["name", "pid", "user", "state", "cpu", "mem", "disk", "net", "gpu"];
    }
    property var colW: ({})
    property var collapsed: ({})
    property bool kFolded: false                  // kthreadd's ~200 kernel threads start folded (once)
    property int selPid: 0
    property string actMsg: ""
    property string actVerb: ""
    property string noticePath: ""
    property bool paused: false
    property int topKind: 0                       // Overview top consumers: 0 CPU · 1 memory · 2 disk · 3 GPU

    // ── convenience readouts (guarded — a missing field stays absent) ──
    readonly property var split: win.cpu.split || ({})
    readonly property var zram: win.mem.zram || ({})
    readonly property var conns: win.net.conns || ({})
    readonly property var hottest: win.temps.hottest || null
    readonly property var devList: (win.disk.devices || [])
    // zram is compressed RAM, not a disk: it lives on the Memory page.
    readonly property var diskCards: win.devList.filter(function (d) { return String(d.name).indexOf("zram") !== 0; })
    readonly property var fsList: (win.disk.fs || [])
    readonly property var ifaceList: (win.net.ifaces || [])
    readonly property var cores: (win.cpu.cores || [])
    readonly property var load: (win.cpu.load || [])
    readonly property var fanList: (win.fans && win.fans.fans) ? win.fans.fans : []
    readonly property var batList: (win.power && win.power.batteries) ? win.power.batteries : []
    readonly property var bat: win.batList.length ? win.batList[0] : null
    readonly property var cpuPct: win.numOrNull(win.cpu.pct)
    readonly property var memPct: win.numOrNull(win.mem.pct)
    readonly property var swapPct: win.numOrNull(win.mem.swapPct)
    readonly property var netRx: win.numOrNull(win.net.rxBps)
    readonly property var netTx: win.numOrNull(win.net.txBps)
    readonly property var diskR: win.numOrNull(win.disk.rBps)
    readonly property var diskW: win.numOrNull(win.disk.wBps)
    readonly property bool hasGpu: win.gpus.length > 0
    readonly property var gpuUtil: {
        var m = null;
        for (var i = 0; i < win.gpus.length; i++)
            if (win.hasNum(win.gpus[i].utilPct))
                m = Math.max(m === null ? 0 : m, Number(win.gpus[i].utilPct));
        return m;
    }
    readonly property var cpuTempC: (win.temps && win.hasNum(win.temps.cpuC)) ? Number(win.temps.cpuC) : null
    readonly property var ioPsi: (win.psi && win.psi.io) ? win.psi.io : null
    readonly property var memPsi: (win.psi && win.psi.memory) ? win.psi.memory : null
    readonly property var cpuPsi: (win.psi && win.psi.cpu) ? win.psi.cpu : null
    readonly property var diskBusy: {
        var m = 0;
        for (var i = 0; i < win.devList.length; i++)
            if (win.hasNum(win.devList[i].busyPct))
                m = Math.max(m, Number(win.devList[i].busyPct));
        return win.devList.length ? m : null;
    }
    readonly property var avgFreq: {
        var f = win.cpuInfo && win.cpuInfo.freqMhz ? win.cpuInfo.freqMhz : null;
        if (!f) return null;
        var s = 0, n = 0;
        for (var i = 0; i < f.length; i++) if (win.hasNum(f[i])) { s += Number(f[i]); n++; }
        return n ? s / n : null;
    }
    readonly property var batWatts: win.bat && win.hasNum(win.bat.watts) ? Number(win.bat.watts) : null

    // ── settings ──────────────────────────────────────────────────────
    readonly property real refreshSecs: Math.max(1, SettingsStore.numberValue("app_mon_refresh_secs", 2))
    readonly property int pollMs: Math.round(win.refreshSecs * 1000)
    readonly property int rangeSecs: Math.max(30, SettingsStore.numberValue("app_mon_graph_span", 60))
    readonly property bool perCore: SettingsStore.boolValue("app_mon_per_core", true)
    readonly property bool netBits: SettingsStore.stringValue("app_mon_net_unit", "byte/s") === "bit/s"
    readonly property int procLimit: Math.round(SettingsStore.numberValue("app_mon_proc_limit", 160))
    readonly property real cpuAlert: SettingsStore.numberValue("app_mon_cpu_alert", 90)
    readonly property real memAlert: SettingsStore.numberValue("app_mon_mem_alert", 85)
    readonly property real tempAlert: SettingsStore.numberValue("app_mon_temp_alert", 85)
    readonly property real diskAlert: SettingsStore.numberValue("app_mon_disk_alert", 90)
    readonly property real swapAlert: SettingsStore.numberValue("app_mon_swap_alert", 50)
    readonly property real battAlert: SettingsStore.numberValue("app_mon_batt_alert", 15)
    readonly property real alertHold: SettingsStore.numberValue("app_mon_alert_hold", 10)
    readonly property bool alertNotify: SettingsStore.boolValue("app_mon_alert_notify", false)

    // ── palette: one look (ice / Nyxus-Alien), copper only for heat/warm ──
    readonly property color cTeal: Theme.teal
    readonly property color cIce: Theme.tokenAccentPrimary
    readonly property color cPlum: Theme.plum
    readonly property color cLav: Theme.plumGlow
    readonly property color cWarm: Theme.copper
    readonly property color cWarmGlow: Theme.copperGlow
    readonly property color cWarmDeep: Theme.copperDeep
    readonly property color cHot: Theme.danger
    readonly property color cOk: Theme.ok
    readonly property color accentHair: Theme.tokenAccentHairline
    readonly property color accentFocus: Theme.tokenAccentInteractive
    // kept for the meters and the per-state colours
    readonly property color calm: win.cTeal
    readonly property color busyTone: win.cWarmGlow
    readonly property color magma: win.cHot

    // ── visibility: poll only while actually on screen ────────────────
    // A minimised Nyxus window goes to special:minimized and a window on
    // another desktop sits on an inactive workspace; Qt still calls both
    // "visible", so without this the monitor kept polling behind your back.
    // B-F6: this window is found by its Hyprland ADDRESS, not its (translated, shared) title. The address is learnt
    // once: the first toplevel that appears after `open` flipped true and carries our title (any toplevel that was
    // already there is skipped, so a second window with the same title cannot be mistaken for us). Afterwards the
    // lookup is a plain address compare.
    property string myAddr: ""
    property var preAddrs: ({})
    function _snapAddrs() {
        var all = (Hyprland.toplevels && Hyprland.toplevels.values) ? Hyprland.toplevels.values : [];
        var m = {};
        for (var i = 0; i < all.length; i++) m[String(all[i].address)] = true;
        win.preAddrs = m;
    }
    readonly property var hyprMe: {
        var all = (Hyprland.toplevels && Hyprland.toplevels.values) ? Hyprland.toplevels.values : [];
        var fallback = null;
        for (var i = 0; i < all.length; i++) {
            var a = String(all[i].address);
            if (win.myAddr !== "") {
                if (a === win.myAddr) return all[i];
                continue;
            }
            if (String(all[i].title || "") !== win.titleText) continue;
            if (win.preAddrs[a] !== true) return all[i];
            if (!fallback) fallback = all[i];
        }
        return win.myAddr !== "" ? null : fallback;
    }
    onHyprMeChanged: if (win.hyprMe && win.myAddr === "" && win.preAddrs[String(win.hyprMe.address)] !== true)
        win.myAddr = String(win.hyprMe.address)
    readonly property bool awayHidden: {
        var h = win.hyprMe;
        if (!h || !h.workspace) return false;
        var n = String(h.workspace.name || "");
        if (n.indexOf("special:minimized") === 0) return true;
        return h.workspace.active === false && n.indexOf("special") !== 0;
    }
    readonly property bool live: win.open && !win.awayHidden
    readonly property bool polling: win.live && !win.paused
    onLiveChanged: if (win.live && win.landed) win.refresh()

    // ── helpers ───────────────────────────────────────────────────────
    function io() {
        return win.homeDir + "/.config/quickshell/sysmon-io.py";
    }
    function kick(proc) {
        proc.running = false;
        proc.running = true;
    }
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
    function nn(v) {
        return (v === null || v === undefined || v === "") ? "—" : v;
    }
    function pctInt(v) {
        return win.hasNum(v) ? (Number(v).toFixed(0) + "%") : "—";
    }
    function pct1(v) {
        return win.hasNum(v) ? (Number(v).toFixed(1) + "%") : "—";
    }
    function kilo(v) {
        var n = Math.round(Number(v) || 0);
        if (n < 1000)
            return String(n);
        if (n < 1000000)
            return (n / 1000).toFixed(n < 10000 ? 1 : 0) + "k";
        return (n / 1000000).toFixed(1) + "M";
    }
    // Sizes in binary units, picking the unit by magnitude.
    function sizeKb(kb) {
        if (!win.hasNum(kb))
            return "—";
        var v = Number(kb);
        if (v < 1024) return v.toFixed(0) + " KiB";
        v /= 1024;
        if (v < 1024) return v.toFixed(v >= 100 ? 0 : 1) + " MiB";
        v /= 1024;
        if (v < 1024) return v.toFixed(v >= 100 ? 0 : 1) + " GiB";
        return (v / 1024).toFixed(2) + " TiB";
    }
    function sizeB(b) {
        return win.hasNum(b) ? win.sizeKb(Number(b) / 1024) : "—";
    }
    function gib(kb) {
        if (!win.hasNum(kb))
            return "—";
        var x = Number(kb) / (1024 * 1024);
        return x.toFixed(x >= 100 ? 0 : 1);
    }
    function mib(kb) {
        return win.sizeKb(kb);
    }
    function rateStr(bps, asBits) {
        if (!win.hasNum(bps))
            return "—";
        var v = Number(bps) * (asBits ? 8 : 1);
        var suf = asBits ? ["bit/s", "kbit/s", "Mbit/s", "Gbit/s"] : ["B/s", "KB/s", "MB/s", "GB/s"];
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
    function tempText(c) {
        return win.hasNum(c) ? (Number(c).toFixed(0) + " °C") : "—";
    }
    function durText(secs) {
        if (!win.hasNum(secs)) return "—";
        var s = Math.round(Number(secs));
        var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
        if (h >= 24) return Math.floor(h / 24) + "d " + (h % 24) + "h";
        if (h > 0) return h + "h " + m + "m";
        if (m > 0) return m + "m " + (s % 60) + "s";
        return s + "s";
    }
    function startText(epoch) {
        if (!epoch)
            return "—";
        var d = new Date(Number(epoch) * 1000);
        var now = new Date();
        var hh = ("0" + d.getHours()).slice(-2);
        var mm = ("0" + d.getMinutes()).slice(-2);
        if (d.toDateString() === now.toDateString())
            return hh + ":" + mm;
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + hh + ":" + mm;
    }
    function clockText(ms) {
        var d = new Date(ms);
        return ("0" + d.getHours()).slice(-2) + ":" + ("0" + d.getMinutes()).slice(-2) + ":" + ("0" + d.getSeconds()).slice(-2);
    }
    function agoText(secs) {
        if (secs >= 3600) return qsTr("%1 h").arg((secs / 3600).toFixed(secs % 3600 ? 1 : 0));
        if (secs >= 60) return qsTr("%1 min").arg((secs / 60).toFixed(secs % 60 ? 1 : 0));
        return qsTr("%1 s").arg(secs);
    }
    function stateColor(st) {
        var s = String(st || "");
        if (s === "R") return win.cTeal;
        if (s === "D") return win.cWarmGlow;
        if (s === "Z") return win.cHot;
        if (s === "T" || s === "t") return win.cLav;
        return FaceKit.instDim;
    }
    function stateWord(st) {
        return ({ R: qsTr("Running"), S: qsTr("Sleeping"), D: qsTr("Waiting (disk)"), Z: qsTr("Zombie"),
                  T: qsTr("Paused"), t: qsTr("Traced"), I: qsTr("Idle"), X: qsTr("Dead") })[String(st || "")] || String(st || "?");
    }
    function niceWord(n) {
        var v = Number(n);
        if (isNaN(v)) return "—";
        if (v <= -15) return qsTr("Very high");
        if (v <= -5) return qsTr("High");
        if (v < 5) return qsTr("Normal");
        if (v < 15) return qsTr("Low");
        return qsTr("Very low");
    }
    function bandColor(v) {
        var n = win.hasNum(v) ? Number(v) : 0;
        return n < 60 ? win.cTeal : (n < 85 ? win.cWarmGlow : win.cHot);
    }
    function tempColor(c) {
        var n = win.hasNum(c) ? Number(c) : 0;
        return n < 60 ? win.cTeal : (n < win.tempAlert ? win.cWarmGlow : win.cHot);
    }
    function copy(text) {
        Run.cmd(["wl-copy", "--", String(text)], function () { win.say(qsTr("Copied"), ""); },
                function (why) { win.say(qsTr("Couldn't copy — %1").arg(why), ""); });
    }
    function openInFiles(dir) {
        if (!dir) return;
        Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(dir)]);
        win.say(qsTr("Opened %1 in Files").arg(dir), "");
    }
    function say(text, path) {
        win.actMsg = text;
        win.noticePath = path || "";
        noticeT.restart();
    }
    Timer { id: noticeT; interval: 9000; onTriggered: { win.actMsg = ""; win.noticePath = ""; } }

    // ── history: one timestamped store, newest last ───────────────────
    // H.t holds the sample times (ms); every other key is a series aligned
    // to it, null where that source had no reading. Kept for an hour so the
    // 1 h range has data whatever range is showing. Survives closing the
    // window (the session's history), and a gap in time breaks the line.
    property var hist: ({ t: [] })
    property int histRev: 0
    property real histNow: 0
    property real seedUntil: 0
    property var _hPushed: ({})
    readonly property real histKeepMs: Math.max(3600, win.rangeSecs) * 1000
    readonly property real gapMs: Math.max(6000, win.pollMs * 3)
    function _hBegin(t) {
        win.hist.t.push(t);
        win._hPushed = {};
    }
    function _hSet(k, v) {
        var a = win.hist[k];
        if (!a) {
            a = [];
            for (var i = 0; i < win.hist.t.length - 1; i++) a.push(null);
            win.hist[k] = a;
        }
        if (win._hPushed[k]) return;
        a.push(win.hasNum(v) ? Number(v) : null);
        win._hPushed[k] = true;
    }
    function _hEnd(t) {
        var keys = Object.keys(win.hist), i;
        for (i = 0; i < keys.length; i++)
            if (keys[i] !== "t" && !win._hPushed[keys[i]])
                win.hist[keys[i]].push(null);
        var T = win.hist.t, cut = 0;
        while (cut < T.length && T[cut] < t - win.histKeepMs) cut++;
        if (T.length - cut > 4000) cut = T.length - 4000;
        if (cut > 0)
            for (i = 0; i < keys.length; i++)
                win.hist[keys[i]].splice(0, cut);
        win.histNow = t;
        win.histRev++;
    }
    function hval(k) {
        var a = win.hist[k];
        return a && a.length ? a[a.length - 1] : null;
    }
    // The desktop's own vitals (Sys.qml, the widget column's data layer) keep
    // the last few minutes of CPU and memory at a 5 s ambient cadence. On the
    // first open those samples seed the charts, so the 5 min graph is not
    // empty — marked in the hover readout as coming from desktop vitals.
    function seedFromSys() {
        if (win.hist.t.length || !Sys.ambientVitals || Sys.vitalsActive) return;
        var c = Sys.histCpu || [], m = Sys.histMem || [];
        var n = Math.min(c.length, m.length);
        if (n < 3) return;
        var now = Date.now();
        for (var i = 0; i < n; i++) {
            var t = now - (n - i) * 5000;
            win._hBegin(t);
            win._hSet("cpu", c[i]);
            win._hSet("mem", m[i]);
            win._hEnd(t);
        }
        win.seedUntil = win.hist.t[win.hist.t.length - 1];
    }
    function gid(g) {
        return String(g.id || g.vendor || "gpu");
    }
    function ingest(j) {
        win.host = j.host || win.host;
        if (j.user) win.me = j.user;
        win.kernel = j.kernel || win.kernel;
        win.uptime = j.uptime || "";
        win.uptimeSecs = Number(j.uptimeSecs) || 0;
        win.ncpu = j.ncpu || win.ncpu;
        win.nproc = (j.nproc === undefined || j.nproc === null) ? null : Number(j.nproc);
        win.dt = Number(j.dt) || 0;
        win.cpu = j.cpu || ({});
        win.mem = j.mem || ({});
        win.psi = j.psi || ({});
        win.disk = j.disk || ({});
        win.net = j.net || ({});
        win.gpu = j.gpu || ({});
        win.gpus = j.gpus || [];
        win.temps = j.temps || ({});
        win.fans = j.fans || ({});
        win.power = j.power || ({});
        win.cpuInfo = j.cpuInfo || ({});
        win.diskInfo = j.diskInfo || ({});
        win.reasons = j.reasons || ({});
        if (j.procs !== undefined && j.procs !== null) {
            win.procs = j.procs;
            if (!win.kFolded && win.procView === "tree") {
                for (var q = 0; q < j.procs.length; q++)
                    if (j.procs[q].name === "kthreadd") {
                        var cf = Object.assign({}, win.collapsed);
                        cf[String(j.procs[q].pid)] = true;
                        win.collapsed = cf;
                        win.kFolded = true;
                        break;
                    }
            }
        }

        if (!win.everLoaded)
            win.seedFromSys();
        var t = Date.now(), i;
        win._hBegin(t);
        win._hSet("cpu", win.cpuPct);
        win._hSet("user", win.split.user);
        win._hSet("sys", win.split.system);
        win._hSet("mem", win.memPct);
        win._hSet("swap", win.swapPct);
        win._hSet("load1", win.load.length ? win.load[0] : null);
        win._hSet("freq", win.avgFreq);
        win._hSet("cpuT", win.cpuTempC);
        win._hSet("hot", win.hottest ? win.hottest.c : null);
        win._hSet("rx", win.netRx);
        win._hSet("tx", win.netTx);
        win._hSet("dr", win.diskR);
        win._hSet("dw", win.diskW);
        win._hSet("busy", win.diskBusy);
        win._hSet("iopsi", win.ioPsi ? win.ioPsi.some10 : null);
        win._hSet("cpupsi", win.cpuPsi ? win.cpuPsi.some10 : null);
        win._hSet("mempsi", win.memPsi ? win.memPsi.some10 : null);
        win._hSet("gpu", win.gpuUtil);
        for (i = 0; i < win.cores.length; i++)
            win._hSet("core" + i, win.cores[i]);
        for (i = 0; i < win.ifaceList.length; i++) {
            win._hSet("rx:" + win.ifaceList[i].name, win.ifaceList[i].rxBps);
            win._hSet("tx:" + win.ifaceList[i].name, win.ifaceList[i].txBps);
        }
        for (i = 0; i < win.devList.length; i++) {
            win._hSet("dr:" + win.devList[i].name, win.devList[i].rBps);
            win._hSet("dw:" + win.devList[i].name, win.devList[i].wBps);
        }
        for (i = 0; i < win.fanList.length; i++)
            win._hSet("fan:" + win.fanList[i].id, win.fanList[i].rpm);
        for (i = 0; i < win.gpus.length; i++) {
            var g = win.gpus[i], k = win.gid(g);
            win._hSet("gu:" + k, g.utilPct);
            win._hSet("gt:" + k, g.tempC);
            win._hSet("gp:" + k, g.powerW);
            win._hSet("gc:" + k, g.clockMhz);
            win._hSet("gm:" + k, (win.hasNum(g.memUsedMb) && win.hasNum(g.memTotalMb) && g.memTotalMb > 0)
                                 ? 100 * g.memUsedMb / g.memTotalMb : null);
        }
        win._hSet("bat", win.bat ? win.bat.pct : null);
        win._hSet("batW", win.batWatts);
        win._hSet("pkgW", win.power ? win.power.packageW : null);
        win._hEnd(t);
        win.everLoaded = true;
        win.evalAlerts(t);
    }

    // ── derived model ─────────────────────────────────────────────────
    readonly property var tabs: [
        { id: "Overview", label: qsTr("Overview"), icon: "gauge" },
        { id: "Processes", label: qsTr("Processes"), icon: "list" },
        { id: "CPU", label: qsTr("CPU"), icon: "chip" },
        { id: "Memory", label: qsTr("Memory"), icon: "layers" },
        { id: "Storage", label: qsTr("Storage"), icon: "disk" },
        { id: "Network", label: qsTr("Network"), icon: "net" },
        { id: "GPU", label: qsTr("GPU"), icon: "display" },
        { id: "Thermal", label: qsTr("Thermal"), icon: "temp" },
        { id: "Power", label: qsTr("Power"), icon: "battery" },
        { id: "Startup", label: qsTr("Startup"), icon: "rocket" },
        { id: "Services", label: qsTr("Services"), icon: "wrench" }
    ]
    function stepTab(d) {
        var i = 0;
        for (var k = 0; k < win.tabs.length; k++) if (win.tabs[k].id === win.tab) i = k;
        win.tab = win.tabs[(i + d + win.tabs.length) % win.tabs.length].id;
    }

    // ── alerts: rules, sustained-for, a session log ───────────────────
    // A rule only fires after its condition has held for `alertHold` seconds,
    // so a one-sample spike does not cry wolf. Each start and clear is logged
    // with its time; with "notify" on, the start also raises a desktop
    // notification (while Monitor is open — it is the thing watching).
    property var alertSince: ({})
    property var alertLog: []
    property var alerts: []
    readonly property bool anyHot: {
        for (var i = 0; i < win.alerts.length; i++)
            if (win.alerts[i].sev === "hot")
                return true;
        return false;
    }
    function _conditions() {
        var c = [], i;
        if (win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert)
            c.push({ key: "cpu", label: qsTr("CPU at %1%").arg(win.cpuPct.toFixed(0)), sev: "hot", tab: "CPU" });
        if (win.hasNum(win.memPct) && win.memPct >= win.memAlert)
            c.push({ key: "mem", label: qsTr("Memory at %1%").arg(win.memPct.toFixed(0)), sev: win.memPct >= 95 ? "hot" : "warn", tab: "Memory" });
        if (win.hasNum(win.swapPct) && win.swapPct >= win.swapAlert && win.mem.swapTotalKb > 0)
            c.push({ key: "swap", label: qsTr("Swap at %1%").arg(win.swapPct.toFixed(0)), sev: "warn", tab: "Memory" });
        for (i = 0; i < win.fsList.length; i++) {
            var f = win.fsList[i];
            if (Number(f.pct) >= win.diskAlert)
                c.push({ key: "fs:" + f.mount, label: qsTr("%1 is %2% full").arg(f.mount).arg(Number(f.pct).toFixed(0)), sev: Number(f.pct) >= 97 ? "hot" : "warn", tab: "Storage" });
        }
        if (win.ioPsi && win.hasNum(win.ioPsi.some10) && Number(win.ioPsi.some10) >= 40)
            c.push({ key: "iopsi", label: qsTr("Storage stalls %1%").arg(Number(win.ioPsi.some10).toFixed(0)), sev: Number(win.ioPsi.some10) >= 60 ? "hot" : "warn", tab: "Storage" });
        if (win.hottest && win.hasNum(win.hottest.c) && Number(win.hottest.c) >= win.tempAlert)
            c.push({ key: "temp", label: qsTr("%1 at %2 °C").arg(win.hottest.name).arg(Number(win.hottest.c).toFixed(0)), sev: "hot", tab: "Thermal" });
        if (win.bat && win.bat.status === "Discharging" && win.hasNum(win.bat.pct) && Number(win.bat.pct) <= win.battAlert)
            c.push({ key: "bat", label: qsTr("Battery at %1%").arg(Number(win.bat.pct).toFixed(0)), sev: Number(win.bat.pct) <= 7 ? "hot" : "warn", tab: "Power" });
        return c;
    }
    function evalAlerts(t) {
        var conds = win._conditions(), since = win.alertSince, act = [], seen = {}, i, log = win.alertLog.slice();
        var before = {};
        for (i = 0; i < win.alerts.length; i++) before[win.alerts[i].key] = win.alerts[i];
        for (i = 0; i < conds.length; i++) {
            var c = conds[i];
            seen[c.key] = true;
            if (!since[c.key]) since[c.key] = t;
            if (t - since[c.key] >= win.alertHold * 1000) {
                act.push(c);
                if (!before[c.key]) {
                    log.unshift({ t: t, label: c.label, sev: c.sev, tab: c.tab, kind: "start" });
                    if (win.alertNotify)
                        Sys.announce(qsTr("Monitor: %1").arg(c.label), qsTr("Held for %1 s").arg(win.alertHold), "Monitor", "notification");
                }
            }
        }
        var ks = Object.keys(since);
        for (i = 0; i < ks.length; i++)
            if (!seen[ks[i]]) {
                if (before[ks[i]])
                    log.unshift({ t: t, label: qsTr("%1 — back to normal").arg(before[ks[i]].label), sev: "ok", tab: before[ks[i]].tab, kind: "clear" });
                delete since[ks[i]];
            }
        if (log.length > 60) log = log.slice(0, 60);
        win.alertSince = since;
        win.alerts = act;
        if (log.length !== win.alertLog.length || (log.length && log[0] !== win.alertLog[0]))
            win.alertLog = log;
    }
    readonly property var gaps: {
        var g = [];
        if (win.everLoaded) {
            if (!win.psi || win.psi.available === false)
                g.push(win.unavailable("psi", win.psi && win.psi.reason ? win.psi.reason : "pressure stall information is unavailable"));
            if (!win.temps || win.temps.available === false)
                g.push(win.unavailable("temps", win.temps && win.temps.reason ? win.temps.reason : "thermal sensors are unavailable"));
            if (win.disk && win.disk.ratesReason)
                g.push(win.unavailable("diskRates", win.disk.ratesReason));
            if (win.net && win.net.ratesReason)
                g.push(win.unavailable("netRates", win.net.ratesReason));
        }
        return g;
    }

    readonly property var cpuParts: {
        var s = win.split;
        if (!s || !win.hasNum(s.idle))
            return [];
        return [
            { key: qsTr("User"), val: Number(s.user) || 0, color: win.cTeal },
            { key: qsTr("System"), val: Number(s.system) || 0, color: win.cPlum },
            { key: qsTr("Nice"), val: Number(s.nice) || 0, color: win.cLav },
            { key: qsTr("I/O wait"), val: Number(s.iowait) || 0, color: win.cWarmGlow },
            { key: qsTr("IRQ"), val: (Number(s.irq) || 0) + (Number(s.steal) || 0), color: win.cWarm },
            { key: qsTr("Idle"), val: Math.max(0, Number(s.idle) || 0), color: Theme.soften(win.accentHair, 0.4) }
        ];
    }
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
            { key: qsTr("Programs"), val: app / total * 100, color: win.cTeal, kb: app },
            { key: qsTr("Cache"), val: cache / total * 100, color: win.cPlum, kb: cache },
            { key: qsTr("Buffers"), val: buf / total * 100, color: win.cLav, kb: buf },
            { key: qsTr("Free"), val: free / total * 100, color: Theme.soften(win.accentHair, 0.4), kb: free }
        ];
    }
    // Top consumers, straight from the latest process sample.
    function topBy(kind, n) {
        var src = (win.procs || []).slice(), key;
        var gmap = win.gpuByPid;
        src = src.filter(function (p) { return p.pid > 0; });
        if (kind === 0) src.sort(function (a, b) { return (b.cpu || 0) - (a.cpu || 0); });
        else if (kind === 1) src.sort(function (a, b) { return (b.rssKb || 0) - (a.rssKb || 0); });
        else if (kind === 2) src.sort(function (a, b) { return ((b.rBps || 0) + (b.wBps || 0)) - ((a.rBps || 0) + (a.wBps || 0)); });
        else {
            var rows = [];
            var ks = Object.keys(gmap);
            for (var i = 0; i < ks.length; i++) rows.push({ pid: Number(ks[i]), name: gmap[ks[i]].name, gpu: gmap[ks[i]].pct });
            rows.sort(function (a, b) { return b.gpu - a.gpu; });
            return rows.slice(0, n);
        }
        return src.slice(0, n);
    }
    readonly property var topRows: { var _r = win.histRev; return win.topBy(win.topKind, 6); }

    // ── per-process extras: GPU %, connections ────────────────────────
    readonly property var gpuByPid: {
        var out = {}, i, d = win.gpuProcData || {};
        var drm = d.drm && d.drm.rows ? d.drm.rows : [];
        for (i = 0; i < drm.length; i++)
            out[String(drm[i].pid)] = { pct: Number(drm[i].pct) || 0, name: drm[i].name, src: (drm[i].drivers || []).join(", ") };
        var nv = d.procs || [];
        for (i = 0; i < nv.length; i++) {
            var k = String(nv[i].pid), cur = out[k] || { pct: 0, name: nv[i].name, src: "" };
            cur.pct = Math.min(100, cur.pct + (Number(nv[i].sm) || 0));
            cur.src = cur.src.length ? cur.src + ", nvidia" : "nvidia";
            cur.memMb = nv[i].memMb;
            out[k] = cur;
        }
        return out;
    }
    readonly property var netByPid: (win.connData && win.connData.byPid) ? win.connData.byPid : ({})
    readonly property var netReadable: {
        var m = {}, a = (win.connData && win.connData.readable) ? win.connData.readable : [];
        for (var i = 0; i < a.length; i++) m[String(a[i])] = true;
        return m;
    }
    // Open sockets of a process; 0 when we could read its fds and found none;
    // -1 (shown "—") when the kernel would not let us look (another user's).
    function netCount(pid) {
        var n = win.netByPid[String(pid)];
        if (n !== undefined) return Number(n);
        return win.netReadable[String(pid)] ? 0 : -1;
    }

    // ── process table ─────────────────────────────────────────────────
    readonly property var colDefs: [
        { id: "name", label: qsTr("Name"), w: 0, min: 150, alignRight: false, tip: qsTr("Program name. In the tree view its children sit under it.") },
        { id: "pid", label: qsTr("PID"), w: 62, alignRight: true, tip: qsTr("Process ID") },
        { id: "user", label: qsTr("User"), w: 78, alignRight: false, tip: qsTr("Who owns the process") },
        { id: "state", label: qsTr("Status"), w: 84, alignRight: false, tip: qsTr("Running, sleeping, waiting for disk, paused…") },
        { id: "cpu", label: qsTr("CPU"), w: 60, alignRight: true, tip: qsTr("Share of one core over the last refresh (100% = one core busy)") },
        { id: "mem", label: qsTr("Memory"), w: 80, alignRight: true, tip: qsTr("Resident memory (RSS)") },
        { id: "disk", label: qsTr("Disk"), w: 84, alignRight: true, tip: qsTr("Read + write rate. Other users' processes are not readable without administrator rights.") },
        { id: "net", label: qsTr("Net"), w: 52, alignRight: true, tip: qsTr("Open network connections. Per-process bandwidth needs administrator rights on Linux.") },
        { id: "gpu", label: qsTr("GPU"), w: 56, alignRight: true, tip: qsTr("GPU engine use (Intel/AMD from the kernel's per-client stats, NVIDIA from the driver)") },
        { id: "threads", label: qsTr("Threads"), w: 64, alignRight: true, tip: qsTr("Thread count") },
        { id: "nice", label: qsTr("Priority"), w: 74, alignRight: false, tip: qsTr("Scheduling priority (nice value)") },
        { id: "cputime", label: qsTr("CPU time"), w: 76, alignRight: true, tip: qsTr("Total processor time used since it started") },
        { id: "started", label: qsTr("Started"), w: 76, alignRight: true, tip: qsTr("When it started") },
        { id: "cmd", label: qsTr("Command line"), w: 0, min: 140, alignRight: false, tip: qsTr("Full command line") }
    ]
    readonly property var visCols: {
        var out = [];
        for (var i = 0; i < win.colDefs.length; i++) {
            var c = win.colDefs[i];
            if (c.id === "name" || win.procColsOn.indexOf(c.id) >= 0) out.push(c);
        }
        return out;
    }
    function colWidth(c) {
        var w = win.colW[c.id];
        return win.hasNum(w) ? Number(w) : c.w;
    }
    function setColOn(id, on) {
        var a = win.procColsOn.slice(), i = a.indexOf(id);
        if (on && i < 0) a.push(id);
        if (!on && i >= 0) a.splice(i, 1);
        win.procColsOn = a;
        SettingsStore.setValue("app_mon_proc_cols", a.join(","));
    }
    function setSort(id) {
        if (win.procSort === id) win.procDesc = !win.procDesc;
        else {
            win.procSort = id;
            win.procDesc = !(id === "name" || id === "user" || id === "state" || id === "cmd" || id === "pid");
        }
        SettingsStore.setValue("app_mon_proc_sort", win.procSort);
        SettingsStore.setValue("app_mon_proc_desc", win.procDesc);
    }
    function columnsMenu() {
        var rows = [];
        for (var i = 0; i < win.colDefs.length; i++) {
            (function (c) {
                if (c.id === "name") return;
                var on = win.procColsOn.indexOf(c.id) >= 0;
                rows.push({ label: c.label, check: on, action: function () { win.setColOn(c.id, !on); } });
            })(win.colDefs[i]);
        }
        rows.push({ separator: true }, { label: qsTr("Reset columns"), action: function () {
            win.procColsOn = ["name", "pid", "user", "state", "cpu", "mem", "disk", "net", "gpu"];
            win.colW = ({});
            SettingsStore.setValue("app_mon_proc_cols", "");
        } });
        Menu.openAtPointer(rows, null, qsTr("Columns"), 0, 0);
    }
    function sortVal(p, k) {
        if (k === "name") return String(p.name).toLowerCase();
        if (k === "user") return String(p.user).toLowerCase();
        if (k === "state") return String(p.state);
        if (k === "cmd") return String(p.cmd || p.name).toLowerCase();
        if (k === "pid") return p.pid || 0;
        if (k === "mem") return p.rssKb || 0;
        if (k === "disk") return (win.hasNum(p.rBps) || win.hasNum(p.wBps)) ? (Number(p.rBps) || 0) + (Number(p.wBps) || 0) : -1;
        if (k === "net") return win.netCount(p.pid);
        if (k === "gpu") { var g = win.gpuByPid[String(p.pid)]; return g ? g.pct : -1; }
        if (k === "threads") return p.threads || 0;
        if (k === "nice") return p.nice || 0;
        if (k === "cputime") return p.cpuSecs || 0;
        if (k === "started") return p.startEpoch || 0;
        return p.cpu || 0;
    }
    function cmpProcs(a, b) {
        var k = win.procSort, va = win.sortVal(a, k), vb = win.sortVal(b, k), r;
        if (typeof va === "string") r = va < vb ? -1 : (va > vb ? 1 : 0);
        else r = va - vb;
        if (r === 0) r = (a.pid || 0) - (b.pid || 0);
        return win.procDesc ? -r : r;
    }
    function matchProc(p, q) {
        if (win.procScope === "mine" && String(p.user) !== win.me) return false;
        if (win.procScope === "active" && !(p.state === "R" || p.state === "D" || (p.cpu || 0) >= 0.5)) return false;
        if (!q.length) return true;
        var hay = (String(p.name) + " " + String(p.pid) + " " + String(p.user) + " " + String(p.cmd)).toLowerCase();
        return hay.indexOf(q) >= 0;
    }
    readonly property var shownProcs: {
        var _n = win.netByPid, _g = win.gpuByPid;          // re-sort when these land
        var q = win.procFilter.trim().toLowerCase();
        var src = win.procs || [], out = [], i;
        if (win.procView !== "tree") {
            for (i = 0; i < src.length; i++)
                if (win.matchProc(src[i], q)) out.push(src[i]);
            out.sort(win.cmpProcs);
            return out.map(function (p) { return { p: p, depth: 0, kids: 0 }; });
        }
        // TREE: parent → children, siblings sorted by the chosen column. With a
        // filter, matches show with the ancestors that lead to them.
        var byPid = {}, kids = {};
        for (i = 0; i < src.length; i++) byPid[src[i].pid] = src[i];
        for (i = 0; i < src.length; i++) {
            var pp = src[i].ppid;
            if (byPid[pp] !== undefined && pp !== src[i].pid) (kids[pp] = kids[pp] || []).push(src[i]);
        }
        var keep = null;
        if (q.length || win.procScope !== "all") {
            keep = {};
            for (i = 0; i < src.length; i++)
                if (win.matchProc(src[i], q)) {
                    var x = src[i], guard = 0;
                    while (x && !keep[x.pid] && guard++ < 64) { keep[x.pid] = true; x = byPid[x.ppid]; }
                }
        }
        var roots = [];
        for (i = 0; i < src.length; i++)
            if (byPid[src[i].ppid] === undefined || src[i].ppid === src[i].pid) roots.push(src[i]);
        var walk = function (list, depth) {
            list.sort(win.cmpProcs);
            for (var j = 0; j < list.length; j++) {
                var p = list[j];
                if (keep && !keep[p.pid]) continue;
                var ch = kids[p.pid] || [];
                var nk = keep ? ch.filter(function (c) { return keep[c.pid]; }).length : ch.length;
                out.push({ p: p, depth: depth, kids: nk });
                if (nk && !(win.collapsed[String(p.pid)] && !keep)) walk(ch, depth + 1);
            }
        };
        walk(roots, 0);
        return out;
    }
    function toggleCollapse(pid) {
        var c = Object.assign({}, win.collapsed);
        if (c[String(pid)]) delete c[String(pid)];
        else c[String(pid)] = true;
        win.collapsed = c;
    }
    ListModel { id: procModel }
    function _procRow(e) {
        var p = e.p;
        var c = Number(p.cpu), rb = Number(p.rBps), wb = Number(p.wBps);
        var g = win.gpuByPid[String(p.pid)];
        return {
            pid: Number(p.pid) || 0, ppid: Number(p.ppid) || 0, name: String(p.name || ""), cmd: String(p.cmd || ""),
            user: String(p.user || ""), state: String(p.state || ""),
            cpu: (p.cpu === null || p.cpu === undefined || isNaN(c)) ? -1 : c,
            rssKb: Number(p.rssKb) || 0,
            rBps: (p.rBps === null || p.rBps === undefined || isNaN(rb)) ? -1 : rb,
            wBps: (p.wBps === null || p.wBps === undefined || isNaN(wb)) ? -1 : wb,
            threads: Number(p.threads) || 0, nice: Number(p.nice) || 0,
            cpuSecs: Number(p.cpuSecs) || 0, startEpoch: Number(p.startEpoch) || 0,
            gpu: g ? Number(g.pct) : -1, net: win.netCount(p.pid),
            depth: e.depth, kids: e.kids, folded: !!win.collapsed[String(p.pid)]
        };
    }
    // Reconcile procModel with shownProcs by PID: drop rows that are gone,
    // move/insert the rest into order, `set` only what changed. Never a full
    // rebuild (fix-apps 2026-11-27: that grew the shell ~100 MB a second).
    function syncProcs() {
        if (win.tab !== "Processes" || !win.open) {
            if (procModel.count) procModel.clear();
            return;
        }
        var src = win.shownProcs, want = {}, i, j;
        for (i = 0; i < src.length; i++) want[src[i].p.pid] = true;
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
    onTabChanged: {
        win.syncProcs();
        if (win.live) win.kickPage();
    }
    readonly property var selProc: {
        if (!win.selPid)
            return null;
        for (var i = 0; i < win.procs.length; i++)
            if (win.procs[i].pid === win.selPid)
                return win.procs[i];
        return null;
    }
    function selIndex() {
        for (var i = 0; i < procModel.count; i++)
            if (procModel.get(i).pid === win.selPid) return i;
        return -1;
    }
    function moveSel(d) {
        if (!procModel.count) return;
        var i = win.selIndex();
        i = i < 0 ? (d > 0 ? 0 : procModel.count - 1) : Math.max(0, Math.min(procModel.count - 1, i + d));
        win.selPid = procModel.get(i).pid;
        procList.positionViewAtIndex(i, ListView.Contain);
        if (win.detailPid) win.openDetail(win.selPid);
    }
    function findProc(pid) {
        for (var i = 0; i < win.procs.length; i++) if (win.procs[i].pid === pid) return win.procs[i];
        return null;
    }
    // Jump from anywhere (top consumers, a service, a connection) to a process.
    function showProcess(pid) {
        if (!pid) return;
        win.tab = "Processes";
        win.procFilter = "";
        filtField.text = "";
        win.procScope = "all";
        win.selPid = Number(pid);
        Qt.callLater(function () {
            var i = win.selIndex();
            if (i >= 0) procList.positionViewAtIndex(i, ListView.Center);
            procList.forceActiveFocus();
        });
    }

    // ── actions ───────────────────────────────────────────────────────
    Process {
        id: act
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok) {
                        var extra = j.count !== undefined && j.count > 1 ? qsTr(" (%1 processes)").arg(j.count) : "";
                        win.say(win.actVerb + qsTr(" — done") + extra, "");
                    } else if (j && j.error === "denied")
                        win.say(win.actVerb + qsTr(" — not allowed: it belongs to another user (needs administrator rights)"), "");
                    else if (j && j.error === "gone")
                        win.say(win.actVerb + qsTr(" — it had already exited"), "");
                    else
                        win.say(win.actVerb + " — " + (j && j.error ? j.error : qsTr("failed")), "");
                } catch (e) {
                    win.say(win.actVerb + qsTr(" — no response"), "");
                }
                win.refresh();
            }
        }
    }
    function doAction(args, verb) {
        win.actVerb = verb;
        act.command = ["python3", win.io()].concat(args);
        win.kick(act);
    }
    // Raising priority (a lower nice value) needs administrator rights on
    // Linux; it goes through the system's own authentication prompt.
    Process {
        id: rootAct
        running: false
        property string verb: ""
        onExited: function (code) {
            win.say(rootAct.verb + (code === 0 ? qsTr(" — done") : qsTr(" — not changed (authentication cancelled or refused)")), "");
            win.refresh();
        }
    }
    readonly property var criticalNames: ["hyprland", "start-hyprland", "qs", "quickshell", "systemd",
        "nyxus-shell-supervisor", "greetd", "sddm", "dbus-daemon", "dbus-broker", "systemd-logind",
        "pipewire", "wireplumber", "xdg-desktop-portal-hyprland", "nyxus-supervisor", "kthreadd"]
    function isCritical(p) {
        if (!p) return false;
        var n = String(p.name || "").toLowerCase();
        var c = String(p.cmd || "").toLowerCase();
        for (var i = 0; i < win.criticalNames.length; i++)
            if (n === win.criticalNames[i]) return true;
        return c.indexOf("nyxus-shell-supervisor") >= 0 || c.indexOf("quickshell") >= 0
               || (c.indexOf("hyprland") >= 0 && c.indexOf("hyprctl") < 0 && n.indexOf("hypr") === 0);
    }
    function procLabel(p) {
        return p ? (String(p.name || "?") + "  (PID " + p.pid + ")") : "";
    }
    function childCount(pid) {
        var n = 0;
        for (var i = 0; i < win.procs.length; i++) if (win.procs[i].ppid === pid) n++;
        return n;
    }
    // kind: term | kill | tree | hup | stop | cont | nice:<n>
    function askAction(kind) {
        var p = win.selProc;
        if (!p || win.selPid <= 1) return;
        var pid = String(p.pid), lbl = win.procLabel(p);
        var spec = { detail: lbl, cancelLabel: qsTr("Keep running") };
        var nv = 0;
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
        } else if (kind === "tree") {
            var nk = win.childCount(p.pid);
            spec.title = qsTr("End this task and everything it started?");
            spec.body = qsTr("%1 and its child processes (%2 direct) will be asked to close, the children first. Unsaved work in any of them may be lost.").arg(p.name).arg(nk);
            spec.choices = [{ id: "go", label: qsTr("End process tree") }, { id: "force", label: qsTr("Force quit tree"), danger: true }];
            spec.defaultId = "go";
        } else if (kind === "hup") {
            spec.title = qsTr("Send a reload signal?");
            spec.body = qsTr("HUP asks the program to re-read its settings. Some programs quit instead.");
            spec.choices = [{ id: "go", label: qsTr("Send reload") }];
            spec.defaultId = "go";
        } else if (kind === "stop") {
            spec.title = qsTr("Pause this task?");
            spec.body = qsTr("It freezes where it is and uses no processor until you resume it. A paused window stops responding until then.");
            spec.choices = [{ id: "go", label: qsTr("Pause") }];
            spec.defaultId = "go";
        } else if (kind === "cont") {
            win.doAction(["signal", pid, "CONT"], qsTr("Resumed %1").arg(lbl));
            return;
        } else if (kind.indexOf("nice:") === 0) {
            nv = Number(kind.substring(5));
            spec.title = qsTr("Set priority to %1?").arg(win.niceWord(nv));
            spec.body = nv < Number(p.nice || 0)
                ? qsTr("Raising priority needs administrator rights; you will be asked to authenticate. It will get the processor ahead of normal programs.")
                : qsTr("It will yield to other programs when the processor is busy, so it may run slower.");
            spec.choices = [{ id: "go", label: qsTr("Change priority") }];
            spec.defaultId = "go";
        } else return;
        if ((kind === "term" || kind === "kill" || kind === "tree" || kind === "hup" || kind === "stop") && win.isCritical(p))
            spec.warn = qsTr("This is part of your running desktop. Ending or pausing it can freeze or close every window or log you out.");
        ask.show(spec, function (id) {
            if (id === "") return;
            var finish = function () {
                if (kind.indexOf("nice:") === 0) {
                    if (nv < Number(p.nice || 0)) {
                        rootAct.verb = qsTr("Priority of %1").arg(lbl);
                        rootAct.command = ["/usr/bin/pkexec", "/usr/bin/renice", "-n", String(nv), "-p", pid];
                        win.kick(rootAct);
                    } else
                        win.doAction(["renice", pid, String(nv)], qsTr("Priority of %1 set to %2").arg(lbl).arg(win.niceWord(nv)));
                } else if (kind === "tree")
                    win.doAction(["signal-tree", pid, id === "force" ? "KILL" : "TERM"], (id === "force" ? qsTr("Force quit tree of %1") : qsTr("End process tree sent to %1")).arg(lbl));
                else if (kind === "stop")
                    win.doAction(["signal", pid, "STOP"], qsTr("Paused %1").arg(lbl));
                else {
                    var sig = (kind === "kill" || id === "force") ? "KILL" : (kind === "hup" ? "HUP" : "TERM");
                    win.doAction([sig === "KILL" ? "kill" : "signal", pid, sig],
                                 (sig === "KILL" ? qsTr("Force quit %1") : (sig === "HUP" ? qsTr("Reload sent to %1") : qsTr("End task sent to %1"))).arg(lbl));
                }
            };
            if (spec.warn && spec.warn.length) {
                ask.show({ title: qsTr("Really do this to %1?").arg(String(p.name || pid)), detail: lbl,
                           body: qsTr("This runs your desktop. If it stops, windows close and you may have to sign in again."),
                           warn: qsTr("This cannot be undone."),
                           choices: [{ id: "yes", label: qsTr("Yes, do it"), danger: true }], defaultId: "",
                           cancelLabel: qsTr("No, keep it running") },
                         function (id2) { if (id2 === "yes") finish(); });
            } else finish();
        });
    }
    function openProcMenu(pid) {
        win.selPid = pid;
        var p = win.findProc(pid);
        if (!p) return;
        var paused = p.state === "T";
        var exeDir = (win.detail && win.detail.pid === pid) ? win.detail.exeDir : null;
        Menu.openAtPointer([
            { label: qsTr("End task"), hint: qsTr("Del"), enabled: pid > 1, action: function () { win.askAction("term"); } },
            { label: qsTr("Force quit"), hint: qsTr("Shift+Del"), danger: true, enabled: pid > 1, action: function () { win.askAction("kill"); } },
            { label: qsTr("End process tree"), enabled: pid > 1 && win.childCount(pid) > 0, action: function () { win.askAction("tree"); } },
            { separator: true },
            { label: paused ? qsTr("Resume") : qsTr("Pause"), enabled: pid > 1, action: function () { win.askAction(paused ? "cont" : "stop"); } },
            { label: qsTr("Reload (HUP)"), enabled: pid > 1, action: function () { win.askAction("hup"); } },
            { label: qsTr("Priority"), enabled: pid > 1, items: [
                { label: qsTr("Very high"), check: Number(p.nice) <= -15, action: function () { win.askAction("nice:-15"); } },
                { label: qsTr("High"), check: Number(p.nice) <= -5 && Number(p.nice) > -15, action: function () { win.askAction("nice:-5"); } },
                { label: qsTr("Normal"), check: Number(p.nice) > -5 && Number(p.nice) < 5, action: function () { win.askAction("nice:0"); } },
                { label: qsTr("Low"), check: Number(p.nice) >= 5 && Number(p.nice) < 15, action: function () { win.askAction("nice:5"); } },
                { label: qsTr("Very low"), check: Number(p.nice) >= 15, action: function () { win.askAction("nice:19"); } }
            ] },
            { label: qsTr("Set CPU affinity…"), enabled: pid > 1, action: function () { win.openAffinity(pid); } },
            { separator: true },
            { label: qsTr("Properties"), hint: qsTr("Enter"), action: function () { win.openDetail(pid); } },
            { label: qsTr("Open file location"), action: function () { win.openLocation(pid); } },
            { label: qsTr("Go to parent"), enabled: !!win.findProc(p.ppid), action: function () { win.showProcess(p.ppid); } },
            { separator: true },
            { label: qsTr("Copy"), items: [
                { label: qsTr("Name"), action: function () { win.copy(p.name); } },
                { label: qsTr("PID"), action: function () { win.copy(p.pid); } },
                { label: qsTr("Command line"), action: function () { win.copy(p.cmd || p.name); } },
                { label: qsTr("Row (tab-separated)"), action: function () { win.copy(win.rowText(p)); } }
            ] }
        ], null, String(p.name || pid), 0, 0);
    }
    function rowText(p) {
        return [p.pid, p.name, p.user, win.stateWord(p.state), (Number(p.cpu) || 0).toFixed(1) + "%", win.sizeKb(p.rssKb), p.threads, p.nice, p.cmd].join("\t");
    }
    // "Open file location": the folder of the program's executable, read
    // from /proc/<pid>/exe by the detail helper (one quick call).
    property int locPid: 0
    function openLocation(pid) {
        win.locPid = pid;
        locProc.command = ["python3", win.io(), "detail", String(pid)];
        win.kick(locProc);
    }
    Process {
        id: locProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok && j.exeDir) win.openInFiles(j.exeDir);
                    else win.say(qsTr("No file location — %1").arg(j && j.reasons && j.reasons.exe ? j.reasons.exe : (j && j.error ? j.error : qsTr("unknown"))), "");
                } catch (e) { win.say(qsTr("No file location"), ""); }
            }
        }
    }

    // ── details drawer ────────────────────────────────────────────────
    function openDetail(pid) {
        win.detailPid = pid;
        win.selPid = pid;
        if (!detailProc.running) {
            detailProc.command = ["python3", win.io(), "detail", String(pid)];
            win.kick(detailProc);
        }
    }
    function closeDetail() {
        win.detailPid = 0;
        win.detail = null;
        procList.forceActiveFocus();
    }
    Process {
        id: detailProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok && j.pid === win.detailPid) win.detail = j;
                    else if (j && j.error === "gone" && win.detailPid) win.detail = { ok: false, pid: win.detailPid, gone: true };
                } catch (e) { }
            }
        }
    }

    // ── CPU affinity sheet ────────────────────────────────────────────
    property int affPid: 0
    property var affSel: []
    function openAffinity(pid) {
        win.affPid = pid;
        var d = (win.detail && win.detail.pid === pid && win.detail.affinity) ? win.detail.affinity : null;
        var a = [];
        for (var i = 0; i < Math.max(1, win.ncpu); i++) a.push(d ? d.indexOf(i) >= 0 : true);
        win.affSel = a;
        affSheet.shown = true;
        affProbe.command = ["python3", win.io(), "detail", String(pid)];
        win.kick(affProbe);
    }
    Process {
        id: affProbe
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok && j.affinity && j.pid === win.affPid) {
                        var a = [];
                        for (var i = 0; i < Math.max(1, win.ncpu); i++) a.push(j.affinity.indexOf(i) >= 0);
                        win.affSel = a;
                    }
                } catch (e) { }
            }
        }
    }
    function applyAffinity() {
        var cpus = [];
        for (var i = 0; i < win.affSel.length; i++) if (win.affSel[i]) cpus.push(i);
        if (!cpus.length) { win.say(qsTr("Pick at least one processor"), ""); return; }
        var p = win.findProc(win.affPid);
        win.doAction(["affinity", String(win.affPid), cpus.join(",")],
                     qsTr("%1 may now run on %2 of %3 processors").arg(p ? p.name : win.affPid).arg(cpus.length).arg(win.affSel.length));
        affSheet.shown = false;
    }

    // ── page data: helpers that run only while their page shows ───────
    function kickPage() {
        if (win.tab === "Processes") {
            if (!conProc.running) win.kick(conProc);
            if (!gpuProc.running) win.kick(gpuProc);
        } else if (win.tab === "Network") {
            if (!conProc.running) win.kick(conProc);
            if (!addrProc.running) win.kick(addrProc);
        } else if (win.tab === "GPU" || win.tab === "Overview") {
            if (!gpuProc.running) win.kick(gpuProc);
        } else if (win.tab === "Services") {
            if (!svcProc.running) win.kick(svcProc);
        } else if (win.tab === "Startup") {
            if (!startProc.running) win.kick(startProc);
            if (!sessProc.running) win.kick(sessProc);
            if (!svcProc.running && !win.svc.rows.length) win.kick(svcProc);
        }
    }
    property int tick: 0
    function onTick() {
        win.tick++;
        win.refresh();
        if (win.tab === "Processes") {
            if (win.tick % 3 === 0 && !conProc.running) win.kick(conProc);
            if (win.tick % 2 === 0 && !gpuProc.running) win.kick(gpuProc);
            if (win.detailPid && !detailProc.running) {
                detailProc.command = ["python3", win.io(), "detail", String(win.detailPid)];
                win.kick(detailProc);
            }
        } else if (win.tab === "Network") {
            if (!conProc.running) win.kick(conProc);
            if (win.tick % 5 === 0 && !addrProc.running) win.kick(addrProc);
        } else if (win.tab === "GPU" || win.tab === "Overview") {
            if (win.tick % 2 === 0 && !gpuProc.running) win.kick(gpuProc);
        } else if (win.tab === "Services") {
            if (win.tick % 5 === 0 && !svcProc.running) win.kick(svcProc);
        }
    }
    function jsonInto(text, apply) {
        try {
            var j = JSON.parse(String(text));
            if (j) apply(j);
        } catch (e) {
            console.warn("[Sysmon] helper parse failed: " + e);
        }
    }
    Process {
        id: conProc
        running: false
        command: ["python3", win.io(), "conns"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.connData = j; }) }
    }
    Process {
        id: gpuProc
        running: false
        command: ["python3", win.io(), "gpuprocs"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.gpuProcData = j; }) }
    }
    Process {
        id: addrProc
        running: false
        command: ["python3", win.io(), "ifaddrs"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.addrs = j.ifaces || ({}); }) }
    }
    Process {
        id: svcProc
        running: false
        command: ["python3", win.io(), "services"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.svc = j; }) }
    }
    Process {
        id: startProc
        running: false
        command: ["python3", win.io(), "startup"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.startupApps = j; }) }
    }
    Process {
        id: sessProc
        running: false
        command: ["python3", win.io(), "session"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.session = j; }) }
    }
    // Startup toggle: writes a USER override (Hidden=true/false) the way
    // every desktop does; system files are never edited, nothing deleted.
    Process {
        id: toggleProc
        running: false
        property string what: ""
        stdout: StdioCollector {
            onStreamFinished: win.jsonInto(this.text, function (j) {
                win.say(j.ok ? (j.enabled ? qsTr("%1 will start when you sign in").arg(toggleProc.what)
                                          : qsTr("%1 will no longer start when you sign in").arg(toggleProc.what))
                             : qsTr("Could not change %1 — %2").arg(toggleProc.what).arg(j.error || "?"), "");
                win.kick(startProc);
            })
        }
    }
    readonly property string desktopName: Quickshell.env("XDG_CURRENT_DESKTOP") || "Hyprland"
    // dex (the session's autostart runner) honours OnlyShowIn / NotShowIn, so
    // an entry for GNOME only never starts here even when it is switched on.
    function startsHere(r) {
        var me = win.desktopName.split(":");
        var only = String(r.onlyShowIn || "").split(";").filter(function (x) { return x.length; });
        var not = String(r.notShowIn || "").split(";").filter(function (x) { return x.length; });
        if (only.length && !only.some(function (x) { return me.indexOf(x) >= 0; })) return false;
        if (not.some(function (x) { return me.indexOf(x) >= 0; })) return false;
        return true;
    }
    function setStartup(row, on) {
        toggleProc.what = row.name;
        toggleProc.command = ["python3", win.io(), "startup-toggle", row.file, on ? "on" : "off"];
        win.kick(toggleProc);
    }

    // ── export ────────────────────────────────────────────────────────
    readonly property string exportDir: win.homeDir + "/Downloads"
    Process {
        id: expProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: win.jsonInto(this.text, function (j) {
                if (j.ok) {
                    var name = String(j.path).split("/").pop();
                    win.say(qsTr("Saved %1").arg(name), j.path);
                } else win.say(qsTr("Export failed — %1").arg(j.error || "?"), "");
            })
        }
    }
    property string _pendingCsv: ""
    Process {
        id: histProc
        running: false
        stdinEnabled: true
        onStarted: {
            histProc.write(win._pendingCsv);
            win._pendingCsv = "";
            histProc.stdinEnabled = false;      // closes stdin: the helper reads to EOF
        }
        stdout: StdioCollector {
            onStreamFinished: win.jsonInto(this.text, function (j) {
                if (j.ok) win.say(qsTr("Saved %1 (%2 samples)").arg(String(j.path).split("/").pop()).arg(j.rows), j.path);
                else win.say(qsTr("Export failed — %1").arg(j.error || "?"), "");
            })
        }
    }
    function historyCsv() {
        var keys = Object.keys(win.hist).filter(function (k) { return k !== "t"; }).sort();
        var lines = ["time," + keys.join(",")], T = win.hist.t;
        for (var i = 0; i < T.length; i++) {
            var row = [new Date(T[i]).toISOString()];
            for (var k = 0; k < keys.length; k++) {
                var v = win.hist[keys[k]][i];
                row.push(v === null || v === undefined ? "" : String(Math.round(v * 100) / 100));
            }
            lines.push(row.join(","));
        }
        return lines.join("\n") + "\n";
    }
    function exportKind(kind) {
        if (kind === "history") {
            if (!win.hist.t.length) { win.say(qsTr("No history yet"), ""); return; }
            if (histProc.running) return;
            win._pendingCsv = win.historyCsv();
            histProc.command = ["python3", win.io(), "export-history", win.exportDir];
            histProc.stdinEnabled = true;
            histProc.running = true;
            return;
        }
        expProc.command = ["python3", win.io(), "export", kind === "csv" ? "csv" : "json", win.exportDir];
        win.kick(expProc);
    }
    function exportMenu() {
        Menu.openAtPointer([
            { label: qsTr("Full snapshot (JSON)"), hint: "Ctrl+E", action: function () { win.exportKind("json"); } },
            { label: qsTr("Process list (CSV)"), action: function () { win.exportKind("csv"); } },
            { label: qsTr("Graph history (CSV)"), action: function () { win.exportKind("history"); } },
            { separator: true },
            { label: qsTr("Open Downloads"), action: function () { win.openInFiles(win.exportDir); } }
        ], null, qsTr("Export"), 0, 0);
    }

    // ── lifecycle ─────────────────────────────────────────────────────
    onOpenChanged: {
        win.myAddr = "";                       // B-F6: learn our Hyprland address afresh each time we open
        if (win.open) {
            win._snapAddrs();
            win.refresh();
        } else {
            // Drop the process table and the page data when hidden; keep the
            // HISTORY (the session's record) so reopening shows the last hour.
            win.landed = false;
            win.procs = [];
            win.detailPid = 0;
            win.detail = null;
            ask.pick("");
            affSheet.shown = false;
            alertSheet.shown = false;
        }
    }

    Timer {
        interval: win.pollMs
        running: win.polling
        repeat: true
        onTriggered: win.onTick()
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
        function tab(id: string): string { win.tab = id; return win.tab; }
        function range(secs: string): string { SettingsStore.setValue("app_mon_graph_span", Number(secs)); return String(win.rangeSecs); }
        // test hooks (drive the Processes tab without a pointer)
        function selectPid(pid: string): string { win.showProcess(Number(pid)); return String(win.selPid); }
        function askAction(kind: string): string { win.askAction(kind); return ask.shown ? ask.title : "no-sheet"; }
        function sortBy(k: string): string { win.setSort(k); return win.procSort + (win.procDesc ? " desc" : " asc"); }
        function view(v: string): string { win.procView = v; return v; }
        function filter(q: string): string { filtField.text = q; win.procFilter = q; return String(win.shownProcs.length); }
        function procState(): string { var a = []; for (var i = 0; i < Math.min(4, procModel.count); i++) a.push(procModel.get(i).pid + ":" + procModel.get(i).cpu.toFixed(1)); return "n=" + procModel.count + " sel=" + win.selPid + " first=" + a.join(",") + " selProc=" + (win.selProc ? win.selProc.pid : "none"); }
        function answer(id: string): string { ask.pick(id); return ask.shown ? ask.title : "closed"; }
        function state(): string { return JSON.stringify({ tab: win.tab, live: win.live, polling: win.polling, paused: win.paused, samples: win.hist.t.length, range: win.rangeSecs, alerts: win.alerts.length, procs: win.procs.length }); }
        function pause(on: string): string { win.paused = on === "1" || on === "true"; return String(win.paused); }
    }

    // Read-only probes for the interaction test and IPC (no side effects).
    readonly property bool askShown: ask.shown
    readonly property string askTitle: ask.title
    readonly property bool affShown: affSheet.shown
    readonly property bool alertSheetShown: alertSheet.shown
    readonly property int rowCount: procModel.count
    function rowPid(i) { return i >= 0 && i < procModel.count ? procModel.get(i).pid : 0; }
    function answerAsk(id) { ask.pick(id); }
    function focusTable() { procList.forceActiveFocus(); }
    readonly property bool tableFocused: procList.activeFocus
    readonly property bool searchFocused: filtField.editing

    // Harness scripting hook (Run.qml in the pv tree calls it; unused live).
    property real pvHover: -1          // render-only: crosshair at this fraction of each chart
    function pvAct(k, v) {
        if (k === "hover") { win.pvHover = Number(v); return "hover " + v; }
        if (k === "tab") win.tab = v;
        else if (k === "range") SettingsStore.setValue("app_mon_graph_span", Number(v));
        else if (k === "view") win.procView = v;
        else if (k === "scope") win.procScope = v;
        else if (k === "filter") { filtField.text = v; win.procFilter = v; }
        else if (k === "sort") win.setSort(v);
        else if (k === "selname") { for (var i = 0; i < win.procs.length; i++) if (win.procs[i].name === v) { win.showProcess(win.procs[i].pid); break; } }
        else if (k === "sel") win.showProcess(Number(v));
        else if (k === "detail") win.openDetail(win.selPid);
        else if (k === "ask") win.askAction(v);
        else if (k === "answer") ask.pick(v);
        else if (k === "affinity") win.openAffinity(win.selPid);
        else if (k === "alerts") alertSheet.shown = true;
        else if (k === "closesheets") { alertSheet.shown = false; affSheet.shown = false; ask.pick(""); }
        else if (k === "top") win.topKind = Number(v);
        else if (k === "pause") win.paused = v === "1";
        else if (k === "cols") { win.procColsOn = v.split(","); }
        else if (k === "svc") win.svcState = v;
        else if (k === "conn") win.connState = v;
        else if (k === "export") win.exportKind(v);
        else if (k === "key") {
            var keys = { down: Qt.Key_Down, up: Qt.Key_Up, enter: Qt.Key_Return, del: Qt.Key_Delete, esc: Qt.Key_Escape };
            return "key " + v + " " + keys[v];
        }
        return k + "=" + v + " tab=" + win.tab + " sel=" + win.selPid + " n=" + procModel.count;
    }

    // The full reading with the process table. `snapshot all` on the tree
    // view (it needs every parent); the busiest 160 on the list; a light 48
    // elsewhere (enough for the Overview's top consumers).
    Process {
        id: snap
        running: false
        command: ["python3", win.io(), "snapshot",
                  win.tab === "Processes" ? (win.procView === "tree" ? "all" : String(win.procLimit)) : "48"]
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
                    if (!win.landed) {
                        win.land();
                        win.kickPage();
                    }
                } catch (e) {
                    console.warn("[Sysmon] snapshot parse failed: " + e);
                }
            }
        }
    }

    // ── keyboard ──────────────────────────────────────────────────────
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && !ask.shown; onActivated: { win.tab = "Processes"; Qt.callLater(function () { filtField.focusField(); }); } }
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: { win.refresh(); win.kickPage(); } }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: win.visible && !ask.shown; onActivated: win.stepTab(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: win.visible && !ask.shown; onActivated: win.stepTab(-1) }
    Shortcut { sequences: ["Ctrl+E"]; enabled: win.visible && !ask.shown; onActivated: win.exportKind("json") }
    Shortcut { sequences: ["Ctrl+P"]; enabled: win.visible && !ask.shown; onActivated: win.paused = !win.paused }
    Shortcut { sequences: ["Ctrl+T"]; enabled: win.visible && !ask.shown && win.tab === "Processes"; onActivated: win.procView = win.procView === "tree" ? "list" : "tree" }
    Shortcut { sequences: ["Ctrl+1"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[0].id }
    Shortcut { sequences: ["Ctrl+2"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[1].id }
    Shortcut { sequences: ["Ctrl+3"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[2].id }
    Shortcut { sequences: ["Ctrl+4"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[3].id }
    Shortcut { sequences: ["Ctrl+5"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[4].id }
    Shortcut { sequences: ["Ctrl+6"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[5].id }
    Shortcut { sequences: ["Ctrl+7"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[6].id }
    Shortcut { sequences: ["Ctrl+8"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[7].id }
    Shortcut { sequences: ["Ctrl+9"]; enabled: win.visible && !ask.shown; onActivated: win.tab = win.tabs[8].id }

    // ═════════════════════════════════════════════════════════════════
    // ── components ────────────────────────────────────────────────────
    component TabChip: AppNav {
        id: chip
        property string tid: ""
        property string label2: ""
        property string glyph: ""
        label: chip.label2
        count: ""
        current: win.tab === chip.tid
        icon: chip.glyph
        onTapped: win.tab = chip.tid
    }

    component Btn: AppGhost {
        compact: true
    }

    // The family's quiet card (Weather's Panel): caption + optional note.
    component Panel: Item {
        id: pnl
        property string title: ""
        property string note: ""
        property color noteColor: Theme.textDim
        property int pad: Theme.s5
        default property alias body: inner.data
        property alias trailing: trail.data
        Layout.fillWidth: true
        clip: true
        implicitHeight: pnl.pad * 2 + head.height + Theme.s3 + inner.implicitHeight
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.text, Theme.aFaint)
            border.width: 1
            border.color: Theme.soften(Theme.text, Theme.aWash)
        }
        RowLayout {
            id: head
            x: pnl.pad; y: pnl.pad
            width: parent.width - 2 * pnl.pad
            height: Math.max(Theme.lhLabel, trail.implicitHeight)
            spacing: Theme.s3
            AppCap { Layout.fillWidth: true; label: pnl.title }
            Text {
                visible: pnl.note.length > 0
                text: pnl.note
                color: pnl.noteColor
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
                elide: Text.ElideRight
                Layout.maximumWidth: 260
            }
            RowLayout { id: trail; spacing: Theme.s2 }
        }
        ColumnLayout {
            id: inner
            x: pnl.pad
            y: pnl.pad + head.height + Theme.s3
            width: parent.width - 2 * pnl.pad
            height: Math.max(0, pnl.height - 2 * pnl.pad - head.height - Theme.s3)
            spacing: Theme.s3
        }
    }

    // ── the chart: time on x (the chosen range), up to four series ────
    // Built from Shapes (retained, GPU-drawn) and rebuilt only while
    // visible. Dense history is merged to one point per ~1.5 px keeping the
    // PEAK, so a 1 h view still shows a short spike. A gap in time (window
    // minimised, paused) breaks the line instead of joining across it.
    // Hover shows a crosshair and every series' value at that moment.
    component Chart: Item {
        id: ch
        property var series: []          // [{ key, color, label, fill }]
        property real yMax: 100           // 0 = scale to the visible peak
        property real floorMax: 1         // auto scale never goes below this
        property var fmt: null            // function (v) → string
        property bool axis: true
        property bool legend: false
        property string emptyText: qsTr("gathering…")
        implicitHeight: 120
        clip: false
        readonly property int axisW: ch.axis ? 58 : 0
        readonly property int axisH: ch.axis ? 14 : 0
        readonly property real spanMs: win.rangeSecs * 1000
        readonly property var g: (ch.visible && plot.width > 4 && plot.height > 4 && win.histRev >= 0) ? ch.build() : null
        function f(v) {
            if (!win.hasNum(v)) return "—";
            if (ch.fmt) return ch.fmt(v);
            return Math.round(v) + "%";
        }
        function niceCeil(v) {
            if (v <= 0) return 1;
            var e = Math.pow(10, Math.floor(Math.log(v) / Math.LN10)), m = v / e;
            var s = m <= 1 ? 1 : m <= 2 ? 2 : m <= 2.5 ? 2.5 : m <= 5 ? 5 : 10;
            return s * e;
        }
        function build() {
            var T = win.hist.t, n = T.length, w = plot.width, h = plot.height;
            var out = { lines: [[], [], [], []], fills: [[], [], [], []], max: ch.yMax > 0 ? ch.yMax : ch.floorMax, any: false, t0: 0 };
            if (n === 0) return out;
            var now = win.histNow, t0 = now - ch.spanMs;
            out.t0 = t0;
            var lo = 0, hi = n;
            while (lo < hi) { var mid = (lo + hi) >> 1; if (T[mid] < t0) lo = mid + 1; else hi = mid; }
            var i0 = Math.max(0, lo - 1), s, i;
            var ymax = ch.yMax;
            if (ymax <= 0) {
                var pk = 0;
                for (s = 0; s < ch.series.length; s++) {
                    var a0 = win.hist[ch.series[s].key] || [];
                    for (i = i0; i < n; i++) if (a0[i] !== null && a0[i] !== undefined && a0[i] > pk) pk = a0[i];
                }
                ymax = ch.niceCeil(Math.max(ch.floorMax, pk * 1.08));
            }
            out.max = ymax;
            for (s = 0; s < Math.min(4, ch.series.length); s++) {
                var arr = win.hist[ch.series[s].key] || [], segs = [], seg = null, lastT = -1, lastX = -99;
                for (i = i0; i < n; i++) {
                    var v = arr[i], t = T[i];
                    if (v === null || v === undefined || isNaN(v)) { seg = null; continue; }
                    if (lastT >= 0 && t - lastT > win.gapMs) seg = null;
                    var x = (t - t0) / ch.spanMs * w;
                    var y = h - Math.max(0, Math.min(1, v / ymax)) * (h - 1) - 0.5;
                    if (!seg) { seg = []; segs.push(seg); lastX = -99; }
                    if (x - lastX < 1.5 && seg.length) {
                        var p = seg[seg.length - 1];
                        if (y < p.y) seg[seg.length - 1] = Qt.point(p.x, y);
                    } else {
                        seg.push(Qt.point(x, y));
                        lastX = x;
                    }
                    lastT = t;
                    out.any = true;
                }
                var lines = [], fills = [];
                for (var k = 0; k < segs.length; k++) {
                    var sg = segs[k];
                    if (sg.length === 1) sg = [Qt.point(sg[0].x - 1, sg[0].y), Qt.point(sg[0].x + 1, sg[0].y)];
                    lines.push(sg);
                    if (ch.series[s].fill !== false)
                        fills.push(sg.concat([Qt.point(sg[sg.length - 1].x, h), Qt.point(sg[0].x, h)]));
                }
                out.lines[s] = lines;
                out.fills[s] = fills;
            }
            return out;
        }
        function col(i) { return i < ch.series.length ? ch.series[i].color : "transparent"; }
        // hover
        readonly property real hoverX: hov.hovered ? hov.point.position.x : (win.pvHover >= 0 && ch.axis ? win.pvHover * plot.width : -1)
        readonly property int hoverIdx: {
            if (ch.hoverX < 0 || !ch.g || !win.hist.t.length) return -1;
            var T = win.hist.t, t = ch.g.t0 + ch.hoverX / Math.max(1, plot.width) * ch.spanMs;
            var lo = 0, hi = T.length - 1;
            while (lo < hi) { var mid = (lo + hi) >> 1; if (T[mid] < t) lo = mid + 1; else hi = mid; }
            if (lo > 0 && Math.abs(T[lo - 1] - t) < Math.abs(T[lo] - t)) lo--;
            if (Math.abs(T[lo] - t) > Math.max(win.pollMs * 1.5, ch.spanMs / Math.max(1, plot.width) * 4)) return -1;
            return lo;
        }
        Item {
            id: plot
            x: 0; y: 0
            width: ch.width - ch.axisW
            height: ch.height - ch.axisH
            clip: true
            // grid
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: plot.width; height: 1
                    y: Math.round(plot.height * (ch.axis ? index / 4 : (index + 1) / 4))
                    visible: ch.axis || index > 0
                    color: Theme.soften(Theme.text, index === 0 ? 0.06 : 0.045)
                }
            }
            Rectangle { width: plot.width; height: 1; y: plot.height - 1; color: Theme.soften(Theme.text, 0.10) }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: "transparent"; fillColor: Theme.soften(ch.col(0), 0.16); PathMultiline { paths: ch.g ? ch.g.fills[0] : [] } }
                ShapePath { strokeColor: "transparent"; fillColor: Theme.soften(ch.col(1), 0.12); PathMultiline { paths: ch.g ? ch.g.fills[1] : [] } }
                ShapePath { strokeColor: "transparent"; fillColor: Theme.soften(ch.col(2), 0.10); PathMultiline { paths: ch.g ? ch.g.fills[2] : [] } }
                ShapePath { strokeColor: "transparent"; fillColor: Theme.soften(ch.col(3), 0.10); PathMultiline { paths: ch.g ? ch.g.fills[3] : [] } }
                ShapePath { strokeColor: ch.col(3); strokeWidth: 1.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathMultiline { paths: ch.g ? ch.g.lines[3] : [] } }
                ShapePath { strokeColor: ch.col(2); strokeWidth: 1.4; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathMultiline { paths: ch.g ? ch.g.lines[2] : [] } }
                ShapePath { strokeColor: ch.col(1); strokeWidth: 1.6; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathMultiline { paths: ch.g ? ch.g.lines[1] : [] } }
                ShapePath { strokeColor: ch.col(0); strokeWidth: 1.8; fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin; PathMultiline { paths: ch.g ? ch.g.lines[0] : [] } }
            }
            Text {
                anchors.centerIn: parent
                visible: !ch.g || !ch.g.any
                text: ch.emptyText
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
                width: Math.min(implicitWidth, plot.width - 24)
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
            }
            // crosshair
            Rectangle {
                visible: ch.hoverIdx >= 0
                x: ch.hoverIdx >= 0 && ch.g ? Math.round((win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width) : 0
                width: 1; height: plot.height
                color: Theme.soften(Theme.text, 0.35)
            }
            Repeater {
                model: ch.series
                Rectangle {
                    id: dot
                    required property var modelData
                    readonly property var v: ch.hoverIdx >= 0 && win.hist[dot.modelData.key] ? win.hist[dot.modelData.key][ch.hoverIdx] : null
                    visible: ch.hoverIdx >= 0 && win.hasNum(dot.v) && !!ch.g
                    width: 7; height: 7; radius: 3.5
                    color: dot.modelData.color
                    border.width: 1.5
                    border.color: Theme.void_
                    x: ch.g && ch.hoverIdx >= 0 ? (win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width - 3.5 : 0
                    y: ch.g && win.hasNum(dot.v) ? plot.height - Math.max(0, Math.min(1, dot.v / ch.g.max)) * (plot.height - 1) - 4 : 0
                }
            }
            HoverHandler { id: hov }
        }
        // y labels
        Repeater {
            model: ch.axis ? 3 : 0
            Text {
                required property int index
                x: plot.width + 6
                y: Math.round(plot.height * index / 2) - (index === 0 ? 0 : (index === 2 ? height : height / 2))
                text: ch.g ? ch.f(ch.g.max * (1 - index / 2)) : ""
                color: FaceKit.instDim
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro
                font.features: ({ "tnum": 1 })
                renderType: Theme.textCrisp
                width: ch.axisW - 6
                elide: Text.ElideRight
            }
        }
        // x labels
        Text {
            visible: ch.axis
            x: 0; y: plot.height + 2
            text: "−" + win.agoText(win.rangeSecs)
            color: FaceKit.instDim
            font.family: Theme.fNum; font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
        Text {
            visible: ch.axis
            x: plot.width / 2 - width / 2; y: plot.height + 2
            text: "−" + win.agoText(win.rangeSecs / 2)
            color: FaceKit.instDim
            font.family: Theme.fNum; font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
        Text {
            visible: ch.axis
            x: plot.width - width; y: plot.height + 2
            text: win.paused ? qsTr("paused") : qsTr("now")
            color: win.paused ? win.cWarmGlow : FaceKit.instDim
            font.family: Theme.fNum; font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
        // hover readout
        Rectangle {
            id: tip
            visible: ch.hoverIdx >= 0
            z: 5
            readonly property real px: ch.g && ch.hoverIdx >= 0 ? (win.hist.t[ch.hoverIdx] - ch.g.t0) / ch.spanMs * plot.width : 0
            x: Math.max(0, Math.min(plot.width - width, px + (px > plot.width / 2 ? -width - 10 : 10)))
            y: 4
            width: tipCol.implicitWidth + 16
            height: tipCol.implicitHeight + 10
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.92)
            border.width: 1
            border.color: Theme.soften(Theme.text, 0.16)
            Column {
                id: tipCol
                x: 8; y: 5
                spacing: 2
                Text {
                    text: ch.hoverIdx >= 0 ? (win.clockText(win.hist.t[ch.hoverIdx]) + (win.hist.t[ch.hoverIdx] <= win.seedUntil ? qsTr(" · desktop vitals") : "")) : ""
                    color: FaceKit.instDim
                    font.family: Theme.fNum; font.pixelSize: Theme.tMicro
                    renderType: Theme.textCrisp
                }
                Repeater {
                    model: ch.series
                    Row {
                        id: tr
                        required property var modelData
                        spacing: 6
                        Rectangle { width: 7; height: 7; radius: 2; color: tr.modelData.color; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: (tr.modelData.label || "") + "  " + ch.f(ch.hoverIdx >= 0 && win.hist[tr.modelData.key] ? win.hist[tr.modelData.key][ch.hoverIdx] : null)
                            color: Theme.text
                            font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            renderType: Theme.textCrisp
                        }
                    }
                }
            }
        }
    }

    // A legend row for a chart: swatch · label · live value.
    component Legend: RowLayout {
        id: lg
        property string label: ""
        property string value: ""
        property color swatch: win.cTeal
        spacing: Theme.s2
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
            font.pixelSize: Theme.tCaption
        }
        Text {
            renderType: Theme.textCrisp
            visible: lg.value.length > 0
            text: lg.value
            color: Theme.text
            font.family: Theme.fNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
        }
    }

    // Overview tile: what, how much now, a sub line, and the range's history.
    component Tile: Item {
        id: tl
        property string kicker: ""
        property string value: ""
        property string unit: ""
        property string sub: ""
        property string tid: ""
        property var series: []
        property real yMax: 100
        property real floorMax: 1
        property var fmt: null
        property int level: 0
        property string emptyText: qsTr("gathering…")
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 118
        readonly property bool hot: tlHov.hovered
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r2
            color: Theme.soften(Theme.text, tl.hot ? Theme.aWash : Theme.aFaint)
            border.width: 1
            border.color: tl.level === 2 ? Theme.soften(win.cHot, 0.6) : tl.level === 1 ? Theme.soften(win.cWarmGlow, 0.5)
                        : Theme.soften(tl.hot ? win.accentFocus : Theme.text, tl.hot ? 0.5 : Theme.aWash)
        }
        HoverHandler { id: tlHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: if (tl.tid.length) win.tab = tl.tid }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s4
            spacing: 2
            AppCap { Layout.fillWidth: true; label: tl.kicker }
            RowLayout {
                spacing: 4
                Layout.fillWidth: true
                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: tl.value
                    color: tl.level === 2 ? win.cHot : tl.level === 1 ? win.cWarmGlow : Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tHead + 5
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.alignment: Qt.AlignBaseline
                    Layout.fillWidth: true
                    visible: tl.unit.length > 0
                    text: tl.unit
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
            }
            Text {
                Layout.fillWidth: true
                text: tl.sub
                color: FaceKit.instMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Chart {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.topMargin: 2
                axis: false
                series: tl.series
                yMax: tl.yMax
                floorMax: tl.floorMax
                fmt: tl.fmt
                emptyText: tl.emptyText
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
        property int readW: 84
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
                Layout.preferredWidth: mt.readW
                Layout.maximumWidth: mt.readW
                text: mt.readout
                color: Theme.text
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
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
        property string tip: ""
        Layout.fillWidth: true
        implicitHeight: scCol.implicitHeight
        ColumnLayout {
            id: scCol
            width: parent.width
            spacing: 0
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
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: sc.value
                color: sc.valueColor
                font.family: Theme.fNum
                font.pixelSize: Theme.tBody
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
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
            }
        }
    }

    component InfoLine: Item {
        id: il
        property string label: ""
        property string value: ""
        property string sub: ""
        property color valueColor: Theme.text
        property int labelW: 112
        Layout.fillWidth: true
        implicitHeight: 20
        RowLayout {
            anchors.fill: parent
            spacing: Theme.s3
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: il.labelW
                Layout.maximumWidth: il.labelW
                text: il.label
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: il.value
                color: il.valueColor
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
                elide: Text.ElideMiddle
            }
            Text {
                renderType: Theme.textCrisp
                visible: il.sub.length > 0
                Layout.maximumWidth: 200
                text: il.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
            }
        }
    }

    // A proportional bar built from {val, color} parts.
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
        implicitHeight: 12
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
                    }
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(Theme.lookSeam, 0.4)
        }
    }

    // Page heading: title, live readout, and the shared controls
    // (history range, pause, export) every graph page carries.
    component PageHead: RowLayout {
        id: ph
        property string title: ""
        property string sub: ""
        property color subColor: FaceKit.instDim
        property bool showRange: true
        default property alias extra: phExtra.data
        Layout.fillWidth: true
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            text: ph.title
            color: Theme.text
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay - 6
            font.weight: Theme.wTitle
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignBaseline
            text: ph.sub
            color: ph.subColor
            font.family: Theme.fNum
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
        }
        RowLayout { id: phExtra; spacing: Theme.s3 }
        AppSeg {
            visible: ph.showRange
            small: true
            options: [{ value: 60, label: qsTr("1 min") }, { value: 300, label: qsTr("5 min") }, { value: 3600, label: qsTr("1 h") }]
            value: win.rangeSecs
            onSelected: function (v) { SettingsStore.setValue("app_mon_graph_span", v); }
        }
        Btn {
            mark: win.paused ? qsTr("Resume") : qsTr("Pause")
            icon: win.paused ? "play" : "pause"
            on: win.paused
            checked: win.paused
            onTapped: win.paused = !win.paused
        }
        Btn {
            mark: qsTr("Export")
            icon: "save"
            onTapped: win.exportMenu()
        }
    }

    // Header cell of the process / services / connections tables: click to
    // sort (again to reverse), right-click for the column chooser, drag the
    // right edge to resize.
    component HeadCell: Item {
        id: hc
        property var col: ({})
        property string sortKey: ""
        property bool desc: true
        property bool resizable: true
        signal sortTapped()
        signal menuWanted()
        readonly property bool sorted: hc.sortKey === hc.col.id
        implicitHeight: 26
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1 - 2
            color: hcHov.hovered ? Theme.soften(Theme.text, Theme.aFaint) : "transparent"
        }
        Text {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 8
            text: hc.col.label + (hc.sorted ? (hc.desc ? "  ▾" : "  ▴") : "")
            color: hc.sorted ? Theme.text : FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: hc.sorted ? Font.DemiBold : Theme.wStrong
            horizontalAlignment: hc.col.alignRight ? Text.AlignRight : Text.AlignLeft
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        HoverHandler { id: hcHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: hc.sortTapped() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: hc.menuWanted() }
        ToolTipLite { text: hc.col.tip || ""; shown: hcHov.hovered && (hc.col.tip || "").length > 0 }
        Rectangle {
            visible: hc.resizable && (hc.col.w || 0) > 0
            anchors.right: parent.right
            width: 5; height: parent.height
            color: rzHov.hovered || rzDrag.active ? Theme.soften(win.accentFocus, 0.6) : "transparent"
            HoverHandler { id: rzHov; cursorShape: Qt.SplitHCursor }
            DragHandler {
                id: rzDrag
                target: null
                xAxis.enabled: true; yAxis.enabled: false
                property real w0: 0
                onActiveChanged: if (active) w0 = win.colWidth(hc.col)
                onTranslationChanged: {
                    var c = Object.assign({}, win.colW);
                    c[hc.col.id] = Math.max(40, Math.min(360, rzDrag.w0 + translation.x));
                    win.colW = c;
                }
            }
        }
    }

    // A small hover hint (no new window: drawn in the app's own layer).
    component ToolTipLite: Rectangle {
        id: tt
        property string text: ""
        property bool shown: false
        visible: tt.shown && tt.text.length > 0 && ttDelay.ready
        z: 50
        x: 0
        y: parent ? parent.height + 4 : 0
        width: Math.min(300, ttText.implicitWidth + 16)
        height: ttText.implicitHeight + 10
        radius: Theme.r1
        color: Theme.soften(Theme.void_, 0.94)
        border.width: 1
        border.color: Theme.soften(Theme.text, 0.16)
        Text {
            id: ttText
            x: 8; y: 5
            width: 284
            text: tt.text
            wrapMode: Text.WordWrap
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
        Timer { id: ttDelay; property bool ready: false; interval: 600; running: tt.shown; onRunningChanged: if (!running) ready = false; onTriggered: ready = true }
    }

    // A modal sheet inside the window (affinity, alert rules).
    component Sheet: Item {
        id: shx
        property bool shown: false
        property string title: ""
        property string body: ""
        property int sheetW: 460
        default property alias content: shBody.data
        property alias buttons: shBtns.data
        anchors.fill: parent
        visible: shx.shown
        z: 80
        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.62)
            TapHandler { onTapped: shx.shown = false }
        }
        FocusScope {
            id: shFocus
            anchors.centerIn: parent
            width: shx.sheetW
            height: shCol.implicitHeight + 2 * Theme.s7
            focus: shx.shown
            Keys.onEscapePressed: function (ev) { shx.shown = false; ev.accepted = true; }
            SmoothRect {
                anchors.fill: parent
                radius: Theme.r3
                color: Theme.elevated
                border.width: 1
                border.color: Theme.soften(win.accentFocus, 0.5)
            }
            TapHandler { }
            ColumnLayout {
                id: shCol
                x: Theme.s7; y: Theme.s7
                width: parent.width - 2 * Theme.s7
                spacing: Theme.s4
                Text {
                    text: shx.title
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead + 3
                    font.weight: Theme.wTitle
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    visible: shx.body.length > 0
                    text: shx.body
                    wrapMode: Text.WordWrap
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    renderType: Theme.textCrisp
                }
                ColumnLayout { id: shBody; Layout.fillWidth: true; spacing: Theme.s3 }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s3
                    Item { Layout.fillWidth: true }
                    RowLayout { id: shBtns; spacing: Theme.s3 }
                }
            }
        }
        onShownChanged: if (shx.shown) shFocus.forceActiveFocus()
    }

    // − value + stepper bound to a numeric setting.
    component Stepper: RowLayout {
        id: st
        property string label: ""
        property string sub: ""
        property string key: ""
        property real def: 0
        property real step: 5
        property real lo: 0
        property real hi: 100
        property string unit: ""
        readonly property real val: SettingsStore.numberValue(st.key, st.def)
        Layout.fillWidth: true
        spacing: Theme.s3
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text { text: st.label; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp; Layout.fillWidth: true }
            Text { visible: st.sub.length > 0; text: st.sub; color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight }
        }
        Btn { mark: "−"; onTapped: SettingsStore.setValue(st.key, Math.max(st.lo, st.val - st.step)) }
        Text {
            Layout.preferredWidth: 64
            horizontalAlignment: Text.AlignHCenter
            text: st.val + st.unit
            color: Theme.text
            font.family: Theme.fNum; font.pixelSize: Theme.tBody; font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
        }
        Btn { mark: "+"; onTapped: SettingsStore.setValue(st.key, Math.min(st.hi, st.val + st.step)) }
    }

    // A plain row for the tables on Services / Connections / Startup.
    component RowBg: Rectangle {
        id: rb
        property bool on: false
        property bool lit: false
        radius: Theme.r1 - 2
        color: rb.on ? Theme.soften(win.accentFocus, 0.20) : rb.lit ? Theme.soften(Theme.text, Theme.aWash) : "transparent"
        border.width: rb.on ? 1 : 0
        border.color: Theme.soften(win.accentFocus, 0.55)
    }

    component CellText: Text {
        id: ct
        property bool alignRight: false
        property bool mono: false
        property bool dim: false
        color: ct.dim ? FaceKit.instMuted : Theme.text
        font.family: ct.mono ? Theme.fNum : Theme.fUi
        font.pixelSize: Theme.tCaption
        font.features: ({ "tnum": 1 })
        horizontalAlignment: ct.alignRight ? Text.AlignRight : Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        renderType: Theme.textCrisp
    }

    // ═════════════════════════════════════════════════════════════════
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── left rail ─────────────────────────────────────────────────
        Item {
            Layout.preferredWidth: 196
            Layout.maximumWidth: 196
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.rightMargin: Theme.s5
                spacing: 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.host.length ? win.host : qsTr("This machine")
                        color: FaceKit.text
                        font.family: FaceKit.fTech
                        font.pixelSize: Theme.instTTitle - 2
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    SetPill {
                        text: win.paused ? qsTr("Paused") : win.anyHot ? qsTr("Hot") : win.alerts.length ? qsTr("Alert") : qsTr("Live")
                        level: win.paused ? 1 : win.anyHot ? 2 : win.alerts.length ? 1 : 0
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.everLoaded
                          ? qsTr("up %1 · %2 processes").arg(win.uptime.length ? win.uptime : "—")
                            .arg(win.nproc !== null ? win.nproc : (win.cpu.threads ? "—" : "—"))
                          : qsTr("connecting…")
                    color: FaceKit.instDim
                    font.family: FaceKit.fNum
                    font.pixelSize: Theme.instTCap
                    elide: Text.ElideRight
                }
                Item { Layout.preferredHeight: Theme.s4 }
                Repeater {
                    model: win.tabs
                    TabChip {
                        required property var modelData
                        Layout.fillWidth: true
                        tid: modelData.id
                        label2: modelData.label
                        glyph: modelData.icon
                    }
                }
                Item { Layout.fillHeight: true }
                // live alerts, clickable to their page
                Repeater {
                    model: win.alerts.slice(0, 3)
                    Item {
                        id: ar
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 22
                        RowLayout {
                            anchors.fill: parent
                            spacing: Theme.s3
                            StatusPip { kind: ar.modelData.sev === "hot" ? "magma" : "amber"; pulse: true }
                            Text {
                                Layout.fillWidth: true
                                text: ar.modelData.label
                                color: ar.modelData.sev === "hot" ? win.cHot : win.cWarmGlow
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: win.tab = ar.modelData.tab }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: win.paused ? qsTr("Updates paused · Ctrl+P resumes")
                          : win.everLoaded ? qsTr("every %1 s · %2 samples · %3 kept").arg(win.refreshSecs).arg(win.histRev >= 0 ? win.hist.t.length : 0).arg(win.agoText(Math.round(win.histKeepMs / 1000))) : ""
                    color: win.paused ? win.cWarmGlow : FaceKit.instDim
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }
        }

        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // ═══ OVERVIEW ════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Overview"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Overview")
                    sub: win.everLoaded ? qsTr("%1 · load %2").arg(win.cpuInfo.model || win.host).arg(win.load.length ? Number(win.load[0]).toFixed(2) : "—") : qsTr("waiting for the first sample")
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Tile {
                        kicker: qsTr("CPU")
                        value: win.hasNum(win.cpuPct) ? win.cpuPct.toFixed(0) : "—"
                        unit: "%"
                        sub: win.hasNum(win.avgFreq) ? qsTr("%1 GHz · %2 threads").arg((win.avgFreq / 1000).toFixed(2)).arg(win.ncpu) : qsTr("%1 threads").arg(win.ncpu)
                        tid: "CPU"
                        level: win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert ? 2 : 0
                        series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") }]
                    }
                    Tile {
                        kicker: qsTr("MEMORY")
                        value: win.hasNum(win.memPct) ? win.memPct.toFixed(0) : "—"
                        unit: "%"
                        sub: win.mem.available ? (win.gib(win.mem.usedKb) + " / " + win.gib(win.mem.totalKb) + " GiB") : "—"
                        tid: "Memory"
                        level: win.hasNum(win.memPct) && win.memPct >= win.memAlert ? 1 : 0
                        series: [{ key: "mem", color: win.cPlum, label: qsTr("Memory") }]
                    }
                    Tile {
                        kicker: qsTr("DISK")
                        value: win.hasNum(win.diskBusy) ? win.diskBusy.toFixed(0) : "—"
                        unit: qsTr("% busy")
                        sub: qsTr("R %1 · W %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))
                        tid: "Storage"
                        series: [{ key: "dr", color: win.cTeal, label: qsTr("Read") }, { key: "dw", color: win.cPlum, label: qsTr("Write") }]
                        yMax: 0; floorMax: 1048576
                        fmt: function (v) { return win.rateStr(v, false); }
                    }
                    Tile {
                        kicker: qsTr("NETWORK")
                        value: win.netStr(win.netRx)
                        sub: qsTr("down · up %1").arg(win.netStr(win.netTx))
                        tid: "Network"
                        series: [{ key: "rx", color: win.cTeal, label: qsTr("Down") }, { key: "tx", color: win.cPlum, label: qsTr("Up") }]
                        yMax: 0; floorMax: 131072
                        fmt: function (v) { return win.netStr(v); }
                        emptyText: win.net.ratesReason ? qsTr("no network counters") : qsTr("gathering…")
                    }
                    Tile {
                        kicker: qsTr("GPU")
                        value: win.hasNum(win.gpuUtil) ? win.gpuUtil.toFixed(0) : "—"
                        unit: "%"
                        sub: win.gpus.length ? win.gpus.map(function (g) { return (g.vendor === "nvidia" ? "NVIDIA" : g.vendor === "intel" ? "Intel" : "AMD") + (g.asleep ? qsTr(" asleep") : " " + win.pctInt(g.utilPct)); }).join(" · ") : qsTr("no GPU counter")
                        tid: "GPU"
                        series: win.gpus.map(function (g, i) { return { key: "gu:" + win.gid(g), color: i === 0 ? win.cLav : win.cTeal, label: g.vendor }; })
                    }
                    Tile {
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
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("ACTIVITY")
                        trailing: [
                            Legend { label: qsTr("CPU"); value: win.pctInt(win.cpuPct); swatch: win.cTeal },
                            Legend { label: qsTr("Memory"); value: win.pctInt(win.memPct); swatch: win.cPlum },
                            Legend { label: qsTr("GPU"); value: win.pctInt(win.gpuUtil); swatch: win.cLav }
                        ]
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "cpu", color: win.cTeal, label: qsTr("CPU") },
                                     { key: "mem", color: win.cPlum, label: qsTr("Memory"), fill: false },
                                     { key: "gpu", color: win.cLav, label: qsTr("GPU"), fill: false }]
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("THROUGHPUT")
                        trailing: [
                            Legend { label: qsTr("Net"); value: win.netStr((win.netRx || 0) + (win.netTx || 0)); swatch: win.cTeal },
                            Legend { label: qsTr("Disk"); value: win.rateStr((win.diskR || 0) + (win.diskW || 0), false); swatch: win.cWarmGlow }
                        ]
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "rx", color: win.cTeal, label: qsTr("Down") }, { key: "tx", color: win.cIce, label: qsTr("Up"), fill: false },
                                     { key: "dr", color: win.cWarmGlow, label: qsTr("Disk read"), fill: false }, { key: "dw", color: win.cWarm, label: qsTr("Disk write"), fill: false }]
                            yMax: 0; floorMax: 131072
                            fmt: function (v) { return win.rateStr(v, false); }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 4
                        id: tcPanel
                        title: qsTr("TOP CONSUMERS")
                        trailing: [
                            AppSeg {
                                small: true
                                options: [{ value: 0, label: qsTr("CPU") }, { value: 1, label: qsTr("Memory") }, { value: 2, label: qsTr("Disk") }, { value: 3, label: qsTr("GPU") }]
                                value: win.topKind
                                onSelected: function (v) { win.topKind = v; }
                            }
                        ]
                        Repeater {
                            model: win.topRows.slice(0, Math.max(1, Math.floor((tcPanel.height - 2 * Theme.s5 - 34) / 26)))
                            Item {
                                id: tr
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: 24
                                readonly property real metric: win.topKind === 0 ? (Number(tr.modelData.cpu) || 0) / Math.max(1, win.ncpu)
                                                              : win.topKind === 1 ? (Number(tr.modelData.rssKb) || 0) / Math.max(1, Number(win.mem.totalKb) || 1) * 100
                                                              : win.topKind === 3 ? Number(tr.modelData.gpu) || 0 : 0
                                RowBg { anchors.fill: parent; lit: trHov.hovered }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6; anchors.rightMargin: 6
                                    spacing: Theme.s3
                                    CellText { Layout.preferredWidth: 16; text: String(tr.index + 1); dim: true; mono: true }
                                    CellText { Layout.fillWidth: true; text: String(tr.modelData.name || "?") }
                                    Rectangle {
                                        visible: win.topKind !== 2
                                        Layout.preferredWidth: 90; Layout.preferredHeight: 4; radius: 2
                                        color: Theme.soften(Theme.text, 0.08)
                                        Rectangle { width: parent.width * Math.min(1, tr.metric / 100); height: parent.height; radius: 2; color: win.topKind === 1 ? win.cPlum : win.topKind === 3 ? win.cLav : win.cTeal }
                                    }
                                    CellText {
                                        Layout.preferredWidth: 92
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
                        Text {
                            visible: win.topRows.length === 0
                            text: win.topKind === 3 ? qsTr("Nothing is using a GPU you can measure right now.") : qsTr("gathering…")
                            color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("ALERTS")
                        note: win.alerts.length ? qsTr("%1 active").arg(win.alerts.length) : qsTr("all clear")
                        noteColor: win.anyHot ? win.cHot : win.alerts.length ? win.cWarmGlow : win.cOk
                        trailing: [ Btn { mark: qsTr("Rules"); icon: "gear"; onTapped: alertSheet.shown = true } ]
                        Text {
                            visible: win.alertLog.length === 0
                            Layout.fillWidth: true
                            text: qsTr("No alerts this session. Monitor watches CPU above %1%, memory above %2%, disks above %3% full, temperatures above %4 °C and a low battery, each held for %5 s.")
                                  .arg(win.cpuAlert).arg(win.memAlert).arg(win.diskAlert).arg(win.tempAlert).arg(win.alertHold)
                            wrapMode: Text.WordWrap
                            color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        Item { visible: win.alertLog.length === 0; Layout.fillHeight: true }
                        ListView {
                            visible: win.alertLog.length > 0
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 2
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.alertLog
                            delegate: Item {
                                id: al
                                required property var modelData
                                width: ListView.view.width
                                height: 22
                                RowBg { anchors.fill: parent; lit: alHov.hovered }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 4
                                    spacing: Theme.s3
                                    StatusPip { kind: al.modelData.sev === "hot" ? "magma" : al.modelData.sev === "ok" ? "ice" : "amber" }
                                    CellText { Layout.preferredWidth: 54; text: win.clockText(al.modelData.t); dim: true; mono: true }
                                    CellText { Layout.fillWidth: true; text: al.modelData.label; color: al.modelData.kind === "clear" ? FaceKit.instMuted : Theme.text }
                                }
                                HoverHandler { id: alHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.tab = al.modelData.tab }
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("SYSTEM")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: sysInfoCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: sysInfoCol
                                width: parent.width
                                spacing: Theme.s3
                                InfoLine { label: qsTr("Up for"); value: win.durText(win.uptimeSecs) }
                                InfoLine { label: qsTr("Load 1·5·15"); value: win.load.length >= 3 ? win.load.map(function (x) { return Number(x).toFixed(2); }).join(" · ") : "—" }
                                InfoLine { label: qsTr("Processes"); value: win.nproc !== null ? String(win.nproc) : "—"; sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : "" }
                                InfoLine {
                                    label: qsTr("Battery")
                                    value: win.bat ? (win.pctInt(win.bat.pct) + " · " + win.bat.status) : (Sys.hasBattery ? Sys.batteryPercent + "%" : qsTr("none"))
                                    sub: win.hasNum(win.batWatts) ? win.batWatts.toFixed(1) + " W" : ""
                                }
                                InfoLine { label: qsTr("Power"); value: (win.power.onAc === true ? qsTr("on AC") : win.power.onAc === false ? qsTr("on battery") : "—") + (win.power.profile ? " · " + win.power.profile : ""); sub: win.hasNum(win.power.pl1W) ? qsTr("cap %1 W").arg(win.power.pl1W) : "" }
                                InfoLine { label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? (win.sizeKb(win.mem.swapUsedKb) + " / " + win.sizeKb(win.mem.swapTotalKb)) : qsTr("none") }
                                InfoLine { label: qsTr("Kernel"); value: win.kernel }
                            }
                        }
                    }
                }
            }

            // ═══ PROCESSES ═══════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Processes"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Processes")
                    showRange: false
                    sub: win.everLoaded && win.nproc !== null ? qsTr("%1 running · %2 shown").arg(win.nproc).arg(win.shownProcs.length) : qsTr("sampling…")
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppField {
                        id: filtField
                        Layout.fillWidth: true
                        hint: qsTr("Search name, PID, user or command  (Ctrl+F)")
                        onEdited: function (t) { win.procFilter = t; }
                        input.Keys.onEscapePressed: function (e) {
                            if (filtField.text.length) { filtField.text = ""; win.procFilter = ""; }
                            else procList.forceActiveFocus();
                            e.accepted = true;
                        }
                        input.Keys.onDownPressed: function (e) { procList.forceActiveFocus(); win.moveSel(1); e.accepted = true; }
                        input.Keys.onReturnPressed: function (e) { procList.forceActiveFocus(); if (!win.selPid) win.moveSel(1); e.accepted = true; }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "all", label: qsTr("All") }, { value: "mine", label: qsTr("Mine") }, { value: "active", label: qsTr("Active") }]
                        value: win.procScope
                        onSelected: function (v) { win.procScope = v; SettingsStore.setValue("app_mon_proc_scope", v); }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "list", label: qsTr("List") }, { value: "tree", label: qsTr("Tree") }]
                        value: win.procView
                        onSelected: function (v) { win.procView = v; SettingsStore.setValue("app_mon_proc_view", v); win.refresh(); }
                    }
                    Btn { mark: qsTr("Columns"); icon: "list"; onTapped: win.columnsMenu() }
                }
                // table
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SmoothRect {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.text, Theme.aFaint * 0.7)
                        border.width: 1
                        border.color: Theme.soften(Theme.text, Theme.aWash)
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        spacing: 2
                        RowLayout {
                            id: headRow
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: win.visCols
                                HeadCell {
                                    required property var modelData
                                    col: modelData
                                    Layout.preferredWidth: modelData.w ? win.colWidth(modelData) : -1
                                    Layout.fillWidth: !modelData.w
                                    Layout.minimumWidth: modelData.min || 30
                                    sortKey: win.procSort
                                    desc: win.procDesc
                                    onSortTapped: win.setSort(modelData.id)
                                    onMenuWanted: win.columnsMenu()
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.soften(Theme.text, 0.08) }
                        ListView {
                            id: procList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 1
                            boundsBehavior: Flickable.StopAtBounds
                            reuseItems: true
                            cacheBuffer: 200
                            focus: win.tab === "Processes"
                            activeFocusOnTab: true
                            model: procModel
                            Keys.onPressed: function (ev) {
                                var shift = ev.modifiers & Qt.ShiftModifier, ctrl = ev.modifiers & Qt.ControlModifier;
                                if (ev.key === Qt.Key_Down) { win.moveSel(1); ev.accepted = true; }
                                else if (ev.key === Qt.Key_Up) { win.moveSel(-1); ev.accepted = true; }
                                else if (ev.key === Qt.Key_PageDown) { win.moveSel(Math.max(1, Math.floor(procList.height / 31))); ev.accepted = true; }
                                else if (ev.key === Qt.Key_PageUp) { win.moveSel(-Math.max(1, Math.floor(procList.height / 31))); ev.accepted = true; }
                                else if (ev.key === Qt.Key_Home) { win.moveSel(-100000); ev.accepted = true; }
                                else if (ev.key === Qt.Key_End) { win.moveSel(100000); ev.accepted = true; }
                                else if (ev.key === Qt.Key_Delete && win.selPid > 1) { win.askAction(shift ? "kill" : "term"); ev.accepted = true; }
                                else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && win.selPid) { win.openDetail(win.selPid); ev.accepted = true; }
                                else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) { if (win.selPid) win.openProcMenu(win.selPid); ev.accepted = true; }
                                else if (ctrl && ev.key === Qt.Key_C && win.selProc) { win.copy(win.rowText(win.selProc)); ev.accepted = true; }
                                else if (win.procView === "tree" && win.selPid && (ev.key === Qt.Key_Left || ev.key === Qt.Key_Right || ev.key === Qt.Key_Space)) {
                                    var folded = !!win.collapsed[String(win.selPid)];
                                    if (ev.key === Qt.Key_Space || (ev.key === Qt.Key_Left && !folded) || (ev.key === Qt.Key_Right && folded))
                                        win.toggleCollapse(win.selPid);
                                    else if (ev.key === Qt.Key_Left) { var pp = win.findProc(win.selPid); if (pp && win.findProc(pp.ppid)) win.showProcess(pp.ppid); }
                                    ev.accepted = true;
                                }
                                else if (ev.key === Qt.Key_Escape && win.detailPid) { win.closeDetail(); ev.accepted = true; }
                                else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                                    // type-ahead: jump to the next process whose name starts with it
                                    var ch = ev.text.toLowerCase(), start = win.selIndex() + 1;
                                    for (var k = 0; k < procModel.count; k++) {
                                        var r = procModel.get((start + k) % procModel.count);
                                        if (r.name.toLowerCase().indexOf(ch) === 0) { win.selPid = r.pid; procList.positionViewAtIndex((start + k) % procModel.count, ListView.Contain); break; }
                                    }
                                    ev.accepted = true;
                                }
                            }
                            delegate: Item {
                                id: pr
                                required property int pid
                                required property int ppid
                                required property string name
                                required property string cmd
                                required property string user
                                required property string state
                                required property real cpu
                                required property real rssKb
                                required property real rBps
                                required property real wBps
                                required property int threads
                                required property int nice
                                required property real cpuSecs
                                required property real startEpoch
                                required property real gpu
                                required property int net
                                required property int depth
                                required property int kids
                                required property bool folded
                                required property int index
                                width: procList.width
                                height: 30
                                readonly property bool on: win.selPid === pr.pid
                                RowBg { anchors.fill: parent; on: pr.on; lit: prHov.hovered }
                                // under the cells, so the tree's fold arrow keeps its own click
                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton
                                    onClicked: {
                                        win.selPid = pr.pid;
                                        procList.forceActiveFocus();
                                        if (win.detailPid) win.openDetail(pr.pid);
                                    }
                                    onDoubleClicked: win.openDetail(pr.pid)
                                }
                                Row {
                                    anchors.fill: parent
                                    spacing: 0
                                    Repeater {
                                        model: win.visCols
                                        Item {
                                            id: cell
                                            required property var modelData
                                            readonly property string cid: cell.modelData.id
                                            height: pr.height
                                            width: cell.modelData.w ? win.colWidth(cell.modelData) : Math.max(cell.modelData.min || 30, (procList.width - win.fixedColsW) / Math.max(1, win.flexCols))
                                            // name cell: tree indent, fold arrow, state bar
                                            Rectangle {
                                                visible: cell.cid === "name"
                                                x: 2 + pr.depth * 14
                                                width: 3; height: pr.height - 12
                                                anchors.verticalCenter: parent.verticalCenter
                                                radius: 1
                                                color: win.stateColor(pr.state)
                                            }
                                            Text {
                                                visible: cell.cid === "name" && win.procView === "tree" && pr.kids > 0
                                                x: 8 + pr.depth * 14
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: pr.folded ? "▸" : "▾"
                                                color: FaceKit.instMuted
                                                font.pixelSize: Theme.tCaption
                                                renderType: Theme.textCrisp
                                                TapHandler { onTapped: win.toggleCollapse(pr.pid) }
                                                readonly property int foldPid: pr.pid
                                            }
                                            CellText {
                                                anchors.fill: parent
                                                anchors.leftMargin: cell.cid === "name" ? (win.procView === "tree" ? 22 + pr.depth * 14 : 12) : 6
                                                anchors.rightMargin: 8
                                                alignRight: !!cell.modelData.alignRight
                                                mono: cell.cid !== "name" && cell.cid !== "user" && cell.cid !== "cmd" && cell.cid !== "state" && cell.cid !== "nice"
                                                dim: cell.cid === "pid" || cell.cid === "user" || cell.cid === "cmd" || cell.cid === "started" || cell.cid === "cputime"
                                                text: win.cellText(cell.cid, pr)
                                                color: cell.cid === "state" ? win.stateColor(pr.state)
                                                     : (cell.cid === "cpu" && pr.cpu >= 50) ? win.cWarmGlow
                                                     : (cell.cid === "pid" || cell.cid === "user" || cell.cid === "cmd" || cell.cid === "started" || cell.cid === "cputime") ? FaceKit.instMuted
                                                     : Theme.text
                                                font.weight: cell.cid === "name" ? Font.Medium : Font.Normal
                                            }
                                        }
                                    }
                                }
                                HoverHandler { id: prHov }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: { procList.forceActiveFocus(); win.openProcMenu(pr.pid); }
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: procModel.count === 0
                                text: !win.everLoaded ? qsTr("sampling…") : win.procFilter.length ? qsTr("No process matches “%1”").arg(win.procFilter) : qsTr("No processes in this view")
                                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                    // details drawer
                    Item {
                        id: drawer
                        visible: win.detailPid > 0
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: Math.min(380, parent.width * 0.48)
                        z: 10
                        SmoothRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.elevated
                            border.width: 1
                            border.color: Theme.soften(win.accentFocus, 0.45)
                        }
                        TapHandler { }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            spacing: Theme.s3
                            readonly property var d: win.detail && win.detail.pid === win.detailPid ? win.detail : null
                            readonly property var p: win.findProc(win.detailPid)
                            id: dcol
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Rectangle { Layout.preferredWidth: 4; Layout.preferredHeight: 22; radius: 2; color: win.stateColor(dcol.p ? dcol.p.state : "") }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        text: dcol.d && dcol.d.name ? dcol.d.name : (dcol.p ? dcol.p.name : qsTr("Process %1").arg(win.detailPid))
                                        color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead + 2; font.weight: Theme.wTitle
                                        elide: Text.ElideRight; renderType: Theme.textCrisp
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: win.detail && win.detail.gone ? qsTr("PID %1 · has exited").arg(win.detailPid)
                                              : qsTr("PID %1 · %2 · %3").arg(win.detailPid).arg(dcol.d ? dcol.d.user : (dcol.p ? dcol.p.user : "?")).arg(win.stateWord(dcol.p ? dcol.p.state : ""))
                                        color: FaceKit.instMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight; renderType: Theme.textCrisp
                                    }
                                }
                                Btn { mark: ""; icon: "x"; onTapped: win.closeDetail() }
                            }
                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: dInner.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: dInner
                                    width: parent.width
                                    spacing: 3
                                    AppCap { Layout.fillWidth: true; label: qsTr("RESOURCES") }
                                    InfoLine { labelW: 100; label: qsTr("CPU"); value: dcol.p ? (Number(dcol.p.cpu) || 0).toFixed(1) + "%" : "—"; sub: dcol.d && win.hasNum(dcol.d.cpuSecs) ? qsTr("%1 total").arg(win.durText(dcol.d.cpuSecs)) : "" }
                                    InfoLine { labelW: 100; label: qsTr("Memory (RSS)"); value: dcol.d ? win.sizeKb(dcol.d.rssKb) : "—"; sub: dcol.d && win.hasNum(dcol.d.peakKb) ? qsTr("peak %1").arg(win.sizeKb(dcol.d.peakKb)) : "" }
                                    InfoLine { labelW: 100; label: qsTr("Proportional"); value: dcol.d && win.hasNum(dcol.d.pssKb) ? win.sizeKb(dcol.d.pssKb) : "—"; sub: qsTr("PSS, shared pages split") }
                                    InfoLine { labelW: 100; label: qsTr("Virtual"); value: dcol.d ? win.sizeKb(dcol.d.vszKb) : "—"; sub: dcol.d && dcol.d.swapKb ? qsTr("swap %1").arg(win.sizeKb(dcol.d.swapKb)) : "" }
                                    InfoLine { labelW: 100; label: qsTr("Disk I/O"); value: dcol.d && win.hasNum(dcol.d.ioReadBytes) ? qsTr("read %1 · wrote %2").arg(win.sizeB(dcol.d.ioReadBytes)).arg(win.sizeB(dcol.d.ioWriteBytes)) : qsTr("not readable"); }
                                    InfoLine { labelW: 100; label: qsTr("GPU"); value: win.gpuByPid[String(win.detailPid)] ? (win.gpuByPid[String(win.detailPid)].pct.toFixed(1) + "%") : "—"; sub: win.gpuByPid[String(win.detailPid)] ? win.gpuByPid[String(win.detailPid)].src : "" }
                                    InfoLine { labelW: 100; label: qsTr("Threads"); value: dcol.d ? String(dcol.d.threads) : "—"; sub: dcol.d ? qsTr("%1 / %2 switches").arg(win.kilo(dcol.d.volCtx)).arg(win.kilo(dcol.d.nonvolCtx)) : "" }
                                    InfoLine { labelW: 100; label: qsTr("Priority"); value: dcol.d && win.hasNum(dcol.d.nice) ? qsTr("%1 (nice %2)").arg(win.niceWord(dcol.d.nice)).arg(dcol.d.nice) : "—" }
                                    InfoLine { labelW: 100; label: qsTr("Affinity"); value: dcol.d && dcol.d.affinity ? (dcol.d.affinity.length === win.ncpu ? qsTr("all %1 processors").arg(win.ncpu) : dcol.d.affinity.join(", ")) : "—" }
                                    InfoLine { labelW: 100; label: qsTr("OOM score"); value: dcol.d && win.hasNum(dcol.d.oomScore) ? String(dcol.d.oomScore) : "—"; sub: qsTr("higher = ended first if memory runs out") }
                                    Item { Layout.preferredHeight: Theme.s3 }
                                    AppCap { Layout.fillWidth: true; label: qsTr("PROGRAM") }
                                    InfoLine { labelW: 100; label: qsTr("Executable"); value: dcol.d && dcol.d.exe ? dcol.d.exe : (dcol.d && dcol.d.reasons && dcol.d.reasons.exe ? dcol.d.reasons.exe : "—") }
                                    InfoLine { labelW: 100; label: qsTr("Working dir"); value: dcol.d && dcol.d.cwd ? dcol.d.cwd : "—" }
                                    InfoLine { labelW: 100; label: qsTr("Started"); value: dcol.d && dcol.d.startEpoch ? new Date(dcol.d.startEpoch * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "—" }
                                    InfoLine { labelW: 100; label: qsTr("Unit"); value: dcol.d && dcol.d.unit ? dcol.d.unit : "—" }
                                    Text {
                                        Layout.fillWidth: true
                                        text: dcol.d && dcol.d.cmd ? dcol.d.cmd : (dcol.p ? dcol.p.cmd : "")
                                        wrapMode: Text.WrapAnywhere
                                        maximumLineCount: 4
                                        elide: Text.ElideRight
                                        color: FaceKit.instMuted; font.family: Theme.fNum; font.pixelSize: Theme.tMicro
                                        renderType: Theme.textCrisp
                                    }
                                    Item { Layout.preferredHeight: Theme.s3 }
                                    AppCap { Layout.fillWidth: true; label: qsTr("FAMILY") }
                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: 22
                                        visible: !!(dcol.d && dcol.d.ppid > 0)
                                        RowBg { anchors.fill: parent; lit: parHov.hovered }
                                        CellText { anchors.fill: parent; anchors.leftMargin: 6; text: qsTr("Parent: %1 (%2)").arg(dcol.d ? dcol.d.ppidName || "?" : "").arg(dcol.d ? dcol.d.ppid : ""); color: win.cTeal }
                                        HoverHandler { id: parHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { onTapped: if (dcol.d) { win.showProcess(dcol.d.ppid); win.openDetail(dcol.d.ppid); } }
                                    }
                                    Repeater {
                                        model: dcol.d && dcol.d.children ? dcol.d.children.slice(0, 12) : []
                                        Item {
                                            id: kid
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: 22
                                            RowBg { anchors.fill: parent; lit: kidHov.hovered }
                                            CellText { anchors.fill: parent; anchors.leftMargin: 18; text: kid.modelData.name + "  (" + kid.modelData.pid + ")" }
                                            HoverHandler { id: kidHov; cursorShape: Qt.PointingHandCursor }
                                            TapHandler { onTapped: { win.showProcess(kid.modelData.pid); win.openDetail(kid.modelData.pid); } }
                                        }
                                    }
                                    Item { Layout.preferredHeight: Theme.s3 }
                                    AppCap { Layout.fillWidth: true; label: qsTr("CONNECTIONS · %1").arg(dcol.d && dcol.d.sockets ? dcol.d.sockets.length : 0) }
                                    Repeater {
                                        model: dcol.d && dcol.d.sockets ? dcol.d.sockets.slice(0, 10) : []
                                        CellText {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            mono: true
                                            text: modelData.proto + "  " + modelData.local + (modelData.state === "LISTEN" ? qsTr("  listening") : "  → " + modelData.remote + "  " + modelData.state.toLowerCase())
                                            dim: true
                                        }
                                    }
                                    Item { Layout.preferredHeight: Theme.s3 }
                                    AppCap { Layout.fillWidth: true; label: qsTr("OPEN FILES · %1").arg(dcol.d && win.hasNum(dcol.d.fdCount) ? dcol.d.fdCount : "—") }
                                    Repeater {
                                        model: dcol.d && dcol.d.fds ? dcol.d.fds.filter(function (f) { return f.target.indexOf("/") === 0 && f.target.indexOf("/dev/") !== 0; }).slice(0, 14) : []
                                        CellText {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            mono: true; dim: true
                                            elide: Text.ElideMiddle
                                            text: modelData.target
                                        }
                                    }
                                    Text {
                                        visible: !!(dcol.d && dcol.d.reasons && dcol.d.reasons.fds)
                                        Layout.fillWidth: true
                                        text: dcol.d && dcol.d.reasons ? (dcol.d.reasons.fds || "") : ""
                                        wrapMode: Text.WordWrap
                                        color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                        renderType: Theme.textCrisp
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Btn { mark: qsTr("End task"); primary: true; visible: win.detailPid > 1; onTapped: win.askAction("term") }
                                Btn { mark: qsTr("Force quit"); visible: win.detailPid > 1; onTapped: win.askAction("kill") }
                                Btn { mark: dcol.p && dcol.p.state === "T" ? qsTr("Resume") : qsTr("Pause"); visible: win.detailPid > 1; onTapped: win.askAction(dcol.p && dcol.p.state === "T" ? "cont" : "stop") }
                                Item { Layout.fillWidth: true }
                                Btn { mark: ""; icon: "folder"; visible: !!(dcol.d && dcol.d.exeDir); onTapped: win.openInFiles(dcol.d.exeDir) }
                                Btn { mark: ""; icon: "menu"; onTapped: win.openProcMenu(win.detailPid) }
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
                              ? qsTr("%1 · PID %2 · %3 · started %4").arg(win.selProc.name).arg(win.selProc.pid).arg(win.niceWord(win.selProc.nice)).arg(win.startText(win.selProc.startEpoch))
                              : qsTr("Select a process. Enter shows details, Delete ends it (you are always asked first), right-click for more.")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                    Btn { mark: qsTr("Details"); visible: win.selPid > 0; onTapped: win.openDetail(win.selPid) }
                    Btn { mark: qsTr("End task"); primary: true; visible: win.selPid > 1; onTapped: win.askAction("term") }
                }
            }

            // ═══ CPU ═════════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "CPU"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("CPU")
                    sub: win.hasNum(win.cpuPct) ? qsTr("%1 · %2").arg(win.pct1(win.cpuPct)).arg(win.cpuInfo.model || "") : "—"
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 5
                        title: qsTr("UTILISATION")
                        trailing: [
                            Legend { label: qsTr("Total"); value: win.pct1(win.cpuPct); swatch: win.cTeal },
                            Legend { label: qsTr("User"); value: win.pct1(win.split.user); swatch: win.cIce },
                            Legend { label: qsTr("System"); value: win.pct1(win.split.system); swatch: win.cPlum }
                        ]
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "cpu", color: win.cTeal, label: qsTr("Total") }, { key: "user", color: win.cIce, label: qsTr("User"), fill: false }, { key: "sys", color: win.cPlum, label: qsTr("System"), fill: false }]
                        }
                        StackBar { parts: win.cpuParts }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s5
                            Repeater {
                                model: win.cpuParts
                                Legend { required property var modelData; label: modelData.key; value: modelData.val.toFixed(1) + "%"; swatch: modelData.color }
                            }
                        }
                    }
                    Panel {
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
                                InfoLine { label: qsTr("Model"); value: win.cpuInfo.model || "—" }
                                InfoLine { label: qsTr("Cores"); value: qsTr("%1 cores · %2 threads").arg(win.nn(win.cpuInfo.physical)).arg(win.ncpu) }
                                InfoLine { label: qsTr("Speed"); value: win.hasNum(win.avgFreq) ? qsTr("%1 GHz avg").arg((win.avgFreq / 1000).toFixed(2)) : "—"; sub: win.hasNum(win.cpuInfo.maxMhz) ? qsTr("max %1 GHz").arg((win.cpuInfo.maxMhz / 1000).toFixed(1)) : "" }
                                InfoLine { label: qsTr("Governor"); value: win.nn(win.cpuInfo.governor); sub: win.cpuInfo.epp ? String(win.cpuInfo.epp) : "" }
                                InfoLine { label: qsTr("Power cap"); value: win.hasNum(win.power.pl1W) ? qsTr("%1 W (PL1)").arg(win.power.pl1W) : "—" }
                                InfoLine { label: qsTr("Load 1·5·15"); value: win.load.length >= 3 ? win.load.map(function (x) { return Number(x).toFixed(2); }).join(" · ") : "—" }
                                InfoLine { label: qsTr("Processes"); value: win.nproc !== null ? String(win.nproc) : "—"; sub: win.hasNum(win.cpu.threads) ? qsTr("%1 threads").arg(win.cpu.threads) : "" }
                                InfoLine { label: qsTr("Switches"); value: win.hasNum(win.cpu.ctxtPerSec) ? win.kilo(win.cpu.ctxtPerSec) + "/s" : "—"; sub: win.hasNum(win.cpu.intrPerSec) ? qsTr("%1 irq/s").arg(win.kilo(win.cpu.intrPerSec)) : "" }
                                InfoLine { label: qsTr("New processes"); value: win.hasNum(win.cpu.forkPerSec) ? win.kilo(win.cpu.forkPerSec) + "/s" : "—" }
                                InfoLine { label: qsTr("Waiting (PSI)"); value: win.cpuPsi ? win.pct1(win.cpuPsi.some10) : "—"; sub: qsTr("time something waited for a CPU") }
                                InfoLine { label: qsTr("Up for"); value: win.durText(win.uptimeSecs) }
                            }
                        }
                    }
                }
                Panel {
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
                                Text {
                                    id: ccLbl
                                    text: qsTr("cpu%1").arg(cc.index)
                                    color: FaceKit.instDim; font.family: Theme.fNum; font.pixelSize: Theme.tMicro
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    anchors.right: parent.right
                                    text: win.pctInt(win.cores[cc.index]) + (win.hasNum(cc.f) ? "  " + (cc.f / 1000).toFixed(1) + " GHz" : "")
                                    color: win.hasNum(win.cores[cc.index]) && win.cores[cc.index] >= 85 ? win.cWarmGlow : FaceKit.instMuted
                                    font.family: Theme.fNum; font.pixelSize: Theme.tMicro; font.features: ({ "tnum": 1 })
                                    renderType: Theme.textCrisp
                                }
                                Chart {
                                    anchors.top: ccLbl.bottom
                                    anchors.topMargin: 2
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                    axis: false
                                    series: [{ key: "core" + cc.index, color: win.cTeal, label: qsTr("cpu%1").arg(cc.index) }]
                                    emptyText: ""
                                }
                            }
                        }
                    }
                    Chart {
                        visible: !win.perCore
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        series: [{ key: "load1", color: win.cTeal, label: qsTr("1 min load") }]
                        yMax: 0; floorMax: Math.max(1, win.ncpu / 4)
                        fmt: function (v) { return Number(v).toFixed(1); }
                    }
                }
            }

            // ═══ MEMORY ══════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Memory"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Memory")
                    sub: win.mem.available ? qsTr("%1 of %2 in use · %3 available").arg(win.sizeKb(win.mem.usedKb)).arg(win.sizeKb(win.mem.totalKb)).arg(win.sizeKb(win.mem.availKb)) : "—"
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 5
                        title: qsTr("USAGE")
                        trailing: [
                            Legend { label: qsTr("Memory"); value: win.pct1(win.memPct); swatch: win.cPlum },
                            Legend { label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? win.pct1(win.swapPct) : qsTr("none"); swatch: win.cWarmGlow }
                        ]
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "mem", color: win.cPlum, label: qsTr("Memory") }, { key: "swap", color: win.cWarmGlow, label: qsTr("Swap"), fill: false }]
                        }
                        StackBar { parts: win.memParts }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s5
                            Repeater {
                                model: win.memParts
                                Legend { required property var modelData; label: modelData.key; value: win.sizeKb(modelData.kb); swatch: modelData.color }
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("TOP MEMORY USERS")
                        Repeater {
                            model: { var _r = win.histRev; return win.topBy(1, 9); }
                            Item {
                                id: mu
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 22
                                RowBg { anchors.fill: parent; lit: muHov.hovered }
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
                                    CellText { Layout.fillWidth: true; text: mu.modelData.name }
                                    CellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(mu.modelData.rssKb) }
                                }
                                HoverHandler { id: muHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.showProcess(mu.modelData.pid) }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.openProcMenu(mu.modelData.pid) }
                            }
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    title: qsTr("BREAKDOWN")
                    note: qsTr("from /proc/meminfo")
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 6
                        rowSpacing: Theme.s4
                        columnSpacing: Theme.s4
                        StatCell { label: qsTr("In use"); value: win.sizeKb(win.mem.usedKb); valueColor: win.cPlum }
                        StatCell { label: qsTr("Available"); value: win.sizeKb(win.mem.availKb); valueColor: win.cTeal }
                        StatCell { label: qsTr("Cached"); value: win.sizeKb(win.mem.cachedKb); sub: qsTr("reclaimable") }
                        StatCell { label: qsTr("Buffers"); value: win.sizeKb(win.mem.buffersKb) }
                        StatCell { label: qsTr("Free"); value: win.sizeKb(win.mem.freeKb) }
                        StatCell { label: qsTr("Shared"); value: win.sizeKb(win.mem.shmemKb) }
                        StatCell { label: qsTr("Committed"); value: win.sizeKb(win.mem.committedKb); sub: win.hasNum(win.mem.commitLimitKb) ? qsTr("of %1 limit").arg(win.sizeKb(win.mem.commitLimitKb)) : "" }
                        StatCell { label: qsTr("Active / inactive"); value: win.sizeKb(win.mem.activeKb); sub: win.sizeKb(win.mem.inactiveKb) + qsTr(" inactive") }
                        StatCell { label: qsTr("Kernel slab"); value: win.sizeKb(win.mem.slabKb); sub: win.hasNum(win.mem.sunreclaimKb) ? qsTr("%1 pinned").arg(win.sizeKb(win.mem.sunreclaimKb)) : "" }
                        StatCell { label: qsTr("Page tables"); value: win.sizeKb(win.mem.pageTablesKb); sub: win.hasNum(win.mem.kernelStackKb) ? qsTr("stacks %1").arg(win.sizeKb(win.mem.kernelStackKb)) : "" }
                        StatCell { label: qsTr("Dirty / writeback"); value: win.sizeKb(win.mem.dirtyKb); sub: win.sizeKb(win.mem.writebackKb) }
                        StatCell { label: qsTr("Mapped files"); value: win.sizeKb(win.mem.mappedKb) }
                        StatCell { label: qsTr("Swap"); value: win.mem.swapTotalKb > 0 ? win.sizeKb(win.mem.swapUsedKb) : qsTr("none"); sub: win.mem.swapTotalKb > 0 ? qsTr("of %1").arg(win.sizeKb(win.mem.swapTotalKb)) : "" ; valueColor: win.cWarmGlow }
                        StatCell { label: qsTr("Swap cached"); value: win.sizeKb(win.mem.swapCachedKb) }
                        StatCell { label: qsTr("zram"); value: win.zram.present ? win.sizeKb(win.zram.usedKb) : qsTr("none"); sub: win.zram.present ? qsTr("%1 · %2× ratio").arg(win.zram.algo).arg(win.zram.ratio) : "" }
                        StatCell { label: qsTr("Huge pages"); value: win.hasNum(win.mem.hugeTotal) && win.mem.hugeTotal > 0 ? qsTr("%1 of %2 free").arg(win.mem.hugeFree).arg(win.mem.hugeTotal) : qsTr("none") }
                        StatCell { label: qsTr("Memory stalls"); value: win.memPsi ? win.pct1(win.memPsi.some10) : "—"; sub: qsTr("PSI, 10 s") }
                        StatCell { label: qsTr("Anonymous"); value: win.sizeKb(win.mem.anonKb); sub: qsTr("program data") }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // ═══ STORAGE ═════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Storage"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Storage")
                    sub: qsTr("read %1 · write %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(devGrid.implicitHeight, 410)
                    clip: true
                    contentWidth: width
                    contentHeight: devGrid.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    GridLayout {
                        id: devGrid
                        width: parent.width
                        columns: win.diskCards.length > 1 ? 2 : 1
                        rowSpacing: Theme.s3
                        columnSpacing: Theme.s3
                        Repeater {
                            model: win.diskCards
                            Panel {
                                id: dv
                                required property var modelData
                                readonly property var info: win.diskInfo[dv.modelData.name] || ({})
                                readonly property var tmp: {
                                    var s = win.temps.sensors || [];
                                    if (dv.modelData.name.indexOf("nvme") !== 0) return null;
                                    for (var i = 0; i < s.length; i++) if (s[i].chip === "nvme") return s[i].c;
                                    return null;
                                }
                                Layout.fillWidth: true
                                Layout.preferredHeight: 196
                                title: dv.modelData.name.toUpperCase() + (dv.info.model ? "  ·  " + dv.info.model : "")
                                note: [dv.info.sizeKb ? win.sizeKb(dv.info.sizeKb) : "", dv.modelData.name.indexOf("nvme") === 0 ? "NVMe SSD" : dv.info.rotational ? qsTr("hard disk") : "SSD", dv.info.removable ? qsTr("removable") : "", win.hasNum(dv.tmp) ? win.tempText(dv.tmp) : ""].filter(function (x) { return x.length; }).join(" · ")
                                Chart {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    series: [{ key: "dr:" + dv.modelData.name, color: win.cTeal, label: qsTr("Read") }, { key: "dw:" + dv.modelData.name, color: win.cPlum, label: qsTr("Write") }]
                                    yMax: 0; floorMax: 1048576
                                    fmt: function (v) { return win.rateStr(v, false); }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s5
                                    Legend { label: qsTr("Read"); value: win.rateStr(dv.modelData.rBps, false); swatch: win.cTeal }
                                    Legend { label: qsTr("Write"); value: win.rateStr(dv.modelData.wBps, false); swatch: win.cPlum }
                                    Item { Layout.fillWidth: true }
                                    CellText { mono: true; dim: true; text: qsTr("%1 / %2 IOPS · %3% busy").arg(dv.modelData.rIops).arg(dv.modelData.wIops).arg(Number(dv.modelData.busyPct).toFixed(0)) }
                                }
                            }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    title: qsTr("FILESYSTEMS")
                    note: qsTr("double-click to open in Files")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        CellText { Layout.preferredWidth: 170; text: qsTr("Mounted at"); dim: true; leftPadding: 6 }
                        CellText { Layout.preferredWidth: 110; text: qsTr("Device"); dim: true }
                        CellText { Layout.preferredWidth: 60; text: qsTr("Type"); dim: true }
                        CellText { Layout.fillWidth: true; text: qsTr("Used"); dim: true }
                        CellText { Layout.preferredWidth: 80; alignRight: true; text: qsTr("Free"); dim: true }
                        CellText { Layout.preferredWidth: 80; alignRight: true; text: qsTr("Size"); dim: true }
                        CellText { Layout.preferredWidth: 74; alignRight: true; text: qsTr("Inodes"); dim: true; rightPadding: 6 }
                    }
                    Repeater {
                        model: win.fsList
                        Item {
                            id: fr
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 28
                            RowBg { anchors.fill: parent; lit: frHov.hovered }
                            RowLayout {
                                anchors.fill: parent
                                spacing: 0
                                CellText { Layout.preferredWidth: 170; leftPadding: 6; text: fr.modelData.mount; font.weight: Font.Medium }
                                CellText { Layout.preferredWidth: 110; text: String(fr.modelData.dev).replace("/dev/", ""); dim: true; mono: true }
                                CellText { Layout.preferredWidth: 60; text: fr.modelData.fstype; dim: true }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s3
                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 6
                                        radius: 3
                                        color: Theme.soften(Theme.text, 0.08)
                                        Rectangle {
                                            width: parent.width * Math.min(1, Number(fr.modelData.pct) / 100)
                                            height: parent.height; radius: 3
                                            color: Number(fr.modelData.pct) >= win.diskAlert ? win.cHot : Number(fr.modelData.pct) >= 80 ? win.cWarmGlow : win.cTeal
                                        }
                                    }
                                    CellText { Layout.preferredWidth: 46; alignRight: true; mono: true; text: Number(fr.modelData.pct).toFixed(0) + "%" }
                                }
                                CellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(fr.modelData.freeKb); color: win.cTeal }
                                CellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(fr.modelData.totalKb); dim: true }
                                CellText { Layout.preferredWidth: 74; alignRight: true; mono: true; rightPadding: 6; text: win.hasNum(fr.modelData.inodePct) ? win.pct1(fr.modelData.inodePct) : qsTr("n/a"); dim: true }
                            }
                            HoverHandler { id: frHov; cursorShape: Qt.PointingHandCursor }
                            MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: win.openInFiles(fr.modelData.mount) }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Open in Files"), action: function () { win.openInFiles(fr.modelData.mount); } },
                                    { label: qsTr("Copy path"), action: function () { win.copy(fr.modelData.mount); } },
                                    { label: qsTr("Copy device"), action: function () { win.copy(fr.modelData.dev); } }
                                ], null, fr.modelData.mount, 0, 0)
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // ═══ NETWORK ═════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Network"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Network")
                    sub: qsTr("down %1 · up %2").arg(win.netStr(win.netRx)).arg(win.netStr(win.netTx))
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(ifGrid.implicitHeight, 440)
                    clip: true
                    contentWidth: width
                    contentHeight: ifGrid.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    GridLayout {
                        id: ifGrid
                        width: parent.width
                        columns: win.ifaceList.length > 1 ? (win.ifaceList.length > 2 ? 3 : 2) : 1
                        rowSpacing: Theme.s3
                        columnSpacing: Theme.s3
                        Repeater {
                            model: win.ifaceList
                            Panel {
                                id: ifc
                                required property var modelData
                                readonly property var a: win.addrs[ifc.modelData.name] || ({})
                                Layout.fillWidth: true
                                Layout.preferredHeight: 214
                                title: ifc.modelData.name.toUpperCase()
                                note: (ifc.modelData.up ? qsTr("up") : qsTr("down")) + " · " + (ifc.a.virtual ? qsTr("virtual") : ifc.modelData.kind === "wifi" ? "Wi-Fi" : qsTr("wired"))
                                      + (ifc.modelData.speedMbps > 0 ? " · " + ifc.modelData.speedMbps + " Mb/s" : (ifc.modelData.wifiQual >= 0 ? qsTr(" · signal %1%").arg(Math.round(100 * Math.min(70, ifc.modelData.wifiQual) / 70)) : ""))
                                noteColor: ifc.modelData.up ? win.cTeal : FaceKit.instMuted
                                Chart {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    series: [{ key: "rx:" + ifc.modelData.name, color: win.cTeal, label: qsTr("Down") }, { key: "tx:" + ifc.modelData.name, color: win.cPlum, label: qsTr("Up") }]
                                    yMax: 0; floorMax: 65536
                                    fmt: function (v) { return win.netStr(v); }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s4
                                    Legend { label: qsTr("Down"); value: win.netStr(ifc.modelData.rxBps); swatch: win.cTeal }
                                    Legend { label: qsTr("Up"); value: win.netStr(ifc.modelData.txBps); swatch: win.cPlum }
                                }
                                CellText { Layout.fillWidth: true; mono: true; dim: true; text: (ifc.a.v4 && ifc.a.v4.length ? ifc.a.v4.join(", ") : qsTr("no IPv4")) + (ifc.a.mac ? "  ·  " + ifc.a.mac : "") }
                                CellText { Layout.fillWidth: true; mono: true; dim: true; text: qsTr("since boot ↓ %1  ↑ %2").arg(win.sizeB(ifc.modelData.rxTotal)).arg(win.sizeB(ifc.modelData.txTotal)) + (ifc.a.rxErrs || ifc.a.txErrs ? qsTr(" · %1 errors").arg((ifc.a.rxErrs || 0) + (ifc.a.txErrs || 0)) : "") }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer([
                                        { label: qsTr("Copy IP address"), enabled: !!(ifc.a.v4 && ifc.a.v4.length), action: function () { win.copy(String(ifc.a.v4[0]).split("/")[0]); } },
                                        { label: qsTr("Copy MAC address"), enabled: !!ifc.a.mac, action: function () { win.copy(ifc.a.mac); } },
                                        { label: qsTr("Copy all addresses"), action: function () { win.copy([].concat(ifc.a.v4 || [], ifc.a.v6 || []).join("\n")); } }
                                    ], null, ifc.modelData.name, 0, 0)
                                }
                            }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    title: qsTr("CONNECTIONS")
                    note: win.connData.total !== undefined ? qsTr("%1 sockets · owners shown for your own programs").arg(win.connData.total) : qsTr("reading…")
                    trailing: [
                        AppSeg {
                            small: true
                            options: [{ value: "ESTABLISHED", label: qsTr("Connected") }, { value: "LISTEN", label: qsTr("Listening") }, { value: "all", label: qsTr("All") }]
                            value: win.connState
                            onSelected: function (v) { win.connState = v; }
                        }
                    ]
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        CellText { Layout.preferredWidth: 52; text: qsTr("Proto"); dim: true; leftPadding: 6 }
                        CellText { Layout.preferredWidth: 220; text: qsTr("Local"); dim: true }
                        CellText { Layout.fillWidth: true; text: qsTr("Remote"); dim: true }
                        CellText { Layout.preferredWidth: 96; text: qsTr("State"); dim: true }
                        CellText { Layout.preferredWidth: 160; text: qsTr("Process"); dim: true }
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.connRows
                        delegate: Item {
                            id: cr
                            required property var modelData
                            width: ListView.view.width
                            height: 24
                            RowBg { anchors.fill: parent; lit: crHov.hovered }
                            RowLayout {
                                anchors.fill: parent
                                spacing: 0
                                CellText { Layout.preferredWidth: 52; leftPadding: 6; text: cr.modelData.proto; dim: true; mono: true }
                                CellText { Layout.preferredWidth: 220; text: cr.modelData.local; mono: true }
                                CellText { Layout.fillWidth: true; text: cr.modelData.state === "LISTEN" || cr.modelData.state === "UNCONN" ? "—" : cr.modelData.remote; mono: true }
                                CellText { Layout.preferredWidth: 96; text: cr.modelData.state.toLowerCase(); color: cr.modelData.state === "ESTABLISHED" ? win.cTeal : FaceKit.instMuted }
                                CellText { Layout.preferredWidth: 160; text: cr.modelData.proc ? cr.modelData.proc + "  " + cr.modelData.pid : qsTr("(other user)"); dim: !cr.modelData.proc }
                            }
                            HoverHandler { id: crHov; cursorShape: cr.modelData.pid ? Qt.PointingHandCursor : Qt.ArrowCursor }
                            MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: if (cr.modelData.pid) win.showProcess(cr.modelData.pid) }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Go to process"), enabled: !!cr.modelData.pid, action: function () { win.showProcess(cr.modelData.pid); } },
                                    { label: qsTr("Copy remote address"), enabled: cr.modelData.state !== "LISTEN", action: function () { win.copy(cr.modelData.remote); } },
                                    { label: qsTr("Copy local address"), action: function () { win.copy(cr.modelData.local); } }
                                ], null, cr.modelData.local, 0, 0)
                            }
                        }
                    }
                }
            }

            // ═══ GPU ═════════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "GPU"
                spacing: Theme.s3
                PageHead {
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
                        Panel {
                            id: gp
                            required property var modelData
                            readonly property string k: win.gid(gp.modelData)
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            title: (gp.modelData.vendor === "nvidia" ? "NVIDIA · " : gp.modelData.vendor === "intel" ? "INTEL · " : "") + String(gp.modelData.name || "GPU").replace("NVIDIA ", "")
                            note: gp.modelData.asleep ? qsTr("asleep — powered down, no work") : gp.modelData.unreadable ? qsTr("no reading — %1").arg(gp.modelData.utilReason) : win.pct1(gp.modelData.utilPct)
                            noteColor: gp.modelData.asleep ? win.cLav : Theme.textDim
                            Chart {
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
                                StatCell { label: qsTr("Busy"); value: gp.modelData.asleep ? qsTr("asleep") : win.pct1(gp.modelData.utilPct); sub: gp.modelData.utilNote || "" }
                                StatCell { label: qsTr("Memory"); value: win.hasNum(gp.modelData.memUsedMb) ? qsTr("%1 / %2 MiB").arg(Math.round(gp.modelData.memUsedMb)).arg(Math.round(gp.modelData.memTotalMb)) : qsTr("shared"); sub: win.hasNum(gp.modelData.memUsedMb) ? "" : (gp.modelData.memUsedReason || "") }
                                StatCell { label: qsTr("Temperature"); value: win.tempText(gp.modelData.tempC); valueColor: win.tempColor(gp.modelData.tempC); sub: win.hasNum(gp.modelData.tempC) ? "" : (gp.modelData.tempReason || "") }
                                StatCell { label: qsTr("Power"); value: win.hasNum(gp.modelData.powerW) ? Number(gp.modelData.powerW).toFixed(1) + " W" : "—"; sub: win.hasNum(gp.modelData.powerLimitW) ? qsTr("limit %1 W").arg(Number(gp.modelData.powerLimitW).toFixed(0)) : (gp.modelData.powerReason || "") ; valueColor: win.cWarmGlow }
                                StatCell { label: qsTr("Clock"); value: win.hasNum(gp.modelData.clockMhz) ? Math.round(gp.modelData.clockMhz) + " MHz" : "—"; sub: win.hasNum(gp.modelData.maxClockMhz) ? qsTr("max %1 MHz").arg(Math.round(gp.modelData.maxClockMhz)) : "" }
                                StatCell { label: qsTr("Bus"); value: gp.modelData.slot || gp.modelData.id || "—" }
                            }
                        }
                    }
                    Panel {
                        visible: win.gpus.length === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        title: qsTr("NO GPU COUNTERS")
                        Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: win.unavailable("gpu", win.gpu.reason || "no readable GPU utilisation counter"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 4
                    title: qsTr("PROCESSES USING A GPU")
                    note: win.gpuProcData.asleep ? qsTr("NVIDIA asleep · Intel per-client stats") : qsTr("kernel per-client stats + NVIDIA driver")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        CellText { Layout.fillWidth: true; text: qsTr("Process"); dim: true; leftPadding: 6 }
                        CellText { Layout.preferredWidth: 70; text: qsTr("PID"); dim: true; alignRight: true }
                        CellText { Layout.preferredWidth: 120; text: qsTr("GPU"); dim: true; leftPadding: 16 }
                        CellText { Layout.preferredWidth: 80; text: qsTr("Busy"); dim: true; alignRight: true }
                        CellText { Layout.preferredWidth: 90; text: qsTr("VRAM"); dim: true; alignRight: true; rightPadding: 6 }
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
                            RowBg { anchors.fill: parent; lit: grHov.hovered }
                            RowLayout {
                                anchors.fill: parent
                                spacing: 0
                                CellText { Layout.fillWidth: true; leftPadding: 6; text: gr.modelData.name }
                                CellText { Layout.preferredWidth: 70; alignRight: true; mono: true; dim: true; text: String(gr.modelData.pid) }
                                CellText { Layout.preferredWidth: 120; leftPadding: 16; dim: true; text: gr.modelData.src }
                                CellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: gr.modelData.pct.toFixed(1) + "%"; color: gr.modelData.pct >= 50 ? win.cWarmGlow : Theme.text }
                                CellText { Layout.preferredWidth: 90; alignRight: true; mono: true; rightPadding: 6; dim: true; text: win.hasNum(gr.modelData.memMb) ? Math.round(gr.modelData.memMb) + " MiB" : "—" }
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

            // ═══ THERMAL ═════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Thermal"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Thermal")
                    sub: win.hottest ? qsTr("hottest: %1 at %2").arg(win.hottest.name).arg(win.tempText(win.hottest.c)) : "—"
                    subColor: win.hottest && Number(win.hottest.c) >= win.tempAlert ? win.cHot : FaceKit.instDim
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("TEMPERATURES")
                        trailing: [
                            Legend { label: qsTr("CPU"); value: win.tempText(win.cpuTempC); swatch: win.cWarmGlow },
                            Legend { label: qsTr("Hottest"); value: win.hottest ? win.tempText(win.hottest.c) : "—"; swatch: win.cWarm }
                        ]
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "cpuT", color: win.cWarmGlow, label: qsTr("CPU") }, { key: "hot", color: win.cWarm, label: qsTr("Hottest"), fill: false }].concat(win.gpus.filter(function (g) { return win.hasNum(g.tempC); }).map(function (g) { return { key: "gt:" + win.gid(g), color: win.cLav, label: qsTr("GPU"), fill: false }; }))
                            yMax: 100
                            fmt: function (v) { return Math.round(v) + " °C"; }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        title: qsTr("FANS")
                        note: win.fanList.length ? qsTr("%1 tachometers").arg(win.fanList.length) : qsTr("none readable")
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: win.fanList.slice(0, 4).map(function (f, i) { return { key: "fan:" + f.id, color: [win.cWarm, win.cWarmGlow, win.cWarmDeep, win.cLav][i], label: f.label || qsTr("Fan %1").arg(String(f.id).replace("fan", "")), fill: i === 0 }; })
                            yMax: 0; floorMax: 2000
                            fmt: function (v) { return Math.round(v) + " rpm"; }
                            emptyText: win.fans.reason || qsTr("gathering…")
                        }
                        Repeater {
                            model: win.fanList
                            Meter {
                                required property var modelData
                                label: modelData.label || qsTr("Fan %1").arg(String(modelData.id).replace("fan", ""))
                                value: modelData.rpm / Math.max(1, modelData.maxRpm || 9000)
                                readout: modelData.rpm > 0 ? modelData.rpm + " rpm" : qsTr("stopped")
                                labelW: 70
                                useOverride: true
                                overrideColor: modelData.maxRpm && modelData.rpm / modelData.maxRpm >= 0.9 ? win.cHot : win.cWarm
                            }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 4
                    title: qsTr("SENSORS")
                    note: win.temps.sensors ? qsTr("%1 readings · alert at %2 °C").arg(win.temps.sensors.length).arg(win.tempAlert) : "—"
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: sensGrid.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        GridLayout {
                            id: sensGrid
                            width: parent.width
                            columns: 2
                            rowSpacing: Theme.s2
                            columnSpacing: Theme.s7
                            Repeater {
                                model: win.temps.sensors || []
                                Meter {
                                    required property var modelData
                                    label: String(modelData.chip) + " · " + String(modelData.label)
                                    value: win.hasNum(modelData.c) ? Math.min(1, Number(modelData.c) / 100) : 0
                                    readout: win.tempText(modelData.c)
                                    labelW: 170
                                    readW: 60
                                    useOverride: true
                                    overrideColor: win.tempColor(modelData.c)
                                }
                            }
                        }
                    }
                }
            }

            // ═══ POWER ═══════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Power"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Power")
                    sub: (win.power.onAc === true ? qsTr("plugged in") : win.power.onAc === false ? qsTr("on battery") : "—")
                         + (win.bat ? " · " + win.pctInt(win.bat.pct) + " · " + win.bat.status : "")
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("BATTERY")
                        note: win.bat ? (win.bat.model ? win.bat.model : win.bat.name) : qsTr("no battery")
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s6
                            visible: !!win.bat
                            Text {
                                text: win.bat ? win.pctInt(win.bat.pct) : "—"
                                color: win.bat && Number(win.bat.pct) <= win.battAlert && win.bat.status === "Discharging" ? win.cHot : Theme.text
                                font.family: Theme.fNum; font.pixelSize: Theme.tDisplay + 6; font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            ColumnLayout {
                                spacing: 2
                                Text { text: win.bat ? win.bat.status : ""; color: win.cTeal; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                                Text {
                                    text: win.bat && win.hasNum(win.bat.etaSecs) ? (win.bat.status === "Charging" ? qsTr("full in %1") : qsTr("%1 left")).arg(win.durText(win.bat.etaSecs))
                                          : win.bat ? (win.bat.wattsReason || "") : ""
                                    color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "bat", color: win.cTeal, label: qsTr("Charge") }]
                            emptyText: win.bat ? qsTr("gathering…") : qsTr("no battery in this machine")
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 4
                            rowSpacing: Theme.s3
                            columnSpacing: Theme.s4
                            visible: !!win.bat
                            StatCell { label: qsTr("Rate"); value: win.hasNum(win.batWatts) ? win.batWatts.toFixed(1) + " W" : "—"; sub: win.bat && !win.hasNum(win.batWatts) ? (win.bat.wattsReason || "") : (win.bat && win.bat.status === "Charging" ? qsTr("charging") : qsTr("drawing")); valueColor: win.cWarmGlow }
                            StatCell { label: qsTr("Energy"); value: win.bat && win.hasNum(win.bat.energyWh) ? win.bat.energyWh + " Wh" : "—"; sub: win.bat && win.hasNum(win.bat.fullWh) ? qsTr("of %1 Wh").arg(win.bat.fullWh) : "" }
                            StatCell { label: qsTr("Health"); value: win.bat && win.hasNum(win.bat.healthPct) ? win.bat.healthPct + "%" : "—"; sub: win.bat && win.hasNum(win.bat.designWh) ? qsTr("design %1 Wh").arg(win.bat.designWh) : ""; valueColor: win.bat && Number(win.bat.healthPct) < 70 ? win.cWarmGlow : Theme.text }
                            StatCell { label: qsTr("Cycles"); value: win.bat && win.hasNum(win.bat.cycles) && win.bat.cycles > 0 ? String(win.bat.cycles) : "—"; sub: win.bat && win.bat.tech ? win.bat.tech + (win.hasNum(win.bat.voltage) ? " · " + win.bat.voltage + " V" : "") : "" }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("POWER DRAW")
                        Chart {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            series: [{ key: "batW", color: win.cWarmGlow, label: qsTr("Battery") }].concat(win.gpus.filter(function (g) { return g.vendor === "nvidia"; }).map(function (g) { return { key: "gp:" + win.gid(g), color: win.cLav, label: qsTr("NVIDIA GPU"), fill: false }; }))
                                    .concat([{ key: "pkgW", color: win.cWarm, label: qsTr("CPU package"), fill: false }])
                            yMax: 0; floorMax: 10
                            fmt: function (v) { return Number(v).toFixed(1) + " W"; }
                            emptyText: win.bat && win.bat.status !== "Discharging" && !win.hasNum(win.power.packageW)
                                       ? qsTr("No readable power draw right now: the battery is %1 (no current flowing) and the CPU energy counter is root-only.").arg(String(win.bat.status).toLowerCase())
                                       : qsTr("gathering…")
                        }
                        InfoLine { label: qsTr("Adapter"); value: win.power.mains && win.power.mains.length ? win.power.mains.map(function (m) { return m.name + (m.online ? qsTr(" online") : qsTr(" offline")); }).join(", ") : "—" }
                        InfoLine { label: qsTr("Profile"); value: win.nn(win.power.profile); sub: win.power.platformProfile ? qsTr("firmware: %1").arg(win.power.platformProfile) : "" }
                        InfoLine { label: qsTr("CPU power cap"); value: win.hasNum(win.power.pl1W) ? win.power.pl1W + " W" : "—"; sub: qsTr("sustained limit (PL1)") }
                        InfoLine { label: qsTr("CPU package"); value: win.hasNum(win.power.packageW) ? Number(win.power.packageW).toFixed(1) + " W" : qsTr("unavailable"); sub: win.hasNum(win.power.packageW) ? "" : qsTr("energy counter is root-only") }
                        InfoLine { label: qsTr("Battery maker"); value: win.bat ? [win.bat.mfr, win.bat.model].filter(function (x) { return !!x; }).join(" ") || "—" : "—" }
                    }
                }
            }

            // ═══ STARTUP ═════════════════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Startup"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Startup")
                    showRange: false
                    sub: qsTr("%1 apps start when you sign in · %2 started by the desktop").arg(win.startupApps.rows.filter(function (r) { return r.enabled && win.startsHere(r); }).length).arg(win.session.rows.length)
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    title: qsTr("APPS THAT START WHEN YOU SIGN IN")
                    note: qsTr("off writes your own override")
                    trailing: [ Btn { mark: qsTr("Open folder"); icon: "folder"; onTapped: win.openInFiles(win.startupApps.userDir || (win.homeDir + "/.config/autostart")) } ]
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 1
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.startupApps.rows
                        delegate: Item {
                            id: su
                            required property var modelData
                            width: ListView.view.width
                            height: 40
                            RowBg { anchors.fill: parent; lit: suHov.hovered }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8; anchors.rightMargin: 8
                                spacing: Theme.s4
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    CellText { Layout.fillWidth: true; text: su.modelData.name; font.weight: Font.Medium; color: su.modelData.enabled ? Theme.text : FaceKit.instMuted }
                                    CellText { Layout.fillWidth: true; text: (su.modelData.comment ? su.modelData.comment + "  ·  " : "") + su.modelData.exec; dim: true; font.pixelSize: Theme.tMicro }
                                }
                                CellText { Layout.preferredWidth: 150; text: !win.startsHere(su.modelData) ? qsTr("%1 only").arg(String(su.modelData.onlyShowIn || "").replace(/;$/, "").replace(/;/g, ", ") || qsTr("other desktops")) : su.modelData.scope === "user" ? qsTr("yours") : qsTr("system"); dim: true }
                                CellText { Layout.preferredWidth: 110; alignRight: true
                                    text: !su.modelData.enabled ? qsTr("Off") : win.startsHere(su.modelData) ? qsTr("On") : qsTr("not on %1").arg(win.desktopName)
                                    color: su.modelData.enabled && win.startsHere(su.modelData) ? win.cTeal : FaceKit.instMuted }
                                SetSwitch {
                                    checked: su.modelData.enabled
                                    onToggled: function (v) { win.setStartup(su.modelData, v); }
                                }
                            }
                            HoverHandler { id: suHov }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: su.modelData.enabled ? qsTr("Don't start at sign-in") : qsTr("Start at sign-in"), action: function () { win.setStartup(su.modelData, !su.modelData.enabled); } },
                                    { separator: true },
                                    { label: qsTr("Open file location"), action: function () { win.openInFiles(String(su.modelData.path).replace(/\/[^\/]*$/, "")); } },
                                    { label: qsTr("Copy command"), action: function () { win.copy(su.modelData.exec); } }
                                ], null, su.modelData.name, 0, 0)
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 4
                    spacing: Theme.s3
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        title: qsTr("STARTED BY THE DESKTOP SESSION")
                        note: win.session.mode === "lua" ? qsTr("Hyprland Lua config · read-only") : win.session.mode === "conf" ? qsTr("hyprland.conf · read-only") : ""
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.session.rows
                            delegate: Item {
                                id: ss
                                required property var modelData
                                width: ListView.view.width
                                height: 24
                                RowBg { anchors.fill: parent; lit: ssHov.hovered }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6; anchors.rightMargin: 6
                                    spacing: Theme.s4
                                    CellText { Layout.preferredWidth: 190; text: ss.modelData.program; font.weight: Font.Medium }
                                    CellText { Layout.fillWidth: true; text: ss.modelData.cmd; dim: true; mono: true; elide: Text.ElideRight }
                                    CellText { Layout.preferredWidth: 150; text: String(ss.modelData.file).split("/").pop() + ":" + ss.modelData.line; dim: true; alignRight: true }
                                }
                                HoverHandler { id: ssHov }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer([
                                        { label: qsTr("Copy command"), action: function () { win.copy(ss.modelData.cmd); } },
                                        { label: qsTr("Show config file in Files"), action: function () { win.openInFiles(String(ss.modelData.file).replace(/\/[^\/]*$/, "")); } }
                                    ], null, ss.modelData.program, 0, 0)
                                }
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        title: qsTr("USER SERVICES")
                        note: qsTr("start at sign-in · read-only")
                        ListView {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.svc.rows.filter(function (r) { return r.scope === "user" && r.enabled === "enabled"; })
                            delegate: Item {
                                id: us
                                required property var modelData
                                width: ListView.view.width
                                height: 22
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6; anchors.rightMargin: 6
                                    CellText { Layout.fillWidth: true; text: us.modelData.name.replace(/\.service$/, "") }
                                    CellText { text: us.modelData.active; color: us.modelData.active === "active" ? win.cTeal : us.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                                }
                                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: { win.tab = "Services"; win.svcQuery = us.modelData.name; } }
                            }
                        }
                    }
                }
            }

            // ═══ SERVICES (read-only) ════════════════════════════════
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Services"
                spacing: Theme.s3
                PageHead {
                    title: qsTr("Services")
                    showRange: false
                    sub: qsTr("%1 running · %2 failed · read-only overview").arg(win.svc.rows.filter(function (r) { return r.active === "active"; }).length).arg(win.svc.rows.filter(function (r) { return r.active === "failed"; }).length)
                    subColor: win.svc.rows.some(function (r) { return r.active === "failed"; }) ? win.cWarmGlow : FaceKit.instDim
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppField {
                        id: svcField
                        Layout.fillWidth: true
                        hint: qsTr("Search services")
                        text: win.svcQuery
                        onEdited: function (t) { win.svcQuery = t; }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "all", label: qsTr("All") }, { value: "active", label: qsTr("Running") }, { value: "failed", label: qsTr("Failed") }, { value: "inactive", label: qsTr("Stopped") }]
                        value: win.svcState
                        onSelected: function (v) { win.svcState = v; }
                    }
                    AppSeg {
                        small: true
                        options: [{ value: "both", label: qsTr("Both") }, { value: "system", label: qsTr("System") }, { value: "user", label: qsTr("Mine") }]
                        value: win.svcScope
                        onSelected: function (v) { win.svcScope = v; }
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SmoothRect {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.text, Theme.aFaint * 0.7)
                        border.width: 1
                        border.color: Theme.soften(Theme.text, Theme.aWash)
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: win.svcCols
                                HeadCell {
                                    required property var modelData
                                    col: modelData
                                    resizable: false
                                    Layout.preferredWidth: modelData.w || -1
                                    Layout.fillWidth: !modelData.w
                                    sortKey: win.svcSort
                                    desc: win.svcDesc
                                    onSortTapped: { if (win.svcSort === modelData.id) win.svcDesc = !win.svcDesc; else { win.svcSort = modelData.id; win.svcDesc = modelData.id === "mem"; } }
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.soften(Theme.text, 0.08) }
                        ListView {
                            id: svcList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            spacing: 1
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.svcRows
                            delegate: Item {
                                id: sv
                                required property var modelData
                                width: ListView.view.width
                                height: 26
                                RowBg { anchors.fill: parent; lit: svHov.hovered }
                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 0
                                    CellText { Layout.preferredWidth: 250; leftPadding: 6; text: sv.modelData.name.replace(/\.service$/, ""); font.weight: Font.Medium }
                                    CellText { Layout.fillWidth: true; text: sv.modelData.desc; dim: true }
                                    CellText { Layout.preferredWidth: 110; text: sv.modelData.active + (sv.modelData.sub && sv.modelData.sub !== sv.modelData.active ? " · " + sv.modelData.sub : ""); color: sv.modelData.active === "active" ? win.cTeal : sv.modelData.active === "failed" ? win.cHot : FaceKit.instMuted }
                                    CellText { Layout.preferredWidth: 80; text: sv.modelData.enabled || "—"; dim: true }
                                    CellText { Layout.preferredWidth: 60; text: sv.modelData.scope === "user" ? qsTr("mine") : qsTr("system"); dim: true }
                                    CellText { Layout.preferredWidth: 70; alignRight: true; mono: true; text: sv.modelData.pid ? String(sv.modelData.pid) : "—"; dim: true }
                                    CellText { Layout.preferredWidth: 84; alignRight: true; mono: true; rightPadding: 6; text: win.hasNum(sv.modelData.memKb) ? win.sizeKb(sv.modelData.memKb) : "—" }
                                }
                                HoverHandler { id: svHov; cursorShape: sv.modelData.pid ? Qt.PointingHandCursor : Qt.ArrowCursor }
                                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: if (sv.modelData.pid) win.showProcess(sv.modelData.pid) }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer([
                                        { label: qsTr("Go to process"), enabled: !!sv.modelData.pid, action: function () { win.showProcess(sv.modelData.pid); } },
                                        { separator: true },
                                        { label: qsTr("Copy name"), action: function () { win.copy(sv.modelData.name); } },
                                        { label: qsTr("Copy status command"), action: function () { win.copy("systemctl " + (sv.modelData.scope === "user" ? "--user " : "") + "status " + sv.modelData.name); } },
                                        { label: qsTr("Copy log command"), action: function () { win.copy("journalctl " + (sv.modelData.scope === "user" ? "--user " : "") + "-u " + sv.modelData.name + " -e"); } }
                                    ], null, sv.modelData.name, 0, 0)
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: svcList.count === 0
                                text: win.svc.reason ? win.svc.reason : (win.svc.rows.length ? qsTr("No service matches") : qsTr("reading services…"))
                                color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Services are shown read-only. Starting and stopping them is an administrator task; right-click a service to copy its status or log command.")
                    color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }

            // ── notice strip (export saved, action results) ───────────
            Rectangle {
                id: notice
                visible: win.actMsg.length > 0
                z: 60
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.s5
                width: Math.min(parent.width - 40, noticeRow.implicitWidth + 28)
                height: 38
                radius: Theme.r2
                color: Theme.elevated
                border.width: 1
                border.color: Theme.soften(win.accentFocus, 0.5)
                RowLayout {
                    id: noticeRow
                    anchors.fill: parent
                    anchors.leftMargin: 14; anchors.rightMargin: 8
                    spacing: Theme.s4
                    Text {
                        Layout.fillWidth: true
                        text: win.actMsg
                        color: Theme.text
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    Btn { visible: win.noticePath.length > 0; mark: qsTr("Show in Files"); onTapped: win.openInFiles(String(win.noticePath).replace(/\/[^\/]*$/, "")) }
                    Btn { mark: ""; icon: "x"; onTapped: { win.actMsg = ""; win.noticePath = ""; } }
                }
            }
        }
    }

    // ── table helpers that the delegates call ─────────────────────────
    readonly property real fixedColsW: {
        var w = 0;
        for (var i = 0; i < win.visCols.length; i++) if (win.visCols[i].w) w += win.colWidth(win.visCols[i]);
        return w;
    }
    readonly property int flexCols: {
        var n = 0;
        for (var i = 0; i < win.visCols.length; i++) if (!win.visCols[i].w) n++;
        return n;
    }
    function cellText(id, r) {
        if (id === "name") return r.name;
        if (id === "pid") return String(r.pid);
        if (id === "user") return r.user;
        if (id === "state") return win.stateWord(r.state);
        if (id === "cpu") return r.cpu >= 0 ? r.cpu.toFixed(1) + "%" : "—";
        if (id === "mem") return win.sizeKb(r.rssKb);
        if (id === "disk") return r.rBps >= 0 ? win.rateStr(r.rBps + Math.max(0, r.wBps), false) : "—";
        if (id === "net") return r.net >= 0 ? String(r.net) : "—";
        if (id === "gpu") return r.gpu >= 0 ? r.gpu.toFixed(1) + "%" : "—";
        if (id === "threads") return String(r.threads);
        if (id === "nice") return win.niceWord(r.nice);
        if (id === "cputime") return win.durText(r.cpuSecs);
        if (id === "started") return win.startText(r.startEpoch);
        if (id === "cmd") return r.cmd || r.name;
        return "";
    }

    // ── services / connections table state ───────────────────────────
    property string svcQuery: ""
    property string svcState: "all"
    property string svcScope: "both"
    property string svcSort: "state"
    property bool svcDesc: false
    readonly property var svcCols: [
        { id: "name", label: qsTr("Service"), w: 250 },
        { id: "desc", label: qsTr("Description"), w: 0 },
        { id: "state", label: qsTr("State"), w: 110 },
        { id: "enabled", label: qsTr("At boot"), w: 80 },
        { id: "scope", label: qsTr("Scope"), w: 60 },
        { id: "pid", label: qsTr("PID"), w: 70, alignRight: true },
        { id: "mem", label: qsTr("Memory"), w: 84, alignRight: true }
    ]
    readonly property var svcRows: {
        var q = win.svcQuery.trim().toLowerCase(), out = [];
        var rows = win.svc.rows || [];
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            if (win.svcScope !== "both" && r.scope !== win.svcScope) continue;
            if (win.svcState === "active" && r.active !== "active") continue;
            if (win.svcState === "failed" && r.active !== "failed") continue;
            if (win.svcState === "inactive" && r.active !== "inactive") continue;
            if (q.length && (r.name + " " + r.desc).toLowerCase().indexOf(q) < 0) continue;
            out.push(r);
        }
        var k = win.svcSort, d = win.svcDesc ? -1 : 1;
        var rank = { failed: 0, active: 1, activating: 2, deactivating: 3, inactive: 4 };
        out.sort(function (a, b) {
            var r;
            if (k === "state") r = (rank[a.active] === undefined ? 5 : rank[a.active]) - (rank[b.active] === undefined ? 5 : rank[b.active]);
            else if (k === "mem") r = (a.memKb || 0) - (b.memKb || 0);
            else if (k === "pid") r = (a.pid || 0) - (b.pid || 0);
            else { var av = String(a[k === "desc" ? "desc" : k === "enabled" ? "enabled" : k === "scope" ? "scope" : "name"]).toLowerCase(), bv = String(b[k === "desc" ? "desc" : k === "enabled" ? "enabled" : k === "scope" ? "scope" : "name"]).toLowerCase(); r = av < bv ? -1 : av > bv ? 1 : 0; }
            if (r === 0) r = a.name < b.name ? -1 : 1;
            return r * d;
        });
        return out;
    }
    property string connState: "ESTABLISHED"
    readonly property var connRows: {
        var rows = win.connData.rows || [], out = [];
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            if (win.connState !== "all" && r.state !== win.connState) continue;
            out.push(r);
        }
        return out;
    }

    // ── sheets ────────────────────────────────────────────────────────
    Sheet {
        id: affSheet
        title: qsTr("Processor affinity")
        body: {
            var p = win.findProc(win.affPid);
            return qsTr("Choose which processors %1 may run on. Programs normally run on all of them; limiting one keeps it off cores you want free.").arg(p ? p.name + " (PID " + p.pid + ")" : qsTr("this process"));
        }
        sheetW: 520
        GridLayout {
            Layout.fillWidth: true
            columns: 5
            rowSpacing: Theme.s2
            columnSpacing: Theme.s2
            Repeater {
                model: win.affSel.length
                Rectangle {
                    id: ac
                    required property int index
                    readonly property bool on: !!win.affSel[ac.index]
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: Theme.r1
                    color: ac.on ? Theme.soften(win.cTeal, 0.22) : Theme.soften(Theme.text, acHov.hovered ? Theme.aWash : Theme.aFaint)
                    border.width: 1
                    border.color: ac.on ? Theme.soften(win.cTeal, 0.7) : Theme.soften(Theme.text, Theme.aWash)
                    Text {
                        anchors.centerIn: parent
                        text: (ac.on ? "✓ " : "") + qsTr("CPU %1").arg(ac.index)
                        color: ac.on ? Theme.text : FaceKit.instMuted
                        font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    HoverHandler { id: acHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { var a = win.affSel.slice(); a[ac.index] = !a[ac.index]; win.affSel = a; } }
                }
            }
        }
        buttons: [
            Btn { mark: qsTr("All"); onTapped: win.affSel = win.affSel.map(function () { return true; }) },
            Btn { mark: qsTr("Cancel"); onTapped: affSheet.shown = false },
            Btn { mark: qsTr("Apply"); primary: true; onTapped: win.applyAffinity() }
        ]
    }

    Sheet {
        id: alertSheet
        title: qsTr("Alert rules")
        body: qsTr("Monitor raises an alert when a reading stays past its limit for the hold time. Alerts show on the Overview, in the side rail, and in the log.")
        sheetW: 520
        Stepper { label: qsTr("Processor busy"); sub: qsTr("total CPU use"); key: "app_mon_cpu_alert"; def: 90; step: 5; lo: 50; hi: 100; unit: "%" }
        Stepper { label: qsTr("Memory in use"); key: "app_mon_mem_alert"; def: 85; step: 5; lo: 50; hi: 99; unit: "%" }
        Stepper { label: qsTr("Swap in use"); key: "app_mon_swap_alert"; def: 50; step: 10; lo: 10; hi: 100; unit: "%" }
        Stepper { label: qsTr("Disk full"); sub: qsTr("any mounted filesystem"); key: "app_mon_disk_alert"; def: 90; step: 1; lo: 50; hi: 99; unit: "%" }
        Stepper { label: qsTr("Temperature"); sub: qsTr("hottest sensor"); key: "app_mon_temp_alert"; def: 85; step: 5; lo: 50; hi: 105; unit: " °C" }
        Stepper { label: qsTr("Battery low"); sub: qsTr("while discharging"); key: "app_mon_batt_alert"; def: 15; step: 5; lo: 5; hi: 50; unit: "%" }
        Stepper { label: qsTr("Hold for"); sub: qsTr("how long it must last before it counts"); key: "app_mon_alert_hold"; def: 10; step: 5; lo: 0; hi: 120; unit: " s" }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text { text: qsTr("Send a desktop notification"); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                Text { text: qsTr("while Monitor is open"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp }
            }
            SetSwitch { key: "app_mon_alert_notify"; defaultValue: false }
        }
        buttons: [
            Btn { mark: qsTr("Reset"); onTapped: SettingsStore.clearValues(["app_mon_cpu_alert", "app_mon_mem_alert", "app_mon_swap_alert", "app_mon_disk_alert", "app_mon_temp_alert", "app_mon_batt_alert", "app_mon_alert_hold", "app_mon_alert_notify"]) },
            Btn { mark: qsTr("Clear log"); onTapped: win.alertLog = [] },
            Btn { mark: qsTr("Done"); primary: true; onTapped: alertSheet.shown = false }
        ]
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
