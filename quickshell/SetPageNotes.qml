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
    // batch 5: whether the notebook could be read is said on the summary row (it was a floating amber
    // line above the first section, outside every row)
    property bool notesProbed: false
    property bool notesFailed: false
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
                try { var r = JSON.parse(String(this.text)); page.noteRows = Array.isArray(r) ? r : []; page.notesFailed = false; }
                catch (e) { page.noteRows = []; page.notesFailed = true; }
            }
        }
        onExited: function (code) { page.notesProbed = true; if (code !== 0) page.notesFailed = true; }
    }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "note"
        heroTitle: !page.notesProbed ? qsTr("Reading your notes") : page.notesFailed ? qsTr("Notes cannot be read") : page.noteRows.length === 0 ? qsTr("No notes yet") : page.noteRows.length === 1 ? qsTr("1 note") : qsTr("%1 notes").arg(page.noteRows.length)
        heroSub: page.notesFailed ? qsTr("These settings still apply") : qsTr("Kept as plain files on this computer")
        heroReads: !page.notesProbed || page.notesFailed ? [] : [
            { label: qsTr("Words"), value: Number(page.noteRows.reduce(function (t, r) { return t + Number(r.words || 0); }, 0)).toLocaleString(Qt.locale(), "f", 0), note: qsTr("written so far"), spark: page.editsPerDay },
            { label: qsTr("Format"), value: String(SettingsStore.value("app_notes_format", "Markdown")), note: qsTr("for a new note") },
            { label: qsTr("Saves"), value: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? qsTr("On close") : String(SettingsStore.value("app_notes_autosave_secs", 10)), unit: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? "" : "s", note: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? qsTr("when you close it") : qsTr("after you stop typing") } ]
        heroActions: Component { Flow { spacing: 8; SetButton { text: qsTr("Open Notes"); icon: "note"; primary: true; onClicked: Bus.openNotes() } } }
        label: qsTr("Notebook")
        icon: "note"
        // a count, in a neutral chip (batch 5: the format "Markdown" sat in the green OK chip)
        status: !page.notesProbed ? qsTr("Reading")
                : page.notesFailed ? qsTr("Notes unreadable")
                : (page.noteRows.length === 1 ? qsTr("1 note") : qsTr("%1 notes").arg(page.noteRows.length))
        level: page.notesProbed && page.notesFailed ? 1 : -1
        live: qsTr("settings")
        subtitle: page.notesProbed && page.notesFailed
                  ? qsTr("Your notes could not be read · these settings still apply")
                  : ""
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
            icon: "doc"
            title: qsTr("Write in")
            sub: qsTr("The first line is still the title")
            SetChoice {
                key: "app_notes_format"
                defaultValue: "Markdown"
                options: ["Markdown", "Plain text"]
            }
        }
        SetRow {
            icon: "type"
            title: qsTr("Type size")
            sub: qsTr("Size of the writing in the Notes app")
            SetSlider {
                key: "app_notes_font_size"
                defaultValue: 13
                from: 9; to: 28; snap: 1
                suffix: " px"
            }
        }
        SetRow {
            icon: "list"
            title: qsTr("Notebook sidebar")
            sub: qsTr("Shows your list of notes beside the page")
            SetSwitch { key: "app_notes_sidebar"; defaultValue: true }
        }
        SetRow {
            icon: "save"
            title: qsTr("Autosave after")
            sub: qsTr("How long to wait before saving · 0 saves only on close")
            SetSlider {
                key: "app_notes_autosave_secs"
                defaultValue: 10
                from: 0; to: 120; snap: 5
                suffix: " s"
            }
        }
    }

    SetResetRow {
        what: qsTr("Notes")
        keys: ["app_notes_format", "app_notes_font_size",
               "app_notes_sidebar", "app_notes_autosave_secs"]
    }
}
