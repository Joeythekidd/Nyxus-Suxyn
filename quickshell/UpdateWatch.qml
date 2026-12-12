pragma Singleton
// Nyxus Suxyn — update count without asking. GAP-942 / WIP-526.
//
// nyxus-update-check already writes ~/.cache/nyxus/update-check.json and
// notifies. The Store sidebar already badges. This is the flyout / Start
// reader of that same file so a count exists without editing Bar.qml (BQ).
// FileView is inotify, not a poll.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Singleton {
    id: watch

    property int count: 0
    readonly property bool hasUpdates: count > 0

    // TRK-3215 — WHEN it was last checked, not just how many. The same file
    // already carries it: `nyxus-update-check` writes
    // `{"count": N, "checked": <epoch seconds>}`. Zero means the check has
    // never run on this machine (or the file is unreadable).
    //
    // TRK-3538 — every branch here is a fragment meant to follow a
    // "checked " prefix ("checked 5 min ago", "checked just now", "checked
    // never"). It used to return the standalone clause "never checked" for
    // the zero case, which read fine alone but stuttered wherever a caller
    // (Settings.qml's status strip, currently the only one) prepends its own
    // "checked ". Keep every branch a bare fragment so any future caller can
    // prepend "checked " without re-checking this file for the one outlier.
    property int checkedAt: 0
    readonly property string checkedLabel: {
        if (watch.checkedAt <= 0)
            return qsTr("never");
        var mins = Math.floor((Date.now() / 1000 - watch.checkedAt) / 60);
        if (mins < 0)
            return Qt.formatDateTime(new Date(watch.checkedAt * 1000), ("d MMM " + Prefs.timeFmt));
        if (mins < 1)
            return qsTr("just now");
        if (mins < 60)
            return mins + qsTr(" min ago");
        if (mins < 24 * 60)
            return Math.floor(mins / 60) + qsTr(" h ago");
        return Qt.formatDateTime(new Date(watch.checkedAt * 1000), ("d MMM " + Prefs.timeFmt));
    }
    readonly property string label: count <= 0
        ? "Updates"
        : (count === 1 ? "1 update" : count + " updates")

    function openStore() {
        Quickshell.execDetached(["nyxus-store", "--section", "updates"]);
    }
    function openSettings() {
        Bus.openSettings("updates");
    }
    function openBackup() {
        Bus.openSettings("backup");
    }
    function start() {}

    // ── the once-a-day "updates available" toast ────────────────────────────────────────────────
    // Reuses the check that already runs (nyxus-update-check writes the file above; the Store and
    // Settings publish their own live results): no new polling, no new process. `nyxus-update-check`
    // already announces a NEW set of updates itself, so this only covers what it stays quiet about:
    // the same backlog still waiting on a later day. A change in the count counts as announced.
    // The day it last spoke is remembered in ~/.cache/nyxus/update-toast.json (survives a restart).
    property int _seenCount: -1
    property string _toastDay: ""
    property bool _toastDayLoaded: false
    function _today() { return Qt.formatDate(new Date(), "yyyy-MM-dd"); }
    function _remind() {
        if (!watch._toastDayLoaded || watch.count <= 0)
            return;
        var today = watch._today();
        if (watch._toastDay === today)
            return;
        watch._toastDay = today;
        toastDayFile.setText(JSON.stringify({ day: today }));
        Bus.announceWith(watch.count === 1 ? qsTr("1 update available") : qsTr("%1 updates available").arg(watch.count),
                         qsTr("Open Store → Updates."), "Store", "notification",
                         [{ text: qsTr("Open Store"), invoke: function () { watch.openStore(); } }], false, false);
    }
    // a change in the count is announced by nyxus-update-check itself: count that as today's toast
    function _noteCount(n) {
        var changed = watch._seenCount >= 0 && n !== watch._seenCount;
        watch._seenCount = n;
        if (changed && n > 0 && watch._toastDayLoaded && watch._toastDay !== watch._today()) {
            watch._toastDay = watch._today();
            toastDayFile.setText(JSON.stringify({ day: watch._toastDay }));
        }
    }
    // let the file read, the settings (do-not-disturb) and the toast window settle first
    Timer { id: remindTimer; interval: 20000; onTriggered: watch._remind() }
    FileView {
        id: toastDayFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/update-toast.json"
        printErrors: false
        onLoaded: {
            try { watch._toastDay = String(JSON.parse(toastDayFile.text()).day || ""); } catch (e) { watch._toastDay = ""; }
            watch._toastDayLoaded = true;
            if (watch.count > 0) remindTimer.restart();
        }
        onLoadFailed: { watch._toastDay = ""; watch._toastDayLoaded = true; if (watch.count > 0) remindTimer.restart(); }
    }

    // QA 2026-11-20: Settings ▸ Updates said 0, the Home tile "Not checked
    // yet" and Condition "1 update ready" at the same moment: three readers,
    // three clocks. The two surfaces that run a live `nyxus-update --check`
    // now hand their result here, so this singleton is the one count every
    // surface shows until nyxus-update-check next rewrites its cache file.
    function publish(n) {
        var v = parseInt(n, 10);
        if (isNaN(v) || v < 0)
            return;
        watch.count = v;
        watch.checkedAt = Math.floor(Date.now() / 1000);
    }

    // ── restart to finish updating (Q-036 / upd-reboot-prompt) ───────────────────────────────────
    // An update that replaces the kernel, the NVIDIA driver or a core library is not finished until
    // the machine restarts: until then every new GPU program fails against the old loaded module.
    // updates-io.py `restartneeded` (read-only) says what is stale; this turns it into ONE toast
    // (Restart now / Tonight / Remind me later) and a persistent card in Settings > Updates, and
    // feeds the power menu's "Update and restart / shut down". Nothing here restarts by itself
    // except "Tonight", which restarts AT ONCE at 03:00 (no confirm card, no countdown: chosen
    // the time in advance), only if it is still within 5 minutes of that time AND the session has had no input
    // for 5 minutes (otherwise the Restart now / Tonight / Remind me later prompt shows). Apps are asked to
    // close and nothing is force-killed: if one holds back, the restart is skipped and a morning
    // notice says which app, and that the update still needs a restart.
    // how late a planned restart may still run by itself (and only if the machine has been idle for 5 minutes: `idle` below)
    readonly property int restartWindowSecs: 300
    // Is anybody at the machine? `ext-idle-notify-v1` through the compositor, 300 s, inhibitors RESPECTED: a playing
    // film (anything that took an idle inhibit) keeps this false, and any key / pointer input ends it at once.
    // (This was AwayWatch.idle; AwayWatch left the shell in the 12-06 stabilize, so the planned-restart timer
    // below threw a ReferenceError the first time it ran. Same rule, own monitor: nothing else is brought back.)
    // The timeout is armed when the monitor is created, so it is a constant for the life of the shell.
    readonly property bool idle: idleMon.isIdle
    IdleMonitor { id: idleMon; timeout: 300; respectInhibitors: true }
    property bool restartNeeded: false
    property bool restartChecked: false
    property string restartWhat: ""
    property string restartSig: ""
    property var restartReasons: []
    property bool restartShellOnly: false     // only the Qt toolkit changed: restarting the shell is enough
    readonly property int restartParts: {
        var seen = {}, n = 0;
        for (var i = 0; i < restartReasons.length; i++) { var w = String(restartReasons[i].what); if (!seen[w]) { seen[w] = 1; n++; } }
        return n;
    }
    readonly property bool pendingAny: restartNeeded || count > 0       // the power menu's "Update and ..." entries
    readonly property bool notifyRestart: SettingsStore.boolValue("notify_restart_prompt", true)
    readonly property real remindUntil: SettingsStore.numberValue("restart_remind_until", 0)
    readonly property real tonightAt: SettingsStore.numberValue("restart_tonight_at", 0)
    readonly property string promptedSig: SettingsStore.stringValue("restart_prompt_sig", "")
    readonly property string restartLine: restartNeeded ? qsTr("Restart to finish updating: %1").arg(restartWhat) : ""
    property bool updateBusy: false          // "Update and restart / shut down" is installing first
    property string updateThen: ""
    property string updateNote: ""

    function io() { return Quickshell.shellPath("updates-io.py"); }
    function checkRestart() { if (!restartProc.running) restartProc.running = true; }
    function _now() { return Math.floor(Date.now() / 1000); }
    function _cap(t) { t = String(t); return t.length ? t.charAt(0).toUpperCase() + t.slice(1) : t; }

    function restartNow() {
        SettingsStore.setValue("restart_tonight_at", 0);
        Bus.requestSessionEnd("restart");
    }
    function restartTonight() {
        var d = new Date();
        d.setHours(3, 0, 0, 0);
        if (d.getTime() <= Date.now() + 60000) d.setDate(d.getDate() + 1);
        SettingsStore.setValue("restart_tonight_at", Math.floor(d.getTime() / 1000));
        SettingsStore.setValue("restart_remind_until", 0);
        Bus.announceWith(qsTr("Restart planned for tonight"),
                         qsTr("Your computer will restart at %1 to finish updating. Cancel any time in Settings > Updates.")
                             .arg(Qt.formatDateTime(d, Prefs.timeFmt)), "Updates", "notification", [], false, false);
    }
    function cancelTonight() { SettingsStore.setValue("restart_tonight_at", 0); }
    function remindLater() {
        SettingsStore.setValue("restart_remind_until", watch._now() + 4 * 3600);
        SettingsStore.setValue("restart_tonight_at", 0);
    }

    // A planned restart that was skipped: remembered (key restart_skip_note = the app names, or "?"),
    // shown once in the morning (from 06:00), then forgotten.
    function _skipNotice() {
        var note = SettingsStore.stringValue("restart_skip_note", "");
        if (note === "" || !SettingsStore.loaded || new Date().getHours() < 6) return;
        SettingsStore.setValue("restart_skip_note", "");
        if (!watch.restartNeeded) return;                      // restarted by hand since: nothing to say
        var who = note === "?" ? "" : note;
        Bus.announceWith(qsTr("Tonight's restart did not happen"),
                         who !== "" ? qsTr("%1 would not close, so nothing was restarted. The update still needs a restart.").arg(who)
                                    : qsTr("Something would not let the computer restart. The update still needs a restart."),
                         "Updates", "notification", [
            { text: qsTr("Restart now"), invoke: function () { watch.restartNow(); } },
            { text: qsTr("Tonight"), invoke: function () { watch.restartTonight(); } }
        ], true, true);
    }
    Connections {
        target: Bus
        function onSessionEndSkipped(id, names, why) {
            if (id !== "restart") return;
            var list = (names || []).map(String);
            var txt = list.length === 0 ? "?" : list.length === 1 ? list[0] : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
            SettingsStore.setValue("restart_skip_note", txt);
            watch._skipNotice();
        }
    }

    // ONE toast per set of stale parts; "Remind me later" brings it back after four hours
    function _restartPrompt() {
        watch._skipNotice();
        if (!watch.restartNeeded || !SettingsStore.loaded) return;
        if (watch.tonightAt > 0) return;                       // a restart is already planned
        var now = watch._now();
        var due = watch.remindUntil > 0 && now >= watch.remindUntil;
        if (watch.restartSig === watch.promptedSig && !due) return;
        if (watch.remindUntil > now) return;
        SettingsStore.setValue("restart_prompt_sig", watch.restartSig);
        SettingsStore.setValue("restart_remind_until", 0);
        if (!watch.notifyRestart) return;                      // off: the card in Settings still shows it
        Bus.announceWith(qsTr("Restart to finish updating"),
                         watch.restartParts > 1
                             ? qsTr("%1 were updated. Restart to use them.").arg(watch._cap(watch.restartWhat))
                             : qsTr("%1 was updated. Restart to use it.").arg(watch._cap(watch.restartWhat)),
                         "Updates", "notification", [
            { text: qsTr("Restart now"), invoke: function () { watch.restartNow(); } },
            { text: qsTr("Tonight"), invoke: function () { watch.restartTonight(); } },
            { text: qsTr("Remind me later"), invoke: function () { watch.remindLater(); } }
        ], true, false);
    }
    Process {
        id: restartProc
        command: ["python3", watch.io(), "restartneeded"]
        onExited: function (code) { if (code !== 0) console.warn("[UpdateWatch] restart check exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(this.text); } catch (e) { j = null; }
                watch.restartChecked = true;
                if (!j || !j.ok) return;                       // unreadable: keep what was known
                watch.restartNeeded = j.needed === true;
                watch.restartWhat = String(j.what || "");
                watch.restartSig = String(j.sig || "");
                watch.restartReasons = j.reasons || [];
                watch.restartShellOnly = j.shell_only === true;
                if (!watch.restartNeeded && (watch.tonightAt > 0 || watch.remindUntil > 0)) {
                    SettingsStore.setValue("restart_tonight_at", 0);      // the restart happened: forget the plan
                    SettingsStore.setValue("restart_remind_until", 0);
                }
                watch._restartPrompt();
            }
        }
    }
    Connections {
        target: SettingsStore
        function onLoadedChanged() { if (SettingsStore.loaded) watch._restartPrompt(); }
    }
    Timer { interval: 1200000; repeat: true; running: true; onTriggered: watch.checkRestart() }
    Timer { interval: 18000; running: true; onTriggered: watch.checkRestart() }          // once, soon after login
    // "Tonight": check once a minute only while a restart is planned
    Timer {
        interval: 60000; repeat: true; running: watch.tonightAt > 0
        onTriggered: {
            var now = watch._now();
            var at = watch.tonightAt;                          // read BEFORE clearing: tonightAt is a binding to the same key
            if (now < at) return;
            var late = now - at;
            // Q-036b: somebody is at the machine (input within the last 5 minutes, or something holds an idle
            // inhibit such as a film) and we are still inside the window: keep the plan and look again next
            // minute; the machine may go idle before the window closes. A restart is never sprung on a person.
            if (late <= watch.restartWindowSecs && !watch.idle && watch.restartNeeded) return;
            SettingsStore.setValue("restart_tonight_at", 0);
            if (!watch.restartNeeded) return;
            // missed the time (asleep, clock jumped) or the person is still using the machine: ask, don't restart
            if (late > watch.restartWindowSecs || !watch.idle) { SettingsStore.setValue("restart_prompt_sig", ""); watch._restartPrompt(); return; }
            Bus.requestSessionEndPlanned("restart");           // at once at the planned time (decision #46): apps asked to close, nothing force-killed
        }
    }

    // "Update and restart" / "Update and shut down" (power menu): install what is waiting FIRST, restart
    // only if that finished. Nothing waiting: it is just the restart / shut down.
    function updateThenEnd(id) {
        id = String(id);
        if (watch.updateBusy) return;
        if (watch.count <= 0) { Bus.requestSessionEnd(id); return; }
        watch.updateThen = id;
        watch.updateBusy = true;
        watch.updateNote = qsTr("Installing updates before the %1…").arg(id === "shutdown" ? qsTr("shut down") : qsTr("restart"));
        // a task card (leaves by itself when the update ends, either way), not a sticky toast
        Bus.toastProgress("update-first", qsTr("Updating first"), qsTr("Your computer will %1 when the updates are installed. Do not switch it off.")
                             .arg(id === "shutdown" ? qsTr("shut down") : qsTr("restart")), -1, null);
        updProc.running = true;
    }
    Process {
        id: updProc
        command: ["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; exec nyxus-update --yes']
        onExited: function (code) {
            var id = watch.updateThen;
            watch.updateBusy = false;
            watch.updateThen = "";
            Bus.toastProgress("update-first", "", "", -3, null);
            if (code === 0) {
                watch.updateNote = "";
                watch.count = 0;
                watch.checkRestart();
                Bus.requestSessionEnd(id);
            } else {
                watch.updateNote = qsTr("The update did not finish, so nothing was restarted.");
                Bus.announceWith(qsTr("Update did not finish"), qsTr("Nothing was restarted. Open Settings > Updates to see what happened."),
                                 "Updates", "notification", [
                    { text: qsTr("Open Updates"), invoke: function () { watch.openSettings(); } }
                ], false, true);
            }
        }
    }

    IpcHandler {
        target: "updatewatch"
        function check(): string { watch.checkRestart(); return "checking"; }
        function now(): string { watch.restartNow(); return "restart requested"; }
        function tonight(): string { watch.restartTonight(); return String(SettingsStore.numberValue("restart_tonight_at", 0)); }
        function later(): string { watch.remindLater(); return "later"; }
        function cancel(): string { watch.cancelTonight(); return "cancelled"; }
        function updateend(id: string): string { watch.updateThenEnd(id); return "started " + id; }
        function setcount(n: int): string { watch.count = n; return "count " + n; }
        function state(): string {
            return JSON.stringify({ needed: watch.restartNeeded, what: watch.restartWhat, sig: watch.restartSig, line: watch.restartLine,
                                    count: watch.count, tonight: watch.tonightAt, remind: watch.remindUntil, prompted: watch.promptedSig,
                                    busy: watch.updateBusy, note: watch.updateNote, any: watch.pendingAny });
        }
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/update-check.json"
        watchChanges: true
        printErrors: false
        onFileChanged: stateFile.reload()
        onLoaded: {
            try {
                var d = JSON.parse(stateFile.text());
                var n = parseInt(d.count, 10);
                watch._noteCount(isNaN(n) ? 0 : n);
                watch.count = isNaN(n) ? 0 : n;
                if (watch.count > 0 && watch._toastDayLoaded) remindTimer.restart();
                var c = parseInt(d.checked, 10);
                watch.checkedAt = isNaN(c) ? 0 : c;
            } catch (e) {
                watch.count = 0;
                watch.checkedAt = 0;
            }
        }
        onLoadFailed: {
            watch.count = 0;
            watch.checkedAt = 0;
        }
    }
}
