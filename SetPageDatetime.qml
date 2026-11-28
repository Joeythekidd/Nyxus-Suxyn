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
    title: qsTr("Date & time")
    blurb: qsTr("Time zone, automatic time, and how the clock on the Line writes the time.")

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
        onExited: function (code) { page.track(code, qsTr("Could not read the current time zone.")); }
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
        onExited: function (code) { page.track(code, qsTr("Could not list the time zones.")); }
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
                : page.exitNote(code, tzWrite.err, qsTr("Could not change the time zone (exit %1).").arg(code));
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
        command: ["env", page.execPath,   // TRK-3435 — pkexec resolves via caller PATH
                  "pkexec", "nyxus-autotz", page.autoTz ? "disable" : "enable"]
        onExited: function (code) {
            page.autoTzNote = code === 0
                              ? (page.autoTz ? qsTr("Automatic time zone off") : qsTr("Automatic time zone on"))
                              : qsTr("Needs administrator — nothing changed");
            autoTzProbe.running = true;
            if (code === 0 && !page.autoTz)
                autoTzApply.running = true;
        }
    }

    Process {
        id: autoTzApply
        running: false
        command: ["env", page.execPath,   // TRK-3435
                  "pkexec", "nyxus-autotz", "apply", "--force", "--json"]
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
                page.autoTzNote = qsTr("Could not determine location — clock unchanged");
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
            page.track(code, qsTr("Could not read whether the clock sets itself from the internet (timedatectl did not answer)."));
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
                           : page.exitNote(code, ntpWrite.err, qsTr("Could not change network time (polkit refused)"));
            ntpProbe.running = true;
        }
    }

    // Live clock for the instrument (reads the same clock_24h / clock_seconds keys).
    property double nowMs: Date.now()
    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: page.nowMs = Date.now()
    }
    readonly property real utcOffsetH: -new Date(page.nowMs).getTimezoneOffset() / 60

    // ══ SYSTEM TIME ════════════════════════════════════════════════════
    SetInstGeneric {
        label: qsTr("Clock")
        status: page.ntpFailed ? qsTr("Not readable") : (!page.ntpProbed ? qsTr("Reading") : (page.ntpOn ? qsTr("Synced") : qsTr("Manual")))
        level: !page.ntpProbed ? -1 : (page.ntpOn ? 0 : 1)
        live: page.sysTz !== "" ? page.sysTz : qsTr("timedatectl")
        readouts: [
            { label: qsTr("Time"), value: Qt.formatTime(new Date(page.nowMs), page.h24 ? (page.secs ? "HH:mm:ss" : "HH:mm") : (page.secs ? "h:mm:ss AP" : "h:mm AP")) },
            { label: qsTr("Zone"), value: page.sysTz !== "" ? page.sysTz.split("/").pop().replace(/_/g, " ") : "—" },
            { label: qsTr("Offset"), value: (page.utcOffsetH >= 0 ? "+" : "−") + Math.abs(page.utcOffsetH), unit: "h" },
            { label: qsTr("Format"), value: page.h24 ? qsTr("24 h") : qsTr("12 h") }
        ]
    }

    SetCard {
        heading: qsTr("Time zone and time")
        tone: page.tone
        note: qsTr("The whole computer's time zone and clock. The system asks for permission before it changes either.")

        SetRow {
            glyph: "\uf0ac"
            title: qsTr("Time zone")
            sub: page.autoTz
                 ? qsTr("Chosen automatically from your location")
                 : qsTr("Type part of a city or region to narrow the list")
            available: page.zones.length > 0 && !page.autoTz
            unavailableReason: page.autoTz
                ? qsTr("Automatic time zone is on, and it would undo a manual pick. Turn it off below to choose one by hand.")
                : qsTr("timedatectl did not list any time zones on this machine.")

            Row {
                spacing: Theme.s3
                SetField {
                    Layout.fillWidth: false
                    implicitWidth: 180
                    placeholder: qsTr("Search")
                    text: page.tzFilter
                    onTextChanged: page.tzFilter = text
                    visible: !page.autoTz
                }
                SetChoice {
                    id: tzChoice
                    tone: page.tone
                    segmentLimit: 0
                    options: page.zoneOptions
                    emptyText: qsTr("No match")
                    value: page.sysTz
                    enabled: !page.autoTz && !tzWrite.running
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
        }

        SetRow {
            title: qsTr("Current zone")
            sub: tzWrite.running ? qsTr("Waiting for permission…")
                 : (page.tzNote !== "" ? page.tzNote : qsTr("What the system clock uses now"))
            valueText: page.sysTz !== "" ? page.sysTz : "—"
        }

        SetRow {
            glyph: "\uf017"
            title: qsTr("Set time automatically")
            sub: page.ntpNote !== "" ? page.ntpNote
                 : qsTr("Keep this computer's clock in step with internet time servers")
            available: page.ntpProbed
            unavailableReason: qsTr("timedatectl did not answer")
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

    SetCard {
        heading: qsTr("Clock")
        tone: page.tone
        note: qsTr("The bar clock reads these keys live. No format switch lives on the clock itself.")

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s5
            Layout.rightMargin: Theme.s5
            Layout.topMargin: Theme.s4
            Layout.bottomMargin: Theme.s4
            spacing: Theme.s5

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("24-HOUR")
                reading: page.h24 ? qsTr("ON") : qsTr("OFF")
                caption: qsTr("How the Line writes the hour")
                selected: page.h24
                interactive: true
                onActivated: SettingsStore.setValue("clock_24h", !page.h24)
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("SECONDS")
                reading: page.secs ? qsTr("ON") : qsTr("OFF")
                caption: qsTr("Show the ticking second")
                selected: page.secs
                interactive: true
                onActivated: SettingsStore.setValue("clock_seconds", !page.secs)
            }
        }

        SetIceFace {
            kicker: qsTr("TIME ZONE")
            reading: page.tz === "" ? "SYS" : ""
            caption: page.tz === ""
                     ? (page.sysTz !== "" ? qsTr("Following the system (%1)").arg(page.sysTz) : qsTr("Following the system"))
                     : qsTr("Bar clock only: %1 — the system zone is %2").arg(page.tz).arg(page.sysTz || "—")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Use system")
                tone: page.tone
                enabled: page.tz !== ""
                onClicked: SettingsStore.setValue("clock_timezone", "")
            }
        }
    }

    SetCard {
        heading: qsTr("Automatic time zone")
        tone: page.tone
        note: page.autoTzHere
              ? qsTr("Opt-in. Reads location through the system location service and picks the nearest zone. Coarse near borders. While it is on, the time zone picker above is locked so the two never disagree.")
              : qsTr("nyxus-autotz is not on PATH. The clock stays whatever you set by hand.")

        SetIceFace {
            visible: page.autoTzHere
            kicker: qsTr("AUTO ZONE")
            reading: page.autoTz ? qsTr("ON") : qsTr("OFF")
            caption: page.autoTz
                     ? qsTr("Location may set the machine clock")
                     : qsTr("Nothing is reading your location")
            selected: page.autoTz
            interactive: true
            attention: autoTzWrite.running
            onActivated: autoTzWrite.running = true
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: page.autoTzHere && page.autoTz

            SetButton {
                text: qsTr("Check location now")
                tone: page.tone
                busy: autoTzApply.running
                enabled: !autoTzApply.running
                onClicked: autoTzApply.running = true
            }
        }

        SetIceFace {
            visible: page.autoTzNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.autoTzNote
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
        keys: ["clock_24h", "clock_seconds", "clock_timezone"]
    }
}
