pragma ComponentBehavior: Bound
// Nyxus Suxyn — CLIPBOARD. The clipboard history app (`nyxus-clipboard app` runs it as its own qs
// instance: `qs -n -d -p Clipboard.qml`).
//
// ══ 2026-11-30 · app-clipboard-1130 · THE FULL CLIPBOARD APP ════════════════
// Owner rule "nothing minimal" (APP_CHECKLIST: history, pin/favorite, search, text+image types,
// clear, quick-paste). Now:
//   · a filter rail with counts: All, Pinned, Text, Links, Code, Colours, Pictures; the recorder
//     (on / paused) and Clear history (pins are kept; it asks first)
//   · search across everything; history grouped Pinned / Today / Yesterday / Earlier (cliphist keeps
//     no time, so clip-io.py remembers when each entry was first seen)
//   · kinds detected: links (Open link), colours (a swatch + the value), code (monospace), pictures
//     (thumbnail, size, full preview), plain text
//   · the preview pane shows the WHOLE entry; text can be edited there and copied as edited;
//     chars / words / lines; Copy, Copy as plain text, Paste into the last window, Pin, Save as a
//     file (Documents/Clipboard, never overwrites), Open link, Remove
//   · multi-select (Ctrl / Shift): Copy joined, Pin all, Remove all
//   · keys: ↑ ↓, Enter = copy and close (quick paste), Shift+Enter = paste into the last window,
//     1-9 = copy that row and close, Ctrl+C, P = pin, Delete (press twice), Ctrl+F or just typing
//     = search, Esc; right-click menus; drag a row out (text, or the picture file)
//   · follows the history live (inotify on the cliphist database; no polling)
// Pins are the same pins as nyxus-clipboard / the flyout (shared pins.json). Theme tokens + app kit.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "MenuModel.js" as MenuModel

