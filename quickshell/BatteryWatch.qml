pragma Singleton
// Nyxus Suxyn — the battery watch.   GAP-933, battery half.
//
// ── what was wrong ──────────────────────────────────────────────────────
// `SetPageNotifications.qml` has shipped a switch called `notify_battery`,
// defaulting ON, described to the user as "When the battery gets low, and
// when it is critically low" — and **nothing in the build read that key**.
// Measured 2026-08-15: the string `notify_battery` occurred exactly ONCE in
// the whole repository, in the line that declares the switch. The bar's
// crest changes colour at ≤15% and that was the entire warning; a laptop on
// this build ran flat with no notification of any kind.
//
// That is the same defect class as the archive app's `format` preference
// (`WIP-501`) and the Accessibility page's `wvkbd` (`GAP-950`): the parts all
// ship and nothing joins them. So the gate that pins this one pins the
// WIRING — that `notify_battery` is read here and that this file is brought
// to life by `shell.qml` — not the presence of a string.
//
// ── why a singleton in the shell, and not the Settings page ─────────────
// Same reason `UsbWatch.qml` gives: a Settings page is alive only while it
// is open, so a battery watcher living in one would warn you about the
// battery exactly when you were already looking at the battery. This is the
// "something that starts it" of HANDOFF's three-part rule.
//
// ⚠ A QML singleton is constructed on FIRST USE. `shell.qml`'s
// `Component.onCompleted` Item touches this one at startup for exactly the
// reason written there about UsbWatch — without that line the first warning
// would arrive the first time somebody opened the Notifications page, which
// is never.
//
// ── NOTHING POLLS ───────────────────────────────────────────────────────
// `Sys.batteryPercent` and `Sys.batteryCharging` are readonly properties
// bound to the UPower display device, so UPower's own D-Bus PropertiesChanged
// is what moves them and QML's generated `…Changed` signals are what wake
// this file. There is no Timer here at all — not one at 1000 ms, not one at
// any interval. HANDOFF's floor exists because two hyprlock labels spawning
// subprocesses every 50 ms starved the event loop and cost a hard reset; the
// cheapest way to obey a floor is to own no clock.
import Quickshell
import Quickshell.Services.UPower
import QtQuick
import "HealthGate.js" as HG

