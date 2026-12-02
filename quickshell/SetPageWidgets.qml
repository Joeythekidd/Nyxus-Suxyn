pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Desktop widgets.
//
// WIP-140 owed this page. Prefs already reads widgets_enabled + widget_<slug>.
// The six chips live in Widgets.qml. Turning one off does NOT touch the bar
// clock, the calendar inside the clock popup, the Calendar app, or lock
// weather — those are separate. Owner 08-16 kept all six in the build
// (WIP-699); this page is how you hide the ones you do not use.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Desktop widgets")
    blurb: qsTr("Small widgets on the wallpaper. None of them is the bar clock.")

    readonly property bool master: SettingsStore.boolValue("widgets_enabled", true)

    // The style gallery (six themed faces, per-widget styles, ambient motion) is not offered any more:
    // the approved widget column has one look. Its keys (`widget_style`, `widget_style_<slug>`,
    // `widget_motion`) stay in settings.json untouched; the removed tile code is kept in the build
    // scratch (work/copy/SetPageWidgets.styletiles.removed.txt) and in git history.

    // the sticky notes out on the desktop: the file Widgets.qml keeps (where each one sits, its size and colour).
    // "Put all back" empties the list; the host watches the file and takes the windows down. The notes' words
    // are in sticky.txt and are not touched.
    property int deskCount: 0
    property string deskNames: ""
    FileView {
        id: deskFile
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky-desk.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: deskFile.reload()
        onLoaded: page.readDesk()
        onLoadFailed: { page.deskCount = 0; page.deskNames = ""; }
    }
    function readDesk() {
        var n = 0, names = [];
        try {
            var j = JSON.parse(deskFile.text() || "{}"), a = j && Array.isArray(j.notes) ? j.notes : [];
            for (var i = 0; i < a.length; i++) if (a[i] && a[i].name) { n++; names.push(String(a[i].name)); }
        } catch (e) { n = 0; names = []; }
        page.deskCount = n;
        page.deskNames = names.join(", ");
    }

    // how many of the six are on (the same keys and defaults as the switches below)
    readonly property int onCount: (SettingsStore.boolValue("widget_clock", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_vitals", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_sticky", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_calendar", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_weather", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_nowplaying", false) ? 1 : 0)

    // Redesign 2026-11-28: the summary row ("One column at the right of the screen", a monitor
    // glyph and an "On" chip) said again what the master switch right under it says. The master
    // switch row is now the page's first, summary row.
    SetCard {
        heading: qsTr("Desktop widgets")
        tone: page.tone
        // Redesign build phase: the widgets are ONE column now (the approved widget stream), not
        // chips dragged anywhere on a grid; the style gallery, per-widget styles and ambient motion
        // belonged to the themed faces, which are no longer drawn, so their rows are gone from here
        // (their keys stay in settings.json untouched).
        note: qsTr("Turning this off hides every widget below. The widgets sit in one column at the right of the screen: drag one up or down to reorder it, or use its right-click menu. The taskbar clock is separate.")

        SetRow {
            icon: "widget"
            minH: 70
            title: qsTr("Desktop widgets")
            sub: page.master
                 ? qsTr("%1 of 6 on · one column at the right of the screen").arg(page.onCount)
                 : qsTr("All six are hidden · the taskbar clock stays")
            SetSwitch { key: "widgets_enabled"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Which widgets")
        tone: page.tone
        note: qsTr("The first five are on to start with. Now Playing is off to start with and hides itself when nothing is playing.")

        SetRow {
            icon: "clock"
            title: qsTr("Clock")
            sub: qsTr("A big clock on the wallpaper · not the taskbar clock")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_clock"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "gauge"
            title: qsTr("Vitals")
            sub: qsTr("Processor, graphics, memory and temperatures")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_vitals"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "note"
            title: qsTr("Sticky note")
            sub: qsTr("A short list on the wallpaper · drag a note off it onto the desktop")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_sticky"; defaultValue: true; tone: page.tone }
        }
        // the notes that were dragged off the Sticky pad and sit on the desktop (2026-12-01)
        SetRow {
            icon: "layers"
            title: qsTr("Notes on the desktop")
            sub: page.deskCount === 0 ? qsTr("None. Drag a note off the Sticky widget and it stays where you drop it.")
                 : (page.deskCount === 1 ? qsTr("1 note is out: %1").arg(page.deskNames) : qsTr("%1 notes are out: %2").arg(page.deskCount).arg(page.deskNames))
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetButton {
                text: qsTr("Put all back")
                enabled: page.deskCount > 0
                onClicked: deskFile.setText("{\n \"notes\": []\n}\n")     // the notes go back on the pad; their words are not touched
            }
        }
        SetRow {
            icon: "cal"
            title: qsTr("Calendar")
            sub: qsTr("A glimpse of the month · not the Calendar app")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_calendar"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "cloud"
            title: qsTr("Weather")
            sub: qsTr("Now, the next 24 hours, ten days and official alerts")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_weather"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "music"
            title: qsTr("Now Playing")
            sub: qsTr("Play, pause and skip for the current track")
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            SetSwitch { key: "widget_nowplaying"; defaultValue: false; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Calendar, weather and note")
        tone: page.tone
        note: qsTr("What the calendar, weather and note widgets show. Days of note also show in the clock popup and the side panel. The weather place is the one set in the Weather app.")

        SetRow {
            icon: "star"
            title: qsTr("Days of note")
            sub: qsTr("Holidays, clock changes and seasons")
            SetChoice {
                key: "calendar_days_of_note"
                defaultValue: "all"
                options: [{ value: "all", label: qsTr("All") },
                          { value: "holidays", label: qsTr("Holidays") },
                          { value: "none", label: qsTr("Off") }]
                tone: page.tone
            }
        }
        SetRow {
            icon: "brush"
            title: qsTr("Colours")
            sub: qsTr("Follows the look chosen in Appearance")
            valueText: Theme.lookMagma ? qsTr("Magma") : qsTr("Glacier")
        }
        SetRow {
            icon: "warn"
            title: qsTr("Weather alerts")
            sub: qsTr("Official US warnings and watches for your place")
            SetSwitch { key: "widget_weather_alerts"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "check-circle"
            title: qsTr("Finished notes")
            sub: qsTr("Keep ticked items on the note until you clear them")
            SetSwitch { key: "widget_note_show_done"; defaultValue: true; tone: page.tone }
        }
    }

    SetResetRow {
        what: qsTr("Desktop widgets")
        keys: ["widgets_enabled", "widget_clock", "widget_vitals", "widget_sticky",
               "widget_calendar", "widget_weather", "widget_nowplaying",
               "calendar_days_of_note", "widget_weather_alerts", "widget_note_show_done", "widget_order"]
    }
}
