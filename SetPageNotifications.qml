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
    // TRK-4133 — where the volume/brightness OSD pins. See Prefs.osdPosition.
    readonly property string osdPlace: SettingsStore.stringValue("osd_position", "left")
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

    // ── TRK-4300 · quiet hours ─────────────────────────────────────────
    // The readers existed before any control did: Sys.qml quietHoursActive()
    // (toasts + in-shell announcements, checked at the moment each arrives)
    // and ~/.local/bin/nyxus-quiet-hours (mako / dunst / swaync). This page
    // writes exactly that nested `notifications` block — quiet_hours,
    // quiet_from, quiet_to, alarms_always — and keeps every other field in it
    // (e.g. `priority`) as it found it.
    //
    // The nyxus-quiet-hours TIMER is deliberately NOT enabled from here: the
    // notification server in this build is the shell itself, which reads the
    // block on every notification, so the window works with the timer off.
    // The timer only drives mako/dunst/swaync, none of which this build runs.
    readonly property var quietBlock: {
        var b = SettingsStore.value("notifications", null);
        return (b && typeof b === "object") ? b : ({});
    }
    readonly property bool quietOn: !!page.quietBlock.quiet_hours
    readonly property string quietFrom: page._hhmm(page.quietBlock.quiet_from, "22:00")
    readonly property string quietTo: page._hhmm(page.quietBlock.quiet_to, "07:00")
    readonly property bool urgentThrough: !!page.quietBlock.alarms_always

    // Same rule as Sys._hhmmToMin / nyxus-quiet-hours norm(): H:MM or HH:MM,
    // 0-23 / 0-59. Anything else falls back, as both readers do.
    function _hhmm(v, fallback) {
        var m = String(v === undefined || v === null ? "" : v).match(/^\s*(\d{1,2}):(\d{2})\s*$/);
        if (!m)
            return fallback;
        var h = parseInt(m[1], 10), mi = parseInt(m[2], 10);
        if (h > 23 || mi > 59)
            return fallback;
        return (h < 10 ? "0" : "") + h + ":" + (mi < 10 ? "0" : "") + mi;
    }

    function writeQuiet(field, value) {
        // Never compose the block before the file has been read: that would
        // write the defaults over the owner's window and drop `priority`.
        if (!SettingsStore.loaded)
            return;
        var src = page.quietBlock;
        var next = {};
        for (var k in src)
            next[k] = src[k];
        // Always write the window explicitly, so what the readers see is
        // exactly what the page shows, defaults included.
        next.quiet_hours = page.quietOn;
        next.quiet_from = page.quietFrom;
        next.quiet_to = page.quietTo;
        next[field] = value;
        SettingsStore.setValue("notifications", next);
    }

    function _timeLabel(hhmm) {
        var h = parseInt(hhmm.slice(0, 2), 10), mi = parseInt(hhmm.slice(3, 5), 10);
        var d = new Date(2000, 0, 1, h, mi);
        return Qt.formatTime(d, Qt.locale().timeFormat(Locale.ShortFormat));
    }

    function timeOptions(current) {
        var out = [];
        var seen = false;
        for (var i = 0; i < 48; ++i) {
            var h = Math.floor(i / 2), mi = (i % 2) * 30;
            var v = (h < 10 ? "0" : "") + h + ":" + (mi === 0 ? "00" : "30");
            if (v === current)
                seen = true;
            out.push({ value: v, label: page._timeLabel(v) });
        }
        if (!seen)
            out.push({ value: current, label: page._timeLabel(current) });
        return out;
    }

    // Re-evaluated once a minute so "on now" stays honest while the page is open.
    property int _minuteTick: 0
    Timer {
        interval: 60000
        repeat: true
        running: page.visible
        onTriggered: page._minuteTick += 1
    }
    readonly property bool quietNow: {
        page._minuteTick;
        page.quietBlock;
        return Sys.quietHoursActive();
    }

    function _toggle(key, fallback) {
        SettingsStore.setValue(key, !SettingsStore.boolValue(key, fallback));
    }

    // 24 hourly arrival counts, refreshed when one arrives and once a minute
    property var hourly: []
    function refreshHourly() { page.hourly = Sys.hourlyArrivals(); }
    Connections { target: Sys; function onNotifArrivalsChanged() { page.refreshHourly(); } }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: page.refreshHourly() }
    Component.onCompleted: page.refreshHourly()

    SetInstGeneric {
        label: qsTr("Inbox")
        status: Sys.dnd ? qsTr("Quiet") : (page.quietNow ? qsTr("Quiet hours") : qsTr("Open"))
        level: Sys.dnd || page.quietNow ? -1 : 0
        live: Sys.dnd ? qsTr("Do not disturb is on") : (page.quietOn ? qsTr("Quiet hours ") + page.quietFrom + "–" + page.quietTo : "")
        readouts: [
            { label: qsTr("Waiting"), value: String(page.liveCount) },
            { label: qsTr("Shown for"), value: String(page.toastSecs), unit: "s" },
            { label: qsTr("Stack"), value: String(page.toastStack) },
            { label: qsTr("Quiet hours"), value: page.quietOn ? page.quietFrom + "–" + page.quietTo : qsTr("Off") }
        ]
        // arrivals per hour over the last 24 h (Sys stamps every one); flat until two have landed
        spark: page.hourly
    }

    // ══ INTERRUPTIONS ══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Interruptions")
        tone: page.tone
        note: qsTr("Quiet stays on after a reload. In-shell timers and reminders ")
              + qsTr("honour it. Quiet hours, if already set elsewhere, ")
              + qsTr("are the same window — not a second clock.")

        // Redesign build phase: the header's bell is not in the approved header, so the list of
        // what arrived opens from here (the drawer is the same one the bell opened).
        SetRow {
            icon: "bell"
            title: qsTr("Recent notifications")
            sub: qsTr("See what arrived, and clear it")
            navigates: true
            onActivated: Bus.openSettings("@notify")
        }

        SetRow {
            title: qsTr("Do Not Disturb")
            sub: Sys.dnd
                 ? qsTr("Quiet. Toasts and in-shell nags wait. Still saved after reload.")
                 : qsTr("Notifications appear as they arrive. Quiet survives a reload.")

            SetSwitch {
                tone: page.tone
                checked: Sys.dnd
                onToggled: function (v) { Sys.dnd = v; }
            }
        }

        SetRow {
            title: qsTr("Quiet hours")
            sub: !page.quietOn
                 ? qsTr("Off. Turn on to hold notifications every night on a schedule.")
                 : page.quietNow
                   ? qsTr("On now — notifications wait until %1.").arg(page._timeLabel(page.quietTo))
                   : qsTr("Every day from %1 to %2.").arg(page._timeLabel(page.quietFrom))
                                                      .arg(page._timeLabel(page.quietTo))

            SetSwitch {
                tone: page.tone
                checked: page.quietOn
                onToggled: function (v) { page.writeQuiet("quiet_hours", v); }
            }
        }

        SetRow {
            title: qsTr("Quiet from")
            sub: qsTr("When the quiet window starts")
            available: page.quietOn
            unavailableReason: qsTr("Quiet hours are off")

            SetChoice {
                tone: page.tone
                value: page.quietFrom
                options: page.timeOptions(page.quietFrom)
                onChosen: function (v) { page.writeQuiet("quiet_from", String(v)); }
            }
        }

        SetRow {
            title: qsTr("Quiet until")
            sub: page.quietFrom === page.quietTo
                 ? qsTr("Start and end are the same, so quiet hours never begin")
                 : qsTr("When notifications come back")
            available: page.quietOn
            unavailableReason: qsTr("Quiet hours are off")

            SetChoice {
                tone: page.tone
                value: page.quietTo
                options: page.timeOptions(page.quietTo)
                onChosen: function (v) { page.writeQuiet("quiet_to", String(v)); }
            }
        }

        SetRow {
            title: qsTr("Let urgent ones through")
            sub: qsTr("Critical notifications and alarms still appear during Do Not Disturb and quiet hours")

            SetSwitch {
                tone: page.tone
                checked: page.urgentThrough
                onToggled: function (v) { page.writeQuiet("alarms_always", v); }
            }
        }

        SetRow {
            title: qsTr("Waiting")
            sub: page.liveCount === 0
                 ? qsTr("Nothing held")
                 : qsTr("Notifications the shell is currently holding")
            valueText: page.liveCount === 0 ? "0" : String(page.liveCount)
        }

        SetRow {
            title: qsTr("Lock screen")
            sub: qsTr("Notifications and media while locked — the live switches are in Privacy ▸ Lock screen")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }
    }

    // ══ HOW THEY APPEAR ════════════════════════════════════════════════
    SetCard {
        heading: qsTr("How they appear")
        tone: page.tone

        // ── TRK-4133 · where the volume/brightness card lands ───────────
        // Owner, 2026-09-14: "instead of that popping up dead center could
        // we make it show at one of the far edges to the left or right on
        // the screen so its not dead center and so its not like any other
        // system".
        //
        // This is the OSD, not a toast — it is the feedback that fires when
        // you turn the volume or brightness knob. It lives on this page
        // because this is where "things that appear on their own" are set,
        // and it had no setting anywhere before now.
        SetRow {
            title: qsTr("Volume and brightness popup")
            sub: page.osdPlace === "center"
                 ? qsTr("Dead centre, over whatever you are looking at — where every other desktop puts it")
                 : page.osdPlace === "right"
                   ? qsTr("Pinned to the right edge, halfway up, clear of your work")
                   : qsTr("Pinned to the left edge, halfway up, clear of your work")

            SetChoice {
                key: "osd_position"
                defaultValue: "left"
                tone: page.tone
                options: [
                    { value: "left", label: qsTr("Left edge") },
                    { value: "center", label: qsTr("Centre") },
                    { value: "right", label: qsTr("Right edge") }
                ]
            }
        }

        SetRow {
            title: qsTr("How long they stay")
            // TRK-3664: the card now SHOWS this. A hairline along its bottom
            // edge drains over exactly this many seconds, and it stops while
            // the pointer is anywhere over the stack — so the number below is
            // a floor on reading time, not a race against it.
            sub: qsTr("Before a toast fades on its own. Hovering the stack holds it, and urgent ones ignore it entirely.")

            SetSlider {
                key: "toast_seconds"
                tone: page.tone
                from: 2; to: 20; snap: 1; defaultValue: 6
                suffix: " s"
            }
        }

        // ── TRK-3664 · the stack cap ────────────────────────────────────
        // The surface caps itself so a burst cannot become a wall. The oldest
        // card closes, never the newest arrival, and the ones that went are
        // counted on a pill at the far end of the stack. Nothing is lost
        // either way: the record is in the flyout.
        SetRow {
            title: qsTr("How many at once")
            sub: qsTr("Past this the oldest card closes and a counted pill takes its place. Every one is still in the panel.")

            SetSlider {
                key: "toast_stack"
                tone: page.tone
                from: 1; to: 5; snap: 1; defaultValue: 3
            }
        }

        SetRow {
            title: qsTr("Corner")
            sub: qsTr("Bottom of the screen only — left or right. Top corners covered the tab strip.")

            SetChoice {
                tone: page.tone
                value: (page.corner === "bottom-left") ? "bottom-left" : "bottom-right"
                options: [
                    { value: "bottom-right", label: qsTr("Bottom right") },
                    { value: "bottom-left",  label: qsTr("Bottom left") }
                ]
                onChosen: function (v) { SettingsStore.setValue("toast_corner", v); }
            }
        }

        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Uses the build's own notification sound")

            SetSwitch {
                tone: page.tone
                checked: page.soundOn
                // TRK-3423: this used to also write `notify_sound` — a key with
                // ZERO readers anywhere in the tree, a second spelling of this
                // one fact (the WIP-108 shape). One key now.
                onToggled: function (v) { SettingsStore.setValue("ui_sound_notify", v); }
            }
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

        SetRow {
            title: qsTr("App buttons")
            sub: qsTr("Reply, Snooze, Open — the app's own actions, as chips on the card. Apps that offer none simply do not show any.")

            SetSwitch {
                tone: page.tone
                checked: page.actionsOn
                onToggled: function (v) { SettingsStore.setValue("toast_actions", v); }
            }
        }

        SetRow {
            title: qsTr("Time left")
            sub: qsTr("A hairline along the card's bottom edge, draining as its time runs out. Held still while you hover the stack.")

            SetSwitch {
                tone: page.tone
                checked: page.dwellOn
                onToggled: function (v) { SettingsStore.setValue("toast_dwell", v); }
            }
        }

        // The toast honours `reduced_motion` (TRK-3664): no slide-in, no
        // grow-and-collapse, and no draining hairline — the dwell TIMING is
        // unchanged, only the animation of it. The switch lives on
        // Accessibility and this is the pointer to it, not a second copy.
        SetRow {
            title: qsTr("Motion")
            sub: page.stillOn
                 ? qsTr("Reduce motion is on — cards appear and go without animating. The switch is in Accessibility ▸ Reduce motion.")
                 : qsTr("Cards grow into the stack and collapse out of it. The switch is in Accessibility ▸ Reduce motion.")
            navigates: true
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

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("When you join a network, leave it, or a join fails")

            SetSwitch {
                key: "notify_wifi"
                defaultValue: true
                tone: page.tone
            }
        }

        // ── TRK-4135 · the wire ────────────────────────────────────────
        // Owner, 2026-09-14: "... or lose network or it comes back".
        //
        // Wi-Fi had a card for joining, leaving and failing. Ethernet had
        // none: LinkWatch was Wi-Fi-only for anything network-shaped, so
        // pulling the cable was the one connectivity event on the machine
        // that happened in complete silence.
        SetRow {
            title: qsTr("Wired")
            sub: qsTr("When an ethernet cable or a dock's network port comes up or goes down")

            SetSwitch {
                key: "notify_wired"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            title: qsTr("Bluetooth")
            sub: qsTr("When a device connects or disconnects — headphones especially")

            SetSwitch {
                key: "notify_bluetooth"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            title: qsTr("Battery")
            sub: qsTr("At 20%, at 10%, and when the charger is unplugged")

            SetSwitch {
                tone: page.tone
                checked: page.battOn
                onToggled: function (v) { SettingsStore.setValue("notify_battery", v); }
            }
        }

        SetRow {
            title: qsTr("Updates")
            sub: qsTr("Available updates already toast from the checker. Install lives under Updates.")
            navigates: true
            onActivated: Bus.openSettings("updates")
        }
    }

    // TRK-1261 / TRK-3135 — keys this page WRITES. notify_dnd is written
    // by Sys.qml (one bool, many toggles), not here — 13r81 would fail if
    // it sat on this Reset row. usb_notify stays on the USB page (TRK-3423).
    // notify_updates is not a key: nyxus-update-check already toasts.
    SetResetRow {
        what: qsTr("Notifications")
        // TRK-3423: `notify_sound` (reader-less twin, no longer written) and
        // `usb_notify` (USB page owns it now) are off this list with their
        // writes — 13r81 holds the two sides equal.
        // TRK-3664 adds the three the redesigned card brought with it.
        keys: ["toast_seconds", "toast_stack", "toast_corner", "toast_actions",
               "toast_dwell", "ui_sound_notify", "notify_battery",
               "notify_wifi", "notify_bluetooth", "notify_wired",
               "osd_position", "notifications"]   // TRK-4300: quiet-hours block
    }
}
