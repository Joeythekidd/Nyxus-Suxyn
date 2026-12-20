// Nyxus Suxyn — SetPickFile: "choose a file", the one way every page asks (T-0040, PRP-0053 #2).
//
// It opens Files in pick mode, the same glass dialog every other app gets for Open and Save, instead of the stock grey
// GTK chooser. nyxus_pick.py does the asking and the waiting (and falls back to zenity only when the shell cannot answer).
//
//     SetPickFile {
//         id: pick
//         title: qsTr("Choose an account picture")
//         filters: [{ name: qsTr("Images"), globs: ["*.png", "*.jpg"] }]      // upper and lower case both match
//         onPicked: function (paths) { page.setFace(paths[0]); }
//         onFailed: function (why) { page.note = why; }
//     }
//     … onClicked: pick.go()
//
// `running` is true from go() until the answer is in. Cancel is `cancelled()`, never an error. One question at a time:
// go() while it is running does nothing. If the page goes away the dialog it opened goes with it.
import Quickshell
import Quickshell.Io
import QtQuick

Scope {
    id: pf

    property string title: ""
    property string accept: ""            // the button's word; "" = Open
    property var filters: []              // [{ name, globs: ["*.png", …] }]
    property bool multiple: false
    property string directory: ""         // where to start; "" = where Files was last
    readonly property bool running: proc.running

    signal picked(var paths)
    signal cancelled()
    signal failed(string why)

    function go() {
        if (proc.running) return;
        var spec = { kind: "open", title: pf.title, accept: pf.accept, multiple: pf.multiple, filters: pf.filters };
        if (pf.directory !== "") spec.dir = pf.directory;
        proc.command = ["python3", "-I", "-B", Quickshell.shellPath("nyxus_pick.py"), JSON.stringify(spec)];
        proc.running = true;
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                var r = null;
                try { r = JSON.parse(String(this.text)); } catch (e) { }
                if (r && r.ok && r.paths && r.paths.length > 0) pf.picked(r.paths);
                else if (r && r.why === "busy") pf.failed(qsTr("Another file dialog is already open. Finish that one first."));
                else if (r && (r.cancelled || r.why === "timeout")) pf.cancelled();
                else pf.failed(qsTr("The file picker did not open."));
            }
        }
    }
}
