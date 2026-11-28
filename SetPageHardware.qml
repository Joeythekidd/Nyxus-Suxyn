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
    // driver appears after a suspend). Watch while the page is open; the
    // singleton stops the timer when the last watcher leaves, so a closed
    // Settings window costs nothing.
    Component.onCompleted: HardwareCaps.watch()
    Component.onDestruction: HardwareCaps.unwatch()

    readonly property bool ready: HardwareCaps.probed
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

    SetInstGeneric {
        label: qsTr("Hardware")
        status: !page.ready ? qsTr("Reading…") : (page._hot >= 85 ? qsTr("Hot") : page._hot >= 70 ? qsTr("Warm") : qsTr("Nominal"))
        level: !page.ready ? -1 : (page._hot >= 85 ? 2 : page._hot >= 70 ? 1 : 0)
        live: page.ready ? ((page.m.vendor || "") + " " + (page.m.product || "")).trim() : ""
        readouts: [
            { label: qsTr("Hottest"), value: page.ready && page._hot >= 0 ? String(Math.round(page._hot)) : "—",
              unit: page.ready && page._hot >= 0 ? "°C" : "", level: page._hot >= 85 ? 2 : page._hot >= 70 ? 1 : 0 },
            { label: qsTr("Sensors"), value: page.ready ? String(HardwareCaps.temps.length) : "—" },
            { label: qsTr("Fan"), value: page.ready && page._fanMax > 0 ? String(page._fanMax) : "—",
              unit: page.ready && page._fanMax > 0 ? "rpm" : "" },
            { label: qsTr("CPU"), value: String(Sys.cpuPercent), unit: "%" }
        ]
        pipFrac: Math.max(0, Math.min(1, Sys.cpuPercent / 100))
        pipLeft: qsTr("Load")
        pipRight: Sys.cpuPercent + " %"
    }

    // ══ WHAT THIS MACHINE IS ═══════════════════════════════════════════
    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: HardwareCaps.lastError !== ""
              ? HardwareCaps.lastError
              : qsTr("Everything on this page was read from this computer just now. "
                     + "Nothing here is looked up in a list of models.")

        SetRow {
            title: page.ready
                   ? ((page.m.vendor || "") + " " + (page.m.product || "")).trim()
                   : qsTr("This machine")
            sub: page.ready
                 ? qsTr("Board %1 · BIOS %2").arg(page.m.board || "?").arg(page.m.bios || "?")
                 : qsTr("Reading what this machine exposes…")
        }

        SetRow {
            visible: HardwareCaps.helperMissing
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
                glyph: ""
                title: modelData
                sub: qsTr("Provides ") + HardwareCaps.providers[modelData].join(", ")
            }
        }

        SetRow {
            visible: page.ready
            glyph: ""
            title: qsTr("Maker drivers loaded automatically")
            sub: HardwareCaps.vendorModules.length > 0
                 ? HardwareCaps.vendorModules.join(", ")
                     + qsTr(" · matched automatically at start-up, nothing extra installed")
                 : qsTr("None · only the standard drivers are in use, and the list below is what they offer")
        }
    }

    // ══ SCREEN BRIGHTNESS ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Screen brightness")
        tone: page.tone
        note: HardwareCaps.hasBacklight
              ? qsTr("Controlled through ") + (HardwareCaps.backlights[0].provider || qsTr("the panel driver"))
                + qsTr(", the same one the brightness keys use.")
              : qsTr("Only laptop screens have a backlight. An external monitor is "
                     + "adjusted with its own buttons, which this page cannot do.")

        SetRow {
            glyph: ""
            title: qsTr("Brightness")
            sub: HardwareCaps.hasBacklight
                 ? HardwareCaps.backlights[0].name + " · "
                   + HardwareCaps.backlights[0].value + " of "
                   + HardwareCaps.backlights[0].max
                 : ""
            available: HardwareCaps.canSetBacklight
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasBacklight
                   ? qsTr("This backlight is read-only for you and for root · nothing can move it")
                   : qsTr("This machine exposes no backlight device"))

            SetSlider {
                visible: HardwareCaps.canSetBacklight
                from: 5
                to: 100
                snap: 1
                live: false
                tone: page.tone
                suffix: "%"
                // TRK-3745: was `backlights[0].percent`, a field the helper
                // has never emitted — the slider bound to `undefined`. The
                // helper emits raw value/max; HardwareCaps does the division
                // once, and the helper scales the percentage back to the
                // panel's range on the way in.
                value: HardwareCaps.backlightPercent
                // `live: false` on purpose — every emission is a process.
                onReleased: function (v) { HardwareCaps.apply("backlight", Math.round(v)); }
            }
        }
    }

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
            glyph: ""
            title: qsTr("Firmware performance mode")
            sub: HardwareCaps.hasProfile
                 ? qsTr("Set in the firmware · quiet, balanced or performance")
                 : ""
            available: HardwareCaps.canSetProfile
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasProfile
                   ? qsTr("Shown, but this firmware does not let you change it")
                   : qsTr("This firmware offers no performance mode"))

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
                        out.push({ value: ch[i], label: ch[i] });
                    return out;
                }
                value: HardwareCaps.platformProfile
                       ? HardwareCaps.platformProfile.value : ""
                onChosen: function (v) { HardwareCaps.apply("platform-profile", v); }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Energy preference")
            // TRK-3745: both halves of this line were reading fields that did
            // not exist. `policies` and `driver` are now probed and emitted;
            // each half is still guarded, so an older helper renders a shorter
            // sentence rather than the word `undefined`.
            sub: {
                if (!HardwareCaps.hasEpp)
                    return "";
                var c = HardwareCaps.doc.cpufreq || ({});
                var bits = [];
                if (c.policies > 0)
                    bits.push(c.policies + qsTr(" CPU policies, all set together"));
                if (c.driver)
                    bits.push(String(c.driver));
                return bits.join(" · ");
            }
            available: HardwareCaps.canSetEpp
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasEpp
                   ? qsTr("Shown, but it cannot be changed")
                   : qsTr("This processor offers no energy preference"))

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
                        out.push({ value: ch[i], label: ch[i].replace(/_/g, " ") });
                    return out;
                }
                value: HardwareCaps.epp ? HardwareCaps.epp.value : ""
                onChosen: function (v) { HardwareCaps.apply("epp", v); }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Processor speed policy")
            sub: HardwareCaps.hasGovernor
                 ? qsTr("Performance keeps the processor fast · powersave lets it slow down")
                 : ""
            available: HardwareCaps.canSetGovernor
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasGovernor
                   ? qsTr("Shown, but it cannot be changed")
                   : qsTr("This computer offers no speed policy"))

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
                        out.push({ value: ch[i], label: ch[i] });
                    return out;
                }
                value: HardwareCaps.governor ? HardwareCaps.governor.value : ""
                onChosen: function (v) { HardwareCaps.apply("governor", v); }
            }
        }

        SetRow {
            glyph: ""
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
            title: qsTr("Hottest sensor")
            sub: HardwareCaps.temps.length + qsTr(" temperature sensors in this computer")
            valueText: HardwareCaps.hottest + "°C"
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
                glyph: ""
                // "dell_smm:fan1_input" → "Fan 1", falling back to whatever
                // the node is actually called if it is not numbered.
                title: {
                    var leaf = fanCut >= 0 ? fanName.substring(fanCut + 1) : fanName;
                    var m = leaf.match(/^fan([0-9]+)/);
                    return m ? qsTr("Fan ") + m[1] : (leaf === "" ? qsTr("Fan") : leaf);
                }
                sub: fanChip + (modelData.rpm === 0
                     ? qsTr(" · stopped, resting rather than missing")
                     : "")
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
            glyph: ""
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
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.pwm.length > 0
                   ? qsTr("The fan controls cannot be changed · the firmware owns the fans")
                   : qsTr("This hardware offers no fan control · the readings above are all it shares"))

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

    // ══ KEYBOARD LIGHT ═════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Keyboard light")
        tone: page.tone
        note: qsTr("Only keyboard lights the system can see can be controlled here. ")
              + qsTr("Per-key colours on most gaming laptops use a separate maker "
                     + "protocol this desktop does not include, so no colour wheel is shown.")

        SetRow {
            glyph: ""
            title: qsTr("Backlight level")
            sub: HardwareCaps.hasKbdLed ? HardwareCaps.kbdLeds[0].name : ""
            available: HardwareCaps.canSetKbdLed
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasKbdLed
                   ? qsTr("This light can be read but not changed")
                   : qsTr("This computer has no controllable keyboard light"))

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
                title: modelData.name
                sub: modelData.status
                // TRK-3745: the helper's field is `capacity`, not `percent`.
                valueText: modelData.capacity !== null
                           && modelData.capacity !== undefined
                           ? (modelData.capacity + "%") : ""
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Stop charging at")
            sub: HardwareCaps.canSetChargeLimit
                 ? qsTr("100% means no limit · 80% suits a laptop that stays plugged in")
                 : ""
            available: HardwareCaps.canSetChargeLimit
            unavailableReason: !page.ready
                ? (HardwareCaps.helperMissing ? qsTr("The hardware helper tool is missing") : qsTr("Reading…"))
                : (HardwareCaps.hasChargeLimit
                   ? qsTr("The limit cannot be changed · the firmware decides")
                   : qsTr("This battery has no charge limit"))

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

        SetRow {
            visible: HardwareCaps.chargeLimitIsZero
            glyph: ""
            title: qsTr("This battery reports a limit of 0")
            sub: qsTr("That means no limit, so 100% is shown above")
        }
    }

    // ══ ABOUT THIS PAGE ══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("About this page")
        tone: page.tone
        // The failure of a write says more than its success, and it must be
        // readable without hunting: a denied polkit prompt, a driver that
        // refused the value. Error first, note second.
        note: HardwareCaps.lastError !== "" ? HardwareCaps.lastError
                                            : HardwareCaps.lastNote

        SetRow {
            title: qsTr("Detected, not looked up")
            sub: qsTr("Everything above is read from this computer, not from a list of models")
        }

        SetRow {
            title: qsTr("Read this machine again")
            sub: HardwareCaps.busy ? qsTr("Reading…")
                                   : qsTr("Reading changes nothing")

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
