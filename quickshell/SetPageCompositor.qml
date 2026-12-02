pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Windowing.
// Deep-link key `compositor` (Bar context menu). Reload is hyprctl in this
// window. Floating-by-default is a HANDOFF decision, not a dead toggle.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Windowing")
    blurb: qsTr("How windows behave: floating by default, snapping at the screen edge.")

    property string version: ""
    property string lastNote: ""
    property bool versionFailed: false

    // Read through SettingsStore, the same writer the rows below call, so the
    // page can never show a state the file does not hold. Prefs.qml exposes
    // the same two keys to the panes themselves; the defaults must agree with
    // its adapter block, or the page shows one thing and the shell draws
    // another — the defect the lock screen's earth cost the owner two trips
    // to find.
    readonly property bool frostOn: SettingsStore.boolValue("frost_enabled", false)
    readonly property real frostStrength: SettingsStore.numberValue("frost_strength", 0.5)

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        ver.running = true;
    }

    Component.onCompleted: ver.running = true

    Process {
        id: ver
        running: false
        command: ["hyprctl", "version"]
        stdout: StdioCollector {
            onStreamFinished: {
                var line = String(this.text).split("\n")[0] || "";
                page.version = line.trim();
            }
        }
        // said on the Version row itself (it was a loose amber line over the page)
        // an empty answer counts as no answer (a tool that exits 0 and says nothing)
        onExited: function (code) { page.versionFailed = code !== 0 || page.version === ""; }
    }

    Process {
        id: reload
        running: false
        command: ["hyprctl", "reload"]
        onExited: function (code) {
            page.lastNote = code === 0 ? qsTr("Reloaded · your windows stayed open") : qsTr("The reload did not run");
        }
    }

    readonly property string versionShort: {
        var m = String(page.version).match(/(\d+\.\d+(?:\.\d+)?)/);
        return m ? m[1] : "—";
    }

    // DIRECTION A (Settings batch 1, 2026-11-28): the summary row said "Hyprland" over a section
    // also called Hyprland, with the version and the blur state again; the running state is now the
    // section's chip and every figure is on its own row. The version row wears the window glyph (the
    // info glyph drew in amber ink, off the family).
    SetCard {
        heading: qsTr("Hyprland")
        summary: page.version !== "" ? qsTr("Running") : (page.versionFailed ? qsTr("Not reporting") : "")
        summaryTone: page.version !== "" ? "ok" : "dim"
        tone: page.tone
        note: qsTr("Tiling is a keyboard shortcut, not the default. This page covers only the basics of Hyprland.")

        SetRow {
            icon: "win"
            title: qsTr("Version")
            sub: page.versionFailed && page.version === "" ? qsTr("Could not read it · the window manager is not answering")
                                                           : qsTr("The window manager this desktop runs on")
            // the short form ("Hyprland 0.57.2"); the build's branch and commit ran off the card
            valueText: page.version !== "" ? String(page.version).split(" built")[0] : ""
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Reload settings")
            sub: page.lastNote !== "" ? page.lastNote
                                      : qsTr("Applies changes without closing your windows")

            SetButton {
                text: qsTr("Reload")
                tone: page.tone
                busy: reload.running
                onClicked: reload.running = true
            }
        }

        SetRow {
            icon: "display"
            title: qsTr("Display")
            sub: qsTr("Resolution, scale and Night light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
    }

    // ── THE FROST ────────────────────────────────────────────────────────
    // The owner's ask, in his words: "blurred out so you couldn't read or see
    // what was on a window … you see the outlines of stuff but its blurred
    // out." Frost.qml's header carries why this cannot be a compositor
    // setting and has to be a layer surface.
    SetCard {
        heading: qsTr("Unfocused windows")
        tone: page.tone
        note: qsTr("Blur uses the graphics chip and is off until you switch it on.")

        SetRow {
            icon: "eye-off"
            title: qsTr("Blur unfocused windows")
            sub: page.frostOn
                 ? qsTr("On · text in other windows is hidden, the focused one stays sharp")
                 : qsTr("Off · every window stays sharp")

            SetSwitch {
                key: "frost_enabled"
                defaultValue: false
                tone: page.tone
            }
        }

        // Strength is the pane's own TINT, not the blur radius — the radius is
        // a compositor global and cannot be varied per layer surface, so this
        // is the one part of the effect a setting can actually move. Three
        // stops rather than a slider, matching how Appearance offers the
        // control paint's drift: a slider on an effect you cannot see change
        // until you click away from the window is a control nobody can aim.
        SetRow {
            icon: "layers"
            title: qsTr("Blur strength")
            sub: qsTr("Plain blur, or blur with a little shade")
            available: page.frostOn
            unavailableReason: qsTr("Turn on Blur unfocused windows first")

            SetChoice {
                key: "frost_strength"
                defaultValue: 0.5
                tone: page.tone
                segmentLimit: 3
                options: [
                    { value: 0.0, label: qsTr("Light") },
                    { value: 0.5, label: qsTr("Medium") },
                    { value: 1.0, label: qsTr("Heavy") }
                ]
            }
        }
    }

    // TRK-1261 — the page's Reset button clears exactly the keys it owns, and
    // a key missing from this list is a key Reset silently leaves behind.
    // This page had no reset row until the frost gave it its first two
    // persisted settings.
    SetResetRow {
        what: qsTr("Windowing")
        keys: ["frost_enabled", "frost_strength"]
    }
}
