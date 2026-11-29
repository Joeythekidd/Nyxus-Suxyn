pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Calculator.
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Calculator")
    blurb: qsTr("Angle units, digits and number grouping for the Calculator.")

    SetInstGeneric {
        label: qsTr("Calculator")
        icon: "calc"
        // a setting's value is a neutral chip (batch 5: "Degrees" sat in the green OK chip)
        status: SettingsStore.value("app_calc_angle", "Degrees")
        level: -1
        live: qsTr("settings")
        readouts: [
            { label: qsTr("Angle"), value: String(SettingsStore.value("app_calc_angle", "Degrees")) },
            { label: qsTr("Digits"), value: String(SettingsStore.value("app_calc_precision", 10)) },
            { label: qsTr("Grouping"), value: SettingsStore.value("app_calc_thousands", true) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Copy answer"), value: SettingsStore.value("app_calc_copy_on_equals", false) ? qsTr("On") : qsTr("Off") }
        ]
    }

    SetCard {
        heading: qsTr("Numbers")
        tone: page.tone
        SetRow {
            icon: "calc"
            title: qsTr("Angle units")
            sub: qsTr("Used for sine, cosine and tangent")
            SetChoice {
                key: "app_calc_angle"
                defaultValue: "Degrees"
                options: ["Degrees", "Radians"]
            }
        }
        SetRow {
            icon: "calc"
            title: qsTr("Group thousands")
            sub: qsTr("Show 1,000,000 instead of 1000000")
            SetSwitch { key: "app_calc_thousands"; defaultValue: true }
        }
        SetRow {
            icon: "calc"
            title: qsTr("Digits shown")
            sub: qsTr("How many digits an answer keeps")
            SetSlider {
                key: "app_calc_precision"
                defaultValue: 10
                from: 2; to: 15; snap: 1
            }
        }
        SetRow {
            icon: "copy"
            title: qsTr("Copy the answer")
            sub: qsTr("Copies the result each time you press equals")
            SetSwitch { key: "app_calc_copy_on_equals"; defaultValue: false }
        }
    }

    SetResetRow {
        what: qsTr("Calculator")
        keys: ["app_calc_angle", "app_calc_thousands",
               "app_calc_precision", "app_calc_copy_on_equals"]
    }
}
