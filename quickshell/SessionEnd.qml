// Nyxus Suxyn — THE SESSION-END FLOW (audit G1 2026-12-02; sess-logout-confirm + pow-graceful 2026-12-04).
//
// ONE flow for every way out. The power menu, Start, the side panel, Settings, Super+Shift+M,
// Ctrl+Alt+Delete and the power button all call Bus.requestSessionEnd(id) (in the shell) or
// `scripts/nyxus-session-end ask <id>` (keybinds), which lands here as `qs ipc call session request`.
//
//   1. CONFIRM  (like GNOME's "You will be logged out automatically in 60 seconds")
//      A modal card: "Log out now?" / "Restart now?" / "Shut down now?", the open apps that will be
//      asked to close, a 60 s countdown (Settings: session_confirm_secs, 0 = never by itself).
//      Enter = the action, Esc / a click outside = Cancel. Settings: session_confirm = false skips it.
//   1b. LONG JOBS (T-0295)  a backup, a restore or an update that is running is asked about first, whatever
//      session_confirm says: which one runs, and Wait (Esc, Enter, W: nothing ends, the job goes on), Stop it
//      (only a job that can be stopped safely) or "<Action> anyway" (danger: two presses). The power menu names
//      the jobs as it opens and hands its press over to this one card; LongJobs below is what knows them all.
//   2. INHIBITORS  systemd block inhibitors that hold a shutdown (a backup, an update) are listed in the
//      card ("Backup is running — Saving snapshot"); the countdown stops; the choices are Wait (Nyxus
//      carries on by itself when it is done), Cancel, or "<Action> anyway" (danger: two presses).
//   3. CLOSE    Bus.sessionEnding() — every Nyxus app with a pending write flushes NOW (Notes, Settings,
//      Calculator, Reader, sticky notes) and the Screenshot editor asks about unsaved marks. Every app
//      window (Hyprland clients; the shell's own windows excepted) is asked to close ONCE:
//      `closewindow address:…`, exactly like its own ✕ — never killed.
//   4. WAIT     A card at the top of the screen (it never covers the desktop: the save dialogs it waits
//      for must stay usable) lists what is still open: "Waiting for Writer — it is asking you something".
//      Nyxus apps with work in flight (a Files copy, unsaved marks) HOLD the end the same way
//      (Bus.holdSession). After session_close_wait s: "N apps are still open" with Cancel and
//      "<Action> anyway". Clicking a row brings that window forward. Nothing ever auto-forces.
//   5. QUIT     apps whose windows are gone but whose process stays (tray apps) get SIGTERM and
//      session_term_wait s (default 5) to finish.
//   6. GO       Restart / Shut down: `systemctl reboot|poweroff` (refusals are shown, never swallowed).
//      Log out: `scripts/nyxus-session-end final logout` — ends Hyprland, then the login session, so
//      systemd gives whatever is left a SIGTERM before anything harder.
//
// LOCKOUT CARE (nothing here may leave you unable to log out or shut down): if this file fails to load,
// Bus.requestSessionEnd runs the old direct action; if the shell does not answer a keybind,
// nyxus-session-end shows a plain hyprland-dialog instead, then the direct action; if the system does
// not act, the card says so and offers "<Action> now", the old direct action.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

