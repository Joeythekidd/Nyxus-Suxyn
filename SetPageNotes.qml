pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Notes. Live keys the glass Notes window reads.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Notes")
    blurb: qsTr("How the notebook writes, and what it shows.")

    // read-only look at the notebook: how many notes, how many words, edits per day (14 d)
    property var noteRows: []
    readonly property var editsPerDay: {
        var b = [];
        for (var i = 0; i < 14; i++) b.push(0);
        var now = Math.floor(Date.now() / 1000);
        for (var k = 0; k < page.noteRows.length; k++) {
            var age = Math.floor((now - Number(page.noteRows[k].mtime || 0)) / 86400);
            if (age >= 0 && age < 14) b[13 - age] += 1;
        }
        return b;
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        noteList.running = true;
    }

    Component.onCompleted: noteList.running = true
    Process {
        id: noteList
        running: false
        command: ["python3", Quickshell.shellPath("notes-io.py"), "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var r = JSON.parse(String(this.text)); page.noteRows = Array.isArray(r) ? r : []; page.clearFail(qsTr("Could not read your notes.")); }
                catch (e) { page.noteRows = []; page.fail(qsTr("Could not read your notes.")); }
            }
        }
        onExited: function (code) { page.track(code, qsTr("Could not read your notes.")); }
    }

    SetInstGeneric {
        label: qsTr("Notebook")
        status: String(SettingsStore.value("app_notes_format", "Markdown"))
        level: 0
        live: qsTr("settings")
        readouts: [
            { label: qsTr("Notes"), value: String(page.noteRows.length) },
            { label: qsTr("Words"), value: String(page.noteRows.reduce(function (t, r) { return t + Number(r.words || 0); }, 0)) },
            { label: qsTr("Format"), value: String(SettingsStore.value("app_notes_format", "Markdown")) },
            { label: qsTr("Autosave"), value: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? qsTr("On close") : String(SettingsStore.value("app_notes_autosave_secs", 10)), unit: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? "" : "s" }
        ]
        spark: page.editsPerDay
    }

    SetCard {
        heading: qsTr("Editor")
        tone: page.tone
        SetRow {
            title: qsTr("Write in")
            sub: qsTr("The first line is still the title")
            SetChoice {
                key: "app_notes_format"
                defaultValue: "Markdown"
                options: ["Markdown", "Plain text"]
            }
        }
        SetRow {
            title: qsTr("Type size")
            sub: qsTr("Size of the writing in the Notes app")
            SetSlider {
                key: "app_notes_font_size"
                defaultValue: 13
                from: 9; to: 28; snap: 1
            }
        }
        SetRow {
            title: qsTr("Notebook sidebar")
            sub: qsTr("Shows your list of notes beside the page")
            SetSwitch { key: "app_notes_sidebar"; defaultValue: true }
        }
        SetRow {
            title: qsTr("Autosave after")
            sub: qsTr("How long to wait before saving, in seconds · 0 saves only on close")
            SetSlider {
                key: "app_notes_autosave_secs"
                defaultValue: 10
                from: 0; to: 120; snap: 5
            }
        }
    }

    SetResetRow {
        what: qsTr("Notes")
        keys: ["app_notes_format", "app_notes_font_size",
               "app_notes_sidebar", "app_notes_autosave_secs"]
    }
}
