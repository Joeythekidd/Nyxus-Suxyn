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
    readonly property color magma: Theme.copper   // heat / warn accent (copper on the ice look)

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
        if ((win.tab === "Thermal" || win.tab === "Fans") && !sensSnap.running)
            win.kick(sensSnap);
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
        if (editEppChoice)
            editEppChoice.value = win.editEpp;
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
                row.epp = win.editEpp;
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
            return Theme.paintLayers.magma[5];   // the LED colour itself (content, see RGB_PALETTE)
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
            win.kick(devSnap);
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
                    win.pushHist("cpu", win.cpu.pct);
                    win.pushHist("mem", win.mem.pct);
                    if (win.hot)
                        win.pushHist("hot", win.hot.c);
                    if (win.gpu && win.gpu.detected && win.hasValue(win.gpu.util))
                        win.pushHist("gpu", win.gpu.util);
                    for (var gi = 0; gi < win.gpus.length; gi++) {
                        if (win.hasValue(win.gpus[gi].util))
                            win.pushHist("gpu:" + win.gpus[gi].slot, win.gpus[gi].util);
                        if (win.hasValue(win.gpus[gi].sclk_mhz))
                            win.pushHist("clk:" + win.gpus[gi].slot, win.gpus[gi].sclk_mhz);
                    }
                    if (win.batt && win.batt.present && win.hasValue(win.batt.pct))
                        win.pushHist("batt", win.batt.pct);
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
    readonly property color heat: Theme.copper
    readonly property color heatGlow: Theme.copperGlow
    readonly property var kern: (win.inv && win.inv.kernel) ? win.inv.kernel : (win.drv.kernel || ({}))

    readonly property var cats: [
        { id: "cpu", label: qsTr("Processors"), icon: "chip" },
        { id: "display", label: qsTr("Display adapters"), icon: "display" },
        { id: "monitor", label: qsTr("Monitors"), icon: "win" },
        { id: "audio", label: qsTr("Sound"), icon: "sound" },
        { id: "net", label: qsTr("Network adapters"), icon: "net" },
        { id: "storage", label: qsTr("Storage"), icon: "disk" },
        { id: "usb", label: qsTr("USB"), icon: "usb" },
        { id: "input", label: qsTr("Input devices"), icon: "kb" },
        { id: "camera", label: qsTr("Cameras"), icon: "cam" },
        { id: "bluetooth", label: qsTr("Bluetooth"), icon: "bt" },
        { id: "power", label: qsTr("Batteries & power"), icon: "battery" },
        { id: "memory", label: qsTr("Memory modules"), icon: "layers" },
        { id: "sensors", label: qsTr("Sensor chips"), icon: "temp" },
        { id: "firmware", label: qsTr("Firmware & security"), icon: "shield" },
        { id: "system", label: qsTr("System devices"), icon: "gear" }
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
                o.push({ id: f.id, name: /^Fan \d+$/.test(f.label) ? f.label : String(f.label).replace(/_/g, " "), pct: null, rpm: f.rpm, src: win.chipName(f.chip) });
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
                        o.push({ gpu: win.shortGpu(win.devs[i].name), name: String(win.devs[i].props[k][0]).slice(7), state: win.devs[i].props[k][1] });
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
        if (!name || win.modInfo.name === name)
            return;
        win.modInfo = ({ name: name, loading: true });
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
            if (gp && gp.power !== null && gp.power !== undefined)
                push("gpu/" + g + "/power", gp.power);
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
            if (keep("power") && x.power !== null && x.power !== undefined)
                glist.push({ id: "gpu/" + g + "/power", kind: "power", label: (x.name || qsTr("GPU")) + " " + qsTr("power"), value: x.power, max: x.power_limit || null, crit: null });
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
    function sensWarn(ch) {
        if (!ch)
            return false;
        if (ch.alarm)
            return true;
        if (ch.kind === "temp")
            return Number(ch.value) >= win.warnTemp || (ch.crit !== null && ch.crit !== undefined && Number(ch.value) >= Number(ch.crit) - 5);
        return false;
    }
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

    // ── overview: live history for the tiles ────────────────────────
    function pushHist(key, v) {
        v = Number(v);
        if (isNaN(v))
            return;
        var h = Object.assign({}, win.hist);
        var a = (h[key] || []).slice();
        a.push(v);
        if (a.length > 90)
            a.shift();
        h[key] = a;
        win.hist = h;
    }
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
        var each = Math.round(m.size / 1073741824);
        return qsTr("%1 GB %2-%3 · %4 × %5 GB · %6 of %7 slots").arg(Math.round(sz / 1073741824)).arg(m.type).arg(m.configured_speed || m.speed)
               .arg(used.length).arg(each).arg(used.length).arg(win.memMods.slots || mm.length);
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
            g.push(win.shortGpu(win.displays[i].name));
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
        for (var i = 0; i < ms.length; i++)
            if (Number(ms[i].pct) >= 90)
                n.push({ level: 2, icon: "disk", text: qsTr("%1 is %2% full.").arg(ms[i].target).arg(Math.round(ms[i].pct)), go: "Storage" });
            else if (Number(ms[i].pct) >= 80)
                n.push({ level: 1, icon: "disk", text: qsTr("%1 is %2% full.").arg(ms[i].target).arg(Math.round(ms[i].pct)), go: "Storage" });
        if (win.hotWarn)
            n.push({ level: 2, icon: "temp", text: qsTr("%1 is at %2%3.").arg(win.sensorName(win.hot.name)).arg(win.toDisplay(win.hot.c)).arg(win.degSuffix()), go: "Thermal" });
        if (win.batt.present && win.hasValue(win.batt.health_pct) && Number(win.batt.health_pct) < 80)
            n.push({ level: 1, icon: "battery", text: qsTr("The battery holds %1% of its design capacity.").arg(win.batt.health_pct), go: "Power" });
        var tf = win.kern.taint || [], info = [], bad = [];
        for (var t = 0; t < tf.length; t++)
            (("POE").indexOf(tf[t].flag) >= 0 ? info : bad).push(tf[t].what);
        if (bad.length)
            n.push({ level: 1, icon: "warn", text: qsTr("Kernel flagged: %1.").arg(bad.join(", ")), go: "Drivers" });
        if (info.length)
            n.push({ level: -1, icon: "info", text: qsTr("Third-party drivers are loaded (%1).").arg(info.join(", ")), go: "Drivers" });
        var ds = (win.inv && win.inv.storage) ? (win.inv.storage.disks || []) : [];
        for (var d = 0; d < ds.length; d++)
            if (ds[d].smart && ds[d].smart.healthy === false)
                n.push({ level: 2, icon: "disk", text: qsTr("Drive %1 reports a SMART failure.").arg(ds[d].model || ds[d].name), go: "Storage" });
        for (var m = 0; m < win.missing.length; m++)
            n.push({ level: -1, icon: "info", text: win.missing[m], go: "" });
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
                out.push({ kind: "dev", icon: win.catOf(d.cat).icon, title: d.name, sub: win.catOf(d.cat).label + (d.driver ? " · " + d.driver : "") + (d.problem ? " · " + qsTr("needs attention") : ""), key: win.devKeyOf(d) });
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
    onDevQueryChanged: if (devField.text !== win.devQuery) devField.text = win.devQuery
    onDrvQueryChanged: if (drvField.text !== win.drvQuery) drvField.text = win.drvQuery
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
        repCopy.command = ["sh", "-c", "python3 \"$1\" report txt - | wl-copy", "sh", win.io()];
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
            devList.forceActiveFocus();
        else if (win.view === "Drivers")
            modList.forceActiveFocus();
        else if (win.view === "Thermal")
            sensList.forceActiveFocus();
        else if (win.view === "Search")
            hitList.forceActiveFocus();
    }
    function rescan() {
        win.kick(invSnap);
        win.kick(devSnap);
        if (win.drvLoaded)
            win.kick(drvSnap);
        win.note = qsTr("Re-scanning the hardware…");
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
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: { win.refresh(); if (win.tab === "Thermal") win.kick(sensSnap); if (win.tab === "Drivers") win.kick(drvSnap); if (win.tab === "Devices") win.kick(devSnap); } }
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
        command: ["python3", win.io(), "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.devs = j.devices || [];
                        win.memMods = j.memory || {};
                        win.problems = j.problems || 0;
                        win.devsLoaded = true;
                        if (win.note === qsTr("Re-scanning the hardware…"))
                            win.note = qsTr("Found %1").arg(win.pl(win.devs.length, qsTr("device"), qsTr("devices")));
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: drvSnap
        running: false
        command: ["python3", win.io(), "drivers"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false) {
                        win.drv = j;
                        win.drvLoaded = true;
                        if (!win.drvSel.length && win.drvRows.length)
                            win.drvSel = win.drvRows[0].name;
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: modSnap
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.name === win.modInfo.name)
                        win.modInfo = j;
                } catch (e) { }
            }
        }
    }
    Process {
        id: sensSnap
        running: false
        command: ["python3", win.io(), "sensors"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok !== false)
                        win.takeSensors(j);
                } catch (e) { }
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


    // Phase 10: right-click on any figure: copy the value, or the whole "label: value" line
    function copyText(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function copyMenu(label, value) {
        var v = String(value || "").trim(), l = String(label || "").trim();
        if (v === "—" || v === "-" || v === "–") v = "";      // no reading yet: nothing to copy
        if (!v.length) return;
        var rows = [];
        if (v.length) rows.push({ label: qsTr("Copy value"), icon: "clip", action: function () { win.copyText(v); } });
        if (l.length && v.length) rows.push({ label: qsTr("Copy “%1: %2”").arg(l).arg(v.length > 24 ? v.slice(0, 24) + "…" : v), icon: "clip", action: function () { win.copyText(l + ": " + v); } });
        Menu.openAtPointer(rows, null, l || qsTr("Hardware"), 0, 0);
    }

    component TabChip: AppNav {
        id: chip
        property string tid: ""
        property string label2: ""
        label: chip.label2
        current: win.tab === chip.tid
        icon: ({ Overview: "apps", Devices: "box", Drivers: "code", CPU: "chip", Graphics: "display", Memory: "layers", Storage: "disk",
                 Thermal: "temp", Fans: "wind", Power: "bolt", Network: "net", System: "gear", Profiles: "list", RGB: "brush",
                 Processes: "task" })[chip.tid] || "chip"
        onTapped: { win.query = ""; win.tab = chip.tid; }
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


    // ── DEEP components ─────────────────────────────────────────────
    // A live tile: the figure, a line under it, and the last three minutes as
    // a sparkline. Tap opens the page it summarises; right-click copies.
    component LiveTile: Item {
        id: lt
        property string kicker: ""
        property string value: "—"
        property string unit: ""
        property string sub: ""
        property var series: []
        property real lo: 0
        property real hi: 100
        property real meter: -1
        property bool warn: false
        property string go: ""
        property string tip: ""
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 1
        HoverHandler { id: ltHov; cursorShape: lt.go.length ? Qt.PointingHandCursor : Qt.ArrowCursor }
        SetTooltip { visible: ltHov.hovered && lt.tip.length > 0; side: "above"; text: lt.tip; x: Theme.s4; y: -height - 6; z: 100 }
        TapHandler { onTapped: if (lt.go.length) { win.query = ""; win.tab = lt.go; } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(lt.kicker, lt.value + (lt.unit.length ? " " + lt.unit : "") + (lt.sub.length ? " · " + lt.sub : "")) }
        SetEtch {
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: lt.warn ? win.heat : (ltHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft)
            fill: ltHov.hovered ? FaceKit.instWash : FaceKit.a(Theme.void_, 0.34)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s4
            anchors.leftMargin: Theme.s5
            spacing: Theme.s1
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: lt.kicker
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
                elide: Text.ElideRight
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                Text {
                    renderType: Theme.textCrisp
                    text: lt.value
                    color: lt.warn ? win.heatGlow : Theme.text
                    font.family: FaceKit.fTech
                    font.pixelSize: Theme.instTRead + 2
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.alignment: Qt.AlignBaseline
                    visible: lt.unit.length > 0
                    text: lt.unit
                    color: FaceKit.instMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                }
                Item { Layout.fillWidth: true }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: lt.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                elide: Text.ElideRight
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 18
                SetSpark {
                    anchors.fill: parent
                    visible: lt.series.length > 1
                    values: lt.series
                    lo: lt.lo
                    hi: lt.hi
                    hot: lt.warn
                    on: lt.warn ? win.heat : FaceKit.instAcc
                }
                SetPips {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Theme.instPipH
                    visible: lt.series.length < 2 && lt.meter >= 0
                    frac: Math.max(0, Math.min(1, lt.meter))
                    hot: lt.warn
                }
            }
        }
    }

    // One fact of the summary: label, value, a chevron when it leads somewhere.
    component FactLine: Item {
        id: fl
        property string label: ""
        property string value: ""
        property string go: ""
        property string cat: ""
        Layout.fillWidth: true
        implicitHeight: Math.max(22, flVal.implicitHeight + 4)
        HoverHandler { id: flHov; cursorShape: fl.go.length ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { onTapped: { if (fl.cat.length) win.showDevices(fl.cat); else if (fl.go.length) { win.query = ""; win.tab = fl.go; } } }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(fl.label, fl.value) }
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Theme.s2
            anchors.rightMargin: -Theme.s2
            radius: 4
            color: flHov.hovered ? FaceKit.instWash : "transparent"
        }
        Text {
            renderType: Theme.textCrisp
            id: flLab
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 2
            width: 92
            text: fl.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            id: flVal
            anchors.left: flLab.right
            anchors.leftMargin: Theme.s3
            anchors.right: flChev.left
            anchors.rightMargin: Theme.s2
            anchors.top: parent.top
            anchors.topMargin: 2
            text: win.n(fl.value)
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        GlyphIcon {
            id: flChev
            anchors.right: parent.right
            anchors.verticalCenter: flLab.verticalCenter
            size: 12
            name: "chev"
            color: FaceKit.instDim
            opacity: flHov.hovered && fl.go.length ? 1 : 0
        }
    }

    // A category of the device catalogue (Overview › Components).
    component CompRow: Item {
        id: cr
        property var cat: ({})
        readonly property int n: win.catCount(cr.cat.id, false)
        readonly property int bad: win.catCount(cr.cat.id, true)
        Layout.fillWidth: true
        implicitHeight: 26
        visible: cr.n > 0
        HoverHandler { id: crHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.showDevices(cr.cat.id) }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: Menu.openAtPointer([
                { label: qsTr("Show %1").arg(cr.cat.label), icon: "box", action: function () { win.showDevices(cr.cat.id); } },
                { label: qsTr("Copy this list"), icon: "clip", action: function () {
                    var t = [cr.cat.label + " (" + cr.n + ")"];
                    for (var i = 0; i < win.devs.length; i++) if (win.devs[i].cat === cr.cat.id) t.push("  " + win.devs[i].name + (win.devs[i].driver ? "  [" + win.devs[i].driver + "]" : ""));
                    win.copyText(t.join("\n"));
                } }
            ], null, cr.cat.label, 0, 0)
        }
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Theme.s2
            anchors.rightMargin: -Theme.s2
            radius: 4
            color: crHov.hovered ? FaceKit.instWash : "transparent"
        }
        RowLayout {
            anchors.fill: parent
            spacing: Theme.s3
            GlyphIcon {
                size: 14
                name: cr.cat.icon || "chip"
                color: cr.bad > 0 ? win.heat : FaceKit.instAcc
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: cr.cat.label || ""
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                visible: cr.bad > 0
                text: win.pl(cr.bad, qsTr("needs attention"), qsTr("need attention"))
                color: win.heatGlow
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
            }
            Text {
                renderType: Theme.textCrisp
                Layout.minimumWidth: 22
                horizontalAlignment: Text.AlignRight
                text: String(cr.n)
                color: FaceKit.instMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // A health notice: a glyph tinted by level, the sentence, a chevron if it leads somewhere.
    component NoticeRow: Item {
        id: nr
        property var nt: ({})
        Layout.fillWidth: true
        implicitHeight: Math.max(24, nrText.implicitHeight + 8)
        HoverHandler { id: nrHov; cursorShape: (nr.nt.go || "").length ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { onTapped: win.goNotice(nr.nt) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer([{ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(nr.nt.text); } }], null, qsTr("Health"), 0, 0) }
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Theme.s2
            anchors.rightMargin: -Theme.s2
            radius: 4
            color: nrHov.hovered && (nr.nt.go || "").length ? FaceKit.instWash : "transparent"
        }
        GlyphIcon {
            id: nrIcon
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 5
            size: 14
            name: nr.nt.icon || "info"
            color: nr.nt.level === 2 ? Theme.danger : (nr.nt.level === 1 ? win.heat : (nr.nt.level === 0 ? Theme.ok : FaceKit.instDim))
        }
        Text {
            renderType: Theme.textCrisp
            id: nrText
            anchors.left: nrIcon.right
            anchors.leftMargin: Theme.s3
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 4
            text: nr.nt.text || ""
            color: nr.nt.level >= 1 ? Theme.text : FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.Wrap
        }
    }

    // A selectable list row used by Devices, Drivers, Sensors and Search.
    component ListLine: Item {
        id: ll
        property string icon: ""
        property string title: ""
        property string sub: ""
        property string value: ""
        property string badge: ""
        property bool head: false
        property bool folded: false
        property bool selected: false
        property bool warn: false
        property int indent: 0
        signal clicked(int mods)
        signal doubleClicked()
        signal menu()
        height: ll.head ? 30 : (ll.sub.length ? 40 : 28)
        HoverHandler { id: llHov }
        TapHandler { onTapped: ll.clicked(point.modifiers); onDoubleTapped: ll.doubleClicked() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: ll.menu() }
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: 1
            radius: 5
            color: ll.selected ? FaceKit.instWashHot : (llHov.hovered ? FaceKit.instWash : "transparent")
            border.width: ll.selected && ll.ListView.view && ll.ListView.view.activeFocus ? 1 : 0
            border.color: win.iceFocus
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s3 + ll.indent
            anchors.rightMargin: Theme.s4
            spacing: Theme.s3
            GlyphIcon {
                visible: ll.head
                size: 10
                name: ll.folded ? "chev" : "chevd"
                color: FaceKit.instDim
            }
            GlyphIcon {
                visible: ll.icon.length > 0
                size: 14
                name: ll.icon.length ? ll.icon : "chip"
                color: ll.warn ? win.heat : (ll.head ? FaceKit.instAcc : FaceKit.instMuted)
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: ll.title
                    color: ll.head ? FaceKit.instDim : Theme.text
                    font.family: ll.head ? Theme.fUi : Theme.fUi
                    font.pixelSize: ll.head ? Theme.tCaption : Theme.tLabel
                    font.weight: ll.head ? Theme.wStrong : Font.Normal
                    font.letterSpacing: ll.head ? Theme.trackMicro : 0
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: ll.sub.length > 0
                    text: ll.sub
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                }
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.badge.length > 0
                text: ll.badge
                color: win.heatGlow
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.value.length > 0
                text: ll.value
                color: ll.warn ? win.heatGlow : FaceKit.instMuted
                font.family: Theme.fNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // A property row in a detail pane: label column, value that wraps, right-click copies.
    component PropLine: Item {
        id: pl
        property string label: ""
        property string value: ""
        property bool warn: false
        Layout.fillWidth: true
        implicitHeight: Math.max(20, plVal.implicitHeight + 4)
        HoverHandler { id: plHov }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(pl.label, pl.value) }
        TapHandler { onDoubleTapped: win.copyText(pl.value) }
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -Theme.s2
            anchors.rightMargin: -Theme.s2
            radius: 3
            color: plHov.hovered ? FaceKit.instWash : "transparent"
        }
        Text {
            renderType: Theme.textCrisp
            id: plLab
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 2
            width: Math.min(150, parent.width * 0.36)
            text: pl.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            id: plVal
            anchors.left: plLab.right
            anchors.leftMargin: Theme.s3
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 2
            text: win.n(pl.value)
            color: pl.warn ? win.heatGlow : Theme.text
            font.family: Theme.fNum
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WrapAnywhere
        }
    }

    // Page header used by the deep pages: title, a live line, trailing controls.
    component PageHead: RowLayout {
        id: ph
        property string title: ""
        property string line: ""
        default property alias trailing: phTail.data
        Layout.fillWidth: true
        spacing: Theme.s4
        ColumnLayout {
            spacing: 0
            Layout.fillWidth: true
            Text {
                renderType: Theme.textCrisp
                text: ph.title
                color: Theme.text
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tDisplay
                font.weight: Font.DemiBold
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: ph.line.length > 0
                text: ph.line
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
        }
        RowLayout {
            id: phTail
            spacing: Theme.s3
        }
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
                    input.Keys.onDownPressed: function (e) { if (win.searchOn) { hitList.forceActiveFocus(); win.searchSel = Math.min(win.hits.length - 1, 0); } e.accepted = true; }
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
                            TabChip {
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
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    spacing: Theme.s2
                    IceBtn {
                        Layout.fillWidth: true
                        primary: true
                        text: repProc.running || repCopy.running ? qsTr("Working…") : qsTr("Export report")
                        onTapped: win.exportMenu()
                    }
                    IceBtn {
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
                    Rectangle {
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
                            color: Theme.text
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
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ── OVERVIEW ──────────────────────────────────────────────
            // msinfo32's System Summary + Device Manager at a glance + a health check,
            // under six live tiles. Fills the window at 1180×740 without scrolling.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Overview"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Overview")
                    line: win.invLoaded ? win.boardLine + " · " + win.pl(win.devs.length, qsTr("device"), qsTr("devices")) + ((win.uptime && win.uptime.text) ? qsTr(" · up %1").arg(win.uptime.text) : "")
                                        : qsTr("Reading this machine…")
                    IceBtn {
                        text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
                        onTapped: win.rescan()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 112
                    Layout.maximumHeight: 112
                    spacing: Theme.s3
                    LiveTile {
                        kicker: qsTr("PROCESSOR")
                        value: win.hasValue(win.cpu.pct) ? Number(win.cpu.pct).toFixed(0) : "—"
                        unit: win.hasValue(win.cpu.pct) ? "%" : ""
                        sub: win.cpu.freq ? qsTr("%1 average").arg(win.mhz(win.cpu.freq.avg)) : ""
                        series: win.hist.cpu
                        warn: Number(win.cpu.pct) >= 85
                        go: "CPU"
                    }
                    LiveTile {
                        kicker: qsTr("GRAPHICS")
                        value: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? Number(win.gpu.util).toFixed(0) : (win.gpu && win.gpu.detected ? qsTr("idle") : "—")
                        unit: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? "%" : ""
                        sub: win.displays.length ? win.shortGpu(win.displays[win.displays.length - 1].name).replace(/^GeForce /, "") : ((win.gpus && win.gpus.length > 1) ? qsTr("%1 GPUs").arg(win.gpus.length) : "")
                        tip: win.displays.length ? win.displays.map(function (d) { return d.name; }).join(" + ") : ""
                        series: win.hist.gpu
                        go: "Graphics"
                    }
                    LiveTile {
                        kicker: qsTr("MEMORY")
                        value: win.mem.total ? (Number(win.mem.used) / 1073741824).toFixed(1) : "—"
                        unit: win.mem.total ? "GiB" : ""
                        sub: win.mem.total ? qsTr("%1% of %2").arg(Math.round(win.mem.pct)).arg(win.gib(win.mem.total)) : ""
                        tip: sub
                        series: win.hist.mem
                        warn: Number(win.mem.pct) >= 90
                        go: "Memory"
                    }
                    LiveTile {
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
                    LiveTile {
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
                    LiveTile {
                        kicker: qsTr("BATTERY")
                        value: win.batt.present ? (win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—") : (win.batt.ac === true ? qsTr("AC") : "—")
                        unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
                        sub: win.batt.present ? (win.n(win.batt.status) + (win.hasValue(win.batt.power_w) && Number(win.batt.power_w) > 0 ? " · " + Number(win.batt.power_w).toFixed(1) + " W" : "")) : qsTr("no battery")
                        series: win.hist.batt
                        warn: !!(win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= 15)
                        go: "Power"
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Panel {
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
                            FactLine {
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
                            MeterRow {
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
                            IceBtn {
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
                    Panel {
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
                                    CompRow {
                                        required property var modelData
                                        cat: modelData
                                    }
                                }
                            }
                        }
                    }
                    Panel {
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
                                NoticeRow {
                                    visible: win.notices.length === 0
                                    nt: ({ level: 0, icon: "check", text: qsTr("Nothing needs attention. Every device has a driver, the disks have room and nothing is running hot."), go: "" })
                                }
                                Repeater {
                                    model: win.notices
                                    NoticeRow {
                                        required property var modelData
                                        nt: modelData
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // ── DEVICES ───────────────────────────────────────────────
            // Device Manager: every device once, grouped by what it does, folding
            // groups, problem devices flagged; the right pane is the selected
            // device's full property sheet. Enter / double-click = Properties.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Devices"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Devices")
                    line: !win.devsLoaded ? qsTr("Reading every device…")
                          : win.pl(win.devs.length, qsTr("device"), qsTr("devices")) + (win.problems > 0 ? " · " + win.pl(win.problems, qsTr("needs attention"), qsTr("need attention")) : qsTr(" · every device has a driver"))
                    AppSeg {
                        small: true
                        options: [{ value: "", label: qsTr("All") }, { value: "problems", label: qsTr("Need attention") }]
                        value: win.devCat === "problems" ? "problems" : ""
                        onSelected: function (v) { win.devCat = v; }
                    }
                    IceBtn {
                        text: qsTr("Expand all")
                        visible: Object.keys(win.devFold).length > 0
                        onTapped: win.devFold = ({})
                    }
                    IceBtn {
                        text: qsTr("Collapse all")
                        visible: Object.keys(win.devFold).length === 0
                        onTapped: { var f = {}; for (var i = 0; i < win.cats.length; i++) f[win.cats[i].id] = true; win.devFold = f; }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Item {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 400
                        Layout.minimumWidth: 300
                        Layout.fillWidth: true
                        SetEtch { anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.void_, 0.34) }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                AppField {
                                    id: devField
                                    Layout.fillWidth: true
                                    hint: qsTr("Filter by name, vendor, driver or ID")
                                    onEdited: function (t) { win.devQuery = t; }
                                    input.Keys.onEscapePressed: function (e) { if (devField.text.length) { devField.text = ""; win.devQuery = ""; } else devList.forceActiveFocus(); e.accepted = true; }
                                    input.Keys.onDownPressed: function (e) { devList.forceActiveFocus(); win.moveDev(1); e.accepted = true; }
                                    input.Keys.onReturnPressed: function (e) { devList.forceActiveFocus(); if (!win.selDev) win.moveDev(1); e.accepted = true; }
                                }
                                Item {
                                    visible: win.devCat.length > 0 && win.devCat !== "problems"
                                    implicitWidth: catChip.implicitWidth + Theme.s6 + 14
                                    implicitHeight: 26
                                    HoverHandler { id: ccHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: win.devCat = "" }
                                    Rectangle { anchors.fill: parent; radius: 13; color: ccHov.hovered ? FaceKit.instWashHot : FaceKit.instWash; border.width: 1; border.color: FaceKit.instLine }
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: Theme.s2
                                        Text { renderType: Theme.textCrisp; id: catChip; text: win.catOf(win.devCat).label; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; anchors.verticalCenter: parent.verticalCenter }
                                        GlyphIcon { size: 10; name: "x"; color: FaceKit.instMuted; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                }
                            }
                            ListView {
                                id: devList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                focus: true
                                activeFocusOnTab: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.devRows
                                currentIndex: win.rowIndex(win.devRows, win.devKey)
                                highlightFollowsCurrentItem: false
                                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                                Keys.onPressed: function (ev) {
                                    var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                                    var r = win.devRows[win.rowIndex(win.devRows, win.devKey)];
                                    var page = Math.max(1, Math.floor(devList.height / 36));
                                    if (ev.key === Qt.Key_Down) win.moveDev(1);
                                    else if (ev.key === Qt.Key_Up) win.moveDev(-1);
                                    else if (ev.key === Qt.Key_PageDown) win.moveDev(page);
                                    else if (ev.key === Qt.Key_PageUp) win.moveDev(-page);
                                    else if (ev.key === Qt.Key_Home) win.moveDev(-100000);
                                    else if (ev.key === Qt.Key_End) win.moveDev(100000);
                                    else if (ev.key === Qt.Key_Left && r) { if (r.head) win.foldCat(r.cat, true); else win.devKey = "head:" + r.cat; }
                                    else if (ev.key === Qt.Key_Right && r && r.head) win.foldCat(r.cat, false);
                                    else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) && r) { if (r.head) win.foldCat(r.cat, !r.folded); else win.openProps(); }
                                    else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && r && !r.head) win.devMenu(r.d);
                                    else if (ctrl && ev.key === Qt.Key_C && r && !r.head) { win.copyText(win.devText(r.d)); win.note = qsTr("Copied %1").arg(r.d.name); }
                                    else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                                        var ch = ev.text.toLowerCase(), rows = win.devRows, start = win.rowIndex(rows, win.devKey) + 1;
                                        for (var k = 0; k < rows.length; k++) {
                                            var rr = rows[(start + k) % rows.length];
                                            if (!rr.head && rr.d.name.toLowerCase().indexOf(ch) === 0) { win.devKey = rr.key; break; }
                                        }
                                    } else return;
                                    ev.accepted = true;
                                }
                                delegate: ListLine {
                                    id: dl
                                    required property var modelData
                                    required property int index
                                    width: devList.width - Theme.s4
                                    head: modelData.head
                                    folded: modelData.head && modelData.folded
                                    icon: modelData.head ? modelData.icon : ""
                                    indent: modelData.head ? 0 : 20
                                    title: modelData.head ? modelData.label.toUpperCase() : modelData.d.name
                                    sub: modelData.head ? "" : ([modelData.d.vendor && modelData.d.name.indexOf(modelData.d.vendor) < 0 ? modelData.d.vendor : "", modelData.d.kind, modelData.d.driver ? qsTr("driver %1").arg(modelData.d.driver) : (modelData.d.problem ? qsTr("no driver") : "")].filter(function (x) { return x && x.length; }).join(" · "))
                                    value: modelData.head ? String(modelData.n) : modelData.d.addr
                                    badge: modelData.head ? (modelData.bad ? win.pl(modelData.bad, qsTr("needs attention"), qsTr("need attention")) : "") : (modelData.d.problem ? qsTr("needs attention") : "")
                                    warn: modelData.head ? modelData.bad > 0 : !!modelData.d.problem
                                    selected: win.devKey === modelData.key
                                    onClicked: function (mods) { devList.forceActiveFocus(); win.devKey = modelData.key; if (modelData.head) win.foldCat(modelData.cat, !modelData.folded); }
                                    onDoubleClicked: { if (!modelData.head) { win.devKey = modelData.key; win.openProps(); } }
                                    onMenu: { win.devKey = modelData.key; if (!modelData.head) win.devMenu(modelData.d); else Menu.openAtPointer([
                                        { label: modelData.folded ? qsTr("Expand") : qsTr("Collapse"), icon: "chevd", action: function () { win.foldCat(modelData.cat, !modelData.folded); } },
                                        { label: qsTr("Show only %1").arg(modelData.label), icon: "filter", action: function () { win.devCat = modelData.cat; } }
                                    ], null, modelData.label, 0, 0); }
                                    // drag a device out as text (its full property sheet) — into a chat, a note, a bug report
                                    Item {
                                        id: devDrag
                                        width: 1
                                        height: 1
                                        Drag.dragType: Drag.Automatic
                                        Drag.supportedActions: Qt.CopyAction
                                        Drag.proposedAction: Qt.CopyAction
                                        Drag.active: devDragH.active
                                        Drag.mimeData: ({ "text/plain": dl.modelData.head ? dl.modelData.label : win.devText(dl.modelData.d) })
                                        Drag.onDragFinished: { devDrag.x = 0; devDrag.y = 0; }
                                    }
                                    DragHandler { id: devDragH; target: devDrag; dragThreshold: 12; enabled: !dl.modelData.head }
                                }
                            }
                        }
                        ScrollRail { flick: devList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44; anchors.bottomMargin: Theme.s3 }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            visible: win.devsLoaded && win.devRows.length === 0
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: win.devCat === "problems" && !win.devQuery.length ? qsTr("Every device has a driver in use.") : qsTr("No device matches “%1”.").arg(win.devQuery)
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 520
                        kicker: win.selDev ? win.catOf(win.selDev.cat).label.toUpperCase() : qsTr("DETAILS")
                        trailing: win.selDev ? (win.selDev.bus + (win.selDev.addr ? " · " + win.selDev.addr : "")) : ""
                        pipKind: win.selDev ? (win.selDev.problem ? "amber" : "ice") : "off"
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.selDev ? win.selDev.name : (win.devKey.indexOf("head:") === 0 ? win.catOf(win.devKey.slice(5)).label : qsTr("Pick a device"))
                            color: Theme.text
                            font.family: FaceKit.fTech
                            font.pixelSize: Theme.instTTitle
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: !!win.selDev && !!win.selDev.vendor
                            text: win.selDev ? win.selDev.vendor + (win.selDev.kind ? " · " + win.selDev.kind : "") : ""
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                        Item {
                            Layout.fillWidth: true
                            visible: !!win.selDev && !!win.selDev.problem
                            implicitHeight: probText.implicitHeight + Theme.s4
                            Rectangle { anchors.fill: parent; radius: 6; color: Theme.soften(win.heat, 0.14); border.width: 1; border.color: Theme.soften(win.heat, 0.5) }
                            Text {
                                renderType: Theme.textCrisp
                                id: probText
                                anchors.fill: parent
                                anchors.margins: Theme.s2
                                anchors.leftMargin: Theme.s4
                                text: win.selDev ? win.selDev.problem : ""
                                color: win.heatGlow
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.Wrap
                                verticalAlignment: Text.AlignVCenter
                            }
                        }
                        // a group header selected: what is in it
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: !win.selDev && win.devKey.indexOf("head:") === 0
                            spacing: 1
                            Repeater {
                                model: {
                                    var o = [], c = win.devKey.slice(5);
                                    for (var i = 0; i < win.devs.length; i++)
                                        if (win.devs[i].cat === c)
                                            o.push(win.devs[i]);
                                    return o;
                                }
                                PropLine {
                                    required property var modelData
                                    label: modelData.kind || modelData.bus
                                    value: modelData.name + (modelData.driver ? "  ·  " + modelData.driver : "")
                                    warn: !!modelData.problem
                                }
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !!win.selDev
                        Flickable {
                            id: propFlick
                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: propCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: propCol
                                width: parent.width - Theme.s4
                                spacing: 1
                                Repeater {
                                    model: win.selDev ? win.selDev.props : []
                                    PropLine {
                                        required property var modelData
                                        label: modelData[0]
                                        value: String(modelData[1])
                                        warn: modelData[0] === "Driver" && modelData[1] === "none"
                                    }
                                }
                            }
                        }
                        ScrollRail { flick: propFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                        Item { Layout.fillHeight: true; visible: !win.selDev }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: !!win.selDev
                            spacing: Theme.s2
                            IceBtn { text: qsTr("Properties"); primary: true; onTapped: win.openProps() }
                            IceBtn { text: qsTr("Copy all"); onTapped: { win.copyText(win.devText(win.selDev)); win.note = qsTr("Copied %1").arg(win.selDev.name); } }
                            IceBtn {
                                visible: win.selDev ? win.firstModule(win.selDev).length > 0 : false
                                text: qsTr("Show driver")
                                onTapped: win.showDriver(win.firstModule(win.selDev))
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }
            // ── DRIVERS ───────────────────────────────────────────────
            // Every loaded kernel module and every built-in driver: what it drives,
            // its size, who uses it, its version and its live parameters. The
            // kernel line says whether a restart is pending and why it is tainted.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Drivers"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Drivers")
                    line: !win.drvLoaded ? qsTr("Reading the kernel's drivers…")
                          : win.pl((win.drv.modules || []).length, qsTr("module loaded"), qsTr("modules loaded")) + " · " + ((win.drv.total_size || 0) / 1e6).toFixed(1) + " MB · "
                            + win.pl((win.drv.builtin || []).length, qsTr("built-in driver in use"), qsTr("built-in drivers in use"))
                    AppSeg {
                        small: true
                        options: [{ value: "loaded", label: qsTr("Modules") }, { value: "hardware", label: qsTr("Driving hardware") }, { value: "builtin", label: qsTr("Built-in") }]
                        value: win.drvShow
                        onSelected: function (v) { win.drvShow = v; win.drvSel = ""; }
                    }
                }
                // kernel strip: running kernel, restart pending, taint
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    ChipTag { text: qsTr("Kernel %1").arg(win.kern.running || "—"); on: true }
                    ChipTag {
                        visible: !!win.kern.pending
                        text: qsTr("Restart to use %1").arg(win.kern.pending || "")
                        accent: true
                    }
                    Repeater {
                        model: win.kern.taint || []
                        ChipTag {
                            required property var modelData
                            text: modelData.flag + " · " + modelData.what
                            on: ("POE").indexOf(modelData.flag) < 0
                        }
                    }
                    ChipTag { visible: (win.kern.taint || []).length === 0 && win.drvLoaded; text: qsTr("Kernel not tainted"); on: true }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Item {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 420
                        Layout.minimumWidth: 300
                        SetEtch { anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.void_, 0.34) }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                AppField {
                                    id: drvField
                                    Layout.fillWidth: true
                                    hint: qsTr("Filter modules or the devices they drive")
                                    onEdited: function (t) { win.drvQuery = t; }
                                    input.Keys.onEscapePressed: function (e) { if (drvField.text.length) { drvField.text = ""; win.drvQuery = ""; } else modList.forceActiveFocus(); e.accepted = true; }
                                    input.Keys.onDownPressed: function (e) { modList.forceActiveFocus(); win.moveMod(1); e.accepted = true; }
                                    input.Keys.onReturnPressed: function (e) { modList.forceActiveFocus(); if (!win.selMod) win.moveMod(1); e.accepted = true; }
                                }
                                AppSeg {
                                    small: true
                                    options: [{ value: "name", label: qsTr("A–Z") }, { value: "size", label: qsTr("Size") }, { value: "refs", label: qsTr("Use") }]
                                    value: win.drvSort
                                    onSelected: function (v) { win.drvSort = v; }
                                }
                            }
                            ListView {
                                id: modList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                activeFocusOnTab: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.drvRows
                                currentIndex: {
                                    for (var i = 0; i < win.drvRows.length; i++)
                                        if (win.drvRows[i].name === win.drvSel)
                                            return i;
                                    return -1;
                                }
                                highlightFollowsCurrentItem: false
                                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                                Keys.onPressed: function (ev) {
                                    var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                                    var page = Math.max(1, Math.floor(modList.height / 40));
                                    if (ev.key === Qt.Key_Down) win.moveMod(1);
                                    else if (ev.key === Qt.Key_Up) win.moveMod(-1);
                                    else if (ev.key === Qt.Key_PageDown) win.moveMod(page);
                                    else if (ev.key === Qt.Key_PageUp) win.moveMod(-page);
                                    else if (ev.key === Qt.Key_Home) win.moveMod(-100000);
                                    else if (ev.key === Qt.Key_End) win.moveMod(100000);
                                    else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && win.selMod && (win.selMod.devices || []).length) { win.devCat = ""; win.devQuery = win.selMod.name; win.tab = "Devices"; }
                                    else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && win.selMod) win.modMenu(win.selMod);
                                    else if (ctrl && ev.key === Qt.Key_C && win.selMod) { win.copyText(win.modText(win.selMod)); win.note = qsTr("Copied %1").arg(win.selMod.name); }
                                    else if (ev.text.length === 1 && !ctrl && ev.text.trim().length) {
                                        var ch = ev.text.toLowerCase(), rows = win.drvRows, start = modList.currentIndex + 1;
                                        for (var k = 0; k < rows.length; k++) {
                                            var rr = rows[(start + k) % rows.length];
                                            if (rr.name.toLowerCase().indexOf(ch) === 0) { win.drvSel = rr.name; break; }
                                        }
                                    } else return;
                                    ev.accepted = true;
                                }
                                delegate: ListLine {
                                    required property var modelData
                                    width: modList.width - Theme.s4
                                    icon: modelData.builtin ? "chip" : ((modelData.devices || []).length ? "box" : "code")
                                    title: modelData.name
                                    sub: (modelData.devices || []).length ? modelData.devices.slice(0, 2).join(" · ") + (modelData.devices.length > 2 ? qsTr(" +%1").arg(modelData.devices.length - 2) : "")
                                         : (modelData.builtin ? qsTr("built-in · %1 bus · %2").arg(modelData.bus).arg(win.pl(modelData.refs, qsTr("device"), qsTr("devices")))
                                            : ((modelData.used_by || []).length ? qsTr("used by %1").arg(modelData.used_by.slice(0, 3).join(", ")) : ""))
                                    value: modelData.builtin ? "" : (Math.round((modelData.size || 0) / 1024) + " KB")
                                    badge: modelData.taint ? modelData.taint : ""
                                    selected: win.drvSel === modelData.name
                                    onClicked: function (mods) { modList.forceActiveFocus(); win.drvSel = modelData.name; }
                                    onDoubleClicked: { if ((modelData.devices || []).length) { win.devCat = ""; win.devQuery = modelData.name; win.tab = "Devices"; } }
                                    onMenu: { win.drvSel = modelData.name; win.modMenu(modelData); }
                                }
                            }
                        }
                        ScrollRail { flick: modList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44; anchors.bottomMargin: Theme.s3 }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            visible: win.drvLoaded && win.drvRows.length === 0
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: qsTr("No driver matches “%1”.").arg(win.drvQuery)
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.preferredWidth: 500
                        kicker: win.selMod ? (win.selMod.builtin ? qsTr("BUILT-IN DRIVER") : qsTr("KERNEL MODULE")) : qsTr("DETAILS")
                        trailing: (win.modInfo && win.modInfo.source && win.selMod && win.modInfo.name === win.selMod.name) ? qsTr("from %1").arg(win.modInfo.source) : ""
                        pipKind: win.selMod ? "ice" : "off"
                        live: !!(win.modInfo && win.modInfo.loading)
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.selMod ? win.selMod.name : qsTr("Pick a driver")
                            color: Theme.text
                            font.family: FaceKit.fTech
                            font.pixelSize: Theme.instTTitle
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            readonly property string desc: {
                                var f = (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.fields || []) : [];
                                for (var i = 0; i < f.length; i++)
                                    if (f[i][0] === "description")
                                        return f[i][1];
                                return "";
                            }
                            visible: desc.length > 0
                            text: desc
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.Wrap
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: modFlick
                                anchors.fill: parent
                                clip: true
                                contentWidth: width
                                contentHeight: modCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: modCol
                                    width: parent.width - Theme.s4
                                    spacing: 1
                                    PropLine { visible: !!win.selMod && !win.selMod.builtin; label: qsTr("Size"); value: win.selMod ? Math.round((win.selMod.size || 0) / 1024) + " KB" : "" }
                                    PropLine { visible: !!win.selMod && win.selMod.builtin === true; label: qsTr("Bus"); value: win.selMod ? String(win.selMod.bus || "") : "" }
                                    PropLine { visible: !!win.selMod && !win.selMod.builtin; label: qsTr("State"); value: win.selMod ? String(win.selMod.state || "") : "" }
                                    PropLine { visible: !!win.selMod && (win.selMod.devices || []).length > 0; label: qsTr("Drives"); value: win.selMod ? (win.selMod.devices || []).join("\n") : "" }
                                    PropLine { visible: !!win.selMod && (win.selMod.drivers || []).length > 0; label: qsTr("Registers drivers"); value: win.selMod ? (win.selMod.drivers || []).join(", ") : "" }
                                    PropLine { visible: !!win.selMod && (win.selMod.used_by || []).length > 0; label: qsTr("Used by"); value: win.selMod ? (win.selMod.used_by || []).join(", ") : "" }
                                    Repeater {
                                        model: (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.fields || []).filter(function (f) { return f[0] !== "description"; }) : []
                                        PropLine {
                                            required property var modelData
                                            label: String(modelData[0]).charAt(0).toUpperCase() + String(modelData[0]).slice(1)
                                            value: String(modelData[1])
                                        }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        Layout.topMargin: Theme.s3
                                        visible: !!(win.modInfo && win.modInfo.note && win.selMod && win.modInfo.name === win.selMod.name)
                                        text: win.modInfo.note || ""
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        wrapMode: Text.Wrap
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.topMargin: Theme.s4
                                        visible: paramRep.count > 0
                                        text: qsTr("PARAMETERS (%1)").arg(paramRep.count)
                                        color: FaceKit.instDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        font.weight: Theme.wStrong
                                        font.letterSpacing: Theme.trackMicro
                                    }
                                    Repeater {
                                        id: paramRep
                                        model: (win.modInfo && win.selMod && win.modInfo.name === win.selMod.name) ? (win.modInfo.params || []) : []
                                        ColumnLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 0
                                            PropLine { label: String(modelData[0]); value: String(modelData[1]) }
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                Layout.leftMargin: Theme.s3
                                                visible: String(modelData[2]).length > 0
                                                text: String(modelData[2])
                                                color: FaceKit.instDim
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tMicro
                                                wrapMode: Text.Wrap
                                                maximumLineCount: 3
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                            ScrollRail { flick: modFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: !!win.selMod
                            spacing: Theme.s2
                            IceBtn { text: qsTr("Copy details"); onTapped: { win.copyText(win.modText(win.selMod)); win.note = qsTr("Copied %1").arg(win.selMod.name); } }
                            IceBtn {
                                visible: !!win.selMod && (win.selMod.devices || []).length > 0
                                text: qsTr("Show devices")
                                onTapped: { win.devCat = ""; win.devQuery = win.selMod.name; win.tab = "Devices"; }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }
            // ── CPU ────────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "CPU"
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
            // One panel per GPU with only what is KNOWN. A discrete GPU the kernel has put to sleep
            // is not woken to be measured: it says so, with what is known without waking it.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Graphics"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Graphics")
                    line: (win.gpus || []).length ? win.pl(win.gpus.length, qsTr("GPU"), qsTr("GPUs")) + qsTr(" · the desktop renders on %1").arg((win.inv.gpu_caps && win.inv.gpu_caps.session_vendor) ? String(win.inv.gpu_caps.session_vendor).toUpperCase() : "—") : qsTr("No GPU found")
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 5
                    spacing: Theme.s4
                    Repeater {
                        model: win.gpus || []
                        Panel {
                            id: gpuPanel
                            required property var modelData
                            readonly property var g: gpuPanel.modelData
                            readonly property bool asleep: gpuPanel.g.sleeping === true
                            Layout.fillHeight: true
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            kicker: (win.hasValue(gpuPanel.g.vendor) ? String(gpuPanel.g.vendor).toUpperCase() : qsTr("GPU")) + (gpuPanel.g.driver ? (" · " + gpuPanel.g.driver) : "")
                            trailing: win.gpuRole(gpuPanel.g)
                            pipKind: gpuPanel.asleep ? "off" : "ice"
                            live: !gpuPanel.asleep && Number(gpuPanel.g.util) > 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: win.shortGpu(gpuPanel.g.name)
                                color: Theme.text
                                font.family: FaceKit.fTech
                                font.pixelSize: Theme.instTTitle
                                font.weight: Font.Bold
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetPill {
                                    text: gpuPanel.asleep ? qsTr("Sleeping (power saving) — wakes on use") : (gpuPanel.g.pstate ? qsTr("Active · %1").arg(gpuPanel.g.pstate) : qsTr("Active"))
                                    level: gpuPanel.asleep ? -1 : 0
                                }
                                Item { Layout.fillWidth: true }
                            }
                            // live figures (awake)
                            MeterRow {
                                visible: !gpuPanel.asleep && win.hasValue(gpuPanel.g.util)
                                labelW: 70
                                valueW: 60
                                label: qsTr("Busy")
                                value: win.hasValue(gpuPanel.g.util) ? Number(gpuPanel.g.util).toFixed(0) + "%" : ""
                                fill: win.frac(gpuPanel.g.util, 100)
                            }
                            MeterRow {
                                visible: !gpuPanel.asleep && !!gpuPanel.g.mem_total
                                labelW: 70
                                valueW: 120
                                label: qsTr("VRAM")
                                value: gpuPanel.g.mem_total ? (win.vramStr(gpuPanel.g.mem_used) + " / " + win.vramStr(gpuPanel.g.mem_total)) : ""
                                fill: win.frac(gpuPanel.g.mem_used, gpuPanel.g.mem_total)
                            }
                            MeterRow {
                                visible: win.hasValue(gpuPanel.g.sclk_mhz) && win.hasValue(gpuPanel.g.sclk_max_mhz)
                                labelW: 70
                                valueW: 120
                                label: qsTr("Clock")
                                value: win.mhz(gpuPanel.g.sclk_mhz) + " / " + win.mhz(gpuPanel.g.sclk_max_mhz)
                                fill: win.frac(gpuPanel.g.sclk_mhz, gpuPanel.g.sclk_max_mhz)
                            }
                            Repeater {
                                model: {
                                    var g = gpuPanel.g, r = [];
                                    if (!gpuPanel.asleep) {
                                        if (win.hasValue(g.temp)) r.push([qsTr("Temperature"), win.toDisplay(g.temp) + win.degSuffix()]);
                                        if (win.hasValue(g.power_draw)) r.push([qsTr("Power"), Number(g.power_draw).toFixed(1) + " W" + (win.hasValue(g.power_limit) ? " / " + Number(g.power_limit).toFixed(0) + " W" : "")]);
                                        if (win.hasValue(g.sclk_mhz) && !win.hasValue(g.sclk_max_mhz)) r.push([qsTr("Core clock"), win.mhz(g.sclk_mhz)]);
                                        if (win.hasValue(g.mclk_mhz)) r.push([qsTr("Memory clock"), win.mhz(g.mclk_mhz)]);
                                    } else if (g.mem_total_seen) {
                                        r.push([qsTr("VRAM"), win.vramStr(g.mem_total_seen) + qsTr(" (last seen awake)")]);
                                    }
                                    if (g.driver) r.push([qsTr("Driver"), g.driver + (g.driver_version ? " " + g.driver_version : "")]);
                                    if (g.vbios) r.push([qsTr("Video BIOS"), g.vbios]);
                                    if (g.link) r.push([qsTr("PCIe link"), g.link]);
                                    if (g.dstate) r.push([qsTr("Power state"), g.dstate + (g.runtime ? " · " + (g.runtime === "suspended" ? qsTr("runtime suspended") : g.runtime) : "")]);
                                    if (g.vendor_id && g.device_id) r.push([qsTr("PCI ID"), String(g.vendor_id).replace("0x", "") + ":" + String(g.device_id).replace("0x", "") + (g.slot ? " · " + g.slot : "")]);
                                    return r;
                                }
                                StatLine { required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                            }
                            Item { Layout.fillHeight: true }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                IceBtn {
                                    text: qsTr("Show in Devices")
                                    onTapped: win.openDeviceAt(gpuPanel.g.slot)
                                }
                                IceBtn {
                                    visible: !!win.gpuDevice(gpuPanel.g) && win.firstModule(win.gpuDevice(gpuPanel.g)).length > 0
                                    text: qsTr("Driver details")
                                    onTapped: win.showDriver(win.firstModule(win.gpuDevice(gpuPanel.g)))
                                }
                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 4
                    spacing: Theme.s4
                    Panel {
                        id: gpuAct
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        kicker: qsTr("ACTIVITY · LAST 3 MINUTES")
                        Repeater {
                            model: win.gpus || []
                            ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 1
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: win.shortGpu(modelData.name) + (modelData.sleeping ? qsTr(" · sleeping") : "")
                                        color: FaceKit.instDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: win.hasValue(modelData.util) ? Number(modelData.util).toFixed(0) + qsTr("% busy") : (modelData.sleeping ? qsTr("0% · asleep") : "")
                                        color: Theme.text
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tMicro
                                        font.features: ({ "tnum": 1 })
                                    }
                                }
                                SetSpark {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    Layout.minimumHeight: 22
                                    values: win.hist["gpu:" + modelData.slot] || []
                                    lo: 0
                                    hi: 100
                                    visible: (win.hist["gpu:" + modelData.slot] || []).length > 1
                                    on: FaceKit.instAcc
                                }
                            }
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        kicker: qsTr("APIS & OUTPUTS")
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
                                spacing: 1
                                PropLine { visible: !!(win.inv.gpu_caps && win.inv.gpu_caps.gl_version); label: qsTr("OpenGL"); value: (win.inv.gpu_caps) ? String(win.inv.gpu_caps.gl_version || "").replace(/\(Compatibility Profile\) /, "") : "" }
                                Repeater {
                                    model: (win.inv.gpu_caps && win.inv.gpu_caps.vulkan) ? win.inv.gpu_caps.vulkan : []
                                    PropLine {
                                        required property var modelData
                                        label: qsTr("Vulkan %1").arg(modelData.api || "")
                                        value: win.shortGpu(modelData.name).replace(/\s*\(.*\)$/, "") + (modelData.driver ? " · " + modelData.driver : "")
                                    }
                                }
                                PropLine { visible: !!(win.inv.gpu_caps && win.inv.gpu_caps.vaapi_driver); label: qsTr("Video decode"); value: (win.inv.gpu_caps && win.inv.gpu_caps.vaapi_driver) ? String(win.inv.gpu_caps.vaapi_driver).replace(/ for Intel\(R\) Gen Graphics/, "").replace(/ - .*$/, "").replace(/ \(\)$/, "") + (win.inv.gpu_caps.vaapi_profiles ? qsTr(" · %1 profiles").arg(win.inv.gpu_caps.vaapi_profiles) : "") : "" }
                                Repeater {
                                    model: win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") === 0; })
                                    PropLine {
                                        required property var modelData
                                        label: modelData.name
                                        value: qsTr("in use · %1").arg(modelData.gpu)
                                    }
                                }
                                PropLine {
                                    readonly property var idle: win.gpuOutputs.filter(function (o) { return String(o.state).indexOf("connected") !== 0; })
                                    visible: idle.length > 0
                                    label: qsTr("Free outputs")
                                    value: idle.map(function (o) { return o.name; }).join(", ")
                                }
                            }
                        }
                    }
                }
            }
            // ── MEMORY ─────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Memory"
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
                visible: win.view === "Storage"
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
                            // the device catalogue's view of the same disk: firmware, queue, blocks, partitions
                            Repeater {
                                model: {
                                    for (var i = 0; i < win.devs.length; i++)
                                        if (win.devs[i].cat === "storage" && win.devs[i].addr === diskPanel.modelData.name)
                                            return win.devs[i].props.filter(function (p) { return ["Model", "Capacity", "Vendor"].indexOf(p[0]) < 0; });
                                    return [];
                                }
                                StatLine { required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                            }
                            Item { Layout.fillHeight: true }
                            IceBtn {
                                text: qsTr("Show in Devices")
                                onTapped: win.openDeviceAt(diskPanel.modelData.name)
                            }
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
                visible: win.view === "Network"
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
                visible: win.view === "System"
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
                                        TapHandler { onDoubleTapped: win.openDeviceAt(pciRow.modelData.slot) }
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: Menu.openAtPointer([
                                                { label: qsTr("Open in Devices"), icon: "box", hint: qsTr("Double-click"), action: function () { win.openDeviceAt(pciRow.modelData.slot); } },
                                                { label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(pciRow.modelData.slot + "  " + pciRow.modelData.device + "  (" + pciRow.modelData.cls + ")"); } }
                                            ], null, String(pciRow.modelData.device), 0, 0)
                                        }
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
                visible: win.view === "Fans"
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
                    text: win.ecState
                          ? qsTr("Speeds come from the embedded controller. Fan mode %1 · Cooler Boost %2 · Shift mode %3 · EC firmware %4.")
                              .arg(win.ecState.fan_mode || "—").arg(win.ecState.cooler_boost || "—").arg(win.ecState.shift_mode || "—").arg(win.ecState.fw_version || "—")
                          : (HardwareCaps.canSetFan ? qsTr("Automatic hands the fans back to the firmware. The other steps are the speeds this controller can actually tell apart — not a percentage dial.")
                             : (HardwareCaps.pwm.length > 0 ? qsTr("This machine's PWM is read-only — the firmware owns the fans. Readings only.")
                                : qsTr("RPM only. This hardware does not expose fan control.")))
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }
                // the real fans — big
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 128
                    Layout.maximumHeight: 128
                    spacing: Theme.s4
                    visible: win.mainFans.length > 0
                    Repeater {
                        model: win.mainFans
                        LiveTile {
                            required property var modelData
                            kicker: String(modelData.name).toUpperCase()
                            value: modelData.pct !== null ? String(Math.round(modelData.pct)) : String(Math.round(modelData.rpm))
                            unit: modelData.pct !== null ? "%" : qsTr("rpm")
                            sub: (modelData.rpm !== null && modelData.pct !== null ? Math.round(modelData.rpm) + qsTr(" rpm · ") : "")
                                 + qsTr("from the %1").arg(modelData.src)
                            series: win.sensHist[modelData.id] || []
                            lo: 0
                            hi: modelData.pct !== null ? 100 : Math.max(3000, (win.sensHi[modelData.id] || 0) * 1.1)
                            warn: modelData.pct !== null && modelData.pct >= 95
                            tip: modelData.id
                        }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.sensLoaded && win.mainFans.length === 0
                    text: qsTr("No fan on this machine reports a speed that can be trusted.")
                    color: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                }
                Panel {
                    id: fanHist
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 300
                    kicker: qsTr("SPEED HISTORY · LAST 3 MINUTES")
                    trailing: win.sensLoaded ? qsTr("updates every %1 s").arg(Math.round(win.pollMs / 1000)) : qsTr("reading…")
                    pipKind: win.sensLoaded ? "ice" : "off"
                    readonly property var rows: {
                        var o = [];
                        for (var i = 0; i < win.mainFans.length; i++)
                            o.push({ id: win.mainFans[i].id, name: win.mainFans[i].name, kind: win.mainFans[i].pct !== null ? "pwm" : "fan",
                                     v: win.mainFans[i].pct !== null ? win.mainFans[i].pct : win.mainFans[i].rpm, dim: false });
                        for (var t = 0; t < win.tachFans.length; t++)
                            o.push({ id: win.tachFans[t].id, name: qsTr("Tachometer · %1").arg(win.tachFans[t].label), kind: "fan", v: win.tachFans[t].rpm, dim: false, small: true });
                        if (win.fanShowAll)
                            for (var k = 0; k < win.hwFans.length; k++)
                                if (win.hwFans[k].bogus || win.hwFans[k].dead)
                                    o.push({ id: win.hwFans[k].id, name: win.chipName(win.hwFans[k].chip) + " · " + win.hwFans[k].label, kind: "fan", v: win.hwFans[k].rpm, dim: true });
                        return o;
                    }
                    Repeater {
                        model: fanHist.rows
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.maximumHeight: modelData.dim ? 30 : (modelData.small ? 56 : 96)
                            spacing: Theme.s4
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: win.copyMenu(modelData.name, win.fmtSens(modelData.kind, modelData.v))
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 190
                                text: modelData.name
                                color: modelData.dim ? FaceKit.instDim : Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: modelData.dim ? Theme.tCaption : Theme.tLabel
                                elide: Text.ElideRight
                            }
                            SetSpark {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: (win.sensHist[modelData.id] || []).length > 1
                                values: win.sensHist[modelData.id] || []
                                lo: 0
                                hi: modelData.kind === "pwm" ? 100 : NaN
                                on: modelData.dim ? FaceKit.instLine : FaceKit.instAcc
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 96
                                horizontalAlignment: Text.AlignRight
                                text: win.fmtSens(modelData.kind, modelData.v)
                                color: modelData.dim ? FaceKit.instDim : Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tLabel
                                font.weight: modelData.dim ? Font.Normal : Theme.wStrong
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
                // firmware readings that cannot be the real speed, and channels nothing is plugged into
                Panel {
                    Layout.fillWidth: true
                    Layout.preferredHeight: fwCol.implicitHeight + 64
                    Layout.maximumHeight: fwCol.implicitHeight + 64
                    visible: win.hwFans.length > 0
                    kicker: win.ecFans.length ? qsTr("FAN TACHOMETERS · FIRMWARE (%1)").arg(win.chipName(win.hwFans[0].chip)) : qsTr("OTHER FAN CHANNELS")
                    pipKind: "off"
                    ColumnLayout {
                        id: fwCol
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.ecFans.length
                                  ? qsTr("Measured speeds from the firmware's tachometers — about 4,000 rpm in normal running, rising to about 8,600 rpm while Cooler Boost is on. The firmware does not say which physical fan each channel is, so they are numbered; the embedded controller's percentages above name them.")
                                  : (win.hwFans.some(function (f) { return f.bogus; }) ? qsTr("Readings above 12,000 rpm are faults, not speeds — no laptop fan spins that fast.") : qsTr("Channels that read zero and never move have nothing plugged in."))
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Repeater {
                                model: win.hwFans.filter(function (f) { return !f.dead || win.fanShowAll; })
                                ChipTag {
                                    required property var modelData
                                    text: modelData.label + " · " + (modelData.dead ? qsTr("not connected") : (modelData.bogus ? qsTr("fault (%1 rpm)").arg(Math.round(modelData.rpm)) : Math.round(modelData.rpm).toLocaleString(Qt.locale(), "f", 0) + " rpm"))
                                    on: !modelData.dead && !modelData.bogus
                                }
                            }
                        }
                        IceBtn {
                            visible: win.fanHidden > 0
                            text: win.fanShowAll ? qsTr("Hide unconnected channels") : qsTr("Show all channels (%1 not connected)").arg(win.fanHidden)
                            onTapped: win.fanShowAll = !win.fanShowAll
                        }
                    }
                }
            }

            // ── SENSORS (tab id "Thermal" kept: Settings › Hardware "Opens on" uses it) ──
            // Every hwmon channel — temperature, fan, voltage, current, power, energy —
            // plus the GPU, the firmware thermal zones with their trip points and the
            // kernel's cooling devices. Each row: a three-minute trace, the reading,
            // the lowest and highest seen since this window opened, and the limit.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Thermal"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Sensors")
                    line: !win.sensLoaded ? qsTr("Reading every sensor…")
                          : qsTr("%1 chips · %2 readings · warn above %3%4 · updates every %5 s")
                                .arg((win.sens.chips || []).length).arg(win.sensRows.filter(function (r) { return !r.head; }).length)
                                .arg(win.toDisplay(win.warnTemp)).arg(win.degSuffix()).arg(Math.round(win.pollMs / 1000))
                    AppSeg {
                        small: true
                        options: win.sensKinds
                        value: win.sensKind
                        onSelected: function (v) { win.sensKind = v; }
                    }
                    IceBtn { text: qsTr("Reset min/max"); onTapped: win.resetMinMax() }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SetEtch { anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.void_, 0.34) }
                    // column header
                    RowLayout {
                        id: sensHead
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.s3
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s7
                        height: 22
                        spacing: Theme.s4
                        Repeater {
                            model: [{ t: qsTr("SENSOR"), w: -1 }, { t: qsTr("LAST 3 MIN"), w: 150 }, { t: qsTr("NOW"), w: 92 }, { t: qsTr("MIN"), w: 78 }, { t: qsTr("MAX"), w: 78 }, { t: qsTr("LIMIT"), w: 84 }]
                            Text {
                                required property var modelData
                                renderType: Theme.textCrisp
                                Layout.fillWidth: modelData.w < 0
                                Layout.preferredWidth: modelData.w < 0 ? -1 : modelData.w
                                horizontalAlignment: modelData.w < 0 || modelData.w === 150 ? Text.AlignLeft : Text.AlignRight
                                text: modelData.t
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Theme.wStrong
                                font.letterSpacing: Theme.trackMicro
                            }
                        }
                    }
                    ListView {
                        id: sensList
                        anchors.fill: parent
                        anchors.topMargin: sensHead.height + Theme.s4
                        anchors.margins: Theme.s3
                        clip: true
                        activeFocusOnTab: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.sensRows
                        currentIndex: win.rowIndex(win.sensRows, win.sensSel)
                        highlightFollowsCurrentItem: false
                        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                        Keys.onPressed: function (ev) {
                            var ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
                            var r = win.sensRows[win.rowIndex(win.sensRows, win.sensSel)];
                            var page = Math.max(1, Math.floor(sensList.height / 30));
                            if (ev.key === Qt.Key_Down) win.moveSens(1);
                            else if (ev.key === Qt.Key_Up) win.moveSens(-1);
                            else if (ev.key === Qt.Key_PageDown) win.moveSens(page);
                            else if (ev.key === Qt.Key_PageUp) win.moveSens(-page);
                            else if (ev.key === Qt.Key_Home) win.moveSens(-100000);
                            else if (ev.key === Qt.Key_End) win.moveSens(100000);
                            else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && shift)) && r) win.sensMenu(r);
                            else if (ctrl && ev.key === Qt.Key_C && r) { win.copyText(win.sensLine(r)); win.note = qsTr("Reading copied"); }
                            else return;
                            ev.accepted = true;
                        }
                        delegate: Item {
                            id: sr
                            required property var modelData
                            readonly property var ch: modelData.head ? null : modelData.ch
                            readonly property bool hot: !modelData.head && win.sensWarn(sr.ch)
                            width: sensList.width - Theme.s4
                            height: modelData.head ? 32 : ((modelData.ch && (modelData.ch.note || (modelData.ch.raw && modelData.ch.raw !== modelData.ch.label))) ? 36 : 28)
                            HoverHandler { id: srHov }
                            TapHandler { onTapped: { sensList.forceActiveFocus(); win.sensSel = sr.modelData.key; } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win.sensSel = sr.modelData.key; win.sensMenu(sr.modelData); } }
                            Rectangle {
                                anchors.fill: parent
                                anchors.topMargin: 1
                                anchors.bottomMargin: 1
                                radius: 5
                                visible: !sr.modelData.head
                                color: win.sensSel === sr.modelData.key ? FaceKit.instWashHot : (srHov.hovered ? FaceKit.instWash : "transparent")
                                border.width: win.sensSel === sr.modelData.key && sensList.activeFocus ? 1 : 0
                                border.color: win.iceFocus
                            }
                            // chip / group header
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s2
                                anchors.topMargin: Theme.s3
                                visible: sr.modelData.head
                                spacing: Theme.s3
                                Text {
                                    renderType: Theme.textCrisp
                                    text: sr.modelData.head ? String(sr.modelData.label).toUpperCase() : ""
                                    color: FaceKit.instAcc
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    font.weight: Theme.wStrong
                                    font.letterSpacing: Theme.trackMicro
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: sr.modelData.head ? sr.modelData.sub : ""
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    elide: Text.ElideRight
                                }
                            }
                            // a reading
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s4
                                anchors.rightMargin: Theme.s3
                                visible: !sr.modelData.head
                                spacing: Theme.s4
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: sr.ch ? sr.ch.label : ""
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        visible: !!(sr.ch && (sr.ch.note || (sr.ch.raw && sr.ch.raw !== sr.ch.label)))
                                        text: sr.ch ? (sr.ch.note ? sr.ch.note : (sr.ch.raw && sr.ch.raw !== sr.ch.label ? sr.ch.raw : "")) : ""
                                        color: FaceKit.instDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        elide: Text.ElideRight
                                    }
                                }
                                Item {
                                    Layout.preferredWidth: 150
                                    Layout.fillHeight: true
                                    Layout.topMargin: 4
                                    Layout.bottomMargin: 4
                                    SetSpark {
                                        anchors.fill: parent
                                        readonly property var series: sr.ch ? (win.sensHist[sr.ch.id] || []) : []
                                        visible: series.length > 1
                                        values: series
                                        hot: sr.hot
                                        lineWidth: 1.2
                                        on: sr.hot ? win.heat : FaceKit.instAcc
                                    }
                                    SetPips {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 6
                                        visible: !!sr.ch && sr.ch.kind === "cool"
                                        frac: sr.ch && sr.ch.max ? Number(sr.ch.value) / Number(sr.ch.max) : 0
                                    }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.preferredWidth: 92
                                    horizontalAlignment: Text.AlignRight
                                    text: !sr.ch ? "" : (sr.ch.kind === "cool" ? (sr.ch.value + " / " + sr.ch.max) : win.fmtSens(sr.ch.kind, sr.ch.value))
                                    color: sr.hot ? win.heatGlow : Theme.text
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Theme.wStrong
                                    font.features: ({ "tnum": 1 })
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.preferredWidth: 78
                                    horizontalAlignment: Text.AlignRight
                                    text: sr.ch && sr.ch.kind !== "cool" && win.sensLo[sr.ch.id] !== undefined ? win.fmtSens(sr.ch.kind, win.sensLo[sr.ch.id]) : "—"
                                    color: FaceKit.instMuted
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.preferredWidth: 78
                                    horizontalAlignment: Text.AlignRight
                                    text: sr.ch && sr.ch.kind !== "cool" && win.sensHi[sr.ch.id] !== undefined ? win.fmtSens(sr.ch.kind, win.sensHi[sr.ch.id]) : "—"
                                    color: FaceKit.instMuted
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.preferredWidth: 84
                                    horizontalAlignment: Text.AlignRight
                                    text: {
                                        if (!sr.ch || sr.ch.kind === "cool")
                                            return "";
                                        if (sr.ch.crit !== null && sr.ch.crit !== undefined)
                                            return qsTr("crit %1").arg(win.fmtSens(sr.ch.kind, sr.ch.crit));
                                        if (sr.ch.max !== null && sr.ch.max !== undefined)
                                            return qsTr("max %1").arg(win.fmtSens(sr.ch.kind, sr.ch.max));
                                        return "—";
                                    }
                                    color: FaceKit.instDim
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tMicro
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                    ScrollRail { flick: sensList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: sensHead.height + Theme.s4 }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        visible: win.sensLoaded && win.sensRows.length === 0
                        text: qsTr("No %1 sensors on this machine.").arg(win.sensKind === "in" ? qsTr("voltage") : (win.sensKind === "curr" ? qsTr("current") : (win.sensKind === "power" ? qsTr("power") : win.sensKind)))
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                }
            }
            // ── SEARCH (Ctrl+F from anywhere) ─────────────────────────
            // One search over everything the app knows: pages, the summary,
            // every device and its properties, every driver, every sensor.
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Search"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Search")
                    line: win.hits.length ? qsTr("%1 for “%2”").arg(win.pl(win.hits.length, qsTr("match"), qsTr("matches"))).arg(win.query.trim()) : qsTr("Nothing matches “%1”").arg(win.query.trim())
                    IceBtn { text: qsTr("Clear"); onTapped: { win.query = ""; } }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SetEtch { anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.void_, 0.34) }
                    ListView {
                        id: hitList
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        clip: true
                        activeFocusOnTab: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.hits
                        currentIndex: win.searchSel
                        highlightFollowsCurrentItem: false
                        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                        Keys.onPressed: function (ev) {
                            var n = win.hits.length;
                            if (ev.key === Qt.Key_Down) win.searchSel = Math.min(n - 1, win.searchSel + 1);
                            else if (ev.key === Qt.Key_Up) { if (win.searchSel <= 0) win.focusSearch(); else win.searchSel--; }
                            else if (ev.key === Qt.Key_PageDown) win.searchSel = Math.min(n - 1, win.searchSel + 10);
                            else if (ev.key === Qt.Key_PageUp) win.searchSel = Math.max(0, win.searchSel - 10);
                            else if (ev.key === Qt.Key_Home) win.searchSel = 0;
                            else if (ev.key === Qt.Key_End) win.searchSel = n - 1;
                            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) win.openHit(win.hits[win.searchSel]);
                            else if (ev.key === Qt.Key_Escape) { win.query = ""; }
                            else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && win.hits[win.searchSel]) win.copyText(win.hits[win.searchSel].title);
                            else return;
                            ev.accepted = true;
                        }
                        delegate: ListLine {
                            required property var modelData
                            required property int index
                            width: hitList.width - Theme.s4
                            icon: modelData.icon || "search"
                            title: modelData.title
                            sub: modelData.sub
                            value: modelData.kind === "dev" ? qsTr("Device") : (modelData.kind === "mod" ? qsTr("Driver") : (modelData.kind === "sens" ? qsTr("Sensor") : ""))
                            warn: modelData.kind === "dev" && String(modelData.sub).indexOf(qsTr("needs attention")) >= 0
                            selected: win.searchSel === index
                            onClicked: function (mods) { hitList.forceActiveFocus(); win.searchSel = index; }
                            onDoubleClicked: win.openHit(modelData)
                            onMenu: {
                                win.searchSel = index;
                                Menu.openAtPointer([
                                    { label: qsTr("Open"), icon: "chev", hint: "Enter", action: function () { win.openHit(modelData); } },
                                    { label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(modelData.title); } }
                                ], null, modelData.title, 0, 0);
                            }
                        }
                    }
                    ScrollRail { flick: hitList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        width: parent.width - Theme.s10
                        visible: win.hits.length === 0
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("Try a device, a vendor, a driver, a sensor or a part number — for example “camera”, “nvme”, “DDR5” or “coretemp”.")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                }
            }
            // ── PROFILES ──────────────────────────────────────────────
            // Each card is a profile by NAME; the governor / boost / EPP it sets is the small line.
            // Below, a real editor: name, description, governor, energy preference, boost, fans,
            // Apply / Save / Duplicate / New / Delete (Delete asks in-page).
            Flickable {
                id: profFlick
                anchors.fill: parent
                visible: win.view === "Profiles"
                clip: true
                contentWidth: width
                contentHeight: profCol.height
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 1
            ColumnLayout {
                id: profCol
                width: profFlick.width
                height: Math.max(profFlick.height, implicitHeight)
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Profiles")
                    line: win.profInUse >= 0 ? qsTr("In use: %1 · double-click a card to apply it").arg(win.profiles[win.profInUse].name)
                                             : qsTr("The machine's current settings match no saved profile · double-click a card to apply it")
                    IceBtn { text: qsTr("New profile"); onTapped: win.kick(profNew) }
                }
                GridLayout {
                    id: profileGrid
                    Layout.fillWidth: true
                    columns: Math.max(1, Math.min(win.profiles.length, win.gridColumns(4, 140, width)))
                    rowSpacing: Theme.s3
                    columnSpacing: Theme.s3
                    Repeater {
                        model: win.profiles
                        Item {
                            id: pcard
                            required property var modelData
                            required property int index
                            readonly property bool sel: pcard.index === win.profIdx
                            readonly property bool used: pcard.index === win.profInUse
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(104, pcBody.implicitHeight + Theme.s4 * 2)
                            HoverHandler { id: pcHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.loadEditor(pcard.index); onDoubleTapped: win.applyProfile(pcard.modelData) }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { win.loadEditor(pcard.index); win.profMenu(pcard.index); } }
                            SetEtch {
                                anchors.fill: parent
                                cut: Theme.instChamfer
                                edge: pcard.sel ? win.iceFocus : (pcHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft)
                                fill: pcard.sel ? FaceKit.instWashHot : (pcHov.hovered ? FaceKit.instWash : FaceKit.a(Theme.void_, 0.34))
                            }
                            ColumnLayout {
                                id: pcBody
                                anchors.fill: parent
                                anchors.margins: Theme.s4
                                anchors.leftMargin: Theme.s5
                                spacing: Theme.s1
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s2
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: String(pcard.modelData.name || qsTr("Profile"))
                                        color: Theme.text
                                        font.family: FaceKit.fTech
                                        font.pixelSize: Theme.instTRead
                                        font.weight: Font.Bold
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: Theme.instTTitle
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: 2
                                    }
                                    SetPill { visible: pcard.used; text: qsTr("in use"); level: 0 }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: String(pcard.modelData.description || "")
                                    visible: text.length > 0
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 3
                                }
                                Item { Layout.fillHeight: true }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.profLine(pcard.modelData)
                                    color: FaceKit.instDim
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tMicro
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                }
                            }
                        }
                    }
                }
                // ── the editor ──
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: edCol.implicitHeight + Theme.s6 * 2
                    SetEtch { anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.void_, 0.34) }
                    ColumnLayout {
                        id: edCol
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        spacing: Theme.s4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                text: qsTr("EDIT PROFILE")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                font.letterSpacing: Theme.trackMicro
                            }
                            SetPill { visible: win.editDirty; text: qsTr("unsaved changes"); level: 1 }
                            Item { Layout.fillWidth: true }
                            Text {
                                renderType: Theme.textCrisp
                                text: win.profiles.length ? qsTr("%1 of %2").arg(win.profIdx + 1).arg(win.profiles.length) : ""
                                color: FaceKit.instDim
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: Theme.s8
                            // left: identity
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                spacing: Theme.s2
                                AppCap { label: qsTr("Name") }
                                AppField {
                                    id: nameField
                                    Layout.fillWidth: true
                                    hint: qsTr("Profile name")
                                    onEdited: function (t) { win.editName = t; }
                                }
                                AppCap { label: qsTr("Description"); Layout.topMargin: Theme.s3 }
                                AppField {
                                    id: descField
                                    Layout.fillWidth: true
                                    hint: qsTr("What it is for — e.g. quiet for calls")
                                    onEdited: function (t) { win.editDesc = t; }
                                }
                                AppCap { label: qsTr("What applying it does"); Layout.topMargin: Theme.s3 }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: {
                                        var b = [];
                                        if (HardwareCaps.canSetGovernor && win.editGov) b.push(qsTr("CPU governor → %1").arg(win.editGov));
                                        if (HardwareCaps.canSetEpp && win.editEpp) b.push(qsTr("Energy preference → %1").arg(win.editEpp.replace(/_/g, " ")));
                                        if (win.hasBoost) b.push(qsTr("Turbo boost → %1").arg(win.editBoost ? qsTr("on") : qsTr("off")));
                                        if (HardwareCaps.canSetFan) b.push(qsTr("Fans → %1").arg(win.fanLabel(win.editFan)));
                                        else if (win.ecState) b.push(qsTr("Fans stay with the embedded controller (%1)").arg(win.ecState.fan_mode));
                                        if (win.hasPower) b.push(qsTr("Power mode follows the profile name"));
                                        return b.length ? "• " + b.join("\n• ") : qsTr("Nothing this machine can change.");
                                    }
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.25
                                }
                                Item { Layout.fillHeight: true }
                            }
                            // right: what it sets
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.preferredWidth: 1
                                spacing: Theme.s3
                                AppCap { label: qsTr("CPU governor") }
                                SetChoice {
                                    id: editGovChoice
                                    Layout.fillWidth: true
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
                                AppCap { label: qsTr("Energy preference"); visible: HardwareCaps.hasEpp }
                                SetChoice {
                                    id: editEppChoice
                                    Layout.fillWidth: true
                                    visible: HardwareCaps.hasEpp
                                    value: win.editEpp
                                    options: {
                                        var out = [{ value: "", label: qsTr("leave as is") }];
                                        var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                                        for (var i = 0; i < ch.length; i++)
                                            out.push({ value: ch[i], label: String(ch[i]).replace(/_/g, " ") });
                                        return out;
                                    }
                                    onChosen: function (v) { win.editEpp = v; }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: Theme.s2
                                    AppCap { label: qsTr("Turbo boost") }
                                    Item { Layout.fillWidth: true }
                                    SetSwitch {
                                        checked: win.editBoost
                                        enabled: win.hasBoost
                                        onToggled: function (v) { win.editBoost = v; }
                                    }
                                }
                                AppCap { label: qsTr("Fans"); visible: HardwareCaps.canSetFan }
                                SetChoice {
                                    id: editFanChoice
                                    Layout.fillWidth: true
                                    visible: HardwareCaps.canSetFan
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
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: !HardwareCaps.canSetFan
                                    text: win.ecState ? qsTr("Fan speed is run by the embedded controller (mode %1); profiles do not change it on this machine.").arg(win.ecState.fan_mode)
                                                      : qsTr("This machine does not let software set the fans.")
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    wrapMode: Text.WordWrap
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            IceBtn {
                                text: qsTr("Apply now")
                                primary: true
                                onTapped: {
                                    if (win.editDirty)
                                        win.saveEditor();
                                    if (win.profIdx >= 0 && win.profIdx < win.profiles.length)
                                        win.applyProfile({ name: win.editName, governor: win.editGov, boost: win.editBoost, epp: win.editEpp, fan_mode: win.editFan, fan_pwm_pct: win.profiles[win.profIdx].fan_pwm_pct });
                                }
                            }
                            IceBtn { text: qsTr("Save"); enabled: win.editDirty; onTapped: win.saveEditor() }
                            IceBtn { text: qsTr("Revert"); visible: win.editDirty; onTapped: win.loadEditor(win.profIdx) }
                            IceBtn { text: qsTr("Duplicate"); onTapped: win.dupProfile() }
                            Item { Layout.fillWidth: true }
                            SetButton {
                                small: true
                                ghost: true
                                danger: true
                                text: qsTr("Delete…")
                                enabled: win.profiles.length > 1
                                onClicked: win.askDeleteProfile(win.profIdx)
                            }
                        }
                    }
                }
            }
            }
            // ── RGB ───────────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "RGB"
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
            Flickable {
                id: pwrFlick
                anchors.fill: parent
                visible: win.view === "Power"
                clip: true
                contentWidth: width
                contentHeight: pwrCol.height
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height + 1
            ColumnLayout {
                id: pwrCol
                width: pwrFlick.width
                height: Math.max(pwrFlick.height, implicitHeight)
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
                        telemetry: qsTr("turbo")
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
                        telemetry: win.cpu.freq ? (Math.round(win.cpu.freq.min) + "–" + Math.round(win.cpu.freq.max)) : ""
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
                        kicker: win.profile.length ? qsTr("POWER PROFILE") : qsTr("NYXUS PROFILE")
                        value: win.profile.length ? win.powerLabel(win.profile)
                               : (win.profInUse >= 0 ? String(win.profiles[win.profInUse].name) : qsTr("Custom"))
                        telemetry: win.profile.length ? qsTr("daemon") : qsTr("Nyxus")
                        pipKind: "ice"
                        onActivated: { win.query = ""; win.tab = "Profiles"; }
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

            }
            // ── PROCESSES ─────────────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.view === "Processes"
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

    // ── Device Properties sheet (Enter / double-click on a device) ────────
    // Device Manager's Properties: the device on the left, its driver on the
    // right — module description, version, licence, file, parameters.
    Item {
        id: propsSheet
        anchors.fill: parent
        visible: win.propsOpen && !!win.selDev
        z: 50
        onVisibleChanged: if (visible) psFocus.forceActiveFocus()
        Rectangle {
            anchors.fill: parent
            color: FaceKit.a(Theme.void_, 0.86)
            TapHandler { onTapped: win.propsOpen = false }
        }
        Item {
            id: psFocus
            focus: true
            Keys.onEscapePressed: function (e) { win.propsOpen = false; win.focusContent(); e.accepted = true; }
            Keys.onPressed: function (e) {
                if ((e.modifiers & Qt.ControlModifier) && e.key === Qt.Key_C) { win.copyText(win.devText(win.selDev)); win.note = qsTr("Copied %1").arg(win.selDev.name); e.accepted = true; }
            }
        }
        Item {
            id: psCard
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s10 * 2, 900)
            height: Math.min(parent.height - Theme.s10 * 2, 560)
            TapHandler { }   // swallow taps so the scrim does not close it
            SetEtch { anchors.fill: parent; cut: Theme.instChamfer * 2; edge: FaceKit.instLine; fill: FaceKit.a(Theme.void_, 0.94) }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s7
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    GlyphIcon { size: 22; name: win.selDev ? win.catOf(win.selDev.cat).icon : "chip"; color: win.selDev && win.selDev.problem ? win.heat : FaceKit.instAcc }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.selDev ? win.selDev.name : ""
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tTitle
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: win.selDev ? [win.catOf(win.selDev.cat).label, win.selDev.vendor, win.selDev.bus + (win.selDev.addr ? " " + win.selDev.addr : "")].filter(function (x) { return x && x.length; }).join(" · ") : ""
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                    }
                    SetPill {
                        text: win.selDev && win.selDev.problem ? qsTr("needs attention") : qsTr("working")
                        level: win.selDev && win.selDev.problem ? 1 : 0
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: !!win.selDev && !!win.selDev.problem
                    text: win.selDev ? win.selDev.problem : ""
                    color: win.heatGlow
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.Wrap
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s6
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        spacing: Theme.s2
                        AppCap { label: qsTr("Device") }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: psDevFlick
                                anchors.fill: parent
                                clip: true
                                contentWidth: width
                                contentHeight: psDevCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: psDevCol
                                    width: parent.width - Theme.s4
                                    spacing: 1
                                    Repeater {
                                        model: win.selDev ? win.selDev.props : []
                                        PropLine { required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                                    }
                                }
                            }
                            ScrollRail { flick: psDevFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        spacing: Theme.s2
                        readonly property string mod: win.selDev ? win.firstModule(win.selDev) : ""
                        AppCap { label: qsTr("Driver") }
                        PropLine { label: qsTr("Driver"); value: win.selDev ? (win.selDev.driver || qsTr("none")) : ""; warn: !!win.selDev && !win.selDev.driver }
                        PropLine { label: qsTr("Kernel module"); value: win.selDev ? (win.selDev.module || "—") : "" }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: psDrvFlick
                                anchors.fill: parent
                                clip: true
                                contentWidth: width
                                contentHeight: psDrvCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                ColumnLayout {
                                    id: psDrvCol
                                    width: parent.width - Theme.s4
                                    spacing: 1
                                    Repeater {
                                        model: (win.selDev && win.modInfo && win.modInfo.name === win.firstModule(win.selDev)) ? (win.modInfo.fields || []) : []
                                        PropLine {
                                            required property var modelData
                                            label: String(modelData[0]).charAt(0).toUpperCase() + String(modelData[0]).slice(1)
                                            value: String(modelData[1])
                                        }
                                    }
                                    PropLine {
                                        visible: !!(win.selDev && win.modInfo && win.modInfo.name === win.firstModule(win.selDev) && (win.modInfo.params || []).length)
                                        label: qsTr("Parameters")
                                        value: (win.modInfo && win.modInfo.params) ? win.modInfo.params.map(function (p) { return p[0] + " = " + p[1]; }).join("\n") : ""
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        visible: !!win.selDev && win.firstModule(win.selDev).length === 0
                                        text: win.selDev && win.selDev.module === "built-in" ? qsTr("This driver is built into the kernel, so there is no module file to describe.")
                                              : qsTr("No kernel driver is attached to this device.")
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                            ScrollRail { flick: psDrvFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    IceBtn { text: qsTr("Copy all"); onTapped: { win.copyText(win.devText(win.selDev)); win.note = qsTr("Copied %1").arg(win.selDev.name); } }
                    IceBtn {
                        visible: !!win.selDev && win.firstModule(win.selDev).length > 0
                        text: qsTr("Open in Drivers")
                        onTapped: { var m = win.firstModule(win.selDev); win.propsOpen = false; win.showDriver(m); }
                    }
                    Item { Layout.fillWidth: true }
                    IceBtn { text: qsTr("Close"); primary: true; onTapped: { win.propsOpen = false; win.focusContent(); } }
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
