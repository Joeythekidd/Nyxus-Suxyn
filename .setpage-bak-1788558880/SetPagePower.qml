pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Power.
//
// Backend: powerprofilesctl (power-profiles-daemon, packaged) and UPower
// via Sys.qml. Writes the profile the daemon actually has. No terminal.
//
// The page is three ice stones + a battery instrument, not a Current/Charge
// spreadsheet. Magma stays off this page (nothing here destroys).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Power")
    blurb: qsTr("Saver, Balanced, Performance — and what the battery is doing.")

    property string profile: ""
    property string lastNote: ""

    readonly property var profiles: [
        { value: "power-saver", label: qsTr("Power saver"),
          sub: qsTr("Lower clocks, longer battery") },
        { value: "balanced", label: qsTr("Balanced"),
          sub: qsTr("The usual default") },
        { value: "performance", label: qsTr("Performance"),
          sub: qsTr("Full clocks, more heat") }
    ]

    Component.onCompleted: getter.running = true

    Process {
        id: getter
        running: false
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: page.profile = String(this.text).trim()
        }
        onExited: function (code) {
            if (code !== 0)
                page.lastNote = "powerprofilesctl is not available on this machine.";
        }
    }

    Process {
        id: setter
        running: false
        property string want: "balanced"
        command: ["powerprofilesctl", "set", setter.want]
        onExited: function (code) {
            page.lastNote = code === 0 ? "Profile applied." : "Could not set the profile.";
            getter.running = true;
        }
    }

    SetCard {
        heading: qsTr("Power profile")
        tone: page.tone
        note: qsTr("These are the three profiles power-profiles-daemon actually ships. ")
              + "The glacier ring is the live one."

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            Repeater {
                model: page.profiles
                delegate: SetIceFace {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: 0
                    Layout.rightMargin: 0
                    compact: true
                    kicker: modelData.label.toUpperCase()
                    caption: modelData.sub
                    selected: page.profile === modelData.value
                    interactive: true
                    onActivated: {
                        setter.want = modelData.value;
                        setter.running = true;
                    }
                }
            }
        }

        SetRow {
            visible: page.lastNote !== ""
            title: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Battery")
        tone: page.tone
        note: qsTr("UPower, the same source as the bar.")

        SetIceFace {
            kicker: Sys.hasBattery ? qsTr("BATTERY") : qsTr("POWER")
            reading: Sys.hasBattery ? (Sys.batteryPercent + "%") : qsTr("AC")
            caption: Sys.hasBattery
                     ? (Sys.batteryCharging ? "Charging or on AC" : "On battery")
                     : "This machine has no UPower battery device"
            fillPct: Sys.hasBattery ? Sys.batteryPercent : -1
        }
    }

    SetCard {
        heading: qsTr("While away")
        tone: page.tone
        note: qsTr("Screensaver and lock timers live on Keep awake.")

        SetRow {
            title: qsTr("Keep awake")
            sub: qsTr("When the screen blanks and when it locks")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }
    }
}
