import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ════════════════════════════════════════════════════════════════════
// PANE — one folder view. A tab holds one (or, in split view, two).
// ════════════════════════════════════════════════════════════════════
Item {
    id: pn
    required property var win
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
    property real zoomAcc: 0          // Ctrl+wheel zoom: a touchpad sends many small deltas — one zoom step per notch (120)
    property string crumb: ""
    property var entries: []
    property int folderCount: 0
    property int fileCount: 0
    property int hiddenCount: 0
    property string freeText: ""
    property real usedFrac: -1
    property bool listing: false
    property bool writable: true
    // inline name editing (F2 / Rename… / New folder): the row whose name is being typed, what is typed, why refused
    property string editPath: ""
    property string editText: ""
    property string editErr: ""
    property bool editBusy: false
    property bool editFresh: false          // select the name (without its extension) once, when the box opens
    property string editAfter: ""           // a New folder / file just made: open its name box once it is listed
    function endEdit() { if (pn.editPath.length) win.commitInline(pn); }
    property string loadError: ""           // the folder could not be read (gone, no permission): the well says so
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
    readonly property bool showDate: well.width > 470 && !win.colHide.date
    readonly property bool showSize: well.width > 360 && !win.colHide.size
    readonly property bool showKind: pn.wide && !win.colHide.kind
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

    // Sorting 10 000 entries has to be cheap: every name gets ONE natural-order key ("file-7" -> "file-000…007"),
    // kept on the entry itself, and the comparison is a plain string compare. The old comparator called the
    // window's natCmp (two regex matches and their arrays) for each of the ~130 000 comparisons; in the full
    // shell that garbage plus the big heap kept the window frozen for seconds and ran the fence out of memory.
    function natKey(e) {
        if (e.nk === undefined)
            e.nk = String(e.name).toLowerCase().replace(/\d+/g, function (m) { return m.length >= 20 ? m : ("00000000000000000000" + m).slice(-20); });
        return e.nk;
    }
    function sorted(list) {
        var k = pn.sortKey, d = pn.sortDesc ? -1 : 1, ff = win.foldersFirst;
        var out = list.slice();
        var pad = function (m) { return m.length >= 20 ? m : ("00000000000000000000" + m).slice(-20); };
        for (var i = 0; i < out.length; i++) {
            if (out[i].nk === undefined) out[i].nk = String(out[i].name).toLowerCase().replace(/\d+/g, pad);
            if (k === "type" && out[i].tl === undefined) out[i].tl = String(out[i].type || "").toLowerCase();
        }
        out.sort(function (x, y) {
            if (ff && x.dir !== y.dir) return x.dir ? -1 : 1;
            var c = 0;
            if (k === "date") c = (x.mtime || 0) - (y.mtime || 0);
            else if (k === "size") c = (x.dir && y.dir) ? (x.items || 0) - (y.items || 0) : (x.size || 0) - (y.size || 0);
            else if (k === "type") c = x.tl < y.tl ? -1 : (x.tl > y.tl ? 1 : 0);
            if (c === 0) c = x.nk < y.nk ? -1 : (x.nk > y.nk ? 1 : (x.name < y.name ? -1 : (x.name > y.name ? 1 : 0)));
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
            if (!q.length) { out.push(src[i]); continue; }
            if (src[i].ln === undefined) src[i].ln = String(src[i].name).toLowerCase();
            if (src[i].ln.indexOf(q) >= 0) out.push(src[i]);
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
    // quiet = a refresh or housekeeping, not him going somewhere: the pane must not take the keyboard
    function go(path, record, quiet) {
        if (!path || path.length === 0) path = win.homePath;
        if (pn.searchMode) pn.endSearch();
        if (path !== pn.currentPath) {
            pn.sel = ({});
            pn.anchorIdx = -1;
            pn.cursorIdx = -1;
            pn.filter = ""; filterSettle.stop();
            if (locRow.filterField.text.length) locRow.filterField.text = "";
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
        // Only a pane that is on screen takes the keyboard, and never because of a refresh. It used to be
        // unconditional: every finished copy / rename / trash refreshed all panes of all tabs, each one
        // grabbed the focus in turn, and the active pane ended up being the LAST one (the right pane, or
        // a pane of a hidden tab) — so the next Delete or Ctrl+V acted somewhere he was not looking.
        if (quiet !== true && win.visPanes.indexOf(pn) >= 0) win.focusPane(pn);
    }
    function refresh() {
        if (pn.searchMode) { pn.runSearch(); return; }
        pn.colCache = ({});
        if (pn.currentPath.length) pn.go(pn.currentPath, false, true);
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
        // no cursor yet: Down / PgDn / End count from just above the first row, Up / PgUp / Home from just below the last
        var from = pn.cursorIdx < 0 ? (delta > 0 ? -1 : n) : pn.cursorIdx;
        var i = Math.max(0, Math.min(n - 1, from + delta));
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
    function clearFilter() { filterSettle.stop(); locRow.filterField.text = ""; pn.filter = ""; body.forceActiveFocus(); }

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
        locRow.filterField.inputItem.forceActiveFocus();
        locRow.filterField.inputItem.selectAll();
        if (locRow.filterField.text.trim().length >= 2) pn.runSearch();
    }
    function searchFor(q) {                       // scripted (harness / IPC): search for q here
        pn.startSearch();
        locRow.filterField.text = q;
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
        var q = locRow.filterField.text.trim();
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
        if (locRow.filterField.text.length) locRow.filterField.text = "";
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
        locRow.pathInput.text = (pn.currentPath.length && pn.currentPath.indexOf(":///") < 0) ? win.tildify(pn.currentPath) : "~/";
        locRow.pathInput.forceActiveFocus();
        locRow.pathInput.selectAll();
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
        var t = locRow.pathInput.text;
        win.runOp(["complete", t, pn.currentPath], function (r) {
            if (!pn.pathEdit) return;
            if (r.completion && r.completion.length > t.length) {
                locRow.pathInput.text = r.completion;
                locRow.pathInput.cursorPosition = locRow.pathInput.text.length;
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
                    pn.loadError = j.ok === false ? String(j.error || qsTr("This folder could not be read.")) : "";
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
                    if (pn.editPath.length && !live[pn.editPath]) { pn.editPath = ""; pn.editErr = ""; pn.editText = ""; }
                    if (pn.editAfter.length && live[pn.editAfter]) {
                        var ea = pn.editAfter;
                        Qt.callLater(function () { win.startInline(pn, ea); });
                    }
                    pn.editAfter = "";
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
                    win.layoutRev += 1;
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
        // (not while a name is being typed in a row: the refresh waits until the box closes)
        onTriggered: if (pn.visible && (pn.listing || pn.editPath.length)) dirSettle.restart(); else if (pn.visible && !pn.searchMode) pn.refresh()
    }
    Timer { id: searchDebounce; interval: 450; onTriggered: pn.runSearch() }
    // a very big folder filters once typing pauses (each pass re-sorts and re-lists thousands of rows)
    property string filterWant: ""
    function setFilter(t) {
        if (pn.entries.length > 2000 && !pn.searchMode) { pn.filterWant = t; filterSettle.restart(); }
        else { filterSettle.stop(); pn.filter = t; }
    }
    Timer { id: filterSettle; interval: 160; onTriggered: pn.filter = pn.filterWant }
    Timer { id: typeTimer; interval: 900; onTriggered: pn.typeBuf = "" }

    // ════════ the pane's face ════════════════════════════════════
    Rectangle {
        visible: pn.isRight
        x: 0
        width: Theme.hair
        height: parent.height
        color: Theme.swaSeam(Theme.aRule)
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        gesturePolicy: TapHandler.DragThreshold
        grabPermissions: PointerHandler.TakeOverForbidden
        onPressedChanged: if (pressed) { win.focusPane(pn); pn.endEdit(); }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: pn.isRight ? Theme.s4 : 0
        spacing: Theme.s3

        // 12-11 the Phone hub standard (black from the glass): the folder itself, set large, with what is in it and how full
        // its drive is - all read by the listing already. Not in a split, a file dialog or a short window: the list comes first.
        Loader {
            active: Theme.mxBleed && !win.split && !win.pickMode && pn.height >= 440 && pn.crumbs.length > 0
            visible: active
            Layout.fillWidth: true
            sourceComponent: SwaHero {
                readonly property var here: pn.crumbs[pn.crumbs.length - 1]
                readonly property var freeBits: pn.freeText.match(/^(\S+)\s+(.+)$/)
                compact: pn.width < 620 || pn.height < 560
                mark: pn.searchMode ? "search" : pn.inTrash ? "trash" : pn.inRecent ? "clock" : pn.inStarred ? "star" : here.icon || "folder"
                title: pn.searchMode ? qsTr("Search in %1").arg(here.label) : here.label
                sub: pn.loadError.length ? pn.loadError
                     : pn.listing && pn.folderCount + pn.fileCount === 0 ? qsTr("Reading this folder…")
                     : pn.selPaths.length ? qsTr("%1 selected").arg(pn.selPaths.length) + (pn.selBytes > 0 ? "  ·  " + win.fmtBytes(pn.selBytes) : "")
                     : (pn.folderCount === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(pn.folderCount)) + "  ·  " + (pn.fileCount === 1 ? qsTr("1 file") : qsTr("%1 files").arg(pn.fileCount))
                chip: win.roPane(pn) ? qsTr("Read-only") : ""
                level: -1
                value: !pn.virtualView && freeBits ? freeBits[1] : ""
                unit: freeBits ? freeBits[2] : ""
                meter: !pn.virtualView && pn.usedFrac >= 0 ? pn.usedFrac : -1
                ring: !pn.virtualView && pn.usedFrac >= 0 ? pn.usedFrac : -1        // Files' one drawing: how full this drive is
                cap: pn.usedFrac >= 0 ? qsTr("%1% of this drive is used").arg(Math.round(pn.usedFrac * 100)) : ""
            }
        }

        // >> LocBar: files/FiLocBar.qml
        FiLocBar { id: locRow; win: pn.win; pn: pn; searchDebounce: searchDebounce }

        // >> SearchFilters: files/FiSearchFilters.qml
        FiSearchFilters { id: stSearchFilters; pn: pn }

        // ── the well: columns / list / grid ──────────────────────
        Item {
            id: well
            Layout.fillWidth: true
            Layout.fillHeight: true
            // [matte-well-1207] Phase A: the list area is a MatteWell (the active split pane gets the quiet ice-dim edge)
            MatteWell { mx: Theme.mx; anchors.fill: parent; radius: Theme.r2; ringed: pn.isActive && win.split }
            // a drag is over this pane and letting go would put the files in the folder shown: the well lights up
            SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccFill, 0.08); SwaPool {}
                anchors.fill: parent
                radius: Theme.r2
                visible: areaDrop.hot
                color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.08)
                border.width: 2
                border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.85)
            }
            RowLayout {
                anchors.fill: parent
                anchors.margins: Theme.hair
                spacing: 0

                // >> Columns: files/FiColumns.qml
                FiColumns { id: colFlick; win: pn.win; pn: pn; previewCol: previewCol; well: well }

                // the current folder: list (details) / grid / the current column
                Item {
                    id: mainArea
                    Layout.fillHeight: true
                    Layout.fillWidth: !(pn.viewMode === "columns" && previewCol.visible)
                    Layout.preferredWidth: pn.viewMode === "columns" ? 260 : 400
                    Layout.minimumWidth: 200

                    // >> ListHeader: files/FiListHeader.qml
                    FiListHeader { id: header; pn: pn; win: pn.win; opacity: Theme.mxBleed && pn.shown.length === 0 ? 0 : 1 }

                    // >> ListView: files/FiListView.qml
                    FiListView { id: listView; win: pn.win; headerItem: header; paneDrag: paneDrag; pn: pn }
                    // Drop on the empty part of the list = into the folder shown (from another pane or app).
                    DropArea {
                        id: areaDrop
                        readonly property bool hot: areaDrop.containsDrag && !(win.ownDrag && win.dragPane === pn && win.dragFrom === pn.currentPath)
                        anchors.fill: parent
                        z: -1
                        enabled: !pn.virtualView && pn.currentPath.length > 0 && !pn.loadError.length
                        onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                        onDropped: function (drop) {
                            if (win.ownDrag && win.dragPane === pn && win.dragFrom === pn.currentPath) return;   // dropped back where it came from
                            win.dropUrls(drop, pn.currentPath);
                        }
                    }

                    // >> GridView: files/FiGridView.qml
                    FiGridView { id: gridView; win: pn.win; paneDrag: paneDrag; pn: pn }

                    // the folder is gone or may not be read: say that (it used to say "This folder is empty")
                    SetEmpty {
                        anchors.fill: parent
                        visible: !pn.listing && pn.loadError.length > 0 && !pn.searchMode
                        error: true
                        icon: "folder"
                        title: qsTr("This folder cannot be shown")
                        text: pn.loadError
                        SetButton { text: qsTr("Go up"); primary: true; onClicked: pn.up() }
                        SetButton { text: qsTr("Home"); onClicked: pn.go(win.homePath) }
                        SetButton { text: qsTr("Try again"); onClicked: pn.refresh() }
                    }
                    SetEmpty {
                        anchors.fill: parent
                        visible: !pn.listing && pn.shown.length === 0 && !pn.loadError.length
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
                        color: Theme.swaTextLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                }

                // >> PreviewCol: files/FiPreviewCol.qml
                FiPreviewCol { id: previewCol; win: pn.win; pn: pn }
            }
        }
    }

    // the first time Files opens: the bars and the rail, then the list area on a frame of its own (one piece cost a 24 ms upload,
    // settings-freeze-1212). Last, so nothing before it changes its place
    FirstFrame { slot: well; open: win.open }
}
