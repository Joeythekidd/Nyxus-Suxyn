pragma ComponentBehavior: Bound
// Nyxus Suxyn — SCREENSHOT. The capture hub: region · window · screen · last region · text (OCR) · colour,
// a delay timer with an on-screen countdown, what happens after (copy / open the editor), screen recording,
// the library of shots with per-shot actions (annotate, Viewer, copy, copy path, pin, share, Trash), and the
// options behind it (folder, filename template, format, pointer, sound). The editor is ShotEditor.qml.
//
// Kit: AppSeg (pages, the delay, what happens after, filters), AppGhost + AppBar (the action bar), AppCap,
// BoardFrame (every panel), AppSheet (the one confirm). 560 x 480 is the window; from 900 px on the pages stand in panels
// side by side, down to the window's foot (T-0266). The Capture page is handed in (`captureFace`): Screenshot.qml builds it.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "NyxOpen.js" as NyxOpen
import "ShotDoc.js" as Doc
import "./storekit"

AppWindow {
    id: hub

    titleText: qsTr("Screenshot")
    iconName: "nyxus-screenshot"
    subtitleText: qsTr("Region · window · screen")
    open: Bus.screenshotOpen
    onDismissed: Bus.screenshotOpen = false
    implicitWidth: 560
    implicitHeight: 480
    minimumSize: Qt.size(480, 400)

    property Component captureFace: null          // the Capture page (Screenshot.qml); it may answer `key(ev)` before the hub does

    signal annotateRequested(string path)
    signal pinRequested(string path)
    signal viewerRequested(string path)
    signal trashClosed()

    // ── preferences (~/.config/nyxus/screenshot.json; screenshot-io.py reads the same file) ──
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property var defaults: ({
        delay: 0, edit: false, copy: true, cursor: false, sound: false, format: "png",
        template: "nyxus-%Y%m%d-%H%M%S",
        folder: hub.home + "/Pictures/Screenshots", share: hub.home + "/Pictures/Shared"
    })
    property var p: hub.defaults
    function pref(k) { return hub.p[k] !== undefined ? hub.p[k] : hub.defaults[k]; }
    function setPref(k, v) {
        hub.prefQ.push({ k: k, v: v, was: hub.p[k] });
        hub.showPref(k, v);
        hub.savePref();
    }
    function showPref(k, v) {
        var n = {};
        for (var a in hub.p) n[a] = hub.p[a];
        if (v === undefined) delete n[k]; else n[k] = v;
        hub.p = n;
    }
    // One after the other, and each with an answer (T-0276): what was not saved goes back to what it was, and says so.
    property var prefQ: []
    readonly property bool saving: prefAsk.open || recCmd.open || wallAsk.open      // the window is kept built until these have ended
    function savePref() {
        if (!prefAsk.open && hub.prefQ.length) prefAsk.put(["python3", hub.io(), "setpref", hub.prefQ[0].k, JSON.stringify(hub.prefQ[0].v)]);
    }
    HelperAsk {
        id: prefAsk
        onAnswered: function (text) {
            var j = hub.said(text), q = hub.prefQ.shift(), next = hub.prefQ.filter(function (x) { return x.k === q.k; })[0];
            if (j.ok) { if (q.k === "folder" || q.k === "format") hub.refresh(); }
            else {
                if (next) next.was = q.was; else hub.showPref(q.k, q.was);
                hub.status = j.error ? qsTr("Not saved: %1").arg(j.error) : qsTr("Not saved: no answer came.");
            }
            hub.savePref();
        }
    }
    // what a helper said; {} when that is no answer
    function said(text) { try { return JSON.parse(text) || {}; } catch (e) { return {}; } }
    FileView {
        id: prefFile
        path: hub.home + "/.config/nyxus/screenshot.json"
        blockLoading: true
        printErrors: false
        atomicWrites: true
        watchChanges: true
        onFileChanged: prefFile.reload()
        onLoaded: {
            try {
                var j = JSON.parse(prefFile.text()), n = {};
                for (var a in hub.defaults) n[a] = hub.defaults[a];
                for (var b in j) n[b] = j[b];
                hub.prefQ.forEach(function (q) { n[q.k] = q.v; });          // on their way there
                hub.p = n;
            } catch (e) { }
        }
    }
    readonly property int delay: hub.pref("delay")
    readonly property bool narrow: hub.width < 520
    readonly property bool wide: hub.width >= 900 && hub.height >= 640

    // ── the library ─────────────────────────────────────────────────
    property var shots: []
    property int libCount: 0
    property int libToday: 0
    property real libBytes: 0
    property string libDir: ""
    readonly property bool libKnown: hub.libDir !== ""      // the list has been read: before that no figure is shown for it
    property string libFault: ""                            // why the last reading of it failed (T-0276)
    readonly property bool libEmpty: hub.libKnown && hub.libFault === "" && hub.shots.length === 0
    property var peek: null                  // the capture under the pointer, told in the head line
    property double now: Date.now()          // the drawn day moves on while the window is open
    Timer { interval: 20000; repeat: true; running: hub.open; triggeredOnStart: true; onTriggered: hub.now = Date.now() }
    readonly property string todayKey: Qt.formatDate(new Date(hub.now), "yyyy-MM-dd")
    property int recCols: 3                  // how many captures stand side by side on the Recents page
    property string selPath: ""
    property string status: ""
    property string page: "capture"
    property string scope: "today"
    property string askTrash: ""
    readonly property var latest: hub.shots.length > 0 ? hub.shots[0] : null
    readonly property var selShot: {
        for (var i = 0; i < hub.shots.length; i++) if (hub.shots[i].path === hub.selPath) return hub.shots[i];
        return null;
    }
    readonly property var view: {
        var today = Qt.formatDate(new Date(), "yyyy-MM-dd"), out = [];
        for (var i = 0; i < hub.shots.length; i++)
            if (hub.scope === "all" || hub.shots[i].day === today) out.push(hub.shots[i]);
        return out;
    }
    readonly property real viewBytes: {
        var b = 0;
        for (var i = 0; i < hub.view.length; i++) b += hub.view[i].bytes;
        return b;
    }
    readonly property var groups: {
        var g = [], idx = {};
        for (var i = 0; i < hub.view.length; i++) {
            var d = hub.view[i].day;
            if (idx[d] === undefined) { idx[d] = g.length; g.push({ day: d, label: hub.dayLabel(d), shots: [] }); }
            g[idx[d]].shots.push(hub.view[i]);
        }
        return g;
    }

    function io() { return Quickshell.shellPath("screenshot-io.py"); }   // the running tree, wherever it is installed
    function refresh() { recAsk.put(["python3", hub.io(), "recents", "120", "all"]); }
    onOpenChanged: if (open) hub.refresh(); else uiLinger.restart()

    function dayLabel(d) {
        var t = new Date(), y = new Date(t.getTime() - 86400000);
        if (d === Qt.formatDate(t, "yyyy-MM-dd")) return qsTr("Today");
        if (d === Qt.formatDate(y, "yyyy-MM-dd")) return qsTr("Yesterday");
        var p = d.split("-");
        return Qt.formatDate(new Date(+p[0], +p[1] - 1, +p[2]), "dddd d MMMM");
    }
    function human(b) {
        if (b < 1024) return b + " B";
        if (b < 1048576) return Math.round(b / 1024) + " KB";
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " MB";
        return (b / 1073741824).toFixed(1) + " GB";
    }
    function ago(mt) {
        var s = Math.max(0, Math.round(Date.now() / 1000 - mt));
        if (s < 60) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.round(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.round(s / 3600));
        return qsTr("%1 d ago").arg(Math.round(s / 86400));
    }
    function dims(s) { return s.w > 0 ? s.w + " × " + s.h : ""; }
    function info(s) {
        var a = [];
        if (hub.dims(s) !== "") a.push(hub.dims(s));
        a.push(hub.human(s.bytes));
        a.push(hub.ago(s.mtime));
        return a.join("  ·  ");
    }
    function nextName() {
        var t = Doc.fmtTemplate(hub.pref("template") || hub.defaults.template, new Date(), "region", hub.libToday + 1);
        return t + (hub.pref("format") === "jpg" ? ".jpg" : ".png");
    }

    // ── capturing ───────────────────────────────────────────────────
    property string pending: ""
    property bool counting: false
    property int remaining: 0
    property int total: 0
    readonly property var modeNames: ({
        region: qsTr("Region"), window: qsTr("Window"), fullscreen: qsTr("Screen"),
        lastregion: qsTr("Last region"), text: qsTr("Text"), eyedrop: qsTr("Colour"), scroll: qsTr("Scrolling")
    })
    readonly property bool busy: hub.pending.length > 0

    function shoot(mode, secs) {
        if (hub.busy) return;
        var d = secs === undefined ? hub.delay : secs;
        hub.pending = mode;
        hub.status = "";
        Bus.screenshotOpen = false;
        if (d > 0) {
            hub.remaining = d; hub.total = d; hub.counting = true;
            tick.restart();
        } else hideTimer.restart();
    }
    function cancelPending() {
        tick.stop(); hideTimer.stop();
        hub.counting = false; hub.pending = "";
        hub.status = qsTr("Cancelled.");
        Bus.screenshotOpen = true;
    }
    Timer {
        id: tick
        interval: 1000
        repeat: true
        onTriggered: {
            hub.remaining--;
            if (hub.remaining <= 0) { tick.stop(); hub.counting = false; hideTimer.restart(); }
        }
    }
    Timer {
        id: hideTimer
        interval: 220
        onTriggered: {
            hub.capOut = true;
            if (hub.pending === "scroll") {
                scrollProc.command = ["python3", hub.io(), "scroll"].concat(hub.scrollRegion !== "" ? [hub.scrollRegion] : []);
                hub.scrollRegion = "";
                scrollProc.running = false;
                scrollProc.running = true;
                return;
            }
            capProc.command = ["python3", hub.io(), hub.pending === "eyedrop" ? "eyedrop" : hub.pending];
            capProc.running = false;
            capProc.running = true;
        }
    }
    function rec(kind) {
        recCmd.put(["python3", hub.io(), "record", kind], kind);
        hub.status = "";                       // that it records is told by the recorder's own mark (RecordWatch)
        if (kind !== "stop") Bus.screenshotOpen = false;
    }

    HelperAsk {
        id: recAsk
        limit: 20000
        onAnswered: function (text) {
            var j = hub.said(text);
            if (j.ok !== true || !Array.isArray(j.shots) || !j.dir) { hub.libFault = j.error || qsTr("The captures could not be read."); return; }
            hub.shots = j.shots;
            hub.libCount = j.count || 0;
            hub.libToday = j.today || 0;
            hub.libBytes = j.bytes || 0;
            hub.libDir = j.dir;
            hub.libFault = "";
        }
    }
    // A capture ends with an answer or without one. Without one the window comes back and says so (T-0276).
    property bool capOut: false
    function capEnded(p) {
        if (p.running || !hub.capOut) return;
        hub.scrolling = false;
        hub.capDone({ ok: false });
    }
    Process {
        id: capProc
        running: false
        onRunningChanged: if (!capProc.running) Qt.callLater(hub.capEnded, capProc)
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("Capture did not finish.") }; }
                hub.capDone(j);
            }
        }
    }
    // the scrolling capture streams {"progress":…} lines and ends with the result
    property bool scrolling: false
    property var scrollInfo: ({ frames: 0, height: 0, region: "" })
    property string scrollRegion: ""
    function ocrOpen(path) { Bus.screenshotOpen = true; hub.ocr(path); }
    function scrollStop() { Quickshell.execDetached(["python3", hub.io(), "scrollstop"]); hub.status = qsTr("Stitching…"); }
    Process {
        id: scrollProc
        running: false
        command: ["true"]
        stdout: SplitParser {
            onRead: function (line) {
                var j;
                try { j = JSON.parse(line); } catch (e) { return; }
                if (j.progress) { hub.scrolling = true; hub.scrollInfo = j.progress; if (j.progress.region) hub.scrollGeom = j.progress.region; }
                else { hub.scrolling = false; hub.capDone(j); }
            }
        }
        onRunningChanged: if (!scrollProc.running) Qt.callLater(hub.capEnded, scrollProc)
    }
    property string scrollGeom: ""
    function capDone(j) {
        hub.capOut = false;
        hub.pending = "";
        if (j.ok && j.path) {
            hub.status = qsTr("Saved %1").arg(j.path.replace(/^.*\//, "")) + (j.frames ? qsTr("  ·  %1 frames, %2 px tall").arg(j.frames).arg(j.h) : "") + (hub.pref("copy") ? qsTr("  ·  copied") : "");
            hub.selPath = j.path;
            hub.refresh();
            if (hub.pref("edit")) { hub.annotateRequested(j.path); return; }
        } else if (j.ok && j.ocrPath) {
            hub.status = qsTr("Reading the text…");
            Bus.screenshotOpen = true;
            hub.ocr(j.ocrPath);
            return;
        } else if (j.ok && j.text !== undefined) {
            hub.status = qsTr("Copied %1 characters of text").arg(j.chars);
        } else if (j.ok && j.color) {
            hub.status = qsTr("Colour %1 copied").arg(j.color);
        } else if (j.error === "cancelled") hub.status = qsTr("Cancelled.");
        else hub.status = j.error || qsTr("Capture did not finish.");
        Bus.screenshotOpen = true;
        hub.refresh();
    }
    HelperAsk {
        id: recCmd
        onAnswered: function (text, kind) {
            var j = hub.said(text);
            if (j.ok) { if (kind === "stop") hub.status = qsTr("Recording stop sent."); return; }
            hub.status = j.error || (kind === "stop" ? qsTr("The recorder could not be stopped.") : qsTr("The recording did not start."));
            Bus.screenshotOpen = true;
        }
    }
    HelperAsk {
        id: wallAsk
        limit: 30000
        onAnswered: function (text) { var j = hub.said(text); hub.status = j.ok ? qsTr("Wallpaper set") : j.error || qsTr("The wallpaper was not set."); }
    }

    Py { id: pyA }
    Py { id: pyB }
    component Py: Process {
        id: py
        property var done: null
        stdout: StdioCollector {
            onStreamFinished: {
                var j;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: "no answer" }; }
                if (py.done) py.done(j);
            }
        }
        function call(args, cb) {
            py.done = cb;
            py.command = ["python3", hub.io()].concat(args);
            py.running = false;
            py.running = true;
        }
    }

    // ── per-shot actions ────────────────────────────────────────────
    function copyShot(s) { pyA.call(["copy", s.path], function (j) { hub.status = j.ok ? qsTr("Copied %1 to the clipboard").arg(s.name) : j.error; }); }
    function copyPath(s) { pyA.call(["copytext", s.path], function (j) { hub.status = j.ok ? qsTr("Path copied") : j.error; }); }
    function shareShot(s) { pyB.call(["share", s.path], function (j) { hub.status = j.ok ? qsTr("Copied to %1").arg(j.dir) : j.error; }); }
    function trashShot(path) {
        pyB.call(["trash", path], function (j) {
            hub.status = j.ok ? qsTr("Moved to the Trash") : j.error;
            if (j.ok && hub.selPath === path) hub.selPath = "";
            hub.refresh();
        });
    }
    function reveal(path) { Quickshell.execDetached(NyxOpen.open(path.replace(/\/[^\/]*$/, ""))); }
    function shotEntries(s) {
        return [
            { label: qsTr("Annotate"), icon: "pen", hint: "Enter", action: function () { hub.annotateRequested(s.path); } },
            { label: qsTr("Open in Photos"), icon: "img", hint: "Space", action: function () { hub.viewerRequested(s.path); } },
            { separator: true },
            { label: qsTr("Copy image"), icon: "copy", hint: "Ctrl+C", action: function () { hub.copyShot(s); } },
            { label: qsTr("Copy text from the picture"), icon: "shot-ocr", action: function () { hub.ocr(s.path); } },
            { label: qsTr("Copy path"), icon: "clip", hint: "Ctrl+Shift+C", action: function () { hub.copyPath(s); } },
            { label: qsTr("Pin to screen"), icon: "shot-pin", action: function () { hub.pinRequested(s.path); } },
            { label: qsTr("Share to folder"), icon: "share", action: function () { hub.shareShot(s); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { hub.reveal(s.path); } },
            { label: qsTr("Set as wallpaper"), icon: "img", action: function () { hub.status = qsTr("Setting the wallpaper…"); wallAsk.put(["python3", Quickshell.shellPath("viewer-io.py"), "wallpaper", s.path]); } },
            { separator: true },
            { label: qsTr("Move to Trash"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { hub.askTrash = s.path; } }
        ];
    }

    // ── Phase 10: the keyboard, everywhere in the hub ─────────────────
    // Capture page: R region · W window · S screen · L last region · T copy text · P scrolling page · C colour.
    // Recents: arrows move (by one and by row), Home/End, Enter annotates, Space opens in Photos, Ctrl+C copies the
    // image, Ctrl+Shift+C the path, Delete asks to trash, Menu / Shift+F10 the shot's menu. Ctrl+1..3 pages.
    function moveSel(d) {
        var v = hub.view;
        if (!v.length) return;
        var i = -1;
        for (var k = 0; k < v.length; k++) if (v[k].path === hub.selPath) { i = k; break; }
        i = i < 0 ? 0 : Math.max(0, Math.min(v.length - 1, i + d));
        hub.selPath = v[i].path;
    }
    function onKey(ev) {
        var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier;
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_3) { hub.page = ["capture", "recents", "options"][k - Qt.Key_1]; return true; }
        if (hub.page === "capture" && !ctrl && !hub.busy) {
            var m = { "R": "region", "W": "window", "S": "fullscreen", "L": "lastregion", "T": "text", "C": "eyedrop", "P": "scroll" }[String(ev.text || "").toUpperCase()];
            if (m) { hub.shoot(m); return true; }
        }
        if (hub.page !== "recents") return false;
        var s = hub.selShot;
        if (k === Qt.Key_Right) { hub.moveSel(1); return true; }
        if (k === Qt.Key_Left) { hub.moveSel(-1); return true; }
        if (k === Qt.Key_Down) { hub.moveSel(hub.recCols); return true; }
        if (k === Qt.Key_Up) { hub.moveSel(-hub.recCols); return true; }
        if (k === Qt.Key_Home) { hub.moveSel(-1e6); return true; }
        if (k === Qt.Key_End) { hub.moveSel(1e6); return true; }
        if (!s) return false;
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { hub.annotateRequested(s.path); return true; }
        if (k === Qt.Key_Space) { hub.viewerRequested(s.path); return true; }
        if (ctrl && shift && k === Qt.Key_C) { hub.copyPath(s); return true; }
        if (ctrl && k === Qt.Key_C) { hub.copyShot(s); return true; }
        if (k === Qt.Key_Delete) { hub.askTrash = s.path; return true; }
        if (k === Qt.Key_Menu || (k === Qt.Key_F10 && shift)) { Menu.openAtPointer(hub.shotEntries(s), null, s.name, 0, 0); return true; }
        return false;
    }
    function takeKeys() { if (ui.item) ui.item.keys(); }
    function fileUri(p) { return "file://" + encodeURI(String(p)).replace(/#/g, "%23").replace(/\?/g, "%3F"); }

    // ══════════════════════════════════════════════════════════════
    // what is going on, in two lines, and what can be done about it
    component HeadWords: Column {
        id: hw
        property bool full: true              // false: a narrow place, the short form
        spacing: Theme.s1
        Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: hub.counting ? qsTr("%1 in %2…").arg(hub.modeNames[hub.pending] || "").arg(hub.remaining)
                : hub.busy ? qsTr("Waiting for your %1…").arg((hub.modeNames[hub.pending] || "").toLowerCase())
                : RecordWatch.active ? qsTr("Recording the screen") : qsTr("Ready to capture")
            color: Theme.swaText
            font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.Medium
            renderType: Theme.textCrisp
        }
        Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: hub.peek ? hub.info(hub.peek) + "  ·  " + hub.peek.name
                : hub.status !== "" ? hub.status
                : hub.libFault !== "" ? hub.libFault
                : hub.latest ? qsTr("Latest  ·  %1").arg(hw.full ? hub.info(hub.latest) : [hub.dims(hub.latest), hub.ago(hub.latest.mtime)].filter(String).join("  ·  "))
                : qsTr("Pictures go to %1").arg(hub.pref("folder").replace(hub.home, "~"))
            color: Theme.swaTextMuted
            font.family: Theme.fUi; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp
        }
    }
    component HeadTail: Row {
        spacing: Theme.s4
        SetPill {
            anchors.verticalCenter: parent.verticalCenter
            text: hub.counting ? qsTr("Counting") : hub.busy ? qsTr("Armed") : RecordWatch.active ? qsTr("Recording") : qsTr("Ready")
            level: hub.counting || hub.busy ? 1 : RecordWatch.active ? 2 : 0
        }
        AppGhost { visible: hub.latest !== null && !hub.busy; text: qsTr("Annotate"); icon: "pen"; ghost: true; onClicked: hub.annotateRequested(hub.latest.path) }
        AppGhost { visible: hub.busy; text: qsTr("Cancel"); ghost: true; danger: true; onClicked: hub.cancelPending() }
    }
    // a name and what it says, close together
    component Fact: Item {
        id: fact
        property string name: ""
        property string said: ""
        property int nameW: 76
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: 24
        Layout.minimumHeight: 22
        Layout.maximumHeight: 34
        MbT { id: factN; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 2; text: fact.name; width: Math.min(Math.ceil(implicitWidth), fact.nameW); elide: Text.ElideRight }
        MbT { x: fact.nameW + Theme.s4; anchors.verticalCenter: parent.verticalCenter; width: fact.width - x; elide: Text.ElideMiddle; px: 12; tone: 0; text: fact.said }
    }
    component Cell: Item {
        id: cell
        property var s: null
        property bool named: false              // its file name stands under it, not its hour and size
        readonly property bool on: hub.selPath === cell.s.path
        readonly property real thumbH: Math.round(width * 0.58)
        implicitHeight: cell.thumbH + Theme.s3 + Theme.tCaption + Theme.s4 + 4
        // T-0145: a capture's own colour, read from the thumbnail that is on show, as a soft light in the glass under it
        AppStage.Own { id: cellOwn; source: hub.fileUri(cell.s.path); picture: cellImg }
        AppStage.Light {
            visible: cellOwn.known && !Theme.mxBleed      // T-0218: nothing is laid over the glass
            x: Math.round(-cell.width * 0.2); y: Math.round(-cell.thumbH * 0.35)
            width: Math.round(cell.width * 1.4); height: Math.round(cell.thumbH * 1.7)
            tone: cellOwn.tint
            level: cell.on || cHov.hovered ? 0.56 : 0.42
        }
        SmoothRect {
            id: tface
            x: 0
            y: 0
            width: cell.width
            height: cell.thumbH
            radius: Theme.r1
            color: Theme.swaVoid
            border.width: cell.on ? 2 : Theme.hair
            border.color: Theme.mxBleed ? (cell.on ? Theme.wineGraph : "transparent") : cell.on ? Theme.swaWeave : Theme.soften(Theme.swaWashInk, Theme.aWash)   // copper weave: the chosen capture's edge
            clip: true
            Image {
                id: cellImg
                anchors.fill: parent
                anchors.margins: cell.on ? 2 : 0
                source: hub.fileUri(cell.s.path)
                sourceSize.width: cell.width > 380 ? 960 : 480
                sourceSize.height: cell.width > 380 ? 600 : 300
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }
            MbT { visible: cellImg.status === Image.Error; anchors.centerIn: parent; width: Math.min(implicitWidth, cell.width - Theme.s4); elide: Text.ElideRight; px: 11; tone: 2; text: qsTr("Cannot be shown") }
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: tface.radius; hovered: cHov.hovered; pressed: cTap.pressed }
        }
        Text {
            x: 0
            y: cell.thumbH + Theme.s3
            width: cell.width
            textFormat: Text.PlainText
            text: cell.named ? cell.s.name : Qt.formatTime(new Date(cell.s.mtime * 1000), Prefs.timeFmt) + (hub.dims(cell.s) !== "" ? "   " + hub.dims(cell.s) : "")
            color: cell.on ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption + 1
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        HoverHandler { id: cHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: cTap; onTapped: { hub.selPath = cell.s.path; hub.takeKeys(); } onDoubleTapped: hub.annotateRequested(cell.s.path) }
        // drag the picture OUT — into a chat, a browser, Files, the desktop (text/uri-list), Phase 10
        Item {
            id: cDrag
            width: 1; height: 1
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction
            Drag.proposedAction: Qt.CopyAction
            Drag.active: cDragH.active
            Drag.imageSource: hub.fileUri(cell.s.path)
            Drag.mimeData: ({ "text/uri-list": hub.fileUri(cell.s.path) + "\r\n" })
            Drag.onDragFinished: { cDrag.x = 0; cDrag.y = 0; }
        }
        DragHandler { id: cDragH; target: cDrag; dragThreshold: 10; onActiveChanged: if (active) hub.selPath = cell.s.path }
        TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: { hub.selPath = cell.s.path; Menu.openAtPointer(hub.shotEntries(cell.s), null, cell.s.name, 0, 0); }
        }
    }

    // ── the window's content ─────────────────────────────────────────
    // Built when the window opens and let go half a minute after it closes: the hotkeys need only what stands above, and these
    // 5,000 objects stood there from login to log out (perf-memory-1212). `ocr()` waits until it is there.
    property var ocrAsked: null
    function ocr(path) { hub.ocrAsked = path; hub.ocrGo(); }
    function ocrGo() { if (hub.ocrAsked !== null && ui.item) { var p = hub.ocrAsked; hub.ocrAsked = null; ui.item.ocr(p); } }
    Timer { id: uiLinger; interval: 30000 }
    PageLoader {
        id: ui
        seedPass: 2
        anchors.fill: parent
        focus: true
        active: hub.open || uiLinger.running || hub.busy
        onLoaded: { ui.item.keys(); hub.ocrGo(); }
        sourceComponent: Item {
            function keys() { keyHost.forceActiveFocus(); }
            function ocr(path) { ocrSheet.open(path, ""); }
            ColumnLayout {
                id: keyHost
                readonly property var deck: capFace.item       // the Capture page answers a key before the hub does
                anchors.fill: parent
                spacing: Theme.s4
                focus: true
                Keys.onPressed: function (ev) {
                    ev.accepted = (hub.page === "capture" && keyHost.deck !== null && keyHost.deck.key(ev)) || hub.onKey(ev);
                }

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: hub.wide ? 40 : Theme.instBtnH
                    HeadWords { visible: hub.wide; x: Theme.s4; anchors.verticalCenter: parent.verticalCenter; width: pages.x - x - Theme.s6 }
                    AppSeg {
                        id: pages
                        x: Math.round((parent.width - width) / 2)
                        anchors.verticalCenter: parent.verticalCenter
                        options: [{ value: "capture", label: qsTr("Capture") },
                                  { value: "recents", label: qsTr("Recents") + (hub.libToday > 0 ? "  " + hub.libToday : "") },
                                  { value: "options", label: qsTr("Options") }]
                        value: hub.page
                        onSelected: function (v) { hub.page = v; }
                    }
                    HeadTail { visible: hub.wide; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
                }
                Item {
                    visible: !hub.wide && hub.page === "capture"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    HeadWords { full: !hub.narrow; x: Theme.s4; anchors.verticalCenter: parent.verticalCenter; width: smallTail.x - x - Theme.s5 }
                    HeadTail { id: smallTail; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter }
                }

                StackLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    currentIndex: hub.page === "capture" ? 0 : hub.page === "recents" ? 1 : 2

                    // ── CAPTURE ─────────────────────────────────────────────
                    PageLoader { id: capFace; active: hub.captureFace !== null; sourceComponent: hub.captureFace }

                    // ── RECENTS ─────────────────────────────────────────────
                    Item {
                      ColumnLayout {
                        anchors.fill: parent
                        spacing: Theme.s4

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.s4
                            spacing: Theme.s5
                            Row {
                                visible: hub.wide
                                spacing: Theme.s4
                                Text { id: recFig; textFormat: Text.PlainText; text: hub.libKnown ? String(hub.view.length) : "–"; color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.typePx(40); font.weight: Theme.swaHeroW(Font.DemiBold); renderType: Theme.textCrisp }
                                Column {
                                    anchors.bottom: recFig.bottom; anchors.bottomMargin: Theme.s3
                                    MbT { px: 12; tone: 1; text: hub.scope === "today" ? qsTr("captures today") : hub.view.length < hub.libCount ? qsTr("newest of %1 captures").arg(hub.libCount) : qsTr("captures") }
                                    MbT { px: 12; tone: 2; text: !hub.libKnown ? "" : hub.human(hub.viewBytes) + (hub.scope === "today" ? "  ·  " + qsTr("%1 in all").arg(hub.libCount) : "") }
                                }
                            }
                            Item { visible: hub.wide; Layout.fillWidth: true }
                            AppSeg {
                                options: [{ value: "today", label: qsTr("Today") }, { value: "all", label: qsTr("All") }]
                                value: hub.scope
                                onSelected: function (v) { hub.scope = v; }
                            }
                            Text {
                                visible: !hub.wide
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: !hub.libKnown ? "" : qsTr("%1 shots").arg(hub.view.length) + "  ·  " + hub.human(hub.viewBytes)
                                      + (hub.scope === "today" && hub.libCount > hub.view.length ? "  ·  " + qsTr("%1 in all").arg(hub.libCount) : "")
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                renderType: Theme.textCrisp
                            }
                            AppGhost {
                                icon: "folder"
                                ghost: true
                                text: qsTr("Folder")
                                onClicked: Quickshell.execDetached(NyxOpen.open(hub.libDir))
                            }
                        }

                        RowLayout {
                          Layout.fillWidth: true
                          Layout.fillHeight: true
                          spacing: Theme.s5
                          Item {
                            id: libBox
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            // as many side by side as it takes to show them all, and never so many that they get small
                            function across(n, w, h) {
                                if (!hub.wide) return 3;
                                var most = Math.max(2, Math.floor(w / (w > 1200 ? 260 : 220)));
                                for (var a = 2; a < most; a++) if (Math.ceil(n / a) * (w / a * 0.58 + 34) <= h - 24 * hub.groups.length) return a;
                                return most;
                            }
                            readonly property int cols: libBox.across(hub.view.length, width, height)
                            onColsChanged: hub.recCols = libBox.cols
                            Component.onCompleted: hub.recCols = libBox.cols
                            Flickable {
                                id: libFlick
                                anchors.fill: parent
                                anchors.rightMargin: libFlick.contentHeight > libFlick.height + 1 ? Theme.s5 : 0
                                clip: true
                                contentWidth: width
                                contentHeight: libCol.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                visible: hub.view.length > 0
                                Column {
                                    id: libCol
                                    width: libFlick.width
                                    spacing: Theme.s4
                                    Repeater {
                                        model: hub.groups
                                        delegate: Column {
                                            id: grp
                                            required property var modelData
                                            width: libCol.width
                                            spacing: Theme.s3
                                            AppCap { label: grp.modelData.label; width: parent.width; ruled: true }
                                            Flow {
                                                id: flow
                                                width: parent.width
                                                spacing: Theme.s4
                                                readonly property real cw: Math.floor((width - (libBox.cols - 1) * Theme.s4) / libBox.cols)
                                                Repeater {
                                                    model: grp.modelData.shots
                                                    delegate: Cell {
                                                        required property var modelData
                                                        s: modelData
                                                        width: flow.cw
                                                        height: implicitHeight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            SetEmpty {
                                visible: hub.view.length === 0 && (hub.libKnown || hub.libFault !== "")
                                anchors.fill: parent
                                error: hub.libFault !== ""
                                icon: hub.libFault !== "" ? "warn" : "cam"
                                title: hub.libFault !== "" ? qsTr("The captures could not be read") : hub.scope === "today" ? qsTr("No shots today") : qsTr("No shots yet")
                                text: hub.libFault !== "" ? hub.libFault : qsTr("Pick a mode on the Capture page, or press Print.")
                                AppGhost { visible: hub.libFault !== ""; text: qsTr("Try again"); onClicked: hub.refresh() }
                            }
                            ScrollRail {
                                flick: libFlick
                                visible: hub.view.length > 0 && libFlick.contentHeight > libFlick.height + 1
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                            }
                          }
                          // the chosen one, large, with what is known of it and what can be done with it
                          Loader {
                            active: hub.wide && hub.view.length > 0
                            visible: active
                            Layout.fillHeight: true
                            Layout.preferredWidth: Math.max(300, Math.round(hub.width * 0.27))
                            Layout.minimumWidth: 300
                            sourceComponent: ShotPanel {
                                id: one
                                readonly property var s: hub.selShot || hub.view[0] || ({ path: "", name: "", w: 0, h: 0, bytes: 0, mtime: 0 })
                                title: hub.selShot ? qsTr("Chosen") : qsTr("Newest")
                                note: hub.ago(one.s.mtime)
                                ColumnLayout {
                                    anchors.fill: parent
                                    spacing: Theme.s4
                                    Item {
                                        id: oneBox
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.minimumHeight: 90
                                        Image {
                                            id: oneImg
                                            readonly property real k: one.s.w > 0 ? Math.min(oneBox.width / one.s.w, oneBox.height / one.s.h) : 0
                                            anchors.centerIn: parent
                                            width: oneImg.k > 0 ? Math.round(one.s.w * oneImg.k) : parent.width
                                            height: oneImg.k > 0 ? Math.round(one.s.h * oneImg.k) : parent.height
                                            source: one.s.path !== "" ? hub.fileUri(one.s.path) : ""
                                            sourceSize: Qt.size(Math.max(1, Math.round(oneBox.width * Theme.dpr)), 0)
                                            fillMode: Image.PreserveAspectFit
                                            asynchronous: true; retainWhileLoading: true; smooth: true
                                            TapHandler { onDoubleTapped: hub.annotateRequested(one.s.path) }
                                        }
                                        MbT { visible: oneImg.status === Image.Error; anchors.centerIn: parent; px: 12; tone: 2; text: qsTr("This picture cannot be shown") }
                                    }
                                    Text { Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideMiddle; text: one.s.name; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.Medium; renderType: Theme.textCrisp }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 0
                                        Fact { name: qsTr("Size"); said: hub.dims(one.s) !== "" ? hub.dims(one.s) + " px" : "–" }
                                        Fact { name: qsTr("Weight"); said: hub.human(one.s.bytes) }
                                        Fact { name: qsTr("Taken"); said: Qt.formatDate(new Date(one.s.mtime * 1000), "ddd d MMM") + ", " + Qt.formatTime(new Date(one.s.mtime * 1000), Prefs.timeFmt) }
                                        Fact { name: qsTr("In"); said: one.s.path.replace(/\/[^\/]*$/, "").replace(hub.home, "~") }
                                    }
                                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: 2
                                        columnSpacing: Theme.s3; rowSpacing: Theme.s3
                                        AppGhost { Layout.fillWidth: true; text: qsTr("Annotate"); icon: "pen"; primary: true; onClicked: hub.annotateRequested(one.s.path) }
                                        AppGhost { Layout.fillWidth: true; text: qsTr("Copy"); icon: "copy"; ghost: true; onClicked: hub.copyShot(one.s) }
                                        AppGhost { Layout.fillWidth: true; text: qsTr("Copy text"); icon: "shot-ocr"; ghost: true; onClicked: hub.ocr(one.s.path) }
                                        AppGhost { Layout.fillWidth: true; text: qsTr("Pin"); icon: "shot-pin"; ghost: true; onClicked: hub.pinRequested(one.s.path) }
                                        AppGhost { Layout.fillWidth: true; text: qsTr("Share"); icon: "share"; ghost: true; onClicked: hub.shareShot(one.s) }
                                        AppGhost { Layout.fillWidth: true; text: qsTr("More"); icon: "more"; ghost: true; onClicked: Menu.openAtPointer(hub.shotEntries(one.s), null, one.s.name, 0, 0) }
                                    }
                                }
                            }
                          }
                        }

                        AppBar {
                            visible: !hub.wide
                            minH: Theme.gramRowBase
                            AppGhost {
                                text: qsTr("Annotate")
                                icon: "pen"
                                primary: true
                                enabled: hub.selShot !== null
                                onClicked: hub.annotateRequested(hub.selShot.path)
                            }
                            AppGhost { text: hub.narrow ? "" : qsTr("Copy"); icon: "copy"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.copyShot(hub.selShot) }
                            AppGhost { text: hub.narrow ? "" : qsTr("Pin"); icon: "shot-pin"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.pinRequested(hub.selShot.path) }
                            AppGhost { text: hub.narrow ? "" : qsTr("Share"); icon: "share"; ghost: true; enabled: hub.selShot !== null; onClicked: hub.shareShot(hub.selShot) }
                            trailing: [
                                AppGhost { icon: "more"; ghost: true; enabled: hub.selShot !== null
                                    onClicked: Menu.openAtPointer(hub.shotEntries(hub.selShot), null, hub.selShot.name, 0, 0) }
                            ]
                        }
                    }
                    }

                    // ── OPTIONS ─────────────────────────────────────────────
                    ColumnLayout {
                        spacing: Theme.s4
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: optFlick
                                anchors.fill: parent
                                anchors.rightMargin: optRail.visible ? Theme.s5 : 0
                                clip: true
                                contentWidth: width
                                contentHeight: optGrid.height
                                boundsBehavior: Flickable.StopAtBounds
                                GridLayout {
                                    id: optGrid
                                    width: optFlick.width
                                    height: hub.wide ? Math.max(implicitHeight, optFlick.height) : implicitHeight
                                    columns: hub.wide ? 3 : 1
                                    columnSpacing: Theme.s5; rowSpacing: Theme.s5
                                    ShotPanel {
                                        id: savePan
                                        Layout.fillWidth: true; Layout.fillHeight: hub.wide; Layout.preferredWidth: 1
                                        title: qsTr("Saving")
                                        need: saveCol.implicitHeight
                                        ColumnLayout {
                                            id: saveCol
                                            anchors.fill: parent
                                            spacing: 0
                                            ShotOpt { stretch: hub.wide; under: true; name: qsTr("Save to")
                                                SetField { width: parent.width; text: hub.pref("folder").replace(hub.home, "~"); onAccepted: hub.setPref("folder", text.replace(/^~/, hub.home)) } }
                                            ShotOpt { stretch: hub.wide; under: true; name: qsTr("File name"); sub: qsTr("Next: %1").arg(hub.nextName())
                                                SetField { width: parent.width; text: hub.pref("template"); onAccepted: hub.setPref("template", text) } }
                                            ShotOpt { stretch: hub.wide; under: true; name: qsTr("Quick-share folder"); sub: qsTr("Share copies a shot here")
                                                SetField { width: parent.width; text: hub.pref("share").replace(hub.home, "~"); onAccepted: hub.setPref("share", text.replace(/^~/, hub.home)) } }
                                            ShotOpt { stretch: hub.wide; name: qsTr("Format")
                                                AppSeg { options: [{ value: "png", label: "PNG" }, { value: "jpg", label: "JPG" }]; value: hub.pref("format"); onSelected: function (v) { hub.setPref("format", v); } } }
                                            // what may stand in the name, and what it says today
                                            GridLayout {
                                                Layout.fillWidth: true
                                                Layout.topMargin: Theme.s4
                                                columns: 2
                                                columnSpacing: Theme.s5; rowSpacing: 0
                                                Repeater {
                                                    model: [["%Y", qsTr("year")], ["%H", qsTr("hour")], ["%m", qsTr("month")], ["%M", qsTr("minute")], ["%d", qsTr("day")], ["%S", qsTr("second")], ["{mode}", qsTr("what was taken")], ["{n}", qsTr("number today")]]
                                                    delegate: Fact { required property var modelData; Layout.preferredWidth: 1; nameW: 48; name: modelData[0]; said: modelData[1] }
                                                }
                                            }
                                        }
                                    }
                                    ShotPanel {
                                        id: whenPan
                                        Layout.fillWidth: true; Layout.fillHeight: hub.wide; Layout.preferredWidth: 1
                                        title: qsTr("When you capture")
                                        need: whenCol.implicitHeight
                                        ColumnLayout {
                                            id: whenCol
                                            anchors.fill: parent
                                            spacing: 0
                                            // what comes out: the newest picture, and the name the next one gets
                                            Item {
                                                id: sample
                                                visible: hub.wide
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                Layout.minimumHeight: 100
                                                Layout.preferredHeight: 150
                                                Image {
                                                    id: sampleImg
                                                    readonly property real k: hub.latest && hub.latest.w > 0 ? Math.min(sample.width / hub.latest.w, (sample.height - 30) / hub.latest.h) : 0
                                                    anchors.horizontalCenter: parent.horizontalCenter
                                                    y: Math.round((sample.height - 30 - height) / 2)
                                                    width: hub.latest ? Math.round(hub.latest.w * sampleImg.k) : 0; height: hub.latest ? Math.round(hub.latest.h * sampleImg.k) : 0
                                                    source: hub.latest ? hub.fileUri(hub.latest.path) : ""
                                                    sourceSize: Qt.size(Math.max(1, Math.round(sample.width * Theme.dpr)), 0)
                                                    asynchronous: true; smooth: true
                                                }
                                                EmptyArt { visible: hub.latest === null || sampleImg.status === Image.Error; anchors.horizontalCenter: parent.horizontalCenter; y: Theme.s3; name: "cam"; size: Math.max(40, Math.min(180, sample.height)) }
                                                MbT { anchors.horizontalCenter: parent.horizontalCenter; y: sample.height - 24; width: Math.min(Math.ceil(implicitWidth), sample.width); elide: Text.ElideMiddle; px: 12; tone: 1; text: qsTr("Next: %1").arg(hub.nextName()) }
                                            }
                                            ColumnLayout {
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                spacing: 0
                                                ShotOpt { stretch: hub.wide; most: 60; name: qsTr("Copy to the clipboard"); SetSwitch { checked: hub.pref("copy"); onToggled: function (v) { hub.setPref("copy", v); } } }
                                                ShotOpt { stretch: hub.wide; most: 60; name: qsTr("Open the editor afterwards"); SetSwitch { checked: hub.pref("edit"); onToggled: function (v) { hub.setPref("edit", v); } } }
                                                ShotOpt { stretch: hub.wide; most: 60; name: qsTr("Include the pointer"); SetSwitch { checked: hub.pref("cursor"); onToggled: function (v) { hub.setPref("cursor", v); } } }
                                                ShotOpt { stretch: hub.wide; most: 60; last: true; name: qsTr("Shutter sound"); sub: qsTr("Off unless you want it"); SetSwitch { checked: hub.pref("sound"); onToggled: function (v) { hub.setPref("sound", v); } } }
                                            }
                                        }
                                    }
                                    ShotPanel {
                                        id: keyPan
                                        Layout.fillWidth: true; Layout.fillHeight: hub.wide; Layout.preferredWidth: 1
                                        title: qsTr("Keys in this window")
                                        need: keyCol.implicitHeight
                                        ColumnLayout {
                                            id: keyCol
                                            anchors.fill: parent
                                            spacing: 0
                                            Repeater {
                                                model: [["R", qsTr("Region")], ["W", qsTr("Window")], ["S", qsTr("Full Screen")], ["L", qsTr("Last region")], ["T", qsTr("Copy text")], ["P", qsTr("Scrolling page")], ["C", qsTr("Colour")], ["D", qsTr("The delay")], [qsTr("Enter"), qsTr("Take the chosen capture")], [qsTr("Space"), qsTr("Look at the newest one")], ["Ctrl 1 – 3", qsTr("The three pages")],
                                                        [qsTr("Arrows"), qsTr("Go through the captures")], ["Ctrl C", qsTr("Copy the picture")], ["Ctrl Shift C", qsTr("Copy its path")], [qsTr("Delete"), qsTr("Move it to the Trash")], [qsTr("Menu"), qsTr("Everything else")]]
                                                delegate: Fact { required property var modelData; Layout.maximumHeight: 60; nameW: 84; name: modelData[0]; said: modelData[1] }
                                            }
                                        }
                                    }
                                    // a tall window: the newest captures under the names they were given
                                    ShotPanel {
                                        id: madePan
                                        readonly property real cw: (body.width - 5 * Theme.s4) / 6
                                        visible: hub.wide && optFlick.height >= 900 && hub.shots.length > 0
                                        Layout.columnSpan: 3; Layout.fillWidth: true
                                        title: qsTr("Newest")
                                        need: Math.round(madePan.cw * 0.58) + Theme.s3 + Theme.tCaption + Theme.s4 + 4
                                        Row {
                                            spacing: Theme.s4
                                            Repeater {
                                                model: madePan.visible ? hub.shots.slice(0, 6) : []
                                                delegate: Cell { required property var modelData; s: modelData; named: true; width: madePan.cw; height: implicitHeight }
                                            }
                                        }
                                    }
                                }
                            }
                            ScrollRail {
                                id: optRail
                                flick: optFlick
                                visible: optFlick.contentHeight > optFlick.height + 1
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                            }
                        }
                    }
                }
            }

            OcrSheet { id: ocrSheet; onCopied: hub.status = qsTr("Copied the text"); onClosed: keyHost.forceActiveFocus() }
            AppSheet {
                id: trashSheet
                shown: hub.askTrash !== ""
                title: qsTr("Move to the Trash?")
                body: qsTr("“%1” will go to the Trash. You can put it back from there.").arg(hub.askTrash.replace(/^.*\//, ""))
                primaryText: qsTr("Move to Trash")
                primaryDanger: true
                onPrimary: { var p = hub.askTrash; hub.askTrash = ""; hub.trashShot(p); }
                onCancelled: hub.askTrash = ""
                onClosed: { keyHost.forceActiveFocus(); hub.trashClosed(); }
            }
        }
    }
}
