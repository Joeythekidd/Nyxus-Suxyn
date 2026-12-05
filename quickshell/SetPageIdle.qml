pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Ease of Access ▸ Keep awake.
// Nested `power` object in settings.json. Prefs / Screensaver read
// saver_on, saver_secs, lock_secs and (Q-031) display_secs / display_secs_battery. TRK-4210: the old comment named a
// hypridle generator that is not in this repo or on the owner's machine, so
// lock_secs was a stored number with no actor. The shell now owns the idle
// timers and still hands locking to nyxus-lock-guard.
import Quickshell
import QtQuick
import "PowerRule.js" as PowerRule

SetPage {
    id: page
    property var entry: null
    title: qsTr("Keep awake")
    blurb: qsTr("When the screen turns off, and when the screensaver and the lock screen take over.")

    // Every key of the `power` object, defaults filled in. Q-031: the object now also carries the screen-off times
    // (display_secs / display_secs_battery, 0 = never) and heat_toast, and a write keeps every key it did not
    // change: the old three-key write would have dropped the new ones (and anything a later page adds).
    readonly property var defaults: ({ saver_on: 1, saver_secs: 300, lock_secs: 600,
                                       display_secs: 600, display_secs_battery: 600, heat_toast: 1 })
    readonly property var power: {
        var p = SettingsStore.value("power", null);
        var out = {};
        var k;
        if (p && typeof p === "object")
            for (k in p)
                out[k] = p[k];
        for (k in page.defaults)
            if (out[k] === undefined)
                out[k] = page.defaults[k];
        return out;
    }

    function writePower(next) {
        var out = {};
        var k;
        for (k in page.power)
            out[k] = page.power[k];
        for (k in next)
            out[k] = next[k];
        SettingsStore.setValue("power", out);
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

    // ── screen off (Q-031, decision #4) ──
    // 0 is "never", as for the lock. The two times are independent; the switch turns both on or off together and
    // remembers the last real values so off-and-on again returns to them.
    function _secs(v, dflt) {
        var n = Math.round(Number(v));
        if (n !== n)
            n = dflt;
        return n <= 0 ? 0 : Math.max(60, Math.min(3600, n));
    }
    readonly property int displayAc: page._secs(page.power.display_secs, 600)
    readonly property int displayBattery: page._secs(page.power.display_secs_battery, 600)
    readonly property bool displayOn: page.displayAc > 0 || page.displayBattery > 0
    property int lastDisplayAc: 600
    property int lastDisplayBattery: 600
    onDisplayAcChanged: if (page.displayAc > 0) page.lastDisplayAc = page.displayAc;
    onDisplayBatteryChanged: if (page.displayBattery > 0) page.lastDisplayBattery = page.displayBattery;
    readonly property bool hasBattery: Sys.hasBattery === true
    // Q-031 r1 (D5): with the lock on, the screen goes dark only after the computer has locked. A display time
    // shorter than the lock time therefore means "right after the lock", and the page says so.
    readonly property bool acWaits: page.lockOn && PowerRule.waitsForLock(page.displayAc, page.lockSecs)
    readonly property bool batteryWaits: page.lockOn && PowerRule.waitsForLock(page.displayBattery, page.lockSecs)
    function _offWords(secs) {
        if (secs <= 0)
            return qsTr("never");
        return page.lockOn && PowerRule.waitsForLock(secs, page.lockSecs)
            ? qsTr("right after the lock (%1)").arg(page._mins(page.lockSecs)) : qsTr("after %1").arg(page._mins(secs));
    }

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
    SetCard {
        heading: qsTr("Screensaver")
        tone: page.tone
        note: qsTr("Five minutes to the screensaver, ten to the lock, unless you change it. The Keep awake switch in the flyout pauses both for one session.")

        SetRow {
            disc: "preferences-desktop-screensaver"
            title: qsTr("Screensaver")
            sub: page.saverOn ? qsTr("On · appears after %1 idle").arg(page._mins(page.saverSecs))
                              : qsTr("Off · the screen stays as it is")
            SetSwitch {
                tone: page.tone
                checked: page.saverOn
                onToggled: function (v) {
                    var p = page.power;
                    p.saver_on = v ? 1 : 0;
                    page.writePower(p);
                }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Start after")
            sub: qsTr("How long the computer sits idle first")
            available: page.saverOn
            unavailableReason: qsTr("Turn on the screensaver first")

            SetSlider {
                width: 220
                from: 60
                to: 1800
                snap: 60
                live: false
                format: function (v) { return qsTr("%1 min").arg(Math.round(v / 60)); }
                value: page.saverSecs
                tone: page.tone
                onReleased: function (v) {
                    var p = page.power;
                    p.saver_secs = Math.round(v);
                    page.writePower(p);
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Screen")
        tone: page.tone
        note: qsTr("Only the screen goes dark: the computer keeps running and does not go to sleep. A playing video, a call, a full-screen window or Keep awake keeps it on, and any key or mouse movement brings it back.")
              + (page.lockOn ? " " + qsTr("It never goes dark before the lock: the computer locks first, then the screen turns off.") : "")

        SetRow {
            icon: "screen"
            title: qsTr("Turn the screen off")
            sub: !page.displayOn ? qsTr("Off · the screen stays on while the computer is idle")
                 : page.hasBattery
                   ? qsTr("On · plugged in %1, on battery %2")
                         .arg(page._offWords(page.displayAc)).arg(page._offWords(page.displayBattery))
                   : qsTr("On · %1").arg(page._offWords(page.displayAc))
            SetSwitch {
                tone: page.tone
                checked: page.displayOn
                onToggled: function (v) {
                    page.writePower(v ? { display_secs: page.lastDisplayAc, display_secs_battery: page.lastDisplayBattery }
                                      : { display_secs: 0, display_secs_battery: 0 });
                }
            }
        }

        SetRow {
            icon: "clock"
            title: page.hasBattery ? qsTr("When plugged in, after") : qsTr("Turn off after")
            sub: page.acWaits ? qsTr("Waits for the lock: turns off right after it locks, at %1").arg(page._mins(page.lockSecs))
                              : qsTr("How long the computer sits idle first")
            available: page.displayOn
            unavailableReason: qsTr("Switch on “Turn the screen off” first")

            SetSlider {
                width: 220
                from: 60
                to: 3600
                snap: 60
                live: false
                format: function (v) { return page._mins(v); }
                value: page.displayAc > 0 ? page.displayAc : page.lastDisplayAc
                tone: page.tone
                onReleased: function (v) {
                    var n = Math.round(v);
                    page.writePower(page.hasBattery ? { display_secs: n } : { display_secs: n, display_secs_battery: n });
                }
            }
        }

        SetRow {
            visible: page.hasBattery
            icon: "plug"
            title: qsTr("On battery, after")
            sub: page.batteryWaits ? qsTr("Waits for the lock: turns off right after it locks, at %1").arg(page._mins(page.lockSecs))
                                   : qsTr("A shorter time saves battery")
            available: page.displayOn
            unavailableReason: qsTr("Switch on “Turn the screen off” first")

            SetSlider {
                width: 220
                from: 60
                to: 3600
                snap: 60
                live: false
                format: function (v) { return page._mins(v); }
                value: page.displayBattery > 0 ? page.displayBattery : page.lastDisplayBattery
                tone: page.tone
                onReleased: function (v) { page.writePower({ display_secs_battery: Math.round(v) }); }
            }
        }
    }

    SetCard {
        heading: qsTr("Lock")
        tone: page.tone

        SetRow {
            icon: "lock"
            title: qsTr("Lock automatically")
            sub: page.lockOn ? qsTr("On · locks after %1 idle").arg(page._mins(page.lockSecs))
                             : qsTr("Off · the screen locks only when you lock it")
            SetSwitch {
                tone: page.tone
                checked: page.lockOn
                onToggled: function (v) {
                    var p = page.power;
                    p.lock_secs = v ? page.lastLock : 0;
                    page.writePower(p);
                }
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
                onReleased: function (v) {
                    var p = page.power;
                    p.lock_secs = Math.round(v);
                    page.writePower(p);
                }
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

    // TRK-1261 — this page writes the nested `power` object; the object is the setting.
    SetResetRow {
        what: qsTr("Keep awake")
        keys: ["power"]
    }
}
