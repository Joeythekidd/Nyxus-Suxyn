pragma ComponentBehavior: Bound
// Nyxus Suxyn — HARDWARE. Full glass instrument. Tabs that exist on THIS
// machine only. Writes go through HardwareCaps.apply then a re-read.
// Magma is the kicker pip, Kill, Delete profile, warn-hot. Tape untouched.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "./appkit"
import "hardware"
import "hardware/HwOwn.js" as Own
import "appkit/CornerArtPlaces.js" as CornerArtPlaces

AppWindow {
    id: win

    titleText: qsTr("Hardware")
    iconName: "nyxus-control"           // the same icon as its Start tile and desktop entry
    accentKey: "computer"               // Theme.appHueIndex knows this app by this name
    subtitleText: win.boardLine
    open: Bus.hardwareOpen
    onDismissed: Bus.hardwareOpen = false
    implicitWidth: 1180
    // hw-hero-1212: the overview opens on the machine (300) where the tile row (112) was.
    // vitals-stage (T-0103): the stage stands over every page, so the window opens 48 taller. 948 is the room a 1080p
    // screen has above the bar; AppWindow fits it to a smaller screen. The stage takes what the Overview under it can
    // spare (94 px here, up to 148 in a taller window, 76 in a short one) and steps aside under 640 px of room.
    implicitHeight: 948
    sizeKey: "hardware-3"               // a size saved for the old layout is not carried over (its file is left as it is)
    minimumSize: Qt.size(860, 560)
    // the planet behind the corner stands where the instruments leave it room (vitalsStage.skyGap); else where its row says
    readonly property var skyRow: CornerArtPlaces.WINDOWS["nyxus-control"]
    sky: vitalsStage.skyShift !== 0 ? Object.assign({}, win.skyRow, { dx: vitalsStage.skyShift }) : win.skyRow

    property string tab: "Overview"
    // ids the tab files in hardware/ reach through win
    property alias refFanMark: fanMark
    property alias refGovMark: govMark
    property alias refEppMark: eppMark
    property alias refPlatMark: platMark
    property alias refBoostMark: boostMark
    property alias refInvSnap: invSnap
    property alias refKiller: killer
    property alias refRgbSet: rgbSet
    property alias refRgbMode: rgbMode
    property alias refRgbList: rgbList
    property alias refProfNew: profNew
    property alias refProfList: profList
    property alias refDevSnap: devSnap
    property alias refDrvSnap: drvSnap
    property alias refSensSnap: sensSnap
    property alias refProcSnap: procSnap
    property string host: ""
    property string boardLine: ""
    property var hot: null
    property var loud: null
    property var temps: []
    property var fans: []
    property var mem: ({})
    property var cpu: ({})
    property var batt: ({})
    property var gpu: ({})
    property var gpus: []
    property var net: []
    property var power: ({})
    property var uptime: ({})
    property var inv: ({})
    property bool invLoaded: false
    property var rgb: ({ backed: false, binary: false, devices: [], n: 0 })
    property var profiles: []
    property var procs: []
    property var boost: null
    property string profile: ""
    property string note: ""
    property int profIdx: 0
    property string editName: ""
    property string editDesc: ""
    property string editGov: ""
    property bool editBoost: true
    property string editFan: "auto"
    property int selPid: 0
    property string procFilter: ""
    property string procSort: "cpu"
    property string rgbName: "Ice"
    property string wantFan: ""
    property string wantGov: ""
    property string wantEpp: ""
    property string wantPlat: ""
    property bool wantBoost: false
    property var writeQ: []
    property bool landed: false

    // ── honesty flags: every read says whether it has EVER answered and whether the LAST try failed, so a page can
    // tell "this machine has none" from "we could not look" (the Weather failKind pattern, one flag pair per read) ──
    property bool snapLoaded: false            // the live snapshot has arrived at least once
    property bool snapFailed: false            // the LAST snapshot run failed (old numbers stay, marked)
    property string snapFailText: ""
    property double lastGoodAt: 0              // ms: when the last good snapshot arrived
    property bool invFailed: false
    property bool devsFailed: false
    property bool drvFailed: false
    property bool sensFailed: false
    property bool procsLoaded: false
    property bool procsFailed: false
    property bool rgbLoaded: false
    property bool rgbFailed: false
    property bool profLoaded: false
    property bool profFailed: false
    property string profError: ""
    // a page may claim what this machine HAS only after the capability probe answered
    readonly property bool capsKnown: HardwareCaps.probed
    function capsUnknownText() {
        if (HardwareCaps.helperMissing)
            return qsTr("The hardware probe is not installed, so what this machine can change is unknown.");
        if (HardwareCaps.lastError.length)
            return qsTr("The hardware probe failed: %1").arg(HardwareCaps.lastError);
        return qsTr("Reading what this machine can change…");
    }
    // what the global search could not look through (HwSearch says it instead of "Nothing matches")
    readonly property var searchGaps: {
        var g = [];
        if (!win.devsLoaded)
            g.push(win.devsFailed ? qsTr("the devices could not be read") : qsTr("the devices are still being read"));
        if (!win.drvLoaded)
            g.push(win.drvFailed ? qsTr("the drivers could not be read") : qsTr("the drivers are still being read"));
        if (!win.sensLoaded)
            g.push(win.sensFailed ? qsTr("the sensors could not be read") : qsTr("the sensors are still being read"));
        if (!win.invLoaded)
            g.push(win.invFailed ? qsTr("the inventory could not be read") : qsTr("the inventory is still being read"));
        return g;
    }

    readonly property color iceHairline: Theme.swaLitLook[4]
    readonly property color iceFocus: Theme.swaRingInk
    readonly property color magma: Theme.swaWeave   // heat / warn accent (copper on the ice look)

    readonly property string tempUnit: SettingsStore.stringValue("app_hw_temp_unit", "Celsius")
    readonly property real warnTemp: SettingsStore.numberValue("app_hw_warn_temp", 85)
    readonly property int pollMs: Math.max(1000, Math.round(SettingsStore.numberValue("app_hw_poll_secs", 2) * 1000))
    readonly property bool fahrenheit: win.tempUnit === "Fahrenheit"
    readonly property bool hasFans: win.fans.length > 0 || (HardwareCaps.probed && HardwareCaps.hasFanReadings)
    readonly property bool hasTemps: win.temps.length > 0 || (HardwareCaps.probed && HardwareCaps.temps.length > 0)
    readonly property bool hasRgb: win.rgb.backed === true
    readonly property bool hasBoost: win.boost === true || win.boost === false
    readonly property bool hasPower: !!(win.power && win.power.backed)
    readonly property bool hotWarn: !!win.hot && win.stepOf("heat", win.hot.c) > 0
    readonly property bool anyPending: fanMark.pending || govMark.pending || boostMark.pending
                                       || platMark.pending || eppMark.pending
    readonly property bool anyFailed: fanMark.failed || govMark.failed || boostMark.failed
                                      || platMark.failed || eppMark.failed

    readonly property var tabs: {
        var t = [{ id: "Overview", label: qsTr("Overview") }];
        t.push({ id: "Devices", label: qsTr("Devices") });
        t.push({ id: "Drivers", label: qsTr("Drivers") });
        t.push({ id: "CPU", label: qsTr("CPU") });
        t.push({ id: "Graphics", label: qsTr("Graphics") });
        t.push({ id: "Memory", label: qsTr("Memory") });
        t.push({ id: "Storage", label: qsTr("Storage") });
        if (win.hasTemps || (win.sens.chips || []).length > 0)
            t.push({ id: "Thermal", label: qsTr("Sensors") });
        if (win.hasFans)
            t.push({ id: "Fans", label: qsTr("Fans") });
        t.push({ id: "Power", label: qsTr("Power") });
        if (win.net && win.net.length > 0)
            t.push({ id: "Network", label: qsTr("Network") });
        t.push({ id: "System", label: qsTr("System") });
        t.push({ id: "Profiles", label: qsTr("Profiles") });
        if (win.hasRgb)
            t.push({ id: "RGB", label: qsTr("RGB") });
        t.push({ id: "Processes", label: qsTr("Processes") });
        return t;
    }

    // Each absence is claimed only after the read that would have found the thing has ANSWERED: a dead probe,
    // a dead snapshot or a dead OpenRGB scan says nothing here (it says so where it is read instead).
    readonly property string noLimit: qsTr("This battery exposes no charge threshold.")
    readonly property var missing: {
        var m = [];
        if (HardwareCaps.probed) {
            if (HardwareCaps.doc && HardwareCaps.doc.tools && HardwareCaps.doc.tools.adminHelper === false)
                m.push(qsTr("The administrator helper for hardware settings is not installed yet, so fan, power-profile and charge-limit changes that need the password will say so and change nothing. It is a one-time install step."));
            if (!win.hasFans)
                m.push(qsTr("No fan tachometers — Fans is hidden."));
            else if (!HardwareCaps.canSetFan)
                m.push(HardwareCaps.pwm.length > 0
                       ? qsTr("PWM is read-only. Firmware owns the fans.")
                       : qsTr("Fans report RPM only. No writable PWM."));
            if (win.snapLoaded && !win.hasTemps)
                m.push(qsTr("No temperature sensors — Thermal is hidden."));
            if (win.snapLoaded && !win.hasPower && !HardwareCaps.hasProfile)
                m.push(qsTr("No power-profiles-daemon and no ACPI platform profile."));
            if (!HardwareCaps.hasChargeLimit)
                m.push(win.noLimit);
        }
        if (win.rgbLoaded && !win.hasRgb)
            m.push(win.rgb.binary
                   ? qsTr("OpenRGB is here but found no devices — RGB is hidden.")
                   : qsTr("OpenRGB is not available — RGB is hidden."));
        if (win.snapLoaded && !win.hasBoost)
            m.push(qsTr("No CPU boost knob on this kernel."));
        return m;
    }

    readonly property var shownProcs: {
        var q = win.procFilter.trim().toLowerCase();
        var src = win.procs || [];
        var out = [];
        for (var i = 0; i < src.length; i++) {
            var p = src[i];
            if (q.length) {
                var hay = (String(p.name) + " " + String(p.pid)).toLowerCase();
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
            if (key === "rss")
                return (b.rss || 0) - (a.rss || 0);
            return (b.cpu || 0) - (a.cpu || 0);
        });
        return out;
    }

    function io() { return Quickshell.shellPath("hardware-io.py"); }  // the running tree, wherever it is installed
    function kick(proc) {
        if (!proc)
            return;
        if (proc.running) {
            if (proc._queued !== undefined)
                proc._queued = true;
            return;
        }
        proc.running = true;
    }
    function finishKick(proc) {
        if (!proc || !proc._queued)
            return;
        proc._queued = false;
        Qt.callLater(function () {
            if (proc && !proc.running)
                proc.running = true;
        });
    }
    function refresh() {
        if (!snap.running)
            win.kick(snap);
        if ((win.tab === "Thermal" || win.tab === "Fans") && !sensSnap.running)
            win.kick(sensSnap);
        if (win.tab === "Processes" && !procSnap.running)
            win.kick(procSnap);
    }
    function land() {
        var want = SettingsStore.stringValue("app_hw_default_tab", "Overview");
        var ok = false;
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === want)
                ok = true;
        win.tab = ok ? want : "Overview";
        win.landed = true;
    }
    function n(v) {
        return (v === null || v === undefined || v === "") ? "—" : v;
    }
    function hasValue(v) {
        return v !== null && v !== undefined && v !== "";
    }
    function gib(b) {
        if (!win.hasValue(b))
            return "—";
        var x = Number(b);
        if (isNaN(x))
            return "—";
        if (x > 0 && x < 107374182)          // under 0.1 GiB: "0.0 GiB" would say there is none
            return win.mib(b);
        return (x / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }
    // the room on a drive: from 1024 GiB on in TiB, with two places
    function room(b) {
        return win.hasValue(b) && Number(b) >= 1023.95 * 1073741824 ? (Number(b) / 1099511627776).toFixed(2) + " TiB" : win.gib(b);
    }
    // how full a volume is, from its own bytes where the rounded share says 0 and something is stored
    function fullOf(m) { return Number(m.pct) === 0 && Number(m.used) > 0 && Number(m.size) > 0 ? 100 * Number(m.used) / Number(m.size) : m.pct; }
    function pctText(p) {                    // the same for a share: a little is not none
        if (!win.hasValue(p) || isNaN(Number(p)))
            return "—";
        return Number(p) > 0 && Number(p) < 1 ? "< 1%" : Math.round(Number(p)) + "%";
    }
    function mib(b) {
        if (!win.hasValue(b))
            return "—";
        var x = Number(b);
        if (isNaN(x))
            return "—";
        if (x > 1024 * 1024 * 1024)
            return (x / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
        if (x > 0 && x < 1048576)
            return Math.max(1, Math.round(x / 1024)) + " KiB";
        return Math.round(x / (1024 * 1024)) + " MiB";
    }
    function tib(b) {
        if (!win.hasValue(b))
            return "—";
        var x = Number(b);
        if (isNaN(x))
            return "—";
        if (x >= 1099511627776)
            return (x / 1099511627776).toFixed(2) + " TiB";
        return (x / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }
    // Decimal throughput — network and disk rates read in the SI units the
    // labels on a router use, so a 1 Gbit link tops out near 125 MB/s not 119.
    function rate(bps, reason) {
        if (!win.hasValue(bps))
            return reason && String(reason).length ? String(reason) : qsTr("not reported");
        var x = Number(bps);
        if (isNaN(x))
            return reason && String(reason).length ? String(reason) : qsTr("not reported");
        if (x >= 1e9)
            return (x / 1e9).toFixed(2) + " GB/s";
        if (x >= 1e6)
            return (x / 1e6).toFixed(1) + " MB/s";
        if (x >= 1e3)
            return (x / 1e3).toFixed(0) + " KB/s";
        return Math.round(x) + " B/s";
    }
    function mhz(v) {
        v = Number(v);
        if (isNaN(v))
            return "—";
        if (v >= 1000)
            return (v / 1000).toFixed(2) + " GHz";
        return Math.round(v) + " MHz";
    }
    function frac(a, b) {
        a = Number(a); b = Number(b);
        if (!b || isNaN(a) || isNaN(b))
            return -1;
        return Math.max(0, Math.min(1, a / b));
    }
    function signalWord(dbm) {
        dbm = Number(dbm);
        if (isNaN(dbm))
            return "—";
        if (dbm >= -50)
            return qsTr("Excellent");
        if (dbm >= -60)
            return qsTr("Good");
        if (dbm >= -70)
            return qsTr("Fair");
        return qsTr("Weak");
    }
    function wifiBand(freq) {
        freq = Number(freq);
        if (isNaN(freq) || freq <= 0)
            return "";
        if (freq >= 5925)
            return "6 GHz";
        if (freq >= 4900)
            return "5 GHz";
        return "2.4 GHz";
    }
    function netKindLabel(k) {
        if (k === "wifi")
            return qsTr("Wi-Fi");
        if (k === "ethernet")
            return qsTr("Ethernet");
        if (k === "vpn")
            return qsTr("VPN / tunnel");
        if (k === "virtual")
            return qsTr("Virtual");
        return qsTr("Interface");
    }
    // The card actually driving the compositor, matched by the vendor tag the
    // inventory pulls from the live OpenGL renderer. Returns "" when we have
    // not read caps yet — the badge then simply does not claim a role.
    function gpuRole(g) {
        if (!win.inv || !win.inv.gpu_caps)
            return "";
        var sv = String(win.inv.gpu_caps.session_vendor || "");
        if (!sv.length || !g)
            return "";
        return (String(g.vendor) === sv) ? qsTr("driving session") : qsTr("offload");
    }
    // GPU VRAM figures arrive already in MiB from both nvidia-smi and the
    // amdgpu /sys nodes, normalised so one formatter serves both cards.
    function vramStr(mib) {
        var x = Number(mib);
        if (isNaN(x))
            return "—";
        if (x >= 1024)
            return (x / 1024).toFixed(1) + " GiB";
        return Math.round(x) + " MiB";
    }
    function usbSpeed(mbps) {
        mbps = Number(mbps);
        if (isNaN(mbps) || mbps <= 0)
            return qsTr("not reported");
        if (mbps >= 20000)
            return "USB 3.2 20G";
        if (mbps >= 10000)
            return "USB 3.1 10G";
        if (mbps >= 5000)
            return "USB 3.0 5G";
        if (mbps >= 480)
            return "USB 2.0";
        return mbps + " Mb/s";
    }
    function linkSpeed(mbps) {
        mbps = Number(mbps);
        if (isNaN(mbps) || mbps <= 0)
            return qsTr("not reported");
        return mbps >= 1000 ? ((mbps / 1000) + " Gb/s") : (mbps + " Mb/s");
    }
    function wifiSignalText(w) {
        if (!w || !win.hasValue(w.signal_dbm))
            return qsTr("not reported");
        return win.signalWord(w.signal_dbm) + " · " + w.signal_dbm + " dBm";
    }
    function wifiLinkText(w, key) {
        if (!w || !win.hasValue(w[key]))
            return qsTr("not reported");
        return w[key] + " Mb/s";
    }
    function displayMode(d) {
        if (!d || !win.hasValue(d.width) || !win.hasValue(d.height))
            return qsTr("not reported");
        var refresh = win.hasValue(d.refresh) ? (" @ " + Number(d.refresh).toFixed(0) + "Hz") : "";
        return d.width + "×" + d.height + refresh;
    }
    function displayDesc(d) {
        if (!d)
            return qsTr("not reported");
        var desc = win.hasValue(d.desc) ? String(d.desc) : qsTr("not reported");
        return desc + (win.hasValue(d.scale) ? ("  ·  ×" + d.scale) : "");
    }
    function mountByTarget(t) {
        var ms = (win.inv && win.inv.storage) ? (win.inv.storage.mounts || []) : [];
        for (var i = 0; i < ms.length; i++)
            if (ms[i].target === t)
                return ms[i];
        return null;
    }
    function cacheStr(c) {
        if (!c)
            return "—";
        // the size of ONE of them, times how many: 256 KiB in eight parts is "32 KiB ×8" (it said "0 MiB ×8")
        var n = Math.max(1, Number(c.instances) || 1), one = Number(c.total) / n;
        if (!(one > 0))
            return "—";
        return (one < 1048576 ? Math.round(one / 1024) + " KiB" : (one / 1048576).toFixed(one % 1048576 ? 1 : 0) + " MiB") + (n > 1 ? " ×" + n : "");
    }
    function toDisplay(c) {
        c = Number(c);
        if (isNaN(c))
            return "—";
        if (win.fahrenheit)
            return Math.round(c * 9 / 5 + 32);
        return (Math.round(c * 10) / 10);
    }
    function degSuffix() {
        return win.fahrenheit ? "°F" : "°C";
    }
    function gridColumns(maxCols, cellWidth, available) {
        var gap = Theme.s4;
        var w = Number(available) || 0;
        if (w <= 0)
            return maxCols;
        return Math.max(1, Math.min(maxCols, Math.floor((w + gap) / (cellWidth + gap))));
    }
    function tempFill(c) {
        c = Number(c);
        if (isNaN(c))
            return 0;
        return Math.max(0, Math.min(1, c / Math.max(win.warnTemp, 1)));
    }
    // First sensor whose name contains any of the given fragments, so a card
    // can name the CPU or GPU package temperature without pretending a reading
    // exists — a miss returns null and the caller shows an em dash, never a 0.
    // the drive's own temperature is the one its maker calls Composite; its other sensors sit on single chips and run hotter
    function driveTemp() { return win.findTemp(["nvme/composite"]) || win.findTemp(["nvme/temp1"]); }
    function findTemp(frags) {
        var ts = win.temps || [];
        for (var i = 0; i < ts.length; i++) {
            var nm = String(ts[i].name).toLowerCase();
            for (var j = 0; j < frags.length; j++)
                if (nm.indexOf(frags[j]) >= 0)
                    return ts[i];
        }
        return null;
    }
    function fanFill(row) {
        if (!row)
            return -1;
        var lo = Number(row.min) || 0;
        var hi = Number(row.max) || 0;
        if (hi <= lo)
            hi = Math.max(Number(row.rpm) || 0, 4500);
        var rpm = Number(row.rpm) || 0;
        return Math.max(0, Math.min(1, (rpm - lo) / Math.max(hi - lo, 1)));
    }
    function smartStatus(s) {
        if (!s)
            return qsTr("not reported");
        if (s.available !== true)
            return s.reason ? String(s.reason) : qsTr("not readable");
        if (s.healthy === true)
            return qsTr("passed");
        if (s.healthy === false)
            return qsTr("FAILED");
        return qsTr("readable; health not reported");
    }
    function smartTone(s) {
        if (!s || s.available !== true)
            return FaceKit.instDim;
        if (s.healthy === false)
            return Theme.swaDangerMi;
        return s.healthy === true ? Theme.swaOkMi : Theme.swaTextValue;
    }
    function smartValue(s, key, suffix) {
        if (!s)
            return qsTr("not reported");
        if (s.available !== true)
            return s.reason ? String(s.reason) : qsTr("not readable");
        var v = s[key];
        if (v === null || v === undefined)
            return qsTr("not reported");
        return String(v) + (suffix || "");
    }
    function powerLabel(mode) {
        var k = String(mode || "").toLowerCase();
        if (k === "power-saver" || k === "power_saver")
            return qsTr("Saver");
        if (k === "balanced")
            return qsTr("Balanced");
        if (k === "performance")
            return qsTr("Performance");
        if (k === "low-power" || k === "low_power")
            return qsTr("Low power");
        if (k === "quiet")
            return qsTr("Quiet");
        return String(mode || "—");
    }
    // A governor in a word that fits a card; the full kernel name rides on the line below.
    function govShort(g) {
        var k = String(g || "");
        return ({ performance: qsTr("Max"), powersave: qsTr("Saver"), schedutil: qsTr("Adaptive"), ondemand: qsTr("On demand"),
                  conservative: qsTr("Gentle"), userspace: qsTr("Manual") })[k] || (k.length ? k : "—");
    }
    function fanLabel(mode) {
        if (mode === "auto")
            return qsTr("Automatic");
        if (mode === "low")
            return qsTr("Low");
        if (mode === "high")
            return qsTr("High");
        if (mode === "max")
            return qsTr("Maximum");
        return String(mode || "—");
    }
    function govInList(g) {
        var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
        for (var i = 0; i < ch.length; i++)
            if (ch[i] === g)
                return true;
        return false;
    }
    function fanModeForPct(pct) {
        pct = Number(pct);
        if (isNaN(pct) || pct < 0)
            return "auto";
        var best = "auto";
        var bestD = 999;
        for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
            var m = HardwareCaps.fanModes[i];
            if (!m || m.value === "auto" || m.duty === undefined || m.duty === null)
                continue;
            var p = Number(m.duty) / 255 * 100;
            var d = Math.abs(p - pct);
            if (d < bestD) {
                bestD = d;
                best = m.value;
            }
        }
        return best;
    }
    function capApply(target, value) {
        var q = win.writeQ.slice();
        q.push({ t: target, v: String(value) });
        win.writeQ = q;
        win.drainCap();
    }
    function drainCap() {
        if (HardwareCaps.busy || win.writeQ.length === 0)
            return;
        var q = win.writeQ.slice();
        var w = q.shift();
        win.writeQ = q;
        HardwareCaps.apply(w.t, w.v);
    }
    function setFan(mode) {
        win.wantFan = mode;
        fanMark.request(true);
        win.capApply("fan", mode);
        win.note = qsTr("Fans → %1").arg(win.fanLabel(mode));
    }
    function setGov(v) {
        win.wantGov = v;
        govMark.request(true);
        win.capApply("governor", v);
        win.note = qsTr("Governor → %1").arg(v);
    }
    function setEpp(v) {
        win.wantEpp = v;
        eppMark.request(true);
        win.capApply("epp", v);
        win.note = qsTr("Energy preference → %1").arg(v);
    }
    function setPlat(v) {
        win.wantPlat = v;
        platMark.request(true);
        win.capApply("platform-profile", v);
        win.note = qsTr("Firmware profile → %1").arg(v);
    }
    function setPower(mode) {
        powerSet.want = mode;
        win.kick(powerSet);
        win.note = qsTr("Power mode → %1").arg(win.powerLabel(mode));
    }
    function setBoost(on) {
        win.wantBoost = on;
        boostMark.request(on);
        boostSet.want = on ? "on" : "off";
        win.kick(boostSet);
        win.note = qsTr("Boost → %1").arg(on ? qsTr("on") : qsTr("off"));
    }
    function applyProfile(p) {
        if (!p)
            return;
        win.note = qsTr("Applying %1…").arg(p.name || qsTr("profile"));
        profAct.command = ["python3", win.io(), "profiles", "apply", String(p.name || "")];
        win.kick(profAct);
        if (HardwareCaps.canSetGovernor && p.governor && win.govInList(p.governor))
            win.setGov(p.governor);
        if (HardwareCaps.canSetEpp && p.epp)
            win.setEpp(p.epp);
        if (HardwareCaps.canSetFan) {
            var fm = p.fan_mode && String(p.fan_mode).length ? String(p.fan_mode) : win.fanModeForPct(p.fan_pwm_pct);
            if (fm)
                win.setFan(fm);
        }
    }
    function loadEditor(idx) {
        if (idx < 0 || idx >= win.profiles.length)
            return;
        win.profIdx = idx;
        var p = win.profiles[idx];
        win.editName = p.name || "";
        win.editDesc = p.description || "";
        win.editGov = p.governor || "";
        win.editBoost = p.boost !== false;
        win.editFan = p.fan_mode && String(p.fan_mode).length ? String(p.fan_mode) : win.fanModeForPct(p.fan_pwm_pct);
        win.editEpp = p.epp || "";
        win.fillEditor();
    }
    function fillEditor() {                          // the fields of the Profiles page, when it is there; it asks once more when it comes
        var pg = win.profilesPage;
        if (!pg)
            return;
        if (pg.editEppChoice)
            pg.editEppChoice.value = win.editEpp;
        if (pg.nameField)
            pg.nameField.text = win.editName;
        if (pg.descField)
            pg.descField.text = win.editDesc;
        if (pg.editGovChoice)
            pg.editGovChoice.value = win.editGov;
        if (pg.editFanChoice)
            pg.editFanChoice.value = win.editFan;
    }
    onProfilesPageChanged: win.fillEditor()
    function saveEditor() {
        if (win.profFailed) {
            // the file is unreadable: a silent no-op Save hid exactly that
            win.note = qsTr("Cannot save: %1").arg(win.profError.length ? win.profError : qsTr("the profiles could not be read."));
            return;
        }
        if (win.profIdx < 0 || win.profIdx >= win.profiles.length)
            return;
        var next = [];
        for (var i = 0; i < win.profiles.length; i++) {
            var row = {};
            var src = win.profiles[i];
            for (var k in src)
                row[k] = src[k];
            if (i === win.profIdx) {
                row.name = win.editName || qsTr("Profile");
                row.description = win.editDesc;
                row.governor = win.editGov;
                row.boost = win.editBoost;
                row.fan_mode = win.editFan;
                row.epp = win.editEpp;
                row.fan_pwm_pct = win.editFan === "max" ? 100 : (win.editFan === "low" ? 50 : (win.editFan === "auto" ? -1 : 50));
            }
            next.push(row);
        }
        profSave.payload = JSON.stringify(next);
        profSave.command = ["python3", win.io(), "profiles", "save", profSave.payload];
        win.kick(profSave);
    }
    readonly property var rgbNames: ["Ice", "Glacier", "Magma", "Red", "Gold", "Green", "Azure", "Violet", "Plum", "White"]

    // PRP-0531 / T-0305: poll only while the window can actually be seen.
    // Minimised (special:minimized), on another desktop, or with every screen off
    // (PowerState.allScreensOff), Qt still reports `open` and `visible` as true —
    // without this gate the 2 s hardware-io.py snapshot and 4 s nyxus-hwcaps watch
    // keep running in the background.
    readonly property bool awayHidden: {
        if (PowerState.allScreensOff)
            return true;
        var w = win.hyprWin;
        if (w && (w.mini === true || w.vis === false))
            return true;
        var h = win.hyprTop;
        if (h && h.workspace) {
            var n = String(h.workspace.name || "");
            if (n.indexOf("special:minimized") === 0)
                return true;
            if (h.workspace.active === false && n.indexOf("special") !== 0)
                return !(w && w.pinned === true);
            return false;
        }
        if (w && !w.pinned && !w.special) {
            var m = WinCtl.monById(w.mon);
            if (m && m.wsId !== w.wsId)
                return true;
        }
        return false;
    }
    readonly property bool live: win.open && win.visible && !win.awayHidden
    onLiveChanged: {
        if (win.live) {
            HardwareCaps.watch();
            win.refresh();
        } else {
            HardwareCaps.unwatch();
        }
    }
    Component.onDestruction: HardwareCaps.unwatch()

    onOpenChanged: {
        if (open) {
            if (win.live) {
                HardwareCaps.watch();
                win.refresh();
            }
            win.kick(invSnap);
            win.kick(rgbList);
            win.kick(profList);
            if (!procSnap.running)
                win.kick(procSnap);
            win.kick(devSnap);
            if (!sensSnap.running)
                win.kick(sensSnap);
        } else {
            win.propsOpen = false;
            HardwareCaps.unwatch();
            win.landed = false;
        }
    }
    onTabsChanged: {
        if (!win.open)
            return;
        if (!win.landed) {
            win.land();
            return;
        }
        var ok = false;
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === win.tab)
                ok = true;
        if (!ok)
            win.tab = "Overview";
    }
    onTabChanged: {
        Qt.callLater(win.railReveal);
        if (win.tab === "Devices" && !win.devsLoaded)
            win.kick(devSnap);
        if (win.tab === "Drivers" && !win.drvLoaded)
            win.kick(drvSnap);
        if (win.tab === "Thermal" || win.tab === "Fans")
            win.kick(sensSnap);
        if (win.tab === "Processes")
            win.kick(procSnap);
        if (win.tab === "Profiles" && win.profiles.length === 0)
            win.kick(profList);
        if (win.tab === "RGB")
            win.kick(rgbList);
    }

    Timer {
        id: pollTimer
        interval: win.pollMs
        running: win.live
        repeat: true
        onTriggered: win.refresh()
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "hardware"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.hardwareOpen = true;
            if (win.live)
                win.refresh();
            return "hardware";
        }
        function dismiss(): string { Bus.hardwareOpen = false; return "hidden"; }
    }

    LiveMark {
        id: fanMark
        actual: HardwareCaps.fanMode === win.wantFan && win.wantFan.length > 0
        want: true
        visible: false
    }
    LiveMark {
        id: govMark
        actual: !!(HardwareCaps.governor && HardwareCaps.governor.value === win.wantGov && win.wantGov.length > 0)
        want: true
        visible: false
    }
    LiveMark {
        id: eppMark
        actual: !!(HardwareCaps.epp && HardwareCaps.epp.value === win.wantEpp && win.wantEpp.length > 0)
        want: true
        visible: false
    }
    LiveMark {
        id: platMark
        actual: !!(HardwareCaps.platformProfile && HardwareCaps.platformProfile.value === win.wantPlat && win.wantPlat.length > 0)
        want: true
        visible: false
    }
    LiveMark {
        id: boostMark
        actual: win.boost === true
        want: win.wantBoost
        visible: false
    }

    Connections {
        target: HardwareCaps
        function onBusyChanged() {
            if (!HardwareCaps.busy)
                win.drainCap();
        }
        // a refused or failed write says WHY on the page, not just "mismatch" in the rail pill
        function onLastErrorChanged() {
            if (HardwareCaps.lastError.length && win.open)
                win.note = HardwareCaps.lastError;
        }
        function onDocChanged() {
            if (win.fansPage && win.fansPage.fanChoice.visible)
                win.fansPage.fanChoice.value = HardwareCaps.fanMode;
            if (win.powerPage && win.powerPage.govChoice.visible)
                win.powerPage.govChoice.value = HardwareCaps.governor ? HardwareCaps.governor.value : "";
            if (win.powerPage && win.powerPage.eppChoice.visible)
                win.powerPage.eppChoice.value = HardwareCaps.epp ? HardwareCaps.epp.value : "";
            if (win.powerPage && win.powerPage.platChoice.visible)
                win.powerPage.platChoice.value = HardwareCaps.platformProfile ? HardwareCaps.platformProfile.value : "";
        }
    }

    Process {
        id: snap
        running: false
        property bool _queued: false
        onRunningChanged: if (!snap.running) win.finishKick(snap)
        command: ["python3", win.io(), "snapshot"]
        // A SUPERSEDED run ends with SIGTERM (15) while the new one is already running — that is not a failure
        // (the Weather S04-25 pattern). Every other bad exit is said, not just logged.
        onExited: function (code) {
            if (code !== 0 && !(code === 15 && snap.running)) {
                win.snapFailed = true;
                win.snapFailText = qsTr("The reader exited with code %1.").arg(code);
                console.warn("[Hardware] snapshot io exited code " + code);
            }
            // the last answer was no good: time goes on in the graphs and their lines stay behind
            if (win.snapFailed)
                win.kept.pass();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j || j.ok === false) {
                        win.snapFailed = true;
                        win.snapFailText = (j && j.error) ? String(j.error) : qsTr("The snapshot could not be read.");
                        return;
                    }
                    win.host = j.host || "";
                    win.hot = j.hot;
                    win.loud = j.loud;
                    win.temps = j.temps || [];
                    win.fans = j.fans || [];
                    win.mem = j.mem || {};
                    win.cpu = j.cpu || {};
                    win.batt = j.batt || {};
                    win.gpu = j.gpu || {};
                    win.gpus = j.gpus || [];
                    win.net = j.net || [];
                    win.power = j.power || {};
                    win.profile = j.profile || "";
                    win.boost = (j.boost === true || j.boost === false) ? j.boost : null;
                    win.uptime = j.uptime || {};
                    win.keepReadings();
                    if (j.rgb_binary === true && !(win.rgb && win.rgb.binary))
                        win.rgb = ({
                            backed: !!(win.rgb && win.rgb.backed),
                            binary: true,
                            devices: (win.rgb && win.rgb.devices) ? win.rgb.devices : [],
                            n: (win.rgb && win.rgb.n) ? win.rgb.n : 0
                        });
                    var m = j.machine || {};
                    var product = String(m.product || "").trim();
                    var vendor = String(m.vendor || "").trim();
                    if (product.length && vendor.length
                            && product.toLowerCase().indexOf(vendor.toLowerCase()) === 0)
                        win.boardLine = product;
                    else
                        win.boardLine = (vendor + " " + product).trim();
                    if (!win.boardLine.length)
                        win.boardLine = win.host;
                    win.snapLoaded = true;
                    win.snapFailed = false;
                    win.snapFailText = "";
                    win.lastGoodAt = Date.now();
                    if (!win.landed)
                        win.land();
                } catch (e) {
                    // an empty stream from a run the new one just superseded is not a failure; anything else is
                    if (!(String(this.text).trim() === "" && snap.running)) {
                        win.snapFailed = true;
                        win.snapFailText = qsTr("The snapshot could not be read.");
                    }
                }
            }
        }
    }
    Process {
        id: procSnap
        running: false
        property bool _queued: false
        onRunningChanged: if (!procSnap.running) win.finishKick(procSnap)
        command: ["python3", win.io(), "procs"]
        stdout: StdioCollector {
            onStreamFinished: {
                // ok:false must not wipe the list to "0 shown": the last good list stays, marked as the last one
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.procs = j.procs || [];
                        win.procsLoaded = true;
                        win.procsFailed = false;
                    } else
                        win.procsFailed = true;
                } catch (e) {
                    if (!(String(this.text).trim() === "" && procSnap.running))
                        win.procsFailed = true;
                }
            }
        }
    }
    // The static half of the picture — firmware, CPU topology, GPU capability
    // strings, storage inventory, PCI/USB, displays. It leans on slow external
    // tools (glxinfo, lspci), so it runs ONCE when the window opens and on an
    // explicit re-scan, never on the live poll.
    Process {
        id: invSnap
        running: false
        property bool _queued: false
        onRunningChanged: if (!invSnap.running) win.finishKick(invSnap)
        command: ["python3", win.io(), "inventory"]
        onExited: function (code) {
            if (code !== 0 && !(code === 15 && invSnap.running)) {
                win.invFail();
                console.warn("[Hardware] inventory io exited code " + code);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.inv = j;
                        win.invLoaded = true;
                        win.invFailed = false;
                    } else
                        win.invFail();
                } catch (e) {
                    if (!(String(this.text).trim() === "" && invSnap.running))
                        win.invFail();
                }
            }
        }
    }
    Process {
        id: killer
        running: false
        property bool _queued: false
        onRunningChanged: if (!killer.running) win.finishKick(killer)
        property int pid: 0
        command: ["python3", win.io(), "kill", String(killer.pid)]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.note = j.ok ? qsTr("SIGTERM → PID %1").arg(killer.pid)
                                    : (j.error || qsTr("Kill did not land."));
                } catch (e) {
                    win.note = qsTr("Kill did not land.");
                }
                win.selPid = 0;
                win.kick(procSnap);
            }
        }
    }
    Process {
        id: rgbList
        running: false
        property bool _queued: false
        onRunningChanged: if (!rgbList.running) win.finishKick(rgbList)
        command: ["python3", win.io(), "rgb", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                // a failed re-read must not take the RGB tab away (win.rgb = a bad answer cleared `backed`,
                // the tab vanished and the user was kicked to Overview): the last good scan stays, marked
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false && j.backed !== undefined) {
                        win.rgb = j;
                        win.rgbLoaded = true;
                        win.rgbFailed = false;
                    } else
                        win.rgbFailed = true;
                } catch (e) {
                    if (!(String(this.text).trim() === "" && rgbList.running))
                        win.rgbFailed = true;
                }
            }
        }
    }
    Process {
        id: rgbSet
        running: false
        property bool _queued: false
        onRunningChanged: if (!rgbSet.running) win.finishKick(rgbSet)
        property string want: "Ice"
        command: ["python3", win.io(), "rgb", "set", rgbSet.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.note = j.ok ? qsTr("RGB → %1").arg(rgbSet.want)
                                    : (j.error || qsTr("RGB did not apply."));
                    // the shown swatch follows the ANSWER, not the tap: a write that did not land marks nothing
                    if (j.ok)
                        win.rgbName = j.name || rgbSet.want;
                    if (j.rgb)
                        win.rgb = j.rgb;
                } catch (e) {
                    win.note = qsTr("RGB did not apply.");
                }
            }
        }
    }
    Process {
        id: rgbMode
        running: false
        property bool _queued: false
        onRunningChanged: if (!rgbMode.running) win.finishKick(rgbMode)
        property string want: "static"
        command: ["python3", win.io(), "rgb", "mode", rgbMode.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.note = j.ok ? qsTr("RGB mode → %1").arg(rgbMode.want)
                                    : (j.error || qsTr("RGB mode did not apply."));
                } catch (e) {
                    win.note = qsTr("RGB mode did not apply.");
                }
            }
        }
    }
    Process {
        id: powerSet
        running: false
        property bool _queued: false
        onRunningChanged: if (!powerSet.running) win.finishKick(powerSet)
        property string want: "balanced"
        command: ["python3", win.io(), "power", "set", powerSet.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.power)
                        win.power = j.power;
                    win.profile = (j.power && j.power.active) ? j.power.active : (j.active || win.profile);
                    win.note = j.ok ? qsTr("Power mode → %1").arg(win.powerLabel(win.profile))
                                    : (j.error || qsTr("Power mode did not apply."));
                    if (!j.ok && win.hasPower === false && HardwareCaps.canSetProfile)
                        win.setPlat(powerSet.want);
                } catch (e) {
                    win.note = qsTr("Power mode did not apply.");
                }
                win.kick(snap);
            }
        }
    }
    Process {
        id: boostSet
        running: false
        property bool _queued: false
        onRunningChanged: if (!boostSet.running) win.finishKick(boostSet)
        property string want: "on"
        command: ["python3", win.io(), "boost", "set", boostSet.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.boost === true || j.boost === false)
                        win.boost = j.boost;
                    if (!j.ok)
                        win.note = j.error || qsTr("Boost did not apply.");
                } catch (e) {
                    win.note = qsTr("Boost did not apply.");
                }
                win.kick(snap);
            }
        }
    }
    Process {
        id: profList
        running: false
        property bool _queued: false
        onRunningChanged: if (!profList.running) win.finishKick(profList)
        command: ["python3", win.io(), "profiles", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                // an unreadable file answers ok:false + error + profiles:[] — the cards must not vanish and the
                // error must not be dropped: the last good list stays, the page says why, Save says why it cannot
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.profiles = j.profiles || [];
                        win.profLoaded = true;
                        win.profFailed = false;
                        win.profError = "";
                        if (win.profIdx >= win.profiles.length)
                            win.profIdx = Math.max(0, win.profiles.length - 1);
                        if (win.profiles.length)
                            win.loadEditor(win.profIdx);
                    } else {
                        win.profFailed = true;
                        win.profError = (j && j.error) ? String(j.error) : qsTr("The profiles could not be read.");
                    }
                } catch (e) {
                    if (!(String(this.text).trim() === "" && profList.running)) {
                        win.profFailed = true;
                        win.profError = qsTr("The profiles could not be read.");
                    }
                }
            }
        }
    }
    Process {
        id: profAct
        running: false
        property bool _queued: false
        onRunningChanged: if (!profAct.running) win.finishKick(profAct)
        command: ["python3", win.io(), "profiles", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    var bits = j.notes || [];
                    win.note = j.ok ? (qsTr("Applied %1").arg(j.applied || "") + (bits.length ? (" · " + bits.join(" · ")) : ""))
                                    : (j.error || qsTr("Profile did not apply."));
                    if (j.boost === true || j.boost === false)
                        win.boost = j.boost;
                } catch (e) {
                    win.note = qsTr("Profile did not apply.");
                }
                win.kick(snap);
            }
        }
    }
    Process {
        id: profNew
        running: false
        property bool _queued: false
        onRunningChanged: if (!profNew.running) win.finishKick(profNew)
        command: ["python3", win.io(), "profiles", "new"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || win.profiles;
                    if (j.index !== undefined)
                        win.loadEditor(j.index);
                    win.note = j.ok ? qsTr("New profile created") : (j.error || qsTr("Save failed."));
                } catch (e) {
                    win.note = qsTr("The profile helper did not answer — nothing was created.");
                }
            }
        }
    }
    Process {
        id: profDel
        running: false
        property bool _queued: false
        onRunningChanged: if (!profDel.running) win.finishKick(profDel)
        property string want: ""
        command: ["python3", win.io(), "profiles", "delete", profDel.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || win.profiles;
                    win.loadEditor(Math.max(0, Math.min(win.profIdx, win.profiles.length - 1)));
                    win.note = j.ok ? qsTr("Deleted: %1").arg(j.deleted || "")
                                    : (j.error || qsTr("Delete did not land."));
                } catch (e) {
                    win.note = qsTr("The profile helper did not answer — nothing was deleted.");
                }
            }
        }
    }
    Process {
        id: profSave
        running: false
        property bool _queued: false
        onRunningChanged: if (!profSave.running) win.finishKick(profSave)
        property string payload: "[]"
        command: ["python3", win.io(), "profiles", "save", "[]"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || win.profiles;
                    if (j.ok && win.selectAfterSave >= 0) {
                        win.loadEditor(Math.min(win.selectAfterSave, win.profiles.length - 1));
                        win.selectAfterSave = -1;
                        win.note = qsTr("Duplicated as %1").arg(win.editName);
                    } else
                        win.note = j.ok ? qsTr("Saved: %1").arg(win.editName) : (j.error || qsTr("Save failed."));
                } catch (e) {
                    win.note = qsTr("Save failed.");
                }
            }
        }
    }

    // ══ DEEP (2026-12-01): every component · its driver · every sensor · search · report ══
    // Device catalogue, drivers and the full sensor sweep come from hardware-io.py
    // (devices / drivers / module NAME / sensors / report). All of it is read-only.
    property var devs: []
    property var memMods: ({})
    property int problems: 0
    property bool devsLoaded: false
    property string devCat: ""            // "" every category · a category id · "problems"
    property string devQuery: ""
    property string devKey: ""            // selected row: "head:<cat>" or a device key
    property var devFold: ({})            // category id -> true while collapsed
    property bool propsOpen: false        // the device Properties sheet
    property var drv: ({ modules: [], builtin: [], kernel: ({}), total_size: 0 })
    property bool drvLoaded: false
    property string drvQuery: ""
    property string drvSort: "name"
    property string drvShow: "loaded"     // loaded · hardware · builtin
    property string drvSel: ""
    property var modInfo: ({})
    property var sens: ({ chips: [], zones: [], cooling: [] })
    property bool sensLoaded: false
    property var sensHist: ({})
    property var sensLo: ({})
    property var sensHi: ({})
    property string sensKind: "all"
    property string sensSel: ""
    property var hist: ({ cpu: [], gpu: [], mem: [], hot: [], disk: [], batt: [] })
    property string query: ""
    readonly property bool searchOn: win.query.trim().length > 0
    readonly property string view: win.searchOn ? "Search" : win.tab
    property int searchSel: 0
    property string lastReport: ""
    readonly property string printerName: (win.inv && win.inv.printer) ? String(win.inv.printer) : ""
    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string exportDir: win.homeDir + "/Downloads"
    readonly property color heat: Theme.swaWeave
    readonly property color heatGlow: Theme.swaWeaveGlow

    // ══ THE VITALS STAGE (T-0103): what the four cards over the pages read ═══════════════════
    // Every figure is one the pages already show (the snapshot, the inventory, the sensors); nothing is measured twice and
    // nothing is made up: a part with no sensor shows its load alone, a reading that has not arrived shows an em dash.
    // Nothing on the stage eases or moves by itself (see VitalCard), so there is nothing to hold still for Reduce motion,
    // the battery saver or a closed window: a reading that changes is drawn once, where it stands.
    readonly property bool stageOn: vitalsStage.visible      // the pages under the stage make room for it
    readonly property var cpuTemp: win.findTemp(win.dieNames)
    // One row per graphics card, and every figure of a row is read from that card's own entry: its name, its load, its
    // temperature and its memory (VER-0246: the card used to pair one card's load with another's name and memory).
    // The card hardware-io names as the headline comes first. A card the kernel has put to sleep is not woken for a
    // reading: it is listed as asleep, with the memory last seen while it was awake. Handed the list and the headline,
    // so the same rule can be run on a machine with two cards, one, or none.
    function gpuDeck(gpus, primary) {
        var out = [];
        for (var i = 0; i < (gpus || []).length; i++) {
            var g = gpus[i];
            if (!g || g.detected === false)
                continue;
            var asleep = g.sleeping === true;
            var mem = (win.hasValue(g.mem_total) && Number(g.mem_total) > 0) ? Number(g.mem_total)
                    : ((win.hasValue(g.mem_total_seen) && Number(g.mem_total_seen) > 0) ? Number(g.mem_total_seen) : -1);
            out.push({
                slot: String(g.slot !== undefined && g.slot !== null ? g.slot : i),
                name: win.shortGpu(g.name).replace(/^GeForce /, "").replace(/ Graphics$/, ""),
                util: (!asleep && win.hasValue(g.util)) ? Number(g.util) : -1,
                temp: (!asleep && win.hasValue(g.temp)) ? Number(g.temp) : -1,
                vram: mem,
                asleep: asleep,
                main: !!primary && primary.detected !== false && primary.slot !== undefined && primary.slot === g.slot
            });
        }
        out.sort(function (x, y) { return (y.main ? 1 : 0) - (x.main ? 1 : 0); });
        return out;
    }
    readonly property var gpuRows: win.gpuDeck(win.gpus.map(function (g) { return Object.assign({}, g, { name: win.gpuTitle(g) }); }), win.gpu)
    // What a card is called. The kernel may only know the chip's code name ("HawkPoint1"). Then the
    // processor's own word for its graphics is used, else the name the card's driver gives, both only where there is no
    // doubt whose it is (one card of that maker, one answer from that maker), else the name in brackets of the PCI list;
    // with none of them the code name stays: nothing is guessed.
    function gpuNameAt(slot) {
        for (var i = 0; i < win.gpuRows.length; i++)
            if (win.gpuRows[i].slot === String(slot))
                return win.gpuRows[i].name;
        return "";
    }
    // Memory chips are drawn beside a chip only where it surely has its own: never for one built into the processor, whose
    // memory is a piece of the computer's. A Radeon says it by its series (RX, Pro, VII); where nothing tells, none are drawn.
    function gpuOwnMemory(g) {
        if (!g || !g.mem_total)
            return false;
        var maker = String(g.vendor || "").toLowerCase();
        return maker === "nvidia" || maker === "amd" && /\bRX\b|\bPro\b|\bVII\b/.test(String(g.name)) || maker === "intel" && /\bArc\b.*\b[AB]\d{3}\b/.test(String(g.name));
    }
    function gpuTitle(g) {
        var own = win.shortGpu(g && g.name), maker = String(g && g.vendor || "").toLowerCase();
        if (/\b(GeForce|RTX|GTX|Quadro|Radeon|Iris|Arc|UHD|HD Graphics)\b/.test(own))
            return own;
        var alone = win.gpus.filter(function (o) { return String(o.vendor).toLowerCase() === maker; }).length === 1;
        // a processor with graphics of its own says so in its name: "AMD Ryzen 7 260 w/ Radeon 780M"
        var built = maker === "amd" && alone ? /\bw(?:ith|\/)\s*(Radeon.*?)(?:\s+Graphics)?\s*$/i.exec(String(win.inv.cpu && win.inv.cpu.model || "")) : null;
        if (built)
            return built[1];
        var mark = maker === "amd" ? /radeon|\bamd\b/i : maker === "intel" ? /intel/i : maker === "nvidia" ? /nvidia/i : null;
        var said = ((win.inv.gpu_caps && win.inv.gpu_caps.vulkan) || []).filter(function (v) { return mark && mark.test(String(v.name)) && !/llvmpipe/i.test(String(v.name)); });
        if (said.length === 1 && alone)
            return win.shortGpu(said[0].name).replace(/\s*\(.*\)$/, "").replace(/ Graphics$/, "");
        var d = win.gpuDevice(g), listed = d ? /\[([^\]]+)\]/.exec(String(d.name)) : null;
        return listed ? listed[1].replace(/ Graphics$/, "") : own;
    }
    readonly property var gpuHead: win.gpuRows.length ? win.gpuRows[0] : null
    // how one card stands: by its own temperature. A card without a sensor stands white: full load alone is no fault
    function gpuPosture(row) {
        return win.postureOf("heat", row && row.temp >= 0 ? row.temp : null);
    }
    // the lanes of the Graphics card when the machine has more than one: each lane is one card, in words ready to print
    readonly property var gpuLanes: {
        var out = [];
        for (var i = 0; i < win.gpuRows.length; i++) {
            var r = win.gpuRows[i];
            out.push({
                name: r.name,
                frac: r.asleep ? 0 : (r.util >= 0 ? r.util / 100 : -1),
                load: r.asleep ? "0 %" : (r.util >= 0 ? r.util.toFixed(0) + " %" : "—"),
                // the page's own rule for a temperature (toDisplay), fed the reading as it came: rounding the Celsius
                // first and converting after turned 100.4 °C into 212 °F where every other place says 213
                temp: r.asleep ? qsTr("asleep") : (r.temp >= 0 ? win.tempText(r.temp) : ""),
                vram: r.vram > 0 ? win.vramStr(r.vram) : "",
                posture: win.gpuPosture(r)
            });
        }
        return out;
    }
    readonly property var rootMount: win.mountByTarget("/")
    // HOW A READING STANDS: THE ONE RULE (T-0246, "white until the limit"), in the look's own three lights. White below its
    // limit, amber at the limit, red clearly above it. The rings and their lights, the pages, the rail and Health all ask
    // here, so no two places can disagree about one figure.
    //   "heat"   °C: the limit is the one set in Settings (Warn above), red from 10 °C over it
    //   "fill"   % of a memory or a volume: 90, red from 95
    // Load is not asked: a processor at 100 % does its work. A reading that was not given is no fault either.
    function postureOf(kind, v, asStep) {
        var limit = kind === "heat" ? Number(win.warnTemp) : 90, red = kind === "heat" ? limit + 10 : 95;
        var at = !win.hasValue(v) ? 0 : (Number(v) >= red ? 2 : (Number(v) >= limit ? 1 : 0));
        if (asStep)
            return at;
        return at === 2 ? Theme.swaDangerMi : (at === 1 ? Theme.swaWarnMi : Theme.swaOkMi);
    }
    function stepOf(kind, v) { return win.postureOf(kind, v, true); }                       // 0 white, 1 amber, 2 red
    function toneOf(kind, v) { return win.stepOf(kind, v) > 0 ? win.postureOf(kind, v) : Theme.swaText; }          // the same for a figure in a page
    function tempText(c) { return win.hasValue(c) ? (win.toDisplay(c) + win.degSuffix()) : ""; }
    // the micro-badges: what the part IS, in two or three words
    readonly property var cpuBadges: {
        var c = win.inv.cpu || {}, b = [];
        if (win.hasValue(c.cores) && win.hasValue(c.threads))
            b.push(c.cores + "C/" + c.threads + "T");
        if (win.cpu.freq && win.hasValue(win.cpu.freq.avg))
            b.push(win.mhz(win.cpu.freq.avg));
        return b;
    }
    // one card's own name and memory. The name is the machine's word for the card and can be long (a workstation card's
    // runs past fifty letters), so it is not a badge, which is shown whole or not at all: it is a line of its own that may
    // end in an ellipsis and is never left out. With no card listed there is no figure to pair a name with, so the
    // adapter the inventory names (when it names exactly one) may stand alone.
    readonly property string gpuName: {
        var h = win.gpuHead;
        if (h)
            return h.name;
        return win.displays.length === 1 ? win.shortGpu(win.displays[0].name).replace(/^GeForce /, "") : "";
    }
    readonly property var gpuBadges: {
        var h = win.gpuHead;
        return (h && h.vram > 0) ? [win.vramStr(h.vram)] : [];
    }
    readonly property var memBadges: {
        var mm = (win.memMods && win.memMods.modules) ? win.memMods.modules : [], b = [], used = [], kind = "";
        for (var i = 0; i < mm.length; i++)
            if (mm[i].size) {
                used.push(mm[i]);
                if (!kind.length && mm[i].type)
                    kind = String(mm[i].type) + (mm[i].configured_speed || mm[i].speed ? "-" + (mm[i].configured_speed || mm[i].speed) : "");
            }
        if (win.mem.total)
            b.push(win.gib(win.mem.total));
        if (kind.length)
            b.push(kind);
        if (used.length > 1)
            b.push(win.memSizes(used) + " GB");
        return b;
    }
    readonly property var diskBadges: {
        var ds = (win.inv && win.inv.storage) ? (win.inv.storage.disks || []) : [], b = [];
        for (var i = 0; i < ds.length && b.length < 2; i++)
            b.push((ds[i].size >= 1e12 ? (ds[i].size / 1e12).toFixed(1) + " TB" : Math.round(ds[i].size / 1e9) + " GB")
                   + (ds[i].tran ? " " + String(ds[i].tran).toUpperCase() : ""));
        if (win.rootMount && win.rootMount.fstype)
            b.push(String(win.rootMount.fstype));
        return b;
    }
    readonly property var kern: (win.inv && win.inv.kernel) ? win.inv.kernel : (win.drv.kernel || ({}))

    // THE THINGS' OWN COLOURS (the owner, Dec 23: "certain things have its own color"). A kind of device IS something,
    // so it carries a colour of its own: in its small mark and in that mark's soft light in the glass, the same on every
    // page. Which family of the finished icon set each kind takes is said in the table below (`own`); the colours
    // themselves are written once, in hardware/HwOwn.js. A kind the table does not know keeps the page's plain mark.
    function ownMark(catId) { var t = Own.tone(win.catOf(catId).own || ""); return t ? t.mark : FaceKit.instAcc; }
    function ownLight(catId) { var t = Own.tone(win.catOf(catId).own || ""); return t ? t.mark : Theme.mbA(0); }
    readonly property var cats: [
        { id: "cpu", label: qsTr("Processors"), icon: "chip", own: "violet" },
        { id: "display", label: qsTr("Display adapters"), icon: "display", own: "violet" },
        { id: "monitor", label: qsTr("Monitors"), icon: "win", own: "violet" },
        { id: "audio", label: qsTr("Sound"), icon: "sound", own: "rose" },
        { id: "net", label: qsTr("Network adapters"), icon: "net", own: "blue" },
        { id: "storage", label: qsTr("Storage"), icon: "disk", own: "violet" },
        { id: "usb", label: qsTr("USB"), icon: "usb", own: "blue" },
        { id: "input", label: qsTr("Input devices"), icon: "kb", own: "violet" },
        { id: "camera", label: qsTr("Cameras"), icon: "cam", own: "violet" },
        { id: "bluetooth", label: qsTr("Bluetooth"), icon: "bt", own: "blue" },
        { id: "power", label: qsTr("Batteries & power"), icon: "battery", own: "green" },
        { id: "memory", label: qsTr("Memory modules"), icon: "layers", own: "violet" },
        { id: "sensors", label: qsTr("Sensor chips"), icon: "temp", own: "violet" },
        { id: "firmware", label: qsTr("Firmware & security"), icon: "shield", own: "green" },
        { id: "system", label: qsTr("System devices"), icon: "gear", own: "violet" }
    ]
    // ── friendly names: what a person calls a sensor, the raw id stays in the sub-line / tooltip / copy ──
    readonly property var chipNames: ({ acpitz: qsTr("Chassis (ACPI)"), coretemp: qsTr("CPU"), k10temp: qsTr("CPU"), zenpower: qsTr("CPU"),
        drivetemp: qsTr("Drive"), spd5118: qsTr("Memory module"), jc42: qsTr("Memory module"), ADP1: qsTr("AC adapter"), AC: qsTr("AC adapter"),
        msi_wmi_platform: qsTr("MSI firmware (WMI)"), "msi-ec": qsTr("Embedded controller"), amdgpu: qsTr("Graphics (AMD)"),
        nouveau: qsTr("Graphics (NVIDIA)"), i915: qsTr("Graphics (Intel)"), thinkpad: qsTr("ThinkPad firmware"), dell_smm: qsTr("Dell firmware"),
        asus: qsTr("ASUS firmware"), x86_pkg_temp: qsTr("CPU package") })
    function chipName(chip) {
        var c = String(chip || "");
        if (win.chipNames[c])
            return win.chipNames[c];
        if (/^(r8169|r8125|e1000|igc|igb|enp|eth|atlantic)/.test(c)) return qsTr("Ethernet adapter");
        if (/^(iwlwifi|mt7|ath|rtw|brcm)/.test(c)) return qsTr("Wi-Fi adapter");
        if (/^BAT/.test(c)) return qsTr("Battery");
        if (/^nvme/.test(c)) return qsTr("SSD (NVMe)");
        if (/^ucsi/.test(c)) return qsTr("USB-C port");
        if (/^pch_/.test(c)) return qsTr("Chipset");
        return c.replace(/_/g, " ");
    }
    function zoneName(t) {
        var z = String(t || "");
        var m = ({ acpitz: qsTr("Chassis (ACPI)"), x86_pkg_temp: qsTr("CPU package"), "INT3400 Thermal": qsTr("Intel platform thermal"),
                   TCPU: qsTr("CPU (platform)"), TCPU_PCI: qsTr("CPU (PCI)"), B0D4: qsTr("CPU (platform)"), iwlwifi_1: qsTr("Wi-Fi adapter"),
                   TMEM: qsTr("Memory"), TSKN: qsTr("Skin"), TAMB: qsTr("Ambient"), TPWR: qsTr("Power supply"), TVGA: qsTr("Graphics") })[z];
        if (m) return m;
        var sen = z.match(/^SEN(\d+)$/);
        if (sen) return qsTr("Board sensor %1").arg(sen[1]);
        return z;
    }
    function chanLabel(lab) {
        var l = String(lab || "");
        if (/^temp\d+(_input)?$/i.test(l) || /^Temperature \d+$/.test(l)) return qsTr("Temperature");
        if (/^Package id \d+$/.test(l)) return qsTr("Package");
        if (l === "Composite") return qsTr("Drive (composite)");
        if (/^Sensor \d+$/.test(l)) return qsTr("Controller sensor %1").arg(l.replace(/^Sensor /, ""));
        if (/^in\d+$|^Voltage \d+$/.test(l)) return qsTr("Voltage");
        if (/^curr\d+$|^Current \d+$/.test(l)) return qsTr("Current");
        return l;
    }
    function sensorName(full) {   // "chip/label" (snapshot) -> "Chassis (ACPI)", "CPU core 16", "SSD (NVMe)"
        var t = String(full || ""), i = t.indexOf("/");
        var chip = i < 0 ? t : t.slice(0, i), lab = i < 0 ? "" : t.slice(i + 1);
        if (/^Core \d+/.test(lab)) return qsTr("CPU core %1").arg(lab.replace(/^Core /, ""));
        if (/^Package id/.test(lab)) return qsTr("CPU package");
        var ln = win.chanLabel(lab);
        if (!ln.length || ln === qsTr("Temperature") || /_input$/.test(lab)) return win.chipName(chip);
        return win.chipName(chip) + " · " + ln;
    }

    // ── fans: the REAL fans first; firmware readings that cannot be true, and dead channels, demoted ──
    property bool fanShowAll: false
    readonly property var ecState: (win.sens && win.sens.ec) ? win.sens.ec : null
    readonly property var ecFans: {
        var o = [], chips = win.sens.chips || [];
        for (var c = 0; c < chips.length; c++)
            if (chips[c].chip === "msi-ec")
                for (var k = 0; k < chips[c].channels.length; k++) {
                    var ch = chips[c].channels[k];
                    if (ch.kind === "pwm")
                        o.push({ id: ch.id, name: String(ch.label).replace(/ fan speed$/, qsTr(" fan")), pct: ch.value, rpm: null, src: qsTr("embedded controller") });
                }
        return o;
    }
    readonly property var hwFans: {
        var o = [], chips = win.sens.chips || [], ec = win.ecFans.length > 0;
        for (var c = 0; c < chips.length; c++)
            for (var k = 0; k < chips[c].channels.length; k++) {
                var ch = chips[c].channels[k];
                if (ch.kind !== "fan")
                    continue;
                var hi = win.sensHi[ch.id];
                var dead = Number(ch.value) === 0 && (hi === undefined || Number(hi) === 0);
                var bogus = !dead && Number(ch.value) > 12000;   // no laptop fan spins this fast: a broken reading
                o.push({ id: ch.id, chip: chips[c].chip, label: ch.label, rpm: ch.value, dead: dead, bogus: bogus });
            }
        return o;
    }
    readonly property var mainFans: {
        if (win.ecFans.length)
            return win.ecFans;
        var o = [];
        for (var i = 0; i < win.hwFans.length; i++) {
            var f = win.hwFans[i];
            if (!f.dead && !f.bogus)
                o.push({ id: f.id, key: "fan:" + f.chip + "/" + f.label, name: /^Fan \d+$/.test(f.label) ? f.label : String(f.label).replace(/_/g, " "), pct: null, rpm: f.rpm, src: win.chipName(f.chip) });
        }
        return o;
    }
    readonly property int fanHidden: win.hwFans.filter(function (f) { return f.dead; }).length
    readonly property var tachFans: win.ecFans.length ? win.hwFans.filter(function (f) { return !f.dead && !f.bogus; }) : []

    // ── profiles: what is in use, and whether the editor holds unsaved changes ──
    property string editEpp: ""
    property int selectAfterSave: -1
    readonly property int profInUse: {
        var g = HardwareCaps.governor ? HardwareCaps.governor.value : "";
        for (var i = 0; i < win.profiles.length; i++) {
            var p = win.profiles[i];
            if (p.governor && p.governor === g && (win.boost === null || win.boost === undefined || (p.boost !== false) === win.boost)
                    && (!p.epp || !HardwareCaps.epp || p.epp === HardwareCaps.epp.value))
                return i;
        }
        return -1;
    }
    readonly property bool editDirty: {
        if (win.profIdx < 0 || win.profIdx >= win.profiles.length)
            return false;
        var p = win.profiles[win.profIdx];
        return (p.name || "") !== win.editName || (p.description || "") !== win.editDesc || (p.governor || "") !== win.editGov
               || (p.boost !== false) !== win.editBoost || (p.epp || "") !== win.editEpp
               || (HardwareCaps.canSetFan && (p.fan_mode || "") !== win.editFan);
    }
    function profLine(p) {
        if (!p)
            return "";
        var b = [];
        if (p.governor) b.push(qsTr("%1 governor").arg(p.governor));
        b.push(p.boost !== false ? qsTr("boost on") : qsTr("boost off"));
        if (p.epp) b.push(qsTr("EPP %1").arg(String(p.epp).replace(/_/g, " ")));
        if (HardwareCaps.canSetFan && p.fan_mode) b.push(qsTr("fans %1").arg(win.fanLabel(p.fan_mode).toLowerCase()));
        return b.join(" · ");
    }
    function dupProfile() {
        if (win.profIdx < 0 || win.profIdx >= win.profiles.length)
            return;
        var next = win.profiles.slice();
        var src = win.profiles[win.profIdx], row = {};
        for (var k in src)
            row[k] = src[k];
        row.name = (win.editName || src.name || qsTr("Profile")) + qsTr(" copy");
        row.description = win.editDesc;
        row.governor = win.editGov;
        row.boost = win.editBoost;
        row.epp = win.editEpp;
        next.push(row);
        win.selectAfterSave = next.length - 1;
        profSave.payload = JSON.stringify(next);
        profSave.command = ["python3", win.io(), "profiles", "save", profSave.payload];
        win.kick(profSave);
    }
    function askDeleteProfile(i) {
        if (i < 0 || i >= win.profiles.length || win.profiles.length <= 1)
            return;
        var nm = win.profiles[i].name || qsTr("this profile");
        ask.show({ title: qsTr("Delete “%1”?").arg(nm), body: qsTr("The profile is removed from the list. Nothing on the machine changes until you apply another profile."),
                   choices: [{ id: "del", label: qsTr("Delete profile"), danger: true }], defaultId: "" }, function (id) {
            if (id !== "del")
                return;
            profDel.want = nm;
            win.kick(profDel);
        });
    }
    function profMenu(i) {
        var p = win.profiles[i];
        if (!p)
            return;
        Menu.openAtPointer([
            { label: qsTr("Apply now"), icon: "bolt", hint: qsTr("Double-click"), action: function () { win.applyProfile(p); } },
            { label: qsTr("Edit"), icon: "pen", action: function () { win.loadEditor(i); } },
            { label: qsTr("Duplicate"), icon: "clip", action: function () { win.loadEditor(i); win.dupProfile(); } },
            { separator: true },
            { label: qsTr("Delete…"), icon: "trash", danger: true, enabled: win.profiles.length > 1, action: function () { win.askDeleteProfile(i); } }
        ], null, p.name, 0, 0);
    }

    // ── graphics ──
    function gpuDevice(g) {
        for (var i = 0; g && i < win.devs.length; i++)
            if (win.devs[i].cat === "display" && win.devs[i].addr === g.slot)
                return win.devs[i];
        return null;
    }
    readonly property var gpuOutputs: {
        var o = [];
        for (var i = 0; i < win.devs.length; i++)
            if (win.devs[i].cat === "display")
                for (var k = 0; k < win.devs[i].props.length; k++)
                    if (String(win.devs[i].props[k][0]).indexOf("Output ") === 0)
                        o.push({ gpu: win.gpuNameAt(win.devs[i].addr) || win.shortGpu(win.devs[i].name), name: String(win.devs[i].props[k][0]).slice(7), state: win.devs[i].props[k][1] });
        return o;
    }
    function pl(n, one, many) { return String(n) + " " + (Number(n) === 1 ? one : many); }
    function catOf(id) {
        for (var i = 0; i < win.cats.length; i++)
            if (win.cats[i].id === id)
                return win.cats[i];
        return { id: id, label: String(id), icon: "chip" };
    }
    function devKeyOf(d) { return d ? (d.cat + "|" + d.bus + "|" + d.addr + "|" + d.name) : ""; }
    function catCount(id, bad) {
        var n = 0;
        for (var i = 0; i < win.devs.length; i++)
            if (win.devs[i].cat === id && (!bad || win.devs[i].problem))
                n++;
        return n;
    }
    function devHay(d) {
        var h = [d.name, d.vendor, d.driver, d.module, d.ids, d.addr, d.kind, d.bus, win.catOf(d.cat).label];
        for (var i = 0; i < (d.props || []).length; i++)
            h.push(d.props[i][1]);
        return h.join(" ").toLowerCase();
    }
    readonly property var devRows: {
        var q = win.devQuery.trim().toLowerCase();
        var rows = [];
        for (var c = 0; c < win.cats.length; c++) {
            var cat = win.cats[c];
            if (win.devCat.length && win.devCat !== "problems" && win.devCat !== cat.id)
                continue;
            var list = [], bad = 0;
            for (var i = 0; i < win.devs.length; i++) {
                var d = win.devs[i];
                if (d.cat !== cat.id)
                    continue;
                if (win.devCat === "problems" && !d.problem)
                    continue;
                if (q.length && win.devHay(d).indexOf(q) < 0)
                    continue;
                list.push(d);
                if (d.problem)
                    bad++;
            }
            if (!list.length)
                continue;
            var folded = !!win.devFold[cat.id] && !q.length;
            rows.push({ head: true, cat: cat.id, label: cat.label, icon: cat.icon, n: list.length, bad: bad, folded: folded, key: "head:" + cat.id });
            if (!folded)
                for (var j = 0; j < list.length; j++)
                    rows.push({ head: false, cat: cat.id, icon: cat.icon, d: list[j], key: win.devKeyOf(list[j]) });
        }
        return rows;
    }
    readonly property var selDev: {
        if (!win.devKey.length || win.devKey.indexOf("head:") === 0)
            return null;
        for (var i = 0; i < win.devs.length; i++)
            if (win.devKeyOf(win.devs[i]) === win.devKey)
                return win.devs[i];
        return null;
    }
    function rowIndex(rows, key) {
        for (var i = 0; i < rows.length; i++)
            if (rows[i].key === key)
                return i;
        return -1;
    }
    function moveDev(step) {
        var rows = win.devRows;
        if (!rows.length)
            return;
        var i = win.rowIndex(rows, win.devKey);
        i = i < 0 ? (step > 0 ? 0 : rows.length - 1) : Math.max(0, Math.min(rows.length - 1, i + step));
        win.devKey = rows[i].key;
    }
    function foldCat(id, on) {
        var f = Object.assign({}, win.devFold);
        if (on)
            f[id] = true;
        else
            delete f[id];
        win.devFold = f;
    }
    function devText(d) {
        if (!d)
            return "";
        var t = [d.name + (d.vendor && d.name.indexOf(d.vendor) < 0 ? " — " + d.vendor : "")];
        if (d.problem)
            t.push("  ! " + d.problem);
        for (var i = 0; i < (d.props || []).length; i++)
            t.push("  " + d.props[i][0] + ": " + d.props[i][1]);
        return t.join("\n");
    }
    function showDevices(cat) {
        win.query = "";
        win.devQuery = "";
        win.devCat = cat || "";
        win.tab = "Devices";
        if (!win.devsLoaded)
            win.kick(devSnap);
        var rows = win.devRows;
        for (var i = 0; i < rows.length; i++)
            if (!rows[i].head) {
                win.devKey = rows[i].key;
                break;
            }
    }
    function devMenu(d) {
        if (!d)
            return;
        var rows = [
            { label: qsTr("Properties"), icon: "info", hint: "Enter", action: function () { win.devKey = win.devKeyOf(d); win.openProps(); } },
            { separator: true },
            { label: qsTr("Copy name"), icon: "clip", action: function () { win.copyText(d.name); } },
            { label: qsTr("Copy all properties"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(win.devText(d)); } }
        ];
        if (d.ids)
            rows.push({ label: qsTr("Copy hardware ID (%1)").arg(d.ids), icon: "clip", action: function () { win.copyText(d.ids); } });
        if (d.driver)
            rows.push({ label: qsTr("Copy driver name"), icon: "clip", action: function () { win.copyText(d.driver); } });
        if (d.path)
            rows.push({ label: qsTr("Copy device path"), icon: "clip", action: function () { win.copyText(d.path); } });
        var mod = win.firstModule(d);
        if (mod.length)
            rows.push({ separator: true }, { label: qsTr("Show driver “%1”").arg(mod), icon: "code", action: function () { win.showDriver(mod); } });
        rows.push({ label: qsTr("Other devices in %1").arg(win.catOf(d.cat).label), icon: "filter", action: function () { win.devCat = d.cat; win.devQuery = ""; } });
        Menu.openAtPointer(rows, null, d.name, 0, 0);
    }
    function openDeviceAt(addr) {
        for (var i = 0; i < win.devs.length; i++) {
            var a = String(win.devs[i].addr);
            if (a === addr || a.slice(-String(addr).length - 1) === ":" + addr || a.slice(5) === addr) {
                win.query = "";
                win.devCat = "";
                win.devQuery = "";
                win.foldCat(win.devs[i].cat, false);
                win.tab = "Devices";
                win.devKey = win.devKeyOf(win.devs[i]);
                return;
            }
        }
    }
    function firstModule(d) {
        var m = String((d && d.module) || "").split(",")[0].trim();
        return (m.length && m !== "built-in") ? m : "";
    }
    function openProps() {
        if (!win.selDev)
            return;
        win.propsOpen = true;
        var m = win.firstModule(win.selDev);
        if (m.length)
            win.fetchModule(m);
    }

    // ── drivers ──────────────────────────────────────────────────────
    readonly property var drvRows: {
        var q = win.drvQuery.trim().toLowerCase();
        var src = [];
        var k = win.drv.kernel || {};
        if (win.drvShow === "builtin") {
            var b = win.drv.builtin || [];
            for (var i = 0; i < b.length; i++)
                src.push({ name: b[i].name, size: 0, refs: b[i].bound, used_by: [], devices: b[i].devices || [], drivers: [b[i].bus + ":" + b[i].name], builtin: true, bus: b[i].bus, version: "", taint: "" });
        } else {
            var m = win.drv.modules || [];
            for (var j = 0; j < m.length; j++)
                if (win.drvShow !== "hardware" || (m[j].devices && m[j].devices.length))
                    src.push(m[j]);
        }
        var out = [];
        for (var n = 0; n < src.length; n++) {
            var r = src[n];
            if (q.length) {
                var hay = (r.name + " " + (r.devices || []).join(" ") + " " + (r.drivers || []).join(" ") + " " + (r.used_by || []).join(" ")).toLowerCase();
                if (hay.indexOf(q) < 0)
                    continue;
            }
            out.push(r);
        }
        var key = win.drvSort;
        out.sort(function (a, b) {
            if (key === "size")
                return (b.size || 0) - (a.size || 0);
            if (key === "refs")
                return ((b.devices || []).length - (a.devices || []).length) || ((b.refs || 0) - (a.refs || 0));
            return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0);
        });
        return out;
    }
    readonly property var selMod: {
        var r = win.drvRows;
        for (var i = 0; i < r.length; i++)
            if (r[i].name === win.drvSel)
                return r[i];
        return null;
    }
    function moveMod(step) {
        var r = win.drvRows;
        if (!r.length)
            return;
        var i = -1;
        for (var k = 0; k < r.length; k++)
            if (r[k].name === win.drvSel)
                i = k;
        i = i < 0 ? (step > 0 ? 0 : r.length - 1) : Math.max(0, Math.min(r.length - 1, i + step));
        win.drvSel = r[i].name;
    }
    function fetchModule(name) {
        // the same name may be asked again after a FAILED read — refusing it left no way to retry
        if (!name || (win.modInfo.name === name && win.modInfo.failed !== true))
            return;
        win.modInfo = ({ name: name, loading: true });
        modSnap.want = String(name);
        modSnap.command = ["python3", win.io(), "module", String(name)];
        win.kick(modSnap);
    }
    onDrvSelChanged: if (win.drvSel.length && win.drvShow !== "builtin") win.fetchModule(win.drvSel)
    function showDriver(name) {
        win.query = "";
        win.drvQuery = "";
        win.drvShow = "loaded";
        win.tab = "Drivers";
        if (!win.drvLoaded)
            win.kick(drvSnap);
        win.drvSel = name;
    }
    function modText(m) {
        if (!m)
            return "";
        var t = [m.name + (m.builtin ? "  (built into the kernel, " + m.bus + " bus)" : ("  " + Math.round((m.size || 0) / 1024) + " KB, used by " + (m.refs || 0)))];
        if (m.devices && m.devices.length)
            t.push("  drives: " + m.devices.join("; "));
        var f = (win.modInfo && win.modInfo.name === m.name) ? (win.modInfo.fields || []) : [];
        for (var i = 0; i < f.length; i++)
            t.push("  " + f[i][0] + ": " + f[i][1]);
        var p = (win.modInfo && win.modInfo.name === m.name) ? (win.modInfo.params || []) : [];
        for (var j = 0; j < p.length; j++)
            t.push("  param " + p[j][0] + " = " + p[j][1] + (p[j][2] ? "   (" + p[j][2] + ")" : ""));
        return t.join("\n");
    }
    function modMenu(m) {
        if (!m)
            return;
        var rows = [
            { label: qsTr("Copy module name"), icon: "clip", action: function () { win.copyText(m.name); } },
            { label: qsTr("Copy details"), icon: "clip", hint: "Ctrl+C", action: function () { win.drvSel = m.name; win.copyText(win.modText(m)); } }
        ];
        if (m.devices && m.devices.length)
            rows.push({ separator: true }, { label: (m.devices.length === 1 ? qsTr("Show the device it drives") : qsTr("Show the %1 devices it drives").arg(m.devices.length)), icon: "box", action: function () { win.devCat = ""; win.devQuery = m.name; win.query = ""; win.tab = "Devices"; } });
        if (m.used_by && m.used_by.length)
            rows.push({ label: qsTr("Show modules that use it"), icon: "filter", action: function () { win.drvQuery = ""; win.drvSel = m.used_by[0]; } });
        Menu.openAtPointer(rows, null, m.name, 0, 0);
    }

    // ── sensors ──────────────────────────────────────────────────────
    function takeSensors(j) {
        var h = Object.assign({}, win.sensHist), lo = Object.assign({}, win.sensLo), hi = Object.assign({}, win.sensHi);
        var push = function (id, v) {
            v = Number(v);
            if (isNaN(v))
                return;
            var a = (h[id] || []).slice();
            a.push(v);
            if (a.length > 90)
                a.shift();
            h[id] = a;
            lo[id] = lo[id] === undefined ? v : Math.min(lo[id], v);
            hi[id] = hi[id] === undefined ? v : Math.max(hi[id], v);
        };
        for (var c = 0; c < (j.chips || []).length; c++)
            for (var k = 0; k < j.chips[c].channels.length; k++)
                push(j.chips[c].channels[k].id, j.chips[c].channels[k].value);
        for (var z = 0; z < (j.zones || []).length; z++)
            push("zone/" + j.zones[z].zone, j.zones[z].c);
        for (var g = 0; g < (win.gpus || []).length; g++) {
            var gp = win.gpus[g];
            if (gp && gp.temp !== null && gp.temp !== undefined)
                push("gpu/" + g + "/temp", gp.temp);
            // the helper names the figure power_draw (nvidia-smi's power.draw); `power` never existed
            if (gp && gp.power_draw !== null && gp.power_draw !== undefined)
                push("gpu/" + g + "/power", gp.power_draw);
        }
        win.sensHist = h;
        win.sensLo = lo;
        win.sensHi = hi;
        win.sens = j;
        win.sensLoaded = true;
    }
    function resetMinMax() {
        win.sensLo = ({});
        win.sensHi = ({});
        win.note = qsTr("Minimum and maximum readings reset");
    }
    function fmtSens(kind, v) {
        v = Number(v);
        if (isNaN(v))
            return "—";
        if (kind === "temp")
            return win.toDisplay(v) + win.degSuffix();
        if (kind === "fan")
            return Math.round(v) + " RPM";
        if (kind === "in")
            return v.toFixed(v >= 10 ? 2 : 3) + " V";
        if (kind === "curr")
            return v.toFixed(2) + " A";
        if (kind === "power")
            return v.toFixed(v >= 10 ? 1 : 2) + " W";
        if (kind === "energy")
            return v >= 3600 ? (v / 3600000).toFixed(3) + " kWh" : v.toFixed(0) + " J";
        if (kind === "freq")
            return win.mhz(v);
        if (kind === "humidity" || kind === "pwm" || kind === "util")
            return Math.round(v) + " %";
        return String(v);
    }
    readonly property var sensKinds: [
        { value: "all", label: qsTr("All") }, { value: "temp", label: qsTr("Temperature") },
        { value: "fan", label: qsTr("Fans") }, { value: "in", label: qsTr("Voltage") },
        { value: "power", label: qsTr("Power") }, { value: "curr", label: qsTr("Current") }
    ]
    readonly property var sensRows: {
        var rows = [], want = win.sensKind, seen = {};
        var keep = function (k) { return want === "all" || k === want || (want === "fan" && k === "pwm"); };
        var chips = win.sens.chips || [];
        for (var c = 0; c < chips.length; c++) {
            var ch = chips[c], list = [];
            for (var i = 0; i < ch.channels.length; i++)
                if (keep(ch.channels[i].kind))
                    list.push(ch.channels[i]);
            if (!list.length)
                continue;
            var fname = win.chipName(ch.chip);
            seen[fname] = (seen[fname] || 0) + 1;
            var dup = 0;
            for (var cc = 0; cc < chips.length; cc++)
                if (win.chipName(chips[cc].chip) === fname)
                    dup++;
            rows.push({ head: true, key: "chip:" + ch.node, label: fname + (dup > 1 ? " " + seen[fname] : ""), sub: ch.chip + " · " + ch.driver + " · " + ch.node, n: list.length });
            for (var j = 0; j < list.length; j++) {
                var lc = Object.assign({}, list[j]);
                lc.raw = /^(Temperature|Fan|Voltage|Current|Power|Energy|Frequency|Humidity) \d+$/.test(String(lc.label)) ? "" : lc.label;
                lc.label = win.chanLabel(lc.label);
                rows.push({ head: false, key: list[j].id, chip: fname, ch: lc });
            }
        }
        var gp = win.gpus || [];
        var glist = [];
        for (var g = 0; g < gp.length; g++) {
            var x = gp[g];
            if (!x)
                continue;
            if (keep("temp") && x.temp !== null && x.temp !== undefined)
                glist.push({ id: "gpu/" + g + "/temp", kind: "temp", label: (x.name || qsTr("GPU")) + " " + qsTr("temperature"), value: x.temp, crit: null, max: null });
            if (keep("power") && x.power_draw !== null && x.power_draw !== undefined)
                glist.push({ id: "gpu/" + g + "/power", kind: "power", label: (x.name || qsTr("GPU")) + " " + qsTr("power"), value: x.power_draw, max: x.power_limit || null, crit: null });
        }
        if (glist.length) {
            rows.push({ head: true, key: "chip:gpu", label: qsTr("Graphics card"), sub: qsTr("reported by the GPU driver"), n: glist.length });
            for (var q = 0; q < glist.length; q++)
                rows.push({ head: false, key: glist[q].id, chip: qsTr("GPU"), ch: glist[q] });
        }
        if (keep("temp") && (win.sens.zones || []).length) {
            rows.push({ head: true, key: "chip:zones", label: qsTr("Thermal zones"), sub: qsTr("firmware zones and their trip points"), n: win.sens.zones.length });
            for (var z = 0; z < win.sens.zones.length; z++) {
                var zn = win.sens.zones[z];
                var crit = null, trips = [];
                for (var t = 0; t < (zn.trips || []).length; t++) {
                    trips.push(zn.trips[t].type + " " + win.fmtSens("temp", zn.trips[t].c));
                    if (zn.trips[t].type === "critical")
                        crit = zn.trips[t].c;
                }
                rows.push({ head: false, key: "zone/" + zn.zone, chip: qsTr("Thermal zones"),
                            ch: { id: "zone/" + zn.zone, kind: "temp", label: win.zoneName(zn.type), raw: zn.type + " · " + zn.zone, value: zn.c, crit: crit, max: null, note: trips.join(" · ") } });
            }
        }
        if (want === "all" && (win.sens.cooling || []).length) {
            rows.push({ head: true, key: "chip:cooling", label: qsTr("Cooling devices"), sub: qsTr("what the kernel can turn up when it gets hot"), n: win.sens.cooling.length });
            for (var k2 = 0; k2 < win.sens.cooling.length; k2++) {
                var cd = win.sens.cooling[k2];
                rows.push({ head: false, key: "cool/" + cd.dev, chip: qsTr("Cooling devices"),
                            ch: { id: "cool/" + cd.dev, kind: "cool", label: cd.type + " (" + cd.dev.replace("cooling_device", "#") + ")", value: cd.cur, max: cd.max, crit: null } });
            }
        }
        return rows;
    }
    // a sensor stands by the one rule (postureOf), and by what its own chip says of it: its alarm, and the last 5 °C before
    // the limit the chip itself calls critical, are amber; at that limit it is red
    function sensStep(ch) {
        if (!ch)
            return 0;
        var step = ch.alarm ? 1 : 0;
        if (ch.kind === "temp") {
            step = Math.max(step, win.stepOf("heat", ch.value));
            if (win.hasValue(ch.crit) && Number(ch.value) >= Number(ch.crit) - 5)
                step = Math.max(step, Number(ch.value) >= Number(ch.crit) ? 2 : 1);
        }
        return step;
    }
    function sensWarn(ch) { return win.sensStep(ch) > 0; }
    function sensLine(r) {
        if (!r || r.head)
            return r ? r.label : "";
        var ch = r.ch;
        var v = ch.kind === "cool" ? (ch.value + " / " + ch.max) : win.fmtSens(ch.kind, ch.value);
        return r.chip + " · " + ch.label + ": " + v;
    }
    function moveSens(step) {
        var r = win.sensRows, i = win.rowIndex(r, win.sensSel);
        if (!r.length)
            return;
        i = i < 0 ? (step > 0 ? 0 : r.length - 1) : Math.max(0, Math.min(r.length - 1, i + step));
        win.sensSel = r[i].key;
    }
    function sensMenu(r) {
        if (!r)
            return;
        var rows = [];
        if (!r.head)
            rows.push({ label: qsTr("Copy reading"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(win.sensLine(r)); } });
        rows.push({ label: qsTr("Copy every reading on this page"), icon: "clip", action: function () {
            var t = [];
            for (var i = 0; i < win.sensRows.length; i++)
                t.push((win.sensRows[i].head ? "" : "  ") + win.sensLine(win.sensRows[i]));
            win.copyText(t.join("\n"));
        } });
        rows.push({ separator: true }, { label: qsTr("Reset minimum and maximum"), icon: "refresh", action: win.resetMinMax });
        Menu.openAtPointer(rows, null, r.head ? r.label : r.ch.label, 0, 0);
    }

    // ── what the window keeps of its readings ───────────────────────
    // `hist` is what the tiles and the vitals cards draw (values alone); `kept` is the same answers with their times, for
    // the graphs of the pages (T-0246, HwKept.qml). One answer is one change to each, however many readings it held.
    readonly property HwKept kept: HwKept { pollMs: win.pollMs }
    function keepReadings() {
        var c = win.cpu || {}, m = win.mem || {}, b = win.batt || {}, i;
        var ct = win.findTemp(win.dieNames), nt = win.driveTemp();
        var o = { cpu: c.pct, load: c.load ? c.load[0] : null, freq: c.freq ? c.freq.avg : null, die: ct ? ct.c : null, nvme: nt ? nt.c : null,
                  mem: m.pct, cache: m.total ? 100 * m.cached / m.total : null, swap: m.swap && m.swap.total ? m.swap.pct : null,
                  hot: win.hot ? win.hot.c : null, batt: b.present ? b.pct : null, draw: b.present ? b.power_w : null, volt: b.present ? b.voltage_v : null };
        for (i = 0; i < (c.cores || []).length; i++)
            o["core" + c.cores[i].i] = c.cores[i].mhz;
        for (i = 0; i < win.gpus.length; i++) {
            var g = win.gpus[i], k = ":" + g.slot;
            o["gpu" + k] = g.sleeping === true ? null : g.util;       // a card that sleeps is not asked: a gap, never a 0
            o["vram" + k] = g.sleeping !== true && g.mem_total ? 100 * g.mem_used / g.mem_total : null;
            o["gput" + k] = g.sleeping === true ? null : g.temp;
            o["gpuw" + k] = g.sleeping === true ? null : g.power_draw;
            o["clk" + k] = g.sleeping === true ? null : g.sclk_mhz;
        }
        for (i = 0; i < win.net.length; i++) {
            o["rx:" + win.net[i].name] = win.net[i].rx_rate;
            o["tx:" + win.net[i].name] = win.net[i].tx_rate;
            o["dbm:" + win.net[i].name] = win.net[i].wifi && win.hasValue(win.net[i].wifi.signal_dbm) ? Number(win.net[i].wifi.signal_dbm) + 100 : null;   // a graph stands on 0: the reading itself, moved up by 100
        }
        for (i = 0; i < win.fans.length; i++)
            o["fan:" + win.fans[i].name] = win.fans[i].rpm;
        win.kept.add(o);
        var h = Object.assign({}, win.hist);
        for (var key in o)
            if (/^(cpu|mem|hot|batt|gpu:.*|clk:.*)$/.test(key) && win.hasValue(o[key])) {
                var a = (h[key] || []).slice(-89);
                a.push(Number(o[key]));
                h[key] = a;
            }
        win.hist = h;
    }
    // the connection the machine is on: the first real adapter that is up (a tunnel runs over it: counting both would
    // count the traffic twice)
    readonly property var netMain: {
        for (var i = 0; i < win.net.length; i++)
            if (/^up$/i.test(String(win.net[i].state)) && /wi-?fi|ethernet|wireless|mobile/i.test(String(win.net[i].kind)))
                return win.net[i];
        return null;
    }
    // the sensor called "nvme" is a drive's own only when there is one such drive: with two, nothing says whose it is
    readonly property bool nvmeAlone: (win.inv.storage ? (win.inv.storage.disks || []) : []).filter(function (d) { return d.tran === "nvme"; }).length === 1
    readonly property var dieNames: ["k10temp", "tctl", "tdie", "package"]       // what the processor's own sensor is called
    readonly property var displays: { var o = []; for (var i = 0; i < win.devs.length; i++) if (win.devs[i].cat === "display") o.push(win.devs[i]); return o; }
    readonly property var monitors: { var o = []; for (var i = 0; i < win.devs.length; i++) if (win.devs[i].cat === "monitor") o.push(win.devs[i]); return o; }
    function prop(d, k) {
        for (var i = 0; d && i < (d.props || []).length; i++)
            if (d.props[i][0] === k)
                return d.props[i][1];
        return "";
    }
    function shortGpu(n) {
        return String(n || "").replace(/\[|\]/g, "").replace(/ Laptop GPU/, " Laptop").replace(/\s*\/\s*Max-Q.*$/, "").replace(/^.*?\b(GeForce|Iris|Radeon|Arc)\b/, "$1");
    }
    readonly property string memLine: {
        var mm = (win.memMods && win.memMods.modules) ? win.memMods.modules : [];
        var used = [], sz = 0;
        for (var i = 0; i < mm.length; i++)
            if (mm[i].size) {
                used.push(mm[i]);
                sz += mm[i].size;
            }
        if (!used.length)
            return win.mem.total ? win.gib(win.mem.total) : "—";
        var m = used[0];
        // (the sentence is the catalogue's; its "%4 × %5" is where the sizes stand, equal or not)
        return qsTr("%1 GB %2-%3 · %4 × %5 GB · %6 of %7 slots").replace("%4 × %5", win.memSizes(used))
               .arg(Math.round(sz / 1073741824)).arg(m.type).arg(m.configured_speed || m.speed).arg(used.length).arg(win.memMods.slots || mm.length);
    }
    // the modules' sizes: "2 × 16" for equal ones, "16 + 8" for others (two unlike modules were told as two of the first)
    function memSizes(mm) {
        var gb = mm.map(function (m) { return Math.round(m.size / 1073741824); });
        return gb.every(function (g) { return g === gb[0]; }) ? gb.length + " × " + gb[0] : gb.join(" + ");
    }
    readonly property string diskLine: {
        var ds = (win.inv && win.inv.storage) ? (win.inv.storage.disks || []) : [];
        var o = [];
        for (var i = 0; i < ds.length; i++)
            o.push((ds[i].size >= 1e12 ? (ds[i].size / 1e12).toFixed(1) + " TB " : Math.round(ds[i].size / 1e9) + " GB ") + String(ds[i].tran || "").toUpperCase());
        return o.join(" + ");
    }
    readonly property var facts: {
        var fw = win.inv.firmware || {};
        var cpu = win.inv.cpu || {};
        var f = [];
        f.push({ l: qsTr("Model"), v: win.boardLine, tab: "System" });
        f.push({ l: qsTr("Processor"), v: cpu.model ? (cpu.model.replace(/\(R\)|\(TM\)/g, "") + " · " + cpu.cores + "C/" + cpu.threads + "T") : "", tab: "CPU" });
        var g = [];
        for (var i = 0; i < win.displays.length; i++)
            g.push(win.gpuNameAt(win.displays[i].addr) || win.shortGpu(win.displays[i].name));
        f.push({ l: qsTr("Graphics"), v: g.join(" + "), tab: "Graphics" });
        f.push({ l: qsTr("Memory"), v: win.memLine, tab: "Memory" });
        f.push({ l: qsTr("Storage"), v: win.diskLine, tab: "Storage" });
        var mo = [];
        for (var k = 0; k < win.monitors.length; k++)
            mo.push(win.monitors[k].name + " " + win.prop(win.monitors[k], "Native mode") + (win.prop(win.monitors[k], "Size") ? " · " + win.prop(win.monitors[k], "Size").replace(/^.*· /, "") : ""));
        f.push({ l: qsTr("Display"), v: mo.join(" + "), tab: "Devices", cat: "monitor" });
        if (win.batt.present)
            f.push({ l: qsTr("Battery"), v: [win.hasValue(win.batt.health_pct) ? Math.round(win.batt.health_pct) + qsTr("% health") : "", Number(win.batt.cycle_count) > 0 ? win.batt.cycle_count + qsTr(" cycles") : "", win.hasValue(win.batt.design_wh) ? Math.round(win.batt.design_wh) + qsTr(" Wh design") : "", win.batt.technology || ""].filter(function (x) { return x.length; }).join(" · "), tab: "Power" });
        f.push({ l: qsTr("System"), v: win.kern.os || "", tab: "System" });
        f.push({ l: qsTr("Kernel"), v: (win.kern.running || fw.kernel || "") + (win.kern.pending ? qsTr(" · restart pending") : ""), tab: "Drivers" });
        f.push({ l: qsTr("Firmware"), v: fw.bios_version ? (fw.bios_version + " · " + fw.bios_date) : "", tab: "System" });
        f.push({ l: qsTr("Security"), v: fw.boot_mode ? (fw.boot_mode + " · " + qsTr("Secure Boot %1").arg(fw.secure_boot === true ? qsTr("on") : (fw.secure_boot === false ? qsTr("off") : "?")) + ((fw.tpm && fw.tpm.present) ? " · TPM " + fw.tpm.version + ".0" : "")) : "", tab: "Devices", cat: "firmware" });
        return f;
    }
    readonly property var notices: {
        var n = [];
        if (win.kern.pending)
            n.push({ level: 1, icon: "refresh", text: qsTr("Kernel %1 is installed but %2 is still running. Restart to finish the update.").arg(win.kern.pending).arg(win.kern.running), go: "Drivers" });
        if (win.problems > 0)
            n.push({ level: 1, icon: "warn", text: (win.problems === 1 ? qsTr("1 device has no driver in use.") : qsTr("%1 devices have no driver in use.").arg(win.problems)), go: "problems" });
        var ms = (win.inv && win.inv.storage) ? (win.inv.storage.mounts || []) : [];
        for (var i = 0; i < ms.length; i++) {
            var full = win.stepOf("fill", ms[i].pct);
            if (full > 0)
                n.push({ level: full, step: full, icon: "disk", text: qsTr("%1 is %2% full.").arg(ms[i].target).arg(Math.round(ms[i].pct)), go: "Storage" });
        }
        // a graphics card can be hot while everything in the system's list of sensors is cool: it has a line of its own, by the
        // steps of its ring. Where the hottest sensor is that very card's, the card's line says it and the sensor's goes.
        var warm = win.gpuRows.filter(function (r) { return win.stepOf("heat", r.temp >= 0 ? r.temp : null) > 0; });
        var told = win.hotWarn && warm.some(function (r) {
            return r.temp >= win.hot.c - 1 && win.gpus.some(function (g) { return String(g.slot) === r.slot && String(win.hot.name).indexOf(g.driver + "/") === 0; });
        });
        if (win.hotWarn && !told)
            n.push({ level: win.stepOf("heat", win.hot.c), step: win.stepOf("heat", win.hot.c), icon: "temp", text: qsTr("%1 is at %2%3.").arg(win.sensorName(win.hot.name)).arg(win.toDisplay(win.hot.c)).arg(win.degSuffix()), go: "Thermal", who: win.sensorName(win.hot.name), heat: win.hot.c });
        warm.forEach(function (r) {
            n.push({ level: win.stepOf("heat", r.temp), step: win.stepOf("heat", r.temp), icon: "temp", text: qsTr("%1 is at %2%3.").arg(r.name).arg(win.toDisplay(r.temp)).arg(win.degSuffix()), go: "Graphics", who: r.name, heat: r.temp, card: true });
        });
        if (win.batt.present && win.hasValue(win.batt.health_pct) && Number(win.batt.health_pct) < 80)
            n.push({ level: 1, icon: "battery", text: qsTr("The battery holds %1% of its design capacity.").arg(win.batt.health_pct), go: "Power" });
        var tf = win.kern.taint || [], info = [], bad = [];
        for (var t = 0; t < tf.length; t++)
            (("POE").indexOf(tf[t].flag) >= 0 ? info : bad).push(tf[t].what);
        if (bad.length)
            n.push({ level: 1, icon: "warn", text: qsTr("Kernel flagged: %1.").arg(bad.join(", ")), go: "Drivers", kind: "flags", flags: tf.map(function (f) { return f.flag; }) });
        if (info.length)
            n.push({ level: -1, icon: "info", text: qsTr("Third-party drivers are loaded (%1).").arg(info.join(", ")), go: "Drivers" });
        var ds = (win.inv && win.inv.storage) ? (win.inv.storage.disks || []) : [];
        for (var d = 0; d < ds.length; d++)
            if (ds[d].smart && ds[d].smart.healthy === false)
                n.push({ level: 2, icon: "disk", text: qsTr("Drive %1 reports a SMART failure.").arg(ds[d].model || ds[d].name), go: "Storage" });
        for (var m = 0; m < win.missing.length; m++)
            n.push({ level: -1, icon: "info", text: win.missing[m], go: "", kind: win.missing[m] === win.noLimit ? "nolimit" : "" });
        return n;
    }
    function goNotice(nt) {
        if (!nt || !nt.go)
            return;
        if (nt.go === "problems")
            win.showDevices("problems");
        else
            win.tab = nt.go;
    }

    // ── global search (Ctrl+F) ───────────────────────────────────────
    readonly property var hits: {
        if (!win.searchOn)
            return [];
        var q = win.query.trim().toLowerCase(), out = [];
        for (var t = 0; t < win.tabs.length; t++)
            if (win.tabs[t].label.toLowerCase().indexOf(q) >= 0)
                out.push({ kind: "tab", icon: "list", title: win.tabs[t].label, sub: qsTr("Page"), tab: win.tabs[t].id });
        for (var f = 0; f < win.facts.length; f++)
            if ((win.facts[f].l + " " + win.facts[f].v).toLowerCase().indexOf(q) >= 0 && win.facts[f].v)
                out.push({ kind: "fact", icon: "info", title: win.facts[f].l + ": " + win.facts[f].v, sub: qsTr("This computer"), tab: win.facts[f].tab, cat: win.facts[f].cat || "" });
        for (var i = 0; i < win.devs.length; i++) {
            var d = win.devs[i];
            if (win.devHay(d).indexOf(q) >= 0)
                out.push({ kind: "dev", icon: win.catOf(d.cat).icon, cat: d.cat, title: d.name, sub: win.catOf(d.cat).label + (d.driver ? " · " + d.driver : "") + (d.problem ? " · " + qsTr("needs attention") : ""), key: win.devKeyOf(d) });
        }
        var mods = win.drv.modules || [];
        for (var m = 0; m < mods.length; m++)
            if ((mods[m].name + " " + (mods[m].devices || []).join(" ")).toLowerCase().indexOf(q) >= 0)
                out.push({ kind: "mod", icon: "code", title: mods[m].name, sub: qsTr("Kernel module") + ((mods[m].devices || []).length ? " · " + mods[m].devices[0] : ""), key: mods[m].name });
        var chips = win.sens.chips || [];
        for (var c = 0; c < chips.length; c++)
            for (var k = 0; k < chips[c].channels.length; k++) {
                var ch = chips[c].channels[k];
                if ((chips[c].chip + " " + ch.label).toLowerCase().indexOf(q) >= 0)
                    out.push({ kind: "sens", icon: "temp", title: chips[c].chip + " · " + ch.label, sub: qsTr("Sensor") + " · " + win.fmtSens(ch.kind, ch.value), key: ch.id });
            }
        return out.slice(0, 250);
    }
    onDevQueryChanged: if (win.devicesPage && win.devicesPage.devField.text !== win.devQuery) win.devicesPage.devField.text = win.devQuery
    onDevicesPageChanged: win.devQueryChanged()
    onDrvQueryChanged: if (win.driversPage && win.driversPage.drvField.text !== win.drvQuery) win.driversPage.drvField.text = win.drvQuery
    onDriversPageChanged: win.drvQueryChanged()
    onQueryChanged: {
        win.searchSel = 0;
        if (searchField.text !== win.query)
            searchField.text = win.query;
        if (win.searchOn) {
            if (!win.drvLoaded)
                win.kick(drvSnap);
            if (!win.sensLoaded)
                win.kick(sensSnap);
            if (!win.devsLoaded)
                win.kick(devSnap);
        }
    }
    function openHit(h) {
        if (!h)
            return;
        win.query = "";
        if (h.kind === "dev") {
            win.devCat = "";
            win.devQuery = "";
            win.tab = "Devices";
            var key = h.key;
            var d = null;
            for (var i = 0; i < win.devs.length; i++)
                if (win.devKeyOf(win.devs[i]) === key)
                    d = win.devs[i];
            if (d)
                win.foldCat(d.cat, false);
            win.devKey = key;
        } else if (h.kind === "mod") {
            win.showDriver(h.key);
        } else if (h.kind === "sens") {
            win.sensKind = "all";
            win.tab = "Thermal";
            win.sensSel = h.key;
        } else if (h.cat) {
            win.showDevices(h.cat);
        } else if (h.tab) {
            win.tab = h.tab;
        }
        Qt.callLater(win.focusContent);
    }
    function focusSearch() {
        searchField.focusField();
    }

    // ── report: save, copy, print ───────────────────────────────────
    function exportReport(fmt) {
        if (repProc.running)
            return;
        repProc.command = ["python3", win.io(), "report", fmt, win.exportDir];
        win.note = qsTr("Writing the report…");
        win.kick(repProc);
    }
    function copyReport() {
        if (repCopy.running)
            return;
        // a plain pipe answered with wl-copy's exit alone, so a dead helper still said "Report copied":
        // the report is collected first, and only a helper that succeeded reaches the clipboard
        repCopy.command = ["sh", "-c", "set -e; t=$(python3 \"$1\" report txt -); printf '%s' \"$t\" | wl-copy", "sh", win.io()];
        win.note = qsTr("Collecting the report…");
        win.kick(repCopy);
    }
    function printReport() {
        if (!win.printerName.length || repPrint.running)
            return;
        win.note = qsTr("Sending the report to %1…").arg(win.printerName);
        win.kick(repPrint);
    }
    function openPath(p) { if (p) Quickshell.execDetached(["xdg-open", String(p)]); }
    function openInFiles(dir) {
        if (!dir)
            return;
        Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(dir)]);
    }
    function dirOf(p) { return String(p).replace(/\/[^\/]*$/, ""); }
    function fileUri(p) { return "file://" + encodeURI(String(p)); }
    function exportMenu() {
        var rows = [
            { label: qsTr("Save report as text"), icon: "dl", hint: "Ctrl+S", action: function () { win.exportReport("txt"); } },
            { label: qsTr("Save report as a web page"), icon: "globe", action: function () { win.exportReport("html"); } },
            { label: qsTr("Save report as data (JSON)"), icon: "code", action: function () { win.exportReport("json"); } },
            { separator: true },
            { label: qsTr("Copy report"), icon: "clip", hint: "Ctrl+Shift+C", action: win.copyReport }
        ];
        if (win.printerName.length)
            rows.push({ label: qsTr("Print report on %1").arg(win.printerName), icon: "printer", hint: "Ctrl+P", action: win.printReport });
        rows.push({ separator: true });
        if (win.lastReport.length)
            rows.push({ label: qsTr("Open the last report"), icon: "document-open-symbolic", action: function () { win.openPath(win.lastReport); } });
        rows.push({ label: qsTr("Show Downloads in Files"), icon: "system-file-manager-symbolic", action: function () { win.openInFiles(win.exportDir); } });
        Menu.openAtPointer(rows, null, qsTr("Export"), 0, 0);
    }
    function reportMenu() {
        if (!win.lastReport.length)
            return;
        Menu.openAtPointer([
            { label: qsTr("Open"), icon: "document-open-symbolic", action: function () { win.openPath(win.lastReport); } },
            { label: qsTr("Show in Files"), icon: "system-file-manager-symbolic", action: function () { win.openInFiles(win.dirOf(win.lastReport)); } },
            { label: qsTr("Copy path"), icon: "clip", action: function () { win.copyText(win.lastReport); } }
        ], null, String(win.lastReport).replace(/^.*\//, ""), 0, 0);
    }

    // ── navigation + keyboard ───────────────────────────────────────
    function stepTab(d) {
        var i = 0;
        for (var k = 0; k < win.tabs.length; k++)
            if (win.tabs[k].id === win.tab)
                i = k;
        win.query = "";
        win.tab = win.tabs[(i + d + win.tabs.length) % win.tabs.length].id;
    }
    function tabAt(n) {
        if (n >= 0 && n < win.tabs.length) {
            win.query = "";
            win.tab = win.tabs[n].id;
        }
    }
    function focusContent() {
        if (win.view === "Devices")
            win.devicesPage.devList.forceActiveFocus();
        else if (win.view === "Drivers")
            win.driversPage.modList.forceActiveFocus();
        else if (win.view === "Thermal")
            win.sensorsPage.sensList.forceActiveFocus();
        else if (win.view === "Search" && !searchField.input.activeFocus)   // typing a query flips the view to Search; the field keeps the keyboard so the next letter still lands in it
            win.searchPage.hitList.forceActiveFocus();
    }
    function rescan() {
        win.kick(invSnap);
        win.kick(devSnap);
        if (win.drvLoaded)
            win.kick(drvSnap);
        win.note = qsTr("Re-scanning the hardware…");
    }
    // a failed scan must also clear the "Re-scanning…" note, with the reason — a devices success was the only
    // thing that cleared it, so a dead helper left the app saying it was scanning forever
    function invFail() {
        win.invFailed = true;
        if (win.note === qsTr("Re-scanning the hardware…"))
            win.note = qsTr("The re-scan failed — this machine's inventory could not be read.");
    }
    function devsFail() {
        win.devsFailed = true;
        if (win.note === qsTr("Re-scanning the hardware…"))
            win.note = qsTr("The re-scan failed — the devices could not be read.");
    }
    onViewChanged: Qt.callLater(win.focusContent)
    // keep the current page's rail entry in view (the rail scrolls when the window is short)
    function railReveal() {
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === win.tab) {
                var y = i * 40, h = tabFlick.height;
                if (y < tabFlick.contentY) tabFlick.contentY = y;
                else if (y + 40 > tabFlick.contentY + h) tabFlick.contentY = Math.min(tabFlick.contentHeight - h, y + 40 - h);
            }
    }

    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && !win.propsOpen; onActivated: win.focusSearch() }
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: { win.kick(snap); if (win.tab === "Thermal" || win.tab === "Fans") win.kick(sensSnap); if (win.tab === "Processes") win.kick(procSnap); if (win.tab === "Drivers") win.kick(drvSnap); if (win.tab === "Devices") win.kick(devSnap); } }
    Shortcut { sequences: ["Ctrl+Shift+R"]; enabled: win.visible; onActivated: win.rescan() }
    Shortcut { sequences: ["Ctrl+E"]; enabled: win.visible && !win.propsOpen; onActivated: win.exportMenu() }
    Shortcut { sequences: ["Ctrl+S"]; enabled: win.visible && !win.propsOpen; onActivated: win.exportReport("txt") }
    Shortcut { sequences: ["Ctrl+Shift+C"]; enabled: win.visible; onActivated: win.copyReport() }
    Shortcut { sequences: ["Ctrl+P"]; enabled: win.visible && win.printerName.length > 0; onActivated: win.printReport() }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: win.visible && !win.propsOpen; onActivated: win.stepTab(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: win.visible && !win.propsOpen; onActivated: win.stepTab(-1) }
    Shortcut { sequence: "Ctrl+1"; enabled: win.visible; onActivated: win.tabAt(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: win.visible; onActivated: win.tabAt(1) }
    Shortcut { sequence: "Ctrl+3"; enabled: win.visible; onActivated: win.tabAt(2) }
    Shortcut { sequence: "Ctrl+4"; enabled: win.visible; onActivated: win.tabAt(3) }
    Shortcut { sequence: "Ctrl+5"; enabled: win.visible; onActivated: win.tabAt(4) }
    Shortcut { sequence: "Ctrl+6"; enabled: win.visible; onActivated: win.tabAt(5) }
    Shortcut { sequence: "Ctrl+7"; enabled: win.visible; onActivated: win.tabAt(6) }
    Shortcut { sequence: "Ctrl+8"; enabled: win.visible; onActivated: win.tabAt(7) }
    Shortcut { sequence: "Ctrl+9"; enabled: win.visible; onActivated: win.tabAt(win.tabs.length - 1) }

    // ── processes for the deep views ────────────────────────────────
    Process {
        id: devSnap
        running: false
        property bool _queued: false
        onRunningChanged: if (!devSnap.running) win.finishKick(devSnap)
        command: ["python3", win.io(), "devices"]
        onExited: function (code) {
            if (code !== 0 && !(code === 15 && devSnap.running))
                win.devsFail();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.devs = j.devices || [];
                        win.memMods = j.memory || {};
                        win.problems = j.problems || 0;
                        win.devsLoaded = true;
                        win.devsFailed = false;
                        if (win.note === qsTr("Re-scanning the hardware…"))
                            win.note = qsTr("Found %1").arg(win.pl(win.devs.length, qsTr("device"), qsTr("devices")));
                    } else
                        win.devsFail();
                } catch (e) {
                    if (!(String(this.text).trim() === "" && devSnap.running))
                        win.devsFail();
                }
            }
        }
    }
    Process {
        id: drvSnap
        running: false
        property bool _queued: false
        onRunningChanged: if (!drvSnap.running) win.finishKick(drvSnap)
        command: ["python3", win.io(), "drivers"]
        onExited: function (code) {
            if (code !== 0 && !(code === 15 && drvSnap.running))
                win.drvFailed = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.drv = j;
                        win.drvLoaded = true;
                        win.drvFailed = false;
                        if (!win.drvSel.length && win.drvRows.length)
                            win.drvSel = win.drvRows[0].name;
                    } else
                        win.drvFailed = true;
                } catch (e) {
                    if (!(String(this.text).trim() === "" && drvSnap.running))
                        win.drvFailed = true;
                }
            }
        }
    }
    Process {
        id: modSnap
        running: false
        property bool _queued: false
        property string want: ""           // the module the NEXT run is for
        property string ran: ""            // the module the CURRENT run is for
        onRunningChanged: {
            if (modSnap.running)
                modSnap.ran = modSnap.want;
            else
                win.finishKick(modSnap);
        }
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                // a read that fails must CLEAR `loading` and say so, or the sheet spins forever; a run a newer
                // fetch has already queued over marks nothing (its answer is not for what is on screen)
                var got = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false && j.name === win.modInfo.name) {
                        win.modInfo = j;
                        got = true;
                    }
                } catch (e) { }
                if (!got && !modSnap._queued && win.modInfo.loading === true && win.modInfo.name === modSnap.ran)
                    win.modInfo = ({ name: modSnap.ran, failed: true });
            }
        }
    }
    Process {
        id: sensSnap
        running: false
        property bool _queued: false
        onRunningChanged: if (!sensSnap.running) win.finishKick(sensSnap)
        command: ["python3", win.io(), "sensors"]
        onExited: function (code) {
            if (code !== 0 && !(code === 15 && sensSnap.running))
                win.sensFailed = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                // good-then-fail keeps the last readings but marks them stale, or "updates every N s" would
                // stand over numbers that stopped moving
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.takeSensors(j);
                        win.sensFailed = false;
                    } else
                        win.sensFailed = true;
                } catch (e) {
                    if (!(String(this.text).trim() === "" && sensSnap.running))
                        win.sensFailed = true;
                }
            }
        }
    }
    Process {
        id: repProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.lastReport = j.path;
                        win.note = qsTr("Report saved: %1").arg(String(j.path).replace(/^.*\//, ""));
                    } else
                        win.note = j.error || qsTr("The report could not be saved.");
                } catch (e) {
                    win.note = qsTr("The report could not be saved.");
                }
            }
        }
    }
    Process {
        id: repCopy
        running: false
        command: ["true"]
        onExited: function (code) { win.note = code === 0 ? qsTr("Report copied") : qsTr("The report could not be copied."); }
    }
    Process {
        id: repPrint
        running: false
        command: ["python3", win.io(), "report", "print"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.note = j.ok ? qsTr("Printing on %1").arg(j.printer) : (j.error || qsTr("Printing failed."));
                } catch (e) {
                    win.note = qsTr("Printing failed.");
                }
            }
        }
    }


    // Phase 10: right-click on any figure: copy the value, or the whole "label: value" line.
    // Run.copy hears how wl-copy ended, so the note claims "copied" only once that is true; `okNote`
    // lets a caller word the confirmation ("Summary copied") without announcing it before it happened.
    function copyText(s, okNote) {
        Run.copy(String(s), function () { win.note = (okNote && okNote.length) ? okNote : qsTr("Copied."); },
                 function (why) { win.note = qsTr("Couldn't copy — %1").arg(why); });
    }
    function copyMenu(label, value) {
        var v = String(value || "").trim(), l = String(label || "").trim();
        if (v === "—" || v === "-" || v === "–") v = "";      // no reading yet: nothing to copy
        if (!v.length) return;
        var rows = [];
        if (v.length) rows.push({ label: qsTr("Copy value"), icon: "clip", action: function () { win.copyText(v); } });
        if (l.length && v.length) rows.push({ label: qsTr("Copy “%1: %2”").arg(l).arg(v.length > 24 ? v.slice(0, 24) + "…" : v), icon: "clip", action: function () { win.copyText(l + ": " + v); } });
        Menu.openAtPointer(rows, null, l || qsTr("Hardware"), 0, 0);
    }


    // ══ THE VITALS STAGE (T-0103): one card ═══════════════════════════════════════════════════
    // One instrument: a dial that fills with the reading in the colour of its posture, inside a bezel of fine ticks, on a
    // pool of the look's velvet plum lit from above; a point of light rides the end of the fill and a small tick holds
    // the highest reading of the last three minutes. Beside it: the part's name, how warm it runs (where it has a
    // sensor), what the part is, and the last three minutes as a trace. A tap or Enter opens the part's page, a
    // right-click copies the reading. The card is handed everything it shows.
    //
    // IT GROWS WITH THE ROOM IT IS GIVEN, and its own names are never cut. The dial is as large as the card's height
    // allows (48 px in a 76 px card, up to 120). From 64 px up the figure stands INSIDE the dial; under that it stands
    // beside it. `form: "pillar"` stands the dial over the name, for a stage that is tall but narrow. What does not fit
    // is left out whole, in this order: the micro-badges, the trace, then a temperature beside the name. The name
    // (`kicker`), the figure and the words "asleep" and "N GPUs" are never elided, and "asleep" is never left out:
    // `need()` tells the stage how wide the card must be for them, and the stage never gives it less (it changes the
    // arrangement instead). Only what the MACHINE names (a graphics card's model) may be shortened with an ellipsis,
    // and it is never dropped: beside a small dial it moves to the foot of the card when the figure's line is short.
    //
    // A machine with two or more graphics cards hands the card `lanes`: one line per card, each with its own small ring
    // and its own figures. Every card gets a lane; past four, the last line says how many more there are.
    //
    // STEADY: nothing here moves by itself and nothing eases. A new reading redraws the arc, the figure and the trace of
    // the card it belongs to, once, in the frame the pages under it redraw in; a reading that did not change redraws
    // nothing. (Round 3 eased every arc for 640 ms after each reading, which cost three to four times the base's frames.)
    component VitalCard: Item {
        id: vc
        objectName: "vitalCard"
        property string kicker: ""
        property string icon: "chip"
        property real frac: -1                       // 0..1 round the dial; under 0 = no reading yet (the dial rests)
        property string value: "—"
        property string unit: ""
        property string reading: ""                  // beside the posture light: a temperature, or what is left
        property bool keepReading: false             // the reading is a state ("asleep"), not a figure: it is never left out
        property color posture: Theme.swaOkMi
        property string name: ""                     // what the machine calls the part (one graphics card's model)
        property var badges: []
        property var lanes: []                       // [{ name, frac, load, temp, vram, posture }]: two or more = the lanes are drawn
        property string lanesNote: ""                // over the lanes: how many cards there are
        property string moreNote: ""                 // under the lanes that fit: how many more there are
        property var series: []                      // the last three minutes of the reading (0..100)
        property real meter: -1                      // where there is no series: a fill, 0..1, drawn as a bar
        property string form: "row"                  // "row": dial, then the words beside it · "pillar": dial over the words
        property bool current: false                 // this part's page is the one open
        signal tapped()
        signal menuWanted()
        readonly property bool twin: vc.lanes.length > 1
        readonly property bool pillar: vc.form === "pillar"
        readonly property bool lit: vcHov.hovered || vc.current || vc.activeFocus
        readonly property real shownFrac: Math.max(0, Math.min(1, vc.frac))
        readonly property string spoken: {
            if (!vc.twin)
                return vc.value + vc.unit + (vc.reading.length ? ", " + vc.reading : "") + (vc.name.length ? ", " + vc.name : "");
            var o = [];
            for (var i = 0; i < vc.lanes.length; i++)
                o.push([vc.lanes[i].name, vc.lanes[i].load, vc.lanes[i].temp, vc.lanes[i].vram].filter(function (t) { return t.length > 0; }).join(" "));
            return o.join(", ");
        }

        // ── the measures ──
        readonly property int padH: Theme.s5
        readonly property int padV: vc.height >= 92 ? 10 : Theme.s4
        function dialFor(h, form) {
            if (form === "pillar")
                return Math.max(56, Math.min(104, Math.floor(h - 20 - vcKicker.implicitHeight - Theme.s2 - vcReadFont.height - Theme.s3)));
            return Math.max(48, Math.min(120, Math.floor(h >= 92 ? h - 20 : h - 28)));
        }
        readonly property int dial: vc.dialFor(vc.height, vc.form)
        readonly property bool inside: vc.pillar || vc.dial >= 64          // the figure stands inside the dial
        readonly property int gapD: vc.inside ? Theme.s5 : Theme.s4
        readonly property real kickW: Math.ceil(vcKicker.implicitWidth)
        readonly property real readW: vc.reading.length ? Math.ceil(vcReading.implicitWidth) : 0
        readonly property real figW: Math.ceil(vcFigure.implicitWidth)
        // the lanes' columns: each as wide as its widest entry, so nothing in a column is ever cut
        function colW(key) {
            var m = 0;
            for (var i = 0; i < vc.lanes.length; i++)
                if (String(vc.lanes[i][key]).length)
                    m = Math.max(m, key === "load" ? vcLoadFont.advanceWidth(String(vc.lanes[i][key])) : vcNumFont.advanceWidth(String(vc.lanes[i][key])));
            return m > 0 ? Math.ceil(m) + 2 : 0;
        }
        readonly property real loadW: vc.colW("load")
        readonly property real tempW: vc.colW("temp")
        readonly property real vramW: vc.colW("vram")
        readonly property real nameWant: {                // the widest of the cards' names
            var m = 0;
            for (var i = 0; i < vc.lanes.length; i++)
                m = Math.max(m, vcNameFont.advanceWidth(String(vc.lanes[i].name)));
            return Math.ceil(m) + 2;
        }
        readonly property int nameLeast: 64               // a model name is never squeezed under this
        readonly property real nameWide: vc.name.length ? Math.ceil(vcNameFont.advanceWidth(vc.name)) + 2 : 0
        // pillar: the reading and the model's name share the line under the part's name, centred as one group
        readonly property real pillLead: vc.readW > 0 ? vc.readW + Theme.s3 : 0
        readonly property real pillNameW: Math.max(0, Math.min(vc.nameWide, vc.inner - vc.pillLead))
        readonly property real pillGroupW: vc.name.length ? vc.pillLead + vc.pillNameW : vc.readW
        readonly property real numsW: vc.loadW + (vc.tempW > 0 ? Theme.s3 + vc.tempW : 0)
        // the widest the "+N more" line can be (it counts at most every card), whatever the card's height is: the
        // stage sizes the card from this, and how many lanes fit follows from the size, never the other way round
        readonly property real moreW: vc.twin && vc.moreNote.length ? Math.ceil(vcNameFont.advanceWidth(vc.moreNote.arg(vc.lanes.length))) + 2 : 0
        // how wide the card must be so that its own words are whole, in a form and at a height
        function need(form, h) {
            if (vc.twin) {
                var head = vc.kickW;
                var lane = 22 + Theme.s3 + vc.nameLeast + Theme.s3 + vc.numsW;
                return 2 * vc.padH + Math.max(head, lane, 42 + Theme.s3 + vc.moreW);
            }
            var d = vc.dialFor(h, form);
            var nm = vc.name.length ? Math.min(vc.nameLeast, vc.nameWide) : 0;
            if (form === "pillar")
                return 2 * vc.padH + Math.max(d, vc.kickW, nm > 0 ? vc.pillLead + nm : vc.readW);
            return 2 * vc.padH + d + (d >= 64 ? Theme.s5 : Theme.s4) + (d >= 64 ? Math.max(vc.kickW, vc.readW, nm)
                                                                                   : Math.max(vc.kickW + (vc.keepReading && vc.readW > 0 ? Theme.s3 + vc.readW : 0), vc.figW, nm));
        }
        // the column of words beside the dial
        readonly property real colX: vc.padH + vc.dial + vc.gapD
        readonly property real colRoom: Math.max(0, vc.width - vc.colX - vc.padH)
        readonly property real inner: Math.max(0, vc.width - 2 * vc.padH)
        // beside-the-dial form: where the reading goes (beside the name, else beside the figure, else it is left out).
        // A part the machine names keeps the figure's line for that name: the name is never the one left out.
        readonly property bool readUp: vc.kickW + Theme.s3 + vc.readW <= vc.colRoom
        readonly property bool readDown: !vc.inside && !vc.readUp && vc.name.length === 0 && vc.figW + Theme.s3 + vc.readW <= vc.colRoom
        FontMetrics { id: vcNumFont; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }
        FontMetrics { id: vcLoadFont; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel }
        FontMetrics { id: vcNameFont; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.Medium }
        FontMetrics { id: vcReadFont; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption }

        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: vc.kicker + " " + vc.spoken
        Accessible.focusable: true
        Accessible.onPressAction: vc.tapped()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { vc.tapped(); ev.accepted = true; }
        }
        scale: vcTap.pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }

        HoverHandler { id: vcHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: vcTap; onTapped: vc.tapped() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: vc.menuWanted() }
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: vc.lit ? FaceKit.instLine : FaceKit.instLineSoft
            fill: vc.lit ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34)
        }
        // the light: a hairline along the top that fades out before the corners. It is there at rest, faintly (light
        // catching the glass's upper edge), and wakes under the pointer and on the open page.
        Rectangle {
            x: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: 1
            opacity: vcTap.pressed ? 1 : (vcHov.hovered ? 0.9 : (vc.current ? 0.6 : 0.22))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.mbA(0) }
                GradientStop { position: 0.5; color: Theme.mbA(0.72) }
                GradientStop { position: 1.0; color: Theme.mbA(0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }

        // ── THE DIAL ──
        Item {
            id: vcDial
            visible: !vc.twin
            width: vc.dial; height: vc.dial
            x: vc.pillar ? Math.round((vc.width - width) / 2) : vc.padH
            y: vc.pillar ? vc.padV : Math.round((vc.height - height) / 2)
            readonly property real lw: vc.dial >= 96 ? 6 : (vc.dial >= 64 ? 5 : 3)        // the fill's width
            readonly property real rr: vc.dial / 2 - (vc.dial >= 64 ? 8 : 6)              // the fill's radius
            readonly property real pool: 2 * Math.round(vcDial.rr - vcDial.lw / 2 - (vc.dial >= 64 ? 5 : 3))
            // the ground the dial stands on: a pool of velvet plum lit from above (the one Mail's crest and Calendar's
            // today stand on), gone before it meets the ring
            Rectangle {
                anchors.centerIn: parent
                width: vcDial.pool; height: vcDial.pool; radius: vcDial.pool / 2
                antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, vc.lit ? 0.96 : 0.78) }
                    GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, vc.lit ? 0.30 : 0.16) }
                }
            }
            // the light on the pool's upper rim: glass has an edge, and the edge that faces the light shows it
            FaceArc {
                visible: vc.dial >= 64
                anchors.fill: parent
                r: vcDial.pool / 2; lw: 1
                a0: 205; sweep: 130
                frac: 1
                on: Theme.mbA(vc.lit ? 0.34 : 0.20)
                off: Theme.mbA(0)
                capStyle: ShapePath.RoundCap
            }
            // the bezel: a fine run of ticks outside the ring, the way an instrument's scale is cut, and on the larger
            // dials a longer tick at every third
            FaceArc {
                anchors.fill: parent
                r: vc.dial / 2 - 1; lw: 2
                a0: 135; sweep: 270
                n: 27; gapDeg: 7
                frac: 1
                on: Theme.mbA(vc.lit ? 0.30 : 0.16)
                off: Theme.mbA(0)
            }
            FaceArc {
                visible: vc.dial >= 64
                anchors.fill: parent
                r: vc.dial / 2 - 2; lw: 4
                a0: 135; sweep: 270
                n: 9; gapDeg: 28
                frac: 1
                on: Theme.mbA(vc.lit ? 0.46 : 0.28)
                off: Theme.mbA(0)
            }
            FaceArc {
                id: vcArc
                anchors.fill: parent
                r: vcDial.rr; lw: vcDial.lw
                a0: 135; sweep: 270
                frac: vc.shownFrac
                on: vc.posture
                off: Theme.mbA(vc.lit ? 0.22 : 0.12)
                glow: vc.lit ? 0.24 : 0.12
                capStyle: ShapePath.RoundCap
            }
            // the peak hold: the highest reading of the last three minutes, marked on the scale
            Rectangle {
                id: vcPeak
                readonly property real peak: {
                    var m = -1, s = vc.series || [];
                    for (var i = 0; i < s.length; i++)
                        m = Math.max(m, Number(s[i]));
                    return m;
                }
                readonly property real ang: (135 + 270 * Math.max(0, Math.min(1, vcPeak.peak / 100))) * Math.PI / 180
                visible: vc.dial >= 64 && vcPeak.peak >= 0 && (vc.series || []).length > 1
                width: 2; height: vcDial.lw + 5
                antialiasing: true
                color: Theme.mbA(vc.lit ? 0.80 : 0.56)
                x: vcDial.width / 2 + vcDial.rr * Math.cos(vcPeak.ang) - width / 2
                y: vcDial.height / 2 + vcDial.rr * Math.sin(vcPeak.ang) - height / 2
                rotation: 135 + 270 * Math.max(0, Math.min(1, vcPeak.peak / 100)) + 90
            }
            // the point of light at the end of the fill: it stands where the reading stands
            Rectangle {
                id: vcJewel
                readonly property real ang: (135 + 270 * vc.shownFrac) * Math.PI / 180
                readonly property real size: vc.dial >= 64 ? 7 : 5
                visible: vc.frac >= 0
                x: vcDial.width / 2 + vcDial.rr * Math.cos(vcJewel.ang) - width / 2
                y: vcDial.height / 2 + vcDial.rr * Math.sin(vcJewel.ang) - height / 2
                width: vcJewel.size; height: vcJewel.size; radius: vcJewel.size / 2
                antialiasing: true
                color: Theme.mbA(vc.lit ? 1 : 0.86)
                Rectangle {
                    anchors.centerIn: parent
                    width: 2 * vcJewel.size + 1; height: width; radius: width / 2
                    antialiasing: true
                    color: Theme.soften(vc.posture, vc.lit ? 0.30 : 0.18)
                }
            }
            // T-0171: the drive is a device and is drawn as one (the processor, memory and graphics have no drawing yet)
            LookIcons.Art { id: vcArt; visible: vcArt.drawn && !vc.inside; anchors.centerIn: parent; size: 18; bare: true; name: vc.icon === "disk" ? "drive-harddisk" : "" }
            NyxIcon {
                visible: !vc.inside && !vcArt.drawn
                anchors.centerIn: parent
                name: vc.icon; size: 16
                color: vc.lit ? Theme.swaTextValue : FaceKit.instMuted
            }
            // the figure inside the dial (a dial of 64 px and up)
            Column {
                visible: vc.inside
                anchors.centerIn: parent
                anchors.verticalCenterOffset: vc.dial >= 96 ? 4 : 3
                spacing: 0
                Text {
                    id: vcIn
                    objectName: "vFigure"
                    anchors.horizontalCenter: parent.horizontalCenter
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: vc.value
                    color: Theme.swaTextValue
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: vc.dial >= 96 ? Theme.tDisplay : Theme.tTitle
                    font.weight: Theme.swaHeroW(Font.Medium)
                }
                Text {
                    objectName: "vFigure"
                    anchors.horizontalCenter: parent.horizontalCenter
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: vc.unit
                    visible: vc.unit.length > 0
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: vc.dial >= 96 ? Theme.tCaption : Theme.tMicro
                }
            }
        }

        // ── THE NAME of the part: ours, whole, always ──
        Text {
            id: vcKicker
            objectName: "vKicker"
            x: vc.twin ? vc.padH : (vc.pillar ? Math.round((vc.width - width) / 2) : vc.colX)
            y: vc.pillar && !vc.twin ? vcDial.y + vcDial.height + Theme.s2 : vc.padV
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: vc.kicker
            color: vc.lit ? FaceKit.instMuted : FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
        }
        // the posture light and the readout: beside the name where it fits, else beside the figure, else under the name
        // (figure-in-dial and pillar), else it is left out whole
        Row {
            id: vcReading
            readonly property bool under: vc.inside && !vc.pillar && !vc.readUp
            visible: vc.reading.length > 0 && !vc.twin
                     && (vc.pillar || vc.readUp || vc.readDown || (vcReading.under && vc.readW <= vc.colRoom))
            x: vc.pillar ? Math.round((vc.width - vc.pillGroupW) / 2)
                         : (vc.readUp || vc.readDown ? vc.width - vc.padH - width : vc.colX)
            y: vc.pillar ? vcKicker.y + vcKicker.height + Theme.s1
                         : (vc.readUp ? vcKicker.y + Math.round((vcKicker.height - height) / 2)
                                      : (vc.readDown ? vcFigure.y + vcFigure.height - height - Theme.s1 : vcKicker.y + vcKicker.height + Theme.s2))
            spacing: Theme.s2
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                visible: vc.frac >= 0
                color: vc.posture
                Rectangle {                                   // its soft halo: the same light, wider and faint
                    anchors.centerIn: parent
                    width: 12; height: 12; radius: 6
                    color: Theme.soften(vc.posture, 0.18)
                }
            }
            Text {
                objectName: "vReading"
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: vc.reading
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
            }
        }
        // the figure beside a small dial
        Row {
            id: vcFigure
            visible: !vc.twin && !vc.inside
            x: vc.colX
            y: Theme.s8
            spacing: Theme.s1
            Text {
                id: vcValue
                objectName: "vFigure"
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: vc.value
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tTitle
                font.weight: Theme.swaHeroW(Font.Medium)
            }
            Text {
                objectName: "vFigure"
                anchors.baseline: vcValue.baseline
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: vc.unit
                visible: vc.unit.length > 0
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
        }
        // ── what the part IS: the machine's own name for it, then the micro-badges ──
        // The name is the machine's (a graphics card's model): it may end in an ellipsis where the card is narrow, it is
        // never left out. The badges are shown whole or not at all.
        Item {
            id: vcDetail
            // beside a small dial this is the room right of the figure, and where the name does not read whole there it
            // is the foot of the card (the trace gives way to the name) · beside a large one, the lines under the
            // reading · in a pillar, the rest of the reading's line
            readonly property bool foot: !vc.inside && vc.name.length > 0 && vc.nameWide > vc.width - vc.padH - (vc.colX + vc.figW + Theme.s3)
            readonly property real topY: vc.inside ? (vcReading.visible && vcReading.under ? vcReading.y + vcReading.height : vcKicker.y + vcKicker.height) + Theme.s2
                                                  : (vcDetail.foot ? vc.height - vc.padV - 16 : vcFigure.y + vcFigure.height - 18 - Theme.s1)
            readonly property real leftX: (vc.inside || vcDetail.foot) ? vc.colX : vc.colX + vc.figW + Theme.s3
            readonly property real rightX: vc.width - vc.padH - (!vc.inside && vc.readDown ? vc.readW + Theme.s3 : 0)
            visible: !vc.twin && (vc.pillar ? vc.name.length > 0 : width >= 28)
            x: vc.pillar ? Math.round((vc.width - vc.pillGroupW) / 2) + vc.pillLead : vcDetail.leftX
            y: vc.pillar ? vcKicker.y + vcKicker.height + Theme.s1 : vcDetail.topY
            width: vc.pillar ? vc.pillNameW : Math.max(0, vcDetail.rightX - vcDetail.leftX)
            height: vc.pillar ? vcReadFont.height
                              : (vc.inside ? (vc.name.length ? vcName.height + Theme.s1 : 0) + (vcBadgeRow.visible ? 18 : 0) : 18)
            Text {
                id: vcName
                objectName: "vName"
                visible: vc.name.length > 0
                // beside a small dial: right-aligned on the figure's line, left of the badges when both fit whole ·
                // beside a large one: its own line (two, where the card is tall)
                readonly property real want: vc.nameWide
                readonly property bool withBadges: !vc.inside && !vcDetail.foot && vcBadgeRow.width > 0 && vcName.want + Theme.s3 + vcBadgeRow.width <= vcDetail.width
                width: Math.max(0, vc.inside ? parent.width : parent.width - (vcName.withBadges ? vcBadgeRow.width + Theme.s3 : 0))
                y: vc.inside && !vc.pillar ? 0 : Math.round((parent.height - height) / 2)
                horizontalAlignment: (vc.inside || vcDetail.foot) ? Text.AlignLeft : Text.AlignRight
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: vc.name
                color: vc.lit ? Theme.swaTextValue : FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Font.Medium
                elide: Text.ElideRight
                wrapMode: vc.inside && !vc.pillar && vc.height >= 124 ? Text.Wrap : Text.NoWrap
                maximumLineCount: vc.inside && !vc.pillar && vc.height >= 124 ? 2 : 1
            }
            Row {
                id: vcBadgeRow
                // under the name beside a large dial (when the trace still has its room); right of the figure beside a small one
                visible: vc.pillar ? false
                                   : (vc.inside ? (vc.height - vc.padV - (vcDetail.topY + (vc.name.length ? vcName.height + Theme.s1 : 0) + 18) >= 22)
                                                : (vc.name.length === 0 || vcName.withBadges))
                x: vc.inside ? 0 : parent.width - width
                y: vc.inside ? (vc.name.length ? vcName.height + Theme.s1 : 0) : 0
                spacing: Theme.s2
                Repeater {
                    // one pill a badge, kept from reading to reading: a badge whose words change (the clock speed)
                    // changes its words, the pills are not made again
                    model: vc.badges.length
                    delegate: Rectangle {
                        id: vcBadge
                        required property int index
                        readonly property string modelData: vcBadge.index < vc.badges.length ? String(vc.badges[vcBadge.index]) : ""
                        // a badge is shown whole or not at all (never cut)
                        opacity: (vc.inside ? vcBadge.x + vcBadge.width <= vcDetail.width + 0.5 : vcBadgeRow.x + vcBadge.x >= -0.5) ? 1 : 0
                        width: vcBadgeText.implicitWidth + 2 * Theme.s3
                        height: 18
                        radius: 9
                        color: Theme.mbA(0)          // a clear pill: the rim alone (this file writes no colour out by hand)
                        border.width: 1
                        border.color: Theme.mbA(vc.lit ? 0.26 : 0.14)
                        Text {
                            id: vcBadgeText
                            objectName: "vBadge"
                            anchors.centerIn: parent
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: vcBadge.modelData
                            color: vc.lit ? Theme.swaTextValue : FaceKit.instMuted
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tMicro
                        }
                    }
                }
            }
        }
        // the trace: the last three minutes of the reading, drawn along the foot of the card in the posture's colour.
        // It is redrawn when a reading arrives and at no other time. A part with no history (the disk) shows how full
        // it is as a bar in the same place.
        Item {
            id: vcFoot
            readonly property real topY: vc.inside ? Math.max(vcDetail.visible ? vcDetail.y + vcDetail.height : 0,
                                                             vcReading.visible ? vcReading.y + vcReading.height : 0,
                                                             vcKicker.y + vcKicker.height) + Theme.s2
                                                  : vc.height - Theme.s3 - 10
            visible: !vc.twin && !vc.pillar && !vcDetail.foot && height >= 10 && width >= 48      // a trace too short to read is left out
            x: vc.colX
            y: vc.inside ? vc.height - vc.padV - height : vcFoot.topY
            width: vc.colRoom
            height: vc.inside ? Math.max(0, Math.min(56, vc.height - vc.padV - vcFoot.topY)) : 10
            SetSpark {
                id: vcTrace
                anchors.fill: parent
                visible: !!vc.series && vc.series.length > 1
                opacity: vc.lit ? 0.95 : 0.6
                values: vc.series
                lo: 0; hi: 100
                lineWidth: 1.25
                on: vc.posture
            }
            // T-0191: in the black-glass look the bar is the one meter fill, wine into copper, and red only when the reading
            // is really wrong (it was one flat fill in the posture's colour, so a drive at 80 % was a flat amber bar)
            MbBar {
                visible: Theme.mxBleed && !vcTrace.visible && vc.meter >= 0
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom; anchors.bottomMargin: 2
                height: 3; trackH: 3; knob: false
                value: Math.max(0, Math.min(1, vc.meter))
                meter: true; full: Qt.colorEqual(vc.posture, Theme.swaDangerMi)
                opacity: vc.lit ? 1 : 0.8
            }
            Rectangle {                                       // the bar: a hairline channel, and the fill in the posture's colour
                visible: !Theme.mxBleed && !vcTrace.visible && vc.meter >= 0
                anchors.left: parent.left; anchors.right: parent.right
                anchors.bottom: parent.bottom; anchors.bottomMargin: 2
                height: 3; radius: 1.5
                color: Theme.mbA(vc.lit ? 0.18 : 0.12)
                Rectangle {
                    width: Math.round(parent.width * Math.max(0, Math.min(1, vc.meter)))
                    height: parent.height; radius: 1.5
                    color: vc.posture
                    opacity: vc.lit ? 1 : 0.8
                }
            }
        }

        // ── THE LANES: one graphics card a line, and every figure on a line is that card's own ──
        Text {
            id: vcLanesNote
            objectName: "vState"
            visible: vc.twin && vc.lanesNote.length > 0 && vc.kickW + Theme.s3 + implicitWidth <= vc.inner
            x: vc.width - vc.padH - width
            y: vcKicker.y + Math.round((vcKicker.height - height) / 2)
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: vc.lanesNote
            color: FaceKit.instMuted
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
        }
        Column {
            id: vcLanes
            visible: vc.twin
            x: vc.padH
            y: vcKicker.y + vcKicker.height + Theme.s2
            width: vc.inner
            readonly property real room: Math.max(0, vc.height - vc.padV + 2 - y)
            // a lane for every card; past four (or past the room), the last line says how many more
            readonly property int fit: Math.max(1, Math.floor(vcLanes.room / 20))
            readonly property int shown: vc.lanes.length <= Math.min(4, vcLanes.fit) ? vc.lanes.length : Math.max(1, Math.min(4, vcLanes.fit) - 1)
            readonly property int rows: vcLanes.shown + (vcLanes.shown < vc.lanes.length ? 1 : 0)
            readonly property int laneH: Math.max(20, Math.min(52, Math.floor(vcLanes.room / Math.max(1, vcLanes.rows))))
            // two lines a lane (the name over its figures) where the lane is tall enough; else one line
            readonly property bool two: vcLanes.laneH >= 34
            readonly property real arc: vcLanes.two ? Math.min(42, vcLanes.laneH - 6) : Math.min(24, vcLanes.laneH - 2)
            // one line: the model's name takes what the figures leave; the memory column is the first to go
            readonly property real oneRoom: vc.inner - vcLanes.arc - Theme.s3 - Theme.s3 - vc.numsW
            readonly property bool vramOn: vc.vramW > 0 && (vcLanes.two ? vcLanes.arc + Theme.s3 + vc.numsW + Theme.s4 + vc.vramW <= vc.inner
                                                                       : vcLanes.oneRoom - Theme.s3 - vc.vramW >= Math.min(vc.nameWant, 112))
            spacing: 0
            Repeater {
                // one lane a card, kept from reading to reading: a new reading changes a lane's figures and its arc,
                // the lanes are not made again
                model: vc.twin ? vcLanes.shown : 0
                delegate: Item {
                    id: lane
                    required property int index
                    readonly property var modelData: lane.index < vc.lanes.length ? vc.lanes[lane.index] : ({ name: "", frac: -1, load: "", temp: "", vram: "", posture: vc.posture })
                    width: vcLanes.width
                    height: vcLanes.laneH
                    Rectangle {                                   // the lane's own small pool of velvet plum
                        anchors.centerIn: laneArc
                        width: Math.round(vcLanes.arc * 0.5); height: width; radius: width / 2
                        antialiasing: true
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.78) }
                            GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.16) }
                        }
                    }
                    FaceArc {
                        id: laneArc
                        anchors.verticalCenter: parent.verticalCenter
                        width: vcLanes.arc; height: vcLanes.arc
                        r: vcLanes.arc / 2 - 2.5; lw: vcLanes.arc >= 30 ? 3 : 2.5
                        a0: 135; sweep: 270
                        frac: Math.max(0, Math.min(1, Number(lane.modelData.frac)))
                        on: lane.modelData.posture
                        off: Theme.mbA(vc.lit ? 0.22 : 0.12)
                        glow: vc.lit ? 0.24 : 0.12
                        capStyle: ShapePath.RoundCap
                    }
                    Text {
                        id: laneName
                        objectName: "vName"
                        x: vcLanes.arc + Theme.s3
                        y: vcLanes.two ? Math.round(lane.height / 2 - height) + 1 : Math.round((lane.height - height) / 2)
                        width: Math.max(0, vcLanes.two ? lane.width - x : laneNums.x - Theme.s3 - x)
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: String(lane.modelData.name)
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Row {
                        id: laneNums
                        x: vcLanes.two ? laneName.x : lane.width - width
                        y: vcLanes.two ? Math.round(lane.height / 2) + 1 : Math.round((lane.height - height) / 2)
                        spacing: vcLanes.two ? Theme.s4 : Theme.s3
                        Text {
                            objectName: "vFigure"
                            width: vc.loadW
                            horizontalAlignment: vcLanes.two ? Text.AlignLeft : Text.AlignRight
                            anchors.baseline: laneTemp.baseline
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: String(lane.modelData.load)
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                        }
                        Text {
                            id: laneTemp
                            objectName: "vState"
                            visible: vc.tempW > 0
                            width: vc.tempW
                            horizontalAlignment: vcLanes.two ? Text.AlignLeft : Text.AlignRight
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: String(lane.modelData.temp)
                            color: FaceKit.instMuted
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tCaption
                        }
                        Text {
                            objectName: "vFigure"
                            visible: vcLanes.vramOn
                            width: vc.vramW
                            horizontalAlignment: vcLanes.two ? Text.AlignLeft : Text.AlignRight
                            anchors.baseline: laneTemp.baseline
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: String(lane.modelData.vram)
                            color: vc.lit ? FaceKit.instMuted : FaceKit.instDim
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tCaption
                        }
                    }
                }
            }
            Item {
                width: vcLanes.width
                height: vcLanes.laneH
                visible: vcLanes.shown < vc.lanes.length
                Text {
                    id: vcMore
                    objectName: "vState"
                    x: vcLanes.arc + Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: vc.moreNote.length && vcLanes.shown < vc.lanes.length ? vc.moreNote.arg(vc.lanes.length - vcLanes.shown) : ""
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                }
            }
        }
        FocusRing { anchors.fill: parent; radius: Theme.r1; active: vc.activeFocus }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.preferredWidth: 196
            Layout.maximumWidth: 196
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
                        text: qsTr("HARDWARE")
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill {
                        // "live" is a claim: it stands only while good samples are arriving. A snapshot that
                        // stopped answering says "stalled" (old numbers on show) or "not reading" (never any).
                        text: win.anyFailed ? qsTr("mismatch")
                            : (win.anyPending || HardwareCaps.busy ? qsTr("pending")
                            : (win.snapFailed ? (win.snapLoaded ? qsTr("stalled") : qsTr("not reading"))
                            : (win.snapLoaded ? qsTr("live") : qsTr("reading…"))))
                        level: (win.anyFailed || win.snapFailed) ? 1 : ((win.anyPending || HardwareCaps.busy) ? 1 : 0)
                    }
                }
                AppField {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    Layout.bottomMargin: Theme.s2
                    hint: qsTr("Search  (Ctrl+F)")
                    onEdited: function (t) { win.query = t; }
                    input.Keys.onEscapePressed: function (e) {
                        if (searchField.text.length) { searchField.text = ""; win.query = ""; }
                        else win.focusContent();
                        e.accepted = true;
                    }
                    input.Keys.onDownPressed: function (e) { if (win.searchOn) { win.searchPage.hitList.forceActiveFocus(); win.searchSel = Math.min(win.hits.length - 1, 0); } e.accepted = true; }
                    input.Keys.onReturnPressed: function (e) { if (win.searchOn && win.hits.length) win.openHit(win.hits[0]); e.accepted = true; }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                Flickable {
                    id: tabFlick
                    anchors.fill: parent
                    clip: true
                    contentWidth: width
                    contentHeight: tabCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: tabCol
                        width: parent.width
                        spacing: 0
                        Repeater {
                            model: win.tabs
                            HwTabChip { win: win;
                                required property var modelData
                                required property int index
                                tid: modelData.id
                                label2: modelData.label
                                count: modelData.id === "Devices" && win.problems > 0 ? String(win.problems)
                                     : (modelData.id === "Drivers" && win.kern.pending ? "!" : "")
                            }
                        }
                    }
                }
                ScrollRail { flick: tabFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.rightMargin: -Theme.s4 }
                HwRail {
                    win: win
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.s4
                    height: Math.max(0, parent.height - tabCol.implicitHeight - Theme.s8)
                    visible: height >= 58
                }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    spacing: Theme.s2
                    HwIceBtn {
                        Layout.fillWidth: true
                        primary: true
                        text: repProc.running || repCopy.running ? qsTr("Working…") : qsTr("Export report")
                        onTapped: win.exportMenu()
                    }
                    HwIceBtn {
                        text: qsTr("Copy")
                        onTapped: win.copyReport()
                    }
                }
                // The last saved report: open it, drag it into a chat or a mail, right-click for more.
                Item {
                    id: lastRep
                    Layout.fillWidth: true
                    implicitHeight: 30
                    visible: win.lastReport.length > 0
                    HoverHandler { id: lrHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onDoubleTapped: win.openPath(win.lastReport) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.reportMenu() }
                    Item {
                        id: lrDrag
                        width: 1
                        height: 1
                        Drag.dragType: Drag.Automatic
                        Drag.supportedActions: Qt.CopyAction
                        Drag.proposedAction: Qt.CopyAction
                        Drag.active: lrDragH.active
                        Drag.mimeData: ({ "text/uri-list": win.fileUri(win.lastReport) + "\r\n", "text/plain": win.lastReport })
                        Drag.onDragFinished: { lrDrag.x = 0; lrDrag.y = 0; }
                    }
                    DragHandler { id: lrDragH; target: lrDrag; dragThreshold: 8 }
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        plain: true; hot: lrHov.hovered
                        anchors.fill: parent
                        radius: 5
                        color: lrHov.hovered ? FaceKit.instWashHot : FaceKit.instWash
                        border.width: 1
                        border.color: FaceKit.instLineSoft
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s3
                        anchors.rightMargin: Theme.s3
                        spacing: Theme.s3
                        GlyphIcon { size: 13; name: "note"; color: FaceKit.instAcc }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: String(win.lastReport).replace(/^.*\//, "")
                            color: Theme.swaTextValue
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            elide: Text.ElideMiddle
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.note.length > 0
                    textFormat: Text.PlainText
                    text: win.note
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    clip: true
                    maximumLineCount: 3
                }
            }
        }

        Item {
            id: stageHost
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ══ THE VITALS STAGE (T-0103) ═════════════════════════════════════════════════════
            // The centre-piece over every page: processor, graphics, memory and storage as four instruments, each in
            // the colour of its posture (cool, warm, alert: the look's own three lights), with what the part is beside
            // it. It stays put while the pages change under it, so the machine's vital signs are in view from Devices,
            // Drivers or Sensors as well.
            //
            // IT TAKES THE ROOM THE WINDOW HAS. In a window too short for it (a small laptop) it steps aside and the
            // pages have the whole height, as before. From there it is 76 px tall, and every further pixel of height
            // the window has beyond what the Overview needs goes to the stage, up to 148: the dials grow from 48 px to
            // 120 and the figures move inside them.
            //
            // ITS OWN NAMES ARE NEVER CUT, in any language. Each card says how wide it must be for its words
            // (VitalCard.need), measured from the words themselves, and the stage picks the first arrangement in which
            // every card has that much: one row at the full height · four pillars (the dial over the name: tall and
            // narrow) · one row at the small height · two rows of two. A card is never given less than it needs.
            Item {
                id: vitalsStage
                objectName: "vitalsStage"
                readonly property real availW: stageHost.width
                readonly property real availH: stageHost.height
                readonly property int gap: Theme.s4
                readonly property var cards: [vitCpu, vitGpu, vitMem, vitDisk]
                // a machine with two graphics cards or more gives each a lane on the Graphics card: the card is as tall
                // as its lanes need (every card is listed; past four, the last line says how many more)
                readonly property int laneCount: win.gpuLanes.length > 1 ? Math.min(4, win.gpuLanes.length) : 0
                readonly property int smallH: Math.max(76, vitalsStage.laneCount ? 30 + 22 * vitalsStage.laneCount : 0)
                // the Overview under the stage needs 756 px (its head, the machine and its three lists) and a gap; a
                // narrow one, whose facts wrap onto more lines, says how much more (HwOverview.needTall)
                readonly property int pageNeed: Math.max(756, Math.ceil(hwOverview.needTall))
                readonly property int fullH: vitalsStage.availH < 640 ? 0
                                           : Math.max(vitalsStage.smallH, Math.min(148, Math.floor(vitalsStage.availH - vitalsStage.pageNeed - vitalsStage.gap)))
                // a graphics card's name is long, so the Graphics card takes half as much room again where there is room to share
                readonly property var weights: [1, win.gpuRows.length > 0 ? 1.5 : 1, 1, 1]
                // ROOM FOR THE PLANET (T-0319): the sky behind the corner (AppWindow) shows between Memory and Storage, as it does
                // between the tools of Files. Only in one row, and only where every card still has the width its words need. In
                // a window of the usual size the Graphics card gives the room (its lanes leave out the memory column).
                readonly property var skyWeights: [190, win.gpuRows.length > 0 ? 233 : 206, 206, 205]
                readonly property int skyGap: {
                    if (!win.skyOn || (vitalsStage.form !== "row" && vitalsStage.form !== "small") || vitalsStage.availW < 900) return 0;
                    const w = vitalsStage.skyWeights, n = vitalsStage.needs("row", vitalsStage.cardH, [0, 1, 2, 3]), room = 86, total = vitalsStage.availW - 3 * vitalsStage.gap - room;
                    let sum = 0;
                    for (let i = 0; i < 4; i++) sum += w[i];
                    for (let i = 0; i < 4; i++) if (total * w[i] / sum < n[i]) return 0;
                    return room;
                }
                // how far the planet stands from its usual place, so that it is in the middle of that room (win.sky)
                readonly property int skyShift: vitalsStage.skyGap > 0 ? Math.round(130 - (Theme.s5 + Theme.s4 + vitalsStage.cardW(3) + vitalsStage.gap / 2 + vitalsStage.skyGap / 2)) : 0
                function needs(form, h, idx) {
                    var o = [];
                    for (var i = 0; i < idx.length; i++)
                        o.push(Math.ceil(vitalsStage.cards[idx[i]].need(form, h)));
                    return o;
                }
                function fits(form, h, idx) {
                    var n = vitalsStage.needs(form, h, idx), sum = 0;
                    for (var i = 0; i < n.length; i++)
                        sum += n[i];
                    return sum + (n.length - 1) * vitalsStage.gap <= vitalsStage.availW;
                }
                readonly property string form: {
                    if (vitalsStage.fullH <= 0 || vitalsStage.availW <= 0)
                        return "none";
                    if (vitalsStage.fits("row", vitalsStage.fullH, [0, 1, 2, 3]))
                        return "row";
                    if (vitalsStage.fullH >= 116 && vitalsStage.fits("pillar", vitalsStage.fullH, [0, 1, 2, 3]))
                        return "pillar";
                    if (vitalsStage.fullH > vitalsStage.smallH && vitalsStage.fits("row", vitalsStage.smallH, [0, 1, 2, 3]))
                        return "small";
                    // two rows of two take a second card's height from the page: only where the Overview under them keeps
                    // every line of its short form (HwOverview.needFlat). In a window shorter than that the stage steps aside.
                    return vitalsStage.availH - 2 * (vitalsStage.smallH + vitalsStage.gap) >= Math.ceil(hwOverview.needFlat) ? "grid" : "none";
                }
                readonly property bool stacked: vitalsStage.form === "grid"
                readonly property int cardH: (vitalsStage.form === "row" || vitalsStage.form === "pillar") ? vitalsStage.fullH : vitalsStage.smallH
                readonly property string cardForm: vitalsStage.form === "pillar" ? "pillar" : "row"
                // The widths of the cards of one row: each its need, and what is left over shared out. Where an even
                // share (the Graphics card half as wide again) already gives every card its need, that is used: the
                // cards then line up the same in every language.
                function share(idx) {
                    var n = vitalsStage.needs(vitalsStage.cardForm, vitalsStage.cardH, idx), total = vitalsStage.availW - (idx.length - 1) * vitalsStage.gap - vitalsStage.skyGap;
                    var sumN = 0, sumW = 0, i, even = true, out = [], used = 0;
                    for (i = 0; i < idx.length; i++) { sumN += n[i]; sumW += vitalsStage.weights[idx[i]]; }
                    for (i = 0; i < idx.length; i++)
                        if (total * vitalsStage.weights[idx[i]] / sumW < n[i])
                            even = false;
                    var spare = Math.max(0, total - sumN);
                    for (i = 0; i < idx.length; i++) {
                        var w = even ? total * vitalsStage.weights[idx[i]] / sumW : n[i] + spare * vitalsStage.weights[idx[i]] / sumW;
                        w = i === idx.length - 1 ? total - used : Math.floor(w);
                        out.push(Math.max(0, w));
                        used += w;
                    }
                    // with the planet between them, Storage grows no wider than its words: the planet stays in the corner
                    if (vitalsStage.skyGap > 0 && idx.length === 4 && out[3] > 290) {
                        const more = Math.floor((out[3] - Math.max(290, n[3])) / 3);
                        for (i = 0; i < 3; i++) out[i] += more;
                        out[3] -= 3 * more;
                    }
                    return out;
                }
                // the same row with the planet in it, in a window of the usual size (skyGap has seen that every card keeps its need)
                function skyShare() {
                    const w = vitalsStage.skyWeights, total = vitalsStage.availW - 3 * vitalsStage.gap - vitalsStage.skyGap, sum = w[0] + w[1] + w[2] + w[3];
                    const a = [0, 1, 2].map(i => Math.floor(total * w[i] / sum));
                    return a.concat(total - a[0] - a[1] - a[2]);
                }
                readonly property var rowA: vitalsStage.form === "none" ? [0, 0, 0, 0] : vitalsStage.skyGap > 0 && vitalsStage.availW < 1100 ? vitalsStage.skyShare()
                                          : vitalsStage.share(vitalsStage.stacked ? [0, 1] : [0, 1, 2, 3])
                readonly property var rowB: vitalsStage.stacked ? vitalsStage.share([2, 3]) : []
                function cardX(i) {
                    var row = (vitalsStage.stacked && i >= 2) ? vitalsStage.rowB : vitalsStage.rowA, k = (vitalsStage.stacked && i >= 2) ? i - 2 : i, x = 0;
                    for (var j = 0; j < k; j++)
                        x += row[j] + vitalsStage.gap;
                    return i === 3 && !vitalsStage.stacked ? x + vitalsStage.skyGap : x;
                }
                function cardW(i) { return (vitalsStage.stacked && i >= 2) ? vitalsStage.rowB[i - 2] : vitalsStage.rowA[i]; }
                function cardY(i) { return (vitalsStage.stacked && i >= 2) ? vitalsStage.cardH + vitalsStage.gap : 0; }
                visible: vitalsStage.form !== "none"
                width: stageHost.width
                height: vitalsStage.form === "none" ? 0 : (vitalsStage.stacked ? 2 * vitalsStage.cardH + vitalsStage.gap : vitalsStage.cardH)
                VitalCard {
                    id: vitCpu
                    x: vitalsStage.cardX(0); y: vitalsStage.cardY(0); width: vitalsStage.cardW(0); height: vitalsStage.cardH
                    form: vitalsStage.cardForm
                    kicker: qsTr("CPU").toUpperCase()
                    icon: "chip"
                    frac: win.hasValue(win.cpu.pct) ? Number(win.cpu.pct) / 100 : -1
                    value: win.hasValue(win.cpu.pct) ? Number(win.cpu.pct).toFixed(0) : "—"
                    unit: win.hasValue(win.cpu.pct) ? "%" : ""
                    reading: win.cpuTemp ? win.tempText(win.cpuTemp.c) : ""
                    posture: win.postureOf("heat", win.cpuTemp ? win.cpuTemp.c : null)
                    badges: win.cpuBadges
                    series: win.hist.cpu || []
                    current: win.view === "CPU"
                    onTapped: { win.query = ""; win.tab = "CPU"; }
                    onMenuWanted: win.copyMenu(kicker, value + (unit.length ? " " + unit : "") + (reading.length ? " · " + reading : ""))
                }
                VitalCard {
                    id: vitGpu
                    // every figure on this card is one graphics card's own (win.gpuDeck): the headline card's when there
                    // is one dial, a lane per card when the machine has two or more
                    readonly property var head: win.gpuHead
                    x: vitalsStage.cardX(1); y: vitalsStage.cardY(1); width: vitalsStage.cardW(1); height: vitalsStage.cardH
                    form: vitalsStage.cardForm
                    kicker: qsTr("Graphics").toUpperCase()
                    icon: "display"
                    lanes: win.gpuLanes.length > 1 ? win.gpuLanes : []
                    lanesNote: qsTr("%1 GPUs").arg(win.gpuRows.length)
                    moreNote: qsTr("+%1 more")
                    frac: !vitGpu.head ? -1 : (vitGpu.head.asleep ? 0 : (vitGpu.head.util >= 0 ? vitGpu.head.util / 100 : -1))
                    value: !vitGpu.head ? "—" : (vitGpu.head.asleep ? "0" : (vitGpu.head.util >= 0 ? vitGpu.head.util.toFixed(0) : "—"))
                    unit: vitGpu.head && (vitGpu.head.asleep || vitGpu.head.util >= 0) ? "%" : ""
                    keepReading: !!vitGpu.head && vitGpu.head.asleep
                    reading: vitGpu.twin || !vitGpu.head ? "" : (vitGpu.head.asleep ? qsTr("asleep") : (vitGpu.head.temp >= 0 ? win.tempText(vitGpu.head.temp) : ""))
                    posture: win.gpuPosture(vitGpu.head)
                    name: win.gpuName
                    badges: win.gpuBadges
                    series: vitGpu.head ? (win.hist["gpu:" + vitGpu.head.slot] || []) : []
                    current: win.view === "Graphics"
                    onTapped: { win.query = ""; win.tab = "Graphics"; }
                    onMenuWanted: win.copyMenu(kicker, vitGpu.twin ? vitGpu.spoken : value + (unit.length ? " " + unit : "") + (reading.length ? " · " + reading : "") + (name.length ? " · " + name : ""))
                }
                VitalCard {
                    id: vitMem
                    x: vitalsStage.cardX(2); y: vitalsStage.cardY(2); width: vitalsStage.cardW(2); height: vitalsStage.cardH
                    form: vitalsStage.cardForm
                    kicker: qsTr("Memory").toUpperCase()
                    icon: "layers"
                    frac: win.mem.total ? Number(win.mem.pct) / 100 : -1
                    value: win.mem.total ? String(Math.round(win.mem.pct)) : "—"
                    unit: win.mem.total ? "%" : ""
                    reading: win.mem.total ? (Number(win.mem.used) / 1073741824).toFixed(1) + " GiB" : ""
                    posture: win.postureOf("fill", win.mem.pct)
                    badges: win.memBadges
                    series: win.hist.mem || []
                    current: win.view === "Memory"
                    onTapped: { win.query = ""; win.tab = "Memory"; }
                    onMenuWanted: win.copyMenu(kicker, value + (unit.length ? " " + unit : "") + (reading.length ? " · " + reading : ""))
                }
                VitalCard {
                    id: vitDisk
                    x: vitalsStage.cardX(3); y: vitalsStage.cardY(3); width: vitalsStage.cardW(3); height: vitalsStage.cardH
                    form: vitalsStage.cardForm
                    kicker: qsTr("Storage").toUpperCase()
                    icon: "disk"
                    frac: win.rootMount ? Number(win.rootMount.pct) / 100 : -1
                    value: win.rootMount ? String(Math.round(win.rootMount.pct)) : (win.invLoaded || win.invFailed ? "—" : "…")
                    unit: win.rootMount ? "%" : ""
                    reading: win.rootMount ? win.room(win.rootMount.avail) : ""
                    posture: win.postureOf("fill", win.rootMount ? win.rootMount.pct : null)
                    badges: win.diskBadges
                    meter: win.rootMount ? Number(win.rootMount.pct) / 100 : -1
                    current: win.view === "Storage"
                    onTapped: { win.query = ""; win.tab = "Storage"; }
                    onMenuWanted: win.copyMenu(kicker, value + (unit.length ? " " + unit : "") + (reading.length ? " · " + reading : ""))
                }
            }

            // the shelf the stage stands on: one hairline of the look's light under all four, gone before the ends
            Rectangle {
                visible: vitalsStage.visible
                y: vitalsStage.height + Theme.s2
                width: parent.width
                height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.mbA(0) }
                    GradientStop { position: 0.18; color: Theme.mbA(0.16) }
                    GradientStop { position: 0.82; color: Theme.mbA(0.16) }
                    GradientStop { position: 1.0; color: Theme.mbA(0) }
                }
            }

            // READINGS STOPPED — a thin banner over the pages. Good-then-fail keeps the old numbers on show,
            // and this line is what marks them; never-good-and-failed says so with the same Retry.
            Item {
                id: staleBanner
                visible: win.snapFailed
                y: vitalsStage.visible ? vitalsStage.height + Theme.s4 : 0
                width: parent.width
                height: 30
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: Theme.soften(win.heat, 0.12)
                    border.width: 1
                    border.color: Theme.soften(win.heat, 0.45)
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s3
                    spacing: Theme.s3
                    GlyphIcon { size: 13; name: "warn"; color: win.heatGlow }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: (win.snapLoaded
                               ? qsTr("Readings stopped — showing the ones read at %1.").arg(Qt.formatTime(new Date(win.lastGoodAt), "hh:mm"))
                               : qsTr("The machine's readings could not be read."))
                              + (win.snapFailText.length ? " " + win.snapFailText : "")
                        color: Theme.swaText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                    }
                    HwIceBtn { text: qsTr("Retry"); onTapped: win.kick(snap) }
                }
            }

            Item {
                id: pageHost
                objectName: "pageHost"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.top: parent.top
                anchors.topMargin: (vitalsStage.visible ? vitalsStage.height + Theme.s4 : 0)
                                   + (staleBanner.visible ? staleBanner.height + Theme.s4 : 0)

            // >> Overview: hardware/HwOverview.qml
            HwOverview { id: hwOverview; win: win }
            // >> Devices: hardware/HwDevices.qml
            Late { id: devicesLate; place: 1; want: win.view === "Devices"; anchors.fill: parent; sourceComponent: HwDevices { id: hwDevices; win: win } }
            // >> Drivers: hardware/HwDrivers.qml
            Late { id: driversLate; place: 2; want: win.view === "Drivers"; anchors.fill: parent; sourceComponent: HwDrivers { id: hwDrivers; win: win } }
            // >> Cpu: hardware/HwCPU.qml
            Late { id: cpuLate; place: 3; want: win.view === "CPU"; anchors.fill: parent; sourceComponent: HwCPU { id: hwCPU; win: win } }
            // >> Graphics: hardware/HwGraphics.qml
            Late { id: graphicsLate; place: 4; want: win.view === "Graphics"; anchors.fill: parent; sourceComponent: HwGraphics { id: hwGraphics; win: win } }
            // >> Memory: hardware/HwMemory.qml
            Late { id: memoryLate; place: 5; want: win.view === "Memory"; anchors.fill: parent; sourceComponent: HwMemory { id: hwMemory; win: win } }
            // >> Storage: hardware/HwStorage.qml
            Late { id: storageLate; place: 6; want: win.view === "Storage"; anchors.fill: parent; sourceComponent: HwStorage { id: hwStorage; win: win } }
            // >> Network: hardware/HwNetwork.qml
            Late { id: networkLate; place: 7; want: win.view === "Network"; anchors.fill: parent; sourceComponent: HwNetwork { id: hwNetwork; win: win } }
            // >> System: hardware/HwSystem.qml
            Late { id: systemLate; place: 8; want: win.view === "System"; anchors.fill: parent; sourceComponent: HwSystem { id: hwSystem; win: win } }
            // >> Fans: hardware/HwFans.qml
            Late { id: fansLate; place: 9; want: win.view === "Fans"; anchors.fill: parent; sourceComponent: HwFans { id: hwFans; win: win } }
            // >> Sensors: hardware/HwSensors.qml
            Late { id: sensorsLate; place: 10; want: win.view === "Thermal"; anchors.fill: parent; sourceComponent: HwSensors { id: hwSensors; win: win } }
            // >> Search: hardware/HwSearch.qml
            Late { id: searchLate; place: 11; want: win.view === "Search"; anchors.fill: parent; sourceComponent: HwSearch { id: hwSearch; win: win } }
            // >> Profiles: hardware/HwProfiles.qml
            Late { id: profilesLate; place: 12; want: win.view === "Profiles"; anchors.fill: parent; sourceComponent: HwProfiles { id: hwProfiles; win: win } }
            // >> Rgb: hardware/HwRgb.qml
            Late { id: rgbLate; place: 13; want: win.view === "RGB"; anchors.fill: parent; sourceComponent: HwRgb { id: hwRgb; win: win } }
            // >> Power: hardware/HwPower.qml
            Late { id: powerLate; place: 14; want: win.view === "Power"; anchors.fill: parent; sourceComponent: HwPower { id: hwPower; win: win } }
            // >> Processes: hardware/HwProcesses.qml
            Late { id: processesLate; place: 15; want: win.view === "Processes"; anchors.fill: parent; sourceComponent: HwProcesses { id: hwProcesses; win: win } }
            }
        }
    }

    // T-0304: A PAGE IS BUILT WHEN IT IS LOOKED AT, OR AFTER THE WINDOW. All sixteen and the properties sheet were built before the first
    // one could be drawn. The Overview stands with the window (the stage above it asks how tall it is); the others come in once it is there.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 16
        readonly property int rank: 9
        property Loader coming: null                // one at a time: several at once would hold the shell still
        readonly property bool busy: latePace.coming !== null && latePace.coming.status === Loader.Loading
        Component.onCompleted: AppPolicy.fill(latePace)
    }
    component Late: Loader {
        id: late
        property int place: 0                       // 0: only when it is asked for
        property bool want: false
        property bool asked: false                  // looked at once: it stays
        property bool up: false                     // turns true only when the part is there to see it, so a sheet opens as it always did
        readonly property int seedPass: 1           // MbPool: the part stands where this Loader stands
        asynchronous: !late.want && !late.asked     // nobody waits for it: a little per frame; asked for: now
        active: late.asked || (late.place > 0 && latePace.up >= late.place)
        onStatusChanged: if (late.status === Loader.Loading) latePace.coming = late
        onLoaded: late.up = late.want
        onWantChanged: { if (late.want) late.asked = true; late.up = late.want && late.item !== null; }
        Component.onCompleted: if (late.want) late.asked = true
        function now() { late.asked = true; }       // whoever calls this can use the part in the next line
    }
    readonly property HwDevices devicesPage: devicesLate.item as HwDevices
    readonly property HwDrivers driversPage: driversLate.item as HwDrivers
    readonly property HwFans fansPage: fansLate.item as HwFans
    readonly property HwSensors sensorsPage: sensorsLate.item as HwSensors
    readonly property HwSearch searchPage: searchLate.item as HwSearch
    readonly property HwProfiles profilesPage: profilesLate.item as HwProfiles
    readonly property HwPower powerPage: powerLate.item as HwPower

    // ── Device Properties sheet: hardware/HwProps.qml
    Late { id: propsLate; place: 16; want: win.propsOpen && !!win.selDev; anchors.fill: parent; z: 50; sourceComponent: HwProps { win: win; visible: propsLate.up } }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
