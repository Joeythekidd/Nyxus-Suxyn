// Nyxus Suxyn — PULL-GLANCE: the live top drop-down, now the QUICK WORKSPACE.
// The edge, the sheet, and the one live host that feeds DropGlance.qml.
//
// Owner-approved 2026-11-30: pulling the top edge down opens a place to WORK —
// Scratch & Scripts (an editor with a Save and an explicit Run), Quick Files,
// Clipboard history, Notification history, and a slim time/weather/now-playing
// header. It holds NO toggles and launches NO apps of its own; the side flyout
// keeps every control and Start keeps every launch.
//
// The open/close machinery is the proven one (PullDown's, fog-bar work): a 2 px
// edge strip across the middle third with a lit grip, hold-to-open, move-away-
// to-close, Escape, a focus grab, and the full-screen guard. New here: the sheet
// stays open while the editor has the caret, a script runs, or the owner pinned
// it (DropGlance.keepOpen / .pinned), so a move of the pointer never costs work.
//
// OPENS:  pointer held on the top edge · a click on the grip · `qs ipc call
//         nyxus pulldown` (Super+N). CLOSES: Escape · a click outside (unless
//         pinned) · pointer away 0.6 s (unless typing/running/pinned) ·
//         flyout/Start/Task View/power opening · a window going full screen.
//         COST AT REST: one 2 px strip, no timers, no polls; the sheet is not
//         built until the first pull and nothing refreshes while it is shut.
//
// DATA (every source is one the shell already has):
//   scratch   ~/.local/share/nyxus/scratch/ (files), .draft.json (unsaved draft)
//   run       sh -c: write the file, cd to its folder, `timeout 60 <interp> <file>`;
//             interpreter from a FIXED table (bash/python3/node/lua), stdout and
//             stderr collected separately, exit code + wall time shown inline
//   files     ~/.local/share/recently-used.xbel (as Start's RECENT) + open via nyxus-open
//   clipboard `nyxus-clipboard json|copy|copy-pin|pin|unpin|delete|wipe` (as the Clipboard app)
//   notices   Sys.notifHistory (new: Sys.qml keeps + persists the history)
//   header    forecast.json cache · MediaSource · SystemClock
//
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import "ScratchSyntax.js" as Syn
import "NyxOpen.js" as NyxOpen

