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
import "NotifyRules.js" as NotifyRules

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
    readonly property bool soundOn: Prefs.uiSounds && Prefs.uiSoundNotify
    readonly property bool usbOn: SettingsStore.boolValue("usb_notify", true)
    readonly property bool battOn: SettingsStore.boolValue("notify_battery", true)

    // TRK-3664 — the redesigned toast's own dials. Clamped the same way
    // Toasts.qml clamps them, so the page and the surface cannot disagree
    // about what a hand-edited settings.json means.
    readonly property int toastStack: Math.max(1, Math.min(5,
        Math.round(SettingsStore.numberValue("toast_stack", 3))))
    readonly property bool actionsOn: SettingsStore.boolValue("toast_actions", true)
    // T-0030: the bar's live stage (Bar.liveStageOn reads the same key).
    readonly property bool liveStageOn: SettingsStore.boolValue("bar_live_stage", true)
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
        // the live Sys answers this; a host without it (a preview) is never in quiet hours
        return typeof Sys.quietHoursActive === "function" ? Sys.quietHoursActive() : false;
    }

    function _toggle(key, fallback) {
        SettingsStore.setValue(key, !SettingsStore.boolValue(key, fallback));
    }

    // DIRECTION A (Settings batch 1, 2026-11-28): the "Inbox" summary row is gone (its green "Open"
    // chip read as a status on a row that looked like a link; its sparkline of hourly arrivals had
    // no place in a row and was never drawn, so the hourly refresh that fed it went with it). The
    // waiting count is on the Recent notifications row, every row has the glyph of what it is
    // about, and the desktop's own announcements are named as such (the section was "What may
    // interrupt you", beside "Interruptions").

    // T-0242: the shell has stamped every arrival for 24 h all along (Sys.notifArrivals,
    // kept across restarts); the page never asked. Check fault 6: "Today" means the day on the
    // clock, not the last 24 hours — the stamps cover 24 h, so everything since local midnight is
    // in them: one bucket per hour since midnight, the running hour last. Touching
    // Sys.notifArrivals redraws on each arrival; _minuteTick rolls the day over at midnight.
    readonly property var dayArrivals: {
        var _ = Sys.notifArrivals;
        var __ = page._minuteTick;
        var list = Sys.notifArrivals || [];
        var now = new Date();
        var midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        var hours = now.getHours() + 1;
        var b = [];
        for (var h = 0; h < hours; h++) b.push(0);
        for (var i = 0; i < list.length; i++) {
            var k = Math.floor((Number(list[i]) - midnight) / 3600000);
            if (k >= 0 && k < hours) b[k] += 1;
        }
        return b;
    }
    readonly property int dayCount: { var t = 0, b = page.dayArrivals; for (var i = 0; i < b.length; i++) t += b[i]; return t; }

    // ══ INTERRUPTIONS ══════════════════════════════════════════════════
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property bool held: Sys.dnd || page.quietNow || Sys.autoDnd === true
            art: "bell"; artState: ({ on: !held, n: page.liveCount })
            title: Sys.dnd ? qsTr("Do Not Disturb is on") : page.quietNow ? qsTr("Quiet hours") : Sys.autoDnd === true ? qsTr("Waiting for fullscreen to end") : page.liveCount === 0 ? qsTr("Nothing is waiting") : page.liveCount === 1 ? qsTr("1 notification is waiting") : qsTr("%1 notifications are waiting").arg(page.liveCount)
            status: held ? qsTr("Holding") : qsTr("Letting through"); statusTone: held ? "dim" : "ok"
            sub: Sys.dnd ? qsTr("Everything waits in the list until you turn it off") : page.quietNow ? qsTr("Everything waits until %1").arg(page._timeLabel(page.quietTo)) : page.quietOn ? qsTr("Quiet from %1 to %2 every day").arg(page._timeLabel(page.quietFrom)).arg(page._timeLabel(page.quietTo)) : qsTr("They appear as they arrive")
            reads: [
                { label: qsTr("Waiting"), value: String(page.liveCount), note: page.liveCount === 0 ? qsTr("all seen") : qsTr("open the list"), go: function () { Bus.openSettings("@notify"); } },
                { label: qsTr("Today"), value: String(page.dayCount), spark: page.dayArrivals,
                  note: page.dayCount === 0 ? qsTr("none arrived since midnight") : qsTr("each point an hour since midnight") },
                { label: qsTr("On screen"), value: String(page.toastSecs), unit: "s", note: qsTr("up to %1 at once").arg(page.toastStack) },
                { label: qsTr("Sound"), value: page.soundOn ? qsTr("On") : qsTr("Off"), note: page.soundOn ? qsTr("a soft chime") : qsTr("they arrive silently") },
                { label: qsTr("Urgent"), value: page.urgentThrough ? qsTr("Always") : qsTr("Waits too"), note: qsTr("critical notices") } ]
            SetButton { text: Sys.dnd ? qsTr("Let them through") : qsTr("Do Not Disturb"); icon: Sys.dnd ? "bell" : "moon"; onClicked: Sys.dnd = !Sys.dnd }
            SetButton { text: qsTr("Recent notifications"); icon: "list"; onClicked: Bus.openSettings("@notify") }
        }
    }
    SetCard {
        heading: qsTr("Interruptions")
        summary: Sys.dnd ? qsTr("Do Not Disturb") : (page.quietNow ? qsTr("Quiet hours") : "")
        summaryTone: "dim"
        tone: page.tone
        note: qsTr("Do Not Disturb stays on after a restart. Reminders wait with the rest; ")
              + qsTr("alarms and timers always ring. Quiet hours set elsewhere ")
              + qsTr("are the same schedule, not a second one.")

        // Redesign build phase: the header's bell is not in the approved header, so the list of
        // what arrived opens from here (the drawer is the same one the bell opened).
        SetRow {
            icon: "bell"
            title: qsTr("Recent notifications")
            sub: page.liveCount === 0 ? qsTr("Nothing waiting · see what arrived, and clear it")
                                      : qsTr("Waiting for you · see them, and clear them")
            valueText: page.liveCount > 0 ? String(page.liveCount) : ""
            navigates: true
            onActivated: Bus.openSettings("@notify")
        }

        SetRow {
            icon: "bell-off"
            title: qsTr("Do Not Disturb")
            sub: Sys.dnd
                 ? qsTr("On · notifications wait · stays on after a restart")
                 : qsTr("Off · notifications appear as they arrive")

            SetSwitch {
                tone: page.tone
                checked: Sys.dnd
                onToggled: function (v) { Sys.dnd = v; }
            }
        }

        SetRow {
            icon: "bell-off"
            title: qsTr("Pause while something is fullscreen")
            sub: SettingsStore.boolValue("notify_auto_dnd", true)
                 ? (Sys.autoDnd ? qsTr("On · a fullscreen window is in front, so notifications wait")
                                : qsTr("On · notifications wait while a game, film or presentation is fullscreen"))
                 : qsTr("Off · notifications appear over fullscreen windows")

            SetSwitch {
                tone: page.tone
                key: "notify_auto_dnd"
                defaultValue: true
            }
        }

        SetRow {
            icon: "moon"
            title: qsTr("Quiet hours")
            sub: !page.quietOn
                 ? qsTr("Off · turn on to hold notifications on a nightly schedule")
                 : page.quietNow
                   ? qsTr("On now · notifications wait until %1").arg(page._timeLabel(page.quietTo))
                   : qsTr("Every day from %1 to %2").arg(page._timeLabel(page.quietFrom))
                                                      .arg(page._timeLabel(page.quietTo))

            SetSwitch {
                tone: page.tone
                checked: page.quietOn
                onToggled: function (v) { page.writeQuiet("quiet_hours", v); }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Quiet from")
            sub: qsTr("When the quiet window starts")
            available: page.quietOn
            unavailableReason: qsTr("Turn on Quiet hours first")

            SetChoice {
                tone: page.tone
                value: page.quietFrom
                options: page.timeOptions(page.quietFrom)
                onChosen: function (v) { page.writeQuiet("quiet_from", String(v)); }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Quiet until")
            sub: page.quietFrom === page.quietTo
                 ? qsTr("Start and end are the same, so quiet hours never begin")
                 : qsTr("When notifications come back")
            available: page.quietOn
            unavailableReason: qsTr("Turn on Quiet hours first")

            SetChoice {
                tone: page.tone
                value: page.quietTo
                options: page.timeOptions(page.quietTo)
                onChosen: function (v) { page.writeQuiet("quiet_to", String(v)); }
            }
        }

        SetRow {
            icon: "warn"
            title: qsTr("Let urgent ones through")
            sub: qsTr("Critical notifications still appear during Do Not Disturb and quiet hours. Alarms and timers always do")

            SetSwitch {
                tone: page.tone
                checked: page.urgentThrough
                onToggled: function (v) { page.writeQuiet("alarms_always", v); }
            }
        }

        SetRow {
            disc: "system-lock-screen"
            title: qsTr("Lock screen")
            sub: qsTr("Notifications and media while locked · the switches are on Lock screen")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }
    }

    // ══ PER-APP RULES (Q-038 / AUD-025) ════════════════════════════════
    // Every app that has sent a notification here (and any you pre-set) with its own Allow and
    // Sound. The rules are `notify_apps`, enforced in Sys.qml's one notification path. A blocked
    // app is silenced, not lost: its notifications are still in the inbox.
    property string appQuery: ""
    property string addName: ""
    property int _rulesTick: 0
    readonly property var appRules: { page._rulesTick; return SettingsStore.value("notify_apps", null); }
    readonly property var appNames: NotifyRules.filter(Sys.notifyApps, page.appQuery)
    readonly property var appSummary: NotifyRules.summary(Sys.notifyApps, page.appRules)
    readonly property string addError: page.addName.trim() === "" ? "" : NotifyRules.nameError(page.addName)

    SetCard {
        heading: qsTr("Apps")
        tone: page.tone
        summary: page.appSummary.total === 0 ? ""
                 : (page.appSummary.blocked > 0 ? qsTr("%1 blocked").arg(page.appSummary.blocked)
                    : page.appSummary.quiet > 0 ? qsTr("%1 silent").arg(page.appSummary.quiet)
                    : qsTr("%1 apps").arg(page.appSummary.total))
        summaryTone: "dim"
        note: qsTr("Each app can be allowed or blocked, and kept silent. A blocked app is not lost: what it sends still waits in Recent notifications. An app appears here once it has sent something.")

        SetRow {
            visible: page.appSummary.total > 0
            icon: "search"
            title: qsTr("Find an app")
            SetField {
                id: appFind
                placeholder: qsTr("Search apps")
                text: page.appQuery
                onEdited: function (t) { page.appQuery = t; }
            }
        }

        Repeater {
            model: page.appNames
            delegate: SetRow {
                id: ar
                required property var modelData
                icon: "bell"
                lead: SetAppIcon { icon: page.appIconFor(ar.modelData); name: String(ar.modelData); size: 32 }      // T-0166: the app's own icon
                title: String(ar.modelData)
                sub: NotifyRules.describe(page.appRules, ar.modelData)
                Row {
                    spacing: Theme.s4
                    SetButton {
                        visible: Sys.hasAppNotifyRule(ar.modelData)
                        text: qsTr("Reset")
                        second: true
                        small: true
                        ghost: true
                        onClicked: { Sys.clearAppNotifyRule(ar.modelData); page._rulesTick++; }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        renderType: Theme.textCrisp
                        text: qsTr("Sound")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.instTCap
                    }
                    SetSwitch {
                        tone: page.tone
                        checked: NotifyRules.sound(page.appRules, ar.modelData)
                        enabled: NotifyRules.allowed(page.appRules, ar.modelData)
                        onToggled: function (v) { Sys.setAppNotifyRule(ar.modelData, "sound", v); page._rulesTick++; }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        renderType: Theme.textCrisp
                        text: qsTr("Allow")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.instTCap
                    }
                    SetSwitch {
                        tone: page.tone
                        checked: NotifyRules.allowed(page.appRules, ar.modelData)
                        onToggled: function (v) { Sys.setAppNotifyRule(ar.modelData, "allow", v); page._rulesTick++; }
                    }
                }
            }
        }

        SetEmpty {
            visible: page.appSummary.total === 0
            icon: "bell"
            title: qsTr("No app has sent a notification yet")
            text: qsTr("One appears here as soon as it does. You can also set one up ahead of time below.")
        }
        SetEmpty {
            visible: page.appSummary.total > 0 && page.appNames.length === 0
            icon: "search"
            title: qsTr("No app matches")
            text: qsTr("Nothing is called that. Clear the search to see them all.")
        }

        SetRow {
            visible: page.appSummary.total > 0
            icon: "bell-off"
            title: qsTr("All apps")
            sub: qsTr("Allow or block every app at once. Critical alerts always get through.")
            Row {
                spacing: Theme.s3
                SetButton { text: qsTr("Allow all"); small: true; onClicked: { Sys.setAllAppNotify(true); page._rulesTick++; } }
                SetButton { text: qsTr("Block all"); small: true; danger: true; confirmText: qsTr("Block all apps"); onClicked: { Sys.setAllAppNotify(false); page._rulesTick++; } }
            }
        }

        SetRow {
            icon: "plus"
            title: qsTr("Set up an app ahead of time")
            sub: page.addError !== "" ? page.addError : qsTr("Type its name as its notifications show it")
            Row {
                spacing: Theme.s3
                SetField {
                    id: addField
                    placeholder: qsTr("App name")
                    invalid: page.addError !== ""
                    maximumLength: 64
                    text: page.addName
                    onEdited: function (t) { page.addName = t; }
                    onAccepted: addBtn.clicked()
                }
                SetButton {
                    id: addBtn
                    text: qsTr("Block it")
                    small: true
                    enabled: page.addName.trim() !== "" && page.addError === ""
                    onClicked: {
                        if (page.addName.trim() === "" || page.addError !== "") return;
                        Sys.setAppNotifyRule(page.addName.trim(), "allow", false);
                        page.addName = "";
                        page._rulesTick++;
                    }
                }
            }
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
            icon: "bell"
            title: qsTr("Show live alerts in bottom bar")
            sub: page.liveStageOn
                 ? qsTr("On · volume, brightness and everyday notifications show in the middle of the bar · ones with buttons, urgent ones, and any that arrive over a fullscreen window still open as cards")
                 : qsTr("Off · everything opens as a card or a popup")

            SetSwitch {
                tone: page.tone
                checked: page.liveStageOn
                onToggled: function (v) { SettingsStore.setValue("bar_live_stage", v); }
            }
        }

        SetRow {
            icon: "sound-mid"
            title: qsTr("Volume and brightness popup")
            // Redesign build phase: the popup sits just above the bar now (never over it, and no
            // longer halfway up the screen); this choice moves it along the bar.
            sub: (page.osdPlace === "center"
                  ? qsTr("Just above the bar, in the middle")
                  : page.osdPlace === "right"
                    ? qsTr("Just above the bar, on the right")
                    : qsTr("Just above the bar, on the left"))
                 + (page.liveStageOn ? " · " + qsTr("when the bar cannot show it itself") : "")

            SetChoice {
                key: "osd_position"
                defaultValue: "left"
                tone: page.tone
                options: [
                    { value: "left", label: qsTr("Left") },
                    { value: "center", label: qsTr("Centre") },
                    { value: "right", label: qsTr("Right") }
                ]
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("How long they stay")
            // TRK-3664: the card now SHOWS this. A hairline along its bottom
            // edge drains over exactly this many seconds, and it stops while
            // the pointer is anywhere over the stack — so the number below is
            // a floor on reading time, not a race against it.
            sub: qsTr("Before a notice fades · hovering holds it, urgent ones stay")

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
            icon: "layers"
            title: qsTr("How many at once")
            sub: qsTr("Beyond this the oldest closes · all stay in the panel")

            SetSlider {
                key: "toast_stack"
                tone: page.tone
                from: 1; to: 5; snap: 1; defaultValue: 3
            }
        }

        SetRow {
            icon: "screen"
            title: qsTr("Corner")
            sub: qsTr("Bottom left or bottom right of the screen")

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
            icon: page.soundOn ? "sound-high" : "sound-off"
            title: qsTr("Sound")
            sub: qsTr("Plays the standard notification sound")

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
              + (Theme.mxBleed ? qsTr("Urgent notifications have a dot on their icon and no line counting down, ")
                               : qsTr("Urgent notifications have a tall ember bar instead of a short ice tick, "))
              + qsTr("so you can tell them apart by shape before colour. ")
              + qsTr("They never fade on a timer.")

        SetRow {
            icon: "menu"
            title: qsTr("App buttons")
            sub: qsTr("Reply, Snooze, Open and other actions from the app · shown only if the app offers them")

            SetSwitch {
                tone: page.tone
                checked: page.actionsOn
                onToggled: function (v) { SettingsStore.setValue("toast_actions", v); }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Time left")
            sub: qsTr("A thin line along the bottom that shrinks as time runs out · paused on hover")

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
            icon: "wind"
            title: qsTr("Motion")
            sub: page.stillOn
                 ? qsTr("Reduce motion is on · cards appear and go without animating")
                 : qsTr("Cards slide into the stack · Reduce motion in Accessibility turns this off")
            navigates: true
            onActivated: Bus.openSettings("access")
        }
    }

    // ══ WHAT MAY INTERRUPT ═════════════════════════════════════════════
    SetCard {
        heading: qsTr("Desktop announcements")
        tone: page.tone
        note: qsTr("These are the desktop's own announcements. Apps send their own notifications, and those follow Do Not Disturb.")

        // TRK-3423: `usb_notify` is OWNED by the USB page now — it has the
        // switch, the automount pair it belongs beside, and the reset row.
        // Two pages writing one key meant this page's Reset silently reset
        // a USB setting, and USB had no reset at all.
        SetRow {
            icon: "usb"
            title: qsTr("Removable drives")
            sub: page.usbOn ? qsTr("On · set in USB & removable devices")
                            : qsTr("Off · set in USB & removable devices")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }

        SetRow {
            icon: "wifi"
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
            disc: "network-wired"
            title: qsTr("Wired")
            sub: qsTr("When a network cable is plugged in or removed")

            SetSwitch {
                key: "notify_wired"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "bt"
            title: qsTr("Bluetooth")
            sub: qsTr("When a device connects or disconnects, such as headphones")

            SetSwitch {
                key: "notify_bluetooth"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "battery"
            title: qsTr("Battery")
            sub: qsTr("At 20%, at 10%, and when the charger is unplugged")

            SetSwitch {
                tone: page.tone
                checked: page.battOn
                onToggled: function (v) { SettingsStore.setValue("notify_battery", v); }
            }
        }

        SetRow {
            icon: "disk"
            title: qsTr("Low disk space")
            sub: qsTr("At 10%, 5% and 2% free · the toast opens Free up space")

            SetSwitch {
                key: "disk_warn"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("What changed after an update")
            sub: qsTr("Once after an update: what was updated, and whether to restart")

            SetSwitch {
                key: "notify_update_report"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Restart to finish updating")
            sub: qsTr("One reminder when an update needs a restart · the card in Updates always shows it")

            SetSwitch {
                key: "notify_restart_prompt"
                defaultValue: true
                tone: page.tone
            }
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Updates")
            sub: qsTr("New updates are announced here · install them in Updates")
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
        keys: ["notify_auto_dnd", "toast_seconds", "toast_stack", "toast_corner", "toast_actions",
               "toast_dwell", "ui_sound_notify", "notify_battery",
               "notify_wifi", "notify_bluetooth", "notify_wired", "disk_warn", "notify_update_report", "notify_restart_prompt",
               "osd_position", "bar_live_stage", "notifications",   // TRK-4300: quiet-hours block
               // F-D3-04 (T-0049): the per-app rules. This page changes them through Sys.setAppNotifyRule /
               // clearAppNotifyRule / setAllAppNotify, so no literal write here names the key and the Reset
               // left every muted app muted. Sys reads the key on each notification, so the reset is live.
               "notify_apps"]
    }
}
