pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Updates & backup ▸ Recovery.
//
// What Windows calls "Recovery" and macOS "Time Machine": go back to an earlier moment of the system,
// make a restore point of your own, put the Nyxus settings back to standard (with an undo), start the
// recovery menu on the next restart, and read the crash reports the computer wrote — all in this window.
//
// Where the work really happens (nothing here is root):
//   · listing         recovery-io.py `points` reads /.snapshots/N/info.xml (world-readable)
//   · browsing        RecoveryBrowser.qml + snapshots-io.py (bak-restore-ui): every restore point, opened read-only,
//                     single files/folders back in place (keep both / replace, undoable) or to a chosen folder;
//                     system files in place via `pkexec nyxus-recovery-helper restore-root`; "Restore yesterday"
//   · restore         `pkexec nyxus-undo preview|apply --pair N..LATEST` — the ONE restore path this build has
//                     (it saves a safety snapshot first, guards the kernel, and finishes at the next restart).
//                     What it leaves alone (passwords, saved networks, program data, home) is plan.kept
//   · restore point   `pkexec nyxus-recovery-helper snapshot-create root|home <comment>`
//   · recovery boot   `pkexec nyxus-recovery-helper boot-recovery-next` (grub-reboot, next restart only)
//   · reset settings  recovery-io.py settings-archive (tar.gz kept for good), then SettingsStore.resetAll()
//   · crash reports   recovery-io.py crashes / crash-text — local files only, nothing is sent anywhere
// Everything that changes the system asks twice (SetButton `danger`) and says in words what will change.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Recovery")
    blurb: qsTr("Go back to an earlier point, reset Nyxus settings, and read crash reports.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("recovery-io.py")).replace(/^file:\/\//, ""))
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    readonly property string helper: "/usr/local/libexec/nyxus-recovery-helper"
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }
    function exitText(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer in time. Nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        return qsTr("It stopped (%1). Nothing was changed.").arg(code);
    }
    // What a restore leaves as it is now, from nyxus-undo's plan.kept (the home folder has its own row). An installed
    // nyxus-undo from before these were kept sends no plan.kept and does put them back: then one row says that.
    function keptRows(plan) {
        return !plan ? [] : plan.kept ? plan.kept.filter(function (k) { return k.id !== "home"; }) : [{ id: "older" }];
    }
    function keptTitle(k) {
        return k.id === "older" ? qsTr("This goes back as well")
             : k.id === "accounts" ? qsTr("Passwords and accounts stay")
             : k.id === "networks" ? qsTr("Saved Wi-Fi and network connections stay")
             : k.id === "state" ? qsTr("What programs have saved stays")
             : String(k.label || k.id);
    }
    function keptText(k) {
        if (k.id === "older")
            return qsTr("Your password, accounts, saved Wi-Fi networks and saved program data go back too. Update Nyxus first if you want to keep them.");
        var t = k.id === "accounts" ? qsTr("You keep signing in with the password you use today, and every account stays.")
              : k.id === "networks" ? qsTr("None is forgotten, and no old one comes back.")
              : k.id === "state" ? qsTr("Bluetooth pairings, fingerprints, databases and other saved data stay as they are now. Only the records of what is installed go back.")
              : String(k.detail || "");
        if (k.changed > 0)
            t += " " + page.plural(k.changed, qsTr("1 file here is different from the restore point and is left alone."),
                                              qsTr("%1 files here are different from the restore point and are left alone."));
        return t + " · " + (k.where || []).join(", ");
    }

    // ── state ──────────────────────────────────────────────────────────────────
    property var rootPoints: []
    property var homePoints: []
    property bool rootReadable: true
    property bool homeReadable: true
    property int latest: 0
    property bool listRead: false
    // T-0242 fault 15: the NEWEST points read failed (dead reader or garbage). A dead first
    // read is not "listRead"; after a good one the stale counts stay, said as old.
    property bool pointsFail: false

    property int chosen: 0            // restore point picked for a restore
    property var plan: null           // nyxus-undo preview answer
    property string planHead: ""
    property string planDetail: ""
    property bool planBusy: false
    property int queued: 0            // point asked for while an earlier check was still running
    property bool restored: false
    property int wayBack: 0           // after a restore that went wrong: the restore point it saved just before
    property int applyMinutes: 0      // how long the running restore has been at it
    property string note: ""          // last result of "create a restore point"
    property string bootNote: ""
    property string bootState: ""     // "", "no-entry", "idle", "queued" (helper boot-state; "" = not asked)
    property bool bootEntry: true
    property string resetNote: ""
    property string lastArchive: ""
    property var archives: []
    property var crashes: []
    // T-0242: zero reports READ and a reader that DIED are different facts; only the first
    // may say "nothing has crashed" (the audit caught the page claiming it unread).
    property bool crashesRead: false
    property bool crashesFail: false
    property bool archRead: false
    property bool archFail: false
    property string crashDir: ""
    property string crashNote: ""
    property bool crashShowAll: false
    // the report open in the Crash reports card (PRP-0050): a crash notification's "View report" (Bus.showCrash, via
    // `qs ipc call recovery crash`) or View on a row. crashRep = recovery-io.py crash-report's answer.
    property string crashOpen: ""
    property var crashRep: null
    property string crashRepErr: ""
    property string _crashNext: ""

    function pointByNum(n) {
        for (var i = 0; i < page.rootPoints.length; ++i)
            if (page.rootPoints[i].num === n)
                return page.rootPoints[i];
        return null;
    }
    readonly property var chosenPoint: page.pointByNum(page.chosen)

    readonly property var shownCrashes: page.crashShowAll ? page.crashes : page.crashes.slice(0, 5)

    function reload() {
        pointsProc.running = true;
        crashProc.running = true;
        archProc.running = true;
        bootProc.running = true;
    }
    onReshown: { page.reload(); browser.reload(); }
    Component.onCompleted: { page.reload(); page.takeCrashFocus(); }

    function whenText(p) {
        // "2026-12-02 10:12" -> "Wed 2 Dec, 10:12"
        var d = new Date(String(p.date).replace(" ", "T"));
        return isNaN(d.getTime()) ? String(p.date) : Qt.formatDateTime(d, ("ddd d MMM, " + Prefs.timeFmt));
    }
    // ── processes ──────────────────────────────────────────────────────────────
    Process {
        id: pointsProc
        running: false
        command: ["python3", page.io, "points"]
        // T-0242 fault 15: a dead reader used to be worn as a read ("Home folder 0 restore
        // points"); a run that ends without a readable answer is a failed read instead.
        property bool answered: false
        onStarted: pointsProc.answered = false
        onExited: function (code) { if (code !== 0 || !pointsProc.answered) page.pointsFail = true; }
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() === "")
                    return;                        // the exit handler speaks for a dead reader
                try {
                    var v = JSON.parse(String(this.text));
                    page.rootPoints = v.root.points || [];
                    page.homePoints = v.home.points || [];
                    page.rootReadable = v.root.readable !== false;
                    page.homeReadable = v.home.readable !== false;
                    page.latest = v.latest || 0;
                    page.listRead = true;
                    page.pointsFail = false;
                    pointsProc.answered = true;
                } catch (e) { page.pointsFail = true; }   // garbage: the last good lists stay, said as old
            }
        }
    }
    Process {
        id: crashProc
        running: false
        command: ["python3", page.io, "crashes"]
        property bool answered: false
        onStarted: crashProc.answered = false
        // exit 0 with no output is a failed read too, not "Being read…" for ever (T-0242)
        onExited: function (code) { if (code !== 0 || !crashProc.answered) { page.crashesFail = true; page.crashesRead = false; } }
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() === "")
                    return;                        // the exit handler speaks for a dead helper
                crashProc.answered = true;
                try { var v = JSON.parse(String(this.text)); page.crashes = v.crashes || []; page.crashDir = v.dir || ""; page.crashesRead = true; page.crashesFail = false; }
                catch (e) { page.crashes = []; page.crashesFail = true; page.crashesRead = false; }
            }
        }
    }
    Process {
        id: archProc
        running: false
        command: ["python3", page.io, "settings-archives"]
        property bool answered: false
        onStarted: archProc.answered = false
        onExited: function (code) { if (code !== 0 || !archProc.answered) { page.archFail = true; page.archRead = false; } }
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() === "")
                    return;                        // the exit handler speaks for a dead helper
                archProc.answered = true;
                try { page.archives = JSON.parse(String(this.text)).archives || []; page.archRead = true; page.archFail = false; }
                // T-0242 fault 16: garbage after a good read kept archRead true, so the hero
                // said "0 · could not be read" — garbage un-reads the count as well
                catch (e) { page.archives = []; page.archFail = true; page.archRead = false; }
            }
        }
    }
    Process {
        id: bootProc
        running: false
        command: ["python3", page.io, "boot-state"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(String(this.text));
                    // unreadable grub.cfg (normal for a user) -> the entry is assumed there; the helper checks for real
                    page.bootEntry = v.readable === false ? true : !!v.entry;
                } catch (e) { page.bootEntry = true; }
            }
        }
    }

    // preview what a restore would change (needs a password: it reads the root snapshots)
    // Stop only reaches the user side: after the password the check runs on as root until it ends. So a new
    // request made meanwhile is remembered, and the old answer is thrown away when it arrives.
    function previewRestore(num) {
        if (applyProc.running) return;
        if (page.planBusy && page.chosen === num) return;   // already checking (or waiting for) this one
        if (!previewProc.running) { page.startPreview(num); return; }
        page.chosen = num; page.queued = num;
        page.plan = null; page.restored = false;
        page.planBusy = true;
        page.planHead = qsTr("Still finishing the previous check");
        page.planDetail = qsTr("The check for this restore point starts as soon as the earlier one is done.");
        previewProc.running = false;
    }
    function startQueued() { if (page.queued !== 0 && !previewProc.running) page.startPreview(page.queued); }
    function startPreview(num) {
        page.queued = 0;
        page.chosen = num;
        page.plan = null; page.restored = false; page.wayBack = 0; page.planHead = ""; page.planDetail = "";
        page.planBusy = true;
        page.planHead = qsTr("Checking what would change…");
        page.planDetail = qsTr("This compares the restore point with the running system, so it can take a few minutes.");
        previewProc.command = ["env", page.rootPath, "timeout", "-k", "5", "1200", "/usr/bin/pkexec", "nyxus-undo",
                               "preview", "--pair", num + "..0", "--json"];
        previewProc.running = true;
    }
    // No time limit here, unlike the check above: a restore stopped half-way is a mix of old and new system files.
    function startApply(pre, post) {
        if (applyProc.running) return;
        page.applyMinutes = 0;
        applyProc.command = ["env", page.rootPath, "/usr/bin/pkexec", "nyxus-undo",
                             "apply", "--pair", String(pre) + ".." + String(post), "--confirm", "--json"];
        applyProc.running = true;
    }
    function applyRestore() { if (page.plan) page.startApply(page.plan.pre, page.plan.post); }
    function applyWayBack() { if (page.wayBack !== 0) page.startApply(page.wayBack, 0); }
    function cancelRestore() {
        if (applyProc.running) return;   // the root restore carries on whatever this page shows
        if (previewProc.running) previewProc.running = false;
        page.queued = 0; page.planBusy = false; page.chosen = 0; page.plan = null; page.planHead = ""; page.planDetail = "";
        page.wayBack = 0;
    }

    Process {
        id: previewProc
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: previewProc.outText = String(this.text) }
        onExited: function (code) {
            if (page.queued !== 0) { Qt.callLater(page.startQueued); return; }   // this answer is for an earlier point
            page.planBusy = false;
            if (page.chosen === 0) return;   // cancelled while checking
            var v = null;
            try { v = JSON.parse(previewProc.outText); } catch (e) { v = null; }
            if (v && v.ok && v.plan) {
                page.plan = v.plan;
                page.planHead = qsTr("Ready to restore");
                page.planDetail = (v.plan.post === 0)
                    ? (qsTr("System files and computer-wide settings go back to how they were when this restore point was made. Changes made to them since then are replaced.")
                       + (v.plan.counts && v.plan.counts.created > 0
                          ? " " + page.plural(v.plan.counts.created, qsTr("1 file added since then will be removed."), qsTr("%1 files added since then will be removed."))
                          : ""))
                    : "";
                if (v.plan.stale_lock)
                    page.planDetail += " " + qsTr("An earlier package update was interrupted and left its lock file behind; the restore clears it first.");
            } else {
                page.plan = null;
                page.planHead = v && v.headline ? String(v.headline) : qsTr("Could not check what would change");
                page.planDetail = v && v.detail ? String(v.detail) : page.exitText(code);
            }
        }
    }
    Process {
        id: applyProc
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: applyProc.outText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(applyProc.outText); } catch (e) { v = null; }
            if (!v && (code === 126 || code === 127)) {   // the password prompt was closed: nothing ran, so it can be tried again
                page.planHead = qsTr("Nothing was restored");
                page.planDetail = page.exitText(code);
                return;
            }
            page.plan = null;
            page.restored = !!(v && v.ok === true);
            // with these three answers files had already changed: offer the restore point that was saved first
            page.wayBack = v && ["undo-failed", "undo-incomplete", "initramfs-failed"].indexOf(String(v.refusal)) >= 0
                ? (Number(v.safety_snapshot) || 0) : 0;
            page.planHead = page.restored ? qsTr("System files restored") : (v && v.headline ? String(v.headline) : qsTr("The restore did not finish"));
            page.planDetail = page.restored
                ? (qsTr("Restart the computer to finish the restore.")
                   + ((v.pacman_lock === "failed" || v.stale_lock === "failed") ? " " + qsTr("The lock file /var/lib/pacman/db.lck could not be removed; remove it as an administrator before the next package update.") : "")
                   + (v.pacman_lock === "kept-running" ? " " + qsTr("A package update was running, so its lock file was left in place; if package updates fail after the restart, remove /var/lib/pacman/db.lck.") : "")
                   + (v.not_removed && v.not_removed.length > 0
                      ? " " + page.plural(v.not_removed.length, qsTr("1 file added since then could not be removed and is still there."), qsTr("%1 files added since then could not be removed and are still there.")) : ""))
                : v && v.detail ? String(v.detail)
                : qsTr("It stopped (%1) without saying how far it got, so some system files may already have gone back. If the list below has a restore point from just now, it holds the system as it was before: restore that one before you restart.").arg(code);
            page.reload();
            browser.reload();
        }
    }
    Timer { interval: 1260000; running: previewProc.running; onTriggered: previewProc.running = false }
    Timer { interval: 60000; repeat: true; running: applyProc.running; onTriggered: page.applyMinutes += 1 }

    // restore point now (root, then home)
    property bool creating: false
    function createNow() {
        if (createProc.running || createHomeProc.running) return;
        page.creating = true; page.note = "";
        createProc.command = ["env", page.rootPath, "/usr/bin/pkexec", page.helper, "snapshot-create", "root", "Manual restore point"];
        createProc.running = true;
    }
    Process {
        id: createProc
        running: false
        onExited: function (code) {
            if (code !== 0) { page.creating = false; page.note = qsTr("No restore point was made. ") + page.exitText(code); return; }
            createHomeProc.command = ["env", page.rootPath, "/usr/bin/pkexec", page.helper, "snapshot-create", "home", "Manual restore point"];
            createHomeProc.running = true;
        }
    }
    Process {
        id: createHomeProc
        running: false
        onExited: function (code) {
            page.creating = false;
            page.note = code === 0 ? qsTr("Restore point saved for the system files and your home folder.")
                                   : qsTr("Saved for the system files. The home folder one could not be made (%1).").arg(code);
            pointsProc.running = true;
            browser.reload();
        }
    }

    // reset settings: archive first; the reset only happens when the archive is on disk and read back
    function resetNow() {
        if (resetProc.running) return;
        page.resetNote = "";
        resetProc.running = true;
    }
    Process {
        id: resetProc
        running: false
        command: ["python3", page.io, "settings-archive"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok) {
                    page.lastArchive = v.path;
                    SettingsStore.resetAll();
                    page.resetNote = qsTr("Nyxus settings are back to standard. Your old settings are saved in an archive, so this can be undone.");
                    archProc.running = true;
                } else {
                    page.resetNote = qsTr("Nothing was reset: the archive could not be saved. %1").arg(v && v.error ? v.error : "");
                }
            }
        }
    }
    Process {
        id: undoResetProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.resetNote = v && v.ok ? qsTr("Your earlier Nyxus settings are back (%1 files).").arg(v.files)
                                           : qsTr("The archive could not be put back. %1").arg(v && v.error ? v.error : "");
            }
        }
    }
    function undoReset(path) {
        if (undoResetProc.running) return;
        undoResetProc.command = ["python3", page.io, "settings-restore", path];
        undoResetProc.running = true;
    }

    // recovery boot
    function bootNext() {
        bootNextProc.command = ["env", page.rootPath, "/usr/bin/pkexec", page.helper, "boot-recovery-next"];
        bootNextProc.running = true;
    }
    function bootCancel() {
        bootNextProc.command = ["env", page.rootPath, "/usr/bin/pkexec", page.helper, "boot-recovery-cancel"];
        bootNextProc.running = true;
    }
    Process {
        id: bootNextProc
        running: false
        onExited: function (code) {
            var wasCancel = String(command[command.length - 1]) === "boot-recovery-cancel";
            if (code !== 0) { page.bootNote = qsTr("That did not work. ") + page.exitText(code); return; }
            page.bootState = wasCancel ? "idle" : "queued";
            page.bootNote = wasCancel ? qsTr("Cancelled. The computer will start normally.")
                                      : qsTr("Done. The next restart opens the Nyxus recovery menu once; the one after that is normal.");
        }
    }

    // crash reports
    function copyReport(path) {
        copyProc.command = ["python3", page.io, "crash-text", path];
        copyProc.running = true;
    }
    Process {
        id: copyProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok)
                    Run.copy(String(v.text), function () { page.crashNote = qsTr("Report copied. It stays on this computer; paste it where you choose."); },
                             function (why) { page.crashNote = qsTr("Could not copy: %1").arg(why); });
                else
                    page.crashNote = qsTr("Could not read that report.");
            }
        }
    }
    // open one report in the card: what crashed, where (the stack), the logs before it and this system. crash-report
    // checks the file is a digest in the crash folder (no symlink, .json) and saves the text as report-*.txt beside it.
    function viewCrash(path) {
        var p = String(path || "");
        if (p === "") return;
        page.crashOpen = p;
        page.crashRep = null;
        page.crashRepErr = "";
        if (reportProc.running) { page._crashNext = p; return; }       // the newest request wins, once the one running ends
        reportProc.command = ["python3", page.io, "crash-report", p];
        reportProc.running = true;
        Qt.callLater(page.reveal, crashPanel);
    }
    function closeCrash() { page.crashOpen = ""; page.crashRep = null; page.crashRepErr = ""; }
    // Bus.crashFocus is a one-shot hand-over: take it (whether this page was already open or has just been built)
    // and clear it, so coming back to Recovery later does not reopen the report by itself.
    function takeCrashFocus() {
        var p = Bus.crashFocus;
        if (p === "") return;
        Bus.crashFocus = "";
        crashProc.running = true;          // the crash that sent us here is newer than the list read when the page opened
        page.viewCrash(p);
    }
    Connections {
        target: Bus
        function onCrashFocusSeqChanged() { page.takeCrashFocus(); }
    }
    Process {
        id: reportProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (page._crashNext !== "") return;                   // superseded: onRunningChanged starts the newer one
                if (v && v.ok && String(v.text || "") !== "") { page.crashRep = v; page.crashRepErr = ""; }
                else { page.crashRep = null; page.crashRepErr = (v && v.error) ? String(v.error) : qsTr("Could not read that report."); }
                Qt.callLater(page.reveal, crashPanel);
            }
        }
        onRunningChanged: {
            if (running || page._crashNext === "") return;
            var n = page._crashNext;
            page._crashNext = "";
            page.viewCrash(n);
        }
    }
    function copyOpenReport() {
        if (!page.crashRep) return;
        Run.copy(String(page.crashRep.text), function () { page.crashNote = qsTr("Report copied. It stays on this computer; paste it where you choose."); },
                 function (why) { page.crashNote = qsTr("Could not copy: %1").arg(why); });
    }

    Process { id: openDirProc; running: false }
    function openFolder() {
        if (page.crashDir === "") {
            // T-0242 fault 17: pressing it with a dead crash list used to do nothing
            page.crashNote = page.crashesFail
                ? qsTr("The folder is not known: the list of reports could not be read just now.")
                : qsTr("The folder is not known yet · the reports are still being read.");
            return;
        }
        openDirProc.command = ["python3", page.io.replace("recovery-io.py", "settings-io.py"), "browse", page.crashDir];
        openDirProc.running = true;
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property var newest: page.rootPoints.length > 0 ? page.rootPoints.reduce(function (a, b) { return b.num > a.num ? b : a; }) : null
            art: "undo"
            title: !page.listRead ? (page.pointsFail ? qsTr("The restore points could not be read") : qsTr("Reading your restore points")) : page.pointsFail ? qsTr("The restore points could not be re-read") : !page.rootReadable ? qsTr("Restore points cannot be read") : page.rootPoints.length === 0 ? qsTr("No restore points yet") : qsTr("You can go back")
            status: page.creating ? qsTr("Saving") : !page.listRead ? (page.pointsFail ? qsTr("Not read") : qsTr("Reading")) : page.pointsFail ? qsTr("Not re-read") : page.rootReadable && page.rootPoints.length > 0 ? qsTr("Ready") : !page.rootReadable ? qsTr("Not readable") : qsTr("Nothing to go back to")
            statusTone: page.creating ? "dim" : page.pointsFail ? "hot" : !page.listRead ? "dim" : page.rootReadable && page.rootPoints.length > 0 ? "ok" : "hot"
            sub: page.pointsFail ? (newest ? qsTr("The newest one known is from %1 · from the last good read").arg(page.whenText(newest)) : qsTr("Opening the page again tries once more")) : newest ? qsTr("The newest one is from %1").arg(page.whenText(newest)) : qsTr("The system makes one every hour and before every update")
            reads: [
                { label: qsTr("System"), value: page.listRead && page.rootReadable ? String(page.rootPoints.length) : "", note: page.pointsFail ? (page.listRead ? qsTr("from the last good read") : qsTr("could not be read")) : page.listRead && !page.rootReadable ? qsTr("not readable") : qsTr("restore points") },
                { label: qsTr("Home folder"), value: page.listRead && page.homeReadable ? String(page.homePoints.length) : "", note: page.pointsFail ? (page.listRead ? qsTr("from the last good read") : qsTr("could not be read")) : page.listRead && !page.homeReadable ? qsTr("not readable") : qsTr("restore points") },
                { label: qsTr("Copies"), value: page.archRead ? String(page.archives.length) : "", note: page.archFail ? qsTr("could not be read") : !page.archRead ? qsTr("being read") : page.archives.length === 0 ? qsTr("of your settings, before a reset") : qsTr("of your settings, kept for good") },
                { label: qsTr("Crashes"), value: page.crashesRead ? String(page.crashes.length) : "",
                  note: page.crashesFail ? qsTr("could not be read") : !page.crashesRead ? qsTr("being read") : page.crashes.length === 0 ? qsTr("nothing has crashed") : qsTr("only on this computer") } ]
            note: page.note
            SetButton { primary: page.listRead && page.rootPoints.length === 0; text: qsTr("Create a restore point"); icon: "plus"; busy: page.creating; busyText: qsTr("Saving…"); onClicked: page.createNow() }
            SetButton { text: qsTr("Backup"); icon: "disk"; onClicked: Bus.openSettings("backup") }
            SetButton { text: qsTr("Undo the last update"); icon: "refresh"; onClicked: Bus.openSettings("updates") }
        }
    }
    // the plain-words card for the chosen restore point
    SetCard {
        id: planCard
        visible: page.chosen !== 0 && page.planHead !== ""
        heading: page.chosenPoint ? qsTr("Restore system files to %1").arg(page.whenText(page.chosenPoint)) : qsTr("Restore")
        tone: page.tone
        note: page.restored || applyProc.running ? "" : qsTr("Read this first. Nothing changes until you press the red button twice.")

        SetRow {
            icon: applyProc.running ? "clock" : page.restored ? "check" : "warn"
            title: applyProc.running ? qsTr("Restoring system files…") : page.planHead
            sub: !applyProc.running ? page.planDetail
                 : page.applyMinutes < 10 ? qsTr("Leave the computer on. This can take several minutes and is never stopped half-way.")
                 : qsTr("Still working after %1 minutes. Leave the computer on: it is never stopped half-way, and this page says when it is done.").arg(page.applyMinutes)
        }
        SetRow {
            visible: page.plan !== null
            icon: "list"
            title: qsTr("What will change")
            sub: page.plan ? (page.plural(page.plan.files, qsTr("1 system file will go back to how it was then"),
                                         qsTr("%1 system files will go back to how they were then"))
                              + (page.plan.package_count > 0 ? " · " + page.plural(page.plan.package_count, qsTr("1 program"), qsTr("%1 programs")) : ""))
                    : ""
        }
        SetRow {
            visible: page.plan !== null
            icon: "folder"
            title: qsTr("What will not change")
            sub: qsTr("Your documents, photos, downloads and everything else in your home folder stay exactly as they are.")
        }
        Repeater {
            model: page.keptRows(page.plan)
            delegate: SetRow {
                required property var modelData
                icon: modelData.id === "older" ? "warn" : modelData.id === "networks" ? "wifi" : modelData.id === "state" ? "box" : "user"
                title: page.keptTitle(modelData)
                sub: page.keptText(modelData)
            }
        }
        SetRow {
            visible: page.plan !== null || page.restored || page.planBusy || page.wayBack !== 0
            icon: page.planBusy || page.wayBack !== 0 ? "undo" : "power"
            title: page.planBusy ? qsTr("Stop checking") : page.restored ? qsTr("Restart to finish")
                   : page.wayBack !== 0 ? qsTr("Go back to before this restore") : qsTr("Restore system files to this point")
            sub: page.planBusy ? qsTr("Nothing has been changed.") : page.restored ? qsTr("Save your work first. The computer restarts straight away.")
                 : page.wayBack !== 0 ? qsTr("Restore point #%1 holds that state · needs a restart").arg(page.wayBack)
                 : qsTr("Saves a restore point first · needs a restart")
            Row {
                spacing: 8
                SetButton {
                    visible: page.plan !== null
                    text: qsTr("Restore system files")
                    danger: true
                    confirmText: qsTr("Yes, restore (restart needed)")
                    busy: applyProc.running
                    busyText: qsTr("Restoring…")
                    doneText: text   // not "Done": this also ends when the restore failed or the password prompt was closed
                    onClicked: page.applyRestore()
                }
                SetButton {
                    visible: page.wayBack !== 0
                    text: page.wayBack !== 0 ? qsTr("Put it back as it was") : ""
                    danger: true
                    confirmText: qsTr("Yes, put it back (restart needed)")
                    busy: applyProc.running
                    busyText: qsTr("Restoring…")
                    doneText: text
                    onClicked: page.applyWayBack()
                }
                SetButton {
                    visible: page.restored
                    text: qsTr("Restart now…")
                    // the Nyxus session-end flow: its confirm card asks, then apps close so they can save
                    onClicked: Bus.requestSessionEnd("restart")
                }
                SetButton {
                    text: applyProc.running ? qsTr("Applying - cannot be cancelled") : page.restored ? qsTr("Later") : qsTr("Cancel")
                    enabled: !applyProc.running
                    ghost: true
                    onClicked: page.cancelRestore()
                }
            }
        }
    }

    // ═══ restore yesterday (bak-restore-ui) ═══════════════════════════════════════════
    readonly property var yRoot: browser.yesterday ? browser.yesterday.root : null
    readonly property var yHome: browser.yesterday ? browser.yesterday.home : null
    function yText(y) {
        if (!y) return "";
        var d = new Date(Number(y.ts) * 1000);
        return Qt.formatDateTime(d, y.yesterday ? ("ddd d MMM, " + Prefs.timeFmt) : ("ddd d MMM yyyy, " + Prefs.timeFmt));
    }
    SetCard {
        heading: qsTr("Restore yesterday")
        tone: page.tone
        note: qsTr("Get back a file you changed or deleted since yesterday, or put the whole system back to how it was then. Nothing changes until you confirm, and file restores can be undone.")

        SetRow {
            icon: "clock"
            // T-0242 fault 17: a dead snapshots helper must not promise "the first one is
            // made within the hour" — the failed read is said instead
            title: browser.listError !== "" && !browser.listRead ? qsTr("The restore points could not be read just now")
                   : !browser.listRead ? qsTr("Looking for yesterday’s restore point…")
                   : (!page.yRoot && !page.yHome) ? qsTr("No restore point from before today yet")
                   : ((page.yRoot && page.yRoot.yesterday) || (page.yHome && page.yHome.yesterday)) ? qsTr("Yesterday’s restore point")
                   : qsTr("Nothing from yesterday · the closest earlier one")
            sub: browser.listError !== "" && !browser.listRead ? qsTr("Opening the page again tries once more")
                 : !browser.listRead ? ""
                 : (!page.yRoot && !page.yHome) ? (browser.listError !== "" ? qsTr("Not known just now · the list could not be re-read") : qsTr("The first one is made within the hour. You can also create one now, below."))
                 : ([page.yHome ? qsTr("Home folder: %1").arg(page.yText(page.yHome)) : (browser.homeLocked ? qsTr("Home folder: locked (allow browsing below)") : ""),
                    page.yRoot ? qsTr("System files: %1").arg(page.yText(page.yRoot)) : ""].filter(function (x) { return x !== ""; }).join(" · ")
                    + (browser.listError !== "" ? " · " + qsTr("from the last good read") : ""))
            Row {
                spacing: 8
                SetButton {
                    visible: !!page.yHome && !browser.homeLocked
                    text: qsTr("Get files back…")
                    icon: "folder"
                    tip: qsTr("Opens your home folder as it was then; pick what to bring back")
                    onClicked: { browser.openNum("home", page.yHome.num); Qt.callLater(page.reveal, browser); }
                }
                SetButton {
                    visible: !!page.yRoot
                    text: qsTr("Restore system…")
                    ghost: !!page.yHome && !browser.homeLocked
                    icon: "refresh"
                    tip: qsTr("Shows what would change first; needs a restart")
                    onClicked: { page.previewRestore(page.yRoot.num); Qt.callLater(page.reveal, planCard); }
                }
            }
        }
    }

    // ═══ restore points ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Restore points")
        tone: page.tone
        note: page.pointsFail && !page.listRead
              ? qsTr("The restore points could not be read just now. Opening the page again tries once more.")
              : page.listRead && !page.rootReadable
              ? qsTr("The list of restore points could not be read on this computer.")
              : qsTr("A restore point is a saved copy of how this computer was at one moment. The system makes one every hour and before every update. Open one to see its files as they were, and bring back what you need.")

        SetRow {
            icon: "disk"
            title: qsTr("Create a restore point now")
            sub: page.creating ? qsTr("Saving…")
                 : (page.note !== "" ? page.note : qsTr("Saves the system files and your home folder as they are right now"))
            Row {
                SetButton {
                    text: qsTr("Create restore point")
                    busy: page.creating
                    busyText: qsTr("Saving…")
                    onClicked: page.createNow()
                }
            }
        }

        // bak-restore-ui: every restore point, browsable, with single-file and folder restore (RecoveryBrowser.qml)
        RecoveryBrowser {
            id: browser
            tone: page.tone
            onSystemRestore: function (num) { page.previewRestore(num); Qt.callLater(page.reveal, planCard); }
        }
    }

    // ═══ reset Nyxus settings ═══════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Reset Nyxus settings")
        tone: page.tone
        note: qsTr("Puts every Nyxus setting back to how a fresh install has it. Your files and programs are not touched.")

        SetRow {
            icon: "refresh"
            title: qsTr("Reset Nyxus settings")
            sub: page.resetNote !== "" ? page.resetNote
                 : qsTr("Saves your current settings in an archive first, so you can undo it below")
            Row {
                SetButton {
                    text: qsTr("Reset settings")
                    second: true
                    danger: true
                    confirmText: qsTr("Yes, reset all Nyxus settings")
                    busy: resetProc.running
                    busyText: qsTr("Saving archive…")
                    onClicked: page.resetNow()
                }
            }
        }

        SetRow {
            icon: "clock"
            title: qsTr("Undo the last reset")
            visible: page.archives.length > 0
            sub: page.archives.length > 0
                 ? qsTr("Puts back the settings saved on %1").arg(page.archives[0].when)
                 : ""
            Row {
                SetButton {
                    text: qsTr("Undo reset")
                    onClicked: page.undoReset(page.archives[0].path)
                }
            }
        }
    }

    // ═══ recovery boot ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("If Nyxus will not start")
        tone: page.tone
        note: qsTr("The recovery menu has a safe-mode desktop, one without the graphics driver, and a repair console. You can also pick it yourself from the start-up menu when the computer turns on.")

        SetRow {
            icon: "power"
            title: page.bootState === "queued" ? qsTr("Recovery is set for the next restart") : qsTr("Start recovery on the next restart")
            sub: page.bootNote !== "" ? page.bootNote
                 : (page.bootEntry ? qsTr("Only the next restart opens the recovery menu. The restart after that is normal. This does not restart the computer.")
                                   : qsTr("The recovery entry is not in the start-up menu on this computer yet."))
            Row {
                spacing: 8
                SetButton {
                    visible: page.bootState !== "queued"
                    text: qsTr("Start recovery next time")
                    danger: true
                    confirmText: qsTr("Yes, next restart only")
                    onClicked: page.bootNext()
                }
                SetButton {
                    visible: page.bootState === "queued"
                    text: qsTr("Cancel")
                    onClicked: page.bootCancel()
                }
            }
        }
    }

    // ═══ crash reports ══════════════════════════════════════════════════════════
    SetCard {
        id: crashCard
        heading: qsTr("Crash reports")
        tone: page.tone
        note: qsTr("When a program crashes, Nyxus saves a short report on this computer. Nothing is ever sent anywhere; copy a report only if you want to share it.")

        SetRow {
            icon: "folder"
            title: !page.crashesRead ? qsTr("Crash reports") : page.plural(page.crashes.length, qsTr("1 crash report"), qsTr("%1 crash reports"))
            // crashNote first: what the last press said (copy result, or why Open folder
            // could not) must not be hidden under the failed-read words (T-0242 fault 17)
            sub: page.crashNote !== "" ? page.crashNote
                 : page.crashesFail ? qsTr("The reports could not be read just now")
                 : !page.crashesRead ? qsTr("Being read…")
                 : qsTr("Kept on this computer only · nothing is sent")
            Row {
                SetButton {
                    text: qsTr("Open folder")
                    onClicked: page.openFolder()
                }
            }
        }

        // the open report (PRP-0050): a crash notification's "View report" lands here, never in a terminal
        Item {
            id: crashPanel
            Layout.fillWidth: true
            visible: page.crashOpen !== ""
            implicitHeight: visible ? cpCol.implicitHeight + 2 * Theme.s4 : 0
            ColumnLayout {
                id: cpCol
                x: Theme.s4; y: Theme.s4
                width: parent.width - 2 * Theme.s4
                spacing: Theme.s3
                Text {
                    Layout.fillWidth: true
                    renderType: Theme.textCrisp; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                    text: page.crashRep ? [String(page.crashRep.app || ""), String(page.crashRep.when || ""), String(page.crashRep.signal || "")]
                                              .filter(function (x) { return x !== ""; }).join(" · ")
                          : page.crashRepErr !== "" ? qsTr("This report could not be opened")
                          : qsTr("Opening the report…")
                    color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                }
                Text {
                    Layout.fillWidth: true
                    visible: page.crashRepErr !== "" || (!!page.crashRep && String(page.crashRep.path || "") !== "")
                    renderType: Theme.textCrisp; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                    text: page.crashRepErr !== "" ? page.crashRepErr
                          : page.crashRep ? qsTr("Saved on this computer as %1. Nothing is sent anywhere.").arg(String(page.crashRep.path || "").replace(/^.*\//, ""))
                          : ""
                    color: Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                }
                Flickable {
                    id: cpFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(360, cpText.implicitHeight)
                    visible: !!page.crashRep
                    contentWidth: width
                    contentHeight: cpText.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick
                    TextEdit {
                        id: cpText
                        width: cpFlick.width - Theme.s5
                        readOnly: true; selectByMouse: true
                        wrapMode: TextEdit.WrapAnywhere; textFormat: TextEdit.PlainText
                        text: page.crashRep ? String(page.crashRep.text) : ""
                        color: Theme.swBody; selectionColor: Theme.soften(Theme.accFill, 0.6)
                        font.family: Theme.fNum; font.pixelSize: Theme.tCaption
                    }
                    ScrollRail { flick: cpFlick }
                }
                Row {
                    spacing: 8
                    SetButton { text: qsTr("Copy report"); icon: "copy"; visible: !!page.crashRep; onClicked: page.copyOpenReport() }
                    SetButton { text: qsTr("Close"); ghost: true; onClicked: page.closeCrash() }
                }
            }
        }

        Repeater {
            model: page.shownCrashes
            delegate: SetRow {
                id: cr
                required property var modelData
                icon: "warn"
                title: modelData.app
                sub: modelData.when + (modelData.signal !== "" ? " · " + modelData.signal : "")
                Row {
                    spacing: 8
                    SetButton {
                        text: qsTr("View")
                        ghost: true
                        busy: reportProc.running && page.crashOpen === String(cr.modelData.path)
                        onClicked: page.viewCrash(cr.modelData.path)
                    }
                    SetButton {
                        text: qsTr("Copy report")
                        onClicked: page.copyReport(cr.modelData.path)
                    }
                }
            }
        }

        SetRow {
            visible: page.crashes.length > 5
            icon: "more"
            title: page.crashShowAll ? qsTr("Show fewer") : page.plural(page.crashes.length - 5, qsTr("Show 1 more"), qsTr("Show %1 more"))
            navigates: true
            onActivated: page.crashShowAll = !page.crashShowAll
        }
    }
}
