// Nyxus Suxyn — DROP-GLANCE: the top drop-down's sheet, in two pages (T-0248).
//
// The owner, Dec 25: "we need to give the top drop down either better then what it is more useful
// that loaded and has the works and it needs to match weather and sysmon", and to the plan of two
// pages the same evening: "yeah lets do the top drop down like you said to do".
//
//   PAGE 1 · GLANCE    useful before anything is clicked (DropBand.qml): the time and the day large,
//                      the sky now and its next hours, what comes next today; beside it the machine
//                      with its real last minutes; under it what runs right now (the song with its
//                      cover and controls, a script, a copy, a download, the updates, the battery);
//                      at the foot the lists: NOTIFICATIONS the largest (grouped by app, searched),
//                      then CLIPBOARD (click to copy, PIN to keep) and RECENT FILES (filter, or a path).
//   PAGE 2 · SCRIPTS   one click away: the editor (line numbers, syntax colour for sh / py / js / lua),
//                      Save to a path you choose, an explicit Run that executes YOUR file and shows
//                      stdout, stderr and the exit code beside it, and the recent scratch files.
// The page is remembered (the host keeps it with the draft). What is typed lives in this item, which
// is built once and never torn down: it is kept when the page changes and when the sheet closes, and
// a running script goes on and is shown on the first page.
//
// The sheet still hangs from the top edge (PullGlance owns the open mechanism) and still carries NO
// switches: those stay in the side panel. A reading opens its app; nothing else is launched from here.
//
// HOST CONTRACT. Like WidgetColumn, this file draws and routes nothing of its own: every value and
// every action comes from `host` (DropHost.qml live; an invented one in the harness). It reads only
// Theme + Prefs, starts no process, owns no window. Beside what DropBand.qml names, it uses on `host`:
//
//   pages      page  setPage(n)
//   scratch    scratchDir  scratchFiles:[{name,path,ago}]  draftText draftPath draftLang
//              loadSeq loadText loadPath loadLang          (bumped when a file is opened)
//              saveStatus  (string)  runBusy runOut runErr runExit runCmd runMs
//              setDraft(text,path,lang)  saveFile(path,text)  runScript(path,text,lang)
//              stopRun()  openScratch(path)  newScratchPath(lang)
//   files      recentFiles:[{name,sub,path}]  places:[{name,path}]   openPath(path)
//   clipboard  clipEntries:[{id,text,pinned,pinKey,kind}]  clipCopy(e) clipPin(e) clipWipe()
//   notices    notifHistory:[{app,summary,body,ts,urgent}]  clearHistory()
//
// © 2026 JOSEPH ANTHONY · NYX-J5W-2026-ANTHONY-LOCKED
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import "ScratchSyntax.js" as Syn