Scope {
    id: se

    // idle | confirm | looking | waitinhib | closing | blocked | quitting | going | stuck
    property string phase: "idle"
    property var req: null              // { id, label, at }
    property var sent: ({})             // address -> true: windows already asked to close (never twice)
    property var apps: []               // [{ key, name, icon, cls, pid, windows: [{address, title}] }]
    property var firstPids: ({})        // pid -> app name, for the SIGTERM grace
    property var strays: []             // names of apps that got SIGTERM
    property int firstCount: 0          // windows open when the end began
    property real startedAt: 0
    property real nowMs: 0
    property bool firstPoll: true
    property bool planned: false        // an unattended end (Restart tonight): no confirm, skipped if anything holds back
    property bool forced: false         // "anyway" past an inhibitor: systemctl --check-inhibitors=no
    property int countLeft: 0
    property var inhib: []              // [{ who, why, what, uid, pid }] blocking THIS action
    property string stuckWhy: ""
    property string myUid: ""
    property var past: []               // kinds of long jobs the person has already said "anyway" to
    property bool jobSeen: false        // this card has shown a long job: from then on nothing happens by itself
    property string finalNext: ""       // the last look before the end: "" | quit | go

    readonly property var jobs: longJobs.rowsFor(se.rid)
    readonly property var newJobs: se.jobs.filter(function (j) { return se.past.indexOf(j.kind) < 0; })
    onJobsChanged: if (se.phase === "confirm" && se.jobs.length > 0) se.jobSeen = true
    readonly property bool held: se.jobs.length > 0 || se.inhib.length > 0

    readonly property bool askFirst: SettingsStore.value("session_confirm", true) !== false
    readonly property int countdownSecs: {
        var v = Number(SettingsStore.value("session_confirm_secs", 60));
        return isNaN(v) ? 60 : Math.max(0, Math.min(300, Math.round(v)));
    }
    readonly property int graceSecs: Math.max(2, Math.min(120, Number(SettingsStore.value("session_close_wait", 8)) || 8))
    readonly property int termSecs: Math.max(1, Math.min(30, Number(SettingsStore.value("session_term_wait", 5)) || 5))
    readonly property string script: Quickshell.shellPath("scripts/nyxus-session-end")

    readonly property var holds: {
        var h = Bus.sessionHolds, out = [];
        for (var k in h) out.push(h[k]);
        return out;
    }
    readonly property int openWindows: {
        var n = 0;
        for (var i = 0; i < se.apps.length; i++) n += se.apps[i].windows.length;
        return n;
    }
    readonly property int pending: se.apps.length + se.holds.length
    readonly property real waitFrac: se.phase === "closing"
        ? Math.max(0, Math.min(1, (se.nowMs - se.startedAt) / (se.graceSecs * 1000))) : 1
    readonly property string verb: se.req ? se.req.label : ""
    readonly property string rid: se.req ? se.req.id : ""
    readonly property bool modal: se.phase === "confirm"
    readonly property bool topCard: se.phase !== "idle" && se.phase !== "confirm" && se.phase !== "looking"

    Component.onCompleted: {
        Bus.sessionEndAlive = true;
        uidProc.running = true;
        pkProbe.running = true;
    }
    Component.onDestruction: {
        Bus.sessionEndAlive = false;
        pkInhib.running = false;         // a shell reload must not leave an orphan power-key inhibitor behind
    }

    Connections {
        target: Bus
        function onSessionEndReqChanged() { if (Bus.sessionEndReq) se.request(Bus.sessionEndReq.id, Bus.sessionEndReq.planned === true); }
        function onLogindPolicyChanged() { pkProbe.running = false; pkProbe.running = true; }
    }

    function labelFor(id) {
        return id === "logout" ? qsTr("Log out") : id === "shutdown" ? qsTr("Shut down") : qsTr("Restart");
    }

    // ── 1. the request ───────────────────────────────────────────────────
    function request(id, planned) {
        id = String(id);
        if (["logout", "restart", "shutdown", "firmware"].indexOf(id) < 0) return "unknown " + id;
        if (se.phase === "going") return "going";
        if (se.phase === "looking") return "closing";
        if (se.phase === "closing" || se.phase === "blocked" || se.phase === "quitting") return "busy " + se.phase;
        Bus.powerOpen = false;
        se.req = { id: id, label: se.labelFor(id), at: Date.now() };
        se.forced = false;
        se.planned = planned === true;
        se.inhib = [];
        se.apps = [];
        se.strays = [];
        se.past = [];
        se.jobSeen = false;
        se.finalNext = "";
        longJobs.told = "";
        if (se.planned) {
            console.info("[SessionEnd] request " + id + " (planned: no confirm, no countdown; skipped if an app or a long job holds back)");
            se.proceed();
            return "closing";
        }
        console.info("[SessionEnd] request " + id + (se.askFirst ? " (confirm first)" : " (no confirm: setting)"));
        if (!se.askFirst) {
            se.proceed();
            return "closing";
        }
        se.showCard();
        return "confirm";
    }
    function showCard() {
        se.finalNext = "";
        se.countLeft = se.countdownSecs;
        se.phase = "confirm";
        if (se.jobs.length > 0) se.jobSeen = true;
        countT.restart();
        se.pollInhib();
        se.poll();                       // the open apps, shown in the card (nothing is closed yet)
        tick.start();
        Qt.callLater(function () { confirmCard.forceActiveFocus(); });
    }
    // Every way into closing the apps passes here: one fresh look at the long jobs, then on, or the question.
    function proceed() {
        countT.stop(); inhibT.stop();
        se.phase = "looking";
        longJobs.look();
    }
    // the same look once more when the apps are closed: that can be long after the first one
    function lastLook(next) {
        tick.stop();
        se.finalNext = next;
        longJobs.look();
    }
    function looked() {
        if (se.phase !== "looking" && se.finalNext === "") return;
        var next = se.finalNext;
        se.finalNext = "";
        if (se.newJobs.length > 0) {
            console.info("[SessionEnd] " + se.rid + ": still running: " + se.newJobs.map(function (j) { return j.kind; }).join(", "));
            if (se.planned) { se.skipPlanned("busy"); return; }
            se.showCard();
        } else if (next === "quit") se.quitApps();
        else if (next === "go") se.go();
        else se.beginClosing();
    }
    // an update holds logind's shutdown lock, so going past it has to say so
    function pastSystem(kinds) { return kinds.indexOf("update") >= 0 || kinds.indexOf("rollback") >= 0; }
    // Enter / the action button in the card
    function confirmGo() {
        if (se.phase !== "confirm" && se.phase !== "waitinhib") return;
        if (se.inhib.length > 0) {
            se.forced = true;
            console.info("[SessionEnd] " + se.rid + " anyway, past: "
                         + se.inhib.map(function (b) { return b.who; }).join(", "));
        }
        if (se.jobs.length > 0) {
            se.past = se.jobs.map(function (j) { return j.kind; });
            if (se.pastSystem(se.past)) se.forced = true;
            console.info("[SessionEnd] " + se.rid + " anyway, past: " + se.past.join(", "));
            se.beginClosing();
            return;
        }
        se.proceed();
    }
    // Enter never cuts a long job off: with one running it means Wait, like Esc
    function cardEnter() { if (se.jobs.length > 0) se.cancel(); else goBtn.press(); }
    function cardWait() { if (se.jobs.length > 0) se.cancel(); else se.waitInhib(); }
    function waitInhib() {
        if (se.phase !== "confirm" || se.inhib.length === 0 || se.jobs.length > 0) return;
        console.info("[SessionEnd] waiting for " + se.inhib.map(function (b) { return b.who; }).join(", "));
        countT.stop();
        se.phase = "waitinhib";
        inhibT.restart();
    }
    function cancel() {
        if (se.phase === "idle" || se.phase === "going") return;
        console.info("[SessionEnd] cancelled in " + se.phase + "; " + se.openWindows + " window(s) left open");
        se.reset();
    }
    function dismiss() { se.reset(); }
    // a planned end that cannot go ahead safely: stop, leave every window as it is, tell the shell
    function skipPlanned(why) {
        var id = se.rid, names = se.apps.map(function (a) { return a.name; }).concat(se.holds.map(function (h) { return h.name; }));
        console.info("[SessionEnd] planned " + id + " skipped (" + why + "): " + names.join(", "));
        se.reset();
        Bus.sessionEndSkipped(id, names, why);
    }
    function reset() {
        se.planned = false;
        se.past = [];
        se.finalNext = "";
        longJobs.held = [];
        tick.stop(); countT.stop(); inhibT.stop(); stuckT.stop();
        if (termProc.running) termProc.running = false;
        se.phase = "idle";
        se.req = null;
        se.inhib = [];
        Bus.sessionEndReq = null;
    }

    // ── 3. close ─────────────────────────────────────────────────────────
    function beginClosing() {
        countT.stop(); inhibT.stop();
        se.sent = ({});
        se.apps = [];
        se.firstPids = ({});
        se.firstCount = 0;
        se.firstPoll = true;
        se.startedAt = Date.now();
        se.nowMs = se.startedAt;
        se.phase = "closing";
        console.info("[SessionEnd] " + se.rid + ": flushing Nyxus apps, asking windows to close");
        Bus.sessionEnding();
        flushT.restart();
        se.poll();
        tick.start();
    }
    // all windows and holds are gone: SIGTERM grace for what stayed behind, then go
    function allClosed() { se.lastLook("quit"); }
    function quitApps() {
        var pids = Object.keys(se.firstPids);
        if (pids.length === 0) { se.go(); return; }
        se.phase = "quitting";
        tick.stop();
        termProc.command = ["sh", "-c", se.termScript, "nyxus-session-end", String(se.termSecs)].concat(pids);
        termProc.running = true;
    }
    readonly property string termScript:
        'n=$1; shift; me=$(id -u); left=""\n'
      + 'for p; do [ -d /proc/$p ] || continue; [ "$(stat -c %u /proc/$p)" = "$me" ] || continue\n'
      + '  case "$(cat /proc/$p/comm)" in Hyprland|Xwayland|qs|quickshell|start-hyprland|greetd|systemd|sh|bash) continue;; esac\n'
      + '  left="$left $p"; done\n'
      + '[ -z "$left" ] && { echo none; exit 0; }\n'
      + 'echo "term$left"; kill -TERM $left\n'
      + 'i=0; while [ $i -lt $((n*4)) ]; do s=""; for p in $left; do kill -0 $p 2>/dev/null && s="$s $p"; done\n'
      + '  [ -z "$s" ] && { echo gone; exit 0; }; sleep 0.25; i=$((i+1)); done\n'
      + 'echo "left$s"\n'
    Process {
        id: termProc
        stdout: SplitParser {
            onRead: function (line) {
                line = String(line);
                if (line.indexOf("term ") === 0) {
                    var ns = [];
                    line.slice(5).trim().split(/\s+/).forEach(function (p) {
                        var n = se.firstPids[p];
                        if (n && ns.indexOf(n) < 0) ns.push(n);
                    });
                    se.strays = ns;
                    console.info("[SessionEnd] SIGTERM to background app(s) " + line.slice(5) + " (" + ns.join(", ") + ")");
                } else if (line.indexOf("left") === 0) {
                    console.info("[SessionEnd] still running after " + se.termSecs + " s:" + line.slice(4) + " — systemd ends them");
                } else if (line === "gone") {
                    console.info("[SessionEnd] background apps quit");
                }
            }
        }
        onExited: if (se.phase === "quitting") se.go()
    }

    // ── 6. go ────────────────────────────────────────────────────────────
    function go() {
        if (!se.req || se.phase === "going") return;
        tick.stop();
        se.phase = "going";
        se.stuckWhy = "";
        if (se.rid === "logout") {
            console.info("[SessionEnd] logout: " + se.script + " final logout");
            if (scriptOk.ok) Quickshell.execDetached(["setsid", "-f", se.script, "final", "logout"]);
            else {
                console.warn("[SessionEnd] " + se.script + " missing: the direct log out");
                Quickshell.execDetached(Bus.sessionEndDirectArgv("logout"));
            }
        } else {
            var argv = ["systemctl", se.rid === "shutdown" ? "poweroff" : "reboot"];
            if (se.rid === "firmware") argv.push("--firmware-setup");
            if (se.forced) argv.push("--check-inhibitors=no");
            console.info("[SessionEnd] " + se.rid + ": running " + JSON.stringify(argv)
                         + (se.openWindows > 0 ? " (" + se.openWindows + " window(s) still open: anyway)" : ""));
            actProc.command = argv;
            actProc.running = true;
        }
        stuckT.restart();
    }
    // "<Action> now": the old direct action, offered when the system did not act
    function goDirect() {
        if (!se.req) return;
        console.warn("[SessionEnd] " + se.rid + ": the direct action, from the stuck card");
        se.phase = "going";
        Quickshell.execDetached(Bus.sessionEndDirectArgv(se.rid));
        stuckT.restart();
    }
    Process {
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: function (code) {
            if (code !== 0 && se.phase === "going") {
                se.stuckWhy = String(actErr.text).trim();
                console.warn("[SessionEnd] " + JSON.stringify(actProc.command) + " refused (exit " + code + "): " + se.stuckWhy);
                stuckT.stop();
                if (se.planned) { se.skipPlanned("refused"); return; }
                se.phase = "stuck";
            }
        }
    }
    Process {
        id: scriptOk
        property bool ok: false
        running: true
        command: ["test", "-x", se.script]
        onExited: function (code) { scriptOk.ok = code === 0; if (code !== 0) console.warn("[SessionEnd] no " + se.script + " (logout falls back to the direct action)"); }
    }

    // ── timers ───────────────────────────────────────────────────────────
    Timer { id: flushT; interval: 700 }          // the shell's own saves land before anything ends
    Timer {
        id: tick
        interval: se.phase === "confirm" ? 2000 : 400     // the card only shows the open apps: no hurry
        repeat: true
        onTriggered: {
            se.nowMs = Date.now();
            if (!clientsProc.running) se.poll();
        }
    }
    Timer {
        id: countT
        interval: 1000
        repeat: true
        onTriggered: {
            if (se.phase !== "confirm") { stop(); return; }
            if (!inhibProc.running) se.pollInhib();
            if (se.countdownSecs === 0 || se.held || se.jobSeen) return;    // never by itself / held by an inhibitor or a long job
            se.countLeft = Math.max(0, se.countLeft - 1);
            if (se.countLeft === 0) {
                console.info("[SessionEnd] countdown reached 0: " + se.rid);
                se.proceed();
            }
        }
    }
    Timer {
        id: inhibT
        interval: 2000
        repeat: true
        onTriggered: {
            if (se.phase !== "waitinhib") { stop(); return; }
            if (!inhibProc.running) se.pollInhib();
        }
    }
    Timer {
        id: stuckT
        interval: 20000
        onTriggered: if (se.phase === "going") se.phase = "stuck"
    }

    // ── 2. inhibitors (logind ListInhibitors) ────────────────────────────
    function pollInhib() {
        inhibProc.running = false;
        inhibProc.running = true;
    }
    Process {
        id: inhibProc
        command: ["busctl", "--system", "--json=short", "call", "org.freedesktop.login1", "/org/freedesktop/login1",
                  "org.freedesktop.login1.Manager", "ListInhibitors"]
        stdout: StdioCollector { onStreamFinished: se.digestInhib(String(this.text)) }
    }
    function digestInhib(raw) {
        var rows = [];
        try { var j = JSON.parse(raw); rows = (j && j.data && j.data[0]) ? j.data[0] : []; } catch (e) { rows = []; }
        var out = [];
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];                    // [what, who, why, mode, uid, pid]
            if (!r || r.length < 6 || r[3] !== "block") continue;
            if (String(r[0]).split(":").indexOf("shutdown") < 0) continue;
            if (String(r[1]) === "nyxus-update") continue;             // LongJobs has it, as "An update is running"
            // log out ends only this user's things: a system job (an update) carries on
            if (se.rid === "logout" && String(r[4]) !== se.myUid) continue;
            out.push({ what: String(r[0]), who: String(r[1]), why: String(r[2]), uid: r[4], pid: r[5] });
        }
        var was = se.inhib.length;
        se.inhib = out;
        if (out.length !== was) console.info("[SessionEnd] blocking inhibitors: " + (out.length ? out.map(function (b) { return b.who + " (" + b.why + ")"; }).join(", ") : "none"));
        if (se.phase === "waitinhib" && out.length === 0) {
            console.info("[SessionEnd] the inhibitor is gone: carrying on");
            se.proceed();
        }
    }
    Process {
        id: uidProc
        command: ["id", "-u"]
        stdout: StdioCollector { onStreamFinished: se.myUid = String(this.text).trim() }
    }

    // ── 1b. the long jobs ────────────────────────────────────────────────
    LongJobs {
        id: longJobs
        watching: se.phase === "confirm"
        onAnswered: se.looked()
    }
    // What is running that should not be cut off: the shell's own list (UpdateWatch.activeJobs), and what that
    // list cannot know, because somebody else started it: the nightly backups and a backup from the USB notice or a
    // terminal (the lock their tool holds), and an update from the Store or a terminal (its shutdown lock).
    // It only looks. The tools' locks are read from /proc/locks and never taken, so a backup that starts at that
    // moment is not turned away.
    component LongJobs: Scope {
        id: lj
        property bool watching: false           // look now, and again every 2 s
        property var held: []                   // kinds the last look found
        property var asked: ({})                // kind -> true: asked to stop
        property string told: ""                // what became of the last one that went away
        property string trouble: ""             // a stop that did not work
        property var _was: ({})                 // kind -> it was in the shell's own list
        signal answered()

        readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/nyxus"
        readonly property var list: {
            const out = [], have = {};
            for (const j of UpdateWatch.activeJobs) {
                have[j.kind] = 1;
                out.push(lj.row(j.kind, (j.meta || {}).undo === true, j.startedAt, j.pct, false));
            }
            for (const h of lj.held) {
                const kind = h === "undo" ? "restore" : h === "store" ? "update" : h;
                if (have[kind] || h === "store" && have.rollback) continue;
                have[kind] = 1;
                out.push(lj.row(kind, kind === "restore" && lj.held.indexOf("undo") >= 0, 0, -1, h === "store"));
            }
            return out;
        }
        readonly property string kinds: lj.list.map(function (r) { return r.kind; }).join(" ")
        readonly property bool canStop: lj.list.some(function (r) { return r.canStop && !r.stopping; })
        readonly property bool stopping: lj.list.some(function (r) { return r.stopping; })

        // log out ends only this person's own things: an update that the system runs carries on
        function rowsFor(id) { return id === "logout" ? lj.list.filter(function (r) { return !r.outside; }) : lj.list; }
        function row(kind, undo, at, pct, outside) {
            const can = !undo && ["backup", "restore", "encrypted-backup", "encrypted-restore"].indexOf(kind) >= 0;
            const more = [lj.asked[kind] ? qsTr("Asked to stop. It is finishing what it is at.")
                          : !can ? qsTr("It can't be stopped safely part way.")
                          : kind.indexOf("backup") >= 0 ? qsTr("If it is stopped, nothing already saved is lost.")
                          : qsTr("If it is stopped, what it has put back so far stays.")];
            if (at > 0) more.push(qsTr("Started at %1").arg(Qt.formatDateTime(new Date(at * 1000), Prefs.timeFmt)));
            if (pct >= 0) more.push(pct + "%");
            return { kind: kind, title: lj.running(kind, undo), text: more.join(" · "), canStop: can, stopping: lj.asked[kind] === true, outside: outside };
        }
        function running(kind, undo) {
            return kind === "backup" ? qsTr("A backup is running")
                 : kind === "encrypted-backup" ? qsTr("An encrypted backup is running")
                 : kind === "restore" ? (undo ? qsTr("A restore is being undone") : qsTr("A restore is running"))
                 : kind === "encrypted-restore" ? qsTr("An encrypted restore is running")
                 : kind === "rollback" ? qsTr("An update is being undone") : qsTr("An update is running");
        }
        function ended(kind, own) {
            const name = kind === "backup" ? qsTr("The backup") : kind === "encrypted-backup" ? qsTr("The encrypted backup")
                       : kind === "restore" ? qsTr("The restore") : kind === "encrypted-restore" ? qsTr("The encrypted restore")
                       : kind === "rollback" ? qsTr("Undoing the update") : qsTr("The update");
            const j = own ? UpdateWatch.allJobs.find(function (x) { return x.kind === kind; }) : null;
            if (j && j.ok && !(j.result && j.result.ok === false)) return qsTr("%1 has finished.").arg(name);
            if (lj.asked[kind]) return qsTr("%1 was stopped.").arg(name);
            return j ? qsTr("%1 did not finish.").arg(name) : qsTr("%1 is no longer running.").arg(name);
        }
        onKindsChanged: {
            const now = lj.kinds === "" ? [] : lj.kinds.split(" "), was = lj._was, next = {};
            for (const k of now) next[k] = was[k] === true || UpdateWatch.activeJobs.some(function (j) { return j.kind === k; });
            const gone = Object.keys(was).filter(function (k) { return next[k] === undefined; });
            if (gone.length > 0) lj.told = gone.map(function (k) { return lj.ended(k, was[k]); }).join(" ");
            lj._was = next;
            if (gone.some(function (k) { return lj.asked[k]; })) Qt.callLater(lj._forget, gone);      // later: `list` reads `asked`
            if (gone.length > 0) lj.trouble = "";
        }
        onWatchingChanged: { lj.trouble = ""; if (lj.watching) { lj.told = ""; lj.look(); } else lj.held = []; }
        Connections { target: UpdateWatch; enabled: lj.watching; function onActiveJobsChanged() { lj.look(); } }
        Timer { interval: 2000; repeat: true; running: lj.watching; onTriggered: lj.look() }

        // One look at a time. It always ends in answered(): a look that hangs must not keep anybody from logging out.
        property bool _again: false
        function look() {
            if (lookProc.running) { lj._again = true; return; }
            lookProc.running = true;
            lateT.restart();
        }
        Timer {
            id: lateT
            interval: 2500
            onTriggered: { console.warn("[SessionEnd] looking for long jobs took too long: going by the shell's own list"); lookProc.running = false; lj._again = false; lj.answered(); }
        }
        // $1 = look | stop, $2 = the shell's jobs, $3 = the tools' state folder, then the kinds to stop
        readonly property string tool: `
            what=$1 jobs=$2 state=$3; shift 3
            # who holds this lock, as /proc/locks says: "kind pid"
            holder() {
                [ -e "$1" ] || return 0
                ino=$(stat -c %i "$1") || return 0
                while read -r _ type _ mode pid where _; do
                    [ "$type $mode" = "FLOCK WRITE" ] || continue
                    case "$where" in *:"$ino") ;; *) continue ;; esac
                    for fd in /proc/"$pid"/fd/*; do [ "$fd" -ef "$1" ] && break; done
                    [ "$fd" -ef "$1" ] || continue
                    [ -r "/proc/$pid/cmdline" ] || continue
                    case " $(tr '\\000' ' ' < "/proc/$pid/cmdline")" in
                        *" --dry-run "*) ;;
                        *"$2 run "*) echo "$3 $pid" ;;
                        *"$2 restore "*) echo "$4 $pid" ;;
                        *"$2 undo "*) echo "undo $pid" ;;
                    esac
                done < /proc/locks
            }
            # the shell's own jobs hold <kind>.lock for as long as they live
            own() {
                [ -e "$jobs/$1.lock" ] && [ -s "$jobs/$1.pid" ] || return 0
                (flock -s -n 9) 9>>"$jobs/$1.lock" && return 0
                jpid=$(cat "$jobs/$1.pid" 2>/dev/null)
                case "$jpid" in ''|*[!0-9]*|0|1) return 0 ;; esac
                [ -r "/proc/$jpid/cmdline" ] || return 0
                case " $(tr '\\000' ' ' < "/proc/$jpid/cmdline" 2>/dev/null) " in
                    *" nyxus-job ""$jobs"" ""$1"" "*) echo "$1 $jpid" ;;
                esac
            }
            all() {
                for k in update rollback backup restore encrypted-backup encrypted-restore; do own "$k"; done
                holder "$state/backup.lock" nyxus-backup backup restore
                holder "$state/restic-backup.lock" nyxus-restic-backup encrypted-backup encrypted-restore
            }
            tree() { echo "$1"; for c in $(pgrep -P "$1"); do tree "$c"; done; }
            if [ "$what" = look ]; then
                all
                timeout 1 busctl --system --json=short call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager ListInhibitors |
                    grep -q '"nyxus-update"' && echo "store 0"
                echo looked
                exit 0
            fi
            # stop: the same polite signal that stopping a service sends, to the job and what it started. Never a harder one.
            pidof() { echo "$found" | while read -r kind p; do [ "$kind" = "$1" ] && { echo "$p"; break; }; done; }
            found=$(all)
            for k; do
                case "$k" in backup|restore|encrypted-backup|encrypted-restore) ;; *) echo "refused $k"; continue ;; esac
                [ "$k" = restore ] && echo "$found" | grep -q "^undo " && { echo "refused $k"; continue; }
                pid=$(pidof "$k"); i=0
                while [ -z "$pid" ] && [ "$i" -lt 20 ]; do i=$((i + 1)); sleep 0.1; found=$(all); pid=$(pidof "$k"); done      # it is only just starting
                [ -n "$pid" ] || { echo "gone $k"; continue; }
                pids=$(tree "$pid")
                if kill -TERM "$pid"; then echo "asked $k"; else echo "refused $k"; continue; fi
                for p in $pids; do [ "$p" = "$pid" ] || [ ! -d "/proc/$p" ] || kill -TERM "$p"; done
            done
        `
        Process {
            id: lookProc
            command: ["/bin/sh", "-c", lj.tool, "long-jobs", "look", UpdateWatch.jobsDir, lj.stateDir]
            stdout: StdioCollector {
                id: lookOut
                onStreamFinished: {
                    const rows = String(this.text).trim().split("\n");
                    if (rows.indexOf("looked") < 0) return;                  // cut short: keep what was known
                    lj.held = rows.filter(function (r) { return r.indexOf(" ") > 0; }).map(function (r) { return r.split(" ")[0]; });
                }
            }
            onExited: {
                if (!lateT.running) return;                                  // too late: answered already
                lateT.stop();
                if (lj._again) { lj._again = false; Qt.callLater(lj.look); return; }
                Qt.callLater(lj.answered);
            }
        }
        function stop() {
            if (stopProc.running) return;
            const ks = lj.list.filter(function (r) { return r.canStop && !r.stopping; }).map(function (r) { return r.kind; });
            if (ks.length === 0) return;
            const a = Object.assign({}, lj.asked);
            for (const k of ks) a[k] = true;
            lj.asked = a;
            lj.trouble = "";
            console.info("[SessionEnd] asking to stop: " + ks.join(", "));
            stopProc.command = ["/bin/sh", "-c", lj.tool, "long-jobs", "stop", UpdateWatch.jobsDir, lj.stateDir].concat(ks);
            stopProc.running = true;
            slowT.restart();
        }
        function _forget(ks) {
            const a = Object.assign({}, lj.asked);
            for (const k of ks) delete a[k];
            lj.asked = a;
        }
        function _notStopped(ks) {
            if (ks.length === 0) return;
            lj._forget(ks);
            lj.trouble = qsTr("It has not stopped. It is still running.");
        }
        Process {
            id: stopProc
            stdout: StdioCollector {
                onStreamFinished: {
                    const rows = String(this.text).trim().split("\n");
                    lj._notStopped(rows.filter(function (r) { return r.indexOf("refused ") === 0; }).map(function (r) { return r.slice(8); }));
                    lj.look();
                }
            }
        }
        // still there half a minute later: say so, and offer the button again. Nothing harder is ever sent.
        Timer { id: slowT; interval: 30000; onTriggered: lj._notStopped(lj.list.filter(function (r) { return r.stopping; }).map(function (r) { return r.kind; })) }
    }

    // ── the power button ─────────────────────────────────────────────────
    // logind acts on the power key by itself. When its policy is to power off / restart, Nyxus holds
    // logind's handle-power-key inhibitor (as GNOME does), so the press reaches Hyprland's
    // XF86PowerOff bind -> `nyxus-session-end powerkey` -> here -> the confirm card. The inhibitor
    // dies with the shell (pdeathsig), so with no shell logind is back in charge: never a dead button.
    property string powerKeyPolicy: ""
    readonly property bool wantPowerKey: se.powerKeyPolicy === "poweroff" || se.powerKeyPolicy === "reboot"
    onWantPowerKeyChanged: { if (se.wantPowerKey) pkInhib.running = true; else pkInhib.running = false; }
    Process {
        id: pkProbe
        command: ["busctl", "--system", "--json=short", "get-property", "org.freedesktop.login1", "/org/freedesktop/login1",
                  "org.freedesktop.login1.Manager", "HandlePowerKey"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = "";
                try { v = String(JSON.parse(String(this.text)).data || ""); } catch (e) { v = ""; }
                if (v !== se.powerKeyPolicy) console.info("[SessionEnd] logind HandlePowerKey=" + (v || "(unread)"));
                se.powerKeyPolicy = v;
            }
        }
    }
    Process {
        id: pkInhib
        command: ["setpriv", "--pdeathsig", "TERM", "systemd-inhibit", "--what=handle-power-key", "--mode=block",
                  "--who=Nyxus", "--why=Nyxus asks before shutting down", "setpriv", "--pdeathsig", "TERM", "sleep", "infinity"]
        onExited: function (code) { if (se.wantPowerKey) { console.warn("[SessionEnd] power-key inhibitor ended (" + code + "), again in 10 s"); pkRetry.restart(); } }
    }
    Timer { id: pkRetry; interval: 10000; onTriggered: if (se.wantPowerKey && !pkInhib.running) pkInhib.running = true }
    function powerKey() {
        if (!pkInhib.running) return "ignored: logind handles the power key (" + (se.powerKeyPolicy || "unread") + ")";
        return se.request(se.powerKeyPolicy === "reboot" ? "restart" : "shutdown");
    }

    // ── clients ──────────────────────────────────────────────────────────
    function poll() {
        clientsProc.running = false;
        clientsProc.running = true;
    }
    Process {
        id: clientsProc
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector { onStreamFinished: se.digest(String(this.text)) }
    }
    function nameFor(cls, title) {
        var de = cls ? DesktopEntries.heuristicLookup(cls) : null;
        if (de && de.name) return { name: String(de.name), icon: String(de.icon || "") };
        var base = String(cls || title || qsTr("App"));
        base = base.split(".").pop();
        // T-0171: a window the lookup does not know is still found by its app id, as in the tray and the window list
        return { name: base.charAt(0).toUpperCase() + base.slice(1), icon: cls ? LookIcons.appIconOf(DesktopEntries.applications.values, cls, "") : "" };
    }
    // T-0171: the theme's own drawing of an app first, the same picture as on the bar and in Start; then the app's own file.
    function iconUrl(icon) {
        var ic = String(icon || "");
        if (ic === "") return "";
        var own = LookIcons.own(ic);
        if (own !== "") return own;
        return ic.charAt(0) === "/" ? "file://" + ic : Quickshell.iconPath(ic, true);
    }
    function digest(raw) {
        var preview = se.phase === "confirm" || se.phase === "waitinhib";
        if (!preview && se.phase !== "closing" && se.phase !== "blocked") return;
        var list = [];
        try { list = JSON.parse(raw); } catch (e) { list = []; }
        if (!Array.isArray(list)) list = [];
        var byKey = {}, order = [], toClose = [];
        for (var i = 0; i < list.length; i++) {
            var c = list[i] || {};
            var cls = String(c["class"] || c.initialClass || "");
            var addr = String(c.address || "");
            if (addr === "" || cls === "org.quickshell" || c.mapped === false) continue;
            if (!preview && se.firstPoll && !se.sent[addr]) toClose.push(addr);
            var key = cls + "|" + String(c.pid);
            if (!byKey[key]) {
                var nm = se.nameFor(cls, c.title);
                byKey[key] = { key: key, name: nm.name, icon: nm.icon, cls: cls, pid: c.pid, windows: [] };
                order.push(key);
            }
            byKey[key].windows.push({ address: addr, title: String(c.title || "") });
        }
        var out = [];
        for (var k = 0; k < order.length; k++) out.push(byKey[order[k]]);
        se.apps = out;
        if (preview) return;
        if (se.firstPoll) {
            se.firstPoll = false;
            se.firstCount = se.openWindows;
            var fp = {};
            for (var q = 0; q < out.length; q++) if (Number(out[q].pid) > 1) fp[String(out[q].pid)] = out[q].name;
            se.firstPids = fp;
            if (toClose.length > 0) {
                var parts = [];
                var s = se.sent;
                for (var j = 0; j < toClose.length; j++) {
                    parts.push("dispatch closewindow address:" + toClose[j]);
                    s[toClose[j]] = true;
                }
                se.sent = s;
                console.info("[SessionEnd] asked " + toClose.length + " window(s) to close");
                Quickshell.execDetached(HyprCompat.batchCommand(parts.join(" ; ")));
            }
        }
        if (out.length === 0 && se.holds.length === 0) {
            if (flushT.running) return;     // the next tick proceeds once the shell's own saves are down
            se.allClosed();
            return;
        }
        if (se.phase === "closing" && Date.now() - se.startedAt >= se.graceSecs * 1000) {
            if (se.planned) { se.skipPlanned("blocked"); return; }
            se.phase = "blocked";
            console.info("[SessionEnd] still open after " + se.graceSecs + " s: "
                         + out.map(function (a) { return a.name; }).concat(se.holds.map(function (h) { return h.name; })).join(", "));
        }
    }
    function focusApp(app) {
        if (!app) return;
        if (app.hold) { Bus.showSessionHold(app.key); return; }
        if (app.windows.length === 0) return;
        var w = app.windows[app.windows.length - 1];        // the newest window: a "Save changes?" sheet
        Quickshell.execDetached(HyprCompat.dispatchArgv("focuswindow address:" + w.address));
    }

    // ── words ────────────────────────────────────────────────────────────
    readonly property string confirmTitle: se.rid === "logout" ? qsTr("Log out now?")
                                         : se.rid === "shutdown" ? qsTr("Shut down now?")
                                         : se.rid === "firmware" ? qsTr("Restart to firmware settings?")
                                         : qsTr("Restart now?")
    readonly property string countText: {
        if (se.held) return longJobs.trouble !== "" ? longJobs.trouble : qsTr("Nothing happens by itself while this is running.");
        if (se.jobSeen) return longJobs.told;
        if (se.countdownSecs === 0) return "";
        var n = se.countLeft;
        if (se.rid === "logout") return n === 1 ? qsTr("You will be logged out automatically in 1 second.")
                                                : qsTr("You will be logged out automatically in %1 seconds.").arg(n);
        if (se.rid === "shutdown") return n === 1 ? qsTr("The computer will shut down automatically in 1 second.")
                                                  : qsTr("The computer will shut down automatically in %1 seconds.").arg(n);
        return n === 1 ? qsTr("The computer will restart automatically in 1 second.")
                       : qsTr("The computer will restart automatically in %1 seconds.").arg(n);
    }
    readonly property string appsText: {
        var n = se.apps.length + se.holds.length;
        if (n === 0) return qsTr("No apps are open.");
        return n === 1 ? qsTr("1 app is open. It is asked to close first, so it can save your work.")
                       : qsTr("%1 apps are open. They are asked to close first, so they can save your work.").arg(n);
    }
    readonly property string titleText: {
        if (se.phase === "waitinhib")
            return se.inhib.length === 1 ? qsTr("Waiting for %1 to finish").arg(se.inhib[0].who)
                                         : qsTr("Waiting for %1 jobs to finish").arg(se.inhib.length);
        if (se.phase === "blocked")
            return se.pending === 1 ? qsTr("1 app is still open") : qsTr("%1 apps are still open").arg(se.pending);
        if (se.phase === "quitting") return qsTr("Letting background apps finish");
        if (se.phase === "going") return se.rid === "logout" ? qsTr("Logging out…")
                                      : se.rid === "shutdown" ? qsTr("Shutting down…") : qsTr("Restarting…");
        if (se.phase === "stuck") return qsTr("%1 did not happen").arg(se.verb);
        return qsTr("Closing apps before you %1").arg(se.verb.toLowerCase());
    }
    readonly property string subText: {
        if (se.phase === "waitinhib")
            return qsTr("Nyxus will %1 by itself when it is done. You can keep working.").arg(se.verb.toLowerCase());
        if (se.phase === "blocked")
            return qsTr("They may have unsaved work. Click one to switch to it, or %1 anyway — anything unsaved in them is lost.").arg(se.verb.toLowerCase());
        if (se.phase === "quitting")
            return se.strays.length ? qsTr("Asked %1 to quit. A few seconds at most.").arg(se.strays.join(", "))
                                    : qsTr("A few seconds at most.");
        if (se.phase === "going") return qsTr("All apps are closed.");
        if (se.phase === "stuck")
            return se.stuckWhy !== "" ? qsTr("The system refused: %1").arg(se.stuckWhy)
                 : qsTr("The system did not act on the request. Something may be holding it (an update, a copy), or permission was refused.");
        return se.openWindows === 0 && se.holds.length === 0 ? qsTr("Saving Nyxus apps…")
             : se.pending === 1 ? qsTr("Asking 1 app to close. If it asks to save, answer it.")
             : qsTr("Asking %1 apps to close. If an app asks to save, answer it.").arg(se.pending);
    }
    // what holds this action: the long jobs, then the other systemd inhibitors
    readonly property var blockers: {
        var now = se.rid === "logout" ? qsTr("Logging out now may stop it.")
                : se.rid === "shutdown" ? qsTr("Shutting down now may interrupt it.")
                : qsTr("Restarting now may interrupt it.");
        return se.jobs.map(function (j) { return { title: j.title, text: j.text + "\n" + now }; })
            .concat(se.inhib.map(function (b) { return { title: qsTr("%1 is running").arg(b.who), text: (b.why !== "" ? b.why + " · " : "") + now }; }));
    }
    readonly property var rows: {
        var out = se.apps.slice();
        for (var i = 0; i < se.holds.length; i++) {
            var h = se.holds[i];
            out.push({ key: h.key, name: h.name, icon: h.icon, hold: true, reason: h.reason, windows: [] });
        }
        return out;
    }

    // ══ THE CONFIRM CARD (modal) ═════════════════════════════════════════
    PanelWindow {
        id: confirmWin
        visible: se.modal || confirmLinger.running
        Timer { id: confirmLinger; interval: Theme.durSink + 80 }
        Connections { target: se; function onModalChanged() { if (!se.modal) confirmLinger.restart(); } }
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: se.modal ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        WlrLayershell.namespace: "nyxus-session-confirm"
        mask: Region { width: se.modal ? confirmWin.width : 0; height: se.modal ? confirmWin.height : 0 }

        property real _p: se.modal ? 1 : 0
        Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: se.modal ? Theme.curveRise : Theme.curveSink } }

        Rectangle {
            anchors.fill: parent
            color: Theme.soften(Theme.void_, 0.78)
            opacity: confirmWin._p
        }
        // a click outside the card = Cancel (default-safe)
        MouseArea { anchors.fill: parent; onClicked: se.cancel() }

        FocusScope {
            id: confirmCard
            anchors.centerIn: parent
            anchors.verticalCenterOffset: (1 - confirmWin._p) * Theme.openRisePx
            opacity: confirmWin._p
            width: 560
            height: cCol.implicitHeight + 2 * Theme.s8
            focus: true
            Accessible.role: Accessible.Dialog
            Accessible.name: se.confirmTitle
            Accessible.description: se.countText

            Keys.onEscapePressed: function (ev) { se.cancel(); ev.accepted = true; }
            Keys.onReturnPressed: function (ev) { if (!ev.isAutoRepeat) se.cardEnter(); ev.accepted = true; }
            Keys.onEnterPressed: function (ev) { if (!ev.isAutoRepeat) se.cardEnter(); ev.accepted = true; }
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_W && !ev.isAutoRepeat && se.held) { se.cardWait(); ev.accepted = true; }
            }

            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r3
                floorOn: true
                floorAlpha: Theme.floorAlpha
                seam: true
            }
            BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
            MouseArea { anchors.fill: parent; onPressed: confirmCard.forceActiveFocus() }   // a click on the card is not "outside"

            ColumnLayout {
                id: cCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s8 }
                spacing: Theme.s5

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s6
                    // the glyph inside the countdown ring
                    Item {
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 56
                        Layout.preferredHeight: 56
                        Canvas {
                            id: ring
                            anchors.fill: parent
                            property real frac: se.countdownSecs > 0 && !se.held && !se.jobSeen ? se.countLeft / se.countdownSecs : 1
                            property color trackC: Theme.swSoft(Theme.seamInk, 0.55)
                            property color fillC: se.held ? Theme.swWarn : Theme.swWeave
                            onFracChanged: requestPaint()
                            onFillCChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d");
                                ctx.reset();
                                var c = width / 2, r = c - 2;
                                ctx.lineWidth = 2;
                                ctx.strokeStyle = trackC;
                                ctx.beginPath(); ctx.arc(c, c, r, 0, 2 * Math.PI); ctx.stroke();
                                ctx.strokeStyle = fillC;
                                ctx.lineCap = "round";
                                ctx.beginPath(); ctx.arc(c, c, r, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * frac); ctx.stroke();
                            }
                        }
                        SetGlyph { mx: Theme.mx
                            anchors.centerIn: parent
                            name: se.rid === "logout" ? "logout" : (se.rid === "shutdown" ? "power" : "restart")
                            size: Theme.iconRow
                            color: se.held ? Theme.swWarn : Theme.swBase
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            renderType: Theme.textCrisp
                            text: (se.verb || qsTr("Power")).toUpperCase()
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro * 2
                            color: Theme.swWeave
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: se.confirmTitle
                            font.family: Theme.fUiTitle
                            font.pixelSize: Theme.tTitle
                            font.weight: Font.Light
                            font.letterSpacing: Theme.trackTitle
                            color: Theme.swText
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: se.countText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            color: se.held ? Theme.swWarn : Theme.swBody
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                // the open apps (nothing is closed yet: this is what will be asked)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: se.appsText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.swLabel
                        wrapMode: Text.WordWrap
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        visible: se.rows.length > 0
                        Repeater {
                            model: se.rows.slice(0, 7)
                            delegate: Item {
                                id: chip
                                required property var modelData
                                width: chipRow.implicitWidth + 2 * Theme.s4
                                height: 30
                                SmoothRect {
                                    anchors.fill: parent
                                    radius: height / 2
                                    color: Theme.swSoft(Theme.swLit0, 0.06)
                                    border.width: 1
                                    border.color: chip.modelData.hold ? Theme.swSoft(Theme.swWarn, 0.55) : Theme.swSoft(Theme.seamInk, 0.45)
                                }
                                Row {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: Theme.s3
                                    Item {
                                        width: 16; height: 16
                                        anchors.verticalCenter: parent.verticalCenter
                                        Image {
                                            id: chipIcon
                                            anchors.fill: parent
                                            source: se.iconUrl(chip.modelData.icon)
                                            sourceSize: Qt.size(32, 32)
                                            visible: status === Image.Ready
                                            asynchronous: true
                                        }
                                        SetGlyph { mx: Theme.mx
                                            anchors.centerIn: parent
                                            visible: chipIcon.status !== Image.Ready
                                            name: chip.modelData.hold ? "warn" : "app"
                                            size: 14
                                            color: chip.modelData.hold ? Theme.swWarn : Theme.swBody
                                        }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        anchors.verticalCenter: parent.verticalCenter
                                        textFormat: Text.PlainText
                                        text: chip.modelData.hold ? chip.modelData.name + " · " + chip.modelData.reason
                                              : chip.modelData.windows.length > 1 ? qsTr("%1 · %2 windows").arg(chip.modelData.name).arg(chip.modelData.windows.length)
                                              : chip.modelData.name
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        color: chip.modelData.hold ? Theme.swWarn : Theme.swText
                                    }
                                }
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            visible: se.rows.length > 7
                            height: 30
                            verticalAlignment: Text.AlignVCenter
                            text: qsTr("and %1 more").arg(se.rows.length - 7)
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.swLabel
                        }
                    }
                }

                // the long jobs and the systemd inhibitors that hold this action
                Repeater {
                    model: se.blockers
                    delegate: Item {
                        id: ib
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredHeight: ibCol.implicitHeight + 2 * Theme.s4
                        SmoothRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.swSoft(Theme.swWarn, 0.08)
                            border.width: 1
                            border.color: Theme.swSoft(Theme.swWarn, 0.55)
                        }
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s4
                            spacing: Theme.s4
                            SetGlyph { mx: Theme.mx; Layout.alignment: Qt.AlignTop; name: "warn"; size: Theme.iconMenu; color: Theme.swWarn }
                            ColumnLayout {
                                id: ibCol
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: ib.modelData.title
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.Medium
                                    color: Theme.swText
                                    elide: Text.ElideRight
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: ib.modelData.text
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    color: Theme.swBody
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    spacing: Theme.s4
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: se.jobs.length > 0 ? qsTr("ESC WAIT") : se.inhib.length > 0 ? qsTr("W WAIT · ESC CANCEL")
                                                  : qsTr("ENTER %1 · ESC CANCEL").arg(se.verb.toUpperCase())
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.swLabel
                        elide: Text.ElideRight
                    }
                    SetButton {
                        id: cCancel
                        visible: se.jobs.length === 0
                        text: qsTr("Cancel")
                        onClicked: se.cancel()
                    }
                    SetButton {
                        id: cWait
                        visible: se.held
                        text: qsTr("Wait")
                        onClicked: se.cardWait()
                    }
                    SetButton {
                        id: cStop
                        visible: se.jobs.length > 0 && (longJobs.canStop || longJobs.stopping)
                        text: qsTr("Stop it")
                        busy: longJobs.stopping
                        busyText: qsTr("Stopping…")
                        doneText: text
                        onClicked: longJobs.stop()
                    }
                    SetButton {
                        id: goBtn
                        text: se.held ? qsTr("%1 anyway").arg(se.verb) : se.verb
                        primary: !se.held
                        danger: se.held
                        confirmText: qsTr("Press again to %1").arg(se.verb.toLowerCase())
                        onClicked: se.confirmGo()
                    }
                }
            }
        }
    }

    // ══ THE TOP CARD (waiting / closing / still open / going) ════════════
    PanelWindow {
        id: cardWin
        visible: se.topCard || lingerT.running
        Timer { id: lingerT; interval: Theme.durSink + 80 }
        Connections { target: se; function onTopCardChanged() { if (!se.topCard) lingerT.restart(); } }

        anchors { top: true; left: true; right: true }
        margins.top: Theme.s8
        implicitHeight: card.height + Theme.s8
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: se.topCard ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        WlrLayershell.namespace: "nyxus-session-end"
        mask: Region { item: card }

        property real _p: se.topCard ? 1 : 0
        Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: se.topCard ? Theme.curveRise : Theme.curveSink } }

        FocusScope {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            y: (1 - cardWin._p) * -Theme.openRisePx
            opacity: cardWin._p
            width: 500
            height: col.implicitHeight + 2 * Theme.s6
            focus: true
            Accessible.role: Accessible.Dialog
            Accessible.name: se.titleText
            Accessible.description: se.subText

            Keys.onEscapePressed: function (ev) { se.cancel(); ev.accepted = true; }
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_F && !ev.isAutoRepeat && (se.phase === "closing" || se.phase === "blocked" || se.phase === "waitinhib")) {
                    forceBtn.forceActiveFocus();
                    forceBtn.press();
                    ev.accepted = true;
                }
            }

            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r3
                floorOn: true
                floorAlpha: Theme.floorAlpha
                seam: true
            }
            BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
            MouseArea { anchors.fill: parent; onPressed: card.forceActiveFocus() }

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
                spacing: Theme.s4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s5
                    SetGlyph { mx: Theme.mx
                        Layout.alignment: Qt.AlignTop
                        name: se.phase === "waitinhib" ? "clock" : se.rid === "logout" ? "logout" : (se.rid !== "shutdown" ? "restart" : "power")
                        size: Theme.iconRow
                        color: se.phase === "blocked" || se.phase === "stuck" || se.phase === "waitinhib" ? Theme.swWarn : Theme.swBase
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            renderType: Theme.textCrisp
                            text: (se.verb || qsTr("Power")).toUpperCase()
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro * 2
                            color: Theme.swWeave
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: se.titleText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tHead
                            font.weight: Font.DemiBold
                            color: Theme.swText
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: se.subText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            color: Theme.swBody
                            wrapMode: Text.WordWrap
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: se.phase === "waitinhib"
                            text: se.inhib.map(function (b) { return b.who + (b.why !== "" ? " — " + b.why : ""); }).join("\n")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            color: Theme.swWarn
                            wrapMode: Text.WordWrap
                        }
                    }
                }

                // the wait, as a thin copper line that fills toward the "still open" question
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 2
                    visible: se.phase === "closing" || se.phase === "quitting"
                    radius: 1
                    color: Theme.swSoft(Theme.seamInk, 0.35)
                    Rectangle {
                        width: parent.width * (se.phase === "quitting" ? 1 : se.waitFrac)
                        height: parent.height
                        radius: 1
                        color: Theme.swWeave
                        Behavior on width { NumberAnimation { duration: 380 } }
                    }
                }

                // what is still open
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    visible: se.rows.length > 0 && (se.phase === "closing" || se.phase === "blocked")
                    Repeater {
                        model: se.rows.slice(0, 6)
                        delegate: Item {
                            id: row
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 44
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Switch to %1").arg(row.modelData.name)
                            Keys.onReturnPressed: se.focusApp(row.modelData)
                            Keys.onSpacePressed: se.focusApp(row.modelData)
                            readonly property bool askSave: row.modelData.windows.length > 1
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r2
                                color: rowHov.hovered || row.activeFocus ? Theme.swSoft(Theme.swLit0, 0.10) : "transparent"
                                border.width: row.activeFocus ? Theme.focusW : 1
                                border.color: row.activeFocus ? Theme.swWeave : Theme.swSoft(Theme.uiSeam, rowHov.hovered ? 0.6 : 0.25)
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s4
                                anchors.rightMargin: Theme.s4
                                spacing: Theme.s4
                                Item {
                                    Layout.preferredWidth: 24
                                    Layout.preferredHeight: 24
                                    Image {
                                        id: appIcon
                                        anchors.fill: parent
                                        source: se.iconUrl(row.modelData.icon)
                                        sourceSize: Qt.size(48, 48)
                                        visible: status === Image.Ready
                                        asynchronous: true
                                    }
                                    SetGlyph { mx: Theme.mx
                                        anchors.centerIn: parent
                                        visible: appIcon.status !== Image.Ready
                                        name: row.modelData.hold ? "warn" : "app"
                                        size: Theme.iconMenu
                                        color: row.modelData.hold ? Theme.swWarn : Theme.swBody
                                    }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: row.modelData.name
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        font.weight: Font.Medium
                                        color: Theme.swText
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: row.modelData.hold
                                              ? (se.phase === "blocked" ? qsTr("Waiting for %1 — %2").arg(row.modelData.name).arg(row.modelData.reason) : row.modelData.reason)
                                              : se.phase === "blocked"
                                              ? (row.askSave ? qsTr("Waiting for %1 — it is asking you something").arg(row.modelData.name)
                                                             : qsTr("Waiting for %1 — it may have unsaved work").arg(row.modelData.name))
                                              : (row.modelData.windows[row.modelData.windows.length - 1].title || qsTr("Closing…"))
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        color: se.phase === "blocked" ? Theme.swWarn : Theme.swLabel
                                        elide: Text.ElideRight
                                    }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    visible: row.modelData.windows.length > 1
                                    text: qsTr("%1 windows").arg(row.modelData.windows.length)
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.swLabel
                                }
                                SetGlyph { mx: Theme.mx; name: "right"; size: Theme.iconMenu; color: Theme.swLabel; visible: rowHov.hovered || row.activeFocus }
                            }
                            HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: se.focusApp(row.modelData) }
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: se.rows.length > 6
                        text: qsTr("and %1 more").arg(se.rows.length - 6)
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.swLabel
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s2
                    spacing: Theme.s4
                    visible: se.phase !== "going" && se.phase !== "quitting"
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: se.phase === "stuck" ? "" : qsTr("ESC CANCEL · F %1 ANYWAY").arg(se.verb.toUpperCase())
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.swLabel
                        elide: Text.ElideRight
                    }
                    SetButton {
                        id: cancelBtn
                        text: se.phase === "stuck" ? qsTr("Close") : qsTr("Cancel")
                        onClicked: se.phase === "stuck" ? se.dismiss() : se.cancel()
                    }
                    SetButton {
                        id: againBtn
                        visible: se.phase === "stuck"
                        text: qsTr("%1 now").arg(se.verb)
                        danger: true
                        confirmText: qsTr("Press again to %1").arg(se.verb.toLowerCase())
                        onClicked: se.goDirect()
                    }
                    SetButton {
                        id: forceBtn
                        visible: se.phase === "closing" || se.phase === "blocked" || se.phase === "waitinhib"
                        text: qsTr("%1 anyway").arg(se.verb)
                        confirmText: qsTr("Press again to %1").arg(se.verb.toLowerCase())
                        danger: true
                        onClicked: {
                            if (se.phase === "waitinhib") { se.forced = true; se.proceed(); }
                            else se.lastLook("go");
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        target: "session"
        // `qs ipc call session request logout|restart|shutdown|firmware` -> "confirm" (the card is up)
        function request(id: string): string { return se.request(id); }
        // `qs ipc call session state` -> "closing 2/3 apps=Firefox,Text Editor"
        function state(): string { return se.stateLine(); }
        function cancel(): string { se.cancel(); return se.phase; }
        // escape hatch (also after "going" when the system did not act): hide the card, forget the request
        function dismiss(): string { se.dismiss(); return se.phase; }
        // XF86PowerOff (hypr bind -> nyxus-session-end powerkey)
        function powerkey(): string { return se.powerKey(); }
    }
    function stateLine() {
        return se.phase + " " + se.openWindows + "/" + se.firstCount + " apps="
             + se.apps.map(function (a) { return a.name; }).join(",")
             + " holds=" + se.holds.map(function (h) { return h.key; }).join(",")
             + " inhib=" + se.inhib.map(function (b) { return b.who; }).join(",")
             + (se.phase === "confirm" ? " count=" + se.countLeft : "")
             + " jobs=" + se.jobs.map(function (j) { return j.kind; }).join(",")
             + " powerkey=" + (pkInhib.running ? "held" : "logind:" + (se.powerKeyPolicy || "?"));
    }
}
