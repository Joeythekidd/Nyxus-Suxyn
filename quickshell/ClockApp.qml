pragma ComponentBehavior: Bound
// Nyxus Suxyn — CLOCK. Phase 10 deep rebuild (2026-11-30): World clock · Alarms · Timers · Stopwatch · Focus,
// in the app family (rail + toolbar + rows on the shell's slab), every interaction a real OS clock has.
// Reference set: Windows Clock, macOS Clock, GNOME Clocks.
//
// ONE STORE, NOT TWO. Alarms and timers live in the Reminders singleton (Reminders.qml), which fires them
// whether this window is open or not — the bar clock, the Clock widget, the Calendar and the toasts all read
// the same items. This window only shows and edits them. Phase 10 added two timer fields to that store
// (`dur`, `left`) so a timer can be paused, resumed, extended and restarted; everything else is unchanged.
// clock.json (clock-io.py) keeps what belongs to the window: the world-clock zones (their ORDER is the
// widget's order too), city labels, saved timer presets, the Focus settings, its daily log and a running
// Focus session, so a session survives a shell restart.
//
// FOCUS chains its phases off `Reminders.fired`: this window object lives as long as the shell (shell.qml
// instantiates it once), so a work block that ends with the window shut still starts its break.
//
// KEYS (also on the ? sheet): Ctrl+1..5 pages · N new (city / alarm / timer) · Up/Down select · Enter open /
// edit / start · Space toggle / start / pause · Delete remove (with Undo) · Alt+Up/Down reorder cities ·
// [ ] shift the compare hours, 0 resets · stopwatch: Space start/stop, L lap, R reset, Ctrl+C copy laps ·
// focus: Space start/pause, S skip · a ringing alarm: Enter dismiss, Z snooze.
//
// Sounds are never played here except by the person pressing Preview (Sys.playSound, the UI-sound path).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "./appkit"
import "./storekit"
import "ClockWorld.js" as CW

