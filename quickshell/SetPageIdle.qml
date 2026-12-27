pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Ease of Access ▸ Keep awake.
// Nested `power` object in settings.json. Prefs / Screensaver read
// saver_on, saver_secs and lock_secs. TRK-4210: the old comment named a
// hypridle generator that is not in this repo or on the owner's machine, so
// lock_secs was a stored number with no actor. The shell now owns the idle
// timers and still hands locking to nyxus-lock-guard.
// T-0125: the screensaver's switch and delay are set on Wallpaper. This page
// shows them (the two timers are one story) and writes lock_secs only.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Keep awake")
    blurb: qsTr("When the screensaver and the lock screen take over.")

    readonly property var power: {
        var p = SettingsStore.value("power", null);
        if (p && typeof p === "object")
            return {
                saver_on: p.saver_on === undefined ? 1 : p.saver_on,
                saver_secs: p.saver_secs === undefined ? 300 : p.saver_secs,
                lock_secs: p.lock_secs === undefined ? 600 : p.lock_secs
            };
        return { saver_on: 1, saver_secs: 300, lock_secs: 600 };
    }

    // The lock timer and nothing else: the rest of the stored object (the screensaver's two numbers) goes back as it was.
    function setLock(secs) {
        var next = { saver_on: 1, saver_secs: 300 }, p = SettingsStore.value("power", null);
        if (p && typeof p === "object")
            for (var k in p) next[k] = p[k];
        next.lock_secs = secs;
        SettingsStore.setValue("power", next);
    }

    readonly property bool saverOn: Number(page.power.saver_on) !== 0
    readonly property int saverSecs: Number(page.power.saver_secs)
    // TRK-4210 · 0 IS A REAL ANSWER, NOT AN OUT-OF-RANGE ONE.
    // Giving lock_secs an actor (Screensaver.qml) turned a stored number into
    // a machine that locks itself. Clamping the slider to 60..3600 would have
    // meant no way to say "never" — a setting the owner cannot switch off is
    // the same defect this pass exists to remove. 0 is off, and Screensaver's
    // `lockWanted: Prefs.lockSecs > 0` already reads it that way.
    readonly property int lockSecs: {
        var v = Number(page.power.lock_secs);
        if (v !== v)
            v = 600;
        v = Math.round(v);
        if (v <= 0)
            return 0;
        return Math.max(60, Math.min(3600, v));
    }
    readonly property bool lockOn: page.lockSecs > 0
    // Remembers the last real timeout so flicking the switch off and back on
    // returns to the owner's number instead of silently resetting to ten.
    property int lastLock: 600
    onLockSecsChanged: if (page.lockSecs > 0) page.lastLock = page.lockSecs;

    // Minutes, as a person reads a timeout ("5 min", "1 h 30 min"); the slider used to print "300 s".
    function _mins(sec) {
        var m = Math.round(Number(sec) / 60);
        if (m < 60) return qsTr("%1 min").arg(m);
        var h = Math.floor(m / 60), r = m % 60;
        return r === 0 ? qsTr("%1 h").arg(h) : qsTr("%1 h %2 min").arg(h).arg(r);
    }

    // DIRECTION A (Settings batch 1, 2026-11-28): the summary row is gone. It read "Lock after"
    // and stopped (its value had nowhere to go), carried a bare "17%" bar (the lock time as a
    // share of an hour) and an "Armed" chip beside it. Each timer now says its own value in its
    // own row, in minutes; the screensaver and the lock are a section each.
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            // T-0244: while the flyout's Keep awake switch holds the timers, the hero says SO —
            // not "Rests after 5 min" with an ok chip while nothing will rest or lock at all.
            art: "saver"; artState: ({ on: page.saverOn && !Sys.keepAwake })
            title: Sys.keepAwake ? qsTr("Held awake right now")
                 : !page.saverOn && !page.lockOn ? qsTr("The screen never rests") : !page.lockOn ? qsTr("Rests, but never locks") : !page.saverOn ? qsTr("Locks after %1").arg(page._mins(page.lockSecs)) : qsTr("Rests after %1, locks after %2").arg(page._mins(page.saverSecs)).arg(page._mins(page.lockSecs))
            status: Sys.keepAwake ? qsTr("Keep awake is on") : page.lockOn ? qsTr("Locks by itself") : qsTr("Never locks")
            statusTone: Sys.keepAwake ? "hot" : page.lockOn ? "ok" : "hot"
            sub: Sys.keepAwake ? qsTr("The Keep awake switch in the flyout is holding off the screensaver and the lock. The timers below resume when you switch it off.")
               : page.lockOn && page.saverOn && page.lockSecs < page.saverSecs ? qsTr("The lock comes first, so you will not see the screensaver") : qsTr("Counted from the last time you touched the mouse or the keyboard")
            live: SetIdleLine { saver: !Sys.keepAwake && page.saverOn ? page.saverSecs : 0; lock: Sys.keepAwake ? 0 : page.lockSecs }
            SetButton { text: qsTr("Let it rest"); icon: "saver"; visible: Sys.keepAwake; onClicked: Sys.toggleKeepAwake() }
            SetButton { text: qsTr("Lock screen"); icon: "lock"; onClicked: Bus.openSettings("screenlock") }
            SetButton { text: qsTr("Power"); icon: "bolt"; onClicked: Bus.openSettings("power") }
        }
    }
    SetCard {
        heading: qsTr("Screensaver")
        tone: page.tone

        SetRow {
            disc: "preferences-desktop-screensaver"
            title: qsTr("Screensaver")
            sub: page.saverOn ? qsTr("On after %1 idle · set on Wallpaper").arg(page._mins(page.saverSecs))
                              : qsTr("Off · set on Wallpaper")
            navigates: true
            onActivated: Bus.openSettings("wallpaper")
        }
    }

    SetCard {
        heading: qsTr("Lock")
        tone: page.tone
        note: qsTr("Ten minutes to the lock, unless you change it. The Keep awake switch in the flyout holds off dimming, the screensaver, the lock, screen off and sleep until you switch it off.")

        SetRow {
            icon: "lock"
            title: qsTr("Lock automatically")
            sub: page.lockOn ? (Sys.keepAwake ? qsTr("On · locks after %1 idle · held by Keep awake right now").arg(page._mins(page.lockSecs))
                                              : qsTr("On · locks after %1 idle").arg(page._mins(page.lockSecs)))
                             : qsTr("Off · the screen locks only when you lock it")
            SetSwitch {
                tone: page.tone
                checked: page.lockOn
                onToggled: function (v) { page.setLock(v ? page.lastLock : 0); }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Lock after")
            sub: qsTr("How long the computer sits idle before it locks")
            available: page.lockOn
            unavailableReason: qsTr("Turn on Lock automatically first")

            SetSlider {
                width: 220
                from: 60
                to: 3600
                snap: 60
                live: false
                format: function (v) { return qsTr("%1 min").arg(Math.round(v / 60)); }
                value: page.lockOn ? page.lockSecs : page.lastLock
                tone: page.tone
                onReleased: function (v) { page.setLock(Math.round(v)); }
            }
        }

        SetRow {
            disc: "system-lock-screen"
            title: qsTr("Lock screen")
            sub: qsTr("What shows while the screen is locked")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }
    }

    // TRK-1261: this page's setting is inside the nested `power` object, and Reset clears whole keys. The screensaver is in
    // the same object and is set on Wallpaper, so its two numbers are put back after the clear: only the lock timer resets.
    property var stored: null        // the object as it last stood in the file; a clear leaves it (there is nothing to read)
    function remember() {
        var p = SettingsStore.value("power", null);
        if (p && typeof p === "object")
            page.stored = p;
    }
    function keepSaver() {
        var next = {};
        for (var k in page.stored)
            if (k !== "lock_secs") next[k] = page.stored[k];
        next.lock_secs = 600;
        SettingsStore.setValue("power", next);
    }
    onPowerChanged: page.remember()
    Component.onCompleted: page.remember()
    SetResetRow {
        what: qsTr("Keep awake")
        keys: ["power"]
        visible: page.lockSecs !== 600
        onCleared: page.keepSaver()
    }
}
