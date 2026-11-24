pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Personalization ▸ Taskbar.
// The Line is Bar.qml (BQ — not edited). This page writes Start style and
// states the pinning that already works from a running app. No dead dock.toml.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Taskbar")
    blurb: qsTr("The Line along the bottom of the screen.")

    readonly property string startStyle: SettingsStore.stringValue("launcher_style", "daily")

    SetCard {
        heading: qsTr("The Line")
        tone: page.tone
        note: qsTr("Right-click a running app on the Line to pin or unpin it. Icon size and dissolve are the bar's own files (BQ).")

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("DAILY")
                caption: qsTr("Shipped Start — launcher, not a cockpit")
                selected: page.startStyle === "daily"
                interactive: true
                onActivated: SettingsStore.setValue("launcher_style", "daily")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("CLASSIC")
                caption: qsTr("Keeps the Atrium")
                selected: page.startStyle === "classic"
                interactive: true
                onActivated: SettingsStore.setValue("launcher_style", "classic")
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("CLOCK")
            caption: qsTr("24-hour and seconds live under Time ▸ Date & time")
            interactive: true
            onActivated: Bus.openSettings("datetime")
        }
        SetIceFace {
            compact: true
            kicker: qsTr("DESKTOP WIDGETS")
            caption: qsTr("Six chips on the wallpaper — not this Line clock")
            interactive: true
            onActivated: Bus.openSettings("widgets")
        }
    }

    // TRK-3424 — this page OWNS `launcher_style` now (the Appearance copy
    // became a link), so it carries the reset for it, per TRK-1261's rule
    // that a page's reset row lists exactly the keys the page writes.
    SetResetRow {
        what: qsTr("Taskbar")
        keys: ["launcher_style"]
    }
}
