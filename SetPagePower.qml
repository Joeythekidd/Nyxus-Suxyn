pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Power.
//
// Backend: powerprofilesctl (power-profiles-daemon, packaged) and UPower
// via Sys.qml. Writes the profile the daemon actually has. No terminal.
//
// The page is three ice stones + a battery instrument, not a Current/Charge
// spreadsheet. Magma stays off this page (nothing here destroys).
//
// no-terminal pass. Three things that used to need a shell:
//
//   · LID AND POWER BUTTON. /etc/systemd/logind.conf.d/10-nyxus-lid.conf has
//     promised "Settings → Power → Lid close action" since it was written, and
//     there was no such control. The page now rewrites THAT file — the only
//     file it touches — in one pkexec `sh -c` that takes the new file on
//     stdin, checks every line against a fixed pattern, moves it into place
//     atomically and sends logind SIGHUP. What the page then SHOWS is what
//     logind reports over D-Bus afterwards, never what we asked for.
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
// There is deliberately NO automatic-sleep-after-idle control: nothing in the
// shell or hypridle acts on such a timer (hypridle's suspend listener is
// commented out by owner ruling, 2026-09-06 "stays awake"), and a control with
// no reader is a dead toggle.
import Quickshell
import Quickshell.Io
import QtQuick
import "PowerRule.js" as PowerRule

