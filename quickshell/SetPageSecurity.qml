pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & security ▸ Security.
//
// Product pass 2026-08-26: group by TASK (sign-in, this disk, firmware,
// who may reach the machine, scan) not by helper filename. HEMERA scan
// and the four nyxus-secure switches stay the live apply paths. Secure
// Boot / TPM / LUKS are reports, and so is Howdy. T-0056: a fingerprint is
// added and removed here when there is a reader (fprintd's own tools), and
// the lock screen PIN is set here (nyxus-pin-helper). Lock now is
// nyxus-lock-guard, the same command the shelf menu uses. Idle lock delay is
// Settings ▸ Keep awake (`power.lock_secs`); the shell timer calls the same
// guard, so there is no second lock implementation.
//
// Ships from shell/ only (QS_SRC).
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    title: qsTr("Security")
    blurb: qsTr("Lock the screen, see what the firmware reports and what may reach this computer.")

    readonly property color iceOn: Theme.mxBleed ? Theme.mbW : Theme.litState[5]
    readonly property color iceHair: Theme.mxBleed ? Theme.mbA(0.08) : Theme.seamInk

    property var posture: ({})
    // T-0252: a posture reader that dies must never paint the protections Off (or On);
    // nothing was read, and the page says exactly that
    property bool postureFailed: false
    readonly property string unreadLine: qsTr("Not read - the protection reader did not answer")
    property var hemera: ({})
    property var vault: []
    property var history: []
    property int vaultShown: 8           // long lists open a page at a time
    property int historyShown: 8
    property bool hemeraPresent: false
    property string applySpec: ""
    property string vaultAction: ""
    property string vaultId: ""
    property string lastNote: ""
    property string fpState: ""
    // T-0050 (F-D3-13): does the lock screen / the sign-in screen ask the fingerprint module on
    // THIS system (read from its PAM files by signinProc)? The sentences below follow these two.
    property bool fpLock: false
    property bool fpSignin: false
    property string howdyState: ""

    // ── T-0056 · the fingerprint and the lock screen PIN ─────────────────
    // `quickReady`: the PAM files and the root helper are installed. Until then the lock screen takes the password
    // only, so nothing is offered here either.
    property bool quickReady: false
    property var fingers: []             // fprintd's names of the saved fingers
    property string fpMsg: ""            // what adding or removing one just did
    property string fpPick: ""
    // True only when fprintd-list has named a reader (signinProc). Without one the page has no fingerprint row at all.
    readonly property bool fpReader: page.fpState === "enrolled" || page.fpState === "empty"
    readonly property var fingerNames: ({
        "right-index-finger": qsTr("Right index finger"), "left-index-finger": qsTr("Left index finger"),
        "right-thumb": qsTr("Right thumb"), "left-thumb": qsTr("Left thumb"),
        "right-middle-finger": qsTr("Right middle finger"), "left-middle-finger": qsTr("Left middle finger"),
        "right-ring-finger": qsTr("Right ring finger"), "left-ring-finger": qsTr("Left ring finger"),
        "right-little-finger": qsTr("Right little finger"), "left-little-finger": qsTr("Left little finger")
    })
    readonly property var fingersFree: Object.keys(page.fingerNames).filter(f => page.fingers.indexOf(f) < 0)
    readonly property string fingerNext: page.fingersFree.indexOf(page.fpPick) >= 0 ? page.fpPick
                                       : page.fingersFree.length > 0 ? page.fingersFree[0] : ""
    readonly property string fpLine: page.fpMsg !== "" ? page.fpMsg
        : !page.quickReady ? qsTr("There is a reader, but the part of the lock screen that uses it is not installed yet")
        : page.fpState === "empty" ? qsTr("Unlocks the lock screen with a touch · your password always works too")
        : page.fpSignin ? qsTr("Unlocks the lock screen and signs you in · your password always works too")
        : qsTr("Unlocks the lock screen · signing in asks for your password")

    property var pin: ({})               // nyxus-pin-helper status
    property bool pinEdit: false
    property string pinNew: ""
    property string pinAgain: ""
    property string pinMsg: ""
    readonly property int pinMin: page.pin.min > 0 ? page.pin.min : 6
    readonly property int pinMax: page.pin.max > 0 ? page.pin.max : 12
    // the same rules as the helper, said while typing; the helper decides
    function pinProblem(a: string, b: string): string {
        if (a === "") return qsTr("%1 to %2 digits").arg(page.pinMin).arg(page.pinMax);
        if (!/^[0-9]+$/.test(a)) return qsTr("Digits only");
        if (a.length < page.pinMin) return qsTr("%1 digits or more").arg(page.pinMin);
        if (a.length > page.pinMax) return qsTr("%1 digits at most").arg(page.pinMax);
        var step = (Number(a.charAt(1)) - Number(a.charAt(0)) + 10) % 10, same = true;
        for (var i = 1; i < a.length; ++i)
            if ((Number(a.charAt(i)) - Number(a.charAt(i - 1)) + 10) % 10 !== step) same = false;
        if (same && (step === 0 || step === 1 || step === 9)) return qsTr("Too easy to guess");
        if (b === "") return qsTr("Type it again");
        return a === b ? "" : qsTr("The two PINs do not match");
    }
    readonly property string pinWrong: page.pinProblem(page.pinNew, page.pinAgain)
    readonly property string pinLine: page.pinMsg !== "" ? page.pinMsg
        : !page.quickReady ? qsTr("The part of the lock screen that checks a PIN is not installed yet")
        : page.pin.set !== true ? qsTr("A shorter way past the lock screen · your password always works too")
        : page.pin.why === "paused" ? qsTr("Paused after wrong tries · your password works. Setting a new PIN ends the pause.")
        : page.pin.why === "password" ? qsTr("Off, because your password changed · set it again to use it")
        : page.pin.why !== "" ? qsTr("Cannot be used now · set it again, or use your password")
        : qsTr("Unlocks the lock screen · not used to sign in or to approve changes")
    function pinClose(): void {
        page.pinEdit = false;
        page.pinNew = "";
        page.pinAgain = "";
    }

    component PinField: SetField {
        id: pinFld
        property string hint: ""
        Layout.fillWidth: false
        implicitWidth: 220
        placeholder: pinFld.hint
        numeric: true
        maximumLength: 32
        Binding { target: pinFld.inputItem; property: "echoMode"; value: TextInput.Password }
        Binding { target: pinFld.inputItem; property: "inputMethodHints"; value: Qt.ImhDigitsOnly | Qt.ImhHiddenText | Qt.ImhNoPredictiveText }
    }

    Process {
        id: pinProbe
        running: false
        command: ["env", page.rootPath, "/usr/bin/sh", "-c",
            'h=/usr/local/libexec/nyxus-pin-helper\n'
          + '[ -x "$h" ] && [ -r /usr/share/polkit-1/actions/com.nyxus.pin.policy ] && [ -r /etc/pam.d/nyxus-pin ]'
          + ' && [ -r /etc/pam.d/nyxus-fingerprint ] || exit 9\n'
          + 'exec timeout -k 1 10 /usr/bin/pkexec "$h" status\n']
        stdout: StdioCollector { id: pinOut }
        onExited: function (code) {
            page.quickReady = code !== 9;
            var j = {};
            try { if (code === 0) j = JSON.parse(String(pinOut.text)); } catch (e) { j = {}; }
            page.pin = j || {};
        }
    }
    Process {
        id: pinProc
        property string verb: ""
        property string secret: ""
        running: false
        stdinEnabled: true
        command: ["env", page.rootPath, "timeout", "-k", "5", "60", "/usr/bin/pkexec",
                  "/usr/local/libexec/nyxus-pin-helper", pinProc.verb]
        stderr: StdioCollector { id: pinErr }
        onStarted: {
            if (pinProc.secret !== "") pinProc.write(pinProc.secret + "\n");
            pinProc.secret = "";
            pinProc.stdinEnabled = false;
        }
        onExited: function (code) {
            pinProc.secret = "";
            pinProc.stdinEnabled = true;
            var why = String(pinErr.text).trim().split("\n")[0].replace(/^nyxus-pin-helper: /, "");
            page.pinMsg = code === 0 ? (pinProc.verb === "set" ? qsTr("PIN set. It works the next time the screen locks.")
                                                               : qsTr("PIN removed. Your password unlocks the screen."))
                : code === 124 || code === 137 ? qsTr("No answer to the password prompt within a minute, so nothing was changed.")
                : code === 126 || code === 127 ? qsTr("The password was not given, so nothing was changed.")
                : qsTr("Nothing was changed: %1").arg(why !== "" ? why : code);
            pinProbe.running = true;
        }
        function go(what: string, digits: string): void {
            if (pinProc.running) return;
            page.pinMsg = "";
            pinProc.verb = what;
            pinProc.secret = digits;
            pinProc.running = true;
        }
    }
    // fprintd asks for the user's own password itself (its polkit action) before it saves or forgets a finger.
    // stdbuf: the tool's lines have to arrive while the finger is on the reader, not at the end.
    Process {
        id: fpAdd
        property int touches: 0
        property string end: ""
        property bool stopped: false
        running: false
        command: ["env", page.rootPath, "LC_ALL=C", "timeout", "-k", "5", "180", "stdbuf", "-oL",
                  "fprintd-enroll", "-f", page.fingerNext]
        onStarted: { fpAdd.touches = 0; fpAdd.end = ""; fpAdd.stopped = false; page.fpMsg = qsTr("Touch the reader when it is ready"); }
        stdout: SplitParser {
            onRead: function (line) {
                var m = String(line).match(/^Enroll result: enroll-([a-z-]+)/);
                if (!m) return;
                if (m[1] === "stage-passed") {
                    fpAdd.touches++;
                    page.fpMsg = page.plural(fpAdd.touches, qsTr("1 touch read · lift the finger and touch again"),
                                             qsTr("%1 touches read · lift the finger and touch again"));
                } else if (/^(retry|swipe|finger-not|remove-and)/.test(m[1]))
                    page.fpMsg = qsTr("Not read well · lift the finger and touch again");
                else fpAdd.end = m[1];
            }
        }
        onExited: function (code) {
            page.fpMsg = fpAdd.end === "completed" ? qsTr("Fingerprint saved. It works the next time the screen locks.")
                : fpAdd.stopped ? qsTr("Cancelled, so nothing was saved.")
                : fpAdd.end === "duplicate" ? qsTr("That finger is saved already.")
                : fpAdd.end === "data-full" ? qsTr("The reader has no room for another finger. Remove one first.")
                : code === 124 || code === 137 ? qsTr("The reader waited three minutes, so nothing was saved.")
                : qsTr("The fingerprint was not saved. The password was not given, or the reader stopped.");
            signinProc.running = true;
        }
    }
    Process {
        id: fpDel
        property string finger: ""
        running: false
        command: ["env", page.rootPath, "LC_ALL=C", "timeout", "-k", "5", "60", "/usr/bin/sh", "-c",
                  'exec fprintd-delete "$(id -un)" -f "$1"', "fp-del", fpDel.finger]
        onExited: function (code) {
            page.fpMsg = code === 0 ? qsTr("Fingerprint removed.")
                                    : qsTr("The fingerprint was not removed. The password was not given, or the reader stopped.");
            signinProc.running = true;
        }
    }

    readonly property var ringNames: [
        { id: "firewall",   label: qsTr("Firewall") },
        { id: "apparmor",   label: qsTr("System Shield") },
        { id: "snapshots",  label: qsTr("Restore points") },
        { id: "updates",    label: qsTr("Updates") },
        { id: "scan",       label: qsTr("Recent scan") },
        { id: "quarantine", label: qsTr("Quarantine") }
    ]

    readonly property var ringOn: {
        var d = page.posture;
        var h = page.hemera;
        var v = {};
        // counted on only when it is set on AND a firewall service runs (the Firewall page's rule)
        v.firewall = d.fw === "on" && d.fwRunning === true;
        v.apparmor = page.shieldOn;
        v.snapshots = d.snapKnown === "1" && d.snapLatest !== "";
        var days = d.upgradeDays === "" ? NaN : Number(d.upgradeDays);
        v.updates = !isNaN(days) && days <= 14;
        var sdays = h.scanDays;
        v.scan = (typeof sdays === "number" && sdays <= 14) && page.defsPresent && !page.defsStale;      // a scan with old definitions is no credit
        v.quarantine = Number(h.awaiting || 0) === 0 && page.hemeraPresent;
        return v;
    }

    readonly property int ringStanding: {
        var n = 0;
        var v = page.ringOn;
        for (var i = 0; i < page.ringNames.length; ++i)
            if (v[page.ringNames[i].id])
                ++n;
        return n;
    }

    readonly property int ringTotal: page.ringNames.length

    // what a row says until this round's answer is there: nothing is On or Off before somebody looked
    readonly property string waitLine: page.postureFailed ? page.unreadLine : qsTr("Being read…")
    readonly property string sbCaption: {
        if (!page.postureRead)
            return page.waitLine;
        if (page.posture.efi !== "1")
            return qsTr("This firmware has no EFI variables to read");
        if (page.posture.sb === "1")
            return qsTr("The firmware reports Secure Boot is on");
        if (page.posture.sb === "0")
            return qsTr("The firmware reports Secure Boot is off");
        return qsTr("Could not read the SecureBoot variable");
    }

    // ══ T-0073 · NYXUS SHIELD: the score, the twelve layers and the open ports, read by `nyxus-shield` (docs/SECURITY-V2.md).
    // It only reads. The words of a layer (title, why, evidence, steps) come from it, so they are the same here, on the
    // Ctrl+Alt+Del screen and in a terminal. Without the tool the page is what it was: the shield and "At a glance".
    property var shield: ({})
    property var openPorts: ({})
    property string layerOpen: ""        // the layer whose details are open ("" = none)
    property bool portsOpen: false
    property bool portsAll: false        // also the sockets only this computer can reach
    readonly property bool shieldRead: Number(page.shield.schema || 0) === 1 && (page.shield.layers || []).length === page.layerIds.length
    // built once, like the tiles below: a new reading re-binds the cards, it never builds them again
    readonly property var layerIds: ["firewall", "mac", "fde", "secureboot", "sysctl", "ports", "ssh", "dns", "usb", "packages", "privacy", "lock"]
    readonly property var layerData: {
        var out = {}, l = page.shield.layers || [];
        for (var i = 0; i < l.length; ++i) out[String(l[i].id)] = l[i];
        return out;
    }
    // counted from the layers themselves: an answer without its own count is not "every layer stands"
    function layersWith(st) { return (page.shield.layers || []).filter(function (l) { return l.status === st; }).length; }
    readonly property int exposedLayers: page.layersWith("EXPOSED")
    readonly property int warnLayers: page.layersWith("WARN")
    // Is the disk THIS SYSTEM runs from encrypted? The probe below counts every encrypted volume, a USB drive's too.
    // Neither of the two could tell ("" = the list of disks was not read): the page says so.
    readonly property bool volumesRead: String(page.posture.luks || "") !== ""
    readonly property bool diskRead: page.volumesRead || typeof (page.layerData.fde || {}).root_encrypted === "boolean"
    readonly property bool diskEncrypted: {
        var r = (page.layerData.fde || {}).root_encrypted;
        return r === true || r === false ? r : Number(page.posture.luks) > 0;
    }
    function layerTone(st) { return st === "HARDENED" ? "ok" : st === "WARN" ? "warn" : st === "EXPOSED" ? "hot" : "dim"; }
    function layerNames(st) {
        return (page.shield.layers || []).filter(function (l) { return l.status === st; }).map(function (l) { return String(l.title); }).join(", ");
    }
    // The one-click fixes are the switches this page already has, by the same polkit question. Nothing else is run:
    // whatever the tool names that is not on this list is shown as words only.
    readonly property var layerFixes: ["firewall=on", "apparmor=on", "dns=on"]
    function fixLayer(spec) { if (page.layerFixes.indexOf(spec) >= 0 && !secureApply.running) page.applySecure(spec); }
    function copyText(t) { copyProc.command = ["wl-copy", "--", String(t)]; copyProc.running = true; }

    Process { id: copyProc; running: false }
    Process {
        id: shieldProc
        running: false
        property int round: -1
        property double begun: 0
        command: ["env", page.execPath, "nyxus-shield", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (shieldProc.round !== page.readRound) return;    // T-0239: not this round's answer
                try { page.shield = JSON.parse(String(this.text)) || ({}); } catch (e) { page.shield = ({}); }
            }
        }
    }
    Process {
        id: portsProc
        running: false
        property int round: -1
        property double begun: 0
        command: ["env", page.execPath, "nyxus-shield", "ports", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (portsProc.round !== page.readRound) return;     // T-0239: not this round's answer
                try { page.openPorts = JSON.parse(String(this.text)) || ({}); } catch (e) { page.openPorts = ({}); }
            }
        }
    }
    // live only while it is looked at: the open list every 10 s, and nothing at all once it is closed
    Timer { interval: 10000; repeat: true; running: page.visible && page.portsOpen; onTriggered: portsProc.running = true }

    // ══ T-0340 · NYXUS SHIELD GUARDIAN (`nyxus-shieldd`, docs/SHIELD-DAEMON.md): live status and open alerts.
    // Non-blocking, unprivileged, argv-only (`allow --event <ID>` / `ack <ID>`). Never fakes "all clear" when stopped.
    property var guardian: ({})
    property bool guardianRead: false
    property bool guardianFailed: false
    property int guardianRound: 0
    property string guardianBusyId: ""
    property string guardianBusyAct: ""     // "allow" | "ack" | ""
    property string guardianErr: ""
    property string guardianMsg: ""
    readonly property bool guardianRunning: page.guardianRead && ((page.guardian.daemon || {}).running === true)
    readonly property var guardianAlerts: {
        if (!page.guardianRead) return [];
        var a = page.guardian.alerts;
        if (a && typeof a !== "string" && a.length !== undefined) return a;
        var o = page.guardian.open_alerts;
        return (o && typeof o !== "string" && o.length !== undefined) ? o : [];
    }
    readonly property int guardianCriticalCount: {
        if (!page.guardianRead) return 0;
        var c = page.guardian.counts || ({});
        if (c.critical !== undefined) return Number(c.critical);
        var n = 0;
        for (var i = 0; i < page.guardianAlerts.length; ++i)
            if (page.guardianAlerts[i] && page.guardianAlerts[i].severity === "critical") n++;
        return n;
    }
    readonly property var guardianWatchers: {
        var w = page.guardianRead ? (page.guardian.watchers || ({})) : ({});
        var order = ["ports", "persistence", "usb", "downloads"];
        var out = [];
        for (var i = 0; i < order.length; ++i) {
            var k = order[i];
            if (w[k] && typeof w[k] === "object") out.push({ id: k, data: w[k] });
        }
        return out;
    }
    readonly property int guardianBlindWatchers: {
        var n = 0;
        for (var i = 0; i < page.guardianWatchers.length; ++i)
            if (page.guardianWatchers[i].data.ok === false) n++;
        return n;
    }
    readonly property string guardianHeadline: {
        if (!page.guardianRead)
            return page.guardianFailed ? qsTr("The guardian is not running") : qsTr("Being read…");
        if (!page.guardianRunning)
            return qsTr("The guardian is not running");
        var h = String(page.guardian.headline || "").trim();
        if (h !== "") return h;
        return page.guardianAlerts.length === 0 ? qsTr("No open alerts")
             : page.plural(page.guardianAlerts.length, qsTr("1 open alert"), qsTr("%1 open alerts"));
    }
    readonly property string guardianSub: {
        if (!page.guardianRead)
            return page.guardianFailed
                ? qsTr("The guardian did not answer or is not installed. Live watching is not active.")
                : qsTr("Asking nyxus-shieldd for live status and open alerts");
        if (!page.guardianRunning) {
            if (page.guardianAlerts.length > 0)
                return qsTr("Live watching is stopped · %1 from an earlier look")
                    .arg(page.plural(page.guardianAlerts.length, qsTr("1 open alert"), qsTr("%1 open alerts")));
            return qsTr("Live watching is stopped. Start nyxus-shieldd to watch for new listeners, startup changes, USB devices and downloads.");
        }
        if (page.guardianAlerts.length === 0)
            return qsTr("No open alerts · watching listeners, startup files, USB devices and downloads");
        return page.plural(page.guardianAlerts.length, qsTr("1 open alert waiting for your decision"), qsTr("%1 open alerts waiting for your decision"));
    }
    function guardianWatcherLabel(k) {
        if (k === "ports") return qsTr("Open ports");
        if (k === "persistence") return qsTr("Startup files");
        if (k === "usb") return qsTr("USB devices");
        if (k === "downloads") return qsTr("Downloads");
        if (k === "guardian") return qsTr("Guardian");
        return String(k || "");
    }
    function guardianWatcherLine(k, w) {
        var name = page.guardianWatcherLabel(k);
        if (!w || typeof w !== "object") return name;
        if (w.enabled === false) return qsTr("%1 · disabled").arg(name);
        if (w.ok === false) {
            var why = String(w.note || "").trim();
            return why !== "" ? qsTr("%1 · could not check (%2)").arg(name).arg(why)
                              : qsTr("%1 · could not check").arg(name);
        }
        if (k === "downloads") {
            var looked = Number(w.looked || 0);
            var base = qsTr("%1 · %2 checked").arg(name).arg(looked);
            var av = String(w.clamav || "");
            return (av !== "" && av !== "off") ? qsTr("%1 · ClamAV %2").arg(base).arg(av) : base;
        }
        return qsTr("%1 · %2 known").arg(name).arg(Number(w.known || 0));
    }
    function guardianSeverityLabel(sev) {
        if (sev === "critical") return qsTr("Critical");
        if (sev === "warning") return qsTr("Warning");
        if (sev === "notice") return qsTr("Notice");
        return qsTr("Info");
    }
    function guardianSeverityTone(sev) {
        if (sev === "critical") return "hot";
        if (sev === "warning") return "warn";
        return "dim";
    }
    function guardianAlertMeta(a) {
        if (!a || typeof a !== "object") return "";
        var parts = [];
        var kind = String(a.kind || "");
        if (kind !== "") parts.push(page.guardianWatcherLabel(kind));
        var times = Number(a.times || 0);
        if (times > 1) parts.push(qsTr("seen %1 times").arg(times));
        if (a.away === true) parts.push(qsTr("while locked"));
        if (a.over !== undefined && a.over !== null && String(a.over) !== "") parts.push(qsTr("ended"));
        var ts = Number(a.ts || 0);
        if (ts > 0) parts.push(Qt.formatDateTime(new Date(ts * 1000), ("d MMM, " + Prefs.timeFmt)));
        return parts.join(" · ");
    }
    function refreshGuardian() {
        page.guardianRound++;
        guardianProc.running = false;
        guardianProc.round = page.readRound;
        guardianProc.gRound = page.guardianRound;
        guardianProc.begun = Date.now();
        guardianProc.gotOut = false;
        guardianProc.gotExit = false;
        guardianProc.exitCode = -1;
        guardianClock.restart();
        guardianProc.running = true;
    }
    function guardianAct(act, alertId) {
        var id = String(alertId || "").trim();
        if (id === "" || guardianActProc.running || page.guardianBusyId !== "") return;
        if (act !== "allow" && act !== "ack") return;
        page.guardianErr = "";
        page.guardianMsg = "";
        page.guardianBusyId = id;
        page.guardianBusyAct = act;
        guardianActProc.alertId = id;
        guardianActProc.action = act;
        guardianActProc.gotOut = false;
        guardianActProc.gotErr = false;
        guardianActProc.gotExit = false;
        guardianActProc.exitCode = -1;
        guardianActProc.settled = false;
        guardianActProc.command = act === "allow"
            ? ["env", page.execPath, "nyxus-shieldd", "allow", "--event", id]
            : ["env", page.execPath, "nyxus-shieldd", "ack", id];
        guardianActClock.restart();
        guardianActProc.running = true;
    }

    Process {
        id: guardianProc
        running: false
        property int round: -1
        property int gRound: -1
        property double begun: 0
        property bool gotOut: false
        property bool gotExit: false
        property int exitCode: -1
        command: ["env", page.execPath, "nyxus-shieldd", "status", "--json"]
        function finish() {
            if (guardianProc.round !== page.readRound || guardianProc.gRound !== page.guardianRound) return;
            if (guardianProc.gotExit && guardianProc.exitCode !== 0) {
                guardianClock.stop();
                page.guardian = ({});
                page.guardianRead = false;
                page.guardianFailed = true;
                return;
            }
            if (!guardianProc.gotOut || !guardianProc.gotExit) return;
            guardianClock.stop();
            var j = null;
            try { j = JSON.parse(String(guardianOut.text || "")); } catch (e) { j = null; }
            if (j && typeof j === "object" && Number(j.schema || 0) === 1) {
                page.guardian = j;
                page.guardianRead = true;
                page.guardianFailed = false;
            } else {
                page.guardian = ({});
                page.guardianRead = false;
                page.guardianFailed = true;
            }
        }
        stdout: StdioCollector {
            id: guardianOut
            onStreamFinished: {
                if (guardianProc.round !== page.readRound || guardianProc.gRound !== page.guardianRound) return;
                guardianProc.gotOut = true;
                guardianProc.finish();
            }
        }
        onExited: function (code) {
            if (guardianProc.round !== page.readRound || guardianProc.gRound !== page.guardianRound) return;
            guardianProc.gotExit = true;
            guardianProc.exitCode = code;
            guardianProc.finish();
        }
    }
    Timer {
        id: guardianClock
        interval: 8000
        onTriggered: {
            if (guardianProc.running) {
                guardianProc.running = false;
                if (!page.guardianRead) page.guardianFailed = true;
            }
        }
    }
    Process {
        id: guardianActProc
        running: false
        property string alertId: ""
        property string action: ""
        property bool gotOut: false
        property bool gotErr: false
        property bool gotExit: false
        property int exitCode: -1
        property bool settled: false
        function settle() {
            if (guardianActProc.settled || !guardianActProc.gotExit) return;
            if (guardianActProc.exitCode === 0 && !guardianActProc.gotOut) return;
            if (guardianActProc.exitCode !== 0 && !guardianActProc.gotErr) return;
            guardianActProc.settled = true;
            guardianActClock.stop();
            var act = guardianActProc.action;
            var errText = String(guardianActErr.text || "").trim().split("\n")[0].replace(/^nyxus-shieldd:\s*/, "");
            var outText = String(guardianActOut.text || "").trim().split("\n")[0];
            page.guardianBusyId = "";
            page.guardianBusyAct = "";
            guardianActProc.alertId = "";
            guardianActProc.action = "";
            if (guardianActProc.exitCode === 0) {
                page.guardianErr = "";
                page.guardianMsg = act === "allow"
                    ? qsTr("Marked as yours. The guardian will not report it again.")
                    : qsTr("Alert closed. Nothing was added to the allow list.");
            } else {
                page.guardianMsg = "";
                var detail = errText !== "" ? errText : (outText !== "" ? outText : String(guardianActProc.exitCode));
                page.guardianErr = act === "allow"
                    ? qsTr("Could not allow this alert: %1").arg(detail)
                    : qsTr("Could not close this alert: %1").arg(detail);
            }
            page.refreshGuardian();
        }
        stdout: StdioCollector {
            id: guardianActOut
            onStreamFinished: { guardianActProc.gotOut = true; guardianActProc.settle(); }
        }
        stderr: StdioCollector {
            id: guardianActErr
            onStreamFinished: { guardianActProc.gotErr = true; guardianActProc.settle(); }
        }
        onExited: function (code) {
            guardianActProc.gotExit = true;
            guardianActProc.exitCode = code;
            guardianActProc.settle();
        }
    }
    Timer {
        id: guardianActClock
        interval: 15000
        onTriggered: {
            if (!guardianActProc.settled && (guardianActProc.running || page.guardianBusyId !== "")) {
                guardianActProc.settled = true;
                guardianActProc.running = false;
                page.guardianBusyId = "";
                page.guardianBusyAct = "";
                guardianActProc.alertId = "";
                guardianActProc.action = "";
                page.guardianMsg = "";
                page.guardianErr = qsTr("The guardian did not answer in time.");
                page.refreshGuardian();
            }
        }
    }

    // T-0239 on this page too: a protection reading is never an answer from the
    // visit before. Every show starts a round; only that round's answers count, a
    // late one is thrown away; a reader that has not answered when the round's
    // clock runs out ends in "could not be read". History and the scan results
    // stand, with their time.
    property int readRound: 0
    function refresh() {
        page.readRound++;
        page.guardianRound++;
        page.posture = ({});
        page.postureFailed = false;
        page.shield = ({});
        page.openPorts = ({});
        page.guardian = ({});
        page.guardianRead = false;
        page.guardianFailed = false;
        guardianProc.gotOut = false;
        guardianProc.gotExit = false;
        guardianProc.exitCode = -1;
        guardianProc.gRound = page.guardianRound;
        roundClock.restart();
        guardianClock.restart();
        // only a run begun this round counts: a reader still on its way carries
        // the state of the visit before, so it is ended and started fresh
        var safety = [postureProc, shieldProc, portsProc, guardianProc];
        for (var i = 0; i < safety.length; ++i) {
            var p = safety[i];
            p.running = false;
            p.round = page.readRound;
            p.begun = Date.now();
            p.running = true;
        }
        hemeraProc.running = true;
        vaultProc.running = true;
        histProc.running = true;
        signinProc.running = true;
        pinProbe.running = true;
    }
    Timer {
        id: roundClock
        interval: 8000
        onTriggered: {
            if (!page.postureRead) { postureProc.running = false; page.postureFailed = true; }
            if (!page.shieldRead) shieldProc.running = false;
            if (page.openPorts.ok === undefined && page.openPorts.ports === undefined) portsProc.running = false;
            if (!page.guardianRead) { guardianProc.running = false; page.guardianFailed = true; }
        }
    }

    function applySecure(spec) {
        page.applySpec = spec;
        page.lastNote = "";
        // TRK-3435: pkexec resolves the program through the caller's PATH.
        secureApply.command = ["env", page.rootPath,
                               "/usr/bin/pkexec", "nyxus-secure", "apply"].concat(String(spec).split(" "));      // one ask for one change or several (the walk-through)
        secureApply.running = true;
    }

    function doVault(act, id) {
        page.vaultAction = act;
        page.vaultId = id;
        vaultDo.command = ["env", page.execPath,   // TRK-3435
                           "nyxus-hemera", "vault", act, id];
        vaultDo.running = true;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refresh();
    }

    Component.onCompleted: page.refresh()

    Process {
        id: postureProc
        running: false
        property int round: -1
        property double begun: 0
        // it says which round it was asked in, first, and "done" at the end: an answer that was cut off is no answer
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"\n'   // TRK-3435
          + 'emit() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'emit round "$1"\n'
          + 'if command -v nyxus-secure >/dev/null 2>&1; then\n'
          + '  nyxus-secure status 2>/dev/null | while IFS= read -r ln; do\n'
          + '    k=${ln%%=*}; v=${ln#*=}; emit "sec.$k" "$v"; done\n'
          + 'else emit sec.missing 1; fi\n'
          + 'emit fw.firewalld "$(systemctl is-active firewalld 2>/dev/null)"\n'
          + 'emit fw.ufw "$(systemctl is-active ufw 2>/dev/null)"\n'
          // audit D9: what the KERNEL says, not whether the service is switched on. aa-enabled is AppArmor's own answer
          // (it also sees AppArmor compiled in but shut out by the lsm= line); without it, the kernel's own file.
          + 'if command -v aa-enabled >/dev/null 2>&1; then\n'
          + '  if aa-enabled --quiet >/dev/null 2>&1; then emit aa.kernel Y; else emit aa.kernel N; fi\n'
          + 'else aa=/sys/module/apparmor/parameters/enabled\n'
          + '  if [ -r "$aa" ]; then emit aa.kernel "$(tr -d "\\n" < "$aa")"; else emit aa.kernel N; fi; fi\n'
          + 'emit defs.auto "$(systemctl is-enabled clamav-freshclam-once.timer 2>/dev/null)"\n'
          + 'if command -v snapper >/dev/null 2>&1; then\n'
          + '  out=$(snapper --no-headers -c root list --columns number,date 2>/dev/null) || out=""\n'
          + '  if [ -n "$out" ]; then\n'
          + '    emit snap.known 1\n'
          + '    last=$(printf "%s\\n" "$out" | grep -E -- "-" | tail -1)\n'
          + '    emit snap.latest "$last"\n'
          + '  else emit snap.known 0; emit snap.latest ""; fi\n'
          + 'else emit snap.known 0; emit snap.latest ""; fi\n'
          + 'up=$(grep -E "starting full system upgrade" /var/log/pacman.log 2>/dev/null | tail -1)\n'
          + 'emit upgrade.line "$up"\n'
          + 'if [ -d /sys/class/tpm/tpm0 ]; then emit tpm 1; else emit tpm 0; fi\n'
          + 'if [ -d /sys/firmware/efi ]; then emit efi 1; else emit efi 0; fi\n'
          + 'if disks=$(lsblk -o FSTYPE -n 2>/dev/null); then emit luks "$(printf "%s\\n" "$disks" | grep -c crypto_LUKS)"; else emit luks ""; fi\n'
          + 'if [ -r /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c ]; then\n'
          + '  sb=$(od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk "{print \\$NF}")\n'
          + '  emit sb "$sb"\n'
          + 'else emit sb ""; fi\n'
          + 'emit done 1\n',
            "posture", String(postureProc.round)]
        stdout: StdioCollector {
            onStreamFinished: {
                if (postureProc.round !== page.readRound) return;   // T-0239: not this round's answer
                var d = {
                    fw: "", aa: "off", dns: "off", mac: "off",
                    aaKernel: "N", defsAuto: "", snapKnown: "0", snapLatest: "",
                    upgradeDays: "", tpm: "0", efi: "0", luks: "", sb: "", fwRunning: false
                };
                var lines = String(this.text).split("\n");
                var round = "", whole = false;
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "round") round = v;
                    else if (k === "done") whole = true;
                    else if (k === "sec.firewall") d.fw = v;
                    else if (k === "sec.apparmor") d.aa = v;
                    else if (k === "sec.dns") d.dns = v;
                    else if (k === "sec.macrandom") d.mac = v;
                    else if (k === "aa.kernel") d.aaKernel = v.trim();
                    else if (k === "defs.auto") d.defsAuto = v.trim();
                    else if ((k === "fw.firewalld" || k === "fw.ufw") && v.trim() === "active") d.fwRunning = true;
                    else if (k === "snap.known") d.snapKnown = v;
                    else if (k === "snap.latest") d.snapLatest = v;
                    else if (k === "tpm") d.tpm = v;
                    else if (k === "efi") d.efi = v;
                    else if (k === "luks") d.luks = v;
                    else if (k === "sb") d.sb = v;
                    else if (k === "upgrade.line") {
                        var m = v.match(/^\[([^\]]+)\]/);
                        if (m) {
                            var ts = Date.parse(m[1].slice(0, 19));
                            if (!isNaN(ts))
                                d.upgradeDays = String(Math.max(0,
                                    Math.floor((Date.now() - ts) / 86400000)));
                        }
                    }
                }
                if (round !== "" && round !== String(page.readRound)) return;      // the run of the visit before, ended by this one
                // cut off, or without the word of nyxus-secure: then nobody knows whether the firewall is on
                if (!whole || d.fw === "") { page.postureFailed = true; return; }
                page.postureFailed = false;
                page.posture = d;
            }
        }
        onExited: function (code) {
            if (postureProc.round !== page.readRound) return;       // T-0239: not this round's end
            if (code !== 0 && !page.postureRead) page.postureFailed = true;
        }
    }

    Process {
        id: signinProc
        running: false
        command: ["sh", "-c",
            'emit() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'u=$(id -un 2>/dev/null)\n'
          // T-0050 (F-D3-13): what the page says about fingerprint must be true HERE. A finger
          // unlocks or signs in only when that PAM service, or a file it includes, asks the
          // fingerprint module. T-0056: the lock screen asks /etc/pam.d/nyxus-fingerprint (LockQuick.qml),
          // the fallback lock /etc/pam.d/hyprlock, the sign-in screen /etc/pam.d/greetd. All are
          // world-readable; a fresh image has the module in neither of the last two. `fp.quick` is the
          // answer for the lock screen; `fp.lock` and the notes below speak of the fallback one.
          + 'pamfp() {\n'
          + '  todo="$1"; seen=" "\n'
          + '  while [ -n "$todo" ]; do\n'
          + '    f=${todo%% *}; case "$todo" in *" "*) todo=${todo#* } ;; *) todo="" ;; esac\n'
          + '    case "$seen" in *" $f "*) continue ;; esac\n'
          + '    seen="$seen$f "\n'
          + '    [ -r "/etc/pam.d/$f" ] || continue\n'
          + '    grep -Eq "^[[:space:]]*-?auth[[:space:]].*pam_fprintd\\.so" "/etc/pam.d/$f" && return 0\n'
          + '    for inc in $(awk "(\\$1 ~ /^-?auth\\$/ && (\\$2 == \\"include\\" || \\$2 == \\"substack\\")) { print \\$3 } \\$1 == \\"@include\\" { print \\$2 }" "/etc/pam.d/$f" 2>/dev/null); do\n'
          + '      case "$inc" in */*) ;; *) todo="$todo${todo:+ }$inc" ;; esac\n'
          + '    done\n'
          + '  done\n'
          + '  return 1\n'
          + '}\n'
          + 'lk=0; si=0; pamfp hyprlock && lk=1; pamfp greetd && si=1\n'
          + 'emit fp.lock "$lk"; emit fp.signin "$si"\n'
          + 'pamfp nyxus-fingerprint && emit fp.quick 1\n'
          // A reader has to be proved: fprintd-list ends well AND names one ("found 1 devices", or a user's
          // fingers on a device). Every other answer (no tool, no devices, "Impossible to get devices", words
          // not known here) is no reader.
          + 'out=$(fprintd-list "$u" 2>&1); rc=$?\n'
          + 'if [ "$rc" -ne 0 ] || ! printf "%s\\n" "$out" | grep -Eq "^(found [1-9][0-9]* devices?|Fingerprints for user .+ on .+:|User .+ has no fingers enrolled for .+)[[:space:]]*$"; then\n'
          + '  emit fp noreader\n'
          + 'else\n'
          + '  if printf "%s" "$out" | grep -qE "^[[:space:]]*-[[:space:]]*#"; then\n'
          + '    n=$(printf "%s" "$out" | grep -cE "^[[:space:]]*-[[:space:]]*#")\n'
          + '    emit fp enrolled\n'
          + '    printf "%s\\n" "$out" | sed -nE "s/^[[:space:]]*-[[:space:]]*#[0-9]+:[[:space:]]*([a-z-]+).*/fp.finger\\t\\1/p"\n'
          + '    case "$lk$si" in\n'
          + '      11) emit fp.note "$n enrolled — used at sign-in and lock, not from this page" ;;\n'
          + '      10) emit fp.note "$n enrolled — unlocks the lock screen. Sign-in asks for your password." ;;\n'
          + '      01) emit fp.note "$n enrolled — used at sign-in. The lock screen asks for your password." ;;\n'
          + '      *)  emit fp.note "$n enrolled, but the lock screen and sign-in ask for your password only" ;;\n'
          + '    esac\n'
          + '  else\n'
          + '    emit fp empty; emit fp.note "Reader present, none enrolled. To save one, run fprintd-enroll in a terminal."\n'
          + '  fi\n'
          + 'fi\n'
          + 'if command -v howdy >/dev/null 2>&1; then\n'
          + '  emit howdy present\n'
          + 'else\n'
          + '  emit howdy missing\n'
          + 'fi\n'
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var fp = "";
                var howdy = "missing";
                var fpLock = false;
                var fpSignin = false;
                var saved = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "fp") fp = v;
                    else if (k === "fp.quick") fpLock = v === "1";
                    else if (k === "fp.finger") saved.push(v);
                    else if (k === "fp.signin") fpSignin = v === "1";
                    else if (k === "howdy") howdy = v;
                }
                page.fpState = fp;
                page.fingers = saved;
                page.fpLock = fpLock;
                page.fpSignin = fpSignin;
                page.howdyState = howdy;
            }
        }
    }

    Process {
        id: hemeraProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "status", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.hemeraPresent = true;
                    var vault = j.vault || {};
                    var last = j.last_scan || {};
                    var sdays = null;
                    var fin = last.finished;
                    if (typeof fin === "number" && fin > 0
                            && (last.result === "clean" || last.result === "partial"
                                || last.result === "findings"))
                        sdays = Math.max(0, Math.floor((Date.now() / 1000 - fin) / 86400));
                    page.hemera = {
                        awaiting: vault.awaiting_decision || 0,
                        scanner: !!j.scanner,
                        defs: (j.definitions || {}),
                        last: last,
                        scanDays: sdays
                    };
                } catch (e) {
                    page.hemeraPresent = false;
                    page.hemera = {};
                }
            }
        }
        onExited: function (code) {
            if (code !== 0) {
                page.hemeraPresent = false;
                page.hemera = {};
            }
        }
    }

    Process {
        id: vaultProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "vault", "list", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.vault = Array.isArray(j) ? j : [];
                } catch (e) {
                    page.vault = [];
                }
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.vault = [];
        }
    }

    Process {
        id: histProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "history", "--json", "--limit", "12"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.history = Array.isArray(j) ? j : [];
                } catch (e) {
                    page.history = [];
                }
            }
        }
        // an unreadable history is said by its own row (it was also a warning line above the page)
        onExited: function (code) { if (code !== 0) page.history = []; }
    }

    Process {
        id: secureApply
        running: false
        command: ["env", page.rootPath,   // TRK-3435
                  "/usr/bin/pkexec", "nyxus-secure", "apply", page.applySpec]
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Protection updated.")
                : qsTr("Could not change protection. It was cancelled or a tool is missing.");
            if (page.setupPending) page.setupApplied(code === 0);
            page.refresh();
        }
    }

    Process {
        id: scanProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "scan", "quick"]   // TRK-3435
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Quick scan finished. Findings, if any, wait in Quarantine.")
                : qsTr("Quick scan did not run. The scanner is missing, or has no virus definitions yet.");
            page.setupAfter = "later";
            page.refresh();
        }
    }

    Process {
        id: defsProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "defs", "update", "--consent", "--json"]   // TRK-3435
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Virus definitions updated.")
                : qsTr("The download did not finish. It needs your consent and is about 300 MB.");
            // the walk-through asked for "download, then scan": the scan follows a finished download
            if (code === 0 && page.setupAfter === "defs") scanProc.running = true;
            page.setupAfter = "later";
            page.refresh();
        }
    }

    // The daily download (audit D7): ClamAV's own timer, switched by one fixed root verb.
    Process {
        id: defsAutoProc
        property string want: "defs-auto-on"
        running: false
        command: ["env", page.rootPath, "/usr/bin/pkexec", "/usr/local/libexec/nyxus-hemera-helper", want]
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0 ? (want === "defs-auto-on" ? qsTr("Virus definitions are now updated every day.") : qsTr("Virus definitions are no longer updated by themselves."))
                : code === 126 || code === 127 ? qsTr("The password was cancelled or not accepted. Nothing was changed.")
                : qsTr("The daily update could not be changed.");
            page.refresh();
        }
    }

    Process {
        id: vaultDo
        running: false
        command: ["env", page.execPath,   // TRK-3435
                  "nyxus-hemera", "vault", page.vaultAction, page.vaultId]
        onExited: function (code) {
            page.lastOk = code === 0;
            if (code === 0) page.openVault = "";
            page.lastNote = code === 0 ? qsTr("Quarantine updated.") : qsTr("The quarantine action did not complete.");
            page.refresh();
        }
    }

    Process {
        id: lockNow
        running: false
        command: ["env", page.execPath, "nyxus-lock-guard"]   // TRK-3435
        onExited: function (code) {
            if (code !== 0) {
                page.lastOk = false;
                page.lastNote = qsTr("Could not lock (missing or refused).");
            }
        }
    }

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // The protection state decides the shield: security-high when (nearly) everything is on,
    // security-medium when half or more is, security-low below that. Until those drawings land a
    // name without art falls back to the plain house shield (SetDisc), never the green-check one.
    readonly property bool postureRead: page.posture.fw !== undefined
    readonly property string postureDisc: !page.postureRead ? "security-medium"
        : (page.ringStanding >= page.ringTotal - 1 ? "security-high"
           : (page.ringStanding >= Math.ceil(page.ringTotal / 2) ? "security-medium" : "security-low"))
    readonly property var ringOff: page.ringNames.filter(function (r) { return !page.ringOn[r.id]; })
                                                 .map(function (r) { return r.label.toLowerCase(); })
    readonly property bool fwOn: page.posture.fw === "on"
    // the Firewall page's one rule: set on with no firewall service running is "stopped", not on
    readonly property string fwState: !page.postureRead ? "checking"
        : (!page.fwOn ? "off" : (page.posture.fwRunning === true ? "on" : "stopped"))
    // audit D9: on = the kernel enforces it. Switched on (the service) with a kernel that does not is "waiting", never on.
    readonly property bool shieldOn: page.posture.aaKernel === "Y"
    readonly property bool shieldWaiting: !page.shieldOn && page.posture.aa === "on"
    // audit D7: old definitions miss new threats. Past a week that is said, and past a month the scanner counts as not ready.
    readonly property var defsDays: (page.hemera.defs || {}).days
    readonly property bool defsStale: page.defsPresent && typeof page.defsDays === "number" && page.defsDays > 7
    readonly property bool defsExpired: page.defsPresent && typeof page.defsDays === "number" && page.defsDays > 30
    readonly property bool defsAuto: page.posture.defsAuto === "enabled"
    property bool lastOk: true
    property string openVault: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    // ══ security-home-1212 · the front page: every protection at a glance, the fix beside it, and a walk-through ══
    property bool setupOpen: false
    property bool setupPending: false
    property string setupAfter: "later"        // what follows a finished walk-through: "scan" | "defs" (download, then scan) | "later"
    property string setupProblem: ""
    readonly property bool setupDone: SettingsStore.boolValue("security_setup_done", false)
    readonly property bool defsPresent: (page.hemera.defs || {}).present === true
    readonly property int lockMins: Math.round(Number(Prefs.lockSecs || 0) / 60)
    function busyOn(k) { return secureApply.running && (" " + page.applySpec).indexOf(" " + k + "=") >= 0; }

    // The tiles are built ONCE (this list never changes); what each one says comes from `tileData` and is re-bound in
    // place. A list that changed with every reading would tear all the tiles down and build them again each time.
    readonly property var areaIds: ({ net: ["firewall", "dns", "macrandom"], dev: ["apparmor", "disk", "secboot"],
                                      thr: ["scan", "quarantine", "defs"], keep: ["updates", "snapshots", "lock"] })
    // the four rows' captions, and each tile's `what` (what it is for): captions and prose, not controls to search by name
    readonly property var areaNames: ({ net: qsTr("Network"), dev: qsTr("This computer"), thr: qsTr("Threats"), keep: qsTr("Upkeep") })
    readonly property var tileData: {
        var d = page.posture, h = page.hemera, on = page.ringOn;
        var scanLine = !page.hemeraPresent ? qsTr("The scanner is not running")
            : !page.defsPresent ? qsTr("No virus definitions yet")
            : page.defsStale ? qsTr("Virus definitions are %1 days old").arg(page.defsDays)
            : typeof h.scanDays === "number" ? (h.scanDays === 0 ? qsTr("Scanned today") : h.scanDays === 1 ? qsTr("Scanned yesterday") : qsTr("Scanned %1 days ago").arg(h.scanDays))
            : qsTr("Never scanned");
        var upLine = d.upgradeDays === "" ? qsTr("Not known") : Number(d.upgradeDays) === 0 ? qsTr("Updated today")
            : Number(d.upgradeDays) === 1 ? qsTr("Updated yesterday") : qsTr("Updated %1 days ago").arg(d.upgradeDays);
        var net = [
            { id: "firewall", glyph: "shield", title: qsTr("Firewall"), what: qsTr("Blocks connections nobody asked for"),
              state: page.fwState === "on" ? "on" : page.fwState === "stopped" ? "attention" : "off",
              line: page.fwState === "on" ? qsTr("On") : page.fwState === "stopped" ? qsTr("Set on, but not running") : qsTr("Off"),
              link: page.fwState === "on" ? "firewall" : "", action: page.fwState === "on" ? "" : page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"),
              busy: page.busyOn("firewall"), run: "firewall=on" },
            { id: "dns", glyph: "globe", title: qsTr("Encrypted DNS"), what: qsTr("Hides which sites you look up"),
              state: d.dns === "on" ? "on" : "idle", line: d.dns === "on" ? qsTr("On") : qsTr("Off · optional"),
              link: "", action: d.dns === "on" ? "" : qsTr("Turn on"), busy: page.busyOn("dns"), run: "dns=on" },
            { id: "macrandom", glyph: "eye", title: qsTr("Address hiding"), what: qsTr("Networks cannot recognise this computer"),
              state: d.mac === "on" ? "on" : "idle", line: d.mac === "on" ? qsTr("On") : qsTr("Off · optional"),
              link: "", action: d.mac === "on" ? "" : qsTr("Turn on"), busy: page.busyOn("macrandom"), run: "macrandom=on" } ];
        var dev = [
            { id: "apparmor", glyph: "lock", title: qsTr("System Shield"), what: qsTr("Limits programs that come with a profile"),
              state: page.shieldOn ? "on" : page.shieldWaiting ? "attention" : "off",
              line: page.shieldOn ? qsTr("On") : page.shieldWaiting ? qsTr("Not active in the kernel") : qsTr("Off"),
              link: "", action: page.shieldOn ? "" : page.shieldWaiting ? qsTr("Repair") : qsTr("Turn on"), busy: page.busyOn("apparmor"), run: "apparmor=on" },
            { id: "disk", glyph: "key", title: qsTr("Disk encryption"), what: qsTr("Unreadable without your key if the computer is taken"),
              state: page.diskEncrypted ? "on" : "idle", line: !page.diskRead ? qsTr("Not read") : page.diskEncrypted ? qsTr("Encrypted") : qsTr("Not encrypted · chosen when installing"),
              link: "", action: "", busy: false, run: "" },
            { id: "secboot", glyph: "shieldok", title: qsTr("Secure Boot"), what: qsTr("Only signed systems may start this computer"),
              state: d.sb === "1" ? "on" : "idle", line: d.sb === "1" ? qsTr("On") : d.sb === "0" ? qsTr("Off") : qsTr("Not reported"),
              link: "secboot", action: "", busy: false, run: "" } ];
        var thr = [
            { id: "scan", glyph: "search", title: qsTr("Virus scan"), what: qsTr("Looks through downloads and temporary files"),
              state: !page.hemeraPresent ? "idle" : on.scan ? "on" : "attention", line: scanLine,
              link: "", action: !page.hemeraPresent || on.scan || !page.defsPresent ? "" : qsTr("Scan now"),
              busy: scanProc.running || defsProc.running, busyText: scanProc.running ? qsTr("Scanning…") : qsTr("Downloading…"), run: page.defsPresent ? "scan" : "defs" },
            { id: "quarantine", glyph: "box", title: qsTr("Quarantine"), what: qsTr("Where found files are held until you decide"),
              state: !page.hemeraPresent ? "idle" : Number(h.awaiting || 0) === 0 ? "on" : "attention",
              line: !page.hemeraPresent ? qsTr("The scanner is not running") : Number(h.awaiting || 0) === 0 ? qsTr("Empty") : qsTr("%1 waiting for you").arg(h.awaiting),
              link: "", action: "", busy: false, run: "" },
            { id: "defs", glyph: "dl", title: qsTr("Virus definitions"), what: qsTr("What the scanner knows to look for"),
              state: !page.hemeraPresent ? "idle" : page.defsPresent && !page.defsStale ? "on" : "attention",
              line: !page.hemeraPresent ? qsTr("The scanner is not running") : !page.defsPresent ? qsTr("None yet · about 300 MB")
                  : page.defsExpired ? qsTr("Not active · %1 days old").arg(page.defsDays) : page.defsStale ? qsTr("%1 days old").arg(page.defsDays) : qsTr("Up to date"),
              link: "", action: !page.hemeraPresent ? "" : !page.defsPresent ? qsTr("Download") : page.defsStale ? qsTr("Update") : "", busy: defsProc.running, run: "defs" } ];
        var keep = [
            { id: "updates", glyph: "dl", title: qsTr("Updates"), what: qsTr("Security fixes arrive with them"),
              state: d.upgradeDays === "" ? "idle" : on.updates ? "on" : "attention", line: upLine, link: "updates", action: "", busy: false, run: "" },
            { id: "snapshots", glyph: "refresh", title: qsTr("Restore points"), what: qsTr("A way back when an update goes wrong"),
              state: d.snapKnown !== "1" ? "idle" : on.snapshots ? "on" : "attention",
              line: d.snapKnown !== "1" ? qsTr("Not readable from here") : d.snapLatest !== "" ? qsTr("Ready") : qsTr("None yet"), link: "backup", action: "", busy: false, run: "" },
            { id: "lock", glyph: "moon", title: qsTr("Screen lock"), what: qsTr("Stops someone at the keyboard"),
              state: page.lockMins > 0 ? "on" : "idle",
              line: page.lockMins > 0 ? page.plural(page.lockMins, qsTr("Locks after 1 minute"), qsTr("Locks after %1 minutes")) : qsTr("Does not lock by itself"),
              link: "idle", action: "", busy: false, run: "" } ];
        var out = {};
        var dark = page.postureFailed && !page.postureRead;
        [net, dev, thr, keep].forEach(function (l) { l.forEach(function (t) {
            if (dark && t.id !== "lock") {
                t.state = "idle"; t.line = qsTr("Not read"); t.action = ""; t.link = ""; t.run = "";
            }
            out[t.id] = t;
        }); });
        return out;
    }
    readonly property string turnOn: qsTr("Turn on")
    // what the hero asks you to look at: the shield's layers when it was read (an exposed one before a warning), else the page's own six
    readonly property string lookAt: page.shieldRead && page.warnLayers + page.exposedLayers > 0
        ? page.layerNames(page.exposedLayers > 0 ? "EXPOSED" : "WARN") : page.ringOff.join(", ")
    readonly property string shieldCount: qsTr("%1 of %2 layers stand").arg(page.layerIds.length - page.warnLayers - page.exposedLayers).arg(page.layerIds.length)
    readonly property string shieldTitle: String(page.shield.headline || "") !== "" ? String(page.shield.headline) : page.shieldCount
    function runFix(run) {
        if (run === "scan") scanProc.running = true;
        else if (run === "defs") defsProc.running = true;
        else if (run !== "") page.applySecure(run);
    }

    readonly property var setupSteps: {
        var s = [
            { id: "firewall", glyph: "shield", kind: "switch", title: qsTr("Firewall"), now: page.fwState === "on", rec: true,
              why: qsTr("Other computers on a network can try to connect to yours. The firewall refuses the ones nobody asked for, at home and on any Wi-Fi you join."),
              onLine: qsTr("Uninvited connections are refused"), offLine: qsTr("Anything on the network may connect") },
            { id: "apparmor", glyph: "lock", kind: "switch", title: qsTr("System Shield"), now: page.shieldOn, rec: true,
              why: qsTr("The kernel holds a program to the profile it comes with. Most apps come without one yet, and those are not limited."),
              onLine: qsTr("Programs with a profile are limited"), offLine: qsTr("No program is limited") },
            { id: "dns", glyph: "globe", kind: "switch", optional: true, title: qsTr("Encrypted DNS"), now: page.posture.dns === "on", rec: true,
              why: qsTr("Before a site opens, your computer asks where it lives. Anyone on the network can normally read that question. Encrypting it keeps the list of sites you visit to yourself."),
              onLine: qsTr("Lookups are hidden from the network"), offLine: qsTr("The network can see which sites you look up") },
            { id: "macrandom", glyph: "eye", kind: "switch", optional: true, title: qsTr("Address hiding"), now: page.posture.mac === "on", rec: true,
              why: qsTr("Every Wi-Fi card has a fixed address that shops, airports and cafes can use to recognise you on each visit. Hiding it shows every network a different one. A home router may list this computer as a new device once."),
              onLine: qsTr("Each network sees a different address"), offLine: qsTr("Networks can recognise this computer") } ];
        if (page.hemeraPresent)
            s.push({ id: "scan", glyph: "search", kind: "pick", title: qsTr("Virus scan"), def: page.defsPresent ? "scan" : "later",
                     why: qsTr("The scanner looks through Downloads, the Desktop and temporary files for known bad files. Anything it finds is held in Quarantine until you decide."),
                     options: page.defsPresent
                         ? [ { value: "scan", label: qsTr("Scan when I finish"), more: qsTr("A quick scan, no password needed") },
                             { value: "later", label: qsTr("Not now"), more: qsTr("The weekly check still runs on its own") } ]
                         : [ { value: "defs", label: qsTr("Download virus definitions, then scan"), more: qsTr("About 300 MB, once") },
                             { value: "later", label: qsTr("Not now"), more: qsTr("A scan cannot find anything without them") } ] });
        s.push({ id: "lock", glyph: "moon", kind: "info", title: qsTr("Screen lock"),
                 why: qsTr("A locked screen is what stops someone who is at your keyboard. Nothing is changed in this step."),
                 lines: [ page.lockMins > 0 ? page.plural(page.lockMins, qsTr("The screen locks by itself after 1 minute"), qsTr("The screen locks by itself after %1 minutes"))
                                            : qsTr("The screen does not lock by itself right now"),
                          qsTr("Super+L locks it at once"),
                          page.fpState === "enrolled" && page.fpLock ? qsTr("A saved fingerprint unlocks it, or your password") : qsTr("Your password unlocks it") ],
                 link: "idle", linkText: qsTr("Open Keep awake") });
        return s;
    }
    function finishSetup(p) {
        var now = { firewall: page.fwState === "on", apparmor: page.shieldOn, dns: page.posture.dns === "on", macrandom: page.posture.mac === "on" };
        var specs = [];
        for (var k in now)
            if (p[k] !== undefined && p[k] !== now[k]) specs.push(k + "=" + (p[k] ? "on" : "off"));
        page.setupAfter = p.scan !== undefined ? String(p.scan) : "later";
        page.setupProblem = "";
        if (specs.length > 0) {
            console.log("Security set-up: asking for " + specs.join(" ") + " · then " + page.setupAfter);
            page.setupPending = true;
            page.applySecure(specs.join(" "));
        } else {
            console.log("Security set-up: no protection change · then " + page.setupAfter);
            page.setupApplied(true);
        }
    }
    function setupApplied(ok) {
        page.setupPending = false;
        if (!ok) { page.setupProblem = page.lastNote; return; }
        SettingsStore.setValue("security_setup_done", true);
        page.setupOpen = false;
        if (page.setupAfter === "defs") defsProc.running = true;          // a finished download starts the scan
        else if (page.setupAfter === "scan") scanProc.running = true;
        else { page.lastOk = true; page.lastNote = qsTr("Protection is set up."); }
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "shield"; artState: ({ m: page.ringTotal, n: page.postureRead ? page.ringStanding : 0, wait: !page.postureRead })
            artItem: page.shieldRead ? scoreRing : null
            // the helper's own headline: what is exposed first, then what to look at; the line under it counts
            title: page.shieldRead ? (page.exposedLayers + page.warnLayers === 0 ? qsTr("Every layer of protection stands") : page.shieldTitle) : !page.postureRead ? (page.postureFailed ? qsTr("The protection could not be read") : qsTr("Reading this computer's protection")) : page.ringStanding === page.ringTotal ? qsTr("Everything is on") : qsTr("%1 of %2 are on").arg(page.ringStanding).arg(page.ringTotal)
            status: !page.shieldRead && !page.postureRead ? (page.postureFailed ? qsTr("Not read") : qsTr("Reading")) : (page.shieldRead ? page.exposedLayers + page.warnLayers === 0 : page.ringStanding === page.ringTotal) && !page.defsStale ? qsTr("Protected") : qsTr("Needs attention")
            statusTone: page.shieldRead ? (page.exposedLayers > 0 ? "hot" : "ok") : !page.postureRead ? (page.postureFailed ? "hot" : "dim") : page.ringStanding === page.ringTotal ? "ok" : "hot"
            sub: page.shieldRead && page.exposedLayers + page.warnLayers > 0 && page.shieldTitle !== page.shieldCount ? page.shieldCount : !page.shieldRead && !page.postureRead ? (page.postureFailed ? qsTr("The reader did not answer; nothing below is a report right now") : qsTr("Firewall, System Shield, restore points, updates, scan and quarantine")) : page.lookAt === "" ? qsTr("Firewall, System Shield, restore points, updates, a recent scan and an empty quarantine") : qsTr("Look at: %1").arg(page.lookAt)
            reads: !page.postureRead ? [] : [
                { label: qsTr("Firewall"), value: page.fwState === "on" ? qsTr("On") : page.fwState === "stopped" ? qsTr("Stopped") : qsTr("Off"), hot: page.fwState !== "on", note: page.fwState === "on" ? qsTr("blocking what is uninvited") : page.fwState === "stopped" ? qsTr("set on, but not running") : qsTr("anyone may knock"), go: function () { Bus.openSettings("firewall"); } },
                { label: qsTr("Disk"), value: !page.diskRead ? "" : page.diskEncrypted ? qsTr("Encrypted") : qsTr("Open"), note: !page.diskRead ? qsTr("could not be read") : page.diskEncrypted ? qsTr("unreadable without the key") : qsTr("chosen when installing") },
                { label: qsTr("Secure Boot"), value: page.posture.sb === "1" ? qsTr("On") : page.posture.sb === "0" ? qsTr("Off") : "", note: page.posture.sb === "1" ? qsTr("only signed systems start") : page.posture.sb === "0" ? qsTr("any system can start") : qsTr("not reported"), go: function () { Bus.openSettings("secboot"); } },
                { label: qsTr("Last scan"), value: typeof page.hemera.scanDays === "number" ? (page.hemera.scanDays === 0 ? qsTr("Today") : String(page.hemera.scanDays)) : "", unit: typeof page.hemera.scanDays === "number" && page.hemera.scanDays > 0 ? (page.hemera.scanDays === 1 ? qsTr("day ago") : qsTr("days ago")) : "", note: !page.hemeraPresent ? qsTr("The scanner is not running") : typeof page.hemera.scanDays === "number" ? (Number(page.hemera.awaiting || 0) > 0 ? qsTr("%1 waiting for you").arg(page.hemera.awaiting) : qsTr("nothing waiting")) : qsTr("No finished scan yet") } ]
            problem: page.lastNote !== "" && !page.lastOk && !page.setupOpen ? page.lastNote : ""      // the walk-through says its own
            note: page.lastNote !== "" && page.lastOk ? page.lastNote : ""
            SetButton { visible: page.postureFailed && !page.postureRead; primary: true; icon: "refresh"
                        text: qsTr("Try again"); busy: postureProc.running; onClicked: postureProc.running = true }
            SetButton { visible: page.postureRead && !page.setupOpen; primary: !page.setupDone; icon: "shield"
                        text: page.setupDone ? qsTr("Run set-up again") : qsTr("Set up protection"); onClicked: page.setupOpen = true }
            SetButton { visible: page.hemeraPresent; text: qsTr("Scan now"); icon: "search"; busy: scanProc.running; busyText: qsTr("Scanning…"); onClicked: scanProc.running = true }
            SetButton { text: qsTr("Firewall"); icon: "shield"; onClicked: Bus.openSettings("firewall") }
            SetButton { text: qsTr("Privacy"); icon: "eye"; onClicked: Bus.openSettings("privacy") }
        }
    }
    // the score, drawn as a ring that fills to it; what is wrong is told by the ring's own warning colour
    Component {
        id: scoreRing
        Item {
            id: sr
            property real shown: 0
            Component.onCompleted: sr.shown = Qt.binding(function () { return Number(page.shield.score || 0); })
            Behavior on shown { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durCeremony; easing.type: Easing.OutCubic } }
            Accessible.role: Accessible.StaticText
            Accessible.name: Number(page.shield.score || 0) + " / 100, " + String(page.shield.grade || "")
            SetRing {
                anchors.centerIn: parent
                size: Math.min(sr.width, sr.height) >= 128 ? 128 : 96
                frac: sr.shown / 100
                hot: page.exposedLayers > 0
                value: String(Math.round(sr.shown))
                unit: String(page.shield.grade || "")
            }
        }
    }
    // the walk-through, in place of the tiles while it is open
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && page.setupOpen; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Set up protection"); bare: true
            SetSecuritySetup {
                steps: page.setupSteps
                busy: secureApply.running
                problem: page.setupProblem
                onFinished: function (p) { page.finishSetup(p); }
                onClosed: { page.setupOpen = false; page.setupProblem = ""; }
                onLinked: function (key) { Bus.openSettings(key); }
            }
        }
    }
    // ══ T-0340 · LIVE GUARDIAN (`nyxus-shieldd`): status, watchers, and open alerts with This is mine / Seen ══
    SetCard {
        id: guardianCard
        objectName: "guardian-card"
        visible: !page.setupOpen
        heading: qsTr("Guardian")
        tone: page.tone
        bare: Theme.mxBleed
        summary: !page.guardianRead && !page.guardianFailed ? ""
               : !page.guardianRunning ? (page.guardianAlerts.length > 0
                     ? page.plural(page.guardianAlerts.length, qsTr("1 open · stopped"), qsTr("%1 open · stopped"))
                     : qsTr("Not running"))
               : page.guardianAlerts.length > 0 ? page.plural(page.guardianAlerts.length, qsTr("1 open"), qsTr("%1 open"))
               : page.guardianBlindWatchers > 0 ? qsTr("Check watchers")
               : qsTr("Running")
        summaryTone: !page.guardianRunning ? (page.guardianAlerts.length > 0 ? "warn" : "dim")
                   : page.guardianCriticalCount > 0 ? "hot"
                   : (page.guardianAlerts.length > 0 || page.guardianBlindWatchers > 0) ? "warn"
                   : "ok"
        note: qsTr("Watches for new listening programs, startup changes, new USB devices and suspicious downloads. It never deletes, blocks or changes anything by itself.")

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s5
            Layout.rightMargin: Theme.s5
            Layout.topMargin: Theme.s4
            Layout.bottomMargin: Theme.s5
            spacing: Theme.s4

            RowLayout {
                objectName: "guardian-head"
                Layout.fillWidth: true
                spacing: Theme.s4
                SetDisc {
                    size: 32
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32
                    Layout.alignment: Qt.AlignTop
                    glyph: !page.guardianRunning ? "shield" : (page.guardianAlerts.length > 0 ? "warn" : "shieldok")
                    opacity: page.guardianRunning ? 1 : 0.65
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s1
                    Text {
                        objectName: "guardian-headline"
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: page.guardianHeadline
                        color: Theme.swText
                        font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                        renderType: Theme.textCrisp
                    }
                    Text {
                        objectName: "guardian-sub"
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: page.guardianSub
                        color: Theme.swLabel
                        font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                        wrapMode: Text.WordWrap
                        renderType: Theme.textCrisp
                    }
                }
                SetButton {
                    objectName: "guardian-refresh"
                    icon: "refresh"
                    small: true
                    tip: qsTr("Refresh")
                    busy: guardianProc.running
                    busyText: ""
                    doneText: ""
                    onClicked: page.refreshGuardian()
                }
            }

            Flow {
                objectName: "guardian-watchers"
                visible: page.guardianRead && page.guardianWatchers.length > 0
                Layout.fillWidth: true
                spacing: Theme.s4
                Repeater {
                    model: page.guardianWatchers
                    delegate: Row {
                        id: gw
                        required property var modelData
                        spacing: Theme.s2
                        MbDot {
                            anchors.verticalCenter: parent.verticalCenter
                            hollow: gw.modelData.data.enabled === false || !page.guardianRunning
                            tone: gw.modelData.data.ok === false ? "bad" : (Number(gw.modelData.data.open || 0) > 0 ? "hot" : "live")
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: page.guardianWatcherLine(String(gw.modelData.id), gw.modelData.data)
                            color: gw.modelData.data.ok === false ? Theme.swText : Theme.swLabel
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            renderType: Theme.textCrisp
                        }
                    }
                }
            }

            ColumnLayout {
                visible: page.guardianRead && (page.guardian.settings_notes || []).length > 0
                Layout.fillWidth: true
                spacing: Theme.s1
                Repeater {
                    model: page.guardianRead ? (page.guardian.settings_notes || []) : []
                    delegate: RowLayout {
                        id: gn
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        MbDot { Layout.alignment: Qt.AlignVCenter; tone: "hot" }
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: String(gn.modelData || "")
                            color: Theme.swLabel
                            font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                            renderType: Theme.textCrisp
                        }
                    }
                }
            }

            RowLayout {
                objectName: "guardian-feedback"
                visible: page.guardianErr !== "" || page.guardianMsg !== ""
                Layout.fillWidth: true
                spacing: Theme.s3
                MbDot { Layout.alignment: Qt.AlignVCenter; tone: page.guardianErr !== "" ? "bad" : "live" }
                Text {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: page.guardianErr !== "" ? page.guardianErr : page.guardianMsg
                    color: page.guardianErr !== "" ? Theme.swWarn : Theme.swBody
                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                    wrapMode: Text.WordWrap
                    renderType: Theme.textCrisp
                    Accessible.role: page.guardianErr !== "" ? Accessible.AlertMessage : Accessible.StaticText
                    Accessible.name: text
                }
            }

            ColumnLayout {
                objectName: "guardian-alerts"
                visible: page.guardianAlerts.length > 0
                Layout.fillWidth: true
                spacing: Theme.s4
                Repeater {
                    model: page.guardianAlerts
                    delegate: Item {
                        id: ga
                        required property var modelData
                        readonly property string aid: String(ga.modelData.id || "")
                        readonly property string sev: String(ga.modelData.severity || "notice")
                        readonly property string kind: String(ga.modelData.kind || "")
                        readonly property var steps: {
                            var f = ga.modelData ? (ga.modelData.fix !== undefined ? ga.modelData.fix : ga.modelData.steps) : null;
                            return (f && typeof f !== "string" && f.length !== undefined) ? f : [];
                        }
                        readonly property bool canAllow: ga.aid !== "" && ga.kind !== "guardian" && ga.modelData.allow !== ""
                        readonly property bool busyHere: page.guardianBusyId !== "" && page.guardianBusyId === ga.aid
                        objectName: "guardian-alert-" + ga.aid
                        Layout.fillWidth: true
                        implicitHeight: gaCol.implicitHeight + 2 * Theme.s4

                        MbPool {
                            visible: Theme.mxBleed
                            anchors.fill: parent
                            kind: "tile"
                            radius: Theme.r1
                            feather: Theme.mbRow
                            wear: false
                        }
                        Rectangle {
                            visible: !Theme.mxBleed
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            height: 1
                            color: page.iceHair
                        }

                        ColumnLayout {
                            id: gaCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s4 }
                            spacing: Theme.s3

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                SetChip {
                                    text: page.guardianSeverityLabel(ga.sev)
                                    tone: page.guardianSeverityTone(ga.sev)
                                }
                                Text {
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: page.guardianAlertMeta(ga.modelData)
                                    color: Theme.swLabel
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                    elide: Text.ElideRight
                                    renderType: Theme.textCrisp
                                }
                            }

                            Text {
                                objectName: "guardian-alert-title"
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(ga.modelData.title || "")
                                color: Theme.swText
                                font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                wrapMode: Text.WordWrap
                                renderType: Theme.textCrisp
                            }

                            Text {
                                objectName: "guardian-alert-text"
                                visible: text !== ""
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: String(ga.modelData.text || ga.modelData.summary || "")
                                color: Theme.swBody
                                font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                wrapMode: Text.WordWrap
                                renderType: Theme.textCrisp
                            }

                            ColumnLayout {
                                objectName: "guardian-alert-steps"
                                visible: ga.steps.length > 0
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Repeater {
                                    model: ga.steps
                                    delegate: RowLayout {
                                        id: gs
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        Text {
                                            Layout.alignment: Qt.AlignTop
                                            Layout.topMargin: Theme.s1
                                            textFormat: Text.PlainText
                                            text: String(gs.index + 1) + "."
                                            color: Theme.swLabel
                                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                                            renderType: Theme.textCrisp
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: String(gs.modelData || "")
                                            color: Theme.swBody
                                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                            wrapMode: Text.WordWrap
                                            renderType: Theme.textCrisp
                                        }
                                        SetButton {
                                            icon: "copy"
                                            small: true
                                            ghost: true
                                            tipEnd: true
                                            onClicked: page.copyText(String(gs.modelData || ""))
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s1
                                spacing: Theme.s4
                                SetButton {
                                    objectName: "guardian-allow-" + ga.aid
                                    visible: ga.canAllow
                                    icon: "check"
                                    text: qsTr("This is mine")
                                    tone: page.tone
                                    enabled: page.guardianBusyId === ""
                                    busy: ga.busyHere && page.guardianBusyAct === "allow"
                                    busyText: qsTr("Allowing…")
                                    onClicked: page.guardianAct("allow", ga.aid)
                                }
                                SetButton {
                                    objectName: "guardian-ack-" + ga.aid
                                    visible: ga.aid !== ""
                                    text: qsTr("Seen")
                                    tone: page.tone
                                    enabled: page.guardianBusyId === ""
                                    busy: ga.busyHere && page.guardianBusyAct === "ack"
                                    busyText: qsTr("Closing…")
                                    onClicked: page.guardianAct("ack", ga.aid)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    // the twelve layers: each says what it found; a click opens why it matters, the evidence and the exact steps under
    // its own row
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && page.shieldRead && !page.setupOpen; visible: active
        sourceComponent: SetCard {
            heading: page.layersName; bare: true
            summary: page.layersWith("HARDENED") + " / " + page.layerIds.length
            summaryTone: page.exposedLayers + page.warnLayers === 0 ? "ok" : "warn"
            GridLayout {
                id: lg
                Layout.fillWidth: true
                readonly property int cols: Theme.typeScale >= 1.5 ? 1 : lg.width >= 840 ? 3 : lg.width >= 480 ? 2 : 1
                readonly property int openAt: page.layerIds.indexOf(page.layerOpen)
                columns: lg.cols; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater {
                    model: page.layerIds
                    delegate: Item {
                        id: lt
                        required property var modelData
                        required property int index
                        readonly property var d: page.layerData[String(lt.modelData)] || ({})
                        readonly property bool open: page.layerOpen === String(lt.modelData)
                        function toggle() { page.layerOpen = lt.open ? "" : String(lt.modelData); }
                        objectName: "layer-" + lt.modelData
                        Layout.row: 2 * Math.floor(lt.index / lg.cols); Layout.column: lt.index % lg.cols
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.fillHeight: true
                        implicitHeight: Math.max(64, lw.implicitHeight + 24)
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: (lt.d.title || "") + ", " + (lt.d.status || "") + ", " + (lt.d.summary || "")
                        Accessible.onPressAction: lt.toggle()
                        Keys.onReturnPressed: lt.toggle()
                        Keys.onEnterPressed: lt.toggle()
                        Keys.onSpacePressed: lt.toggle()
                        MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r1 + 2; feather: Theme.mbRow; wear: false; hover: lh.hovered || lt.open; pressed: lp.pressed; focused: lt.activeFocus }
                        HoverHandler { id: lh; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: lp; onTapped: lt.toggle() }
                        SetDisc { x: 12; y: 14; width: 32; height: 32; size: 32; glyph: lt.d.glyph || "shield"; opacity: lt.d.status === "HARDENED" ? 1 : 0.7 }
                        ColumnLayout {
                            id: lw
                            x: 56; y: 12; width: lt.width - x - 12; spacing: Theme.s2
                            RowLayout { Layout.fillWidth: true; spacing: Theme.s3
                                MbT { Layout.fillWidth: true; px: 13; tone: 0; font.weight: Font.DemiBold; text: lt.d.title || ""; elide: Text.ElideRight }
                                Row { SetChip { text: lt.d.status || ""; tone: page.layerTone(lt.d.status) } } }
                            MbT { Layout.fillWidth: true; px: 11.5; tone: 2; text: lt.d.summary || ""; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight }
                        }
                    }
                }
                // the open layer's details, across the grid, right under the row it was opened from
                ColumnLayout {
                    id: ld
                    objectName: "layer-detail"
                    readonly property var d: page.layerData[page.layerOpen] || ({})
                    readonly property bool canFix: page.layerFixes.indexOf(String(ld.d.action || "")) >= 0
                    visible: lg.openAt >= 0
                    Layout.row: 2 * Math.floor(Math.max(0, lg.openAt) / lg.cols) + 1; Layout.column: 0; Layout.columnSpan: lg.cols
                    Layout.fillWidth: true; Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s5; Layout.bottomMargin: Theme.s4
                    spacing: Theme.s4
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: page.iceHair }
                    MbT { Layout.fillWidth: true; px: 13; tone: 0; text: ld.d.why || ""; wrapMode: Text.WordWrap }
                    Repeater {
                        model: ld.d.evidence || []
                        delegate: RowLayout {
                            id: ev
                            required property var modelData
                            Layout.fillWidth: true; spacing: Theme.s4
                            MbDot { hollow: ev.modelData.ok === null || ev.modelData.ok === undefined; tone: ev.modelData.ok === false ? "bad" : "live"; Layout.alignment: Qt.AlignVCenter }
                            MbT { Layout.preferredWidth: Math.min(220, ld.width * 0.34); px: 11.5; tone: 2; text: String(ev.modelData.label); elide: Text.ElideRight }
                            MbT { Layout.fillWidth: true; px: 11.5; tone: 1; text: String(ev.modelData.value); wrapMode: Text.Wrap }
                        }
                    }
                    Repeater {
                        model: ld.d.fix || []
                        delegate: RowLayout {
                            id: fx
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true; spacing: Theme.s4
                            MbT { Layout.alignment: Qt.AlignTop; Layout.topMargin: Theme.s3; px: 13; tone: 0; font.weight: Font.DemiBold; text: String(fx.index + 1) }
                            MbT { Layout.fillWidth: true; px: 13; tone: 1; text: String(fx.modelData); wrapMode: Text.Wrap }
                            SetButton { icon: "copy"; small: true; ghost: true; tipEnd: true; onClicked: page.copyText(fx.modelData) }
                        }
                    }
                    RowLayout {
                        visible: ld.canFix || (ld.d.settings || "") !== ""
                        spacing: Theme.s4
                        SetButton { visible: ld.canFix; primary: true; text: page.turnOn; busy: secureApply.running; onClicked: page.fixLayer(String(ld.d.action)) }
                        SetButton { visible: (ld.d.settings || "") !== ""; icon: "gear"; onClicked: Bus.openSettings(String(ld.d.settings)) }
                    }
                }
            }
        }
    }
    // what listens on this computer, and who can reach it: closed it is one line, open it is the live list
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && Number(page.openPorts.schema || 0) === 1 && !page.setupOpen; visible: active
        sourceComponent: SetCard {
            id: pc
            readonly property var counts: page.openPorts.counts || ({})
            readonly property var shownPorts: (page.openPorts.sockets || []).filter(function (s) { return page.portsAll || s["class"] !== "LOOPBACK_SAFE"; })
            heading: page.areaNames.net; bare: true
            Item {
                id: ph
                objectName: "ports-head"
                function toggle() { page.portsOpen = !page.portsOpen; if (page.portsOpen) portsProc.running = true; }
                Layout.fillWidth: true
                implicitHeight: Math.max(56, phr.implicitHeight + 24)
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: String(page.openPorts.headline || "")
                Accessible.onPressAction: ph.toggle()
                Keys.onReturnPressed: ph.toggle()
                Keys.onEnterPressed: ph.toggle()
                Keys.onSpacePressed: ph.toggle()
                MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r1 + 2; feather: Theme.mbRow; wear: false; hover: phh.hovered; pressed: pht.pressed; focused: ph.activeFocus }
                HoverHandler { id: phh; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: pht; onTapped: ph.toggle() }
                RowLayout {
                    id: phr
                    x: 12; width: ph.width - 24; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s5
                    SetDisc { size: 32; Layout.preferredWidth: 32; Layout.preferredHeight: 32; glyph: "globe" }
                    MbT { Layout.fillWidth: true; px: 13; tone: 0; font.weight: Font.DemiBold; text: String(page.openPorts.headline || ""); wrapMode: Text.WordWrap }
                    Row { SetChip { text: "LAN EXPOSED " + Number(pc.counts.exposed || 0); tone: Number(pc.counts.unexpected || 0) > 0 ? "hot" : Number(pc.counts.exposed || 0) > 0 ? "warn" : "ok" } }
                    Row { SetChip { text: "LOOPBACK SAFE " + Number(pc.counts.loopback || 0); tone: "ok" } }
                    NyxIcon { name: page.portsOpen ? "chevd" : "chev"; size: 12; color: Theme.mbT2 }
                }
            }
            Loader {
                Layout.fillWidth: true
                active: page.portsOpen; visible: active
                sourceComponent: ColumnLayout {
                    id: pl
                    objectName: "ports-list"
                    spacing: 0
                    Repeater {
                        model: pc.shownPorts
                        delegate: RowLayout {
                            id: pr
                            required property var modelData
                            readonly property bool out: pr.modelData["class"] !== "LOOPBACK_SAFE"
                            Layout.fillWidth: true; Layout.leftMargin: Theme.s5; Layout.rightMargin: Theme.s5; Layout.minimumHeight: 32
                            spacing: Theme.s5
                            MbT { Layout.preferredWidth: 76; px: 13; tone: pr.modelData.risk ? 0 : 1; font.weight: Font.DemiBold; text: pr.modelData.proto + " " + pr.modelData.port }
                            MbT { Layout.fillWidth: true; Layout.preferredWidth: 3; px: 13; tone: pr.modelData.risk ? 0 : 1; elide: Text.ElideRight
                                  text: pr.modelData.owner + (pr.modelData.name ? " · " + pr.modelData.name : "") }
                            MbT { visible: pl.width >= 620; Layout.fillWidth: true; Layout.preferredWidth: 3; px: 11.5; tone: 2; elide: Text.ElideMiddle
                                  text: pr.modelData.addr + (pr.modelData.iface ? "%" + pr.modelData.iface : "") }
                            MbT { visible: pl.width >= 480 && pr.out; px: 11.5; tone: pr.modelData.risk ? 0 : 2; text: "firewall " + pr.modelData.firewall }
                            Row { SetChip { text: String(pr.modelData["class"]).replace("_", " "); tone: !pr.out ? "ok" : pr.modelData.risk ? "hot" : "warn" } }
                        }
                    }
                    RowLayout {
                        Layout.topMargin: Theme.s4; Layout.leftMargin: Theme.s5; spacing: Theme.s4
                        SetButton { icon: "list"; small: true; checked: page.portsAll; onClicked: page.portsAll = !page.portsAll }
                        SetButton { icon: "refresh"; small: true; busy: portsProc.running; busyText: ""; onClicked: portsProc.running = true }
                        SetButton { small: true; text: qsTr("Firewall"); icon: "shield"; onClicked: Bus.openSettings("firewall") }
                    }
                }
            }
        }
    }
    // every protection at a glance: its state, what it is for, and the fix or the place to change it
    // The tiles fill in over a few frames the first time the page opens. Until all twelve stand, the card keeps its
    // room and stays unseen, so nothing is drawn half-built over the sections below.
    property int tilesBuilt: 0
    readonly property bool glanceReady: page.tilesBuilt >= 12
    Loader {
        Layout.fillWidth: true
        Layout.minimumHeight: page.glanceReady ? 0 : 452
        active: Theme.mxBleed && page.postureRead && !page.setupOpen; visible: active
        sourceComponent: SetCard {
            opacity: page.glanceReady ? 1 : 0
            Behavior on opacity { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durHover } }
            heading: qsTr("At a glance"); bare: true
            summary: qsTr("%1 of %2").arg(page.ringStanding).arg(page.ringTotal)
            summaryTone: page.ringStanding === page.ringTotal ? "ok" : "warn"
            // one tile, built once; what it says is re-bound from page.tileData
            Component {
                id: tileC
                SetStateTile {
                    id: tl
                    required property var modelData
                    readonly property var d: page.tileData[String(tl.modelData)] || ({})
                    glyph: tl.d.glyph || "shield"; title: tl.d.title || ""; blurb: tl.d.what || ""; line: tl.d.line || ""
                    state: tl.d.state || "idle"
                    links: (tl.d.link || "") !== "" && (tl.d.action || "") === ""
                    action: tl.d.action || ""; actionBusy: tl.d.busy === true
                    actionBusyText: tl.d.busyText !== undefined ? tl.d.busyText : qsTr("Working…")
                    onActivated: Bus.openSettings(tl.d.link)
                    onActed: page.runFix(tl.d.run)
                    Component.onCompleted: page.tilesBuilt++
                    Component.onDestruction: page.tilesBuilt--
                }
            }
            MbT { Layout.leftMargin: Math.round(Theme.rPlate) + Theme.s4; Layout.topMargin: Theme.s5; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.net }
            GridLayout {
                id: g_net
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_net.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.net; delegate: tileC }
            }
            MbT { Layout.leftMargin: Math.round(Theme.rPlate) + Theme.s4; Layout.topMargin: Theme.s5; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.dev }
            GridLayout {
                id: g_dev
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_dev.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.dev; delegate: tileC }
            }
            MbT { Layout.leftMargin: Math.round(Theme.rPlate) + Theme.s4; Layout.topMargin: Theme.s5; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.thr }
            GridLayout {
                id: g_thr
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_thr.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.thr; delegate: tileC }
            }
            MbT { Layout.leftMargin: Math.round(Theme.rPlate) + Theme.s4; Layout.topMargin: Theme.s5; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.keep }
            GridLayout {
                id: g_keep
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_keep.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.keep; delegate: tileC }
            }
        }
    }
    // the layer card's name, kept here so the translation catalogue's order stands
    readonly property string layersName: qsTr("Protection")
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Protection")
            tone: page.tone

            SetRow {
                disc: page.postureDisc
                icon: "shield"
                implicitHeight: Theme.gramRowHero
                title: !page.postureRead ? qsTr("Reading this computer's protection")
                     : (page.ringStanding === page.ringTotal ? qsTr("Every protection is on")
                        : qsTr("%1 of %2 protections are on").arg(page.ringStanding).arg(page.ringTotal))
                sub: !page.postureRead ? qsTr("Firewall, System Shield, restore points, updates, scan and quarantine")
                     : (page.ringOff.length === 0 ? qsTr("Firewall, System Shield, restore points, updates, a recent scan and an empty quarantine")
                        : qsTr("Needs attention: %1").arg(page.ringOff.join(", ")))
                chip: page.postureRead ? qsTr("%1 of %2").arg(page.ringStanding).arg(page.ringTotal) : ""
                chipTone: page.ringStanding >= page.ringTotal - 1 ? "ok" : (page.ringStanding >= Math.ceil(page.ringTotal / 2) ? "warn" : "hot")
            }

            // what the last change here did (one row, named by its outcome)
            SetRow {
                visible: page.lastNote !== ""
                icon: page.lastOk ? "check" : "warn"
                title: page.lastOk ? qsTr("Done") : qsTr("Not done")
                sub: page.lastNote
            }
        } }

    SetCard {
        heading: qsTr("Sign-in and lock")
        tone: page.tone
        note: qsTr("Lock now is the same as the menu option. Super+L works too. The idle lock delay is in Keep awake.")

        SetRow {
            icon: "lock"
            title: qsTr("Lock the screen")
            sub: page.fpLock && page.fpState === "enrolled"
                 ? qsTr("Anyone at the keyboard needs your password · a fingerprint works on the lock screen")
                 : qsTr("Anyone at the keyboard needs your password")

            SetButton {
                text: qsTr("Lock now")
                tone: page.tone
                busy: lockNow.running
                onClicked: lockNow.running = true
            }
        }

        SetRow {
            icon: "brush"
            title: qsTr("Lock screen look")
            sub: qsTr("Earth, moon, notifications and media keys while locked")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            icon: "moon"
            title: qsTr("Keep awake")
            sub: qsTr("When the screen locks by itself")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }

        SetRow {
            visible: page.fpReader
            icon: "key"
            title: qsTr("Fingerprint")
            sub: page.fpLine
            valueText: page.quickReady ? ""        // the buttons say it
                     : page.fpState === "enrolled" ? qsTr("Enrolled") : qsTr("None")

            Row {   // a hidden control takes no room in the row
                visible: page.fpReader && page.quickReady && (page.fingerNext !== "" || fpAdd.running)
                spacing: Theme.s4
                SetChoice {
                    visible: !fpAdd.running
                    tone: page.tone
                    options: page.fingersFree.map(f => ({ value: f, label: page.fingerNames[f] }))
                    value: page.fingerNext
                    onChosen: (v) => page.fpPick = v
                }
                SetButton {
                    text: fpAdd.running ? qsTr("Cancel") : qsTr("Add fingerprint")
                    tone: page.tone
                    onClicked: {
                        if (fpAdd.running) { fpAdd.stopped = true; fpAdd.running = false; }
                        else if (!fpDel.running) { page.fpMsg = ""; fpAdd.running = true; }
                    }
                }
            }
        }

        Repeater {
            model: page.fpReader ? page.fingers : []
            delegate: SetRow {
                id: fingerRow
                required property string modelData
                icon: "check"
                title: page.fingerNames[fingerRow.modelData] || fingerRow.modelData
                sub: qsTr("Saved fingerprint")
                SetButton {
                    visible: !fpAdd.running
                    text: qsTr("Remove")
                    danger: true
                    tone: page.tone
                    busy: fpDel.running && fpDel.finger === fingerRow.modelData
                    onClicked: {
                        if (fpDel.running) return;
                        page.fpMsg = "";
                        fpDel.finger = fingerRow.modelData;
                        fpDel.running = true;
                    }
                }
            }
        }

        SetRow {
            icon: "key"
            title: qsTr("PIN")
            sub: page.pinLine
            valueText: page.quickReady ? "" : qsTr("Not available")

            Row {
                visible: page.quickReady
                spacing: Theme.s4
                SetButton {
                    text: page.pinEdit ? qsTr("Cancel") : page.pin.set === true ? qsTr("Change PIN") : qsTr("Set PIN")
                    tone: page.tone
                    busy: pinProc.running && pinProc.verb === "set"
                    onClicked: {
                        var open = !page.pinEdit;
                        page.pinClose();
                        page.pinMsg = "";
                        page.pinEdit = open;
                    }
                }
                SetButton {
                    visible: page.pin.set === true && !page.pinEdit
                    text: qsTr("Remove PIN")
                    danger: true
                    tone: page.tone
                    busy: pinProc.running && pinProc.verb === "remove"
                    onClicked: pinProc.go("remove", "")
                }
            }
        }

        SetRow {
            visible: page.pinEdit
            icon: "key"
            title: qsTr("New PIN")
            sub: qsTr("%1 to %2 digits").arg(page.pinMin).arg(page.pinMax)
            PinField { hint: qsTr("New PIN"); text: page.pinNew; onTextChanged: page.pinNew = text }
        }
        SetRow {
            visible: page.pinEdit
            icon: "key"
            title: qsTr("Confirm new PIN")
            sub: page.pinWrong !== "" ? page.pinWrong : qsTr("They match")
            PinField { hint: qsTr("Again"); text: page.pinAgain; onTextChanged: page.pinAgain = text }
        }
        SetRow {
            visible: page.pinEdit
            icon: "lock"
            title: qsTr("Save PIN")
            sub: page.pinWrong !== "" ? qsTr("Type the same PIN in both fields first") : qsTr("Asks for your password")
            Row {
                SetButton {
                    visible: page.pinWrong === ""
                    text: qsTr("Save")
                    tone: page.tone
                    onClicked: {
                        if (page.pinWrong !== "") return;
                        var digits = page.pinNew;
                        page.pinClose();
                        pinProc.go("set", digits);
                    }
                }
            }
        }

        SetRow {
            icon: "user"
            title: qsTr("Face")
            sub: page.howdyState === "present"
                 ? qsTr("Installed, but not used at sign-in")
                 : (page.fpSignin && page.fpState === "enrolled"
                    ? qsTr("Your password, or a saved fingerprint, signs you in")
                    : qsTr("Your password signs you in"))
            valueText: page.howdyState === "present" ? qsTr("Installed") : qsTr("Not available")
        }

        SetRow {
            icon: "user"
            title: qsTr("Your account")
            sub: qsTr("Who is signed in · change your password there")
            navigates: true
            onActivated: Bus.openSettings("account")
        }
    }

    SetCard {
        heading: qsTr("This disk")
        tone: page.tone
        note: qsTr("Disk encryption is set when the system is installed, so it is shown here but cannot be switched.")

        SetRow {
            icon: "key"
            title: qsTr("Encryption")
            sub: !page.postureRead ? (page.postureFailed ? page.unreadLine : qsTr("Being read…"))
                 : !page.volumesRead ? qsTr("could not be read")
                 : Number(page.posture.luks) > 0
                 ? page.plural(page.posture.luks, qsTr("1 encrypted volume"), qsTr("%1 encrypted volumes"))
                 : qsTr("No encrypted volumes on this computer")
            valueText: !page.postureRead || !page.diskRead ? "" : (page.diskEncrypted ? qsTr("On") : qsTr("Off"))
        }

        SetRow {
            icon: "chip"
            title: qsTr("TPM")
            sub: !page.postureRead ? (page.postureFailed ? page.unreadLine : qsTr("Being read…"))
                 : page.posture.tpm === "1"
                 ? qsTr("A security chip is present · keys are not added from here")
                 : qsTr("No security chip found")
            valueText: !page.postureRead ? "" : (page.posture.tpm === "1" ? qsTr("Present") : qsTr("Not found"))
        }

        SetRow {
            icon: "disk"
            title: qsTr("Storage")
            sub: qsTr("Disks, mounts, and what is encrypted")
            navigates: true
            onActivated: Bus.openSettings("storage")
        }
    }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone
        note: qsTr("Turning Secure Boot on or off, and adding keys, is done in the firmware setup screen, not here.")

        SetRow {
            disc: page.posture.sb === "1" ? "security-high" : (page.posture.sb === "0" ? "security-low" : "security-medium")
            icon: "shield"
            title: qsTr("Secure Boot")
            sub: page.sbCaption
            valueText: page.posture.sb === "1" ? qsTr("On")
                     : (page.posture.sb === "0" ? qsTr("Off") : "")
        }

        SetRow {
            icon: "chip"
            title: qsTr("Firmware")
            sub: !page.postureRead ? (page.postureFailed ? page.unreadLine : qsTr("Being read…"))
                 : page.posture.efi === "1"
                 ? qsTr("The firmware settings can be read")
                 : qsTr("Older firmware · no Secure Boot setting")
            valueText: !page.postureRead ? "" : (page.posture.efi === "1" ? qsTr("UEFI") : qsTr("Not UEFI"))
        }

        SetRow {
            icon: "chip"
            title: qsTr("Full firmware report")
            sub: qsTr("The same facts on their own page")
            navigates: true
            onActivated: Bus.openSettings("secboot")
        }
    }

    SetCard {
        heading: qsTr("Who may reach this machine")
        tone: page.tone
        note: qsTr("The same four switches as first-run Protection. Firewall and System Shield come on from the installer. Encrypted DNS and address hiding stay optional. Changes ask for your password.")

        // Turning a protection OFF asks twice (danger), the same row and button the Firewall page has;
        // turning it on is one tap. (Here it was a plain switch, there a status row plus an action row.)
        SetRow {
            disc: page.fwState === "on" ? "security-high" : (page.fwState === "off" ? "security-low" : "security-medium")
            icon: "shield"
            title: qsTr("Firewall")
            sub: page.fwState === "checking" ? (page.postureFailed ? page.unreadLine : qsTr("Checking…"))
                 : page.fwState === "on" ? qsTr("On · blocking unwanted connections")
                 : page.fwState === "stopped" ? qsTr("Set to on, but no firewall service is running · nothing is being blocked")
                 : qsTr("Off · connections from outside are allowed")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.postureRead
                    text: page.fwState === "on" ? qsTr("Turn off") : (page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"))
                    danger: page.fwState === "on"
                    confirmText: qsTr("Click again · connections from outside open")
                    tone: page.tone
                    busy: secureApply.running && page.applySpec.indexOf("firewall=") === 0
                    onClicked: page.applySecure("firewall=" + (page.fwState === "on" ? "off" : "on"))
                }
            }
        }

        SetRow {
            disc: !page.postureRead ? "security-medium" : (page.shieldOn ? "security-high" : "security-low")
            icon: "shield"
            title: qsTr("System Shield")
            sub: !page.postureRead ? (page.postureFailed ? page.unreadLine : qsTr("Being read…"))
                 : page.shieldOn ? qsTr("On · the kernel limits programs that come with a profile. Most apps have none yet")
                 : page.shieldWaiting ? qsTr("Switched on, but the kernel is not using it. Repair sets it up for the next start, then restart")
                                      : qsTr("Off · no program is limited to a profile")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.postureRead
                    text: page.shieldOn ? qsTr("Turn off") : page.shieldWaiting ? qsTr("Repair") : qsTr("Turn on")
                    danger: page.shieldOn
                    confirmText: qsTr("Click again · no program is limited then")
                    tone: page.tone
                    busy: secureApply.running && page.applySpec.indexOf("apparmor=") === 0
                    onClicked: page.applySecure("apparmor=" + (page.shieldOn ? "off" : "on"))
                }
            }
        }

        SetRow {
            icon: "globe"
            title: qsTr("Encrypted DNS")
            sub: page.postureRead ? qsTr("Website lookups are encrypted · optional") : page.waitLine

            SetSwitch {
                visible: page.postureRead
                tone: page.tone
                checked: page.posture.dns === "on"
                pending: secureApply.running && page.applySpec.indexOf("dns=") === 0
                onToggled: function (v) { page.applySecure("dns=" + (v ? "on" : "off")); }
            }
        }

        SetRow {
            icon: "eye-off"
            title: qsTr("Address hiding")
            sub: page.postureRead ? qsTr("Networks you pass cannot recognise this computer · optional") : page.waitLine

            SetSwitch {
                visible: page.postureRead
                tone: page.tone
                checked: page.posture.mac === "on"
                pending: secureApply.running && page.applySpec.indexOf("macrandom=") === 0
                onToggled: function (v) { page.applySecure("macrandom=" + (v ? "on" : "off")); }
            }
        }

        SetRow {
            icon: "shield"
            title: qsTr("Firewall rules")
            sub: qsTr("What is allowed in, on the Firewall page")
            navigates: true
            onActivated: Bus.openSettings("firewall")
        }
    }

    SetCard {
        heading: qsTr("Scan and quarantine")
        tone: page.tone
        note: page.hemeraPresent
              ? qsTr("HEMERA scans when you ask, plus a weekly check. It does not watch files all the time. Isolated findings wait here until you Restore, Delete or Keep them.")
              : qsTr("The scanner did not answer. Sign-in and firmware above still work.")

        // without the scanner, one status row says so (it was a row with nothing in it)
        SetRow {
            visible: !page.hemeraPresent
            icon: "search"
            title: qsTr("Scanner")
            sub: qsTr("Not running · scanning, definitions and the quarantine need it")
            valueText: qsTr("Not running")
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "search"
            title: qsTr("Quick scan")
            sub: qsTr("Checks Downloads, Desktop and temporary files · findings go to Quarantine")

            SetButton {
                text: qsTr("Scan now")
                tone: page.tone
                busy: scanProc.running
                busyText: qsTr("Scanning…")
                onClicked: scanProc.running = true
            }
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "history"
            title: qsTr("Last scan")
            sub: {
                var last = page.hemera.last || {};
                if (page.hemera.scanDays === null || page.hemera.scanDays === undefined)
                    return qsTr("No finished scan recorded · the weekly check runs on its own");
                var r = last.result || "";
                if (r === "clean") return qsTr("Nothing was found");
                if (r === "findings") return qsTr("Something was found · it waits in Quarantine below");
                if (r === "partial") return qsTr("Finished part of the way");
                return qsTr("Finished");
            }
            valueText: {
                var d = page.hemera.scanDays;
                if (d === null || d === undefined)
                    return qsTr("None");
                if (Number(d) === 0)
                    return qsTr("Today");
                return page.plural(d, qsTr("1 day ago"), qsTr("%1 days ago"));
            }
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "dl"
            title: qsTr("Virus definitions")
            sub: {
                var d = page.hemera.defs || {};
                if (d.present)
                    return d.note || qsTr("Definitions are present");
                return qsTr("None yet · a scan cannot find anything without them. About 300 MB, asked once");
            }

            SetButton {
                text: (page.hemera.defs || {}).present ? qsTr("Update") : qsTr("Download")
                tone: page.tone
                busy: defsProc.running
                onClicked: defsProc.running = true
            }
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "refresh"
            title: qsTr("Keep definitions up to date")
            sub: !page.postureRead ? page.waitLine
                 : page.defsAuto ? qsTr("On · checked once a day, not on a metered connection")
                               : qsTr("Off · turning it on downloads new definitions every day from ClamAV's servers (database.clamav.net), which see your address")

            SetButton {
                visible: page.postureRead
                text: page.defsAuto ? qsTr("Turn off") : qsTr("Turn on")
                tone: page.tone
                busy: defsAutoProc.running
                onClicked: { defsAutoProc.want = page.defsAuto ? "defs-auto-off" : "defs-auto-on"; defsAutoProc.running = true; }
            }
        }

        SetRow {
            visible: page.hemeraPresent && page.vault.length === 0
            icon: "box"
            title: qsTr("Quarantine")
            sub: qsTr("Empty · a finding waits here until you Restore, Delete or Keep it")
        }

        // one row per finding; opening it shows its three actions, one row each
        Repeater {
            model: page.vault.slice(0, page.vaultShown)
            delegate: ColumnLayout {
                id: vt
                required property var modelData
                readonly property string vid: String(vt.modelData.id)
                readonly property bool open: page.openVault === vt.vid
                Layout.fillWidth: true
                spacing: Theme.s2

                SetRow {
                    icon: "warn"
                    title: String(vt.modelData.origin || vt.modelData.id || qsTr("Finding"))
                    sub: String(vt.modelData.signature || "")
                    valueText: { var t = String(vt.modelData.state || qsTr("held")); return t.charAt(0).toUpperCase() + t.substring(1); }
                    navigates: true
                    onActivated: page.openVault = vt.open ? "" : vt.vid
                }
                // (built only while this finding is open: with 245 findings the three hidden rows each made ~1000 rows, and
                // this page took 1 GB of memory and then the shell with it; measured 12-11, settings-hub-1211)
                Loader { Layout.fillWidth: true; active: vt.open; visible: active; sourceComponent: ColumnLayout {
                spacing: Theme.s2
                SetRow {
                    icon: "undo"
                    title: qsTr("Restore it")
                    sub: qsTr("Puts the file back where it was found")
                    SetButton { text: qsTr("Restore"); tone: page.tone; onClicked: page.doVault("restore", vt.vid) }
                }
                SetRow {
                    icon: "box"
                    title: qsTr("Keep it here")
                    sub: qsTr("Leaves it isolated and stops asking")
                    SetButton { text: qsTr("Keep"); tone: page.tone; onClicked: page.doVault("keep", vt.vid) }
                }
                SetRow {
                    icon: "trash"
                    title: qsTr("Delete it")
                    sub: qsTr("Removes the file for good")
                    SetButton {
                        text: qsTr("Delete")
                        danger: true
                        confirmText: qsTr("Delete this file for good")
                        tone: page.tone
                        onClicked: page.doVault("delete", vt.vid)
                    }
                }
                } }
            }
        }
        SetRow {
            visible: page.vault.length > page.vaultShown
            icon: "list"
            title: qsTr("Show %1 more").arg(Math.min(20, page.vault.length - page.vaultShown))
            sub: qsTr("%1 of %2 shown").arg(Math.min(page.vaultShown, page.vault.length)).arg(page.vault.length)
            navigates: true
            onActivated: page.vaultShown += 20
        }
    }

    SetCard {
        heading: qsTr("Protection history")
        tone: page.tone
        note: qsTr("Every scan and every decision, newest first")

        SetRow {
            visible: page.history.length === 0
            icon: "history"
            title: page.hemeraPresent ? qsTr("Nothing has happened yet") : qsTr("History not available")
            sub: page.hemeraPresent ? qsTr("Scans and decisions are listed here, newest first")
                                    : qsTr("The scanner keeps it, and it did not answer")
        }

        Repeater {
            model: page.history.slice(0, page.historyShown)
            delegate: SetRow {
                required property var modelData
                icon: "history"
                title: { var t = String(modelData.event || qsTr("Event")).replace(/_/g, " ").toLowerCase(); return t.charAt(0).toUpperCase() + t.substring(1); }
                sub: String(modelData.origin || modelData.kind || modelData.reason || "")
                valueText: {
                    var ts = Number(modelData.ts || 0);
                    if (ts <= 0) return "";
                    return Qt.formatDateTime(new Date(ts * 1000), ("d MMM yyyy, " + Prefs.timeFmt));
                }
            }
        }
        SetRow {
            visible: page.history.length > page.historyShown
            icon: "list"
            title: qsTr("Show %1 more").arg(Math.min(20, page.history.length - page.historyShown))
            sub: qsTr("%1 of %2 shown").arg(Math.min(page.historyShown, page.history.length)).arg(page.history.length)
            navigates: true
            onActivated: page.historyShown += 20
        }
    }
}
