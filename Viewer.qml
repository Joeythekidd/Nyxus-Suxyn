pragma ComponentBehavior: Bound
// Nyxus Suxyn — VIEWER. GTK layout (void stage + ice filmstrip), widget
// glass. Magma is Trash only. Picture fills the well. Tape/Media untouched.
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
        win.persist();
        win.goFullscreen(false);
        Bus.viewerOpen = false;
    }
    implicitWidth: 1150
    implicitHeight: 760
    minimumSize: Qt.size(720, 480)

    property var files: []
    property int index: 0
    property string folder: ""
    property bool stripOn: true
    property bool infoOn: false
    property string zoom: "fit"   // "fit" | "actual" | "custom" (custom is session-only)
    property real zoomLevel: 1.0  // used when zoom === "custom"
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 1, 1.5, 2, 3, 4, 6, 8]
    readonly property real fitScale: win.effW > 0 && win.effH > 0
        ? Math.min(1, stage.width / win.effW, stage.height / win.effH) : 1
    readonly property real curScale: win.zoom === "actual" ? 1
        : (win.zoom === "custom" ? win.zoomLevel : win.fitScale)
    property int interval: 4
    property int rot: 0
    property bool playing: false
    property string status: qsTr("Open a picture to begin.")
    property int bytes: 0
    property int imgW: 0
    property int imgH: 0
    property var exif: ({})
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
    function loadThumbs() {
        var want = [];
        for (var i = 0; i < win.files.length && want.length < 120; i++)
            if (!win.isNative(win.files[i])) want.push(String(win.files[i]));
        if (!want.length) return;
        thumbProc.command = ["python3", win.io(), "thumbs"].concat(want);
        thumbProc.running = false;
        thumbProc.running = true;
    }
    function go(i) {
        if (!win.files.length) return;
        var n = Math.max(0, Math.min(i, win.files.length - 1));
        win.index = n;
        win.rot = 0;
        win.refreshInfo();
    }
    function rotate(d) {
        win.rot = (win.rot + d + 360) % 360;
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
    // One place for every key. Returns true when the key was used.
    function onKey(key, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) return false;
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
        case Qt.Key_Return:
        case Qt.Key_Enter:
            // "Enter, click, or scroll to zoom": whole picture <-> actual size
            win.toggleFit(); return true;
        case Qt.Key_F:
        case Qt.Key_F11:
            win.goFullscreen(!win.fullscreen); return true;
        case Qt.Key_Escape:
            if (win.fullscreen) { win.goFullscreen(false); return true; }
            return false;                       // the window closes
        case Qt.Key_R:
            win.rotate(shift ? 270 : 90); return true;
        case Qt.Key_L:
            win.rotate(270); return true;
        case Qt.Key_Space:
            win.playing = !win.playing; return true;
        case Qt.Key_Delete:
            win.askDelete(); return true;
        case Qt.Key_I:
            win.infoOn = !win.infoOn; win.persist(); return true;
        case Qt.Key_C:
            if (ctrl) { win.copyCurrent(); return true; }
            return false;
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
        if (j.rot !== undefined) win.rot = j.rot;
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
        win.persist();
    }
    function openPath(p) {
        if (!p || !p.length) return;
        openProc.command = ["python3", win.io(), "open", p];
        openProc.running = false;
        openProc.running = true;
    }
    function persist() {
        saveProc.command = ["python3", win.io(), "save",
                            win.current || "",
                            win.stripOn ? "1" : "0",
                            win.infoOn ? "1" : "0",
                            win.zoom === "custom" ? "fit" : win.zoom,
                            String(win.interval),
                            String(win.rot)];
        saveProc.running = false;
        saveProc.running = true;
    }
    function step(d) {
        if (!win.files.length) return;
        win.index = (win.index + d + win.files.length) % win.files.length;
        win.rot = 0;
        win.refreshInfo();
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
    function wallCurrent() {
        if (!win.current.length) return;
        wallProc.command = ["python3", win.io(), "wallpaper", win.current];
        wallProc.running = false;
        wallProc.running = true;
    }
    function cycleRate() {
        var ladder = [2, 4, 8, 15, 30];
        var i = ladder.indexOf(win.interval);
        win.interval = ladder[(i + 1) % ladder.length];
        if (win.playing) { slideTimer.stop(); slideTimer.start(); }
        win.persist();
    }

    onOpenChanged: {
        if (open) Qt.callLater(win.takeKeys);
        if (open && win.files.length === 0) {
            lastProc.running = false;
            lastProc.running = true;
        }
    }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)
    onCurrentChanged: win.showCurrent()
    onFilesChanged: {
        win.thumbs = ({});
    }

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
                                    askTrash: win.askTrash, notice: win.notice });
        }
        function key(name: string): string {
            var map = { "Enter": Qt.Key_Return, "Left": Qt.Key_Left, "Right": Qt.Key_Right, "Escape": Qt.Key_Escape,
                        "0": Qt.Key_0, "F": Qt.Key_F, "Plus": Qt.Key_Plus, "Minus": Qt.Key_Minus, "Home": Qt.Key_Home, "End": Qt.Key_End };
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
    }

    Timer {
        id: slideTimer
        interval: Math.max(2, win.interval) * 1000
        repeat: true
        running: win.playing && win.files.length > 1
        onTriggered: win.step(1)
    }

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
                    if (pic.status !== Image.Ready) {
                        if (j.width) win.imgW = j.width;
                        if (j.height) win.imgH = j.height;
                    }
                    if (j.rot !== undefined && j.rot > 0 && win.rot === 0) win.rot = j.rot;
                    win.exif = j.exif || {};
                } catch (e) { }
            }
        }
    }
    Process { id: saveProc; running: false; command: ["python3", win.io(), "last"]; onExited: function (code) { if (code !== 0) console.warn("[Viewer] save exited code " + code); } }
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
    // exif, rot, curScale), so none of it is a placeholder. The hero card had
    // room for four; this says eleven and wraps.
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
    readonly property string currentExt: {
        var n = win.currentName, i = n.lastIndexOf(".");
        return i > 0 ? n.substring(i + 1).toUpperCase() : "";
    }
    readonly property string megapixels: (win.imgW && win.imgH)
        ? ((win.imgW * win.imgH) / 1000000).toFixed(1) : ""
    readonly property string aspect: {
        if (!win.imgW || !win.imgH) return "";
        function g(a, b) { return b ? g(b, a % b) : a; }
        var d = g(win.imgW, win.imgH);
        return d > 0 ? (win.imgW / d) + ":" + (win.imgH / d) : "";
    }
    readonly property var viewerStats: [
        { label: qsTr("Picture"), value: win.files.length ? ((win.index + 1) + " / " + win.files.length) : "" },
        { label: qsTr("Size"), value: (win.imgW && win.imgH) ? (win.imgW + "×" + win.imgH) : "", unit: qsTr("px") },
        { label: qsTr("Pixels"), value: win.megapixels, unit: qsTr("MP") },
        { label: qsTr("Aspect"), value: win.aspect },
        { label: qsTr("File"), value: win._fmtBytes(win.bytes), unit: win._bytesUnit(win.bytes) },
        { label: qsTr("Format"), value: win.currentExt },
        { label: qsTr("Zoom"), value: win.current.length ? String(Math.round(win.curScale * 100)) : "",
          unit: "%", lit: win.zoom !== "fit" },
        { label: qsTr("Rotation"), value: win.current.length ? String(win.rot) : "", unit: "°",
          lit: win.rot !== 0 },
        // EXIF writes a date as "2026:11:21 17:42:08"; the colons in the DATE
        // half are an EXIF convention, not a format anyone reads, so the stat
        // says it the way the rest of the system says a date
        { label: qsTr("Taken"),
          value: String(win.exif.DateTimeOriginal || win.exif.DateTime || "").substring(0, 10).replace(/:/g, "-") },
        { label: qsTr("Camera"), value: String(win.exif.Model || "") },
        { label: qsTr("Every"), value: win.playing ? String(win.interval) : "", unit: qsTr("s"), lit: win.playing }
    ]

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: win.fullscreen ? 0 : Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        // ── APP KIT · the summary ────────────────────────────────────────
        // Was: an AppInst hero card whose four read-outs were four em dashes
        // on every launch, inside a 120 px frame, because nothing is open yet.
        // Now: the shell's row says what the app HAS ("No picture open · the
        // folder is empty"), and the stat strip draws only the figures that
        // exist — so an empty Viewer shows an empty strip instead of a frame
        // full of dashes, and a loaded one shows eleven.
        AppInst {
            visible: !win.fullscreen
            Layout.fillWidth: true
            icon: "img"
            label: qsTr("Picture")
            headline: win.currentName.length ? win.currentName : qsTr("No picture open")
            // the caption is ONE short line, as every shell row's is: the
            // folder's NAME, not the whole path (the status line at the foot
            // already carries the path in full)
            subtitle: win.current.length
                      ? (win.folder.length ? win.folder.split("/").filter(function (p) { return p !== ""; }).pop() || "/" : "")
                      : qsTr("Open a picture, or drop one on the window")
            status: win.playing ? qsTr("Slideshow")
                  : (win.current.length ? qsTr("%1 of %2").arg(win.index + 1).arg(win.files.length)
                                        : qsTr("Empty"))
            level: win.current.length ? 0 : -1
            stats: win.viewerStats
        }

        // ── APP KIT · the toolbar ────────────────────────────────────────
        // Was: SEVENTEEN identical 24 px pills in one Flow, in no order and
        // with no grouping — step, zoom, rotate, slideshow, two panel toggles,
        // open, full screen, copy, wallpaper and TRASH, all drawn the same.
        // Now: one AppBar row card; five groups divided by hairlines (step ·
        // zoom · picture · panels · file), the zoom MODE as the shell's
        // segmented control rather than two look-alike buttons, and the
        // destructive action alone on the right, where the shell puts it.
        AppBar {
            visible: !win.fullscreen
            Layout.fillWidth: true

            Ghost { icon: "prev"; onTapped: win.step(-1) }
            Ghost { icon: "next"; onTapped: win.step(1) }
            AppDiv {}
            Ghost { icon: "minus"; onTapped: win.zoomStep(-1) }
            AppSeg {
                options: [{ value: "fit", label: qsTr("Fit") },
                          { value: "actual", label: qsTr("1:1") }]
                value: win.zoom
                onSelected: function (v) {
                    if (v === "fit") { win.zoom = "fit"; picFlick.contentX = 0; picFlick.contentY = 0; }
                    else win.zoomTo(1, picFlick.width / 2, picFlick.height / 2);
                }
            }
            Ghost { icon: "plus"; onTapped: win.zoomStep(1) }
            AppDiv {}
            Ghost { icon: "refresh"; mark: qsTr("Rotate"); onTapped: win.rotate(90) }
            Ghost { icon: "play"; mark: qsTr("Slideshow"); on: win.playing; onTapped: win.playing = !win.playing }
            Ghost { mark: win.interval + qsTr("s"); onTapped: win.cycleRate() }

            trailing: [
                Ghost { mark: qsTr("Info"); on: win.infoOn; onTapped: { win.infoOn = !win.infoOn; win.persist(); } },
                Ghost { mark: qsTr("Strip"); on: win.stripOn; onTapped: { win.stripOn = !win.stripOn; win.persist(); } },
                Ghost { mark: qsTr("Full screen"); on: win.fullscreen; onTapped: win.goFullscreen(!win.fullscreen) },
                AppDiv {},
                Ghost { icon: "folder"; mark: qsTr("Open"); onTapped: win.pick() },
                Ghost { mark: qsTr("Copy"); onTapped: win.copyCurrent() },
                Ghost { icon: "img"; mark: qsTr("Wallpaper"); onTapped: win.wallCurrent() },
                // NOT `danger: true`: SetButton's danger flag arms on the
                // first press, and askDelete() already opens the Trash sheet,
                // so arming here would ask twice for one delete. §9c5's rule
                // is one confirm per irreversible act, not two.
                Ghost { icon: "trash"; mark: qsTr("Trash"); onTapped: win.askDelete() }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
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
                    border.width: 1
                    border.color: Theme.soften(Theme.text, Theme.aWash)
                }
                Flickable {
                    id: picFlick
                    visible: win.current.length > 0 && win.loadError.length === 0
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
                        Image {
                            id: pic
                            anchors.centerIn: parent
                            source: win.shown
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                            autoTransform: true
                            rotation: win.rot
                            width: pic.implicitWidth > 0 ? pic.implicitWidth * win.curScale : stage.width
                            height: pic.implicitHeight > 0 ? pic.implicitHeight * win.curScale : stage.height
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
                // wheel = zoom at the cursor (above the Flickable so it never scrolls);
                // the mouse's back / forward buttons step through the folder
                MouseArea {
                    anchors.fill: parent
                    visible: win.current.length > 0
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
                    acceptedButtons: Qt.LeftButton
                    onTapped: function (eventPoint) {
                        win.takeKeys();
                        if (!win.current.length || win.converting || win.loadError.length > 0) return;
                        clickZoom.px = eventPoint.position.x; clickZoom.py = eventPoint.position.y;
                        clickZoom.restart();
                    }
                    onDoubleTapped: {
                        clickZoom.stop();
                        if (win.current.length) win.goFullscreen(!win.fullscreen);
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
                    enabled: win.current.length > 0 && !picFlick.interactive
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
                    text: qsTr("The photograph fills the well and the rest of the folder rides the filmstrip. Left and Right arrows step through, + and − zoom, F is full screen.")
                    SetButton { text: qsTr("Open"); primary: true; icon: "folder"; onClicked: win.pick() }
                }
            }

            Item {
                visible: win.infoOn && win.current.length > 0
                Layout.preferredWidth: 240
                Layout.maximumWidth: 240
                Layout.fillHeight: true
                Column {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    spacing: Theme.s3
                    AppCap { width: parent.width; label: qsTr("Info") }
                    Text {
                        renderType: Theme.textCrisp
                        width: parent.width
                        text: win.currentName
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        wrapMode: Text.WrapAnywhere
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.imgW && win.imgH ? (win.imgW + " × " + win.imgH) : "—"
                        color: Theme.textMuted
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: win.bytes ? (Math.round(win.bytes / 1024) + " KiB") : "—"
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!(win.exif.Make || win.exif.Model)
                        width: parent.width
                        text: [win.exif.Make, win.exif.Model].filter(function (s) { return s; }).join(" ")
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!(win.exif.DateTimeOriginal || win.exif.DateTime)
                        width: parent.width
                        text: win.exif.DateTimeOriginal || win.exif.DateTime || ""
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: !!(win.exif.LensModel || win.exif.FocalLength || win.exif.FNumber)
                        width: parent.width
                        text: [win.exif.LensModel, win.exif.FocalLength, win.exif.FNumber ? ("f/" + win.exif.FNumber) : ""].filter(function (s) { return s; }).join(" · ")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: win.exif.ISOSpeedRatings !== undefined && String(win.exif.ISOSpeedRatings).length > 0
                        text: "ISO " + win.exif.ISOSpeedRatings
                        color: Theme.textDim
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tCaption
                    }
                }
            }
        }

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
                    border.color: stripItem.current ? Theme.soften(Theme.accent, Theme.aFocus)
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
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: { win.go(stripItem.index); win.takeKeys(); }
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

        Text {
            visible: !win.fullscreen
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            elide: Text.ElideMiddle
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
}
