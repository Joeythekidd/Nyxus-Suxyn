pragma ComponentBehavior: Bound
// Nyxus Suxyn — FILES. GTK layout (Places + list), widget glass.
// Does not touch tape, Media, or the bar popup.
//
// ══ 2026-11-19 · A REAL FILE MANAGER, SAME LOOK ═════════════════════════
// Owner: "I just want the look and everything like I have that matches my
// system but it to be a real file manager, without breaking anything ...
// not reinvent itself." So nothing here is restyled: every new surface is
// built from the parts this file already had — the ToolBtn, the row
// rectangle (elevated fill + iceHair border), the Cancel / Attach pills of
// pick mode — and every colour is a Theme token, so magma and glacier both
// follow `Theme.lookMagma` with no branch in this file.
//
// Added: select (click, Ctrl/Shift-click, Ctrl+A, arrows), double-click to
// open, Rename (F2), Move to Trash (Delete) + Trash view Restore / Empty
// Trash, Cut/Copy/Paste through the system clipboard (text/uri-list, so
// other apps interoperate), drag out / drop in, New Folder / New File with a
// name, hidden toggle (Ctrl+H), sort, type glyphs + cached thumbnails,
// Properties, Open With, and DEVICES / BOOKMARKS in the sidebar.
// The logic lives in files-io.py (ported from /opt/nyxus/nyxus_files.py).
//
// ══ 2026-11-21 · APPS STEP 4 ════════════════════════════════════════════
// Recursive search (Ctrl+Shift+F or the magnifier; runs in files-io.py, one
// cancellable process, 500-hit cap, skips .cache / node_modules / .git), an
// editable path bar (click it or Ctrl+L; ~ and Enter work), a grid view with
// thumbnails, Space quick look (image / text / first PDF page), Ctrl+Z undo
// for trash, rename and move (journal of the last 20 in files-io.py), and no
// more 6-second places poll: the sidebar re-reads on a udisks D-Bus event.
// No new timers that poll; the two Timers added are single-shot debounces.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Files")
    iconName: "nyxus-files"
    subtitleText: win.crumb
    open: Bus.filesOpen
    onDismissed: {
        if (win.pickMode)
            win.finishPick(false);
        Bus.filesOpen = false;
    }
    implicitWidth: 1180
    implicitHeight: 760
    minimumSize: Qt.size(900, 560)

    property string currentPath: ""
    property string crumb: qsTr("Home")
    property var places: []
    property var devices: []
    property var bookmarks: []
    property var entries: []
    property string filter: ""
    property var history: []
    property int histIndex: -1
    property int folderCount: 0
    property int fileCount: 0
    property int hiddenCount: 0
    property string freeText: ""
    property bool listing: false
    property bool pickMode: false
    property bool pickMultiple: true
    property string pickOut: ""
    property var picked: []

    // ── step 4 state ─────────────────────────────────────────────────
    property bool searchMode: false
    property bool searching: false
    property string searchNote: ""
    property bool pathEdit: false
    property bool gridMode: false
    property string previewPath: ""
    property var previewData: ({})

    // ── real-file-manager state ──────────────────────────────────────
    property bool showHidden: false
    property string sortKey: "name"          // name | date | size | type
    property bool sortDesc: false
    property var sel: ({})                   // path -> true
    property int anchorIdx: -1
    property int cursorIdx: -1
    property var clipPaths: []
    property string clipOp: ""               // "copy" | "cut" (ours)
    property var thumbs: ({})                // path -> cached png
    property var thumbTried: ({})
    property string notice: ""
    property bool ownDrag: false
    property string selectAfter: ""          // select this path after the next list
    // transfer progress
    property bool xferActive: false
    property bool xferShow: false
    property real xferProgress: 0
    property int xferIndex: 0
    property int xferCount: 0
    property string xferOp: ""
    // the sheet (one small dialog for every prompt)
    property string sheet: ""                // prompt | confirm | props | apps
    property string sheetAction: ""          // mkdir | touch | rename | empty
    property string sheetTitle: ""
    property string sheetTarget: ""
    property string sheetSeed: ""
    property var sheetData: ({})

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property string homePath: Quickshell.env("HOME") || "/"
    readonly property bool inTrash: win.currentPath === "trash:///"
    readonly property int rowH: 44
    readonly property int rowGap: 4
    readonly property int gridCols: grid.cols

    readonly property var shown: {
        var q = win.searchMode ? "" : win.filter.trim().toLowerCase();
        var src = win.entries;
        var outList = [];
        for (var i = 0; i < src.length; i++) {
            if (!q.length || String(src[i].name).toLowerCase().indexOf(q) >= 0)
                outList.push(src[i]);
        }
        var k = win.sortKey, d = win.sortDesc ? -1 : 1;
        outList.sort(function (x, y) {
            if (x.dir !== y.dir) return x.dir ? -1 : 1;
            var c = 0;
            if (k === "date") c = (x.mtime || 0) - (y.mtime || 0);
            else if (k === "size") c = (x.size || 0) - (y.size || 0);
            else if (k === "type") c = String(x.type || "").localeCompare(String(y.type || ""));
            if (c === 0)
                c = String(x.name).toLowerCase().localeCompare(String(y.name).toLowerCase());
            return c * d;
        });
        return outList;
    }
    readonly property var selPaths: {
        var a = [];
        var s = win.sel;
        for (var i = 0; i < win.shown.length; i++)
            if (s[win.shown[i].path]) a.push(win.shown[i].path);
        return a;
    }

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/files-io.py"; }
    function actCmd(action, arg) { return ["nyxus-context-menu.sh", "act", action, arg]; }
    function isArchivePath(path) {
        var s = String(path || "").toLowerCase();
        var suffixes = [".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2",
                        ".tbz2", ".tar.xz", ".txz", ".tar.zst", ".tzst",
                        ".7z", ".rar", ".gz", ".bz2", ".xz", ".zst"];
        for (var i = 0; i < suffixes.length; i++)
            if (s.length >= suffixes[i].length
                    && s.substring(s.length - suffixes[i].length) === suffixes[i])
                return true;
        return false;
    }
    function fileUri(p) {
        return "file://" + String(p).split("/").map(encodeURIComponent).join("/");
    }
    function uriPath(u) {
        var s = String(u);
        if (s.indexOf("file://") !== 0) return "";
        return decodeURIComponent(s.substring(7).replace(/^[^\/]*\//, "/"));
    }
    function baseName(p) { var s = String(p); return s.substring(s.lastIndexOf("/") + 1); }
    function glyphFor(ent) {
        switch (ent.kind) {
        case "folder": return "";
        case "image": return "";
        case "video": return "";
        case "audio": return "";
        case "archive": return "";
        case "pdf": return "";
        case "code": return "";
        case "text": return "";
        case "doc": return "";
        default: return ent.dir ? "" : "";
        }
    }
    function say(msg) {
        win.notice = String(msg || "");
        noticeTimer.restart();
    }

    // ── context menus ────────────────────────────────────────────────
    function fileContextEntries(path, isDir) {
        var many = win.selPaths.length > 1;
        if (win.inTrash) {
            return [
                { label: many ? qsTr("Restore %1 items").arg(win.selPaths.length) : qsTr("Restore"),
                  action: function () { win.restoreSelected(); } },
                { separator: true },
                { label: qsTr("Empty Trash…"), danger: true, action: function () { win.askEmptyTrash(); } }
            ];
        }
        var rows = [
            { label: qsTr("Open"), action: function () { win.openEntry({ "path": path, "dir": isDir }); } }
        ];
        if (!isDir)
            rows.push({ label: qsTr("Open With…"), action: function () { win.openWith(path); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Cut"), action: function () { win.clipSet("cut"); } });
        rows.push({ label: qsTr("Copy"), action: function () { win.clipSet("copy"); } });
        if (isDir && !many)
            rows.push({ label: qsTr("Paste into folder"), action: function () { win.paste(path); } });
        rows.push({ label: qsTr("Rename…"), enabled: !many, action: function () { win.askRename(path); } });
        rows.push({ label: many ? qsTr("Move %1 items to Trash").arg(win.selPaths.length) : qsTr("Move to Trash"),
                    danger: true, action: function () { win.trashSelected(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Open containing folder"), cmd: win.actCmd("open-folder", path) });
        rows.push({ label: qsTr("Copy path"), cmd: win.actCmd("copy-path", path) });
        if (!isDir && win.isArchivePath(path)) {
            rows.push({ label: qsTr("Extract here"), cmd: win.actCmd("extract-here", path) });
            rows.push({ label: qsTr("Extract to folder"), cmd: win.actCmd("extract-to", path) });
        }
        rows.push({ label: qsTr("Create archive"), cmd: win.actCmd("create-archive", path) });
        rows.push({ separator: true });
        if (win.searchMode)
            rows.push({ label: qsTr("Show in folder"), enabled: !many,
                        action: function () { win.showInFolder(path); } });
        rows.push({ label: qsTr("Properties"), action: function () { win.showProps(path); } });
        return rows;
    }
    function viewEntries() {
        var rows = [];
        if (win.inTrash) {
            rows.push({ label: qsTr("Empty Trash…"), danger: true, enabled: win.entries.length > 0,
                        action: function () { win.askEmptyTrash(); } });
            rows.push({ separator: true });
        } else {
            rows.push({ label: qsTr("New Folder…"), action: function () { win.askNew("mkdir"); } });
            rows.push({ label: qsTr("New File…"), action: function () { win.askNew("touch"); } });
            rows.push({ label: qsTr("Paste"), action: function () { win.paste(win.currentPath); } });
            rows.push({ label: qsTr("Select All"), action: function () { win.selectAll(); } });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Grid view"), check: win.gridMode,
                    action: function () { win.gridMode = !win.gridMode; } });
        rows.push({ label: qsTr("Show hidden files"), check: win.showHidden,
                    action: function () { win.toggleHidden(); } });
        if (!win.inTrash)
            rows.push({ label: qsTr("Search in this folder…"), action: function () { win.startSearch(); } });
        rows.push({ label: qsTr("Undo"), action: function () { win.undo(); } });
        rows.push({ separator: true });
        var keys = [["name", qsTr("Sort by name")], ["date", qsTr("Sort by date")],
                    ["size", qsTr("Sort by size")], ["type", qsTr("Sort by type")]];
        for (var i = 0; i < keys.length; i++) {
            (function (k, lbl) {
                rows.push({ label: lbl, check: win.sortKey === k,
                            action: function () { win.sortKey = k; } });
            })(keys[i][0], keys[i][1]);
        }
        rows.push({ label: qsTr("Descending"), check: win.sortDesc,
                    action: function () { win.sortDesc = !win.sortDesc; } });
        if (!win.inTrash) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Open terminal here"), cmd: win.actCmd("open-terminal", win.currentPath) });
            rows.push({ label: qsTr("Properties"), action: function () { win.showProps(win.currentPath); } });
        }
        rows.push({ label: qsTr("Refresh"), action: function () { win.refresh(); } });
        return rows;
    }
    function openMenuAt(item, pos, rows, title) {
        if (!item) return;
        var gp = item.mapToItem(null, pos.x, pos.y);
        // At the pointer: win.x is 0 on Wayland, so this opened top-left.
        Menu.openAtPointer(rows, null, title || "", win.x + gp.x, win.y + gp.y);
    }
    function openFileContext(item, path, isDir, pos, title) {
        if (!path || !item)
            return;
        win.openMenuAt(item, pos, win.fileContextEntries(path, isDir), title || path);
    }

    // ── navigation ───────────────────────────────────────────────────
    function go(path, record) {
        if (!path || path.length === 0)
            path = win.homePath;
        if (win.searchMode)
            win.endSearch();
        if (path !== win.currentPath) {
            win.sel = ({});
            win.anchorIdx = -1;
            win.cursorIdx = -1;
            listFlick.contentY = 0;
        }
        win.listing = true;
        listProc.command = ["python3", win.io(), "list", path, win.showHidden ? "1" : "0"];
        listProc.running = false;
        listProc.running = true;
        if (record !== false) {
            var h = win.history.slice(0, win.histIndex + 1);
            h.push(path);
            if (h.length > 40) h = h.slice(h.length - 40);
            win.history = h;
            win.histIndex = h.length - 1;
        }
    }
    // A plain re-list would throw the search results away, so while they are on
    // screen a refresh (F5, the folder watcher, after an operation) re-runs the search.
    function refresh() {
        if (win.searchMode) { win.runSearch(); return; }       // keep the results, re-run them
        if (win.currentPath.length) win.go(win.currentPath, false);
    }

    function back() {
        if (win.histIndex <= 0) return;
        win.histIndex -= 1;
        win.go(win.history[win.histIndex], false);
    }
    function forward() {
        if (win.histIndex >= win.history.length - 1) return;
        win.histIndex += 1;
        win.go(win.history[win.histIndex], false);
    }
    function up() {
        if (win.currentPath === "trash:///") {
            win.go(win.homePath);
            return;
        }
        var p = win.currentPath;
        if (!p || p === "/") return;
        var i = p.lastIndexOf("/");
        win.go(i <= 0 ? "/" : p.substring(0, i));
    }
    function openEntry(ent) {
        if (!ent) return;
        if (ent.dir && !win.inTrash) {
            win.go(ent.path);
            return;
        }
        if (win.pickMode) {
            win.togglePick(ent.path);
            return;
        }
        if (win.inTrash) {
            win.say(qsTr("Restore it first to open it"));
            return;
        }
        win.runOp(["open", ent.path], null);
    }
    function openSelected() {
        var p = win.selPaths;
        if (!p.length) return;
        if (p.length === 1) {
            for (var i = 0; i < win.shown.length; i++)
                if (win.shown[i].path === p[0]) { win.openEntry(win.shown[i]); return; }
        }
        for (var j = 0; j < p.length; j++)
            win.runOp(["open", p[j]], null);
    }
    function isPicked(path) {
        var a = win.picked || [];
        for (var i = 0; i < a.length; i++)
            if (a[i] === path) return true;
        return false;
    }
    function togglePick(path) {
        if (!path) return;
        var a = (win.picked || []).slice();
        var i = a.indexOf(path);
        if (i >= 0)
            a.splice(i, 1);
        else if (win.pickMultiple)
            a.push(path);
        else
            a = [path];
        win.picked = a;
    }
    function finishPick(ok) {
        var dest = win.pickOut;
        var lines = ok ? ((win.picked || []).join("\n")) : "__CANCEL__";
        if (dest && dest.length) {
            finishProc.command = ["python3", win.io(), "writepick", dest, lines];
            finishProc.running = false;
            finishProc.running = true;
        }
        win.pickMode = false;
        win.pickOut = "";
        win.picked = [];
    }
    function loadPlaces() {
        placeProc.running = false;
        placeProc.running = true;
    }

    // ── selection ────────────────────────────────────────────────────
    function isSel(path) { return win.sel[path] === true; }
    function selectOnly(path, idx) {
        var s = {};
        if (path) s[path] = true;
        win.sel = s;
        win.anchorIdx = idx;
        win.cursorIdx = idx;
    }
    function selectAll() {
        var s = {};
        for (var i = 0; i < win.shown.length; i++) s[win.shown[i].path] = true;
        win.sel = s;
    }
    function clickRow(idx, ent, mods) {
        body.forceActiveFocus();
        if (mods & Qt.ControlModifier) {
            var s = Object.assign({}, win.sel);
            if (s[ent.path]) delete s[ent.path]; else s[ent.path] = true;
            win.sel = s;
            win.anchorIdx = idx;
            win.cursorIdx = idx;
        } else if ((mods & Qt.ShiftModifier) && win.anchorIdx >= 0) {
            var r = {};
            var a = Math.min(win.anchorIdx, idx), b = Math.max(win.anchorIdx, idx);
            for (var i = a; i <= b && i < win.shown.length; i++) r[win.shown[i].path] = true;
            win.sel = r;
            win.cursorIdx = idx;
        } else {
            win.selectOnly(ent.path, idx);
        }
    }
    function moveCursor(delta, extend) {
        var n = win.shown.length;
        if (!n) return;
        var i = win.cursorIdx < 0 ? (delta > 0 ? 0 : n - 1) : Math.max(0, Math.min(n - 1, win.cursorIdx + delta));
        if (extend && win.anchorIdx >= 0) {
            var r = {};
            var a = Math.min(win.anchorIdx, i), b = Math.max(win.anchorIdx, i);
            for (var k = a; k <= b; k++) r[win.shown[k].path] = true;
            win.sel = r;
            win.cursorIdx = i;
        } else {
            win.selectOnly(win.shown[i].path, i);
        }
        if (win.gridMode) { grid.positionViewAtIndex(i, GridView.Contain); return; }
        var y = i * (win.rowH + win.rowGap);
        if (y < listFlick.contentY) listFlick.contentY = y;
        else if (y + win.rowH > listFlick.contentY + listFlick.height)
            listFlick.contentY = y + win.rowH - listFlick.height;
    }

    // ── recursive search ─────────────────────────────────────────────
    function startSearch() {
        if (win.inTrash) return;
        win.searchMode = true;
        filterField.inputItem.forceActiveFocus();
        filterField.inputItem.selectAll();
        if (filterField.text.trim().length >= 2) win.runSearch();
    }
    function runSearch() {
        var q = filterField.text.trim();
        searchProc.running = false;                 // cancels any search in flight
        if (!win.searchMode || q.length < 2 || win.currentPath.length === 0) {
            win.searching = false;
            if (win.searchMode) { win.entries = []; win.searchNote = ""; }
            return;
        }
        win.entries = [];
        win.sel = ({});
        win.anchorIdx = -1;
        win.cursorIdx = -1;
        listFlick.contentY = 0;
        win.searchNote = "";
        win.searching = true;
        searchProc.command = ["python3", win.io(), "search", win.currentPath,
                              win.showHidden ? "1" : "0", q];
        searchProc.running = true;
    }
    function searchLine(line) {
        var j;
        try { j = JSON.parse(String(line)); } catch (e) { return; }
        if (j.hits) win.entries = win.entries.concat(j.hits);
        if (j.done) {
            win.searching = false;
            if (j.ok === false) win.searchNote = j.error || "";
            else win.searchNote = j.capped ? qsTr("First %1 results — narrow the search").arg(j.count)
                                  : (j.timeout ? qsTr("Stopped after a while — %1 results so far").arg(j.count)
                                                : qsTr("%1 results").arg(j.count));
            win.queueThumbs();
        }
    }
    // Leave search mode and put the folder back. `relist` false when go()
    // is about to list somewhere else anyway.
    function endSearch() {
        searchProc.running = false;
        searchDebounce.stop();
        win.searching = false;
        win.searchMode = false;
        win.searchNote = "";
        win.entries = [];
        if (filterField.text.length) filterField.text = "";
    }
    function exitSearch() {
        win.endSearch();
        win.refresh();
        body.forceActiveFocus();
    }
    function showInFolder(path) {
        var i = String(path).lastIndexOf("/");
        win.selectAfter = path;
        win.go(i <= 0 ? "/" : String(path).substring(0, i));
    }

    // ── editable path bar ────────────────────────────────────────────
    function startPathEdit() {
        win.pathEdit = true;
        pathInput.text = win.currentPath.length ? win.currentPath : win.homePath;
        pathInput.forceActiveFocus();
        pathInput.selectAll();
    }
    function endPathEdit() {
        win.pathEdit = false;
        body.forceActiveFocus();
    }
    function submitPath(text) {
        var t = String(text || "").trim();
        win.runOp(["resolve", t, win.currentPath], function (r) {
            if (!r.ok) {
                win.say(r.error || qsTr("That place does not exist"));
                return;
            }
            win.endPathEdit();
            if (r.kind === "file") {
                win.selectAfter = r.path;
                win.go(r.parent);
            } else {
                win.go(r.path);
            }
        });
    }

    // ── quick look (Space) ───────────────────────────────────────────
    function openPreview(path) {
        if (!path || path === "trash:///") return;
        win.previewPath = path;
        win.previewData = ({});
        win.runOp(["preview", path], function (r) {
            if (win.previewPath === path) win.previewData = r;     // not stale
        });
    }
    function closePreview() { win.previewPath = ""; win.previewData = ({}); }
    function previewStep(delta) {
        win.moveCursor(delta, false);
        if (win.selPaths.length === 1) win.openPreview(win.selPaths[0]);
    }

    // ── undo (Ctrl+Z) ────────────────────────────────────────────────
    function undo() {
        if (win.pickMode) return;
        win.runOp(["undo"], function (r) {
            win.say(r.ok ? qsTr("Undid: %1").arg(r.label) : (r.error || qsTr("Could not undo")));
            win.refresh();
            win.loadPlaces();
        });
    }

    // ── operations (one queue, one helper process at a time) ─────────
    property var opQueue: []
    property var opCb: null
    function runOp(args, cb) {
        win.opQueue = win.opQueue.concat([{ "args": args, "cb": cb || null }]);
        win.pumpOps();
    }
    function pumpOps() {
        if (opProc.running || win.opQueue.length === 0) return;
        var j = win.opQueue[0];
        win.opQueue = win.opQueue.slice(1);
        win.opCb = j.cb;
        opProc.command = ["python3", win.io()].concat(j.args);
        opProc.running = true;
    }
    function opDone(text) {
        var t = String(text || "").trim();
        var lines = t.split("\n");
        var r = { "ok": false, "error": qsTr("The helper did not answer") };
        try { r = JSON.parse(lines[lines.length - 1]); } catch (e) { }
        var cb = win.opCb;
        win.opCb = null;
        try {
            if (cb) cb(r);
            else if (!r.ok && r.error) win.say(r.error);
        } catch (e2) { console.warn("[Files] op callback: " + e2); }
        Qt.callLater(win.pumpOps);
    }

    function trashSelected() {
        if (win.inTrash || win.pickMode) return;
        var p = win.selPaths;
        if (!p.length) return;
        win.runOp(["trash"].concat(p), function (r) {
            win.say(r.ok ? (r.count === 1 ? qsTr("Moved to Trash") : qsTr("Moved %1 items to Trash").arg(r.count))
                         : r.error);
            win.refresh();
        });
    }
    function restoreSelected() {
        var p = win.selPaths;
        if (!p.length) { win.say(qsTr("Select something in the Trash to restore")); return; }
        win.runOp(["restore"].concat(p), function (r) {
            win.say(r.ok ? qsTr("Restored %1 item(s)").arg(r.count) : r.error);
            win.refresh();
        });
    }
    function askEmptyTrash() {
        win.sheetAction = "empty";
        win.sheetTitle = qsTr("Empty the Trash?");
        win.sheetData = ({ "count": win.inTrash ? win.entries.length : -1 });
        win.sheet = "confirm";
    }
    function emptyTrash() {
        win.runOp(["emptytrash"], function (r) {
            win.say(r.ok ? qsTr("Trash emptied") : r.error);
            win.refresh();
        });
    }
    function askNew(kind) {
        if (win.inTrash || !win.currentPath.length) return;
        win.sheetAction = kind;
        win.sheetTitle = kind === "mkdir" ? qsTr("New Folder") : qsTr("New File");
        win.sheetTarget = win.currentPath;
        win.sheetSeed = kind === "mkdir" ? qsTr("New Folder") : qsTr("New File.txt");
        win.sheet = "prompt";
    }
    function askRename(path) {
        if (win.inTrash || !path) return;
        win.sheetAction = "rename";
        win.sheetTitle = qsTr("Rename");
        win.sheetTarget = path;
        win.sheetSeed = win.baseName(path);
        win.sheet = "prompt";
    }
    function submitPrompt(name) {
        name = String(name || "").trim();
        if (!name.length) return;
        if (name.indexOf("/") >= 0 || name === "." || name === "..") {
            win.say(qsTr("A name cannot contain “/”"));
            return;
        }
        var act = win.sheetAction, target = win.sheetTarget;
        win.closeSheet();
        if (act === "rename") {
            if (name === win.baseName(target)) return;
            win.runOp(["rename", target, name], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.selectAfter = r.path;
                win.refresh();
            });
        } else {
            var dest = (target === "/" ? "" : target) + "/" + name;
            win.runOp([act, dest], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.selectAfter = r.path;
                win.refresh();
            });
        }
    }
    function closeSheet() {
        win.sheet = "";
        win.sheetData = ({});
        body.forceActiveFocus();
    }
    function showProps(path) {
        win.sheetTitle = qsTr("Properties");
        win.sheetData = ({ "loading": true, "name": win.baseName(path) });
        win.sheet = "props";
        win.runOp(["props", path], function (r) {
            if (win.sheet === "props") win.sheetData = r;
        });
    }
    function openWith(path) {
        win.sheetTitle = qsTr("Open With");
        win.sheetTarget = path;
        win.sheetData = ({ "loading": true, "apps": [] });
        win.sheet = "apps";
        win.runOp(["apps", path], function (r) {
            if (win.sheet === "apps") win.sheetData = r;
        });
    }
    function launchWith(appId) {
        var p = win.sheetTarget;
        win.closeSheet();
        win.runOp(["openwith", appId, p], function (r) { if (!r.ok) win.say(r.error || qsTr("Could not open")); });
    }
    function toggleHidden() {
        win.showHidden = !win.showHidden;
        win.refresh();
    }

    // ── clipboard ────────────────────────────────────────────────────
    function clipSet(op) {
        var p = win.selPaths;
        if (!p.length || win.inTrash) return;
        win.clipPaths = p;
        win.clipOp = op;
        win.runOp(["clipset", op].concat(p), function (r) {
            win.say(r.ok ? (op === "cut" ? qsTr("Cut %1 item(s) — paste to move").arg(p.length)
                                         : qsTr("Copied %1 item(s)").arg(p.length))
                         : r.error);
        });
    }
    function sameSet(a, b) {
        if (!a || !b || a.length !== b.length) return false;
        var m = {};
        for (var i = 0; i < a.length; i++) m[a[i]] = true;
        for (var j = 0; j < b.length; j++) if (!m[b[j]]) return false;
        return true;
    }
    function paste(dest) {
        if (!dest || dest === "trash:///") return;
        win.runOp(["clipget"], function (r) {
            var paths = r.paths || [];
            var op = r.op === "move" ? "move" : "copy";
            var ours = win.clipPaths.length > 0 && (paths.length === 0 || win.sameSet(paths, win.clipPaths));
            if (ours) {
                paths = win.clipPaths;
                op = win.clipOp === "cut" ? "move" : "copy";
            }
            if (!paths.length) { win.say(qsTr("Nothing to paste")); return; }
            if (ours && op === "move") { win.clipPaths = []; win.clipOp = ""; }
            win.transfer(op, dest, paths);
        });
    }
    function isCut(path) {
        if (win.clipOp !== "cut") return false;
        return win.clipPaths.indexOf(path) >= 0;
    }

    // ── copy / move with progress ────────────────────────────────────
    function transfer(op, dest, paths) {
        if (!paths || !paths.length) return;
        if (win.xferActive) { win.say(qsTr("Wait for the current copy to finish")); return; }
        var clean = [];
        for (var i = 0; i < paths.length; i++)
            if (paths[i] && paths[i] !== dest) clean.push(paths[i]);
        if (!clean.length) return;
        win.xferOp = op;
        win.xferProgress = 0;
        win.xferIndex = 0;
        win.xferCount = clean.length;
        win.xferActive = true;
        xferShowTimer.restart();
        transferProc.command = ["python3", win.io(), "transfer", op, dest].concat(clean);
        transferProc.running = false;
        transferProc.running = true;
    }
    function xferLine(line) {
        var j;
        try { j = JSON.parse(String(line)); } catch (e) { return; }
        if (j.progress !== undefined) {
            win.xferProgress = j.progress;
            win.xferIndex = j.index || 0;
            win.xferCount = j.count || win.xferCount;
        }
        if (j.done) {
            win.xferActive = false;
            win.xferShow = false;
            var n = (j.made || []).length;
            if (j.ok)
                win.say(j.op === "move" ? qsTr("Moved %1 item(s)").arg(n) : qsTr("Copied %1 item(s)").arg(n));
            else
                win.say(j.error || qsTr("Something could not be copied"));
            win.refresh();
            win.loadPlaces();
        }
    }
    function dropUrls(drop, dest) {
        if (!dest || dest === "trash:///" || !drop.hasUrls) return;
        var paths = [];
        for (var i = 0; i < drop.urls.length; i++) {
            var p = win.uriPath(drop.urls[i]);
            if (p.length && p !== dest) paths.push(p);
        }
        if (!paths.length) return;
        var copy;
        if (win.ownDrag)
            copy = drop.proposedAction === Qt.CopyAction;      // Ctrl held
        else
            copy = !(drop.supportedActions & Qt.MoveAction);
        drop.accept(copy ? Qt.CopyAction : Qt.MoveAction);
        win.transfer(copy ? "copy" : "move", dest, paths);
    }

    // ── thumbnails (lazy, shared cache, batches of 40) ───────────────
    function queueThumbs() {
        if (thumbProc.running || win.inTrash) return;
        var need = [];
        var tried = win.thumbTried;
        for (var i = 0; i < win.entries.length && need.length < 40; i++) {
            var e = win.entries[i];
            if ((e.kind === "image" || e.kind === "video") && !e.thumb
                    && !win.thumbs[e.path] && !tried[e.path] && e.size < 80 * 1024 * 1024)
                need.push(e.path);
        }
        if (!need.length) return;
        var t = Object.assign({}, tried);
        for (var k = 0; k < need.length; k++) t[need[k]] = true;
        win.thumbTried = t;
        thumbProc.command = ["python3", win.io(), "thumbs"].concat(need);
        thumbProc.running = true;
    }

    // ── keyboard ─────────────────────────────────────────────────────
    function handleKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
        var shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
        var alt = (ev.modifiers & Qt.AltModifier) !== 0;
        if (win.sheet.length) {
            if (ev.key === Qt.Key_Escape) { win.closeSheet(); return true; }
            return false;
        }
        if (win.previewPath.length) {              // quick look owns the keys
            switch (ev.key) {
            case Qt.Key_Space: case Qt.Key_Escape: case Qt.Key_Return: case Qt.Key_Enter:
                win.closePreview(); return true;
            case Qt.Key_Left: case Qt.Key_Up: win.previewStep(-1); return true;
            case Qt.Key_Right: case Qt.Key_Down: win.previewStep(1); return true;
            }
            return true;
        }
        switch (ev.key) {
        case Qt.Key_Escape:
            if (win.searchMode) { win.exitSearch(); return true; }
            if (win.selPaths.length) { win.sel = ({}); return true; }
            return false;
        case Qt.Key_Space:
            if (win.selPaths.length === 1) { win.openPreview(win.selPaths[0]); return true; }
            if (win.cursorIdx >= 0 && win.cursorIdx < win.shown.length) {
                win.openPreview(win.shown[win.cursorIdx].path); return true;
            }
            return false;
        case Qt.Key_Z: if (ctrl) { win.undo(); return true; } break;
        case Qt.Key_L: if (ctrl) { win.startPathEdit(); return true; } break;
        case Qt.Key_G: if (ctrl) { win.gridMode = !win.gridMode; return true; } break;
        case Qt.Key_A: if (ctrl) { win.selectAll(); return true; } break;
        case Qt.Key_C: if (ctrl) { win.clipSet("copy"); return true; } break;
        case Qt.Key_X: if (ctrl) { win.clipSet("cut"); return true; } break;
        case Qt.Key_V: if (ctrl) { win.paste(win.currentPath); return true; } break;
        case Qt.Key_H: if (ctrl) { win.toggleHidden(); return true; } break;
        case Qt.Key_N: if (ctrl && shift) { win.askNew("mkdir"); return true; } break;
        case Qt.Key_F:
            if (ctrl && shift) { win.startSearch(); return true; }
            if (ctrl) { filterField.inputItem.forceActiveFocus(); return true; }
            break;
        case Qt.Key_R: if (ctrl) { win.refresh(); return true; } break;
        case Qt.Key_I: if (ctrl && win.selPaths.length === 1) { win.showProps(win.selPaths[0]); return true; } break;
        case Qt.Key_F5: win.refresh(); return true;
        case Qt.Key_F2:
            if (win.selPaths.length === 1) win.askRename(win.selPaths[0]);
            return true;
        case Qt.Key_Delete:
            if (win.inTrash) return false;
            win.trashSelected();
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (alt && win.selPaths.length === 1) { win.showProps(win.selPaths[0]); return true; }
            win.openSelected();
            return true;
        case Qt.Key_Backspace: win.back(); return true;
        case Qt.Key_Left:
            if (alt) { win.back(); return true; }
            if (win.gridMode) { win.moveCursor(-1, shift); return true; }
            break;
        case Qt.Key_Right:
            if (alt) { win.forward(); return true; }
            if (win.gridMode) { win.moveCursor(1, shift); return true; }
            break;
        case Qt.Key_Up:
            if (alt) { win.up(); return true; }
            win.moveCursor(win.gridMode ? -win.gridCols : -1, shift); return true;
        case Qt.Key_Down: win.moveCursor(win.gridMode ? win.gridCols : 1, shift); return true;
        case Qt.Key_Home: win.moveCursor(-100000, shift); return true;
        case Qt.Key_End: win.moveCursor(100000, shift); return true;
        }
        return false;
    }

    onOpenChanged: if (open) {
        loadPlaces();
        if (win.currentPath.length === 0 && !win.pickMode)
            win.go(win.homePath);
        body.forceActiveFocus();
    }
    onVisibleChanged: if (visible && win.currentPath.length === 0)
        win.go(win.homePath)

    IpcHandler {
        target: "files"
        function ready(): string { return "ready"; }
        function engage(): string {
            win.pickMode = false;
            win.pickOut = "";
            win.picked = [];
            Bus.filesOpen = true;
            if (win.currentPath.length === 0)
                win.go(win.homePath);
            return "files";
        }
        function at(path: string): string {
            win.pickMode = false;
            win.pickOut = "";
            win.picked = [];
            Bus.filesOpen = true;
            win.go(path);
            return path;
        }
        function dismiss(): string { Bus.filesOpen = false; return "hidden"; }
        function pick(outPath: string, startDir: string, multiple: string): string {
            win.pickMode = true;
            win.pickMultiple = multiple !== "0";
            win.pickOut = outPath;
            win.picked = [];
            Bus.filesOpen = true;
            var dest = startDir && startDir.length ? startDir : win.homePath;
            win.go(dest);
            return "pick";
        }
        // Read-only probes for checking the window without touching input.
        function state(): string {
            return JSON.stringify({ "path": win.currentPath, "shown": win.shown.length,
                                    "selected": win.selPaths.length, "hidden": win.showHidden,
                                    "sort": win.sortKey, "sheet": win.sheet,
                                    "devices": win.devices.length, "bookmarks": win.bookmarks.length,
                                    "thumbs": Object.keys(win.thumbs).length });
        }
        // UI hooks (scripts / checks). They only open what a click would.
        function select(path: string): string {
            var s = {};
            var ps = path.split("\n");
            for (var i = 0; i < ps.length; i++) if (ps[i].length) s[ps[i]] = true;
            win.sel = s;
            return String(win.selPaths.length);
        }
        function sheet(kind: string, path: string): string {
            if (kind === "rename") win.askRename(path);
            else if (kind === "props") win.showProps(path);
            else if (kind === "apps") win.openWith(path);
            else if (kind === "mkdir" || kind === "touch") win.askNew(kind);
            else if (kind === "empty") win.askEmptyTrash();
            else win.closeSheet();
            return win.sheet;
        }
        function view(hidden: string, sort: string): string {
            if ((hidden === "1") !== win.showHidden) win.toggleHidden();
            if (sort.length) win.sortKey = sort;
            return win.sortKey;
        }
    }

    Timer {
        id: noticeTimer
        interval: 4000
        onTriggered: win.notice = ""
    }
    Timer {
        id: xferShowTimer
        interval: 400
        onTriggered: win.xferShow = win.xferActive
    }
    // ── follow the folder (QA 2026-11-20) ────────────────────────────
    // A file made by another program only appeared after a manual Refresh.
    // One `inotifywait -m` on the folder being shown, only while the window
    // is up, restarted on navigation; bursts (a copy, an extract) settle
    // into a single re-list. No inotifywait on the machine: nothing changes.
    function rewatch() {
        dirWatch.running = false;
        if (!win.visible || win.currentPath.length === 0 || win.inTrash)
            return;
        dirWatch.command = ["inotifywait", "-mq",
                            "-e", "create,delete,moved_to,moved_from,close_write",
                            "--format", "%e", win.currentPath];
        dirWatch.running = true;
    }
    onCurrentPathChanged: win.rewatch()
    onInTrashChanged: win.rewatch()
    Connections {
        target: win
        function onVisibleChanged() { win.rewatch(); }
    }
    Process {
        id: dirWatch
        running: false
        stdout: SplitParser { onRead: function (line) { dirSettle.restart(); } }
    }
    Timer {
        id: dirSettle
        interval: 450
        onTriggered: if (win.visible && !win.listing) win.refresh(); else if (win.visible) dirSettle.restart()
    }

    // Drives come and go (a USB stick). This used to re-list the places every
    // 6 s while the window was up. Now: one `gdbus monitor` on udisks2 while
    // the window is visible; a drive appearing/disappearing or a mount point
    // changing triggers a single re-read (debounced). Places are also re-read
    // when the window opens and after every copy / move / unmount. No udisks
    // or gdbus on the machine: the process just exits and nothing changes.
    Process {
        id: udisksWatch
        running: win.visible
        // no --object-path: MountPoints changes are signalled on each block
        // device's own object, not on the manager object.
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.UDisks2"]
        stdout: SplitParser {
            onRead: function (line) {
                if (/InterfacesAdded|InterfacesRemoved|MountPoints/.test(String(line)))
                    placesSettle.restart();
            }
        }
    }
    Timer {
        id: placesSettle
        interval: 600
        onTriggered: if (win.visible) win.loadPlaces()
    }
    Timer {
        id: searchDebounce
        interval: 450
        onTriggered: win.runSearch()
    }
    Process {
        id: searchProc
        running: false
        command: ["true"]
        stdout: SplitParser {
            onRead: function (data) { win.searchLine(data); }
        }
        onExited: function (code) { if (win.searching && code !== 0) win.searching = false; }
    }

    Process {
        id: placeProc
        running: false
        command: ["python3", win.io(), "places"]
        onExited: function (code) { if (code !== 0) console.warn("[Files] places list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.places = j.places || [];
                    win.devices = j.devices || [];
                    win.bookmarks = j.bookmarks || [];
                } catch (e) { }
            }
        }
    }
    Process {
        id: listProc
        running: false
        command: ["python3", win.io(), "list", win.homePath]
        onExited: function (code) { if (code !== 0) console.warn("[Files] folder list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                win.listing = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok === false && j.error)
                        win.say(j.error);
                    win.currentPath = j.path || win.currentPath;
                    win.crumb = j.label || win.crumb;
                    win.entries = j.entries || [];
                    win.folderCount = j.folders || 0;
                    win.fileCount = j.files || 0;
                    win.hiddenCount = j.hiddenCount || 0;
                    win.freeText = j.free || "";
                    // Drop selections that no longer exist.
                    var keep = {}, live = {};
                    for (var i = 0; i < win.entries.length; i++) live[win.entries[i].path] = true;
                    for (var p in win.sel) if (live[p]) keep[p] = true;
                    if (win.selectAfter.length && live[win.selectAfter]) {
                        keep = {};
                        keep[win.selectAfter] = true;
                    }
                    win.selectAfter = "";
                    win.sel = keep;
                    win.queueThumbs();
                } catch (e) { }
            }
        }
    }
    Process {
        id: opProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: win.opDone(this.text)
        }
    }
    Process {
        id: transferProc
        running: false
        command: ["true"]
        stdout: SplitParser {
            onRead: function (data) { win.xferLine(data); }
        }
        onExited: function (code) {
            if (win.xferActive) {      // died without a final line
                win.xferActive = false;
                win.xferShow = false;
                win.refresh();
            }
        }
    }
    Process {
        id: thumbProc
        running: false
        command: ["true"]
        stdout: SplitParser {
            onRead: function (data) {
                var j;
                try { j = JSON.parse(String(data)); } catch (e) { return; }
                if (j.path && j.thumb) {
                    var t = Object.assign({}, win.thumbs);
                    t[j.path] = j.thumb;
                    win.thumbs = t;
                }
                if (j.done) Qt.callLater(win.queueThumbs);
            }
        }
    }
    Process {
        id: finishProc
        running: false
        command: ["true"]
    }

    component ToolBtn: SetButton {
        id: tb
        property string mark: ""
        property string iconGlyph: ""
        property bool on: false
        signal tapped()
        small: true
        ghost: !tb.on
        icon: ({ "\u2039": "prev", "\u203a": "next", "\u2303": "up", "+": "plus", "\u22ef": "more",
                 "\uf002": "search", "\uf03a": "list", "\uf00a": "grid" })[tb.iconGlyph.length ? tb.iconGlyph : tb.mark] || "more"
        onClicked: tb.tapped()
    }

    // The pick-mode pills, reused for every new button so nothing new is drawn.
    component PillBtn: SetButton {
        id: pb
        property string label: ""
        property bool active: true
        signal tapped()
        text: pb.label
        enabled: pb.active
        onClicked: pb.tapped()
    }

    component SideHead: Text {
        renderType: Theme.textCrisp
        color: FaceKit.instDim
        font.family: FaceKit.fNum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.16 * Theme.instTLabel
    }

    component SideRow: Item {
        id: sr
        property string label: ""
        property string path: ""
        property string glyph: ""
        property bool ejectable: false
        readonly property bool current: sr.path === win.currentPath
        height: 40
        SetEtch {
            visible: sr.current || sideDrop.containsDrag || srHov.hovered
            anchors.fill: parent
            cut: Theme.instChamferSm
            edge: sr.current || sideDrop.containsDrag ? FaceKit.instLine : FaceKit.instLineSoft
            fill: sr.current || sideDrop.containsDrag ? FaceKit.instWashHot : FaceKit.instWash
        }
        Text {
            renderType: Theme.textCrisp
            id: srGlyph
            visible: sr.glyph.length > 0
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Theme.s4
            text: sr.glyph
            color: sr.current ? FaceKit.instLit : FaceKit.instMuted
            font.family: Theme.fIcon
            font.pixelSize: Theme.tCaption
        }
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Theme.s4 + (sr.glyph.length ? 20 : 0)
            anchors.right: parent.right
            anchors.rightMargin: sr.ejectable ? 30 : 0
            text: sr.label
            color: sr.current ? FaceKit.text : FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.instTBody
            font.weight: sr.current ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
        }
        HoverHandler { id: srHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: win.go(sr.path) }
        DropArea {
            id: sideDrop
            anchors.fill: parent
            enabled: sr.path !== "/"
            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
            onDropped: function (drop) {
                if (sr.path === "trash:///") {
                    var ps = [];
                    for (var i = 0; i < drop.urls.length; i++) {
                        var p = win.uriPath(drop.urls[i]);
                        if (p.length) ps.push(p);
                    }
                    if (ps.length) {
                        drop.accept(Qt.MoveAction);
                        win.runOp(["trash"].concat(ps), function (r) {
                            win.say(r.ok ? qsTr("Moved to Trash") : r.error);
                            win.refresh();
                        });
                    }
                    return;
                }
                win.dropUrls(drop, sr.path);
            }
        }
        Rectangle {
            visible: sr.ejectable
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 26; height: 26
            radius: Theme.r1
            color: ejHov.hovered ? Theme.elevated : "transparent"
            Text {
                renderType: Theme.textCrisp
                anchors.centerIn: parent
                text: ""
                color: ejHov.hovered ? Theme.text : FaceKit.instMuted
                font.family: Theme.fIcon
                font.pixelSize: Theme.tCaption
            }
            HoverHandler { id: ejHov; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: {
                    var p = sr.path;
                    if (win.currentPath.indexOf(p) === 0) win.go(win.homePath);
                    win.runOp(["unmount", p], function (r) {
                        win.say(r.ok ? qsTr("Safe to remove") : (r.error || qsTr("Could not unmount")));
                        win.loadPlaces();
                    });
                }
            }
        }
    }

    Item {
        id: body
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (event) {
            if (win.handleKey(event))
                event.accepted = true;
        }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        Item {
            Layout.preferredWidth: 220
            Layout.maximumWidth: 220
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                spacing: 2
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("PLACES")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                    topPadding: 2
                    bottomPadding: Theme.s2
                }
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: placeCol.height
                    Column {
                        id: placeCol
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: win.places
                            delegate: SideRow {
                                required property var modelData
                                width: placeCol.width
                                label: modelData.label
                                path: modelData.path
                            }
                        }
                        SideHead {
                            visible: win.devices.length > 0
                            topPadding: Theme.s5
                            bottomPadding: Theme.s2
                            text: qsTr("DEVICES")
                        }
                        Repeater {
                            model: win.devices
                            delegate: SideRow {
                                required property var modelData
                                width: placeCol.width
                                label: modelData.label
                                path: modelData.path
                                glyph: ""
                                ejectable: true
                            }
                        }
                        SideHead {
                            visible: win.bookmarks.length > 0
                            topPadding: Theme.s5
                            bottomPadding: Theme.s2
                            text: qsTr("BOOKMARKS")
                        }
                        Repeater {
                            model: win.bookmarks
                            delegate: SideRow {
                                required property var modelData
                                width: placeCol.width
                                label: modelData.label
                                path: modelData.path
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            topPadding: Theme.s5
                            text: qsTr("NETWORK")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Theme.wStrong
                            font.letterSpacing: Theme.trackMicro
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("Network")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tHead
                            leftPadding: Theme.s4
                            topPadding: Theme.s2
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            color: FaceKit.instLineSoft
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: Theme.s4
            spacing: Theme.s3

            AppInst {
                Layout.fillWidth: true
                label: qsTr("Location")
                status: win.listing || win.searching ? qsTr("Working") : (win.inTrash ? qsTr("Trash") : (win.searchMode ? qsTr("Search") : qsTr("Local")))
                level: win.listing || win.searching ? 1 : 0
                live: win.freeText
                readonly property int nSel: win.selPaths.length
                readouts: [{ label: qsTr("Folders"), value: String(win.folderCount) },
                           { label: qsTr("Files"), value: String(win.fileCount) },
                           { label: qsTr("Selected"), value: String(nSel) },
                           { label: qsTr("Hidden"), value: String(win.hiddenCount), level: -1 }]
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                ToolBtn { mark: "‹"; enabled: win.histIndex > 0; onTapped: win.back() }
                ToolBtn { mark: "›"; enabled: win.histIndex < win.history.length - 1; onTapped: win.forward() }
                ToolBtn { mark: "⌃"; onTapped: win.up() }
                // Path bar: shows the folder's name; click it (or Ctrl+L) and it
                // becomes the full path you can type. Enter goes, Esc cancels.
                Item {
                    Layout.preferredWidth: win.pathEdit ? 380 : 140
                    Layout.preferredHeight: 36
                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferSm
                        fill: win.pathEdit ? FaceKit.a(Theme.void_, 0.5) : FaceKit.instWash
                        edge: win.pathEdit || crumbHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !win.pathEdit
                        anchors.centerIn: parent
                        width: parent.width - 16
                        text: win.searchMode ? qsTr("Search") : win.crumb
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                    HoverHandler { id: crumbHov; cursorShape: Qt.IBeamCursor }
                    TapHandler { enabled: !win.pathEdit; onTapped: win.startPathEdit() }
                    TextInput {
                        renderType: Theme.textCrisp
                        id: pathInput
                        visible: win.pathEdit
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s4
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        clip: true
                        selectByMouse: true
                        onAccepted: win.submitPath(text)
                        onActiveFocusChanged: if (!activeFocus && win.pathEdit) win.endPathEdit()
                        Keys.onEscapePressed: win.endPathEdit()
                    }
                }
                SetField {
                    id: filterField
                    placeholder: win.searchMode ? qsTr("Search in %1 (all folders below)").arg(win.crumb) : qsTr("Filter")
                    onEdited: function (t) {
                        win.filter = t;
                        if (win.searchMode) searchDebounce.restart();
                    }
                    inputItem.Keys.onEscapePressed: {
                        if (win.searchMode) { win.exitSearch(); return; }
                        filterField.text = "";
                        body.forceActiveFocus();
                    }
                    inputItem.Keys.onDownPressed: body.forceActiveFocus()
                    inputItem.Keys.onReturnPressed: {
                        if (win.searchMode) { searchDebounce.stop(); win.runSearch(); }
                        body.forceActiveFocus();
                    }
                }
                ToolBtn {
                    iconGlyph: "\uf002"
                    on: win.searchMode
                    enabled: !win.inTrash
                    onTapped: win.searchMode ? win.exitSearch() : win.startSearch()
                }
                ToolBtn {
                    iconGlyph: win.gridMode ? "\uf03a" : "\uf00a"
                    onTapped: win.gridMode = !win.gridMode
                }
                ToolBtn {
                    mark: "+"
                    enabled: !win.inTrash
                    onTapped: win.askNew("mkdir")
                }
                ToolBtn {
                    id: viewBtn
                    mark: "⋯"
                    onTapped: win.openMenuAt(viewBtn, Qt.point(0, viewBtn.height + 4),
                                             win.viewEntries(), win.crumb)
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                Flickable {
                    id: listFlick
                    anchors.fill: parent
                    visible: !win.gridMode
                    clip: true
                    // Not flicked by mouse-drag: a press-and-drag on a row is a
                    // FILE drag. The wheel / touchpad scrolls through the
                    // WheelHandler below.
                    interactive: false
                    contentWidth: width
                    contentHeight: Math.max(height, listCol.height)
                    boundsBehavior: Flickable.StopAtBounds

                    WheelHandler {
                        target: null
                        onWheel: function (ev) {
                            var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                            var maxY = Math.max(0, listFlick.contentHeight - listFlick.height);
                            listFlick.contentY = Math.max(0, Math.min(maxY, listFlick.contentY - dy));
                        }
                    }

                    // Empty space: click clears the selection, right-click is the
                    // folder menu. Rows sit on top and take their own clicks.
                    MouseArea {
                        width: listFlick.width
                        height: listFlick.contentHeight
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPressed: function (mouse) {
                            body.forceActiveFocus();
                            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                win.sel = ({});
                            if (mouse.button === Qt.RightButton)
                                win.openMenuAt(this, Qt.point(mouse.x, mouse.y), win.viewEntries(), win.crumb);
                        }
                    }

                    Column {
                        id: listCol
                        width: listFlick.width
                        spacing: win.rowGap
                        Repeater {
                            model: win.gridMode ? [] : win.shown
                            delegate: Item {
                                id: rowItem
                                required property var modelData
                                required property int index
                                width: listCol.width
                                height: win.rowH
                                readonly property bool chosen: win.pickMode ? win.isPicked(modelData.path)
                                                                            : win.isSel(modelData.path)
                                readonly property string thumbSrc: win.thumbs[modelData.path] || modelData.thumb || ""
                                opacity: win.isCut(modelData.path) ? 0.5 : 1
                                SetEtch {
                                    anchors.fill: parent
                                    cut: Theme.instChamferSm
                                    fill: rowItem.chosen || rowDrop.containsDrag ? FaceKit.instWashHot
                                          : (rowHov.hovered ? FaceKit.instWash : "transparent")
                                    edge: rowItem.chosen || rowDrop.containsDrag ? FaceKit.instLine
                                          : (rowHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft)
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s5
                                    spacing: Theme.s4
                                    Item {
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        SetEtch {
                                            anchors.fill: parent
                                            cut: Theme.instChamferSm
                                            edge: rowItem.chosen ? FaceKit.instLine : FaceKit.instLineSoft
                                            fill: FaceKit.instWash
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            anchors.centerIn: parent
                                            visible: !thumbImg.visible
                                            text: win.glyphFor(rowItem.modelData)
                                            color: win.ice
                                            font.family: Theme.fIcon
                                            font.pixelSize: Theme.tCaption
                                        }
                                        Image {
                                            id: thumbImg
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            visible: rowItem.thumbSrc.length > 0 && status === Image.Ready
                                            source: rowItem.thumbSrc.length ? "file://" + rowItem.thumbSrc : ""
                                            sourceSize.width: 56
                                            sourceSize.height: 56
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            smooth: true
                                        }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: rowItem.modelData.name
                                        color: rowItem.modelData.hidden ? FaceKit.instMuted : Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        visible: (win.inTrash || win.searchMode)
                                                 && (rowItem.modelData.orig || rowItem.modelData.where || "").length > 0
                                        Layout.maximumWidth: 260
                                        text: win.searchMode ? (rowItem.modelData.where || "") : (rowItem.modelData.orig || "")
                                        color: FaceKit.instDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideMiddle
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: rowItem.modelData.sizeText
                                        color: FaceKit.instDim
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.preferredWidth: 140
                                        horizontalAlignment: Text.AlignRight
                                        text: rowItem.modelData.mtimeText
                                        color: FaceKit.instDim
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                    }
                                }
                                HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }

                                // The thing that is dragged OUT to other apps and
                                // folders. Invisible; the MouseArea moves it.
                                Item {
                                    id: dragProxy
                                    width: 1; height: 1
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                                    Drag.proposedAction: Qt.MoveAction
                                    Drag.active: rowMouse.drag.active
                                    Drag.imageSource: Quickshell.iconPath(rowItem.modelData.dir ? "folder" : "text-x-generic", true)
                                    Drag.mimeData: ({
                                        "text/uri-list": (rowItem.chosen && !win.pickMode
                                                          ? win.selPaths : [rowItem.modelData.path])
                                                         .map(win.fileUri).join("\r\n") + "\r\n"
                                    })
                                    Drag.onDragStarted: win.ownDrag = true
                                    Drag.onDragFinished: function (dropAction) {
                                        win.ownDrag = false;
                                        dragProxy.x = 0;
                                        dragProxy.y = 0;
                                        if (dropAction !== Qt.IgnoreAction)
                                            refreshLater.restart();
                                    }
                                }
                                Timer { id: refreshLater; interval: 700; onTriggered: win.refresh() }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    drag.target: win.inTrash ? null : dragProxy
                                    drag.threshold: 10
                                    onPressed: function (mouse) {
                                        body.forceActiveFocus();
                                        if (win.pickMode) return;
                                        // Pressing an unselected row selects it, so a
                                        // drag carries what is under the pointer.
                                        if (!rowItem.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                            win.selectOnly(rowItem.modelData.path, rowItem.index);
                                    }
                                    onClicked: function (mouse) {
                                        if (mouse.button === Qt.RightButton) {
                                            if (win.pickMode) return;
                                            if (!rowItem.chosen)
                                                win.selectOnly(rowItem.modelData.path, rowItem.index);
                                            win.openFileContext(rowItem, rowItem.modelData.path,
                                                                rowItem.modelData.dir,
                                                                Qt.point(mouse.x, mouse.y),
                                                                win.selPaths.length > 1
                                                                    ? qsTr("%1 items").arg(win.selPaths.length)
                                                                    : rowItem.modelData.name);
                                            return;
                                        }
                                        if (win.pickMode) {
                                            win.openEntry(rowItem.modelData);
                                            return;
                                        }
                                        win.clickRow(rowItem.index, rowItem.modelData, mouse.modifiers);
                                    }
                                    onDoubleClicked: function (mouse) {
                                        if (mouse.button !== Qt.LeftButton || win.pickMode) return;
                                        win.openEntry(rowItem.modelData);
                                    }
                                }
                                DropArea {
                                    id: rowDrop
                                    anchors.fill: parent
                                    enabled: rowItem.modelData.dir && !win.inTrash
                                    onEntered: function (drag) {
                                        if (!drag.hasUrls || (win.ownDrag && rowItem.chosen))
                                            drag.accepted = false;
                                    }
                                    onDropped: function (drop) { win.dropUrls(drop, rowItem.modelData.path); }
                                }
                            }
                        }
                    }
                }
                // Drop on the list background = into the folder being shown.
                DropArea {
                    anchors.fill: parent
                    z: -1
                    enabled: !win.inTrash && win.currentPath.length > 0
                    onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                    onDropped: function (drop) {
                        if (win.ownDrag) return;      // already here
                        win.dropUrls(drop, win.currentPath);
                    }
                }
                // ── grid view (thumbnails) ───────────────────────────
                GridView {
                    id: grid
                    anchors.fill: parent
                    visible: win.gridMode
                    clip: true
                    interactive: false          // a drag on a cell is a FILE drag
                    boundsBehavior: Flickable.StopAtBounds
                    readonly property int cols: Math.max(1, Math.floor(width / 132))
                    cellWidth: Math.floor(width / cols)
                    cellHeight: 128
                    model: win.gridMode ? win.shown : []

                    WheelHandler {
                        target: null
                        onWheel: function (ev) {
                            var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                            var maxY = Math.max(0, grid.contentHeight - grid.height);
                            grid.contentY = Math.max(0, Math.min(maxY, grid.contentY - dy));
                        }
                    }
                    // Empty space: click clears the selection, right-click is the folder menu.
                    MouseArea {
                        z: -1
                        width: grid.width
                        height: Math.max(grid.height, grid.contentHeight)
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPressed: function (mouse) {
                            body.forceActiveFocus();
                            if (!(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                win.sel = ({});
                            if (mouse.button === Qt.RightButton)
                                win.openMenuAt(this, Qt.point(mouse.x, mouse.y), win.viewEntries(), win.crumb);
                        }
                    }

                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        width: grid.cellWidth
                        height: grid.cellHeight
                        readonly property bool chosen: win.pickMode ? win.isPicked(modelData.path)
                                                                    : win.isSel(modelData.path)
                        readonly property string thumbSrc: win.thumbs[modelData.path] || modelData.thumb || ""
                        opacity: win.isCut(modelData.path) ? 0.5 : 1
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 3
                            radius: Theme.r1
                            color: cell.chosen || cellDrop.containsDrag
                                   ? Theme.soften(win.ice, 0.22)
                                   : (cellHov.hovered ? Theme.elevated : "transparent")
                            border.width: 1
                            border.color: Theme.soften(win.iceHair,
                                cell.chosen || cellDrop.containsDrag ? 1.0
                                : (cellHov.hovered ? 0.55 : 0.22))
                        }
                        Column {
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 72; height: 72
                                radius: cell.thumbSrc.length ? 8 : 36
                                color: Theme.elevated
                                border.width: 1
                                border.color: Theme.soften(win.ice, 0.70)
                                Text {
                                    renderType: Theme.textCrisp
                                    anchors.centerIn: parent
                                    visible: !cellThumb.visible
                                    text: win.glyphFor(cell.modelData)
                                    color: win.ice
                                    font.family: Theme.fIcon
                                    font.pixelSize: Theme.tHead
                                }
                                Image {
                                    id: cellThumb
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    visible: cell.thumbSrc.length > 0 && status === Image.Ready
                                    source: cell.thumbSrc.length ? "file://" + cell.thumbSrc : ""
                                    sourceSize.width: 144
                                    sourceSize.height: 144
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                width: parent.width
                                text: cell.modelData.name
                                color: cell.modelData.hidden ? FaceKit.instMuted : Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }

                        Item {
                            id: cellDrag
                            width: 1; height: 1
                            Drag.dragType: Drag.Automatic
                            Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
                            Drag.proposedAction: Qt.MoveAction
                            Drag.active: cellMouse.drag.active
                            Drag.imageSource: Quickshell.iconPath(cell.modelData.dir ? "folder" : "text-x-generic", true)
                            Drag.mimeData: ({
                                "text/uri-list": (cell.chosen && !win.pickMode
                                                  ? win.selPaths : [cell.modelData.path])
                                                 .map(win.fileUri).join("\r\n") + "\r\n"
                            })
                            Drag.onDragStarted: win.ownDrag = true
                            Drag.onDragFinished: function (dropAction) {
                                win.ownDrag = false;
                                cellDrag.x = 0;
                                cellDrag.y = 0;
                                if (dropAction !== Qt.IgnoreAction)
                                    cellRefreshLater.restart();
                            }
                        }
                        Timer { id: cellRefreshLater; interval: 700; onTriggered: win.refresh() }

                        MouseArea {
                            id: cellMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            drag.target: win.inTrash ? null : cellDrag
                            drag.threshold: 10
                            onPressed: function (mouse) {
                                body.forceActiveFocus();
                                if (win.pickMode) return;
                                if (!cell.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                    win.selectOnly(cell.modelData.path, cell.index);
                            }
                            onClicked: function (mouse) {
                                if (mouse.button === Qt.RightButton) {
                                    if (win.pickMode) return;
                                    if (!cell.chosen)
                                        win.selectOnly(cell.modelData.path, cell.index);
                                    win.openFileContext(cell, cell.modelData.path,
                                                        cell.modelData.dir,
                                                        Qt.point(mouse.x, mouse.y),
                                                        win.selPaths.length > 1
                                                            ? qsTr("%1 items").arg(win.selPaths.length)
                                                            : cell.modelData.name);
                                    return;
                                }
                                if (win.pickMode) {
                                    win.openEntry(cell.modelData);
                                    return;
                                }
                                win.clickRow(cell.index, cell.modelData, mouse.modifiers);
                            }
                            onDoubleClicked: function (mouse) {
                                if (mouse.button !== Qt.LeftButton || win.pickMode) return;
                                win.openEntry(cell.modelData);
                            }
                        }
                        DropArea {
                            id: cellDrop
                            anchors.fill: parent
                            enabled: cell.modelData.dir && !win.inTrash
                            onEntered: function (drag) {
                                if (!drag.hasUrls || (win.ownDrag && cell.chosen))
                                    drag.accepted = false;
                            }
                            onDropped: function (drop) { win.dropUrls(drop, cell.modelData.path); }
                        }
                    }
                }
                SetEmpty {
                    anchors.fill: parent
                    visible: !win.listing && win.shown.length === 0
                             && (!win.searchMode || win.searching || win.searchNote.length > 0)
                    icon: win.searchMode ? "search" : (win.inTrash ? "trash" : "folder")
                    title: win.searchMode ? (win.searching ? qsTr("Searching…") : qsTr("No results"))
                        : win.filter.length ? qsTr("Nothing matches")
                                            : (win.inTrash ? qsTr("The Trash is empty") : qsTr("This folder is empty"))
                    text: win.filter.length && !win.searchMode ? qsTr("Clear the filter to see everything here.") : ""
                }
            }

            // Transfer progress — only for copies that take a moment.
            Rectangle {
                visible: win.xferShow
                Layout.fillWidth: true
                Layout.preferredHeight: 3
                radius: 1.5
                color: Theme.soften(win.iceHair, 0.35)
                Rectangle {
                    width: parent.width * Math.max(0.02, Math.min(1, win.xferProgress))
                    height: parent.height
                    radius: parent.radius
                    color: win.ice
                    Behavior on width { NumberAnimation { duration: 140 } }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: {
                        if (win.searchMode) {
                            var t = win.searching ? qsTr("Searching… %1 found").arg(win.entries.length)
                                                  : (win.searchNote.length ? win.searchNote
                                                     : qsTr("Type at least two letters, then Enter"));
                            if (win.notice.length) t += "  ·  " + win.notice;
                            return t;
                        }
                        var s = qsTr("%1 folders, %2 files").arg(win.folderCount).arg(win.fileCount);
                        if (win.selPaths.length && !win.pickMode)
                            s += "  ·  " + qsTr("%1 selected").arg(win.selPaths.length);
                        if (win.freeText.length) s += "  ·  " + win.freeText;
                        if (!win.showHidden && win.hiddenCount > 0)
                            s += "  ·  " + qsTr("%1 hidden").arg(win.hiddenCount);
                        if (win.xferShow)
                            s += "  ·  " + (win.xferOp === "move" ? qsTr("Moving") : qsTr("Copying"))
                                 + " " + win.xferIndex + "/" + win.xferCount
                                 + "  " + Math.round(win.xferProgress * 100) + "%";
                        else if (win.notice.length)
                            s += "  ·  " + win.notice;
                        return s;
                    }
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                PillBtn {
                    visible: win.inTrash && win.selPaths.length > 0
                    implicitHeight: 28
                    label: qsTr("Restore")
                    onTapped: win.restoreSelected()
                }
                PillBtn {
                    visible: win.inTrash
                    implicitHeight: 28
                    label: qsTr("Empty Trash")
                    active: win.entries.length > 0
                    onTapped: win.askEmptyTrash()
                }
            }
            RowLayout {
                visible: win.pickMode
                Layout.fillWidth: true
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.picked.length
                          ? qsTr("%1 selected — Attach sends them to the app that asked.").arg(win.picked.length)
                          : qsTr("Click files to select, then Attach. Folders still open as usual.")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                }
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: 92
                    radius: Theme.r1
                    color: Theme.elevated
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, 0.85)
                    Text { renderType: Theme.textCrisp; anchors.centerIn: parent; text: qsTr("Cancel"); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                    TapHandler { onTapped: win.finishPick(false) }
                }
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: 120
                    radius: Theme.r1
                    color: win.ice
                    opacity: win.picked.length ? 1 : 0.4
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: qsTr("Attach")
                        color: Theme.void_
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Theme.wStrong
                    }
                    TapHandler { enabled: win.picked.length > 0; onTapped: win.finishPick(true) }
                }
            }
        }
    }

    // ── QUICK LOOK (Space): image, text, first page of a PDF ────────────
    Item {
        id: previewLayer
        anchors.fill: parent
        visible: win.previewPath.length > 0
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.55)
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: win.closePreview()
            onWheel: function (w) { w.accepted = true; }
        }
        Rectangle {
            id: pcard
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, 820)
            height: Math.min(parent.height - 40, 620)
            radius: 0
            color: "transparent"
            SetEtch {
                anchors.fill: parent
                cut: Theme.instChamfer
                fill: Theme.elevated
                edge: FaceKit.instLine
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // eat clicks

            readonly property string kind: win.previewData.kind || ""
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s6
                spacing: Theme.s4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.previewData.name || win.baseName(win.previewPath)
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        elide: Text.ElideMiddle
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!win.previewData.name
                        text: (win.previewData.sizeText || "") + "  ·  " + (win.previewData.mtimeText || "")
                        color: FaceKit.instDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    Image {
                        anchors.fill: parent
                        visible: (pcard.kind === "image" || pcard.kind === "pdf") && status === Image.Ready
                        source: (pcard.kind === "image" || pcard.kind === "pdf") && win.previewData.src
                                ? "file://" + win.previewData.src : ""
                        sourceSize.width: 1400
                        sourceSize.height: 1400
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                    }
                    Flickable {
                        id: textFlick
                        anchors.fill: parent
                        visible: pcard.kind === "text"
                        contentWidth: width
                        contentHeight: previewText.height
                        boundsBehavior: Flickable.StopAtBounds
                        WheelHandler {
                            target: null
                            onWheel: function (ev) {
                                var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                                textFlick.contentY = Math.max(0, Math.min(
                                    Math.max(0, textFlick.contentHeight - textFlick.height),
                                    textFlick.contentY - dy));
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            id: previewText
                            width: textFlick.width
                            text: win.previewData.text || ""
                            color: Theme.text
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WrapAnywhere
                            textFormat: Text.PlainText
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        width: parent.width - 40
                        visible: pcard.kind === "none" || pcard.kind === "dir"
                                 || !win.previewData.kind
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: !win.previewData.kind ? qsTr("Loading…")
                              : (win.previewData.note || qsTr("No preview for this kind of file"))
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: (win.previewData.note && (pcard.kind === "text" || pcard.kind === "pdf")
                           ? win.previewData.note + "  ·  " : "")
                          + qsTr("Space or Esc to close  ·  arrow keys for the next file")
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ── THE SHEET: name prompt, confirm, properties, open with ──────────
    Item {
        id: sheetLayer
        anchors.fill: parent
        visible: win.sheet.length > 0
        onVisibleChanged: if (visible && win.sheet === "prompt") {
            promptInput.text = win.sheetSeed;
            promptInput.forceActiveFocus();
            var dot = win.sheetAction === "mkdir" ? -1 : win.sheetSeed.lastIndexOf(".");
            promptInput.select(0, dot > 0 ? dot : win.sheetSeed.length);
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.void_, 0.55)
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onClicked: win.closeSheet()
            onWheel: function (w) { w.accepted = true; }
        }
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - 40, win.sheet === "props" ? 520 : 440)
            height: sheetCol.implicitHeight + 2 * Theme.s7
            radius: 0
            color: "transparent"
            SetEtch {
                anchors.fill: parent
                cut: Theme.instChamfer
                fill: Theme.elevated
                edge: FaceKit.instLine
            }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // eat clicks

            ColumnLayout {
                id: sheetCol
                anchors.fill: parent
                anchors.margins: Theme.s7
                spacing: Theme.s5

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.sheetTitle
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                // prompt
                Rectangle {
                    visible: win.sheet === "prompt"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.62)
                    border.width: 1
                    border.color: Theme.soften(win.iceHair, promptInput.activeFocus ? 0.85 : 0.45)
                    TextInput {
                        renderType: Theme.textCrisp
                        id: promptInput
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        selectionColor: Theme.soften(win.ice, 0.45)
                        selectedTextColor: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        clip: true
                        selectByMouse: true
                        Keys.onReturnPressed: win.submitPrompt(promptInput.text)
                        Keys.onEnterPressed: win.submitPrompt(promptInput.text)
                        Keys.onEscapePressed: win.closeSheet()
                    }
                }

                // confirm (Empty Trash)
                Text {
                    renderType: Theme.textCrisp
                    visible: win.sheet === "confirm"
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: {
                        var n = win.sheetData.count;
                        var what = n === 1 ? qsTr("The 1 item in the Trash")
                                 : (n > 1 ? qsTr("All %1 items in the Trash").arg(n) : qsTr("Everything in the Trash"));
                        return what + qsTr(" will be deleted for good. This cannot be undone.");
                    }
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                }

                // properties
                Column {
                    visible: win.sheet === "props"
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Repeater {
                        model: {
                            var d = win.sheetData || {};
                            if (d.loading) return [[qsTr("Name"), d.name || ""], [qsTr("Size"), qsTr("Measuring…")]];
                            if (d.ok === false) return [[qsTr("Error"), d.error || ""]];
                            var rows = [[qsTr("Name"), d.name || ""], [qsTr("Type"), d.mime || ""],
                                        [qsTr("Size"), (d.sizeText || "") + (d.dir ? "  ·  " + qsTr("%1 items").arg(d.items || 0) : "")],
                                        [qsTr("Location"), String(d.path || "").replace(/\/[^\/]*$/, "") || "/"]];
                            if (d.link) rows.push([qsTr("Link to"), d.link]);
                            rows.push([qsTr("Modified"), d.modified || ""]);
                            rows.push([qsTr("Accessed"), d.accessed || ""]);
                            rows.push([qsTr("Changed"), d.changed || ""]);
                            rows.push([qsTr("Permissions"), (d.mode || "") + "  (" + (d.octal || "") + ")"]);
                            rows.push([qsTr("Owner"), (d.owner || "") + " : " + (d.group || "")]);
                            return rows;
                        }
                        delegate: Row {
                            required property var modelData
                            spacing: Theme.s6
                            Text {
                                renderType: Theme.textCrisp
                                width: 96
                                text: parent.modelData[0]
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                font.letterSpacing: Theme.trackMicro
                                topPadding: 2
                            }
                            Text {
                                renderType: Theme.textCrisp
                                width: card.width - 2 * Theme.s7 - 96 - Theme.s6
                                text: parent.modelData[1]
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                        }
                    }
                }

                // open with
                Column {
                    visible: win.sheet === "apps"
                    Layout.fillWidth: true
                    spacing: win.rowGap
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!win.sheetData.loading || (win.sheetData.apps || []).length === 0
                        text: win.sheetData.loading ? qsTr("Looking for apps…")
                                                    : qsTr("No app is registered for %1").arg(win.sheetData.mime || qsTr("this file"))
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }
                    Repeater {
                        model: win.sheetData.apps || []
                        delegate: Item {
                            id: appRow
                            required property var modelData
                            width: sheetCol.width
                            height: 40
                            SetEtch {
                                anchors.fill: parent
                                cut: Theme.instChamferSm
                                edge: FaceKit.instLineSoft
                                fill: FaceKit.a(Theme.void_, 0.34)
                            }
                            Image {
                                id: appIcon
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.s4
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22; height: 22
                                sourceSize.width: 44
                                sourceSize.height: 44
                                source: Quickshell.iconPath(String(appRow.modelData.id).replace(/\.desktop$/, ""), "application-x-executable")
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.left: appIcon.right
                                anchors.leftMargin: Theme.s4
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s4
                                anchors.verticalCenter: parent.verticalCenter
                                text: appRow.modelData.name + (appRow.modelData["default"] ? "  ·  " + qsTr("default") : "")
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                elide: Text.ElideRight
                            }
                            HoverHandler { id: appHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.launchWith(appRow.modelData.id) }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Item { Layout.fillWidth: true }
                    PillBtn {
                        label: win.sheet === "props" || win.sheet === "apps" ? qsTr("Close") : qsTr("Cancel")
                        onTapped: win.closeSheet()
                    }
                    PillBtn {
                        visible: win.sheet === "prompt"
                        primary: true
                        Layout.preferredWidth: 120
                        label: win.sheetAction === "rename" ? qsTr("Rename") : qsTr("Create")
                        onTapped: win.submitPrompt(promptInput.text)
                    }
                    PillBtn {
                        visible: win.sheet === "confirm"
                        danger: true
                        label: qsTr("Empty Trash")
                        onTapped: { win.closeSheet(); win.emptyTrash(); }
                    }
                }
            }
        }
    }
    }
}
