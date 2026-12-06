pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Store.
import QtQuick

SetPage {
    id: page
    property var entry: null

    // Stored values stay as they were (Featured / Recommended / Installed / Updates); the Store reads them
    // case-insensitively and sends Featured/Recommended to Home. Show them as the four pages that exist.
    readonly property string landingValue: {
        var s = String(SettingsStore.value("app_store_landing", "Home")).toLowerCase();
        return (s === "installed" || s === "updates" || s === "history") ? s.charAt(0).toUpperCase() + s.slice(1) : "Home";
    }
    readonly property string landingLabel: ({ "Home": qsTr("Home"), "Installed": qsTr("Installed"),
                                              "Updates": qsTr("Updates"), "History": qsTr("History") })[page.landingValue]

    title: qsTr("Store")
    blurb: qsTr("Which sources the Store searches, and whether it asks first.")

    SetInstGeneric {
        label: qsTr("Sources")
        icon: "bag"
        status: SettingsStore.value("app_store_confirm_install", true) ? qsTr("Confirms actions") : qsTr("No confirm")
        level: SettingsStore.value("app_store_confirm_install", true) ? 0 : 1
        live: qsTr("system packages first")
        readouts: [
            { label: qsTr("AUR"), value: SettingsStore.value("app_store_include_aur", false) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Flatpak"), value: SettingsStore.value("app_store_include_flatpak", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Opens on"), value: page.landingLabel },
            { label: qsTr("Updates"), value: UpdateWatch.checkedAt > 0 || UpdateWatch.count > 0 ? String(UpdateWatch.count) : "—",
              level: UpdateWatch.count > 0 ? 1 : 0 }
        ]
    }

    SetCard {
        heading: qsTr("Sources")
        tone: page.tone
        SetRow {
            icon: "box"
            title: qsTr("Include the AUR")
            sub: qsTr("Community packages · system packages stay first")
            SetSwitch { key: "app_store_include_aur"; defaultValue: false }
        }
        SetRow {
            icon: "shield"
            title: qsTr("Expert: build AUR packages without review")
            sub: qsTr("Off: you read each build script first and AUR stays out of Update all. On: AUR builds run unattended.")
            SetSwitch { key: "app_store_aur_unattended"; defaultValue: false }
        }
        SetRow {
            icon: "box"
            title: qsTr("Include Flatpak")
            sub: qsTr("Also search Flatpak apps")
            SetSwitch { key: "app_store_include_flatpak"; defaultValue: true }
        }
    }

    // batch 5: "Open on" and "Ask first" are how the Store behaves, not where it looks; they had sat
    // under SOURCES
    SetCard {
        heading: qsTr("Opening and installing")
        tone: page.tone
        SetRow {
            icon: "bag"
            title: qsTr("Open on")
            sub: qsTr("Which page the Store starts on")
            SetChoice {
                key: "app_store_landing"
                defaultValue: "Home"
                value: page.landingValue
                options: [{ value: "Home", label: qsTr("Home") }, { value: "Installed", label: qsTr("Installed") },
                          { value: "Updates", label: qsTr("Updates") }, { value: "History", label: qsTr("History") }]
            }
        }
        SetRow {
            icon: "check"
            title: qsTr("Ask first")
            sub: qsTr("Confirm before installing or uninstalling anything")
            SetSwitch { key: "app_store_confirm_install"; defaultValue: true }
        }
    }

    SetResetRow {
        what: qsTr("Store")
        keys: ["app_store_include_aur", "app_store_aur_unattended", "app_store_include_flatpak",
               "app_store_landing", "app_store_confirm_install"]
    }
}
