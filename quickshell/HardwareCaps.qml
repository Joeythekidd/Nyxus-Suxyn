pragma Singleton
// Nyxus Suxyn — WHAT THIS MACHINE'S HARDWARE EXPOSES.            TRK-3693
//
// The QML side of `/usr/local/bin/nyxus-hwcaps`. The script does the
// looking; this holds the answer and offers it as properties a page can
// bind to. Nothing here knows a vendor name, and that is the design:
//
//   "how would we know what a machine will have to whoever downloads it
//    theres alot of machines out there"                (owner, 2026-09-01)
//
// We do not know, and a device table would be a lie the day after it was
// written. The kernel has already matched the DMI strings and loaded
// msi_ec / dell_smm_hwmon / thinkpad_acpi / asus_wmi by the time the shell
// starts; whatever that driver exposed is in /sys, and /sys is the only
// thing this build reads. On the machine this was written on that yields
// four fan tachometers and NO writable pwm — so the page shows fan
// readings and says, in words, that this hardware does not offer fan
// control. On somebody's ThinkPad the same code will find a charge
// threshold it can write and a keyboard light, with nothing changed.
//
// ── the rule this exists to keep ────────────────────────────────────────
// Every system feature gets a real, working, themed, no-terminal setting —
// and NEVER A DEAD TOGGLE. So every capability answers in three states,
// never two: settable, present-but-read-only, absent. `canSet(x)` is the
// only thing a control should ever be enabled by.
//
// ── why a singleton and not per-page state ──────────────────────────────
// The probe is a subprocess. Two consumers (the page, and later anything
// in the bar that wants to know whether fan control exists) must not each
// spawn one, and the page must not re-probe on every navigation. The
// refresh TIMER runs only while something is watching — `watch()` /
// `unwatch()` — so an idle machine with Settings closed runs nothing at
// all, which is the same shape UsbWatch's monitor uses.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: caps

    // The whole capability document, exactly as `nyxus-hwcaps --json`
    // printed it. Kept whole rather than unpacked into thirty properties:
    // the script is the schema, and a page that reads `caps.doc.thermal`
    // cannot drift from it the way a hand-copied mirror does.
    property var doc: ({})

    // False until the first probe has come back — so the page can tell
    // "this machine has no fans" from "we have not looked yet". That
    // distinction is the whole difference between an honest empty state
    // and a wrong one.
    property bool probed: false
    property bool busy: false

    // Non-empty when the last probe or write failed, in words a person can
    // act on. Shown on the page; never swallowed.
    property string lastError: ""
    property string lastNote: ""

    // TRK-3435 — shipped-first PATH, composed in QML and applied through
    // `env`, so argv never crosses a shell. It governs which copy of the
    // helper runs AND which copy pkexec elevates, since pkexec resolves a
    // bare program name through the CALLER's path. Ruling:
    // SetPageBackup.qml; the same line is in SetPageAccount.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    // ── the three-state answers ─────────────────────────────────────────
    // `has` = the kernel exposes it at all.  `canSet` = a write can land,
    // either because this user may write the node or because root may and
    // pkexec is here to become root. A control is enabled by canSet and
    // ONLY by canSet.
    function _settable(o) {
        if (!o || o.present !== true)
            return false;
        return o.writable === true
                || (o.root_writable === true && caps.hasPkexec);
    }

    // pkexec AND the root-owned admin helper (nyxus-hwcaps-root). Older scripts do not
    // report adminHelper at all (undefined) and keep the old behaviour.
    readonly property bool hasPkexec: caps.doc && caps.doc.tools
                                      ? (caps.doc.tools.pkexec === true && caps.doc.tools.adminHelper !== false) : false

    readonly property var backlights: caps.doc.backlight || []
    readonly property var fans: caps.doc.thermal ? (caps.doc.thermal.fans || []) : []
    readonly property var temps: caps.doc.thermal ? (caps.doc.thermal.temps || []) : []
    readonly property var pwm: caps.doc.thermal ? (caps.doc.thermal.pwm || []) : []
    readonly property var pwmWritable: caps.doc.thermal
                                       ? (caps.doc.thermal.pwm_writable || []) : []
    readonly property var kbdLeds: caps.doc.leds ? (caps.doc.leds.keyboard || []) : []
    readonly property var batteries: caps.doc.battery || []
    readonly property var vendorModules: caps.doc.vendor
                                         ? (caps.doc.vendor.modules || []) : []
    readonly property var providers: caps.doc.providers || ({})

    // ── the cpufreq / firmware-profile capabilities ─────────────────────
    // TRK-3745. These three used to be read as `caps.doc.cpufreq.epp.present`
    // — objects carrying a `present` flag. The helper has never emitted that.
    // It emits `epp` and `governor` as PLAIN STRINGS beside `epp_available` /
    // `governor_available`, and `platform_profile` as
    // `{ current, choices, writable }`. So every `.present` read `undefined`,
    // `hasEpp` / `hasGovernor` / `hasProfile` were permanently false, and this
    // machine — which has all three, and which the helper reports as writable
    // — was told in words that it had none of them. The 2026-09-08 settings
    // audit caught it on screen: three greyed rows, one of them reading "This
    // machine has no cpufreq governor" while /sys held `scaling_governor`.
    //
    // The script is the schema (see this file's header), so the QML is what
    // moves. These properties normalise the helper's REAL output into the
    // { present, value, choices, writable, root_writable } shape `_settable`
    // and the page's three states are written against — in ONE place, so
    // nothing below and nothing on the page touches the raw document.
    //
    // On `writable`: the helper reports `writable: true` for cpufreq and for
    // platform_profile when the NODE EXISTS, not when this user may write it.
    // Those nodes are root-owned on every machine, and the helper elevates
    // ITSELF through pkexec to write them. So node-exists maps to
    // `root_writable`, which is exactly the gate `_settable` already applies
    // (`root_writable === true && hasPkexec`) and exactly what the write path
    // then does. `user_writable` is read too, so that if the helper ever
    // starts reporting real per-user writability this side already honours it.
    function _cpufreqCap(current, available) {
        if (current === null || current === undefined || String(current) === "")
            return undefined;
        var c = caps.doc.cpufreq || ({});
        var raw = available || [];
        var ch = [];
        for (var i = 0; i < raw.length; ++i) {
            // `custom` appears in energy_performance_available_preferences on
            // amd_pstate and cannot be written back — the kernel answers
            // EINVAL. An option that can never apply is a dead control, which
            // is the one thing this page exists not to ship.
            if (String(raw[i]) === "custom")
                continue;
            ch.push(String(raw[i]));
        }
        return {
            present: true,
            value: String(current),
            choices: ch,
            writable: c.user_writable === true,
            root_writable: c.writable === true,
            policies: c.policies === undefined ? 0 : c.policies
        };
    }

    readonly property var epp: caps.doc.cpufreq
        ? caps._cpufreqCap(caps.doc.cpufreq.epp, caps.doc.cpufreq.epp_available)
        : undefined
    readonly property var governor: caps.doc.cpufreq
        ? caps._cpufreqCap(caps.doc.cpufreq.governor, caps.doc.cpufreq.governor_available)
        : undefined

    readonly property var platformProfile: {
        var p = caps.doc.platform_profile;
        if (!p || p.current === null || p.current === undefined)
            return undefined;
        return {
            present: true,
            value: String(p.current),
            choices: p.choices || [],
            writable: p.user_writable === true,
            root_writable: p.writable === true
        };
    }

    readonly property bool hasBacklight: caps.backlights.length > 0
    readonly property bool canSetBacklight:
        caps.hasBacklight && (caps.backlights[0].writable === true
                              || (caps.backlights[0].root_writable === true && caps.hasPkexec))

    // The panel's level as a percentage of its OWN maximum. The helper emits
    // raw `value` / `max` (65535 on this amdgpu panel) and no `percent`; the
    // page's slider is 5-100 and every write leaves as a percentage. So the
    // conversion lives here and on the helper's write side — never half in
    // each, which is how `backlights[0].percent` came to be `undefined` and
    // how a percentage came to be written raw into a 65535-wide node.
    readonly property int backlightPercent: {
        if (!caps.hasBacklight)
            return 100;
        var b = caps.backlights[0];
        var mx = b.max > 0 ? b.max : 0;
        if (mx === 0)
            return 100;
        return Math.max(0, Math.min(100, Math.round((b.value || 0) * 100 / mx)));
    }

    readonly property bool hasProfile: caps.platformProfile
                                       ? caps.platformProfile.present === true : false
    readonly property bool canSetProfile: caps._settable(caps.platformProfile)

    readonly property bool hasEpp: caps.epp ? caps.epp.present === true : false
    readonly property bool canSetEpp: caps._settable(caps.epp)

    readonly property bool hasGovernor: caps.governor ? caps.governor.present === true : false
    readonly property bool canSetGovernor: caps._settable(caps.governor)

    readonly property bool hasFanReadings: caps.fans.length > 0
    readonly property bool canSetFan: caps.pwmWritable.length > 0

    // ── what the fans are ACTUALLY doing ────────────────────────────────
    // TRK-3745 gave this control its first real read-back; TRK-3962 moves the
    // derivation OUT of here and into `nyxus-hwcaps`, which is where it
    // belongs: the helper owns the duty→mode table, so a second copy of that
    // arithmetic in QML would drift the moment a duty moved. This side now
    // reads the answer.
    //
    // Two facts from the measurement that this file used to get wrong:
    //
    //   * `pwm1` reads back correctly (255) while the channel is MANUAL and
    //     reads EMPTY under firmware control. The old code judged partly by
    //     the duty, so the normal state produced an unreadable number and the
    //     read-back looked broken. `pwm*_enable` is the authority.
    //   * "full" is not a mode this hardware really has one of — see the step
    //     table in `nyxus-hwcaps`. The modes are auto / low / high / max.
    //
    // `""` still means a state this control cannot name; the choice then
    // shows NOTHING selected rather than picking a segment, because
    // highlighting a wrong segment is the same lie the static literal was.
    readonly property string fanMode: caps.doc.thermal
                                      ? (caps.doc.thermal.fan_mode || "") : ""

    // Manual, at a duty this control did not put there. Worth naming on the
    // page: it is exactly the state the pre-TRK-3745 fan write could leave a
    // machine in — handed to userspace with no speed ever written.
    readonly property bool fanManualUnknown: caps.doc.thermal
        ? caps.doc.thermal.fan_manual_unknown === true : false

    // The mode table as the helper publishes it — `{ value, duty, rpm }`,
    // where `rpm` is what THIS machine's tachometers were measured reading in
    // that mode, or null if it has never been run here. The page prints a
    // number only where one exists; it never invents one for hardware it has
    // not seen. See the "learned on THIS machine" note in `nyxus-hwcaps`.
    readonly property var fanModes: caps.doc.thermal
                                    ? (caps.doc.thermal.fan_modes || []) : []
    readonly property int fanRpmNow: caps.doc.thermal
                                     ? (caps.doc.thermal.fan_rpm_now || 0) : 0

    // Observed rpm for one mode, or 0. Used for the labels on the picker.
    function fanRpmFor(mode) {
        for (var i = 0; i < caps.fanModes.length; ++i)
            if (caps.fanModes[i].value === mode)
                return caps.fanModes[i].rpm || 0;
        return 0;
    }

    readonly property bool hasKbdLed: caps.kbdLeds.length > 0
    readonly property bool canSetKbdLed:
        caps.hasKbdLed && (caps.kbdLeds[0].writable === true
                           || (caps.kbdLeds[0].root_writable === true && caps.hasPkexec))

    // Same reasoning as backlightPercent: `max_brightness` on a keyboard LED
    // is usually 2 or 3, the slider is 0-100, and the helper emits no
    // `percent` — so the raw number was rendering as `undefined`.
    readonly property int kbdLedPercent: {
        if (caps.kbdLeds.length === 0)
            return 0;
        var l = caps.kbdLeds[0];
        var mx = l.max > 0 ? l.max : 0;
        if (mx === 0)
            return 0;
        return Math.max(0, Math.min(100, Math.round((l.value || 0) * 100 / mx)));
    }

    // TRK-3745. Was `limit_supported` / `limit_settable` / `end_threshold.value`
    // — three field names the helper has never emitted. It emits
    // `{ name, capacity, status, end_threshold, end_writable }`, where
    // `end_threshold` is an integer or null and `end_writable` says whether
    // the node exists at all. On the audited machine the node does not exist,
    // so the answer on screen is unchanged ("this battery exposes no charge
    // threshold") — but it was right by accident, and on a ThinkPad the old
    // code hid a threshold that does work.
    readonly property var chargeBattery: {
        for (var i = 0; i < caps.batteries.length; ++i)
            if (caps.batteries[i].end_writable === true)
                return caps.batteries[i];
        return undefined;
    }
    readonly property bool hasChargeLimit: caps.chargeBattery !== undefined
    // The threshold node is root-owned; the helper elevates itself through
    // pkexec, so this is settable exactly when pkexec is here to do it.
    readonly property bool canSetChargeLimit: caps.hasChargeLimit && caps.hasPkexec
    readonly property int chargeLimit: {
        var b = caps.chargeBattery;
        if (!b || b.end_threshold === null || b.end_threshold === undefined)
            return 100;
        var v = parseInt(b.end_threshold, 10);
        // A threshold reading 0 is the driver saying "no limit set", not a
        // limit of zero. Showing 0 would invite you to believe the battery
        // stops charging the moment it is plugged in.
        return (isNaN(v) || v <= 0) ? 100 : v;
    }
    readonly property bool chargeLimitIsZero: {
        var b = caps.chargeBattery;
        return b !== undefined && b.end_threshold === 0;
    }

    // The hottest sensor, or -1 when this machine reports none in a
    // plausible range. `-1` and not `0`: 0 °C is a temperature.
    readonly property real hottest: caps.doc.thermal
                                    && caps.doc.thermal.hottest !== null
                                    && caps.doc.thermal.hottest !== undefined
                                    ? caps.doc.thermal.hottest : -1

    // True when the helper itself is missing — a development tree, or an
    // install where /usr/local/bin was not staged. The page says exactly
    // that rather than drawing an empty machine, because "no capabilities"
    // and "nothing asked" look identical on screen and are not the same.
    property bool helperMissing: false

    // ── probing ─────────────────────────────────────────────────────────
    // `silent` is not a nicety. `busy` drives SetButton's spinner AND its
    // "Done" acknowledgement, which fires on the falling edge — so a
    // background poll that raised `busy` made the Re-detect button flash
    // "Done" every four seconds, acknowledging an action nobody took.
    // Caught in the first capture (docs/proof/hardware-0901). A poll is
    // not the user waiting for something, and must not say it is.
    // PRP-0480: bounded probe. A hung helper must not leave callers stuck or
    // preserve stale hardware state when a later probe fails or times out.
    property int probeTimeoutSecs: 15
    property int probeWatchdogMs: 20000

    function _failProbe(msg, missing) {
        caps.busy = false;
        caps.doc = ({});
        caps.probed = false;
        caps.helperMissing = missing === true;
        caps.lastError = msg;
    }

    function refresh(silent) {
        if (prober.running)
            return;
        if (silent !== true)
            caps.busy = true;
        prober._resetRun();
        prober.running = true;
    }

    Process {
        id: prober
        running: false
        property bool _timedOut: false
        property bool _gotStdout: false
        property bool _parsedOk: false
        property bool _gotExit: false
        property int _exitCode: -1
        property int _runId: 0
        property string _parseError: ""
        property var _parsedDoc: null
        command: ["env", caps.execPath, "timeout", "-k", "2", String(Math.max(1, caps.probeTimeoutSecs)),
                  "nyxus-hwcaps", "--json"]

        function _resetRun() {
            prober._runId += 1;
            prober._timedOut = false;
            prober._gotStdout = false;
            prober._parsedOk = false;
            prober._gotExit = false;
            prober._exitCode = -1;
            prober._parseError = "";
            prober._parsedDoc = null;
        }

        function _settle() {
            if (prober._timedOut || !prober._gotExit || !prober._gotStdout)
                return;
            caps.busy = false;
            if (prober._exitCode === 124 || prober._exitCode === 137) {
                caps._failProbe("The hardware probe did not answer in time.", false);
                return;
            }
            if (prober._exitCode === 127) {
                caps._failProbe("nyxus-hwcaps is not installed on this machine.", true);
                return;
            }
            if (prober._exitCode !== 0) {
                caps._failProbe("The hardware probe exited " + prober._exitCode + ".", false);
                return;
            }
            if (!prober._parsedOk) {
                caps._failProbe(prober._parseError !== ""
                    ? prober._parseError
                    : "The hardware probe returned no data. Nothing below is trustworthy.", false);
                return;
            }
            caps.doc = prober._parsedDoc;
            caps.probed = true;
            caps.helperMissing = false;
            caps.lastError = "";
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (prober._timedOut)
                    return;
                var raw = String(this.text).trim();
                prober._gotStdout = true;
                if (raw === "") {
                    prober._parsedOk = false;
                    prober._parseError = "The hardware probe returned no data. Nothing below is trustworthy.";
                } else {
                    try {
                        var parsed = JSON.parse(raw);
                        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
                            prober._parsedOk = false;
                            prober._parseError = "The hardware probe returned something "
                                               + "that is not a hardware report. Nothing below is trustworthy.";
                        } else {
                            prober._parsedDoc = parsed;
                            prober._parsedOk = true;
                            prober._parseError = "";
                        }
                    } catch (e) {
                        // A parse failure wearing the costume of a reading is
                        // the defect this project has caught before (the
                        // usbguard status panel drew "0 devices" off a broken
                        // document). Say it instead of defaulting to empty.
                        prober._parsedOk = false;
                        prober._parseError = "The hardware probe returned something "
                                           + "that is not JSON. Nothing below is trustworthy.";
                    }
                }
                prober._settle();
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                var e = String(this.text).trim();
                if (e !== "")
                    console.warn("HardwareCaps: " + e);
            }
        }

        onExited: function (code) {
            if (prober._timedOut)
                return;
            prober._gotExit = true;
            prober._exitCode = code;
            prober._settle();
        }

        onRunningChanged: {
            if (prober.running)
                return;
            var rid = prober._runId;
            Qt.callLater(function () {
                if (prober._runId !== rid || prober.running || prober._timedOut)
                    return;
                if (!prober._gotExit) {
                    caps._failProbe("The hardware probe could not be started.", false);
                } else if (!prober._gotStdout) {
                    prober._gotStdout = true;
                    prober._settle();
                }
            });
        }
    }

    // Backstop in case `timeout` itself is missing or stuck.
    Timer {
        id: probeWatchdog
        interval: caps.probeWatchdogMs
        repeat: false
        running: prober.running
        onTriggered: {
            if (!prober.running)
                return;
            prober._timedOut = true;
            prober.running = false;
            caps._failProbe("The hardware probe did not answer in time.", false);
        }
    }

    // ── writing ─────────────────────────────────────────────────────────
    // One entry point. The helper decides whether the write needs root and
    // elevates itself through pkexec — the page never builds a pkexec
    // command line, so there is one privilege path for hardware and it is
    // the one the rest of this build already uses.
    function apply(target, value) {
        if (writer.running) {
            caps.lastNote = "Still applying the last change.";
            return;
        }
        caps.lastError = "";
        caps.lastNote = "";
        writer.target = target;
        writer.value = String(value);
        caps.busy = true;
        writer.running = true;
    }

    Process {
        id: writer
        running: false
        property string target: ""
        property string value: ""
        // 2026-11-18: bounded. A dismissed or never-drawn polkit prompt left
        // pkexec waiting 24 h+, and every later change was refused with
        // "Still applying the last change." `timeout` signals its whole
        // process group (helper + pkexec) after 60 s; exit 124 = timed out.
        command: ["env", caps.execPath, "timeout", "-k", "5", "60",
                  "nyxus-hwcaps", "set", writer.target, writer.value]

        stderr: StdioCollector {
            onStreamFinished: {
                var e = String(this.text).trim();
                if (e !== "")
                    caps.lastError = e.replace("nyxus-hwcaps: ", "");
            }
        }

        onExited: function (code) {
            caps.busy = false;
            if (code === 124 || code === 137)
                caps.lastError = "No answer to the password prompt within a "
                               + "minute, so nothing was changed.";
            // Always re-probe, success or failure. The value the page shows
            // is then what the kernel says, never what we asked for — a
            // write that "succeeded" while the value did not move is the
            // failure this build keeps finding, and the only defence is to
            // read back rather than to assume.
            if (code === 0 && caps.lastError === "")
                caps.lastNote = "Applied.";
            else if (caps.lastError === "")
                caps.lastError = "The change did not go through (exit " + code + ").";
            caps.refresh();
        }
    }

    // Backstop in case `timeout` itself is missing or stuck.
    Timer {
        id: writerWatchdog
        interval: 75000
        repeat: false
        running: writer.running
        onTriggered: {
            if (writer.running) {
                writer.running = false;
                caps.busy = false;
                caps.lastError = "No answer to the password prompt within a "
                               + "minute, so nothing was changed.";
            }
        }
    }

    // ── the watch ───────────────────────────────────────────────────────
    // Fan speed and temperature move; a page showing a frozen number is
    // lying quietly. But nothing may poll while nobody is looking.
    //
    // PRP-0025 / T-0029 (2026-12-18): the watch used to be an integer
    // counter, watch() +1 / unwatch() -1. One unpaired call (a surface hidden
    // instead of destroyed, an open replayed twice) left it above 0 forever,
    // and the live shell was caught starting `python3 nyxus-hwcaps --json`
    // every 4 s with no Settings page on screen (18-23 % idle CPU). It is now a
    // SET of named watchers:
    //   · watch(key) / unwatch(key) are idempotent: watching twice is one
    //     watcher, unwatching what is not there does nothing, so no order of
    //     calls can leave a phantom behind or count below zero;
    //   · each surface owns its own key. The Settings pages (SetPagePower,
    //     SetPageHardware: their "caps-watch" block) take a fresh key per
    //     instance (newKey), drop it whenever the page is hidden and again on
    //     destruction;
    //   · watch()/unwatch() with no key share the one key "anonymous": still
    //     idempotent, so a single caller (Hardware.qml's open/close) is exact;
    //   · an EMPTY key ("") is a surface that has not taken its key yet: every
    //     call with it does nothing;
    //   · the poll timer runs only while the set is non-empty, and stops the
    //     moment the last key leaves.
    // Diagnostic: if keys are still held while neither Settings nor the
    // Hardware app is open (the only surfaces that watch), it says so ONCE in
    // the log after leakGraceMs, naming the keys. A future watcher that is
    // meant to outlive those windows must add its surface to ownersShown.
    property var _watch: ({})                       // key -> ms when it started watching
    readonly property int watchers: Object.keys(caps._watch).length
    property int pollMs: 4000
    property int leakGraceMs: 60000
    property int _seq: 0
    readonly property bool ownersShown: Bus.settingsOpen || Bus.hardwareOpen

    function _key(key) {
        return (key === undefined || key === null) ? "anonymous" : String(key);
    }
    // A key no other surface holds: "<name>#<n>". Two instances of one page
    // each get their own, so closing one never stops the other's readings.
    function newKey(name) {
        caps._seq += 1;
        return (name ? String(name) : "watcher") + "#" + caps._seq;
    }
    function watching(key) { var k = caps._key(key); return k !== "" && caps._watch[k] !== undefined; }
    function watcherKeys() { return Object.keys(caps._watch); }

    // true when the key was added (and a probe started), false if it was held already.
    function watch(key) {
        var k = caps._key(key);
        if (k === "" || caps._watch[k] !== undefined)
            return false;
        var next = Object.assign({}, caps._watch);
        next[k] = Date.now();
        caps._watch = next;
        caps.refresh();
        return true;
    }
    // true when the key was held and is now gone, false if it was not held.
    function unwatch(key) {
        var k = caps._key(key);
        if (k === "" || caps._watch[k] === undefined)
            return false;
        var next = Object.assign({}, caps._watch);
        delete next[k];
        caps._watch = next;
        return true;
    }
    // The declarative form: `want(key, shown)` from a visibility change.
    function want(key, on) { return on ? caps.watch(key) : caps.unwatch(key); }

    property double _hiddenSince: 0
    property bool _leakWarned: false
    property string leakNote: ""                   // the last diagnostic, for tests and a debugger
    function _checkOwners(now) {
        if (caps.watchers === 0 || caps.ownersShown) {
            caps._hiddenSince = 0;
            caps._leakWarned = false;
            return;
        }
        if (caps._hiddenSince === 0) {
            caps._hiddenSince = now;
            return;
        }
        if (!caps._leakWarned && now - caps._hiddenSince >= caps.leakGraceMs) {
            caps._leakWarned = true;
            caps.leakNote = "HardwareCaps: still polling nyxus-hwcaps every " + caps.pollMs
                + " ms for [" + caps.watcherKeys().join(", ") + "] although neither Settings nor the "
                + "Hardware app has been open for " + Math.round((now - caps._hiddenSince) / 1000)
                + " s: a watcher was not released (PRP-0025)";
            console.warn(caps.leakNote);
        }
    }

    Timer {
        id: poll
        interval: caps.pollMs
        repeat: true
        running: caps.watchers > 0
        onTriggered: {
            caps._checkOwners(Date.now());
            caps.refresh(true);
        }
    }
}
