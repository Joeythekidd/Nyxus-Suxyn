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
    property bool restartFailed: false
    property int restartTimeoutSecs: 15
    property int restartWatchdogMs: 20000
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
    function _clearRestartState(failed) {
        watch.restartChecked = !failed;
        watch.restartFailed = !!failed;
        watch.restartNeeded = false;
        watch.restartWhat = "";
        watch.restartSig = "";
        watch.restartReasons = [];
        watch.restartShellOnly = false;
    }
    function checkRestart() {
        if (restartProc.running)
            return;
        restartProc._resetRun();
        restartProc.running = true;
    }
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
        property bool _timedOut: false
        property bool _gotStdout: false
        property bool _gotExit: false
        property int _exitCode: -1
        property int _runId: 0
        property string _raw: ""
        command: ["timeout", "-k", "2", String(Math.max(1, watch.restartTimeoutSecs)),
                  "python3", watch.io(), "restartneeded"]

        function _resetRun() {
            restartProc._runId += 1;
            restartProc._timedOut = false;
            restartProc._gotStdout = false;
            restartProc._gotExit = false;
            restartProc._exitCode = -1;
            restartProc._raw = "";
        }

        function _settle() {
            if (restartProc._timedOut || !restartProc._gotExit || !restartProc._gotStdout)
                return;
            if (restartProc._exitCode === 124 || restartProc._exitCode === 137) {
                console.warn("[UpdateWatch] restart check timed out (code " + restartProc._exitCode + ")");
                watch._clearRestartState(true);
                return;
            }
            if (restartProc._exitCode !== 0) {
                console.warn("[UpdateWatch] restart check exited code " + restartProc._exitCode);
                watch._clearRestartState(true);
                return;
            }
            var j = null;
            try { j = JSON.parse(restartProc._raw); } catch (e) { j = null; }
            if (!j || !j.ok) {
                console.warn("[UpdateWatch] restart check returned an unreadable answer");
                watch._clearRestartState(true);
                return;
            }
            watch.restartFailed = false;
            watch.restartChecked = true;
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

        onExited: function (code) {
            if (restartProc._timedOut)
                return;
            restartProc._gotExit = true;
            restartProc._exitCode = code;
            restartProc._settle();
        }

        onRunningChanged: {
            if (restartProc.running)
                return;
            var rid = restartProc._runId;
            Qt.callLater(function () {
                if (restartProc._runId !== rid || restartProc.running || restartProc._timedOut)
                    return;
                if (!restartProc._gotExit) {
                    console.warn("[UpdateWatch] restart check could not be started");
                    watch._clearRestartState(true);
                } else if (!restartProc._gotStdout) {
                    restartProc._gotStdout = true;
                    restartProc._settle();
                }
            });
        }

        stdout: StdioCollector {
            onStreamFinished: {
                if (restartProc._timedOut)
                    return;
                restartProc._raw = String(this.text);
                restartProc._gotStdout = true;
                restartProc._settle();
            }
        }
    }
    Timer {
        id: restartWatchdog
        interval: watch.restartWatchdogMs
        repeat: false
        running: restartProc.running
        onTriggered: {
            if (!restartProc.running)
                return;
            restartProc._timedOut = true;
            restartProc.running = false;
            console.warn("[UpdateWatch] restart check timed out (watchdog)");
            watch._clearRestartState(true);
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

    // ══ JOBS THAT OUTLIVE THE WINDOW (audit B1) ═════════════════════════════════════════════════════
    // An update, a rollback, a backup or a restore used to be a Process inside a Settings page, so closing
    // Settings, or only opening another page, killed it half way. Each one now runs as the systemd user
    // unit nyxus-job-<kind>: neither the page nor this shell owns it. This singleton starts it, follows it,
    // and finds it again after the page, or the whole shell, comes back. All there is to know is on disk,
    // in ~/.local/state/nyxus/jobs:
    //   <kind>.json   {id, kind, state: running | ended, code, started, ended, pid, how, meta}
    //   <kind>.log    everything it printed (<kind>.old.log: the run before)
    //   <kind>.lock   held (flock) for as long as the job lives. A record that says "running" with nobody
    //                 holding the lock is a job that was killed or lost its power, not one still going.
    // Without a systemd user bus it runs detached (setsid) and is followed in the same way.
    readonly property string jobsDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/nyxus/jobs"

    // The job itself. Arguments: dir kind id how meta command...
    readonly property string jobRun: `
        dir=$1 kind=$2 id=$3 how=$4 meta=$5; shift 5
        mask=$(umask); umask 077
        exec 9>>"$dir/$kind.lock"
        flock -w 5 9 || exit 75
        at=$(date +%s)
        note() {
            printf '%s' '{"id":"'"$id"'","kind":"'"$kind"'","state":"'"$1"'","code":'"$2"',"started":'"$at"',"ended":'"$3"',"pid":'"$$"',"how":"'"$how"'","meta":'"$meta"'}' > "$dir/$kind.json.new" &&
                mv -f "$dir/$kind.json.new" "$dir/$kind.json"
        }
        note running null 0
        echo "$$" > "$dir/$kind.pid"
        (umask "$mask"; exec "$@") < /dev/null >> "$dir/$kind.log" 2>&1 9>&- &
        child=$!
        trap 'hit=1; kill "$child"' TERM INT HUP
        while :; do
            hit=; wait "$child"; code=$?
            [ -n "$hit" ] || break
        done
        note ended "$code" "$(date +%s)"
        exit "$code"
    `
    // Start one and return once it runs. Arguments: dir kind meta "kinds it must not run beside" jobRun command...
    // 75 = one of those is still going, 70 = it did not start. --expand-environment=no: systemd would
    // otherwise rewrite the dollar signs in the script.
    readonly property string jobStart: `
        dir=$1 kind=$2 meta=$3 not=$4 run=$5; shift 5
        mask=$(umask); umask 077
        mkdir -p "$dir" && exec 8>>"$dir/start.lock" || exit 70
        flock -w 10 8 || exit 75
        for k in $kind $not; do
            (flock -w 1 9) 9>>"$dir/$k.lock" || exit 75
        done
        if [ -e "$dir/$kind.log" ]; then mv -f "$dir/$kind.log" "$dir/$kind.old.log"; fi
        : > "$dir/$kind.log"
        rm -f "$dir/$kind.pid"
        id=$(date +%s)-$$
        env=
        for v in PATH HOME USER LOGNAME SHELL LANG LC_ALL LC_MESSAGES TZ XDG_CONFIG_HOME XDG_STATE_HOME XDG_CACHE_HOME XDG_DATA_HOME XDG_RUNTIME_DIR XDG_CURRENT_DESKTOP DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY DISPLAY SSH_AUTH_SOCK NYXUS_BIN_DIR; do
            if printenv "$v" > /dev/null; then env="$env --setenv=$v"; fi
        done
        unit() {
            systemd-run --user --collect --quiet --expand-environment=no --unit="nyxus-job-$kind" --description="NYXUS $kind" $env -- /bin/sh -c "$run" nyxus-job "$dir" "$kind" "$id" unit "$meta" "$@" 8>&-
        }
        unit "$@" || { sleep 0.5; unit "$@"; } ||
            (umask "$mask"; exec setsid -f /bin/sh -c "$run" nyxus-job "$dir" "$kind" "$id" detached "$meta" "$@") < /dev/null > /dev/null 2>&1 8>&- || exit 70
        i=0
        while [ ! -s "$dir/$kind.pid" ]; do
            i=$((i + 1)); [ "$i" -le 200 ] || exit 70
            sleep 0.1
        done
    `
    // Its record, its output (from the start, and on until it ends), its record again. Arguments: dir kind
    readonly property string jobFollow: `
        dir=$1 kind=$2
        [ -e "$dir/$kind.json" ] || exit 0
        printf '@nyxus-job@ '; cat "$dir/$kind.json"; echo
        if (flock -s -n 9) 9>>"$dir/$kind.lock"; then
            tail -n 400 "$dir/$kind.log"
        else
            echo '@nyxus-live@'
            tail -n +1 -s 0.2 --pid="$(cat "$dir/$kind.pid")" -f "$dir/$kind.log"
        fi
        (flock -s -w 5 9) 9>>"$dir/$kind.lock" || exit 0
        echo; printf '@nyxus-end@ '; cat "$dir/$kind.json"; echo
    `
    // Which kinds have a record, and which of those are running. Arguments: dir kind...
    readonly property string jobLook: `
        dir=$1; shift
        for k; do
            [ -e "$dir/$k.json" ] || continue
            if (flock -s -n 9) 9>>"$dir/$k.lock"; then echo "$k idle"; else echo "$k live"; fi
        done
    `

    component Job: Scope {
        id: job
        required property string kind
        required property var host                  // UpdateWatch: an inline component cannot see its ids
        property var not: []                        // the kinds it must not run beside
        property bool starting: false
        property bool live: false
        readonly property bool busy: job.starting || job.live
        property bool seen: false                   // this shell started it or watched it run
        property string phase: ""                   // how it came out: "" | ended | lost | refused
        readonly property bool ok: job.phase === "ended" && job.code === 0
        property int code: 0
        property real startedAt: 0
        property real endedAt: 0
        property var meta: ({})                     // what the page wrote down when it started it
        property var result: null                   // the JSON report it printed, if it prints one
        property string problem: ""                 // why it did not start
        property string lastLine: ""
        property int pct: -1
        readonly property ListModel lines: ListModel {}
        signal line(string text)                    // one line of plain output
        signal step(var v)                          // one line of JSON output
        signal finished()                           // it ended, was lost, or was refused

        function start(argv, meta) {
            if (job.busy)
                return false;
            job.lines.clear();
            job.result = null; job.problem = ""; job.lastLine = ""; job.phase = ""; job.pct = -1; job.code = 0;
            job.meta = meta || {};
            job.seen = true;
            job.starting = true;
            startProc.command = ["/bin/sh", "-c", job.host.jobStart, "job", job.host.jobsDir, job.kind,
                                 JSON.stringify(job.meta), job.not.join(" "), job.host.jobRun].concat(argv);
            startProc.running = true;
            return true;
        }
        function follow() {
            if (followProc.running)
                return;
            followProc.command = ["/bin/sh", "-c", job.host.jobFollow, "job", job.host.jobsDir, job.kind];
            followProc.running = true;
        }
        // seen and dealt with: the record is set aside, not deleted
        function forget() {
            if (job.busy)
                return;
            job.phase = ""; job.seen = false;
            Quickshell.execDetached(["mv", "-f", job.host.jobsDir + "/" + job.kind + ".json", job.host.jobsDir + "/" + job.kind + ".old.json"]);
        }
        function _record(text) {
            let r = null;
            try { r = JSON.parse(text); } catch (e) { r = null; }
            if (!r) return null;
            job.meta = r.meta || {};
            job.startedAt = Number(r.started) || 0;
            job.endedAt = Number(r.ended) || 0;
            return r;
        }
        function _take(text) {
            if (text.indexOf("@nyxus-job@ ") === 0) {
                job.lines.clear();
                job.result = null; job.lastLine = ""; job.pct = -1;
                job._record(text.slice(12));
            } else if (text === "@nyxus-live@") {
                job.phase = ""; job.seen = true; job.live = true; job.starting = false;
            } else if (text.indexOf("@nyxus-end@ ") === 0) {
                const r = job._record(text.slice(12));
                job.phase = r && r.state === "ended" ? "ended" : "lost";
                job.code = r && r.state === "ended" ? Number(r.code) : -1;
                if (!job.result) job.result = job._report();
                job.live = false; job.starting = false;
                job.finished();
            } else if (text.trim() !== "") {
                if (text.charAt(0) === "{") {
                    let v = null;
                    try { v = JSON.parse(text); } catch (e) { v = null; }
                    if (v) {
                        if (v.event === undefined || v.event === "done") job.result = v;
                        if (v.event === "line" && v.text) job.lastLine = String(v.text);
                        if (v.pct !== undefined) job.pct = Number(v.pct);
                        job.step(v);
                        return;
                    }
                }
                job.lastLine = text;
                job.lines.append({ line: text });
                while (job.lines.count > 400) job.lines.remove(0);
                job.line(text);
            }
        }
        // nyxus-undo prints its report over several lines: from the last line that is only a brace
        function _report() {
            const all = [];
            for (let i = 0; i < job.lines.count; i++) all.push(job.lines.get(i).line);
            const from = all.lastIndexOf("{");
            if (from < 0) return null;
            try { return JSON.parse(all.slice(from, all.lastIndexOf("}") + 1).join("\n")); } catch (e) { return null; }
        }
        Process {
            id: startProc
            stderr: StdioCollector { id: startErr }
            onExited: function (code) {
                if (code === 0) { job.follow(); return; }
                console.warn("[UpdateWatch] job " + job.kind + " did not start (" + code + ") " + String(startErr.text).trim().slice(-300));
                job.problem = code === 75 ? qsTr("Something else is still running. Wait for it to finish, then try again.")
                                          : qsTr("It could not be started, so nothing was changed.");
                job.phase = "refused"; job.starting = false;
                job.finished();
            }
        }
        Process {
            id: followProc
            stdout: SplitParser { onRead: function (text) { job._take(String(text)); } }
            onExited: if (job.busy) again.restart()     // the follower went, the job did not: pick it up again
        }
        Timer { id: again; interval: 1000; onTriggered: if (job.busy) job.follow() }
    }

    readonly property Job updateJob: Job { host: watch; kind: "update"; not: ["rollback"]; onFinished: watch._updateDone(); onLiveChanged: watch._updateFound() }
    readonly property Job rollbackJob: Job { host: watch; kind: "rollback"; not: ["update"]; onFinished: watch._jobDone(watch.rollbackJob, qsTr("Undo")) }
    readonly property Job backupJob: Job { host: watch; kind: "backup"; not: ["restore"]; onFinished: watch._jobDone(watch.backupJob, qsTr("Backup")) }
    readonly property Job restoreJob: Job { host: watch; kind: "restore"; not: ["backup"]; onFinished: watch._jobDone(watch.restoreJob, qsTr("Restore")) }
    readonly property Job vaultJob: Job { host: watch; kind: "encrypted-backup"; not: ["encrypted-restore"]; onFinished: watch._jobDone(watch.vaultJob, qsTr("Encrypted backup")) }
    readonly property Job vaultRestoreJob: Job { host: watch; kind: "encrypted-restore"; not: ["encrypted-backup"]; onFinished: watch._jobDone(watch.vaultRestoreJob, qsTr("Encrypted restore")) }
    readonly property var allJobs: [updateJob, rollbackJob, backupJob, restoreJob, vaultJob, vaultRestoreJob]
    readonly property var activeJobs: watch.allJobs.filter(function (j) { return j.busy; })
    // a page that is on screen shows the outcome itself: no toast then
    property bool updatesOpen: false
    property bool backupOpen: false

    // jobs that are already there: from before this shell started, or started by somebody else
    property bool _looked: false
    function lookForJobs() { if (!lookProc.running) lookProc.running = true; }
    Component.onCompleted: watch.lookForJobs()
    Process {
        id: lookProc
        command: ["/bin/sh", "-c", watch.jobLook, "job", watch.jobsDir].concat(watch.allJobs.map(function (j) { return j.kind; }))
        stdout: StdioCollector {
            onStreamFinished: {
                const rows = String(this.text).split("\n");
                for (const j of watch.allJobs)
                    if (!j.busy && (rows.indexOf(j.kind + " live") >= 0 || !watch._looked && rows.indexOf(j.kind + " idle") >= 0))
                        j.follow();
                watch._looked = true;
            }
        }
    }
    function _why(job) {
        const r = job.result || {};
        return String(job.problem || r.error || r.detail || (job.phase === "lost" ? qsTr("It was stopped before it finished.") : ""));
    }
    function _jobDone(job, name) {
        if (!job.seen || watch.backupOpen || job.kind === "rollback" && watch.updatesOpen) return;
        const good = job.ok && !(job.result && job.result.ok === false);
        const why = watch._why(job);
        Bus.announceWith(good ? qsTr("%1 finished").arg(name) : qsTr("%1 did not finish").arg(name),
                         good ? job.kind === "rollback" ? qsTr("Restart the computer to finish.")
                              : job.result && job.result.folder ? qsTr("Your files are in %1.").arg(job.result.folder) : String(job.meta.title || "")
                              : why !== "" ? why : qsTr("Open Settings to see what happened."),
                         "Settings", "notification", [
            { text: qsTr("Open"), invoke: function () { if (job.meta.from === "updates") watch.openSettings(); else watch.openBackup(); } }
        ], false, !good);
    }

    // "Update and restart" / "Update and shut down" (power menu): install what is waiting FIRST, restart
    // only if that finished. Nothing waiting: it is just the restart / shut down.
    function updateThenEnd(id) {
        id = String(id);
        if (watch.updateBusy) return;
        if (watch.count <= 0 && !watch.updateJob.busy) { Bus.requestSessionEnd(id); return; }
        watch._updateFirst(id);
        // one that is already installing is simply waited for
        watch.updateJob.start(["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; exec nyxus-update --yes'],
                              { from: "updates", title: qsTr("Installing updates"), then: id });
    }
    function _updateFirst(id) {
        watch.updateThen = id;
        watch.updateBusy = true;
        watch.updateNote = qsTr("Installing updates before the %1…").arg(id === "shutdown" ? qsTr("shut down") : qsTr("restart"));
        // a task card (leaves by itself when the update ends, either way), not a sticky toast
        Bus.toastProgress("update-first", qsTr("Updating first"), qsTr("Your computer will %1 when the updates are installed. Do not switch it off.")
                             .arg(id === "shutdown" ? qsTr("shut down") : qsTr("restart")), -1, null);
    }
    // the shell came back while "Update and restart" was still installing: the promise stands. Only for a job
    // that is running: a record of one that ended must never restart a computer somebody has just logged in to.
    function _updateFound() {
        const id = String(watch.updateJob.meta.then || "");
        if (watch.updateJob.live && id !== "" && !watch.updateBusy) watch._updateFirst(id);
    }
    function _updateDone() {
        const job = watch.updateJob, id = watch.updateThen;
        if (!job.seen) return;
        if (watch.updateBusy) {
            watch.updateBusy = false;
            watch.updateThen = "";
            Bus.toastProgress("update-first", "", "", -3, null);
        }
        if (job.ok) {
            watch.updateNote = "";
            watch.count = 0;
            watch.checkRestart();
            if (id !== "") Bus.requestSessionEnd(id);
            return;
        }
        if (id !== "") watch.updateNote = qsTr("The update did not finish, so nothing was restarted.");
        else if (watch.updatesOpen) return;
        Bus.announceWith(qsTr("Update did not finish"),
                         id !== "" ? qsTr("Nothing was restarted. Open Settings > Updates to see what happened.")
                                   : qsTr("Open Settings > Updates to see what happened."),
                         "Updates", "notification", [
            { text: qsTr("Open Updates"), invoke: function () { watch.openSettings(); } }
        ], false, true);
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
                                    busy: watch.updateBusy, note: watch.updateNote, any: watch.pendingAny,
                                    jobs: watch.activeJobs.map(function (j) { return j.kind; }) });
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
