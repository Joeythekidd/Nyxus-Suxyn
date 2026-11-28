pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER. GTK layout (toolbar + page rail + paper on a
// void desk), widget glass. Renderer is still poppler CLI. Tape/Media
// untouched.
// Ice: glacier[4] 1 px seam, Theme.text. Magma pip on READER (what
// matters). Gold stays Notes/Calculator. Install-style outline on Open.
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Reader")
    iconName: "nyxus-reader"
    subtitleText: win.docTitle.length ? win.docTitle : qsTr("Open a PDF")
    open: Bus.readerOpen
    onDismissed: {
        win.persist();
        win.goFullscreen(false);
        Bus.readerOpen = false;
    }
    implicitWidth: 1160
    implicitHeight: 760
    minimumSize: Qt.size(820, 520)

    property string docPath: ""
    property string docTitle: ""
    property string png: ""
    property int pages: 0
    property int page: 1
    property string zoom: "width"
    property int rot: 0
    property bool sidebar: false
    property string sidePage: "pages"
    property var toc: []
    property var marks: []
    property string status: qsTr("Open a PDF to begin.")
    property bool listing: false
    property real pageW: 612
    property real pageH: 792
    property bool findOn: false
    property string findQuery: ""
    property var findHits: []
    property int findAt: 0
    property real zoomMul: 1.0        // used when zoom === "custom": times the fit-width size
    property bool resetScroll: false  // a new page starts at its top
    property bool landAtBottom: false // going back a page lands at its bottom
    property string lastQuery: ""
    readonly property var zoomSteps: [0.5, 0.67, 0.8, 1, 1.25, 1.5, 2, 2.5, 3]
    readonly property bool keysActive: keyHost.activeFocus
    property alias pageBox: pageField
    property alias findBox: findField
    property alias flick: paperFlick
    readonly property int winVis: keyHost.Window.window ? keyHost.Window.window.visibility : 0

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property bool marked: win.marks.indexOf(win.page) >= 0
    readonly property int dpi: {
        var avail = Math.max(200, stage.width - 48);
        var hAvail = Math.max(200, stage.height - 48);
        var w = win.rot === 90 || win.rot === 270 ? win.pageH : win.pageW;
        var h = win.rot === 90 || win.rot === 270 ? win.pageW : win.pageH;
        if (w <= 0) w = 612;
        if (h <= 0) h = 792;
        var d;
        if (win.zoom === "page")
            d = Math.min(72 * avail / w, 72 * hAvail / h);
        else if (win.zoom === "custom")
            d = 72 * avail / w * win.zoomMul;
        else
            d = 72 * avail / w;
        return Math.max(36, Math.min(Math.round(d), 300));
    }
    // the fit-width size, the 100 % of the zoom steps
    readonly property real fitWidthDpi: {
        var avail = Math.max(200, stage.width - 48);
        var w = win.rot === 90 || win.rot === 270 ? win.pageH : win.pageW;
        return 72 * avail / (w > 0 ? w : 612);
    }

    function io() { return (Quickshell.env("HOME") || "") + "/.config/quickshell/reader-io.py"; }
    function fileUrl(p) {
        var s = String(p || "");
        if (!s.length) return "";
        if (s.indexOf("file:") === 0) return s;
        return "file://" + s;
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
    // Redesign build phase, INTERACTION_GAPS §4: the page is a picture of the page, so text cannot
    // be selected on it; what CAN be done is to copy the page's text whole (pdftotext), from the
    // menu and with Ctrl+C. Fullscreen and Print are in the menu too. Nothing is greyed.
    readonly property bool isPdf: /\.pdf$/i.test(win.docPath)
    function copyPageText() {
        if (!win.docPath.length || !win.isPdf) return false;
        Quickshell.execDetached(["sh", "-c", 'pdftotext -f "$2" -l "$2" -layout "$1" - | wl-copy', "sh", win.docPath, String(win.page)]);
        win.status = qsTr("Copied the text of page %1").arg(win.page);
        return true;
    }
    function fileContextEntries(path) {
        var rows = [];
        if (path === win.docPath && win.isPdf)
            rows.push({ label: qsTr("Copy this page's text"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyPageText(); } });
        if (path === win.docPath) {
            rows.push({ label: win.fullscreen ? qsTr("Leave full screen") : qsTr("Full screen"), icon: "display", hint: "F",
                        action: function () { win.goFullscreen(!win.fullscreen); } });
            rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", action: function () { win.printDoc(); } });
            rows.push({ separator: true });
        }
        rows.push({ label: qsTr("Open containing folder"), icon: "folder", cmd: win.actCmd("open-folder", path) });
        rows.push({ label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", path) });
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
    function takeKeys() { keyHost.forceActiveFocus(); }
    // `fullscreen` is the window's own property (Quickshell FloatingWindow): it asks the compositor
    function goFullscreen(on) { win.fullscreen = on; }
    function setZoomMul(m) {
        win.zoomMul = Math.max(0.3, Math.min(m, 300 / Math.max(1, win.fitWidthDpi)));
        win.zoom = "custom";
        win.renderNow();
    }
    function zoomStep(dir) {
        var cur = win.dpi / Math.max(1, win.fitWidthDpi), t = -1, i;
        if (dir > 0) {
            for (i = 0; i < win.zoomSteps.length; i++)
                if (win.zoomSteps[i] > cur + 0.01) { t = win.zoomSteps[i]; break; }
            if (t < 0) t = win.zoomSteps[win.zoomSteps.length - 1];
        } else {
            for (i = win.zoomSteps.length - 1; i >= 0; i--)
                if (win.zoomSteps[i] < cur - 0.01) { t = win.zoomSteps[i]; break; }
            if (t < 0) t = win.zoomSteps[0];
        }
        win.setZoomMul(t);
        win.persist();
    }
    // Scroll the page; past its edge, turn to the next / previous page.
    function scrollBy(dy) {
        var maxY = Math.max(0, paperFlick.contentHeight - paperFlick.height);
        if (dy > 0) {
            if (paperFlick.contentY >= maxY - 1) {
                if (win.page < win.pages) win.goPage(win.page + 1);
            } else paperFlick.contentY = Math.min(maxY, paperFlick.contentY + dy);
        } else {
            if (paperFlick.contentY <= 1) {
                if (win.page > 1) { win.landAtBottom = true; win.goPage(win.page - 1); }
            } else paperFlick.contentY = Math.max(0, paperFlick.contentY + dy);
        }
    }
    function openFind() {
        win.findOn = true;
        Qt.callLater(function () { findField.focusField(); findField.inputItem.selectAll(); });
    }
    function closeFind() {
        win.findOn = false;
        win.findHits = [];
        win.takeKeys();
    }
    function findNext(dir) {
        if (win.findHits.length) win.jumpHit(dir);
        else if (win.findQuery.trim().length) win.runFind();
    }
    function submitFind() {
        if (win.findHits.length && win.lastQuery === win.findQuery.trim()) win.jumpHit(1);
        else win.runFind();
    }
    function gotoText(t) {
        var n = parseInt(t);
        if (!isNaN(n)) win.goPage(n);
        pageField.text = String(win.page);
        win.takeKeys();
    }
    // One place for every key. Returns true when the key was used.
    function onKey(key, mods) {
        var ctrl = (mods & Qt.ControlModifier) !== 0;
        var shift = (mods & Qt.ShiftModifier) !== 0;
        if (mods & Qt.AltModifier) return false;
        if (findField.editing || pageField.editing) {
            // typing in a box: only Esc (and F3 for find) are ours
            if (key === Qt.Key_Escape) {
                if (findField.editing) win.closeFind();
                else { pageField.text = String(win.page); win.takeKeys(); }
                return true;
            }
            if (key === Qt.Key_F3) { win.findNext(shift ? -1 : 1); return true; }
            return false;
        }
        switch (key) {
        case Qt.Key_Left:
        case Qt.Key_PageUp:
            win.goPage(win.page - 1); return true;
        case Qt.Key_Right:
        case Qt.Key_PageDown:
            win.goPage(win.page + 1); return true;
        case Qt.Key_Up:
            win.scrollBy(-80); return true;
        case Qt.Key_Down:
            win.scrollBy(80); return true;
        case Qt.Key_Space:
            if (shift) win.scrollBy(-Math.max(80, paperFlick.height - 40));
            else win.scrollBy(Math.max(80, paperFlick.height - 40));
            return true;
        case Qt.Key_Home:
            win.goPage(1); return true;
        case Qt.Key_End:
            win.goPage(win.pages); return true;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            if (ctrl) { win.zoomStep(1); return true; }
            return false;
        case Qt.Key_Minus:
            if (ctrl) { win.zoomStep(-1); return true; }
            return false;
        case Qt.Key_0:
            if (ctrl) { win.zoom = "width"; win.renderNow(); win.persist(); return true; }
            return false;
        case Qt.Key_F:
            if (ctrl) { win.openFind(); return true; }
            win.goFullscreen(!win.fullscreen); return true;
        case Qt.Key_F3:
            win.findNext(shift ? -1 : 1); return true;
        case Qt.Key_G:
            if (ctrl) { pageField.focusField(); pageField.inputItem.selectAll(); return true; }
            return false;
        case Qt.Key_F11:
            win.goFullscreen(!win.fullscreen); return true;
        case Qt.Key_P:
            if (ctrl) { win.printDoc(); return true; }
            return false;
        case Qt.Key_O:
            if (ctrl) { win.pick(); return true; }
            return false;
        case Qt.Key_R:
            if (win.docPath.length) { win.rot = (win.rot + (shift ? 270 : 90)) % 360; win.renderNow(); win.persist(); return true; }
            return false;
        case Qt.Key_B:
            if (ctrl) { win.toggleMark(); return true; }
            return false;
        case Qt.Key_C:
            if (ctrl) return win.copyPageText();
            return false;
        case Qt.Key_Escape:
            if (win.fullscreen) { win.goFullscreen(false); return true; }
            if (win.findOn) { win.closeFind(); return true; }
            return false;                       // the window closes
        }
        return false;
    }
    function openPath(p) {
        if (!p || !p.length) return;
        win.listing = true;
        win.status = qsTr("Opening…");
        infoProc.command = ["python3", win.io(), "info", p];
        infoProc.running = false;
        infoProc.running = true;
    }
    function renderNow() {
        if (!win.docPath.length || win.pages <= 0) return;
        renderProc.command = ["python3", win.io(), "render", win.docPath,
                              String(win.page), String(win.dpi), String(win.rot)];
        renderProc.running = false;
        renderProc.running = true;
    }
    function goPage(n) {
        if (win.pages <= 0) return;
        var p = Math.max(1, Math.min(n, win.pages));
        if (p === win.page) { win.renderNow(); return; }
        win.resetScroll = true;
        win.page = p;
        win.renderNow();
        win.persist();
    }
    function persist() {
        if (!win.docPath.length) return;
        saveProc.command = ["python3", win.io(), "save", win.docPath,
                            String(win.page), win.zoom === "page" ? "page" : "width", String(win.rot),
                            win.sidebar ? "1" : "0", win.marks.join(",")];
        saveProc.running = false;
        saveProc.running = true;
    }
    function pick() {
        pickProc.running = false;
        pickProc.running = true;
    }
    function runFind() {
        if (!win.docPath.length || !win.findQuery.trim().length) return;
        findProc.command = ["python3", win.io(), "find", win.docPath, win.findQuery.trim()];
        findProc.running = false;
        findProc.running = true;
    }
    function jumpHit(dir) {
        if (!win.findHits.length) return;
        var n = win.findHits.length;
        win.findAt = (win.findAt + dir + n) % n;
        win.goPage(win.findHits[win.findAt].page);
        win.status = qsTr("Find %1 / %2 · p.%3").arg(win.findAt + 1).arg(n).arg(win.findHits[win.findAt].page);
    }
    function printDoc() {
        if (!win.docPath.length) return;
        printProc.command = ["python3", win.io(), "print", win.docPath];
        printProc.running = false;
        printProc.running = true;
        win.status = qsTr("Sending to printer…");
    }
    function toggleMark() {
        if (win.pages <= 0) return;
        var next = [];
        var found = false;
        for (var i = 0; i < win.marks.length; i++) {
            if (win.marks[i] === win.page) found = true;
            else next.push(win.marks[i]);
        }
        if (!found) next.push(win.page);
        next.sort(function (a, b) { return a - b; });
        win.marks = next;
        win.persist();
    }
    function loadLast() {
        lastProc.running = false;
        lastProc.running = true;
    }

    onOpenChanged: {
        if (open) Qt.callLater(win.takeKeys);
        if (open && win.docPath.length === 0) win.loadLast();
    }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)
    onPageChanged: if (!pageField.editing) pageField.text = String(win.page)
    onDpiChanged: if (win.docPath.length) win.renderNow()

    IpcHandler {
        target: "reader"
        function ready(): string { return "ready"; }
        function engage(): string {
            Bus.readerOpen = true;
            if (win.docPath.length === 0) win.loadLast();
            return "reader";
        }
        function at(path: string): string {
            Bus.readerOpen = true;
            Quickshell.execDetached(NyxOpen.note(path));   // Start ▸ RECENT: this app opened it
            win.openPath(path);
            Qt.callLater(win.takeKeys);
            return path;
        }
        function dismiss(): string { Bus.readerOpen = false; return "hidden"; }

        // ── scripting doors (redesign build phase): read the reader, press a key by name, list the
        // menu's rows; the same functions the keys and the pointer call.
        function state(): string {
            return JSON.stringify({ open: Bus.readerOpen, doc: win.docPath, page: win.page, pages: win.pages,
                                    fullscreen: win.fullscreen, isPdf: win.isPdf, status: win.status });
        }
        function key(name: string, mods: string): string {
            var map = { "Right": Qt.Key_Right, "Left": Qt.Key_Left, "Home": Qt.Key_Home, "End": Qt.Key_End, "F": Qt.Key_F,
                        "Escape": Qt.Key_Escape, "C": Qt.Key_C };
            if (map[name] === undefined) return "unknown key";
            return win.onKey(map[name], mods.indexOf("ctrl") >= 0 ? Qt.ControlModifier : 0) ? "handled" : "not handled";
        }
        function menu(): string {
            var r = win.fileContextEntries(win.docPath), out = [];
            for (var i = 0; i < r.length; i++) out.push(r[i].separator ? "|" : String(r[i].label));
            return out.join(" / ");
        }
    }

    Process {
        id: lastProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] last document read exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.path) win.openPath(j.path);
                    else win.status = qsTr("Open a PDF to begin.");
                } catch (e) { win.status = qsTr("Open a PDF to begin."); }
            }
        }
    }
    Process {
        id: infoProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] document info exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                win.listing = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) {
                        win.status = j.error || qsTr("This document could not be opened.");
                        return;
                    }
                    win.docPath = j.path;
                    win.docTitle = j.title || j.name;
                    win.pages = j.pages || 0;
                    win.page = j.page || 1;
                    win.zoom = (j.zoom === "page") ? "page" : "width";
                    win.rot = j.rot || 0;
                    win.sidebar = !!j.sidebar;
                    win.sidePage = j.sidePage || "pages";
                    win.marks = j.marks || [];
                    win.pageW = j.width || 612;
                    win.pageH = j.height || 792;
                    win.status = win.docTitle;
                    win.renderNow();
                    tocProc.command = ["python3", win.io(), "toc", win.docPath];
                    tocProc.running = false;
                    tocProc.running = true;
                } catch (e) { win.status = qsTr("This document could not be opened."); }
            }
        }
    }
    Process {
        id: renderProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] page render exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.png) win.png = j.png;
                    else win.status = j.error || qsTr("This page could not be shown.");
                } catch (e) { }
            }
        }
    }
    Process {
        id: tocProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] outline read exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.toc = j.toc || [];
                } catch (e) { }
            }
        }
    }
    Process {
        id: saveProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] save exited code " + code); }
    }
    Process {
        id: findProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] find exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.findHits = j.hits || [];
                    win.findAt = 0;
                    win.lastQuery = String(j.query || win.findQuery.trim());
                    if (!j.ok) win.status = j.error || qsTr("The search did not work.");
                    else if (!win.findHits.length) win.status = qsTr("No matches.");
                    else {
                        win.goPage(win.findHits[0].page);
                        win.status = qsTr("%1 matches · p.%2").arg(win.findHits.length).arg(win.findHits[0].page);
                    }
                } catch (e) { win.status = qsTr("The search did not work."); }
            }
        }
    }
    Process {
        id: printProc
        running: false
        command: ["python3", win.io(), "last"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] print exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.status = j.ok ? qsTr("Sent to the printer.") : (j.error || qsTr("The document could not be printed."));
                } catch (e) { win.status = qsTr("The document could not be printed."); }
            }
        }
    }
    Process {
        id: pickProc
        running: false
        command: ["python3", win.io(), "pick"]
        onExited: function (code) { if (code !== 0) console.warn("[Reader] file pick exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.path) win.openPath(j.path);
                } catch (e) { }
            }
        }
    }

    component Ghost: SetButton {
        id: g
        property string mark: ""
        property bool on: false
        signal tapped()
        text: g.mark
        small: true
        ghost: !g.on
        onClicked: g.tapped()
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: win.fullscreen ? 0 : Theme.s4
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers); }

        AppInst {
            visible: !win.fullscreen
            Layout.fillWidth: true
            label: qsTr("Document")
            status: win.listing ? qsTr("Loading") : (win.docPath.length ? qsTr("Open") : qsTr("Empty"))
            level: win.listing ? 1 : (win.docPath.length ? 0 : -1)
            live: win.docTitle
            readouts: win.pages > 0
                ? [{ label: qsTr("Page"), value: String(win.page), unit: "/ " + win.pages },
                   { label: qsTr("Zoom"), value: String(Math.round(win.dpi / 72 * 100)), unit: "%" },
                   { label: qsTr("Read"), value: String(Math.round(100 * win.page / win.pages)), unit: "%" }]
                : [{ label: qsTr("Page"), value: "—" }, { label: qsTr("Zoom"), value: "—" }]
            pipFrac: win.pages > 0 ? win.page / win.pages : -1
        }

        Flow {
            visible: !win.fullscreen
            Layout.fillWidth: true
            spacing: Theme.s2
            Ghost { icon: "folder"; mark: qsTr("Open"); onTapped: win.pick() }
            Ghost { icon: "list"; on: win.sidebar; onTapped: { win.sidebar = !win.sidebar; win.persist(); } }
            Ghost { icon: "prev"; onTapped: win.goPage(win.page - 1) }
            Ghost { icon: "next"; onTapped: win.goPage(win.page + 1) }
            SetField {
                id: pageField
                numeric: true
                width: 56
                height: Theme.instBtnHSm
                placeholder: "—"
                onAccepted: win.gotoText(pageField.text)
            }
            Text {
                renderType: Theme.textCrisp
                height: Theme.instBtnHSm
                verticalAlignment: Text.AlignVCenter
                text: win.pages > 0 ? ("/ " + win.pages) : ""
                color: FaceKit.instDim
                font.family: Theme.fNum
                font.pixelSize: Theme.instTCap
            }
            Ghost { icon: "minus"; onTapped: win.zoomStep(-1) }
            Ghost { icon: "plus"; onTapped: win.zoomStep(1) }
            Ghost { mark: qsTr("Fit width"); on: win.zoom === "width"
                onTapped: { win.zoom = "width"; win.renderNow(); win.persist(); } }
            Ghost { mark: qsTr("Fit page"); on: win.zoom === "page"
                onTapped: { win.zoom = "page"; win.renderNow(); win.persist(); } }
            Ghost { icon: "refresh"; mark: qsTr("Rotate")
                onTapped: { win.rot = (win.rot + 90) % 360; win.renderNow(); win.persist(); } }
            Ghost { icon: "star"; mark: qsTr("Bookmark"); on: win.marked; onTapped: win.toggleMark() }
            Ghost { icon: "search"; mark: qsTr("Find"); on: win.findOn; onTapped: { if (win.findOn) win.closeFind(); else win.openFind(); } }
            Ghost { mark: qsTr("Full screen"); on: win.fullscreen; onTapped: win.goFullscreen(!win.fullscreen) }
            Ghost { mark: qsTr("Print"); onTapped: win.printDoc() }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: win.findOn && !win.fullscreen
            spacing: Theme.s3
            SetField {
                id: findField
                Layout.fillWidth: true
                placeholder: qsTr("Find in document")
                onEdited: function (t) { win.findQuery = t; win.findHits = []; }
                onAccepted: win.submitFind()
            }
            Ghost { mark: qsTr("Go"); onTapped: win.runFind() }
            Ghost { icon: "prev"; onTapped: win.jumpHit(-1) }
            Ghost { icon: "next"; onTapped: win.jumpHit(1) }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            Item {
                visible: win.sidebar && !win.fullscreen
                Layout.preferredWidth: 196
                Layout.maximumWidth: 196
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Ghost {
                            mark: qsTr("Pages")
                            on: win.sidePage === "pages"
                            onTapped: win.sidePage = "pages"
                        }
                        Ghost {
                            mark: qsTr("Contents")
                            on: win.sidePage === "toc"
                            onTapped: win.sidePage = "toc"
                        }
                        Ghost {
                            mark: qsTr("Marks")
                            on: win.sidePage === "marks"
                            onTapped: win.sidePage = "marks"
                        }
                    }
                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: sideCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: sideCol
                            width: parent.width
                            spacing: 2
                            Repeater {
                                model: win.sidePage === "toc" ? win.toc
                                     : win.sidePage === "marks" ? win.marks
                                     : win.pages
                                delegate: Item {
                                    required property var modelData
                                    required property int index
                                    width: sideCol.width
                                    height: 40
                                    readonly property int target: {
                                        if (win.sidePage === "toc") return modelData.page;
                                        if (win.sidePage === "marks") return modelData;
                                        return index + 1;
                                    }
                                    readonly property string label: {
                                        if (win.sidePage === "toc") return modelData.title;
                                        if (win.sidePage === "marks") return qsTr("Page %1").arg(modelData);
                                        return qsTr("Page %1").arg(index + 1);
                                    }
                                    readonly property bool current: target === win.page
                                    AppNav {
                                        anchors.fill: parent
                                        anchors.leftMargin: win.sidePage === "toc" ? (modelData.depth || 0) * 10 : 0
                                        icon: win.sidePage === "marks" ? "star" : "note"
                                        label: parent.label
                                        current: parent.current
                                        onTapped: win.goPage(parent.target)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                visible: win.sidebar && !win.fullscreen
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: FaceKit.instLineSoft
            }

            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                SetEtch {
                    anchors.fill: parent
                    cut: Theme.instChamfer
                    fill: FaceKit.a(Theme.void_, 0.55)
                }
                Flickable {
                    id: paperFlick
                    visible: win.png.length > 0
                    anchors.fill: parent
                    clip: true
                    contentWidth: Math.max(width, paperImg.width + 48)
                    contentHeight: Math.max(height, paperImg.height + 48)
                    boundsBehavior: Flickable.StopAtBounds
                    Image {
                        id: paperImg
                        x: Math.max(24, (paperFlick.width - width) / 2)
                        y: 24
                        source: win.fileUrl(win.png)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        smooth: true
                        onStatusChanged: if (status === Image.Ready && win.resetScroll) {
                            win.resetScroll = false;
                            paperFlick.contentY = win.landAtBottom
                                ? Math.max(0, paperFlick.contentHeight - paperFlick.height) : 0;
                            win.landAtBottom = false;
                        }
                    }
                }
                // Ctrl + wheel zooms; the plain wheel scrolls the page and, past
                // the page's edge, turns to the next / previous page
                MouseArea {
                    anchors.fill: parent
                    visible: win.docPath.length > 0
                    acceptedButtons: Qt.BackButton | Qt.ForwardButton
                    onClicked: function (e) { win.goPage(win.page + (e.button === Qt.BackButton ? -1 : 1)); }
                    onWheel: function (e) {
                        if (e.modifiers & Qt.ControlModifier) {
                            win.setZoomMul(win.dpi / Math.max(1, win.fitWidthDpi) * Math.pow(1.0012, e.angleDelta.y));
                            e.accepted = true;
                            return;
                        }
                        var maxY = Math.max(0, paperFlick.contentHeight - paperFlick.height);
                        var down = e.angleDelta.y < 0;
                        if (!flipTimer.running && ((down && paperFlick.contentY >= maxY - 1 && win.page < win.pages)
                                                   || (!down && paperFlick.contentY <= 1 && win.page > 1))) {
                            win.scrollBy(down ? 80 : -80);
                            flipTimer.restart();
                            e.accepted = true;
                        } else
                            e.accepted = false;
                    }
                }
                Timer { id: flipTimer; interval: 350 }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: win.takeKeys()
                    // a double click is full screen (it was on F / F11 and a button only)
                    onDoubleTapped: if (win.docPath.length) win.goFullscreen(!win.fullscreen)
                }
                // a document dropped on the reader opens here
                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onDropped: function (drop) {
                        var u = drop.urls && drop.urls.length ? String(drop.urls[0]) : "";
                        if (u.indexOf("file://") !== 0) return;
                        var pth = decodeURIComponent(u.substring(7));
                        if (pth === win.docPath) return;
                        Quickshell.execDetached(NyxOpen.note(pth));
                        win.openPath(pth);
                        Qt.callLater(win.takeKeys);
                        drop.accept(Qt.CopyAction);
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: function (eventPoint) {
                        win.openFileContext(stage, win.docPath,
                                            eventPoint.position,
                                            win.docTitle || win.docPath);
                    }
                }
                SetEmpty {
                    visible: win.docPath.length === 0
                    anchors.centerIn: parent
                    width: Math.min(420, parent.width - 48)
                    icon: "book"
                    title: qsTr("Open a PDF")
                    text: qsTr("It remembers where you stopped. Arrow keys and Space turn the pages, Ctrl+F finds, Ctrl + and − zoom, F is full screen.")
                    SetButton { text: qsTr("Open"); primary: true; icon: "folder"; onClicked: win.pick() }
                }
            }
        }

        Text {
            visible: !win.fullscreen
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            text: win.status
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            elide: Text.ElideRight
        }
    }
}
