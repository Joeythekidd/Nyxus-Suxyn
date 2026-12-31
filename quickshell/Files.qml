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
import "files"

AppWindow {
    id: win

    titleText: qsTr("Files")
    iconName: "nyxus-files"
    subtitleText: win.pickMode ? win.pickHeadline : (win.ap ? win.ap.crumb : "")
    open: Bus.filesOpen
    onDismissed: {
        // A dialog closed (close button, Ctrl+W/Alt+F4 or the compositor's Super+Q) is a Cancel, and the window
        // closes with it — never put back to "it was open" (Q-001f 2026-12-05: a compositor close of his own
        // Files window during a Save left Bus.filesOpen true behind a window that could never show again,
        // so every later Save dialog was invisible and the browser waited for ever).
        if (win.pickMode) win.finishPick(false);
        Bus.filesOpen = false;
    }
    implicitWidth: 1180
    implicitHeight: 760
    minimumSize: Qt.size(900, 560)
    // T-0317: the moon behind the corner shows down to the cards, behind the toolbar (AppWindow "the sky behind the corner")
    skyFloor: win.headerH + win.edge + body.y + body.skyFloor - Theme.s2
    skyCovers: body.skyCovers
    skyKey: body.skyKey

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
    // list-view columns (Explorer / Finder): widths dragged on the header, columns hidden from its right-click menu
    readonly property var colDefault: ({ "size": 84, "kind": 112, "date": 128 })
    property var colW: ({ "size": 84, "kind": 112, "date": 128 })
    property var colHide: ({})
    function setColW(key, w) {
        var c = Object.assign({}, win.colW);
        c[key] = Math.max(56, Math.min(360, Math.round(w)));
        win.colW = c;
        win.savePrefs();
    }
    function toggleCol(key) {
        var h = Object.assign({}, win.colHide);
        if (h[key]) delete h[key]; else h[key] = true;
        win.colHide = h;
        win.savePrefs();
    }
    function headerEntries(pn) {
        var rows = [], names = [["size", qsTr("Size")], ["kind", qsTr("Kind")], ["date", pn.inTrash ? qsTr("Deleted") : qsTr("Modified")]];
        for (var i = 0; i < names.length; i++)
            (function (k, lbl) { rows.push({ label: lbl, check: !win.colHide[k], action: function () { win.toggleCol(k); } }); })(names[i][0], names[i][1]);
        rows.push({ separator: true });
        rows.push({ label: qsTr("Reset column widths"), icon: "refresh",
                    enabled: win.colW.size !== win.colDefault.size || win.colW.kind !== win.colDefault.kind || win.colW.date !== win.colDefault.date,
                    action: function () { win.colW = Object.assign({}, win.colDefault); win.savePrefs(); } });
        rows.push({ separator: true });
        rows = rows.concat(win.sortSubEntries(pn));
        return rows;
    }

    // ── tabs and panes ───────────────────────────────────────────────
    // tabs: [{ left: Pane, right: Pane | null, focus: 0 | 1 }]. P = the pane keys and the toolbar act on.
    property var tabs: []
    property int tabIndex: 0
    property var ap: null
    property var visPanes: []
    property var closedTabs: []                 // paths, newest last (Ctrl+Shift+T)
    property int paneSerial: 0
    readonly property var at: (win.tabIndex >= 0 && win.tabIndex < win.tabs.length) ? win.tabs[win.tabIndex] : null
    // A tab is a plain object ({left, right, focus}): giving it a second pane changes nothing QML can see,
    // so everything read off a tab also reads layoutRev (bumped in relayout / focusPane). Without it `split`
    // stayed false with two panes on screen, and Tab / "Copy to other pane" / the toolbar light never woke up.
    property int layoutRev: 0
    readonly property bool split: { win.layoutRev; return !!(win.at && win.at.right); }
    readonly property var otherPane: { win.layoutRev; return !win.at || !win.at.right ? null : (win.ap === win.at.left ? win.at.right : win.at.left); }
    property var lockedDevs: ({})               // device path -> true once udisks said "an administrator must unlock this"

    // ── pick mode (other apps ask Files for a file) ──────────────────
    property bool pickMode: false
    readonly property bool keepAlive: win.pickMode          // AppSlot: an app is waiting for this dialog's answer
    // AppSlot: a copy / move / rename / delete on its way, a sheet open (a name half typed, a question not answered), or files cut
    // and not yet pasted (the move is only done at the paste)
    readonly property bool busy: win.opBusy || win.opQueue.length > 0 || win.sheet !== "" || win.sheetBusy || (win.clipPaths.length > 0 && win.clipOp === "cut")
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
    // Q-001f: a dialog always comes to the front, focused, on the desktop the asking app is on. His own Files
    // window, if it was open on another desktop (or minimised), is brought here for the dialog and sent back after.
    property bool pickRaise: false            // waiting for the window's compositor address to raise it
    property string pickHomeWs: ""            // the desktop his window was on before the dialog brought it here
    property string pickHomeAddr: ""
    property string pickBusyFrom: ""          // HF1: the waiting request already raised the dialog that is up
    onHyprAddressChanged: if (win.pickRaise && win.hyprAddress !== "") win.raisePick()
    function raisePick() {
        if (!win.pickMode) { win.pickRaise = false; return; }
        if (win.hyprAddress === "") { win.pickRaise = true; return; }    // not mapped yet: onHyprAddressChanged
        win.pickRaise = false;
        var a = win.hyprAddress;
        WinCtl.sync(function () {
            if (!win.pickMode || win.hyprAddress !== a) return;
            var w = WinCtl.win(a), m = WinCtl.focusedMon();
            if (w && m) {
                var away = w.special || (m.wsId > 0 && w.wsId > 0 && w.wsId !== m.wsId);
                if (away && win.pickWasOpen && win.pickHomeWs === "") {
                    win.pickHomeWs = w.special ? String(w.wsName) : String(w.wsId);    // e.g. special:minimized
                    win.pickHomeAddr = a;
                }
                if (away && !w.special) WinCtl.toDesktop(a, String(m.wsId));
            }
            WinCtl.focus(a);                  // focus.special: pulls a minimised window to this desktop first
        });
    }
    // the real on-screen state for the portal: shown and known to the compositor (or no compositor to ask)
    readonly property bool pickMapped: win.visible && (win.hyprAddress !== "" || !WinCtl.haveHypr || win.pickToplevelSeen)
    readonly property bool pickToplevelSeen: {
        if (!win.visible) return false;
        var t = String(win.title || "").trim();
        for (var i = 0; i < WinCtl.wins.length; i++) {
            var w = WinCtl.wins[i];
            if (String(w.cls).toLowerCase() === "org.quickshell" && (w.title === t || w.initTitle === t)) return true;
        }
        return false;
    }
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
    // The helper printed its last line (the step or transfer is over) but may still be exiting. The next
    // queued job starts only from transferProc's onExited, so the old helper's exit is never mistaken for
    // the new one dying, and a new helper never replaces one that is still running (Q-017c round 2, D2).
    property bool xferFinalSeen: false
    property var xferPolicy: ({})
    property var xferPending: null              // { op, dest, paths, clashes, i }
    // Log out / restart / shut down (SessionEnd.qml, 2026-12-04): a copy or move in flight HOLDS the session
    // end ("Files · Copying 3 items · 45 %"), so it is never cut off mid-file; Cancel or the end of the
    // transfer releases it. A click on the row in the session card brings Files forward.
    // A queued job keeps the hold too, so the instant between one job's end and the next one's start never lets a
    // log-out through (Q-017c round 2, D2).
    readonly property string _holdReason: win.xferActive
        ? qsTr("%1 %2 · %3 %").arg(win.xferVerb())
              .arg(win.xferCount === 1 ? qsTr("1 item") : qsTr("%1 items").arg(win.xferCount))
              .arg(Math.round(win.xferProgress * 100))
        : win.xferQueue.length ? qsTr("%1 more waiting").arg(win.xferQueue.length) : ""
    on_HoldReasonChanged: {
        if (win._holdReason !== "") Bus.holdSession("files-xfer", qsTr("Files"), win._holdReason, "nyxus-files");
        else Bus.releaseSession("files-xfer");
    }
    Component.onDestruction: Bus.releaseSession("files-xfer")
    Connections {
        target: Bus
        function onShowSessionHold(key) {
            if (key === "files-xfer" && win.hyprAddress !== "") HyprCompat.dispatch("focuswindow address:" + win.hyprAddress);
        }
    }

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
    property string sheetErr: ""                // why the name in the prompt was refused: shown IN the sheet, which stays open
    property bool sheetBusy: false
    onSheetChanged: {
        win.sheetErr = "";
        win.sheetBusy = false;
        if (win.sheet.length) Qt.callLater(win.focusSheet);
        else if (win.open) Qt.callLater(function () { if (!win.sheet.length && win.open) body.forceActiveFocus(); });
    }
    function inSheet(it) {
        for (var p = it; p; p = p.parent) if (p === sheetLayer) return true;
        return false;
    }
    function focusSheet() {
        if (!win.sheet.length) return;
        if (!win.inSheet(body.kb)) sheetLayer.forceActiveFocus();
    }
    property var sheetData: ({})

    readonly property string homePath: Quickshell.env("HOME") || "/"
    readonly property var stepsRow: [30, 36, 44, 56]
    readonly property var stepsCell: [104, 128, 160, 200]
    readonly property bool inTrash: !!(win.ap && win.ap.inTrash)

    function io() { return Quickshell.shellPath("files-io.py"); }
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
    // ── craft v2: the foot strip's figures (pure: the tests run these three under node) ──
    // "FLAC", "PY", "ISO": a file's type as a badge; "" for a folder or a file with no extension
    function typeBadge(ent) {
        if (!ent || ent.dir) return "";
        var t = String(ent.type || "").replace(/^\./, "").toUpperCase();
        var same = { "JPEG": "JPG", "TIFF": "TIF", "HTM": "HTML", "YML": "YAML", "MPEG": "MPG", "MARKDOWN": "MD" };
        t = same[t] || t;
        return /^[A-Z0-9+]{1,5}$/.test(t) ? t : "";
    }
    // what a listing holds: { files, bytes, types: [{ t, n, kind }] }, the commonest type first
    function folderStats(list) {
        var files = 0, bytes = 0, by = {}, types = [];
        for (var i = 0; i < (list || []).length; i++) {
            var e = list[i];
            if (e.dir) continue;
            files++;
            bytes += Number(e.size) || 0;
            var t = typeBadge(e);
            if (t === "") continue;
            if (!by[t]) { by[t] = { t: t, n: 0, kind: e.kind || "" }; types.push(by[t]); }
            by[t].n++;
        }
        types.sort(function (a, b) { return b.n - a.n || (a.t < b.t ? -1 : 1); });
        return { files: files, bytes: bytes, types: types };
    }
    // how full a drive is, as a state: 0 room, 1 filling (from 75 %), 2 nearly full (from 90 %)
    function capLevel(frac) { return frac >= 0.9 ? 2 : frac >= 0.75 ? 1 : 0; }
    // choose every file of one type in the listing on screen (a second tap on the same badge lets go)
    function selectType(pn, t) {
        if (!pn) return;
        var s = {}, n = 0, had = 0, first = -1;
        for (var i = 0; i < pn.shown.length; i++) {
            if (win.typeBadge(pn.shown[i]) !== t) continue;
            s[pn.shown[i].path] = true; n++;
            if (first < 0) first = i;
            if (pn.sel[pn.shown[i].path]) had++;
        }
        var off = n > 0 && had === n && pn.selPaths.length === n;
        pn.sel = off ? ({}) : s;
        pn.anchorIdx = pn.cursorIdx = off ? -1 : first;
        body.forceActiveFocus();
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
            if (p.cols) {
                win.colW = ({ "size": p.cols.size || win.colDefault.size, "kind": p.cols.kind || win.colDefault.kind,
                              "date": p.cols.date || win.colDefault.date });
                var h = {};
                (p.cols.hide || []).forEach(function (k) { h[k] = true; });
                win.colHide = h;
            }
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
                   "previewPane": win.previewPane, "foldersFirst": win.foldersFirst,
                   "cols": { "size": win.colW.size, "kind": win.colW.kind, "date": win.colW.date, "hide": Object.keys(win.colHide) } })],
                   function () { });
    }

    // ── tabs and panes ───────────────────────────────────────────────
    function makePane(path, like) {
        win.paneSerial += 1;
        var pn = paneMaker.createObject(body.paneRow, {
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
        win.layoutRev += 1;                      // tab titles, split, otherPane re-read (the chips stay alive: a tab drag survives)
    }
    function focusPane(pn) {
        if (!pn || win.ap === pn) return;
        win.ap = pn;
        var t = win.at;
        if (t) t.focus = (pn === t.right) ? 1 : 0;
        win.layoutRev += 1;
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
    // Reorder: tab `from` lands at position `to` (drag a tab, Ctrl+Shift+PgUp/PgDn, or the tab menu).
    // The tab he is looking at stays the one he is looking at.
    function moveTab(from, to) {
        var n = win.tabs.length;
        if (win.pickMode || n < 2 || from < 0 || from >= n) return;
        to = Math.max(0, Math.min(n - 1, to));
        if (to === from) return;
        var cur = win.tabs[win.tabIndex];
        var list = win.tabs.slice();
        var t = list.splice(from, 1)[0];
        list.splice(to, 0, t);
        win.tabs = list;
        win.tabIndex = list.indexOf(cur);
        win.relayout();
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
        body.pickAcceptBtn.press();
    }
    // Enter in a dialog: a highlighted folder opens; anything else presses the dialog's button
    function pickEnter(pn) {
        var p = pn ? pn.selPaths : [];
        if (p.length === 1) {
            var e = pn.entryOf(p[0]);
            if (e && e.dir) { pn.go(e.path); return; }
            if (e && win.pickKind === "save") win.pickName = e.name;
        }
        body.pickAcceptBtn.press();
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
        var homeWs = win.pickHomeWs, homeAddr = win.pickHomeAddr;
        win.pickRaise = false; win.pickHomeWs = ""; win.pickHomeAddr = ""; win.pickBusyFrom = "";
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
        // his window goes back to the desktop it was on before the dialog brought it over
        if (wasOpen && homeWs !== "" && homeAddr !== "" && win.hyprAddress === homeAddr && win.visible)
            WinCtl.toDesktop(homeAddr, homeWs);
    }
    // A dialog starts (IPC pickx / pick). o: { dir, kind, multiple, name, title, accept, filters, filter, fallback }
    function startPick(outPath, o) {
        // one dialog at a time: show the one that is up. Q-001g HF1: raise it ONCE per waiting request — the portal
        // asks again every 150 ms, and raising on every retry stole focus from every other window (focus trap).
        if (win.pickMode) {
            Bus.filesOpen = true;
            if (String(outPath) !== win.pickBusyFrom) { win.pickBusyFrom = String(outPath); win.raisePick(); }
            return "busy";
        }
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
        win.pickHomeWs = ""; win.pickHomeAddr = "";
        Bus.filesOpen = true;
        win.raisePick();                      // to the front and focused, also when his window was already open elsewhere
        if (win.pickKind === "save") Qt.callLater(win.pickFocusName);
        return "pick " + win.pickKind;
    }
    // save: the caret goes to the name, with the part before the extension selected (type to rename, the extension stays)
    function pickFocusName() {
        if (!win.pickMode || win.pickKind !== "save") return;
        body.pickNameField.focusField();
        pickNameSel.restart();                  // after the field has settled its own caret (it puts it at the end)
    }
    Timer {
        id: pickNameSel
        interval: 90
        onTriggered: {
            if (!win.pickMode || win.pickKind !== "save" || !body.pickNameField.editing) return;
            var t = body.pickNameField.inputItem, dot = win.pickName.lastIndexOf(".");
            if (dot > 0) t.select(0, dot); else t.selectAll();
        }
    }
    function loadPlaces() { placeProc.running = false; placeProc.running = true; mountProc.running = false; mountProc.running = true; }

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
    // Undo / Redo run on the transfer lane (Q-017c): a big one (a move back from another drive) shows the
    // same progress card as a move, with Cancel, and holds a log-out like a copy does. A small one is done
    // before the card's 400 ms delay, so it never flashes. One at a time, queued behind a copy in flight.
    function undo() { win.step("undo"); }
    function redo() { win.step("redo"); }
    function step(kind) {
        if (win.pickMode) return;
        if (win.xferActive || win.xferPending) {
            win.xferQueue = win.xferQueue.concat([{ "op": kind, "dest": "", "paths": [] }]);
            win.say(kind === "undo" ? qsTr("Queued: Undo after the current one") : qsTr("Queued: Redo after the current one"));
            return;
        }
        if (transferProc.running) {             // the last helper has finished but not exited yet: start on its exit
            win.xferQueue = [{ "op": kind, "dest": "", "paths": [] }].concat(win.xferQueue);
            return;
        }
        win.xferOp = kind;
        win.xferProgress = 0;
        win.xferBytes = 0;
        win.xferTotal = 0;
        win.xferSpeed = 0;
        win.xferName = "";
        win.xferPhase = "copy";
        win.xferIndex = 0;
        win.xferCount = 1;
        win.xferActive = true;
        win.xferCancelling = false;
        win.xferT0 = Date.now();
        xferShowTimer.restart();
        transferProc.command = ["python3", win.io(), kind];
        win.xferFinalSeen = false;
        transferProc.running = true;
    }
    function stepDone(r) {
        win.xferFinalSeen = true;
        win.xferActive = false;
        win.xferShow = false;
        win.xferCancelling = false;
        if (r.ok) win.say(r.op === "undo" ? qsTr("Undid: %1").arg(r.label) : qsTr("Redid: %1").arg(r.label));
        else win.say(r.error || (r.op === "undo" ? qsTr("Could not undo") : qsTr("Could not redo")));
        win.undoLabel = r.nextUndo || "";
        win.redoLabel = r.nextRedo || "";
        if (r.ok) Quickshell.execDetached(["python3", Quickshell.shellPath("startfind.py"), "ensure", "60"]);
        DiskGuardian.checkSoon();
        win.refreshAll();
        if (!transferProc.running) Qt.callLater(win.nextQueued);   // else onExited starts it
    }
    // "Moving" / "Copying" / "Undoing" / "Redoing": the card's verb and the log-out hold's
    function xferVerb() {
        return win.xferOp === "move" ? qsTr("Moving") : win.xferOp === "copy" ? qsTr("Copying")
             : win.xferOp === "undo" ? qsTr("Undoing") : qsTr("Redoing");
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
    // ── read-only folders (a read-only mount, a folder he may not write to) ──
    // The listing says `writable`; a read-only pane offers no write actions (GRAMMAR 9c: not shown), and the
    // keys / drops that would write there say why instead of failing half-way in the helper.
    function roPane(pn) { return !!pn && !pn.virtualView && pn.currentPath.length > 0 && !pn.loadError.length && pn.writable === false; }
    function roDir(path) {
        for (var i = 0; i < win.tabs.length; i++) {
            var t = win.tabs[i];
            if (t.left && t.left.currentPath === path && win.roPane(t.left)) return true;
            if (t.right && t.right.currentPath === path && win.roPane(t.right)) return true;
        }
        return false;
    }
    function roSay(path) {
        win.say(qsTr("“%1” is read-only: you can open and copy from it, but not change it.").arg(win.baseName(path) || path));
    }
    function trashSelected(pn) {
        pn = pn || win.ap;
        if (!pn || pn.inTrash || pn.virtualView && !pn.searchMode && !pn.inRecent && !pn.inStarred) return;
        if (win.roPane(pn)) { if (pn.selPaths.length) win.roSay(pn.currentPath); return; }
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
        if (op === "cut" && !paths && win.roPane(pn)) { win.roSay(pn.currentPath); return; }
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
        if (win.roDir(dest)) { win.roSay(dest); return; }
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
        if (win.roDir(dest)) { win.roSay(dest); return; }
        if (op === "move" && paths.length && win.roDir(win.parentOf(paths[0]))) { win.roSay(win.parentOf(paths[0])); return; }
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
        if (transferProc.running) {             // the last helper has finished but not exited yet: start on its exit
            win.xferQueue = [{ "op": op, "dest": dest, "paths": clean }].concat(win.xferQueue);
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
        if (!win.xferQueue.length || win.xferActive || win.xferPending || transferProc.running) return;
        var j = win.xferQueue[0];
        win.xferQueue = win.xferQueue.slice(1);
        if (j.op === "undo" || j.op === "redo") win.step(j.op);
        else win.transfer(j.op, j.dest, j.paths);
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
        win.xferFinalSeen = false;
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
        if (j.final) { win.stepDone(j); return; }       // the last line of an Undo / Redo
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
            win.xferFinalSeen = true;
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
            if (!transferProc.running) Qt.callLater(win.nextQueued);   // else onExited starts it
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
        if (win.roDir(dest)) { drop.accepted = false; win.roSay(dest); return; }
        // Ctrl held = copy. Otherwise a drag MOVES on the same drive and COPIES to another drive (a USB stick,
        // a network folder), as Explorer / Finder / Nautilus do: the helper compares the drives first.
        // A source that cannot be moved (a read-only app's drag) is always copied.
        var copy = win.ownDrag ? drop.proposedAction === Qt.CopyAction : !(drop.supportedActions & Qt.MoveAction);
        drop.accept(copy ? Qt.CopyAction : Qt.MoveAction);
        if (copy) { win.transfer("copy", dest, paths); return; }
        win.runOp(["samedev", dest].concat(paths), function (r) {
            win.transfer(r.ok && r.same ? "move" : "copy", dest, paths);
        });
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
    // ── inline names (Explorer / Finder): the name is typed in the row itself ──
    // List and grid views edit in place; the columns view (its rows are not the pane's own list) keeps the sheet.
    function inlineOk(pn) { return !!pn && !pn.virtualView && (pn.viewMode === "list" || pn.viewMode === "grid") && !win.pickMode; }
    function startInline(pn, path) {
        if (!pn || !pn.entryOf(path)) return false;
        for (var i = 0; i < pn.shown.length; i++)
            if (pn.shown[i].path === path) { pn.selectOnly(path, i); pn.reveal(i); break; }
        pn.editErr = "";
        pn.editText = win.baseName(path);
        pn.editFresh = true;
        pn.editPath = path;
        return true;
    }
    function cancelInline(pn) {
        if (!pn) return;
        pn.editPath = ""; pn.editErr = ""; pn.editText = ""; pn.editBusy = false;
        body.forceActiveFocus();
    }
    function commitInline(pn) {
        if (!pn || !pn.editPath.length || pn.editBusy) return;
        var path = pn.editPath, name = String(pn.editText || "").trim();
        if (!name.length || name === win.baseName(path)) { win.cancelInline(pn); return; }
        if (name.indexOf("/") >= 0 || name === "." || name === "..") {
            pn.editErr = name.indexOf("/") >= 0 ? qsTr("A name cannot contain “/”.") : qsTr("That name cannot be used.");
            return;
        }
        pn.editBusy = true;
        win.runOp(["rename", path, name], function (r) {
            pn.editBusy = false;
            if (!r.ok) { pn.editErr = r.error || qsTr("That did not work."); return; }   // stays open: fix it in place
            pn.editPath = ""; pn.editErr = ""; pn.editText = "";
            win.say(qsTr("Renamed to “%1”").arg(name), true);
            pn.selectAfter = r.path;
            win.refreshAll();
            body.forceActiveFocus();
        });
    }
    // New folder / New file: made at once with a free name ("New folder", "New folder (2)" …), then its name box opens.
    function freeName(pn, kind) {
        var base = kind === "mkdir" ? qsTr("New folder") : qsTr("New file"), ext = kind === "mkdir" ? "" : ".txt";
        var taken = {};
        for (var i = 0; i < pn.entries.length; i++) taken[String(pn.entries[i].name).toLowerCase()] = true;
        var n = base + ext;
        for (var k = 2; taken[n.toLowerCase()] && k < 1000; k++) n = base + " (" + k + ")" + ext;
        return n;
    }
    function askNew(kind) {
        var pn = win.ap;
        if (!pn || pn.virtualView || !pn.currentPath.length) { win.say(qsTr("Open a folder first")); return; }
        if (win.roPane(pn)) { win.roSay(pn.currentPath); return; }
        if (win.inlineOk(pn)) {
            pn.endEdit();
            var name = win.freeName(pn, kind);
            var dest = (pn.currentPath === "/" ? "" : pn.currentPath) + "/" + name;
            win.runOp([kind, dest], function (r) {
                if (!r.ok) { win.say(r.error || qsTr("That did not work.")); return; }
                win.say(kind === "mkdir" ? qsTr("Folder “%1” made").arg(name) : qsTr("File “%1” made").arg(name), true);
                pn.selectAfter = r.path;
                pn.editAfter = r.path;
                win.refreshAll();
            });
            return;
        }
        win.sheetAction = kind;
        win.sheetTitle = kind === "mkdir" ? qsTr("New folder") : qsTr("New empty file");
        win.sheetTarget = pn.currentPath;
        win.sheetSeed = kind === "mkdir" ? qsTr("New folder") : qsTr("New file.txt");
        win.sheet = "prompt";
    }
    function askRename(path) {
        if (!path || (win.ap && win.ap.inTrash)) return;
        if (win.inlineOk(win.ap) && win.startInline(win.ap, path)) return;
        win.sheetAction = "rename";
        win.sheetTitle = qsTr("Rename");
        win.sheetTarget = path;
        win.sheetSeed = win.baseName(path);
        win.sheet = "prompt";
    }
    function askRenameSel() {
        var pn = win.ap;
        if (!pn || pn.inTrash || !pn.selPaths.length) return;
        if (win.roPane(pn)) { win.roSay(pn.currentPath); return; }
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
                Qt.callLater(function () { (win.cnUser.length ? cnPassField : sheetLayer.cnUserField).focusField(); });
                return;
            }
            if (r && r.needs === "question") { win.cnQuestion = String(r.question || ""); win.cnChoices = r.choices || []; return; }
            win.cnErr = (r && r.error) ? String(r.error) : qsTr("Could not connect.");
            if (r && r.wrong) { win.cnLogin = true; win.cnPass = ""; Qt.callLater(function () { sheetLayer.cnPassField.focusField(); }); }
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
        if (name.indexOf("/") >= 0 || name === "." || name === "..") {
            win.sheetErr = name.indexOf("/") >= 0 ? qsTr("A name cannot contain “/”.") : qsTr("That name cannot be used.");
            return;
        }
        if (win.sheetBusy) return;
        var pn = win.ap;
        // A refused name (taken, too long, no permission) keeps the sheet open with the reason under the
        // box, so the name can be fixed in place. It used to close and leave one dim line in the footer.
        function refused(r) {
            win.sheetBusy = false;
            if (win.sheet === "prompt" && win.sheetAction === act) win.sheetErr = r.error || qsTr("That did not work.");
            else win.say(r.error);
        }
        if (act === "rename") {
            if (name === win.baseName(target)) { win.closeSheet(); return; }
            win.sheetBusy = true;
            win.runOp(["rename", target, name], function (r) {
                if (!r.ok) { refused(r); return; }
                win.closeSheet();
                win.say(qsTr("Renamed to “%1”").arg(name), true);
                if (pn) pn.selectAfter = r.path;
                win.refreshAll();
            });
        } else {
            var dest = (target === "/" ? "" : target) + "/" + name;
            win.sheetBusy = true;
            win.runOp([act, dest], function (r) {
                if (!r.ok) { refused(r); return; }
                win.closeSheet();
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
        win.sheetErr = "";
        win.sheetBusy = false;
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
            win.say(r.message || r.error || "");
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
    // Bookmarks keep his order: Move up / down (menu) re-orders them in the GTK bookmarks files.
    function moveBookmark(path, dir) {
        win.runOp(["bookmark", dir < 0 ? "up" : "down", path], function (r) {
            if (!r.ok) win.say(r.error || qsTr("That bookmark cannot move further."));
            win.loadPlaces();
        });
    }
    // Folders dropped on the rail's "Add bookmark" row each become a bookmark (files are refused by the helper).
    function dropBookmarks(drop) {
        var n = 0;
        for (var i = 0; i < drop.urls.length; i++) {
            var p = win.uriPath(drop.urls[i]);
            if (p.length) { win.addBookmark(p); n++; }
        }
        if (n) drop.accept(Qt.LinkAction);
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
            if (!r.ok) {
                // Opening it would need an administrator's password. Files never asks for one: the drive stays
                // in the sidebar, marked locked, and the line below says why.
                if (r.needsAdmin && info.dev) { var lk = Object.assign({}, win.lockedDevs); lk[info.dev] = true; win.lockedDevs = lk; }
                win.say(r.needsAdmin ? qsTr("“%1” is locked: opening it needs an administrator, and Files does not ask for that password. It stays listed here.").arg(info.label)
                                     : (r.error || qsTr("It could not be mounted.")));
                return;
            }
            if (info.dev && win.lockedDevs[info.dev]) { var ul = Object.assign({}, win.lockedDevs); delete ul[info.dev]; win.lockedDevs = ul; }
            win.say(r.message || qsTr("Mounted."));
            if (r.path && r.path.length) win.go(r.path);
        });
    }
    function unmountDev(info) {
        var key = (info.uri && info.uri.length) ? info.uri : info.path;
        if (!key || !key.length) return;
        // Panes showing the drive step out first (so Files itself does not keep it busy). If the
        // unmount is refused (busy, needs an administrator, no answer) they go back where they were.
        var moved = [];
        for (var i = 0; i < win.tabs.length; i++)
            [win.tabs[i].left, win.tabs[i].right].forEach(function (pn) {
                if (pn && info.path && info.path.length && (pn.currentPath === info.path || pn.currentPath.indexOf(info.path + "/") === 0)) {
                    moved.push({ pn: pn, path: pn.currentPath });
                    pn.go(win.homePath, true, true);
                }
            });
        win.runOp(["unmount", key, info.removable ? "1" : "0", info.dev || ""], function (r) {
            win.say(r.ok ? (r.message || qsTr("Unmounted.")) : (r.error || qsTr("It could not be unmounted.")));
            if (!r.ok)
                moved.forEach(function (m) {
                    // still Home, or the Home listing has not even landed yet (a fast refusal): go back.
                    // A pane he has taken somewhere else since is left alone.
                    try {
                        if (m.pn && (m.pn.currentPath === win.homePath || m.pn.currentPath === m.path)) m.pn.go(m.path, true, true);
                    } catch (e) { }   // its tab may be closed by now
                });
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
        var rw = !win.roPane(pn);                 // a read-only folder: open / copy / properties only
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
        rows.push({ label: qsTr("Cut"), icon: "x", hint: "Ctrl+X", enabled: rw, action: function () { win.clipSet("cut", sel); } });
        rows.push({ label: qsTr("Copy"), icon: "copy", hint: "Ctrl+C", action: function () { win.clipSet("copy", sel); } });
        if (isDir && !many)
            rows.push({ label: qsTr("Paste into folder"), icon: "clip", enabled: win.clipHas && rw, action: function () { win.paste(path); } });
        rows.push({ label: qsTr("Duplicate"), icon: "copy", enabled: rw, action: function () { win.duplicate(sel); } });
        if (win.split && win.otherPane && !win.otherPane.virtualView) {
            rows.push({ label: qsTr("Copy to other pane"), icon: "swap", enabled: !win.roPane(win.otherPane),
                        action: function () { win.transfer("copy", win.otherPane.currentPath, sel); } });
            rows.push({ label: qsTr("Move to other pane"), icon: "swap", enabled: rw && !win.roPane(win.otherPane),
                        action: function () { win.transfer("move", win.otherPane.currentPath, sel); } });
        }
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Rename %1 items…").arg(n) : qsTr("Rename…"), icon: "pen", hint: "F2", enabled: rw,
                    action: function () { many ? win.askBatch(sel) : win.askRename(path); } });
        rows.push({ label: win.allStarred(sel) ? qsTr("Remove from Starred") : qsTr("Add to Starred"), icon: "star",
                    action: function () { win.star(sel, !win.allStarred(sel)); } });
        if (isDir && !many)
            rows.push({ label: qsTr("Add to sidebar"), icon: "bookmark", action: function () { win.addBookmark(path); } });
        rows.push({ label: many ? qsTr("Make links") : qsTr("Make link"), icon: "share", hint: "Ctrl+M", enabled: rw,
                    action: function () { win.makeLink(sel); } });
        if (!(isDir && !many))
            rows.push({ label: qsTr("Send to a nearby device…"), icon: "phone",
                        action: function () { NearbyShare.openSendMenu(sel, null); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Compress…"), icon: "box", enabled: rw, action: function () { win.askCompress(sel); } });
        if (win.allArchives(sel)) {
            rows.push({ label: qsTr("Extract here"), icon: "box", enabled: rw, action: function () { win.extract("here", sel); } });
            rows.push({ label: qsTr("Extract to folder"), icon: "folder", enabled: rw, action: function () { win.extract("folder", sel); } });
            if (!many)
                rows.push({ label: qsTr("Open in Archive"), icon: "box", action: function () { win.openInArchive(path); } });
        }
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Copy paths") : qsTr("Copy path"), icon: "copy", hint: "Ctrl+Shift+C",
                    action: function () { win.selOp(["copypath"].concat(sel)); } });
        if (pn.virtualView)
            rows.push({ label: qsTr("Show in folder"), icon: "folder", enabled: !many, action: function () { pn.showInFolder(path); } });
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Move %1 items to Trash").arg(n) : qsTr("Move to Trash"), icon: "trash", hint: "Del", enabled: rw,
                    danger: true, confirm: false, why: "recoverable", action: function () { win.trashPaths(sel); } });
        rows.push({ label: many ? qsTr("Delete %1 items permanently…").arg(n) : qsTr("Delete permanently…"), icon: "x", enabled: rw,
                    danger: true, confirm: false, why: "asks-itself", action: function () { win.askDelPerm(sel); } });
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Properties of %1 items").arg(n) : qsTr("Properties"), icon: "info", hint: "Alt+Enter",
                    action: function () { win.showProps(sel); } });
        return rows;
    }
    function newEntries() {
        var rows = [
            { label: qsTr("Folder"), icon: "folder", art: "folder", hint: "Ctrl+Shift+N", action: function () { win.askNew("mkdir"); } },
            { label: qsTr("Empty file"), icon: "file", action: function () { win.askNew("touch"); } }
        ];
        if (win.templates.length) {
            rows.push({ separator: true });
            for (var i = 0; i < win.templates.length; i++) {
                (function (t) {
                    rows.push({ label: t.name, icon: win.glyphName({ "kind": t.kind }), art: LookIcons.fileArt(String(t.path || t.name || ""), false), action: function () { win.newFrom(t.path); } });
                })(win.templates[i]);
            }
        }
        rows.push({ separator: true });
        rows.push({ label: win.templates.length ? qsTr("Open Templates folder") : qsTr("Templates: put files in ~/Templates"),
                    icon: "folder", art: win.templates.length ? "folder" : "", action: function () { win.go(win.homePath + "/Templates"); } });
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
            rows.push({ label: qsTr("New"), icon: "plus", enabled: !win.roPane(pn), items: win.newEntries() });
            rows.push({ label: qsTr("Paste"), icon: "clip", hint: "Ctrl+V", enabled: win.clipHas && !win.roPane(pn), action: function () { win.paste(pn.currentPath); } });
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
            var bi = -1;
            for (var b = 0; b < win.bookmarks.length; b++) if (win.bookmarks[b].path === info.path) { bi = b; break; }
            rows.push({ separator: true });
            rows.push({ label: qsTr("Move up"), icon: "up", enabled: bi > 0, action: function () { win.moveBookmark(info.path, -1); } });
            rows.push({ label: qsTr("Move down"), icon: "chevd", enabled: bi >= 0 && bi < win.bookmarks.length - 1,
                        action: function () { win.moveBookmark(info.path, 1); } });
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
            { label: qsTr("Move tab left"), icon: "chevl", hint: "Ctrl+Shift+PgUp", enabled: i > 0, action: function () { win.moveTab(i, i - 1); } },
            { label: qsTr("Move tab right"), icon: "chev", hint: "Ctrl+Shift+PgDn", enabled: i < win.tabs.length - 1, action: function () { win.moveTab(i, i + 1); } },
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
        if (!pn.virtualView && !win.roPane(pn)) rows.push({ label: qsTr("New"), icon: "plus", items: win.newEntries() });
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
        if (pn && pn.editPath.length) return true;          // a name is being typed in a row: its box owns the keys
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
                if (body.pickNameField.editing) return true;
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
            if (ctrl && shift) { win.moveTab(win.tabIndex, win.tabIndex - 1); return true; }
            if (ctrl) { win.cycleTab(-1); return true; }
            pn.moveCursor(-pn.pageRows(), shift); return true;
        case Qt.Key_PageDown:
            if (ctrl && shift) { win.moveTab(win.tabIndex, win.tabIndex + 1); return true; }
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
        case Qt.Key_M: if (ctrl && pn.selPaths.length && !pn.inTrash) { if (win.roPane(pn)) win.roSay(pn.currentPath); else win.makeLink(pn.selPaths); return true; } break;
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
            if (win.roPane(pn)) { if (pn.selPaths.length) win.roSay(pn.currentPath); return true; }
            if (shift || pn.inTrash) { win.askDelPerm(pn.selPaths); return true; }
            win.trashSelected(pn);
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (alt && pn.selPaths.length) { win.showProps(pn.selPaths); return true; }
            win.openSelected(pn, ctrl);
            return true;
        // Backspace goes UP one folder (the parent), like Alt+Up; Alt+Left is Back. In a search or a virtual view
        // (Trash / Recent / Starred) there is no parent, so it goes Back instead.
        case Qt.Key_Backspace:
            if (pn.typeBuf.length) { pn.typeBuf = pn.typeBuf.slice(0, -1); return true; }
            if (pn.virtualView) pn.back(); else pn.up();
            return true;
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

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "files"
        function ready(): string { return "ready"; }
        function engage(): string {
            if (win.pickMode) { Bus.filesOpen = true; win.raisePick(); return "dialog"; }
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
            // mapped / out (Q-001f): the portal answers Cancel when the dialog is up but not really on screen,
            // or is not its own, so no app can wait for ever on a dialog nobody can see
            return JSON.stringify({ "on": win.pickMode, "mapped": win.pickMode && win.pickMapped, "out": win.pickOut,
                                    "visible": win.visible, "address": win.hyprAddress, "kind": win.pickKind, "multiple": win.pickMultiple, "dir": win.pickDir,
                                    "name": win.pickName, "list": win.pickList, "ready": win.pickReady, "clash": win.pickClash,
                                    "button": win.pickButton, "headline": win.pickHeadline, "hint": win.pickHint,
                                    "filters": win.pickFilters.map(function (f) { return f.name; }), "filter": win.pickFilterAt,
                                    "shown": win.ap ? win.ap.shown.map(function (e) { return e.name; }) : [],
                                    "tabs": win.tabs.length, "tab": win.tabIndex, "open": Bus.filesOpen,
                                    "nameFocus": body.pickNameField.editing, "nameSel": body.pickNameField.inputItem.selectedText });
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
                                    "xfer": win.xferActive, "xferShown": win.xferShow, "xferOp": win.xferOp, "queued": win.xferQueue.length, "typeBuf": pn ? pn.typeBuf : "",
                                    "cursor": (pn && pn.cursorIdx >= 0 && pn.cursorIdx < pn.shown.length) ? pn.shown[pn.cursorIdx].name : "",
                                    "preview": win.previewPath, "network": win.network.length,
                                    "sel": pn ? pn.selPaths.slice(0, 40).map(function (x) { return win.baseName(x); }) : [],
                                    "clipHas": win.clipHas, "inTrash": win.inTrash,
                                    "undo": win.undoLabel, "redo": win.redoLabel,
                                    "order": win.tabs.map(function (t) { return win.baseName(t.left.currentPath); }),
                                    "other": win.otherPane ? win.otherPane.currentPath : "",
                                    "locked": Object.keys(win.lockedDevs) });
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
        property bool slotIgnore: true
        running: win.visible
        command: ["gdbus", "monitor", "--system", "--dest", "org.freedesktop.UDisks2"]
        stdout: SplitParser {
            onRead: function (line) {
                if (/InterfacesAdded|InterfacesRemoved|MountPoints/.test(String(line))) placesSettle.restart();
            }
        }
    }
    Timer { id: placesSettle; interval: 600; onTriggered: if (win.visible) win.loadPlaces() }

    // ── T-0147: the drive a folder is on, and the link that drive sits on ─────────────────────────────────────────
    // A plugged-in drive says the speed its USB link REALLY runs at, so a fast drive on a slow port or cable is noticed
    // (the audit of Dec 23). It is the kernel's own figure (/sys: megabits a second), read when the list of drives
    // arrives or changes: never on a clock, never as root, nothing is written. A drive that is not on USB has none.
    property var links: ({})                   // block name ("sdb1", "mapper/x") -> megabits a second
    property bool linksRead: false
    onDevicesChanged: if (!linkProc.running) linkProc.running = true
    Process {
        id: linkProc
        running: false
        command: ["timeout", "3", "sh", "-c",
            'for q in /sys/class/block/*; do n=${q##*/}; p=$q; '
          + 'if [ -r "$q/dm/name" ]; then n="mapper/$(cat "$q/dm/name")"; s=$(ls "$q/slaves" 2>/dev/null | head -n 1); [ -n "$s" ] || continue; p=/sys/class/block/$s; fi; '
          + 'd=$(readlink -f "$p" 2>/dev/null) || continue; case "$d" in */usb[0-9]*) ;; *) continue;; esac; '
          + 'while [ -n "$d" ] && [ ! -r "$d/speed" ]; do d=${d%/*}; done; '
          + '[ -n "$d" ] && printf "%s\\t%s\\n" "$n" "$(cat "$d/speed" 2>/dev/null)"; done; exit 0']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = {}, L = String(this.text).split("\n");
                for (var i = 0; i < L.length; i++) {
                    var f = L[i].split("\t");
                    if (f.length === 2 && Number(f[1]) > 0) out[f[0]] = Number(f[1]);
                }
                win.links = out;
                win.linksRead = true;
            }
        }
    }
    // megabits a second for a drive from the list (0 = not on USB, or the kernel does not say)
    function linkSpeed(info) {
        var d = String(info && info.dev || "");
        if (d.indexOf("/dev/") !== 0) return 0;
        var v = win.links[d.substring(5)];
        return v === undefined ? 0 : v;
    }
    // the link's speed in the words people know it by (the same words Settings > USB uses)
    function speedText(mb) {
        var n = Number(mb);
        return !(n > 0) ? "" : n >= 1000 ? qsTr("%1 Gbit/s").arg(n / 1000) : qsTr("%1 Mbit/s").arg(n);
    }
    function speedName(mb) { var n = Number(mb); return !(n > 0) ? "" : n >= 5000 ? "USB 3" : n >= 480 ? "USB 2" : "USB 1"; }
    // The kernel's own table of what is mounted where (read with the places, and again when the drives change; never
    // on a clock): it is what says which filesystem a folder is REALLY on, also for a drive mounted inside Home, a
    // share, /tmp or /boot, which the list of drives does not know.
    property var mounts: []                    // [{ dev, path, ro }]
    function readMounts(text) {
        var out = [], L = String(text || "").split("\n");
        for (var i = 0; i < L.length; i++) {
            var f = L[i].split(" ");
            if (f.length < 4 || f[1].charAt(0) !== "/") continue;
            // the kernel writes a space, tab, newline and backslash in a path as \040 \011 \012 \134
            var path = f[1].replace(/\\([0-7]{3})/g, function (m, o) { return String.fromCharCode(parseInt(o, 8)); });
            out.push({ "dev": f[0], "path": path, "ro": ("," + f[3] + ",").indexOf(",ro,") >= 0 });
        }
        return out;
    }
    // the mount a folder lies in: the deepest one whose folder holds it; of several on one folder the last wins,
    // as it does for the kernel
    function mountOf(path) {
        var p = String(path || ""), best = null;
        for (var i = 0; i < win.mounts.length; i++) {
            var m = win.mounts[i].path;
            if ((m === "/" || p === m || p.indexOf(m + "/") === 0) && (best === null || m.length >= best.path.length)) best = win.mounts[i];
        }
        return best;
    }
    // the drive a folder is on. A drive or share from the lists when it is the deepest mount holding the folder;
    // this computer's own disk ONLY when the folder really is on the filesystem / is on; anything else (a drive
    // mounted elsewhere, a share the lists do not know, a table not read yet) is a drive WITHOUT a name, so one
    // drive's figures never stand under another drive's name.
    function driveOf(path) {
        var p = String(path || ""), best = null, lists = [win.devices, win.network];
        if (p.charAt(0) !== "/") return null;
        for (var k = 0; k < lists.length; k++)
            for (var i = 0; i < lists[k].length; i++) {
                var m = String(lists[k][i].path || "");
                if (m.length > 1 && (p === m || p.indexOf(m + "/") === 0) && (best === null || m.length > String(best.path).length)) best = lists[k][i];
            }
        var at = win.mountOf(p), root = win.mountOf("/");
        if (best !== null && (at === null || at.path.length <= String(best.path).length)) return best;
        if (at !== null && root !== null && (at.path === "/" || (at.dev === root.dev && at.dev.charAt(0) === "/"))) return win.computer;
        return { "kind": "other", "label": "", "path": at !== null ? at.path : "", "dev": at !== null ? at.dev : "", "removable": false };
    }
    // the DRIVE is read-only (mounted so), which is not the same as a folder you may not write to
    function roDrive(path) { var at = win.mountOf(path); return at !== null && at.ro === true; }
    Process {
        id: mountProc
        running: false
        command: ["timeout", "3", "cat", Quickshell.env("NYXUS_FILES_MOUNTS") || "/proc/self/mounts"]
        stdout: StdioCollector { onStreamFinished: win.mounts = win.readMounts(String(this.text)) }
    }
    // a drive's picture in the icon set: what it IS decides, so the same drive has one picture in the rail and on the stage
    function driveArt(info) {
        if (!info || info.kind === "root") return "drive-harddisk";
        if (info.kind === "phone") return "smartphone";
        if (info.kind === "network") return "network-server";
        var d = String(info.dev || "");
        if (d.indexOf("/dev/mmcblk") === 0) return "media-flash-sd-mmc";
        if (win.linkSpeed(info) > 0) return "drive-removable-media-usb";
        return info.removable ? "drive-removable-media" : "drive-harddisk";
    }
    // a kind of file's picture in the icon set ("" = the set has none: the line mark stays)
    readonly property var kindArt: ({ "folder": "folder", "image": "image-x-generic", "video": "video-x-generic", "audio": "audio-x-generic",
                                      "archive": "application-x-archive", "pdf": "application-pdf", "code": "text-x-script",
                                      "text": "text-plain", "doc": "x-office-document" })
    function kindWord(k) {
        return k === "folder" ? qsTr("Folders") : k === "image" ? qsTr("Pictures") : k === "video" ? qsTr("Videos") : k === "audio" ? qsTr("Music")
             : k === "archive" ? qsTr("Archives") : k === "pdf" ? qsTr("PDFs") : k === "code" ? qsTr("Code") : k === "text" ? qsTr("Text")
             : k === "doc" ? qsTr("Documents") : qsTr("Other");
    }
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
            var finished = win.xferFinalSeen;
            win.xferFinalSeen = false;
            if (!finished && win.xferActive) {      // died without a final line
                var wasStep = win.xferOp === "undo" || win.xferOp === "redo";
                win.xferActive = false;
                win.xferShow = false;
                win.xferCancelling = false;
                if (wasStep) {         // the helper keeps the step until it has finished: nothing is half done
                    win.say(win.xferOp === "undo" ? qsTr("Undo stopped before it finished. Nothing was lost, and Undo is still there.")
                                                  : qsTr("Redo stopped before it finished. Nothing was lost, and Redo is still there."));
                    win.loadUndoLabels();
                } else win.say(qsTr("The copy stopped unexpectedly. Check the folder for unfinished files."));
                win.refreshAll();
            }
            Qt.callLater(win.nextQueued);      // the ONLY place a queued job starts after a helper ran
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
    Component { id: paneMaker; FiPane { win: win;} }

    // >> Body: files/FiBody.qml
    FiBody { id: body; win: win; anchors.bottomMargin: foot.visible ? foot.height + Theme.s2 : 0 }

    // ── craft v2 · THE FOOT STRIP: the drive under this folder, what the folder is made of, and what is chosen ──
    // Not in an Open / Save dialog: its foot is the dialog's own buttons.
    Item {
        id: foot
        visible: !win.pickMode
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: 28
        readonly property var pn: win.ap
        readonly property real used: foot.pn && !foot.pn.virtualView ? foot.pn.usedFrac : -1
        readonly property int level: win.capLevel(foot.used)
        readonly property var stats: win.folderStats(foot.pn ? foot.pn.shown : [])
        readonly property int chosen: foot.pn ? foot.pn.selPaths.length : 0

        // the drive: plum at the root, the light at the reading; the light turns as the drive fills
        Row {
            id: capRow
            // T-0218: not while the stage over the list shows this same drive (its room, its fill and what is wrong with it): in a
            // split, a small window or another look, where there is no stage, the drive stands here
            visible: foot.used >= 0 && !foot.pn.staged
            anchors.left: parent.left; anchors.leftMargin: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s4
            Accessible.role: Accessible.StaticText
            Accessible.name: qsTr("%1% of this drive is used").arg(Math.round(foot.used * 100))
            // T-0171: the drive beside its fill bar, the picture the bar's drive sign has
            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: 14; height: 14
                LookIcons.Art { id: capArt; anchors.centerIn: parent; size: 16; bare: true; name: "drive-harddisk" }
                SetGlyph { mx: Theme.mx; visible: !capArt.drawn; anchors.centerIn: parent; name: "disk"; size: 14; color: Theme.swaTextSoft }
            }
            Item {
                id: capBar
                anchors.verticalCenter: parent.verticalCenter
                width: win.width >= 1100 ? 168 : 112; height: 6
                property real shownFrac: Math.max(0, Math.min(1, foot.used))
                Behavior on shownFrac { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
                // T-0185: the system's one meter fill, wine into copper at every level (the owner: "i love that color");
                // nearly full is the danger colour and says so in words, so copper alone is not a warning
                property color light: foot.level === 2 ? Theme.swaDangerMi : Theme.mxBleed ? Theme.meterCopper : foot.level === 1 ? Theme.swaWarnMi : Theme.swaIcePrime
                Behavior on light { ColorAnimation { duration: Theme.durSettle } }
                Rectangle { anchors.fill: parent; radius: 3; color: Theme.mxBleed ? Theme.mbTrk : Theme.swaMatteTrackOff }
                Rectangle {
                    width: Math.max(6, Math.round(parent.width * capBar.shownFrac)); height: parent.height; radius: 3
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.mxBleed ? Theme.meterWine : Theme.calTodayPool }
                        GradientStop { position: 0.65; color: Theme.soften(capBar.light, 0.5) }
                        GradientStop { position: 1; color: capBar.light } }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: foot.level === 2 ? qsTr("%1% used, nearly full").arg(Math.round(foot.used * 100)) : qsTr("%1% used").arg(Math.round(foot.used * 100))
                color: foot.level > 0 || Theme.mxBleed ? capBar.light : Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }

        // what the folder is made of: a badge per file type, as many as there is room for; a tap chooses them all
        Row {
            id: badges
            anchors.left: capRow.visible ? capRow.right : parent.left
            // (black glass, no drive before them: they stand under the list they tell of)
            anchors.leftMargin: capRow.visible ? Theme.s7 : Theme.mxBleed ? body.workX : Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            readonly property int room: Math.max(0, Math.floor((sumPill.x - badges.x - Theme.s5) / 76))
            Repeater {
                model: foot.stats.types.slice(0, Math.min(10, badges.room))
                delegate: Item {
                    id: bdg
                    required property var modelData
                    width: Math.min(76 - Theme.s2, bdgRow.implicitWidth + 2 * Theme.s4); height: 22
                    activeFocusOnTab: bdg.activeFocus || (!win.sheet.length && !win.previewPath.length)
                    Accessible.role: Accessible.Button
                    Accessible.name: qsTr("Select all %1 files").arg(bdg.modelData.t)
                    Accessible.onPressAction: win.selectType(foot.pn, bdg.modelData.t)
                    Keys.onReturnPressed: win.selectType(foot.pn, bdg.modelData.t)
                    Keys.onSpacePressed: win.selectType(foot.pn, bdg.modelData.t)
                    Rectangle {
                        anchors.fill: parent; radius: height / 2; antialiasing: true
                        opacity: bdgTap.pressed ? 1 : bdgHov.hovered || bdg.activeFocus ? 0.9 : 0.45
                        Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.5) }
                            GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.95) } }
                    }
                    Item {
                        anchors.fill: parent
                        clip: true
                        Row {
                            id: bdgRow
                            anchors.centerIn: parent
                            spacing: Theme.s2
                            // T-0171: the kind's own sheet, small, as the rows above show it
                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 11; height: 11
                                LookIcons.Art { id: bdgArt; anchors.centerIn: parent; size: 14
                                    source: LookIcons.entryArt({ "dir": false, "kind": bdg.modelData.kind, "type": String(bdg.modelData.t || "").toLowerCase() }) }
                                SetGlyph { mx: Theme.mx; visible: !bdgArt.drawn; anchors.centerIn: parent; name: win.glyphName({ "kind": bdg.modelData.kind, "type": bdg.modelData.t }); size: 11; color: Theme.swaTextSoft }
                            }
                            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: bdg.modelData.t; color: Theme.swaTextValue
                                   font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Font.Bold; font.letterSpacing: 0.6; renderType: Theme.textCrisp }
                            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: String(bdg.modelData.n); color: Theme.swaTextLabel
                                   font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tMicro; renderType: Theme.textCrisp }
                        }
                    }
                    FocusRing { anchors.fill: parent; radius: bdg.height / 2; active: bdg.activeFocus }
                    HoverHandler { id: bdgHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: bdgTap; onTapped: win.selectType(foot.pn, bdg.modelData.t) }
                }
            }
        }

        // the size of what is here, or of what is chosen: the pill lights while something is
        Item {
            id: sumPill
            anchors.right: parent.right; anchors.rightMargin: Theme.s4
            anchors.verticalCenter: parent.verticalCenter
            width: sumT.implicitWidth + 2 * Theme.s5; height: 22
            visible: sumT.text.length > 0
            Rectangle {
                anchors.fill: parent; radius: height / 2; antialiasing: true
                opacity: foot.chosen > 0 ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } }
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, 0.95) }
                    GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0.4) } }
            }
            Text {
                id: sumT
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: !foot.pn ? "" : foot.chosen > 0
                      ? qsTr("%1 of %2 selected").arg(foot.chosen).arg(foot.pn.shown.length) + (foot.pn.selBytes > 0 ? "  ·  " + win.fmtBytes(foot.pn.selBytes) : "")
                      : foot.stats.files > 0 ? qsTr("%1 in %2").arg(win.fmtBytes(foot.stats.bytes)).arg(foot.stats.files === 1 ? qsTr("1 file") : qsTr("%1 files").arg(foot.stats.files)) : ""
                color: foot.chosen > 0 ? Theme.swaTextValue : Theme.swaTextLabel
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                font.weight: foot.chosen > 0 ? Font.DemiBold : Font.Normal
                renderType: Theme.textCrisp
            }
        }
    }

    // >> QuickLook: files/FiQuickLook.qml
    FiQuickLook { id: previewLayer; win: win }

    // >> Sheet: files/FiSheet.qml
    FiSheet { id: sheetLayer; win: win }

    // PRP-0168: Esc always closes an open sheet, even after Tab/Down moves focus onto
    // sheet controls, window chrome, or any focus stop outside FiBody.
    Shortcut {
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: win.visible && win.sheet.length > 0 && !Menu.open && !prn.shown
        onActivated: win.closeSheet()
    }

    PrintSheet { id: prn; anchors.fill: parent; z: 95
        onPrinted: function (m) { win.say(m); body.forceActiveFocus(); }
        onCancelled: body.forceActiveFocus() }
}
