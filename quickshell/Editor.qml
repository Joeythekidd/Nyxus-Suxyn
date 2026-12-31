pragma ComponentBehavior: Bound
// Nyxus Suxyn — TEXT EDITOR (Q-039a, 2026-12-04). The code and plain-text editor, the way Notepad (Windows 11),
// TextEdit / BBEdit (macOS) and gedit work — in the shell's own glass.
//
//   TABS      many files in one window; new / open / close / close others / reopen closed (Ctrl+Shift+T);
//             a copper dot on unsaved tabs; Ctrl+Tab, Ctrl+PgUp/PgDn, Ctrl+1..9; middle-click closes;
//             right-click a tab for Close / Close others / Close to the right / Copy path / Show in Files
//   FILES     Open / Save / Save as through the NYXUS file dialog (Files pickx, Q-001); Save all; Revert;
//             Open recent; drag files in; keeps each file's encoding (UTF-8, UTF-8 BOM, UTF-16, Latin-1),
//             line endings (LF / CRLF / CR, switchable) and permissions; refuses binary files in words;
//             notices when another program changes or removes the file (inotify, no polling) and asks
//   NO LOST EDITS
//             every unsaved tab (named or Untitled) is copied to ~/.local/state/nyxus/editor 1 s after the
//             last key; closing the window keeps them all and the next start puts them back exactly
//             (like Notepad); "Save files automatically" (off by default) also writes named files; a
//             save never overwrites a file another program changed without asking
//   EDITING   syntax highlighting for 16 languages (EditorSyntax.js, Theme colours), line numbers,
//             current-line glow, matching brackets, auto-indent, auto-close pairs, Tab / Shift+Tab on a
//             selection, Ctrl+/ comment, Ctrl+D duplicate, Ctrl+Shift+K delete line, Alt+↑↓ move lines,
//             sort / upper / lower / title case / trim trailing spaces, tabs ↔ spaces, insert date (F5),
//             word wrap (Alt+Z), zoom (Ctrl + / − / 0), right-click menu
//   FIND      Ctrl+F find, Ctrl+H replace: match case, whole word, regular expressions, every match lit,
//             "3 of 12", F3 / Shift+F3, Replace, Replace all; Ctrl+G go to line[:column]
//   ALSO      Markdown preview beside the text; Print (the shared print sheet); status bar with line,
//             column, selection, words, language, indentation, encoding, line endings and zoom — each
//             one a menu; keyboard-shortcut sheet; the shell's open-with / recent-files registry.
// The pieces: EditorSyntax.js (highlighter), editor-io.py (every file read / write, session, prefs),
// nyxus_pick.py (the Nyxus Open / Save dialog).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "NyxOpen.js" as NyxOpen
import "EditorSyntax.js" as Syn
import "./appkit"
import "files"

