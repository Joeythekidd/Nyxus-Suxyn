pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & security ▸ Search.   (set-coverage-1205)
//
// What Start search looks through, the way Windows 11 (Privacy & security ▸ Searching) and macOS (Spotlight)
// let you decide it: search your files or not, hidden files or not, folders to leave out, the index's state
// with a Rebuild button, and the typed-command history Start keeps.
//
// Backend: `startfind.py` (the index behind Start's FILES / FOLDERS groups) reads three keys from
// settings.json on every call, so a change here holds from the next keystroke in Start:
//   search_files   (bool, default true)   off: Start answers no file or folder, and nothing is indexed
//   search_hidden  (bool, default true)   a search that starts with "." also looks at hidden entries
//   search_exclude (list, default [])     folders left out of the index and of every answer
// `startfind.py stat` is the status row; `startfind.py build` the Rebuild button. The run history is the
// file Start's "> command" mode writes (~/.local/state/nyxus/run-history); Clear moves it aside as a dated
// copy beside it (nothing is erased), so Start shows no history from then on.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Search")
    blurb: qsTr("What Start search looks through, folders it leaves out, and the history it keeps.")

    readonly property bool filesOn: SettingsStore.boolValue("search_files", true)
    readonly property bool hiddenOn: SettingsStore.boolValue("search_hidden", true)
    readonly property var excludes: {
        var v = SettingsStore.value("search_exclude", []);
        return Array.isArray(v) ? v : [];
    }
    readonly property string home: Quickshell.env("HOME")
    readonly property string runHistFile: page.home + "/.local/state/nyxus/run-history"

    // ── the index, as startfind.py reports it ──
    property var st: null
    property bool stFailed: false
    property bool rebuilding: false
    property string addText: ""
    property string addError: ""
    property int histCount: -1
    property string histNote: ""

    function tilde(p) {
        p = String(p);
        return page.home !== "" && p.indexOf(page.home) === 0 ? "~" + p.substring(page.home.length) : p;
    }
    function ageText(a) {
        if (a === null || a === undefined) return qsTr("not built yet");
        if (a < 90) return qsTr("updated just now");
        if (a < 5400) return qsTr("updated %1 min ago").arg(Math.round(a / 60));
        if (a < 129600) return qsTr("updated %1 h ago").arg(Math.round(a / 3600));
        return qsTr("updated %1 days ago").arg(Math.round(a / 86400));
    }

    Process {
        id: statProc
        running: false
        command: ["python3", Quickshell.shellPath("startfind.py"), "stat"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.st = JSON.parse(String(this.text)); page.stFailed = false; }
                catch (e) { page.stFailed = true; }
            }
        }
        onExited: function (code) { if (code !== 0) page.stFailed = true; }
    }
    Process {
        id: buildProc
        running: false
        command: ["nice", "-n", "19", "python3", Quickshell.shellPath("startfind.py"), "build"]
        onExited: {
            if (page.buildAgain) {          // a change landed while it ran: build once more with it
                page.buildAgain = false;
                buildProc.running = true;
                return;
            }
            page.rebuilding = false;
            statProc.running = true;
        }
    }
    property bool buildAgain: false
    function rebuild() {
        page.rebuilding = true;
        if (buildProc.running) { page.buildAgain = true; return; }
        buildProc.running = true;
    }
    // The index is rebuilt once the store has WRITTEN a search key (startfind.py reads settings.json itself, and
    // the store writes 260 ms after a change: a build started at once read the old list). Covers the switches,
    // Add, Remove and Reset alike.
    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            for (var i = 0; i < keys.length; ++i) {
                var k = String(keys[i]);
                if (k === "search_files" || k === "search_hidden" || k === "search_exclude") {
                    page.rebuild();
                    return;
                }
            }
        }
    }

    // ── left-out folders: ~ is expanded; the folder must exist and be inside the home folder ──
    Process {
        id: dirCheck
        property string want: ""
        running: false
        command: ["test", "-d", dirCheck.want]
        onExited: function (code) {
            if (code !== 0) { page.addError = qsTr("There is no folder at %1").arg(page.tilde(dirCheck.want)); return; }
            var next = page.excludes.slice();
            next.push(dirCheck.want);
            SettingsStore.setValue("search_exclude", next);
            page.addText = "";
            page.addError = "";
        }
    }
    function addFolder() {
        var t = String(page.addText).trim().replace(/\/+$/, "");
        if (t === "") { page.addError = qsTr("Type a folder, for example ~/Private"); return; }
        var segs = t.split("/");
        if (segs.indexOf("..") >= 0 || segs.indexOf(".") >= 0) { page.addError = qsTr("Type the folder without . or .. in it"); return; }
        if (t === "~") t = page.home;
        else if (t.indexOf("~/") === 0) t = page.home + t.substring(1);
        else if (t.charAt(0) !== "/") t = page.home + "/" + t;
        if (t !== page.home && t.indexOf(page.home + "/") !== 0) { page.addError = qsTr("Only folders inside your home folder are searched"); return; }
        if (t === page.home) { page.addError = qsTr("To leave out everything, turn off Search my files"); return; }
        if (page.excludes.indexOf(t) >= 0) { page.addError = qsTr("%1 is already left out").arg(page.tilde(t)); return; }
        page.addError = "";
        dirCheck.want = t;
        dirCheck.running = true;
    }
    function removeFolder(p) {
        var next = page.excludes.filter(function (x) { return x !== p; });
        SettingsStore.setValue("search_exclude", next);
    }

    // ── run history ──
    Process {
        id: histCountProc
        running: false
        command: ["sh", "-c", "[ -f \"$1\" ] || { echo 0; exit 0; }; grep -c . \"$1\" || true", "h", page.runHistFile]
        stdout: StdioCollector { onStreamFinished: page.histCount = parseInt(String(this.text).trim()) || 0 }
    }
    Process {
        id: histClear
        running: false
        // moved aside, never erased: run-history.cleared-<stamp> beside it
        command: ["sh", "-c", "[ -f \"$1\" ] || exit 0; mv -n -- \"$1\" \"$1.cleared-$(date +%Y%m%d-%H%M%S)\"", "h", page.runHistFile]
        onExited: function (code) {
            page.histNote = code === 0 ? qsTr("Cleared · the old list is kept beside it, dated") : qsTr("Could not clear the history");
            histCountProc.running = true;
        }
    }

    function refresh() { statProc.running = true; histCountProc.running = true; }
    onReshown: page.refresh()
    Component.onCompleted: page.refresh()
    // a change made anywhere (here, Reset, a hand edit) shows in the status row at once
    Connections {
        target: SettingsStore
        function onCommitted(keys) {
            for (var i = 0; i < keys.length; ++i)
                if (String(keys[i]).indexOf("search_") === 0) { statProc.running = true; return; }
        }
    }

    // ══ OVERVIEW ════════════════════════════════════════════════════════
    SetInstGeneric {
        label: qsTr("Search")
        icon: "search"
        status: !page.filesOn ? qsTr("Files off") : (page.rebuilding ? qsTr("Rebuilding") : qsTr("Files on"))
        level: page.filesOn ? 0 : -1
        readouts: [
            { label: qsTr("Indexed"), value: page.st ? String(page.st.count) : "—" },
            { label: qsTr("Left out"), value: String(page.excludes.length) },
            { label: qsTr("Hidden"), value: page.hiddenOn ? qsTr("On") : qsTr("Off") },
            { label: qsTr("History"), value: page.histCount < 0 ? "—" : String(page.histCount) }
        ]
    }

    // ══ WHAT START LOOKS THROUGH ════════════════════════════════════════
    SetCard {
        heading: qsTr("Searching your files")
        tone: page.tone
        note: qsTr("Apps and Settings are always found. These choices are about your own files and folders.")

        SetRow {
            icon: "search"
            title: qsTr("Search my files")
            sub: page.filesOn ? qsTr("Start lists matching files and folders from your home folder")
                              : qsTr("Off · Start finds apps and settings only, and nothing is indexed")
            SetSwitch { key: "search_files"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            visible: page.filesOn
            icon: "eye"
            title: qsTr("Include hidden files")
            sub: qsTr("A search that starts with a dot (.config) also looks at hidden files and folders")
            SetSwitch { key: "search_hidden"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            visible: page.filesOn
            icon: "refresh"
            title: qsTr("Index")
            sub: page.stFailed ? qsTr("The index could not be read")
                 : !page.st ? qsTr("Reading…")
                 : (page.rebuilding || page.st.building) ? qsTr("Rebuilding… %1 entries so far").arg(page.st.count)
                 : qsTr("%1 files and folders · %2").arg(page.st.count).arg(page.ageText(page.st.age))
            SetButton {
                text: qsTr("Rebuild")
                busy: page.rebuilding
                busyText: qsTr("Rebuilding…")
                tone: page.tone
                onClicked: page.rebuild()
            }
        }
    }

    // ══ LEFT OUT ════════════════════════════════════════════════════════
    SetCard {
        visible: page.filesOn
        heading: qsTr("Folders left out")
        tone: page.tone
        note: qsTr("Nothing inside these folders shows in Start search. The files themselves are not touched.")

        SetRow {
            visible: page.excludes.length === 0
            icon: "folder"
            title: qsTr("No folder is left out")
            sub: qsTr("Every folder in your home folder is searched, except hidden ones")
        }
        Repeater {
            model: page.excludes
            delegate: SetRow {
                id: exRow
                required property var modelData
                icon: "folder"
                title: page.tilde(exRow.modelData)
                sub: qsTr("Left out of Start search")
                menuRows: [ { label: qsTr("Search it again"), action: function () { page.removeFolder(exRow.modelData); } } ]
                SetButton {
                    text: qsTr("Remove")
                    tone: page.tone
                    onClicked: page.removeFolder(exRow.modelData)
                }
            }
        }
        SetRow {
            icon: "plus"
            title: qsTr("Leave out a folder")
            sub: page.addError !== "" ? page.addError : qsTr("A folder in your home folder, for example ~/Private")
            Row {
                spacing: Theme.s4
                SetField {
                    implicitWidth: 220
                    placeholder: qsTr("~/Folder")
                    text: page.addText
                    invalid: page.addError !== ""
                    onTextChanged: { page.addText = text; if (page.addError !== "") page.addError = ""; }
                    onAccepted: page.addFolder()
                }
                SetButton {
                    text: qsTr("Add")
                    tone: page.tone
                    enabled: String(page.addText).trim() !== ""
                    onClicked: page.addFolder()
                }
            }
        }
    }

    // ══ HISTORY ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("History")
        tone: page.tone
        SetRow {
            icon: "history"
            title: qsTr("Command history")
            sub: page.histNote !== "" ? page.histNote
                 : page.histCount < 0 ? qsTr("Reading…")
                 : page.histCount === 0 ? qsTr("Start keeps no commands yet · type > and a command in Start to run one")
                 : page.histCount === 1 ? qsTr("1 command Start remembers for its > box")
                 : qsTr("%1 commands Start remembers for its > box").arg(page.histCount)
            SetButton {
                visible: page.histCount > 0
                text: qsTr("Clear")
                danger: true
                confirmText: qsTr("Clear the history")
                tone: page.tone
                onClicked: histClear.running = true
            }
        }
    }

    SetResetRow {
        what: qsTr("Search")
        keys: ["search_files", "search_hidden", "search_exclude"]
    }
}
