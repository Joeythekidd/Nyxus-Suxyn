pragma ComponentBehavior: Bound
// Nyxus Suxyn — PHOTOS (was Viewer): one app that is the LIBRARY, the VIEWER and the EDITOR.
//
//   LIBRARY  every picture and clip in the library folders by the day it was taken (Years · Months · Days ·
//            All Photos), Favourites, Recently Added, Videos, Screenshots, Panoramas, People (the phone's own
//            face data, read only), Places (an offline map), Albums, Folders, Duplicates, Hidden, Recently
//            Deleted; search by date, place, person or name; import; multi-select with batch verbs.
//            (PhotosLibrary.qml, data in PhotosLib.qml, backend photos-io.py)
//   VIEWER   the picture fills an immersive black stage; the controls float over it in glass capsules and
//            fade when the pointer rests; filmstrip, zoom / pan / turn / mirror, Info, video playback,
//            slideshow (PhotosShow.qml), compare.
//   EDITOR   crop, straighten, turn, mirror, exposure / highlights / shadows / brightness / contrast /
//            saturation / warmth, vignette, seven filters, Auto, hold \ to see the original.
//
// Opening a file from Files, Screenshot or the terminal (`qs ipc call viewer at <path>`) shows it with the
// rest of its folder, exactly as before; Esc or the Library button goes to the library.
//
// The three picture modes (view / edit / compare):
//   VIEW     zoom / pan / turn / mirror / slideshow / filmstrip / information + histogram
//   EDIT     crop, straighten, turn, mirror, brightness / contrast / saturation / warmth / filter.
//            Saved as a NEW picture (Save a copy); the original is never touched unless the person
//            chooses "Replace original", which sends it to the Trash first.
//   COMPARE  two pictures side by side with linked zoom and pan, a swipe reveal, or their difference.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import "PhotosHistory.js" as PhotosHistory
import "PhotoEditMath.js" as PMath
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Photos")
    iconName: "nyxus-viewer"
    subtitleText: win.libraryOn ? plib.title : (win.currentName.length ? win.currentName : "")
    open: Bus.viewerOpen
    onDismissed: {
        win.takeText();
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
    property bool exifOpen: false   // the HUD's drawer of how the picture was taken (this sitting only)
    property bool statsOn: true
    property string zoom: "fit"   // "fit" | "actual" | "custom" (custom is session-only)
    property real zoomLevel: 1.0  // used when zoom === "custom"
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 1, 1.5, 2, 3, 4, 6, 8]
    // THE MOUNT (T-0103). A picture shown whole does not touch the stage's lip: it keeps a margin of the stage round it,
    // and in that margin stands its mount (a black inner mat and a thin moulding of the plum glass). The margin grows
    // with the stage and is gone in fullscreen, where the picture has the whole screen.
    readonly property int mountPad: win.fullscreen ? 0 : Math.max(12, Math.min(24, Math.round(Math.min(stage.width, stage.height) * 0.035)))
    readonly property real fitScale: win.effW > 0 && win.effH > 0
        ? Math.min(1, Math.max(1, stage.width - 2 * win.mountPad) / win.effW, Math.max(1, stage.height - 2 * win.mountPad) / win.effH) : 1
    readonly property real curScale: win.zoom === "actual" ? 1
        : (win.zoom === "custom" ? win.zoomLevel : win.fitScale)
    property int interval: 4
    property int rot: 0
    property string flip: ""      // "" | "h" | "v" | "hv": mirrored BEFORE the turn, as the saved file is made
    readonly property bool flipH: win.flip.indexOf("h") >= 0
    readonly property bool flipV: win.flip.indexOf("v") >= 0
    property bool setsUnread: false   // viewer.json could not be read: what is on show here is not what is saved in it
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
    property bool histFailed: false       // T-0229 (PRP-0443): the helper could not read it: the panel says so, instead of "Reading…" for good
    // what the picture area shows: the original when Qt can read it, a cached
    // converted copy for HEIC / WebP / AVIF / TIFF (viewer-io.py prep)
    property string shown: ""
    property bool converting: false
    property string loadError: ""
    // F15: the picture is decoded no larger than the stage can show; the whole file is only decoded once the zoom
    // asks for more than that (and then stays for this picture). imgW / imgH are always the FILE's own size, from
    // viewer-io.py stat, never the decoded one. A vector picture is drawn at its own size, as before.
    readonly property int viewCap: Math.max(1024, Math.ceil(Math.max(stage.width, stage.height) * keyHost.Screen.devicePixelRatio / 512) * 512)
    property bool fullRes: false
    property bool fullFailed: false       // the whole file is too big to decode: stay with the capped picture
    readonly property bool vector: /\.svgz?(\?|$)/i.test(win.shown)
    readonly property bool wantsFull: win.imgW > 0 && Math.max(win.imgW, win.imgH) > win.viewCap
        && Math.max(win.imgW, win.imgH) * win.curScale * keyHost.Screen.devicePixelRatio > win.viewCap
    // later, not at once: while a new size arrives the scale is wrong for a moment, and that must not count
    onWantsFullChanged: Qt.callLater(win.checkFull)
    function checkFull() { if (win.wantsFull && !win.fullFailed && pic.status === Image.Ready) win.fullRes = true; }
    // the file's size, from stat; turned to match the picture when the two read the photo's orientation differently
    function setSize(w, h) {
        if (!(w > 0 && h > 0) || win.vector && pic.status === Image.Ready) return;
        var iw = pic.implicitWidth, ih = pic.implicitHeight;
        var swap = pic.status === Image.Ready && (iw > ih && w < h || iw < ih && w > h);
        win.imgW = swap ? h : w;
        win.imgH = swap ? w : h;
    }
    // the decoded picture says how big the file is only when nothing was cut down
    function sizeFromPic() {
        var iw = pic.implicitWidth, ih = pic.implicitHeight;
        if (win.vector) { win.imgW = iw; win.imgH = ih; }
        else if (win.imgW > 0) win.setSize(win.imgW, win.imgH);
        else if (win.fullRes || win.fullFailed || Math.max(iw, ih) < win.viewCap) { win.imgH = ih; win.imgW = iw; }
        else if (!statProc.running) win.fullRes = true;      // stat could not tell
    }
    property var thumbs: ({})
    property bool askTrash: false
    property string notice: ""
    readonly property var nativeExts: [".png", ".jpg", ".jpeg", ".gif", ".bmp", ".svg", ".ico"]
    // size of the picture as it is drawn (a quarter turn swaps width and height)
    readonly property bool keysActive: keyHost.activeFocus
    readonly property bool sheetFocus: trashLate.activeFocus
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
    readonly property bool editDirty: win.editing && (win.ed.changed || emark.pending || win.rot !== win.editRot0 || win.flip !== win.editFlip0)
    readonly property bool unsavedWork: win.editDirty     // AppSlot: never let go with unsaved edits
    property bool editBusy: false
    property bool saveSheetOn: false
    property bool helpOn: false
    property bool discardOn: false
    property string discardThen: ""
    property var picks: []                // paths ticked in the filmstrip (Ctrl+click)

    // ── Photos: the library, and where the pictures on the stage came from ──
    property bool libraryOn: true         // the library is shown (the start of the app)
    property string listMode: "folder"    // folder: a folder opened from Files (viewer-io) | library: a library list
    property var pinfo: ({})              // photos-io.py info for the current picture (favourite, place, albums)
    property bool peek: false             // hold \ in the editor: the original, unedited
    property bool idle: false             // the pointer has rested on the stage: the controls fade
    property bool chromeHold: false       // keep the controls up (a menu, a hover over them, a harness)
    property bool showOn: show.running
    readonly property bool chromeShown: win.chromeHold || !win.idle || win.mode !== "view" || !win.current.length
                                        || win.loadError.length > 0 || win.converting
    readonly property bool isVideo: win.videoPath(win.current)
    readonly property bool curFav: !!win.pinfo.fav
    property alias photosLib: plib
    readonly property PhotosVideo videoRef: videoLate.item as PhotosVideo
    readonly property var showRef: show
    readonly property var libraryView: library
    PhotosLib {
        id: plib
        onOpened: function (paths, index) { win.openList(paths, index, "view"); }
        onNotice: function (t) { win.say(t); }
        onNoticeUndo: function (t, run) { win.sayUndo(t, run); }
        onNoticeSoft: function (t) { if (!win.noticeRun) win.say(t); }
    }
    function videoPath(p) { return /\.(mp4|mov|m4v|mkv|webm|avi|3gp)$/i.test(String(p || "")); }
    function poke() { win.idle = false; idleTimer.restart(); }
    Timer { id: idleTimer; interval: 2600; onTriggered: win.idle = true }
    // the library asked to show these (in this order), from `index`; mode "view" or "edit"
    function openList(paths, index, mode) {
        if (!paths || !paths.length) return;
        win.takeText();
        if (win.editDirty) { win.discardOn = true; win.discardThen = "close"; return; }
        win.listMode = "library";
        win.mode = "view";
        win.ed.reset();
        win.picks = [];
        win.files = paths.slice();
        win.index = Math.max(0, Math.min(index, paths.length - 1));
        win.folder = "";
        win.libraryOn = false;
        win.zoom = "fit";
        win.newPicture();
        win.showCurrent();
        win.poke();
        if (mode === "edit" && !win.videoPath(win.current)) Qt.callLater(function () { win.applyMode("edit"); });
        Qt.callLater(win.takeKeys);
    }
    function backToLibrary() {
        win.takeText();
        if (win.editDirty) { win.askDiscard("library"); return; }
        if (win.mode !== "view") win.applyMode("view");
        win.goFullscreen(false);
        win.playing = false;
        win.libraryOn = true;
        // the library's cursor follows the picture last looked at
        var i = plib.indexOf(win.current);
        Qt.callLater(function () {
            library.focusGrid();
            if (library.grid && i >= 0) { library.grid.cursor = i; library.grid.reveal(i); }
        });
    }
    function startShow(paths, index) {
        win.playing = false;
        if (!show.start(paths, index)) { win.say(qsTr("A slideshow needs pictures (clips are skipped).")); return; }
        win.goFullscreen(true);
        // the library (or a menu closing) may take focus back as it hides: the show keeps the keys
        Qt.callLater(function () { if (show.running) show.forceActiveFocus(); });
    }
    function toggleFav() {
        if (!win.current.length || !win.pinfo.indexed) return;
        var on = !win.pinfo.fav;
        plib.favourite([win.current], on);
        win.pinfo = Object.assign({}, win.pinfo, { fav: on });
    }
    property int infoSeq: 0
    function loadPinfo() {
        var seq = ++win.infoSeq, p = win.current;
        win.pinfo = ({});
        if (!p.length) return;
        plib.call(["info", p], function (j) {
            if (seq !== win.infoSeq || !j) return;
            win.pinfo = j;
            if (win.isVideo && j.w) { win.imgW = j.w; win.imgH = j.h; }
        });
    }

    property alias ed: editState
    property alias editFrame: eframe
    property alias mainFlick: picFlick
    property alias pairB: paneB
    ViewerEditState {
        id: editState
        iw: win.imgW; ih: win.imgH
        onResetTurn: { win.rot = win.editRot0; win.flip = win.editFlip0; win.persist(); }
    }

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

    readonly property color ice: Theme.swaIcePrime
    readonly property color iceHair: Theme.swaLitLook[4]
    readonly property color magma: Theme.mxBleed ? Theme.swaW : Theme.paintLayers.magma[5]
    readonly property string current: (win.files.length && win.index >= 0 && win.index < win.files.length)
                                      ? String(win.files[win.index]) : ""
    readonly property string currentName: {
        var p = win.current;
        if (!p.length) return "";
        var i = p.lastIndexOf("/");
        return i >= 0 ? p.substring(i + 1) : p;
    }

    function io() { return Quickshell.shellPath("viewer-io.py"); }
    function fileUrl(p) {
        var s = String(p || "");
        if (!s.length) return "";
        if (s.indexOf("file:") === 0) return s;
        // (a picture that was replaced keeps its name: the number at the end is what makes Qt read it again)
        return win.plainUrl(s) + (win.redone[s] ? "?v=" + win.redone[s] : "");
    }
    property var redone: ({})             // path -> how often it was replaced while this window is up
    // # % ? and the like are letters of a file's name, and signs in an address
    function plainUrl(s) { return "file://" + String(s).split("/").map(encodeURIComponent).join("/"); }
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
        if (isCurrent && !win.isVideo)
            rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printCurrent(); } });
        if (isCurrent && !win.isVideo)
            rows.push({ label: qsTr("Edit"), icon: "pen", hint: "E", action: function () { win.setMode("edit"); } });
        if (!isCurrent && win.current.length)
            rows.push({ label: qsTr("Compare with the current picture"), icon: "compare", action: function () { win.compareWith(path); } });
        if (isCurrent && win.pinfo.indexed)
            rows.push({ label: win.curFav ? qsTr("Remove from Favourites") : qsTr("Add to Favourites"), icon: "heart", hint: ".",
                        action: function () { win.toggleFav(); } });
        if (win.pinfo.indexed || win.listMode === "library")
            rows.push({ label: qsTr("Add to album"), icon: "layers", items: library.albumEntries([path]) });
        if (isCurrent && win.files.length > 1)
            rows.push({ label: qsTr("Slideshow from here"), icon: "play", hint: "Space", action: function () { win.startShow(win.files, win.index); } });
        if (!win.isArchivePath(path) && !win.videoPath(path))
            rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () {
                win.say(qsTr("Setting wallpaper…"));
                Quickshell.execDetached(win.actCmd("wallpaper", path));
            } });
        rows.push({ label: qsTr("Open containing folder"), icon: "folder", cmd: win.actCmd("open-folder", path) });
        rows.push({ label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", path) });
        if (isCurrent) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Move to Recently Deleted"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "asks-itself", action: function () { win.askDelete(); } });
            rows.push({ separator: true });
        }
        if (win.videoPath(path)) return rows;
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
        rows.push({ label: qsTr("Library"), icon: "grid", hint: "Esc", action: function () { win.backToLibrary(); } });
        rows.push({ label: qsTr("Open…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pick(); } });
        if (win.editing)
            rows.push({ label: qsTr("Save as…"), icon: "save", hint: "Ctrl+Shift+S", action: function () { win.askSaveAs(); } });
        if (win.current.length) {
            rows.push({ label: qsTr("Copy picture"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyCurrent(); } });
            if (!win.isVideo) rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printCurrent(); } });
            rows.push({ label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", win.current) });
            rows.push({ label: qsTr("Show in Files"), icon: "folder", hint: "Ctrl+R", cmd: win.actCmd("open-folder", win.current) });
            rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () { win.wallCurrent(); } });
            rows.push({ separator: true });
            if (win.rot !== 0 || win.flip !== "")
                rows.push({ label: qsTr("Save the turned picture as a copy"), icon: "save", action: function () { win.saveEdit("copy", ""); } });
            if (win.mode === "view" && verbCap.aside === 2 && !win.isVideo) {     // what a narrow stage took off the bar
                if (win.loadError.length === 0 && win.files.length > 1)
                    rows.push({ label: qsTr("Compare with another"), icon: "compare", hint: "C", action: function () { win.setMode("compare"); } });
                plib.loadPhones();
                rows.push({ label: qsTr("Share"), icon: "share", items: library.shareEntries([win.current]) });
            }
            rows.push({ label: qsTr("Slideshow"), icon: "play", hint: "Space", action: function () { win.startShow(win.files, win.index); } });
            rows.push({ label: win.stripOn ? qsTr("Hide the filmstrip") : qsTr("Show the filmstrip"), icon: "film", hint: "T", action: function () { win.stripOn = !win.stripOn; win.persist(); } });
            rows.push({ label: win.chromeHold ? qsTr("Let the controls fade") : qsTr("Keep the controls shown"), icon: "eye", action: function () { win.chromeHold = !win.chromeHold; } });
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
        win.noticeRun = null;
        win.notice = text;
        win.status = text;
        noticeTimer.interval = 2800;
        noticeTimer.restart();
    }
    // a notice with an Undo button: `run` puts it back (it stays a little longer so there is time to reach it)
    property var noticeRun: null
    function sayUndo(text, run) {
        win.notice = text;
        win.status = text;
        win.noticeRun = run || null;
        noticeTimer.interval = 7000;
        noticeTimer.restart();
    }
    // Undo for the folder viewer's Trash (it trashes through viewer-io): find those files in the Trash by where
    // they came from (newest first), put them back, and show the first one again
    property var trashGone: []
    function undoTrashOf(paths, wasIdx) {
        plib.call(["trashlist"], function (j) {
            var items = (j && j.items) || [], ids = [];
            for (var k = 0; k < paths.length; k++)
                for (var t = 0; t < items.length; t++)
                    if (items[t].orig === paths[k] && ids.indexOf(items[t].id) < 0) { ids.push(items[t].id); break; }
            if (!ids.length) { win.say(qsTr("That is no longer in the Trash.")); return; }
            plib.restore(ids, function (back) {
                if (win.libraryOn || !back.length) return;
                var g = win.files.slice(), at = Math.max(0, Math.min(wasIdx, g.length));
                for (var b = back.length - 1; b >= 0; b--) if (g.indexOf(back[b]) < 0) g.splice(at, 0, back[b]);
                win.files = g; win.index = Math.max(0, g.indexOf(back[0]));
                win.newPicture(); win.showCurrent(); win.loadThumbs();
            });
        });
    }
    function holdNotice() { if (win.noticeRun) noticeTimer.restart(); }
    function runNoticeUndo() {
        var r = win.noticeRun;
        win.noticeRun = null;
        win.notice = "";
        if (r) r();
    }
    function takeKeys() { keyHost.forceActiveFocus(); }
    // after a sheet: the library's grid takes the keys again (its own Esc, arrows, Delete), else the picture
    function keysBack() { if (win.libraryOn) library.focusGrid(); else win.takeKeys(); }
    // Print: the shared sheet, as photos: a print size (several to a sheet), a full page, or a contact sheet
    // of a selection. The file on disk is what is printed (a turn that is not saved yet is not in it).
    function printPaths(paths) {
        var ps = (paths || []).filter(function (p) { return p && p.length && !win.videoPath(p) && !win.isArchivePath(p); });
        if (!ps.length) { win.say(qsTr("There is no picture to print (clips cannot be printed).")); return; }
        win.printer().open({ kind: "photos", paths: ps, layout: ps.length > 12 ? "contact" : "full",
                   title: ps.length === 1 ? String(ps[0]).split("/").pop() : qsTr("%1 pictures").arg(ps.length) });
    }
    function printPath(path) { win.printPaths([path]); }
    function printCurrent() {
        if (!win.current.length || win.isVideo || win.isArchivePath(win.current)) { win.say(qsTr("There is no picture to print.")); return; }
        win.printPaths([win.current]);
    }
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
        win.fullRes = false;
        win.fullFailed = false;
        if (win.zoom === "custom") win.zoom = "fit";
        if (!win.current.length) { win.converting = false; return; }
        if (win.videoPath(win.current)) { win.converting = false; return; }      // PhotosVideo plays it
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
        win.takeText();
        if (win.editDirty) { win.askDiscard("go:" + n); return; }
        win.index = n;
        win.newPicture();
    }
    function step(d) {
        if (!win.files.length) return;
        var n = (win.index + d + win.files.length) % win.files.length;
        if (n === win.index) return;
        win.takeText();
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
        win.histFailed = false;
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
        win.takeText();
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
            win.histClear();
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
        if (t === "library") { win.applyMode("view"); win.backToLibrary(); return; }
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
    // what the histogram and the filter swatches are made of (they see Detail too)
    readonly property string editSource: edetail.mainUrl !== "" ? edetail.mainUrl : win.shown
    // ── undo / redo of the edit session: every settled change (a pause after a drag or slider move) is one step ──
    readonly property string editSig: win.editing ? JSON.stringify(win.ed.snapshot(win.rot, win.flip)) : ""
    property int editGen: 0               // PRP-0456: bumps on every edit/turn/mark/photo change while a save may run
    property bool _keepingCurrent: false  // suppresses onCurrentChanged while shifting win.files/win.index for the same photo
    property var editHist: PhotosHistory.fresh("")
    property bool histBusy: false
    readonly property int undoDepth: win.editHist.undo.length
    readonly property int redoDepth: win.editHist.redo.length
    readonly property bool canUndo: win.editing && PhotosHistory.canUndo(win.editHist, win.editSig)
    readonly property bool canRedo: win.editing && PhotosHistory.canRedo(win.editHist)
    function editSnapshot() { return JSON.stringify(win.ed.snapshot(win.rot, win.flip)); }
    function histClear() { histT.stop(); win.editHist = PhotosHistory.fresh(win.editSig); }
    onEditSigChanged: { win.editGen++; if (win.editing && !win.histBusy) histT.restart(); }
    onRotChanged: win.editGen++
    onFlipChanged: win.editGen++
    Connections { target: win.ed; function onMarkRevChanged() { win.editGen++; } }
    onEditingChanged: win.histClear()
    function histCommit() {
        histT.stop();
        if (!win.editing || win.histBusy) return;
        win.editHist = PhotosHistory.commit(win.editHist, win.editSig);
    }
    function histApply(sig) {
        var o = JSON.parse(sig);
        win.histBusy = true;
        win.ed.restore(o);
        win.rot = o.rot; win.flip = o.flip;
        win.histBusy = false;
        win.persist();
    }
    function undoEdit() {
        win.takeText();
        var r = PhotosHistory.undo(win.editHist, win.editSig);
        win.editHist = r.h;
        if (r.apply === null) return false;
        win.histApply(r.apply);
        return true;
    }
    function redoEdit() {
        win.takeText();
        var r = PhotosHistory.redo(win.editHist, win.editSig);
        win.editHist = r.h;
        if (r.apply === null) return false;
        win.histApply(r.apply);
        return true;
    }
    Timer { id: histT; interval: 450; onTriggered: win.histCommit() }
    function resetEdit() {
        win.takeText();
        win.histCommit();
        win.ed.reset();
        win.rot = win.editRot0;
        win.flip = win.editFlip0;
        win.persist();
    }
    // the words still being typed on the picture become part of the edit: before every save, and before anything that
    // asks whether there are changes, or ends the edit
    function takeText() { emark.finishText(); }
    function askSaveAs() { win.takeText(); win.saveSheetOn = true; }
    // mode: "copy" | "replace" | "as"; name only for "as"
    function saveEdit(how, name) {
        if (!win.current.length || win.editBusy) return;
        win.takeText();
        win.editBusy = true;
        win.saveSheetOn = false;
        var arg = how === "replace" ? "replace" : (how === "as" && String(name || "").length ? "as:" + name : "copy");
        // PRP-0456: remember the target photo and edit revision at save start so completion never wipes
        // active edits on another photo or newer edits made while a slow save is running.
        editProc.savePath = win.current;
        editProc.saveSig = win.editSnapshot();
        editProc.saveGen = win.editGen;
        editProc.saveMode = win.mode;
        // the edits go in on stdin: a long drawing is more than a command line may carry
        editProc.told = JSON.stringify(win.ed.ops(win.rot, win.flip)) + "\n";
        editProc.answered = false;
        editProc.command = ["python3", win.io(), "edit", win.current, "-", arg];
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
        win.poke();
        // a running slideshow owns every key (Esc ends the show, never the window), wherever focus is
        if (show.running) return show.key(key, mods);
        // Undo a move to Recently Deleted while its notice is up
        if (ctrl && !shift && key === Qt.Key_Z && win.noticeRun && !win.editing) { win.runNoticeUndo(); return true; }
        // the library has its own keys (the grid's, PhotosLibrary.key); what reaches here is unused there
        if (win.libraryOn) {
            if (ctrl && key === Qt.Key_O) { win.pick(); return true; }
            if (ctrl && key === Qt.Key_P) { var sp = plib.selected(); if (sp.length) { win.printPaths(sp); return true; } win.say(qsTr("Select the pictures to print.")); return true; }
            // Esc with pictures selected clears the selection (wherever focus is, e.g. after a sheet closed)
            if (key === Qt.Key_Escape && plib.selCount > 0) { plib.clearSel(); return true; }
            return false;                       // Esc with nothing selected: the window closes
        }
        // a clip on the stage: its own transport keys first
        if (win.isVideo && win.mode === "view" && !ctrl && win.videoRef && win.videoRef.key(key, mods)) return true;
        if (key === Qt.Key_Backspace) { win.backToLibrary(); return true; }
        if (key === Qt.Key_Period) { win.toggleFav(); return true; }
        if (key === Qt.Key_Backslash && win.editing) { win.peek = true; return true; }
        if (ctrl && key === Qt.Key_S) {
            if (win.editing) { if (shift) win.askSaveAs(); else win.saveEdit("copy", ""); return true; }
            if (win.rot !== 0 || win.flip !== "") { win.saveEdit("copy", ""); return true; }
            return false;
        }
        if (ctrl && key === Qt.Key_Z) { if (!win.editing) return false; if (shift) win.redoEdit(); else win.undoEdit(); return true; }
        if (ctrl && key === Qt.Key_Y) { if (!win.editing) return false; win.redoEdit(); return true; }
        // the markup page has its own keys (tools, Delete, the arrows); what it does not take goes on below
        if (win.editing && win.ed.page === "markup" && emark.key(key, mods)) return true;
        if (win.editing && win.ed.pickWb && key === Qt.Key_Escape) { win.ed.pickWb = false; return true; }
        if (win.editing && !ctrl && key === Qt.Key_J) { win.ed.clipShow = !win.ed.clipShow; return true; }
        // the retouch brush: [ and ] make it smaller and larger
        if (win.editing && win.ed.page === "retouch" && !ctrl && (key === Qt.Key_BracketLeft || key === Qt.Key_BracketRight)) {
            win.ed.rtSize = Math.max(0.002, Math.min(0.12, win.ed.rtSize * (key === Qt.Key_BracketLeft ? 1 / 1.2 : 1.2)));
            return true;
        }
        if (ctrl && key === Qt.Key_P) { win.printCurrent(); return true; }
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
            win.backToLibrary();                // Esc again (in the library) closes the window
            return true;
        case Qt.Key_R:
            win.rotate(shift ? 270 : 90); return true;
        case Qt.Key_L:
            win.rotate(270); return true;
        case Qt.Key_H:
            win.mirror("h"); return true;
        case Qt.Key_V:
            win.mirror("v"); return true;
        case Qt.Key_E:
            if (win.isVideo) return true;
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
            if (win.mode === "view") win.startShow(win.files, win.index);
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
        win.listMode = "folder";
        win.libraryOn = false;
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
        if (j.unread !== undefined) win.setsUnread = j.unread;
        win.viewLoaded = j.rot !== undefined && !j.unread;
        if (j.ok === false && j.error) win.say(j.error);
        else if (win.current.length) win.refreshInfo();
        else win.status = qsTr("Open a picture to begin.");
        win.loadThumbs();
        win.persist();
    }
    function refreshInfo() {
        if (!win.current.length) return;
        win.status = (win.index + 1) + " / " + win.files.length + (win.folder.length ? "  ·  " + win.folder : "");
        win.loadPinfo();
        if (win.videoPath(win.current)) { win.exif = ({}); win.meta = ({}); win.detail = ({}); return; }
        statProc.command = ["python3", win.io(), "stat", win.current];
        statProc.running = false;
        statProc.running = true;
        if (win.infoOn) win.loadHist();
        win.persist();
    }
    // the white balance picker: fx, fy are fractions of the upright picture
    // the Detail helper: asked while a picture is edited and one of its sliders is set, or its loupe is open
    PhotoEditDetail {
        id: edetail
        ed: win.ed
        io: win.io()
        active: win.editing
        path: win.editing ? win.current : ""
        wantLoupe: win.ed.page === "detail" || win.ed.page === "retouch"
        resultOps: win.editing && win.ed.page === "crop" && win.ed.more.crop === true ? win.ed.ops(win.rot, win.flip) : null
    }
    function pickGrey(fx, fy) {
        if (!win.current.length || wbProc.running) return;
        wbProc.told = JSON.stringify(win.ed.ops(0, "")) + "\n";
        wbProc.command = ["python3", win.io(), "wb", win.current, "-", String(fx), String(fy)];
        wbProc.running = true;
    }
    function loadHist() {
        if (!win.current.length) return;
        histProc.command = ["python3", win.io(), "hist", win.current];
        histProc.running = false;
        win.histFailed = false;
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
        // a "-" leaves what is saved
        saveProc.command = ["python3", win.io(), "save",
                            win.current || "",
                            win.setsUnread ? "-" : win.stripOn ? "1" : "0",
                            win.setsUnread ? "-" : win.infoOn ? "1" : "0",
                            win.setsUnread ? "-" : win.zoom === "custom" ? "fit" : win.zoom,
                            win.setsUnread ? "-" : String(win.interval),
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
        if (win.listMode === "library") {
            var gone = win.current, wasIdx = win.index;
            plib.call(["trash", gone], function (j) {
                if (!j || !j.ok) { win.say(qsTr("That picture could not be moved to the Trash.")); return; }
                var f = win.files.slice();
                f.splice(f.indexOf(gone), 1);
                win.files = f;
                win.index = Math.max(0, Math.min(wasIdx, f.length - 1));
                win.newPicture();
                win.showCurrent();
                var ids = j.ids || [];
                if (ids.length) win.sayUndo(qsTr("Moved to Recently Deleted"), function () {
                    plib.restore(ids, function (back) {
                        if (win.libraryOn || !back.length) return;
                        var g = win.files.slice();
                        g.splice(Math.min(wasIdx, g.length), 0, back[0]);
                        win.files = g; win.index = Math.min(wasIdx, g.length - 1);
                        win.newPicture(); win.showCurrent();
                    });
                });
                else win.say(qsTr("Moved to Recently Deleted"));
                plib.reload();
                if (!f.length) win.backToLibrary();
            });
            return;
        }
        win.trashGone = [win.current];
        trashProc.command = ["python3", win.io(), "trash", win.current];
        trashProc.running = false;
        trashProc.running = true;
    }
    function trashPicks() {
        if (!win.picks.length) return;
        if (win.listMode === "library") {
            var ps = win.picks.slice(), cur = win.current, before = win.files.slice();
            win.picks = [];
            plib.call(["trash"].concat(ps), function (j) {
                var moved = j && j.moved ? j.moved : [], ids = j && j.ids ? j.ids : [];
                var f = win.files.filter(function (x) { return moved.indexOf(x) < 0; });
                win.files = f;
                var i = f.indexOf(cur);
                win.index = i >= 0 ? i : Math.max(0, Math.min(win.index, f.length - 1));
                win.newPicture(); win.showCurrent();
                if (ids.length) win.sayUndo(qsTr("Moved %1 to Recently Deleted").arg(moved.length), function () {
                    plib.restore(ids, function (back) {
                        if (win.libraryOn || !back.length) return;
                        var at = win.current;
                        win.files = before.filter(function (x) { return moved.indexOf(x) < 0 || back.indexOf(x) >= 0; });
                        win.index = Math.max(0, win.files.indexOf(at));
                        win.newPicture(); win.showCurrent();
                    });
                });
                else win.say(qsTr("Moved %1 to Recently Deleted").arg(moved.length));
                plib.reload();
                if (!f.length) win.backToLibrary();
            });
            return;
        }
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
    // a picture was replaced under its own name: everything here that shows it reads the file again
    function readAgain(old, now) {
        var m = Object.assign({}, win.redone), ps = old === now ? [now] : [old, now];
        for (var i = 0; i < ps.length; i++) m[ps[i]] = (m[ps[i]] || 0) + 1;
        win.redone = m;
        win.freshThumbs(ps);
        win.thumbsLate = win.thumbsLate.concat(ps);
    }
    // ... its small picture too: at once, and again when the library has read the folder (until then it answers with
    // the preview it made of the old one)
    property var thumbsLate: []
    function freshThumbs(ps) {
        var t = Object.assign({}, plib.thumbs), i;
        for (i = 0; i < ps.length; i++) { delete t[ps[i]]; delete plib._want[ps[i]]; }
        plib.thumbs = t;
        for (i = 0; i < ps.length; i++) if (win.files.indexOf(ps[i]) >= 0) plib.need(ps[i]);
    }
    Connections {
        target: plib
        function onScanningChanged() { if (!plib.scanning && win.thumbsLate.length) { win.freshThumbs(win.thumbsLate); win.thumbsLate = []; } }
    }
    // keep the list and the position after something changed the folder (a saved copy, a trash)
    function adopt(files, keep) {
        win.files = files || [];
        var i = keep ? win.files.indexOf(keep) : -1;
        win.index = i >= 0 ? i : Math.max(0, Math.min(win.index, win.files.length - 1));
        win.loadThumbs();
    }

    // the library's background work runs only while Photos is open and shown: closing (or hiding) the window
    // pauses the indexer where it is; opening it again carries on, and looks for new pictures (cheap: only
    // folders that changed are read)
    onOpenChanged: {
        if (!open) { plib.pause(); return; }
        Qt.callLater(win.takeKeys);
        plib.resume();
        plib.reload();
        if (!plib.scanning && (plib.dirty || Date.now() - plib.lastScan > 60000)) plib.scan(false);
        if (win.libraryOn) Qt.callLater(library.focusGrid);
    }
    onVisibleChanged: {
        if (visible) { Qt.callLater(win.takeKeys); if (win.open) plib.resume(); }
        else plib.pause();
    }
    onCurrentChanged: {
        if (win._keepingCurrent) return;
        win.editGen++;
        if (win.editing) win.histClear();
        win.poke();
        win.showCurrent();
        if (win.comparing && win.current === win.cmpPath) win.cmpPath = win.otherPicture(1);
        if (win.comparing) win.refreshDiff();
    }
    onFilesChanged: {
        win.thumbs = ({});
    }
    onInfoOnChanged: if (win.infoOn && win.hist === null && !win.isVideo) win.loadHist()
    onModeChanged: if (win.mode === "edit" && win.hist === null) win.loadHist()     // Auto needs the histogram

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "viewer"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.viewerOpen = true;
            return "photos";
        }
        // the library, at a section: all fav recent videos screens pano edited hidden dupes albums folders
        // people places trash
        function library(section: string): string {
            Bus.viewerOpen = true;
            if (section.length) plib.open(section, ({}));
            win.backToLibrary();
            return plib.section;
        }
        function search(text: string): string { Bus.viewerOpen = true; win.backToLibrary(); plib.search(text); return text; }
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
            return JSON.stringify({ open: Bus.viewerOpen, library: win.libraryOn, section: plib.section, items: plib.items.length,
                                    selected: plib.selCount, listMode: win.listMode, video: win.isVideo, fav: win.curFav,
                                    current: win.current, index: win.index, count: win.files.length,
                                    zoom: win.zoom, scale: Math.round(win.curScale * 1000) / 1000,
                                    fit: Math.round(win.fitScale * 1000) / 1000, fullscreen: win.fullscreen,
                                    askTrash: win.askTrash, notice: win.notice,
                                    mode: win.mode, rot: win.rot, flip: win.flip, compare: win.cmpPath, cmpMode: win.cmpMode,
                                    editChanged: win.ed.changed,
                                    show: { running: show.running, paused: show.paused, at: show.at, count: show.order.length, shown: show.shownPath, every: show.every } });
        }
        function key(name: string): string {
            var map = { "Enter": Qt.Key_Return, "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Escape": Qt.Key_Escape,
                        "0": Qt.Key_0, "1": Qt.Key_1, "F": Qt.Key_F, "Plus": Qt.Key_Plus, "Minus": Qt.Key_Minus, "Home": Qt.Key_Home, "End": Qt.Key_End,
                        "E": Qt.Key_E, "C": Qt.Key_C, "H": Qt.Key_H, "V": Qt.Key_V, "R": Qt.Key_R, "L": Qt.Key_L, "X": Qt.Key_X,
                        "D": Qt.Key_D, "I": Qt.Key_I, "T": Qt.Key_T, "Question": Qt.Key_Question, "BracketLeft": Qt.Key_BracketLeft,
                        "BracketRight": Qt.Key_BracketRight, "Space": Qt.Key_Space, "Period": Qt.Key_Period, "Delete": Qt.Key_Delete,
                        "Backspace": Qt.Key_Backspace };
            if (map[name] === undefined) return "unknown key";
            return win.onKey(map[name], 0) ? "handled" : "not handled";
        }
        function undo(): string { return win.undoEdit() ? "undone" : "nothing to undo"; }
        function redo(): string { return win.redoEdit() ? "redone" : "nothing to redo"; }
        function editdepth(): string { win.histCommit(); return "undo=" + win.undoDepth + " redo=" + win.redoDepth + " dirty=" + win.editDirty + " rot=" + win.rot + " bright=" + win.ed.bright.toFixed(2) + " angle=" + win.ed.angle.toFixed(1); }
        function adjust(kv: string): string { var a = kv.split("="); win.ed[a[0]] = parseFloat(a[1]); return kv; }
        function click(): string { win.clickZoomAt(picFlick.width / 2, picFlick.height / 2); return "clicked"; }
        function menu(): string {
            var r = win.fileContextEntries(win.current), out = [];
            for (var i = 0; i < r.length; i++) out.push(r[i].separator ? "|" : String(r[i].label));
            return out.join(" / ");
        }
        // show the "Move to the Trash?" sheet WITHOUT answering it (nothing is moved until its button
        // is pressed); `unask` puts it away again. Used to look at the dialog on the live shell.
        function printstate(): string { return win.printer().state(); }
        function ask(): string { win.askDelete(); return win.askTrash ? "asking" : "nothing to ask about"; }
        function unask(): string { win.askTrash = false; return "cancelled"; }
        // modes by name: view | edit | compare
        function mode(name: string): string { win.setMode(name); return win.mode; }
    }

    Timer {
        id: slideTimer
        interval: Math.max(2, win.interval) * 1000
        repeat: true
        running: win.playing && win.files.length > 1 && !show.running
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
        onExited: function (code) {
            if (code !== 0) console.warn("[Viewer] picture info exited code " + code);
            if (win.imgW <= 0 && pic.status === Image.Ready) win.sizeFromPic();
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.name && j.name !== win.currentName) return;      // an older picture answered late
                    win.bytes = j.bytes || 0;
                    win.mtime = j.mtime || 0;
                    win.setSize(j.width || 0, j.height || 0);
                    if (!win.viewLoaded) {
                        if (j.rot !== undefined && j.rot > 0 && win.rot === 0) win.rot = j.rot;
                        if (j.flip && win.flip === "") win.flip = j.flip;
                        win.viewLoaded = !j.unread;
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
                // T-0229 (PRP-0443): no answer, or a "no", for the picture on show ends the wait. An empty stream is a run that
                // was stopped for the next picture, not a failure; a crash leaves its words on stderr, below.
                var s = String(this.text);
                if (!s.trim().length) return;
                try {
                    var j = JSON.parse(s);
                    if (j.ok && String(j.path || "") === win.current) win.hist = j;
                    else if (!j.ok && (!j.path || String(j.path) === win.current)) win.histFailed = true;
                } catch (e) { win.histFailed = true; }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (String(this.text).trim().length && win.hist === null) win.histFailed = true }
    }
    Process {
        id: wbProc
        property string told: ""
        running: false
        stdinEnabled: true
        onStarted: { wbProc.write(wbProc.told); wbProc.told = ""; }
        command: ["python3", win.io(), "last"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                if (!j || String(j.path || "") !== win.current) return;
                if (!j.ok) {
                    win.say(j.why === "bright" ? qsTr("That place is burnt out: there is no colour to read. Try a grey that is not pure white.")
                          : j.why === "dark" ? qsTr("That place is too dark to read. Try a lighter grey.") : qsTr("The picture could not be read."));
                    return;
                }
                win.ed.warm = j.warm; win.ed.tint = j.tint; win.ed.pickWb = false;
                if (!j.exact) win.say(qsTr("Warmth and Tint are as far as they go; the cast is stronger than that."));
            }
        }
    }
    Process {
        id: editProc
        property string told: ""             // the edits, one line
        property bool answered: false        // the helper has said how it went (it always does, unless it was cut short)
        property string savePath: ""         // photo path when saveEdit() started (PRP-0456)
        property string saveSig: ""          // snapshot of edits/rot/flip at save start
        property int saveGen: -1             // win.editGen at save start
        property string saveMode: ""         // win.mode at save start
        running: false
        stdinEnabled: true
        command: ["python3", win.io(), "last"]
        onStarted: { editProc.write(editProc.told); editProc.told = ""; }
        onExited: function (code) { if (code !== 0) console.warn("[Viewer] edit exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    editProc.answered = true;
                    if (j.ok) {
                        var orig = editProc.savePath || win.current;
                        var cur = win.current;
                        var samePhoto = !win.libraryOn && cur === orig;
                        var unchanged = samePhoto
                                        && win.mode === editProc.saveMode
                                        && win.editGen === editProc.saveGen
                                        && win.editSnapshot() === editProc.saveSig
                                        && !emark.pending
                                        && emark.drag === ""
                                        && !eret.drawing
                                        && !win.ed.quadEdit;
                        if (j.mode !== "replace" && j.out) plib.link(j.out, orig);
                        if (j.mode === "replace") win.readAgain(orig, j.out);
                        if (unchanged) {
                            win.takeText();
                            win.ed.reset();
                            win.rot = 0;
                            win.flip = "";
                            win.histClear();
                            win.mode = "view";
                            if (win.listMode === "library") {
                                var f = win.files.slice(), at = f.indexOf(orig);
                                if (j.mode === "replace") { if (j.out && at >= 0) f[at] = j.out; }
                                else if (j.out) { f.splice(at + 1, 0, j.out); at = at + 1; }
                                win.files = f;
                                win.index = Math.max(0, at);
                                win.newPicture();
                                win.showCurrent();
                                plib.reload();
                            } else {
                                win.adopt(j.files, j.out);
                                if (j.mode === "replace") { win.newPicture(); win.showCurrent(); }
                            }
                            win.takeKeys();
                        } else {
                            // PRP-0456: user switched photos, went to library, or edited further while saving;
                            // keep active edits/undo/mode untouched and only refresh the backing file list.
                            if (win.listMode === "library") {
                                var lf = win.files.slice(), lat = lf.indexOf(orig);
                                if (lat >= 0) {
                                    if (j.mode === "replace") { if (j.out) lf[lat] = j.out; }
                                    else if (j.out) lf.splice(lat + 1, 0, j.out);
                                    var keepLib = (samePhoto && j.mode === "replace" && j.out) ? j.out : cur;
                                    var ci = lf.indexOf(keepLib);
                                    win._keepingCurrent = ci >= 0;
                                    try {
                                        win.files = lf;
                                        if (ci >= 0) win.index = ci;
                                    } finally {
                                        win._keepingCurrent = false;
                                    }
                                }
                                plib.reload();
                            } else if (!j.folder || win.folder === j.folder) {
                                var keepFolder = (samePhoto && j.mode === "replace" && j.out) ? j.out : cur;
                                var nf = j.files || [];
                                var nci = keepFolder ? nf.indexOf(keepFolder) : -1;
                                if (nci >= 0) {
                                    win._keepingCurrent = true;
                                    try {
                                        win.files = nf;
                                        win.index = nci;
                                    } finally {
                                        win._keepingCurrent = false;
                                    }
                                    win.loadThumbs();
                                }
                            }
                        }
                        // a replaced original keeps its place; a copy opens (when unchanged)
                        var msg = j.mode === "replace"
                            ? qsTr("Replaced. The original is in the Trash.")
                            : (j.downscaled
                                ? qsTr("Saved “%1” (%2 × %3 px)").arg(j.name).arg(j.width).arg(j.height)
                                : qsTr("Saved “%1”").arg(j.name));
                        win.say(msg);
                    } else
                        win.say(j.error || qsTr("The edited picture could not be saved."));
                } catch (e) { if (editProc.answered) win.say(qsTr("The edited picture could not be saved.")); }
            }
        }
        // over, however it ended, also when it could not even be started: saving is free again, and a save that gave no
        // answer is said to have failed. The edits are only let go when a picture was saved.
        onRunningChanged: {
            if (editProc.running) return;
            win.editBusy = false;
            if (!editProc.answered) { editProc.answered = true; win.say(qsTr("The edited picture could not be saved.")); }
        }
    }
    // The helper keeps its own time (viewer-io.py _clock) and says so when it is up. This one is for a helper that can
    // not even do that any more: it is asked to stop, and a quarter of a minute later it is stopped.
    Timer {
        id: editWatch
        property bool asked: false
        interval: editWatch.asked ? 15000 : 1000 * Math.round(420 + 12 * Math.max(win.imgW * win.imgH, win.outW * win.outH) / 1e6)
        repeat: true
        running: win.editBusy
        onRunningChanged: editWatch.asked = false
        onTriggered: { editProc.signal(editWatch.asked ? 9 : 15); editWatch.asked = true; }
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
                            var gone = win.trashGone.slice();
                            win.sayUndo(qsTr("Moved to the Trash"), function () { win.undoTrashOf(gone, wasIdx); });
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
                        var went = (j.moved || []).slice(), at = win.index;
                        var tmsg = j.failed.length ? qsTr("Moved %1 to the Trash, %2 could not be moved").arg(j.moved.length).arg(j.failed.length)
                                                   : qsTr("Moved %1 pictures to the Trash").arg(j.moved.length);
                        if (went.length) win.sayUndo(tmsg, function () { win.undoTrashOf(went, at); });
                        else win.say(tmsg);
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
                    if (!String(this.text).trim().length) return;       // a conversion superseded by a newer one
                    var j = JSON.parse(String(this.text));
                    if (String(j.path || "") !== win.current) return;   // an older picture finished late
                    win.converting = false;
                    if (j.ok) { win.loadError = ""; win.shown = win.fileUrl(j.src); }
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
                    if (!String(this.text).trim().length) return;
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
    Timer { id: noticeTimer; interval: 2800; onTriggered: { win.notice = ""; win.noticeRun = null; } }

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
    // ══ THE DARKROOM HUD ══  what the floating pill and its drawer read out. Numbers, units
    // and names only (nothing here is a sentence), so every line reads the same in any language.
    readonly property string dimsText: (win.imgW > 0 && win.imgH > 0) ? win.imgW + " × " + win.imgH : ""
    // megapixels · shape · format
    readonly property string factsLine: {
        var f = [];
        if (win.megapixels.length) f.push(win.megapixels + " MP");
        if (win.aspect.length) f.push(win.aspect);
        if (win.currentExt.length) f.push(win.currentExt);
        return f.join("  ·  ");
    }
    // The drawer's readings, each under its own sign: what took it and through which glass
    // (row 0), then how (focal length · aperture · shutter · ISO), when, and the file itself
    // (row 1). A reading with nothing to say is left out, so a drawing or a screenshot shows
    // the file's own facts alone.
    readonly property var exifLines: {
        var e = win.exif || {}, out = [], how = [];
        function has(v) { return v !== undefined && v !== null && String(v).length > 0; }
        var mk = has(e.Make) ? String(e.Make) : "", md = has(e.Model) ? String(e.Model) : "";
        // many cameras write the maker into the model too: say it once
        var cam = (mk.length && md.toLowerCase().indexOf(mk.toLowerCase()) === 0) ? md : (mk + " " + md).trim();
        if (cam.length) out.push({ row: 0, icon: "eye", art: "camera-web", text: cam });      // T-0171: the camera is a device, drawn as one
        if (has(e.LensModel)) out.push({ row: 0, icon: "zoom", text: String(e.LensModel) });
        if (has(e.FocalLength)) how.push(String(e.FocalLength));
        if (has(e.FNumber)) how.push("f/" + e.FNumber);
        if (has(e.ExposureTime)) how.push(String(e.ExposureTime));
        if (has(e.ISOSpeedRatings)) how.push("ISO " + e.ISOSpeedRatings);
        if (how.length) out.push({ row: 1, icon: "sun", text: how.join("  ·  ") });
        if (win.takenText.length) out.push({ row: 1, icon: "clock", text: win.takenText });
        if (win.factsLine.length) out.push({ row: 1, icon: "layers", text: win.factsLine });
        return out;
    }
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
    // a narrow window (or large text): the editor's bar keeps Cancel and the two saves readable, and Revert and
    // Save as… go down to their signs (their names stay in the tip)
    readonly property bool tightBar: win.width < 1000 * Math.max(1, Theme.typePx(100) / 100)
    // the saved picture's size: the crop, then the mat and the canvas round it, then the saved size
    readonly property var outSize: PMath.finalSize(Math.max(1, Math.round(win.frameW * win.ed.cropW)), Math.max(1, Math.round(win.frameH * win.ed.cropH)),
                                                   win.ed.border, win.ed.canvas, win.ed.resize, win.ed.pct)
    readonly property int outW: win.outSize.w
    readonly property int outH: win.outSize.h
    readonly property string turnText: {
        var t = [];
        if (win.rot) t.push(win.rot + "°");
        if (win.flipH) t.push(qsTr("↔"));
        if (win.flipV) t.push(qsTr("↕"));
        return t.join(" ");
    }
    // the title capsule's two lines
    readonly property string titleLine: {
        if (win.editing) return qsTr("Editing  ·  %1").arg(win.currentName);
        if (win.comparing) return qsTr("Compare  ·  %1").arg(win.currentName);
        var t = win.pinfo.taken;
        if (t) {
            var d = new Date(t * 1000);
            var dn = [qsTr("Sun"), qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat")];
            var mn = [qsTr("Jan"), qsTr("Feb"), qsTr("Mar"), qsTr("Apr"), qsTr("May"), qsTr("Jun"), qsTr("Jul"), qsTr("Aug"), qsTr("Sep"), qsTr("Oct"), qsTr("Nov"), qsTr("Dec")];
            return dn[d.getDay()] + " " + d.getDate() + " " + mn[d.getMonth()] + " " + d.getFullYear() + "  ·  "
                   + (d.getHours() < 10 ? "0" : "") + d.getHours() + ":" + (d.getMinutes() < 10 ? "0" : "") + d.getMinutes();
        }
        return win.currentName;
    }
    readonly property string subLine: {
        if (win.editing) return win.editDirty ? qsTr("%1 × %2 px  ·  saves as “%3”").arg(win.outW).arg(win.outH).arg(win.saveName)
                                              : qsTr("The original is never changed");
        if (win.comparing) return win.cmpName.length ? qsTr("against %1").arg(win.cmpName) : "";
        var a = [];
        if (win.pinfo.place) a.push(win.pinfo.place + (win.pinfo.country ? ", " + win.pinfo.country : ""));
        if (win.pinfo.taken) a.push(win.currentName);
        if (win.files.length > 1) a.push((win.index + 1) + " / " + win.files.length);
        return a.join("  ·  ");
    }

    Item {
        id: keyHost
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }
        Keys.onReleased: function (ev) { if (ev.key === Qt.Key_Backslash && win.peek) { win.peek = false; ev.accepted = true; } }

        // ═════════════ the LIBRARY ═════════════
        PhotosLibrary {
            id: library
            anchors.fill: parent
            visible: win.libraryOn && !show.running
            lib: plib
            win: win
            onOpenPaths: function (paths, i) { win.openList(paths, i, "view"); }
            onSlideshow: function (paths, i) { win.startShow(paths, i); }
            onComparePair: function (paths) { win.openList(paths, 0, "view"); Qt.callLater(function () { win.compareWith(paths[1]); }); }
            onEditPath: function (paths, i) { win.openList(paths, i, "edit"); }
        }

        // ═════════════ the picture: an immersive stage, B beside it, Info or Edit at the side ═════════════
        RowLayout {
            id: viewRow
            anchors.fill: parent
            visible: !win.libraryOn && !show.running
            spacing: Theme.s4

            Item {
                id: stage
                z: 2                  // its floating controls also cover B (a compare's split pane)
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 100
                // the picture WELL. Grammar §9c4: what sits behind content is
                // content colour - a photograph is judged against near-black,
                // not against a tinted interface surface - so this stays
                // Theme.swaVoid and only the SHAPE joins the system (Theme.r2,
                // the radius every card and row in the shell takes, instead of
                // the instrument's TL/BR chamfer).
                RoseFace {
                    asWell: true; roseRadius: Theme.rPlate; poolA: 0.15
                    // THE DARKROOM. This well is the black behind a PICTURE: the one well the
                    // one-glass look keeps (RoseFace `wellKeep`). Without it the well was not
                    // drawn at all under that look and a photograph stood on the window's
                    // plum glass, which tints every shadow in it.
                    wellKeep: true
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.swaVoid, 0.94)      // the immersive well: near-black, content colour
                    border.width: win.fullscreen ? 0 : Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                // THE DARKROOM (T-0103). While a picture is on the stage, the stage is content black from lip to lip:
                // the look's kept well is a pool that feathers out, which left the picture standing between two
                // bands of the window's plum. A photograph is judged against black, so the black is whole, crisp
                // at its edge, with one hairline of light along its upper lip (the well is carved INTO the glass).
                // Fullscreen is the darkroom with the door shut: content black to every edge
                // of the STAGE, no rim and no feather. The window's own title bar and the margin
                // round the stage are the window frame's and stay as they are.
                Rectangle {
                    id: darkroom
                    anchors.fill: parent
                    visible: win.fullscreen || win.current.length > 0
                    radius: win.fullscreen ? 0 : Theme.r2
                    antialiasing: true
                    color: Theme.swaVoid
                    Rectangle {
                        id: darkLip
                        visible: !win.fullscreen
                        x: Theme.r2 + Theme.s4
                        width: parent.width - 2 * x
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.mbA(0) }
                            GradientStop { position: 0.5; color: Theme.mbA(0.20) }
                            GradientStop { position: 1.0; color: Theme.mbA(0) }
                        }
                    }
                    // THE WALLS OF THE WELL (T-0103): depth for the room itself. The well is cut into plum glass, so its
                    // four walls are that glass seen edge on: the plum is strongest at the lip and has turned to black a
                    // few steps in (black out of the plum glass, never a tint on the picture: all of it lies UNDER the
                    // picture, which covers what it covers). The lower lip, which faces the light, takes one more hairline.
                    Repeater {
                        model: win.fullscreen ? [] : [0, 1, 2, 3]            // top, foot, left, right
                        delegate: Rectangle {
                            id: wall
                            required property int modelData
                            readonly property bool flat: wall.modelData < 2
                            // a wall runs the whole length of its side and is rounded like the well, so two walls meet in
                            // each corner (a wall that stopped short of the corner left a black notch there); it is at least
                            // two corner radii deep, or the rounding would be cut down to half its depth
                            readonly property int reach: Math.round(Math.max(2 * Theme.r2, Math.min(44, Math.min(darkroom.width, darkroom.height) * 0.07)))
                            x: wall.modelData === 3 ? darkroom.width - wall.reach - 1 : 1
                            y: wall.modelData === 1 ? darkroom.height - wall.reach - 1 : 1
                            width: wall.flat ? darkroom.width - 2 : wall.reach
                            height: wall.flat ? wall.reach : darkroom.height - 2
                            radius: Theme.r2 - 1
                            antialiasing: true
                            gradient: Gradient {
                                orientation: wall.flat ? Gradient.Vertical : Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.soften(Theme.calTodayPool, (wall.modelData === 0 || wall.modelData === 2) ? 0.22 : 0) }
                                GradientStop { position: 0.5; color: Theme.soften(Theme.calTodayPool, 0.05) }
                                GradientStop { position: 1.0; color: Theme.soften(Theme.calTodayPool, (wall.modelData === 0 || wall.modelData === 2) ? 0 : 0.22) }
                            }
                        }
                    }
                    Rectangle {
                        id: darkFloor
                        visible: !win.fullscreen
                        x: Theme.r2 + Theme.s4
                        y: parent.height - 1
                        width: parent.width - 2 * x
                        height: 1
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.mbA(0) }
                            GradientStop { position: 0.5; color: Theme.mbA(0.12) }
                            GradientStop { position: 1.0; color: Theme.mbA(0) }
                        }
                    }
                }
                HoverHandler { id: stageHover; onPointChanged: win.poke() }
                Flickable {
                    id: picFlick
                    visible: win.current.length > 0 && win.loadError.length === 0 && !win.editing && !win.isVideo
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
                        // ── the zoom settles, the next picture arrives ──
                        // A zoom that was ASKED for (wheel, + / −, 1:1, whole picture) lands at
                        // once in the layout, so the point under the pointer never drifts; only
                        // the eye is eased: the picture starts a breath off its new size and
                        // settles onto it. A window being resized (whole picture → whole
                        // picture) is left alone. Stepping through the folder (← →, the
                        // filmstrip) brings the next picture up out of the dark from the side
                        // it came from, once it has loaded; nothing waits on the animation.
                        property real settle: 1
                        property real wasScale: 0
                        property string wasZoom: "fit"
                        property int wasIndex: -1
                        property bool fresh: false       // a step was taken; the picture for it is not up yet
                        property real arrive: 1          // 0 → 1 as that picture comes up
                        property int arriveDir: 0        // −1 it came from the left, +1 from the right
                        scale: holder.settle
                        opacity: holder.arrive
                        transform: Translate { x: (1 - holder.arrive) * holder.arriveDir * Theme.s8 }
                        NumberAnimation { id: zoomSettle; target: holder; property: "settle"; to: 1; duration: Theme.durBase; easing.type: Easing.OutCubic }
                        NumberAnimation { id: arriveAnim; target: holder; property: "arrive"; from: 0; to: 1; duration: Theme.durBase; easing.type: Easing.OutCubic }
                        Connections {
                            target: win
                            function onCurScaleChanged() {
                                var was = holder.wasScale, now = win.curScale, mode = holder.wasZoom;
                                holder.wasScale = now;
                                holder.wasZoom = win.zoom;
                                if (was <= 0 || now <= 0 || (mode === "fit" && win.zoom === "fit")) return;
                                zoomSettle.stop();
                                holder.settle = Math.max(0.96, Math.min(1.04, holder.settle * was / now));
                                zoomSettle.start();
                            }
                            function onIndexChanged() {
                                var n = win.files.length, d = holder.wasIndex < 0 ? 0 : win.index - holder.wasIndex;
                                if (n > 2 && Math.abs(d) === n - 1) d = -d;      // round the end of the folder
                                holder.arriveDir = d > 0 ? 1 : (d < 0 ? -1 : 0);
                                holder.wasIndex = win.index;
                                holder.fresh = true;
                            }
                        }
                        Connections {
                            target: pic
                            function onStatusChanged() {
                                if (pic.status !== Image.Ready || !holder.fresh) return;
                                holder.fresh = false;
                                arriveAnim.restart();
                            }
                        }
                        // THE MOUNT (T-0103): the frame round the picture, with a depth of its own. From the picture
                        // outward: a hairline where the print ends, a mat of content black (a photograph is judged
                        // against black, so nothing coloured touches it), then a thin moulding of the plum glass, lit
                        // from above (a point of white along its upper edge, a fainter one on the lip the picture
                        // rests on), then the plum's own glow dying into the black wall. All of it lies in the margin
                        // the fit leaves (win.mountPad) and under the picture: it never draws on a pixel of it.
                        // It is drawn once for a picture and a size; nothing in it moves by itself.
                        Item {
                            id: mount
                            objectName: "viewerMount"
                            readonly property int pad: win.mountPad
                            readonly property int mat: Math.max(3, Math.round(mount.pad * 0.30))          // black, between print and moulding
                            readonly property int bar: Math.max(3, Math.round(mount.pad * 0.26))          // the moulding's face
                            readonly property int out: 1 + mount.mat + mount.bar                          // print edge to the moulding's outer edge
                            readonly property int glow: Math.max(0, mount.pad - mount.out - 1)
                            anchors.fill: parent
                            visible: mount.pad > 0 && pic.status === Image.Ready && win.imgW > 0
                            Repeater {                                    // the glow under the moulding: three steps into the dark
                                model: 3
                                delegate: Rectangle {
                                    required property int index
                                    readonly property real step: mount.glow * (index + 1) / 3
                                    anchors.fill: parent
                                    anchors.margins: -(mount.out + step)
                                    radius: 3 + step
                                    antialiasing: true
                                    color: Theme.soften(Theme.calTodayPool, 0.07)
                                }
                            }
                            Rectangle {                                   // the mat: content black out to the moulding
                                anchors.fill: parent
                                anchors.margins: -mount.out
                                radius: 3
                                antialiasing: true
                                color: Theme.swaVoid
                            }
                            Rectangle {                                   // the moulding: a band of the plum glass
                                id: moulding
                                anchors.fill: parent
                                anchors.margins: -mount.out
                                radius: 3
                                antialiasing: true
                                color: Theme.mbA(0)
                                border.width: mount.bar
                                border.color: Theme.soften(Theme.calTodayPool, 0.40)
                                Rectangle {                               // its outer edge, all round: the glass has a thickness
                                    anchors.fill: parent
                                    radius: 3
                                    antialiasing: true
                                    color: Theme.mbA(0)
                                    border.width: 1
                                    border.color: Theme.mbA(0.09)
                                }
                                Rectangle {                               // the light on its upper edge, gone before the corners
                                    x: 3; width: parent.width - 6; height: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Theme.mbA(0) }
                                        GradientStop { position: 0.5; color: Theme.mbA(0.40) }
                                        GradientStop { position: 1.0; color: Theme.mbA(0) }
                                    }
                                }
                                Rectangle {                               // the upper bar's under-side is in its own shadow
                                    x: mount.bar; y: mount.bar; width: parent.width - 2 * mount.bar; height: Math.max(2, mount.mat - 1)
                                    gradient: Gradient {
                                        GradientStop { position: 0.0; color: Theme.soften(Theme.calTodayPool, 0.30) }
                                        GradientStop { position: 1.0; color: Theme.soften(Theme.calTodayPool, 0) }
                                    }
                                }
                                Rectangle {                               // the lip the picture rests on faces the light
                                    x: mount.bar; y: parent.height - mount.bar - 1; width: parent.width - 2 * mount.bar; height: 1
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: Theme.mbA(0) }
                                        GradientStop { position: 0.5; color: Theme.mbA(0.24) }
                                        GradientStop { position: 1.0; color: Theme.mbA(0) }
                                    }
                                }
                            }
                            Rectangle {                                   // the print edge: one hairline round the picture, outside it
                                id: printEdge
                                anchors.fill: parent
                                anchors.margins: -1
                                visible: !win.detail.alpha
                                color: Theme.mbA(0)
                                border.width: 1
                                border.color: Theme.mbA(0.14)
                            }
                        }
                        // turn (outer) around mirror (inner): the file is made flip first, then turn
                        Item {
                            id: turnBox
                            anchors.centerIn: parent
                            width: win.imgW > 0 ? win.imgW * win.curScale : stage.width
                            height: win.imgH > 0 ? win.imgH * win.curScale : stage.height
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
                                visible: win.imgW > 0
                                source: win.shown
                                // turnBox already has the picture's shape. Stretch, not PreserveAspectFit: with that
                                // one Qt also ENLARGES a small picture to sourceSize while decoding it.
                                fillMode: Image.Stretch
                                sourceSize: win.fullRes || win.vector ? undefined : Qt.size(win.viewCap, win.viewCap)
                                retainWhileLoading: true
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
                                    if (status === Image.Ready) { win.sizeFromPic(); Qt.callLater(win.checkFull); }
                                    else if (status === Image.Error && win.fullRes) {
                                        win.fullFailed = true;
                                        win.fullRes = false;
                                        win.say(qsTr("This picture is too large to show at full size. It is shown at screen size."));
                                    } else if (status === Image.Error && win.shown.length > 0)
                                        win.loadError = qsTr("This picture could not be opened. The file may be damaged, or it is not a picture.");
                                }
                            }
                            // (in fullscreen, where there is no mount, one hairline still marks where the picture ends, so a
                            // night sky or a black poster does not dissolve into the dark; it lies just outside the picture)
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: -1
                                visible: win.mountPad === 0 && pic.status === Image.Ready && !win.detail.alpha
                                color: Theme.mbA(0)
                                border.width: 1
                                border.color: Theme.mbA(0.10)
                            }
                        }
                    }
                }
                // wheel = zoom at the cursor (above the Flickable so it never scrolls);
                // the mouse's back / forward buttons step through the folder
                MouseArea {
                    anchors.fill: parent
                    visible: win.current.length > 0 && !win.editing && !win.isVideo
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
                    enabled: !win.editing && !win.isVideo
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
                    Drag.mimeData: ({ "text/uri-list": win.plainUrl(win.current) + "\r\n" })
                }
                DragHandler {
                    id: outDrag
                    target: null
                    enabled: win.current.length > 0 && (!picFlick.interactive || win.isVideo) && win.mode === "view"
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

                // the counts behind the editor's histogram: made here, and not in the panel that shows them, because the
                // panel is taken away the moment a picture is saved (PhotoEditCount.qml says why that matters)
                PhotoEditCount {
                    ed: win.ed
                    source: win.editing ? win.editSource : ""
                    active: win.editing && win.ed.page === "light"
                }

                // ── EDIT: the straightened frame, the crop over it ─────────
                Item {
                    id: editStage
                    visible: win.editing && win.current.length > 0 && win.loadError.length === 0 && win.imgW > 0
                    anchors.fill: parent
                    anchors.topMargin: Theme.s4 + 52 - 16         // below the bar (Cancel ... Save a copy), in every section and size
                    readonly property real avail: 24
                    readonly property real k: Math.min(1, Math.max(0.01, (editStage.width - 2 * editStage.avail) / Math.max(1, win.frameW)),
                                                       Math.max(0.01, (editStage.height - 2 * editStage.avail) / Math.max(1, win.frameH)))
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
                            // the perspective is the frame's (it comes after the turn), carried into this item's own space
                            transform: Matrix4x4 { matrix: win.ed.quadEdit ? PMath.editItem(0, 0, null, null, 1, 1, 1, 1, 0)        // (flat while the page's corners are placed)
                                                           : PMath.editItem(win.ed.persV, win.ed.persH, win.ed.quad, win.ed.quadTo, eframe.width, eframe.height, win.imgW * editStage.k, win.imgH * editStage.k, win.rot + win.ed.angle) }
                            Image {
                                anchors.fill: parent
                                visible: !!win.detail.alpha
                                source: win.chequer
                                fillMode: Image.Tile
                                smooth: false
                            }
                            // the picture and what is drawn on it are one thing: mirrored together, and the
                            // light and colour of the edit fall on both (as in the saved file)
                            Item {
                                id: econtent
                                anchors.fill: parent
                                transform: Scale {
                                    origin.x: econtent.width / 2
                                    origin.y: econtent.height / 2
                                    xScale: win.flipH ? -1 : 1
                                    yScale: win.flipV ? -1 : 1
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
                                    opacity: edet.visible ? 0 : 1          // (kept: what is drawn on it is measured against it)
                                }
                                // Detail (sharpen, clarity, texture, haze, noise, grain): the helper's copy of the
                                // picture with Detail on it stands in the picture's place; the light and colour of
                                // the edit fall on it as on the picture
                                Image {
                                    id: edet
                                    anchors.fill: parent
                                    visible: status === Image.Ready && !win.peek
                                    source: edetail.mainUrl
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: false
                                    cache: false
                                    smooth: true
                                }
                                PhotoEditInk {
                                    id: eink
                                    anchors.fill: parent
                                    visible: !win.peek
                                    ed: win.ed
                                    k: editStage.k
                                    pic: epic
                                }
                                // the white balance picker: the next press names something grey (in the picture's own,
                                // unmirrored space, so the place is the place in the file)
                                MouseArea {
                                    anchors.fill: parent
                                    visible: win.ed.pickWb && win.ed.page === "colour" && !win.peek
                                    cursorShape: Qt.CrossCursor
                                    onClicked: function (m) {
                                        var pw = epic.paintedWidth, ph = epic.paintedHeight;
                                        if (pw <= 0 || ph <= 0) return;
                                        var fx = (m.x - (width - pw) / 2) / pw, fy = (m.y - (height - ph) / 2) / ph;
                                        if (fx >= 0 && fx <= 1 && fy >= 0 && fy <= 1) win.pickGrey(fx, fy);
                                    }
                                }
                                // the Detail section's loupe looks where the picture is pressed
                                MouseArea {
                                    anchors.fill: parent
                                    visible: win.ed.page === "detail"
                                    cursorShape: Qt.CrossCursor
                                    function look(m) {
                                        var pw = epic.paintedWidth, ph = epic.paintedHeight;
                                        if (pw <= 0 || ph <= 0) return;
                                        win.ed.loupeX = Math.max(0, Math.min(1, (m.x - (width - pw) / 2) / pw));
                                        win.ed.loupeY = Math.max(0, Math.min(1, (m.y - (height - ph) / 2) / ph));
                                    }
                                    onPressed: function (m) { look(m); }
                                    onPositionChanged: function (m) { if (pressed) look(m); }
                                }
                                // ... and a small frame shows where that is
                                Rectangle {
                                    visible: win.ed.page === "detail" && edetail.fullW > 0 && !win.peek
                                    readonly property real k: epic.paintedWidth / Math.max(1, edetail.fullW)
                                    width: Math.max(10, edetail.loupeW * k)
                                    height: Math.max(10, edetail.loupeH * k)
                                    x: (parent.width - epic.paintedWidth) / 2 + win.ed.loupeX * epic.paintedWidth - width / 2
                                    y: (parent.height - epic.paintedHeight) / 2 + win.ed.loupeY * epic.paintedHeight - height / 2
                                    color: "transparent"
                                    border.width: 1.5
                                    border.color: "#ffffff"
                                    Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: 1; border.color: Qt.rgba(0, 0, 0, 0.6) }
                                }
                                layer.enabled: (win.ed.toned || win.ed.clipShow) && !win.peek
                                layer.smooth: true
                                layer.effect: PhotoEditTone { ed: win.ed; showClip: win.ed.clipShow }
                            }
                            // the hand that draws: over the picture, in its own turned and mirrored space
                            PhotoEditMarkup {
                                id: emark
                                anchors.fill: parent
                                visible: win.ed.page === "markup" && !win.peek
                                enabled: visible
                                ed: win.ed
                                inkLayer: eink
                                k: editStage.k
                                onWantKeys: win.takeKeys()
                                transform: Scale {
                                    origin.x: emark.width / 2
                                    origin.y: emark.height / 2
                                    xScale: win.flipH ? -1 : 1
                                    yScale: win.flipV ? -1 : 1
                                }
                            }
                            // the retouch brushes: over the picture, in the same turned and mirrored space
                            PhotoEditRetouch {
                                id: eret
                                anchors.fill: parent
                                visible: win.ed.page === "retouch" && !win.peek
                                enabled: visible
                                ed: win.ed
                                k: editStage.k
                                picW: win.imgW
                                picH: win.imgH
                                onWantKeys: win.takeKeys()
                                transform: Scale {
                                    origin.x: eret.width / 2
                                    origin.y: eret.height / 2
                                    xScale: win.flipH ? -1 : 1
                                    yScale: win.flipV ? -1 : 1
                                }
                            }
                        }
                    }
                    // the vignette, over the crop (as the saved file has it)
                    ShaderEffect {
                        visible: win.ed.vig > 0 && !win.peek
                        x: eframe.x + win.ed.cropX * eframe.width
                        y: eframe.y + win.ed.cropY * eframe.height
                        width: win.ed.cropW * eframe.width
                        height: win.ed.cropH * eframe.height
                        property real amount: win.ed.vig
                        fragmentShader: Qt.resolvedUrl("shaders/photos_vignette.frag.qsb")
                    }
                    // "Original" while \ is held
                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.85); SwaPool {}
                        visible: win.peek
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Theme.s3
                        width: peekT.implicitWidth + 2 * Theme.s4; height: peekT.implicitHeight + Theme.s2 * 2
                        radius: height / 2
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.85)
                        z: 5
                        Text { id: peekT; anchors.centerIn: parent; text: qsTr("Original"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                    }
                    // off the crop page a crop still shows what will be left out, but takes no pointer
                    Repeater {
                        model: win.ed.page !== "crop" && win.ed.cropped ? 4 : 0
                        delegate: Rectangle {
                            required property int index
                            readonly property real cl: eframe.x + win.ed.cropX * eframe.width
                            readonly property real ct: eframe.y + win.ed.cropY * eframe.height
                            readonly property real cw: win.ed.cropW * eframe.width
                            readonly property real ch: win.ed.cropH * eframe.height
                            x: index === 1 ? cl + cw : (index >= 2 ? cl : eframe.x)
                            y: index === 3 ? ct + ch : eframe.y
                            width: index === 0 ? cl - eframe.x : (index === 1 ? eframe.x + eframe.width - cl - cw : cw)
                            height: index < 2 ? eframe.height : (index === 2 ? ct - eframe.y : eframe.y + eframe.height - ct - ch)
                            color: Theme.soften(Theme.swaVoid, 0.62)
                        }
                    }
                    // four corners for a photographed page: placed on the flat picture, over the frame
                    PhotoEditQuad {
                        visible: win.ed.page === "crop" && win.ed.quadEdit
                        x: eframe.x
                        y: eframe.y
                        width: eframe.width
                        height: eframe.height
                        ed: win.ed
                    }
                    ViewerCrop {
                        visible: win.ed.page === "crop" && !win.ed.quadEdit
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
                        Accessible.role: Accessible.Slider
                        Accessible.name: qsTr("Compare swipe divider")
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Theme.hair * 2
                            height: parent.height
                            color: Theme.soften(Theme.swaTextValue, 0.85)
                        }
                        Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.8); SwaPool {}
                            anchors.centerIn: parent
                            width: 22; height: 44; radius: 11
                            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.8)
                            border.width: Theme.hair
                            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaTextValue, 0.85)
                            Text {
                                anchors.centerIn: parent
                                text: "‹›"
                                color: Theme.swaTextValue
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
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
                    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.78); SwaPool {}
                        visible: !overlay.diff && win.currentName.length > 0
                        x: Theme.s4; y: Theme.s4
                        width: Math.min(overlay.cut - 2 * Theme.s4, aRow.implicitWidth + 2 * Theme.s4)
                        height: aRow.implicitHeight + 2 * Theme.s2
                        radius: Theme.r1
                        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.78)
                        clip: true
                        Row {
                            id: aRow
                            anchors.centerIn: parent
                            spacing: Theme.s3
                            Text { text: "A"; color: Theme.swaAccInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                            Text { textFormat: Text.PlainText; text: win.currentName; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                        }
                    }
                }

                // converting / cannot-open states
                SetEmpty {
                    visible: win.current.length > 0 && (win.converting || win.loadError.length > 0)
                    anchors.centerIn: parent
                    width: Math.min(440, parent.width - 48)
                    icon: "img"
                    picture: "img"
                    error: win.loadError.length > 0
                    title: win.loadError.length ? qsTr("Cannot show this picture") : qsTr("Converting…")
                    text: win.loadError.length ? win.loadError
                          : qsTr("%1 needs a quick conversion before it can be shown.").arg(win.currentName)
                    SetButton { visible: win.loadError.length > 0; text: qsTr("Try again"); icon: "refresh"; onClicked: win.newPicture() }
                    SetButton { visible: win.loadError.length > 0; text: qsTr("Show in Files"); icon: "folder"; onClicked: Quickshell.execDetached(win.actCmd("open-folder", win.current)) }
                }
                // short message (copied, moved to the Trash …) — also in full screen
                PhotosNotice {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: (stripCap.visible ? stripCap.height + Theme.s4 : 0) + (videoLate.visible ? 60 : 0) + Theme.s5
                    text: win.notice
                    canUndo: !!win.noticeRun
                    onUndo: win.runNoticeUndo()
                    onHeld: if (win.noticeRun) noticeTimer.restart()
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
                    title: win.files.length === 0 && win.status.indexOf("No more") === 0 ? qsTr("No more pictures") : qsTr("Nothing open")
                    text: qsTr("Left and Right step through, a click or Enter enlarges, + and − zoom, E edits, C compares, Space plays a slideshow, ? shows every key.")
                    SetButton { text: qsTr("Library"); primary: true; icon: "grid"; onClicked: win.backToLibrary() }
                    SetButton { text: qsTr("Open a file"); icon: "folder"; onClicked: win.pick() }
                }
                // the A label in the plain views that have a second pane
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.78); SwaPool {}
                    visible: win.comparing && win.cmpMode === "split" && win.currentName.length > 0
                    x: Theme.s4; y: 52 + Theme.s6
                    width: Math.min(stage.width - 2 * Theme.s4, aRow2.implicitWidth + 2 * Theme.s4)
                    height: aRow2.implicitHeight + 2 * Theme.s2
                    radius: Theme.r1
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.78)
                    clip: true
                    Row {
                        id: aRow2
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        Text { text: "A"; color: Theme.swaAccInk; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                        Text { textFormat: Text.PlainText; text: win.currentName + (win.imgW ? "  ·  " + win.imgW + "×" + win.imgH : ""); width: Math.min(implicitWidth, stage.width - 100); elide: Text.ElideMiddle; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                    }
                }

                // ── a clip ──
                Late { id: videoLate; want: win.isVideo; visible: win.isVideo && win.mode === "view"; anchors.fill: parent; sourceComponent: PhotosVideo {
                    anchors.fill: parent
                    source: win.isVideo ? win.current : ""
                    lib: plib
                    active: win.isVideo && win.open && !win.libraryOn && !show.running
                    chrome: win.chromeShown
                    footRoom: stripCap.visible ? stripCap.height + Theme.s4 : 0
                    onDoubleTapped: win.goFullscreen(!win.fullscreen)
                } }

                // the controls float over A AND B (a compare's split): one layer the width of both panes
                Item {
                    id: chromeArea
                    z: 20
                    width: stage.width + (paneB.visible ? paneB.width + viewRow.spacing : 0)
                    height: stage.height
                    // ═════════ the floating controls (they fade when the pointer rests on the picture) ═════════
                    // the title: back to the library (or out of an edit / compare), when and where
                    PhotosGlass {
                        id: titleCap
                        objectName: "viewerTitle"
                        z: 20
                        x: Theme.s4; y: Theme.s4
                        height: 52
                        // never under the verbs: the room left of them (the sub-line elides in the middle). With little room it is the
                        // key alone, and with none it steps aside: Esc and the first row of the ⋯ menu go back too (T-0218)
                        readonly property real room: chromeArea.width - (verbCap.visible ? verbCap.width + Theme.s4 : 0) - 2 * Theme.s4
                        readonly property string back: win.editing ? qsTr("Cancel") : (win.comparing ? qsTr("Done") : qsTr("Library"))
                        TextMetrics { id: backM; text: titleCap.back; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold }
                        width: Math.max(0, Math.min(stage.width * 0.52, titleRow.implicitWidth + Theme.s2 + Theme.s5, titleCap.room))
                        opacity: win.chromeShown || titleHov.hovered ? 1 : 0
                        visible: opacity > 0.01 && (win.current.length > 0 || win.files.length > 0) && titleCap.room >= 44
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: titleHov }
                        RowLayout {
                            id: titleRow
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, titleCap.width - Theme.s2 - Theme.s5)
                            spacing: Theme.s3
                            PhotosBtn {
                                icon: "chevl"
                                mark: titleCap.room >= Math.ceil(backM.advanceWidth) + 58 ? titleCap.back : ""       // its sign, its word and the space round them
                                tip: win.editing || win.comparing ? qsTr("Back to the picture (Esc)") : qsTr("Back to the library (Esc)")
                                onTapped: (win.editing || win.comparing) ? win.setMode("view") : win.backToLibrary()
                            }
                            ColumnLayout {
                                // hidden when too narrow for more than a few letters (T-0218), and in a tight
                                // bar while editing, where the window's own title already names the picture
                                visible: Math.min(stage.width * 0.52, titleCap.room) >= 200 && !(win.editing && win.tightBar)
                                spacing: 0
                                Layout.fillWidth: true
                                Layout.maximumWidth: 420
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: win.titleLine
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody + 1
                                    font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideMiddle
                                    text: win.subLine
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                    renderType: Theme.textCrisp
                                }
                            }
                        }
                    }
                    // the verbs
                    PhotosGlass {
                        id: verbCap
                        objectName: "viewerVerbs"
                        z: 20
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.s4
                        height: 52
                        // A stage too narrow for all of them (a small window with a panel open) used to cut the first ones off (T-0218).
                        // 1: Slideshow, Copy and Print step aside, the ⋯ menu has them; 2: Compare and Share go there too, and the keys
                        // that have a sign and a word keep one of the two. A clip has fewer keys: its Copy and Share stay. Compare
                        // keeps one of its two arrows, which goes round all the pictures.
                        readonly property int aside: chromeArea.width >= 620 ? 0 : chromeArea.width >= 505 ? 1 : 2
                        width: verbRow.implicitWidth + 2 * Theme.s3
                        opacity: win.chromeShown || verbHov.hovered ? 1 : 0
                        visible: opacity > 0.01 && win.current.length > 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: verbHov }
                        RowLayout {
                            id: verbRow
                            anchors.centerIn: parent
                            spacing: 2
                            // ── VIEW ──
                            PhotosBtn { visible: win.mode === "view" && !!win.pinfo.indexed; icon: "heart"; warm: true; on: win.curFav
                                        tip: win.curFav ? qsTr("Remove from Favourites (.)") : qsTr("Add to Favourites (.)"); onTapped: win.toggleFav() }
                            PhotosBtn { visible: win.mode !== "edit"; icon: "info"; on: win.infoOn; tip: qsTr("Info (I)"); onTapped: { win.infoOn = !win.infoOn; win.persist(); } }
                            PhotosBtn { visible: win.mode === "view" && !win.isVideo && win.loadError.length === 0; icon: "rot-l"; tip: qsTr("Turn left (L)"); onTapped: win.rotate(270) }
                            PhotosBtn { visible: win.mode === "view" && !win.isVideo && win.loadError.length === 0; icon: "rot-r"; tip: qsTr("Turn right (R)"); onTapped: win.rotate(90) }
                            PhotosBtn { visible: win.mode === "view" && !win.isVideo && win.loadError.length === 0; icon: "pen"; mark: verbCap.aside < 2 ? qsTr("Edit") : ""; tip: qsTr("Edit (E)"); onTapped: win.setMode("edit") }
                            PhotosBtn { visible: win.mode === "view" && !win.isVideo && win.loadError.length === 0 && win.files.length > 1 && verbCap.aside < 2; icon: "compare"; tip: qsTr("Compare (C)"); onTapped: win.setMode("compare") }
                            PhotosBtn { visible: win.mode === "view" && win.files.length > 1 && verbCap.aside < 1; icon: "play"; tip: qsTr("Slideshow (Space)"); onTapped: win.startShow(win.files, win.index) }
                            PhotosBtn { id: shareBtn; visible: win.mode === "view" && (verbCap.aside < 2 || win.isVideo); icon: "share"; tip: qsTr("Share")
                                        onTapped: { plib.loadPhones(); library.menuUnder(shareBtn, library.shareEntries([win.current]), qsTr("Share")); } }
                            PhotosBtn { visible: win.mode === "view" && (verbCap.aside < 1 || win.isVideo); icon: "copy"; tip: qsTr("Copy (Ctrl+C)"); onTapped: win.isVideo ? plib.share([win.current]) : win.copyCurrent() }
                            PhotosBtn { visible: win.mode === "view" && !win.isVideo && win.loadError.length === 0 && verbCap.aside < 1; icon: "printer"; tip: qsTr("Print (Ctrl+P)"); onTapped: win.printCurrent() }
                            PhotosBtn { visible: win.mode === "view"; icon: "trash"; tip: qsTr("Move to Recently Deleted (Del)"); onTapped: win.askDelete() }
                            // ── EDIT ──
                            PhotosBtn {
                                visible: win.editing
                                icon: "eye"
                                on: win.peek
                                tip: qsTr("Hold to see the original (\\)")
                                onPressedChanged2: function (down) { win.peek = down; }
                            }
                            PhotosBtn { visible: win.editing; enabled: win.canUndo; icon: "undo"; tip: qsTr("Undo (Ctrl+Z)"); onTapped: win.undoEdit() }
                            PhotosBtn { visible: win.editing; enabled: win.canRedo; icon: "redo"; tip: qsTr("Redo (Ctrl+Shift+Z)"); onTapped: win.redoEdit() }
                            PhotosBtn { visible: win.editing && win.editDirty; icon: "undo"; mark: win.tightBar ? "" : qsTr("Revert"); tip: win.tightBar ? qsTr("Revert: back to the original; Undo brings it back") : qsTr("Back to the original; Undo brings it back"); onTapped: win.resetEdit() }
                            PhotosBtn { visible: win.editing; icon: win.tightBar ? "more" : ""; mark: win.tightBar ? "" : qsTr("Save as…"); tip: win.tightBar ? qsTr("Save as…: name, format, size (Ctrl+Shift+S)") : qsTr("Name, format, size (Ctrl+Shift+S)"); onTapped: win.askSaveAs() }
                            PhotosBtn {
                                visible: win.editing
                                primary: win.editDirty && !win.editBusy
                                icon: "save"
                                mark: verbCap.aside < 2 ? (win.editBusy ? qsTr("Saving…") : qsTr("Save a copy")) : ""
                                tip: qsTr("A new picture beside the original (Ctrl+S)")
                                onTapped: if (win.editDirty && !win.editBusy) win.saveEdit("copy", "")
                            }
                            // ── COMPARE ──
                            PhotosBtn { visible: win.comparing; mark: qsTr("Split"); on: win.cmpMode === "split"; onTapped: win.cmpMode = "split" }
                            PhotosBtn { visible: win.comparing; mark: qsTr("Swipe"); on: win.cmpMode === "swipe"; onTapped: win.cmpMode = "swipe" }
                            PhotosBtn { visible: win.comparing; mark: qsTr("Difference"); on: win.cmpMode === "diff"; tip: qsTr("D cycles the three"); onTapped: win.cmpMode = "diff" }
                            PhotosBtn { visible: win.comparing; icon: "swap"; tip: qsTr("Swap A and B (X)"); onTapped: win.swapAB() }
                            PhotosBtn { visible: win.comparing; mark: qsTr("Link"); on: win.cmpSync; tip: qsTr("Zoom and pan together"); onTapped: win.cmpSync = !win.cmpSync }
                            PhotosBtn { visible: win.comparing && verbCap.aside < 2; icon: "chevl"; tip: qsTr("Another B ([)"); onTapped: win.stepB(-1) }
                            PhotosBtn { visible: win.comparing; icon: "chev"; tip: qsTr("Another B (])"); onTapped: win.stepB(1) }
                            AppDiv { visible: win.mode === "view" }
                            PhotosBtn { id: moreCapBtn; visible: win.mode === "view"; icon: "more"; tip: qsTr("More"); onTapped: win.openMore(moreCapBtn) }
                            PhotosBtn { visible: win.mode === "view"; icon: "screen"; on: win.fullscreen; tip: qsTr("Full screen (F)"); onTapped: win.goFullscreen(!win.fullscreen) }
                        }
                    }
                    // previous / next, at the edges
                    PhotosGlass {
                        id: prevCap
                        objectName: "viewerPrev"
                        z: 19
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48; height: 48
                        opacity: (win.chromeShown || prevHov.hovered) && win.mode === "view" && win.files.length > 1 ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: prevHov }
                        PhotosBtn { anchors.centerIn: parent; icon: "chevl"; size: 44; tip: qsTr("Previous (←)"); onTapped: win.step(-1) }
                    }
                    PhotosGlass {
                        id: nextCap
                        objectName: "viewerNext"
                        z: 19
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s4
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48; height: 48
                        opacity: (win.chromeShown || nextHov.hovered) && win.mode === "view" && win.files.length > 1 ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: nextHov }
                        PhotosBtn { anchors.centerIn: parent; icon: "chev"; size: 44; tip: qsTr("Next (→)"); onTapped: win.step(1) }
                    }
                    // the filmstrip
                    PhotosGlass {
                        id: stripCap
                        objectName: "viewerStrip"
                        z: 20
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: Theme.s4
                        height: 72
                        width: Math.min(chromeArea.width - 2 * Theme.s4 - (zoomCap.visible ? 2 * (zoomCap.width + Theme.s3) : 0),
                                        win.files.length * 58 + 2 * Theme.s3)
                        radius: Theme.r3 + 4
                        opacity: (win.chromeShown || stripHov.hovered) ? 1 : 0
                        visible: opacity > 0.01 && win.stripOn && !win.editing && win.files.length > 1 && stripCap.width >= 2 * 58 + 2 * Theme.s3     // from two pictures up
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: stripHov }
                        ListView {
                            id: strip
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            clip: true
                            orientation: ListView.Horizontal
                            spacing: 6
                            model: win.files
                            cacheBuffer: 600
                            boundsBehavior: Flickable.StopAtBounds
                            highlightRangeMode: ListView.ApplyRange
                            preferredHighlightBegin: width / 2 - 26
                            preferredHighlightEnd: width / 2 + 26
                            currentIndex: win.index
                            Component.onCompleted: Qt.callLater(function () { strip.positionViewAtIndex(win.index, ListView.Center); })
                            onCountChanged: Qt.callLater(function () { strip.positionViewAtIndex(win.index, ListView.Center); })
                            Connections { target: win; function onIndexChanged() { strip.positionViewAtIndex(win.index, ListView.Center); } }
                            delegate: Item {
                                id: stripItem
                                required property var modelData
                                required property int index
                                width: 52; height: 52
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                readonly property bool current: index === win.index
                                readonly property bool isB: win.comparing && String(modelData) === win.cmpPath
                                readonly property bool picked: win.picks.indexOf(String(modelData)) >= 0
                                readonly property string thumb: plib.thumbs[String(modelData)] || ""
                                Component.onCompleted: if (!stripItem.thumb.length) plib.need(String(stripItem.modelData))
                                PhotosTile {
                                    anchors.fill: parent
                                    src: stripItem.thumb
                                    radius: Theme.r1 + 2
                                    video: win.videoPath(stripItem.modelData)
                                    showMarks: false
                                    hovered: stripTileHov.hovered && !stripItem.current
                                }
                                SetGlyph { mx: Theme.mx
                                    visible: win.videoPath(stripItem.modelData)
                                    anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 3
                                    name: "play"; size: 12; color: Theme.swaTextValue
                                }
                                SmoothRect {
                                    anchors.fill: parent
                                    anchors.margins: -2
                                    visible: stripItem.current || stripItem.isB
                                    radius: Theme.r1 + 4
                                    color: "transparent"
                                    border.width: 2
                                    border.color: Theme.mxBleed ? Theme.swaRing(Theme.swaAccInk) : Theme.swaAccInk
                                }
                                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.85); SwaPool {}
                                    visible: win.comparing && (stripItem.current || stripItem.isB)
                                    x: 3; y: 3
                                    width: 16; height: 16; radius: 8
                                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.85)
                                    border.width: Theme.hair
                                    border.color: Theme.mxBleed ? "transparent" : Theme.swaAccInk
                                    Text {
                                        anchors.centerIn: parent
                                        text: stripItem.current ? "A" : "B"
                                        color: Theme.swaAccInk
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tMicro + 1
                                        font.weight: Font.DemiBold
                                        renderType: Theme.textCrisp
                                    }
                                }
                                Rectangle {
                                    visible: stripItem.picked
                                    x: parent.width - 19; y: 3
                                    width: 16; height: 16; radius: 8
                                    color: Theme.swaAccInk
                                    SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "check"; size: 12; color: Theme.swaVoid }
                                }
                                HoverHandler { id: stripTileHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler {
                                    acceptedButtons: Qt.LeftButton
                                    acceptedModifiers: Qt.NoModifier
                                    onTapped: { win.go(stripItem.index); win.takeKeys(); }
                                }
                                // Ctrl+click ticks a picture (batch verbs appear above); Shift+click makes it B in a compare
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
                                        win.openFileContext(stripItem, stripItem.modelData, eventPoint.position, win.baseName(stripItem.modelData));
                                    }
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                onWheel: function (w) {
                                    var d = w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x;
                                    strip.contentX = Math.max(0, Math.min(Math.max(0, strip.contentWidth - strip.width), strip.contentX - d));
                                }
                            }
                        }
                    }
                    // zoom. The capsule holds the zoom alone, as it always did: the filmstrip takes the room the zoom leaves
                    // on BOTH sides of it, so anything added here would cost the strip two pictures for every 58 px.
                    PhotosGlass {
                        id: zoomCap
                        objectName: "viewerZoom"
                        z: 20
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.s4
                        height: 44
                        width: zoomRow.implicitWidth + 2 * Theme.s2
                        opacity: (win.chromeShown || zoomHov.hovered) ? 1 : 0
                        visible: opacity > 0.01 && win.mode !== "edit" && !win.isVideo && win.current.length > 0 && win.loadError.length === 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: zoomHov }
                        Row {
                            id: zoomRow
                            anchors.centerIn: parent
                            spacing: 0
                            PhotosBtn { icon: "minus"; size: 34; tip: qsTr("Zoom out (−)"); onTapped: win.zoomStep(-1) }
                            PhotosBtn { id: zoomPct; mark: Math.round(win.curScale * 100) + "%"; size: 34; on: win.zoom !== "fit"; tip: qsTr("Zoom presets"); onTapped: win.openZoom(zoomPct) }
                            PhotosBtn { icon: "plus"; size: 34; tip: qsTr("Zoom in (+)"); onTapped: win.zoomStep(1) }
                            PhotosBtn { icon: "zoom"; size: 34; on: win.zoom === "fit"; tip: win.zoom === "fit" ? qsTr("Actual size (1)") : qsTr("Whole picture (0)"); onTapped: win.toggleFit() }
                        }
                    }
                    // THE MEASURE (the HUD's other half). The picture's size in pixels stands in the corner across from the
                    // zoom, in the room the filmstrip already leaves free on its left (the strip is centred and keeps the
                    // zoom's width clear on both sides). It is the door of the drawer above it; megapixels, shape and
                    // format ride its tip. Where a strip would touch it, it is not shown: the strip comes first.
                    PhotosGlass {
                        id: measureCap
                        objectName: "viewerMeasure"
                        z: 20
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.s4
                        height: 44
                        width: measureRow.implicitWidth + 2 * Theme.s2
                        readonly property bool clear: !stripCap.visible || measureCap.x + measureCap.width + Theme.s3 <= stripCap.x
                        readonly property bool wanted: win.dimsText.length > 0 && measureCap.clear && win.mode !== "edit" && !win.isVideo
                                                       && win.current.length > 0 && win.loadError.length === 0
                        opacity: (win.chromeShown || measureHov.hovered || exifHov.hovered) ? 1 : 0
                        visible: opacity > 0.01 && measureCap.wanted
                        Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                        HoverHandler { id: measureHov }
                        Row {
                            id: measureRow
                            anchors.centerIn: parent
                            spacing: 0
                            PhotosBtn {
                                id: dimsBtn
                                mark: win.dimsText
                                size: 34
                                on: win.exifOpen
                                tip: win.exifOpen ? "" : win.factsLine
                                onTapped: { win.exifOpen = !win.exifOpen; win.takeKeys(); }
                            }
                        }
                    }
                    // THE DRAWER of how the picture was taken. It rises over the measure (a short lift, never a jump), stays
                    // while the pointer is on it, and goes dark with it when the pointer rests on the picture.
                    // It never lies over another capsule: beside a filmstrip it stands on the strip's upper line, not on the
                    // measure's; in a stage so short that it would meet the previous-picture key it stands beside that key;
                    // and where it has no clear place at all it stays shut.
                    // Two short rows at most, on purpose: these words stand on a photograph, so
                    // they need the capsule's dark body behind them, and the kit draws that
                    // body only for a CONTROL. A plate 64 px tall or more is a card there
                    // (SwaPool `big`) and is not drawn at rest.
                    PhotosGlass {
                        id: exifDrawer
                        objectName: "viewerExif"
                        z: 20
                        readonly property int rowH: 18
                        readonly property var rows: {
                            var top = [], foot = [], l = win.exifLines, out = [];
                            for (var i = 0; i < l.length; i++) (l[i].row === 0 ? top : foot).push(l[i]);
                            if (top.length) out.push(top);
                            if (foot.length) out.push(foot);
                            return out;
                        }
                        // the line it stands on: the filmstrip's upper line while there is a strip, else the measure's
                        readonly property real floorY: stripCap.visible ? Math.min(stripCap.y, measureCap.y) : measureCap.y
                        readonly property real restY: exifDrawer.floorY - Theme.s3 - exifDrawer.height
                        readonly property bool besideKey: prevCap.visible && exifDrawer.restY < prevCap.y + prevCap.height + Theme.s3
                        readonly property real ceilY: Math.max(titleCap.visible ? titleCap.y + titleCap.height : 0, verbCap.visible ? verbCap.y + verbCap.height : 0) + Theme.s3
                        readonly property bool room: exifDrawer.restY >= exifDrawer.ceilY
                        readonly property bool open: win.exifOpen && measureCap.wanted && exifDrawer.rows.length > 0 && exifDrawer.room
                        property real lift: exifDrawer.open ? 1 : 0
                        Behavior on lift { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                        x: exifDrawer.besideKey ? prevCap.x + prevCap.width + Theme.s3 : measureCap.x
                        y: exifDrawer.restY + (1 - exifDrawer.lift) * Theme.s4
                        readonly property real maxW: Math.max(0, chromeArea.width - exifDrawer.x - Theme.s4 - (nextCap.visible && exifDrawer.besideKey ? nextCap.width + Theme.s3 : 0))
                        width: Math.min(exifDrawer.maxW, exifCol.implicitWidth + 2 * Theme.s6)
                        height: Math.min(2, Math.max(1, exifDrawer.rows.length)) * exifDrawer.rowH + (exifDrawer.rows.length > 1 ? Theme.s2 : 0) + 2 * Theme.s4
                        radius: Math.min(Theme.r3, height / 2)
                        opacity: exifDrawer.lift * measureCap.opacity
                        visible: opacity > 0.01 && measureCap.visible
                        HoverHandler { id: exifHov }
                        Column {
                            id: exifCol
                            anchors.left: parent.left
                            anchors.leftMargin: Theme.s6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s2
                            Repeater {
                                model: exifDrawer.rows
                                delegate: Row {
                                    id: exifRow
                                    required property var modelData
                                    height: exifDrawer.rowH
                                    spacing: Theme.s6
                                    Repeater {
                                        model: exifRow.modelData
                                        delegate: Row {
                                            id: exifCell
                                            required property var modelData
                                            height: exifDrawer.rowH
                                            spacing: Theme.s3
                                            Item {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 14; height: 14
                                                LookIcons.Art { id: exifArt; visible: exifArt.drawn; anchors.centerIn: parent; size: 16; bare: true; name: exifCell.modelData.art || "" }
                                                NyxIcon {
                                                    visible: !exifArt.drawn
                                                    name: exifCell.modelData.icon
                                                    size: 14
                                                    color: Theme.swaTextSoft
                                                }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                // what the file says, cut to the room the drawer has: a row never runs out of the drawer
                                                width: Math.min(implicitWidth, 300, Math.max(40, (exifDrawer.maxW - 2 * Theme.s6 + Theme.s6) / exifRow.modelData.length - 14 - Theme.s3 - Theme.s6))
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                                text: exifCell.modelData.text
                                                color: Theme.swaTextValue
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tCaption + 1
                                                renderType: Theme.textCrisp
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // pictures ticked in the filmstrip
                    PhotosGlass {
                        z: 21
                        visible: win.picks.length > 0 && !win.editing
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: stripCap.visible ? stripCap.top : parent.bottom
                        anchors.bottomMargin: Theme.s3
                        height: 48
                        width: picksRow.implicitWidth + 2 * Theme.s4
                        RowLayout {
                            id: picksRow
                            anchors.centerIn: parent
                            spacing: Theme.s2
                            Text {
                                Layout.leftMargin: Theme.s2
                                text: qsTr("%1 ticked").arg(win.picks.length)
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            PhotosBtn {
                                visible: win.picks.length === 2
                                icon: "compare"
                                tip: qsTr("Compare the two")
                                onTapped: {
                                    var p = win.picks.slice();
                                    win.picks = [];
                                    if (p[0] !== win.current) win.go(win.files.indexOf(p[0]));
                                    win.compareWith(p[1] === win.current ? p[0] : p[1]);
                                }
                            }
                            PhotosBtn {
                                id: copiesBtn
                                icon: "layers"
                                mark: qsTr("Copies…")
                                tip: qsTr("Resized, PNG, WebP or black-and-white copies")
                                onTapped: {
                                    var gp = copiesBtn.mapToItem(null, 0, 0);
                                    Menu.openAtPointer(win.batchEntries(), null, qsTr("%1 pictures").arg(win.picks.length), win.x + gp.x, win.y + gp.y);
                                }
                            }
                            PhotosBtn { icon: "play"; tip: qsTr("Slideshow of these"); onTapped: win.startShow(win.picks.slice(), 0) }
                            PhotosBtn { icon: "code"; tip: qsTr("Copy their paths"); onTapped: { Run.cmd(["wl-copy", "--", win.picks.join("\n")], function () { win.say(qsTr("Paths copied")); }, function (why) { win.say(qsTr("Couldn't copy — %1").arg(why)); }); } }
                            PhotosBtn { icon: "trash"; tip: qsTr("Move to Recently Deleted"); onTapped: win.askManyTrash = true }
                            PhotosBtn { icon: "x"; tip: qsTr("Untick (Esc)"); onTapped: win.picks = [] }
                        }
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
                chipY: 52 + Theme.s6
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
                z: 3                  // over the stage's own well, which feathers out past its edge and dimmed the first letters here
                // the Info panel's frame: what is in it starts under its name. A small window has no room to give for it: there the
                // panel keeps the width it always had, and the stage its own (a clip's controls and Compare's keys need it)
                readonly property int wide: win.editing || !Theme.mxBleed || viewRow.width < 860 ? 0 : 2 * (Theme.rPlate + Theme.s4)
                Layout.preferredWidth: win.editing ? 300 : 290 + side.wide
                Layout.maximumWidth: win.editing ? 300 : 290 + side.wide
                Layout.fillHeight: true
                sourceComponent: win.editing ? editPanel : infoPanel
            }
        }

        // ═════════════ the slideshow ═════════════
        PhotosShow {
            id: show
            anchors.fill: parent
            z: 50
            lib: plib
            onSkipped: function (left) { if (!left) win.say(qsTr("None of these pictures can be shown.")); }
            onFinished: function (last) {
                win.goFullscreen(false);
                var i = win.files.indexOf(last);
                if (!win.libraryOn && i >= 0 && i !== win.index) { win.index = i; win.newPicture(); }
                if (win.libraryOn) Qt.callLater(library.focusGrid); else win.takeKeys();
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
            source: win.editSource
            canAuto: win.hist !== null
            turnText: win.turnText
            onRotateLeft: win.rotate(270)
            onRotateRight: win.rotate(90)
            onFlipH: win.mirror("h")
            onFlipV: win.mirror("v")
            onAutoTapped: win.ed.auto(win.hist)
            onWatermark: emark.beginWatermark()
            detail: edetail
            peek: win.peek
            rot: win.rot
            mirrorH: win.flipH
            mirrorV: win.flipV
        }
    }
    Component {
        id: infoPanel
        // T-0218: on the black glass the panel stands in the Board's frame
        Item {
        BoardFrame { id: infoEdge; anchors.fill: parent; title: qsTr("Information"); pool: false }
        ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: infoEdge.on ? infoEdge.lead : 0; anchors.rightMargin: infoEdge.on ? infoEdge.lead : 0
        anchors.topMargin: infoEdge.on ? infoEdge.inset + Theme.s3 : 0
        anchors.bottomMargin: infoEdge.on ? Theme.s2 : 0
        spacing: Theme.s3
        PhotosInfo {
            Layout.fillWidth: true
            lib: plib
            info: win.pinfo
            path: win.current
            fallbackTaken: win.takenText
            onOpenOriginal: function (p) { var i = win.files.indexOf(p); if (i >= 0) win.go(i); else win.openPath(p); }
            onOpenAlbum: function (id, name) { plib.open("album", { album: id, name: name }); win.backToLibrary(); }
            onFavouriteToggled: win.toggleFav()
            onAddToAlbum: function (it) { library.menuUnder(it, library.albumEntries([win.current]), qsTr("Add to album")); }
        }
        ViewerInfo {
            Layout.fillWidth: true
            Layout.fillHeight: true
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
            histFailed: win.histFailed
            histable: !win.isVideo && win.loadError.length === 0
            folder: win.folder
            position: win.index + 1
            count: win.files.length
            onCopyPath: { Quickshell.execDetached(win.actCmd("copy-path", win.current)); win.say(qsTr("Path copied")); }
            onReveal: Quickshell.execDetached(win.actCmd("open-folder", win.current))
        }
        }
        }
    }

    // T-0304: THE CLOSED SHEETS COME IN AFTER THE WINDOW, and the clip player (a media engine and a sound output of its own) with the first clip.
    // The keyboard sheet alone is 1,500 parts, and all of them were made before the first picture could be seen.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 6
        readonly property int rank: 9
        property Loader coming: null                // one at a time: several at once would hold the shell still
        readonly property bool busy: latePace.coming !== null && latePace.coming.status === Loader.Loading
        Component.onCompleted: AppPolicy.fill(latePace)
    }
    component Late: Loader {
        id: late
        property int place: 0                       // 0: only when it is asked for
        property bool want: false
        property bool asked: false                  // looked at once: it stays
        property bool up: false                     // turns true only when the part is there to see it, so a sheet opens as it always did
        readonly property int seedPass: 1           // MbPool: the part stands where this Loader stands
        asynchronous: !late.want && !late.asked     // nobody waits for it: a little per frame; asked for: now
        active: late.asked || (late.place > 0 && latePace.up >= late.place)
        onStatusChanged: if (late.status === Loader.Loading) latePace.coming = late
        onLoaded: late.up = late.want
        onWantChanged: { if (late.want) late.asked = true; late.up = late.want && late.item !== null; }
        Component.onCompleted: if (late.want) late.asked = true
        function now() { late.asked = true; }       // whoever calls this can use the part in the next line
    }
    function printer(): PrintSheet { printLate.now(); return printLate.item as PrintSheet; }
    Late { id: trashLate; place: 1; want: win.askTrash; anchors.fill: parent; z: 1000; sourceComponent: AppSheet {
        shown: trashLate.up
        title: win.isVideo ? qsTr("Move this clip to Recently Deleted?") : qsTr("Move this picture to Recently Deleted?")
        body: qsTr("“%1” goes to the Trash. You can put it back from Recently Deleted.").arg(win.currentName)
        primaryText: qsTr("Move to Trash")
        onPrimary: win.trashCurrent()
        onCancelled: win.askTrash = false
        onClosed: win.takeKeys()
    } }
    Late { id: manyLate; place: 2; want: win.askManyTrash; anchors.fill: parent; z: 1000; sourceComponent: AppSheet {
        shown: manyLate.up
        title: qsTr("Move %1 pictures to the Trash?").arg(win.picks.length)
        body: qsTr("They will be moved to the Trash. You can put them back from there.")
        primaryText: qsTr("Move to Trash")
        onPrimary: { win.askManyTrash = false; win.trashPicks(); }
        onCancelled: win.askManyTrash = false
        onClosed: win.takeKeys()
    } }
    Late { id: discardLate; place: 3; want: win.discardOn; anchors.fill: parent; z: 1000; sourceComponent: AppSheet {
        shown: discardLate.up
        title: qsTr("Discard your changes?")
        body: qsTr("The picture has changes that are not saved. The original file has not been touched.")
        primaryText: qsTr("Discard")
        primaryDanger: true                      // the edits exist nowhere else: Enter alone never drops them (PRP-0359)
        cancelText: qsTr("Keep editing")
        onPrimary: win.discardAndGo()
        onCancelled: win.discardOn = false
        onClosed: win.takeKeys()
    } }
    Late { id: saveLate; place: 4; want: win.saveSheetOn; anchors.fill: parent; z: 1000; sourceComponent: ViewerSaveSheet {
        ed: win.ed
        shown: saveLate.up
        defaultName: win.saveName
        originalExt: win.extOf(win.currentName)
        onSaveCopy: function (name) { win.saveEdit("as", name); }
        onReplaceOriginal: win.saveEdit("replace", "")
        onCancelled: win.saveSheetOn = false
        onClosed: win.takeKeys()
    } }
    Late { id: helpLate; place: 6; want: win.helpOn; anchors.fill: parent; z: 1000; sourceComponent: ViewerHelp {
        shown: helpLate.up
        onCancelled: win.helpOn = false
        onClosed: win.takeKeys()
    } }

    Late { id: printLate; place: 5; anchors.fill: parent; z: 91; sourceComponent: PrintSheet {
        onPrinted: function (m) { win.say(m); win.keysBack(); }
        onCancelled: win.keysBack() } }
}