AppWindow {
    id: win

    titleText: qsTr("Clock")
    iconName: "nyxus-clock"
    subtitleText: win.fileErr !== "" ? qsTr("Your changes are not being saved") : win.localDateText
    open: Bus.clockAppOpen
    onDismissed: Bus.clockAppOpen = false
    implicitWidth: 980
    implicitHeight: 640
    minimumSize: Qt.size(760, 560)
    sizeKey: "nyxus-clock-980"          // the old key may still hold a 760 x 600 size

    // ══ state ══════════════════════════════════════════════════════════════
    property string page: "world"
    readonly property var pageList: [
        { key: "world", label: qsTr("World clock"), icon: "globe" },
        { key: "alarms", label: qsTr("Alarms"), icon: "bell" },
        { key: "timers", label: qsTr("Timers"), icon: "clock" },
        { key: "stopwatch", label: qsTr("Stopwatch"), icon: "play" },
        { key: "focus", label: qsTr("Focus"), icon: "bolt" }
    ]
    property double nowMs: Date.now()
    // the MODELS (city rows, the week chart) follow the minute, not the 250 ms face tick, so their delegates
    // are not rebuilt four times a second (a drag or a hover would be torn down mid-gesture)
    property double minuteMs: Date.now()
    readonly property date now: new Date(win.nowMs)
    readonly property string fmt: Prefs.timeFmt
    readonly property bool h12: /ap/i.test(win.fmt)
    readonly property string localDateText: Qt.formatDate(win.now, "dddd d MMMM yyyy")

    // world
    property var zones: ["UTC", "America/New_York", "Europe/London", "Asia/Tokyo"]
    property var labels: ({})
    property var zoneBase: []           // [{zone, city, utc, abbr}] from clock-io.py `times`
    property var allZones: []           // every IANA zone, for the add-a-city suggestions
    property int compareMin: 0          // the "compare times" offset, -720 .. +720
    property int worldSel: -1
    property string zoneDraft: ""
    property int sugSel: 0
    property string localAbbr: ""
    // alarms + timers (the store)
    readonly property var alarms: (Reminders.items, Reminders.alarmList())
    readonly property int alarmsOn: win.alarms.filter(function (a) { return !a.done; }).length
    readonly property var timers: (Reminders.items, Reminders.timerList(true))
    readonly property var runningTimers: win.timers.filter(function (t) { return !t.done; })
    readonly property var ringing: Reminders.ringing
    property int alarmSel: -1
    // the selected timer, held by ID: pausing moves a timer to the end of the list, an index would slide
    property string timerSelId: ""
    readonly property int timerSel: { for (var i = 0; i < win.timers.length; i++) if (win.timers[i].id === win.timerSelId) return i; return -1; }
    property var presets: []            // saved timer presets: [{sec, label}]
    readonly property var quickPresets: [60, 180, 300, 600, 900, 1500, 1800, 2700, 3600]
    property int newH: 0
    property int newM: 5
    property int newS: 0
    property string newLabel: ""
    // stopwatch (in memory: it lives as long as the shell does)
    property bool swRun: false
    // AppSlot: a focus session chains its phases from here and a running (or stopped, not reset) stopwatch lives here
    // (alarms and countdown timers are in the Reminders singleton, which fires them with no window; they are not lost with this one)
    readonly property bool keepAlive: win.focusRun !== null || win.swRun || win.swAcc > 0 || win.laps.length > 0
    // AppSlot: an alarm or timer being written, a city half typed, a ringing alarm waiting for its answer
    readonly property bool unsavedWork: win.edOpen || win.zoneDraft !== "" || win.newLabel !== "" || win.ringing.length > 0 || win.unsaved
    property bool slotReady: false           // clock.json has been read
    property bool pageAsked: false           // a page was picked before that: the saved one must not take its place
    onPageChanged: win.pageAsked = true
    property double swBase: 0
    property double swAcc: 0
    property var laps: []               // [{n, lap, total}] newest first
    property double swNow: Date.now()
    // focus
    property var focus: ({ work: 25, short: 5, long: 15, every: 4, rounds: 4, dnd: true, auto: true, chime: true })
    // what a focus setting is when the settings store has no key for it (the same values as above and as the
    // defaults on Settings > Date & time; tests/test_t0049_d3_live.py holds the three together)
    readonly property var focusDefaults: ({ work: 25, short: 5, long: 15, every: 4, rounds: 4, dnd: true, auto: true, chime: true })
    property var focusLog: ({})         // { "2026-11-30": minutes }
    property var focusSessions: ({})    // { "2026-12-02": [{ t: start ms, min, ok: finished }] }  (14 days)
    property var focusRun: null         // { phase: work|short|long, round, rounds, id, dndWas }
    // removal undo (one level, like a toast's Undo)
    property var undo: null             // { kind, text, data }
    property string flash: ""

    // ══ helpers ════════════════════════════════════════════════════════════
    function pad(n) { return (n < 10 ? "0" : "") + n; }
    // the big numerals without the AM/PM (drawn smaller beside them): "6:30" / "21:00"
    function bigTime(d) { var h = d.getHours(); return win.h12 ? ((h % 12) || 12) + ":" + win.pad(d.getMinutes()) : win.pad(h) + ":" + win.pad(d.getMinutes()); }
    function clockText(h, m) { return CW.fmtTime(h, m, win.fmt); }
    function hms(sec) {
        sec = Math.max(0, Math.round(sec));
        var h = Math.floor(sec / 3600), m = Math.floor(sec / 60) % 60, s = sec % 60;
        return h > 0 ? h + ":" + win.pad(m) + ":" + win.pad(s) : win.pad(m) + ":" + win.pad(s);
    }
    function swFmt(ms) {
        var cs = Math.floor(ms / 10), c = cs % 100, s = Math.floor(cs / 100) % 60, m = Math.floor(cs / 6000) % 60, h = Math.floor(cs / 360000);
        return (h > 0 ? h + ":" : "") + win.pad(m) + ":" + win.pad(s) + "." + win.pad(c);
    }
    function durWords(ms) {
        var mins = Math.max(0, Math.round(ms / 60000));
        if (mins < 1) return qsTr("under a minute");
        var d = Math.floor(mins / 1440), h = Math.floor(mins / 60) % 24, m = mins % 60, out = [];
        if (d) out.push(qsTr("%1 d").arg(d));
        if (h) out.push(qsTr("%1 h").arg(h));
        if (m && !d) out.push(qsTr("%1 min").arg(m));
        return out.join(" ");
    }
    // the same span in the fewest letters, for the pill: "2d 4h", "6h 14m", "14m", and in the last minute the seconds. Minutes are
    // rounded as durWords rounds them, so the pill and the sentence on the alarm's own row never disagree.
    function shortDur(ms) {
        if (ms < 60000) return qsTr("%1s").arg(Math.max(0, Math.min(59, Math.ceil(ms / 1000))));
        var mins = Math.round(ms / 60000), d = Math.floor(mins / 1440), h = Math.floor(mins / 60) % 24, m = mins % 60;
        if (d) return h ? qsTr("%1d %2h").arg(d).arg(h) : qsTr("%1d").arg(d);
        if (h) return m ? qsTr("%1h %2m").arg(h).arg(m) : qsTr("%1h").arg(h);
        return qsTr("%1m").arg(m);
    }
    // how far round its minute a countdown is: the hand turns clockwise and stands at twelve when the seconds read 00
    function secondOf(leftMs) { return (60 - Math.round(leftMs / 1000) % 60) % 60; }
    function say(s) { win.flash = s; flashT.restart(); }
    Timer { id: flashT; interval: 3200; onTriggered: win.flash = "" }
    function copyText(s) { Run.copy(s, function () { win.say(qsTr("Copied")); }, function (why) { win.say(qsTr("Couldn't copy — %1").arg(why)); }); }
    function dayKey(d) { return d.getFullYear() + "-" + win.pad(d.getMonth() + 1) + "-" + win.pad(d.getDate()); }

    // ── persistence (clock.json through clock-io.py; save() merges, so nothing else in the file is lost) ──
    function io() { return Quickshell.shellPath("clock-io.py"); }
    // T-0148: while the file can not be read, what stands here is NOT what is in it. A save then sends what it started
    // from as well (`base`), and the helper puts only the changes on top of the file, once it can be read again.
    property bool fileHeld: false       // the file has been read: what stands here includes what is in it
    property var fileBase: null         // before that: what the window started from
    property string fileErr: ""         // why nothing is saved right now
    property bool unsaved: false        // a save was refused, and is tried again
    property string fileTold: ""
    function fileState() {
        return { zones: win.zones, labels: win.labels, presets: win.presets, focus: win.focus,
                 focusLog: win.focusLog, focusSessions: win.focusSessions, focusRun: win.focusRun, page: win.page };
    }
    function persist() {
        if (saveProc.running) { persistSoon.restart(); return; }        // a save on its way is never cut off
        saveProc.sent = win.fileState();
        saveProc.command = ["python3", win.io(), "save", JSON.stringify(win.fileHeld ? saveProc.sent : Object.assign({ base: win.fileBase }, saveProc.sent))];
        saveProc.running = true;
    }
    function saved(j) {
        win.unsaved = !j.ok;
        win.fileErr = j.ok ? "" : (j.error || qsTr("No answer from the clock helper."));
        if (j.ok) {
            win.fileTold = "";
            if (!win.fileHeld) { win.fileBase = saveProc.sent; win.load(); }
        } else if (win.fileTold !== win.fileErr) {
            win.fileTold = win.fileErr;                 // once, not with every click
            if (win.visible) win.tell(qsTr("Could not save"), win.fileErr, null);
            else Sys.announce(qsTr("Could not save"), win.fileErr, "Clock", "alert", true, false);
        }
    }
    function tell(title, body, onOk) {
        ask.show({ title: title, body: body, choices: onOk ? [{ id: "ok", label: qsTr("Got it") }] : [],
                   defaultId: onOk ? "ok" : "", cancelLabel: onOk ? qsTr("Remind me later") : qsTr("OK") },
                 function (id) { if (id === "ok" && onOk) onOk(); });
    }
    function showNotices(list) {
        if (!list || !list.length || !win.visible || ask.shown) return;
        var paths = list.map(function (n) { return n.file; });
        var closed = paths.every(function (p) { return p.indexOf(".unreadable-") >= 0; });
        if (closed) win.fileTold = win.fileErr;
        win.tell(closed ? qsTr("A saved file could not be read") : qsTr("A saved file was damaged"),
                 list.map(function (n) { return n.text; }).join("\n\n"),
                 function () { Quickshell.execDetached(["python3", win.io(), "ack-notices"].concat(paths)); });
    }
    Timer { id: persistSoon; interval: 400; onTriggered: win.persist() }
    Timer { interval: 15000; repeat: true; running: win.fileErr !== "" && (win.visible || win.unsaved); onTriggered: if (win.unsaved) win.persist(); else win.load() }
    function load() {
        if (loadProc.running) return;
        // what stands here goes along once it is known to be right: should the file be damaged, it is newer than any backup
        loadProc.command = ["python3", win.io(), "load"].concat(win.fileHeld ? [JSON.stringify(win.fileState())] : []);
        loadProc.running = true;
    }
    function refreshTimes() {
        timesProc.command = ["python3", win.io(), "times"].concat(win.zones);
        timesProc.running = false;
        timesProc.running = true;
    }

    // ══ WORLD ══════════════════════════════════════════════════════════════
    readonly property int localOff: -win.now.getTimezoneOffset()
    readonly property var cities: {
        var out = [], base = {}, t = win.minuteMs + win.compareMin * 60000;
        for (var i = 0; i < win.zoneBase.length; i++) base[win.zoneBase[i].zone] = win.zoneBase[i];
        var here = new Date(t);
        for (var j = 0; j < win.zones.length; j++) {
            var z = win.zones[j], b = base[z];
            if (!b) continue;
            var d = new Date(t + b.utc * 60000), h = d.getUTCHours(), m = d.getUTCMinutes();
            var dayDiff = Math.round((Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate())
                - Date.UTC(here.getFullYear(), here.getMonth(), here.getDate())) / 86400000);
            out.push({
                zone: z, city: win.labels[z] || b.city, real: b.city, abbr: b.abbr || "", utc: b.utc,
                h: h, m: m, time: win.clockText(h, m),
                rel: dayDiff === 0 ? qsTr("Today") : dayDiff === 1 ? qsTr("Tomorrow") : dayDiff === -1 ? qsTr("Yesterday") : (dayDiff > 0 ? "+" : "") + dayDiff + qsTr(" d"),
                date: Qt.formatDate(new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()), "ddd d MMM"),
                diff: CW.offsetText(b.utc - win.localOff, qsTr("Same time")),
                utcLabel: CW.utcLabel(b.utc),
                frac: (h * 60 + m) / 1440,
                night: h < 6 || h >= 20, dusk: (h >= 18 && h < 20) || (h >= 6 && h < 8),
                sky: h < 6 || h >= 20 ? qsTr("Night") : h < 8 ? qsTr("Dawn") : h < 18 ? qsTr("Day") : qsTr("Dusk")
            });
        }
        return out;
    }
    // ── clock-world-1212: the World page as a planner. Every city's day is drawn on YOUR clock (ClockDayLine), so the
    // rows share one axis; these say where that axis sits, which moment is in question, and when everyone is up. ──
    readonly property real bandK: Theme.mxBleed ? 0.34 : 0.42      // how much of a row the city's name takes
    function bandX(w) { return w * win.bandK + Theme.s7 + 40; }
    function bandW(w) { return Math.max(60, w - win.bandX(w) - 150); }
    readonly property real planAt: { var d = new Date(win.minuteMs + win.compareMin * 60000); return (d.getHours() * 60 + d.getMinutes()) / 1440; }
    // the stretches of your day when you and every city on the list are up (8:00 to 22:00, each by its own clock)
    readonly property var planSpans: {
        var offs = [0], out = [], start = -1;
        for (var i = 0; i < win.cities.length; i++) offs.push(win.cities[i].utc - win.localOff);
        for (var s = 0; s <= 96; s++) {
            var ok = s < 96;
            for (var j = 0; ok && j < offs.length; j++) {
                var m = (((s * 15 + offs[j]) % 1440) + 1440) % 1440;
                if (m < 480 || m >= 1320) ok = false;
            }
            if (ok && start < 0) start = s;
            if (!ok && start >= 0) { out.push([start / 96, s / 96]); start = -1; }
        }
        return out;
    }
    readonly property string planText: {
        if (win.planSpans.length === 0) return qsTr("No hour when everyone is up");
        var b = win.planSpans[0];
        for (var i = 1; i < win.planSpans.length; i++) if (win.planSpans[i][1] - win.planSpans[i][0] > b[1] - b[0]) b = win.planSpans[i];
        var t = function (f) { var m = Math.round(f * 1440) % 1440; return win.clockText(Math.floor(m / 60), m % 60); };
        return qsTr("Everyone is up %1 – %2").arg(t(b[0])).arg(t(b[1]));
    }
    function setZones(z) { win.zones = z; persistSoon.restart(); win.refreshTimes(); }
    function addZone(z) {
        z = String(z || "").trim();
        if (!z.length) return;
        if (win.zones.indexOf(z) >= 0) { win.say(qsTr("%1 is already on the list").arg(z)); return; }
        win.setZones(win.zones.concat([z]));
        win.zoneDraft = ""; zoneField.text = ""; win.sugSel = 0;
        win.worldSel = win.zones.length - 1;
        win.say(qsTr("Added %1").arg(z.split("/").pop().replace(/_/g, " ")));
    }
    function removeZone(z) {
        var i = win.zones.indexOf(z);
        if (i < 0) return;
        win.undo = { kind: "zone", text: qsTr("Removed %1").arg((win.labels[z] || z.split("/").pop()).replace(/_/g, " ")), data: { zone: z, at: i } };
        undoT.restart();
        win.setZones(win.zones.filter(function (x) { return x !== z; }));
        win.worldSel = Math.min(win.worldSel, win.zones.length - 1);
    }
    function moveZone(from, to) {
        if (from < 0 || from >= win.zones.length) return;
        to = Math.max(0, Math.min(win.zones.length - 1, to));
        if (to === from) return;
        var z = win.zones.slice(), x = z.splice(from, 1)[0];
        z.splice(to, 0, x);
        win.setZones(z);
        win.worldSel = to;
    }
    function renameZone(z, label) {
        var l = Object.assign({}, win.labels);
        if (String(label || "").trim().length) l[z] = String(label).trim(); else delete l[z];
        win.labels = l;
        persistSoon.restart();
    }
    // the suggestions draw our own font tag round names from the zone list: the names go in as words, never as tags
    function esc(t) { return String(t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    readonly property var suggestions: {
        var q = win.zoneDraft.trim().toLowerCase();
        if (q.length < 2) return [];
        var out = [];
        for (var i = 0; i < win.allZones.length && out.length < 7; i++) {
            var a = win.allZones[i];
            if (win.zones.indexOf(a.zone) >= 0) continue;
            if (a.city.toLowerCase().indexOf(q) === 0) out.push(a);
        }
        for (var j = 0; j < win.allZones.length && out.length < 7; j++) {
            var b = win.allZones[j];
            if (win.zones.indexOf(b.zone) >= 0 || out.indexOf(b) >= 0) continue;
            if (b.zone.toLowerCase().replace(/_/g, " ").indexOf(q) >= 0) out.push(b);
        }
        return out;
    }
    function cityMenu(c, i) {
        win.worldSel = i;
        Menu.openAtPointer([
            { label: qsTr("Copy time"), icon: "copy", action: function () { win.copyText(c.city + " " + c.time + " (" + c.rel + ", " + c.utcLabel + ")"); } },
            { label: qsTr("Rename…"), icon: "pen", action: function () { win.askRename("zone", c.zone, win.labels[c.zone] || ""); } },
            { separator: true },
            { label: qsTr("Move up"), icon: "up", hint: "Alt+Up", action: function () { win.moveZone(i, i - 1); } },
            { label: qsTr("Move down"), icon: "down", hint: "Alt+Down", action: function () { win.moveZone(i, i + 1); } },
            { label: qsTr("Move to top"), icon: "up", action: function () { win.moveZone(i, 0); } },
            { separator: true },
            { label: qsTr("Remove"), icon: "trash", hint: "Del", action: function () { win.removeZone(c.zone); } }
        ].filter(function (r) { return !(r.icon === "up" && i === 0) && !(r.icon === "down" && i === win.zones.length - 1); }),
        null, c.city, 0, 0);
    }
    // drag to reorder: the row being dragged and how far it has moved
    property int dragFrom: -1
    property real dragDy: 0
    readonly property int cityH: 64

    // ══ ALARMS ═════════════════════════════════════════════════════════════
    // the next ring of an item (honours a skipped occurrence: lastFired in the future)
    function nextRing(a) {
        if (!a || a.done) return -1;
        var bound = Math.max(win.nowMs, a.lastFired ? a.lastFired + 20000 : 0);
        var o = Reminders._occ(a, bound);
        if (a.snoozeTs && a.snoozeTs > win.nowMs && (o < 0 || a.snoozeTs < o)) o = a.snoozeTs;
        return o;
    }
    readonly property var nextAlarm: {
        var best = null, bt = -1;
        for (var i = 0; i < win.alarms.length; i++) {
            var t = win.nextRing(win.alarms[i]);
            if (t >= 0 && (bt < 0 || t < bt)) { bt = t; best = win.alarms[i]; }
        }
        return best ? { a: best, ts: bt } : null;
    }
    // the pill's tap: the Alarms page, with that alarm picked and in view
    function showNextAlarm() {
        if (!win.nextAlarm) return;
        var id = win.nextAlarm.a.id;
        win.page = "alarms";
        persistSoon.restart();
        for (var i = 0; i < win.alarms.length; i++) if (win.alarms[i].id === id) win.alarmSel = i;
        var row = 74 + Theme.s2;
        alFlick.contentY = Math.max(0, Math.min(alFlick.contentHeight - alFlick.height, win.alarmSel * row - (alFlick.height - row) / 2));
        win.takeKeys();
    }
    // ── clock-world-1212: what the Alarms page's day ring and week draw (ClockAlarmDay) ──
    readonly property var alarmDay: {
        var out = [];
        for (var i = 0; i < win.alarms.length; i++) {
            var d = new Date(win.alarms[i].ts);
            out.push({ f: (d.getHours() * 60 + d.getMinutes()) / 1440, on: !win.alarms[i].done });
        }
        return out;
    }
    readonly property var alarmWeek: {
        var out = [], t = new Date(win.minuteMs), y = t.getFullYear(), mo = t.getMonth(), dd = t.getDate();
        for (var i = 0; i < 7; i++) {
            var fs = [];
            for (var k = 0; k < win.alarms.length; k++) {
                var a = win.alarms[k];
                if (a.done || !Reminders.occursOnDay(a, y, mo, dd + i)) continue;
                var d = new Date(a.ts);
                fs.push((d.getHours() * 60 + d.getMinutes()) / 1440);
            }
            out.push({ name: Qt.formatDate(new Date(y, mo, dd + i), "ddd"), today: i === 0, fs: fs });
        }
        return out;
    }
    function repeatText(a) {
        var d = a.days || [];
        if (a.recur === "none") return qsTr("Once");
        if (a.recur === "daily" || d.length === 7) return qsTr("Every day");
        if (a.recur === "weekly" && d.length) {
            var s = d.slice().sort().join(",");
            if (s === "0,1,2,3,4") return qsTr("Weekdays");
            if (s === "5,6") return qsTr("Weekends");
            var names = [qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat"), qsTr("Sun")];
            return d.slice().sort().map(function (k) { return names[k]; }).join(" ");
        }
        return qsTr("Weekly");
    }
    function soundName(k) { return k && k.length ? String(k).replace(/-/g, " ") : qsTr("Default chime"); }
    function nextAt(h, m, days, once) {
        var n = new Date(win.nowMs);
        for (var i = 0; i < 9; i++) {
            var c = new Date(n.getFullYear(), n.getMonth(), n.getDate() + i, h, m, 0, 0);
            if (c.getTime() <= n.getTime()) continue;
            if (!once && days.length && days.indexOf((c.getDay() + 6) % 7) < 0) continue;
            return c.getTime();
        }
        return new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1, h, m, 0, 0).getTime();
    }
    // the editor (a sheet): id "" = a new alarm
    property bool edOpen: false
    property string edId: ""
    property int edH: 7
    property int edM: 0
    property string edLabel: ""
    property string edRepeat: "daily"   // once | daily | weekdays | weekends | custom
    property var edDays: []
    property int edSound: 0
    function editAlarm(a) {
        if (a) {
            var d = new Date(a.ts);
            win.edId = a.id; win.edH = d.getHours(); win.edM = d.getMinutes(); win.edLabel = a.text || "";
            var s = (a.days || []).slice().sort().join(",");
            win.edRepeat = a.recur === "none" ? "once" : (a.recur === "daily" || s === "0,1,2,3,4,5,6") ? "daily"
                         : s === "0,1,2,3,4" ? "weekdays" : s === "5,6" ? "weekends" : "custom";
            win.edDays = (a.days || []).slice();
            win.edSound = Math.max(0, Reminders.soundChoices.indexOf(a.sound || ""));
        } else {
            var n = new Date(win.nowMs + 3600000);
            win.edId = ""; win.edH = n.getHours(); win.edM = 0; win.edLabel = "";
            win.edRepeat = "daily"; win.edDays = []; win.edSound = 0;
        }
        edLabelField.text = win.edLabel;
        win.edOpen = true;
    }
    function edDaysNow() {
        return win.edRepeat === "weekdays" ? [0, 1, 2, 3, 4] : win.edRepeat === "weekends" ? [5, 6]
             : win.edRepeat === "custom" ? win.edDays.slice().sort() : [];
    }
    function saveAlarm() {
        var days = win.edDaysNow();
        var once = win.edRepeat === "once";
        var recur = once ? "none" : (win.edRepeat === "daily" || days.length === 7 || days.length === 0) ? "daily" : "weekly";
        if (recur === "daily") days = [];
        var ts = win.nextAt(win.edH, win.edM, days, once);
        var text = win.edLabel.trim().length ? win.edLabel.trim() : qsTr("Alarm");
        var snd = Reminders.soundChoices[win.edSound] || "";
        if (win.edId.length)
            Reminders.update(win.edId, { ts: ts, text: text, recur: recur, days: days, sound: snd, done: false });
        else
            Reminders.add(ts, text, "alarm", recur, { days: days, sound: snd });
        win.edOpen = false;
        win.say(qsTr("Alarm set for %1 — rings in %2").arg(win.clockText(win.edH, win.edM)).arg(win.durWords(ts - win.nowMs)));
    }
    function removeAlarm(a) {
        win.undo = { kind: "alarm", text: qsTr("Deleted alarm %1").arg(win.clockText(new Date(a.ts).getHours(), new Date(a.ts).getMinutes())), data: a };
        undoT.restart();
        Reminders.remove(a.id);
    }
    function duplicateAlarm(a) {
        Reminders.add(a.ts, a.text, "alarm", a.recur, { days: a.days, sound: a.sound, done: a.done });
        win.say(qsTr("Duplicated"));
    }
    function skipNext(a) {
        if (!a || a.recur === "none" || a.done) { win.say(qsTr("Only a repeating alarm that is on can skip a day")); return; }
        var o = win.nextRing(a);
        if (o < 0) return;
        Reminders.update(a.id, { lastFired: o, snoozeTs: 0 });
        win.say(qsTr("Skipping %1").arg(Qt.formatDateTime(new Date(o), "ddd " + win.fmt)));
    }
    function unskip(a) { Reminders.update(a.id, { lastFired: 0 }); }
    function skipped(a) { return a && a.recur !== "none" && a.lastFired && a.lastFired > win.nowMs; }
    function alarmMenu(a, i) {
        win.alarmSel = i;
        var rows = [
            { label: qsTr("Edit…"), icon: "pen", hint: "Enter", action: function () { win.editAlarm(a); } },
            { label: a.done ? qsTr("Turn on") : qsTr("Turn off"), icon: "bell", hint: "Space", action: function () { Reminders.toggleDone(a.id); } }
        ];
        if (!a.done && a.recur !== "none")
            rows.push(win.skipped(a) ? { label: qsTr("Don't skip"), icon: "refresh", action: function () { win.unskip(a); } }
                                     : { label: qsTr("Skip next"), icon: "next", hint: "S", action: function () { win.skipNext(a); } });
        rows.push({ label: qsTr("Duplicate"), icon: "copy", action: function () { win.duplicateAlarm(a); } },
                  { separator: true },
                  { label: qsTr("Delete"), icon: "trash", hint: "Del", action: function () { win.removeAlarm(a); } });
        Menu.openAtPointer(rows, null, win.clockText(new Date(a.ts).getHours(), new Date(a.ts).getMinutes()), 0, 0);
    }

    // ══ TIMERS ═════════════════════════════════════════════════════════════
    // clock-dial-1212: the timer the dial shows: the picked one, else the one that ends soonest, else a paused one;
    // with none, the dial is the length being set
    readonly property var dialTimer: {
        if (win.timerSel >= 0) return win.timers[win.timerSel];
        var best = null;
        for (var i = 0; i < win.runningTimers.length; i++) if (!best || win.runningTimers[i].ts < best.ts) best = win.runningTimers[i];
        return best || (win.timers.length ? win.timers[0] : null);
    }
    readonly property int newTotal: win.newH * 3600 + win.newM * 60 + win.newS
    function timerLeft(t) { return t.done ? (t.left || 0) : Math.max(0, t.ts - win.nowMs); }
    function timerFrac(t) { var d = t.dur || 0; return d > 0 ? Math.max(0, Math.min(1, 1 - win.timerLeft(t) / d)) : 0; }
    function startNew(sec, label) {
        sec = Math.round(sec);
        if (sec <= 0) { win.say(qsTr("Set a length first")); return; }
        var l = String(label || "").trim();
        Reminders.startTimer(sec, l.length ? l : qsTr("Timer %1").arg(win.hms(sec)));
        win.say(qsTr("Timer started — %1").arg(win.hms(sec)));
    }
    function startComposer() { win.startNew(win.newH * 3600 + win.newM * 60 + win.newS, win.newLabel); newLabelField.text = ""; win.newLabel = ""; }
    function presetLabel(sec) { return sec >= 3600 && sec % 3600 === 0 ? qsTr("%1 h").arg(sec / 3600) : sec % 60 === 0 ? qsTr("%1 min").arg(sec / 60) : win.hms(sec); }
    function savePreset() {
        var sec = win.newH * 3600 + win.newM * 60 + win.newS;
        if (sec <= 0) return;
        var p = win.presets.filter(function (x) { return x.sec !== sec || x.label !== win.newLabel.trim(); });
        p.push({ sec: sec, label: win.newLabel.trim() });
        win.presets = p.slice(-12);
        persistSoon.restart();
        win.say(qsTr("Saved as a preset"));
    }
    function removePreset(i) { var p = win.presets.slice(); p.splice(i, 1); win.presets = p; persistSoon.restart(); }
    function toggleTimer(t) { if (t.done) Reminders.resumeTimer(t.id); else Reminders.pauseTimer(t.id); }
    function cancelTimer(t) {
        win.undo = { kind: "timer", text: qsTr("Cancelled %1").arg(t.text || qsTr("timer")), data: { text: t.text, left: win.timerLeft(t), dur: t.dur } };
        undoT.restart();
        Reminders.cancelTimer(t.id);
    }
    function timerMenu(t, i) {
        win.timerSelId = t.id;
        Menu.openAtPointer([
            { label: t.done ? qsTr("Resume") : qsTr("Pause"), icon: t.done ? "play" : "pause", hint: "Space", action: function () { win.toggleTimer(t); } },
            { label: qsTr("Add 1 minute"), icon: "plus", hint: "+", action: function () { Reminders.addTimerTime(t.id, 60); } },
            { label: qsTr("Add 5 minutes"), icon: "plus", action: function () { Reminders.addTimerTime(t.id, 300); } },
            { label: qsTr("Restart"), icon: "refresh", hint: "R", action: function () { Reminders.restartTimer(t.id); } },
            { label: qsTr("Rename…"), icon: "pen", action: function () { win.askRename("timer", t.id, t.text); } },
            { label: qsTr("Save as preset"), icon: "star", action: function () {
                var sec = Math.round((t.dur || win.timerLeft(t)) / 1000);
                win.presets = win.presets.concat([{ sec: sec, label: t.text }]).slice(-12); persistSoon.restart(); win.say(qsTr("Saved as a preset")); } },
            { separator: true },
            { label: qsTr("Cancel timer"), icon: "x", hint: "Del", action: function () { win.cancelTimer(t); } }
        ], null, t.text || qsTr("Timer"), 0, 0);
    }

    // ══ STOPWATCH ══════════════════════════════════════════════════════════
    // clock-dial-1212: where on the dial each lap of the last minute fell
    readonly property var swMarks: {
        var out = [], now = win.swAcc + (win.swRun ? win.swBase : 0);       // changes when a lap is taken or the watch stops, not every frame
        for (var i = 0; i < win.laps.length && i < 12; i++) out.push((win.laps[i].total % 60000) / 60000);
        return now >= 0 ? out : out;
    }
    function swMs() { return win.swAcc + (win.swRun ? win.swNow - win.swBase : 0); }
    function swToggle() {
        if (win.swRun) { win.swAcc += Date.now() - win.swBase; win.swRun = false; }
        else { win.swBase = Date.now(); win.swNow = win.swBase; win.swRun = true; }
    }
    function swLap() {
        if (!win.swRun && win.swMs() === 0) return;
        var tot = win.swAcc + (win.swRun ? Date.now() - win.swBase : 0);
        var prev = win.laps.length ? win.laps[0].total : 0;
        win.laps = [{ n: win.laps.length + 1, lap: tot - prev, total: tot }].concat(win.laps);
    }
    function swReset() { win.swRun = false; win.swAcc = 0; win.laps = []; win.swNow = Date.now(); }
    readonly property var lapStats: {
        if (win.laps.length < 2) return { best: -1, worst: -1, avg: win.laps.length ? win.laps[0].lap : 0 };
        var b = 0, w = 0, sum = 0;
        for (var i = 0; i < win.laps.length; i++) {
            sum += win.laps[i].lap;
            if (win.laps[i].lap < win.laps[b].lap) b = i;
            if (win.laps[i].lap > win.laps[w].lap) w = i;
        }
        return { best: win.laps[b].n, worst: win.laps[w].n, avg: sum / win.laps.length };
    }
    function lapsText() {
        var out = [qsTr("Lap\tLap time\tTotal")];
        for (var i = win.laps.length - 1; i >= 0; i--)
            out.push(win.laps[i].n + "\t" + win.swFmt(win.laps[i].lap) + "\t" + win.swFmt(win.laps[i].total));
        return out.join("\n");
    }

    // ══ FOCUS ══════════════════════════════════════════════════════════════
    readonly property var focusTimer: {
        if (!win.focusRun) return null;
        for (var i = 0; i < win.timers.length; i++) if (win.timers[i].id === win.focusRun.id) return win.timers[i];
        return null;
    }
    readonly property var sessionsToday: win.focusSessions[win.dayKey(win.now)] || []
    readonly property int todayFocus: win.focusLog[win.dayKey(win.now)] || 0
    readonly property var weekFocus: {
        var out = [];
        for (var i = 6; i >= 0; i--) {
            var d = new Date(win.minuteMs - i * 86400000);
            out.push({ day: Qt.formatDate(d, "ddd").slice(0, 2), min: win.focusLog[win.dayKey(d)] || 0, today: i === 0 });
        }
        return out;
    }
    function phaseMinutes(p) { return p === "work" ? win.focus.work : p === "long" ? win.focus.long : win.focus.short; }
    function phaseName(p) { return p === "work" ? qsTr("Focus") : p === "long" ? qsTr("Long break") : qsTr("Break"); }
    function startPhase(phase, round) {
        var mins = win.phaseMinutes(phase);
        var label = phase === "work" ? qsTr("Focus · round %1 of %2").arg(round).arg(win.focus.rounds) : qsTr("%1 · %2 min").arg(win.phaseName(phase)).arg(mins);
        var it = Reminders.startTimer(mins * 60, label, { sound: "_silent" });   // the chime below plays it, through DND
        var dndWas = win.focusRun ? win.focusRun.dndWas : Sys.dnd;
        win.focusRun = { phase: phase, round: round, rounds: win.focus.rounds, id: it ? it.id : "", dndWas: dndWas };
        if (win.focus.dnd && !Sys.modeHold) Sys.dnd = phase === "work" ? true : dndWas;   // a Focus/Game mode owns DND: a break must not end it
        persistSoon.restart();
    }
    function focusStart() { win.startPhase("work", 1); win.say(qsTr("Focus started — %1 min").arg(win.focus.work)); }
    function focusStop(finished) {
        if (!win.focusRun) return;
        var ft = win.focusTimer;
        if (ft && !finished) {
            // count the minutes already worked in this block
            if (win.focusRun.phase === "work") win.logFocus(((ft.dur || win.focus.work * 60000) - win.timerLeft(ft)) / 60000, false);
            Reminders.cancelTimer(ft.id);
        }
        if (win.focus.dnd && !Sys.modeHold) Sys.dnd = !!win.focusRun.dndWas;
        win.focusRun = null;
        persistSoon.restart();
    }
    function focusToggle() {
        if (!win.focusRun) { win.focusStart(); return; }
        if (win.focusTimer) win.toggleTimer(win.focusTimer);
    }
    function focusSkip() {
        if (!win.focusRun) return;
        var r = win.focusRun, ft = win.focusTimer;
        if (ft) {
            if (r.phase === "work") win.logFocus(((ft.dur || win.focus.work * 60000) - win.timerLeft(ft)) / 60000, false);
            Reminders.cancelTimer(ft.id);
        }
        win.advance(r);
    }
    function logFocus(mins, ok) {
        mins = Math.round(mins);
        if (mins <= 0) return;
        var ss = Object.assign({}, win.focusSessions), sk = win.dayKey(new Date(win.nowMs));
        ss[sk] = (ss[sk] || []).concat([{ t: Date.now() - mins * 60000, min: mins, ok: !!ok }]);
        var sks = Object.keys(ss).sort();
        while (sks.length > 14) delete ss[sks.shift()];
        win.focusSessions = ss;
        var l = Object.assign({}, win.focusLog), k = win.dayKey(new Date(win.nowMs));
        l[k] = (l[k] || 0) + mins;
        var keys = Object.keys(l).sort();             // keep 90 days
        while (keys.length > 90) delete l[keys.shift()];
        win.focusLog = l;
        persistSoon.restart();
    }
    function advance(r) {
        // The last block ends the session, after the long break when that block has earned one (with the
        // defaults, four blocks and a long break every fourth, it has; it used to end before the break).
        var longDue = r.round % win.focus.every === 0;
        if (r.round >= r.rounds && !(r.phase === "work" && longDue)) {
            win.focusStop(true); win.say(qsTr("Session done — %1 focused today").arg(win.durWords(win.todayFocus * 60000))); return;
        }
        if (r.phase === "work") {
            win.startPhase(longDue ? "long" : "short", r.round);
        } else {
            if (win.focus.auto) win.startPhase("work", r.round + 1);
            else { win.focusRun = Object.assign({}, r, { phase: "ready", id: "", round: r.round + 1 }); persistSoon.restart(); }
        }
    }
    Connections {
        target: Reminders
        function onFired(item) {
            if (!win.focusRun || !item || item.id !== win.focusRun.id) return;
            var r = win.focusRun;
            win.chime(r.phase === "work" ? "complete" : "bell");
            if (r.phase === "work") win.logFocus(win.phaseMinutes("work"), true);
            Reminders.dismiss(item.id);
            win.advance(r);
            win.phaseToast(r);
        }
    }
    // The end-of-phase sound: ours, not the timer's (the timer is silent). It does NOT go through Do Not
    // Disturb (a chime at the end of a focus block is the point, and DND is on for the whole block); the
    // master "interface sounds" switch still wins. `focus.chime` is its switch (Settings > Date & time > Focus timer).
    function chime(ev) {
        if (!win.focus.chime) return;
        console.info("[focus] chime " + ev);
        Sys.playSound(ev);
    }
    // The focus settings live in the settings store (so Settings can show them); clock.json keeps the older copy.
    // F-D3-02 (T-0049): a key that is NOT in the store means its default, it does not mean "keep what the Clock
    // has". It used to be skipped, so after Settings > Date & time > Reset (which takes the keys out) the page
    // read 25 / 5 while the Clock went on running the old 45 / 10 until the shell was restarted.
    readonly property var focusKeys: ["work", "short", "long", "every", "rounds", "dnd", "auto", "chime"]
    function pullFocusCfg() {
        if (!SettingsStore.loaded) return;
        var f = Object.assign({}, win.focus), ch = false;
        for (var i = 0; i < win.focusKeys.length; i++) {
            var k = win.focusKeys[i], v = SettingsStore.value("focus_" + k, undefined);
            if (v === undefined || v === null) v = win.focusDefaults[k];
            if (v !== f[k]) { f[k] = v; ch = true; }
        }
        if (ch) win.focus = f;
    }
    Connections {
        target: SettingsStore
        function onDocChanged() { win.pullFocusCfg(); }
    }
    // One short toast for a phase change (after advance(): Do Not Disturb is back to what it was for a break;
    // at the end of a block it is still on when the session goes straight on, which is the point of it).
    function phaseToast(r) {
        var nr = win.focusRun;
        if (!nr) { Bus.announceWith(qsTr("Focus session complete"), qsTr("%1 focused today").arg(win.durWords(win.todayFocus * 60000)), "Focus", "complete", [], false, false); return; }
        if (r.phase === "work") {
            Bus.announceWith(nr.phase === "long" ? qsTr("Long break") : qsTr("Time for a break"),
                qsTr("%1 min · block %2 of %3 done").arg(win.phaseMinutes(nr.phase)).arg(r.round).arg(r.rounds), "Focus", "bell",
                [{ text: qsTr("Skip break"), invoke: function () { Bus.focusCommand("skip"); } }], false, false);
        } else if (nr.phase === "ready") {
            Bus.announceWith(qsTr("Break over"), qsTr("Block %1 of %2 is ready when you are").arg(nr.round).arg(nr.rounds), "Focus", "bell",
                [{ text: qsTr("Start"), invoke: function () { Bus.focusCommand("toggle"); } }], false, false);
        } else {
            Bus.announceWith(qsTr("Back to focus"), qsTr("Block %1 of %2 · %3 min").arg(nr.round).arg(nr.rounds).arg(win.phaseMinutes("work")), "Focus", "bell", [], false, false);
        }
    }
    function setFocus(k, v) {
        var f = Object.assign({}, win.focus); f[k] = v; win.focus = f;
        SettingsStore.setValue("focus_" + k, v);
        persistSoon.restart();
    }

    // ── the quick control (flyout / Start): the same session, seen from outside ──────────────────
    // Bus.focusInfo is what they show; Bus.focusCommand is what they ask.
    function publishFocus() {
        var r = win.focusRun, ft = win.focusTimer;
        Bus.focusInfo = r ? { active: true, phase: r.phase, round: r.round, rounds: r.rounds,
                              paused: !ft || ft.done, endsAt: (ft && !ft.done) ? ft.ts : 0,
                              leftMs: ft ? (ft.done ? (ft.left || 0) : Math.max(0, ft.ts - Date.now())) : 0,
                              today: win.todayFocus, work: win.focus.work }
                          : { active: false, phase: "", round: 0, rounds: win.focus.rounds, paused: false, endsAt: 0,
                              leftMs: 0, today: win.todayFocus, work: win.focus.work };
    }
    onFocusRunChanged: win.publishFocus()
    onFocusTimerChanged: win.publishFocus()
    onTodayFocusChanged: win.publishFocus()
    onFocusChanged: win.publishFocus()
    Connections {
        target: Bus
        function onFocusCommand(cmd) {
            if (cmd === "toggle") { if (win.focusRun && !win.focusTimer) win.startPhase("work", win.focusRun.round); else win.focusToggle(); }
            else if (cmd === "start") { if (!win.focusRun) win.focusStart(); }
            else if (cmd === "skip") win.focusSkip();
            else if (cmd === "stop") win.focusStop(false);
        }
    }

    // ══ rename sheet (cities and timers) ═══════════════════════════════════
    property bool rnOpen: false
    property string rnKind: ""
    property string rnId: ""
    function askRename(kind, id, cur) { win.rnKind = kind; win.rnId = id; rnField.text = cur || ""; win.rnOpen = true; }
    function doRename() {
        if (win.rnKind === "zone") win.renameZone(win.rnId, rnField.text);
        else if (win.rnKind === "timer") Reminders.renameTimer(win.rnId, rnField.text);
        win.rnOpen = false;
    }
    property bool keysOpen: false

    // ══ undo ═══════════════════════════════════════════════════════════════
    Timer { id: undoT; interval: 7000; onTriggered: win.undo = null }
    function doUndo() {
        var u = win.undo;
        if (!u) return;
        if (u.kind === "zone") { var z = win.zones.slice(); z.splice(Math.min(u.data.at, z.length), 0, u.data.zone); win.setZones(z); }
        else if (u.kind === "alarm") { var a = u.data; Reminders.add(a.ts, a.text, "alarm", a.recur, { id: a.id, days: a.days, sound: a.sound, done: a.done }); }
        else if (u.kind === "timer") { var t = Reminders.startTimer(Math.max(1, Math.round(u.data.left / 1000)), u.data.text); }
        win.undo = null;
    }

    // ══ keyboard ═══════════════════════════════════════════════════════════
    function onKey(ev) {
        var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, alt = ev.modifiers & Qt.AltModifier;
        if (win.ringing.length > 0 && !ctrl) {
            var r0 = win.ringing[win.ringing.length - 1];
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { Reminders.dismiss(r0.id); return true; }
            if (k === Qt.Key_Z) { Reminders.snooze(r0.id, 5); return true; }
        }
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_5) { win.page = win.pageList[k - Qt.Key_1].key; persistSoon.restart(); return true; }
        if (ctrl && k === Qt.Key_Z && win.undo) { win.doUndo(); return true; }
        if (k === Qt.Key_Question || (k === Qt.Key_Slash && (ev.modifiers & Qt.ShiftModifier))) { win.keysOpen = true; return true; }
        if (win.page === "world") {
            var n = win.cities.length;
            if (k === Qt.Key_N || (ctrl && k === Qt.Key_F)) { zoneField.inputItem.forceActiveFocus(); return true; }
            if (alt && k === Qt.Key_Up) { win.moveZone(win.worldSel, win.worldSel - 1); return true; }
            if (alt && k === Qt.Key_Down) { win.moveZone(win.worldSel, win.worldSel + 1); return true; }
            if (k === Qt.Key_Up && n) { win.worldSel = Math.max(0, win.worldSel - 1); return true; }
            if (k === Qt.Key_Down && n) { win.worldSel = Math.min(n - 1, win.worldSel + 1); return true; }
            if (k === Qt.Key_Delete && win.worldSel >= 0 && win.worldSel < n) { win.removeZone(win.cities[win.worldSel].zone); return true; }
            if ((k === Qt.Key_Menu || (k === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && win.worldSel >= 0 && win.worldSel < n) { win.cityMenu(win.cities[win.worldSel], win.worldSel); return true; }
            if (k === Qt.Key_BracketLeft) { win.compareMin = Math.max(-720, win.compareMin - 60); return true; }
            if (k === Qt.Key_BracketRight) { win.compareMin = Math.min(720, win.compareMin + 60); return true; }
            if (k === Qt.Key_0) { win.compareMin = 0; return true; }
        } else if (win.page === "alarms") {
            var na = win.alarms.length, a = win.alarmSel >= 0 && win.alarmSel < na ? win.alarms[win.alarmSel] : null;
            if (k === Qt.Key_N) { win.editAlarm(null); return true; }
            if (k === Qt.Key_Up && na) { win.alarmSel = Math.max(0, win.alarmSel - 1); return true; }
            if (k === Qt.Key_Down && na) { win.alarmSel = Math.min(na - 1, win.alarmSel + 1); return true; }
            if (a && (k === Qt.Key_Return || k === Qt.Key_Enter)) { win.editAlarm(a); return true; }
            if (a && k === Qt.Key_Space) { Reminders.toggleDone(a.id); return true; }
            if (a && k === Qt.Key_S) { win.skipNext(a); return true; }
            if (a && k === Qt.Key_Delete) { win.removeAlarm(a); return true; }
            if (a && (k === Qt.Key_Menu || (k === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier)))) { win.alarmMenu(a, win.alarmSel); return true; }
        } else if (win.page === "timers") {
            var nt = win.timers.length, t = win.timerSel >= 0 && win.timerSel < nt ? win.timers[win.timerSel] : (nt ? win.timers[0] : null);
            if (k === Qt.Key_N) { hField0.focusField(); return true; }
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { win.startComposer(); return true; }
            if (k === Qt.Key_Up && nt) { win.timerSelId = win.timers[Math.max(0, win.timerSel - 1)].id; return true; }
            if (k === Qt.Key_Down && nt) { win.timerSelId = win.timers[Math.min(nt - 1, win.timerSel + 1)].id; return true; }
            if (t && k === Qt.Key_Space) { win.toggleTimer(t); return true; }
            if (t && (k === Qt.Key_Plus || k === Qt.Key_Equal)) { Reminders.addTimerTime(t.id, 60); return true; }
            if (t && k === Qt.Key_R) { Reminders.restartTimer(t.id); return true; }
            if (t && k === Qt.Key_Delete) { win.cancelTimer(t); return true; }
            if (t && (k === Qt.Key_Menu || (k === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier)))) { win.timerMenu(t, Math.max(0, win.timerSel)); return true; }
        } else if (win.page === "stopwatch") {
            if (k === Qt.Key_Space || k === Qt.Key_Return || k === Qt.Key_Enter) { win.swToggle(); return true; }
            if (k === Qt.Key_L) { win.swLap(); return true; }
            if (k === Qt.Key_R) { win.swReset(); return true; }
            if (ctrl && k === Qt.Key_C && win.laps.length) { win.copyText(win.lapsText()); return true; }
        } else if (win.page === "focus") {
            if (k === Qt.Key_Space || k === Qt.Key_Return || k === Qt.Key_Enter) { win.focusToggle(); return true; }
            if (k === Qt.Key_S) { win.focusSkip(); return true; }
        }
        return false;
    }
    function takeKeys() { keyHost.forceActiveFocus(); }

    // ══ life cycle ═════════════════════════════════════════════════════════
    onOpenChanged: if (open) { win.load(); win.nowMs = Date.now(); win.minuteMs = win.nowMs; Qt.callLater(win.takeKeys); }
    Component.onCompleted: { win.fileBase = win.fileState(); win.load(); }
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "clockapp"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.clockAppOpen = true; win.load(); return "clock"; }
        function dismiss(): string { Bus.clockAppOpen = false; return "hidden"; }
        function page(name: string): string { Bus.clockAppOpen = true; win.pageAsked = true; win.page = name; return win.page; }
        function state(): string {
            return JSON.stringify({ page: win.page, zones: win.zones, cities: win.cities.length, alarms: win.alarms.length,
                                    timers: win.timers.length, laps: win.laps.length, sw: win.swRun, focus: win.focusRun,
                                    todayFocus: win.todayFocus, compare: win.compareMin });
        }
    }
    // the face ticks only while the window is open; firing is the store's job
    Timer {
        interval: 250; running: win.visible; repeat: true; triggeredOnStart: true
        property int lastMin: -1
        onTriggered: {
            win.nowMs = Date.now();
            var m = new Date(win.nowMs).getMinutes();
            if (m !== lastMin) { lastMin = m; win.minuteMs = win.nowMs; if (m % 10 === 0) win.refreshTimes(); }
        }
    }
    Timer { interval: 33; repeat: true; running: win.visible && win.swRun && win.page === "stopwatch"; onTriggered: win.swNow = Date.now() }

    Process {
        id: loadProc
        command: ["python3", win.io(), "load"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text)), late = persistSoon.running || saveProc.running || win.unsaved;
                    if (j.unread || !late) win.fileErr = j.unread || "";
                    win.showNotices(j.notices);
                    if (win.unsaved && !j.unread) persistSoon.restart();
                    if (j.unread || late) j = {};       // what stands here stays: it is not in the file yet
                    else win.fileHeld = true;
                    if (j.zones && j.zones.length) win.zones = j.zones;
                    if (j.labels) win.labels = j.labels;
                    if (j.presets) win.presets = j.presets;
                    if (j.focus) win.focus = Object.assign({}, win.focus, j.focus);
                    if (j.focusLog) win.focusLog = j.focusLog;
                    if (j.focusSessions) win.focusSessions = j.focusSessions;
                    win.pullFocusCfg();
                    if (j.focusRun !== undefined) win.focusRun = j.focusRun;
                    if (j.page && (!win.visible || (!win.slotReady && !win.pageAsked))) win.page = j.page;
                    if (win.visible) win.refreshTimes();
                    if (win.visible && win.allZones.length === 0) { zonesProc.running = false; zonesProc.running = true; }
                } catch (e) { }
                win.slotReady = true;
            }
        }
    }
    Process {
        id: timesProc
        command: ["python3", win.io(), "times"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var j = JSON.parse(String(this.text)); win.zoneBase = j.times || []; win.localAbbr = j.local_abbr || ""; } catch (e) { }
            }
        }
    }
    Process {
        id: zonesProc
        command: ["python3", win.io(), "zones"]
        stdout: StdioCollector { onStreamFinished: { try { win.allZones = JSON.parse(String(this.text)).zones || []; } catch (e) { } } }
    }
    Process {
        id: saveProc
        property var sent: null
        command: ["true"]
        stdout: StdioCollector { onStreamFinished: { var j = {}; try { j = JSON.parse(String(this.text)); } catch (e) { } win.saved(j); } }
    }

    // ══ parts ══════════════════════════════════════════════════════════════
    component Ghost: SetButton {
        id: g
        property string mark: ""
        property bool on: false
        signal tapped()
        text: g.mark
        small: true
        ghost: !g.on
        onClicked: g.tapped()
    }
    // the big mono numerals (Theme.fNum with tabular figures: a ticking clock must not jitter)
    component Big: Text {
        textFormat: Text.PlainText
        property int px: 40
        renderType: Theme.textCrisp
        color: Theme.swaTextValue
        font.family: Theme.swaNum
        font.pixelSize: px
        font.weight: Theme.mxBleed && px >= 48 ? Font.ExtraLight : Font.Light
        font.features: ({ "tnum": 1 })
    }
    component Small: Text {
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption + 1
        elide: Text.ElideRight
    }
    // a row card: the shell's slab with hover, selection and the keyboard ring
    component RowCard: Item {
        id: rc
        property bool sel: false
        property bool lit: false
        property bool dim: false
        SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.swaElevated; opacity: rc.dim ? 0.6 : 1 }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rc.lit }
        SmoothRect {
            anchors.fill: parent; radius: Theme.r2; color: "transparent"
            visible: rc.sel; border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaFocusRing) : Theme.swaFocusRing
        }
    }
    // a number you can step and type: [-] 07 [+]
    component Stepper: RowLayout {
        id: st
        property int value: 0
        property int from: 0
        property int to: 59
        property int step: 1
        property bool wrap: true
        property string unit: ""
        signal changed(int v)
        spacing: Theme.s2
        function focusField() { stf.inputItem.forceActiveFocus(); stf.inputItem.selectAll(); }
        onValueChanged: stf.text = (st.value < 10 ? "0" : "") + st.value
        function set(v) {
            if (st.wrap) { var span = st.to - st.from + 1; v = ((v - st.from) % span + span) % span + st.from; }
            else v = Math.max(st.from, Math.min(st.to, v));
            st.changed(v);
        }
        Ghost { icon: "minus"; onTapped: st.set(st.value - st.step) }
        SetField {
            id: stf
            Layout.fillWidth: false
            Layout.preferredWidth: 64
            Layout.maximumWidth: 64
            numeric: true
            Component.onCompleted: stf.text = (st.value < 10 ? "0" : "") + st.value
            onAccepted: { var v = parseInt(text, 10); if (!isNaN(v)) st.set(v); }
            inputItem.onActiveFocusChanged: if (!inputItem.activeFocus) { var v = parseInt(text, 10); if (!isNaN(v) && v !== st.value) st.set(v); }
            inputItem.Keys.onUpPressed: st.set(st.value + st.step)
            inputItem.Keys.onDownPressed: st.set(st.value - st.step)
            WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; property real acc: 0; onWheel: function (e) { acc += e.angleDelta.y; if (Math.abs(acc) < 120) return; var up = acc > 0; acc = 0; st.set(st.value + (up ? st.step : -st.step)); } }
        }
        Ghost { icon: "plus"; onTapped: st.set(st.value + st.step) }
        Small { visible: st.unit.length > 0; text: st.unit }
    }

    // the next alarm, counted down where every page can see it; a tap goes to it. In its last hour the words brighten.
    component NextPill: Item {
        id: np
        readonly property double away: win.nextAlarm ? win.nextAlarm.ts - win.nowMs : 0
        readonly property bool soon: np.away < 3600000
        readonly property string what: win.nextAlarm ? Qt.formatDateTime(new Date(win.nextAlarm.ts), "ddd " + win.fmt) + " · " + (win.nextAlarm.a.text || qsTr("Alarm")) : ""
        visible: win.nextAlarm !== null
        implicitWidth: npRow.implicitWidth + 2 * Theme.s5
        implicitHeight: Theme.instBtnHSm
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("Next alarm in %1").arg(win.durWords(np.away)) + ", " + np.what
        Accessible.onPressAction: win.showNextAlarm()
        Keys.onPressed: function (ev) {
            if (ev.key !== Qt.Key_Return && ev.key !== Qt.Key_Enter && ev.key !== Qt.Key_Space) return;
            win.showNextAlarm(); ev.accepted = true;
        }
        scale: npTap.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaIcePrime, npHov.hovered || np.soon ? 0.22 : 0.10); SwaPool {}
            anchors.fill: parent; radius: Theme.rFull
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, npHov.hovered || np.soon ? 0.22 : 0.10)
            border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaIcePrime, 0.4)
        }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: height / 2; hovered: npHov.hovered }
        FocusRing { anchors.fill: parent; radius: height / 2; active: np.activeFocus }
        Row {
            id: npRow
            anchors.centerIn: parent
            spacing: Theme.s3
            SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: "bell"; size: 13; color: np.soon ? Theme.swaTextValue : Theme.swaTextSoft }
            Text {
                renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.StyledText          // our own words round our own figures: nothing typed by a person comes in here
                text: qsTr("Next alarm in %1").arg("<b><font color='" + Theme.swaTextValue + "'>" + win.shortDur(np.away) + "</font></b>")
                color: np.soon ? Theme.swaText : Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption + 1
            }
        }
        HoverHandler { id: npHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: npTap; onTapped: win.showNextAlarm() }
        KitTip { mx: Theme.mx; hovered: npHov.hovered; text: np.what }
    }
    // a city's sky, as small as an icon: the path from one horizon to the other with the sun or the moon where it stands on it.
    // By day the sun climbs from 6:00 to 20:00 with its light round it; by night the moon takes the same road, a crescent among
    // three stars. What is behind it on the path is lit, what is to come is faint. White is the only light.
    // The horizon hours are the ones the list has always called night (win.cities).
    component SkyDot: Canvas {
        id: sky
        property int minutes: 720          // the city's own clock, minutes since its midnight
        // T-0145: the sun is the warm light, the moon the look's own accent (white when the look has none): the colours the
        // same city has in the sky on the stage above
        property color sun: Theme.lmHot; onSunChanged: requestPaint()
        property color moon: Theme.lmLive; onMoonChanged: requestPaint()
        readonly property bool night: sky.minutes < 360 || sky.minutes >= 1200
        readonly property real along: sky.night ? ((sky.minutes + 1440 - 1200) % 1440) / 600 : (sky.minutes - 360) / 840
        width: 30; height: 30
        onMinutesChanged: requestPaint()
        onPaint: {
            var g = getContext("2d"); g.reset();
            var c = width / 2, R = width * 0.40, y0 = height * 0.70, full = 2 * Math.PI;
            var a = Math.PI * (1 + sky.along), x = c + R * Math.cos(a), y = y0 + R * 1.25 * Math.sin(a), up = Math.sin(Math.PI * sky.along);
            function path(from, to) {
                g.beginPath();
                for (var i = 0; i <= 24; i++) {
                    var t = Math.PI * (1 + from + (to - from) * i / 24), px = c + R * Math.cos(t), py = y0 + R * 1.25 * Math.sin(t);
                    if (i) g.lineTo(px, py); else g.moveTo(px, py);
                }
            }
            if (!sky.night) {               // daylight fills the dome from where the sun stands: the higher it is, the further it reaches
                var far = 10 + 14 * up, glow = g.createRadialGradient(x, y, 1, x, y, far);
                glow.addColorStop(0, Theme.soften(sky.sun, 0.34 + 0.14 * up)); glow.addColorStop(0.45, Theme.soften(sky.sun, 0.12 + 0.08 * up)); glow.addColorStop(1, Theme.soften(sky.sun, 0));
                g.save(); path(0, 1); g.closePath(); g.clip(); g.fillStyle = glow; g.fillRect(0, 0, width, y0); g.restore();
            }
            g.lineWidth = 1;
            path(sky.along, 1); g.strokeStyle = Theme.mbA(0.16); g.stroke();
            path(0, sky.along); g.strokeStyle = Theme.mbA(sky.night ? 0.34 : 0.55); g.stroke();
            g.strokeStyle = Theme.mbA(0.30); g.beginPath(); g.moveTo(1, y0 + 0.5); g.lineTo(width - 1, y0 + 0.5); g.stroke();
            if (sky.night) {
                var stars = [[0.36, 0.50, 0.5], [0.51, 0.40, 0.8], [0.66, 0.54, 0.6]];       // under the dome, where the moon never comes
                for (var k = 0; k < 3; k++) { g.fillStyle = Theme.mbA(stars[k][2]); g.beginPath(); g.arc(width * stars[k][0], height * stars[k][1], 0.8, 0, full); g.fill(); }
            }
            // the body itself: a gap in the path round it, and nothing of it below the horizon
            g.save(); g.beginPath(); g.rect(0, 0, width, y0); g.clip();
            g.globalCompositeOperation = "destination-out"; g.fillStyle = Qt.rgba(0, 0, 0, 1);
            if (sky.night) { g.beginPath(); g.arc(x, y, 6, 0, full); g.fill(); }
            g.globalCompositeOperation = "source-over"; g.fillStyle = sky.night ? sky.moon : sky.sun;
            g.beginPath(); g.arc(x, y, sky.night ? 4 : 3.4, 0, full); g.fill();
            if (sky.night) { g.globalCompositeOperation = "destination-out"; g.beginPath(); g.arc(x + 2.1, y - 1.3, 3.5, 0, full); g.fill(); }
            g.restore();
        }
    }

    // ══ the window ═════════════════════════════════════════════════════════
    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev); }

        // things that are ringing right now
        Repeater {
            model: win.ringing
            delegate: Item {
                id: ringRow
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                SwaSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.soften(Theme.swaWeave, 0.18) }
                SmoothRect { anchors.fill: parent; radius: Theme.r2; color: "transparent"; border.width: 1; border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaWeaveGlow) : Theme.swaWeaveGlow }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s4
                    spacing: Theme.s4
                    SetGlyph { mx: Theme.mx; name: "bell"; size: 18; color: Theme.swaWeaveGlow }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: ringRow.modelData.text; color: Theme.swaTextValue
                            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                        }
                        Small { text: (ringRow.modelData.kind === "timer" ? qsTr("Timer") : qsTr("Alarm")) + " · " + Qt.formatTime(new Date(ringRow.modelData.at), win.fmt) + qsTr(" · Enter dismisses, Z snoozes") }
                    }
                    Ghost { mark: qsTr("Snooze 5"); onTapped: Reminders.snooze(ringRow.modelData.id, 5) }
                    Ghost { mark: qsTr("Snooze 10"); onTapped: Reminders.snooze(ringRow.modelData.id, 10) }
                    Ghost { mark: qsTr("Dismiss"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: Reminders.dismiss(ringRow.modelData.id) }
                }
            }
        }

        // ── toolbar: where you are + what this page does ──
        AppBar {
            Layout.fillWidth: true
            Text {
                renderType: Theme.textCrisp
                Layout.alignment: Qt.AlignVCenter
                textFormat: Text.PlainText
                text: win.pageList.filter(function (p) { return p.key === win.page; })[0].label
                color: Theme.swaTextValue
                font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
            }
            AppDiv {}
            Small {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: win.flash.length ? win.flash
                    : win.page === "world" ? (win.compareMin === 0 ? qsTr("Your time %1 · %2").arg(Qt.formatTime(win.now, win.fmt)).arg(win.localAbbr || CW.utcLabel(win.localOff))
                                                                   : qsTr("Comparing at %1 your time").arg(Qt.formatTime(new Date(win.nowMs + win.compareMin * 60000), win.fmt)))
                    : win.page === "alarms" ? (win.alarmsOn > 0 ? qsTr("%1 on").arg(win.alarmsOn) : qsTr("No alarm is on"))
                    : win.page === "timers" ? (win.runningTimers.length ? qsTr("%1 running").arg(win.runningTimers.length) : qsTr("Nothing running"))
                    : win.page === "stopwatch" ? (win.swRun ? qsTr("Running") : win.swMs() > 0 ? qsTr("Stopped") : qsTr("Ready"))
                    : (win.focusRun ? qsTr("%1 · round %2 of %3").arg(win.phaseName(win.focusRun.phase)).arg(win.focusRun.round).arg(win.focusRun.rounds) : qsTr("%1 focused today").arg(win.durWords(win.todayFocus * 60000)))
                color: win.flash.length ? Theme.swaIcePrime : Theme.swaTextSoft
            }
            trailing: [
                NextPill {},
                Ghost { visible: win.page === "world"; icon: "plus"; mark: qsTr("Add city"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: zoneField.inputItem.forceActiveFocus() },
                Ghost { visible: win.page === "alarms"; icon: "plus"; mark: qsTr("New alarm"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.editAlarm(null) },
                Ghost { visible: win.page === "timers"; icon: "play"; mark: qsTr("Start"); on: !Theme.mxBleed; onTapped: win.startComposer() },
                Ghost { visible: win.page === "stopwatch"; icon: win.swRun ? "pause" : "play"; mark: win.swRun ? qsTr("Stop") : qsTr("Start"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.swToggle() },
                Ghost { visible: win.page === "stopwatch"; mark: win.swRun ? qsTr("Lap") : qsTr("Reset"); onTapped: win.swRun ? win.swLap() : win.swReset() },
                Ghost { visible: win.page === "focus"; icon: win.focusRun && win.focusTimer && !win.focusTimer.done ? "pause" : "play"
                        mark: !win.focusRun ? qsTr("Start focus") : (win.focusTimer && win.focusTimer.done ? qsTr("Resume") : win.focusTimer ? qsTr("Pause") : qsTr("Continue"))
                        on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.focusRun && !win.focusTimer ? win.startPhase("work", win.focusRun.round) : win.focusToggle() },
                AppDiv {},
                Ghost { icon: "help"; onTapped: win.keysOpen = true }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            // ── the rail: pages with counts, then what is coming up ──
            AppRail {
                id: rail
                narrow: win.width < 1000
                Repeater {
                    model: win.pageList
                    delegate: AppNav {
                        required property var modelData
                        required property int index
                        icon: modelData.icon
                        label: modelData.label
                        current: win.page === modelData.key
                        count: modelData.key === "world" ? String(win.zones.length)
                             : modelData.key === "alarms" ? String(win.alarmsOn)
                             : modelData.key === "timers" ? (win.timers.length ? String(win.timers.length) : "")
                             : modelData.key === "stopwatch" ? (win.laps.length ? String(win.laps.length) : "")
                             : (win.todayFocus ? win.todayFocus + "m" : "")
                        onTapped: { win.page = modelData.key; persistSoon.restart(); win.takeKeys(); }
                    }
                }
                AppNav { cap: qsTr("Coming up") }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: upCol.implicitHeight + Theme.s3
                    ColumnLayout {
                        id: upCol
                        x: Theme.s5; width: parent.width - Theme.s5 - Theme.s3
                        spacing: Theme.s3
                        Repeater {
                            model: win.runningTimers.slice(0, 3)
                            delegate: ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 0
                                Big { px: Theme.tTitle; text: win.hms(win.timerLeft(modelData) / 1000); color: Theme.swaWeaveGlow }
                                Small { Layout.fillWidth: true; text: modelData.text }
                            }
                        }
                        ColumnLayout {
                            visible: win.nextAlarm !== null
                            Layout.fillWidth: true
                            spacing: 0
                            Big { px: Theme.tTitle; text: win.nextAlarm ? Qt.formatTime(new Date(win.nextAlarm.ts), win.fmt) : "" }
                            Small { Layout.fillWidth: true; text: win.nextAlarm ? qsTr("%1 · in %2").arg(win.nextAlarm.a.text).arg(win.durWords(win.nextAlarm.ts - win.nowMs)) : "" }
                        }
                        Small {
                            visible: !win.nextAlarm && win.runningTimers.length === 0
                            Layout.fillWidth: true
                            wrapMode: Text.WordWrap
                            text: qsTr("No alarm or timer is set.")
                        }
                    }
                }
            }

            // ── the page ──
            Item {
                id: pageHost
                Layout.fillWidth: true
                Layout.fillHeight: true

                // ═══ WORLD ═══
                ColumnLayout {
                    anchors.fill: parent
                    visible: win.page === "world"
                    spacing: Theme.s4

                    // ══ THE SKY OVER YOUR CITIES (T-0145): what the World page opens on ══════════════════════════
                    // One stage: your own time, large, with its seconds; the compare control; and, when the window has the
                    // room, ONE sky for every city on the list. A city stands on the arc where its own clock puts it: up over
                    // the horizon by day (sunrise at the left end, sunset at the right), under it by night. A day city is a
                    // point of the warm light, a night city a point of the look's own accent, you are the white one; the
                    // same colours stand in each city's row below. Moving Compare moves every point with the clocks.
                    // Nothing here is new data: it is win.cities and win.planAt, which the rows below already read.
                    Item {
                        id: worldStage
                        Layout.fillWidth: true
                        implicitHeight: Math.max(stageLeft.implicitHeight + 2 * Theme.s4, 112) + stageFrame.inset
                        HoverHandler { id: stageHov }
                        // T-0218: the stage and the list under it stand in the Board's frames
                        AppStage.Plate { id: stageFrame; anchors.fill: parent; lit: stageHov.hovered; title: qsTr("Your time"); note: win.compareMin !== 0 ? qsTr("Your day · comparing") : "" }
                    ColumnLayout {
                        id: stageLeft
                        x: Theme.s6
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Math.round(stageFrame.inset / 2)
                        width: parent.width - Theme.s6 - Theme.s5 - (skyDome.visible ? skyDome.width + Theme.s5 : 0)
                        spacing: Theme.s2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        Big { px: 60; text: win.bigTime(new Date(win.nowMs + win.compareMin * 60000)) }
                        // the seconds of the time beside it, once round a minute (dim while another hour is being compared)
                        ClockDial {
                            id: secDial
                            visible: cityFlick.width >= 700
                            Layout.preferredWidth: 64; Layout.preferredHeight: 64
                            Layout.alignment: Qt.AlignVCenter
                            second: win.now.getSeconds()
                            frac: secDial.second / 60
                            tip: true; dim: win.compareMin !== 0
                            label: qsTr("Seconds")
                            Text {
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: win.pad(win.now.getSeconds())
                                color: secDial.dim ? Theme.swaTextSoft : Theme.swaTextValue
                                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tHead
                            }
                        }
                        ColumnLayout {
                            spacing: 0
                            Layout.alignment: Qt.AlignVCenter
                            Layout.fillWidth: true
                            Text {
                                Layout.fillWidth: true; elide: Text.ElideRight       // clock-world-1212: the row fits the page; the date gives way first
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: (win.h12 ? Qt.formatTime(new Date(win.nowMs + win.compareMin * 60000), "AP") + "  ·  " : "")
                                      + Qt.formatDate(new Date(win.nowMs + win.compareMin * 60000),
                                                      skyDome.visible || (win.compareMin !== 0 && cityFlick.width < 760) ? "ddd d MMM" : "dddd d MMMM")     // comparing adds "Now": the short date fits whole
                                color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            }
                            Small { Layout.fillWidth: true; elide: Text.ElideRight; text: qsTr("Here · %1 · %2").arg(win.localAbbr || "local").arg(CW.utcLabel(win.localOff)) }
                        }
                    }
                        // compare: plan a call — shift every clock at once
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Ghost { icon: "prev"; tip: qsTr("An hour back"); keys: "["; onTapped: win.compareMin = Math.max(-720, win.compareMin - 60) }
                            SetSlider {
                                Layout.preferredWidth: cityFlick.width < 640 ? 110 : 170
                                from: -12; to: 12; snap: 0.25; defaultValue: 0
                                value: win.compareMin / 60
                                suffix: " h"
                                onMoved: function (v) { win.compareMin = Math.round(v * 4) * 15; }
                            }
                            Ghost { icon: "next"; tip: qsTr("An hour forward"); keys: "]"; onTapped: win.compareMin = Math.min(720, win.compareMin + 60) }
                            Ghost { visible: win.compareMin !== 0; mark: qsTr("Now"); onTapped: win.compareMin = 0 }
                            Small { Layout.fillWidth: true; Layout.leftMargin: Theme.s3; elide: Text.ElideRight
                                    text: win.compareMin === 0 ? qsTr("Compare times  ·  [ ]") : qsTr("%1%2 h from now").arg(win.compareMin > 0 ? "+" : "").arg(win.compareMin / 60) }
                        }
                    }
                        // the sky
                        Item {
                            id: skyDome
                            visible: cityFlick.width >= 700 && win.cities.length > 0
                            anchors.right: parent.right; anchors.rightMargin: Theme.s5
                            anchors.top: parent.top; anchors.bottom: parent.bottom
                            anchors.topMargin: Theme.s3 + stageFrame.inset; anchors.bottomMargin: Theme.s3
                            width: Math.min(340, Math.round(parent.width * 0.42))
                            readonly property real cx: width / 2
                            readonly property real y0: Math.round(height * 0.62)         // the horizon
                            readonly property real rx: width / 2 - Theme.s6
                            // a name is one line of this height; the arcs leave room for one above the sun's highest point and one
                            // under the night's lowest, so a name never leaves the sky (and so never lies on the page around it)
                            FontMetrics { id: skyFm; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold }
                            readonly property int nameH: Math.ceil(skyFm.height)
                            readonly property int nameGap: 6                              // from a point's middle to its name
                            readonly property real ryDay: skyDome.y0 - skyDome.nameH - skyDome.nameGap          // how high the sun climbs
                            readonly property real ryNight: height - skyDome.y0 - skyDome.nameH - skyDome.nameGap
                            readonly property int hourY: skyDome.y0 + Theme.s3            // the two hours written under the horizon's ends
                            // where a clock stands in this sky: minutes since its own midnight -> { x, y, night }
                            function place(min) {
                                var night = min < 360 || min >= 1200;
                                var along = night ? ((min + 1440 - 1200) % 1440) / 600 : (min - 360) / 840;
                                return night ? { x: skyDome.cx + skyDome.rx * Math.cos(Math.PI * along), y: skyDome.y0 + skyDome.ryNight * Math.sin(Math.PI * along), night: true }
                                             : { x: skyDome.cx - skyDome.rx * Math.cos(Math.PI * along), y: skyDome.y0 - skyDome.ryDay * Math.sin(Math.PI * along), night: false };
                            }
                            // every city's place
                            readonly property var pts: {
                                var out = [];
                                for (var i = 0; i < win.cities.length; i++) {
                                    var c = win.cities[i], q = skyDome.place(c.h * 60 + c.m);
                                    out.push({ x: q.x, y: q.y, night: q.night, city: c.city, time: c.time, sky: c.sky, at: i });
                                }
                                return out;
                            }
                            // THE POINTS: cities that stand on the same spot (one zone, or minutes apart) share one point,
                            // however many they are: one light, not thirty on each other.
                            readonly property var spots: {
                                var out = [], P = skyDome.pts;
                                for (var i = 0; i < P.length; i++) {
                                    var q = P[i], hit = null;
                                    for (var k = 0; k < out.length && !hit; k++)
                                        if (out[k].night === q.night && Math.abs(out[k].x - q.x) <= 7 && Math.abs(out[k].y - q.y) <= 7) hit = out[k];
                                    if (hit) hit.at.push(q.at);
                                    else out.push({ x: q.x, y: q.y, night: q.night, at: [q.at] });
                                }
                                return out;
                            }
                            // THE NAMES. The sky is cut into a few columns; each column has ONE line of names over the day
                            // (above its highest point) and one under the night (below its lowest). A line holds as many names
                            // as fit its column by their real widths, three at most, then "+N" for the rest: so no name lies on
                            // another, on a point, or outside the sky, however many cities there are. Every city is in the
                            // list below; the one chosen there is named first.
                            readonly property int cols: Math.max(1, Math.floor(width / 90))
                            readonly property var tags: {
                                var P = skyDome.pts, n = skyDome.cols, cw = skyDome.width / n, out = [], sel = win.worldSel, pad = 6;
                                var hourW = skyFm.advanceWidth("12 AM") + 2;       // the widest the two hour marks get
                                for (var half = 0; half < 2; half++) for (var col = 0; col < n; col++) {
                                    var night = half === 1, at = [], sx = 0, top = 1e9, low = -1e9, i;
                                    for (i = 0; i < P.length; i++) {
                                        if (P[i].night !== night || Math.min(n - 1, Math.max(0, Math.floor(P[i].x / cw))) !== col) continue;
                                        if (P[i].at === sel) at.unshift(i); else at.push(i);
                                        sx += P[i].x; top = Math.min(top, P[i].y); low = Math.max(low, P[i].y);
                                    }
                                    if (!at.length) continue;
                                    // you stand in this column too: the name keeps clear of your ring as of a point
                                    var h = skyDome.here;
                                    if (h.night === night && Math.min(n - 1, Math.max(0, Math.floor(h.x / cw))) === col) { top = Math.min(top, h.y); low = Math.max(low, h.y); }
                                    var room = cw - 2 * pad, text = "", more = "", k;
                                    for (k = Math.min(3, at.length); k >= 1; k--) {
                                        text = at.slice(0, k).map(function (a) { return P[a].city; }).join(", ");
                                        more = at.length > k ? "+" + (at.length - k) : "";
                                        if (skyFm.advanceWidth(text) + (more ? skyFm.advanceWidth(" " + more) : 0) <= room) break;
                                    }
                                    var mw = more ? Math.ceil(skyFm.advanceWidth(" " + more)) : 0;
                                    var tw = Math.min(Math.ceil(skyFm.advanceWidth(text)) + 1, Math.floor(room - mw));
                                    var x = Math.round(Math.max(col * cw + pad, Math.min((col + 1) * cw - pad - tw - mw, sx / at.length - (tw + mw) / 2)));
                                    var y = night ? Math.round(low + skyDome.nameGap) : Math.round(top - skyDome.nameGap - skyDome.nameH);
                                    // under the horizon's ends stand the two hours: a name there goes under them
                                    if (night && y < skyDome.hourY + skyDome.nameH && (x < hourW || x + tw + mw > skyDome.width - hourW)) y = skyDome.hourY + skyDome.nameH;
                                    y = Math.max(0, Math.min(skyDome.height - skyDome.nameH, y));
                                    out.push({ x: x, y: y, w: tw, mw: mw, text: text, more: more, night: night, sel: at.length > 0 && P[at[0]].at === sel,
                                               at: at.map(function (a) { return P[a].at; }) });
                                }
                                return out;
                            }
                            property int hot: -1        // the point under the pointer
                            readonly property var here: skyDome.place(Math.round(win.planAt * 1440))
                            Accessible.role: Accessible.StaticText
                            Accessible.name: skyDome.pts.map(function (q) { return q.city + " " + q.sky; }).join(", ")
                            // the horizon: one line of the white light
                            Rectangle {
                                x: 0; y: skyDome.y0; width: parent.width; height: 1
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: Theme.mbA(0) }
                                    GradientStop { position: 0.5; color: Theme.mbA(0.42) }
                                    GradientStop { position: 1.0; color: Theme.mbA(0) }
                                }
                            }
                            // the day's path over it, and the night's under it
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Theme.mbA(0.30); strokeWidth: 1; fillColor: "transparent"
                                    PathAngleArc { centerX: skyDome.cx; centerY: skyDome.y0; radiusX: skyDome.rx; radiusY: skyDome.ryDay; startAngle: 180; sweepAngle: 180 }
                                }
                                ShapePath {
                                    strokeColor: Theme.mbA(0.14); strokeWidth: 1; fillColor: "transparent"
                                    strokeStyle: ShapePath.DashLine; dashPattern: [2, 4]
                                    PathAngleArc { centerX: skyDome.cx; centerY: skyDome.y0; radiusX: skyDome.rx; radiusY: skyDome.ryNight; startAngle: 0; sweepAngle: 180 }
                                }
                            }
                            MbT { x: 0; y: skyDome.hourY; px: 9; tone: 3; text: Qt.formatTime(new Date(2000, 0, 1, 6, 0), win.h12 ? "h AP" : "HH:mm") }
                            MbT { anchors.right: parent.right; y: skyDome.hourY; px: 9; tone: 3; text: Qt.formatTime(new Date(2000, 0, 1, 20, 0), win.h12 ? "h AP" : "HH:mm") }
                            // you: the white light
                            Rectangle {
                                x: Math.round(skyDome.here.x - width / 2); y: Math.round(skyDome.here.y - height / 2)
                                width: 11; height: 11; radius: 5.5
                                color: "transparent"; border.width: 1.5; border.color: Theme.swaW
                                antialiasing: true
                            }
                            // the points (a number as the model: a point lives as long as its place, so the pointer's hold
                            // on it and its tip are not thrown away when the minute turns)
                            Repeater {
                                model: skyDome.spots.length
                                delegate: Item {
                                    id: sp
                                    required property int index
                                    readonly property var spot: skyDome.spots[sp.index] || ({ x: 0, y: 0, night: false, at: [] })
                                    readonly property color tone: sp.spot.night ? Theme.lmLive : Theme.lmHot
                                    readonly property bool lit: spHov.hovered || sp.spot.at.indexOf(win.worldSel) >= 0
                                    // its cities, said in the tip: all of a few, the first of many and how many more
                                    readonly property string tip: {
                                        var a = sp.spot.at, names = [];
                                        for (var i = 0; i < a.length && i < 4; i++) if (win.cities[a[i]]) names.push(win.cities[a[i]].city);
                                        var c = a.length ? win.cities[a[0]] : null;
                                        return names.join(", ") + (a.length > 4 ? " +" + (a.length - 4) : "") + (c ? "  ·  " + c.time + "  ·  " + c.sky : "");
                                    }
                                    x: Math.round(sp.spot.x); y: Math.round(sp.spot.y)
                                    width: 1; height: 1
                                    AppStage.Light { anchors.centerIn: parent; width: sp.lit ? 44 : 34; height: width; tone: sp.tone; level: sp.lit ? 0.62 : 0.44 }
                                    Rectangle { anchors.centerIn: parent; width: sp.lit ? 9 : 7; height: width; radius: width / 2; color: sp.tone; antialiasing: true
                                                Behavior on width { NumberAnimation { duration: Theme.durHover } } }
                                    Item {
                                        anchors.centerIn: parent; width: 22; height: 22
                                        HoverHandler {
                                            id: spHov; cursorShape: Qt.PointingHandCursor
                                            onHoveredChanged: { if (spHov.hovered) skyDome.hot = sp.index; else if (skyDome.hot === sp.index) skyDome.hot = -1; }
                                        }
                                        // a click chooses its city; on a point several share, the next of them each time
                                        TapHandler { onTapped: { var a = sp.spot.at; if (a.length) win.worldSel = a[(a.indexOf(win.worldSel) + 1) % a.length]; } }
                                        KitTip { mx: Theme.mx; hovered: spHov.hovered; text: sp.tip }
                                    }
                                }
                            }
                            // the names
                            Repeater {
                                model: skyDome.tags.length
                                delegate: Row {
                                    id: tg
                                    required property int index
                                    readonly property var tag: skyDome.tags[tg.index] || ({ x: 0, y: 0, w: 0, mw: 0, text: "", more: "", sel: false, at: [] })
                                    readonly property bool lit: tg.tag.sel || (skyDome.hot >= 0 && skyDome.hot < skyDome.spots.length && tg.tag.at.indexOf(skyDome.spots[skyDome.hot].at[0]) >= 0)
                                    x: tg.tag.x; y: tg.tag.y
                                    height: skyDome.nameH
                                    Text {
                                        width: tg.tag.w; height: skyDome.nameH
                                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                                        text: tg.tag.text
                                        elide: Text.ElideRight
                                        color: tg.lit ? Theme.swaText : Theme.swaTextSoft
                                        font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: tg.lit ? Font.DemiBold : Font.Normal
                                    }
                                    Text {
                                        visible: tg.tag.more !== ""
                                        width: tg.tag.mw; height: skyDome.nameH
                                        horizontalAlignment: Text.AlignRight
                                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                                        text: tg.tag.more
                                        color: Theme.swaTextSoft
                                        font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                    }
                                }
                            }
                        }
                    }

                    // clock-world-1212: your day, as the axis every city's line is drawn on; lit where everyone is up
                    Item {
                        id: planHead
                        visible: Theme.mxBleed && win.cities.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s7          // the line of the frame that holds the axis and the cities
                        implicitHeight: 36
                        readonly property real bx: win.bandX(cityFlick.width)
                        Column {
                            x: Theme.s7 + 34
                            anchors.bottom: parent.bottom
                            width: planHead.bx - x - Theme.s6
                            spacing: Theme.s1
                            MbT { px: 10; tone: 3; caps: true; track: 0.12; text: win.compareMin === 0 ? qsTr("Your day") : qsTr("Your day · comparing") }
                            MbT { width: parent.width; elide: Text.ElideRight; px: 11; tone: win.planSpans.length ? 1 : 2; text: win.planText }
                        }
                        Repeater {
                            model: 4
                            delegate: MbT {
                                required property int index
                                visible: planAxis.width >= 230 || index % 2 === 0      // a narrow band names midnight and noon only
                                x: Math.round(planHead.bx + planAxis.xOf(index / 4))
                                y: 0
                                px: 9; tone: 3; text: Qt.formatTime(new Date(2000, 0, 1, index * 6, 0), win.h12 ? "h AP" : "HH:mm")
                            }
                        }
                        ClockDayLine {
                            id: planAxis
                            axis: true
                            x: planHead.bx; width: win.bandW(cityFlick.width); height: 14
                            anchors.bottom: parent.bottom
                            at: win.planAt; spans: win.planSpans
                        }
                    }

                    // the cities
                    Item {
                        id: cityBox
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.bottomMargin: Theme.s4
                        BoardFrame {
                            visible: planHead.visible
                            y: -(planHead.height + Theme.s4 + Theme.s6 + Theme.s2)
                            width: parent.width
                            height: Math.min(cityBox.height, cityCol.height) + Theme.s4 - y
                            pool: false
                            title: qsTr("Your cities")
                            note: win.cities.length > 0 ? String(win.cities.length) : ""
                        }
                        Flickable {
                            id: cityFlick
                            anchors.fill: parent
                            anchors.rightMargin: Theme.s4
                            clip: true
                            contentWidth: width
                            contentHeight: cityCol.height
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: win.dragFrom < 0
                            Column {
                                id: cityCol
                                width: parent.width
                                spacing: Theme.s2
                                // steady count model so Compare slider ticks update bindings in place instead of destroying/recreating Canvas delegates
                                Repeater {
                                    model: win.cities.length
                                    delegate: Item {
                                        id: cy
                                        required property int index
                                        readonly property var c: (cy.index >= 0 && cy.index < win.cities.length) ? win.cities[cy.index] : null
                                        width: cityCol.width
                                        height: win.cityH
                                        z: win.dragFrom === cy.index ? 10 : 0
                                        Accessible.role: Accessible.ListItem
                                        Accessible.name: cy.c ? (cy.c.city + ", " + cy.c.time + ", " + cy.c.sky + ", " + cy.c.rel + ", " + cy.c.diff) : ""
                                        readonly property bool dragging: win.dragFrom === cy.index
                                        Item {
                                            width: parent.width; height: parent.height
                                            y: cy.dragging ? win.dragDy : 0
                                            RowCard {
                                                anchors.fill: parent
                                                sel: win.worldSel === cy.index
                                                lit: cyHov.hovered || cy.dragging
                                            }
                                            // grip
                                            SetGlyph { mx: Theme.mx; x: Theme.s3; anchors.verticalCenter: parent.verticalCenter; name: "grid"; size: 12; color: Theme.swaTextLabel; opacity: cyHov.hovered ? 1 : 0.35 }
                                            // day / night
                                            SkyDot { x: Theme.s7 + 1; anchors.verticalCenter: parent.verticalCenter; minutes: cy.c ? (cy.c.h * 60 + cy.c.m) : 720 }
                                            ColumnLayout {
                                                x: Theme.s7 + 34; anchors.verticalCenter: parent.verticalCenter
                                                width: parent.width * win.bandK
                                                spacing: 0
                                                Text {
                                                    renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                                                    textFormat: Text.PlainText
                                                    text: cy.c ? cy.c.city : ""; color: Theme.swaTextValue
                                                    font.family: Theme.fUi; font.pixelSize: Theme.tBody + 1; font.weight: Font.DemiBold
                                                }
                                                Small {
                                                    Layout.fillWidth: true
                                                    text: cy.c ? (cy.c.sky + " · " + cy.c.rel + " · " + cy.c.diff + " · " + (cy.c.abbr || cy.c.utcLabel)
                                                          + (cy.c.city !== cy.c.real ? " · " + cy.c.real : "")) : ""
                                                }
                                            }
                                            // the city's day: night shading, the hour it is now
                                            Item {
                                                id: dayBar
                                                anchors.verticalCenter: parent.verticalCenter
                                                x: win.bandX(parent.width)
                                                width: win.bandW(parent.width)
                                                height: 10
                                                // black look: the city's day drawn on YOUR clock, one axis for every row (clock-world-1212)
                                                ClockDayLine {
                                                    visible: Theme.mxBleed
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: parent.width; height: 14
                                                    offsetMin: cy.c ? (cy.c.utc - win.localOff) : 0
                                                    at: win.planAt
                                                }
                                                Rectangle { visible: !Theme.mxBleed; property color swaInk: Theme.swaFill(Theme.swaWashInk, 0.06); SwaPool {} anchors.fill: parent; radius: 5; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWashInk, 0.06); border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, Theme.aRule) }
                                                Rectangle { visible: !Theme.mxBleed; x: 1; y: 1; height: parent.height - 2; width: (parent.width - 2) * 6 / 24; radius: 4; color: Theme.soften(Theme.swaVoid, 0.55) }
                                                Rectangle { visible: !Theme.mxBleed; x: 1 + (parent.width - 2) * 20 / 24; y: 1; height: parent.height - 2; width: (parent.width - 2) * 4 / 24; radius: 4; color: Theme.soften(Theme.swaVoid, 0.55) }
                                                Rectangle {
                                                    visible: !Theme.mxBleed
                                                    x: Math.round((parent.width - 4) * (cy.c ? cy.c.frac : 0)); y: -3
                                                    width: 4; height: parent.height + 6; radius: 2
                                                    color: (cy.c && cy.c.night) ? (Theme.mx ? Theme.swaMxT2 : Theme.lookLayer[3]) : Theme.swaWeaveGlow
                                                }
                                            }
                                            Big {
                                                anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                                anchors.verticalCenter: parent.verticalCenter
                                                px: 28
                                                text: cy.c ? cy.c.time : ""
                                                color: (cy.c && cy.c.night) ? Theme.swaTextSoft : win.compareMin !== 0 ? Theme.swaIcePrime : Theme.swaTextValue      // a city asleep reads quieter
                                            }
                                        }
                                        HoverHandler { id: cyHov; cursorShape: win.dragFrom >= 0 ? Qt.ClosedHandCursor : Qt.PointingHandCursor }
                                        TapHandler { onTapped: { win.worldSel = cy.index; win.takeKeys(); } }
                                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (cy.c) win.cityMenu(cy.c, cy.index) }
                                        DragHandler {
                                            target: null
                                            yAxis.enabled: true; xAxis.enabled: false
                                            onActiveChanged: {
                                                if (active) { win.dragFrom = cy.index; win.dragDy = 0; win.worldSel = cy.index; }
                                                else if (win.dragFrom === cy.index) {
                                                    var to = cy.index + Math.round(win.dragDy / (win.cityH + Theme.s2));
                                                    win.dragFrom = -1; win.dragDy = 0;
                                                    win.moveZone(cy.index, to);
                                                }
                                            }
                                            onTranslationChanged: if (active) win.dragDy = translation.y
                                        }
                                    }
                                }
                            }
                        }
                        // the moment in question, read down through every city (clock-world-1212)
                        Rectangle {
                            visible: Theme.mxBleed && win.cities.length > 0
                            x: Math.round(win.bandX(cityFlick.width) + planAxis.xOf(win.planAt))
                            width: 1; height: Math.min(parent.height, cityCol.height)
                            color: Theme.mbA(0.14)
                        }
                        ScrollRail { flick: cityFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        SetEmpty {
                            visible: win.cities.length === 0
                            anchors.fill: parent
                            icon: "globe"
                            title: win.zoneBase.length === 0 && win.zones.length > 0 ? qsTr("Reading the time zones…") : qsTr("No cities yet")
                            text: qsTr("Type a city below — Berlin, Tokyo, Los Angeles — and press Enter.")
                        }
                    }

                    // add a city, with suggestions from the time-zone database
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: Theme.instBtnH
                        z: 20
                        RowLayout {
                            anchors.fill: parent
                            spacing: Theme.s3
                            SetField {
                                id: zoneField
                                Layout.fillWidth: true
                                placeholder: qsTr("Add a city — type a name like Berlin or a zone like Asia/Kolkata  (N)")
                                onEdited: function (t) { win.zoneDraft = t; win.sugSel = 0; }
                                onAccepted: win.addZone(win.suggestions.length ? win.suggestions[Math.min(win.sugSel, win.suggestions.length - 1)].zone : win.zoneDraft)
                                inputItem.Keys.onDownPressed: function (e) { win.sugSel = Math.min(win.suggestions.length - 1, win.sugSel + 1); e.accepted = true; }
                                inputItem.Keys.onUpPressed: function (e) { win.sugSel = Math.max(0, win.sugSel - 1); e.accepted = true; }
                                inputItem.Keys.onEscapePressed: function (e) {
                                    if (zoneField.text.length) { zoneField.text = ""; win.zoneDraft = ""; e.accepted = true; }
                                    else { win.takeKeys(); e.accepted = true; }
                                }
                            }
                            Ghost { icon: "plus"; mark: qsTr("Add"); onTapped: win.addZone(win.suggestions.length ? win.suggestions[0].zone : win.zoneDraft) }
                        }
                        // suggestions open UPWARD over the list
                        Item {
                            visible: zoneField.editing && win.suggestions.length > 0
                            x: 0; width: zoneField.width
                            height: sugCol.implicitHeight + Theme.s4
                            y: -height - Theme.s2
                            StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; floorOn: true; ground: Theme.swaElevated }
                            Column {
                                id: sugCol
                                x: Theme.s2; y: Theme.s2; width: parent.width - Theme.s4
                                Repeater {
                                    model: win.suggestions
                                    delegate: Item {
                                        id: sg
                                        required property var modelData
                                        required property int index
                                        width: sugCol.width; height: 34
                                        RoseFace { plain: true; asRow: true; on: win.sugSel === sg.index; pressed: rfTap1.pressed; hot: sgHov.hovered; anchors.fill: parent; radius: Theme.r1; color: win.sugSel === sg.index || sgHov.hovered ? Theme.soften(Theme.swaAccFill, 0.18) : "transparent" }
                                        Text {
                                            renderType: Theme.textCrisp
                                            x: Theme.s4; anchors.verticalCenter: parent.verticalCenter
                                            text: win.esc(sg.modelData.city) + "  <font color='" + Theme.swaTextSoft + "'>" + win.esc(sg.modelData.region) + " · " + CW.utcLabel(sg.modelData.utc) + "</font>"
                                            textFormat: Text.StyledText
                                            color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                                        }
                                        HoverHandler { id: sgHov; cursorShape: Qt.PointingHandCursor }
                                        TapHandler { id: rfTap1; onTapped: win.addZone(sg.modelData.zone) }
                                    }
                                }
                            }
                        }
                    }
                }

                // ═══ ALARMS ═══
                Item {
                    anchors.fill: parent
                    visible: win.page === "alarms"
                    // clock-world-1212: the day as a ring, the week as seven lines
                    ClockAlarmDay {
                        id: alDay
                        visible: Theme.mxBleed && win.alarms.length > 0
                        x: Theme.s6
                        width: parent.width - 2 * Theme.s6
                        height: 148
                        alarms: win.alarmDay
                        week: win.alarmWeek
                        now: { var d = new Date(win.nowMs); return (d.getHours() * 60 + d.getMinutes()) / 1440; }
                        nextF: { if (!win.nextAlarm) return -1; var d = new Date(win.nextAlarm.ts); return (d.getHours() * 60 + d.getMinutes()) / 1440; }
                        nextTime: win.nextAlarm ? Qt.formatTime(new Date(win.nextAlarm.ts), win.fmt) : ""
                        inText: win.nextAlarm ? win.durWords(win.nextAlarm.ts - win.nowMs) : ""
                        nextLabel: win.nextAlarm ? String(win.nextAlarm.a.text || "") : ""
                        nextWhen: win.nextAlarm ? Qt.formatDateTime(new Date(win.nextAlarm.ts), "ddd " + win.fmt) : ""
                        hours: win.h12 ? [Qt.formatTime(new Date(2000, 0, 1, 0, 0), "h AP"), "6", Qt.formatTime(new Date(2000, 0, 1, 12, 0), "h AP"), "6"] : ["0", "6", "12", "18"]
                    }
                    Flickable {
                        id: alFlick
                        anchors.fill: parent
                        anchors.topMargin: alDay.visible ? alDay.height + Theme.s6 : 0
                        anchors.rightMargin: Theme.s4
                        clip: true
                        contentWidth: width
                        contentHeight: alCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: alCol
                            width: parent.width
                            spacing: Theme.s2
                            Repeater {
                                model: win.alarms
                                delegate: Item {
                                    id: al
                                    required property var modelData
                                    required property int index
                                    readonly property var a: al.modelData
                                    readonly property date at: new Date(al.a.ts)
                                    readonly property double ring: win.nextRing(al.a)
                                    width: alCol.width
                                    height: 74
                                    Accessible.role: Accessible.ListItem
                                    Accessible.name: (al.a.text || qsTr("Alarm")) + ", " + Qt.formatTime(al.at, win.fmt)
                                        + (al.a.done ? ", " + qsTr("off") : "")
                                    RowCard { anchors.fill: parent; sel: win.alarmSel === al.index; lit: alHov.hovered; dim: al.a.done }
                                    Big {
                                        x: Theme.s6; anchors.verticalCenter: parent.verticalCenter
                                        px: 34
                                        text: win.bigTime(al.at)
                                        color: al.a.done ? Theme.swaTextLabel : Theme.swaTextValue
                                        Small { anchors.left: parent.right; anchors.leftMargin: Theme.s2; anchors.baseline: parent.baseline; visible: win.h12; text: Qt.formatTime(al.at, "AP") }
                                    }
                                    ColumnLayout {
                                        x: Theme.s6 + 150; anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x - 170
                                        spacing: 1
                                        Text {
                                            renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                            text: al.a.text || qsTr("Alarm"); color: al.a.done ? Theme.swaTextSoft : Theme.swaTextValue
                                            font.family: Theme.fUi; font.pixelSize: Theme.tBody + 1; font.weight: Font.DemiBold
                                        }
                                        Small {
                                            Layout.fillWidth: true
                                            text: win.repeatText(al.a) + " · " + win.soundName(al.a.sound)
                                        }
                                        Small {
                                            Layout.fillWidth: true
                                            color: al.a.done ? Theme.swaTextLabel : (win.skipped(al.a) ? Theme.swaWeaveGlow : Theme.swaIcePrime)
                                            text: al.a.done ? qsTr("Off") : al.ring < 0 ? qsTr("Rang — set it again to reuse")
                                                : (win.skipped(al.a) ? qsTr("Skipping one · ") : "") + qsTr("Rings in %1 · %2").arg(win.durWords(al.ring - win.nowMs)).arg(Qt.formatDateTime(new Date(al.ring), "ddd " + win.fmt))
                                        }
                                    }
                                    RowLayout {
                                        anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.s3
                                        Ghost { icon: "pen"; onTapped: win.editAlarm(al.a) }
                                        SetSwitch { checked: !al.a.done; onToggled: function (v) { if (v === al.a.done) Reminders.toggleDone(al.a.id); } }
                                    }
                                    HoverHandler { id: alHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: { win.alarmSel = al.index; win.takeKeys(); }
                                        onDoubleTapped: win.editAlarm(al.a)
                                    }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.alarmMenu(al.a, al.index) }
                                }
                            }
                        }
                    }
                    ScrollRail { flick: alFlick; anchors.right: parent.right; anchors.top: alFlick.top; anchors.bottom: parent.bottom }
                    SetEmpty {
                        visible: win.alarms.length === 0
                        anchors.fill: parent
                        icon: "bell"
                        title: qsTr("No alarms")
                        text: qsTr("New alarm (N) sets a time, which days it repeats, a label and its sound. Alarms ring even with this window closed.")
                    }
                }

                // ═══ TIMERS ═══
                ColumnLayout {
                    anchors.fill: parent
                    visible: win.page === "timers"
                    spacing: Theme.s4

                    // the composer: length, label, start / save
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: compCol.implicitHeight + 2 * Theme.s5 + compFrame.inset
                        SwaSlab { visible: !Theme.mxBleed; anchors.fill: parent; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.swaElevated }
                        BoardFrame { id: compFrame; anchors.fill: parent; pool: false; title: qsTr("New timer") }
                        ColumnLayout {
                            id: compCol
                            x: Theme.s5; y: Theme.s5 + compFrame.inset; width: parent.width - 2 * Theme.s5
                            spacing: Theme.s4
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s4
                                Stepper { id: hField0; value: win.newH; from: 0; to: 23; unit: qsTr("h"); onChanged: function (v) { win.newH = v; } }
                                Stepper { value: win.newM; from: 0; to: 59; unit: qsTr("min"); onChanged: function (v) { win.newM = v; } }
                                Stepper { value: win.newS; from: 0; to: 59; step: 5; unit: qsTr("s"); onChanged: function (v) { win.newS = v; } }
                                Item { Layout.fillWidth: true }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetField {
                                    id: newLabelField
                                    Layout.fillWidth: true
                                    placeholder: qsTr("Label — Tea, Laundry, Pizza…  (optional)")
                                    onEdited: function (t) { win.newLabel = t; }
                                    onAccepted: win.startComposer()
                                }
                                Ghost { icon: "star"; mark: qsTr("Save preset"); onTapped: win.savePreset() }
                                Ghost { icon: "play"; mark: qsTr("Start  %1").arg(win.hms(win.newH * 3600 + win.newM * 60 + win.newS)); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.startComposer() }
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Repeater {
                                    model: win.quickPresets
                                    delegate: Ghost {
                                        required property int modelData
                                        mark: win.presetLabel(modelData)
                                        onTapped: win.startNew(modelData, "")
                                    }
                                }
                                Repeater {
                                    model: win.presets
                                    delegate: Ghost {
                                        id: pz
                                        required property var modelData
                                        required property int index
                                        icon: "star"
                                        mark: (pz.modelData.label ? pz.modelData.label + " · " : "") + win.presetLabel(pz.modelData.sec)
                                        onTapped: win.startNew(pz.modelData.sec, pz.modelData.label)
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: Menu.openAtPointer([
                                                { label: qsTr("Start"), icon: "play", action: function () { win.startNew(pz.modelData.sec, pz.modelData.label); } },
                                                { label: qsTr("Remove preset"), icon: "x", action: function () { win.removePreset(pz.index); } }
                                            ], null, pz.mark, 0, 0)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s6
                    // the dial: the picked (or soonest) timer running down, or the length being set: drag the ring
                    Item {
                        Layout.preferredWidth: Math.min(280, parent.height, parent.width * 0.46)
                        Layout.fillHeight: true
                        ClockDial {
                            id: tmDial
                            deep: true
                            readonly property var t: win.dialTimer
                            readonly property double leftMs: tmDial.t ? win.timerLeft(tmDial.t) : 0
                            anchors.centerIn: parent
                            width: Math.min(parent.width, parent.height - 44); height: width
                            anchors.verticalCenterOffset: -22
                            frac: tmDial.t ? (tmDial.t.dur > 0 ? Math.max(0, Math.min(1, tmDial.leftMs / tmDial.t.dur)) : 1)
                                           : (win.newTotal >= 3600 && win.newTotal % 3600 === 0 ? 1 : (win.newTotal % 3600) / 3600)
                            tone: tmDial.t && !tmDial.t.done ? (tmDial.leftMs < 10000 ? "bad" : tmDial.leftMs < 60000 ? "hot" : "plain") : "plain"
                            dim: tmDial.t !== null && tmDial.t.done === true
                            settable: tmDial.t === null
                            tip: tmDial.t === null
                            second: tmDial.t ? win.secondOf(tmDial.leftMs) : -1
                            label: tmDial.t ? (tmDial.t.text || qsTr("Timer")) + ", " + win.hms(tmDial.leftMs / 1000) : qsTr("Timer length, %1. Arrow keys change the minutes.").arg(win.hms(win.newTotal))
                            onTurned: function (f) { win.newM = Math.round(f * 60) % 60; win.newS = 0; }
                            onTapped: { if (tmDial.t) win.toggleTimer(tmDial.t); else win.startComposer(); }
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width
                                spacing: Theme.s1
                                Small {
                                    Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: parent.width
                                    text: (tmDial.t ? (tmDial.t.text || qsTr("Timer")) : qsTr("Set a timer")).toUpperCase()
                                    font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro
                                }
                                Big {
                                    Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: parent.width
                                    horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18
                                    px: Math.round(tmDial.width * 0.15)
                                    text: tmDial.t ? win.hms(tmDial.leftMs / 1000) : win.hms(win.newTotal)
                                    color: tmDial.t && tmDial.t.done ? Theme.swaTextSoft : Theme.swaTextValue
                                }
                                Small {
                                    Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: parent.width
                                    horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; maximumLineCount: 2
                                    text: tmDial.t ? (tmDial.t.done ? qsTr("Paused · click to go on") : qsTr("ends %1").arg(Qt.formatTime(new Date(tmDial.t.ts), win.fmt)))
                                                   : qsTr("Drag the ring · click to start")
                                }
                            }
                        }
                        // the dial's timer, in the hand: pause, a minute more, again from the top, cancel
                        RowLayout {
                            visible: tmDial.t !== null
                            anchors.horizontalCenter: tmDial.horizontalCenter
                            anchors.top: tmDial.bottom; anchors.topMargin: Theme.s3
                            spacing: Theme.s2
                            Ghost { icon: tmDial.t && tmDial.t.done ? "play" : "pause"; onTapped: if (tmDial.t) win.toggleTimer(tmDial.t) }
                            Ghost { mark: "+1:00"; onTapped: if (tmDial.t) Reminders.addTimerTime(tmDial.t.id, 60) }
                            Ghost { icon: "refresh"; onTapped: if (tmDial.t) Reminders.restartTimer(tmDial.t.id) }
                            Ghost { icon: "x"; onTapped: if (tmDial.t) win.cancelTimer(tmDial.t) }
                        }
                    }
                    // running and paused timers
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Flickable {
                            id: tmFlick
                            anchors.fill: parent
                            anchors.rightMargin: Theme.s4
                            clip: true
                            contentWidth: width
                            contentHeight: tmCol.height
                            boundsBehavior: Flickable.StopAtBounds
                            Column {
                                id: tmCol
                                width: parent.width
                                spacing: Theme.s2
                                Repeater {
                                    model: win.timers
                                    delegate: Item {
                                        id: tm
                                        required property var modelData
                                        required property int index
                                        readonly property var t: tm.modelData
                                        readonly property double remain: win.timerLeft(tm.t)
                                        readonly property bool wide: tm.width >= 440      // beside the dial the row is short: it keeps pause and cancel, the dial has the rest
                                        width: tmCol.width
                                        height: tm.wide ? 76 : 60
                                        Accessible.role: Accessible.ListItem
                                        Accessible.name: (tm.t.text || qsTr("Timer")) + ", " + win.hms(tm.remain / 1000)
                                            + (tm.t.done ? ", " + qsTr("Paused") : "")
                                        RowCard { anchors.fill: parent; sel: win.timerSel === tm.index; lit: tmHov.hovered }
                                        Big {
                                            x: tm.wide ? Theme.s6 : Theme.s5; y: tm.wide ? Theme.s4 : Theme.s3
                                            px: tm.wide ? 30 : 22
                                            text: win.hms(tm.remain / 1000)
                                            color: tm.t.done ? Theme.swaTextSoft : tm.remain < 10000 ? Theme.swaDangerMi : tm.remain < 60000 ? Theme.swaWeaveGlow : Theme.swaTextValue
                                        }
                                        Small {
                                            x: tm.wide ? Theme.s6 : Theme.s5; anchors.bottom: parent.bottom; anchors.bottomMargin: tm.wide ? Theme.s4 : Theme.s3
                                            width: tm.wide ? parent.width * 0.5 : tmBtns.x - x - Theme.s3
                                            text: tm.t.text + " · " + (tm.t.done ? qsTr("Paused") : qsTr("ends %1").arg(Qt.formatTime(new Date(tm.t.ts), win.fmt)))
                                                  + (tm.t.dur ? " · " + win.hms(tm.t.dur / 1000) : "")
                                        }
                                        // progress
                                        Item {
                                            anchors.left: parent.left; anchors.leftMargin: Theme.s6 + 160
                                            anchors.right: tmBtns.left; anchors.rightMargin: Theme.s5
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 6
                                            visible: width >= 24
                                            Rectangle { anchors.fill: parent; radius: 3; color: Theme.soften(Theme.swaWashInk, 0.08) }
                                            Rectangle {
                                                height: parent.height; radius: 3
                                                width: parent.width * win.timerFrac(tm.t)
                                                gradient: Gradient { orientation: Gradient.Horizontal
                                                    GradientStop { position: 0; color: Theme.swaLitLook[3] }
                                                    GradientStop { position: 1; color: Theme.swaWeaveGlow } }
                                                opacity: tm.t.done ? (Theme.rose ? 0.74 : 0.5) : 1
                                            }
                                        }
                                        RowLayout {
                                            id: tmBtns
                                            anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: Theme.s2
                                            Ghost { icon: tm.t.done ? "play" : "pause"; onTapped: win.toggleTimer(tm.t) }
                                            Ghost { visible: tm.wide; mark: "+1:00"; onTapped: Reminders.addTimerTime(tm.t.id, 60) }
                                            Ghost { visible: tm.wide; icon: "refresh"; onTapped: Reminders.restartTimer(tm.t.id) }
                                            Ghost { icon: "x"; onTapped: win.cancelTimer(tm.t) }
                                        }
                                        HoverHandler { id: tmHov }
                                        TapHandler { onTapped: { win.timerSelId = tm.t.id; win.takeKeys(); } onDoubleTapped: win.toggleTimer(tm.t) }
                                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.timerMenu(tm.t, tm.index) }
                                    }
                                }
                            }
                        }
                        ScrollRail { flick: tmFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        SetEmpty {
                            visible: win.timers.length === 0
                            anchors.fill: parent
                            icon: "clock"
                            title: qsTr("No timers running")
                            text: qsTr("Drag the ring, pick a length above or tap a preset. Run as many as you like; each one can be paused, extended and restarted, and they ring with this window closed.")
                        }
                    }
                    }
                }

                // ═══ STOPWATCH ═══
                RowLayout {
                    anchors.fill: parent
                    visible: win.page === "stopwatch"
                    spacing: Theme.s6
                    // the dial: the light is the second hand, once round a minute; each lap of the last minute is marked
                    Item {
                        Layout.preferredWidth: Math.min(340, parent.height - 20, parent.width * 0.54)
                        Layout.fillHeight: true
                        ClockDial {
                            id: swDial
                            deep: true
                            readonly property double ms: win.swMs()
                            anchors.centerIn: parent
                            width: Math.min(parent.width, parent.height); height: width
                            frac: (swDial.ms % 60000) / 60000
                            second: (swDial.ms % 60000) / 1000; sweep: true
                            dim: !win.swRun && swDial.ms > 0
                            tip: true
                            marks: win.swMarks
                            label: qsTr("Stopwatch, %1").arg(win.swFmt(swDial.ms))
                            onTapped: win.swToggle()
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width
                                spacing: Theme.s1
                                Small {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: (win.swRun ? qsTr("Running") : swDial.ms > 0 ? qsTr("Stopped") : qsTr("Ready")).toUpperCase()
                                    font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro
                                }
                                Big {
                                    Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: parent.width
                                    horizontalAlignment: Text.AlignHCenter; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 18
                                    px: Math.round(swDial.width * 0.14)
                                    text: win.swFmt(swDial.ms)
                                    color: win.swRun ? Theme.swaTextValue : (swDial.ms > 0 ? Theme.swaTextSoft : Theme.swaTextLabel)
                                }
                                Small {
                                    Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: parent.width
                                    text: win.laps.length ? qsTr("Lap %1 · %2").arg(win.laps.length + 1).arg(win.swFmt(swDial.ms - win.laps[0].total))
                                                          : qsTr("Space · L laps · R resets")
                                }
                            }
                        }
                    }
                    ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    // the lap table
                    RowLayout {
                        Layout.fillWidth: true
                        visible: win.laps.length > 0
                        spacing: Theme.s4
                        AppCap { ruled: true; ruleFade: win.lapStats.best <= 0; label: qsTr("Laps"); Layout.fillWidth: true }
                        Small { text: win.lapStats.best > 0 ? qsTr("Average %1").arg(win.swFmt(win.lapStats.avg)) : "" }
                        Ghost { icon: "copy"; mark: lapList.width >= 360 ? qsTr("Copy laps") : ""; onTapped: win.copyText(win.lapsText()) }
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        SetEmpty {
                            visible: Theme.mxBleed && win.laps.length === 0
                            anchors.fill: parent
                            icon: "clock"
                            title: qsTr("No laps yet")
                            text: qsTr("Press L while the stopwatch runs. The fastest and the slowest lap are marked, and the average is kept above the list.")
                        }
                        ListView {
                            id: lapList
                            anchors.fill: parent
                            anchors.rightMargin: Theme.s4
                            clip: true
                            spacing: Theme.s1
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.laps
                            delegate: Item {
                                id: lp
                                required property var modelData
                                width: lapList.width
                                height: 36
                                readonly property bool best: win.lapStats.best === lp.modelData.n
                                readonly property bool worst: win.lapStats.worst === lp.modelData.n
                                readonly property bool wide: lp.width >= 360        // beside the dial: lap, its mark, its time (the running total is in Copy)
                                RowCard { anchors.fill: parent; lit: lpHov.hovered }
                                Text { renderType: Theme.textCrisp; x: Theme.s5; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: qsTr("Lap %1").arg(lp.modelData.n); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                                Text {
                                    renderType: Theme.textCrisp; x: lp.wide ? parent.width * 0.3 : Theme.s5 + 62; anchors.verticalCenter: parent.verticalCenter
                                    visible: lp.best || lp.worst
                                    textFormat: Text.PlainText
                                    text: lp.best ? qsTr("FASTEST") : qsTr("SLOWEST")
                                    color: lp.best ? Theme.swaIcePrime : Theme.swaWeaveGlow
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro; font.letterSpacing: Theme.trackMicro
                                }
                                Big { x: lp.wide ? parent.width * 0.48 : parent.width - width - Theme.s5; anchors.verticalCenter: parent.verticalCenter; px: Theme.tBody + 2; text: win.swFmt(lp.modelData.lap); color: lp.best ? Theme.swaIcePrime : lp.worst ? Theme.swaWeaveGlow : Theme.swaTextValue }
                                Big { visible: lp.wide; anchors.right: parent.right; anchors.rightMargin: Theme.s5; anchors.verticalCenter: parent.verticalCenter; px: Theme.tBody + 2; text: win.swFmt(lp.modelData.total); color: Theme.swaTextSoft }
                                HoverHandler { id: lpHov }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: Menu.openAtPointer([
                                        { label: qsTr("Copy this lap"), icon: "copy", action: function () { win.copyText(qsTr("Lap %1  %2  (total %3)").arg(lp.modelData.n).arg(win.swFmt(lp.modelData.lap)).arg(win.swFmt(lp.modelData.total))); } },
                                        { label: qsTr("Copy all laps"), icon: "list", hint: "Ctrl+C", action: function () { win.copyText(win.lapsText()); } }
                                    ], null, qsTr("Lap %1").arg(lp.modelData.n), 0, 0)
                                }
                            }
                        }
                        ScrollRail { flick: lapList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                    }
                }

                // ═══ FOCUS ═══
                RowLayout {
                    anchors.fill: parent
                    visible: win.page === "focus"
                    spacing: Theme.s6

                    // the ring
                    Item {
                        Layout.preferredWidth: Math.min(300, parent.height - 20, parent.width * 0.4)
                        Layout.fillHeight: true
                        ClockDial {
                            id: ring
                            deep: true
                            anchors.centerIn: parent
                            width: Math.min(parent.width, parent.height); height: width
                            frac: win.focusTimer ? win.timerFrac(win.focusTimer) : 0
                            second: win.focusTimer ? win.secondOf(win.timerLeft(win.focusTimer)) : -1
                            dim: (win.focusRun !== null && win.focusRun.phase !== "work") || (win.focusTimer !== null && win.focusTimer.done === true)
                            label: qsTr("Focus")
                        }
                        ColumnLayout {
                            anchors.centerIn: ring
                            spacing: Theme.s2
                            Small { Layout.alignment: Qt.AlignHCenter; text: win.focusRun ? win.phaseName(win.focusRun.phase).toUpperCase() : qsTr("READY") }
                            Big {
                                Layout.alignment: Qt.AlignHCenter
                                px: 52
                                text: win.focusTimer ? win.hms(win.timerLeft(win.focusTimer) / 1000) : win.hms(win.focus.work * 60)
                                color: win.focusTimer && win.focusTimer.done ? Theme.swaTextSoft : Theme.swaTextValue
                            }
                            Row {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: Theme.s2
                                Repeater {
                                    model: win.focus.rounds
                                    // done = white, the one you are in = lit, still to come = a ring
                                    delegate: MbDot {
                                        required property int index
                                        readonly property int at: win.focusRun ? win.focusRun.round - 1 + (win.focusRun.phase !== "work" ? 1 : 0) : 0
                                        width: 7; height: 7
                                        hollow: index > at || !win.focusRun
                                        tone: index < at ? "plain" : "live"
                                    }
                                }
                            }
                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: Theme.s2
                                Ghost { visible: win.focusRun !== null; icon: "next"; mark: qsTr("Skip"); onTapped: win.focusSkip() }
                                Ghost { visible: win.focusRun !== null; icon: "x"; mark: qsTr("End"); onTapped: win.focusStop(false) }
                            }
                        }
                    }

                    // settings + today
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Theme.s3
                        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Session") }
                        RowLayout { spacing: Theme.s4; Small { Layout.preferredWidth: 96; text: qsTr("Focus") } Stepper { wrap: false; from: 5; to: 120; step: 5; value: win.focus.work; unit: qsTr("min"); onChanged: function (v) { win.setFocus("work", v); } } }
                        RowLayout { spacing: Theme.s4; Small { Layout.preferredWidth: 96; text: qsTr("Short break") } Stepper { wrap: false; from: 1; to: 30; value: win.focus.short; unit: qsTr("min"); onChanged: function (v) { win.setFocus("short", v); } } }
                        RowLayout { spacing: Theme.s4; Small { Layout.preferredWidth: 96; text: qsTr("Long break") } Stepper { wrap: false; from: 5; to: 60; step: 5; value: win.focus.long; unit: qsTr("min"); onChanged: function (v) { win.setFocus("long", v); } } }
                        RowLayout { spacing: Theme.s4; Small { Layout.preferredWidth: 96; text: qsTr("Rounds") } Stepper { wrap: false; from: 1; to: 12; value: win.focus.rounds; unit: ""; onChanged: function (v) { win.setFocus("rounds", v); } } }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Small { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: qsTr("Do Not Disturb while focusing") }
                            SetSwitch { checked: win.focus.dnd; onToggled: function (v) { win.setFocus("dnd", v); } }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Small { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: qsTr("Start the next round after a break by itself") }
                            SetSwitch { checked: win.focus.auto; onToggled: function (v) { win.setFocus("auto", v); } }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Small { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: qsTr("Play a chime when a block ends") }
                            SetSwitch { checked: win.focus.chime; onToggled: function (v) { win.setFocus("chime", v); } }
                        }
                        // TODAY: every block, newest last
                        AppCap { ruled: true; Layout.fillWidth: true; id: todayCap; label: qsTr("Today · %1").arg(win.sessionsToday.length === 1 ? qsTr("1 block") : qsTr("%1 blocks").arg(win.sessionsToday.length)); Layout.topMargin: Theme.s3 }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Small { visible: win.sessionsToday.length === 0; text: qsTr("No focus yet today — start one with the ring.") }
                            Repeater {
                                model: win.sessionsToday
                                delegate: Rectangle { property color swaInk: Theme.swaFill(modelData.ok ? Theme.swaWeaveGlow : Theme.swaTextValue, modelData.ok ? 0.16 : 0.07); SwaPool {}
                                    required property var modelData
                                    height: 24; width: sLab.implicitWidth + Theme.s5; radius: 4
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(modelData.ok ? Theme.swaWeaveGlow : Theme.swaTextValue, modelData.ok ? 0.16 : 0.07)
                                    border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(modelData.ok ? Theme.swaWeaveGlow : Theme.swaTextValue, 0.30)
                                    Text { id: sLab; anchors.centerIn: parent; renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: CW.fmtTime(new Date(modelData.t).getHours(), new Date(modelData.t).getMinutes(), win.fmt) + " · " + modelData.min + " min" + (modelData.ok ? "" : " · " + qsTr("stopped early"))
                                        color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                                }
                            }
                        }
                        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("This week"); Layout.topMargin: Theme.s3 }
                        // seven days of focused minutes
                        Item {
                            id: weekBox
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 80
                            Layout.maximumHeight: 148          // T-0218: the week stands under its name, not at the foot of a tall window
                            readonly property int mx: Math.max(30, Math.max.apply(null, win.weekFocus.map(function (d) { return d.min; })))
                            Row {
                                id: bars
                                anchors.fill: parent
                                anchors.bottomMargin: 18
                                spacing: Theme.s3
                                Repeater {
                                    model: win.weekFocus
                                    delegate: Item {
                                        id: wd
                                        required property var modelData
                                        width: (bars.width - 6 * Theme.s3) / 7
                                        height: bars.height
                                        Rectangle {        // T-0218: a count rises from wine into copper, as every one of the look
                                            visible: Theme.mxBleed
                                            anchors.bottom: parent.bottom
                                            width: wd.width; radius: 4
                                            height: Math.max(3, (wd.height - 16) * wd.modelData.min / weekBox.mx)
                                            opacity: wd.modelData.today ? 1 : 0.72
                                            gradient: Gradient {
                                                GradientStop { position: 0; color: wd.modelData.min > 0 ? Theme.meterCopper : Theme.wineLine }
                                                GradientStop { position: 1; color: wd.modelData.min > 0 ? Theme.meterWine : Theme.wineLine }
                                            }
                                        }
                                        Rectangle { property color swaInk: modelData.today ? Theme.swaWeaveGlow : Theme.swaFill(Theme.swaIcePrime, 0.42); SwaPool {}
                                            visible: !Theme.mxBleed
                                            anchors.bottom: parent.bottom
                                            width: parent.width; radius: 4
                                            height: Math.max(3, (parent.height - 16) * modelData.min / weekBox.mx)
                                            color: Theme.mxBleed ? "transparent" : modelData.today ? Theme.swaWeaveGlow : Theme.soften(Theme.swaIcePrime, 0.42)
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: parent.height - Math.max(3, (parent.height - 16) * modelData.min / weekBox.mx) - 16
                                            visible: modelData.min > 0
                                            textFormat: Text.PlainText
                                            text: modelData.min + "m"; color: Theme.swaTextSoft
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            anchors.top: parent.bottom; anchors.topMargin: 2
                                            textFormat: Text.PlainText
                                            text: modelData.day; color: modelData.today ? Theme.swaTextValue : Theme.swaTextLabel
                                            font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                        }
                                    }
                                }
                            }
                        }
                        Small { text: qsTr("Today %1 · this week %2").arg(win.durWords(win.todayFocus * 60000)).arg(win.durWords(win.weekFocus.reduce(function (s, d) { return s + d.min; }, 0) * 60000)) }
                        Item { Layout.fillHeight: true }          // what a tall window has left over
                    }
                }

                // ── undo bar ──
                Item {
                    visible: win.undo !== null
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.s3
                    width: undoRow.implicitWidth + 2 * Theme.s5
                    height: 44
                    z: 30
                    StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; floorOn: true; ground: Theme.swaElevated }
                    RowLayout {
                        id: undoRow
                        anchors.centerIn: parent
                        spacing: Theme.s4
                        Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: win.undo ? win.undo.text : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                        Ghost { mark: qsTr("Undo  Ctrl+Z"); on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.doUndo() }
                    }
                }
            }
        }
    }

    // ══ sheets ═════════════════════════════════════════════════════════════
    AskSheet { id: ask; anchors.fill: parent; z: 90 }
    CalSheet {
        id: edSheet
        shown: win.edOpen
        title: win.edId.length ? qsTr("Edit alarm") : qsTr("New alarm")
        subtitle: qsTr("Rings in %1").arg(win.durWords(win.nextAt(win.edH, win.edM, win.edDaysNow(), win.edRepeat === "once") - win.nowMs))
        cardW: 520
        onCancelled: { win.edOpen = false; }
        onClosed: win.takeKeys()
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s4
            Stepper { value: win.edH; from: 0; to: 23; onChanged: function (v) { win.edH = v; } }
            Big { px: Theme.tTitle; text: ":" }
            Stepper { value: win.edM; from: 0; to: 59; onChanged: function (v) { win.edM = v; } }
            Small { visible: win.h12; text: win.clockText(win.edH, win.edM) }
        }
        SetField {
            id: edLabelField
            Layout.fillWidth: true
            placeholder: qsTr("Label — Wake up, Meds, School run…")
            onEdited: function (t) { win.edLabel = t; }
            onAccepted: win.saveAlarm()
        }
        AppCap { label: qsTr("Repeat") }
        AppSeg {
            options: [{ value: "once", label: qsTr("Once") }, { value: "daily", label: qsTr("Every day") },
                      { value: "weekdays", label: qsTr("Weekdays") }, { value: "weekends", label: qsTr("Weekends") },
                      { value: "custom", label: qsTr("Pick days") }]
            value: win.edRepeat
            onSelected: function (v) { win.edRepeat = v; if (v === "custom" && win.edDays.length === 0) win.edDays = [0, 1, 2, 3, 4]; }
        }
        Flow {
            visible: win.edRepeat === "custom"
            Layout.fillWidth: true
            spacing: Theme.s2
            Repeater {
                model: [qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat"), qsTr("Sun")]
                delegate: Ghost {
                    required property var modelData
                    required property int index
                    mark: modelData
                    on: win.edDays.indexOf(index) >= 0
                    onTapped: {
                        var d = win.edDays.slice(), i = d.indexOf(index);
                        if (i >= 0) d.splice(i, 1); else d.push(index);
                        win.edDays = d;
                    }
                }
            }
        }
        AppCap { label: qsTr("Sound") }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            Ghost { icon: "prev"; onTapped: win.edSound = (win.edSound + Reminders.soundChoices.length - 1) % Reminders.soundChoices.length }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: win.soundName(Reminders.soundChoices[win.edSound])
                color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody
            }
            Ghost { icon: "next"; onTapped: win.edSound = (win.edSound + 1) % Reminders.soundChoices.length }
            Ghost { icon: "sound"; mark: qsTr("Preview"); onTapped: Sys.playSound(Reminders.soundChoices[win.edSound] || "alert") }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.s3
            spacing: Theme.s3
            SetButton {
                visible: win.edId.length > 0
                danger: true; icon: "trash"; text: qsTr("Delete")
                onClicked: { var a = Reminders.get(win.edId); win.edOpen = false; if (a) win.removeAlarm(a); }
            }
            Item { Layout.fillWidth: true }
            SetButton { ghost: true; text: qsTr("Cancel"); onClicked: win.edOpen = false }
            SetButton { primary: true; icon: "check"; text: qsTr("Save"); onClicked: win.saveAlarm() }
        }
    }
    CalSheet {
        shown: win.rnOpen
        title: win.rnKind === "zone" ? qsTr("Name this clock") : qsTr("Rename timer")
        subtitle: win.rnKind === "zone" ? qsTr("Call it what you think of it as — “Mom”, “Office”. Leave empty for the city's own name.") : ""
        cardW: 440
        onCancelled: win.rnOpen = false
        onClosed: win.takeKeys()
        SetField { id: rnField; Layout.fillWidth: true; onAccepted: win.doRename() }
        RowLayout {
            Layout.fillWidth: true
            Item { Layout.fillWidth: true }
            SetButton { ghost: true; text: qsTr("Cancel"); onClicked: win.rnOpen = false }
            SetButton { primary: true; text: qsTr("Save"); onClicked: win.doRename() }
        }
    }
    CalSheet {
        shown: win.keysOpen
        title: qsTr("Clock shortcuts")
        cardW: 520
        onCancelled: win.keysOpen = false
        onClosed: win.takeKeys()
        Repeater {
            model: [
                [qsTr("Ctrl+1 … 5"), qsTr("World · Alarms · Timers · Stopwatch · Focus")],
                [qsTr("N"), qsTr("New city, alarm or timer")],
                [qsTr("Up / Down"), qsTr("Move the selection")],
                [qsTr("Enter"), qsTr("Edit the alarm · start the timer")],
                [qsTr("Space"), qsTr("Alarm on/off · pause/resume · stopwatch · focus")],
                [qsTr("Delete"), qsTr("Remove the selected item (Ctrl+Z undoes)")],
                [qsTr("Alt+Up / Alt+Down"), qsTr("Reorder cities (or drag them)")],
                [qsTr("[  ]  0"), qsTr("Compare times an hour back / forward · now")],
                [qsTr("S"), qsTr("Skip the next alarm · skip a focus phase")],
                [qsTr("L · R · Ctrl+C"), qsTr("Lap · reset · copy laps")],
                [qsTr("Enter · Z"), qsTr("While ringing: dismiss · snooze 5 min")],
                [qsTr("Menu / Shift+F10"), qsTr("The selected item's menu")]
            ]
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s4
                Text { renderType: Theme.textCrisp; Layout.preferredWidth: 150; textFormat: Text.PlainText; text: modelData[0]; color: Theme.swaIcePrime; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel }
                Small { Layout.fillWidth: true; text: modelData[1]; wrapMode: Text.WordWrap }
            }
        }
    }
}
