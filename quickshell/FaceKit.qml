pragma Singleton
// Nyxus Suxyn — the widget-theme kit (2026-11-20, widget-themes-20261120.html).
//
// The ONE palette and the ONE set of thresholds every themed widget face
// reads. Faces under faces/<style>/ are views only: they read Sys, the
// clock, Reminders, the weather cache and the sticky file through their
// host chip, and they colour what they read through this file. Nothing here
// polls, times or fetches.
//
// Colours follow the look (Theme.lookMagma). Grounds and type come from
// Theme so high contrast still applies; the warn / hot / gold / seam rungs
// are the mockup's own per-look values, because the approved design reads
// its zones off them and Theme carries no single token for "hot on magma".
//
// Thresholds are the shell's numbers, to the digit: load 75 / 90, temps
// 75 / 85 (Sys.tempNear / tempLimit), case 65 / 75, fans Sys.fanNear /
// fanLimit, battery 20 / 10 when not charging.
import Quickshell
import QtQuick

Singleton {
    id: kit

    readonly property bool magma: Theme.lookMagma

    // widgets-merge (2026-11-22): themed faces sit INSIDE the layered glass
    // chip. True = the card's ground is the glass (Widgets.qml glassUnder)
    // and FaceGround draws nothing; false = the old flat FaceSlab plate.
    readonly property bool glass: true

    // ── grounds + type ──────────────────────────────────────────────
    readonly property color keepVoid_: Theme.keepVoid_
    readonly property color keepSurface: Theme.keepSurface
    readonly property color keepElev: Theme.keepElevated
    readonly property color shelf: magma ? "#0d0403" : "#03080a"
    readonly property color keepText: Theme.keepTextValue
    readonly property color muted: Theme.swBody
    readonly property color keepDim: Theme.keepTextLabel

    // ── the 7-stop ladder (glacier IS the planet ladder under MAGMA) ──
    readonly property color keepL0: Theme.rose ? Theme.keepLitLook[0] : Theme.paintLayers.glacier[0]
    readonly property color keepL1: Theme.rose ? Theme.keepLitLook[1] : Theme.paintLayers.glacier[1]
    readonly property color keepL2: Theme.rose ? Theme.keepLitLook[2] : Theme.paintLayers.glacier[2]
    readonly property color keepL3: Theme.rose ? Theme.keepLitLook[3] : Theme.paintLayers.glacier[3]
    readonly property color keepL4: Theme.rose ? Theme.keepLitLook[4] : Theme.paintLayers.glacier[4]
    readonly property color keepL5: Theme.rose ? Theme.keepLitLook[5] : Theme.paintLayers.glacier[5]
    readonly property color keepL6: Theme.rose ? Theme.keepLitLook[6] : Theme.paintLayers.glacier[6]

    // ── state rungs ─────────────────────────────────────────────────
    readonly property color keepSeam: Theme.rose ? Theme.keepSeamInk : magma ? "#6a2a1f" : "#4f7fa6"
    readonly property color warn: Theme.mxBleed ? Theme.mbW : magma ? "#ff872e" : "#f47d2b"
    readonly property color hot: Theme.mxBleed ? Theme.mbW : magma ? "#f5d76e" : "#d84e22"
    readonly property color gold: Theme.mxBleed ? Theme.mbW : magma ? "#e8a021" : "#b07a2a"
    readonly property color ok: Theme.mxBleed ? Theme.mbW : Theme.success.body
    readonly property color okDim: Theme.mxBleed ? Theme.mbT2 : Theme.success.dim
    readonly property color pipHot: Theme.mxBleed ? Theme.mbW : "#d84e22"
    readonly property color white: "#ffffff"
    // The deep stop a fluid / body falls to at its foot.
    readonly property color keepDeep: magma ? keepL4 : keepL2
    // The extrusion / limb colour for slab numerals and planets.
    readonly property color keepLimb: magma ? keepL4 : keepL3

    // ── type ────────────────────────────────────────────────────────
    readonly property string fUi: Theme.fUi
    readonly property string fNum: Theme.fNum
    readonly property string fTech: Theme.fTech
    // Orbitron draws its zero slashed; the instrument numerals are clean ovals
    // (mockup v2), so a plain Text in fTech runs its digits through this (0 -> the
    // font's own O). SetNum does the same per digit cell.
    readonly property bool plainZero: String(Theme.fTech).toLowerCase().indexOf("orbitron") >= 0
    function zero(s) { return plainZero ? String(s).replace(/0/g, "O") : String(s); }

    // ── geometry the faces share ────────────────────────────────────
    // A themed card is 336 wide (the 348 layer less a 6 px margin each
    // side). Faces lay out in card coordinates: the mockup's x is card x
    // + 6, so the mockup's "22" content edge is 16 here, its "326" is 320.
    readonly property int cardW: 336
    readonly property int padX: 16

    // ── instrument roles (redesign 2026-11-25, Phase 0) ─────────────
    // The design-system roles every Set*/AppInst/WidgetInst part reads, so
    // one edit here re-tones the whole family in BOTH looks. Mockup names in
    // brackets. No hexes: everything is a rung of the ladder above.
    // v2 (2026-11-25): Ice is lit from ABOVE (bright top edge, shadowed foot);
    // Magma is lit from BELOW (dim top, ember foot + a one-hair ember lip:
    // heat rises). One edge colour became three, plus highlight / sheen / lip.
    // ROSE (#97, rose-wide-1206): with Theme.rose every role below is the rose light; the second branch is today.
    readonly property color keepInstEdgeTop:  Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.28) : magma ? Qt.rgba(1.000, 0.769, 0.627, 0.30) : Qt.rgba(0.839, 0.957, 1.000, 0.46)
    readonly property color keepInstEdgeSide: Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.18) : magma ? Qt.rgba(0.745, 0.314, 0.173, 0.36) : Qt.rgba(0.431, 0.667, 0.843, 0.32)
    readonly property color keepInstEdgeBot:  Theme.rose ? Theme.soften(Theme.keepRoseViolet, 0.34) : magma ? Qt.rgba(1.000, 0.502, 0.204, 0.46) : Qt.rgba(0.157, 0.314, 0.471, 0.40)
    readonly property color instEdge:     magma ? keepInstEdgeSide : keepInstEdgeSide   // [--line-2] single-colour fallback
    readonly property color instLip:      magma ? Qt.rgba(1.000, 0.471, 0.188, 0.14) : "transparent"
    readonly property color keepInstHi:       Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.06) : magma ? Qt.rgba(1.000, 0.863, 0.784, 0.05) : Qt.rgba(0.933, 0.988, 1.000, 0.09)
    readonly property color keepInstSheen:    Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.05) : magma ? Qt.rgba(1.000, 0.627, 0.431, 0.03) : a(keepL5, 0.055)
    readonly property color keepInstLine:     Theme.rose ? Theme.soften(Theme.keepSeamInk, 0.62) : magma ? Qt.rgba(0.690, 0.298, 0.165, 0.40) : a(keepL4, 0.40)   // [--line]
    readonly property color keepInstLineSoft: Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.14) : magma ? Qt.rgba(0.690, 0.298, 0.165, 0.24) : a(keepL4, 0.24)   // separators
    readonly property color keepInstPipOff:   Theme.rose ? Theme.keepRoseTrack : magma ? Qt.rgba(0.588, 0.227, 0.133, 0.42) : a(keepL4, 0.32)   // [--pip-off]
    readonly property color keepInstLit:      Theme.rose ? Theme.keepIcePeak : magma ? "#ffb27a" : keepL6                                      // peak
    readonly property color keepInstAcc:      Theme.rose ? Theme.keepAccInk : magma ? keepL6 : keepL5                                             // [--acc]
    readonly property color keepInstInk:     Theme.keepVoid_    // [--acc-ink] text on a lit surface
    readonly property color keepInstGlow:    Theme.rose ? Theme.soften(Theme.keepRoseViolet, 0.36) : magma ? Qt.rgba(1.0, 0.471, 0.157, 0.36) : a(keepL0, 0.34)   // [--glow] radius <= 16, lit parts only
    readonly property color keepInstWash:    Theme.rose ? Theme.soften(Theme.keepRoseLavender, 0.07) : magma ? a(keepL6, 0.08) : a(keepL5, 0.07)    // secondary button / tile ground tint
    readonly property color keepInstWashHot: Theme.rose ? Theme.soften(Theme.keepRoseViolet, 0.20) : magma ? a(keepL6, 0.16) : a(keepL5, 0.14)    // hover
    readonly property color keepInstScroll:    Theme.rose ? Theme.soften(Theme.keepRoseLilac, 0.32) : magma ? Qt.rgba(1.0, 0.529, 0.180, 0.26) : Qt.rgba(0.718, 0.902, 0.949, 0.26)
    readonly property color keepInstScrollHot: Theme.rose ? Theme.soften(Theme.keepRoseMagenta, 0.75) : magma ? Qt.rgba(1.0, 0.529, 0.180, 0.50) : Qt.rgba(0.718, 0.902, 0.949, 0.48)
    readonly property color keepInstFocus:   Theme.rose ? Theme.keepRingInk : magma ? "#ffb27a" : keepL0               // focus ring
    // Tinted (not grey) text for the instrument parts. Theme.keepTextLabel/Muted stay
    // shell-wide as they were; Magma instruments use these.
    readonly property color instMuted: Theme.mxBleed ? Theme.mbT2 :   magma ? "#dacdc6" : Theme.textSoft
    readonly property color instDim: Theme.mxBleed ? Theme.mbT3 :     magma ? "#b49f95" : Theme.keepTextLabel
    readonly property color keepInstFaint:   magma ? "#8c776d" : "#7d88aa"
    // Instrument warn / hot. Gold warn on Magma (the accent is already orange,
    // so warn must not be). ONE-LINE REVERT: set instGoldWarn to false.
    readonly property bool instGoldWarn: true
    readonly property color instWarn: Theme.mxBleed ? Theme.mbW :    (magma && instGoldWarn) ? "#f5d76e" : warn
    readonly property color instHot: Theme.mxBleed ? Theme.mbW :     (magma && instGoldWarn) ? "#ff5a36" : hot
    readonly property color instDanger: Theme.mxBleed ? Theme.mbW :  Theme.paintLayers.magma[5]   // danger family (both looks)
    readonly property color instDangerInk: Theme.mxBleed ? Theme.mbW : Theme.paintLayers.magma[0]
    // ══ 12-11 THEME REMAP (theme-rollout-1211) — generated by remapgen.py ══
    // the instrument kit follows the same central remap; the lock's parts (SetEtch, SetTooltip) read keepX.
    readonly property color text: Theme.mxBleed ? Theme.mbT1 : Theme.mx && !Theme.highContrast ? Theme.mxT1 : keepText
    readonly property color dim: Theme.mxBleed ? Theme.mbT3 : Theme.mx && !Theme.highContrast ? Theme.mxT2 : keepDim
    readonly property color void_: Theme.mxBleed ? Theme.mbK0 : Theme.mx && !Theme.highContrast ? Theme.mxDeep : keepVoid_
    readonly property color surface: Theme.mxBleed ? Theme.mbK0 : Theme.mx && !Theme.highContrast ? Theme.mxDeep : keepSurface
    readonly property color elev: Theme.mxBleed ? Theme.mbK1 : Theme.mx && !Theme.highContrast ? Theme.mxBodyBot : keepElev
    readonly property color l0: Theme.mxBleed ? Theme.mbA(0.14) : Theme.mx && !Theme.highContrast ? Theme.litLook[0] : keepL0
    readonly property color l1: Theme.mxBleed ? Theme.mbA(0.28) : Theme.mx && !Theme.highContrast ? Theme.litLook[1] : keepL1
    readonly property color l2: Theme.mxBleed ? Theme.mbA(0.42) : Theme.mx && !Theme.highContrast ? Theme.litLook[2] : keepL2
    readonly property color l3: Theme.mxBleed ? Theme.mbA(0.58) : Theme.mx && !Theme.highContrast ? Theme.litLook[3] : keepL3
    readonly property color l4: Theme.mxBleed ? Theme.mbA(0.74) : Theme.mx && !Theme.highContrast ? Theme.litLook[4] : keepL4
    readonly property color l5: Theme.mxBleed ? Theme.mbA(0.88) : Theme.mx && !Theme.highContrast ? Theme.litLook[5] : keepL5
    readonly property color l6: Theme.mxBleed ? Theme.mbW : Theme.mx && !Theme.highContrast ? Theme.litLook[6] : keepL6
    readonly property color deep: Theme.mxBleed ? (Theme.mbGlass ? Theme.mbOnyx : Theme.mbTrk) : Theme.mx && !Theme.highContrast ? Theme.litLook[2] : keepDeep
    readonly property color limb: Theme.mxBleed ? (Theme.mbGlass ? Theme.mbOnyx : Theme.mbTrk) : Theme.mx && !Theme.highContrast ? Theme.litLook[3] : keepLimb
    readonly property color seam: Theme.mxBleed ? Theme.mbT3 : Theme.mx && !Theme.highContrast ? Theme.mxT3 : keepSeam
    readonly property color instEdgeTop: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.22) : keepInstEdgeTop
    readonly property color instEdgeSide: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.12) : keepInstEdgeSide
    readonly property color instEdgeBot: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.07) : keepInstEdgeBot
    readonly property color instHi: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.06) : keepInstHi
    readonly property color instSheen: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, Theme.mxSheen * 2) : keepInstSheen
    readonly property color instLine: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxT3, 0.62) : keepInstLine
    readonly property color instLineSoft: Theme.mxBleed ? Theme.mbA(0.05) : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.12) : keepInstLineSoft
    readonly property color instPipOff: Theme.mxBleed ? (Theme.mbGlass ? Theme.mbOnyx : Theme.mbTrk) : Theme.mx && !Theme.highContrast ? Theme.mxDeep : keepInstPipOff
    readonly property color instLit: Theme.mxBleed ? Theme.mbW : Theme.mx && !Theme.highContrast ? Theme.mxLcore : keepInstLit
    readonly property color instAcc: Theme.mxBleed ? Theme.mbW : Theme.mx && !Theme.highContrast ? Theme.mxL : keepInstAcc
    readonly property color instGlow: Theme.mxBleed ? "transparent" : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxL, Theme.mxGlowA * 0.6) : keepInstGlow
    readonly property color instWash: Theme.mxBleed ? Theme.mbA(0) : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.06) : keepInstWash
    readonly property color instWashHot: Theme.mxBleed ? Theme.mbK0 : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.12) : keepInstWashHot
    readonly property color instScroll: Theme.mxBleed ? Theme.mbA(0.20) : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxWarm, 0.28) : keepInstScroll
    readonly property color instScrollHot: Theme.mxBleed ? Theme.mbA(0.55) : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxL, 0.75) : keepInstScrollHot
    readonly property color instFocus: Theme.mxBleed ? Theme.mbW : Theme.mx && !Theme.highContrast ? Theme.mxA(Theme.mxL, 0.90) : keepInstFocus
    readonly property color instFaint: Theme.mxBleed ? Theme.mbT3 : Theme.mx && !Theme.highContrast ? Theme.mxT3 : keepInstFaint
    readonly property color instInk: Theme.mxBleed ? Theme.mbK0 : Theme.mx && !Theme.highContrast ? Theme.mxDeep : keepInstInk
    // ══ end THEME REMAP ══

    // ── colour helpers ──────────────────────────────────────────────
    function c(v) { return (typeof v === "string") ? Qt.color(v) : v; }
    function a(col, alpha) {
        var q = kit.c(col);
        return Qt.rgba(q.r, q.g, q.b, alpha);
    }
    function mix(c1, c2, t) {
        var p = kit.c(c1), q = kit.c(c2);
        t = Math.max(0, Math.min(1, t));
        return Qt.rgba(p.r + (q.r - p.r) * t, p.g + (q.g - p.g) * t,
                       p.b + (q.b - p.b) * t, p.a + (q.a - p.a) * t);
    }
    function clamp(x, lo, hi) {
        if (lo === undefined) lo = 0;
        if (hi === undefined) hi = 1;
        return Math.max(lo, Math.min(hi, x));
    }

    // ── thresholds (0 calm · 1 warn · 2 hot) ────────────────────────
    // `S` is the host's Sys (the real singleton in the shell, a stand-in in
    // the face lab). Every Sys read a face makes goes through `host.sys`.
    function lvLoad(p) { return p >= 90 ? 2 : p >= 75 ? 1 : 0; }
    function lvTemp(t) { return t >= 85 ? 2 : t >= 75 ? 1 : 0; }     // Sys.tempLimit / tempNear
    function lvCase(t) { return t >= 75 ? 2 : t >= 65 ? 1 : 0; }
    function lvFan(rpm, S) {
        var mx = S ? S.fanMax : 0;                                    // Sys.fanLimit / fanNear
        return mx > 0 && rpm / mx >= 0.90 ? 2 : mx > 0 && rpm / mx >= 0.75 ? 1 : 0;
    }
    function fanFrac(rpm, S) {                                        // Sys.fanBar
        if (rpm <= 0) return 0;
        var mx = S && S.fanMax > 0 ? S.fanMax : 7000;
        return Math.min(1, rpm / mx);
    }
    function fanScale(S) { return S && S.fanMax > 0 ? S.fanMax : 7000; }
    function lvBat(p, charging) { return charging ? 0 : p <= 10 ? 2 : p <= 20 ? 1 : 0; }
    function tone(l) { return l === 2 ? kit.hot : l === 1 ? kit.warn : kit.keepL5; }
    function peak(l) { return l === 0 ? kit.keepL6 : kit.tone(l); }
    // Fill for an "off" segment in a warn / hot zone vs a calm one.
    function zoneOff(zone, alpha) {
        return zone === 2 ? kit.a(kit.hot, alpha) : zone === 1 ? kit.a(kit.warn, alpha)
                          : kit.a(kit.keepL4, alpha);
    }

    // The heat ramp: °C → colour, ice to magma (or ember to gold).
    function heat(t) {
        var st = kit.magma
            ? [[35, kit.mix(kit.keepL4, kit.keepL5, 0.45)], [55, kit.keepL5], [72, kit.keepL6], [80, kit.warn], [90, kit.hot]]
            : [[35, kit.keepL4], [55, kit.keepL0], [72, kit.keepL5], [80, kit.warn], [90, kit.hot]];
        if (t <= st[0][0])
            return kit.c(st[0][1]);
        for (var i = 1; i < st.length; i++) {
            if (t <= st[i][0])
                return kit.mix(st[i - 1][1], st[i][1], (t - st[i - 1][0]) / (st[i][0] - st[i - 1][0]));
        }
        return kit.c(st[st.length - 1][1]);
    }

    // ── shared readings ─────────────────────────────────────────────
    // The SYSTEM card's state light. Same predicate Widgets.qml's classic
    // vitals body uses (vitalsBody.inBand), so every family agrees.
    function inBand(S) {
        return S.cpuPercent < 90 && S.memPercent < 90 && S.diskPercent < 90
            && !(S.hasGpu && S.gpuPercent >= 90)
            && !(S.hasTemp && S.tempC >= 85)
            && !(S.hasBattery && !S.batteryCharging && S.batteryPercent <= 15);
    }
    // The out-of-band list, worst first: [label, readout, level].
    function issues(S) {
        var L = [];
        function add(lab, txt, lv) { if (lv > 0) L.push([lab, txt, lv, L.length]); }
        add(qsTr("PROCESSOR"), S.cpuPercent + "%", kit.lvLoad(S.cpuPercent));
        if (S.hasGpu) add(qsTr("GRAPHICS"), S.gpuPercent + "%", kit.lvLoad(S.gpuPercent));
        add(qsTr("MEMORY"), S.memPercent + "%", kit.lvLoad(S.memPercent));
        add(qsTr("STORAGE"), S.diskPercent + "%", kit.lvLoad(S.diskPercent));
        if (S.cpuTempC > 0) add(qsTr("CPU TEMP"), S.cpuTempC + "°C", kit.lvTemp(S.cpuTempC));
        if (S.gpuTempC > 0) add(qsTr("GPU TEMP"), S.gpuTempC + "°C", kit.lvTemp(S.gpuTempC));
        if (S.memTempC > 0) add(qsTr("RAM TEMP"), S.memTempC + "°C", kit.lvTemp(S.memTempC));
        if (S.caseTempC > 0) add(qsTr("CASE"), S.caseTempC + "°C", kit.lvCase(S.caseTempC));
        if (S.cpuFanRpm > 0) add(qsTr("CPU FAN"), S.cpuFanRpm + " RPM", kit.lvFan(S.cpuFanRpm, S));
        if (S.gpuFanRpm > 0) add(qsTr("GPU FAN"), S.gpuFanRpm + " RPM", kit.lvFan(S.gpuFanRpm, S));
        if (S.hasBattery)
            add(qsTr("BATTERY"), S.batteryPercent + "%", kit.lvBat(S.batteryPercent, S.batteryCharging));
        // V4's sort is not stable: tie-break on reading order.
        L.sort(function (x, y) { return (y[2] - x[2]) || (x[3] - y[3]); });
        return L;
    }
    // Network detail exactly as the classic RateRow words it.
    function netDetail(S) {
        return S.netIfaces > 0 && S.netUp === 0 ? qsTr("down")
             : (S.netKind === "wired" ? qsTr("Wired")
                : (S.wifiOn && S.wifiConnected && S.wifiName.length > 0 ? S.wifiName : qsTr("Wired")));
    }
    function netOk(S) {
        return S.netUp > 0 && (S.netKind === "wired" || (S.wifiOn && S.wifiConnected));
    }
    function soundName(S) { return S.playbackSink !== null ? S.sinkLabel(S.playbackSink) : ""; }
    function btNames(S) {
        var ds = S.btDevices || [], names = [];
        for (var i = 0; i < ds.length; i++) {
            if (!ds[i] || !ds[i].connected) continue;
            var n = S.btLabel(ds[i]);
            if (n) names.push(n);
        }
        return names.join(", ");
    }
    // The hottest component temperature that reports.
    function maxTemp(S) { return Math.max(S.cpuTempC, S.gpuTempC, S.memTempC, S.caseTempC, S.tempC); }
    // Battery, the classic readout's voice, short form: "71% · 2 h 10 m" / "71% · charging".
    function batShort(S) {
        if (!S.hasBattery) return qsTr("unavailable");
        var bits = [S.batteryPercent + "%"];
        var t = S.battery ? Number(S.battery.timeToEmpty) : 0;
        if (S.batteryCharging) bits.push(qsTr("charging"));
        else if (t > 0) {
            var m = Math.round(t / 60);
            bits.push(m >= 60 ? qsTr("%1 h %2 m").arg(Math.floor(m / 60)).arg(m % 60) : qsTr("%1 m").arg(m));
        }
        return bits.join(" ");
    }

    // Sys.netText ("145 KB/s", "8.4 MB/s", "—") as KB/s, for the faces that
    // scale a picture by throughput (comet tails, flow speed).
    function netKBps(txt) {
        var m = String(txt || "").match(/([0-9.]+)\s*([KMG]?)B/i);
        if (!m) return 0;
        var v = parseFloat(m[1]), u = m[2].toUpperCase();
        return u === "G" ? v * 1048576 : u === "M" ? v * 1024 : u === "K" ? v : v / 1024;
    }

    // ── calendar math (pure, no network) ────────────────────────────
    function daysInMonth(y, m) { return new Date(y, m + 1, 0).getDate(); }
    function lead(y, m) { return (new Date(y, m, 1).getDay() + 6) % 7; }   // Monday first
    function rows(y, m) { return Math.ceil((kit.lead(y, m) + kit.daysInMonth(y, m)) / 7); }
    function dayOfYear(d) {
        return Math.floor((d - new Date(d.getFullYear(), 0, 0)) / 86400000);
    }
    function isoWeek(d) {
        var t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        var dn = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - dn);
        var y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil(((t - y0) / 86400000 + 1) / 7);
    }
    // 0..1 through the synodic month (0 new, 0.5 full).
    function moonPhase(d) {
        var syn = 29.530588853, ref = Date.UTC(2000, 0, 6, 18, 14);
        var age = ((((d.getTime() - ref) / 86400000) % syn) + syn) % syn;
        return age / syn;
    }
    function moonName(ph) {
        return ph < 0.03 ? qsTr("New moon") : ph < 0.22 ? qsTr("Waxing crescent")
             : ph < 0.28 ? qsTr("First quarter") : ph < 0.47 ? qsTr("Waxing gibbous")
             : ph < 0.53 ? qsTr("Full moon") : ph < 0.72 ? qsTr("Waning gibbous")
             : ph < 0.78 ? qsTr("Last quarter") : ph < 0.97 ? qsTr("Waning crescent")
             : qsTr("New moon");
    }
    readonly property var monthNames: [qsTr("January"), qsTr("February"), qsTr("March"),
        qsTr("April"), qsTr("May"), qsTr("June"), qsTr("July"), qsTr("August"),
        qsTr("September"), qsTr("October"), qsTr("November"), qsTr("December")]
    readonly property var dayNames: [qsTr("Sunday"), qsTr("Monday"), qsTr("Tuesday"),
        qsTr("Wednesday"), qsTr("Thursday"), qsTr("Friday"), qsTr("Saturday")]
    function pad2(n) { return n < 10 ? "0" + n : String(n); }

    // The next reminder as the faces word it: { ts: Date, text, kind } or null.
    function nextReminder() {
        Reminders.items;
        var u = Reminders.upcoming(1);
        if (!u || u.length === 0)
            return null;
        return { ts: new Date(u[0].ts), text: u[0].text || u[0].title || "", kind: u[0].kind || "" };
    }
    // "T-HH:MM" until a Date.
    function tMinus(ts, now) {
        var m = Math.max(0, Math.round((ts - now) / 60000));
        return "T-" + kit.pad2(Math.floor(m / 60)) + ":" + kit.pad2(m % 60);
    }
    // Same-day reminders read as a time, later ones as "Fri 21".
    function when(ts, now) {
        if (Reminders.dayKey(ts) === Reminders.dayKey(now))
            return Qt.formatTime(ts, Prefs.timeFmt);
        return Qt.formatDate(ts, "ddd d");
    }

    // ── weather cache parsing (big / cond / sub, as nyxus-lock-weather writes) ──
    // `big` is "<glyph> 48°" — the number is the run of digits (with sign).
    function wxTemp(big) {
        var m = String(big || "").match(/-?\d+/);
        return m ? parseInt(m[0], 10) : NaN;
    }
    // `sub` is "feels 44° · ↑61° ↓44° · Place".
    function wxHi(sub) { var m = String(sub || "").match(/↑\s*(-?\d+)/); return m ? parseInt(m[1], 10) : NaN; }
    function wxLo(sub) { var m = String(sub || "").match(/↓\s*(-?\d+)/); return m ? parseInt(m[1], 10) : NaN; }
    function wxFeels(sub) { var m = String(sub || "").match(/feels\s*(-?\d+)/i); return m ? parseInt(m[1], 10) : NaN; }
    function wxPlace(sub) {
        var p = String(sub || "").split("·");
        return p.length > 0 ? p[p.length - 1].trim() : "";
    }
    // `cond`: clear partly clouds fog rain snow storm → one of the glyph keys.
    function wxSky(cond) {
        var c = String(cond || "").toLowerCase();
        if (c.indexOf("snow") >= 0) return "snow";
        if (c.indexOf("rain") >= 0 || c.indexOf("storm") >= 0 || c.indexOf("drizzle") >= 0) return "rain";
        if (c.indexOf("cloud") >= 0 || c.indexOf("partly") >= 0 || c.indexOf("fog") >= 0 || c.indexOf("overcast") >= 0) return "cloudy";
        return "clear";
    }
    function wxWord(cond) {
        var c = String(cond || "");
        return c.length ? c.charAt(0).toUpperCase() + c.slice(1) : "";
    }
}
