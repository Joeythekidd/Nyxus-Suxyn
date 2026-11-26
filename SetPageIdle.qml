pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Ease of Access ▸ Keep awake.
// Nested `power` object in settings.json. Prefs / Screensaver read
// saver_on, saver_secs and lock_secs. TRK-4210: the old comment named a
// hypridle generator that is not in this repo or on the owner's machine, so
// lock_secs was a stored number with no actor. The shell now owns the idle
// timers and still hands locking to nyxus-lock-guard.
import Quickshell
import QtQuick

SetPage {
    id: page
    property var entry: null
    title: qsTr("Keep awake")
    blurb: qsTr("When the screensaver and the lock take over.")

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

    function writePower(next) {
        SettingsStore.setValue("power", {
            saver_on: next.saver_on,
            saver_secs: next.saver_secs,
            lock_secs: next.lock_secs
        });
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

    function _dur(sec) {
        if (sec <= 0) return "—";
        return sec % 60 === 0 ? String(sec / 60) : (sec / 60).toFixed(1);
    }

    SetInstGeneric {
        label: qsTr("Idle")
        status: (page.saverOn || page.lockOn) ? qsTr("Armed") : qsTr("Awake")
        level: (page.saverOn || page.lockOn) ? 0 : -1
        live: (page.saverOn || page.lockOn) ? qsTr("timers run from the shell") : qsTr("both timers are off")
        readouts: [
            { label: qsTr("Screensaver"), value: page.saverOn ? page._dur(page.saverSecs) : qsTr("Off"), unit: page.saverOn ? "min" : "" },
            { label: qsTr("Lock"), value: page.lockOn ? page._dur(page.lockSecs) : qsTr("Off"), unit: page.lockOn ? "min" : "" }
        ]
        pipFrac: page.lockOn ? Math.min(1, page.lockSecs / 3600) : (page.saverOn ? Math.min(1, page.saverSecs / 1800) : -1)
        pipLeft: page.lockOn ? qsTr("Lock after") : qsTr("Screensaver after")
        pipRight: page.lockOn ? page._dur(page.lockSecs) + " min" : page._dur(page.saverSecs) + " min"
    }

    SetCard {
        heading: qsTr("Idle")
        tone: page.tone
        note: qsTr("Five minutes to the screensaver, ten to the lock, unless you change it. The shell reads these timers live; locking still goes through nyxus-lock-guard. The flyout Keep Awake switch inhibits this for one session.")

        SetRow {
            title: qsTr("Screensaver")
            sub: qsTr("Shows after the machine sits idle")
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
            title: qsTr("Wait")
            sub: qsTr("Idle time before the screensaver appears")
            available: page.saverOn
            unavailableReason: qsTr("Screensaver is off")

            SetSlider {
                from: 60
                to: 1800
                snap: 60
                live: false
                suffix: " s"
                value: page.saverSecs
                tone: page.tone
                onReleased: function (v) {
                    var p = page.power;
                    p.saver_secs = Math.round(v);
                    page.writePower(p);
                }
            }
        }

        SetRow {
            title: qsTr("Auto lock")
            sub: qsTr("Lock the screen after the machine sits idle")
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
            title: qsTr("Lock")
            sub: qsTr("Idle time before the lock screen takes over")
            available: page.lockOn
            unavailableReason: qsTr("Auto lock is off")

            SetSlider {
                from: 60
                to: 3600
                snap: 60
                live: false
                suffix: " s"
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
            title: qsTr("Lock screen")
            sub: qsTr("Earth, moon, and what shows while locked")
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