Scope {
    id: pd

    // P1-T5: the desktop's screen (the first that is not the TV), not whichever output enumerates first
    readonly property var screen: Prefs.deskScreen
    readonly property bool open: Bus.pullDownOpen
    // T-0045 (PRP-0077): the open sheet says how far down it reaches and on which screen, so a hero card
    // (Toasts) can start below it. The sheet itself never closes for a card: what is being typed in it stays.
    property var _sheet: body.item      // held as a var: the loader's item has no static type to read sheetH from
    Binding { target: Bus; property: "pullDownSheetH"; value: pd.open ? (pd._sheet ? pd._sheet.sheetH : 320) : 0 }
    Binding { target: Bus; property: "pullDownScreen"; value: pd.screen ? String(pd.screen.name || "") : "" }

    function _fullscreenNow() {
        var mon = pd.screen ? Hyprland.monitorFor(pd.screen) : null;
        var ws = mon ? mon.activeWorkspace : null;
        return !!(ws && ws.hasFullscreen === true);
    }
    readonly property bool fullscreen: pd._fullscreenNow()
    onFullscreenChanged: if (pd.fullscreen) Bus.pullDownOpen = false

    readonly property bool edgeWanted: SettingsStore.boolValue("pulldown_edge", true)
    readonly property bool onTv: Prefs.isTvScreen(pd.screen)
    readonly property bool armed: pd.edgeWanted && !pd.fullscreen && !pd.onTv && !Prefs.arcadeMode

    readonly property int holdMs: 200
    readonly property int awayMs: 600
    readonly property int gripW: 64

    property bool _built: false
    onOpenChanged: {
        if (pd.open) { pd._built = true; glanceHost.refresh(); }
        pd._entered = false;
    }
    property bool _entered: false

    property real t: pd.open ? 1 : 0
    Behavior on t {
        enabled: !Prefs.reducedMotion
        // one-surface-1212: the sheet keeps its own slide out of the top edge; only the timing joins the shared open
        // motion (down on the rise curve, back up quicker on the sink curve), as the menus and the big panels do
        NumberAnimation { duration: Theme.openMs(pd.open, true); easing.type: Easing.BezierSpline; easing.bezierCurve: pd.open ? Theme.curveRise : Theme.curveSink }
    }

    Connections {
        target: Bus
        function onFlyoutOpenChanged()   { if (Bus.flyoutOpen)   Bus.pullDownOpen = false; }
        function onLauncherOpenChanged() { if (Bus.launcherOpen) Bus.pullDownOpen = false; }
        function onTaskViewOpenChanged() { if (Bus.taskViewOpen) Bus.pullDownOpen = false; }
        function onPowerOpenChanged()    { if (Bus.powerOpen)    Bus.pullDownOpen = false; }
    }

    // ══ the live host: everything DropGlance draws and does, read from the
    //    shell's own singletons, built/refreshed only while the sheet is open ══
    SystemClock { id: clock; precision: SystemClock.Minutes; enabled: pd.open }

    QtObject {
        id: glanceHost
        readonly property string home: Quickshell.env("HOME")

        // ── clock ──
        readonly property string clockTime: Qt.formatDateTime(clock.date, Prefs.timeFmt)
        readonly property string clockDate: Qt.formatDateTime(clock.date, "ddd d MMM")

        // ── weather (forecast-io.py cache, flattened) ──
        property var fx: null
        readonly property bool wxHas: !!fx && fx.ok === true
        readonly property var _now: wxHas ? fx.now : ({})
        readonly property string wxTemp: wxHas ? (_now.temp + "°") : "—"
        readonly property string wxCond: wxHas ? String(_now.text || "") : ""
        readonly property string wxKind: wxHas ? (_now.kind || "clouds") : "clouds"
        readonly property bool wxDay: wxHas ? (_now.day !== false) : true
        readonly property string wxHiLo: (wxHas && fx.days && fx.days.length) ? ("H " + fx.days[0].hi + "°  L " + fx.days[0].lo + "°") : ""

        // ── now playing (MediaSource) ──
        property int _mpTick: 0
        readonly property bool mpHas: MediaSource.present
        readonly property string mpTitle: MediaSource.displayTitle || ""
        readonly property string mpSub: MediaSource.displaySubtitle || ""
        readonly property bool mpPlaying: MediaSource.playing
        readonly property real _mpPos: { glanceHost._mpTick; return MediaSource.positionSec(); }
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
            wxFile.reload();
            glanceHost.listScratch();
            recentsProc.running = false; recentsProc.running = true;
            clipList.running = false; clipList.running = true;
        }
        function listScratch() { scratchLs.running = false; scratchLs.running = true; }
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
            } catch (e) {}
        }
    }
    Timer {
        id: draftSave
        interval: 1200
        onTriggered: {
            draftWrite.environment = ({ D: glanceHost.scratchDir,
                J: JSON.stringify({ text: glanceHost.draftText.slice(0, 120000), path: glanceHost.draftPath, lang: glanceHost.draftLang }) });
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
            "import os,sys,urllib.parse\n"
            + "import xml.etree.ElementTree as ET\n"
            + "H=os.path.expanduser('~')\n"
            + "for n in ('Documents','Downloads','Pictures','Music','Videos','Projects'):\n"
            + "    if os.path.isdir(os.path.join(H,n)): print('#P\\t%s\\t%s' % (n, os.path.join(H,n)))\n"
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
                var rec = [], pl = [], lines = String(text).split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i].trim()) continue;
                    var q = lines[i].split("\t");
                    if (q[0] === "#P") { pl.push({ name: q[1], path: q[2] }); continue; }
                    if (q.length < 4) continue;
                    rec.push({ name: q[0], sub: q[1] + " · " + glanceHost._ago(parseInt(q[2])), path: q[3] });
                }
                glanceHost.recentFiles = rec;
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
        running: pd.open && MediaSource.playing
        interval: 1000; repeat: true
        onTriggered: glanceHost._mpTick++
    }

    // ══ the edge: a 2 px strip across the middle third, and the grip ══════
    PanelWindow {
        id: edge
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-pulldown-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: strip }
        // Q-010f: mapped again after an unplug closes it (see SurfaceKeeper.qml)
        SurfaceKeeper { id: edgeKeep; window: edge }
        visible: edgeKeep.gen >= 0 && pd.armed && !pd.open && pd.t < 0.001
        implicitWidth: pd.screen ? Math.round(pd.screen.width / 3) : 640
        implicitHeight: 8

        Item {
            id: strip
            width: parent.width
            height: 2
            HoverHandler { id: edgeHover }
            TapHandler { id: edgeTap; onTapped: Bus.togglePullDown() }
        }
        readonly property bool hot: pd.armed && edgeHover.hovered && !pd.open
        onHotChanged: edge.hot ? holdTimer.restart() : holdTimer.stop()
        Timer { id: holdTimer; interval: pd.holdMs; onTriggered: if (edge.hot) Bus.togglePullDown() }
        Rectangle {
            x: Math.round((parent.width - pd.gripW) / 2)
            y: 3
            width: pd.gripW; height: 2; radius: 1
            color: edgeTap.pressed ? Theme.swLight : (edgeHover.hovered ? Theme.swWeave : Theme.swSoft(Theme.seamInk, 0.72))     // copper accent (aud-J1): hover / press; rest stays the seam
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
    }

    // ══ the sheet ════════════════════════════════════════════════════════
    PanelWindow {
        id: win
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-pulldown"
        WlrLayershell.keyboardFocus: pd.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: catcher }
        // Phase 10: the grab steps aside while a right-click menu is up (the menu is its own surface, so a click
        // on one of its rows used to clear the grab and fold the sheet away before Pin / Delete could be seen).
        HyprlandFocusGrab { windows: [win]; active: pd.open && !Menu.open
            onCleared: if (!(body.item && body.item.pinned) && !Menu.open) Bus.pullDownOpen = false }
        visible: pd.open || pd.t > 0.001
        implicitWidth: (body.item ? body.item.sheetW : 1258) + Theme.bloomPad * 2
        implicitHeight: (body.item ? body.item.sheetH : 320) + Theme.bloomPad

        Shortcut { sequence: "Escape"; enabled: pd.open && !Menu.open; onActivated: Bus.pullDownOpen = false }

        readonly property bool away: pd.open && pd._entered && !sheetHover.hovered && !holding.active
                                     && !(body.item && body.item.keepOpen) && !Menu.open
        onAwayChanged: win.away ? awayTimer.restart() : awayTimer.stop()
        Timer { id: awayTimer; interval: pd.awayMs; onTriggered: if (win.away) Bus.pullDownOpen = false }

        Item {
            id: catcher
            x: Theme.bloomPad
            y: 0
            width: body.item ? body.item.sheetW : 0
            height: body.item ? Math.max(0, body.item.y + body.item.sheetH) : 0
            HoverHandler { id: sheetHover; onHoveredChanged: if (hovered) pd._entered = true }
            PointHandler { id: holding; acceptedButtons: Qt.LeftButton }
            Loader {
                id: body
                active: pd._built
                sourceComponent: sheetComp
            }
        }
    }

    Component {
        id: sheetComp
        DropGlance {
            id: sheet
            host: glanceHost
            // 0 shut, 1 down — slides the whole sheet down from behind the edge
            y: -Math.round((1 - pd.t) * (sheet.sheetH + Theme.s8))
            opacity: Math.min(1, pd.t * 3)
        }
    }
}