Singleton {
    id: watch

    // ── the shipped setting, read live ──────────────────────────────────
    // Written by `SetPageNotifications.qml` through `SettingsStore`. Read
    // here rather than passed in, so turning the warnings off takes effect
    // immediately in a running shell. The default MUST match the page's
    // `defaultValue: true` — two defaults for one key is how a switch starts
    // disagreeing with what it does.
    readonly property bool notify: SettingsStore.boolValue("notify_battery", true)

    // ── the two levels ──────────────────────────────────────────────────
    // 20 is a warning: enough charge left to finish a sentence, save, and
    // find a cable. 10 is the one that interrupts.
    readonly property int lowPercent: 20
    readonly property int criticalPercent: 10
    // Hysteresis. A battery sitting exactly on a threshold jitters across it,
    // and a warning that fires every jitter is the notification behaviour
    // people turn off and never turn back on (`UsbWatch.qml` records the same
    // reasoning for its first read). A level re-arms only once the charge has
    // climbed a real margin back above it.
    readonly property int rearmMargin: 5

    // Latches. False = this level has already been announced for this
    // discharge and must not be announced again.
    property bool lowArmed: true
    property bool criticalArmed: true

    // The first reading is the state the machine was ALREADY in when the
    // shell started. It arms the latches and announces nothing: logging in
    // with a laptop already at 8% should not throw a card, because the user
    // has not just crossed anything, and because `Sys.batteryPercent` reads 0
    // for a moment before UPower answers — which would otherwise trip both
    // levels on every single login, on desktops included.
    property bool primed: false
    property int lastPercent: -1
    property bool lastCharging: false

    // The critical card is taken down again by its title (Bus.withdrawToast), so the title is written once.
    readonly property string criticalTitle: qsTr("Battery critically low")

    // ── the route ───────────────────────────────────────────────────────
    // Every warning goes through `Sys.announce` (TRK-3190: one door), which
    // emits `Sys.notified`: that is what `Toasts.qml` and the bar listen to.
    //
    // The CRITICAL one also says `Sys.urgent`, in the same breath, the way
    // Health's critical events do (`Sys.qml`, healthToast). T-0043: that word
    // is what makes it a card that stays until it is answered, and what puts
    // the bar's middle slot into its critical state. Without it the last
    // warning before the machine stops was an everyday line that left the bar
    // by itself after a few seconds (Stage 1, 2026-12-18).
    // (This note used to say `urgent` had no listener anywhere. That was true
    // on 2026-08-15. `Toasts.qml` has listened to it since T-0030.)
    //
    // Do-not-disturb: the 20% warning and the charger notice respect
    // `Sys.dnd` — they are courtesies. The CRITICAL one does not. GAP-933 is
    // "a laptop that dies with no warning", and a mode that suppressed the
    // last warning before the machine stops would reproduce exactly that
    // defect for the people most likely to be presenting when it happens.
    function _announce(summary, body, critical, soundEv) {
        // TRK-3190: one door. Critical still force-breaks Quiet (GAP-933).
        Sys.announce(summary, body, "Battery", soundEv || "notification", critical);
        // T-0043: and it is URGENT. Order matters: `urgent` must follow the
        // arrival, because Toasts matches it to the notice it has just heard.
        if (critical)
            Sys.urgent(summary, body, "Battery");
    }

    function _evaluate() {
        var pct = Sys.batteryPercent;
        var charging = Sys.batteryCharging;

        // No battery, or UPower has not answered yet. `hasBattery` is false on
        // a desktop, and this is what keeps a desktop silent.
        if (!Sys.hasBattery || pct <= 0) {
            watch.lastPercent = -1;
            return;
        }

        var wasCharging = watch.lastCharging;
        var first = !watch.primed;
        watch.lastPercent = pct;
        watch.lastCharging = charging;
        watch.primed = true;

        // Re-arm on the way up, whether that is from charging or from a
        // battery that recovered a little on its own.
        if (pct >= watch.lowPercent + watch.rearmMargin)
            watch.lowArmed = true;
        if (pct >= watch.criticalPercent + watch.rearmMargin)
            watch.criticalArmed = true;

        if (first)
            return;

        // ── the charger went in: the critical warning is answered ───────
        // PRP-0070: its card waits for a tap and the bar stays in its critical state as long as the card is up, so
        // both went on saying "plug in now" to a machine that was plugged in. Not gated on `notify`: turning the
        // warnings off must not strand a card that is already there. It is armed again at once, because the card is
        // gone: pull the plug at 5% and the warning has to come back.
        if (!wasCharging && charging) {
            Bus.toastWithdraw(watch.criticalTitle);
            watch.criticalArmed = true;
        }

        if (!watch.notify)
            return;

        var sayCritical = !charging && pct <= watch.criticalPercent && watch.criticalArmed;

        // ── the charger came out ────────────────────────────────────────
        // Announced because it is frequently an accident — a foot on a cable,
        // a dock that dropped — and on a machine whose screen is full of work
        // the first sign otherwise is the 20% warning an hour later.
        if (wasCharging && !charging && !sayCritical) {      // never two notices for one step
            watch._announce(qsTr("Running on battery"),
                            qsTr("The charger was unplugged · %1% left").arg(pct),
                            false, "unplug");
        }

        if (!wasCharging && charging)
            Sys.playSound("plug");

        // A machine that is plugged in and filling is not running out, and
        // saying so while the cable is in is noise.
        if (charging)
            return;

        if (sayCritical) {
            watch.criticalArmed = false;
            watch.lowArmed = false;      // the louder one supersedes the other
            // short on purpose: the bar's middle slot cut the old sentence off before "plug in" (PRP-0069)
            watch._announce(watch.criticalTitle,
                            qsTr("%1% left. Plug in now.").arg(pct),
                            true, "battery-critical");
            return;                      // never both cards for one step
        }

        if (pct <= watch.lowPercent && watch.lowArmed) {
            watch.lowArmed = false;
            watch._announce(qsTr("Battery low"),
                            qsTr("%1% left. A good moment to find the charger.").arg(pct),
                            false, "battery-low");
        }
    }

    // ── mouse, keyboard, headphones (T-0162) ─────────────────────────────
    // UPower and Bluetooth publish these by themselves; nothing asks. One card per discharge: `gadget_low` in the
    // settings remembers it, so neither a login nor a reconnect says it again. Over at 30 %, or on the charger.
    function _all(model: var): var { return model ? model.values : []; }
    readonly property var gadgets: {
        var up = [], bt = [], list = watch._all(UPower.devices);
        for (var i = 0; i < list.length; i++) {
            var u = list[i];
            if (!u || !u.ready || u.powerSupply || u.isLaptopBattery || u.type === UPowerDeviceType.LinePower || u.type === UPowerDeviceType.Battery) continue;
            up.push({ key: String(u.nativePath), name: String(u.model || "") || watch._kind(u.type), pct: Math.round(u.percentage <= 1 ? u.percentage * 100 : u.percentage),
                      charging: u.state === UPowerDeviceState.Charging || u.state === UPowerDeviceState.FullyCharged });
        }
        var all = Sys.btOn ? Sys.btDevices : [];
        for (var j = 0; j < all.length; j++)
            if (all[j] && all[j].connected && Sys.btBatteryPercent(all[j]) > 0)
                bt.push({ key: String(all[j].address), name: Sys.btLabel(all[j]), pct: Sys.btBatteryPercent(all[j]), charging: false });
        return HG.oneEach(up, bt);
    }
    readonly property string gadgetSig: JSON.stringify(watch.gadgets)
    onGadgetSigChanged: gadgetSettle.restart()
    // a thing that has just connected reports its charge in steps; one look when it is quiet
    Timer { id: gadgetSettle; interval: 4000; onTriggered: watch._gadgets(watch.gadgets) }
    Connections { target: SettingsStore; function onLoadedChanged() { gadgetSettle.restart(); } }
    function _kind(t) {
        return t === UPowerDeviceType.Mouse ? qsTr("Mouse") : t === UPowerDeviceType.Keyboard ? qsTr("Keyboard")
             : t === UPowerDeviceType.Headset || t === UPowerDeviceType.Headphones ? qsTr("Headphones") : qsTr("A device");
    }
    function _gadgets(list) {
        if (!SettingsStore.loaded || !watch.notify) return;
        var r = HG.gadgets(list, SettingsStore.value("gadget_low", {}));
        if (r.changed) SettingsStore.setValue("gadget_low", r.told);
        for (var i = 0; i < r.gone.length; i++) Bus.toastWithdraw(qsTr("%1: battery low").arg(r.gone[i]));
        for (var j = 0; j < r.say.length; j++)
            Bus.announceWith(qsTr("%1: battery low").arg(r.say[j].name), qsTr("%1% left. Charge it, or have new batteries ready.").arg(r.say[j].pct), "Battery", "battery-low",
                             [{ text: qsTr("Open Bluetooth"), invoke: function () { Bus.openSettings("bluetooth"); } }], false, false);
    }

    // ── what wakes it: property changes, nothing else ───────────────────
    Connections {
        target: Sys
        function onBatteryPercentChanged() { watch._evaluate(); }
        function onBatteryChargingChanged() { watch._evaluate(); }
        function onHasBatteryChanged() { watch._evaluate(); }
    }

    // The public door, so `shell.qml` has a call to make rather than a bare
    // property reference that reads like a typo and lints like one. Same
    // shape as `UsbWatch.refresh()`.
    //
    // ⚠ The early return is load-bearing and it was found by the proof, not
    // by reading. `start()` is what `shell.qml` calls to force this singleton
    // into existence — and constructing it runs `Component.onCompleted`,
    // which primes it. So by the time the caller's own `start()` body runs,
    // `primed` is ALREADY true, `first` is false, and a machine sitting at 8%
    // would have thrown a critical card at the login it just finished. The
    // first version of this function claimed in its comment to be idempotent
    // and was not; the harness fired a "Battery critically low" toast on step
    // one and that is how it was caught. Waking a second time is not an
    // event, and only events are announced.
    function start() {
        if (watch.primed)
            return;
        watch._evaluate();
    }

    // Read the state once at startup so the latches start from the truth and
    // the first real change has something to be a change FROM. This one call
    // announces nothing — see `primed`.
    Component.onCompleted: watch.start()
}
