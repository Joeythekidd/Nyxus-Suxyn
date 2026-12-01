pragma ComponentBehavior: Bound
// Nyxus Suxyn — HARDWARE. Full glass instrument. Tabs that exist on THIS
// machine only. Writes go through HardwareCaps.apply then a re-read.
// Magma is the kicker pip, Kill, Delete profile, warn-hot. Tape untouched.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Hardware")
    iconName: "computer"
    subtitleText: win.boardLine
    open: Bus.hardwareOpen
    onDismissed: Bus.hardwareOpen = false
    implicitWidth: 1180
    implicitHeight: 740
    minimumSize: Qt.size(860, 560)

    property string tab: "Overview"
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

    readonly property color iceHairline: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.tokenAccentInteractive
    readonly property color magma: Theme.paintLayers.magma[5]

    readonly property string tempUnit: SettingsStore.stringValue("app_hw_temp_unit", "Celsius")
    readonly property real warnTemp: SettingsStore.numberValue("app_hw_warn_temp", 85)
    readonly property int pollMs: Math.max(1000, Math.round(SettingsStore.numberValue("app_hw_poll_secs", 2) * 1000))
    readonly property bool fahrenheit: win.tempUnit === "Fahrenheit"
    readonly property bool hasFans: win.fans.length > 0 || (HardwareCaps.probed && HardwareCaps.hasFanReadings)
    readonly property bool hasTemps: win.temps.length > 0 || (HardwareCaps.probed && HardwareCaps.temps.length > 0)
    readonly property bool hasRgb: win.rgb.backed === true
    readonly property bool hasBoost: win.boost === true || win.boost === false
    readonly property bool hasPower: !!(win.power && win.power.backed)
    readonly property bool hotWarn: !!(win.hot && win.hot.c >= win.warnTemp)
    readonly property bool anyPending: fanMark.pending || govMark.pending || boostMark.pending
                                       || platMark.pending || eppMark.pending
    readonly property bool anyFailed: fanMark.failed || govMark.failed || boostMark.failed
                                      || platMark.failed || eppMark.failed

    readonly property var tabs: {
        var t = [{ id: "Overview", label: qsTr("Overview") }];
        t.push({ id: "CPU", label: qsTr("CPU") });
        t.push({ id: "Graphics", label: qsTr("Graphics") });
        t.push({ id: "Memory", label: qsTr("Memory") });
        t.push({ id: "Storage", label: qsTr("Storage") });
        if (win.hasTemps)
            t.push({ id: "Thermal", label: qsTr("Thermal") });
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

    readonly property var missing: {
        var m = [];
        if (HardwareCaps.probed || win.host.length) {
            if (HardwareCaps.doc && HardwareCaps.doc.tools && HardwareCaps.doc.tools.adminHelper === false)
                m.push(qsTr("The administrator helper for hardware settings is not installed yet, so fan, power-profile and charge-limit changes that need the password will say so and change nothing. It is a one-time install step."));
            if (!win.hasFans)
                m.push(qsTr("No fan tachometers — Fans is hidden."));
            else if (!HardwareCaps.canSetFan)
                m.push(HardwareCaps.pwm.length > 0
                       ? qsTr("PWM is read-only. Firmware owns the fans.")
                       : qsTr("Fans report RPM only. No writable PWM."));
            if (!win.hasTemps)
                m.push(qsTr("No temperature sensors — Thermal is hidden."));
            if (!win.hasRgb)
                m.push(win.rgb.binary
                       ? qsTr("OpenRGB is here but found no devices — RGB is hidden.")
                       : qsTr("OpenRGB is not available — RGB is hidden."));
            if (!win.hasBoost)
                m.push(qsTr("No CPU boost knob on this kernel."));
            if (!win.hasPower && !HardwareCaps.hasProfile)
                m.push(qsTr("No power-profiles-daemon and no ACPI platform profile."));
            if (HardwareCaps.probed && !HardwareCaps.hasChargeLimit)
                m.push(qsTr("This battery exposes no charge threshold."));
        }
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
        proc.running = false;
        proc.running = true;
    }
    function refresh() {
        win.kick(snap);
        if (win.tab === "Processes")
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
        return (x / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }
    function mib(b) {
        if (!win.hasValue(b))
            return "—";
        var x = Number(b);
        if (isNaN(x))
            return "—";
        if (x > 1024 * 1024 * 1024)
            return (x / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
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
    // Wi-Fi RSSI mapped to a 0..1 bar the way most desktops do it: -50 dBm and
    // stronger is full, -90 and weaker is empty. It is a real signal reading,
    // not a fabricated "bars" integer.
    function signalFill(dbm) {
        dbm = Number(dbm);
        if (isNaN(dbm))
            return 0;
        return Math.max(0, Math.min(1, (dbm + 90) / 40));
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
        return win.mib(c.total) + (c.instances > 1 ? (" ×" + c.instances) : "");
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
            return Theme.danger;
        return s.healthy === true ? Theme.ok : Theme.text;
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
        if (nameField)
            nameField.text = win.editName;
        if (descField)
            descField.text = win.editDesc;
        if (editGovChoice)
            editGovChoice.value = win.editGov;
        if (editFanChoice)
            editFanChoice.value = win.editFan;
    }
    function saveEditor() {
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
                row.fan_pwm_pct = win.editFan === "max" ? 100 : (win.editFan === "low" ? 50 : (win.editFan === "auto" ? -1 : 50));
            }
            next.push(row);
        }
        profSave.payload = JSON.stringify(next);
        profSave.command = ["python3", win.io(), "profiles", "save", profSave.payload];
        win.kick(profSave);
    }
    function swatchColor(name) {
        if (name === "Ice")
            return Theme.tokenAccentInteractive;
        if (name === "Glacier")
            return Theme.tealGlow;
        if (name === "Magma")
            return win.magma;
        if (name === "Red")
            return Theme.danger;
        if (name === "Gold")
            return Theme.goldGlow;
        if (name === "Green")
            return Theme.ok;
        if (name === "Azure")
            return Theme.azureGlow;
        if (name === "Violet")
            return Theme.violetGlow;
        if (name === "Plum")
            return Theme.plumGlow;
        if (name === "White")
            return Theme.accentInk;
        return Theme.tokenAccentPrimary;
    }
    readonly property var rgbNames: ["Ice", "Glacier", "Magma", "Red", "Gold", "Green", "Azure", "Violet", "Plum", "White"]

    onOpenChanged: {
        if (open) {
            HardwareCaps.watch();
            win.refresh();
            win.kick(invSnap);
            win.kick(rgbList);
            win.kick(profList);
            win.kick(procSnap);
        } else {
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
        if (win.tab === "Processes")
            win.kick(procSnap);
        if (win.tab === "Profiles" && win.profiles.length === 0)
            win.kick(profList);
        if (win.tab === "RGB")
            win.kick(rgbList);
    }

    Timer {
        interval: win.pollMs
        running: win.open
        repeat: true
        onTriggered: win.refresh()
    }

    IpcHandler {
        target: "hardware"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.hardwareOpen = true;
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
        function onDocChanged() {
            if (fanChoice.visible)
                fanChoice.value = HardwareCaps.fanMode;
            if (govChoice.visible)
                govChoice.value = HardwareCaps.governor ? HardwareCaps.governor.value : "";
            if (eppChoice.visible)
                eppChoice.value = HardwareCaps.epp ? HardwareCaps.epp.value : "";
            if (platChoice.visible)
                platChoice.value = HardwareCaps.platformProfile ? HardwareCaps.platformProfile.value : "";
        }
    }

    Process {
        id: snap
        running: false
        command: ["python3", win.io(), "snapshot"]
        onExited: function (code) { if (code !== 0) console.warn("[Hardware] snapshot io exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j || j.ok === false)
                        return;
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
                    if (!win.landed)
                        win.land();
                } catch (e) { }
            }
        }
    }
    Process {
        id: procSnap
        running: false
        command: ["python3", win.io(), "procs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.procs = j.procs || [];
                } catch (e) { }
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
        command: ["python3", win.io(), "inventory"]
        onExited: function (code) { if (code !== 0) console.warn("[Hardware] inventory io exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.inv = j;
                        win.invLoaded = true;
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: killer
        running: false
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
        command: ["python3", win.io(), "rgb", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.rgb = j;
                } catch (e) { }
            }
        }
    }
    Process {
        id: rgbSet
        running: false
        property string want: "Ice"
        command: ["python3", win.io(), "rgb", "set", rgbSet.want]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.note = j.ok ? qsTr("RGB → %1").arg(rgbSet.want)
                                    : (j.error || qsTr("RGB did not apply."));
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
        command: ["python3", win.io(), "profiles", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || [];
                    if (win.profIdx >= win.profiles.length)
                        win.profIdx = Math.max(0, win.profiles.length - 1);
                    if (win.profiles.length)
                        win.loadEditor(win.profIdx);
                } catch (e) { }
            }
        }
    }
    Process {
        id: profAct
        running: false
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
        command: ["python3", win.io(), "profiles", "new"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || win.profiles;
                    if (j.index !== undefined)
                        win.loadEditor(j.index);
                    win.note = qsTr("New profile created");
                } catch (e) { }
            }
        }
    }
    Process {
        id: profDel
        running: false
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
                } catch (e) { }
            }
        }
    }
    Process {
        id: profSave
        running: false
        property string payload: "[]"
        command: ["python3", win.io(), "profiles", "save", "[]"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.profiles = j.profiles || win.profiles;
                    win.note = j.ok ? qsTr("Saved: %1").arg(win.editName) : (j.error || qsTr("Save failed."));
                } catch (e) {
                    win.note = qsTr("Save failed.");
                }
            }
        }
    }

    // Phase 10: right-click on any figure: copy the value, or the whole "label: value" line
    function copyText(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function copyMenu(label, value) {
        var v = String(value || "").trim(), l = String(label || "").trim();
        if (v === "—" || v === "-" || v === "–") v = "";      // no reading yet: nothing to copy
        if (!v.length) return;
        var rows = [];
        if (v.length) rows.push({ label: qsTr("Copy value"), icon: "copy", action: function () { win.copyText(v); } });
        if (l.length && v.length) rows.push({ label: qsTr("Copy “%1: %2”").arg(l).arg(v.length > 24 ? v.slice(0, 24) + "…" : v), icon: "clip", action: function () { win.copyText(l + ": " + v); } });
        Menu.openAtPointer(rows, null, l || qsTr("Hardware"), 0, 0);
    }

    component TabChip: AppNav {
        id: chip
        property string tid: ""
        property string label2: ""
        label: chip.label2
        current: win.tab === chip.tid
        icon: ({ Overview: "apps", CPU: "chip", Graphics: "display", Memory: "layers", Storage: "disk",
                 Thermal: "temp", Fans: "wind", Power: "bolt", Network: "net", System: "gear", Profiles: "list" })[chip.tid] || "chip"
        onTapped: win.tab = chip.tid
    }

    component IceBtn: SetButton {
        id: ib
        signal tapped()
        small: true
        ghost: !ib.primary
        onClicked: ib.tapped()
    }

    // ── shared instrument panel ─────────────────────────────────────────
    // The same glass body AppCard wears, but with a header and a content slot
    // instead of one big number — so every dense section on every tab is cut
    // from one cloth and follows both looks for free. Children fill `body`.
    component Panel: Item {
        id: panel
        property string kicker: ""
        property string trailing: ""
        property string pipKind: ""
        property bool live: false
        property real bodySpacing: Theme.s2
        default property alias content: bodyCol.data
        Layout.fillWidth: true
        implicitHeight: 120
        clip: true
        readonly property bool hot: panelHov.hovered
        HoverHandler { id: panelHov }
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: panel.hot ? FaceKit.instLine : FaceKit.instLineSoft
            fill: FaceKit.a(Theme.void_, 0.34)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: panel.kicker.length > 0
                spacing: Theme.s3
                StatusPip {
                    visible: panel.pipKind.length > 0
                    kind: panel.pipKind
                    pulse: panel.live
                    Layout.alignment: Qt.AlignVCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: panel.kicker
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
                    visible: panel.trailing.length > 0
                    text: panel.trailing
                    color: FaceKit.instMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    clip: true
                }
            }
            ColumnLayout {
                id: bodyCol
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: panel.bodySpacing
            }
        }
    }

    // Label on the left, value on the right — the spec-sheet row. Missing
    // values fall to an em dash rather than an empty gap, so an absent field
    // reads as "unavailable" and never as blank-that-might-be-zero.
    component StatLine: RowLayout {
        id: statLine
        property string label: ""
        property string value: ""
        property color tone: Theme.text
        property bool strong: false
        Layout.fillWidth: true
        spacing: Theme.s4
        // Phase 10: every figure can be copied (right-click)
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(statLine.label, win.n(statLine.value)) }
        Text {
            renderType: Theme.textCrisp
            text: statLine.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true; Layout.minimumWidth: Theme.s4 }
        Text {
            renderType: Theme.textCrisp
            text: win.n(statLine.value)
            color: statLine.tone
            font.family: Theme.fNum
            font.pixelSize: Theme.tCaption
            font.weight: statLine.strong ? Theme.wStrong : Font.Normal
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            clip: true
            // Keep the value column bounded without binding its maximum back
            // to the RowLayout width; that self-reference causes recursive
            // layout recalculation in Qt Quick Layouts.
            Layout.maximumWidth: 320
        }
    }

    // Label · bar · value. The bar track is the accent at low alpha so an
    // empty run reads as the channel the fill runs in, not a scuff — the same
    // reasoning AppCard's meter carries (TRK-4149).
    component MeterRow: RowLayout {
        id: meterRow
        property string label: ""
        property string value: ""
        property real fill: 0
        property bool warn: false
        property int labelW: 52
        property int valueW: 70
        Layout.fillWidth: true
        spacing: Theme.s3
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(meterRow.label, meterRow.value) }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: meterRow.labelW
            text: meterRow.label
            color: FaceKit.instDim
            font.family: Theme.fNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
            clip: true
        }
        SetPips {
            Layout.fillWidth: true
            Layout.preferredHeight: Theme.instPipH
            Layout.alignment: Qt.AlignVCenter
            frac: Math.max(0, Math.min(1, meterRow.fill))
            hot: meterRow.warn
        }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: meterRow.valueW
            text: meterRow.value
            color: meterRow.warn ? win.magma : FaceKit.instMuted
            font.family: Theme.fNum
            font.pixelSize: Theme.tMicro
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            clip: true
        }
    }

    // A small pill for a capability flag or a role badge. `on` tells present
    // from absent; an absent feature is dimmed, never hidden, so the set of
    // what this silicon can and cannot do is legible at a glance.
    component ChipTag: Item {
        property string text: ""
        property bool on: true
        property bool accent: false
        implicitHeight: 20
        implicitWidth: Theme.up4(ctLab.implicitWidth + 2 * Theme.s4)
        SetEtch {
            anchors.fill: parent
            cut: 4
            fill: parent.on ? (parent.accent ? FaceKit.instWashHot : FaceKit.instWash) : "transparent"
            edge: parent.on ? FaceKit.instLine : FaceKit.instLineSoft
        }
        Text {
            renderType: Theme.textCrisp
            id: ctLab
            anchors.centerIn: parent
            text: parent.text
            color: parent.on ? Theme.text : FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: parent.on ? Theme.wStrong : Font.Normal
        }
    }

    // A tall segmented bar for the memory breakdown — used, cached, free —
    // stacked so the whole of RAM is one honest picture rather than a single
    // "used" number that hides the reclaimable cache.
    component StackBar: Item {
        id: sbar
        property var segments: []
        implicitHeight: 14
        Layout.fillWidth: true
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: Theme.soften(Theme.tokenAccentPrimary, 0.10)
        }
        Row {
            id: sbarRow
            anchors.fill: parent
            Repeater {
                model: sbar.segments
                Rectangle {
                    required property var modelData
                    height: sbarRow.height
                    width: sbarRow.width * Math.max(0, Math.min(1, Number(modelData.frac) || 0))
                    color: modelData.color
                    Behavior on width {
                        NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutQuint }
                    }
                }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: Theme.shelfNone
            border.width: 1
            border.color: Theme.soften(win.iceHairline, 0.45)
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.preferredWidth: 188
            Layout.maximumWidth: 188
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
                        font.family: FaceKit.fNum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill {
                        text: win.anyFailed ? qsTr("mismatch")
                            : (win.anyPending || HardwareCaps.busy ? qsTr("pending") : qsTr("live"))
                        level: win.anyFailed ? 1 : ((win.anyPending || HardwareCaps.busy) ? 1 : 0)
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.boardLine.length ? win.boardLine : qsTr("This machine")
                    color: FaceKit.text
                    font.family: FaceKit.fTech
                    font.pixelSize: Theme.instTTitle
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: Theme.s2
                    clip: true
                    contentWidth: width
                    contentHeight: tabCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: tabCol
                        width: parent.width
                        spacing: Theme.s2
                        Repeater {
                            model: win.tabs
                            TabChip {
                                required property var modelData
                                tid: modelData.id
                                label2: modelData.label
                            }
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.note.length > 0
                    text: win.note
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    clip: true
                    maximumLineCount: 4
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ── OVERVIEW ──────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Overview"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Overview")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!(win.uptime && win.uptime.text)
                        text: qsTr("up %1").arg((win.uptime && win.uptime.text) ? win.uptime.text : "")
                        color: FaceKit.instDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    IceBtn {
                        text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
                        onTapped: win.kick(invSnap)
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    columns: win.gridColumns(3, 220, width)
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("PROCESSOR")
                        value: win.cpu.pct !== undefined && win.cpu.pct !== null ? Number(win.cpu.pct).toFixed(0) : "—"
                        unit: win.cpu.pct !== undefined && win.cpu.pct !== null ? "%" : ""
                        telemetry: win.cpu.freq ? win.mhz(win.cpu.freq.avg) : ""
                        pipKind: (Number(win.cpu.pct) >= 85) ? "magma" : "ice"
                        live: Number(win.cpu.pct) >= 85
                        fill: (Number(win.cpu.pct) || 0) / 100
                    }
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("GRAPHICS")
                        value: win.gpu && win.gpu.detected && win.gpu.util !== null && win.gpu.util !== undefined
                               ? Number(win.gpu.util).toFixed(0) : "—"
                        unit: win.gpu && win.gpu.detected && win.gpu.util !== null && win.gpu.util !== undefined ? "%" : ""
                        telemetry: (win.gpus && win.gpus.length > 1) ? qsTr("%1 GPUs").arg(win.gpus.length)
                                 : (win.gpu && win.gpu.vendor ? String(win.gpu.vendor).toUpperCase() : "")
                        pipKind: win.gpu && win.gpu.detected ? "ice" : "off"
                        fill: win.gpu && win.gpu.detected ? win.frac(win.gpu.util, 100) : -1
                    }
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("MEMORY")
                        value: win.mem.total ? win.gib(win.mem.used) : "—"
                        telemetry: win.mem.total ? (qsTr("of %1").arg(win.gib(win.mem.total))) : ""
                        pipKind: Number(win.mem.pct) >= 90 ? "magma" : "ice"
                        fill: win.mem.total ? win.frac(win.mem.used, win.mem.total) : -1
                    }
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("SYSTEM DISK")
                        value: win.mountByTarget("/") ? String(win.mountByTarget("/").pct) : (win.invLoaded ? "—" : "…")
                        unit: win.mountByTarget("/") ? "%" : ""
                        telemetry: win.mountByTarget("/")
                                   ? qsTr("%1 free").arg(win.gib(win.mountByTarget("/").avail)) : ""
                        pipKind: win.mountByTarget("/") && win.mountByTarget("/").pct >= 90 ? "magma" : "ice"
                        fill: win.mountByTarget("/") ? win.frac(win.mountByTarget("/").pct, 100) : -1
                    }
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("HOTTEST")
                        value: win.hot ? String(win.toDisplay(win.hot.c)) : "—"
                        unit: win.hot ? win.degSuffix() : ""
                        telemetry: win.hot ? String(win.hot.name) : qsTr("no sensors")
                        pipKind: win.hotWarn ? "magma" : (win.hot ? "ice" : "off")
                        live: win.hotWarn
                        fill: win.hot ? win.tempFill(win.hot.c) : -1
                    }
                    AppCard {
                        Layout.fillHeight: true
                        kicker: qsTr("BATTERY")
                        value: win.batt.present
                               ? (win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—")
                               : (win.batt.ac === true ? qsTr("AC") : "—")
                        unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
                        telemetry: win.batt.present
                                   ? (win.n(win.batt.status) + (win.hasValue(win.batt.health_pct) ? (" · " + win.batt.health_pct + qsTr("% health")) : ""))
                                   : qsTr("no battery")
                        pipKind: (win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= 15) ? "magma" : (win.batt.present ? "ice" : "off")
                        fill: win.batt.present ? win.frac(win.batt.pct, 100) : -1
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.fillWidth: true
                        kicker: qsTr("MACHINE")
                        StatLine { label: qsTr("Model"); value: win.boardLine; strong: true }
                        StatLine { label: qsTr("CPU"); value: (win.inv.cpu && win.inv.cpu.model) ? win.inv.cpu.model : win.n("") }
                        StatLine { label: qsTr("BIOS"); value: (win.inv.firmware ? (win.n(win.inv.firmware.bios_version) + (win.inv.firmware.bios_date ? (" · " + win.inv.firmware.bios_date) : "")) : "—") }
                        StatLine { label: qsTr("Kernel"); value: win.inv.firmware ? win.n(win.inv.firmware.kernel) : "—" }
                        StatLine { label: qsTr("Renders on"); value: (win.inv.gpu_caps && win.inv.gpu_caps.session_vendor) ? String(win.inv.gpu_caps.session_vendor).toUpperCase() : "—" }
                        StatLine { label: qsTr("Uptime"); value: (win.uptime && win.uptime.text) ? win.uptime.text : "—" }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.fillWidth: true
                        kicker: qsTr("MEMORY")
                        trailing: win.mem.total ? (win.mem.pct + "%") : ""
                        StackBar {
                            Layout.topMargin: Theme.s2
                            segments: win.mem.total ? [
                                { frac: win.frac(win.mem.used, win.mem.total), color: Theme.tokenAccentPrimary },
                                { frac: win.frac(Math.min(win.mem.cached || 0, win.mem.available || 0), win.mem.total), color: Theme.soften(Theme.tokenAccentPrimary, 0.45) }
                            ] : []
                        }
                        // QA 2026-11-20: mem.used is already MemTotal − MemAvailable (what
                        // `free` calls used); subtracting cache again read 4.3 GiB for 10.5.
                        StatLine { label: qsTr("In use"); value: win.mem.total ? win.gib(win.mem.used) : "—" }
                        StatLine { label: qsTr("Cached"); value: win.mem.total ? win.gib(win.mem.cached) : "—" }
                        StatLine { label: qsTr("Available"); value: win.mem.total ? win.gib(win.mem.available) : "—" }
                        StatLine {
                            label: qsTr("Swap")
                            value: (win.mem.swap && win.mem.swap.total)
                                   ? (win.gib(win.mem.swap.used) + " / " + win.gib(win.mem.swap.total))
                                   : qsTr("none")
                        }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.fillWidth: true
                        kicker: win.missing.length > 0 ? qsTr("WHAT THIS MACHINE LACKS") : qsTr("HEALTH")
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: noteCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: noteCol
                                width: parent.width
                                spacing: Theme.s2
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: win.missing.length === 0
                                    text: qsTr("Every subsystem this build can read is reporting. Nothing is hidden.")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.WordWrap
                                }
                                Repeater {
                                    model: win.missing
                                    RowLayout {
                                        id: missingRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        StatusPip { kind: "off"; Layout.alignment: Qt.AlignTop; Layout.topMargin: 3 }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: String(missingRow.modelData)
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

            // ── CPU ────────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "CPU"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("CPU")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: !!(win.cpu.driver)
                        text: win.cpu.driver ? String(win.cpu.driver) : ""
                        on: true
                    }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: !!(win.cpu.epp)
                        text: win.cpu.epp ? (qsTr("EPP ") + win.cpu.epp) : ""
                        on: true
                    }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: win.hasBoost
                        text: win.boost ? qsTr("boost on") : qsTr("boost off")
                        on: win.boost
                        accent: win.boost
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: win.gridColumns(4, 220, width)
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("UTILISATION")
                        value: win.cpu.pct !== undefined && win.cpu.pct !== null ? Number(win.cpu.pct).toFixed(0) : "—"
                        unit: win.cpu.pct !== undefined && win.cpu.pct !== null ? "%" : ""
                        telemetry: win.cpu.load ? qsTr("load %1").arg(Number(win.cpu.load[0]).toFixed(2)) : ""
                        pipKind: Number(win.cpu.pct) >= 85 ? "magma" : "ice"
                        fill: win.frac(win.cpu.pct, 100)
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("AVG CLOCK")
                        value: win.cpu.freq ? (Number(win.cpu.freq.avg) / 1000).toFixed(2) : "—"
                        unit: win.cpu.freq ? "GHz" : ""
                        telemetry: win.cpu.freq ? qsTr("%1–%2").arg(win.mhz(win.cpu.freq.min)).arg(win.mhz(win.cpu.freq.max)) : ""
                        pipKind: "ice"
                        fill: win.cpu.freq ? win.frac(win.cpu.freq.avg, win.cpu.hw_max_mhz) : -1
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("GOVERNOR")
                        value: win.cpu.governor ? String(win.cpu.governor) : "—"
                        telemetry: win.cpu.hw_max_mhz ? qsTr("ceiling %1").arg(win.mhz(win.cpu.hw_max_mhz)) : ""
                        pipKind: "ice"
                        fill: -1
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("PACKAGE")
                        value: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? String(win.toDisplay(win.findTemp(["k10temp", "tctl", "tdie", "package"]).c)) : "—"
                        unit: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? win.degSuffix() : ""
                        telemetry: win.findTemp(["k10temp", "tctl", "tdie", "package"]) ? String(win.findTemp(["k10temp", "tctl", "tdie", "package"]).name) : qsTr("no die sensor")
                        pipKind: {
                            var t = win.findTemp(["k10temp", "tctl", "tdie", "package"]);
                            return (t && t.c >= win.warnTemp) ? "magma" : (t ? "ice" : "off");
                        }
                        fill: {
                            var t = win.findTemp(["k10temp", "tctl", "tdie", "package"]);
                            return t ? win.tempFill(t.c) : -1;
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("PER-CORE FREQUENCY")
                        trailing: win.cpu.n ? (String(win.cpu.n) + qsTr(" threads")) : ""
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
                                columns: win.gridColumns(2, 190, width)
                                rowSpacing: Theme.s2
                                columnSpacing: Theme.s5
                                Repeater {
                                    model: win.cpu.cores || []
                                    MeterRow {
                                        required property var modelData
                                        labelW: 40
                                        valueW: 74
                                        label: "c" + modelData.i
                                        value: win.mhz(modelData.mhz)
                                        fill: win.frac(modelData.mhz, win.cpu.hw_max_mhz || 1)
                                    }
                                }
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("TOPOLOGY")
                        pipKind: win.invLoaded ? "ice" : "off"
                        live: !win.invLoaded
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: topoCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: topoCol
                                width: parent.width
                                spacing: Theme.s2
                                StatLine { label: qsTr("Model"); value: (win.inv.cpu && win.inv.cpu.model) ? win.inv.cpu.model : "—"; strong: true }
                                StatLine { label: qsTr("Vendor"); value: (win.inv.cpu) ? win.n(win.inv.cpu.vendor) : "—" }
                                StatLine { label: qsTr("Family"); value: (win.inv.cpu) ? win.n(win.inv.cpu.family) : "—" }
                                StatLine { label: qsTr("Microcode"); value: (win.inv.cpu) ? win.n(win.inv.cpu.microcode) : "—" }
                                StatLine { label: qsTr("Sockets"); value: (win.inv.cpu) ? win.n(win.inv.cpu.sockets) : "—" }
                                StatLine { label: qsTr("Cores / threads"); value: (win.inv.cpu && win.inv.cpu.cores) ? (win.inv.cpu.cores + " / " + win.inv.cpu.threads) : "—" }
                                StatLine { label: qsTr("Virtualisation"); value: (win.inv.cpu) ? win.n(win.inv.cpu.virt) : "—" }
                                StatLine { label: qsTr("L1 data"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L1d) : "—" }
                                StatLine { label: qsTr("L1 instr"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L1i) : "—" }
                                StatLine { label: qsTr("L2"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L2) : "—" }
                                StatLine { label: qsTr("L3"); value: (win.inv.cpu && win.inv.cpu.cache) ? win.cacheStr(win.inv.cpu.cache.L3) : "—" }
                                StatLine { label: qsTr("Base clock"); value: win.cpu.base_mhz ? win.mhz(win.cpu.base_mhz) : qsTr("not exposed") }
                                StatLine { label: qsTr("Max clock"); value: win.mhz(win.cpu.hw_max_mhz) }
                            }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 1
                    kicker: qsTr("INSTRUCTION SETS")
                    pipKind: win.invLoaded ? "ice" : "off"
                    live: !win.invLoaded
                    Flow {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Theme.s2
                        Repeater {
                            model: (win.inv.cpu && win.inv.cpu.features) ? win.inv.cpu.features : []
                            ChipTag {
                                required property var modelData
                                text: modelData.label
                                on: modelData.on
                            }
                        }
                    }
                }
            }

            // ── GRAPHICS ───────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Graphics"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Graphics")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: win.gpus && win.gpus.length > 0
                        text: (win.gpus ? win.gpus.length : 0) + qsTr(" GPU(s)")
                        on: true
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Repeater {
                        model: win.gpus || []
                        Panel {
                            id: gpuPanel
                            required property var modelData
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            kicker: (win.hasValue(gpuPanel.modelData.vendor) ? String(gpuPanel.modelData.vendor).toUpperCase() : qsTr("GPU"))
                                    + (gpuPanel.modelData.driver ? (" · " + gpuPanel.modelData.driver) : "")
                            trailing: win.gpuRole(gpuPanel.modelData)
                            pipKind: (win.gpuRole(gpuPanel.modelData) === qsTr("driving session")) ? "ice" : "off"
                            StatLine { label: qsTr("Model"); value: win.n(gpuPanel.modelData.name); strong: true }
                            MeterRow {
                                labelW: 46
                                valueW: 54
                                label: qsTr("Load")
                                value: (gpuPanel.modelData.util !== null && gpuPanel.modelData.util !== undefined) ? (Number(gpuPanel.modelData.util).toFixed(0) + "%") : "—"
                                fill: win.frac(gpuPanel.modelData.util, 100)
                            }
                            MeterRow {
                                labelW: 46
                                valueW: 110
                                label: qsTr("VRAM")
                                value: (gpuPanel.modelData.mem_total) ? (win.vramStr(gpuPanel.modelData.mem_used) + " / " + win.vramStr(gpuPanel.modelData.mem_total)) : "—"
                                fill: win.frac(gpuPanel.modelData.mem_used, gpuPanel.modelData.mem_total)
                            }
                            StatLine {
                                label: qsTr("Temp")
                                value: (gpuPanel.modelData.temp !== null && gpuPanel.modelData.temp !== undefined) ? (String(win.toDisplay(gpuPanel.modelData.temp)) + win.degSuffix()) : "—"
                            }
                            StatLine {
                                label: qsTr("Power")
                                value: (gpuPanel.modelData.power_draw !== null && gpuPanel.modelData.power_draw !== undefined) ? (Number(gpuPanel.modelData.power_draw).toFixed(1) + " W") : qsTr("not exposed")
                            }
                            StatLine { label: qsTr("Core clock"); value: win.mhz(gpuPanel.modelData.sclk_mhz) }
                            StatLine {
                                label: qsTr("Memory clock")
                                value: (gpuPanel.modelData.mclk_mhz !== undefined && gpuPanel.modelData.mclk_mhz !== null) ? win.mhz(gpuPanel.modelData.mclk_mhz) : qsTr("not exposed")
                            }
                            StatLine {
                                label: qsTr("P-state")
                                value: gpuPanel.modelData.pstate ? String(gpuPanel.modelData.pstate) : qsTr("not reported")
                            }
                            StatLine {
                                label: qsTr("PCI ID")
                                value: (gpuPanel.modelData.vendor_id && gpuPanel.modelData.device_id) ? (gpuPanel.modelData.vendor_id + ":" + gpuPanel.modelData.device_id) : qsTr("not reported")
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    kicker: qsTr("CAPABILITIES")
                    pipKind: win.invLoaded ? "ice" : "off"
                    live: !win.invLoaded
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: capCol.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        ColumnLayout {
                            id: capCol
                            width: parent.width
                            spacing: Theme.s2
                            StatLine { label: qsTr("Renders on"); value: (win.inv.gpu_caps && win.inv.gpu_caps.session_vendor) ? String(win.inv.gpu_caps.session_vendor).toUpperCase() : "—"; strong: true }
                            StatLine { label: qsTr("OpenGL renderer"); value: (win.inv.gpu_caps) ? win.n(win.inv.gpu_caps.gl_renderer) : "—" }
                            StatLine { label: qsTr("OpenGL version"); value: (win.inv.gpu_caps) ? win.n(win.inv.gpu_caps.gl_version) : "—" }
                            StatLine { label: qsTr("VA-API driver"); value: (win.inv.gpu_caps) ? win.n(win.inv.gpu_caps.vaapi_driver) : "—" }
                            StatLine { label: qsTr("VA-API profiles"); value: (win.inv.gpu_caps && win.inv.gpu_caps.vaapi_profiles) ? String(win.inv.gpu_caps.vaapi_profiles) : "—" }
                            Repeater {
                                model: (win.inv.gpu_caps && win.inv.gpu_caps.vulkan) ? win.inv.gpu_caps.vulkan : []
                                StatLine {
                                    id: vkRow
                                    required property var modelData
                                    label: qsTr("Vulkan %1").arg(vkRow.modelData.type || "")
                                    value: win.n(vkRow.modelData.name) + (win.hasValue(vkRow.modelData.api) ? (" · " + vkRow.modelData.api) : "")
                                }
                            }
                        }
                    }
                }
            }

            // ── MEMORY ─────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Memory"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Memory")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: !!win.mem.total
                        text: win.mem.total ? win.gib(win.mem.total) : ""
                        on: true
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: win.gridColumns(4, 220, width)
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("IN USE")
                        value: win.mem.total ? win.gib(win.mem.used).replace(" GiB", "") : "—"
                        unit: win.mem.total ? "GiB" : ""
                        telemetry: win.mem.total ? (Number(win.mem.pct).toFixed(0) + "% · total − available") : ""
                        pipKind: Number(win.mem.pct) >= 90 ? "magma" : "ice"
                        fill: win.frac(win.mem.used, win.mem.total)
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("AVAILABLE")
                        value: win.mem.total ? win.gib(win.mem.available).replace(" GiB", "") : "—"
                        unit: win.mem.total ? "GiB" : ""
                        telemetry: qsTr("reclaimable")
                        pipKind: "ice"
                        fill: win.frac(win.mem.available, win.mem.total)
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("CACHE")
                        value: win.mem.total ? win.gib(win.mem.cached).replace(" GiB", "") : "—"
                        unit: win.mem.total ? "GiB" : ""
                        telemetry: qsTr("page cache")
                        pipKind: "ice"
                        fill: win.frac(win.mem.cached, win.mem.total)
                    }
                    AppCard {
                        Layout.fillWidth: true
                        kicker: qsTr("SWAP")
                        value: (win.mem.swap && win.mem.swap.total) ? win.gib(win.mem.swap.used).replace(" GiB", "") : "—"
                        unit: (win.mem.swap && win.mem.swap.total) ? "GiB" : ""
                        telemetry: (win.mem.swap && win.mem.swap.total) ? (qsTr("of %1").arg(win.gib(win.mem.swap.total))) : qsTr("none")
                        pipKind: (win.mem.swap && Number(win.mem.swap.pct) >= 50) ? "magma" : "ice"
                        fill: (win.mem.swap && win.mem.swap.total) ? win.frac(win.mem.swap.used, win.mem.swap.total) : -1
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("COMPOSITION")
                        trailing: win.mem.total ? (Number(win.mem.pct).toFixed(0) + "%") : ""
                        StackBar {
                            Layout.topMargin: Theme.s2
                            implicitHeight: 20
                            segments: win.mem.total ? [
                                { frac: win.frac(win.mem.used, win.mem.total), color: Theme.tokenAccentPrimary },
                                { frac: win.frac(Math.min(win.mem.cached || 0, win.mem.available || 0), win.mem.total), color: Theme.soften(Theme.tokenAccentPrimary, 0.45) }
                            ] : []
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s1
                            spacing: Theme.s4
                            RowLayout {
                                spacing: Theme.s2
                                Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.tokenAccentPrimary; Layout.alignment: Qt.AlignVCenter }
                                Text { renderType: Theme.textCrisp; text: qsTr("In use"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                            }
                            RowLayout {
                                spacing: Theme.s2
                                Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.soften(Theme.tokenAccentPrimary, 0.45); Layout.alignment: Qt.AlignVCenter }
                                Text { renderType: Theme.textCrisp; text: qsTr("Cache"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                            }
                            RowLayout {
                                spacing: Theme.s2
                                Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.soften(Theme.tokenAccentPrimary, 0.10); border.width: 1; border.color: Theme.soften(win.iceHairline, 0.45); Layout.alignment: Qt.AlignVCenter }
                                Text { renderType: Theme.textCrisp; text: qsTr("Free"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                            }
                            Item { Layout.fillWidth: true }
                        }
                        StatLine { label: qsTr("Total"); value: win.mem.total ? win.gib(win.mem.total) : "—" }
                        StatLine { label: qsTr("In use"); value: win.mem.total ? win.gib(win.mem.used) : "—" }
                        StatLine { label: qsTr("Cached"); value: win.mem.total ? win.gib(win.mem.cached) : "—" }
                        StatLine { label: qsTr("Buffers"); value: win.mem.total ? win.gib(win.mem.buffers) : "—" }
                        StatLine { label: qsTr("Shared"); value: win.mem.total ? win.gib(win.mem.shmem) : "—" }
                        StatLine { label: qsTr("Available"); value: win.mem.total ? win.gib(win.mem.available) : "—" }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("SWAP & COMPRESSION")
                        Repeater {
                            model: (win.mem.swap && win.mem.swap.devices) ? win.mem.swap.devices : []
                            MeterRow {
                                required property var modelData
                                labelW: 92
                                valueW: 118
                                label: (modelData.kind === "zram" ? "zram" : String(modelData.name).split("/").pop())
                                value: win.gib(modelData.used) + " / " + win.gib(modelData.total)
                                fill: win.frac(modelData.used, modelData.total)
                            }
                        }
                        StatLine {
                            label: qsTr("zram codec")
                            value: {
                                var ds = (win.mem.swap && win.mem.swap.devices) ? win.mem.swap.devices : [];
                                for (var i = 0; i < ds.length; i++)
                                    if (ds[i].kind === "zram")
                                        return win.n(ds[i].comp);
                                return qsTr("none");
                            }
                        }
                        StatLine {
                            label: qsTr("DIMM sensor")
                            value: win.findTemp(["spd5118", "dimm"]) ? (String(win.toDisplay(win.findTemp(["spd5118", "dimm"]).c)) + win.degSuffix()) : qsTr("none")
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s2
                            text: qsTr("Per-slot size, speed and part numbers live in SMBIOS, which needs privileged access this app deliberately does not take on a live poll. What is shown here is read without elevation.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            wrapMode: Text.WordWrap
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
            }

            // ── STORAGE ────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Storage"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Storage")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    ChipTag {
                        Layout.alignment: Qt.AlignVCenter
                        visible: win.invLoaded && !!(win.inv.storage && win.inv.storage.disks)
                        text: ((win.inv.storage && win.inv.storage.disks) ? win.inv.storage.disks.length : 0) + qsTr(" disk(s)")
                        on: true
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Repeater {
                        model: (win.inv.storage && win.inv.storage.disks) ? win.inv.storage.disks : []
                        Panel {
                            id: diskPanel
                            required property var modelData
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            kicker: (win.hasValue(diskPanel.modelData.tran) ? String(diskPanel.modelData.tran).toUpperCase() : qsTr("TRANSPORT NOT REPORTED")) + " · "
                                    + (diskPanel.modelData.rotational === true ? qsTr("HDD")
                                       : (diskPanel.modelData.rotational === false ? qsTr("SSD") : qsTr("type not reported")))
                            trailing: win.n(diskPanel.modelData.name)
                            StatLine { label: qsTr("Model"); value: win.n(diskPanel.modelData.model); strong: true }
                            StatLine { label: qsTr("Capacity"); value: win.hasValue(diskPanel.modelData.size) ? win.tib(diskPanel.modelData.size) : qsTr("not reported") }
                            StatLine {
                                label: qsTr("Temperature")
                                value: (diskPanel.modelData.temp !== null && diskPanel.modelData.temp !== undefined) ? (String(win.toDisplay(diskPanel.modelData.temp)) + win.degSuffix()) : qsTr("no sensor")
                            }
                            StatLine {
                                label: qsTr("SMART health")
                                value: win.smartStatus(diskPanel.modelData.smart)
                                tone: win.smartTone(diskPanel.modelData.smart)
                            }
                            StatLine {
                                label: qsTr("Power-on hours")
                                value: win.smartValue(diskPanel.modelData.smart, "power_on_hours", "")
                            }
                            StatLine {
                                label: qsTr("Wear")
                                value: win.smartValue(diskPanel.modelData.smart, "wear_pct", "%")
                            }
                            Item { Layout.fillHeight: true }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    kicker: qsTr("FILESYSTEMS")
                    pipKind: win.invLoaded ? "ice" : "off"
                    live: !win.invLoaded
                    Repeater {
                        model: (win.inv.storage && win.inv.storage.mounts) ? win.inv.storage.mounts : []
                        MeterRow {
                            required property var modelData
                            labelW: 120
                            valueW: 168
                            label: String(modelData.target) + "  " + String(modelData.fstype)
                            value: win.gib(modelData.used) + " / " + win.gib(modelData.size)
                            warn: Number(modelData.pct) >= 90
                            fill: win.frac(modelData.pct, 100)
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // ── NETWORK ────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Network"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Network")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: netCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: netCol
                        width: parent.width
                        spacing: Theme.s4
                        Repeater {
                            model: win.net || []
                            Panel {
                                id: netPanel
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: netBody.implicitHeight + 2 * Theme.s5 + Theme.s6
                                kicker: win.n(netPanel.modelData.name) + " · " + win.netKindLabel(netPanel.modelData.kind)
                                trailing: win.hasValue(netPanel.modelData.state) ? String(netPanel.modelData.state).toUpperCase() : qsTr("STATE NOT REPORTED")
                                pipKind: netPanel.modelData.state === "up" ? "ice" : "off"
                                live: (Number(netPanel.modelData.rx_rate) + Number(netPanel.modelData.tx_rate)) > 200000
                                ColumnLayout {
                                    id: netBody
                                    Layout.fillWidth: true
                                    spacing: Theme.s2
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s6
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s2
                                            StatLine {
                                                label: qsTr("Link speed")
                                                value: win.linkSpeed(netPanel.modelData.speed_mbps)
                                            }
                                            StatLine { label: qsTr("MAC"); value: netPanel.modelData.mac ? netPanel.modelData.mac : "—" }
                                            StatLine { label: qsTr("MTU"); value: win.n(netPanel.modelData.mtu) }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s2
                                            StatLine { label: qsTr("Down"); value: win.rate(netPanel.modelData.rx_rate, netPanel.modelData.rate_reason) }
                                            StatLine { label: qsTr("Up"); value: win.rate(netPanel.modelData.tx_rate, netPanel.modelData.rate_reason) }
                                            StatLine {
                                                label: qsTr("Addresses")
                                                value: (netPanel.modelData.addrs && netPanel.modelData.addrs.length) ? netPanel.modelData.addrs.join("  ") : qsTr("none")
                                            }
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        visible: !!(netPanel.modelData.wifi && netPanel.modelData.wifi.connected)
                                        MeterRow {
                                            labelW: 80
                                            valueW: 128
                                            label: qsTr("Signal")
                                            value: win.wifiSignalText(netPanel.modelData.wifi)
                                            fill: netPanel.modelData.wifi ? win.signalFill(netPanel.modelData.wifi.signal_dbm) : 0
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s6
                                            StatLine { label: qsTr("SSID"); value: netPanel.modelData.wifi ? win.n(netPanel.modelData.wifi.ssid) : "—" }
                                            StatLine { label: qsTr("Band"); value: netPanel.modelData.wifi ? win.wifiBand(netPanel.modelData.wifi.freq_mhz) : "—" }
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: Theme.s6
                                            StatLine { label: qsTr("Rx rate"); value: win.wifiLinkText(netPanel.modelData.wifi, "rx_mbit") }
                                            StatLine { label: qsTr("Tx rate"); value: win.wifiLinkText(netPanel.modelData.wifi, "tx_mbit") }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── SYSTEM ─────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "System"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("System")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    IceBtn {
                        text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
                        onTapped: win.kick(invSnap)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("FIRMWARE & PLATFORM")
                        pipKind: win.invLoaded ? "ice" : "off"
                        live: !win.invLoaded
                        StatLine { label: qsTr("Vendor"); value: (win.inv.firmware) ? win.n(win.inv.firmware.vendor) : "—" }
                        StatLine { label: qsTr("Product"); value: (win.inv.firmware) ? win.n(win.inv.firmware.product) : "—"; strong: true }
                        StatLine { label: qsTr("Board"); value: (win.inv.firmware) ? win.n(win.inv.firmware.board) : "—" }
                        StatLine { label: qsTr("Chassis"); value: (win.inv.firmware) ? win.n(win.inv.firmware.chassis) : "—" }
                        StatLine {
                            label: qsTr("BIOS")
                            value: (win.inv.firmware) ? (win.n(win.inv.firmware.bios_version) + (win.inv.firmware.bios_date ? (" · " + win.inv.firmware.bios_date) : "")) : "—"
                        }
                        StatLine { label: qsTr("Boot mode"); value: (win.inv.firmware) ? win.n(win.inv.firmware.boot_mode) : "—" }
                        StatLine {
                            label: qsTr("Secure Boot")
                            value: {
                                if (!win.inv.firmware)
                                    return "—";
                                if (win.inv.firmware.secure_boot === true)
                                    return qsTr("enabled");
                                if (win.inv.firmware.secure_boot === false)
                                    return qsTr("disabled");
                                return qsTr("unavailable");
                            }
                            tone: (win.inv.firmware && win.inv.firmware.secure_boot === true) ? Theme.ok : Theme.text
                        }
                        StatLine {
                            label: qsTr("TPM")
                            value: (win.inv.firmware && win.inv.firmware.tpm && win.inv.firmware.tpm.present)
                                   ? (qsTr("present") + (win.inv.firmware.tpm.version ? (" · v" + win.inv.firmware.tpm.version) : ""))
                                   : ((win.inv.firmware) ? qsTr("absent") : "—")
                            tone: (win.inv.firmware && win.inv.firmware.tpm && win.inv.firmware.tpm.present) ? Theme.ok : Theme.text
                        }
                        StatLine { label: qsTr("Kernel"); value: (win.inv.firmware) ? win.n(win.inv.firmware.kernel) : "—" }
                        StatLine { label: qsTr("Architecture"); value: (win.inv.firmware) ? win.n(win.inv.firmware.arch) : "—" }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("DISPLAYS")
                        pipKind: win.invLoaded ? "ice" : "off"
                        live: !win.invLoaded
                        Repeater {
                            model: (win.inv.displays) ? win.inv.displays : []
                            ColumnLayout {
                                id: displayRow
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s1
                                spacing: 1
                                StatLine {
                                    label: win.n(displayRow.modelData.name) + (displayRow.modelData.focused ? qsTr(" (focused)") : "")
                                    value: win.displayMode(displayRow.modelData)
                                    strong: true
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.displayDesc(displayRow.modelData)
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("PCI DEVICES")
                        trailing: (win.inv.pci) ? String(win.inv.pci.length) : ""
                        pipKind: win.invLoaded ? "ice" : "off"
                        live: !win.invLoaded
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: pciCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: pciCol
                                width: parent.width
                                spacing: 1
                                Repeater {
                                    model: (win.inv.pci) ? win.inv.pci : []
                                    RowLayout {
                                        id: pciRow
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.preferredWidth: 62
                                            text: pciRow.modelData.slot
                                            color: FaceKit.instDim
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tMicro
                                            font.features: ({ "tnum": 1 })
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: String(pciRow.modelData.device)
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tMicro
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.preferredWidth: 96
                                            text: String(pciRow.modelData.cls)
                                            color: FaceKit.instMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tMicro
                                            horizontalAlignment: Text.AlignRight
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 2
                        spacing: Theme.s4
                        Panel {
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            kicker: qsTr("USB DEVICES")
                            pipKind: win.invLoaded ? "ice" : "off"
                            live: !win.invLoaded
                            Repeater {
                                model: (win.inv.usb) ? win.inv.usb : []
                                StatLine {
                                    required property var modelData
                                    label: String(modelData.product).replace(/_/g, " ")
                                    value: win.usbSpeed(modelData.speed_mbps)
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                visible: win.invLoaded && (!win.inv.usb || win.inv.usb.length === 0)
                                text: qsTr("No USB devices enumerated, or lsusb is unavailable.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                wrapMode: Text.WordWrap
                            }
                            Item { Layout.fillHeight: true }
                        }
                        Panel {
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            kicker: qsTr("INPUT DEVICES")
                            pipKind: win.invLoaded ? "ice" : "off"
                            live: !win.invLoaded
                            Flickable {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: inpCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: inpCol
                                    width: parent.width
                                    spacing: 1
                                    Repeater {
                                        model: (win.inv.inputs) ? win.inv.inputs : []
                                        Text {
                                            renderType: Theme.textCrisp
                                            required property var modelData
                                            Layout.fillWidth: true
                                            text: String(modelData)
                                            color: FaceKit.instDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tMicro
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── FANS ──────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Fans"
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: qsTr("Fans")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    LiveMark {
                        actual: HardwareCaps.fanMode === win.wantFan && win.wantFan.length > 0
                        want: true
                        armed: fanMark.armed
                        failed: fanMark.failed
                    }
                    SetChoice {
                        id: fanChoice
                        visible: HardwareCaps.canSetFan
                        value: HardwareCaps.fanMode
                        segmentLimit: 4
                        options: {
                            var out = [];
                            for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
                                var m = HardwareCaps.fanModes[i];
                                out.push({ value: m.value, label: win.fanLabel(m.value) });
                            }
                            return out;
                        }
                        onChosen: function (v) { win.setFan(v); }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.hasFans && !HardwareCaps.canSetFan
                    text: HardwareCaps.pwm.length > 0
                          ? qsTr("This machine's PWM is read-only — the firmware owns the fans. Readings only.")
                          : qsTr("RPM only. This hardware does not expose fan control.")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    clip: true
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: HardwareCaps.canSetFan
                    text: qsTr("Automatic hands the fans back to the firmware. The other steps are the speeds this controller can actually tell apart — not a percentage dial.")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    clip: true
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 160
                    spacing: Theme.s4
                    Repeater {
                        model: win.fans
                        AppCard {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            kicker: String(modelData.name || qsTr("Fan"))
                            value: win.hasValue(modelData.rpm) ? String(modelData.rpm) : qsTr("not reported")
                            unit: win.hasValue(modelData.rpm) ? qsTr("rpm") : ""
                            telemetry: (modelData.min !== undefined && modelData.max !== undefined)
                                       ? (modelData.min + " – " + modelData.max)
                                       : ""
                            pipKind: win.fanFill(modelData) >= 0.85 ? "magma" : "ice"
                            fill: win.fanFill(modelData)
                        }
                    }
                }
            }

            // ── THERMAL ───────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Thermal"
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Thermal")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tDisplay
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    clip: true
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Warn above %1%2 · magma pip on the hottest if it crosses.")
                          .arg(win.toDisplay(win.warnTemp)).arg(win.degSuffix())
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    clip: true
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: thermGrid.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    GridLayout {
                        id: thermGrid
                        width: parent.width
                        columns: win.gridColumns(3, 220, width)
                        rowSpacing: Theme.s4
                        columnSpacing: Theme.s4
                        Repeater {
                            model: win.temps
                            AppCard {
                                required property var modelData
                                Layout.fillWidth: true
                                kicker: String(modelData.name || qsTr("sensor"))
                                value: String(win.toDisplay(modelData.c))
                                unit: win.degSuffix()
                                telemetry: modelData.crit ? (qsTr("crit %1").arg(win.toDisplay(modelData.crit))) : ""
                                pipKind: Number(modelData.c) >= win.warnTemp ? "magma" : "ice"
                                live: Number(modelData.c) >= win.warnTemp
                                fill: win.tempFill(modelData.c)
                            }
                        }
                    }
                }
            }

            // ── PROFILES ──────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Profiles"
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Profiles")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tDisplay
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    clip: true
                }
                GridLayout {
                    id: profileGrid
                    Layout.fillWidth: true
                    columns: win.gridColumns(4, 220, width)
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    Repeater {
                        model: win.profiles
                        AppCard {
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            kicker: String(modelData.name || qsTr("Profile"))
                            value: String(modelData.governor || "—")
                            telemetry: (modelData.boost ? qsTr("boost on") : qsTr("boost off"))
                                       + (HardwareCaps.canSetFan && modelData.fan_mode ? (" · " + win.fanLabel(modelData.fan_mode)) : "")
                            pipKind: index === win.profIdx ? "ice" : "off"
                            selected: index === win.profIdx
                            onActivated: win.loadEditor(index)
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    AppCard {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: 118
                        kicker: win.editName.length ? win.editName.toUpperCase() : qsTr("PROFILE")
                        value: win.editGov.length ? win.editGov : "—"
                        telemetry: win.editDesc
                        pipKind: "ice"
                    }
                    ColumnLayout {
                        Layout.preferredWidth: 280
                        Layout.maximumWidth: 280
                        Layout.fillHeight: true
                        spacing: Theme.s3
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, 0.62)
                            border.width: 1
                            border.color: Theme.soften(win.iceHairline, nameHov.hovered ? 0.85 : 0.45)
                            TextInput {
                                renderType: Theme.textCrisp
                                id: nameField
                                FieldMenu { target: nameField }   // Phase 10: Cut / Copy / Paste / Select all
                                anchors.fill: parent
                                anchors.margins: 8
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                text: win.editName
                                clip: true
                                onTextChanged: win.editName = text
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.fill: nameField
                                visible: nameField.text.length === 0 && !nameField.activeFocus
                                text: qsTr("Name")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                enabled: false
                            }
                            HoverHandler { id: nameHov }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, 0.62)
                            border.width: 1
                            border.color: Theme.soften(win.iceHairline, descHov.hovered ? 0.85 : 0.45)
                            TextInput {
                                renderType: Theme.textCrisp
                                id: descField
                                FieldMenu { target: descField }   // Phase 10: Cut / Copy / Paste / Select all
                                anchors.fill: parent
                                anchors.margins: 8
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                text: win.editDesc
                                clip: true
                                onTextChanged: win.editDesc = text
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.fill: descField
                                visible: descField.text.length === 0 && !descField.activeFocus
                                text: qsTr("Description")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                enabled: false
                            }
                            HoverHandler { id: descHov }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Governor")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                clip: true
                            }
                            Item { Layout.fillWidth: true }
                            SetChoice {
                                id: editGovChoice
                                visible: HardwareCaps.hasGovernor
                                value: win.editGov
                                options: {
                                    var out = [];
                                    var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
                                    for (var i = 0; i < ch.length; i++)
                                        out.push({ value: ch[i], label: ch[i] });
                                    return out;
                                }
                                onChosen: function (v) { win.editGov = v; }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: HardwareCaps.canSetFan
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("Fans")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                clip: true
                            }
                            Item { Layout.fillWidth: true }
                            SetChoice {
                                id: editFanChoice
                                value: win.editFan
                                options: {
                                    var out = [];
                                    for (var i = 0; i < HardwareCaps.fanModes.length; i++) {
                                        var m = HardwareCaps.fanModes[i];
                                        out.push({ value: m.value, label: win.fanLabel(m.value) });
                                    }
                                    return out;
                                }
                                onChosen: function (v) { win.editFan = v; }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("CPU Boost")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                clip: true
                            }
                            Item { Layout.fillWidth: true }
                            SetSwitch {
                                checked: win.editBoost
                                enabled: win.hasBoost
                                onToggled: function (v) { win.editBoost = v; }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            IceBtn {
                                text: qsTr("Save")
                                onTapped: win.saveEditor()
                            }
                            IceBtn {
                                text: qsTr("Apply now")
                                primary: true
                                onTapped: {
                                    if (win.profIdx >= 0 && win.profIdx < win.profiles.length)
                                        win.applyProfile(win.profiles[win.profIdx]);
                                }
                            }
                            IceBtn {
                                text: qsTr("New")
                                onTapped: win.kick(profNew)
                            }
                        }
                        SetButton {
                            text: qsTr("Delete profile")
                            danger: true
                            confirmText: qsTr("Delete %1").arg(win.editName || qsTr("profile"))
                            enabled: win.profiles.length > 1
                            onClicked: {
                                profDel.want = win.editName;
                                win.kick(profDel);
                            }
                        }
                    }
                }
            }

            // ── RGB ───────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "RGB"
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("RGB")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tDisplay
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    clip: true
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.rgb.n ? qsTr("OpenRGB — %1 device(s) ready").arg(win.rgb.n)
                                    : qsTr("OpenRGB — no devices reported")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    clip: true
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Repeater {
                        model: win.rgbNames
                        Item {
                            id: rgbSwatch
                            required property var modelData
                            width: 72
                            height: 96
                            scale: swTap.pressed ? 0.985 : (swHov.hovered ? 1.012 : 1.0)
                            Behavior on scale {
                                NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                            }
                            Rectangle {
                                id: well
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                width: 44
                                height: 44
                                radius: 22
                                color: Theme.soften(Theme.void_, 0.85)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 36
                                    height: 36
                                    radius: 18
                                    color: win.swatchColor(String(rgbSwatch.modelData))
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: 22
                                    color: Theme.shelfNone
                                    border.width: (win.rgbName === rgbSwatch.modelData || swHov.hovered) ? 1 : 0
                                    border.color: win.iceFocus
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: well.bottom
                                anchors.topMargin: 6
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: String(rgbSwatch.modelData)
                                color: win.rgbName === rgbSwatch.modelData ? Theme.text : FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: win.rgbName === rgbSwatch.modelData ? Theme.wStrong : Font.Normal
                                elide: Text.ElideRight
                                clip: true
                            }
                            HoverHandler { id: swHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                id: swTap
                                onTapped: {
                                    win.rgbName = String(rgbSwatch.modelData);
                                    rgbSet.want = String(rgbSwatch.modelData);
                                    win.kick(rgbSet);
                                }
                            }
                        }
                    }
                }
                Row {
                    spacing: Theme.s3
                    Repeater {
                        model: [
                            { id: "static", label: qsTr("Static") },
                            { id: "rainbow", label: qsTr("Rainbow") },
                            { id: "breathing", label: qsTr("Breathing") },
                            { id: "off", label: qsTr("All off") }
                        ]
                        IceBtn {
                            required property var modelData
                            text: modelData.label
                            onTapped: {
                                if (modelData.id === "static") {
                                    rgbSet.want = win.rgbName;
                                    win.kick(rgbSet);
                                } else {
                                    rgbMode.want = modelData.id;
                                    win.kick(rgbMode);
                                }
                            }
                        }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    kicker: qsTr("DEVICES")
                    trailing: win.rgb.n ? qsTr("%1 controller(s)").arg(win.rgb.n) : ""
                    Repeater {
                        model: win.rgb.devices || []
                        StatLine {
                            required property var modelData
                            label: "#" + modelData.id
                            value: String(modelData.name || qsTr("unnamed device"))
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: !win.rgb.devices || win.rgb.devices.length === 0
                        text: qsTr("OpenRGB is installed, but this scan did not return a controllable device.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // ── POWER ─────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Power"
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Power")
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tDisplay
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    clip: true
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Power mode")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    SetChoice {
                        visible: win.hasPower
                        value: win.power.active || ""
                        options: {
                            var out = [];
                            var modes = win.power.modes || [];
                            for (var i = 0; i < modes.length; i++)
                                out.push({ value: modes[i], label: win.powerLabel(modes[i]) });
                            return out;
                        }
                        onChosen: function (v) { win.setPower(v); }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !win.hasPower
                        text: qsTr("No power-profiles-daemon on this machine.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        visible: win.hasPower
                        text: qsTr("via %1").arg(win.power.via || "")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    visible: HardwareCaps.canSetProfile && !win.hasPower
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Firmware profile")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    LiveMark {
                        actual: !!(HardwareCaps.platformProfile && HardwareCaps.platformProfile.value === win.wantPlat)
                        want: true
                        armed: platMark.armed
                        failed: platMark.failed
                    }
                    SetChoice {
                        id: platChoice
                        value: HardwareCaps.platformProfile ? HardwareCaps.platformProfile.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.platformProfile ? (HardwareCaps.platformProfile.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: win.powerLabel(ch[i]) });
                            return out;
                        }
                        onChosen: function (v) { win.setPlat(v); }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("CPU governor")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    LiveMark {
                        actual: !!(HardwareCaps.governor && HardwareCaps.governor.value === win.wantGov)
                        want: true
                        armed: govMark.armed
                        failed: govMark.failed
                    }
                    SetChoice {
                        id: govChoice
                        visible: HardwareCaps.canSetGovernor
                        value: HardwareCaps.governor ? HardwareCaps.governor.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.governor ? (HardwareCaps.governor.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: ch[i] });
                            return out;
                        }
                        onChosen: function (v) { win.setGov(v); }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !HardwareCaps.canSetGovernor
                        text: HardwareCaps.hasGovernor
                              ? qsTr("Governor is exposed but nothing may write it.")
                              : qsTr("This machine has no cpufreq governor.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    visible: HardwareCaps.hasEpp
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Energy preference")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    LiveMark {
                        actual: !!(HardwareCaps.epp && HardwareCaps.epp.value === win.wantEpp)
                        want: true
                        armed: eppMark.armed
                        failed: eppMark.failed
                    }
                    SetChoice {
                        id: eppChoice
                        visible: HardwareCaps.canSetEpp
                        segmentLimit: 2
                        value: HardwareCaps.epp ? HardwareCaps.epp.value : ""
                        options: {
                            var out = [];
                            var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                            for (var i = 0; i < ch.length; i++)
                                out.push({ value: ch[i], label: String(ch[i]).replace(/_/g, " ") });
                            return out;
                        }
                        onChosen: function (v) { win.setEpp(v); }
                    }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("CPU Boost")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    LiveMark {
                        actual: win.boost === true
                        want: win.wantBoost
                        armed: boostMark.armed
                        failed: boostMark.failed
                    }
                    SetSwitch {
                        checked: win.boost === true
                        enabled: win.hasBoost
                        pending: boostMark.pending
                        failed: boostMark.failed
                        onToggled: function (v) { win.setBoost(v); }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !win.hasBoost
                        text: qsTr("No cpufreq/boost and no intel_pstate/no_turbo on this kernel.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: win.gridColumns(3, 220, width)
                    rowSpacing: Theme.s4
                    columnSpacing: Theme.s4
                    AppCard {
                        kicker: qsTr("GOVERNOR")
                        value: (HardwareCaps.governor && HardwareCaps.governor.value)
                               ? String(HardwareCaps.governor.value) : (win.cpu.governor || "—")
                        telemetry: win.cpu.driver || ""
                        pipKind: "ice"
                    }
                    AppCard {
                        kicker: qsTr("BOOST")
                        value: win.hasBoost ? (win.boost ? qsTr("ON") : qsTr("OFF")) : "—"
                        telemetry: qsTr("turbo / precision boost")
                        pipKind: win.boost ? "ice" : "off"
                    }
                    AppCard {
                        kicker: qsTr("UPTIME")
                        value: (win.uptime && win.uptime.text) ? String(win.uptime.text) : "—"
                        pipKind: "off"
                    }
                    AppCard {
                        kicker: qsTr("PER-CORE FREQ")
                        value: win.cpu.freq ? String(win.cpu.freq.avg) : "—"
                        unit: win.cpu.freq ? qsTr("MHz") : ""
                        telemetry: win.cpu.freq ? (qsTr("min %1 · max %2").arg(win.cpu.freq.min).arg(win.cpu.freq.max)) : ""
                        pipKind: "ice"
                        fill: win.cpu.freq && win.cpu.freq.max ? Math.max(0, Math.min(1, Number(win.cpu.freq.avg) / Number(win.cpu.freq.max))) : -1
                    }
                    AppCard {
                        kicker: qsTr("BATTERY")
                        value: win.batt.present && win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—"
                        unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
                        telemetry: win.batt.present ? win.n(win.batt.status) : qsTr("desktop — no battery")
                        pipKind: (win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= 15) ? "magma" : (win.batt.present ? "ice" : "off")
                        fill: win.batt.present ? win.frac(win.batt.pct, 100) : -1
                    }
                    AppCard {
                        kicker: qsTr("POWER PROFILE")
                        value: win.powerLabel(win.profile)
                        telemetry: win.host
                        pipKind: win.profile.length ? "ice" : "off"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    spacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: !!win.batt.present
                        kicker: qsTr("BATTERY HEALTH")
                        trailing: win.batt.name ? String(win.batt.name) : ""
                        MeterRow {
                            labelW: 64
                            valueW: 96
                            label: qsTr("Capacity")
                            value: (win.hasValue(win.batt.full_wh) && win.hasValue(win.batt.design_wh))
                                   ? (Number(win.batt.full_wh).toFixed(1) + " / " + Number(win.batt.design_wh).toFixed(1) + " Wh")
                                   : qsTr("not reported")
                            fill: win.frac(win.batt.full_wh, win.batt.design_wh)
                        }
                        StatLine {
                            label: qsTr("Health")
                            value: win.hasValue(win.batt.health_pct) ? (win.batt.health_pct + "%") : qsTr("not reported")
                            tone: (win.hasValue(win.batt.health_pct) && win.batt.health_pct < 80) ? Theme.warn : Theme.text
                        }
                        StatLine { label: qsTr("Cycles"); value: (win.batt.cycle_count !== null && win.batt.cycle_count !== undefined) ? String(win.batt.cycle_count) : qsTr("not reported") }
                        StatLine { label: qsTr("Charge now"); value: win.hasValue(win.batt.now_wh) ? (Number(win.batt.now_wh).toFixed(1) + " Wh") : qsTr("not reported") }
                        StatLine { label: qsTr("Technology"); value: win.n(win.batt.technology) }
                        StatLine { label: qsTr("Cell"); value: win.n(win.batt.model) }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: !!win.batt.present
                        kicker: qsTr("POWER FLOW")
                        pipKind: win.batt.ac ? "ice" : "magma"
                        StatLine {
                            label: qsTr("Status")
                            value: win.batt.status ? String(win.batt.status) : "—"
                            strong: true
                        }
                        StatLine {
                            label: qsTr("AC adapter")
                            value: win.batt.ac === true ? qsTr("connected") : (win.batt.ac === false ? qsTr("on battery") : "—")
                            tone: win.batt.ac === true ? Theme.ok : Theme.text
                        }
                        StatLine {
                            label: qsTr("Draw")
                            value: (win.batt.power_w !== null && win.batt.power_w !== undefined) ? (Number(win.batt.power_w).toFixed(2) + " W") : qsTr("not reported")
                        }
                        StatLine {
                            label: qsTr("Voltage")
                            value: win.hasValue(win.batt.voltage_v) ? (Number(win.batt.voltage_v).toFixed(2) + " V") : qsTr("not reported")
                        }
                        StatLine {
                            label: (win.batt.time_kind === "full") ? qsTr("To full") : qsTr("Remaining")
                            value: win.hasValue(win.batt.time_min) ? (Math.floor(win.batt.time_min / 60) + "h " + (win.batt.time_min % 60) + "m") : qsTr("steady / not discharging")
                        }
                        StatLine { label: qsTr("Vendor"); value: win.n(win.batt.manufacturer) }
                        Item { Layout.fillHeight: true }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        visible: !win.batt.present
                        kicker: qsTr("BATTERY")
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: qsTr("No battery is present — this machine runs on AC only. Governor, boost and the power profile above are the levers that matter here.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
            }

            // ── PROCESSES ─────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Processes"
                spacing: Theme.s3
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Processes")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tDisplay
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        clip: true
                    }
                    Item { Layout.fillWidth: true }
                    SetButton {
                        text: qsTr("End task")
                        enabled: win.selPid > 1
                        onClicked: {
                            var pid = win.selPid, nm = "";
                            for (var i = 0; i < win.procs.length; i++)
                                if (win.procs[i].pid === pid) nm = String(win.procs[i].name || "");
                            ask.show({ title: qsTr("End this task?"),
                                       body: qsTr("It is asked to close. Unsaved work in it may be lost. If it belongs to another user you will be asked for the administrator password."),
                                       detail: (nm.length ? nm + "  " : "") + "(PID " + pid + ")",
                                       choices: [{ id: "go", label: qsTr("End task") }], defaultId: "go",
                                       cancelLabel: qsTr("Keep running") },
                                     function (id) { if (id === "go") { killer.pid = pid; win.kick(killer); } });
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        radius: Theme.r1
                        color: Theme.soften(Theme.void_, 0.62)
                        border.width: 1
                        border.color: Theme.soften(win.iceHairline, filtHov.hovered ? 0.85 : 0.45)
                        TextInput {
                            renderType: Theme.textCrisp
                            id: filtField
                            FieldMenu { target: filtField }   // Phase 10: Cut / Copy / Paste / Select all
                            anchors.fill: parent
                            anchors.margins: 8
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            clip: true
                            onTextChanged: win.procFilter = text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.fill: filtField
                            visible: filtField.text.length === 0 && !filtField.activeFocus
                            text: qsTr("Filter processes…")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            enabled: false
                        }
                        HoverHandler { id: filtHov }
                    }
                    Repeater {
                        model: [
                            { id: "cpu", label: qsTr("CPU%") },
                            { id: "rss", label: qsTr("MEM") },
                            { id: "pid", label: qsTr("PID") },
                            { id: "name", label: qsTr("Name") }
                        ]
                        IceBtn {
                            required property var modelData
                            text: modelData.label
                            checked: win.procSort === modelData.id
                            onTapped: win.procSort = modelData.id
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 64
                        text: qsTr("PID")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: qsTr("Name")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 64
                        text: qsTr("CPU%")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.preferredWidth: 72
                        text: qsTr("RSS")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        clip: true
                    }
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: procCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: procCol
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: win.shownProcs
                            Item {
                                id: prow
                                required property var modelData
                                width: procCol.width
                                height: 30
                                readonly property bool on: win.selPid === modelData.pid
                                scale: pTap.pressed ? 0.985 : (pHov.hovered ? 1.012 : 1.0)
                                Behavior on scale {
                                    NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutQuint }
                                }
                                CutRect {
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: prow.on ? Theme.elevated : Theme.shelfNone
                                    borderWidth: (prow.on || pHov.hovered) ? 1 : 0
                                    borderColor: pHov.hovered ? win.iceFocus : Theme.soften(win.iceHairline, 0.70)
                                }
                                Rectangle {
                                    width: 3
                                    height: parent.height - 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: 1
                                    color: Theme.tokenAccentPrimary
                                    opacity: Math.max(0.15, Math.min(1, Number(prow.modelData.cpu || 0) / 40))
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s3
                                    spacing: Theme.s3
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.preferredWidth: 56
                                        text: String(prow.modelData.pid)
                                        color: FaceKit.instDim
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                        elide: Text.ElideRight
                                        clip: true
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: win.n(prow.modelData.name)
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                        clip: true
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.preferredWidth: 56
                                        text: Number(prow.modelData.cpu || 0).toFixed(1)
                                        color: FaceKit.instMuted
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                        clip: true
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.preferredWidth: 72
                                        text: win.mib(prow.modelData.rss)
                                        color: FaceKit.instMuted
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                        clip: true
                                    }
                                }
                                HoverHandler { id: pHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: pTap; onTapped: win.selPid = prow.modelData.pid }
                            }
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("%1 shown").arg(win.shownProcs.length)
                          + (win.selPid ? qsTr(" · selected PID %1").arg(win.selPid) : "")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    clip: true
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
