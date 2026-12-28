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
// order as "clock,vitals,sticky,calendar,weather,nowplaying,photos" (absent = that default), one order for every style.
// `widget_style` (T-0259): "classic" (WidgetColumn.qml, the cards described above), "open" (WidgetOpen.qml) or "board"
// (WidgetBoard.qml): the same seven widgets with the same switches, drawn differently. This host serves all three. KEPT ON DISK AND
// NO LONGER READ HERE: `widget_<slug>_x/_y/_placed` (the old free positions; nothing deletes them, so a
// rollback finds them exactly as they were) and `widget_style_<slug>`, `widget_motion` (from the six styles of
// 2026-11-20, which the owner turned down; they left the build in T-0256): the column wears one style as a whole.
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
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "VitalsModel.js" as VitalsModel
import QtQuick
import "ClockWorld.js" as ClockWorld
import "CalendarAgenda.js" as CalendarAgenda
import "WeatherModel.js" as WeatherModel
import "StickyModel.js" as StickyModel

Scope {
    id: root

    // shell.qml hands the session lock in. Under the lock every poll here stands down (the lock surface
    // covers the desktop; a clock ticking behind it is cost with no picture) and resumes on unlock.
    property bool locked: false

    // ══ which widgets, in what order ═════════════════════════════════════════════════════════════════
    readonly property var column: colLd.item          // the widget column, once loaded (login-speed-1213: see colLd)
    // the style the column wears. The settings file is read here at once, and only for this, because the column is compiled
    // while the rest of the shell is still being built (colLd): Prefs has read the file a moment later and says it from then on.
    readonly property string style: Prefs._settingsRead ? Prefs.widgetStyle : root.firstStyle
    readonly property string firstStyle: {
        var v = "";
        try { v = String(JSON.parse(styleLook.text()).widget_style || ""); } catch (e) { }
        return Prefs.widgetStyles.indexOf(v) >= 0 ? v : "classic";
    }
    FileView { id: styleLook; path: Quickshell.env("HOME") + "/.config/nyxus/settings.json"; blockLoading: true; printErrors: false }
    property string wears: ""              // the style on show now (colLd)
    // px left of the pieces that belong to the column too (a style's own line stands there). Classic has none; its `bleed` is
    // another thing, a yes or no
    readonly property int colPad: root.column && typeof root.column.bleed === "number" ? root.column.bleed : 0
    readonly property var defaultOrder: ["clock", "vitals", "sticky", "calendar", "weather", "nowplaying", "photos"]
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
    // `up`    the board is on the desktop and the session is not locked: its data is wanted.
    // `live`  somebody can see it move: the faces read this (host.live) and every one-second tick follows it.
    // T-0116: under a window, or with nobody there, the board is up but not live (PowerState). The time must still be
    // RIGHT when seen through a see-through window or from across the room, so once a minute `minuteTick` lets every
    // face read the clock once (`_minutePulse`) and hold again: one redraw a minute instead of eight a second.
    readonly property bool up: win.visible && !root.locked
    readonly property bool covered: !!root.column
        && PowerState.rectCovered(win.screen, root.colX0 + root.colPad, root.colY0 + root.column.inputTop, Theme.wWidget,
                                  root.column.inputBottom - root.column.inputTop, PowerState.gapSlack / 2)
    readonly property bool resting: root.covered || !PowerState.mayAnimate("widget")
    property bool _minutePulse: false
    readonly property bool live: root.up && (!root.resting || root._minutePulse)
    function on(slug) { return root.up && root.shownSlugs.indexOf(slug) >= 0; }
    Binding { target: PowerState; property: "locked"; value: root.locked }
    // Nobody can be looking: away, or every screen is off while music plays (T-0297). What only fills the cards rests on
    // this and reads at once afterwards. Alarms and reminders (Reminders.qml) and Sys's health notes do not run on it.
    readonly property bool unseen: AwayWatch.away || PowerState.allScreensOff
    // The vitals helper is a process: stopping and starting it for every Alt+Tab would cost more than it saves, so it
    // goes only once the board has been covered for a while.
    property bool coveredLong: false
    Timer { interval: 20000; running: root.covered; onTriggered: root.coveredLong = true }
    onCoveredChanged: if (!root.covered) root.coveredLong = false

    function saveOrder(o) { SettingsStore.setValue("widget_order", o.join(",")); }
    function resetOrder() { SettingsStore.clearValues(["widget_order"]); }
    // Hide writes the same `widget_<slug>` switch Settings > Desktop widgets owns, so the two agree.
    function hide(slug) { SettingsStore.setValue("widget_" + slug, false); }
    function openSettings() { Bus.openSettings("widgets"); }
    function openGallery() { Bus.openSettings("widgets"); }

    // ══ SIZES (2026-12-02) ══ each card is Small / Medium / Large, from its right-click menu or the gallery in
    // Settings > Desktop widgets. Medium is exactly the card as it always was. Kept as `widget_size_<slug>` =
    // "s" | "m" | "l" (absent = m). The faces read szClock ... szPhotos (0 / 1 / 2).
    function sizeOf(slug) {
        var v = SettingsStore.stringValue("widget_size_" + slug, "m");
        return v === "s" ? 0 : (v === "l" ? 2 : 1);
    }
    function setSize(slug, n) { SettingsStore.setValue("widget_size_" + slug, n <= 0 ? "s" : (n >= 2 ? "l" : "m")); }
    readonly property int szClock: root.sizeOf("clock")
    readonly property int szVitals: root.sizeOf("vitals")
    readonly property int szSticky: root.sizeOf("sticky")
    readonly property int szCalendar: root.sizeOf("calendar")
    readonly property int szWeather: root.sizeOf("weather")
    readonly property int szNowplaying: root.sizeOf("nowplaying")
    readonly property int szPhotos: root.sizeOf("photos")
    function openMenu(entries, title) { root.menuAsked = true; menuAskT.restart(); Menu.openAtPointer(entries, win.screen, title, 0, 0); }
    // a menu of the column's is open: the column stays in view under it (P1-T10, WidgetColumn `inUse`).
    // Cycle 2 (Stage 1's note): this was one flag, set when the menu was ASKED for and cleared when a menu closed.
    // But the menu does not always open (Menu.qml opens nothing when no entry can act), and then nothing ever
    // cleared the flag: the column stayed in view for good. And it opens a moment AFTER it is asked for (the
    // pointer is looked up first). So: `menuAsked` only bridges that moment (1.5 s at the most), and from the
    // moment a menu really opens the flag follows that menu (`menuOurs`), until it closes or another one opens.
    property bool menuAsked: false
    property bool menuOurs: false
    readonly property bool menuUp: root.menuAsked || root.menuOurs
    Timer { id: menuAskT; interval: 1500; onTriggered: root.menuAsked = false }
    Connections {
        target: Menu
        // every menu that opens bumps `nonce` (Menu.openAt), also when one replaces another without closing first
        function onNonceChanged() { root.menuOurs = root.menuAsked; root.menuAsked = false; menuAskT.stop(); }
        function onOpenChanged() { if (!Menu.open) root.menuOurs = false; }
    }

    // A click on a card opens the surface that owns its subject. Each is a real destination.
    function openApp(slug) {
        if (slug === "clock") Bus.toggleClock();
        else if (slug === "vitals") Bus.openHardware();
        else if (slug === "sticky") Bus.openNotes();
        else if (slug === "calendar") Bus.openCalendar();
        else if (slug === "weather") Bus.openWeather();
        else if (slug === "nowplaying") Bus.openMedia();
        else if (slug === "monitor") Bus.openSysmon();            // the short Vitals of the new styles
        else if (slug === "photos") {                              // the picture on show, or the library when there is none
            if (photos.file !== "") Quickshell.execDetached(["nyxus-viewer", photos.file]);
            else Bus.openViewer();
        }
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
        if (slug === "sticky") return StickyModel.noteText(root.doc, root.notePage);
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
        running: root.up && !PowerState.allScreensOff
        repeat: true
        triggeredOnStart: true
        interval: 60000
        onTriggered: {
            root.now = new Date();
            minuteTick.interval = 60000 - (Date.now() % 60000) + 250;
            if (root.resting && root.on("clock")) {
                root.clockTickMs = root.clockFreezeMs >= 0 ? root.clockFreezeMs : Date.now();
                root._minutePulse = true;
                root._minutePulse = false;
            }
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
    // polish-1207 I (the owner 12-07, pointing at his own Weather cards): the same three facts as BOUNDED
    // TILES rather than one run-on string. The joined `clockYearLine` above is kept so a host that predates
    // this keeps working; the card reads these when they are there.
    readonly property var clockYearFacts: {
        var y = ClockWorld.yearInfo(root.now);
        return [
            { label: qsTr("Week"),      value: String(y.week) },
            { label: qsTr("Day"),       value: String(y.doy)  },
            { label: qsTr("Days left"), value: String(y.left) }
        ];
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
    // Density pass (owner 2026-11-29, D6): the card shows THREE zones, not five, and says "+N more in
    // Clock" for the rest on the section header. Nothing is dropped — ClockApp still lists every zone,
    // and the count is the link to it.
    readonly property int clockZoneCap: root.szClock === 2 ? 6 : 3
    readonly property var clockZones: root.clockZoneRows.slice(0, root.clockZoneCap)
    readonly property int clockZonesMore: Math.max(0, root.clockZoneRows.length - root.clockZoneCap)
    // The numeral, its seconds and AM/PM come from ONE one-second tick that runs only while the card is shown, so
    // the digits and the seconds always agree; timers count off the same tick.
    property double clockTickMs: Date.now()
    Timer {
        running: root.on("clock") && root.live
        interval: 1000; repeat: true; triggeredOnStart: true
        onTriggered: root.clockTickMs = root.clockFreezeMs >= 0 ? root.clockFreezeMs : Date.now()
    }
    // theme-master-1211 (checks only): `ipc widgets clockAt` holds the digital face at that moment too, so a render can
    // be laid beside a reference at the same time of day. -1 (the default, and "" on the door) = the real clock.
    onClockFreezeMsChanged: root.clockTickMs = root.clockFreezeMs >= 0 ? root.clockFreezeMs : Date.now()
    // theme-master-1211 (checks only): hold the clock crystal's light sweep at a point (0..1 across; -1 = it runs itself)
    property real mxSweepAt: -1
    readonly property string clockBare: Prefs.timeBare(new Date(root.clockTickMs))
    readonly property string clockAp: Prefs.clock24h ? "" : Qt.formatTime(new Date(root.clockTickMs), "AP")
    readonly property string clockSeconds: Qt.formatTime(new Date(root.clockTickMs), "ss")
    // ── THE FACE (clock-dial-1211, 12-11) ── the round analog watch (WatchFace / WatchDial) or the digital numerals.
    // `widget_clock_face` = "analog" | "digital" (absent = analog), `widget_clock_seconds` = "sweep" | "beat" | "tick" | "off"
    // (absent = beat). Both are in the Clock card's right-click menu and in Settings > Desktop widgets.
    // Theme.analogClock off = the digital face whatever these say.
    readonly property string clockFace: SettingsStore.stringValue("widget_clock_face", "analog") === "digital" ? "digital" : "analog"
    function setClockFace(v) { SettingsStore.setValue("widget_clock_face", v === "digital" ? "digital" : "analog"); }
    readonly property string clockSecondsHand: {
        var v = SettingsStore.stringValue("widget_clock_seconds", "beat");
        return v === "sweep" || v === "tick" || v === "off" ? v : "beat";
    }
    function setClockSecondsHand(v) { SettingsStore.setValue("widget_clock_seconds", v === "sweep" || v === "tick" || v === "off" ? v : "beat"); }
    // nobody at the machine for five minutes, or saving power: the seconds hand ticks once a second instead of
    // sweeping or beating (T-0116: PowerState's clock rate off mains is 1 a second)
    readonly property bool clockIdle: UpdateWatch.idle || PowerState.saving
    property double clockFreezeMs: -1     // checks only (ipc widgets clockAt): the dial stands at this moment; -1 = the real clock
    // Density pass (D6): TWO agenda rows on the card (it was three); `clockAgendaMore` is what is waiting
    // beyond them and rides on the "Next" header as "+N more in Clock". The timers and alarms themselves
    // are untouched — this is only how many the card draws before it points at the app.
    readonly property int clockAgendaCap: root.szClock === 2 ? 5 : 2
    readonly property var clockAgendaAll: {
        Reminders.items;
        return ClockWorld.agenda(Reminders.timerList(), Reminders.upcoming(4), root.clockTickMs, Prefs.timeFmt, root.clockWords, 6);
    }
    readonly property var clockAgenda: root.clockAgendaAll.slice(0, root.clockAgendaCap)
    readonly property int clockAgendaMore: Math.max(0, root.clockAgendaAll.length - root.clockAgendaCap)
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
    // Q-002c: not while away (each run is a python start); triggeredOnStart refreshes it when input ends it
    Timer {
        running: root.on("clock") && !root.unseen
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
        if (Sys.hasGpu) r.push({ n: qsTr("GPU"), p: Sys.gpuPercent / 100, t: Sys.gpuTempC > 0 ? Sys.gpuTempC + "°C" : "", warm: true });
        // 12-09 (the owner: "are those the main ones"): memory is the third dial beside CPU and GPU
        if (Sys.hasGpu) { var mt = String(Sys.memText || ""); r.push({ n: qsTr("RAM"), p: Sys.memPercent / 100, mem: true,
            t: mt.indexOf("/") > 0 ? mt.split("/")[0].trim() + " GiB" : (Sys.memTempC > 0 ? Sys.memTempC + "°C" : "") }); }
        else r.push({ n: qsTr("RAM"), p: Sys.memPercent / 100, t: Sys.memTempC > 0 ? Sys.memTempC + "°C" : "" });
        return r;
    }
    // Every row is gated on what the machine has: no empty rows (LAYOUT_GRAMMAR 9c).
    readonly property var vitMeters: {
        var m = [];
        if (Sys.hasGpu) m.push({ label: qsTr("RAM"), val: Sys.memText || (Sys.memPercent + "%"), v: Sys.memPercent / 100 });
        if (Sys.hasNet) m.push({ label: qsTr("NET"), val: Sys.netText, v: Sys.netPercent / 100 });
        if (Sys.cpuFanRpm > 0) m.push({ label: qsTr("CPU fan"), val: Sys.cpuFanRpm + " rpm", v: Sys.fanBar(Sys.cpuFanRpm), warm: true });
        if (Sys.gpuFanRpm > 0) m.push({ label: qsTr("GPU fan"), val: Sys.gpuFanRpm + " rpm", v: Sys.fanBar(Sys.gpuFanRpm), warm: true });
        if (Sys.hasBattery) m.push({ label: Sys.batteryChargingNow ? qsTr("CHG") : qsTr("BAT"), val: Sys.batteryPercent + "%", v: Sys.batteryPercent / 100 });
        if (Sys.cpuTempC > 0) m.push({ label: qsTr("CPU temp"), val: Sys.cpuTempC + "°C", v: Sys.cpuTempC / 100, warm: true });
        if (Sys.gpuTempC > 0) m.push({ label: qsTr("GPU temp"), val: Sys.gpuTempC + "°C", v: Sys.gpuTempC / 100, warm: true });
        if (Sys.memTempC > 0) m.push({ label: qsTr("RAM temp"), val: Sys.memTempC + "°C", v: Sys.memTempC / 100, warm: true });
        if (Sys.caseTempC > 0) m.push({ label: qsTr("Case"), val: Sys.caseTempC + "°C", v: Sys.caseTempC / 100, warm: true });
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
    //  · From sysmon-io.py (the Hardware app's own backend), one reading every 8 s (`stream`) while this card is on screen and (3 s -> 8 s, lead 2026-11-29: it shells out to nvidia-smi and the MSI runs hot)
    //    not locked: what Sys does not keep - processes, per-core, disk and network throughput, GPU, swap, load.
    //    It keeps its OWN baseline file (a private XDG_RUNTIME_DIR), so it never skews the Hardware app's deltas.
    //  · Ported from the first desktop widgets (the owner approved): the state light (inBand), the near/at-limit bands, the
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
        // Q-002: one helper for as long as the card is up (a JSON line every 8 s), not a python start per sample.
        // It keeps its counters in memory, so the private baseline file is only read once at its start.
        running: root.on("vitals") && root._vsWant && !root.unseen && !root.coveredLong      // nobody there, or nobody can see it: it rests, and reads at once on return
        command: ["setpriv", "--pdeathsig", "TERM", "python3", Quickshell.shellPath("sysmon-io.py"), "stream", "8000", "12"]
        environment: ({ "XDG_RUNTIME_DIR": (Quickshell.env("XDG_RUNTIME_DIR") || "") + "/vitals-card" })
        onExited: code => {
            if (!root.on("vitals") || root.unseen || root.coveredLong)
                return;
            console.warn("[Widgets] vitals stream ended (" + code + "), starting it again in 8 s");
            root._vsWant = false;
            vsRetry.restart();
        }
        stdout: SplitParser {
            onRead: line => {
                try {
                    var j = JSON.parse(line);
                    if (!j || j.ok === false) return;
                    // Q-002c: away, the card was not asked; keep the last GPU reading on screen
                    if (root.unseen && root.vsSnap && root.vsSnap.gpus) { j.gpu = root.vsSnap.gpu; j.gpus = root.vsSnap.gpus; }
                    root.vsHist = VitalsModel.ingest(root.vsHist, j);
                    root.vsSnap = j;
                } catch (e) { console.warn("[Widgets] vitals snapshot parse failed: " + e); }
            }
        }
    }
    property bool _vsWant: true
    Timer { id: vsRetry; interval: 8000; onTriggered: root._vsWant = true }
    Connections {
        target: root
        function onUnseenChanged() {
            if (root.unseen) return;
            // the vitals stream and the timers above start again by themselves and read at once
            if (root.on("nowplaying") && MediaSource.hasPlayer && !mpStat.running) mpStat.running = true;
            if (root.on("weather") && !root.wxHas) wxFile.reload();
        }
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
                    : (Sys.netKind === "wired" ? qsTr("Wired") : (Sys.wifiOn && Sys.wifiConnected && Sys.wifiName.length > 0 ? Sys.wifiName : qsTr("Wired"))),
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
    // Built once per reading (Q-002): one 2 s tick of Sys sets five properties, and each of them used to rebuild the view
    // and every row, number and graph drawn from it. `callLater` folds them into one build, in the same event-loop turn.
    property var vitView: VitalsModel.build({ snap: null, hist: ({}), sys: root.vsSys })      // until the first reading
    function _vitBuild() { root.vitView = VitalsModel.build({ snap: root.vsSnap, hist: root.vsHist, sys: root.vsSys }); }
    onVsSysChanged: Qt.callLater(root._vitBuild)
    onVsHistChanged: Qt.callLater(root._vitBuild)
    onVsSnapChanged: Qt.callLater(root._vitBuild)
    readonly property var vitCopyExtra: VitalsModel.copyExtra(root.vitView)
    // ══ end of the enriched VITALS block ════════════════════════════════════════════════════════════════

    // ══ STICKY — one line of the file is one row; `## Name` starts another note ═════════════════════════
    // The file is plain text and stays editable in any editor (the format is unchanged; the logic lives in
    // StickyModel.js, which the harness and a node test run too):
    //     - [ ] Order thermal paste @2026-12-02 !pin
    //     - [x] Re-seat the GPU fan cable
    //     - A line with no box is a plain note
    //     ## Work              (new) another note; lines above the first ## are the first note
    //     ### Fan fixes        (new) a heading inside a note
    // Anything already in the file that is not in this shape is kept, as plain rows. Nothing is dropped.
    // A file with no ## or ### line is written back exactly as before.
    property var doc: StickyModel.empty()
    readonly property var items: root.doc.items            // every line of every note (calendar due marks read this)
    property string rawText: ""
    readonly property bool showDone: SettingsStore.boolValue("widget_note_show_done", true)
    function iso(d) { return StickyModel.iso(d); }
    function fromIso(s) { return StickyModel.fromIso(s); }
    function load(t) { root.doc = StickyModel.parse(t); root.rawText = t; root.undoDoc = null; }
    function commit(d) { root.doc = d; root.rawText = StickyModel.serialize(d); stickySave.restart(); }
    // The three deletes (a line, the ticked ones, a whole note) keep the document they replaced for 12 s,
    // and the card offers Undo.
    property var undoDoc: null
    property string undoWhat: ""
    property string undoName: ""
    function commitUndoable(d, what) {
        root.undoDoc = root.doc;
        root.undoName = root.notePageName;
        root.undoWhat = what;
        undoT.restart();
        root.commit(d);
    }
    Timer { id: undoT; interval: 12000; onTriggered: { root.undoDoc = null; root.undoWhat = ""; } }
    function noteUndo() {
        if (root.undoDoc === null) return;
        var d = root.undoDoc;
        root.undoDoc = null; root.undoWhat = ""; undoT.stop();
        root.commit(d);
        root.selectName(root.undoName);       // back on the note you were on
    }
    // which note the card shows: its name is remembered in settings (key widget_note_page)
    readonly property string notePageName: SettingsStore.stringValue("widget_note_page", "")
    readonly property int notePage: {
        var i = root.notePageName === "" ? 0 : StickyModel.pageIndex(root.doc, root.notePageName);
        if (i < 0) i = 0;
        if (!root.pageOnDesk(i)) return i;
        for (var k = 0; k < root.doc.pages.length; k++) if (!root.pageOnDesk(k)) return k;   // the pad shows a note that is still on it
        return i;
    }
    function selectName(n) { SettingsStore.setValue("widget_note_page", n); }
    function noteSelect(p) { if (p >= 0 && p < root.doc.pages.length) root.selectName(root.doc.pages[p]); }
    // Quick add. "Call the vet @fri !" -> due next Friday, pinned.   "# Fan fixes" -> a heading.
    //   @today  @tomorrow  @mon..@sun  @12/4  @2026-12-04      ! or !pin      "- text" -> a plain note
    function addLine(s) {
        var it = StickyModel.quick(s, new Date(), root.notePage);
        if (it) root.commit(StickyModel.add(root.doc, it));
    }
    // what the column calls
    function noteAdd(t) { root.addLine(t); }
    // the same, into a named note (a note out on the desktop writes into its own page)
    function noteAddTo(p, s) {
        if (p < 0 || p >= root.doc.pages.length) return;
        var it = StickyModel.quick(s, new Date(), p);
        if (it) root.commit(StickyModel.add(root.doc, it));
    }
    function noteToggle(i) { root.commit(StickyModel.toggle(root.doc, i)); }
    function notePin(i) { root.commit(StickyModel.togglePin(root.doc, i)); }
    function noteDue(i) { root.commit(StickyModel.cycleDue(root.doc, i, new Date())); }
    function noteTask(i, task) { root.commit(StickyModel.setTask(root.doc, i, task)); }
    function noteEdit(i, t) { root.commit(StickyModel.edit(root.doc, i, t, new Date())); }
    // "today" | "tomorrow" | "week" | "" (none) -> the line's due day
    function noteDueTo(i, kind) {
        var n = new Date(), d = kind === "today" ? n : kind === "tomorrow" ? new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1)
              : kind === "week" ? new Date(n.getFullYear(), n.getMonth(), n.getDate() + 7) : null;
        root.commit(StickyModel.setDue(root.doc, i, d ? root.iso(d) : ""));
    }
    function noteShift(i, delta) { root.commit(StickyModel.shift(root.doc, i, delta)); }
    function noteMoveTo(i, p) { root.commit(StickyModel.moveToPage(root.doc, i, p)); }
    function noteRemove(i) {
        if (i < 0 || i >= root.items.length) return;
        root.commitUndoable(StickyModel.remove(root.doc, i), qsTr("Line deleted"));
    }
    function noteClearDone() { root.commitUndoable(StickyModel.clearDone(root.doc, root.notePage), qsTr("Cleared")); }
    function noteEditText(i) { return i >= 0 && i < root.items.length ? StickyModel.editText(root.items[i]) : ""; }
    // the notes themselves
    function noteNew(name) {
        var r = StickyModel.pageAdd(root.doc, name !== undefined && name !== "" ? name : qsTr("Note %1").arg(root.doc.pages.length + 1));
        root.commit(r.doc);
        root.noteSelect(r.page);
    }
    function noteRename(p, name) {
        var wasActive = p === root.notePage, was = String(root.doc.pages[p] || ""), d = StickyModel.pageRename(root.doc, p, name);
        root.commit(d);
        if (wasActive) root.selectName(d.pages[p]);
        root.deskRenamed(was, d.pages[p]);       // a note on the desktop keeps its place under its new name
    }
    function noteDelete(p) {
        root.deskDrop(String(root.doc.pages[p] || ""));
        var r = StickyModel.pageRemove(root.doc, p);
        root.commitUndoable(r.doc, qsTr("Note deleted"));
        root.noteSelect(r.page);
    }
    function noteMovePage(p, delta) {
        var r = StickyModel.pageMove(root.doc, p, delta);
        root.commit(r.doc);
        if (p === root.notePage) root.noteSelect(r.page);
    }
    function daysTo(due) { return StickyModel.daysTo(due, new Date()); }
    function dueLabel(due) {
        var days = root.daysTo(due);
        if (days < 0) return qsTr("Late");
        if (days === 0) return qsTr("Today");
        if (days === 1) return qsTr("Tomorrow");
        if (days < 7) return Qt.formatDate(root.fromIso(due), "ddd");
        return Qt.formatDate(root.fromIso(due), "MMM d");
    }
    // The rows of the note on show (see StickyModel.rows): headings, then in each section pinned, open
    // (dated first, soonest first), done. The FILE keeps the order things were written in; `idx` is the
    // row's place in the file.
    readonly property var noteItems: root.rowsFor(root.notePage)
    function rowsFor(page) {
        root.now;   // re-label "Today" / "Tomorrow" when the day turns
        var r = StickyModel.rows(root.doc, page, root.showDone), out = [];
        for (var k = 0; k < r.length; k++) {
            var x = r[k];
            out.push({ idx: x.idx, text: x.text, head: x.head, done: x.done === true, task: x.task === true, pin: x.pin === true,
                       due: !x.head && x.due ? root.dueLabel(x.due) : "", dueHot: !x.head && x.due !== undefined && x.due !== "" && root.daysTo(x.due) <= 0,
                       canUp: x.canUp === true, canDown: x.canDown === true,
                       secDone: x.secDone || 0, secTotal: x.secTotal || 0 });
        }
        return out;
    }
    // the tabs: every note, with how many lines are still open
    readonly property var notePages: {
        var out = [];
        for (var p = 0; p < root.doc.pages.length; p++) {
            var c = StickyModel.pageCounts(root.doc, p);
            out.push({ name: StickyModel.nameAt(root.doc, p), open: c.open, lines: c.lines, desk: root.pageOnDesk(p) });
        }
        return out;
    }
    readonly property string noteName: StickyModel.nameAt(root.doc, root.notePage)
    readonly property var noteProgress: StickyModel.progress(root.doc, root.notePage)
    readonly property int noteOpenCount: StickyModel.pageCounts(root.doc, root.notePage).open
    readonly property int noteDoneCount: StickyModel.pageCounts(root.doc, root.notePage).done
    readonly property bool noteCanUndo: root.undoDoc !== null
    readonly property string noteUndoWhat: root.undoWhat
    // For the calendar card: notes due on a day (every note), and the next few days a line is due.
    function dueCount(y, m, d) {
        var key = root.iso(new Date(y, m, d)), n = 0;
        for (var i = 0; i < root.items.length; i++)
            if (!root.items[i].done && root.items[i].due === key) n++;
        return n;
    }
    function dueSoon(limit) {
        var out = [];
        for (var i = 0; i < root.items.length; i++) {
            var it = root.items[i];
            if (!it.done && it.due !== "") out.push({ ts: root.fromIso(it.due).getTime(), text: it.text });
        }
        out.sort(function (a, b) { return a.ts - b.ts; });
        return out.slice(0, limit || 3);
    }

    // A file the widgets keep. Reading is a plain FileView (first frame, nothing started). Saving goes through
    // nyxus_safe.py (T-0151): a file that can not be read is never written over, a damaged one is set aside, a write is
    // whole or not at all. Until the file was really seen (`seen`), nothing the widgets hold replaces it: the helper
    // answers with what is in it, `found` puts the two together, and that is saved. A refused save is tried again
    // every half minute, and only then does anything run.
    component KeptFile: Scope {
        id: kept
        property alias path: view.path
        property bool json: false
        property bool seen: false             // what is in the file is what the widgets hold, or came from them
        property bool dropped: false          // entries of the file were left out: the helper keeps a copy
        property bool failed: false
        property var next: null               // the text to save after the one on its way
        property string sent: ""
        property bool asked: false
        property bool noted: false
        property bool looked: false           // the helper was asked about what is in the file now
        property bool reading: true           // the first reading starts by itself
        property bool again: false            // the file changed during a reading: FileView drops a second one asked for then
        readonly property bool busy: kept.next !== null || (helper.running && helper.op === "save")
        property string onDisk: ""
        readonly property bool settled: !kept.reading && !(helper.running && helper.op !== "save")      // it is known what is in it, or why not
        signal arrived(string text)           // the file was read
        signal saved()
        signal found(string text)             // the file could be read at last, with a save waiting

        function _read() {
            if (kept.reading) { kept.again = true; return; }
            kept.reading = true;
            view.reload();
        }
        function _wasRead() {                 // -> true: what was read is old already, and it is being read again
            kept.reading = false;
            if (!kept.again) return false;
            kept.again = false;
            Qt.callLater(kept._read);
            return true;
        }
        function save(text) {
            kept.next = String(text);
            if (!helper.running) kept._go();
        }
        function _go() {
            kept.sent = kept.next;
            kept.next = null;
            if (kept.reading) kept.again = true;          // what is being read now is older than this
            helper.op = "save";
            helper.running = true;
        }
        // JSON the widgets could not use, or a file that did not open: is there a backup, and what is wrong? Changes nothing.
        function look() {
            if (helper.running) return;
            helper.op = kept.json ? "look" : "why";
            helper.running = true;
        }
        function _tell(why) {
            if (kept.asked) return;
            kept.asked = true;
            Sys.announce(qsTr("Sticky notes"), qsTr("%1 can not be read or saved (%2). It was left as it is. What you write now is kept here, and saved as soon as that works again.").arg(view.path).arg(why),
                         "Nyxus", "alert", true, false);
        }
        function _answered(j) {
            if (helper.op !== "save") {
                kept.looked = true;
                if (!j.ok) { kept.failed = true; kept._tell(j.why || qsTr("no answer")); }
                else if (j.text) kept.arrived(j.text);
            } else if (j.ok) {
                kept.seen = true;
                kept.failed = kept.asked = kept.dropped = false;
                kept.onDisk = kept.sent;
                kept.saved();
            } else if (j.changed) {
                kept.seen = true;
                kept.failed = false;
                kept.next = null;
                kept.found(String(j.text));
            } else {
                kept.failed = true;
                if (kept.next === null) kept.next = kept.sent;
                kept._tell(j.why || qsTr("no answer"));
            }
            if (j.note && !(kept.noted && helper.op === "save")) Sys.announce(qsTr("Sticky notes"), j.note, "Nyxus", "alert", true, false);
            kept.noted = !!j.note && helper.op !== "save";       // said when it was looked at: the save that settles it need not
            if (kept.next !== null && !kept.failed && !helper.running) kept._go();
            else if (helper.op === "save" && !kept.failed && !helper.running) kept._read();     // another program may have been right behind it (busy is not up to date in here)
        }
        FileView {
            id: view
            blockLoading: false
            watchChanges: true
            printErrors: false                // first run: not there yet
            onFileChanged: kept._read()
            onLoaded: {
                if (kept._wasRead()) return;
                kept.onDisk = view.text() || "";
                if (kept.failed && kept.next !== null) { kept._go(); return; }
                kept.failed = kept.looked = false;
                if (!kept.busy) kept.arrived(kept.onDisk);      // else something newer is on its way into it: read again after that
            }
            onLoadFailed: function (error) { if (!kept._wasRead() && error !== FileViewError.FileNotFound) kept.look(); }
        }
        Process {
            id: helper
            property string op: "look"
            property string answer: ""
            command: ["python3", Quickshell.shellPath("nyxus_safe.py"), helper.op, view.path]
            stdinEnabled: true
            stdout: StdioCollector { id: helperOut; onStreamFinished: helper.answer = helperOut.text }
            onStarted: {
                if (helper.op === "save")
                    helper.write(JSON.stringify({ text: kept.sent, json: kept.json, loaded: kept.seen, dropped: kept.dropped }));
                helper.stdinEnabled = false;
            }
            onRunningChanged: {
                if (helper.running) return;
                var j = {};
                try { j = JSON.parse(helper.answer) || {}; } catch (e) { }
                helper.answer = "";
                helper.stdinEnabled = true;
                kept._answered(j);
            }
        }
        Timer {
            interval: 30000; repeat: true; running: kept.failed
            onTriggered: if (!helper.running) { if (kept.next !== null) kept._go(); else kept._read(); }
        }
    }
    KeptFile {
        id: stickyFile
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky.txt"
        onArrived: root.hydrateNote()
        onSaved: root.noteSavedAt = Qt.formatTime(new Date(), Prefs.timeFmt)
        // the pad was opened, and written on, while the file could not be read: its notes first, then what is new
        onFound: function (text) {
            var mine = root.rawText;
            root.load(mine.trim() === "" || text.indexOf(mine) >= 0 ? text : text.replace(/\n*$/, "\n") + mine);
            if (root.rawText !== text) stickyFile.save(root.rawText);
        }
    }
    // Disk -> card. Never while the line has the caret (a reload must not eat a keystroke), and it never
    // marks the note "saved": only a real write does that.
    function hydrateNote() {
        if ((column && column.editing) || stickySave.running) return;
        var t = stickyFile.onDisk;
        if (!stickyFile.seen && root.rawText.trim() !== "" && root.rawText !== t) return;   // written on before it was read: the save sorts it out
        stickyFile.seen = true;
        if (root.rawText !== t) root.load(t);
    }
    // A Bottom-layer surface may never get focus back to lose, so the note saves itself one quiet second
    // after any change, and says when it last wrote.
    property string noteSavedAt: ""
    Timer {
        id: stickySave
        interval: 1000
        onTriggered: root.writeNote()
    }
    function writeNote() {
        // First write that would change what is on disk: keep the file as it was, once, beside it
        // (sticky.txt.orig). Never overwritten, never read back; a way back if a line ever reads wrong.
        var disk = stickyFile.onDisk;
        if (!root.origKept && disk.trim() !== "" && disk !== root.rawText) {
            root.origKept = true;
            stickyOrig.setText(disk);
        }
        stickyFile.save(root.rawText);
    }
    // SAVE (owner 2026-12-01: "a clear save when I write"). The note still saves itself a second after a
    // change; Save (the button on the note, Ctrl+S) writes NOW and says so. `noteSavePending` is the second
    // in between, when the note on screen is newer than the file.
    readonly property bool noteSavePending: stickySave.running
    // for the styles that say so: the file is still being read; it could not be, and nothing was written here since
    readonly property bool noteSeen: stickyFile.seen || stickyFile.settled || root.items.length > 0
    readonly property bool noteFailed: stickyFile.failed && !stickyFile.seen && root.items.length === 0
    function noteSaveNow() {
        stickySave.stop();
        root.writeNote();
    }
    property bool origKept: false
    FileView {
        id: stickyOrig
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky.txt.orig"
        blockLoading: false
        printErrors: false
        onLoaded: root.origKept = true   // a copy is already there: leave it alone
        onLoadFailed: function (error) { root.origKept = error !== FileViewError.FileNotFound; }
    }
    // Scripting door for the column itself (looks only; `scroll` moves the view exactly as the wheel
    // does and changes nothing that is saved).
    IpcHandler {
        target: "widgets"
        function state(): string {
            if (!column) return JSON.stringify({ loading: true });
            return JSON.stringify({ style: root.wears, shown: column.shownNow(), y: Math.round(column.contentY),
                contentH: Math.round(column.contentHeight), viewH: Math.round(column.height),
                dimmed: column.dimmed, editing: column.editing, dragging: column.dragSlug,
                // theme-master-1211: how many sweep frames the clock crystal has stepped (-1 = that face is not up)
                sweepSteps: (function () { var f = column.faceFor("clock"); return f && f.sweepSteps !== undefined ? f.sweepSteps : -1; })() });
        }
        function scroll(y: int): string {
            if (!column) return "loading";
            var wc = root.column;
            if (wc.rest) {                // the new styles come to rest at a whole piece
                wc.fromY = wc.contentY;
                wc.contentY = Math.max(0, Math.min(wc.contentHeight, y));
                wc.rest();
                return String(Math.round(wc.stop.y));
            }
            var hi = Math.max(-Theme.s6, column.contentHeight - column.height + Theme.s6);
            column.contentY = Math.max(-Theme.s6, Math.min(hi, y));
            return String(Math.round(column.contentY));
        }
        // Harness door: the size a menu row would set ("clock" "s" | "m" | "l")
        function size(slug: string, v: string): string {
            root.setSize(slug, v === "s" ? 0 : (v === "l" ? 2 : 1));
            return String(root.sizeOf(slug));
        }
        // Harness doors (clock-dial-1211): the Clock's face, its seconds hand, and a moment for the dial to stand at
        // ("10:10:30" today, or "2026-12-25T21:30:00"; "" = back to the real clock). The last one saves nothing.
        function face(v: string): string { root.setClockFace(v); return root.clockFace; }
        function secondsHand(v: string): string { root.setClockSecondsHand(v); return root.clockSecondsHand; }
        function clockAt(when: string): string {
            var m = /^(?:(\d{4})-(\d\d)-(\d\d)T)?(\d\d?):(\d\d)(?::(\d\d))?$/.exec(when);
            if (!m) { root.clockFreezeMs = -1; return "live"; }
            var d = new Date();
            if (m[1]) d = new Date(+m[1], +m[2] - 1, +m[3]);
            d.setHours(+m[4], +m[5], m[6] ? +m[6] : 0, 0);
            root.clockFreezeMs = d.getTime();
            return String(root.clockFreezeMs);
        }
        // Harness door (theme-master-1211): hold the clock crystal's sweep at `t` (0..1), or "" / -1 to let it run
        function sweepAt(t: string): string { var v = Number(t); root.mxSweepAt = (t === "" || isNaN(v)) ? -1 : v; return String(root.mxSweepAt); }
        function menuRows(slug: string): string {
            if (!column) return "[]";
            var m = column.menuFor(slug), out = [];
            for (var i = 0; i < m.length; i++) out.push(m[i].separator ? "-" : String(m[i].label) + (m[i].enabled === false ? " (DISABLED)" : ""));
            return JSON.stringify(out);
        }
    }

    IpcHandler {
        target: "sticky"
        function focusNote(): string {
            if (!column) return "miss";
            column.activate("sticky");
            return column.editing ? "focused" : "miss";
        }
        // where the caret is: "" (nowhere), "add" (the free line), "line:<text>" (a line being edited), "name"
        function caret(): string { return column ? column.caretWhere() : ""; }
        function peek(): string { return root.rawText; }
        // Harness door: adds one row exactly as typing it and pressing Enter would, and ticks one.
        function enter(s: string): string { root.addLine(s); return root.rawText; }
        function toggle(i: int): string { if (i >= 0 && i < root.items.length) root.noteToggle(i); return root.rawText; }
        function save(): string { root.noteSaveNow(); return root.noteSavedAt; }
        function saveState(): string { return JSON.stringify({ pending: root.noteSavePending, savedAt: root.noteSavedAt, onDisk: stickyFile.onDisk === root.rawText }); }
        // notes on the desktop: tear <note name> [x y], putback <name>, desk (the list + the pad's tabs)
        function tear(name: string, x: int, y: int): string {
            var p = StickyModel.pageIndex(root.doc, name);
            if (p < 0 && name.toLowerCase() === StickyModel.DEFAULT_NAME.toLowerCase() && root.doc.pages[0] === "") p = 0;
            if (p < 0) return "no such note";
            return root.noteTearOff(p, x < 0 ? undefined : x, y < 0 ? undefined : y);
        }
        function putback(name: string): string { root.notePutBack(name); return String(root.deskList.length); }
        function newpage(name: string): string { root.noteNew(name); return String(root.doc.pages.length); }
        function select(name: string): string { root.selectName(name); return String(root.notePage); }
        function addto(name: string, line: string): string { root.noteAddTo(StickyModel.pageIndex(root.doc, name), line); return root.rawText; }
        // a note on the desktop: where its caret is, and its window's place as the compositor has it
        function deskcaret(name: string): string {
            for (var i = 0; i < deskNotes.instances.length; i++)
                if (deskNotes.instances[i].name === name) return deskNotes.instances[i].caretWhere();
            return "no such window";
        }
        function deskset(name: string, key: string, value: string): string {
            var patch = {};
            patch[key] = (key === "top") ? (value === "1" || value === "true") : ((key === "color" || key === "size") ? value : Number(value));
            root.deskSet(name, patch);
            return JSON.stringify(root.deskEntry(name));
        }
        function desk(): string {
            return JSON.stringify({ notes: root.deskList, windows: root.deskNames, pages: root.doc.pages,
                                    pad: root.notePages.filter(function (x) { return !x.desk; }).map(function (x) { return x.name; }),
                                    padShows: root.noteName, ghost: root.ghostOn, colX0: root.colX0, colY0: root.colY0 });
        }
    }

    // ══ STICKY NOTES ON THE DESKTOP (owner 2026-12-01) ═════════════════════════════════════════════════
    // "Drag a note off the widget onto the screen like a real sticky note — it stays where I drop it."
    // A note (one `## Name` page of sticky.txt) can be peeled off the pad: it leaves the pad's tabs and
    // becomes its own small window on the desktop (StickyNote.qml, Bottom layer like the cards, so windows
    // cover it). Its WORDS stay in sticky.txt (one store; the calendar's due marks still count them); only
    // where it sits, how big it is and its colour are kept here:
    //     ~/.local/state/nyxus/sticky-desk.json   { "notes": [ { name, x, y, w, h, color, top, size } ] }
    // A note is put back by its x, its menu, or by dropping it on the widget column. Nothing is deleted by
    // peeling or putting back.
    property var deskList: []
    property string deskRaw: ""
    readonly property var paperIds: ["glass", "teal", "sky", "violet", "green", "plum", "copper", "gold"]
    // T-0209: the papers are the look's own (black glass, white, grey, wine). The eight ids above stay valid, because a
    // note on the desk has one of them saved; paperOf says which of the four each one is now, and nothing is rewritten.
    readonly property var paperOffered: ["glass", "teal", "sky", "plum"]
    readonly property var paperNames: ({ glass: qsTr("Glass"), teal: qsTr("White"), sky: qsTr("Grey"), plum: qsTr("Wine") })
    function paperOf(id) {
        switch (String(id)) {
        case "teal": case "gold": return "teal";
        case "sky": case "green": case "copper": return "sky";
        case "plum": case "violet": return "plum";
        }
        return "glass";
    }
    function paperColor(id) {
        switch (root.paperOf(id)) {
        case "teal": return Theme.mbW;
        case "sky": return Theme.hcLine;
        case "plum": return Theme.wineGraph;
        }
        return "transparent";
    }
    readonly property int deskMinW: 220
    readonly property int deskMinH: 170
    readonly property int deskMaxW: 640
    readonly property int deskMaxH: 900
    readonly property var deskScreen: win.screen
    readonly property int deskScreenW: win.screen ? win.screen.width : 1920
    readonly property int deskScreenH: win.screen ? win.screen.height : 1080
    // the widget column's place on the screen (a drag that leaves it is measured from here)
    readonly property int colX0: root.deskScreenW - win.margins.right - win.width
    readonly property int colY0: win.margins.top
    readonly property bool deskShown: Prefs.widgetsEnabled && !Prefs.arcadeMode && !root.locked
    function deskIndex(name) {
        var n = String(name).toLowerCase();
        for (var i = 0; i < root.deskList.length; i++) if (String(root.deskList[i].name).toLowerCase() === n) return i;
        return -1;
    }
    function deskEntry(name) { var i = root.deskIndex(name); return i >= 0 ? root.deskList[i] : null; }
    function deskPage(name) { return name === "" ? -1 : StickyModel.pageIndex(root.doc, name); }
    function pageOnDesk(p) {
        var nm = root.doc.pages[p];
        return nm !== undefined && nm !== "" && root.deskIndex(nm) >= 0;
    }
    // the windows: one per note that is BOTH in the list and still a page of the file
    readonly property var deskNames: {
        var out = [];
        for (var i = 0; i < root.deskList.length; i++)
            if (root.deskPage(root.deskList[i].name) >= 0) out.push(String(root.deskList[i].name));
        return out;
    }
    KeptFile {
        id: deskFile
        json: true
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky-desk.json"
        onArrived: function (text) { root.deskHydrate(text); }
        // notes were put out before the file could be read: the ones in it stay out too
        onFound: function (text) {
            var mine = root.deskList, n = mine.length;
            root.deskHydrate(text);
            var list = root.deskList.filter(function (e) { return !mine.some(function (m) { return m.name === e.name; }); }).concat(mine);
            if (n) root.deskCommit(list);
        }
    }
    function deskClean(e) {
        var c = root.paperIds.indexOf(String(e.color)) >= 0 ? String(e.color) : "glass";
        var w = Math.max(root.deskMinW, Math.min(root.deskMaxW, Math.round(Number(e.w) || 280)));
        var h = Math.max(root.deskMinH, Math.min(root.deskMaxH, Math.round(Number(e.h) || 300)));
        var sz = ["s", "m", "l"].indexOf(String(e.size)) >= 0 ? String(e.size) : "m";
        return { name: String(e.name), color: c, w: w, h: h,
                 x: Math.max(0, Math.min(root.deskScreenW - w, Math.round(Number(e.x) || 0))),
                 y: Math.max(0, Math.min(root.deskScreenH - Theme.chromeH - 48, Math.round(Number(e.y) || 0))),
                 top: e.top === true,           // floats above windows (off: on the desktop, under them)
                 size: sz };                    // the note's text: s | m | l
    }
    function deskHydrate(t) {
        if (t === root.deskRaw) { deskFile.seen = true; return; }
        var out = [], a = null;
        try { a = JSON.parse(t).notes; } catch (e) { }
        if (!Array.isArray(a)) {      // damaged: what stands on the desktop stays, or the backup comes
            if (deskFile.looked) deskFile.dropped = true; else deskFile.look();
            return;
        }
        for (var i = 0; i < a.length; i++)
            if (a[i] && typeof a[i] === "object" && String(a[i].name || "") !== "") out.push(root.deskClean(a[i]));
        deskFile.seen = true;
        deskFile.dropped = out.length !== a.length;
        root.deskRaw = t;
        root.deskList = out;
    }
    function deskCommit(list) {
        root.deskList = list;
        root.deskRaw = JSON.stringify({ notes: list }, null, 1) + "\n";
        deskFile.save(root.deskRaw);
    }
    // where a new note lands when no spot was given: left of the column, each one a step down and left
    function deskFreeSpot(w, h) {
        var n = root.deskList.length;
        return { x: Math.max(Theme.s8, root.colX0 - w - Theme.s8 - (n % 5) * 28), y: Theme.s10 + (n % 5) * 36 + Math.floor(n / 5) * 12 };
    }
    // Peel note `p` off the pad. gx/gy: where its top-left goes on the screen (undefined = a free spot).
    function noteTearOff(p, gx, gy) {
        if (p < 0 || p >= root.doc.pages.length || root.pageOnDesk(p)) return "";
        var d = root.doc;
        if (d.pages[p] === "") d = StickyModel.pageRename(d, p, StickyModel.DEFAULT_NAME);   // it needs a name to be found again
        // the pad always keeps a note to write on
        var left = 0;
        for (var k = 0; k < d.pages.length; k++) if (k !== p && !(d.pages[k] !== "" && root.deskIndex(d.pages[k]) >= 0)) left++;
        if (left === 0) d = StickyModel.pageAdd(d, "").doc;
        if (d !== root.doc) root.commit(d);
        var nm = String(d.pages[p]), sz = root.deskSizeFor(p), w = sz.w, h = sz.h;
        var at = (gx === undefined || gy === undefined) ? root.deskFreeSpot(w, h) : { x: gx, y: gy };
        var list = root.deskList.slice();
        list.push(root.deskClean({ name: nm, x: at.x, y: at.y, w: w, h: h, color: root.deskNextColor() }));
        root.deskCommit(list);
        return nm;
    }
    function notePutBack(name) {
        var i = root.deskIndex(name);
        if (i < 0) return;
        var list = root.deskList.slice();
        list.splice(i, 1);
        root.deskCommit(list);
        root.selectName(String(name));           // the pad opens on the note that came back
    }
    function notePutBackAll() { if (root.deskList.length) root.deskCommit([]); }
    function deskSet(name, patch) {
        var i = root.deskIndex(name);
        if (i < 0) return;
        var list = root.deskList.slice(), e = root.deskList[i];
        list[i] = root.deskClean({ name: e.name, x: patch.x !== undefined ? patch.x : e.x, y: patch.y !== undefined ? patch.y : e.y,
                                   w: patch.w !== undefined ? patch.w : e.w, h: patch.h !== undefined ? patch.h : e.h,
                                   color: patch.color !== undefined ? patch.color : e.color,
                                   top: patch.top !== undefined ? patch.top : e.top,
                                   size: patch.size !== undefined ? patch.size : e.size });
        root.deskCommit(list);
    }
    function deskRenamed(was, now) {
        var i = root.deskIndex(was);
        if (i < 0 || was === now) return;
        var list = root.deskList.slice(), e = root.deskList[i];
        list[i] = { name: String(now), x: e.x, y: e.y, w: e.w, h: e.h, color: e.color, top: e.top, size: e.size };
        root.deskCommit(list);
    }
    function deskDrop(name) {
        var i = root.deskIndex(name);
        if (i < 0) return;
        var list = root.deskList.slice();
        list.splice(i, 1);
        root.deskCommit(list);
    }
    // a new, empty note straight onto the desktop
    function noteNewOnDesk(gx, gy) {
        var r = StickyModel.pageAdd(root.doc, "");
        root.commit(r.doc);
        return root.noteTearOff(r.page, gx, gy);
    }
    function noteTextOf(p) { return StickyModel.noteText(root.doc, p); }
    // is a point of the screen on the widget column (where a note is dropped to put it back)?
    function overColumn(gx, gy) {
        return win.visible && root.shown("sticky") && gx >= root.colX0 + root.colPad && gx <= root.colX0 + win.width && gy >= root.colY0;
    }

    // ── the ghost: what is being carried, drawn over everything while a note is dragged ────────────────
    // A drag keeps coming to the window it began in, but that window cannot draw outside itself. One
    // click-through overlay (shown only for the length of a drag) draws the carried note at the pointer.
    property bool ghostOn: false
    property string ghostName: ""
    property string ghostColor: "glass"
    property int ghostX: 0
    property int ghostY: 0
    property int ghostW: 280
    property int ghostH: 300
    property bool ghostHome: false          // over the column: letting go puts it back on the pad
    property string ghostWord: ""           // what the chip says while the note is still over the column
    function ghostShow(name, color, gx, gy, w, h) {
        root.ghostName = name; root.ghostColor = color; root.ghostW = w; root.ghostH = h;
        root.ghostX = Math.round(gx); root.ghostY = Math.round(gy);
        root.ghostOn = true;
    }
    function ghostHide() { root.ghostOn = false; root.ghostHome = false; root.ghostWord = ""; }
    // The note held by the pointer: the pointer sits on its top strip, a third of the way along, so the note
    // lands exactly where it is let go. lx / ly are in the column's own coordinates.
    readonly property int tearGrabX: 96
    readonly property int tearGrabY: 17
    // a sensible size for a note fresh off the pad: its lines fit, within reason
    function deskSizeFor(p) {
        var n = StickyModel.rows(root.doc, p, root.showDone).length;
        return { w: 300, h: Math.max(210, Math.min(460, 34 + 8 + (n + 2) * 30 + 28)) };
    }
    // the colour the next note off the pad gets (they take turns, so two notes side by side differ)
    function deskNextColor() { return root.paperOffered[1 + (root.deskList.length % (root.paperOffered.length - 1))]; }
    function noteTearMove(p, lx, ly) {
        var nm = StickyModel.nameAt(root.doc, p), sz = root.deskSizeFor(p);
        root.ghostHome = lx - root.colPad > -Theme.s6;       // still over the column: nothing happens on release
        root.ghostWord = qsTr("Drag it onto the desktop");
        root.ghostShow(nm, root.deskNextColor(), root.colX0 + lx - root.tearGrabX, root.colY0 + ly - root.tearGrabY, sz.w, sz.h);
    }
    function noteTearDrop(p, lx, ly) {
        var out = lx - root.colPad <= -Theme.s6;
        root.ghostHide();
        return out ? root.noteTearOff(p, root.colX0 + lx - root.tearGrabX, root.colY0 + ly - root.tearGrabY) : "";
    }

    // login-speed-1213: a note window is made from StickyNote.qml BY ITS FILE, not written `StickyNote {}`. StickyNote draws with the widget
    // column's own parts (WidgetColumn.T / .Glass / .IconKey), so naming its type here compiled all of WidgetColumn.qml (0.58 s, the
    // biggest single file) before the shell could build anything, even with no note on the desktop. Loaded by URL both compile on Qt's
    // loader thread while the shell is built. A note on the desktop at login holds the curtain (Bus.loginPending) until it is made.
    property Component _noteComp: null
    property var _noteWait: []
    function noteComponent(cb) {
        if (root._noteComp !== null && root._noteComp.status === Component.Ready) { cb(root._noteComp); return; }
        if (root._noteComp !== null && root._noteComp.status === Component.Error) { cb(null); return; }   // r2: a broken file answers "none" at once, never queues for good
        root._noteWait = root._noteWait.concat([cb]);
        if (root._noteComp !== null) return;
        var c = Qt.createComponent("StickyNote.qml", Component.Asynchronous, root);
        root._noteComp = c;
        var fire = function () {
            if (c.status === Component.Loading) return;
            if (c.status === Component.Error) console.warn("[Widgets] StickyNote: " + c.errorString());
            var w = root._noteWait; root._noteWait = [];
            for (var i = 0; i < w.length; i++) w[i](c.status === Component.Ready ? c : null);
        };
        if (c.status === Component.Loading) c.statusChanged.connect(fire); else fire();
    }
    Variants {
        id: deskNotes
        model: root.deskNames
        delegate: Scope {
            id: dn
            required property string modelData
            readonly property string name: dn.modelData
            property var win: null
            property var alive: ({ v: true })              // a plain JS object: still readable in the callback if this delegate is gone
            function caretWhere() { return dn.win ? dn.win.caretWhere() : ""; }
            Component.onCompleted: {
                Bus.loginPending += 1;
                var a = dn.alive, self = dn, md = dn.modelData;
                root.noteComponent(function (c) {
                    if (c !== null && a.v) self.win = c.createObject(self, { modelData: md, host: root });
                    Bus.loginPending = Math.max(0, Bus.loginPending - 1);
                });
            }
            Component.onDestruction: { dn.alive.v = false; if (dn.win) dn.win.destroy(); }
        }
    }
    PanelWindow {
        id: ghostWin
        screen: win.screen
        visible: root.ghostOn
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-widget-note-ghost"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { }                       // nothing here takes a click
        Item {
            x: root.ghostX; y: root.ghostY; width: root.ghostW; height: root.ghostHome ? 44 : root.ghostH
            opacity: 0.90
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; seam: true; lifted: true; floorOn: true; floorAlpha: 0.55 }
            Rectangle {
                anchors.fill: parent; radius: Theme.r2
                color: root.ghostColor === "glass" ? "transparent" : Theme.soften(root.paperColor(root.ghostColor), 0.20)
            }
            // over the column: one line saying what letting go does; on the desktop: the note, and where it lands
            Text {
                x: Theme.s6; y: 0; height: root.ghostHome ? 44 : 34; width: parent.width - 2 * Theme.s6
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                text: root.ghostHome ? (root.ghostWord !== "" ? root.ghostWord : qsTr("Let go: back on the pad")) : root.ghostName
                color: Theme.swText; elide: Text.ElideRight
                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                renderType: Theme.textCrisp
            }
            Rectangle {
                visible: !root.ghostHome
                x: Theme.s5; y: 34 - Theme.hair; width: parent.width - 2 * Theme.s5; height: Theme.hair
                color: Theme.soften(Theme.swText, 0.25)
            }
            Text {
                visible: !root.ghostHome
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s6 }
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Let go to put the note here")
                color: Theme.swBody
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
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
    property bool calRead: false          // the calendar has answered; `calFailed`: its last answer could not be used
    property bool calFailed: false
    property double calReadAt: 0
    function calRefresh() {
        var t = root.now, a = new Date(t.getFullYear(), t.getMonth(), 1), b = new Date(t.getFullYear(), t.getMonth(), t.getDate() + 46);
        calProc.command = ["python3", Quickshell.shellPath("calendar-io.py"), "range", root.iso(a), root.iso(b)];
        if (calProc.running) { calProc.again = true; calProc.running = false; } else calProc.running = true;
        calLate.restart();
    }
    Process {
        id: calProc
        property bool again: false            // stopped only to be asked anew: that end is no answer
        property var got: null
        stdout: StdioCollector {
            onStreamFinished: {
                try { calProc.got = JSON.parse(String(this.text)); } catch (e) { calProc.got = null; }
                if (calProc.got && Array.isArray(calProc.got.events)) root.calEvents = calProc.got.events;      // else: keep what is on show
                else calProc.got = null;
            }
        }
        onRunningChanged: if (!calProc.running) Qt.callLater(calProc.ended)
        function ended() {
            if (calProc.running) return;
            if (calProc.again) { calProc.again = false; calProc.got = null; calProc.running = true; return; }
            calLate.stop();
            root.calFailed = calProc.got === null;
            if (!root.calFailed) { root.calRead = true; root.calReadAt = Date.now(); }
            calProc.got = null;
        }
    }
    property int calPatience: 20000
    Timer { id: calLate; interval: root.calPatience; onTriggered: calProc.running = false }      // a helper that says nothing is stopped, and that is a failure
    // when the card appears, every 5 minutes, when the Calendar window closes, and when agenda.json changes
    Timer {
        running: root.on("calendar") && !root.unseen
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
            // density pass (D6): three rows of the day's schedule, three of what is coming up; the model's
            // own dayMore / dayEarlier / upMore counts carry the rest onto the section headers.
            fmt: Prefs.timeFmt, w: root.calWords, dayMax: 3, upLimit: 6 });
    }

    // ══ WEATHER — a view of forecast-io.py's cache, never a fetcher of its own ═══════════════════════
    property var fx: null
    property bool wxFailed: false         // the last question to the forecast's owner ended badly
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
        var tone = a.level === "warning" ? Theme.dangerMi : (a.level === "watch" || a.level === "advisory") ? Theme.swGoldGlow : Theme.textSoft;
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
        onExited: code => { wxKick.force = false; root.wxFailed = code !== 0; wxFile.reload(); }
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
    // "My location": the first saved place follows this computer. Asked 40 s after start, every 30 minutes,
    // and again when Wi-Fi reconnects (travel). weather-io.py does nothing when the switch is off; the
    // cache then follows through the weather.json watcher above, so the card, the app and the lock agree.
    Process {
        id: wxLocate
        command: ["python3", Quickshell.shellPath("weather-io.py"), "locate"]
    }
    Timer {
        id: wxLocateTimer
        running: !root.noFetch && !root.unseen && (root.on("weather") || root.on("clock"))
        interval: 30 * 60 * 1000; repeat: true
        onTriggered: if (!wxLocate.running) wxLocate.running = true
    }
    Timer {
        id: wxLocateFirst
        running: !root.noFetch && !root.unseen && (root.on("weather") || root.on("clock"))
        interval: 40000; repeat: false
        onTriggered: if (!wxLocate.running) wxLocate.running = true
    }
    Connections {
        target: LinkWatch
        function onWifiStateChanged() { wxLocateSoon.restart(); }
    }
    Timer { id: wxLocateSoon; interval: 12000; repeat: false; onTriggered: if (!root.noFetch && !wxLocate.running) wxLocate.running = true }

    // Nothing to show yet (first start, no network): look again every 5 s; stops with the first data.
    Timer {
        running: root.on("weather") && !root.wxHas && !root.unseen
        interval: 5000; repeat: true
        onTriggered: wxFile.reload()
    }
    // Once a minute while shown: is the cache stale enough to ask its owner for a new copy?
    Timer {
        running: (root.on("weather") || root.on("clock")) && !root.unseen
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
        running: root.on("nowplaying") && MediaSource.playing && root.live
        interval: 1000; repeat: true; triggeredOnStart: true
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
        for (var i = 0; i < ps.length; i++) out.push({ name: root.mpPlayerName(ps[i]), title: (ps[i].trackTitle || "").substring(0, 512), playing: ps[i].isPlaying === true });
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
        running: root.on("nowplaying") && MediaSource.hasPlayer && !root.unseen && !root.coveredLong
        interval: root.mpIpc.alive === true ? 2500 : 8000
        repeat: true; triggeredOnStart: true
        onTriggered: if (!mpStat.running) mpStat.running = true
    }
    readonly property bool mpQueueKnown: {
        var s = root.mpIpc;
        if (!MediaSource.hasPlayer || s.alive !== true || s.idle === true || !(s.count > 0) || !(s.index >= 0)) return false;
        return /mpv|^Media$/i.test(MediaSource.sourceLabel) || (MediaSource.title.length > 0 && String(s.title || "") === MediaSource.title);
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

    // ══ PHOTOS — one picture of the library a day (WidgetPhotos.qml asks the Photos helper once a day and on a change) ═
    // It starts with the board's first showing and then stays through a lock: the picture is not chosen anew at every unlock.
    property bool photosGo: false
    onUpChanged: if (root.up) root.photosGo = true
    WidgetPhotos {
        id: photos
        on: root.photosGo && root.shown("photos")
        now: root.now
    }
    readonly property var photoDay: photos
    // the very first pictures make the library's folder, and with it the file that is watched: look again when Photos closes
    Connections {
        target: Bus
        function onViewerOpenChanged() { if (!Bus.viewerOpen && photos.on && photos.face !== "read") photos.refresh(); }
    }

    // ══ THE WINDOW ═══════════════════════════════════════════════════════════════════════════════════
    // Right edge of the desktop's screen, where the board always sat (the desktop icons own the left). P1-T5:
    // that is the first screen that is not the TV (Prefs.deskScreen); it was `Quickshell.screens[0]`, so with a
    // TV that enumerated first the board opened on the TV.
    // One gutter (s8) from the top, the right edge and the bar's reserved zone. `Theme.chromeH` IS the
    // zone `Bar.qml` reserves, so the clearance follows the bar if it ever changes.
    PanelWindow {
        id: win
        screen: Prefs.deskScreen
        // Q-010f: an unplugged screen closes this surface; the keeper shows it again (until then `live` is false,
        // so every card's clock and poll would have stopped for good)
        SurfaceKeeper { id: winKeep; window: win }
        visible: winKeep.gen >= 0 && root.shownSlugs.length > 0
        anchors { top: true; right: true }
        // the new styles have the screen's edge to themselves, from the top down to the bar: their gutters are in the column
        readonly property int gutter: root.colPad > 0 ? 0 : Theme.s8
        margins { top: win.gutter; right: win.gutter }
        implicitWidth: root.colPad > 0 ? root.column.width : Theme.wWidget
        implicitHeight: Math.max(Theme.s12, (win.screen ? win.screen.height : 0) - Theme.chromeH - 2 * win.gutter)
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Bottom
        // matches the compositor's `^(nyxus-widget-.*)` layer rule (order 10, above the desktop icons)
        WlrLayershell.namespace: "nyxus-widget-column"
        WlrLayershell.keyboardFocus: (column && (column.editing || column.stickyHover)) ? WlrKeyboardFocus.OnDemand
                                                                           : WlrKeyboardFocus.None
        // The cards' extent only: below a short stream the wallpaper takes the click.
        mask: Region {
            x: root.colPad > 0 ? root.column.inputLeft || 0 : 0
            y: column ? Math.floor(column.inputTop) : 0
            width: root.colPad > 0 ? root.column.inputWidth || Theme.wWidget : column ? column.width : 0
            height: column ? Math.max(0, Math.ceil(column.inputBottom) - Math.floor(column.inputTop)) : 0
        }

        // tell the bar's fog where the cards are (BarSeam, the widget column hole): one process, one singleton
        Binding { target: BarGeo; property: "colScreen"; value: win.screen }
        Binding { target: BarGeo; property: "colOn"; value: win.visible && !!column && column.inputBottom > column.inputTop + 1 }
        Binding { target: BarGeo; property: "colW"; value: root.colPad > 0 ? Theme.wWidget : win.width }
        Binding { target: BarGeo; property: "colRight"; value: root.colPad > 0 ? Theme.s8 : win.margins.right }
        Binding { target: BarGeo; property: "colBottom"
                  value: win.screen && column ? win.screen.height - win.margins.top - column.inputBottom : 0 }
        // login-speed-1213: the column is loaded BY ITS FILE, not written `WidgetColumn {}`. Quickshell's `qs:` URLs keep Qt's compiled-QML
        // disk cache off, so every start compiles from source, and this one file was 0.58 s of the 1.5 s spent compiling before the shell
        // could build anything (qmlprofiler, fence). Named here it compiles on Qt's loader thread WHILE the rest of the shell is built and
        // its windows put up; it is then built at once (not asynchronous), and the login curtain waits for its first frames
        // (Bus.loginPending), so it never appears after the lift. `column` (below, on root) is null until then: every use checks it.
        Loader {
            id: colLd
            anchors.right: parent.right            // at the edge from its first frame, also while the window is still the last style's
            readonly property string wants: root.style
            readonly property var files: ({ classic: "WidgetColumn.qml", open: "WidgetOpen.qml", board: "WidgetBoard.qml" })
            property string making: ""
            property bool pending: false
            property int frames: 0
            // Compiled first, asynchronously (Qt.createComponent … Asynchronous); only then handed to the Loader, which finds it compiled and
            // builds it at once. setSource on its own would compile it right there, synchronously, holding the whole shell's build
            // (fence: the GUI thread stood idle 0.64 s waiting for it).
            property Component prep: null
            Component.onCompleted: {
                colLd.pending = true; Bus.loginPending += 1;
                colLd.make(colLd.wants);
            }
            onWantsChanged: if (colLd.prep !== null) colLd.make(colLd.wants)
            // the column on show stays until the new one is compiled
            function make(style) {
                if (style === root.wears) { colLd.making = ""; return; }       // back to the one on show before the other was ready
                if (style === colLd.making) return;
                colLd.making = style;
                colLd.prep = Qt.createComponent(colLd.files[style], Component.Asynchronous, colLd);
                if (colLd.prep.status === Component.Loading) colLd.prep.statusChanged.connect(colLd.place); else colLd.place();
            }
            function place() {
                if (colLd.prep === null || colLd.prep.status === Component.Loading || colLd.making === "") return;
                var style = colLd.making, was = root.wears;
                colLd.making = "";
                if (colLd.prep.status === Component.Error) {
                    console.warn("[Widgets] the widget column did not load: " + colLd.prep.errorString());
                    if (style !== "classic" && was === "") colLd.make("classic"); else colLd.done();      // widgets that work, before the style that was picked
                    return;
                }
                if (was !== "" && root.noteSavePending) root.noteSaveNow();
                root.wears = style;
                colLd.setSource(colLd.files[style], { host: root, slugs: root.shownSlugs, order: root.order,
                                                      dimmed: Bus.flyoutOpen, height: win.height });
            }
            function done() { if (colLd.pending) { colLd.pending = false; Bus.loginPending = Math.max(0, Bus.loginPending - 1); } }
            onStatusChanged: {
                if (colLd.status === Loader.Error) { console.warn("[Widgets] the widget column did not load"); colLd.done(); }
                else if (colLd.status === Loader.Ready && !win.visible) colLd.done();   // nothing to draw: no frame will come
            }
            Component.onDestruction: colLd.done()
        }
        Connections {
            target: (colLd.pending && colLd.status === Loader.Ready) ? colLd.Window.window : null
            function onFrameSwapped() { colLd.frames += 1; colLd.done(); }      // the first frame after it was built shows it
        }
        Timer { interval: 1500; running: colLd.pending && colLd.status === Loader.Ready; onTriggered: colLd.done() }   // a frame never came: never hold the curtain
        Binding { target: colLd.item; property: "height"; value: win.height; when: colLd.item !== null; restoreMode: Binding.RestoreNone }
        Binding { target: colLd.item; property: "slugs"; value: root.shownSlugs; when: colLd.item !== null; restoreMode: Binding.RestoreNone }
        Binding { target: colLd.item; property: "order"; value: root.order; when: colLd.item !== null; restoreMode: Binding.RestoreNone }
        // the flyout opens at this edge: the cards step back behind it (owner 2026-09-07)
        Binding { target: colLd.item; property: "dimmed"; value: Bus.flyoutOpen; when: colLd.item !== null; restoreMode: Binding.RestoreNone }

        // Same door as Clock / Start: OnDemand lets the compositor give this layer keys; the grab takes
        // them from the focused window while the note's line has the caret.
        HyprlandFocusGrab {
            windows: [win]
            active: !!column && column.editing
        }
    }
}
