pragma Singleton
// Nyxus Suxyn — the user's own Hyprland binds, kept ALIVE.   (to-do S2)
//
// Settings ▸ Keyboard shortcuts writes the user's binds to files of their
// own (~/.config/nyxus/user-binds.json → conf.d/nyxus-user-binds.conf for
// 0.56 and lua/nyxus/nyxus-user-binds.lua for 0.57) and never touches the
// main config. Until the main config includes that file, Hyprland does not
// read it — so this singleton asks settings-io.py `binds-apply` to put back
// any enabled user bind the running compositor lacks:
//
//   · once when the shell starts (shell.qml touches `start()`), and
//   · after every `configreloaded` event, because a reload rebuilds the bind
//     table from the config files and drops everything set at run time.
//
// `binds-apply` is idempotent: a bind the compositor already has (because the
// include IS linked, or because nothing changed) is left alone, so this is
// safe on both versions whether or not the file is linked. With no user binds
// it reads one JSON file and exits; nothing else runs and nothing polls.
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

Singleton {
    id: ub

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    property int bound: 0
    property string lastError: ""
    property bool _again: false

    function start() { ub.apply(); }

    function apply() {
        if (applyProc.running) {
            ub._again = true;
            return;
        }
        applyProc.running = true;
    }

    Process {
        id: applyProc
        running: false
        command: ["python3", ub.io, "binds-apply"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                ub.bound = v ? (v.bound || 0) : 0;
                ub.lastError = v && v.errors && v.errors.length ? String(v.errors[0]) : "";
            }
        }
        onRunningChanged: {
            if (!applyProc.running && ub._again) {
                ub._again = false;
                applyProc.running = true;
            }
        }
    }

    // A reload arrives as a burst of events; one apply after it settles.
    Timer {
        id: settle
        interval: 600
        onTriggered: ub.apply()
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded")
                settle.restart();
        }
    }
}