Item {
    id: g

    property var host: null

    // Keep the sheet open while the editor has the caret, a script runs, or the
    // owner pinned it open — PullGlance reads this before its move-away close.
    property bool pinned: false
    // Only a field of the page that is SHOWN counts: a field of the other page can never hold the sheet open (VER-0656).
    readonly property bool typing: g.page === 1 ? (ed.activeFocus || pathField.editing) : (filterField.editing || noteFilter.editing)
    readonly property bool keepOpen: g.pinned || g.typing || (g.host ? g.host.runBusy === true : false) || Menu.open

    // ── the two pages: 0 the glance, 1 the script editor. The host remembers the choice. ──
    readonly property int page: g.host && g.host.page === 1 ? 1 : 0
    function showPage(n) {
        if (!g.host) return;
        g.host.setPage(n === 1 ? 1 : 0);
        if (g.page === 1) ed.forceActiveFocus();
    }
    // VER-0656: THE KEYBOARD NEVER STAYS ON THE PAGE THAT IS NOT SHOWN. Qt Quick leaves the keyboard with an item
    // that was hidden, so after Scripts -> Glance the unseen editor went on taking every key: letters were typed
    // into the script and Ctrl+Enter ran it. Whenever the page changes, and whenever the keyboard moves, a focus
    // that sits anywhere on the hidden page (the editor, the path, a search field, a list, a button) is taken up
    // to the sheet itself, which answers no key: the state of a sheet that was just opened. It costs nothing at
    // rest; it runs only at those two moments.
    function _settleFocus() {
        var hidden = g.page === 1 ? glancePage : scriptPage;
        for (var p = g.Window.activeFocusItem; p; p = p.parent)
            if (p === hidden) { g.forceActiveFocus(); return; }
    }
    onPageChanged: g._settleFocus()
    Connections {
        target: g.Window.window
        function onActiveFocusItemChanged() { g._settleFocus(); }
    }

    // ── geometry ─────────────────────────────────────────────────────────
    // Under the black glass every part stands in the Control Board's frame (BoardFrame.qml) with its name in the line.
    // Everything is measured from the text sizes and from what the screen gives (`maxW`, `maxH`): at 1366 x 768 and with
    // Large text the same parts stand in the same order, each a little narrower, and the lists give up height first.
    readonly property bool framed: Theme.mxBleed
    readonly property int capH: Theme.lhLabel
    readonly property int inX: g.framed ? Theme.s5 : 0          // a part's own margin inside its frame
    readonly property int inTop: g.framed ? g.capH + Theme.s3 : 0
    readonly property int inFoot: g.framed ? Theme.s4 : 0
    property int maxW: 1920
    property int maxH: 1200
    readonly property int padX: Theme.s7          // 20
    readonly property int padTop: Theme.s5        // 12
    readonly property int padFoot: Theme.s6       // 16
    readonly property int colGap: Theme.s4        // 8 between frames
    readonly property int tabH: Theme.instBtnHSm + Theme.s2
    readonly property int sheetW: Math.max(960, Math.min(1560, g.maxW))
    readonly property int innerW: g.sheetW - g.padX * 2
    readonly property int bodyY: g.padTop + g.tabH + Theme.s4
    readonly property int listsWant: Math.round(Math.max(276, Math.min(336, g.maxH * 0.3)) * Math.min(1.4, Theme.typeScale))
    readonly property int listsMin: Math.round(168 * Math.min(1.4, Theme.typeScale))
    readonly property int fixedH: g.bodyY + band.implicitHeight + g.colGap + g.padFoot
    readonly property int sheetH: Math.max(g.fixedH + g.listsMin, Math.min(g.fixedH + g.listsWant, g.maxH))
    readonly property int bodyH: g.sheetH - g.bodyY - g.padFoot
    readonly property int listsH: g.bodyH - band.implicitHeight - g.colGap
    // the lists: notifications the largest, then the clipboard and the recent files
    readonly property int _lw: g.innerW - g.colGap * 2
    readonly property int wNotif: Math.round(g._lw * 0.44)
    readonly property int wClip: Math.round(g._lw * 0.28)
    readonly property int wFiles: g._lw - g.wNotif - g.wClip
    readonly property int noteRowH: Math.max(44, Theme.tLabel + Theme.tMicro + 1 + Theme.s7)
    // the editor's page: the scratch files, the editor, and what the script printed
    readonly property int wRecent: Math.round(Math.min(240, g.innerW * 0.16))
    readonly property int wOut: Math.round(g.innerW * 0.32)
    readonly property int gutterW: Math.round(g.monoPx * 3.2)

    width: g.sheetW
    height: g.sheetH

    // ── editor state (the live text lives HERE; the host keeps a draft copy) ──
    property string lang: "sh"
    property bool dirty: false
    property bool _loading: false
    readonly property string monoFamily: "JetBrainsMono Nerd Font Mono"
    readonly property int monoPx: Theme.typePx(13)
    // one line's pitch, measured from the real editor so the gutter can never drift from it
    readonly property real lineH: ed.lineCount > 0 && ed.contentHeight > 0 ? ed.contentHeight / ed.lineCount : 16

    function _stamp() { if (g.host) g.host.setDraft(ed.text, pathField.text, g.lang); }
    function _applyLoaded() {
        if (!g.host) return;
        g._loading = true;
        ed.text = g.host.loadText || "";
        pathField.text = g.host.loadPath || "";
        g.lang = g.host.loadLang || "sh";
        g.dirty = false;
        g._loading = false;
        g._stamp();
    }
    Connections {
        target: g.host
        ignoreUnknownSignals: true
        function onLoadSeqChanged() { g._applyLoaded(); }
    }
    Component.onCompleted: {
        if (!g.host) return;
        g._loading = true;
        ed.text = g.host.draftText || "";
        pathField.text = g.host.draftPath || "";
        g.lang = g.host.draftLang || "sh";
        g._loading = false;
    }
    function newScratch() {
        if (!g.host) return;
        g._loading = true;
        ed.text = g.lang === "sh" ? "#!/usr/bin/env bash\n" : "";
        pathField.text = g.host.newScratchPath(g.lang);
        g.dirty = false;
        g._loading = false;
        g._stamp();
        if (g.page === 1) ed.forceActiveFocus();
    }
    function setLang(l) {
        // keep the file name in step with the language while the name is still the default
        var p = pathField.text, old = Syn.ext(g.lang);
        g.lang = l;
        if (p.length > 0 && p.slice(-(old.length + 1)) === "." + old)
            pathField.text = p.slice(0, p.length - old.length) + Syn.ext(l);
        g._stamp();
    }
    function save() { if (g.host && pathField.text.length > 0) { g.host.saveFile(pathField.text, ed.text); g.dirty = false; } }
    function run() { if (g.host && pathField.text.length > 0 && Syn.runner(g.lang) !== "") { g.host.runScript(pathField.text, ed.text, g.lang); g.dirty = false; } }

    // ══ PHASE 10 · right-click menus + keyboard for every list on the sheet ══
    // Every action goes through `host` (the sheet still starts no process of its own). Menus open at the
    // pointer through the shell's one Menu; the host keeps the sheet down while a menu is up.
    function fileUri(p) { return "file://" + encodeURI(String(p)).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    function isImage(p) { return /\.(png|jpe?g|webp|gif|bmp|tiff?|avif|heic|svg)$/i.test(String(p || "")); }
    function baseName(p) { var s = String(p || ""); return s.slice(s.lastIndexOf("/") + 1); }
    function fileMenu(path, name) {
        if (!g.host || !path) return;
        var h = g.host, rows = [
            { label: qsTr("Open"), icon: "document-open-symbolic", hint: "Enter", action: function () { h.openPath(path); } },
            { label: qsTr("Open with…"), icon: "apps", action: function () { h.filesSheet("apps", path); } },
            { label: qsTr("Open containing folder"), icon: "system-file-manager-symbolic", action: function () { h.fileAct("open-folder", path); } },
            { separator: true },
            { label: qsTr("Copy"), icon: "copy", action: function () { h.fileAct("copy-file", path); } },
            { label: qsTr("Copy path"), icon: "code", action: function () { h.copyText(path); } }
        ];
        if (g.isImage(path)) rows.push({ label: qsTr("Set as wallpaper"), icon: "img", action: function () { h.fileAct("wallpaper", path); } });
        rows.push({ separator: true }, { label: qsTr("Properties"), icon: "info", action: function () { h.filesSheet("props", path); } });
        Menu.openAtPointer(rows, null, name || g.baseName(path), 0, 0);
    }
    function scratchMenu(f) {
        if (!g.host || !f) return;
        var h = g.host;
        Menu.openAtPointer([
            { label: qsTr("Open in the editor"), icon: "pen", hint: "Enter", action: function () { h.openScratch(f.path); } },
            { label: qsTr("Open with…"), icon: "apps", action: function () { h.filesSheet("apps", f.path); } },
            { label: qsTr("Show in Files"), icon: "system-file-manager-symbolic", action: function () { h.fileAct("open-folder", f.path); } },
            { separator: true },
            { label: qsTr("Copy path"), icon: "code", action: function () { h.copyText(f.path); } },
            { separator: true },
            { label: qsTr("Move to Trash"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "trash-is-undoable",
              action: function () { h.fileAct("trash", f.path); } }
        ], null, f.name, 0, 0);
    }
    function clipMenu(e) {
        if (!g.host || !e) return;
        var h = g.host;
        Menu.openAtPointer([
            { label: qsTr("Copy"), icon: "clip", hint: "Enter", action: function () { h.clipCopy(e); } },
            { label: e.pinned ? qsTr("Unpin") : qsTr("Pin"), icon: "star", hint: "P", action: function () { h.clipPin(e); } },
            { separator: true },
            { label: e.pinned ? qsTr("Remove pin") : qsTr("Delete from history"), icon: "trash", hint: "Del", danger: true,
              action: function () { h.clipDelete(e); } }
        ], null, g.clipLabel(e.text).slice(0, 48), 0, 0);
    }
    function noticeText(n) { return String(n.summary || "") + (n.body ? "\n" + String(n.body) : ""); }
    function noticeMenu(n) {
        if (!g.host || !n) return;
        var h = g.host, rows = [
            { label: g.openNotice === g.noticeKey(n) ? qsTr("Collapse") : qsTr("Show all of it"), icon: "eye", hint: "Enter",
              action: function () { g.toggleNotice(n); } },
            { label: qsTr("Copy text"), icon: "copy", action: function () { h.copyText(g.noticeText(n)); } },
            { separator: true },
            { label: qsTr("Remove from history"), icon: "x", hint: "Del", action: function () { h.historyRemove(n); } }
        ];
        if (n.app) rows.push({ label: qsTr("Mute %1").arg(n.app), icon: "bell", action: function () { h.muteApp(n.app); } });
        rows.push({ separator: true }, { label: qsTr("Notification settings…"), icon: "gear", action: function () { h.notifySettings(); } });
        Menu.openAtPointer(rows, null, n.app || qsTr("Notice"), 0, 0);
    }
    function editorMenu() {
        var has = ed.selectedText.length > 0, rows = [];
        if (ed.canUndo) rows.push({ label: qsTr("Undo"), icon: "undo", hint: "Ctrl+Z", action: function () { ed.undo(); } });
        if (ed.canRedo) rows.push({ label: qsTr("Redo"), icon: "redo", hint: "Ctrl+Shift+Z", action: function () { ed.redo(); } });
        if (rows.length) rows.push({ separator: true });
        if (has) rows.push({ label: qsTr("Cut"), icon: "cut", hint: "Ctrl+X", action: function () { ed.cut(); } },
                           { label: qsTr("Copy"), icon: "copy", hint: "Ctrl+C", action: function () { ed.copy(); } });
        if (ed.canPaste) rows.push({ label: qsTr("Paste"), icon: "edit-paste-symbolic", hint: "Ctrl+V", action: function () { ed.paste(); } });
        if (ed.text.length > 0) rows.push({ label: qsTr("Select all"), icon: "list", hint: "Ctrl+A", action: function () { ed.selectAll(); } });
        rows.push({ separator: true },
                  { label: qsTr("Save"), icon: "save", hint: "Ctrl+S", action: function () { g.save(); } });
        if (Syn.runner(g.lang) !== "" && pathField.text.length > 0)
            rows.push({ label: qsTr("Run"), icon: "play", hint: "Ctrl+Enter", action: function () { g.run(); } });
        Menu.openAtPointer(rows, null, qsTr("Editor"), 0, 0);
    }
    // the notice opened to its full text, and the apps whose older notices are all shown
    property string openNotice: ""
    property var allApps: ({})
    function noticeKey(n) { return n.ts + "|" + n.summary; }
    function toggleNotice(n) { var k = g.noticeKey(n); g.openNotice = g.openNotice === k ? "" : k; }
    function showAllFrom(app) { var a = Object.assign({}, g.allApps); a[app] = true; g.allApps = a; }
    // a list's keys: Up/Down move, Enter acts, Delete removes, Menu / Shift+F10 opens the row's menu
    function listKey(ev, list, onEnter, onDelete, onMenu, onUpOut) {
        var k = ev.key, n = list.count;
        if (k === Qt.Key_Up && list.currentIndex <= 0 && onUpOut) { onUpOut(); ev.accepted = true; return; }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter) && list.currentIndex >= 0 && onEnter) { onEnter(list.currentIndex); ev.accepted = true; return; }
        if (k === Qt.Key_Delete && list.currentIndex >= 0 && onDelete) { onDelete(list.currentIndex); ev.accepted = true; return; }
        if ((k === Qt.Key_Menu || (k === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && list.currentIndex >= 0 && onMenu) { onMenu(list.currentIndex); ev.accepted = true; return; }
        if (k === Qt.Key_Home && n > 0) { list.currentIndex = 0; ev.accepted = true; return; }
        if (k === Qt.Key_End && n > 0) { list.currentIndex = n - 1; ev.accepted = true; return; }
    }

    // ── small shared parts ───────────────────────────────────────────────
    // (only where the black glass and its frames are off: a column's name over it)
    component Head: RowLayout {
        id: head
        property string text: ""
        property real tone: 0.3
        property string tail: ""
        property color tailColor: Theme.swBody
        spacing: Theme.s4
        visible: !g.framed          // the name stands in the frame's line
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: head.text
            color: Theme.swLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        Rail { Layout.fillWidth: true; tone: head.tone; strength: 0.22; waist: 0.9 }
        Text {
            renderType: Theme.textCrisp
            visible: head.tail !== ""
            textFormat: Text.PlainText
            text: head.tail
            color: head.tailColor
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
    }

    // a recessed well the lists and the editor sit in
    component Well: RoseFace {
        bare: g.framed          // T-0218: inside a frame the glass itself is the ground: no second plate
        plain: true; bleedPool: true; asWell: true; roseRadius: Theme.rPlate
        radius: Theme.r1
        color: Theme.swSoft(Theme.washInk, 0.035)
        border.width: 1
        border.color: Theme.soften(Theme.seamInk, Theme.lookMagma ? 0.5 : 0.38)
    }

    // the name of a part inside a frame: the shell's section label, with the Board's line after it
    component Sub: AppCap { ruled: true }

    // a list with nothing in it: its drawn picture on the wine line, and the words
    component Nothing: Column {
        id: none
        property string picture: ""
        property string text: ""
        property real size: 112
        spacing: Theme.s4
        width: parent ? parent.width : 0
        EmptyArt { visible: g.framed && has; anchors.horizontalCenter: parent.horizontalCenter; name: none.picture; size: Math.min(none.size, none.width) }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: none.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
            color: Theme.swBody
        }
    }

    // a quiet text button (PIN, COPY …) — tracked micro caps that lights on hover
    component Mini: Item {
        id: mini
        property string text: ""
        property bool on: false
        signal clicked()
        implicitWidth: lab.implicitWidth + Theme.s4
        implicitHeight: 20
        RoseFace {
            plain: true; bleedPool: true; small: true; on: mini.on; pressed: rfTap1.pressed; hot: mh.hovered; visible: !Theme.rose || mini.on || mh.hovered; roseRadius: 4; spillA: 0
            anchors.fill: parent
            radius: 4
            color: mini.on ? Theme.soften(Theme.swPrime, 0.22) : (mh.hovered ? Theme.swSoft(Theme.washInk, 0.10) : "transparent")
            border.width: mini.on ? 1 : 0
            border.color: Theme.soften(Theme.swPrime, 0.6)
        }
        Text {
            id: lab
            anchors.centerIn: parent
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: mini.text
            color: mini.on ? Theme.swText : (mh.hovered ? Theme.swText : Theme.swBody)
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        HoverHandler { id: mh }
        TapHandler { id: rfTap1; onTapped: mini.clicked() }
    }

    function _ago(ts) {
        var s = Math.max(0, Math.round((Date.now() - ts) / 1000));
        if (s < 60) return qsTr("now");
        var m = Math.round(s / 60);
        if (m < 60) return qsTr("%1m").arg(m);
        var h = Math.round(m / 60);
        if (h < 24) return qsTr("%1h").arg(h);
        var d = Math.round(h / 24);
        return qsTr("%1d").arg(d);
    }
    function clipLabel(t) {
        var m = /^\[\[\s*binary data\s+([0-9.]+\s*\w+)\s+(\w+)\s+(\d+)x(\d+)\s*\]\]$/.exec(String(t));
        if (!m) return String(t).replace(/\s+/g, " ");
        return qsTr("Picture") + "  ·  " + m[3] + " × " + m[4] + "  ·  " + m[1];
    }
    // what stands at the far end of a column's line
    readonly property string scratchState: g.host && g.host.runBusy ? qsTr("RUNNING…")
        : (g.host && g.host.saveStatus ? g.host.saveStatus.toUpperCase() : (g.dirty ? qsTr("UNSAVED") : ""))
    readonly property string clipCount: g.host && g.host.clipEntries && g.host.clipEntries.length > 0 ? String(g.host.clipEntries.length) : ""
    readonly property string noteCount: g.host && g.host.notifHistory && g.host.notifHistory.length > 0 ? String(g.host.notifHistory.length) : ""
    // notices → flat rows, grouped by app (group order = most recent first)
    function noticeRows() {
        var src = g.host && g.host.notifHistory ? g.host.notifHistory : [], order = [], by = {};
        var q = noteFilter.text.trim().toLowerCase();
        for (var i = 0; i < src.length; i++) {
            var a = String(src[i].app || qsTr("Notice"));
            if (q !== "" && (a + "\n" + String(src[i].summary || "") + "\n" + String(src[i].body || "")).toLowerCase().indexOf(q) < 0) continue;
            if (!by[a]) { by[a] = []; order.push(a); }
            by[a].push(src[i]);
        }
        var out = [];
        for (var k = 0; k < order.length; k++) {
            var items = by[order[k]];
            out.push({ kind: "head", app: order[k], count: items.length, ts: items[0].ts });
            var cap = g.allApps[order[k]] ? items.length : 8;
            for (var j = 0; j < items.length && j < cap; j++)
                out.push({ kind: "row", app: order[k], summary: items[j].summary, body: items[j].body, ts: items[j].ts, urgent: items[j].urgent === true });
            if (items.length > cap) out.push({ kind: "more", app: order[k], count: items.length - cap });
        }
        return out;
    }
    function clipRows() {
        var src = g.host && g.host.clipEntries ? g.host.clipEntries : [], p = [], r = [];
        for (var i = 0; i < src.length; i++) (src[i].pinned ? p : r).push(src[i]);
        return p.concat(r);
    }
    function fileRows() {
        var src = g.host && g.host.recentFiles ? g.host.recentFiles : [], q = filterField.text.trim().toLowerCase(), out = [];
        for (var i = 0; i < src.length; i++)
            if (q === "" || src[i].name.toLowerCase().indexOf(q) >= 0) out.push(src[i]);
        return out;
    }

    // ── the hanging glass: the widget chip's own stack, square at the top so
    // the sheet reads as hung from the edge, not floating under it ──────────
    // polish-1207 F — THE TOP DROP-DOWN WAS MISSED BY THE WHOLE INK PASS (the owner, 12-07: "the top drop down
    // isn't finished"). Rendered in the fence and he is right: it was the one floating surface in the system
    // still reading plum/translucent while Settings, Start, the flyout and every sheet read near-black.
    //
    // MEASURED, not eyeballed: the sheet body samples rgb(15,15,25) — already the same near-black as a
    // Settings window, so the "plum wash" I first read off the render was wrong and a floor changed nothing
    // (before/after sampled identical). What this surface was actually missing was the DEEP SHADOW every
    // other floating surface got in stage 3b-2 (Settings, Start, the flyout, toasts, the power menu) and
    // never received here. The glass itself is untouched (rule 45).
    DeepShadow {
        anchors.fill: parent
        radius: Theme.r3
    }
    // one-glass-builder-1212: stands on the one shared slab (was its own pane, swell, edge, mirror and seam; same values)
    StartSlab {
        x: 0
        y: -Theme.s8
        width: parent.width
        height: parent.height + Theme.s8
        cornerRadius: Theme.r3; radiusTL: 0; radiusTR: 0
        level: 2; seam: true
        bloomAtRest: true
        mirrorStrength: 0.58
    }

    // ══ THE PAGE LINE · the two pages, what the other one is doing, and the pin ══
    Item {
        id: tabs
        x: g.padX
        y: g.padTop
        width: g.innerW
        height: g.tabH
        AppSeg {
            id: pageSeg
            objectName: "dropPages"
            anchors.verticalCenter: parent.verticalCenter
            small: true
            options: [{ value: 0, label: qsTr("Glance") }, { value: 1, label: qsTr("Scripts") }]
            value: g.page
            onSelected: function (v) { g.showPage(v); }
        }
        // on the glance: that a script is still running on the other page; on the editor: the clock, so the time is never a page away
        Text {
            objectName: "dropPageSays"
            anchors.verticalCenter: parent.verticalCenter
            x: pageSeg.width + Theme.s6
            width: Math.max(0, pinBtn.x - x - Theme.s6)
            elide: Text.ElideRight
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: !g.host ? "" : g.page === 0
                ? (g.host.runBusy ? qsTr("A script is running on the Scripts page") : g.dirty ? qsTr("Unsaved text is kept on the Scripts page") : "")
                : (g.host.clockTime + "   ·   " + (g.host.clockLong || g.host.clockDate) + (g.host.wxHas ? "   ·   " + g.host.wxTemp + "  " + g.host.wxCond : ""))
            font.family: Theme.fUi; font.features: ({ "tnum": 1 })
            font.pixelSize: Theme.tLabel
            color: g.page === 0 && g.host && g.host.runBusy ? Theme.swText : Theme.swLabel
        }
        Mini {
            id: pinBtn
            objectName: "dropPin"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: g.pinned ? qsTr("PINNED OPEN") : qsTr("PIN OPEN")
            on: g.pinned
            onClicked: g.pinned = !g.pinned
        }
    }
    Shortcut { sequence: "Ctrl+1"; enabled: g.visible && g.opacity > 0.5 && !Menu.open; onActivated: g.showPage(0) }
    Shortcut { sequence: "Ctrl+2"; enabled: g.visible && g.opacity > 0.5 && !Menu.open; onActivated: g.showPage(1) }

    // ══ PAGE 1 · THE GLANCE ═══════════════════════════════════════════════
    Item {
        id: glancePage
        objectName: "dropPageGlance"
        visible: g.page === 0
        x: g.padX
        y: g.bodyY
        width: g.innerW
        height: g.bodyH

        // today, the sky, the machine; and what runs right now (DropBand.qml)
        DropBand {
            id: band
            objectName: "dropBand"
            host: g.host
            width: parent.width
            gap: g.colGap
            capH: g.capH
            onScriptAsked: g.showPage(1)
        }
        Item { id: lists; x: 0; y: band.implicitHeight + g.colGap; width: parent.width; height: g.listsH }

        // ── NOTIFICATIONS · the history, the largest of the three ─────────
        BoardFrame {
            objectName: "dropNotices"
            x: 0; y: lists.y
            width: g.wNotif; height: g.listsH
            capH: g.capH
            title: qsTr("Notifications")
            note: g.noteCount
        }
        ColumnLayout {
            id: noteCol
            x: g.inX; y: lists.y + g.inTop
            width: g.wNotif - 2 * g.inX; height: g.listsH - g.inTop - g.inFoot
            spacing: Theme.s4
            Head {
                Layout.fillWidth: true
                text: qsTr("NOTIFICATION HISTORY"); tone: 0.8
                tail: g.noteCount
            }
            AppField {
                id: noteFilter
                objectName: "dropNoteFilter"
                Layout.fillWidth: true
                hint: qsTr("Search the notifications")
                input.Keys.onDownPressed: function (e) { if (noteList.count > 0) { noteList.currentIndex = 1; noteList.forceActiveFocus(); } e.accepted = true; }
            }
            Well {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ListView {
                    id: noteList
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: g.noticeRows()
                    ScrollRail { flick: noteList }
                    activeFocusOnTab: true
                    currentIndex: -1
                    Keys.onPressed: function (ev) {
                        var m = noteList.model, d = ev.key === Qt.Key_Down ? 1 : ev.key === Qt.Key_Up ? -1 : 0;
                        if (d !== 0) {          // step over the app headings
                            var i = noteList.currentIndex + d;
                            while (i >= 0 && i < m.length && m[i].kind === "head") i += d;
                            if (i >= 0 && i < m.length) noteList.currentIndex = i;
                            ev.accepted = true; return;
                        }
                        g.listKey(ev, noteList,
                            function (i) { if (m[i].kind === "more") g.showAllFrom(m[i].app); else if (m[i].kind === "row") g.toggleNotice(m[i]); },
                            function (i) { if (m[i].kind === "row" && g.host) g.host.historyRemove(m[i]); },
                            function (i) { if (m[i].kind === "row") g.noticeMenu(m[i]); }, null);
                    }
                    delegate: Item {
                        id: nr
                        required property var modelData
                        required property int index
                        readonly property bool opened: nr.modelData.kind === "row" && g.openNotice === g.noticeKey(nr.modelData)
                        readonly property bool kb: noteList.activeFocus && noteList.currentIndex === nr.index
                        width: noteList.width
                        height: nr.modelData.kind === "row" ? (nr.opened ? Math.max(g.noteRowH, nBody.y + nBody.implicitHeight + 10) : g.noteRowH) : Math.max(24, Theme.tMicro + Theme.s6)
                        // app group heading
                        RowLayout {
                            visible: nr.modelData.kind === "head"
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: Theme.s3; anchors.rightMargin: Theme.s3
                            anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: String(nr.modelData.app).toUpperCase()
                                color: Theme.swLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                            Rail { visible: !g.framed; Layout.fillWidth: true; tone: 0.7; strength: 0.18; waist: 0.9 }
                            BoardRule { visible: g.framed; Layout.fillWidth: true; fade: false }
                            Text {
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: String(nr.modelData.count || "")
                                color: Theme.swBody
                                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                                font.pixelSize: Theme.tMicro
                            }
                        }
                        // one notice
                        Item {
                            visible: nr.modelData.kind === "row"
                            anchors.fill: parent
                            RoseFace {
                                plain: true; bleedPool: true; asRow: true; pressed: rfTap4.pressed; hot: nrh.hovered || nr.kb || nr.opened; edgeInk: nr.kb ? Theme.swSoft(Theme.weave, 0.7) : "transparent"
                                anchors.fill: parent
                                radius: 4
                                color: nrh.hovered || nr.kb || nr.opened ? Theme.swSoft(Theme.washInk, 0.06) : "transparent"
                                border.width: nr.kb ? 1 : 0
                                border.color: Theme.swSoft(Theme.weave, 0.7)     // copper weave: keyboard row edge
                            }
                            Rectangle {
                                x: Theme.s2; y: 8; width: 3; height: parent.height - 16; radius: 1.5
                                color: nr.modelData.urgent ? Theme.swDanger : g.framed ? Theme.wineGraph : Theme.soften(Theme.swPrime, 0.5)
                            }
                            Column {
                                x: Theme.s5
                                y: nr.opened ? 7 : Math.round((g.noteRowH - implicitHeight) / 2)
                                width: parent.width - Theme.s5 - Theme.s3 - 34
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: nr.modelData.summary || ""
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Font.Medium
                                    color: Theme.swText
                                }
                                Text {
                                    id: nBody
                                    width: parent.width
                                    elide: nr.opened ? Text.ElideNone : Text.ElideRight
                                    wrapMode: nr.opened ? Text.Wrap : Text.NoWrap
                                    maximumLineCount: nr.opened ? 12 : 1
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: nr.opened ? String(nr.modelData.body || "") : String(nr.modelData.body || "").replace(/\s+/g, " ")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro + 1
                                    color: Theme.swBody
                                }
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                anchors.top: parent.top; anchors.topMargin: 9
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: nr.modelData.ts ? g._ago(nr.modelData.ts) : ""
                                font.family: Theme.fUi; font.features: ({ "tnum": 1 })
                                font.pixelSize: Theme.tMicro
                                color: Theme.swLabel
                            }
                            HoverHandler { id: nrh; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap4; onTapped: { noteList.currentIndex = nr.index; g.toggleNotice(nr.modelData); } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { noteList.currentIndex = nr.index; g.noticeMenu(nr.modelData); } }
                        }
                        Text {
                            visible: nr.modelData.kind === "more"
                            anchors.verticalCenter: parent.verticalCenter
                            x: Theme.s5
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: qsTr("+ %1 older from %2 — show").arg(nr.modelData.count || 0).arg(nr.modelData.app || "")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.underline: moreHov.hovered || nr.kb
                            color: moreHov.hovered || nr.kb ? Theme.swText : Theme.swLabel
                            HoverHandler { id: moreHov; enabled: nr.modelData.kind === "more"; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: nr.modelData.kind === "more"; onTapped: g.showAllFrom(nr.modelData.app) }
                        }
                    }
                    Nothing { visible: noteList.count === 0; anchors.centerIn: parent; picture: "bell"; size: Math.min(112, noteList.height - Theme.s9); text: noteFilter.text.trim() !== "" ? qsTr("No notification says that") : qsTr("No notifications yet") }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp
                    text: qsTr("Kept 30 days · click to read")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    color: Theme.swLabel
                }
                AppGhost {
                    compact: true
                    danger: true
                    confirmText: qsTr("Sure?")
                    mark: qsTr("Clear all")
                    enabled: g.host && g.host.notifHistory && g.host.notifHistory.length > 0
                    onTapped: if (g.host) g.host.clearHistory()
                }
            }
        }

        // ── CLIPBOARD ────────────────────────────────────────────────────
        BoardFrame {
            objectName: "dropClipboard"
            x: g.wNotif + g.colGap; y: lists.y
            width: g.wClip; height: g.listsH
            capH: g.capH
            title: qsTr("Clipboard")
            note: g.clipCount
        }
        ColumnLayout {
            id: clipCol
            x: g.wNotif + g.colGap + g.inX; y: lists.y + g.inTop
            width: g.wClip - 2 * g.inX; height: g.listsH - g.inTop - g.inFoot
            spacing: Theme.s4
            Head {
                Layout.fillWidth: true
                text: qsTr("CLIPBOARD"); tone: 0.55
                tail: g.clipCount
            }
            Well {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ListView {
                    id: clipList
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: g.clipRows()
                    ScrollRail { flick: clipList }
                    activeFocusOnTab: true
                    currentIndex: -1
                    Keys.onPressed: function (ev) {
                        var m = clipList.model, i = clipList.currentIndex;
                        if (ev.key === Qt.Key_P && i >= 0 && !(ev.modifiers & Qt.ControlModifier)) { if (g.host) g.host.clipPin(m[i]); ev.accepted = true; return; }
                        g.listKey(ev, clipList,
                            function (i) { if (g.host) g.host.clipCopy(m[i]); var it = clipList.itemAtIndex(i); if (it) it.blink(); },
                            function (i) { if (g.host) g.host.clipDelete(m[i]); },
                            function (i) { g.clipMenu(m[i]); }, null);
                    }
                    delegate: Item {
                        id: cr
                        required property var modelData
                        required property int index
                        property bool flash: false
                        readonly property bool kb: clipList.activeFocus && clipList.currentIndex === cr.index
                        function blink() { cr.flash = true; flashOff.restart(); }
                        width: clipList.width
                        height: Math.max(36, Theme.tLabel + Theme.s8)
                        RoseFace {
                            plain: true; bleedPool: true; asRow: true; on: cr.flash; pressed: rfTap3.pressed; hot: crh.hovered || cr.kb; edgeInk: cr.kb ? Theme.swSoft(Theme.weave, 0.7) : "transparent"
                            anchors.fill: parent
                            radius: 4
                            color: cr.flash ? Theme.soften(Theme.swPrime, 0.28) : (crh.hovered || cr.kb ? Theme.swSoft(Theme.washInk, 0.08) : "transparent")
                            border.width: cr.kb ? 1 : 0
                            border.color: Theme.swSoft(Theme.weave, 0.7)     // copper weave: keyboard row edge
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Theme.s3
                            width: parent.width - Theme.s3 * 2 - clipPinBtn.width - Theme.s2
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: cr.flash ? qsTr("Copied") : g.clipLabel(cr.modelData.text)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: cr.flash ? Theme.swText : (cr.modelData.kind && cr.modelData.kind !== "text" ? Theme.swBody : Theme.swText)
                        }
                        HoverHandler { id: crh; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: rfTap3
                            onTapped: { clipList.currentIndex = cr.index; if (g.host) g.host.clipCopy(cr.modelData); cr.blink(); }
                        }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { clipList.currentIndex = cr.index; g.clipMenu(cr.modelData); } }
                        Timer { id: flashOff; interval: 700; onTriggered: cr.flash = false }
                        Mini {
                            id: clipPinBtn
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("PIN")
                            on: cr.modelData.pinned === true
                            onClicked: if (g.host) g.host.clipPin(cr.modelData)
                        }
                    }
                    Nothing { visible: clipList.count === 0; anchors.centerIn: parent; picture: "clip"; size: Math.min(112, clipList.height - Theme.s9); text: qsTr("Nothing copied yet") }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp
                    text: qsTr("Click to copy · right-click for more")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    color: Theme.swLabel
                }
                AppGhost {
                    compact: true
                    danger: true
                    confirmText: qsTr("Sure?")
                    mark: qsTr("Clear all")
                    enabled: g.host && g.host.clipEntries && g.host.clipEntries.length > 0
                    onTapped: if (g.host) g.host.clipWipe()
                }
            }
        }

        // ── RECENT FILES ─────────────────────────────────────────────────
        BoardFrame {
            objectName: "dropFiles"
            x: g.wNotif + g.wClip + g.colGap * 2; y: lists.y
            width: g.wFiles; height: g.listsH
            capH: g.capH
            title: qsTr("Recent files")
        }
        ColumnLayout {
            id: filesCol
            x: g.wNotif + g.wClip + g.colGap * 2 + g.inX; y: lists.y + g.inTop
            width: g.wFiles - 2 * g.inX; height: g.listsH - g.inTop - g.inFoot
            spacing: Theme.s4
            Head { Layout.fillWidth: true; text: qsTr("RECENT FILES"); tone: 0.35 }
            AppField {
                id: filterField
                objectName: "dropFileFilter"
                Layout.fillWidth: true
                hint: qsTr("Filter recent, or type a path")
                input.Keys.onDownPressed: function (e) { if (fileList.count > 0) { fileList.currentIndex = 0; fileList.forceActiveFocus(); } e.accepted = true; }
                onAccepted: {
                    var t = filterField.text.trim();
                    if (!g.host || t === "") return;
                    var rows = g.fileRows();
                    if (t.charAt(0) === "/" || t.charAt(0) === "~") g.host.openPath(t);
                    else if (rows.length > 0) g.host.openPath(rows[0].path);
                }
            }
            Well {
                Layout.fillWidth: true
                Layout.fillHeight: true
                ListView {
                    id: fileList
                    anchors.fill: parent
                    anchors.margins: Theme.s2
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: g.fileRows()
                    ScrollRail { flick: fileList }
                    activeFocusOnTab: true
                    currentIndex: -1
                    Keys.onPressed: function (ev) {
                        var m = fileList.model;
                        g.listKey(ev, fileList,
                            function (i) { if (g.host) g.host.openPath(m[i].path); }, null,
                            function (i) { g.fileMenu(m[i].path, m[i].name); },
                            function () { fileList.currentIndex = -1; filterField.input.forceActiveFocus(); });
                    }
                    delegate: Item {
                        id: fr
                        required property var modelData
                        required property int index
                        readonly property bool kb: fileList.activeFocus && fileList.currentIndex === fr.index
                        width: fileList.width
                        height: Math.max(38, Theme.tLabel + Theme.tMicro + Theme.s6)
                        RoseFace {
                            plain: true; bleedPool: true; asRow: true; pressed: frMouse.pressed; hot: frh.hovered || fr.kb; edgeInk: fr.kb ? Theme.swSoft(Theme.weave, 0.7) : "transparent"
                            anchors.fill: parent
                            radius: 4
                            color: frh.hovered || fr.kb ? Theme.swSoft(Theme.washInk, 0.08) : "transparent"
                            border.width: fr.kb ? 1 : 0
                            border.color: Theme.swSoft(Theme.weave, 0.7)     // copper weave: keyboard row edge
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Theme.s3
                            width: parent.width - Theme.s3 * 2
                            Text {
                                width: parent.width
                                elide: Text.ElideMiddle
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: fr.modelData.name
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                color: Theme.swText
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: fr.modelData.sub
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                color: Theme.swLabel
                            }
                        }
                        HoverHandler { id: frh; cursorShape: Qt.PointingHandCursor }
                        // dragged OUT to a browser, a chat, Files or the desktop: the file itself (text/uri-list)
                        Item {
                            id: frDrag
                            width: 1; height: 1
                            Drag.dragType: Drag.Automatic
                            Drag.supportedActions: Qt.CopyAction
                            Drag.proposedAction: Qt.CopyAction
                            Drag.active: frMouse.drag.active
                            Drag.imageSource: Quickshell.iconPath(g.isImage(fr.modelData.path) ? "image-x-generic" : "text-x-generic", true)
                            Drag.mimeData: ({ "text/uri-list": g.fileUri(fr.modelData.path) + "\r\n" })
                            Drag.onDragFinished: { frDrag.x = 0; frDrag.y = 0; }
                        }
                        MouseArea {
                            id: frMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            drag.target: frDrag
                            drag.threshold: 10
                            onClicked: function (m) {
                                fileList.currentIndex = fr.index;
                                if (m.button === Qt.RightButton) g.fileMenu(fr.modelData.path, fr.modelData.name);
                                else if (g.host) g.host.openPath(fr.modelData.path);
                            }
                        }
                    }
                    Nothing { visible: fileList.count === 0; anchors.centerIn: parent; picture: "doc"; size: Math.min(112, fileList.height - Theme.s9); text: filterField.text.trim() !== "" ? qsTr("No recent file is called that") : qsTr("No recent files") }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s2
                Repeater {
                    model: g.host && g.host.places ? g.host.places : []
                    delegate: Mini {
                        required property var modelData
                        text: modelData.name.toUpperCase()
                        onClicked: if (g.host) g.host.openPath(modelData.path)
                    }
                }
            }
        }
    }

    // ══ PAGE 2 · THE SCRIPT EDITOR, with the whole sheet to itself ═════════
    Item {
        id: scriptPage
        objectName: "dropPageScripts"
        visible: g.page === 1
        x: g.padX
        y: g.bodyY
        width: g.innerW
        height: g.bodyH

        BoardFrame {
            objectName: "dropScratch"
            anchors.fill: parent
            capH: g.capH
            title: qsTr("Scratch & scripts")
            note: g.scratchState
            noteColor: g.host && g.host.runBusy ? Theme.swaTextValue : Theme.swaTextLabel
        }
        ColumnLayout {
            id: scratchCol
            x: g.inX; y: g.inTop
            width: scriptPage.width - 2 * g.inX; height: scriptPage.height - g.inTop - g.inFoot
            spacing: Theme.s4

            Head {
                Layout.fillWidth: true
                text: qsTr("SCRATCH & SCRIPTS"); tone: 0.1
                tail: g.scratchState
                tailColor: g.host && g.host.runBusy ? Theme.swPrime : Theme.swBody
            }

            // toolbar: path · language · New · Save · Run
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                AppField {
                    id: pathField
                    objectName: "dropPath"
                    Layout.fillWidth: true
                    hint: qsTr("Path — where Save writes")
                    onEdited: { g.dirty = true; g._stamp(); }
                }
                AppSeg {
                    options: Syn.LANGS
                    value: g.lang
                    onSelected: function (v) { g.setLang(v); }
                }
                AppGhost { mark: qsTr("New"); onTapped: g.newScratch() }
                AppGhost { mark: qsTr("Save"); onTapped: g.save() }
                AppGhost {
                    visible: !(g.host && g.host.runBusy)
                    enabled: Syn.runner(g.lang) !== "" && pathField.text.length > 0
                    primary: true
                    mark: qsTr("Run  ▶")
                    onTapped: g.run()
                }
                AppGhost {
                    visible: g.host && g.host.runBusy
                    danger: true
                    mark: qsTr("Stop")
                    onTapped: if (g.host) g.host.stopRun()
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s4

                // recent scratch files
                ColumnLayout {
                    Layout.preferredWidth: g.wRecent
                    Layout.minimumWidth: g.wRecent
                    Layout.maximumWidth: g.wRecent
                    Layout.fillHeight: true
                    spacing: Theme.s3
                    Sub { Layout.fillWidth: true; label: qsTr("RECENT") }
                    Well {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ListView {
                            id: scratchList
                            anchors.fill: parent
                            anchors.margins: Theme.s2
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: g.host && g.host.scratchFiles ? g.host.scratchFiles : []
                            ScrollRail { flick: scratchList }
                            activeFocusOnTab: true
                            currentIndex: -1
                            Keys.onPressed: function (ev) {
                                var m = scratchList.model;
                                g.listKey(ev, scratchList,
                                    function (i) { if (g.host) g.host.openScratch(m[i].path); },
                                    function (i) { if (g.host) g.host.fileAct("trash", m[i].path); },
                                    function (i) { g.scratchMenu(m[i]); }, null);
                            }
                            delegate: Item {
                                id: sf
                                required property var modelData
                                width: scratchList.width
                                height: Math.max(32, Theme.typePx(11) + Theme.tMicro + Theme.s5)
                                required property int index
                                readonly property bool cur: sf.modelData.path === pathField.text
                                readonly property bool kb: scratchList.activeFocus && scratchList.currentIndex === sf.index
                                RoseFace {
                                    plain: true; bleedPool: true; asRow: true; on: sf.cur; pressed: rfTap2.pressed; hot: sfh.hovered || sf.kb; rowLit: 0.35; edgeInk: sf.kb ? Theme.swSoft(Theme.weave, 0.7) : "transparent"
                                    anchors.fill: parent
                                    radius: 4
                                    color: sf.cur ? Theme.soften(Theme.swPrime, 0.16) : (sfh.hovered || sf.kb ? Theme.swSoft(Theme.washInk, 0.08) : "transparent")
                                    border.width: sf.kb ? 1 : 0
                                    border.color: Theme.swSoft(Theme.weave, 0.7)     // copper weave: keyboard row edge
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Theme.s3
                                    width: parent.width - Theme.s3 * 2
                                    Text {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: sf.modelData.name
                                        font.family: g.monoFamily
                                        font.pixelSize: Theme.typePx(11)
                                        color: sf.cur ? Theme.swText : Theme.swBody
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: sf.modelData.ago
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        color: Theme.swLabel
                                    }
                                }
                                HoverHandler { id: sfh; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: rfTap2; onTapped: { scratchList.currentIndex = sf.index; if (g.host) g.host.openScratch(sf.modelData.path); } }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { scratchList.currentIndex = sf.index; g.scratchMenu(sf.modelData); } }
                            }
                            Nothing { visible: scratchList.count === 0; anchors.centerIn: parent; picture: "note"; text: qsTr("Nothing saved yet") }
                        }
                    }
                }

                // editor + output
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s3

                    Sub { Layout.fillWidth: true; label: qsTr("EDITOR") }
                    // ── the editor: line numbers · syntax colour · caret ──
                    Well {
                        id: edWell
                        objectName: "dropEditorWell"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true

                        // the one thing in the frame that is typed in: it shows a field's hairline, and the focus outline when it has the caret
                        FieldRim { visible: g.framed; z: 1; radius: Theme.r1; quiet: true; hideOnFocus: false; focused: ed.activeFocus }
                        // gutter
                        Rectangle {
                            id: gutter
                            x: 1; y: 1
                            width: g.gutterW; height: parent.height - 2
                            color: Theme.swSoft(Theme.washInk, 0.04)
                            Item {
                                x: 0; y: Theme.s3 - edFlick.contentY
                                width: parent.width
                                Repeater {
                                    model: ed.lineCount
                                    delegate: Text {
                                        required property int index
                                        y: index * g.lineH
                                        width: gutter.width - Theme.s3
                                        horizontalAlignment: Text.AlignRight
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: index + 1
                                        font.family: g.monoFamily
                                        font.pixelSize: g.monoPx - 1
                                        color: Theme.swLabel
                                    }
                                }
                            }
                        }

                        Flickable {
                            id: edFlick
                            x: g.gutterW + 2; y: 1
                            width: parent.width - g.gutterW - 3; height: parent.height - 2
                            clip: true
                            contentWidth: Math.max(width, ed.contentWidth + Theme.s6 * 2)
                            contentHeight: Math.max(height, ed.contentHeight + Theme.s3 * 2)
                            boundsBehavior: Flickable.StopAtBounds
                            flickableDirection: Flickable.HorizontalAndVerticalFlick
                            ScrollRail { flick: edFlick }

                            // the colour layer, drawn under the (invisible-ink) real text
                            Text {
                                id: hl
                                x: Theme.s4; y: Theme.s3
                                textFormat: Text.RichText
                                renderType: Theme.textCrisp
                                wrapMode: Text.NoWrap
                                font.family: g.monoFamily
                                font.pixelSize: g.monoPx
                                font.kerning: false
                                color: Theme.swText
                                text: Syn.highlight(ed.text, g.lang, g.pal)   // plaintext-ok: ScratchSyntax escapes every token (_esc)
                            }
                            TextEdit {
                                id: ed
                                objectName: "dropEditor"
                                x: Theme.s4; y: Theme.s3
                                width: Math.max(edFlick.width - Theme.s4 * 2, ed.contentWidth + 2)
                                wrapMode: TextEdit.NoWrap
                                renderType: Theme.textCrisp
                                font.family: g.monoFamily
                                font.pixelSize: g.monoPx
                                font.kerning: false
                                color: "transparent"
                                selectionColor: Theme.soften(Theme.swPrime, 0.34)
                                selectedTextColor: "transparent"
                                selectByMouse: true
                                persistentSelection: true
                                tabStopDistance: tm.advanceWidth * 4
                                cursorDelegate: Rectangle {
                                    width: 2
                                    color: Theme.swPrime
                                    visible: ed.activeFocus
                                }
                                TextMetrics { id: tm; font: ed.font; text: "M" }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { ed.forceActiveFocus(); g.editorMenu(); } }
                                Keys.onTabPressed: if (g.page === 1) ed.insert(ed.cursorPosition, "    ")
                                Keys.onPressed: function (ev) {
                                    if (g.page !== 1) { ev.accepted = true; return; }      // never from the hidden page (VER-0656)
                                    if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier)) { g.run(); ev.accepted = true; }
                                    else if (ev.key === Qt.Key_S && (ev.modifiers & Qt.ControlModifier)) { g.save(); ev.accepted = true; }
                                    else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) { g.editorMenu(); ev.accepted = true; }
                                }
                                onTextChanged: if (!g._loading) { g.dirty = true; g._stamp(); }
                                onCursorRectangleChanged: {
                                    var r = ed.cursorRectangle, top = edFlick.contentY, bot = top + edFlick.height;
                                    if (r.y + ed.y < top) edFlick.contentY = Math.max(0, r.y + ed.y - Theme.s3);
                                    else if (r.y + ed.y + r.height + Theme.s3 > bot) edFlick.contentY = r.y + ed.y + r.height + Theme.s3 - edFlick.height;
                                    var lx = edFlick.contentX, rx = lx + edFlick.width;
                                    if (r.x + ed.x < lx) edFlick.contentX = Math.max(0, r.x + ed.x - Theme.s6);
                                    else if (r.x + ed.x + Theme.s6 > rx) edFlick.contentX = r.x + ed.x + Theme.s6 - edFlick.width;
                                }
                            }
                        }
                        Text {
                            visible: ed.text.length === 0 && !ed.activeFocus
                            x: g.gutterW + 2 + Theme.s4; y: Theme.s3 + 1
                            renderType: Theme.textCrisp
                            text: qsTr("Write or paste a note or a script…   Ctrl+Enter runs · Ctrl+S saves")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.swLabel
                        }
                    }

                }

                // ── the output: exit code, stdout, stderr — beside the editor, so neither is short of room ──
                ColumnLayout {
                    Layout.preferredWidth: g.wOut
                    Layout.minimumWidth: g.wOut
                    Layout.maximumWidth: g.wOut
                    Layout.fillHeight: true
                    spacing: Theme.s3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        AppCap { label: qsTr("OUTPUT") }
                        Rectangle {
                            visible: g.host && g.host.runExit !== undefined && g.host.runExit !== null && g.host.runExit >= 0 && !g.host.runBusy
                            radius: 4
                            color: Theme.soften(g.host && g.host.runExit === 0 ? Theme.swOk : Theme.swDanger, 0.2)
                            border.width: 1
                            border.color: Theme.soften(g.host && g.host.runExit === 0 ? Theme.swOk : Theme.swDanger, 0.6)
                            Layout.preferredHeight: 18
                            Layout.preferredWidth: exitLab.implicitWidth + Theme.s5
                            Text {
                                id: exitLab
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: g.host ? qsTr("EXIT %1").arg(g.host.runExit) + (g.host.runMs > 0 ? "  ·  " + (g.host.runMs / 1000).toFixed(2) + "s" : "") : ""
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                                color: Theme.swText
                            }
                        }
                        BoardRule { visible: !cmdLine.visible; Layout.fillWidth: true }
                        Text {
                            id: cmdLine
                            visible: !g.framed || cmdLine.text !== ""
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: g.host && g.host.runCmd ? "$ " + g.host.runCmd : ""
                            font.family: g.monoFamily
                            font.pixelSize: Theme.typePx(11)
                            color: Theme.swBody
                        }
                    }
                    Well {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        Flickable {
                            id: outFlick
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            clip: true
                            contentWidth: width
                            contentHeight: outCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollRail { flick: outFlick }
                            Column {
                                id: outCol
                                width: outFlick.width - Theme.s4
                                Text {
                                    visible: !g.host || (!g.host.runOut && !g.host.runErr)
                                    width: parent.width
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: g.host && g.host.runBusy ? qsTr("running…")
                                          : (g.host && g.host.runExit >= 0 ? qsTr("(no output)") : qsTr("Press Run — what the script prints appears here."))
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    color: Theme.swLabel
                                }
                                Text {
                                    visible: g.host && g.host.runOut !== ""
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: g.host ? g.host.runOut : ""
                                    font.family: g.monoFamily
                                    font.pixelSize: Theme.typePx(11)
                                    color: Theme.swText
                                }
                                Text {
                                    visible: g.host && g.host.runErr !== ""
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: g.host ? g.host.runErr : ""
                                    font.family: g.monoFamily
                                    font.pixelSize: Theme.typePx(11)
                                    color: Theme.swDanger
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // syntax palette — interface tokens, so it follows the look
    readonly property var pal: ({
        plain: String(Theme.swText), kw: String(Theme.swVioletLit), str: String(Theme.plumLit),
        com: String(Theme.swLabel), num: String(Theme.swGoldGlow), fn: String(Theme.swTealGlow),
        op: String(Theme.swBody)
    })
}
