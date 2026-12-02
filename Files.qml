pragma ComponentBehavior: Bound
// Nyxus Suxyn — FILES. A full file manager in the app kit.
//
// ══ 2026-11-30 · app-files-1130 · THE FULL FILE MANAGER ══════════════════
// Owner rule "nothing minimal": Files now does what Nautilus / Finder / Explorer / Dolphin do.
//   · TABS (Ctrl+T / Ctrl+W / Ctrl+Tab / Ctrl+Shift+T reopen, middle-click a folder, drop on a tab)
//     and SPLIT VIEW (F3): every tab holds one or two panes (Dolphin's model); Tab switches pane;
//     drag between panes, "Copy / Move to other pane".
//   · Three views per pane: LIST (details, sortable column header), GRID (thumbnails, zoom),
//     COLUMNS (Miller columns with a preview column). Ctrl+1/2/3, Ctrl+= / Ctrl+- / Ctrl+wheel.
//   · BREADCRUMBS you can click, drop on and right-click; Ctrl+L / a click on empty crumb space edits
//     the path, with Tab completion.
//   · PREVIEW PANE (Alt+P): picture / PDF page / text / video frame, dimensions, duration, archive
//     contents, size, permissions, open / open with / properties; a selection's total; a folder's disk.
//   · RECENT and STARRED views; Star / Unstar; folder item counts; drive usage meters in the rail.
//   · UNDO AND REDO for everything that changes files (trash, restore, copy, move, rename, batch
//     rename, new folder / file / link / archive, extract to folder, permissions, replace).
//   · Copy / move run in a QUEUE with a progress card (name, bytes, speed, time left, Cancel).
//     A clash asks Replace (old one to the Trash) / Skip / Keep both, showing both sides' size and
//     date. A move to another drive is copied, verified byte for byte and only then removed.
//   · BATCH RENAME (find & replace, numbering, case), permissions editor, checksums, multi-select
//     properties, New from template, Duplicate, Make link, Compress… (zip / tar.gz / tar.xz /
//     tar.zst / 7z), Extract here / to folder / Open in Archive (through the Archive app's helper),
//     Set as wallpaper, search with type / date / contents filters, Menu key, PgUp/PgDn, mouse
//     back / forward buttons, invert selection, type-ahead, rubber band, spring-loaded folders.
// Data rules: Delete = Trash (freedesktop); delete for good only after a confirm; nothing ever
// overwrites silently; every operation is in files-io.py, which the lane's 57 safety tests cover.
// The look: app kit (AppRail rows, AppBar, AppSeg, AppCap, AppDiv, AppGhost) and Theme tokens only
// (ice); the older FaceKit instrument palette is gone from this file.
// Earlier history (2026-11-19 real file manager, 11-21 search/undo/quick look, 11-27 right-click
// complete) is kept in git; everything it added is still here.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Files")
    iconName: "nyxus-files"
    subtitleText: win.pickMode ? win.pickHeadline : (win.ap ? win.ap.crumb : "")
    open: Bus.filesOpen
    onDismissed: {
        if (win.pickMode) {                        // a dialog: Cancel, and his own window comes back as it was
            win.finishPick(false);
            return;
        }
        Bus.filesOpen = false;
    }
    implicitWidth: 1180
    implicitHeight: 760
    minimumSize: Qt.size(900, 560)

    // ── sidebar data ─────────────────────────────────────────────────
    property var places: []
    property var devices: []
    property var bookmarks: []
    property var network: []
    property var computer: ({})
    property int trashCount: 0
    property int recentCount: 0
    property int starredCount: 0
    property var templates: []
    property var formats: ["zip", "tar.gz"]

    // ── preferences (remembered in ~/.config/nyxus/files-prefs.json) ─
    property string prefView: "list"            // list | grid | columns  (new panes start in this)
    property string prefSort: "name"
    property bool prefDesc: false
    property bool showHidden: false
    property int prefZoom: 1                    // 0..3
    property bool previewPane: false
    property bool foldersFirst: true

    // ── tabs and panes ───────────────────────────────────────────────
    // tabs: [{ left: Pane, right: Pane | null, focus: 0 | 1 }]. P = the pane keys and the toolbar act on.
    property var tabs: []
    property int tabIndex: 0
    property var ap: null
    property var visPanes: []
    property var closedTabs: []                 // paths, newest last (Ctrl+Shift+T)
    property int paneSerial: 0
    readonly property var at: (win.tabIndex >= 0 && win.tabIndex < win.tabs.length) ? win.tabs[win.tabIndex] : null
    readonly property bool split: !!(win.at && win.at.right)
    readonly property var otherPane: !win.at || !win.at.right ? null : (win.ap === win.at.left ? win.at.right : win.at.left)

    // ── pick mode (other apps ask Files for a file) ──────────────────
    property bool pickMode: false
    property bool pickMultiple: true
    property string pickOut: ""
    property var picked: []
    // ── the system file picker (2026-12-01) ──────────────────────────────
    // Another app's Open / Save dialog is this window (xdg-desktop-portal -> nyxus-portal-filechooser ->
    // `files pickx`). It used to do Open only, so Save dialogs fell to the plain GTK chooser — a different
    // file manager with a different look (owner 2026-12-01). kind: open | save | folder.
    property string pickKind: "open"
    property string pickTitle: ""
    property string pickAccept: ""
    property string pickName: ""              // save: the name in the box
    property string pickNameSeed: ""          // save: the name the asking app suggested
    property var pickFilters: []              // [{ name, globs: ["*.png", …] }] — [] or globs [] = everything
    property int pickFilterAt: 0
    property string pickClashSeen: ""         // save: a full path the helper found already there (hidden, or not listed yet)
    property string pickLastDir: ""           // where the last dialog was answered (this session)
    property real pickNavAt: 0
    property var pickTab: null                // the dialog's own tab; his tabs are left exactly as they were
    property int pickBackTab: -1
    property bool pickWasOpen: false
    // A file-type filter is a list of shell globs (`*.png`, `*.[jJ][pP][gG]`, `report-??.txt`); case is ignored,
    // as in every other file dialog. `*` alone (or `*.*`) means everything.
    function globRx(glob) {
        var g = String(glob), out = "^";
        for (var i = 0; i < g.length; i++) {
            var c = g.charAt(i);
            if (c === "*") out += ".*";
            else if (c === "?") out += ".";
            else if (c === "[") {
                var j = g.indexOf("]", i + 2);
                if (j < 0) { out += "\\["; continue; }
                var body = g.substring(i + 1, j).replace(/\\/g, "\\\\");
                if (body.charAt(0) === "!") body = "^" + body.substring(1);
                out += "[" + body + "]";
                i = j;
            } else out += c.replace(/[.+^${}()|\]\\\/]/g, "\\$&");
        }
        try { return new RegExp(out + "$", "i"); } catch (e) { return null; }
    }
    readonly property var pickRx: {
        var f = win.pickFilters[win.pickFilterAt], out = [];
        if (!win.pickMode || !f || !f.globs)
            return out;
        for (var i = 0; i < f.globs.length; i++) {
            var g = String(f.globs[i]);
            if (g === "*" || g === "*.*" || !g.length)
                return [];
            var rx = win.globRx(g);
            if (rx) out.push(rx);
        }
        return out;
    }
    function pickMatches(name) {
        var rx = win.pickRx;
        if (!rx.length)
            return true;
        for (var i = 0; i < rx.length; i++)
            if (rx[i].test(name))
                return true;
        return false;
    }
    // the folder the dialog is looking at, "" while it shows Recent / Starred / Trash / a search (not places to save into)
    readonly property string pickDir: (win.pickMode && win.ap && !win.ap.virtualView && win.ap.currentPath.length
                                       && win.ap.currentPath.indexOf(":///") < 0) ? win.ap.currentPath : ""
    function pickJoin(dir, name) { return (dir === "/" ? "" : dir) + "/" + name; }
    // save: the name in the box is already a file in this folder — said BEFORE the button is pressed, and the
    // button then asks once more (the kit's own two-press confirm). Nothing is ever replaced silently.
    readonly property bool pickClash: {
        if (!win.pickMode || win.pickKind !== "save" || !win.pickDir.length)
            return false;
        var nm = win.pickName.trim();
        if (!nm.length || nm.indexOf("/") >= 0)
            return false;
        var full = win.pickJoin(win.pickDir, nm);
        if (win.pickClashSeen === full)
            return true;
        var e = win.ap.entryOf(full);
        return !!e && !e.dir;
    }
    readonly property bool pickReady: {
        if (!win.pickMode)
            return false;
        if (win.pickKind === "save")
            return win.pickName.trim().length > 0 && win.pickDir.length > 0;
        if (win.pickKind === "folder")
            return win.pickDir.length > 0;
        return win.pickList.length > 0;
    }
    readonly property string pickHeadline: win.pickTitle.length ? win.pickTitle
        : (win.pickKind === "save" ? qsTr("Save a file") : (win.pickKind === "folder" ? qsTr("Choose a folder")
           : (win.pickMultiple ? qsTr("Open files") : qsTr("Open a file"))))
    readonly property string pickButton: win.pickClash ? qsTr("Replace")
        : win.pickAccept.length ? win.pickAccept.replace(/_(.)/g, "$1")
        : (win.pickKind === "save" ? qsTr("Save") : (win.pickKind === "folder" ? qsTr("Choose this folder") : qsTr("Open")))
    // what the dialog says under the list
    readonly property string pickHint: {
        var where = win.pickDir.length ? win.tildify(win.pickDir) : "";
        if (win.pickKind === "save") {
            if (!where.length)
                return qsTr("Open a folder to save into — this view is not one.");
            if (win.pickClash)
                return qsTr("“%1” is already in %2. Saving replaces it.").arg(win.pickName.trim()).arg(where);
            return win.pickName.trim().length ? qsTr("Saves “%1” into %2").arg(win.pickName.trim()).arg(where)
                                              : qsTr("Type a name. It is saved into %1").arg(where);
        }
        if (win.pickKind === "folder")
            return where.length ? qsTr("Open the folder you want, then choose it. Now: %1").arg(where)
                                : qsTr("Open a folder — this view is not one.");
        if (win.pickList.length)
            return win.pickList.length === 1 ? qsTr("Selected: %1").arg(win.baseName(win.pickList[0]))
                                             : qsTr("%1 files selected").arg(win.pickList.length);
        return win.pickMultiple ? qsTr("Click files to select them (click again to drop one). Double-click opens one straight away.")
                                : qsTr("Click a file to select it, or double-click to open it straight away.");
    }
    onPickNameChanged: win.pickClashSeen = ""
    // another file type: a file that is no longer listed is no longer part of the answer
    // (one event later: the filter's patterns are rebuilt from the same change)
    onPickFilterAtChanged: Qt.callLater(win.pickPrune)
    function pickPrune() {
        if (win.pickMode && win.pickKind === "open" && win.picked.length)
            win.picked = win.picked.filter(function (p) { return win.pickMatches(win.baseName(p)); });
    }

    // ── clipboard / notices / thumbnails / drag ──────────────────────
    property var clipPaths: []
    property string clipOp: ""                  // "copy" | "cut" (ours)
    property bool clipHas: false
    property string notice: ""
    property bool noticeUndo: false             // the last notice was an undoable change: show Undo
    property string undoLabel: ""
    property string redoLabel: ""
    property var thumbs: ({})                   // path -> cached png
    property var thumbTried: ({})
    property bool ownDrag: false
    property var dragPane: null
    property string dragFrom: ""            // the folder an own drag started in

    // ── transfers (one runs, the rest queue) ─────────────────────────
    property bool xferActive: false
    property bool xferShow: false
    property real xferProgress: 0
    property real xferBytes: 0
    property real xferTotal: 0
    property string xferName: ""
    property string xferPhase: "copy"
    property int xferIndex: 0
    property int xferCount: 0
    property string xferOp: ""
    property bool xferCancelling: false
    property real xferT0: 0
    property real xferSpeed: 0                  // bytes / s, smoothed
    property var xferQueue: []                  // [{op, dest, paths}]
    property var xferPolicy: ({})
    property var xferPending: null              // { op, dest, paths, clashes, i }

    // ── quick look (Space) and the preview pane ──────────────────────
    property string previewPath: ""
    property var previewData: ({})
    property string infoKey: ""
    property var infoData: ({})

    // ── the sheet (one dialog at a time) ─────────────────────────────
    property string sheet: ""                   // prompt | confirm | props | apps | clash | compress | batch | xclash
    property string sheetAction: ""
    property string sheetTitle: ""
    property string sheetTarget: ""
    property string sheetSeed: ""
    property var sheetData: ({})

    readonly property string homePath: Quickshell.env("HOME") || "/"
    readonly property var stepsRow: [30, 36, 44, 56]
    readonly property var stepsCell: [104, 128, 160, 200]
    readonly property bool inTrash: !!(win.ap && win.ap.inTrash)

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/files-io.py"; }
    function actCmd(action, arg) { return ["nyxus-context-menu.sh", "act", action, arg]; }

    // ── small helpers ────────────────────────────────────────────────
    function isArchivePath(path) {
        var s = String(path || "").toLowerCase();
        var suffixes = [".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz",
                        ".tar.zst", ".tzst", ".7z", ".rar", ".gz", ".bz2", ".xz", ".zst"];
        for (var i = 0; i < suffixes.length; i++)
            if (s.length >= suffixes[i].length && s.substring(s.length - suffixes[i].length) === suffixes[i])
                return true;
        return false;
    }
    function fileUri(p) { return "file://" + String(p).split("/").map(encodeURIComponent).join("/"); }
    function uriPath(u) {
        var s = String(u);
        if (s.indexOf("file://") !== 0) return "";
        return decodeURIComponent(s.substring(7).replace(/^[^\/]*\//, "/"));
    }
    function baseName(p) { var s = String(p); return s.substring(s.lastIndexOf("/") + 1); }
    function parentOf(p) { var s = String(p), i = s.lastIndexOf("/"); return i <= 0 ? "/" : s.substring(0, i); }
    function tildify(p) {
        var s = String(p || "");
        return s.indexOf(win.homePath) === 0 ? "~" + s.substring(win.homePath.length) : s;
    }
    function glyphName(ent) {
        if (!ent) return "file";
        if (ent.dir) return "folder";
        switch (ent.kind) {
        case "image": return "img";
        case "video": return "film";
        case "audio": return "music";
        case "archive": return "box";
        case "pdf": return "doc";
        case "code": return "code";
        case "text": return "note";
        case "doc": return "doc";
        default: return "file";
        }
    }
    function kindText(ent) {
        if (!ent) return "";
        if (ent.dir) return ent.link ? qsTr("Folder link") : qsTr("Folder");
        var ext = String(ent.type || "").toUpperCase();
        var names = { "image": qsTr("image"), "video": qsTr("video"), "audio": qsTr("audio"),
                      "archive": qsTr("archive"), "code": qsTr("source"), "text": qsTr("text"),
                      "doc": qsTr("document") };
        if (ent.kind === "pdf") return qsTr("PDF document");
        var k = names[ent.kind];
        if (k) return ext.length ? ext + " " + k : k.charAt(0).toUpperCase() + k.substring(1);
        return ext.length ? ext + " " + qsTr("file") : qsTr("File");
    }
    function fmtBytes(n) {
        n = Number(n || 0);
        if (n < 1024) return Math.round(n) + " B";
        var u = ["KiB", "MiB", "GiB", "TiB"], v = n / 1024, i = 0;
        while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
        return (v >= 10 ? Math.round(v) : Math.round(v * 10) / 10) + " " + u[i];
    }
    function fmtSecs(s) {
        s = Math.max(0, Math.round(s));
        if (s < 60) return qsTr("%1 s").arg(s);
        if (s < 3600) return qsTr("%1 min").arg(Math.ceil(s / 60));
        return qsTr("%1 h %2 min").arg(Math.floor(s / 3600)).arg(Math.round((s % 3600) / 60));
    }
    // "photo 2" before "photo 10": compare runs of digits as numbers.
    function natCmp(a, b) {
        a = String(a).toLowerCase(); b = String(b).toLowerCase();
        var re = /(\d+|\D+)/g;
        var ax = a.match(re) || [], bx = b.match(re) || [];
        for (var i = 0; i < Math.min(ax.length, bx.length); i++) {
            var x = ax[i], y = bx[i];
            if (x === y) continue;
            var nx = /^\d/.test(x), ny = /^\d/.test(y);
            if (nx && ny) { var d = Number(x) - Number(y); if (d !== 0) return d; return x.length - y.length; }
            return x < y ? -1 : 1;
        }
        return ax.length - bx.length;
    }
    function say(msg, undoable) {
        win.notice = String(msg || "");
        win.noticeUndo = undoable === true;
        noticeTimer.interval = undoable === true ? 8000 : 4500;
        noticeTimer.restart();
        if (undoable === true) win.loadUndoLabels();
    }
    function entOf(path) {
        var lists = [];
        if (win.ap) lists.push(win.ap.entries);
        if (win.otherPane) lists.push(win.otherPane.entries);
        for (var l = 0; l < lists.length; l++)
            for (var i = 0; i < lists[l].length; i++)
                if (lists[l][i].path === path) return lists[l][i];
        return null;
    }
    function allKind(paths, kind) {
        if (!paths.length) return false;
        for (var i = 0; i < paths.length; i++) {
            var e = win.entOf(paths[i]);
            if (!e || e.kind !== kind || e.dir) return false;
        }
        return true;
    }
    function allArchives(paths) {
        if (!paths.length) return false;
        for (var i = 0; i < paths.length; i++) {
            var e = win.entOf(paths[i]);
            if ((e && e.dir) || !win.isArchivePath(paths[i])) return false;
        }
        return true;
    }
    function anyDir(paths) {
        for (var i = 0; i < paths.length; i++) { var e = win.entOf(paths[i]); if (e && e.dir) return true; }
        return false;
    }
    function allStarred(paths) {
        if (!paths.length) return false;
        for (var i = 0; i < paths.length; i++) { var e = win.entOf(paths[i]); if (!e || !e.starred) return false; }
        return true;
    }
    // Run a files-io verb, say what it answered, re-list every pane.
    function selOp(args, undoable) {
        win.runOp(args, function (r) {
            win.say(r.ok ? (r.message || qsTr("Done")) : (r.error || qsTr("That did not work")), r.ok && undoable === true);
            win.refreshAll();
        });
    }

    // ── preferences ──────────────────────────────────────────────────
    property bool prefsLoaded: false
    function loadPrefs() {
        win.runOp(["prefs", "get"], function (r) {
            var p = r.prefs || {};
            if (p.viewMode) win.prefView = p.viewMode;
            if (p.sortKey) win.prefSort = p.sortKey;
            if (p.sortDesc !== undefined) win.prefDesc = p.sortDesc;
            if (p.showHidden !== undefined) win.showHidden = p.showHidden;
            if (p.zoom !== undefined) win.prefZoom = p.zoom;
            if (p.previewPane !== undefined) win.previewPane = p.previewPane;
            if (p.foldersFirst !== undefined) win.foldersFirst = p.foldersFirst;
            win.prefsLoaded = true;
            for (var i = 0; i < win.tabs.length; i++) {
                var t = win.tabs[i];
                [t.left, t.right].forEach(function (pn) {
                    if (!pn) return;
                    if (!pn.touched) { pn.viewMode = win.prefView; pn.sortKey = win.prefSort; pn.sortDesc = win.prefDesc; pn.zoom = win.prefZoom; }
                });
            }
            win.refreshAll();
        });
    }
    function savePrefs() { prefsSave.restart(); }
    function writePrefs() {
        var pn = win.ap;
        if (pn) { win.prefView = pn.viewMode; win.prefSort = pn.sortKey; win.prefDesc = pn.sortDesc; win.prefZoom = pn.zoom; }
        win.runOp(["prefs", "set", JSON.stringify({ "viewMode": win.prefView, "sortKey": win.prefSort,
                   "sortDesc": win.prefDesc, "showHidden": win.showHidden, "zoom": win.prefZoom,
                   "previewPane": win.previewPane, "foldersFirst": win.foldersFirst })], function () { });
    }

    // ── tabs and panes ───────────────────────────────────────────────
    function makePane(path, like) {
        win.paneSerial += 1;
        var pn = paneMaker.createObject(paneRow, {
            "uid": win.paneSerial,
            "viewMode": like ? like.viewMode : win.prefView,
            "sortKey": like ? like.sortKey : win.prefSort,
            "sortDesc": like ? like.sortDesc : win.prefDesc,
            "zoom": like ? like.zoom : win.prefZoom
        });
        if (path && path.length) pn.go(path);
        return pn;
    }
    function relayout() {
        var v = [];
        var t = win.at;
        if (t) { v.push(t.left); if (t.right) v.push(t.right); }
        win.visPanes = v;
        win.tabs = win.tabs.slice();             // tab titles re-read
    }
    function focusPane(pn) {
        if (!pn || win.ap === pn) return;
        win.ap = pn;
        var t = win.at;
        if (t) t.focus = (pn === t.right) ? 1 : 0;
        win.selChanged();
    }
    function newTab(path, activate) {
        if (win.pickMode) return;
        var pn = win.makePane(path || (win.ap ? win.ap.currentPath : win.homePath), win.ap);
        var t = { "left": pn, "right": null, "focus": 0 };
        var list = win.tabs.slice();
        var at = Math.min(list.length, win.tabIndex + 1);
        list.splice(at, 0, t);
        win.tabs = list;
        if (activate !== false) win.switchTab(at);
        else win.relayout();
    }
    function switchTab(i) {
        if (i < 0 || i >= win.tabs.length) return;
        win.tabIndex = i;
        var t = win.tabs[i];
        win.ap = (t.focus === 1 && t.right) ? t.right : t.left;
        win.relayout();
        win.selChanged();
        body.forceActiveFocus();
    }
    function closeTab(i) {
        if (i === undefined) i = win.tabIndex;
        if (win.tabs.length <= 1) { Bus.filesOpen = false; return; }
        var t = win.tabs[i];
        win.closedTabs = win.closedTabs.concat([t.left.currentPath]).slice(-10);
        var list = win.tabs.slice();
        list.splice(i, 1);
        win.tabs = list;
        var next = Math.min(i, list.length - 1);
        if (i < win.tabIndex) next = win.tabIndex - 1;
        else if (i > win.tabIndex) next = win.tabIndex;
        win.tabIndex = -1;
        win.switchTab(next);
        t.left.destroy();
        if (t.right) t.right.destroy();
    }
    function closeOtherTabs(keep) {
        var t = win.tabs[keep];
        for (var i = win.tabs.length - 1; i >= 0; i--)
            if (i !== keep) {
                var o = win.tabs[i];
                win.closedTabs = win.closedTabs.concat([o.left.currentPath]).slice(-10);
                o.left.destroy();
                if (o.right) o.right.destroy();
            }
        win.tabs = [t];
        win.tabIndex = -1;
        win.switchTab(0);
    }
    function reopenTab() {
        if (!win.closedTabs.length) { win.say(qsTr("No closed tab to reopen")); return; }
        var p = win.closedTabs[win.closedTabs.length - 1];
        win.closedTabs = win.closedTabs.slice(0, -1);
        win.newTab(p);
    }
    function cycleTab(d) {
        if (win.tabs.length < 2) return;
        win.switchTab((win.tabIndex + d + win.tabs.length) % win.tabs.length);
    }
    function toggleSplit() {
        var t = win.at;
        if (!t || win.pickMode) return;
        if (t.right) {
            var gone = t.right;
            t.right = null;
            t.focus = 0;
            win.ap = t.left;
            win.relayout();
            gone.destroy();
        } else {
            t.right = win.makePane(win.ap ? win.ap.currentPath : win.homePath, win.ap);
            t.focus = 1;
            win.ap = t.right;
            win.relayout();
        }
        win.selChanged();
        body.forceActiveFocus();
    }
    function swapPaneFocus() {
        if (win.otherPane) { win.focusPane(win.otherPane); body.forceActiveFocus(); }
    }
    function refreshAll() {
        for (var i = 0; i < win.tabs.length; i++) {
            var t = win.tabs[i];
            if (t.left) t.left.refresh();
            if (t.right) t.right.refresh();
        }
        win.loadPlaces();
    }
    function go(path) { if (win.ap) win.ap.go(path); }
    function openInOtherPane(path) {
        if (!win.split) win.toggleSplit();
        if (win.otherPane) win.otherPane.go(path); else if (win.ap) win.ap.go(path);
    }

    // ── open ─────────────────────────────────────────────────────────
    function openEntry(pn, ent) {
        if (!ent) return;
        if (ent.dir && !pn.inTrash) {
            if (win.pickMode) {
                if (Date.now() - win.pickNavAt < 450) return;
                win.pickNavAt = Date.now();
            }
            pn.go(ent.path);
            return;
        }
        if (win.pickMode) { win.togglePick(ent.path); return; }
        if (pn.inTrash) { win.say(qsTr("Restore it first to open it")); return; }
        win.runOp(["open", ent.path], null);
    }
    function openSelected(pn, inNewTab) {
        var p = pn.selPaths;
        if (!p.length) return;
        if (p.length === 1) {
            var e = pn.entryOf(p[0]);
            if (e && e.dir && inNewTab) { win.newTab(e.path); return; }
            if (e) { win.openEntry(pn, e); return; }
        }
        var dirs = [];
        for (var k = 0; k < p.length; k++) { var ee = pn.entryOf(p[k]); if (ee && ee.dir) dirs.push(ee.path); }
        if (dirs.length && dirs.length === p.length) {        // several folders: one tab each
            for (var d = 0; d < dirs.length; d++) win.newTab(dirs[d], d === dirs.length - 1);
            return;
        }
        if (win.allKind(p, "image")) { win.runOp(["open", p[0]], null); return; }
        for (var j = 0; j < p.length; j++) { var ej = pn.entryOf(p[j]); if (!ej || !ej.dir) win.runOp(["open", p[j]], null); }
    }
    function isPicked(path) { return (win.picked || []).indexOf(path) >= 0; }
    function togglePick(path) {
        if (!path) return;
        if (Date.now() - win.pickNavAt < 450) return;     // the second click of a double-click that opened a folder
        if (win.ap) win.ap.sel = ({});
        if (win.pickKind === "save") {          // like every save dialog: click a file to take its name
            win.pickName = win.baseName(path);
            win.picked = [path];
            return;
        }
        if (win.pickKind === "folder")
            return;
        var a = (win.picked || []).slice();
        var i = a.indexOf(path);
        if (i >= 0) a.splice(i, 1);
        else if (win.pickMultiple) a.push(path);
        else a = [path];
        win.picked = a;
    }
    // open: what the dialog would send now — the clicked files plus the files chosen with the keyboard
    readonly property var pickList: {
        var out = (win.picked || []).slice();
        if (!win.pickMode || win.pickKind !== "open" || !win.ap)
            return out;
        var sp = win.ap.selPaths;
        for (var i = 0; i < sp.length; i++) {
            var e = win.ap.entryOf(sp[i]);
            if (e && !e.dir && out.indexOf(sp[i]) < 0) out.push(sp[i]);
        }
        return win.pickMultiple || out.length < 2 ? out : [out[out.length - 1]];
    }
    // a double-click in a dialog: a file is the answer straight away (save: its name, then the replace question)
    function pickDouble(pn, ent) {
        if (!ent || !win.pickMode) return;
        if (ent.dir) { if (!pn.inTrash && pn.currentPath !== ent.path) { win.pickNavAt = Date.now(); pn.go(ent.path); } return; }
        if (win.pickKind === "folder") return;
        if (win.pickKind === "save") { win.pickName = ent.name; win.picked = [ent.path]; }
        else if (!win.isPicked(ent.path)) win.picked = win.pickMultiple ? win.picked.concat([ent.path]) : [ent.path];
        pickAcceptBtn.press();
    }
    // Enter in a dialog: a highlighted folder opens; anything else presses the dialog's button
    function pickEnter(pn) {
        var p = pn ? pn.selPaths : [];
        if (p.length === 1) {
            var e = pn.entryOf(p[0]);
            if (e && e.dir) { pn.go(e.path); return; }
            if (e && win.pickKind === "save") win.pickName = e.name;
        }
        pickAcceptBtn.press();
    }
    // the dialog's button (confirmed = it was the red Replace, pressed twice)
    function pickAccepted(confirmed) {
        if (!win.pickMode) return;
        if (win.pickKind === "save") { win.pickSave(confirmed === true); return; }
        if (!win.pickReady) return;
        win.finishPick(true);
    }
    // save: the helper says what the name in the box IS — a folder (go there), a file that is already
    // there (ask before replacing), or a free name in a folder that exists (the answer). A path typed
    // into the box (~/Pictures/x.png, ../x.png) works the way it does in the path bar.
    function pickSave(confirmed) {
        var nm = win.pickName.trim(), dir = win.pickDir;
        if (!nm.length) { win.say(qsTr("Type a name for the file")); return; }
        if (!dir.length) { win.say(qsTr("Open a folder to save into first")); return; }
        win.runOp(["resolve", nm, dir], function (r) {
            if (!win.pickMode || win.pickKind !== "save") return;
            if (r.kind === "dir") {
                win.ap.go(r.path);
                win.pickName = win.pickNameSeed;
                return;
            }
            var full = String(r.path || "");
            if (r.kind === "trash" || full.charAt(0) !== "/") { win.say(r.error || qsTr("That is not a place to save into")); return; }
            var parent = r.kind === "file" ? String(r.parent) : (full.substring(0, full.lastIndexOf("/")) || "/");
            if (r.kind === "missing" && r.nearest !== parent) {
                win.say(qsTr("The folder “%1” does not exist").arg(win.tildify(parent)));
                return;
            }
            if (parent !== dir) {                 // a path was typed: show that folder, the bare name stays in the box
                win.ap.go(parent);
                win.pickName = win.baseName(full);
            }
            if (r.kind === "file" && !(confirmed && parent === dir)) {
                win.pickClashSeen = full;         // the button now reads Replace, and asks once more
                return;
            }
            win.finishPick(true, full);
        });
    }
    function finishPick(ok, savePath) {
        if (!win.pickMode) return;
        var dest = win.pickOut, lines = "__CANCEL__";
        if (ok) {
            if (win.pickKind === "folder") {
                if (!win.pickDir.length) return;         // Recent / Trash / Starred are not folders to save into
                lines = win.pickDir;
            } else if (win.pickKind === "save") {
                if (!savePath || !String(savePath).length) { win.pickAccepted(false); return; }
                lines = String(savePath);
            } else {
                if (!win.pickList.length) return;
                lines = win.pickList.join("\n");
            }
            if (win.pickFilters.length) lines += "\n# filter " + win.pickFilterAt;
            if (win.pickDir.length) win.pickLastDir = win.pickDir;
        }
        if (dest && dest.length) {
            finishProc.command = ["python3", win.io(), "writepick", dest, lines];
            finishProc.running = false;
            finishProc.running = true;
        }
        var tab = win.pickTab, back = win.pickBackTab, wasOpen = win.pickWasOpen;
        win.pickMode = false;
        win.pickOut = "";
        win.picked = [];
        win.pickKind = "open"; win.pickTitle = ""; win.pickAccept = ""; win.pickName = ""; win.pickNameSeed = "";
        win.pickFilters = []; win.pickFilterAt = 0; win.pickClashSeen = "";
        win.pickTab = null; win.pickBackTab = -1; win.pickWasOpen = false;
        // the dialog's own tab goes; his tabs and his window come back exactly as they were
        var i = tab ? win.tabs.indexOf(tab) : -1;
        if (i >= 0 && win.tabs.length > 1) {
            var n = win.closedTabs.length;
            win.closeTab(i);
            win.closedTabs = win.closedTabs.slice(0, n);          // not a tab he closed (Ctrl+Shift+T)
            if (back >= 0 && back < win.tabs.length && back !== win.tabIndex) win.switchTab(back);
        }
        Bus.filesOpen = wasOpen;
    }
    // A dialog starts (IPC pickx / pick). o: { dir, kind, multiple, name, title, accept, filters, filter, fallback }
    function startPick(outPath, o) {
        if (win.pickMode) { Bus.filesOpen = true; return "busy"; }      // one dialog at a time: show the one that is up
        if (!outPath || !String(outPath).length) return "no answer file";
        win.firstOpen();
        win.pickWasOpen = Bus.filesOpen;
        win.pickBackTab = win.tabIndex;
        win.pickKind = o.kind === "save" || o.kind === "folder" ? o.kind : "open";
        win.pickMultiple = win.pickKind === "open" && o.multiple === true;
        win.pickTitle = String(o.title || "");
        win.pickAccept = String(o.accept || "");
        var fl = [];
        if (Array.isArray(o.filters))
            for (var i = 0; i < o.filters.length; i++) {
                var f = o.filters[i];
                if (f && Array.isArray(f.globs))
                    fl.push({ "name": String(f.name || f.globs.join(", ") || qsTr("All files")), "globs": f.globs.map(String) });
            }
        win.pickFilters = fl;
        win.pickFilterAt = Math.max(0, Math.min(fl.length - 1, Math.round(Number(o.filter)) || 0));
        win.pickNameSeed = win.baseName(String(o.name || ""));
        win.pickName = win.pickNameSeed;
        win.pickClashSeen = "";
        win.picked = [];
        win.notice = "";
        var dir = String(o.dir || "");
        if (!dir.length) dir = win.pickLastDir.length ? win.pickLastDir : String(o.fallback || "");
        win.newTab(dir.length ? dir : win.homePath);          // its own tab (newTab refuses once pickMode is on)
        win.pickTab = win.tabs[win.tabIndex];
        win.pickOut = String(outPath);
        win.pickMode = true;
        Bus.filesOpen = true;
        if (win.pickKind === "save") Qt.callLater(win.pickFocusName);
        return "pick " + win.pickKind;
    }
    // save: the caret goes to the name, with the part before the extension selected (type to rename, the extension stays)
    function pickFocusName() {
        if (!win.pickMode || win.pickKind !== "save") return;
        pickNameField.focusField();
        pickNameSel.restart();                  // after the field has settled its own caret (it puts it at the end)
    }
    Timer {
        id: pickNameSel
        interval: 90
        onTriggered: {
            if (!win.pickMode || win.pickKind !== "save" || !pickNameField.editing) return;
            var t = pickNameField.inputItem, dot = win.pickName.lastIndexOf(".");
            if (dot > 0) t.select(0, dot); else t.selectAll();
        }
    }
    function loadPlaces() { placeProc.running = false; placeProc.running = true; }

    // ── operations (one queue, one helper process at a time) ─────────
    property var opQueue: []
    property var opCb: null
    property bool opBusy: false                 // from start until its output is read (see opProc)
    function runOp(args, cb) {
        win.opQueue = win.opQueue.concat([{ "args": args, "cb": cb || null }]);
        win.pumpOps();
    }
    function pumpOps() {
        // The next op starts only when the last one has BOTH finished its output and stopped:
        // either can come first, and starting early would hand its reply to the wrong callback.
        if (win.opBusy || opProc.running || win.opQueue.length === 0) return;
        var j = win.opQueue[0];
        win.opQueue = win.opQueue.slice(1);
        win.opCb = j.cb;
        win.opVerb = String(j.args[0] || "");
        win.opBusy = true;
        opProc.command = ["python3", win.io()].concat(j.args);
        opProc.running = true;
    }
    property string opVerb: ""
    // Start's whole-home file index follows what changes here (it is rebuilt at most once a minute, in the background)
    readonly property var indexVerbs: ["mkdir", "touch", "rename", "trash", "restore", "emptytrash", "transfer", "xfer", "delperm",
                                       "archive", "extract", "renames", "newfrom", "link", "compress", "pasteto", "undo", "redo"]
    function opDone(text) {
        var t = String(text || "").trim();
        var lines = t.split("\n");
        var r = { "ok": false, "error": qsTr("That did not work. Please try again.") };
        try { r = JSON.parse(lines[lines.length - 1]); } catch (e) { }
        if (r.ok && win.indexVerbs.indexOf(win.opVerb) >= 0)
            Quickshell.execDetached(["python3", Quickshell.shellPath("startfind.py"), "ensure", "60"]);
        var cb = win.opCb;
        win.opCb = null;
        win.opBusy = false;
        try {
            if (cb) cb(r);
            else if (!r.ok && r.error) win.say(r.error);
            if (r.ok && r.undoNote) win.say((win.notice ? win.notice + " — " : "") + r.undoNote);   // journal/fsync trouble: say it
        } catch (e2) { console.warn("[Files] op callback: " + e2); }
        Qt.callLater(win.pumpOps);
    }

    // ── undo / redo ──────────────────────────────────────────────────
    function loadUndoLabels() {
        win.runOp(["undolist"], function (r) {
            win.undoLabel = (r.items || [])[0] || "";
            win.redoLabel = (r.redo || [])[0] || "";
        });
    }
    function undo() {
        if (win.pickMode) return;
        win.runOp(["undo"], function (r) {
            win.say(r.ok ? qsTr("Undid: %1").arg(r.label) : (r.error || qsTr("Could not undo")));
            win.undoLabel = r.nextUndo || "";
            win.redoLabel = r.nextRedo || "";
            win.refreshAll();
        });
    }
    function redo() {
        if (win.pickMode) return;
        win.runOp(["redo"], function (r) {
            win.say(r.ok ? qsTr("Redid: %1").arg(r.label) : (r.error || qsTr("Could not redo")));
            win.undoLabel = r.nextUndo || "";
            win.redoLabel = r.nextRedo || "";
            win.refreshAll();
        });
    }

    // ── trash ────────────────────────────────────────────────────────
    function trashPaths(paths) {
        if (!paths.length || win.pickMode) return;
        win.runOp(["trash"].concat(paths), function (r) {
            win.say(r.ok ? (r.count === 1 ? qsTr("Moved to Trash") : qsTr("Moved %1 items to Trash").arg(r.count))
                         : r.error, r.ok);
            win.refreshAll();
        });
    }
    function trashSelected(pn) {
        pn = pn || win.ap;
        if (!pn || pn.inTrash || pn.virtualView && !pn.searchMode && !pn.inRecent && !pn.inStarred) return;
        win.trashPaths(pn.selPaths);
    }
    function restorePaths(paths) {
        if (!paths.length) { win.say(qsTr("Select something in the Trash to restore")); return; }
        win.runOp(["restore"].concat(paths), function (r) {
            win.say(r.ok ? (r.count === 1 ? qsTr("Restored 1 item") : qsTr("Restored %1 items").arg(r.count)) : r.error, r.ok);
            win.refreshAll();
        });
    }
    function askEmptyTrash() {
        win.sheetAction = "empty";
        win.sheetTitle = qsTr("Empty the Trash?");
        win.sheetData = ({ "count": win.trashCount });
        win.sheet = "confirm";
    }
    function emptyTrash() {
        win.runOp(["emptytrash"], function (r) {
            win.say(r.ok ? qsTr("Trash emptied") : r.error);
            win.refreshAll();
        });
    }
    function askDelPerm(paths) {
        if (!paths || !paths.length || win.pickMode) return;
        win.sheetAction = "delperm";
        win.sheetTitle = qsTr("Delete permanently?");
        win.sheetData = ({ "paths": paths, "count": paths.length, "name": win.baseName(paths[0]) });
        win.sheet = "confirm";
    }
    function delPerm(paths) {
        win.runOp(["delperm"].concat(paths), function (r) {
            if (r.ok) win.say(r.count === 1 ? qsTr("Deleted permanently") : qsTr("Deleted %1 items permanently").arg(r.count));
            else win.say((r.count > 0 ? qsTr("Deleted %1. ").arg(r.count) : "") + (r.error || qsTr("Could not delete")));
            win.refreshAll();
        });
    }

    // ── clipboard ────────────────────────────────────────────────────
    function clipSet(op, paths) {
        var pn = win.ap;
        var p = paths || (pn ? pn.selPaths : []);
        if (!p.length || (pn && pn.inTrash)) return;
        win.clipPaths = p;
        win.clipOp = op;
        win.runOp(["clipset", op].concat(p), function (r) {
            win.say(r.ok ? (op === "cut" ? qsTr("Cut %1 — paste to move").arg(p.length === 1 ? win.baseName(p[0]) : qsTr("%1 items").arg(p.length))
                                         : qsTr("Copied %1").arg(p.length === 1 ? win.baseName(p[0]) : qsTr("%1 items").arg(p.length)))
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
    // Reconcile Files' own cut/copy memory with the real system clipboard. Another app may have consumed a
    // cut (desktop / other file manager moved the files) or replaced the clipboard; then our memory is stale
    // and must go, so Paste behaves like any OS: what the clipboard holds now, or "Nothing to paste".
    // r = a clipget result; true when the clipboard still is Files' own copy/cut.
    function reconcileClip(r) {
        var paths = r.paths || [];
        if (win.clipPaths.length === 0) return false;
        if (r.known === false) return true;          // clipboard unreadable: keep our memory (offline fallback)
        var ours = paths.length > 0 && win.sameSet(paths, win.clipPaths);
        if (!ours) { win.clipPaths = []; win.clipOp = ""; }
        return ours;
    }
    function paste(dest) {
        if (!dest || dest.indexOf(":///") > 0) { win.say(qsTr("Open a folder to paste into")); return; }
        win.runOp(["clipget"], function (r) {
            var paths = r.paths || [];
            var op = r.op === "move" ? "move" : "copy";
            var ours = win.reconcileClip(r);
            if (ours) { paths = win.clipPaths; op = win.clipOp === "cut" ? "move" : "copy"; }
            if (!paths.length) { win.say(qsTr("Nothing to paste")); return; }
            if (ours && op === "move") { win.clipPaths = []; win.clipOp = ""; }
            win.transfer(op, dest, paths);
        });
    }
    function isCut(path) { return win.clipOp === "cut" && win.clipPaths.indexOf(path) >= 0; }

    // ── copy / move: a queue, Replace / Skip / Keep both, progress, Cancel ──
    function transfer(op, dest, paths) {
        if (!paths || !paths.length || !dest || dest.indexOf(":///") > 0) return;
        var clean = [];
        for (var i = 0; i < paths.length; i++)
            if (paths[i] && paths[i] !== dest) clean.push(paths[i]);
        if (!clean.length) return;
        if (win.xferActive || win.xferPending) {
            win.xferQueue = win.xferQueue.concat([{ "op": op, "dest": dest, "paths": clean }]);
            win.say(qsTr("Queued: %1 %2 after the current one").arg(op === "move" ? qsTr("move") : qsTr("copy"))
                    .arg(clean.length === 1 ? win.baseName(clean[0]) : qsTr("%1 items").arg(clean.length)));
            return;
        }
        win.xferPolicy = ({});
        win.xferPending = { "op": op, "dest": dest, "paths": clean, "clashes": [], "i": 0 };
        win.runOp(["conflicts", dest].concat(clean), function (r) {
            var pend = win.xferPending;
            if (!pend) return;
            pend.clashes = (r && r.clashes) ? r.clashes : [];
            if (pend.clashes.length === 0) win.startTransfer();
            else win.askClash();
        });
    }
    function nextQueued() {
        if (!win.xferQueue.length || win.xferActive || win.xferPending) return;
        var j = win.xferQueue[0];
        win.xferQueue = win.xferQueue.slice(1);
        win.transfer(j.op, j.dest, j.paths);
    }
    function askClash() {
        var pend = win.xferPending;
        if (!pend || pend.i >= pend.clashes.length) { win.startTransfer(); return; }
        var c = pend.clashes[pend.i];
        win.sheetAction = "clash";
        win.sheetTitle = qsTr("“%1” already exists").arg(c.name);
        win.sheetData = ({ "c": c, "name": c.name, "dir": c.dir, "n": pend.clashes.length - pend.i, "all": false,
                           "op": pend.op, "dest": pend.dest });
        win.sheet = "clash";
    }
    function toggleClashAll() { var d = Object.assign({}, win.sheetData); d.all = !d.all; win.sheetData = d; }
    function answerClash(choice) {
        var pend = win.xferPending;
        if (!pend) { win.closeSheet(); return; }
        var applyAll = !!win.sheetData.all;
        var pol = Object.assign({}, win.xferPolicy);
        if (applyAll) {
            for (var k = pend.i; k < pend.clashes.length; k++) pol[pend.clashes[k].name] = choice;
            pend.i = pend.clashes.length;
        } else {
            pol[pend.clashes[pend.i].name] = choice;
            pend.i += 1;
        }
        win.xferPolicy = pol;
        win.sheet = "";
        win.sheetData = ({});
        win.askClash();
    }
    function cancelClash() {
        win.xferPending = null;
        win.xferPolicy = ({});
        win.sheet = "";
        win.sheetData = ({});
        win.say(qsTr("Nothing was copied"));
        body.forceActiveFocus();
        Qt.callLater(win.nextQueued);
    }
    function startTransfer() {
        var pend = win.xferPending;
        win.xferPending = null;
        if (win.sheet === "clash") { win.sheet = ""; win.sheetData = ({}); }
        if (!pend) return;
        win.xferOp = pend.op;
        win.xferProgress = 0;
        win.xferBytes = 0;
        win.xferTotal = 0;
        win.xferSpeed = 0;
        win.xferName = "";
        win.xferPhase = "copy";
        win.xferIndex = 0;
        win.xferCount = pend.paths.length;
        win.xferActive = true;
        win.xferCancelling = false;
        win.xferT0 = Date.now();
        xferShowTimer.restart();
        transferProc.command = ["python3", win.io(), "xfer", pend.op, pend.dest,
                                JSON.stringify(win.xferPolicy)].concat(pend.paths);
        transferProc.running = false;
        transferProc.running = true;
    }
    function cancelTransfer() {
        if (!win.xferActive || win.xferCancelling) return;
        win.xferCancelling = true;
        transferProc.signal(15);
    }
    function xferLine(line) {
        var j;
        try { j = JSON.parse(String(line)); } catch (e) { return; }
        if (j.progress !== undefined) {
            var now = Date.now();
            if (j.bytes !== undefined && j.phase === "copy") {
                var dt = (now - win.xferT0) / 1000;
                if (dt > 0.5) {
                    var inst = j.bytes / dt;
                    win.xferSpeed = win.xferSpeed > 0 ? win.xferSpeed * 0.7 + inst * 0.3 : inst;
                }
            }
            win.xferProgress = j.progress;
            win.xferBytes = j.bytes || 0;
            win.xferTotal = j.total || 0;
            win.xferName = j.name || win.xferName;
            win.xferPhase = j.phase || "copy";
            win.xferIndex = j.index || 0;
            win.xferCount = j.count || win.xferCount;
        }
        if (j.done) {
            DiskGuardian.checkSoon();          // a big copy is the usual way a disk fills: look again shortly
            win.xferActive = false;
            win.xferShow = false;
            win.xferCancelling = false;
            var n = (j.made || []).length;
            if (j.summary && j.summary.length) win.say(j.summary, !!j.undoable);
            else if (j.ok) win.say(j.op === "move" ? (n === 1 ? qsTr("Moved 1 item") : qsTr("Moved %1 items").arg(n))
                                                   : (n === 1 ? qsTr("Copied 1 item") : qsTr("Copied %1 items").arg(n)), !!j.undoable);
            else win.say(j.error || qsTr("Something could not be copied"));
            if (j.ok && j.undoNote) win.say((win.notice ? win.notice + " — " : "") + j.undoNote);
            win.refreshAll();
            Qt.callLater(win.nextQueued);
        }
    }
    function dropUrls(drop, dest) {
        if (!dest || dest.indexOf(":///") > 0 || !drop.hasUrls) return;
        var paths = [];
        for (var i = 0; i < drop.urls.length; i++) {
            var p = win.uriPath(drop.urls[i]);
            if (p.length && p !== dest) paths.push(p);
        }
        if (!paths.length) return;
        var copy;
        if (win.ownDrag) copy = drop.proposedAction === Qt.CopyAction;      // Ctrl held
        else copy = !(drop.supportedActions & Qt.MoveAction);
        drop.accept(copy ? Qt.CopyAction : Qt.MoveAction);
        win.transfer(copy ? "copy" : "move", dest, paths);
    }
    function dropToTrash(drop) {
        var ps = [];
        for (var i = 0; i < drop.urls.length; i++) { var p = win.uriPath(drop.urls[i]); if (p.length) ps.push(p); }
        if (!ps.length) return;
        drop.accept(Qt.MoveAction);
        win.trashPaths(ps);
    }

    // ── thumbnails (lazy, shared cache, batches of 40) ───────────────
    function queueThumbs() {
        if (thumbProc.running) return;
        var need = [];
        var tried = win.thumbTried;
        var lists = [];
        for (var v = 0; v < win.visPanes.length; v++) if (!win.visPanes[v].inTrash) lists.push(win.visPanes[v].entries);
        for (var l = 0; l < lists.length && need.length < 40; l++)
            for (var i = 0; i < lists[l].length && need.length < 40; i++) {
                var e = lists[l][i];
                if ((e.kind === "image" || e.kind === "video" || e.kind === "pdf") && !e.thumb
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
    function thumbFor(ent) { return ent ? (win.thumbs[ent.path] || ent.thumb || "") : ""; }

    // ── the preview pane / columns preview: what is selected ─────────
    function selChanged() { infoTimer.restart(); }
    function loadInfo() {
        var pn = win.ap;
        if (!pn || (!win.previewPane && pn.viewMode !== "columns")) return;
        var s = pn.selPaths;
        var key = s.length === 1 ? "one:" + s[0] : (s.length > 1 ? "many:" + s.length + ":" + s[0] : "dir:" + pn.currentPath);
        if (key === win.infoKey && win.infoData.ok !== undefined) return;
        win.infoKey = key;
        win.infoData = ({ "loading": true, "name": s.length === 1 ? win.baseName(s[0]) : pn.crumb });
        if (s.length === 1) {
            infoProc.command = ["python3", win.io(), "info", s[0]];
        } else if (s.length > 1) {
            infoProc.command = ["python3", win.io(), "propsmulti"].concat(s.slice(0, 400));
        } else if (pn.currentPath.indexOf(":///") < 0) {
            infoProc.command = ["python3", win.io(), "info", pn.currentPath];
        } else {
            win.infoData = ({ "ok": true, "virtual": true, "name": pn.crumb, "count": pn.entries.length });
            return;
        }
        infoProc.wantKey = key;
        infoProc.running = false;
        infoProc.running = true;
    }

    // ── sheets: new / rename / batch rename / connect / relabel ──────
    function askNew(kind) {
        var pn = win.ap;
        if (!pn || pn.virtualView || !pn.currentPath.length) { win.say(qsTr("Open a folder first")); return; }
        win.sheetAction = kind;
        win.sheetTitle = kind === "mkdir" ? qsTr("New folder") : qsTr("New empty file");
        win.sheetTarget = pn.currentPath;
        win.sheetSeed = kind === "mkdir" ? qsTr("New folder") : qsTr("New file.txt");
        win.sheet = "prompt";
    }
    function askRename(path) {
        if (!path || (win.ap && win.ap.inTrash)) return;
        win.sheetAction = "rename";
        win.sheetTitle = qsTr("Rename");
        win.sheetTarget = path;
        win.sheetSeed = win.baseName(path);
        win.sheet = "prompt";
    }
    function askRenameSel() {
        var pn = win.ap;
        if (!pn || pn.inTrash || !pn.selPaths.length) return;
        if (pn.selPaths.length === 1) win.askRename(pn.selPaths[0]);
        else win.askBatch(pn.selPaths);
    }
    function askRelabel(info) {
        win.sheetAction = "relabel";
        win.sheetTitle = qsTr("Rename bookmark");
        win.sheetTarget = info.path;
        win.sheetSeed = info.label || "";
        win.sheet = "prompt";
    }
    // ── CONNECT TO SERVER (audit O1): address + user / password / domain, kept in the keyring on request ──
    property string cnUser: ""
    property string cnPass: ""
    property string cnDomain: ""
    property bool cnRemember: false
    property bool cnBusy: false
    property string cnNote: ""            // what the server asked, in its words ("Enter password for …")
    property string cnErr: ""             // what went wrong, in ours
    property string cnQuestion: ""        // e.g. an unknown SSH host key
    property var cnChoices: []
    property bool cnLogin: false          // the server asked for a login: the fields are shown as needed
    function askConnect() {
        win.sheetAction = "connect";
        win.sheetTitle = qsTr("Connect to server");
        win.sheetTarget = "";
        win.sheetSeed = "smb://";
        win.cnUser = ""; win.cnPass = ""; win.cnDomain = ""; win.cnRemember = false;
        win.cnBusy = false; win.cnNote = ""; win.cnErr = ""; win.cnQuestion = ""; win.cnChoices = []; win.cnLogin = false;
        win.sheet = "prompt";
    }
    function connectServer(address, hostkey) {
        address = String(address || "").trim();
        if (!address.length || win.cnBusy) return;
        win.cnBusy = true; win.cnErr = ""; win.cnNote = ""; win.cnQuestion = "";
        var spec = { uri: address, user: win.cnUser, password: win.cnPass, domain: win.cnDomain, remember: win.cnRemember };
        if (hostkey !== undefined) spec.hostkey = hostkey;
        win.runOp(["connect", JSON.stringify(spec)], function (r) {
            win.cnBusy = false;
            if (r && r.ok) {
                win.cnPass = "";
                win.closeSheet();
                win.loadPlaces();
                win.say(r.message || qsTr("Connected."));
                if (r.path && r.path.length) win.go(r.path);
                return;
            }
            if (r && r.needs === "login") {
                var f = r.fields || {};
                win.cnLogin = true;
                win.cnNote = String(f.message || qsTr("This server asks you to sign in.")).replace(/\n/g, " ");
                if (!win.cnUser.length && f.user) win.cnUser = f.user;
                if (f.domain && !win.cnDomain.length) win.cnDomain = f.domain;
                Qt.callLater(function () { (win.cnUser.length ? cnPassField : cnUserField).focusField(); });
                return;
            }
            if (r && r.needs === "question") { win.cnQuestion = String(r.question || ""); win.cnChoices = r.choices || []; return; }
            win.cnErr = (r && r.error) ? String(r.error) : qsTr("Could not connect.");
            if (r && r.wrong) { win.cnLogin = true; win.cnPass = ""; Qt.callLater(function () { cnPassField.focusField(); }); }
        });
    }
    function submitPrompt(name) {
        name = String(name || "").trim();
        if (!name.length) return;
        var act = win.sheetAction, target = win.sheetTarget;
        if (act === "connect") { win.connectServer(name); return; }
        if (act === "relabel") {
            win.closeSheet();
            win.runOp(["bookmark", "rename", target, name], function (r) {
                win.say(r.ok ? r.message : (r.error || qsTr("Could not rename it")));
                win.loadPlaces();
            });
            return;
        }
        if (name.indexOf("/") >= 0 || name === "." || name === "..") { win.say(qsTr("A name cannot contain “/”")); return; }
        var pn = win.ap;
        win.closeSheet();
        if (act === "rename") {
            if (name === win.baseName(target)) return;
            win.runOp(["rename", target, name], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.say(qsTr("Renamed to “%1”").arg(name), true);
                if (pn) pn.selectAfter = r.path;
                win.refreshAll();
            });
        } else {
            var dest = (target === "/" ? "" : target) + "/" + name;
            win.runOp([act, dest], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.say(act === "mkdir" ? qsTr("Folder “%1” made").arg(name) : qsTr("File “%1” made").arg(name), true);
                if (pn) pn.selectAfter = r.path;
                win.refreshAll();
            });
        }
    }
    // Batch rename: find & replace / numbering / case, previewed live, all-or-nothing.
    function askBatch(paths) {
        win.sheetAction = "batch";
        win.sheetTitle = qsTr("Rename %1 items").arg(paths.length);
        win.sheetData = ({ "paths": paths.slice(), "mode": "replace", "find": "", "repl": "", "base": qsTr("Photo"),
                           "start": 1, "pad": 2, "keepExt": true, "caseTo": "lower" });
        win.sheet = "batch";
    }
    function batchSet(k, v) { var d = Object.assign({}, win.sheetData); d[k] = v; win.sheetData = d; }
    function batchNames(d) {
        var res = [];
        var ps = d.paths || [];
        for (var i = 0; i < ps.length; i++) {
            var old = win.baseName(ps[i]);
            var stem = old, ext = "";
            var dot = old.lastIndexOf(".");
            if (dot > 0) { stem = old.substring(0, dot); ext = old.substring(dot); }
            var nn = old;
            if (d.mode === "replace") {
                nn = d.find.length ? old.split(d.find).join(d.repl) : old;
            } else if (d.mode === "number") {
                var num = String((d.start || 0) + i);
                while (num.length < (d.pad || 1)) num = "0" + num;
                nn = (d.base.length ? d.base + " " : "") + num + (d.keepExt ? ext : "");
            } else if (d.mode === "case") {
                var s2 = d.caseTo === "upper" ? stem.toUpperCase()
                       : d.caseTo === "title" ? stem.toLowerCase().replace(/(^|[\s_-])(\S)/g, function (m, a, b) { return a + b.toUpperCase(); })
                       : stem.toLowerCase();
                nn = s2 + ext;
            }
            res.push(nn);
        }
        return res;
    }
    function batchProblems(d) {
        var names = win.batchNames(d), seen = {}, bad = 0;
        for (var i = 0; i < names.length; i++) {
            var n = names[i];
            if (!n.length || n.indexOf("/") >= 0 || seen[n]) bad++;
            seen[n] = true;
        }
        return bad;
    }
    function submitBatch() {
        var d = win.sheetData;
        var names = win.batchNames(d);
        var pairs = [];
        for (var i = 0; i < d.paths.length; i++) pairs.push([d.paths[i], names[i]]);
        var pn = win.ap;
        win.closeSheet();
        win.runOp(["renames", JSON.stringify(pairs)], function (r) {
            win.say(r.ok ? r.message : (r.error || qsTr("Nothing was renamed")), r.ok && r.count > 0);
            if (r.ok && pn) {
                var s = {};
                for (var k = 0; k < (r.paths || []).length; k++) s[r.paths[k]] = true;
                pn.selAfterMany = s;
            }
            win.refreshAll();
        });
    }
    function closeSheet() {
        if (win.sheet === "clash" && win.xferPending) { win.cancelClash(); return; }
        win.sheet = "";
        win.sheetData = ({});
        body.forceActiveFocus();
    }

    // ── properties (one item: general + permissions + checksums; many: totals) ──
    function showProps(paths) {
        if (typeof paths === "string") paths = [paths];
        if (!paths || !paths.length) return;
        win.sheetTitle = paths.length === 1 ? qsTr("Properties") : qsTr("Properties of %1 items").arg(paths.length);
        win.sheetTarget = paths[0];
        if (paths.length > 1) {
            win.sheetData = ({ "loading": true, "multi": true, "count": paths.length });
            win.sheet = "props";
            win.runOp(["propsmulti"].concat(paths), function (r) {
                if (win.sheet === "props") { r.multi = true; win.sheetData = r; }
            });
            return;
        }
        win.sheetData = ({ "loading": true, "name": win.baseName(paths[0]) });
        win.sheet = "props";
        win.runOp(["props", paths[0]], function (r) {
            if (win.sheet !== "props") return;
            r.perm = r.octal ? parseInt(r.octal, 8) & 0o777 : 0;
            r.permOrig = r.perm;
            win.sheetData = r;
            win.runOp(["apps", paths[0]], function (a) {
                if (win.sheet !== "props") return;
                var d = Object.assign({}, win.sheetData);
                var apps = a.apps || [];
                for (var i = 0; i < apps.length; i++) if (apps[i]["default"]) d.opener = apps[i].name;
                win.sheetData = d;
            });
        });
    }
    function togglePerm(bit) { var d = Object.assign({}, win.sheetData); d.perm = d.perm ^ bit; win.sheetData = d; }
    function applyPerm() {
        var d = win.sheetData;
        var keep = (parseInt(d.octal || "0", 8) & 0o7000) | d.perm;
        win.runOp(["chmod", win.sheetTarget, keep.toString(8)], function (r) {
            win.say(r.ok ? r.message : r.error, r.ok);
            if (r.ok && win.sheet === "props") {
                var dd = Object.assign({}, win.sheetData);
                dd.mode = r.mode; dd.octal = r.octal; dd.permOrig = dd.perm;
                win.sheetData = dd;
            }
        });
    }
    function checksum(algo) {
        var d = Object.assign({}, win.sheetData);
        d.sumAlgo = algo; d.sum = ""; d.summing = true;
        win.sheetData = d;
        sumProc.command = ["python3", win.io(), "checksum", win.sheetTarget, algo];
        sumProc.running = false;
        sumProc.running = true;
    }

    // ── open with ────────────────────────────────────────────────────
    function openWith(path) {
        win.sheetTitle = qsTr("Open with");
        win.sheetTarget = path;
        win.sheetData = ({ "loading": true, "apps": [], "always": false, "all": false });
        win.sheet = "apps";
        win.runOp(["apps", path], function (r) {
            if (win.sheet === "apps") { r.always = false; r.all = false; win.sheetData = r; }
        });
    }
    function openWithAll() {
        var d = Object.assign({}, win.sheetData);
        d.loading = true;
        win.sheetData = d;
        win.runOp(["apps", win.sheetTarget, "all"], function (r) {
            if (win.sheet === "apps") { r.always = !!d.always; r.all = true; win.sheetData = r; }
        });
    }
    function toggleAlways() { var d = Object.assign({}, win.sheetData); d.always = !d.always; win.sheetData = d; }
    function launchWith(appId) {
        var p = win.sheetTarget;
        var always = !!win.sheetData.always;
        win.closeSheet();
        win.runOp(["openwith", appId, p, always ? "1" : "0"], function (r) {
            if (!r.ok) win.say(r.error || qsTr("Could not open"));
            else if (r.message) win.say(r.message);
        });
    }

    // ── compress / extract (Archive app integration) / link / star / templates ──
    function askCompress(paths) {
        if (!paths.length) return;
        var nm = paths.length === 1 ? win.baseName(paths[0]) : (win.ap ? win.ap.crumb : qsTr("Archive"));
        if (paths.length === 1 && !win.anyDir(paths) && nm.lastIndexOf(".") > 0) nm = nm.substring(0, nm.lastIndexOf("."));
        win.sheetAction = "compress";
        win.sheetTitle = paths.length === 1 ? qsTr("Compress “%1”").arg(win.baseName(paths[0]))
                                            : qsTr("Compress %1 items").arg(paths.length);
        win.sheetData = ({ "paths": paths.slice(), "fmt": win.formats.indexOf("zip") >= 0 ? "zip" : win.formats[0] });
        win.sheetSeed = nm;
        win.sheet = "compress";
    }
    function submitCompress(name) {
        var d = win.sheetData;
        win.closeSheet();
        win.say(qsTr("Compressing…"));
        win.runOp(["compress", d.fmt, String(name || "").trim()].concat(d.paths), function (r) {
            win.say(r.ok ? r.message : r.error, r.ok);
            if (r.ok && win.ap) win.ap.selectAfter = r.path;
            win.refreshAll();
        });
    }
    function extract(mode, paths, policy) {
        win.say(qsTr("Extracting…"));
        win.runOp(["extract", mode, policy || "ask"].concat(paths), function (r) {
            if (r.clash) {
                win.sheetAction = "xclash";
                win.sheetTitle = qsTr("Some files are already here");
                win.sheetData = ({ "archive": r.archive, "names": r.names || [], "count": r.count || 0,
                                   "remaining": r.remaining || paths });
                win.sheet = "xclash";
                return;
            }
            win.say(r.ok ? r.message : r.error, r.ok && mode === "folder");
            if (r.ok && r.made && r.made.length && win.ap) win.ap.selectAfter = r.made[0];
            win.refreshAll();
        });
    }
    function answerXclash(policy) {
        var d = win.sheetData;
        win.closeSheet();
        win.extract("here", d.remaining, policy);
    }
    function openInArchive(path) {
        win.say(qsTr("Opening in Archive…"));
        Quickshell.execDetached(["nyxus-archive", path]);
    }
    function makeLink(paths) { win.selOp(["link"].concat(paths), true); }
    function star(paths, on) {
        win.runOp(["star", on ? "add" : "remove"].concat(paths), function (r) {
            win.say(r.message || "");
            win.refreshAll();
        });
    }
    function newFrom(tpl) {
        var pn = win.ap;
        if (!pn || pn.virtualView) return;
        win.runOp(["newfrom", tpl, pn.currentPath], function (r) {
            if (!r.ok) { win.say(r.error); return; }
            win.say(qsTr("Made “%1”").arg(win.baseName(r.path)), true);
            pn.selectAfter = r.path;
            win.refreshAll();
        });
    }
    function duplicate(paths) {
        if (!paths.length) return;
        win.transfer("copy", win.parentOf(paths[0]), paths);
    }
    function setWallpaper(path) {
        win.say(qsTr("Setting wallpaper…"));
        Quickshell.execDetached(["nyxus-set-wallpaper", path]);
    }
    function addBookmark(path) {
        win.runOp(["bookmark", "add", path], function (r) {
            win.say(r.ok ? r.message : (r.error || qsTr("Could not add it to the sidebar")));
            win.loadPlaces();
        });
    }
    function removeBookmark(path) {
        win.runOp(["bookmark", "remove", path], function (r) {
            win.say(r.ok ? r.message : (r.error || qsTr("Could not remove it")));
            win.loadPlaces();
        });
    }
    function sideOpen(info) {
        if (info.path && info.path.length) { win.go(info.path); return; }
        var target = info.mountTarget || info.uri || "";
        if (!target.length) { win.say(qsTr("That place cannot be opened from here")); return; }
        win.say(qsTr("Mounting “%1”…").arg(info.label));
        win.runOp(["mount", target], function (r) {
            win.loadPlaces();
            if (!r.ok) { win.say(r.error || qsTr("It could not be mounted.")); return; }
            win.say(r.message || qsTr("Mounted."));
            if (r.path && r.path.length) win.go(r.path);
        });
    }
    function unmountDev(info) {
        var key = (info.uri && info.uri.length) ? info.uri : info.path;
        if (!key || !key.length) return;
        for (var i = 0; i < win.tabs.length; i++)
            [win.tabs[i].left, win.tabs[i].right].forEach(function (pn) {
                if (pn && info.path && info.path.length && pn.currentPath.indexOf(info.path) === 0) pn.go(win.homePath);
            });
        win.runOp(["unmount", key, info.removable ? "1" : "0"], function (r) {
            win.say(r.ok ? (r.message || qsTr("Unmounted.")) : (r.error || qsTr("It could not be unmounted.")));
            win.loadPlaces();
        });
    }

    // ── context menus ────────────────────────────────────────────────
    // A file menu acts on the WHOLE selection when the clicked row is in it.
    function targets(pn, path) { return (pn.isSel(path) && pn.selPaths.length) ? pn.selPaths : [path]; }
    // Print (the shared sheet): PDFs, pictures and text-like files
    function printable(path) {
        return /\.(pdf|png|jpe?g|gif|bmp|webp|tiff?|txt|text|md|markdown|log|csv|json|ini|conf|cfg|ya?ml|xml|html?|py|js|qml|sh|c|h|cpp|rs|go|java|css|toml|tsv|rst|tex|sql|lua|rb|php)$/i.test(String(path));
    }
    function printPath(path) {
        if (!win.printable(path)) { win.say(qsTr("Files cannot print this kind of file yet. Open it in an app that can.")); return; }
        prn.open({ kind: "file", path: path, title: win.baseName(path) });
    }
    function fileContextEntries(pn, path, isDir) {
        var sel = win.targets(pn, path);
        var n = sel.length, many = n > 1;
        var what = many ? qsTr("%1 items").arg(n) : "";
        if (pn.inTrash) {
            return [
                { label: many ? qsTr("Restore %1 items").arg(n) : qsTr("Restore"), icon: "undo",
                  action: function () { win.restorePaths(sel); } },
                { label: qsTr("Properties"), icon: "info", hint: "Alt+Enter", enabled: !many, action: function () { win.showProps(sel); } },
                { separator: true },
                { label: many ? qsTr("Delete %1 items permanently…").arg(n) : qsTr("Delete permanently…"), icon: "x",
                  danger: true, confirm: false, why: "asks-itself", action: function () { win.askDelPerm(sel); } },
                { label: qsTr("Empty Trash…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                  action: function () { win.askEmptyTrash(); } }
            ];
        }
        var ent = pn.entryOf(path) || win.entOf(path);
        var rows = [];
        rows.push({ label: many ? qsTr("Open %1 items").arg(n) : qsTr("Open"), icon: "folder", hint: "Enter",
                    action: function () { many ? win.openSelected(pn) : win.openEntry(pn, { "path": path, "dir": isDir }); } });
        if (isDir && !many) {
            rows.push({ label: qsTr("Open in new tab"), icon: "plus", hint: "Ctrl+Enter", action: function () { win.newTab(path); } });
            rows.push({ label: win.split ? qsTr("Open in other pane") : qsTr("Open in split view"), icon: "window",
                        action: function () { win.openInOtherPane(path); } });
        }
        if (!isDir && !many) {
            rows.push({ label: qsTr("Open with…"), icon: "apps", action: function () { win.openWith(path); } });
            if (win.printable(path) && !win.pickMode)
                rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printPath(path); } });
            if (ent && ent.kind === "image")
                rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () { win.setWallpaper(path); } });
        }
        if (isDir && !many)
            rows.push({ label: qsTr("Open terminal here"), icon: "term",
                        action: function () { Quickshell.execDetached(win.actCmd("open-terminal", path)); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Cut"), icon: "x", hint: "Ctrl+X", action: function () { win.clipSet("cut", sel); } });
        rows.push({ label: qsTr("Copy"), icon: "copy", hint: "Ctrl+C", action: function () { win.clipSet("copy", sel); } });
        if (isDir && !many)
            rows.push({ label: qsTr("Paste into folder"), icon: "clip", enabled: win.clipHas, action: function () { win.paste(path); } });
        rows.push({ label: qsTr("Duplicate"), icon: "copy", action: function () { win.duplicate(sel); } });
        if (win.split && win.otherPane && !win.otherPane.virtualView) {
            rows.push({ label: qsTr("Copy to other pane"), icon: "swap",
                        action: function () { win.transfer("copy", win.otherPane.currentPath, sel); } });
            rows.push({ label: qsTr("Move to other pane"), icon: "swap",
                        action: function () { win.transfer("move", win.otherPane.currentPath, sel); } });
        }
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Rename %1 items…").arg(n) : qsTr("Rename…"), icon: "pen", hint: "F2",
                    action: function () { many ? win.askBatch(sel) : win.askRename(path); } });
        rows.push({ label: win.allStarred(sel) ? qsTr("Remove from Starred") : qsTr("Add to Starred"), icon: "star",
                    action: function () { win.star(sel, !win.allStarred(sel)); } });
        if (isDir && !many)
            rows.push({ label: qsTr("Add to sidebar"), icon: "bookmark", action: function () { win.addBookmark(path); } });
        rows.push({ label: many ? qsTr("Make links") : qsTr("Make link"), icon: "share", hint: "Ctrl+M",
                    action: function () { win.makeLink(sel); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Compress…"), icon: "box", action: function () { win.askCompress(sel); } });
        if (win.allArchives(sel)) {
            rows.push({ label: qsTr("Extract here"), icon: "box", action: function () { win.extract("here", sel); } });
            rows.push({ label: qsTr("Extract to folder"), icon: "folder", action: function () { win.extract("folder", sel); } });
            if (!many)
                rows.push({ label: qsTr("Open in Archive"), icon: "box", action: function () { win.openInArchive(path); } });
        }
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Copy paths") : qsTr("Copy path"), icon: "copy", hint: "Ctrl+Shift+C",
                    action: function () { win.selOp(["copypath"].concat(sel)); } });
        if (pn.virtualView)
            rows.push({ label: qsTr("Show in folder"), icon: "folder", enabled: !many, action: function () { pn.showInFolder(path); } });
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Move %1 items to Trash").arg(n) : qsTr("Move to Trash"), icon: "trash", hint: "Del",
                    danger: true, confirm: false, why: "recoverable", action: function () { win.trashPaths(sel); } });
        rows.push({ label: many ? qsTr("Delete %1 items permanently…").arg(n) : qsTr("Delete permanently…"), icon: "x",
                    danger: true, confirm: false, why: "asks-itself", action: function () { win.askDelPerm(sel); } });
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Properties of %1 items").arg(n) : qsTr("Properties"), icon: "info", hint: "Alt+Enter",
                    action: function () { win.showProps(sel); } });
        return rows;
    }
    function newEntries() {
        var rows = [
            { label: qsTr("Folder"), icon: "folder", hint: "Ctrl+Shift+N", action: function () { win.askNew("mkdir"); } },
            { label: qsTr("Empty file"), icon: "file", action: function () { win.askNew("touch"); } }
        ];
        if (win.templates.length) {
            rows.push({ separator: true });
            for (var i = 0; i < win.templates.length; i++) {
                (function (t) {
                    rows.push({ label: t.name, icon: win.glyphName({ "kind": t.kind }), action: function () { win.newFrom(t.path); } });
                })(win.templates[i]);
            }
        }
        rows.push({ separator: true });
        rows.push({ label: win.templates.length ? qsTr("Open Templates folder") : qsTr("Templates: put files in ~/Templates"),
                    icon: "folder", action: function () { win.go(win.homePath + "/Templates"); } });
        return rows;
    }
    function viewSubEntries(pn) {
        return [
            { label: qsTr("List"), check: pn.viewMode === "list", hint: "Ctrl+1", action: function () { pn.setView("list"); } },
            { label: qsTr("Grid"), check: pn.viewMode === "grid", hint: "Ctrl+2", action: function () { pn.setView("grid"); } },
            { label: qsTr("Columns"), check: pn.viewMode === "columns", hint: "Ctrl+3", action: function () { pn.setView("columns"); } },
            { separator: true },
            { label: qsTr("Zoom in"), hint: "Ctrl++", enabled: pn.zoom < 3, action: function () { pn.setZoom(pn.zoom + 1); } },
            { label: qsTr("Zoom out"), hint: "Ctrl+-", enabled: pn.zoom > 0, action: function () { pn.setZoom(pn.zoom - 1); } },
            { label: qsTr("Normal size"), hint: "Ctrl+0", enabled: pn.zoom !== 1, action: function () { pn.setZoom(1); } }
        ];
    }
    function sortSubEntries(pn) {
        var rows = [];
        var keys = [["name", qsTr("Name")], ["date", qsTr("Modified")], ["size", qsTr("Size")], ["type", qsTr("Type")]];
        for (var i = 0; i < keys.length; i++)
            (function (k, lbl) { rows.push({ label: lbl, check: pn.sortKey === k, action: function () { pn.setSort(k, pn.sortDesc); } }); })(keys[i][0], keys[i][1]);
        rows.push({ separator: true });
        rows.push({ label: qsTr("Descending"), check: pn.sortDesc, action: function () { pn.setSort(pn.sortKey, !pn.sortDesc); } });
        rows.push({ label: qsTr("Folders first"), check: win.foldersFirst, action: function () { win.foldersFirst = !win.foldersFirst; win.savePrefs(); } });
        return rows;
    }
    function viewEntries(pn) {
        var rows = [];
        if (pn.inTrash) {
            rows.push({ label: qsTr("Restore all"), icon: "undo", enabled: pn.entries.length > 0,
                        action: function () { win.restorePaths(pn.entries.map(function (e) { return e.path; })); } });
            rows.push({ label: qsTr("Empty Trash…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                        enabled: pn.entries.length > 0, action: function () { win.askEmptyTrash(); } });
            rows.push({ separator: true });
        } else if (!pn.virtualView) {
            rows.push({ label: qsTr("New"), icon: "plus", items: win.newEntries() });
            rows.push({ label: qsTr("Paste"), icon: "clip", hint: "Ctrl+V", enabled: win.clipHas, action: function () { win.paste(pn.currentPath); } });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Select all"), hint: "Ctrl+A", enabled: pn.shown.length > 0, action: function () { pn.selectAll(); } });
        rows.push({ label: qsTr("Invert selection"), hint: "Ctrl+Shift+I", enabled: pn.shown.length > 0, action: function () { pn.invertSel(); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("View"), icon: "grid", items: win.viewSubEntries(pn) });
        rows.push({ label: qsTr("Sort by"), icon: "list", items: win.sortSubEntries(pn) });
        rows.push({ label: qsTr("Show hidden files"), check: win.showHidden, hint: "Ctrl+H", action: function () { win.toggleHidden(); } });
        rows.push({ label: qsTr("Preview pane"), check: win.previewPane, hint: "Alt+P", action: function () { win.togglePreviewPane(); } });
        rows.push({ label: qsTr("Split view"), check: win.split, hint: "F3", enabled: !win.pickMode, action: function () { win.toggleSplit(); } });
        rows.push({ separator: true });
        rows.push({ label: win.undoLabel.length ? qsTr("Undo: %1").arg(win.undoLabel) : qsTr("Undo"), icon: "undo", hint: "Ctrl+Z",
                    enabled: win.undoLabel.length > 0, action: function () { win.undo(); } });
        rows.push({ label: win.redoLabel.length ? qsTr("Redo: %1").arg(win.redoLabel) : qsTr("Redo"), icon: "refresh", hint: "Ctrl+Shift+Z",
                    enabled: win.redoLabel.length > 0, action: function () { win.redo(); } });
        if (!pn.virtualView) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Open terminal here"), icon: "term", cmd: win.actCmd("open-terminal", pn.currentPath) });
            rows.push({ label: qsTr("Add this folder to sidebar"), icon: "bookmark", hint: "Ctrl+D", action: function () { win.addBookmark(pn.currentPath); } });
            rows.push({ label: qsTr("Search in this folder"), icon: "search", hint: "Ctrl+F", action: function () { pn.startSearch(); } });
            rows.push({ label: qsTr("Properties"), icon: "info", action: function () { win.showProps(pn.currentPath); } });
        }
        rows.push({ label: qsTr("Refresh"), icon: "refresh", hint: "F5", action: function () { pn.refresh(); } });
        return rows;
    }
    // The empty-space menu knows whether there is anything to paste, and the undo
    // labels, so it asks first (two quick helper calls) and then opens.
    function openViewMenu(pn, item, pos) {
        win.focusPane(pn);
        win.runOp(["clipget"], function (r) {
            win.reconcileClip(r);
            win.clipHas = ((r.paths || []).length > 0) || win.clipPaths.length > 0;
            win.runOp(["undolist"], function (u) {
                win.undoLabel = (u.items || [])[0] || "";
                win.redoLabel = (u.redo || [])[0] || "";
                win.openMenuAt(item, pos, win.viewEntries(pn), pn.crumb);
            });
        });
    }
    function openFileContext(pn, item, path, isDir, pos, title) {
        if (!path || !item) return;
        win.focusPane(pn);
        win.runOp(["clipget"], function (r) {
            win.reconcileClip(r);
            win.clipHas = ((r.paths || []).length > 0) || win.clipPaths.length > 0;
            win.openMenuAt(item, pos, win.fileContextEntries(pn, path, isDir), title || win.baseName(path));
        });
    }
    function sideEntries(info, section) {
        var rows = [];
        if (info.state === "unmounted") {
            rows.push({ label: qsTr("Mount"), icon: "disk", action: function () { win.sideOpen(info); } });
            return rows;
        }
        rows.push({ label: qsTr("Open"), icon: "folder", action: function () { win.sideOpen(info); } });
        if (info.path && info.path.length) {
            rows.push({ label: qsTr("Open in new tab"), icon: "plus", action: function () { win.newTab(info.path); } });
            rows.push({ label: win.split ? qsTr("Open in other pane") : qsTr("Open in split view"), icon: "window",
                        action: function () { win.openInOtherPane(info.path); } });
        }
        if (section === "bookmark") {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Rename bookmark…"), icon: "pen", action: function () { win.askRelabel(info); } });
            rows.push({ label: qsTr("Remove from sidebar"), icon: "x", danger: true, confirm: false, why: "reference",
                        action: function () { win.removeBookmark(info.path); } });
        } else if (section === "device" || section === "network") {
            rows.push({ separator: true });
            if (info.path && info.path.length)
                rows.push({ label: qsTr("Properties"), icon: "info", action: function () { win.showProps(info.path); } });
            rows.push({ label: section === "network" ? qsTr("Disconnect") : (info.removable ? qsTr("Eject") : qsTr("Unmount")),
                        icon: "eject", action: function () { win.unmountDev(info); } });
        } else if (info.path === "trash:///") {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Empty Trash…"), icon: "trash", danger: true, confirm: false, why: "asks-itself",
                        enabled: win.trashCount > 0, action: function () { win.askEmptyTrash(); } });
        } else if (info.path && info.path.indexOf("/") === 0) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Properties"), icon: "info", action: function () { win.showProps(info.path); } });
        }
        return rows;
    }
    function tabEntries(i) {
        return [
            { label: qsTr("New tab"), icon: "plus", hint: "Ctrl+T", action: function () { win.newTab(win.homePath); } },
            { label: qsTr("Duplicate tab"), icon: "copy", action: function () { win.newTab(win.tabs[i].left.currentPath); } },
            { label: qsTr("Reopen closed tab"), icon: "undo", hint: "Ctrl+Shift+T", enabled: win.closedTabs.length > 0,
              action: function () { win.reopenTab(); } },
            { separator: true },
            { label: qsTr("Close other tabs"), enabled: win.tabs.length > 1, action: function () { win.closeOtherTabs(i); } },
            { label: qsTr("Close tab"), icon: "x", hint: "Ctrl+W", action: function () { win.closeTab(i); } }
        ];
    }
    function crumbEntries(pn, path) {
        return [
            { label: qsTr("Open"), icon: "folder", action: function () { pn.go(path); } },
            { label: qsTr("Open in new tab"), icon: "plus", action: function () { win.newTab(path); } },
            { label: win.split ? qsTr("Open in other pane") : qsTr("Open in split view"), icon: "window", action: function () { win.openInOtherPane(path); } },
            { separator: true },
            { label: qsTr("Copy path"), icon: "copy", action: function () { win.selOp(["copypath", path]); } },
            { label: qsTr("Add to sidebar"), icon: "bookmark", action: function () { win.addBookmark(path); } },
            { label: qsTr("Properties"), icon: "info", action: function () { win.showProps(path); } }
        ];
    }
    function moreEntries() {
        var pn = win.ap;
        if (!pn) return [];
        var rows = [
            { label: qsTr("New tab"), icon: "plus", hint: "Ctrl+T", action: function () { win.newTab(pn.currentPath); } },
            { label: qsTr("Reopen closed tab"), icon: "undo", hint: "Ctrl+Shift+T", enabled: win.closedTabs.length > 0, action: function () { win.reopenTab(); } },
            { separator: true }
        ];
        if (!pn.virtualView) rows.push({ label: qsTr("New"), icon: "plus", items: win.newEntries() });
        rows = rows.concat(win.viewEntries(pn).filter(function (r) { return r.label !== qsTr("New"); }));
        rows.push({ separator: true });
        rows.push({ label: qsTr("Connect to server…"), icon: "globe", action: function () { win.askConnect(); } });
        rows.push({ label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "F1", action: function () { win.sheetTitle = qsTr("Keyboard shortcuts"); win.sheet = "keys"; } });
        return rows;
    }
    function openMenuAt(item, pos, rows, title) {
        if (!item) return;
        var gp = item.mapToItem(null, pos.x, pos.y);
        Menu.openAtPointer(rows, null, title || "", win.x + gp.x, win.y + gp.y);
    }
    // Menu key / Shift+F10: the menu of what is selected, at the cursor row.
    function keyboardMenu() {
        var pn = win.ap;
        if (!pn) return;
        var item = pn.cursorItem();
        if (pn.selPaths.length) {
            var p = pn.selPaths[pn.selPaths.length - 1];
            var e = pn.entryOf(p);
            win.openFileContext(pn, item || pn, p, e ? e.dir : false, Qt.point(40, item ? item.height : 40),
                                pn.selPaths.length > 1 ? qsTr("%1 items").arg(pn.selPaths.length) : win.baseName(p));
        } else {
            win.openViewMenu(pn, pn, Qt.point(60, 60));
        }
    }
    function toggleHidden() { win.showHidden = !win.showHidden; win.savePrefs(); win.refreshAll(); }
    function togglePreviewPane() { win.previewPane = !win.previewPane; win.savePrefs(); win.infoKey = ""; win.selChanged(); }

    // ── quick look (Space) ───────────────────────────────────────────
    function openPreview(path) {
        if (!path || path.indexOf(":///") > 0) return;
        win.previewPath = path;
        win.previewData = ({});
        win.runOp(["info", path], function (r) {
            if (win.previewPath === path) win.previewData = r;
        });
    }
    function closePreview() { win.previewPath = ""; win.previewData = ({}); }
    function previewStep(delta) {
        var pn = win.ap;
        if (!pn) return;
        var n = pn.shown.length;
        if (!n) return;
        var cur = -1;
        for (var i = 0; i < n; i++) if (pn.shown[i].path === win.previewPath) { cur = i; break; }
        var to = Math.max(0, Math.min(n - 1, (cur < 0 ? (delta > 0 ? -1 : n) : cur) + delta));
        pn.selectOnly(pn.shown[to].path, to);
        pn.reveal(to);
        win.openPreview(pn.shown[to].path);
    }

    // ── keyboard ─────────────────────────────────────────────────────
    function handleKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
        var shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
        var alt = (ev.modifiers & Qt.AltModifier) !== 0;
        var pn = win.ap;
        if (win.sheet.length) {
            if (ev.key === Qt.Key_Escape) { win.closeSheet(); return true; }
            return false;
        }
        if (win.previewPath.length) {                       // quick look owns the keys
            switch (ev.key) {
            case Qt.Key_Space: case Qt.Key_Escape: win.closePreview(); return true;
            case Qt.Key_Return: case Qt.Key_Enter: win.closePreview(); win.openSelected(pn); return true;
            case Qt.Key_Left: case Qt.Key_Up: win.previewStep(-1); return true;
            case Qt.Key_Right: case Qt.Key_Down: win.previewStep(1); return true;
            }
            return true;
        }
        if (!pn) return false;
        if (win.pickMode) {                                  // a dialog: Enter answers, Escape cancels
            switch (ev.key) {
            case Qt.Key_Escape:
                if (pn.searchMode) { pn.exitSearch(); return true; }
                if (pn.filter.length) { pn.clearFilter(); return true; }
                win.finishPick(false);
                return true;
            case Qt.Key_Return: case Qt.Key_Enter:
                // Enter in the name box is the box's own `accepted` (ONE press of the button). A text input also
                // lets the key travel on to here; pressing again would arm AND confirm Replace with a single Enter.
                if (pickNameField.editing) return true;
                win.pickEnter(pn);
                return true;
            case Qt.Key_W: if (ctrl) { win.finishPick(false); return true; } break;
            case Qt.Key_T: case Qt.Key_F3: case Qt.Key_Delete: case Qt.Key_F2: return true;   // no tabs, split, delete or rename in a dialog
            case Qt.Key_V: case Qt.Key_X: case Qt.Key_Z: case Qt.Key_Y: case Qt.Key_M: if (ctrl) return true; break;
            case Qt.Key_N: if (ctrl && !shift) return true; break;                 // Ctrl+Shift+N (new folder) stays
            case Qt.Key_Tab: case Qt.Key_Backtab: case Qt.Key_PageUp: case Qt.Key_PageDown: if (ctrl) return true; break;
            case Qt.Key_1: case Qt.Key_2: case Qt.Key_3: case Qt.Key_4: case Qt.Key_5:
            case Qt.Key_6: case Qt.Key_7: case Qt.Key_8: case Qt.Key_9: if (alt) return true; break;
            }
        }
        var g = pn.viewMode === "grid";
        var cols = pn.viewMode === "columns";
        switch (ev.key) {
        case Qt.Key_Escape:
            if (pn.searchMode) { pn.exitSearch(); return true; }
            if (pn.filter.length) { pn.clearFilter(); return true; }
            if (pn.selPaths.length) { pn.sel = ({}); return true; }
            return false;
        case Qt.Key_Space:
            if (pn.typeBuf.length) { pn.typeAhead(" "); return true; }
            if (pn.selPaths.length === 1) { win.openPreview(pn.selPaths[0]); return true; }
            if (pn.cursorIdx >= 0 && pn.cursorIdx < pn.shown.length) { win.openPreview(pn.shown[pn.cursorIdx].path); return true; }
            return false;
        case Qt.Key_Menu: win.keyboardMenu(); return true;
        case Qt.Key_F10: if (shift) { win.keyboardMenu(); return true; } break;
        case Qt.Key_F1: win.sheetTitle = qsTr("Keyboard shortcuts"); win.sheet = "keys"; return true;
        case Qt.Key_F3: win.toggleSplit(); return true;
        case Qt.Key_F6: win.swapPaneFocus(); return true;
        case Qt.Key_Tab:
            if (win.split && !ctrl) { win.swapPaneFocus(); return true; }
            if (ctrl) { win.cycleTab(shift ? -1 : 1); return true; }
            break;
        case Qt.Key_Backtab: if (ctrl) { win.cycleTab(-1); return true; } if (win.split) { win.swapPaneFocus(); return true; } break;
        case Qt.Key_T:
            if (ctrl && shift) { win.reopenTab(); return true; }
            if (ctrl) { win.newTab(pn.virtualView ? win.homePath : pn.currentPath); return true; }
            break;
        case Qt.Key_W: if (ctrl) { win.closeTab(); return true; } break;
        case Qt.Key_PageUp:
            if (ctrl) { win.cycleTab(-1); return true; }
            pn.moveCursor(-pn.pageRows(), shift); return true;
        case Qt.Key_PageDown:
            if (ctrl) { win.cycleTab(1); return true; }
            pn.moveCursor(pn.pageRows(), shift); return true;
        case Qt.Key_1: case Qt.Key_2: case Qt.Key_3: case Qt.Key_4: case Qt.Key_5:
        case Qt.Key_6: case Qt.Key_7: case Qt.Key_8: case Qt.Key_9:
            if (alt) { win.switchTab(ev.key === Qt.Key_9 ? win.tabs.length - 1 : ev.key - Qt.Key_1); return true; }
            if (ctrl && ev.key <= Qt.Key_3) { pn.setView(["list", "grid", "columns"][ev.key - Qt.Key_1]); return true; }
            break;
        case Qt.Key_Plus: case Qt.Key_Equal: if (ctrl) { pn.setZoom(pn.zoom + 1); return true; } break;
        case Qt.Key_Minus: if (ctrl) { pn.setZoom(pn.zoom - 1); return true; } break;
        case Qt.Key_0: if (ctrl) { pn.setZoom(1); return true; } break;
        case Qt.Key_Z:
            if (ctrl && shift) { win.redo(); return true; }
            if (ctrl) { win.undo(); return true; }
            break;
        case Qt.Key_Y: if (ctrl) { win.redo(); return true; } break;
        case Qt.Key_L: if (ctrl) { pn.startPathEdit(); return true; } break;
        case Qt.Key_G: if (ctrl) { pn.setView(g ? "list" : "grid"); return true; } break;
        case Qt.Key_A: if (ctrl) { pn.selectAll(); return true; } break;
        case Qt.Key_I:
            if (ctrl && shift) { pn.invertSel(); return true; }
            if (ctrl && pn.selPaths.length) { win.showProps(pn.selPaths); return true; }
            break;
        case Qt.Key_C:
            if (ctrl && shift) { if (pn.selPaths.length) win.selOp(["copypath"].concat(pn.selPaths)); else win.selOp(["copypath", pn.currentPath]); return true; }
            if (ctrl) { win.clipSet("copy"); return true; }
            break;
        case Qt.Key_X: if (ctrl) { win.clipSet("cut"); return true; } break;
        case Qt.Key_V: if (ctrl) { win.paste(pn.currentPath); return true; } break;
        case Qt.Key_H: if (ctrl) { win.toggleHidden(); return true; } break;
        case Qt.Key_D: if (ctrl && !pn.virtualView) { win.addBookmark(pn.currentPath); return true; } break;
        case Qt.Key_M: if (ctrl && pn.selPaths.length && !pn.inTrash) { win.makeLink(pn.selPaths); return true; } break;
        case Qt.Key_P:
            if (alt) { win.togglePreviewPane(); return true; }
            if (ctrl && !win.pickMode) {
                if (pn.selPaths.length === 1 && win.printable(pn.selPaths[0])) { win.printPath(pn.selPaths[0]); return true; }
                win.say(qsTr("Select one PDF, picture or text file to print."));
                return true;
            }
            break;
        case Qt.Key_N:
            if (ctrl && shift) { win.askNew("mkdir"); return true; }
            if (ctrl && alt) { win.askNew("touch"); return true; }
            if (ctrl) { win.newTab(pn.virtualView ? win.homePath : pn.currentPath); return true; }
            break;
        case Qt.Key_F:
            if (ctrl && shift) { pn.startSearch(); return true; }
            if (ctrl) { pn.startSearch(); return true; }
            break;
        case Qt.Key_R: if (ctrl) { pn.refresh(); return true; } break;
        case Qt.Key_F5: pn.refresh(); win.loadPlaces(); return true;
        case Qt.Key_F2: win.askRenameSel(); return true;
        case Qt.Key_Delete:
            if (shift || pn.inTrash) { win.askDelPerm(pn.selPaths); return true; }
            win.trashSelected(pn);
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (alt && pn.selPaths.length) { win.showProps(pn.selPaths); return true; }
            win.openSelected(pn, ctrl);
            return true;
        case Qt.Key_Backspace: if (pn.typeBuf.length) { pn.typeBuf = pn.typeBuf.slice(0, -1); return true; } pn.back(); return true;
        case Qt.Key_Left:
            if (alt) { pn.back(); return true; }
            if (g) { pn.moveCursor(-1, shift); return true; }
            if (cols) { pn.colLeft(); return true; }
            break;
        case Qt.Key_Right:
            if (alt) { pn.forward(); return true; }
            if (g) { pn.moveCursor(1, shift); return true; }
            if (cols) { pn.colRight(); return true; }
            break;
        case Qt.Key_Up:
            if (alt) { pn.up(); return true; }
            pn.moveCursor(g ? -pn.gridCols() : -1, shift); return true;
        case Qt.Key_Down:
            if (alt) { win.openSelected(pn); return true; }
            pn.moveCursor(g ? pn.gridCols() : 1, shift); return true;
        case Qt.Key_Home: if (alt) { pn.go(win.homePath); return true; } pn.moveCursor(-100000, shift); return true;
        case Qt.Key_End: pn.moveCursor(100000, shift); return true;
        case Qt.Key_Back: pn.back(); return true;
        case Qt.Key_Forward: pn.forward(); return true;
        }
        // Printable letters jump to the first matching name (no Ctrl+F needed).
        if (!ctrl && !alt && ev.text && ev.text.length === 1 && ev.text.charCodeAt(0) >= 32) {
            pn.typeAhead(ev.text);
            return true;
        }
        return false;
    }

    function firstOpen() {
        if (win.tabs.length === 0) {
            var pn = win.makePane("", null);
            win.tabs = [{ "left": pn, "right": null, "focus": 0 }];
            win.tabIndex = 0;
            win.ap = pn;
            win.relayout();
        }
    }
    onOpenChanged: if (!open) {
        // hidden while a dialog is up (the bar icon, `files dismiss`): the asking app gets its Cancel
        Qt.callLater(function () { if (!win.open && win.pickMode) win.finishPick(false); });
    } else {
        win.firstOpen();
        win.loadPlaces();
        if (!win.prefsLoaded) win.loadPrefs();
        win.runOp(["templates"], function (r) { win.templates = r.templates || []; });
        win.runOp(["formats"], function (r) { if (r.formats && r.formats.length) win.formats = r.formats; });
        win.loadUndoLabels();
        if (win.ap && win.ap.currentPath.length === 0 && !win.ap.listing && !win.pickMode) win.ap.go(win.homePath);
        body.forceActiveFocus();
    }
    onVisibleChanged: if (visible) {
        win.firstOpen();
        // (not while a folder is already being read: a dialog asks for its folder BEFORE the window shows)
        if (win.ap && win.ap.currentPath.length === 0 && !win.ap.listing) win.ap.go(win.homePath);
    }

    IpcHandler {
        target: "files"
        function ready(): string { return "ready"; }
        function engage(): string {
            if (win.pickMode) { Bus.filesOpen = true; return "dialog"; }
            Bus.filesOpen = true;
            win.firstOpen();
            if (win.ap && win.ap.currentPath.length === 0) win.ap.go(win.homePath);
            return "files";
        }
        function at(path: string): string {
            Bus.filesOpen = true;
            win.firstOpen();
            win.ap.go(path);
            return path;
        }
        // A new tab at a path (the shell's "open in Files" can ask for one).
        function tab(path: string): string {
            Bus.filesOpen = true;
            win.firstOpen();
            if (path === "close") win.closeTab();
            else if (/^[0-9]+$/.test(path)) win.switchTab(parseInt(path, 10));
            else win.newTab(path.length ? path : win.homePath);
            return String(win.tabs.length);
        }
        // Start's "Show all results in Files": the whole-home search for a name, in the search bar
        function search(q: string): string {
            Bus.filesOpen = true;
            win.firstOpen();
            if (win.ap) {
                if (win.ap.currentPath.length === 0) win.ap.go(win.homePath);
                win.ap.sScope = "home";
                win.ap.searchFor(q);
            }
            return q;
        }
        function dismiss(): string { Bus.filesOpen = false; return "hidden"; }
        // The full picker: spec is JSON { dir, kind: open|save|folder, multiple, name, title, accept,
        // filters: [{ name, globs }], filter, fallback }. The answer is written to outPath: the chosen
        // path(s), one a line (then `# filter N` when filters were offered), or __CANCEL__.
        function pickx(outPath: string, spec: string): string {
            var o = ({});
            try { o = JSON.parse(spec); } catch (e) { return "bad spec"; }
            if (!o || typeof o !== "object") return "bad spec";
            return win.startPick(outPath, o);
        }
        function pick(outPath: string, startDir: string, multiple: string): string {
            var r = win.startPick(outPath, { "dir": startDir, "multiple": multiple !== "0" });
            return r.indexOf("pick") === 0 ? "pick" : r;
        }
        // the asking app went away or took its request back
        function printstate(): string { return prn.state(); }
        function askconnect(): string { Bus.filesOpen = true; win.askConnect(); return win.sheet; }
        function connectstate(): string { return JSON.stringify({ sheet: win.sheet, busy: win.cnBusy, note: win.cnNote, err: win.cnErr, login: win.cnLogin, user: win.cnUser, question: win.cnQuestion }); }
        function printpath(p: string): string { win.printPath(p); return "printing"; }
        function pickcancel(outPath: string): string {
            if (!win.pickMode || (outPath.length && outPath !== win.pickOut)) return "no such dialog";
            win.finishPick(false);
            return "cancelled";
        }
        function pickstate(): string {
            return JSON.stringify({ "on": win.pickMode, "kind": win.pickKind, "multiple": win.pickMultiple, "dir": win.pickDir,
                                    "name": win.pickName, "list": win.pickList, "ready": win.pickReady, "clash": win.pickClash,
                                    "button": win.pickButton, "headline": win.pickHeadline, "hint": win.pickHint,
                                    "filters": win.pickFilters.map(function (f) { return f.name; }), "filter": win.pickFilterAt,
                                    "shown": win.ap ? win.ap.shown.map(function (e) { return e.name; }) : [],
                                    "tabs": win.tabs.length, "tab": win.tabIndex, "open": Bus.filesOpen,
                                    "nameFocus": pickNameField.editing, "nameSel": pickNameField.inputItem.selectedText });
        }
        function state(): string {
            var pn = win.ap;
            return JSON.stringify({ "path": pn ? pn.currentPath : "", "shown": pn ? pn.shown.length : 0,
                                    "selected": pn ? pn.selPaths.length : 0, "hidden": win.showHidden,
                                    "sort": pn ? pn.sortKey : "", "view": pn ? pn.viewMode : "", "zoom": pn ? pn.zoom : 0,
                                    "tabs": win.tabs.length, "tab": win.tabIndex, "split": win.split,
                                    "previewPane": win.previewPane, "sheet": win.sheet,
                                    "devices": win.devices.length, "bookmarks": win.bookmarks.length,
                                    "thumbs": Object.keys(win.thumbs).length, "notice": win.notice,
                                    "xfer": win.xferActive, "queued": win.xferQueue.length, "typeBuf": pn ? pn.typeBuf : "",
                                    "cursor": (pn && pn.cursorIdx >= 0 && pn.cursorIdx < pn.shown.length) ? pn.shown[pn.cursorIdx].name : "",
                                    "preview": win.previewPath, "network": win.network.length,
                                    "sel": pn ? pn.selPaths.map(function (x) { return win.baseName(x); }) : [],
                                    "clipHas": win.clipHas, "inTrash": win.inTrash,
                                    "undo": win.undoLabel, "redo": win.redoLabel });
        }
        function select(path: string): string {
            var s = {};
            var ps = path.split("\n");
            for (var i = 0; i < ps.length; i++) if (ps[i].length) s[ps[i]] = true;
            win.ap.sel = s;
            return String(win.ap.selPaths.length);
        }
        function sheet(kind: string, path: string): string {
            if (kind === "rename") win.askRename(path);
            else if (kind === "props") win.showProps(path.split("\n"));
            else if (kind === "apps") win.openWith(path);
            else if (kind === "mkdir" || kind === "touch") win.askNew(kind);
            else if (kind === "empty") win.askEmptyTrash();
            else if (kind === "connect") win.askConnect();
            else if (kind === "delperm") win.askDelPerm(path.split("\n"));
            else if (kind === "batch") win.askBatch(path.split("\n"));
            else if (kind === "compress") win.askCompress(path.split("\n"));
            else if (kind === "keys") { win.sheetTitle = qsTr("Keyboard shortcuts"); win.sheet = "keys"; }
            else win.closeSheet();
            return win.sheet;
        }
        function menurows(kind: string, path: string): string {
            var rows = win.menuFor(kind, path);
            if (rows === null) return "no such row";
            var flat = function (rs, ind) {
                var outp = [];
                for (var i = 0; i < rs.length; i++) {
                    var r = rs[i];
                    if (r.separator) { outp.push(ind + "---"); continue; }
                    outp.push(ind + r.label + (r.enabled === false ? " [hidden]" : "") + (r.danger ? " [danger]" : "")
                              + (r.check ? " [on]" : "") + (r.hint ? " <" + r.hint + ">" : ""));
                    if (r.items) outp = outp.concat(flat(r.items, ind + "  "));
                }
                return outp;
            };
            return JSON.stringify(flat(rows, ""));
        }
        function menu(kind: string, path: string): string {
            var rows = win.menuFor(kind, path);
            if (rows === null) return "no such row";
            Menu.openAt(kind.indexOf("side-") === 0 ? 120 : 520, 190, rows, null, path.split("/").pop() || kind);
            return String(rows.length);
        }
        function key(name: string, mods: string, text: string): string {
            var m = 0;
            if (mods.indexOf("ctrl") >= 0) m |= Qt.ControlModifier;
            if (mods.indexOf("shift") >= 0) m |= Qt.ShiftModifier;
            if (mods.indexOf("alt") >= 0) m |= Qt.AltModifier;
            var ev = { "key": Qt["Key_" + name] || 0, "modifiers": m, "text": text || "", "accepted": false };
            return String(win.handleKey(ev));
        }
        function band(x1: real, y1: real, x2: real, y2: real, mode: string): string {
            var pn = win.ap;
            if (pn.viewMode === "grid") pn.bandSelectGrid(x1, y1, x2, y2, mode === "add" ? pn.sel : ({}));
            else pn.bandSelectList(y1, y2, mode === "add" ? pn.sel : ({}));
            return String(pn.selPaths.length);
        }
        function grid(on: string): string { win.ap.setView(on === "1" ? "grid" : "list"); return win.ap.viewMode; }
        function mode(m: string): string { win.ap.setView(m); return win.ap.viewMode; }
        function split(on: string): string { if ((on === "1") !== win.split) win.toggleSplit(); return String(win.split); }
        function preview(on: string): string { if ((on === "1") !== win.previewPane) win.togglePreviewPane(); return String(win.previewPane); }
        function clip(op: string): string { win.clipSet(op); return op; }
        function pastein(dest: string): string { win.paste(dest.length ? dest : win.ap.currentPath); return "paste"; }
        function answer(what: string): string {
            if (what === "clash-replace") win.answerClash("replace");
            else if (what === "clash-skip") win.answerClash("skip");
            else if (what === "clash-both") win.answerClash("both");
            else if (what === "clash-all") win.toggleClashAll();
            else if (what === "delperm") { var dd = win.sheetData; win.closeSheet(); win.delPerm(dd.paths || []); }
            else if (what === "empty") { win.closeSheet(); win.emptyTrash(); }
            else if (what === "cancelxfer") win.cancelTransfer();
            else if (what === "always") win.toggleAlways();
            else if (what === "otherapps") win.openWithAll();
            else if (what === "batch") win.submitBatch();
            else if (what === "close") win.closeSheet();
            return win.sheet;
        }
        function side(kind: string, path: string, act: string): string {
            var inf = win.sideInfo(kind, path);
            if (!inf) return "no such sidebar row";
            if (act === "open") win.sideOpen(inf);
            else if (act === "unmount") win.unmountDev(inf);
            else if (act === "remove") win.removeBookmark(inf.path);
            else if (act === "relabel") win.askRelabel(inf);
            return "ok";
        }
        function dropbm(path: string): string { win.addBookmark(path); return "ok"; }
        function view(hidden: string, sort: string): string {
            if ((hidden === "1") !== win.showHidden) win.toggleHidden();
            if (sort.length) win.ap.setSort(sort, win.ap.sortDesc);
            return win.ap.sortKey;
        }
        function undo(): string { win.undo(); return "undo"; }
        function redo(): string { win.redo(); return "redo"; }
    }
    function sideInfo(kind, path) {
        var arr = kind === "device" ? win.devices : (kind === "network" ? win.network
                  : (kind === "bookmark" ? win.bookmarks : win.places));
        for (var i = 0; i < arr.length; i++) if (arr[i].path === path || arr[i].label === path) return arr[i];
        return null;
    }
    function menuFor(kind, path) {
        var pn = win.ap;
        if (kind === "view") return win.viewEntries(pn);
        if (kind === "more") return win.moreEntries();
        if (kind === "new") return win.newEntries();
        if (kind === "tab") return win.tabEntries(win.tabIndex);
        if (kind === "crumb") return win.crumbEntries(pn, path);
        if (kind.indexOf("side-") === 0) {
            var inf = win.sideInfo(kind.substring(5), path);
            return inf ? win.sideEntries(inf, kind.substring(5)) : null;
        }
        return win.fileContextEntries(pn, path, kind === "dir");
    }

    Timer { id: noticeTimer; interval: 4500; onTriggered: { win.notice = ""; win.noticeUndo = false; } }
    Timer { id: xferShowTimer; interval: 400; onTriggered: win.xferShow = win.xferActive }
    Timer { id: prefsSave; interval: 600; onTriggered: win.writePrefs() }
    Timer { id: infoTimer; interval: 160; onTriggered: win.loadInfo() }

    // Drives come and go (a USB stick): one `gdbus monitor` on udisks2 while the window is
    // visible; an event triggers a single debounced re-read. No polling.
    Process {
        id: udisksWatch
        running: win.visible
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.UDisks2"]
        stdout: SplitParser {
            onRead: function (line) {
                if (/InterfacesAdded|InterfacesRemoved|MountPoints/.test(String(line))) placesSettle.restart();
            }
        }
    }
    Timer { id: placesSettle; interval: 600; onTriggered: if (win.visible) win.loadPlaces() }
    Process {
        id: placeProc
        running: false
        command: ["python3", win.io(), "places"]
        onExited: function (code) { if (code !== 0 && code !== 15) console.warn("[Files] places list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.places = j.places || [];
                    win.devices = j.devices || [];
                    win.network = j.network || [];
                    win.bookmarks = j.bookmarks || [];
                    win.computer = j.computer || ({});
                    win.recentCount = j.recentCount || 0;
                    win.starredCount = j.starredCount || 0;
                    var tc = 0;
                    for (var i = 0; i < win.places.length; i++) if (win.places[i].kind === "trash") tc = win.places[i].count || 0;
                    win.trashCount = tc;
                } catch (e) { }
            }
        }
    }
    Process {
        id: opProc
        running: false
        command: ["true"]
        stdout: StdioCollector { onStreamFinished: win.opDone(this.text) }
        // The output can finish while `running` is still true, so the pump in opDone may find
        // the process busy: pump again once it has really stopped, or the queue stalls.
        onRunningChanged: if (!running) Qt.callLater(win.pumpOps)
    }
    Process {
        id: transferProc
        running: false
        command: ["true"]
        stdout: SplitParser { onRead: function (data) { win.xferLine(data); } }
        onExited: function (code) {
            if (win.xferActive) {      // died without a final line
                win.xferActive = false;
                win.xferShow = false;
                win.xferCancelling = false;
                win.say(qsTr("The copy stopped unexpectedly. Check the folder for unfinished files."));
                win.refreshAll();
                Qt.callLater(win.nextQueued);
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
                if (j.path && j.thumb) { var t = Object.assign({}, win.thumbs); t[j.path] = j.thumb; win.thumbs = t; }
                if (j.done) Qt.callLater(win.queueThumbs);
            }
        }
    }
    Process {
        id: infoProc
        property string wantKey: ""
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (infoProc.wantKey !== win.infoKey) return;          // stale
                try { win.infoData = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { win.infoData = ({ "ok": false }); }
            }
        }
    }
    Process {
        id: sumProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (win.sheet !== "props") return;
                var r = {};
                try { r = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { }
                var d = Object.assign({}, win.sheetData);
                d.summing = false;
                d.sum = r.ok ? r.sum : (r.error || qsTr("Could not read the file"));
                win.sheetData = d;
            }
        }
    }
    Process { id: finishProc; running: false; command: ["true"] }
    Component { id: paneMaker; Pane {} }

    // ════════════════════════════════════════════════════════════════════
    // PANE — one folder view. A tab holds one (or, in split view, two).
    // ════════════════════════════════════════════════════════════════════
    component Pane: Item {
        id: pn
        // ONE drag source for the pane, outside the row / cell delegates (2026-12-01). It was an item inside
        // each row: when a dragged file held over a folder sprang it open, the list changed, the row was
        // destroyed and the drag went with it. The thing dragged out (text/uri-list) now belongs to the
        // pane, so a drag survives the list changing under it.
        Item {
            id: paneDrag
            width: 1; height: 1
            property var paths: []
            property string image: ""
            Drag.dragType: Drag.Automatic
            Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
            Drag.proposedAction: Qt.MoveAction
            Drag.imageSource: paneDrag.image
            Drag.mimeData: ({ "text/uri-list": paneDrag.paths.map(win.fileUri).join("\r\n") + "\r\n" })
            Drag.onDragStarted: { win.ownDrag = true; win.dragPane = pn; win.dragFrom = pn.currentPath; }
            Drag.onDragFinished: function (dropAction) {
                paneDrag.Drag.active = false;
                win.ownDrag = false;
                win.dragPane = null;
                win.dragFrom = "";
                paneDrag.x = 0;
                paneDrag.y = 0;
                if (dropAction !== Qt.IgnoreAction) paneDragRefresh.restart();
            }
        }
        Timer { id: paneDragRefresh; interval: 700; onTriggered: win.refreshAll() }
        function startFileDrag(paths, image) {
            if (paneDrag.Drag.active || !paths || !paths.length)
                return;
            paneDrag.paths = paths;
            paneDrag.image = image;
            paneDrag.Drag.active = true;
        }
        property int uid: 0
        property bool touched: false               // its view / sort were changed by hand
        property string currentPath: ""
        property string crumb: ""
        property var entries: []
        property int folderCount: 0
        property int fileCount: 0
        property int hiddenCount: 0
        property string freeText: ""
        property real usedFrac: -1
        property bool listing: false
        property bool writable: true
        property var history: []
        property int histIndex: -1
        property string filter: ""
        property bool searchMode: false
        property bool searching: false
        property string searchNote: ""
        property string sType: "any"
        property string sWhen: "any"
        property bool sContents: false
        property string sScope: "here"
        property string searchRoot: ""
        property string viewMode: "list"
        property string sortKey: "name"
        property bool sortDesc: false
        property var sortSaved: null
        property int zoom: 1
        property var sel: ({})
        property var selAfterMany: null
        property int anchorIdx: -1
        property int cursorIdx: -1
        property string selectAfter: ""
        property string typeBuf: ""
        property bool pathEdit: false
        property var colChain: []
        property var colCache: ({})
        property var colQueue: []
        property var completions: []

        readonly property bool isActive: win.ap === pn
        readonly property bool isRight: !!(win.at && win.at.right === pn)
        readonly property bool inTrash: pn.currentPath === "trash:///"
        readonly property bool inRecent: pn.currentPath === "recent:///"
        readonly property bool inStarred: pn.currentPath === "starred:///"
        readonly property bool virtualView: pn.inTrash || pn.inRecent || pn.inStarred || pn.searchMode
        readonly property int rowH: win.stepsRow[Math.max(0, Math.min(3, pn.zoom))]
        readonly property int cellBase: win.stepsCell[Math.max(0, Math.min(3, pn.zoom))]
        readonly property bool wide: well.width > 640
        readonly property bool showWhere: pn.virtualView && well.width > 700
        readonly property bool showDate: well.width > 470
        readonly property bool showSize: well.width > 360
        readonly property var crumbs: {
            var p = pn.searchMode ? pn.searchRoot : pn.currentPath;
            if (!p.length) return [];
            if (p === "trash:///") return [{ "label": qsTr("Trash"), "path": p }];
            if (p === "recent:///") return [{ "label": qsTr("Recent"), "path": p }];
            if (p === "starred:///") return [{ "label": qsTr("Starred"), "path": p }];
            var res = [], base, rest;
            if (p === win.homePath || p.indexOf(win.homePath + "/") === 0) {
                res.push({ "label": qsTr("Home"), "path": win.homePath, "icon": "home" });
                base = win.homePath; rest = p.substring(win.homePath.length);
            } else {
                res.push({ "label": qsTr("Computer"), "path": "/", "icon": "disk" });
                base = ""; rest = p === "/" ? "" : p;
            }
            var parts = rest.split("/").filter(function (x) { return x.length; });
            for (var i = 0; i < parts.length; i++) {
                base = base + "/" + parts[i];
                res.push({ "label": parts[i], "path": base });
            }
            return res;
        }

        visible: win.visPanes.indexOf(pn) >= 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredWidth: 400
        Layout.minimumWidth: 300

        function sorted(list) {
            var k = pn.sortKey, d = pn.sortDesc ? -1 : 1, ff = win.foldersFirst;
            var out = list.slice();
            out.sort(function (x, y) {
                if (ff && x.dir !== y.dir) return x.dir ? -1 : 1;
                var c = 0;
                if (k === "date") c = (x.mtime || 0) - (y.mtime || 0);
                else if (k === "size") c = (x.dir && y.dir) ? (x.items || 0) - (y.items || 0) : (x.size || 0) - (y.size || 0);
                else if (k === "type") c = String(x.type || "").localeCompare(String(y.type || ""));
                if (c === 0) c = win.natCmp(x.name, y.name);
                return c * d;
            });
            return out;
        }
        readonly property var shown: {
            var q = pn.searchMode ? "" : pn.filter.trim().toLowerCase();
            var src = pn.entries, out = [];
            var pk = win.pickMode && win.pickRx.length > 0;
            for (var i = 0; i < src.length; i++) {
                if (pk && !src[i].dir && !win.pickMatches(String(src[i].name)))
                    continue;
                if (!q.length || String(src[i].name).toLowerCase().indexOf(q) >= 0) out.push(src[i]);
            }
            return pn.sorted(out);
        }
        readonly property var selPaths: {
            var a = [], s = pn.sel;
            for (var i = 0; i < pn.shown.length; i++) if (s[pn.shown[i].path]) a.push(pn.shown[i].path);
            return a;
        }
        readonly property real selBytes: {
            var t = 0, s = pn.sel;
            for (var i = 0; i < pn.shown.length; i++) if (s[pn.shown[i].path] && !pn.shown[i].dir) t += pn.shown[i].size || 0;
            return t;
        }
        onSelPathsChanged: if (pn.isActive) win.selChanged()
        onIsActiveChanged: if (pn.isActive) win.selChanged()
        function entryOf(path) {
            for (var i = 0; i < pn.entries.length; i++) if (pn.entries[i].path === path) return pn.entries[i];
            return null;
        }
        function setView(m) {
            if (["list", "grid", "columns"].indexOf(m) < 0) return;
            pn.viewMode = m;
            pn.touched = true;
            win.savePrefs();
            pn.loadCols();
            win.infoKey = "";
            win.selChanged();
            Qt.callLater(function () { if (pn.cursorIdx >= 0) pn.reveal(pn.cursorIdx); });
        }
        function setZoom(z) { pn.zoom = Math.max(0, Math.min(3, z)); pn.touched = true; win.savePrefs(); }
        function setSort(k, desc) {
            if (pn.sortKey === k && desc === pn.sortDesc && arguments.length < 2) desc = !desc;
            pn.sortKey = k; pn.sortDesc = desc; pn.touched = true;
            if (!pn.inRecent) win.savePrefs();
            pn.loadCols();
        }
        function headerSort(k) { pn.setSort(k, pn.sortKey === k ? !pn.sortDesc : (k === "date" || k === "size")); }

        // ── navigation ───────────────────────────────────────────────
        function go(path, record) {
            if (!path || path.length === 0) path = win.homePath;
            if (pn.searchMode) pn.endSearch();
            if (path !== pn.currentPath) {
                pn.sel = ({});
                pn.anchorIdx = -1;
                pn.cursorIdx = -1;
                pn.filter = "";
                if (filterField.text.length) filterField.text = "";
                listView.contentY = 0;
                gridView.contentY = 0;
                pn.pathEdit = false;
                if (path === "recent:///" && !pn.sortSaved) {
                    pn.sortSaved = { "k": pn.sortKey, "d": pn.sortDesc };
                    pn.sortKey = "date"; pn.sortDesc = true;
                } else if (path !== "recent:///" && pn.sortSaved) {
                    pn.sortKey = pn.sortSaved.k; pn.sortDesc = pn.sortSaved.d; pn.sortSaved = null;
                }
            }
            pn.listing = true;
            listProc.command = ["python3", win.io(), "list", path, win.showHidden ? "1" : "0"];
            listProc.running = false;
            listProc.running = true;
            if (record !== false && path !== pn.history[pn.histIndex]) {
                var h = pn.history.slice(0, pn.histIndex + 1);
                h.push(path);
                if (h.length > 60) h = h.slice(h.length - 60);
                pn.history = h;
                pn.histIndex = h.length - 1;
            }
            win.focusPane(pn);
        }
        function refresh() {
            if (pn.searchMode) { pn.runSearch(); return; }
            pn.colCache = ({});
            if (pn.currentPath.length) pn.go(pn.currentPath, false);
        }
        function back() { if (pn.histIndex > 0) { pn.histIndex -= 1; pn.go(pn.history[pn.histIndex], false); } }
        function forward() { if (pn.histIndex < pn.history.length - 1) { pn.histIndex += 1; pn.go(pn.history[pn.histIndex], false); } }
        function up() {
            var p = pn.searchMode ? pn.searchRoot : pn.currentPath;
            if (p.indexOf(":///") > 0) { pn.go(win.homePath); return; }
            if (!p || p === "/") return;
            pn.selectAfter = p;
            pn.go(win.parentOf(p));
        }
        function showInFolder(path) { pn.selectAfter = path; pn.go(win.parentOf(path)); }

        // ── selection ────────────────────────────────────────────────
        function isSel(path) { return pn.sel[path] === true; }
        function selectOnly(path, idx) {
            var s = {};
            if (path) s[path] = true;
            pn.sel = s; pn.anchorIdx = idx; pn.cursorIdx = idx;
        }
        function selectAll() {
            var s = {};
            for (var i = 0; i < pn.shown.length; i++) s[pn.shown[i].path] = true;
            pn.sel = s;
        }
        function invertSel() {
            var s = {};
            for (var i = 0; i < pn.shown.length; i++) if (!pn.sel[pn.shown[i].path]) s[pn.shown[i].path] = true;
            pn.sel = s;
        }
        function clickRow(idx, ent, mods) {
            win.focusPane(pn);
            body.forceActiveFocus();
            if (mods & Qt.ControlModifier) {
                var s = Object.assign({}, pn.sel);
                if (s[ent.path]) delete s[ent.path]; else s[ent.path] = true;
                pn.sel = s; pn.anchorIdx = idx; pn.cursorIdx = idx;
            } else if ((mods & Qt.ShiftModifier) && pn.anchorIdx >= 0) {
                var r = {};
                var a = Math.min(pn.anchorIdx, idx), b = Math.max(pn.anchorIdx, idx);
                for (var i = a; i <= b && i < pn.shown.length; i++) r[pn.shown[i].path] = true;
                pn.sel = r; pn.cursorIdx = idx;
            } else {
                pn.selectOnly(ent.path, idx);
            }
        }
        function moveCursor(delta, extend) {
            var n = pn.shown.length;
            if (!n) return;
            var i = pn.cursorIdx < 0 ? (delta > 0 ? 0 : n - 1) : Math.max(0, Math.min(n - 1, pn.cursorIdx + delta));
            if (extend && pn.anchorIdx >= 0) {
                var r = {};
                var a = Math.min(pn.anchorIdx, i), b = Math.max(pn.anchorIdx, i);
                for (var k = a; k <= b; k++) r[pn.shown[k].path] = true;
                pn.sel = r; pn.cursorIdx = i;
            } else {
                pn.selectOnly(pn.shown[i].path, i);
            }
            pn.reveal(i);
        }
        function gridCols() { return Math.max(1, gridView.cols); }
        function pageRows() {
            if (pn.viewMode === "grid") return Math.max(1, Math.floor(gridView.height / gridView.cellHeight)) * pn.gridCols();
            return Math.max(1, Math.floor(listView.height / pn.rowH) - 1);
        }
        function bandSelectList(y1, y2, base) {
            var stride = pn.rowH;
            var first = Math.max(0, Math.floor(y1 / stride));
            var last = Math.min(pn.shown.length - 1, Math.floor(y2 / stride));
            var s = Object.assign({}, base);
            var firstHit = -1, lastHit = -1;
            for (var i = first; i <= last; i++) {
                s[pn.shown[i].path] = true;
                if (firstHit < 0) firstHit = i;
                lastHit = i;
            }
            pn.sel = s;
            if (firstHit >= 0) { pn.anchorIdx = firstHit; pn.cursorIdx = lastHit; }
        }
        function bandSelectGrid(x1, y1, x2, y2, base) {
            var cw = gridView.cellWidth, ch = gridView.cellHeight, cols = pn.gridCols();
            var s = Object.assign({}, base);
            var firstHit = -1, lastHit = -1;
            for (var i = 0; i < pn.shown.length; i++) {
                var l = (i % cols) * cw + 4, t = Math.floor(i / cols) * ch + 4;
                if (x2 < l || x1 > l + cw - 8 || y2 < t || y1 > t + ch - 8) continue;
                s[pn.shown[i].path] = true;
                if (firstHit < 0) firstHit = i;
                lastHit = i;
            }
            pn.sel = s;
            if (firstHit >= 0) { pn.anchorIdx = firstHit; pn.cursorIdx = lastHit; }
        }
        function reveal(i) {
            if (pn.viewMode === "grid") { gridView.positionViewAtIndex(i, GridView.Contain); return; }
            listView.positionViewAtIndex(i, ListView.Contain);
        }
        function cursorItem() {
            var v = pn.viewMode === "grid" ? gridView : listView;
            var i = pn.cursorIdx >= 0 ? pn.cursorIdx : 0;
            return v.itemAtIndex ? v.itemAtIndex(i) : null;
        }
        function typeAhead(ch) {
            pn.typeBuf += ch;
            typeTimer.restart();
            var q = pn.typeBuf.toLowerCase();
            for (var i = 0; i < pn.shown.length; i++) {
                if (String(pn.shown[i].name).toLowerCase().indexOf(q) === 0) {
                    pn.selectOnly(pn.shown[i].path, i);
                    pn.reveal(i);
                    win.notice = qsTr("Jump to: %1").arg(pn.typeBuf);
                    return;
                }
            }
            win.notice = qsTr("Nothing starts with “%1”").arg(pn.typeBuf);
        }
        function clearFilter() { filterField.text = ""; pn.filter = ""; body.forceActiveFocus(); }

        // ── columns view (Miller) ────────────────────────────────────
        function loadCols() {
            if (pn.viewMode !== "columns" || pn.virtualView || !pn.currentPath.length || pn.currentPath.indexOf(":///") > 0) {
                pn.colChain = [];
                return;
            }
            var p = pn.currentPath;
            var base = (p === win.homePath || p.indexOf(win.homePath + "/") === 0) ? win.homePath : "/";
            var chain = [], cur = p;
            while (cur !== base && cur.length > base.length) {
                var par = win.parentOf(cur);
                chain.unshift({ "path": par, "next": cur });
                cur = par;
            }
            chain = chain.slice(-6);
            pn.colChain = chain.map(function (c) { return { "path": c.path, "next": c.next, "entries": pn.colCache[c.path] || null }; });
            var q = [];
            for (var i = 0; i < chain.length; i++) if (!pn.colCache[chain[i].path]) q.push(chain[i].path);
            pn.colQueue = q;
            pn.pumpCol();
        }
        function pumpCol() {
            if (colProc.running || !pn.colQueue.length) return;
            var path = pn.colQueue[0];
            pn.colQueue = pn.colQueue.slice(1);
            colProc.want = path;
            colProc.command = ["python3", win.io(), "list", path, win.showHidden ? "1" : "0"];
            colProc.running = true;
        }
        function colLeft() {
            if (!pn.currentPath.length || pn.currentPath === "/" || pn.virtualView) return;
            if (pn.currentPath === win.homePath) return;
            pn.up();
        }
        function colRight() {
            if (pn.selPaths.length !== 1) { if (pn.shown.length) pn.moveCursor(1, false); return; }
            var e = pn.entryOf(pn.selPaths[0]);
            if (e && e.dir) pn.go(e.path);
        }

        // ── search ───────────────────────────────────────────────────
        function startSearch() {
            if (pn.inTrash) return;
            if (!pn.searchMode) {
                pn.searchRoot = (pn.virtualView || !pn.currentPath.length) ? win.homePath : pn.currentPath;
                pn.searchMode = true;
            }
            filterField.inputItem.forceActiveFocus();
            filterField.inputItem.selectAll();
            if (filterField.text.trim().length >= 2) pn.runSearch();
        }
        function searchFor(q) {                       // scripted (harness / IPC): search for q here
            pn.startSearch();
            filterField.text = q;
            pn.filter = q;
            pn.runSearch();
        }
        function sinceEpoch() {
            var d = { "today": 1, "week": 7, "month": 31, "year": 366 }[pn.sWhen];
            if (!d) return 0;
            var now = new Date();
            if (pn.sWhen === "today") return Math.floor(new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000);
            return Math.floor(Date.now() / 1000) - d * 86400;
        }
        function runSearch() {
            var q = filterField.text.trim();
            searchProc.running = false;
            var filtered = pn.sType !== "any" || pn.sWhen !== "any";
            if (!pn.searchMode || (q.length < 2 && !filtered)) {
                pn.searching = false;
                if (pn.searchMode) { pn.entries = []; pn.searchNote = ""; }
                return;
            }
            pn.entries = [];
            pn.sel = ({});
            pn.anchorIdx = -1;
            pn.cursorIdx = -1;
            listView.contentY = 0;
            pn.searchNote = "";
            pn.searching = true;
            var root = pn.sScope === "home" ? win.homePath : pn.searchRoot;
            searchProc.command = ["python3", win.io(), "search", root, win.showHidden ? "1" : "0", q,
                                  JSON.stringify({ "type": pn.sType, "since": pn.sinceEpoch(), "contents": pn.sContents })];
            searchProc.running = true;
        }
        function searchLine(line) {
            var j;
            try { j = JSON.parse(String(line)); } catch (e) { return; }
            if (j.hits) pn.entries = pn.entries.concat(j.hits);
            if (j.done) {
                pn.searching = false;
                if (j.ok === false) pn.searchNote = j.error || "";
                else pn.searchNote = j.capped ? qsTr("First %1 results — narrow the search").arg(j.count)
                                    : (j.timeout ? qsTr("Stopped after a while — %1 results so far").arg(j.count)
                                                  : (j.count === 1 ? qsTr("1 result") : qsTr("%1 results").arg(j.count)));
                win.queueThumbs();
            }
        }
        function endSearch() {
            searchProc.running = false;
            searchDebounce.stop();
            pn.searching = false;
            pn.searchMode = false;
            pn.searchNote = "";
            pn.entries = [];
            if (filterField.text.length) filterField.text = "";
            pn.filter = "";
        }
        function exitSearch() {
            var back = pn.searchRoot;
            pn.endSearch();
            pn.go(back.length ? back : pn.currentPath, false);
            body.forceActiveFocus();
        }

        // ── path bar: edit + Tab completion ──────────────────────────
        function startPathEdit() {
            win.focusPane(pn);
            pn.pathEdit = true;
            pathInput.text = (pn.currentPath.length && pn.currentPath.indexOf(":///") < 0) ? win.tildify(pn.currentPath) : "~/";
            pathInput.forceActiveFocus();
            pathInput.selectAll();
            pn.completions = [];
        }
        function endPathEdit() { pn.pathEdit = false; pn.completions = []; body.forceActiveFocus(); }
        function submitPath(text) {
            var t = String(text || "").trim();
            win.runOp(["resolve", t, pn.currentPath], function (r) {
                if (!r.ok) { win.say(r.error || qsTr("That place does not exist")); return; }
                pn.endPathEdit();
                if (r.kind === "file") { pn.selectAfter = r.path; pn.go(r.parent); }
                else pn.go(r.path);
            });
        }
        function complete() {
            var t = pathInput.text;
            win.runOp(["complete", t, pn.currentPath], function (r) {
                if (!pn.pathEdit) return;
                if (r.completion && r.completion.length > t.length) {
                    pathInput.text = r.completion;
                    pathInput.cursorPosition = pathInput.text.length;
                }
                pn.completions = r.unique ? [] : (r.matches || []).slice(0, 10);
            });
        }

        // ── processes ────────────────────────────────────────────────
        Process {
            id: listProc
            running: false
            command: ["true"]
            onExited: function (code) { if (code !== 0 && code !== 15) console.warn("[Files] folder list exited code " + code); }
            stdout: StdioCollector {
                onStreamFinished: {
                    pn.listing = false;
                    try {
                        var j = JSON.parse(String(this.text));
                        if (j.ok === false && j.error) win.say(j.error);
                        pn.currentPath = j.path || pn.currentPath;
                        pn.crumb = j.label || pn.crumb;
                        pn.entries = j.entries || [];
                        pn.folderCount = j.folders || 0;
                        pn.fileCount = j.files || 0;
                        pn.hiddenCount = j.hiddenCount || 0;
                        pn.freeText = j.free || "";
                        pn.usedFrac = j.usedFrac !== undefined ? j.usedFrac : -1;
                        pn.writable = j.writable !== false;
                        var keep = {}, live = {};
                        for (var i = 0; i < pn.entries.length; i++) live[pn.entries[i].path] = true;
                        for (var p in pn.sel) if (live[p]) keep[p] = true;
                        if (pn.selAfterMany) {
                            keep = {};
                            for (var q in pn.selAfterMany) if (live[q]) keep[q] = true;
                            pn.selAfterMany = null;
                        }
                        if (pn.selectAfter.length && live[pn.selectAfter]) { keep = {}; keep[pn.selectAfter] = true; }
                        var revealPath = pn.selectAfter;
                        pn.selectAfter = "";
                        pn.sel = keep;
                        if (revealPath.length)
                            Qt.callLater(function () {
                                for (var k = 0; k < pn.shown.length; k++)
                                    if (pn.shown[k].path === revealPath) { pn.anchorIdx = k; pn.cursorIdx = k; pn.reveal(k); break; }
                            });
                        win.queueThumbs();
                        pn.loadCols();
                        if (pn.isActive) { win.infoKey = ""; win.selChanged(); }
                        win.tabs = win.tabs.slice();
                    } catch (e) { }
                }
            }
        }
        Process {
            id: searchProc
            running: false
            command: ["true"]
            stdout: SplitParser { onRead: function (data) { pn.searchLine(data); } }
            onExited: function (code) { if (pn.searching && code !== 0) pn.searching = false; }
        }
        Process {
            id: colProc
            property string want: ""
            running: false
            command: ["true"]
            onRunningChanged: if (!running) Qt.callLater(pn.pumpCol)
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        var j = JSON.parse(String(this.text));
                        var c = Object.assign({}, pn.colCache);
                        c[colProc.want] = pn.sorted(j.entries || []);
                        pn.colCache = c;
                        pn.colChain = pn.colChain.map(function (x) { return { "path": x.path, "next": x.next, "entries": c[x.path] || null }; });
                    } catch (e) { }
                    Qt.callLater(pn.pumpCol);
                }
            }
        }
        // Follow the folder: one inotifywait on the folder shown, only while visible; bursts settle.
        function rewatch() {
            dirWatch.running = false;
            if (!win.visible || !pn.visible || pn.currentPath.length === 0 || pn.currentPath.indexOf(":///") > 0) return;
            dirWatch.command = ["inotifywait", "-mq", "-e", "create,delete,moved_to,moved_from,close_write,attrib",
                                "--format", "%e", pn.currentPath];
            dirWatch.running = true;
        }
        onCurrentPathChanged: pn.rewatch()
        onVisibleChanged: pn.rewatch()
        Connections { target: win; function onVisibleChanged() { pn.rewatch(); } }
        Process {
            id: dirWatch
            running: false
            stdout: SplitParser { onRead: function (line) { dirSettle.restart(); } }
        }
        Timer {
            id: dirSettle
            interval: 450
            onTriggered: if (pn.visible && !pn.listing && !pn.searchMode) pn.refresh(); else if (pn.visible && pn.listing) dirSettle.restart()
        }
        Timer { id: searchDebounce; interval: 450; onTriggered: pn.runSearch() }
        Timer { id: typeTimer; interval: 900; onTriggered: pn.typeBuf = "" }

        // ════════ the pane's face ════════════════════════════════════
        Rectangle {
            visible: pn.isRight
            x: 0
            width: Theme.hair
            height: parent.height
            color: Theme.soften(Theme.lookSeam, Theme.aRule)
        }
        TapHandler {
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            gesturePolicy: TapHandler.DragThreshold
            grabPermissions: PointerHandler.TakeOverForbidden
            onPressedChanged: if (pressed) win.focusPane(pn)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: pn.isRight ? Theme.s4 : 0
            spacing: Theme.s3

            // ── location: breadcrumbs (click / drop / right-click), edit, filter ──
            Item {
                id: locRow
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                SmoothRect {
                    anchors.left: parent.left
                    anchors.right: filterField.left
                    anchors.rightMargin: Theme.s3
                    height: parent.height
                    radius: Theme.r2
                    color: pn.pathEdit ? Theme.soften(Theme.void_, 0.55) : Theme.soften(Theme.void_, 0.30)
                    border.width: Theme.hair
                    border.color: Theme.soften(pn.isActive && win.split ? Theme.accent : Theme.lookSeam,
                                               pn.pathEdit || (pn.isActive && win.split) ? 0.85 : Theme.aRule)
                }
                // empty crumb space: click to type a path
                MouseArea {
                    anchors.left: parent.left
                    anchors.right: filterField.left
                    anchors.rightMargin: Theme.s3
                    height: parent.height
                    visible: !pn.pathEdit
                    cursorShape: Qt.IBeamCursor
                    onClicked: pn.startPathEdit()
                }
                Flickable {
                    id: crumbFlick
                    visible: !pn.pathEdit
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.s2
                    anchors.right: filterField.left
                    anchors.rightMargin: Theme.s3 + Theme.s2
                    height: parent.height
                    clip: true
                    interactive: false
                    contentWidth: crumbRow.width
                    contentX: Math.max(0, contentWidth - width)
                    Row {
                        id: crumbRow
                        height: crumbFlick.height
                        spacing: 0
                        Repeater {
                            model: pn.crumbs
                            delegate: Item {
                                id: crumbItem
                                required property var modelData
                                required property int index
                                readonly property bool last: crumbItem.index === pn.crumbs.length - 1
                                height: crumbRow.height
                                width: crumbChev.width + crumbBody.width
                                SetGlyph {
                                    id: crumbChev
                                    visible: crumbItem.index > 0
                                    width: visible ? 14 : 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "chev"
                                    size: 12
                                    color: Theme.textDim
                                }
                                Item {
                                    id: crumbBody
                                    x: crumbChev.width
                                    height: 28
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: crumbLabel.implicitWidth + (crumbIcon.visible ? 22 : 0) + 2 * Theme.s3
                                    SmoothRect {
                                        anchors.fill: parent
                                        radius: Theme.r1
                                        color: crumbDrop.containsDrag ? Theme.soften(Theme.accent, 0.30)
                                               : (crumbItem.last ? Theme.soften(Theme.accent, 0.12) : "transparent")
                                        border.width: crumbDrop.containsDrag ? Theme.hair : 0
                                        border.color: Theme.soften(Theme.accent, 0.9)
                                    }
                                    HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: crumbHov.hovered && !crumbItem.last }
                                    SetGlyph {
                                        id: crumbIcon
                                        visible: !!crumbItem.modelData.icon
                                        x: Theme.s3
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: crumbItem.modelData.icon || "folder"
                                        size: 14
                                        color: crumbItem.last ? Theme.text : Theme.textMuted
                                    }
                                    Text {
                                        id: crumbLabel
                                        x: Theme.s3 + (crumbIcon.visible ? 22 : 0)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: crumbItem.modelData.label
                                        color: crumbItem.last ? Theme.text : Theme.textMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        font.weight: crumbItem.last ? Font.DemiBold : Font.Normal
                                        renderType: Theme.textCrisp
                                    }
                                    HoverHandler { id: crumbHov; cursorShape: Qt.PointingHandCursor }
                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                        onClicked: function (m) {
                                            win.focusPane(pn);
                                            if (m.button === Qt.RightButton)
                                                win.openMenuAt(crumbBody, Qt.point(m.x, m.y), win.crumbEntries(pn, crumbItem.modelData.path), crumbItem.modelData.label);
                                            else if (m.button === Qt.MiddleButton) win.newTab(crumbItem.modelData.path);
                                            else if (!crumbItem.last || pn.searchMode) pn.go(crumbItem.modelData.path);
                                            else pn.startPathEdit();
                                        }
                                    }
                                    DropArea {
                                        id: crumbDrop
                                        anchors.fill: parent
                                        enabled: crumbItem.modelData.path.indexOf(":///") < 0
                                        onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                                        onDropped: function (drop) { win.dropUrls(drop, crumbItem.modelData.path); }
                                    }
                                }
                            }
                        }
                        Text {
                            visible: pn.searchMode
                            height: crumbRow.height
                            leftPadding: Theme.s3
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("· search")
                            color: Theme.accent
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }
                }
                TextInput {
                    id: pathInput
                    visible: pn.pathEdit
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.s5
                    anchors.right: filterField.left
                    anchors.rightMargin: Theme.s3 + Theme.s5
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.text
                    selectionColor: Theme.soften(Theme.accent, 0.45)
                    selectedTextColor: Theme.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                    clip: true
                    selectByMouse: true
                    onAccepted: pn.submitPath(text)
                    onTextEdited: pn.completions = []
                    onActiveFocusChanged: if (!activeFocus && pn.pathEdit) pn.endPathEdit()
                    Keys.onEscapePressed: pn.endPathEdit()
                    Keys.onTabPressed: function (e) { pn.complete(); e.accepted = true; }
                }
                SetField {
                    id: filterField
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: pn.wide ? 220 : 150
                    placeholder: pn.searchMode ? qsTr("Search %1…").arg(pn.sScope === "home" ? qsTr("Home") : win.baseName(pn.searchRoot) || "/")
                                               : qsTr("Filter")
                    onEdited: function (t) {
                        pn.filter = t;
                        if (pn.searchMode) searchDebounce.restart();
                    }
                    inputItem.Keys.onEscapePressed: {
                        if (pn.searchMode) { pn.exitSearch(); return; }
                        pn.clearFilter();
                    }
                    inputItem.Keys.onDownPressed: body.forceActiveFocus()
                    inputItem.Keys.onReturnPressed: {
                        if (pn.searchMode) { searchDebounce.stop(); pn.runSearch(); }
                        body.forceActiveFocus();
                    }
                    inputItem.onActiveFocusChanged: if (inputItem.activeFocus) win.focusPane(pn)
                }
                // completions under the path field
                Rectangle {
                    visible: pn.pathEdit && pn.completions.length > 0
                    z: 50
                    anchors.top: parent.bottom
                    anchors.topMargin: Theme.s2
                    x: Theme.s4
                    width: Math.min(360, parent.width - 2 * Theme.s4)
                    height: compCol.height + 2 * Theme.s2
                    radius: Theme.r2
                    color: Theme.elevated
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.lookSeam, 0.8)
                    Column {
                        id: compCol
                        x: Theme.s2; y: Theme.s2
                        width: parent.width - 2 * Theme.s2
                        Repeater {
                            model: pn.completions
                            delegate: Item {
                                id: compRow
                                required property var modelData
                                width: compCol.width
                                height: 28
                                HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: compHov.hovered }
                                Text {
                                    x: Theme.s3
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: compRow.modelData
                                    color: Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                                HoverHandler { id: compHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    onTapped: {
                                        var t = pathInput.text;
                                        var cut = t.lastIndexOf("/");
                                        pathInput.text = t.substring(0, cut + 1) + compRow.modelData;
                                        pathInput.forceActiveFocus();
                                        pathInput.cursorPosition = pathInput.text.length;
                                        pn.completions = [];
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── search filters ───────────────────────────────────────
            Flow {
                visible: pn.searchMode
                Layout.fillWidth: true
                spacing: Theme.s3
                AppSeg {
                    small: true
                    options: [{ value: "here", label: qsTr("This folder") }, { value: "home", label: qsTr("Home") }]
                    value: pn.sScope
                    onSelected: function (v) { pn.sScope = v; pn.runSearch(); }
                }
                AppSeg {
                    small: true
                    options: [{ value: "any", label: qsTr("Any kind") }, { value: "folder", label: qsTr("Folders") },
                              { value: "image", label: qsTr("Pictures") }, { value: "doc", label: qsTr("Documents") },
                              { value: "audio", label: qsTr("Music") }, { value: "video", label: qsTr("Videos") },
                              { value: "archive", label: qsTr("Archives") }, { value: "code", label: qsTr("Code") }]
                    value: pn.sType
                    onSelected: function (v) { pn.sType = v; pn.runSearch(); }
                }
                AppSeg {
                    small: true
                    options: [{ value: "any", label: qsTr("Any time") }, { value: "today", label: qsTr("Today") },
                              { value: "week", label: qsTr("7 days") }, { value: "month", label: qsTr("30 days") },
                              { value: "year", label: qsTr("Year") }]
                    value: pn.sWhen
                    onSelected: function (v) { pn.sWhen = v; pn.runSearch(); }
                }
                AppGhost {
                    compact: true
                    icon: "doc"
                    mark: qsTr("Search inside files")
                    on: pn.sContents
                    checked: pn.sContents
                    onTapped: { pn.sContents = !pn.sContents; pn.runSearch(); }
                }
            }

            // ── the well: columns / list / grid ──────────────────────
            Item {
                id: well
                Layout.fillWidth: true
                Layout.fillHeight: true
                SmoothRect {
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.void_, 0.34)
                    border.width: Theme.hair
                    border.color: Theme.soften(pn.isActive && win.split ? Theme.accent : Theme.text, pn.isActive && win.split ? 0.45 : Theme.aWash)
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.hair
                    spacing: 0

                    // ancestor columns (Miller)
                    Flickable {
                        id: colFlick
                        visible: pn.viewMode === "columns" && pn.colChain.length > 0
                        Layout.fillHeight: true
                        // whole columns only: never a sliver of a half-scrolled one
                        Layout.preferredWidth: Math.min(pn.colChain.length,
                                                        Math.max(1, Math.floor((well.width - 260 - (previewCol.visible ? 240 : 0)) / 200))) * 200
                        clip: true
                        contentWidth: colRow.width
                        contentHeight: height
                        flickableDirection: Flickable.HorizontalFlick
                        boundsBehavior: Flickable.StopAtBounds
                        contentX: Math.max(0, contentWidth - width)
                        Row {
                            id: colRow
                            height: colFlick.height
                            Repeater {
                                model: pn.colChain
                                delegate: Item {
                                    id: colItem
                                    required property var modelData
                                    width: 200
                                    height: colRow.height
                                    Rectangle {
                                        anchors.right: parent.right
                                        width: Theme.hair
                                        height: parent.height
                                        color: Theme.soften(Theme.lookSeam, Theme.aRule)
                                    }
                                    Text {
                                        visible: colItem.modelData.entries === null
                                        anchors.centerIn: parent
                                        text: qsTr("Reading…")
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        renderType: Theme.textCrisp
                                    }
                                    ListView {
                                        id: colList
                                        anchors.fill: parent
                                        anchors.margins: Theme.s2
                                        anchors.rightMargin: Theme.s2 + Theme.hair
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: colItem.modelData.entries || []
                                        Component.onCompleted: {
                                            var es = colItem.modelData.entries || [];
                                            for (var i = 0; i < es.length; i++) if (es[i].path === colItem.modelData.next) { colList.positionViewAtIndex(i, ListView.Center); break; }
                                        }
                                        delegate: Item {
                                            id: colRowItem
                                            required property var modelData
                                            readonly property bool onPath: colRowItem.modelData.path === colItem.modelData.next
                                            width: colList.width
                                            height: 30
                                            SmoothRect {
                                                anchors.fill: parent
                                                radius: Theme.r1
                                                color: colRowDrop.containsDrag ? Theme.soften(Theme.accent, 0.30)
                                                       : (colRowItem.onPath ? Theme.soften(Theme.accent, 0.16) : "transparent")
                                            }
                                            HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: colRowHov.hovered && !colRowItem.onPath }
                                            SetGlyph {
                                                id: colGlyph
                                                x: Theme.s3
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: win.glyphName(colRowItem.modelData)
                                                size: 14
                                                color: colRowItem.modelData.dir ? Theme.accent : Theme.textMuted
                                            }
                                            Text {
                                                anchors.left: colGlyph.right
                                                anchors.leftMargin: Theme.s3
                                                anchors.right: colChevron.left
                                                anchors.rightMargin: Theme.s2
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: colRowItem.modelData.name
                                                color: colRowItem.onPath ? Theme.text : Theme.textMuted
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tCaption
                                                font.weight: colRowItem.onPath ? Font.DemiBold : Font.Normal
                                                elide: Text.ElideRight
                                                renderType: Theme.textCrisp
                                            }
                                            SetGlyph {
                                                id: colChevron
                                                visible: colRowItem.modelData.dir
                                                anchors.right: parent.right
                                                anchors.rightMargin: Theme.s3
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: "chev"
                                                size: 12
                                                color: Theme.textDim
                                            }
                                            HoverHandler { id: colRowHov; cursorShape: Qt.PointingHandCursor }
                                            MouseArea {
                                                anchors.fill: parent
                                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                                onClicked: function (m) {
                                                    var e = colRowItem.modelData;
                                                    if (m.button === Qt.MiddleButton && e.dir) { win.newTab(e.path); return; }
                                                    if (e.dir) pn.go(e.path);
                                                    else pn.showInFolder(e.path);
                                                }
                                                onDoubleClicked: { if (!colRowItem.modelData.dir && !win.pickMode) win.runOp(["open", colRowItem.modelData.path], null); }
                                            }
                                            DropArea {
                                                id: colRowDrop
                                                anchors.fill: parent
                                                enabled: colRowItem.modelData.dir
                                                onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                                                onDropped: function (drop) { win.dropUrls(drop, colRowItem.modelData.path); }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // the current folder: list (details) / grid / the current column
                    Item {
                        id: mainArea
                        Layout.fillHeight: true
                        Layout.fillWidth: !(pn.viewMode === "columns" && previewCol.visible)
                        Layout.preferredWidth: pn.viewMode === "columns" ? 260 : 400
                        Layout.minimumWidth: 200

                        // column header (list view): click to sort, again to reverse
                        Item {
                            id: header
                            visible: pn.viewMode === "list"
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: visible ? 30 : 0
                            Rectangle {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                height: Theme.hair
                                color: Theme.soften(Theme.lookSeam, Theme.aRule)
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s4 + 28 + Theme.s4
                                anchors.rightMargin: Theme.s5
                                spacing: Theme.s4
                                HeadCell { pane: pn; label: qsTr("Name"); key: "name"; Layout.fillWidth: true }
                                HeadCell {
                                    pane: pn
                                    visible: pn.showWhere
                                    label: pn.inTrash ? qsTr("Original location") : qsTr("Location")
                                    key: ""
                                    Layout.preferredWidth: 190
                                }
                                HeadCell { pane: pn; visible: pn.showSize; label: qsTr("Size"); key: "size"; Layout.preferredWidth: 84; alignRight: true }
                                HeadCell { pane: pn; visible: pn.wide; label: qsTr("Kind"); key: "type"; Layout.preferredWidth: 112; Layout.leftMargin: Theme.s5 }
                                HeadCell {
                                    pane: pn
                                    visible: pn.showDate
                                    label: pn.inTrash ? qsTr("Deleted") : (pn.inRecent ? qsTr("Last used") : qsTr("Modified"))
                                    key: "date"
                                    Layout.preferredWidth: 128
                                    alignRight: true
                                }
                            }
                        }

                        ListView {
                            id: listView
                            anchors.top: header.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: Theme.s2
                            visible: pn.viewMode !== "grid"
                            clip: true
                            cacheBuffer: 400
                            spacing: 0
                            model: pn.viewMode === "grid" ? [] : pn.shown
                            interactive: false              // a press-and-drag on a row is a FILE drag
                            boundsBehavior: Flickable.StopAtBounds

                            WheelHandler {
                                target: null
                                onWheel: function (ev) {
                                    if (ev.modifiers & Qt.ControlModifier) {
                                        pn.setZoom(pn.zoom + (ev.angleDelta.y > 0 ? 1 : -1));
                                        return;
                                    }
                                    var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                                    var maxY = Math.max(0, listView.contentHeight - listView.height);
                                    listView.contentY = Math.max(0, Math.min(maxY, listView.contentY - dy));
                                }
                            }
                            // Empty space: click clears, a drag draws a band, right-click is the folder menu,
                            // the mouse's back / forward buttons step through history.
                            MouseArea {
                                id: listBg
                                // UNDER the rows (the grid's gridBg has always had this). Without it this area sat
                                // on top of every row and took the press, so a press-and-move on a file drew a
                                // selection band instead of dragging the file (owner 2026-12-01: "trying to drag a
                                // file, it doesn't seem to be working"; reproduced with a real pointer in the fence).
                                z: -1
                                width: listView.width
                                height: Math.max(listView.height, listView.contentHeight)
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton | Qt.ForwardButton
                                property real ax: 0
                                property real ay: 0
                                property real bx: 0
                                property real by: 0
                                property bool banding: false
                                property var base: ({})
                                onPressed: function (mouse) {
                                    win.focusPane(pn);
                                    body.forceActiveFocus();
                                    if (mouse.button === Qt.BackButton) { pn.back(); return; }
                                    if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                                    var held = (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
                                    if (!held) pn.sel = ({});
                                    if (mouse.button === Qt.RightButton) { win.openViewMenu(pn, listBg, Qt.point(mouse.x, mouse.y)); return; }
                                    listBg.base = held ? Object.assign({}, pn.sel) : ({});
                                    listBg.ax = listBg.bx = mouse.x;
                                    listBg.ay = listBg.by = mouse.y;
                                    listBg.banding = false;
                                }
                                onPositionChanged: function (mouse) {
                                    if (!(mouse.buttons & Qt.LeftButton) || win.pickMode) return;
                                    listBg.bx = Math.max(0, Math.min(listView.width, mouse.x));
                                    listBg.by = Math.max(0, Math.min(listBg.height, mouse.y));
                                    if (!listBg.banding && (Math.abs(listBg.bx - listBg.ax) > 4 || Math.abs(listBg.by - listBg.ay) > 4))
                                        listBg.banding = true;
                                    if (listBg.banding)
                                        pn.bandSelectList(Math.min(listBg.ay, listBg.by), Math.max(listBg.ay, listBg.by), listBg.base);
                                }
                                onReleased: listBg.banding = false
                                onCanceled: listBg.banding = false
                            }
                            Rectangle {
                                z: 20
                                visible: listBg.banding
                                x: Math.min(listBg.ax, listBg.bx)
                                y: Math.min(listBg.ay, listBg.by)
                                width: Math.abs(listBg.bx - listBg.ax)
                                height: Math.abs(listBg.by - listBg.ay)
                                color: Theme.soften(Theme.accent, 0.16)
                                border.width: Theme.hair
                                border.color: Theme.soften(Theme.accent, 0.85)
                            }

                            delegate: Item {
                                id: rowItem
                                required property var modelData
                                required property int index
                                width: listView.width
                                height: pn.rowH
                                readonly property bool chosen: pn.isSel(rowItem.modelData.path) || (win.pickMode && win.isPicked(rowItem.modelData.path))
                                readonly property string thumbSrc: win.thumbFor(rowItem.modelData)
                                readonly property bool compact: pn.viewMode === "columns"
                                opacity: win.isCut(rowItem.modelData.path) ? 0.5 : 1
                                Accessible.role: Accessible.ListItem
                                Accessible.name: rowItem.modelData.name + ((rowItem.modelData.dir) ? ", " + qsTr("folder") : "")
                                Accessible.selectable: true
                                Accessible.selected: rowItem.chosen
                                Accessible.focusable: true
                                SmoothRect {
                                    anchors.fill: parent
                                    anchors.topMargin: 1
                                    anchors.bottomMargin: 1
                                    radius: Theme.r1
                                    color: rowItem.chosen || rowDrop.containsDrag ? Theme.soften(Theme.accent, pn.isActive ? 0.22 : 0.12) : "transparent"
                                    border.width: rowItem.chosen || rowDrop.containsDrag ? Theme.hair : 0
                                    border.color: Theme.soften(rowDrop.containsDrag ? Theme.accent : Theme.lookSeam, 0.8)
                                }
                                SmoothRect {
                                    visible: pn.isActive && rowItem.index === pn.cursorIdx && !rowItem.chosen && body.activeFocus
                                    anchors.fill: parent
                                    anchors.topMargin: 1
                                    anchors.bottomMargin: 1
                                    radius: Theme.r1
                                    color: "transparent"
                                    border.width: Theme.hair
                                    border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                                }
                                HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: rowHov.hovered && !rowItem.chosen }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s5
                                    spacing: Theme.s4
                                    Item {
                                        Layout.preferredWidth: 28
                                        Layout.preferredHeight: Math.min(28, pn.rowH - 6)
                                        SetGlyph {
                                            anchors.centerIn: parent
                                            visible: !rowThumb.visible
                                            name: win.glyphName(rowItem.modelData)
                                            size: pn.rowH >= 44 ? 20 : 16
                                            color: rowItem.modelData.dir ? Theme.accent : (rowItem.modelData.hidden ? Theme.textDim : Theme.textMuted)
                                        }
                                        Image {
                                            id: rowThumb
                                            anchors.fill: parent
                                            visible: pn.rowH >= 36 && rowItem.thumbSrc.length > 0 && status === Image.Ready
                                            source: rowItem.thumbSrc.length && pn.rowH >= 36 ? "file://" + rowItem.thumbSrc : ""
                                            sourceSize.width: 64
                                            sourceSize.height: 64
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            smooth: true
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 96
                                        text: rowItem.modelData.name
                                        color: rowItem.modelData.hidden ? Theme.textMuted : Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        font.weight: rowItem.chosen ? Font.Medium : Font.Normal
                                        elide: Text.ElideMiddle
                                        renderType: Theme.textCrisp
                                    }
                                    SetGlyph {
                                        visible: !!rowItem.modelData.starred
                                        name: "star"
                                        size: 12
                                        color: Theme.accent
                                    }
                                    SetGlyph {
                                        visible: !!rowItem.modelData.link && !rowItem.compact
                                        name: "share"
                                        size: 12
                                        color: Theme.textDim
                                    }
                                    Text {
                                        visible: rowItem.modelData.via === "contents" && !rowItem.compact
                                        text: qsTr("text match")
                                        color: Theme.accent
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        visible: pn.showWhere && !rowItem.compact
                                        Layout.preferredWidth: 190
                                        text: pn.inTrash ? win.tildify(rowItem.modelData.orig || "") : (rowItem.modelData.where || "")
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideMiddle
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        visible: !rowItem.compact && pn.showSize
                                        Layout.preferredWidth: 84
                                        horizontalAlignment: Text.AlignRight
                                        text: rowItem.modelData.sizeText || ""
                                        color: Theme.textDim
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        visible: pn.wide && !rowItem.compact
                                        Layout.preferredWidth: 112
                                        Layout.leftMargin: Theme.s5
                                        text: win.kindText(rowItem.modelData)
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        elide: Text.ElideRight
                                        renderType: Theme.textCrisp
                                    }
                                    Text {
                                        visible: !rowItem.compact && pn.showDate
                                        Layout.preferredWidth: 128
                                        horizontalAlignment: Text.AlignRight
                                        text: rowItem.modelData.mtimeText || ""
                                        color: Theme.textDim
                                        font.family: Theme.fNum
                                        font.pixelSize: Theme.tCaption
                                        font.features: ({ "tnum": 1 })
                                        renderType: Theme.textCrisp
                                    }
                                    SetGlyph {
                                        visible: rowItem.compact && rowItem.modelData.dir
                                        name: "chev"
                                        size: 12
                                        color: Theme.textDim
                                    }
                                }
                                HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                                // dragged OUT through the pane's one drag source (paneDrag, in Pane)
                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                                    drag.target: pn.inTrash ? null : paneDrag
                                    drag.threshold: 10
                                    drag.onActiveChanged: if (rowMouse.drag.active) pn.startFileDrag(
                                        rowItem.chosen && !win.pickMode ? pn.selPaths : [rowItem.modelData.path],
                                        rowItem.thumbSrc.length ? "file://" + rowItem.thumbSrc
                                            : Quickshell.iconPath(rowItem.modelData.dir ? "folder" : "text-x-generic", true))
                                    onPressed: function (mouse) {
                                        win.focusPane(pn);
                                        body.forceActiveFocus();
                                        if (mouse.button === Qt.BackButton) { pn.back(); return; }
                                        if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                                        if (win.pickMode || mouse.button !== Qt.LeftButton) return;
                                        if (!rowItem.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                            pn.selectOnly(rowItem.modelData.path, rowItem.index);
                                    }
                                    onClicked: function (mouse) {
                                        if (mouse.button === Qt.MiddleButton) {
                                            if (rowItem.modelData.dir && !pn.inTrash) win.newTab(rowItem.modelData.path, false);
                                            return;
                                        }
                                        if (mouse.button === Qt.RightButton) {
                                            if (win.pickMode) return;
                                            if (!rowItem.chosen) pn.selectOnly(rowItem.modelData.path, rowItem.index);
                                            win.openFileContext(pn, rowItem, rowItem.modelData.path, rowItem.modelData.dir,
                                                                Qt.point(mouse.x, mouse.y),
                                                                pn.selPaths.length > 1 ? qsTr("%1 items").arg(pn.selPaths.length) : rowItem.modelData.name);
                                            return;
                                        }
                                        if (mouse.button !== Qt.LeftButton) return;
                                        if (win.pickMode) { win.openEntry(pn, rowItem.modelData); return; }
                                        pn.clickRow(rowItem.index, rowItem.modelData, mouse.modifiers);
                                        if (rowItem.compact && rowItem.modelData.dir && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                            colOpen.restart();
                                    }
                                    onDoubleClicked: function (mouse) {
                                        if (mouse.button !== Qt.LeftButton) return;
                                        colOpen.stop();
                                        if (win.pickMode) { win.pickDouble(pn, rowItem.modelData); return; }
                                        win.openEntry(pn, rowItem.modelData);
                                    }
                                }
                                // columns view: a single click on a folder opens its column (after the double-click window)
                                Timer { id: colOpen; interval: 260; onTriggered: pn.go(rowItem.modelData.path) }
                                DropArea {
                                    id: rowDrop
                                    anchors.fill: parent
                                    enabled: rowItem.modelData.dir && !pn.virtualView
                                    onEntered: function (drag) {
                                        if (!drag.hasUrls || (win.ownDrag && rowItem.chosen)) { drag.accepted = false; return; }
                                        spring.restart();
                                    }
                                    onExited: spring.stop()
                                    onDropped: function (drop) { spring.stop(); win.dropUrls(drop, rowItem.modelData.path); }
                                }
                                // spring-loaded folder: hold a drag over it and it opens
                                Timer { id: spring; interval: 1100; onTriggered: if (rowDrop.containsDrag) pn.go(rowItem.modelData.path) }
                            }
                        }
                        // Drop on the empty part of the list = into the folder shown (from another pane or app).
                        DropArea {
                            anchors.fill: parent
                            z: -1
                            enabled: !pn.virtualView && pn.currentPath.length > 0
                            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                            onDropped: function (drop) {
                                if (win.ownDrag && win.dragPane === pn && win.dragFrom === pn.currentPath) return;   // dropped back where it came from
                                win.dropUrls(drop, pn.currentPath);
                            }
                        }

                        // ── grid (thumbnails) ────────────────────────
                        GridView {
                            id: gridView
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            visible: pn.viewMode === "grid"
                            clip: true
                            interactive: false
                            boundsBehavior: Flickable.StopAtBounds
                            readonly property int cols: Math.max(1, Math.floor(width / pn.cellBase))
                            cellWidth: Math.floor(width / cols)
                            cellHeight: pn.cellBase + 30
                            model: pn.viewMode === "grid" ? pn.shown : []
                            WheelHandler {
                                target: null
                                onWheel: function (ev) {
                                    if (ev.modifiers & Qt.ControlModifier) { pn.setZoom(pn.zoom + (ev.angleDelta.y > 0 ? 1 : -1)); return; }
                                    var dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 66;
                                    var maxY = Math.max(0, gridView.contentHeight - gridView.height);
                                    gridView.contentY = Math.max(0, Math.min(maxY, gridView.contentY - dy));
                                }
                            }
                            MouseArea {
                                id: gridBg
                                z: -1
                                width: gridView.width
                                height: Math.max(gridView.height, gridView.contentHeight)
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.BackButton | Qt.ForwardButton
                                property real ax: 0
                                property real ay: 0
                                property real bx: 0
                                property real by: 0
                                property bool banding: false
                                property var base: ({})
                                onPressed: function (mouse) {
                                    win.focusPane(pn);
                                    body.forceActiveFocus();
                                    if (mouse.button === Qt.BackButton) { pn.back(); return; }
                                    if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                                    var held = (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) !== 0;
                                    if (!held) pn.sel = ({});
                                    if (mouse.button === Qt.RightButton) { win.openViewMenu(pn, gridBg, Qt.point(mouse.x, mouse.y)); return; }
                                    gridBg.base = held ? Object.assign({}, pn.sel) : ({});
                                    gridBg.ax = gridBg.bx = mouse.x;
                                    gridBg.ay = gridBg.by = mouse.y;
                                    gridBg.banding = false;
                                }
                                onPositionChanged: function (mouse) {
                                    if (!(mouse.buttons & Qt.LeftButton) || win.pickMode) return;
                                    gridBg.bx = Math.max(0, Math.min(gridView.width, mouse.x));
                                    gridBg.by = Math.max(0, Math.min(gridBg.height, mouse.y));
                                    if (!gridBg.banding && (Math.abs(gridBg.bx - gridBg.ax) > 4 || Math.abs(gridBg.by - gridBg.ay) > 4))
                                        gridBg.banding = true;
                                    if (gridBg.banding)
                                        pn.bandSelectGrid(Math.min(gridBg.ax, gridBg.bx), Math.min(gridBg.ay, gridBg.by),
                                                          Math.max(gridBg.ax, gridBg.bx), Math.max(gridBg.ay, gridBg.by), gridBg.base);
                                }
                                onReleased: gridBg.banding = false
                                onCanceled: gridBg.banding = false
                            }
                            Rectangle {
                                z: 20
                                visible: gridBg.banding
                                x: Math.min(gridBg.ax, gridBg.bx)
                                y: Math.min(gridBg.ay, gridBg.by)
                                width: Math.abs(gridBg.bx - gridBg.ax)
                                height: Math.abs(gridBg.by - gridBg.ay)
                                color: Theme.soften(Theme.accent, 0.16)
                                border.width: Theme.hair
                                border.color: Theme.soften(Theme.accent, 0.85)
                            }
                            delegate: Item {
                                id: cell
                                required property var modelData
                                required property int index
                                width: gridView.cellWidth
                                height: gridView.cellHeight
                                readonly property bool chosen: pn.isSel(cell.modelData.path) || (win.pickMode && win.isPicked(cell.modelData.path))
                                readonly property string thumbSrc: win.thumbFor(cell.modelData)
                                readonly property int tile: pn.cellBase - 28
                                opacity: win.isCut(cell.modelData.path) ? 0.5 : 1
                                Accessible.role: Accessible.ListItem
                                Accessible.name: cell.modelData.name + ((cell.modelData.dir) ? ", " + qsTr("folder") : "")
                                Accessible.selectable: true
                                Accessible.selected: cell.chosen
                                Accessible.focusable: true
                                SmoothRect {
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    radius: Theme.r2
                                    color: cell.chosen || cellDrop.containsDrag ? Theme.soften(Theme.accent, pn.isActive ? 0.22 : 0.12) : "transparent"
                                    border.width: cell.chosen || cellDrop.containsDrag || (pn.isActive && cell.index === pn.cursorIdx && body.activeFocus) ? Theme.hair : 0
                                    border.color: cell.chosen || cellDrop.containsDrag ? Theme.soften(Theme.lookSeam, 0.8)
                                                  : Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                                }
                                HoverWash { anchors.fill: parent; anchors.margins: 4; radius: Theme.r2; hovered: cellHov.hovered && !cell.chosen }
                                Item {
                                    id: tileBox
                                    width: cell.tile
                                    height: cell.tile
                                    x: Math.round((cell.width - width) / 2)
                                    y: Theme.s3
                                    SetGlyph {
                                        anchors.centerIn: parent
                                        visible: !cellThumb.visible
                                        name: win.glyphName(cell.modelData)
                                        size: Math.round(cell.tile * 0.62)
                                        color: cell.modelData.dir ? Theme.accent : Theme.textMuted
                                    }
                                    Image {
                                        id: cellThumb
                                        anchors.fill: parent
                                        anchors.margins: 2
                                        visible: cell.thumbSrc.length > 0 && status === Image.Ready
                                        source: cell.thumbSrc.length ? "file://" + cell.thumbSrc : ""
                                        sourceSize.width: 256
                                        sourceSize.height: 256
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        smooth: true
                                    }
                                    SetGlyph {
                                        visible: !!cell.modelData.starred
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        name: "star"
                                        size: 12
                                        color: Theme.accent
                                    }
                                }
                                Text {
                                    anchors.top: tileBox.bottom
                                    anchors.topMargin: Theme.s2
                                    x: Theme.s3
                                    width: cell.width - 2 * Theme.s3
                                    text: cell.modelData.name
                                    color: cell.modelData.hidden ? Theme.textMuted : Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                }
                                HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }
                                // dragged OUT through the pane's one drag source (paneDrag, in Pane)
                                MouseArea {
                                    id: cellMouse
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                                    drag.target: pn.inTrash ? null : paneDrag
                                    drag.threshold: 10
                                    drag.onActiveChanged: if (cellMouse.drag.active) pn.startFileDrag(
                                        cell.chosen && !win.pickMode ? pn.selPaths : [cell.modelData.path],
                                        cell.thumbSrc.length ? "file://" + cell.thumbSrc
                                            : Quickshell.iconPath(cell.modelData.dir ? "folder" : "text-x-generic", true))
                                    onPressed: function (mouse) {
                                        win.focusPane(pn);
                                        body.forceActiveFocus();
                                        if (mouse.button === Qt.BackButton) { pn.back(); return; }
                                        if (mouse.button === Qt.ForwardButton) { pn.forward(); return; }
                                        if (win.pickMode || mouse.button !== Qt.LeftButton) return;
                                        if (!cell.chosen && !(mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                                            pn.selectOnly(cell.modelData.path, cell.index);
                                    }
                                    onClicked: function (mouse) {
                                        if (mouse.button === Qt.MiddleButton) {
                                            if (cell.modelData.dir && !pn.inTrash) win.newTab(cell.modelData.path, false);
                                            return;
                                        }
                                        if (mouse.button === Qt.RightButton) {
                                            if (win.pickMode) return;
                                            if (!cell.chosen) pn.selectOnly(cell.modelData.path, cell.index);
                                            win.openFileContext(pn, cell, cell.modelData.path, cell.modelData.dir, Qt.point(mouse.x, mouse.y),
                                                                pn.selPaths.length > 1 ? qsTr("%1 items").arg(pn.selPaths.length) : cell.modelData.name);
                                            return;
                                        }
                                        if (mouse.button !== Qt.LeftButton) return;
                                        if (win.pickMode) { win.openEntry(pn, cell.modelData); return; }
                                        pn.clickRow(cell.index, cell.modelData, mouse.modifiers);
                                    }
                                    onDoubleClicked: function (mouse) {
                                        if (mouse.button !== Qt.LeftButton) return;
                                        if (win.pickMode) { win.pickDouble(pn, cell.modelData); return; }
                                        win.openEntry(pn, cell.modelData);
                                    }
                                }
                                DropArea {
                                    id: cellDrop
                                    anchors.fill: parent
                                    enabled: cell.modelData.dir && !pn.virtualView
                                    onEntered: function (drag) {
                                        if (!drag.hasUrls || (win.ownDrag && cell.chosen)) { drag.accepted = false; return; }
                                        cellSpring.restart();
                                    }
                                    onExited: cellSpring.stop()
                                    onDropped: function (drop) { cellSpring.stop(); win.dropUrls(drop, cell.modelData.path); }
                                }
                                Timer { id: cellSpring; interval: 1100; onTriggered: if (cellDrop.containsDrag) pn.go(cell.modelData.path) }
                            }
                        }

                        SetEmpty {
                            anchors.fill: parent
                            visible: !pn.listing && pn.shown.length === 0
                                     && (!pn.searchMode || pn.searching || pn.searchNote.length > 0)
                            icon: pn.searchMode ? "search" : (pn.inTrash ? "trash" : (pn.inRecent ? "clock" : (pn.inStarred ? "star" : "folder")))
                            title: pn.searchMode ? (pn.searching ? qsTr("Searching…") : qsTr("No results"))
                                 : pn.filter.length ? qsTr("Nothing matches “%1”").arg(pn.filter)
                                 : (pn.inTrash ? qsTr("The Trash is empty")
                                    : (pn.inRecent ? qsTr("Nothing opened recently")
                                       : (pn.inStarred ? qsTr("Nothing starred yet") : qsTr("This folder is empty"))))
                            text: pn.filter.length && !pn.searchMode ? qsTr("Press Esc to clear the filter.")
                                  : (pn.inStarred ? qsTr("Right-click a file or folder and choose Add to Starred.")
                                     : (!pn.virtualView && !pn.searchMode ? qsTr("Drop files here, paste with Ctrl+V, or right-click for New.") : ""))
                        }
                        Text {
                            visible: pn.listing && pn.shown.length === 0
                            anchors.centerIn: parent
                            text: qsTr("Reading this folder…")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            renderType: Theme.textCrisp
                        }
                    }

                    // columns view: what is selected, beside the columns
                    Item {
                        id: previewCol
                        readonly property var selEnt: pn.selPaths.length === 1 ? pn.entryOf(pn.selPaths[0]) : null
                        visible: pn.viewMode === "columns" && !win.previewPane && pn.isActive && previewCol.selEnt !== null && !previewCol.selEnt.dir
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.minimumWidth: 220
                        Rectangle {
                            anchors.left: parent.left
                            width: Theme.hair
                            height: parent.height
                            color: Theme.soften(Theme.lookSeam, Theme.aRule)
                        }
                        InfoView {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            d: win.infoData
                            pane: pn
                        }
                    }
                }
            }
        }

    }

    // ── a sortable column title (list view header) ───────────────────
    component HeadCell: Item {
        id: hc
        property var pane: null
        property string label: ""
        property string key: ""
        property bool alignRight: false
        readonly property bool on: hc.key.length > 0 && !!hc.pane && hc.pane.sortKey === hc.key
        implicitHeight: 30
        implicitWidth: hcText.implicitWidth + 16
        Text {
            id: hcText
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: hc.alignRight ? undefined : parent.left
            anchors.right: hc.alignRight ? (hcArrow.visible ? hcArrow.left : parent.right) : undefined
            anchors.rightMargin: hc.alignRight && hcArrow.visible ? Theme.s1 : 0
            text: hc.label.toUpperCase()
            color: hc.on ? Theme.text : Theme.textMuted
            font.family: Theme.fNum
            font.pixelSize: Theme.tLabel
            font.letterSpacing: Theme.trackLabel
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        SetGlyph {
            id: hcArrow
            visible: hc.on
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: hc.alignRight ? undefined : hcText.right
            anchors.leftMargin: Theme.s1
            anchors.right: hc.alignRight ? parent.right : undefined
            name: hc.pane && hc.pane.sortDesc ? "chevd" : "up"
            size: 12
            color: Theme.accent
        }
        HoverHandler { enabled: hc.key.length > 0; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: hc.key.length > 0; onTapped: hc.pane.headerSort(hc.key) }
    }

    // ── one rail row: AppNav's paint + count, usage meter, eject, menu, drop ──
    component SideEntry: Item {
        id: se
        property string icon: "folder"
        property string label: ""
        property string count: ""
        property string path: ""
        property var info: ({})
        property string section: "place"
        property bool dimmed: false
        property bool ejectable: false
        property real meter: -1
        property bool action: false             // a command row ("Connect to server…"), not a place
        signal activated()
        readonly property bool current: se.path.length > 0 && !!win.ap && (win.ap.searchMode ? win.ap.searchRoot : win.ap.currentPath) === se.path
        readonly property bool hot: seHov.hovered && !se.current
        Layout.fillWidth: true
        implicitWidth: 200
        implicitHeight: Theme.gramRowCompact + 4 + (se.meter >= 0 ? 6 : 0)
        opacity: se.dimmed ? 0.55 : 1
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r2
            color: seDrop.containsDrag ? Theme.soften(Theme.accent, 0.30) : (se.current ? Theme.soften(Theme.accent, 0.20) : "transparent")
            border.width: se.current || seDrop.containsDrag ? 1 : 0
            border.color: Theme.soften(seDrop.containsDrag ? Theme.accent : Theme.lookSeam, 0.8)
        }
        Rectangle {
            visible: se.current
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            width: 4; height: 20; radius: 2
            color: Theme.accent
        }
        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: se.hot; pressed: seTap.pressed && !se.current }
        RowLayout {
            id: seRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Theme.gramRowCompact + 4
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: se.ejectable ? Theme.s2 : Theme.s5
            spacing: Theme.s4
            SetGlyph {
                name: se.icon
                size: 16
                color: se.current ? Theme.text : (se.action ? Theme.accent : Theme.textMuted)
            }
            Text {
                Layout.fillWidth: true
                text: se.label
                color: se.current ? Theme.text : (se.action ? Theme.accent : Theme.textMuted)
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                font.weight: se.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                visible: se.count.length > 0
                text: se.count
                color: Theme.textDim
                font.family: Theme.fNum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Item {
                visible: se.ejectable
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: ejHov.hovered }
                SetGlyph {
                    anchors.centerIn: parent
                    name: "eject"
                    size: 14
                    color: ejHov.hovered ? Theme.text : Theme.textMuted
                }
                HoverHandler { id: ejHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.unmountDev(se.info) }
            }
        }
        // drive usage: a hairline meter under the label
        Item {
            visible: se.meter >= 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.s5 + 16 + Theme.s4
            anchors.rightMargin: Theme.s5
            anchors.bottomMargin: Theme.s3
            height: 3
            Rectangle { anchors.fill: parent; radius: 1.5; color: Theme.soften(Theme.textDim, 0.18) }
            Rectangle {
                width: Math.max(2, Math.round(parent.width * Math.min(1, se.meter)))
                height: parent.height
                radius: 1.5
                color: se.meter > 0.9 ? Theme.danger : (se.meter > 0.75 ? Theme.warn : Theme.accent)
            }
        }
        HoverHandler { id: seHov; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: seTap
            acceptedButtons: Qt.LeftButton
            onTapped: {
                if (se.action) { se.activated(); return; }
                if (se.info && se.info.label !== undefined && (se.section === "device" || se.section === "network")) win.sideOpen(se.info);
                else win.go(se.path);
                body.forceActiveFocus();
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton | Qt.MiddleButton
            onClicked: function (mouse) {
                if (se.action) return;
                if (mouse.button === Qt.MiddleButton) { if (se.path.length) win.newTab(se.path, false); return; }
                var inf = se.info && se.info.label !== undefined ? se.info : { "label": se.label, "path": se.path };
                win.openMenuAt(se, Qt.point(mouse.x, mouse.y), win.sideEntries(inf, se.section), se.label);
            }
        }
        DropArea {
            id: seDrop
            anchors.fill: parent
            enabled: !se.action && se.path.length > 0 && se.path !== "/" && se.path !== "recent:///" && se.path !== "starred:///"
            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
            onDropped: function (drop) {
                if (se.path === "trash:///") win.dropToTrash(drop);
                else win.dropUrls(drop, se.path);
            }
        }
    }

    // ── one tab ──────────────────────────────────────────────────────
    component TabChip: Item {
        id: tc
        property var tab: null
        property int idx: 0
        readonly property bool current: tc.idx === win.tabIndex
        readonly property var face: tc.tab ? ((tc.tab.focus === 1 && tc.tab.right) ? tc.tab.right : tc.tab.left) : null
        height: 32
        SmoothRect {
            anchors.fill: parent
            radius: Theme.r2
            color: tcDrop.containsDrag ? Theme.soften(Theme.accent, 0.30)
                   : (tc.current ? Theme.soften(Theme.accent, 0.20) : Theme.soften(Theme.textDim, 0.06))
            border.width: 1
            border.color: Theme.soften(tc.current ? Theme.lookSeam : Theme.lookSeam, tc.current ? 0.8 : 0.35)
        }
        HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: tcHov.hovered && !tc.current }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s2
            spacing: Theme.s3
            SetGlyph {
                name: !tc.face ? "folder" : (tc.face.inTrash ? "trash" : (tc.face.inRecent ? "clock" : (tc.face.inStarred ? "star" : (tc.face.searchMode ? "search" : "folder"))))
                size: 14
                color: tc.current ? Theme.accent : Theme.textMuted
            }
            Text {
                Layout.fillWidth: true
                text: !tc.face ? "" : (tc.face.searchMode ? qsTr("Search: %1").arg(tc.face.filter || "…") : (tc.face.crumb || qsTr("Loading…")))
                      + (tc.tab && tc.tab.right ? "  ⇆" : "")
                color: tc.current ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: tc.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Item {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                opacity: tc.current || tcHov.hovered ? 1 : 0
                HoverWash { anchors.fill: parent; radius: Theme.r1; hovered: tcxHov.hovered }
                SetGlyph { anchors.centerIn: parent; name: "x"; size: 12; color: tcxHov.hovered ? Theme.text : Theme.textMuted }
                HoverHandler { id: tcxHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: win.closeTab(tc.idx) }
            }
        }
        HoverHandler { id: tcHov; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            anchors.fill: parent
            anchors.rightMargin: 26
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: function (m) {
                if (m.button === Qt.MiddleButton) { win.closeTab(tc.idx); return; }
                if (m.button === Qt.RightButton) { win.openMenuAt(tc, Qt.point(m.x, m.y), win.tabEntries(tc.idx), qsTr("Tab")); return; }
                win.switchTab(tc.idx);
            }
        }
        DropArea {
            id: tcDrop
            anchors.fill: parent
            onEntered: function (drag) { if (!drag.hasUrls) { drag.accepted = false; return; } tcSpring.restart(); }
            onExited: tcSpring.stop()
            onDropped: function (drop) {
                tcSpring.stop();
                if (tc.face && !tc.face.virtualView) win.dropUrls(drop, tc.face.currentPath);
            }
        }
        Timer { id: tcSpring; interval: 650; onTriggered: if (tcDrop.containsDrag) win.switchTab(tc.idx) }
    }

    // ── what is selected: preview + details (preview pane, columns, quick look) ──
    component InfoView: Item {
        id: iv
        property var d: ({})
        property var pane: null
        property bool big: false
        readonly property bool multi: iv.d && iv.d.count !== undefined && iv.d.files !== undefined
        readonly property bool single: !!iv.d && iv.d.ok === true && !iv.multi && !iv.d.virtual
        readonly property string pk: iv.d ? (iv.d.previewKind || "") : ""
        Flickable {
            anchors.fill: parent
            clip: true
            contentWidth: width
            contentHeight: ivCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: ivCol
                width: parent.width
                spacing: Theme.s4

                // the picture / page / text / glyph
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: iv.big ? Math.max(200, iv.height - 150) : Math.round(Math.min(220, Math.max(140, iv.width * 0.72)))
                    SmoothRect {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.void_, 0.40)
                        border.width: Theme.hair
                        border.color: Theme.soften(Theme.lookSeam, Theme.aRule)
                    }
                    Image {
                        id: ivImg
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        visible: (iv.pk === "image" || iv.pk === "pdf") && status === Image.Ready
                        source: (iv.pk === "image" || iv.pk === "pdf") && iv.d.src ? "file://" + iv.d.src : ""
                        sourceSize.width: iv.big ? 1400 : 640
                        sourceSize.height: iv.big ? 1400 : 640
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        // Click the picture (or PDF page) to see it full size in its own app (pictures:
                        // Photos, with zoom and the arrow keys); quick look closes behind it.
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                if (!iv.d || !iv.d.path) return;
                                var p = iv.d.path;
                                if (iv.big) win.closePreview();
                                win.runOp(["open", p], null);
                            }
                        }
                    }
                    Text {
                        visible: iv.pk === "text"
                        anchors.fill: parent
                        anchors.margins: Theme.s4
                        text: iv.d ? (iv.d.text || "") : ""
                        color: Theme.textMuted
                        font.family: Theme.fNum
                        font.pixelSize: iv.big ? Theme.tCaption : Theme.tMicro
                        wrapMode: Text.WrapAnywhere
                        elide: Text.ElideRight
                        clip: true
                        textFormat: Text.PlainText
                        renderType: Theme.textCrisp
                    }
                    Column {
                        visible: !ivImg.visible && iv.pk !== "text"
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        SetGlyph {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: iv.d && iv.d.loading ? "clock"
                                  : (iv.multi ? "layers" : (iv.d && iv.d.virtual ? "list" : win.glyphName({ "dir": iv.d ? iv.d.dir : false, "kind": iv.d ? iv.d.kind : "" })))
                            size: 48
                            color: Theme.accent
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: !!(iv.d && iv.d.duration)
                            text: iv.d ? (iv.d.duration || "") : ""
                            color: Theme.text
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tHead
                            renderType: Theme.textCrisp
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: iv.d ? (iv.multi ? qsTr("%1 items").arg(iv.d.count) : (iv.d.name || "")) : ""
                    color: Theme.text
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                Text {
                    Layout.fillWidth: true
                    Layout.topMargin: -Theme.s3
                    text: !iv.d || iv.d.loading ? qsTr("Reading…")
                          : iv.multi ? (iv.d.sizeText + "  ·  " + qsTr("%1 files, %2 folders").arg(iv.d.files).arg(iv.d.folders))
                          : iv.d.virtual ? qsTr("%1 items").arg(iv.d.count || 0)
                          : (iv.d.dir ? qsTr("Folder") : win.kindText({ "kind": iv.d.kind, "type": String(iv.d.name || "").indexOf(".") > 0 ? String(iv.d.name).split(".").pop() : "" }))
                            + (iv.d.sizeText ? "  ·  " + String(iv.d.sizeText).replace(/ \(.*\)$/, "") : "")
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                // archive contents (through the Archive app's helper)
                Column {
                    visible: !!(iv.d && iv.d.members && iv.d.members.length)
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    AppCap { label: qsTr("Inside · %1 entries").arg(iv.d ? (iv.d.memberCount || 0) : 0) }
                    Repeater {
                        model: iv.d && iv.d.members ? iv.d.members.slice(0, iv.big ? 14 : 8) : []
                        delegate: Text {
                            required property var modelData
                            width: ivCol.width
                            text: modelData
                            color: Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideMiddle
                            renderType: Theme.textCrisp
                        }
                    }
                }
                Text {
                    visible: !!(iv.d && iv.d.locked)
                    Layout.fillWidth: true
                    text: qsTr("Locked with a password — open it in Archive to look inside.")
                    color: Theme.warn
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                // details
                AppCap { visible: iv.single || iv.multi; label: qsTr("Details") }
                Repeater {
                    model: {
                        var d = iv.d || {};
                        if (iv.multi) {
                            var r = [[qsTr("Location"), d.where || ""]];
                            var ks = d.kinds || {};
                            var parts = [];
                            for (var k in ks) parts.push(ks[k] + " " + (k === "folder" ? qsTr("folders") : k));
                            r.push([qsTr("Kinds"), parts.join(", ")]);
                            return r;
                        }
                        if (!iv.single) return [];
                        var rows = [];
                        if (d.dims) rows.push([qsTr("Dimensions"), d.dims]);
                        if (d.duration) rows.push([qsTr("Length"), d.duration]);
                        if (d.dir && d.items !== undefined) rows.push([qsTr("Contains"), d.items === 1 ? qsTr("1 item") : qsTr("%1 items").arg(d.items)]);
                        rows.push([qsTr("Modified"), d.modified || ""]);
                        rows.push([qsTr("Opened"), d.accessed || ""]);
                        rows.push([qsTr("Location"), d.where || ""]);
                        if (d.link) rows.push([qsTr("Link to"), d.link + (d.broken ? " · " + qsTr("missing") : "")]);
                        rows.push([qsTr("Access"), (d.mode || "") + "  " + (d.octal || "")]);
                        rows.push([qsTr("Owner"), d.owner || ""]);
                        if (d.mime) rows.push([qsTr("Type"), d.mime]);
                        return rows;
                    }
                    delegate: RowLayout {
                        id: ivRow
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            Layout.preferredWidth: 78
                            text: ivRow.modelData[0]
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        Text {
                            Layout.fillWidth: true
                            text: ivRow.modelData[1]
                            color: Theme.text
                            font.family: /^[-drwxst0-9 ]+$/.test(ivRow.modelData[1]) ? Theme.fNum : Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideMiddle
                            renderType: Theme.textCrisp
                        }
                    }
                }
                // a folder: its disk
                Column {
                    visible: !!(iv.d && iv.d.dir && iv.d.usedFrac !== undefined && iv.d.usedFrac >= 0)
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    AppCap { label: qsTr("Disk") }
                    Item {
                        width: ivCol.width
                        height: 4
                        Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.textDim, 0.18) }
                        Rectangle {
                            width: Math.max(2, Math.round(parent.width * Math.min(1, iv.d ? (iv.d.usedFrac || 0) : 0)))
                            height: parent.height
                            radius: 2
                            color: (iv.d && iv.d.usedFrac > 0.9) ? Theme.danger : Theme.accent
                        }
                    }
                    Text {
                        text: iv.d ? qsTr("%1 of %2").arg(iv.d.freeText || "").arg(iv.d.diskText || "") : ""
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                }
                // actions
                Flow {
                    visible: (iv.single && !iv.big) || iv.multi
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppGhost {
                        compact: true
                        visible: iv.single && !iv.d.dir
                        icon: "folder"
                        mark: qsTr("Open")
                        onTapped: win.runOp(["open", iv.d.path], null)
                    }
                    AppGhost {
                        compact: true
                        visible: iv.single && !iv.d.dir
                        icon: "apps"
                        mark: qsTr("Open with")
                        onTapped: win.openWith(iv.d.path)
                    }
                    AppGhost {
                        compact: true
                        visible: iv.single && !!iv.d.members
                        icon: "box"
                        mark: qsTr("Archive")
                        onTapped: win.openInArchive(iv.d.path)
                    }
                    AppGhost {
                        compact: true
                        icon: "info"
                        mark: qsTr("Properties")
                        onTapped: win.showProps(iv.multi && iv.pane ? iv.pane.selPaths : [iv.d.path])
                    }
                }
                Item { Layout.fillHeight: true; implicitHeight: Theme.s2 }
            }
        }
    }

    // ══════════════════════════════════════════════════════════════════
    // THE WINDOW BODY
    // ══════════════════════════════════════════════════════════════════
    Item {
        id: body
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (event) {
            if (win.handleKey(event)) event.accepted = true;
        }

        RowLayout {
            anchors.fill: parent
            spacing: Theme.s5

            // ── the rail ─────────────────────────────────────────────
            AppRail {
                id: rail
                AppNav { cap: qsTr("Places") }
                SideEntry {
                    icon: "clock"; label: qsTr("Recent"); path: "recent:///"
                    count: win.recentCount > 0 ? String(win.recentCount) : ""
                }
                SideEntry {
                    icon: "star"; label: qsTr("Starred"); path: "starred:///"
                    count: win.starredCount > 0 ? String(win.starredCount) : ""
                }
                Repeater {
                    model: win.places.filter(function (p) { return p.kind === "place"; })
                    delegate: SideEntry {
                        required property var modelData
                        icon: ({ "Home": "home", "Desktop": "display", "Documents": "doc", "Downloads": "dl",
                                 "Pictures": "img", "Music": "music", "Videos": "film" })[modelData.label] || "folder"
                        label: modelData.label === "Home" ? qsTr("Home") : modelData.label
                        path: modelData.path
                        info: modelData
                        meter: modelData.label === "Home" && win.computer.usedFrac !== undefined ? -1 : -1
                    }
                }
                SideEntry {
                    icon: "trash"; label: qsTr("Trash"); path: "trash:///"
                    count: win.trashCount > 0 ? String(win.trashCount) : ""
                    info: ({ "label": "Trash", "path": "trash:///" })
                }
                AppNav { cap: qsTr("Bookmarks"); visible: win.bookmarks.length > 0 }
                Repeater {
                    model: win.bookmarks
                    delegate: SideEntry {
                        required property var modelData
                        icon: "bookmark"
                        label: modelData.label
                        path: modelData.path
                        info: modelData
                        section: "bookmark"
                    }
                }
                AppNav { cap: qsTr("Devices") }
                SideEntry {
                    icon: "disk"
                    label: qsTr("Computer")
                    path: "/"
                    info: win.computer
                    section: "computer"
                    count: win.computer.freeText ? String(win.computer.freeText).replace(" free", "") : ""
                    meter: win.computer.usedFrac !== undefined ? win.computer.usedFrac : -1
                }
                Repeater {
                    model: win.devices
                    delegate: SideEntry {
                        required property var modelData
                        icon: modelData.kind === "phone" ? "phone" : (modelData.removable ? "usb" : "disk")
                        label: modelData.label
                        path: modelData.path || ""
                        info: modelData
                        section: "device"
                        dimmed: modelData.state === "unmounted"
                        ejectable: modelData.state !== "unmounted"
                        count: modelData.state === "unmounted" ? qsTr("mount") : (modelData.freeText ? String(modelData.freeText).replace(" free", "") : "")
                        meter: modelData.usedFrac !== undefined ? modelData.usedFrac : -1
                    }
                }
                AppNav { cap: qsTr("Network") }
                Repeater {
                    model: win.network
                    delegate: SideEntry {
                        required property var modelData
                        icon: "globe"
                        label: modelData.label
                        path: modelData.path || ""
                        info: modelData
                        section: "network"
                        ejectable: true
                    }
                }
                SideEntry {
                    icon: "plus"
                    label: qsTr("Connect to server…")
                    action: true
                    onActivated: win.askConnect()
                }
                Item { Layout.fillHeight: true; implicitHeight: Theme.s4 }
            }

            // ── the working area ─────────────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3

                // tabs (shown once there is more than one)
                Item {
                    id: tabStrip
                    visible: win.tabs.length > 1 && !win.pickMode       // a dialog shows one folder view, not his tabs
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    Row {
                        id: tabRow
                        spacing: Theme.s2
                        readonly property real chipW: Math.min(240, Math.floor((tabStrip.width - 40 - (win.tabs.length - 1) * Theme.s2) / Math.max(1, win.tabs.length)))
                        Repeater {
                            model: win.tabs
                            delegate: TabChip {
                                required property var modelData
                                required property int index
                                tab: modelData
                                idx: index
                                width: tabRow.chipW
                            }
                        }
                        AppGhost {
                            compact: true
                            icon: "plus"
                            onTapped: win.newTab(win.ap && !win.ap.virtualView ? win.ap.currentPath : win.homePath)
                        }
                    }
                }

                // the toolbar
                AppBar {
                    id: tb
                    Layout.fillWidth: true
                    // Phase 10: the toolbar folds instead of overlapping (it did at the window's own 900 px minimum:
                    // Search sat on "Columns" and New on its neighbours). Narrow: the view switch goes compact and
                    // New shows its icon only. Tight: split view and the preview pane leave the bar — both stay in
                    // the ⋯ menu (View section), so nothing becomes unreachable.
                    readonly property bool narrow: tb.width < 900
                    readonly property bool tight: tb.width < 800        // measured: the narrow bar needs 784 px, the tight one 636
                    AppGhost { icon: "chevl"; enabled: !!win.ap && win.ap.histIndex > 0; onTapped: win.ap.back() }
                    AppGhost { icon: "chev"; enabled: !!win.ap && win.ap.histIndex < win.ap.history.length - 1; onTapped: win.ap.forward() }
                    AppGhost { icon: "up"; enabled: !!win.ap && win.ap.currentPath !== "/"; onTapped: win.ap.up() }
                    AppDiv {}
                    AppSeg {
                        small: tb.narrow
                        options: [{ value: "list", label: qsTr("List") }, { value: "grid", label: qsTr("Grid") },
                                  { value: "columns", label: tb.tight ? qsTr("Cols") : qsTr("Columns") }]
                        value: win.ap ? win.ap.viewMode : "list"
                        onSelected: function (v) { if (win.ap) win.ap.setView(v); }
                    }
                    AppDiv {}
                    AppGhost {
                        id: newBtn
                        icon: "plus"
                        mark: tb.narrow ? "" : qsTr("New")
                        enabled: !!win.ap && !win.ap.virtualView
                        onTapped: win.openMenuAt(newBtn, Qt.point(0, newBtn.height + 4), win.newEntries(), qsTr("New"))
                    }
                    trailing: [
                        AppGhost {
                            icon: "search"
                            on: !!win.ap && win.ap.searchMode
                            checked: !!win.ap && win.ap.searchMode
                            enabled: !!win.ap && !win.ap.inTrash
                            onTapped: win.ap.searchMode ? win.ap.exitSearch() : win.ap.startSearch()
                        },
                        AppGhost {
                            visible: !tb.tight
                            icon: "window"
                            on: win.split
                            checked: win.split
                            enabled: !win.pickMode
                            onTapped: win.toggleSplit()
                        },
                        AppGhost {
                            visible: !tb.tight
                            icon: "eye"
                            on: win.previewPane
                            checked: win.previewPane
                            onTapped: win.togglePreviewPane()
                        },
                        AppDiv {},
                        AppGhost {
                            id: moreBtn
                            icon: "more"
                            onTapped: win.openMenuAt(moreBtn, Qt.point(0, moreBtn.height + 4), win.moreEntries(), qsTr("Files"))
                        }
                    ]
                }

                // panes (+ the preview pane)
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    RowLayout {
                        id: paneRow
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0
                    }
                    Item {
                        visible: win.previewPane
                        Layout.preferredWidth: 288
                        Layout.fillHeight: true
                        SmoothRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.soften(Theme.void_, 0.26)
                            border.width: Theme.hair
                            border.color: Theme.soften(Theme.text, Theme.aWash)
                        }
                        InfoView {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            d: win.infoData
                            pane: win.ap
                        }
                    }
                }

                // copy / move progress
                Item {
                    visible: win.xferShow
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64
                    SmoothRect {
                        anchors.fill: parent
                        radius: Theme.r2
                        color: Theme.soften(Theme.elevated, 0.92)
                        border.width: Theme.hair
                        border.color: Theme.soften(Theme.lookSeam, 0.7)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s4
                        spacing: Theme.s5
                        SetGlyph { name: win.xferOp === "move" ? "swap" : "copy"; size: 20; color: Theme.accent }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: (win.xferPhase === "verify" ? qsTr("Checking the copy of") : (win.xferOp === "move" ? qsTr("Moving") : qsTr("Copying")))
                                          + " " + (win.xferName || "…") + (win.xferCount > 1 ? "  ·  " + qsTr("%1 of %2").arg(win.xferIndex).arg(win.xferCount) : "")
                                    color: Theme.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    elide: Text.ElideMiddle
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    text: Math.round(win.xferProgress * 100) + "%"
                                    color: Theme.text
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp
                                }
                            }
                            Item {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 4
                                Rectangle { anchors.fill: parent; radius: 2; color: Theme.soften(Theme.textDim, 0.18) }
                                Rectangle {
                                    width: Math.max(4, Math.round(parent.width * Math.min(1, win.xferProgress)))
                                    height: parent.height
                                    radius: 2
                                    color: win.xferPhase === "verify" ? Theme.ok : Theme.accent
                                    Behavior on width { NumberAnimation { duration: 140 } }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: {
                                    var s = win.fmtBytes(win.xferBytes) + " " + qsTr("of") + " " + win.fmtBytes(win.xferTotal);
                                    if (win.xferPhase === "verify") s += "  ·  " + qsTr("verifying before the original is removed");
                                    else if (win.xferSpeed > 0) {
                                        s += "  ·  " + win.fmtBytes(win.xferSpeed) + "/s";
                                        var left = (win.xferTotal - win.xferBytes) / win.xferSpeed;
                                        if (left > 1) s += "  ·  " + qsTr("about %1 left").arg(win.fmtSecs(left));
                                    }
                                    if (win.xferQueue.length) s += "  ·  " + qsTr("%1 more queued").arg(win.xferQueue.length);
                                    return s;
                                }
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                        }
                        SetButton {
                            text: win.xferCancelling ? qsTr("Stopping…") : qsTr("Cancel")
                            enabled: !win.xferCancelling
                            onClicked: win.cancelTransfer()
                        }
                    }
                }

                // status line
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        text: {
                            var pn = win.ap;
                            if (!pn) return "";
                            var s;
                            if (pn.searchMode) {
                                s = pn.searching ? qsTr("Searching… %1 found").arg(pn.entries.length)
                                                 : (pn.searchNote.length ? pn.searchNote : qsTr("Type at least two letters, or pick a kind or date"));
                            } else if (pn.listing && pn.folderCount + pn.fileCount === 0) {
                                s = qsTr("Reading this folder…");
                            } else {
                                s = (pn.folderCount === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(pn.folderCount)) + ", "
                                    + (pn.fileCount === 1 ? qsTr("1 file") : qsTr("%1 files").arg(pn.fileCount));
                                if (pn.filter.length) s += "  ·  " + qsTr("%1 shown").arg(pn.shown.length);
                            }
                            if (pn.selPaths.length && !win.pickMode)
                                s += "  ·  " + qsTr("%1 selected").arg(pn.selPaths.length) + (pn.selBytes > 0 ? " (" + win.fmtBytes(pn.selBytes) + ")" : "");
                            if (!pn.searchMode && pn.freeText.length) s += "  ·  " + pn.freeText;
                            if (!pn.searchMode && !win.showHidden && pn.hiddenCount > 0) s += "  ·  " + qsTr("%1 hidden").arg(pn.hiddenCount);
                            if (win.xferQueue.length && !win.xferShow) s += "  ·  " + qsTr("%1 queued").arg(win.xferQueue.length);
                            if (win.notice.length) s += "  ·  " + win.notice;
                            return s;
                        }
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    AppGhost {
                        visible: win.noticeUndo && win.undoLabel.length > 0 && !win.pickMode    // (undo is off in a dialog)
                        compact: true
                        icon: "undo"
                        mark: qsTr("Undo")
                        onTapped: { win.noticeUndo = false; win.undo(); }
                    }
                    AppGhost {
                        visible: win.inTrash && !!win.ap && win.ap.selPaths.length > 0
                        compact: true
                        icon: "undo"
                        mark: qsTr("Restore")
                        onTapped: win.restorePaths(win.ap.selPaths)
                    }
                    AppGhost {
                        visible: win.inTrash && !!win.ap && win.ap.selPaths.length > 0
                        compact: true
                        icon: "x"
                        mark: qsTr("Delete…")
                        onTapped: win.askDelPerm(win.ap.selPaths)
                    }
                    AppGhost {
                        visible: win.inTrash
                        compact: true
                        icon: "trash"
                        mark: qsTr("Empty Trash")
                        enabled: !!win.ap && win.ap.entries.length > 0
                        onTapped: win.askEmptyTrash()
                    }
                }
                // the system file picker's bar (another app asked to open or save)
                RowLayout {
                    visible: win.pickMode && win.pickKind === "save"
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        text: qsTr("Name")
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    SetField {
                        id: pickNameField
                        Layout.fillWidth: true
                        placeholder: qsTr("File name")
                        text: win.pickName
                        invalid: win.pickMode && win.pickKind === "save" && win.pickName.indexOf("\n") >= 0
                        onEdited: function (t) { win.pickName = t; }
                        onAccepted: pickAcceptBtn.press()
                    }
                }
                RowLayout {
                    visible: win.pickMode
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        text: win.pickHint
                        color: win.pickClash ? Theme.copperGlow : Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    SetButton {
                        id: pickTypeBtn
                        visible: win.pickFilters.length > 0
                        icon: "filter"
                        text: win.pickFilters[win.pickFilterAt] ? String(win.pickFilters[win.pickFilterAt].name) : qsTr("All files")
                        onClicked: {
                            var rows = [];
                            for (var i = 0; i < win.pickFilters.length; i++)
                                (function (n) {
                                    var f = win.pickFilters[n];
                                    rows.push({ label: String(f.name), check: n === win.pickFilterAt,
                                                hint: f.globs.length && f.globs.length <= 3 ? f.globs.join(" ") : "",
                                                action: function () { win.pickFilterAt = n; } });
                                })(i);
                            win.openMenuAt(pickTypeBtn, Qt.point(0, -8), rows, qsTr("File type"));
                        }
                    }
                    SetButton {
                        visible: win.pickKind !== "open"
                        enabled: win.pickDir.length > 0
                        icon: "plus"
                        text: qsTr("New folder")
                        onClicked: win.askNew("mkdir")
                    }
                    SetButton { text: qsTr("Cancel"); onClicked: win.finishPick(false) }
                    SetButton {
                        id: pickAcceptBtn
                        text: win.pickButton
                        primary: true
                        // the name is already a file here: the red two-press button (the second press is the Yes)
                        danger: win.pickClash
                        confirmText: qsTr("Press again to replace")
                        enabled: win.pickReady
                        onClicked: win.pickAccepted(pickAcceptBtn.danger)
                    }
                }
            }
        }
    }

    // ── QUICK LOOK (Space) ───────────────────────────────────────────
    Item {
        id: previewLayer
        anchors.fill: parent
        visible: win.previewPath.length > 0
        Rectangle { anchors.fill: parent; radius: Theme.r1; color: Theme.soften(Theme.void_, 0.62) }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: win.closePreview()
            onWheel: function (w) { w.accepted = true; }
        }
        Item {
            id: pcard
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 880)
            height: Math.min(parent.height - 48, 640)
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s6
                spacing: Theme.s4
                InfoView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    big: true
                    d: win.previewData.ok === undefined ? ({ "loading": true, "name": win.baseName(win.previewPath) }) : win.previewData
                    pane: win.ap
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Click the picture to see it full size  ·  arrow keys step to the next file  ·  Enter opens  ·  Space or Esc closes")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        renderType: Theme.textCrisp
                    }
                    SetButton { text: qsTr("Open"); primary: true; onClicked: { var p = win.previewPath; win.closePreview(); win.runOp(["open", p], null); } }
                    SetButton { text: qsTr("Close"); onClicked: win.closePreview() }
                }
            }
        }
    }

    // a small check box row (sheets)
    component Check: Item {
        id: ck
        property bool checked: false
        property string label: ""
        signal toggled()
        implicitHeight: 28
        implicitWidth: ckBox.width + Theme.s3 + ckText.implicitWidth
        SmoothRect {
            id: ckBox
            anchors.verticalCenter: parent.verticalCenter
            width: 18; height: 18
            radius: Theme.r1
            color: ck.checked ? Theme.soften(Theme.accent, 0.85) : "transparent"
            border.width: 1
            border.color: Theme.soften(ck.checked ? Theme.accent : Theme.lookSeam, 0.9)
            SetGlyph { anchors.centerIn: parent; visible: ck.checked; name: "check"; size: 12; color: Theme.void_ }
        }
        Text {
            id: ckText
            anchors.left: ckBox.right
            anchors.leftMargin: Theme.s3
            anchors.verticalCenter: parent.verticalCenter
            text: ck.label
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            renderType: Theme.textCrisp
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: ck.toggled() }
    }

    // ── THE SHEET ────────────────────────────────────────────────────
    Item {
        id: sheetLayer
        anchors.fill: parent
        visible: win.sheet.length > 0
        onVisibleChanged: if (visible && (win.sheet === "prompt" || win.sheet === "compress")) {
            promptInput.text = win.sheetSeed;
            promptInput.forceActiveFocus();
            var dot = win.sheetAction === "rename" ? win.sheetSeed.lastIndexOf(".") : -1;
            promptInput.select(0, dot > 0 ? dot : win.sheetSeed.length);
        }
        Rectangle { anchors.fill: parent; radius: Theme.r1; color: Theme.soften(Theme.void_, 0.58) }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: win.closeSheet()
            onWheel: function (w) { w.accepted = true; }
        }
        Item {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, win.sheet === "props" || win.sheet === "batch" || win.sheet === "keys" ? 600 : 470)
            height: Math.min(parent.height - 48, sheetCol.implicitHeight + 2 * Theme.s7)
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = false; } }
            Flickable {
                anchors.fill: parent
                anchors.margins: Theme.s7
                clip: true
                contentWidth: width
                contentHeight: sheetCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: sheetCol
                width: parent.width
                spacing: Theme.s5

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    SetGlyph {
                        name: ({ "props": "info", "apps": "apps", "clash": "copy", "xclash": "box", "compress": "box",
                                 "batch": "pen", "keys": "kb", "confirm": "trash", "prompt": win.sheetAction === "mkdir" ? "folder"
                                 : (win.sheetAction === "connect" ? "globe" : "pen") })[win.sheet] || "info"
                        size: 32
                        color: win.sheet === "confirm" ? Theme.danger : Theme.accent
                    }
                    Text {
                        Layout.fillWidth: true
                        text: win.sheetTitle
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                        elide: Text.ElideMiddle
                        renderType: Theme.textCrisp
                    }
                }

                // name prompt (new / rename / relabel / connect) and the compress name
                SmoothRect {
                    visible: win.sheet === "prompt" || win.sheet === "compress"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    radius: Theme.r2
                    color: Theme.soften(Theme.void_, 0.6)
                    border.width: Theme.hair
                    border.color: Theme.soften(promptInput.activeFocus ? Theme.accent : Theme.lookSeam, promptInput.activeFocus ? 0.85 : 0.5)
                    TextInput {
                        id: promptInput
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        selectionColor: Theme.soften(Theme.accent, 0.45)
                        selectedTextColor: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                        clip: true
                        selectByMouse: true
                        Keys.onReturnPressed: win.sheet === "compress" ? win.submitCompress(promptInput.text) : win.submitPrompt(promptInput.text)
                        Keys.onEnterPressed: win.sheet === "compress" ? win.submitCompress(promptInput.text) : win.submitPrompt(promptInput.text)
                        Keys.onEscapePressed: win.closeSheet()
                        KeyNavigation.tab: win.sheetAction === "connect" ? cnUserField.inputItem : null
                    }
                }
                Text {
                    visible: win.sheet === "prompt" && win.sheetAction === "connect"
                    Layout.fillWidth: true
                    text: qsTr("smb://nas/photos, sftp://pi@raspberrypi/home/pi, ftp://host or davs://host/path. Leave the name and password empty to try the server without signing in; if it asks, the sign-in fields below are used.")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                // what the server asked for, then the sign-in fields
                Text {
                    visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnNote.length > 0
                    Layout.fillWidth: true
                    text: win.cnNote
                    color: Theme.warn
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                ColumnLayout {
                    visible: win.sheet === "prompt" && win.sheetAction === "connect"
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text { Layout.preferredWidth: 88; text: qsTr("User name"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                        SetField { id: cnUserField; Layout.fillWidth: true; placeholder: qsTr("optional"); text: win.cnUser
                            Component.onCompleted: { inputItem.KeyNavigation.tab = cnPassField.inputItem; inputItem.KeyNavigation.backtab = promptInput; }
                            onEdited: function (t) { win.cnUser = t; } onAccepted: win.connectServer(promptInput.text) }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text { Layout.preferredWidth: 88; text: qsTr("Password"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                        SetField { id: cnPassField; Layout.fillWidth: true; placeholder: qsTr("optional"); text: win.cnPass; invalid: win.cnErr.length > 0 && win.cnLogin
                            Component.onCompleted: { inputItem.echoMode = TextInput.Password; inputItem.KeyNavigation.tab = cnDomainField.visible ? cnDomainField.inputItem : promptInput; inputItem.KeyNavigation.backtab = cnUserField.inputItem; }
                            onEdited: function (t) { win.cnPass = t; } onAccepted: win.connectServer(promptInput.text) }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        visible: /^smb:/i.test(promptInput.text.trim()) || win.cnDomain.length > 0
                        Text { Layout.preferredWidth: 88; text: qsTr("Domain"); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                        SetField { id: cnDomainField; Layout.fillWidth: true; placeholder: qsTr("WORKGROUP"); text: win.cnDomain
                            Component.onCompleted: { inputItem.KeyNavigation.tab = promptInput; inputItem.KeyNavigation.backtab = cnPassField.inputItem; }
                            onEdited: function (t) { win.cnDomain = t; } onAccepted: win.connectServer(promptInput.text) }
                    }
                    Check { label: qsTr("Remember this password in the keyring"); checked: win.cnRemember; onToggled: win.cnRemember = !win.cnRemember }
                }
                Text {
                    visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnErr.length > 0
                    Layout.fillWidth: true
                    text: win.cnErr
                    color: Theme.danger
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                // an unknown server key (SSH): shown in the server's words, with its own choices
                ColumnLayout {
                    visible: win.sheet === "prompt" && win.sheetAction === "connect" && win.cnQuestion.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Text { Layout.fillWidth: true; text: win.cnQuestion; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Repeater {
                            model: win.cnChoices
                            SetButton { required property string modelData; required property int index; text: modelData; small: true
                                onClicked: win.connectServer(promptInput.text, index) }
                        }
                    }
                }
                RowLayout {
                    visible: win.sheet === "compress"
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    AppCap { label: qsTr("Format") }
                    AppSeg {
                        options: win.formats.map(function (f) { return { "value": f, "label": f }; })
                        value: win.sheetData.fmt
                        onSelected: function (v) { win.batchSet("fmt", v); }
                    }
                }
                Text {
                    visible: win.sheet === "compress"
                    Layout.fillWidth: true
                    text: qsTr("Made next to the first item. An existing archive is never replaced — a free name is picked.")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }

                // confirm (delete for good / empty trash)
                Text {
                    visible: win.sheet === "confirm"
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: {
                        if (win.sheetAction === "delperm") {
                            var dn = win.sheetData.count || 0;
                            return (dn === 1 ? qsTr("“%1”").arg(win.sheetData.name) : qsTr("These %1 items").arg(dn))
                                   + qsTr(" will be deleted for good, not moved to the Trash. This cannot be undone.");
                        }
                        var n = win.sheetData.count || 0;
                        return (n === 1 ? qsTr("The 1 item in the Trash") : (n > 1 ? qsTr("All %1 items in the Trash").arg(n) : qsTr("Everything in the Trash")))
                               + qsTr(" will be deleted for good. This cannot be undone.");
                    }
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }

                // properties
                ColumnLayout {
                    visible: win.sheet === "props"
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    AppCap { label: win.sheetData.multi ? qsTr("Selection") : qsTr("General") }
                    Repeater {
                        model: {
                            var d = win.sheetData || {};
                            if (d.loading) return [[qsTr("Size"), qsTr("Measuring…")]];
                            if (d.ok === false) return [[qsTr("Problem"), d.error || ""]];
                            if (d.multi) {
                                var ks = d.kinds || {}, parts = [];
                                for (var k in ks) parts.push(ks[k] + " " + (k === "folder" ? qsTr("folders") : k));
                                return [[qsTr("Items"), qsTr("%1 files, %2 folders").arg(d.files).arg(d.folders)],
                                        [qsTr("Total size"), d.sizeText || ""], [qsTr("Location"), d.where || ""],
                                        [qsTr("Kinds"), parts.join(", ")]];
                            }
                            var rows = [[qsTr("Name"), d.name || ""], [qsTr("Type"), d.mime || ""],
                                        [qsTr("Size"), (d.sizeText || "") + (d.dir ? "  ·  " + qsTr("%1 items").arg(d.items || 0) : "")],
                                        [qsTr("Location"), win.tildify(win.parentOf(d.path || "/"))]];
                            if (d.link) rows.push([qsTr("Link to"), d.link + (d.broken ? "  ·  " + qsTr("the target is missing") : "")]);
                            if (d.opener) rows.push([qsTr("Opens with"), d.opener]);
                            rows.push([qsTr("Modified"), d.modified || ""]);
                            rows.push([qsTr("Accessed"), d.accessed || ""]);
                            rows.push([qsTr("Changed"), d.changed || ""]);
                            rows.push([qsTr("Owner"), (d.owner || "") + " : " + (d.group || "")]);
                            return rows;
                        }
                        delegate: RowLayout {
                            id: prow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s5
                            Text {
                                Layout.preferredWidth: 104
                                text: prow.modelData[0]
                                color: Theme.textDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                renderType: Theme.textCrisp
                            }
                            Text {
                                Layout.fillWidth: true
                                text: prow.modelData[1]
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                    // permissions editor: owner / group / others x read / write / run
                    AppCap { visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link; label: qsTr("Permissions") }
                    GridLayout {
                        visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link
                        Layout.fillWidth: true
                        columns: 4
                        columnSpacing: Theme.s6
                        rowSpacing: Theme.s1
                        Repeater {
                            model: [[qsTr("Owner"), 6], [qsTr("Group"), 3], [qsTr("Others"), 0]]
                            delegate: Item {
                                id: permRow
                                required property var modelData
                                Layout.columnSpan: 4
                                Layout.fillWidth: true
                                implicitHeight: 28
                                RowLayout {
                                    anchors.fill: parent
                                    spacing: Theme.s6
                                    Text {
                                        Layout.preferredWidth: 104
                                        text: permRow.modelData[0]
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        renderType: Theme.textCrisp
                                    }
                                    Check {
                                        label: qsTr("Read")
                                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 4) !== 0
                                        onToggled: win.togglePerm(4 << permRow.modelData[1])
                                    }
                                    Check {
                                        label: qsTr("Write")
                                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 2) !== 0
                                        onToggled: win.togglePerm(2 << permRow.modelData[1])
                                    }
                                    Check {
                                        label: win.sheetData.dir ? qsTr("Open") : qsTr("Run")
                                        checked: ((win.sheetData.perm || 0) >> permRow.modelData[1] & 1) !== 0
                                        onToggled: win.togglePerm(1 << permRow.modelData[1])
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }
                    RowLayout {
                        visible: !win.sheetData.multi && !win.sheetData.loading && win.sheetData.ok !== false && !win.sheetData.link
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            Layout.fillWidth: true
                            text: (win.sheetData.mode || "") + "   " + ((win.sheetData.perm || 0) | 0).toString(8).padStart(3, "0")
                                  + (win.sheetData.perm !== win.sheetData.permOrig ? "   " + qsTr("(not applied yet)") : "")
                            color: win.sheetData.perm !== win.sheetData.permOrig ? Theme.accent : Theme.textDim
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        SetButton {
                            small: true
                            text: qsTr("Apply permissions")
                            primary: true
                            visible: win.sheetData.perm !== win.sheetData.permOrig
                            onClicked: win.applyPerm()
                        }
                    }
                    // checksums, on demand
                    AppCap { visible: !win.sheetData.multi && !win.sheetData.dir && !win.sheetData.loading && win.sheetData.ok !== false; label: qsTr("Checksum") }
                    RowLayout {
                        visible: !win.sheetData.multi && !win.sheetData.dir && !win.sheetData.loading && win.sheetData.ok !== false
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        SetButton { small: true; text: "MD5"; onClicked: win.checksum("md5") }
                        SetButton { small: true; text: "SHA-256"; onClicked: win.checksum("sha256") }
                        TextEdit {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            readOnly: true
                            selectByMouse: true
                            text: win.sheetData.summing ? qsTr("Reading the whole file…") : (win.sheetData.sum || "")
                            color: Theme.textMuted
                            selectionColor: Theme.soften(Theme.accent, 0.45)
                            font.family: Theme.fNum
                            font.pixelSize: Theme.tMicro
                            wrapMode: TextEdit.WrapAnywhere
                        }
                    }
                }

                // open with
                Column {
                    visible: win.sheet === "apps"
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    Text {
                        visible: !!win.sheetData.loading || (win.sheetData.apps || []).length === 0
                        text: win.sheetData.loading ? qsTr("Looking for apps…") : qsTr("No app is registered for %1").arg(win.sheetData.mime || qsTr("this file"))
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                    Repeater {
                        model: win.sheetData.apps || []
                        delegate: Item {
                            id: appRow
                            required property var modelData
                            width: sheetCol.width
                            height: 40
                            HoverWash { anchors.fill: parent; radius: Theme.r2; hovered: appHov.hovered }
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
                                renderType: Theme.textCrisp
                            }
                            HoverHandler { id: appHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: win.launchWith(appRow.modelData.id) }
                        }
                    }
                    Check {
                        visible: !win.sheetData.loading && (win.sheetData.apps || []).length > 0
                        label: qsTr("Always use this app for %1").arg(win.sheetData.mime || qsTr("this type of file"))
                        checked: !!win.sheetData.always
                        onToggled: win.toggleAlways()
                    }
                }

                // name clash on copy / move: both sides, then Replace / Skip / Keep both
                ColumnLayout {
                    visible: win.sheet === "clash"
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: (win.sheetData.dir ? qsTr("A folder with this name is already in %1.") : qsTr("A file with this name is already in %1."))
                              .arg(win.baseName(win.sheetData.dest || "") || "/")
                              + " " + qsTr("Replace moves the old one to the Trash first, so nothing is lost.")
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                    Repeater {
                        model: win.sheetData.c ? [[qsTr("Already there"), win.sheetData.c.old || {}, false],
                                                  [win.sheetData.op === "move" ? qsTr("Moving in") : qsTr("Copying in"), win.sheetData.c["new"] || {}, !!win.sheetData.c.newer]] : []
                        delegate: Item {
                            id: cmpRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 44
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: Theme.soften(Theme.void_, 0.35)
                                border.width: Theme.hair
                                border.color: Theme.soften(Theme.lookSeam, Theme.aRule)
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s5
                                anchors.rightMargin: Theme.s5
                                spacing: Theme.s4
                                SetGlyph { name: win.sheetData.dir ? "folder" : "file"; size: 16; color: Theme.textMuted }
                                Text {
                                    Layout.preferredWidth: 110
                                    text: cmpRow.modelData[0]
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: (cmpRow.modelData[1].sizeText || "") + "   " + (cmpRow.modelData[1].mtimeText || "")
                                    color: Theme.text
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    visible: cmpRow.modelData[2]
                                    text: qsTr("newer")
                                    color: Theme.accent
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                            }
                        }
                    }
                    Check {
                        visible: (win.sheetData.n || 0) > 1
                        label: qsTr("Do this for all %1 that already exist").arg(win.sheetData.n || 0)
                        checked: !!win.sheetData.all
                        onToggled: win.toggleClashAll()
                    }
                }

                // extract clash
                Text {
                    visible: win.sheet === "xclash"
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: qsTr("%1 of the files in “%2” already exist here (%3). Keep both renames the new ones; Skip leaves the existing ones and adds the rest. Nothing is overwritten.")
                          .arg(win.sheetData.count || 0).arg(win.baseName(win.sheetData.archive || "")).arg((win.sheetData.names || []).slice(0, 4).join(", "))
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }

                // batch rename
                ColumnLayout {
                    visible: win.sheet === "batch"
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    AppSeg {
                        options: [{ value: "replace", label: qsTr("Find & replace") }, { value: "number", label: qsTr("Numbered") },
                                  { value: "case", label: qsTr("Change case") }]
                        value: win.sheetData.mode
                        onSelected: function (v) { win.batchSet("mode", v); }
                    }
                    RowLayout {
                        visible: win.sheetData.mode === "replace"
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        AppField { Layout.fillWidth: true; hint: qsTr("Find"); text: win.sheetData.find || ""; onEdited: function (t) { win.batchSet("find", t); } }
                        AppField { Layout.fillWidth: true; hint: qsTr("Replace with"); text: win.sheetData.repl || ""; onEdited: function (t) { win.batchSet("repl", t); } }
                    }
                    RowLayout {
                        visible: win.sheetData.mode === "number"
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        AppField { Layout.fillWidth: true; hint: qsTr("Name"); text: win.sheetData.base || ""; onEdited: function (t) { win.batchSet("base", t); } }
                        AppSeg {
                            small: true
                            options: [{ value: 1, label: "1" }, { value: 2, label: "01" }, { value: 3, label: "001" }]
                            value: win.sheetData.pad
                            onSelected: function (v) { win.batchSet("pad", v); }
                        }
                        Check { label: qsTr("Keep extension"); checked: !!win.sheetData.keepExt; onToggled: win.batchSet("keepExt", !win.sheetData.keepExt) }
                    }
                    AppSeg {
                        visible: win.sheetData.mode === "case"
                        small: true
                        options: [{ value: "lower", label: qsTr("lowercase") }, { value: "upper", label: qsTr("UPPERCASE") }, { value: "title", label: qsTr("Title Case") }]
                        value: win.sheetData.caseTo
                        onSelected: function (v) { win.batchSet("caseTo", v); }
                    }
                    AppCap { label: qsTr("Preview") }
                    Repeater {
                        model: {
                            var d = win.sheetData;
                            if (win.sheet !== "batch" || !d.paths) return [];
                            var nn = win.batchNames(d), out = [];
                            for (var i = 0; i < Math.min(8, d.paths.length); i++) out.push([win.baseName(d.paths[i]), nn[i]]);
                            return out;
                        }
                        delegate: RowLayout {
                            id: brow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s4
                            Text {
                                Layout.preferredWidth: (sheetCol.width - 40) / 2
                                text: brow.modelData[0]
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideMiddle
                                renderType: Theme.textCrisp
                            }
                            SetGlyph { name: "chev"; size: 12; color: Theme.textDim }
                            Text {
                                Layout.fillWidth: true
                                text: brow.modelData[1]
                                color: brow.modelData[0] === brow.modelData[1] ? Theme.textDim : Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Font.Medium
                                elide: Text.ElideMiddle
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                    Text {
                        visible: win.sheet === "batch" && win.batchProblems(win.sheetData) > 0
                        Layout.fillWidth: true
                        text: qsTr("%1 new names clash or are empty — fix them first. Nothing is renamed until every name is free.").arg(win.batchProblems(win.sheetData))
                        color: Theme.warn
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                        renderType: Theme.textCrisp
                    }
                }

                // keyboard shortcuts
                GridLayout {
                    visible: win.sheet === "keys"
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: Theme.s5
                    rowSpacing: Theme.s2
                    Repeater {
                        model: ["Enter", qsTr("Open"), "Ctrl+Enter", qsTr("Open folder in new tab"),
                                "Space", qsTr("Quick look"), "Alt+P", qsTr("Preview pane"),
                                "F2", qsTr("Rename (many: batch)"), "Del / Shift+Del", qsTr("Trash / delete for good"),
                                "Ctrl+C / X / V", qsTr("Copy / cut / paste"), "Ctrl+Z / Shift+Z", qsTr("Undo / redo"),
                                "Ctrl+T / W", qsTr("New / close tab"), "Ctrl+Shift+T", qsTr("Reopen closed tab"),
                                "Ctrl+Tab", qsTr("Next tab"), "F3 / Tab", qsTr("Split view / other pane"),
                                "Ctrl+1 / 2 / 3", qsTr("List / grid / columns"), "Ctrl + / -", qsTr("Zoom"),
                                "Ctrl+L", qsTr("Type a path (Tab completes)"), "Ctrl+F", qsTr("Search"),
                                "Ctrl+A / Shift+I", qsTr("Select all / invert"), "Ctrl+H", qsTr("Hidden files"),
                                "Ctrl+Shift+N", qsTr("New folder"), "Ctrl+M", qsTr("Make link"),
                                "Alt+Enter", qsTr("Properties"), "Menu / Shift+F10", qsTr("Context menu"),
                                "Alt+← → ↑", qsTr("Back / forward / up"), "Ctrl+D", qsTr("Bookmark folder")]
                        delegate: Text {
                            required property var modelData
                            required property int index
                            text: modelData
                            color: index % 2 === 0 ? Theme.accent : Theme.textMuted
                            font.family: index % 2 === 0 ? Theme.fNum : Theme.fUi
                            font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                    }
                }

                // buttons
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Item { Layout.fillWidth: true }
                    SetButton {
                        visible: win.sheet === "apps" && !win.sheetData.all
                        enabled: !win.sheetData.loading
                        text: qsTr("Other application…")
                        onClicked: win.openWithAll()
                    }
                    SetButton {
                        text: win.sheet === "props" || win.sheet === "apps" || win.sheet === "keys" ? qsTr("Close") : qsTr("Cancel")
                        onClicked: win.closeSheet()
                    }
                    SetButton { visible: win.sheet === "clash"; text: qsTr("Skip"); onClicked: win.answerClash("skip") }
                    SetButton { visible: win.sheet === "clash"; text: qsTr("Replace"); onClicked: win.answerClash("replace") }
                    SetButton { visible: win.sheet === "clash"; text: qsTr("Keep both"); primary: true; onClicked: win.answerClash("both") }
                    SetButton { visible: win.sheet === "xclash"; text: qsTr("Skip existing"); onClicked: win.answerXclash("skip") }
                    SetButton { visible: win.sheet === "xclash"; text: qsTr("Keep both"); primary: true; onClicked: win.answerXclash("both") }
                    SetButton {
                        visible: win.sheet === "prompt"
                        primary: true
                        text: win.sheetAction === "rename" || win.sheetAction === "relabel" ? qsTr("Rename")
                              : (win.sheetAction === "connect" ? qsTr("Connect") : qsTr("Create"))
                        onClicked: win.submitPrompt(promptInput.text)
                        busy: win.sheetAction === "connect" && win.cnBusy
                        busyText: qsTr("Connecting…")
                    }
                    SetButton { visible: win.sheet === "compress"; primary: true; text: qsTr("Compress"); onClicked: win.submitCompress(promptInput.text) }
                    SetButton {
                        visible: win.sheet === "batch"
                        primary: true
                        enabled: win.sheet === "batch" && win.batchProblems(win.sheetData) === 0
                        text: qsTr("Rename %1").arg((win.sheetData.paths || []).length)
                        onClicked: win.submitBatch()
                    }
                    SetButton {
                        visible: win.sheet === "confirm"
                        danger: true
                        text: win.sheetAction === "delperm" ? qsTr("Delete permanently") : qsTr("Empty Trash")
                        confirmText: win.sheetAction === "delperm"
                                     ? qsTr("Click again to delete %1").arg((win.sheetData.count || 0) === 1 ? qsTr("it") : qsTr("all"))
                                     : qsTr("Click again to empty")
                        onClicked: {
                            var act = win.sheetAction, dd = win.sheetData;
                            win.closeSheet();
                            if (act === "delperm") win.delPerm(dd.paths || []);
                            else win.emptyTrash();
                        }
                    }
                }
            }
            }
        }
    }

    PrintSheet { id: prn; anchors.fill: parent; z: 95
        onPrinted: function (m) { win.say(m); body.forceActiveFocus(); }
        onCancelled: body.forceActiveFocus() }
}
