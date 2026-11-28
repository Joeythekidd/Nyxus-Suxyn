pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Weather. Units write weather.json through weather-io.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Weather")
    blurb: qsTr("Units, the sky picture and how often the weather updates.")

    property string units: "imperial"
    property bool pendingUnits: false
    property bool failedUnits: false

    function io() { return Quickshell.shellPath("weather-io.py"); }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        show.running = true;
    }

    Component.onCompleted: show.running = true

    Process {
        id: show
        running: false
        command: ["python3", page.io(), "show"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.units = j.units || "imperial";
                    page.pendingUnits = false;
                    page.failedUnits = false;
                } catch (e) { page.failedUnits = true; }
            }
        }
        onExited: function (code) { page.track(code, qsTr("Could not read the weather settings.")); }
    }

    Process {
        id: setUnits
        running: false
        command: ["python3", page.io(), "units"]
        onExited: function (code) {
            if (code !== 0)
                page.failedUnits = true;
            show.running = true;
        }
    }

    SetInstGeneric {
        label: qsTr("Weather")
        status: page.failedUnits ? qsTr("Unreadable") : (page.pendingUnits ? qsTr("Updating") : qsTr("Ready"))
        level: page.failedUnits ? 1 : 0
        live: qsTr("weather")
        readouts: [
            { label: qsTr("Units"), value: page.units === "imperial" ? "°F" : "°C" },
            { label: qsTr("Wind"), value: page.units === "imperial" ? "mph" : "km/h" },
            { label: qsTr("Refresh"), value: String(SettingsStore.value("app_weather_refresh_mins", 60)), unit: "min" },
            { label: qsTr("Sky picture"), value: SettingsStore.value("app_weather_live_sky", true) ? qsTr("On") : qsTr("Off") }
        ]
    }

    SetCard {
        heading: qsTr("Weather")
        tone: page.tone
        SetRow {
            title: qsTr("Units")
            sub: page.units === "imperial" ? qsTr("Fahrenheit and mph") : qsTr("Celsius and km/h")
            valueText: page.units === "imperial" ? "°F" : "°C"
            SetSwitch {
                checked: page.units === "imperial"
                pending: page.pendingUnits
                failed: page.failedUnits
                onToggled: {
                    page.pendingUnits = true;
                    page.failedUnits = false;
                    setUnits.running = false;
                    setUnits.running = true;
                }
            }
        }
        SetRow {
            title: qsTr("Sky picture")
            sub: qsTr("Show the moving sky behind the forecast")
            SetSwitch { key: "app_weather_live_sky"; defaultValue: true }
        }
        SetRow {
            title: qsTr("Refresh every")
            sub: qsTr("How often the weather updates, in minutes")
            SetSlider {
                key: "app_weather_refresh_mins"
                defaultValue: 60
                from: 10; to: 360; snap: 10
            }
        }
    }

    SetResetRow {
        what: qsTr("Weather")
        keys: ["app_weather_live_sky", "app_weather_refresh_mins"]
    }
}
