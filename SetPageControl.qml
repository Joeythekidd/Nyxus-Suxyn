pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Hardware app (the window, not This machine's hardware).
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Hardware app")
    blurb: qsTr("How the Hardware window checks this computer.")

    SetInstGeneric {
        label: qsTr("Hardware")
        icon: "chip"
        // how often it checks is a setting, shown in a neutral chip (batch 5: a green OK chip)
        status: qsTr("Every %1 s").arg(SettingsStore.value("app_hw_poll_secs", 2))
        level: -1
        live: qsTr("this computer")
        // live: CPU package temperature against the warn threshold (ring), its recent history (spark)
        ringFrac: Sys.cpuTempC > 0 ? Math.min(1, Sys.cpuTempC / Math.max(1, Number(SettingsStore.value("app_hw_warn_temp", 85)))) : -1
        ringHot: Sys.cpuTempC > 0 && Sys.cpuTempC >= Number(SettingsStore.value("app_hw_warn_temp", 85))
        ringValue: Sys.cpuTempC > 0 ? String(Sys.cpuTempC) : ""
        ringUnit: qsTr("°C CPU")
        spark: Sys.histTemp
        readouts: [
            { label: qsTr("Check"), value: String(SettingsStore.value("app_hw_poll_secs", 2)), unit: "s" },
            { label: qsTr("Warn above"), value: String(SettingsStore.value("app_hw_warn_temp", 85)), unit: "°" },
            { label: qsTr("Unit"), value: SettingsStore.value("app_hw_temp_unit", "Celsius") === "Fahrenheit" ? "°F" : "°C" },
            { label: qsTr("Opens on"), value: String(SettingsStore.value("app_hw_default_tab", "Overview")) }
        ]
    }

    SetCard {
        heading: qsTr("Monitoring")
        tone: page.tone
        SetRow {
            icon: "clock"
            title: qsTr("Check every")
            sub: qsTr("How often the readings refresh")
            SetSlider {
                key: "app_hw_poll_secs"
                defaultValue: 2
                from: 1; to: 60; snap: 1
                suffix: " s"
            }
        }
        SetRow {
            icon: "temp"
            title: qsTr("Temperature unit")
            sub: qsTr("Show temperatures in Celsius or Fahrenheit")
            SetChoice {
                key: "app_hw_temp_unit"
                defaultValue: "Celsius"
                options: ["Celsius", "Fahrenheit"]
            }
        }
        SetRow {
            icon: "warn"
            title: qsTr("Warn above")
            sub: qsTr("The CPU temperature at which its reading turns hot")
            SetSlider {
                key: "app_hw_warn_temp"
                defaultValue: 85
                from: 50; to: 110; snap: 1
                suffix: " °C"
            }
        }
        SetRow {
            icon: "win"
            title: qsTr("Open on")
            sub: qsTr("Which tab the Hardware window starts on")
            SetChoice {
                key: "app_hw_default_tab"
                defaultValue: "Overview"
                options: ["Overview", "Fans", "Thermal", "Profiles",
                          "RGB", "Power", "Processes"]
            }
        }
    }

    SetResetRow {
        what: qsTr("Hardware")
        keys: ["app_hw_poll_secs", "app_hw_temp_unit",
               "app_hw_warn_temp", "app_hw_default_tab"]
    }
}
