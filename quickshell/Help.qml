pragma ComponentBehavior: Bound
// Nyxus Suxyn — HELP. GTK open-book (contents + page), widget glass.
// Same nyxus_help_content.py. Magma pip on HELP. Tape untouched.
//
// 2026-11-21 (apps step 5): the contents are grouped under their category
// names; the search box searches the WHOLE book through help-io.py (titles,
// summaries, keywords and page text, with a snippet) instead of filtering
// titles; each app's "?" button lands here at its page (Bus.openHelpAt);
// Esc clears the search box first, then closes (AppWindow's Esc).
//
// ── DEEP (2026-12-01) ─────────────────────────────────────────────────────
// A help app, not only a book: a HOME page (start here, what's new, shortcuts,
// "something is wrong" -> Condition, your bookmarks, what you read last, every
// category), BOOKMARKS (Ctrl+D) and RECENTLY READ that survive a restart, a
// LIVE keyboard-shortcut reference read from the compositor (help-io.py binds:
// what the keys really do today, filterable, copyable), FIND ON THIS PAGE
// (Ctrl+F, Enter / Shift+Enter, F3), an ON THIS PAGE outline of the headings,
// and SAVE A PAGE to Downloads as text or a web page (never overwrites).
//
// T-0270, the look: Home leads with THE BOOK ITSELF: one spine for every page, part by part, the ones read lately lit. The
// shortcuts lead with A KEYBOARD whose keys light for the chosen shortcut, and stand in as many columns as there is room
// for. A page keeps a width that can be read, and in a wide window its headings and its neighbours stand beside it.
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import "files"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Help")
    iconName: "nyxus-help"
    subtitleText: win.pageTitle.length ? win.pageTitle : qsTr("The book")
    open: Bus.helpOpen
    onDismissed: Bus.helpOpen = false
    implicitWidth: 1020
    implicitHeight: 720
    minimumSize: Qt.size(720, 480)

    property var categories: []
    property var topics: []
    // help-tips: one tip a day, each an existing line of an existing topic (help-io.py tips); nothing is written for it
    property var tips: []
    property int tipShift: 0
    readonly property var tipNow: win.tips.length
        ? win.tips[(Math.floor(Date.now() / 86400000) + win.tipShift) % win.tips.length] : null
    property string query: ""
    property string slug: ""
    property string pageTitle: ""
    property string body: ""
    property var hits: []
    readonly property bool searchOn: win.query.trim().length > 0
    readonly property bool isHome: win.slug === "@home"
    readonly property bool isKeys: win.slug === "@keys"
    readonly property bool isTopic: win.slug.length > 0 && !win.isHome && !win.isKeys
    property string note: ""                 // one line of feedback under the toolbar (saved, copied…)
    property string lastExport: ""           // the file the last Save wrote

    // ── history (Alt+Left / Alt+Right, the mouse's back/forward buttons, the toolbar arrows) ──
    property var hist: []
    property int histAt: -1
    readonly property bool canBack: win.histAt > 0
    readonly property bool canFwd: win.histAt >= 0 && win.histAt < win.hist.length - 1
    function go(s) {                       // a page chosen by the person: recorded in the history
        if (!s || s === win.slug) { if (s) win.openSlug(s); return; }
        var h = win.hist.slice(0, win.histAt + 1);
        h.push(s);
        win.hist = h.slice(-100);
        win.histAt = win.hist.length - 1;
        win.openSlug(s);
    }
    function back() { if (win.canBack) { win.histAt--; win.openSlug(win.hist[win.histAt]); } }
    function forward() { if (win.canFwd) { win.histAt++; win.openSlug(win.hist[win.histAt]); } }
    // the pages in sidebar order (search hits while searching), for Up/Down
    readonly property var order: win.rows.filter(function (r) { return r.kind === "topic" || r.kind === "hit" || r.kind === "nav"; }).map(function (r) { return r.slug; })
    readonly property int at: win.order.indexOf(win.slug)
    function step(d) { var i = win.at < 0 ? (d > 0 ? 0 : win.order.length - 1) : win.at + d; if (i >= 0 && i < win.order.length) win.go(win.order[i]); }
    // the topics in book order, for previous / next at the foot of a page
    readonly property var book: win.topics.map(function (t) { return t.slug; })
    readonly property int bookAt: win.book.indexOf(win.slug)
    function titleOf(s) {
        if (s === "@home") return qsTr("Home");
        if (s === "@keys") return qsTr("Keyboard shortcuts");
        for (var i = 0; i < win.topics.length; i++) if (win.topics[i].slug === s) return win.topics[i].title;
        return s;
    }
    function topicOf(s) { for (var i = 0; i < win.topics.length; i++) if (win.topics[i].slug === s) return win.topics[i]; return null; }
    // a page about an app can open that app
    readonly property var appFor: ({
        "files-app": ["Files", function () { Bus.openFiles(); }], "media-app": ["Media", function () { Bus.openMedia(); }],
        "calendar-app": ["Calendar", function () { Bus.openCalendar(); }], "calculator-app": ["Calculator", function () { Bus.openCalculator(); }],
        "notes-app": ["Notes", function () { Bus.openNotes(); }], "reader-app": ["Reader", function () { Bus.openReader(); }],
        "clock-alarms": ["Clock", function () { Bus.openClockApp(); }], "screenshots": ["Screenshot", function () { Bus.openScreenshot(); }],
        "monitor-app": ["System Monitor", function () { Bus.openSysmon(); }], "hardware-app": ["Hardware", function () { Bus.openHardware(); }],
        "weather-app": ["Weather", function () { Bus.openWeather(); }], "photos-app": ["Photos", function () { Bus.openViewer(); }],
        "archive-app": ["Archive", function () { Bus.openArchive(); }], "condition-app": ["Condition", function () { Bus.openCondition(""); }],
        "installing-apps": ["Store", function () { Bus.openStore(); }],
        "clipboard-app": ["Clipboard", function () { Quickshell.execDetached(["nyxus-clipboard", "app"]); }]
    })
    readonly property var pageApp: win.appFor[win.slug] || null
    // T-0147: THE APPS IN THIS BOOK. A page about an app IS that app's page: it wears the app's own icon, in the app's own
    // colour (read from the icon, never chosen), on the shelf Help opens on and at the head of its page.
    // The names are the ones each app's own window carries, so an app is the same picture here as on the bar and in Start.
    readonly property var appIcon: ({
        "files-app": "nyxus-files", "files-search": "nyxus-files", "files-pathbar": "nyxus-files", "files-quicklook": "nyxus-files", "files-undo": "nyxus-files",
        "media-app": "nyxus-media", "media-eq": "nyxus-media", "weather-app": "nyxus-weather", "photos-app": "nyxus-viewer", "archive-app": "nyxus-archive",
        "condition-app": "nyxus-condition", "clock-alarms": "nyxus-clock", "calendar-app": "nyxus-calendar", "calculator-app": "nyxus-calculator",
        "notes-app": "nyxus-notes", "reader-app": "nyxus-reader", "text-editor-app": "nyxus-editor", "mail-app": "nyxus-mail",
        "hardware-app": "nyxus-control", "monitor-app": "nyxus-sysmon-gtk", "installing-apps": "nyxus-store", "screenshots": "nyxus-screenshot" })
    // the shelf: one place for each app the book has a page about (its first page), in the book's own order
    readonly property var shelf: {
        var out = [], seen = {};
        for (var i = 0; i < win.topics.length; i++) {
            var t = win.topics[i], ic = win.appIcon[t.slug];
            if (ic === undefined || seen[ic]) continue;
            seen[ic] = true;
            out.push({ "slug": t.slug, "icon": ic, "name": win.appFor[t.slug] ? win.appFor[t.slug][0] : String(t.title) });
        }
        return out;
    }
    readonly property string pageIcon: win.isTopic && win.appIcon[win.slug] !== undefined ? win.appIcon[win.slug] : ""
    function copy(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function openCmd(s) { return "qs ipc call help at " + s; }

    // ── what survives a restart: bookmarks, what was read last, the text size ──
    function _list(v) { try { var a = JSON.parse(String(v || "[]")); return Array.isArray(a) ? a : []; } catch (e) { return []; } }
    readonly property var marks: win._list(SettingsStore.stringValue("help_bookmarks", "[]")).filter(function (s) { return win.topics.length === 0 || win.topicOf(s) !== null; })
    readonly property var recent: win._list(SettingsStore.stringValue("help_recent", "[]")).filter(function (s) { return win.topics.length === 0 || win.topicOf(s) !== null; })
    readonly property real zoom: Math.max(0.8, Math.min(1.8, SettingsStore.numberValue("help_zoom", 1.0)))
    function setZoom(z) { SettingsStore.setValue("help_zoom", Math.round(Math.max(0.8, Math.min(1.8, z)) * 10) / 10); }
    function isMarked(s) { return win.marks.indexOf(s) >= 0; }
    function toggleMark(s) {
        if (!s || s.charAt(0) === "@")
            return;
        var m = win.marks.slice(), i = m.indexOf(s);
        if (i >= 0) m.splice(i, 1); else m.push(s);
        SettingsStore.setValue("help_bookmarks", JSON.stringify(m));
        win.note = i >= 0 ? qsTr("Bookmark removed") : qsTr("Bookmarked — it is at the top of the list and on Home");
    }
    function noteRecent(s) {
        if (!s || s.charAt(0) === "@")
            return;
        var r = [s].concat(win.recent.filter(function (x) { return x !== s; })).slice(0, 8);
        SettingsStore.setValue("help_recent", JSON.stringify(r));
    }

    // ── menus ─────────────────────────────────────────────────────────────
    function pageMenu() {
        var rows = [];
        if (pageText.selectedText.length) rows.push({ label: qsTr("Copy"), icon: "clip", hint: "Ctrl+C", action: function () { pageText.copy(); } });
        rows.push({ label: qsTr("Copy the whole page"), icon: "clip", action: function () { win.copy(win.pageTitle + "\n\n" + pageText.getText(0, pageText.length)); win.note = qsTr("Page copied"); } },
                  { label: qsTr("Select all"), icon: "list", hint: "Ctrl+A", action: function () { pageText.selectAll(); } },
                  { label: qsTr("Find on this page"), icon: "search", hint: "Ctrl+F", action: function () { win.openFind(); } },
                  { separator: true },
                  { label: win.isMarked(win.slug) ? qsTr("Remove bookmark") : qsTr("Bookmark this page"), icon: "star", hint: "Ctrl+D", action: function () { win.toggleMark(win.slug); } },
                  { label: qsTr("Save as text"), icon: "dl", hint: "Ctrl+S", action: function () { win.exportPage("txt"); } },
                  { label: qsTr("Save as a web page"), icon: "dl", action: function () { win.exportPage("html"); } },
                  { label: qsTr("Copy the command that opens this page"), icon: "key", action: function () { win.copy(win.openCmd(win.slug)); win.note = qsTr("Command copied"); } },
                  { separator: true });
        if (win.canBack) rows.push({ label: qsTr("Back"), icon: "prev", hint: "Alt+Left", action: function () { win.back(); } });
        if (win.canFwd) rows.push({ label: qsTr("Forward"), icon: "next", hint: "Alt+Right", action: function () { win.forward(); } });
        if (win.pageApp) rows.push({ label: qsTr("Open %1").arg(win.pageApp[0]), icon: "apps", action: function () { win.pageApp[1](); } });
        rows.push({ label: qsTr("Bigger text"), icon: "plus", hint: "Ctrl+=", action: function () { win.setZoom(win.zoom + 0.1); } },
                  { label: qsTr("Smaller text"), icon: "minus", hint: "Ctrl+-", action: function () { win.setZoom(win.zoom - 0.1); } });
        Menu.openAtPointer(rows, null, win.pageTitle || qsTr("Help"), 0, 0);
    }
    function topicMenu(r) {
        if (!r || !r.slug || r.kind === "head")
            return;
        var rows = [{ label: qsTr("Open"), icon: "book", action: function () { win.go(r.slug); } }];
        if (r.slug.charAt(0) !== "@")
            rows.push({ label: win.isMarked(r.slug) ? qsTr("Remove bookmark") : qsTr("Bookmark"), icon: "star", action: function () { win.toggleMark(r.slug); } });
        rows.push({ separator: true },
                  { label: qsTr("Copy the title"), icon: "clip", action: function () { win.copy(r.title); } },
                  { label: qsTr("Copy the command that opens it"), icon: "key", action: function () { win.copy(win.openCmd(r.slug)); } });
        Menu.openAtPointer(rows, null, r.title, 0, 0);
    }
    function outlineMenu() {
        var rows = [{ label: qsTr("Top of the page"), icon: "prev", action: function () { pageFlick.contentY = 0; } }];
        for (var i = 0; i < win.headings.length; i++)
            (function (h) { rows.push({ label: (h.level > 2 ? "    " : "") + h.text, icon: "list", action: function () { win.jumpTo(h.text); } }); })(win.headings[i]);
        Menu.openAtPointer(rows, null, qsTr("On this page"), 0, 0);
    }

    // The page as SHOWN: win.body with a spacer paragraph before every heading but the first (Qt's
    // Markdown adds no block margins, so headings sat flush on the paragraph above). win.body stays
    // untouched: the headings list, jump-to and find all read heading TEXT, which is unchanged.
    readonly property string shownBody: {
        var ls = String(win.body || "").split("\n"), out = [], seen = false;
        for (var i = 0; i < ls.length; i++) {
            if (/^#{2,4}\s+/.test(ls[i]) && seen)
                out.push("", "&nbsp;", "");
            if (ls[i].trim() !== "") seen = true;
            out.push(ls[i]);
        }
        return out.join("\n");
    }
    // ── on this page: the headings; find ───────────────────────────────────
    readonly property var headings: {
        var out = [], ls = String(win.body || "").split("\n");
        for (var i = 0; i < ls.length; i++) {
            var m = /^(#{1,4})\s+(.+?)\s*$/.exec(ls[i]);
            if (m)
                out.push({ level: m[1].length, text: m[2].replace(/[*_`]/g, "") });
        }
        return out;
    }
    function _showAt(pos) {
        var r = pageText.positionToRectangle(pos);
        pageFlick.contentY = Math.max(0, Math.min(Math.max(0, pageFlick.contentHeight - pageFlick.height), r.y - pageFlick.height * 0.25));
    }
    function jumpTo(text) {
        var i = pageText.getText(0, pageText.length).indexOf(text);
        if (i >= 0)
            win._showAt(i);
    }
    property bool findOn: false
    property string findText: ""
    property var findHits: []
    property int findAt: -1
    function openFind() {
        if (!win.isTopic)
            return;
        win.findOn = true;
        findField.inputItem.forceActiveFocus();
        findField.inputItem.selectAll();
    }
    function closeFind() { win.findOn = false; win.findHits = []; win.findAt = -1; pageText.deselect(); keyHost.forceActiveFocus(); }
    function runFind() {
        var needle = win.findText.toLowerCase(), out = [];
        if (needle.length) {
            var hay = pageText.getText(0, pageText.length).toLowerCase(), i = hay.indexOf(needle);
            while (i >= 0 && out.length < 500) { out.push(i); i = hay.indexOf(needle, i + needle.length); }
        }
        win.findHits = out;
        win.findAt = out.length ? 0 : -1;
        win._findShow();
    }
    function _findShow() {
        if (win.findAt < 0) { pageText.deselect(); return; }
        var p = win.findHits[win.findAt];
        pageText.select(p, p + win.findText.length);
        win._showAt(p);
    }
    function findStep(d) {
        var n = win.findHits.length;
        if (!n)
            return;
        win.findAt = (win.findAt + d + n) % n;
        win._findShow();
    }

    // ── keyboard ───────────────────────────────────────────────────────────
    function onKey(ev) {
        var k = ev.key, ctrl = ev.modifiers & Qt.ControlModifier, alt = ev.modifiers & Qt.AltModifier, shift = ev.modifiers & Qt.ShiftModifier;
        if ((alt && k === Qt.Key_Left) || k === Qt.Key_Back) { win.back(); return true; }
        if ((alt && k === Qt.Key_Right) || k === Qt.Key_Forward) { win.forward(); return true; }
        if (alt && k === Qt.Key_Home) { win.go("@home"); return true; }
        if (ctrl && k === Qt.Key_F) {
            if (win.isTopic) win.openFind();
            else if (win.isKeys) { keyField.inputItem.forceActiveFocus(); keyField.inputItem.selectAll(); }
            else { qField.inputItem.forceActiveFocus(); qField.inputItem.selectAll(); }
            return true;
        }
        if ((ctrl && k === Qt.Key_K) || k === Qt.Key_Slash) { qField.inputItem.forceActiveFocus(); qField.inputItem.selectAll(); return true; }
        if (k === Qt.Key_F3 || (ctrl && k === Qt.Key_G)) { if (win.findHits.length) win.findStep(shift ? -1 : 1); else win.openFind(); return true; }
        if (ctrl && k === Qt.Key_D) { win.toggleMark(win.slug); return true; }
        if (ctrl && k === Qt.Key_S) { win.exportPage("txt"); return true; }
        if (ctrl && (k === Qt.Key_Equal || k === Qt.Key_Plus)) { win.setZoom(win.zoom + 0.1); return true; }
        if (ctrl && k === Qt.Key_Minus) { win.setZoom(win.zoom - 0.1); return true; }
        if (ctrl && k === Qt.Key_0) { win.setZoom(1.0); return true; }
        if (win.isKeys) {
            var n = win.keyRows.length;
            if (k === Qt.Key_Down) { win.keySel = Math.min(n - 1, win.keySel + 1); if (win.keyRows[win.keySel] && win.keyRows[win.keySel].head) win.keySel = Math.min(n - 1, win.keySel + 1); return true; }
            if (k === Qt.Key_Up) { win.keySel = Math.max(0, win.keySel - 1); if (win.keyRows[win.keySel] && win.keyRows[win.keySel].head) win.keySel = Math.max(1, win.keySel - 1); return true; }
            if (ctrl && k === Qt.Key_C && win.keyRows[win.keySel]) { win.copy(win.keyRows[win.keySel].keys + " — " + win.keyRows[win.keySel].does); win.note = qsTr("Shortcut copied"); return true; }
            if ((k === Qt.Key_Menu || (k === Qt.Key_F10 && shift)) && win.keyRows[win.keySel]) { win.keyMenu(win.keyRows[win.keySel]); return true; }
            return false;
        }
        if (ctrl && k === Qt.Key_C) { if (pageText.selectedText.length) pageText.copy(); else win.copy(pageText.getText(0, pageText.length)); return true; }
        if (ctrl && k === Qt.Key_A) { pageText.selectAll(); return true; }
        if (k === Qt.Key_Up) { win.step(-1); return true; }
        if (k === Qt.Key_Down) { win.step(1); return true; }
        var f = win.isHome ? homeFlick : pageFlick;
        if (k === Qt.Key_PageDown || k === Qt.Key_Space) { f.contentY = Math.min(Math.max(0, f.contentHeight - f.height), f.contentY + f.height * 0.9); return true; }
        if (k === Qt.Key_PageUp) { f.contentY = Math.max(0, f.contentY - f.height * 0.9); return true; }
        if (k === Qt.Key_Home) { f.contentY = 0; return true; }
        if (k === Qt.Key_End) { f.contentY = Math.max(0, f.contentHeight - f.height); return true; }
        if (k === Qt.Key_Menu || (k === Qt.Key_F10 && shift)) { if (win.isTopic) win.pageMenu(); return true; }
        return false;
    }

    readonly property color ice: Theme.swaIcePrime
    readonly property color iceHair: Theme.swaLitLook[4]
    readonly property color magma: Theme.mxBleed ? Theme.swaW : Theme.paintLayers.magma[5]
    // What the sidebar draws: Home + Shortcuts, the bookmarks, then category headers + topics — or search hits.
    readonly property var rows: {
        var out = [];
        if (win.searchOn) {
            for (var h = 0; h < win.hits.length; h++)
                out.push({ kind: "hit", slug: win.hits[h].slug, title: win.hits[h].title,
                           snippet: win.hits[h].snippet || "", category: win.hits[h].category });
            return out;
        }
        out.push({ kind: "nav", slug: "@home", title: qsTr("Home"), icon: "home", snippet: "", category: "" });
        out.push({ kind: "nav", slug: "@keys", title: qsTr("Keyboard shortcuts"), icon: "key", snippet: "", category: "" });
        if (win.marks.length) {
            out.push({ kind: "head", slug: "", title: qsTr("Bookmarks"), snippet: "", category: "" });
            for (var b = 0; b < win.marks.length; b++)
                out.push({ kind: "mark", slug: win.marks[b], title: win.titleOf(win.marks[b]), icon: "star", snippet: "", category: "" });
        }
        var last = "";
        for (var i = 0; i < win.topics.length; i++) {
            var t = win.topics[i];
            if (t.category !== last) {
                out.push({ kind: "head", slug: "", title: t.category, snippet: "", category: t.category });
                last = t.category;
            }
            out.push({ kind: "topic", slug: t.slug, title: t.title, icon: "book", snippet: "", category: t.category });
        }
        return out;
    }
    // Home: each category with how much is in it
    readonly property var catCards: {
        var out = [];
        for (var c = 0; c < win.categories.length; c++) {
            var name = win.categories[c], ts = win.topics.filter(function (t) { return t.category === name; });
            if (ts.length)
                out.push({ name: name, count: ts.length, first: ts[0].slug, titles: ts.slice(0, 3).map(function (t) { return t.title; }).join(" · ") });
        }
        return out;
    }
    function firstOf(cat, fallback) {
        for (var i = 0; i < win.topics.length; i++)
            if (win.topics[i].category === cat)
                return win.topics[i].slug;
        return fallback || "";
    }

    function io() { return Quickshell.shellPath("help-io.py"); }   // the running tree, wherever it is installed
    // T-0276: every reading ends (HelperAsk), and one that failed says so where its answer would have stood. What was read
    // before stays on show; an answer is taken only for the place it was asked for.
    property bool listFailed: false          // the list of pages could not be read the last time
    property bool searchFailed: false
    property string hitsFor: ""              // the search the hits on show answer
    property string pageOf: ""               // the page the text on show is
    property string pageFault: ""            // "" · "unread" · "gone" (the book has no such page): why there is no text
    readonly property bool listLost: win.listFailed && win.topics.length === 0
    readonly property bool pageUnread: win.isTopic && win.pageOf === ""
    function noPage() {                      // no text on show, and the title bar names the page that was chosen
        win.pageOf = "";
        win.body = "";
        win.pageTitle = win.isTopic && !win.topicOf(win.slug) ? "" : win.titleOf(win.slug);
    }
    function answer(text) { try { var j = JSON.parse(text); return j !== null && typeof j === "object" ? j : null; } catch (e) { return null; } }
    function refresh() {
        listAsk.put(["python3", win.io(), "list"]);
        tipsAsk.put(["python3", win.io(), "tips"]);
    }
    function openSlug(s) {
        win.slug = s;
        win.pageFault = "";
        if (win.findOn)
            win.closeFind();
        if (!win.isTopic) {
            pageAsk.drop();
            win.noPage();
            if (win.isKeys)
                win.readKeys();                  // live: re-read every time the page is opened
            return;
        }
        if (win.pageOf === "")
            win.noPage();
        pageAsk.put(["python3", win.io(), "page", s], s);
    }
    function readKeys() { bindsAsk.put(["python3", win.io(), "binds"]); }
    function goFirst(s) { if (s) win.go(s); else win.refresh(); }      // a page of the list; without a list it is read again
    function exportPage(kind) {
        if (!win.isTopic)
            return;
        if (exportAsk.open) { win.note = qsTr("The last page is still being saved."); return; }
        exportAsk.put(["python3", win.io(), "export", win.slug, kind]);
    }
    function troubleshoot() { Quickshell.execDetached(["qs", "ipc", "call", "condition", "at", "Health"]); }

    // An app's "?" button: Bus.helpTopic carries the page to open at.
    function goTopic(s) {
        if (!s || !s.length) return;
        win.query = "";
        qField.text = "";
        win.slug = s;
        if (win.topics.length) win.go(s);
        else { win.refresh(); win.openSlug(s); }               // the list handler opens win.slug again
    }
    function takeTopic() {
        if (Bus.helpTopic.length) {
            var t = Bus.helpTopic;
            Bus.helpTopic = "";
            win.goTopic(t);
        }
    }
    Connections {
        target: Bus
        function onHelpTopicChanged() { if (win.open) win.takeTopic(); }
    }
    Timer {
        id: searchDebounce
        interval: 180
        onTriggered: win.runSearch()
    }
    function runSearch() {
        var q = win.query.trim();
        if (!q.length) { searchAsk.drop(); win.hits = []; win.hitsFor = ""; win.searchFailed = false; return; }
        searchAsk.put(["python3", win.io(), "search", q], q);
    }
    onQueryChanged: searchDebounce.restart()
    Timer { id: noteClear; interval: 6000; onTriggered: win.note = "" }
    onNoteChanged: if (win.note.length) noteClear.restart()

    onOpenChanged: if (open) { win.refresh(); win.takeTopic(); }

    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "help"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.helpOpen = true; win.refresh(); return "help"; }
        function at(slug: string): string {
            Bus.helpOpen = true;
            win.refresh();
            if (slug && slug.length) win.go(slug === "home" ? "@home" : (slug === "keys" || slug === "shortcuts" ? "@keys" : slug));
            return slug || "help";
        }
        function dismiss(): string { Bus.helpOpen = false; return "hidden"; }
        function state(): string {
            return JSON.stringify({ open: win.visible, slug: win.slug, title: win.pageTitle, topics: win.topics.length,
                                    bookmarks: win.marks.length, recent: win.recent.length, binds: win.binds.length,
                                    headings: win.headings.length, zoom: win.zoom, find: win.findHits.length });
        }
    }

    HelperAsk {
        id: listAsk
        onAnswered: function (text) {
            var j = win.answer(text);
            win.listFailed = !(j && j.ok === true && Array.isArray(j.topics) && j.topics.length > 0 && Array.isArray(j.categories));
            if (!win.listFailed) {
                win.categories = j.categories;
                win.topics = j.topics;
            } else if (win.topics.length > 0)
                win.note = qsTr("The list of pages could not be read again. This is the one read before.");
            if (win.isKeys && bindsAsk.open || pageAsk.open && pageAsk.about === win.slug)
                return;                          // what is on show is being read already: asked again, a silent helper kept "Reading…" up for twice as long
            if (win.slug.length > 0)
                win.openSlug(win.slug);          // reload the page we are on / asked for
            else
                win.go("@home");
        }
    }
    HelperAsk {
        id: tipsAsk
        onAnswered: function (text) {
            var j = win.answer(text);
            if (j && Array.isArray(j.tips)) win.tips = j.tips;
        }
    }
    HelperAsk {
        id: searchAsk
        onSlowChanged: if (searchAsk.slow && win.hitsFor !== searchAsk.about) win.hits = []       // the last search's pages do not answer this one
        onAnswered: function (text, about) {
            if (about !== win.query.trim()) return;      // an answer to a question that has since changed
            var j = win.answer(text);
            win.searchFailed = !(j && j.ok === true && Array.isArray(j.hits));
            win.hits = win.searchFailed ? [] : j.hits;
            win.hitsFor = about;
        }
    }
    HelperAsk {
        id: pageAsk
        // the page shown before stands only for a glance while the chosen one is on its way
        onSlowChanged: if (pageAsk.slow && win.pageOf !== win.slug) win.noPage()
        onAnswered: function (text, about) {
            if (about !== win.slug) return;              // Home, the shortcuts or another page is on show by now
            var j = win.answer(text);
            if (j && j.ok === true && typeof j.body === "string" && j.body.length > 0) {
                win.pageFault = "";
                win.pageTitle = j.title || win.titleOf(about);
                win.body = j.body;
                pageFlick.contentY = 0;
                win.pageOf = about;
                win.noteRecent(about);
                return;
            }
            win.pageFault = j && j.error === "unknown topic" ? "gone" : "unread";
            if (win.pageOf === about) {                  // it was read before: that text stays
                win.note = qsTr("This page could not be read again. What you see was read before.");
                return;
            }
            win.noPage();
        }
    }
    // the live shortcut list
    property var binds: []
    property string bindsError: ""
    property bool bindsLoaded: false
    property string keyQuery: ""
    property int keySel: 1
    readonly property var keyRows: {
        var q = win.keyQuery.trim().toLowerCase(), out = [], last = "";
        for (var i = 0; i < win.binds.length; i++) {
            var b = win.binds[i];
            if (q.length && (b.keys + " " + b.does + " " + b.group).toLowerCase().indexOf(q) < 0)
                continue;
            if (b.group !== last) {
                out.push({ head: true, group: b.group, keys: "", does: b.group, command: "" });
                last = b.group;
            }
            out.push({ head: false, group: b.group, keys: b.keys, does: b.does, command: b.command });
        }
        return out;
    }
    readonly property int keyCount: win.keyRows.filter(function (r) { return !r.head; }).length
    function keyMenu(r) {
        if (!r || r.head)
            return;
        var rows = [{ label: qsTr("Copy the shortcut"), icon: "key", action: function () { win.copy(r.keys); } },
                    { label: qsTr("Copy “%1 — %2”").arg(r.keys).arg(r.does.length > 28 ? r.does.slice(0, 28) + "…" : r.does), icon: "clip", action: function () { win.copy(r.keys + " — " + r.does); } }];
        if (r.command.length)
            rows.push({ label: qsTr("Copy the command it runs"), icon: "clip", action: function () { win.copy(r.command); } });
        rows.push({ separator: true },
                  { label: qsTr("Copy the whole list"), icon: "list", action: function () { win.copy(win.keyRows.map(function (x) { return x.head ? "\n" + x.does.toUpperCase() : x.keys + "\t" + x.does; }).join("\n").trim()); win.note = qsTr("Shortcut list copied"); } });
        Menu.openAtPointer(rows, null, r.keys, 0, 0);
    }
    HelperAsk {
        id: bindsAsk
        onAnswered: function (text) {
            var j = win.answer(text), good = j !== null && j.ok === true && Array.isArray(j.binds);
            win.binds = good ? j.binds : [];
            win.bindsError = good ? "" : j !== null && j.ok === false && j.error ? String(j.error) : qsTr("The shortcut list could not be read.");
            win.bindsLoaded = true;
        }
    }
    HelperAsk {
        id: exportAsk
        onAnswered: function (text) {
            var j = win.answer(text);
            if (j && j.ok === true) { win.lastExport = j.path; win.note = qsTr("Saved to Downloads: %1").arg(String(j.path).replace(/^.*\//, "")); }
            else win.note = j && j.error ? String(j.error) : qsTr("Could not save the page.");
        }
    }

    readonly property string pageCat: {
        for (var i = 0; i < win.topics.length; i++)
            if (win.topics[i].slug === win.slug) return win.topics[i].category || "";
        return "";
    }

    // a panel: the Board's line round it, its name in the line; where the look draws no lines on the glass, a plate
    component Pane: BoardFrame {
        id: pane
        default property alias inside: paneIn.data
        property int need: 0                      // what stands in it needs this much height
        readonly property int over: (pane.on ? pane.inset : Theme.lhLabel) + Theme.s4
        implicitHeight: pane.need + pane.over + Theme.s5
        SetEtch { visible: !pane.on; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
        AppCap { visible: !pane.on && pane.title !== ""; x: Theme.s5; y: Theme.s3; label: pane.title }
        Item { id: paneIn; x: pane.on ? pane.lead : Theme.s5; y: pane.over; width: pane.width - 2 * x; height: pane.height - pane.over - Theme.s5 }
    }
    // one large thin figure with its unit
    component Figure: Item {
        id: figI
        property string n: ""
        property string unit: ""
        property int px: Theme.typePx(56)
        implicitWidth: figN.implicitWidth + Theme.s3 + figU.implicitWidth
        implicitHeight: figN.implicitHeight
        Accessible.role: Accessible.StaticText
        Accessible.name: figI.n + " " + figI.unit
        Text { id: figN; textFormat: Text.PlainText; text: figI.n; color: Theme.swaText; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: figI.px; font.weight: Theme.swaHeroW(Font.DemiBold); renderType: Theme.textCrisp }
        MbT { id: figU; anchors.left: figN.right; anchors.leftMargin: Theme.s3; anchors.baseline: figN.baseline; px: 14; tone: 2; text: figI.unit }
    }
    // THE SPINES: one for each of these pages, in the book's order. Read lately = lit, bookmarked = a point over it.
    component Spines: Row {
        id: sps
        property var pages: []
        property int each: 12
        property string now: ""                   // the page that is open
        Repeater {
            model: sps.pages
            delegate: Item {
                id: sp
                required property var modelData
                readonly property bool on: sps.now !== "" ? sps.now === sp.modelData.slug : win.recent.indexOf(sp.modelData.slug) >= 0
                width: sps.each; height: sps.height
                Accessible.role: Accessible.Button
                Accessible.name: sp.modelData.title
                Accessible.onPressAction: win.go(sp.modelData.slug)
                Rectangle {
                    x: Math.floor((parent.width - width) / 2); width: Math.max(2, Math.round(sps.each * (sps.height < 24 ? 0.5 : 0.62))); y: spHov.hovered ? 0 : sps.height < 24 ? 2 : 5; height: parent.height - y
                    radius: 1; antialiasing: true
                    color: Theme.soften(Theme.mbW, sp.on ? 0.86 : spHov.hovered ? 0.42 : 0.10)
                    border.width: width > 4 ? 1 : 0; border.color: Theme.soften(Theme.mbW, sp.on || spHov.hovered ? 0.9 : 0.34)
                    Behavior on y { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durQuick } }
                }
                Rectangle { visible: win.isMarked(sp.modelData.slug); anchors.horizontalCenter: parent.horizontalCenter; y: 0; width: 3; height: 3; radius: 1.5; color: Theme.mbW }
                HoverHandler { id: spHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: win.go(sp.modelData.slug) }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.topicMenu({ kind: "topic", slug: sp.modelData.slug, title: sp.modelData.title }) }
                KitTip { mx: Theme.mx; side: "above"; hovered: spHov.hovered; text: sp.modelData.title }
            }
        }
    }
    // a line of a list in a panel: a word that opens something
    component Line: Item {
        id: ln
        property string text: ""
        property string icon: ""
        property bool on: false
        property int indent: 0
        property string sub: ""
        signal hit()
        signal menu()
        implicitHeight: 30
        Accessible.role: Accessible.Button
        Accessible.name: ln.text
        Accessible.onPressAction: ln.hit()
        Rectangle { anchors.fill: parent; anchors.margins: 1; radius: Theme.r1; antialiasing: true; color: Theme.mbA(ln.on ? 0.12 : lnHov.hovered ? 0.07 : 0) }
        SetGlyph { visible: ln.icon !== ""; mx: Theme.mx; x: Theme.s3 + ln.indent; anchors.verticalCenter: parent.verticalCenter; name: ln.icon; size: 14; color: Theme.swaTextSoft }
        Text { id: lnT; x: Theme.s3 + ln.indent + (ln.icon !== "" ? 22 : 0); width: Math.min(Math.ceil(implicitWidth), ln.width - x - Theme.s3); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: ln.text; color: ln.on || lnHov.hovered ? Theme.swaText : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        MbT { visible: ln.sub !== "" && Math.ceil(implicitWidth) <= ln.width - x - Theme.s3; x: lnT.x + lnT.width + Theme.s5; anchors.baseline: lnT.baseline; px: 11; tone: 2; text: ln.sub }
        HoverHandler { id: lnHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: ln.hit() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: ln.menu() }
    }
    // A KEYBOARD, DRAWN. Every key the desktop listens for has a clearer edge; the chosen shortcut's keys are lit.
    component KeyBoard: Item {
        id: kb
        property var down: []                     // the keys of the chosen shortcut
        readonly property var used: { var o = {}; for (var i = 0; i < win.binds.length; i++) String(win.binds[i].keys).split("+").forEach(function (k) { o[k] = true; }); return o; }
        readonly property var plan: [
            [["Esc", 1], ["F1", 1], ["F2", 1], ["F3", 1], ["F4", 1], ["F5", 1], ["F6", 1], ["F7", 1], ["F8", 1], ["F9", 1], ["F10", 1], ["F11", 1], ["F12", 1], ["PrtSc", 1], ["Del", 1]],
            [["\u0060", 1], ["1", 1], ["2", 1], ["3", 1], ["4", 1], ["5", 1], ["6", 1], ["7", 1], ["8", 1], ["9", 1], ["0", 1], ["-", 1], ["=", 1], ["Backspace", 2]],
            [["Tab", 1.5], ["Q", 1], ["W", 1], ["E", 1], ["R", 1], ["T", 1], ["Y", 1], ["U", 1], ["I", 1], ["O", 1], ["P", 1], ["[", 1], ["]", 1], ["\\", 1.5]],
            [["Caps", 1.75], ["A", 1], ["S", 1], ["D", 1], ["F", 1], ["G", 1], ["H", 1], ["J", 1], ["K", 1], ["L", 1], [";", 1], ["'", 1], ["Enter", 2.25]],
            [["Shift", 2.25], ["Z", 1], ["X", 1], ["C", 1], ["V", 1], ["B", 1], ["N", 1], ["M", 1], [",", 1], [".", 1], ["/", 1], ["Shift", 2.75]],
            [["Ctrl", 1.25], ["Super", 1.25], ["Alt", 1.25], ["Space", 4.75], ["Alt", 1.25], ["Ctrl", 1.25], ["←", 1], ["↑", 1], ["↓", 1], ["→", 1]]]
        readonly property real u: Math.floor(Math.min(width / 15, height / 6))
        Accessible.role: Accessible.Graphic
        Accessible.name: kb.down.length ? qsTr("A keyboard with %1 lit").arg(kb.down.join(" + ")) : qsTr("A keyboard")
        Column {
            anchors.centerIn: parent
            Repeater {
                model: kb.plan
                delegate: Row {
                    id: kbRow
                    required property var modelData
                    Repeater {
                        model: kbRow.modelData
                        delegate: Item {
                            id: ky
                            required property var modelData
                            readonly property bool on: kb.down.indexOf(ky.modelData[0]) >= 0
                            readonly property bool use: kb.used[ky.modelData[0]] === true
                            width: ky.modelData[1] * kb.u; height: kb.u
                            Rectangle {
                                anchors.fill: parent; anchors.margins: kb.u > 26 ? 2 : 1
                                radius: 3; antialiasing: true
                                color: Theme.soften(Theme.mbW, ky.on ? 0.90 : 0.03)
                                border.width: 1; border.color: Theme.soften(Theme.mbW, ky.on ? 1 : ky.use ? 0.42 : 0.14)
                                Behavior on color { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durQuick } }
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: kb.u >= 18
                                textFormat: Text.PlainText; text: ky.modelData[0]
                                color: ky.on ? Theme.swaVoid : Theme.soften(Theme.mbW, ky.use ? 0.78 : 0.34)
                                font.family: Theme.fUi; font.pixelSize: ky.modelData[0].length > 1 ? Math.min(11, Math.round(kb.u * 0.30)) : Math.min(13, Math.round(kb.u * 0.38))
                                font.weight: ky.on ? Font.DemiBold : Font.Normal
                                renderType: Theme.textCrisp
                            }
                        }
                    }
                }
            }
        }
    }

    // a Home tile
    component Tile: Item {
        id: tile
        property string icon: "book"
        property string title: ""
        property string sub: ""
        property bool hot: false
        signal tapped()
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        property int lines: 3
        // as high as its words, and as its neighbours in the row (T-0276: in a narrow window the third line stood outside)
        implicitHeight: Math.max(62, tileCol.implicitHeight + 2 * Theme.s4)
        Layout.fillHeight: true
        HoverHandler { id: tileHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: tile.tapped() }
        // T-0218: a card is the glass with the Board's line round it; it wakes under the pointer
        BoardFrame { anchors.fill: parent; lit: tileHov.hovered }
        SetEtch { visible: !Theme.mxBleed; bleed: Theme.mxBleed; mx: Theme.mx
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: tileHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
            fill: tileHov.hovered ? FaceKit.instWash : FaceKit.a(Theme.swaVoid, 0.34)
        }
        ColumnLayout {
            id: tileCol
            anchors.fill: parent
            anchors.margins: Theme.s4
            anchors.leftMargin: Theme.s5
            spacing: Theme.s1
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                GlyphIcon { name: tile.icon; size: 16; color: tile.hot ? Theme.swaWeave : win.ice }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: tile.title
                    color: Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.fillHeight: true
                textFormat: Text.PlainText
                text: tile.sub
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                maximumLineCount: tile.lines
                elide: Text.ElideRight
            }
        }
    }
    // one tip a day, an existing line of the book, with a key for the next one
    component TipPane: Pane {
        id: tipP
        title: qsTr("Tip of the day")
        note: win.tipNow ? win.tipNow.title : ""
        need: Math.max(tipT.implicitHeight, 28)
        lit: tipHov.hovered
        Text {
            id: tipT
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - tipNext.width - Theme.s5
            wrapMode: Text.WordWrap; maximumLineCount: 4; elide: Text.ElideRight
            textFormat: Text.PlainText
            text: win.tipNow ? win.tipNow.text : ""
            color: Theme.swaTextValue
            font.family: Theme.fUi; font.pixelSize: Theme.tBody
            renderType: Theme.textCrisp
            HoverHandler { id: tipHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: if (win.tipNow) win.go(win.tipNow.slug) }
        }
        SetButton { id: tipNext; visible: win.tipNow !== null; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; small: true; ghost: true; text: qsTr("Next tip"); onClicked: win.tipShift = win.tipShift + 1 }
    }
    // an app on the shelf: its own icon and light, its name; a button that opens the app's page
    component ShelfApp: Item {
        id: sa
        property string slug: ""
        property string icon: ""
        property string name: ""
        width: 88; height: 70
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: qsTr("%1: read its page").arg(sa.name)
        Accessible.focusable: true
        Accessible.onPressAction: win.go(sa.slug)
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { win.go(sa.slug); e.accepted = true; }
            else if (e.key === Qt.Key_Menu) { win.topicMenu({ kind: "topic", slug: sa.slug, title: win.titleOf(sa.slug) }); e.accepted = true; }
        }
        HoverHandler { id: saHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: saTap; onTapped: win.go(sa.slug) }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.topicMenu({ kind: "topic", slug: sa.slug, title: win.titleOf(sa.slug) }) }
        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: saHov.hovered; pressed: saTap.pressed }
        FocusRing { anchors.fill: parent; radius: Theme.r2; active: sa.activeFocus }
        OwnKit.Mark {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2
            size: 36
            icon: sa.icon
            glyph: "book"
            glow: saHov.hovered || sa.activeFocus ? 0.44 : 0.30
            reach: 2.3
            scale: saTap.pressed ? 0.96 : 1
        }
        Text {
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            y: 2 + 36 + 2
            width: parent.width
            wrapMode: Text.WordWrap; maximumLineCount: 2; lineHeight: 0.95
            horizontalAlignment: Text.AlignHCenter
            text: sa.name
            color: saHov.hovered || sa.activeFocus ? Theme.swaTextValue : Theme.swaTextSoft
            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }
    component SecHead: Text {
        id: secHead
        // T-0215: the Control Board's wine line after the section's name (BoardRule)
        BoardRule { x: Math.ceil(secHead.contentWidth); width: Math.max(0, secHead.width - x); height: secHead.height }
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        Layout.topMargin: Theme.s4
        color: FaceKit.instDim
        font.family: Theme.swaNum; font.features: Theme.swaTnum
        font.pixelSize: Theme.instTLabel
        font.weight: Font.DemiBold
        font.letterSpacing: 0.14 * Theme.instTLabel
    }

    Item {
        id: keyHost
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev); }
        // the mouse's own back / forward buttons, anywhere in the window
        TapHandler { acceptedButtons: Qt.BackButton | Qt.ForwardButton; onTapped: function (ep) { if (ep.button === Qt.BackButton) win.back(); else win.forward(); } }
    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        ColumnLayout {
            Layout.preferredWidth: 280
            Layout.maximumWidth: 280
            Layout.fillHeight: true
            spacing: Theme.s3
            SetField {
                FieldMenu { target: parent.inputItem }
                id: qField
                placeholder: qsTr("Search the whole book  (Ctrl+K)")
                onEdited: function (t) { win.query = t; }
                onAccepted: { if (win.hits.length) { win.go(win.hits[0].slug); keyHost.forceActiveFocus(); } }
                inputItem.Keys.onDownPressed: function (e) { keyHost.forceActiveFocus(); win.step(1); e.accepted = true; }
                inputItem.Keys.onEscapePressed: function (e) {
                    if (qField.text.length) { qField.text = ""; win.query = ""; e.accepted = true; }
                    else e.accepted = false;     // empty: let Esc close the window
                }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Flickable {
                    id: topFlick
                    anchors.fill: parent
                    anchors.bottomMargin: lostCard.visible ? lostCard.height + Theme.s3 : 0
                    anchors.rightMargin: Theme.s4
                    clip: true
                    contentWidth: width
                    contentHeight: topCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: topCol
                        width: parent.width
                        spacing: 0
                        Repeater {
                            model: win.rows
                            delegate: Loader {
                                id: rowItem
                                required property var modelData
                                width: topCol.width
                                sourceComponent: modelData.kind === "head" ? headC
                                               : modelData.kind === "hit" ? hitC : topicC
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.topicMenu(rowItem.modelData) }
                                Component {
                                    id: headC
                                    AppNav { cap: rowItem.modelData.title }
                                }
                                Component {
                                    id: topicC
                                    AppNav {
                                        icon: rowItem.modelData.icon || "book"
                                        label: rowItem.modelData.title
                                        current: rowItem.modelData.slug === win.slug
                                        onTapped: { win.go(rowItem.modelData.slug); keyHost.forceActiveFocus(); }
                                    }
                                }
                                Component {
                                    id: hitC
                                    AppRow {
                                        icon: "search"
                                        title: rowItem.modelData.title
                                        sub: rowItem.modelData.snippet
                                        selected: rowItem.modelData.slug === win.slug
                                        onTapped: win.go(rowItem.modelData.slug)
                                    }
                                }
                            }
                        }
                    }
                }
                ScrollRail {
                    flick: topFlick
                    anchors.right: parent.right
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                }
                SetEmpty {
                    readonly property bool answered: win.hitsFor === win.query.trim() && !searchAsk.open
                    visible: win.searchOn && win.hits.length === 0 && (answered ? !win.searchFailed : searchAsk.slow)
                    anchors.fill: parent
                    icon: "search"
                    title: answered ? qsTr("Nothing in the book matches") : qsTr("Searching…")
                    text: answered ? qsTr("Try fewer words, or the name of the app.") : ""
                }
                SetEmpty {
                    visible: win.searchOn && win.searchFailed && !searchAsk.open && win.hitsFor === win.query.trim()
                    anchors.fill: parent
                    icon: "warn"; error: true
                    title: qsTr("The search did not work")
                    text: qsTr("The book could not be searched. It may still have a page about this.")
                    SetButton { small: true; icon: "redo"; text: qsTr("Try again"); onClicked: win.runSearch() }
                }
                // the list of pages did not come: said here too, for beside the shortcuts or a single page nothing else says it
                SetEmpty {
                    id: lostCard
                    visible: win.listLost && !win.searchOn
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    compact: true
                    icon: "warn"; error: true
                    title: qsTr("The pages could not be listed")
                    SetButton { small: true; icon: "redo"; text: listAsk.open ? qsTr("Trying…") : qsTr("Try again"); onClicked: if (!listAsk.open) win.refresh() }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3
            AppBar {
                Layout.fillWidth: true
                SetButton { small: true; ghost: true; icon: "chevl"; enabled: win.canBack; onClicked: win.back() }
                SetButton { small: true; ghost: true; icon: "chev"; enabled: win.canFwd; onClicked: win.forward() }
                SetButton { small: true; ghost: true; icon: "home"; enabled: !win.isHome; onClicked: win.go("@home") }
                AppDiv {}
                OwnKit.Mark { visible: win.pageIcon !== ""; size: 32; icon: win.pageIcon; glow: 0.30; reach: 2.4 }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: win.isHome ? qsTr("How can we help?") : win.pageTitle; color: Theme.swaTextValue
                        font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold
                    }
                    Text {
                        renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: win.isHome ? (win.topics.length > 0 ? qsTr("%1 pages · search on the left, or pick a place to start").arg(win.topics.length) + "\u009C" + qsTr("%1 pages").arg(win.topics.length) : win.listLost ? qsTr("The book could not be read") : qsTr("Reading the book…"))
                              : (win.isKeys ? (win.bindsLoaded && win.bindsError.length ? qsTr("The shortcuts could not be read") : win.bindsLoaded ? qsTr("%1 shortcuts, read live from the desktop").arg(win.keyCount) + "\u009C" + qsTr("%1 shortcuts").arg(win.keyCount) : qsTr("Reading the desktop's shortcuts…"))
                                 : (win.pageCat.length ? win.pageCat : qsTr("Help")) + (win.bookAt >= 0 && (win.pageIcon === "" || win.width >= 1180) ? qsTr("  ·  topic %1 of %2").arg(win.bookAt + 1).arg(win.book.length) : ""))
                        color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                    }
                }
                trailing: [
                    SetButton { visible: win.pageApp !== null; small: true; icon: "apps"; text: win.pageApp ? qsTr("Open %1").arg(win.pageApp[0]) : ""; onClicked: win.pageApp[1]() },
                    SetButton { visible: win.isTopic; small: true; ghost: !win.isMarked(win.slug); icon: "star"; onClicked: win.toggleMark(win.slug) },
                    SetButton { visible: win.isTopic && win.headings.length > 1; small: true; ghost: true; icon: "list"; onClicked: win.outlineMenu() },
                    SetButton { visible: win.isTopic; small: true; ghost: true; icon: "search"; tip: qsTr("Find in page"); keys: "Ctrl+F"; onClicked: win.openFind() },
                    SetButton { visible: !win.isHome; small: true; ghost: true; icon: "minus"; tip: qsTr("Zoom out"); onClicked: win.setZoom(win.zoom - 0.1) },
                    SetButton { visible: !win.isHome; small: true; ghost: true; icon: "plus"; tip: qsTr("Zoom in"); onClicked: win.setZoom(win.zoom + 0.1) },
                    SetButton { visible: win.isTopic; small: true; ghost: true; icon: "more"; onClicked: win.pageMenu() }
                ]
            }
            // one line of feedback (saved / copied / bookmarked), with the file it wrote
            RowLayout {
                Layout.fillWidth: true
                visible: win.note.length > 0
                spacing: Theme.s3
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: win.note
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                SetButton {
                    visible: win.lastExport.length > 0 && win.note.indexOf(qsTr("Saved")) === 0
                    small: true; ghost: true
                    text: qsTr("Show in Files")
                    onClicked: Quickshell.execDetached(["qs", "ipc", "call", "files", "at", win.lastExport.replace(/\/[^\/]*$/, "")])
                }
            }
            // find on this page
            RowLayout {
                Layout.fillWidth: true
                visible: win.findOn
                spacing: Theme.s3
                SetField {
                    id: findField
                    Layout.fillWidth: true
                    placeholder: qsTr("Find on this page")
                    onEdited: function (t) { win.findText = t; win.runFind(); }
                    onAccepted: win.findStep(1)
                    inputItem.Keys.onPressed: function (e) {
                        if (e.key === Qt.Key_Escape) { win.closeFind(); e.accepted = true; }
                        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) { win.findStep(-1); e.accepted = true; }
                        else if (e.key === Qt.Key_F3) { win.findStep((e.modifiers & Qt.ShiftModifier) ? -1 : 1); e.accepted = true; }
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText
                    text: win.findText.length === 0 ? "" : (win.findHits.length ? qsTr("%1 of %2").arg(win.findAt + 1).arg(win.findHits.length) : qsTr("not on this page"))
                    color: win.findText.length && !win.findHits.length ? Theme.swaWeaveGlow : FaceKit.instMuted
                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                    font.pixelSize: Theme.tCaption
                }
                SetButton { small: true; ghost: true; icon: "prev"; enabled: win.findHits.length > 1; onClicked: win.findStep(-1) }
                SetButton { small: true; ghost: true; icon: "next"; enabled: win.findHits.length > 1; onClicked: win.findStep(1) }
                SetButton { small: true; ghost: true; icon: "x"; onClicked: win.closeFind() }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // ── HOME ─────────────────────────────────────────────────
                Flickable {
                    id: homeFlick
                    anchors.fill: parent
                    anchors.rightMargin: Theme.s4
                    visible: win.isHome
                    clip: true
                    contentWidth: width
                    contentHeight: homeCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: homeCol
                        readonly property bool broad: width >= 1000
                        readonly property bool slim: width < 560          // T-0276: the figure stands over the parts, not beside them: they ran out through the frame
                        width: parent.width
                        height: Math.max(implicitHeight, homeFlick.height)
                        spacing: Theme.s4

                        // T-0270: the book, drawn: what Help leads with. In a wide window what was read last stands under its figure.
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.maximumHeight: homeCol.broad ? 1e6 : implicitHeight + 90
                            spacing: homeCol.spacing
                            Pane {
                                id: bookPane
                                Layout.fillWidth: true; Layout.fillHeight: true
                                title: qsTr("The book")
                                note: win.topics.length > 0 ? qsTr("%1 parts").arg(win.catCards.length) : ""
                                need: Math.max(8, win.catCards.length) * 21 + (homeCol.slim ? bookFig.height + Theme.s4 : 0)
                                SetFailStrip {
                                    visible: win.listLost
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    line: qsTr("The book could not be read")
                                    busy: listAsk.open
                                    onRetry: win.refresh()
                                }
                                Column {
                                    id: bookWords
                                    visible: !win.listLost
                                    width: homeCol.slim ? parent.width : homeCol.broad ? 290 : 148
                                    spacing: Theme.s2
                                    Figure { id: bookFig; n: win.topics.length > 0 ? String(win.topics.length) : "–"; unit: qsTr("pages"); px: Theme.typePx(homeCol.broad ? 84 : 56) }
                                    MbT { visible: !homeCol.slim; width: parent.width; elide: Text.ElideRight; px: 12; tone: 1; text: win.recent.length > 0 ? qsTr("%1 read lately").arg(win.recent.length) : qsTr("None read yet") }
                                    MbT { visible: !homeCol.slim; width: parent.width; elide: Text.ElideRight; px: 12; tone: 2; text: win.marks.length > 0 ? qsTr("%1 bookmarked").arg(win.marks.length) : qsTr("Ctrl D bookmarks one") }
                                }
                                Column {
                                    visible: homeCol.slim && !win.listLost
                                    x: bookFig.implicitWidth + Theme.s7; width: parent.width - x
                                    y: Math.round((bookFig.height - height) / 2)
                                    spacing: Theme.s2
                                    MbT { width: parent.width; elide: Text.ElideRight; px: 12; tone: 1; text: win.recent.length > 0 ? qsTr("%1 read lately").arg(win.recent.length) : qsTr("None read yet") }
                                    MbT { width: parent.width; elide: Text.ElideRight; px: 12; tone: 2; text: win.marks.length > 0 ? qsTr("%1 bookmarked").arg(win.marks.length) : qsTr("Ctrl D bookmarks one") }
                                }
                                // what was marked and what was read last, as much as fits
                                Column {
                                    id: lately
                                    visible: homeCol.broad && !win.listLost
                                    readonly property var list: win.marks.map(function (m) { return { icon: "star", slug: m }; }).concat(win.recent.filter(function (r) { return !win.isMarked(r); }).map(function (r) { return { icon: "clock", slug: r }; }))
                                    readonly property int fits: Math.max(0, Math.floor((parent.height - y - 24) / 30))
                                    x: -Theme.s3; y: bookWords.height + Theme.s7
                                    width: bookWords.width
                                    SecHead { x: Theme.s3; width: parent.width - x; height: 24; text: qsTr("LATELY READ") }
                                    Repeater {
                                        model: homeCol.broad ? lately.list.slice(0, lately.fits) : []
                                        delegate: Line { required property var modelData; width: lately.width; icon: modelData.icon; text: win.titleOf(modelData.slug); sub: win.topicOf(modelData.slug) ? win.topicOf(modelData.slug).category : ""; onHit: win.go(modelData.slug); onMenu: win.topicMenu({ kind: "topic", slug: modelData.slug, title: win.titleOf(modelData.slug) }) }
                                    }
                                    MbT { visible: lately.list.length === 0; x: Theme.s3; topPadding: Theme.s3; px: 12; tone: 2; text: qsTr("The pages you read stand here") }
                                }
                                ColumnLayout {
                                    id: parts
                                    x: homeCol.slim ? 0 : bookWords.width + Theme.s5; width: parent.width - x
                                    y: homeCol.slim ? bookFig.height + Theme.s4 : 0; height: parent.height - y
                                    spacing: 0
                                    readonly property int nameW: homeCol.broad ? 270 : 120
                                    readonly property int most: win.catCards.reduce(function (a, c) { return Math.max(a, c.count); }, 1)
                                    readonly property int each: Math.max(3, Math.min(46, Math.floor((width - parts.nameW - 34) / parts.most)))
                                    Repeater {
                                        model: win.catCards
                                        delegate: Item {
                                            id: part
                                            required property var modelData
                                            required property int index
                                            readonly property bool two: height >= 40 && homeCol.broad
                                            Layout.fillWidth: true; Layout.fillHeight: true
                                            Layout.minimumHeight: 21; Layout.preferredHeight: 21; Layout.maximumHeight: 92
                                            Rectangle { visible: part.index > 0; width: parent.width; height: Theme.hair; color: Theme.soften(Theme.wineLine, 0.45) }
                                            Item {
                                                width: parts.nameW; height: parent.height
                                                Accessible.role: Accessible.Button
                                                Accessible.name: part.modelData.name
                                                Accessible.onPressAction: win.go(part.modelData.first)
                                                Column {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: parent.width - Theme.s4
                                                    Text { width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: part.modelData.name; color: partHov.hovered ? Theme.swaText : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: part.two ? Theme.tBody : Theme.tLabel; font.weight: Font.Medium; renderType: Theme.textCrisp }
                                                    MbT { visible: part.two; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; px: 11; tone: 2; text: part.modelData.titles.replace(/ · /g, "\u00a0· ") }
                                                }
                                                HoverHandler { id: partHov; cursorShape: Qt.PointingHandCursor }
                                                TapHandler { onTapped: win.go(part.modelData.first) }
                                            }
                                            Spines { id: partSpines; x: parts.nameW; y: Theme.s1; height: parent.height - 2 * y; each: parts.each; pages: win.topics.filter(function (t) { return t.category === part.modelData.name; }) }
                                            MbT { x: parts.nameW + partSpines.width + Theme.s4; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 2; text: String(part.modelData.count) }
                                        }
                                    }
                                }
                            }
                        }
                        // T-0147: the stage. What Help opens on: the apps this book has a page about, each as itself.
                        Item {
                            id: shelfStage
                            visible: win.shelf.length > 0
                            Layout.fillWidth: true
                            implicitHeight: shelfCol.implicitHeight + Theme.s3 + Theme.s2 + shelfPlate.inset
                            Accessible.role: Accessible.Grouping
                            Accessible.name: qsTr("The apps in this book")
                            HoverHandler { id: shelfHov }
                            OwnKit.Plate { id: shelfPlate; anchors.fill: parent; radius: Theme.r3; lit: shelfHov.hovered; title: qsTr("The apps in this book"); note: String(win.shelf.length) }
                            Column {
                                id: shelfCol
                                x: Theme.s4; y: Theme.s3 + shelfPlate.inset
                                width: parent.width - 2 * Theme.s4
                                spacing: Theme.s2
                                Row {
                                    visible: !Theme.mxBleed          // on the black glass they stand in the frame's line
                                    spacing: Theme.s3
                                    SecHead { Layout.topMargin: 0; text: qsTr("THE APPS IN THIS BOOK") }
                                    Text {
                                        renderType: Theme.textCrisp; textFormat: Text.PlainText
                                        text: String(win.shelf.length)
                                        color: FaceKit.instDim
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.instTLabel
                                    }
                                }
                                Flow {
                                    id: shelfFlow
                                    width: parent.width
                                    // as few rows as fit, and the apps shared out evenly among them
                                    readonly property int most: Math.max(1, Math.floor(width / 70))
                                    readonly property int across: Math.max(1, Math.ceil(win.shelf.length / Math.ceil(win.shelf.length / shelfFlow.most)))
                                    Repeater {
                                        model: win.shelf
                                        ShelfApp { required property var modelData; width: Math.floor(shelfFlow.width / shelfFlow.across); slug: modelData.slug; icon: modelData.icon; name: modelData.name }
                                    }
                                }
                            }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: homeCol.width >= 1100 ? 6 : homeCol.slim ? 2 : 3
                            Layout.fillHeight: false
                            columnSpacing: homeCol.spacing; rowSpacing: homeCol.spacing
                            Tile { icon: "home"; title: qsTr("Start here"); sub: qsTr("The first ten minutes: the bar, Start, windows and where things are."); onTapped: win.goFirst(win.firstOf("Start here", win.book[0] || "")) }
                            Tile { icon: "star"; title: qsTr("What's new"); sub: qsTr("Everything that changed lately, with a pointer to each."); onTapped: win.goFirst(win.topicOf("whats-new") ? "whats-new" : win.firstOf("What's new", win.book[0] || "")) }
                            Tile { icon: "key"; title: qsTr("Keyboard shortcuts"); sub: qsTr("Every shortcut this desktop listens for right now."); onTapped: win.go("@keys") }
                            Tile { icon: "warn"; hot: true; title: qsTr("Something is wrong"); sub: qsTr("Condition's health checks: what is failing, and the fix."); onTapped: win.troubleshoot() }
                            Tile { icon: "help"; title: qsTr("Take the tour"); sub: qsTr("A guided walk: Start, search, the flyout, the widgets."); onTapped: Bus.openTour() }
                            Tile { icon: "user"; title: qsTr("Run the welcome again"); sub: qsTr("Your picture, Wi-Fi, wallpaper and privacy choices."); onTapped: Bus.openWelcome() }
                        }
                        TipPane { visible: win.tipNow !== null; Layout.fillWidth: true }
                        SecHead { visible: !homeCol.broad && win.marks.length > 0; text: qsTr("BOOKMARKS") }
                        Repeater {
                            model: homeCol.broad ? [] : win.marks
                            AppRow {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                icon: "star"
                                title: win.titleOf(modelData)
                                sub: win.topicOf(modelData) ? (win.topicOf(modelData).summary || win.topicOf(modelData).category || "") : ""
                                last: index === win.marks.length - 1
                                onTapped: win.go(modelData)
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.topicMenu({ kind: "mark", slug: parent.modelData, title: win.titleOf(parent.modelData) }) }
                            }
                        }
                        SecHead { visible: !homeCol.broad && win.recent.length > 0; text: qsTr("RECENTLY READ") }
                        Repeater {
                            model: homeCol.broad ? [] : win.recent
                            AppRow {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                icon: "clock"
                                title: win.titleOf(modelData)
                                sub: win.topicOf(modelData) ? (win.topicOf(modelData).summary || win.topicOf(modelData).category || "") : ""
                                last: index === win.recent.length - 1
                                onTapped: win.go(modelData)
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.topicMenu({ kind: "topic", slug: parent.modelData, title: win.titleOf(parent.modelData) }) }
                            }
                        }
                    }
                }
                ScrollRail { visible: win.isHome; flick: homeFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }

                // ── KEYBOARD SHORTCUTS, live ─────────────────────────────
                ColumnLayout {
                    anchors.fill: parent
                    visible: win.isKeys
                    spacing: Theme.s4
                    // T-0270: the keyboard leads; the chosen shortcut is lit on it and said beside it
                    Pane {
                        id: kbPane
                        readonly property var sel: { var r = win.keyRows[win.keySel]; return r && !r.head ? r : null; }
                        readonly property bool big: width >= 1000
                        Layout.fillWidth: true
                        title: qsTr("Shortcuts")
                        note: kbPane.sel ? kbPane.sel.group : ""
                        need: kbPane.big ? 270 : 168
                        Column {
                            id: kbWords
                            width: kbPane.big ? Math.round(parent.width * 0.22) : Math.max(150, parent.width - kbDraw.width - Theme.s6)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s2
                            Figure { n: win.bindsLoaded && !win.bindsError.length ? String(win.keyCount) : "–"; unit: win.keyQuery.trim() !== "" ? qsTr("match") : qsTr("shortcuts"); px: Theme.typePx(kbPane.big ? 84 : 48) }
                            Text { visible: kbPane.sel !== null; width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText; text: kbPane.sel ? String(kbPane.sel.keys).split("+").join(" + ") : ""; color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.Medium; renderType: Theme.textCrisp }
                            MbT { visible: kbPane.sel !== null; width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight; px: 12; tone: 1; text: kbPane.sel ? kbPane.sel.does : "" }
                        }
                        KeyBoard { id: kbDraw; x: kbPane.big ? Math.round((kbWords.width + parent.width - kbSplit.width - width) / 2) : parent.width - width; height: parent.height; width: Math.min(parent.width - 170, height * 2.5); down: kbPane.sel ? String(kbPane.sel.keys).split("+") : [] }
                        // how the shortcuts are shared out: each kind with its number, as long as it is many
                        Column {
                            id: kbSplit
                            readonly property var kinds: { var out = [], at = {}; win.keyRows.forEach(function (r) { if (r.head) return; if (at[r.group] === undefined) { at[r.group] = out.length; out.push({ name: r.group, n: 0 }); } out[at[r.group]].n++; }); return out; }
                            readonly property int most: kbSplit.kinds.reduce(function (a, k) { return Math.max(a, k.n); }, 1)
                            visible: kbPane.big
                            width: kbPane.big ? Math.round(parent.width * 0.22) : 0
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            Repeater {
                                model: kbPane.big ? kbSplit.kinds : []
                                delegate: Item {
                                    id: kind
                                    required property var modelData
                                    width: kbSplit.width; height: Math.min(34, Math.floor(kbSplit.parent.height / Math.max(1, kbSplit.kinds.length)))
                                    MbT { id: kindN; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 1; width: 112; elide: Text.ElideRight; text: kind.modelData.name }
                                    Rectangle { x: 120; anchors.verticalCenter: parent.verticalCenter; width: Math.max(2, Math.round((parent.width - 150) * kind.modelData.n / kbSplit.most)); height: 3; radius: 1.5; color: Theme.wineGraph }
                                    MbT { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; px: 12; tone: 0; text: String(kind.modelData.n) }
                                }
                            }
                        }
                    }
                    SetField {
                        id: keyField
                        Layout.fillWidth: true
                        placeholder: qsTr("Filter shortcuts — a key, or what it does  (Ctrl+F)")
                        onEdited: function (t) { win.keyQuery = t; win.keySel = 1; }
                        inputItem.Keys.onDownPressed: function (e) { keyHost.forceActiveFocus(); e.accepted = true; }
                        inputItem.Keys.onEscapePressed: function (e) {
                            if (keyField.text.length) { keyField.text = ""; win.keyQuery = ""; e.accepted = true; }
                            else { keyHost.forceActiveFocus(); e.accepted = true; }
                        }
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        // as many columns as have room, each with its share of the rows; the keys stand before what they do
                        Flickable {
                            id: keyList
                            readonly property int across: Math.max(1, Math.min(4, Math.floor(width / (400 * Math.max(1, win.zoom)))))
                            readonly property int per: Math.max(1, Math.ceil(win.keyRows.length / keyList.across))
                            readonly property int rowH: Math.round(28 * win.zoom)
                            readonly property int capsW: Math.round(166 * win.zoom)
                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: keyCols.height
                            boundsBehavior: Flickable.StopAtBounds
                            function show() {
                                var y = (win.keySel % keyList.per) * keyList.rowH;
                                if (y < keyList.contentY + keyList.rowH) keyList.contentY = Math.max(0, y - keyList.rowH);
                                else if (y + keyList.rowH > keyList.contentY + keyList.height) keyList.contentY = Math.min(Math.max(0, keyList.contentHeight - keyList.height), y + keyList.rowH - keyList.height);
                            }
                            Connections { target: win; function onKeySelChanged() { keyList.show(); } }
                            Row {
                                id: keyCols
                                spacing: Theme.s6
                                Repeater {
                                    model: win.isKeys ? keyList.across : 0
                                    delegate: Column {
                                        id: kcol
                                        required property int index
                                        width: Math.floor((keyList.width - Theme.s4 - (keyList.across - 1) * keyCols.spacing) / keyList.across)
                                        Repeater {
                                            model: win.keyRows.slice(kcol.index * keyList.per, (kcol.index + 1) * keyList.per)
                                            delegate: Item {
                                                id: krow
                                                required property var modelData
                                                required property int index
                                                readonly property int at: kcol.index * keyList.per + krow.index
                                                width: kcol.width
                                                height: keyList.rowH
                                                HoverHandler { id: kHov }
                                                TapHandler { id: rfTap1; enabled: !krow.modelData.head; onTapped: { win.keySel = krow.at; keyHost.forceActiveFocus(); } onDoubleTapped: { win.copy(krow.modelData.keys); win.note = qsTr("Shortcut copied"); } }
                                                TapHandler { enabled: !krow.modelData.head; acceptedButtons: Qt.RightButton; onTapped: { win.keySel = krow.at; win.keyMenu(krow.modelData); } }
                                                RoseFace {
                                                    plain: true; asRow: true; on: win.keySel === krow.at; pressed: rfTap1.pressed; hot: kHov.hovered
                                                    visible: !krow.modelData.head
                                                    anchors.fill: parent
                                                    anchors.topMargin: 1
                                                    anchors.bottomMargin: 1
                                                    radius: 5
                                                    color: win.keySel === krow.at ? FaceKit.instWashHot : (kHov.hovered ? FaceKit.instWash : "transparent")
                                                }
                                                SecHead { visible: krow.modelData.head; x: Theme.s3; width: parent.width - x; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2; text: String(krow.modelData.does).toUpperCase() }
                                                Row {
                                                    id: caps
                                                    visible: !krow.modelData.head
                                                    x: Theme.s3
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: Theme.s1
                                                    Repeater {
                                                        model: krow.modelData.head ? [] : String(krow.modelData.keys).split("+")
                                                        Rectangle {
                                                            required property string modelData
                                                            width: Math.max(height, capT.implicitWidth + 12)
                                                            height: Math.round(20 * win.zoom)
                                                            radius: 4; antialiasing: true
                                                            color: Theme.soften(Theme.mbW, 0.04)
                                                            border.width: 1
                                                            border.color: Theme.mxBleed ? Theme.soften(Theme.mbW, 0.24) : win.iceHair
                                                            Text {
                                                                id: capT
                                                                renderType: Theme.textCrisp
                                                                anchors.centerIn: parent
                                                                textFormat: Text.PlainText
                                                                text: parent.modelData
                                                                color: FaceKit.text
                                                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                                                font.pixelSize: Math.round(Theme.tMicro * win.zoom)
                                                            }
                                                        }
                                                    }
                                                }
                                                Text {
                                                    visible: !krow.modelData.head
                                                    renderType: Theme.textCrisp
                                                    x: Math.max(keyList.capsW, caps.x + caps.width + Theme.s4)
                                                    width: parent.width - x - Theme.s2
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    textFormat: Text.PlainText
                                                    text: krow.modelData.does
                                                    color: Theme.swaTextValue
                                                    font.family: Theme.fUi
                                                    font.pixelSize: Math.round(Theme.tLabel * win.zoom)
                                                    elide: Text.ElideRight
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        ScrollRail { flick: keyList; visible: keyList.contentHeight > keyList.height + 1; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        SetEmpty {
                            visible: win.bindsLoaded && win.keyCount === 0
                            anchors.fill: parent
                            icon: win.bindsError.length ? "warn" : "search"
                            title: win.bindsError.length ? qsTr("The shortcuts could not be read") : qsTr("No shortcut matches")
                            text: win.bindsError.length ? win.bindsError : qsTr("Try a key name (Super, Tab, F10) or a word for what it does.")
                        }
                    }
                }

                // ── A PAGE OF THE BOOK ───────────────────────────────────
                Flickable {
                    id: pageFlick
                    // T-0270: a line of words that can be read, not the whole width of the screen
                    readonly property bool beside: parent.width >= 900
                    x: beside ? Theme.s5 : 0
                    width: beside ? Math.min(parent.width - 300 - Theme.s6 - x, Math.round(820 * win.zoom)) : parent.width - Theme.s4
                    height: parent.height
                    visible: win.isTopic && !win.pageUnread
                    clip: true
                    contentWidth: width
                    contentHeight: pageCol.height
                    boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: pageCol
                        width: parent.width
                        spacing: Theme.s6
                        // selectable, copyable, its own right-click menu (Phase 10; it was a plain Text)
                        TextEdit {
                            id: pageText
                            width: parent.width
                            readOnly: true
                            selectByMouse: true
                            persistentSelection: true
                            text: win.shownBody   // plaintext-ok: bundled help pages (nyxus_help_content.py), never outside text
                            color: FaceKit.text
                            selectionColor: Theme.soften(Theme.swaAccFill, 0.40)
                            selectedTextColor: Theme.swaTextValue
                            font.family: Theme.fUi
                            font.pixelSize: Math.round(Theme.instTBody * win.zoom)
                            font.hintingPreference: Theme.textHint
                            renderType: Theme.textRender
                            wrapMode: TextEdit.WordWrap
                            textFormat: TextEdit.MarkdownText
                            onLinkActivated: function (link) { Qt.openUrlExternally(link); }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.pageMenu() }
                        }
                        // previous / next topic
                        RowLayout {
                            width: parent.width
                            visible: win.book.length > 1
                            SetButton {
                                visible: win.bookAt > 0
                                ghost: true; small: true; icon: "chevl"
                                text: win.bookAt > 0 ? win.titleOf(win.book[win.bookAt - 1]) : ""
                                onClicked: win.go(win.book[win.bookAt - 1])
                            }
                            Item { Layout.fillWidth: true }
                            SetButton {
                                visible: win.bookAt >= 0 && win.bookAt < win.book.length - 1
                                ghost: true; small: true; icon: "chev"
                                text: win.bookAt >= 0 && win.bookAt < win.book.length - 1 ? win.titleOf(win.book[win.bookAt + 1]) : ""
                                onClicked: win.go(win.book[win.bookAt + 1])
                            }
                        }
                    }
                }
                SetEmpty {
                    visible: win.pageUnread && (win.pageFault === "gone" || pageAsk.slow)
                    x: pageFlick.x; width: pageFlick.width; height: Math.min(parent.height, 360)
                    icon: win.pageFault === "gone" ? "search" : "book"
                    title: win.pageFault === "gone" ? qsTr("The book has no such page") : qsTr("Reading the page…")
                    text: win.pageFault === "gone" ? qsTr("Search on the left, or start from Home.") : ""
                }
                SetEmpty {
                    visible: win.pageUnread && win.pageFault === "unread"
                    x: pageFlick.x; width: pageFlick.width; height: Math.min(parent.height, 360)
                    icon: "warn"; error: true
                    title: qsTr("This page could not be read")
                    text: qsTr("Its text did not come. Another try may bring it.")
                    SetButton { small: true; icon: "redo"; text: qsTr("Try again"); onClicked: win.openSlug(win.slug) }
                }
                ScrollRail {
                    visible: pageFlick.visible
                    flick: pageFlick
                    x: pageFlick.beside ? pageFlick.x + pageFlick.width + Theme.s3 : parent.width - width
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                }
                // beside a page: where it stands in the book, its headings, and the other pages of its part
                Loader {
                    active: win.isTopic && pageFlick.beside
                    x: pageFlick.x + pageFlick.width + Theme.s6
                    width: parent.width - x; height: parent.height
                    sourceComponent: ColumnLayout {
                        id: aside
                        readonly property var kin: win.topics.filter(function (t) { return t.category === win.pageCat; })
                        spacing: Theme.s4
                        Pane {
                            visible: win.bookAt >= 0
                            Layout.fillWidth: true
                            title: qsTr("Page")
                            note: win.pageCat
                            need: 92
                            Figure { id: pageFig; n: String(win.bookAt + 1); unit: qsTr("of %1").arg(win.book.length); px: Theme.typePx(48) }
                            Spines { y: parent.height - height; height: 26; each: Math.max(4, Math.floor(parent.width / Math.max(1, win.topics.length))); pages: win.topics; now: win.slug }
                        }
                        Pane {
                            visible: win.headings.length > 1
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredHeight: implicitHeight; Layout.maximumHeight: implicitHeight; Layout.minimumHeight: 90
                            title: qsTr("On this page")
                            note: String(win.headings.length)
                            need: win.headings.length * 28
                            Flickable {
                                anchors.fill: parent; anchors.leftMargin: -Theme.s3; anchors.rightMargin: -Theme.s3; clip: true; boundsBehavior: Flickable.StopAtBounds
                                contentWidth: width; contentHeight: headCol.height
                                Column {
                                    id: headCol
                                    width: parent.width
                                    Repeater { model: win.headings; delegate: Line { required property var modelData; width: headCol.width; implicitHeight: 28; indent: modelData.level > 2 ? Theme.s5 : 0; text: modelData.text; onHit: win.jumpTo(modelData.text) } }
                                }
                            }
                        }
                        Pane {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 110
                            title: win.pageCat.length ? win.pageCat : qsTr("Help")
                            note: String(aside.kin.length)
                            Flickable {
                                id: kinFlick
                                anchors.fill: parent; anchors.leftMargin: -Theme.s3; anchors.rightMargin: -Theme.s3; clip: true; boundsBehavior: Flickable.StopAtBounds
                                contentWidth: width; contentHeight: kinCol.height
                                Column {
                                    id: kinCol
                                    width: parent.width
                                    Repeater { model: aside.kin; delegate: Line { required property var modelData; width: kinCol.width; text: modelData.title; on: modelData.slug === win.slug; sub: modelData.summary || ""; onHit: win.go(modelData.slug); onMenu: win.topicMenu({ kind: "topic", slug: modelData.slug, title: modelData.title }) } }
                                }
                            }
                            ScrollRail { flick: kinFlick; visible: kinFlick.contentHeight > kinFlick.height + 1; anchors.right: parent.right; anchors.rightMargin: -Theme.s4; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                }
            }
        }
    }
    }
}
