pragma Singleton
// Nyxus Suxyn — SessionRestore: reopen your Nyxus windows after the shell crashed.
//
// Two halves. (1) While the shell runs it keeps ~/.local/state/nyxus/session.json up to date: the list
// of Nyxus app windows that are open (Bus.*Open), written a moment after any of them changes.
// (2) At start it asks recovery-io.py `session-check`: did nyxus-shell-supervisor leave a shell-exit.json
// that says the last shell ended badly (not 0 / SIGINT / SIGTERM, which are deliberate restarts)? If so
// a toast offers to reopen what was open. One decision per exit record, so a reload never repeats it.
// Nothing is saved until that check has answered, so the old list is never overwritten before it is read.
//
// Q-035 (rec-crash-restore): every app also says WHERE it is (Settings page, Files folder, the open note,
// photo, document, Help topic, Media page) through `note(id, where)`; that goes into session.json with the
// list, and a reopen goes back there (`reopenAt`, which each app answers the way its own `at` IPC does).
// Settings ▸ Recovery ▸ "After a problem": reopen at once (standard, like macOS), ask first, or do nothing.
// A shell that died again within a minute of starting is never reopened automatically: the person is
// asked instead, so an app that brings the shell down cannot do it in a loop.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: sr

    // id -> the Bus property that opens/closes it. Bar, flyout, launcher and lock are not windows.
    readonly property var apps: ({
        "notes": "notesOpen", "cards": "cardsOpen", "calculator": "calculatorOpen", "media": "mediaOpen",
        "files": "filesOpen", "store": "storeOpen", "reader": "readerOpen", "calendar": "calendarOpen",
        "viewer": "viewerOpen", "archive": "archiveOpen", "weather": "weatherOpen", "clockApp": "clockAppOpen",
        "help": "helpOpen", "hardware": "hardwareOpen", "sysmon": "sysmonOpen", "settings": "settingsOpen"
    })
    readonly property var names: ({
        "notes": qsTr("Notes"), "cards": qsTr("Cards"), "calculator": qsTr("Calculator"), "media": qsTr("Media"),
        "files": qsTr("Files"), "store": qsTr("Store"), "reader": qsTr("Reader"), "calendar": qsTr("Calendar"),
        "viewer": qsTr("Photos"), "archive": qsTr("Archive"), "weather": qsTr("Weather"), "clockApp": qsTr("Clock"),
        "help": qsTr("Help"), "hardware": qsTr("Hardware"), "sysmon": qsTr("System Monitor"), "settings": qsTr("Settings")
    })

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("recovery-io.py")).replace(/^file:\/\//, ""))

    property bool checked: false
    // Q-035: a crash report someone asked to see (nyxus-crash-view -> `qs ipc call recovery crash FILE`);
    // Settings ▸ Recovery takes it and shows the readable report
    property string pendingCrash: ""
    // id -> where that window is (a page key, a folder, a file); written by the apps through note()
    property var where: ({})
    signal reopenAt(string app, string where)
    // "auto" | "ask" | "off"  (Settings ▸ Recovery ▸ After a problem; new key, default auto)
    readonly property string mode: SettingsStore.stringValue("crash_reopen", "auto")

    function note(id, w) {
        var s = String(w === undefined || w === null ? "" : w);
        if (s.length > 2048 || s.indexOf("\n") >= 0) s = "";
        if (sr.where[id] === s) return;
        var m = {};
        for (var k in sr.where) m[k] = sr.where[k];
        m[id] = s;
        sr.where = m;
    }
    property string lastOpenSig: ""
    property string status: ""          // for the IPC probe: what the last check decided

    function openNow(): var {
        var o = [];
        for (var id in sr.apps)
            if (Bus[sr.apps[id]] === true)
                o.push(id);
        o.sort();
        return o;
    }

    function start() {
        if (sr.checked || checkProc.running) return;
        checkProc.running = true;
    }

    // Reopen the apps from the previous session, each where it was (also what the toast button calls).
    // Settings and Help go through their own Bus doors (Settings owns its window mapping); the others
    // are opened, then sent back to their place once their window exists (callLater).
    property var _pending: ({})
    function reopen(list, whereMap) {
        var w = whereMap || {};
        var later = {};
        for (var i = 0; i < list.length; ++i) {
            var id = list[i];
            var at = w[id] !== undefined ? String(w[id]) : "";
            if (id === "settings") { Bus.openSettings(at); continue; }
            if (id === "help") { if (at !== "") Bus.openHelpAt(at); else Bus.helpOpen = true; continue; }
            var prop = sr.apps[id];
            if (prop === undefined) continue;
            Bus[prop] = true;
            if (at !== "") later[id] = at;
        }
        sr._pending = later;
        Qt.callLater(sr._sendPending);
    }
    function _sendPending() {
        var p = sr._pending;
        sr._pending = ({});
        for (var id in p) sr.reopenAt(id, p[id]);
    }

    function _names(list) {
        var nm = [];
        for (var i = 0; i < list.length; ++i)
            nm.push(sr.names[list[i]] !== undefined ? sr.names[list[i]] : list[i]);
        return nm.join(", ");
    }
    function offer(list, whereMap, quick) {
        var body = (quick ? qsTr("It stopped again soon after starting, so nothing was reopened on its own.") + " "
                          : "") + qsTr("Reopen your windows?") + " · " + sr._names(list);
        Bus.announceWith(qsTr("Nyxus restarted after a problem"), body, "Nyxus", "notification", [
            { text: qsTr("Reopen"), invoke: function () { sr.reopen(list, whereMap); } },
            { text: qsTr("Not now"), invoke: function () {} }
        ], true, true);
    }
    function reopenedNow(list) {
        Bus.announceWith(qsTr("Nyxus restarted after a problem"),
                         qsTr("Your windows are back where they were") + " · " + sr._names(list), "Nyxus", "notification", [
            { text: qsTr("Recovery settings"), invoke: function () { Bus.openSettings("recovery"); } }
        ], false, true);
    }

    Process {
        id: checkProc
        running: false
        command: ["python3", sr.io, "session-check"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.crash && v.apps && v.apps.length > 0) {
                    var wm = (v.where && typeof v.where === "object") ? v.where : {};
                    if (sr.mode === "off") {
                        sr.status = "off:" + v.apps.join(",");
                    } else if (sr.mode === "auto" && !v.quick) {
                        sr.status = "reopened:" + v.apps.join(",");
                        sr.reopen(v.apps, wm);
                        sr.reopenedNow(v.apps);
                    } else {
                        sr.status = (v.quick ? "offered-quick:" : "offered:") + v.apps.join(",");
                        sr.offer(v.apps, wm, !!v.quick);
                    }
                } else {
                    sr.status = "clean";
                }
                sr.checked = true;
                sr.saveNow();
            }
        }
        onExited: function (code) { if (code !== 0 && !sr.checked) { sr.status = "check-failed"; sr.checked = true; } }
    }

    function saveNow() {
        if (!sr.checked) return;
        var o = sr.openNow();
        var w = {};
        for (var i = 0; i < o.length; ++i)
            if (sr.where[o[i]] !== undefined && sr.where[o[i]] !== "") w[o[i]] = sr.where[o[i]];
        var sig = o.join(",") + "|" + JSON.stringify(w);
        if (sig === sr.lastOpenSig) return;
        sr.lastOpenSig = sig;
        saveProc.command = ["python3", sr.io, "session-save", JSON.stringify({ open: o, where: w })];
        saveProc.running = true;
    }
    Process { id: saveProc; running: false }

    // a window opening or closing is rare; look twice a second at 16 booleans, write only on change
    Timer {
        interval: 1500; repeat: true; running: sr.checked
        onTriggered: sr.saveNow()
    }
}
