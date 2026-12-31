pragma ComponentBehavior: Bound
// Nyxus Suxyn — NOTES. Glass app. Replaces GTK nyxus_notes.py.
//
// Same store: ~/.config/nyxus/notes, one plain text file per note, first line is the title. Nothing
// about a file changes: tags are `#words`, links are `[[Titles]]`, to-dos are the Sticky widget's own
// `- [ ] text @2026-12-02 !pin` lines, all read out of the text that is already there (NotesModel.js).
// The one thing kept beside the notes is the pin list, a dot-file an older app ignores.
//
//   rail      Library (All · Pinned · Tasks · Today's journal) · Folders · Tags — with counts
//   list      search across every note (words, "phrases", #tag, in:Folder, is:pinned|task|due) with the
//             hit in context · pinned first · Recent / A–Z
//   editor    Write · Split · Read with live rendering; real checkboxes; [[links]] and #tags you can click;
//             list continuation; due-day picker; find & replace; spell check; lock
//   tasks     one board for every `- [ ]` in every note (NotesTasks)
//   export    Markdown · plain text · PDF, or copy as Markdown / plain text
//
// Lock is a header, not encryption.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import "NotesModel.js" as NM
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Notes")
    iconName: "nyxus-notes"
    subtitleText: win.indexBad ? qsTr("Your notes can't be read right now.") : win.scope === "tasks" ? qsTr("Tasks")
                  : win.loadError.length ? qsTr("This note can't be read right now.")
                  : win.noteLocked
                    ? qsTr("Locked")
                    : (win.savedAt.length > 0
                       ? qsTr("Saved %1").arg(win.savedAt)
                       : (win.dirty ? qsTr("Unsaved")
                                    : (win.currentTitle.length > 0
                                       ? win.currentTitle : qsTr("notebook"))))
    open: Bus.notesOpen
    onDismissed: {
        win.flush();
        Bus.notesOpen = false;
    }

    implicitWidth: 960
    implicitHeight: 640
    minimumSize: Qt.size(640, 420)

    property var notes: []
    // T-0269: the last reading of the notes gave nothing that can be used. The title says so and it is tried again; notes read
    // before stay, and with none there is nothing to show: that is not an empty notebook
    property bool indexBad: false
    property string indexError: ""
    readonly property bool lost: (win.indexBad || win.indexError.length > 0) && win.notes.length === 0
    Timer { interval: 15000; repeat: true; running: (win.indexBad || win.indexError.length > 0) && Bus.notesOpen; onTriggered: win.refresh() }
    // notes last edited on each of the past seven days, today last (a note counts once, on the day of its latest edit)
    readonly property var weekCounts: {
        var out = [0, 0, 0, 0, 0, 0, 0], d0 = new Date(); d0.setHours(0, 0, 0, 0);
        var t0 = d0.getTime() / 1000;
        for (var i = 0; i < win.notes.length; i++) {
            var k = Math.floor(((win.notes[i].mtime || 0) - t0) / 86400);
            if (k >= -6 && k <= 0) out[6 + k]++;
        }
        return out;
    }
    readonly property int weekTotal: { var n = 0; for (var i = 0; i < 7; i++) n += win.weekCounts[i]; return n; }
    property string selectedPath: ""
    // T-0269: whose text the editor holds. Choosing a note clears it, and only that note's own text sets it again; until then
    // nothing is typed, changed or saved, so one note's words never land in another note's file.
    property string loadedPath: ""
    property string loadError: ""       // the chosen note could not be read, in words
    readonly property bool unread: win.loadError.length > 0 || win.loadedPath !== win.selectedPath
    readonly property bool shut: win.noteLocked || win.unread                    // its text is not to be used
    readonly property bool covered: win.noteLocked || win.loadError.length > 0   // something else stands in the page's place
    property string movingPath: ""      // a note on its way to another folder: that its file goes away is no news
    onSelectedPathChanged: { win.loadedPath = ""; win.loadError = ""; win.recovered = null; win.recoverFail = ""; win.slotNote = ""; win.settleRescued(); if (win.selectedPath.length) win.prepDraft(win.selectedPath);
                             win.undoRemove = null; win.mediaInfo = ({}); win.mediaKey = ""; win.viewing = ""; }
    Component.onCompleted: {
        win.runOp(["python3", win.io(), "draft-prep", win.spellPath()], function (j) { win.spellReady = !!(j && j.ok); });
        win.scanDrafts();
    }
    property string query: ""
    property string savedAt: ""
    property bool dirty: false
    readonly property bool unsavedWork: win.dirty || win.recovering !== "" || win.opBusy || win.opQueue.length > 0   // AppSlot: never let go with words not yet in the file
    property string saveError: ""
    property string saveErrorPath: ""      // which note path saveError belongs to (PRP-0552)
    property string savingPath: ""         // which note path the in-flight noteFile.setText() belongs to
    property string savingTitle: ""        // human-readable name of the note being saved
    readonly property bool curSaveError: win.saveError.length > 0 && (win.saveErrorPath.length === 0 || win.saveErrorPath === win.selectedPath)
    readonly property string otherSaveError: win.saveError.length > 0 && win.saveErrorPath.length > 0 && win.saveErrorPath !== win.selectedPath ? win.saveError : ""
    property string bakDone: ""
    property string pendingOpen: ""
    property int pendingLine: -1
    property bool newKind: false
    property string newNotePath: ""     // a note just made: its title line is selected so the first thing typed IS the title
    property bool loading: false
    property string findNeedle: ""
    property var findHits: []
    property int findAt: 0
    property bool findArmed: false
    property bool findOpen: false
    property bool fileLocked: false
    property var books: ["Notes"]
    property bool namingBook: false
    property string replaceWith: ""
    property var spellMiss: []
    property bool wantEmoji: false

    // what the list and the editor are showing
    property string scope: "all"          // all | pinned | tasks | folder | tag
    property string scopeKey: ""          // the folder or the tag
    property string sortMode: "recent"    // recent | title
    property string viewMode: ""          // "" (automatic) | write | split | read
    property bool showDone: false
    property string flash: ""
    property string liveText: ""
    property string selText: ""
    property var now: new Date()
    // for the scripting doors and the harness: the editor, so a test can type into it
    readonly property var editorRef: editor

    readonly property color iceFocus: Theme.swaLitState[0]
    readonly property color magma: Theme.mxBleed ? Theme.swaW : Theme.paintLayers.magma[5]
    readonly property string lockMark: "NYXUS-NOTE-LOCK-v1\n"

    readonly property bool sidebarOn: SettingsStore.boolValue("app_notes_sidebar", true)
    readonly property bool railOn: win.sidebarOn && win.width >= 780
    readonly property int editorSize: Math.max(9, Math.min(28,
        Math.round(SettingsStore.numberValue("app_notes_font_size", 13))))
    readonly property int autosaveSecs: Math.max(0, Math.round(
        SettingsStore.numberValue("app_notes_autosave_secs", 10)))
    readonly property string noteFormat: SettingsStore.stringValue("app_notes_format", "Markdown")
    readonly property bool markdownOn: win.noteFormat === "Markdown"
    // the full figure strip needs height; at the stock 640 the summary is its one row and the foot carries the counts
    readonly property bool roomy: win.height >= 700
    readonly property bool wide: edCol.width >= 600
    // the toolbar carries picture / print / export as buttons only where all seven fit beside Write / Split / Read;
    // narrower, those three live in the "…" menu so the mode toggle is never covered
    readonly property bool fullBar: edCol.width >= 720
    readonly property string mode: !win.markdownOn ? "write"
        : (win.viewMode === "" ? (win.wide ? "split" : "write")
           : (win.viewMode === "split" && !win.wide ? "write" : win.viewMode))

    readonly property string currentTitle: {
        var n = win.currentNote;
        return n ? String(n.title || "") : "";
    }
    readonly property var currentNote: {
        for (var i = 0; i < win.notes.length; i++)
            if (win.notes[i].path === win.selectedPath)
                return win.notes[i];
        return null;
    }
    readonly property bool noteLocked: win.fileLocked
                                       || !!(win.currentNote && win.currentNote.locked)
    readonly property string book: win.scope === "folder" ? win.scopeKey : "Notes"

    // ── what the notebook holds, in one pass ──
    readonly property var tally: {
        var tags = {}, folders = {}, pinned = 0, open = 0, today = 0, late = 0, week = 0, pinOpen = 0, done = 0, withTasks = 0, i, j;
        var t0 = NM.todayIso(win.now);
        for (i = 0; i < win.notes.length; i++) {
            var n = win.notes[i], b = String(n.book || "Notes");
            folders[b] = (folders[b] || 0) + 1;
            if (n.pinned) pinned++;
            for (j = 0; j < n.tags.length; j++) tags[n.tags[j]] = (tags[n.tags[j]] || 0) + 1;
            if (n.tasks.length > 0) withTasks++;
            for (j = 0; j < n.tasks.length; j++) {
                var t = n.tasks[j];
                if (t.done) { done++; continue; }
                open++;
                if (t.pin) pinOpen++;
                if (t.due) { var d = NM.daysTo(t.due, win.now); if (d < 0) late++; else if (d === 0) today++; else if (d <= 7) week++; }
            }
        }
        var tl = [];
        for (var k in tags) tl.push({ tag: k, count: tags[k] });
        tl.sort(function (a, b) { return b.count - a.count || (a.tag < b.tag ? -1 : 1); });
        return { tags: tl, folders: folders, pinned: pinned, open: open, today: today, late: late, week: week, pinOpen: pinOpen, done: done, withTasks: withTasks, t0: t0 };
    }
    // T-0218: the readings over the page: of the open note, or of the whole notebook while none is open
    readonly property var leadCards: {
        if (!Theme.mxBleed) return [];
        var n = win.currentNote, out = [], join = "  ·  ";
        if (win.selectedPath.length === 0) {
            if (win.notes.length === 0) return [];
            var all = NM.progressOf(win.tally.open, win.tally.done);
            out.push({ title: qsTr("All notes"), big: String(win.notes.length), sub: qsTr("Folders") + " " + win.books.length + join + qsTr("Pinned") + " " + win.tally.pinned });
            if (all.total > 0) out.push({ title: qsTr("Tasks"), big: String(win.tally.open), sub: qsTr("%1 done").arg(all.ratio), meter: all.frac });
            out.push({ title: qsTr("This week"), big: String(win.weekTotal),
                       sub: win.weekTotal === 0 ? qsTr("Nothing written this week") : win.weekTotal === 1 ? qsTr("1 note edited this week") : qsTr("%1 notes edited this week").arg(win.weekTotal) });
            return out;
        }
        var size = !n ? "" : n.size < 1024 ? n.size + " " + qsTr("B") : (n.size / 1024).toFixed(1) + " " + qsTr("KB");
        var where = n ? String(n.book || "Notes") : "";
        if (win.loadError.length) return [{ title: qsTr("Note"), note: qsTr("Can't be read"), level: 2, keep: true, big: "–", sub: where }];
        if (win.noteLocked) {
            out.push({ title: qsTr("Note"), note: qsTr("Locked"), big: size, sub: where });
        } else {
            out.push({ title: qsTr("Note"), big: NM.grouped(win.wordCount), unit: win.wordCount === 1 ? qsTr("word") : qsTr("words"),
                       note: win.curSaveError ? qsTr("NOT SAVED") : "", level: win.curSaveError ? 2 : 0, keep: win.curSaveError,
                       sub: NM.grouped(win.charCount) + " " + qsTr("characters") + join + NM.readText(win.wordCount) + " " + qsTr("read") });
            var p = win.liveProgress;
            if (p.total > 0) out.push({ title: qsTr("Tasks"), big: p.ratio, unit: p.complete ? qsTr("all done") : qsTr("done"), meter: p.frac,
                                        sub: n && n.nextDue !== "" ? NM.dueWords(n.nextDue, win.now) : "" });
        }
        if (n) out.push({ title: qsTr("Edited"), big: win.ageText(n.mtime), sub: where + (win.noteLocked ? "" : join + qsTr("Lines") + " " + win.liveStats.lines + join + size) });
        if (win.noteLocked) return out;
        if (win.backlinks.length + win.outLinks.length > 0)
            out.push({ title: qsTr("Backlinks"), big: String(win.backlinks.length), sub: qsTr("Links out") + " " + win.outLinks.length + join + qsTr("Tags") + " " + win.liveTags.length });
        else if (win.liveTags.length > 0)
            out.push({ title: qsTr("Tags"), big: String(win.liveTags.length), sub: win.liveTags.map(function (t) { return "#" + t; }).join("  ") });
        return out;
    }
    readonly property var taskGroups: NM.groupTasks(win.notes, win.now, win.showDone)

    // ── the list ──
    function hasTag(n, tag) {
        for (var i = 0; i < n.tags.length; i++)
            if (n.tags[i] === tag || n.tags[i].indexOf(tag + "/") === 0) return true;
        return false;
    }
    readonly property var listRows: {
        var q = win.query.trim(), rows = [], i;
        if (q.length) {
            var res = NM.search(win.notes, q);
            for (i = 0; i < res.length; i++)
                rows.push({ kind: "note", note: res[i].note, snippet: res[i].snippet });
            return rows;
        }
        var base = [];
        for (i = 0; i < win.notes.length; i++) {
            var n = win.notes[i];
            if (win.scope === "pinned" && !n.pinned) continue;
            if (win.scope === "folder" && String(n.book || "Notes") !== win.scopeKey) continue;
            if (win.scope === "tag" && !win.hasTag(n, win.scopeKey)) continue;
            base.push(n);
        }
        var byTitle = win.sortMode === "title";
        base.sort(function (a, b) {
            if (!!a.pinned !== !!b.pinned && win.scope !== "pinned") return a.pinned ? -1 : 1;
            if (byTitle) {
                var x = String(a.title || a.name).toLowerCase(), y = String(b.title || b.name).toLowerCase();
                return x < y ? -1 : (x > y ? 1 : 0);
            }
            return b.mtime - a.mtime;
        });
        var np = 0;
        for (i = 0; i < base.length; i++) if (base[i].pinned) np++;
        var capped = np > 0 && np < base.length && win.scope !== "pinned";
        for (i = 0; i < base.length; i++) {
            if (capped && i === 0) rows.push({ kind: "cap", label: qsTr("Pinned") });
            if (capped && i === np) rows.push({ kind: "cap", label: byTitle ? qsTr("A – Z") : qsTr("Recent") });
            rows.push({ kind: "note", note: base[i], snippet: "" });
        }
        return rows;
    }
    readonly property int shownCount: {
        var n = 0;
        for (var i = 0; i < win.listRows.length; i++) if (win.listRows[i].kind === "note") n++;
        return n;
    }
    readonly property string listTitle: win.query.trim().length ? qsTr("Search")
        : win.scope === "pinned" ? qsTr("Pinned")
        : win.scope === "folder" ? win.scopeKey
        : win.scope === "tag" ? "#" + win.scopeKey : qsTr("All notes")

    // ── the open note, live ──
    readonly property var liveStats: NM.statsOf(win.liveText)
    readonly property var liveProgress: NM.progressOf(win.noteLocked ? 0 : win.liveStats.tasksOpen, win.noteLocked ? 0 : win.liveStats.tasksDone)
    // the ages in the list ("2m ago") move on their own. Their own clock, not win.now: that one rebuilds the to-do board
    property double ageNow: Date.now()
    Timer { interval: 30000; repeat: true; triggeredOnStart: true; running: win.visible; onTriggered: win.ageNow = Date.now() }
    // what the caret's line is, so the format key that made it is lit
    property string lineKind: ""
    function readLineKind() {
        if (!win.visible || win.loading || win.covered) { win.lineKind = ""; return; }
        // a window round the caret, never the whole note: this runs on every caret move
        var p = editor.cursorPosition, a = Math.max(0, p - 400);
        var pre = editor.getText(a, p).split(/[\n\u2029]/), post = editor.getText(p, Math.min(editor.length, p + 80)).split(/[\n\u2029]/);
        win.lineKind = pre.length === 1 && a > 0 ? "" : NM.lineKindOf(pre[pre.length - 1] + post[0]);
    }
    readonly property int wordCount: win.noteLocked ? 0 : win.liveStats.words
    readonly property int charCount: win.noteLocked ? 0 : win.liveStats.chars
    readonly property var backlinks: NM.backlinksOf(win.notes, win.currentNote)
    readonly property var outLinks: {
        var ls = win.noteLocked ? [] : NM.linksOf(win.liveText), out = [];
        for (var i = 0; i < ls.length; i++)
            out.push({ target: ls[i].target, alias: ls[i].alias, note: NM.resolveLink(win.notes, ls[i].target) });
        return out;
    }
    readonly property var liveTags: win.noteLocked ? [] : NM.tagsOf(win.liveText)
    readonly property string findCountText: {
        var n = win.findHits.length;
        if (win.findNeedle.length === 0)
            return "";
        if (n === 0)
            return "0 / 0";
        return (win.findAt + 1) + " / " + n;
    }

    function io() {
        return Quickshell.shellPath("notes-io.py");
    }
    function enc(s) {
        return encodeURIComponent(String(s));
    }
    // ONE command at a time, in the order they were asked: a quick tick-tick-tick on the to-do board must
    // not restart the process that was still writing the first one
    property var opQueue: []
    property var opCb: null
    property bool opBusy: false
    property bool opOut: false
    property bool opExit: false
    property string opText: ""
    function runOp(args, cb) {
        win.opQueue.push({ args: args, cb: cb || null });
        if (!win.opBusy) win.nextOp();
    }
    function nextOp() {
        if (win.opQueue.length === 0) { win.opBusy = false; return; }
        var j = win.opQueue.shift();
        win.opBusy = true;
        win.opOut = false;
        win.opExit = false;
        win.opText = "";
        win.opCb = j.cb;
        opProc.command = j.args;
        opProc.running = false;
        opProc.running = true;
    }
    function opMaybe() {
        if (!win.opOut || !win.opExit) return;
        var cb = win.opCb, t = win.opText, j = null;
        win.opCb = null;
        try { j = JSON.parse(t); } catch (e) { j = null; }
        win.opBusy = false;
        if (cb) cb(j, t);
        win.nextOp();
    }
    function say(msg) {
        win.flash = msg;
        flashTimer.restart();
    }

    function refresh() {
        listProc.got = false;
        listProc.gotOut = false;
        listProc.gotExit = false;
        listProc.exitCode = 0;
        listProc.rawOut = "";
        listProc.running = false;
        listProc.running = true;
    }
    function finishIndex() {
        if (!listProc.gotOut || !listProc.gotExit) return;
        if (listProc.exitCode === 15) return;
        if (listProc.exitCode !== 0) {
            win.indexBad = true;
            win.indexError = qsTr("Could not read your notes (exit code %1).").arg(listProc.exitCode);
            return;
        }
        var rows;
        try {
            rows = JSON.parse(listProc.rawOut);
        } catch (e) {
            win.indexBad = true;
            win.indexError = qsTr("Could not read your notes (unexpected response).");
            return;
        }
        if (!Array.isArray(rows)) {
            win.indexBad = true;
            win.indexError = qsTr("Could not read your notes (unexpected response).");
            return;
        }
        for (var i = 0; i < rows.length; i++) NM.enrich(rows[i]);
        listProc.got = true;
        win.indexBad = false;
        win.indexError = "";
        win.notes = rows;
        if (win.pendingOpen.length > 0) {
            win.select(win.pendingOpen);
            win.pendingOpen = "";
            return;
        }
        if (win.selectedPath.length === 0 && rows.length > 0)
            win.select(rows[0].path);
    }
    function noteLabelOf(path) {
        for (var i = 0; i < win.notes.length; i++)
            if (win.notes[i].path === path)
                return String(win.notes[i].title || win.notes[i].name || "");
        var parts = String(path || "").split("/");
        return parts.length ? parts[parts.length - 1] : "";
    }
    function refreshSoon() { refreshTimer.restart(); }

    function select(path) {
        if (path === win.selectedPath)
            return;
        win.flush();
        if (win.dirty && !win.shut) {             // an edit is still waiting to be written: do not leave it behind
            win.pendingOpen = path;
            return;
        }
        win.loading = true;
        win.selectedPath = path;
        win.dirty = false;
        win.savedAt = "";
        win.fileLocked = false;
        win.findAt = 0;
        win.findHits = [];
        win.findArmed = false;
        win.spellMiss = [];
        win.selText = "";
    }

    // A flush that has to be skipped (the note is still loading) never drops the edit: it stays dirty,
    // the window says "Unsaved", and flushRetry tries again until the load ends.
    function flush(force) {
        if (!win.dirty || win.selectedPath.length === 0)
            return;
        if (win.shut)
            return;
        if (win.loading && force !== true) {
            win.savedAt = "";
            flushRetry.restart();
            return;
        }
        win.savingPath = win.selectedPath;
        win.savingTitle = win.currentTitle.length > 0 ? win.currentTitle : win.noteLabelOf(win.selectedPath);
        noteFile.setText(editor.text);
        win.savedDraft = win.slotNote === win.selectedPath ? win.draftReady : "";
        win.diskSig = win.textSig(editor.text);
        win.dirty = false;
        win.liveText = editor.text;
        win.savedAt = Qt.formatTime(new Date(), Prefs.timeFmt);
        win.refreshSoon();
    }

    // ── making notes ──
    function createNote(kind) {
        win.flush();
        var title = qsTr("Untitled"), body = "\n";
        var d = new Date(), today = Qt.formatDate(d, "yyyy-MM-dd");
        if (kind === "checklist") { title = qsTr("Checklist"); body = "\n- [ ] \n- [ ] \n- [ ] \n"; }
        else if (kind === "meeting") {
            title = qsTr("Meeting notes");
            body = "\n**Date:** " + today + "  \n**With:** \n\n## Agenda\n- \n\n## Notes\n\n\n## Actions\n- [ ] \n";
        }
        win.newKind = true;
        var args = ["python3", win.io(), "create", win.scope === "folder" ? win.scopeKey : "Notes",
                    "--text-uri", win.enc(title + "\n" + body)];
        createProc.command = args;
        createProc.running = false;
        createProc.running = true;
        if (win.scope === "tasks") win.scope = "all";
    }
    // today's journal: one note per day, opened if it is already there, never replaced
    function openToday() {
        win.flush();
        var d = new Date(), day = Qt.formatDate(d, "yyyy-MM-dd");
        var body = qsTr("Journal %1").arg(Qt.formatDate(d, "dddd d MMMM yyyy")) + "\n\n## Today\n\n\n## To-do\n- [ ] \n";
        createProc.command = ["python3", win.io(), "create", "Journal", "--name", "journal-" + day + ".txt",
                              "--text-uri", win.enc(body)];
        createProc.running = false;
        createProc.running = true;
        win.scope = "folder";
        win.scopeKey = "Journal";
        win.refreshBooks();
    }
    function duplicateCurrent() {
        if (win.selectedPath.length === 0 || win.shut) return;
        win.flush();
        var t = String(editor.text), nl = t.indexOf("\n");
        var first = nl < 0 ? t : t.substring(0, nl);
        t = qsTr("%1 (copy)").arg(first) + (nl < 0 ? "\n" : t.substring(nl));
        createProc.command = ["python3", win.io(), "create", win.currentNote ? String(win.currentNote.book || "Notes") : "Notes",
                              "--text-uri", win.enc(t)];
        createProc.running = false;
        createProc.running = true;
    }
    function createFromLink(title) {
        createProc.command = ["python3", win.io(), "create", "Notes", "--text-uri", win.enc(title + "\n\n")];
        createProc.running = false;
        createProc.running = true;
    }

    function refreshBooks() {
        booksProc.running = false;
        booksProc.running = true;
    }

    function createBook(name) {
        var n = String(name || "").trim();
        if (!n.length)
            return;
        bookProc.command = ["python3", win.io(), "create-book", n];
        bookProc.running = false;
        bookProc.running = true;
    }

    // ── pin · move · export · copy ──
    function togglePin(path) {
        var p = path || win.selectedPath;
        if (!p.length) return;
        win.runOp(["python3", win.io(), "pin", p], function () { win.refresh(); });
    }
    function moveTo(path, book) {
        win.flush();
        win.movingPath = path;
        win.runOp(["python3", win.io(), "move", path, book], function (j) {
            win.movingPath = "";
            if (j && j.ok && j.path) {
                win.pendingOpen = j.path;
                win.selectedPath = "";
                win.say(qsTr("Moved"));
            } else { win.say(qsTr("Could not move the note")); if (path === win.selectedPath) noteFile.reload(); }
            win.refreshBooks();
            win.refresh();
        });
    }
    function exportCurrent(fmt) {
        if (win.selectedPath.length === 0 || win.noteLocked) return;
        win.flush();
        win.runOp(["python3", win.io(), "export", win.selectedPath, fmt], function (j) {
            if (j && j.ok) {
                var where = String(j.path).replace(/^.*\/(?=[^/]+\/[^/]+$)/, "");
                var left = Number(j.left_out || 0);
                win.say(left > 0 ? qsTr("Exported to %1 · %2 picture(s)/attachment(s) not included in this format (Markdown export keeps them)").arg(where).arg(left)
                                 : qsTr("Exported to %1").arg(where));
            }
            else win.say(j && j.error ? String(j.error) : qsTr("Export failed"));
        });
    }
    function copyText(s) {
        Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "sh", String(s)]);
    }
    function copyAs(kind) {
        if (win.shut || win.selectedPath.length === 0) return;
        win.copyText(kind === "plain" ? NM.plainOf(editor.text) : editor.text);
        win.say(kind === "plain" ? qsTr("Copied as plain text") : qsTr("Copied as Markdown"));
    }

    // ── to-dos: edit ONE line, in the editor if the note is open, else on disk with a stale-line guard ──
    function editLine(path, line, raw, next) {
        if (path === win.selectedPath && !win.shut) {
            var t = NM.replaceLine(editor.text, line, raw, next);
            if (t === null) { win.say(qsTr("That line changed - refreshed")); win.refresh(); return; }
            editor.text = t;
            win.dirty = true;
            win.flush();
            return;
        }
        win.runOp(["python3", win.io(), "patch", path, String(line), win.enc(raw), win.enc(next)], function (j) {
            if (j && j.ok === false) win.say(j.stale ? qsTr("That line changed - refreshed") : qsTr("Could not change the line"));
            win.refresh();
        });
    }
    function toggleTaskLine(path, line, raw, wasDone) {
        var m = raw.match(/^(\s*[-*]\s*\[)( |x|X)(\].*)$/);
        if (!m) return;
        win.editLine(path, line, raw, m[1] + (wasDone ? " " : "x") + m[3]);
    }
    function toggleAt(line, wasDone) {
        if (win.shut) return;
        var t = NM.toggleTask(editor.text, line, wasDone);
        if (t === null) return;
        editor.text = t;
        win.dirty = true;
        win.flush();
    }
    function addTask(text) {
        var it = NM.parseNatural(text, new Date());
        if (!it) return;
        win.flush();
        var line = NM.itemText(it);
        win.runOp(["python3", win.io(), "create", "Notes", "--name", "todo.txt", "--text-uri", win.enc("To-do\n\n")], function (j, out) {
            var p = String(out).trim();
            if (p.length === 0) { win.say(qsTr("Could not add the to-do")); return; }
            if (p === win.selectedPath && !win.shut) {
                var t = String(editor.text);
                editor.text = t + (t.length && t.charAt(t.length - 1) !== "\n" ? "\n" : "") + line + "\n";
                win.dirty = true;
                win.flush();
                win.say(qsTr("Added to To-do"));
                return;
            }
            win.runOp(["python3", win.io(), "append", p, win.enc(line)], function (k) {
                win.say(k && k.ok ? qsTr("Added to To-do") : qsTr("Could not add the to-do"));
                win.refresh();
            });
        });
    }

    // open a note and put the caret on a line
    function gotoLine(n) {
        var t = String(editor.text), off = 0;
        for (var i = 0; i < n; i++) {
            var j = t.indexOf("\n", off);
            if (j < 0) break;
            off = j + 1;
        }
        editor.cursorPosition = win.clampPos(off);
        editor.forceActiveFocus();
        var r = editor.cursorRectangle;
        editFlick.contentY = Math.max(0, r.y - Math.round(editFlick.height / 3));
    }
    function openTask(path, line) {
        win.scope = "all";
        if (path === win.selectedPath) {
            win.gotoLine(line);
            return;
        }
        win.pendingLine = line;
        win.pendingOpen = path;
        win.refresh();
    }
    function openLink(href) {
        var h = String(href);
        if (h.indexOf("wiki:") === 0) {
            var target = decodeURIComponent(h.substring(5)), n = NM.resolveLink(win.notes, target);
            if (n) { win.select(n.path); return; }
            ask.show({ title: qsTr("Create “%1”?").arg(target),
                       body: qsTr("No note has that title yet. Create it now? The link will open it from then on."),
                       choices: [{ id: "make", label: qsTr("Create note") }], defaultId: "make", cancelLabel: qsTr("Not now") },
                     function (id) { if (id === "make") win.createFromLink(target); });
        } else if (h.indexOf("tag:") === 0) {
            win.query = "";
            queryField.text = "";
            win.scope = "tag";
            win.scopeKey = decodeURIComponent(h.substring(4));
        } else if (h.indexOf("http") === 0) {
            Quickshell.execDetached(["xdg-open", h]);
        }
    }

    // ── writing aids ──
    function wrapSel(a, b) {
        if (win.shut) return;
        let s = win.clampPos(editor.selectionStart), e = win.clampPos(editor.selectionEnd);
        if (e < s) { const tmp = s; s = e; e = tmp; }
        editor.forceActiveFocus();
        if (s === e) {
            editor.insert(s, a + b);
            editor.cursorPosition = win.clampPos(s + a.length);
        } else {
            const t = editor.getText(s, e);
            editor.remove(s, e);
            editor.insert(s, a + t + b);
            win.selectRange(s + a.length, s + a.length + t.length);
        }
    }
    function lineBounds() {
        var t = String(editor.text), s = editor.selectionStart, e = editor.selectionEnd;
        var a = t.lastIndexOf("\n", s - 1) + 1;
        var b = t.indexOf("\n", Math.max(s, e > s ? e - 1 : e));
        return { a: a, b: b < 0 ? t.length : b };
    }
    // toggle a line marker ("## ", "- ", "- [ ] ", "> ") on every selected line
    function linePrefix(p) {
        if (win.shut) return;
        editor.forceActiveFocus();
        var bd = win.lineBounds(), t = String(editor.text);
        var lines = t.substring(bd.a, bd.b).split("\n"), allHave = true, i;
        for (i = 0; i < lines.length; i++) if (lines[i].replace(/^\s+/, "").indexOf(p) !== 0) allHave = false;
        var keepIndent = p.charAt(0) === "-";
        var out = [];
        for (i = 0; i < lines.length; i++) {
            var ind = lines[i].match(/^\s*/)[0];
            var rest = lines[i].substring(ind.length);
            if (allHave) rest = rest.substring(p.length);
            else {
                rest = rest.replace(/^([-*+]\s+(\[[ xX]\]\s+)?|\d+[.)]\s+|#{1,6}\s+|>\s?)/, "");
                rest = p + rest;
            }
            out.push((keepIndent ? ind : "") + rest);
        }
        var rep = out.join("\n");
        var ba = win.clampPos(bd.a), bb = Math.max(ba, win.clampPos(bd.b));
        editor.remove(ba, bb);
        editor.insert(ba, rep);
        editor.cursorPosition = win.clampPos(ba + rep.length);
    }
    // code: a word or a phrase goes in `ticks`; a selection over several lines becomes a fenced block
    function codeSel() {
        if (win.shut) return;
        var t = editor.getText(editor.selectionStart, editor.selectionEnd);
        if (/[\n\u2029]/.test(t)) win.wrapSel("```\n", "\n```");
        else win.wrapSel("`", "`");
    }
    function insertDivider() {
        if (win.shut) return;
        editor.forceActiveFocus();
        var d = NM.dividerAt(String(editor.text), editor.cursorPosition);
        if (d.remove > 0) editor.remove(d.at, d.at + d.remove);
        editor.insert(d.at, d.insert);
        editor.cursorPosition = win.clampPos(d.caret);
    }
    function setLineDue(iso) {
        if (win.shut) return;
        editor.forceActiveFocus();
        var bd = win.lineBounds(), t = String(editor.text);
        var ln = t.substring(bd.a, bd.b);
        if (!/^\s*[-*]\s*\[[ xX]\]/.test(ln)) {
            ln = ln.replace(/^(\s*)([-*+]\s+)?/, "$1- [ ] ");
        }
        ln = NM.setDue(ln, iso);
        var ba = win.clampPos(bd.a), bb = Math.max(ba, win.clampPos(bd.b));
        editor.remove(ba, bb);
        editor.insert(ba, ln);
        editor.cursorPosition = win.clampPos(ba + ln.length);
    }
    // ── TABLES: a Markdown pipe table in the text; the menu edits the one under the caret ──
    function tableCtx() { return NM.tableFind(String(editor.text), editor.cursorPosition); }
    function insertTable(nr, nc) {
        if (win.shut || win.selectedPath.length === 0) return;
        editor.forceActiveFocus();
        win.insertMd(NM.tableNew(nr, nc));
        var t = NM.tableFind(String(editor.text), Math.max(0, editor.cursorPosition - 3));
        if (t) { var p = NM.tableCellPos(t.head, t.rows, t.align, 0, 0); win.selectRange(t.a + p.start, t.a + p.end); }
    }
    // rewrite the table under the caret (one edit) and put the caret in cell (row, col)
    function putTable(t, r) {
        var txt = NM.tableFormat(r.head, r.rows, r.align);
        var a = win.clampPos(t.a), b = Math.max(a, win.clampPos(t.b));
        editor.remove(a, b);
        editor.insert(a, txt);
        var p = NM.tableCellPos(r.head, r.rows, r.align, r.row, r.col);
        win.selectRange(a + p.start, a + p.end);
        win.dirty = true;
    }
    function tableDo(op) {
        if (win.shut) return false;
        var t = win.tableCtx();
        if (!t) { win.say(qsTr("Put the cursor in a table first")); return false; }
        editor.forceActiveFocus();
        if (op === "delTable") {
            var a = win.clampPos(t.a), b = Math.max(a, win.clampPos(t.b + 1));
            editor.remove(a, b);
            editor.cursorPosition = win.clampPos(a);
            win.dirty = true;
            return true;
        }
        var r = NM.tableApply(t, op);
        if (!r) { win.say(op === "colDel" ? qsTr("A table needs at least one column") : op === "rowDel" ? qsTr("The header row stays") : qsTr("Cannot do that here")); return false; }
        win.putTable(t, r);
        return true;
    }
    function tableTab(dir) {
        var t = win.tableCtx();
        if (!t) return false;
        var r = NM.tableStep(t, dir);
        win.putTable(t, r);
        return true;
    }
    function tableEntries() {
        var inT = win.tableCtx() !== null, rows = [];
        rows.push({ label: qsTr("Insert table…"), icon: "grid", hint: "Ctrl+Alt+T", action: function () { tableSheet.open(); } });
        rows.push({ label: qsTr("Quick: 3 × 3"), icon: "grid", action: function () { win.insertTable(3, 3); } });
        rows.push({ label: qsTr("Quick: 4 × 3"), icon: "grid", action: function () { win.insertTable(4, 3); } });
        rows.push({ label: qsTr("Quick: 2 × 2"), icon: "grid", action: function () { win.insertTable(2, 2); } });
        if (inT) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Add row below"), icon: "plus", action: function () { win.tableDo("rowBelow"); } });
            rows.push({ label: qsTr("Add row above"), icon: "plus", action: function () { win.tableDo("rowAbove"); } });
            rows.push({ label: qsTr("Add column right"), icon: "plus", action: function () { win.tableDo("colRight"); } });
            rows.push({ label: qsTr("Add column left"), icon: "plus", action: function () { win.tableDo("colLeft"); } });
            rows.push({ separator: true });
            rows.push({ label: qsTr("Align column left"), icon: "grid", action: function () { win.tableDo("alignLeft"); } });
            rows.push({ label: qsTr("Align column centre"), icon: "grid", action: function () { win.tableDo("alignCenter"); } });
            rows.push({ label: qsTr("Align column right"), icon: "grid", action: function () { win.tableDo("alignRight"); } });
            rows.push({ label: qsTr("Move column left"), icon: "grid", action: function () { win.tableDo("moveColLeft"); } });
            rows.push({ label: qsTr("Move column right"), icon: "grid", action: function () { win.tableDo("moveColRight"); } });
            rows.push({ label: qsTr("Move row up"), icon: "grid", action: function () { win.tableDo("moveRowUp"); } });
            rows.push({ label: qsTr("Move row down"), icon: "grid", action: function () { win.tableDo("moveRowDown"); } });
            rows.push({ label: qsTr("Tidy up the columns"), icon: "grid", action: function () { win.tableDo("tidy"); } });
            rows.push({ separator: true });
            rows.push({ label: qsTr("Delete row"), icon: "x", danger: true, confirm: false, why: "undo-restores", action: function () { win.tableDo("rowDel"); } });
            rows.push({ label: qsTr("Delete column"), icon: "x", danger: true, confirm: false, why: "undo-restores", action: function () { win.tableDo("colDel"); } });
            rows.push({ label: qsTr("Delete table"), icon: "trash", danger: true, confirm: false, why: "undo-restores", action: function () { win.tableDo("delTable"); } });
        }
        return rows;
    }
    function openTableMenu() { Menu.openAtPointer(win.tableEntries(), null, qsTr("Table"), 0, 0); }
    function openDueMenu() {
        var n = new Date(), rows = [];
        function add(label, d) { rows.push({ label: label, icon: "cal", action: function () { win.setLineDue(NM.iso(d)); } }); }
        add(qsTr("Due today"), n);
        add(qsTr("Due tomorrow"), new Date(n.getFullYear(), n.getMonth(), n.getDate() + 1));
        add(qsTr("Due in a week"), new Date(n.getFullYear(), n.getMonth(), n.getDate() + 7));
        var toMon = (8 - n.getDay()) % 7 || 7;
        add(qsTr("Due next Monday"), new Date(n.getFullYear(), n.getMonth(), n.getDate() + toMon));
        rows.push({ separator: true });
        rows.push({ label: qsTr("No due date"), icon: "x", action: function () { win.setLineDue(""); } });
        Menu.openAtPointer(rows, null, qsTr("Due day"), 0, 0);
    }
    // Enter inside a list carries the list on: `- `, `- [ ] `, `1. `. Enter on an empty item ends the list.
    function smartEnter() {
        var t = String(editor.text), pos = editor.cursorPosition;
        var ls = t.lastIndexOf("\n", pos - 1) + 1;
        var le = t.indexOf("\n", pos);
        if (le < 0) le = t.length;
        var full = t.substring(ls, le);
        var m = full.match(/^(\s*)([-*+]\s+\[[ xX]\]\s+|[-*+]\s+|(\d+)([.)])\s+)/);
        if (!m || pos < ls + m[0].length) return false;
        if (full.substring(m[0].length).trim() === "") {
            const rls = win.clampPos(ls), rle = Math.max(rls, win.clampPos(le));
            editor.remove(rls, rle);
            editor.cursorPosition = win.clampPos(rls);
            return true;
        }
        var mark = m[2].replace(/\[[ xX]\]/, "[ ]");
        if (m[3] !== undefined) mark = (parseInt(m[3], 10) + 1) + m[4] + " ";
        var ins = "\n" + m[1] + mark;
        var ipos = win.clampPos(pos);
        editor.insert(ipos, ins);
        editor.cursorPosition = win.clampPos(ipos + ins.length);
        return true;
    }
    function toggleBoxHere() {
        var t = String(editor.text), pos = editor.cursorPosition;
        var ls = t.lastIndexOf("\n", pos - 1) + 1, le = t.indexOf("\n", pos);
        if (le < 0) le = t.length;
        var ln = t.substring(ls, le), nl;
        if (/^\s*[-*]\s*\[ \]/.test(ln)) nl = ln.replace("[ ]", "[x]");
        else if (/^\s*[-*]\s*\[[xX]\]/.test(ln)) nl = ln.replace(/\[[xX]\]/, "[ ]");
        else nl = ln.replace(/^(\s*)([-*+]\s+)?/, "$1- [ ] ");
        var tls = win.clampPos(ls), tle = Math.max(tls, win.clampPos(le));
        editor.remove(tls, tle);
        editor.insert(tls, nl);
        editor.cursorPosition = win.clampPos(Math.min(tls + nl.length, pos + (nl.length - ln.length)));
    }

    function replaceCurrent() {
        if (win.shut || !win.findNeedle.length)
            return;
        var hay = editor.text;
        var n = win.findNeedle;
        var r = win.replaceWith;
        var i = hay.toLowerCase().indexOf(n.toLowerCase(),
            win.findHits.length ? win.findHits[win.findAt] : 0);
        if (i < 0)
            i = hay.toLowerCase().indexOf(n.toLowerCase());
        if (i < 0)
            return;
        editor.text = hay.substring(0, i) + r + hay.substring(i + n.length);
        win.findNeedle = n;
        win.recomputeFind();
        win.findReveal();
    }

    function replaceAll() {
        if (win.shut || !win.findNeedle.length)
            return;
        var hay = editor.text;
        var n = win.findNeedle;
        var r = win.replaceWith;
        var h = hay.toLowerCase();
        var q = n.toLowerCase();
        var out = "";
        var p = 0;
        while (true) {
            var j = h.indexOf(q, p);
            if (j < 0) {
                out += hay.substring(p);
                break;
            }
            out += hay.substring(p, j) + r;
            p = j + n.length;
        }
        editor.text = out;
        win.recomputeFind();
    }

    // Note text written outside the notes store (crash drafts, the spell checker's input) lives in ONE 0700 folder
    // next to the notes, each file 0600 (notes-io draft-prep sets that up before anything is written there).
    function draftDir() {
        return (Quickshell.env("HOME") || "") + "/.config/nyxus/notes-drafts";
    }
    function spellPath() {
        return win.draftDir() + "/spell-in.txt";
    }
    // Crash-safe draft: while a note is dirty its text is mirrored to a recovery file on EVERY change (a note over
    // draftEveryKeyMax characters is mirrored at most 150 ms after a keystroke instead), so a killed shell loses no typing.
    // The draft's header names the note AND the on-disk text it was typed on top
    // of (length + hash). Opening the note again restores the draft silently ONLY if the file on disk still matches that
    // base; if the file changed after the shell died (another editor, a sync, notes-io append), BOTH are kept: the file
    // stays as it is and the draft becomes a separate "(recovered)" note, and the window says so. It is emptied on save.
    // draftPathFor() is a note's OWN draft name; the file actually written is the one notes-io draft-slot hands out
    // (draftReady), which never holds another note's text: on a 32-bit name collision the note gets a -2, -3 ... name,
    // and a draft with a damaged first line or a vanished note is turned into a "(recovered)" note before reuse.
    function draftPathFor(p) {
        if (!p || p.length === 0) return "";
        var h = 5381;
        for (var i = 0; i < p.length; i++) h = ((h * 33) ^ p.charCodeAt(i)) >>> 0;
        return win.draftDir() + "/notes-draft-" + h.toString(16) + ".txt";
    }
    // length + 32-bit FNV-1a of the text: computed when a note is loaded or saved, never per keystroke
    function textSig(t) {
        var s = String(t || ""), h = 2166136261;
        for (var i = 0; i < s.length; i++) { h ^= s.charCodeAt(i); h = Math.imul(h, 16777619) >>> 0; }
        return s.length + ":" + h.toString(16);
    }
    readonly property string draftBaseMark: "nyxus-draft-base "
    readonly property int draftEveryKeyMax: 262144
    property string recChecked: ""
    property string diskSig: ""          // signature of the text this window last read from / wrote to the note file
    property string draftReady: ""       // the draft file draft-slot chose for slotNote and made 0600 (nothing is written before)
    property string slotNote: ""         // the note draftReady belongs to ("" while a new note's slot is being chosen)
    property var rescued: []             // [{ path, title }] notes made from drafts no note would open again, for the notice
    property bool spellReady: false
    property string recovering: ""       // the NOTE whose crash draft is being read / turned into a "(recovered)" note: no draft write meanwhile
    property var recovered: null         // { path, title } of the note made from a draft, for the banner
    property string recoverFail: ""
    property string keepReason: "write"  // why: "write" (folder not writable), "symlink" (the draft slot is a link), "nolink" (no hard links)
    readonly property string keepFailText: win.keepReason === "symlink"
        ? qsTr("Couldn't keep a backup copy: a draft file is a link, and Notes never follows links. Your text is still here.")
        : win.keepReason === "nolink"
        ? qsTr("Couldn't keep a backup copy: this folder doesn't support the hard links recovery needs. Your text is still here.")
        : qsTr("Couldn't keep a backup copy: the notes folder can't be written. Your text is still here.")
    function setKeepFail(failed) {
        var r = "write";
        for (var i = 0; i < failed.length; i++) { var x = String(failed[i].reason || "write"); if (x !== "write") { r = x; break; } }
        win.keepReason = r;
        win.keepFail = true;
    }
    property bool keepFail: false        // a draft could not be kept as a note (folder not writable): say so, the text is safe in the draft
    property int rescuedOpened: 0        // recovered notes already open (or opened from the banner), so the banner never offers them again
    property string savedDraft: ""       // the draft of the note the last flush wrote (cleared when that write lands)
    function prepDraft(p) {
        // asked every time a note is opened (a slot chosen earlier may since have been taken by a colliding note)
        win.runOp(["python3", win.io(), "draft-slot", p, "Notes", win.enc(qsTr(" (recovered)"))], function (j) {
            if (j && j.recovered && j.recovered.length) win.addRescued(j.recovered);
            if (j && j.failed && j.failed.length) {
                win.setKeepFail(j.failed);
                console.warn("[Notes] a draft could not be kept as a note, so it was left untouched: " + JSON.stringify(j.failed));
            }
            if (j && j.ok) { if (win.selectedPath === p) { win.draftReady = String(j.path); win.slotNote = p; } }
            else console.warn("[Notes] draft folder not ready: " + (j && j.error ? j.error : "no answer"));
        });
    }
    // When the window starts and whenever it is shown: every draft with text that no note will open again (its note
    // was deleted or renamed outside Notes after a crash, its first line is damaged, or its file name is not its
    // note's own draft name) becomes a "(recovered)" note, and ONE plain notice says so. Idempotent in notes-io.
    function scanDrafts() {
        win.runOp(["python3", win.io(), "draft-scan", "Notes", win.enc(qsTr(" (recovered)"))], function (j) {
            if (j && j.recovered && j.recovered.length) win.addRescued(j.recovered);
            if (j && j.failed && j.failed.length) {
                win.setKeepFail(j.failed);
                console.warn("[Notes] a draft could not be kept as a note, so it was left untouched: " + JSON.stringify(j.failed));
            } else if (j && j.ok) win.keepFail = false;   // a full scan with nothing failing: the folder is writable again
        });
    }
    // A recovered note that is the open one (Notes reopens the newest note after a restart, often the recovered one)
    // is counted as opened and never offered again.
    function settleRescued() {
        var keep = [], n = win.rescuedOpened;
        for (var i = 0; i < win.rescued.length; i++) {
            if (win.rescued[i].path === win.selectedPath) n++; else keep.push(win.rescued[i]);
        }
        if (keep.length !== win.rescued.length) { win.rescued = keep; win.rescuedOpened = n; }
    }
    function addRescued(list) {
        var out = win.rescued.slice();
        for (var i = 0; i < list.length; i++) {
            var r = list[i], seen = false;
            for (var k = 0; k < out.length; k++) if (out[k].path === String(r.path)) seen = true;
            if (!seen) out.push({ path: String(r.path), title: String(r.title || "") });
        }
        win.rescued = out;
        win.settleRescued();
        win.say(qsTr("Recovered %n unsaved note(s)", "", out.length + win.rescuedOpened));
        win.refreshSoon();
    }
    function writeDraft() {
        if (!win.dirty || win.shut || win.selectedPath.length === 0 || win.loading) return;
        if (win.slotNote !== win.selectedPath || !win.draftReady.length || win.recovering === win.selectedPath) { draftTimer.restart(); return; }
        draftFile.setText(win.selectedPath + "\n" + win.draftBaseMark + win.diskSig + "\n" + editor.text);
    }
    // The draft is read FRESH by notes-io (never through draftFile: after a path change a FileView can still hand back
    // the previous note's cached draft). Until the answer is in, nothing is written to that draft.
    function tryRecover(diskText) {
        if (win.recChecked === win.selectedPath || win.selectedPath.length === 0) return;
        win.recChecked = win.selectedPath;
        var note = win.selectedPath;
        win.recovering = note;
        win.runOp(["python3", win.io(), "draft-read-for", note], function (j) {
            if (win.recovering === note) win.recovering = "";
            if (!j || !j.ok || String(j.note) !== note || String(j.body || "").length === 0) return;
            var body = String(j.body), dp = String(j.path);
            if (win.selectedPath !== note) { win.recoverAsNote(dp, note); return; }      // moved on: keep it, never drop it
            if (win.textSig(body) === win.diskSig) { win.runOp(["python3", win.io(), "draft-clear", dp], null); return; }
            if (j.base !== null && String(j.base) === win.diskSig && !win.dirty && !win.loading) {
                // the file is exactly what the draft was typed on: the draft is simply the newer text
                editor.text = body;
                win.dirty = true;
                win.liveText = body;
                win.flash = qsTr("Recovered an unsaved edit from before the shell closed");
                flashTimer.restart();
                saveTimer.restart();
                if (!draftTimer.running) draftTimer.start();
                return;
            }
            win.recoverAsNote(dp, note);
        });
    }
    function recoverAsNote(dp, note) {
        // the file changed after the shell closed (or the window has moved on): keep both, never write one over the other
        win.recovering = note;
        win.recoverFail = "";
        win.runOp(["python3", win.io(), "recover-draft", dp, "Notes",
                   win.enc(qsTr(" (recovered)"))], function (j) {
            if (win.recovering === note) win.recovering = "";
            if (j && j.ok) {
                if (String(j.note) === win.selectedPath)
                    win.recovered = { path: String(j.path), title: String(j.title || "") };
                else
                    win.say(qsTr("An unsaved edit was kept as a separate note: %1").arg(String(j.title || "")));
                win.refreshSoon();
            } else {
                win.recoverFail = dp;
                console.warn("[Notes] could not keep the recovered edit as a note: " + (j && j.error ? j.error : "no answer"));
            }
        });
    }
    function spellIo() {
        return Quickshell.shellPath("spell-io.py");
    }
    function runSpell() {
        if (win.shut || !win.visible)
            return;
        if (!win.spellReady) { spellDebounce.restart(); return; }
        spellDraft.setText(editor.text);
    }
    function missAt(pos) {
        var list = win.spellMiss;
        for (var i = 0; i < list.length; i++) {
            var m = list[i];
            var a = Number(m.start);
            var b = a + String(m.word || "").length;
            if (pos >= a && pos <= b)
                return m;
        }
        return null;
    }
    function applySuggestion(word, start, next) {
        if (win.shut) return;
        var hay = editor.text;
        var a = Math.floor(Number(start));
        if (!isFinite(a) || a < 0 || a > hay.length)
            return;
        var n = String(word || "").length;
        editor.text = hay.substring(0, a) + next + hay.substring(a + n);
        editor.cursorPosition = win.clampPos(a + String(next).length);
        spellDebounce.restart();
    }
    function openSpellMenu(sx, sy) {
        var pos = editor.cursorPosition;
        var m = win.missAt(pos);
        var entries = [];
        if (m && m.suggestions && m.suggestions.length) {
            for (var i = 0; i < m.suggestions.length; i++) {
                (function (s) {
                    entries.push({
                        label: s,
                        action: function () { win.applySuggestion(m.word, m.start, s); }
                    });
                })(m.suggestions[i]);
            }
            entries.push({ separator: true });
        } else if (m) {
            entries.push({ label: qsTr("No suggestions"), enabled: false });
            entries.push({ separator: true });
        }
        var hasSel = String(editor.selectedText || "").length > 0;
        entries.push({
            label: qsTr("Cut"),
            enabled: hasSel && !win.shut,
            action: function () { editor.cut(); }
        });
        entries.push({
            label: qsTr("Copy"),
            enabled: hasSel,
            action: function () { editor.copy(); }
        });
        entries.push({
            label: qsTr("Paste"),
            enabled: !win.shut,
            action: function () { win.pasteSmart(); }
        });
        entries.push({ label: win.tableCtx() ? qsTr("Table") + "…" : qsTr("Insert table…"), icon: "grid", hint: "Ctrl+Alt+T", enabled: !win.shut,
                       action: function () { if (win.tableCtx()) win.openTableMenu(); else tableSheet.open(); } });
        entries.push({
            label: qsTr("Insert picture…"),
            hint: "Ctrl+Shift+I",
            enabled: win.canPicture,
            action: function () { win.pickPicture(); }
        });
        entries.push({
            label: qsTr("Attach file…"),
            hint: "Ctrl+Shift+A",
            enabled: win.canPicture,
            action: function () { win.pickAttachment(); }
        });
        entries.push({ separator: true });
        entries.push({
            label: qsTr("Emoji…"),
            action: function () {
                win.wantEmoji = true;
                Bus.toggleEmoji();
            }
        });
        var ax = sx;
        var ay = sy;
        if (ax === undefined || ay === undefined) {
            var r = editor.cursorRectangle;
            var p = editor.mapToItem(null, r.x, r.y + r.height);
            ax = win.x + p.x;
            ay = win.y + p.y;
        }
        // A FloatingWindow has no global origin (win.x is 0), so ask where the pointer is.
        Menu.openAtPointer(entries, null, m ? m.word : qsTr("Note"), ax, ay);
    }

    // ── the list answers the keyboard and a right-click; a double-click puts the cursor in the note;
    // a text file dropped on the window becomes a new note ──
    function stepNote(d) {
        var v = [], i;
        for (i = 0; i < win.listRows.length; i++) if (win.listRows[i].kind === "note") v.push(win.listRows[i].note);
        if (!v.length) return;
        var at = -1;
        for (i = 0; i < v.length; i++) if (v[i].path === win.selectedPath) at = i;
        var n = at < 0 ? (d > 0 ? 0 : v.length - 1) : Math.max(0, Math.min(v.length - 1, at + d));
        win.select(v[n].path);
        for (i = 0; i < win.listRows.length; i++) {
            if (win.listRows[i].kind === "note" && win.listRows[i].note.path === v[n].path) { lv.positionViewAtIndex(i, ListView.Contain); break; }
        }
    }
    // the rows of a note's menu; it acts on the note it was opened on (which becomes the open note)
    function noteMenu(note) {
        var rows = [];
        if (!note) return rows;
        rows.push({ label: qsTr("Open"), icon: "note", action: function () { win.select(note.path); Qt.callLater(function () { editor.forceActiveFocus(); }); } });
        rows.push({ label: note.pinned ? qsTr("Unpin") : qsTr("Pin to the top"), icon: "star", action: function () { win.togglePin(note.path); } });
        if (!note.locked)
            rows.push({ label: qsTr("Copy the note's text"), icon: "clip", action: function () {
                Quickshell.execDetached(["sh", "-c", 'wl-copy < "$1"', "sh", String(note.path)]); } });
        for (var i = 0; i < win.books.length; i++) {
            (function (b) {
                if (b !== String(note.book || "Notes"))
                    rows.push({ label: qsTr("Move to %1").arg(b), icon: "folder", action: function () { win.moveTo(note.path, b); } });
            })(win.books[i]);
        }
        rows.push({ label: note.locked ? qsTr("Unlock") : qsTr("Lock"), icon: "lock", action: function () {
            win.select(note.path);
            Qt.callLater(function () { if (note.locked) win.unlockCurrent(); else win.lockCurrent(); }); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Move to Trash"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "recoverable", action: function () {
            win.select(note.path);
            Qt.callLater(win.trashCurrent); } });
        return rows;
    }
    function openNoteMenu(note) {
        var r = win.noteMenu(note);
        if (r.length) Menu.openAtPointer(r, null, String(note.title || qsTr("Note")), 0, 0);
    }
    function openNewMenu() {
        Menu.openAtPointer([
            { label: qsTr("Blank note"), icon: "note", hint: "Ctrl+N", action: function () { win.createNote("blank"); } },
            { label: qsTr("Checklist"), icon: "task", action: function () { win.createNote("checklist"); } },
            { label: qsTr("Meeting notes"), icon: "list", action: function () { win.createNote("meeting"); } },
            { label: qsTr("Today's journal"), icon: "cal", action: function () { win.openToday(); } }
        ], null, qsTr("New"), 0, 0);
    }
    function openExportMenu() {
        Menu.openAtPointer([
            { label: qsTr("Export as PDF"), icon: "dl", action: function () { win.exportCurrent("pdf"); } },
            { label: qsTr("Export as Markdown"), icon: "dl", action: function () { win.exportCurrent("md"); } },
            { label: qsTr("Export as plain text"), icon: "dl", action: function () { win.exportCurrent("txt"); } },
            { label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printNote(); } },
            { separator: true },
            { label: qsTr("Copy as Markdown"), icon: "clip", action: function () { win.copyAs("md"); } },
            { label: qsTr("Copy as plain text"), icon: "clip", action: function () { win.copyAs("plain"); } }
        ], null, qsTr("Export"), 0, 0);
    }
    function openMoreMenu() {
        var n = win.currentNote;
        if (!n) return;
        var rows = [];
        if (!win.fullBar) {
            rows.push({ label: qsTr("Insert a picture…"), icon: "img", action: function () { win.pickPicture(); } });
            rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printNote(); } });
            rows.push({ label: qsTr("Export…"), icon: "dl", action: function () { Qt.callLater(win.openExportMenu); } });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Attach file…"), icon: "plus", hint: "Ctrl+Shift+A", action: function () { win.pickAttachment(); } });
        rows.push({ label: qsTr("Duplicate"), icon: "copy", action: function () { win.duplicateCurrent(); } });
        rows.push({ label: qsTr("Lock the note"), icon: "lock", action: function () { win.lockCurrent(); } });
        for (var i = 0; i < win.books.length; i++) {
            (function (b) {
                if (b !== String(n.book || "Notes"))
                    rows.push({ label: qsTr("Move to %1").arg(b), icon: "folder", action: function () { win.moveTo(n.path, b); } });
            })(win.books[i]);
        }
        Menu.openAtPointer(rows, null, String(n.title || qsTr("Note")), 0, 0);
    }
    function importFile(path) {
        win.flush();
        importProc.command = ["python3", win.io(), "import", path, win.book];
        importProc.running = false;
        importProc.running = true;
    }
    // ── PICTURES (audit Q1): a picture is a Markdown line  ![name](_media/file.png)  in the note's text; the file
    // lives in notes/_media beside the notes. Paste, drag a picture file onto the window, or insert from a file
    // (the Nyxus file picker). Split / Read show it inline; right-click it for Open / Copy / Remove.
    readonly property string mediaRoot: (Quickshell.env("HOME") || "") + "/.config/nyxus/notes"
    property bool canPicture: win.selectedPath.length > 0 && !win.shut
    function insertMd(md) {
        if (editor.text.trim().length === 0) { editor.text = qsTr("Untitled") + "\n\n"; editor.cursorPosition = win.clampPos(editor.length); }
        var t = String(editor.text), pos = win.clampPos(editor.cursorPosition);
        if (t.trim() === String(qsTr("Untitled"))) pos = t.length;     // a fresh note: the table / picture goes AFTER the title line
        // dropped / pasted while reading (the editor is not in use): it goes at the END of the note
        if (!editor.activeFocus && win.mode === "read") pos = t.length;
        // never above or inside the title line (the first line IS the note's title)
        var firstEnd = t.indexOf("\n");
        if (firstEnd < 0) firstEnd = t.length;
        if (pos <= firstEnd) pos = firstEnd;
        pos = win.clampPos(pos);
        var pre = (pos > 0 && t.charAt(pos - 1) !== "\n") ? "\n" : "";
        var post = (pos < t.length && t.charAt(pos) !== "\n") ? "\n" : "";
        var chunk = pre + md + "\n" + post;
        editor.insert(pos, chunk);
        editor.cursorPosition = win.clampPos(pos + chunk.length);
        Qt.callLater(win.flush);                       // a picture is saved at once, not at the next autosave
    }
    // Pictures AND other files (audit Q1). notes-io copies each one into notes/_media (pictures) or
    // notes/_media/files (anything else) and answers with the Markdown lines; they go into the note as ONE edit
    // that is saved at once (and is in the crash draft from the first keystroke-equivalent). MODE: "auto" (a real
    // picture shows inline, anything else becomes an attachment chip), "picture" or "file".
    function addPaths(paths, mode) {
        if (!win.canPicture) { win.say(qsTr("Open a note to put it in.")); return; }
        if (!paths || paths.length === 0) return;
        var op = mode === "picture" ? "addimage" : mode === "file" ? "addfile" : "add";
        var args = ["python3", win.io(), op, win.selectedPath];
        if (op === "addimage") args.push(String(paths[0])); else for (var i = 0; i < paths.length; i++) args.push(String(paths[i]));
        var into = win.selectedPath;
        win.runOp(args, function (j) { win.mediaAnswer(j, into, qsTr("Added")); });
    }
    function addPictureFile(path) { win.addPaths([String(path)], "picture"); }
    // one answer from notes-io (add / addimage / addfile / pasteimage): insert what came, say what did not
    function mediaAnswer(j, into, verb) {
        if (into !== win.selectedPath || win.shut) { win.say(qsTr("The note changed before the files arrived. Nothing was added.")); return false; }
        if (!(j && j.ok)) { win.say(j && j.error ? String(j.error) : qsTr("That could not be added.")); return false; }
        win.insertMd(String(j.md));
        var p = Number(j.pictures || (j.kind === "picture" ? 1 : 0)), f = Number(j.files || (j.kind === "file" ? 1 : 0));
        var what = p && f ? qsTr("%1 picture(s) and %2 file(s)").arg(p).arg(f)
                 : p > 1 ? qsTr("%1 pictures").arg(p) : p === 1 ? qsTr("Picture") : f > 1 ? qsTr("%1 files").arg(f) : qsTr("File");
        var errs = j.errors && j.errors.length ? j.errors : [];
        win.say(errs.length ? qsTr("%1 %2 · not added: %3").arg(what).arg(String(verb).toLowerCase()).arg(errs.join("; ")) : qsTr("%1 %2").arg(what).arg(String(verb).toLowerCase()));
        return true;
    }
    // Ctrl+V / Paste: a picture on the clipboard (a screenshot, a copied image) or copied files (from Files) go in
    // as pictures / attachments; anything else pastes as text exactly as before
    function pasteSmart() {
        if (win.shut || win.selectedPath.length === 0) return;
        var into = win.selectedPath;
        win.runOp(["python3", win.io(), "pasteimage", win.selectedPath], function (j) {
            if (j && j.none) { editor.paste(); return; }
            if (!j) { editor.paste(); return; }
            win.mediaAnswer(j, into, qsTr("Pasted"));
        });
    }
    property string pickMode: "picture"
    function pickPicture() { win.pickFor("picture"); }
    function pickAttachment() { win.pickFor("file"); }
    function pickFor(mode) {
        if (!win.canPicture) { win.say(qsTr("Open a note to put it in.")); return; }
        win.pickMode = mode;
        var out = (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/nyxus-notes-pick-" + Date.now();
        var spec = mode === "picture"
            ? JSON.stringify({ kind: "open", title: qsTr("Insert a picture"), accept: qsTr("Insert"),
                               filters: [{ name: qsTr("Pictures"), globs: ["*.png", "*.jpg", "*.jpeg", "*.gif", "*.webp", "*.bmp", "*.tif", "*.tiff"] }] })
            : JSON.stringify({ kind: "open", title: qsTr("Attach a file"), accept: qsTr("Attach"), multiple: true });
        pickProc.command = ["sh", "-c",
            'out="$1"; rm -f "$out"; n=0; while :; do r=$(qs ipc call files pickx "$out" "$2"); case "$r" in "not found"*) n=$((n+1)); [ $n -ge 6 ] && break; sleep 0.5;; *) break;; esac; done; case "$r" in "pick open") ;; *) echo "__ERR__ $r"; exit 0;; esac; ' +
            'n=0; while [ ! -s "$out" ] && [ $n -lt 4500 ]; do sleep 0.2; n=$((n+1)); done; cat "$out"; rm -f "$out"', "sh", out, spec];
        pickProc.running = false;
        pickProc.running = true;
    }
    Process {
        id: pickProc
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t.length === 0 || t === "__CANCEL__") return;
                if (t.indexOf("__ERR__") === 0) { win.say(qsTr("The file picker is busy. Close it and try again.")); return; }
                var ls = t.split("\n").filter(function (l) { return l.length > 0 && l.charAt(0) !== "#"; });
                if (ls.length === 0) return;
                win.addPaths(win.pickMode === "picture" ? [ls[0]] : ls, win.pickMode);
            }
        }
    }
    // Remove a picture / attachment line: ONE edit, saved at once, and the status line offers Undo (the file stays in
    // the notes folder, so Undo brings it straight back; Ctrl+Z in the editor works too)
    property var undoRemove: null           // { path, at, text, what }
    function removeLine(line, what) {
        if (win.shut) return;
        var ls = String(editor.text).split("\n");
        var re = what === "file" ? /^\s*\[[^\]]+\]\(_media\/[^)\s]+\)\s*$/ : /^\s*!\[[^\]]*\]\([^)\s]+\)\s*$/;
        if (line < 0 || line >= ls.length || !re.test(ls[line])) { win.say(qsTr("That is no longer there.")); return; }
        var a = 0;
        for (var i = 0; i < line; i++) a += ls[i].length + 1;
        a = win.clampPos(a);
        var b = Math.max(a, win.clampPos(a + ls[line].length + 1));
        var cut = String(editor.text).substring(a, b);
        editor.remove(a, b);
        win.dirty = true;
        Qt.callLater(win.flush);
        win.liveText = editor.text;
        win.undoRemove = { path: win.selectedPath, at: a, text: cut, what: what };
        win.say(what === "file" ? qsTr("Attachment removed from the note") : qsTr("Picture removed from the note"));
        undoTimer.restart();
    }
    function removePictureLine(line) { win.removeLine(line, "picture"); }
    function undoLastRemove() {
        var u = win.undoRemove;
        win.undoRemove = null;
        undoTimer.stop();
        if (!u || u.path !== win.selectedPath || win.shut) { win.say(qsTr("Nothing to undo here.")); return; }
        var at = win.clampPos(u.at);
        if (at > 0 && String(editor.text).charAt(at - 1) !== "\n") { editor.insert(at, "\n"); at = win.clampPos(at + 1); }
        render.refocusLine = String(editor.text).substring(0, at).split("\n").length - 1;
        editor.insert(at, u.text);
        win.dirty = true;
        Qt.callLater(win.flush);
        win.liveText = editor.text;
        win.say(u.what === "file" ? qsTr("Attachment is back") : qsTr("Picture is back"));
    }
    Timer { id: undoTimer; interval: 10000; onTriggered: win.undoRemove = null }
    // a picture's display size: small / medium (default) / full. ONE edit of that one line, saved at once.
    function setPictureSize(line, size) {
        if (win.shut) return;
        var ls = String(editor.text).split("\n");
        if (line < 0 || line >= ls.length) return;
        var nl = NM.picWithSize(ls[line], size);
        if (nl === null) { win.say(qsTr("That picture is no longer there.")); return; }
        if (nl === ls[line]) return;
        var a = 0;
        for (var i = 0; i < line; i++) a += ls[i].length + 1;
        var ra = win.clampPos(a), rb = Math.max(ra, win.clampPos(a + ls[line].length));
        editor.remove(ra, rb);
        editor.insert(ra, nl);
        win.dirty = true;
        win.liveText = editor.text;              // the drawn note follows at once, not at the next live tick
        Qt.callLater(win.flush);
        win.say(size === "small" ? qsTr("Picture: small") : size === "full" ? qsTr("Picture: full width") : qsTr("Picture: medium"));
    }
    function sizeOfLine(line) {
        var ls = String(editor.text).split("\n");
        var m = line >= 0 && line < ls.length ? ls[line].match(/^\s*!\[([^\]]*)\]/) : null;
        var s = m ? NM.picSize(m[1]) : "";
        return s.length ? s : "medium";
    }
    function openImageMenu(line, src) {
        var full = src.indexOf("/") === 0 ? src : win.mediaRoot + "/" + src;
        var cur = win.sizeOfLine(line);
        var rows = [
            { label: qsTr("View larger"), icon: "zoom", hint: "Enter", action: function () { win.viewPicture(full); } },
            { label: qsTr("Open in the viewer"), icon: "img", action: function () { Quickshell.execDetached(NyxOpen.open(full)); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { Quickshell.execDetached(["qs", "ipc", "call", "files", "at", full.replace(/\/[^\/]*$/, "")]); } },
            { label: qsTr("Copy picture"), icon: "copy", action: function () { Run.cmd(["sh", "-c", 'wl-copy -t "$(file --mime-type -b "$1")" < "$1"', "sh", full], function () { win.say(qsTr("Picture copied")); }, function (why) { win.say(qsTr("Couldn't copy the picture — %1").arg(why)); }); } }
        ];
        if (!win.shut) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Small"), hint: "1", check: cur === "small", action: function () { win.setPictureSize(line, "small"); } });
            rows.push({ label: qsTr("Medium"), hint: "2", check: cur === "medium", action: function () { win.setPictureSize(line, "medium"); } });
            rows.push({ label: qsTr("Full width"), hint: "3", check: cur === "full", action: function () { win.setPictureSize(line, "full"); } });
            rows.push({ separator: true });
            rows.push({ label: qsTr("Remove from the note"), icon: "x", hint: "Delete", danger: true, confirm: false, why: "undo-restores", action: function () { win.removeLine(line, "picture"); } });
        }
        Menu.openAtPointer(rows, null, qsTr("Picture"), 0, 0);
    }
    // an attachment opens with the default app only after notes-io says it is inside the notes folder and is not a
    // program / script / launcher; those are only ever shown in Files
    function openAttachment(src) {
        win.runOp(["python3", win.io(), "opencheck", String(src)], function (j) {
            if (!(j && j.ok)) { win.say(j && j.error ? String(j.error) : qsTr("That attachment could not be opened.")); return; }
            if (j.safe) { Quickshell.execDetached(NyxOpen.open(String(j.path))); win.say(qsTr("Opening %1").arg(String(j.path).replace(/^.*\//, ""))); }
            else {
                win.say(qsTr("Notes never runs programs or scripts. It is shown in Files instead."));
                Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(j.path).replace(/\/[^\/]*$/, "")]);
            }
        });
    }
    function openFileMenu(line, src) {
        var full = win.mediaRoot + "/" + src;
        var rows = [
            { label: qsTr("Open"), icon: "folder", hint: "Enter", action: function () { win.openAttachment(src); } },
            { label: qsTr("Show in Files"), icon: "folder", action: function () { Quickshell.execDetached(["qs", "ipc", "call", "files", "at", full.replace(/\/[^\/]*$/, "")]); } },
            { label: qsTr("Copy file path"), icon: "copy", action: function () { win.copyText(full); win.say(qsTr("Path copied")); } }
        ];
        if (!win.shut) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Remove from the note"), icon: "x", hint: "Delete", danger: true, confirm: false, why: "undo-restores", action: function () { win.removeLine(line, "file"); } });
        }
        Menu.openAtPointer(rows, null, qsTr("Attachment"), 0, 0);
    }
    // sizes for the chips the open note shows (asked once per change of the attachment set, never per keystroke)
    property var mediaInfo: ({})
    property string mediaKey: ""
    function refreshMediaInfo() {
        var srcs = [], bl = render.blocks || [];
        for (var i = 0; i < bl.length; i++) if (bl[i].type === "file") srcs.push(String(bl[i].src));
        var key = srcs.join("\n");
        if (key === win.mediaKey) return;
        win.mediaKey = key;
        if (srcs.length === 0) { win.mediaInfo = ({}); return; }
        win.runOp(["python3", win.io(), "mediainfo"].concat(srcs), function (j) { if (j) win.mediaInfo = j; });
    }
    Timer { id: mediaInfoTimer; interval: 700; onTriggered: win.refreshMediaInfo() }
    onLiveTextChanged: if (String(win.liveText).indexOf("](_media/") >= 0 || win.mediaKey.length) mediaInfoTimer.restart()
    // View larger: the picture over the note, fit to the window (decoded at the window's size, no bigger).
    // Esc / click outside / ✕ close; ← → step through the note's pictures; Enter opens it in the viewer.
    property string viewing: ""
    function notePictures() {
        var out = [], bl = render.blocks || [];
        for (var i = 0; i < bl.length; i++) if (bl[i].type === "image") out.push(bl[i].src.indexOf("/") === 0 ? bl[i].src : win.mediaRoot + "/" + bl[i].src);
        return out;
    }
    property var viewFrom: null                  // what had the keyboard before View larger (it gets it back on close)
    function viewPicture(full) {
        if (win.viewing.length === 0 && !win.viewFrom) win.viewFrom = win.activeFocusItem || null;
        win.viewing = String(full);
        Qt.callLater(function () { lightbox.forceActiveFocus(); });
    }
    function stepPicture(d) {
        var ps = win.notePictures(), i = ps.indexOf(win.viewing);
        if (ps.length < 2 || i < 0) return;
        win.viewing = ps[(i + d + ps.length) % ps.length];
    }
    function closePicture() {
        var back = win.viewFrom;
        win.viewing = "";
        win.viewFrom = null;
        if (back && back.visible) back.forceActiveFocus(); else if (win.mode !== "read") editor.forceActiveFocus();
    }
    // Print: the note as a document (title, text, its pictures)
    function printNote() {
        if (win.selectedPath.length === 0 || win.shut) return;
        win.flush();
        var ls = editor.text.replace(/\r/g, "").split("\n"), blocks = [], buf = [];
        var title = String(ls.shift() || "").replace(/^#+\s*/, "").trim() || win.currentTitle;
        for (var i = 0; i < ls.length; i++) {
            var fm = ls[i].match(/^\s*\[([^\]]+)\]\(_media\/[^)\s]+\)\s*$/);
            if (fm) { buf.push(qsTr("[attachment not printed: %1]").arg(fm[1])); continue; }
            var m = ls[i].match(/^\s*!\[[^\]]*\]\(([^)\s]+)\)\s*$/);
            if (m) {
                if (buf.length) { blocks.push({ t: "text", text: buf.join("\n") }); buf = []; }
                blocks.push({ t: "image", path: m[1].indexOf("/") === 0 ? m[1] : win.mediaRoot + "/" + m[1] });
            } else buf.push(ls[i]);
        }
        if (buf.length) blocks.push({ t: "text", text: buf.join("\n") });
        prn.open({ kind: "note", title: title, blocks: blocks });
    }
    // Trash while unsaved: the typed text is written to the note FIRST (so the Trash copy is the latest text), and the
    // move waits for that write to land. notes-io then empties this note's draft, so it never comes back "(recovered)".
    property string trashAfterSave: ""
    // Q-020d D1: from the confirming Trash click until the move answers the editor is read-only, so no keystroke can
    // land in a note that is on its way to the Trash (it would be lost with nothing to save it to).
    property bool trashing: false
    function trashCurrent() {
        if (win.selectedPath.length === 0)
            return;
        win.trashing = true;
        if (win.dirty && !win.shut) {
            win.trashAfterSave = win.selectedPath;
            win.flush(true);
            if (!win.dirty) return;            // the write is on its way: onSaved starts the move
            win.trashAfterSave = "";
            win.trashing = false;
            return;
        }
        win.startTrash();
    }
    function startTrash() {
        win.trashAfterSave = "";
        if (win.selectedPath.length === 0) {
            win.trashing = false;
            return;
        }
        win.trashing = true;
        trashProc.command = ["python3", win.io(), "trash", win.selectedPath];
        trashProc.running = false;
        trashProc.running = true;
    }

    function lockCurrent() {
        if (win.selectedPath.length === 0 || win.shut)
            return;
        win.flush();
        win.loading = true;
        lockProc.command = ["python3", win.io(), "lock", win.selectedPath];
        lockProc.running = false;
        lockProc.running = true;
    }

    function unlockCurrent() {
        if (win.selectedPath.length === 0 || !win.noteLocked)
            return;
        win.loading = true;
        lockProc.command = ["python3", win.io(), "unlock", win.selectedPath];
        lockProc.running = false;
        lockProc.running = true;
    }

    function collectHits(hay, needle) {
        var out = [];
        if (!needle || !needle.length || !hay || !hay.length)
            return out;
        var h = hay.toLowerCase();
        var n = needle.toLowerCase();
        var p = 0;
        var step = Math.max(1, n.length);
        while (true) {
            var j = h.indexOf(n, p);
            if (j < 0)
                break;
            out.push(j);
            p = j + step;
        }
        return out;
    }

    function clampPos(pos) {
        var n = editor.length;
        var p = Math.floor(Number(pos));
        if (!isFinite(p) || n <= 0)
            return 0;
        return Math.max(0, Math.min(n, p));
    }

    function selectRange(start, end) {
        let a = win.clampPos(start);
        let b = win.clampPos(end);
        if (b < a) {
            const tmp = a;
            a = b;
            b = tmp;
        }
        editor.select(a, b);
    }

    function matchRect(start, len) {
        if (typeof editor.positionToRectangle !== "function")
            return { x: 0, y: 0, w: 0, h: 0 };
        var n = editor.length;
        var s = Math.floor(Number(start));
        var l = Math.floor(Number(len));
        if (n <= 0 || !isFinite(s) || !isFinite(l) || l <= 0 || s < 0 || s >= n)
            return { x: 0, y: 0, w: 0, h: 0 };
        var end = Math.min(n - 1, s + Math.max(0, l - 1));
        try {
            var a = editor.positionToRectangle(s);
            var b = editor.positionToRectangle(end);
            var w = (a.y === b.y) ? Math.max(2, (b.x + b.width) - a.x)
                                  : Math.max(a.width, 2) * Math.min(l, 24);
            return { x: a.x, y: a.y, w: w, h: Math.max(a.height, 1) };
        } catch (e) {
            return { x: 0, y: 0, w: 0, h: 0 };
        }
    }

    function recomputeFind() {
        if (win.shut) {
            win.findHits = [];
            win.findAt = 0;
            return;
        }
        var hits = win.collectHits(editor.text, win.findNeedle);
        win.findHits = hits;
        if (win.findAt >= hits.length)
            win.findAt = Math.max(0, hits.length - 1);
    }

    function findStep(dir) {
        win.findArmed = true;
        win.recomputeFind();
        var n = win.findHits.length;
        if (n === 0)
            return;
        var i = win.findAt + dir;
        if (i < 0)
            i = n - 1;
        if (i >= n)
            i = 0;
        win.findAt = i;
        win.findReveal();
    }

    function findReveal() {
        if (!win.findArmed || win.findHits.length === 0)
            return;
        var idx = Math.max(0, Math.min(win.findHits.length - 1, win.findAt));
        var i = win.findHits[idx];
        var n = win.findNeedle.length;
        var len = editor.length;
        if (len <= 0 || i < 0 || i >= len || n <= 0)
            return;
        win.selectRange(i, i + n);
        var r = editor.cursorRectangle;
        var top = editFlick.contentY;
        var bot = top + editFlick.height;
        if (r.y < top)
            editFlick.contentY = Math.max(0, r.y - Theme.s4);
        else if (r.y + r.height > bot)
            editFlick.contentY = Math.max(0, r.y + r.height - editFlick.height + Theme.s4);
    }

    function ageText(mtime) {
        var a = NM.agoOf(mtime, win.ageNow);
        switch (a.k) {
        case "now": return qsTr("just now");
        case "m": return qsTr("%1m ago").arg(a.n);
        case "h": return qsTr("%1h ago").arg(a.n);
        case "d": return qsTr("%1d ago").arg(a.n);
        }
        return Qt.formatDateTime(new Date(mtime * 1000), "dd MMM");
    }

    onOpenChanged: {
        if (win.open) {
            win.now = new Date();
            win.refreshBooks();
            win.refresh();
        } else {
            win.flush();
        }
    }
    onVisibleChanged: if (win.visible) {
        win.now = new Date();
        win.scanDrafts();
        if (win.rescued.length) win.say(qsTr("Recovered %n unsaved note(s)", "", win.rescued.length));
        win.refreshBooks();
        win.refresh();
    }

    Shortcut {
        sequences: ["Ctrl+F"]
        enabled: win.visible && !win.shut && win.selectedPath.length > 0 && win.scope !== "tasks" && win.mode !== "read"
        onActivated: { win.findOpen = true; Qt.callLater(function () { findField.inputItem.forceActiveFocus(); }); }
    }
    Shortcut {
        sequences: ["Ctrl+K"]
        enabled: win.visible && win.sidebarOn
        onActivated: queryField.inputItem.forceActiveFocus()
    }
    Shortcut {
        sequences: ["Ctrl+S"]
        enabled: win.visible
        onActivated: win.flush()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+P"]
        enabled: win.visible && win.selectedPath.length > 0
        onActivated: win.togglePin("")
    }
    // Ctrl+P prints, as in every document app (pin moved to Ctrl+Shift+P)
    Shortcut {
        sequences: ["Ctrl+P"]
        enabled: win.visible && win.selectedPath.length > 0 && !win.shut
        onActivated: win.printNote()
    }
    Shortcut {
        sequences: ["Ctrl+Alt+T"]
        enabled: win.visible && win.selectedPath.length > 0 && !win.shut && win.mode !== "read"
        onActivated: tableSheet.open()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+I"]
        enabled: win.visible && win.canPicture
        onActivated: win.pickPicture()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+A"]
        enabled: win.visible && win.canPicture
        onActivated: win.pickAttachment()
    }
    Shortcut { sequences: ["Ctrl+1"]; enabled: win.visible && win.markdownOn; onActivated: win.viewMode = "write" }
    Shortcut { sequences: ["Ctrl+2"]; enabled: win.visible && win.markdownOn && win.wide; onActivated: win.viewMode = "split" }
    Shortcut { sequences: ["Ctrl+3"]; enabled: win.visible && win.markdownOn; onActivated: win.viewMode = "read" }
    Shortcut { sequences: ["Ctrl+Shift+T"]; enabled: win.visible; onActivated: win.scope = "tasks" }
    // the next / previous note, from anywhere in the window
    Shortcut { sequences: ["Alt+Down"]; enabled: win.visible; onActivated: win.stepNote(1) }
    Shortcut { sequences: ["Alt+Up"]; enabled: win.visible; onActivated: win.stepNote(-1) }
    Shortcut {
        sequences: ["Ctrl+N"]
        enabled: win.visible
        onActivated: win.createNote("blank")
    }
    Shortcut {
        sequences: ["Ctrl+H"]
        enabled: win.visible && !win.noteLocked && win.markdownOn
        onActivated: win.viewMode = win.mode === "read" ? "write" : "read"
    }
    Shortcut {
        sequences: ["Ctrl+B"]
        enabled: win.visible && !win.shut && editor.activeFocus
        onActivated: win.wrapSel("**", "**")
    }
    Shortcut {
        sequences: ["Ctrl+I"]
        enabled: win.visible && !win.shut && editor.activeFocus
        onActivated: win.wrapSel("*", "*")
    }
    Shortcut {
        sequences: ["Ctrl+Return", "Ctrl+Enter"]
        enabled: win.visible && !win.shut && editor.activeFocus
        onActivated: win.toggleBoxHere()
    }
    Shortcut {
        sequences: ["Ctrl+."]
        enabled: win.visible && !win.shut && editor.activeFocus
        onActivated: win.openSpellMenu()
    }
    Shortcut {
        sequences: ["Escape"]
        enabled: win.visible && (findField.editing || win.findOpen)
        onActivated: {
            findField.text = "";
            win.findNeedle = "";
            win.findHits = [];
            win.findArmed = false;
            win.findOpen = false;
            editor.forceActiveFocus();
        }
    }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "notes"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.notesOpen = true;
            win.refresh();
            return "notes";
        }
        function focuseditor(): string { editor.forceActiveFocus(); return String(editor.activeFocus); }
        function reload(): string { noteFile.reload(); return "reloading"; }
        function pending(): string { return JSON.stringify({ dirty: win.dirty, loading: win.loading, saved: win.savedAt, text: editor.text }); }
        function dismiss(): string {
            win.flush();
            Bus.notesOpen = false;
            return "hidden";
        }
        function at(path: string): string {
            Bus.notesOpen = true;
            Quickshell.execDetached(NyxOpen.note(path));   // Start ▸ RECENT: this app opened it
            win.pendingOpen = path;
            win.refresh();
            return path;
        }

        // ── scripting doors: read the list, step through it, switch the view, list a note's menu rows.
        // They never create, change or trash a note.
        function state(): string {
            return JSON.stringify({ open: Bus.notesOpen, scope: win.scope, key: win.scopeKey, notes: win.shownCount,
                                    all: win.notes.length, mode: win.mode, locked: win.noteLocked,
                                    open_tasks: win.tally.open, query: win.query });
        }
        function step(d: int): string { win.stepNote(d); return "stepped"; }
        function printstate(): string { return prn.state(); }
        function picture(path: string): string { win.addPictureFile(path); return "adding"; }
        function pickpicture(): string { win.pickPicture(); return "picking"; }
        function attach(path: string): string { win.addPaths([path], "file"); return "attaching"; }
        // read-only: what the open note shows (pictures + attachments), the lightbox and the Undo offer
        function media(): string {
            var bl = render.blocks || [], pics = [], files = [];
            for (var i = 0; i < bl.length; i++) {
                if (bl[i].type === "image") pics.push({ line: bl[i].line, alt: bl[i].alt, size: bl[i].size || "medium", src: bl[i].src });
                else if (bl[i].type === "file") files.push({ line: bl[i].line, name: bl[i].name, src: bl[i].src });
            }
            return JSON.stringify({ pictures: pics, files: files, viewing: win.viewing, undo: win.undoRemove !== null,
                                    dirty: win.dirty, saved: win.savedAt, flash: win.flash, mode: win.mode, info: win.mediaInfo });
        }
        function view(scope: string, key: string): string { win.scope = scope; win.scopeKey = key; return scope; }
        function search(q: string): string { win.query = q; queryField.text = q; return String(win.shownCount); }
        function menu(i: int): string {
            var v = [], k;
            for (k = 0; k < win.listRows.length; k++) if (win.listRows[k].kind === "note") v.push(win.listRows[k].note);
            if (i < 0 || i >= v.length) return "no such note";
            var r = win.noteMenu(v[i]), out = [];
            for (k = 0; k < r.length; k++) out.push(r[k].separator ? "|" : String(r[k].label));
            return out.join(" / ");
        }
    }

    Process {
        id: listProc
        property bool got: false                 // this reading gave the notes
        property bool gotOut: false
        property bool gotExit: false
        property int exitCode: 0
        property string rawOut: ""
        running: false
        onRunningChanged: if (!listProc.running) listEnd.restart()
        command: ["python3", win.io(), "index"]
        onExited: function (code) {
            listProc.exitCode = code;
            listProc.gotExit = true;
            if (code !== 0 && code !== 15) console.warn("[Notes] note index exited code " + code);
            win.finishIndex();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                listProc.rawOut = String(this.text);
                listProc.gotOut = true;
                win.finishIndex();
            }
        }
    }
    // a reading that was stopped for a newer one is still running here, and that one tells
    Timer { id: listEnd; interval: 400; onTriggered: if (!listProc.running && !listProc.got) { win.indexBad = true; if (!win.indexError.length) win.indexError = qsTr("Could not read your notes."); } }
    Timer { id: refreshTimer; interval: 350; onTriggered: win.refresh() }
    Timer { id: flashTimer; interval: 6000; onTriggered: win.flash = "" }
    Timer { id: liveTimer; interval: 140; onTriggered: win.liveText = editor.text }

    Process {
        id: booksProc
        running: false
        command: ["python3", win.io(), "books"]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] notebook list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var rows = JSON.parse(String(this.text));
                    if (rows && rows.length)
                        win.books = rows;
                } catch (e) { }
            }
        }
    }

    Process {
        id: bookProc
        running: false
        command: ["python3", win.io(), "create-book", "Notes"]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] notebook create exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j && j.ok && j.book) {
                        win.scope = "folder";
                        win.scopeKey = j.book;
                        win.namingBook = false;
                    }
                } catch (e) { }
                win.refreshBooks();
                win.refresh();
            }
        }
    }

    Process {
        id: createProc
        running: false
        command: ["python3", win.io(), "create", "Notes"]
        onExited: function (code) {
            if (code === 0) return;
            console.warn("[Notes] note create exited code " + code);
            win.newKind = false;
            if (code === 1) win.say(qsTr("The note could not be made. Check that the disk is not full."));       // else it was stopped by the next one
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var p = String(this.text).trim();
                if (p.length === 0)
                    return;
                win.pendingOpen = p;
                if (win.newKind) win.newNotePath = p;
                win.newKind = false;
                win.refresh();
            }
        }
    }

    Process {
        id: opProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) { win.opExit = true; win.opMaybe(); }
        stdout: StdioCollector {
            onStreamFinished: { win.opText = String(this.text); win.opOut = true; win.opMaybe(); }
        }
    }

    Process {
        id: importProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) {
            if (code === 0) return;
            console.warn("[Notes] import was refused (code " + code + "): not a text file, or too large, or the disk is full");
            if (code === 1) win.say(qsTr("That file did not become a note: it is no text, too large, or the disk is full."));
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var p = String(this.text).trim();
                if (p.length === 0) return;
                win.pendingOpen = p;
                win.refresh();
            }
        }
    }
    Process { id: bakProc; running: false; command: ["python3", win.io(), "list"] }
    Process {
        id: trashProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) { win.trashing = false; if (code !== 0) console.warn("[Notes] note trash exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (!j || !j.ok) {
                    // The Trash step failed: nothing was deleted. Say so and keep the note open.
                    ask.show({ title: qsTr("Could not move the note to the Trash"),
                               body: (j && j.error) ? j.error : qsTr("The Trash did not answer. The note was NOT deleted; it is still in your notes."),
                               choices: [], cancelLabel: qsTr("OK") }, null);
                    win.refresh();
                    return;
                }
                win.selectedPath = "";
                win.fileLocked = false;
                win.loading = true;
                win.spellMiss = [];
                win.findHits = [];
                editor.text = "";
                win.liveText = "";
                win.dirty = false;
                win.loading = false;
                win.refresh();
            }
        }
    }

    Process {
        id: lockProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] note lock exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var lj = JSON.parse(String(this.text));
                    if (lj && lj.ok === false)
                        ask.show({ title: qsTr("Could not lock or unlock the note"), body: String(lj.error || "") + " " + qsTr("The note was left as it was."), choices: [], cancelLabel: qsTr("OK") }, null);
                } catch (e) { }
                win.dirty = false;
                win.refresh();
                noteFile.reload();
            }
        }
    }

    FileView {
        id: draftFile
        path: win.draftReady
        blockLoading: true
        printErrors: false
    }
    Timer { id: draftTimer; interval: 150; repeat: false; onTriggered: win.writeDraft() }
    FileView {
        id: noteFile
        path: win.selectedPath
        watchChanges: true
        printErrors: false
        onFileChanged: noteFile.reload()
        onLoadFailed: function (error) {
            // words typed into this very note stay and are written; a note that is being moved or thrown away is no fault
            if (win.selectedPath.length === 0 || win.trashing || win.movingPath === win.selectedPath
                    || (win.dirty && win.loadedPath === win.selectedPath)) { win.loading = false; return; }
            saveTimer.stop();
            draftTimer.stop();
            flushRetry.stop();
            win.loading = true;
            editor.text = "";
            win.liveText = "";
            win.dirty = false;
            win.diskSig = "";
            win.savedAt = "";
            win.fileLocked = false;
            win.spellMiss = [];
            win.pendingLine = -1;
            win.loadedPath = "";
            win.loadError = qsTr("This note couldn't be read (%1). Nothing was overwritten.").arg(
                error === FileViewError.PermissionDenied ? qsTr("its file may not be opened")
                : error === FileViewError.FileNotFound ? qsTr("its file is not there any more") : FileViewError.toString(error));
            win.loading = false;
            win.recomputeFind();
        }
        onSaved: {
            var donePath = win.savingPath;
            win.savingPath = "";
            win.savingTitle = "";
            if (win.saveErrorPath.length === 0 || win.saveErrorPath === donePath || win.saveErrorPath === win.selectedPath) {
                win.saveError = "";
                win.saveErrorPath = "";
            }
            if (win.trashAfterSave.length && win.trashAfterSave === win.selectedPath) Qt.callLater(win.startTrash);
            // empty the draft of the note that was just written. If the window has moved to another note meanwhile,
            // draftFile now points at THAT note's draft (maybe a crash draft not yet read): clear the saved one by path.
            var sd = win.savedDraft;
            win.savedDraft = "";
            if (!sd.length) return;
            if (sd === win.draftReady && win.slotNote === win.selectedPath) {
                if (!win.dirty && win.recovering !== win.selectedPath) draftFile.setText("");
            } else {
                win.runOp(["python3", win.io(), "draft-clear", sd], null);
            }
        }
        onSaveFailed: function (error) {
            var failedPath = win.savingPath.length > 0 ? win.savingPath : win.selectedPath;
            var failedName = win.savingTitle.length > 0 ? win.savingTitle : win.noteLabelOf(failedPath);
            var sameNote = failedPath.length === 0 || failedPath === win.selectedPath;
            win.savingPath = "";
            win.savingTitle = "";
            win.trashAfterSave = "";
            win.trashing = false;
            if (sameNote) {
                // The note is NOT on disk: keep it marked unsaved, keep retrying on the
                // autosave timer, and say so in plain words.
                win.dirty = true;
                win.saveErrorPath = failedPath;
                win.saveError = qsTr("This note could not be saved (%1). Your text is still in the window; nothing was lost. Check the disk space and try again.").arg(String(error));
                // FileView takes the same words a second time for written already and answers nothing: they would count as saved, and be
                // gone with the next reading. Reading the file anew, after this handler, makes it forget them; until then no save begins,
                // also not the one of the page that loses the keys to the dialog: flushRetry tries again (T-0269)
                if (win.selectedPath.length > 0 && win.loadedPath === win.selectedPath) { win.loading = true; Qt.callLater(noteFile.reload); }
                ask.show({ title: qsTr("Note not saved"), body: win.saveError, choices: [], cancelLabel: qsTr("OK") }, null);
            } else {
                // User already switched to another note before this save failed (PRP-0552):
                // name the failed note in the banner/dialog and do NOT mark the newly opened note dirty or NOT SAVED.
                var label = failedName.length > 0 ? failedName : qsTr("Previous note");
                var msg = qsTr("“%1” could not be saved (%2). Check the disk space and reopen it to try again.").arg(label).arg(String(error));
                win.saveErrorPath = failedPath;
                win.saveError = msg;
                win.say(msg);
                ask.show({ title: qsTr("“%1” not saved").arg(label), body: msg, choices: [], cancelLabel: qsTr("OK") }, null);
            }
        }
        onLoaded: {
            win.loading = true;
            if (win.dirty && win.loadedPath === win.selectedPath) {      // an unsaved edit of this note always wins over a reload of its file
                win.loading = false;
                return;
            }
            win.loadError = "";
            win.loadedPath = win.selectedPath;
            var t = noteFile.text() || "";
            var locked = t.indexOf(win.lockMark) === 0;
            win.fileLocked = locked;
            if (locked) {
                if (editor.text !== "")
                    editor.text = "";
                win.liveText = "";
                win.dirty = false;
                win.loading = false;
                win.spellMiss = [];
                win.recomputeFind();
                return;
            }
            if (editor.text !== t) {
                win.spellMiss = [];
                editor.text = t;
            }
            win.liveText = t;
            win.dirty = false;
            win.loading = false;
            win.diskSig = win.textSig(t);
            win.recomputeFind();
            win.tryRecover(t);
            spellDebounce.restart();
            if (win.newNotePath.length > 0 && win.newNotePath === win.selectedPath) {
                win.newNotePath = "";
                var nl0 = t.indexOf("\n");
                var focusTitle = function () {
                    editor.forceActiveFocus();
                    win.selectRange(0, nl0 < 0 ? editor.length : nl0);
                };
                Qt.callLater(focusTitle);
            }
            if (win.pendingLine >= 0) {
                var pl = win.pendingLine;
                win.pendingLine = -1;
                Qt.callLater(function () { win.gotoLine(pl); });
            }
            // keep one previous copy of the note as it was when opened (outside the notes folder)
            if (win.bakDone !== win.selectedPath && win.selectedPath.length) {
                win.bakDone = win.selectedPath;
                bakProc.command = ["python3", win.io(), "backup", win.selectedPath];
                bakProc.running = false;
                bakProc.running = true;
            }
        }
    }

    Timer {
        id: flushRetry
        interval: 400
        repeat: false
        onTriggered: {
            win.flush();
            if (win.dirty && !win.shut) restart();
            else if (win.pendingOpen.length > 0 && !win.dirty) { var p = win.pendingOpen; win.pendingOpen = ""; win.select(p); }
        }
    }
    // closing the window, or the shell going down, must not lose the last edit: write it now, in this call
    Component.onDestruction: {
        if (win.dirty && win.selectedPath.length > 0 && !win.shut) {
            noteFile.blockWrites = true;
            win.flush(true);
        }
    }
    Timer {
        id: saveTimer
        interval: Math.max(1, win.autosaveSecs) * 1000
        onTriggered: win.flush()
    }
    Timer {
        id: spellDebounce
        interval: 480
        onTriggered: win.runSpell()
    }
    FileView {
        id: spellDraft
        path: win.spellPath()
        printErrors: false
        onLoaded: { }
        onSaved: {
            spellProc.command = ["python3", win.spellIo(), "file", win.spellPath()];
            spellProc.running = false;
            spellProc.running = true;
        }
    }
    Process {
        id: spellProc
        running: false
        command: ["python3", win.spellIo(), "file", win.spellPath()]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] spell check exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.spellMiss = j.miss || [];
                } catch (e) { }
            }
        }
    }
    Connections {
        target: Bus
        function onEmojiPicked(glyph) {
            if (!win.wantEmoji)
                return;
            win.wantEmoji = false;
            if (win.shut)
                return;
            editor.insert(editor.cursorPosition, glyph);
            editor.forceActiveFocus();
        }
        function onEmojiOpenChanged() {
            if (Bus.emojiOpen && win.visible && !win.shut
                    && (editor.activeFocus || win.wantEmoji))
                win.wantEmoji = true;
        }
    }

    component Ghost: AppGhost {}

    // ── craft v2 ─────────────────────────────────────────────────────────────────
    // a reading as a bar: velvet plum at the root, the look's light at the value. Drawn once per change, no clock.
    component PlumBar: Item {
        id: pb
        property real value: 0
        property real _v: Math.max(0, Math.min(1, pb.value))
        Behavior on _v { NumberAnimation { duration: Theme.durRise; easing.type: Easing.OutCubic } }
        implicitWidth: 64; implicitHeight: 4
        Rectangle { anchors.fill: parent; radius: height / 2; color: Theme.mxBleed ? Theme.mbTrk : Theme.swaMatteTrackOff }
        Rectangle {
            visible: pb._v > 0
            width: Math.max(height, Math.round(parent.width * pb._v)); height: parent.height; radius: height / 2
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.calTodayPool }
                GradientStop { position: 0.7; color: Theme.swaTextLabel }
                GradientStop { position: 1; color: Theme.swaIcePrime } }
        }
    }
    // one key of the format strip: a plum glow under the pointer, a small settle under the finger, and lit
    // while the caret's line is already what the key makes
    component FmtKey: Item {
        id: fk
        property string icon: ""
        property string mark: ""
        property string tip: ""
        property string keys: ""
        property bool on: false
        property bool heavy: false
        property bool slant: false
        signal tapped()
        readonly property color ink: fk.on || fkHov.hovered || fk.activeFocus ? Theme.swaTextValue : Theme.swaTextSoft
        implicitWidth: Math.max(26, fkT.visible ? Math.ceil(fkT.implicitWidth) + 2 * Theme.s3 : 0)
        implicitHeight: 24
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: fk.tip
        Accessible.checkable: true
        Accessible.checked: fk.on
        Accessible.onPressAction: fk.tapped()
        Keys.onReturnPressed: fk.tapped()
        Keys.onEnterPressed: fk.tapped()
        Keys.onSpacePressed: fk.tapped()
        scale: fkTap.pressed ? 0.93 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
        Rectangle {
            anchors.fill: parent; radius: height / 2; antialiasing: true
            opacity: fkTap.pressed ? 1 : fkHov.hovered ? 0.85 : fk.on ? 0.6 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.45) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.95) } }
        }
        FocusRing { anchors.fill: parent; radius: height / 2; active: fk.activeFocus }
        SetGlyph { mx: Theme.mx; visible: fk.icon !== ""; anchors.centerIn: parent; name: fk.icon !== "" ? fk.icon : "note"; size: 14; color: fk.ink }
        Text {
            id: fkT
            visible: fk.icon === ""
            anchors.centerIn: parent
            text: fk.mark; textFormat: Text.PlainText
            color: fk.ink
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.italic: fk.slant
            font.weight: fk.heavy ? Font.Bold : Font.Medium
            renderType: Theme.textCrisp
        }
        Rectangle { visible: fk.on; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 3; width: 10; height: 2; radius: 1; color: Theme.swaAccentIce }
        KitTip { mx: Theme.mx; hovered: fkHov.hovered; text: fk.tip; kbd: fk.keys }
        HoverHandler { id: fkHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: fkTap; onTapped: fk.tapped() }
    }
    // the keys of one kind, in one pill
    component FmtPill: Item {
        id: fp
        default property alias keysIn: fpRow.data
        implicitWidth: fpRow.implicitWidth + 4
        implicitHeight: 28
        // the velvet plum, thin: it holds the keys together without being a second surface on the page
        Rectangle { visible: Theme.mxBleed; anchors.fill: parent; radius: 14; antialiasing: true
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.5) }
                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.24) } } }
        Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: 14; color: Theme.soften(Theme.swaWashInk, Theme.aFaint) }
        Row { id: fpRow; anchors.centerIn: parent }
    }
    // a figure and its word on the telemetry line
    component Figure: Row {
        id: fg
        property string value: ""
        property string unit: ""
        spacing: Theme.s1
        Text { id: fgV; text: fg.value; textFormat: Text.PlainText; color: Theme.swaTextValue
               font.family: Theme.swaNum; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
        Text { anchors.baseline: fgV.baseline; text: fg.unit; textFormat: Text.PlainText; color: Theme.swaTextLabel
               font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
    }

    // Dropped files: with a note open, pictures go INTO it (shown inline) and any other file is ATTACHED (a chip),
    // all in ONE edit; a plain-text note file (.md / .txt / .markdown) still becomes a new note (a copy), as before.
    // With no note open (or a locked one), a text file becomes a new note.
    DropArea {
        id: dropZone
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            var ins = [], notes = [];
            for (var i = 0; drop.urls && i < drop.urls.length; i++) {
                var u = String(drop.urls[i]);
                if (u.indexOf("file://") !== 0) continue;
                var p = decodeURIComponent(u.substring(7));
                if (/\.(md|markdown|txt)$/i.test(p) || !win.canPicture) notes.push(p); else ins.push(p);
            }
            if (ins.length === 0 && notes.length === 0) return;
            if (ins.length > 0) win.addPaths(ins, "auto");
            for (var k = 0; k < notes.length; k++) win.importFile(notes[k]);
            drop.accept(Qt.CopyAction);
        }
    }
    // while files are dragged over the window: a copper rim + one line saying what will happen
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaWeave, Theme.aFaint); SwaPool {}
        anchors.fill: parent; anchors.margins: Theme.s2; z: 80
        visible: dropZone.containsDrag
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWeave, Theme.aFaint)
        radius: Theme.r2
        border.width: 2; border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaWeave, Theme.aFocus)) : Theme.soften(Theme.swaWeave, Theme.aFocus)
        Text {
            anchors.centerIn: parent
            text: win.canPicture ? qsTr("Drop to add to this note — pictures show inline, other files attach") : qsTr("Drop a text file to make it a note")
            textFormat: Text.PlainText
            color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ── RAIL: Library · Folders · Tags ──────────────────────────
        AppRail {
            id: rail
            visible: win.railOn
            narrow: true

            AppNav { cap: qsTr("Library") }
            AppNav {
                icon: "note"; label: qsTr("All notes"); count: win.lost ? "" : String(win.notes.length)
                current: win.scope === "all" && win.query.trim() === ""
                onTapped: { win.scope = "all"; win.query = ""; queryField.text = ""; }
            }
            AppNav {
                icon: "star"; label: qsTr("Pinned"); count: win.tally.pinned > 0 ? String(win.tally.pinned) : ""
                current: win.scope === "pinned"
                onTapped: { win.scope = "pinned"; win.query = ""; queryField.text = ""; }
            }
            AppNav {
                icon: "task"; label: qsTr("Tasks"); count: win.tally.open > 0 ? String(win.tally.open) : ""
                current: win.scope === "tasks"
                onTapped: win.scope = "tasks"
            }
            AppNav {
                icon: "cal"; label: qsTr("Today's journal")
                onTapped: win.openToday()
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.rightMargin: Theme.s4
                Layout.preferredHeight: 32
                spacing: Theme.s3
                AppCap {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s5
                    Layout.alignment: Qt.AlignBottom
                    Layout.bottomMargin: Theme.s2
                    label: qsTr("Folders")
                }
                Ghost {
                    compact: true
                    icon: win.namingBook ? "x" : "plus"
                    onTapped: {
                        win.namingBook = !win.namingBook;
                        if (win.namingBook) Qt.callLater(function () { bookName.inputItem.forceActiveFocus(); });
                    }
                }
            }
            SetField {
                id: bookName
                visible: win.namingBook
                Layout.fillWidth: true
                Layout.rightMargin: Theme.s4
                placeholder: qsTr("Folder name, then Enter")
                inputItem.Keys.onReturnPressed: function (e) {
                    win.createBook(bookName.text);
                    bookName.text = "";
                    e.accepted = true;
                }
                inputItem.Keys.onEscapePressed: function (e) {
                    win.namingBook = false;
                    bookName.text = "";
                    e.accepted = true;
                }
            }
            Repeater {
                model: win.books
                delegate: AppNav {
                    required property string modelData
                    icon: "folder"; label: modelData
                    count: win.lost ? "" : String(win.tally.folders[modelData] || 0)
                    current: win.scope === "folder" && win.scopeKey === modelData && win.query.trim() === ""
                    onTapped: { win.scope = "folder"; win.scopeKey = modelData; win.query = ""; queryField.text = ""; }
                }
            }

            AppNav { cap: qsTr("Tags"); visible: win.tally.tags.length > 0 }
            Repeater {
                model: win.tally.tags
                delegate: AppNav {
                    required property var modelData
                    icon: "bookmark"; label: "#" + modelData.tag; count: String(modelData.count)
                    current: win.scope === "tag" && win.scopeKey === modelData.tag && win.query.trim() === ""
                    onTapped: { win.scope = "tag"; win.scopeKey = modelData.tag; win.query = ""; queryField.text = ""; }
                }
            }
            // one-surface-1212: Notes' one drawing: the week's writing, a column a day, today on the right (the Vitals strip)
            AppNav { cap: qsTr("This week"); visible: Theme.mxBleed && !win.lost }
            AppWeek {
                visible: Theme.mxBleed && !win.lost
                counts: win.weekCounts
                note: win.weekTotal === 0 ? qsTr("Nothing written this week") : win.weekTotal === 1 ? qsTr("1 note edited this week") : qsTr("%1 notes edited this week").arg(win.weekTotal)
            }
            Item { Layout.fillHeight: true; implicitHeight: Theme.s4 }
        }

        // ── LIST: search · sort · notes ─────────────────────────────
        ColumnLayout {
            id: listCol
            visible: win.sidebarOn && win.scope !== "tasks"
            readonly property int wideAs: win.width >= 1500 ? 300 : 244
            Layout.preferredWidth: wideAs
            Layout.maximumWidth: wideAs
            Layout.fillHeight: true
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetField {
                    id: queryField
                    placeholder: qsTr("Search notes")
                    onEdited: function (t) { win.query = t; }
                    inputItem.Keys.onDownPressed: function (e) { win.stepNote(1); e.accepted = true; }
                    inputItem.Keys.onUpPressed: function (e) { win.stepNote(-1); e.accepted = true; }
                    inputItem.Keys.onEscapePressed: function (e) {
                        queryField.text = "";
                        win.query = "";
                        e.accepted = true;
                    }
                }
                Ghost {
                    icon: "plus"
                    onTapped: win.createNote("blank")
                }
                Ghost {
                    icon: "chevd"
                    onTapped: win.openNewMenu()
                }
            }

            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                pressed: rfTap1.pressed; hot: scopeHov.hovered
                id: scopeChip
                visible: win.query.trim() === "" && (win.scope === "folder" || win.scope === "tag" || win.scope === "pinned")
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                radius: Theme.r1
                color: Theme.soften(Theme.swaAccFill, scopeHov.hovered ? 0.24 : 0.14)
                border.width: Theme.hair
                border.color: Theme.soften(Theme.swaSeamInk, 0.6)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s5
                    anchors.rightMargin: Theme.s5
                    spacing: Theme.s3
                    SetGlyph { mx: Theme.mx
                        name: win.scope === "folder" ? "folder" : (win.scope === "tag" ? "bookmark" : "star")
                        size: 12
                        color: Theme.swaTextValue
                    }
                    Text {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: win.scope === "folder" ? win.scopeKey : (win.scope === "tag" ? "#" + win.scopeKey : qsTr("Pinned"))
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    SetGlyph { mx: Theme.mx; name: "x"; size: 12; color: Theme.swaTextSoft }
                }
                HoverHandler { id: scopeHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rfTap1; onTapped: win.scope = "all" }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                AppCap {
                    ruled: true; ruleFade: win.query.trim() !== ""
                    Layout.fillWidth: true
                    label: win.lost ? qsTr("Notes") : win.query.trim() !== "" ? qsTr("%1 found").arg(win.shownCount)
                           : (win.shownCount === 1 ? qsTr("1 note") : qsTr("%1 notes").arg(win.shownCount))
                }
                AppSeg {
                    small: true
                    visible: win.query.trim() === ""
                    options: [{ value: "recent", label: qsTr("Recent") }, { value: "title", label: qsTr("A–Z") }]
                    value: win.sortMode
                    onSelected: function (v) { win.sortMode = v; }
                }
            }

            ListView {
                id: lv
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: win.listRows
                spacing: Theme.s1
                boundsBehavior: Flickable.StopAtBounds
                ScrollRail { flick: lv }
                // Tab reaches the list; then Up / Down walk the notes, Enter goes into the note,
                // Delete moves it to the Trash, Menu opens its menu
                activeFocusOnTab: true
                Keys.onUpPressed: win.stepNote(-1)
                Keys.onDownPressed: win.stepNote(1)
                Keys.onReturnPressed: editor.forceActiveFocus()
                Keys.onEnterPressed: editor.forceActiveFocus()
                Keys.onDeletePressed: if (win.selectedPath.length) win.trashCurrent()
                Keys.onMenuPressed: if (win.currentNote) win.openNoteMenu(win.currentNote)
                FocusRing { anchors.fill: parent; z: 9; radius: Theme.r1; active: lv.activeFocus }      // T-0187: the one outline

                delegate: Item {
                    id: row
                    required property var modelData
                    readonly property bool isCap: row.modelData.kind === "cap"
                    readonly property var n: row.modelData.note
                    readonly property bool current: !row.isCap && row.n.path === win.selectedPath
                    property bool lit: false         // the hand has been on this card: it has its light
                    width: lv.width - Theme.s4
                    height: row.isCap ? 32 : 68
                    Accessible.role: row.isCap ? Accessible.StaticText : Accessible.ListItem
                    Accessible.name: row.isCap ? row.modelData.label
                        : (row.n.locked ? row.n.name : (row.n.title || row.n.name)) + (row.n.locked ? ", " + qsTr("locked") : "")
                    Accessible.selectable: !row.isCap
                    Accessible.selected: row.current
                    Accessible.focusable: !row.isCap
                    Accessible.onPressAction: if (!row.isCap) win.select(row.n.path)

                    AppCap {
                        visible: row.isCap
                        ruled: true
                        label: row.isCap ? row.modelData.label : ""
                        anchors.right: parent.right
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.s3
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.s2
                    }

                    Item {
                        visible: !row.isCap
                        anchors.fill: parent

                        RoseFace {
                            asRow: true; on: row.current; roseRadius: Theme.rPlate
                            anchors.fill: parent
                            radius: Theme.r2
                            color: row.current ? Theme.soften(Theme.swaAccFill, 0.20) : "transparent"
                            border.width: row.current ? Theme.hair : 0
                            border.color: Theme.soften(Theme.swaWeave, 0.7)
                        }
                        // pinned: a quiet plum light down the card's own left edge that is gone before the words end, so a
                        // pinned note is known without reading its star
                        Rectangle {
                            visible: !row.isCap && row.n.pinned === true
                            anchors.fill: parent
                            radius: Theme.r2
                            opacity: rowHov.hovered || row.current ? 1 : 0.7
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.55) }
                                GradientStop { position: 0.35; color: Theme.soften(Theme.calTodayPool, 0.16) }
                                GradientStop { position: 0.8; color: Theme.soften(Theme.calTodayPool, 0) } }
                            Rectangle { x: 2; y: Theme.s5; width: 2; height: parent.height - 2 * Theme.s5; radius: 1
                                gradient: Gradient {
                                    GradientStop { position: 0; color: Theme.soften(Theme.swaWeaveGlow, 0) }
                                    GradientStop { position: 0.5; color: Theme.soften(Theme.swaWeaveGlow, 0.75) }
                                    GradientStop { position: 1; color: Theme.soften(Theme.swaWeaveGlow, 0) } } }
                        }
                        Rectangle {
                            visible: !Theme.rose && (row.current)
                            anchors.verticalCenter: parent.verticalCenter
                            width: 4; height: 20; radius: 2
                            color: Theme.swaWeave
                        }
                        HoverWash {
                            rose: Theme.rose
                            anchors.fill: parent
                            radius: Theme.r2
                            hovered: rowHov.hovered && !row.current
                            pressed: rowTap.pressed && !row.current
                        }
                        // the light under the hand (t0102): velvet plum that follows the pointer across the card, deeper under the
                        // finger, and lifts off after it. With the keys on the list the open note's card wears the ring, so it is
                        // plain which card Up and Down will leave. Made for a card the first time it is touched.
                        Loader {
                            anchors.fill: parent
                            active: row.lit || (row.current && lv.activeFocus)
                            sourceComponent: Item {
                                id: cardLight
                                readonly property real at: rowHov.hovered && width > 0 ? Math.max(0, Math.min(1, rowHov.point.position.x / width)) : 0.5
                                Rectangle {
                                    anchors.fill: parent; radius: Theme.r2; antialiasing: true
                                    opacity: rowHov.hovered ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.05) }
                                        GradientStop { position: Math.max(0.001, Math.min(0.999, cardLight.at)); color: Theme.soften(Theme.calTodayPool, rowTap.pressed ? 0.6 : 0.42) }
                                        GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.05) } }
                                }
                                FocusRing { anchors.fill: parent; radius: Theme.r2; active: row.current && lv.activeFocus }
                            }
                        }

                        Column {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s6
                            anchors.rightMargin: Theme.s5
                            anchors.topMargin: Theme.s4
                            spacing: 2

                            RowLayout {
                                width: parent.width
                                height: 18
                                spacing: Theme.s3
                                SetGlyph { mx: Theme.mx
                                    visible: row.n !== undefined && row.n.pinned === true
                                    name: "star"; size: 12; color: Theme.swaWeaveGlow
                                    Layout.alignment: Qt.AlignVCenter
                                }
                                SetGlyph { mx: Theme.mx
                                    visible: row.n !== undefined && row.n.locked === true
                                    name: "lock"; size: 12; color: Theme.swaTextSoft
                                    Layout.alignment: Qt.AlignVCenter
                                }
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: !row.isCap ? (row.n.locked ? row.n.name : (row.n.title || row.n.name)) : ""
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: row.current ? Font.DemiBold : Font.Medium
                                    renderType: Theme.textCrisp
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                                Text {
                                    textFormat: Text.PlainText
                                    text: !row.isCap ? win.ageText(row.n.mtime) : ""
                                    color: Theme.swaTextLabel
                                    font.family: Theme.swaNum
                                    font.pixelSize: Theme.tCaption
                                    font.features: ({ "tnum": 1 })
                                    renderType: Theme.textCrisp
                                }
                            }
                            Text {
                                width: parent.width
                                height: 16
                                readonly property string snip: !row.isCap ? row.modelData.snippet : ""
                                text: row.isCap ? ""   // plaintext-ok: rich only for a search hit, whose snippet NotesModel.snippetFor escapes
                                      : (row.n.locked ? qsTr("Locked")
                                         : (snip.length > 0 ? snip
                                            : (row.n.snip.length > 0 ? row.n.snip : qsTr("Empty note"))))
                                textFormat: snip.length > 0 ? Text.StyledText : Text.PlainText
                                color: Theme.swaTextSoft
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption + 1
                                renderType: Theme.textCrisp
                                elide: Text.ElideRight
                                maximumLineCount: 1
                                verticalAlignment: Text.AlignVCenter
                            }
                            Row {
                                id: meta
                                width: parent.width
                                height: 14
                                spacing: Theme.s3
                                readonly property var prog: row.isCap ? NM.progressOf(0, 0) : NM.progressOf(row.n.tasksOpen, row.n.tasksDone)
                                PlumBar {
                                    id: rowBar
                                    visible: meta.prog.total > 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 36; height: 3
                                    value: meta.prog.frac
                                }
                                Text {
                                    width: meta.width - (rowBar.visible ? rowBar.width + meta.spacing : 0)
                                    height: 14
                                    textFormat: Text.PlainText
                                    text: {
                                        if (row.isCap || row.n.locked) return "";
                                        var p = [];
                                        var bk = String(row.n.book || "Notes");
                                        if (meta.prog.total > 0) p.push(qsTr("%1 done").arg(meta.prog.ratio));      // first: it names the bar beside it
                                        if (bk !== "Notes" && (win.scope !== "folder" || win.query.trim() !== "")) p.push(bk);
                                        if (row.n.nextDue !== "") p.push(NM.dueWords(row.n.nextDue, win.now));
                                        for (var i = 0; i < Math.min(2, row.n.tags.length); i++) p.push("#" + row.n.tags[i]);
                                        return p.join("   ·   ");
                                    }
                                    color: Theme.swaTextLabel
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }
                        }

                        HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor; onHoveredChanged: if (hovered) row.lit = true }
                        TapHandler {
                            id: rowTap
                            onTapped: win.select(row.n.path)
                            // a double click opens the note for writing: the cursor goes into it
                            onDoubleTapped: { win.select(row.n.path); Qt.callLater(function () { editor.forceActiveFocus(); }); }
                        }
                        TapHandler { acceptedButtons: Qt.RightButton
                            onTapped: { win.select(row.n.path); win.openNoteMenu(row.n); } }
                    }
                }

                Column {
                    visible: win.shownCount === 0
                    anchors.centerIn: parent
                    width: parent.width - Theme.s8
                    spacing: Theme.s4
                    EmptyArt { id: listArt; visible: Theme.mxBleed && parent.width >= 150; anchors.horizontalCenter: parent.horizontalCenter       // 12-12 the empty-state picture family
                        name: win.query.length > 0 ? "search" : "note"; size: 120 }
                    SetGlyph { mx: Theme.mx
                        visible: !listArt.visible
                        anchors.horizontalCenter: parent.horizontalCenter
                        name: win.query.length > 0 ? "search" : "note"
                        size: 24
                        color: Theme.swaTextLabel
                    }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: win.lost ? qsTr("Your notes can't be read right now.")
                              : win.query.length > 0 ? qsTr("No note matches “%1”").arg(win.query)
                              : win.scope === "pinned" ? qsTr("Nothing pinned yet. Press Ctrl+Shift+P on a note.")
                              : qsTr("Nothing here yet.")
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        renderType: Theme.textCrisp
                    }
                    Text {
                        visible: win.lost && win.indexError.length > 0
                        width: parent.width
                        textFormat: Text.PlainText
                        text: win.indexError
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        renderType: Theme.textCrisp
                    }
                    AppGhost {
                        visible: win.lost
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: "refresh"
                        mark: qsTr("Try again")
                        onTapped: win.refresh()
                    }
                }
            }
        }

        // ── TASKS board ─────────────────────────────────────────────
        NotesTasks {
            visible: win.scope === "tasks" && !win.lost
            Layout.fillWidth: true
            Layout.preferredWidth: 100
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            groups: win.taskGroups
            notes: win.notes
            roomy: win.roomy
            now: win.now
            showDone: win.showDone
            counts: ({ open: win.tally.open, today: win.tally.today, late: win.tally.late, week: win.tally.week,
                       pinned: win.tally.pinOpen, done: win.tally.done, notes: win.tally.withTasks })
            onToggled: function (path, line, raw, done) { win.toggleTaskLine(path, line, raw, done); }
            onDueCycled: function (path, line, raw, due) { win.editLine(path, line, raw, NM.setDue(raw, due)); }
            onPinToggled: function (path, line, raw, pinned) { win.editLine(path, line, raw, NM.setPin(raw, pinned)); }
            onOpened: function (path, line) { win.openTask(path, line); }
            onAdded: function (text) { win.addTask(text); }
            onDoneShown: function (on) { win.showDone = on; }
        }

        // ── EDITOR ──────────────────────────────────────────────────
        ColumnLayout {
            id: edCol
            visible: win.scope !== "tasks" || win.lost
            Layout.fillWidth: true
            Layout.preferredWidth: 100
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            spacing: Theme.s3

            // T-0218: on the black glass the open note is told by the Board's cards (NotesLead.qml); the strip of tiles stays elsewhere.
            // A notebook with nothing in it, and a window too low for both, leave the room to the page
            NotesLead {
                id: lead
                visible: Theme.mxBleed && win.height >= 560 && lead.cards.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: implicitHeight
                cards: win.leadCards
            }
            AppInst {
                visible: !Theme.mxBleed
                Layout.fillWidth: true
                icon: "note"
                headline: win.noteLocked
                          ? (win.currentNote ? win.currentNote.name : qsTr("Locked"))
                          : (win.currentTitle.length > 0 ? win.currentTitle : qsTr("No note open"))
                subtitle: win.currentNote
                          ? String(win.currentNote.book || "Notes") + "  ·  " + qsTr("edited %1").arg(win.ageText(win.currentNote.mtime))
                          : qsTr("Pick a note, or press Ctrl+N")
                status: win.selectedPath.length === 0 ? qsTr("Empty") : win.loadError.length ? qsTr("Can't be read")
                        : win.noteLocked ? qsTr("Locked")
                        : (win.curSaveError ? qsTr("NOT SAVED") : (win.dirty ? qsTr("Unsaved") : qsTr("Saved")))
                level: win.loadError.length ? 2 : win.selectedPath.length === 0 || win.noteLocked ? -1 : (win.curSaveError ? 2 : (win.dirty ? 1 : 0))
                stats: (win.roomy && win.selectedPath.length > 0 && !win.covered) ? [
                    { label: qsTr("Words"), value: String(win.wordCount) },
                    { label: qsTr("Characters"), value: String(win.charCount) },
                    { label: qsTr("Read"), value: String(win.liveStats.readMin), unit: qsTr("min") },
                    { label: qsTr("Tasks"), value: win.liveStats.tasksOpen + win.liveStats.tasksDone > 0
                          ? win.liveStats.tasksDone + "/" + (win.liveStats.tasksOpen + win.liveStats.tasksDone) : "",
                      meter: win.liveStats.tasksOpen + win.liveStats.tasksDone > 0 ? win.liveStats.tasksDone / (win.liveStats.tasksOpen + win.liveStats.tasksDone) : -1 },
                    { label: qsTr("Links out"), value: win.outLinks.length > 0 ? String(win.outLinks.length) : "" },
                    { label: qsTr("Backlinks"), value: win.backlinks.length > 0 ? String(win.backlinks.length) : "" },
                    { label: qsTr("Tags"), value: win.liveTags.length > 0 ? String(win.liveTags.length) : "" },
                    { label: qsTr("Lines"), value: String(win.liveStats.lines) },
                    { label: qsTr("Edited"), value: win.currentNote ? win.ageText(win.currentNote.mtime) : "" },
                    { label: qsTr("Size"), value: win.currentNote ? (win.currentNote.size < 1024 ? String(win.currentNote.size) : (win.currentNote.size / 1024).toFixed(1)) : "",
                      unit: win.currentNote && win.currentNote.size >= 1024 ? qsTr("KB") : qsTr("B") }
                ] : []
            }

            AppBar {
                Layout.fillWidth: true
                visible: win.selectedPath.length > 0
                AppSeg {
                    visible: win.markdownOn && !win.covered
                    options: win.wide
                             ? [{ value: "write", label: qsTr("Write") }, { value: "split", label: qsTr("Split") }, { value: "read", label: qsTr("Read") }]
                             : [{ value: "write", label: qsTr("Write") }, { value: "read", label: qsTr("Read") }]
                    value: win.mode
                    onSelected: function (v) { win.viewMode = v; }
                }
                trailing: [
                    Ghost { icon: "star"; on: win.currentNote ? win.currentNote.pinned === true : false; onTapped: win.togglePin("") },
                    Ghost { icon: "lock"; visible: win.noteLocked; on: !Theme.mxBleed; primary: Theme.mxBleed; onTapped: win.unlockCurrent() },
                    Ghost { icon: "img"; visible: win.fullBar && !win.covered; onTapped: win.pickPicture() },
                    Ghost { icon: "printer"; visible: win.fullBar && !win.covered; onTapped: win.printNote() },
                    Ghost { icon: "dl"; tip: qsTr("Export"); visible: win.fullBar && !win.covered; onTapped: win.openExportMenu() },
                    Ghost { icon: "more"; visible: !win.covered; onTapped: win.openMoreMenu() },
                    AppDiv {},
                    Ghost { icon: "trash"; danger: true; onTapped: win.trashCurrent() }
                ]
            }

            RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // T-0218: under the black glass the page is the Board's line round the one glass: nothing is laid under the words
                BoardFrame { anchors.fill: parent; pool: false }
                RoseFace {
                    visible: !Theme.mxBleed
                    asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.swaVoid, 0.34)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.hair
                    spacing: 0
                    visible: !win.covered && win.selectedPath.length > 0

                    // ── the focus bar (t0102) ──────────────────────────────────────────
                    // One quiet line over the page, so the stage needs nothing else while writing: the pin (its star stands in a
                    // glow of velvet plum while the note is pinned), the live count (of the selection while there is one, else of
                    // the note) and whether the words are in the file. The hairline under it wakes while the cursor is in the
                    // page. Nothing runs at rest; what moves takes its time from the Theme, so Reduce motion stills it.
                    Item {
                        id: focusBar
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        readonly property bool writing: editor.activeFocus
                        readonly property bool pinned: win.currentNote ? win.currentNote.pinned === true : false
                        readonly property string picked: editor.selectedText
                        readonly property int pickedWords: focusBar.picked.trim().length > 0 ? focusBar.picked.trim().split(/\s+/).length : 0
                        readonly property int words: focusBar.picked.length > 0 ? focusBar.pickedWords : win.wordCount
                        readonly property int chars: focusBar.picked.length > 0 ? focusBar.picked.length : win.charCount
                        readonly property int level: win.curSaveError ? 2 : win.dirty ? 1 : 0      // 0 in the file · 1 not yet · 2 could not be written
                        Rectangle {
                            x: Theme.s5; y: focusBar.height - 1
                            width: focusBar.width - 2 * Theme.s5; height: 1
                            opacity: focusBar.writing ? 1 : 0.4
                            Behavior on opacity { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.mxBleed ? Theme.wineLine : Theme.calTodayPool }
                                GradientStop { position: 0.4; color: Theme.mxBleed ? Theme.wineLine : Theme.swaTextLabel }
                                GradientStop { position: 1; color: Theme.soften(Theme.mxBleed ? Theme.wineLine : Theme.calTodayPool, 0) } }
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s5
                            anchors.rightMargin: Theme.s5
                            spacing: Theme.s4
                            Item {
                                id: pinStar
                                implicitWidth: 24; implicitHeight: 24
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button
                                Accessible.name: focusBar.pinned ? qsTr("Unpin") : qsTr("Pin to the top")
                                Accessible.onPressAction: win.togglePin("")
                                Keys.onReturnPressed: win.togglePin("")
                                Keys.onEnterPressed: win.togglePin("")
                                Keys.onSpacePressed: win.togglePin("")
                                // the glow: a pool of velvet plum under a pinned note's star; it swells once as the pin goes on
                                Rectangle {
                                    id: pinGlow
                                    anchors.centerIn: parent
                                    width: 24; height: 24; radius: 12; antialiasing: true
                                    opacity: focusBar.pinned ? 1 : pinHov.hovered ? 0.55 : 0
                                    Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.98) }
                                        GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.3) } }
                                }
                                NumberAnimation { id: pinSwell; target: pinGlow; property: "scale"; from: 1.7; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                                Connections { target: focusBar; function onPinnedChanged() { if (focusBar.pinned && !Theme.stillMotion) pinSwell.restart(); } }
                                FocusRing { anchors.fill: parent; radius: height / 2; active: pinStar.activeFocus }
                                SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "star"; size: 13
                                    color: focusBar.pinned ? Theme.swaWeaveGlow : pinHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel }
                                KitTip { mx: Theme.mx; hovered: pinHov.hovered; text: focusBar.pinned ? qsTr("Unpin") : qsTr("Pin to the top"); kbd: "Ctrl+Shift+P" }
                                HoverHandler { id: pinHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.togglePin("") }
                            }
                            // the live pill: deeper plum while it counts a selection
                            Item {
                                visible: !lead.visible || focusBar.picked.length > 0          // T-0218: the note's own figures stand in the cards over the page
                                implicitWidth: pillRow.implicitWidth + 2 * Theme.s5
                                implicitHeight: 22
                                Accessible.role: Accessible.StaticText
                                Accessible.name: qsTr("%1 words, %2 characters, %3 to read").arg(focusBar.words).arg(focusBar.chars).arg(NM.readText(focusBar.words))
                                Rectangle { visible: !Theme.mxBleed || focusBar.picked.length > 0          // T-0218: on the glass only while it counts a selection
                                    anchors.fill: parent; radius: height / 2; antialiasing: true
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, focusBar.picked.length > 0 ? 0.85 : 0.5) }
                                        GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, focusBar.picked.length > 0 ? 0.4 : 0.18) } } }
                                Row {
                                    id: pillRow
                                    anchors.centerIn: parent
                                    spacing: Theme.s5
                                    Figure { value: NM.grouped(focusBar.words); unit: focusBar.words === 1 ? qsTr("word") : qsTr("words") }
                                    Figure { visible: edCol.width >= 520; value: NM.grouped(focusBar.chars); unit: qsTr("characters") }
                                    Figure { value: NM.readText(focusBar.words); unit: qsTr("read") }
                                }
                            }
                            Item { Layout.fillWidth: true }
                            // are the words in the file: a dot and a word. The dot beats once when a save lands.
                            Row {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Theme.s3
                                Item {
                                    width: 5; height: 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    MbDot { tone: focusBar.level === 2 ? "bad" : focusBar.level === 1 ? "hot" : "live"; hollow: focusBar.level === 1 }
                                    Rectangle { id: saveRing; anchors.centerIn: parent; width: 5; height: 5; radius: width / 2; antialiasing: true
                                        color: "transparent"; border.width: Theme.hair; border.color: Theme.swaAccentIce; opacity: 0 }
                                    ParallelAnimation {
                                        id: saveBeat
                                        NumberAnimation { target: saveRing; property: "scale"; from: 1; to: 3.6; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                                        NumberAnimation { target: saveRing; property: "opacity"; from: 0.8; to: 0; duration: Theme.durSettle; easing.type: Easing.OutQuad }
                                    }
                                    Connections { target: win; function onSavedAtChanged() { if (win.savedAt.length > 0 && !Theme.stillMotion) saveBeat.restart(); } }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.PlainText
                                    text: focusBar.level === 2 ? qsTr("NOT SAVED") : focusBar.level === 1 ? qsTr("Unsaved")
                                          : win.savedAt.length > 0 ? qsTr("Saved %1").arg(win.savedAt) : qsTr("Saved")
                                    color: focusBar.level === 2 ? Theme.swaDangerMi : focusBar.level === 1 ? Theme.swaTextValue : Theme.swaTextLabel
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                            }
                        }
                    }

                    // the note changed on disk after the shell closed with unsaved text: both were kept, say so plainly
                    Item {
                        id: recBanner
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s3
                        Layout.rightMargin: Theme.s3
                        Layout.topMargin: Theme.s3
                        Layout.preferredHeight: recCol.implicitHeight + 2 * Theme.s4
                        visible: win.recovered !== null || win.recoverFail.length > 0 || win.rescued.length > 0 || win.rescuedOpened > 0 || win.keepFail || win.otherSaveError.length > 0
                        readonly property color tone: (win.otherSaveError.length > 0 || win.recoverFail.length || (win.keepFail && win.recovered === null && win.rescued.length === 0 && win.rescuedOpened === 0)) ? Theme.swaDangerMi : Theme.swaWarnMi
                        BoardFrame { anchors.fill: parent; pool: false; level: Qt.colorEqual(recBanner.tone, Theme.swaDangerMi) ? 2 : 1 }      // T-0218: the line in the state's own colour
                        SwaSlab { visible: !Theme.mxBleed; anchors.fill: parent; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.swaElevated }
                        SmoothRect { visible: !Theme.mxBleed; property color swaInk: Theme.swaFill(recBanner.tone, Theme.gVeil); SwaPool {}
                            anchors.fill: parent; radius: Theme.r2
                            color: Theme.mxBleed ? "transparent" : Theme.soften(recBanner.tone, Theme.gVeil)
                            border.width: 1; border.color: Theme.mxBleed ? "transparent" : Theme.soften(recBanner.tone, Theme.aRule)
                        }
                        ColumnLayout {
                            id: recCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s4 }
                            spacing: Theme.s3
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s4
                                SetGlyph { mx: Theme.mx; Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; name: "warn"; size: 16; color: recBanner.tone }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    textFormat: Text.PlainText
                                    text: win.otherSaveError.length > 0
                                          ? win.otherSaveError
                                          : win.recoverFail.length
                                          ? qsTr("This note changed outside Notes after the shell closed, and your unsaved edit could not be saved as a note. Nothing was overwritten: the edit is still in %1.").arg(win.recoverFail)
                                          : win.recovered !== null
                                          ? qsTr("This note changed outside Notes after the shell closed. Nothing was overwritten: the note is shown as it is on disk now, and your unsaved edit was kept as a separate note, “%1”.").arg(win.recovered.title)
                                          : win.rescuedOpened > 0 && win.rescued.length === 0
                                          ? (win.rescuedOpened === 1
                                             ? qsTr("Recovered 1 unsaved note from before the shell closed. It has been opened.")
                                             : qsTr("Recovered %n unsaved notes from before the shell closed. All of them have been opened.", "", win.rescuedOpened))
                                          : win.rescuedOpened > 0
                                          ? (win.rescued.length === 1 ? qsTr("1 more recovered note from before the shell closed. Its note had been renamed, deleted or damaged.")
                                                                       : qsTr("%1 more recovered notes from before the shell closed. Their notes had been renamed, deleted or damaged.").arg(win.rescued.length))
                                          : win.rescued.length === 1
                                          ? qsTr("Recovered 1 unsaved note from before the shell closed. Its note had been renamed, deleted or damaged, so the text was kept as a separate note, “%1”.").arg(win.rescued[0].title)
                                          : win.rescued.length > 1
                                          ? qsTr("Recovered %n unsaved notes from before the shell closed. Their notes had been renamed, deleted or damaged, so each text was kept as a separate note marked “(recovered)”.", "", win.rescued.length)
                                          : win.keepFailText
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: win.keepFail && (win.recovered !== null || win.rescued.length > 0 || win.rescuedOpened > 0 || win.recoverFail.length > 0)
                                wrapMode: Text.WordWrap
                                textFormat: Text.PlainText
                                text: win.keepFailText
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                            }
                            RowLayout {
                                Layout.alignment: Qt.AlignRight
                                spacing: Theme.s3
                                Ghost { mark: win.recovered === null && win.rescued.length > 1 ? (win.rescuedOpened > 0 ? qsTr("Open the next one") : qsTr("Open the first one")) : qsTr("Open the recovered note")
                                        visible: win.recoverFail.length === 0 && (win.recovered !== null || win.rescued.length > 0)
                                        onTapped: {
                                            var p = "";
                                            if (win.recovered !== null) { p = win.recovered.path; win.recovered = null; }
                                            else { p = win.rescued[0].path; win.rescued = win.rescued.slice(1); win.rescuedOpened++; }
                                            win.select(p);
                                        } }
                                Ghost { mark: qsTr("Dismiss"); onTapped: { win.recovered = null; win.recoverFail = ""; win.rescued = []; win.rescuedOpened = 0; win.keepFail = false; if (win.otherSaveError.length) { win.saveError = ""; win.saveErrorPath = ""; } } }
                            }
                        }
                    }

                    // writing aids
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        visible: win.mode !== "read"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s3
                            anchors.rightMargin: Theme.s3
                            spacing: Theme.s3
                            FmtPill {
                                FmtKey { mark: "H"; heavy: true; tip: qsTr("Heading"); on: win.lineKind === "h"; onTapped: win.linePrefix("## ") }
                                FmtKey { mark: "B"; heavy: true; tip: qsTr("Bold"); keys: "Ctrl+B"; onTapped: win.wrapSel("**", "**") }
                                FmtKey { mark: "I"; slant: true; tip: qsTr("Italic"); keys: "Ctrl+I"; onTapped: win.wrapSel("*", "*") }
                            }
                            FmtPill {
                                FmtKey { icon: "task"; tip: qsTr("Checklist"); on: win.lineKind === "task"; onTapped: win.linePrefix("- [ ] ") }
                                FmtKey { mark: "•"; heavy: true; tip: qsTr("Bullet list"); on: win.lineKind === "li"; onTapped: win.linePrefix("- ") }
                                FmtKey { mark: "❝"; tip: qsTr("Quote"); on: win.lineKind === "quote"; onTapped: win.linePrefix("> ") }
                                FmtKey { icon: "code"; tip: qsTr("Code"); on: win.lineKind === "code"; onTapped: win.codeSel() }
                                FmtKey { mark: "—"; tip: qsTr("Divider"); on: win.lineKind === "hr"; onTapped: win.insertDivider() }
                            }
                            FmtPill {
                                FmtKey { mark: "[[ ]]"; tip: qsTr("Link to a note"); onTapped: win.wrapSel("[[", "]]") }
                                FmtKey { mark: "#"; tip: qsTr("Tag"); onTapped: win.wrapSel("#", "") }
                                FmtKey { icon: "cal"; tip: qsTr("Due day"); onTapped: win.openDueMenu() }
                                FmtKey { icon: "grid"; objectName: "tableBtn"; tip: qsTr("Table"); onTapped: win.openTableMenu() }
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                visible: win.selText.length > 0
                                textFormat: Text.PlainText
                                text: win.selText
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tCaption
                                renderType: Theme.textCrisp
                            }
                            Ghost {
                                compact: true
                                icon: "search"
                                on: win.findOpen
                                onTapped: {
                                    win.findOpen = !win.findOpen;
                                    if (win.findOpen) Qt.callLater(function () { findField.inputItem.forceActiveFocus(); });
                                }
                            }
                        }
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Theme.hair
                            color: Theme.swaSeam(Theme.aRule)
                        }
                    }

                    // find & replace
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 40
                        visible: win.findOpen && win.mode !== "read"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4
                            anchors.rightMargin: Theme.s4
                            spacing: Theme.s3
                            SetField {
                                id: findField
                                placeholder: qsTr("Find in note")
                                enabled: win.selectedPath.length > 0 && !win.covered
                                onEdited: function (t) {
                                    win.findNeedle = t;
                                    win.findAt = 0;
                                    win.findArmed = t.length > 0;
                                    win.recomputeFind();
                                    win.findReveal();
                                }
                                inputItem.Keys.onReturnPressed: function (e) {
                                    win.findStep(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                                    e.accepted = true;
                                }
                                inputItem.Keys.onEnterPressed: function (e) {
                                    win.findStep(e.modifiers & Qt.ShiftModifier ? -1 : 1);
                                    e.accepted = true;
                                }
                            }
                            Text {
                                visible: win.findNeedle.length > 0
                                textFormat: Text.PlainText
                                text: win.findCountText
                                color: Theme.swaTextSoft
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tLabel
                                font.features: ({ "tnum": 1 })
                                renderType: Theme.textCrisp
                            }
                            Ghost { icon: "prev"; compact: true; visible: win.findHits.length > 0; onTapped: win.findStep(-1) }
                            Ghost { icon: "next"; compact: true; visible: win.findHits.length > 0; onTapped: win.findStep(1) }
                            SetField {
                                id: replaceField
                                Layout.preferredWidth: 110
                                placeholder: qsTr("Replace")
                                onEdited: function (t) { win.replaceWith = t; }
                                inputItem.Keys.onReturnPressed: function (e) {
                                    win.replaceCurrent();
                                    e.accepted = true;
                                }
                            }
                            Ghost { compact: true; mark: qsTr("One"); visible: win.findHits.length > 0; onTapped: win.replaceCurrent() }
                            Ghost { compact: true; mark: qsTr("All"); visible: win.findHits.length > 0; onTapped: win.replaceAll() }
                        }
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Theme.hair
                            color: Theme.swaSeam(Theme.aRule)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                        Flickable {
                            id: editFlick
                            visible: win.mode !== "read"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: Math.max(height, editor.paintedHeight + Theme.s8)
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollRail { flick: editFlick }

                            Item {
                                id: hitLayer
                                x: editor.x
                                y: editor.y
                                width: editor.width
                                height: editor.paintedHeight
                                enabled: false
                                z: 0
                                Repeater {
                                    model: win.spellMiss
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property var box: {
                                            var _h = editor.paintedHeight;
                                            var _w = editor.width;
                                            return win.matchRect(Number(modelData.start), String(modelData.word || "").length);
                                        }
                                        x: box.x
                                        y: box.y + Math.max(0, box.h - 2)
                                        width: box.w
                                        height: 2
                                        visible: box.w > 0 && !win.findNeedle.length
                                        color: Theme.soften(win.magma, 0.70)
                                        radius: 1
                                    }
                                }
                                Repeater {
                                    model: win.findHits
                                    delegate: Rectangle { property color swaInk: Theme.swaFill(win.iceFocus, index === win.findAt ? 0.28 : 0.12); SwaPool {}
                                        required property int index
                                        required property var modelData
                                        readonly property var box: {
                                            var _h = editor.paintedHeight;
                                            var _w = editor.width;
                                            return win.matchRect(Number(modelData), win.findNeedle.length);
                                        }
                                        x: box.x
                                        y: box.y
                                        width: box.w
                                        height: box.h
                                        visible: box.w > 0 && win.findNeedle.length > 0
                                        color: Theme.mxBleed ? "transparent" : Theme.soften(win.iceFocus, index === win.findAt ? 0.28 : 0.12)
                                        radius: 2
                                    }
                                }
                            }

                            TextEdit {
                                renderType: Theme.textCrisp
                                id: editor
                                x: Theme.s6
                                y: Theme.s5
                                width: editFlick.width - 2 * Theme.s6
                                z: 1
                                wrapMode: TextEdit.Wrap
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: win.editorSize
                                selectByMouse: true
                                persistentSelection: true
                                activeFocusOnPress: true
                                enabled: win.selectedPath.length > 0 && !win.shut
                                readOnly: win.trashing || win.unread
                                selectionColor: Theme.soften(win.iceFocus, 0.28)
                                onSelectedTextChanged: win.selText = editor.selectedText.length > 0
                                    ? qsTr("%1 words").arg(editor.selectedText.trim().split(/\s+/).length) : ""
                                onCursorPositionChanged: win.readLineKind()
                                onCursorRectangleChanged: {
                                    var r = editor.cursorRectangle;
                                    var top = editFlick.contentY, bot = top + editFlick.height;
                                    if (r.y < top)
                                        editFlick.contentY = Math.max(0, r.y - Theme.s4);
                                    else if (r.y + r.height + Theme.s5 > bot)
                                        editFlick.contentY = Math.max(0, r.y + r.height + Theme.s5 - editFlick.height);
                                }
                                onTextChanged: {
                                    if (win.loading || !win.visible || win.shut)
                                        return;
                                    if (win.selectedPath.length === 0)
                                        return;
                                    win.dirty = true;
                                    win.readLineKind();
                                    if (win.autosaveSecs > 0)
                                        saveTimer.restart();
                                    // the crash draft follows every keystroke (one small write); a very long note only gets the
                                    // 150 ms throttle. The throttle also runs for short notes: it re-writes the final state, so
                                    // the last write to land is always the newest text.
                                    if (editor.length < win.draftEveryKeyMax) win.writeDraft();
                                    if (!draftTimer.running) draftTimer.start();
                                    liveTimer.restart();
                                    win.recomputeFind();
                                    spellDebounce.restart();
                                }
                                Keys.onPressed: function (e) {
                                    if (win.shut) return;
                                    if (((e.key === Qt.Key_V && (e.modifiers & Qt.ControlModifier) && !(e.modifiers & Qt.ShiftModifier))
                                         || (e.key === Qt.Key_Insert && (e.modifiers & Qt.ShiftModifier))) && !win.shut) {
                                        win.pasteSmart(); e.accepted = true; return;
                                    }
                                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
                                            && !(e.modifiers & (Qt.ShiftModifier | Qt.ControlModifier))) {
                                        if (win.smartEnter()) e.accepted = true;
                                    } else if ((e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) && !(e.modifiers & Qt.ControlModifier)
                                               && win.tableCtx() !== null) {
                                        win.tableTab((e.modifiers & Qt.ShiftModifier) || e.key === Qt.Key_Backtab ? -1 : 1);
                                        e.accepted = true;
                                    } else if (e.key === Qt.Key_Tab && !(e.modifiers & Qt.ControlModifier)) {
                                        editor.insert(editor.cursorPosition, "  ");
                                        e.accepted = true;
                                    }
                                }
                                onEditingFinished: win.flush()
                                onActiveFocusChanged: if (editor.activeFocus) win.findArmed = false
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: function (eventPoint) {
                                        var local = eventPoint.position;
                                        if (typeof editor.positionAt === "function")
                                            editor.cursorPosition = win.clampPos(editor.positionAt(local.x, local.y));
                                        var gp = editor.mapToItem(null, local.x, local.y);
                                        win.openSpellMenu(win.x + gp.x, win.y + gp.y);
                                    }
                                }

                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.fill: parent
                                    enabled: false
                                    visible: editor.text.length === 0 && !editor.activeFocus
                                    text: qsTr("Nothing noted. Click to write.")
                                    color: Theme.swaTextLabel
                                    font.family: Theme.fUi
                                    font.italic: true
                                    font.pixelSize: win.editorSize
                                    wrapMode: Text.Wrap
                                }
                            }
                        }

                        Rectangle {
                            visible: win.mode === "split"
                            Layout.preferredWidth: Theme.hair
                            Layout.fillHeight: true
                            color: Theme.swaSeam(Theme.aRule)
                        }
                        Flickable {
                            id: previewFlick
                            visible: win.mode === "split" || win.mode === "read"
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: Math.max(height, render.implicitHeight + Theme.s8 + Theme.s4)
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollRail { flick: previewFlick }
                            NoteRender {
                                id: render
                                x: Theme.s7
                                y: Theme.s6
                                width: previewFlick.width - 2 * Theme.s7
                                text: win.liveText
                                fontSize: win.editorSize
                                now: win.now
                                mediaRoot: win.mediaRoot
                                editable: !win.covered && !win.trashing
                                fileInfo: win.mediaInfo
                                onImageMenu: function (line, src) { win.openImageMenu(line, src); }
                                onImageOpen: function (full) { win.viewFrom = render.lastFocus; win.viewPicture(full); }
                                onImageSize: function (line, size) { render.refocusLine = line; win.setPictureSize(line, size); }
                                onImageRemove: function (line) { render.refocusLine = line; win.removeLine(line, "picture"); }
                                onFileOpen: function (src) { win.openAttachment(src); }
                                onFileMenu: function (line, src) { win.openFileMenu(line, src); }
                                onFileRemove: function (line) { render.refocusLine = line; win.removeLine(line, "file"); }
                                onReveal: function (y, h) {
                                    var top = render.y + y, bot = top + h;
                                    if (top < previewFlick.contentY) previewFlick.contentY = Math.max(0, top - Theme.s4);
                                    else if (bot > previewFlick.contentY + previewFlick.height)
                                        previewFlick.contentY = Math.min(Math.max(0, previewFlick.contentHeight - previewFlick.height), bot - previewFlick.height + Theme.s4);
                                }
                                onTaskToggled: function (line, wasDone) { win.toggleAt(line, wasDone); }
                                onLinkActivated: function (href) { win.openLink(href); }
                            }
                        }
                    }
                // Write mode shows Markdown, so the note's pictures and attachments also sit on a shelf under the
                // text: thumbnails (decoded at thumbnail size) and file chips. Click = view larger / open;
                // right-click or Menu = the same menu as in Read; Delete removes (with Undo). Split / Read draw
                // them inline instead, so the shelf hides there.
                RoseFace {
                    plain: true; asWell: true; roseRadius: Theme.rPlate; edgeInk: Theme.soften(Theme.swaWeave, Theme.aRim)
                    id: shelf
                    readonly property var items: {
                        var out = [], bl = render.blocks || [];
                        for (var i = 0; i < bl.length; i++) if (bl[i].type === "image" || bl[i].type === "file") out.push(bl[i]);
                        return out;
                    }
                    visible: win.mode === "write" && shelf.items.length > 0 && !win.covered
                    Layout.fillWidth: true
                    Layout.preferredHeight: 96
                    radius: Theme.r1
                    color: Theme.soften(Theme.swaWashInk, Theme.aFaint)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWeave, Theme.aRim)
                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        spacing: Theme.s4
                        Column {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 92
                            spacing: 2
                            Text { text: qsTr("IN THIS NOTE"); textFormat: Text.PlainText; color: Theme.swaTextSoft; font.family: Theme.fUi
                                   font.pixelSize: Theme.tCaption; font.letterSpacing: 1.2; renderType: Theme.textCrisp }
                            Text {
                                width: 92
                                text: {
                                    var p = 0, f = 0;
                                    for (var i = 0; i < shelf.items.length; i++) { if (shelf.items[i].type === "image") p++; else f++; }
                                    return (p ? qsTr("%1 picture(s)").arg(p) : "") + (p && f ? "\n" : "") + (f ? qsTr("%1 file(s)").arg(f) : "");
                                }
                                textFormat: Text.PlainText; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                                wrapMode: Text.Wrap; renderType: Theme.textCrisp
                            }
                        }
                        ListView {
                            id: shelfList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            orientation: ListView.Horizontal
                            spacing: Theme.s3
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: shelf.items
                            delegate: Rectangle { property color swaInk: siHov.hovered ? Theme.swaFill(Theme.swaWashInk, Theme.aWash) : Theme.swaFill(Theme.swaVoid, 0.5); SwaPool {}
                                id: si
                                required property var modelData
                                readonly property bool isPic: si.modelData.type === "image"
                                readonly property string full: si.isPic ? (si.modelData.src.indexOf("/") === 0 ? si.modelData.src : win.mediaRoot + "/" + si.modelData.src) : ""
                                width: si.isPic ? 112 : 176
                                height: shelfList.height
                                radius: Theme.r1
                                activeFocusOnTab: true
                                color: Theme.mxBleed ? "transparent" : siHov.hovered ? Theme.soften(Theme.swaWashInk, Theme.aWash) : Theme.soften(Theme.swaVoid, 0.5)
                                border.width: Theme.hair
                                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(si.isPic ? Theme.swaTextValue : Theme.swaWeave, siHov.hovered ? Theme.aHover : Theme.aRim))
                                            : Theme.soften(si.isPic ? Theme.swaTextValue : Theme.swaWeave, siHov.hovered ? Theme.aHover : Theme.aRim)
                                FocusRing { anchors.fill: parent; radius: Theme.r1; active: si.activeFocus; z: 3 }      // T-0187: the one outline (was the rim, thickened)
                                Accessible.role: Accessible.Button
                                Accessible.name: si.isPic ? qsTr("Picture: %1").arg(si.modelData.alt || qsTr("picture")) : qsTr("Attachment: %1").arg(si.modelData.name)
                                Accessible.onPressAction: si.activate()
                                function activate() { if (si.isPic) { win.viewFrom = si; win.viewPicture(si.full); } else win.openAttachment(si.modelData.src); }
                                function menu() { if (si.isPic) win.openImageMenu(si.modelData.line, si.modelData.src); else win.openFileMenu(si.modelData.line, si.modelData.src); }
                                Keys.onPressed: function (e) {
                                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { si.activate(); e.accepted = true; }
                                    else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) { win.removeLine(si.modelData.line, si.isPic ? "picture" : "file"); e.accepted = true; }
                                    else if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) { si.menu(); e.accepted = true; }
                                }
                                Image {
                                    visible: si.isPic
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    source: si.isPic ? "file://" + si.full : ""
                                    asynchronous: true
                                    fillMode: Image.PreserveAspectCrop
                                    sourceSize.width: 224
                                    sourceSize.height: 160
                                    smooth: true
                                }
                                Rectangle { property color swaInk: Theme.swaFill(Theme.swaWeave, Theme.aStrong); SwaPool {}
                                    id: sib
                                    visible: !si.isPic
                                    x: Theme.s3; anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(34, sibT.implicitWidth + Theme.s3); height: 28; radius: Theme.r1 - 2
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaWeave, Theme.aStrong)
                                    Text { id: sibT; anchors.centerIn: parent; textFormat: Text.PlainText; color: Theme.swaVoid
                                           text: { var m = String(si.modelData.src).match(/\.([A-Za-z0-9]{1,6})$/); return m ? m[1].toUpperCase() : qsTr("FILE"); }
                                           font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.Bold; renderType: Theme.textCrisp }
                                }
                                Text {
                                    visible: !si.isPic
                                    anchors.left: sib.right; anchors.leftMargin: Theme.s2; anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: si.isPic ? "" : si.modelData.name
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                                    color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp
                                }
                                HoverHandler { id: siHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { acceptedButtons: Qt.LeftButton; onTapped: { si.forceActiveFocus(); si.activate(); } }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { si.forceActiveFocus(); si.menu(); } }
                            }
                        }
                    }
                }
                }

                // T-0264: under it, where the page is tall enough, the notes written last and what is due next
                NotesDesk {
                    id: desk
                    visible: Theme.mxBleed && win.selectedPath.length === 0 && win.notes.length > 0 && parent.width >= 500 && parent.height >= blankStage.height + 220
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; top: blankStage.bottom; margins: Theme.s6; topMargin: Theme.s7 }
                    notes: win.notes; now: win.now; age: win.ageText
                    onOpened: function (path, line) { if (line < 0) win.select(path); else win.openTask(path, line); }
                }
                // nothing open: the centerpiece of an empty stage (t0102). The family's picture stands in a pool of velvet plum,
                // and under the words are the four ways a page begins, each one tap or one key away: a fresh notebook starts
                // here, not at a blank wall.
                Column {
                    id: blankStage
                    visible: win.selectedPath.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: desk.visible ? Theme.s7 : Math.round((parent.height - height) / 2)
                    spacing: Theme.s5
                    readonly property bool fresh: win.notes.length === 0 && !win.lost          // a notebook with nothing in it yet
                    readonly property bool roomFor: edCol.width >= 500              // the four starts side by side
                    readonly property var starts: [
                        { icon: "note", label: qsTr("Blank note"), keys: "Ctrl+N", kind: "blank" },
                        { icon: "task", label: qsTr("Checklist"), keys: "", kind: "checklist" },
                        { icon: "list", label: qsTr("Meeting notes"), keys: "", kind: "meeting" },
                        { icon: "cal", label: qsTr("Today's journal"), keys: "", kind: "today" }]
                    function begin(kind) { if (kind === "today") win.openToday(); else win.createNote(kind); }
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 176; height: 112
                        Rectangle {
                            visible: !Theme.mxBleed          // T-0218: there the picture stands on the Board's wine line
                            anchors.centerIn: parent
                            width: 112; height: 112; radius: 56; antialiasing: true
                            gradient: Gradient {
                                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.72) }
                                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0) } }
                        }
                        EmptyArt { visible: Theme.mxBleed; anchors.centerIn: parent; name: "note" }       // 12-12 the empty-state picture family
                        SetGlyph { mx: Theme.mx
                            visible: !Theme.mxBleed
                            anchors.centerIn: parent
                            name: "note"
                            size: 32
                            color: Theme.swaTextLabel
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: win.lost ? qsTr("Your notes can't be read right now.") : blankStage.fresh ? qsTr("Nothing here yet.") : qsTr("No note open")
                        color: Theme.swaTextValue
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: win.lost ? qsTr("Nothing in the notes folder was changed.") : qsTr("Pick a note, or press Ctrl+N for a new one.")
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                    Row {
                        visible: blankStage.roomFor && !win.lost
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.s4
                        Repeater {
                            model: blankStage.starts
                            delegate: Item {
                                id: start
                                required property var modelData
                                width: 108; height: 84
                                activeFocusOnTab: true
                                Accessible.role: Accessible.Button
                                Accessible.name: start.modelData.label
                                Accessible.onPressAction: blankStage.begin(start.modelData.kind)
                                Keys.onReturnPressed: blankStage.begin(start.modelData.kind)
                                Keys.onEnterPressed: blankStage.begin(start.modelData.kind)
                                Keys.onSpacePressed: blankStage.begin(start.modelData.kind)
                                scale: startTap.pressed ? 0.96 : 1
                                Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                // the velvet plum, lit from above and gone at the foot: light on the page, not a second surface
                                // (T-0218: under the black glass a tile is the Board's line, lit under the hand or the keys)
                                BoardFrame { anchors.fill: parent; lit: startHov.hovered || start.activeFocus }
                                Rectangle {
                                    visible: !Theme.mxBleed
                                    anchors.fill: parent; radius: Theme.r2; antialiasing: true
                                    opacity: startTap.pressed ? 1 : startHov.hovered || start.activeFocus ? 0.9 : 0.5
                                    Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.7) }
                                        GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.08) } }
                                }
                                FocusRing { anchors.fill: parent; radius: Theme.r2; active: start.activeFocus }
                                SetGlyph { mx: Theme.mx; anchors.horizontalCenter: parent.horizontalCenter; y: Theme.s6; name: start.modelData.icon; size: 22
                                    color: startHov.hovered || start.activeFocus ? Theme.swaTextValue : Theme.swaTextSoft }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: parent.height - height - Theme.s5
                                    width: parent.width - 2 * Theme.s3
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: start.modelData.label
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.Medium
                                    elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                }
                                KitTip { mx: Theme.mx; hovered: startHov.hovered && start.modelData.keys.length > 0; text: start.modelData.label; kbd: start.modelData.keys }
                                HoverHandler { id: startHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: startTap; onTapped: blankStage.begin(start.modelData.kind) }
                            }
                        }
                    }
                    AppGhost {
                        visible: win.lost
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: "refresh"
                        mark: qsTr("Try again")
                        onTapped: win.refresh()
                    }
                    AppGhost {
                        visible: !blankStage.roomFor && !win.lost
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: "plus"
                        mark: qsTr("New note")
                        onTapped: win.createNote("blank")
                    }
                }

                // T-0269: the chosen note can not be read: said in its place, instead of an empty page that could be written on
                Column {
                    id: unreadStage
                    visible: win.loadError.length > 0 && win.selectedPath.length > 0
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Theme.s8, 420)
                    z: 2
                    spacing: Theme.s4
                    SetGlyph { mx: Theme.mx; anchors.horizontalCenter: parent.horizontalCenter; name: "warn"; size: 32; color: Theme.swaDangerMi }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: qsTr("This note can't be read right now.")
                        color: Theme.swaTextValue
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        renderType: Theme.textCrisp
                    }
                    Text {
                        width: parent.width
                        textFormat: Text.PlainText
                        text: win.loadError
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption + 1
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        renderType: Theme.textCrisp
                    }
                    AppGhost {
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: "refresh"
                        mark: qsTr("Try again")
                        onTapped: { win.loadError = ""; win.loading = true; noteFile.reload(); win.refreshSoon(); }
                    }
                }

                // locked
                Item {
                    anchors.fill: parent
                    visible: win.noteLocked && !win.loadError.length && win.selectedPath.length > 0
                    z: 2

                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.s4
                        width: Math.min(parent.width - Theme.s8, 280)

                        EmptyArt { visible: Theme.mxBleed; anchors.horizontalCenter: parent.horizontalCenter; name: "lock" }
                        SetGlyph { mx: Theme.mx
                            visible: !Theme.mxBleed
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "lock"
                            size: 32
                            color: Theme.swaTextSoft
                        }
                        Text {
                            renderType: Theme.textCrisp
                            width: parent.width
                            text: qsTr("This note is locked")
                            color: Theme.swaTextValue
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            width: parent.width
                            text: qsTr("Unlock to read and write. The lock is a header, not a cipher.")
                            color: Theme.swaTextSoft
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption + 1
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignHCenter
                        }
                        AppGhost {
                            anchors.horizontalCenter: parent.horizontalCenter
                            icon: "lock"
                            mark: qsTr("Unlock")
                            onTapped: win.unlockCurrent()
                        }
                    }
                }
            }
            // T-0264: in a wide window the rest of the notebook stands beside the open note
            Item {
                visible: Theme.mxBleed && edCol.width >= 1160 && win.selectedPath.length > 0 && win.notes.length > 1
                Layout.preferredWidth: 340; Layout.maximumWidth: 340
                Layout.fillHeight: true
                BoardFrame { anchors.fill: parent; pool: false }
                NotesDesk {
                    anchors.fill: parent; anchors.margins: Theme.s6
                    stacked: true
                    notes: win.notes; current: win.selectedPath; tags: win.liveTags; now: win.now; age: win.ageText
                    onOpened: function (path, line) { if (line < 0) win.select(path); else win.openTask(path, line); }
                }
            }
            }

            // links: who points here, and where this note points
            Item {
                id: linkRow
                Layout.fillWidth: true
                Layout.preferredHeight: visible ? 30 : 0
                visible: win.selectedPath.length > 0 && !win.covered && (win.backlinks.length > 0 || win.outLinks.length > 0)

                Flickable {
                    anchors.fill: parent
                    contentWidth: chips.implicitWidth
                    contentHeight: height
                    clip: true
                    interactive: contentWidth > width
                    boundsBehavior: Flickable.StopAtBounds
                    RowLayout {
                        id: chips
                        height: parent.height
                        spacing: Theme.s3
                        AppCap {
                            visible: win.backlinks.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            label: qsTr("Linked from")
                        }
                        Repeater {
                            model: win.backlinks
                            delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                small: true; pressed: rfTap2.pressed; hot: blHov.hovered
                                id: bl
                                required property var modelData
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: Math.min(180, blText.implicitWidth + Theme.s6 * 2)
                                Layout.preferredHeight: 24
                                radius: Theme.r1
                                color: Theme.soften(Theme.swaAccFill, blHov.hovered ? 0.24 : 0.12)
                                border.width: Theme.hair
                                border.color: Theme.soften(Theme.swaSeamInk, 0.6)
                                Accessible.role: Accessible.Button
                                Accessible.name: qsTr("Open linked note: %1").arg(String(bl.modelData.title || bl.modelData.name))
                                Accessible.onPressAction: win.select(bl.modelData.path)
                                Text {
                                    id: blText
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.s6 * 2
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: "↩ " + String(bl.modelData.title || bl.modelData.name)
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    renderType: Theme.textCrisp
                                    elide: Text.ElideRight
                                }
                                HoverHandler { id: blHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: rfTap2; onTapped: win.select(bl.modelData.path) }
                            }
                        }
                        AppDiv { visible: win.backlinks.length > 0 && win.outLinks.length > 0 }
                        AppCap {
                            visible: win.outLinks.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            label: qsTr("Links to")
                        }
                        Repeater {
                            model: win.outLinks
                            delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                small: true; hot: olHov.hovered; still: !ol.modelData.note; heat: false
                                id: ol
                                required property var modelData
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: Math.min(180, olText.implicitWidth + Theme.s6 * 2)
                                Layout.preferredHeight: 24
                                radius: Theme.r1
                                color: ol.modelData.note ? Theme.soften(Theme.swaAccFill, olHov.hovered ? 0.24 : 0.12) : "transparent"
                                border.width: Theme.hair
                                border.color: ol.modelData.note ? Theme.soften(Theme.swaSeamInk, 0.6) : Theme.soften(Theme.swaWarnMi, 0.55)
                                Text {
                                    id: olText
                                    anchors.centerIn: parent
                                    width: parent.width - Theme.s6 * 2
                                    horizontalAlignment: Text.AlignHCenter
                                    textFormat: Text.PlainText
                                    text: (ol.modelData.note ? "→ " : "+ ") + ol.modelData.target
                                    color: ol.modelData.note ? Theme.swaTextValue : Theme.swaWarnMi
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    renderType: Theme.textCrisp
                                    elide: Text.ElideRight
                                }
                                HoverHandler { id: olHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.openLink("wiki:" + encodeURIComponent(ol.modelData.target)) }
                            }
                        }
                    }
                }
            }

            // foot: where it lives · the counts
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText          // file names in messages are never markup
                    text: {
                        if (win.flash.length) return win.flash;
                        var n = win.currentNote;
                        if (!n) return "";
                        var book = String(n.book || "");
                        var name = String(n.name || n.path || "");
                        return book.length ? (book + " · " + name) : name;
                    }
                    color: win.flash.length ? Theme.swaTextValue : Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                }
                // Undo for a removed picture / attachment (10 s; Ctrl+Z in the editor works too)
                RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; roseRadius: height / 2; small: true; pressed: rfTap3.pressed; hot: undoHov.hovered; edgeInk: undoBtn.activeFocus ? Theme.swaRingInk : Theme.swaWeaveGlow; edgeInkW: undoBtn.activeFocus ? Theme.focusW : 1
                    id: undoBtn
                    visible: win.undoRemove !== null && win.flash.length > 0
                    implicitWidth: undoT.implicitWidth + Theme.s5
                    implicitHeight: 24
                    radius: 12
                    activeFocusOnTab: true
                    color: undoHov.hovered ? Theme.soften(Theme.swaWeave, Theme.aStrong) : Theme.soften(Theme.swaWeave, Theme.aRim)
                    border.width: undoBtn.activeFocus ? Theme.focusW : Theme.hair
                    border.color: undoBtn.activeFocus ? Theme.soften(Theme.swaRingInk, Theme.focusA) : Theme.swaWeaveGlow
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Undo remove")
                    Accessible.onPressAction: win.undoLastRemove()
                    Keys.onReturnPressed: win.undoLastRemove()
                    Keys.onEnterPressed: win.undoLastRemove()
                    Keys.onSpacePressed: win.undoLastRemove()
                    Text { id: undoT; anchors.centerIn: parent; text: qsTr("Undo"); textFormat: Text.PlainText; color: Theme.swaTextValue
                           font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    HoverHandler { id: undoHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap3; onTapped: win.undoLastRemove() }
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: win.selectedPath.length > 0 && win.noteLocked && !win.loadError.length
                    text: qsTr("Locked")
                    color: Theme.swaTextSoft
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tCaption + 1
                }
                // the writing telemetry: follows every keystroke (liveText, 140 ms behind the fingers)
                Row {
                    id: telemetry
                    visible: win.selectedPath.length > 0 && !win.covered && !lead.visible
                    Layout.preferredHeight: 20
                    spacing: Theme.s5
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("%1 words, %2 characters, %3 to read").arg(win.wordCount).arg(win.charCount).arg(NM.readText(win.wordCount))
                                     + (win.liveProgress.total > 0 ? ", " + qsTr("%1 done").arg(win.liveProgress.ratio) : "")
                    Row {
                        visible: win.liveProgress.total > 0
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s3
                        PlumBar { anchors.verticalCenter: parent.verticalCenter; width: edCol.width >= 560 ? 88 : 48; value: win.liveProgress.frac }
                        Figure { value: win.liveProgress.ratio; unit: win.liveProgress.complete ? qsTr("all done") : qsTr("done") }
                    }
                    Figure { anchors.verticalCenter: parent.verticalCenter; value: NM.grouped(win.wordCount); unit: win.wordCount === 1 ? qsTr("word") : qsTr("words") }
                    Figure { anchors.verticalCenter: parent.verticalCenter; visible: edCol.width >= 480; value: NM.grouped(win.charCount); unit: qsTr("characters") }
                    Figure { anchors.verticalCenter: parent.verticalCenter; value: NM.readText(win.wordCount); unit: qsTr("read") }
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
    // View larger (audit Q1): the picture over the whole window, fit inside it, decoded no bigger than the window.
    FocusScope {
        id: lightbox
        anchors.fill: parent
        z: 95
        visible: win.viewing.length > 0
        activeFocusOnTab: false
        Accessible.role: Accessible.Dialog
        Accessible.name: qsTr("Picture, larger")
        Keys.onEscapePressed: function (e) { win.closePicture(); e.accepted = true; }
        Keys.onLeftPressed: win.stepPicture(-1)
        Keys.onRightPressed: win.stepPicture(1)
        Keys.onReturnPressed: Quickshell.execDetached(NyxOpen.open(win.viewing))
        Keys.onEnterPressed: Quickshell.execDetached(NyxOpen.open(win.viewing))
        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.swaVoid, 0.92)
            // a click outside the picture closes; a click ON it keeps it open
            TapHandler { onTapped: function (ep) {
                var px = bigPic.x + (bigPic.width - bigPic.paintedWidth) / 2, py = bigPic.y + (bigPic.height - bigPic.paintedHeight) / 2;
                var q = ep.position;
                if (bigPic.status === Image.Ready && q.x >= px && q.x <= px + bigPic.paintedWidth && q.y >= py && q.y <= py + bigPic.paintedHeight) return;
                win.closePicture();
            } }
        }
        Image {
            id: bigPic
            anchors.fill: parent
            anchors.margins: Theme.s8
            anchors.bottomMargin: Theme.s8 + 40
            source: win.viewing.length ? "file://" + win.viewing : ""
            asynchronous: true
            cache: false
            fillMode: Image.PreserveAspectFit
            sourceSize.width: Math.min(4096, Math.max(64, Math.round(width * 2)))
            sourceSize.height: Math.min(4096, Math.max(64, Math.round(height * 2)))
            smooth: true
            mipmap: true
        }
        Text {
            anchors.centerIn: parent
            visible: bigPic.status === Image.Error
            text: qsTr("This picture could not be shown.")
            textFormat: Text.PlainText
            color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tHead; renderType: Theme.textCrisp
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.s5
            spacing: Theme.s3
            Repeater {
                model: [{ k: "prev", t: "‹", tip: qsTr("Previous picture") }, { k: "open", t: qsTr("Open in viewer"), tip: qsTr("Open in viewer") },
                        { k: "next", t: "›", tip: qsTr("Next picture") }, { k: "close", t: qsTr("Close"), tip: qsTr("Close (Esc)") }]
                delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; roseRadius: height / 2; small: true; pressed: rfTap4.pressed; hot: lbHov.hovered; edgeInk: lbHov.hovered ? Theme.swaWeaveGlow : "transparent"
                    id: lbb
                    required property var modelData
                    visible: (lbb.modelData.k !== "prev" && lbb.modelData.k !== "next") || win.notePictures().length > 1
                    implicitWidth: Math.max(36, lbt.implicitWidth + Theme.s5); implicitHeight: 32; radius: 16
                    color: lbHov.hovered ? Theme.soften(Theme.swaWeave, Theme.aStrong) : Theme.soften(Theme.swaElevated, 0.88)
                    border.width: Theme.hair; border.color: lbHov.hovered ? Theme.swaWeaveGlow : Theme.soften(Theme.swaWashInk, Theme.aRim)
                    Accessible.role: Accessible.Button
                    Accessible.name: lbb.modelData.tip
                    Text { id: lbt; anchors.centerIn: parent; text: lbb.modelData.t; textFormat: Text.PlainText; color: Theme.swaTextValue
                           font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 2; renderType: Theme.textCrisp }
                    HoverHandler { id: lbHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap4; onTapped: {
                        if (lbb.modelData.k === "close") win.closePicture();
                        else if (lbb.modelData.k === "open") Quickshell.execDetached(NyxOpen.open(win.viewing));
                        else win.stepPicture(lbb.modelData.k === "next" ? 1 : -1);
                    } }
                }
            }
        }
    }
    NoteTableSheet { id: tableSheet; z: 92
        onInsert: function (r, c) { win.insertTable(r, c); }
        onClosed: if (win.selectedPath.length > 0) editor.forceActiveFocus() }
    PrintSheet { id: prn; anchors.fill: parent; z: 91
        onPrinted: function (m) { win.say(m); editor.forceActiveFocus(); }
        onCancelled: if (win.selectedPath.length > 0) editor.forceActiveFocus() }

    // audit G1 (2026-12-02): Log out / Restart / Shut down — write any pending change NOW, before the
    // session-end flow asks windows to close (SessionEnd.qml, Bus.sessionEnding)
    Connections {
        target: Bus
        function onSessionEnding() { if (win.dirty && win.selectedPath.length > 0 && !win.shut) win.flush(true); }
    }
}
