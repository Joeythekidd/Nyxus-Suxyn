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
    property string forgotNote: ""
    readonly property var barApps: WinDeco.apps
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
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "windows"
            title: page.versionShort !== "—" ? qsTr("Hyprland %1").arg(page.versionShort) : qsTr("Hyprland")
            status: page.version !== "" ? qsTr("Running") : page.versionFailed ? qsTr("Not reporting") : qsTr("Reading"); statusTone: page.version !== "" ? "ok" : "dim"
            sub: page.versionFailed && page.version === "" ? qsTr("The window manager is not answering; its settings still save") : qsTr("It places your windows. Tiling is a keyboard shortcut, not the default.")
            note: page.lastNote
            reads: [
                { label: qsTr("Snapping"), value: SettingsStore.boolValue("win_snap_drag", true) ? qsTr("On") : qsTr("Off"), note: SettingsStore.boolValue("win_snap_drag", true) ? qsTr("drag to an edge") : qsTr("windows go anywhere") },
                { label: qsTr("Title bars"), value: !WinDeco.on ? qsTr("Off") : String(WinDeco.count), unit: !WinDeco.on ? "" : WinDeco.count === 1 ? qsTr("window") : qsTr("windows"), note: !WinDeco.supported ? qsTr("not with this Hyprland") : WinDeco.on ? qsTr("with the desktop's own") : qsTr("apps draw their own") },
                { label: qsTr("Frost"), value: page.frostOn ? String(Math.round(page.frostStrength * 100)) : qsTr("Off"), unit: page.frostOn ? "%" : "", frac: page.frostOn ? page.frostStrength : -1, note: page.frostOn ? qsTr("behind unfocused windows") : qsTr("every window stays clear") } ]
            SetButton { text: qsTr("Reload"); icon: "refresh"; busy: reload.running; onClicked: reload.running = true }
            SetButton { text: qsTr("Rooms"); icon: "grid"; onClicked: Bus.openSettings("station") }
            SetButton { text: qsTr("Display"); icon: "display"; onClicked: Bus.openSettings("display") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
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
        } }

    // ── SWITCHING, SNAPPING, REMEMBERING (audit batch 3, 2026-12-02) ────
    // The window switcher (AltTab.qml), edge snapping and layouts (WinCtl / SnapLayouts), and the per-app
    // window positions (WinCtl). Every behaviour that was added has its switch here.
    SetCard {
        heading: qsTr("Switching windows")
        tone: page.tone
        note: qsTr("Hold Alt and tap Tab. Alt+` steps through the windows of the app you are in; Ctrl+Alt+Tab keeps the switcher open.")

        SetRow {
            icon: "win"
            title: qsTr("Window switcher")
            sub: SettingsStore.boolValue("alttab_on", true)
                 ? qsTr("On · Alt+Tab shows every open window, most recent first")
                 : qsTr("Off · Alt+Tab steps to the next window without showing them")
            SetSwitch { key: "alttab_on"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "eye"
            title: qsTr("Live window pictures")
            sub: qsTr("Each card shows the window itself; off shows the app's icon")
            available: SettingsStore.boolValue("alttab_on", true)
            unavailableReason: qsTr("Turn on the window switcher first")
            SetSwitch { key: "alttab_thumbs"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "layers"
            title: qsTr("Windows from every desktop")
            sub: SettingsStore.boolValue("alttab_all_desktops", true)
                 ? qsTr("On · this desktop first, then the others and minimised windows")
                 : qsTr("Off · only the windows on the desktop you are on")
            available: SettingsStore.boolValue("alttab_on", true)
            unavailableReason: qsTr("Turn on the window switcher first")
            SetSwitch { key: "alttab_all_desktops"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Snapping")
        tone: page.tone
        note: qsTr("Super+Left / Right for halves, Super+Up to maximise, Super+Down to bring a window back. Corners make quarters.")

        SetRow {
            icon: "win"
            title: qsTr("Snap windows at the screen edge")
            sub: WinCtl.snapDragOn
                 ? qsTr("On · drag a window to the left or right edge for half, a corner for a quarter, the top to maximise")
                 : qsTr("Off · dragging to an edge only moves the window")
            SetSwitch { key: "win_snap_drag"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "layers"
            title: qsTr("Snap layouts on the maximise button")
            sub: qsTr("Rest the pointer on a window's maximise button to pick a layout")
            SetSwitch { key: "win_snap_layouts"; defaultValue: true; tone: page.tone }
        }
    }

    // ── TITLE BARS (2026-12-04, win-titlebar) ────────────────────────────
    // A program that draws no title bar of its own (the Terminal, players, most Qt and X11 programs) gets a
    // Nyxus one. The rows under the switch are the apps that are open now, plus every app you have set.
    SetCard {
        heading: qsTr("Title bars")
        tone: page.tone
        note: qsTr("A program with no title bar of its own gets a Nyxus one: drag it to move, double-click to maximise, right-click for the window menu. Programs that draw their own are left alone.")

        SetRow {
            icon: "win"
            title: qsTr("Give bare windows a title bar")
            available: WinDeco.supported
            unavailableReason: qsTr("Not on this Hyprland version yet (0.57 needs its own move commands)")
            sub: WinDeco.on
                 ? (WinDeco.count === 1 ? qsTr("On · 1 window is wearing one now")
                                        : qsTr("On · %1 windows are wearing one now").arg(WinDeco.count))
                 : qsTr("Off · a window with no title bar is moved with Super+drag and closed with Alt+F4")
            SetSwitch { key: "win_bars"; defaultValue: true; tone: page.tone }
        }
        Repeater {
            model: page.barApps
            delegate: SetRow {
                id: appRow
                required property var modelData
                available: WinDeco.on
                unavailableReason: qsTr("Turn on title bars first")
                title: appRow.modelData.name
                sub: appRow.modelData.why
                lead: SetAppIcon { icon: appRow.modelData.icon; name: appRow.modelData.name; size: Theme.s9 }
                SetChoice {
                    tone: page.tone
                    segmentLimit: 3
                    defaultValue: appRow.modelData.mode
                    options: [
                        { value: "auto", label: qsTr("Automatic") },
                        { value: "always", label: qsTr("Always") },
                        { value: "never", label: qsTr("Never") }
                    ]
                    onChosen: function (v) { WinDeco.setMode(appRow.modelData.cls, v); }
                }
            }
        }
        SetRow {
            available: WinDeco.on && page.barApps.length === 0
            icon: "info"
            title: qsTr("No other apps are open")
            sub: qsTr("Open a program and it is listed here, with what was decided for it and why")
        }
    }

    SetCard {
        heading: qsTr("Window positions")
        tone: page.tone
        note: qsTr("Positions are kept per app and per screen. Windows that are too small to be an app's main window are left alone.")

        SetRow {
            icon: "refresh"
            title: qsTr("Reopen windows where they were")
            sub: WinCtl.rememberOn
                 ? (WinCtl.rememberedCount === 1 ? qsTr("On · 1 app remembered")
                                                 : qsTr("On · %1 apps remembered").arg(WinCtl.rememberedCount))
                 : qsTr("Off · every window opens in the middle of the screen")
            SetSwitch { key: "win_remember"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "trash"
            title: qsTr("Forget remembered positions")
            sub: page.forgotNote !== "" ? page.forgotNote : qsTr("Every app opens in the middle again until you move it")
            available: WinCtl.rememberedCount > 0
            unavailableReason: qsTr("Nothing is remembered yet")
            SetButton {
                text: qsTr("Forget")
                tone: page.tone
                onClicked: { WinCtl.forgetAll(); page.forgotNote = qsTr("Forgotten just now"); }
            }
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
        keys: ["frost_enabled", "frost_strength", "alttab_on", "alttab_thumbs", "alttab_all_desktops",
               "win_snap_drag", "win_snap_layouts", "win_remember",
               "win_bars", "win_bars_always", "win_bars_never"]
    }
}
