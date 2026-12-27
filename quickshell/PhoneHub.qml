pragma Singleton
// Nyxus Suxyn — the PHONE HUB (phone-hub-1211, mockup approved 12-11 6:15 PM).
//
// Phones on the CABLE: an iPhone through usbmuxd / libimobiledevice, an Android phone through MTP (adb only when
// USB debugging is on). The wireless side stays KDE Connect (SetPagePhone.qml's lower cards, `nyxus-phone`).
//
// ── why a shell singleton (the same reason as UsbWatch) ─────────────────────────────────────────────────────────
// The owner's flow starts with a toast the moment the cable goes in. A Settings page is alive only while it is open,
// so the watch belongs in the shell; the Phone page, the trust sheet and the toasts all read this one object.
//
// ── the backend ─────────────────────────────────────────────────────────────────────────────────────────────────
// `nyxus-phone-usb` (scratch/phone-hub-1211/backend, stdlib Python, 25 stub tests). This file never talks to a
// phone itself: it runs the helper's verbs and reads the files the helper writes:
//   watch  JSON lines (connected / disconnected / trust-changed / backup-*), one long-lived child, ends with us
//   status.json   ($NYXUS_PHONE_RUN or $XDG_RUNTIME_DIR/nyxus-phone-usb)   devices + remembered phones + jobs
//   jobs/<udid>.json, jobs/import-<udid>.json, pair-<udid>.json   ($NYXUS_PHONE_STATE or ~/.local/state/...)
// A backup or an import runs in its OWN session (setsid), so a shell restart never cuts one short; the shell only
// reads its job file while it runs (1 s) and nothing at all while nothing runs.
//
// ── what it never does ──────────────────────────────────────────────────────────────────────────────────────────
// Nothing here deletes, renames or writes anything on a phone (the helper has no such verb). No sudo, no polkit,
// no D-Bus. "Forget" only changes Nyxus's own list (~/.config/nyxus/phones.json); backups already made stay.
//
// ── ONE-STEP UNDO ──────────────────────────────────────────────────────────────────────────────────────────────
// settings key `phone_hub` (default true). false = no watcher process, no toasts, and Settings ▸ Phone is exactly
// the KDE Connect page it was before, at once, with no restart.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: hub

    // ── settings, read live ──────────────────────────────────────────────────────────────────────────────────
    readonly property bool enabled: SettingsStore.boolValue("phone_hub", true)
    readonly property bool wantToast: SettingsStore.boolValue("phone_toast", true)
    readonly property bool autoBackup: SettingsStore.boolValue("phone_backup_on_plug", true)
    readonly property int backupDays: {
        var v = parseInt(SettingsStore.value("phone_backup_days", 7), 10);
        return isNaN(v) || v < 0 ? 7 : v;
    }
    readonly property bool importAfter: SettingsStore.boolValue("phone_import_after", false)
    readonly property bool autoResume: SettingsStore.boolValue("phone_auto_resume", true)
    readonly property string home: Quickshell.env("HOME") || ""
    readonly property string vaultDir: {
        var v = SettingsStore.stringValue("phone_vault", "");
        return v !== "" ? v : hub.home + "/Vault";   // neutral default (public repo); this machine sets phone_vault
    }
    readonly property string backupDir: {
        var v = SettingsStore.stringValue("phone_backup_dir", "");
        return v !== "" ? v : hub.vaultDir + "/Phone-Backups";
    }
    readonly property string copyDir: hub.home + "/Downloads"

    // ── where the helper and its files are (env overrides are what the stubbed tests and the fence use) ─────────
    readonly property string helper: Quickshell.env("NYXUS_PHONE_USB") || "nyxus-phone-usb"
    readonly property string runDir: Quickshell.env("NYXUS_PHONE_RUN")
                                     || ((Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/nyxus-phone-usb")
    readonly property string stateDir: Quickshell.env("NYXUS_PHONE_STATE")
                                       || ((Quickshell.env("XDG_STATE_HOME") || (hub.home + "/.local/state")) + "/nyxus/phone-usb")
    readonly property string poll: Quickshell.env("NYXUS_PHONE_POLL") || "10"

    // ── what is known ────────────────────────────────────────────────────────────────────────────────────────
    property var status: ({})
    readonly property var devices: (hub.status && hub.status.devices) || []
    readonly property var remembered: (hub.status && hub.status.remembered) || ({})
    readonly property var jobs: (hub.status && hub.status.jobs) || ({})
    readonly property var tools: (hub.status && hub.status.tools) || ({})
    readonly property bool loaded: hub.status && hub.status.ok === true
    // T-0050 (F-D3-14, the owner 2026-12-19: hide it): sorting a phone's photos into the vault is done by an
    // organizer program that a fresh image does not carry. The helper's status says whether it found one
    // (`organizer`). Import is OFFERED (the toast actions here, the card's button, the two Settings rows and
    // their search entries) unless the helper says there is none. A helper from before that field says
    // nothing, and then the offer stays, as it was.
    readonly property bool canImport: !(hub.status && hub.status.organizer === false)
    property bool helperMissing: false
    property string helperNote: ""
    // the live job files, read while a job runs: { udid: job }
    property var live: ({})
    property var liveImport: ({})
    property string watchUdid: ""          // the phone whose job is being followed (one heavy job at a time)
    property string watchKind: ""          // "backup" | "import"
    // the trust sheet
    property string trustUdid: ""
    property string trustState: ""         // "" | asking | pending | locked | refused | trusted | gone | error
    property string trustNote: ""
    // "Not now" for a new phone holds until it is unplugged
    property var notNow: ({})
    // the page shows this phone ("" = the first on the cable, else the first remembered)
    property string pageUdid: ""
    // per-phone one-line results of the last action ({ udid: "text" }) and errors ({ udid: "text" })
    property var notes: ({})
    property var errors: ({})
    property int seq: 0                    // bumps when anything the page reads changed (cheap re-evaluation)

    // a sheet the page should open ("trust:<udid>" | "import:<udid>" | "files:<udid>"); a property, not a signal, so a
    // Settings page that is still loading (opened by the very toast that asks) picks it up when it arrives.
    // "files:" with no phone is the organizer for whatever is plugged in (see organize)
    property string wantSheet: ""
    function sheetRequested(kind, u) { hub.wantSheet = ""; hub.wantSheet = kind + ":" + u; }

    // ── helpers ──────────────────────────────────────────────────────────────────────────────────────────────
    function deviceFor(udid) {
        for (var i = 0; i < hub.devices.length; i++)
            if (String(hub.devices[i].udid) === String(udid)) return hub.devices[i];
        return null;
    }
    function rememberedFor(udid) { return hub.remembered[udid] || null; }
    function onCable(udid) { return hub.deviceFor(udid) !== null; }
    function nameOf(udid) {
        var d = hub.deviceFor(udid), r = hub.rememberedFor(udid);
        var n = (r && r.label) || (d && d.label) || (d && d.name) || (r && r.name) || "";
        if (n !== "") return n;
        var k = (d && d.kind) || (r && r.kind) || "ios";
        return k === "android" ? qsTr("Android phone") : qsTr("iPhone");
    }
    function kindOf(udid) {
        var d = hub.deviceFor(udid), r = hub.rememberedFor(udid);
        return (d && d.kind) || (r && r.kind) || "ios";
    }
    function isTrusted(udid) {
        var d = hub.deviceFor(udid);
        if (d) return d.trusted === true && d.remembered === true;
        return hub.rememberedFor(udid) !== null;
    }
    function jobFor(udid) {
        var j = hub.live[udid];
        if (j && j.state) return j;
        return hub.jobs[udid] || null;
    }
    function importFor(udid) {
        var j = hub.liveImport[udid];
        if (j && j.state) return j;
        return hub.jobs["import-" + udid] || null;
    }
    function busy() {          // one heavy job at a time (the helper's own lock agrees)
        for (var k in hub.jobs) {
            var j = hub.jobs[k];
            if (j && j.state === "running") return true;
        }
        return hub.watchUdid !== "";
    }
    function human(n) {
        n = Number(n);
        if (!isFinite(n) || n < 0) return "";
        var u = ["B", "KB", "MB", "GB", "TB"], i = 0;
        while (n >= 1000 && i < u.length - 1) { n /= 1000; i++; }
        return (n >= 100 || i === 0 ? Math.round(n) : n.toFixed(1)) + " " + u[i];
    }
    function count(n) { return Number(n || 0).toLocaleString(Qt.locale(), "f", 0); }
    function when(iso) {          // "Today 11:42 AM" | "Yesterday 9:03 PM" | "Mar 14, 2025"
        if (!iso) return "";
        var d = new Date(iso);
        if (isNaN(d.getTime())) return "";
        var now = new Date(), t0 = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        var days = Math.floor((t0.getTime() - new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()) / 86400000);
        var tm = Qt.formatTime(d, "h:mm AP");
        if (days === 0) return qsTr("Today %1").arg(tm);
        if (days === 1) return qsTr("Yesterday %1").arg(tm);
        if (days < 7) return Qt.formatDate(d, "dddd") + " " + tm;
        return Qt.formatDate(d, d.getFullYear() === now.getFullYear() ? "MMM d" : "MMM d, yyyy");
    }
    function ago(iso) {
        if (!iso) return "";
        var d = new Date(iso);
        if (isNaN(d.getTime())) return "";
        var s = Math.max(0, (Date.now() - d.getTime()) / 1000);
        if (s < 90) return qsTr("just now");
        if (s < 3600) return qsTr("%1 min ago").arg(Math.round(s / 60));
        if (s < 86400) return qsTr("%1 h ago").arg(Math.round(s / 3600));
        var n = Math.round(s / 86400);
        return n === 1 ? qsTr("yesterday") : qsTr("%1 days ago").arg(n);
    }
    function took(a, b) {
        var t = (new Date(b).getTime() - new Date(a).getTime()) / 60000;
        if (!isFinite(t) || t < 0) return "";
        return t < 60 ? qsTr("%1 min").arg(Math.max(1, Math.round(t))) : qsTr("%1 h %2 min").arg(Math.floor(t / 60)).arg(Math.round(t % 60));
    }
    // "about 14 min left" from how fast the percent has moved since this run started
    function eta(j) {
        if (!j || !(j.percent > 0) || !j.started) return "";
        var from = Number(j.resumed_from || 0);
        var done = j.percent - from;
        var el = (Date.now() - new Date(j.started).getTime()) / 1000;
        if (done < 2 || el < 20) return "";
        var left = el * (100 - j.percent) / done;
        if (left < 90) return qsTr("about a minute left");
        if (left < 3600) return qsTr("about %1 min left").arg(Math.round(left / 60));
        return qsTr("about %1 h %2 min left").arg(Math.floor(left / 3600)).arg(Math.round((left % 3600) / 60));
    }
    function lastBackupAge(udid) {          // days since the last finished backup; -1 = never
        var r = hub.rememberedFor(udid);
        var lb = r && r.last_backup;
        if (!lb || !lb.at) return -1;
        return (Date.now() - new Date(lb.at).getTime()) / 86400000;
    }
    function _setNote(udid, text) { var m = hub.notes; m[udid] = text; hub.notes = m; hub.seq++; }
    function _setError(udid, text) { var m = hub.errors; if (text) m[udid] = text; else delete m[udid]; hub.errors = m; hub.seq++; }
    function errorText(e, j) {
        var k = String(e || "");
        if (k === "busy") return qsTr("Another backup or import is running. One at a time keeps the vault drive fast; this one can start when it ends.");
        if (k === "not-trusted") return qsTr("Trust this phone first. Nyxus never backs up a phone it doesn't trust.");
        if (k === "pair-locked") return qsTr("The phone is locked. Unlock it, then try again.");
        if (k === "pair-untrusted" || k === "pair-unknown") return qsTr("The phone doesn't trust this computer any more. Trust it again.");
        if (k === "pair-gone" || k === "not-connected") return qsTr("The phone is not on the cable.");
        if (k === "no-dest") return qsTr("Pick a folder for backups first.");
        if (k === "no-drive") return qsTr("The drive for %1 isn't there. Unlock or connect it, then try again. Nothing was copied.").arg(String(j && j.path || hub.backupDir).replace(hub.home, "~"));
        if (k === "no-backup") return qsTr("There's no finished backup to import from yet. Back the phone up first.");
        if (k === "no-vault") return qsTr("The vault folder isn't there (%1). Is the vault drive unlocked?").arg(hub.vaultDir);
        if (k === "no-organizer") return qsTr("The photo organizer isn't installed next to the phone helper.");
        if (k === "out-inside-vault") return qsTr("The import's working folder can't be inside the vault.");
        if (k === "exists") return qsTr("Already there, so it was not copied again (nothing is ever overwritten).");
        if (k === "afc") return qsTr("The phone didn't answer that request. Unlock it and try again.");
        if (k === "stopped") return "";
        if (k === "apply-not-stoppable") return qsTr("Copying into the vault always finishes its checked set, so nothing is left half-done.");
        if (k === "helper") return qsTr("The phone helper (nyxus-phone-usb) isn't installed.");
        return j && j.note ? String(j.note) : (k !== "" ? qsTr("That didn't work (%1).").arg(k) : qsTr("That didn't work."));
    }

    // ── the watch ────────────────────────────────────────────────────────────────────────────────────────────
    property bool _alive: true
    property int _restarts: 0
    // T-0252: the watch's own word that it stands - true on any event it prints, false when its
    // process exits. _restarts alone cannot say this: a recovered watch with no phone plugged in
    // sends only watch-start, and its count stays where the crash left it.
    property bool _watchUp: false
    // the retry window: crashed, counting down to another try, and not yet given up on
    readonly property bool watchWaiting: hub._restarts > 0 && !hub._watchUp && hub.helperNote === "" && !hub.helperMissing
    function start() { hub._alive = true; }
    // T-0252: what a page's Try again calls for the cable. A standing watch is left alone;
    // a dead or given-up one starts fresh, with the back-off count cleared.
    function retake() {
        if (watchProc.running) return;
        hub.helperMissing = false;
        hub.helperNote = "";
        hub._restarts = 0;
        watchBack.interval = 100;
        watchBack.restart();
    }
    Process {
        id: watchProc
        running: hub._alive && hub.enabled && !hub.helperMissing
        // setpriv --pdeathsig: the kernel ends the watcher when the shell that started it goes away (UsbWatch rule)
        command: ["setpriv", "--pdeathsig", "TERM", hub.helper, "watch", "--poll", hub.poll]
                 .concat(hub.autoResume ? ["--auto-resume"] : [])
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (line) { hub._event(String(line)); }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function (line) {
                var t = String(line);
                if (/not found|No such file/.test(t)) { hub.helperMissing = true; hub.helperNote = hub.errorText("helper"); }
            }
        }
        onExited: function (code) {
            hub._watchUp = false;
            if (!hub._alive || !hub.enabled) return;
            if (hub._swap) { hub._swap = false; watchBack.interval = 100; watchBack.restart(); return; }
            if (code === 127 || code === 126 || hub.helperMissing) {
                hub.helperMissing = true;
                hub.helperNote = hub.errorText("helper");
                return;
            }
            // a crash is not a reason to give up on phones for the rest of the session: back off and look again
            hub._restarts++;
            if (hub._restarts <= 5) { watchBack.interval = 5000 * hub._restarts; watchBack.restart(); }
            else hub.helperNote = qsTr("The phone watch stopped (exit %1). Open Settings ▸ Phone to look again.").arg(code);
        }
    }
    Timer { id: watchBack; onTriggered: { watchProc.running = false; watchProc.running = Qt.binding(function () { return hub._alive && hub.enabled && !hub.helperMissing; }); } }
    // "Carry on after an unplug" is a flag on the watcher's command line, so a running watcher starts again to take it
    property bool _swap: false
    onAutoResumeChanged: if (watchProc.running) { hub._swap = true; watchProc.running = false; }
    // phones the last watcher had already announced: a restarted one says "connected" for them again, and that is
    // neither a new toast nor a reason to start a backup
    property var _here: ({})
    property var _was: ({})
    property real _watchAt: 0
    onEnabledChanged: { if (!hub.enabled) { hub.status = ({}); hub.live = ({}); hub.liveImport = ({}); hub.watchUdid = ""; hub._here = ({}); hub._swap = false; } }

    // status.json: written by the helper before every event it prints, and by `status`
    FileView {
        id: statusFile
        path: hub.enabled ? hub.runDir + "/status.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: statusFile.reload()
        onLoaded: hub._takeStatus(statusFile.text())
    }
    function _takeStatus(text) {
        var s = null;
        try { s = JSON.parse(String(text)); } catch (e) { return; }
        if (!s || typeof s !== "object") return;
        hub.status = s;
        hub.helperMissing = false;
        // a job that runs (started by the watcher's auto-resume, or before a shell restart) is followed
        for (var k in s.jobs || {}) {
            var j = s.jobs[k];
            if (j && j.state === "running" && hub.watchUdid === "") {
                if (k.indexOf("import-") === 0) hub.follow(k.substring(7), "import");
                else hub.follow(k, "backup");
            }
        }
        hub.seq++;
    }
    // re-read what the helper sees now (after an action, and when the page is shown)
    function refresh() {
        if (!hub.enabled || statusProc.running) return;
        statusProc.running = true;
    }
    Process {
        id: statusProc
        command: [hub.helper, "status"]
        stdout: StdioCollector { onStreamFinished: hub._takeStatus(this.text) }
        onExited: function (code) {
            if (code === 127) { hub.helperMissing = true; hub.helperNote = hub.errorText("helper"); }
        }
    }

    function _event(line) {
        var e = null;
        try { e = JSON.parse(line); } catch (x) { return; }
        if (!e || !e.event) return;
        hub._watchUp = true;
        if (e.event === "watch-start") { hub._was = hub._here; hub._here = ({}); hub._watchAt = Date.now(); return; }
        hub._restarts = 0;
        statusFile.reload();
        // The helper writes status.json before it prints an event, but the first event after sign-in can beat the first
        // read of it. A toast made then had no name, no backup age ("never", so a backup started) and a guess at Import.
        if (!hub.loaded && statusFile.waitForJob()) hub._takeStatus(statusFile.text());
        var u = String(e.udid || "");
        if (e.event === "connected") {
            var again = hub._was[u] === String(e.pair || "") && Date.now() - hub._watchAt < 20000;
            hub._here[u] = String(e.pair || "");
            if (!again) hub._connected(u, e);
        } else if (e.event === "disconnected") {
            delete hub._here[u];
            var m = hub.notNow; delete m[u]; hub.notNow = m;
            if (hub.trustUdid === u && hub.trustState !== "trusted") { hub.trustState = "gone"; pairProc.running = false; }
            autoTimer.cancelFor(u);
            if (!e.during_backup) Bus.toastWithdraw(qsTr("%1 connected").arg(hub.nameOf(u)));
        } else if (e.event === "trust-changed") {
            hub._here[u] = String(e.pair || "");
            if (e.trusted && hub.trustUdid === u) hub.trustState = "trusted";
            if (e.trusted) {
                Bus.toastWithdraw(qsTr("iPhone connected"));
                // "the phone is locked" (or not trusted) is answered: take the line and its card down
                if (hub.errors[u]) { hub._setError(u, ""); Bus.toastWithdraw(qsTr("%1 wasn't backed up").arg(hub.nameOf(u))); }
            }
            // unlocked after it was plugged in locked: now it arrives for real (its toast, the backup check)
            if (e.trusted && hub._lockedSeen[u] && hub.rememberedFor(u) !== null) {
                var lk = hub._lockedSeen; delete lk[u]; hub._lockedSeen = lk;
                Bus.toastWithdraw(qsTr("%1 connected").arg(hub.nameOf(u)));
                hub._connected(u, Object.assign({}, hub.deviceFor(u) || {}, e, { event: "connected", trusted: true, remembered: true }));
            }
        } else if (e.event === "backup-resuming") {
            hub.follow(u, "backup");
        } else if (e.event === "backup-waiting-drive") {       // it would carry on, but the drive it goes to is locked or away
            hub._setError(u, hub.errorText("no-drive", e));
            if (hub.wantToast)
                Bus.announceWith(qsTr("%1's backup can't carry on yet").arg(hub.nameOf(u)), hub.errorText("no-drive", e), "Phone", "notification",
                    [{ text: qsTr("Open"), invoke: function () { hub.openPage(u); } }], true);      // stays until it is read: an automatic backup fails with nobody watching
        } else if (e.event === "backup-running") {
            hub.follow(u, "backup");
        } else if (e.event === "backup-paused" || e.event === "backup-failed" || e.event === "backup-stopped" || e.event === "safe-to-unplug") {
            // the job file is the one source; the watcher only says when to look
            hub._readJobNow(u);
        }
        hub.seq++;
    }

    function _connected(u, e) {
        var name = hub.nameOf(u) !== "" ? hub.nameOf(u) : String(e.name || "");
        if (hub.pageUdid === "") hub.pageUdid = u;
        var trusted = e.trusted === true && e.remembered === true;
        var kind = String(e.kind || "ios");
        // a phone Nyxus trusts that is LOCKED answers nothing yet: not a new phone, just "unlock it"
        if (!trusted && e.remembered === true && String(e.pair || "") === "locked") {
            var lk = hub._lockedSeen; lk[u] = true; hub._lockedSeen = lk;
            if (hub.wantToast)
                Bus.announceWith(qsTr("%1 connected").arg(hub.nameOf(u)),
                    qsTr("It's locked. Unlock it and Nyxus carries on: backups, imports and files."),
                    "Phone", "device-added", [{ text: qsTr("Open"), invoke: function () { hub.openPage(u); } }], false);
            return;
        }
        if (!trusted) {
            if (!hub.wantToast || hub.notNow[u]) return;
            var forgotten = !e.remembered && e.trusted === true && kind === "ios";
            if (kind === "android" && e.pair === "charge-only") {
                Bus.announceWith(qsTr("%1 connected").arg(String(e.name || qsTr("Android phone"))),
                    qsTr("It's set to charge only. On the phone, tap the USB notification and pick File transfer."),
                    "Phone", "device-added",
                    [{ text: qsTr("Show me how"), invoke: function () { hub.openPage(u); } },
                     { text: qsTr("Not now"), invoke: function () { hub.notNowFor(u); } }], false);
                return;
            }
            Bus.announceWith(kind === "android" ? qsTr("%1 connected").arg(String(e.name || qsTr("Android phone")))
                                                : qsTr("iPhone connected"),
                forgotten ? qsTr("This computer is already paired with it, but Nyxus doesn't trust it yet. Trust it to back it up, import photos and browse its files.")
                          : qsTr("A new phone is on the cable. Trust it to back it up, import photos and browse its files."),
                "Phone", "device-added",
                [{ text: qsTr("Trust this phone…"), invoke: function () { hub.askTrust(u); } },      // the card draws its first action solid
                 { text: qsTr("Not now"), invoke: function () { hub.notNowFor(u); } }], true);
            return;
        }
        // a phone it already trusts: say what it knows, and what happens next
        var d = hub.deviceFor(u) || {};
        var bits = [];
        if (e.battery !== null && e.battery !== undefined) bits.push(String(e.battery) + "%");
        if (d.storage_free) bits.push(qsTr("%1 free").arg(hub.human(d.storage_free)));
        var age = hub.lastBackupAge(u), r = hub.rememberedFor(u);
        bits.push(age < 0 ? qsTr("never backed up") : qsTr("last backup %1").arg(hub.ago(r.last_backup.at)));
        var j = hub.jobs[u];
        var resuming = j && j.state === "paused" && hub.autoResume;
        var due = hub.autoBackup && kind === "ios" && !resuming && !hub.busy() && (age < 0 || age >= hub.backupDays);
        if (due) {
            if (hub.wantToast)
                Bus.announceWith(qsTr("%1 connected").arg(name),
                    bits.join(" · ") + "\n" + qsTr("Backing it up in 15 seconds. Keep it plugged in."),
                    "Phone", "device-added",
                    [{ text: qsTr("Back up now"), invoke: function () { autoTimer.cancelFor(u); hub.backup(u); } },
                     { text: qsTr("Not now"), invoke: function () { autoTimer.cancelFor(u); } }], true);
            autoTimer.udid = u;
            autoTimer.restart();
            return;
        }
        if (!hub.wantToast || resuming) return;
        var acts = [];
        if (kind === "ios") {
            acts.push({ text: qsTr("Back up"), invoke: function () { hub.backup(u); } });
            if (hub.canImport) acts.push({ text: qsTr("Import photos"), invoke: function () { hub.openPage(u); hub.importPlan(u); } });
        }
        // PRP-0136: photos off the phone in one click, for both kinds. A card holds three buttons, so an iPhone on a
        // computer that has the vault import keeps that one here; its organizer is the page's own row.
        if (kind !== "ios" || !hub.canImport) acts.push({ text: qsTr("Organize photos"), invoke: function () { hub.organize(u); } });
        acts.push({ text: qsTr("Open"), invoke: function () { hub.openPage(u); } });
        Bus.announceWith(qsTr("%1 connected").arg(name), bits.join(" · "), "Phone", "device-added", acts, false);
    }
    // "toast first, never silent": the automatic backup waits 15 s after its toast, and Not now cancels it
    Timer {
        id: autoTimer
        property string udid: ""
        interval: 15000
        function cancelFor(u) { if (autoTimer.udid === u) { autoTimer.stop(); autoTimer.udid = ""; } }
        onTriggered: { var u = autoTimer.udid; autoTimer.udid = ""; if (u !== "" && hub.onCable(u)) hub.backup(u); }
    }

    function notNowFor(u) { var m = hub.notNow; m[u] = true; hub.notNow = m; hub.seq++; }

    // ── open things ──────────────────────────────────────────────────────────────────────────────────────────
    function openPage(u) {
        if (u) hub.pageUdid = u;
        Bus.openSettings("phone");
    }
    // The Phone Organizer (T-0055), for an Android phone as much as an iPhone (PRP-0136): Settings ▸ Phone with the sheet
    // up, on this phone. With no phone given the sheet takes the first phone, camera or card it finds, or says what to
    // plug in. The sheet only looks; nothing is copied before Import is pressed there.
    function organize(u) {
        hub.openPage(u);
        hub.sheetRequested("files", u || "");
    }
    property var _lockedSeen: ({})
    function askTrust(u) {
        Bus.toastWithdraw(qsTr("iPhone connected"));       // asked from the page: the toast has done its job
        hub.pageUdid = u;
        hub.trustUdid = u;
        hub.trustState = "";
        hub.trustNote = "";
        Bus.openSettings("phone");
        hub.sheetRequested("trust", u);
    }
    function openFolder(path) {
        Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(path)]);
    }

    // ── trust ────────────────────────────────────────────────────────────────────────────────────────────────
    function trust(u) {
        if (pairProc.running) return;
        hub.trustUdid = u;
        hub.trustState = "asking";
        hub.trustNote = "";
        pairProc.command = [hub.helper, "pair", u, "--wait", "120", "--interval", "2"];
        pairProc.running = true;
        pairPoll.restart();
    }
    function cancelTrust() {
        pairProc.running = false;
        pairPoll.stop();
        if (hub.trustState !== "trusted") hub.trustState = "";
    }
    Process {
        id: pairProc
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { j = null; }
                pairPoll.stop();
                if (!j) { if (hub.trustState === "asking" || hub.trustState === "pending") hub.trustState = ""; return; }
                hub.trustState = j.state === "trusted" ? "trusted" : (j.state === "locked" || j.state === "refused" || j.state === "gone") ? j.state
                               : j.state === "pending" ? "timeout" : "error";
                if (j.state === "unsupported") hub.trustNote = qsTr("This connection can't pair. Plug the phone straight into this computer, not through a dock.");
                hub.refresh();
            }
        }
        onExited: function (code) { if (code === 127) { hub.trustState = "error"; hub.trustNote = hub.errorText("helper"); } }
    }
    // the live answer while the phone shows its own alert (the helper writes pair-<udid>.json on every try)
    FileView {
        id: pairFile
        path: hub.trustUdid !== "" ? hub.stateDir + "/pair-" + hub.trustUdid + ".json" : ""
        printErrors: false
        onLoaded: {
            try {
                var j = JSON.parse(pairFile.text());
                if (pairProc.running && (j.state === "pending" || j.state === "locked")) hub.trustState = j.state;
            } catch (e) { }
        }
    }
    Timer { id: pairPoll; interval: 1000; repeat: true; onTriggered: pairFile.reload() }

    // ── back up ──────────────────────────────────────────────────────────────────────────────────────────────
    // A backup runs in its own session (setsid -f): it outlives a shell restart, and its last JSON line goes to a
    // file this side reads when the job file says it ended (or straight away, for a refusal like "busy").
    function _launch(kind, u, args) {
        var outf = hub.stateDir + "/ui-" + kind + "-" + u + ".out";
        launcher.command = ["sh", "-c",
            'out="$1"; shift; mkdir -p "${out%/*}"; : > "$out"; setsid -f sh -c \'out="$1"; shift; "$@" > "$out.tmp" 2>&1; mv "$out.tmp" "$out"\' sh "$out" "$@"',
            "phone-hub", outf, hub.helper].concat(args);
        // read the answer file only once the launcher has emptied it: the same path holds the LAST run's answer
        // until then (fence 12-11: a second backup read the first one's ok and missed its own "pair-locked")
        outPoll.file = "";
        launcher.pendingOut = outf;
        launcher.running = true;
        hub._launchAt = Date.now();
    }
    property real _launchAt: 0
    Process {
        id: launcher
        property string pendingOut: ""
        onExited: { outPoll.file = launcher.pendingOut; launcher.pendingOut = ""; }
    }
    function backup(u) {
        if (!hub.onCable(u)) { hub._setError(u, hub.errorText("not-connected")); return; }
        if (hub.busy()) { hub._setError(u, hub.errorText("busy")); return; }
        hub._setError(u, "");
        hub._setNote(u, "");
        // the "<name> connected · backing it up in 15 seconds" card has done its job (or is out of date): take it down
        autoTimer.cancelFor(u);
        Bus.toastWithdraw(qsTr("%1 connected").arg(hub.nameOf(u)));
        var m = hub.live; m[u] = { udid: u, state: "running", phase: "preparing", percent: 0, started: new Date().toISOString() }; hub.live = m;
        hub.seq++;                                          // the card turns into the backup on the click, not a second later
        hub._launch("backup", u, ["backup", u, "--dest", hub.backupDir]);
        hub.follow(u, "backup");
        hub._progressToast(u);
    }
    function stop(u) {
        if (stopProc.running) return;
        stopProc.udid = u;
        stopProc.command = [hub.helper, "stop", u];
        stopProc.running = true;
    }
    Process {
        id: stopProc
        property string udid: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { j = null; }
                if (j && !j.ok && j.error) hub._setNote(stopProc.udid, hub.errorText(j.error, j));
                hub._readJobNow(stopProc.udid);
            }
        }
    }

    // ── import (the organizer: plan → apply → verify) ───────────────────────────────────────────────────────
    function importOut(u) { return hub.stateDir + "/imports/" + u; }
    function importPlan(u) {
        if (hub.busy()) { hub._setError(u, hub.errorText("busy")); return; }
        hub._setError(u, "");
        var m = hub.liveImport; m[u] = { udid: u, state: "running", mode: "plan", started: new Date().toISOString() }; hub.liveImport = m;
        hub.seq++;
        hub._launch("import", u, ["import", u, "--vault", hub.vaultDir, "--out", hub.importOut(u)]);
        hub.follow(u, "import");
        hub.sheetRequested("import", u);
    }
    function importApply(u) {
        if (hub.busy()) { hub._setError(u, hub.errorText("busy")); return; }
        hub._setError(u, "");
        var m = hub.liveImport; m[u] = { udid: u, state: "running", mode: "apply", started: new Date().toISOString() }; hub.liveImport = m;
        hub.seq++;
        hub._launch("import", u, ["import", u, "--vault", hub.vaultDir, "--out", hub.importOut(u), "--apply"]);
        hub.follow(u, "import");
        Bus.toastProgress("phone-import-" + u, qsTr("Importing from %1").arg(hub.nameOf(u)),
                          qsTr("Copying new photos, videos and messages into the vault, each copy md5-checked."), -1, null);
    }
    function cancelImport(u) { hub.stop(u); }

    // ── following a running job: its file, once a second, only while it runs ───────────────────────────────
    function follow(u, kind) {
        hub.watchUdid = u;
        hub.watchKind = kind;
        jobPoll.restart();
    }
    FileView {
        id: jobFile
        path: hub.watchUdid === "" ? "" : hub.stateDir + "/jobs/" + (hub.watchKind === "import" ? "import-" : "") + hub.watchUdid + ".json"
        printErrors: false
        onLoaded: hub._takeJob(hub.watchUdid, hub.watchKind, jobFile.text())
    }
    FileView {
        id: outPoll
        property string file: ""
        path: outPoll.file
        printErrors: false
        onLoaded: hub._takeOut(outPoll.text())
    }
    Timer {
        id: jobPoll
        interval: 1000
        repeat: true
        running: hub.watchUdid !== ""
        property int quiet: 0
        onTriggered: { jobFile.reload(); if (outPoll.file !== "") outPoll.reload(); }
    }
    function _readJobNow(u) {
        if (hub.watchUdid === "") hub.follow(u, "backup");
        jobFile.reload();
    }
    // the launcher's own answer: a refusal ("busy", "pair-locked", "no-backup" …) never makes a running job
    function _takeOut(text) {
        var t = String(text || "").trim();
        if (t === "") return;
        var j = null;
        try { j = JSON.parse(t.split("\n").pop()); } catch (e) { return; }
        var u = hub.watchUdid;
        outPoll.file = "";
        if (!j || u === "") return;
        if (!j.ok && j.error && !j.job) {
            hub._setError(u, hub.errorText(j.error, j));
            if (hub.watchKind === "backup") {
                var m = hub.live; delete m[u]; hub.live = m;
                Bus.toastProgress("phone-backup-" + u, "", "", -3, null);
                if (hub.wantToast) Bus.announceWith(qsTr("%1 wasn't backed up").arg(hub.nameOf(u)), hub.errorText(j.error, j), "Phone", "notification",
                    [{ text: qsTr("Open"), invoke: function () { hub.openPage(u); } }], true);      // stays until it is read: an automatic backup fails with nobody watching
            } else {
                var mi = hub.liveImport; mi[u] = { udid: u, state: "failed", error: j.error, note: hub.errorText(j.error, j) }; hub.liveImport = mi;
                Bus.toastProgress("phone-import-" + u, "", "", -3, null);
            }
            hub.watchUdid = "";
            hub.refresh();
        }
    }
    property var _told: ({})
    function _takeJob(u, kind, text) {
        if (u === "") return;
        var j = null;
        try { j = JSON.parse(String(text)); } catch (e) { return; }
        if (!j || !j.state) return;
        // just launched: the file may still hold the LAST run's ending; wait for this run's own (20 s at most)
        if (hub._launchAt > 0) {
            var t = new Date(j.started || j.updated || 0).getTime();
            if (isFinite(t) && t >= hub._launchAt - 3000) hub._launchAt = 0;
            else if (Date.now() - hub._launchAt < 20000) return;
            else hub._launchAt = 0;
        }
        if (kind === "import") {
            var mi = hub.liveImport; mi[u] = j; hub.liveImport = mi;
            if (j.state !== "running") { hub.watchUdid = ""; hub._importEnded(u, j); hub.refresh(); }
        } else {
            var m = hub.live; m[u] = j; hub.live = m;
            if (j.state === "running") hub._progressToast(u);
            else { hub.watchUdid = ""; hub._backupEnded(u, j); hub.refresh(); }
        }
        hub.seq++;
    }
    function _once(key) { if (hub._told[key]) return false; var t = hub._told; t[key] = true; hub._told = t; return true; }
    function _progressToast(u) {
        var j = hub.jobFor(u) || {};
        var pct = Math.max(0, Math.min(100, Number(j.percent || 0)));
        var e = hub.eta(j);
        Bus.toastProgress("phone-backup-" + u,
            j.resumed_from ? qsTr("Backup resumed · %1").arg(hub.nameOf(u)) : qsTr("Backing up %1").arg(hub.nameOf(u)),
            // a resumed backup counts what is LEFT (idevicebackup2 starts its count again), so say so
            (pct > 0 ? (j.resumed_from ? qsTr("%1% of the rest").arg(pct) : pct + "%") : qsTr("Preparing"))
                + (e !== "" ? " · " + e : "") + " · " + qsTr("Don't unplug."),
            pct > 0 ? pct / 100 : -1, function () { hub.stop(u); });
    }
    function _backupEnded(u, j) {
        Bus.toastProgress("phone-backup-" + u, "", "", -3, null);
        if (!hub._once(u + "|" + j.state + "|" + (j.started || ""))) return;
        var name = hub.nameOf(u);
        if (j.state === "done") {
            hub._setNote(u, "");
            if (hub.wantToast) {
                var acts = [{ text: qsTr("Show backup"), invoke: function () { hub.openFolder(String(j.dest || hub.backupDir) + "/" + u); } }];
                if (!hub.importAfter && hub.canImport) acts.push({ text: qsTr("Import photos"), invoke: function () { hub.openPage(u); hub.importPlan(u); } });
                Bus.announceWith(qsTr("Safe to unplug"),
                    qsTr("%1 is backed up: %2, %3 files, checked.").arg(name).arg(hub.human(j.size)).arg(hub.count(j.files_received))
                    + (j.first_started || j.started ? " " + qsTr("It took %1.").arg(hub.took(j.first_started || j.started, j.finished)) : ""),
                    "Phone", "device-removed", acts, false);
            }
            if (hub.importAfter && hub.canImport) importLater.go(u);
        } else if (j.state === "paused") {
            if (hub.wantToast)
                Bus.announceWith(qsTr("Backup paused at %1%").arg(Number(j.percent || 0)),
                    qsTr("%1 was unplugged. Plug it back in to carry on. Nothing is lost.").arg(name), "Phone", "notification", [], false);
        } else if (j.state === "stopped") {
            hub._setNote(u, qsTr("Stopped at %1%. What was copied is kept; the next backup carries on from there.").arg(Number(j.percent || 0)));
        } else if (j.state === "failed") {
            hub._setError(u, String(j.error || qsTr("The backup didn't finish.")));
            if (hub.wantToast)
                Bus.announceWith(qsTr("%1 wasn't backed up").arg(name), String(j.error || ""), "Phone", "notification",
                    [{ text: qsTr("Try again"), invoke: function () { hub.backup(u); } },
                     { text: qsTr("Open"), invoke: function () { hub.openPage(u); } }], true);
        }
    }
    Timer { id: importLater; property string udid: ""; interval: 1500; function go(u) { importLater.udid = u; importLater.restart(); }
        onTriggered: if (importLater.udid !== "") hub.importApply(importLater.udid) }
    function _importEnded(u, j) {
        Bus.toastProgress("phone-import-" + u, "", "", -3, null);
        if (j.mode !== "apply" || !hub._once("imp|" + u + "|" + j.state + "|" + (j.started || ""))) return;
        if (j.state === "done" && hub.wantToast) {
            var n = 0;
            for (var k in j.categories || {}) if (k !== "messages") n += Number(j.categories[k].files || 0);
            Bus.announceWith(qsTr("%1 new photos and videos imported").arg(hub.count(n)),
                qsTr("Sorted into the vault from %1. %2 copies checked, %3 bad.").arg(hub.nameOf(u)).arg(hub.count(j.verified_ok)).arg(hub.count(j.verified_bad || 0)),
                "Phone", "notification",
                [{ text: qsTr("Open Photos"), invoke: function () { hub.openFolder(hub.vaultDir + "/Phone/Photos & Videos"); } },
                 { text: qsTr("See summary"), invoke: function () { hub.openPage(u); hub.sheetRequested("import", u); } }], false);
        } else if (j.state === "failed" && hub.wantToast) {
            Bus.announceWith(qsTr("Import didn't finish"), String(j.error || j.note || ""), "Phone", "notification",
                [{ text: qsTr("Open"), invoke: function () { hub.openPage(u); hub.sheetRequested("import", u); } }], true);
        }
    }

    // ── forget / rename ──────────────────────────────────────────────────────────────────────────────────────
    function forget(u) { actProc.udid = u; actProc.command = [hub.helper, "forget", u]; actProc.running = true; }
    function rename(u, name) {
        var n = String(name || "").trim().substring(0, 80);
        if (n === "") return;
        actProc.udid = u; actProc.command = [hub.helper, "rename", u, n]; actProc.running = true;
    }
    Process {
        id: actProc
        property string udid: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { j = null; }
                if (j && j.ok === false) hub._setNote(actProc.udid, hub.errorText(j.error, j));
                hub.refresh();
            }
        }
    }

    // ── browse (read-only AFC) ───────────────────────────────────────────────────────────────────────────────
    property string lsUdid: ""
    property string lsPath: "/"
    property var lsEntries: []
    property string lsError: ""
    readonly property bool lsBusy: lsProc.running
    function list(u, path) {
        hub.lsUdid = u;
        hub.lsPath = path || "/";
        hub.lsError = "";
        lsProc.running = false;
        lsProc.command = [hub.helper, "ls", u, hub.lsPath];
        lsProc.running = true;
    }
    Process {
        id: lsProc
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { j = null; }
                if (j && j.ok) { hub.lsEntries = hub.parseEntries(j.entries || []); hub.lsPath = String(j.path || hub.lsPath); }
                else { hub.lsEntries = []; hub.lsError = hub.errorText(j ? j.error : "afc", j); }
            }
        }
    }
    // afcclient prints either bare names or `ls -l`-style lines; both are read, and a name with no extension is
    // offered as a folder (a click on one that is a file says so instead of guessing)
    function parseEntries(lines) {
        var outl = [];
        for (var i = 0; i < lines.length; i++) {
            var s = String(lines[i]).replace(/\s+$/, "");
            if (s === "" || s === "." || s === "..") continue;
            var m = /^([dl-])[rwx-]{9}\s+\S+\s+\S+\s+\S+\s+(\d+)\s+\S+\s+\S+\s+\S+\s+(.+)$/.exec(s);
            if (m) { if (m[3] === "." || m[3] === "..") continue; outl.push({ name: m[3], dir: m[1] === "d", size: parseInt(m[2], 10) }); continue; }
            var dir = /\/$/.test(s) || !/\.[A-Za-z0-9]{1,5}$/.test(s);
            outl.push({ name: s.replace(/\/$/, ""), dir: dir, size: -1 });
        }
        outl.sort(function (a, b) { return a.dir !== b.dir ? (a.dir ? -1 : 1) : a.name.localeCompare(b.name); });
        return outl;
    }
    // copy off the phone: one file at a time, never over an existing file, stoppable between files
    property var pullQueue: []
    property int pullTotal: 0
    property int pullDone: 0
    property var pullResults: []
    property string pullDest: ""
    property bool pullStop: false
    readonly property bool pullBusy: pullProc.running || hub.pullQueue.length > 0
    function pull(u, remotes, dest) {
        if (hub.pullBusy || !remotes || remotes.length === 0) return;
        hub.pullDest = dest || (hub.copyDir + "/" + (hub.nameOf(u).replace(/[\/\x00]/g, "-").replace(/^[.\s]+/, "") || "Phone"));      // the phone picks its name: never "..", never hidden
        hub.pullQueue = remotes.slice(0);
        hub.pullTotal = remotes.length;
        hub.pullDone = 0;
        hub.pullResults = [];
        hub.pullStop = false;
        hub.lsUdid = u;
        hub._pullNext();
    }
    function stopPull() { hub.pullStop = true; }
    function _pullNext() {
        if (hub.pullStop || hub.pullQueue.length === 0) {
            var copied = hub.pullResults.filter(function (r) { return r.ok; }).length;
            hub.pullQueue = [];
            if (hub.pullTotal > 0)
                Bus.toastProgress("phone-pull", hub.pullStop ? qsTr("Copy stopped") : qsTr("Copied off %1").arg(hub.nameOf(hub.lsUdid)),
                                  qsTr("%1 of %2 copied to %3").arg(copied).arg(hub.pullTotal).arg(hub.pullDest), -2, null);
            return;
        }
        var q = hub.pullQueue.slice(0), r = q.shift();
        hub.pullQueue = q;
        pullProc.remote = r;
        pullProc.command = [hub.helper, "pull", hub.lsUdid, r, hub.pullDest];
        pullProc.running = true;
        Bus.toastProgress("phone-pull", qsTr("Copying off %1").arg(hub.nameOf(hub.lsUdid)),
                          qsTr("%1 of %2 · %3").arg(hub.pullDone + 1).arg(hub.pullTotal).arg(r.replace(/^.*\//, "")),
                          hub.pullTotal > 0 ? hub.pullDone / hub.pullTotal : -1, function () { hub.stopPull(); });
    }
    Process {
        id: pullProc
        property string remote: ""
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text).trim().split("\n").pop()); } catch (e) { j = null; }
                var res = hub.pullResults.slice(0);
                res.push({ remote: pullProc.remote, ok: !!(j && j.ok), error: j && !j.ok ? hub.errorText(j.error, j) : "",
                           size: j ? j.size : -1, md5: j ? j.md5 : "" });
                hub.pullResults = res;
                hub.pullDone++;
                Qt.callLater(hub._pullNext);
            }
        }
    }

    // ── scripting door: read the state, and the same entry points a click uses (nothing a click couldn't) ───────
    IpcHandler {
        target: "phonehub"
        function state(): string {
            return JSON.stringify({ enabled: hub.enabled, helperMissing: hub.helperMissing, devices: hub.devices.length,
                                    remembered: Object.keys(hub.remembered).length, watch: hub.watchUdid,
                                    trust: hub.trustUdid + ":" + hub.trustState, page: hub.pageUdid });
        }
        function open(udid: string): string { hub.openPage(udid); return "open"; }
        function sheet(kind: string, udid: string): string { hub.pageUdid = udid; hub.sheetRequested(kind, udid); return kind; }
        function refreshNow(): string { hub.refresh(); return "refresh"; }
        function trustAsk(udid: string): string { hub.askTrust(udid); return "trust"; }
        // the page's own buttons, by name (keyboard / script door; the same functions the buttons call)
        function act(verb: string, udid: string): string {
            if (verb === "backup") hub.backup(udid);
            else if (verb === "stop") hub.stop(udid);
            else if (verb === "import") hub.importPlan(udid);
            else if (verb === "apply") hub.importApply(udid);
            else if (verb === "files") hub.sheetRequested("files", udid);
            else if (verb === "organize") hub.organize(udid);
            else if (verb === "summary") hub.sheetRequested("import", udid);
            else return "unknown verb: " + verb;
            return verb;
        }
    }
}