AppWindow {
    id: win

    titleText: qsTr("Clipboard")
    iconName: "nyxus-clipboard"
    subtitleText: win.recording ? qsTr("Recording") : win.paused ? qsTr("Paused until you turn it on again") : qsTr("Recording paused")
    open: true
    onDismissed: Qt.quit()
    implicitWidth: 920
    implicitHeight: 660
    minimumSize: Qt.size(720, 480)

    property var entries: []
    property var counts: ({})
    property int pinnedCount: 0
    property bool recording: true
    property bool paused: false                // turned off here, and it stays off after a restart until it is turned on
    property bool loaded: false
    property string filter: "all"              // all | pinned | text | link | code | color | image
    property string query: ""
    property var sel: ({})                     // ref -> true
    property string cur: ""                    // the row the preview shows (ref)
    property int curIdx: -1
    property int anchorIdx: -1
    property var full: ({})
    property string editText: ""
    property bool edited: false
    property string notice: ""
    property string armRef: ""                 // Delete pressed once on this row / selection
    property real armAt: 0
    property bool askClear: false

    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("clip-io.py")).replace(/^file:\/\//, ""))
    readonly property string nc: "/usr/local/bin/nyxus-clipboard"
    // the entry the preview shows: only one that the current search / filter still lists, so a search with no
    // matches never leaves a stale entry (and its Copy / Pin / Remove) beside "Nothing matches"
    readonly property var curEntry: {
        for (var i = 0; i < win.shown.length; i++) if (win.shown[i].ref === win.cur) return win.shown[i];
        return null;
    }
    // the ref every action (Copy, Pin, Remove, Save, Paste, Return) acts on: "" unless that entry is VISIBLE
    readonly property string actRef: win.curEntry ? win.cur : ""
    readonly property var shown: {
        var q = win.query.trim().toLowerCase(), f = win.filter, out = [];
        var now = new Date(), day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000;
        for (var i = 0; i < win.entries.length; i++) {
            var e = win.entries[i];
            if (f === "pinned" ? !e.pinned : (f !== "all" && e.kind !== f)) continue;
            if (q.length && String(e.text + " " + e.kind + " " + (e.url || "") + " " + (e.color || "")).toLowerCase().indexOf(q) < 0) continue;
            var g = e.pinned ? qsTr("Pinned") : (e.time >= day0 ? qsTr("Today") : (e.time >= day0 - 86400 ? qsTr("Yesterday") : qsTr("Earlier")));
            out.push(Object.assign({ "group": g }, e));
        }
        return out;
    }
    readonly property var selRefs: {
        var a = [];
        for (var i = 0; i < win.shown.length; i++) if (win.sel[win.shown[i].ref]) a.push(win.shown[i].ref);
        return a;
    }

    function say(m) { win.notice = String(m || ""); noticeT.restart(); }
    function kindLabel(k) {
        return ({ "text": qsTr("Text"), "link": qsTr("Link"), "code": qsTr("Code"), "color": qsTr("Colour"),
                  "image": qsTr("Picture"), "binary": qsTr("Data") })[k] || qsTr("Text");
    }
    // T-0171: what a copied thing IS, in the icon theme's own picture: text is the plain sheet, code the script sheet,
    // a link the web browser. A colour is shown as its swatch and a picture as itself; anything else keeps its line mark.
    function kindArt(k) {
        return ({ "text": "text-plain", "code": "text-x-script", "link": "web-browser" })[k] || "";
    }
    function kindGlyph(k) {
        return ({ "text": "note", "link": "globe", "code": "code", "color": "brush", "image": "img", "binary": "file" })[k] || "clip";
    }
    function ago(t) {
        if (!t) return "";
        var s = Math.max(0, Math.floor(Date.now() / 1000 - t));
        if (s < 60) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.floor(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.floor(s / 3600));
        return Qt.formatDateTime(new Date(t * 1000), ("d MMM, " + Prefs.timeFmt));
    }

    // ── one helper call at a time (output AND exit before the next) ──
    property var opQueue: []
    property var opCb: null
    property bool opBusy: false
    function runOp(args, cb) { win.opQueue = win.opQueue.concat([{ "args": args, "cb": cb || null }]); win.pump(); }
    function pump() {
        if (win.opBusy || opProc.running || !win.opQueue.length) return;
        var j = win.opQueue[0];
        win.opQueue = win.opQueue.slice(1);
        win.opCb = j.cb;
        win.opBusy = true;
        opProc.command = ["python3", win.io].concat(j.args);
        opProc.running = true;
    }
    function opDone(text) {
        var r = { "ok": false, "error": qsTr("That did not work.") };
        try { r = JSON.parse(String(text).trim().split("\n").pop()); } catch (e) { }
        var cb = win.opCb;
        win.opCb = null;
        win.opBusy = false;
        try { if (cb) cb(r); else if (!r.ok && r.error) win.say(r.error); } catch (e2) { console.warn("[Clipboard] " + e2); }
        Qt.callLater(win.pump);
    }
    function refresh() { listProc.running = false; listProc.running = true; }
    function act(args, after) {
        win.runOp(args, function (r) {
            win.say(r.ok ? (r.message || qsTr("Done")) : (r.error || qsTr("That did not work.")));
            if (after) after(r);
            win.refresh();
        });
    }

    // ── selection ────────────────────────────────────────────────────
    function setCur(i, mods) {
        if (i < 0 || i >= win.shown.length) return;
        var e = win.shown[i];
        if (mods & Qt.ControlModifier) {
            var s = Object.assign({}, win.sel);
            if (s[e.ref]) delete s[e.ref]; else s[e.ref] = true;
            win.sel = s;
            win.anchorIdx = i;
        } else if ((mods & Qt.ShiftModifier) && (win.anchorIdx >= 0 || win.curIdx >= 0)) {
            // no anchor yet, or one left over from a longer list: the row the cursor is on is the anchor (as in Files)
            if (win.anchorIdx < 0 || win.anchorIdx >= win.shown.length) win.anchorIdx = Math.min(Math.max(win.curIdx, 0), win.shown.length - 1);
            var r = {};
            for (var k = Math.min(win.anchorIdx, i); k <= Math.max(win.anchorIdx, i); k++) r[win.shown[k].ref] = true;
            win.sel = r;
        } else {
            var one = {};
            one[e.ref] = true;
            win.sel = one;
            win.anchorIdx = i;
        }
        win.curIdx = i;
        if (win.cur !== e.ref) { win.cur = e.ref; win.armRef = ""; fullT.restart(); }
        list.positionViewAtIndex(i, ListView.Contain);
    }
    // mods: Shift extends the selection from the anchor to the new row, like Files. setCur walks `win.shown`
    // (the entries the filter and the search leave visible), so a hidden entry is never swept into the range.
    function step(d, mods) { win.setCur(Math.max(0, Math.min(win.shown.length - 1, (win.curIdx < 0 ? -1 : win.curIdx) + d)), mods || 0); }

    // ── actions ──────────────────────────────────────────────────────
    function copyRef(ref, plain, close) {
        win.runOp(["copy", ref].concat(plain ? ["plain"] : []), function (r) {
            win.say(r.ok ? r.message : r.error);
            if (r.ok && close) quitT.start();
        });
    }
    function copyCurrent(close) {
        if (win.selRefs.length > 1) { win.copyJoined(close); return; }
        if (!win.actRef.length) return;
        if (win.edited && win.editText.length) {
            win.runOp(["copytext", win.editText], function (r) { win.say(r.ok ? qsTr("Copied as edited") : r.error); if (r.ok && close) quitT.start(); });
            return;
        }
        win.copyRef(win.actRef, false, close);
    }
    function copyJoined(close) {
        var refs = win.selRefs.filter(function (x) { var e = win.entryOf(x); return e && e.kind !== "image" && e.kind !== "binary"; });
        if (!refs.length) { win.say(qsTr("Pictures cannot be joined; select text entries")); return; }
        var parts = [], i = 0;
        var next = function () {
            if (i >= refs.length) {
                win.runOp(["copytext", parts.join("\n")], function (r) {
                    win.say(r.ok ? qsTr("Copied %1 entries joined").arg(parts.length) : r.error);
                    if (r.ok && close) quitT.start();
                });
                return;
            }
            win.runOp(["full", refs[i]], function (r) { if (r.ok && r.text !== undefined) parts.push(r.text); i++; next(); });
        };
        next();
    }
    function pasteCurrent() {
        var e = win.curEntry;
        if (!e) return;
        if (e.kind === "binary") { win.say(qsTr("Paste works for text and pictures; use Copy for other data")); return; }
        var finish = function (r) {
            if (!r.ok) { win.say(r.error); return; }
            // after this window closes, the last window has the focus again: ask Hyprland to paste there
            Quickshell.execDetached(["sh", "-c", "sleep 0.35; exec \"$0\" plain-paste", win.nc]);
            quitT.start();
        };
        if (e.kind === "image") {               // the picture as it is; the helper waits for the other window by itself
            Quickshell.execDetached(["sh", "-c", "sleep 0.3; exec python3 \"$0\" paste \"$1\"", win.io, win.actRef]);
            quitT.start();
            return;
        }
        if (win.edited && win.editText.length) win.runOp(["copytext", win.editText], finish);
        else win.runOp(["copy", win.actRef, "plain"], finish);
    }
    function entryOf(ref) {
        for (var i = 0; i < win.entries.length; i++) if (win.entries[i].ref === ref) return win.entries[i];
        return null;
    }
    function targets() { return win.selRefs.length ? win.selRefs : (win.actRef.length ? [win.actRef] : []); }
    function pinToggle(refs) {
        refs = refs || win.targets();
        var pins = [], ids = [];
        for (var i = 0; i < refs.length; i++) { var e = win.entryOf(refs[i]); if (!e) continue; if (e.pinned) pins.push(e.pinKey); else ids.push(e.id); }
        if (ids.length) win.act(["pin"].concat(ids));
        else if (pins.length) win.act(["unpin"].concat(pins));
    }
    function removeRefs(refs) {
        refs = refs || win.targets();
        var ids = [], pins = [];
        for (var i = 0; i < refs.length; i++) { var e = win.entryOf(refs[i]); if (!e) continue; if (e.pinned) pins.push(e.pinKey); else ids.push(e.id); }
        if (ids.length) win.act(["delete"].concat(ids));
        if (pins.length) win.act(["unpin"].concat(pins));
        win.sel = ({});
        win.armRef = "";
    }
    // popups-safety: Delete reaches the same destructive action as the menu's Remove row, so it asks the
    // same way (MenuModel.confirmStep keyed on what is selected): the first press arms, a second
    // separate press within 4 s removes. A held key (auto-repeat), a press inside the double-click
    // interval, moving to another entry or the timeout never remove anything.
    function deleteKey(autoRepeat) {
        if (!win.actRef.length || autoRepeat) return;
        var key = win.targets().join("|");
        var r = MenuModel.confirmStep(win.armRef, win.armAt, key, Date.now(), MenuModel.dblMs(Qt.styleHints));
        if (r.verdict === "act") { win.armRef = ""; win.armAt = 0; win.removeRefs(); return; }
        win.armRef = r.key;
        win.armAt = r.at;
        armT.restart();
        win.say(win.targets().length > 1 ? qsTr("Press Delete again to remove %1 entries").arg(win.targets().length)
                                         : qsTr("Press Delete again to remove it from the history"));
    }
    function saveCurrent() { if (win.actRef.length) win.act(["save", win.actRef]); }
    function openLink() { var e = win.curEntry; if (e && e.url) Quickshell.execDetached(["xdg-open", e.url]); }
    function setRecording(on) { win.runOp(["recording", on ? "on" : "off"], function (r) { win.recording = !!r.recording; win.paused = !!r.paused; win.say(r.ok ? r.message : r.error); }); }

    function ocrImage(e) {
        var en = e || win.curEntry;
        if (!en || en.kind !== "image" || !en.imagePath) { win.say(qsTr("Select a picture first")); return; }
        ocrSheet.open(en.imagePath, "");
    }
    function rowMenu(e) {
        var many = win.sel[e.ref] && win.selRefs.length > 1;
        var n = win.selRefs.length;
        var rows = [];
        rows.push({ label: many ? qsTr("Copy %1 joined").arg(n) : qsTr("Copy"), icon: "copy", hint: "Enter",
                    action: function () { many ? win.copyJoined(false) : win.copyRef(e.ref, false, false); } });
        if (!many && e.kind !== "image" && e.kind !== "binary")
            rows.push({ label: qsTr("Copy as plain text"), icon: "note", action: function () { win.copyRef(e.ref, true, false); } });
        if (!many && e.kind !== "binary")
            rows.push({ label: qsTr("Paste into the last window"), icon: "clip", hint: "Shift+Enter", action: function () { win.pasteCurrent(); } });
        if (!many && e.kind === "image" && e.imagePath)
            rows.push({ label: qsTr("Copy text from image"), icon: "shot-ocr", hint: "Ctrl+E", action: function () { win.ocrImage(e); } });
        if (!many && e.url) rows.push({ label: qsTr("Open link"), icon: "globe", action: function () { Quickshell.execDetached(["xdg-open", e.url]); } });
        rows.push({ separator: true });
        rows.push({ label: e.pinned ? qsTr("Unpin") : (many ? qsTr("Pin %1").arg(n) : qsTr("Pin")), icon: "star", hint: "P",
                    action: function () { win.pinToggle(many ? win.selRefs : [e.ref]); } });
        if (!many) rows.push({ label: qsTr("Save as a file"), icon: "dl", action: function () { win.act(["save", e.ref]); } });
        rows.push({ separator: true });
        rows.push({ label: many ? qsTr("Remove %1 from history").arg(n) : (e.pinned ? qsTr("Remove pin") : qsTr("Remove from history")),
                    icon: "trash", hint: "Del", danger: true, confirm: true, action: function () { win.removeRefs(many ? win.selRefs : [e.ref]); } });
        return rows;
    }
    // The menu card is drawn INSIDE this window: the app runs as its own qs instance
    // (`nyxus-clipboard app`), where the shell's layer-shell menu surface does not exist.
    function openMenu(item, pos, rows, title) {
        var gp = item.mapToItem(menuLayer, pos.x, pos.y);
        menuLayer.rows = rows;
        menuLayer.title = title;
        menuLayer.mx = gp.x;
        menuLayer.my = gp.y;
        menuLayer.shown = true;
        menuFocus.forceActiveFocus();
    }

    function handleKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0, shift = (ev.modifiers & Qt.ShiftModifier) !== 0;
        if (win.askClear) { if (ev.key === Qt.Key_Escape) { win.askClear = false; return true; } return false; }
        if (ocrSheet.shown) return false;
        if (ctrl && ev.key === Qt.Key_E) { win.ocrImage(null); return true; }
        switch (ev.key) {
        case Qt.Key_Up: win.step(-1, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_Down: win.step(1, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_PageUp: win.step(-8, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_PageDown: win.step(8, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_Home: win.setCur(0, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_End: win.setCur(win.shown.length - 1, shift ? Qt.ShiftModifier : 0); return true;
        case Qt.Key_Return: case Qt.Key_Enter:
            if (shift) win.pasteCurrent(); else win.copyCurrent(true);
            return true;
        case Qt.Key_Delete: win.deleteKey(ev.isAutoRepeat === true); return true;
        case Qt.Key_Escape:
            if (win.query.length) { search.text = ""; win.query = ""; return true; }
            if (win.selRefs.length > 1) { win.sel = ({}); return true; }
            return false;
        case Qt.Key_C: if (ctrl) { win.copyCurrent(false); return true; } break;
        case Qt.Key_F: if (ctrl) { search.inputItem.forceActiveFocus(); return true; } break;
        case Qt.Key_A: if (ctrl) { var s = {}; win.shown.forEach(function (e) { s[e.ref] = true; }); win.sel = s; return true; } break;
        case Qt.Key_P: if (!ctrl) { win.pinToggle(); return true; } break;
        case Qt.Key_S: if (ctrl) { win.saveCurrent(); return true; } break;
        }
        if (!ctrl && ev.key >= Qt.Key_1 && ev.key <= Qt.Key_9) {
            var i = ev.key - Qt.Key_1;
            if (i < win.shown.length) { win.copyRef(win.shown[i].ref, false, true); return true; }
        }
        if (!ctrl && ev.text && ev.text.length === 1 && ev.text.charCodeAt(0) > 32) {        // typing searches
            search.inputItem.forceActiveFocus();
            search.text = search.text + ev.text;
            win.query = search.text;
            return true;
        }
        return false;
    }

    Timer { id: noticeT; interval: 4000; onTriggered: win.notice = "" }
    Timer { id: armT; interval: MenuModel.confirmMs(); onTriggered: { win.armRef = ""; win.armAt = 0; } }
    Timer { id: quitT; interval: 180; onTriggered: Qt.quit() }
    Timer { id: fullT; interval: 120; onTriggered: { win.full = ({}); win.edited = false; if (win.cur.length) { fullProc.command = ["python3", win.io, "full", win.cur]; fullProc.running = false; fullProc.running = true; } } }
    Timer { id: settle; interval: 400; onTriggered: win.refresh() }

    Process {
        id: listProc
        command: ["python3", win.io, "list"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.entries = j.entries || [];
                    win.counts = j.counts || {};
                    win.pinnedCount = j.pinned || 0;
                    win.recording = j.recording !== false;
                    win.paused = j.paused === true;
                    win.loaded = true;
                    var keep = {};
                    for (var i = 0; i < win.entries.length; i++) if (win.sel[win.entries[i].ref]) keep[win.entries[i].ref] = true;
                    win.sel = keep;
                    if (!win.entryOf(win.cur) && win.shown.length) Qt.callLater(function () { win.setCur(0, 0); });
                    else for (var k = 0; k < win.shown.length; k++) if (win.shown[k].ref === win.cur) win.curIdx = k;
                } catch (e) { win.say(qsTr("The history could not be read.")); }
            }
        }
    }
    Process {
        id: opProc
        running: false
        command: ["true"]
        stdout: StdioCollector { onStreamFinished: win.opDone(this.text) }
        onRunningChanged: if (!running) Qt.callLater(win.pump)
    }
    Process {
        id: fullProc
        running: false
        command: ["true"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { win.full = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { win.full = ({ "ok": false }); }
                win.editText = win.full.text || "";
                win.edited = false;
            }
        }
    }
    // follow the history: the cliphist database changes when something is copied
    Process {
        id: watch
        running: win.visible
        command: ["inotifywait", "-mq", "-e", "close_write,modify,moved_to", "--format", "%e",
                  (Quickshell.env("XDG_CACHE_HOME") || (Quickshell.env("HOME") + "/.cache")) + "/cliphist"]
        stdout: SplitParser { onRead: function () { settle.restart(); } }
    }

    // ── the face ─────────────────────────────────────────────────────
    Item {
        id: body
        anchors.fill: parent
        focus: true
        Keys.onPressed: function (ev) { if (win.handleKey(ev)) ev.accepted = true; }

        RowLayout {
            anchors.fill: parent
            spacing: Theme.s5

            AppRail {
                narrow: true
                AppNav { cap: qsTr("Show") }
                Repeater {
                    model: [["all", qsTr("All"), "clip"], ["pinned", qsTr("Pinned"), "star"], ["text", qsTr("Text"), "note"],
                            ["link", qsTr("Links"), "globe"], ["code", qsTr("Code"), "code"], ["color", qsTr("Colours"), "brush"],
                            ["image", qsTr("Pictures"), "img"]]
                    delegate: AppNav {
                        required property var modelData
                        icon: modelData[2]
                        label: modelData[1]
                        current: win.filter === modelData[0]
                        count: {
                            var k = modelData[0];
                            var n = k === "all" ? win.entries.length : (k === "pinned" ? win.pinnedCount : (win.counts[k] || 0));
                            return n > 0 ? String(n) : "";
                        }
                        onTapped: { win.filter = modelData[0]; win.sel = ({}); win.curIdx = -1; if (win.shown.length) win.setCur(0, 0); body.forceActiveFocus(); }
                    }
                }
                AppNav { cap: qsTr("Recorder") }
                AppNav {
                    icon: win.recording ? "eye" : "pause"
                    label: win.recording ? qsTr("Recording") : qsTr("Paused")
                    count: win.recording ? qsTr("on") : qsTr("off")
                    onTapped: win.setRecording(!win.recording)
                }
                AppNav {
                    icon: "trash"
                    label: qsTr("Clear history…")
                    onTapped: win.askClear = true
                }
                Item { Layout.fillHeight: true; implicitHeight: Theme.s4 }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Theme.s3

                AppBar {
                    Layout.fillWidth: true
                    SetField {
                        id: search
                        Layout.preferredWidth: 300
                        placeholder: qsTr("Search the clipboard history")
                        onEdited: function (t) { win.query = t; win.curIdx = -1; if (win.shown.length) win.setCur(0, 0); }
                        inputItem.Keys.onDownPressed: { body.forceActiveFocus(); win.step(1); }
                        inputItem.Keys.onReturnPressed: { body.forceActiveFocus(); win.copyCurrent(true); }
                        inputItem.Keys.onEscapePressed: { search.text = ""; win.query = ""; body.forceActiveFocus(); }
                    }
                    trailing: [
                        AppGhost { icon: "copy"; mark: win.selRefs.length > 1 ? qsTr("Copy %1").arg(win.selRefs.length) : qsTr("Copy"); enabled: win.actRef.length > 0; onTapped: win.copyCurrent(false) },
                        AppGhost { icon: "star"; on: !!win.curEntry && win.curEntry.pinned; checked: !!win.curEntry && win.curEntry.pinned; enabled: win.actRef.length > 0; onTapped: win.pinToggle() },
                        AppDiv {},
                        AppGhost { icon: "trash"; enabled: win.actRef.length > 0; onTapped: win.deleteKey(false) }
                    ]
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4

                    // ── the history ──────────────────────────────────
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        RoseFace {
                            asWell: true; roseRadius: Theme.rPlate
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.soften(Theme.void_, 0.34)
                            border.width: Theme.hair
                            border.color: Theme.swSoft(Theme.washInk, Theme.aWash)
                        }
                        BoardFrame { anchors.fill: parent; pool: false }          // T-0218
                        ListView {
                            id: list
                            anchors.fill: parent
                            anchors.margins: Theme.s2
                            clip: true
                            model: win.shown
                            boundsBehavior: Flickable.StopAtBounds
                            section.property: "group"
                            section.delegate: Item {
                                required property string section
                                width: list.width
                                height: 30
                                AppCap { anchors.left: parent.left; anchors.leftMargin: Theme.s4; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s2; label: parent.section }
                            }
                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool chosen: !!win.sel[row.modelData.ref]
                                readonly property bool isCur: row.modelData.ref === win.cur
                                width: list.width
                                height: 58
                                RoseFace {
                                    asRow: true; on: row.chosen; edgeInk: row.isCur && body.activeFocus && !row.chosen ? (Theme.mxBleed ? Theme.mbW : Theme.ringInk) : "transparent"
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    radius: Theme.r1
                                    color: row.chosen ? Theme.soften(Theme.accFill, 0.22) : "transparent"
                                    border.width: row.chosen || (row.isCur && body.activeFocus) ? Theme.hair : 0
                                    border.color: row.chosen ? Theme.swSoft(Theme.swWeave, 0.7) : Theme.soften((Theme.mxBleed ? Theme.mbW : Theme.ringInk), Theme.aFocus)
                                }
                                SmoothRect {
                                    visible: win.armRef.length > 0 && win.armRef.split("|").indexOf(row.modelData.ref) >= 0
                                    anchors.fill: parent
                                    anchors.margins: 1
                                    radius: Theme.r1
                                    color: Theme.swSoft(Theme.swDanger, 0.16)
                                    border.width: Theme.hair
                                    border.color: Theme.swSoft(Theme.swDanger, 0.8)
                                }
                                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; hovered: rowHov.hovered && !row.chosen }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s4
                                    anchors.rightMargin: Theme.s4
                                    spacing: Theme.s4
                                    Item {
                                        Layout.preferredWidth: 40
                                        Layout.preferredHeight: 40
                                        SmoothRect {
                                            anchors.fill: parent
                                            radius: Theme.r1
                                            color: row.modelData.kind === "color" ? row.modelData.color : Theme.soften(Theme.washDim, 0.08)
                                            border.width: Theme.hair
                                            // clip-swatch-1213: a copied dark colour is still a swatch: under the black look it gets a rim of light
                                            border.color: Theme.mxBleed && row.modelData.kind === "color" ? Theme.mbA(0.30) : Theme.swSoft(Theme.seamInk, 0.6)
                                        }
                                        Image {
                                            anchors.fill: parent
                                            anchors.margins: 2
                                            visible: row.modelData.kind === "image" && status === Image.Ready
                                            source: row.modelData.imagePath ? "file://" + row.modelData.imagePath : ""
                                            sourceSize.width: 80
                                            sourceSize.height: 80
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }
                                        LookIcons.Art {
                                            id: rowKindArt
                                            anchors.centerIn: parent
                                            visible: row.modelData.kind !== "image" && row.modelData.kind !== "color"
                                            size: Theme.s8
                                            name: win.kindArt(row.modelData.kind)
                                        }
                                        SetGlyph { mx: Theme.mx
                                            anchors.centerIn: parent
                                            visible: row.modelData.kind !== "image" && row.modelData.kind !== "color" && !rowKindArt.drawn
                                            name: win.kindGlyph(row.modelData.kind)
                                            size: 18
                                            color: row.modelData.kind === "text" ? Theme.swBody : Theme.swAccInk
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2
                                        Text {
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: row.modelData.kind === "image" ? qsTr("Picture") + (row.modelData.dims ? "  " + row.modelData.dims : "") : row.modelData.text
                                            color: Theme.swText
                                            font.family: row.modelData.kind === "code" || row.modelData.kind === "color" ? Theme.fNum : Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
                                            renderType: Theme.textCrisp
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: win.kindLabel(row.modelData.kind) + (row.modelData.time ? "  ·  " + win.ago(row.modelData.time) : "")
                                                  + (row.modelData.url ? "  ·  " + row.modelData.url.replace(/^https?:\/\//, "").split("/")[0] : "")
                                            color: Theme.swLabel
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            elide: Text.ElideRight
                                            renderType: Theme.textCrisp
                                        }
                                    }
                                    SetGlyph { mx: Theme.mx; visible: row.modelData.pinned; name: "star"; size: 14; color: Theme.swLight }
                                    Text {
                                        visible: row.index < 9
                                        text: String(row.index + 1)
                                        color: Theme.swLabel
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        renderType: Theme.textCrisp
                                    }
                                }
                                HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                                Item {
                                    id: dragItem
                                    width: 1; height: 1
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.CopyAction
                                    Drag.active: rowMouse.drag.active
                                    Drag.mimeData: row.modelData.kind === "image" && row.modelData.imagePath
                                                   ? ({ "text/uri-list": "file://" + row.modelData.imagePath + "\r\n" })
                                                   : ({ "text/plain": row.isCur && win.full.text !== undefined ? (win.edited ? win.editText : win.full.text) : row.modelData.text })
                                    Drag.onDragFinished: { dragItem.x = 0; dragItem.y = 0; }
                                }
                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    drag.target: dragItem
                                    drag.threshold: 10
                                    onClicked: function (m) {
                                        body.forceActiveFocus();
                                        if (m.button === Qt.RightButton) {
                                            if (!row.chosen) win.setCur(row.index, 0);
                                            win.openMenu(row, Qt.point(m.x, m.y), win.rowMenu(row.modelData), win.kindLabel(row.modelData.kind));
                                            return;
                                        }
                                        win.setCur(row.index, m.modifiers);
                                    }
                                    onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) win.copyRef(row.modelData.ref, false, true); }
                                }
                            }
                        }
                        SetEmpty {
                            anchors.fill: parent
                            visible: win.loaded && win.shown.length === 0
                            icon: win.query.length ? "search" : "clip"
                            title: win.query.length ? qsTr("Nothing matches “%1”").arg(win.query)
                                 : (win.entries.length ? qsTr("Nothing of this kind yet") : qsTr("The clipboard history is empty"))
                            text: !win.recording ? qsTr("Recording is paused — turn it on in the rail to keep new copies.")
                                  : (win.entries.length ? "" : qsTr("Copy something anywhere and it appears here."))
                        }
                    }

                    // ── the preview pane ─────────────────────────────
                    Item {
                        Layout.preferredWidth: 320
                        Layout.fillHeight: true
                        RoseFace {
                            asWell: true; roseRadius: Theme.rPlate
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.soften(Theme.void_, 0.26)
                            border.width: Theme.hair
                            border.color: Theme.swSoft(Theme.washInk, Theme.aWash)
                        }
                        BoardFrame { anchors.fill: parent; pool: false }          // T-0218
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            spacing: Theme.s4
                            visible: !!win.curEntry && win.selRefs.length <= 1
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Item {
                                    implicitWidth: 16; implicitHeight: 16
                                    LookIcons.Art { id: curKindArt; anchors.centerIn: parent; size: Theme.s7; name: win.curEntry ? win.kindArt(win.curEntry.kind) : "" }
                                    SetGlyph { mx: Theme.mx; visible: !curKindArt.drawn; anchors.centerIn: parent; name: win.curEntry ? win.kindGlyph(win.curEntry.kind) : "clip"; size: 16; color: Theme.swAccInk }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: win.curEntry ? win.kindLabel(win.curEntry.kind) + (win.curEntry.pinned ? "  ·  " + qsTr("pinned") : "") : ""
                                    color: Theme.swText
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.DemiBold
                                    renderType: Theme.textCrisp
                                }
                                Text {
                                    text: win.curEntry ? win.ago(win.curEntry.time) : ""
                                    color: Theme.swLabel
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    renderType: Theme.textCrisp
                                }
                            }
                            // the content: picture / colour / editable text
                            Item {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                SmoothRect {
                                    anchors.fill: parent
                                    radius: Theme.r1
                                    color: win.curEntry && win.curEntry.kind === "color" ? win.curEntry.color : Theme.soften(Theme.void_, 0.4)
                                    border.width: Theme.hair
                                    border.color: Theme.mxBleed && win.curEntry && win.curEntry.kind === "color" ? Theme.mbA(0.30) : Theme.swSoft(Theme.seamInk, Theme.aRule)
                                }
                                Image {
                                    anchors.fill: parent
                                    anchors.margins: Theme.s3
                                    visible: !!win.curEntry && win.curEntry.kind === "image"
                                    source: win.curEntry && win.curEntry.imagePath ? "file://" + win.curEntry.imagePath : ""
                                    sourceSize.width: 640
                                    sourceSize.height: 640
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: true
                                }
                                Flickable {
                                    id: textFlick
                                    visible: !!win.curEntry && win.curEntry.kind !== "image" && win.curEntry.kind !== "color" && win.curEntry.kind !== "binary"
                                    anchors.fill: parent
                                    anchors.margins: Theme.s4
                                    clip: true
                                    contentWidth: width
                                    contentHeight: editor.implicitHeight
                                    boundsBehavior: Flickable.StopAtBounds
                                    TextEdit {
                                        renderType: Theme.textCrisp
                                        id: editor
                                        width: textFlick.width
                                        text: win.editText
                                        color: Theme.swText
                                        selectionColor: Theme.soften(Theme.accFill, 0.45)
                                        selectedTextColor: Theme.swText
                                        font.family: win.curEntry && win.curEntry.kind === "code" ? Theme.fNum : Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        onTextChanged: if (activeFocus) { win.editText = text; win.edited = text !== (win.full.text || ""); }
                                        Keys.onEscapePressed: body.forceActiveFocus()
                                    }
                                }
                                Column {
                                    visible: !!win.curEntry && win.curEntry.kind === "color"
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    anchors.margins: Theme.s4
                                    SmoothRect {
                                        width: colorText.implicitWidth + 2 * Theme.s4
                                        height: 30
                                        radius: Theme.r1
                                        color: Theme.soften(Theme.void_, 0.7)
                                        Text {
                                            id: colorText
                                            anchors.centerIn: parent
                                            text: win.curEntry ? (win.curEntry.value || win.curEntry.color || "") + (win.curEntry.value && win.curEntry.value !== win.curEntry.color ? "   " + win.curEntry.color : "") : ""
                                            color: Theme.swText
                                            font.family: Theme.fNum
                                            font.pixelSize: Theme.tBody
                                            renderType: Theme.textCrisp
                                        }
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: !win.curEntry ? "" : win.curEntry.kind === "image" ? (win.curEntry.dims || "") + "  ·  " + qsTr("Drag it into any app, or Save as a file")
                                      : (win.full.chars !== undefined ? qsTr("%1 characters · %2 words · %3").arg(win.full.chars).arg(win.full.words).arg(win.full.lines === 1 ? qsTr("1 line") : qsTr("%1 lines").arg(win.full.lines))
                                         + (win.edited ? "  ·  " + qsTr("edited — Copy takes your version") : "") : qsTr("Reading…"))
                                color: win.edited ? Theme.swAccInk : Theme.swLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.WordWrap
                                renderType: Theme.textCrisp
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetButton { primary: true; small: true; text: win.edited ? qsTr("Copy edited") : qsTr("Copy"); onClicked: win.copyCurrent(false) }
                                SetButton { small: true; visible: !!win.curEntry && win.curEntry.kind !== "image" && win.curEntry.kind !== "binary"; text: qsTr("Paste"); onClicked: win.pasteCurrent() }
                                SetButton { small: true; visible: !!win.curEntry && win.curEntry.kind !== "image" && win.curEntry.kind !== "binary"; text: qsTr("Plain text"); onClicked: win.copyRef(win.actRef, true, false) }
                                SetButton { small: true; visible: !!win.curEntry && win.curEntry.kind === "image"; text: qsTr("Copy text"); onClicked: win.ocrImage(null) }
                                SetButton { small: true; visible: !!win.curEntry && !!win.curEntry.url; text: qsTr("Open link"); onClicked: win.openLink() }
                                SetButton { small: true; text: win.curEntry && win.curEntry.pinned ? qsTr("Unpin") : qsTr("Pin"); onClicked: win.pinToggle() }
                                SetButton { small: true; text: qsTr("Save"); onClicked: win.saveCurrent() }
                                SetButton { small: true; danger: true; text: qsTr("Remove"); confirmText: qsTr("Click again to remove"); onClicked: win.removeRefs() }
                            }
                        }
                        // several selected
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s5
                            spacing: Theme.s4
                            visible: win.selRefs.length > 1
                            SetGlyph { mx: Theme.mx; name: "layers"; size: 40; color: Theme.swAccInk }
                            Text {
                                text: qsTr("%1 entries selected").arg(win.selRefs.length)
                                color: Theme.swText
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.tHead
                                font.weight: Font.DemiBold
                                renderType: Theme.textCrisp
                            }
                            Text {
                                Layout.fillWidth: true
                                text: qsTr("Copy joins the text entries, one per line, in the order shown.")
                                color: Theme.swBody
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                wrapMode: Text.WordWrap
                                renderType: Theme.textCrisp
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetButton { primary: true; small: true; text: qsTr("Copy joined"); onClicked: win.copyJoined(false) }
                                SetButton { small: true; text: qsTr("Pin all"); onClicked: win.pinToggle() }
                                SetButton { small: true; danger: true; text: qsTr("Remove all"); confirmText: qsTr("Click again to remove"); onClicked: win.removeRefs() }
                            }
                            Item { Layout.fillHeight: true }
                        }
                        SetEmpty {
                            anchors.fill: parent
                            visible: !win.curEntry && win.selRefs.length <= 1
                            icon: "clip"
                            title: qsTr("Nothing selected")
                            text: qsTr("Pick an entry to see all of it.")
                        }
                    }
                }

                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: (win.notice.length ? win.notice : (win.entries.length - win.pinnedCount) + " " + qsTr("in history") + "  ·  "
                           + win.pinnedCount + " " + qsTr("pinned") + "  ·  " + qsTr("Enter copies and closes · Shift+Enter pastes · 1–9 quick copy"))
                    color: win.notice.length ? Theme.swText : Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }
        }
    }

    OcrSheet { id: ocrSheet; onCopied: win.say(qsTr("Copied the text from the picture")); onClosed: body.forceActiveFocus() }

    // ── the in-window context menu ───────────────────────────────────
    Item {
        id: menuLayer
        property bool shown: false
        property var rows: []
        property string title: ""
        property real mx: 0
        property real my: 0
        function close() { menuLayer.shown = false; body.forceActiveFocus(); }
        anchors.fill: parent
        visible: menuLayer.shown
        z: 60
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onPressed: menuLayer.close() }
        FocusScope {
            id: menuFocus
            anchors.fill: parent
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_Escape) { menuLayer.close(); ev.accepted = true; return; }
                ev.accepted = mcard.handleKey(ev.key, ev.text, ev.modifiers, ev.isAutoRepeat) !== false;
            }
        }
        MenuCard {
            id: mcard
            entries: menuLayer.shown ? menuLayer.rows : []
            title: menuLayer.title
            x: Math.round(Math.max(8, Math.min(menuLayer.mx, menuLayer.width - width - 8)))
            y: Math.round(Math.max(8, Math.min(menuLayer.my, menuLayer.height - height - 8)))
            onPicked: function (entry) { menuLayer.close(); if (entry && entry.action) entry.action(); }
            onDismissRequested: menuLayer.close()
        }
    }

    // ── clear history? (pins stay) ───────────────────────────────────
    Item {
        anchors.fill: parent
        visible: win.askClear
        Rectangle { anchors.fill: parent; radius: Theme.r1; color: Theme.soften(Theme.void_, 0.58) }
        MouseArea { anchors.fill: parent; onClicked: win.askClear = false }
        Item {
            anchors.centerIn: parent
            width: 440
            height: clearCol.implicitHeight + 2 * Theme.s7
            StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 2; floorOn: true; ground: Theme.elevated }
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: clearCol
                anchors.fill: parent
                anchors.margins: Theme.s7
                spacing: Theme.s5
                RowLayout {
                    spacing: Theme.s4
                    SetGlyph { mx: Theme.mx; name: "trash"; size: 32; color: Theme.swDanger }
                    Text { text: qsTr("Clear the clipboard history?"); color: Theme.swText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("All %1 history entries are removed. Your %2 pinned items stay. This cannot be undone.")
                          .arg(win.entries.length - win.pinnedCount).arg(win.pinnedCount)
                    color: Theme.swBody
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                }
                RowLayout {
                    Layout.fillWidth: true
                    Item { Layout.fillWidth: true }
                    SetButton { text: qsTr("Cancel"); onClicked: win.askClear = false }
                    SetButton {
                        danger: true
                        text: qsTr("Clear history")
                        confirmText: qsTr("Click again to clear")
                        onClicked: { win.askClear = false; win.sel = ({}); win.cur = ""; win.act(["clear"]); }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "clipboard"
        function ready(): string { return "ready"; }
        function state(): string {
            return JSON.stringify({ "entries": win.entries.length, "shown": win.shown.length, "filter": win.filter,
                                    "query": win.query, "cur": win.cur, "act": win.actRef, "selected": win.selRefs.length,
                                    "recording": win.recording, "notice": win.notice });
        }
        function filter(k: string): string { win.filter = k; return win.filter; }
        function find(q: string): string { search.text = q; win.query = q; return String(win.shown.length); }
    }
}
