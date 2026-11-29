pragma ComponentBehavior: Bound
// Nyxus Suxyn — VIEWER. GTK layout (void stage + ice filmstrip), widget
// glass. Magma is Trash only. Picture fills the well. Tape/Media untouched.
//
// Three modes on one stage (the segmented control at the left of the toolbar):
//   VIEW     zoom / pan / turn / mirror / slideshow / filmstrip / information + histogram
//   EDIT     crop, straighten, turn, mirror, brightness / contrast / saturation / warmth / filter.
//            Saved as a NEW picture (Save a copy); the original is never touched unless the person
//            chooses "Replace original", which sends it to the Trash first.
//   COMPARE  two pictures side by side with linked zoom and pan, a swipe reveal, or their difference.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Viewer")
    iconName: "nyxus-viewer"
    subtitleText: win.currentName.length ? win.currentName : qsTr("Open a picture")
    open: Bus.viewerOpen
    onDismissed: {
        if (win.editDirty) { win.askDiscard("close"); return; }
        win.closeNow();
    }
    implicitWidth: 1150
    implicitHeight: 760
    minimumSize: Qt.size(720, 480)

    property var files: []
    property int index: 0
    property string folder: ""
    property bool stripOn: true
    property bool infoOn: false
    property bool statsOn: true
    property string zoom: "fit"   // "fit" | "actual" | "custom" (custom is session-only)
    property real zoomLevel: 1.0  // used when zoom === "custom"
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 1, 1.5, 2, 3, 4, 6, 8]
    readonly property real fitScale: win.effW > 0 && win.effH > 0
        ? Math.min(1, stage.width / win.effW, stage.height / win.effH) : 1
    readonly property real curScale: win.zoom === "actual" ? 1
        : (win.zoom === "custom" ? win.zoomLevel : win.fitScale)
    property int interval: 4
    property int rot: 0
    property string flip: ""      // "" | "h" | "v" | "hv": mirrored BEFORE the turn, as the saved file is made
    readonly property bool flipH: win.flip.indexOf("h") >= 0
    readonly property bool flipV: win.flip.indexOf("v") >= 0
    property bool viewLoaded: false   // the remembered turn / mirror of THIS picture has been read
    property bool playing: false
    property string status: qsTr("Open a picture to begin.")
    property int bytes: 0
    property int mtime: 0
    property int imgW: 0
    property int imgH: 0
    property var exif: ({})
    property var meta: ({})
    property var detail: ({})
    property var hist: null
    // what the picture area shows: the original when Qt can read it, a cached
    // converted copy for HEIC / WebP / AVIF / TIFF (viewer-io.py prep)
    property string shown: ""
    property bool converting: false
    property string loadError: ""
    property var thumbs: ({})
    property bool askTrash: false
    property string notice: ""
    readonly property var nativeExts: [".png", ".jpg", ".jpeg", ".gif", ".bmp", ".svg", ".ico"]
    // size of the picture as it is drawn (a quarter turn swaps width and height)
    readonly property bool keysActive: keyHost.activeFocus
    readonly property bool sheetFocus: trashSheet.activeFocus
    readonly property int winVis: keyHost.Window.window ? keyHost.Window.window.visibility : 0
    readonly property bool turned: win.rot === 90 || win.rot === 270
    readonly property real effW: win.turned ? win.imgH : win.imgW
    readonly property real effH: win.turned ? win.imgW : win.imgH

    // ── modes ──
    property string mode: "view"          // view | edit | compare
    readonly property bool editing: win.mode === "edit"
    readonly property bool comparing: win.mode === "compare"
    // the turn / mirror a picture had when the edit began belong to the VIEW (they are remembered per picture);
    // only what is done after that counts as an unsaved change
    property int editRot0: 0
    property string editFlip0: ""
    readonly property bool editDirty: win.editing && (win.ed.changed || win.rot !== win.editRot0 || win.flip !== win.editFlip0)
    property bool editBusy: false
    property bool saveSheetOn: false
    property bool helpOn: false
    property bool discardOn: false
    property string discardThen: ""
    property var picks: []                // paths ticked in the filmstrip (Ctrl+click)

    property alias ed: editState
    property alias editFrame: eframe
    property alias mainFlick: picFlick
    property alias pairB: paneB
    ViewerEditState { id: editState }

    // ── compare ──
    property string cmpPath: ""
    property string cmpMode: "split"      // split | swipe | diff
    property bool cmpSync: true
    property real swipeAt: 0.5
    property string cmpShown: ""
    property bool cmpConverting: false
    property string cmpError: ""
    property var cmpInfo: ({})
    property var cmpDiff: null
    readonly property int cmpIndex: win.cmpPath.length ? win.files.indexOf(win.cmpPath) : -1
    readonly property string cmpName: win.baseName(win.cmpPath)

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property string current: (win.files.length && win.index >= 0 && win.index < win.files.length)
                                      ? String(win.files[win.index]) : ""
    readonly property string currentName: {
        var p = win.current;
        if (!p.length) return "";
        var i = p.lastIndexOf("/");
        return i >= 0 ? p.substring(i + 1) : p;
    }

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/viewer-io.py"; }
    function fileUrl(p) {
        var s = String(p || "");
        if (!s.length) return "";
        if (s.indexOf("file:") === 0) return s;
        return "file://" + s;
    }
    function baseName(path) {
        var s = String(path || "");
        var n = s.lastIndexOf("/");
        return n >= 0 ? s.substring(n + 1) : s;
    }
    function stemOf(name) {
        var n = String(name || ""), i = n.lastIndexOf(".");
        return i > 0 ? n.substring(0, i) : n;
    }
    function extOf(name) {
        var n = String(name || ""), i = n.lastIndexOf(".");
        return i > 0 ? n.substring(i).toLowerCase() : "";
    }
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
    // Redesign build phase, INTERACTION_GAPS §2 (the owner's list for the viewer's right-click:
    // "copy · set as wallpaper · open containing folder · delete"). Copy and Delete act on the
    // picture being shown, so they are offered only for it (a thumbnail in the strip that is not
    // the current picture gets the rows that work from a path). Nothing here is ever greyed.
    function fileContextEntries(path) {
        var rows = [];
        var isCurrent = path === win.current;
        if (isCurrent)
            rows.push({ label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyCurrent(); } });
        if (isCurrent)
            rows.push({ label: qsTr("Edit"), icon: "pen", hint: "E", action: function () { win.setMode("edit"); } });
        if (!isCurrent && win.current.length)
            rows.push({ label: qsTr("Compare with the current picture"), icon: "compare", action: function () { win.compareWith(path); } });
        if (!win.isArchivePath(path))
            rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () {
                win.say(qsTr("Setting wallpaper…"));
                Quickshell.execDetached(win.actCmd("wallpaper", path));
            } });
        rows.push({ label: qsTr("Open containing folder"), icon: "folder", cmd: win.actCmd("open-folder", path) });
        rows.push({ label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", path) });
        if (isCurrent) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Move to Trash"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { win.askDelete(); } });
            rows.push({ separator: true });
        }
        if (win.isArchivePath(path)) {
            rows.push({ label: qsTr("Extract here"), icon: "dl", cmd: win.actCmd("extract-here", path) });
            rows.push({ label: qsTr("Extract to folder"), icon: "box", cmd: win.actCmd("extract-to", path) });
        }
        rows.push({ label: qsTr("Create archive"), icon: "layers", cmd: win.actCmd("create-archive", path) });
        return rows;
    }
    function openFileContext(item, path, pos, title) {
        if (!path || !item)
            return;
        var gp = item.mapToItem(null, pos.x, pos.y);
        // At the pointer: win.x is 0 on Wayland (QA 2026-11-20).
        Menu.openAtPointer(win.fileContextEntries(path), null, title || path,
                           win.x + gp.x, win.y + gp.y);
    }
    // the toolbar's ⋯: what does not earn a button of its own
    function moreEntries() {
        var rows = [];
        rows.push({ label: qsTr("Open…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pick(); } });
        if (win.editing)
            rows.push({ label: qsTr("Save as…"), icon: "save", hint: "Ctrl+Shift+S", action: function () { win.saveSheetOn = true; } });
        if (win.current.length) {
            rows.push({ label: qsTr("Copy picture"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyCurrent(); } });
            rows.push({ label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", win.current) });
            rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: win.actCmd("open-folder", win.current) });
            rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () { win.wallCurrent(); } });
            rows.push({ separator: true });
            if (win.rot !== 0 || win.flip !== "")
                rows.push({ label: qsTr("Save the turned picture as a copy"), icon: "save", action: function () { win.saveEdit("copy", ""); } });
            rows.push({ label: win.playing ? qsTr("Stop the slideshow") : qsTr("Start the slideshow"), icon: "play", hint: "Space", action: function () { win.playing = !win.playing; } });
            rows.push({ label: win.stripOn ? qsTr("Hide the filmstrip") : qsTr("Show the filmstrip"), icon: "film", hint: "T", action: function () { win.stripOn = !win.stripOn; win.persist(); } });
            rows.push({ label: win.statsOn ? qsTr("Hide the figures") : qsTr("Show the figures"), icon: "list", action: function () { win.statsOn = !win.statsOn; } });
            rows.push({ separator: true });
            var ladder = [2, 4, 8, 15, 30];
            for (var i = 0; i < ladder.length; i++)
                rows.push({ label: qsTr("Slideshow every %1 s").arg(ladder[i]), icon: "play",
                            hint: win.interval === ladder[i] ? qsTr("now") : "", action: (function (s) { return function () { win.setRate(s); }; })(ladder[i]) });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { win.helpOn = true; } });
        return rows;
    }
    function zoomEntries() {
        var rows = [{ label: qsTr("Fit to window"), icon: "zoom", hint: "0", action: function () { win.zoom = "fit"; picFlick.contentX = 0; picFlick.contentY = 0; } },
                    { label: qsTr("Actual size"), icon: "zoom", hint: "1", action: function () { win.zoomTo(1, picFlick.width / 2, picFlick.height / 2); } },
                    { separator: true }];
        var presets = [0.25, 0.5, 2, 4, 8];
        for (var i = 0; i < presets.length; i++)
            rows.push({ label: Math.round(presets[i] * 100) + "%", icon: "zoom",
                        action: (function (z) { return function () { win.zoomTo(z, picFlick.width / 2, picFlick.height / 2); }; })(presets[i]) });
        return rows;
    }
    function openZoom(item) {
        var gp = item.mapToItem(null, 0, item.height);
        Menu.openAtPointer(win.zoomEntries(), null, qsTr("Zoom"), win.x + gp.x, win.y + gp.y);
    }
    function openMore(item) {
        var gp = item.mapToItem(null, 0, item.height);
        Menu.openAtPointer(win.moreEntries(), null, qsTr("Viewer"), win.x + gp.x, win.y + gp.y);
    }
    function isNative(path) {
        var s = String(path || "").toLowerCase();
        for (var i = 0; i < win.nativeExts.length; i++)
            if (s.length >= win.nativeExts[i].length
                    && s.substring(s.length - win.nativeExts[i].length) === win.nativeExts[i])
                return true;
        return false;
    }
    function say(text) {
        win.notice = text;
        win.status = text;
        noticeTimer.restart();
    }
    function takeKeys() { keyHost.forceActiveFocus(); }
    // `fullscreen` is the window's own property (Quickshell FloatingWindow): it asks the compositor
    function goFullscreen(on) { win.fullscreen = on; }
    function closeNow() {
        win.persistNow();
        win.goFullscreen(false);
        win.mode = "view";
        win.ed.reset();
        Bus.viewerOpen = false;
    }
    // Show the current picture: straight away when Qt can read the type,
    // otherwise ask viewer-io.py for a cached converted copy first.
    function showCurrent() {
        win.loadError = "";
        win.shown = "";
        win.imgW = 0;
        win.imgH = 0;
        if (!win.current.length) { win.converting = false; return; }
        if (win.isNative(win.current)) {
            win.converting = false;
            win.shown = win.fileUrl(win.current);
        } else {
            win.converting = true;
            prepProc.command = ["python3", win.io(), "prep", win.current];
            prepProc.running = false;
            prepProc.running = true;
        }
    }
    function showCompare() {
        win.cmpError = "";
        win.cmpShown = "";
        win.cmpInfo = ({});
        win.cmpDiff = null;
        if (!win.cmpPath.length) { win.cmpConverting = false; return; }
        if (win.isNative(win.cmpPath)) {
            win.cmpConverting = false;
            win.cmpShown = win.fileUrl(win.cmpPath);
        } else {
            win.cmpConverting = true;
            prepBProc.command = ["python3", win.io(), "prep", win.cmpPath];
            prepBProc.running = false;
            prepBProc.running = true;
        }
        statBProc.command = ["python3", win.io(), "stat", win.cmpPath];
        statBProc.running = false;
        statBProc.running = true;
        win.refreshDiff();
    }
    function refreshDiff() {
        win.cmpDiff = null;
        if (!win.comparing || !win.current.length || !win.cmpPath.length) return;
        diffProc.command = ["python3", win.io(), "diff", win.current, win.cmpPath];
        diffProc.running = false;
        diffProc.running = true;
    }
    function loadThumbs() {
        var want = [];
        for (var i = 0; i < win.files.length && want.length < 120; i++)
            if (!win.isNative(win.files[i])) want.push(String(win.files[i]));
        if (!want.length) return;
        thumbProc.command = ["python3", win.io(), "thumbs"].concat(want);
        thumbProc.running = false;
        thumbProc.running = true;
    }
    // moving to another picture: a pending edit is asked about first
    function go(i) {
        if (!win.files.length) return;
        var n = Math.max(0, Math.min(i, win.files.length - 1));
        if (n === win.index) return;
        if (win.editDirty) { win.askDiscard("go:" + n); return; }
        win.index = n;
        win.newPicture();
    }
    function step(d) {
        if (!win.files.length) return;
        var n = (win.index + d + win.files.length) % win.files.length;
        if (n === win.index) return;
        if (win.editDirty) { win.askDiscard("go:" + n); return; }
        win.index = n;
        win.newPicture();
    }
    function newPicture() {
        win.rot = 0;
        win.flip = "";
        win.editRot0 = 0;
        win.editFlip0 = "";
        win.viewLoaded = false;
        win.hist = null;
        win.ed.reset();
        win.refreshInfo();
    }
    function rotate(d) {
        win.rot = (win.rot + d + 360) % 360;
        win.viewLoaded = true;
        win.persist();
    }
    function mirror(axis) {
        var h = win.flipH, v = win.flipV;
        if (axis === "h") h = !h; else v = !v;
        win.flip = (h ? "h" : "") + (v ? "v" : "");
        win.viewLoaded = true;
        win.persist();
    }
    function toggleFit() {
        if (win.zoom === "fit" || win.zoom === "custom" && Math.abs(win.curScale - win.fitScale) < 0.001) {
            win.zoomTo(1, picFlick.width / 2, picFlick.height / 2);
        } else {
            win.zoom = "fit";
            picFlick.contentX = 0;
            picFlick.contentY = 0;
        }
    }
    // a click: from the whole picture to actual size about the point clicked; from anything else
    // back to the whole picture
    function clickZoomAt(cx, cy) {
        if (win.zoom === "fit" || win.zoom === "custom" && Math.abs(win.curScale - win.fitScale) < 0.001) {
            win.zoomTo(1, cx, cy);
        } else {
            win.zoom = "fit";
            picFlick.contentX = 0;
            picFlick.contentY = 0;
        }
    }
    function pan(dx, dy) {
        picFlick.contentX = Math.max(0, Math.min(picFlick.contentWidth - picFlick.width, picFlick.contentX + dx));
        picFlick.contentY = Math.max(0, Math.min(picFlick.contentHeight - picFlick.height, picFlick.contentY + dy));
    }
    function askDelete() {
        if (!win.current.length) return;
        win.askTrash = true;
    }
    function copyCurrent() {
        if (!win.current.length) return;
        copyProc.command = ["python3", win.io(), "copy", win.current];
        copyProc.running = false;
        copyProc.running = true;
    }

    // ── modes ──
    function setMode(m) {
        if (m === win.mode) return;
        if (win.editDirty) { win.askDiscard("mode:" + m); return; }
        win.applyMode(m);
    }
    function applyMode(m) {
        var was = win.mode;
        if (was === "edit" && m !== "edit") win.ed.reset();
        if (m !== "view" && win.fullscreen) win.goFullscreen(false);
        win.mode = m;
        if (m === "edit") {
            win.playing = false;
            win.zoom = "fit";
            win.ed.reset();
            win.editRot0 = win.rot;
            win.editFlip0 = win.flip;
            // the picture's own turn / mirror stay and are part of the edit
        } else if (m === "compare") {
            win.playing = false;
            if (!win.cmpPath.length || win.cmpPath === win.current || win.files.indexOf(win.cmpPath) < 0)
                win.cmpPath = win.otherPicture(1);
            if (!win.cmpPath.length) {
                win.mode = was;
                win.say(qsTr("Comparing needs a second picture in this folder."));
                return;
            }
            win.showCompare();
        }
        win.takeKeys();
    }
    // the picture `d` steps from the current one (wrapping), or "" when there is no other
    function otherPicture(d) {
        if (win.files.length < 2) return "";
        var from = win.cmpIndex >= 0 && win.comparing ? win.cmpIndex : win.index;
        var n = (from + d + win.files.length) % win.files.length;
        if (n === win.index) n = (n + d + win.files.length) % win.files.length;
        return n === win.index ? "" : String(win.files[n]);
    }
    function compareWith(path) {
        if (!win.current.length || !path || path === win.current) return;
        win.cmpPath = path;
        if (win.comparing) win.showCompare();
        else win.setMode("compare");
    }
    function stepB(d) {
        var p = win.otherPicture(d);
        if (!p.length) return;
        win.cmpPath = p;
        win.showCompare();
    }
    function swapAB() {
        if (!win.cmpPath.length) return;
        var a = win.current, b = win.cmpPath;
        var bi = win.files.indexOf(b);
        if (bi < 0) return;
        win.cmpPath = a;
        win.index = bi;
        win.newPicture();
        win.showCompare();
    }
    function cycleCmp() {
        var order = ["split", "swipe", "diff"];
        win.cmpMode = order[(order.indexOf(win.cmpMode) + 1) % order.length];
    }
    function askDiscard(then) {
        win.discardThen = then;
        win.discardOn = true;
    }
    function discardAndGo() {
        var t = win.discardThen;
        win.discardOn = false;
        win.ed.reset();
        win.rot = win.editRot0;
        win.flip = win.editFlip0;
        if (t === "close") { win.closeNow(); return; }
        if (t.indexOf("mode:") === 0) { win.applyMode(t.substring(5)); return; }
        if (t.indexOf("go:") === 0) {
            win.index = parseInt(t.substring(3));
            win.newPicture();
        }
    }

    // ── saving an edit ──
    readonly property string saveName: win.stemOf(win.currentName) + " (edited)"
        + (win.ed.format === "same" ? win.extOf(win.currentName) : "." + (win.ed.format === "tif" ? "tif" : win.ed.format))
    readonly property string editLine: win.editDirty
        ? qsTr("Result %1 × %2 px  ·  %3 MP  ·  will be saved as “%4”, beside the original").arg(win.outW).arg(win.outH).arg(win._mp(win.outW, win.outH)).arg(win.saveName)
        : qsTr("Editing “%1”. The original is never changed: Save a copy writes a new picture.").arg(win.currentName)
    function resetEdit() {
        win.ed.reset();
        win.rot = win.editRot0;
        win.flip = win.editFlip0;
        win.persist();
    }
    // mode: "copy" | "replace" | "as"; name only for "as"
    function saveEdit(how, name) {
        if (!win.current.length || win.editBusy) return;
        win.editBusy = true;
        win.saveSheetOn = false;
        var arg = how === "replace" ? "replace" : (how === "as" && String(name || "").length ? "as:" + name : "copy");
        editProc.command = ["python3", win.io(), "edit", win.current,
                            JSON.stringify(win.ed.ops(win.rot, win.flip)), arg];
        editProc.running = false;
        editProc.running = true;
    }
    function batch(tag, ops, paths) {
        if (!paths.length) return;
        win.say(qsTr("Making %1 copies…").arg(paths.length));
        var o = ops; o.tag = tag;
        batchProc.made = 0;
        batchProc.total = paths.length;
        batchProc.command = ["python3", win.io(), "batch", JSON.stringify(o)].concat(paths);
        batchProc.running = false;
        batchProc.running = true;
    }
    function togglePick(path) {
        var a = win.picks.slice(), i = a.indexOf(path);
        if (i >= 0) a.splice(i, 1); else a.push(path);
        win.picks = a;
    }
    function batchEntries() {
        var rows = [];
        var sizes = [2560, 1600, 1024];
        for (var i = 0; i < sizes.length; i++)
            rows.push({ label: qsTr("Copies, %1 px long edge, JPEG").arg(sizes[i]), icon: "img",
                        action: (function (s) { return function () { win.batch("resized", { resize: s, format: "jpg", quality: 88 }, win.picks.slice()); }; })(sizes[i]) });
        rows.push({ label: qsTr("Copies as PNG"), icon: "img", action: function () { win.batch("png", { format: "png" }, win.picks.slice()); } });
        rows.push({ label: qsTr("Copies as WebP"), icon: "img", action: function () { win.batch("webp", { format: "webp", quality: 85 }, win.picks.slice()); } });
        rows.push({ label: qsTr("Copies in black and white"), icon: "img", action: function () { win.batch("mono", { filter: "mono" }, win.picks.slice()); } });
        return rows;
    }

    // One place for every key. Returns true when the key was used.
    function onKey(key, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) return false;
        if (ctrl && key === Qt.Key_S) {
            if (win.editing) { if (shift) win.saveSheetOn = true; else win.saveEdit("copy", ""); return true; }
            if (win.rot !== 0 || win.flip !== "") { win.saveEdit("copy", ""); return true; }
            return false;
        }
        if (ctrl && key === Qt.Key_Z) { if (win.editing) { win.ed.reset(); return true; } return false; }
        if (ctrl && key === Qt.Key_R) { if (win.current.length) Quickshell.execDetached(win.actCmd("open-folder", win.current)); return true; }
        switch (key) {
        case Qt.Key_Left:
        case Qt.Key_PageUp:
            win.step(-1); return true;
        case Qt.Key_Right:
        case Qt.Key_PageDown:
            win.step(1); return true;
        case Qt.Key_Up:
            win.pan(0, -80); return true;
        case Qt.Key_Down:
            win.pan(0, 80); return true;
        case Qt.Key_Home:
            win.go(0); return true;
        case Qt.Key_End:
            win.go(win.files.length - 1); return true;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            win.zoomStep(1); return true;
        case Qt.Key_Minus:
        case Qt.Key_Underscore:
            win.zoomStep(-1); return true;
        case Qt.Key_0:
            win.toggleFit(); return true;
        case Qt.Key_1:
            win.zoomTo(1, picFlick.width / 2, picFlick.height / 2); return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            // "Enter, click, or scroll to zoom": whole picture <-> actual size
            win.toggleFit(); return true;
        case Qt.Key_F:
        case Qt.Key_F11:
            if (win.mode !== "view") return true;
            win.goFullscreen(!win.fullscreen); return true;
        case Qt.Key_Escape:
            if (win.fullscreen) { win.goFullscreen(false); return true; }
            if (win.helpOn) { win.helpOn = false; return true; }
            if (win.mode !== "view") { win.setMode("view"); return true; }
            if (win.picks.length) { win.picks = []; return true; }
            return false;                       // the window closes
        case Qt.Key_R:
            win.rotate(shift ? 270 : 90); return true;
        case Qt.Key_L:
            win.rotate(270); return true;
        case Qt.Key_H:
            win.mirror("h"); return true;
        case Qt.Key_V:
            win.mirror("v"); return true;
        case Qt.Key_E:
            win.setMode(win.editing ? "view" : "edit"); return true;
        case Qt.Key_C:
            if (ctrl) { win.copyCurrent(); return true; }
            win.setMode(win.comparing ? "view" : "compare"); return true;
        case Qt.Key_X:
            if (win.comparing) { win.swapAB(); return true; }
            return false;
        case Qt.Key_BracketLeft:
            if (win.comparing) { win.stepB(-1); return true; }
            return false;
        case Qt.Key_BracketRight:
            if (win.comparing) { win.stepB(1); return true; }
            return false;
        case Qt.Key_D:
            if (win.comparing) { win.cycleCmp(); return true; }
            return false;
        case Qt.Key_T:
            win.stripOn = !win.stripOn; win.persist(); return true;
        case Qt.Key_Question:
            win.helpOn = !win.helpOn; return true;
        case Qt.Key_Space:
            if (win.mode === "view") win.playing = !win.playing;
            return true;
        case Qt.Key_Delete:
            win.askDelete(); return true;
        case Qt.Key_I:
            win.infoOn = !win.infoOn; win.persist(); return true;
        case Qt.Key_O:
            if (ctrl) { win.pick(); return true; }
            return false;
        }
        return false;
    }

    // Zoom to `s` (1.0 = one image pixel per screen pixel), keeping the image
    // point under (cx, cy) in the Flickable fixed. Clamped to 0.25x..8x.
    function zoomTo(s, cx, cy) {
        if (!win.effW || !win.effH) return;
        var ns = Math.max(0.25, Math.min(8, s));
        var os = win.curScale;
        if (Math.abs(ns - os) < 0.0001) return;
        var fl = picFlick;
        var ox = Math.max(0, (fl.width - win.effW * os) / 2);
        var oy = Math.max(0, (fl.height - win.effH * os) / 2);
        var ix = (fl.contentX + cx - ox) / os;   // image-space point under cursor
        var iy = (fl.contentY + cy - oy) / os;
        win.zoomLevel = ns;
        win.zoom = "custom";
        var nx = Math.max(0, (fl.width - win.effW * ns) / 2);
        var ny = Math.max(0, (fl.height - win.effH * ns) / 2);
        fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, ix * ns + nx - cx));
        fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, iy * ns + ny - cy));
    }
    function zoomStep(dir) {
        var cur = win.curScale, t = -1, i;
        if (dir > 0) {
            for (i = 0; i < win.zoomSteps.length; i++)
                if (win.zoomSteps[i] > cur + 0.001) { t = win.zoomSteps[i]; break; }
            if (t < 0) t = 8;
        } else {
            for (i = win.zoomSteps.length - 1; i >= 0; i--)
                if (win.zoomSteps[i] < cur - 0.001) { t = win.zoomSteps[i]; break; }
            if (t < 0) t = 0.25;
        }
        win.zoomTo(t, picFlick.width / 2, picFlick.height / 2);
    }
    function applyList(j) {
        win.files = j.files || [];
        win.index = j.index || 0;
        win.folder = j.folder || "";
        if (j.strip !== undefined) win.stripOn = !!j.strip;
        if (j.info !== undefined) win.infoOn = !!j.info;
        if (j.zoom) win.zoom = j.zoom;
        if (j.interval) win.interval = j.interval;
        win.picks = [];
        if (j.rot !== undefined) win.rot = j.rot;
        if (j.flip !== undefined) win.flip = j.flip || "";
        win.viewLoaded = j.rot !== undefined;
        if (j.ok === false && j.error) win.say(j.error);
        else if (win.current.length) win.refreshInfo();
        else win.status = qsTr("Open a picture to begin.");
        win.loadThumbs();
        win.persist();
    }
    function refreshInfo() {
        if (!win.current.length) return;
        win.status = (win.index + 1) + " / " + win.files.length + "  ·  " + win.folder;
        statProc.command = ["python3", win.io(), "stat", win.current];
        statProc.running = false;
        statProc.running = true;
        if (win.infoOn) win.loadHist();
        win.persist();
    }
    function loadHist() {
        if (!win.current.length) return;
        histProc.command = ["python3", win.io(), "hist", win.current];
        histProc.running = false;
        histProc.running = true;
    }
    function openPath(p) {
        if (!p || !p.length) return;
        openProc.command = ["python3", win.io(), "open", p];
        openProc.running = false;
        openProc.running = true;
    }
    // saves are batched: a burst of changes (a step, a turn, the info toggle) is one write, not one
    // process per change that kills the one before it
    function persist() { persistTimer.restart(); }
    function persistNow() {
        persistTimer.stop();
        saveProc.command = ["python3", win.io(), "save",
                            win.current || "",
                            win.stripOn ? "1" : "0",
                            win.infoOn ? "1" : "0",
                            win.zoom === "custom" ? "fit" : win.zoom,
                            String(win.interval),
                            win.viewLoaded ? String(win.rot) : "-",
                            win.viewLoaded ? win.flip : "-"];
        saveProc.running = false;
        saveProc.running = true;
    }
    function pick() {
        pickProc.running = false;
        pickProc.running = true;
    }
    function trashCurrent() {
        win.askTrash = false;
        if (!win.current.length) return;
        trashProc.command = ["python3", win.io(), "trash", win.current];
        trashProc.running = false;
        trashProc.running = true;
    }
    function trashPicks() {
        if (!win.picks.length) return;
        trashManyProc.command = ["python3", win.io(), "trashmany"].concat(win.picks);
        trashManyProc.running = false;
        trashManyProc.running = true;
    }
    function wallCurrent() {
        if (!win.current.length) return;
        wallProc.command = ["python3", win.io(), "wallpaper", win.current];
        wallProc.running = false;
        wallProc.running = true;
    }
    function setRate(s) {
        win.interval = s;
        if (win.playing) { slideTimer.stop(); slideTimer.start(); }
        win.persist();
    }
    function cycleRate() {
        var ladder = [2, 4, 8, 15, 30];
        var i = ladder.indexOf(win.interval);
        win.setRate(ladder[(i + 1) % ladder.length]);
    }
    // keep the list and the position after something changed the folder (a saved copy, a trash)
    function adopt(files, keep) {
        win.files = files || [];
        var i = keep ? win.files.indexOf(keep) : -1;
        win.index = i >= 0 ? i : Math.max(0, Math.min(win.index, win.files.length - 1));
        win.loadThumbs();
    }

    onOpenChanged: {
        if (open) Qt.callLater(win.takeKeys);
        if (open && win.files.length === 0) {
            lastProc.running = false;
            lastProc.running = true;
        }
    }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)
    onCurrentChanged: {
        win.showCurrent();
        if (win.comparing && win.current === win.cmpPath) win.cmpPath = win.otherPicture(1);
        if (win.comparing) win.refreshDiff();
    }
    onFilesChanged: {
        win.thumbs = ({});
    }
    onInfoOnChanged: if (win.infoOn && win.hist === null) win.loadHist()

    IpcHandler {
        target: "viewer"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.viewerOpen = true;
            if (win.files.length === 0) {
                lastProc.running = false;
                lastProc.running = true;
            }
            return "viewer";
        }
        function at(path: string): string {
            Bus.viewerOpen = true;
            Quickshell.execDetached(NyxOpen.note(path));   // Start ▸ RECENT: this app opened it
            win.openPath(path);
            Qt.callLater(win.takeKeys);
            return path;
        }
        function dismiss(): string { Bus.viewerOpen = false; return "hidden"; }

        // ── scripting doors (redesign build phase): read the viewer and press its keys by name, so
        // it can be checked without injecting input. `click` and `menu` call the same functions the
        // pointer handlers call; they are not the handlers themselves.
        function state(): string {
            return JSON.stringify({ open: Bus.viewerOpen, current: win.current, index: win.index, count: win.files.length,
                                    zoom: win.zoom, scale: Math.round(win.curScale * 1000) / 1000,
                                    fit: Math.round(win.fitScale * 1000) / 1000, fullscreen: win.fullscreen,
                                    askTrash: win.askTrash, notice: win.notice,
                                    mode: win.mode, rot: win.rot, flip: win.flip, compare: win.cmpPath, cmpMode: win.cmpMode,
                                    editChanged: win.ed.changed });
        }
        function key(name: string): string {
            var map = { "Enter": Qt.Key_Return, "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Escape": Qt.Key_Escape,
                        "0": Qt.Key_0, "1": Qt.Key_1, "F": Qt.Key_F, "Plus": Qt.Key_Plus, "Minus": Qt.Key_Minus, "Home": Qt.Key_Home, "End": Qt.Key_End,
                        "E": Qt.Key_E, "C": Qt.Key_C, "H": Qt.Key_H, "V": Qt.Key_V, "R": Qt.Key_R, "L": Qt.Key_L, "X": Qt.Key_X,
                        "D": Qt.Key_D, "I": Qt.Key_I, "T": Qt.Key_T, "Question": Qt.Key_Question, "BracketLeft": Qt.Key_BracketLeft,
                        "BracketRight": Qt.Key_BracketRight };
            if (map[name] === undefined) return "unknown key";
            return win.onKey(map[name], 0) ? "handled" : "not handled";
        }
        function click(): string { win.clickZoomAt(picFlick.width / 2, picFlick.height / 2); return "clicked"; }
        function menu(): string {
            var r = win.fileContextEntries(win.current), out = [];
            for (var i = 0; i < r.length; i++) out.push(r[i].separator ? "|" : String(r[i].label));
            return out.join(" / ");
        }
        // show the "Move to the Trash?" sheet WITHOUT answering it (nothing is moved until its button
        // is pressed); `unask` puts it away again. Used to look at the dialog on the live shell.
        function ask(): string { win.askDelete(); return win.askTrash ? "asking" : "nothing to ask about"; }
        function unask(): string { win.askTrash = false; return "cancelled"; }
        // modes by name: view | edit | compare
        function mode(name: string): string { win.setMode(name); return win.mode; }
    }

    Timer {
        id: slideTimer
        interval: Math.max(2, win.interval) * 1000
        repeat: true
        running: win.playing && win.files.length > 1
        onTriggered: win.step(1)
    }
    Timer { id: persistTimer; interval: 180; onTriggered: win.persistNow() }

    Process {
        id: lastProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] last pictures read exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.applyList(JSON.parse(String(this.text))); }
                catch (e) { win.status = qsTr("Open a picture to begin."); }
            }
        }
    }
    Process {
        id: openProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] picture list exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.applyList(JSON.parse(String(this.text))); }
                catch (e) { }
            }
        }
    }
    Process {
        id: pickProc
        running: false
        command: ["python3", win.io(), "pick"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] file pick exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.applyList(JSON.parse(String(this.text))); }
                catch (e) { }
            }
        }
    }
    Process {
        id: statProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] picture info exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.name && j.name !== win.currentName) return;      // an older picture answered late
                    win.bytes = j.bytes || 0;
                    win.mtime = j.mtime || 0;
                    if (pic.status !== Image.Ready) {
                        if (j.width) win.imgW = j.width;
                        if (j.height) win.imgH = j.height;
                    }
                    if (!win.viewLoaded) {
                        if (j.rot !== undefined && j.rot > 0 && win.rot === 0) win.rot = j.rot;
                        if (j.flip && win.flip === "") win.flip = j.flip;
                        win.viewLoaded = true;
                        if (win.editing) { win.editRot0 = win.rot; win.editFlip0 = win.flip; }
                    }
                    win.exif = j.exif || {};
                    win.meta = j.meta || {};
                    win.detail = j.info || {};
                } catch (e) { }
            }
        }
    }
    Process { id: saveProc; running: false; command: ["python3", win.io(), "last"]; onExited: function (code) { if (code !== 0) console.warn("[Viewer] save exited code " + code); } }
    Process {
        id: histProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && String(j.path || "") === win.current) win.hist = j;
                } catch (e) { }
            }
        }
    }
    Process {
        id: editProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) {
            win.editBusy = false;
            if (code !== 0) console.warn("[Viewer] edit exited code " + code);
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        win.ed.reset();
                        win.rot = 0;
                        win.flip = "";
                        win.mode = "view";
                        win.adopt(j.files, j.out);
                        // a replaced original keeps its place; a copy opens
                        win.say(j.mode === "replace" ? qsTr("Replaced. The original is in the Trash.")
                                                     : qsTr("Saved “%1”").arg(j.name));
                        win.takeKeys();
                    } else
                        win.say(j.error || qsTr("The edited picture could not be saved."));
                } catch (e) { win.say(qsTr("The edited picture could not be saved.")); }
            }
        }
    }
    Process {
        id: batchProc
        running: false
        property int made: 0
        property int total: 0
        command: ["python3", win.io(), "last"]
        stdout: SplitParser {
            onRead: function (line) {
                try {
                    var j = JSON.parse(line);
                    if (j.ok) batchProc.made++;
                } catch (e) { }
            }
        }
        onExited: function (code) {
            win.say(batchProc.made === batchProc.total ? qsTr("Made %1 copies").arg(batchProc.made)
                    : qsTr("Made %1 of %2 copies").arg(batchProc.made).arg(batchProc.total));
            openProc.command = ["python3", win.io(), "open", win.current];
            openProc.running = false;
            openProc.running = true;
        }
    }
    Process {
        id: trashProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] trash exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) {
                        var wasIdx = win.index;
                        win.files = j.files || [];
                        win.index = Math.max(0, Math.min(wasIdx, win.files.length - 1));
                        win.rot = 0;
                        win.flip = "";
                        win.shown = win.current.length ? win.shown : "";
                        if (win.files.length) {
                            win.refreshInfo();
                            win.say(qsTr("Moved to the Trash"));
                        } else {
                            win.imgW = 0; win.imgH = 0;
                            win.status = qsTr("No more pictures in that folder.");
                        }
                        win.showCurrent();
                        win.loadThumbs();
                    } else
                        win.say(j.error || qsTr("That picture could not be moved to the Trash."));
                } catch (e) { win.say(qsTr("That picture could not be moved to the Trash.")); }
            }
        }
    }
    Process {
        id: trashManyProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] trash many exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    var cur = win.current;
                    win.picks = [];
                    if (j.ok) {
                        win.files = j.files || [];
                        var i = win.files.indexOf(cur);
                        win.index = i >= 0 ? i : Math.max(0, Math.min(win.index, win.files.length - 1));
                        win.rot = 0; win.flip = "";
                        if (win.files.length) { win.refreshInfo(); win.showCurrent(); }
                        else { win.imgW = 0; win.imgH = 0; win.shown = ""; win.status = qsTr("No more pictures in that folder."); }
                        win.loadThumbs();
                        win.say(j.failed.length ? qsTr("Moved %1 to the Trash, %2 could not be moved").arg(j.moved.length).arg(j.failed.length)
                                                : qsTr("Moved %1 pictures to the Trash").arg(j.moved.length));
                    } else
                        win.say(qsTr("Those pictures could not be moved to the Trash."));
                } catch (e) { win.say(qsTr("Those pictures could not be moved to the Trash.")); }
            }
        }
    }
    Process {
        id: wallProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] wallpaper set exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.say(j.ok ? qsTr("Wallpaper set.") : qsTr("The wallpaper could not be changed."));
                } catch (e) { }
            }
        }
    }

    Process {
        id: prepProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (String(j.path || "") !== win.current) return;   // an older picture finished late
                    win.converting = false;
                    if (j.ok) win.shown = win.fileUrl(j.src);
                    else win.loadError = j.error || qsTr("This picture could not be opened.");
                } catch (e) {
                    win.converting = false;
                    win.loadError = qsTr("This picture could not be opened.");
                }
            }
        }
    }
    Process {
        id: prepBProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (String(j.path || "") !== win.cmpPath) return;
                    win.cmpConverting = false;
                    if (j.ok) win.cmpShown = win.fileUrl(j.src);
                    else win.cmpError = j.error || qsTr("This picture could not be opened.");
                } catch (e) {
                    win.cmpConverting = false;
                    win.cmpError = qsTr("This picture could not be opened.");
                }
            }
        }
    }
    Process {
        id: statBProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.name === win.cmpName) win.cmpInfo = j;
                } catch (e) { }
            }
        }
    }
    Process {
        id: diffProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) win.cmpDiff = j;
                } catch (e) { }
            }
        }
    }
    Process {
        id: thumbProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: SplitParser {
            onRead: function (line) {
                try {
                    var j = JSON.parse(line);
                    if (j.path && j.thumb) {
                        var m = Object.assign({}, win.thumbs);
                        m[j.path] = j.thumb;
                        win.thumbs = m;
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: copyProc
        running: false
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.say(j.ok ? qsTr("Picture copied") : (j.error || qsTr("The picture could not be copied.")));
                } catch (e) { win.say(qsTr("The picture could not be copied.")); }
            }
        }
    }
    Timer { id: noticeTimer; interval: 2800; onTriggered: win.notice = "" }

    // the app kit's button (AppGhost): the shell's one 32 px button, not the
    // 24 px compact form this file hard-set, which is what made a row of
    // seventeen of them read as a separate kit from the rest of the system
    component Ghost: AppGhost {}

    // ── APP KIT · the figures the summary strip carries ──────────────────
    // Derived from what the app already holds (files, index, imgW/imgH, bytes,
    // exif, rot, curScale), so none of it is a placeholder. The strip draws
    // only the figures that exist, and says what the MODE is doing: the
    // picture's own figures in VIEW, the result of the edit in EDIT, the two
    // pictures against each other in COMPARE.
    function _fmtBytes(b) {
        if (!b) return "";
        if (b < 1024) return String(b);
        if (b < 1048576) return String(Math.round(b / 1024));
        return (b / 1048576).toFixed(1);
    }
    function _bytesUnit(b) {
        if (!b) return "";
        return b < 1024 ? qsTr("B") : b < 1048576 ? qsTr("KiB") : qsTr("MiB");
    }
    function _human(b) { return win._fmtBytes(b) + (b ? " " + win._bytesUnit(b) : ""); }
    function _mp(w, h) { return (w && h) ? ((w * h) / 1000000).toFixed(1) : ""; }
    function _gcdr(a, b) { return b ? win._gcdr(b, a % b) : a; }
    function _aspect(w, h) {
        if (!w || !h) return "";
        var d = win._gcdr(w, h), x = w / d, y = h / d;
        return (x > 40 || y > 40) ? (w / h).toFixed(2) + ":1" : x + ":" + y;
    }
    readonly property string currentExt: {
        var n = win.currentName, i = n.lastIndexOf(".");
        return i > 0 ? n.substring(i + 1).toUpperCase() : "";
    }
    readonly property string takenText: {
        var t = String(win.exif.DateTimeOriginal || win.exif.DateTime || "");
        if (t.length < 10) return "";
        var mo = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        var m = parseInt(t.substring(5, 7), 10) - 1, d = parseInt(t.substring(8, 10), 10);
        return (m >= 0 && m < 12 && d > 0) ? d + " " + mo[m] + " " + t.substring(2, 4) : t.substring(0, 10).replace(/:/g, "-");
    }
    readonly property string megapixels: win._mp(win.imgW, win.imgH)
    readonly property string aspect: win._aspect(win.imgW, win.imgH)
    // the frame of the straightened picture, in image pixels, and the crop of it
    readonly property real inscribe: {
        var a = Math.abs(win.ed.angle) * Math.PI / 180;
        if (!win.effW || !win.effH || a === 0) return 1;
        var asp = win.effW / win.effH;
        return 1 / (Math.cos(a) + Math.sin(a) * Math.max(asp, 1 / asp));
    }
    // (a turned picture is cropped two pixels inside the exact inscribed rectangle, as viewer-io.py does)
    readonly property real frameW: Math.max(1, win.effW * win.inscribe - (win.ed.straightened ? 2 : 0))
    readonly property real frameH: Math.max(1, win.effH * win.inscribe - (win.ed.straightened ? 2 : 0))
    readonly property int outW: Math.max(1, Math.round(win.frameW * win.ed.cropW))
    readonly property int outH: Math.max(1, Math.round(win.frameH * win.ed.cropH))
    readonly property string turnText: {
        var t = [];
        if (win.rot) t.push(win.rot + "°");
        if (win.flipH) t.push(qsTr("↔"));
        if (win.flipV) t.push(qsTr("↕"));
        return t.join(" ");
    }
    // How many stat tiles fit ONE row at this window's width (every tile takes the width of the widest, as AppStats
    // lays them out), and drop the least important until they do: the picture, not the strip, gets the height.
    function oneRow(tiles) {
        var prio = {};
        prio[qsTr("Format")] = 1; prio[qsTr("Taken")] = 2; prio[qsTr("Camera")] = 3; prio[qsTr("Pixels")] = 4;
        prio[qsTr("File")] = 5; prio[qsTr("Zoom")] = 6; prio[qsTr("Size")] = 7; prio[qsTr("Picture")] = 8;
        var live = [], i, w = 96;
        for (i = 0; i < tiles.length; i++) {
            var t = tiles[i], v = String(t.value === undefined ? "" : t.value);
            if (v === "") continue;
            var vw = v.length * 0.6 * Theme.tTitle + (t.unit ? t.unit.length * 0.6 * Theme.tLabel + Theme.s2 : 0);
            var cw = String(t.label).length * (0.6 * Theme.tLabel + 2);
            live.push(t);
            w = Math.max(w, Math.max(vw, cw) + 2 * Theme.s5);
        }
        var room = keyHost.width > 0 ? keyHost.width : win.width - 40;
        var per = Math.max(1, Math.floor((room + Theme.s4) / (w + Theme.s4)));
        while (live.length > per) {
            var lo = -1, lp = 99;
            for (i = 0; i < live.length; i++) {
                var p = prio[live[i].label] || 9;
                if (p < lp) { lp = p; lo = i; }
            }
            if (lp >= 9) break;
            live.splice(lo, 1);
        }
        return live;
    }
    function _signed(v) { return (v > 0 ? "+" : "") + Math.round(v * 100); }
    readonly property var viewerStats: {
        if (win.editing) {
            var e = win.ed;
            return [
                { label: qsTr("Picture"), value: win.files.length ? ((win.index + 1) + " / " + win.files.length) : "" },
                { label: qsTr("Result"), value: (win.imgW && win.imgH) ? (win.outW + "×" + win.outH) : "", unit: qsTr("px"), lit: e.cropped || e.straightened },
                { label: qsTr("Pixels"), value: win._mp(win.outW, win.outH), unit: qsTr("MP") },
                { label: qsTr("Crop"), value: e.cropped ? Math.round(e.cropW * e.cropH * 100) : "", unit: "%", lit: e.cropped },
                { label: qsTr("Angle"), value: e.straightened ? (e.angle > 0 ? "+" : "") + e.angle.toFixed(1) : "", unit: "°", lit: e.straightened },
                { label: qsTr("Turn"), value: win.turnText, lit: win.turnText.length > 0 },
                { label: qsTr("Light"), value: e.bright !== 0 ? win._signed(e.bright) : "", lit: e.bright !== 0 },
                { label: qsTr("Contrast"), value: e.contrast !== 0 ? win._signed(e.contrast) : "", lit: e.contrast !== 0 },
                { label: qsTr("Colour"), value: e.sat !== 0 ? win._signed(e.sat) : "", lit: e.sat !== 0 },
                { label: qsTr("Warmth"), value: e.warm !== 0 ? win._signed(e.warm) : "", lit: e.warm !== 0 },
                { label: qsTr("Filter"), value: e.filter !== "none" ? e.filter.charAt(0).toUpperCase() + e.filter.slice(1) : "", lit: e.filter !== "none" }
            ];
        }
        if (win.comparing) {
            var b = win.cmpInfo || {}, d = win.cmpDiff;
            var dPx = (win.imgW && win.imgH && b.width && b.height) ? (b.width * b.height) / (win.imgW * win.imgH) : 0;
            var dB = (win.bytes && b.bytes) ? b.bytes / win.bytes : 0;
            return [
                { label: qsTr("A size"), value: (win.imgW && win.imgH) ? (win.imgW + "×" + win.imgH) : "" },
                { label: qsTr("B size"), value: (b.width && b.height) ? (b.width + "×" + b.height) : "",
                  lit: !!(b.width && (b.width !== win.imgW || b.height !== win.imgH)) },
                { label: qsTr("A file"), value: win._fmtBytes(win.bytes), unit: win._bytesUnit(win.bytes) },
                { label: qsTr("B file"), value: win._fmtBytes(b.bytes || 0), unit: win._bytesUnit(b.bytes || 0),
                  lit: dB > 0 && Math.abs(dB - 1) > 0.05 },
                { label: qsTr("Difference"), value: d ? (d.identical ? "0" : d.percent.toFixed(1)) : "", unit: "%", lit: win.cmpMode === "diff" },
                { label: qsTr("Zoom"), value: win.current.length ? String(Math.round(win.curScale * 100)) : "", unit: "%", lit: win.zoom !== "fit" },
                { label: qsTr("Linked"), value: win.cmpSync ? qsTr("On") : qsTr("Off"), lit: win.cmpSync }
            ];
        }
        // eight figures at rest, so the strip is ONE row and the picture keeps the room; the ones that only matter
        // sometimes (a turn, a slideshow) appear when they do, and the rest (aspect, colour, exposure) are in Info
        return win.oneRow([
            { label: qsTr("Picture"), value: win.files.length ? ((win.index + 1) + " / " + win.files.length) : "" },
            { label: qsTr("Size"), value: (win.imgW && win.imgH) ? (win.imgW + "×" + win.imgH) : "" },
            { label: qsTr("Pixels"), value: win.megapixels, unit: qsTr("MP") },
            { label: qsTr("File"), value: win._fmtBytes(win.bytes), unit: win._bytesUnit(win.bytes) },
            { label: qsTr("Format"), value: win.currentExt },
            { label: qsTr("Zoom"), value: win.current.length ? String(Math.round(win.curScale * 100)) : "",
              unit: "%", lit: win.zoom !== "fit" },
            { label: qsTr("Turn"), value: win.turnText, lit: true },
            // EXIF writes a date as "2026:11:21 17:42:08"; the colons in the DATE
            // half are an EXIF convention, not a format anyone reads, so the stat
            // says it the way the rest of the system says a date
            { label: qsTr("Taken"), value: win.takenText },
            { label: qsTr("Camera"), value: String(win.exif.Model || "").substring(0, 14) },
            { label: qsTr("Every"), value: win.playing ? String(win.interval) : "", unit: qsTr("s"), lit: win.playing }
        ]);
    }

    // toolbar groups that give way when the window is narrow (the window may be as small as 720)
    readonly property bool barFull: win.width >= 1140     // the slideshow button
    readonly property bool roomy: win.width >= 1060       // turn / mirror, the B stepper
    readonly property bool snug: win.width >= 900         // the zoom group

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: win.fullscreen ? 0 : Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        // ── APP KIT · the summary ────────────────────────────────────────
        // (not while editing: the crop, the sliders and the picture need the height; the figures that matter
        // to an edit are in the crop read-out and the line at the foot)
        AppInst {
            visible: !win.fullscreen && win.statsOn && !win.editing
            Layout.fillWidth: true
            icon: win.editing ? "pen" : (win.comparing ? "compare" : "img")
            label: win.editing ? qsTr("Edit") : (win.comparing ? qsTr("Compare") : qsTr("Picture"))
            headline: win.comparing && win.cmpName.length ? (win.currentName + "  ·  " + win.cmpName)
                    : (win.currentName.length ? win.currentName : qsTr("No picture open"))
            // the caption is ONE short line, as every shell row's is: the
            // folder's NAME, not the whole path (the status line at the foot
            // already carries the path in full)
            subtitle: win.current.length
                      ? (win.editing ? (win.ed.changed || win.turnText.length ? qsTr("Unsaved changes · saved as a new picture") : qsTr("The original is never changed"))
                         : (win.folder.length ? win.folder.split("/").filter(function (p) { return p !== ""; }).pop() || "/" : ""))
                      : qsTr("Open a picture, or drop one on the window")
            status: win.editing ? (win.editDirty ? qsTr("Edited") : qsTr("Editing"))
                  : win.comparing ? qsTr("A / B")
                  : win.playing ? qsTr("Slideshow")
                  : (win.current.length ? qsTr("%1 of %2").arg(win.index + 1).arg(win.files.length)
                                        : qsTr("Empty"))
            level: win.current.length ? 0 : -1
            stats: win.viewerStats
        }

        // ── APP KIT · the toolbar ────────────────────────────────────────
        // The mode control sits first: it decides what the rest of the bar and the stage are for.
        AppBar {
            visible: !win.fullscreen
            Layout.fillWidth: true

            AppSeg {
                options: [{ value: "view", label: qsTr("View") },
                          { value: "edit", label: qsTr("Edit") },
                          { value: "compare", label: qsTr("Compare") }]
                value: win.mode
                onSelected: function (v) { win.setMode(v); }
            }
            AppDiv {}
            Ghost { icon: "prev"; enabled: win.files.length > 1; onTapped: win.step(-1) }
            Ghost { icon: "next"; enabled: win.files.length > 1; onTapped: win.step(1) }

            // VIEW: how big. Fit / 1:1, and the zoom itself as a figure that opens the presets.
            AppDiv { visible: win.mode === "view" && win.snug }
            AppSeg {
                visible: win.mode === "view" && win.snug
                options: [{ value: "fit", label: qsTr("Fit") },
                          { value: "actual", label: qsTr("1:1") }]
                value: win.zoom
                onSelected: function (v) {
                    if (v === "fit") { win.zoom = "fit"; picFlick.contentX = 0; picFlick.contentY = 0; }
                    else win.zoomTo(1, picFlick.width / 2, picFlick.height / 2);
                }
            }
            Ghost {
                id: zoomBtn
                visible: win.mode === "view" && win.snug
                mark: Math.round(win.curScale * 100) + "%"
                on: win.zoom !== "fit"
                onTapped: win.openZoom(zoomBtn)
            }

            // VIEW / EDIT: turn and mirror (the same state the edit panel changes)
            AppDiv { visible: win.mode !== "compare" && win.roomy }
            Ghost { visible: win.editing && win.roomy; icon: "rot-l"; onTapped: win.rotate(270) }
            Ghost { visible: win.mode !== "compare" && win.roomy; icon: "rot-r"; onTapped: win.rotate(90) }
            Ghost { visible: win.mode !== "compare" && win.roomy; icon: "flip-h"; on: win.flipH; onTapped: win.mirror("h") }
            Ghost { visible: win.mode !== "compare" && win.roomy; icon: "flip-v"; on: win.flipV; onTapped: win.mirror("v") }

            // VIEW: slideshow
            Ghost { visible: win.mode === "view" && win.barFull; icon: "play"; on: win.playing; onTapped: win.playing = !win.playing }

            // COMPARE: how the two are laid out, the link, which B
            AppDiv { visible: win.comparing }
            AppSeg {
                visible: win.comparing
                options: [{ value: "split", label: qsTr("Split") }, { value: "swipe", label: qsTr("Swipe") },
                          { value: "diff", label: qsTr("Diff") }]
                value: win.cmpMode
                onSelected: function (v) { win.cmpMode = v; }
            }
            Ghost { visible: win.comparing; icon: "swap"; onTapped: win.swapAB() }
            Ghost { visible: win.comparing; mark: qsTr("Link"); on: win.cmpSync; onTapped: win.cmpSync = !win.cmpSync }
            Ghost { visible: win.comparing && win.roomy; icon: "chevl"; onTapped: win.stepB(-1) }
            Ghost { visible: win.comparing && win.roomy; icon: "chev"; onTapped: win.stepB(1) }

            trailing: [
                Ghost { icon: "info"; on: win.infoOn; onTapped: { win.infoOn = !win.infoOn; win.persist(); } },
                Ghost { visible: win.mode === "view"; icon: "screen"; on: win.fullscreen; onTapped: win.goFullscreen(!win.fullscreen) },
                AppDiv {},
                // the edit's own verbs, where the eye already is: Reset, Cancel, and the save
                Ghost { visible: win.editing; mark: qsTr("Reset"); enabled: win.editDirty; onTapped: win.resetEdit() },
                Ghost { visible: win.editing; mark: qsTr("Cancel"); onTapped: win.setMode("view") },
                Ghost {
                    visible: win.editing
                    icon: "save"
                    mark: win.editBusy ? qsTr("Saving…") : qsTr("Save a copy")
                    on: win.editDirty
                    enabled: win.editDirty && !win.editBusy
                    onTapped: win.saveEdit("copy", "")
                },
                // NOT `danger: true`: SetButton's danger flag arms on the
                // first press, and askDelete() already opens the Trash sheet,
                // so arming here would ask twice for one delete. §9c5's rule
                // is one confirm per irreversible act, not two.
                Ghost { visible: !win.editing; icon: "trash"; onTapped: win.askDelete() },
                Ghost { id: moreBtn; icon: "more"; onTapped: win.openMore(moreBtn) }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 100
                // the picture WELL. Grammar §9c4: what sits behind content is
                // content colour - a photograph is judged against near-black,
                // not against a tinted interface surface - so this stays
                // Theme.void_ and only the SHAPE joins the system (Theme.r2,
                // the radius every card and row in the shell takes, instead of
                // the instrument's TL/BR chamfer).
                SmoothRect {
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.void_, 0.55)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.text, Theme.aWash)
                }
                Flickable {
                    id: picFlick
                    visible: win.current.length > 0 && win.loadError.length === 0 && !win.editing
                    anchors.fill: parent
                    clip: true
                    contentWidth: Math.max(width, holder.width)
                    contentHeight: Math.max(height, holder.height)
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentWidth > width || contentHeight > height  // drag to pan when zoomed
                    Item {
                        id: holder
                        width: win.turned ? pic.height : pic.width
                        height: win.turned ? pic.width : pic.height
                        x: Math.max(0, (picFlick.width - width) / 2)
                        y: Math.max(0, (picFlick.height - height) / 2)
                        // turn (outer) around mirror (inner): the file is made flip first, then turn
                        Item {
                            id: turnBox
                            anchors.centerIn: parent
                            width: pic.implicitWidth > 0 ? pic.implicitWidth * win.curScale : stage.width
                            height: pic.implicitHeight > 0 ? pic.implicitHeight * win.curScale : stage.height
                            rotation: win.rot
                            // transparency shows as a chequer, the way every picture editor shows it
                            Image {
                                anchors.fill: parent
                                visible: !!win.detail.alpha
                                source: win.chequer
                                fillMode: Image.Tile
                                smooth: false
                            }
                            Image {
                                id: pic
                                anchors.fill: parent
                                source: win.shown
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: false
                                smooth: true
                                autoTransform: true
                                transform: Scale {
                                    origin.x: pic.width / 2
                                    origin.y: pic.height / 2
                                    xScale: win.flipH ? -1 : 1
                                    yScale: win.flipV ? -1 : 1
                                }
                                onStatusChanged: {
                                    if (status === Image.Ready) {
                                        if (win.zoom === "custom") win.zoom = "fit";
                                        win.imgW = implicitWidth;
                                        win.imgH = implicitHeight;
                                    } else if (status === Image.Error && win.shown.length > 0)
                                        win.loadError = qsTr("This picture could not be opened. The file may be damaged, or it is not a picture.");
                                }
                            }
                        }
                    }
                }
                // wheel = zoom at the cursor (above the Flickable so it never scrolls);
                // the mouse's back / forward buttons step through the folder
                MouseArea {
                    anchors.fill: parent
                    visible: win.current.length > 0 && !win.editing
                    acceptedButtons: Qt.BackButton | Qt.ForwardButton
                    cursorShape: picFlick.interactive ? Qt.OpenHandCursor : Qt.ArrowCursor
                    onClicked: function (e) { win.step(e.button === Qt.BackButton ? -1 : 1); }
                    onWheel: function (e) {
                        win.zoomTo(win.curScale * Math.pow(1.0012, e.angleDelta.y), e.x, e.y);
                    }
                }
                // A click enlarges (whole picture <-> actual size, about the point clicked); a
                // double click is fullscreen (INTERACTION_GAPS §2: the click did nothing visible and
                // the double click did the zoom). The single click waits out the double-click
                // interval, so a double click does not zoom on its way to fullscreen.
                TapHandler {
                    enabled: !win.editing
                    acceptedButtons: Qt.LeftButton
                    onTapped: function (eventPoint) {
                        win.takeKeys();
                        if (!win.current.length || win.converting || win.loadError.length > 0) return;
                        clickZoom.px = eventPoint.position.x; clickZoom.py = eventPoint.position.y;
                        clickZoom.restart();
                    }
                    onDoubleTapped: {
                        clickZoom.stop();
                        if (win.current.length && win.mode === "view") win.goFullscreen(!win.fullscreen);
                    }
                }
                Timer {
                    id: clickZoom
                    property real px: 0
                    property real py: 0
                    interval: 280      // a little over the usual double-click interval
                    onTriggered: win.clickZoomAt(px, py)
                }
                // drag the picture out into another window (a browser, a chat, Files): only while
                // the whole picture is in view; zoomed in, a drag pans it instead
                Item {
                    id: outProxy
                    width: 1; height: 1
                    Drag.active: outDrag.active
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(win.current) + "\r\n" })
                }
                DragHandler {
                    id: outDrag
                    target: null
                    enabled: win.current.length > 0 && !picFlick.interactive && win.mode === "view"
                    dragThreshold: 12
                    onActiveChanged: if (active) clickZoom.stop()
                }
                // a picture dropped on the viewer opens here
                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onDropped: function (drop) {
                        var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
                        if (u.indexOf("file://") !== 0) return;
                        var pth = decodeURIComponent(u.substring(7));
                        if (pth === win.current) return;      // its own picture, let go over itself
                        Quickshell.execDetached(NyxOpen.note(pth));
                        win.openPath(pth);
                        Qt.callLater(win.takeKeys);
                        drop.accept(Qt.CopyAction);
                    }
                }

                // ── EDIT: the straightened frame, the crop over it ─────────
                Item {
                    id: editStage
                    visible: win.editing && win.current.length > 0 && win.loadError.length === 0 && win.imgW > 0
                    anchors.fill: parent
                    readonly property real avail: 24
                    readonly property real k: Math.min(1, Math.max(0.01, (stage.width - 2 * editStage.avail) / Math.max(1, win.frameW)),
                                                       Math.max(0.01, (stage.height - 2 * editStage.avail) / Math.max(1, win.frameH)))
                    readonly property real fw: Math.round(win.frameW * editStage.k)
                    readonly property real fh: Math.round(win.frameH * editStage.k)
                    Item {
                        id: eframe
                        x: Math.round((editStage.width - width) / 2)
                        y: Math.round((editStage.height - height) / 2)
                        width: editStage.fw
                        height: editStage.fh
                        clip: true
                        // angle (outer) > turn > mirror (inner)
                        Item {
                            anchors.centerIn: parent
                            width: win.imgW * editStage.k
                            height: win.imgH * editStage.k
                            rotation: win.rot + win.ed.angle
                            Image {
                                anchors.fill: parent
                                visible: !!win.detail.alpha
                                source: win.chequer
                                fillMode: Image.Tile
                                smooth: false
                            }
                            Image {
                                id: epic
                                anchors.fill: parent
                                source: win.shown
                                sourceSize: Qt.size(2048, 2048)
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                cache: true
                                smooth: true
                                autoTransform: true
                                transform: Scale {
                                    origin.x: epic.width / 2
                                    origin.y: epic.height / 2
                                    xScale: win.flipH ? -1 : 1
                                    yScale: win.flipV ? -1 : 1
                                }
                                layer.enabled: win.ed.adjusted
                                layer.smooth: true
                                layer.effect: ShaderEffect {
                                    property real bright: win.ed.bright
                                    property real contrast: win.ed.contrast
                                    property real sat: win.ed.sat
                                    property real warm: win.ed.warm
                                    property real filt: win.ed.filterCode
                                    fragmentShader: Qt.resolvedUrl("shaders/viewer_adjust.frag.qsb")
                                }
                            }
                        }
                    }
                    ViewerCrop {
                        x: eframe.x
                        y: eframe.y
                        width: eframe.width
                        height: eframe.height
                        ed: win.ed
                        pxW: win.frameW
                        pxH: win.frameH
                    }
                }

                // ── COMPARE: the second picture, over the first (swipe, difference) ──
                Item {
                    id: overlay
                    visible: win.comparing && win.cmpMode !== "split"
                    anchors.fill: parent
                    readonly property bool diff: win.cmpMode === "diff"
                    readonly property real cut: overlay.diff ? 0 : Math.round(overlay.width * win.swipeAt)
                    Item {
                        id: clipB
                        x: overlay.cut
                        width: overlay.width - overlay.cut
                        height: overlay.height
                        clip: true
                        ViewerPane {
                            id: paneO
                            x: -overlay.cut
                            width: overlay.width
                            height: overlay.height
                            tag: overlay.diff ? qsTr("Diff") : qsTr("B")
                            name: overlay.diff ? qsTr("difference ×6") : win.cmpName
                            sub: overlay.diff && win.cmpDiff ? win.cmpDiff.percent.toFixed(1) + "%" : ""
                            source: overlay.diff ? (win.cmpDiff ? win.fileUrl(win.cmpDiff.img) : "") : win.cmpShown
                            busy: overlay.diff ? !win.cmpDiff : win.cmpConverting
                            error: overlay.diff ? "" : win.cmpError
                            showWell: overlay.diff
                            chipRight: !overlay.diff
                            linked: win.cmpSync && !overlay.diff
                            fit: win.zoom === "fit"
                            level: win.zoom === "actual" ? 1 : (win.fitScale > 0 ? win.curScale / win.fitScale * paneO.fitScale : 1)
                            onWheelZoom: function (f, cx, cy) { win.pairZoom(f, cx, cy, paneO); }
                            onToggleZoom: function (cx, cy) { win.pairToggle(cx, cy, paneO); }
                            onMoved: win.syncFrom(paneO)
                        }
                    }
                    // the swipe handle
                    Item {
                        visible: !overlay.diff
                        x: overlay.cut - 11
                        width: 22
                        height: overlay.height
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Theme.hair * 2
                            height: parent.height
                            color: Theme.soften(Theme.text, 0.85)
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 22; height: 44; radius: 11
                            color: Theme.soften(Theme.void_, 0.8)
                            border.width: Theme.hair
                            border.color: Theme.soften(Theme.text, 0.85)
                            Text {
                                anchors.centerIn: parent
                                text: "‹›"
                                color: Theme.text
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.SplitHCursor
                            preventStealing: true
                            onPositionChanged: function (m) {
                                if (!pressed) return;
                                var x = mapToItem(overlay, m.x, 0).x;
                                win.swipeAt = Math.max(0.04, Math.min(0.96, x / overlay.width));
                            }
                        }
                    }
                    // the A label sits on the left of the swipe
                    Rectangle {
                        visible: !overlay.diff && win.currentName.length > 0
                        x: Theme.s4; y: Theme.s4
                        width: Math.min(overlay.cut - 2 * Theme.s4, aRow.implicitWidth + 2 * Theme.s4)
                        height: aRow.implicitHeight + 2 * Theme.s2
                        radius: Theme.r1
                        color: Theme.soften(Theme.void_, 0.78)
                        clip: true
                        Row {
                            id: aRow
                            anchors.centerIn: parent
                            spacing: Theme.s3
                            Text { text: "A"; color: Theme.accent; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                            Text { text: win.currentName; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                        }
                    }
                }

                // converting / cannot-open states
                Column {
                    visible: win.current.length > 0 && (win.converting || win.loadError.length > 0)
                    anchors.centerIn: parent
                    width: Math.min(420, parent.width - 48)
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: win.loadError.length ? qsTr("Cannot show this picture") : qsTr("Converting…")
                        color: Theme.text
                        font.family: Theme.fUiTitle
                        font.pixelSize: Theme.tHead
                        font.weight: Font.DemiBold
                    }
                    Text {
                        renderType: Theme.textCrisp
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: win.loadError.length ? win.loadError
                              : qsTr("%1 needs a quick conversion before it can be shown.").arg(win.currentName)
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }
                }
                // short message (copied, moved to the Trash …) — also in full screen
                Rectangle {
                    visible: win.notice.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.s5
                    width: noticeText.implicitWidth + 2 * Theme.s5
                    height: noticeText.implicitHeight + 2 * Theme.s3
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.8)
                    Text {
                        id: noticeText
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: win.notice
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: function (eventPoint) {
                        win.openFileContext(stage, win.current,
                                            eventPoint.position, win.currentName);
                    }
                }
                SetEmpty {
                    visible: win.current.length === 0
                    anchors.centerIn: parent
                    width: Math.min(420, parent.width - 48)
                    icon: "img"
                    title: win.files.length === 0 && win.status.indexOf("No more") === 0 ? qsTr("No more pictures") : qsTr("Open a picture")
                    text: qsTr("The photograph fills the well and the rest of the folder rides the filmstrip. Left and Right arrows step through, + and − zoom, E edits, C compares, ? shows every key.")
                    SetButton { text: qsTr("Open"); primary: true; icon: "folder"; onClicked: win.pick() }
                }
                // the A label in the plain views that have a second pane
                Rectangle {
                    visible: win.comparing && win.cmpMode === "split" && win.currentName.length > 0
                    x: Theme.s4; y: Theme.s4
                    width: Math.min(stage.width - 2 * Theme.s4, aRow2.implicitWidth + 2 * Theme.s4)
                    height: aRow2.implicitHeight + 2 * Theme.s2
                    radius: Theme.r1
                    color: Theme.soften(Theme.void_, 0.78)
                    clip: true
                    Row {
                        id: aRow2
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        Text { text: "A"; color: Theme.accent; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                        Text { text: win.currentName + (win.imgW ? "  ·  " + win.imgW + "×" + win.imgH : ""); width: Math.min(implicitWidth, stage.width - 100); elide: Text.ElideMiddle; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                    }
                }
            }

            // B, beside A (split)
            ViewerPane {
                id: paneB
                visible: win.comparing && win.cmpMode === "split"
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 100
                tag: "B"
                name: win.cmpName
                sub: (win.cmpInfo.width ? win.cmpInfo.width + "×" + win.cmpInfo.height : "")
                source: win.cmpShown
                busy: win.cmpConverting
                error: win.cmpError
                linked: win.cmpSync
                fit: win.zoom === "fit"
                level: win.zoom === "actual" ? 1 : (win.fitScale > 0 ? win.curScale / win.fitScale * paneB.fitScale : 1)
                onWheelZoom: function (f, cx, cy) { win.pairZoom(f, cx, cy, paneB); }
                onToggleZoom: function (cx, cy) { win.pairToggle(cx, cy, paneB); }
                onMoved: win.syncFrom(paneB)
            }

            // the right-hand panel: the edit controls, or the information
            Loader {
                id: side
                active: (win.editing || (win.infoOn && win.current.length > 0)) && !win.fullscreen
                visible: active
                Layout.preferredWidth: win.editing ? 288 : 264
                Layout.maximumWidth: win.editing ? 288 : 264
                Layout.fillHeight: true
                sourceComponent: win.editing ? editPanel : infoPanel
            }
        }

        // the selection bar replaces the foot line while pictures are ticked in the strip
        ListView {
            id: strip
            visible: win.stripOn && !win.fullscreen
            Layout.fillWidth: true
            Layout.preferredHeight: 78
            clip: true
            orientation: ListView.Horizontal
            spacing: 6
            model: win.files
            cacheBuffer: 600
            boundsBehavior: Flickable.StopAtBounds
            Connections {
                target: win
                function onIndexChanged() { strip.positionViewAtIndex(win.index, ListView.Contain); }
            }
            onCountChanged: strip.positionViewAtIndex(win.index, ListView.Contain)
            delegate: Item {
                id: stripItem
                required property var modelData
                required property int index
                width: 64; height: 70
                readonly property bool current: index === win.index
                readonly property bool isB: win.comparing && String(modelData) === win.cmpPath
                readonly property bool picked: win.picks.indexOf(String(modelData)) >= 0
                readonly property bool plain: win.isNative(modelData)
                readonly property string thumb: win.thumbs[String(modelData)] || ""
                // the filmstrip frame: the shell's tile, with the CURRENT
                // one taking the look accent (the same two tokens the chosen
                // segment and the current rail row take) instead of
                // FaceKit.instLit, which is glacier[6] - near-white #FAF6FF
                // under the Alien ice palette, the same off-palette rung that
                // made Calendar's TODAY cell pink
                SmoothRect {
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.void_, 0.40)
                    border.width: 1
                    border.color: (stripItem.current || stripItem.isB) ? Theme.soften(Theme.accent, Theme.aFocus)
                                                                      : Theme.soften(Theme.text, Theme.aWash)
                }
                Image {
                    anchors.fill: parent
                    anchors.margins: 4
                    source: stripItem.plain ? win.fileUrl(stripItem.modelData)
                            : (stripItem.thumb.length ? win.fileUrl(stripItem.thumb) : "")
                    sourceSize.width: 128
                    sourceSize.height: 128
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    smooth: true
                    autoTransform: true
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: !stripItem.plain && stripItem.thumb.length === 0
                    anchors.centerIn: parent
                    text: String(stripItem.modelData).split(".").pop().toUpperCase().substring(0, 5)
                    color: Theme.textDim
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                }
                // A / B markers while comparing, a tick when picked
                Rectangle {
                    visible: win.comparing && (stripItem.current || stripItem.isB)
                    x: 6; y: 6
                    width: 16; height: 16; radius: 8
                    color: Theme.soften(Theme.void_, 0.85)
                    border.width: Theme.hair
                    border.color: Theme.accent
                    Text {
                        anchors.centerIn: parent
                        text: stripItem.current ? "A" : "B"
                        color: Theme.accent
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tMicro + 1
                        font.weight: Font.DemiBold
                        renderType: Theme.textCrisp
                    }
                }
                Rectangle {
                    visible: stripItem.picked
                    x: parent.width - 22; y: 6
                    width: 16; height: 16; radius: 8
                    color: Theme.accent
                    SetGlyph { anchors.centerIn: parent; name: "check"; size: 12; color: Theme.void_ }
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedModifiers: Qt.NoModifier
                    onTapped: { win.go(stripItem.index); win.takeKeys(); }
                }
                // Ctrl+click ticks a picture (batch actions appear below); Shift+click makes it B in a compare
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedModifiers: Qt.ControlModifier
                    onTapped: { win.togglePick(String(stripItem.modelData)); win.takeKeys(); }
                }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    acceptedModifiers: Qt.ShiftModifier
                    onTapped: { win.compareWith(String(stripItem.modelData)); win.takeKeys(); }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: function (eventPoint) {
                        win.openFileContext(stripItem, stripItem.modelData,
                                            eventPoint.position,
                                            win.baseName(stripItem.modelData));
                    }
                }
            }
        }

        Item {
            visible: !win.fullscreen
            Layout.fillWidth: true
            Layout.preferredHeight: win.picks.length ? Theme.instBtnH : statusText.implicitHeight
            Text {
                id: statusText
                visible: win.picks.length === 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                renderType: Theme.textCrisp
                text: win.editing ? win.editLine : win.status
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption + 1
                elide: Text.ElideMiddle
            }
            RowLayout {
                visible: win.picks.length > 0
                anchors.fill: parent
                spacing: Theme.s4
                Text {
                    text: qsTr("%1 selected").arg(win.picks.length)
                    color: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tLabel
                    renderType: Theme.textCrisp
                }
                Item { Layout.fillWidth: true }
                AppGhost {
                    mark: qsTr("Compare")
                    visible: win.picks.length === 2
                    onTapped: {
                        var p = win.picks.slice();
                        win.picks = [];
                        if (p[0] !== win.current) win.go(win.files.indexOf(p[0]));
                        win.compareWith(p[1] === win.current ? p[0] : p[1]);
                    }
                }
                AppGhost {
                    id: copiesBtn
                    mark: qsTr("Copies…")
                    onTapped: {
                        var gp = copiesBtn.mapToItem(null, 0, 0);
                        Menu.openAtPointer(win.batchEntries(), null, qsTr("%1 pictures").arg(win.picks.length), win.x + gp.x, win.y + gp.y);
                    }
                }
                AppGhost { mark: qsTr("Copy paths"); onTapped: { Quickshell.execDetached(["wl-copy", win.picks.join("\n")]); win.say(qsTr("Paths copied")); } }
                AppGhost { icon: "trash"; mark: qsTr("Trash"); onTapped: win.askManyTrash = true }
                AppGhost { mark: qsTr("Clear"); onTapped: win.picks = [] }
            }
        }
    }
    property bool askManyTrash: false

    // ── pair zoom / pan (compare) ──────────────────────────────────────────
    property bool syncing: false
    function pairZoom(f, cx, cy, pane) {
        // the pane under the pointer asked: it is the main pane's zoom that changes, at the same
        // relative point, and the other pane follows
        win.zoomTo(win.curScale * f, cx * picFlick.width / Math.max(1, pane.width), cy * picFlick.height / Math.max(1, pane.height));
    }
    function pairToggle(cx, cy, pane) {
        win.clickZoomAt(cx * picFlick.width / Math.max(1, pane.width), cy * picFlick.height / Math.max(1, pane.height));
    }
    function fracOf(fl) {
        return { x: fl.contentWidth > fl.width ? fl.contentX / (fl.contentWidth - fl.width) : 0.5,
                 y: fl.contentHeight > fl.height ? fl.contentY / (fl.contentHeight - fl.height) : 0.5 };
    }
    // `from` moved: the other panes take its place in the picture
    function syncFrom(from) {
        if (!win.comparing || !win.cmpSync || win.syncing) return;
        win.syncing = true;
        var f = from === picFlick ? win.fracOf(picFlick) : { x: from.fracX, y: from.fracY };
        if (from !== picFlick) picFlick.contentX = picFlick.contentWidth > picFlick.width ? f.x * (picFlick.contentWidth - picFlick.width) : 0;
        if (from !== picFlick) picFlick.contentY = picFlick.contentHeight > picFlick.height ? f.y * (picFlick.contentHeight - picFlick.height) : 0;
        if (from !== paneB) paneB.setFrac(f.x, f.y);
        if (from !== paneO) paneO.setFrac(f.x, f.y);
        win.syncing = false;
    }
    Connections {
        target: picFlick
        function onContentXChanged() { win.syncFrom(picFlick); }
        function onContentYChanged() { win.syncFrom(picFlick); }
    }

    // transparency chequer: a tiny SVG tile in two neutral tints (never a hue)
    readonly property string chequer: "data:image/svg+xml;utf8," + encodeURIComponent(
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16">'
        + '<rect width="16" height="16" fill="white" fill-opacity="0.08"/>'
        + '<rect width="8" height="8" fill="white" fill-opacity="0.16"/>'
        + '<rect x="8" y="8" width="8" height="8" fill="white" fill-opacity="0.16"/></svg>')

    Component {
        id: editPanel
        ViewerEdit {
            ed: win.ed
            frameAspect: win.frameH > 0 ? win.frameW / win.frameH : 1
        }
    }
    Component {
        id: infoPanel
        ViewerInfo {
            name: win.currentName
            path: win.current
            bytes: win.bytes
            mtime: win.mtime
            imgW: win.imgW
            imgH: win.imgH
            exif: win.exif
            meta: win.meta
            detail: win.detail
            hist: win.hist
            folder: win.folder
            position: win.index + 1
            count: win.files.length
            onCopyPath: { Quickshell.execDetached(win.actCmd("copy-path", win.current)); win.say(qsTr("Path copied")); }
            onReveal: Quickshell.execDetached(win.actCmd("open-folder", win.current))
        }
    }

    AppSheet {
        id: trashSheet
        shown: win.askTrash
        title: qsTr("Move this picture to the Trash?")
        body: qsTr("“%1” will be moved to the Trash. You can put it back from there.").arg(win.currentName)
        primaryText: qsTr("Move to Trash")
        onPrimary: win.trashCurrent()
        onCancelled: win.askTrash = false
        onClosed: win.takeKeys()
    }
    AppSheet {
        shown: win.askManyTrash
        title: qsTr("Move %1 pictures to the Trash?").arg(win.picks.length)
        body: qsTr("They will be moved to the Trash. You can put them back from there.")
        primaryText: qsTr("Move to Trash")
        onPrimary: { win.askManyTrash = false; win.trashPicks(); }
        onCancelled: win.askManyTrash = false
        onClosed: win.takeKeys()
    }
    AppSheet {
        shown: win.discardOn
        title: qsTr("Discard your changes?")
        body: qsTr("The picture has changes that are not saved. The original file has not been touched.")
        primaryText: qsTr("Discard")
        primaryDanger: false
        cancelText: qsTr("Keep editing")
        onPrimary: win.discardAndGo()
        onCancelled: win.discardOn = false
        onClosed: win.takeKeys()
    }
    ViewerSaveSheet {
        ed: win.ed
        shown: win.saveSheetOn
        defaultName: win.saveName
        originalExt: win.extOf(win.currentName)
        onSaveCopy: function (name) { win.saveEdit("as", name); }
        onReplaceOriginal: win.saveEdit("replace", "")
        onCancelled: win.saveSheetOn = false
        onClosed: win.takeKeys()
    }
    ViewerHelp {
        shown: win.helpOn
        onCancelled: win.helpOn = false
        onClosed: win.takeKeys()
    }
}
