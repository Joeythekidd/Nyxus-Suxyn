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
import Quickshell.Io
import QtQuick
import "BatteryLogic.js" as BL

Singleton {
    id: watch

    // ── the shipped setting, read live ──────────────────────────────────
    // Written by `SetPageNotifications.qml` through `SettingsStore`. Read
    // here rather than passed in, so turning the warnings off takes effect
    // immediately in a running shell. The default MUST match the page's
    // `defaultValue: true` — two defaults for one key is how a switch starts
    // disagreeing with what it does.
    readonly property bool notify: SettingsStore.boolValue("notify_battery", true)

    // ── the three levels: ONE truth (Q-008) ─────────────────────────────
    // low 15 % · critical 5 % · action 3 %, from `BatteryLogic.js` — the same numbers as
    // /etc/UPower/UPower.conf, which is what acts at 3 %. Settings › Power reads these properties too.
    // Hysteresis and the once-per-crossing rules live in that file and are unit-tested
    // (tests/test_battery_logic.js).
    readonly property int lowPercent: BL.LOW
    readonly property int criticalPercent: BL.CRITICAL
    readonly property int actionPercent: BL.ACTION

    // What UPower will really do at the action level, read once from `upower -d` (no polling).
    property string criticalAction: ""
    readonly property string actionPhrase: BL.actionPhrase(watch.criticalAction)

    property var logic: BL.newState()

    Process {
        id: confRead
        // UPower's own resolved answer (read-only `upower -d`), not the config file's wish.
        command: ["upower", "-d"]
        stdout: StdioCollector {
            onStreamFinished: watch.criticalAction = BL.parseCriticalAction(this.text)
        }
    }

    // ── the route ───────────────────────────────────────────────────────
    // `Sys.notified` — NOT `Sys.urgent`. `Toasts.qml` connects to `onNotified`
    // and carries an explicit instruction not to be "fixed" back to
    // `onUrgent`, so `urgent` currently has no listener anywhere in the shell
    // (measured 2026-08-15; filed as its own row, since it means `UsbWatch`'s
    // toasts do not reach the screen either). A warning that emits down a
    // signal nobody hears is the very bug this file exists to close, so it
    // uses the one Toasts actually renders.
    //
    // Do-not-disturb: the 20% warning and the charger notice respect
    // `Sys.dnd` — they are courtesies. The CRITICAL one does not. GAP-933 is
    // "a laptop that dies with no warning", and a mode that suppressed the
    // last warning before the machine stops would reproduce exactly that
    // defect for the people most likely to be presenting when it happens.
    function _announce(summary, body, critical, soundEv) {
        // TRK-3190: one door. Critical still force-breaks Quiet (GAP-933).
        Sys.announce(summary, body, "Battery", soundEv || "notification", critical);
    }

    function _evaluate() {
        watch._apply(Sys.batteryPercent, Sys.batteryCharging, Sys.hasBattery);
    }

    function _apply(pct, charging, hasBattery) {
        var r = BL.step(watch.logic, pct, charging, hasBattery, watch.notify);
        watch.logic = r.state;
        for (var i = 0; i < r.events.length; i++) {
            var e = r.events[i];
            if (e.kind === "unplug")
                watch._announce("Running on battery", "The charger was unplugged · " + e.pct + "% left",
                                false, "unplug");
            else if (e.kind === "plug") {
                Sys.playSound("plug");
                // plugged in: the warnings no longer apply, so close their cards (the flyout keeps the record)
                Sys.retracted("Battery critically low", "Battery");
                Sys.retracted("Battery low", "Battery");
            }
            else if (e.kind === "critical")
                watch._announce("Battery critically low", BL.criticalBody(e.pct, watch.criticalAction),
                                true, "battery-critical");
            else if (e.kind === "low")
                watch._announce("Battery low",
                                e.pct + "% left — a good moment to find the charger",
                                false, "battery-low");
        }
    }

    // Fence proofs: feed a fake reading through the same rules (the real battery is untouched).
    IpcHandler {
        target: "batterywatch"
        function feed(pct: string, charging: string): string {
            watch._apply(Number(pct), charging === "1", true);
            return "fed " + pct + (charging === "1" ? " charging" : " on battery");
        }
        function action(a: string): string { watch.criticalAction = a; return "action " + a; }
        function reset(): string { watch.logic = BL.newState(); return "reset"; }
        function state(): string { return JSON.stringify({ low: watch.lowPercent, critical: watch.criticalPercent,
            action: watch.actionPercent, criticalAction: watch.criticalAction, logic: watch.logic }); }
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
        if (watch.logic.primed)
            return;
        watch._evaluate();
    }

    // Read the state once at startup so the latches start from the truth and
    // the first real change has something to be a change FROM. This one call
    // announces nothing — see `primed`.
    Component.onCompleted: { confRead.running = true; watch.start(); }
}
