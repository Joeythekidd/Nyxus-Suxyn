// Nyxus Suxyn — the desktop widgets (redesign build phase, 2026-11-28: ONE stream).
//
// WHAT THIS FILE IS NOW. One layer-shell window on the Bottom layer, at the right edge of the first
// screen, holding `WidgetColumn` — the approved widget stream (.preview-home/shell/FxWidgetColumn.qml,
// renders FxWidgets-magma.png / FxWidgetsAll-magma.png): one column, Theme.wWidget wide, of glass cards
// with nothing behind them, scrolling as one stream with momentum (LAYOUT_GRAMMAR rule 4). This file
// keeps what the six old chips owned and the column cannot: the DATA (clock, vitals, the note file,
// the month, the forecast cache, the player), the SETTINGS KEYS, and the WINDOW. WidgetColumn draws and
// routes input; every number and every action comes from here (`host: root`).
//
// WHAT IT REPLACES. Until 2026-11-28 this file made one PanelWindow PER widget, each dragged anywhere and
// snapped to a 24 px grid, with a collision resolver (WidgetPlace.js), a re-map dance for moved margins,
// two stacked columns and their bottom fence. The stream replaces all of that: a card is moved by
// dragging it up or down the stream, and the order is one settings key.
//
// THE KEYS. Unchanged: `widgets_enabled`, `widget_<slug>` (shown), `widget_note_show_done`,
// `widget_weather_alerts`, `calendar_days_of_note` (read by Holidays). NEW: `widget_order`, the stream
// order as "clock,vitals,sticky,calendar,weather,nowplaying" (absent = that default). KEPT ON DISK AND
// NO LONGER READ HERE: `widget_<slug>_x/_y/_placed` (the old free positions; nothing deletes them, so a
// rollback finds them exactly as they were) and `widget_style*`, `widget_motion` (the themed faces of
// 2026-11-22, which the owner rejected on 2026-11-25; their files under faces/ are untouched).
// `widget_weather_week` (Today face / ten-day face of the weather card) is read again: the card's own
// "10 days" / "Today" link writes it.
//
// RULES CARRIED OVER, unchanged in intent:
//   · BOTTOM layer: windows always cover widgets. Nothing but wallpaper is ever behind a card, which is
//     why the cards have NO floor (LAYOUT_GRAMMAR 1c).
//   · Input is the cards, not the window: the mask is the part of the column the stream covers, so the
//     wallpaper beside the column (outside the window) and below a short stream stays click-through.
//   · No keyboard focus unless you are writing: the window takes keys only while the pointer is on the
//     note or its line has the caret (a vitals click never steals keys from the focused window).
//   · Nothing polls while hidden or locked: every Timer and the 2 s vitals probe are gated on it.
//   · The weather card READS forecast-io.py's cache; it asks the owner for a new copy only when the one it
//     has is older than 30 minutes (Refresh in its menu asks now).
//
// © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "VitalsModel.js" as VitalsModel
import QtQuick
import "ClockWorld.js" as ClockWorld
import "CalendarAgenda.js" as CalendarAgenda
import "WeatherModel.js" as WeatherModel

