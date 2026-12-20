pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Ease of Access ▸ Keep awake.
// Nested `power` object in settings.json. Prefs / Screensaver read
// saver_on, saver_secs and lock_secs. TRK-4210: the old comment named a
// hypridle generator that is not in this repo or on the owner's machine, so
// lock_secs was a stored number with no actor. The shell now owns the idle
// timers and still hands locking to nyxus-lock-guard.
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
            art: "saver"; artState: ({ on: page.saverOn })
            title: !page.saverOn && !page.lockOn ? qsTr("The screen never rests") : !page.lockOn ? qsTr("Rests, but never locks") : !page.saverOn ? qsTr("Locks after %1").arg(page._mins(page.lockSecs)) : qsTr("Rests after %1, locks after %2").arg(page._mins(page.saverSecs)).arg(page._mins(page.lockSecs))
            status: page.lockOn ? qsTr("Locks by itself") : qsTr("Never locks"); statusTone: page.lockOn ? "ok" : "hot"
            sub: page.lockOn && page.saverOn && page.lockSecs < page.saverSecs ? qsTr("The lock comes first, so you will not see the screensaver") : qsTr("Counted from the last time you touched the mouse or the keyboard")
            live: SetIdleLine { saver: page.saverOn ? page.saverSecs : 0; lock: page.lockSecs }
            SetButton { text: qsTr("Lock screen"); icon: "lock"; onClicked: Bus.openSettings("screenlock") }
            SetButton { text: qsTr("Power"); icon: "bolt"; onClicked: Bus.openSettings("power") }
        }
    }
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
