pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Reset.                         TRK-1261
//
// The one place that resets EVERYTHING, and the page that says what the
// settings file is (where it lives, which schema it is at, what was backed
// up). Per-page resets live at the bottom of the pages themselves
// (`SetResetRow`); this page links to them rather than duplicating them.
//
// "Reset all settings" is the dangerous one: it backs the file up FIRST
// (`settings.json.bak-reset-<stamp>`), then writes a fresh file holding only
// `schema_version`. Every key — the shell's AND the GTK control center's,
// which share the file — falls back to its shipped default. It says so,
// because a reset that quietly takes the control center's settings with it
// is a surprise, and two taps are the price of it (SetButton `danger`).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Reset")
    blurb: qsTr("Back to the standard settings, one page at a time or all at once.")

    readonly property int keyCount: {
        var d = SettingsStore.doc;
        var n = 0;
        for (var k in d)
            if (k !== "schema_version")
                ++n;
        return n;
    }

    // Output of the last dry run, one line per change, for the card below.
    property string dryRunText: ""

    // restore points on this disk, read-only (settings-io.py snapshots-list, the Backup page's reader)
    property int snapCount: -1
    property string snapNote: ""
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        snapProc.running = true;
    }

    Component.onCompleted: snapProc.running = true
    Process {
        id: snapProc
        running: false
        command: ["python3", page.io, "snapshots-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(String(this.text));
                    page.snapCount = v && v.ok && v.readable ? (v.snapshots || []).length : -1;
                    if (!(v && v.ok && v.readable))
                        page.snapNote = qsTr("Snapshots could not be counted here (the list needs permission or snapper is not set up).");
                } catch (e) { page.snapCount = -1; page.snapNote = qsTr("Could not read the snapshot count."); }
            }
        }
        onExited: function (code) { page.track(code, qsTr("Could not read the snapshot count.")); }
    }

    SetInstGeneric {
        label: qsTr("Reset")
        status: SettingsStore.parseError !== "" ? qsTr("Unreadable") : qsTr("Disarmed")
        level: SettingsStore.parseError !== "" ? 2 : -1
        live: SettingsStore.loaded ? qsTr("nothing staged") : qsTr("reading…")
        readouts: [
            { label: qsTr("Keys set"), value: SettingsStore.loaded ? String(page.keyCount) : "—" },
            { label: qsTr("Schema"), value: SettingsStore.loaded ? "v" + SettingsStore.schemaVersion : "—",
              level: SettingsStore.schemaVersion > SettingsStore.schemaCurrent ? 1 : 0 },
            { label: qsTr("Backup"), value: SettingsStore.lastBackup === "" ? qsTr("None yet") : qsTr("Written") },
            { label: qsTr("Snapshots"), value: page.snapCount >= 0 ? String(page.snapCount) : (page.snapNote !== "" ? qsTr("Not readable") : "—") }
        ]
    }

    SetCard {
        heading: qsTr("Your saved settings")
        tone: page.tone
        note: qsTr("All your settings are kept in one file. Resetting a setting puts it back to what a fresh install has.")

        SetRow {
            glyph: ""
            title: qsTr("Where it is kept")
            sub: SettingsStore.path
            valueText: SettingsStore.loaded
                       ? (SettingsStore.parseError !== "" ? qsTr("unreadable")
                          : (page.keyCount === 0 ? qsTr("defaults")
                             : page.keyCount + (page.keyCount === 1 ? qsTr(" setting changed") : qsTr(" settings changed"))))
                       : qsTr("reading…")
        }

        SetRow {
            glyph: ""
            title: qsTr("File version")
            sub: SettingsStore.schemaVersion === SettingsStore.schemaCurrent
                 ? qsTr("Version ") + SettingsStore.schemaVersion + qsTr(" · up to date")
                 : (SettingsStore.schemaVersion > SettingsStore.schemaCurrent
                    ? qsTr("Version ") + SettingsStore.schemaVersion + qsTr(" is newer than this desktop's ") + SettingsStore.schemaCurrent + qsTr(" · left untouched")
                    : qsTr("Version ") + SettingsStore.schemaVersion + qsTr(" · will be updated to ") + SettingsStore.schemaCurrent + qsTr(" next time"))
            valueText: "v" + SettingsStore.schemaVersion
        }

        SetRow {
            glyph: ""
            title: qsTr("Last backup")
            sub: SettingsStore.lastBackup === ""
                 ? qsTr("None yet · a backup is made before any update or full reset")
                 : SettingsStore.lastBackup
        }

        SetRow {
            glyph: ""
            title: qsTr("Preview the update")
            sub: page.dryRunText === ""
                 ? qsTr("Lists what an update would change · nothing is changed")
                 : page.dryRunText

            SetButton {
                text: qsTr("Dry run")
                glyph: ""
                tone: page.tone
                onClicked: page.dryRunText = SettingsStore.migrationDryRun()
            }
        }
    }

    SetCard {
        heading: qsTr("One page at a time")
        tone: page.tone
        // ── audit-0908 · TRK-3965 ───────────────────────────────────────
        // This card used to be five hand-written rows: Accessibility,
        // Appearance, Background, Notifications, Keep awake. It was wrong in
        // both directions at the same time, which is the shape of every
        // hand-copied list here.
        //
        //   * On the owner's deployed shell SIXTEEN pages had a Reset row.
        //     Eleven of them were unreachable from the one page whose whole
        //     job is to tell you where the resets are.
        //   * And in this tree the first row named Accessibility, which has
        //     NO reset row — a link that promises a control that is not
        //     there, which is worse than an omission.
        //
        // There is also no number to correct once and be done: it was 7 on
        // `main`, 8 on the branch that fixed this and 16 on the live shell in
        // the same week, because adding the row is a manual per-page step.
        //
        // So the card stops naming pages. `SettingsIndex.resetPages` is
        // generated by `scripts/gen-settings-index.py` from the pages
        // themselves — a page is in it because it contains a `SetResetRow`
        // element, the same thing that puts the row on screen — and gate
        // 13w60 regenerates the index and fails if the committed copy has
        // drifted. The list here can no longer be wrong without the page
        // itself being wrong.
        note: SettingsIndex.resetPageCount > 0
              ? qsTr("Each of these pages has a Reset row at the bottom that resets only that page.")
              : qsTr("No page has its own Reset row · everything below resets all settings")

        Repeater {
            model: SettingsIndex.resetPages
            delegate: SetRow {
                required property var modelData
                glyph: ""
                title: modelData.label
                sub: modelData.sub
                navigates: true
                onActivated: Bus.openSettings(modelData.key)
            }
        }
    }

    SetCard {
        heading: qsTr("Everything")
        tone: page.tone
        note: qsTr("Saves a backup, then starts again with the standard settings. Takes two taps.")

        SetRow {
            glyph: ""
            title: qsTr("Reset all settings")
            sub: page.keyCount === 0
                 ? qsTr("Nothing has been changed from the standard settings")
                 : (page.keyCount === 1 ? qsTr("One setting") : page.keyCount + qsTr(" settings"))
                   + qsTr(" will be reset after a backup is saved · this cannot be undone from here")

            SetButton {
                text: qsTr("Reset all")
                glyph: ""
                danger: true
                enabled: page.keyCount > 0 && SettingsStore.loaded
                confirmText: qsTr("Reset everything")
                onClicked: SettingsStore.resetAll()
            }
        }
    }
}
