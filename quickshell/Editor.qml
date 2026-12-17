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
    property var opQueue: []
    property var opCb: null
    property bool opBusy: false
    function runOp(args, cb, stdinText) {
        win.opQueue = win.opQueue.concat([{ args: args, cb: cb || null, input: stdinText === undefined ? null : String(stdinText) }]);
        win.pump();
    }
    function pump() {
        if (win.opBusy || opProc.running || !win.opQueue.length) return;
        var j = win.opQueue[0];
        win.opQueue = win.opQueue.slice(1);
        win.opCb = j.cb;
        win.opBusy = true;
        opProc.input = j.input;
        opProc.stdinEnabled = j.input !== null;
        opProc.command = ["python3", win.io].concat(j.args);
        opProc.running = true;
    }
    function opDone(text) {
        var r = { ok: false, error: qsTr("That did not work.") };
        try { r = JSON.parse(String(text).trim().split("\n").pop()); } catch (e) { }
        var cb = win.opCb;
        win.opCb = null;
        win.opBusy = false;
        try { if (cb) cb(r); else if (!r.ok && r.error) win.say(r.error); } catch (e2) { console.warn("[Editor] " + e2); }
        Qt.callLater(win.pump);
    }
    Process {
        id: opProc
        property var input: null
        onStarted: { if (opProc.input !== null) { opProc.write(opProc.input); opProc.stdinEnabled = false; } }
        stdout: StdioCollector { onStreamFinished: win.opDone(this.text) }
        onExited: function (code) { if (win.opBusy && win.opCb === null) win.opBusy = false; Qt.callLater(win.pump); }
    }

    // ══ PREFS / SESSION ═════════════════════════════════════════════════════════════════════════
    function setPref(k, v) {
        var p = Object.assign({}, win.prefs);
        p[k] = v;
        win.prefs = p;
        var o = {}; o[k] = v;
        win.runOp(["setprefs", JSON.stringify(o)], function () { });
    }
    function loadRecent() { win.runOp(["recent"], function (r) { if (r.ok) win.recent = r.recent || []; }); }
    function firstOpen() {
        if (win.started) return;
        win.started = true;
        win.runOp(["prefs"], function (r) {
            if (r.ok) { win.prefs = Object.assign({}, win.prefs, r.prefs || {}); win.recent = r.recent || []; }
        });
        win.runOp(["session"], function (r) {
            var s = (r && r.ok && r.session) ? r.session : {};
            var tabs = Array.isArray(s.tabs) ? s.tabs : [];
            win.untitledSeq = Number(s.untitledSeq) || 0;
            for (var i = 0; i < tabs.length; i++) win.restoreTab(tabs[i]);
            if (tabsModel.count) win.setTab(Math.max(0, Math.min(tabsModel.count - 1, Number(s.current) || 0)));
            win.flushPending();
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
    function saveSession() { if (win.started) win.runOp(["setsession", win.sessionBlob()], function () { }); }
    Timer { id: sessionT; interval: 1200; onTriggered: win.saveSession() }
    function touchSession() { sessionT.restart(); }
    function persistAll() {
        for (var i = 0; i < tabsModel.count; i++) { var pn = stack.paneAt(i); if (pn) pn.backupNow(); }
        win.saveSession();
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
        var at = win.indexOfPath(p);
        if (at >= 0) { win.setTab(at); return; }
        win.runOp(["open", p], function (r) {
            if (!r.ok) { win.say(r.error || qsTr("That file could not be opened.")); return; }
            var again = win.indexOfPath(r.path);
            if (again >= 0) { win.setTab(again); return; }
            // a fresh, untouched Untitled tab in front is replaced, like Notepad
            var reuse = -1, c = win.cur;
            if (c && c.untitled && !c.dirty && c.textLength() === 0) reuse = win.tabIndex;
            var id = win.newId(), i;
            if (reuse >= 0) {
                i = reuse;
                tabsModel.set(i, { tid: tabsModel.get(i).tid, title: r.name, path: r.path, dirty: false, ro: !r.writable });
                id = tabsModel.get(i).tid;
            } else i = win.addTab({ id: id, title: r.name, path: r.path });
            Qt.callLater(function () {
                var pn = stack.paneAt(i);
                if (!pn) return;
                pn.setup({ id: id, title: r.name, path: r.path });
                pn.applyFile(r);
                win.setTab(i);
            });
            Quickshell.execDetached(NyxOpen.note(r.path));
            win.runOp(["addrecent", r.path], function (q) { if (q.ok) win.recent = q.recent || []; });
        });
    }
    function restoreTab(row) {
        if (!row || !row.id) return;
        var i = win.addTab({ id: row.id, title: row.title || win.baseName(row.path) || qsTr("Untitled"), path: row.path || "", dirty: !!row.dirty });
        Qt.callLater(function () {
            var pn = stack.paneAt(i);
            if (!pn) return;
            pn.setup({ id: row.id, title: row.title, path: row.path || "", untitled: !row.path });
            pn.restoreFrom(row);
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
                if (id === "save") pn.save(false, function (ok) { if (ok) win.closeTab(win.indexOfTid(pn.tid), true); });
                else if (id === "drop") win.closeTab(i, true);
            });
            return;
        }
        if (pn) {
            win.closedTabs = win.closedTabs.concat([{ path: pn.path, id: pn.tid, title: pn.title, dirty: pn.dirty, lang: pn.lang,
                                                       enc: pn.enc, eol: pn.eol, bom: pn.bom, mtime: pn.mtime }]).slice(-20);
            if (pn.dirty) pn.backupNow(true);       // what he chose to drop is still there for Ctrl+Shift+T
            win.runOp(["unbackup", pn.tid], function () { });
        }
        var wasCur = i === win.tabIndex;
        tabsModel.remove(i);
        if (!tabsModel.count) win.tabIndex = -1;
        else if (i < win.tabIndex || (wasCur && win.tabIndex >= tabsModel.count)) win.tabIndex = Math.max(0, win.tabIndex - 1);
        win.setTab(win.tabIndex);
        win.touchSession();
    }
    function indexOfTid(t) { for (var i = 0; i < tabsModel.count; i++) if (tabsModel.get(i).tid === t) return i; return -1; }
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
                if (!r.ok) { if (c.path) win.openPath(c.path); else win.say(r.error); return; }
                var id = win.newId(), i = win.addTab({ id: id, title: c.title, path: c.path, dirty: true });
                Qt.callLater(function () {
                    var pn = stack.paneAt(i);
                    pn.setup({ id: id, title: c.title, path: c.path, untitled: !c.path });
                    pn.enc = c.enc || "utf-8"; pn.eol = c.eol || "lf"; pn.bom = !!c.bom; pn.mtime = c.mtime || 0;
                    pn.loadText(r.text, true);
                    if (c.path) pn.savedText = null;            // compared with the file on the next save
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
        var n = 0;
        for (var i = 0; i < tabsModel.count; i++) { var pn = stack.paneAt(i); if (pn && pn.dirty && pn.path.length) { pn.save(false, null); n++; } }
        var un = 0;
        for (var k = 0; k < tabsModel.count; k++) { var q = stack.paneAt(k); if (q && q.dirty && !q.path.length) un++; }
        win.say(un ? qsTr("Saved %1 file(s). %2 Untitled tab(s) still need a name — use Save as.").arg(n).arg(un) : qsTr("Saved %1 file(s).").arg(n));
    }
    function revertCur() {
        var c = win.cur;
        if (!c || !c.path.length) return;
        if (!c.dirty) { c.reload(); return; }
        ask.show({ title: qsTr("Go back to the saved “%1”?").arg(c.title), body: qsTr("The changes since the last save will be thrown away."),
                   choices: [{ id: "rev", label: qsTr("Revert") }], defaultId: "rev" }, function (id) { if (id === "rev") c.reload(); });
    }
    function printCur() {
        var c = win.cur;
        if (!c) return;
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
        : !win.matches.length ? qsTr("No results") : win.matchAt >= 0 ? qsTr("%1 of %2").arg(win.matchAt + 1).arg(win.matches.length)
        : (win.matches.length === 1 ? qsTr("1 match") : qsTr("%1 matches").arg(win.matches.length))
    function findRe() {
        var q = win.findQuery;
        if (!q.length) return null;
        var src = win.findRegex ? q : q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        if (win.findWord) src = "\\b" + src + "\\b";
        try { win.findError = ""; return new RegExp(src, "g" + (win.findCase ? "" : "i") + "m"); }
        catch (e) { win.findError = String(e.message || e); return null; }
    }
    function runFind(jump) {
        var c = win.cur;
        if (!c) { win.matches = []; return; }
        var re = win.findRe(), t = c.text(), out = [];
        if (re) {
            var m;
            while ((m = re.exec(t)) !== null && out.length < 20000) {
                if (m[0].length === 0) { re.lastIndex++; continue; }
                out.push([m.index, m.index + m[0].length]);
            }
        }
        win.matches = out;
        win.matchAt = -1;
        c.paintMatches();
        if (jump && out.length) win.findNext(1, true);
    }
    function findNext(d, fromCaret) {
        var c = win.cur;
        if (!c || !win.matches.length) { if (win.findQuery.length) win.runFind(false); if (!win.matches.length) return; }
        var pos = c.caret(), n = win.matches.length, k = -1;
        if (d > 0) { for (var i = 0; i < n; i++) if (win.matches[i][0] >= (fromCaret ? c.selStart() : pos)) { k = i; break; } if (k < 0) k = 0; }
        else { for (var j = n - 1; j >= 0; j--) if (win.matches[j][1] < c.selEnd() || (win.matches[j][0] < c.selStart())) { k = j; break; } if (k < 0) k = n - 1; }
        if (!fromCaret && win.matchAt >= 0) k = (win.matchAt + d + n) % n;
        win.matchAt = k;
        c.selectRange(win.matches[k][0], win.matches[k][1]);
        c.paintMatches();
    }
    function replaceOne() {
        var c = win.cur;
        if (!c || c.readOnly || win.matchAt < 0 || win.matchAt >= win.matches.length) { win.findNext(1, true); return; }
        var m = win.matches[win.matchAt];
        var rep = win.replaceText;
        if (win.findRegex) { var re = win.findRe(); var src = c.text().substring(m[0], m[1]); rep = src.replace(new RegExp(re.source, re.flags.replace("g", "")), win.replaceText); }
        c.replaceRange(m[0], m[1], rep);
        var after = m[0] + rep.length;
        win.runFind(false);
        for (var i = 0; i < win.matches.length; i++) if (win.matches[i][0] >= after) { win.matchAt = i; c.selectRange(win.matches[i][0], win.matches[i][1]); break; }
    }
    function replaceAll() {
        var c = win.cur;
        if (!c || c.readOnly) return;
        var re = win.findRe();
        if (!re || !win.matches.length) { win.say(qsTr("Nothing to replace.")); return; }
        var n = win.matches.length, t = c.text();
        var a = win.matches[0][0], b = win.matches[n - 1][1];
        var span = t.substring(a, b).replace(re, win.findRegex ? win.replaceText : function () { return win.replaceText; });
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
    function closeFind() { win.findOn = false; win.replaceOn = false; win.matches = []; win.matchAt = -1; if (win.cur) { win.cur.paintMatches(); win.cur.takeFocus(); } }
    function openGoto() { if (!win.cur) return; win.gotoOn = true; win.findOn = false; Qt.callLater(function () { gotoField.text = ""; gotoField.focusField(); }); }
    function doGoto(t) {
        var m = /^\s*(\d+)(?:\s*[:,]\s*(\d+))?\s*$/.exec(String(t || ""));
        if (!m || !win.cur) { win.say(qsTr("Type a line number, or line:column.")); return; }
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
        if (rows.length) { rows.push({ separator: true }); rows.push({ label: qsTr("Clear recent files"), icon: "x", action: function () { win.runOp(["clearrecent"], function (r) { win.recent = r.recent || []; }); } }); }
        else rows.push({ label: qsTr("Nothing opened yet"), icon: "info", action: function () { } });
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
            rows.push({ label: qsTr("Save as %1").arg(e[2]), check: c.enc === e[0] && c.bom === e[1], action: function () { c.enc = e[0]; c.bom = e[1]; c.markDirty(); win.say(qsTr("The next save writes %1.").arg(e[2])); } });
        });
        return rows;
    }
    function eolRows() {
        var c = win.cur;
        if (!c) return [];
        return [["lf", qsTr("LF — Linux and macOS")], ["crlf", qsTr("CRLF — Windows")], ["cr", qsTr("CR — classic Mac")]].map(function (e) {
            return { label: e[1], check: c.eol === e[0], action: function () { if (c.eol !== e[0]) { c.eol = e[0]; c.markDirty(); win.say(qsTr("Line endings will be saved as %1.").arg(e[0].toUpperCase())); } } };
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
                { label: qsTr("UPPERCASE"), action: function () { c.transform("upper"); } },
                { label: qsTr("lowercase"), action: function () { c.transform("lower"); } },
                { label: qsTr("Title Case"), action: function () { c.transform("title"); } },
                { separator: true },
                { label: qsTr("Sort lines A → Z"), action: function () { c.transform("sort"); } },
                { label: qsTr("Sort lines Z → A"), action: function () { c.transform("rsort"); } },
                { label: qsTr("Remove duplicate lines"), action: function () { c.transform("uniq"); } },
                { label: qsTr("Trim trailing spaces"), action: function () { c.transform("trim"); } }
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
    function slotUnsaved() { for (var i = 0; i < tabsModel.count; i++) { var p = stack.paneAt(i); if (p && (p.dirty || (p.untitled && p.textLength() > 0))) return true; } return false; }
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
                                               chars: c.textLength(), banner: c.banner, ro: c.readOnly, rows: c.rowCount, hl: c.highlighting } : null,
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
                            NyxIcon {
                                id: tabGlyph
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.s3
                                anchors.verticalCenter: parent.verticalCenter
                                name: tabItem.ro ? "lock" : "note"
                                size: 14
                                color: tabItem.current ? Theme.swaAccInk : Theme.swaTextSoft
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
        ColumnLayout {
            visible: win.findOn && !!win.cur
            Layout.fillWidth: true
            spacing: Theme.s2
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
        RowLayout {
            visible: win.gotoOn && !!win.cur
            Layout.fillWidth: true
            spacing: Theme.s2
            Text { textFormat: Text.PlainText;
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
            Item {
                anchors.fill: parent
                visible: tabsModel.count === 0
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(560, parent.width - Theme.s8 * 2)
                    spacing: Theme.s4
                    EmptyArt { visible: Theme.mxBleed; Layout.alignment: Qt.AlignHCenter; name: "doc" }       // 12-12 the empty-state picture family
                    NyxIcon { visible: !Theme.mxBleed; Layout.alignment: Qt.AlignHCenter; name: "note"; size: 40; color: Theme.swaAccInk }
                    Text { textFormat: Text.PlainText;
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: win.started ? qsTr("Nothing open") : qsTr("Getting your files back…")
                        color: Theme.swaTextValue
                        font.family: Theme.fUiTitle
                        font.pixelSize: 22
                        renderType: Theme.textCrisp
                    }
                    Text { textFormat: Text.PlainText;
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: qsTr("Start a new file, open one, or drop files here. Unsaved text is kept safe even when you close the window.")
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: Theme.s3
                        SetButton { text: qsTr("New file"); onClicked: win.newTab("") }
                        SetButton { text: qsTr("Open…"); onClicked: win.pickOpen() }
                    }
                    AppCap { visible: win.recent.length > 0; Layout.topMargin: Theme.s4; label: qsTr("Recent files") }
                    Repeater {
                        model: win.recent.slice(0, 8)
                        delegate: AppRow {
                            id: rr
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            icon: rr.modelData.exists ? "note" : "warn"
                            title: rr.modelData.name
                            sub: rr.modelData.exists ? win.homeRel(rr.modelData.dir) : qsTr("No longer there — %1").arg(win.homeRel(rr.modelData.dir))
                            elideMiddle: true
                            last: rr.index === Math.min(8, win.recent.length) - 1
                            onTapped: { if (rr.modelData.exists) win.openPath(rr.modelData.path); else win.say(qsTr("“%1” was moved or deleted.").arg(rr.modelData.name)); }
                            onContextRequested: {
                                var p = rr.modelData.path;
                                Menu.openAtPointer([
                                    { label: qsTr("Open"), icon: "note", enabled: rr.modelData.exists, action: function () { win.openPath(p); } },
                                    { label: qsTr("Show in Files"), icon: "folder", action: function () { win.showInFiles(p); } },
                                    { label: qsTr("Remove from this list"), icon: "x", action: function () { win.runOp(["forget", p], function (r) { win.recent = r.recent || []; }); } }
                                ], null, rr.modelData.name, 0, 0);
                            }
                        }
                    }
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
            Text { textFormat: Text.PlainText;
                Layout.fillWidth: true
                text: win.notice.length ? win.notice : win.cur ? (win.cur.path.length ? win.homeRel(win.cur.path) : qsTr("Not saved yet — unsaved text is kept safe")) : qsTr("%1 recent files").arg(win.recent.length)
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
        property string banner: ""           // changed | gone | readonly | latin | mixed | large
        property bool loading: false
        property bool backedUp: false
        readonly property bool readOnly: !pane.writable && pane.path.length > 0
        readonly property bool highlighting: pane.lang !== "plain" && !pane.large
        readonly property int lineCount: pane.lineStarts.length
        property var lineStarts: [0]
        property var states: [""]            // the scanner state at the start of each line, known up to statesTo
        property int statesTo: 0
        // a JS string held by reference: a `string` property hands JS a fresh copy of the whole text on EVERY read
        // (~0.1 ms per read at 20k lines), which made per-line work quadratic (Q-039a D3); a `var` read is free
        property var prevText: ""
        property int rowCount: 0
        readonly property real charW: fm.advanceWidth("M")
        readonly property real lineH: fm.height
        readonly property int gutterW: win.prefs.lineNumbers ? Math.max(3, String(pane.lineCount).length) * fmG.advanceWidth("0") + Theme.s6 : Theme.s3
        readonly property string posText: { void edit.cursorPosition; return pane.lineCol(); }
        readonly property string countText: {
            var s = edit.selectedText.length;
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
            return { id: pane.tid, title: pane.title, path: pane.path, dirty: pane.dirty, enc: pane.enc, bom: pane.bom, eol: pane.eol,
                     mtime: pane.mtime, lang: pane.langPinned ? pane.lang : "", cursor: edit.cursorPosition, scroll: flick.contentY };
        }
        // edit.text copies the whole document on every read; prevText is the same text, kept in step by onEdited
        // (and loadText), so the per-line work below reads it instead (Q-039a D3: 20k-line files froze the shell)
        function curText() { return pane.prevText.length === edit.length ? pane.prevText : edit.text; }
        function text() { return pane.curText(); }
        function textLength() { return edit.length; }
        function caret() { return edit.cursorPosition; }
        function selStart() { return edit.selectionStart; }
        function selEnd() { return edit.selectionEnd; }
        function selectedText() { return edit.selectedText; }
        function canUndo() { return edit.canUndo; }
        function canRedo() { return edit.canRedo; }
        function undo() { edit.undo(); }
        function redo() { edit.redo(); }
        function cut() { edit.cut(); }
        function copy() { edit.copy(); }
        function paste() { edit.paste(); }
        function selectAll() { edit.selectAll(); }
        function takeFocus() { edit.forceActiveFocus(); }
        function setLang(l) { pane.lang = l; pane.langPinned = true; pane.resetStates(); pane.updateRows(); win.touchSession(); }
        function lineOf(pos) {
            var a = pane.lineStarts, lo = 0, hi = a.length - 1;
            while (lo < hi) { var mid = (lo + hi + 1) >> 1; if (a[mid] <= pos) lo = mid; else hi = mid - 1; }
            return lo;
        }
        function lineText(k, txt) {
            var a = pane.lineStarts, t = txt === undefined ? pane.curText() : txt;
            return t.substring(a[k], k + 1 < a.length ? a[k + 1] - 1 : t.length);
        }
        function lineCol() {
            var p = edit.cursorPosition, l = pane.lineOf(p);
            var col = 1, s = pane.lineStarts[l], t = pane.curText();
            for (var i = s; i < p; i++) col += t.charAt(i) === "\t" ? (win.prefs.tabWidth - ((col - 1) % win.prefs.tabWidth)) : 1;
            return qsTr("Ln %1, Col %2").arg(l + 1).arg(col);
        }
        function gotoLine(n, c) {
            var l = Math.max(1, Math.min(pane.lineCount, n)) - 1;
            var s = pane.lineStarts[l], len = pane.lineText(l).length;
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
            edit.text = t;
            pane.prevText = edit.text;
            pane.rebuildLines();
            pane.resetStates();
            pane.loading = false;
            if (dirtyNow) { pane.savedText = null; pane.dirty = true; } else { pane.savedText = t; pane.dirty = false; }
            pane.syncTab();
            edit.cursorPosition = 0;
            flick.contentY = 0; flick.contentX = 0;
            pane.updateRows();
            countT.restart();
        }
        function applyFile(r) {
            pane.enc = r.encoding || "utf-8"; pane.bom = !!r.bom; pane.eol = r.eol || "lf"; pane.mtime = r.mtime || 0;
            pane.writable = r.writable !== false; pane.large = !!r.large; pane.path = r.path; pane.title = r.name; pane.untitled = false;
            if (!pane.langPinned) pane.lang = Syn.langFor(r.path, String(r.text || "").substring(0, 200).split("\n")[0]);
            pane.loadText(r.text || "", false);
            pane.banner = !pane.writable ? "readonly" : r.mixedEol ? "mixed" : pane.enc === "latin-1" ? "latin" : pane.large ? "large" : "";
            watch.path = pane.path;
        }
        function restoreFrom(row) {
            pane.enc = row.enc || "utf-8"; pane.bom = !!row.bom; pane.eol = row.eol || "lf"; pane.mtime = row.mtime || 0;
            if (row.lang) { pane.lang = row.lang; pane.langPinned = true; }
            var after = function () {
                edit.cursorPosition = Math.max(0, Math.min(edit.length, Number(row.cursor) || 0));
                flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), Number(row.scroll) || 0));
                pane.updateRows();
            };
            if (row.dirty || !row.path) {
                win.runOp(["restore", row.id], function (r) {
                    if (r.ok) {
                        pane.loadText(r.text, !!row.dirty);
                        if (row.path) { pane.savedText = null; pane.checkDisk(); }
                        after();
                    } else if (row.path) pane.reload();
                });
                if (row.path) watch.path = row.path;
            } else {
                win.runOp(["open", row.path], function (r) {
                    if (r.ok) { pane.applyFile(r); after(); }
                    else { pane.loadText("", false); pane.banner = "gone"; win.say(r.error); }
                });
            }
        }
        function reload() {
            if (!pane.path.length) return;
            var keep = edit.cursorPosition, y = flick.contentY;
            win.runOp(["open", pane.path], function (r) {
                if (!r.ok) { pane.banner = "gone"; win.say(r.error); return; }
                pane.applyFile(r);
                edit.cursorPosition = Math.min(keep, edit.length);
                flick.contentY = Math.min(y, Math.max(0, flick.contentHeight - flick.height));
                win.runOp(["unbackup", pane.tid], function () { });
                pane.backedUp = false;
                win.say(qsTr("Reloaded “%1” from the disk.").arg(pane.title));
            });
        }
        function checkDisk() {
            if (!pane.path.length) return;
            win.runOp(["stat", pane.path], function (r) {
                var s = r.ok ? r.files[pane.path] : null;
                if (!s) return;
                if (!s.exists) { pane.banner = "gone"; return; }
                if (pane.mtime && s.mtime !== pane.mtime) {
                    if (!pane.dirty) pane.reload();             // untouched here: just follow the disk, like VS Code
                    else pane.banner = "changed";
                } else if (pane.banner === "gone" || pane.banner === "changed") pane.banner = "";
                if (s.exists && !s.writable && pane.writable) { pane.writable = false; pane.banner = "readonly"; }
            });
        }
        // ── saving ──
        function save(as, done) {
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
        function writeTo(p, isNew, done) {
            var meta = { encoding: pane.enc, bom: pane.bom, eol: pane.eol, mtime: isNew ? 0 : pane.mtime, force: isNew };
            var snapshot = edit.text;
            win.runOp(["save", p, JSON.stringify(meta)], function (r) {
                if (r.ok) {
                    pane.path = r.path; pane.title = r.name; pane.mtime = r.mtime; pane.untitled = false; pane.writable = true;
                    pane.savedText = snapshot;
                    pane.dirty = edit.text !== snapshot;
                    if (pane.banner !== "large") pane.banner = "";
                    if (!pane.langPinned) { pane.lang = Syn.langFor(r.path, pane.lineText(0)); pane.resetStates(); pane.updateRows(); }
                    watch.path = r.path;
                    pane.syncTab();
                    if (!pane.dirty) { win.runOp(["unbackup", pane.tid], function () { }); pane.backedUp = false; }
                    win.say(qsTr("Saved “%1”").arg(r.name));
                    Quickshell.execDetached(NyxOpen.note(r.path));
                    win.loadRecent();
                    win.touchSession();
                    if (done) done(true);
                    return;
                }
                if (r.conflict) {
                    ask.show({ title: r.gone ? qsTr("“%1” is gone from the disk").arg(pane.title) : qsTr("“%1” changed on the disk").arg(pane.title),
                               body: r.gone ? qsTr("Another program moved or deleted it. Save your text there again?") : qsTr("Another program changed this file after you opened it. Saving now replaces its version with yours."),
                               choices: [{ id: "over", label: r.gone ? qsTr("Save again") : qsTr("Save mine anyway") }, { id: "as", label: qsTr("Save as…") }, { id: "reload", label: qsTr("Load theirs") }],
                               defaultId: "as" }, function (id) {
                        if (id === "over") { pane.mtime = 0; pane.writeTo(p, true, done); }
                        else if (id === "as") pane.save(true, done);
                        else if (id === "reload") { pane.dirty = false; pane.reload(); if (done) done(false); }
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
                win.say(r.error || qsTr("“%1” could not be saved.").arg(pane.title));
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
            if (m.ro !== pane.readOnly) tabsModel.setProperty(i, "ro", pane.readOnly);
        }
        function backupNow(evenClean) {
            if (!pane.tid.length) return;
            if (!pane.dirty && !evenClean && !(pane.untitled && edit.length)) return;
            var q = win.opQueue, txt = pane.curText();
            for (var i = 0; i < q.length; i++) if (q[i].args[0] === "backup" && q[i].args[1] === pane.tid) { q[i].input = txt; return; }   // still waiting: newer text, one write
            win.runOp(["backup", pane.tid], function (r) { if (r.ok && pane) pane.backedUp = true; }, txt);   // the tab may be closed by the time it answers
        }
        // ── text changes ──
        // crash copy: 400 ms after typing stops, AND at most backupMaxT after the first unsaved key, even while the
        // typing never pauses (Q-039a D2: a pure debounce lost a whole burst to kill -9)
        function backupTick() { backupT.stop(); backupMaxT.stop(); if (pane.dirty || (pane.untitled && edit.length)) pane.backupNow(false); win.touchSession(); }
        function backupSoon() { backupT.restart(); if (!backupMaxT.running) { backupMaxT.interval = edit.length > 2000000 ? 3000 : 1000; backupMaxT.start(); } }
        Timer { id: backupT; interval: 400; onTriggered: pane.backupTick() }
        Timer { id: backupMaxT; interval: 1000; onTriggered: pane.backupTick() }
        Timer { id: autoSaveT; interval: 2000; onTriggered: if (win.prefs.autosave && pane.dirty && pane.path.length && !pane.readOnly && pane.banner !== "changed") pane.writeTo(pane.path, false, null) }
        Timer { id: countT; interval: 400; onTriggered: { var m = pane.curText().match(/\S+/g); pane.wordCount = m ? m.length : 0; } }
        Timer { id: dirtyT; interval: 60; onTriggered: { var d = pane.savedText === null || pane.curText() !== pane.savedText; if (d !== pane.dirty) { pane.dirty = d; pane.syncTab(); } } }
        function onEdited() {
            if (pane.loading) return;
            // the first line that differs from before: states above it stay valid
            var a = pane.prevText, b = edit.text, lo = 0, n = Math.min(a.length, b.length), CH = 2048;
            while (lo + CH <= n && a.substr(lo, CH) === b.substr(lo, CH)) lo += CH;
            while (lo < n && a.charCodeAt(lo) === b.charCodeAt(lo)) lo++;
            pane.prevText = b;
            pane.rebuildLines();
            var l = pane.lineOf(lo);
            if (pane.statesTo > l) { pane.statesTo = l; pane.states = pane.states.slice(0, l + 1); }
            dirtyT.restart();
            pane.backupSoon();
            autoSaveT.restart();
            countT.restart();
            if (win.findOn) findRefresh.restart();
            pane.updateRows();
        }
        Timer { id: findRefresh; interval: 200; onTriggered: { var keep = win.matchAt; win.runFind(false); if (keep >= 0 && keep < win.matches.length) win.matchAt = keep; } }
        function rebuildLines() {
            var t = pane.curText(), a = [0];
            for (var i = t.indexOf("\n"); i >= 0; i = t.indexOf("\n", i + 1)) a.push(i + 1);
            pane.lineStarts = a;
        }
        function resetStates() { pane.states = [""]; pane.statesTo = 0; }
        // highlighting state is worked out line by line from the top; a far jump does it a slice per frame (D3),
        // so the shell never stalls: rows past the slice show uncoloured for a frame or two, then catch up
        property double stepUntil: 0          // each pass works at most ~8 ms, then yields a frame
        function stateAt(k, txt) {
            if (!pane.highlighting) return "";
            var lang = pane.lang;
            var multi = ["py", "js", "c", "rust", "go", "css", "html", "md", "sql", "json"].indexOf(lang) >= 0;
            if (!multi) return "";
            var st = pane.states, j = pane.statesTo;
            if (j >= k) return st[k] || "";
            var t = txt === undefined ? pane.curText() : txt, a = pane.lineStarts, n = a.length, until = pane.stepUntil;
            while (j < k) {
                if ((j & 63) === 0 && Date.now() > until) { pane.statesTo = j; statesMoreT.restart(); return null; }
                st[j + 1] = Syn.step(t.substring(a[j], j + 1 < n ? a[j + 1] - 1 : t.length), lang, st[j] || "");
                j++;
            }
            pane.statesTo = j;
            return st[k] || "";
        }
        // ── what is on screen: line numbers, coloured text, current line, matches, brackets ──
        property var rows: []
        function updateRows() {
            if (!pane.visible && pane.rows.length) return;
            var top = flick.contentY - edit.y, bot = top + flick.height + pane.lineH;
            var p0 = edit.positionAt(0, Math.max(0, top));
            var l = pane.lineOf(p0), out = [], tw = win.prefs.tabWidth;
            var hl = pane.highlighting, txt = hl ? pane.curText() : "";
            pane.stepUntil = Date.now() + 8;
            for (; l < pane.lineStarts.length && out.length < rowPool.count; l++) {
                var r = edit.positionToRectangle(pane.lineStarts[l]);
                if (r.y > bot) break;
                var row = { n: l + 1, y: r.y, html: "" };
                if (hl) { var sa = pane.stateAt(l, txt); row.html = Syn.html(pane.lineText(l, txt), pane.lang, sa === null ? "" : sa, win.pal, tw); }
                out.push(row);
            }
            pane.rows = out;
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
            var a = edit.positionAt(0, Math.max(0, top)), b = edit.positionAt(flick.width + flick.contentX, bot) + 1;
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
            var t = pane.curText(), p = edit.cursorPosition, OPEN = "([{", CLOSE = ")]}";
            var at = -1, ch = "";
            if (p > 0 && (OPEN + CLOSE).indexOf(t.charAt(p - 1)) >= 0) { at = p - 1; ch = t.charAt(p - 1); }
            else if ((OPEN + CLOSE).indexOf(t.charAt(p)) >= 0) { at = p; ch = t.charAt(p); }
            if (at < 0) { if (pane.bracketRects.length) pane.bracketRects = []; return; }
            var oi = OPEN.indexOf(ch), ci = CLOSE.indexOf(ch), depth = 0, j = -1, lim = 60000;
            if (oi >= 0) { for (var k = at; k < t.length && k < at + lim; k++) { var c = t.charAt(k); if (c === ch) depth++; else if (c === CLOSE.charAt(oi)) { depth--; if (depth === 0) { j = k; break; } } } }
            else { for (var q = at; q >= 0 && q > at - lim; q--) { var c2 = t.charAt(q); if (c2 === ch) depth++; else if (c2 === OPEN.charAt(ci)) { depth--; if (depth === 0) { j = q; break; } } } }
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
            if (b > a && e === pane.lineStarts[b]) b--;          // a selection that ends at a line's start does not take that line
            return [a, b];
        }
        function blockSpan(a, b) { return [pane.lineStarts[a], b + 1 < pane.lineStarts.length ? pane.lineStarts[b + 1] - 1 : edit.length]; }
        function replaceRange(a, b, s) {
            if (pane.readOnly) return;
            var cur = pane.curText().substring(a, b);
            if (cur === s) return;
            // one remove + one insert: the smallest change that turns the old text into the new one
            var pre = 0, n = Math.min(cur.length, s.length);
            while (pre < n && cur.charCodeAt(pre) === s.charCodeAt(pre)) pre++;
            var suf = 0;
            while (suf < n - pre && cur.charCodeAt(cur.length - 1 - suf) === s.charCodeAt(s.length - 1 - suf)) suf++;
            var ra = a + pre, rb = b - suf, ins = s.substring(pre, s.length - suf);
            if (rb > ra) edit.remove(ra, rb);
            if (ins.length) edit.insert(ra, ins);
        }
        function mapLines(fn, keepSel) {
            if (pane.readOnly) return;
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]);
            var block = pane.curText().substring(sp[0], sp[1]), ls = block.split("\n");
            var out = fn(ls);
            var nb = out.join("\n");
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
            if (edit.selectedText.length && edit.selectedText.indexOf("\n") < 0) { var s = edit.selectedText, e = edit.selectionEnd; edit.insert(e, s); edit.select(e, e + s.length); return; }
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]), block = pane.curText().substring(sp[0], sp[1]);
            var keep = edit.cursorPosition - sp[0];
            edit.insert(sp[1], "\n" + block);
            edit.cursorPosition = sp[1] + 1 + Math.max(0, Math.min(block.length, keep));
        }
        function deleteLines() {
            if (pane.readOnly) return;
            var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]);
            var a = sp[0], b = sp[1];
            if (b < edit.length) b++; else if (a > 0) a--;
            edit.remove(a, b);
            edit.cursorPosition = Math.min(a, edit.length);
        }
        function moveLines(d) {
            if (pane.readOnly) return;
            var lr = pane.lineRange();
            if ((d < 0 && lr[0] === 0) || (d > 0 && lr[1] >= pane.lineCount - 1)) return;
            var s0 = edit.selectionStart - pane.lineStarts[lr[0]], s1 = edit.selectionEnd - pane.lineStarts[lr[0]];
            var a = d < 0 ? lr[0] - 1 : lr[0], b = d < 0 ? lr[1] : lr[1] + 1;
            var sp = pane.blockSpan(a, b), ls = pane.curText().substring(sp[0], sp[1]).split("\n");
            if (d < 0) ls.push(ls.shift()); else ls.unshift(ls.pop());
            pane.replaceRange(sp[0], sp[1], ls.join("\n"));
            var ns = pane.lineStarts[lr[0] + d];
            edit.select(ns + s0, ns + s1);
        }
        function transform(kind) {
            if (pane.readOnly) return;
            if (["upper", "lower", "title"].indexOf(kind) >= 0) {
                var a = edit.selectionStart, b = edit.selectionEnd;
                if (a === b) { var lr = pane.lineRange(); var sp = pane.blockSpan(lr[0], lr[1]); a = sp[0]; b = sp[1]; }
                var t = pane.curText().substring(a, b);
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
            if (edit.selectionStart !== edit.selectionEnd) edit.remove(edit.selectionStart, edit.selectionEnd);
            edit.insert(edit.cursorPosition, s);
        }
        function newline() {
            var p = edit.cursorPosition, l = pane.lineOf(p);
            var before = pane.curText().substring(pane.lineStarts[l], p);
            var ind = win.prefs.autoIndent ? /^[ \t]*/.exec(before)[0] : "";
            var t = before.replace(/\s+$/, ""), nxt = pane.curText().charAt(p);
            var opens = /[{\[(]$/.test(t) || (pane.lang === "py" && /:$/.test(t)) || (pane.lang === "yaml" && /:$/.test(t));
            if (win.prefs.autoIndent && opens) {
                if ("}])".indexOf(nxt) >= 0 && "{[(".indexOf(t.charAt(t.length - 1)) >= 0) {
                    edit.insert(p, "\n" + ind + pane.indentUnit() + "\n" + ind);
                    edit.cursorPosition = p + 1 + ind.length + pane.indentUnit().length;
                    return;
                }
                ind += pane.indentUnit();
            }
            pane.insertAtCaret("\n" + ind);
        }
        function smartHome(shift) {
            var p = edit.cursorPosition, l = pane.lineOf(p), s = pane.lineStarts[l];
            var lead = /^[ \t]*/.exec(pane.lineText(l))[0].length;
            var target = p === s + lead ? s : s + lead;
            if (shift) { var anchor = edit.selectionStart === p ? edit.selectionEnd : edit.selectionStart; edit.select(anchor, target); edit.cursorPosition = target; edit.moveCursorSelection(target); }
            else edit.cursorPosition = target;
        }
        function editKey(ev) {
            var k = ev.key, m = ev.modifiers, ctrl = (m & Qt.ControlModifier) !== 0, shift = (m & Qt.ShiftModifier) !== 0, alt = (m & Qt.AltModifier) !== 0;
            if (win.onKey(k, m, ev.text)) return true;
            if (ctrl && !alt && k === Qt.Key_Slash) { pane.toggleComment(); return true; }
            if (ctrl && !shift && k === Qt.Key_D) { pane.duplicateLines(); return true; }
            if (ctrl && shift && k === Qt.Key_K) { pane.deleteLines(); return true; }
            if (ctrl && !shift && k === Qt.Key_BracketRight) { pane.indentLines(1); return true; }
            if (ctrl && !shift && k === Qt.Key_BracketLeft) { pane.indentLines(-1); return true; }
            if (ctrl && shift && k === Qt.Key_Z) { edit.redo(); return true; }
            if (ctrl && k === Qt.Key_Y) { edit.redo(); return true; }
            if (ctrl && !shift && k === Qt.Key_L) { var lr = pane.lineRange(), sp = pane.blockSpan(lr[0], lr[1]); edit.select(sp[0], Math.min(edit.length, sp[1] + 1)); return true; }
            if (alt && !ctrl && (k === Qt.Key_Up || k === Qt.Key_Down)) {
                if (shift) { var lr2 = pane.lineRange(), sp2 = pane.blockSpan(lr2[0], lr2[1]), blk = pane.curText().substring(sp2[0], sp2[1]); edit.insert(sp2[0], blk + "\n"); if (k === Qt.Key_Down) edit.select(sp2[1] + 1, sp2[1] + 1 + blk.length); }
                else pane.moveLines(k === Qt.Key_Up ? -1 : 1);
                return true;
            }
            if (pane.readOnly) return false;
            if (k === Qt.Key_Tab && !ctrl) {
                if (edit.selectedText.indexOf("\n") >= 0) { pane.indentLines(1); return true; }
                if (win.prefs.spaces) { var col = (pane.lineCol().match(/(\d+)$/) || [0, 1])[1] - 1; var n = win.prefs.tabWidth - (col % win.prefs.tabWidth); pane.insertAtCaret(Array(n + 1).join(" ")); return true; }
                pane.insertAtCaret("\t"); return true;
            }
            if (k === Qt.Key_Backtab) { pane.indentLines(-1); return true; }
            if ((k === Qt.Key_Return || k === Qt.Key_Enter) && !ctrl && !alt) { pane.newline(); return true; }
            if (k === Qt.Key_Home && !ctrl) { pane.smartHome(shift); return true; }
            if (k === Qt.Key_Backspace && !ctrl && edit.selectionStart === edit.selectionEnd && win.prefs.autoClose) {
                var p = edit.cursorPosition, a = pane.curText().charAt(p - 1), b = pane.curText().charAt(p);
                if ((a === "(" && b === ")") || (a === "[" && b === "]") || (a === "{" && b === "}") || (a === "\"" && b === "\"") || (a === "'" && b === "'")) { edit.remove(p - 1, p + 1); return true; }
                // a run of indent spaces goes back one indent at a time
                if (win.prefs.spaces && a === " ") {
                    var l = pane.lineOf(p), before = pane.curText().substring(pane.lineStarts[l], p);
                    if (/^ +$/.test(before)) { var cut = ((before.length - 1) % win.prefs.tabWidth) + 1; edit.remove(p - cut, p); return true; }
                }
                return false;
            }
            if (win.prefs.autoClose && !ctrl && ev.text.length === 1) {
                var t = ev.text, pairs = { "(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'", "`": "`" };
                var nx = pane.curText().charAt(edit.cursorPosition), pv = pane.curText().charAt(edit.cursorPosition - 1);
                if (")]}\"'`".indexOf(t) >= 0 && nx === t && edit.selectionStart === edit.selectionEnd) { edit.cursorPosition++; return true; }
                if (pairs[t] !== undefined) {
                    if ((t === "'" || t === "`") && (/\w/.test(pv) || pane.lang === "plain" || pane.lang === "md")) return false;
                    if (t === "\"" && /\w/.test(pv)) return false;
                    if (edit.selectedText.length) { var s0 = edit.selectionStart, s1 = edit.selectionEnd, inner = edit.selectedText; pane.replaceRange(s0, s1, t + inner + pairs[t]); edit.select(s0 + 1, s1 + 1); return true; }
                    if (nx.length && /\w/.test(nx)) return false;
                    var at = edit.cursorPosition;
                    edit.insert(at, t + pairs[t]);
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
        Timer { id: diskT; interval: 350; onTriggered: pane.checkDisk() }

        ColumnLayout {
            anchors.fill: parent
            spacing: Theme.s2

            // a banner about this file (only when there is something to say)
            Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { worn: false }
                visible: pane.banner.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                radius: Theme.r1
                color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                border.width: Theme.hair
                border.color: Theme.mxBleed ? "transparent" : pane.banner === "changed" || pane.banner === "gone" ? Theme.swaWarnMi : Theme.swaSeamInk
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s2
                    spacing: Theme.s3
                    NyxIcon { name: pane.banner === "readonly" ? "lock" : pane.banner === "large" || pane.banner === "latin" || pane.banner === "mixed" ? "info" : "warn"; size: 16
                              color: pane.banner === "changed" || pane.banner === "gone" ? Theme.swaWarnMi : Theme.swaAccInk }
                    Text { textFormat: Text.PlainText;
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        renderType: Theme.textCrisp
                        text: pane.banner === "changed" ? qsTr("Another program changed this file. Your version is unsaved.")
                            : pane.banner === "gone" ? qsTr("This file was moved or deleted outside the editor. Your text is still here.")
                            : pane.banner === "readonly" ? qsTr("You can't change this file (it is read-only). Save a copy to keep your edits.")
                            : pane.banner === "latin" ? qsTr("Opened as Western (Latin-1) because it isn't UTF-8. It is saved the same way.")
                            : pane.banner === "mixed" ? qsTr("This file mixed Windows and Linux line endings. It will be saved with %1.").arg(pane.eol.toUpperCase())
                            : pane.banner === "large" ? qsTr("A large file: colours are off so typing stays fast.") : ""
                    }
                    Tool { visible: pane.banner === "changed"; mark: qsTr("Load theirs"); onTapped: { pane.dirty = false; pane.reload(); } }
                    Tool { visible: pane.banner === "changed"; mark: qsTr("Keep mine"); onTapped: { pane.banner = ""; pane.mtime = 0; } }
                    Tool { visible: pane.banner === "gone" || pane.banner === "readonly"; mark: qsTr("Save as…"); onTapped: pane.save(true, null) }
                    Tool { visible: pane.banner === "gone"; mark: qsTr("Save again"); onTapped: { pane.mtime = 0; pane.writeTo(pane.path, true, null); } }
                    Tool { icon: "x"; tip: qsTr("Dismiss"); onTapped: pane.banner = "" }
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
                    plain: true; asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
                    visible: win.prefs.preview && pane.lang === "md"
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.round(pane.width * 0.44)
                    radius: Theme.r2
                    color: Theme.swaSheetInk
                    border.width: Theme.hair
                    border.color: Theme.swaSeamInk
                    clip: true
                    Flickable {
                        id: prevFlick
                        anchors.fill: parent
                        anchors.margins: Theme.s5
                        contentHeight: prevText.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        Text {
                            id: prevText
                            width: prevFlick.width
                            textFormat: Text.MarkdownText
                            wrapMode: Text.WordWrap
                            text: parent.parent.visible ? Syn.safeMarkdown(edit.text) : ""   // plaintext-ok: Syn.safeMarkdown turns raw HTML and pictures into text/links (Q-039f D1)
                            color: Theme.swaTextValue
                            linkColor: Theme.swaAccInk
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody + 1
                            renderType: Theme.textCrisp
                            onLinkActivated: function (l) { if (/^https?:/.test(l)) Quickshell.execDetached(["xdg-open", l]); }
                        }
                    }
                    ScrollRail { flick: prevFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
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
            height: Math.min(parent.height - Theme.s8 * 2, keysCol.implicitHeight + Theme.s6 * 2)
            radius: Theme.r3
            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
            TapHandler { }   // a click on the card does not close it
            Flickable {
                id: keysFlick
                anchors.fill: parent
                anchors.margins: Theme.s6
                contentHeight: keysCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: keysCol
                    width: keysFlick.width
                    spacing: Theme.s2
                    Text { textFormat: Text.PlainText; text: qsTr("Keyboard shortcuts"); color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; renderType: Theme.textCrisp }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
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
        }
    }
}
