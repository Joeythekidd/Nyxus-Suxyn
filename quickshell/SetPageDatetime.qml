pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Time & Language ▸ Date & time.
// Prefs.qml already reads clock_24h / clock_seconds / clock_timezone.
// This page is the writer. Empty timezone means follow the system.
// TRK-3203 — automatic zone is nyxus-autotz (opt-in, pkexec). NTP is
// timedatectl. The GTK Date page already had both; glass did not.
// TRK-4300 — the SYSTEM time zone is now pickable here (timedatectl
// list-timezones → set-timezone; timedated's own polkit asks, bounded by
// `timeout -k 5 60` like HardwareCaps.qml). While automatic zone is on the
// picker is locked, so the two never fight over the clock. "Set time
// automatically" is the same timedatectl NTP switch, read back after
// every write.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    title: qsTr("Date & time")
    blurb: qsTr("Time zone, automatic time, and how the bar clock shows the time.")

    readonly property bool h24: SettingsStore.boolValue("clock_24h", false)
    readonly property bool secs: SettingsStore.boolValue("clock_seconds", false)
    readonly property string tz: SettingsStore.stringValue("clock_timezone", "")
    property bool autoTz: false
    property bool autoTzHere: false
    property string autoTzNote: ""
    property bool ntpOn: false
    property bool ntpProbed: false
    property bool ntpFailed: false
    property string ntpNote: ""

    // TRK-4300 · system time zone.
    property string sysTz: ""
    property var zones: []
    property string tzFilter: ""
    property string tzNote: ""
    // what could not be read, said in the row it belongs to (it was three amber lines floating
    // above the first section, outside every row: audit P6)
    property bool tzFailed: false
    property bool zonesFailed: false
    readonly property var zoneOptions: {
        var f = page.tzFilter.trim().toLowerCase().replace(/ /g, "_");
        var out = [];
        for (var i = 0; i < page.zones.length; ++i) {
            var z = page.zones[i];
            if (f === "" || z.toLowerCase().indexOf(f) !== -1)
                out.push({ value: z, label: z.replace(/_/g, " ").replace(/\//g, " / ") });
        }
        return out;
    }
    function exitNote(code, err, fallback) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        var e = String(err || "").trim().split("\n")[0];
        return e !== "" ? e : fallback;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        autoTzProbe.running = true;
        ntpProbe.running = true;
        tzProbe.running = true;
    }

    Component.onCompleted: {
        autoTzProbe.running = true;
        ntpProbe.running = true;
        tzProbe.running = true;
        zoneList.running = true;
    }

    Process {
        id: tzProbe
        running: false
        command: ["timedatectl", "show", "-p", "Timezone", "--value"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.sysTz = String(this.text || "").trim();
                tzChoice.value = Qt.binding(function () { return page.sysTz; });
            }
        }
        onExited: function (code) { page.tzFailed = code !== 0; }
    }

    Process {
        id: zoneList
        running: false
        command: ["timedatectl", "list-timezones", "--no-pager"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.zones = String(this.text || "").split("\n")
                    .map(function (x) { return x.trim(); })
                    .filter(function (x) { return x !== ""; });
            }
        }
        onExited: function (code) { page.zonesFailed = code !== 0; }
    }

    Process {
        id: tzWrite
        running: false
        property string want: ""
        property string err: ""
        // timedated asks through polkit itself; `timeout` bounds a prompt
        // nobody answers (exit 124) so the picker cannot hang busy.
        command: ["timeout", "-k", "5", "60", "timedatectl", "set-timezone", tzWrite.want]
        stderr: StdioCollector { onStreamFinished: tzWrite.err = String(this.text) }
        onExited: function (code) {
            page.tzNote = code === 0
                ? qsTr("Time zone set to %1.").arg(tzWrite.want)
                : page.exitNote(code, tzWrite.err, qsTr("Could not change the time zone (error %1).").arg(code));
            tzProbe.running = true;     // show what the system says, not what we asked
        }
    }

    Process {
        id: autoTzProbe
        running: false
        command: ["env", page.execPath, "nyxus-autotz", "status", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text || "").trim();
                if (!raw) {
                    page.autoTzHere = false;
                    return;
                }
                try {
                    var d = JSON.parse(raw);
                    page.autoTzHere = true;
                    page.autoTz = !!d.enabled;
                    page.autoTzNote = d.zone ? String(d.zone) : (d.reason ? String(d.reason) : "");
                } catch (e) {
                    page.autoTzHere = false;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.autoTzHere = false;
        }
    }

    Process {
        id: autoTzWrite
        running: false
        command: ["env", page.rootPath,   // TRK-3435 — pkexec resolves via caller PATH
                  "/usr/bin/pkexec", "nyxus-autotz", page.autoTz ? "disable" : "enable"]
        onExited: function (code) {
            page.autoTzNote = code === 0
                              ? (page.autoTz ? qsTr("Automatic time zone off") : qsTr("Automatic time zone on"))
                              : qsTr("Needs an administrator · nothing changed");
            autoTzProbe.running = true;
            if (code === 0 && !page.autoTz)
                autoTzApply.running = true;
        }
    }

    Process {
        id: autoTzApply
        running: false
        command: ["env", page.rootPath,   // TRK-3435
                  "/usr/bin/pkexec", "nyxus-autotz", "apply", "--force", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text || "").trim();
                try {
                    var d = JSON.parse(raw);
                    if (d.zone)
                        page.autoTzNote = qsTr("Zone is now %1").arg(String(d.zone));
                    else if (d.error)
                        page.autoTzNote = String(d.error);
                } catch (e) { }
                autoTzProbe.running = true;
                tzProbe.running = true;     // the zone it set shows in the picker
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.autoTzNote === "")
                page.autoTzNote = qsTr("Could not find your location · clock unchanged");
        }
    }

    Process {
        id: ntpProbe
        running: false
        command: ["timedatectl", "show", "-p", "NTP", "--value"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = String(this.text || "").trim().toLowerCase();
                page.ntpOn = (v === "yes" || v === "true" || v === "1");
                page.ntpProbed = true;
                page.ntpFailed = false;
            }
        }
        // timedatectl missing or timedated not answering: stop saying
        // "Reading" and say what is wrong.
        onExited: function (code) {
            if (code !== 0)
                page.ntpFailed = true;
        }
    }

    Process {
        id: ntpWrite
        running: false
        property bool want: true
        property string err: ""
        command: ["timeout", "-k", "5", "60", "timedatectl", "set-ntp", ntpWrite.want ? "true" : "false"]
        stderr: StdioCollector { onStreamFinished: ntpWrite.err = String(this.text) }
        onExited: function (code) {
            page.ntpNote = code === 0
                           ? (ntpWrite.want ? qsTr("Time is now set automatically from the network.")
                                            : qsTr("Automatic time is off."))
                           : page.exitNote(code, ntpWrite.err, qsTr("Could not change network time · permission was refused"));
            ntpProbe.running = true;
        }
    }

    // Live clock for the instrument (reads the same clock_24h / clock_seconds keys).
    property double nowMs: Date.now()
    Timer {
        interval: 1000; repeat: true
        // only while the page is actually on screen (B-F9)
        running: page.visible && page.Window.window !== null && page.Window.window.visible
        onRunningChanged: if (running) page.nowMs = Date.now()
        onTriggered: page.nowMs = Date.now()
    }
    readonly property real utcOffsetH: -new Date(page.nowMs).getTimezoneOffset() / 60

    readonly property string timeText: Qt.formatTime(new Date(page.nowMs),
        page.h24 ? (page.secs ? "HH:mm:ss" : "HH:mm") : (page.secs ? "h:mm:ss AP" : "h:mm AP"))
    readonly property string offsetText: "UTC" + (page.utcOffsetH >= 0 ? "+" : "−") + Math.abs(page.utcOffsetH)

    // ══ OVERVIEW ═══════════════════════════════════════════════════════
    // Redesign 2026-11-28: the summary row is the clock itself: the time, the zone and whether the
    // clock keeps itself right. One chip, the sync state (a status, so its colour means something).
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            artItem: Component { SetClockFace { nowMs: page.nowMs; seconds: page.secs } }
            title: page.timeText
            status: page.ntpFailed ? qsTr("Not readable") : !page.ntpProbed ? qsTr("Reading") : page.ntpOn ? qsTr("Sets itself") : qsTr("Set by hand")
            statusTone: page.ntpFailed || !page.ntpProbed ? "dim" : page.ntpOn ? "ok" : "hot"
            sub: Qt.formatDate(new Date(page.nowMs), "dddd, d MMMM yyyy")
            reads: [
                { label: qsTr("Zone"), value: page.sysTz !== "" ? page.sysTz.split("/").pop().replace(/_/g, " ") : "", words: true, note: page.offsetText },
                { label: qsTr("Week"), value: String(weekNo(new Date(page.nowMs))), note: qsTr("day %1 of the year").arg(Math.ceil((page.nowMs - new Date(new Date(page.nowMs).getFullYear(), 0, 1).getTime()) / 86400000)) },
                { label: qsTr("Clock"), value: page.h24 ? qsTr("24-hour") : qsTr("12-hour"), words: true, note: page.secs ? qsTr("with seconds") : qsTr("without seconds") } ]
            function weekNo(d) { var t = new Date(d.getFullYear(), d.getMonth(), d.getDate()); t.setDate(t.getDate() + 4 - (t.getDay() || 7)); return Math.ceil(((t - new Date(t.getFullYear(), 0, 1)) / 86400000 + 1) / 7); }
            SetButton { text: page.h24 ? qsTr("Use 12-hour") : qsTr("Use 24-hour"); icon: "clock"; onClicked: SettingsStore.setValue("clock_24h", !page.h24) }
            SetButton { text: qsTr("Language & region"); icon: "globe"; onClicked: Bus.openSettings("language") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Clock")
            tone: page.tone

            SetRow {
                icon: "clock"
                minH: 70
                title: page.timeText
                sub: (page.sysTz !== "" ? page.sysTz.replace(/_/g, " ") + " · " : "") + page.offsetText
                     + " · " + (page.h24 ? qsTr("24-hour") : qsTr("12-hour"))
                     + (page.ntpFailed ? " · " + qsTr("automatic time could not be read") : "")
                chip: page.ntpFailed ? qsTr("Not readable") : (!page.ntpProbed ? qsTr("Reading") : (page.ntpOn ? qsTr("Synced") : qsTr("Manual")))
                chipTone: page.ntpFailed ? "warn" : (!page.ntpProbed ? "dim" : (page.ntpOn ? "ok" : "warn"))
            }
        } }

    // ══ TIME ZONE AND TIME ═════════════════════════════════════════════
    // One control per row (audit P1 / P11): the zone search field and the zone menu were two
    // controls side by side in one row, and "Current zone" was a second row saying the same zone.
    SetCard {
        heading: qsTr("Time zone and time")
        tone: page.tone
        note: qsTr("The whole computer's time zone and clock. The system asks for permission before it changes either.")

        SetRow {
            icon: "search"
            title: qsTr("Find a zone")
            sub: qsTr("Type a city or region to narrow the list")
            available: page.zones.length > 0 && !page.autoTz

            SetField {
                implicitWidth: 200
                placeholder: qsTr("Search")
                text: page.tzFilter
                onTextChanged: page.tzFilter = text
            }
        }

        // The zone the system uses now, and the place to change it. While automatic time zone is
        // on, or when no list of zones could be read, it shows the zone and says why it cannot be
        // picked here (no greyed menu).
        SetRow {
            icon: "globe"
            title: qsTr("Time zone")
            sub: tzWrite.running ? qsTr("Waiting for permission…")
                 : page.tzNote !== "" ? page.tzNote
                 : page.autoTz ? qsTr("Chosen automatically from your location")
                 : page.tzFailed ? qsTr("The current zone could not be read")
                 : page.zones.length === 0 ? (page.zonesFailed ? qsTr("The list of zones could not be read")
                                                               : qsTr("What the system clock uses"))
                 : page.zoneOptions.length === 0 ? qsTr("No zone matches that search")
                 : qsTr("What the system clock uses")
            valueText: (page.zones.length > 0 && !page.autoTz) ? ""
                       : (page.sysTz !== "" ? page.sysTz.replace(/_/g, " ") : "")

            SetChoice {
                id: tzChoice
                visible: page.zones.length > 0 && !page.autoTz
                width: visible ? implicitWidth : 0
                tone: page.tone
                segmentLimit: 0
                options: page.zoneOptions
                emptyText: qsTr("No match")
                value: page.sysTz
                enabled: !tzWrite.running
                onChosen: function (v) {
                    if (v === page.sysTz || page.autoTz)
                        return;
                    tzWrite.want = v;
                    tzWrite.err = "";
                    page.tzNote = "";
                    tzWrite.running = true;
                }
            }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Set time automatically")
            sub: page.ntpNote !== "" ? page.ntpNote
                 : qsTr("Keeps the clock in step with internet time servers")
            // hidden when the NTP state could not be read: an Off switch would claim an answer the
            // page does not have (the summary row says it could not be read)
            available: page.ntpProbed && !page.ntpFailed
            unavailableReason: qsTr("The system clock could not be read")
            SetSwitch {
                tone: page.tone
                checked: page.ntpOn
                pending: ntpWrite.running
                enabled: !ntpWrite.running
                onToggled: function (v) {
                    ntpWrite.want = v;
                    ntpWrite.err = "";
                    page.ntpNote = "";
                    ntpWrite.running = true;
                }
            }
        }
    }

    // ══ AUTOMATIC TIME ZONE ════════════════════════════════════════════
    // A switch (it was a tappable stone with an ember stripe), the location check as its own row,
    // and the tool's last answer in the switch row's caption (it was a separate "Note" row).
    SetCard {
        heading: qsTr("Automatic time zone")
        tone: page.tone
        note: page.autoTzHere
              ? qsTr("Opt-in. Reads location through the system location service and picks the nearest zone. Coarse near borders. While it is on, the time zone picker above is locked so the two never disagree.")
              : qsTr("The automatic time zone tool is not installed. The clock stays as you set it.")

        SetRow {
            icon: "marker"
            title: qsTr("Automatic time zone")
            available: page.autoTzHere
            sub: autoTzWrite.running ? qsTr("Waiting for permission…")
                 : page.autoTzNote !== "" ? page.autoTzNote
                 : page.autoTz ? qsTr("Your location may set the time zone")
                 : qsTr("Off · nothing is reading your location")
            SetSwitch {
                tone: page.tone
                checked: page.autoTz
                pending: autoTzWrite.running
                enabled: !autoTzWrite.running
                onToggled: function (v) { autoTzWrite.running = true; }
            }
        }

        SetRow {
            icon: "search"
            title: qsTr("Check location now")
            sub: qsTr("Looks up the zone for where you are")
            available: page.autoTzHere && page.autoTz
            SetButton {
                text: qsTr("Check")
                tone: page.tone
                busy: autoTzApply.running
                enabled: !autoTzApply.running
                onClicked: autoTzApply.running = true
            }
        }
    }

    // ══ FOCUS TIMER (the Clock app's Focus page, flyout row) ═══════════════════
    SetCard {
        heading: qsTr("Focus timer")
        tone: page.tone
        note: qsTr("Start it from the Clock app or the quick panel. Do Not Disturb is on while a focus block runs and goes back to how it was afterwards.")

        SetRow {
            icon: "bolt"
            title: qsTr("Focus block")
            sub: qsTr("How long one stretch of work lasts")
            SetChoice {
                key: "focus_work"
                defaultValue: 25
                tone: page.tone
                options: [{ value: 15, label: qsTr("15 min") }, { value: 20, label: qsTr("20 min") }, { value: 25, label: qsTr("25 min") }, { value: 30, label: qsTr("30 min") }, { value: 45, label: qsTr("45 min") }, { value: 50, label: qsTr("50 min") }, { value: 60, label: qsTr("60 min") }, { value: 90, label: qsTr("90 min") }]
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Short break")
            sub: qsTr("Between blocks")
            SetChoice {
                key: "focus_short"
                defaultValue: 5
                tone: page.tone
                options: [{ value: 3, label: qsTr("3 min") }, { value: 5, label: qsTr("5 min") }, { value: 10, label: qsTr("10 min") }, { value: 15, label: qsTr("15 min") }]
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Long break")
            sub: qsTr("After every fourth block")
            SetChoice {
                key: "focus_long"
                defaultValue: 15
                tone: page.tone
                options: [{ value: 10, label: qsTr("10 min") }, { value: 15, label: qsTr("15 min") }, { value: 20, label: qsTr("20 min") }, { value: 30, label: qsTr("30 min") }]
            }
        }
        SetRow {
            icon: "history"
            title: qsTr("Blocks per session")
            sub: qsTr("The session ends after this many")
            SetChoice {
                key: "focus_rounds"
                defaultValue: 4
                tone: page.tone
                options: [{ value: 2, label: qsTr("2 blocks") }, { value: 3, label: qsTr("3 blocks") }, { value: 4, label: qsTr("4 blocks") }, { value: 5, label: qsTr("5 blocks") }, { value: 6, label: qsTr("6 blocks") }, { value: 8, label: qsTr("8 blocks") }]
            }
        }
        SetRow {
            icon: "bell-off"
            title: qsTr("Do Not Disturb while focusing")
            sub: qsTr("Notifications wait until the block ends")
            SetSwitch { key: "focus_dnd"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "next"
            title: qsTr("Start the next block by itself")
            sub: qsTr("After a break, without asking")
            SetSwitch { key: "focus_auto"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "sound-high"
            title: qsTr("Chime when a block ends")
            sub: qsTr("Plays even while Do Not Disturb is on · follows the interface sounds switch")
            SetSwitch { key: "focus_chime"; defaultValue: true; tone: page.tone }
        }
    }

    // ══ BAR CLOCK ══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Bar clock")
        tone: page.tone
        note: qsTr("These settings change the bar clock straight away. The clock itself has no format switch.")

        // Redesign build phase: these were two half-width cells side by side, each a tappable
        // readout. The approved page is one column of rows; an on / off setting is a switch.
        SetRow {
            icon: "clock"
            title: qsTr("24-hour clock")
            sub: qsTr("How the bar clock writes the hour")
            SetSwitch {
                checked: page.h24
                onToggled: SettingsStore.setValue("clock_24h", !page.h24)
            }
        }
        SetRow {
            icon: "history"
            title: qsTr("Show seconds")
            sub: qsTr("The bar clock ticks every second")
            SetSwitch {
                checked: page.secs
                onToggled: SettingsStore.setValue("clock_seconds", !page.secs)
            }
        }

        // The label is the title and the zone the caption (audit M: "Following the system" was the
        // title and "Bar clock zone" its caption, the wrong way round, with a sun glyph); "Use
        // system" is this row's control (it was a bare button under it), shown only when the bar
        // clock has a zone of its own to put back.
        SetRow {
            icon: "win"
            title: qsTr("Bar clock zone")
            sub: page.tz === ""
                 ? (page.sysTz !== "" ? qsTr("Follows the system · %1").arg(page.sysTz.replace(/_/g, " "))
                                      : qsTr("Follows the system"))
                 : page.sysTz !== "" ? qsTr("Its own zone %1 · the system uses %2").arg(page.tz).arg(page.sysTz.replace(/_/g, " "))
                 : qsTr("Its own zone %1").arg(page.tz)
            SetButton {
                text: qsTr("Use system")
                tone: page.tone
                visible: page.tz !== ""      // nothing to put back while it already follows the system
                width: visible ? implicitWidth : 0
                onClicked: SettingsStore.setValue("clock_timezone", "")
            }
        }
    }

    // ── audit-0908 · TRK-3969 ───────────────────────────────────────────
    // The three keys this page owns, and only those. Deliberately NOT the
    // system clock: a settings-page reset must not reach through to
    // timedatectl and move the machine's time zone or switch NTP off. Those
    // are system state this page CHANGES but does not OWN, they have their
    // own controls above, and they are shared with everything else on the
    // machine. Clearing `clock_timezone` returns the bar clock to following
    // the system, which is what the card already says an empty zone means.
    SetResetRow {
        what: qsTr("Date & time")
        keys: ["clock_24h", "clock_seconds", "clock_timezone", "focus_work", "focus_short", "focus_long", "focus_rounds", "focus_dnd", "focus_auto", "focus_chime"]
    }
}
