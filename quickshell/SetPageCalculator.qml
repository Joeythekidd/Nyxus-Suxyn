pragma ComponentBehavior: Bound
// Settings ▸ System ▸ Calculator.
import QtQuick

SetPage {
    id: page
    property var entry: null

    title: qsTr("Calculator")
    blurb: qsTr("Angle units, digits, number grouping, history and the window it opens on.")

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        readonly property int digits: Number(SettingsStore.value("app_calc_precision", 10))
        art: "calc"; artState: ({ t: "3.1415" })
        heroTitle: qsTr("Calculator")
        heroSub: qsTr("π shows as %1").arg(Math.PI.toFixed(Math.max(0, Math.min(14, digits - 1))))
        heroReads: [
            { label: qsTr("Angles"), value: String(SettingsStore.value("app_calc_angle", "Degrees")), note: SettingsStore.value("app_calc_angle", "Degrees") === "Degrees" ? qsTr("a full turn is 360") : qsTr("a full turn is 2π") },
            { label: qsTr("Digits"), value: String(digits), frac: Math.min(1, digits / 16), note: qsTr("shown in an answer") },
            { label: qsTr("History"), value: SettingsStore.value("app_calc_keep_history", true) ? String(SettingsStore.value("app_calc_history_max", 100)) : qsTr("Off"), note: SettingsStore.value("app_calc_keep_history", true) ? qsTr("sums remembered") : qsTr("nothing is kept") } ]
        heroActions: Component { Flow { spacing: 8; SetButton { text: qsTr("Open Calculator"); icon: "calc"; primary: true; onClicked: Bus.openCalculator() } } }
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
            { label: qsTr("Copy answer"), value: SettingsStore.value("app_calc_copy_on_equals", false) ? qsTr("On") : qsTr("Off") },
            { label: qsTr("History"), value: SettingsStore.value("app_calc_keep_history", true) ? String(SettingsStore.value("app_calc_history_max", 100)) : qsTr("Off") },
            { label: qsTr("Opens on"), value: String(SettingsStore.value("app_calc_start_mode", "Last used")) }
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

    SetCard {
        heading: qsTr("History and memory")
        tone: page.tone
        SetRow {
            icon: "history"
            title: qsTr("Opens on")
            sub: qsTr("The window the Calculator starts in")
            SetChoice {
                key: "app_calc_start_mode"
                defaultValue: "Last used"
                options: ["Last used", "Standard", "Scientific", "Convert", "Programmer"]
            }
        }
        SetRow {
            icon: "history"
            title: qsTr("Keep history between sessions")
            sub: qsTr("Answers stay on the tape after the window closes. Memory is always kept.")
            SetSwitch { key: "app_calc_keep_history"; defaultValue: true }
        }
        SetRow {
            icon: "list"
            title: qsTr("Answers kept on the tape")
            sub: qsTr("The oldest are dropped first")
            SetSlider {
                key: "app_calc_history_max"
                defaultValue: 100
                from: 10; to: 500; snap: 10
            }
        }
    }

    SetResetRow {
        what: qsTr("Calculator")
        keys: ["app_calc_angle", "app_calc_thousands",
               "app_calc_precision", "app_calc_copy_on_equals",
               "app_calc_start_mode", "app_calc_keep_history", "app_calc_history_max"]
    }
}
