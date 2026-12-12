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
        // a count that cannot be read is simply not given (the Restore points row says what they are);
        // it was a warning line above the page
        onExited: function (code) { if (code !== 0) page.snapCount = -1; }
    }

    // ── what the store says, never printed raw (batch 4: "Version undefined", "vundefined") ──
    // A value the store does not report is left out of its row, not written as "undefined".
    readonly property bool loaded: SettingsStore.loaded !== false
    readonly property bool schemaKnown: typeof SettingsStore.schemaVersion === "number"
                                        && typeof SettingsStore.schemaCurrent === "number"
    readonly property string storePath: typeof SettingsStore.path === "string" ? SettingsStore.path : ""
    readonly property string lastBackup: typeof SettingsStore.lastBackup === "string" ? SettingsStore.lastBackup : ""
    readonly property bool migrationDue: page.schemaKnown && SettingsStore.schemaVersion < SettingsStore.schemaCurrent
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }
    // each page's own glyph for its row (they all fell back to the refresh glyph through the word "reset")
    readonly property var pageIcon: ({
        "display": "display", "sound": "sound", "notifications": "bell", "compositor": "win", "station": "grid",
        "usb": "usb", "appearance": "brush", "dock": "win", "datetime": "clock", "idle": "moon",
        "screenlock": "lock", "keyboard": "kb", "mouse": "mouse", "power": "battery", "language": "globe",
        "fonts": "type", "cursor": "cur", "widgets": "widget", "updates": "refresh", "privacy": "shield",
        "wallpaper": "img", "background": "img", "access": "access", "network": "wifi", "bluetooth": "bt",
        "printers": "printer", "apps": "apps", "startup": "play", "shortcuts": "kb", "app-notes": "note",
        "app-weather": "cloud", "app-calculator": "calc", "app-media": "music", "app-monitor": "log"
    })

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property bool broken: SettingsStore.parseError !== ""
            art: "reset"
            title: !page.loaded ? qsTr("Reading your settings") : broken ? qsTr("The settings file cannot be read") : page.keyCount === 0 ? qsTr("Everything is standard") : page.plural(page.keyCount, qsTr("1 setting is yours"), qsTr("%1 settings are yours"))
            status: !page.loaded ? qsTr("Reading") : broken ? qsTr("Unreadable") : page.keyCount === 0 ? qsTr("As new") : qsTr("Changed")
            statusTone: !page.loaded ? "dim" : broken ? "hot" : "ok"
            sub: broken ? qsTr("The standard settings are in use until it can be read again") : page.keyCount === 0 ? qsTr("There is nothing to put back") : qsTr("Put one page back, or everything. A copy of your settings is saved first.")
            problem: broken ? String(SettingsStore.parseError) : ""
            reads: [
                { label: qsTr("Changed"), value: page.loaded ? String(page.keyCount) : "", note: qsTr("from a fresh install") },
                { label: qsTr("Last copy"), value: page.lastBackup !== "" ? qsTr("Saved") : qsTr("None"), note: page.lastBackup !== "" ? String(page.lastBackup).split("/").pop() : qsTr("one is made before a reset") },
                { label: qsTr("Restore points"), value: page.snapCount >= 0 ? String(page.snapCount) : "", note: qsTr("a reset leaves them alone"), go: function () { Bus.openSettings("recovery"); } } ]
            SetButton { text: qsTr("Recovery"); icon: "history"; onClicked: Bus.openSettings("recovery") }
            SetButton { text: qsTr("Backup"); icon: "disk"; onClicked: Bus.openSettings("backup") }
        }
    }
    SetCard {
        heading: qsTr("Your saved settings")
        tone: page.tone
        note: qsTr("All your settings are kept in one file. Resetting a setting puts it back to what a fresh install has.")

        SetRow {
            icon: "folder"
            title: qsTr("Settings file")
            sub: page.storePath !== "" ? page.storePath : qsTr("Where Settings keeps your choices")
            valueText: !page.loaded ? qsTr("Reading…")
                       : (SettingsStore.parseError !== "" ? qsTr("Unreadable")
                          : (page.keyCount === 0 ? qsTr("Standard")
                             : page.plural(page.keyCount, qsTr("1 changed"), qsTr("%1 changed"))))
        }

        SetRow {
            visible: page.schemaKnown
            icon: "code"
            title: qsTr("File version")
            sub: !page.schemaKnown ? ""
                 : (SettingsStore.schemaVersion === SettingsStore.schemaCurrent
                    ? qsTr("Up to date with this desktop")
                    : (SettingsStore.schemaVersion > SettingsStore.schemaCurrent
                       ? qsTr("Newer than this desktop's version %1 · left untouched").arg(SettingsStore.schemaCurrent)
                       : qsTr("Will be updated to version %1 next time").arg(SettingsStore.schemaCurrent)))
            valueText: page.schemaKnown ? qsTr("Version %1").arg(SettingsStore.schemaVersion) : ""
        }

        // only when the file is due an update: there is nothing to preview otherwise
        SetRow {
            visible: page.migrationDue || page.dryRunText !== ""
            icon: "eye"
            title: qsTr("Preview the file update")
            sub: page.dryRunText === ""
                 ? qsTr("Lists what the update would change · nothing is changed")
                 : page.dryRunText

            SetButton {
                text: qsTr("Dry run")
                tone: page.tone
                onClicked: page.dryRunText = SettingsStore.migrationDryRun()
            }
        }

        SetRow {
            icon: "history"
            title: qsTr("Last backup of this file")
            sub: page.lastBackup !== "" ? page.lastBackup
                 : qsTr("None yet · a backup is made before any update or full reset")
        }
    }

    SetCard {
        heading: qsTr("One page at a time")
        tone: page.tone
        // ── audit-0908 · TRK-3965 ───────────────────────────────────────
        // This card used to be five hand-written rows. `SettingsIndex.resetPages`
        // is generated by `scripts/gen-settings-index.py` from the pages
        // themselves — a page is in it because it contains a `SetResetRow`
        // element — and gate 13w60 fails if the committed copy has drifted.
        note: SettingsIndex.resetPageCount > 0
              ? qsTr("Each of these pages has a Reset row at the bottom that resets only that page.")
              : qsTr("No page has its own Reset row · everything below resets all settings")

        Repeater {
            model: SettingsIndex.resetPages
            delegate: SetRow {
                required property var modelData
                icon: page.pageIcon[modelData.key] !== undefined ? page.pageIcon[modelData.key] : ""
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

        // the button is there only when there is something to reset; otherwise the row says so
        SetRow {
            icon: "undo"
            title: qsTr("Reset all settings")
            sub: page.keyCount === 0
                 ? qsTr("Nothing has been changed from the standard settings")
                 : page.plural(page.keyCount, qsTr("1 setting will be reset after a backup is saved · this cannot be undone from here"),
                               qsTr("%1 settings will be reset after a backup is saved · this cannot be undone from here"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.keyCount > 0 && page.loaded
                    text: qsTr("Reset all")
                    second: true
                    danger: true
                    confirmText: qsTr("Reset everything")
                    onClicked: SettingsStore.resetAll()
                }
            }
        }

        // the system's restore points are not settings: a reset leaves them alone
        SetRow {
            icon: "disk"
            title: qsTr("Restore points")
            sub: page.snapCount >= 0
                 ? page.plural(page.snapCount, qsTr("1 snapshot of the system · a reset does not touch it"),
                               qsTr("%1 snapshots of the system · a reset does not touch them"))
                 : qsTr("Snapshots of the system · a reset does not touch them")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }
}
