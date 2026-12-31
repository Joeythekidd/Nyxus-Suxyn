pragma ComponentBehavior: Bound
// Nyxus Suxyn — READER. Documents and books, the way Evince / Okular / Foliate / Apple Books read them.
//
//   LIBRARY   every book it has opened + every file in the library folders, as covers or a list;
//             Continue reading; filter by state / format / folder; search; sort; drag files in.
//   PDF       continuous / single / two-page layouts, fit width / fit page / zoom, rotate, page
//             tone (normal / sepia / night), thumbnails, outline, select + copy text word by word,
//             find with every match drawn on the page, highlights + notes, bookmarks, print.
//   BOOKS     EPUB, plain text, Markdown: reflowed in the reader's typeface, size, spacing, width
//             and page colour (Paper / Sepia / Night / Nyxus); scroll, pages or two pages;
//             contents, links, find, highlights + notes, bookmarks, time left.
//   ALWAYS    remembers the place in every file, back / forward through jumps, full-screen reading,
//             export notes as Markdown, document properties, right-click menus everywhere.
//
// The pieces: ReaderShelf (library), ReaderPdf (PDF stage), ReaderFlow (book stage), ReaderSide
// (sidebar), ReaderLook ("Aa" panel), ReaderPalette.js (the page's CONTENT colours), reader-io.py
// (every file read, render and save).
import Quickshell
import Quickshell.Io
import "NyxOpen.js" as NyxOpen
import "ReaderPalette.js" as Pal
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Reader")
    iconName: "nyxus-reader"
    subtitleText: win.mode === "read" && win.docTitle.length ? win.docTitle : qsTr("Library")
    open: Bus.readerOpen
    onDismissed: {
        win.persistNow();
        win.goFullscreen(false);
        Bus.readerOpen = false;
    }
    implicitWidth: 1160
    implicitHeight: 760
    minimumSize: Qt.size(820, 520)

    // ══ STATE ══════════════════════════════════════════════════════════════════════════════════
    property string mode: "shelf"            // shelf | read
    property string docPath: ""
    property string docKind: ""              // pdf | epub | txt | md
    property string docTitle: ""
    property string docAuthor: ""
    property string cacheDir: ""
    property string docSizeText: ""
    property int pages: 0
    property real pageW: 612
    property real pageH: 792
    property var sizes: []
    property var chapters: []
    property var toc: []
    property var meta: []
    property int words: 0
    property int totalChars: 0
    property string pw: ""                   // a protected PDF's password, this session only
    readonly property bool isPdf: win.docKind === "pdf"
    readonly property bool isBook: win.docKind.length > 0 && !win.isPdf
    readonly property bool hasDoc: win.docPath.length > 0
    readonly property real pageRatio: win.pageW > 0 ? win.pageH / win.pageW : 1.414

    // PDF position + view
    property int page: 1
    property string zoom: "width"
    property real zoomMul: 1.0
    property int rot: 0
    readonly property real zoomPct: pdfView.zoomPct
    // book position
    readonly property int bookCh: flowView.ch
    // notes
    property var marks: []
    property int marksRev: 0
    property var highlights: []
    property int hlRev: 0
    property string lastColor: "yellow"
    // global reading preferences (reader.json prefs)
    property var prefs: ({ font: "serif", size: 19, line: 1.6, width: 680, margin: 1.0, justify: true, theme: "paper",
                           layout: "scroll", pdfLayout: "scroll", pdfTone: "none", spreadCover: true, paraSpace: true,
                           sidebar: true, shelfView: "grid", shelfSort: "recent" })
    readonly property string pdfLayout: win.prefs.pdfLayout || "scroll"
    // page colour / PDF tone can be remembered for THIS document only (state.look) or for every document
    property var docLook: ({})
    readonly property bool lookPerDoc: Object.keys(win.docLook || {}).length > 0
    readonly property var eprefs: win.lookPerDoc ? Object.assign({}, win.prefs, win.docLook) : win.prefs
    readonly property string pdfTone: win.eprefs.pdfTone || "none"
    property bool sidebar: true
    property string sidePage: "toc"
    property bool lookOpen: false
    // find
    property bool findOn: false
    property string findQuery: ""
    property bool findCase: false
    property var findHits: []
    property int findAt: -1
    property string lastQuery: ""
    property bool findBusy: false
    // status line (a message shows for a few seconds, then the reading position again)
    property string flash: ""
    property bool listing: false
    property string openError: ""
    // history (Alt+Left / Alt+Right, mouse back / forward)
    property var backStack: []
    property var fwdStack: []
    readonly property bool canBack: win.backStack.length > 0
    readonly property bool canFwd: win.fwdStack.length > 0

    // the library
    property var books: []
    property var folders: []
    property string shelfFilter: "all"
    property string shelfQuery: ""
    property int shelfCur: -1
    property int coverRev: 0
    readonly property string shelfSort: win.prefs.shelfSort || "recent"
    readonly property string shelfView: win.prefs.shelfView || "grid"

    // ══ HELPERS ════════════════════════════════════════════════════════════════════════════════
    function io() { return Quickshell.shellPath("reader-io.py"); }
    function actCmd(action, arg) { return ["nyxus-context-menu.sh", "act", action, arg]; }
    function say(t) { win.flash = t; flashT.restart(); }
    Timer { id: flashT; interval: 4200; onTriggered: win.flash = "" }
    function takeKeys() { keyHost.forceActiveFocus(); }
    function pdfViewRef() { return pdfView; }          // for scripts and the test harness
    function flowRef() { return flowView; }
    function goFullscreen(on) { win.fullscreen = on; if (on) win.lookOpen = false; }
    function esc(s) { return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    function copyText(t) {
        if (!t || !t.length) return false;
        copyProc.text = String(t);
        copyProc.running = false;
        copyProc.running = true;
        return true;
    }
    Process {
        id: copyProc
        property string text: ""
        command: ["wl-copy"]
        stdinEnabled: true
        onStarted: { copyProc.write(copyProc.text); copyProc.stdinEnabled = false; }
        onExited: copyProc.stdinEnabled = true
    }
    function menuAt(gx, gy, title, rows) {
        Menu.openAtPointer(rows, null, title || "", win.x + gx, win.y + gy);
    }
    function kindName(k) { return k === "pdf" ? qsTr("PDF document") : k === "epub" ? qsTr("EPUB book") : k === "md" ? qsTr("Markdown") : qsTr("Plain text"); }
    function fmtMinutes(m) {
        m = Math.max(1, Math.round(m));
        if (m < 60) return qsTr("%1 min").arg(m);
        var h = Math.floor(m / 60), r = m % 60;
        return r ? qsTr("%1 h %2 min").arg(h).arg(r) : qsTr("%1 h").arg(h);
    }

    // ══ PROGRESS ═══════════════════════════════════════════════════════════════════════════════
    readonly property var chStart: {
        var s = [], acc = 0;
        for (var i = 0; i < win.chapters.length; i++) { s.push(acc); acc += win.chapters[i].chars || 0; }
        return s;
    }
    readonly property real progress: {
        if (win.isPdf) return win.pages > 0 ? (win.pages <= 1 ? 1 : (win.page - 1) / (win.pages - 1)) : 0;
        if (!win.isBook || win.totalChars <= 0 || flowView.ch < 0) return 0;
        var c = win.chapters[flowView.ch] || { chars: 0 };
        var p = ((win.chStart[flowView.ch] || 0) + flowView.chFrac * (c.chars || 0)) / win.totalChars;
        // the last page of the last chapter (paged) or the foot of the last chapter (scroll) is the end of the book
        if (flowView.atFoot || (flowView.ch === win.chapters.length - 1 && flowView.paged && flowView.pageIdx + flowView.step >= flowView.pageCount)) p = 1;
        return Math.max(0, Math.min(1, p));
    }
    readonly property string timeLeft: {
        var w = win.isBook ? win.words : win.pages * 280;
        var over = win.progress >= 0.999 || (win.isBook && flowView.atFoot);
        return w > 0 && !over ? win.fmtMinutes(w * (1 - win.progress) / 230) : "";          // at the end nothing is left, not "1 min"
    }
    readonly property string whereText: {
        if (win.isPdf) return qsTr("Page %1 of %2").arg(win.page).arg(win.pages);
        if (win.isBook && flowView.ch >= 0) {
            var t = (win.chapters[flowView.ch] || {}).title || "";
            return t + "  ·  " + qsTr("%1 of %2").arg(flowView.ch + 1).arg(win.chapters.length);
        }
        return "";
    }

    // ══ THE READING LINE, THE RIBBON AND THE MEASURE (T-0103) ══════════════════════════════════
    // What is drawn OVER the page is drawn in the page's own colours (ReaderPalette.js: a book's page can be paper-white or
    // night-black), never in the interface's light, which would vanish on paper. Over a PDF it is the dark desk that shows
    // at the top edge, so there the interface's light is the one that reads.
    readonly property var pageTheme: Pal.themes[win.eprefs.theme] || Pal.themes.paper
    readonly property color overInk: win.isBook ? win.pageTheme.ink : Theme.swaTextValue
    readonly property color ribbonInk: win.isBook ? win.pageTheme.link : Theme.swaTextValue
    // where a bookmark or a highlight sits along the whole document, 0..1 (the same measure `progress` uses)
    function fracOfPlace(m) {
        if (!m) return 0;
        if (win.isPdf) return win.pages > 1 ? Math.max(0, Math.min(1, (Number(m.page) - 1) / (win.pages - 1))) : 0;
        if (win.totalChars <= 0) return 0;
        var at = (win.chStart[m.ch] || 0) + Number(m.off !== undefined ? m.off : (m.start || 0));
        return Math.max(0, Math.min(1, at / win.totalChars));
    }
    // the marks along the reading line: every bookmark (a tick) and every highlight (a dot in its marker's colour)
    readonly property var lineMarks: {
        void win.marksRev; void win.hlRev;         // both lists are replaced or edited in place: their revisions say when
        var out = [];
        if (!win.hasDoc) return out;
        for (var i = 0; i < win.marks.length; i++)
            out.push({ f: win.fracOfPlace(win.marks[i]), mark: true, color: "" });
        for (var j = 0; j < win.highlights.length && out.length < 400; j++)
            out.push({ f: win.fracOfPlace(win.highlights[j]), mark: false, color: String(win.highlights[j].color || "yellow") });
        return out;
    }
    // the measure: the width of the column of text, as the "Aa" panel's Width slider sets it (same limits, same unit)
    readonly property int measure: Math.round(Number(win.prefs.width) || 680)
    readonly property string measureText: Math.round(win.measure / 9.5) + " ch"
    function measureStep(d) {
        var w = Math.max(420, Math.min(1100, win.measure + d * 40));
        if (w !== win.measure) win.setPref("width", w);
    }

    // ══ OPENING ════════════════════════════════════════════════════════════════════════════════
    function openPath(p, password) {
        if (!p || !p.length) return;
        win.persistNow();
        win.listing = true;
        win.openError = "";
        win.say(qsTr("Opening…"));
        infoProc.wantPath = p;
        infoProc.environment = ({ READER_PW: password || "" });
        infoProc.pwTry = password || "";
        infoProc.command = ["python3", win.io(), "info", p];
        infoProc.running = false;
        infoProc.running = true;
    }
    function pick() { pickProc.command = ["python3", win.io(), "pick"]; pickProc.running = false; pickProc.running = true; }
    function applyInfo(j) {
        var st = j.state || {};
        win.findOn = false; win.findHits = []; win.findAt = -1; win.lastQuery = ""; win.findQuery = "";
        win.backStack = []; win.fwdStack = [];
        win.docKind = j.kind;
        win.docTitle = j.title || j.name;
        win.docAuthor = j.author || "";
        win.cacheDir = j.cacheDir || "";
        win.docSizeText = j.sizeText || "";
        win.meta = j.meta || [];
        win.toc = j.toc || [];
        win.words = j.words || 0;
        win.totalChars = j.totalChars || 0;
        win.chapters = j.chapters || [];
        win.pages = j.pages || 0;
        win.pageW = j.width || 612;
        win.pageH = j.height || 792;
        win.sizes = j.sizes || [];
        win.formFields = []; win.formVals = ({}); win.formMode = false; win.formBusy = false;
        if (j.kind === "pdf") {
            formsProc.environment = ({ READER_PW: win.pw || infoProc.pwTry || "" });
            formsProc.command = ["python3", win.io(), "forms", infoProc.wantPath];
            formsProc.running = false; formsProc.running = true;
        }
        win.docLook = (st.look && typeof st.look === "object") ? st.look : ({});
        win.marks = (st.marks || []).map(function (m) { return typeof m === "number" ? { page: m, label: qsTr("Page %1").arg(m) } : m; });
        win.highlights = st.highlights || [];
        win.marksRev++; win.hlRev++;
        win.rot = st.rot || 0;
        win.zoom = st.zoom === "page" || st.zoom === "custom" ? st.zoom : "width";
        win.zoomMul = st.zoomMul || 1;
        win.sidePage = st.sidePage || (win.toc.length ? "toc" : (j.kind === "pdf" ? "pages" : "toc"));
        win.thumbDone = ({}); win.thumbAsked = ({}); win.thumbRev++;
        win.docPath = j.path;
        win.mode = "read";
        win.listing = false;
        win.say(win.docTitle);
        Quickshell.execDetached(NyxOpen.note(j.path));            // Start ▸ RECENT: this app opened it
        if (win.isPdf) {
            win.page = Math.max(1, Math.min(st.page || 1, win.pages));
            Qt.callLater(function () { pdfView.show(win.page); });
        } else {
            var pos = st.pos || { ch: 0, off: 0 };
            flowView.go(pos.ch || 0, pos.off || 0);
        }
        Qt.callLater(win.takeKeys);
        Qt.callLater(win.syncGoto);
    }
    Process {
        id: infoProc
        property string wantPath: ""
        property string pwTry: ""
        stdout: StdioCollector {
            onStreamFinished: {
                win.listing = false;
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false }; }
                if (!j.ok) {
                    if (j.password) {
                        win.pwPath = infoProc.wantPath;
                        win.pwWrong = infoProc.pwTry.length > 0;
                        win.sheet = "password";
                        return;
                    }
                    win.openError = j.error || qsTr("This document could not be opened.");
                    win.say(win.openError);
                    return;
                }
                win.pw = infoProc.pwTry;
                win.applyInfo(j);
            }
        }
    }
    // ── PDF form fill ──
    property var formFields: []
    property var formVals: ({})          // field id -> value the reader typed
    property bool formMode: false
    property bool formBusy: false
    readonly property bool hasForm: win.isPdf && win.formFields.length > 0
    readonly property int formEdits: Object.keys(win.formVals).length
    readonly property bool unsavedWork: win.formEdits > 0 || win.formBusy   // AppSlot: never let go with unsaved form edits
    function formValue(f) { return win.formVals[f.id] !== undefined ? win.formVals[f.id] : f.value; }
    function formSet(f, v) {
        var m = Object.assign({}, win.formVals);
        if (f.type === "radio" && v) {            // one on per group
            win.formFields.forEach(function (g) { if (g.type === "radio" && g.name === f.name && g.id !== f.id) m[g.id] = false; });
        }
        m[f.id] = v;
        win.formVals = m;
    }
    function formSave() {
        if (!win.hasForm || win.formBusy) return;
        win.formBusy = true;
        formFillProc.command = ["python3", win.io(), "formfill", win.docPath, "-"];
        formFillProc.blob = JSON.stringify(win.formVals);
        formFillProc.environment = ({ READER_PW: win.pw || "" });
        formFillProc.running = false; formFillProc.running = true;
    }
    Process {
        id: formsProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok && j.fields && j.fields.length) {
                        win.formFields = j.fields;
                        win.say(qsTr("This PDF is a form: %1 fields. Fill it with the form button.").arg(j.fields.length));
                    }
                } catch (e) { }
            }
        }
    }
    Process {
        id: formFillProc
        property string blob: "{}"
        stdinEnabled: true
        onStarted: { formFillProc.write(formFillProc.blob); formFillProc.stdinEnabled = false; }
        onExited: formFillProc.stdinEnabled = true
        stdout: StdioCollector {
            onStreamFinished: {
                win.formBusy = false;
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false }; }
                if (j.ok) { win.formVals = ({}); win.formMode = false; win.say(qsTr("Saved a filled copy: %1").arg(String(j.dest).split("/").pop())); win.openPath(j.dest, win.pw); }
                else win.say(j.error || qsTr("The filled copy could not be saved."));
            }
        }
    }
    property string pwPath: ""
    property bool pwWrong: false
    Process {
        id: pickProc
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { return; }
                if (!j.ok) { if (j.error) win.say(j.error); return; }
                // several files chosen in the Nyxus Open dialog: all go on the shelf, the first one opens
                var more = (j.paths || []).slice(1);
                if (more.length) {
                    Quickshell.execDetached(["python3", win.io(), "add"].concat(more));
                    win.say(more.length === 1 ? qsTr("1 more document added to the library") : qsTr("%1 more documents added to the library").arg(more.length));
                }
                if (j.path) win.openPath(j.path);
            }
        }
    }

    // ══ SAVING ═════════════════════════════════════════════════════════════════════════════════
    function stateBlob() {
        var s = { marks: win.marks, highlights: win.highlights, progress: Math.round(win.progress * 10000) / 10000, sidePage: win.sidePage };
        s.look = win.docLook || {};
        if (win.isPdf) { s.page = win.page; s.zoom = win.zoom; s.zoomMul = win.zoomMul; s.rot = win.rot; }
        else if (flowView.ch >= 0) s.pos = { ch: flowView.ch, off: flowView.off };
        return JSON.stringify(s);
    }
    function persist() { if (win.hasDoc) saveT.restart(); }
    // the state goes to the helper on stdin: a book's notes can be larger than one argument may be
    function persistNow() {
        if (!win.hasDoc) return;
        saveT.stop();
        saveProc.blob = win.stateBlob();
        saveProc.command = ["python3", win.io(), "save", win.docPath, "-"];
        saveProc.running = false;
        saveProc.running = true;
    }
    Timer { id: saveT; interval: 900; onTriggered: win.persistNow() }
    Process {
        id: saveProc
        property string blob: "{}"
        stdinEnabled: true
        onStarted: { saveProc.write(saveProc.blob); saveProc.stdinEnabled = false; }
        onExited: saveProc.stdinEnabled = true
    }
    // "Remember for": this document only / every document (theme + PDF tone)
    function setLookScope(perDoc) {
        if (perDoc === win.lookPerDoc) return;
        win.docLook = perDoc ? { theme: win.prefs.theme || "paper", pdfTone: win.prefs.pdfTone || "none" } : ({});
        win.persistNow();
        win.say(perDoc ? qsTr("This document keeps its own page colour.") : qsTr("Page colour is the same for every document."));
    }
    function setPref(k, v) {
        if (win.lookPerDoc && (k === "theme" || k === "pdfTone")) {
            var dl = Object.assign({}, win.docLook); dl[k] = v; win.docLook = dl;
            win.persistNow();
            return;
        }
        var p = Object.assign({}, win.prefs);
        p[k] = v;
        win.prefs = p;
        var o = {}; o[k] = v;
        Quickshell.execDetached(["python3", win.io(), "setprefs", JSON.stringify(o)]);
        if (k === "pdfLayout" || k === "spreadCover") Qt.callLater(function () { pdfView.show(win.page); });
    }
    function resetLook() {
        var d = { font: "serif", size: 19, line: 1.6, width: 680, margin: 1.0, justify: true, theme: "paper", layout: "scroll",
                  paraSpace: true, pdfLayout: "scroll", pdfTone: "none", spreadCover: true };
        var p = Object.assign({}, win.prefs, d);
        win.prefs = p;
        win.docLook = ({});
        Quickshell.execDetached(["python3", win.io(), "setprefs", JSON.stringify(d)]);
        win.setZoom("width");
        win.say(qsTr("Back to the standard look."));
    }
    Process {
        id: prefsProc
        command: ["python3", win.io(), "prefs"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) win.prefs = Object.assign({}, win.prefs, j.prefs);
                    win.sidebar = win.prefs.sidebar !== false;
                } catch (e) { }
            }
        }
    }

    // ══ PDF: PAGES, ZOOM, ROTATION ═════════════════════════════════════════════════════════════
    function pushHistory() {
        var here = win.isPdf ? { page: win.page } : { ch: flowView.ch, off: flowView.off };
        var b = win.backStack.slice(-40);
        b.push(here);
        win.backStack = b;
        win.fwdStack = [];
    }
    function goBack() {
        if (!win.canBack) return;
        var b = win.backStack.slice(), to = b.pop();
        var f = win.fwdStack.slice();
        f.push(win.isPdf ? { page: win.page } : { ch: flowView.ch, off: flowView.off });
        win.backStack = b; win.fwdStack = f;
        win.goPos(to);
    }
    function goForward() {
        if (!win.canFwd) return;
        var f = win.fwdStack.slice(), to = f.pop();
        var b = win.backStack.slice();
        b.push(win.isPdf ? { page: win.page } : { ch: flowView.ch, off: flowView.off });
        win.backStack = b; win.fwdStack = f;
        win.goPos(to);
    }
    function goPos(p) {
        if (!p) return;
        if (win.isPdf && p.page) win.goPage(p.page, false);
        else if (win.isBook && p.ch !== undefined) flowView.go(p.ch, p.off || 0);
    }
    function goPage(n, push) {
        if (!win.isPdf || win.pages <= 0) return;
        n = Math.max(1, Math.min(Math.round(n), win.pages));
        if (push && Math.abs(n - win.page) > 1) win.pushHistory();
        win.page = n;
        pdfView.show(n);
        win.persist();
    }
    function pageStep(d) {
        if (win.isPdf) {
            var step = win.pdfLayout === "spread" ? 2 : 1;
            var row = pdfView.rows[pdfView.rowOf(win.page)] || [win.page];
            var to = d > 0 ? row[row.length - 1] + 1 : row[0] - step;
            if (d < 0 && to < 1) to = 1;
            if (d > 0 && to > win.pages) return;
            win.goPage(to, false);
            if (d < 0 && win.pdfLayout === "single") pdfView.landAtBottom();
        } else if (win.isBook) {
            if (d > 0) flowView.next(); else flowView.prev();
        }
    }
    function setZoom(z) { win.zoom = z; win.persist(); }
    readonly property var zoomSteps: [0.25, 0.33, 0.5, 0.67, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4]
    function zoomStep(d) {
        if (win.isBook) { win.setPref("size", Math.max(12, Math.min(36, (win.prefs.size || 19) + d))); return; }
        var cur = pdfView.scale / Math.max(0.01, pdfView.fitWidthScale), t = -1, i;
        if (d > 0) { for (i = 0; i < win.zoomSteps.length; i++) if (win.zoomSteps[i] > cur + 0.01) { t = win.zoomSteps[i]; break; } if (t < 0) t = win.zoomSteps[win.zoomSteps.length - 1]; }
        else { for (i = win.zoomSteps.length - 1; i >= 0; i--) if (win.zoomSteps[i] < cur - 0.01) { t = win.zoomSteps[i]; break; } if (t < 0) t = win.zoomSteps[0]; }
        win.setZoomMul(t);
    }
    function setZoomMul(m) {
        win.zoomMul = Math.max(0.2, Math.min(m, 6 / Math.max(0.05, pdfView.fitWidthScale)));
        win.zoom = "custom";
        win.persist();
    }
    function rotate(d) {
        if (!win.isPdf) return;
        win.rot = ((win.rot + d) % 360 + 360) % 360;
        pdfView.clearSel();
        Qt.callLater(function () { pdfView.show(win.page); });
        win.persist();
        win.say(win.rot ? qsTr("Turned %1°").arg(win.rot) : qsTr("Upright"));
    }
    function copyPageText(n) {
        if (!win.isPdf) return false;
        var pg = n || win.page;
        Run.cmd(["sh", "-c", 'pdftotext -q -f "$2" -l "$2" -layout "$1" - | wl-copy', "sh", win.docPath, String(pg)],
                function () { win.say(qsTr("Copied the text of page %1").arg(pg)); },
                function (why) { win.say(qsTr("Couldn't copy the text of page %1 — %2").arg(pg).arg(why)); });
        return true;
    }
    // Print: the shared sheet (appkit/PrintSheet): printer, copies, pages, orientation, paper, colour, preview.
    function printDoc() {
        if (!win.hasDoc || win.docKind === "epub") { win.say(qsTr("Books cannot be printed.")); return; }
        prn.open({ kind: "file", path: win.docPath, title: win.docTitle || "" });
    }

    // ── thumbnails (sidebar Pages) ──
    property var thumbDone: ({})
    property var thumbAsked: ({})
    property int thumbRev: 0
    property var thumbQueue: []
    function needThumb(n) {
        var chunk = Math.floor((n - 1) / 12);
        if (win.thumbAsked[chunk]) return;
        win.thumbAsked[chunk] = true;
        win.thumbQueue.push(chunk);
        Qt.callLater(win.thumbNext);
    }
    function thumbNext() {
        if (thumbProc.running || !win.thumbQueue.length) return;
        var c = win.thumbQueue.shift();
        thumbProc.command = ["python3", win.io(), "thumbs", win.docPath, String(c * 12 + 1), String(Math.min(win.pages, c * 12 + 12)), "160"];
        thumbProc.running = true;
    }
    function thumbSrc(n, rev) { return win.thumbDone[n] ? "file://" + win.thumbDone[n] : ""; }
    Process {
        id: thumbProc
        environment: ({ READER_PW: win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text)), d = win.thumbDone;
                    for (var i = 0; i < (j.pages || []).length; i++) d[j.pages[i]] = j.dir + "/p" + j.pages[i] + ".png";
                    win.thumbRev++;
                } catch (e) { }
                Qt.callLater(win.thumbNext);
            }
        }
    }

    // ══ CONTENTS ═══════════════════════════════════════════════════════════════════════════════
    readonly property var tocShown: {
        if (win.toc.length) return win.toc;
        if (win.isBook) return win.chapters.map(function (c, i) { return { title: c.title, ch: i, depth: 0 }; });
        return [];
    }
    readonly property int tocCurrent: {
        var t = win.tocShown, best = -1;
        for (var i = 0; i < t.length; i++) {
            if (win.isPdf ? (t[i].page <= win.page) : (t[i].ch <= flowView.ch)) best = i;
            else if (win.isPdf) break;
        }
        return best;
    }
    function goToc(m) {
        if (!m) return;
        win.pushHistory();
        if (win.isPdf) win.goPage(m.page, false);
        else flowView.go(m.ch, 0, { anchor: m.anchorText || "" });
    }
    function chapterShort(ch) { return ch === undefined || ch < 0 ? "" : qsTr("ch. %1").arg(ch + 1); }
    function syncGoto() {
        if (gotoField.editing) return;
        gotoField.text = win.isPdf ? String(win.page) : Math.round(win.progress * 100) + "%";
    }

    // ══ BOOKMARKS ══════════════════════════════════════════════════════════════════════════════
    readonly property bool markedHere: { win.marksRev; return win.marksHere().length > 0; }
    function marksHere() {
        var out = [];
        for (var i = 0; i < win.marks.length; i++) {
            var m = win.marks[i];
            if (win.isPdf ? m.page === win.page : (m.ch === flowView.ch && Math.abs((m.off || 0) - flowView.off) < 300)) out.push(m);
        }
        return out;
    }
    function markIsHere(m) { return win.isPdf ? m.page === win.page : (m.ch === flowView.ch && Math.abs((m.off || 0) - flowView.off) < 300); }
    function isMarkedPage(n, rev) { for (var i = 0; i < win.marks.length; i++) if (win.marks[i].page === n) return true; return false; }
    readonly property var marksShown: {
        win.marksRev;
        var m = win.marks.slice();
        m.sort(function (a, b) { return win.isPdf ? a.page - b.page : (a.ch - b.ch) || ((a.off || 0) - (b.off || 0)); });
        return m.map(function (x) {
            return Object.assign({}, x, { where: win.isPdf ? qsTr("p. %1").arg(x.page) : win.chapterShort(x.ch) });
        });
    }
    function toggleMark() {
        if (!win.hasDoc) return;
        var here = win.marksHere();
        if (here.length) {
            win.marks = win.marks.filter(function (m) { return here.indexOf(m) < 0; });
            win.say(qsTr("Bookmark removed"));
        } else if (win.isPdf) {
            win.marks = win.marks.concat([{ page: win.page, label: qsTr("Page %1").arg(win.page), created: Date.now() / 1000 }]);
            win.say(qsTr("Bookmarked page %1").arg(win.page));
        } else {
            var snip = flowView.textAt(flowView.off, 90);
            var t = (win.chapters[flowView.ch] || {}).title || qsTr("Bookmark");
            win.marks = win.marks.concat([{ ch: flowView.ch, off: flowView.off, label: t, snip: snip, created: Date.now() / 1000 }]);
            win.say(qsTr("Bookmarked"));
        }
        win.marksRev++;
        win.persist();
    }
    function toggleMarkPage(n) {
        var had = win.isMarkedPage(n);
        if (had) win.marks = win.marks.filter(function (m) { return m.page !== n; });
        else win.marks = win.marks.concat([{ page: n, label: qsTr("Page %1").arg(n), created: Date.now() / 1000 }]);
        win.marksRev++;
        win.persist();
    }
    function goMark(m) {
        win.pushHistory();
        if (win.isPdf) win.goPage(m.page, false); else flowView.go(m.ch, m.off || 0);
    }
    function removeMark(m) {
        win.marks = win.marks.filter(function (x) { return !(x.page === m.page && x.ch === m.ch && x.off === m.off && x.label === m.label); });
        win.marksRev++;
        win.persist();
        win.say(qsTr("Bookmark removed"));
    }
    property var renaming: null
    function askRenameMark(m) { win.renaming = m; win.sheetText = m.label || ""; win.sheet = "rename"; }
    function finishRename(t) {
        var m = win.renaming;
        if (!m) return;
        win.marks = win.marks.map(function (x) {
            return (x.page === m.page && x.ch === m.ch && x.off === m.off && x.label === m.label) ? Object.assign({}, x, { label: t.length ? t : x.label }) : x;
        });
        win.marksRev++;
        win.persist();
    }

    // ══ HIGHLIGHTS & NOTES ═════════════════════════════════════════════════════════════════════
    readonly property bool hasSel: win.isPdf ? pdfView.hasSel : (win.isBook && flowView.hasSel)
    readonly property string selText: win.isPdf ? pdfView.selText : flowView.selText
    function clearSel() { pdfView.clearSel(); flowView.clearSel(); win.selBarOn = false; }
    function newId() { return "h" + Date.now().toString(36) + Math.floor(Math.random() * 1e4).toString(36); }
    function addHighlight(color) {
        if (!win.hasSel) return null;
        var h = { id: win.newId(), color: color || win.lastColor, note: "", text: win.selText, created: Date.now() / 1000 };
        if (win.isPdf) {
            var r = pdfView.selRange;
            h.page = pdfView.sel.page; h.w0 = r[0]; h.w1 = r[1];
            h.rects = pdfView.rectsOf(h.page, r[0], r[1]);
            h.where = qsTr("Page %1").arg(h.page);
        } else {
            var sr = flowView.selRange(), rr = flowView.wordRange(sr[0], sr[1]);
            h.ch = flowView.ch; h.start = rr[0]; h.end = rr[1];
            if (rr[2].trim().length) h.text = rr[2].trim();
            h.where = ((win.chapters[h.ch] || {}).title || "") + "  ·  " + Math.round(win.progress * 100) + "%";
        }
        win.highlights = win.highlights.concat([h]);
        win.lastColor = h.color;
        win.hlRev++;
        win.clearSel();
        win.persist();
        win.say(qsTr("Highlighted"));
        return h;
    }
    function updateHighlight(h, change) {
        win.highlights = win.highlights.map(function (x) { return x.id === h.id ? Object.assign({}, x, change) : x; });
        win.hlRev++;
        win.persist();
    }
    function removeHighlight(h) {
        win.highlights = win.highlights.filter(function (x) { return x.id !== h.id; });
        win.hlRev++;
        win.persist();
        win.say(qsTr("Highlight removed"));
    }
    function goHighlight(h) {
        win.pushHistory();
        if (win.isPdf) { win.page = h.page; pdfView.reveal(h.page, (h.rects || [[0, 0, 0, 0]])[0]); }
        else flowView.go(h.ch, h.start || 0);
    }
    function notesShown(filter, rev) {
        var hs = win.highlights.filter(function (h) { return !filter || h.color === filter; });
        hs.sort(function (a, b) { return win.isPdf ? (a.page - b.page) || (a.w0 - b.w0) : (a.ch - b.ch) || (a.start - b.start); });
        return hs;
    }
    function highlightMenu(h, gx, gy) {
        var colours = Pal.markOrder.map(function (c) {
            return { label: Pal.marks[c].label, check: h.color === c, action: function () { win.updateHighlight(h, { color: c }); win.lastColor = c; } };
        });
        win.menuAt(gx, gy, qsTr("Highlight"), [
            { label: h.note && h.note.length ? qsTr("Edit note…") : qsTr("Add a note…"), icon: "note", action: function () { win.openNote(h); } },
            { label: qsTr("Colour"), icon: "brush", items: colours },
            { label: qsTr("Copy text"), icon: "clip", action: function () { win.copyText(h.text); win.say(qsTr("Copied")); } },
            { label: qsTr("Go to highlight"), icon: "next", action: function () { win.goHighlight(h); } },
            { separator: true },
            { label: qsTr("Remove highlight"), icon: "trash", danger: true, action: function () { win.removeHighlight(h); } }
        ]);
    }
    property var noting: null
    function openNote(h) { win.noting = h; win.sheetText = h.note || ""; win.sheet = "note"; }
    function noteFromSelection() {
        var h = win.addHighlight(win.lastColor);
        if (h) win.openNote(h);
    }
    function copyNotes() {
        notesProc.then = "copy";
        win.persistNow();
        notesProc.command = ["python3", win.io(), "notes", win.docPath];
        notesTimer.restart();
    }
    function exportNotes(saveAs) {
        win.persistNow();
        if (saveAs) {
            var name = (win.docTitle || "Book").replace(/[\/\\:*?"<>|]+/g, " ").trim() + " — notes.md";
            exportProc.stage = "pick";
            exportProc.command = ["python3", win.io(), "picksave", name];
        } else {
            exportProc.stage = "write";
            exportProc.command = ["python3", win.io(), "export", win.docPath, "-"];
        }
        exportProc.running = false;
        exportProc.running = true;
    }
    Timer { id: notesTimer; interval: 250; onTriggered: { notesProc.running = false; notesProc.running = true; } }
    Process {
        id: notesProc
        property string then: "copy"
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.ok) { win.copyText(j.markdown); win.say(qsTr("Copied the notes as Markdown")); }
                } catch (e) { }
            }
        }
    }
    Process {
        id: exportProc
        property string stage: "write"
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false }; }
                if (exportProc.stage === "pick") {
                    if (!j.ok || !j.path) { if (j.error) win.say(j.error); return; }
                    exportProc.stage = "write";
                    exportProc.command = ["python3", win.io(), "export", win.docPath, j.path];
                    exportAgain.restart();
                    return;
                }
                win.say(j.ok ? qsTr("Notes saved to %1").arg(j.dest) : (j.error || qsTr("The notes could not be saved.")));
            }
        }
    }
    Timer { id: exportAgain; interval: 300; onTriggered: { exportProc.running = false; exportProc.running = true; } }

    // ══ FIND ═══════════════════════════════════════════════════════════════════════════════════
    function openFind() {
        if (!win.hasDoc) return;
        win.findOn = true;
        if (win.hasSel && win.selText.length < 80) { findField.text = win.selText.replace(/\s+/g, " "); win.findQuery = findField.text; }
        Qt.callLater(function () { findField.focusField(); findField.inputItem.selectAll(); if (win.findQuery.trim().length > 1) win.runFind(); });
    }
    function closeFind() {
        win.findOn = false;
        win.findHits = [];
        win.findAt = -1;
        win.lastQuery = "";
        if (win.sidePage === "find") win.sidePage = "toc";
        win.takeKeys();
    }
    function runFind() {
        var q = win.findQuery.trim();
        if (!win.hasDoc || !q.length) return;
        win.findBusy = true;
        findProc.command = ["python3", win.io(), "find", win.docPath, q, win.findCase ? "1" : "0"];
        findProc.running = false;
        findProc.running = true;
    }
    Timer { id: findLive; interval: 380; onTriggered: if (win.findQuery.trim().length >= 2) win.runFind() }
    function findNext(dir) {
        if (win.findHits.length && win.lastQuery === win.findQuery.trim()) win.jumpHit(dir);
        else win.runFind();
    }
    function jumpHit(dir) {
        if (!win.findHits.length) return;
        var n = win.findHits.length;
        win.jumpHitTo(((win.findAt < 0 ? (dir > 0 ? -1 : 0) : win.findAt) + dir + n) % n);
    }
    function jumpHitTo(i) {
        if (i < 0 || i >= win.findHits.length) return;
        win.findAt = i;
        var h = win.findHits[i];
        if (win.isPdf) { win.page = h.page; pdfView.reveal(h.page, (h.rects || [[0, 0, 0, 0]])[0]); }
        else flowView.go(h.ch, 0, { nth: h.nth });
    }
    // the first match after where you are reading
    function firstHitFromHere() {
        for (var i = 0; i < win.findHits.length; i++) {
            var h = win.findHits[i];
            if (win.isPdf ? h.page >= win.page : (h.ch > flowView.ch || (h.ch === flowView.ch && h.frac >= flowView.chFrac - 0.001))) return i;
        }
        return 0;
    }
    // look in the words as they are, then escape each piece: a search for "lt" must not cut an "&lt;" in two
    function markSnip(s) {
        s = String(s || "");
        var q = win.lastQuery, m = q.length ? new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i").exec(s) : null;
        if (!m) return win.esc(s);
        return win.esc(s.substring(0, m.index)) + "<b>" + win.esc(m[0]) + "</b>" + win.esc(s.substring(m.index + m[0].length));
    }
    Process {
        id: findProc
        environment: ({ READER_PW: win.pw })
        stdout: StdioCollector {
            onStreamFinished: {
                win.findBusy = false;
                // a search stopped on purpose (find bar closed, a newer query) ends with no output: say nothing
                if (!win.findOn || !String(this.text).trim().length) return;
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, hits: [] }; }
                win.findHits = j.hits || [];
                win.lastQuery = String(j.query || win.findQuery.trim());
                win.findAt = -1;
                if (!j.ok) { win.say(j.error || qsTr("The search did not work.")); return; }
                if (!win.findHits.length) { win.say(qsTr("No matches for “%1”").arg(win.lastQuery)); return; }
                if (win.sidebar && win.sidePage !== "find") win.sidePage = "find";
                win.pushHistory();
                win.jumpHitTo(win.firstHitFromHere());
            }
        }
    }
    readonly property string findCount: !win.findOn ? "" : win.findBusy ? qsTr("…")
        : win.findHits.length ? qsTr("%1 of %2").arg(win.findAt + 1).arg(win.findHits.length >= 2000 ? "2000+" : win.findHits.length)
        : (win.lastQuery.length ? qsTr("None") : "")

    // ══ LIBRARY ════════════════════════════════════════════════════════════════════════════════
    function loadShelf() { shelfProc.running = false; shelfProc.running = true; }
    Process {
        id: shelfProc
        command: ["python3", win.io(), "shelf"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    if (!j.ok) return;
                    win.books = j.books || [];
                    win.folders = j.folders || [];
                    var need = win.books.filter(function (b) { return !b.cover && !b.missing && (b.kind === "pdf" || b.kind === "epub"); })
                                        .map(function (b) { return b.path; });
                    if (need.length) { coverProc.command = ["python3", win.io(), "covers"].concat(need.slice(0, 40)); coverProc.running = false; coverProc.running = true; }
                    if (win.shelfCur >= win.booksShown.length) win.shelfCur = win.booksShown.length - 1;
                } catch (e) { }
            }
        }
    }
    Process {
        id: coverProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text)), c = j.covers || {};
                    win.books = win.books.map(function (b) { return c[b.path] ? Object.assign({}, b, { cover: c[b.path] }) : b; });
                    win.coverRev++;
                } catch (e) { }
            }
        }
    }
    function bookIn(b, f) {
        switch (f) {
        case "reading": return !b.finished && b.progress > 0.001;
        case "new": return !b.finished && b.progress <= 0.001;
        case "finished": return !!b.finished;
        case "pdf": return b.kind === "pdf";
        case "epub": return b.kind === "epub";
        case "text": return b.kind === "txt" || b.kind === "md";
        case "notes": return b.notes > 0 || b.marks > 0;
        }
        if (f.indexOf("folder:") === 0) return b.folder === f.substring(7) || String(b.path).indexOf(f.substring(7) + "/") === 0;
        return true;
    }
    function countIn(f) { var n = 0; for (var i = 0; i < win.books.length; i++) if (win.bookIn(win.books[i], f)) n++; return n; }
    readonly property var booksShown: {
        var q = win.shelfQuery.trim().toLowerCase(), f = win.shelfFilter;
        var out = win.books.filter(function (b) {
            if (!win.bookIn(b, f)) return false;
            if (!q.length) return true;
            // title, author and the file's own name (not the folders above it, which every book shares)
            return (String(b.title) + " " + String(b.author) + " " + String(b.path).split("/").pop()).toLowerCase().indexOf(q) >= 0;
        });
        var s = win.shelfSort;
        out.sort(function (a, b) {
            if (s === "title") return String(a.title).localeCompare(String(b.title));
            if (s === "author") return String(a.author || "~").localeCompare(String(b.author || "~")) || String(a.title).localeCompare(String(b.title));
            if (s === "progress") return (b.progress - a.progress) || (b.seen - a.seen);
            if (s === "added") return (b.added || 0) - (a.added || 0);
            return (b.seen - a.seen) || ((b.added || 0) - (a.added || 0));
        });
        return out;
    }
    readonly property var shelfStats: {
        var hl = 0, mk = 0, wr = 0;
        for (var i = 0; i < win.books.length; i++) {
            var b = win.books[i];
            hl += b.notes || 0; mk += b.marks || 0;
            wr += (b.words || (b.pages || 0) * 280) * Math.min(1, b.progress || 0);
        }
        var fmt = wr >= 1e6 ? (wr / 1e6).toFixed(1) + "M" : wr >= 1000 ? Math.round(wr / 1000) + "k" : String(Math.round(wr));
        return [{ label: qsTr("Books"), value: String(win.books.length), tappable: true },
                { label: qsTr("Reading"), value: String(win.countIn("reading")), tappable: true, meter: win.books.length ? win.countIn("reading") / win.books.length : -1 },
                { label: qsTr("Finished"), value: String(win.countIn("finished")), tappable: true, meter: win.books.length ? win.countIn("finished") / win.books.length : -1 },
                { label: qsTr("Highlights"), value: String(hl), tappable: true },
                { label: qsTr("Bookmarks"), value: String(mk), tappable: true },
                { label: qsTr("Words read"), value: fmt, tappable: true }];
    }
    readonly property var heroBook: {
        var best = null;
        for (var i = 0; i < win.books.length; i++) {
            var b = win.books[i];
            if (b.missing || b.finished || !b.seen) continue;
            if (!best || b.seen > best.seen) best = b;
        }
        return best;
    }
    function openBook(b) {
        if (!b) return;
        if (b.missing) { win.say(qsTr("“%1” is not where it was. It may have been moved or deleted.").arg(b.title)); return; }
        win.openPath(b.path);
    }
    function toLibrary() {
        if (win.mode === "shelf") return;
        win.persistNow();
        win.clearSel();
        win.lookOpen = false;
        win.mode = "shelf";
        refreshT.restart();
        Qt.callLater(win.takeKeys);
    }
    Timer { id: refreshT; interval: 400; onTriggered: win.loadShelf() }
    function bookMenu(b, gx, gy) {
        var rows = [
            { label: qsTr("Open"), icon: "book", hint: "Enter", action: function () { win.openBook(b); } },
            { separator: true },
            { label: b.finished ? qsTr("Mark as not finished") : qsTr("Mark as finished"), icon: "check",
              action: function () { win.markBook(b, b.finished ? "reading" : "finished"); } },
            { label: qsTr("Start again from the beginning"), icon: "refresh", enabled: b.progress > 0.001 || b.finished,
              action: function () { win.markBook(b, "unread"); } },
            { separator: true },
            { label: qsTr("Show in Files"), icon: "folder", cmd: win.actCmd("open-folder", b.path) },
            { label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", b.path) },
            { label: qsTr("Properties"), icon: "info", hint: "Ctrl+I", action: function () { win.infoFor = b; win.sheet = "info"; } },
            { separator: true },
            { label: qsTr("Remove from library…"), icon: "x", hint: "Del", action: function () { win.askForget(b); } }
        ];
        win.menuAt(gx, gy, b.title, rows);
    }
    function markBook(b, what) {
        Quickshell.execDetached(["python3", win.io(), "mark", b.path, what]);
        win.say(what === "finished" ? qsTr("Marked “%1” as finished").arg(b.title) : what === "unread" ? qsTr("“%1” starts from the beginning again").arg(b.title) : qsTr("“%1” is back in Reading").arg(b.title));
        refreshT.restart();
    }
    property var forgetting: null
    function askForget(b) { win.forgetting = b; win.sheet = "forget"; }
    function doForget() {
        var b = win.forgetting;
        if (!b) return;
        Quickshell.execDetached(["python3", win.io(), "forget", b.path]);
        win.books = win.books.filter(function (x) { return x.path !== b.path; });
        win.say(qsTr("Removed “%1” from the library. The file was not touched.").arg(b.title));
        win.forgetting = null;
    }
    function addFolder() { folderProc.stage = "pick"; folderProc.command = ["python3", win.io(), "pickdir"]; folderProc.running = false; folderProc.running = true; }
    function addFolderPath(p) { folderProc.stage = "add"; folderProc.command = ["python3", win.io(), "addfolder", p]; folderProc.running = false; folderProc.running = true; }
    function removeFolder(p) {
        Quickshell.execDetached(["python3", win.io(), "rmfolder", p]);
        win.folders = win.folders.filter(function (f) { return f !== p; });
        if (win.shelfFilter === "folder:" + p) win.shelfFilter = "all";
        refreshT.restart();
        win.say(qsTr("The folder is no longer in the library. Its files were not touched."));
    }
    Process {
        id: folderProc
        property string stage: "pick"
        stdout: StdioCollector {
            onStreamFinished: {
                var j = {};
                try { j = JSON.parse(String(this.text)); } catch (e) { return; }
                if (folderProc.stage === "pick") { if (j.ok && j.path) Qt.callLater(function () { win.addFolderPath(j.path); }); else if (j.error) win.say(j.error); return; }
                if (j.ok) { win.say(qsTr("Folder added to the library")); win.loadShelf(); }
                else win.say(j.error || qsTr("That folder could not be added."));
            }
        }
    }
    function dropped(urls) {
        var files = [], dirs = [];
        for (var i = 0; i < urls.length; i++) {
            var u = String(urls[i]);
            if (u.indexOf("file://") !== 0) continue;
            var p = decodeURIComponent(u.substring(7));
            if (/\.(pdf|epub|txt|text|md|markdown|mdown|mkd)$/i.test(p)) files.push(p);
            else if (!/\.[A-Za-z0-9]{1,5}$/.test(p)) dirs.push(p);
        }
        if (files.length === 1 && !dirs.length) { win.openPath(files[0]); return true; }
        if (files.length) {
            Quickshell.execDetached(["python3", win.io(), "add"].concat(files));
            win.say(qsTr("Added %1 to the library").arg(files.length === 1 ? qsTr("1 book") : qsTr("%1 books").arg(files.length)));
            win.toLibrary();
            refreshT.restart();
        }
        for (var k = 0; k < dirs.length; k++) win.addFolderPath(dirs[k]);
        if (!files.length && !dirs.length) win.say(qsTr("Reader opens PDF, EPUB, text and Markdown files."));
        return files.length + dirs.length > 0;
    }

    // ══ MENUS ══════════════════════════════════════════════════════════════════════════════════
    function recentRows() {
        var r = win.books.filter(function (b) { return b.seen > 0 && !b.missing; }).sort(function (a, b) { return b.seen - a.seen; }).slice(0, 8);
        return r.map(function (b) { return { label: b.title, icon: b.kind === "pdf" ? "note" : "book", action: function () { win.openBook(b); } }; });
    }
    function moreMenu(gx, gy) { win.menuAt(gx, gy, qsTr("Reader"), win.moreRows()); }
    function moreRows() {
        var rows = [
            { label: qsTr("Open…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pick(); } },
            { label: qsTr("Open recent"), icon: "clock", items: win.recentRows(), enabled: win.recentRows().length > 0 },
            { label: qsTr("Library"), icon: "book", hint: "Ctrl+L", action: function () { win.toLibrary(); }, enabled: win.mode === "read" }
        ];
        if (win.mode === "read") {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Back"), icon: "prev", hint: "Alt+←", enabled: win.canBack, action: function () { win.goBack(); } });
            rows.push({ label: qsTr("Forward"), icon: "next", hint: "Alt+→", enabled: win.canFwd, action: function () { win.goForward(); } });
            rows.push({ label: win.isPdf ? qsTr("Go to page…") : qsTr("Go to a place…"), icon: "search", hint: "Ctrl+G", action: function () { win.focusGoto(); } });
            rows.push({ separator: true });
            rows.push({ label: qsTr("Copy all notes"), icon: "clip", enabled: win.highlights.length + win.marks.length > 0, action: function () { win.copyNotes(); } });
            rows.push({ label: qsTr("Export notes…"), icon: "dl", enabled: win.highlights.length + win.marks.length > 0, action: function () { win.exportNotes(true); } });
            if (win.isPdf) {
                rows.push({ label: qsTr("Copy this page's text"), icon: "clip", action: function () { win.copyPageText(win.page); } });
                rows.push({ label: qsTr("Rotate left"), icon: "refresh", hint: "Shift+R", action: function () { win.rotate(-90); } });
                rows.push({ label: qsTr("Rotate right"), icon: "refresh", hint: "R", action: function () { win.rotate(90); } });
            }
            rows.push({ separator: true });
            rows.push({ label: win.fullscreen ? qsTr("Leave full screen") : qsTr("Full screen"), icon: "display", hint: "F11", action: function () { win.goFullscreen(!win.fullscreen); } });
            rows.push({ label: qsTr("Print…"), icon: "printer", hint: "Ctrl+P", enabled: win.docKind !== "epub", action: function () { win.printDoc(); } });
            rows.push({ label: qsTr("Properties"), icon: "info", hint: "Ctrl+I", action: function () { win.infoFor = null; win.sheet = "info"; } });
            rows.push({ label: qsTr("Show in Files"), icon: "folder", cmd: win.actCmd("open-folder", win.docPath) });
        } else {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Add a folder to the library…"), icon: "plus", action: function () { win.addFolder(); } });
            rows.push({ label: qsTr("Refresh the library"), icon: "refresh", hint: "F5", action: function () { win.loadShelf(); } });
        }
        return rows;
    }
    function pageMenu(n, gx, gy, info) {
        var rows = [];
        if (info.inSel && pdfView.hasSel) rows = win.selectionRows();
        else if (info.highlight) { win.highlightMenu(info.highlight, gx, gy); return; }
        else {
            rows.push({ label: qsTr("Select all on this page"), icon: "list", hint: "Ctrl+A", action: function () { pdfView.selectPage(n); } });
            rows.push({ label: qsTr("Copy this page's text"), icon: "clip", action: function () { win.copyPageText(n); } });
            rows.push({ label: win.isMarkedPage(n) ? qsTr("Remove bookmark") : qsTr("Bookmark this page"), icon: "star", hint: "Ctrl+B", action: function () { win.toggleMarkPage(n); } });
        }
        win.addCommonRows(rows);
        win.menuAt(gx, gy, win.docTitle, rows);
    }
    function flowMenu(gx, gy, info) {
        var rows = [];
        if (info.inSel && flowView.hasSel) rows = win.selectionRows();
        else if (info.highlight) { win.highlightMenu(info.highlight, gx, gy); return; }
        else {
            if (info.link && info.link.length && String(info.link).indexOf("nyx:") !== 0)
                rows.push({ label: qsTr("Copy link"), icon: "share", action: function () { win.copyText(info.link); win.say(qsTr("Link copied")); } });
            rows.push({ label: qsTr("Select all in this chapter"), icon: "list", hint: "Ctrl+A", action: function () { flowView.selectAll(); } });
            rows.push({ label: win.markedHere ? qsTr("Remove bookmark") : qsTr("Bookmark this place"), icon: "star", hint: "Ctrl+B", action: function () { win.toggleMark(); } });
        }
        win.addCommonRows(rows);
        win.menuAt(gx, gy, win.docTitle, rows);
    }
    function selectionRows() {
        var t = win.selText;
        var colours = Pal.markOrder.map(function (c) { return { label: Pal.marks[c].label, action: function () { win.addHighlight(c); } }; });
        return [
            { label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(t); win.say(qsTr("Copied")); } },
            { label: qsTr("Highlight"), icon: "pen", hint: "Ctrl+H", action: function () { win.addHighlight(win.lastColor); } },
            { label: qsTr("Highlight in"), icon: "brush", items: colours },
            { label: qsTr("Add a note…"), icon: "note", hint: "N", action: function () { win.noteFromSelection(); } },
            { label: qsTr("Find “%1”").arg(t.length > 24 ? t.substring(0, 23) + "…" : t), icon: "search",
              action: function () { win.findOn = true; findField.text = t.replace(/\s+/g, " "); win.findQuery = findField.text; win.runFind(); } }
        ];
    }
    function addCommonRows(rows) {
        rows.push({ separator: true });
        rows.push({ label: qsTr("Back"), icon: "prev", hint: "Alt+←", enabled: win.canBack, action: function () { win.goBack(); } });
        rows.push({ label: win.fullscreen ? qsTr("Leave full screen") : qsTr("Full screen"), icon: "display", hint: "F11", action: function () { win.goFullscreen(!win.fullscreen); } });
        rows.push({ label: qsTr("Properties"), icon: "info", hint: "Ctrl+I", action: function () { win.infoFor = null; win.sheet = "info"; } });
    }
    function deskMenu(gx, gy) {
        var rows = [];
        if (win.isPdf) {
            rows.push({ label: qsTr("Copy this page's text"), icon: "clip", action: function () { win.copyPageText(win.page); } });
            rows.push({ label: win.isMarkedPage(win.page) ? qsTr("Remove bookmark") : qsTr("Bookmark this page"), icon: "star", hint: "Ctrl+B", action: function () { win.toggleMarkPage(win.page); } });
            rows.push({ label: qsTr("Layout"), icon: "layers", items: [
                { label: qsTr("Continuous"), check: win.pdfLayout === "scroll", action: function () { win.setPref("pdfLayout", "scroll"); } },
                { label: qsTr("Single page"), check: win.pdfLayout === "single", action: function () { win.setPref("pdfLayout", "single"); } },
                { label: qsTr("Two pages"), check: win.pdfLayout === "spread", action: function () { win.setPref("pdfLayout", "spread"); } }] });
            rows.push({ label: qsTr("Zoom"), icon: "zoom", items: [
                { label: qsTr("Fit width"), check: win.zoom === "width", action: function () { win.setZoom("width"); } },
                { label: qsTr("Fit page"), check: win.zoom === "page", action: function () { win.setZoom("page"); } },
                { label: qsTr("Actual size"), action: function () { win.setZoomMul(1 / Math.max(0.05, pdfView.fitWidthScale)); } }] });
        } else {
            rows.push({ label: win.markedHere ? qsTr("Remove bookmark") : qsTr("Bookmark this place"), icon: "star", hint: "Ctrl+B", action: function () { win.toggleMark(); } });
        }
        rows.push({ label: win.isPdf ? qsTr("Go to page…") : qsTr("Go to a place…"), icon: "search", hint: "Ctrl+G", action: function () { win.focusGoto(); } });
        win.addCommonRows(rows);
        win.menuAt(gx, gy, win.docTitle, rows);
    }
    function shelfMenu(gx, gy) {
        var sorts = [["recent", qsTr("Recent")], ["title", qsTr("Title")], ["author", qsTr("Author")], ["progress", qsTr("Progress")], ["added", qsTr("Added")]];
        win.menuAt(gx, gy, qsTr("Library"), [
            { label: qsTr("Open…"), icon: "folder", hint: "Ctrl+O", action: function () { win.pick(); } },
            { label: qsTr("Add a folder…"), icon: "plus", action: function () { win.addFolder(); } },
            { separator: true },
            { label: qsTr("View"), icon: "grid", items: [
                { label: qsTr("Covers"), check: win.shelfView === "grid", action: function () { win.setPref("shelfView", "grid"); } },
                { label: qsTr("List"), check: win.shelfView === "list", action: function () { win.setPref("shelfView", "list"); } }] },
            { label: qsTr("Sort by"), icon: "filter", items: sorts.map(function (s) { return { label: s[1], check: win.shelfSort === s[0], action: function () { win.setPref("shelfSort", s[0]); } }; }) },
            { label: qsTr("Refresh"), icon: "refresh", hint: "F5", action: function () { win.loadShelf(); } }
        ]);
    }
    function focusGoto() {
        if (win.mode !== "read") return;
        gotoField.focusField();
        gotoField.inputItem.selectAll();
    }
    function gotoText(t) {
        var s = String(t).trim();
        if (win.isPdf) {
            var n = parseInt(s);
            if (!isNaN(n)) win.goPage(n, true);
            gotoField.text = String(win.page);
        } else {
            var p = parseFloat(s.replace("%", ""));
            if (!isNaN(p)) { win.pushHistory(); win.goPercent(p / 100); }
            gotoField.text = Math.round(win.progress * 100) + "%";
        }
        win.takeKeys();
    }
    function chapterAt(f) {
        var target = f * win.totalChars;
        for (var i = win.chapters.length - 1; i >= 0; i--) if ((win.chStart[i] || 0) <= target) return i;
        return 0;
    }
    function goPercent(f) {
        f = Math.max(0, Math.min(1, f));
        if (win.isPdf) { win.goPage(Math.round(1 + f * (win.pages - 1)), false); return; }
        var target = f * win.totalChars;
        for (var i = win.chapters.length - 1; i >= 0; i--) {
            if ((win.chStart[i] || 0) <= target) {
                var c = win.chapters[i].chars || 1;
                flowView.go(i, Math.round(Math.max(0, target - win.chStart[i]) / c * c));
                return;
            }
        }
    }

    // ══ KEYS ═══════════════════════════════════════════════════════════════════════════════════
    function onKey(key, mods, text) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0, alt = (mods & Qt.AltModifier) !== 0;
        if (win.sheet.length) return false;
        if (findField.editing || gotoField.editing || shelfSearch.editing) {
            if (key === Qt.Key_Escape) {
                if (findField.editing) win.closeFind();
                else if (shelfSearch.editing) { if (shelfSearch.text.length) { shelfSearch.text = ""; win.shelfQuery = ""; } else win.takeKeys(); }
                else { win.takeKeys(); }
                return true;
            }
            if (key === Qt.Key_F3) { win.findNext(shift ? -1 : 1); return true; }
            if (findField.editing && (key === Qt.Key_Return || key === Qt.Key_Enter)) { win.findNext(shift ? -1 : 1); return true; }
            if (shelfSearch.editing && (key === Qt.Key_Down)) { win.takeKeys(); if (win.shelfCur < 0) win.shelfCur = 0; return true; }
            return false;
        }
        // everywhere
        if (ctrl && key === Qt.Key_O) { win.pick(); return true; }
        if (key === Qt.Key_F11 || (!ctrl && !alt && key === Qt.Key_F && win.mode === "read")) { win.goFullscreen(!win.fullscreen); return true; }
        if (ctrl && key === Qt.Key_L) { win.toLibrary(); return true; }
        if (key === Qt.Key_Menu || (shift && key === Qt.Key_F10)) {
            if (win.mode === "shelf" && win.booksShown[win.shelfCur]) win.bookMenu(win.booksShown[win.shelfCur], stage.width / 2, stage.height / 3);
            else win.moreMenu(stage.width / 2, stage.height / 3);
            return true;
        }
        if (win.mode === "shelf") return win.shelfKey(key, mods, text);
        // reading
        if (alt && key === Qt.Key_Left) { win.goBack(); return true; }
        if (alt && key === Qt.Key_Right) { win.goForward(); return true; }
        if (alt) return false;
        switch (key) {
        case Qt.Key_Left:
        case Qt.Key_PageUp:
            win.pageStep(-1); return true;
        case Qt.Key_Right:
        case Qt.Key_PageDown:
            win.pageStep(1); return true;
        case Qt.Key_Up:
            if (win.isPdf) pdfView.scrollBy(-80); else if (flowView.paged) flowView.prev(); else flowView.scrollBy(-80);
            return true;
        case Qt.Key_Down:
            if (win.isPdf) pdfView.scrollBy(80); else if (flowView.paged) flowView.next(); else flowView.scrollBy(80);
            return true;
        case Qt.Key_Space:
            if (win.isPdf) pdfView.scrollBy((shift ? -1 : 1) * Math.max(80, stage.height - 60));
            else if (shift) flowView.prev(); else flowView.next();
            return true;
        case Qt.Key_Home:
            if (win.isPdf) win.goPage(1, true); else if (ctrl) { win.pushHistory(); flowView.go(0, 0); } else flowView.home();
            return true;
        case Qt.Key_End:
            if (win.isPdf) win.goPage(win.pages, true); else if (ctrl) { win.pushHistory(); flowView.go(win.chapters.length - 1, 0, { end: true }); } else flowView.end();
            return true;
        case Qt.Key_Plus:
        case Qt.Key_Equal:
            if (ctrl) { win.zoomStep(1); return true; } return false;
        case Qt.Key_Minus:
            if (ctrl) { win.zoomStep(-1); return true; } return false;
        case Qt.Key_0:
            if (ctrl) { if (win.isPdf) win.setZoom("width"); else win.setPref("size", 19); return true; } return false;
        case Qt.Key_1:
        case Qt.Key_2:
        case Qt.Key_3:
            if (!ctrl) return false;
            var lay = key === Qt.Key_1 ? "scroll" : key === Qt.Key_2 ? (win.isPdf ? "single" : "paged") : "spread";
            win.setPref(win.isPdf ? "pdfLayout" : "layout", lay);
            return true;
        case Qt.Key_F:
            if (ctrl) { win.openFind(); return true; } return false;
        case Qt.Key_F3:
            win.findNext(shift ? -1 : 1); return true;
        case Qt.Key_G:
            if (ctrl) { win.focusGoto(); return true; } return false;
        case Qt.Key_F9:
            win.sidebar = !win.sidebar; win.setPref("sidebar", win.sidebar); return true;
        case Qt.Key_P:
            if (ctrl) { win.printDoc(); return true; } return false;
        case Qt.Key_I:
            if (ctrl) { win.infoFor = null; win.sheet = "info"; return true; } return false;
        case Qt.Key_R:
            if (ctrl || !win.isPdf) return false;
            win.rotate(shift ? -90 : 90); return true;
        case Qt.Key_B:
        case Qt.Key_D:
            if (ctrl) { win.toggleMark(); return true; } return false;
        case Qt.Key_H:
            if (ctrl && win.hasSel) { win.addHighlight(win.lastColor); return true; } return false;
        case Qt.Key_N:
            if (!ctrl && win.hasSel) { win.noteFromSelection(); return true; } return false;
        case Qt.Key_A:
            if (ctrl) { if (win.isPdf) pdfView.selectPage(win.page); else flowView.selectAll(); return true; } return false;
        case Qt.Key_C:
            if (!ctrl) return false;
            if (win.hasSel) { win.copyText(win.selText); win.say(qsTr("Copied")); return true; }
            return win.isPdf ? win.copyPageText(win.page) : false;
        case Qt.Key_Escape:
            if (win.lookOpen) { win.lookOpen = false; return true; }
            if (win.hasSel || win.selBarOn) { win.clearSel(); return true; }
            if (win.findOn) { win.closeFind(); return true; }
            if (win.fullscreen) { win.goFullscreen(false); return true; }
            return false;                       // the window closes
        }
        return false;
    }
    function shelfKey(key, mods, text) {
        var n = win.booksShown.length, ctrl = (mods & Qt.ControlModifier) !== 0;
        var cols = shelf.columns;
        switch (key) {
        case Qt.Key_Left: win.shelfMove(-1); return true;
        case Qt.Key_Right: win.shelfMove(1); return true;
        case Qt.Key_Up: win.shelfMove(shelf.view === "grid" ? -cols : -1); return true;
        case Qt.Key_Down: win.shelfMove(shelf.view === "grid" ? cols : 1); return true;
        case Qt.Key_Home: win.shelfCur = n ? 0 : -1; shelf.ensureVisible(0); return true;
        case Qt.Key_End: win.shelfCur = n - 1; shelf.ensureVisible(n - 1); return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (win.booksShown[win.shelfCur]) win.openBook(win.booksShown[win.shelfCur]);
            else if (win.heroBook) win.openBook(win.heroBook);
            return true;
        case Qt.Key_Delete:
            if (win.booksShown[win.shelfCur]) win.askForget(win.booksShown[win.shelfCur]);
            return true;
        case Qt.Key_F:
            if (ctrl) { shelfSearch.focusField(); shelfSearch.inputItem.selectAll(); return true; } return false;
        case Qt.Key_I:
            if (ctrl && win.booksShown[win.shelfCur]) { win.infoFor = win.booksShown[win.shelfCur]; win.sheet = "info"; return true; } return false;
        case Qt.Key_F5:
            win.loadShelf(); return true;
        case Qt.Key_Escape:
            if (win.shelfQuery.length) { shelfSearch.text = ""; win.shelfQuery = ""; return true; }
            if (win.shelfCur >= 0) { win.shelfCur = -1; return true; }
            return false;
        }
        if (!ctrl && text && text.length === 1 && /[\w\d]/.test(text)) {
            // type to search the shelf: the first letter starts the search
            shelfSearch.text = text;
            win.shelfQuery = text;
            win.shelfCur = -1;
            shelfSearch.focusField();
            shelfSearch.inputItem.cursorPosition = shelfSearch.text.length;
            return true;
        }
        return false;
    }
    function shelfMove(d) {
        var n = win.booksShown.length;
        if (!n) return;
        win.shelfCur = win.shelfCur < 0 ? 0 : Math.max(0, Math.min(n - 1, win.shelfCur + d));
        shelf.ensureVisible(win.shelfCur);
    }

    // ══ LIFE ═══════════════════════════════════════════════════════════════════════════════════
    onOpenChanged: {
        if (open) {
            prefsProc.running = false; prefsProc.running = true;
            win.loadShelf();
            Qt.callLater(win.takeKeys);
        } else win.persistNow();
    }
    onVisibleChanged: if (visible) Qt.callLater(win.takeKeys)
    onPageChanged: { win.syncGoto(); win.persist(); }
    onProgressChanged: win.syncGoto()
    onDocKindChanged: Qt.callLater(win.syncGoto)

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "reader"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.readerOpen = true; return "reader"; }
        function at(path: string): string {
            Bus.readerOpen = true;
            win.openPath(path);
            Qt.callLater(win.takeKeys);
            return path;
        }
        function dismiss(): string { Bus.readerOpen = false; return "hidden"; }
        function formsave(): string { win.formSave(); return win.formEdits + " edits"; }
        function formstate(): string { return JSON.stringify({ hasForm: win.hasForm, mode: win.formMode, vals: win.formVals, look: win.docLook }); }
        function library(): string { Bus.readerOpen = true; win.toLibrary(); return "library"; }
        function printstate(): string { return prn.state(); }
        // ── scripting doors: read the reader, press a key by name, list a menu's rows ──
        function state(): string {
            return JSON.stringify({ open: Bus.readerOpen, mode: win.mode, doc: win.docPath, kind: win.docKind, page: win.page, pages: win.pages,
                                    chapter: flowView.ch, chapters: win.chapters.length, progress: Math.round(win.progress * 1000) / 1000,
                                    marks: win.marks.length, highlights: win.highlights.length, find: win.findHits.length,
                                    fullscreen: win.fullscreen, books: win.books.length, status: win.statusText });
        }
        function key(name: string, mods: string): string {
            var map = { "Right": Qt.Key_Right, "Left": Qt.Key_Left, "Up": Qt.Key_Up, "Down": Qt.Key_Down, "Home": Qt.Key_Home, "End": Qt.Key_End,
                        "F": Qt.Key_F, "Escape": Qt.Key_Escape, "C": Qt.Key_C, "B": Qt.Key_B, "Space": Qt.Key_Space, "Return": Qt.Key_Return,
                        "F9": Qt.Key_F9, "F11": Qt.Key_F11, "L": Qt.Key_L, "G": Qt.Key_G, "R": Qt.Key_R, "Plus": Qt.Key_Plus, "Minus": Qt.Key_Minus,
                        "PageDown": Qt.Key_PageDown, "PageUp": Qt.Key_PageUp, "A": Qt.Key_A, "H": Qt.Key_H };
            if (map[name] === undefined) return "unknown key";
            var m = (mods.indexOf("ctrl") >= 0 ? Qt.ControlModifier : 0) | (mods.indexOf("shift") >= 0 ? Qt.ShiftModifier : 0) | (mods.indexOf("alt") >= 0 ? Qt.AltModifier : 0);
            return win.onKey(map[name], m, "") ? "handled" : "not handled";
        }
        function menu(): string {
            var r = win.moreRows(), out = [];
            for (var i = 0; i < r.length; i++) if (r[i].enabled !== false) out.push(r[i].separator ? "|" : String(r[i].label) + (r[i].items ? " >" : ""));
            return out.join(" / ");
        }
    }

    // ══ VIEW ═══════════════════════════════════════════════════════════════════════════════════
    readonly property string statusText: win.flash.length ? win.flash
        : win.mode === "shelf" ? (win.books.length === 1 ? qsTr("1 book in the library") : qsTr("%1 books in the library").arg(win.books.length))
        : win.whereText

    component Tool: AppGhost {
        id: tool
        property string tip: ""
        property string keys: ""
        compact: true
        HoverHandler { id: toolHov }
        SetTooltip { mx: Theme.mx
            visible: toolHov.hovered && tool.tip.length > 0 && tipDelay.done
            side: "below"
            text: tool.tip
            kbd: tool.keys
            x: Math.min(0, tool.width / 2 - 16)
            y: tool.height + 6
            z: 100
        }
        Timer { id: tipDelay; property bool done: false; interval: 550; running: toolHov.hovered; onTriggered: done = true }
        Connections { target: toolHov; function onHoveredChanged() { if (!toolHov.hovered) tipDelay.done = false; } }
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: win.fullscreen ? 0 : Theme.s4
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }

        // ── the toolbar: library ──
        AppBar {
            visible: !win.fullscreen && win.mode === "shelf"
            Layout.fillWidth: true
            SetField {
                id: shelfSearch
                Layout.preferredWidth: 260
                placeholder: qsTr("Search the library")
                onEdited: function (t) { win.shelfQuery = t; win.shelfCur = -1; }
                onAccepted: { win.takeKeys(); if (win.booksShown.length) win.shelfCur = 0; }
            }
            AppDiv { }
            AppSeg {
                small: true
                options: [{ value: "recent", label: qsTr("Recent") }, { value: "title", label: qsTr("Title") },
                          { value: "author", label: qsTr("Author") }, { value: "progress", label: qsTr("Progress") },
                          { value: "added", label: qsTr("Added") }]
                value: win.shelfSort
                onSelected: function (v) { win.setPref("shelfSort", v); win.shelfCur = -1; }
            }
            trailing: [
                AppSeg {
                    small: true
                    options: [{ value: "grid", label: qsTr("Covers") }, { value: "list", label: qsTr("List") }]
                    value: win.shelfView
                    onSelected: function (v) { win.setPref("shelfView", v); }
                },
                AppDiv { },
                Tool { icon: "folder"; mark: qsTr("Open"); tip: qsTr("Open a document"); keys: "Ctrl+O"; onTapped: win.pick() },
                Tool { icon: "plus"; tip: qsTr("Add a folder to the library"); onTapped: win.addFolder() },
                Tool { id: moreShelf; icon: "more"; tip: qsTr("More"); onTapped: { var g = moreShelf.mapToItem(null, 0, moreShelf.height); win.moreMenu(g.x, g.y); } }
            ]
        }

        // ── the toolbar: reading ──
        AppBar {
            id: readBar
            visible: !win.fullscreen && win.mode === "read"
            Layout.fillWidth: true
            Tool { icon: "book"; mark: qsTr("Library"); tip: qsTr("Back to the library"); keys: "Ctrl+L"; onTapped: win.toLibrary() }
            Tool { icon: "list"; on: win.sidebar; tip: win.sidebar ? qsTr("Hide the sidebar") : qsTr("Show the sidebar"); keys: "F9"
                   onTapped: { win.sidebar = !win.sidebar; win.setPref("sidebar", win.sidebar); } }
            Tool { visible: win.canBack; icon: "prev"; mark: qsTr("Back"); tip: qsTr("Back to where you were"); keys: "Alt+←"; onTapped: win.goBack() }
            AppDiv { }
            Tool { icon: "up"; tip: win.isPdf ? qsTr("Previous page") : qsTr("Previous page"); keys: "←"; onTapped: win.pageStep(-1) }
            SetField {
                id: gotoField
                numeric: true
                Layout.preferredWidth: win.isPdf ? 58 : 64
                placeholder: "—"
                onAccepted: win.gotoText(gotoField.text)
                Component.onCompleted: gotoField.text = "1"
            }
            Text {
                visible: win.isPdf
                textFormat: Text.PlainText
                text: "/ " + win.pages
                color: Theme.swaTextSoft
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Tool { icon: "down"; tip: qsTr("Next page"); keys: "→"; onTapped: win.pageStep(1) }
            AppDiv { visible: win.isBook }
            Tool { visible: win.isBook; icon: "prev"; tip: qsTr("Previous chapter"); onTapped: { win.pushHistory(); flowView.go(Math.max(0, flowView.ch - 1), 0); } }
            Tool { visible: win.isBook; icon: "next"; tip: qsTr("Next chapter"); onTapped: { win.pushHistory(); flowView.go(Math.min(win.chapters.length - 1, flowView.ch + 1), 0); } }
            AppDiv { visible: win.isBook }
            Tool { visible: win.isBook; mark: "A−"; tip: qsTr("Smaller text"); keys: "Ctrl+−"; onTapped: win.zoomStep(-1) }
            Text {
                visible: win.isBook
                Layout.preferredWidth: 30
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: String(win.prefs.size || 19)
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Tool { visible: win.isBook; mark: "A+"; tip: qsTr("Larger text"); keys: "Ctrl+="; onTapped: win.zoomStep(1) }
            // T-0103, the measure beside the type size: how wide the column of text runs (a comfortable line is 60 to 75
            // characters). The same setting as "Width" in the Aa panel, in reach without opening it; shown when the bar has room.
            AppDiv { visible: measureLess.visible }
            Tool { id: measureLess; visible: win.isBook && keyHost.width >= 1080; mark: "\u203A\u2009\u2039"; tip: qsTr("Narrower column"); onTapped: win.measureStep(-1) }
            Text {
                visible: measureLess.visible
                Layout.preferredWidth: 44
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: win.measureText
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Tool { visible: measureLess.visible; mark: "\u2039\u2009\u203A"; tip: qsTr("Wider column"); onTapped: win.measureStep(1) }
            AppDiv { visible: win.isPdf }
            Tool { visible: win.isPdf; icon: "minus"; tip: qsTr("Zoom out"); keys: "Ctrl+−"; onTapped: win.zoomStep(-1) }
            Text {
                visible: win.isPdf
                Layout.preferredWidth: 44
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: Math.round(win.zoomPct) + "%"
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
                TapHandler { onTapped: win.setZoom(win.zoom === "width" ? "page" : "width") }
            }
            Tool { visible: win.isPdf; icon: "plus"; tip: qsTr("Zoom in"); keys: "Ctrl+="; onTapped: win.zoomStep(1) }
            AppSeg {
                visible: win.isPdf && readBar.width > 1020
                small: true
                options: [{ value: "width", label: qsTr("Width") }, { value: "page", label: qsTr("Page") }]
                value: win.zoom
                onSelected: function (v) { win.setZoom(v); }
            }
            trailing: [
                Tool { visible: win.hasForm; icon: "task"; mark: qsTr("Form"); on: win.formMode; tip: win.formMode ? qsTr("Stop filling the form") : qsTr("Fill in this form"); onTapped: win.formMode = !win.formMode },
                Tool { icon: "star"; on: win.markedHere; tip: win.markedHere ? qsTr("Remove the bookmark") : qsTr("Bookmark this place"); keys: "Ctrl+B"; onTapped: win.toggleMark() },
                Tool { icon: "pen"; tip: win.hasSel ? qsTr("Highlight the selection") : qsTr("Select text to highlight it"); keys: "Ctrl+H"
                       onTapped: { if (win.hasSel) win.addHighlight(win.lastColor); else { win.sidePage = "notes"; win.sidebar = true; win.say(qsTr("Select some text, then highlight it.")); } } },
                Tool { icon: "search"; on: win.findOn; tip: qsTr("Find in the document"); keys: "Ctrl+F"; onTapped: { if (win.findOn) win.closeFind(); else win.openFind(); } },
                Tool { id: lookBtn; icon: "type"; mark: qsTr("Aa"); on: win.lookOpen; tip: win.isPdf ? qsTr("Page tone, layout and zoom") : qsTr("Type, page colour and layout"); onTapped: win.lookOpen = !win.lookOpen },
                Tool { icon: "display"; on: win.fullscreen; tip: qsTr("Full screen reading"); keys: "F11"; onTapped: win.goFullscreen(!win.fullscreen) },
                Tool { id: moreRead; icon: "more"; tip: qsTr("More"); onTapped: { var g = moreRead.mapToItem(null, 0, moreRead.height); win.moreMenu(g.x, g.y); } }
            ]
        }

        // ── the find bar ──
        Item {
            visible: win.findOn && !win.fullscreen && win.mode === "read"
            Layout.fillWidth: true
            implicitHeight: findRow.implicitHeight + (findFrame.on ? findFrame.inset + Theme.s3 + Theme.s5 : 0)
        BoardFrame { id: findFrame; anchors.fill: parent; pool: false; title: qsTr("Find") }      // T-0218
        RowLayout {
            id: findRow
            anchors.left: parent.left; anchors.right: parent.right
            anchors.leftMargin: findFrame.on ? Theme.s5 : 0; anchors.rightMargin: anchors.leftMargin
            y: findFrame.on ? findFrame.inset + Theme.s3 : 0
            spacing: Theme.s3
            SetField {
                id: findField
                Layout.fillWidth: true
                placeholder: win.isPdf ? qsTr("Find in this document") : qsTr("Find in this book")
                onEdited: function (t) { win.findQuery = t; findLive.restart(); }
                onAccepted: win.findNext(1)
            }
            Text {
                Layout.preferredWidth: 72
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: win.findCount
                color: win.findHits.length || !win.lastQuery.length ? Theme.swaTextSoft : Theme.swaWarnMi
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Tool { icon: "type"; mark: qsTr("Match case"); on: win.findCase; tip: qsTr("Match upper and lower case"); onTapped: { win.findCase = !win.findCase; if (win.findQuery.trim().length) win.runFind(); } }
            Tool { icon: "up"; tip: qsTr("Previous match"); keys: "Shift+F3"; onTapped: win.findNext(-1) }
            Tool { icon: "down"; tip: qsTr("Next match"); keys: "F3"; onTapped: win.findNext(1) }
            Tool { icon: "x"; tip: qsTr("Close find"); keys: "Esc"; onTapped: win.closeFind() }
        }
        }

        // ── rail + stage ──
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // the library rail
            AppRail {
                visible: win.mode === "shelf" && !win.fullscreen
                Layout.fillHeight: true
                AppNav { cap: qsTr("Library") }
                AppNav { icon: "book"; label: qsTr("All books"); count: String(win.books.length); current: win.shelfFilter === "all"; onTapped: { win.shelfFilter = "all"; win.shelfCur = -1; } }
                AppNav { icon: "eye"; label: qsTr("Reading now"); count: String(win.countIn("reading")); current: win.shelfFilter === "reading"; onTapped: { win.shelfFilter = "reading"; win.shelfCur = -1; } }
                AppNav { icon: "star"; label: qsTr("Not started"); count: String(win.countIn("new")); current: win.shelfFilter === "new"; onTapped: { win.shelfFilter = "new"; win.shelfCur = -1; } }
                AppNav { icon: "check"; label: qsTr("Finished"); count: String(win.countIn("finished")); current: win.shelfFilter === "finished"; onTapped: { win.shelfFilter = "finished"; win.shelfCur = -1; } }
                AppNav { icon: "pen"; label: qsTr("With notes"); count: String(win.countIn("notes")); current: win.shelfFilter === "notes"; onTapped: { win.shelfFilter = "notes"; win.shelfCur = -1; } }
                AppNav { cap: qsTr("Formats") }
                AppNav { icon: "note"; label: qsTr("PDF"); count: String(win.countIn("pdf")); current: win.shelfFilter === "pdf"; onTapped: { win.shelfFilter = "pdf"; win.shelfCur = -1; } }
                AppNav { icon: "book"; label: qsTr("EPUB books"); count: String(win.countIn("epub")); current: win.shelfFilter === "epub"; onTapped: { win.shelfFilter = "epub"; win.shelfCur = -1; } }
                AppNav { icon: "type"; label: qsTr("Text & Markdown"); count: String(win.countIn("text")); current: win.shelfFilter === "text"; onTapped: { win.shelfFilter = "text"; win.shelfCur = -1; } }
                AppNav { cap: qsTr("Folders") }
                Repeater {
                    model: win.folders
                    delegate: AppNav {
                        id: fnav
                        required property var modelData
                        icon: "folder"
                        label: String(fnav.modelData).split("/").pop() || fnav.modelData
                        count: String(win.countIn("folder:" + fnav.modelData))
                        current: win.shelfFilter === "folder:" + fnav.modelData
                        onTapped: { win.shelfFilter = "folder:" + fnav.modelData; win.shelfCur = -1; }
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: function (ep) {
                                var g = fnav.mapToItem(null, ep.position.x, ep.position.y), f = fnav.modelData;
                                win.menuAt(g.x, g.y, f, [
                                    { label: qsTr("Show in Files"), icon: "folder", cmd: win.actCmd("open-folder", f + "/.") },
                                    { label: qsTr("Copy path"), icon: "code", cmd: win.actCmd("copy-path", f) },
                                    { separator: true },
                                    { label: qsTr("Remove from the library"), icon: "x", action: function () { win.removeFolder(f); } }
                                ]);
                            }
                        }
                    }
                }
                AppNav { icon: "plus"; label: qsTr("Add a folder…"); onTapped: win.addFolder() }
            }

            // the document sidebar
            ReaderSide {
                id: side
                visible: win.mode === "read" && win.sidebar && !win.fullscreen
                Layout.preferredWidth: 262
                Layout.maximumWidth: 262
                Layout.fillHeight: true
                rd: win
                tab: win.sidePage
                onTabPicked: function (t) { win.sidePage = t; win.persist(); }
            }
            Rectangle {
                visible: side.visible && !Theme.mxBleed          // T-0218: the sidebar's own frame ends it
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                color: Theme.swaSeam(Theme.aRule)
            }

            Item {
                id: stage
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.leftMargin: win.mode === "shelf" && !win.fullscreen ? Theme.s6 : (side.visible ? Theme.s4 : 0)
                clip: true

                // under everything on the stage: right-click on empty space, and the mouse's back / forward
                // buttons (history first, then the page)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.RightButton | Qt.BackButton | Qt.ForwardButton
                    onClicked: function (e) {
                        if (e.button === Qt.BackButton) { if (win.mode === "read") { if (win.canBack) win.goBack(); else win.pageStep(-1); } return; }
                        if (e.button === Qt.ForwardButton) { if (win.mode === "read") { if (win.canFwd) win.goForward(); else win.pageStep(1); } return; }
                        var g = mapToItem(null, e.x, e.y);
                        if (win.mode === "shelf") win.shelfMenu(g.x, g.y);
                        else win.deskMenu(g.x, g.y);
                    }
                }
                ReaderShelf {
                    id: shelf
                    visible: win.mode === "shelf"
                    anchors.fill: parent
                    books: win.booksShown
                    view: win.shelfView
                    current: win.shelfCur
                    hero: win.heroBook
                    showHero: win.shelfFilter === "all" && !win.shelfQuery.length
                    coverRev: win.coverRev
                    stats: win.shelfStats
                    fresh: win.countIn("new")
                    total: win.books.length
                    spell: win.fmtMinutes
                    heroLeft: {          // the same measure as "Words read": a page is about 280 words, a minute about 230
                        var b = win.heroBook, n = b ? (b.words || (b.pages || 0) * 280) * (1 - Math.min(1, b.progress || 0)) : 0;
                        return n > 0 ? win.fmtMinutes(n / 230) : "";
                    }
                    onStatTapped: function (i) { var f = ["all", "reading", "finished", "notes", "notes", "reading", "new"][i]; win.shelfFilter = f || "all"; win.shelfCur = -1; }
                    shelfName: win.shelfFilter === "all" ? qsTr("All books") : win.shelfFilter === "reading" ? qsTr("Reading now") : win.shelfFilter === "new" ? qsTr("Not started")
                             : win.shelfFilter === "finished" ? qsTr("Finished") : win.shelfFilter === "notes" ? qsTr("With notes") : win.shelfFilter === "pdf" ? qsTr("PDF")
                             : win.shelfFilter === "epub" ? qsTr("EPUB books") : win.shelfFilter === "text" ? qsTr("Text & Markdown") : win.shelfFilter.split("/").pop()
                    emptyTitle: win.books.length === 0 ? qsTr("Your library is empty") : qsTr("Nothing here")
                    emptyText: win.books.length === 0
                        ? qsTr("Open a PDF, EPUB, text or Markdown file, drop one on this window, or add a folder of books. Reader remembers where you stopped in each one.")
                        : (win.shelfQuery.length ? qsTr("No book matches “%1”.").arg(win.shelfQuery) : qsTr("No books in this part of the library."))
                    onOpen: function (b) { win.openBook(b); }
                    onPicked: function (i) { win.shelfCur = i; }
                    onContext: function (b, gx, gy) { win.bookMenu(b, gx, gy); }
                    onAddFolder: win.addFolder()
                    onOpenFile: win.pick()
                    onFocusWanted: win.takeKeys()
                }

                // the reading desk
                Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.6); SwaPool {}
                    visible: win.mode === "read" && win.isPdf
                    anchors.fill: parent
                    radius: win.fullscreen ? 0 : Theme.r2
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.6)
                }
                ReaderPdf {
                    id: pdfView
                    visible: win.mode === "read" && win.isPdf
                    anchors.fill: parent
                    io: win.io()
                    path: win.isPdf ? win.docPath : ""
                    pw: win.pw
                    pages: win.isPdf ? win.pages : 0
                    baseW: win.pageW
                    baseH: win.pageH
                    sizes: win.sizes
                    rot: win.rot
                    zoom: win.zoom
                    zoomMul: win.zoomMul
                    layout: win.pdfLayout
                    spreadCover: win.prefs.spreadCover !== false
                    tone: win.pdfTone
                    formFields: win.formFields
                    formVals: win.formVals
                    formMode: win.formMode
                    onFormEdit: function (f, v) { win.formSet(f, v); }
                    highlights: win.highlights
                    hlRev: win.hlRev
                    hits: win.isPdf ? win.findHits : []
                    hitAt: win.findAt
                    page: win.page
                    onPageSeen: function (n) { win.page = n; }
                    onContextAt: function (n, gx, gy, info) { win.pageMenu(n, gx, gy, info); }
                    onHighlightTapped: function (h, gx, gy) { win.highlightMenu(h, gx, gy); }
                    onWantFullscreen: win.goFullscreen(!win.fullscreen)
                    onZoomRequest: function (m) { win.setZoomMul(m); }
                    onFlipRequest: function (d) { win.pageStep(d); }
                    onFocusWanted: win.takeKeys()
                    onSelChanged: if (pdfView.hasSel && pdfView.sel.live) selBarT.restart(); else if (!pdfView.hasSel) win.selBarOn = false
                }
                ReaderFlow {
                    id: flowView
                    visible: win.mode === "read" && win.isBook
                    anchors.fill: parent
                    io: win.io()
                    path: win.isBook ? win.docPath : ""
                    chapters: win.chapters
                    prefs: win.eprefs
                    highlights: win.highlights
                    hlRev: win.hlRev
                    findQuery: win.isBook ? win.lastQuery : ""
                    findCase: win.findCase
                    hits: win.isBook ? win.findHits : []
                    hitAt: win.findAt
                    onMoved: win.persist()
                    onContextAt: function (gx, gy, info) { win.flowMenu(gx, gy, info); }
                    onHighlightTapped: function (h, gx, gy) { win.highlightMenu(h, gx, gy); }
                    onExternalLink: function (u) { Qt.openUrlExternally(u); win.say(qsTr("Opening %1").arg(u)); }
                    onFocusWanted: win.takeKeys()
                    onJumpedFrom: function (c, o) { var b = win.backStack.slice(-40); b.push({ ch: c, off: o }); win.backStack = b; win.fwdStack = []; }
                    onSelectionDone: function (gx, gy) { win.selBarOn = true; }
                }
                // ── the reading lamp (T-0103): light falls from above onto the book in hand ──
                // A pool of velvet plum (the plum Mail's crest and Calendar's today stand on, never a grey haze on the
                // glass). The lamp hangs over the shelf, so the pool is brightest a little under the toolbar and falls
                // away from there: quickly upward (it has gone to nothing by the toolbar's line, so no straight edge
                // shows there), slowly downward and to the sides. One round gradient with its bright point set high
                // in the round does that: every edge of its box is past the end of the light, so nothing square shows.
                // It is under the shelf's cards (the shelf draws over it) and is drawn once for a size.
                Shape {
                    id: lamp
                    objectName: "readerLamp"
                    z: -1
                    readonly property real reach: Math.min(stage.width / 2, 460)                 // how far the light goes to each side
                    readonly property real fall: Math.max(120, Math.min(stage.height, 520)) / 2    // half of how far it goes down
                    readonly property real head: Math.min(72, lamp.fall * 0.34)                    // the bright point, under the toolbar
                    visible: !Theme.mxBleed && win.mode === "shelf" && !win.fullscreen && lamp.reach > 60      // T-0218: on the black glass nothing is laid over the glass
                    x: Math.round(stage.width / 2 - lamp.reach)
                    y: 0
                    width: 2 * lamp.reach
                    height: 2 * lamp.fall
                    // the round is drawn as a circle of radius `fall` and stretched sideways to `reach`
                    transform: Scale { origin.x: lamp.reach; xScale: lamp.reach / lamp.fall }
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: lamp.reach; centerY: lamp.fall
                            centerRadius: lamp.fall
                            focalX: lamp.reach; focalY: lamp.head
                            GradientStop { position: 0.0; color: Theme.soften(Theme.calTodayPool, 0.50) }
                            GradientStop { position: 0.35; color: Theme.soften(Theme.calTodayPool, 0.24) }
                            GradientStop { position: 0.7; color: Theme.soften(Theme.calTodayPool, 0.07) }
                            GradientStop { position: 1.0; color: Theme.soften(Theme.calTodayPool, 0) }
                        }
                        startX: lamp.reach - lamp.fall; startY: 0
                        PathLine { x: lamp.reach + lamp.fall; y: 0 }
                        PathLine { x: lamp.reach + lamp.fall; y: 2 * lamp.fall }
                        PathLine { x: lamp.reach - lamp.fall; y: 2 * lamp.fall }
                        PathLine { x: lamp.reach - lamp.fall; y: 0 }
                    }
                }

                // ── the book's edges (T-0103): the page is a leaf of a book, not a sheet of light ──
                // Down the two sides of the page run the edges of the leaves beside it, in the page's own ink: on the
                // left the leaves already turned, on the right the leaves still to come. One hairline to four a side,
                // and the count is the reading itself: the stack moves from the right hand to the left as the book is
                // read. Inside the left edge the page darkens a breath toward the spine. Drawn once for a place in the
                // book; nothing here moves.
                Item {
                    id: bookEdges
                    z: 5
                    anchors.fill: parent
                    visible: win.mode === "read" && win.hasDoc && win.isBook && !win.fullscreen && stage.width >= 420
                    readonly property int turned: 1 + Math.round(3 * Math.max(0, Math.min(1, win.progress)))
                    readonly property int ahead: 5 - bookEdges.turned
                    Rectangle {                                   // the fall of the page into the spine
                        width: Theme.s8
                        height: parent.height
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.soften(win.overInk, 0.10) }
                            GradientStop { position: 1; color: Theme.soften(win.overInk, 0) }
                        }
                    }
                    Repeater {
                        model: bookEdges.turned
                        delegate: Rectangle {
                            required property int index
                            x: 2 + 3 * index
                            width: 1
                            height: bookEdges.height
                            color: Theme.soften(win.overInk, 0.22 - 0.04 * index)
                        }
                    }
                    Repeater {
                        model: bookEdges.ahead
                        delegate: Rectangle {
                            required property int index
                            x: bookEdges.width - 3 - 3 * index
                            width: 1
                            height: bookEdges.height
                            color: Theme.soften(win.overInk, 0.22 - 0.04 * index)
                        }
                    }
                }

                // ── the reading line (T-0103): a hairline along the top of the page that fills as you read ──
                // The track is the faintest line the page's ink can draw; what is read is the ink itself, with a small
                // head where you are. Along it stand the document's bookmarks (ticks) and highlights (dots in the
                // marker's own colour), so the line is also a map of what you kept. Clear of the desk's round corners.
                Item {
                    id: readLine
                    z: 6
                    visible: win.mode === "read" && win.hasDoc
                    x: win.fullscreen ? 0 : Theme.s5
                    width: stage.width - 2 * readLine.x
                    height: 10
                    Rectangle { width: parent.width; height: 1; color: Theme.soften(win.overInk, 0.16) }
                    Rectangle {
                        id: readFill
                        height: 2
                        width: Math.round(readLine.width * win.progress)
                        color: Theme.soften(win.overInk, 0.84)
                        Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        visible: win.progress > 0.002 && win.progress < 0.999
                        x: readFill.width - 2
                        y: -1
                        width: 4; height: 4; radius: 2
                        color: win.overInk
                    }
                    Repeater {
                        model: win.lineMarks
                        delegate: Rectangle {
                            id: lineMark
                            required property var modelData
                            x: Math.round(readLine.width * lineMark.modelData.f) - width / 2
                            y: lineMark.modelData.mark ? 0 : 4
                            width: lineMark.modelData.mark ? 2 : 4
                            height: lineMark.modelData.mark ? 8 : 4
                            radius: lineMark.modelData.mark ? 0 : 2
                            color: lineMark.modelData.mark ? win.ribbonInk : (Pal.marks[lineMark.modelData.color] || Pal.marks.yellow).fill
                        }
                    }
                }
                // ── the bookmark ribbon (T-0103): it hangs from the top edge where this place is bookmarked ──
                // Tucked away above the edge otherwise; it peeks out under the pointer, and a tap there sets or removes
                // the bookmark (the star in the bar and Ctrl+B do the same).
                Item {
                    id: ribbon
                    z: 6
                    visible: win.mode === "read" && win.hasDoc
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.s8
                    width: 22; height: 36
                    readonly property bool set: win.markedHere
                    HoverHandler { id: ribbonHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: { win.toggleMark(); win.takeKeys(); } }
                    Shape {
                        x: 4
                        y: ribbon.set ? 0 : (ribbonHov.hovered ? -12 : -30)
                        width: 14; height: 28
                        opacity: ribbon.set ? 1 : (ribbonHov.hovered ? 0.6 : 0)
                        preferredRendererType: Shape.CurveRenderer
                        Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutBack } }
                        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                        ShapePath {
                            strokeColor: "transparent"
                            fillColor: win.ribbonInk
                            startX: 0; startY: 0
                            PathLine { x: 14; y: 0 }
                            PathLine { x: 14; y: 28 }
                            PathLine { x: 7; y: 21 }
                            PathLine { x: 0; y: 28 }
                            PathLine { x: 0; y: 0 }
                        }
                    }
                }

                SetEmpty {
                    visible: win.mode === "read" && !win.hasDoc
                    anchors.centerIn: parent
                    width: Math.min(420, parent.width - 48)
                    icon: "book"
                    title: win.listing ? qsTr("Opening…") : qsTr("Nothing open")
                    text: win.openError.length ? win.openError : qsTr("Open a document, or go back to the library.")
                    error: win.openError.length > 0
                }

                // the form bar: shown while a PDF form is being filled
                Item {
                    id: formBar
                    visible: win.formMode && win.hasForm && win.mode === "read"
                    z: 21
                    width: formRow.implicitWidth + 2 * Theme.s4
                    height: 40
                    x: Math.max(Theme.s3, Math.min(stage.width - width - Theme.s3, (stage.width - width) / 2))
                    y: Theme.s4
                    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
                    RowLayout {
                        id: formRow
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        Text {
                            textFormat: Text.PlainText
                            text: win.formEdits ? qsTr("Filling the form  ·  %1 changed").arg(win.formEdits) : qsTr("Filling the form: click a field and type")
                            color: Theme.swaTextSoft
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                        AppDiv { }
                        Tool { icon: "dl"; mark: win.formBusy ? qsTr("Saving…") : qsTr("Save a filled copy"); tip: qsTr("Saves a copy next to the original; the original is never changed"); onTapped: win.formSave() }
                        Tool { icon: "x"; mark: qsTr("Done"); tip: qsTr("Stop filling in the form"); onTapped: win.formMode = false }
                    }
                }
                // the selection bar: what to do with the words you picked
                Item {
                    id: selBar
                    visible: win.selBarOn && win.hasSel && win.mode === "read"
                    z: 20
                    width: selRow.implicitWidth + 2 * Theme.s4
                    height: 40
                    x: Math.max(Theme.s3, Math.min(stage.width - width - Theme.s3, (stage.width - width) / 2))
                    y: stage.height - height - Theme.s6
                    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
                    RowLayout {
                        id: selRow
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        Tool { icon: "clip"; mark: qsTr("Copy"); tip: qsTr("Copy"); keys: "Ctrl+C"; onTapped: { win.copyText(win.selText); win.say(qsTr("Copied")); win.clearSel(); } }
                        AppDiv { }
                        Repeater {
                            model: Pal.markOrder
                            delegate: Rectangle {
                                id: dot
                                required property var modelData
                                width: 22; height: 22; radius: 11
                                color: Pal.marks[dot.modelData].fill
                                border.width: dotHov.hovered || win.lastColor === dot.modelData ? 2 : 0
                                border.color: Theme.mxBleed ? "transparent" : Theme.swaTextValue
                                HoverHandler { id: dotHov; cursorShape: Qt.PointingHandCursor }
                                TapHandler { onTapped: win.addHighlight(dot.modelData) }
                            }
                        }
                        AppDiv { }
                        Tool { icon: "note"; mark: qsTr("Note"); tip: qsTr("Highlight and add a note"); keys: "N"; onTapped: win.noteFromSelection() }
                        Tool { icon: "search"; tip: qsTr("Find this in the document"); onTapped: { var t = win.selText; win.findOn = true; findField.text = t.replace(/\s+/g, " "); win.findQuery = findField.text; win.runFind(); win.clearSel(); } }
                        Tool { icon: "x"; tip: qsTr("Clear the selection"); keys: "Esc"; onTapped: win.clearSel() }
                    }
                }
                // the "Aa" panel
                ReaderLook {
                    id: look
                    z: 30
                    rd: win
                    shown: win.lookOpen && win.mode === "read"
                    x: Math.max(Theme.s3, stage.width - width - Theme.s3)
                    y: Theme.s2
                    onClosed: win.lookOpen = false
                }
                // full screen: a way out that appears when the pointer moves
                Item {
                    id: fsBar
                    visible: win.fullscreen && fsShow.running
                    z: 25
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.s5
                    width: fsRow.implicitWidth + 2 * Theme.s4
                    height: 44
                    StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
                    RowLayout {
                        id: fsRow
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        Tool { icon: "prev"; tip: qsTr("Previous page"); onTapped: win.pageStep(-1) }
                        Text {
                            textFormat: Text.PlainText
                            text: win.whereText + "  ·  " + Math.round(win.progress * 100) + "%"
                            color: Theme.swaTextValue
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tLabel
                            renderType: Theme.textCrisp
                        }
                        Tool { icon: "next"; tip: qsTr("Next page"); onTapped: win.pageStep(1) }
                        AppDiv { }
                        Tool { icon: "display"; mark: qsTr("Leave full screen"); tip: qsTr("Leave full screen"); keys: "Esc"; onTapped: win.goFullscreen(false) }
                    }
                }
                Timer { id: fsShow; interval: 2200 }
                MouseArea {
                    anchors.fill: parent
                    visible: win.fullscreen
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: true
                    z: 24
                    onPositionChanged: function (e) { if (e.y < 90) fsShow.restart(); }
                }
                // a document dropped on the reader opens (several go to the library)
                DropArea {
                    anchors.fill: parent
                    keys: ["text/uri-list"]
                    onEntered: function (d) { dropVeil.visible = true; }
                    onExited: dropVeil.visible = false
                    onDropped: function (drop) {
                        dropVeil.visible = false;
                        if (win.dropped(drop.urls || [])) drop.accept(Qt.CopyAction);
                    }
                }
                Rectangle {
                    id: dropVeil
                    visible: false
                    anchors.fill: parent
                    z: 40
                    radius: Theme.r2
                    color: Theme.mxBleed ? Theme.soften(Theme.swaVoid, 0.72) : Theme.soften(Theme.swaIcePrime, 0.10)
                    border.width: 2
                    border.color: Theme.mxBleed ? "transparent" : Theme.swaIcePrime
                    BoardFrame { anchors.fill: parent; lit: dropVeil.visible; pool: false }
                    Text {
                        anchors.centerIn: parent
                        text: qsTr("Drop to open")
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tHead
                        renderType: Theme.textCrisp
                    }
                }
            }
        }

        // ── the foot: where you are, how far, how long ──
        RowLayout {
            visible: !win.fullscreen
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            spacing: Theme.s5
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: win.statusText
                color: Theme.swaTextSoft
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            SetSlider {
                visible: win.mode === "read" && win.hasDoc
                Layout.preferredWidth: Math.min(360, keyHost.width * 0.34)
                live: false
                from: 0
                to: 1
                snap: win.isPdf && win.pages > 1 ? 1 / (win.pages - 1) : 0.001
                value: win.progress
                format: function (v) {
                    return win.isPdf ? qsTr("p. %1").arg(Math.round(1 + v * (win.pages - 1))) : qsTr("ch. %1").arg(win.chapterAt(v) + 1);
                }
                onReleased: function (v) { win.pushHistory(); win.goPercent(v); }
            }
            Text {
                visible: win.mode === "read" && win.hasDoc
                textFormat: Text.PlainText
                text: Math.round(win.progress * 100) + "%" + (win.timeLeft.length && win.progress < 0.999 ? "  ·  " + qsTr("%1 left").arg(win.timeLeft) : "")
                color: Theme.swaTextValue
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
        }
    }

    // ══ SHEETS ═════════════════════════════════════════════════════════════════════════════════
    property string sheet: ""                // note | rename | info | forget | password
    property string sheetText: ""
    property var infoFor: null               // a shelf book, or null for the open document
    property bool selBarOn: false
    Timer { id: selBarT; interval: 220; onTriggered: if (win.hasSel) win.selBarOn = true }

    AppSheet {
        anchors.fill: parent
        shown: win.sheet === "forget"
        title: qsTr("Remove “%1” from the library?").arg(win.forgetting ? win.forgetting.title : "")
        body: qsTr("It leaves the shelf. The file stays where it is, and its bookmarks and notes are kept if you open it again.")
        primaryText: qsTr("Remove")
        onPrimary: { win.doForget(); win.sheet = ""; win.takeKeys(); }
        onCancelled: { win.sheet = ""; win.takeKeys(); }
    }
    AppSheet {
        id: pwSheet
        anchors.fill: parent
        shown: win.sheet === "password"
        password: true
        title: win.pwWrong ? qsTr("That password did not work") : qsTr("This PDF is protected")
        body: qsTr("Type the password to open “%1”. It is used for this session only and never saved.").arg(String(win.pwPath).split("/").pop())
        primaryText: qsTr("Open")
        onShownChanged: if (shown) Qt.callLater(function () { pwSheet.passwordBox.focusField(); })
        onPrimary: { var p = pwSheet.value; pwSheet.passwordBox.text = ""; win.sheet = ""; win.openPath(win.pwPath, p); }
        onCancelled: { pwSheet.passwordBox.text = ""; win.sheet = ""; win.takeKeys(); }
    }

    // the note / rename sheet: a card with a text box
    Item {
        id: textSheet
        anchors.fill: parent
        visible: win.sheet === "note" || win.sheet === "rename"
        z: 50
        onVisibleChanged: if (visible) Qt.callLater(function () { if (win.sheet === "note") noteEdit.forceActiveFocus(); else renameField.focusField(); })
        function save() {
            if (win.sheet === "note" && win.noting) win.updateHighlight(win.noting, { note: noteEdit.text.trim() });
            if (win.sheet === "rename") win.finishRename(renameField.text.trim());
            win.sheet = "";
            win.takeKeys();
        }
        Keys.onEscapePressed: function (ev) { win.sheet = ""; win.takeKeys(); ev.accepted = true; }
        Rectangle { anchors.fill: parent; color: Theme.soften(Theme.swaVoid, 0.55) }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: { win.sheet = ""; win.takeKeys(); } }
        Item {
            id: tsCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.s8, 480)
            height: tsCol.implicitHeight + 2 * tsCard.edge
            readonly property int edge: tsAsk.on ? Theme.s5 : Theme.s6
            readonly property int side: tsAsk.on ? Theme.s6 : 0          // the words' own margin inside the frame
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            AskFrame {         // T-0218: what is asked stands in the Board's frame, the answers under it
                id: tsAsk
                x: tsCard.edge; y: tsCard.edge
                width: tsCard.width - 2 * tsCard.edge
                height: Math.max(0, tsButtons.y - Theme.s4)
                question: win.sheet === "rename" ? qsTr("Rename bookmark") : qsTr("Note")
                more: true
            }
            ColumnLayout {
                id: tsCol
                anchors.fill: parent
                anchors.margins: tsCard.edge
                spacing: Theme.s4
                Item { visible: tsAsk.on; Layout.preferredHeight: tsAsk.inset - Theme.s2 }      // under the line
                Text {
                    visible: !tsAsk.on
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.sheet === "note" ? qsTr("Note") : qsTr("Rename bookmark")
                    color: Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: win.sheet === "note"
                    Layout.leftMargin: tsCard.side; Layout.rightMargin: tsCard.side
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.noting ? "“" + String(win.noting.text || "").replace(/\s+/g, " ") + "”" : ""
                    color: Theme.swaTextSoft
                    font.family: Pal.fonts.serif.family
                    font.pixelSize: Theme.tBody
                    font.italic: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                }
                Item {
                    visible: win.sheet === "note"
                    Layout.leftMargin: tsCard.side; Layout.rightMargin: tsCard.side
                    Layout.fillWidth: true
                    Layout.preferredHeight: 132
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamferSm; fill: Theme.soften(Theme.swaVoid, 0.5); edge: noteEdit.activeFocus ? Theme.swaIcePrime : Theme.soften(Theme.swaSeamInk, 0.8) }
                    Flickable {
                        id: noteFlick
                        anchors.fill: parent
                        anchors.margins: Theme.s4
                        clip: true
                        contentHeight: noteEdit.contentHeight
                        TextEdit {
                            renderType: Theme.textCrisp
                            id: noteEdit
                            width: noteFlick.width
                            text: win.sheetText
                            wrapMode: TextEdit.Wrap
                            color: Theme.swaTextValue
                            selectionColor: Theme.soften(Theme.swaIcePrime, 0.4)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            onCursorRectangleChanged: if (cursorRectangle.y + cursorRectangle.height > noteFlick.contentY + noteFlick.height) noteFlick.contentY = cursorRectangle.y + cursorRectangle.height - noteFlick.height
                            Keys.onPressed: function (ev) {
                                if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier)) { textSheet.save(); ev.accepted = true; }
                                else if (ev.key === Qt.Key_Escape) { win.sheet = ""; win.takeKeys(); ev.accepted = true; }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: !noteEdit.text.length
                                text: qsTr("Write a note… (Ctrl+Enter saves)")
                                color: Theme.swaTextLabel
                                font: noteEdit.font
                            }
                        }
                    }
                }
                SetField {
                    id: renameField
                    visible: win.sheet === "rename"
                    Layout.leftMargin: tsCard.side; Layout.rightMargin: tsCard.side
                    Layout.fillWidth: true
                    text: win.sheetText
                    placeholder: qsTr("Bookmark name")
                    onAccepted: textSheet.save()
                }
                RowLayout {
                    id: tsButtons
                    Layout.fillWidth: true
                    Layout.topMargin: tsAsk.on ? Theme.s5 : 0
                    spacing: Theme.s4
                    SetButton {
                        visible: win.sheet === "note" && win.noting && (win.noting.note || "").length > 0
                        text: qsTr("Delete note")
                        ghost: true
                        onClicked: { win.updateHighlight(win.noting, { note: "" }); win.sheet = ""; win.takeKeys(); }
                    }
                    Item { Layout.fillWidth: true }
                    SetButton { text: qsTr("Cancel"); ghost: true; onClicked: { win.sheet = ""; win.takeKeys(); } }
                    SetButton { text: qsTr("Save"); primary: true; onClicked: textSheet.save() }
                }
            }
        }
    }

    // properties
    Item {
        id: infoSheet
        anchors.fill: parent
        visible: win.sheet === "info"
        z: 50
        focus: visible
        onVisibleChanged: if (visible) infoSheet.forceActiveFocus()
        Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Escape || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { win.sheet = ""; win.takeKeys(); } ev.accepted = true; }
        readonly property var b: win.infoFor
        readonly property var rows: {
            var b = infoSheet.b;
            if (b) return [
                { k: qsTr("Title"), v: b.title }, { k: qsTr("Author"), v: b.author || "—" }, { k: qsTr("Format"), v: win.kindName(b.kind) },
                { k: qsTr("Pages"), v: b.pages ? String(b.pages) : "—" }, { k: qsTr("Progress"), v: b.finished ? qsTr("Finished") : Math.round(b.progress * 100) + "%" },
                { k: qsTr("Bookmarks"), v: String(b.marks || 0) }, { k: qsTr("Highlights"), v: String(b.notes || 0) },
                { k: qsTr("Last read"), v: b.seen ? Qt.formatDateTime(new Date(b.seen * 1000), ("d MMM yyyy, " + Prefs.timeFmt)) : qsTr("Never") },
                { k: qsTr("File size"), v: b.sizeText || "" }, { k: qsTr("File"), v: b.path }
            ];
            var r = [{ k: qsTr("Format"), v: win.kindName(win.docKind) }];
            if (win.isPdf) r.push({ k: qsTr("Pages"), v: String(win.pages) });
            if (win.isBook) {
                r.push({ k: qsTr("Chapters"), v: String(win.chapters.length) });
                r.push({ k: qsTr("Words"), v: Number(win.words).toLocaleString(Qt.locale(), "f", 0) });
                r.push({ k: qsTr("Reading time"), v: win.fmtMinutes(win.words / 230) });
            }
            r.push({ k: qsTr("Progress"), v: Math.round(win.progress * 100) + "%" + (win.timeLeft.length ? "  ·  " + qsTr("%1 left").arg(win.timeLeft) : "") });
            r.push({ k: qsTr("Bookmarks"), v: String(win.marks.length) });
            r.push({ k: qsTr("Highlights"), v: String(win.highlights.length) });
            return r.concat(win.meta);
        }
        Rectangle { anchors.fill: parent; color: Theme.soften(Theme.swaVoid, 0.55) }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: { win.sheet = ""; win.takeKeys(); } }
        Item {
            id: infoCard
            anchors.centerIn: parent
            width: Math.min(parent.width - 2 * Theme.s8, 560)
            height: Math.min(parent.height - 2 * Theme.s8, infoCol.implicitHeight + 2 * infoCard.edge)
            readonly property int edge: infoFrame.on ? Theme.s5 : Theme.s6
            readonly property int side: infoFrame.on ? Theme.s6 : 0
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
            BoardFrame {         // T-0218
                id: infoFrame
                x: infoCard.edge; y: infoCard.edge
                width: infoCard.width - 2 * infoCard.edge
                height: Math.max(0, infoButtons.y - Theme.s4)
                title: qsTr("Properties")
                pool: false
            }
            ColumnLayout {
                id: infoCol
                anchors.fill: parent
                anchors.margins: infoCard.edge
                spacing: Theme.s4
                Item { visible: infoFrame.on; Layout.preferredHeight: infoFrame.inset - Theme.s2 }
                Text {
                    Layout.leftMargin: infoCard.side; Layout.rightMargin: infoCard.side
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: infoSheet.b ? infoSheet.b.title : win.docTitle
                    color: Theme.swaTextValue
                    font.family: Pal.fonts.serif.family
                    font.pixelSize: 22
                    elide: Text.ElideRight
                }
                Text {
                    visible: text.length > 0
                    Layout.leftMargin: infoCard.side; Layout.rightMargin: infoCard.side
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: infoSheet.b ? (infoSheet.b.author || "") : win.docAuthor
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }
                Flickable {
                    id: infoFlick
                    Layout.leftMargin: infoCard.side; Layout.rightMargin: infoCard.side
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: infoGrid.implicitHeight
                    clip: true
                    contentHeight: infoGrid.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    GridLayout {
                        id: infoGrid
                        width: infoFlick.width
                        columns: 2
                        columnSpacing: Theme.s6
                        rowSpacing: Theme.s3
                        Repeater {
                            model: infoSheet.rows.length * 2
                            delegate: Text {
                                required property int index
                                readonly property var row: infoSheet.rows[Math.floor(index / 2)]
                                readonly property bool isKey: index % 2 === 0
                                Layout.fillWidth: !isKey
                                Layout.preferredWidth: isKey ? 110 : -1
                                Layout.alignment: Qt.AlignTop
                                textFormat: Text.PlainText
                                text: isKey ? row.k : String(row.v)
                                color: isKey ? Theme.swaTextSoft : Theme.swaTextValue
                                font.family: isKey ? Theme.fUi : Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: isKey ? Text.NoWrap : Text.WrapAnywhere
                                maximumLineCount: isKey ? 1 : 6
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }
                RowLayout {
                    id: infoButtons
                    Layout.fillWidth: true
                    Layout.topMargin: infoFrame.on ? Theme.s5 : 0
                    spacing: Theme.s4
                    SetButton { icon: "folder"; text: qsTr("Show in Files"); ghost: true; onClicked: Quickshell.execDetached(win.actCmd("open-folder", infoSheet.b ? infoSheet.b.path : win.docPath)) }
                    SetButton { icon: "code"; text: qsTr("Copy path"); ghost: true; onClicked: { win.copyText(infoSheet.b ? infoSheet.b.path : win.docPath); win.say(qsTr("Path copied")); } }
                    Item { Layout.fillWidth: true }
                    SetButton { text: qsTr("Close"); primary: true; onClicked: { win.sheet = ""; win.takeKeys(); } }
                }
            }
        }
    }

    PrintSheet { id: prn; anchors.fill: parent; z: 91
        onPrinted: function (m) { win.say(m); win.takeKeys(); }
        onCancelled: win.takeKeys() }

    // audit G1 (2026-12-02): Log out / Restart / Shut down — write any pending change NOW, before the
    // session-end flow asks windows to close (SessionEnd.qml, Bus.sessionEnding)
    Connections {
        target: Bus
        function onSessionEnding() { if (saveT.running) win.persistNow(); }
    }
}