SetPage {
    id: page
    property var entry: null

    title: qsTr("Power")
    blurb: qsTr("Power profile, battery and what uses it, heat, lid and power button, sleep, screen off.")

    // shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    property string profile: ""
    property string lastNote: ""
    property bool profileFailed: false

    readonly property var profiles: [
        { value: "power-saver", label: qsTr("Power saver"),
          sub: qsTr("Slower, but the battery lasts longer") },
        { value: "balanced", label: qsTr("Balanced"),
          sub: qsTr("The usual choice") },
        { value: "performance", label: qsTr("Performance"),
          sub: qsTr("Fastest, but warmer and louder") }
    ]

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refreshUsage();
        getter.running = true;
        logindProbe.running = true;
        hibProbe.running = true;
        batteryProbe.running = true;
    }

    Component.onCompleted: {
        page.refreshUsage();
        getter.running = true;
        logindProbe.running = true;
        hibProbe.running = true;
        batteryProbe.running = true;
        HardwareCaps.watch();
    }
    Component.onDestruction: HardwareCaps.unwatch()

    Process {
        id: getter
        running: false
        command: ["powerprofilesctl", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.profile = String(this.text).trim();
                profileChoice.value = Qt.binding(function () { return page.profile; });
            }
        }
        // no profile in the answer counts as "not available" too (a tool that exits 0 and says nothing)
        onExited: function (code) {
            page.profileFailed = code !== 0 || page.profile === "";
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
            getter.running = true;
        }
    }

    // ── lid and power button (logind) ─────────────────────────────────────
    // The live values come from logind itself. When busctl or the bus is not
    // there, the file is parsed instead and the page says it is showing the
    // file, not the running policy.
    property bool logindRead: false
    property bool logindFromFile: false
    property bool hasBusctl: true
    property bool hasPkexec: true
    property string lidBattery: ""
    property string lidAc: ""
    property string lidDocked: ""
    property string powerKey: ""
    property string canSuspend: ""
    property string logindNote: ""
    property string logindNoteKind: ""    // "ok" applied · "wait" password prompt · "warn" did not go through
    // What the last write asked for, so the read-back can be compared.
    property var lidWant: null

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
            'command -v pkexec >/dev/null 2>&1 || echo "NOPKEXEC"\n'
          + 'if command -v busctl >/dev/null 2>&1; then\n'
          + '  for p in HandleLidSwitch HandleLidSwitchExternalPower HandleLidSwitchDocked HandlePowerKey; do\n'
          + '    v=$(busctl get-property org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager "$p" 2>/dev/null) && echo "$p $v"\n'
          + '  done\n'
          + '  v=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend 2>/dev/null) && echo "CanSuspend $v"\n'
          + 'else\n'
          + '  echo "NOBUSCTL"\n'
          + 'fi\n'
          + 'echo "FILE"\n'
          + 'cat /etc/systemd/logind.conf.d/10-nyxus-lid.conf 2>/dev/null\n']
        stdout: StdioCollector {
            onStreamFinished: page.parseLogind(String(this.text))
        }
    }

    function parseLogind(text) {
        var live = {}, file = {};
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
        function pick(k) {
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
            } else if (w.HandleLidSwitch === page.lidBattery
                     && w.HandleLidSwitchExternalPower === page.lidAc
                     && w.HandleLidSwitchDocked === page.lidDocked
                     && w.HandlePowerKey === page.powerKey) {
                page.logindNote = qsTr("Applied · logind confirms the new policy.");
                page.logindNoteKind = "ok";
            } else {
                page.logindNote = qsTr("Saved, but logind still reports the old policy. It takes effect after a restart.");
                page.logindNoteKind = "warn";
            }
        }
    }

    function fileText(v) {
        return "# Nyxus Suxyn — lid-close and power-key policy\n"
             + "# /etc/systemd/logind.conf.d/10-nyxus-lid.conf\n"
             + "#\n"
             + "# Written by Settings → Power → \"Lid and power button\". Change it there;\n"
             + "# the page rewrites this whole file and sends systemd-logind SIGHUP.\n"
             + "# hypridle's before_sleep_cmd still runs nyxus-lock-guard before any\n"
             + "# suspend, so the lock happens first.\n"
             + "#\n"
             + "# © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED\n"
             + "\n"
             + "[Login]\n"
             + "HandleLidSwitch=" + v.HandleLidSwitch + "\n"
             + "HandleLidSwitchExternalPower=" + v.HandleLidSwitchExternalPower + "\n"
             + "HandleLidSwitchDocked=" + v.HandleLidSwitchDocked + "\n"
             + "HandlePowerKey=" + v.HandlePowerKey + "\n"
             + "IdleAction=ignore\n";
    }

    // Change ONE key; the other three are written as logind reports them now.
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
        lidWriter.payload = page.fileText(v);
        page.logindNote = qsTr("Waiting for your password…");
        page.logindNoteKind = "wait";
        lidWriter.stdinEnabled = true;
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
        stdinEnabled: false
        property string payload: ""
        // ONE elevation. Root side: refuse any line that is not a comment,
        // blank, [Login] or one of the five known keys with a lowercase value;
        // write to a temp file beside the target, mode 0644, rename over it
        // (atomic on one filesystem), then ask logind to re-read its config.
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",
                  "/usr/bin/pkexec", "sh", "-c",
                  'set -e; d=/etc/systemd/logind.conf.d; mkdir -p "$d"; '
                + 't=$(mktemp "$d/.10-nyxus-lid.XXXXXX"); trap \'rm -f "$t"\' EXIT; '
                + 'cat > "$t"; '
                + 'if grep -vEq \'^(#.*|[[:space:]]*|\\[Login\\]|(HandleLidSwitch|HandleLidSwitchExternalPower|HandleLidSwitchDocked|HandlePowerKey|IdleAction)=[a-z-]+)$\' "$t"; then echo "refused: unexpected line" >&2; exit 3; fi; '
                + 'chmod 0644 "$t"; mv -f "$t" "$d/10-nyxus-lid.conf"; '
                + 'systemctl kill -s HUP systemd-logind']
        onStarted: {
            lidWriter.write(lidWriter.payload);
            lidWriter.stdinEnabled = false;
        }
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
        if (r.notes && r.notes.length > 0) parts.push(String(r.notes[0]));
        else if (r.ok) parts.push(qsTr("everything came back"));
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
        command: ["systemctl", "suspend"]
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
        for (var i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i].value === v)
                return page.profiles[i].label;
        return v === "" ? "—" : v;
    }
    readonly property real instDraw: (Sys.hasBattery && Sys.battery && isFinite(Number(Sys.battery.changeRate)))
        ? Math.abs(Number(Sys.battery.changeRate)) : -1

    // the battery's state in words, as the bar says it
    readonly property string batteryState: !Sys.hasBattery ? qsTr("No battery")
        : (Sys.batteryChargingNow ? qsTr("Charging") : Sys.batteryFull ? qsTr("Full")
           : Sys.batteryCharging ? qsTr("Plugged in") : qsTr("On battery"))
    readonly property int batteryLevel: !Sys.hasBattery ? -1 : (!Sys.batteryCharging && Sys.batteryPercent <= BatteryWatch.lowPercent ? 2
        : (!Sys.batteryCharging && Sys.batteryPercent <= 30 ? 1 : 0))
    function _profSub(v) {
        for (let i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i].value === v)
                return page.profiles[i].sub;
        return "";
    }

    // ── Q-031: screen off, heat notice, battery use per app, what keeps it awake ──────────────────────────────
    // The `power` object is shared with Keep awake; a write here keeps every key it does not change.
    function writePowerKeys(next) {
        var p = SettingsStore.value("power", null);
        var out = {};
        var k;
        if (p && typeof p === "object")
            for (k in p)
                out[k] = p[k];
        for (k in next)
            out[k] = next[k];
        SettingsStore.setValue("power", out);
    }
    function _powerKey(k, dflt) {
        var p = SettingsStore.value("power", null);
        var v = (p && typeof p === "object" && p[k] !== undefined) ? Number(p[k]) : dflt;
        return v === v ? v : dflt;
    }
    readonly property int displayAc: Math.max(0, Math.round(page._powerKey("display_secs", 600)))
    readonly property int displayBattery: Math.max(0, Math.round(page._powerKey("display_secs_battery", 600)))
    readonly property bool displayOn: page.displayAc > 0 || page.displayBattery > 0
    property int lastDisplayAc: 600
    property int lastDisplayBattery: 600
    onDisplayAcChanged: if (page.displayAc > 0) page.lastDisplayAc = page.displayAc;
    onDisplayBatteryChanged: if (page.displayBattery > 0) page.lastDisplayBattery = page.displayBattery;
    readonly property bool heatOn: page._powerKey("heat_toast", 1) !== 0
    // Q-031 r1 (D5): with the idle lock on, the screen goes dark only after the computer has locked, so a time
    // before the lock means "right after the lock". The choices and the rows say so.
    readonly property int lockSecs: Math.max(0, Math.round(page._powerKey("lock_secs", 600)))
    function _offWords(secs) {
        return PowerRule.waitsForLock(secs, page.lockSecs)
            ? qsTr("Right after it locks, at %1").arg(page._mins(page.lockSecs)) : "";
    }

    function _mins(sec) {
        var m = Math.round(Number(sec) / 60);
        if (m < 60) return qsTr("%1 min").arg(m);
        var h = Math.floor(m / 60), r = m % 60;
        return r === 0 ? qsTr("%1 h").arg(h) : qsTr("%1 h %2 min").arg(h).arg(r);
    }
    // The time choices, plus whatever is stored if it is not one of them (a slider value on Keep awake).
    function displayOptions(current) {
        var vals = [120, 300, 600, 900, 1800, 3600];
        if (current > 0 && vals.indexOf(current) < 0) {
            vals.push(current);
            vals.sort(function (a, b) { return a - b; });
        }
        var out = [];
        for (var i = 0; i < vals.length; ++i)
            out.push({ value: vals[i], label: PowerRule.waitsForLock(vals[i], page.lockSecs)
                                              ? qsTr("%1 · after the lock").arg(page._mins(vals[i])) : page._mins(vals[i]) });
        return out;
    }

    property int usageHours: 24
    property var usage: null              // power-usage-io.py report
    property string usageError: ""
    property var awake: null              // power-usage-io.py awake
    property string awakeError: ""
    readonly property string usageScript: Quickshell.shellPath("power-usage-io.py")
    function refreshUsage() {
        usageProc.running = false;
        usageProc.running = true;
        awakeProc.running = false;
        awakeProc.running = true;
    }
    onUsageHoursChanged: page.refreshUsage()

    Process {
        id: usageProc
        running: false
        command: ["python3", "-I", page.usageScript, "report", "--hours", String(page.usageHours)]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var r = JSON.parse(String(this.text));
                    page.usage = r.ok ? r : null;
                    page.usageError = r.ok ? "" : String(r.reason || "");
                } catch (e) {
                    page.usage = null;
                    page.usageError = qsTr("The usage record could not be read");
                }
            }
        }
    }
    Process {
        id: awakeProc
        running: false
        command: ["python3", "-I", page.usageScript, "awake"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var r = JSON.parse(String(this.text));
                    page.awake = r.ok ? r : null;
                    page.awakeError = r.ok ? "" : String(r.reason || "");
                } catch (e) {
                    page.awake = null;
                    page.awakeError = qsTr("Could not check what is keeping the computer awake");
                }
            }
        }
    }
    // While the page is on screen the awake list follows changes (Keep awake switched, a video started).
    Timer {
        interval: 30000
        repeat: true
        running: page.visible
        onTriggered: if (!awakeProc.running) awakeProc.running = true
    }

    readonly property var usageApps: page.usage && page.usage.apps ? page.usage.apps : []
    readonly property real usageTop: {
        var t = 0;
        for (var i = 0; i < page.usageApps.length; ++i)
            t = Math.max(t, page.usageApps[i].wh > 0 ? page.usageApps[i].wh : page.usageApps[i].share);
        return t;
    }
    readonly property bool usageByEnergy: page.usage !== null && page.usage.battery_wh > 0
    // Q-031 r1 (minor 7): only a block on idle / sleep / shutdown keeps it awake. Nyxus's own power-button
    // hold (handle-power-key) is listed apart, in plain words, and never counted as "holding".
    readonly property var blockers: PowerRule.awakeHolders(
        page.awake && page.awake.inhibitors && page.awake.inhibitors.rows ? page.awake.inhibitors.rows : [])
    readonly property var keyHandlers: PowerRule.keyHandlers(
        page.awake && page.awake.inhibitors && page.awake.inhibitors.rows ? page.awake.inhibitors.rows : [])
    readonly property var delayers: {
        var out = [];
        var rows = page.awake && page.awake.inhibitors && page.awake.inhibitors.rows ? page.awake.inhibitors.rows : [];
        for (var i = 0; i < rows.length; ++i)
            if (rows[i].mode !== "block" && out.indexOf(rows[i].who) < 0)
                out.push(rows[i].who);
        return out;
    }
    readonly property var gpu: page.awake && page.awake.dgpu ? page.awake.dgpu : null
    function holderText(hs) {
        var names = [];
        for (var i = 0; i < hs.length; ++i)
            names.push(hs[i].name);
        return names.join(", ");
    }

    SetCard {
        heading: qsTr("Battery")
        summary: Sys.hasBattery ? page.batteryState : ""
        summaryTone: page.batteryLevel === 2 ? "hot" : page.batteryLevel === 1 ? "warn" : "ok"
        tone: page.tone
        note: qsTr("The same battery reading as the bar.")

        SetRow {
            visible: Sys.hasBattery === true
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
            title: qsTr("Mains power")
            sub: qsTr("This computer has no battery")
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

        // Q-008: the three battery levels, read-only. One truth: BatteryLogic.js (the toasts) and
        // /etc/UPower/UPower.conf (what acts at the last level) carry the same numbers.
        SetRow {
            visible: Sys.hasBattery === true
            icon: "battery"
            title: qsTr("Battery warnings")
            sub: qsTr("At %1% it will %2 by itself")
                     .arg(BatteryWatch.actionPercent).arg(BatteryWatch.actionPhrase)
            valueText: BatteryWatch.lowPercent + " · " + BatteryWatch.criticalPercent + " · " + BatteryWatch.actionPercent + "%"
        }

        SetRow {
            visible: Sys.hasBattery === true && page.batRead && !page.batPresent
            icon: "heart"
            title: qsTr("Battery health")
            sub: qsTr("The battery did not report itself · nothing to measure")
        }
    }

    // ── Battery usage (pow-app-usage): measured by PowerUsage every 5 minutes ──
    SetCard {
        heading: Sys.hasBattery ? qsTr("Battery usage") : qsTr("Energy use by app")
        tone: page.tone
        summary: page.usage ? (page.usage.covered_mins > 0
                               ? qsTr("%1 measured").arg(page._mins(page.usage.covered_mins * 60)) : "") : ""
        summaryTone: "dim"
        note: qsTr("Measured every five minutes from how much processor time each app used, weighed by what the battery was actually delivering at the time. Nothing leaves this computer.")

        SetRow {
            icon: "history"
            title: qsTr("Show")
            sub: !page.usage ? (page.usageError !== "" ? page.usageError : qsTr("Reading…"))
                 : page.usage.battery_mins > 0
                   ? qsTr("%1 on battery used %2 Wh (about %3 W)").arg(page._mins(page.usage.battery_mins * 60))
                         .arg(Number(page.usage.battery_wh).toFixed(1)).arg(Number(page.usage.avg_watts).toFixed(1))
                   : (Sys.hasBattery ? qsTr("No time on battery in this period · shares of activity shown")
                                     : qsTr("Shares of activity (this computer has no battery)"))
            SetChoice {
                tone: page.tone
                value: page.usageHours
                options: [{ value: 24, label: qsTr("Last 24 hours") }, { value: 168, label: qsTr("Last 7 days") }]
                onChosen: function (v) { page.usageHours = Number(v); }
            }
        }

        Repeater {
            model: page.usageApps.slice(0, 12)
            delegate: SetRow {
                id: ur
                required property var modelData
                icon: ur.modelData.kind === "system" ? "gear" : "app"
                title: ur.modelData.name
                sub: (ur.modelData.kind === "system" ? qsTr("System service") + " · " : "")
                     + qsTr("%1% of activity · active %2").arg(Number(ur.modelData.share).toFixed(1))
                           .arg(page._mins(Math.max(60, ur.modelData.active_mins * 60)))
                valueText: page.usageByEnergy ? (Number(ur.modelData.wh).toFixed(1) + " Wh")
                                              : (Number(ur.modelData.share).toFixed(0) + "%")
                meter: page.usageTop > 0
                       ? Math.max(0.02, Math.min(1, (page.usageByEnergy ? ur.modelData.wh : ur.modelData.share) / page.usageTop))
                       : 0
            }
        }

        SetRow {
            visible: page.usage !== null && page.usageApps.length === 0
            icon: "clock"
            title: qsTr("Still measuring")
            sub: qsTr("The first figures appear about five minutes after you sign in")
        }
    }

    // ── What keeps it awake: logind inhibitors, Keep awake, the graphics card ──
    SetCard {
        heading: qsTr("Keeping it awake")
        tone: page.tone
        readonly property bool listFailed: page.awake !== null && page.awake.inhibitors && page.awake.inhibitors.ok === false
        summary: page.blockers.length > 0 ? qsTr("%n holding", "", page.blockers.length)
                 : listFailed ? qsTr("Could not check") : (page.awake ? qsTr("Nothing holding") : "")
        summaryTone: page.blockers.length > 0 || listFailed ? "warn" : "ok"
        note: qsTr("Apps and services can ask the computer not to sleep, not to turn the screen off, or to ask first before the power button acts. Checked again every 30 seconds while this page is open.")

        SetRow {
            visible: !page.awake
            icon: "eye"
            title: qsTr("Checking…")
            sub: page.awakeError
        }

        Repeater {
            model: page.blockers
            delegate: SetRow {
                id: br
                required property var modelData
                icon: "ban"
                title: br.modelData.who
                sub: qsTr("Holding back %1").arg(br.modelData.words.join(", "))
                     + (br.modelData.why !== "" ? " · " + br.modelData.why : "")
            }
        }

        SetRow {
            visible: page.awake !== null && page.awake.inhibitors && page.awake.inhibitors.ok === false
            icon: "x-circle"
            title: qsTr("Could not ask the system")
            sub: page.awake && page.awake.inhibitors ? String(page.awake.inhibitors.reason || "") : ""
        }

        SetRow {
            visible: page.keyHandlers.length > 0
            icon: "power"
            title: qsTr("Answer the power button and lid")
            sub: qsTr("%1 · this does not keep the computer awake").arg(page.keyHandlers.join(", "))
            valueText: String(page.keyHandlers.length)
        }

        SetRow {
            visible: page.delayers.length > 0
            icon: "clock"
            title: qsTr("Pause briefly before sleep")
            sub: page.delayers.join(", ")
            valueText: String(page.delayers.length)
        }

        // The discrete graphics card, from sysfs only (reading it with nvidia-smi would wake it).
        SetRow {
            visible: page.gpu !== null && page.gpu.present === true
            icon: "gauge"
            title: qsTr("Graphics card (NVIDIA)")
            sub: !page.gpu ? "" : page.gpu.runtime_status === "suspended"
                 ? qsTr("Asleep · using no power")
                 : (page.gpu.rtd3 === "Not supported"
                    ? qsTr("Awake · the driver reports it cannot switch this card off (Runtime D3: not supported)")
                    : qsTr("Awake")) + (page.gpu.holders && page.gpu.holders.length
                                         ? " · " + qsTr("open in %1").arg(page.holderText(page.gpu.holders)) : "")
            chip: page.gpu && page.gpu.runtime_status === "suspended" ? qsTr("Asleep") : qsTr("Awake")
            chipTone: page.gpu && page.gpu.runtime_status === "suspended" ? "ok" : "warn"
        }

        SetRow {
            visible: page.gpu !== null && page.gpu.restart_needed === true
            icon: "restart"
            title: qsTr("Graphics driver updated")
            sub: page.gpu ? qsTr("Version %1 is installed but %2 is still running · restart to finish")
                                .arg(page.gpu.userspace_version).arg(page.gpu.module_version) : ""
            chip: qsTr("Restart needed")
            chipTone: "warn"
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
                options: page.profiles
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
    }

    // ── Heat (pow-thermal): ThermalWatch's notice ──
    SetCard {
        heading: qsTr("Heat")
        tone: page.tone
        summary: ThermalWatch.hot ? qsTr("Running hot") : ""
        summaryTone: ThermalWatch.hot ? "hot" : "dim"

        SetRow {
            icon: "fire"
            title: qsTr("Tell me when it runs hot")
            sub: page.heatOn
                 ? (ThermalWatch.tempPath === "" ? qsTr("No processor temperature sensor was found")
                    : isFinite(ThermalWatch.tempC)
                      ? qsTr("Processor %1 °C now · it slows itself down at about %2 °C").arg(Math.round(ThermalWatch.tempC)).arg(ThermalWatch.limitC)
                      : qsTr("Watching the processor temperature · it slows itself down at about %1 °C").arg(ThermalWatch.limitC))
                 : qsTr("Off · no notice when the processor slows down to cool off")
            SetSwitch {
                tone: page.tone
                checked: page.heatOn
                onToggled: function (v) { page.writePowerKeys({ heat_toast: v ? 1 : 0 }); }
            }
        }
    }

    SetCard {
        heading: qsTr("Lid and power button")
        summary: page.logindNoteKind === "ok" ? qsTr("Applied")
               : page.logindNoteKind === "wait" ? qsTr("Waiting for your password")
               : (page.logindFromFile && page.logindRead ? qsTr("From the saved file") : "")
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
        heading: qsTr("Sleep and shut down")
        tone: page.tone
        bare: true
        note: qsTr("There is no automatic sleep timer. This computer stays awake until you close the lid or choose Sleep.")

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
            visible: !!page.lastSleep && !!page.lastSleep.recent && page.lastSleep.recent.count > 1
            icon: "check-circle"
            title: qsTr("Recent sleeps")
            sub: page.lastSleep && page.lastSleep.recent
                 ? qsTr("%1 of the last %2 came back without a problem").arg(page.lastSleep.recent.ok).arg(page.lastSleep.recent.count)
                 : ""
            chip: page.lastSleep && page.lastSleep.recent
                  ? page.lastSleep.recent.ok + "/" + page.lastSleep.recent.count : ""
            chipTone: page.lastSleep && page.lastSleep.recent && page.lastSleep.recent.ok === page.lastSleep.recent.count
                      ? "ok" : "warn"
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

    SetCard {
        heading: qsTr("While away")
        tone: page.tone
        note: qsTr("Only the screen goes dark; the computer does not go to sleep. Videos, calls and Keep awake keep it on. Screensaver and lock timers live on Keep awake.")
              + (page.lockSecs > 0 ? " " + qsTr("It never goes dark before the lock: the computer locks first, then the screen turns off.") : "")

        SetRow {
            icon: "screen"
            title: qsTr("Turn the screen off")
            sub: page.displayOn ? qsTr("When nobody has touched the computer for a while")
                                : qsTr("Off · the screen stays on")
            SetSwitch {
                tone: page.tone
                checked: page.displayOn
                onToggled: function (v) {
                    page.writePowerKeys(v ? { display_secs: page.lastDisplayAc, display_secs_battery: page.lastDisplayBattery }
                                          : { display_secs: 0, display_secs_battery: 0 });
                }
            }
        }

        SetRow {
            icon: "clock"
            title: Sys.hasBattery ? qsTr("Plugged in, after") : qsTr("After")
            sub: page._offWords(page.displayAc)
            available: page.displayOn
            unavailableReason: qsTr("Switch on “Turn the screen off” first")
            SetChoice {
                tone: page.tone
                value: page.displayAc > 0 ? page.displayAc : page.lastDisplayAc
                options: page.displayOptions(page.displayAc > 0 ? page.displayAc : page.lastDisplayAc)
                onChosen: function (v) {
                    page.writePowerKeys(Sys.hasBattery ? { display_secs: Number(v) }
                                                       : { display_secs: Number(v), display_secs_battery: Number(v) });
                }
            }
        }

        SetRow {
            visible: Sys.hasBattery === true
            icon: "plug"
            title: qsTr("On battery, after")
            sub: page._offWords(page.displayBattery)
            available: page.displayOn
            unavailableReason: qsTr("Switch on “Turn the screen off” first")
            SetChoice {
                tone: page.tone
                value: page.displayBattery > 0 ? page.displayBattery : page.lastDisplayBattery
                options: page.displayOptions(page.displayBattery > 0 ? page.displayBattery : page.lastDisplayBattery)
                onChosen: function (v) { page.writePowerKeys({ display_secs_battery: Number(v) }); }
            }
        }

        SetRow {
            icon: "eye"
            title: qsTr("Keep awake")
            sub: qsTr("When the screen blanks and when it locks")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }
    }
}
