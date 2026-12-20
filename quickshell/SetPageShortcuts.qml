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

    function reload() {
        if (!listProc.running)
            listProc.running = true;
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
    }

    Component.onCompleted: page.reload()

    Process {
        id: listProc
        running: false
        command: ["python3", page.io, "binds-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.probed = true;
                if (!v) { page.loadError = qsTr("No readable answer."); return; }
                page.loadError = v.ok ? "" : /^Expecting value/.test(String(v.error || "")) ? qsTr("The window manager did not answer") : String(v.error || "");
                page.binds = v.binds || [];
                page.userBinds = v.user || [];
                page.conflicts = v.conflicts || [];
                page.info = v;
            }
        }
        // A failed read is said ONCE, on the status row below. It was said three times: an amber line
        // floating above the first section (SetPage's failNotes, from here), "Could not read the
        // shortcuts", and "Hyprland is not responding".
        onExited: function (code) {
            if (code !== 0 && page.loadError === "")
                page.loadError = qsTr("The shortcut reader stopped with an error.");
            page.probed = true;
        }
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
        page.saveNote = "";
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
        page.saveNote = "";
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

    function saveList(list) {
        if (saveProc.running)
            return;
        page.saveNote = "";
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
                    page.saveBad = true;
                    page.saveNote = qsTr("No readable answer; nothing is assumed saved.");
                } else if (!v.ok) {
                    page.saveBad = true;
                    page.saveNote = (v.refused ? qsTr("Not saved: ") : qsTr("Save failed: ")) + String(v.error || "");
                } else {
                    page.saveBad = (v.live && v.live.errors && v.live.errors.length > 0);
                    page.saveNote = page.saveBad
                        ? qsTr("Saved, but it reported a problem: %1").arg(v.live.errors.join(" · "))
                        : qsTr("Saved and working now.");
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

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        heroTitle: !page.probed ? qsTr("Reading your shortcuts") : page.loadError !== "" && page.binds.length === 0 ? qsTr("Shortcuts cannot be read") : qsTr("%1 shortcuts").arg(page.binds.length)
        heroSub: page.conflicts.length > 0 ? (page.conflicts.length === 1 ? qsTr("One key is asked to do two things; it is listed below") : qsTr("%1 keys are asked to do two things; they are listed below").arg(page.conflicts.length)) : qsTr("Every key this desktop listens to, and your own")
        problem: page.loadError
        heroReads: !page.probed || (page.loadError !== "" && page.binds.length === 0) ? [] : [
            { label: qsTr("In use"), value: String(page.binds.length), note: qsTr("keys with a job") },
            { label: qsTr("Yours"), value: String(page.userBinds.length), note: page.userBinds.length === 0 ? qsTr("add one below") : qsTr("made by you") },
            { label: qsTr("Clashes"), value: String(page.conflicts.length), hot: page.conflicts.length > 0, note: page.conflicts.length === 0 ? qsTr("every key has one job") : qsTr("two jobs, one key") } ]
        label: qsTr("Bindings")
        icon: "kb"
        // a count is not a health: the chip is neutral, amber only for clashes (it was a green "0 bound")
        status: !page.probed ? qsTr("Reading")
                : (page.loadError !== "" && page.binds.length === 0 ? qsTr("Not readable") : qsTr("%1 bound").arg(page.binds.length))
        level: page.conflicts.length > 0 ? 1 : -1
        live: page.conflicts.length > 0 ? qsTr("%1 conflicts").arg(page.conflicts.length) : ""
        readouts: [
            { label: qsTr("Bound"), value: page.probed ? String(page.binds.length) : "—" },
            { label: qsTr("Conflicts"), value: page.probed ? String(page.conflicts.length) : "—", level: page.conflicts.length > 0 ? 1 : 0 },
            { label: qsTr("Custom"), value: page.probed ? String(page.userBinds.length) : "—" }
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
        heading: qsTr("Your shortcuts")
        tone: page.tone
        note: page.saveNote

        SetRow {
            visible: page.userBinds.length === 0 && !page.editing
            icon: "plus"
            title: qsTr("None yet")
            sub: qsTr("Add one by picking the keys and what they do")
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
                    enabled: !saveProc.running
                    onToggled: function (v) { page.setEnabled(uRow.u.id, v); }
                }
            }
        }

        SetRow {
            visible: !page.editing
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
                        enabled: page.edProblem === "" && page.edConflict === ""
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
        visible: page.probed && page.query.trim() !== "" && page.shown.length === 0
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
