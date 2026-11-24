pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Notifications & actions.   MODULE 3.
//
// Backend: the shell's own notification server —
// `Quickshell.Services.Notifications`, already running inside `Sys.qml`, with
// `Toasts.qml` as its surface. There is no dunst here and no second daemon to
// configure: the thing being configured is this shell.
//
// TRK-3180: Quiet persists as `notify_dnd` through Sys.dnd (flyout, Start,
// and this page share that one bool). In-shell nags go through Sys.announce
// so DND actually silences them. Quiet hours are the existing
// notifications.quiet_* block (nyxus-quiet-hours), not a second scheduler.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Notifications")
    blurb: qsTr("What is allowed to interrupt you, where it appears, and for how long.")

    readonly property int liveCount: {
        var n = Sys.notifications;
        if (!n)
            return 0;
        if (n.values !== undefined && n.values !== null)
            return n.values.length;
        return n.length === undefined ? 0 : n.length;
    }

    readonly property int toastSecs: Math.round(SettingsStore.numberValue("toast_seconds", 6))
    readonly property string corner: SettingsStore.stringValue("toast_corner", "bottom-right")
    readonly property bool soundOn: Prefs.uiSoundNotify
    readonly property bool usbOn: SettingsStore.boolValue("usb_notify", true)
    readonly property bool battOn: SettingsStore.boolValue("notify_battery", true)

    // TRK-3664 — the redesigned toast's own dials. Clamped the same way
    // Toasts.qml clamps them, so the page and the surface cannot disagree
    // about what a hand-edited settings.json means.
    readonly property int toastStack: Math.max(1, Math.min(5,
        Math.round(SettingsStore.numberValue("toast_stack", 3))))
    readonly property bool actionsOn: SettingsStore.boolValue("toast_actions", true)
    readonly property bool dwellOn: SettingsStore.boolValue("toast_dwell", true)
    readonly property bool stillOn: Prefs.reducedMotion

    function _toggle(key, fallback) {
        SettingsStore.setValue(key, !SettingsStore.boolValue(key, fallback));
    }

    // ══ INTERRUPTIONS ══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Interruptions")
        tone: page.tone
        note: qsTr("Quiet stays on after a reload. In-shell timers and reminders ")
              + qsTr("honour it. Quiet hours, if already set in notifications.quiet_hours, ")
              + qsTr("are the same window — not a second clock.")

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                kicker: qsTr("DO NOT DISTURB")
                reading: Sys.dnd ? qsTr("ON") : qsTr("OFF")
                caption: Sys.dnd
                         ? qsTr("Quiet. Toasts and in-shell nags wait. Still saved after reload.")
                         : qsTr("Notifications appear as they arrive. Quiet survives a qs reload.")
                selected: Sys.dnd
                interactive: true
                onActivated: Sys.dnd = !Sys.dnd
            }

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                kicker: qsTr("WAITING")
                reading: page.liveCount === 0 ? "0" : String(page.liveCount)
                caption: page.liveCount === 0
                         ? "Nothing held"
                         : "Notifications the shell is currently holding"
                // TRK-1781: live notifications are WAITING, not switched on.
                attention: page.liveCount > 0
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("LOCK SCREEN")
            caption: qsTr("Notifications and media while locked")
            detail: qsTr("Privacy ▸ Lock screen — the live switches live there")
            interactive: true
            onActivated: Bus.openSettings("screenlock")
        }
    }

    // ══ HOW THEY APPEAR ════════════════════════════════════════════════
    SetCard {
        heading: qsTr("How they appear")
        tone: page.tone

        SetIceFace {
            kicker: qsTr("HOW LONG THEY STAY")
            reading: page.toastSecs + "s"
            // TRK-3664: the card now SHOWS this. A hairline along its bottom
            // edge drains over exactly this many seconds, and it stops while
            // the pointer is anywhere over the stack — so the number below is
            // a floor on reading time, not a race against it.
            // One string, not two joined: SettingsIndex takes the FIRST
            // literal it finds as the search subtitle, so a split caption is
            // half a caption in the search results.
            caption: qsTr("Before a toast fades on its own. Hovering the stack holds it, and urgent ones ignore it entirely.")
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "toast_seconds"
            tone: page.tone
            from: 2; to: 20; snap: 1; defaultValue: 6
            suffix: " s"
        }

        // ── TRK-3664 · the stack cap ────────────────────────────────────
        // The surface caps itself so a burst cannot become a wall. The oldest
        // card closes, never the newest arrival, and the ones that went are
        // counted on a pill at the far end of the stack. Nothing is lost
        // either way: the record is in the flyout.
        SetIceFace {
            kicker: qsTr("HOW MANY AT ONCE")
            reading: String(page.toastStack)
            caption: qsTr("Past this the oldest card closes and a counted pill takes its place. Every one is still in the panel.")
        }

        SetSlider {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            key: "toast_stack"
            tone: page.tone
            from: 1; to: 5; snap: 1; defaultValue: 3
        }

        // Four corners since TRK-3664 — the surface used to know three, and
        // `top-left` fell through to bottom-right.
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("BOTTOM RIGHT")
                caption: qsTr("Rises out of the Line")
                selected: page.corner === "bottom-right"
                interactive: true
                onActivated: SettingsStore.setValue("toast_corner", "bottom-right")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("BOTTOM LEFT")
                caption: qsTr("The other Line corner")
                selected: page.corner === "bottom-left"
                interactive: true
                onActivated: SettingsStore.setValue("toast_corner", "bottom-left")
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3

            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("TOP RIGHT")
                caption: qsTr("Away from the Line")
                selected: page.corner === "top-right"
                interactive: true
                onActivated: SettingsStore.setValue("toast_corner", "top-right")
            }
            SetIceFace {
                Layout.fillWidth: true
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                compact: true
                kicker: qsTr("TOP LEFT")
                caption: qsTr("Clear of the widgets")
                selected: page.corner === "top-left"
                interactive: true
                onActivated: SettingsStore.setValue("toast_corner", "top-left")
            }
        }

        SetIceFace {
            compact: true
            kicker: qsTr("SOUND")
            reading: page.soundOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Uses the build's own notification sound")
            selected: page.soundOn
            interactive: true
            // TRK-3423: this used to also write `notify_sound` — a key with
            // ZERO readers anywhere in the tree, a second spelling of this
            // one fact (the WIP-108 shape). One key now.
            onActivated: SettingsStore.setValue("ui_sound_notify", !page.soundOn)
        }
    }

    // ══ WHAT IS ON THE CARD ════════════════════════════════════════════
    // TRK-3664 — these three describe the card itself. They are here rather
    // than under "How they appear" because that card is about WHERE and FOR
    // HOW LONG; this one is about what the thing actually shows you.
    SetCard {
        heading: qsTr("What is on the card")
        tone: page.tone
        note: qsTr("The sender's icon, then the summary, then the message. ")
              + qsTr("Urgent notifications carry a full-height ember rail and an ")
              + qsTr("inset rule instead of a short ice tick, so the kind reads ")
              + qsTr("from the shape before the colour — and they never fade on ")
              + qsTr("a timer.")

        SetIceFace {
            compact: true
            kicker: qsTr("APP BUTTONS")
            reading: page.actionsOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("Reply, Snooze, Open — the app's own actions, as chips on the card")
            detail: qsTr("Apps that offer none simply do not show any")
            selected: page.actionsOn
            interactive: true
            onActivated: page._toggle("toast_actions", true)
        }

        SetIceFace {
            compact: true
            kicker: qsTr("TIME LEFT")
            reading: page.dwellOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("A hairline along the card's bottom edge, draining as its time runs out")
            detail: qsTr("Held still while you hover the stack")
            selected: page.dwellOn
            interactive: true
            onActivated: page._toggle("toast_dwell", true)
        }

        // The toast honours `reduced_motion` (TRK-3664): no slide-in, no
        // grow-and-collapse, and no draining hairline — the dwell TIMING is
        // unchanged, only the animation of it. The switch lives on
        // Accessibility and this is the pointer to it, not a second copy.
        SetIceFace {
            compact: true
            kicker: qsTr("MOTION")
            reading: page.stillOn ? qsTr("STILL") : qsTr("EASED")
            caption: page.stillOn
                     ? qsTr("Reduce motion is on — cards appear and go without animating")
                     : qsTr("Cards grow into the stack and collapse out of it")
            detail: qsTr("Accessibility ▸ Reduce motion — the switch lives there")
            interactive: true
            onActivated: Bus.openSettings("access")
        }
    }

    // ══ WHAT MAY INTERRUPT ═════════════════════════════════════════════
    SetCard {
        heading: qsTr("What may interrupt you")
        tone: page.tone
        note: qsTr("These are the desktop's own announcements. Applications ask the ")
              + "notification server directly and are governed by Do Not Disturb."

        // TRK-3423: `usb_notify` is OWNED by the USB page now — it has the
        // switch, the automount pair it belongs beside, and the reset row.
        // Two pages writing one key meant this page's Reset silently reset
        // a USB setting, and USB had no reset at all.
        SetRow {
            title: qsTr("Removable drives")
            sub: page.usbOn ? qsTr("On — set under USB & removable devices")
                            : qsTr("Off — set under USB & removable devices")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }

        SetIceFace {
            property string key: "notify_battery"
            compact: true
            kicker: qsTr("BATTERY")
            reading: page.battOn ? qsTr("ON") : qsTr("OFF")
            caption: qsTr("At 20%, at 10%, and when the charger is unplugged")
            selected: page.battOn
            interactive: true
            onActivated: page._toggle("notify_battery", true)
        }

        SetRow {
            title: qsTr("Bluetooth")
            available: false
            unavailableReason: qsTr("No connect or disconnect watcher. Not applied — will not look On.")
        }

        SetRow {
            title: qsTr("Updates")
            available: false
            unavailableReason: qsTr("The check timer always notify-sends. This control is not read.")
        }
    }

    // TRK-1261 / TRK-3135 — keys this page WRITES. notify_dnd is written
    // by Sys.qml (one bool, many toggles), not here — 13r81 would fail if
    // it sat on this Reset row. notify_bluetooth / notify_updates are
    // honesty-disabled (TRK-3125).
    SetResetRow {
        what: qsTr("Notifications")
        // TRK-3423: `notify_sound` (reader-less twin, no longer written) and
        // `usb_notify` (USB page owns it now) are off this list with their
        // writes — 13r81 holds the two sides equal.
        // TRK-3664 adds the three the redesigned card brought with it.
        keys: ["toast_seconds", "toast_stack", "toast_corner", "toast_actions",
               "toast_dwell", "ui_sound_notify", "notify_battery"]
    }
}
