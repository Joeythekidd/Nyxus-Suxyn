// Nyxus Suxyn — DROP-GLANCE: the top drop-down's content, rebuilt as the
// QUICK WORKSPACE. Owner-approved 2026-11-30.
//
// The sheet still hangs from the top edge (PullGlance owns the open mechanism)
// and still carries NO toggles and launches NO apps — the side flyout keeps the
// controls and Start keeps the launching. What it adds is a place to WORK:
//
//   SCRATCH & SCRIPTS  a small editor (line numbers, syntax colour for sh / py /
//                      js / lua), Save to a path you choose (default: the scratch
//                      folder), an explicit Run that executes YOUR file and shows
//                      stdout, stderr and the exit code inline, and the recent
//                      scratch files to reopen.
//   QUICK FILES        recent files + quick-open (a name filter, or type a path).
//   CLIPBOARD          the cliphist history: click to copy, PIN to keep, Clear all.
//   NOTIFICATIONS      the HISTORY of every notice, grouped by app, Clear all.
//   (header)           time · weather · now playing, one slim line.
//
// HOST CONTRACT. Like WidgetColumn, this file draws and routes nothing of its
// own: every value and every action comes from `host` (PullGlance.qml live;
// MockDropHost in the harness). It reads only Theme + Prefs, starts no process,
// owns no window. Properties / functions it uses on `host`:
//
//   clock      clockTime clockDate
//   weather    wxHas wxTemp wxCond wxHiLo wxKind wxDay
//   media      mpHas mpTitle mpSub mpPlaying mpFrac mpTimes
//   scratch    scratchDir  scratchFiles:[{name,path,ago}]  draftText draftPath draftLang
//              loadSeq loadText loadPath loadLang          (bumped when a file is opened)
//              saveStatus  (string)  runBusy runOut runErr runExit runCmd runMs
//              setDraft(text,path,lang)  saveFile(path,text)  runScript(path,text,lang)
//              stopRun()  openScratch(path)  newScratchPath(lang)
//   files      recentFiles:[{name,sub,path}]  places:[{name,path}]   openPath(path)
//   clipboard  clipEntries:[{id,text,pinned,pinKey,kind}]  clipCopy(e) clipPin(e) clipWipe()
//   notices    notifHistory:[{app,summary,body,ts,urgent}]  clearHistory()
//
// © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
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
    readonly property bool keepOpen: g.pinned || ed.activeFocus || pathField.editing || filterField.editing
                                     || (g.host ? g.host.runBusy === true : false) || Menu.open

    // ── geometry ─────────────────────────────────────────────────────────
    readonly property int wScratch: 680
    readonly property int wFiles: 216
    readonly property int wClip: 252
    readonly property int wNotif: 272
    readonly property int padX: Theme.s7          // 20
    readonly property int padTop: Theme.s6        // 16
    readonly property int padFoot: Theme.s8       // 24, holds the grip
    readonly property int colGap: Theme.s7        // 20
    readonly property int hdrH: 40
    readonly property int bodyH: 320

    readonly property int sheetW: g.padX * 2 + g.wScratch + g.wFiles + g.wClip + g.wNotif + g.colGap * 3
    readonly property int sheetH: g.padTop + g.hdrH + Theme.s5 + g.bodyH + g.padFoot

    width: g.sheetW
    height: g.sheetH

    // ── editor state (the live text lives HERE; the host keeps a draft copy) ──
    property string lang: "sh"
    property bool dirty: false
    property bool _loading: false
    readonly property string monoFamily: "JetBrainsMono Nerd Font Mono"
    readonly property int monoPx: 12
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
        ed.forceActiveFocus();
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
    component Head: RowLayout {
        id: head
        property string text: ""
        property real tone: 0.3
        property string tail: ""
        property color tailColor: Theme.textSoft
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: head.text
            color: Theme.textLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        Rail { Layout.fillWidth: true; tone: head.tone; strength: 0.22; waist: 0.9 }
        Text {
            renderType: Theme.textCrisp
            visible: head.tail !== ""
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
        plain: true; asWell: true; roseRadius: Theme.rPlate
        radius: Theme.r1
        color: Theme.soften(Theme.washInk, 0.035)
        border.width: 1
        border.color: Theme.soften(Theme.seamInk, Theme.lookMagma ? 0.5 : 0.38)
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
            plain: true; small: true; on: mini.on; pressed: rfTap1.pressed; hot: mh.hovered; visible: !Theme.rose || mini.on || mh.hovered; roseRadius: 4; spillA: 0
            anchors.fill: parent
            radius: 4
            color: mini.on ? Theme.soften(Theme.icePrime, 0.22) : (mh.hovered ? Theme.soften(Theme.washInk, 0.10) : "transparent")
            border.width: mini.on ? 1 : 0
            border.color: Theme.soften(Theme.icePrime, 0.6)
        }
        Text {
            id: lab
            anchors.centerIn: parent
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: mini.text
            color: mini.on ? Theme.textValue : (mh.hovered ? Theme.textValue : Theme.textSoft)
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
    // notices → flat rows, grouped by app (group order = most recent first)
    function noticeRows() {
        var src = g.host && g.host.notifHistory ? g.host.notifHistory : [], order = [], by = {};
        for (var i = 0; i < src.length; i++) {
            var a = String(src[i].app || qsTr("Notice"));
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

    // A weather mark drawn as a little vector, so the sheet never waits on an
    // icon theme (the fenced harness has only NYXUS-Dark). kind matches the
    // forecast's own kinds; `day` dims it to a moon's cool at night.
    component WeatherMark: Item {
        id: wm
        property string kind: "clouds"
        property bool day: true
        property real sz: 26
        property color ink: Theme.textValue
        property color sub: Theme.textSoft
        width: sz; height: sz
        Canvas {
            id: wmCanvas
            anchors.fill: parent
            Connections {
                target: wm
                function onKindChanged() { wmCanvas.requestPaint(); }
                function onDayChanged() { wmCanvas.requestPaint(); }
            }
            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var w = width, h = height, cx = w * 0.5, cy = h * 0.5, r = w * 0.26;
                ctx.lineWidth = Math.max(1.4, w * 0.065);
                ctx.lineCap = "round"; ctx.lineJoin = "round";
                var sunC = wm.day ? wm.ink : wm.sub;
                function sun(ox, oy, rr) {
                    ctx.strokeStyle = sunC; ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.stroke();
                    for (var i = 0; i < 8; i++) {
                        var a = i * Math.PI / 4;
                        ctx.beginPath();
                        ctx.moveTo(ox + Math.cos(a) * rr * 1.5, oy + Math.sin(a) * rr * 1.5);
                        ctx.lineTo(ox + Math.cos(a) * rr * 2.1, oy + Math.sin(a) * rr * 2.1);
                        ctx.stroke();
                    }
                }
                function moon(ox, oy, rr) {
                    ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = Qt.rgba(0, 0, 0, 1);
                    ctx.globalCompositeOperation = "destination-out";
                    ctx.beginPath(); ctx.arc(ox + rr * 0.6, oy - rr * 0.35, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.globalCompositeOperation = "source-over";
                }
                function cloud(ox, oy, s) {
                    ctx.fillStyle = wm.ink;
                    ctx.beginPath();
                    ctx.arc(ox - s * 0.6, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.1, oy - s * 0.25, s * 0.7, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.8, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.rect(ox - s * 1.1, oy, s * 2.0, s * 0.7);
                    ctx.fill();
                }
                function drops(ox, oy, n, col) {
                    ctx.strokeStyle = col;
                    for (var i = 0; i < n; i++) {
                        var x = ox - w * 0.18 + i * (w * 0.36 / Math.max(1, n - 1));
                        ctx.beginPath(); ctx.moveTo(x, oy); ctx.lineTo(x - w * 0.04, oy + h * 0.16); ctx.stroke();
                    }
                }
                var k = wm.kind;
                if (k === "clear") { wm.day ? sun(cx, cy, r) : moon(cx, cy, r * 1.25); }
                else if (k === "partly") { (wm.day ? sun : moon)(cx - w * 0.16, cy - h * 0.14, r * 0.8); cloud(cx + w * 0.06, cy + h * 0.08, w * 0.17); }
                else if (k === "fog") {
                    cloud(cx, cy - h * 0.08, w * 0.19); ctx.strokeStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var yy = cy + h * 0.18 + i * h * 0.12; ctx.beginPath(); ctx.moveTo(cx - w * 0.22, yy); ctx.lineTo(cx + w * 0.22, yy); ctx.stroke(); }
                }
                else if (k === "rain" || k === "heavyrain" || k === "drizzle" || k === "sleet") { cloud(cx, cy - h * 0.1, w * 0.18); drops(cx, cy + h * 0.24, k === "drizzle" ? 2 : 4, Theme.soften(Theme.icePrime, 0.9)); }
                else if (k === "snow") {
                    cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var x = cx - w * 0.16 + i * w * 0.16; ctx.beginPath(); ctx.arc(x, cy + h * 0.26, w * 0.03, 0, Math.PI * 2); ctx.fill(); }
                }
                else if (k === "storm") { cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = Theme.goldGlow; ctx.beginPath(); ctx.moveTo(cx, cy + h * 0.08); ctx.lineTo(cx - w * 0.08, cy + h * 0.28); ctx.lineTo(cx + w * 0.01, cy + h * 0.28); ctx.lineTo(cx - w * 0.06, cy + h * 0.46); ctx.lineTo(cx + w * 0.12, cy + h * 0.2); ctx.lineTo(cx + w * 0.02, cy + h * 0.2); ctx.closePath(); ctx.fill(); }
                else if (k === "wind") { ctx.strokeStyle = wm.ink; for (var i = 0; i < 3; i++) { var yy = cy - h * 0.14 + i * h * 0.16; ctx.beginPath(); ctx.moveTo(cx - w * 0.24, yy); ctx.lineTo(cx + w * 0.12, yy); ctx.arc(cx + w * 0.12, yy + w * 0.06, w * 0.06, -Math.PI / 2, Math.PI / 2, false); ctx.lineTo(cx - w * 0.06, yy + w * 0.12); ctx.stroke(); } }
                else { cloud(cx, cy, w * 0.2); }           // clouds / overcast
            }
            Component.onCompleted: requestPaint()
        }
    }

    // A thin progress rail — where the song is. Read-only; no handle.
    component ProgressRail: Item {
        id: pr
        property real frac: -1
        implicitHeight: 4
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 3; radius: 1.5
            color: Theme.soften(Theme.washInk, 0.1)
        }
        Rectangle {
            visible: pr.frac >= 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(parent.width * Math.max(0, Math.min(1, pr.frac))); height: 3; radius: 1.5
            color: Theme.icePrime
        }
    }

    // ── the hanging glass: the widget chip's own stack, square at the top so
    // the sheet reads as hung from the edge, not floating under it ──────────
    // polish-1207 F — THE TOP DROP-DOWN WAS MISSED BY THE WHOLE INK PASS (Joseph, 12-07: "the top drop down
    // isn't finished"). Rendered in the fence and he is right: it was the one floating surface in the system
    // still reading plum/translucent while Settings, Start, the flyout and every sheet read near-black.
    //
    // ROOT CAUSE, and it is a recipe violation rather than a matter of taste. StartSlab.qml:154 states the
    // rule: "floorOn: floating surfaces true, desktop-level false." Every other floating surface sets a floor
    // (AskSheet, PrintSheet, AppWindow, Settings, Start, the flyout). This sheet set none, so its glass stayed
    // fully translucent and the Sept stack's own plum layers dominated instead of sitting over a dark ground.
    // The glass itself is NOT touched (rule 45): this adds the floor UNDER it, exactly as WidgetColumn's
    // `Glass` does, at the one shared Theme.floorAlpha nobody may override locally.
    DeepShadow {
        anchors.fill: parent
        radius: Theme.r3
    }
    SeptPane {
        x: 0
        y: -Theme.s8
        width: parent.width
        height: parent.height + Theme.s8
        elevation: 2
        fill: Theme.panelMid
        radius: Theme.r3
        radiusTL: 0; radiusTR: 0

        // CutRectFine carries ONE radius, which is right here: the sheet starts at y = -Theme.s8, so its top
        // corners sit off-screen above the edge and only the bottom pair is ever seen.
        CutRectFine {
            z: -1
            anchors.fill: parent
            radius: Theme.r3
            color: Qt.rgba(Theme.elevated.r, Theme.elevated.g, Theme.elevated.b, Theme.floorAlpha)
        }

        SeptCutRect {
            anchors.fill: parent
            radius: Theme.r3
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        SeptGlassEdge {
            anchors.fill: parent
            radiusTL: 0; radiusTR: 0
            radiusBR: Theme.r3; radiusBL: Theme.r3
            body: 0; wash: 0; edging: 0.85
        }
        SeptMirrorEdge {
            radiusTL: 0; radiusTR: 0
            radiusBR: Theme.r3; radiusBL: Theme.r3
            depth: 10; strength: 0.58
        }
        SeptCutRect {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.seamInk, Theme.lookMagma ? 0.62 : 0.45)
        }
    }

    // ══ HEADER · time, weather, now playing — one slim line ══════════════
    // Centred (owner 2026-12-01: \"make that center, not all to one side\"): time · weather · now playing
    // sit in the middle of the sheet; PIN OPEN keeps the right edge. Whole pixels (pixel-perfect rule).
    Item {
        id: hdr
        x: g.padX
        y: g.padTop
        width: g.sheetW - g.padX * 2
        height: g.hdrH
    RowLayout {
        id: hdrGroup
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, hdr.width - 2 * (pinBtn.width + Theme.s7))
        x: Math.round((hdr.width - width) / 2)
        spacing: Theme.s7

        // clock
        RowLayout {
            spacing: Theme.s5
            Text {
                renderType: Theme.textCrisp
                text: g.host ? g.host.clockTime : "—"
                font.family: Theme.fTech
                font.pixelSize: Theme.tTitle
                font.weight: Theme.wLabel
                font.letterSpacing: Theme.trackTech
                font.features: ({ "tnum": 1 })
                color: Theme.textValue
            }
            Text {
                renderType: Theme.textCrisp
                text: g.host ? g.host.clockDate : ""
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                color: Theme.textSoft
            }
        }
        Rectangle { visible: g.host && (g.host.wxHas || g.host.mpHas); Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: Theme.soften(Theme.seamInk, 0.5) }

        // weather
        RowLayout {
            visible: g.host && g.host.wxHas
            spacing: Theme.s4
            WeatherMark { kind: g.host ? g.host.wxKind : "clouds"; day: g.host ? g.host.wxDay : true; sz: 26 }
            Text {
                renderType: Theme.textCrisp
                text: g.host ? g.host.wxTemp : ""
                font.family: Theme.fTech
                font.pixelSize: Theme.tTitle
                font.weight: Theme.wLabel
                color: Theme.textValue
            }
            Text {
                renderType: Theme.textCrisp
                text: g.host ? (g.host.wxCond + "   " + g.host.wxHiLo) : ""
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: Theme.textSoft
            }
        }
        Rectangle { visible: g.host && g.host.wxHas; Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: Theme.soften(Theme.seamInk, 0.5) }

        // now playing
        RowLayout {
            visible: g.host && g.host.mpHas
            spacing: Theme.s4
            Layout.maximumWidth: 420
            Rectangle {
                Layout.preferredWidth: 7; Layout.preferredHeight: 7; radius: 3.5
                color: g.host && g.host.mpPlaying ? Theme.icePrime : Theme.textLabel
            }
            Text {
                renderType: Theme.textCrisp
                Layout.maximumWidth: 260
                elide: Text.ElideRight
                text: g.host ? (g.host.mpTitle + (g.host.mpSub ? "  —  " + g.host.mpSub : "")) : ""
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: Theme.textValue
            }
            ProgressRail { Layout.preferredWidth: 96; frac: g.host ? g.host.mpFrac : -1 }
            Text {
                renderType: Theme.textCrisp
                text: g.host ? g.host.mpTimes : ""
                font.family: Theme.fNum
                font.pixelSize: Theme.tMicro
                color: Theme.textLabel
            }
        }

    }

        Mini {
            id: pinBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: g.pinned ? qsTr("PINNED OPEN") : qsTr("PIN OPEN")
            on: g.pinned
            onClicked: g.pinned = !g.pinned
        }
    }

    // ══ the four columns ═════════════════════════════════════════════════
    Item {
        id: cols
        x: g.padX
        y: g.padTop + g.hdrH + Theme.s5
        width: g.sheetW - g.padX * 2
        height: g.bodyH

        // ── SCRATCH & SCRIPTS ────────────────────────────────────────────
        ColumnLayout {
            id: scratchCol
            x: 0; y: 0
            width: g.wScratch; height: g.bodyH
            spacing: Theme.s4

            Head {
                Layout.fillWidth: true
                text: qsTr("SCRATCH & SCRIPTS"); tone: 0.1
                tail: g.host && g.host.runBusy ? qsTr("RUNNING…")
                      : (g.host && g.host.saveStatus ? g.host.saveStatus.toUpperCase() : (g.dirty ? qsTr("UNSAVED") : ""))
                tailColor: g.host && g.host.runBusy ? Theme.icePrime : Theme.textSoft
            }

            // toolbar: path · language · New · Save · Run
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                AppField {
                    id: pathField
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
                    Layout.preferredWidth: 150
                    Layout.minimumWidth: 150
                    Layout.maximumWidth: 150
                    Layout.fillHeight: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("RECENT")
                        color: Theme.textLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }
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
                                height: 32
                                required property int index
                                readonly property bool cur: sf.modelData.path === pathField.text
                                readonly property bool kb: scratchList.activeFocus && scratchList.currentIndex === sf.index
                                RoseFace {
                                    plain: true; asRow: true; on: sf.cur; pressed: rfTap2.pressed; hot: sfh.hovered || sf.kb; rowLit: 0.35; edgeInk: sf.kb ? Theme.soften(Theme.weave, 0.7) : "transparent"
                                    anchors.fill: parent
                                    radius: 4
                                    color: sf.cur ? Theme.soften(Theme.icePrime, 0.16) : (sfh.hovered || sf.kb ? Theme.soften(Theme.washInk, 0.08) : "transparent")
                                    border.width: sf.kb ? 1 : 0
                                    border.color: Theme.soften(Theme.weave, 0.7)     // copper weave: keyboard row edge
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
                                        color: sf.cur ? Theme.textValue : Theme.textSoft
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: sf.modelData.ago
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        color: Theme.textLabel
                                    }
                                }
                                HoverHandler { id: sfh; cursorShape: Qt.PointingHandCursor }
                                TapHandler { id: rfTap2; onTapped: { scratchList.currentIndex = sf.index; if (g.host) g.host.openScratch(sf.modelData.path); } }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { scratchList.currentIndex = sf.index; g.scratchMenu(sf.modelData); } }
                            }
                            Text {
                                visible: scratchList.count === 0
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp
                                text: qsTr("Nothing saved yet")
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                color: Theme.textSoft
                            }
                        }
                    }
                }

                // editor + output
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s3

                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("EDITOR")
                        color: Theme.textLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                    }
                    // ── the editor: line numbers · syntax colour · caret ──
                    Well {
                        id: edWell
                        Layout.fillWidth: true
                        Layout.preferredHeight: 134
                        clip: true

                        // gutter
                        Rectangle {
                            id: gutter
                            x: 1; y: 1
                            width: 34; height: parent.height - 2
                            color: Theme.soften(Theme.washInk, 0.04)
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
                                        text: index + 1
                                        font.family: g.monoFamily
                                        font.pixelSize: g.monoPx - 1
                                        color: Theme.textLabel
                                    }
                                }
                            }
                        }

                        Flickable {
                            id: edFlick
                            x: 36; y: 1
                            width: parent.width - 37; height: parent.height - 2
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
                                color: Theme.textValue
                                text: Syn.highlight(ed.text, g.lang, g.pal)   // plaintext-ok: ScratchSyntax escapes every token (_esc)
                            }
                            TextEdit {
                                id: ed
                                x: Theme.s4; y: Theme.s3
                                width: Math.max(edFlick.width - Theme.s4 * 2, ed.contentWidth + 2)
                                wrapMode: TextEdit.NoWrap
                                renderType: Theme.textCrisp
                                font.family: g.monoFamily
                                font.pixelSize: g.monoPx
                                font.kerning: false
                                color: "transparent"
                                selectionColor: Theme.soften(Theme.icePrime, 0.34)
                                selectedTextColor: "transparent"
                                selectByMouse: true
                                persistentSelection: true
                                tabStopDistance: tm.advanceWidth * 4
                                cursorDelegate: Rectangle {
                                    width: 2
                                    color: Theme.icePrime
                                    visible: ed.activeFocus
                                }
                                TextMetrics { id: tm; font: ed.font; text: "M" }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { ed.forceActiveFocus(); g.editorMenu(); } }
                                Keys.onTabPressed: ed.insert(ed.cursorPosition, "    ")
                                Keys.onPressed: function (ev) {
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
                            x: 36 + Theme.s4; y: Theme.s3 + 1
                            renderType: Theme.textCrisp
                            text: qsTr("Write or paste a note or a script…   Ctrl+Enter runs · Ctrl+S saves")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.textLabel
                        }
                    }

                    // ── the output: exit code, stdout, stderr ──
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("OUTPUT")
                            color: Theme.textLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                        }
                        Rectangle {
                            visible: g.host && g.host.runExit !== undefined && g.host.runExit !== null && g.host.runExit >= 0 && !g.host.runBusy
                            radius: 4
                            color: Theme.soften(g.host && g.host.runExit === 0 ? Theme.okMi : Theme.dangerMi, 0.2)
                            border.width: 1
                            border.color: Theme.soften(g.host && g.host.runExit === 0 ? Theme.okMi : Theme.dangerMi, 0.6)
                            Layout.preferredHeight: 18
                            Layout.preferredWidth: exitLab.implicitWidth + Theme.s5
                            Text {
                                id: exitLab
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp
                                text: g.host ? qsTr("EXIT %1").arg(g.host.runExit) + (g.host.runMs > 0 ? "  ·  " + (g.host.runMs / 1000).toFixed(2) + "s" : "") : ""
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                                color: Theme.textValue
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            renderType: Theme.textCrisp
                            text: g.host && g.host.runCmd ? "$ " + g.host.runCmd : ""
                            font.family: g.monoFamily
                            font.pixelSize: Theme.typePx(11)
                            color: Theme.textSoft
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
                                    text: g.host && g.host.runBusy ? qsTr("running…")
                                          : (g.host && g.host.runExit >= 0 ? qsTr("(no output)") : qsTr("Press Run — what the script prints appears here."))
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    color: Theme.textLabel
                                }
                                Text {
                                    visible: g.host && g.host.runOut !== ""
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    renderType: Theme.textCrisp
                                    text: g.host ? g.host.runOut : ""
                                    font.family: g.monoFamily
                                    font.pixelSize: Theme.typePx(11)
                                    color: Theme.textValue
                                }
                                Text {
                                    visible: g.host && g.host.runErr !== ""
                                    width: parent.width
                                    wrapMode: Text.WrapAnywhere
                                    renderType: Theme.textCrisp
                                    text: g.host ? g.host.runErr : ""
                                    font.family: g.monoFamily
                                    font.pixelSize: Theme.typePx(11)
                                    color: Theme.dangerMi
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── QUICK FILES ──────────────────────────────────────────────────
        ColumnLayout {
            id: filesCol
            x: g.wScratch + g.colGap; y: 0
            width: g.wFiles; height: g.bodyH
            spacing: Theme.s4
            Head { Layout.fillWidth: true; text: qsTr("QUICK FILES"); tone: 0.35 }
            AppField {
                id: filterField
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
                        height: 38
                        RoseFace {
                            plain: true; asRow: true; pressed: frMouse.pressed; hot: frh.hovered || fr.kb; edgeInk: fr.kb ? Theme.soften(Theme.weave, 0.7) : "transparent"
                            anchors.fill: parent
                            radius: 4
                            color: frh.hovered || fr.kb ? Theme.soften(Theme.washInk, 0.08) : "transparent"
                            border.width: fr.kb ? 1 : 0
                            border.color: Theme.soften(Theme.weave, 0.7)     // copper weave: keyboard row edge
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
                                color: Theme.textValue
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: fr.modelData.sub
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                color: Theme.textLabel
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
                    Text {
                        visible: fileList.count === 0
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        text: qsTr("No recent files")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.textSoft
                    }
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

        // ── CLIPBOARD ────────────────────────────────────────────────────
        ColumnLayout {
            id: clipCol
            x: g.wScratch + g.wFiles + g.colGap * 2; y: 0
            width: g.wClip; height: g.bodyH
            spacing: Theme.s4
            Head {
                Layout.fillWidth: true
                text: qsTr("CLIPBOARD"); tone: 0.55
                tail: g.host && g.host.clipEntries && g.host.clipEntries.length > 0 ? String(g.host.clipEntries.length) : ""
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
                        height: 36
                        RoseFace {
                            plain: true; asRow: true; on: cr.flash; pressed: rfTap3.pressed; hot: crh.hovered || cr.kb; edgeInk: cr.kb ? Theme.soften(Theme.weave, 0.7) : "transparent"
                            anchors.fill: parent
                            radius: 4
                            color: cr.flash ? Theme.soften(Theme.icePrime, 0.28) : (crh.hovered || cr.kb ? Theme.soften(Theme.washInk, 0.08) : "transparent")
                            border.width: cr.kb ? 1 : 0
                            border.color: Theme.soften(Theme.weave, 0.7)     // copper weave: keyboard row edge
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            x: Theme.s3
                            width: parent.width - Theme.s3 * 2 - pinBtn.width - Theme.s2
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: cr.flash ? qsTr("Copied") : g.clipLabel(cr.modelData.text)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: cr.flash ? Theme.textValue : (cr.modelData.kind && cr.modelData.kind !== "text" ? Theme.textSoft : Theme.textValue)
                        }
                        HoverHandler { id: crh; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            id: rfTap3
                            onTapped: { clipList.currentIndex = cr.index; if (g.host) g.host.clipCopy(cr.modelData); cr.blink(); }
                        }
                        TapHandler { acceptedButtons: Qt.RightButton; onTapped: { clipList.currentIndex = cr.index; g.clipMenu(cr.modelData); } }
                        Timer { id: flashOff; interval: 700; onTriggered: cr.flash = false }
                        Mini {
                            id: pinBtn
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.s2
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("PIN")
                            on: cr.modelData.pinned === true
                            onClicked: if (g.host) g.host.clipPin(cr.modelData)
                        }
                    }
                    Text {
                        visible: clipList.count === 0
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        text: qsTr("Nothing copied yet")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.textSoft
                    }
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
                    color: Theme.textLabel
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

        // ── NOTIFICATION HISTORY ─────────────────────────────────────────
        ColumnLayout {
            id: noteCol
            x: g.wScratch + g.wFiles + g.wClip + g.colGap * 3; y: 0
            width: g.wNotif; height: g.bodyH
            spacing: Theme.s4
            Head {
                Layout.fillWidth: true
                text: qsTr("NOTIFICATION HISTORY"); tone: 0.8
                tail: g.host && g.host.notifHistory && g.host.notifHistory.length > 0 ? String(g.host.notifHistory.length) : ""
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
                        height: nr.modelData.kind === "row" ? (nr.opened ? Math.max(44, nBody.y + nBody.implicitHeight + 10) : 44) : 24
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
                                color: Theme.textLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                            }
                            Rail { Layout.fillWidth: true; tone: 0.7; strength: 0.18; waist: 0.9 }
                            Text {
                                renderType: Theme.textCrisp
                                text: String(nr.modelData.count || "")
                                color: Theme.textSoft
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                            }
                        }
                        // one notice
                        Item {
                            visible: nr.modelData.kind === "row"
                            anchors.fill: parent
                            RoseFace {
                                plain: true; asRow: true; pressed: rfTap4.pressed; hot: nrh.hovered || nr.kb || nr.opened; edgeInk: nr.kb ? Theme.soften(Theme.weave, 0.7) : "transparent"
                                anchors.fill: parent
                                radius: 4
                                color: nrh.hovered || nr.kb || nr.opened ? Theme.soften(Theme.washInk, 0.06) : "transparent"
                                border.width: nr.kb ? 1 : 0
                                border.color: Theme.soften(Theme.weave, 0.7)     // copper weave: keyboard row edge
                            }
                            Rectangle {
                                x: Theme.s2; y: 8; width: 3; height: parent.height - 16; radius: 1.5
                                color: nr.modelData.urgent ? Theme.dangerMi : Theme.soften(Theme.icePrime, 0.5)
                            }
                            Column {
                                x: Theme.s5
                                y: nr.opened ? 7 : Math.round((44 - implicitHeight) / 2)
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
                                    color: Theme.textValue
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
                                    color: Theme.textSoft
                                }
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                anchors.top: parent.top; anchors.topMargin: 9
                                renderType: Theme.textCrisp
                                text: nr.modelData.ts ? g._ago(nr.modelData.ts) : ""
                                font.family: Theme.fNum
                                font.pixelSize: Theme.tMicro
                                color: Theme.textLabel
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
                            color: moreHov.hovered || nr.kb ? Theme.textValue : Theme.textLabel
                            HoverHandler { id: moreHov; enabled: nr.modelData.kind === "more"; cursorShape: Qt.PointingHandCursor }
                            TapHandler { enabled: nr.modelData.kind === "more"; onTapped: g.showAllFrom(nr.modelData.app) }
                        }
                    }
                    Text {
                        visible: noteList.count === 0
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        text: qsTr("No notifications yet")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.textSoft
                    }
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
                    color: Theme.textLabel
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
    }

    // syntax palette — interface tokens, so it follows the look
    readonly property var pal: ({
        plain: String(Theme.textValue), kw: String(Theme.violetLit), str: String(Theme.plumLit),
        com: String(Theme.textLabel), num: String(Theme.goldGlow), fn: String(Theme.tealGlow),
        op: String(Theme.textSoft)
    })
}
