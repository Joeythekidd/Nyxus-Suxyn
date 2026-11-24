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
    blurb: qsTr("What this laptop actually exposes — and what it does not.")

    // The probe is cheap and the answer changes (a fan spins up, a battery
    // driver appears after a suspend). Watch while the page is open; the
    // singleton stops the timer when the last watcher leaves, so a closed
    // Settings window costs nothing.
    Component.onCompleted: HardwareCaps.watch()
    Component.onDestruction: HardwareCaps.unwatch()

    readonly property bool ready: HardwareCaps.probed
    readonly property var m: HardwareCaps.doc.machine || ({})

    // ══ WHAT THIS MACHINE IS ═══════════════════════════════════════════
    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: HardwareCaps.lastError !== ""
              ? HardwareCaps.lastError
              : "Everything on this page was read from this machine just now. "
                + "Nothing here is looked up in a table of models."

        SetIceFace {
            kicker: page.ready ? qsTr("HARDWARE") : qsTr("LOOKING")
            caption: page.ready
                     ? ((page.m.vendor || "") + " " + (page.m.product || "")).trim()
                     : "Reading what this machine exposes…"
            detail: page.ready
                    ? ("Board " + (page.m.board || "?") + " · BIOS "
                       + (page.m.bios || "?"))
                    : ""
        }

        SetIceFace {
            visible: HardwareCaps.helperMissing
            compact: true
            attention: true
            kicker: qsTr("NOT INSTALLED")
            caption: qsTr("nyxus-hwcaps is missing from this system")
            detail: qsTr("Nothing below can be detected without it. This is a ")
                    + "development tree, or /usr/local/bin was not staged."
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
            title: qsTr("Vendor drivers the kernel loaded by itself")
            sub: HardwareCaps.vendorModules.length > 0
                 ? HardwareCaps.vendorModules.join(", ")
                     + " — matched from this machine's DMI strings at boot, "
                     + "with nothing installed for it"
                 : "None. On this machine the generic drivers are all there is, "
                   + "and the list below is what they offer."
        }
    }

    // ══ SCREEN BRIGHTNESS ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Screen brightness")
        tone: page.tone
        note: HardwareCaps.hasBacklight
              ? "Driven through " + (HardwareCaps.backlights[0].provider || "the panel driver")
                + ", the same device the brightness keys use."
              : "A backlight is a laptop panel thing. An external monitor is "
                + "controlled by its own buttons, or by DDC, which this page "
                + "does not attempt."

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
                ? qsTr("Reading…")
                : (HardwareCaps.hasBacklight
                   ? qsTr("This backlight is read-only for you and for root — nothing can move it")
                   : qsTr("This machine exposes no backlight device"))

            SetSlider {
                visible: HardwareCaps.canSetBacklight
                from: 5
                to: 100
                snap: 1
                live: false
                tone: page.tone
                suffix: "%"
                value: HardwareCaps.hasBacklight
                       ? HardwareCaps.backlights[0].percent : 100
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
        note: qsTr("Three different mechanisms. Which of them exists is up to the ")
              + "firmware and the CPU driver, so this card shows only the ones "
              + "this machine actually has."

        SetRow {
            glyph: ""
            title: qsTr("Firmware performance mode")
            sub: HardwareCaps.hasProfile
                 ? qsTr("Set in the firmware itself — quiet, balanced, performance")
                 : ""
            available: HardwareCaps.canSetProfile
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.hasProfile
                   ? qsTr("Exposed but read-only on this firmware")
                   : qsTr("This firmware has no ACPI platform profile — most gaming laptops do not"))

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
            sub: HardwareCaps.hasEpp
                 ? (HardwareCaps.epp.policies + " CPU policies, all set together · "
                    + (HardwareCaps.doc.cpufreq ? HardwareCaps.doc.cpufreq.driver : ""))
                 : ""
            available: HardwareCaps.canSetEpp
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.hasEpp
                   ? qsTr("Exposed but nothing may write it")
                   : qsTr("This CPU driver offers no energy preference"))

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
            title: qsTr("CPU governor")
            sub: HardwareCaps.hasGovernor
                 ? qsTr("The scheduler's clock policy. Performance holds clocks up; powersave lets them fall.")
                 : ""
            available: HardwareCaps.canSetGovernor
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.hasGovernor
                   ? qsTr("Exposed but nothing may write it")
                   : qsTr("This machine has no cpufreq governor"))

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
            sub: qsTr("Saver / Balanced / Performance, through power-profiles-daemon")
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
              ? "Read straight from hwmon, refreshed while this page is open."
              : "No fan tachometer is exposed. Fanless, or the firmware keeps "
                + "the fans to itself — from userspace those look the same."

        SetIceFace {
            visible: HardwareCaps.hottest >= 0
            compact: true
            kicker: qsTr("HOTTEST SENSOR")
            reading: HardwareCaps.hottest + "°C"
            caption: HardwareCaps.temps.length + qsTr(" temperature sensors")
            detail: qsTr("Across every hwmon chip: the processor package, the drives, ")
                    + "the wireless card, the memory."
            attention: HardwareCaps.hottest >= 85
        }

        Repeater {
            model: HardwareCaps.fans
            delegate: SetRow {
                required property var modelData
                glyph: ""
                title: modelData.label
                sub: modelData.chip + (modelData.rpm === 0
                     ? qsTr(" · stopped — a fan at rest, not a missing fan")
                     : "")
                valueText: modelData.rpm + " rpm"
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Fan speed control")
            sub: HardwareCaps.canSetFan
                 ? qsTr("Automatic hands the fans back to the firmware. A fixed speed never goes below 25%.")
                 : ""
            available: HardwareCaps.canSetFan
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.pwm.length > 0
                   ? qsTr("This machine's pwm controls are read-only — the firmware owns the fans")
                   : qsTr("Your hardware doesn't expose fan control. The readings above are all it offers."))

            SetChoice {
                visible: HardwareCaps.canSetFan
                tone: page.tone
                options: [
                    { value: "auto", label: qsTr("Automatic") },
                    { value: "50",   label: "50%" },
                    { value: "75",   label: "75%" },
                    { value: "100",  label: "100%" }
                ]
                value: "auto"
                onChosen: function (v) { HardwareCaps.apply("fan", v); }
            }
        }
    }

    // ══ KEYBOARD LIGHT ═════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Keyboard light")
        tone: page.tone
        note: qsTr("Only lights the kernel exposes as an LED device can be driven ")
              + "here. Per-key RGB on most gaming laptops is a USB protocol with "
              + "no kernel presence at all — this build ships no vendor RGB "
              + "implementation, and says so rather than drawing a colour wheel "
              + "that changes nothing."

        SetRow {
            glyph: ""
            title: qsTr("Backlight level")
            sub: HardwareCaps.hasKbdLed ? HardwareCaps.kbdLeds[0].name : ""
            available: HardwareCaps.canSetKbdLed
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.hasKbdLed
                   ? qsTr("This LED is exposed read-only")
                   : qsTr("No keyboard LED is exposed on this machine"))

            SetSlider {
                visible: HardwareCaps.canSetKbdLed
                from: 0
                to: 100
                snap: 1
                live: false
                tone: page.tone
                suffix: "%"
                value: HardwareCaps.hasKbdLed
                       && HardwareCaps.kbdLeds[0].percent !== null
                       ? HardwareCaps.kbdLeds[0].percent : 0
                onReleased: function (v) { HardwareCaps.apply("kbd-led", Math.round(v)); }
            }
        }
    }

    // ══ BATTERY ════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Battery charge limit")
        tone: page.tone
        note: qsTr("Stopping the charge short of full is the single biggest thing ")
              + "you can do for a battery that lives on mains. It works only if "
              + "the firmware offers the threshold — this is not something an "
              + "operating system can impose."
              + (HardwareCaps.hasChargeLimit && !HardwareCaps.canSetChargeLimit
                 ? ""
                 : (HardwareCaps.hasChargeLimit
                    ? " Setting it asks for an administrator password, and the "
                      + "number is read back from the battery afterwards — so a "
                      + "refused write cannot look like a success."
                    : ""))

        Repeater {
            model: HardwareCaps.batteries
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: modelData.name.toUpperCase()
                reading: modelData.percent !== null ? (modelData.percent + "%") : ""
                caption: modelData.status
                fillPct: modelData.percent !== null ? modelData.percent : -1
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Stop charging at")
            sub: HardwareCaps.canSetChargeLimit
                 ? qsTr("100% means no limit. 80% is the usual choice for a laptop that lives plugged in.")
                 : ""
            available: HardwareCaps.canSetChargeLimit
            unavailableReason: !page.ready
                ? qsTr("Reading…")
                : (HardwareCaps.hasChargeLimit
                   ? qsTr("The threshold node exists but nothing may write it — the firmware decides here")
                   : qsTr("This battery exposes no charge threshold"))

            SetSlider {
                visible: HardwareCaps.canSetChargeLimit
                from: 50
                to: 100
                snap: 5
                live: false
                tone: page.tone
                suffix: "%"
                value: {
                    var b = HardwareCaps.chargeBattery;
                    var v = b ? parseInt(b.end_threshold.value, 10) : 100;
                    // A threshold reading 0 is the driver saying "no limit
                    // set", not a limit of zero. Showing 0 would invite you
                    // to believe the battery stops charging immediately.
                    return (isNaN(v) || v <= 0) ? 100 : v;
                }
                onReleased: function (v) { HardwareCaps.apply("battery-end", Math.round(v)); }
            }
        }

        SetRow {
            visible: HardwareCaps.hasChargeLimit
                     && HardwareCaps.chargeBattery.end_threshold.value === "0"
            glyph: ""
            title: qsTr("This battery reports a threshold of 0")
            sub: qsTr("Which its driver means as \"no limit\", not as \"stop at zero\". ")
                 + "It is shown as 100% above for that reason."
        }
    }

    // ══ HOW THIS PAGE DECIDES ══════════════════════════════════════════
    SetCard {
        heading: qsTr("How this page decides")
        tone: page.tone
        // The failure of a write says more than its success, and it must be
        // readable without hunting: a denied polkit prompt, a driver that
        // refused the value. Error first, note second.
        note: HardwareCaps.lastError !== "" ? HardwareCaps.lastError
                                            : HardwareCaps.lastNote

        SetRow {
            glyph: ""
            title: qsTr("There is no list of laptop models anywhere in this build")
            sub: qsTr("The kernel matches this machine's DMI strings at boot and loads ")
                 + "the vendor driver itself. This page reads what that driver "
                 + "exposed in /sys, on this machine, at this moment — which is why "
                 + "it works on hardware nobody here has ever seen."
        }

        SetRow {
            glyph: ""
            title: qsTr("A control you can see is a control that works")
            sub: qsTr("Where the hardware offers nothing, this page says so in words ")
                 + "instead of showing a switch that does nothing. A dead toggle is "
                 + "worse than an absent one, because you believe it."
        }

        SetRow {
            glyph: ""
            title: qsTr("Read the same answer in a terminal")
            sub: "nyxus-hwcaps  ·  nyxus-hwcaps --json"
        }

        SetRow {
            glyph: ""
            title: qsTr("Read this machine again now")
            sub: HardwareCaps.busy ? qsTr("Reading…")
                                   : qsTr("The probe opens nothing for writing")

            SetButton {
                text: qsTr("Re-detect")
                glyph: ""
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
