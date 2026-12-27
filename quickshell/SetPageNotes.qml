pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Notes. Live keys the glass Notes window reads.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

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
                var r = null;
                try { r = JSON.parse(String(this.text)); } catch (e) { r = null; }
                page.notesFailed = !Array.isArray(r);      // `null` or an object is no list of notes: not "No notes yet"
                page.noteRows = page.notesFailed ? [] : r;
                page.notesProbed = true;
            }
        }
        onExited: function (code) { if (code !== 0) { page.noteRows = []; page.notesFailed = true; page.notesProbed = true; } }
    }

    ownStage: true

    // ══ THE LEAF (T-0144): what the page opens on ════════════════════════════════════════════════
    // A leaf of the notebook, written the way Notes will write with the choices on this page: the line on it is set
    // at "Type size", it carries the Markdown mark or not as "Write in" says, and its foot says when it is saved.
    // Beside it the notebook itself, counted (the read this page already makes: how many notes, how many words) and
    // the last fourteen days as a ledger, one mark per day, taller for a day with more notes changed. No note's name
    // or text is shown here.
    readonly property bool markdown: SettingsStore.stringValue("app_notes_format", "Markdown") !== "Plain text"
    readonly property int typePx: Math.max(9, Math.min(28, Math.round(SettingsStore.numberValue("app_notes_font_size", 13))))
    readonly property int saveSecs: Math.round(SettingsStore.numberValue("app_notes_autosave_secs", 10))
    readonly property bool notesKnown: page.notesProbed && !page.notesFailed
    readonly property int wordsTotal: page.noteRows.reduce(function (t, r) { return t + Number(r.words || 0); }, 0)
    // a locked note's words are not read (notes-io.py sends 0 for it): it is not counted, and the count says so
    readonly property int lockedNotes: page.noteRows.filter(function (r) { return r.locked === true; }).length
    readonly property bool wordsKnown: page.notesKnown && (page.noteRows.length === 0 || page.lockedNotes < page.noteRows.length)
    readonly property int editsTop: page.editsPerDay.reduce(function (t, n) { return Math.max(t, n); }, 0)
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Notes")
            tone: page.notesProbed && page.notesFailed ? "warn" : page.notesKnown && page.noteRows.length > 0 ? "ok" : "dim"
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 2 : 1
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                // the leaf, and the leaf under it
                Item {
                    id: leaf
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: stage.wide ? 248 : stage.width - 2 * stage.pad
                    implicitHeight: 148
                    Accessible.role: Accessible.StaticText
                    Accessible.name: qsTr("Type size") + ": " + page.typePx + " px"
                    SetHero.Plate { x: Theme.s4; y: Theme.s4; width: parent.width - Theme.s4; height: parent.height - Theme.s4; lift: 0 }
                    SetHero.Plate {
                        width: parent.width - Theme.s4
                        height: parent.height - Theme.s4
                        lift: 2
                        lit: stage.lit
                        // the line, as Notes will set it
                        Row {
                            id: leafLine
                            x: Theme.s6; y: Theme.s5
                            width: parent.width - 2 * Theme.s6
                            height: Math.round(parent.height * 0.48)
                            clip: true
                            spacing: Theme.s3
                            Text {
                                visible: page.markdown
                                anchors.baseline: leafText.baseline
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: "#"
                                color: Theme.swaOkMi
                                font.family: Theme.fUi
                                font.pixelSize: page.typePx
                            }
                            Text {
                                id: leafText
                                width: parent.width - (page.markdown ? Theme.s7 : 0)
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: qsTr("The first line is still the title")
                                color: Theme.swText
                                font.family: Theme.fUi
                                font.pixelSize: page.typePx
                                font.weight: page.markdown ? Theme.wStrong : Font.Normal
                                wrapMode: Text.WordWrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                            }
                        }
                        // the ruled lines of the page under it
                        Repeater {
                            model: 3
                            delegate: SetHero.Rule {
                                required property int index
                                x: Theme.s6
                                y: Math.round(parent.height * 0.60) + index * Theme.s5
                                width: (parent.width - 2 * Theme.s6) * (index === 2 ? 0.55 : 1)
                                half: true
                                strength: 0.28
                            }
                        }
                        SetHero.Tag {
                            x: Theme.s6
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.s4
                            width: parent.width - 2 * Theme.s6
                            text: String(SettingsStore.value("app_notes_format", "Markdown")) + "  ·  " + page.typePx + " px"
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s5
                    SetHero.Words {
                        tone: stage.tone
                        title: !page.notesProbed ? qsTr("Reading your notes") : page.notesFailed ? qsTr("Notes cannot be read") : page.noteRows.length === 0 ? qsTr("No notes yet") : page.noteRows.length === 1 ? qsTr("1 note") : qsTr("%1 notes").arg(page.noteRows.length)
                        sub: page.notesFailed ? qsTr("These settings still apply") : qsTr("Kept as plain files on this computer")
                    }
                    // the ledger: the last fourteen days, today at the right
                    RowLayout {
                        visible: page.notesKnown && page.noteRows.length > 0
                        Layout.fillWidth: true
                        spacing: Theme.s6
                        SetHero.Figure {
                            Layout.alignment: Qt.AlignBottom
                            px: Theme.tDisplay
                            value: page.wordsKnown ? Number(page.wordsTotal).toLocaleString(Qt.locale(), "f", 0) : ""
                            caption: page.lockedNotes > 0 ? qsTr("Words · locked notes not counted") : qsTr("Words")
                        }
                        Column {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignBottom
                            spacing: Theme.s2
                            Accessible.ignored: true
                            Row {
                                id: ledger
                                width: parent.width
                                height: Theme.s9
                                spacing: Theme.s2
                                Repeater {
                                    model: 14
                                    delegate: Item {
                                        id: day
                                        required property int index
                                        readonly property int n: page.editsPerDay[day.index] || 0
                                        width: Math.max(Theme.s2, Math.floor((ledger.width - 13 * Theme.s2) / 14))
                                        height: ledger.height
                                        // a day with edits stands up; a day without is only its foot. Today is the lit one
                                        SetHero.Bar {
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            tone: day.n > 0 && day.index === 13 ? "ok" : ""
                                            height: day.n > 0 ? Math.max(Theme.s3, Math.round(parent.height * day.n / Math.max(1, page.editsTop))) : 1
                                        }
                                    }
                                }
                            }
                            RowLayout {
                                width: parent.width
                                SetHero.Tag { text: Qt.formatDate(new Date(Date.now() - 13 * 86400000), Qt.locale().dateFormat(Locale.ShortFormat)) }
                                Item { Layout.fillWidth: true }
                                SetHero.Tag { text: Qt.formatDate(new Date(), Qt.locale().dateFormat(Locale.ShortFormat)); ink: Theme.swLabel }
                            }
                        }
                    }
                    GridLayout {
                        id: acts
                        Layout.fillWidth: true
                        columnSpacing: Theme.s5
                        rowSpacing: Theme.s4
                        // The pills stand beside the app's mark and its button while the widest pill has its room there.
                        // In a narrow window, or a language with longer words, they get a line of their own: no pill is
                        // squeezed in beside the mark, or pushed under it.
                        readonly property bool beside: acts.width >= Math.max(formatPill.implicitWidth, savesPill.implicitWidth) + acts.columnSpacing + opener.implicitWidth
                        columns: acts.beside ? 2 : 1
                        Flow {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Theme.s3
                            SetHero.Pill { id: formatPill; label: qsTr("Format"); value: String(SettingsStore.value("app_notes_format", "Markdown")); go: function () { page.reveal(editorCard); } }
                            SetHero.Pill { id: savesPill; label: qsTr("Saves"); value: page.saveSecs === 0 ? qsTr("when you close it") : page.saveSecs + " s · " + qsTr("after you stop typing"); go: function () { page.reveal(editorCard); } }
                        }
                        RowLayout {
                            id: opener
                            Layout.alignment: (acts.beside ? Qt.AlignRight : Qt.AlignLeft) | Qt.AlignVCenter
                            spacing: Theme.s5
                            // the app itself, in its own colour
                            SetHero.Mark { Layout.alignment: Qt.AlignVCenter; Layout.rightMargin: Theme.s3; icon: "nyxus-notes"; name: qsTr("Notes") }
                            SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Open Notes"); icon: "note"; primary: true; onClicked: Bus.openNotes() }
                        }
                    }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Notebook")
        icon: "nyxus-notes"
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
            { label: qsTr("Notes"), value: page.notesKnown ? String(page.noteRows.length) : "—" },
            { label: qsTr("Words"), value: page.wordsKnown ? String(page.wordsTotal) : "—" },
            { label: qsTr("Format"), value: String(SettingsStore.value("app_notes_format", "Markdown")) },
            { label: qsTr("Autosave"), value: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? qsTr("On close") : String(SettingsStore.value("app_notes_autosave_secs", 10)), unit: Number(SettingsStore.value("app_notes_autosave_secs", 10)) === 0 ? "" : "s" }
        ]
        spark: page.editsPerDay
    }

    // ══ THE NOTEBOOK (T-0244): the page loaded the list and never showed it — a tall window
    // ended in glass. The newest notes, titles only (no words of a note on a settings page). ══
    readonly property var newestNotes: {
        var r = page.noteRows.slice();
        r.sort(function (a, b) { return Number(b.mtime || 0) - Number(a.mtime || 0); });
        return r.slice(0, 8);
    }
    // notes-io.py sends a first line cut at 70 characters, without saying that it cut it
    function titleOf(n) {
        var t = String(n.title || "");
        return t === "" || t === "Untitled" ? qsTr("Untitled") : n.locked !== true && Array.from(t).length >= 70 ? t.trim() + "…" : t;
    }
    // the note itself, by the door the Notes app has for it (bin/nyxus-notes FILE takes the same one)
    function openNote(path) {
        if (String(path || "") === "") Bus.openNotes();
        else Quickshell.execDetached(["qs", "ipc", "call", "notes", "at", String(path)]);
    }
    function editedWhen(t) {
        var d = Math.floor((Date.now() / 1000 - Number(t)) / 86400);
        return d <= 0 ? qsTr("today") : d === 1 ? qsTr("yesterday") : d < 30 ? qsTr("%1 days ago").arg(d) : Qt.formatDate(new Date(Number(t) * 1000), Qt.locale().dateFormat(Locale.ShortFormat));
    }
    SetCard {
        visible: page.notesKnown && page.noteRows.length > 0
        heading: qsTr("In the notebook")
        tone: page.tone
        note: page.noteRows.length > page.newestNotes.length
              ? qsTr("The %1 newest of %2 notes · the Notes app has them all").arg(page.newestNotes.length).arg(page.noteRows.length)
              : ""

        Repeater {
            model: page.newestNotes
            delegate: SetRow {
                required property var modelData
                icon: modelData.locked ? "lock" : "note"
                title: page.titleOf(modelData)
                sub: [String(modelData.book || "") !== "" && String(modelData.book) !== "Notes" ? String(modelData.book) : "",
                      modelData.locked === true ? qsTr("locked") : Number(modelData.words) === 1 ? qsTr("1 word") : qsTr("%1 words").arg(Number(modelData.words || 0)),
                      qsTr("edited %1").arg(page.editedWhen(modelData.mtime))].filter(function (x) { return x !== ""; }).join(" · ")
                navigates: true
                onActivated: page.openNote(modelData.path)
            }
        }
    }

    SetCard {
        id: editorCard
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