AppWindow {
    id: win

    titleText: qsTr("Text Editor")
    iconName: "nyxus-editor"
    escCloses: false
    subtitleText: win.cur ? (win.cur.title + (win.cur.dirty ? " •" : "")) : qsTr("No file open")
    open: Bus.editorOpen
    onDismissed: { win.persistAll(); Bus.editorOpen = false; }
    implicitWidth: 1120
    implicitHeight: 740
    minimumSize: Qt.size(640, 420)

    // ══ STATE ══════════════════════════════════════════════════════════════════════════════════
    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("editor-io.py")).replace(/^file:\/\//, ""))
    property var prefs: ({ wrap: true, fontSize: 14, tabWidth: 4, spaces: true, autosave: false, lineNumbers: true,
                           currentLine: true, brackets: true, whitespace: false, autoIndent: true, autoClose: true, preview: false })
    property var recent: []
    property bool started: false            // the session is read once, the first time the window opens
    property bool sessionLoaded: false      // that read has answered (well or not): until then the start page says it is loading
    property bool sessionFailed: false      // the saved session could not be read: nothing is written over it (see saveSession)
    property bool sessionDamaged: false     // that read answered with a damage note: the file itself is hurt, a re-read cannot help
    property bool sessionRetrying: false    // a re-read is on its way (the helper gave no answer; the file may be fine)
    property bool sessionUnsaved: false     // the last session write failed, and that was said
    property bool tabsTouched: false        // the person opened or closed a tab in this window themselves
    property bool recentFailed: false       // the list of recent files could not be read: an empty list must not claim "nothing yet"
    property bool backupFailed: false       // the last crash copy of any tab failed: no promise for text still to come. Each tab knows about its own (copyFailed)
    readonly property string statusWords: statusT.text
    property int tabIndex: -1
    property int untitledSeq: 0
    property var closedTabs: []             // [{ path, id, title, dirty }] newest last, for Ctrl+Shift+T
    property string notice: ""
    property bool findOn: false
    property bool replaceOn: false
    property bool gotoOn: false
    property string findQuery: ""
    property string replaceText: ""
    property bool findCase: false
    property bool findWord: false
    property bool findRegex: false
    property string findError: ""
    property bool keysOpen: false           // the keyboard-shortcut sheet
    readonly property var cur: win.tabIndex >= 0 && win.tabIndex < tabsModel.count ? stack.paneAt(win.tabIndex) : null
    readonly property int zoomPct: Math.round(100 * win.prefs.fontSize / 14)
    // LONG FILES (audit E8). The editor runs in the desktop's own process: what stops it stops the bar and the pointer too.
    // Above largeFrom the colours are off. Above peekFrom (or peekLines) a file opens as a preview of its first part, to read,
    // with a button to open all of it: TextEdit itself walks over every line of the text for every key, about 3 ms per MB or
    // 13 ms per 100,000 lines, so from there on no key can be done within a frame, and 12 MB take 1.7 s just to be shown.
    // One very long line is as bad: every key lays all of it out again, 59 ms for 100,000 characters.
    readonly property int largeFrom: 1500000
    readonly property int largeLine: 20000
    readonly property int peekFrom: 3000000
    readonly property int peekLines: 50000
    readonly property int peekLine: 100000
    readonly property int peekShows: 400000
    // bleed: code is told apart by weight of light, not hue: words white, strings and names plum-tinted, comments quiet
    readonly property var pal: Theme.mxBleed ? ({ plain: Theme.swaT15, kw: Theme.swaW, type: Theme.swaT1, str: Theme.swaT2, num: Theme.swaW, com: Theme.swaT3, fn: Theme.swaW,
                                  op: Theme.swaT2, tag: Theme.swaW, attr: Theme.swaT15, key: Theme.swaW, head: Theme.swaW, emph: Theme.swaT1, add: Theme.swaW, del: Theme.swaT2,
                                  meta: Theme.swaT3, vari: Theme.swaT1 })
                               : ({ plain: Theme.swaTextValue, kw: (Theme.rose ? Theme.swaPlatinum : Theme.swaIceCyan), type: Theme.swaVioletFill, str: Theme.swaWeave, num: Theme.swaGold,
                                  com: Theme.swaTextLabel, fn: (Theme.rose ? Theme.swaRoseMagenta : Theme.swaAzure), op: Theme.swaTextSoft, tag: (Theme.rose ? Theme.swaPlatinum : Theme.swaIceCyan), attr: Theme.swaGold,
                                  key: (Theme.rose ? Theme.swaRoseMagenta : Theme.swaAzure), head: (Theme.rose ? Theme.swaRoseMagenta : Theme.swaIceCyan), emph: Theme.swaVioletFill, add: Theme.swaOkMi, del: Theme.swaDangerMi,
                                  meta: Theme.swaPlumFill, vari: Theme.swaGold })

    ListModel { id: tabsModel }   // roles: tid, title, path, dirty, ro

    function say(m) { win.notice = String(m || ""); noticeT.restart(); }
    Timer { id: noticeT; interval: 4200; onTriggered: win.notice = "" }
    function baseName(p) { return String(p || "").split("/").pop(); }
    function dirName(p) { var s = String(p || ""); return s.substring(0, s.lastIndexOf("/")) || "/"; }
    function homeRel(p) { var h = Quickshell.env("HOME") || ""; var s = String(p || ""); return h.length && s.indexOf(h + "/") === 0 ? "~" + s.substring(h.length) : s; }
    function newId() { return "t" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36); }

    // ── helper calls: one at a time, each answer to its own callback ──
    // Two lanes (T-0247 R5). What keeps the unsaved text (backup, unbackup, restore, orphans) has one of its own: a Save as
    // dialog that stands open, or a file on a disk that does not answer, held every crash copy back for as long as it lasted.
    // Within a lane the order is kept, so a copy is never put away or read before it is written.
    readonly property var keepVerbs: ["backup", "unbackup", "restore", "orphans"]
    function runOp(args, cb, stdinText, meta) {
        (win.keepVerbs.indexOf(args[0]) >= 0 ? keepLane : workLane).add({ args: args, cb: cb || null, input: stdinText === undefined ? null : String(stdinText), meta: meta || null });
    }
    Lane { id: workLane }
    Lane { id: keepLane }
    component Lane: QtObject {
        id: lane
        property var queue: []
        property var cb: null
        property bool busy: false
        // after a timed-out helper is stopped, the Process is not reused until that run has truly exited: a late
        // exit or stream end of the killed run must never be taken as the NEXT op's answer
        property bool zombie: false
        readonly property bool idle: !lane.busy && lane.queue.length === 0
        function add(job) { lane.queue = lane.queue.concat([job]); lane.pump(); }
        function pump() {
            if (lane.busy || run.running || lane.zombie || !lane.queue.length) return;
            var j = lane.queue[0];
            lane.queue = lane.queue.slice(1);
            lane.cb = j.cb;
            lane.busy = true;
            run.input = j.input;
            run.stdinEnabled = j.input !== null;
            run.command = ["python3", win.io].concat(j.args);
            // a pick dialog waits for the person as long as they like; every other command must answer.
            // A save or crash copy carries the whole text, maybe to a slow disk: its time grows with its size
            if (j.args[0] === "pick") lateT.stop();
            else {
                var load = j.input !== null ? j.input.length : 0;
                lateT.interval = (j.args[0] === "save" || j.args[0] === "backup")
                    ? Math.max(120000, 30000 + Math.ceil(load / 1048576) * 10000) : 30000;
                lateT.restart();
            }
            run.running = true;
        }
        function done(text) {
            if (!lane.busy) { Qt.callLater(lane.pump); return; }       // already failed (never started, or out of time): a late answer is not taken
            lateT.stop();
            var r = { ok: false, error: qsTr("That did not work.") };
            try { r = JSON.parse(String(text).trim().split("\n").pop()); } catch (e) { }
            var f = lane.cb;
            lane.cb = null;
            lane.busy = false;
            try { if (f) f(r); else if (!r.ok && r.error) win.say(r.error); } catch (e2) { console.warn("[Editor] " + e2); }
            Qt.callLater(lane.pump);
        }
        function fail(msg) {           // the op is answered without the helper, so the queue never waits for ever
            if (!lane.busy) return;
            lateT.stop();
            var f = lane.cb;
            lane.cb = null;
            lane.busy = false;
            try { if (f) f({ ok: false, error: msg }); else win.say(msg); } catch (e) { console.warn("[Editor] " + e); }
            Qt.callLater(lane.pump);
        }
        // a command that never answers is given up on: the run is marked a zombie first, so nothing it still says is
        // taken; then the helper is stopped (and killed, when it does not listen) and the op failed in plain words. The
        // lane waits until that run has exited, or, if even its exit never comes, until `letGo` lets go of it
        property Timer late: Timer {
            id: lateT
            interval: 30000
            onTriggered: {
                if (!lane.busy) return;
                lane.zombie = true;
                killT.restart();
                letGoT.restart();
                run.running = false;
                lane.fail(qsTr("The editor helper did not answer in time."));
            }
        }
        property Timer kill: Timer { id: killT; interval: 2000; onTriggered: if (lane.zombie && run.running) run.signal(9) }
        property Timer letGo: Timer { id: letGoT; interval: 5000; onTriggered: { lane.zombie = false; lane.pump(); } }
        property Process proc: Process {
            id: run
            property var input: null
            // the helper may not start at all (audit F7, appkit/PrintSheet.qml Helper): Quickshell then only drops
            // `running`, with no exit and no end of output — without `up` the queue waited for ever
            property bool up: false
            onStarted: { run.up = true; if (run.input !== null) { run.write(run.input); run.stdinEnabled = false; } }
            onRunningChanged: {
                if (run.running) return;
                var was = run.up;
                run.up = false;
                if (!was) lane.fail(qsTr("The editor helper could not be started."));
            }
            stdout: StdioCollector { onStreamFinished: { if (lane.zombie) return; lane.done(this.text); } }
            onExited: function (code) {
                if (lane.zombie) { lane.zombie = false; killT.stop(); letGoT.stop(); }      // the killed run is truly over: the queue may go on
                if (lane.busy && lane.cb === null) lane.busy = false;
                Qt.callLater(lane.pump);
            }
        }
    }

    // ══ PREFS / SESSION ═════════════════════════════════════════════════════════════════════════
    function setPref(k, v) {
        var p = Object.assign({}, win.prefs);
        p[k] = v;
        win.prefs = p;
        var o = {}; o[k] = v;
        win.runOp(["setprefs", JSON.stringify(o)], function () { });
    }
    // ── T-0147: a file's own picture ───────────────────────────────────────────────────────────────────────────
    // The picture the icon set draws for a file's kind (a Python script, a shell script, JSON, plain text ...), asked the
    // same way Files asks (LookIcons.entryName, by the file's ending), so a file is the same sheet in the same colour in
    // both apps. The colour is read from that picture (OwnKit), never chosen here. "" = the set has no picture for it.
    readonly property var codeEnds: "py js ts qml c h cpp hpp rs go java sh bash zsh fish rb php lua json yaml yml toml xml html css ini conf frag vert glsl sql".split(" ")
    function artFor(path) {
        var n = String(path || ""), slash = n.lastIndexOf("/"), base = slash >= 0 ? n.substring(slash + 1) : n, dot = base.lastIndexOf(".");
        var end = dot > 0 ? base.substring(dot + 1).toLowerCase() : "";
        return LookIcons.entryName({ "dir": false, "kind": win.codeEnds.indexOf(end) >= 0 ? "code" : "text", "type": end });
    }
    function recentMenu(f) {
        var p = f.path;
        Menu.openAtPointer([
            { label: qsTr("Open"), icon: "note", enabled: f.exists, action: function () { win.openPath(p); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { win.showInFiles(p); } },
            { label: qsTr("Remove from this list"), icon: "x", action: function () { win.runOp(["forget", p], function (r) { win.takeRecent(r); }); } }
        ], null, f.name, 0, 0);
    }
    function recentOpen(f) {
        if (f.exists) win.openPath(f.path);
        else win.say(qsTr("“%1” was moved or deleted.").arg(f.name));
    }
    // a recent file on the desk: its sheet in its own light, its name and where it lives; a button that opens it
    component Sheet: Item {
        id: sh
        property var file: ({})
        readonly property bool gone: sh.file.exists === false
        width: 124; height: 128
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: String(sh.file.name || "") + ", " + (sh.gone ? qsTr("No longer there — %1").arg(win.homeRel(sh.file.dir)) : win.homeRel(sh.file.dir))
        Accessible.focusable: true
        Accessible.onPressAction: win.recentOpen(sh.file)
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { win.recentOpen(sh.file); e.accepted = true; }
            else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) { win.recentMenu(sh.file); e.accepted = true; }
        }
        HoverHandler { id: shHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: shTap; onTapped: win.recentOpen(sh.file) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.recentMenu(sh.file) }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: shHov.hovered; pressed: shTap.pressed }
        FocusRing { anchors.fill: parent; radius: Theme.r2; active: sh.activeFocus }
        OwnKit.Mark {
            id: shMark
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s4
            size: 56
            opacity: sh.gone ? 0.4 : 1
            icon: sh.gone ? "" : win.artFor(sh.file.path)
            glyph: sh.gone ? "warn" : "note"
            glow: shHov.hovered || sh.activeFocus ? 0.46 : 0.32
            reach: 2.3
            scale: shTap.pressed ? 0.96 : 1
        }
        Text { textFormat: Text.PlainText
            id: shName
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.s4 + 56 + Theme.s3
            width: parent.width - Theme.s3
            horizontalAlignment: Text.AlignHCenter
            text: String(sh.file.name || "")
            elide: Text.ElideMiddle
            color: sh.gone ? Theme.swaTextSoft : Theme.swaTextValue
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.Medium
            renderType: Theme.textCrisp
        }
        Text { textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: shName.bottom; anchors.topMargin: 2
            width: parent.width - Theme.s3
            horizontalAlignment: Text.AlignHCenter
            text: sh.gone ? qsTr("No longer there") : win.homeRel(sh.file.dir)
            elide: Text.ElideMiddle
            color: Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tMicro
            renderType: Theme.textCrisp
        }
    }
    // a recent-files answer is taken whenever it carries a value — also one that came from the backup of a
    // damaged file, with its note said. Only an answer with no usable value leaves the old list alone (T-0247 R6)
    function takeRecent(r) {
        if (r && r.ok) {
            win.recent = r.recent || [];
            win.recentFailed = !!r.note && !(r.recent && r.recent.length);
            if (r.note) win.say(r.note);
        } else {
            win.recentFailed = true;
            if (r && r.error) win.say(r.error);
        }
    }
    function loadRecent() { win.runOp(["recent"], function (r) { win.takeRecent(r); }); }
    function firstOpen() {
        if (win.started) return;
        win.started = true;
        win.runOp(["prefs"], function (r) {
            if (r.ok) win.prefs = Object.assign({}, win.prefs, r.prefs || {});
            win.takeRecent(r);
        });
        win.runOp(["session"], function (r) {
            win.sessionLoaded = true;
            var s = r.ok ? (r.session || {}) : null;
            win.takeLive(r);
            if (r.ok && !r.note) {
                // the ordinary answer: a saved session, or a fresh profile's empty one
                win.restoreSession(s, false);
                win.flushPending();
                return;
            }
            if (r.ok && r.note && s && Array.isArray(s.tabs)) {
                // a usable value that rode in with a damage note (it came from the backup):
                // the tabs come back AND the note is said (T-0247 R6, finding 1)
                win.sessionDamaged = true;
                win.say(r.note);
                win.restoreSession(s, false);
                win.flushPending();
                return;
            }
            // no usable value: nothing is restored, and nothing may be written over it
            win.sessionFailed = true;
            win.say(r.note || r.error || qsTr("The last session could not be read."));
            if (r.note && !r.unread) { win.sessionDamaged = true; win.offerOrphans(); }     // the file itself is hurt, a re-read cannot help: its kept texts are all that is left
            else sessionRetryT.start();                             // the helper failed, or the file is closed to us now: it may be fine — read it again
            win.flushPending();
        });
    }
    // which buffers are there, as the answer with the session row says it. A row can be older than its buffer (it is written
    // 1.2 s after a key, the buffer 0.4 s): "nothing unsaved" in the row is not taken for the truth (T-0247)
    property var liveIds: ({})
    property bool liveBad: false                // … and when the folder can not be listed, no id counts as free
    function takeLive(r) {
        var o = {}, l = r && Array.isArray(r.kept) ? r.kept : [];
        for (var i = 0; i < l.length; i++) o[l[i]] = true;
        win.liveIds = o;
        win.liveBad = !!(r && r.keptBad);
    }
    function restoreSession(s, merge) {
        var tabs = Array.isArray(s.tabs) ? s.tabs : [];
        win.untitledSeq = merge ? Math.max(win.untitledSeq, Number(s.untitledSeq) || 0) : (Number(s.untitledSeq) || 0);
        var brought = 0;
        for (var i = 0; i < tabs.length; i++) {
            var row = tabs[i];
            if (!row || !row.id) continue;
            var live = !!win.liveIds[row.id];
            if (row.dirty || live) win.keptRows = win.keptRows.concat([String(row.id)]);
            if (merge && row.path && win.indexOfPath(row.path) >= 0) {
                // the same file is open already. The old row's unsaved text is never dropped into an
                // orphan: it comes back in a tab of its own that says so (T-0247 R7, finding 5)
                if (row.dirty || live) { win.recoverRow(row); brought++; }
                continue;                       // an older copy it still answered for (keptOld) is offered with the orphans
            }
            win.keptRows = win.keptRows.concat([String(row.keptOld || "")]);
            win.restoreTab(row, live);
            brought++;
        }
        if (tabsModel.count && (!merge || win.tabIndex < 0)) win.setTab(Math.max(0, Math.min(tabsModel.count - 1, Number(s.current) || 0)));
        if (merge && brought) win.say(qsTr("Your last session's tabs are back."));
        Qt.callLater(win.offerOrphans);
    }
    // T-0247 R7: kept text of a row whose file is open in a tab already: it gets a tab of its own beside that one, which
    // answers for the old copy (keptOld).
    function recoverRow(row) {
        win.runOp(["restore", row.id], function (r) {
            var at = win.indexOfPath(row.path), p = at >= 0 ? stack.paneAt(at) : null, name = win.baseName(row.path) || String(row.title || "");
            if (r.ok) {
                if (p && p.fileSeen && !p.waiting && p.savedText === r.text) { win.runOp(["unbackup", row.id], function () { }); return; }     // exactly this is in the file: it was saved, only the copy was not put away yet
                win.openRecovered(p ? p.tid : "", name, r.text, row.id);
                return;
            }
            if (r.gone) { win.say(qsTr("Your unsaved changes to “%1” are no longer kept.").arg(name)); return; }
            // it is there and can not be read now: an empty tab answers for it and offers to try again
            var id = win.newId(), title = name.length ? qsTr("%1 — recovered").arg(name) : qsTr("Recovered text");
            var i = win.addTab({ id: id, title: title });
            Qt.callLater(function () {
                var h = stack.paneAt(i);
                if (!h) return;
                h.setup({ id: id, title: title, untitled: true });
                h.keptOld = String(row.id);
                h.bannerErr = r.error || "";
                h.banner = "unkept";
                if (win.tabIndex < 0) win.setTab(i);
            });
            win.touchSession();
        });
    }
    // kept text read back while this pane already holds something: it comes back in a tab of its own, right
    // beside, dirty and under a fresh id — and that tab answers for the old copy from now on (T-0247 R4, R1)
    function openRecovered(besideTid, name, text, keptId) {
        var id = win.newId();
        var title = String(name || "").length ? qsTr("%1 — recovered").arg(name) : qsTr("Recovered text");
        var i = win.addTab({ id: id, title: title, dirty: true });
        var at = win.indexOfTid(besideTid) + 1;
        if (at > 0 && at < i) { tabsModel.move(i, at, 1); i = at; if (win.tabIndex >= at) win.tabIndex++; }     // the tab in front stays in front
        Qt.callLater(function () {
            var p = stack.paneAt(i);
            if (!p) return;
            p.setup({ id: id, title: title, untitled: true });
            p.loadText(String(text || ""), true);
            p.stands = "kept";
            p.keptOld = String(keptId || "");
            p.banner = "recovered";
            p.backupNow(true);
            if (win.tabIndex < 0) win.setTab(i);
        });
        win.touchSession();
    }
    // T-0247 E: an unread tab's file reads again while the tab holds typed or recovered text. The file is
    // never loaded over it — this tab keeps the text and lets the file's name go, and the file itself opens
    // in a tab of its own (R4)
    function openFileBeside(p) {
        var path = p.path;
        if (!path.length) return;
        p.releasePath();
        win.openPath(path);
    }
    // ── T-0247 orphans: kept text that no row answers for any more is offered back, once ──
    property bool orphansAsked: false
    property var keptRows: []                   // every id (and keptOld) a restored session row named
    function offerOrphans() {
        if (win.orphansAsked) return;
        win.orphansAsked = true;
        win.runOp(["orphans"], function (r) {
            var used = {}, i, p, wait = 0, brought = 0, lost = !r.ok;
            for (i = 0; i < win.keptRows.length; i++) if (win.keptRows[i].length) used[win.keptRows[i]] = true;
            for (i = 0; i < tabsModel.count; i++) {
                used[tabsModel.get(i).tid] = true;
                p = stack.paneAt(i);
                if (p && p.keptOld.length) used[p.keptOld] = true;
            }
            for (i = 0; i < win.closedTabs.length; i++) used[String(win.closedTabs[i].id || "")] = true;
            function told() {
                if (wait) return;
                if (lost) win.say((win.notice.length ? win.notice + " " : "") + qsTr("Unsaved text from an earlier session could not be read."));
                else if (brought && !win.sessionDamaged) win.say(qsTr("Unsaved text from an earlier session."));     // with a damaged session that word stays; the tab says it itself
            }
            var lots = r.ok && Array.isArray(r.orphans) ? r.orphans : [], shut = r.ok && Array.isArray(r.unread) ? r.unread : [];
            for (i = 0; i < shut.length; i++) if (!used[shut[i]]) lost = true;
            for (i = 0; i < lots.length; i++) (function (o) {
                if (!o || !o.id || used[o.id]) return;
                used[o.id] = true;
                wait++;
                win.runOp(["restore", o.id], function (q) {
                    wait--;
                    if (!q.ok) { if (!q.gone) lost = true; told(); return; }
                    brought++;
                    win.tabsTouched = true;      // all that was kept is on the screen now: these tabs may be written down, also where the damaged session was (that file is set aside)
                    var id = win.newId();
                    var title = String(o.first || "").trim().substring(0, 40).trim() || qsTr("Untitled");
                    var at = win.addTab({ id: id, title: title, dirty: true });
                    Qt.callLater(function () {
                        var pn = stack.paneAt(at);
                        if (!pn) return;
                        pn.setup({ id: id, title: title, untitled: true });
                        pn.loadText(String(q.text || ""), true);
                        pn.stands = "kept";
                        pn.keptOld = o.id;
                        pn.orphanKept = true;
                        pn.banner = "recovered";
                        pn.backupNow(true);
                        if (win.tabIndex < 0) win.setTab(at);
                    });
                    win.touchSession();
                    told();
                });
            })(lots[i]);
            told();
        });
    }
    // the first session read got no answer (a dead helper), though the file may be fine: read it once more, a few
    // seconds later and at latest before anything would be written — a good answer brings the old tabs back
    // alongside whatever was opened meanwhile, and only then are writes allowed again
    Timer { id: sessionRetryT; interval: 3000; onTriggered: win.retrySession() }
    function retrySession() {
        if (win.sessionRetrying || !win.sessionFailed || win.sessionDamaged) return;
        win.sessionRetrying = true;
        win.runOp(["session"], function (r) {
            win.sessionRetrying = false;
            var s = r.ok ? (r.session || {}) : null;
            win.takeLive(r);
            if (r.ok && (!r.note || (s && Array.isArray(s.tabs)))) {
                // a usable value — also one from the backup, with its note (R6)
                win.sessionFailed = false;
                if (r.note) { win.sessionDamaged = true; win.say(r.note); }
                win.restoreSession(s || {}, true);
                return;
            }
            if (r.note && !r.unread) { win.sessionDamaged = true; win.say(r.note); win.offerOrphans(); }
        });
    }
    // an open request that came before the session was read waits for it
    property var pendingOpen: []
    function flushPending() {
        var p = win.pendingOpen;
        win.pendingOpen = [];
        for (var i = 0; i < p.length; i++) win.openPath(p[i]);
        if (!p.length && !tabsModel.count) { }       // nothing open: the start page shows
    }
    function sessionBlob() {
        var tabs = [];
        for (var i = 0; i < tabsModel.count; i++) {
            var pn = stack.paneAt(i);
            if (!pn) continue;
            tabs.push(pn.sessionRow());
        }
        return JSON.stringify({ tabs: tabs, current: win.tabIndex, untitledSeq: win.untitledSeq, at: Date.now() });
    }
    function saveSession() {
        if (!win.started || !win.sessionLoaded) return;             // never before the saved session was read
        if (win.sessionRetrying || sessionRetryT.running) return;   // a session value may still arrive: nothing is written yet (R6)
        if (win.sessionFailed) {
            // the helper gave no answer: the saved session may be fine — read it again instead of writing over it
            if (!win.sessionDamaged) { win.retrySession(); return; }
            // the file itself is damaged and had no usable backup: only the person's own tab changes may replace it
            if (!win.tabsTouched) return;
        }
        for (var i = 0; i < tabsModel.count; i++) { var pn = stack.paneAt(i); if (!pn || !pn.tid.length) { win.touchSession(); return; } }     // a tab that is only just being made would be missing in it
        win.runOp(["setsession", win.sessionBlob()], function (r) {
            if (!r.ok && !win.sessionUnsaved) win.say(r.error || qsTr("The open tabs could not be remembered."));       // said once, until it works again
            win.sessionUnsaved = !r.ok;
        });
    }
    Timer { id: sessionT; interval: 1200; onTriggered: win.saveSession() }
    function touchSession() { sessionT.restart(); }
    function persistAll() {
        for (var i = 0; i < tabsModel.count; i++) { var pn = stack.paneAt(i); if (pn) pn.backupNow(); }
        win.saveSession();
    }
    function refreshBackupFailed() {
        for (var i = 0; i < tabsModel.count; i++) {
            var pn = stack.paneAt(i);
            if (pn && pn.notKept) { win.backupFailed = true; return; }
        }
        win.backupFailed = false;
    }

    // ══ TABS ════════════════════════════════════════════════════════════════════════════════════
    function addTab(row) {
        tabsModel.append({ tid: row.id, title: row.title, path: row.path || "", dirty: !!row.dirty, ro: false });
        return tabsModel.count - 1;
    }
    function setTab(i) {
        if (i < 0 || i >= tabsModel.count) return;
        win.tabIndex = i;
        win.touchSession();
        Qt.callLater(function () { var p = stack.paneAt(win.tabIndex); if (p) p.takeFocus(); if (win.findOn) win.runFind(false); });
    }
    function newTab(text) {
        win.tabsTouched = true;
        win.untitledSeq++;
        var id = win.newId(), t = win.untitledSeq === 1 ? qsTr("Untitled") : qsTr("Untitled %1").arg(win.untitledSeq);
        var i = win.addTab({ id: id, title: t });
        Qt.callLater(function () {
            var p = stack.paneAt(i);
            if (p) { p.setup({ id: id, title: t, untitled: true }); if (text) p.loadText(text, false); }
            win.setTab(i);
        });
        return i;
    }
    function indexOfPath(p) {
        for (var i = 0; i < tabsModel.count; i++) if (tabsModel.get(i).path === p) return i;
        return -1;
    }
    function openPath(p) {
        p = String(p || "").replace(/^file:\/\//, "");
        if (!p.length) return;
        if (!win.started) { win.pendingOpen = win.pendingOpen.concat([p]); win.firstOpen(); return; }
        win.tabsTouched = true;                  // an open the person asked for: the session may be written again
        var at = win.indexOfPath(p);
        if (at >= 0) { win.setTab(at); return; }
        win.runOp(["open", p], function (r) {
            if (!r.ok) { win.say(r.error || qsTr("That file could not be opened.")); return; }
            var again = win.indexOfPath(r.path);
            if (again >= 0) { win.setTab(again); return; }
            // a fresh, untouched Untitled tab in front is replaced, like Notepad
            var reuse = -1, c = win.cur;
            if (c && c.untitled && !c.dirty && c.textLength() === 0 && !c.keptOld.length) reuse = win.tabIndex;
            var id = win.newId(), i;
            if (reuse >= 0) {
                i = reuse;
                tabsModel.set(i, { tid: tabsModel.get(i).tid, title: r.name, path: r.path, dirty: false, ro: !r.writable });
                id = tabsModel.get(i).tid;
            } else i = win.addTab({ id: id, title: r.name, path: r.path });
            var fill = function () {
                var pn = stack.paneAt(i);
                if (!pn) return;
                pn.setup({ id: id, title: r.name, path: r.path });
                pn.applyFile(r);
                win.setTab(i);
            };
            if (reuse >= 0) fill(); else Qt.callLater(fill);        // the tab that is there takes it at once: no key can come in between
            Quickshell.execDetached(NyxOpen.note(r.path));
            win.runOp(["addrecent", r.path], function (q) { win.takeRecent(q); });
        });
    }
    function restoreTab(row, live) {
        if (!row || !row.id) return;
        // "nothing unsaved" in the row, and yet a buffer is there: the shell ended before the row was written again (T-0247).
        // An untitled tab simply is that text; beside a file it comes in a tab of its own (recoverRow, once the file is read),
        // and this tab gets a fresh id so that nothing typed here is written over it
        var beside = !!live && !row.dirty && !!row.path;
        if (live && !row.dirty && !row.path) row = Object.assign({}, row, { dirty: true });
        var id = beside || (win.liveBad && !row.dirty) ? win.newId() : row.id, as = id === row.id ? row : Object.assign({}, row, { id: id });
        var i = win.addTab({ id: id, title: row.title || win.baseName(row.path) || qsTr("Untitled"), path: row.path || "", dirty: !!row.dirty });
        Qt.callLater(function () {
            var pn = stack.paneAt(i);
            if (!pn) return;
            pn.setup({ id: id, title: row.title, path: row.path || "", untitled: !row.path });
            pn.restoreFrom(as, beside ? function () { win.recoverRow(row); } : null);
        });
    }
    function closeTab(i, force) {
        if (i < 0 || i >= tabsModel.count) return;
        var pn = stack.paneAt(i);
        if (pn && pn.dirty && !force) {
            ask.show({ title: qsTr("Save the changes to “%1”?").arg(pn.title),
                       body: qsTr("If you don't save, your changes to this file will be lost."),
                       detail: pn.path.length ? win.homeRel(pn.path) : qsTr("This text was never saved to a file."),
                       choices: [{ id: "save", label: pn.path.length ? qsTr("Save") : qsTr("Save as…") }, { id: "drop", label: qsTr("Don't save") }],
                       defaultId: "save" }, function (id) {
                if (id === "save") pn.save(false, function (ok) { if (ok) win.closeTab(win.indexOfTid(pn.tid), false); });       // not by force: what was typed while it was saved is asked about again
                else if (id === "drop") win.closeTab(win.indexOfTid(pn.tid), true);
            });
            return;
        }
        if (pn) {
            win.closedTabs = win.closedTabs.concat([{ path: pn.path, id: pn.tid, title: pn.title, dirty: pn.dirty, lang: pn.lang,
                                                       enc: pn.enc, eol: pn.eol, bom: pn.bom, mtime: pn.mtime,
                                                       stands: pn.stands, fileSeen: pn.fileSeen, keptOld: pn.keptOld, orphan: pn.orphanKept }]).slice(-20);
            if (pn.dirty) {
                // closing a dirty tab without saving is the person's "don't save": the only unbackup beside a
                // true save (T-0247 R1). What they chose to drop is still there for Ctrl+Shift+T.
                pn.dropText();
            }
            // a clean tab keeps nothing under its id that a save did not already settle: no unbackup (R1).
            // A tab that still answers for an unread kept copy (keptOld) leaves that copy in place:
            // with its row gone, the orphan flow offers it back later.
        }
        var wasCur = i === win.tabIndex;
        win.tabsTouched = true;
        tabsModel.remove(i);
        if (!tabsModel.count) win.tabIndex = -1;
        else if (i < win.tabIndex || (wasCur && win.tabIndex >= tabsModel.count)) win.tabIndex = Math.max(0, win.tabIndex - 1);
        win.setTab(win.tabIndex);
        win.touchSession();
    }
    function indexOfTid(t) {
        for (var i = 0; i < tabsModel.count; i++) if (tabsModel.get(i).tid === t) return i;
        // a tab whose id moved on when its kept copy could not be read back still answers to the old one (T-0247 B)
        for (var k = 0; k < tabsModel.count; k++) { var p = stack.paneAt(k); if (p && p.keptOld === t) return k; }
        return -1;
    }
    function closeOthers(i) {
        var keep = tabsModel.get(i).tid;
        for (var k = tabsModel.count - 1; k >= 0; k--) if (tabsModel.get(k).tid !== keep) { var pn = stack.paneAt(k); if (!pn || !pn.dirty) win.closeTab(k, false); }
        win.setTab(win.indexOfTid(keep));
        if (tabsModel.count > 1) win.say(qsTr("Tabs with unsaved changes were kept open."));
    }
    function closeRight(i) {
        for (var k = tabsModel.count - 1; k > i; k--) { var pn = stack.paneAt(k); if (!pn || !pn.dirty) win.closeTab(k, false); }
        if (tabsModel.count - 1 > i) win.say(qsTr("Tabs with unsaved changes were kept open."));
    }
    function reopenClosed() {
        if (!win.closedTabs.length) { win.say(qsTr("No closed tab to bring back.")); return; }
        var c = win.closedTabs[win.closedTabs.length - 1];
        win.closedTabs = win.closedTabs.slice(0, -1);
        if (c.dirty || !c.path) {
            win.runOp(["restore", c.id], function (r) {
                if (!r.ok) {
                    if (!r.gone) win.closedTabs = win.closedTabs.concat([c]);       // it is still there: Ctrl+Shift+T can try again
                    else if (c.path) { win.openPath(c.path); return; }
                    win.say(r.error);
                    return;
                }
                var id = win.newId(), i = win.addTab({ id: id, title: c.title, path: c.path, dirty: true });
                Qt.callLater(function () {
                    var pn = stack.paneAt(i);
                    pn.setup({ id: id, title: c.title, path: c.path, untitled: !c.path });
                    pn.enc = c.enc || "utf-8"; pn.eol = c.eol || "lf"; pn.bom = !!c.bom; pn.mtime = c.mtime || 0;
                    pn.loadText(r.text, true);
                    // the tab stands for what it stood for when it was closed (T-0247 R2, R3)
                    pn.stands = c.stands || (c.path ? "file" : "new");
                    pn.fileSeen = c.fileSeen !== undefined ? !!c.fileSeen : !!c.path;
                    pn.keptOld = String(c.keptOld || "");
                    pn.orphanKept = !!c.orphan;
                    if (c.path) pn.savedText = null;            // compared with the file on the next save
                    pn.backupNow(true);                         // under its new id nothing is kept yet
                    win.setTab(i);
                });
            });
        } else win.openPath(c.path);
    }
    function moveTab(i, d) {
        var j = i + d;
        if (i < 0 || j < 0 || j >= tabsModel.count) return;
        tabsModel.move(i, j, 1);
        win.tabIndex = j;
        win.touchSession();
    }
    function cycleTab(d) { if (tabsModel.count) win.setTab((win.tabIndex + d + tabsModel.count) % tabsModel.count); }

    // ══ FILE COMMANDS ═══════════════════════════════════════════════════════════════════════════
    function pickOpen() {
        var d = win.cur && win.cur.path.length ? win.dirName(win.cur.path) : "";
        win.runOp(["pick", "open", d], function (r) {
            if (!r.ok) { if (r.error) win.say(r.error); return; }
            var ps = r.paths || [r.path];
            for (var i = 0; i < ps.length; i++) win.openPath(ps[i]);
        });
    }
    function saveCur(as) { if (win.cur) win.cur.save(as, null); }
    function saveAll() {
        // said only from the answers: what was truly saved, what was not, what still needs a name
        var waiting = 0, saved = 0, failed = [], un = 0;
        for (var i = 0; i < tabsModel.count; i++) {
            var pn = stack.paneAt(i);
            if (!pn || !pn.dirty) continue;
            if (!pn.path.length) { un++; continue; }
            waiting++;
            (function (p) {
                p.save(false, function (ok) {
                    if (ok) saved++; else failed.push(p.title);
                    waiting--;
                    if (!waiting) win.savedAllSay(saved, failed, un);
                });
            })(pn);
        }
        if (!waiting) win.savedAllSay(saved, failed, un);
    }
    function savedAllSay(saved, failed, un) {
        var parts = [];
        if (saved) parts.push(saved === 1 ? qsTr("Saved 1 file.") : qsTr("Saved %1 files.").arg(saved));
        if (failed.length) parts.push(qsTr("“%1” could not be saved.").arg(failed.join("”, “")));
        if (un) parts.push(qsTr("%1 Untitled tab(s) still need a name — use Save as.").arg(un));
        win.say(parts.length ? parts.join(" ") : qsTr("Nothing to save."));
    }
    function revertCur() {
        var c = win.cur;
        if (!c || !c.path.length) return;
        if (!c.dirty) { c.reload(); return; }
        ask.show({ title: qsTr("Go back to the saved “%1”?").arg(c.title), body: qsTr("The changes since the last save will be thrown away."),
                   choices: [{ id: "rev", label: qsTr("Revert") }], defaultId: "rev" }, function (id) { if (id === "rev") c.reload(true); });
    }
    function printCur() {
        var c = win.cur;
        if (!c) return;
        if (c.peekOnly()) return;
        prn.open({ kind: "text", title: c.title, text: c.text(), markdown: false });
    }
    function showInFiles(p) { if (p) Quickshell.execDetached(["qs", "ipc", "call", "files", "at", win.dirName(p)]); }
    function copyText(t) { copyProc.text = String(t); copyProc.running = false; copyProc.running = true; }
    Process {
        id: copyProc
        property string text: ""
        command: ["wl-copy"]
        stdinEnabled: true
        onStarted: { copyProc.write(copyProc.text); copyProc.stdinEnabled = false; }
        onExited: copyProc.stdinEnabled = true
    }

    // ══ FIND / REPLACE ══════════════════════════════════════════════════════════════════════════
    property var matches: []       // [[start, end], ...] in the current tab
    property int matchAt: -1
    readonly property string matchText: !win.findQuery.length ? "" : win.findError.length ? qsTr("Bad pattern")
        : win.findRegex && finder.slow ? qsTr("Still searching…") : !win.matches.length ? qsTr("No results") : win.matchAt >= 0 ? qsTr("%1 of %2").arg(win.matchAt + 1).arg(win.matches.length)
        : (win.matches.length === 1 ? qsTr("1 match") : qsTr("%1 matches").arg(win.matches.length))
    function findRe() {
        var q = win.findQuery;
        if (!q.length) return null;
        var src = win.findRegex ? q : q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        if (win.findWord) src = "\\b" + src + "\\b";
        try { win.findError = ""; return new RegExp(src, "g" + (win.findCase ? "" : "i") + "m"); }
        catch (e) { win.findError = String(e.message || e); return null; }
    }
    // F15: plain text is searched here (always quick). A regular expression goes to EditorFind.js in a worker, because
    // one slow pattern used to stop the whole shell; `then` runs when the matches are in.
    property int findSeq: 0
    property var findTab: null       // the tab the matches belong to
    property string findText: ""     // exact document text the current matches were computed against (PRP-0290)
    property string findSpec: ""     // query + flags the current matches were computed against (PRP-0290)
    WorkerScript {
        id: finder
        source: "file://" + Quickshell.shellPath("EditorFind.js")
        property var now: null       // the question being answered; only the newest one waits behind it
        property var next: null
        property bool slow: false
        function ask(m, done) {
            if (finder.now) {        // a replace that waits is never pushed out by a search: it searches again itself
                if (!finder.next || finder.next.m.rep === null) finder.next = { m: m, done: done };
                return;
            }
            finder.now = { m: m, done: done };
            finderSlow.restart();
            finder.sendMessage(m);
        }
        onMessage: function (r) {
            var j = finder.now, n = finder.next;
            finder.now = null; finder.next = null; finder.slow = false;
            finderSlow.stop();
            if (n) finder.ask(n.m, n.done);
            if (j) j.done(r);
        }
    }
    Timer { id: finderSlow; interval: 400; onTriggered: finder.slow = true }
    function runFind(jump, then) {
        var c = win.cur, seq = ++win.findSeq;
        if (!c) { win.matches = []; win.findText = ""; win.findSpec = ""; return; }
        var re = win.findRe(), t = c.text(), spec = win._findKey(), out = [];
        if (re && win.findRegex) {
            if (win.findTab !== c) { win.matches = []; win.matchAt = -1; win.findText = ""; win.findSpec = ""; }
            finder.ask({ id: seq, text: t, src: re.source, flags: re.flags, limit: 20000, ms: 1000, rep: null }, function (r) {
                if (seq !== win.findSeq || c !== win.cur) return;       // asked again since, or another tab
                if (c.text() !== t || win._findKey() !== spec) { win.dropMatches(c); return; }
                for (var i = 0; i < r.at.length; i += 2) out.push([r.at[i], r.at[i + 1]]);
                var keep = jump || then ? -1 : win.matchAt;             // searched again after an edit: stay on this match
                win.found(c, out, jump, then, t, spec);
                if (keep >= 0 && keep < out.length) win.matchAt = keep;
            });
            return;
        }
        if (re) {
            var m;
            while ((m = re.exec(t)) !== null && out.length < 20000) {
                if (m[0].length === 0) { re.lastIndex++; continue; }
                out.push([m.index, m.index + m[0].length]);
            }
        }
        win.found(c, out, jump, then, t, spec);
    }
    function found(c, out, jump, then, text, spec) {
        win.findTab = c;
        win.findText = text !== undefined ? text : c.text();
        win.findSpec = spec !== undefined ? spec : win._findKey();
        win.matches = out;
        win.matchAt = -1;
        c.paintMatches();
        if (jump && out.length) win.findNext(1, true);
        if (then) then();
    }
    function _findKey() {
        return (win.findCase ? "1" : "0") + (win.findWord ? "1" : "0") + (win.findRegex ? "1" : "0") + "\0" + win.findQuery;
    }
    function _matchesFresh(c) {
        return !!(c && win.findTab === c && win.findSpec === win._findKey() && win.findText === c.text());
    }
    function findNext(d, fromCaret) {
        var c = win.cur;
        if (!c) return;
        if (!win._matchesFresh(c) || !win.matches.length) {
            if (win.findQuery.length) win.runFind(false, function () { if (win.matches.length) win.findNext(d, fromCaret); });
            return;
        }
        var pos = c.caret(), n = win.matches.length, k = -1;
        if (d > 0) { for (var i = 0; i < n; i++) if (win.matches[i][0] >= (fromCaret ? c.selStart() : pos)) { k = i; break; } if (k < 0) k = 0; }
        else { for (var j = n - 1; j >= 0; j--) if (win.matches[j][1] < c.selEnd() || (win.matches[j][0] < c.selStart())) { k = j; break; } if (k < 0) k = n - 1; }
        if (!fromCaret && win.matchAt >= 0) k = (win.matchAt + d + n) % n;
        win.matchAt = k;
        c.selectRange(win.matches[k][0], win.matches[k][1]);
        c.paintMatches();
    }
    // The worker answers a little later. Until then the old places are wrong for the changed text: nothing may use them.
    function dropMatches(c) { win.matches = []; win.matchAt = -1; win.findText = ""; win.findSpec = ""; c.paintMatches(); }
    function replaceOne() {
        var c = win.cur;
        if (!c || c.readOnly) return;
        if (!win._matchesFresh(c)) {
            if (win.findRegex) {
                win.dropMatches(c);
                win.findNext(1, true);
                return;
            }
            var prevAt = win.matchAt;
            win.runFind(false);
            if (!win.matches.length) return;
            var a0 = c.selStart(), b0 = c.selEnd(), picked = -1;
            for (var k = 0; k < win.matches.length; k++)
                if (win.matches[k][0] === a0 && win.matches[k][1] === b0) { picked = k; break; }
            if (picked < 0 && prevAt >= 0) {
                for (var k2 = 0; k2 < win.matches.length; k2++)
                    if (win.matches[k2][0] >= a0) { picked = k2; break; }
                if (picked < 0) picked = 0;
            }
            win.matchAt = picked;
        }
        if (win.matchAt < 0 || win.matchAt >= win.matches.length) { win.findNext(1, true); return; }
        var m = win.matches[win.matchAt];
        var rep = win.replaceText;
        if (win.findRegex) { var re = win.findRe(); var src = c.part(m[0], m[1]); rep = src.replace(new RegExp(re.source, re.flags.replace("g", "")), win.replaceText); }
        c.replaceRange(m[0], m[1], rep);
        var after = m[0] + rep.length;
        if (win.findRegex) { win.dropMatches(c); c.selectRange(after, after); }     // Replace again before the answer goes on from here
        win.runFind(false, function () {
            for (var i = 0; i < win.matches.length; i++) if (win.matches[i][0] >= after) { win.matchAt = i; c.selectRange(win.matches[i][0], win.matches[i][1]); break; }
        });
    }
    function replaceAll() {
        var c = win.cur;
        if (!c || c.readOnly) return;
        var re = win.findRe();
        if (!re) { win.say(qsTr("Nothing to replace.")); return; }
        var t = c.text();
        if (win.findRegex) {
            finder.ask({ id: 0, text: t, src: re.source, flags: re.flags, limit: 20000, ms: 5000, rep: win.replaceText }, function (r) {
                if (c !== win.cur || c.readOnly || c.text() !== t) { win.say(qsTr("The text changed, so nothing was replaced.")); return; }
                if (r.span === null) { win.say(qsTr("Nothing to replace.")); return; }
                c.replaceRange(r.a, r.b, r.span);
                win.dropMatches(c);
                win.runFind(false);
                var k = r.at.length / 2;
                win.say(r.more ? qsTr("Replaced the first %1 matches. Replace all again for the rest.").arg(k)
                       : k === 1 ? qsTr("Replaced 1 match. Ctrl+Z undoes it.") : qsTr("Replaced %1 matches. Ctrl+Z undoes it.").arg(k));
            });
            return;
        }
        if (!win._matchesFresh(c)) win.runFind(false);
        var n = win.matches.length;
        if (!n) { win.say(qsTr("Nothing to replace.")); return; }
        var a = win.matches[0][0], b = win.matches[n - 1][1];
        var span = t.substring(a, b).replace(re, function () { return win.replaceText; });
        c.replaceRange(a, b, span);
        win.runFind(false);
        win.say(n === 1 ? qsTr("Replaced 1 match. Ctrl+Z undoes it.") : qsTr("Replaced %1 matches. Ctrl+Z undoes it.").arg(n));
    }
    function openFind(replace) {
        if (!win.cur) return;
        win.findOn = true;
        win.replaceOn = !!replace;
        win.gotoOn = false;
        var s = win.cur.selectedText();
        if (s.length && s.length < 200 && s.indexOf("\n") < 0) { findField.text = s; win.findQuery = s; }
        Qt.callLater(function () { (replace && findField.text.length ? replField : findField).focusField(); findField.inputItem.selectAll(); win.runFind(false); });
    }
    function closeFind() { win.findOn = false; win.replaceOn = false; win.findSeq++; win.matches = []; win.matchAt = -1; win.findText = ""; win.findSpec = ""; if (win.cur) { win.cur.paintMatches(); win.cur.takeFocus(); } }
    function openGoto() { if (!win.cur) return; win.gotoOn = true; win.findOn = false; Qt.callLater(function () { gotoField.text = ""; gotoField.focusField(); }); }
    function doGoto(t) {
        var m = /^\s*(\d+)(?:\s*[:,]\s*(\d+))?\s*$/.exec(String(t || ""));
        if (!m || !win.cur) { win.say(qsTr("Type a line number, or line:column.")); return; }
        if (Number(m[1]) > win.cur.lineCount && win.cur.peekOnly()) return;
        win.cur.gotoLine(Number(m[1]), m[2] ? Number(m[2]) : 1);
        win.gotoOn = false;
        win.cur.takeFocus();
    }

    // ══ KEYS (the whole window) ═════════════════════════════════════════════════════════════════
    function onKey(k, mods, txt) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0, alt = (mods & Qt.AltModifier) !== 0;
        if (ctrl && !alt) {
            if (k === Qt.Key_N) { win.newTab(""); return true; }
            if (k === Qt.Key_T && shift) { win.reopenClosed(); return true; }
            if (k === Qt.Key_T) { win.newTab(""); return true; }
            if (k === Qt.Key_O) { win.pickOpen(); return true; }
            if (k === Qt.Key_S && shift) { win.saveCur(true); return true; }
            if (k === Qt.Key_S) { win.saveCur(false); return true; }
            if (k === Qt.Key_W || k === Qt.Key_F4) { if (tabsModel.count) win.closeTab(win.tabIndex, false); else win.dismissed(); return true; }
            if (k === Qt.Key_F && !shift) { win.openFind(false); return true; }
            if (k === Qt.Key_H) { win.openFind(true); return true; }
            if (k === Qt.Key_G) { win.openGoto(); return true; }
            if (k === Qt.Key_P) { win.printCur(); return true; }
            if (k === Qt.Key_Tab || k === Qt.Key_Backtab) { win.cycleTab(shift || k === Qt.Key_Backtab ? -1 : 1); return true; }
            if (k === Qt.Key_PageDown) { if (shift) win.moveTab(win.tabIndex, 1); else win.cycleTab(1); return true; }
            if (k === Qt.Key_PageUp) { if (shift) win.moveTab(win.tabIndex, -1); else win.cycleTab(-1); return true; }
            if (k === Qt.Key_Equal || k === Qt.Key_Plus) { win.setPref("fontSize", Math.min(40, win.prefs.fontSize + 1)); return true; }
            if (k === Qt.Key_Minus) { win.setPref("fontSize", Math.max(8, win.prefs.fontSize - 1)); return true; }
            if (k === Qt.Key_0) { win.setPref("fontSize", 14); return true; }
            if (k >= Qt.Key_1 && k <= Qt.Key_9 && !shift) { var n = k - Qt.Key_1; win.setTab(k === Qt.Key_9 ? tabsModel.count - 1 : n); return true; }
            if ((k === Qt.Key_Slash && shift) || k === Qt.Key_Question) { win.keysOpen = true; return true; }
        }
        if (alt && !ctrl && k === Qt.Key_Z) { win.setPref("wrap", !win.prefs.wrap); return true; }
        if (ctrl && alt && k === Qt.Key_S) { win.saveAll(); return true; }
        if (k === Qt.Key_F3) { win.findNext(shift ? -1 : 1, false); return true; }
        if (k === Qt.Key_F5 && !ctrl) { if (win.cur) win.cur.insertAtCaret(Qt.formatDateTime(new Date(), (Prefs.timeFmt + " yyyy-MM-dd"))); return true; }
        if (k === Qt.Key_Escape) {
            if (win.keysOpen) { win.keysOpen = false; return true; }
            if (win.gotoOn) { win.gotoOn = false; if (win.cur) win.cur.takeFocus(); return true; }
            if (win.findOn) { win.closeFind(); return true; }
            return false;
        }
        return false;
    }

    // ══ MENUS ═══════════════════════════════════════════════════════════════════════════════════
    function menuAt(item, title, rows) {
        var g = item.mapToItem(null, 0, item.height);
        Menu.openAtPointer(rows, null, title || "", win.x + g.x, win.y + g.y);
    }
    function recentRows() {
        var rows = [];
        for (var i = 0; i < Math.min(15, win.recent.length); i++) {
            (function (r) {
                if (r.exists) rows.push({ label: r.name, icon: "note", hint: win.homeRel(r.dir), action: function () { win.openPath(r.path); } });
            })(win.recent[i]);
        }
        if (rows.length) { rows.push({ separator: true }); rows.push({ label: qsTr("Clear recent files"), icon: "x", action: function () { win.runOp(["clearrecent"], function (r) { win.takeRecent(r); }); } }); }
        else rows.push({ label: win.recentFailed ? qsTr("The list of recent files could not be read.") : qsTr("Nothing opened yet"), icon: "info", action: function () { } });
        return rows;
    }
    function langRows() {
        var rows = [];
        for (var i = 0; i < Syn.LANGS.length; i++) (function (L) {
            rows.push({ label: qsTr(L.label), check: win.cur && win.cur.lang === L.id, action: function () { if (win.cur) win.cur.setLang(L.id); } });
        })(Syn.LANGS[i]);
        return rows;
    }
    function indentRows() {
        var rows = [];
        [2, 4, 8].forEach(function (w) {
            rows.push({ label: qsTr("Tab width: %1").arg(w), check: win.prefs.tabWidth === w, action: function () { win.setPref("tabWidth", w); } });
        });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Indent with spaces"), check: win.prefs.spaces, action: function () { win.setPref("spaces", true); } });
        rows.push({ label: qsTr("Indent with tabs"), check: !win.prefs.spaces, action: function () { win.setPref("spaces", false); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Convert indentation to spaces"), icon: "refresh", action: function () { if (win.cur) win.cur.convertIndent(true); } });
        rows.push({ label: qsTr("Convert indentation to tabs"), icon: "refresh", action: function () { if (win.cur) win.cur.convertIndent(false); } });
        return rows;
    }
    function encRows() {
        var c = win.cur;
        if (!c) return [];
        var rows = [];
        [["utf-8", false, qsTr("UTF-8")], ["utf-8", true, qsTr("UTF-8 with BOM")], ["utf-16", true, qsTr("UTF-16")], ["latin-1", false, qsTr("Western (Latin-1)")]].forEach(function (e) {
            rows.push({ label: qsTr("Save as %1").arg(e[2]), check: c.enc === e[0] && c.bom === e[1], action: function () { if (c.peekOnly()) return; c.enc = e[0]; c.bom = e[1]; c.markDirty(); win.say(qsTr("The next save writes %1.").arg(e[2])); } });
        });
        return rows;
    }
    function eolRows() {
        var c = win.cur;
        if (!c) return [];
        return [["lf", qsTr("LF — Linux and macOS")], ["crlf", qsTr("CRLF — Windows")], ["cr", qsTr("CR — classic Mac")]].map(function (e) {
            return { label: e[1], check: c.eol === e[0], action: function () { if (c.eol !== e[0] && !c.peekOnly()) { c.eol = e[0]; c.markDirty(); win.say(qsTr("Line endings will be saved as %1.").arg(e[0].toUpperCase())); } } };
        });
    }
    function editRows(c) {
        if (!c) return [];
        var sel = c.selectedText().length > 0;
        return [
            { label: qsTr("Undo"), icon: "prev", hint: "Ctrl+Z", enabled: c.canUndo(), action: function () { c.undo(); } },
            { label: qsTr("Redo"), icon: "next", hint: "Ctrl+Shift+Z", enabled: c.canRedo(), action: function () { c.redo(); } },
            { separator: true },
            { label: qsTr("Cut"), icon: "clip", hint: "Ctrl+X", enabled: sel && !c.readOnly, action: function () { c.cut(); } },
            { label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", enabled: sel, action: function () { c.copy(); } },
            { label: qsTr("Paste"), icon: "clip", hint: "Ctrl+V", enabled: !c.readOnly, action: function () { c.paste(); } },
            { label: qsTr("Select all"), icon: "check", hint: "Ctrl+A", action: function () { c.selectAll(); } },
            { separator: true },
            { label: qsTr("Toggle comment"), icon: "code", hint: "Ctrl+/", enabled: !c.readOnly && (Syn.commentMark(c.lang).length > 0 || Syn.blockMarks(c.lang) !== null), action: function () { c.toggleComment(); } },
            { label: qsTr("Duplicate line"), icon: "plus", hint: "Ctrl+D", enabled: !c.readOnly, action: function () { c.duplicateLines(); } },
            { label: qsTr("Delete line"), icon: "x", hint: "Ctrl+Shift+K", enabled: !c.readOnly, action: function () { c.deleteLines(); } },
            { label: qsTr("Move line up"), icon: "up", hint: "Alt+↑", enabled: !c.readOnly, action: function () { c.moveLines(-1); } },
            { label: qsTr("Move line down"), icon: "down", hint: "Alt+↓", enabled: !c.readOnly, action: function () { c.moveLines(1); } },
            { label: qsTr("Transform"), icon: "type", enabled: !c.readOnly, items: [
                { label: qsTr("UPPERCASE"), action: function () { c.rewrite("upper"); } },
                { label: qsTr("lowercase"), action: function () { c.rewrite("lower"); } },
                { label: qsTr("Title Case"), action: function () { c.rewrite("title"); } },
                { separator: true },
                { label: qsTr("Sort lines A → Z"), action: function () { c.rewrite("sort"); } },
                { label: qsTr("Sort lines Z → A"), action: function () { c.rewrite("rsort"); } },
                { label: qsTr("Remove duplicate lines"), action: function () { c.rewrite("uniq"); } },
                { label: qsTr("Trim trailing spaces"), action: function () { c.rewrite("trim"); } }
            ] },
            { label: qsTr("Insert date and time"), icon: "clock", hint: "F5", enabled: !c.readOnly, action: function () { c.insertAtCaret(Qt.formatDateTime(new Date(), (Prefs.timeFmt + " yyyy-MM-dd"))); } }
        ];
    }
    function moreRows() {
        var c = win.cur;
        var rows = [
            { label: qsTr("New tab"), icon: "plus", hint: "Ctrl+N", action: function () { win.newTab(""); } },
            { label: qsTr("Open…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pickOpen(); } },
            { label: qsTr("Open recent"), icon: "clock", items: win.recentRows() },
            { label: qsTr("Reopen closed tab"), icon: "refresh", hint: "Ctrl+Shift+T", enabled: win.closedTabs.length > 0, action: function () { win.reopenClosed(); } },
            { separator: true },
            { label: qsTr("Save"), icon: "disk", hint: "Ctrl+S", enabled: !!c, action: function () { win.saveCur(false); } },
            { label: qsTr("Save as…"), icon: "disk", hint: "Ctrl+Shift+S", enabled: !!c, action: function () { win.saveCur(true); } },
            { label: qsTr("Save all"), icon: "disk", hint: "Ctrl+Alt+S", enabled: tabsModel.count > 0, action: function () { win.saveAll(); } },
            { label: qsTr("Revert to saved"), icon: "refresh", enabled: !!c && c.path.length > 0, action: function () { win.revertCur(); } },
            { label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", enabled: !!c, action: function () { win.printCur(); } },
            { separator: true },
            { label: qsTr("Show in Files"), icon: "folder", enabled: !!c && c.path.length > 0, action: function () { win.showInFiles(c.path); } },
            { label: qsTr("Copy file path"), icon: "clip", enabled: !!c && c.path.length > 0, action: function () { win.copyText(c.path); win.say(qsTr("Path copied")); } },
            { separator: true },
            { label: qsTr("View"), icon: "eye", items: [
                { label: qsTr("Word wrap"), check: win.prefs.wrap, hint: "Alt+Z", action: function () { win.setPref("wrap", !win.prefs.wrap); } },
                { label: qsTr("Line numbers"), check: win.prefs.lineNumbers, action: function () { win.setPref("lineNumbers", !win.prefs.lineNumbers); } },
                { label: qsTr("Highlight the current line"), check: win.prefs.currentLine, action: function () { win.setPref("currentLine", !win.prefs.currentLine); } },
                { label: qsTr("Show matching brackets"), check: win.prefs.brackets, action: function () { win.setPref("brackets", !win.prefs.brackets); } },
                { label: qsTr("Markdown preview"), check: win.prefs.preview, enabled: !!c && c.lang === "md", action: function () { win.setPref("preview", !win.prefs.preview); } },
                { separator: true },
                { label: qsTr("Zoom in"), hint: "Ctrl+=", action: function () { win.setPref("fontSize", Math.min(40, win.prefs.fontSize + 1)); } },
                { label: qsTr("Zoom out"), hint: "Ctrl+−", action: function () { win.setPref("fontSize", Math.max(8, win.prefs.fontSize - 1)); } },
                { label: qsTr("Reset zoom"), hint: "Ctrl+0", action: function () { win.setPref("fontSize", 14); } }
            ] },
            { label: qsTr("Typing"), icon: "kb", items: [
                { label: qsTr("Auto-indent new lines"), check: win.prefs.autoIndent, action: function () { win.setPref("autoIndent", !win.prefs.autoIndent); } },
                { label: qsTr("Close brackets and quotes"), check: win.prefs.autoClose, action: function () { win.setPref("autoClose", !win.prefs.autoClose); } },
                { label: qsTr("Save files automatically"), check: win.prefs.autosave, action: function () { win.setPref("autosave", !win.prefs.autosave); win.say(win.prefs.autosave ? qsTr("Named files now save themselves 2 seconds after you stop typing.") : qsTr("Files save when you press Ctrl+S. Unsaved text is still kept safe.")); } },
                { separator: true },
                { label: qsTr("Indentation"), items: win.indentRows() }
            ] },
            { label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "Ctrl+?", action: function () { win.keysOpen = true; } }
        ];
        return rows;
    }

    // ══ IPC ═════════════════════════════════════════════════════════════════════════════════════
    // opened from the Start menu, the taskbar or a file (not only over IPC): read the saved state the first time
    Connections {
        target: Bus
        function onEditorOpenChanged() { if (Bus.editorOpen) win.firstOpen(); }
    }
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    // AppSlot: a tab with unsaved text (a changed file, or an untitled one with words in it) keeps the window built, whatever the pressure
    function slotUnsaved() { if (!workLane.idle || !keepLane.idle) return true; for (var i = 0; i < tabsModel.count; i++) { var p = stack.paneAt(i); if (p && (p.dirty || p.keptOld.length > 0 || (p.untitled && p.textLength() > 0))) return true; } return false; }
    IpcHandler {
        id: ipcH
        enabled: false
        target: "editor"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.editorOpen = true; win.firstOpen(); return "editor"; }
        function at(path: string): string { Bus.editorOpen = true; win.firstOpen(); win.openPath(path); return path; }
        function newdoc(): string { Bus.editorOpen = true; win.firstOpen(); win.newTab(""); return "new"; }
        function dismiss(): string { Bus.editorOpen = false; win.persistAll(); return "hidden"; }
        function type(text: string): string { if (!win.cur) return "no tab"; win.cur.insertAtCaret(text); return "typed"; }
        function key(name: string, mods: string): string {
            var map = { "N": Qt.Key_N, "O": Qt.Key_O, "S": Qt.Key_S, "W": Qt.Key_W, "F": Qt.Key_F, "H": Qt.Key_H, "G": Qt.Key_G, "T": Qt.Key_T,
                        "Tab": Qt.Key_Tab, "PageDown": Qt.Key_PageDown, "PageUp": Qt.Key_PageUp, "Plus": Qt.Key_Plus, "Minus": Qt.Key_Minus,
                        "0": Qt.Key_0, "Z": Qt.Key_Z, "F3": Qt.Key_F3, "F5": Qt.Key_F5, "Escape": Qt.Key_Escape, "P": Qt.Key_P };
            if (map[name] === undefined) return "unknown key";
            var m = (mods.indexOf("ctrl") >= 0 ? Qt.ControlModifier : 0) | (mods.indexOf("shift") >= 0 ? Qt.ShiftModifier : 0) | (mods.indexOf("alt") >= 0 ? Qt.AltModifier : 0);
            return win.onKey(map[name], m, "") ? "handled" : "not handled";
        }
        function find(q: string): string { win.openFind(false); findField.text = q; win.findQuery = q; win.runFind(true); return win.matchText; }
        function replaceall(q: string, r: string): string { win.openFind(true); findField.text = q; win.findQuery = q; replField.text = r; win.replaceText = r; win.runFind(false); win.replaceAll(); return win.cur ? win.cur.text().length + " chars" : "no tab"; }
        function gotoline(n: string): string { win.doGoto(n); return win.cur ? win.cur.lineCol() : "no tab"; }
        function setpref(k: string, v: string): string { var val = v === "true" ? true : v === "false" ? false : isNaN(Number(v)) ? v : Number(v); win.setPref(k, val); return JSON.stringify(win.prefs); }
        function save(): string { win.saveCur(false); return "saving"; }
        function tab(i: int): string { win.setTab(i); return String(win.tabIndex); }
        function closetab(i: int): string { win.closeTab(i, false); return String(tabsModel.count); }
        function state(): string {
            var c = win.cur;
            var tabs = [];
            for (var i = 0; i < tabsModel.count; i++) { var p = stack.paneAt(i); tabs.push({ title: tabsModel.get(i).title, path: tabsModel.get(i).path, dirty: p ? p.dirty : false, lang: p ? p.lang : "" }); }
            return JSON.stringify({ open: Bus.editorOpen, tabs: tabs, current: win.tabIndex, prefs: win.prefs, find: { on: win.findOn, matches: win.matches.length, at: win.matchAt },
                                    doc: c ? { title: c.title, path: c.path, dirty: c.dirty, lang: c.lang, enc: c.enc, eol: c.eol, bom: c.bom, lines: c.lineCount, pos: c.lineCol(),
                                               chars: c.textLength(), banner: c.shownBanner, ro: c.readOnly, preview: c.peek, rows: c.rowCount, hl: c.highlighting } : null,
                                    notice: win.notice, recent: win.recent.length, closed: win.closedTabs.length, sheet: ask.shown, keys: win.keysOpen });
        }
        function text(): string { return win.cur ? win.cur.text() : ""; }
        function menu(which: string): string {
            var rows = which === "edit" ? win.editRows(win.cur) : which === "lang" ? win.langRows() : which === "recent" ? win.recentRows() : win.moreRows();
            var out = [];
            for (var i = 0; i < rows.length; i++) if (rows[i].enabled !== false) out.push(rows[i].separator ? "|" : String(rows[i].label) + (rows[i].items ? " >" : ""));
            return out.join(" / ");
        }
        function answer(id: string): string { if (!ask.shown) return "no question"; ask.pick(id); return "answered " + id; }
    }

    // ══ VIEW ════════════════════════════════════════════════════════════════════════════════════
    component Tool: AppGhost {
        id: tool
        property string tip: ""
        property string keys: ""
        compact: true
        HoverHandler { id: toolHov }
        KitTip { mx: Theme.mx; hovered: toolHov.hovered; text: tool.tip; kbd: tool.keys }
    }
    // T-0218: a strip that opens over the text (find, go to line, a word about the file) stands in the Control Board's wine
    // line with its name set into it. Other looks: no line and no room taken, the strip as it was.
    component Bay: Item {
        id: bay
        property alias title: bayFrame.title
        property alias level: bayFrame.level
        property real foot: Theme.s5
        default property alias content: bayCol.data
        readonly property bool framed: bayFrame.on
        readonly property real side: bay.framed ? Theme.s5 : 0
        Layout.fillWidth: true
        implicitHeight: bayCol.implicitHeight + (bay.framed ? bayFrame.inset + Theme.s3 + bay.foot : 0)
        BoardFrame { id: bayFrame; anchors.fill: parent; pool: false }
        ColumnLayout {
            id: bayCol
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: bay.side; anchors.rightMargin: bay.side
            y: bay.framed ? bayFrame.inset + Theme.s3 : 0
            spacing: bay.framed ? Theme.s4 : Theme.s2
        }
    }
    // ── T-0218: what the start page tells, all of it from the list of recent files (their names, sizes and last change) ──
    // the kinds of file among them, the commonest first
    readonly property var recentKinds: {
        var n = ({}), i, k, out = [];
        for (i = 0; i < win.recent.length; i++) { k = win.kindOf(win.recent[i].path); n[k] = (n[k] || 0) + 1; }
        for (k in n) out.push({ name: k, n: n[k] });
        out.sort(function (a, b) { return b.n - a.n || a.name.localeCompare(b.name); });
        return out;
    }
    property real recentAt: 0                   // when the page was last looked at: "2 h ago" is told from here, no clock runs
    readonly property int daysShown: 14
    // how many of them were last changed on each of the last fourteen days, today at the end
    readonly property var recentDays: {
        var out = [], i, d, day0 = new Date(win.recentAt);
        day0.setHours(0, 0, 0, 0);
        for (i = 0; i < win.daysShown; i++) out.push(0);
        for (i = 0; i < win.recent.length; i++) {
            if (!win.recent[i].exists) continue;
            d = new Date(win.recent[i].mtime / 1000); d.setHours(0, 0, 0, 0);
            d = Math.round((day0.getTime() - d.getTime()) / 86400000);
            if (d >= 0 && d < win.daysShown) out[win.daysShown - 1 - d] += 1;
        }
        return out;
    }
    function kindOf(path) { return qsTr(Syn.info(Syn.langFor(String(path || ""), "")).label); }
    function agoOf(us) {
        var s = Math.max(0, (win.recentAt - us / 1000) / 1000);
        if (!us) return "—";
        if (s < 90) return qsTr("Just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.round(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.round(s / 3600));
        if (s < 86400 * 2) return qsTr("Yesterday");
        if (s < 86400 * 14) return qsTr("%1 days ago").arg(Math.floor(s / 86400));
        return Qt.formatDate(new Date(us / 1000), "d MMM yyyy");
    }
    // one figure and what it is
    component Fact: Column {
        id: fact
        property string label: ""
        property string value: ""
        property bool big: false
        spacing: Theme.s1
        AppCap { label: fact.label }
        Text { textFormat: Text.PlainText
            text: fact.value
            color: Theme.swaText
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: fact.big ? Theme.tDisplay : Theme.tTitle
            font.weight: Theme.swaHeroW(Font.DemiBold)
            renderType: Theme.textCrisp
        }
    }
    component StatusChip: Item {
        id: chip
        property string label: ""
        property string tip: ""
        signal tapped()
        implicitWidth: chipText.implicitWidth + Theme.s4 * 2
        implicitHeight: 24
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.swaTextValue
            opacity: chipHov.hovered ? Theme.aHover : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
        }
        Text { textFormat: Text.PlainText;
            id: chipText
            anchors.centerIn: parent
            text: chip.label
            color: chipHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp
        }
        HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: chip.tapped() }
        KitTip { mx: Theme.mx; hovered: chipHov.hovered; text: chip.tip; side: "above" }
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }
        onVisibleChanged: if (visible) win.firstOpen()
        Component.onCompleted: if (Bus.editorOpen) win.firstOpen()

        // ── toolbar ──
        AppBar {
            id: bar
            Layout.fillWidth: true
            Tool { icon: "plus"; mark: qsTr("New"); tip: qsTr("New tab"); keys: "Ctrl+N"; onTapped: win.newTab("") }
            Tool { icon: "folder"; mark: qsTr("Open"); tip: qsTr("Open files"); keys: "Ctrl+O"; onTapped: win.pickOpen() }
            Tool { id: recentBtn; icon: "clock"; tip: qsTr("Open recent"); onTapped: win.menuAt(recentBtn, qsTr("Recent files"), win.recentRows()) }
            Tool { icon: "disk"; mark: qsTr("Save"); on: !!win.cur && win.cur.dirty; tip: win.cur && !win.cur.path.length ? qsTr("Save as…") : qsTr("Save"); keys: "Ctrl+S"; onTapped: win.saveCur(false) }
            AppDiv { }
            Tool { mark: qsTr("Undo"); tip: qsTr("Undo the last change"); keys: "Ctrl+Z"; onTapped: if (win.cur) win.cur.undo() }
            Tool { mark: qsTr("Redo"); tip: qsTr("Redo"); keys: "Ctrl+Shift+Z"; onTapped: if (win.cur) win.cur.redo() }
            AppDiv { }
            Tool { icon: "search"; on: win.findOn && !win.replaceOn; tip: qsTr("Find"); keys: "Ctrl+F"; onTapped: { if (win.findOn && !win.replaceOn) win.closeFind(); else win.openFind(false); } }
            Tool { icon: "refresh"; mark: bar.width > 980 ? qsTr("Replace") : ""; on: win.replaceOn; tip: qsTr("Find and replace"); keys: "Ctrl+H"; onTapped: { if (win.replaceOn) win.closeFind(); else win.openFind(true); } }
            Tool { icon: "down"; mark: bar.width > 1060 ? qsTr("Go to") : ""; on: win.gotoOn; tip: qsTr("Go to line"); keys: "Ctrl+G"; onTapped: { if (win.gotoOn) win.gotoOn = false; else win.openGoto(); } }
            trailing: [
                Tool { icon: "list"; on: win.prefs.wrap; tip: win.prefs.wrap ? qsTr("Word wrap is on") : qsTr("Word wrap is off"); keys: "Alt+Z"; onTapped: win.setPref("wrap", !win.prefs.wrap) },
                Tool { visible: !!win.cur && win.cur.lang === "md"; icon: "eye"; mark: qsTr("Preview"); on: win.prefs.preview; tip: qsTr("Show the Markdown as it will look"); onTapped: win.setPref("preview", !win.prefs.preview) },
                Tool { icon: "printer"; tip: qsTr("Print"); keys: "Ctrl+P"; onTapped: win.printCur() },
                Tool { id: moreBtn; icon: "more"; tip: qsTr("More"); onTapped: win.menuAt(moreBtn, qsTr("Text Editor"), win.moreRows()) }
            ]
        }

        // ── the tab strip ──
        Item {
            id: strip
            visible: tabsModel.count > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            Flickable {
                id: tabFlick
                anchors.fill: parent
                anchors.rightMargin: 36
                contentWidth: tabRow.width
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; onWheel: function (ev) { tabFlick.contentX = Math.max(0, Math.min(tabFlick.contentWidth - tabFlick.width, tabFlick.contentX - ev.angleDelta.y - ev.angleDelta.x)); } }
                Row {
                    id: tabRow
                    spacing: Theme.s1
                    height: parent.height
                    Repeater {
                        id: tabRep
                        model: tabsModel
                        delegate: Item {
                            id: tabItem
                            required property int index
                            required property string title
                            required property string path
                            required property bool dirty
                            required property bool ro
                            readonly property bool current: tabItem.index === win.tabIndex
                            width: Math.min(240, Math.max(120, tabLabel.implicitWidth + 58))
                            height: tabRow.height
                            onCurrentChanged: if (current) Qt.callLater(function () {
                                var x0 = tabItem.x, x1 = tabItem.x + tabItem.width;
                                if (x0 < tabFlick.contentX) tabFlick.contentX = x0;
                                else if (x1 > tabFlick.contentX + tabFlick.width) tabFlick.contentX = x1 - tabFlick.width;
                            })
                            Rectangle { property color swaInk: tabItem.current ? Theme.swaElevated : Theme.swaTextValue; SwaPool {}
                                anchors.fill: parent
                                anchors.bottomMargin: -Theme.r1
                                radius: Theme.r1
                                color: Theme.mxBleed ? "transparent" : tabItem.current ? Theme.swaElevated : Theme.swaTextValue
                                opacity: tabItem.current ? 0.92 : (tabHov.hovered ? Theme.aHover : 0)
                                border.width: tabItem.current ? Theme.hair : 0
                                border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
                            }
                            Rectangle {     // the lit top edge of the tab in front
                                visible: tabItem.current
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.leftMargin: Theme.s2; anchors.rightMargin: Theme.s2
                                height: 2
                                radius: 1
                                color: Theme.swaAccInk
                            }
                            // T-0147: the file's own sheet from the icon set, in its own colour (a locked file keeps the lock)
                            readonly property string art: tabItem.ro ? "" : win.artFor(tabItem.path.length ? tabItem.path : tabItem.title)
                            readonly property bool arted: tabItem.art !== "" && LookIcons.own(tabItem.art) !== ""
                            NyxIcon {
                                id: tabGlyph
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.s3
                                anchors.verticalCenter: parent.verticalCenter
                                name: tabItem.ro ? "lock" : "note"
                                size: 14
                                opacity: tabItem.arted ? 0 : 1
                                color: tabItem.current ? Theme.swaAccInk : Theme.swaTextSoft
                            }
                            OwnKit.Mark {
                                visible: tabItem.arted
                                anchors.centerIn: tabGlyph
                                size: 18
                                icon: tabItem.arted ? tabItem.art : ""
                                glow: tabItem.current ? 0.30 : 0.12
                                reach: 2.2
                            }
                            Text { textFormat: Text.PlainText;
                                id: tabLabel
                                anchors.left: tabGlyph.right
                                anchors.leftMargin: Theme.s2
                                anchors.right: tabEnd.left
                                anchors.rightMargin: Theme.s1
                                anchors.verticalCenter: parent.verticalCenter
                                text: tabItem.title
                                elide: Text.ElideMiddle
                                color: tabItem.current ? Theme.swaTextValue : Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.weight: tabItem.current ? Font.DemiBold : Font.Normal
                                renderType: Theme.textCrisp
                            }
                            Item {
                                id: tabEnd
                                width: 22; height: 22
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s2
                                anchors.verticalCenter: parent.verticalCenter
                                // unsaved: a copper dot that turns into the close button under the pointer
                                Rectangle {
                                    visible: tabItem.dirty && !tabHov.hovered
                                    anchors.centerIn: parent
                                    width: 8; height: 8; radius: 4
                                    color: Theme.swaWeave
                                }
                                Rectangle {
                                    visible: tabHov.hovered || (tabItem.current && !tabItem.dirty)
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: Theme.swaTextValue
                                    opacity: xHov.hovered ? Theme.aHover * 2 : 0
                                }
                                NyxIcon {
                                    visible: tabHov.hovered || (tabItem.current && !tabItem.dirty)
                                    anchors.centerIn: parent
                                    name: "x"; size: 12
                                    color: xHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                                }
                                HoverHandler { id: xHov }
                                TapHandler { onTapped: win.closeTab(tabItem.index, false) }
                                KitTip { mx: Theme.mx; hovered: xHov.hovered; text: qsTr("Close tab"); kbd: "Ctrl+W" }
                            }
                            HoverHandler { id: tabHov }
                            KitTip { mx: Theme.mx; hovered: tabHov.hovered && !xHov.hovered; text: tabItem.path.length ? win.homeRel(tabItem.path) : qsTr("Not saved to a file yet") }
                            TapHandler { acceptedButtons: Qt.LeftButton; onTapped: win.setTab(tabItem.index) }
                            TapHandler { acceptedButtons: Qt.MiddleButton; onTapped: win.closeTab(tabItem.index, false) }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: function (ep) {
                                    var i = tabItem.index, p = tabItem.path;
                                    win.setTab(i);
                                    var g = tabItem.mapToItem(null, ep.position.x, ep.position.y);
                                    Menu.openAtPointer([
                                        { label: qsTr("Close"), icon: "x", hint: "Ctrl+W", action: function () { win.closeTab(i, false); } },
                                        { label: qsTr("Close other tabs"), icon: "x", enabled: tabsModel.count > 1, action: function () { win.closeOthers(i); } },
                                        { label: qsTr("Close tabs to the right"), icon: "x", enabled: i < tabsModel.count - 1, action: function () { win.closeRight(i); } },
                                        { separator: true },
                                        { label: qsTr("Move left"), icon: "prev", hint: "Ctrl+Shift+PgUp", enabled: i > 0, action: function () { win.moveTab(i, -1); } },
                                        { label: qsTr("Move right"), icon: "next", hint: "Ctrl+Shift+PgDn", enabled: i < tabsModel.count - 1, action: function () { win.moveTab(i, 1); } },
                                        { separator: true },
                                        { label: qsTr("Copy file path"), icon: "clip", enabled: p.length > 0, action: function () { win.copyText(p); win.say(qsTr("Path copied")); } },
                                        { label: qsTr("Show in Files"), icon: "folder", enabled: p.length > 0, action: function () { win.showInFiles(p); } }
                                    ], null, tabItem.title, win.x + g.x, win.y + g.y);
                                }
                            }
                        }
                    }
                }
            }
            Tool {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                icon: "plus"
                tip: qsTr("New tab")
                keys: "Ctrl+T"
                onTapped: win.newTab("")
            }
        }

        // ── find / replace / go to ──
        Bay {
            visible: win.findOn && !!win.cur
            title: win.replaceOn ? qsTr("Find and replace") : qsTr("Find")
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                SetField {
                    id: findField
                    Layout.fillWidth: true
                    placeholder: qsTr("Find")
                    invalid: win.findError.length > 0
                    onEdited: function (t) { win.findQuery = t; findLive.restart(); }
                    onAccepted: win.findNext(1, false)
                    Keys.onPressed: function (ev) {
                        if (ev.key === Qt.Key_Escape) { win.closeFind(); ev.accepted = true; }
                        else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ShiftModifier)) { win.findNext(-1, false); ev.accepted = true; }
                        else ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text) && ev.key !== Qt.Key_Escape;
                    }
                }
                Text { textFormat: Text.PlainText;
                    Layout.preferredWidth: 96
                    horizontalAlignment: Text.AlignHCenter
                    text: win.matchText
                    color: win.findQuery.length && (!win.matches.length || win.findError.length) ? Theme.swaWarnMi : Theme.swaTextSoft
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tLabel
                    renderType: Theme.textCrisp
                    elide: Text.ElideRight
                }
                Tool { mark: "Aa"; on: win.findCase; tip: qsTr("Match case"); onTapped: { win.findCase = !win.findCase; win.runFind(false); } }
                Tool { mark: qsTr("Word"); on: win.findWord; tip: qsTr("Whole words only"); onTapped: { win.findWord = !win.findWord; win.runFind(false); } }
                Tool { mark: ".*"; on: win.findRegex; tip: qsTr("Regular expression"); onTapped: { win.findRegex = !win.findRegex; win.runFind(false); } }
                Tool { icon: "up"; tip: qsTr("Previous match"); keys: "Shift+F3"; onTapped: win.findNext(-1, false) }
                Tool { icon: "down"; tip: qsTr("Next match"); keys: "F3"; onTapped: win.findNext(1, false) }
                Tool { icon: "x"; tip: qsTr("Close"); keys: "Esc"; onTapped: win.closeFind() }
            }
            RowLayout {
                visible: win.replaceOn
                Layout.fillWidth: true
                spacing: Theme.s2
                SetField {
                    id: replField
                    Layout.fillWidth: true
                    placeholder: win.findRegex ? qsTr("Replace with ($1 = first group)") : qsTr("Replace with")
                    onEdited: function (t) { win.replaceText = t; }
                    onAccepted: win.replaceOne()
                    Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Escape) { win.closeFind(); ev.accepted = true; } else ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text) && ev.key !== Qt.Key_Escape; }
                }
                Tool { mark: qsTr("Replace"); tip: qsTr("Replace this match and go to the next"); keys: "Enter"; onTapped: win.replaceOne() }
                Tool { mark: qsTr("Replace all"); tip: qsTr("Replace every match (one Ctrl+Z puts them back)"); onTapped: win.replaceAll() }
            }
            Timer { id: findLive; interval: 160; onTriggered: win.runFind(true) }
        }
        Bay {
            visible: win.gotoOn && !!win.cur
            title: qsTr("Go to line")
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            Text { textFormat: Text.PlainText;
                visible: !Theme.mxBleed          // the frame prints it in its line
                text: qsTr("Go to line")
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            SetField {
                id: gotoField
                numeric: true
                Layout.preferredWidth: 160
                placeholder: win.cur ? qsTr("1 – %1, or line:col").arg(win.cur.lineCount) : ""
                onAccepted: win.doGoto(gotoField.text)
                Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Escape) { win.gotoOn = false; if (win.cur) win.cur.takeFocus(); ev.accepted = true; } }
            }
            Tool { mark: qsTr("Go"); onTapped: win.doGoto(gotoField.text) }
            Item { Layout.fillWidth: true }
            Tool { icon: "x"; tip: qsTr("Close"); keys: "Esc"; onTapped: { win.gotoOn = false; if (win.cur) win.cur.takeFocus(); } }
        }
        }

        // ── the stage: one pane per tab (each keeps its own undo history) ──
        Item {
            id: stack
            Layout.fillWidth: true
            Layout.fillHeight: true
            function paneAt(i) { return paneRep.itemAt(i); }
            Repeater {
                id: paneRep
                model: tabsModel
                delegate: DocPane {
                    required property int index
                    paneIndex: index
                    anchors.fill: parent
                    visible: index === win.tabIndex
                }
            }
            // the start page: no file open
            // T-0147: the desk. One sheet of glass: what the editor is for in one line, the two ways in, and the files
            // you had open last lying on it as sheets, each the picture of its kind in its own colour (a Python script
            // is green here as it is in Files). A file that is gone says so and is not drawn as if it were there.
            Item {
                id: desk
                anchors.fill: parent
                visible: tabsModel.count === 0
                // T-0218: with files to tell about and the room for it, the page is a stage of four cards; else the one list
                readonly property bool roomy: Theme.mxBleed && win.recent.length > 0 && desk.width >= 860 && desk.height >= 470
                property int fits: 0          // how many sheets the stage has room for (told by the stage)
                readonly property var sheets: win.recent.slice(0, desk.roomy ? desk.fits : deskFlow.perRow * (desk.height >= 600 ? 2 : 1))
                readonly property var last: { for (var i = 0; i < win.recent.length; i++) if (win.recent[i].exists) return win.recent[i]; return win.recent.length ? win.recent[0] : ({}); }
                function look() { if (desk.visible) win.recentAt = Date.now(); }
                onVisibleChanged: desk.look()
                Component.onCompleted: desk.look()
                Connections { target: win; function onRecentChanged() { desk.look(); } function onOpenChanged() { desk.look(); } }
                readonly property bool tight: desk.height < 400
                Item {
                    id: deskPlate
                    anchors.centerIn: parent
                    width: desk.roomy ? Math.min(1240, parent.width) : Math.min(880, parent.width - Theme.s6 * 2)
                    objectName: "deskPlate"
                    height: desk.roomy ? parent.height : Math.max(0, Math.min(parent.height - Theme.s4 * 2, deskCol.implicitHeight + 2 * (desk.tight ? Theme.s4 : Theme.s7)))
                    HoverHandler { id: deskHov }
                    OwnKit.Plate { visible: !Theme.mxBleed; anchors.fill: parent; radius: Theme.r3; lit: deskHov.hovered }
                    // In a short window (640x420, or large text) the desk is taller than the room it has: it then
                    // scrolls inside its plate, so nothing is ever drawn over the toolbar or the status line.
                    Flickable {
                        id: deskFlick
                        objectName: "deskFlick"
                        anchors.fill: parent
                        anchors.topMargin: desk.tight || desk.roomy ? Theme.s4 : Theme.s7; anchors.bottomMargin: anchors.topMargin
                        clip: true
                        contentWidth: width
                        contentHeight: deskCol.implicitHeight
                        interactive: contentHeight > height + 0.5
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: Flickable.VerticalFlick
                    // T-0218: the recent files stand in the Board's frame, on the window's one glass
                    BoardFrame {
                        visible: !desk.roomy
                        x: deskCol.x; width: deskCol.width
                        y: deskCol.y + deskHead.y
                        height: Math.max(0, deskCol.implicitHeight - deskHead.y)
                        title: qsTr("Recent files")
                        note: deskMore.text
                        lit: deskHov.hovered
                    }
                    ColumnLayout {
                        id: deskCol
                        objectName: "deskCol"
                        x: desk.roomy ? 0 : Theme.s7
                        width: deskFlick.width - 2 * x
                        y: Math.max(0, Math.round((deskFlick.height - implicitHeight) / 2))
                        spacing: Theme.s4
                        RowLayout {
                            id: deskIntro
                            Layout.fillWidth: true
                            spacing: Theme.s6
                            OwnKit.Mark { Layout.alignment: Qt.AlignVCenter; size: desk.tight ? 44 : 64; icon: "nyxus-editor"; glyph: "note"; glow: 0.34; reach: 2.6 }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Text { textFormat: Text.PlainText;
                                    Layout.fillWidth: true
                                    text: win.sessionLoaded ? qsTr("Nothing open") : qsTr("Getting your files back…")
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.weight: Font.Light
                                    font.pixelSize: Theme.typePx(26)
                                    renderType: Theme.textCrisp
                                }
                                Text { textFormat: Text.PlainText;
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    text: win.backupFailed ? qsTr("Start a new file, open one, or drop files here. The last crash copy failed, so new unsaved text may not be kept safe.")
                                                           : qsTr("Start a new file, open one, or drop files here. Unsaved text is kept safe even when you close the window.")
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp
                                }
                            }
                            RowLayout {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Theme.s3
                                SetButton { text: qsTr("New file"); primary: true; onClicked: win.newTab("") }
                                SetButton { text: qsTr("Open…"); onClicked: win.pickOpen() }
                            }
                        }
                        Rectangle { visible: !Theme.mxBleed; Layout.fillWidth: true; Layout.preferredHeight: Theme.hair; color: Theme.swaSeam(Theme.aRule) }
                        Item { visible: Theme.mxBleed && !desk.roomy; Layout.preferredHeight: desk.tight ? 0 : Theme.s4 }
                        RowLayout {
                            id: deskHead
                            visible: !desk.roomy
                            Layout.fillWidth: true
                            opacity: Theme.mxBleed ? 0 : 1          // the frame prints both; these keep the place and stay for a screen reader
                            AppCap { label: qsTr("Recent files") }
                            Item { Layout.fillWidth: true }
                            Text { textFormat: Text.PlainText
                                id: deskMore
                                visible: win.recent.length > desk.sheets.length
                                text: visible ? qsTr("%1 more in Open recent").arg(win.recent.length - desk.sheets.length) : ""
                                color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp
                            }
                        }
                        Flow {
                            id: deskFlow
                            readonly property int perRow: Math.max(1, Math.floor((deskPlate.width - 2 * Theme.s7 - 2 * deskFlow.side + Theme.s2) / (124 + Theme.s2)))
                            readonly property real side: Theme.mxBleed ? Theme.s5 : 0
                            visible: win.recent.length > 0 && !desk.roomy
                            Layout.fillWidth: true
                            Layout.leftMargin: deskFlow.side; Layout.rightMargin: deskFlow.side; Layout.bottomMargin: deskFlow.side
                            spacing: Theme.s2
                            Repeater {
                                model: desk.roomy ? [] : desk.sheets
                                delegate: Sheet { required property var modelData; file: modelData }
                            }
                        }
                        // ── T-0218 THE STAGE: the file you had last, when the files were last changed, the files, their kinds ──
                        // It is built the first time it can be seen, and only then.
                        Loader {
                            id: stageBox
                            property bool seen: false
                            readonly property bool wanted: desk.roomy && desk.visible && win.open
                            onWantedChanged: if (stageBox.wanted) stageBox.seen = true
                            Component.onCompleted: if (stageBox.wanted) stageBox.seen = true
                            active: desk.roomy && stageBox.seen
                            visible: desk.roomy
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s4
                            Layout.preferredHeight: Math.max(0, deskFlick.height - deskIntro.height - deskCol.spacing - Theme.s4)
                            sourceComponent: GridLayout {
                                id: stage
                                columns: 2
                                columnSpacing: Theme.s6
                                rowSpacing: Theme.s5
                                readonly property real sideW: Math.round(Math.max(270, stage.width * 0.3))
                                // the files get two rows of sheets before the cards over them grow
                                readonly property real tileH: 116
                                readonly property real twoRows: filesFrame.inset + Theme.s2 + Theme.s3 + 2 * stage.tileH + Theme.s2
                                readonly property real topH: Math.max(164, Math.min(230, Math.round(stageBox.height * 0.4), stageBox.height - stage.rowSpacing - stage.twoRows))
                                // the last file: the page's one large thing, and a way straight back into it
                                Item {
                                    id: lastCard
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: stage.topH
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: qsTr("Last file") + ", " + String(desk.last.name || "")
                                    Accessible.focusable: true
                                    Accessible.onPressAction: win.recentOpen(desk.last)
                                    Keys.onPressed: function (e) {
                                        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { win.recentOpen(desk.last); e.accepted = true; }
                                        else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) { win.recentMenu(desk.last); e.accepted = true; }
                                    }
                                    HoverHandler { id: lastHov; cursorShape: Qt.PointingHandCursor }
                                    TapHandler { onTapped: win.recentOpen(desk.last) }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.recentMenu(desk.last) }
                                    BoardFrame { id: lastFrame; anchors.fill: parent; title: qsTr("Last file"); note: win.homeRel(desk.last.dir); lit: lastHov.hovered || lastCard.activeFocus }
                                    FocusRing { anchors.fill: parent; radius: Theme.rPlate; active: lastCard.activeFocus }
                                    OwnKit.Mark {
                                        id: lastMark
                                        x: Theme.s7
                                        anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: Math.round(lastFrame.inset / 2)
                                        size: 92
                                        icon: desk.last.exists ? win.artFor(desk.last.path) : ""
                                        glyph: desk.last.exists ? "note" : "warn"
                                        glow: 0
                                    }
                                    Column {
                                        anchors.left: lastMark.right; anchors.leftMargin: Theme.s7
                                        anchors.right: parent.right; anchors.rightMargin: Theme.s6
                                        anchors.verticalCenter: lastMark.verticalCenter
                                        spacing: Theme.s5
                                        Text { textFormat: Text.PlainText
                                            width: parent.width
                                            text: String(desk.last.name || "")
                                            elide: Text.ElideMiddle
                                            color: Theme.swaText
                                            font.family: Theme.fUi; font.weight: Font.Light
                                            font.pixelSize: Theme.typePx(38)
                                            renderType: Theme.textCrisp
                                        }
                                        Row {
                                            spacing: Theme.s7 * 2
                                            Fact { label: qsTr("Changed"); value: desk.last.exists ? win.agoOf(desk.last.mtime) : qsTr("No longer there") }
                                            Fact { visible: !!desk.last.exists; label: qsTr("Size"); value: desk.last.exists ? Qt.locale().formattedDataSize(desk.last.size || 0) : "" }
                                            Fact { label: qsTr("Kind"); value: win.kindOf(desk.last.path) }
                                        }
                                    }
                                }
                                // when they were last changed: a column for each day, today at the end
                                Item {
                                    id: daysCard
                                    Layout.preferredWidth: stage.sideW; Layout.maximumWidth: stage.sideW
                                    Layout.preferredHeight: stage.topH
                                    readonly property int most: Math.max.apply(null, [1].concat(win.recentDays))
                                    readonly property int sum: win.recentDays.reduce(function (a, b) { return a + b; }, 0)
                                    HoverHandler { id: daysHov }
                                    BoardFrame { id: daysFrame; anchors.fill: parent; title: qsTr("Last 14 days"); lit: daysHov.hovered }
                                    Accessible.role: Accessible.Graphic
                                    Accessible.name: qsTr("Last 14 days") + ", " + qsTr("Changed") + ": " + daysCard.sum
                                    Row {
                                        id: daysSum
                                        x: Theme.s6; y: daysFrame.inset + Theme.s2
                                        spacing: Theme.s4
                                        Text { textFormat: Text.PlainText; id: daysNum
                                            text: String(daysCard.sum)
                                            color: Theme.swaText
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tDisplay; font.weight: Theme.swaHeroW(Font.DemiBold)
                                            renderType: Theme.textCrisp
                                        }
                                        Text { textFormat: Text.PlainText
                                            anchors.baseline: daysNum.baseline
                                            text: daysCard.sum === 1 ? qsTr("file changed") : qsTr("files changed")
                                            color: Theme.swaTextSoft
                                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                            renderType: Theme.textCrisp
                                        }
                                    }
                                    Row {
                                        id: daysRow
                                        x: Theme.s6
                                        width: parent.width - 2 * Theme.s6
                                        anchors.top: daysSum.bottom; anchors.topMargin: Theme.s4
                                        anchors.bottom: daysFoot.top; anchors.bottomMargin: Theme.s2
                                        spacing: Theme.s2
                                        Repeater {
                                            model: win.recentDays
                                            delegate: Item {
                                                id: dayCol
                                                required property int modelData
                                                width: (daysRow.width - (win.daysShown - 1) * daysRow.spacing) / win.daysShown
                                                height: daysRow.height
                                                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                                                Rectangle {
                                                    visible: dayCol.modelData > 0
                                                    anchors.bottom: parent.bottom
                                                    width: parent.width
                                                    height: Math.max(4, Math.round(parent.height * dayCol.modelData / daysCard.most))
                                                    topLeftRadius: 2; topRightRadius: 2
                                                    gradient: Gradient { GradientStop { position: 0; color: Theme.meterCopper } GradientStop { position: 1; color: Theme.meterWine } }
                                                }
                                            }
                                        }
                                    }
                                    Text { textFormat: Text.PlainText
                                        id: daysFoot
                                        anchors.right: parent.right; anchors.rightMargin: Theme.s6
                                        anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s4
                                        text: qsTr("Today")
                                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                                    }
                                    Text { textFormat: Text.PlainText
                                        x: Theme.s6
                                        anchors.top: daysFoot.top
                                        text: Qt.formatDate(new Date(win.recentAt - (win.daysShown - 1) * 86400000), "d MMM")
                                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                                    }
                                }
                                // the files themselves
                                Item {
                                    id: filesCard
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    HoverHandler { id: filesHov }
                                    BoardFrame {
                                        id: filesFrame
                                        anchors.fill: parent
                                        title: qsTr("Recent files")
                                        note: win.recent.length > desk.sheets.length ? qsTr("%1 more in Open recent").arg(win.recent.length - desk.sheets.length) : ""
                                        lit: filesHov.hovered
                                    }
                                    Grid {
                                        id: stageFlow
                                        readonly property int cols: Math.max(1, Math.floor((stageFlow.width + Theme.s2) / (124 + Theme.s2)))
                                        readonly property int fits: stageFlow.cols * Math.max(1, Math.floor((stageFlow.height + Theme.s2) / (stage.tileH + Theme.s2)))
                                        onFitsChanged: desk.fits = stageFlow.fits
                                        Component.onCompleted: desk.fits = stageFlow.fits
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                                        anchors.topMargin: filesFrame.inset + Theme.s2; anchors.bottomMargin: Theme.s3
                                        clip: true
                                        columns: stageFlow.cols
                                        columnSpacing: stageFlow.cols > 1 ? Math.floor((stageFlow.width - stageFlow.cols * 124) / (stageFlow.cols - 1)) : 0
                                        rowSpacing: Theme.s2
                                        Repeater {
                                            model: desk.sheets
                                            delegate: Sheet { required property var modelData; file: modelData; height: stage.tileH }
                                        }
                                    }
                                }
                                // what kinds of file they are, each against the whole list
                                Item {
                                    id: kindsCard
                                    Layout.preferredWidth: stage.sideW; Layout.maximumWidth: stage.sideW
                                    Layout.fillHeight: true
                                    HoverHandler { id: kindsHov }
                                    BoardFrame { id: kindsFrame; anchors.fill: parent; title: qsTr("Kinds"); note: String(win.recentKinds.length); lit: kindsHov.hovered }
                                    Column {
                                        id: kindsCol
                                        readonly property real rowH: Theme.lhLabel + Theme.s3 + Theme.s6
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s6; anchors.rightMargin: Theme.s6
                                        anchors.topMargin: kindsFrame.inset + Theme.s4; anchors.bottomMargin: Theme.s2
                                        Repeater {
                                            model: win.recentKinds.slice(0, Math.max(1, Math.floor(kindsCol.height / kindsCol.rowH)))
                                            delegate: Item {
                                                id: kindRow
                                                required property var modelData
                                                width: kindsCol.width
                                                height: kindsCol.rowH
                                                Text { textFormat: Text.PlainText
                                                    anchors.left: parent.left; anchors.right: kindN.left; anchors.rightMargin: Theme.s4
                                                    height: Theme.lhLabel
                                                    text: kindRow.modelData.name
                                                    elide: Text.ElideRight
                                                    color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                                                }
                                                Text { textFormat: Text.PlainText
                                                    id: kindN
                                                    anchors.right: parent.right
                                                    height: Theme.lhLabel
                                                    text: String(kindRow.modelData.n)
                                                    color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                                                }
                                                MbBar { y: Theme.lhLabel + Theme.s3; width: parent.width; height: 3; trackH: 3; meter: true; value: win.recent.length ? kindRow.modelData.n / win.recent.length : 0 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        EmptyArt { visible: Theme.mxBleed && win.sessionLoaded && win.recent.length === 0 && !desk.tight; Layout.alignment: Qt.AlignHCenter; Layout.topMargin: Theme.s4; name: "note" }
                        Text { textFormat: Text.PlainText
                            visible: win.recent.length === 0
                            Layout.fillWidth: true
                            horizontalAlignment: Theme.mxBleed ? Text.AlignHCenter : Text.AlignLeft
                            Layout.leftMargin: deskFlow.side; Layout.rightMargin: deskFlow.side
                            Layout.topMargin: Theme.s2; Layout.bottomMargin: Theme.mxBleed ? Theme.s7 : Theme.s4
                            text: !win.sessionLoaded ? "" : win.recentFailed ? qsTr("The list of recent files could not be read.")
                                                            : qsTr("Nothing opened yet. The files you open will lie here, ready to pick up again.")
                            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp
                            wrapMode: Text.WordWrap
                        }
                    }
                    }
                    ScrollRail { flick: deskFlick; anchors.right: parent.right; anchors.top: deskFlick.top; anchors.bottom: deskFlick.bottom }
                }
            }
            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]
                onDropped: function (drop) {
                    var n = 0;
                    for (var i = 0; i < drop.urls.length; i++) { var u = String(drop.urls[i]); if (u.indexOf("file://") === 0) { win.openPath(decodeURIComponent(u.substring(7))); n++; } }
                    if (n) drop.accept();
                }
            }
        }

        // ── the status bar ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            spacing: Theme.s1
            Text { id: statusT; textFormat: Text.PlainText;
                Layout.fillWidth: true
                text: win.notice.length ? win.notice
                    : win.cur && win.cur.notKept ? qsTr("Your text could NOT be kept safe.")
                    : win.cur ? (win.cur.path.length ? win.homeRel(win.cur.path)
                                 : win.backupFailed && !win.cur.unsaved ? win.cur.title      // nothing typed yet, and copies fail: no promise
                                 : win.cur.copyPending ? qsTr("Not saved yet — keeping a copy…")
                                 : qsTr("Not saved yet — unsaved text is kept safe"))
                    : win.recentFailed ? qsTr("The list of recent files could not be read.")
                    : qsTr("%1 recent files").arg(win.recent.length)
                color: win.notice.length ? Theme.swaTextValue : Theme.swaTextLabel
                elide: Text.ElideMiddle
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            StatusChip { visible: !!win.cur; label: win.cur ? win.cur.posText : ""; tip: qsTr("Go to line"); onTapped: win.openGoto() }
            StatusChip { visible: !!win.cur; label: win.cur ? win.cur.countText : ""; tip: qsTr("Words and characters") }
            StatusChip { id: langChip; visible: !!win.cur; label: win.cur ? qsTr(Syn.info(win.cur.lang).label) : ""; tip: qsTr("Language (colours and comments)"); onTapped: win.menuAt(langChip, qsTr("Language"), win.langRows()) }
            StatusChip { id: indChip; visible: !!win.cur; label: win.prefs.spaces ? qsTr("Spaces: %1").arg(win.prefs.tabWidth) : qsTr("Tab: %1").arg(win.prefs.tabWidth); tip: qsTr("Indentation"); onTapped: win.menuAt(indChip, qsTr("Indentation"), win.indentRows()) }
            StatusChip { id: encChip; visible: !!win.cur; label: win.cur ? (win.cur.enc === "latin-1" ? "Latin-1" : win.cur.enc.toUpperCase() + (win.cur.bom && win.cur.enc === "utf-8" ? " BOM" : "")) : ""; tip: qsTr("Encoding"); onTapped: win.menuAt(encChip, qsTr("Encoding"), win.encRows()) }
            StatusChip { id: eolChip; visible: !!win.cur; label: win.cur ? win.cur.eol.toUpperCase() : ""; tip: qsTr("Line endings"); onTapped: win.menuAt(eolChip, qsTr("Line endings"), win.eolRows()) }
            StatusChip { label: win.zoomPct + "%"; tip: qsTr("Zoom — click to reset"); onTapped: win.setPref("fontSize", 14) }
        }
    }

    // ══ ONE DOCUMENT ════════════════════════════════════════════════════════════════════════════
    component DocPane: Item {
        id: pane
        property int paneIndex: -1
        property string tid: ""
        property string title: ""
        property string path: ""
        property bool untitled: false
        property string enc: "utf-8"
        property bool bom: false
        property string eol: "lf"
        property real mtime: 0
        property bool writable: true
        property string lang: "plain"
        property bool langPinned: false
        property var savedText: ""            // null = unknown (restored dirty buffer): dirty until saved
        property bool dirty: false
        property bool large: false
        property bool peek: false            // only the first part of a long file is here, to read: nothing may save or print that as the file
        property bool wantAll: false         // the person asked for all of it: stays so for this tab
        property int peekMb: 0
        property string banner: ""           // changed | gone | unread | unkept | canread | recovered | error | savefail | readonly | latin | mixed | large
        readonly property bool bannerWarn: pane.banner === "changed" || pane.banner === "gone" || pane.banner === "unread" || pane.banner === "unkept" || pane.banner === "canread" || pane.banner === "error" || pane.banner === "savefail"
        readonly property string shownBanner: pane.peek && !pane.bannerWarn ? "peek" : pane.banner
        property bool loading: false
        // ── T-0247: what the shown text stands for, and what this tab still answers for ──
        property string stands: "new"        // file (read; the text descends from it) | kept (kept text read back) | typed (only what was typed since a failed read) | new (fresh Untitled)
        property bool fileSeen: false        // this tab has truly read this path's content (mtime known): a plain save keys on this, never on a banner (R3)
        property string keptOld: ""          // an older kept copy (buffers/<keptOld>.txt) this tab still answers for: it leaves buffers/ only by rule C (R1)
        property bool orphanKept: false      // this tab offers an orphaned kept copy back: declining records it, nothing lets the copy go
        readonly property bool unread: pane.path.length > 0 && !pane.fileSeen       // no text here stands for the file, and nothing is saved over it
        readonly property bool unrestored: pane.keptOld.length > 0 && pane.stands !== "kept"   // the old kept copy was not read back (yet)
        property string bannerErr: ""        // the helper's own sentence about what went wrong (unread | unkept | error | savefail)
        property bool waiting: false         // its text is on its way (a restored tab): until it is here nothing can be typed, saved or copied, and the row stays as it was
        property var waitRow: null           // … that row
        property int edits: 0                // counts every change made here: an answer that took a while can tell whether something was typed meanwhile
        property int copiedEdit: -1          // the `edits` count whose crash copy has truly landed on disk (PRP-0503)
        property bool backed: false          // buffers/<tid>.txt holds a copy
        property bool copyFailed: false      // the last crash copy of THIS tab failed: tried again below until one lands
        readonly property bool unsaved: pane.dirty || (pane.untitled && edit.length > 0)
        readonly property bool notKept: pane.copyFailed && pane.unsaved
        readonly property bool copyPending: pane.unsaved && pane.copiedEdit !== pane.edits
        property bool saving: false          // a save of this tab is in flight: never queue a second with the old mtime (PRP-0504)
        property var pendingSave: null       // { p, isNew, absent, cbs } coalesced while a save is in flight
        property real diskMtime: 0           // the version of the file on the disk that the "changed" banner speaks of
        readonly property bool readOnly: pane.waiting || pane.peek || (!pane.writable && pane.path.length > 0)
        readonly property bool highlighting: pane.lang !== "plain" && !pane.large
        // Where the lines start, in two halves that meet at the last change: `above` has the ones down to it, counted from the
        // top; `below` the ones after it, counted from the END of the text, the last line first. So typing moves no number, a new
        // line is one push, and only going somewhere else in the file costs a step per line passed. (Changed in place, read
        // through startOf / lineOf; lineCount and rows are what the view is bound to.)
        property var above: [0]
        property var below: []
        property int textLen: 0              // the length of the text those numbers belong to
        property int lineCount: 1
        property var states: [""]            // the scanner state at the start of each line, known up to statesTo (what is behind that is old)
        property int statesTo: 0
        property int statesWere: 0           // after a change: known up to here before it …
        property int statesFrom: 0           // … and right again once a line from this one on ends in the state it had
        property int rowCount: 0
        readonly property real charW: fm.advanceWidth("M")
        readonly property real lineH: fm.height
        readonly property int gutterW: win.prefs.lineNumbers ? Math.max(3, String(pane.lineCount).length) * fmG.advanceWidth("0") + Theme.s6 : Theme.s3
        readonly property string posText: { void edit.cursorPosition; return pane.lineCol(); }
        readonly property string countText: {
            var s = edit.selectionEnd - edit.selectionStart;
            if (s) return qsTr("%1 selected").arg(s);
            return qsTr("%1 words").arg(pane.wordCount);
        }
        property int wordCount: 0
        FontMetrics { id: fm; font.family: Theme.fNum; font.pixelSize: win.prefs.fontSize }
        FontMetrics { id: fmG; font.family: Theme.fNum; font.pixelSize: Math.max(9, win.prefs.fontSize - 2) }

        function setup(o) {
            pane.tid = o.id; pane.title = o.title || pane.title; pane.path = o.path || ""; pane.untitled = !!o.untitled;
            if (!pane.langPinned) pane.lang = Syn.langFor(pane.path || pane.title, "");
        }
        function sessionRow() {
            // stands / fileSeen / keptOld / banner survive a restart with the tab (T-0247 R2); keptOld keeps the
            // old kept copy referenced whatever this pane holds, so the row never needs to lie about dirty
            if (pane.waiting && pane.waitRow) return pane.waitRow;
            return { id: pane.tid, title: pane.title, path: pane.path, dirty: pane.dirty, enc: pane.enc, bom: pane.bom, eol: pane.eol,
                     mtime: pane.mtime, lang: pane.langPinned ? pane.lang : "", all: pane.wantAll, cursor: edit.cursorPosition, scroll: flick.contentY,
                     stands: pane.stands, fileSeen: pane.fileSeen, keptOld: pane.keptOld, banner: pane.banner, orphan: pane.orphanKept };
        }
        // READING THE TEXT (audit E8). TextEdit says that something changed, never what. To find out, every key read the whole
        // text, compared it with the one before and looked for every line break again (4 ms per MB), and every pause counted the
        // words in one go (110 ms per MB). Now a key costs the same in a long file as in an empty one: part() reads only what is
        // needed (5 µs a line), the line starts follow the change (follow), and what has to see all of it waits for a pause.
        // Lossless preservation of characters Qt's QTextDocument::toPlainText() collapses to ASCII space / LF
        // (U+00A0 NBSP -> ' ', U+2028 Line Separator -> '\n', U+2029 Paragraph Separator -> '\n') (PRP-0505).
        // Empty for ordinary files so common editing pays zero extra work.
        property var rawMarks: []            // [[pos, ch], ...] sorted ascending by UTF-16 offset
        property bool hasRawMarks: false
        property string rawPlain: ""         // exact plain-text view matching rawMarks (maintained only when hasRawMarks)
        property bool rawPlainReady: false
        property var rawLog: []              // [{ s, e, d, oldPlain, newPlain, oldMarks, newMarks }, ...]
        property int rawCursor: 0            // applied prefix length in rawLog (0..rawLog.length)
        property int undoDir: 0              // -1 during undo(), +1 during redo(), 0 otherwise
        property bool rawSyncOnly: false     // true during one-shot rawPlain init after first mark insert in a plain file

        function extractMarks(t) {
            if (!t || !/[\u00a0\u2028\u2029]/.test(t)) return [];
            const out = [];
            for (let i = 0; i < t.length; i++) {
                const c = t.charCodeAt(i);
                if (c === 0x00a0 || c === 0x2028 || c === 0x2029) out.push([i, t.charAt(i)]);
            }
            return out;
        }
        function restoreMarks(plain, marks, base) {
            if (!marks || !marks.length || !plain.length) return plain;
            const start = base || 0, end = start + plain.length;
            let lo = 0, hi = marks.length;
            while (lo < hi) { const mid = (lo + hi) >> 1; if (marks[mid][0] < start) lo = mid + 1; else hi = mid; }
            if (lo >= marks.length || marks[lo][0] >= end) return plain;
            const out = [];
            let last = 0;
            for (let i = lo; i < marks.length && marks[i][0] < end; i++) {
                const rel = marks[i][0] - start, ch = marks[i][1];
                const expect = ch === "\u00a0" ? " " : "\n";
                if (plain.charAt(rel) !== expect) continue;
                out.push(plain.substring(last, rel), ch);
                last = rel + 1;
            }
            if (!out.length) return plain;
            out.push(plain.substring(last));
            return out.join("");
        }
        function applyMarksStep(marks, s, e, d, add) {
            const out = [], n = marks.length;
            let i = 0;
            while (i < n && marks[i][0] < s) { out.push(marks[i]); i++; }
            while (i < n && marks[i][0] < e) i++;
            for (let j = 0; j < add.length; j++) out.push([s + add[j][0], add[j][1]]);
            while (i < n) { out.push([marks[i][0] + d, marks[i][1]]); i++; }
            return out;
        }
        function recordEdit(s, e, d, insText) {
            const add = insText ? pane.extractMarks(insText) : [];
            if (!pane.hasRawMarks && !add.length) return false;
            const wasHas = pane.hasRawMarks;
            if (add.length) pane.hasRawMarks = true;
            const cur = pane.rawMarks, out = [], removed = [], n = cur.length;
            let i = 0;
            while (i < n && cur[i][0] < s) { out.push(cur[i]); i++; }
            while (i < n && cur[i][0] < e) { removed.push([cur[i][0] - s, cur[i][1]]); i++; }
            for (let j = 0; j < add.length; j++) out.push([s + add[j][0], add[j][1]]);
            while (i < n) { out.push([cur[i][0] + d, cur[i][1]]); i++; }
            pane.rawMarks = out;

            const newPlain = e + d > s ? edit.getText(s, e + d) : "";
            let oldPlain = "";
            if (wasHas && pane.rawPlainReady && s >= 0 && e >= s && e <= pane.rawPlain.length) {
                oldPlain = pane.rawPlain.slice(s, e);
                pane.rawPlain = pane.rawPlain.slice(0, s) + newPlain + pane.rawPlain.slice(e);
            } else if (wasHas) {
                pane.rawPlain = "";
                pane.rawPlainReady = false;
            }

            if (pane.rawCursor < pane.rawLog.length)
                pane.rawLog.length = pane.rawCursor;
            const prev = pane.rawCursor > 0 ? pane.rawLog[pane.rawCursor - 1] : null;
            // Match Qt 6 QTextDocument's single-line consecutive-insertion coalescing so Undo/Redo stays 1:1.
            if (prev && prev.newPlain.length > 0 && prev.newPlain.indexOf("\n") < 0
                    && s === e && s === prev.s + prev.newPlain.length
                    && newPlain.length > 0 && newPlain.indexOf("\n") < 0) {
                const off = prev.newPlain.length;
                prev.d += d;
                prev.newPlain += newPlain;
                for (let k = 0; k < add.length; k++) prev.newMarks.push([off + add[k][0], add[k][1]]);
            } else {
                pane.rawLog.push({ s: s, e: e, d: d, oldPlain: oldPlain, newPlain: newPlain, oldMarks: removed, newMarks: add });
                pane.rawCursor = pane.rawLog.length;
                if (pane.rawLog.length > 2000) {
                    const drop = pane.rawLog.length - 2000;
                    pane.rawLog = pane.rawLog.slice(drop);
                    pane.rawCursor = Math.max(0, pane.rawCursor - drop);
                }
            }
            return !wasHas;
        }
        function applyHistory(t, dir) {
            if (!pane.hasRawMarks) return;
            let cur = pane.rawCursor, plain = pane.rawPlain, marks = pane.rawMarks.slice();
            if (dir < 0 && pane.rawPlainReady && cur > 0) {
                while (cur > 0) {
                    const rec = pane.rawLog[cur - 1];
                    const endPos = rec.s + rec.newPlain.length;
                    if (endPos > plain.length || plain.slice(rec.s, endPos) !== rec.newPlain) break;
                    plain = String(plain.slice(0, rec.s) + rec.oldPlain + plain.slice(endPos));
                    marks = pane.applyMarksStep(marks, rec.s, endPos, -rec.d, rec.oldMarks);
                    cur--;
                    if (plain === t && (edit.canUndo || cur === 0)) {
                        pane.rawCursor = cur; pane.rawMarks = marks; pane.rawPlain = t; pane.rawPlainReady = true;
                        return;
                    }
                }
            } else if (dir > 0 && pane.rawPlainReady && cur < pane.rawLog.length) {
                while (cur < pane.rawLog.length) {
                    const rec2 = pane.rawLog[cur];
                    if (rec2.e > plain.length || plain.slice(rec2.s, rec2.e) !== rec2.oldPlain) break;
                    plain = String(plain.slice(0, rec2.s) + rec2.newPlain + plain.slice(rec2.e));
                    marks = pane.applyMarksStep(marks, rec2.s, rec2.e, rec2.d, rec2.newMarks);
                    cur++;
                    if (plain === t && (edit.canRedo || cur === pane.rawLog.length)) {
                        pane.rawCursor = cur; pane.rawMarks = marks; pane.rawPlain = t; pane.rawPlainReady = true;
                        return;
                    }
                }
            }
            // Fallback (e.g. non-undo rebuildLines or stepping past pre-mark plain edits): minimal plain diff only.
            const old = pane.rawPlain;
            if (!pane.rawPlainReady || old === t) { pane.rawPlain = t; pane.rawPlainReady = true; return; }
            let pre = 0;
            const n = Math.min(old.length, t.length);
            while (pre < n && old.charCodeAt(pre) === t.charCodeAt(pre)) pre++;
            let suf = 0;
            while (suf < n - pre && old.charCodeAt(old.length - 1 - suf) === t.charCodeAt(t.length - 1 - suf)) suf++;
            pane.rawMarks = pane.applyMarksStep(pane.rawMarks, pre, old.length - suf, t.length - old.length, []);
            pane.rawPlain = t;
            pane.rawPlainReady = true;
        }
        function text() { return pane.rawMarks.length ? pane.restoreMarks(edit.text, pane.rawMarks, 0) : edit.text; }
        function part(a, b) { const s = edit.getText(a, b); return pane.rawMarks.length ? pane.restoreMarks(s, pane.rawMarks, a) : s; }
        function charAt(p) { if (p < 0) return ""; const s = edit.getText(p, p + 1); return pane.rawMarks.length ? pane.restoreMarks(s, pane.rawMarks, p) : s; }
        function textLength() { return edit.length; }
        function caret() { return edit.cursorPosition; }
        function selStart() { return edit.selectionStart; }
        function selEnd() { return edit.selectionEnd; }
        function selectedText() { const s = edit.selectedText; return pane.rawMarks.length ? pane.restoreMarks(s, pane.rawMarks, edit.selectionStart) : s; }
        function canUndo() { return edit.canUndo; }
        function canRedo() { return edit.canRedo; }
        function undo() { if (pane.readOnly) return; pane.undoDir = -1; pane.anywhere = true; edit.undo(); pane.anywhere = false; pane.undoDir = 0; }
        function redo() { if (pane.readOnly) return; pane.undoDir = 1; pane.anywhere = true; edit.redo(); pane.anywhere = false; pane.undoDir = 0; }
        function cut() { edit.cut(); }
        function copy() { edit.copy(); }
        function paste() { if (!pane.readOnly) edit.paste(); }
        function selectAll() { edit.selectAll(); }
        function takeFocus() { edit.forceActiveFocus(); }
        function setLang(l) { pane.lang = l; pane.langPinned = true; pane.resetStates(); pane.updateRows(); win.touchSession(); }
        function startOf(k) { var n = pane.above.length; return k < n ? pane.above[k] : pane.textLen - pane.below[pane.lineCount - 1 - k]; }
        function endOf(k) { return k + 1 < pane.lineCount ? pane.startOf(k + 1) - 1 : pane.textLen; }
        function lineOf(pos) {
            var a = pane.above, b = pane.below, na = a.length, n = na + b.length, len = pane.textLen, lo = 0, hi = n - 1;
            while (lo < hi) { var mid = (lo + hi + 1) >> 1; if ((mid < na ? a[mid] : len - b[n - 1 - mid]) <= pos) lo = mid; else hi = mid - 1; }
            return lo;
        }
        function lineText(k) { return edit.getText(pane.startOf(k), pane.endOf(k)); }
        function lineCol() {
            var p = edit.cursorPosition, l = pane.lineOf(p), t = edit.getText(pane.startOf(l), p), tw = win.prefs.tabWidth, col = 1, at = 0;
            for (var i = t.indexOf("\t"); i >= 0; i = t.indexOf("\t", at)) { col += i - at; col += tw - ((col - 1) % tw); at = i + 1; }
            return qsTr("Ln %1, Col %2").arg(l + 1).arg(col + t.length - at);
        }
        function gotoLine(n, c) {
            var l = Math.max(1, Math.min(pane.lineCount, n)) - 1;
            var s = pane.startOf(l), len = pane.endOf(l) - s;
            edit.cursorPosition = s + Math.max(0, Math.min(len, (c || 1) - 1));
            pane.centerOnCaret();
        }
        function centerOnCaret() {
            var r = edit.cursorRectangle;
            flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, r.y + edit.y - flick.height / 2));
        }
        function selectRange(a, b) {
            edit.select(a, b);
            var r = edit.positionToRectangle(a);
            if (r.y + edit.y < flick.contentY + pane.lineH || r.y + edit.y > flick.contentY + flick.height - 2 * pane.lineH) flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, r.y + edit.y - flick.height / 3));
            if (!win.prefs.wrap) { if (r.x < flick.contentX) flick.contentX = Math.max(0, r.x - 40); else if (r.x > flick.contentX + flick.width - 40) flick.contentX = r.x - flick.width + 80; }
        }
        // ── loading ──
        function loadText(t, dirtyNow) {
            pane.loading = true;
            pane.copiedEdit = -1;
            if (t.length > win.largeFrom) pane.large = true;           // a crash copy does not say how long it is
            pane.rawMarks = pane.extractMarks(t);
            pane.hasRawMarks = pane.rawMarks.length > 0;
            pane.rawLog = [];
            pane.rawCursor = 0;
            pane.undoDir = 0;
            pane.rawSyncOnly = false;
            edit.text = t;
            pane.rawPlain = pane.hasRawMarks ? edit.text : "";
            pane.rawPlainReady = pane.hasRawMarks;
            pane.rebuildLines();
            pane.resetStates();
            pane.loading = false;
            if (dirtyNow) { pane.savedText = null; pane.dirty = true; } else { pane.savedText = t; pane.dirty = false; }
            pane.syncTab();
            edit.cursorPosition = 0; pane.wasAt = pane.wasAt2 = 0;
            pane.wasSelA = pane.wasSelB = pane.wasSelA2 = pane.wasSelB2 = 0;
            flick.contentY = 0; flick.contentX = 0;
            pane.updateRows();
            pane.countSoon();
            pane.renderMd();
        }
        // a long file: its first part only, up to the end of a line (see LONG FILES at the top)
        function applyFile(r) {
            var t = r.text || "", longest = 0;
            for (var a = 0, i = t.indexOf("\n"); a <= t.length; a = i + 1, i = t.indexOf("\n", a)) { if (i < 0) i = t.length; longest = Math.max(longest, i - a); }
            pane.peek = !pane.wantAll && (t.length > win.peekFrom || Number(r.lines) > win.peekLines || longest > win.peekLine);
            pane.peekMb = Math.max(1, Math.round((Number(r.size) || t.length) / 1048576));
            if (pane.peek) t = t.substring(0, t.lastIndexOf("\n", win.peekShows) + 1 || win.peekShows);
            pane.enc = r.encoding || "utf-8"; pane.bom = !!r.bom; pane.eol = r.eol || "lf"; pane.mtime = r.mtime || 0;
            pane.writable = r.writable !== false; pane.large = !!r.large || longest > win.largeLine; pane.path = r.path; pane.title = r.name; pane.untitled = false;
            if (!pane.langPinned) pane.lang = Syn.langFor(r.path, String(r.text || "").substring(0, 200).split("\n")[0]);
            pane.loadText(t, false);
            pane.fileSeen = true;                // the file is truly here now: this tab has seen this path's content (R3)
            pane.stands = "file";
            pane.bannerErr = "";
            pane.banner = !pane.writable ? "readonly" : r.mixedEol ? "mixed" : pane.enc === "latin-1" ? "latin" : pane.large ? "large" : "";
            if (pane.unrestored) pane.banner = "unkept";     // the old kept copy is still unread: that word stands over this one
            watch.path = pane.path;
        }
        // what is not possible with a part of the file: says so and answers true
        function peekOnly() {
            if (pane.waiting) { win.say(qsTr("“%1” is still being opened.").arg(pane.title)); return true; }
            if (pane.peek) win.say(qsTr("This is only the first part of “%1”. Open all of it first.").arg(pane.title));
            return pane.peek;
        }
        function openAll() { pane.wantAll = true; pane.reload(); win.touchSession(); }
        function settled() { pane.waiting = false; pane.waitRow = null; }
        function restoreFrom(row, beside) {
            pane.wantAll = !!row.all || !!row.dirty;                   // unsaved text is always all there
            pane.enc = row.enc || "utf-8"; pane.bom = !!row.bom; pane.eol = row.eol || "lf"; pane.mtime = row.mtime || 0;
            if (row.lang) { pane.lang = row.lang; pane.langPinned = true; }
            // the tab knows again what its text stands for (T-0247 R2); rows from before T-0247 carry none of
            // these fields and mean what they always did: a path was read, an untitled tab was typed
            pane.keptOld = String(row.keptOld || "");
            pane.orphanKept = !!row.orphan;
            pane.fileSeen = row.fileSeen !== undefined ? !!row.fileSeen : !!(row.path && String(row.path).length);
            pane.stands = ["file", "kept", "typed", "new"].indexOf(row.stands) >= 0 ? row.stands : (row.path ? "file" : "new");
            var after = function () {
                edit.cursorPosition = Math.max(0, Math.min(edit.length, Number(row.cursor) || 0));
                flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), Number(row.scroll) || 0));
                pane.updateRows();
            };
            if (row.dirty) {
                pane.waiting = true; pane.waitRow = row;
                pane.savedText = null; pane.dirty = true;             // it has unsaved text, also while that is read: closing it asks
                win.runOp(["restore", row.id], function (r) { pane.settled(); pane.tookRestore(r, row, after); });
                if (row.path) watch.path = row.path;
            } else if (row.path) {
                pane.waiting = true; pane.waitRow = row;
                win.runOp(["open", row.path], function (r) {
                    pane.settled();
                    if (beside) Qt.callLater(beside);
                    if (r.ok) {
                        pane.applyFile(r);
                        if (!pane.unrestored && (row.banner === "recovered" || row.banner === "canread")) pane.banner = row.banner;
                        after();
                    } else {
                        // the file could not be read: no empty text stands in for it, and nothing may be saved over it
                        pane.fileSeen = false;
                        pane.bannerErr = r.error || "";
                        pane.banner = pane.keptOld.length ? "unkept" : "unread";
                        win.say(r.error || qsTr("“%1” could not be read.").arg(pane.title));
                    }
                });
                watch.path = row.path;           // so the tab heals itself when the file comes back (checkDisk)
            } else {
                // a clean Untitled row holds nothing kept: it is just an empty tab, and no restore is asked
                // for (finding 7) — only what it still answers for (keptOld) keeps its word on the banner
                if (pane.unrestored) pane.banner = "unkept";
                else if (row.banner === "recovered") pane.banner = "recovered";
            }
        }
        // the answer to the boot-time restore of this tab's own kept copy. Only the helper's own "no longer
        // kept" (r.gone) may let a buffer go; a dead helper or an unreadable copy moves the pane to a fresh id
        // and keeps the old copy untouched under the old one (T-0247 B)
        function tookRestore(r, row, after) {
            if (r.ok) {
                pane.loadText(r.text, !!row.dirty);
                if (row.path) pane.savedText = null;                 // compared with the file on the next save
                pane.backed = true;
                if (r.from === "discarded") pane.backupNow(true);    // it was put away and the row not written any more: it is unsaved text again
                else pane.copiedEdit = pane.edits;                   // live crash copy is already on disk in buffers/
                // what this text stands for was written in the row (R2): the crash copy only carried it
                pane.bannerErr = "";
                pane.banner = String(row.banner || "");
                if (pane.unrestored && !pane.banner.length) pane.banner = "unkept";
                else if (pane.unread && !pane.banner.length) pane.banner = "unread";
                if (after) after();
                if (row.path && pane.fileSeen) pane.checkDisk();
                return;
            }
            pane.dirty = false; pane.savedText = "";                 // nothing came back: this pane is empty
            pane.stands = row.path ? "file" : "new";
            pane.syncTab();
            if (r.gone) {
                // truly not kept any more: nothing left to protect
                if (row.path) {
                    pane.fileSeen = false;       // and the file is not here yet either: if it can not be read, nothing is saved over it (R3)
                    pane.showFile(after);        // the file is all there is now
                    win.say(qsTr("Your unsaved changes to “%1” are no longer kept.").arg(pane.title));
                } else if (pane.keptOld.length) pane.retryRestore();     // the older copy it came from is still answered for
                else win.say(r.error || qsTr("That unsaved text is no longer kept."));
                return;
            }
            // the kept copy is there but could not be read back: this pane moves to a fresh id at once, so what
            // is typed gets crash copies of its own (R5) and the old copy is never written over (R1)
            pane.takeKeptOld(r.error || "", after);
        }
        // T-0247 B: the pane's id moves on; the unreadable kept copy stays under the old id, which keptOld
        // (written to the session row) keeps referenced. A copy that was already held keeps its place: the
        // id this pane gives up is then named by no row, and the orphan flow offers it back later.
        function takeKeptOld(err, after) {
            if (!pane.keptOld.length) pane.keptOld = pane.tid;
            var fresh = win.newId();
            pane.tid = fresh;
            var i = pane.paneIndex;
            if (i >= 0 && i < tabsModel.count) tabsModel.setProperty(i, "tid", fresh);
            pane.bannerErr = err || "";
            pane.banner = "unkept";
            win.touchSession();
            if (pane.path.length) { pane.fileSeen = false; pane.showFile(after); }    // show the saved file meanwhile, without letting the copy go
        }
        // Try again on the old kept copy. What it brings back never replaces anything (R4): an empty, clean
        // pane shows it in place; any other pane gets it in a tab of its own beside, which answers for the
        // copy from then on. The copy itself leaves buffers/ only by rule C.
        function retryRestore() {
            var old = pane.keptOld;
            if (!old.length || pane.stands === "kept" || pane.waiting) return;         // already shown here: nothing left to try
            win.runOp(["restore", old], function (r) {
                if (pane.keptOld !== old || pane.stands === "kept") return;            // pressed twice: the first answer did it
                if (!r.ok) {
                    if (r.gone) {
                        pane.keptOld = "";
                        pane.orphanKept = false;
                        if (pane.banner === "unkept") { pane.banner = pane.unread ? "unread" : ""; pane.bannerErr = ""; }
                        win.say(r.error || qsTr("That unsaved text is no longer kept."));
                        win.touchSession();
                    } else {
                        pane.bannerErr = r.error || "";
                        if (pane.banner !== "unread") pane.banner = "unkept";
                        win.say(r.error || qsTr("That text could not be read back."));
                    }
                    return;
                }
                if (pane.dirty || edit.length > 0) {
                    // something was typed or restored into this pane: never load over it (R4)
                    var kid = pane.keptOld;
                    pane.keptOld = "";
                    pane.orphanKept = false;
                    if (pane.banner === "unkept") { pane.banner = pane.unread ? "unread" : ""; pane.bannerErr = ""; }
                    win.openRecovered(pane.tid, pane.path.length ? win.baseName(pane.path) : pane.title, r.text, kid);
                    win.touchSession();
                    return;
                }
                pane.loadText(r.text || "", true);
                if (pane.path.length) pane.savedText = null;
                pane.stands = "kept";
                pane.bannerErr = "";
                pane.banner = pane.unread ? "unread" : "recovered";  // the file itself was still not read: that is still said (E)
                pane.backupNow(true);
                win.touchSession();
            });
        }
        // this tab keeps only what was typed or brought back: the file's name goes to a tab of its own (E)
        function releasePath() {
            var name = win.baseName(pane.path);
            pane.path = "";
            pane.untitled = true;
            if (name.length) pane.title = qsTr("%1 — unsaved").arg(name);
            watch.path = "";
            pane.banner = pane.unrestored ? "unkept" : "";
            pane.bannerErr = "";
            pane.mtime = 0;
            pane.fileSeen = false;
            pane.syncTab();
            win.touchSession();
        }
        // for a tab whose kept copy did not come back: shows the file, and never lets the copy go. It stays on the
        // disk until it is truly read back, truly saved on, or truly "no longer kept"
        function showFile(after) {
            pane.waiting = true;
            win.runOp(["open", pane.path], function (r) {
                pane.settled();
                if (r.ok) { pane.applyFile(r); if (after) after(); return; }                       // re-asserts the "unkept" banner while unrestored
                if (!pane.keptOld.length) pane.bannerErr = r.error || "";
                pane.banner = pane.keptOld.length ? "unkept" : "unread";       // neither readable: everything stays put
            });
        }
        // `theirs`: the person said to put the file in the place of their text. Without that word, and for what is typed after
        // it, nothing they typed is ever replaced (R4). `quiet`: nobody asked, so a failure is only shown on the banner.
        function reload(theirs, quiet) {
            if (!pane.path.length || pane.waiting) return;
            var keep = edit.cursorPosition, y = flick.contentY, part = pane.peek, at = pane.edits;
            win.runOp(["open", pane.path], function (r) {
                if (!r.ok) {
                    // only a missing file is "moved or deleted"; anything else is told in the helper's own words
                    pane.bannerErr = r.gone ? "" : (r.error || "");
                    pane.banner = pane.unread ? (pane.keptOld.length ? "unkept" : "unread") : (r.gone ? "gone" : "error");
                    if (!quiet) win.say(r.error || qsTr("“%1” could not be read.").arg(pane.title));
                    return;
                }
                var mine = pane.dirty || (pane.unread && edit.length > 0);
                if (mine && !(theirs && pane.edits === at)) {
                    if (pane.unread) {
                        // nothing here stands for the file: it reads again, and is offered in a tab beside instead
                        pane.bannerErr = "";
                        pane.banner = "canread";
                    } else if (r.mtime !== pane.mtime) { pane.diskMtime = r.mtime; pane.banner = "changed"; }
                    else if (pane.banner === "error" || pane.banner === "gone" || pane.banner === "changed") { pane.bannerErr = ""; pane.banner = pane.unrestored ? "unkept" : ""; }
                    return;
                }
                if (mine) pane.dropText();
                pane.applyFile(r);
                edit.cursorPosition = Math.min(keep, edit.length);
                flick.contentY = Math.min(y, Math.max(0, flick.contentHeight - flick.height));
                win.say((part && !pane.peek ? qsTr("All of “%1” is open now.") : qsTr("Reloaded “%1” from the disk.")).arg(pane.title));
            });
        }
        // "don't save", said by the person (closing, Revert, Load theirs): what is here goes to discarded/, and so does the
        // older copy it came from, if this text is that copy (an orphan's stays and is only marked as offered)
        function dropText() {
            pane.backupNow(true);
            if (pane.keptOld.length && pane.stands === "kept") {
                win.runOp([pane.orphanKept ? "orphans" : "unbackup", pane.keptOld], function () { });
                pane.keptOld = "";
                pane.orphanKept = false;
            }
            pane._dropPendingSave();
            win.runOp(["unbackup", pane.tid], function () { });
            pane.backed = false;
            pane.copiedEdit = -1;
        }
        function checkDisk() {
            if (!pane.path.length || pane.waiting) return;
            win.runOp(["stat", pane.path], function (r) {
                var s = r.ok ? r.files[pane.path] : null;
                if (!s || pane.waiting) return;
                if (!s.exists) {
                    if (pane.unread) { if (pane.banner === "canread") pane.banner = pane.keptOld.length ? "unkept" : "unread"; }
                    else if (s.unread) { pane.bannerErr = s.unread; pane.banner = "error"; }     // not seen is not "moved or deleted"
                    else pane.banner = "gone";
                    return;
                }
                // the file is there again. Whether it can be read only reading it tells: an empty, clean pane heals in place,
                // over anything typed or brought back it is NEVER loaded, the banner offers it in a tab beside (R4, E)
                if (pane.unread) { pane.reload(false, true); return; }
                if (s.mtime !== pane.mtime) {
                    if (!pane.dirty) pane.reload();             // untouched here: just follow the disk, like VS Code
                    else { pane.diskMtime = s.mtime; pane.banner = "changed"; }
                } else if (pane.banner === "gone" || pane.banner === "changed") pane.banner = "";
                if (s.exists && !s.writable && pane.writable) { pane.writable = false; pane.banner = "readonly"; }
            });
        }
        // "Keep mine": my text stands, against the version that was spoken of. If the file changes once more, that is asked again
        function keepMine() { pane.banner = ""; pane.savedText = null; pane.mtime = pane.diskMtime || pane.mtime; win.touchSession(); }
        // ── saving ──
        function save(as, done) {
            if (pane.peekOnly()) { if (done) done(false); return; }
            if (!as && pane.path.length && !pane.readOnly) { pane.writeTo(pane.path, false, done); return; }
            var nm = pane.path.length ? win.baseName(pane.path) : (pane.firstLineName() || pane.title) + (pane.lang === "md" ? ".md" : ".txt");
            win.runOp(["pick", "save", nm, pane.path.length ? win.dirName(pane.path) : ""], function (r) {
                if (!r.ok) { if (r.error) win.say(r.error); if (done) done(false); return; }
                var other = win.indexOfPath(r.path);
                if (other >= 0 && other !== pane.paneIndex) { win.say(qsTr("“%1” is open in another tab. Close that tab first.").arg(win.baseName(r.path))); if (done) done(false); return; }
                pane.writeTo(r.path, true, done);
            });
        }
        function firstLineName() {
            var l = pane.lineText(0).replace(/^[#\s\/*-]+/, "").replace(/[\/\\:*?"<>|]+/g, " ").trim();
            return l.substring(0, 40).trim();
        }
        function _dropPendingSave() {
            var pend = pane.pendingSave;
            pane.pendingSave = null;
            if (pend) for (var k = 0; k < pend.cbs.length; k++) pend.cbs[k](false);
        }
        // absent: the person was told that the file is gone and wants it written there again; one that is back is asked about
        function writeTo(p, isNew, done, absent) {
            if (pane.peekOnly()) { if (done) done(false); return; }
            if (!isNew && !pane.fileSeen && pane.path.length) {
                // this tab has not seen this file's content (R3): a plain save would write over the unknown —
                // in this session and after a restart alike, whatever banner is or is not shown
                win.say(qsTr("“%1” could not be read, so it is not saved over. Reload it, or use Save as….").arg(pane.title));
                if (done) done(false);
                return;
            }
            // PRP-0504: never enqueue a second save while one is already in flight for this tab;
            // a queued save would carry the pre-save mtime and trip a false "changed on disk" conflict.
            if (pane.saving) {
                var cbs = pane.pendingSave ? pane.pendingSave.cbs : [];
                if (done) cbs.push(done);
                pane.pendingSave = { p: p, isNew: !!isNew, absent: !!absent, cbs: cbs };
                return;
            }
            var meta = { encoding: pane.enc, bom: pane.bom, eol: pane.eol, mtime: isNew ? 0 : pane.mtime, force: isNew, check: !isNew, absent: !!absent };
            var snapshot = pane.text();
            meta.len = snapshot.length;
            var stood = pane.stands;                                   // what the snapshot stood for when it left
            pane.saving = true;
            win.runOp(["save", p, JSON.stringify(meta)], function (r) {
                if (!pane) { if (done) done(!!r.ok); return; }
                pane.saving = false;
                if (r.ok) {
                    pane.path = r.path; pane.title = r.name; pane.mtime = r.mtime; pane.untitled = false; pane.writable = true;
                    pane.savedText = snapshot;
                    pane.dirty = pane.text() !== snapshot;
                    pane.fileSeen = true;                              // what the file holds now is exactly what left here
                    if (stood === "kept" && pane.keptOld.length) {
                        // the saved text descends from the old kept copy: only now may that copy go (R1, rule C)
                        win.runOp(["unbackup", pane.keptOld], function () { });
                        pane.keptOld = "";
                        pane.orphanKept = false;
                    }
                    pane.stands = "file";
                    pane.bannerErr = "";
                    if (pane.banner !== "large") pane.banner = pane.unrestored ? "unkept" : "";
                    if (!pane.langPinned) { pane.lang = Syn.langFor(r.path, pane.lineText(0)); pane.resetStates(); pane.updateRows(); }
                    watch.path = r.path;
                    pane.syncTab();
                    if (!pane.dirty) { win.runOp(["unbackup", pane.tid], function () { }); pane.backed = false; pane.copiedEdit = -1; pane.copyFailed = false; }
                    else pane.backupSoon();                            // typed or undone while it was saved: what is here now needs a copy of its own
                    win.say(qsTr("Saved “%1”").arg(r.name));
                    Quickshell.execDetached(NyxOpen.note(r.path));
                    win.loadRecent();
                    win.touchSession();
                    var pend = pane.pendingSave;
                    pane.pendingSave = null;
                    if (done) done(true);
                    if (pend) {
                        var finishPend = function (ok) { for (var k = 0; k < pend.cbs.length; k++) pend.cbs[k](ok); };
                        if (pane && (pend.isNew || pend.p !== pane.path || pane.dirty))
                            pane.writeTo(pend.p, pend.isNew, finishPend, pend.absent);
                        else
                            finishPend(true);
                    }
                    return;
                }
                pane._dropPendingSave();
                if (r.conflict) {
                    ask.show({ title: r.gone ? qsTr("“%1” is gone from the disk").arg(pane.title) : qsTr("“%1” changed on the disk").arg(pane.title),
                               body: r.gone ? qsTr("Another program moved or deleted it. Save your text there again?") : qsTr("Another program changed this file after you opened it. Saving now replaces its version with yours."),
                               choices: [{ id: "over", label: r.gone ? qsTr("Save again") : qsTr("Save mine anyway") }, { id: "as", label: qsTr("Save as…") }, { id: "reload", label: qsTr("Load theirs") }],
                               defaultId: "as" }, function (id) {
                        // over the version they were told about: one that came after it is asked about again
                        if (id === "over") { if (!r.gone) pane.mtime = r.mtime || 0; pane.writeTo(p, false, done, !!r.gone); }
                        else if (id === "as") pane.save(true, done);
                        // the tab stays dirty until the reload truly answers with theirs: a failed one must still ask before closing
                        else if (id === "reload") { autoSaveT.stop(); pane.reload(true); if (done) done(false); }
                        else if (done) done(false);
                    });
                    return;
                }
                if (r.encoding) {
                    ask.show({ title: qsTr("Save as UTF-8?"), body: r.error, choices: [{ id: "utf8", label: qsTr("Save as UTF-8") }], defaultId: "utf8" }, function (id) {
                        if (id === "utf8") { pane.enc = "utf-8"; pane.bom = false; pane.writeTo(p, isNew, done); } else if (done) done(false);
                    });
                    return;
                }
                // a failed save stands as a banner on the tab, with a way to try again, not only a passing notice
                pane.bannerErr = r.error || qsTr("“%1” could not be saved.").arg(pane.title);
                pane.banner = "savefail";
                win.say(pane.bannerErr);
                if (done) done(false);
            }, snapshot);
        }
        function markDirty() { pane.savedText = null; pane.dirty = true; pane.syncTab(); pane.backupSoon(); }
        function syncTab() {
            var i = pane.paneIndex;
            if (i < 0 || i >= tabsModel.count) return;
            var m = tabsModel.get(i);
            if (m.title !== pane.title) tabsModel.setProperty(i, "title", pane.title);
            if (m.path !== pane.path) tabsModel.setProperty(i, "path", pane.path);
            if (m.dirty !== pane.dirty) tabsModel.setProperty(i, "dirty", pane.dirty);
            var ro = pane.readOnly && !pane.waiting;
            if (m.ro !== ro) tabsModel.setProperty(i, "ro", ro);
        }
        function backupNow(evenClean) {
            if (!pane.tid.length || pane.peek || pane.waiting) return;
            // T-0247 R5: what is typed is ALWAYS copied — a pane whose old kept copy could not be read moved to a
            // fresh id (takeKeptOld), so this write can never land on that copy
            if (!pane.dirty && !evenClean && !(pane.untitled && edit.length)) return;
            var q = keepLane.queue, txt = pane.text(), atEdit = pane.edits;
            pane.backed = true;
            for (var i = q.length - 1; i >= 0; i--) if (q[i].args[1] === pane.tid) {
                if (q[i].args[0] !== "backup") break;                  // the copy is put away after that one: this is a new one, behind it
                q[i].input = txt; q[i].args[2] = String(txt.length);   // still waiting: newer text, one write
                if (q[i].meta) q[i].meta.atEdit = atEdit;
                return;
            }
            var rec = { atEdit: atEdit };
            win.runOp(["backup", pane.tid, String(txt.length)], function (r) {           // a failed copy is said, once, and the promise is withdrawn
                if (!r.ok) win.backupFailed = true;
                if (!pane) {
                    if (r.ok) win.refreshBackupFailed();
                    return;                                            // the tab was closed meanwhile
                }
                if (r.ok && rec.atEdit > pane.copiedEdit) pane.copiedEdit = rec.atEdit;
                if (!r.ok && !pane.copyFailed && r.error) win.say(r.error);
                pane.copyFailed = !r.ok;
                if (r.ok) win.refreshBackupFailed();
            }, txt, rec);
        }
        // ── text changes ──
        // crash copy: 400 ms after typing stops, AND at most backupMaxT after the first unsaved key, even while the
        // typing never pauses (Q-039a D2: a pure debounce lost a whole burst to kill -9). It takes the whole text, about 2 ms
        // per MB, so a long text is copied less often while the keys keep coming: 1 s per MB
        function backupTick() { backupT.stop(); backupMaxT.stop(); if (pane.dirty || (pane.untitled && edit.length)) pane.backupNow(false); win.touchSession(); }
        function backupSoon() { backupT.restart(); if (!backupMaxT.running) { backupMaxT.interval = Math.max(1000, Math.min(15000, edit.length / 1000)); backupMaxT.start(); } }
        Timer { id: backupT; interval: 400; onTriggered: pane.backupTick() }
        Timer { id: backupMaxT; interval: 1000; onTriggered: pane.backupTick() }
        Timer { interval: 10000; repeat: true; running: pane.notKept; onTriggered: pane.backupNow(false) }     // a disk that was full may have room again
        Timer { id: autoSaveT; interval: 2000; onTriggered: if (win.prefs.autosave && pane.dirty && pane.path.length && !pane.readOnly && !pane.unread && !ask.shown && pane.banner !== "changed") pane.writeTo(pane.path, false, null) }
        // back to the saved text (undone, or typed back)? Only a text of the same length can be, and it is only asked in a pause
        Timer { id: dirtyT; interval: 300; onTriggered: if (pane.dirty && pane.savedText !== null && edit.length === pane.savedText.length && pane.text() === pane.savedText) {
            pane.dirty = false; pane.syncTab();
            if (pane.backed) { win.runOp(["unbackup", pane.tid], function () { }); pane.backed = false; pane.copiedEdit = -1; }     // nothing unsaved any more: a copy left there would come back as if it were
        } }
        function onEdited() {
            if (pane.loading) return;
            pane.edits++;
            if (pane.unread && pane.stands !== "kept") pane.stands = "typed";   // only what was typed stands here now (R2)
            var n = pane.lineCount, l = pane.follow();                 // the first line that is different: states above it stay valid
            // … and so do the ones behind the last one, if the state between them comes out as it was (stateAt finds out)
            if (n !== pane.lineCount) pane.statesWere = 0;
            else { pane.statesFrom = Math.max(pane.above.length - 1, pane.statesWere ? pane.statesFrom : 0); pane.statesWere = Math.max(pane.statesWere, pane.statesTo); }
            if (pane.statesTo > l) pane.statesTo = l;
            if (!pane.dirty) { pane.dirty = true; pane.syncTab(); }
            if (!pane.large && (edit.length > win.largeFrom || pane.endOf(l) - pane.startOf(l) > win.largeLine)) { pane.large = true; if (!pane.banner.length) pane.banner = "large"; }
            dirtyT.restart();
            pane.backupSoon();
            autoSaveT.restart();
            pane.countSoon();
            if (win.findOn) findRefresh.restart();
            if (win.prefs.preview) mdT.restart();
            pane.updateRows();
        }
        // WHICH LINES CHANGED. The commands below say what they do (put, cutOut: `known`). The rest TextEdit did itself, for a
        // key, the input method or the clipboard: it leaves the caret behind what came in, so the text after the caret is the
        // old one, and in front of it nothing changed before the caret or selection of a moment ago (`wasAt`), give or take
        // the few letters an input method swaps. Undo and redo can be anywhere: those read all of it again, once.
        property var known: null             // [from, to, new length of it]
        property var knownText: null         // inserted text for put(), preserving U+00A0 / U+2028 / U+2029
        property bool anywhere: false
        property int wasAt: 0
        property int wasAt2: 0               // the one before: a change that keeps the length cannot be told from a move until it is over
        property int wasSelA: 0
        property int wasSelB: 0
        property int wasSelA2: 0
        property int wasSelB2: 0
        function put(p, t) { pane.known = [p, p, t.length]; pane.knownText = t; edit.insert(p, t); pane.known = null; pane.knownText = null; }
        function cutOut(a, b) { pane.known = [a, b, 0]; pane.knownText = null; edit.remove(a, b); pane.known = null; }
        function moved() {                   // TextEdit moves the caret first and says "changed" after that: such a move is not taken
            var a = edit.selectionStart, b = edit.selectionEnd, at = Math.min(a, edit.cursorPosition);
            if (edit.length !== pane.textLen) return;
            if (a !== pane.wasSelA || b !== pane.wasSelB) {
                pane.wasSelA2 = pane.wasSelA; pane.wasSelB2 = pane.wasSelB;
                pane.wasSelA = a; pane.wasSelB = b;
            }
            if (at === pane.wasAt) return;
            pane.wasAt2 = pane.wasAt; pane.wasAt = at;
        }
        function follow() {
            var oldLen = pane.textLen, d = edit.length - oldLen, p = edit.cursorPosition, k = pane.known, kt = pane.knownText, s, e, all = pane.anywhere;
            pane.anywhere = false;
            var ms = -1, me = -1;
            if (k) {
                s = ms = k[0]; e = me = k[1];
                all = all || k[2] - (e - s) !== d;
            } else {
                e = p - d;
                s = Math.max(0, Math.min(e, p, pane.wasAt, d === 0 ? pane.wasAt2 : e) - 256);
                if (!all) {
                    var sa = pane.wasSelA, sb = pane.wasSelB;
                    if (d === 0 && pane.wasSelB2 > pane.wasSelA2 && p === pane.wasSelB2) {
                        ms = pane.wasSelA2; me = pane.wasSelB2;
                    } else if (sb > sa && (p - sa) - (sb - sa) === d && p >= sa) {
                        ms = sa; me = sb;
                    } else if (d > 0 && p >= d) {
                        ms = p - d; me = p - d;
                    } else if (d < 0 && p >= 0 && p - d <= oldLen) {
                        ms = p; me = p - d;
                    } else if (d === 0 && p > 0) {
                        ms = p - 1; me = p;
                    }
                }
            }
            all = all || s < 0 || e < s || e > oldLen || e + d < s;
            const needMarks = pane.hasRawMarks || (kt && /[\u00a0\u2028\u2029]/.test(kt));
            if (!all && needMarks && !(ms >= 0 && me >= ms && me <= oldLen && me + d >= ms))
                all = true;
            let first = 0;
            if (all) {
                pane.rebuildLines();
            } else {
                const needSync = needMarks ? pane.recordEdit(ms, me, d, kt) : false;
                if (needSync) {
                    pane.rawSyncOnly = true;
                    pane.rebuildLines();
                    pane.rawSyncOnly = false;
                } else {
                    first = pane.relined(s, e, d);
                }
            }
            pane.wasAt = pane.wasAt2 = Math.min(edit.selectionStart, p);
            pane.wasSelA = pane.wasSelA2 = edit.selectionStart;
            pane.wasSelB = pane.wasSelB2 = edit.selectionEnd;
            return first;
        }
        // old text [s, e) is now [s, e + d): the line starts that were in it go, the ones that are in it now come
        function relined(s, e, d) {
            var a = pane.above, b = pane.below, len = pane.textLen, first = pane.lineOf(s), last = pane.lineOf(e);
            while (a.length > last + 1) b.push(len - a.pop());
            while (a.length < first + 1) a.push(len - b.pop());
            for (var g = last + 1 - a.length; g > 0; g--) b.pop();
            a.length = first + 1;
            pane.textLen = len + d;
            var t = edit.getText(s, e + d);
            for (var i = t.indexOf("\n"); i >= 0; i = t.indexOf("\n", i + 1)) a.push(s + i + 1);
            if (a.length + b.length !== pane.lineCount) pane.lineCount = a.length + b.length;
            return first;
        }
        function rebuildLines() {
            const t = edit.text, a = [0];
            for (let i = t.indexOf("\n"); i >= 0; i = t.indexOf("\n", i + 1)) a.push(i + 1);
            pane.above = a; pane.below = []; pane.textLen = t.length; pane.lineCount = a.length;
            if (!pane.loading && pane.hasRawMarks) {
                if (pane.rawSyncOnly) { pane.rawPlain = t; pane.rawPlainReady = true; }
                else pane.applyHistory(t, pane.undoDir);
            }
        }
        // IN A PAUSE, a slice of 4 ms per frame: the words, and every line start checked against the text. If one were ever
        // wrong, all of them are read again (nothing that is saved depends on them: that is always the text itself).
        property int passAt: -1              // how far it has come, -1 = not running
        property int passLine: 0
        property int passWords: 0
        property bool passInWord: false
        function countSoon() { pane.passAt = -1; countT.restart(); }
        Timer { id: countT; interval: 400; onTriggered: { pane.passAt = 0; pane.passLine = 0; pane.passWords = 0; pane.passInWord = false; pane.passStep(); } }
        Timer { id: passT; interval: 1; onTriggered: pane.passStep() }
        function passStep() {
            if (pane.passAt < 0) return;
            var at = pane.passAt, line = pane.passLine, len = edit.length, until = Date.now() + 4, right = len === pane.textLen;
            while (right && at < len) {
                var t = edit.getText(at, Math.min(len, at + 8192)), m = t.match(/\S+/g);
                if (m) pane.passWords += m.length - (pane.passInWord && /^\S/.test(t) ? 1 : 0);
                pane.passInWord = /\S/.test(t.charAt(t.length - 1));
                for (var i = t.indexOf("\n"); i >= 0 && right; i = t.indexOf("\n", i + 1)) right = ++line < pane.lineCount && pane.startOf(line) === at + i + 1;
                at += t.length;
                if (Date.now() >= until) break;
            }
            if (right && at < len) { pane.passAt = at; pane.passLine = line; passT.restart(); return; }
            pane.passAt = -1;
            if (right && line === pane.lineCount - 1) { pane.wordCount = pane.passWords; return; }
            console.warn("[Editor] the line numbers were out of step, read again");
            pane.rebuildLines(); pane.resetStates(); pane.updateRows(); pane.countSoon();
        }
        Timer { id: findRefresh; interval: pane.large ? 800 : 200; onTriggered: { var keep = win.matchAt; win.runFind(false); if (keep >= 0 && keep < win.matches.length) win.matchAt = keep; } }
        // the Markdown preview is drawn anew in a pause, not for every key; from a very long text its first part
        property string mdText: ""
        Timer { id: mdT; interval: 250 + Math.min(edit.length, 300000) / 300; onTriggered: pane.renderMd() }
        function renderMd() {
            if (!mdFace.visible) return;
            var more = edit.length > 300000;
            pane.mdText = Syn.safeMarkdown(more ? pane.part(0, 300000) + "\n\n---\n\n" + qsTr("The preview ends here: the text is too long to show all of it.") : edit.text);
        }
        function resetStates() { pane.states = [""]; pane.statesTo = 0; pane.statesWere = 0; }
        // highlighting state is worked out line by line from the top; a far jump does it a slice per frame (D3),
        // so the shell never stalls: rows past the slice show uncoloured for a frame or two, then catch up
        property double stepUntil: 0          // each pass works at most ~8 ms, then yields a frame (0 = this one has)
        function stateAt(k) {
            if (!pane.highlighting) return "";
            var lang = pane.lang;
            var multi = ["py", "js", "c", "rust", "go", "css", "html", "md", "sql", "json"].indexOf(lang) >= 0;
            if (!multi) return "";
            var st = pane.states, j = pane.statesTo;
            if (j >= k) return st[k] || "";
            while (j < k && pane.stepUntil > 0) {
                var to = Math.min(k, j + 64), ls = edit.getText(pane.startOf(j), pane.endOf(to - 1)).split("\n");
                for (var i = 0; j < to; i++) {
                    var end = Syn.step(ls[i] || "", lang, st[j] || ""), same = end === st[j + 1];
                    st[++j] = end;
                    if (same && j > pane.statesFrom && j < pane.statesWere) { j = pane.statesWere; break; }
                }
                if (j >= pane.statesWere) pane.statesWere = 0;
                if (Date.now() > pane.stepUntil) pane.stepUntil = 0;
            }
            pane.statesTo = j;
            pane.statesFrom = Math.max(pane.statesFrom, j);      // up to here they are new, and the old ones do not follow from them
            if (j < k) { statesMoreT.restart(); return null; }
            return st[k] || "";
        }
        // a line in colour. The ones on the screen are kept, so that a key colours one line and not all of them
        property var painted: ({})           // state + line → its coloured text …
        property var paintedAs: []           // … in this language, these colours and this tab width
        property int paintedSize: 0
        function coloured(k, state) {
            var as = pane.paintedAs, tw = win.prefs.tabWidth, t = pane.lineText(k), key = state + "\n" + t;
            if (as[0] !== pane.lang || as[1] !== win.pal || as[2] !== tw || pane.paintedSize > 400000) { pane.painted = {}; pane.paintedAs = [pane.lang, win.pal, tw]; pane.paintedSize = 0; }
            var h = pane.painted[key];
            if (h === undefined) { h = Syn.html(t, pane.lang, state, win.pal, tw); pane.painted[key] = h; pane.paintedSize += key.length + h.length; }
            return h;
        }
        // ── what is on screen: line numbers, coloured text, current line, matches, brackets ──
        property var rows: []
        function updateRows() {
            if (!pane.visible && pane.rows.length) return;
            if (edit.length !== pane.textLen) return;            // changed a moment ago and the view scrolls: onEdited is next
            var top = flick.contentY - edit.y, bot = top + flick.height + pane.lineH;
            var p0 = edit.positionAt(0, Math.max(edit.topPadding + 1, top));      // inside the text: a point above it takes TextEdit 2 ms per MB
            var l = pane.lineOf(p0), out = [], hl = pane.highlighting, old = pane.rows, o0 = old.length ? old[0].n : 0, same = 0;
            pane.stepUntil = Date.now() + 8;
            for (; l < pane.lineCount && out.length < rowPool.count; l++) {
                var r = edit.positionToRectangle(pane.startOf(l));
                if (r.y > bot) break;
                // a row that is as it was keeps its object: then nothing about it is worked out or laid out again
                var html = hl ? pane.coloured(l, pane.stateAt(l) || "") : "", was = old[l + 1 - o0];
                if (was && was.n === l + 1 && was.y === r.y && was.html === html) { if (old[out.length] === was) same++; out.push(was); }
                else out.push({ n: l + 1, y: r.y, html: html });
            }
            if (same !== out.length || out.length !== old.length) pane.rows = out;
            pane.rowCount = out.length;
            pane.paintMatches();
            pane.paintBrackets();
        }
        Timer { id: rowsT; interval: 16; onTriggered: pane.updateRows() }
        Timer { id: statesMoreT; interval: 1; onTriggered: pane.updateRows() }
        onVisibleChanged: if (visible) Qt.callLater(pane.updateRows)
        Connections {
            target: win
            function onPrefsChanged() { rowsT.restart(); }
        }
        property var matchRects: []
        function paintMatches() {
            if (!win.findOn || !win.matches.length || !pane.visible) { if (pane.matchRects.length) pane.matchRects = []; return; }
            var top = flick.contentY - edit.y, bot = top + flick.height;
            var a = edit.positionAt(0, Math.max(edit.topPadding + 1, top)), b = edit.positionAt(flick.width + flick.contentX, bot) + 1;
            var ms = win.matches, lo = 0, hi = ms.length;
            while (lo < hi) { var mid = (lo + hi) >> 1; if (ms[mid][1] < a) lo = mid + 1; else hi = mid; }
            var out = [];
            for (var i = lo; i < ms.length && ms[i][0] <= b && out.length < 200; i++) {
                var r1 = edit.positionToRectangle(ms[i][0]), r2 = edit.positionToRectangle(ms[i][1]);
                var w = r2.y === r1.y ? Math.max(2, r2.x - r1.x) : Math.max(2, edit.width - edit.rightPadding - r1.x);
                out.push({ x: r1.x, y: r1.y, w: w, h: r1.height, cur: i === win.matchAt });
            }
            pane.matchRects = out;
        }
        property var bracketRects: []
        function paintBrackets() {
            if (!win.prefs.brackets || !pane.visible) { if (pane.bracketRects.length) pane.bracketRects = []; return; }
            var p = edit.cursorPosition, OPEN = "([{", CLOSE = ")]}", at = -1, ch = pane.charAt(p - 1);
            if (ch.length && (OPEN + CLOSE).indexOf(ch) >= 0) at = p - 1;
            else { ch = pane.charAt(p); if (ch.length && (OPEN + CLOSE).indexOf(ch) >= 0) at = p; }
            if (at < 0) { if (pane.bracketRects.length) pane.bracketRects = []; return; }
            // from the bracket on (or back), 4096 characters at a time, 60000 at most
            var oi = OPEN.indexOf(ch), fwd = oi >= 0, mate = fwd ? CLOSE.charAt(oi) : OPEN.charAt(CLOSE.indexOf(ch));
            var re = new RegExp("[\\" + ch + "\\" + mate + "]", "g"), depth = 0, j = -1, len = edit.length;
            for (var n = 0; n < 60000 && j < 0; n += 4096) {
                var from = fwd ? at + n : Math.max(0, at + 1 - n - 4096), to = fwd ? Math.min(len, at + n + 4096) : at + 1 - n;
                if (from >= to) break;
                var t = pane.part(from, to), hits = [], m;
                re.lastIndex = 0;
                while ((m = re.exec(t)) !== null) hits.push(m.index);
                if (!fwd) hits.reverse();
                for (var h = 0; h < hits.length && j < 0; h++) { depth += t.charAt(hits[h]) === ch ? 1 : -1; if (depth === 0) j = from + hits[h]; }
            }
            var out = [];
            [at, j].forEach(function (pos) {
                if (pos < 0) return;
                var r = edit.positionToRectangle(pos), r2 = edit.positionToRectangle(pos + 1);
                out.push({ x: r.x, y: r.y, w: Math.max(pane.charW, r2.y === r.y ? r2.x - r.x : pane.charW), h: r.height, bad: j < 0 });
            });
            pane.bracketRects = out;
        }

        // ── the editing commands ──
        function indentUnit() { if (!win.prefs.spaces) return "\t"; var s = ""; for (var i = 0; i < win.prefs.tabWidth; i++) s += " "; return s; }
        function lineRange() {
            var a = pane.lineOf(edit.selectionStart), e = edit.selectionEnd;
            var b = pane.lineOf(e);
            if (b > a && e === pane.startOf(b)) b--;          // a selection that ends at a line's start does not take that line
            return [a, b];
        }
        function blockSpan(a, b) { return [pane.startOf(a), pane.endOf(b)]; }
        function replaceRange(a, b, s) {
            if (pane.readOnly) return;
            var cur = pane.part(a, b);
            if (cur === s) return;
            // one remove + one insert: the smallest change that turns the old text into the new one
            var pre = 0, n = Math.min(cur.length, s.length);
            while (pre < n && cur.charCodeAt(pre) === s.charCodeAt(pre)) pre++;
            var suf = 0;
            while (suf < n - pre && cur.charCodeAt(cur.length - 1 - suf) === s.charCodeAt(s.length - 1 - suf)) suf++;
            var ra = a + pre, rb = b - suf, ins = s.substring(pre, s.length - suf);
            if (rb > ra) pane.cutOut(ra, rb);
            if (ins.length) pane.put(ra, ins);
        }
        function mapLines(fn, keepSel) {
            if (pane.readOnly) return;
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]);
            var block = pane.part(sp[0], sp[1]);
            var raw = block.split(/(\n|\u2028|\u2029)/), ls = [], seps = [];
            for (var i = 0; i < raw.length; i += 2) {
                ls.push(raw[i]);
                if (i + 1 < raw.length) seps.push(raw[i + 1]);
            }
            var out = fn(ls);
            var nb = out.length ? out[0] : "";
            for (var j = 1; j < out.length; j++) nb += (j - 1 < seps.length ? seps[j - 1] : "\n") + out[j];
            var hadSel = edit.selectionStart !== edit.selectionEnd, fromEnd = sp[1] - edit.cursorPosition;
            pane.replaceRange(sp[0], sp[1], nb);
            // like VS Code / Sublime: a selection stays selected; a bare caret stays a caret where it was in the line
            if (hadSel && keepSel !== false) edit.select(sp[0], sp[0] + nb.length);
            else edit.cursorPosition = Math.max(sp[0], sp[0] + nb.length - fromEnd);
        }
        function indentLines(dir) {
            var u = pane.indentUnit(), tw = win.prefs.tabWidth;
            pane.mapLines(function (ls) {
                return ls.map(function (l) {
                    if (dir > 0) return l.length ? u + l : l;
                    if (l.charAt(0) === "\t") return l.substring(1);
                    var k = 0; while (k < tw && l.charAt(k) === " ") k++;
                    return l.substring(k);
                });
            });
        }
        function toggleComment() {
            var mk = Syn.commentMark(pane.lang), bm = Syn.blockMarks(pane.lang);
            if (!mk.length && !bm) return;
            if (!mk.length) {
                // block comment languages (CSS, HTML): wrap or unwrap the selected lines
                pane.mapLines(function (ls) {
                    var all = ls.join("\n"), t = all.trim();
                    if (t.indexOf(bm[0]) === 0 && t.lastIndexOf(bm[1]) === t.length - bm[1].length)
                        return all.replace(bm[0] + " ", "").replace(bm[0], "").replace(new RegExp("\\s?" + bm[1].replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "(?![\\s\\S]*" + bm[1].replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ")"), "").split("\n");
                    return (bm[0] + " " + all + " " + bm[1]).split("\n");
                });
                return;
            }
            pane.mapLines(function (ls) {
                var nonEmpty = ls.filter(function (l) { return l.trim().length; });
                var all = nonEmpty.length && nonEmpty.every(function (l) { return l.trim().indexOf(mk) === 0; });
                var ind = 1e9;
                nonEmpty.forEach(function (l) { ind = Math.min(ind, l.length - l.replace(/^\s+/, "").length); });
                if (ind === 1e9) ind = 0;
                return ls.map(function (l) {
                    if (!l.trim().length) return l;
                    if (all) { var i = l.indexOf(mk); return l.substring(0, i) + l.substring(i + mk.length).replace(/^ /, ""); }
                    return l.substring(0, ind) + mk + " " + l.substring(ind);
                });
            });
        }
        function duplicateLines() {
            if (pane.readOnly) return;
            if (edit.selectionStart !== edit.selectionEnd && edit.selectedText.indexOf("\n") < 0) { const s = pane.selectedText(), e = edit.selectionEnd; pane.put(e, s); edit.select(e, e + s.length); return; }
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]), block = pane.part(sp[0], sp[1]);
            var keep = edit.cursorPosition - sp[0];
            pane.put(sp[1], "\n" + block);
            edit.cursorPosition = sp[1] + 1 + Math.max(0, Math.min(block.length, keep));
        }
        function deleteLines() {
            if (pane.readOnly) return;
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]);
            var a = sp[0], b = sp[1];
            if (b < edit.length) b++; else if (a > 0) a--;
            pane.cutOut(a, b);
            edit.cursorPosition = Math.min(a, edit.length);
        }
        function moveLines(d) {
            if (pane.readOnly) return;
            const lr = pane.lineRange();
            if ((d < 0 && lr[0] === 0) || (d > 0 && lr[1] >= pane.lineCount - 1)) return;
            const s0 = edit.selectionStart - pane.startOf(lr[0]), s1 = edit.selectionEnd - pane.startOf(lr[0]);
            const a = d < 0 ? lr[0] - 1 : lr[0], b = d < 0 ? lr[1] : lr[1] + 1;
            const sp = pane.blockSpan(a, b), raw = pane.part(sp[0], sp[1]).split(/(\n|\u2028|\u2029)/);
            const ls = [], seps = [];
            for (let i = 0; i < raw.length; i += 2) {
                ls.push(raw[i]);
                if (i + 1 < raw.length) seps.push(raw[i + 1]);
            }
            if (d < 0) ls.push(ls.shift()); else ls.unshift(ls.pop());
            let nb = ls.length ? ls[0] : "";
            for (let j = 1; j < ls.length; j++) nb += (j - 1 < seps.length ? seps[j - 1] : "\n") + ls[j];
            pane.replaceRange(sp[0], sp[1], nb);
            const ns = pane.startOf(lr[0] + d);
            edit.select(ns + s0, ns + s1);
        }
        function rewrite(kind) {                       // not `transform`: every Item has a property of that name, and the menu called that
            if (pane.readOnly) return;
            if (["upper", "lower", "title"].indexOf(kind) >= 0) {
                var a = edit.selectionStart, b = edit.selectionEnd;
                if (a === b) { var lr = pane.lineRange(); var sp = pane.blockSpan(lr[0], lr[1]); a = sp[0]; b = sp[1]; }
                var t = pane.part(a, b);
                var n = kind === "upper" ? t.toUpperCase() : kind === "lower" ? t.toLowerCase() : t.toLowerCase().replace(/(^|[\s\-_(\["'])(\S)/g, function (m, p1, p2) { return p1 + p2.toUpperCase(); });
                pane.replaceRange(a, b, n);
                edit.select(a, a + n.length);
                return;
            }
            var whole = edit.selectionStart === edit.selectionEnd;
            if (whole) edit.select(0, edit.length);
            pane.mapLines(function (ls) {
                if (kind === "sort") return ls.slice().sort(function (x, y) { return x.localeCompare(y); });
                if (kind === "rsort") return ls.slice().sort(function (x, y) { return y.localeCompare(x); });
                if (kind === "uniq") { var seen = {}; return ls.filter(function (l) { if (seen[l]) return false; seen[l] = true; return true; }); }
                if (kind === "trim") return ls.map(function (l) { return l.replace(/[ \t]+$/, ""); });
                return ls;
            }, !whole);
            if (whole) edit.cursorPosition = 0;
        }
        function convertIndent(toSpaces) {
            var tw = win.prefs.tabWidth, u = "";
            for (var i = 0; i < tw; i++) u += " ";
            var keep = edit.cursorPosition;
            edit.select(0, edit.length);
            pane.mapLines(function (ls) {
                return ls.map(function (l) {
                    var m = /^[ \t]*/.exec(l)[0], col = 0;
                    for (var k = 0; k < m.length; k++) col += m.charAt(k) === "\t" ? tw - (col % tw) : 1;
                    var lead = toSpaces ? Array(col + 1).join(" ") : Array(Math.floor(col / tw) + 1).join("\t") + Array(col % tw + 1).join(" ");
                    return lead + l.substring(m.length);
                });
            }, false);
            edit.cursorPosition = Math.min(keep, edit.length);
            win.setPref("spaces", toSpaces);
        }
        function insertAtCaret(s) {
            if (pane.readOnly) return;
            if (edit.selectionStart !== edit.selectionEnd) pane.cutOut(edit.selectionStart, edit.selectionEnd);
            pane.put(edit.cursorPosition, s);
        }
        function newline() {
            var p = edit.cursorPosition, l = pane.lineOf(p);
            var before = pane.part(pane.startOf(l), p);
            var ind = win.prefs.autoIndent ? /^[ \t]*/.exec(before)[0] : "";
            var t = before.replace(/\s+$/, ""), nxt = pane.charAt(p);
            var opens = /[{\[(]$/.test(t) || (pane.lang === "py" && /:$/.test(t)) || (pane.lang === "yaml" && /:$/.test(t));
            if (win.prefs.autoIndent && opens) {
                if ("}])".indexOf(nxt) >= 0 && "{[(".indexOf(t.charAt(t.length - 1)) >= 0) {
                    pane.put(p, "\n" + ind + pane.indentUnit() + "\n" + ind);
                    edit.cursorPosition = p + 1 + ind.length + pane.indentUnit().length;
                    return;
                }
                ind += pane.indentUnit();
            }
            pane.insertAtCaret("\n" + ind);
        }
        function smartHome(shift) {
            var p = edit.cursorPosition, l = pane.lineOf(p), s = pane.startOf(l);
            var lead = /^[ \t]*/.exec(pane.lineText(l))[0].length;
            var target = p === s + lead ? s : s + lead;
            if (shift) { var anchor = edit.selectionStart === p ? edit.selectionEnd : edit.selectionStart; edit.select(anchor, target); edit.cursorPosition = target; edit.moveCursorSelection(target); }
            else edit.cursorPosition = target;
        }
        function editKey(ev) {
            var k = ev.key, m = ev.modifiers, ctrl = (m & Qt.ControlModifier) !== 0, shift = (m & Qt.ShiftModifier) !== 0, alt = (m & Qt.AltModifier) !== 0;
            if (win.onKey(k, m, ev.text)) return true;
            if (ev.matches(StandardKey.Undo)) { pane.undo(); return true; }
            if (ev.matches(StandardKey.Redo)) { pane.redo(); return true; }
            if (ctrl && !alt && k === Qt.Key_Slash) { pane.toggleComment(); return true; }
            if (ctrl && !shift && k === Qt.Key_D) { pane.duplicateLines(); return true; }
            if (ctrl && shift && k === Qt.Key_K) { pane.deleteLines(); return true; }
            if (ctrl && !shift && k === Qt.Key_BracketRight) { pane.indentLines(1); return true; }
            if (ctrl && !shift && k === Qt.Key_BracketLeft) { pane.indentLines(-1); return true; }
            if (ctrl && shift && k === Qt.Key_Z) { pane.redo(); return true; }
            if (ctrl && k === Qt.Key_Y) { pane.redo(); return true; }
            if (ctrl && !shift && k === Qt.Key_L) { var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]); edit.select(sp[0], Math.min(edit.length, sp[1] + 1)); return true; }
            if (alt && !ctrl && (k === Qt.Key_Up || k === Qt.Key_Down)) {
                if (shift && pane.readOnly) { }
                else if (shift) { var lr2 = pane.lineRange(), sp2 = pane.blockSpan(lr2[0], lr2[1]), blk = pane.part(sp2[0], sp2[1]); pane.put(sp2[0], blk + "\n"); if (k === Qt.Key_Down) edit.select(sp2[1] + 1, sp2[1] + 1 + blk.length); }
                else pane.moveLines(k === Qt.Key_Up ? -1 : 1);
                return true;
            }
            if (pane.waiting && ev.text.length) pane.peekOnly();
            if (pane.readOnly) return false;
            if (k === Qt.Key_Tab && !ctrl) {
                if (pane.lineOf(edit.selectionStart) !== pane.lineOf(edit.selectionEnd)) { pane.indentLines(1); return true; }
                if (win.prefs.spaces) { var col = (pane.lineCol().match(/(\d+)$/) || [0, 1])[1] - 1; var n = win.prefs.tabWidth - (col % win.prefs.tabWidth); pane.insertAtCaret(Array(n + 1).join(" ")); return true; }
                pane.insertAtCaret("\t"); return true;
            }
            if (k === Qt.Key_Backtab) { pane.indentLines(-1); return true; }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !ctrl && !alt) { pane.newline(); return true; }
            if (k === Qt.Key_Home && !ctrl) { pane.smartHome(shift); return true; }
            if (k === Qt.Key_Backspace && !ctrl && edit.selectionStart === edit.selectionEnd && win.prefs.autoClose) {
                var p = edit.cursorPosition, a = pane.charAt(p - 1), b = pane.charAt(p);
                if ((a === "(" && b === ")") || (a === "[" && b === "]") || (a === "{" && b === "}") || (a === "\"" && b === "\"") || (a === "'" && b === "'")) { pane.cutOut(p - 1, p + 1); return true; }
                // a run of indent spaces goes back one indent at a time
                if (win.prefs.spaces && a === " ") {
                    var l = pane.lineOf(p), before = pane.part(pane.startOf(l), p);
                    if (/^ +$/.test(before)) { var cut = ((before.length - 1) % win.prefs.tabWidth) + 1; pane.cutOut(p - cut, p); return true; }
                }
                return false;
            }
            if (win.prefs.autoClose && !ctrl && ev.text.length === 1) {
                var t = ev.text, pairs = { "(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`" };
                var nx = pane.charAt(edit.cursorPosition), pv = pane.charAt(edit.cursorPosition - 1);
                if (")]}\"'`".indexOf(t) >= 0 && nx === t && edit.selectionStart === edit.selectionEnd) { edit.cursorPosition++; return true; }
                if (pairs[t] !== undefined) {
                    if ((t === "'" || t === "`") && (/\w/.test(pv) || pane.lang === "plain" || pane.lang === "md")) return false;
                    if (t === "\"" && /\w/.test(pv)) return false;
                    if (edit.selectionStart !== edit.selectionEnd) { const s0 = edit.selectionStart, s1 = edit.selectionEnd, inner = pane.selectedText(); pane.replaceRange(s0, s1, t + inner + pairs[t]); edit.select(s0 + 1, s1 + 1); return true; }
                    if (nx.length && /\w/.test(nx)) return false;
                    var at = edit.cursorPosition;
                    pane.put(at, t + pairs[t]);
                    edit.cursorPosition = at + 1;
                    return true;
                }
            }
            return false;
        }

        // ── the file on disk changed (inotify through FileView; nothing is read until asked) ──
        FileView {
            id: watch
            path: ""
            preload: false
            watchChanges: pane.path.length > 0
            printErrors: false
            onFileChanged: diskT.restart()
        }
        Timer { id: diskT; interval: pane.large ? 2000 : 350; onTriggered: pane.checkDisk() }   // a long log that keeps growing is not read again three times a second

        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s2

            // a banner about this file (only when there is something to say)
            Rectangle { property color swaInk: Theme.mxBleed ? "transparent" : Theme.swaSheetInk; SwaPool { worn: false }
                visible: pane.shownBanner.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: Theme.r1
                color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                border.width: Theme.hair
                border.color: Theme.mxBleed ? "transparent" : pane.bannerWarn ? Theme.swaWarnMi : Theme.swaSeamInk
                BoardFrame { anchors.fill: parent; pool: false; level: pane.bannerWarn ? 1 : 0 }      // T-0218: warm when the file needs an answer
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s2
                    spacing: Theme.s3
                    NyxIcon { name: pane.shownBanner === "readonly" ? "lock" : pane.shownBanner === "peek" || pane.shownBanner === "large" || pane.shownBanner === "latin" || pane.shownBanner === "mixed" ? "info" : "warn"; size: 16
                              color: pane.bannerWarn ? Theme.swaWarnMi : Theme.swaAccInk }
                    Text { textFormat: Text.PlainText;
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap; maximumLineCount: 2          // two lines in a narrow window, so the words are whole
                        elide: Text.ElideRight
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        renderType: Theme.textCrisp
                        text: pane.shownBanner === "peek" ? qsTr("A long file (%1 MB): this is its first part, to read. Typing in all of it can be slow.").arg(pane.peekMb)
                            : pane.shownBanner === "changed" ? qsTr("Another program changed this file. Your version is unsaved.")
                            : pane.shownBanner === "gone" ? qsTr("This file was moved or deleted outside the editor. Your text is still here.")
                            : pane.shownBanner === "unread" ? (qsTr("This file could not be read.") + (pane.bannerErr.length ? " " + pane.bannerErr : ""))
                            : pane.shownBanner === "unkept" ? ((pane.path.length ? qsTr("Your unsaved changes could not be read back.") : qsTr("This tab's kept text could not be read.")) + (pane.bannerErr.length ? " " + pane.bannerErr : ""))
                            : pane.shownBanner === "canread" ? qsTr("The file can be read now. Your text here was not replaced.")
                            : pane.shownBanner === "recovered" ? qsTr("Unsaved text brought back from an earlier session.")
                            : pane.shownBanner === "error" ? (pane.bannerErr.length ? pane.bannerErr : qsTr("“%1” could not be read again.").arg(pane.title))
                            : pane.shownBanner === "savefail" ? (pane.bannerErr.length ? pane.bannerErr : qsTr("“%1” could not be saved.").arg(pane.title))
                            : pane.shownBanner === "readonly" ? qsTr("You can't change this file (it is read-only). Save a copy to keep your edits.")
                            : pane.shownBanner === "latin" ? qsTr("Opened as Western (Latin-1) because it isn't UTF-8. It is saved the same way.")
                            : pane.shownBanner === "mixed" ? qsTr("This file mixed Windows and Linux line endings. It will be saved with %1.").arg(pane.eol.toUpperCase())
                            : pane.shownBanner === "large" ? qsTr("A large file: colours are off so typing stays fast.") : ""
                    }
                    // the tab stays dirty until the reload truly answers with theirs (loadText clears it then)
                    Tool { visible: pane.shownBanner === "changed"; mark: qsTr("Load theirs"); onTapped: { autoSaveT.stop(); pane.reload(true); } }
                    Tool { visible: pane.shownBanner === "changed"; mark: qsTr("Keep mine"); onTapped: pane.keepMine() }
                    Tool { visible: pane.shownBanner === "gone" || pane.shownBanner === "readonly" || pane.shownBanner === "unread" || pane.shownBanner === "canread"; mark: qsTr("Save as…"); onTapped: pane.save(true, null) }
                    Tool { visible: pane.shownBanner === "gone"; mark: qsTr("Save again"); onTapped: pane.writeTo(pane.path, false, null, true) }
                    Tool { visible: pane.shownBanner === "unread" || pane.shownBanner === "error"; mark: qsTr("Try again"); onTapped: pane.reload() }
                    Tool { visible: pane.unrestored && (pane.shownBanner === "unread" || pane.shownBanner === "unkept"); mark: pane.shownBanner === "unread" ? qsTr("Try the kept text") : qsTr("Try again"); onTapped: pane.retryRestore() }
                    Tool { visible: pane.shownBanner === "canread"; mark: qsTr("Open it beside"); onTapped: win.openFileBeside(pane) }
                    Tool { visible: pane.shownBanner === "savefail"; mark: qsTr("Try again"); onTapped: pane.save(false, null) }
                    Tool { visible: pane.shownBanner === "peek"; mark: qsTr("Open all of it"); tip: qsTr("This can take a few seconds"); onTapped: pane.openAll() }
                    Tool { visible: pane.shownBanner !== "peek"; icon: "x"; tip: qsTr("Dismiss"); onTapped: pane.banner = "" }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3

                // the text well
                RoseFace {
                    plain: true; asWell: true; roseRadius: Theme.rPlate; poolA: 0.22; edgeInk: edit.activeFocus ? Theme.soften(Theme.swaRoseLavender, 0.45) : "transparent"
                    id: well
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.r2
                    color: Theme.swaSurface
                    border.width: Theme.hair
                    border.color: edit.activeFocus ? Theme.swaLitLook[4] : Theme.swaSeamInk
                    clip: true

                    // line numbers
                    Item {
                        id: gutter
                        visible: win.prefs.lineNumbers
                        x: 0; y: 0
                        width: pane.gutterW
                        height: parent.height
                        clip: true
                        Rectangle { anchors.right: parent.right; width: Theme.hair; height: parent.height; color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk }
                        Repeater {
                            model: pane.rows.length
                            delegate: Text { textFormat: Text.PlainText;
                                id: gnum
                                required property int index
                                readonly property var row: pane.rows[gnum.index] || null
                                visible: !!gnum.row
                                x: 0
                                width: pane.gutterW - Theme.s3
                                y: gnum.row ? Theme.px(gnum.row.y + edit.y - flick.contentY + (pane.lineH - fmG.height) / 2) : 0
                                horizontalAlignment: Text.AlignRight
                                text: gnum.row ? String(gnum.row.n) : ""
                                color: gnum.row && gnum.row.n - 1 === pane.lineOf(edit.cursorPosition) ? Theme.swaTextValue : Theme.swaTextLabel
                                font.family: Theme.fNum
                                font.pixelSize: Math.max(9, win.prefs.fontSize - 2)
                                renderType: Theme.textCrisp
                            }
                        }
                    }

                    Flickable {
                        id: flick
                        anchors.fill: parent
                        anchors.leftMargin: gutter.visible ? pane.gutterW : 0
                        contentWidth: win.prefs.wrap ? width : Math.max(width, edit.contentWidth + edit.leftPadding + edit.rightPadding + pane.charW * 4)
                        contentHeight: Theme.px(Math.max(height, edit.contentHeight + edit.topPadding + edit.bottomPadding + height * 0.4))
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: win.prefs.wrap ? Flickable.VerticalFlick : Flickable.HorizontalAndVerticalFlick
                        clip: true
                        interactive: false               // wheel + scrollbars move it; a drag selects text, as everywhere
                        onContentYChanged: pane.updateRows()
                        onHeightChanged: rowsT.restart()
                        onWidthChanged: rowsT.restart()
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad   // touchpad swipes scroll too
                            acceptedModifiers: Qt.NoModifier | Qt.ShiftModifier
                            onWheel: function (ev) {
                                var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y,
                                    dx = ev.pixelDelta.x !== 0 ? ev.pixelDelta.x : ev.angleDelta.x;
                                if (ev.modifiers & Qt.ShiftModifier) { dx = dy; dy = 0; }
                                flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, flick.contentY - dy));
                                if (!win.prefs.wrap) flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, flick.contentX - dx));
                            }
                        }
                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            acceptedModifiers: Qt.ControlModifier
                            property real acc: 0      // a touchpad sends many small deltas: one step per wheel notch (120)
                            onWheel: function (ev) { acc += ev.angleDelta.y; if (Math.abs(acc) < 120) return; var up = acc > 0; acc = 0;
                                win.setPref("fontSize", Math.max(8, Math.min(40, win.prefs.fontSize + (up ? 1 : -1)))); }
                        }

                        // the current line
                        Rectangle {
                            visible: win.prefs.currentLine && edit.selectionStart === edit.selectionEnd
                            x: 0
                            width: flick.contentWidth
                            y: edit.y + edit.cursorRectangle.y
                            height: edit.cursorRectangle.height
                            color: Theme.mxBleed ? "#000000" : Theme.swaTextValue
                            opacity: Theme.mxBleed ? 0.55 : Theme.aWash
                            // bleed: the line deepens and the light stands at its start
                            Rectangle { visible: Theme.mxBleed; x: pane.gutterW > 0 ? 2 : 0; y: 2; width: 1.5; height: parent.height - 4; radius: 0.75; color: Theme.swaW }
                        }
                        // find matches
                        Repeater {
                            model: pane.matchRects
                            delegate: Rectangle {
                                required property var modelData
                                x: edit.x + modelData.x - 1; y: edit.y + modelData.y
                                width: modelData.w + 2; height: modelData.h
                                radius: 2
                                // the current match is the selection too: a copper ring, so the word stays readable
                                color: modelData.cur ? "transparent" : Qt.rgba(Theme.swaGold.r, Theme.swaGold.g, Theme.swaGold.b, 0.26)
                                border.width: modelData.cur ? Math.max(1, Theme.hair) : 0
                                border.color: Theme.mxBleed ? "transparent" : Theme.swaWeave
                            }
                        }
                        // matching brackets
                        Repeater {
                            model: pane.bracketRects
                            delegate: Rectangle {
                                required property var modelData
                                x: edit.x + modelData.x; y: edit.y + modelData.y
                                width: modelData.w; height: modelData.h
                                radius: 2
                                color: "transparent"
                                border.width: 1
                                border.color: modelData.bad ? Theme.swaDangerMi : Theme.swaAccInk
                            }
                        }
                        // the coloured copy of the visible lines, exactly under the text being edited
                        Item {
                            id: tint
                            visible: pane.highlighting
                            x: edit.x + edit.leftPadding
                            y: edit.y
                            width: edit.width - edit.leftPadding - edit.rightPadding
                            Repeater {
                                id: rowPool
                                model: 400
                                delegate: Text {
                                    id: hl
                                    required property int index
                                    readonly property var row: pane.highlighting ? (pane.rows[hl.index] || null) : null
                                    visible: !!hl.row
                                    y: hl.row ? hl.row.y : 0
                                    width: tint.width
                                    textFormat: Text.RichText
                                    wrapMode: win.prefs.wrap ? Text.WrapAtWordBoundaryOrAnywhere : Text.NoWrap
                                    text: hl.row ? '<div style="white-space:' + (win.prefs.wrap ? "pre-wrap" : "pre") + '">' + hl.row.html + "</div>" : ""
                                    font.family: Theme.fNum
                                    font.pixelSize: win.prefs.fontSize
                                    color: Theme.swaTextValue
                                    renderType: Theme.textCrisp   // the same pipeline as the text under it (edit), so the colours sit exactly on its glyphs
                                }
                            }
                        }

                        TextEdit {
                            id: edit
                            renderType: Theme.textCrisp
                            x: 0
                            y: 0
                            width: win.prefs.wrap ? flick.width : Math.max(flick.width, contentWidth + leftPadding + rightPadding + pane.charW * 2)
                            leftPadding: Theme.s3
                            rightPadding: Theme.s3
                            topPadding: Theme.s2
                            bottomPadding: Theme.s2
                            textFormat: TextEdit.PlainText
                            wrapMode: win.prefs.wrap ? TextEdit.WrapAtWordBoundaryOrAnywhere : TextEdit.NoWrap
                            font.family: Theme.fNum
                            font.pixelSize: win.prefs.fontSize
                            tabStopDistance: pane.charW * win.prefs.tabWidth
                            color: pane.highlighting ? "transparent" : Theme.swaTextValue
                            selectedTextColor: pane.highlighting ? "transparent" : Theme.swaTextValue
                            selectionColor: Qt.rgba(Theme.swaAccInk.r, Theme.swaAccInk.g, Theme.swaAccInk.b, 0.30)
                            cursorDelegate: Rectangle {
                                width: 2
                                color: Theme.swaAccInk
                                visible: edit.activeFocus
                                SequentialAnimation on opacity {
                                    running: edit.activeFocus && !pane.loading
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 1; duration: 0 }
                                    PauseAnimation { duration: 530 }
                                    NumberAnimation { to: 0; duration: 0 }
                                    PauseAnimation { duration: 530 }
                                }
                            }
                            selectByMouse: true
                            persistentSelection: true
                            readOnly: pane.readOnly
                            onTextChanged: pane.onEdited()
                            onCursorPositionChanged: pane.moved()
                            onSelectionStartChanged: pane.moved()
                            onSelectionEndChanged: pane.moved()
                            onCursorRectangleChanged: {
                                var r = edit.cursorRectangle;
                                if (r.y + edit.y < flick.contentY) flick.contentY = Math.max(0, r.y + edit.y - pane.lineH * 0.5);
                                else if (r.y + r.height + edit.y > flick.contentY + flick.height) flick.contentY = r.y + r.height + edit.y - flick.height + pane.lineH * 0.5;
                                if (!win.prefs.wrap) {
                                    if (r.x < flick.contentX + pane.charW) flick.contentX = Math.max(0, r.x - pane.charW * 8);
                                    else if (r.x > flick.contentX + flick.width - pane.charW * 2) flick.contentX = r.x - flick.width + pane.charW * 8;
                                }
                                pane.paintBrackets();
                            }
                            Keys.onPressed: function (ev) { ev.accepted = pane.editKey(ev); }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: function (ep) {
                                    var g = edit.mapToItem(null, ep.position.x, ep.position.y);
                                    if (edit.selectionStart === edit.selectionEnd) edit.cursorPosition = edit.positionAt(ep.position.x, ep.position.y);
                                    Menu.openAtPointer(win.editRows(pane), null, pane.title, win.x + g.x, win.y + g.y);
                                }
                            }
                        }
                    }
                    ScrollRail { flick: flick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }

                // Markdown preview
                RoseFace {
                    id: mdFace
                    onVisibleChanged: if (visible) pane.renderMd()
                    plain: true; asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
                    visible: win.prefs.preview && pane.lang === "md"
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.round(pane.width * 0.44)
                    radius: Theme.r2
                    color: Theme.swaSheetInk
                    border.width: Theme.hair
                    border.color: Theme.swaSeamInk
                    clip: true
                    AppCap {         // T-0218: a page to read, so no frame round it: its name and the wine line over it
                        id: prevCap
                        visible: Theme.mxBleed
                        ruled: true
                        label: qsTr("Preview")
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                        anchors.topMargin: Theme.highContrast ? Theme.s4 : 0          // clear of the page's own outline
                        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s5
                    }
                    Flickable {
                        id: prevFlick
                        anchors.fill: parent
                        anchors.margins: Theme.s5
                        anchors.topMargin: prevCap.visible ? prevCap.anchors.topMargin + prevCap.height + Theme.s4 : Theme.s5
                        contentHeight: prevText.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        Text {
                            id: prevText
                            width: prevFlick.width
                            textFormat: Text.MarkdownText
                            wrapMode: Text.WordWrap
                            text: pane.mdText   // plaintext-ok: Syn.safeMarkdown turns raw HTML and pictures into text/links (Q-039f D1)
                            color: Theme.swaTextValue
                            linkColor: Theme.swaAccInk
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody + 1
                            renderType: Theme.textCrisp
                            onLinkActivated: function (l) { if (/^https?:/.test(l)) Quickshell.execDetached(["xdg-open", l]); }
                        }
                    }
                    ScrollRail { flick: prevFlick; anchors.right: parent.right; anchors.top: prevFlick.top; anchors.bottom: parent.bottom }
                }
            }
        }
    }

    // ══ SHEETS ══════════════════════════════════════════════════════════════════════════════════
    AskSheet { id: ask; anchors.fill: parent; z: 90 }
    PrintSheet { id: prn; anchors.fill: parent; z: 91; onPrinted: function (msg) { win.say(msg); } }

    // the keyboard-shortcut sheet
    Item {
        anchors.fill: parent
        visible: win.keysOpen
        z: 92
        Rectangle { anchors.fill: parent; color: Theme.swaVoid; opacity: 0.55 }
        TapHandler { onTapped: { win.keysOpen = false; if (win.cur) win.cur.takeFocus(); } }
        Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s8 * 2, 720)
            height: Math.min(parent.height - Theme.s8 * 2, keysCol.implicitHeight + keysFlick.anchors.topMargin + keysFlick.anchors.bottomMargin)
            radius: Theme.r3
            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
            TapHandler { }   // a click on the card does not close it
            BoardFrame { id: keysFrame; anchors.fill: parent; anchors.margins: Theme.s5; pool: false; title: qsTr("Keyboard shortcuts") }
            Flickable {
                id: keysFlick
                anchors.fill: parent
                anchors.margins: keysFrame.on ? Theme.s5 + Theme.s6 : Theme.s6
                anchors.topMargin: keysFrame.on ? Theme.s5 + keysFrame.inset + Theme.s3 : Theme.s6
                contentHeight: keysCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: keysCol
                    width: keysFlick.width
                    spacing: Theme.s2
                    Text { textFormat: Text.PlainText; visible: !Theme.mxBleed; text: qsTr("Keyboard shortcuts"); color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; renderType: Theme.textCrisp }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: keysFlick.width < 600 ? 1 : 2          // one column in the smallest window: no action is cut short, the sheet scrolls
                        columnSpacing: Theme.s6
                        rowSpacing: Theme.s1
                        Repeater {
                            model: [
                                ["Ctrl+N / Ctrl+T", qsTr("New tab")], ["Ctrl+O", qsTr("Open files")], ["Ctrl+S", qsTr("Save")], ["Ctrl+Shift+S", qsTr("Save as")],
                                ["Ctrl+Alt+S", qsTr("Save all")], ["Ctrl+W", qsTr("Close tab")], ["Ctrl+Shift+T", qsTr("Reopen closed tab")], ["Ctrl+Tab", qsTr("Next tab")],
                                ["Ctrl+1 … 9", qsTr("Go to tab")], ["Ctrl+Shift+PgUp/PgDn", qsTr("Move tab")], ["Ctrl+F", qsTr("Find")], ["Ctrl+H", qsTr("Replace")],
                                ["F3 / Shift+F3", qsTr("Next / previous match")], ["Ctrl+G", qsTr("Go to line")], ["Ctrl+/", qsTr("Toggle comment")], ["Ctrl+D", qsTr("Duplicate line")],
                                ["Ctrl+Shift+K", qsTr("Delete line")], ["Alt+↑ / Alt+↓", qsTr("Move lines")], ["Shift+Alt+↑/↓", qsTr("Copy lines up / down")], ["Tab / Shift+Tab", qsTr("Indent / outdent")],
                                ["Ctrl+] / Ctrl+[", qsTr("Indent / outdent")], ["Ctrl+L", qsTr("Select line")], ["Ctrl+Z / Ctrl+Shift+Z", qsTr("Undo / redo")], ["F5", qsTr("Insert date and time")],
                                ["Alt+Z", qsTr("Word wrap")], ["Ctrl+= / Ctrl+− / Ctrl+0", qsTr("Zoom")], ["Ctrl+P", qsTr("Print")], ["Esc", qsTr("Close find / this sheet")]
                            ]
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Text { textFormat: Text.PlainText; Layout.preferredWidth: 170; text: modelData[0]; color: Theme.swaAccInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                                Text { textFormat: Text.PlainText; Layout.fillWidth: true; text: modelData[1]; color: Theme.swaTextValue; elide: Text.ElideRight; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                            }
                        }
                    }
                }
            }
            ScrollRail { flick: keysFlick; anchors.right: parent.right; anchors.rightMargin: Theme.s5 + Theme.s1; anchors.top: keysFlick.top; anchors.bottom: keysFlick.bottom }
        }
    }
}
