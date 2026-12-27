pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Keyboard shortcuts.
// TRK-3204 made this a searchable list of the common binds, typed by hand.
// to-do S2 (2026-11-20) makes it the REAL list and an editor:
//
//   · READ   every bind Hyprland has right now (`hyprctl binds -j`, through
//            settings-io.py `binds-list`), grouped and searchable. On 0.57
//            `binds -j` only says `HL.Dispatcher(exec_cmd)`, so the helper
//            reads what each chord does from the Lua config files.
//   · WRITE  only the USER's own binds: add, edit, switch off. They live in
//            ~/.config/nyxus/user-binds.json and are written out as BOTH
//            conf.d/nyxus-user-binds.conf (0.56) and
//            lua/nyxus/nyxus-user-binds.lua (0.57). The main config is never
//            rewritten. Every save is also applied to the running compositor,
//            and UserBinds.qml puts them back after a reload, so they work
//            even before the main config includes the file.
//   · REFUSE a chord something else already holds (here, as you type, and
//            again in the helper) — 0.56 would fire both, 0.57 refuses the
//            second bind of a chord in its config.
//
// Nothing here opens a terminal and nothing asks for a password.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Keyboard shortcuts")
    blurb: qsTr("Every shortcut in use right now, and your own. Search, add, change or switch off yours.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))

    property string query: ""
    property var binds: []
    property var userBinds: []
    property var conflicts: []
    property var info: ({})
    property bool probed: false
    property string loadError: ""
    property string saveNote: ""
    property bool saveBad: false
    property string saveWhy: ""          // a refused or failed save, in words: its own row under your shortcuts
    property bool listRead: false        // the last read brought a whole list (settings-io.py answered)

    // ── the editor ─────────────────────────────────────────────────────
    property bool editing: false
    property string edId: ""             // "" = a new bind
    property var edMods: []
    property string edKey: ""
    property string edAction: "exec"
    property string edArg: ""
    property string edLabel: ""
    property bool edEnabled: true
    property bool capturing: false

    readonly property var modOrder: ["SUPER", "CTRL", "ALT", "SHIFT"]
    readonly property var modBits: ({ "SUPER": 64, "CTRL": 4, "ALT": 8, "SHIFT": 1 })
    readonly property var groupOrder: ["Your shortcuts", "Apps & commands", "Windows & focus",
                                       "Workspaces", "Screenshots & recording",
                                       "Media & hardware keys", "Session", "Mouse"]

    function groupTitle(g) {
        switch (g) {
        case "Your shortcuts": return qsTr("Your shortcuts");
        case "Apps & commands": return qsTr("Apps & commands");
        case "Windows & focus": return qsTr("Windows & focus");
        case "Workspaces": return qsTr("Workspaces");
        case "Screenshots & recording": return qsTr("Screenshots & recording");
        case "Media & hardware keys": return qsTr("Media & hardware keys");
        case "Session": return qsTr("Session");
        case "Mouse": return qsTr("Mouse");
        }
        return g;
    }

    function cidOf(mods, key) {
        var m = 0;
        for (var i = 0; i < mods.length; ++i)
            m += page.modBits[mods[i]] || 0;
        return m + ":" + String(key).trim().toLowerCase();
    }

    function chordText(mods, key) {
        var names = { "SUPER": "Super", "CTRL": "Ctrl", "ALT": "Alt", "SHIFT": "Shift" };
        var out = [];
        for (var i = 0; i < page.modOrder.length; ++i)
            if (mods.indexOf(page.modOrder[i]) >= 0)
                out.push(names[page.modOrder[i]]);
        if (key !== "")
            out.push(key.length === 1 ? key.toUpperCase() : key);
        return out.join(" + ");
    }

    function actionText(act, arg) {
        switch (act) {
        case "exec": return qsTr("Run %1").arg(arg);
        case "workspace": return qsTr("Go to workspace %1").arg(arg);
        case "movetoworkspace": return qsTr("Move window to workspace %1").arg(arg);
        case "killactive": return qsTr("Close window");
        case "togglefloating": return qsTr("Float or tile window");
        case "fullscreen": return qsTr("Fullscreen");
        }
        return act;
    }

    function reload() { listProc.fresh(); }
    // a save sends the whole list, so it needs a list read since the last look and since the last save
    readonly property bool listFresh: page.listRead && !listProc.waiting
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        if (page.saveBad && !saveProc.running && !page.editing) page.saveSays("", "");
        page.probed = false; page.listRead = false; page.loadError = "";
        page.reload();
    }

    Component.onCompleted: page.reload()

    // T-0244 · an answer counts only when it was asked for since the page was shown (the rule of Firewall and Updates).
    // fresh() ends a run still under way, whose answer is not used, and asks anew. After `readLimit` the question has
    // failed, whether its tool ever ends or not. `answered` comes once per question; code 0 is a tool that ended well.
    property int readLimit: 15000
    component Reading: Process {
        id: rd
        property bool waiting: false
        property bool _again: false
        property int _code: -1
        property string _out: ""
        signal answered(int code, string text)
        function fresh() {
            rd.waiting = true;
            rd._limit.restart();
            if (rd.running) { rd._again = true; rd.running = false; }
            else rd.running = true;
        }
        property Timer _limit: Timer {
            interval: page.readLimit
            onTriggered: {
                rd.waiting = false; rd._again = false;
                if (rd.running) rd.signal(9);
                rd.answered(-2, "");
            }
        }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) return;
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            if (!rd.waiting) return;
            rd.waiting = false;
            rd._limit.stop();
            rd.answered(c, t);
        }
    }

    Reading {
        id: listProc
        running: false
        command: ["python3", page.io, "binds-list"]
        // A failed read is said ONCE, on the status row below. It was said three times: an amber line
        // floating above the first section (SetPage's failNotes, from here), "Could not read the
        // shortcuts", and "Hyprland is not responding".
        onAnswered: function (code, text) {
            var v = null;
            try { v = JSON.parse(text); } catch (e) { v = null; }
            page.probed = true;
            if (code !== 0) { page.listLost(v && v.error ? String(v.error) : qsTr("The shortcut reader stopped with an error.")); return; }
            if (!v || !Array.isArray(v.binds) || !Array.isArray(v.user)) { page.listLost(qsTr("No readable answer.")); return; }
            page.listRead = true;
            page.loadError = v.ok ? "" : /^Expecting value/.test(String(v.error || "")) ? qsTr("The window manager did not answer") : String(v.error || "");
            page.binds = v.binds;
            page.userBinds = v.user;
            page.conflicts = v.conflicts || [];
            page.info = v;
        }
    }
    // a read that went wrong leaves no old list standing: "2 shortcuts, every key has one job" stood above
    // "Could not read the shortcuts"
    function listLost(why) {
        page.listRead = false;
        page.binds = []; page.userBinds = []; page.conflicts = []; page.info = ({});
        page.loadError = why;
    }

    // ── search + grouping ──────────────────────────────────────────────
    readonly property var shown: {
        var q = page.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < page.binds.length; ++i) {
            var r = page.binds[i];
            if (r.submap !== "")
                continue;
            if (q !== "") {
                var hay = (r.chord + " " + r.action + " " + r.description + " " + r.group).toLowerCase();
                if (hay.indexOf(q) < 0)
                    continue;
            }
            out.push(r);
        }
        return out;
    }

    readonly property var groups: {
        var by = ({});
        for (var i = 0; i < page.shown.length; ++i) {
            var r = page.shown[i];
            if (!by[r.group])
                by[r.group] = [];
            by[r.group].push(r);
        }
        var out = [];
        for (var j = 0; j < page.groupOrder.length; ++j) {
            var g = page.groupOrder[j];
            if (by[g] && by[g].length)
                out.push({ name: g, rows: by[g] });
        }
        return out;
    }

    // what already holds the chord being edited (system binds and the other
    // user binds; the bind being edited does not conflict with itself)
    readonly property string edConflict: {
        if (!page.editing || page.edKey === "" || !page.edEnabled)
            return "";
        var cid = page.cidOf(page.edMods, page.edKey);
        for (var i = 0; i < page.userBinds.length; ++i) {
            var u = page.userBinds[i];
            if (u.id !== page.edId && u.enabled !== false && u.cid === cid)
                return qsTr("Your shortcut “%1” already uses %2").arg(u.label).arg(u.chord);
        }
        for (var j = 0; j < page.binds.length; ++j) {
            var b = page.binds[j];
            if (b.submap !== "" || b.cid !== cid)
                continue;
            if (b.user !== "")
                continue;   // a live user bind is covered by the list above
            return qsTr("%1 already does “%2”").arg(b.chord).arg(b.description !== "" ? b.description : b.action);
        }
        return "";
    }

    readonly property string edProblem: {
        if (page.edKey === "")
            return qsTr("Press the keys, or type a key name");
        if (!/^(code:\d{1,3}|[A-Za-z0-9_]{1,32})$/.test(page.edKey))
            return qsTr("“%1” is not a key name Hyprland knows").arg(page.edKey);
        if (page.edMods.length === 0 && !/^(F\d{1,2}|Print|XF86\w+|Pause|Scroll_Lock)$/.test(page.edKey))
            return qsTr("Add at least one of Super, Ctrl or Alt · a plain key would stop typing it");
        if (page.edAction === "exec" && page.edArg.trim() === "")
            return qsTr("Say which command to run");
        if ((page.edAction === "workspace" || page.edAction === "movetoworkspace")
                && !/^(-?\d{1,3}|[A-Za-z][\w-]{0,30})$/.test(page.edArg.trim()))
            return qsTr("A workspace is a number like 3, or a short name");
        return "";
    }

    function startAdd() {
        page.edId = "";
        page.edMods = ["SUPER"];
        page.edKey = "";
        page.edAction = "exec";
        page.edArg = "";
        page.edLabel = "";
        page.edEnabled = true;
        page.saveSays("", "");
        page.editing = true;
    }

    function startEdit(u) {
        page.edId = u.id;
        page.edMods = (u.mods || []).slice();
        page.edKey = u.key;
        page.edAction = u.action;
        page.edArg = u.arg || "";
        page.edLabel = u.label || "";
        page.edEnabled = u.enabled !== false;
        page.saveSays("", "");
        page.editing = true;
    }

    function toggleMod(m) {
        var l = page.edMods.slice();
        var i = l.indexOf(m);
        if (i >= 0) l.splice(i, 1); else l.push(m);
        page.edMods = l;
    }

    function plain(u) {
        return { id: u.id, mods: u.mods, key: u.key, action: u.action, arg: u.arg || "",
                 label: u.label || "", enabled: u.enabled !== false };
    }

    // what a save that did not go as asked has to say: `note` is the headline, `why` the reason
    function saveSays(note, why) {
        page.saveBad = note !== "";
        page.saveNote = note;
        page.saveWhy = why;
    }

    function saveList(list) {
        if (saveProc.running)
            return;
        page.saveSays("", "");
        if (!page.listFresh || page.ownUnread !== "") {      // not read, or an old one: never save it
            page.saveSays(qsTr("Not saved"), page.ownUnread !== "" ? page.ownUnread : page.loadError !== "" ? page.loadError
                                           : listProc.waiting ? qsTr("Your shortcuts are still being read") : qsTr("Hyprland did not answer"));
            if (!listProc.waiting) page.reload();
            return;
        }
        saveProc.command = ["python3", page.io, "binds-save", JSON.stringify(list)];
        saveProc.running = true;
    }

    function commitEdit() {
        if (page.edProblem !== "" || page.edConflict !== "")
            return;
        var me = { id: page.edId !== "" ? page.edId : "u" + Date.now(), mods: page.edMods.slice(),
                   key: page.edKey, action: page.edAction,
                   arg: (page.edAction === "exec" || page.edAction === "workspace"
                         || page.edAction === "movetoworkspace") ? page.edArg.trim() : "",
                   label: page.edLabel.trim(), enabled: page.edEnabled };
        var list = [];
        var found = false;
        for (var i = 0; i < page.userBinds.length; ++i) {
            if (page.userBinds[i].id === me.id) { list.push(me); found = true; }
            else list.push(page.plain(page.userBinds[i]));
        }
        if (!found)
            list.push(me);
        page.saveList(list);
    }

    function setEnabled(id, on) {
        var list = [];
        for (var i = 0; i < page.userBinds.length; ++i) {
            var u = page.plain(page.userBinds[i]);
            if (u.id === id)
                u.enabled = on;
            list.push(u);
        }
        page.saveList(list);
    }

    Process {
        id: saveProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.saveSays(qsTr("Save failed"), qsTr("No readable answer; nothing is assumed saved."));
                } else if (!v.ok) {
                    page.saveSays(v.refused ? qsTr("Not saved") : qsTr("Save failed"), String(v.error || ""));
                } else {
                    if (v.live && v.live.errors && v.live.errors.length > 0)
                        page.saveSays(qsTr("Saved, but it reported a problem"), v.live.errors.join(" · "));
                    else
                        page.saveNote = qsTr("Saved and working now.");
                    page.editing = false;
                }
            }
        }
        onRunningChanged: if (!saveProc.running) page.reload()
    }

    Process {
        id: copyProc
        running: false
        onExited: function (code) { page.track(code, qsTr("Could not copy to the clipboard.")); }
    }

    // Qt key -> Hyprland key name, for the "press the keys" capture
    function keyName(ev) {
        var k = ev.key;
        if (k >= Qt.Key_A && k <= Qt.Key_Z)
            return String.fromCharCode(k);
        if (k >= Qt.Key_0 && k <= Qt.Key_9)
            return String.fromCharCode(k);
        if (k >= Qt.Key_F1 && k <= Qt.Key_F35)
            return "F" + (k - Qt.Key_F1 + 1);
        var map = {};
        map[Qt.Key_Return] = "Return"; map[Qt.Key_Enter] = "Return";
        map[Qt.Key_Space] = "space"; map[Qt.Key_Tab] = "Tab"; map[Qt.Key_Escape] = "Escape";
        map[Qt.Key_Backspace] = "BackSpace"; map[Qt.Key_Delete] = "Delete"; map[Qt.Key_Insert] = "Insert";
        map[Qt.Key_Home] = "Home"; map[Qt.Key_End] = "End";
        map[Qt.Key_PageUp] = "Prior"; map[Qt.Key_PageDown] = "Next";
        map[Qt.Key_Left] = "left"; map[Qt.Key_Right] = "right"; map[Qt.Key_Up] = "up"; map[Qt.Key_Down] = "down";
        map[Qt.Key_Print] = "Print"; map[Qt.Key_Pause] = "Pause";
        map[Qt.Key_Slash] = "slash"; map[Qt.Key_Comma] = "comma"; map[Qt.Key_Period] = "period";
        map[Qt.Key_Minus] = "minus"; map[Qt.Key_Equal] = "equal"; map[Qt.Key_Semicolon] = "semicolon";
        map[Qt.Key_BracketLeft] = "bracketleft"; map[Qt.Key_BracketRight] = "bracketright";
        map[Qt.Key_Apostrophe] = "apostrophe"; map[Qt.Key_Backslash] = "backslash"; map[Qt.Key_QuoteLeft] = "grave";
        return map[k] || "";
    }

    ownStage: true

    // ══ WHAT EACH HOLD DOES (T-0146): what the page opens on ═════════════════════════════════════
    // The shortcuts sorted by what is held down: one lane for Super, one for Super + Shift, one for the keys that need
    // nothing held, and so on, the fullest lane first. In a lane every key that has a job stands as its own cap, named as
    // the desktop names it. A cap of your own making is lit; a key that was given two jobs is warm. It is the list the
    // page already read (no key is drawn where the keyboard has it: only the names are known, not this keyboard's map).
    readonly property bool unread: page.loadError !== "" && page.binds.length === 0
    // T-0244: the user's OWN shortcuts file being unreadable (the system list still fine) is its
    // own face — before, it was checked only when saving, and the page said "Yours 0 · None yet".
    readonly property string ownUnread: page.info && page.info.unread ? String(page.info.unread) : ""
    readonly property var lanes: {
        var by = ({}), order = [], clash = ({}), i;
        for (i = 0; i < page.conflicts.length; ++i) clash[page.conflicts[i].cid] = true;
        for (i = 0; i < page.binds.length; ++i) {
            const r = page.binds[i];
            if (r.submap !== "") continue;
            const held = page.modOrder.filter(function (m) { return (r.mods || []).indexOf(m) >= 0; });
            const k = held.join("+");
            if (!by[k]) { by[k] = { held: page.chordText(held, ""), keys: [], seen: ({}) }; order.push(k); }
            if (by[k].seen[r.cid]) continue;
            by[k].seen[r.cid] = true;
            by[k].keys.push({ key: String(r.key || ""), own: String(r.user || "") !== "", clash: clash[r.cid] === true });
        }
        var out = order.map(function (k) { return by[k]; });
        // in a lane: a key with two jobs first, then your own, then the rest as the desktop lists them
        const rank = function (c) { return c.clash ? 0 : c.own ? 1 : 2; };
        out.forEach(function (l) {
            l.keys = l.keys.map(function (c, n) { return { c: c, n: n }; }).sort(function (x, y) { return rank(x.c) - rank(y.c) || x.n - y.n; }).map(function (e) { return e.c; });
        });
        out.sort(function (x, y) { return y.keys.length - x.keys.length; });
        return out;
    }
    function capText(key) {
        var k = String(key).replace(/^XF86/, "");
        return k.length === 1 ? k.toUpperCase() : k;
    }
    // a cap is as wide as its name needs (a letter, or "AudioRaiseVolume")
    function capWidth(key) { var n = page.capText(key).length; return n <= 2 ? 46 : Math.min(168, 20 + 7 * n); }
    function capsThatFit(keys, room) {
        var used = 0, n = 0;
        while (n < keys.length && used + page.capWidth(keys[n].key) + 4 <= room) { used += page.capWidth(keys[n].key) + 4; n++; }
        return Math.max(1, n);
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Keyboard shortcuts")
            tone: page.unread ? "bad" : page.conflicts.length > 0 ? "warn" : page.probed ? "ok" : "dim"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    // what is wrong comes first: the list cannot be read, then a key with two jobs
                    title: !page.probed ? qsTr("Reading your shortcuts") : page.unread ? qsTr("Shortcuts cannot be read")
                         : page.conflicts.length === 1 ? qsTr("1 key has two jobs") : page.conflicts.length > 1 ? qsTr("%1 keys have two jobs").arg(page.conflicts.length)
                         : qsTr("%1 shortcuts").arg(page.binds.length)
                    sub: page.unread ? page.loadError
                       : page.conflicts.length > 0 ? String(page.conflicts[0].chord) + " \u00b7 " + (page.conflicts[0].rows || []).join(" / ") + " \u00b7 " + qsTr("Change one of them below")
                       : qsTr("Every key this desktop listens to, and your own")
                }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: page.probed && !page.unread ? String(page.binds.length) : ""; caption: qsTr("In use") }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: !page.probed || page.unread ? "" : page.ownUnread !== "" ? "—" : String(page.userBinds.length); caption: page.ownUnread !== "" ? qsTr("Yours · not readable") : qsTr("Yours") }
            }
            // the lanes
            ColumnLayout {
                visible: page.lanes.length > 0
                Layout.fillWidth: true
                spacing: Theme.s4
                Repeater {
                    model: page.lanes.slice(0, stage.wide ? 4 : 3)
                    delegate: Item {
                        id: lane
                        required property var modelData
                        readonly property int head: stage.wide ? 148 : 112
                        readonly property int fits: page.capsThatFit(lane.modelData.keys, lane.width - lane.head - 44)
                        readonly property var shown: lane.modelData.keys.slice(0, lane.fits)
                        Layout.fillWidth: true
                        implicitHeight: 30
                        Accessible.role: Accessible.StaticText
                        Accessible.name: (lane.modelData.held !== "" ? lane.modelData.held : qsTr("No key held")) + ": " + qsTr("%1 shortcuts").arg(lane.modelData.keys.length)
                        SetHero.Tag { anchors.verticalCenter: parent.verticalCenter; width: lane.head - Theme.s4; text: lane.modelData.held !== "" ? lane.modelData.held : qsTr("No key held"); on: true }
                        Row {
                            x: lane.head
                            spacing: 4
                            Repeater {
                                model: lane.shown
                                Rectangle {
                                    id: capBox
                                    required property var modelData
                                    width: page.capWidth(capBox.modelData.key); height: 30
                                    radius: Theme.r1
                                    color: Theme.mbA(capBox.modelData.own ? 0.09 : 0.04)
                                    border.width: 1
                                    border.color: capBox.modelData.clash ? Theme.swaWarnMi : capBox.modelData.own ? Theme.soften(Theme.swaOkMi, 0.85) : Theme.soften(Theme.swaPlumLit, 0.30)
                                    Rectangle { x: parent.radius; y: 1; width: parent.width - 2 * parent.radius; height: 1; color: Theme.soften(Theme.swaW, 0.16) }
                                    Text {
                                        anchors.centerIn: parent
                                        width: parent.width - 6
                                        horizontalAlignment: Text.AlignHCenter
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: page.capText(capBox.modelData.key)
                                        color: capBox.modelData.clash ? Theme.swaWarnMi : capBox.modelData.own ? Theme.swText : Theme.swLabel
                                        font.family: Theme.fUi
                                        font.pixelSize: text.length > 2 ? Theme.tMicro : Theme.tLabel
                                        font.weight: Theme.wStrong
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                            SetHero.Tag {
                                visible: lane.modelData.keys.length > lane.shown.length
                                anchors.verticalCenter: parent.verticalCenter
                                text: "+" + (lane.modelData.keys.length - lane.shown.length)
                            }
                        }
                    }
                }
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Yours"); value: !page.probed ? "" : page.unread ? qsTr("not known") : page.ownUnread !== "" ? qsTr("not known") : page.userBinds.length === 0 ? qsTr("add one below") : page.userBinds.length + " \u00b7 " + qsTr("made by you"); tone: page.ownUnread !== "" ? "warn" : page.userBinds.length > 0 ? "ok" : ""; go: function () { page.reveal(yoursCard); } }
                    SetHero.Pill { label: qsTr("Clashes"); value: !page.probed ? "" : page.unread ? qsTr("not known") : page.conflicts.length === 0 ? qsTr("every key has one job") : page.conflicts.length + " \u00b7 " + qsTr("two jobs, one key"); tone: page.conflicts.length > 0 ? "warn" : "";
                                   go: function () { page.reveal(page.conflicts.length > 0 ? clashCard : findCard); } }
                    SetHero.Pill { visible: page.lanes.length > (stage.wide ? 4 : 3); value: qsTr("and %1 more").arg(page.lanes.length - (stage.wide ? 4 : 3)); go: function () { page.reveal(findCard); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the keyboard itself, in its own colour
                    SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "input-keyboard"; name: qsTr("Keyboard"); visible: stage.wide }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Find a key"); icon: "search"; onClicked: page.reveal(findCard) }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Bindings")
        icon: "kb"
        // a count is not a health: the chip is neutral, amber only for clashes (it was a green "0 bound")
        status: !page.probed ? qsTr("Reading")
                : (page.loadError !== "" && page.binds.length === 0 ? qsTr("Not readable") : qsTr("%1 bound").arg(page.binds.length))
        level: page.conflicts.length > 0 ? 1 : -1
        live: page.conflicts.length > 0 ? qsTr("%1 conflicts").arg(page.conflicts.length) : ""
        readouts: [
            { label: qsTr("Bound"), value: page.probed && !page.unread ? String(page.binds.length) : "—" },
            { label: qsTr("Conflicts"), value: page.probed && !page.unread ? String(page.conflicts.length) : "—", level: page.conflicts.length > 0 ? 1 : 0 },
            { label: qsTr("Custom"), value: page.probed && page.listRead && page.ownUnread === "" ? String(page.userBinds.length) : "—" }
        ]
    }

    // ══ STATUS ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Where your shortcuts live")
        tone: page.tone
        note: qsTr("Your shortcuts are kept in their own file, separate from the main settings. ")
              + qsTr("Every change is applied right away, and your shortcuts come back after Hyprland reloads.")

        // ONE status row: what Hyprland is and where the settings are; or, when the read failed, that
        // (and why) in the same row
        SetRow {
            icon: page.probed && !page.info.version ? "warn" : "kb"
            title: !page.probed ? qsTr("Checking Hyprland…")
                   : page.info.version ? qsTr("Hyprland %1").arg(page.info.version)
                   : qsTr("Could not read the shortcuts")
            // never "Settings file ()": the file is named only when Hyprland named it
            sub: !page.probed ? ""
                 : !page.info.version ? (page.loadError !== "" ? page.loadError : qsTr("Hyprland did not answer"))
                 : page.info.config ? qsTr("Settings file %1").arg(page.info.config) : ""
            valueText: page.probed && page.info.version ? qsTr("%1 shortcuts").arg(page.binds.length) : ""
        }
        SetRow {
            visible: page.probed && page.info.userFile !== undefined
            icon: page.info.linked ? "check" : "warn"
            title: page.info.linked ? qsTr("Loaded at sign-in") : qsTr("Not included in your Hyprland settings yet")
            sub: page.info.linked
                 ? qsTr("%1 is included in your Hyprland settings").arg(page.info.userFile)
                 : qsTr("They work now and after reloads. To load them with Hyprland itself, add this line to %1: %2")
                   .arg(page.info.config || "").arg(page.info.includeLine || "")
            SetButton {
                visible: !page.info.linked
                text: qsTr("Copy line")
                icon: "clip"
                tone: page.tone
                onClicked: {
                    copyProc.command = ["wl-copy", "--", String(page.info.includeLine || "")];
                    copyProc.running = true;
                }
            }
        }
        SetRow {
            // a reader error while Hyprland itself answered (otherwise the row above says it)
            visible: page.loadError !== "" && !!page.info.version
            icon: "warn"
            title: qsTr("Could not read the shortcuts")
            sub: page.loadError
        }
    }

    // ══ YOUR SHORTCUTS + EDITOR ════════════════════════════════════════
    SetCard {
        id: yoursCard
        heading: qsTr("Your shortcuts")
        tone: page.tone
        note: page.saveBad ? "" : page.saveNote

        SetRow {
            visible: page.listRead && page.userBinds.length === 0 && !page.editing && page.ownUnread === ""
            icon: "plus"
            title: qsTr("None yet")
            sub: qsTr("Add one by picking the keys and what they do")
        }
        SetRow {
            visible: page.ownUnread !== "" && !page.editing
            icon: "warn"
            title: qsTr("Your shortcuts could not be read")
            sub: qsTr("%1 · the ones you made may still work; saving is held so they are not written over").arg(page.ownUnread)
            chip: qsTr("Not read")
            chipTone: "warn"
        }

        Repeater {
            model: page.userBinds
            delegate: SetRow {
                id: uRow
                required property var modelData
                readonly property var u: modelData
                icon: "kb"
                title: u.label !== "" ? u.label : u.actionText
                // ONE trailing control, the switch; the keys lead the caption and a tap on the row edits
                // it (the row carried the keys, an Edit button and the switch, three things on the right)
                sub: {
                    var bits = [u.chord, u.actionText];
                    if (u.enabled === false) bits.push(qsTr("switched off"));
                    else if (!u.live) bits.push(qsTr("not active in this session"));
                    return bits.filter(function (b) { return String(b || "") !== ""; }).join(" · ");
                }
                navigates: !saveProc.running
                chevron: false
                onActivated: page.startEdit(uRow.u)
                menuRows: [ { label: qsTr("Edit"), action: function () { page.startEdit(uRow.u); } } ]

                SetSwitch {
                    checked: uRow.u.enabled !== false
                    tone: page.tone
                    // busy for the moment a save runs (the pip says so), not greyed
                    pending: saveProc.running
                    enabled: !saveProc.running && page.listFresh
                    onToggled: function (v) { page.setEnabled(uRow.u.id, v); }
                }
            }
        }

        // why the last save did not go through: help text (the card's note) is shown to nobody who switched it off
        SetRow {
            visible: page.saveBad
            icon: "warn"
            title: page.saveNote
            sub: page.saveWhy
        }

        // nothing is added to a list that could not be read, nor promised a free key nobody could check
        SetRow {
            visible: !page.editing && page.listRead && !page.unread && page.ownUnread === ""
            icon: "plus"
            title: qsTr("Add a shortcut")
            sub: qsTr("Run an app or command, switch workspace, or act on a window")
            SetButton {
                visible: page.probed
                text: qsTr("Add")
                tone: page.tone
                busy: saveProc.running
                onClicked: page.startAdd()
            }
        }

        // the editor, inline
        Item {
            visible: page.editing
            Layout.fillWidth: true
            implicitHeight: ed.implicitHeight + 2 * Theme.s6

            Rectangle {
                anchors.fill: parent
                anchors.margins: Theme.s4
                radius: Theme.r1
                color: Theme.mxBleed ? Theme.mbK1 : Theme.soften(Qt.color(Theme.litLook[3]), Theme.aWash)
                border.width: Theme.mxBleed ? 0 : Theme.hair
                border.color: Theme.soften(Theme.iceInk, Theme.aRule)  // 6c: 0.45 IS the rule rung - zero visual change
            }

            GridLayout {
                id: ed
                x: Theme.s6
                y: Theme.s6
                width: parent.width - 2 * Theme.s6
                columns: 2
                columnSpacing: Theme.s6
                rowSpacing: Theme.s4

                Text {
                    renderType: Theme.textCrisp
                    Layout.columnSpan: 2
                    text: page.edId === "" ? qsTr("New shortcut") : qsTr("Change shortcut")
                    color: Theme.swText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    font.weight: Font.DemiBold
                }

                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Keys")
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4

                    Repeater {
                        model: page.modOrder
                        delegate: SetButton {
                            id: chip
                            required property string modelData
                            readonly property bool on: page.edMods.indexOf(modelData) >= 0
                            small: true
                            primary: chip.on
                            ghost: !chip.on
                            text: modelData.charAt(0) + modelData.slice(1).toLowerCase()
                            onClicked: page.toggleMod(modelData)
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: "+"
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                    }
                    SetField {
                        Layout.preferredWidth: 110
                        Layout.fillWidth: false
                        placeholder: qsTr("A key, for example T")
                        text: page.edKey
                        invalid: page.edKey !== "" && !/^(code:\d{1,3}|[A-Za-z0-9_]{1,32})$/.test(page.edKey)
                        onEdited: function (t) { page.edKey = t.trim(); }
                    }
                    // press-the-keys capture
                    SetButton {
                        id: cap
                        small: true
                        text: page.capturing ? qsTr("Press the keys…") : qsTr("Record")
                        primary: page.capturing
                        // "Press the keys…" is a state (recording): the selected paint of SetButton
                        // (`primary` paints nothing since polish r2-2)
                        checked: page.capturing
                        focus: page.capturing
                        onClicked: { page.capturing = true; cap.forceActiveFocus(); }
                        onActiveFocusChanged: if (!activeFocus) page.capturing = false
                        Keys.onPressed: function (ev) {
                            if (!page.capturing)
                                return;
                            ev.accepted = true;
                            var name = page.keyName(ev);
                            if (name === "")
                                return;   // a bare modifier: wait for the key
                            var mods = [];
                            if (ev.modifiers & Qt.MetaModifier) mods.push("SUPER");
                            if (ev.modifiers & Qt.ControlModifier) mods.push("CTRL");
                            if (ev.modifiers & Qt.AltModifier) mods.push("ALT");
                            if (ev.modifiers & Qt.ShiftModifier) mods.push("SHIFT");
                            page.edMods = mods;
                            page.edKey = name;
                            page.capturing = false;
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Does")
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }
                SetChoice {
                    segmentLimit: 0
                    options: [
                        { value: "exec", label: qsTr("Run a command or app") },
                        { value: "workspace", label: qsTr("Go to workspace") },
                        { value: "movetoworkspace", label: qsTr("Move window to workspace") },
                        { value: "killactive", label: qsTr("Close window") },
                        { value: "togglefloating", label: qsTr("Float or tile window") },
                        { value: "fullscreen", label: qsTr("Fullscreen") }
                    ]
                    value: page.edAction
                    tone: page.tone
                    onChosen: function (v) { page.edAction = v; }
                }

                Text {
                    renderType: Theme.textCrisp
                    visible: page.edAction === "exec" || page.edAction === "workspace"
                             || page.edAction === "movetoworkspace"
                    text: page.edAction === "exec" ? qsTr("Command") : qsTr("Workspace")
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }
                SetField {
                    visible: page.edAction === "exec" || page.edAction === "workspace"
                             || page.edAction === "movetoworkspace"
                    placeholder: page.edAction === "exec" ? qsTr("For example firefox")
                                                          : qsTr("For example 3")
                    text: page.edArg
                    onEdited: function (t) { page.edArg = t; }
                }

                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Name")
                    color: Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }
                SetField {
                    placeholder: qsTr("Optional · shown in this list, for example Open Firefox")
                    text: page.edLabel
                    maximumLength: 60
                    onEdited: function (t) { page.edLabel = t; }
                }

                Text {
                    renderType: Theme.textCrisp
                    Layout.columnSpan: 2
                    Layout.fillWidth: true
                    visible: page.edConflict !== "" || page.edProblem !== ""
                    text: page.edConflict !== "" ? qsTr("Conflict: ") + page.edConflict : page.edProblem
                    color: Theme.mxBleed ? (page.edConflict !== "" ? Theme.mbW : Theme.mbT3) : page.edConflict !== "" ? Theme.warnMi : Theme.textLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    wrapMode: Text.WordWrap
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.columnSpan: 2
                    visible: page.edConflict === "" && page.edProblem === ""
                    text: qsTr("%1  →  %2").arg(page.chordText(page.edMods, page.edKey))
                                            .arg(page.actionText(page.edAction, page.edArg.trim()))
                    color: Theme.mxBleed ? Theme.mbW : Theme.iceInk
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                }

                RowLayout {
                    Layout.columnSpan: 2
                    spacing: Theme.s4
                    SetButton {
                        text: qsTr("Save")
                        primary: true
                        tone: page.tone
                        enabled: page.edProblem === "" && page.edConflict === "" && !listProc.waiting
                        busy: saveProc.running
                        busyText: qsTr("Saving…")
                        onClicked: page.commitEdit()
                    }
                    SetButton {
                        text: qsTr("Cancel")
                        tone: page.tone
                        enabled: !saveProc.running
                        onClicked: { page.editing = false; page.capturing = false; }
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }

    // ══ FIND ═══════════════════════════════════════════════════════════
    SetCard {
        id: findCard
        heading: qsTr("Find a key")
        tone: page.tone
        SetRow {
            icon: "search"
            title: qsTr("Search")
            sub: page.query === "" ? qsTr("By key, by what it does, or by group")
                                   : qsTr("%1 of %2 shown").arg(page.shown.length).arg(page.binds.length)
            SetField {
                Layout.preferredWidth: 300
                implicitWidth: 300
                placeholder: qsTr("Search for Super, screenshot, workspace…")
                onEdited: function (t) { page.query = t; }
            }
        }
    }

    SetCard {
        id: clashCard
        visible: page.conflicts.length > 0
        heading: qsTr("Conflicts")
        tone: page.tone
        note: qsTr("Two shortcuts use the same keys. Both run, and this page shows the clash.")

        Repeater {
            model: page.conflicts
            delegate: SetRow {
                required property var modelData
                icon: "warn"
                title: modelData.chord
                sub: modelData.rows.join(" · ")
                valueText: qsTr("conflict")
            }
        }
    }

    // ══ EVERY BIND, GROUPED ════════════════════════════════════════════
    Repeater {
        model: page.groups
        delegate: SetCard {
            id: grp
            required property var modelData
            heading: page.groupTitle(modelData.name) + "  ·  " + modelData.rows.length
            tone: page.tone

            Repeater {
                model: grp.modelData.rows
                delegate: SetRow {
                    required property var modelData
                    title: modelData.description !== "" ? modelData.description : modelData.action
                    sub: {
                        var bits = [];
                        if (modelData.description !== "" && modelData.action !== modelData.description)
                            bits.push(modelData.action);
                        if (modelData.locked) bits.push(qsTr("works on the lock screen"));
                        if (modelData.repeat) bits.push(qsTr("repeats while held"));
                        if (modelData.release) bits.push(qsTr("on release"));
                        return bits.join(" · ");
                    }
                    valueText: modelData.chord
                }
            }
        }
    }

    SetCard {
        // only after a search (it said "Nothing matches that search" before anything was typed)
        visible: page.probed && !page.unread && page.query.trim() !== "" && page.shown.length === 0
        tone: page.tone
        SetRow {
            icon: "search"
            title: qsTr("No matches")
            sub: qsTr("Nothing matches “%1”").arg(page.query.trim())
        }
    }

    // the cross-link block, by its one name (it sat in an unlabelled section after an uneven gap)
    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        SetRow {
            icon: "kb"
            title: qsTr("Keyboard")
            sub: qsTr("Layout and repeat")
            navigates: true
            onActivated: Bus.openSettings("keyboard")
        }
    }
}
