pragma Singleton
// Run — start a command and hear how it ended (clean-build P3a, 2026-12-02).
//
// Quickshell.execDetached is fire-and-forget: a missing tool or a failing command is invisible, and the
// caller often announced "Copied" / "Done" before knowing. Use this instead wherever the screen says what
// happened:
//     Run.copy(text, function () { say("Copied"); }, function (why) { say("Couldn't copy — " + why); });
//     Run.cmd(["nmcli","radio","all","off"], onOk, function (why) { ... });
// onFail gets a short plain reason (the tool's own last stderr line, or "<tool> is not installed").
// A binary that cannot start never reports an exit in Quickshell, so the command is started through a
// tiny `command -v` guard that turns that into exit 127 with a message.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: run

    Component {
        id: jobC
        Process {
            id: job
            property var onOk: null
            property var onFail: null
            property string tool: ""
            stderr: StdioCollector { id: errc }
            onExited: function (code) {
                var done = code === 0 ? job.onOk : job.onFail;
                var why = "";
                if (code !== 0) {
                    var lines = String(errc.text || "").trim().split("\n");
                    why = lines[lines.length - 1] || (job.tool + " did not finish (exit " + code + ")");
                }
                job.onOk = null; job.onFail = null;
                try { if (done) (code === 0 ? done() : done(why)); } catch (e) { console.warn("[Run] callback: " + e); }
                job.destroy(2000);
            }
        }
    }

    // Run `argv`; onOk() when it exits 0, onFail(reason) otherwise (both optional).
    function cmd(argv, onOk, onFail) {
        var a = ["sh", "-c", 'command -v "$1" >/dev/null 2>&1 || { echo "$1 is not installed" >&2; exit 127; }; exec "$@"', "sh"].concat(argv);
        jobC.createObject(run, { command: a, onOk: onOk || null, onFail: onFail || null, tool: String(argv[0]), running: true });
    }

    // Put text on the clipboard (wl-copy). Same callbacks as cmd().
    function copy(text, onOk, onFail) { run.cmd(["wl-copy", "-n", "--", String(text)], onOk, onFail); }
}
