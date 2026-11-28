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
// There is deliberately NO automatic-sleep-after-idle control: nothing in the
// shell or hypridle acts on such a timer (hypridle's suspend listener is
// commented out by owner ruling, 2026-09-06 "stays awake"), and a control with
// no reader is a dead toggle.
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

    property string profile: ""
    property string lastNote: ""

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
        getter.running = true;
        logindProbe.running = true;
        hibProbe.running = true;
        batteryProbe.running = true;
    }

    Component.onCompleted: {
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
        onExited: function (code) {
            if (code !== 0)
                page.lastNote = "Power profiles are not available on this machine.";
        }
    }

    Process {
        id: setter
        running: false
        property string want: "balanced"
        command: ["powerprofilesctl", "set", setter.want]
        onExited: function (code) {
            if (code !== 0) {
                page.lastNote = "Could not set the profile.";
                profileMark.fail();
                return;
            }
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
            var w = page.lidWant;
            page.lidWant = null;
            if (page.logindFromFile)
                page.logindNote = qsTr("Saved. Could not ask logind to confirm · showing the file.");
            else if (w.HandleLidSwitch === page.lidBattery
                     && w.HandleLidSwitchExternalPower === page.lidAc
                     && w.HandleLidSwitchDocked === page.lidDocked
                     && w.HandlePowerKey === page.powerKey)
                page.logindNote = qsTr("Applied · logind confirms the new policy.");
            else
                page.logindNote = qsTr("Saved, but logind still reports the old policy. It takes effect after a restart.");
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
        command: ["env", page.execPath, "timeout", "-k", "5", "60",
                  "pkexec", "sh", "-c",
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
            }
        }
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

    // Restart / Shut down: the same systemctl verbs PowerMenu runs; the buttons are
    // danger two-taps (the second tap is the confirmation).
    Process { id: rebooter; running: false; command: ["systemctl", "reboot"]
        onExited: function (code) { if (code !== 0) page.sleepNote = qsTr("Restart was refused (exit %1).").arg(code); } }
    Process { id: powerer; running: false; command: ["systemctl", "poweroff"]
        onExited: function (code) { if (code !== 0) page.sleepNote = qsTr("Shut down was refused (exit %1).").arg(code); } }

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

    SetInstGeneric {
        label: qsTr("Battery")
        status: !Sys.hasBattery ? qsTr("AC power")
                : (Sys.batteryChargingNow ? qsTr("Charging") : Sys.batteryFull ? qsTr("Full")
                   : Sys.batteryCharging ? qsTr("Plugged in") : qsTr("On battery"))
        level: !Sys.hasBattery ? -1 : (!Sys.batteryCharging && Sys.batteryPercent <= 15 ? 2
                : (!Sys.batteryCharging && Sys.batteryPercent <= 30 ? 1 : 0))
        live: page.batModel
        ringFrac: Sys.hasBattery ? Sys.batteryPercent / 100 : -1
        ringHot: Sys.hasBattery && !Sys.batteryCharging && Sys.batteryPercent <= 15
        ringValue: Sys.hasBattery ? String(Sys.batteryPercent) : ""
        ringUnit: Sys.hasBattery ? (Sys.batteryStatusWord !== "" ? Sys.batteryStatusWord : "%") : ""
        readouts: [
            { label: qsTr("Draw"), value: page.instDraw >= 0 ? page.instDraw.toFixed(1) : "—", unit: page.instDraw >= 0 ? "W" : "" },
            { label: qsTr("Profile"), value: page._profLabel(page.profile) },
            { label: qsTr("Health"), value: page.batHealth >= 0 ? String(page.batHealth) : "—", unit: page.batHealth >= 0 ? "%" : "" },
            { label: qsTr("Cycles"), value: page.batCycles >= 0 ? String(page.batCycles) : "—" }
        ]
    }

    SetCard {
        heading: qsTr("Power profile")
        tone: page.tone

        SetRow {
            title: qsTr("Profile")
            valueText: page.profile !== "" ? page.profile : ""

            RowLayout {
                spacing: Theme.s3

                LiveMark {
                    id: profileMark
                    Layout.alignment: Qt.AlignVCenter
                    actual: page.profile
                    visible: profileMark.pending || profileMark.failed
                }

                SetChoice {
                    id: profileChoice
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

        SetRow {
            visible: page.lastNote !== ""
            title: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Battery")
        tone: page.tone
        note: qsTr("The same battery reading as the bar.")

        SetRow {
            title: Sys.hasBattery ? qsTr("Battery") : qsTr("Power")
            sub: Sys.hasBattery
                 ? (Sys.batteryCharging ? qsTr("Charging or on AC") : qsTr("On battery"))
                 : qsTr("This computer has no battery")
            valueText: Sys.hasBattery ? (Sys.batteryPercent + "%") : qsTr("AC")
        }

        SetRow {
            visible: page.batRead && page.batPresent
            icon: "bolt"
            title: qsTr("Battery health")
            sub: page.batHealth >= 0
                 ? qsTr("Holds %1 %3 of %2 %3 when new").arg(page.batFull.toFixed(1))
                       .arg(page.batDesign.toFixed(1)).arg(page.batUnit)
                 : qsTr("This battery does not report its capacity")
            valueText: page.batHealth >= 0 ? (page.batHealth + "%") : "—"
        }

        SetRow {
            visible: page.batRead && page.batPresent
            icon: "refresh"
            title: qsTr("Charge cycles")
            sub: page.batCycles > 0
                 ? qsTr("Full charge and drain cycles so far")
                 : qsTr("This battery does not report a cycle count")
            valueText: page.batCycles > 0 ? String(page.batCycles) : "—"
        }

        // Battery longevity: stopping the charge short of full. The control
        // itself is on This machine's hardware (the helper there does the
        // privileged write); this row shows the answer and opens it.
        SetRow {
            visible: Sys.hasBattery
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
            visible: page.batRead && !page.batPresent
            title: qsTr("Battery health")
            sub: qsTr("No battery found · nothing to measure")
        }
    }

    SetCard {
        heading: qsTr("Lid and power button")
        tone: page.tone
        note: qsTr("A change asks for your password once and applies straight away. The lock screen still comes up before any sleep.")

        SetRow {
            icon: "display"
            title: qsTr("Lid closed on battery")
            sub: qsTr("What happens when you shut the lid unplugged")
            available: page.lidCanWrite
            unavailableReason: page.lidWhyNot

            SetChoice {
                tone: page.tone
                value: page.lidBattery
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidBattery)
                onChosen: function (v) { page.setLogind("HandleLidSwitch", String(v)); }
            }
        }

        SetRow {
            icon: "bolt"
            title: qsTr("Lid closed while plugged in")
            sub: qsTr("What happens when you shut the lid on the charger")
            available: page.lidCanWrite
            unavailableReason: page.lidWhyNot

            SetChoice {
                tone: page.tone
                value: page.lidAc
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidAc)
                onChosen: function (v) { page.setLogind("HandleLidSwitchExternalPower", String(v)); }
            }
        }

        SetRow {
            icon: "display"
            title: qsTr("Lid closed while docked")
            sub: qsTr("With an external screen connected")
            available: page.lidCanWrite
            unavailableReason: page.lidWhyNot

            SetChoice {
                tone: page.tone
                value: page.lidDocked
                options: page.actionOptions(["suspend", "lock", "ignore"], page.lidDocked)
                onChosen: function (v) { page.setLogind("HandleLidSwitchDocked", String(v)); }
            }
        }

        SetRow {
            icon: "power"
            title: qsTr("Power button")
            sub: qsTr("What a short press of the power button does")
            available: page.lidCanWrite
            unavailableReason: page.lidWhyNot

            SetChoice {
                tone: page.tone
                value: page.powerKey
                options: page.actionOptions(["suspend", "poweroff", "lock", "ignore"], page.powerKey)
                onChosen: function (v) { page.setLogind("HandlePowerKey", String(v)); }
            }
        }

        SetRow {
            visible: page.logindNote !== "" || page.logindFromFile
            title: page.logindNote !== "" ? page.logindNote
                                          : qsTr("Showing the saved settings · the current ones could not be read")
        }
    }

    SetCard {
        heading: qsTr("Sleep")
        tone: page.tone
        note: qsTr("There is no automatic sleep timer. This computer stays awake until you close the lid or choose Sleep.")

        SetRow {
            icon: "moon"
            title: qsTr("Sleep now")
            sub: qsTr("Locks the screen, then sleeps · any key or the lid wakes it")
            available: page.sleepAllowed
            unavailableReason: page.canSuspend === ""
                               ? qsTr("Could not check whether sleep is allowed")
                               : qsTr("The system does not allow sleep here (it said “%1”)").arg(page.canSuspend)

            SetButton {
                text: qsTr("Sleep")
                icon: "moon"
                tone: page.tone
                enabled: page.sleepAllowed && !sleeper.running
                onClicked: { page.sleepNote = ""; sleeper.running = true; }
            }
        }

        SetRow {
            icon: "snow"
            title: qsTr("Hibernate")
            sub: qsTr("Saves everything to disk and powers off · slower to wake, uses no battery")
            available: page.hibAvailable
            unavailableReason: !page.hibChecked ? qsTr("Checking…")
                               : (page.hibReason !== ""
                                  ? qsTr("Not available: %1").arg(page.hibReason)
                                  : qsTr("Not available on this computer"))

            SetButton {
                text: qsTr("Hibernate")
                icon: "snow"
                tone: page.tone
                enabled: page.hibAvailable && !hibernator.running
                onClicked: { page.sleepNote = ""; hibernator.running = true; }
            }
        }

        SetRow {
            visible: page.sleepNote !== ""
            title: page.sleepNote
        }
    }

    // ── actions (mockup: Sleep now · Restart · Shut down) ───────────────
    SetCard {
        heading: qsTr("Actions")
        tone: page.tone
        bare: true

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            SetButton {
                text: qsTr("Sleep now")
                icon: "moon"
                enabled: page.sleepAllowed && !sleeper.running
                onClicked: { page.sleepNote = ""; sleeper.running = true; }
            }
            SetButton {
                text: qsTr("Restart")
                icon: "refresh"
                danger: true
                confirmText: qsTr("Restart now")
                enabled: !rebooter.running
                onClicked: { page.sleepNote = ""; rebooter.running = true; }
            }
            SetButton {
                text: qsTr("Shut down")
                icon: "power"
                danger: true
                confirmText: qsTr("Shut down now")
                enabled: !powerer.running
                onClicked: { page.sleepNote = ""; powerer.running = true; }
            }
            Item { Layout.fillWidth: true }
        }
    }

    SetCard {
        heading: qsTr("While away")
        tone: page.tone
        note: qsTr("Screensaver and lock timers live on Keep awake.")

        SetRow {
            title: qsTr("Keep awake")
            sub: qsTr("When the screen blanks and when it locks")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }
    }
}
