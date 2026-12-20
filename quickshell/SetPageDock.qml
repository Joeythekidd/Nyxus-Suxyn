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
    blurb: qsTr("The bar along the bottom of the screen.")

    // Redesign 2026-11-28 (audit L): the summary row was titled "Daily start" with a green "Bottom"
    // chip (a position is not a status). The page now opens on its one setting. The three links
    // that sat in "The bar" are in "Also on this machine".
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "dock"
            title: qsTr("The bar")
            status: qsTr("Bottom edge"); statusTone: "ok"
            sub: qsTr("Start, your pinned apps, the clock and the quiet corner on the right")
            reads: [
                { label: qsTr("Pinned"), value: String(Tasks.pinned.length), note: Tasks.extraPins.length === 0 ? qsTr("apps on the bar") : qsTr("%1 of them yours").arg(Tasks.extraPins.length) },
                { label: qsTr("Open now"), value: String(Tasks.entries.filter(function (e) { return e.windows && e.windows.length > 0; }).length), note: qsTr("apps with a window") },
                { label: qsTr("Start menu"), value: SettingsStore.stringValue("launcher_style", "daily") === "classic" ? qsTr("Classic") : qsTr("Daily"), note: qsTr("change it below") } ]
            SetButton { text: qsTr("The clock"); icon: "clock"; onClicked: Bus.openSettings("datetime") }
            SetButton { text: qsTr("Its living paint"); icon: "brush"; onClicked: Bus.openSettings("appearance") }
            SetButton { text: qsTr("Widgets"); icon: "widget"; onClicked: Bus.openSettings("widgets") }
        }
    }
    SetCard {
        heading: qsTr("The bar")
        tone: page.tone
        note: qsTr("Right-click a running app on the bar to pin or unpin it. Icon size and fade are the taskbar's own settings.")

        SetRow {
            icon: "apps"
            minH: 70
            title: qsTr("Start menu style")
            sub: qsTr("Daily is the launcher · Classic is the older layout")

            SetChoice {
                tone: page.tone
                key: "launcher_style"
                defaultValue: "daily"
                options: [
                    { value: "daily",   label: qsTr("Daily") },
                    { value: "classic", label: qsTr("Classic") }
                ]
            }
        }

        // start-button-1212: what the bar's Start button carries (the word is how it looked until 12-12)
        SetRow {
            icon: "star"
            minH: 70
            title: qsTr("Start button")
            sub: qsTr("Mark is the drawn sign in a square tile · Name is the NYXUS word")

            SetChoice {
                tone: page.tone
                key: "bar_start"
                defaultValue: "mark"
                options: [
                    { value: "mark", label: qsTr("Mark") },
                    { value: "word", label: qsTr("Name") }
                ]
            }
        }
    }

    SetCard {
        heading: qsTr("Pinned apps")
        tone: page.tone
        note: qsTr("Right-click an app in Start or on the bar: Pin to bar, Add to desktop. The five built-in icons stay; extras you add are listed here.")

        Repeater {
            model: Tasks.extraPins
            delegate: SetRow {
                required property var modelData
                icon: "bookmark"
                title: modelData.name || modelData.exec
                sub: modelData.exec
                SetButton {
                    text: qsTr("Remove")
                    onClicked: Tasks.unpinApp(modelData.exec)
                }
            }
        }

        SetRow {
            icon: "plus"
            title: qsTr("Add an app")
            sub: qsTr("Opens Start · right-click an app, then Pin to bar")
            navigates: true
            onActivated: Bus.toggleLauncher()
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            icon: "clock"
            title: qsTr("Clock")
            sub: qsTr("24-hour and seconds are in Date & time")
            navigates: true
            onActivated: Bus.openSettings("datetime")
        }

        SetRow {
            icon: "widget"
            title: qsTr("Desktop widgets")
            sub: qsTr("The clock and tiles on the wallpaper")
            navigates: true
            onActivated: Bus.openSettings("widgets")
        }

        SetRow {
            icon: "brush"
            title: qsTr("On the bar")
            sub: qsTr("Swirls, hover, music visualiser and lyrics · in Appearance")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }
    }

    // TRK-3424 — this page OWNS `launcher_style` now (the Appearance copy
    // became a link), so it carries the reset for it, per TRK-1261's rule
    // that a page's reset row lists exactly the keys the page writes.
    SetResetRow {
        what: qsTr("Taskbar")
        keys: ["launcher_style", "bar_start"]
    }
}