Scope {
    id: root

    // shell.qml hands the session lock in. Under the lock every poll here stands down (the lock surface
    // covers the desktop; a clock ticking behind it is cost with no picture) and resumes on unlock.
    property bool locked: false

    // ══ which widgets, in what order ═════════════════════════════════════════════════════════════════
    readonly property var defaultOrder: ["clock", "vitals", "sticky", "calendar", "weather", "nowplaying"]
    readonly property string orderKey: SettingsStore.stringValue("widget_order", "")
    readonly property bool orderCustom: root.orderKey !== ""
    readonly property var order: {
        var out = [], parts = root.orderKey.split(",");
        for (var i = 0; i < parts.length; i++) {
            var s = parts[i].trim();
            if (root.defaultOrder.indexOf(s) >= 0 && out.indexOf(s) < 0) out.push(s);
        }
        for (var j = 0; j < root.defaultOrder.length; j++)
            if (out.indexOf(root.defaultOrder[j]) < 0) out.push(root.defaultOrder[j]);
        return out;
    }
    function shown(slug) {
        if (!Prefs.widgetsEnabled || Prefs.arcadeMode || !Prefs.widgetOn(slug)) return false;
        // Now Playing hides itself with nothing to play, and when the bar's media pop owns the track.
        if (slug === "nowplaying") return MediaSource.present && !Prefs.mediaBarPop;
        return true;
    }
    readonly property var shownSlugs: root.order.filter(function (s) { return root.shown(s); })
    readonly property bool live: win.visible && !root.locked
    function on(slug) { return root.live && root.shownSlugs.indexOf(slug) >= 0; }

    function saveOrder(o) { SettingsStore.setValue("widget_order", o.join(",")); }
    function resetOrder() { SettingsStore.clearValues(["widget_order"]); }
    // Hide writes the same `widget_<slug>` switch Settings > Desktop widgets owns, so the two agree.
    function hide(slug) { SettingsStore.setValue("widget_" + slug, false); }
    function openSettings() { Bus.openSettings("widgets"); }
    function openMenu(entries, title) { Menu.openAtPointer(entries, win.screen, title, 0, 0); }

    // A click on a card opens the surface that owns its subject. Each is a real destination.
    function openApp(slug) {
        if (slug === "clock") Bus.toggleClock();
        else if (slug === "vitals") Bus.openHardware();
        else if (slug === "sticky") Bus.openNotes();
        else if (slug === "calendar") Bus.openCalendar();
        else if (slug === "weather") Bus.openWeather();
        else if (slug === "nowplaying") Bus.openMedia();
    }

    // "Copy …" in a card's menu: the value as a person would paste it. "" = no Copy row.
    Process { id: copyProc }
    function copyText(s) {
        if (!s) return;
        // argv, never a shell line; `-n` because wl-copy appends a newline otherwise.
        copyProc.command = ["wl-copy", "-n", "--", String(s)];
        copyProc.running = true;
    }
    function copyFor(slug) {
        if (slug === "clock")
            return root.clockTime + " · " + Qt.formatDate(root.now, "dddd d MMMM yyyy");
        if (slug === "vitals") {
            var bits = [];
            for (var i = 0; i < root.vitRings.length; i++) bits.push(root.vitRings[i].n + " " + Math.round(root.vitRings[i].p * 100) + "%");
            for (var j = 0; j < root.vitMeters.length; j++) bits.push(root.vitMeters[j].label + " " + root.vitMeters[j].val);
            return bits.concat(root.vitCopyExtra).join(" · ");
        }
        if (slug === "sticky") return root.rawText.trim();
        if (slug === "calendar") {
            var line = root.calFocusLine;
            return Qt.formatDate(root.focusDay, "dddd d MMMM yyyy")
                   + (root.calSelDay > 0 && line.indexOf(" · ") > 0 ? " · " + line.slice(line.indexOf(" · ") + 3) : "");
        }
        if (slug === "weather")
            return root.wxHas ? (root.wxPlace !== "" ? root.wxPlace + ": " : "") + root.wxTemp + ", "
                                + root.wxView.text + ", " + root.wxFeels
                                + (root.wxView.hiLo !== "" ? " · " + root.wxView.hiLo : "") : "";
        if (slug === "nowplaying")
            return root.mpTitle + (root.mpSub !== "" ? " — " + root.mpSub : "");
        return "";
    }
    // "Refresh" only where it does something you could not get by waiting a second: the forecast.
    function canRefresh(slug) { return slug === "weather" && !root.noFetch; }
    function refresh(slug) {
        if (slug === "weather" && !root.noFetch && !wxKick.running) {
            root.lastKick = Date.now();
            wxKick.force = true;
            wxKick.running = true;
        }
    }

    // ══ CLOCK ════════════════════════════════════════════════════════════════════════════════════════
    // A minute is the finest thing the card shows, so it ticks on the minute boundary, only while shown.
    property date now: new Date()
    Timer {
        id: minuteTick
        running: root.live
        repeat: true
        triggeredOnStart: true
        interval: 60000
        onTriggered: {
            root.now = new Date();
            minuteTick.interval = 60000 - (Date.now() % 60000) + 250;
        }
    }
    readonly property string clockTime: Qt.formatTime(root.now, Prefs.timeFmt)
    readonly property string clockDate: Qt.formatDate(root.now, "ddd d MMM").toUpperCase()
    // Where you are: the forecast's place (the same one the weather card names).
    readonly property string clockPlace: root.wxHas && root.fx.place ? root.fx.place : ""
    // The next reminder or alarm (the Clock surface owns them).
    readonly property string clockNext: {
        Reminders.items;
        var u = Reminders.upcoming(1);
        if (u.length === 0) return "";
        return (u[0].kind === "alarm" ? qsTr("Alarm") : qsTr("Next")) + "  "
               + Qt.formatTime(new Date(u[0].ts), Prefs.timeFmt) + "  ·  " + (u[0].text || "");
    }

    // ── CLOCK, the fuller card (suxyn-widget-clock) ────────────────────────────────────────────────────
    // The long date, the year line, the zone name, how much of the day has gone, the WORLD CLOCK, and the
    // agenda. The world-clock ZONES are ClockApp's own: clock.json through clock-io.py `times` (offsets
    // only; QML has no timezone database), and the ticking is ClockWorld.js, not a second list.
    readonly property string clockDateLong: Qt.formatDate(root.now, "dddd d MMMM").toUpperCase()
    readonly property string clockZoneName: ClockWorld.localZone(root.now, root.clockLocalAbbr)
    readonly property string clockPlaceLine: root.clockPlace + (root.clockPlace !== "" && root.wxSun !== "" ? "  ·  " : "") + root.wxSun
    readonly property string clockYearLine: {
        var y = ClockWorld.yearInfo(root.now);
        return qsTr("Week %1  ·  Day %2  ·  %3 days left").arg(y.week).arg(y.doy).arg(y.left);
    }
    readonly property real clockDayFrac: ClockWorld.dayFrac(root.now)
    property var clockZoneBase: []        // [{zone, city, utc, abbr}] from clock-io.py
    property string clockLocalAbbr: ""
    readonly property var clockWords: ({
        today: qsTr("Today"), tomorrow: qsTr("Tomorrow"), yesterday: qsTr("Yesterday"), same: qsTr("Same time"),
        inn: qsTr("in"), min: qsTr("min"), hr: qsTr("h"), day: qsTr("day"), days: qsTr("days"),
        timer: qsTr("Timer"), alarm: qsTr("Alarm"), reminder: qsTr("Reminder"),
        weekdays: [qsTr("Sun"), qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat")] })
    readonly property var clockZoneRows: ClockWorld.zoneRows(root.clockZoneBase, root.now.getTime(), -root.now.getTimezoneOffset(),
                                                            Prefs.timeFmt, root.clockWords)
    readonly property var clockZones: root.clockZoneRows.slice(0, 5)
    readonly property int clockZonesMore: Math.max(0, root.clockZoneRows.length - 5)
    // The numeral, its seconds and AM/PM come from ONE one-second tick that runs only while the card is shown, so
    // the digits and the seconds always agree; timers count off the same tick.
    property double clockTickMs: Date.now()
    Timer {
        running: root.on("clock")
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: root.clockTickMs = Date.now()
    }
    readonly property string clockBare: Prefs.timeBare(new Date(root.clockTickMs))
    readonly property string clockAp: Prefs.clock24h ? "" : Qt.formatTime(new Date(root.clockTickMs), "AP")
    readonly property string clockSeconds: Qt.formatTime(new Date(root.clockTickMs), "ss")
    readonly property var clockAgenda: {
        Reminders.items;
        return ClockWorld.agenda(Reminders.timerList(), Reminders.upcoming(3), root.clockTickMs, Prefs.timeFmt, root.clockWords, 3);
    }
    readonly property var clockRinging: Reminders.ringing
    function clockSnooze() { Reminders.snoozeRinging(5); }
    function clockDismiss() { Reminders.dismissRinging(); }
    Process {
        id: zoneProc
        command: ["python3", Quickshell.shellPath("clock-io.py"), "times"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    root.clockZoneBase = j.times || [];
                    root.clockLocalAbbr = j.local_abbr || "";
                }
                catch (e) { /* keep what is on show */ }
            }
        }
    }
    // once when the card appears, then every 10 minutes (a DST change), and when the Clock window closes
    // (its zone list may have changed)
    Timer {
        running: root.on("clock")
        interval: 600000; repeat: true; triggeredOnStart: true
        onTriggered: { zoneProc.running = false; zoneProc.running = true; }
    }
    Connections {
        target: Bus
        function onClockAppOpenChanged() { if (!Bus.clockAppOpen && root.on("clock")) { zoneProc.running = false; zoneProc.running = true; } }
    }

    // ══ VITALS — the two rings, MACHINE (Start's meters moved here, rule 5), the CPU trace ═══════════
    // The 2 s graphics/fan pass runs only while this card is on screen (and not under the lock).
    Binding {
        target: Sys
        property: "vitalsActive"
        value: true
        when: root.on("vitals")
    }
    readonly property var vitRings: {
        var r = [{ n: qsTr("CPU"), p: Sys.cpuPercent / 100, t: Sys.cpuTempC > 0 ? Sys.cpuTempC + "°C" : "" }];
        if (Sys.hasGpu) r.push({ n: qsTr("GPU"), p: Sys.gpuPercent / 100, t: Sys.gpuTempC > 0 ? Sys.gpuTempC + "°C" : "" });
        else r.push({ n: qsTr("RAM"), p: Sys.memPercent / 100, t: Sys.memTempC > 0 ? Sys.memTempC + "°C" : "" });
        return r;
    }
    // Every row is gated on what the machine has: no empty rows (LAYOUT_GRAMMAR 9c).
    readonly property var vitMeters: {
        var m = [];
        if (Sys.hasGpu) m.push({ label: qsTr("RAM"), val: Sys.memText || (Sys.memPercent + "%"), v: Sys.memPercent / 100 });
        if (Sys.hasNet) m.push({ label: qsTr("NET"), val: Sys.netText, v: Sys.netPercent / 100 });
        if (Sys.cpuFanRpm > 0) m.push({ label: qsTr("CPU fan"), val: Sys.cpuFanRpm + " rpm", v: Sys.fanBar(Sys.cpuFanRpm) });
        if (Sys.gpuFanRpm > 0) m.push({ label: qsTr("GPU fan"), val: Sys.gpuFanRpm + " rpm", v: Sys.fanBar(Sys.gpuFanRpm) });
        if (Sys.hasBattery) m.push({ label: Sys.batteryChargingNow ? qsTr("CHG") : qsTr("BAT"), val: Sys.batteryPercent + "%", v: Sys.batteryPercent / 100 });
        if (Sys.cpuTempC > 0) m.push({ label: qsTr("CPU temp"), val: Sys.cpuTempC + "°C", v: Sys.cpuTempC / 100 });
        if (Sys.gpuTempC > 0) m.push({ label: qsTr("GPU temp"), val: Sys.gpuTempC + "°C", v: Sys.gpuTempC / 100 });
        if (Sys.memTempC > 0) m.push({ label: qsTr("RAM temp"), val: Sys.memTempC + "°C", v: Sys.memTempC / 100 });
        if (Sys.caseTempC > 0) m.push({ label: qsTr("Case"), val: Sys.caseTempC + "°C", v: Sys.caseTempC / 100 });
        return m;
    }
    // Sys keeps one CPU sample per vitals tick (2 s while this card is shown): the last 31 are 60 s.
    readonly property var vitTrace: {
        var h = Sys.histCpu || [], s = h.slice(Math.max(0, h.length - 31)), out = [];
        for (var i = 0; i < s.length; i++) out.push(Number(s[i]) / 100);
        return out;
    }
    readonly property string vitTraceLabel: qsTr("CPU - last 60 s")

    // ══ VITALS, ENRICHED (suxyn-widget-vitals, 2026-11-29) — ONE CONTIGUOUS BLOCK ═══════════════════════
    // What the card draws beyond the rings and meters above: live graphs (CPU+GPU with the cores, memory+swap,
    // network down/up, disk read/write, temperature, battery), the top consumers, the machine rows and the small
    // facts. VitalsModel.js turns them into `vitView`; WidgetColumn's vitals face only draws it.
    //  · From Sys, as before: the 2 s history (Sys.histCpu/Mem/Temp/Net) and every reading. No second CPU/RAM sampler.
    //  · From sysmon-io.py (the Hardware app's own backend), one `snapshot` every 8 s while this card is on screen and (3 s -> 8 s, lead 2026-11-29: it shells out to nvidia-smi and the MSI runs hot)
    //    not locked: what Sys does not keep - processes, per-core, disk and network throughput, GPU, swap, load.
    //    It keeps its OWN baseline file (a private XDG_RUNTIME_DIR), so it never skews the Hardware app's deltas.
    //  · Ported from the Alienware widgets (Joseph approved): the state light (inBand), the near/at-limit bands, the
    //    battery history and readout, the Wired / Wi-Fi name, the Sound and Bluetooth rows.
    // History is in memory only (72 s); it does not survive a restart (a persistent history would need a background
    // sampler, which is the owner's decision).
    property var vsSnap: null
    property var vsHist: ({})
    property var vsBat: []
    Connections {
        target: Sys
        function onBatteryPercentChanged() {
            if (!Sys.hasBattery) return;
            var next = root.vsBat.slice();
            next.push(Sys.batteryPercent);
            if (next.length > 36) next.splice(0, next.length - 36);
            root.vsBat = next;
        }
    }
    Process {
        id: vsProc
        command: ["python3", (Quickshell.env("HOME") || "") + "/.config/quickshell/sysmon-io.py", "snapshot", "12"]
        environment: ({ "XDG_RUNTIME_DIR": (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/vitals-card" })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j || j.ok === false) return;
                    root.vsHist = VitalsModel.ingest(root.vsHist, j);
                    root.vsSnap = j;
                } catch (e) { console.warn("[Widgets] vitals snapshot parse failed: " + e); }
            }
        }
    }
    Timer {
        interval: 8000
        repeat: true
        running: root.on("vitals")
        triggeredOnStart: true
        onTriggered: if (!vsProc.running) vsProc.running = true
    }
    readonly property string vsBatText: {
        if (!Sys.hasBattery) return "";
        var bits = [qsTr("%1% remaining").arg(Sys.batteryPercent)];
        if (Sys.batteryCharging && Sys.batteryStatusWord.length) bits.push(Sys.batteryStatusWord);
        var t = Sys.battery ? Number(Sys.battery.timeToEmpty) : 0;
        if (!Sys.batteryCharging && t > 0) {
            var m = Math.round(t / 60);
            bits.push(m >= 60 ? qsTr("%1 h %2 m").arg(Math.floor(m / 60)).arg(m % 60) : qsTr("%1 m").arg(m));
        }
        return bits.join(" · ");
    }
    readonly property string vsBtText: {
        var ds = Sys.btDevices || [], names = [];
        for (var i = 0; i < ds.length; i++) {
            if (!ds[i] || !ds[i].connected) continue;
            var n = Sys.btLabel(ds[i]);
            if (n) names.push(n);
        }
        return names.join(", ");
    }
    readonly property var vsSys: ({
        cpuHist: Sys.histCpu, memHist: Sys.histMem, tempHist: Sys.histTemp, netHist: Sys.histNet,
        cpuPercent: Sys.cpuPercent, memPercent: Sys.memPercent, memText: Sys.memText,
        diskPercent: Sys.diskPercent, diskText: Sys.diskText, uptimeText: Sys.uptimeText,
        hasNet: Sys.hasNet, netText: Sys.netText,
        linkDetail: Sys.netIfaces > 0 && Sys.netUp === 0 ? qsTr("down")
                    : (Sys.netKind === "wired" ? qsTr("Wired") : (Sys.wifiOn && Sys.wifiName.length > 0 ? Sys.wifiName : qsTr("Wired"))),
        hasTemp: Sys.hasTemp, tempC: Sys.tempC, hasGpu: Sys.hasGpu, gpuPercent: Sys.gpuPercent,
        cpuTempC: Sys.cpuTempC, gpuTempC: Sys.gpuTempC, memTempC: Sys.memTempC, caseTempC: Sys.caseTempC,
        cpuFanRpm: Sys.cpuFanRpm, gpuFanRpm: Sys.gpuFanRpm,
        cpuFanBar: Sys.fanBar(Sys.cpuFanRpm), gpuFanBar: Sys.fanBar(Sys.gpuFanRpm),
        cpuFanBand: Sys.fanLimit(Sys.cpuFanRpm) ? 2 : (Sys.fanNear(Sys.cpuFanRpm) ? 1 : 0),
        gpuFanBand: Sys.fanLimit(Sys.gpuFanRpm) ? 2 : (Sys.fanNear(Sys.gpuFanRpm) ? 1 : 0),
        hasBattery: Sys.hasBattery, batteryPercent: Sys.batteryPercent, batteryCharging: Sys.batteryCharging,
        batteryText: root.vsBatText, histBat: root.vsBat,
        soundText: Sys.playbackSink !== null ? Sys.sinkLabel(Sys.playbackSink) : "", soundMuted: Sys.muted,
        btText: root.vsBtText
    })
    readonly property var vitView: VitalsModel.build({ snap: root.vsSnap, hist: root.vsHist, sys: root.vsSys })
    readonly property var vitCopyExtra: VitalsModel.copyExtra(root.vitView)
    // ══ end of the enriched VITALS block ════════════════════════════════════════════════════════════════

    // ══ STICKY — one line of the file is one note ════════════════════════════════════════════════════
    // The file is plain text and stays editable in any editor:
    //     - [ ] Order thermal paste @2026-12-02 !pin
    //     - [x] Re-seat the GPU fan cable
    //     - A line with no box is a plain note
    // Anything already in the file that is not in this shape is kept, as plain rows. Nothing is dropped.
    property var items: []
    property string rawText: ""
    readonly property bool showDone: SettingsStore.boolValue("widget_note_show_done", true)
    function iso(d) {
        function p(n) { return (n < 10 ? "0" : "") + n; }
        return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate());
    }
    function fromIso(s) { var p = s.split("-"); return new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10)); }
    function parse(t) {
        var out = [], lines = (t || "").split("\n");
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i].replace(/\s+$/, "");
            if (ln.trim() === "") continue;
            var it = { text: "", done: false, due: "", pin: false, task: false };
            var m = ln.match(/^\s*[-*]\s*\[( |x|X)\]\s*(.*)$/);
            if (m) { it.task = true; it.done = m[1] !== " "; ln = m[2]; }
            else { var b = ln.match(/^\s*[-*]\s+(.*)$/); if (b) ln = b[1]; }
            var d = ln.match(/(?:^|\s)@(\d{4}-\d{2}-\d{2})(?=\s|$)/);
            if (d) { it.due = d[1]; ln = ln.replace(d[0], " "); }
            if (/(?:^|\s)!pin(?=\s|$)/.test(ln)) { it.pin = true; ln = ln.replace(/(?:^|\s)!pin(?=\s|$)/, " "); }
            it.text = ln.replace(/\s+/g, " ").trim();
            if (it.text !== "") out.push(it);
        }
        return out;
    }
    function serialize(list) {
        var s = "";
        for (var i = 0; i < list.length; i++) {
            var it = list[i];
            s += "- " + (it.task ? (it.done ? "[x] " : "[ ] ") : "") + it.text
               + (it.due ? " @" + it.due : "") + (it.pin ? " !pin" : "") + "\n";
        }
        return s;
    }
    function load(t) { root.items = root.parse(t); root.rawText = t; }
    function commit(list) { root.items = list; root.rawText = root.serialize(list); stickySave.restart(); }
    // Quick add. "Call the vet @fri !" -> due next Friday, pinned.
    //   @today  @tomorrow  @mon..@sun  @12/4  @2026-12-04      ! or !pin
    function addLine(s) {
        var t = (s || "").trim();
        if (t === "") return;
        var it = { text: "", done: false, due: "", pin: false, task: true };
        var words = t.split(/\s+/), keep = [];
        var names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
        var now = new Date();
        for (var i = 0; i < words.length; i++) {
            var w = words[i], lw = w.toLowerCase();
            if (lw === "!" || lw === "!pin") { it.pin = true; continue; }
            if (lw.charAt(0) === "@" && lw.length > 1) {
                var k = lw.slice(1), dt = null, md = k.match(/^(\d{1,2})\/(\d{1,2})(?:\/(\d{4}))?$/);
                if (k === "today") dt = now;
                else if (k === "tomorrow" || k === "tmrw") dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
                else if (names.indexOf(k.slice(0, 3)) >= 0) {
                    var add = (names.indexOf(k.slice(0, 3)) - now.getDay() + 7) % 7;
                    dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() + (add === 0 ? 7 : add));
                } else if (/^\d{4}-\d{2}-\d{2}$/.test(k)) dt = root.fromIso(k);
                else if (md) {
                    dt = new Date(md[3] ? parseInt(md[3], 10) : now.getFullYear(), parseInt(md[1], 10) - 1, parseInt(md[2], 10));
                    if (!md[3] && dt.getTime() < new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime())
                        dt.setFullYear(dt.getFullYear() + 1);
                }
                if (dt) { it.due = root.iso(dt); continue; }
            }
            keep.push(w);
        }
        it.text = keep.join(" ");
        if (it.text === "") return;
        var list = root.items.slice();
        list.push(it);
        root.commit(list);
    }
    function patch(i, f) {
        if (i < 0 || i >= root.items.length) return;
        var list = root.items.slice();
        var it = { text: list[i].text, done: list[i].done, due: list[i].due, pin: list[i].pin, task: list[i].task };
        f(it);
        list[i] = it;
        root.commit(list);
    }
    // none -> today -> tomorrow -> a week out -> none
    function cycleDue(i) {
        var n = new Date(), t0 = root.iso(n);
        var t1 = root.iso(new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1));
        var t7 = root.iso(new Date(n.getFullYear(), n.getMonth(), n.getDate() + 7));
        root.patch(i, function (it) { it.due = it.due === "" ? t0 : it.due === t0 ? t1 : it.due === t1 ? t7 : ""; });
    }
    // what the column calls
    function noteAdd(t) { root.addLine(t); }
    function noteToggle(i) { root.patch(i, function (it) { it.task = true; it.done = !it.done; }); }
    function notePin(i) { root.patch(i, function (it) { it.pin = !it.pin; }); }
    function noteDue(i) { root.cycleDue(i); }
    function noteRemove(i) {
        if (i < 0 || i >= root.items.length) return;
        var list = root.items.slice();
        list.splice(i, 1);
        root.commit(list);
    }
    function noteClearDone() {
        var list = [];
        for (var i = 0; i < root.items.length; i++) if (!root.items[i].done) list.push(root.items[i]);
        root.commit(list);
    }
    function daysTo(due) {
        var n = new Date();
        var t0 = new Date(n.getFullYear(), n.getMonth(), n.getDate()).getTime();
        return Math.round((root.fromIso(due).getTime() - t0) / 86400000);
    }
    function dueLabel(due) {
        var days = root.daysTo(due);
        if (days < 0) return qsTr("Late");
        if (days === 0) return qsTr("Today");
        if (days === 1) return qsTr("Tomorrow");
        if (days < 7) return Qt.formatDate(root.fromIso(due), "ddd");
        return Qt.formatDate(root.fromIso(due), "MMM d");
    }
    // Row order on the card: pinned, then open (dated first, soonest first), then done.
    // The FILE keeps the order things were written in; `idx` is the row's place in the file.
    readonly property var noteItems: {
        root.now;   // re-label "Today" / "Tomorrow" when the day turns
        var idx = [], its = root.items;
        for (var i = 0; i < its.length; i++) if (root.showDone || !its[i].done) idx.push(i);
        function rank(it) { return it.done ? 2 : (it.pin ? 0 : 1); }
        idx.sort(function (a, b) {
            var ra = rank(its[a]), rb = rank(its[b]);
            if (ra !== rb) return ra - rb;
            var da = its[a].due || "9999", db = its[b].due || "9999";
            if (da !== db) return da < db ? -1 : 1;
            return a - b;
        });
        var out = [];
        for (var k = 0; k < idx.length; k++) {
            var it = its[idx[k]];
            out.push({ idx: idx[k], text: it.text, done: it.done, task: it.task, pin: it.pin,
                       due: it.due !== "" ? root.dueLabel(it.due) : "", dueHot: it.due !== "" && root.daysTo(it.due) <= 0 });
        }
        return out;
    }
    readonly property int noteOpenCount: {
        var n = 0;
        for (var i = 0; i < root.items.length; i++) if (!root.items[i].done) n++;
        return n;
    }
    readonly property int noteDoneCount: root.items.length - root.noteOpenCount
    // For the calendar card: notes due on a day.
    function dueCount(y, m, d) {
        var key = root.iso(new Date(y, m, d)), n = 0;
        for (var i = 0; i < root.items.length; i++)
            if (!root.items[i].done && root.items[i].due === key) n++;
        return n;
    }

    FileView {
        id: stickyFile
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky.txt"
        blockLoading: false
        watchChanges: true
        printErrors: false   // first run: no sticky.txt yet
        onFileChanged: stickyFile.reload()
        onLoaded: root.hydrateNote()
    }
    // Disk -> card. Never while the line has the caret (a reload must not eat a keystroke), and it never
    // marks the note "saved": only a real write does that.
    function hydrateNote() {
        if (column.editing) return;
        var t = stickyFile.text() || "";
        if (root.rawText !== t) root.load(t);
    }
    // A Bottom-layer surface may never get focus back to lose, so the note saves itself one quiet second
    // after any change, and says when it last wrote.
    property string noteSavedAt: ""
    Timer {
        id: stickySave
        interval: 1000
        onTriggered: {
            stickyFile.setText(root.rawText);
            root.noteSavedAt = Qt.formatTime(new Date(), Prefs.timeFmt);
        }
    }
    // Scripting door for the column itself (looks only; `scroll` moves the view exactly as the wheel
    // does and changes nothing that is saved).
    IpcHandler {
        target: "widgets"
        function state(): string {
            return JSON.stringify({ shown: column.shownNow(), y: Math.round(column.contentY),
                contentH: Math.round(column.contentHeight), viewH: Math.round(column.height),
                dimmed: column.dimmed, editing: column.editing, dragging: column.dragSlug });
        }
        function scroll(y: int): string {
            var hi = Math.max(-Theme.s6, column.contentHeight - column.height + Theme.s6);
            column.contentY = Math.max(-Theme.s6, Math.min(hi, y));
            return String(Math.round(column.contentY));
        }
        function menuRows(slug: string): string {
            var m = column.menuFor(slug), out = [];
            for (var i = 0; i < m.length; i++) out.push(m[i].separator ? "-" : String(m[i].label) + (m[i].enabled === false ? " (DISABLED)" : ""));
            return JSON.stringify(out);
        }
    }

    IpcHandler {
        target: "sticky"
        function focusNote(): string {
            if (column.noteField) column.noteField.forceActiveFocus();
            return column.editing ? "focused" : "miss";
        }
        function peek(): string { return root.rawText; }
        // Harness door: adds one row exactly as typing it and pressing Enter would, and ticks one.
        function enter(s: string): string { root.addLine(s); return root.rawText; }
        function toggle(i: int): string { if (i >= 0 && i < root.items.length) root.noteToggle(i); return root.rawText; }
    }

    // ══ CALENDAR — this month, today, the day marks; first tap on a day says what it is, second opens ═
    property int selYear: -1
    property int selMonth: -1
    property int selDay: -1
    readonly property int calYear: root.now.getFullYear()
    readonly property int calMonth: root.now.getMonth()
    readonly property int calToday: root.now.getDate()
    readonly property int calSelDay: (root.selYear === root.calYear && root.selMonth === root.calMonth) ? root.selDay : -1
    readonly property string calTitle: Qt.formatDate(new Date(root.calYear, root.calMonth, 1), "MMMM yyyy")
    function calDayTapped(y, m, d) {
        if (root.selDay > 0 && root.selYear === y && root.selMonth === m && root.selDay === d) { Bus.openCalendar(); return; }
        if (y === root.calYear && m === root.calMonth && d === root.calToday) {
            if (root.selDay <= 0) Bus.openCalendar();
            root.selDay = -1;
            return;
        }
        root.selYear = y; root.selMonth = m; root.selDay = d;
    }
    function calBackToToday() { root.selDay = -1; }
    readonly property date focusDay: root.calSelDay > 0 ? new Date(root.selYear, root.selMonth, root.selDay) : root.now
    readonly property string calFocusLine: {
        Reminders.items;
        var d = root.focusDay;
        var marks = Holidays.forDay(d.getFullYear(), d.getMonth(), d.getDate());
        var parts = [];
        for (var i = 0; i < marks.length; i++)
            parts.push(marks[i].note !== "" ? marks[i].name + " (" + marks[i].note + ")" : marks[i].name);
        if (root.calSelDay <= 0)
            return parts.length > 0 ? qsTr("Today") + " · " + parts.join(" · ") : "";
        var rc = Reminders.countForDay(d.getFullYear(), d.getMonth(), d.getDate());
        if (rc > 0) parts.push(rc === 1 ? qsTr("1 reminder") : qsTr("%1 reminders").arg(rc));
        var nc = root.dueCount(d.getFullYear(), d.getMonth(), d.getDate());
        if (nc > 0) parts.push(nc === 1 ? qsTr("1 note due") : qsTr("%1 notes due").arg(nc));
        return Qt.formatDate(d, "ddd d MMM") + " · " + (parts.length > 0 ? parts.join(" · ") : qsTr("Nothing marked"));
    }
    // The day marks for this month: { "26": { rem, hol, dst, obs, note } }, days with nothing are absent.
    readonly property var calMarks: {
        Reminders.items;
        root.items;
        var out = {}, y = root.calYear, m = root.calMonth, n = new Date(y, m + 1, 0).getDate();
        for (var d = 1; d <= n; d++) {
            var hs = Holidays.forDay(y, m, d), hol = false, dst = false, obs = false;
            for (var i = 0; i < hs.length; i++) {
                var k = hs[i].kind;
                if (k === "federal" || k === "season") hol = true;
                else if (k === "dst") dst = true;
                else if (k === "observance" || k === "observed") obs = true;
            }
            var rem = Reminders.countForDay(y, m, d), note = root.dueCount(y, m, d);
            if (hol || dst || obs || rem > 0 || note > 0) out[String(d)] = { rem: rem, hol: hol, dst: dst, obs: obs, note: note };
        }
        return out;
    }

    // ── CALENDAR, the fuller card (suxyn-widget-calendar) ──────────────────────────────────────────────
    // The day's schedule, what is coming up, the category dots and the month's categories. The EVENTS are
    // CalendarApp's own: calendar-io.py `range` (agenda.json, recurrence expanded, 7 categories), the one call
    // the app makes; no second store. Reminders, notes with a due day (the Sticky's `@date`) and the days of
    // note (Holidays: holidays, observances, clock changes) are merged by CalendarAgenda.js. The tap-a-day
    // state above (calSelDay, calFocusLine, calMarks) is unchanged and picks the day the schedule shows.
    property var calEvents: []
    readonly property var calWords: ({
        today: qsTr("Today"), tomorrow: qsTr("Tomorrow"), inn: qsTr("in"), min: qsTr("min"), hr: qsTr("h"),
        day: qsTr("day"), days: qsTr("days"), now: qsTr("Now"),
        weekdays: [qsTr("Sun"), qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat")],
        months: [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"),
                 qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")] })
    function calRefresh() {
        var t = root.now, a = new Date(t.getFullYear(), t.getMonth(), 1), b = new Date(t.getFullYear(), t.getMonth(), t.getDate() + 46);
        calProc.command = ["python3", Quickshell.shellPath("calendar-io.py"), "range", root.iso(a), root.iso(b)];
        calProc.running = false;
        calProc.running = true;
    }
    Process {
        id: calProc
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.calEvents = JSON.parse(String(this.text)).events || []; }
                catch (e) { /* keep what is on show */ }
            }
        }
    }
    // when the card appears, every 5 minutes, when the Calendar window closes, and when agenda.json changes
    Timer {
        running: root.on("calendar")
        interval: 300000; repeat: true; triggeredOnStart: true
        onTriggered: root.calRefresh()
    }
    Connections {
        target: Bus
        function onCalendarOpenChanged() { if (!Bus.calendarOpen && root.on("calendar")) root.calRefresh(); }
    }
    FileView {
        path: Quickshell.env("HOME") + "/.config/nyxus/agenda.json"
        watchChanges: true
        printErrors: false
        onFileChanged: if (root.on("calendar")) root.calRefresh()
    }
    // Reminders for the days on show, one entry per day they fall on (a repeating one has a time on each).
    function calRemRows(focus) {
        Reminders.items;
        var out = [], t = root.now;
        for (var k = -1; k <= 46; k++) {
            var d = k < 0 ? focus : new Date(t.getFullYear(), t.getMonth(), t.getDate() + k);
            var list = Reminders.forDay(d.getFullYear(), d.getMonth(), d.getDate());
            for (var i = 0; i < list.length; i++) {
                var o = new Date(list[i].ts);
                out.push({ id: list[i].id, text: list[i].text, kind: list[i].kind, done: list[i].done, recur: list[i].recur, ref: list[i].ref,
                           ts: new Date(d.getFullYear(), d.getMonth(), d.getDate(), o.getHours(), o.getMinutes()).getTime() });
            }
        }
        return out;
    }
    // Days of note for the picked day and the next fortnight or so (Holidays reaches into next year).
    function calNoteRows(focus) {
        var out = [], seen = {}, t = root.now;
        var a = Holidays.forDay(focus.getFullYear(), focus.getMonth(), focus.getDate()), i;
        for (i = 0; i < a.length; i++)
            out.push({ iso: root.iso(focus), name: a[i].name, note: a[i].note, kind: a[i].kind });
        var u = Holidays.upcoming(new Date(t.getFullYear(), t.getMonth(), t.getDate()), 14);
        for (i = 0; i < u.length; i++) {
            var iso = root.iso(new Date(u[i].y, u[i].m, u[i].d));
            if (iso === root.iso(focus) && a.length > 0) continue;
            out.push({ iso: iso, name: u[i].name, note: u[i].note, kind: u[i].kind });
        }
        return out;
    }
    // Sticky lines with a due day: the same `due` the calendar's day marks count (dueCount).
    function calDueRows() {
        var out = [];
        for (var i = 0; i < root.items.length; i++)
            if (!root.items[i].done && root.items[i].due !== "") out.push({ iso: root.items[i].due, text: root.items[i].text });
        return out;
    }
    readonly property var calAgenda: {
        if (!root.on("calendar")) return null;
        Reminders.items;
        root.items;
        return CalendarAgenda.build({
            events: root.calEvents, rems: root.calRemRows(root.focusDay), notes: root.calNoteRows(root.focusDay), dues: root.calDueRows(),
            nowMs: root.now.getTime(), focusIso: root.calSelDay > 0 ? root.iso(root.focusDay) : "",
            fmt: Prefs.timeFmt, w: root.calWords, dayMax: 5, upLimit: 3 });
    }

    // ══ WEATHER — a view of forecast-io.py's cache, never a fetcher of its own ═══════════════════════
    property var fx: null
    property real lastKick: 0
    readonly property bool alertsOn: SettingsStore.boolValue("widget_weather_alerts", true)
    // Test switch: never start the fetcher (off-screen harness, offline tests).
    readonly property bool noFetch: Quickshell.env("NYXUS_FORECAST_NOFETCH") === "1"
    // (read off the view, so the card never sees "has data" before the view that holds it)
    readonly property bool wxHas: root.wxView.has === true
    // What the card draws is ONE view-model, built by WeatherModel.js from the cache (so the logic can run with
    // no window). `wxCityKey` is the city on show ("" = the place
    // the Weather app has active); `wxDaySel` is the day picked in the strip (-1 = right now). Both are
    // this session's own: choosing a city here never changes the Weather app's active place.
    property string wxCityKey: ""
    property int wxDaySel: -1
    readonly property var wxView: WeatherModel.build(root.fx, {
        now: root.now, city: root.wxCityKey, day: root.wxDaySel, alerts: root.alertsOn,
        h24: Prefs.timeFmt.indexOf("AP") < 0,
        time: function (d) { return Qt.formatTime(d, Prefs.timeFmt); },
        dow: function (i) { return Qt.locale().dayName(i, Locale.ShortFormat); },
        mon: function (i) { return Qt.locale().monthName(i, Locale.ShortFormat); },
        tr: function (t) { return qsTr(t); } })
    function wxPick(key) { root.wxDaySel = -1; root.wxCityKey = key; }
    function wxPickDay(i) { root.wxDaySel = root.wxDaySel === i ? -1 : i; }
    // Today / ten days, remembered, as on the approved card (`widget_weather_week`). Going back to Today
    // clears the picked day, since the details then describe right now.
    readonly property bool wxWeek: SettingsStore.boolValue("widget_weather_week", false)
    function wxToggleWeek() { root.wxDaySel = -1; SettingsStore.setValue("widget_weather_week", !root.wxWeek); }
    readonly property string wxNote: !!root.fx && root.fx.empty === true ? qsTr("Pick a place in Weather.") : qsTr("Waiting for weather.")
    readonly property string wxPlace: root.wxHas ? root.wxView.place : ""
    readonly property string wxTemp: root.wxHas ? root.wxView.temp : ""
    // The sky in words and the temperature with its unit, as the approved card writes it ("Overcast · 36°F").
    readonly property string wxCond: root.wxHas ? root.wxView.cond : ""
    readonly property string wxFeels: root.wxHas ? root.wxView.feels : ""
    readonly property string wxIcon: root.wxHas ? root.wxView.icon : "weather-overcast-symbolic"
    function hhmm(mins) {
        if (mins < 0) return "—";
        var d = new Date();
        d.setHours(Math.floor(mins / 60), mins % 60, 0, 0);
        return Qt.formatTime(d, Prefs.timeFmt);
    }
    // The next turn of the light: sunrise before it, sunset after it, tomorrow's sunrise after dark.
    readonly property string wxSun: root.wxHas ? root.wxView.sun : ""
    // The first official alert still in force for the city on show, most serious first. A warning is the
    // one place a card may use the danger colour; a watch or advisory is gold; a statement stays quiet.
    readonly property var wxAlert: {
        if (!root.wxHas || !root.wxView.alert) return null;
        var a = root.wxView.alert;
        var tone = a.level === "warning" ? Theme.danger : (a.level === "watch" || a.level === "advisory") ? Theme.goldGlow : Theme.textMuted;
        return { event: a.event, until: a.until, tone: tone, more: a.more, note: a.note };
    }
    FileView {
        id: wxFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
        blockLoading: false
        watchChanges: true
        printErrors: false           // first run: no cache yet
        onFileChanged: wxFile.reload()
        onLoaded: {
            try { root.fx = JSON.parse(wxFile.text()); }
            catch (e) { /* half-written or foreign file: keep what is on show */ }
        }
    }
    Process {
        id: wxKick
        property bool force: false
        command: ["python3", Quickshell.shellPath("forecast-io.py"), "update"]
                 .concat(wxKick.force ? [] : ["--if-stale", "30"])
                 .concat(root.alertsOn ? [] : ["--no-alerts"])
        onExited: { wxKick.force = false; wxFile.reload(); }
    }
    // The places saved in Weather changed (a city added, removed, or another made active): ask the fetcher,
    // which rebuilds the cache when the places differ from the ones it wrote and otherwise leaves it be.
    FileView {
        id: wxPlaces
        path: Quickshell.env("HOME") + "/.config/nyxus/weather.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: if (root.on("weather")) wxPlacesKick.restart()
    }
    Timer {
        id: wxPlacesKick
        interval: 4000
        onTriggered: if (!root.noFetch && !wxKick.running) wxKick.running = true
    }
    // Nothing to show yet (first start, no network): look again every 5 s; stops with the first data.
    Timer {
        running: root.on("weather") && !root.wxHas
        interval: 5000; repeat: true
        onTriggered: wxFile.reload()
    }
    // Once a minute while shown: is the cache stale enough to ask its owner for a new copy?
    Timer {
        running: root.on("weather") || root.on("clock")
        interval: 60000; repeat: true
        triggeredOnStart: true
        onTriggered: {
            wxFile.reload();
            if (root.noFetch || wxKick.running) return;
            var now = Date.now();
            var age = root.fx && root.fx.at ? now / 1000 - root.fx.at : 1e9;
            if (age > 1800 && now - root.lastKick > 600000) {
                root.lastKick = now;
                wxKick.running = true;
            }
        }
    }

    // ══ NOW PLAYING — MediaSource is the one MPRIS view ══════════════════════════════════════════════
    property int mpTick: 0
    Timer {
        running: root.on("nowplaying") && MediaSource.playing
        interval: 1000; repeat: true
        onTriggered: root.mpTick++
    }
    function fmt(sec) {
        if (!(sec >= 0)) return "";
        var s = Math.floor(sec), m = Math.floor(s / 60), h = Math.floor(m / 60);
        function p(n) { return (n < 10 ? "0" : "") + n; }
        return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
    }
    readonly property string mpTitle: MediaSource.displayTitle.length > 0 ? MediaSource.displayTitle : qsTr("Nothing playing")
    readonly property string mpSub: MediaSource.displaySubtitle || ""
    readonly property string mpSource: MediaSource.sourceLabel || ""
    readonly property bool mpPlaying: MediaSource.playing
    readonly property real mpPos: { root.mpTick; return MediaSource.positionSec(); }
    readonly property real mpFrac: MediaSource.lengthSec > 0 ? Math.max(0, Math.min(1, root.mpPos / MediaSource.lengthSec)) : -1
    readonly property string mpTimes: MediaSource.lengthSec > 0 ? root.fmt(root.mpPos) + " / " + root.fmt(MediaSource.lengthSec) : ""
    readonly property bool mpCanSeek: MediaSource.canSeek
    readonly property bool mpCanPrev: MediaSource.canGoPrevious
    readonly property bool mpCanNext: MediaSource.canGoNext
    readonly property bool mpCanToggle: MediaSource.canTogglePlaying
    function mpPrev() { MediaSource.previous(); }
    function mpNext() { MediaSource.next(); }
    function mpToggle() { MediaSource.togglePlaying(); }
    function mpSeek(f) { MediaSource.seekFraction(f); root.mpTick++; }

    // ══ NOW PLAYING ENRICHMENT (suxyn-widget-nowplaying, 2026-11-29) — host keys for the card's new face ═══
    // READ-ONLY views of MediaSource plus one read-only status query; nothing here starts or routes playback
    // except the three explicit presses (repeat, the other-player toggle) the card offers.
    //   mpHasPlayer mpArt mpAlbum mpPosSec mpLenSec mpRepeat mpCanRepeat mpLyric
    //   mpQueueKnown mpQueue mpQueueCount mpQueuePos mpOthers · mpCycleRepeat() mpToggleOther(i)
    readonly property bool mpHasPlayer: MediaSource.hasPlayer
    readonly property string mpAlbum: MediaSource.album || ""
    readonly property real mpPosSec: root.mpPos
    readonly property real mpLenSec: MediaSource.lengthSec
    readonly property string mpRepeat: MediaSource.repeatMode
    readonly property bool mpCanRepeat: MediaSource.loopSupported
    function mpCycleRepeat() { MediaSource.cycleRepeat(); }
    // The line being sung (only when synced lyrics are on and were found); "" otherwise.
    readonly property string mpLyric: {
        var L = MediaSource.lyricLines, i = MediaSource.lyricLineIdx;
        return (MediaSource.lyricLoaded && L && i >= 0 && i < L.length) ? String(L[i][2]) : "";
    }
    // Album art, vetted: browsers hand out file:///tmp/.org.chromium.* covers that are often already deleted.
    // A local file is probed first (quietly) so a stale path shows the sleeve with no "Cannot open" warning.
    // (Ported from the Alienware widget's art well, Widgets.qml 3445-3476.)
    readonly property string mpArtRaw: MediaSource.artUrl
    readonly property string mpArtPath: root.mpArtRaw.indexOf("file://") === 0 ? decodeURIComponent(root.mpArtRaw.slice(7)) : ""
    property bool mpArtOk: false
    onMpArtPathChanged: root.mpArtOk = false
    FileView {
        path: root.mpArtPath
        printErrors: false
        onLoaded: root.mpArtOk = true
        onLoadFailed: root.mpArtOk = false
    }
    readonly property string mpArt: root.mpArtPath.length > 0 ? (root.mpArtOk ? root.mpArtRaw : "") : root.mpArtRaw
    // OTHER open players (not the one the card shows): [{ name, title, playing }], at most two.
    function mpPlayerName(p) {
        var n = p.identity || p.desktopEntry || String(p.dbusName || "").replace("org.mpris.MediaPlayer2.", "").replace(/\.instance\d+$/, "");
        return n.length > 0 ? n.charAt(0).toUpperCase() + n.slice(1) : qsTr("Player");
    }
    function mpOtherPlayers() {
        var vals = MediaSource.players, out = [];
        for (var i = 0; i < vals.length; i++) {
            var p = vals[i];
            if (!p || p === MediaSource.player) continue;
            if ((p.trackTitle || "").length === 0 && p.isPlaying !== true) continue;
            out.push(p);
            if (out.length >= 2) break;
        }
        return out;
    }
    readonly property var mpOthers: {
        var ps = root.mpOtherPlayers(), out = [];
        for (var i = 0; i < ps.length; i++) out.push({ name: root.mpPlayerName(ps[i]), title: ps[i].trackTitle || "", playing: ps[i].isPlaying === true });
        return out;
    }
    function mpToggleOther(i) {
        var ps = root.mpOtherPlayers();
        if (i < 0 || i >= ps.length) return;
        var p = ps[i];
        Qt.callLater(function () { try { if (p.canTogglePlaying === true || p.canControl === true) p.togglePlaying(); } catch (e) { } });
    }
    // THE QUEUE. MPRIS (as Quickshell exposes it) has no track list, so a queue is only known for the media
    // app's own player (mpv): `media-io.py status` is a read-only query of its socket (the same call the media
    // window polls) and returns the playlist. It is used only while mpv is the source the card shows.
    property var mpIpc: ({ alive: false })
    Process {
        id: mpStat
        command: ["python3", Quickshell.shellPath("media-io.py"), "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.mpIpc = JSON.parse(String(this.text)); } catch (e) { root.mpIpc = ({ alive: false }); }
            }
        }
    }
    Timer {
        running: root.on("nowplaying") && MediaSource.hasPlayer
        interval: root.mpIpc.alive === true ? 2500 : 8000
        repeat: true; triggeredOnStart: true
        onTriggered: if (!mpStat.running) mpStat.running = true
    }
    readonly property bool mpQueueKnown: {
        var s = root.mpIpc;
        if (!MediaSource.hasPlayer || s.alive !== true || s.idle === true || !(s.count > 0) || !(s.index >= 0)) return false;
        return /mpv/i.test(MediaSource.sourceLabel) || (MediaSource.title.length > 0 && String(s.title || "") === MediaSource.title);
    }
    readonly property int mpQueueCount: root.mpQueueKnown ? root.mpIpc.count : 0
    readonly property int mpQueuePos: root.mpQueueKnown ? root.mpIpc.index + 1 : 0
    // The next three, named from their file names ("/music/Artist/03 - Name.flac" -> "Name").
    readonly property var mpQueue: {
        if (!root.mpQueueKnown) return [];
        var pl = root.mpIpc.playlist || [], out = [];
        for (var i = root.mpIpc.index + 1; i < pl.length && out.length < 3; i++) {
            var base = String(pl[i]).split("/").pop().replace(/\.[A-Za-z0-9]{2,5}$/, "");
            var n = base.replace(/^\s*(?:\d{1,3}\s*[-._)]|0\d(?=\s))\s*/, "");
            out.push({ title: n.length > 0 ? n : base });
        }
        return out;
    }

    // ══ THE WINDOW ═══════════════════════════════════════════════════════════════════════════════════
    // Right edge of the first screen, where the board always sat (the desktop icons own the left).
    // One gutter (s8) from the top, the right edge and the bar's reserved zone. `Theme.chromeH` IS the
    // zone `Bar.qml` reserves, so the clearance follows the bar if it ever changes.
    PanelWindow {
        id: win
        screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        visible: root.shownSlugs.length > 0
        anchors { top: true; right: true }
        margins { top: Theme.s8; right: Theme.s8 }
        implicitWidth: Theme.wWidget
        implicitHeight: Math.max(Theme.s12, (win.screen ? win.screen.height : 0) - Theme.chromeH - 2 * Theme.s8)
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Bottom
        // matches the compositor's `^(nyxus-widget-.*)` layer rule (order 10, above the desktop icons)
        WlrLayershell.namespace: "nyxus-widget-column"
        WlrLayershell.keyboardFocus: (column.editing || column.stickyHover) ? WlrKeyboardFocus.OnDemand
                                                                           : WlrKeyboardFocus.None
        // The cards' extent only: below a short stream the wallpaper takes the click.
        mask: Region {
            x: 0
            y: Math.floor(column.inputTop)
            width: column.width
            height: Math.max(0, Math.ceil(column.inputBottom) - Math.floor(column.inputTop))
        }

        WidgetColumn {
            id: column
            height: win.height
            host: root
            slugs: root.shownSlugs
            order: root.order
            // the flyout opens at this edge: the cards step back behind it (owner 2026-09-07)
            dimmed: Bus.flyoutOpen
        }

        // Same door as Clock / Start: OnDemand lets the compositor give this layer keys; the grab takes
        // them from the focused window while the note's line has the caret.
        HyprlandFocusGrab {
            windows: [win]
            active: column.editing
        }
    }
}
