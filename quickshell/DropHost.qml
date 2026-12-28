// Nyxus Suxyn — DROP-HOST (T-0248): the one live host of the top drop-down.
//
// Everything DropGlance.qml draws and does comes from here: the clock, the forecast cache, what comes
// next today, the machine's readings, what runs right now, the scratch folder and its editor draft, the
// recent files, the clipboard and the notification history. It was a part of PullGlance.qml; it stands
// in a file of its own so the sheet can be opened with the REAL host in a plain window (the window test,
// the pictures) while PullGlance keeps only the edge and the hanging sheet.
//
// COST AT REST: nothing. Every reader below starts from refresh(), which runs when `open` turns true;
// the clock, the song's progress and the graphics record run only while `open` is true. While the sheet
// is shut this object holds its last values and asks nothing.
//
// DATA (every source is one the shell already has):
//   scratch   ~/.local/share/nyxus/scratch/ (files), .draft.json (unsaved draft + the remembered page)
//   run       sh -c: write the file, cd to its folder, `timeout 60 <interp> <file>`;
//             interpreter from a FIXED table (bash/python3/node/lua), stdout and
//             stderr collected separately, exit code + wall time shown inline
//   files     ~/.local/share/recently-used.xbel (as Start's RECENT) + open via nyxus-open
//   downloads ~/Downloads: files a browser is still writing (*.part, *.crdownload), read once per pull
//   clipboard `nyxus-clipboard json|copy|copy-pin|pin|unpin|delete|wipe` (as the Clipboard app)
//   notices   Sys.notifHistory (Sys.qml keeps + persists the history)
//   glance    forecast.json cache · calendar-io.py range · Reminders · Sys + its histories ·
//             MediaSource · UpdateWatch · Bus.sessionHolds (a copy in Files) · SystemClock
//
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import QtQuick
import "ScratchSyntax.js" as Syn
import "NyxOpen.js" as NyxOpen

