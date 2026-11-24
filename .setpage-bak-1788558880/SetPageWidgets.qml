pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Desktop widgets.
//
// WIP-140 owed this page. Prefs already reads widgets_enabled + widget_<slug>.
// The six chips live in Widgets.qml. Turning one off does NOT touch the bar
// clock, the calendar inside the clock popup, the Calendar app, or lock
// weather — those are separate. Owner 08-16 kept all six in the build
// (WIP-699); this page is how you hide the ones you do not use.
import Quickshell
import QtQuick

SetPage {
    id: page
    property var entry: null
    title: qsTr("Desktop widgets")
    blurb: qsTr("Chips on the wallpaper. None of them is the bar clock.")

    readonly property bool master: SettingsStore.boolValue("widgets_enabled", true)
    readonly property bool clockOn: SettingsStore.boolValue("widget_clock", true)
    readonly property bool vitalsOn: SettingsStore.boolValue("widget_vitals", true)
    readonly property bool stickyOn: SettingsStore.boolValue("widget_sticky", true)
    readonly property bool calendarOn: SettingsStore.boolValue("widget_calendar", true)
    readonly property bool weatherOn: SettingsStore.boolValue("widget_weather", true)
    readonly property bool playingOn: SettingsStore.boolValue("widget_nowplaying", false)

    function flip(key, now) {
        SettingsStore.setValue(key, !now);
    }

    SetCard {
        heading: qsTr("On the desktop")
        tone: page.tone
        note: qsTr("Master off hides every chip and stops their timers. The Line, Start, and the lock screen keep their own clock, calendar, and weather.")

        SetIceFace {
            kicker: qsTr("DESKTOP WIDGETS")
            reading: page.master ? qsTr("ON") : qsTr("OFF")
            caption: page.master
                     ? "Chips can show on the wallpaper"
                     : "All six hidden — bar clock stays"
            selected: page.master
            interactive: true
            onActivated: page.flip("widgets_enabled", page.master)
        }
    }

    SetCard {
        heading: qsTr("Which chips")
        tone: page.tone
        note: qsTr("The five chips ship on. Now Playing is optional and hides itself when nothing is playing.")

        SetIceFace {
            kicker: qsTr("CLOCK")
            reading: page.clockOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Big time on the wallpaper — not the Line clock")
            selected: page.clockOn
            interactive: true
            onActivated: page.flip("widget_clock", page.clockOn)
        }
        SetIceFace {
            kicker: qsTr("VITALS")
            reading: page.vitalsOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Battery and volume — the flyout still has them")
            selected: page.vitalsOn
            interactive: true
            onActivated: page.flip("widget_vitals", page.vitalsOn)
        }
        SetIceFace {
            kicker: qsTr("STICKY")
            reading: page.stickyOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Scratch note on the wallpaper")
            selected: page.stickyOn
            interactive: true
            onActivated: page.flip("widget_sticky", page.stickyOn)
        }
        SetIceFace {
            kicker: qsTr("CALENDAR")
            reading: page.calendarOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Month peek — not the Calendar app, not the clock popup")
            selected: page.calendarOn
            interactive: true
            onActivated: page.flip("widget_calendar", page.calendarOn)
        }
        SetIceFace {
            kicker: qsTr("WEATHER")
            reading: page.weatherOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Reads the lock-screen cache. Does not fetch")
            selected: page.weatherOn
            interactive: true
            onActivated: page.flip("widget_weather", page.weatherOn)
        }
        SetIceFace {
            kicker: qsTr("NOW PLAYING")
            reading: page.playingOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Transport card — the Line dial still flips when a track loads")
            selected: page.playingOn
            interactive: true
            onActivated: page.flip("widget_nowplaying", page.playingOn)
        }
    }
}
