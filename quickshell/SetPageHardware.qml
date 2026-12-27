pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ This machine's hardware.       MODULE 3.
//
// The surface for `HardwareCaps.qml`, which is the surface for
// `/usr/local/bin/nyxus-hwcaps`. Read that script's header for why there is
// no vendor database anywhere in this build.
//
// ── what this page is FOR ───────────────────────────────────────────────
// Somebody downloads this ISO and puts it on a laptop nobody here has ever
// touched. The owner's question was exactly that: *"how would we know what
// a machine will have to whoever downloads it theres alot of machines out
// there"*. This page's answer is that it does not know until it looks, and
// it looks every time it opens.
//
// So EVERY card below has two renderings — the control, and the sentence
// that replaces it. Which one you get is decided by `HardwareCaps.canSetX`,
// never by a model name, never by a driver being loaded. A loaded driver is
// not a capability: `msi_ec` is loaded on the machine this was written on
// and the fans are still not controllable from userspace.
//
// ── never ship a dead toggle ────────────────────────────────────────────
// The standing rule is that every system feature gets a real, working,
// themed, no-terminal setting. Its corollary is the harder half: a control
// that looks functional and is not is WORSE than an absent one, because the
// person believes the machine did what they asked. Hence `SetRow.available`
// with an `unavailableReason` that names the actual reason — "this hardware
// exposes no writable pwm" — rather than a greyed row with no explanation,
// and hence three states everywhere: settable, read-only, absent.
//
// Writes go through the helper, which elevates ITSELF through pkexec when a
// node needs root. The page never builds a pkexec line; that is the same
// arrangement Date & time and Your account use.
import Quickshell
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("This machine's hardware")
    blurb: qsTr("What this computer reports about its hardware, and what it does not.")

    // The probe is cheap and the answer changes (a fan spins up, a battery
    // driver appears after a suspend), so it is watched while the page is on
    // screen; the singleton stops the timer when the last watcher leaves, so a
    // closed Settings window costs nothing.
    // caps-watch: begin. PRP-0025 / T-0029: the fan / thermal readings poll only while this page can be SEEN.
    // Its own key (HardwareCaps.newKey, taken once: a second copy of the page holds a second key), dropped the
    // moment the page or the Settings window is hidden (Settings keeps a page 30 s after it hides) and again on
    // destruction; shown again -> a fresh probe at once. The same block is in SetPagePower.qml and
    // SetPageHardware.qml; tests/test_prp0025_hwcaps_watchers.py cuts it out of both and runs it.
    QtObject {
        id: capsWatch
        property string key: ""
        readonly property bool shown: page.visible && page.Window.window !== null && page.Window.window.visible
        onShownChanged: HardwareCaps.want(capsWatch.key, capsWatch.shown)
        Component.onCompleted: {
            capsWatch.key = HardwareCaps.newKey("settings-hardware");
            HardwareCaps.want(capsWatch.key, capsWatch.shown);
        }
        Component.onDestruction: HardwareCaps.unwatch(capsWatch.key)
    }
    // caps-watch: end

    readonly property bool ready: HardwareCaps.probed
    // T-0244: a probe that FAILED (any exit but 127) used to leave every row on "Reading…" forever
    readonly property bool probeFailed: !HardwareCaps.probed && HardwareCaps.lastError !== ""
    readonly property var m: HardwareCaps.doc.machine || ({})

    // TRK-3962. The one place a fan mode gets a human name, so the picker,
    // the sub-line and any future caller cannot disagree about what "high"
    // is called. The helper's vocabulary (auto/low/high/max) is deliberately
    // machine-side and untranslated; the words a person reads are here.
    function fanLabel(mode) {
        if (mode === "auto")
            return qsTr("Automatic");
        if (mode === "low")
            return qsTr("Low");
        if (mode === "high")
            return qsTr("High");
        if (mode === "max")
            return qsTr("Maximum");
        return String(mode);
    }

    readonly property real _hot: HardwareCaps.hottest
    readonly property int _fanMax: {
        var mx = 0;
        for (var i = 0; i < HardwareCaps.fans.length; ++i)
            mx = Math.max(mx, Number(HardwareCaps.fans[i].rpm) || 0);
        return mx;
    }

    // Words for what the kernel calls things (batch 4: rows were titled "hwmon", "cpufreq",
    // "power_supply", "BAT1", and choices read "balance performance"). The raw names stay in the
    // captions where they say which driver it is, never as a row's name.
    function capWord(c) {
        var t = String(c || "");
        var map = { "brightness": qsTr("Screen brightness"), "fan readings": qsTr("Fan speeds"),
                    "fan control": qsTr("Fan control"), "cpu scaling": qsTr("Processor speed"),
                    "charge limit": qsTr("Battery charge limit"), "temperatures": qsTr("Temperatures"),
                    "keyboard light": qsTr("Keyboard light"), "performance mode": qsTr("Performance mode") };
        if (map[t] !== undefined) return map[t];
        return t === "" ? "" : t.charAt(0).toUpperCase() + t.substring(1);
    }
    function eppLabel(v) {
        var map = { "default": qsTr("Default"), "performance": qsTr("Performance"),
                    "balance_performance": qsTr("Balanced, faster"), "balance_power": qsTr("Balanced, cooler"),
                    "power": qsTr("Power saver") };
        return map[v] !== undefined ? map[v] : String(v).replace(/_/g, " ");
    }
    function govLabel(v) {
        var map = { "performance": qsTr("Performance"), "powersave": qsTr("Power saver"), "schedutil": qsTr("Scheduler"),
                    "ondemand": qsTr("On demand"), "conservative": qsTr("Gradual"), "userspace": qsTr("Manual") };
        return map[v] !== undefined ? map[v] : String(v);
    }
    function profileLabel(v) {
        var t = String(v).replace(/[-_]/g, " ");
        return t === "" ? "" : t.charAt(0).toUpperCase() + t.substring(1);
    }
    readonly property string machineName: page.ready ? ((page.m.vendor || "") + " " + (page.m.product || "")).trim() : ""

    // ══ WHAT THIS MACHINE IS ═══════════════════════════════════════════
    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property var fan: HardwareCaps.fans.length > 0 ? HardwareCaps.fans.reduce(function (a, b) { return Number(b.rpm) > Number(a.rpm) ? b : a; }) : null
            art: "laptop"
            title: page.machineName !== "" ? page.machineName.replace(/^(\S+) \1 /, "$1 ") : qsTr("This computer")      // the maker often repeats itself
            status: page.probeFailed ? qsTr("Not read") : !page.ready ? qsTr("Reading") : page._hot >= 85 ? qsTr("Hot") : page._hot >= 70 ? qsTr("Warm") : page._hot >= 0 ? qsTr("Cool") : qsTr("Read"); statusTone: page.probeFailed ? "warn" : !page.ready ? "dim" : page._hot >= 85 ? "hot" : "ok"
            sub: page.probeFailed ? qsTr("The probe failed, so what this computer exposes is unknown") : !page.ready ? qsTr("Reading what this computer exposes") : [page.m.board ? qsTr("Board %1").arg(page.m.board) : "", page.m.bios ? qsTr("firmware %1").arg(page.m.bios) : ""].filter(function (x) { return x !== ""; }).join(" · ")
            problem: HardwareCaps.lastError !== "" ? HardwareCaps.lastError : HardwareCaps.helperMissing ? qsTr("Hardware detection is not available here") : ""
            reads: !page.ready ? [] : [
                { label: qsTr("Hottest"), value: HardwareCaps.hottest >= 0 ? String(Math.round(HardwareCaps.hottest)) : "", unit: "°C", spark: Sys.histTemp, hot: HardwareCaps.hottest >= 85, hotText: qsTr("HOT"), note: qsTr("of %1 sensors").arg(HardwareCaps.temps.length) },
                { label: qsTr("Fans"), value: fan !== null ? (Number(fan.rpm) > 0 ? String(fan.rpm) : qsTr("Resting")) : "", unit: fan !== null && Number(fan.rpm) > 0 ? "rpm" : "", note: fan === null ? qsTr("no speed is reported") : HardwareCaps.fans.length === 1 ? qsTr("one fan") : qsTr("the faster of %1").arg(HardwareCaps.fans.length) },
                { label: qsTr("Charge limit"), value: !HardwareCaps.hasChargeLimit ? qsTr("None") : HardwareCaps.chargeLimitIsZero || HardwareCaps.chargeLimit >= 100 ? qsTr("Full") : String(HardwareCaps.chargeLimit), unit: HardwareCaps.hasChargeLimit && !HardwareCaps.chargeLimitIsZero && HardwareCaps.chargeLimit < 100 ? "%" : "", note: HardwareCaps.hasChargeLimit ? qsTr("set it below") : qsTr("not offered here") } ]
            SetButton { text: qsTr("Power"); icon: "bolt"; onClicked: Bus.openSettings("power") }
            SetButton { text: qsTr("Health"); icon: "heart"; onClicked: Bus.openSettings("health") }
        }
    }
    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: HardwareCaps.lastError !== ""
              ? HardwareCaps.lastError
              : qsTr("Everything on this page was read from this computer just now. "
                     + "Nothing here is looked up in a list of models.")

        // the page's one summary row: what the machine is, and how warm it runs right now
        SetRow {
            visible: !Theme.mxBleed
            disc: "computer-laptop"
            implicitHeight: Theme.gramRowHero
            title: page.machineName !== "" ? page.machineName : qsTr("This machine")
            sub: page.probeFailed ? qsTr("The probe failed, so what this machine exposes is unknown")
                 : !page.ready ? qsTr("Reading what this machine exposes…")
                 : [page.m.board ? qsTr("Board %1").arg(page.m.board) : "",
                    page.m.bios ? qsTr("BIOS %1").arg(page.m.bios) : ""].filter(function (x) { return x !== ""; }).join(" · ")
            chip: !page.ready || page._hot < 0 ? "" : Math.round(page._hot) + " °C"
            chipTone: page._hot >= 85 ? "hot" : page._hot >= 70 ? "warn" : "ok"
        }

        SetRow {
            visible: HardwareCaps.helperMissing
            icon: "warn"
            title: qsTr("Hardware detection")
            sub: qsTr("Hardware detection is not available here")
        }

        // What is actually driving each capability, derived from the nodes
        // themselves — not from the loaded module list, which contains
        // drivers that provide nothing you can use.
        Repeater {
            model: page.ready ? Object.keys(HardwareCaps.providers) : []
            delegate: SetRow {
                required property var modelData
                // the backlight's row is the way to the one brightness control, on the Display page
                readonly property bool isBacklight: HardwareCaps.providers[modelData].indexOf("brightness") >= 0
                icon: isBacklight ? "sun" : "chip"
                title: HardwareCaps.providers[modelData].map(function (c) { return page.capWord(c); }).join(", ")
                sub: isBacklight && HardwareCaps.canSetBacklight
                     ? qsTr("Through the %1 driver · set it in Display or with the brightness keys").arg(modelData)
                     : qsTr("Through the %1 driver").arg(modelData)
                navigates: isBacklight && HardwareCaps.canSetBacklight
                onActivated: Bus.openSettings("display")
            }
        }

        SetRow {
            visible: page.ready
            icon: "box"
            title: qsTr("Maker drivers loaded automatically")
            sub: HardwareCaps.vendorModules.length > 0
                 ? HardwareCaps.vendorModules.join(", ")
                     + qsTr(" · matched automatically at start-up, nothing extra installed")
                 : qsTr("None · only the standard drivers are in use, and the list below is what they offer")
        }
    }

    // ══ SCREEN BRIGHTNESS ══════════════════════════════════════════════
    // (Batch 4: the second brightness slider is gone. Settings has ONE brightness control, on the
    //  Display page; the backlight's row under This machine opens it. Two sliders for one backlight
    //  could read 100% here and 80% there.)

    // ══ PERFORMANCE ════════════════════════════════════════════════════
    // Three different mechanisms, and a machine may have any, all or none:
    //
    //   platform_profile  the firmware's own modes (quiet/balanced/perf).
    //                     ThinkPads, most Dells, newer HPs. NOT this MSI.
    //   EPP               intel_pstate / amd_pstate's hint to the silicon.
    //   governor          the classic cpufreq governor.
    //
    // They are shown separately because they ARE separate, and a page that
    // folds them into one "Performance" switch is guessing which one is
    // present. Power profiles (power-profiles-daemon) stay on the Power
    // page — that is the friendly front end; this is the hardware truth
    // underneath it.
    SetCard {
        heading: qsTr("Performance and power")
        tone: page.tone
        note: qsTr("Three different controls. Which ones exist depends on the ")
              + qsTr("firmware and the processor, so this card shows only the ones "
                     + "this computer actually has.")

        SetRow {
            icon: "gauge"
            title: qsTr("Firmware performance mode")
            sub: HardwareCaps.hasProfile
                 ? qsTr("Set in the firmware · quiet, balanced or performance")
                 : ""
            available: HardwareCaps.canSetProfile
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.hasProfile
                   ? qsTr("Shown, but this firmware does not let you change it")
                   : qsTr("This firmware offers no performance mode"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetChoice {
                    id: profileChoice
                    visible: HardwareCaps.canSetProfile
                    tone: page.tone
                    // TRK-3462's trap, on the other side of the kit: in
                    // key-less mode `SetChoice.select()` ASSIGNS `value`, and a
                    // JS assignment destroys the `value:` binding underneath
                    // it. Without this the control would keep showing what you
                    // clicked even when the kernel refused it — the exact "a
                    // write that succeeded while the value did not move" lie
                    // this page is built to avoid. Re-assert the kernel's
                    // answer every time the probe comes back.
                    Connections {
                        target: HardwareCaps
                        function onDocChanged() {
                            profileChoice.value = HardwareCaps.platformProfile
                                                  ? HardwareCaps.platformProfile.value : "";
                        }
                    }
                    options: {
                        var out = [];
                        var ch = HardwareCaps.platformProfile
                                 ? (HardwareCaps.platformProfile.choices || []) : [];
                        for (var i = 0; i < ch.length; ++i)
                            out.push({ value: ch[i], label: page.profileLabel(ch[i]) });
                        return out;
                    }
                    value: HardwareCaps.platformProfile
                           ? HardwareCaps.platformProfile.value : ""
                    onChosen: function (v) { HardwareCaps.apply("platform-profile", v); }
                }
            }
        }

        SetRow {
            icon: "leaf"
            title: qsTr("Energy preference")
            // TRK-3745: both halves of this line were reading fields that did
            // not exist. `policies` and `driver` are now probed and emitted;
            // each half is still guarded, so an older helper renders a shorter
            // sentence rather than the word `undefined`.
            sub: {
                if (!HardwareCaps.hasEpp)
                    return "";
                var c = HardwareCaps.doc.cpufreq || ({});
                return c.policies > 0
                       ? qsTr("A hint to the processor · applies to all %1 cores together").arg(c.policies)
                       : qsTr("A hint to the processor");
            }
            available: HardwareCaps.canSetEpp
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.hasEpp
                   ? qsTr("Shown, but it cannot be changed")
                   : qsTr("This processor offers no energy preference"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetChoice {
                    id: eppChoice
                    visible: HardwareCaps.canSetEpp
                    tone: page.tone
                    segmentLimit: 2
                    // See profileChoice: the control follows the kernel, not
                    // the click.
                    Connections {
                        target: HardwareCaps
                        function onDocChanged() {
                            eppChoice.value = HardwareCaps.epp ? HardwareCaps.epp.value : "";
                        }
                    }
                    options: {
                        var out = [];
                        var ch = HardwareCaps.epp ? (HardwareCaps.epp.choices || []) : [];
                        for (var i = 0; i < ch.length; ++i)
                            out.push({ value: ch[i], label: page.eppLabel(ch[i]) });
                        return out;
                    }
                    value: HardwareCaps.epp ? HardwareCaps.epp.value : ""
                    onChosen: function (v) { HardwareCaps.apply("epp", v); }
                }
            }
        }

        SetRow {
            icon: "bolt"
            title: qsTr("Processor speed policy")
            sub: HardwareCaps.hasGovernor
                 ? qsTr("Performance keeps the processor fast · Power saver lets it slow down")
                 : ""
            available: HardwareCaps.canSetGovernor
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.hasGovernor
                   ? qsTr("Shown, but it cannot be changed")
                   : qsTr("This computer offers no speed policy"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetChoice {
                    id: govChoice
                    visible: HardwareCaps.canSetGovernor
                    tone: page.tone
                    // See profileChoice.
                    Connections {
                        target: HardwareCaps
                        function onDocChanged() {
                            govChoice.value = HardwareCaps.governor
                                              ? HardwareCaps.governor.value : "";
                        }
                    }
                    options: {
                        var out = [];
                        var ch = HardwareCaps.governor
                                 ? (HardwareCaps.governor.choices || []) : [];
                        for (var i = 0; i < ch.length; ++i)
                            out.push({ value: ch[i], label: page.govLabel(ch[i]) });
                        return out;
                    }
                    value: HardwareCaps.governor ? HardwareCaps.governor.value : ""
                    onChosen: function (v) { HardwareCaps.apply("governor", v); }
                }
            }
        }

        SetRow {
            icon: "battery"
            title: qsTr("Power profiles")
            sub: qsTr("Power saver, Balanced or Performance")
            navigates: true
            onActivated: Bus.openSettings("power")
        }
    }

    // ══ FANS AND HEAT ══════════════════════════════════════════════════
    // The sharp case, and the reason this page exists in this shape: this
    // machine reports four fan speeds and cannot be told to change any of
    // them. Reading a tachometer is not controlling a fan, and a build that
    // conflates them ships a slider that does nothing.
    SetCard {
        heading: qsTr("Fans and heat")
        tone: page.tone
        note: HardwareCaps.hasFanReadings
              ? qsTr("Read straight from the sensors, and refreshed while this page is open.")
              : qsTr("No fan speed is reported. The computer may have no fans, or the firmware "
                     + "keeps them to itself. Both look the same from here.")

        SetRow {
            visible: HardwareCaps.hottest >= 0
            icon: "temp"
            title: qsTr("Hottest sensor")
            sub: HardwareCaps.temps.length === 1 ? qsTr("1 temperature sensor in this computer")
                 : qsTr("%1 temperature sensors in this computer").arg(HardwareCaps.temps.length)
            valueText: Math.round(HardwareCaps.hottest) + " °C"
        }

        // TRK-3745. This delegate read `modelData.label` and `modelData.chip`.
        // The helper emits one fan as `{ "name": "dell_smm:fan1_input",
        // "rpm": 2451 }` — no label, no chip — so every row on the audited
        // machine drew the literal word `undefined` next to a correct rpm.
        // The chip and the tachometer are both inside `name`, either side of
        // the colon the helper joins them with (`f"{label}:{basename}"`), so
        // the split happens here rather than adding two fields the probe
        // would have to keep in step.
        Repeater {
            model: HardwareCaps.fans
            delegate: SetRow {
                required property var modelData
                readonly property string fanName: String(modelData.name || "")
                readonly property int fanCut: fanName.indexOf(":")
                readonly property string fanChip: fanCut > 0 ? fanName.substring(0, fanCut) : ""
                // "dell_smm:fan1_input" → "Fan 1", falling back to whatever
                // the node is actually called if it is not numbered.
                title: {
                    var leaf = fanCut >= 0 ? fanName.substring(fanCut + 1) : fanName;
                    var m = leaf.match(/^fan([0-9]+)/);
                    return m ? qsTr("Fan ") + m[1] : (leaf === "" ? qsTr("Fan") : leaf);
                }
                icon: "wind"
                sub: modelData.rpm === 0 ? qsTr("Stopped · resting, not missing") : qsTr("Spinning")
                valueText: modelData.rpm + " rpm"
            }
        }

        // ── TRK-3745 / TRK-3962 · THE DANGEROUS ONE ────────────────────
        // This control once offered Automatic / 50% / 75% / 100%. The helper
        // understood exactly two fan values: it wrote pwm*_enable = 2 for
        // "auto" and = 1 (manual) for ANYTHING else, and it wrote an actual
        // duty cycle only for the literal string "full" — which this page
        // could not send. So picking 50% handed the fans from the firmware to
        // userspace and then set no speed at all, on a machine with two
        // writable pwm channels, while the page said "Applied."
        //
        // TRK-3745 deleted the percentages rather than pretend, because
        // nobody had measured what a duty cycle DOES here. TRK-3962 measured
        // it on the owner's Alienware — the table is at the top of
        // `nyxus-hwcaps` — and the measurement is why they are never coming
        // back:
        //
        //     pwm 128 → 2458 rpm     pwm 223 → register reads back 255
        //     pwm 160 → 2457 rpm     pwm 255 → 6756 rpm
        //     pwm 191 → 2458 rpm
        //
        // 128, 160 and 191 are one fan speed, and 223 is not a speed at all —
        // dell-smm-hwmon stores a LEVEL, not a duty, so 223 rounds into the
        // same level as 255. A percentage slider here would be a dial whose
        // middle two thirds do nothing. The hardware has two manual speeds
        // and firmware control, and that is what this page shows on it.
        //
        // NOTHING about that is written into this file. The picker is built
        // from `HardwareCaps.fanModes`, which the helper derives by writing
        // each candidate duty and reading the register back — so a board with
        // a real 8-bit pwm gets Low / High / Maximum here with no change, and
        // this laptop gets Low / Maximum, because that is what it has.
        //
        // The rpm figures shown BELOW are likewise not literals: they are
        // whatever THIS machine's tachometers were seen reading in each mode
        // while the page was open. A mode nobody has run here carries no
        // number rather than borrowing the owner's laptop's.
        SetRow {
            icon: "wind"
            title: qsTr("Fan speed control")
            sub: {
                if (!HardwareCaps.canSetFan)
                    return "";
                if (HardwareCaps.fanManualUnknown)
                    return qsTr("The fans are under manual control at a speed this page did not set. Automatic hands them back to the firmware.");
                var meas = [];
                for (var i = 0; i < HardwareCaps.fanModes.length; ++i) {
                    var m = HardwareCaps.fanModes[i];
                    if (m.value !== "auto" && m.rpm)
                        meas.push(page.fanLabel(m.value) + " " + m.rpm);
                }
                if (meas.length > 0)
                    return qsTr("Automatic leaves the fans to the firmware. Measured here: ")
                           + meas.join(qsTr(" rpm · ")) + qsTr(" rpm.");
                return qsTr("Automatic leaves the fans to the firmware · the other three are the real speed steps");
            }
            available: HardwareCaps.canSetFan
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.pwm.length > 0
                   ? qsTr("The fan controls cannot be changed · the firmware owns the fans")
                   : qsTr("This hardware offers no fan control · the readings above are all it shares"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetChoice {
                    id: fanChoice
                    visible: HardwareCaps.canSetFan
                    tone: page.tone
                    // Was a static `value: "auto"` — the one control on this card
                    // without the read-back its three siblings carry, so it
                    // claimed "Automatic" whatever pwm*_enable held and reset to
                    // it on every reopen. Same Connections block, same reason:
                    // a key-less SetChoice ASSIGNS `value` on click, destroying
                    // the binding underneath it.
                    Connections {
                        target: HardwareCaps
                        function onDocChanged() { fanChoice.value = HardwareCaps.fanMode; }
                    }
                    // Built from the helper's own table, never a literal list —
                    // the helper owns which modes exist and what each one writes,
                    // and a hand-copied list here is how the "full" that nothing
                    // could send got into the last version of this control.
                    options: {
                        var out = [];
                        for (var i = 0; i < HardwareCaps.fanModes.length; ++i) {
                            var m = HardwareCaps.fanModes[i];
                            out.push({ value: m.value, label: page.fanLabel(m.value) });
                        }
                        // Before the first probe lands there is no table yet; the
                        // control is not visible then, but an empty `options` also
                        // makes SetChoice draw its "None found" button, so give it
                        // the four names it will have.
                        if (out.length === 0)
                            out = [{ value: "auto", label: page.fanLabel("auto") },
                                   { value: "low", label: page.fanLabel("low") },
                                   { value: "high", label: page.fanLabel("high") },
                                   { value: "max", label: page.fanLabel("max") }];
                        return out;
                    }
                    value: HardwareCaps.fanMode
                    onChosen: function (v) { HardwareCaps.apply("fan", v); }
                }
            }
        }
    }

    // ══ KEYBOARD LIGHT ═════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Keyboard light")
        tone: page.tone
        note: qsTr("Only keyboard lights the system can see can be controlled here. ")
              + qsTr("Per-key colours on most gaming laptops use a separate maker "
                     + "protocol this desktop does not include, so no colour wheel is shown.")

        SetRow {
            icon: "kb"
            title: qsTr("Backlight level")
            sub: HardwareCaps.hasKbdLed ? HardwareCaps.kbdLeds[0].name : ""
            available: HardwareCaps.canSetKbdLed
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.hasKbdLed
                   ? qsTr("This light can be read but not changed")
                   : qsTr("This computer has no controllable keyboard light"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetSlider {
                    visible: HardwareCaps.canSetKbdLed
                    from: 0
                    to: 100
                    snap: 1
                    live: false
                    tone: page.tone
                    suffix: "%"
                    // TRK-3745: `kbdLeds[0].percent` was never emitted either.
                    // max_brightness on a keyboard LED is typically 2 or 3.
                    value: HardwareCaps.kbdLedPercent
                    onReleased: function (v) { HardwareCaps.apply("kbd-led", Math.round(v)); }
                }
            }
        }
    }

    // ══ BATTERY ════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Battery charge limit")
        tone: page.tone
        note: qsTr("Stopping the charge short of full is the biggest thing ")
              + qsTr("you can do for a battery that stays plugged in. It works only if "
                     + "the firmware offers it.")
              + (HardwareCaps.hasChargeLimit && !HardwareCaps.canSetChargeLimit
                 ? ""
                 : (HardwareCaps.hasChargeLimit
                    ? qsTr(" Setting it asks for an administrator password, and the "
                           + "value is checked on the battery afterwards, so a "
                           + "refused change cannot look like a success.")
                    : ""))

        Repeater {
            model: HardwareCaps.batteries
            delegate: SetRow {
                required property var modelData
                required property int index
                icon: "battery"
                title: HardwareCaps.batteries.length > 1 ? qsTr("Battery %1").arg(index + 1) : qsTr("Battery")
                sub: String(modelData.status || qsTr("Status not reported")) + " · " + qsTr("reported as %1").arg(modelData.name)
                // TRK-3745: the helper's field is `capacity`, not `percent`.
                valueText: modelData.capacity !== null
                           && modelData.capacity !== undefined
                           ? (modelData.capacity + "%") : ""
            }
        }

        SetRow {
            icon: "battery"
            title: qsTr("Stop charging at")
            sub: !HardwareCaps.canSetChargeLimit ? ""
                 : (HardwareCaps.chargeLimitIsZero
                    ? qsTr("No limit is set · 80% suits a laptop that stays plugged in")
                    : qsTr("100% means no limit · 80% suits a laptop that stays plugged in"))
            available: HardwareCaps.canSetChargeLimit
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : page.probeFailed ? qsTr("The hardware probe failed, so this could not be read") : qsTr("Reading…"))
                : (HardwareCaps.hasChargeLimit
                   ? qsTr("The limit cannot be changed · the firmware decides")
                   : qsTr("This battery has no charge limit"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetSlider {
                    visible: HardwareCaps.canSetChargeLimit
                    from: 50
                    to: 100
                    snap: 5
                    live: false
                    tone: page.tone
                    suffix: "%"
                    // TRK-3745: was `b.end_threshold.value` — the helper emits
                    // `end_threshold` as an integer or null, so `.value` on it was
                    // `undefined` (and on null, a hard TypeError). The 0-means-
                    // no-limit reading moved into HardwareCaps with it.
                    value: HardwareCaps.chargeLimit
                    onReleased: function (v) { HardwareCaps.apply("battery-end", Math.round(v)); }
                }
            }
        }

    }

    // ══ ABOUT THIS PAGE ══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Detection")
        tone: page.tone
        // The failure of a write says more than its success, and it must be
        // readable without hunting: a denied polkit prompt, a driver that
        // refused the value. Error first, note second.
        note: HardwareCaps.lastError !== "" ? HardwareCaps.lastError
                                            : HardwareCaps.lastNote

        SetRow {
            icon: "refresh"
            title: qsTr("Read this machine again")
            sub: HardwareCaps.busy ? qsTr("Reading…")
                 : (HardwareCaps.lastError !== "" ? HardwareCaps.lastError
                    : qsTr("Everything above is read from this computer, not from a list of models · reading changes nothing"))

            SetButton {
                text: qsTr("Re-detect")
                tone: page.tone
                busy: HardwareCaps.busy
                onClicked: HardwareCaps.refresh()
            }
        }
    }

    // This page writes no settings keys — every control writes to the
    // hardware, and the hardware's own value is what it reads back. So
    // there is nothing here for SetResetRow to reset, and adding one would
    // imply a stored preference that does not exist.
}
