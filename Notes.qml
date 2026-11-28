pragma ComponentBehavior: Bound
// Nyxus Suxyn — NOTES. Glass app. Replaces GTK nyxus_notes.py.
//
// Same store: ~/.config/nyxus/notes, one file per note, first line is the
// title. The widget sticky chip is a different file (sticky.txt); this is
// the workstation the chip's "Notes" link opens.
//
// Luxury glass: AppCard stack on the selected rail stone, glacier[4] 1 px
// seams, glacier[0] hover rim only, gold StatusPip on NOTE only, magma on
// Trash. Find lives over the editor. Lock is a header, not encryption.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Notes")
    iconName: "nyxus-notes"
    subtitleText: win.noteLocked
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
    property string selectedPath: ""
    property string query: ""
    property string savedAt: ""
    property bool dirty: false
    property string saveError: ""
    property string bakDone: ""
    property string pendingOpen: ""
    property bool loading: false
    property string findNeedle: ""
    property var findHits: []
    property int findAt: 0
    property bool findArmed: false
    property bool fileLocked: false
    property var books: ["Notes"]
    property string book: "Notes"
    property bool previewOn: false
    property bool namingBook: false
    property string replaceWith: ""
    property var spellMiss: []
    property bool wantEmoji: false

    readonly property int railW: 260
    readonly property int spineW: 88
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color iceFocus: Theme.stateLayer[0]
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property color magmaHot: Theme.paintLayers.magma[0]
    readonly property string lockMark: "NYXUS-NOTE-LOCK-v1\n"

    readonly property bool sidebarOn: SettingsStore.boolValue("app_notes_sidebar", true)
    readonly property int editorSize: Math.max(9, Math.min(28,
        Math.round(SettingsStore.numberValue("app_notes_font_size", 13))))
    readonly property int autosaveSecs: Math.max(0, Math.round(
        SettingsStore.numberValue("app_notes_autosave_secs", 10)))
    readonly property string noteFormat: SettingsStore.stringValue("app_notes_format", "Markdown")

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
    readonly property var visibleNotes: {
        var q = win.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < win.notes.length; i++) {
            var n = win.notes[i];
            if (!q.length && String(n.book || "Notes") !== win.book)
                continue;
            if (q.length) {
                var hay = (n.title + " " + n.snippet + " " + n.name).toLowerCase();
                if (hay.indexOf(q) < 0)
                    continue;
            }
            out.push(n);
        }
        return out;
    }
    readonly property int wordCount: {
        if (win.noteLocked)
            return 0;
        var s = String(editor.text || "").trim();
        if (!s.length)
            return 0;
        return s.split(/\s+/).length;
    }
    readonly property int charCount: win.noteLocked ? 0 : String(editor.text || "").length
    readonly property string findCountText: {
        var n = win.findHits.length;
        if (win.findNeedle.length === 0)
            return "";
        if (n === 0)
            return "0 / 0";
        return (win.findAt + 1) + " / " + n;
    }

    function io() {
        return (Quickshell.env("HOME") || "") + "/.config/quickshell/notes-io.py";
    }

    function refresh() {
        listProc.running = false;
        listProc.running = true;
    }

    function select(path) {
        if (path === win.selectedPath)
            return;
        win.flush();
        win.loading = true;
        win.selectedPath = path;
        win.dirty = false;
        win.savedAt = "";
        win.fileLocked = false;
        win.findAt = 0;
        win.findHits = [];
        win.findArmed = false;
        var n = null;
        for (var i = 0; i < win.notes.length; i++)
            if (win.notes[i].path === path)
                n = win.notes[i];
        if (n && n.book && n.book !== win.book)
            win.book = n.book;
    }

    function flush() {
        if (!win.dirty || win.selectedPath.length === 0 || win.noteLocked || win.loading)
            return;
        noteFile.setText(editor.text);
        win.dirty = false;
        win.savedAt = Qt.formatTime(new Date(), Prefs.timeFmt);
        win.refresh();
    }

    function createNote() {
        win.flush();
        createProc.command = ["python3", win.io(), "create", win.book];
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

    function replaceCurrent() {
        if (win.noteLocked || !win.findNeedle.length)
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
        if (win.noteLocked || !win.findNeedle.length)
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

    function spellPath() {
        return (Quickshell.env("HOME") || "") + "/.cache/nyxus/spell-in.txt";
    }
    function spellIo() {
        return (Quickshell.env("HOME") || "") + "/.config/quickshell/spell-io.py";
    }
    function runSpell() {
        if (win.noteLocked || !win.visible)
            return;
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
        var hay = editor.text;
        var a = Number(start);
        var n = String(word || "").length;
        editor.text = hay.substring(0, a) + next + hay.substring(a + n);
        editor.cursorPosition = a + String(next).length;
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
            enabled: hasSel && !win.noteLocked,
            action: function () { editor.cut(); }
        });
        entries.push({
            label: qsTr("Copy"),
            enabled: hasSel,
            action: function () { editor.copy(); }
        });
        entries.push({
            label: qsTr("Paste"),
            enabled: !win.noteLocked,
            action: function () { editor.paste(); }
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

    // ── Redesign build phase, INTERACTION_GAPS §5: the note list answers the keyboard and a
    // right-click, a double-click puts the cursor in the note, and a text file dropped on the window
    // becomes a new note. ──
    function stepNote(d) {
        var v = win.visibleNotes;
        if (!v.length) return;
        var at = -1;
        for (var i = 0; i < v.length; i++) if (v[i].path === win.selectedPath) at = i;
        var n = at < 0 ? (d > 0 ? 0 : v.length - 1) : Math.max(0, Math.min(v.length - 1, at + d));
        win.select(v[n].path);
        var it = noteRows.itemAt(n);
        if (it) {
            if (it.y < listFlick.contentY) listFlick.contentY = it.y;
            else if (it.y + it.height > listFlick.contentY + listFlick.height) listFlick.contentY = it.y + it.height - listFlick.height;
        }
    }
    // the rows of a note's menu; it acts on the note it was opened on (which becomes the open note)
    function noteMenu(note) {
        var rows = [];
        if (!note) return rows;
        rows.push({ label: qsTr("Open"), icon: "note", action: function () { win.select(note.path); Qt.callLater(function () { editor.forceActiveFocus(); }); } });
        if (!note.locked)
            rows.push({ label: qsTr("Copy the note's text"), icon: "clip", action: function () {
                Quickshell.execDetached(["sh", "-c", 'wl-copy < "$1"', "sh", String(note.path)]); } });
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
    function importFile(path) {
        win.flush();
        importProc.command = ["python3", win.io(), "import", path, win.book];
        importProc.running = false;
        importProc.running = true;
    }
    function trashCurrent() {
        if (win.selectedPath.length === 0)
            return;
        trashProc.command = ["python3", win.io(), "trash", win.selectedPath];
        trashProc.running = false;
        trashProc.running = true;
    }

    function lockCurrent() {
        if (win.selectedPath.length === 0 || win.noteLocked)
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

    function recomputeFind() {
        if (win.noteLocked) {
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
        var i = win.findHits[win.findAt];
        var n = win.findNeedle.length;
        editor.select(i, i + n);
        var r = editor.cursorRectangle;
        var top = editFlick.contentY;
        var bot = top + editFlick.height;
        if (r.y < top)
            editFlick.contentY = Math.max(0, r.y - Theme.s4);
        else if (r.y + r.height > bot)
            editFlick.contentY = Math.max(0, r.y + r.height - editFlick.height + Theme.s4);
    }

    function matchRect(start, len) {
        if (typeof editor.positionToRectangle !== "function" || len <= 0)
            return { x: 0, y: 0, w: 0, h: 0 };
        try {
            var a = editor.positionToRectangle(start);
            var b = editor.positionToRectangle(start + Math.max(0, len - 1));
            var w = (a.y === b.y) ? Math.max(2, (b.x + b.width) - a.x)
                                  : Math.max(a.width, 2) * Math.min(len, 24);
            return { x: a.x, y: a.y, w: w, h: Math.max(a.height, 1) };
        } catch (e) {
            return { x: 0, y: 0, w: 0, h: 0 };
        }
    }

    function ageText(mtime) {
        var secs = Math.max(0, (Date.now() / 1000) - mtime);
        if (secs < 60) return qsTr("now");
        if (secs < 3600) return qsTr("%1m").arg(Math.floor(secs / 60));
        if (secs < 86400) return qsTr("%1h").arg(Math.floor(secs / 3600));
        var days = Math.floor(secs / 86400);
        if (days < 7) return qsTr("%1d").arg(days);
        return Qt.formatDateTime(new Date(mtime * 1000), "dd MMM");
    }

    onOpenChanged: {
        if (win.open) {
            win.refreshBooks();
            win.refresh();
        } else {
            win.flush();
        }
    }
    onVisibleChanged: if (win.visible) {
        win.refreshBooks();
        win.refresh();
    }

    Shortcut {
        sequences: ["Ctrl+F"]
        enabled: win.visible && !win.noteLocked && win.selectedPath.length > 0
        onActivated: findField.inputItem.forceActiveFocus()
    }
    Shortcut {
        sequences: ["Ctrl+S"]
        enabled: win.visible
        onActivated: win.flush()
    }
    // the next / previous note, from anywhere in the window
    Shortcut { sequences: ["Alt+Down"]; enabled: win.visible; onActivated: win.stepNote(1) }
    Shortcut { sequences: ["Alt+Up"]; enabled: win.visible; onActivated: win.stepNote(-1) }
    Shortcut {
        sequences: ["Ctrl+N"]
        enabled: win.visible
        onActivated: win.createNote()
    }
    Shortcut {
        sequences: ["Ctrl+H"]
        enabled: win.visible && !win.noteLocked
        onActivated: win.previewOn = !win.previewOn
    }
    Shortcut {
        sequences: ["Ctrl+."]
        enabled: win.visible && !win.noteLocked && editor.activeFocus
        onActivated: win.openSpellMenu()
    }
    Shortcut {
        sequences: ["Escape"]
        enabled: win.visible && findField.editing
        onActivated: {
            findField.text = "";
            win.findNeedle = "";
            win.findHits = [];
            win.findArmed = false;
            editor.forceActiveFocus();
        }
    }

    IpcHandler {
        target: "notes"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.notesOpen = true;
            win.refresh();
            return "notes";
        }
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

        // ── scripting doors (redesign build phase): read the list, step through it, list a note's
        // menu rows. They never create, change or trash a note.
        function state(): string {
            var v = win.visibleNotes, at = -1;
            for (var i = 0; i < v.length; i++) if (v[i].path === win.selectedPath) at = i;
            return JSON.stringify({ open: Bus.notesOpen, book: win.book, notes: v.length, at: at, locked: win.noteLocked });
        }
        function step(d: int): string { win.stepNote(d); return "stepped"; }
        function menu(i: int): string {
            var v = win.visibleNotes;
            if (i < 0 || i >= v.length) return "no such note";
            var r = win.noteMenu(v[i]), out = [];
            for (var k = 0; k < r.length; k++) out.push(r[k].separator ? "|" : String(r[k].label));
            return out.join(" / ");
        }
    }

    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] note list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var rows;
                try {
                    rows = JSON.parse(String(this.text));
                } catch (e) {
                    return;
                }
                win.notes = rows;
                if (win.pendingOpen.length > 0) {
                    win.select(win.pendingOpen);
                    win.pendingOpen = "";
                    return;
                }
                if (win.selectedPath.length === 0 && rows.length > 0)
                    win.select(rows[0].path);
            }
        }
    }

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
                var ok = false;
                for (var i = 0; i < win.books.length; i++)
                    if (win.books[i] === win.book)
                        ok = true;
                if (!ok && win.books.length)
                    win.book = win.books[0];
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
                        win.book = j.book;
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
        onExited: function (code) { if (code !== 0) console.warn("[Notes] note create exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var p = String(this.text).trim();
                if (p.length === 0)
                    return;
                win.pendingOpen = p;
                win.refresh();
            }
        }
    }

    Process {
        id: importProc
        running: false
        command: ["python3", win.io(), "list"]
        onExited: function (code) { if (code !== 0) console.warn("[Notes] import was refused (code " + code + "): not a text file, or too large"); }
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
        onExited: function (code) { if (code !== 0) console.warn("[Notes] note trash exited code " + code); }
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
                editor.text = "";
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
        id: noteFile
        path: win.selectedPath
        watchChanges: true
        printErrors: false
        onFileChanged: noteFile.reload()
        onSaved: win.saveError = ""
        onSaveFailed: function (error) {
            // The note is NOT on disk: keep it marked unsaved, keep retrying on the
            // autosave timer, and say so in plain words.
            win.dirty = true;
            win.saveError = qsTr("This note could not be saved (%1). Your text is still in the window; nothing was lost. Check the disk space and try again.").arg(String(error));
            ask.show({ title: qsTr("Note not saved"), body: win.saveError, choices: [], cancelLabel: qsTr("OK") }, null);
        }
        onLoaded: {
            win.loading = true;
            if (editor.activeFocus && win.dirty) {
                win.loading = false;
                return;
            }
            var t = noteFile.text() || "";
            var locked = t.indexOf(win.lockMark) === 0;
            win.fileLocked = locked;
            if (locked) {
                if (editor.text !== "")
                    editor.text = "";
                win.dirty = false;
                win.loading = false;
                win.spellMiss = [];
                win.recomputeFind();
                return;
            }
            if (editor.text !== t)
                editor.text = t;
            win.dirty = false;
            win.loading = false;
            win.recomputeFind();
            spellDebounce.restart();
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
            if (win.noteLocked)
                return;
            editor.insert(editor.cursorPosition, glyph);
            editor.forceActiveFocus();
        }
        function onEmojiOpenChanged() {
            if (Bus.emojiOpen && win.visible && !win.noteLocked
                    && (editor.activeFocus || win.wantEmoji))
                win.wantEmoji = true;
        }
    }

    component Ghost: AppGhost {}

    // a text file dropped on the window becomes a new note in the open notebook (a copy)
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: function (drop) {
            var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
            if (u.indexOf("file://") !== 0) return;
            win.importFile(decodeURIComponent(u.substring(7)));
            drop.accept(Qt.CopyAction);
        }
    }
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // ── notebook spine (Notes++ books) ──────────────────────────
        Item {
            visible: win.sidebarOn
            Layout.preferredWidth: win.sidebarOn ? win.spineW : 0
            Layout.maximumWidth: win.sidebarOn ? win.spineW : 0
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s3

                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("BOOKS")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }

                Flickable {
                    id: spineFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: spineCol.height
                    interactive: contentHeight > height
                    Column {
                        id: spineCol
                        width: spineFlick.width
                        spacing: Theme.s2
                        Repeater {
                            model: win.books
                            delegate: Item {
                                id: tab
                                required property string modelData
                                width: spineCol.width
                                height: 40
                                readonly property bool current: tab.modelData === win.book
                                AppNav {
                                    anchors.fill: parent
                                    icon: "book"
                                    label: tab.modelData
                                    current: tab.current
                                    onTapped: win.book = tab.modelData
                                }
                            }
                        }
                    }
                }

                SetField {
                    FieldMenu { target: parent.inputItem }
                    id: bookName
                    visible: win.namingBook
                    placeholder: qsTr("Book name")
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
                Ghost {
                    Layout.fillWidth: true
                    mark: win.namingBook ? qsTr("Save") : qsTr("+ Book")
                    onTapped: {
                        if (win.namingBook) {
                            win.createBook(bookName.text);
                            bookName.text = "";
                        } else {
                            win.namingBook = true;
                            bookName.inputItem.forceActiveFocus();
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: win.sidebarOn
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: FaceKit.instLineSoft
        }

        // ── rail ────────────────────────────────────────────────────
        Item {
            visible: win.sidebarOn
            Layout.preferredWidth: win.sidebarOn ? win.railW : 0
            Layout.maximumWidth: win.sidebarOn ? win.railW : 0
            Layout.fillHeight: true

            ColumnLayout {
                anchors.fill: parent
                spacing: Theme.s4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    StatusPip {
                        kind: "amber"
                        Layout.alignment: Qt.AlignVCenter
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.query.length ? qsTr("ALL NOTES") : win.book.toUpperCase()
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                        clip: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: String(win.visibleNotes.length)
                        color: FaceKit.instMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro
                        font.features: ({ "tnum": 1 })
                    }
                    Item { Layout.fillWidth: true }
                    Ghost {
                        mark: qsTr("New")
                        onTapped: win.createNote()
                    }
                }

                SetField {
                    FieldMenu { target: parent.inputItem }
                    id: queryField
                    placeholder: qsTr("Search notes")
                    onEdited: function (t) { win.query = t; }
                }

                Flickable {
                    id: listFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: listCol.height
                    interactive: contentHeight > height
                    ScrollRail { flick: listFlick }
                    // Tab reaches the list; then Up / Down walk the notes, Enter goes into the note,
                    // Delete moves it to the Trash, Menu opens its menu
                    activeFocusOnTab: true
                    Keys.onUpPressed: win.stepNote(-1)
                    Keys.onDownPressed: win.stepNote(1)
                    Keys.onReturnPressed: editor.forceActiveFocus()
                    Keys.onEnterPressed: editor.forceActiveFocus()
                    Keys.onDeletePressed: if (win.selectedPath.length) win.trashCurrent()
                    Keys.onMenuPressed: if (win.currentNote) win.openNoteMenu(win.currentNote)
                    Rectangle {
                        anchors.fill: parent; z: 9; color: "transparent"; radius: Theme.r1
                        visible: listFlick.activeFocus
                        border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                    }

                    Column {
                        id: listCol
                        width: listFlick.width
                        spacing: Theme.s3

                        Repeater {
                            id: noteRows
                            model: win.visibleNotes
                            delegate: Item {
                                id: row
                                required property var modelData
                                width: listCol.width
                                height: 64

                                readonly property bool current: row.modelData.path === win.selectedPath

                                SetEtch {
                                    anchors.fill: parent
                                    cut: Theme.instChamferSm
                                    edge: row.current ? FaceKit.instLine : rowHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                                    fill: row.current ? FaceKit.instWashHot : rowHov.hovered ? FaceKit.instWash : "transparent"
                                }

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: Theme.s4
                                    spacing: 2

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        StatusPip {
                                            kind: row.modelData.locked ? "ice" : "off"
                                            Layout.alignment: Qt.AlignVCenter
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: row.modelData.locked
                                                  ? row.modelData.name
                                                  : (row.modelData.title || row.modelData.name)
                                            color: Theme.text
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            font.weight: row.current ? Theme.wStrong : Font.Normal
                                            elide: Text.ElideRight
                                            clip: true
                                            maximumLineCount: 1
                                            wrapMode: Text.NoWrap
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: win.ageText(row.modelData.mtime)
                                            color: FaceKit.instDim
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tMicro
                                            font.features: ({ "tnum": 1 })
                                            elide: Text.ElideRight
                                            clip: true
                                        }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: row.modelData.locked
                                              ? qsTr("Locked")
                                              : (row.modelData.snippet.length > 0
                                                 ? row.modelData.snippet
                                                 : qsTr("Empty note"))
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                        clip: true
                                        maximumLineCount: 1
                                        wrapMode: Text.NoWrap
                                    }
                                }

                                HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: win.select(row.modelData.path)
                                    // a double click opens the note for writing: the cursor goes into it
                                    onDoubleTapped: { win.select(row.modelData.path); Qt.callLater(function () { editor.forceActiveFocus(); }); }
                                }
                                TapHandler { acceptedButtons: Qt.RightButton
                                    onTapped: { win.select(row.modelData.path); win.openNoteMenu(row.modelData); } }
                            }
                        }

                        Text {
                            renderType: Theme.textCrisp
                            visible: win.visibleNotes.length === 0
                            width: listCol.width
                            text: win.query.length > 0
                                  ? qsTr("No notes match.")
                                  : qsTr("Nothing noted. Click New.")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.italic: true
                            font.pixelSize: Theme.tBody
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            clip: true
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: win.sidebarOn
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: FaceKit.instLineSoft
        }

        // ── editor ──────────────────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.noteLocked
                          ? (win.currentNote ? win.currentNote.name : qsTr("Locked"))
                          : (win.currentTitle.length > 0 ? win.currentTitle : qsTr("No note open"))
                    color: FaceKit.text
                    font.family: FaceKit.fTech
                    font.pixelSize: Theme.instTTitle
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                    clip: true
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                }
                Ghost {
                    visible: win.selectedPath.length > 0 && !win.noteLocked
                    mark: win.previewOn ? qsTr("Write") : qsTr("Preview")
                    on: win.previewOn
                    onTapped: win.previewOn = !win.previewOn
                }
                Ghost {
                    visible: win.selectedPath.length > 0
                    mark: win.noteLocked ? qsTr("Unlock") : qsTr("Lock")
                    onTapped: win.noteLocked ? win.unlockCurrent() : win.lockCurrent()
                }
                Ghost {
                    visible: win.selectedPath.length > 0
                    mark: qsTr("Trash")
                    danger: true
                    onTapped: win.trashCurrent()
                }
            }

            AppInst {
                Layout.fillWidth: true
                visible: win.selectedPath.length > 0
                label: qsTr("Note")
                status: win.noteLocked ? qsTr("Locked") : (win.saveError.length ? qsTr("NOT SAVED") : (win.dirty ? qsTr("Unsaved") : qsTr("Saved")))
                level: win.noteLocked ? -1 : (win.saveError.length ? 2 : (win.dirty ? 1 : 0))
                live: win.currentNote ? String(win.currentNote.book || "") : ""
                readouts: [{ label: qsTr("Words"), value: win.noteLocked ? "—" : String(win.wordCount) },
                           { label: qsTr("Chars"), value: win.noteLocked ? "—" : String(win.charCount) },
                           { label: qsTr("Format"), value: String(win.noteFormat) }]
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                SetEtch {
                    anchors.fill: parent
                    cut: Theme.instChamfer
                    fill: FaceKit.a(Theme.void_, 0.34)
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 1
                    spacing: 0
                    visible: !win.noteLocked

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        color: "transparent"
                        visible: win.selectedPath.length > 0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4
                            anchors.rightMargin: Theme.s4
                            spacing: Theme.s3

                            SetField {
                                FieldMenu { target: parent.inputItem }
                                id: findField
                                placeholder: qsTr("Find in note")
                                enabled: win.selectedPath.length > 0 && !win.noteLocked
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
                                renderType: Theme.textCrisp
                                visible: win.findNeedle.length > 0
                                text: win.findCountText
                                color: FaceKit.instMuted
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                                font.features: ({ "tnum": 1 })
                                elide: Text.ElideRight
                                clip: true
                            }
                            Ghost {
                                icon: "prev"
                                enabled: win.findHits.length > 0
                                onTapped: win.findStep(-1)
                            }
                            Ghost {
                                icon: "next"
                                enabled: win.findHits.length > 0
                                onTapped: win.findStep(1)
                            }
                            SetField {
                                FieldMenu { target: parent.inputItem }
                                id: replaceField
                                Layout.preferredWidth: 140
                                placeholder: qsTr("Replace")
                                onEdited: function (t) { win.replaceWith = t; }
                                inputItem.Keys.onReturnPressed: function (e) {
                                    win.replaceCurrent();
                                    e.accepted = true;
                                }
                            }
                            Ghost {
                                mark: qsTr("One")
                                enabled: win.findHits.length > 0
                                onTapped: win.replaceCurrent()
                            }
                            Ghost {
                                mark: qsTr("All")
                                enabled: win.findHits.length > 0
                                onTapped: win.replaceAll()
                            }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 1
                            color: FaceKit.instLineSoft
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                    Flickable {
                        id: editFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: Math.max(height, editor.paintedHeight + Theme.s3)
                        interactive: contentHeight > height
                        ScrollRail { flick: editFlick }

                        Item {
                            id: hitLayer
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
                                delegate: Rectangle {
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
                                    color: Theme.soften(win.iceFocus, index === win.findAt ? 0.28 : 0.12)
                                    radius: 2
                                }
                            }
                        }

                        TextEdit {
                            renderType: Theme.textCrisp
                            id: editor
                            width: editFlick.width
                            z: 1
                            wrapMode: TextEdit.Wrap
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: win.editorSize
                            selectByMouse: true
                            persistentSelection: true
                            activeFocusOnPress: true
                            enabled: win.selectedPath.length > 0 && !win.noteLocked
                            selectionColor: Theme.soften(win.iceFocus, 0.28)
                            onTextChanged: {
                                if (win.loading || !win.visible || win.noteLocked)
                                    return;
                                if (win.selectedPath.length === 0)
                                    return;
                                win.dirty = true;
                                if (win.autosaveSecs > 0)
                                    saveTimer.restart();
                                win.recomputeFind();
                                spellDebounce.restart();
                            }
                            onEditingFinished: win.flush()
                            onActiveFocusChanged: if (editor.activeFocus) win.findArmed = false
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: function (eventPoint) {
                                    var local = eventPoint.position;
                                    if (typeof editor.positionAt === "function")
                                        editor.cursorPosition = editor.positionAt(local.x, local.y);
                                    var gp = editor.mapToItem(null, local.x, local.y);
                                    win.openSpellMenu(win.x + gp.x, win.y + gp.y);
                                }
                            }

                            Text {
                                renderType: Theme.textCrisp
                                anchors.fill: parent
                                enabled: false
                                visible: editor.text.length === 0 && !editor.activeFocus
                                text: win.selectedPath.length === 0
                                      ? qsTr("Pick a note, or click New.")
                                      : qsTr("Nothing noted. Click to write.")
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.italic: true
                                font.pixelSize: win.editorSize
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Rectangle {
                        visible: win.previewOn && win.noteFormat === "Markdown"
                        Layout.preferredWidth: 1
                        Layout.fillHeight: true
                        color: FaceKit.instLineSoft
                    }
                    Flickable {
                        id: previewFlick
                        visible: win.previewOn && win.noteFormat === "Markdown"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: Math.max(height, previewBody.implicitHeight + Theme.s5)
                        interactive: contentHeight > height
                        ScrollRail { flick: previewFlick }
                        Text {
                            renderType: Theme.textCrisp
                            id: previewBody
                            width: previewFlick.width - Theme.s5
                            x: Theme.s4
                            y: Theme.s3
                            text: editor.text
                            textFormat: Text.MarkdownText
                            wrapMode: Text.Wrap
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: win.editorSize
                        }
                    }
                    }
                }

                Item {
                    anchors.fill: parent
                    visible: win.noteLocked
                    z: 2

                    Column {
                        anchors.centerIn: parent
                        spacing: Theme.s4
                        width: Math.min(parent.width - Theme.s8, 280)

                        StatusPip {
                            kind: "ice"
                            anchors.horizontalCenter: parent.horizontalCenter
                        }
                        Text {
                            renderType: Theme.textCrisp
                            width: parent.width
                            text: qsTr("This note is locked")
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            clip: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            width: parent.width
                            text: qsTr("Unlock to read and write. The lock is a header, not a cipher.")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignHCenter
                        }
                        Ghost {
                            anchors.horizontalCenter: parent.horizontalCenter
                            mark: qsTr("Unlock")
                            onTapped: win.unlockCurrent()
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: {
                        var n = win.currentNote;
                        if (!n)
                            return "";
                        var book = String(n.book || "");
                        var name = String(n.name || n.path || "");
                        return book.length ? (book + " · " + name) : name;
                    }
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                    clip: true
                    maximumLineCount: 1
                    wrapMode: Text.NoWrap
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: win.selectedPath.length > 0
                    text: win.noteLocked
                          ? qsTr("Locked")
                          : qsTr("%1 words · %2 ch").arg(win.wordCount).arg(win.charCount)
                    color: FaceKit.instMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    clip: true
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: win.selectedPath.length > 0
                    text: win.noteFormat
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.letterSpacing: Theme.trackMicro
                    elide: Text.ElideRight
                    clip: true
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }
}
