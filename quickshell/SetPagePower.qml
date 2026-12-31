pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Power.
//
// Backend: powerprofilesctl (power-profiles-daemon, packaged) and UPower
// via Sys.qml. Writes the profile the daemon actually has. No terminal.
//
// The page is three ice stones + a battery instrument, not a Current/Charge
// spreadsheet. Magma stays off this page (nothing here destroys).
//
// TRK-4300 · no-terminal pass. Three things that used to need a shell:
//
//   · LID AND POWER BUTTON. /etc/systemd/logind.conf.d/10-nyxus-lid.conf has
//     promised "Settings → Power → Lid close action" since it was written, and
//     there was no such control. The page now has THAT file — the only file it
//     touches — rewritten by the fixed-verb root helper
//     `pkexec /usr/local/libexec/nyxus-logind-helper lid A B C D` (T-0035, P1-8
//     part B; it used to be a pkexec `sh -c` that took the whole file on stdin).
//     The page passes four logind action names; the helper checks each, writes
//     the file from its own template atomically and sends logind SIGHUP. What
//     the page then SHOWS is what logind reports over D-Bus afterwards, never
//     what we asked for.
//   · SLEEP / HIBERNATE. Sleep asks logind (CanSuspend). Hibernate asks
//     `nyxus-hibernate --check --json`, the one authority the PowerMenu also
//     uses, and quotes its reason when the answer is no.
//   · BATTERY HEALTH. Design capacity vs full capacity and the cycle count,
//     straight from /sys/class/power_supply — the numbers the kernel has.
//
// DIRECTION A (Settings batch 1, 2026-11-28): the battery is ONE section (its summary row named
// the battery by the raw firmware model, "BIF0_9", and said the same figures as the Battery
// section under it, with a value and a chip side by side). Sleep, Restart and Shut down are rows
// with their button inside (they were a strip of loose buttons, Sleep greyed with no reason). The
// profile row always shows the current profile or says why there is none. Notes that used to be
// rows of their own ("Showing the saved settings…") are the section's chip, or a SetBanner when
// something failed.
//
// LAST SLEEP (S04-09 / resume-selfcheck, 2026-12-05): `nyxus-resume-check` (a user service) checks every wake
// (lock up first, Wi-Fi, Bluetooth, sound, screens, shell, battery drain, deep-sleep share) and writes
// ~/.local/state/nyxus/resume-last.json. The "Sleep and shut down" card shows that file: the last sleep, its
// problems in words, and how many of the recent ones were fine. Read-only; nothing here starts the checker.
//
// WHILE AWAY (P0-6b): idle backlight dim, display power off (DPMS), and opt-in
// automatic sleep are owned by hypridle (~/.config/hypr/hypridle.conf, managed
// section). Editing a timer rewrites only the managed section atomically and
// reloads hypridle, then reads both the file and running daemon back. Idle
// screensaver and idle screen lock stay exclusively in Quickshell
// (Screensaver.qml + lock-shell.qml, Settings → Keep awake) — never duplicated
// in hypridle.conf.
//
// AUTOMATIC PROFILE (P1-5b): switching the power profile on AC plug/unplug
// lives in Sys.qml (event-driven via UPower, zero polling, no startup clobber)
// so it runs even while Settings is closed. This page restricts profile choices
// to what `powerprofilesctl list` reports on this machine and refreshes when
// Sys completes an automatic switch.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Power")
    blurb: qsTr("Power profile, battery, lid and power button, sleep.")

    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    property string profile: ""
    property string lastNote: ""
    property bool profileFailed: false
    property bool _getterExitHandled: false

    readonly property var allProfiles: [
        { value: "power-saver", label: qsTr("Power saver"),
          sub: qsTr("Slower, but the battery lasts longer") },
        { value: "balanced", label: qsTr("Balanced"),
          sub: qsTr("The usual choice") },
        { value: "performance", label: qsTr("Performance"),
          sub: qsTr("Fastest, but warmer and louder") }
    ]
    property var availableProfileIds: []
    property bool listProbed: false
    property bool listSucceeded: false
    property bool _listExitHandled: false
    readonly property bool hasPpd: page.listProbed && page.listSucceeded
                                   && !page.profileFailed && page.profile !== ""
    readonly property var profiles: {
        if (!page.listProbed)
            return page.allProfiles;
        const out = [];
        for (let i = 0; i < page.allProfiles.length; ++i) {
            const p = page.allProfiles[i];
            if (page.availableProfileIds.indexOf(p.value) >= 0)
                out.push(p);
        }
        return out;
    }
    readonly property bool showAutoProfile: Sys.hasBattery && page.hasPpd && page.profiles.length > 1
    readonly property string acProfile: page._effectiveAutoProfile(Sys.acPowerProfile, "balanced")
    readonly property string batProfile: page._effectiveAutoProfile(Sys.batteryPowerProfile, "power-saver")

    function _effectiveAutoProfile(val, fallback) {
        const list = page.profiles;
        if (!list || list.length === 0)
            return fallback;
        for (let i = 0; i < list.length; ++i)
            if (list[i].value === val)
                return val;
        for (let j = 0; j < list.length; ++j)
            if (list[j].value === fallback)
                return fallback;
        return list[0].value;
    }

    function _parseProfileList(text) {
        const lines = String(text || "").split("\n");
        const found = [];
        for (let i = 0; i < lines.length; ++i) {
            const m = lines[i].match(/^\s*\*?\s*(power-saver|balanced|performance)\s*:\s*$/);
            if (m && found.indexOf(m[1]) < 0)
                found.push(m[1]);
        }
        page.availableProfileIds = found;
        if (found.length > 0) {
            page.listSucceeded = true;
            page.listProbed = true;
        }
    }

    function readProfile() {
        page._getterExitHandled = true;
        getter.running = false;
        page._getterExitHandled = false;
        getter.running = true;
    }

    function probeProfileList() {
        page._listExitHandled = true;
        profileListProbe.running = false;
        page._listExitHandled = false;
        profileListProbe.running = true;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.idleWriteError = false;
        page.readProfile();
        page.probeProfileList();
        logindProbe.running = true;
        hypridleProbe.running = true;
        hibProbe.running = true;
        batteryProbe.running = true;
    }

    Component.onCompleted: {
        page.readProfile();
        page.probeProfileList();
        logindProbe.running = true;
        hypridleProbe.running = true;
        hibProbe.running = true;
        batteryProbe.running = true;
    }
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
            capsWatch.key = HardwareCaps.newKey("settings-power");
            HardwareCaps.want(capsWatch.key, capsWatch.shown);
        }
        Component.onDestruction: HardwareCaps.unwatch(capsWatch.key)
    }
    // caps-watch: end

    Connections {
        target: Sys
        function onAutoPowerProfileApplied(profile, onAc, ok) {
            page.lastNote = ok ? "" : qsTr("Could not change the profile");
            page.readProfile();
        }
    }

    Process {
        id: getter
        running: false
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            id: getterOut
            onStreamFinished: {
                page.profile = String(this.text).trim();
                if (page.profile !== "")
                    page.profileFailed = false;
                profileChoice.value = Qt.binding(function () { return page.profile; });
            }
        }
        // no profile in the answer counts as "not available" too (a tool that exits 0 and says nothing)
        onExited: function (code) {
            page._getterExitHandled = true;
            if (code === 0 && page.profile === "")
                page.profile = String(getterOut.text || "").trim();
            page.profileFailed = code !== 0 || page.profile === "";
        }
        onRunningChanged: {
            if (!getter.running && !page._getterExitHandled) {
                page.profile = "";
                page.profileFailed = true;
            }
        }
    }

    Process {
        id: profileListProbe
        running: false
        command: ["powerprofilesctl", "list"]
        stdout: StdioCollector {
            id: profileListOut
            onStreamFinished: page._parseProfileList(String(this.text || ""))
        }
        onExited: function (code) {
            page._listExitHandled = true;
            if (code !== 0) {
                page.availableProfileIds = [];
                page.listSucceeded = false;
                page.listProbed = true;
                return;
            }
            if (page.availableProfileIds.length === 0)
                page._parseProfileList(String(profileListOut.text || ""));
            page.listSucceeded = page.availableProfileIds.length > 0;
            page.listProbed = true;
        }
        onRunningChanged: {
            if (!profileListProbe.running && !page._listExitHandled) {
                page.availableProfileIds = [];
                page.listSucceeded = false;
                page.listProbed = true;
            }
        }
    }

    Process {
        id: setter
        running: false
        property string want: "balanced"
        command: ["powerprofilesctl", "set", setter.want]
        onExited: function (code) {
            if (code !== 0) {
                page.lastNote = qsTr("Could not change the profile");
                profileMark.fail();
                return;
            }
            page.lastNote = "";
            page.readProfile();
        }
    }

    // ── lid and power button (logind) ─────────────────────────────────────
    // The live values come from logind itself. When busctl or the bus is not
    // there, the file is parsed instead and the page says it is showing the
    // file, not the running policy.
    property bool logindRead: false
    property bool logindFromFile: false
    property bool logindFileHad: false   // T-0242 fault 13: the lid file really existed and held keys
    property bool hasBusctl: true
    property bool hasPkexec: true
    property string lidBattery: ""
    property string lidAc: ""
    property string lidDocked: ""
    property string powerKey: ""
    property string canSuspend: ""
    property string logindNote: ""
    property string logindNoteKind: ""    // "ok" applied · "wait" password prompt · "warn" did not go through
    // What the last write asked for, so the read-back can be compared, and the one key of it that was changed.
    property var lidWant: null
    property string lidKey: ""
    // T-0137 (VER-0322 S4): from a kernel update to the restart nyxus-hibernate-hold lets a lid or key that would
    // hibernate sleep instead. logind reports "suspend" then, and writing that back would lose the setting for good.
    // KEY → what it is set to; the rows show and write that.
    property var logindHeld: ({})

    // The values logind itself accepts for these keys. Anything outside this
    // list is never written; a current value inside it is always shown, even
    // when it is not one of the four offered choices.
    readonly property var logindKnown: ["ignore", "poweroff", "reboot", "halt",
        "kexec", "suspend", "hibernate", "hybrid-sleep", "suspend-then-hibernate",
        "lock", "sleep", "factory-reset", "secure-attention-key"]

    function actionLabel(v) {
        switch (v) {
        case "suspend": return qsTr("Sleep");
        case "lock": return qsTr("Lock");
        case "ignore": return qsTr("Do nothing");
        case "hibernate": return qsTr("Hibernate");
        case "poweroff": return qsTr("Shut down");
        case "hybrid-sleep": return qsTr("Hybrid sleep");
        case "suspend-then-hibernate": return qsTr("Sleep, then hibernate");
        case "sleep": return qsTr("Sleep (system choice)");
        case "reboot": return qsTr("Restart");
        default: return v;
        }
    }

    function actionOptions(base, current) {
        var vals = base.slice();
        if (page.hibAvailable && vals.indexOf("hibernate") < 0)
            vals.push("hibernate");
        if (current !== "" && vals.indexOf(current) < 0
                && page.logindKnown.indexOf(current) >= 0)
            vals.push(current);
        var out = [];
        for (var i = 0; i < vals.length; ++i)
            out.push({ value: vals[i], label: page.actionLabel(vals[i]) });
        return out;
    }

    readonly property var lidOptions: page.actionOptions(["suspend", "lock", "ignore"], "")
    readonly property bool lidCanWrite: page.logindRead && page.hasPkexec
                                        && !lidWriter.running
    readonly property string lidWhyNot: !page.logindRead
        ? qsTr("Could not read the current lid policy")
        : !page.hasPkexec ? qsTr("Changing this needs the administrator prompt, which is missing")
        : qsTr("Applying…")

    Process {
        id: logindProbe
        running: false
        // Fixed script, no interpolated data. One line per key: `KEY value`.
        command: ["sh", "-c",
            '{ command -v pkexec >/dev/null 2>&1 && [ -x /usr/local/libexec/nyxus-logind-helper ]; } || echo "NOPKEXEC"\n'
          + 'if command -v busctl >/dev/null 2>&1; then\n'
          + '  for p in HandleLidSwitch HandleLidSwitchExternalPower HandleLidSwitchDocked HandlePowerKey; do\n'
          + '    v=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$p" 2>/dev/null) && echo "$p $v"\n'
          + '  done\n'
          + '  v=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend 2>/dev/null) && echo "CanSuspend $v"\n'
          + 'else\n'
          + '  echo "NOBUSCTL"\n'
          + 'fi\n'
          + 'sed -n "s/^# was /HELD /p" /run/systemd/logind.conf.d/90-nyxus-kernel.conf 2>/dev/null\n'
          + 'echo "FILE"\n'
          + 'cat /etc/systemd/logind.conf.d/10-nyxus-lid.conf 2>/dev/null\n']
        stdout: StdioCollector {
            onStreamFinished: page.parseLogind(String(this.text))
        }
    }

    function parseLogind(text) {
        var live = {}, file = {}, was = {}, held = {};
        var inFile = false;
        page.hasPkexec = text.indexOf("NOPKEXEC") < 0;
        page.hasBusctl = text.indexOf("NOBUSCTL") < 0;
        var lines = text.split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var l = lines[i].trim();
            if (l === "FILE") { inFile = true; continue; }
            if (!inFile) {
                var m = l.match(/^(\w+) s "([a-z-]*)"$/);
                if (m) live[m[1]] = m[2];
                var h = l.match(/^HELD (\w+)=([a-z-]+)$/);
                if (h) was[h[1]] = h[2];
            } else {
                var f = l.match(/^(\w+)\s*=\s*([a-z-]+)\s*$/);
                if (f) file[f[1]] = f[2];
            }
        }
        // logind's own defaults when a key is in no file at all.
        var defaults = { HandleLidSwitch: "suspend",
                         HandleLidSwitchExternalPower: "suspend",
                         HandleLidSwitchDocked: "ignore",
                         HandlePowerKey: "poweroff" };
        var src = live.HandleLidSwitch !== undefined ? live : null;
        page.logindFromFile = (src === null);
        // T-0242 fault 13: "From the saved file" is only true when the file was really there —
        // with no busctl AND no file, pick() falls back to logind's compiled defaults, which is
        // a guess, not a read file.
        page.logindFileHad = Object.keys(file).length > 0;
        // a change made here since then is in the file already, and newer than what the hold wrote down
        for (var key in was)
            if (src && src[key] === "suspend")
                held[key] = file[key] !== undefined ? file[key] : was[key];
        page.logindHeld = held;
        function pick(k) {
            if (held[k] !== undefined) return held[k];
            if (src) return src[k] !== undefined ? src[k] : "";
            if (k === "HandleLidSwitchExternalPower" && file[k] === undefined
                    && file.HandleLidSwitch !== undefined)
                return file.HandleLidSwitch;
            return file[k] !== undefined ? file[k] : defaults[k];
        }
        page.lidBattery = pick("HandleLidSwitch");
        page.lidAc = pick("HandleLidSwitchExternalPower");
        page.lidDocked = pick("HandleLidSwitchDocked");
        page.powerKey = pick("HandlePowerKey");
        page.canSuspend = live.CanSuspend !== undefined ? live.CanSuspend : "";
        page.logindRead = page.lidBattery !== "";

        if (page.lidWant) {
            Bus.logindPolicyChanged();      // SessionEnd re-reads HandlePowerKey (power-button inhibitor)
            var w = page.lidWant;
            page.lidWant = null;
            if (page.logindFromFile) {
                page.logindNote = qsTr("Saved. Could not ask logind to confirm · showing the file.");
                page.logindNoteKind = "warn";
            } else if (Object.keys(w).every(function (k) { return w[k] === live[k] || (held[k] === w[k] && k !== page.lidKey); })) {
                page.logindNote = qsTr("Applied · logind confirms the new policy.");
                page.logindNoteKind = "ok";
            } else {
                page.logindNote = qsTr("Saved, but logind still reports the old policy. It takes effect after a restart.");
                page.logindNoteKind = "warn";
            }
        }
    }

    // Change ONE key; the other three are written as logind reports them now, a held one as it is set.
    function setLogind(key, value) {
        if (!page.lidCanWrite || page.logindKnown.indexOf(value) < 0)
            return;
        var v = {
            HandleLidSwitch: page.lidBattery,
            HandleLidSwitchExternalPower: page.lidAc,
            HandleLidSwitchDocked: page.lidDocked,
            HandlePowerKey: page.powerKey
        };
        if (v[key] === value)
            return;
        v[key] = value;
        for (var k in v)
            if (page.logindKnown.indexOf(v[k]) < 0)
                return;
        page.lidWant = v;
        page.lidKey = key;
        lidWriter.values = [v.HandleLidSwitch, v.HandleLidSwitchExternalPower,
                            v.HandleLidSwitchDocked, v.HandlePowerKey];
        page.logindNote = qsTr("Waiting for your password…");
        page.logindNoteKind = "wait";
        lidWriter.running = true;
    }

    function pkexecNote(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        if (code === 126)
            return qsTr("The password prompt was dismissed, so nothing was changed.");
        if (code === 127)
            return qsTr("Not authorised, so nothing was changed.");
        return qsTr("The change did not go through (exit %1).").arg(code);
    }

    Process {
        id: lidWriter
        running: false
        property var values: []
        // ONE elevation of ONE fixed-verb helper (T-0035): four logind action
        // names as arguments, no file body, no shell. The helper refuses any
        // name logind does not know, writes 10-nyxus-lid.conf from its own
        // template through a temp file renamed over it, then sends logind SIGHUP
        // (libexec/nyxus-logind-helper, polkit action com.nyxus.power.lid).
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",
                  "/usr/bin/pkexec", "/usr/local/libexec/nyxus-logind-helper", "lid"].concat(lidWriter.values)
        onExited: function (code) {
            if (code !== 0) {
                page.lidWant = null;
                page.logindNote = page.pkexecNote(code);
                page.logindNoteKind = "warn";
            }
            // Read back either way: the page shows what logind says.
            logindProbe.running = true;
        }
    }

    // Backstop in case `timeout` itself is missing or stuck.
    Timer {
        interval: 75000
        repeat: false
        running: lidWriter.running
        onTriggered: {
            if (lidWriter.running) {
                lidWriter.running = false;
                page.logindNote = page.pkexecNote(124);
                page.logindNoteKind = "warn";
            }
        }
    }

    // ── while away: display dim / screen off / opt-in auto-sleep (hypridle) ──
    // Read back from ~/.config/hypr/hypridle.conf + live hypridle process.
    // Screensaver and idle lock stay exclusively in Quickshell (Screensaver.qml).
    property bool hypridleRead: false
    property bool hypridleUnreadable: false
    property bool hasHypridle: true
    property bool hypridleRunning: false
    property bool hasBrightnessctl: true
    property bool hasBacklight: true
    property int idleDimSecs: 0
    property int idleDpmsSecs: 0
    property int idleSuspendSecs: 0
    property bool idleUnmanagedDim: false
    property bool idleUnmanagedDpms: false
    property bool idleUnmanagedSuspend: false
    property bool idleWriteError: false
    property string idleNote: ""
    property string idleNoteKind: ""    // "ok" applied · "warn" problem or daemon paused
    property var idleWant: null

    readonly property string idleWhyNot: !page.hasHypridle
        ? qsTr("hypridle is not installed, so idle display and sleep timers cannot run")
        : page.hypridleUnreadable
          ? qsTr("Could not read hypridle.conf")
          : qsTr("Reading the idle policy…")

    function idleTimeLabel(sec) {
        const n = Math.round(Number(sec));
        if (!isFinite(n) || n <= 0)
            return qsTr("Off");
        if (n < 60)
            return qsTr("%1 s").arg(n);
        if (n % 60 !== 0)
            return qsTr("%1 min %2 s").arg(Math.floor(n / 60)).arg(n % 60);
        const m = Math.round(n / 60);
        if (m < 60)
            return qsTr("%1 min").arg(m);
        const h = Math.floor(m / 60), r = m % 60;
        return r === 0 ? qsTr("%1 h").arg(h) : qsTr("%1 h %2 min").arg(h).arg(r);
    }

    function idleOptions(base, current) {
        const vals = base.slice();
        const cur = Math.round(Number(current));
        if (isFinite(cur) && cur >= 0 && vals.indexOf(cur) < 0) {
            vals.push(cur);
            vals.sort(function (a, b) { return a - b; });
        }
        const out = [];
        for (let i = 0; i < vals.length; ++i)
            out.push({ value: String(vals[i]), label: page.idleTimeLabel(vals[i]) });
        return out;
    }

    readonly property string dimSub: !page.hasBacklight && page.idleDimSecs > 0
        ? qsTr("Set to %1, but no built-in screen backlight was found (has no effect here)").arg(page.idleTimeLabel(page.idleDimSecs))
        : page.idleDimSecs > 0
          ? qsTr("Dims the backlight after %1 idle · restores brightness on input or wake").arg(page.idleTimeLabel(page.idleDimSecs))
          : qsTr("Off · screen brightness stays as you set it")

    // T-0122 / PRP-0204: battery-only display-off and idle-sleep timers. Read from either the legacy
    // `$battery_screen_off` / `$battery_sleep` listeners outside the managed block or the managed
    // `battery-dpms` / `battery-suspend` stages inside it, and editable from Settings when on battery hardware.
    property int batteryDpmsSecs: 0
    property int batterySleepSecs: 0
    property bool idleBatteryManaged: false
    readonly property bool _hasBattery: Sys.hasBattery

    readonly property string dpmsSub: page.idleDpmsSecs > 0
        ? (Sys.hasBattery
           ? qsTr("While plugged in, powers the display off after %1 idle · any key or mouse move wakes it").arg(page.idleTimeLabel(page.idleDpmsSecs))
           : qsTr("Powers the display off after %1 idle · any key or mouse move wakes it").arg(page.idleTimeLabel(page.idleDpmsSecs)))
        : (Sys.hasBattery
           ? qsTr("Off while plugged in · the display stays powered on")
           : qsTr("Off · the display stays powered on"))

    readonly property string batteryDpmsSub: page.batteryDpmsSecs > 0
        ? qsTr("On battery, powers the display off after %1 idle · any key or mouse move wakes it").arg(page.idleTimeLabel(page.batteryDpmsSecs))
        : qsTr("Off on battery · the display stays powered on")

    readonly property string suspendSub: page.idleSuspendSecs > 0
        ? (Sys.hasBattery
           ? qsTr("While plugged in, locks the screen and sleeps after %1 idle").arg(page.idleTimeLabel(page.idleSuspendSecs))
           : qsTr("Locks the screen and sleeps after %1 idle").arg(page.idleTimeLabel(page.idleSuspendSecs)))
        : Sys.hasBattery && page.batterySleepSecs > 0
          ? qsTr("Off while plugged in · on battery it sleeps after %1 idle").arg(page.idleTimeLabel(page.batterySleepSecs))
          : Sys.hasBattery
            ? qsTr("Off while plugged in · stays awake until you close the lid or choose Sleep")
            : qsTr("Off · stays awake until you close the lid or choose Sleep")

    readonly property string batterySleepSub: page.batterySleepSecs > 0
        ? qsTr("On battery, locks the screen and sleeps after %1 idle").arg(page.idleTimeLabel(page.batterySleepSecs))
        : qsTr("Off on battery · stays awake until you close the lid or choose Sleep")

    Process {
        id: hypridleProbe
        running: false
        command: ["env", page.execPath, "sh", "-c",
            'command -v hypridle >/dev/null 2>&1 || echo "NOHYPRIDLE"\n'
          + 'if pgrep -u "$(id -u)" -x hypridle >/dev/null 2>&1; then echo "RUNNING"; fi\n'
          + 'if command -v brightnessctl >/dev/null 2>&1; then\n'
          + '  brightnessctl -c backlight g >/dev/null 2>&1 && echo "HASBACKLIGHT"\n'
          + 'else\n'
          + '  echo "NOBRIGHTNESSCTL"\n'
          + 'fi\n'
          + 'cfg="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hypridle.conf"\n'
          + 'if [ -e "$cfg" ] && [ ! -r "$cfg" ]; then echo "UNREADABLE"; fi\n'
          + 'echo "FILE"\n'
          + '[ -r "$cfg" ] && cat "$cfg" 2>/dev/null || true\n']
        stdout: StdioCollector {
            onStreamFinished: page.parseHypridle(String(this.text))
        }
    }

    function parseHypridle(text) {
        const lines = text.split("\n");
        let inFile = false;
        let hasHypridle = true;
        let running = false;
        let hasBrightnessctl = true;
        let hasBacklight = false;
        let unreadable = false;

        let inManaged = false;
        let inListener = false;
        let listenerManaged = false;
        let stage = "";
        let timeout = 0;
        let onTimeout = "";

        let dimSecs = 0, dpmsSecs = 0, suspendSecs = 0;
        let unmanagedDim = false, unmanagedDpms = false, unmanagedSuspend = false;
        let batteryDpmsVar = 0, batterySleepVar = 0;
        let hasLegacyBatDpms = false, hasLegacyBatSleep = false;
        let managedHasBattery = false, managedBatDpms = 0, managedBatSleep = 0;

        function commitListener() {
            if (!inListener) return;
            let s = stage;
            if (s === "") {
                if (/\bsystemctl\s+suspend\b/.test(onTimeout))
                    s = "suspend";
                else if (/\bdpms\b/.test(onTimeout) && /\boff\b/.test(onTimeout))
                    s = "dpms";
                else if (/\bbrightnessctl\b/.test(onTimeout))
                    s = "dim";
            }
            if (timeout > 0 && s !== "") {
                if (s === "dim") {
                    if (listenerManaged || dimSecs === 0) dimSecs = timeout;
                    if (!listenerManaged) unmanagedDim = true;
                } else if (s === "dpms") {
                    if (listenerManaged || dpmsSecs === 0) dpmsSecs = timeout;
                    if (!listenerManaged) unmanagedDpms = true;
                } else if (s === "suspend") {
                    if (listenerManaged || suspendSecs === 0) suspendSecs = timeout;
                    if (!listenerManaged) unmanagedSuspend = true;
                } else if (s === "battery-dpms" && listenerManaged) {
                    managedHasBattery = true;
                    managedBatDpms = timeout;
                } else if (s === "battery-suspend" && listenerManaged) {
                    managedHasBattery = true;
                    managedBatSleep = timeout;
                }
            }
            inListener = false;
            listenerManaged = false;
            stage = "";
            timeout = 0;
            onTimeout = "";
        }

        for (let i = 0; i < lines.length; ++i) {
            const trimmed = lines[i].trim();
            if (!inFile) {
                if (trimmed === "FILE") { inFile = true; continue; }
                if (trimmed === "NOHYPRIDLE") hasHypridle = false;
                else if (trimmed === "RUNNING") running = true;
                else if (trimmed === "NOBRIGHTNESSCTL") hasBrightnessctl = false;
                else if (trimmed === "HASBACKLIGHT") hasBacklight = true;
                else if (trimmed === "UNREADABLE") unreadable = true;
                continue;
            }
            if (trimmed.indexOf("NYXUS-IDLE-MANAGED:BEGIN") >= 0) { inManaged = true; continue; }
            if (trimmed.indexOf("NYXUS-IDLE-MANAGED:END") >= 0) { commitListener(); inManaged = false; continue; }

            if (inManaged && /^#\s*(?:Stage|nyxus-stage):\s*battery-(?:dpms|suspend)\b/.test(trimmed))
                managedHasBattery = true;

            if (inListener) {
                const st = trimmed.match(/^#\s*nyxus-stage:\s*(dim|dpms|suspend|battery-dpms|battery-suspend)\b/);
                if (st) { stage = st[1]; continue; }
                if (trimmed === "" || trimmed.charAt(0) === "#") continue;
                if (/^\}\s*(#.*)?$/.test(trimmed)) { commitListener(); continue; }
                const btm = trimmed.match(/^timeout\s*=\s*\$battery_(screen_off|sleep)\b/);
                if (btm && !listenerManaged) {
                    if (btm[1] === "screen_off") hasLegacyBatDpms = true;
                    else hasLegacyBatSleep = true;
                    continue;
                }
                const tm = trimmed.match(/^timeout\s*=\s*(\d+)/);
                if (tm) { timeout = parseInt(tm[1], 10); continue; }
                const ot = trimmed.match(/^on-timeout\s*=\s*(.+)$/);
                if (ot) { onTimeout = ot[1].trim(); continue; }
            } else {
                if (trimmed === "" || trimmed.charAt(0) === "#") continue;
                const bv = trimmed.match(/^\$battery_(screen_off|sleep)\s*=\s*(\d+)/);
                if (bv) {
                    if (bv[1] === "sleep") batterySleepVar = parseInt(bv[2], 10);
                    else batteryDpmsVar = parseInt(bv[2], 10);
                    continue;
                }
                if (/^listener\s*\{\s*(#.*)?$/.test(trimmed)) {
                    inListener = true;
                    listenerManaged = inManaged;
                    stage = "";
                    timeout = 0;
                    onTimeout = "";
                }
            }
        }
        commitListener();

        page.hasHypridle = hasHypridle;
        page.hypridleRunning = running;
        page.hasBrightnessctl = hasBrightnessctl;
        page.hasBacklight = hasBacklight;
        page.hypridleUnreadable = unreadable;
        page.idleDimSecs = dimSecs;
        page.idleDpmsSecs = dpmsSecs;
        page.idleSuspendSecs = suspendSecs;
        page.idleBatteryManaged = managedHasBattery;
        // Managed battery stages take ownership once migrated; otherwise read the legacy $battery_* listeners.
        page.batteryDpmsSecs = managedHasBattery ? managedBatDpms : (hasLegacyBatDpms ? batteryDpmsVar : 0);
        page.batterySleepSecs = managedHasBattery ? managedBatSleep : (hasLegacyBatSleep ? batterySleepVar : 0);
        page.idleUnmanagedDim = unmanagedDim;
        page.idleUnmanagedDpms = unmanagedDpms;
        page.idleUnmanagedSuspend = unmanagedSuspend;
        page.hypridleRead = !unreadable;

        if (page.idleWant) {
            const w = page.idleWant;
            page.idleWant = null;
            const matched = (page.idleUnmanagedDim || w.dim === page.idleDimSecs)
                         && (page.idleUnmanagedDpms || w.dpms === page.idleDpmsSecs)
                         && (page.idleUnmanagedSuspend || w.suspend === page.idleSuspendSecs)
                         && (!w.batteryManaged || (w.batteryDpms === page.batteryDpmsSecs && w.batterySleep === page.batterySleepSecs));
            if (!matched) {
                page.idleNote = qsTr("Saved, but hypridle.conf still reports a different timer.");
                page.idleNoteKind = "warn";
            } else if (!page.hypridleRunning) {
                page.idleNote = qsTr("Saved to hypridle.conf, but hypridle is not running · timers take effect once it starts.");
                page.idleNoteKind = "warn";
            } else {
                page.idleNote = qsTr("Applied · hypridle reloaded with the new timers.");
                page.idleNoteKind = "ok";
            }
        } else if (!page.idleWriteError) {
            const anyTimer = dimSecs > 0 || dpmsSecs > 0 || suspendSecs > 0
                          || (!!page._hasBattery && (page.batteryDpmsSecs > 0 || page.batterySleepSecs > 0));
            if (hasHypridle && !running && anyTimer) {
                page.idleNote = qsTr("hypridle is not running right now, so these timers are paused until it starts.");
                page.idleNoteKind = "warn";
            } else {
                page.idleNote = "";
                page.idleNoteKind = "";
            }
        }
    }

    function hypridleManagedBlock(v) {
        const restoreCmd = "sh -c 'd=\"${XDG_RUNTIME_DIR:-}\"; [ -d \"$d\" ] || exit 0; f=\"$d/nyxus-idle-dim\"; [ -f \"$f\" ] && [ ! -L \"$f\" ] && [ -r \"$f\" ] || exit 0; saved=$(cat \"$f\" 2>/dev/null); rm -f \"$f\"; case \"$saved\" in \"\"|*[!0-9]*) exit 0 ;; esac; [ \"$saved\" -gt 0 ] && command -v brightnessctl >/dev/null 2>&1 && brightnessctl -q -c backlight set \"$saved\"'";
        const dimCmd = "sh -c 'command -v brightnessctl >/dev/null 2>&1 || exit 0; d=\"${XDG_RUNTIME_DIR:-}\"; [ -d \"$d\" ] || exit 0; cur=$(brightnessctl -c backlight g 2>/dev/null) || exit 0; max=$(brightnessctl -c backlight m 2>/dev/null) || exit 0; [ \"$max\" -gt 0 ] 2>/dev/null || exit 0; floor=$((max * 5 / 100)); [ \"$floor\" -lt 1 ] && floor=1; cap=$((max * 20 / 100)); [ \"$cap\" -lt \"$floor\" ] && cap=$floor; tgt=$((cur / 2)); [ \"$tgt\" -gt \"$cap\" ] && tgt=$cap; [ \"$tgt\" -lt \"$floor\" ] && tgt=$floor; f=\"$d/nyxus-idle-dim\"; if [ \"$cur\" -gt \"$tgt\" ]; then [ -s \"$f\" ] || (umask 077 && printf \"%s\\n\" \"$cur\" > \"$f\"); brightnessctl -q -c backlight set \"$tgt\"; fi'";
        const bat = !!v.batteryManaged;
        let out = "# ── NYXUS-IDLE-MANAGED:BEGIN ─────────────────────────────────────────\n"
                + "# Managed by Settings → Power → \"While away\" (P0-6b).\n"
                + "# Edits outside this block (general {}, custom listeners) are preserved.\n"
                + "# Screensaver and idle lock stay in Quickshell (Screensaver.qml / Keep awake),\n"
                + "# never duplicated here.\n\n";
        if (v.dim > 0) {
            out += "# Stage: dim (backlight class only; halves current brightness capped at 20%,\n"
                 + "# floor 5%, never brightens; saves pre-dim value once to XDG_RUNTIME_DIR and\n"
                 + "# deletes on restore so stale values cannot stick across sleeps).\n"
                 + "listener {\n"
                 + "  # nyxus-stage: dim\n"
                 + "  timeout    = " + v.dim + "\n"
                 + "  on-timeout = " + dimCmd + "\n"
                 + "  on-resume  = " + restoreCmd + "\n"
                 + "}\n\n";
        } else {
            out += "# Stage: dim (off)\n\n";
        }
        if (v.dpms > 0) {
            const dpmsOnTimeout = bat
                ? "sh -c '[ \"$(systemd-ac-power --verbose)\" != no ] || exit 0; hyprctl dispatch \"hl.dsp.dpms({action = \\\"off\\\"})\"; hyprctl dispatch dpms off'"
                : "hyprctl dispatch 'hl.dsp.dpms({action = \"off\"})' ; hyprctl dispatch dpms off";
            out += "# Stage: dpms (display power off; dual-form for Hyprland 0.57 Lua + legacy,\n"
                 + "# with idempotent backlight restore on resume so screen never wakes dim/black).\n"
                 + "listener {\n"
                 + "  # nyxus-stage: dpms\n"
                 + "  timeout    = " + v.dpms + "\n"
                 + "  on-timeout = " + dpmsOnTimeout + "\n"
                 + "  on-resume  = hyprctl dispatch 'hl.dsp.dpms({action = \"on\"})' ; hyprctl dispatch dpms on ; " + restoreCmd + "\n"
                 + "}\n\n";
        } else {
            out += "# Stage: dpms (off)\n\n";
        }
        if (v.suspend > 0) {
            const suspendOnTimeout = bat
                ? "sh -c '[ \"$(systemd-ac-power --verbose)\" != no ] || exit 0; exec systemctl --no-ask-password suspend'"
                : "systemctl suspend";
            out += "# Stage: suspend (opt-in; triggers general.before_sleep_cmd + inhibit_sleep = 3\n"
                 + "# so nyxus-lock-guard always locks the session before suspending).\n"
                 + "listener {\n"
                 + "  # nyxus-stage: suspend\n"
                 + "  timeout    = " + v.suspend + "\n"
                 + "  on-timeout = " + suspendOnTimeout + "\n"
                 + "}\n";
        } else {
            out += "# Stage: suspend (off by default while S04-09 hardware sleep verification is open;\n"
                 + "# enable in Settings → Power → \"While away\" → \"Sleep when idle\").\n";
        }
        if (bat) {
            const batDpms = Math.max(0, Math.round(Number(v.batteryDpms) || 0));
            const batSleep = Math.max(0, Math.round(Number(v.batterySleep) || 0));
            out += "\n";
            if (batDpms > 0) {
                out += "# Stage: battery-dpms (on battery only; systemd-ac-power --verbose must report \"no\").\n"
                     + "listener {\n"
                     + "  # nyxus-stage: battery-dpms\n"
                     + "  timeout    = " + batDpms + "\n"
                     + "  on-timeout = sh -c '[ \"$(systemd-ac-power --verbose)\" = no ] || exit 0; hyprctl dispatch \"hl.dsp.dpms({action = \\\"off\\\"})\"; hyprctl dispatch dpms off'\n"
                     + "  on-resume  = sh -c 'hyprctl monitors -j | grep -q \"\\\"dpmsStatus\\\": false\" || exit 0; hyprctl dispatch \"hl.dsp.dpms({action = \\\"on\\\"})\"; hyprctl dispatch dpms on' ; " + restoreCmd + "\n"
                     + "}\n\n";
            } else {
                out += "# Stage: battery-dpms (off)\n\n";
            }
            if (batSleep > 0) {
                out += "# Stage: battery-suspend (on battery only; systemd-ac-power --verbose must report \"no\",\n"
                     + "# so a desktop or plugged-in machine never sleeps here; locks first via before_sleep_cmd).\n"
                     + "listener {\n"
                     + "  # nyxus-stage: battery-suspend\n"
                     + "  timeout    = " + batSleep + "\n"
                     + "  on-timeout = sh -c '[ \"$(systemd-ac-power --verbose)\" = no ] || exit 0; exec systemctl --no-ask-password suspend'\n"
                     + "}\n";
            } else {
                out += "# Stage: battery-suspend (off)\n";
            }
        }
        out += "# ── NYXUS-IDLE-MANAGED:END ───────────────────────────────────────────\n";
        return out;
    }

    function setIdle(stage, secs) {
        if (!page.hasHypridle || !page.hypridleRead || hypridleWriter.running)
            return;
        const s = Math.round(Number(secs));
        if (!isFinite(s) || s < 0 || s > 86400)
            return;
        const manageBat = Sys.hasBattery || page.idleBatteryManaged
                       || stage === "battery-dpms" || stage === "battery-suspend";
        const v = {
            dim: page.idleUnmanagedDim ? 0 : page.idleDimSecs,
            dpms: page.idleUnmanagedDpms ? 0 : page.idleDpmsSecs,
            suspend: page.idleUnmanagedSuspend ? 0 : page.idleSuspendSecs,
            batteryManaged: manageBat,
            batteryDpms: manageBat ? page.batteryDpmsSecs : 0,
            batterySleep: manageBat ? page.batterySleepSecs : 0
        };
        if (stage === "dim") {
            if (page.idleUnmanagedDim || v.dim === s) return;
            v.dim = s;
        } else if (stage === "dpms") {
            if (page.idleUnmanagedDpms || v.dpms === s) return;
            v.dpms = s;
        } else if (stage === "suspend") {
            if (page.idleUnmanagedSuspend || v.suspend === s) return;
            v.suspend = s;
        } else if (stage === "battery-dpms") {
            if (v.batteryDpms === s) return;
            v.batteryDpms = s;
        } else if (stage === "battery-suspend") {
            if (v.batterySleep === s) return;
            v.batterySleep = s;
        } else {
            return;
        }
        page.idleWriteError = false;
        page.idleWant = v;
        hypridleWriter.payload = page.hypridleManagedBlock(v);
        page.idleNote = qsTr("Applying…");
        page.idleNoteKind = "";
        hypridleWriter.stdinEnabled = true;
        hypridleWriter.running = true;
    }

    Process {
        id: hypridleWriter
        running: false
        stdinEnabled: false
        property string payload: ""
        // Fixed script, no interpolated values. Atomically replaces only the
        // NYXUS-IDLE-MANAGED block inside ~/.config/hypr/hypridle.conf (or
        // appends it cleanly if absent, or creates a safe default general {}
        // if no file exists yet), stripping legacy unmanaged $battery_screen_off /
        // $battery_sleep definitions & listeners only when migrating them into
        // the managed block, then reloads hypridle.
        command: ["env", page.execPath, "sh", "-c",
            'set -e\n'
          + 'dir="${XDG_CONFIG_HOME:-$HOME/.config}/hypr"\n'
          + 'cfg="$dir/hypridle.conf"\n'
          + 'mkdir -p "$dir"\n'
          + 'blk=$(mktemp "$dir/.hypridle-blk.XXXXXX")\n'
          + 'tmp=$(mktemp "$dir/.hypridle-tmp.XXXXXX")\n'
          + 'trap \'rm -f "$blk" "$tmp"\' EXIT\n'
          + 'cat > "$blk"\n'
          + 'strip_bat=0\n'
          + 'grep -qE \'^# Stage: battery-(dpms|suspend)\\b\' "$blk" && strip_bat=1 || true\n'
          + 'filter_legacy() {\n'
          + '  if [ "$strip_bat" -eq 0 ]; then cat; return; fi\n'
          + '  awk \'\n'
          + '    BEGIN { in_l = 0; is_bat = 0; buf = "" }\n'
          + '    !in_l && /^[ \\t]*\\$battery_(screen_off|sleep)[ \\t]*=/ { next }\n'
          + '    !in_l && /^[ \\t]*listener[ \\t]*\\{([ \\t]*(#.*)?)?$/ { in_l = 1; is_bat = 0; buf = $0 "\\n"; next }\n'
          + '    in_l {\n'
          + '      buf = buf $0 "\\n"\n'
          + '      if ($0 ~ /^[ \\t]*timeout[ \\t]*=[ \\t]*\\$battery_(screen_off|sleep)([^A-Za-z0-9_]|$)/) is_bat = 1\n'
          + '      if ($0 ~ /^[ \\t]*\\}[ \\t]*(#.*)?$/) {\n'
          + '        if (!is_bat) printf "%s", buf\n'
          + '        in_l = 0; is_bat = 0; buf = ""\n'
          + '      }\n'
          + '      next\n'
          + '    }\n'
          + '    { print }\n'
          + '    END { if (in_l && !is_bat) printf "%s", buf }\n'
          + '  \'\n'
          + '}\n'
          + 'if [ -f "$cfg" ]; then\n'
          + '  bc=$(awk \'index($0, "NYXUS-IDLE-MANAGED:BEGIN") > 0 { n++ } END { print n + 0 }\' "$cfg")\n'
          + '  ec=$(awk \'index($0, "NYXUS-IDLE-MANAGED:END") > 0 { n++ } END { print n + 0 }\' "$cfg")\n'
          + '  if [ "$bc" -eq 0 ] && [ "$ec" -eq 0 ]; then\n'
          + '    filter_legacy < "$cfg" > "$tmp"\n'
          + '    [ -s "$tmp" ] && printf \'\\n\' >> "$tmp"\n'
          + '    cat "$blk" >> "$tmp"\n'
          + '  elif [ "$bc" -eq 1 ] && [ "$ec" -eq 1 ]; then\n'
          + '    bl=$(awk \'index($0, "NYXUS-IDLE-MANAGED:BEGIN") > 0 { print NR; exit }\' "$cfg")\n'
          + '    el=$(awk \'index($0, "NYXUS-IDLE-MANAGED:END") > 0 { print NR; exit }\' "$cfg")\n'
          + '    [ "$bl" -lt "$el" ] || { echo "malformed managed markers" >&2; exit 4; }\n'
          + '    awk -v bl="$bl" \'NR < bl { print }\' "$cfg" | filter_legacy > "$tmp"\n'
          + '    cat "$blk" >> "$tmp"\n'
          + '    awk -v el="$el" \'NR > el { print }\' "$cfg" | filter_legacy >> "$tmp"\n'
          + '  else\n'
          + '    echo "malformed managed markers" >&2\n'
          + '    exit 4\n'
          + '  fi\n'
          + 'else\n'
          + '  cat <<\'NYXUS_EOF\' > "$tmp"\n'
          + '# Nyxus Suxyn · hypridle configuration\n'
          + 'general {\n'
          + '  lock_cmd         = nyxus-sound lock ; (nyxus-lock-weather update &) ; pidof hyprlock || nyxus-lock-guard\n'
          + '  unlock_cmd       = nyxus-sound unlock\n'
          + '  before_sleep_cmd = (nyxus-lock-weather update &) ; nyxus-lock-guard\n'
          + '  after_sleep_cmd  = hyprctl dispatch \'hl.dsp.dpms({action = "on"})\' ; hyprctl dispatch dpms on ; sh -c \'d="${XDG_RUNTIME_DIR:-}"; [ -d "$d" ] || exit 0; f="$d/nyxus-idle-dim"; [ -f "$f" ] && [ ! -L "$f" ] && [ -r "$f" ] || exit 0; saved=$(cat "$f" 2>/dev/null); rm -f "$f"; case "$saved" in ""|*[!0-9]*) exit 0 ;; esac; [ "$saved" -gt 0 ] && command -v brightnessctl >/dev/null 2>&1 && brightnessctl -q -c backlight set "$saved"\'\n'
          + '  ignore_dbus_inhibit = false\n'
          + '  inhibit_sleep = 3\n'
          + '}\n'
          + '\n'
          + 'NYXUS_EOF\n'
          + '  cat "$blk" >> "$tmp"\n'
          + 'fi\n'
          + 'chmod 0644 "$tmp"\n'
          + 'mv -f "$tmp" "$cfg"\n'
          + 'd="${XDG_RUNTIME_DIR:-}"\n'
          + 'if [ -d "$d" ]; then\n'
          + '  f="$d/nyxus-idle-dim"\n'
          + '  if [ -f "$f" ] && [ ! -L "$f" ] && [ -r "$f" ]; then\n'
          + '    saved=$(cat "$f" 2>/dev/null)\n'
          + '    rm -f "$f"\n'
          + '    case "$saved" in ""|*[!0-9]*) ;; *) [ "$saved" -gt 0 ] && command -v brightnessctl >/dev/null 2>&1 && { brightnessctl -q -c backlight set "$saved" || true; } ;; esac\n'
          + '  fi\n'
          + 'fi\n'
          + 'if command -v hypridle >/dev/null 2>&1; then\n'
          + '  if systemctl --user is-active --quiet hypridle.service 2>/dev/null; then\n'
          + '    systemctl --user restart hypridle.service\n'
          + '  else\n'
          + '    uid=$(id -u)\n'
          + '    pkill -u "$uid" -x hypridle 2>/dev/null || true\n'
          + '    i=0\n'
          + '    while [ "$i" -lt 20 ] && pgrep -u "$uid" -x hypridle >/dev/null 2>&1; do\n'
          + '      sleep 0.1\n'
          + '      i=$((i + 1))\n'
          + '    done\n'
          + '    if command -v setsid >/dev/null 2>&1; then\n'
          + '      setsid -f hypridle </dev/null >/dev/null 2>&1\n'
          + '    else\n'
          + '      nohup hypridle </dev/null >/dev/null 2>&1 &\n'
          + '    fi\n'
          + '    sleep 0.25\n'
          + '  fi\n'
          + 'fi\n']
        onStarted: {
            hypridleWriter.write(hypridleWriter.payload);
            hypridleWriter.stdinEnabled = false;
        }
        onExited: function (code) {
            if (code !== 0) {
                page.idleWant = null;
                page.idleWriteError = true;
                page.idleNote = code === 4
                    ? qsTr("Could not update hypridle.conf because its Settings markers are incomplete · nothing was changed.")
                    : qsTr("Could not save or reload hypridle (exit %1).").arg(code);
                page.idleNoteKind = "warn";
            }
            hypridleProbe.running = true;
        }
    }

    Timer {
        interval: 15000
        repeat: false
        running: hypridleWriter.running
        onTriggered: {
            if (hypridleWriter.running) {
                hypridleWriter.running = false;
                page.idleWant = null;
                page.idleWriteError = true;
                page.idleNote = qsTr("Timed out while reloading hypridle.");
                page.idleNoteKind = "warn";
                hypridleProbe.running = true;
            }
        }
    }

    // ── last sleep (nyxus-resume-check) ──────────────────────────────────
    property var lastSleep: null
    property bool lastSleepUnreadable: false
    readonly property string resumeFile: (Quickshell.env("XDG_STATE_HOME")
                                          || (Quickshell.env("HOME") + "/.local/state")) + "/nyxus/resume-last.json"
    FileView {
        id: resumeView
        path: page.resumeFile
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: resumeView.reload()
        onLoaded: page.readLastSleep(resumeView.text())
        onLoadFailed: { page.lastSleep = null; page.lastSleepUnreadable = false; }
    }
    // T-0242: the sleep check has APPENDED every wake to resume.jsonl all along; the page
    // only ever showed the last one. The series: battery lost an hour on a battery machine,
    // hours asleep elsewhere, oldest first, the last 24 sleeps.
    property var sleepSeries: []
    property string sleepSeriesKind: ""
    property int sleepCount: 0
    property bool sleepsUnreadable: false
    property int sleepsBad: 0            // T-0242 fault 14: damaged lines skipped, counted, and said
    readonly property string sleepsBadNote: page.sleepsBad === 0 ? ""
        : page.sleepsBad === 1 ? qsTr("one line of the log could not be read")
        : qsTr("%1 lines of the log could not be read").arg(page.sleepsBad)
    readonly property string sleepsFile: (Quickshell.env("XDG_STATE_HOME")
                                          || (Quickshell.env("HOME") + "/.local/state")) + "/nyxus/resume.jsonl"
    FileView {
        id: sleepsLog
        path: page.sleepsFile
        blockLoading: false
        watchChanges: true
        printErrors: false
        onFileChanged: sleepsLog.reload()
        onLoaded: page.readSleeps(sleepsLog.text())
        onLoadFailed: { page.sleepSeries = []; page.sleepCount = 0; page.sleepsUnreadable = false; page.sleepsBad = 0; }
    }
    function readSleeps(text) {
        // T-0242 fault 14: the log is one record per line, so one damaged line spoils one line —
        // it is skipped and counted (sleepsBad), the readable rest is used, and only a log with
        // nothing readable at all is "unreadable". Before, one bad line threw the whole parse out
        // yet left the partial series standing beside "the sleep log could not be read".
        var drops = [], hours = [], n = 0, bad = 0;
        var lines = String(text || "").split("\n");
        for (var i = 0; i < lines.length; i++) {
            var t = lines[i].trim();
            if (t === "") continue;
            try {
                var r = JSON.parse(t);
                if (!r || r.v !== 1) continue;
                n++;
                if (r.battery && r.battery.per_hour !== undefined && r.battery.per_hour !== null) drops.push(r.battery.per_hour);
                if (r.asleep_s !== undefined && r.asleep_s !== null) hours.push(r.asleep_s / 3600);
            } catch (e) {
                bad++;
            }
        }
        page.sleepsBad = bad;
        page.sleepsUnreadable = bad > 0 && n === 0;
        page.sleepCount = n;
        var use = drops.length >= 2 ? drops : hours;
        page.sleepSeriesKind = drops.length >= 2 ? "drop" : "hours";
        page.sleepSeries = use.slice(Math.max(0, use.length - 24));
    }
    function readLastSleep(text) {
        try {
            var j = JSON.parse(String(text || "").trim() || "null");
            page.lastSleep = (j && j.v === 1 && Array.isArray(j.problems)) ? j : null;
            page.lastSleepUnreadable = page.lastSleep === null;
        } catch (e) {
            page.lastSleep = null;
            page.lastSleepUnreadable = true;
        }
    }
    function sleepSpan(s) {
        if (s === null || s === undefined) return "";
        var m = Math.round(s / 60);
        if (s < 60) return qsTr("%n s", "", Math.round(s));
        if (m < 60) return qsTr("%n min", "", m);
        return qsTr("%1 h %2 min").arg(Math.floor(m / 60)).arg(m % 60);
    }
    readonly property string lastSleepSub: {
        var r = page.lastSleep;
        if (!r) return page.lastSleepUnreadable
                       ? qsTr("The last sleep record could not be read · the next wake writes a new one")
                       : qsTr("Nothing recorded yet · after each wake the sleep check writes down what came back");
        var parts = [];
        // The verdict first: the row is one line and cuts its end off, and figures can be cut, the answer cannot.
        var noted = !!r.notes && r.notes.length > 0;
        if (r.ok && !noted) parts.push(qsTr("Everything came back"));
        var when = r.woke_epoch ? new Date(r.woke_epoch * 1000).toLocaleString(Qt.locale(), Locale.ShortFormat) : "";
        if (r.kind === "lost") parts.push(qsTr("Restarted instead of waking"));
        else if (r.kind === "aborted") parts.push(qsTr("Did not go to sleep"));
        else parts.push(when !== "" && r.asleep_s !== null ? qsTr("Woke %1 after %2").arg(when).arg(page.sleepSpan(r.asleep_s))
                                                           : qsTr("Woke %1").arg(when));
        var b = r.battery;
        if (b && b.drop_pct !== undefined && b.drop_pct !== null)
            parts.push(b.per_hour !== undefined ? qsTr("battery −%1 % (%2 % an hour)").arg(b.drop_pct.toFixed(1)).arg(b.per_hour.toFixed(1))
                                                : qsTr("battery −%1 %").arg(b.drop_pct.toFixed(1)));
        if (r.deep_sleep && r.deep_sleep.share !== null && r.deep_sleep.share !== undefined)
            parts.push(qsTr("deep sleep %1 %").arg(Math.round(r.deep_sleep.share * 100)));
        if (noted) parts.push(String(r.notes[0]));
        return parts.join(" · ");
    }

    // ── sleep / hibernate ────────────────────────────────────────────────
    readonly property bool sleepAllowed: page.canSuspend === "yes"
                                         || page.canSuspend === "challenge"
    property bool hibChecked: false
    property bool hibAvailable: false
    property string hibReason: ""
    property string sleepNote: ""

    Process {
        id: hibProbe
        running: false
        command: ["env", page.execPath, "sh", "-c",
            'if command -v nyxus-hibernate >/dev/null 2>&1; then '
          + '  nyxus-hibernate --check --json 2>/dev/null; '
          + 'else echo "{\\"missing\\": true}"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                page.hibChecked = true;
                try {
                    var j = JSON.parse(String(this.text).trim() || "{}");
                    if (j.missing) {
                        page.hibAvailable = false;
                        page.hibReason = qsTr("The hibernate tool is not installed");
                        return;
                    }
                    page.hibAvailable = j.available === true;
                    page.hibReason = String(j.install_reason || j.reason || "");
                } catch (e) {
                    page.hibAvailable = false;
                    page.hibReason = qsTr("The hibernate check returned something unreadable");
                }
            }
        }
    }

    Process {
        id: sleeper
        running: false
        command: Sys.sleepCmd
        onExited: function (code) {
            page.sleepNote = code === 0 ? "" : qsTr("Sleep was refused (exit %1).").arg(code);
        }
    }

    // Restart / Shut down go through Bus.requestSessionEnd (SessionEnd.qml shows any refusal itself).

    Process {
        id: hibernator
        running: false
        command: ["env", page.execPath, "nyxus-hibernate", "now"]
        stderr: StdioCollector {
            onStreamFinished: {
                var e = String(this.text).trim();
                if (e !== "")
                    page.sleepNote = e.replace(/^nyxus-hibernate:\s*/, "");
            }
        }
        onExited: function (code) {
            if (code !== 0 && page.sleepNote === "")
                page.sleepNote = qsTr("Hibernate was refused (exit %1).").arg(code);
        }
    }

    // ── battery health ───────────────────────────────────────────────────
    property bool batRead: false
    property bool batPresent: false
    property real batDesign: 0
    property real batFull: 0
    property string batUnit: ""
    property int batCycles: -1
    property string batModel: ""

    Process {
        id: batteryProbe
        running: false
        // First power_supply of type Battery that is a system battery
        // (scope != Device, so a mouse or headset battery does not count).
        command: ["sh", "-c",
            'for d in /sys/class/power_supply/*; do\n'
          + '  [ "$(cat "$d/type" 2>/dev/null)" = Battery ] || continue\n'
          + '  [ "$(cat "$d/scope" 2>/dev/null)" = Device ] && continue\n'
          + '  for k in energy_full_design energy_full charge_full_design charge_full cycle_count model_name present; do\n'
          + '    [ -r "$d/$k" ] && printf "%s=%s\\n" "$k" "$(cat "$d/$k" 2>/dev/null)"\n'
          + '  done\n'
          + '  break\n'
          + 'done\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var kv = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var p = lines[i].indexOf("=");
                    if (p > 0)
                        kv[lines[i].slice(0, p)] = lines[i].slice(p + 1).trim();
                }
                page.batRead = true;
                page.batPresent = Object.keys(kv).length > 0 && kv.present !== "0";
                var d = parseFloat(kv.energy_full_design), f = parseFloat(kv.energy_full);
                if (d > 0 && f > 0) {
                    page.batUnit = "Wh";
                } else {
                    d = parseFloat(kv.charge_full_design);
                    f = parseFloat(kv.charge_full);
                    page.batUnit = (d > 0 && f > 0) ? "Ah" : "";
                }
                page.batDesign = d > 0 ? d / 1e6 : 0;
                page.batFull = f > 0 ? f / 1e6 : 0;
                var c = parseInt(kv.cycle_count, 10);
                page.batCycles = isNaN(c) ? -1 : c;
                page.batModel = kv.model_name || "";
            }
        }
    }

    readonly property int batHealth: page.batDesign > 0 && page.batFull > 0
        ? Math.round(100 * page.batFull / page.batDesign) : -1

    function _profLabel(v) {
        for (let i = 0; i < page.allProfiles.length; ++i)
            if (page.allProfiles[i].value === v)
                return page.allProfiles[i].label;
        return v === "" ? "—" : v;
    }
    readonly property real instDraw: (Sys.hasBattery && Sys.battery && isFinite(Number(Sys.battery.changeRate)))
        ? Math.abs(Number(Sys.battery.changeRate)) : -1

    // T-0242 fault 13: whether there IS a battery is itself a reading. The display device object
    // exists even when the UPower daemon is unreachable (proved in the cage: a dead bus still
    // gave a non-null Sys.battery) — `ready` is the device's own word that its properties were
    // really loaded, and only then may "no battery" be said of a machine.
    readonly property bool powerRead: Sys.battery !== null && Sys.battery.ready === true
    // the battery's state in words, as the bar says it
    readonly property string batteryState: !Sys.hasBattery ? (page.powerRead ? qsTr("No battery") : qsTr("Not known"))
        : (Sys.batteryChargingNow ? qsTr("Charging") : Sys.batteryFull ? qsTr("Full")
           : Sys.batteryCharging ? qsTr("Plugged in") : qsTr("On battery"))
    readonly property int batteryLevel: !Sys.hasBattery ? -1 : (!Sys.batteryCharging && Sys.batteryPercent <= 15 ? 2
        : (!Sys.batteryCharging && Sys.batteryPercent <= 30 ? 1 : 0))
    function _profSub(v) {
        for (let i = 0; i < page.allProfiles.length; ++i)
            if (page.allProfiles[i].value === v)
                return page.allProfiles[i].sub;
        return "";
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property real left_: Sys.hasBattery && Sys.battery ? (Sys.batteryChargingNow ? Number(Sys.battery.timeToFull || 0) : Number(Sys.battery.timeToEmpty || 0)) : 0
            function span(x) { var m = Math.round(x / 60), h = Math.floor(m / 60); return h > 0 ? qsTr("%1 h %2 min").arg(h).arg(m % 60) : qsTr("%1 min").arg(m); }
            art: Sys.hasBattery ? "battery" : "tower"; artState: ({ v: Sys.hasBattery ? Sys.batteryPercent / 100 : 0, on: Sys.hasBattery && Sys.batteryCharging })
            title: !Sys.hasBattery ? (page.powerRead ? qsTr("On mains power") : qsTr("The power service could not be read")) : left_ > 0 ? (Sys.batteryChargingNow ? qsTr("Full in %1").arg(span(left_)) : qsTr("%1 left").arg(span(left_))) : qsTr("%1% charged").arg(Sys.batteryPercent)
            status: page.batteryState; statusTone: page.batteryLevel === 2 ? "hot" : Sys.hasBattery ? "ok" : "dim"
            sub: page.profile !== "" ? qsTr("%1 · %2").arg(page._profLabel(page.profile)).arg(page._profSub(page.profile)) : page.profileFailed ? qsTr("The power profiles service did not answer") : qsTr("Reading the power profile")
            reads: (Sys.hasBattery ? [ { label: qsTr("Charge"), value: String(Sys.batteryPercent), unit: "%", frac: Sys.batteryPercent / 100, hot: page.batteryLevel === 2, hotText: qsTr("LOW"), note: Sys.batteryCharging ? qsTr("plugged in") : qsTr("on battery") },
                { label: qsTr("Draw"), value: page.instDraw >= 0 ? page.instDraw.toFixed(1) : "", unit: "W", note: page.instDraw >= 0 ? qsTr("right now") : qsTr("not reported") },
                { label: qsTr("Health"), value: page.batHealth >= 0 ? String(Math.min(100, page.batHealth)) : "", unit: "%", frac: page.batHealth >= 0 ? Math.min(1, page.batHealth / 100) : -1, note: page.batHealth >= 0 ? (page.batCycles > 0 ? qsTr("after %1 cycles").arg(page.batCycles) : qsTr("of what it held new")) : qsTr("not reported") } ] : []).concat([
                { label: qsTr("Processor"), value: Sys.cpuTempC > 0 ? String(Sys.cpuTempC) : "", unit: "°C", spark: Sys.histTemp, note: Sys.cpuTempC > 0 ? qsTr("these last few minutes") : qsTr("not reported") } ]).concat(Sys.hasBattery ? [] : [
                // T-0242 fault 13: before the first sample cpuPercent is 0, and 0 is not a measured figure
                { label: qsTr("Load"), value: Sys.histCpu.length > 0 ? String(Sys.cpuPercent) : "", unit: "%", spark: Sys.histCpu, sparkMax: 100, note: Sys.histCpu.length > 0 ? qsTr("these last few minutes") : qsTr("not read yet") },
                { label: qsTr("Sleep"), value: page.canSuspend === "" ? "" : page.sleepAllowed ? qsTr("Ready") : qsTr("Off"), note: page.sleepsUnreadable ? qsTr("the sleep log could not be read") : page.lastSleep ? page.lastSleepSub : qsTr("no sleep recorded yet") } ]).concat([
                { label: qsTr("Sleeps"), value: page.sleepSeries.length ? (page.sleepSeriesKind === "drop" ? page.sleepSeries[page.sleepSeries.length - 1].toFixed(1) : page.sleepSeries[page.sleepSeries.length - 1].toFixed(1)) : "",
                  unit: page.sleepSeries.length ? (page.sleepSeriesKind === "drop" ? qsTr("%/h") : qsTr("h")) : "",
                  spark: page.sleepSeries,
                  // T-0242: real singular and plural sentences ("%n sleep(s)" printed its parenthesis),
                  // and a skipped damaged line is said beside the figures it was left out of (fault 14)
                  note: page.sleepsUnreadable ? qsTr("the sleep log could not be read")
                        : page.sleepSeries.length ? ((page.sleepSeriesKind === "drop"
                                ? (page.sleepSeries.length === 1 ? qsTr("battery lost an hour, the last sleep") : qsTr("battery lost an hour, each of the last %1 sleeps").arg(page.sleepSeries.length))
                                : (page.sleepSeries.length === 1 ? qsTr("hours asleep, the last sleep") : qsTr("hours asleep, each of the last %1 sleeps").arg(page.sleepSeries.length)))
                            + (page.sleepsBadNote !== "" ? " · " + page.sleepsBadNote : ""))
                        : page.sleepsBadNote !== "" ? page.sleepsBadNote
                        : qsTr("every wake writes a line; none yet") } ])
            SetButton { text: qsTr("Keep awake"); icon: "eye"; onClicked: Bus.openSettings("idle") }
            SetButton { text: qsTr("This computer's hardware"); icon: "chip"; onClicked: Bus.openSettings("hardware") }
        }
    }
    // ══ power-day-1212 · THE BATTERY'S DAY: the charge over the last hours, from the power service's own history ══
    // UPower keeps it (GetHistory on the battery's device); nothing is recorded by the shell and nothing is guessed:
    // a stretch with no reading is an empty stretch. Read when the page shows, on a range change, and every 2 minutes
    // while the page is in view.
    property var dayPoints: []
    property int daySpan: 86400
    property real dayNow: 0
    property string dayDevice: ""
    property bool dayFailed: false
    function dayRead() {
        if (!Sys.hasBattery || !Theme.mxBleed) return;
        if (page.dayDevice === "") { if (!dayFind.running) dayFind.running = true; }
        else if (!dayProbe.running) dayProbe.running = true;
    }
    function daySpanText(sec) {
        var m = Math.round(sec / 60), h = Math.floor(m / 60);
        return h >= 48 ? qsTr("%1 days").arg(Math.round(h / 24)) : h > 0 ? qsTr("%1 h %2 min").arg(h).arg(m % 60) : qsTr("%1 min").arg(m);
    }
    function dayAgo(t) {
        var d = page.dayNow - t;
        return d < 90 ? qsTr("just now") : d < 86400 ? Qt.formatDateTime(new Date(t * 1000), Prefs.timeFmt)
             : Qt.formatDateTime(new Date(t * 1000), "ddd ") + Qt.formatDateTime(new Date(t * 1000), Prefs.timeFmt);
    }
    Process {
        id: dayFind
        running: false
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.UPower", "/org/freedesktop/UPower",
                  "org.freedesktop.UPower", "EnumerateDevices"]
        stdout: StdioCollector {
            onStreamFinished: {
                var best = "";
                try {
                    var l = JSON.parse(String(this.text)).data[0];
                    for (var i = 0; i < l.length; i++) {
                        var p = String(l[i]);
                        if (/\/battery_BAT\d+$/.test(p)) { best = p; break; }
                        if (best === "" && /\/battery_/.test(p)) best = p;
                    }
                } catch (e) { best = ""; }
                page.dayDevice = best;
                page.dayFailed = best === "";
                if (best !== "") dayProbe.running = true;
            }
        }
        onExited: function (code) { if (code !== 0) page.dayFailed = true; }
    }
    Process {
        id: dayProbe
        running: false
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.UPower", page.dayDevice,
                  "org.freedesktop.UPower.Device", "GetHistory", "suu", "charge", String(page.daySpan), "180"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                try {
                    var l = JSON.parse(String(this.text)).data[0];
                    for (var i = 0; i < l.length; i++)
                        out.push({ t: Number(l[i][0]), v: Number(l[i][1]), s: Number(l[i][2]) });
                    out.sort(function (a, b) { return a.t - b.t; });
                    page.dayFailed = false;
                } catch (e) { out = []; page.dayFailed = true; }
                page.dayNow = Date.now() / 1000;
                page.dayPoints = out;
            }
        }
        onExited: function (code) { if (code !== 0) page.dayFailed = true; }
    }
    Timer { interval: 120000; repeat: true; triggeredOnStart: true; running: page.visible && Sys.hasBattery && Theme.mxBleed; onTriggered: page.dayRead() }

    SetCard {
        visible: Theme.mxBleed && Sys.hasBattery
        heading: qsTr("The battery's day")
        summary: page.dayFailed ? qsTr("No history") : ""
        tone: page.tone
        note: qsTr("Read from the power service's own record. A gap is time the computer was off or asleep.")

        Item {
            Layout.fillWidth: true
            implicitHeight: dayCol.implicitHeight + 2 * Theme.s5
            ColumnLayout {
                id: dayCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s5 }
                spacing: Theme.s5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s8
                    // T-0242: the four facts wrap (a Flow) instead of pushing the range choice and
                    // the curve out of the card on a narrow window (it overflowed at 960, and the
                    // fit can let the window below the usual minimum on a small screen)
                    Flow {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s8
                        Repeater {
                            model: [
                                { k: qsTr("On battery"), v: day.has ? page.daySpanText(day.facts.onBatt) : "", n: qsTr("in this stretch") },
                                { k: qsTr("Lowest"), v: day.has && day.facts.low >= 0 ? qsTr("%1%").arg(Math.round(day.facts.low)) : "", n: day.has && day.facts.low >= 0 ? page.dayAgo(day.facts.lowT) : "" },
                                { k: qsTr("Last full"), v: day.has ? (day.facts.lastFull > 0 ? page.dayAgo(day.facts.lastFull) : qsTr("Not here")) : "", n: day.has && day.facts.lastFull <= 0 ? qsTr("not in this stretch") : "" },
                                { k: qsTr("Plugged in"), v: day.has ? (day.facts.plugs === 1 ? qsTr("Once") : qsTr("%1 times").arg(day.facts.plugs)) : "", n: qsTr("in this stretch") }
                            ]
                            delegate: Column {
                                id: fact
                                required property var modelData
                                spacing: Theme.s1
                                MbT { px: 10; tone: 3; caps: true; track: 0.12; text: fact.modelData.k }
                                MbT { px: 15; tone: fact.modelData.v === "" ? 3 : 0; text: fact.modelData.v === "" ? "—" : fact.modelData.v }
                                MbT { px: 10; tone: 3; text: fact.modelData.n; visible: text !== "" }
                            }
                        }
                    }
                    SetChoice {
                        id: dayRange
                        Layout.alignment: Qt.AlignTop
                        tone: page.tone
                        value: String(page.daySpan)
                        options: [ { value: "21600", label: qsTr("6 h") }, { value: "86400", label: qsTr("24 h") },
                                   { value: "259200", label: qsTr("3 days") }, { value: "604800", label: qsTr("Week") } ]
                        onChosen: function (v) {
                            dayRange.value = Qt.binding(function () { return String(page.daySpan); });
                            if (Number(v) === page.daySpan) return;
                            page.daySpan = Number(v);
                            page.dayRead();
                        }
                    }
                }
                SetBatteryDay {
                    id: day
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    points: page.dayPoints
                    span: page.daySpan
                    now: page.dayNow
                    limit: HardwareCaps.hasChargeLimit && !HardwareCaps.chargeLimitIsZero ? HardwareCaps.chargeLimit : 0
                    timeFmt: Prefs.timeFmt
                }
            }
        }
    }
    SetCard {
        visible: !Theme.mxBleed || Sys.hasBattery
        heading: qsTr("Battery")
        summary: Sys.hasBattery ? page.batteryState : ""
        summaryTone: page.batteryLevel === 2 ? "hot" : page.batteryLevel === 1 ? "warn" : "ok"
        tone: page.tone
        note: qsTr("The same battery reading as the bar.")

        SetRow {
            visible: Sys.hasBattery === true && !Theme.mxBleed
            icon: "battery"
            title: qsTr("Battery")
            sub: (Sys.batteryCharging ? qsTr("Plugged in") : qsTr("On battery"))
                 + (page.instDraw >= 0 ? " · " + qsTr("drawing %1 W").arg(page.instDraw.toFixed(1)) : "")
            valueText: Sys.batteryPercent + "%"
            meter: Math.max(0, Math.min(1, Sys.batteryPercent / 100))
        }

        SetRow {
            visible: !Sys.hasBattery
            icon: "plug"
            // T-0242 fault 13: with UPower unread, "no battery" is a guess, not a fact
            title: page.powerRead ? qsTr("Mains power") : qsTr("Power")
            sub: page.powerRead ? qsTr("This computer has no battery")
                                : qsTr("The power service could not be read, so whether there is a battery is not known")
        }

        SetRow {
            visible: Sys.hasBattery === true && page.batRead && page.batPresent
            icon: "heart"
            title: qsTr("Battery health")
            sub: page.batHealth >= 0
                 ? qsTr("Holds %1 %3 of %2 %3 when new").arg(page.batFull.toFixed(1))
                       .arg(page.batDesign.toFixed(1)).arg(page.batUnit)
                 : qsTr("This battery does not report its capacity")
            valueText: page.batHealth >= 0 ? (page.batHealth + "%") : ""
        }

        SetRow {
            visible: Sys.hasBattery === true && page.batRead && page.batPresent
            icon: "refresh"
            title: qsTr("Charge cycles")
            sub: page.batCycles > 0
                 ? qsTr("Full charge and drain cycles so far")
                 : qsTr("This battery does not report a cycle count")
            valueText: page.batCycles > 0 ? String(page.batCycles) : ""
        }

        // Battery longevity: stopping the charge short of full. The control
        // itself is on This machine's hardware (the helper there does the
        // privileged write); this row shows the answer and opens it.
        SetRow {
            visible: Sys.hasBattery === true
            icon: "plug"
            title: qsTr("Charge limit")
            sub: !HardwareCaps.probed
                 ? (HardwareCaps.lastError !== "" ? qsTr("Could not check this battery: %1").arg(HardwareCaps.lastError)
                                                : qsTr("Checking what this battery supports…"))
                 : (HardwareCaps.hasChargeLimit
                    ? (HardwareCaps.chargeLimitIsZero || HardwareCaps.chargeLimit >= 100
                       ? qsTr("Charges to full · open to stop earlier and keep the battery healthier")
                       : qsTr("Stops charging at %1% · open to change it").arg(HardwareCaps.chargeLimit))
                    : qsTr("This battery has no charge limit, so it always charges to full"))
            navigates: HardwareCaps.hasChargeLimit
            onActivated: if (HardwareCaps.hasChargeLimit) Bus.openSettings("hardware")
        }

        SetRow {
            visible: Sys.hasBattery === true && page.batRead && !page.batPresent
            icon: "heart"
            title: qsTr("Battery health")
            sub: qsTr("The battery did not report itself · nothing to measure")
        }
    }

    SetCard {
        heading: qsTr("Power profile")
        tone: page.tone

        LiveMark {
            id: profileMark
            visible: false
            actual: page.profile
        }

        SetRow {
            icon: "gauge"
            title: qsTr("Power profile")
            sub: page.lastNote !== "" ? qsTr("%1 · still %2").arg(page.lastNote).arg(page._profLabel(page.profile))
                 : page.profile !== "" ? page._profSub(page.profile)
                 : page.profileFailed ? qsTr("The power profiles service did not answer")
                 : qsTr("Reading…")
            chip: page.profile === "" && page.profileFailed ? qsTr("Not available") : ""
            chipTone: "dim"

            SetChoice {
                id: profileChoice
                visible: page.profile !== ""
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                tone: page.tone
                value: page.profile
                options: page.listProbed && page.profiles.length > 0 ? page.profiles : page.allProfiles
                onChosen: function (v) {
                    profileChoice.value = Qt.binding(function () { return page.profile; });
                    if (v === page.profile)
                        return;
                    profileMark.request(v);
                    setter.want = v;
                    setter.running = true;
                }
            }
        }

        SetRow {
            visible: page.showAutoProfile
            available: page.showAutoProfile
            icon: "bolt"
            title: qsTr("Switch power mode automatically")
            sub: qsTr("Changes the power mode when you plug in or unplug the charger")

            SetSwitch {
                id: autoProfileSwitch
                key: "power_auto_profile"
                defaultValue: true
                tone: page.tone
                onToggled: function (v) {
                    if (v)
                        Sys.applyAutoPowerProfile(true);
                }
            }
        }

        SetRow {
            visible: page.showAutoProfile && Sys.autoPowerProfile
            available: page.showAutoProfile && Sys.autoPowerProfile
            icon: "plug"
            title: qsTr("When plugged in")
            sub: qsTr("Power mode used while connected to a charger")

            SetChoice {
                id: acProfileChoice
                key: "power_profile_ac"
                defaultValue: "balanced"
                tone: page.tone
                options: page.profiles
                Binding {
                    target: acProfileChoice
                    property: "value"
                    value: page.acProfile
                }
                onChosen: {
                    if (Sys.autoPowerProfile && Sys.batteryCharging)
                        Sys.applyAutoPowerProfile(true);
                }
            }
        }

        SetRow {
            visible: page.showAutoProfile && Sys.autoPowerProfile
            available: page.showAutoProfile && Sys.autoPowerProfile
            icon: "battery"
            title: qsTr("On battery")
            sub: qsTr("Power mode used while running on battery")

            SetChoice {
                id: batProfileChoice
                key: "power_profile_battery"
                defaultValue: "power-saver"
                tone: page.tone
                options: page.profiles
                Binding {
                    target: batProfileChoice
                    property: "value"
                    value: page.batProfile
                }
                onChosen: {
                    if (Sys.autoPowerProfile && !Sys.batteryCharging)
                        Sys.applyAutoPowerProfile(true);
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Lid and power button")
        // T-0242 fault 13: with logind unreachable AND no file, the values are logind's compiled
        // defaults — "From the saved file" may only stand on a file that was really read
        summary: page.logindNoteKind === "ok" ? qsTr("Applied")
               : page.logindNoteKind === "wait" ? qsTr("Waiting for your password")
               : (page.logindFromFile && page.logindRead ? (page.logindFileHad ? qsTr("From the saved file") : qsTr("Assumed defaults · logind could not be asked")) : "")
        summaryTone: page.logindNoteKind === "ok" ? "ok" : "dim"
        tone: page.tone
        bare: true
        note: qsTr("A change asks for your password once and applies straight away. The lock screen still comes up before any sleep.")

        // the lid policy cannot be read or written here: say so, once
        SetRow {
            visible: !page.logindRead || !page.hasPkexec
            disc: "computer-laptop"
            title: qsTr("Lid and power button")
            sub: page.lidWhyNot
            chip: qsTr("Not available")
            chipTone: "dim"
        }

        SetRow {
            visible: page.logindRead && page.hasPkexec
            disc: "computer-laptop"
            title: qsTr("Lid closed on battery")
            sub: qsTr("What happens when you shut the lid unplugged")

            SetChoice {
                tone: page.tone
                enabled: !lidWriter.running
                value: page.lidBattery
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidBattery)
                onChosen: function (v) { page.setLogind("HandleLidSwitch", String(v)); }
            }
        }

        SetRow {
            visible: page.logindRead && page.hasPkexec
            icon: "plug"
            title: qsTr("Lid closed while plugged in")
            sub: qsTr("What happens when you shut the lid on the charger")

            SetChoice {
                tone: page.tone
                enabled: !lidWriter.running
                value: page.lidAc
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidAc)
                onChosen: function (v) { page.setLogind("HandleLidSwitchExternalPower", String(v)); }
            }
        }

        SetRow {
            visible: page.logindRead && page.hasPkexec
            icon: "display"
            title: qsTr("Lid closed while docked")
            sub: qsTr("With an external screen connected")

            SetChoice {
                tone: page.tone
                enabled: !lidWriter.running
                value: page.lidDocked
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidDocked)
                onChosen: function (v) { page.setLogind("HandleLidSwitchDocked", String(v)); }
            }
        }

        SetRow {
            visible: page.logindRead && page.hasPkexec
            icon: "power"
            title: qsTr("Power button")
            sub: qsTr("What a short press of the power button does")

            SetChoice {
                tone: page.tone
                enabled: !lidWriter.running
                value: page.powerKey
                options: page.actionOptions(["suspend", "poweroff", "lock", "ignore"], page.powerKey)
                onChosen: function (v) { page.setLogind("HandlePowerKey", String(v)); }
            }
        }

        SetBanner {
            visible: page.logindNoteKind === "warn" && page.logindNote !== ""
            text: page.logindNote
        }
    }

    SetCard {
        heading: qsTr("While away")
        summary: hypridleWriter.running ? qsTr("Applying…")
               : page.idleNoteKind === "ok" ? qsTr("Applied")
               : (page.hasHypridle && page.hypridleRead && !page.hypridleRunning
                  && (page.idleDimSecs > 0 || page.idleDpmsSecs > 0 || page.idleSuspendSecs > 0
                      || (Sys.hasBattery && (page.batteryDpmsSecs > 0 || page.batterySleepSecs > 0)))
                  ? qsTr("Paused") : "")
        summaryTone: page.idleNoteKind === "ok" ? "ok"
                   : (page.idleNoteKind === "warn" ? "warn" : "dim")
        tone: page.tone
        note: qsTr("Dimming, screen off and automatic sleep pause while a video or Keep awake holds an inhibit. The lock timer is on Keep awake, the screensaver on Wallpaper.")

        SetRow {
            visible: !page.hasHypridle || !page.hypridleRead
            icon: "eye"
            title: qsTr("While away")
            sub: page.idleWhyNot
            chip: qsTr("Not available")
            chipTone: "dim"
        }

        SetRow {
            visible: page.hasHypridle && page.hypridleRead
            icon: "clock"
            title: qsTr("Dim screen")
            sub: page.dimSub
            available: (page.hasBacklight || page.idleDimSecs > 0) && !page.idleUnmanagedDim
            unavailableReason: page.idleUnmanagedDim
                               ? qsTr("Set manually in hypridle.conf outside the Settings block")
                               : (!page.hasBrightnessctl
                                  ? qsTr("brightnessctl is not installed")
                                  : qsTr("No built-in screen backlight was found"))

            SetChoice {
                id: dimChoice
                tone: page.tone
                enabled: !hypridleWriter.running && (page.hasBacklight || page.idleDimSecs > 0) && !page.idleUnmanagedDim
                value: String(page.idleDimSecs)
                options: page.idleOptions(page.hasBacklight ? [0, 120, 180, 300, 600, 900] : [0], page.idleDimSecs)
                onChosen: function (v) {
                    dimChoice.value = Qt.binding(function () { return String(page.idleDimSecs); });
                    page.setIdle("dim", parseInt(String(v), 10));
                }
            }
        }

        SetRow {
            visible: page.hasHypridle && page.hypridleRead
            icon: "display"
            title: qsTr("Turn screen off")
            sub: page.dpmsSub
            available: !page.idleUnmanagedDpms
            unavailableReason: qsTr("Set manually in hypridle.conf outside the Settings block")

            SetChoice {
                id: dpmsChoice
                tone: page.tone
                enabled: !hypridleWriter.running && !page.idleUnmanagedDpms
                value: String(page.idleDpmsSecs)
                options: page.idleOptions([0, 300, 600, 900, 1200, 1800, 3600], page.idleDpmsSecs)
                onChosen: function (v) {
                    dpmsChoice.value = Qt.binding(function () { return String(page.idleDpmsSecs); });
                    page.setIdle("dpms", parseInt(String(v), 10));
                }
            }
        }

        SetRow {
            visible: Sys.hasBattery && page.hasHypridle && page.hypridleRead
            icon: "battery"
            title: qsTr("Screen off (on battery)")
            sub: page.batteryDpmsSub

            SetChoice {
                id: batteryDpmsChoice
                tone: page.tone
                enabled: !hypridleWriter.running
                value: String(page.batteryDpmsSecs)
                options: page.idleOptions([0, 120, 300, 600, 900, 1200, 1800, 3600], page.batteryDpmsSecs)
                onChosen: function (v) {
                    batteryDpmsChoice.value = Qt.binding(function () { return String(page.batteryDpmsSecs); });
                    page.setIdle("battery-dpms", parseInt(String(v), 10));
                }
            }
        }

        SetRow {
            visible: page.hasHypridle && page.hypridleRead
            icon: "sleep"
            title: qsTr("Sleep when idle")
            sub: page.suspendSub
            available: (page.sleepAllowed || page.idleSuspendSecs > 0) && !page.idleUnmanagedSuspend
            unavailableReason: page.idleUnmanagedSuspend
                               ? qsTr("Set manually in hypridle.conf outside the Settings block")
                               : (page.canSuspend === ""
                                  ? qsTr("Could not check whether sleep is allowed")
                                  : qsTr("The system does not allow sleep here (it said “%1”)").arg(page.canSuspend))

            SetChoice {
                id: suspendChoice
                tone: page.tone
                enabled: !hypridleWriter.running && (page.sleepAllowed || page.idleSuspendSecs > 0) && !page.idleUnmanagedSuspend
                value: String(page.idleSuspendSecs)
                options: page.idleOptions(page.sleepAllowed ? [0, 900, 1200, 1800, 2700, 3600, 7200] : [0], page.idleSuspendSecs)
                onChosen: function (v) {
                    suspendChoice.value = Qt.binding(function () { return String(page.idleSuspendSecs); });
                    page.setIdle("suspend", parseInt(String(v), 10));
                }
            }
        }

        SetRow {
            visible: Sys.hasBattery && page.hasHypridle && page.hypridleRead
            icon: "battery"
            title: qsTr("Sleep when idle (on battery)")
            sub: page.batterySleepSub
            available: page.sleepAllowed || page.batterySleepSecs > 0
            unavailableReason: page.canSuspend === ""
                               ? qsTr("Could not check whether sleep is allowed")
                               : qsTr("The system does not allow sleep here (it said “%1”)").arg(page.canSuspend)

            SetChoice {
                id: batterySleepChoice
                tone: page.tone
                enabled: !hypridleWriter.running && (page.sleepAllowed || page.batterySleepSecs > 0)
                value: String(page.batterySleepSecs)
                options: page.idleOptions(page.sleepAllowed ? [0, 120, 300, 600, 900, 1200, 1800, 3600] : [0], page.batterySleepSecs)
                onChosen: function (v) {
                    batterySleepChoice.value = Qt.binding(function () { return String(page.batterySleepSecs); });
                    page.setIdle("battery-suspend", parseInt(String(v), 10));
                }
            }
        }

        SetRow {
            icon: "eye"
            title: qsTr("Keep awake")
            sub: qsTr("When the screen locks by itself")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }

        SetBanner {
            visible: page.idleNoteKind === "warn" && page.idleNote !== ""
            text: page.idleNote
        }
    }

    SetCard {
        heading: qsTr("Sleep and shut down")
        tone: page.tone
        bare: true
        note: qsTr("Sleep locks the screen first and checks what came back after every wake.")

        SetRow {
            icon: "history"
            title: qsTr("Last sleep")
            sub: page.lastSleepSub
            chip: !page.lastSleep ? "" : (!page.lastSleep.ok ? qsTr("Problems")
                  : (page.lastSleep.lock && page.lastSleep.lock.locked === null ? qsTr("Checked partly") : qsTr("OK")))
            chipTone: !page.lastSleep ? "dim"
                      : page.lastSleep.ok ? (page.lastSleep.lock && page.lastSleep.lock.locked === null ? "warn" : "ok")
                      : (page.lastSleep.kind === "lost" || page.lastSleep.kind === "failed" ? "hot" : "warn")
        }

        Repeater {
            model: page.lastSleep && !page.lastSleep.ok ? page.lastSleep.problems.slice(0, 5) : []
            delegate: SetRow {
                id: pr
                required property var modelData
                icon: "x-circle"
                title: String(pr.modelData)
            }
        }

        SetRow {
            // Always there: Settings search lists this row, and a search result must not lead to nothing.
            readonly property var recent: page.lastSleep && page.lastSleep.recent && page.lastSleep.recent.count > 1 ? page.lastSleep.recent : null
            icon: "check-circle"
            title: qsTr("Recent sleeps")
            sub: recent ? qsTr("%1 of the last %2 came back without a problem").arg(recent.ok).arg(recent.count)
                        : qsTr("Counts how many sleeps came back without a problem, from the second one on")
            chip: recent ? recent.ok + "/" + recent.count : ""
            chipTone: !recent ? "dim" : recent.ok === recent.count ? "ok" : "warn"
        }

        SetRow {
            icon: "sleep"
            title: qsTr("Sleep now")
            sub: qsTr("Locks the screen, then sleeps · any key or the lid wakes it")
            available: page.sleepAllowed
            unavailableReason: page.canSuspend === ""
                               ? qsTr("Could not check whether sleep is allowed")
                               : qsTr("The system does not allow sleep here (it said “%1”)").arg(page.canSuspend)

            SetButton {
                text: qsTr("Sleep")
                icon: "sleep"
                tone: page.tone
                busy: sleeper.running
                onClicked: { page.sleepNote = ""; sleeper.running = true; }
            }
        }

        SetRow {
            icon: "flake"
            title: qsTr("Hibernate")
            sub: qsTr("Saves everything to disk and powers off · slower to wake, uses no battery")
            available: page.hibAvailable
            unavailableReason: !page.hibChecked ? qsTr("Checking…")
                               : (page.hibReason !== ""
                                  ? qsTr("Not available: %1").arg(page.hibReason)
                                  : qsTr("Not available on this computer"))

            SetButton {
                text: qsTr("Hibernate")
                icon: "flake"
                tone: page.tone
                busy: hibernator.running
                onClicked: { page.sleepNote = ""; hibernator.running = true; }
            }
        }

        // Restart / Shut down (2026-12-04): the one Nyxus session-end flow (SessionEnd.qml) — its
        // confirm card is the confirmation, then every app is asked to close so it can save.
        SetRow {
            icon: "restart"
            title: qsTr("Restart")
            sub: qsTr("Asks every app to close so it can save, then starts the computer again")

            SetButton {
                text: qsTr("Restart…")
                icon: "restart"
                onClicked: { page.sleepNote = ""; Bus.requestSessionEnd("restart"); }
            }
        }

        SetRow {
            icon: "power"
            title: qsTr("Shut down")
            sub: qsTr("Asks every app to close so it can save, then turns the computer off")

            SetButton {
                text: qsTr("Shut down…")
                icon: "power"
                onClicked: { page.sleepNote = ""; Bus.requestSessionEnd("shutdown"); }
            }
        }

        SetBanner {
            visible: page.sleepNote !== ""
            text: page.sleepNote
        }
    }

    // The session-end flow (SessionEnd.qml, 2026-12-04): every Log out / Restart / Shut down — power menu,
    // Start, side panel, Super+Shift+M, Ctrl+Alt+Delete, the power button — goes through it.
    SetCard {
        heading: qsTr("Log out, restart and shut down")
        tone: page.tone
        note: qsTr("Open apps are always asked to close first, so they can save. An app that is waiting on you is listed with “Waiting for …”, and nothing is forced unless you choose “… anyway”.")

        SetRow {
            icon: "logout"
            title: qsTr("Ask first")
            sub: qsTr("A card asks “Log out now?” with a countdown · Esc cancels")
            SetSwitch { key: "session_confirm"; defaultValue: true }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Countdown")
            sub: SettingsStore.value("session_confirm_secs", 60) > 0
                 ? qsTr("The action starts by itself when it runs out")
                 : qsTr("Off · the card waits for you")
            available: SettingsStore.value("session_confirm", true) !== false
            unavailableReason: qsTr("Turn on Ask first")
            SetSlider {
                key: "session_confirm_secs"
                defaultValue: 60
                from: 0; to: 120; snap: 10
                format: function (v) { return v <= 0 ? qsTr("Off") : qsTr("%1 s").arg(Math.round(v)); }
            }
        }
        SetRow {
            icon: "apps"
            title: qsTr("Wait for apps to close")
            sub: qsTr("Then the apps still open are listed, with “… anyway”")
            SetSlider {
                key: "session_close_wait"
                defaultValue: 8
                from: 2; to: 60; snap: 1
                suffix: " s"
            }
        }
        SetRow {
            icon: "power"
            title: qsTr("The power button")
            sub: page.powerKey === "poweroff" || page.powerKey === "reboot"
                 ? qsTr("Pressing it opens the same card (Nyxus holds the button while the shell runs)")
                 : qsTr("Set under Lid and power button · only Shut down / Restart open the card")
        }
    }

    SetResetRow {
        what: qsTr("Power")
        keys: ["power_auto_profile", "power_profile_ac", "power_profile_battery",
               "session_confirm", "session_confirm_secs", "session_close_wait"]
    }
}
