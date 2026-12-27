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
        page.askSnaps();
        histFile.reload();
    }

    Component.onCompleted: page.askSnaps()
    // "3 snapshots of the system" next to a reset is a promise: the number of the last look does not stand for this one
    function askSnaps() { page.snapCount = -1; page.snapNote = ""; snapProc.fresh(); }

    // T-0244 · an answer counts only when it was asked for since the page was shown (the rule of Firewall and Updates).
    // fresh() ends a run still under way, whose answer is not used, and asks anew. After `readLimit` the question has
    // failed, whether its tool ever ends or not. `answered` comes once per question; code 0 is a tool that ended well.
    property int readLimit: 15000
    component Reading: Process {
        id: rd
        property bool waiting: false
        property bool _again: false
        property int _code: -1
        property string _out: ""
        signal answered(int code, string text)
        function fresh() {
            rd.waiting = true;
            rd._limit.restart();
            if (rd.running) { rd._again = true; rd.running = false; }
            else rd.running = true;
        }
        property Timer _limit: Timer {
            interval: page.readLimit
            onTriggered: {
                rd.waiting = false; rd._again = false;
                if (rd.running) rd.signal(9);
                rd.answered(-2, "");
            }
        }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) return;
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            if (!rd.waiting) return;
            rd.waiting = false;
            rd._limit.stop();
            rd.answered(c, t);
        }
    }

    Reading {
        id: snapProc
        running: false
        command: ["python3", page.io, "snapshots-list"]
        // a count that cannot be read is simply not given (the Restore points row says what they are);
        // it was a warning line above the page
        onAnswered: function (code, text) {
            var v = null;
            try { v = JSON.parse(text); } catch (e) { v = null; }
            page.snapCount = code === 0 && v && v.ok && v.readable ? (v.snapshots || []).length : -1;
            if (page.snapCount < 0)
                page.snapNote = v ? qsTr("Snapshots could not be counted here (the list needs permission or snapper is not set up).")
                                  : qsTr("Could not read the snapshot count.");
        }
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

    // ── T-0244: the 90-day settings history (SettingsStore.history, kept for Condition's Changes
    // list) finally drawn on the page whose subject is "what you changed": the last fourteen days
    // as a ledger, and the most recent change in words. ──
    readonly property var histInfo: {
        var b = [];
        for (var i = 0; i < 14; i++) b.push(0);
        var top = 1, last = null, n = 0;
        var h = SettingsStore.historyReady ? SettingsStore.history : [];
        for (i = 0; i < h.length; i++) {
            var e = h[i];
            if (!e || !e.t) continue;
            n++;
            var age = Math.floor((Date.now() - Number(e.t)) / 86400000);
            if (age >= 0 && age < 14) b[13 - age] += 1;
            last = e;
        }
        for (i = 0; i < 14; i++) if (b[i] > top) top = b[i];
        return { days: b, top: top, last: last, n: n };
    }
    // The store starts an empty list when it can not read the file and says so only in the log, so the page looks at the
    // file itself: a damaged or closed one stood here as "No changes written down yet". Read only.
    property bool histBroken: false
    FileView {
        id: histFile
        path: SettingsStore.historyPath
        watchChanges: true
        printErrors: false
        onFileChanged: histFile.reload()
        onLoaded: {
            var t = String(histFile.text());
            if (/^\s*$/.test(t)) { page.histBroken = false; return; }      // made, nothing in it yet
            try { page.histBroken = !Array.isArray(JSON.parse(t)); } catch (e) { page.histBroken = true; }
        }
        onLoadFailed: function (error) { page.histBroken = error !== FileViewError.FileNotFound; }
    }
    function histWhen(t) {
        var d = Math.floor((Date.now() - Number(t)) / 86400000);
        return d <= 0 ? qsTr("today") : d === 1 ? qsTr("yesterday") : qsTr("%1 days ago").arg(d);
    }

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
                { label: qsTr("Changed"), value: page.loaded && !broken ? String(page.keyCount) : "", note: broken ? qsTr("could not be read") : qsTr("from a fresh install") },
                { label: qsTr("Last copy"), value: page.lastBackup !== "" ? qsTr("Saved") : qsTr("None"), note: page.lastBackup !== "" ? String(page.lastBackup).split("/").pop() : qsTr("since the desktop started") },
                { label: qsTr("Restore points"), value: page.snapCount >= 0 ? String(page.snapCount) : "—", note: page.snapCount >= 0 ? qsTr("a reset leaves them alone") : page.snapNote !== "" ? qsTr("could not be counted") : qsTr("counting…"), go: function () { Bus.openSettings("recovery"); } } ]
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
                 : qsTr("None since the desktop started · one is made before any update or full reset")
        }
    }

    SetCard {
        heading: qsTr("What you changed")
        tone: page.tone
        note: !SettingsStore.recording ? qsTr("The history is off, so changes are not written down.")
            : qsTr("The last 90 days of settings changes, kept on this computer only. Condition ▸ Changes lists and undoes them.")

        SetRow {
            icon: "history"
            title: !SettingsStore.historyReady && SettingsStore.recording ? qsTr("Reading the history…")
                 : page.histInfo.n === 0 && page.histBroken ? qsTr("The change history could not be read")
                 : page.histInfo.n === 0 ? qsTr("No changes written down yet")
                 : page.histInfo.n === 1 ? qsTr("1 change in the last 90 days")
                 : qsTr("%1 changes in the last 90 days").arg(page.histInfo.n)
            sub: page.histBroken ? (page.histInfo.n === 0 ? qsTr("What was changed before now is unknown") : qsTr("Its file could not be read, so older changes may be missing"))
                 : page.histInfo.last
                 ? qsTr("Last: %1, %2").arg(String(page.histInfo.last.key).replace(/_/g, " ")).arg(page.histWhen(page.histInfo.last.t))
                 : SettingsStore.recording ? qsTr("A change made anywhere in Settings lands here") : ""

            // the last fourteen days, today at the right (the Notes page's ledger, same hand)
            Column {
                visible: SettingsStore.historyReady && page.histInfo.n > 0
                width: 196
                spacing: Theme.s2
                Accessible.ignored: true
                Row {
                    id: hLedger
                    width: parent.width
                    height: Theme.s8
                    spacing: Theme.s2
                    Repeater {
                        model: 14
                        delegate: Item {
                            id: hDay
                            required property int index
                            readonly property int n: page.histInfo.days[hDay.index] || 0
                            width: Math.max(Theme.s2, Math.floor((hLedger.width - 13 * Theme.s2) / 14))
                            height: hLedger.height
                            SetHero.Bar {
                                anchors.bottom: parent.bottom
                                width: parent.width
                                tone: hDay.n > 0 && hDay.index === 13 ? "ok" : ""
                                height: hDay.n > 0 ? Math.max(Theme.s3, Math.round(parent.height * hDay.n / page.histInfo.top)) : 1
                            }
                        }
                    }
                }
                RowLayout {
                    width: parent.width
                    SetHero.Tag { text: qsTr("14 days") }
                    Item { Layout.fillWidth: true }
                    SetHero.Tag { text: qsTr("today"); ink: Theme.swLabel }
                }
            }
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
        note: qsTr("Done on Recovery: your settings are saved in an archive first, so a reset can be undone.")

        // one way to reset everything (keep/hide verdict 12-12): this row used to reset on the spot with no undo, while
        // Recovery archives first and can undo. It now leads there, so there is a single reset and it is the safe one.
        SetRow {
            icon: "undo"
            title: qsTr("Reset all settings")
            sub: !page.loaded ? qsTr("Reading…")
                 : SettingsStore.parseError !== "" ? qsTr("What is changed is unknown: the settings file cannot be read")
                 : page.keyCount === 0
                 ? qsTr("Nothing has been changed from the standard settings")
                 : page.plural(page.keyCount, qsTr("1 setting would go back to standard · opens Recovery, where it can be undone"),
                               qsTr("%1 settings would go back to standard · opens Recovery, where it can be undone"))
            navigates: true
            onActivated: Bus.openSettings("recovery")
        }

        // the system's restore points are not settings: a reset leaves them alone
        SetRow {
            icon: "disk"
            title: qsTr("Restore points")
            sub: page.snapCount >= 0
                 ? page.plural(page.snapCount, qsTr("1 snapshot of the system · a reset does not touch it"),
                               qsTr("%1 snapshots of the system · a reset does not touch them"))
                 : page.snapNote !== "" ? page.snapNote
                 : qsTr("Snapshots of the system · a reset does not touch them")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }
}