Scope {
    id: glanceHost

    // the sheet is down: set by whoever shows it (PullGlance.qml live)
    property bool open: false
    onOpenChanged: if (glanceHost.open) glanceHost.refresh()

    SystemClock { id: clock; precision: SystemClock.Minutes; enabled: glanceHost.open }

    // T-0248: the machine's readings run at the vitals cadence while the sheet is open — the same
    // hold the Vitals widget and Start take; Sys polls nothing on this account while the sheet is shut
    Binding { target: Sys; property: "vitalsActive"; value: true; when: glanceHost.open }

    readonly property string home: Quickshell.env("HOME")

    // ── clock ──
    readonly property string clockTime: Qt.formatDateTime(clock.date, Prefs.timeFmt)
    readonly property string clockDate: Qt.formatDateTime(clock.date, "ddd d MMM")
    readonly property string clockLong: Qt.formatDateTime(clock.date, "dddd, d MMMM")
    // the week of the year as the calendar counts it (ISO 8601: the week that holds the year's first Thursday)
    readonly property int clockWeek: {
        var d = new Date(clock.date.getFullYear(), clock.date.getMonth(), clock.date.getDate());
        d.setDate(d.getDate() + 3 - (d.getDay() + 6) % 7);
        var w1 = new Date(d.getFullYear(), 0, 4);
        return 1 + Math.round(((d.getTime() - w1.getTime()) / 86400000 - 3 + (w1.getDay() + 6) % 7) / 7);
    }

    // ── weather (forecast-io.py cache, flattened) ──
    property var fx: null
    readonly property bool wxHas: !!fx && fx.ok === true
    readonly property var _now: wxHas ? fx.now : ({})
    readonly property string wxTemp: wxHas ? (_now.temp + "°") : "—"
    readonly property string wxCond: wxHas ? String(_now.text || "") : ""
    readonly property string wxKind: wxHas ? (_now.kind || "clouds") : "clouds"
    readonly property bool wxDay: wxHas ? (_now.day !== false) : true
    readonly property string wxHiLo: (wxHas && fx.days && fx.days.length) ? ("H " + fx.days[0].hi + "°  L " + fx.days[0].lo + "°") : ""
    // where the forecast is for, and an OLD forecast named as old: the cache is only as fresh as its last fetch
    readonly property string wxPlace: wxHas && fx.place ? String(fx.place.name || (typeof fx.place === "string" ? fx.place : "")).toUpperCase() : ""
    readonly property string wxOld: {
        if (!glanceHost.wxHas || !(fx.at > 0)) return "";
        var age = clock.date.getTime() / 1000 - fx.at;
        return age > 3 * 3600 ? qsTr("FROM %1").arg(Qt.formatDateTime(new Date(fx.at * 1000), age > 86400 ? "d MMM" : Prefs.timeFmt)) : "";
    }
    // T-0248: the next hours, straight from the cache the Weather app and widgets share
    readonly property var wxHours: {
        if (!glanceHost.wxHas || !fx.hours) return [];
        var out = [], hs = fx.hours;
        for (var i = 0; i < hs.length && out.length < 6; i++) {
            var h = hs[i];
            if (typeof h.temp !== "number") continue;
            out.push({ h: h.h, temp: h.temp, kind: h.kind || "clouds", pop: Math.max(0, Math.min(100, Number(h.pop) || 0)), day: h.day !== false });
        }
        return out;
    }

    // ── T-0248: WHAT COMES NEXT TODAY (the calendar's helper + Reminders, read at pull time) ──
    property var calEventsToday: []     // [{ms, time, title, colour}]
    property bool calRead: false        // the helper has answered this open
    property bool calFailed: false      // it died or spoke ill
    // VER-0656: only what is still to come. The helper's answer is sifted against the time once, when it arrives;
    // a sheet held open past an event, or a later pull whose helper died, would go on showing the old row as "now".
    // So every row is held against the clock HERE, each time the clock moves: a row whose minute has passed is
    // gone. (The clock counts in whole minutes: a row stays through the minute it begins in, and never after it.)
    readonly property var nextToday: {
        var out = [], i, now = clock.date.getTime();
        for (i = 0; i < glanceHost.calEventsToday.length; i++)
            if (glanceHost.calEventsToday[i].ms >= now) out.push(glanceHost.calEventsToday[i]);
        var rem = Reminders.upcoming(4), end = new Date(now); end.setHours(23, 59, 59, 999);
        for (i = 0; i < rem.length; i++) {
            if (!(rem[i].ts >= now) || rem[i].ts > end.getTime()) continue;
            out.push({ ms: rem[i].ts, time: Qt.formatTime(new Date(rem[i].ts), Prefs.timeFmt),
                       title: rem[i].text || qsTr("Reminder"), colour: "", kind: "reminder" });
        }
        out.sort(function (a, b) { return a.ms - b.ms; });
        out = out.slice(0, 4);
        for (i = 0; i < out.length; i++) out[i] = Object.assign({}, out[i], { away: glanceHost._away(out[i].ms - now) });
        return out;
    }
    // how far off a time is. A time that has passed is never "now": it has no words at all.
    function _away(ms) {
        if (!(ms >= 0)) return "";
        var m = Math.round(ms / 60000);
        if (m < 1) return qsTr("now");
        if (m < 60) return qsTr("in %1 min").arg(m);
        var h = Math.floor(m / 60), r = m % 60;
        return r === 0 ? qsTr("in %1 h").arg(h) : qsTr("in %1 h %2 min").arg(h).arg(r);
    }

    // ── T-0248: the machine (every value is one Sys already keeps; the Binding above sets the cadence) ──
    // Sys keeps the last minutes of the processor, the memory and the heat. It keeps none of the graphics chip, so
    // that one is written down here, only while the sheet is open, and begun again at each pull: a line never
    // joins readings that stand minutes apart.
    property var histGpu: []
    Connections {
        target: Sys
        enabled: glanceHost.open
        // one graphics sample for each reading Sys takes: no clock of its own
        function onHistCpuChanged() {
            if (!Sys.hasGpu) return;
            var h = glanceHost.histGpu.slice(-(Sys.histCap - 1));
            h.push(Sys.gpuPercent);
            glanceHost.histGpu = h;
        }
    }
    // `read`: Sys has taken a reading at all. Before that every figure is a dash, never a zero.
    readonly property bool vitRead: Sys.histCpu.length > 0
    readonly property var vit: [
        { key: "cpu", name: qsTr("Processor"), val: Sys.cpuPercent, unit: "%", side: Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : "", hist: Sys.histCpu, has: true, read: glanceHost.vitRead },
        { key: "gpu", name: qsTr("Graphics"), val: Sys.gpuPercent, unit: "%", side: Sys.gpuTempC > 0 ? Sys.gpuTempC + " °C" : "", hist: glanceHost.histGpu, has: Sys.hasGpu || !glanceHost.vitRead, read: glanceHost.vitRead && Sys.hasGpu },
        { key: "mem", name: qsTr("Memory"), val: Sys.memPercent, unit: "%", side: Sys.memText, hist: Sys.histMem, has: true, read: glanceHost.vitRead },
        // the hottest part, the reading Sys keeps the record of; a machine with no sensor shows a dash
        { key: "temp", name: qsTr("Heat"), val: Sys.tempC, unit: "°C", side: Sys.tempC > 0 ? qsTr("hottest part") : "", hist: Sys.histTemp, has: true, read: Sys.tempC > 0 }
    ]
    // the network in Sys's own words ("1.2 M"): netPercent is only a share of a rolling peak, never shown as a figure
    readonly property string netLine: Sys.hasNet && Sys.netText !== "" && Sys.netText !== "—" ? qsTr("NETWORK %1").arg(Sys.netText) : ""

    // ── T-0248: running right now ──
    readonly property bool battHas: Sys.hasBattery
    readonly property int battPct: Sys.batteryPercent
    readonly property bool battCharging: Sys.batteryChargingNow
    readonly property int updCount: UpdateWatch.count
    readonly property string updChecked: UpdateWatch.checkedLabel
    readonly property bool updEver: UpdateWatch.checkedAt > 0
    readonly property bool updRestart: UpdateWatch.restartNeeded
    // what else runs right now: a copy or a move in Files (it holds the session end, Bus.sessionHolds), and what a
    // browser is still writing into Downloads (read once per pull, with the recent files)
    property var downloads: []          // [{ name, size }]
    readonly property var jobs: {
        var out = [], h = Bus.sessionHolds, k;
        for (k in h) out.push({ kind: "hold", key: String(h[k].key || k), name: String(h[k].name || ""), line: String(h[k].reason || "") });
        for (k = 0; k < glanceHost.downloads.length; k++)
            out.push({ kind: "download", key: "", name: qsTr("Download"), line: glanceHost.downloads[k].name + (glanceHost.downloads[k].size ? "  ·  " + glanceHost.downloads[k].size : "") });
        return out;
    }
    function showJob(j) {
        if (!j) return;
        Bus.pullDownOpen = false;
        if (j.kind === "hold") Bus.showSessionHold(j.key);
        else glanceHost.openPath("~/Downloads");
    }
    readonly property string mpArt: MediaSource.artUrl
    readonly property bool mpCanPrev: MediaSource.canGoPrevious
    readonly property bool mpCanNext: MediaSource.canGoNext
    function mpToggle() { MediaSource.togglePlaying(); }
    function mpPrev() { MediaSource.previous(); }
    function mpNext() { MediaSource.next(); }
    // a reading opens its app (brief rule 5); the switches stay in the flyout
    function openApp(which) {
        Bus.pullDownOpen = false;
        if (which === "weather") Bus.openWeather();
        else if (which === "sysmon") Bus.openSysmon();
        else if (which === "calendar") Bus.openCalendar();
        else if (which === "clock") Bus.openClockApp();
        else if (which === "media") Bus.openMedia();
        else if (which === "store") UpdateWatch.openStore();
    }

    // ── now playing (MediaSource) ──
    property int _mpTick: 0
    readonly property bool mpHas: MediaSource.present
    readonly property string mpTitle: MediaSource.displayTitle || ""
    readonly property string mpSub: MediaSource.displaySubtitle || ""
    readonly property bool mpPlaying: MediaSource.playing
    readonly property real _mpPos: glanceHost._mpTick >= 0 ? MediaSource.positionSec() : 0      // read again at each tick
    readonly property real mpFrac: MediaSource.lengthSec > 0 ? Math.max(0, Math.min(1, _mpPos / MediaSource.lengthSec)) : -1
    function _fmt(sec) {
        if (!(sec >= 0)) return "";
        var s = Math.floor(sec), m = Math.floor(s / 60), h = Math.floor(m / 60);
        function p(n) { return (n < 10 ? "0" : "") + n; }
        return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
    }
    readonly property string mpTimes: MediaSource.lengthSec > 0 ? (_fmt(_mpPos) + " / " + _fmt(MediaSource.lengthSec)) : ""

    // ── SCRATCH & SCRIPTS ────────────────────────────────────────────
    readonly property string scratchDir: home + "/.local/share/nyxus/scratch"
    property var scratchFiles: []
    property string draftText: ""
    property string draftPath: ""
    property string draftLang: "sh"
    property int page: 0                // 0 the glance, 1 the script editor: remembered with the draft
    function setPage(n) {
        n = n === 1 ? 1 : 0;
        if (n === glanceHost.page) return;
        glanceHost.page = n;
        draftSave.restart();
    }
    property int loadSeq: 0
    property string loadText: ""
    property string loadPath: ""
    property string loadLang: "sh"
    property string saveStatus: ""
    property bool runBusy: false
    property string runOut: ""
    property string runErr: ""
    property int runExit: -1
    property string runCmd: ""
    property real runMs: 0
    property real _runT0: 0

    // "~/x" and bare names land somewhere sane; the owner can still type any absolute path
    function _abs(p) {
        var s = String(p || "").trim();
        if (s === "") return "";
        if (s === "~") return glanceHost.home;
        if (s.slice(0, 2) === "~/") return glanceHost.home + s.slice(1);
        if (s.charAt(0) !== "/") return glanceHost.scratchDir + "/" + s;
        return s;
    }
    function newScratchPath(lang) {
        return glanceHost.scratchDir + "/scratch-" + Qt.formatDateTime(new Date(), "yyyyMMdd-HHmm") + "." + Syn.ext(lang);
    }
    function setDraft(text, path, lang) {
        glanceHost.draftText = text; glanceHost.draftPath = path; glanceHost.draftLang = lang;
        draftSave.restart();
    }
    function _flashSave(msg) { glanceHost.saveStatus = msg; saveFlash.restart(); }
    function saveFile(path, text) {
        var p = glanceHost._abs(path);
        if (p === "") return;
        if (text.length > 120000) { glanceHost._flashSave(qsTr("Too large to save here")); return; }
        saveProc.command = ["sh", "-c", 'mkdir -p "$(dirname "$P")" && printf %s "$T" > "$P"'];
        saveProc.environment = ({ P: p, T: text });
        saveProc.running = false;
        saveProc.running = true;
    }
    // RUN is explicit: the Run button (or Ctrl+Enter) saves the file, then runs
    // THAT file with the interpreter for its language — a fixed table, never
    // anything parsed out of the text — under `timeout 60`, in the file's folder.
    function runScript(path, text, lang) {
        var p = glanceHost._abs(path), bin = Syn.runner(lang);
        if (p === "" || bin === "" || glanceHost.runBusy) return;
        if (text.length > 120000) { glanceHost._flashSave(qsTr("Too large to run here")); return; }
        glanceHost.runOut = ""; glanceHost.runErr = ""; glanceHost.runExit = -1;
        glanceHost.runCmd = bin + " " + p;
        glanceHost._runT0 = Date.now();
        glanceHost.runBusy = true;
        runProc.command = ["sh", "-c", 'mkdir -p "$(dirname "$P")" && printf %s "$T" > "$P" && cd "$(dirname "$P")" && exec timeout 60 "$R" "$P"'];
        runProc.environment = ({ P: p, T: text, R: bin });
        runProc.running = true;
    }
    function stopRun() { runProc.running = false; }
    function openScratch(path) {
        scratchFile.path = "";
        scratchFile.path = path;
    }
    function _size(b) {
        if (!(b > 0)) return "";
        return b >= 1073741824 ? (b / 1073741824).toFixed(1) + " GB" : b >= 1048576 ? Math.round(b / 1048576) + " MB" : Math.max(1, Math.round(b / 1024)) + " KB";
    }
    function _ago(ts) {
        var s = Math.max(0, Math.round(Date.now() / 1000 - ts));
        if (s < 90) return qsTr("just now");
        var m = Math.round(s / 60);
        if (m < 60) return qsTr("%1 min ago").arg(m);
        var h = Math.round(m / 60);
        if (h < 24) return qsTr("%1 h ago").arg(h);
        var d = Math.round(h / 24);
        return d === 1 ? qsTr("yesterday") : qsTr("%1 days ago").arg(d);
    }

    // ── QUICK FILES ──
    property var recentFiles: []
    property var places: []
    function openPath(p) {
        var a = glanceHost._abs(p);
        if (a === "") return;
        Quickshell.execDetached(NyxOpen.open(a));
        Bus.pullDownOpen = false;
    }

    // ── CLIPBOARD (nyxus-clipboard: cliphist + pins; the same tool the Clipboard app uses) ──
    property var clipEntries: []
    function _clipRun(args) {
        clipAct.command = ["nyxus-clipboard"].concat(args);
        clipAct.running = false;
        clipAct.running = true;
    }
    function clipCopy(e) { glanceHost._clipRun(e.pinned ? ["copy-pin", e.pinKey] : ["copy", e.id]); }
    function clipPin(e) { glanceHost._clipRun(e.pinned ? ["unpin", e.pinKey] : ["pin", e.id]); }
    function clipWipe() { glanceHost._clipRun(["wipe"]); }
    // Phase 10: one entry out of the history (a pin is unpinned; a history entry is `cliphist delete`d)
    function clipDelete(e) { glanceHost._clipRun(e.pinned ? ["unpin", e.pinKey] : ["delete", e.id]); }

    // ── NOTIFICATION HISTORY (Sys keeps it; see Sys.qml § notification HISTORY) ──
    readonly property var notifHistory: Sys.notifHistory
    function clearHistory() { Sys.clearHistory(); }
    // Phase 10: per-notice actions for the history's right-click
    function historyRemove(n) { Sys.removeHistory(n.ts, n.summary); }
    function muteApp(app) { if (app) Sys.setAppNotifyRule(app, "allow", false); }
    function notifySettings() { Bus.pullDownOpen = false; Bus.openSettings("notifications"); }

    // ── file actions shared by Quick files and the scratch list (Phase 10) ──
    // The same `act` verbs the desktop's and Start's menus use; Open with / Properties are the Files
    // app's own sheets (one picker, one properties view in the system).
    function fileAct(action, p) {
        var a = glanceHost._abs(p);
        if (a === "") return;
        Quickshell.execDetached(["nyxus-context-menu.sh", "act", action, a]);
        if (action === "open-folder" || action === "open-terminal") Bus.pullDownOpen = false;
        if (action === "trash") trashRefresh.restart();
    }
    function filesSheet(kind, p) {
        var a = glanceHost._abs(p);
        if (a === "") return;
        Bus.pullDownOpen = false;
        Quickshell.execDetached(["sh", "-c",
            'qs ipc call files at "$(dirname -- "$2")" >/dev/null 2>&1; exec qs ipc call files sheet "$1" "$2"',
            "sh", kind, a]);
    }
    function copyText(s) { if (s !== undefined && String(s).length) Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }

    // pull-time refresh: nothing runs while the sheet is shut
    function refresh() {
        glanceHost.histGpu = [];
        wxFile.reload();
        glanceHost.listScratch();
        recentsProc.running = false; recentsProc.running = true;
        clipList.running = false; clipList.running = true;
        glanceHost.calRead = false;
        glanceHost.calFailed = false;
        var d0 = Qt.formatDate(new Date(), "yyyy-MM-dd");
        var d1 = Qt.formatDate(new Date(Date.now() + 86400000), "yyyy-MM-dd");
        calProc.command = ["python3", Quickshell.shellPath("calendar-io.py"), "range", d0, d1, "visible"];
        calProc.running = false; calProc.running = true;
    }
    function listScratch() { scratchLs.running = false; scratchLs.running = true; }

    // T-0248: today's remaining events, read once per pull from the helper the Calendar widget uses.
    // Four faces: unread shows a quiet dash, a dead helper is said, an answered empty day is honest.
    Process {
        id: calProc
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j || j.ok !== true) { glanceHost.calFailed = true; return; }
                    var evs = j.events || [], now = Date.now(), end = new Date(); end.setHours(23, 59, 59, 999);
                    for (var i = 0; i < evs.length; i++) {
                        var e = evs[i];
                        if (e.all_day) continue;                     // timed rows only: "comes next" is a time
                        var t = Date.parse(String(e.due || ""));
                        if (!(t > now) || t > end.getTime()) continue;
                        out.push({ ms: t, time: Qt.formatTime(new Date(t), Prefs.timeFmt),
                                   title: String(e.title || ""), colour: String(e.colour || ""), kind: "event" });
                    }
                    glanceHost.calEventsToday = out;
                    glanceHost.calRead = true;
                    glanceHost.calFailed = false;
                } catch (err) { glanceHost.calFailed = true; }
            }
        }
        onExited: function (code) { if (code !== 0) glanceHost.calFailed = true; }
    }

    // weather cache (read-only view; the widgets own the fetcher)
    FileView {
        id: wxFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/forecast.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: wxFile.reload()
        onLoaded: { try { glanceHost.fx = JSON.parse(wxFile.text()); } catch (e) {} }
    }
    // the unsaved draft survives a shut sheet and a shell restart
    FileView {
        id: draftFile
        path: glanceHost.scratchDir + "/.draft.json"
        blockLoading: true
        printErrors: false
        onLoaded: {
            try {
                var d = JSON.parse(draftFile.text());
                glanceHost.draftText = String(d.text || ""); glanceHost.draftPath = String(d.path || "");
                glanceHost.draftLang = String(d.lang || "sh");
                glanceHost.page = Number(d.page) === 1 ? 1 : 0;
            } catch (e) {}
        }
    }
    Timer {
        id: draftSave
        interval: 1200
        onTriggered: {
            draftWrite.environment = ({ D: glanceHost.scratchDir,
                J: JSON.stringify({ text: glanceHost.draftText.slice(0, 120000), path: glanceHost.draftPath, lang: glanceHost.draftLang, page: glanceHost.page }) });
            draftWrite.running = false;
            draftWrite.running = true;
        }
    }
    Process {
        id: draftWrite
        command: ["sh", "-c", 'mkdir -p "$D" && printf %s "$J" > "$D/.draft.json"']
    }
    // opening a scratch file
    FileView {
        id: scratchFile
        path: ""
        blockLoading: false
        printErrors: false
        onLoaded: {
            glanceHost.loadText = String(scratchFile.text());
            glanceHost.loadPath = scratchFile.path;
            var l = Syn.langOfPath(scratchFile.path);
            glanceHost.loadLang = l !== "" ? l : "txt";
            glanceHost.loadSeq = glanceHost.loadSeq + 1;
        }
    }
    Timer { id: saveFlash; interval: 3500; onTriggered: glanceHost.saveStatus = "" }
    Process {
        id: saveProc
        command: ["true"]
        onExited: function (code) {
            glanceHost._flashSave(code === 0 ? qsTr("saved %1").arg(Qt.formatTime(new Date(), Prefs.timeFmtSeconds)) : qsTr("save failed (%1)").arg(code));
            glanceHost.listScratch();
        }
    }
    Process {
        id: runProc
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: { var t = String(text); glanceHost.runOut = t.length > 20000 ? t.slice(0, 20000) + "\n… (truncated)" : t; }
        }
        stderr: StdioCollector {
            onStreamFinished: { var t = String(text); glanceHost.runErr = t.length > 20000 ? t.slice(0, 20000) + "\n… (truncated)" : t; }
        }
        onExited: function (code) {
            glanceHost.runExit = code;
            glanceHost.runMs = Date.now() - glanceHost._runT0;
            glanceHost.runBusy = false;
            glanceHost.listScratch();
        }
    }
    // the scratch folder, newest first
    Process {
        id: scratchLs
        command: ["python3", "-c",
            "import os,sys\n"
            + "d=sys.argv[1]\n"
            + "try: names=os.listdir(d)\n"
            + "except Exception: sys.exit(0)\n"
            + "rows=[]\n"
            + "for n in names:\n"
            + "    p=os.path.join(d,n)\n"
            + "    if n.startswith('.') or not os.path.isfile(p): continue\n"
            + "    rows.append((os.path.getmtime(p),n,p))\n"
            + "rows.sort(reverse=True)\n"
            + "for m,n,p in rows[:24]: print('%d\\t%s\\t%s' % (m,n,p))\n",
            glanceHost.scratchDir]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], lines = String(text).split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var q = lines[i].split("\t");
                    if (q.length < 3) continue;
                    out.push({ name: q[1], path: q[2], ago: glanceHost._ago(parseInt(q[0])) });
                }
                glanceHost.scratchFiles = out;
            }
        }
    }
    // recent files (the shared XDG list Start also reads) + the folders that exist
    Process {
        id: recentsProc
        command: ["python3", "-c",
            "import os,sys,time,urllib.parse\n"
            + "import xml.etree.ElementTree as ET\n"
            + "H=os.path.expanduser('~')\n"
            + "for n in ('Documents','Downloads','Pictures','Music','Videos','Projects'):\n"
            + "    if os.path.isdir(os.path.join(H,n)): print('#P\\t%s\\t%s' % (n, os.path.join(H,n)))\n"
            + "try:\n"
            + "    D=os.path.join(H,'Downloads')\n"
            + "    for n in sorted(os.listdir(D)):\n"
            + "        p=os.path.join(D,n)\n"
            + "        if n.endswith(('.part','.crdownload','.download')) and os.path.isfile(p) and time.time()-os.path.getmtime(p)<120:\n"
            + "            print('#D\\t%s\\t%d' % (n.rsplit('.',1)[0], os.path.getsize(p)))\n"
            + "except Exception: pass\n"
            + "try: root=ET.parse(os.path.join(H,'.local/share/recently-used.xbel')).getroot()\n"
            + "except Exception: sys.exit(0)\n"
            + "out=[]\n"
            + "for b in root.iter('bookmark'):\n"
            + "    h=b.get('href') or ''\n"
            + "    if not h.startswith('file://'): continue\n"
            + "    f=urllib.parse.unquote(h[7:])\n"
            + "    if not os.path.isfile(f): continue\n"
            + "    out.append((b.get('visited') or b.get('modified') or '', f))\n"
            + "out.sort(reverse=True)\n"
            + "seen=set()\n"
            + "for _,f in out:\n"
            + "    if f in seen: continue\n"
            + "    seen.add(f)\n"
            + "    print('%s\\t%s\\t%d\\t%s' % (os.path.basename(f), os.path.basename(os.path.dirname(f)), os.path.getmtime(f), f))\n"
            + "    if len(seen)>=30: break\n"]
        stdout: StdioCollector {
            onStreamFinished: {
                var rec = [], pl = [], dl = [], lines = String(text).split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i].trim()) continue;
                    var q = lines[i].split("\t");
                    if (q[0] === "#P") { pl.push({ name: q[1], path: q[2] }); continue; }
                    if (q[0] === "#D") { dl.push({ name: q[1], size: glanceHost._size(parseInt(q[2])) }); continue; }
                    if (q.length < 4) continue;
                    rec.push({ name: q[0], sub: q[1] + " · " + glanceHost._ago(parseInt(q[2])), path: q[3] });
                }
                glanceHost.recentFiles = rec;
                glanceHost.downloads = dl;
                glanceHost.places = [{ name: "Home", path: glanceHost.home }].concat(pl);
            }
        }
    }
    // clipboard history
    Process {
        id: clipList
        command: ["nyxus-clipboard", "json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { glanceHost.clipEntries = (JSON.parse(String(text)).entries || []).slice(0, 60); }
                catch (e) { glanceHost.clipEntries = []; }
            }
        }
    }
    Process {
        id: clipAct
        command: ["true"]
        onExited: { clipList.running = false; clipList.running = true; }
    }
    // a scratch file moved to the Trash drops out of the list once `gio trash` has run
    Timer { id: trashRefresh; interval: 600; onTriggered: glanceHost.listScratch() }
    // keep the song's progress moving while the sheet is open
    Timer {
        running: glanceHost.open && MediaSource.playing
        interval: 1000; repeat: true
        onTriggered: glanceHost._mpTick++
    }
}
