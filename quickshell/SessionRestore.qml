pragma Singleton
// Nyxus Suxyn — SessionRestore: reopen your Nyxus windows after the shell crashed.
//
// Two halves. (1) While the shell runs it keeps ~/.local/state/nyxus/session.json up to date: the list
// of Nyxus app windows that are open (Bus.*Open), written a moment after any of them changes.
// (2) At start it asks recovery-io.py `session-check`: did nyxus-shell-supervisor leave a shell-exit.json
// that says the last shell ended badly (not 0 / SIGINT / SIGTERM, which are deliberate restarts)? If so
// a toast offers to reopen what was open. One decision per exit record, so a reload never repeats it.
// Nothing is saved until that check has answered, so the old list is never overwritten before it is read.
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

    // Reopen the apps from the previous session (also what the toast button calls).
    function reopen(list) {
        for (var i = 0; i < list.length; ++i) {
            var prop = sr.apps[list[i]];
            if (prop !== undefined) Bus[prop] = true;
        }
    }

    function offer(list) {
        var nm = [];
        for (var i = 0; i < list.length; ++i)
            nm.push(sr.names[list[i]] !== undefined ? sr.names[list[i]] : list[i]);
        var body = qsTr("Reopen your windows?") + " · " + nm.join(", ");
        Bus.announceWith(qsTr("Nyxus restarted after a problem"), body, "Nyxus", "notification", [
            { text: qsTr("Reopen"), invoke: function () { sr.reopen(list); } },
            { text: qsTr("Not now"), invoke: function () {} }
        ], true, true);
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
                    sr.status = "offered:" + v.apps.join(",");
                    sr.offer(v.apps);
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
        var sig = o.join(",");
        if (sig === sr.lastOpenSig) return;
        sr.lastOpenSig = sig;
        saveProc.command = ["python3", sr.io, "session-save", JSON.stringify({ open: o })];
        saveProc.running = true;
    }
    Process { id: saveProc; running: false }

    // a window opening or closing is rare; look twice a second at 16 booleans, write only on change
    Timer {
        interval: 1500; repeat: true; running: sr.checked
        onTriggered: sr.saveNow()
    }
}
