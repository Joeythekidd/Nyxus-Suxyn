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
import "sysmon"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("System Monitor")
    iconName: "nyxus-sysmon-gtk"
    // the health word stands here too, so it can be read from every page
    subtitleText: win.host.length ? [win.host, win.kernel, win.heat >= 0 && win.hottestNow ? win.heatWord + " " + win.tempText(win.hottestNow.c) : ""].filter(function (x) { return x.length; }).join(" · ") : qsTr("System activity")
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
        // null until a drive REPORTS one: drives that report nothing are not "0% busy"
        var m = null;
        for (var i = 0; i < win.devList.length; i++)
            if (win.hasNum(win.devList[i].busyPct))
                m = Math.max(m === null ? 0 : m, Number(win.devList[i].busyPct));
        return m;
    }
    // the same of the real drives alone: zram is memory, and its work is no drive's
    readonly property var driveBusy: {
        var m = null;
        for (var i = 0; i < win.diskCards.length; i++)
            if (win.hasNum(win.diskCards[i].busyPct))
                m = Math.max(m === null ? 0 : m, Number(win.diskCards[i].busyPct));
        return m;
    }
    readonly property var avgFreq: {
        var f = win.cpuInfo && win.cpuInfo.freqMhz ? win.cpuInfo.freqMhz : null;
        if (!f) return null;
        var s = 0, n = 0;
        for (var i = 0; i < f.length; i++) if (win.hasNum(f[i])) { s += Number(f[i]); n++; }
        return n ? s / n : null;
    }
    readonly property var batWatts: win.bat && win.hasNum(win.bat.watts) ? Number(win.bat.watts) : null
    // T-0218: read by the Overview and by the page that is about it
    // the file system that stands for the machine's storage: the root, or a fuller one that has reached its alert level
    readonly property var mainFs: {
        var l = win.fsList, root = null, worst = null, i;
        for (i = 0; i < l.length; i++) {
            if (String(l[i].mount) === "/") root = l[i];
            if (Number(l[i].pct) >= win.diskAlert && (!worst || Number(l[i].pct) > Number(worst.pct))) worst = l[i];
        }
        return worst ? worst : root ? root : l.length ? l[0] : null;
    }
    // the busiest thread: which one, and how busy
    readonly property var busiestCore: {
        var c = win.cores, at = -1, hi = -1, i;
        for (i = 0; i < c.length; i++) if (win.hasNum(c[i]) && Number(c[i]) > hi) { hi = Number(c[i]); at = i; }
        return at < 0 ? null : { at: at, pct: hi };
    }
    // which part of the machine a sensor belongs to
    function partOf(chip, label) {
        var c = String(chip).toLowerCase(), l = String(label || "").toLowerCase();
        if (/cpu|processor|package|tctl|tdie/.test(l) || /^(k10temp|coretemp|zenpower|cpu_thermal|fam15h_power)/.test(c)) return qsTr("CPU");
        if (/gpu|video|graphics/.test(l) || /^(amdgpu|radeon|nouveau|nvidia|i915|xe$)/.test(c)) return qsTr("GPU");
        if (/ssd|nvme|drive|disk/.test(l) || /^(nvme|drivetemp)/.test(c)) return qsTr("Drive");
        if (/dimm|memory/.test(l) || /^(spd5118|jc42)/.test(c)) return qsTr("Memory");
        if (/wifi|wlan/.test(l) || /^(iwlwifi|ath\d+k|mt7\d|rtw\d|brcmfmac)/.test(c)) return qsTr("Wi-Fi");
        if (/^bat/.test(l) || /^bat/.test(c)) return qsTr("Battery");
        return qsTr("System");          // the board's own zones and the rest of the machine
    }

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
    readonly property color cTeal: Theme.mxBleed ? Theme.swaW : Theme.rose ? Theme.swaRoseCalBlue : Theme.swaTeal
    readonly property color cIce: Theme.mxBleed ? Theme.swaT2 : Theme.swaIcePrime
    readonly property color cPlum: Theme.rose ? Theme.swaRoseViolet : Theme.swaPlumFill
    readonly property color cLav: Theme.mxBleed ? Theme.swaT15 : Theme.rose ? Theme.swaRoseBlush : Theme.swaPlumLit
    readonly property color cAlt: Theme.swaWeave           // the extra series that is NOT heat (disk, swap)
    readonly property color cAltGlow: Theme.swaWeaveGlow
    readonly property color cWarm: Theme.swaWeave
    readonly property color cWarmGlow: Theme.swaWeaveGlow
    readonly property color cWarmDeep: Theme.swaWeaveDeep
    readonly property color cHot: Theme.swaDangerMi
    readonly property color cOk: Theme.swaOkMi
    readonly property color accentHair: Theme.swaLitLook[4]
    readonly property color accentFocus: Theme.swaRingInk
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
        // 2026-12-02 (b3): AppWindow now knows its own address (WinCtl); the title walk below is only the fallback
        if (win.hyprTop) return win.hyprTop;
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
        return Quickshell.shellPath("sysmon-io.py");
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
    // ── T-0246 honesty: did the last reading arrive? ──────────────────
    // `snapFailed` is raised by a dead helper, a bad answer or the watchdog,
    // and cleared only by the next good sample. The figures on show are then
    // the LAST ones, and every page says so instead of wearing them as live.
    property bool snapFailed: false
    property string snapFailText: ""
    property real lastGoodAt: 0
    function snapFail(msg) {
        win.snapFailed = true;
        win.snapFailText = msg && String(msg).length ? String(msg) : qsTr("The reading helper did not answer.");
    }
    // Retry restarts even a hung helper (kick supersedes it; the superseded
    // run's end is ignored, as Weather ignores its SIGTERM).
    function retryRead() {
        win.snapPending = false;
        win.kick(snap);
        win.kickPage();
    }
    // "stopped N s ago" keeps counting while the stale banner shows
    property real staleNow: 0
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: win.visible && win.everLoaded && win.snapFailed
        onTriggered: win.staleNow = Date.now()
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
        var hm = Qt.formatTime(d, Prefs.timeFmt);   // follows the 12/24-hour setting (m-43)
        if (d.toDateString() === now.toDateString())
            return hm;
        return (d.getMonth() + 1) + "/" + d.getDate() + " " + hm;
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
    // ── craft v2 (t0080): how warm, and how high ──────────────────────
    // One word for the machine's temperature, from the hottest thing that reports one, against the person's own alert limit
    // (Settings, temperature alert): HOT at the limit, WARM from 75 °C (ten under the limit when that is lower), COOL below.
    // On the way down it has to fall three degrees under a line before the word goes back, so it never flickers on it.
    // -1 = nothing here reports a temperature, and then nothing is said.
    property int heat: -1
    readonly property string heatWord: win.heat < 0 ? "" : [qsTr("COOL"), qsTr("WARM"), qsTr("HOT")][win.heat]
    readonly property var hottestNow: {
        var best = win.hottest && win.hasNum(win.hottest.c) ? { name: String(win.hottest.name || ""), c: Number(win.hottest.c) } : null;
        if (win.hasNum(win.cpuTempC) && (!best || win.cpuTempC > best.c)) best = { name: qsTr("CPU"), c: win.cpuTempC };
        for (var i = 0; i < win.gpus.length; i++)
            if (win.hasNum(win.gpus[i].tempC) && (!best || Number(win.gpus[i].tempC) > best.c)) best = { name: qsTr("GPU"), c: Number(win.gpus[i].tempC) };
        return best;
    }
    function heatBand(c, limit, was) {
        if (!win.hasNum(c)) return -1;
        var t = Number(c), warm = Math.min(75, limit - 10);
        if (t >= limit || (was === 2 && t > limit - 3)) return 2;
        if (t >= warm || (was >= 1 && t > warm - 3)) return 1;
        return 0;
    }
    function judgeHeat() { win.heat = win.heatBand(win.hottestNow ? win.hottestNow.c : null, win.tempAlert, win.heat); }
    onHistRevChanged: win.judgeHeat()
    onTempAlertChanged: win.judgeHeat()
    // the highest and the mean of one series over the range on show. A sample with no reading (a sleeping GPU, a gap) is left
    // out, never counted as nothing; null until something was read.
    function spanOf(key) {          // `key` may be a list: then it is of those readings added together
        var T = win.hist.t, ks = typeof key === "string" ? [key] : key, from = win.histNow - win.rangeSecs * 1000, hi = null, sum = 0, n = 0, k, a, v;
        for (var i = T.length - 1; i >= 0 && T[i] >= from; i--) {
            v = null;
            for (k = 0; k < ks.length; k++) {
                a = win.hist[ks[k]];
                if (a && a[i] !== null && a[i] !== undefined) v = (v === null ? 0 : v) + a[i];
            }
            if (v === null) continue;
            hi = hi === null ? v : Math.max(hi, v);
            sum += v; n++;
        }
        return n ? { peak: hi, avg: sum / n, n: n } : null;
    }
    // "peak 92 · avg 41%": the unit is said once, a card is narrow. One sample has no peak yet: `other` stands there until there are two
    function spanText(key, unit, other) {
        var _r = win.histRev, x = win.spanOf(key);
        return x && x.n > 1 ? qsTr("peak %1").arg(x.peak.toFixed(0)) + " · " + qsTr("avg %1").arg(x.avg.toFixed(0) + unit) : other;
    }
    // the graphics memory on show is that of the card with the most memory of its own
    readonly property var vramGpu: {
        var best = null;
        for (var i = 0; i < win.gpus.length; i++) {
            var g = win.gpus[i];
            if (win.hasNum(g.memTotalMb) && Number(g.memTotalMb) > 0 && (!best || Number(g.memTotalMb) > Number(best.memTotalMb))) best = g;
        }
        return best;
    }
    readonly property var vramPct: win.vramGpu && win.hasNum(win.vramGpu.memUsedMb) ? 100 * Number(win.vramGpu.memUsedMb) / Number(win.vramGpu.memTotalMb) : null
    readonly property bool gpuAsleep: win.gpus.length > 0 && win.gpus.every(function (g) { return g.asleep === true; })
    readonly property string fansText: win.fanList.length ? qsTr("fans %1 rpm").arg(win.fanList.filter(function (f) { return f.rpm > 0; }).map(function (f) { return f.rpm; }).join(" · ") || "0") : ""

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
        win._hSet("drive", win.driveBusy);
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
    // notification (while System Monitor is open — it is the thing watching).
    property var alertSince: ({})
    property var alertLog: []
    property var alerts: []
    readonly property bool anyHot: {
        for (var i = 0; i < win.alerts.length; i++)
            if (win.alerts[i].sev === "hot")
                return true;
        return false;
    }
    // T-0218: how serious a reading is, by the alert rules' own limits: 0 not at all, 1 over its limit, 2 far over it. The
    // alerts and every card ask this one function, so a reading never wears two colours at once. (What only runs warm is
    // told by `heat`.)
    function gravity(what, v) {
        if (!win.hasNum(v)) return 0;
        var n = Number(v);
        if (what === "cpu") return n >= win.cpuAlert ? 2 : 0;
        if (what === "temp") return n >= win.tempAlert ? 2 : 0;
        if (what === "mem") return n < win.memAlert ? 0 : n >= 95 ? 2 : 1;
        if (what === "fs") return n < win.diskAlert ? 0 : n >= 97 ? 2 : 1;
        if (what === "swap") return n >= win.swapAlert ? 1 : 0;
        if (what === "bat") return n > win.battAlert ? 0 : n <= 7 ? 2 : 1;
        return 0;
    }
    readonly property var graveInk: [Theme.swaText, win.cWarmGlow, win.cHot]          // the colour a figure takes for each
    // T-0296: how much of the last ten seconds programs were held up by a drive, at most. The kernel's figure (some10) counts
    // every wait it files under I/O, and a terminal that sits on io_uring is filed there too: 90% with every drive asleep. A
    // drive can hold nobody up for longer than it was at work, so the lower of the two is what storage can answer for. The
    // drive's side is the busiest one's mean over the same ten seconds, so one quiet sample does not end a real stall. A
    // drive that hangs moves no bytes but counts as busy throughout. null = one of the two was not read: nothing is claimed.
    function stallNow() {
        if (!win.ioPsi || !win.hasNum(win.ioPsi.some10) || !win.hasNum(win.driveBusy)) return null;
        var T = win.hist.t, a = win.hist.drive || [], from = T[T.length - 1] - 10000, sum = 0, n = 0;
        for (var i = T.length - 1; i >= 0 && T[i] > from; i--)
            if (win.hasNum(a[i])) { sum += a[i]; n++; }
        return Math.min(Number(win.ioPsi.some10), n ? sum / n : win.driveBusy);
    }
    function _conditions() {
        var c = [], i;
        if (win.hasNum(win.cpuPct) && win.cpuPct >= win.cpuAlert)
            c.push({ key: "cpu", label: qsTr("CPU at %1%").arg(win.cpuPct.toFixed(0)), sev: "hot", tab: "CPU" });
        if (win.hasNum(win.memPct) && win.memPct >= win.memAlert)
            c.push({ key: "mem", label: qsTr("Memory at %1%").arg(win.memPct.toFixed(0)), sev: win.gravity("mem", win.memPct) === 2 ? "hot" : "warn", tab: "Memory" });
        if (win.hasNum(win.swapPct) && win.swapPct >= win.swapAlert && win.mem.swapTotalKb > 0)
            c.push({ key: "swap", label: qsTr("Swap at %1%").arg(win.swapPct.toFixed(0)), sev: "warn", tab: "Memory" });
        for (i = 0; i < win.fsList.length; i++) {
            var f = win.fsList[i];
            if (Number(f.pct) >= win.diskAlert)
                c.push({ key: "fs:" + f.mount, label: qsTr("%1 is %2% full").arg(f.mount).arg(Number(f.pct).toFixed(0)), sev: win.gravity("fs", f.pct) === 2 ? "hot" : "warn", tab: "Storage" });
        }
        var stall = win.stallNow();
        if (stall !== null && stall >= 40)
            c.push({ key: "iopsi", label: qsTr("Storage stalls %1%").arg(stall.toFixed(0)), sev: stall >= 60 ? "hot" : "warn", tab: "Storage" });
        if (win.hottest && win.hasNum(win.hottest.c) && Number(win.hottest.c) >= win.tempAlert)
            c.push({ key: "temp", label: qsTr("%1 at %2 °C").arg(win.hottest.name).arg(Number(win.hottest.c).toFixed(0)), sev: "hot", tab: "Thermal" });
        if (win.bat && win.bat.status === "Discharging" && win.hasNum(win.bat.pct) && Number(win.bat.pct) <= win.battAlert)
            c.push({ key: "bat", label: qsTr("Battery at %1%").arg(Number(win.bat.pct).toFixed(0)), sev: win.gravity("bat", win.bat.pct) === 2 ? "hot" : "warn", tab: "Power" });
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
                    log.unshift({ t: t, label: c.label, sev: c.sev, tab: c.tab, kind: "start", key: c.key });      // T-0218 `key`: which rule, so a start finds its clear
                    // "Monitor" is the name a person's per-app notification rule (notify_apps) is saved under: renamed, a mute would be lost
                    if (win.alertNotify)
                        Sys.announce(qsTr("System Monitor: %1").arg(c.label), qsTr("Held for %1 s").arg(win.alertHold), "Monitor", "notification");
                }
            }
        }
        var ks = Object.keys(since);
        for (i = 0; i < ks.length; i++)
            if (!seen[ks[i]]) {
                if (before[ks[i]])
                    log.unshift({ t: t, label: qsTr("%1 — back to normal").arg(before[ks[i]].label), sev: "ok", tab: before[ks[i]].tab, kind: "clear", key: ks[i] });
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
            // T-0185: under the black glass what is in use is the meter's copper, then the two wines
            { key: qsTr("User"), val: Number(s.user) || 0, color: Theme.mxBleed ? Theme.meterCopper : win.cTeal },
            { key: qsTr("System"), val: Number(s.system) || 0, color: Theme.mxBleed ? Theme.wineGraph : win.cPlum },
            { key: qsTr("Nice"), val: Number(s.nice) || 0, color: Theme.mxBleed ? Theme.wineLine : win.cLav },
            { key: qsTr("I/O wait"), val: Number(s.iowait) || 0, color: Theme.mxBleed ? Theme.swaT2 : win.cWarmGlow },
            { key: qsTr("IRQ"), val: (Number(s.irq) || 0) + (Number(s.steal) || 0), color: win.cWarm },
            { key: qsTr("Idle"), val: Math.max(0, Number(s.idle) || 0), color: Theme.mxBleed ? Theme.swaOnyx : Theme.soften(win.accentHair, 0.4) }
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
            { key: qsTr("Programs"), val: app / total * 100, color: Theme.mxBleed ? Theme.meterCopper : win.cTeal, kb: app },
            { key: qsTr("Cache"), val: cache / total * 100, color: Theme.mxBleed ? Theme.wineGraph : win.cPlum, kb: cache },
            { key: qsTr("Buffers"), val: buf / total * 100, color: Theme.mxBleed ? Theme.wineLine : win.cLav, kb: buf },
            { key: qsTr("Free"), val: free / total * 100, color: Theme.mxBleed ? Theme.swaOnyx : Theme.soften(win.accentHair, 0.4), kb: free }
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

    // ── T-0145: a program's own mark ──────────────────────────────────
    // The icon of the app a program belongs to (its desktop entry, by the program's file name, then its short name);
    // "" when it has none: a kernel thread, a service. The mark carries the app's OWN colour wherever the program is
    // shown (AppStage.Mark reads it from the icon). Asked once per name and kept: no file is read, nothing is polled.
    property var markSeen: ({})
    function iconForKey(key) {
        var k = String(key || "");
        if (!k.length) return "";
        if (win.markSeen[k] !== undefined) return win.markSeen[k];
        // the list of apps arrives a moment after the shell starts: until it has, "none" is not an answer to keep
        var ready = DesktopEntries.applications && DesktopEntries.applications.values.length > 0;
        var de = DesktopEntries.heuristicLookup(k);
        var ic = de && de.icon ? String(de.icon) : "";
        if (ready || ic !== "") win.markSeen[k] = ic;
        return ic;
    }
    function procIconOf(name, cmd) {
        var c = String(cmd || "").split(" ")[0];
        c = c.substring(c.lastIndexOf("/") + 1);
        return win.iconForKey(c) || win.iconForKey(name);
    }
    function procIcon(p) { return p ? win.procIconOf(p.name, p.cmd) : ""; }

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
        { id: "name", label: qsTr("Name"), w: 0, min: 120, alignRight: false, tip: qsTr("Program name. In the tree view its children sit under it.") },
        { id: "pid", label: qsTr("PID"), w: 76, alignRight: true, tip: qsTr("Process ID") },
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
        return win.hasNum(w) ? Number(w) : Theme.typePx(c.w);          // T-0218: with the text, or larger text is cut
    }
    // T-0218: HOW WIDE EACH COLUMN OF A TABLE IS NOW, by its id: one answer for its heading and for every cell under it,
    // so they always stand in line. A column with `w` is that wide (widthOf says it), the open ones (`w` 0) have at least
    // their `min` and share what is left; without `widthOf` a width is the column's own, at the text size chosen. In a
    // table too narrow for all of them those named in `leave` step aside, the least telling first, and are then not in
    // the answer; the one the table is sorted by (`keep`) stays. Nothing is switched off: they are back as soon as there
    // is room, and the table's own menu says which ones wait for it. `room` is what the card gives, never the list's own
    // width: the headings hold the list open, and a window made smaller would keep the columns of the larger one.
    function colWidths(cols, room, leave, keep, widthOf) {
        var on = cols.slice(), out = {}, k = 0, need, open, i, wide = widthOf || function (c) { return Theme.typePx(c.w); };
        for (;;) {
            need = 0;
            open = 0;
            for (i = 0; i < on.length; i++) {
                if (on[i].w) need += wide(on[i]);
                else { need += Theme.typePx(on[i].min || 30); open++; }
            }
            if (need <= room || k >= leave.length) break;
            if (leave[k] !== keep) on = on.filter(function (c) { return c.id !== leave[k]; });
            k++;
        }
        var more = Math.floor(Math.max(0, room - need) / Math.max(1, open));
        for (i = 0; i < on.length; i++) out[on[i].id] = on[i].w ? wide(on[i]) : Theme.typePx(on[i].min || 30) + more;
        if (!open && on.length) out[on[0].id] += more;          // every open one has left: the first has their room
        return out;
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
                rows.push({ label: c.label, check: on, hint: on && !smProcesses.procList.wide[c.id] ? qsTr("no room now") : "", action: function () { win.setColOn(c.id, !on); } });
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
        smProcesses.procList.positionViewAtIndex(i, ListView.Contain);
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
        smProcesses.filtField.text = "";
        win.procScope = "all";
        win.selPid = Number(pid);
        Qt.callLater(function () {
            var i = win.selIndex();
            if (i >= 0) smProcesses.procList.positionViewAtIndex(i, ListView.Center);
            smProcesses.procList.forceActiveFocus();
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
        smProcesses.procList.forceActiveFocus();
    }
    Process {
        id: detailProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try {
                    j = JSON.parse(String(this.text));
                } catch (e) { }
                if (j && j.ok && j.pid === win.detailPid) win.detail = j;
                else if (j && j.error === "gone" && win.detailPid) win.detail = { ok: false, pid: win.detailPid, gone: true };
                // a dead helper: the drawer says the details could not be read, instead of
                // wearing "—" / "not readable" / "· 0" as if they had been. An earlier good
                // read of the same process is kept; a superseded run is ignored.
                else if (!j && !detailProc.running && win.detailPid
                         && !(win.detail && win.detail.ok === true && win.detail.pid === win.detailPid))
                    win.detail = { ok: false, pid: win.detailPid, failed: true };
            }
        }
    }

    // ── CPU affinity sheet ────────────────────────────────────────────
    property int affPid: 0
    property var affSel: []
    // T-0246: until the CURRENT affinity has been read, the ticks are a
    // guess, and Apply must not write a guess. `affKnown` says it was read;
    // `affFail` is the sentence the sheet shows when it could not be.
    property bool affKnown: false
    property string affFail: ""
    function openAffinity(pid) {
        win.affPid = pid;
        var d = (win.detail && win.detail.ok === true && win.detail.pid === pid && win.detail.affinity) ? win.detail.affinity : null;
        var a = [];
        for (var i = 0; i < Math.max(1, win.ncpu); i++) a.push(d ? d.indexOf(i) >= 0 : true);
        win.affSel = a;
        win.affKnown = d !== null;
        win.affFail = "";
        affSheet.shown = true;
        affProbe.command = ["python3", win.io(), "detail", String(pid)];
        win.kick(affProbe);
    }
    Process {
        id: affProbe
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try {
                    j = JSON.parse(String(this.text));
                } catch (e) { }
                if (j && j.ok && j.affinity && j.pid === win.affPid) {
                    var a = [];
                    for (var i = 0; i < Math.max(1, win.ncpu); i++) a.push(j.affinity.indexOf(i) >= 0);
                    win.affSel = a;
                    win.affKnown = true;
                    win.affFail = "";
                } else if (!affProbe.running && !win.affKnown)
                    win.affFail = qsTr("The current affinity could not be read.");
            }
        }
    }
    function applyAffinity() {
        if (!win.affKnown) return;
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
    // T-0246: one mechanism for every page helper. `fail` is the helper's
    // name (its failure lands in `readFails`, cleared by its next good
    // answer) or a function for a one-off notice. A dead helper writes
    // nothing: that is a failure too, not merely a warning in the log.
    property var readFails: ({})
    function readBad(name, msg) {
        var m = Object.assign({}, win.readFails);
        m[name] = String(msg);
        win.readFails = m;
    }
    function readOk(name) {
        if (win.readFails[name] === undefined) return;
        var m = Object.assign({}, win.readFails);
        delete m[name];
        win.readFails = m;
    }
    function readFail(name) {
        return win.readFails[name] !== undefined ? String(win.readFails[name]) : "";
    }
    function jsonInto(text, apply, fail) {
        var j = null;
        try {
            j = JSON.parse(String(text));
        } catch (e) { }
        if (j) {
            if (typeof fail === "string") win.readOk(fail);
            apply(j);
            return;
        }
        console.warn("[Sysmon] helper gave no answer" + (typeof fail === "string" ? ": " + fail : ""));
        if (typeof fail === "function") fail();
        else if (typeof fail === "string") win.readBad(fail, qsTr("The helper did not answer."));
    }
    Process {
        id: conProc
        running: false
        command: ["python3", win.io(), "conns"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.connData = j.rows ? j : Object.assign({ rows: [], byPid: {} }, j); }, "conns") }
    }
    Process {
        id: gpuProc
        running: false
        command: ["python3", win.io(), "gpuprocs"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.gpuProcData = j; }, "gpuprocs") }
    }
    Process {
        id: addrProc
        running: false
        command: ["python3", win.io(), "ifaddrs"]
        // a failed read keeps the addresses already shown; it never wipes them
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { if (j.ifaces) win.addrs = j.ifaces; }, "ifaddrs") }
    }
    Process {
        id: svcProc
        running: false
        command: ["python3", win.io(), "services"]
        // an answer without rows (ok:false) must not crash the pages that filter them
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.svc = j.rows ? j : Object.assign({ rows: [] }, j); }, "services") }
    }
    Process {
        id: startProc
        running: false
        command: ["python3", win.io(), "startup"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.startupApps = j.rows ? j : Object.assign({ rows: [] }, j); }, "startup") }
    }
    Process {
        id: sessProc
        running: false
        command: ["python3", win.io(), "session"]
        stdout: StdioCollector { onStreamFinished: win.jsonInto(this.text, function (j) { win.session = j.rows ? j : Object.assign({ rows: [] }, j); }, "session") }
    }
    // Startup toggle: writes a USER override (Hidden=true/false) the way
    // every desktop does; system files are never edited, nothing deleted.
    // which entry's toggle is in flight, and which one failed (SetSwitch pips)
    property string togglePending: ""
    property string toggleFailed: ""
    Process {
        id: toggleProc
        running: false
        property string what: ""
        property string file: ""
        stdout: StdioCollector {
            onStreamFinished: win.jsonInto(this.text, function (j) {
                win.togglePending = "";
                if (!j.ok) win.toggleFailed = toggleProc.file;
                win.say(j.ok ? (j.enabled ? qsTr("%1 will start when you sign in").arg(toggleProc.what)
                                          : qsTr("%1 will no longer start when you sign in").arg(toggleProc.what))
                             : qsTr("Could not change %1 — %2").arg(toggleProc.what).arg(j.error || "?"), "");
                win.kick(startProc);
            }, function () {
                win.togglePending = "";
                win.toggleFailed = toggleProc.file;
                win.say(qsTr("Could not change %1 — the helper did not answer").arg(toggleProc.what), "");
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
        toggleProc.file = row.file;
        win.togglePending = row.file;
        win.toggleFailed = "";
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
            }, function () { win.say(qsTr("The export did not finish."), ""); })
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
            }, function () { win.say(qsTr("The export did not finish."), ""); })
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

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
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
        // test hooks (drive the Processes tab without a pointer). m-19/HF8: the verbs that signal or renice (askAction, answer) answer only with developer_mode on.
        function selectPid(pid: string): string { win.showProcess(Number(pid)); return String(win.selPid); }
        function askAction(kind: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; win.askAction(kind); return ask.shown ? ask.title : "no-sheet"; }
        function sortBy(k: string): string { win.setSort(k); return win.procSort + (win.procDesc ? " desc" : " asc"); }
        function view(v: string): string { win.procView = v; return v; }
        function filter(q: string): string { smProcesses.filtField.text = q; win.procFilter = q; return String(win.shownProcs.length); }
        function procState(): string { var a = []; for (var i = 0; i < Math.min(4, procModel.count); i++) a.push(procModel.get(i).pid + ":" + procModel.get(i).cpu.toFixed(1)); return "n=" + procModel.count + " sel=" + win.selPid + " first=" + a.join(",") + " selProc=" + (win.selProc ? win.selProc.pid : "none"); }
        function answer(id: string): string { if (!SettingsStore.boolValue("developer_mode", false)) return "refused: developer mode is off"; ask.pick(id); return ask.shown ? ask.title : "closed"; }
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
    function focusTable() { smProcesses.procList.forceActiveFocus(); }
    readonly property bool tableFocused: smProcesses.procList.activeFocus
    readonly property bool searchFocused: smProcesses.filtField.editing

    // Harness scripting hook (Run.qml in the pv tree calls it; unused live).
    property real pvHover: -1          // render-only: crosshair at this fraction of each chart
    function pvAct(k, v) {
        if (k === "hover") { win.pvHover = Number(v); return "hover " + v; }
        if (k === "tab") win.tab = v;
        else if (k === "range") SettingsStore.setValue("app_mon_graph_span", Number(v));
        else if (k === "view") win.procView = v;
        else if (k === "scope") win.procScope = v;
        else if (k === "filter") { smProcesses.filtField.text = v; win.procFilter = v; }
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
        onExited: function (code) {
            // a superseded run ends with SIGTERM (15) while the new one already runs: that is not a failure (as Weather, S04-25)
            if (code !== 0 && !(code === 15 && snap.running))
                win.snapFail(qsTr("The reading helper exited with code %1.").arg(code));
            if (win.snapPending) {
                win.snapPending = false;
                win.kick(snap);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try {
                    j = JSON.parse(String(this.text));
                } catch (e) {
                    if (snap.running)
                        return;          // a superseded run was cut short mid-answer: ignore it
                    console.warn("[Sysmon] snapshot parse failed: " + e);
                }
                if (!j || j.ok === false) {
                    win.snapFail(j && j.error ? String(j.error) : qsTr("The reading helper gave no reading."));
                    return;
                }
                win.ingest(j);
                win.snapFailed = false;
                win.snapFailText = "";
                win.lastGoodAt = Date.now();
                if (!win.landed) {
                    win.land();
                    win.kickPage();
                }
            }
        }
    }
    // Watchdog: a snapshot that has hung for ~3 refresh intervals is a
    // failure, not a longer wait. It only marks the state; the next Retry
    // or refresh restarts the helper.
    Timer {
        interval: Math.max(3000, win.pollMs * 3)
        running: win.polling && snap.running
        onTriggered: if (snap.running)
            win.snapFail(qsTr("No answer from the reading helper for %1 s.").arg(Math.round(3 * win.refreshSecs)))
    }

    // ── keyboard ──────────────────────────────────────────────────────
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && !ask.shown; onActivated: { win.tab = "Processes"; Qt.callLater(function () { smProcesses.filtField.focusField(); }); } }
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

    // a card of the Overview. Too short for a line it shows its figures alone (the charts under it draw the same curves).
    component VitalTile: SmTile {
        id: vt
        readonly property Item line: {
            for (var i = 0; i < vt.children.length; i++)
                for (var k = vt.children[i].children, j = 0; k && j < k.length; j++) if (k[j].axis !== undefined) return k[j];
            return null;
        }
        Binding { target: vt.line; property: "visible"; value: vt.height >= 98 }
    }
    // ═════════════════════════════════════════════════════════════════
    RowLayout {
        anchors.fill: parent
        spacing: 0

        // >> left rail: sysmon/SmRail.qml
        SmRail { id: smRail; win: win }
        Item {
            id: stage
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // >> Overview: sysmon/SmOverview.qml
            SmOverview { id: smOverview; win: win }
            // >> Processes: sysmon/SmProcesses.qml
            SmProcesses { id: smProcesses; win: win }
            // >> Cpu: sysmon/SmCpu.qml
            SmCpu { id: smCpu; win: win }
            // >> Memory: sysmon/SmMemory.qml
            SmMemory { id: smMemory; win: win }
            // >> Storage: sysmon/SmStorage.qml
            SmStorage { id: smStorage; win: win }
            // >> Network: sysmon/SmNetwork.qml
            SmNetwork { id: smNetwork; win: win }
            // >> Gpu: sysmon/SmGpu.qml
            SmGpu { id: smGpu; win: win }
            // >> Thermal: sysmon/SmThermal.qml
            SmThermal { id: smThermal; win: win }
            // >> Power: sysmon/SmPower.qml
            SmPower { id: smPower; win: win }
            // >> Startup: sysmon/SmStartup.qml
            SmStartup { id: smStartup; win: win }
            // >> Services: sysmon/SmServices.qml
            SmServices { id: smServices; win: win }
            // >> the Overview's first row, richer (t0080). It stands where that page's own row of tiles stood: the row is found by
            // its tiles (each knows its page, `tid`), they step aside and these take it over, on the same SmTile. If the row is
            // ever not found, these stay away and the page keeps its own.
            GridLayout {
                id: vitals
                readonly property var app: win
                readonly property Item row: {
                    for (var i = 0; i < smOverview.children.length; i++) {
                        var k = smOverview.children[i].children;
                        if (k && k.length && k[0].tid !== undefined) return smOverview.children[i];
                    }
                    return null;
                }
                readonly property bool wide: stage.width >= 860
                // T-0218: the warm word stands in the first card's line and is taller than a name; all seven cards take
                // its band, so their lines and their names are level (the first card sat two pixels lower than the rest)
                readonly property int capH: warmPill.visible ? 20 : Theme.lhLabel
                // two rows of cards in a small window: they take what the charts under them can spare
                readonly property int tileH: vitals.wide ? 118 : Math.max(80, Math.min(118, 80 + (stage.height - 520) / 3))
                readonly property bool roomy: !vitals.wide || stage.width >= 1090      // a card has room for "used / all", not only "used"
                // T-0218: a machine with no graphics card has no card for one; the last two then share the second row between them
                readonly property bool gfx: vitals.app.hasGpu || !vitals.app.everLoaded
                readonly property int last: vitals.wide || vitals.gfx ? 1 : 2
                parent: vitals.row ? vitals.row : stage
                visible: vitals.row !== null
                Component.onCompleted: {
                    if (!vitals.row) return;
                    for (var i = 0; i < vitals.row.children.length; i++) if (vitals.row.children[i].tid !== undefined) vitals.row.children[i].visible = false;
                }
                Layout.fillWidth: true
                columns: vitals.wide ? 7 : 4
                columnSpacing: Theme.s3
                rowSpacing: Theme.s3
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    id: warmth
                    Layout.preferredWidth: vitals.wide ? 1.6 : 2
                    Layout.columnSpan: vitals.wide ? 1 : 2
                    implicitHeight: vitals.tileH
                    kicker: qsTr("THERMAL")
                    value: vitals.app.hottestNow ? Number(vitals.app.hottestNow.c).toFixed(0) : "—"
                    unit: vitals.app.hottestNow ? ["°C", vitals.app.spanText("hot", "°", "")].filter(function (x) { return x.length; }).join(" · ") : ""
                    // an alert that is running says so here; otherwise how far it is from the limit, what is the hottest, and the fans
                    sub: vitals.app.alerts.length ? vitals.app.alerts.map(function (a) { return a.label; }).join(" · ")
                         : [vitals.app.hottestNow ? vitals.app.hottestNow.c < vitals.app.tempAlert ? qsTr("%1° under the limit").arg(Math.round(vitals.app.tempAlert - vitals.app.hottestNow.c)) : qsTr("over the limit of %1°").arg(vitals.app.tempAlert) : "",
                            vitals.app.hottestNow ? vitals.app.hottestNow.name : "", vitals.app.fansText].filter(function (x) { return x.length; }).join(" · ") || qsTr("no reading")
                    tid: "Thermal"
                    level: Math.max(0, vitals.app.heat)
                    series: [{ key: "hot", color: vitals.app.cTeal, label: qsTr("Hottest") }]
                    fmt: function (v) { return Math.round(v) + " °C"; }
                    // T-0215: under the black glass the word stands in the card's frame line, as a state does on the Board
                    frameGap: warmPill.visible ? warmPill.width : 0
                    SmHeatPill { id: warmPill; win: vitals.app; anchors.right: parent.right; anchors.top: parent.top
                        anchors.rightMargin: Theme.mxBleed ? warmth.frame.lead : Theme.s3; anchors.topMargin: Theme.mxBleed ? 0 : Theme.s3 }
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    kicker: qsTr("CPU")
                    value: vitals.app.hasNum(vitals.app.cpuPct) ? vitals.app.cpuPct.toFixed(0) : "—"
                    unit: "%" + (vitals.app.hasNum(vitals.app.avgFreq) ? " · " + (vitals.app.avgFreq / 1000).toFixed(2) + " GHz" : "")
                    sub: vitals.app.spanText("cpu", "%", vitals.app.ncpu ? qsTr("%1 threads").arg(vitals.app.ncpu) : "—")
                    tid: "CPU"
                    level: vitals.app.gravity("cpu", vitals.app.cpuPct)
                    series: [{ key: "cpu", color: vitals.app.cTeal, label: qsTr("CPU") }]
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    visible: vitals.gfx
                    kicker: qsTr("GPU")
                    value: vitals.app.hasNum(vitals.app.gpuUtil) ? vitals.app.gpuUtil.toFixed(0) : "—"
                    unit: vitals.app.gpuAsleep ? qsTr("asleep") : [vitals.app.hasNum(vitals.app.gpuUtil) ? "%" : ""].concat(vitals.app.gpus.map(function (g) { return g.vendor === "nvidia" ? "NVIDIA" : g.vendor === "intel" ? "Intel" : "AMD"; })).filter(function (x) { return x.length; }).join(" · ")
                    sub: vitals.app.spanText("gpu", "%", !vitals.app.hasGpu ? qsTr("no GPU counter") : vitals.app.gpuAsleep ? "" : qsTr("gathering…"))
                    tid: "GPU"
                    series: vitals.app.gpus.map(function (g, i) { return { key: "gu:" + vitals.app.gid(g), color: i === 0 ? vitals.app.cLav : vitals.app.cTeal, label: g.vendor }; })
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    visible: vitals.app.hasGpu
                    kicker: qsTr("VRAM")
                    value: vitals.app.hasNum(vitals.app.vramPct) ? vitals.app.vramPct.toFixed(0) : "—"
                    unit: vitals.app.hasNum(vitals.app.vramPct) ? "% · " + (vitals.app.vramGpu.memUsedMb / 1024).toFixed(1) + (vitals.roomy ? " / " + (vitals.app.vramGpu.memTotalMb / 1024).toFixed(0) : "") + " GiB" : vitals.app.gpuAsleep ? qsTr("asleep") : ""
                    sub: vitals.app.vramGpu ? vitals.app.spanText("gm:" + vitals.app.gid(vitals.app.vramGpu), "%", qsTr("gathering…")) : vitals.app.gpuAsleep ? "" : "—"
                    tid: "GPU"
                    level: vitals.app.hasNum(vitals.app.vramPct) && vitals.app.vramPct >= 95 ? 1 : 0
                    series: vitals.app.vramGpu ? [{ key: "gm:" + vitals.app.gid(vitals.app.vramGpu), color: vitals.app.cLav, label: qsTr("VRAM") }] : []
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    kicker: qsTr("MEMORY")
                    value: vitals.app.hasNum(vitals.app.memPct) ? vitals.app.memPct.toFixed(0) : "—"
                    unit: "%" + (vitals.app.mem.available ? " · " + vitals.app.gib(vitals.app.mem.usedKb) + (vitals.roomy ? " / " + (Number(vitals.app.mem.totalKb) / 1048576).toFixed(0) : "") + " GiB" : "")
                    sub: vitals.app.spanText("mem", "%", qsTr("gathering…"))
                    tid: "Memory"
                    level: vitals.app.gravity("mem", vitals.app.memPct)
                    series: [{ key: "mem", color: vitals.app.cPlum, label: qsTr("Memory") }]
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    Layout.columnSpan: vitals.last
                    kicker: qsTr("DISK")
                    value: vitals.app.hasNum(vitals.app.driveBusy) ? vitals.app.driveBusy.toFixed(0) : "—"
                    unit: vitals.app.hasNum(vitals.app.driveBusy) ? qsTr("% busy") : ""
                    sub: qsTr("R %1 · W %2").arg(vitals.app.rateStr(vitals.app.diskR, false)).arg(vitals.app.rateStr(vitals.app.diskW, false))
                    tid: "Storage"
                    series: [{ key: "dr", color: vitals.app.cTeal, label: qsTr("Read") }, { key: "dw", color: vitals.app.cPlum, label: qsTr("Write") }]
                    yMax: 0; floorMax: 1048576
                    fmt: function (v) { return vitals.app.rateStr(v, false); }
                }
                VitalTile { win: vitals.app; frameCapH: vitals.capH
                    implicitHeight: vitals.tileH
                    Layout.columnSpan: vitals.last
                    kicker: qsTr("NETWORK")
                    value: vitals.app.netStr(vitals.app.netRx)
                    sub: qsTr("down · up %1").arg(vitals.app.netStr(vitals.app.netTx))
                    tid: "Network"
                    series: [{ key: "rx", color: vitals.app.cTeal, label: qsTr("Down") }, { key: "tx", color: vitals.app.cPlum, label: qsTr("Up") }]
                    yMax: 0; floorMax: 131072
                    fmt: function (v) { return vitals.app.netStr(v); }
                    emptyText: vitals.app.net.ratesReason ? qsTr("no network counters") : qsTr("gathering…")
                }
            }
            // T-0246: nothing was ever read and the reading fails — the honest face with
            // the reason and Retry, never an eternal "waiting for the first sample".
            SetEmpty {
                visible: !win.everLoaded && win.snapFailed
                anchors.fill: parent
                z: 50
                icon: "warn"
                error: true
                title: qsTr("This machine can't be read")
                text: win.snapFailText
                SetButton { icon: "refresh"; text: qsTr("Retry"); onClicked: win.retryRead() }
            }
            // T-0246: good figures, then the readings stopped — they stay, marked as the
            // last ones, with how long ago they were true.
            Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
                id: staleBar
                visible: win.everLoaded && win.snapFailed
                z: 55
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: Theme.s5
                width: Math.min(parent.width - 40, staleRow.implicitWidth + 28)
                height: 34
                radius: Theme.r2
                color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                border.width: 1
                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(win.cWarmGlow, 0.5)) : Theme.soften(win.cWarmGlow, 0.5)
                readonly property int staleSecs: Math.max(0, Math.round(((win.staleNow > 0 ? win.staleNow : Date.now()) - win.lastGoodAt) / 1000))
                RowLayout {
                    id: staleRow
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s4
                    spacing: Theme.s4
                    StatusPip { mx: Theme.mx; kind: "amber"; pulse: true }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: qsTr("Readings stopped %1 ago. Showing the last ones.").arg(win.agoText(staleBar.staleSecs))
                        color: Theme.swaText
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    SmBtn { mark: qsTr("Retry"); icon: "refresh"; onTapped: win.retryRead() }
                }
            }
            // >> notice strip: sysmon/SmNotice.qml
            SmNotice { id: smNotice; win: win }
        }
    }

    // ── table helpers that the delegates call ─────────────────────────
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
        { id: "desc", label: qsTr("Description"), w: 0, min: 150 },
        { id: "state", label: qsTr("State"), w: 110 },
        { id: "enabled", label: qsTr("At boot"), w: 80 },
        { id: "scope", label: qsTr("Scope"), w: 60 },
        { id: "pid", label: qsTr("PID"), w: 76, alignRight: true },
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
    property alias refAlertSheet: alertSheet
    SmSheet { win: win;
        id: affSheet
        title: qsTr("Processor affinity")
        body: {
            var p = win.findProc(win.affPid);
            return qsTr("Choose which processors %1 may run on. Programs normally run on all of them; limiting one keeps it off cores you want free.").arg(p ? p.name + " (PID " + p.pid + ")" : qsTr("this process"));
        }
        sheetW: 520
        Text {
            visible: win.affFail.length > 0
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: win.affFail
            color: win.cWarmGlow
            wrapMode: Text.WordWrap
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            renderType: Theme.textCrisp
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 5
            rowSpacing: Theme.s2
            columnSpacing: Theme.s2
            Repeater {
                model: win.affSel.length
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; small: true; pressed: rfTap1.pressed; hot: acHov.hovered
                    id: ac
                    required property int index
                    on: !!win.affSel[ac.index]
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: Theme.r1
                    color: ac.on ? Theme.soften(win.cTeal, 0.22) : Theme.soften(Theme.swaTextValue, acHov.hovered ? Theme.aWash : Theme.aFaint)
                    border.width: 1
                    border.color: ac.on ? Theme.soften(win.cTeal, 0.7) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    Text {
                        anchors.centerIn: parent
                        text: (ac.on ? "✓ " : "") + qsTr("CPU %1").arg(ac.index)
                        color: ac.on ? Theme.swaTextValue : FaceKit.instMuted
                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    HoverHandler { id: acHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: { var a = win.affSel.slice(); a[ac.index] = !a[ac.index]; win.affSel = a; } }
                }
            }
        }
        buttons: [
            SmBtn { mark: qsTr("All"); onTapped: win.affSel = win.affSel.map(function () { return true; }) },
            SmBtn { mark: qsTr("Cancel"); onTapped: affSheet.shown = false },
            SmBtn { mark: qsTr("Apply"); primary: true; enabled: win.affKnown; onTapped: win.applyAffinity() }
        ]
    }

    SmSheet { win: win;
        id: alertSheet
        title: qsTr("Alert rules")
        body: qsTr("System Monitor raises an alert when a reading stays past its limit for the hold time. Alerts show on the Overview, in the side rail, and in the log.")
        sheetW: 520
        SmStepper { label: qsTr("Processor busy"); sub: qsTr("total CPU use"); key: "app_mon_cpu_alert"; def: 90; step: 5; lo: 50; hi: 100; unit: "%" }
        SmStepper { label: qsTr("Memory in use"); key: "app_mon_mem_alert"; def: 85; step: 5; lo: 50; hi: 99; unit: "%" }
        SmStepper { label: qsTr("Swap in use"); key: "app_mon_swap_alert"; def: 50; step: 10; lo: 10; hi: 100; unit: "%" }
        SmStepper { label: qsTr("Disk full"); sub: qsTr("any mounted filesystem"); key: "app_mon_disk_alert"; def: 90; step: 1; lo: 50; hi: 99; unit: "%" }
        SmStepper { label: qsTr("Temperature"); sub: qsTr("hottest sensor"); key: "app_mon_temp_alert"; def: 85; step: 5; lo: 50; hi: 105; unit: " °C" }
        SmStepper { label: qsTr("Battery low"); sub: qsTr("while discharging"); key: "app_mon_batt_alert"; def: 15; step: 5; lo: 5; hi: 50; unit: "%" }
        SmStepper { label: qsTr("Hold for"); sub: qsTr("how long it must last before it counts"); key: "app_mon_alert_hold"; def: 10; step: 5; lo: 0; hi: 120; unit: " s" }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text { text: qsTr("Send a desktop notification"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                Text { text: qsTr("while System Monitor is open"); color: FaceKit.instMuted; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp }
            }
            SetSwitch { key: "app_mon_alert_notify"; defaultValue: false }
        }
        buttons: [
            SmBtn { mark: qsTr("Reset"); onTapped: SettingsStore.clearValues(["app_mon_cpu_alert", "app_mon_mem_alert", "app_mon_swap_alert", "app_mon_disk_alert", "app_mon_temp_alert", "app_mon_batt_alert", "app_mon_alert_hold", "app_mon_alert_notify"]) },
            SmBtn { mark: qsTr("Clear log"); onTapped: win.alertLog = [] },
            SmBtn { mark: qsTr("Done"); primary: true; onTapped: alertSheet.shown = false }
        ]
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
