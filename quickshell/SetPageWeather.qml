pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Weather. Units write weather.json through weather-io.
import Quickshell
import Quickshell.Io
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Weather")
    blurb: qsTr("Your location, units, the sky picture and how often the weather updates.")

    // "Use my location": weather-io.py keeps a first entry in the places list that follows this computer.
    property var hereInfo: ({})
    property bool hereBusy: false
    property string hereError: ""
    readonly property bool hereOn: page.hereInfo.on === true
    readonly property string hereTown: (page.hereInfo.name || "") + (page.hereInfo.admin ? ", " + page.hereInfo.admin : "")

    property string units: "imperial"
    property bool pendingUnits: false
    property bool failedUnits: false
    property bool probedUnits: false

    function io() { return Quickshell.shellPath("weather-io.py"); }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        show.running = true;
        hereRead.running = true;
    }

    Component.onCompleted: { show.running = true; hereRead.running = true; }

    Process {
        id: hereRead
        running: false
        command: ["python3", page.io(), "here", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.hereInfo = JSON.parse(String(this.text)).here || ({}); } catch (e) { }
            }
        }
    }
    Process {
        id: hereSet
        property bool want: true
        running: false
        command: ["python3", page.io(), "here", hereSet.want ? "on" : "off", "--no-alerts"].concat(hereSet.want ? ["--allow"] : [])
        stdout: StdioCollector {
            onStreamFinished: {
                page.hereBusy = false;
                try {
                    var j = JSON.parse(String(this.text));
                    if (j.here) page.hereInfo = j.here;
                    page.hereError = j.ok === false ? (j.error || qsTr("Your location could not be found.")) : "";
                } catch (e) { page.hereError = qsTr("Your location could not be found."); }
                hereRead.running = true;
            }
        }
    }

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
        // batch 5: a failed read is said on the summary row and on Units (it was a floating amber
        // line above the first section, outside every row)
        onExited: function (code) { page.probedUnits = true; if (code !== 0) page.failedUnits = true; }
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
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "weather"
        heroTitle: !page.probedUnits ? qsTr("Reading the weather settings") : page.failedUnits ? qsTr("Weather settings cannot be read") : page.hereOn && page.hereInfo.name ? String(page.hereInfo.name) : qsTr("Weather")
        heroSub: page.failedUnits ? qsTr("The choices below still work; what is saved now could not be read") : page.hereOn ? qsTr("Follows where this computer is") : qsTr("Shows the places you add; it does not look for where you are")
        heroReads: !page.probedUnits || page.failedUnits ? [] : [
            { label: qsTr("Units"), value: page.units === "imperial" ? "°F" : "°C", note: page.units === "imperial" ? qsTr("wind in mph") : qsTr("wind in km/h") },
            { label: qsTr("Looks again"), value: String(SettingsStore.value("app_weather_refresh_mins", 60)), unit: "min", note: qsTr("then it rests") },
            { label: qsTr("Sky picture"), value: SettingsStore.value("app_weather_live_sky", true) ? qsTr("On") : qsTr("Off"), note: SettingsStore.value("app_weather_live_sky", true) ? qsTr("changes with the weather") : qsTr("a plain background") } ]
        label: qsTr("Weather")
        icon: "cloud"
        status: !page.probedUnits ? qsTr("Reading") : page.failedUnits ? qsTr("Unreadable") : (page.pendingUnits ? qsTr("Updating") : qsTr("Ready"))
        level: !page.probedUnits ? -1 : page.failedUnits ? 1 : 0
        live: qsTr("weather")
        subtitle: page.failedUnits ? qsTr("The weather settings could not be read · the units below may not be the ones in use") : ""
        readouts: [
            { label: qsTr("Location"), value: page.hereOn ? (page.hereInfo.name || qsTr("On")) : qsTr("Off") },
            { label: qsTr("Units"), value: page.units === "imperial" ? "°F" : "°C" },
            { label: qsTr("Wind"), value: page.units === "imperial" ? "mph" : "km/h" },
            { label: qsTr("Refresh"), value: String(SettingsStore.value("app_weather_refresh_mins", 60)), unit: "min" },
            { label: qsTr("Sky picture"), value: SettingsStore.value("app_weather_live_sky", true) ? qsTr("On") : qsTr("Off") }
        ]
    }

    SetCard {
        heading: qsTr("Weather")
        tone: page.tone
        // batch 5: a switch with a "°F" label beside it (two trailing items, and a switch cannot say
        // what its other side means). Both sides are named now, as the Hardware app's unit is.
        // weather-io.py `units` flips the setting, so it runs only when the other side is chosen.
        SetRow {
            icon: "temp"
            title: qsTr("Units")
            sub: page.pendingUnits ? qsTr("Changing…")
                 : page.units === "imperial" ? qsTr("Temperatures in °F, wind in mph") : qsTr("Temperatures in °C, wind in km/h")
            SetChoice {
                id: unitsChoice
                value: page.units === "imperial" ? "imperial" : "metric"
                options: [
                    { value: "imperial", label: qsTr("Fahrenheit") },
                    { value: "metric",   label: qsTr("Celsius") }
                ]
                onChosen: function (v) {
                    unitsChoice.value = Qt.binding(function () { return page.units === "imperial" ? "imperial" : "metric"; });
                    if ((v === "imperial") === (page.units === "imperial") || setUnits.running)
                        return;
                    page.pendingUnits = true;
                    page.failedUnits = false;
                    setUnits.running = true;
                }
            }
        }
        SetRow {
            icon: "globe"
            title: qsTr("Use my location")
            sub: page.hereBusy ? qsTr("Finding where you are…")
                 : page.hereError !== "" ? page.hereError
                 : page.hereOn && page.hereTown !== "" ? qsTr("The weather follows you and updates by itself. You are in %1.").arg(page.hereTown)
                 : qsTr("Show the weather where you are and keep it current as you travel. Uses the location service, or your internet address (city level).")
            SetSwitch {
                checked: page.hereOn
                pending: page.hereBusy
                failed: page.hereError !== ""
                tone: page.tone
                onToggled: function (v) {
                    if (hereSet.running) return;
                    hereSet.want = v;
                    SettingsStore.setValue("weather_auto_location", v);   // the same choice as Settings > Privacy / first run
                    page.hereBusy = v;
                    page.hereError = "";
                    hereSet.running = true;
                }
            }
        }
        SetRow {
            icon: "img"
            title: qsTr("Sky picture")
            sub: qsTr("Show the moving sky behind the forecast")
            SetSwitch { key: "app_weather_live_sky"; defaultValue: true }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Refresh every")
            sub: qsTr("How often the weather updates")
            SetSlider {
                key: "app_weather_refresh_mins"
                defaultValue: 60
                from: 10; to: 360; snap: 10
                suffix: " min"
            }
        }
    }

    SetResetRow {
        what: qsTr("Weather")
        keys: ["app_weather_live_sky", "app_weather_refresh_mins"]
    }
}
