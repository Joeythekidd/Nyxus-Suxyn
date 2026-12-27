pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Desktop widgets.
//
// WIP-140 owed this page. Prefs already reads widgets_enabled + widget_<slug>.
// The seven widgets live in Widgets.qml. Turning one off does NOT touch the bar
// clock, the calendar inside the clock popup, the Calendar app, or lock
// weather — those are separate. Owner 08-16 kept all six in the build
// (WIP-699); this page is how you hide the ones you do not use. Photos is the seventh (T-0259).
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

    // T-0259: three styles, one key (`widget_style`, WidgetStylePick.qml). Every style has the same seven widgets, switches,
    // sizes and order. The keys an older build wrote beside it (`widget_style_<slug>`, `widget_motion`) stay untouched.

    // the sticky notes out on the desktop: the file Widgets.qml keeps (where each one sits, its size and colour).
    // "Put all back" empties the list; the host watches the file and takes the windows down. The notes' words
    // are in sticky.txt and are not touched.
    property int deskCount: 0
    property string deskNames: ""
    // T-0244: a file that CANNOT be read is not "no notes". Missing is a real None
    // (nothing was ever dragged out); unreadable or damaged says so instead of 0.
    property bool deskFail: false
    onReshown: deskFile.reload()
    function deskLost() { page.deskFail = true; page.deskCount = 0; page.deskNames = ""; }
    FileView {
        id: deskFile
        path: Quickshell.env("HOME") + "/.local/state/nyxus/sticky-desk.json"
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: deskFile.reload()
        onLoaded: page.readDesk()
        onLoadFailed: function (error) {
            if (error === FileViewError.FileNotFound) {
                page.deskFail = false;
                page.deskCount = 0;
                page.deskNames = "";
            } else {
                page.deskLost();
            }
        }
    }
    // nyxus_safe.py saves it: a file that can not be read is not written over
    Process {
        id: putBack
        property string answer: ""
        command: ["python3", Quickshell.shellPath("nyxus_safe.py"), "save", deskFile.path]
        stdinEnabled: true
        stdout: StdioCollector { id: putBackOut; onStreamFinished: putBack.answer = putBackOut.text }
        onStarted: { putBack.write(JSON.stringify({ text: "{\n \"notes\": []\n}\n", json: true, loaded: true })); putBack.stdinEnabled = false; }
        onRunningChanged: {
            if (putBack.running) return;
            var j = {};
            try { j = JSON.parse(putBack.answer) || {}; } catch (e) { }
            putBack.answer = "";
            putBack.stdinEnabled = true;
            page.track(j.ok ? 0 : 1, qsTr("The notes could not be put back: %1 can not be read or saved.").arg(deskFile.path));
        }
    }
    function readDesk() {
        var n = 0, names = [];
        try {
            // an empty file, `null` or a list is no record of the desk, so it is not "None" either
            var j = JSON.parse(deskFile.text());
            if (j === null || typeof j !== "object" || Array.isArray(j) || (j.notes !== undefined && !Array.isArray(j.notes))) { page.deskLost(); return; }
            var a = j.notes || [];
            for (var i = 0; i < a.length; i++) if (a[i] && a[i].name) { n++; names.push(String(a[i].name)); }
            page.deskFail = false;
        } catch (e) {
            page.deskLost();            // a damaged file is not an empty desk
            return;
        }
        page.deskCount = n;
        page.deskNames = names.join(", ");
    }

    // how many of the seven are on (the same keys and defaults as the switches below)
    readonly property int onCount: (SettingsStore.boolValue("widget_clock", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_vitals", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_sticky", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_calendar", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_weather", true) ? 1 : 0)
        + (SettingsStore.boolValue("widget_nowplaying", false) ? 1 : 0)
        + (SettingsStore.boolValue("widget_photos", true) ? 1 : 0)

    // Redesign 2026-11-28: the summary row ("One column at the right of the screen", a monitor
    // glyph and an "On" chip) said again what the master switch right under it says. The master
    // switch row is now the page's first, summary row.
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "widgets"
            title: !page.master ? qsTr("Widgets are off") : page.deskFail ? (page.onCount === 1 ? qsTr("1 widget in the column") : qsTr("%1 widgets in the column").arg(page.onCount)) : page.onCount + page.deskCount === 1 ? qsTr("1 widget on the desktop") : qsTr("%1 widgets on the desktop").arg(page.onCount + page.deskCount)
            status: page.master ? qsTr("On") : qsTr("Off"); statusTone: page.master ? "ok" : "dim"
            sub: page.deskFail ? qsTr("The placed notes' file could not be read, so they are not counted here") : page.deskNames !== "" ? page.deskNames : qsTr("The column on the right, and notes you place anywhere")
            reads: [
                { label: qsTr("In the column"), value: String(page.onCount), note: page.master ? qsTr("on the right edge") : qsTr("waiting until it is on") },
                page.deskFail ? { label: qsTr("Placed"), value: "—", note: qsTr("could not be read") }
                              : { label: qsTr("Placed"), value: String(page.deskCount), note: page.deskCount === 0 ? qsTr("drag one off the Sticky note") : qsTr("anywhere you like") } ]
            SetButton { text: page.master ? qsTr("Hide all widgets") : qsTr("Show widgets"); primary: !page.master; icon: "widget"; onClicked: SettingsStore.setValue("widgets_enabled", !page.master) }
            SetButton { text: qsTr("Appearance"); icon: "brush"; onClicked: Bus.openSettings("appearance") }
        }
    }
    SetCard {
        heading: qsTr("Desktop widgets")
        tone: page.tone
        // Redesign build phase: the widgets are ONE column now (the approved widget stream), not
        // chips dragged anywhere on a grid.
        note: qsTr("Turning this off hides every widget below. The widgets sit in one column at the right of the screen: drag one up or down to reorder it, or use its right-click menu. The taskbar clock is separate.")

        SetRow {
            icon: "widget"
            minH: 70
            title: qsTr("Desktop widgets")
            sub: page.master
                 ? qsTr("%1 of 7 on · one column at the right of the screen").arg(page.onCount)
                 : qsTr("All seven are hidden · the taskbar clock stays")
            SetSwitch { key: "widgets_enabled"; defaultValue: true; tone: page.tone }
        }
        // P1-T10: read by WidgetColumn.qml (`autoFade`)
        SetRow {
            icon: "widget"
            title: qsTr("Fade away when idle")
            sub: qsTr("Out of sight when not in use · back when the pointer returns")
            SetSwitch { key: "widgets_auto_fade"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Style")
        tone: page.tone
        note: qsTr("How the widgets are drawn. Every style has the same widgets, sizes and order, so you can change it whenever you like.")
        WidgetStylePick { Layout.fillWidth: true; Layout.margins: Theme.s5; live: page.master }
    }

    // THE GALLERY (2026-12-02): every widget as a tile with a preview, its size and Add / Remove. The same
    // `widget_<slug>` switches and `widget_size_<slug>` keys the right-click menu uses; this replaces the
    // plain list of switches.
    SetCard {
        heading: qsTr("Add widgets")
        tone: page.tone
        bare: true
        note: qsTr("Add or remove a widget, and pick how big it is: Small, Medium (as it has always been) or Large. The same size is in each widget's right-click menu. Now Playing is off to start with and hides itself when nothing is playing.")

        GridLayout {
            Layout.fillWidth: true
            columns: width >= 700 ? 3 : (width >= 460 ? 2 : 1)
            columnSpacing: Theme.s5
            rowSpacing: Theme.s5
            Repeater {
                model: [
                    { slug: "clock", title: qsTr("Clock"), sub: qsTr("A big clock with the date, the world clock and what rings next"), on: true },
                    { slug: "vitals", title: qsTr("Vitals"), sub: qsTr("Processor, graphics, memory, temperatures and the busiest programs"), on: true },
                    { slug: "sticky", title: qsTr("Sticky note"), sub: qsTr("A short list on the wallpaper. Drag a note off it onto the desktop."), on: true },
                    { slug: "calendar", title: qsTr("Calendar"), sub: qsTr("The month, today's schedule and what is coming up"), on: true },
                    { slug: "weather", title: qsTr("Weather"), sub: qsTr("Now, the next 24 hours, ten days and official alerts"), on: true },
                    { slug: "nowplaying", title: qsTr("Now Playing"), sub: qsTr("Play, pause and skip, the queue and the lyric line"), on: false },
                    { slug: "photos", title: qsTr("Photos"), sub: qsTr("One of your own pictures a day, with its place and date"), on: true }
                ]
                delegate: WidgetGalleryTile {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    slug: modelData.slug
                    title: modelData.title
                    sub: modelData.sub
                    defaultOn: modelData.on
                    master: page.master
                    tone: page.tone
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Notes on the desktop")
        tone: page.tone
        // the notes that were dragged off the Sticky pad and sit on the desktop (2026-12-01)
        SetRow {
            icon: "layers"
            title: qsTr("Notes on the desktop")
            sub: page.deskFail ? qsTr("Their file could not be read. The notes may still be out; putting them back would write over it, so that waits.")
                 : page.deskCount === 0 ? qsTr("None. Drag a note off the Sticky widget and it stays where you drop it.")
                 : (page.deskCount === 1 ? qsTr("1 note is out: %1").arg(page.deskNames) : qsTr("%1 notes are out: %2").arg(page.deskCount).arg(page.deskNames))
            available: page.master
            unavailableReason: qsTr("Turn on Desktop widgets first")
            chip: page.deskFail ? qsTr("Not read") : ""
            chipTone: "warn"
            SetButton {
                text: qsTr("Put all back")
                enabled: page.deskCount > 0 && !page.deskFail      // never write over a file nobody could read
                onClicked: putBack.running = true     // the notes go back on the pad; their words are not touched
            }
        }
    }

    // clock-dial-1211: the Clock widget's face. The same two choices are in the Clock card's right-click menu.
    SetCard {
        visible: Theme.analogClock
        heading: qsTr("Clock face")
        tone: page.tone
        note: qsTr("The clock widget as a round watch with hands, or as digital numerals. The watch shows the date at 3, day and night with today's daylight at 9 and the moon's phase at 6. The seconds hand rests when Reduce motion is on.")
        SetRow {
            icon: "clock"
            title: qsTr("Face")
            sub: qsTr("Analog watch or digital numerals")
            SetChoice {
                key: "widget_clock_face"
                defaultValue: "analog"
                options: [{ value: "analog", label: qsTr("Analog") },
                          { value: "digital", label: qsTr("Digital") }]
                tone: page.tone
            }
        }
        SetRow {
            icon: "refresh"
            title: qsTr("Seconds hand")
            sub: qsTr("Beat (8 a second), sweep, tick or hidden")
            SetChoice {
                key: "widget_clock_seconds"
                defaultValue: "beat"
                options: [{ value: "beat", label: qsTr("Beat") },
                          { value: "sweep", label: qsTr("Sweep") },
                          { value: "tick", label: qsTr("Tick") },
                          { value: "off", label: qsTr("Hidden") }]
                tone: page.tone
            }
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
            visible: !Theme.mxBleed      // Black from the glass has one set of colours; "Glacier" is not the look on screen
            title: qsTr("Colours")
            sub: qsTr("Follows the look chosen in Appearance")
            valueText: Theme.lookMagma ? qsTr("Ember") : qsTr("Glacier")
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
        keys: ["widgets_enabled", "widgets_auto_fade", "widget_clock", "widget_vitals", "widget_sticky",
               "widget_calendar", "widget_weather", "widget_nowplaying", "widget_photos", "widget_style",
               "widget_clock_face", "widget_clock_seconds", "widget_size_clock", "widget_size_vitals", "widget_size_sticky", "widget_size_calendar", "widget_size_weather", "widget_size_nowplaying", "widget_size_photos",
               "calendar_days_of_note", "widget_weather_alerts", "widget_note_show_done", "widget_order"]
    }
}
