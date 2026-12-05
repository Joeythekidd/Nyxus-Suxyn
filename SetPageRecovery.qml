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
//                     (it saves a safety snapshot first, guards the kernel, and finishes at the next restart)
//   · restore point   `pkexec nyxus-recovery-helper snapshot-create root|home <comment>`
//   · recovery boot   `pkexec nyxus-recovery-helper boot-recovery-next` (grub-reboot, next restart only)
//   · reset settings  recovery-io.py settings-archive (tar.gz kept for good), then SettingsStore.resetAll()
//   · crash reports   recovery-io.py crashes / crash-text / crash-report (Q-035: one readable report with the
//                     coredump's stack and the logs around it, read right here) — local only, nothing is sent
//   · reset this PC   recovery-io.py reset-preview / reset-apply / reset-undo (Q-035): keeps every file; settings,
//                     look, shortcuts, app preferences, startup apps and default apps go back to standard after a
//                     preview, all in one bundle that "Undo" puts back
//   · safe mode       recovery-io.py safe-next on|off (Q-035): the next sign-in starts without startup apps,
//                     widgets or user binds (nyxus-session-start uses the flag up; no boot menu, no greeter)
//   · after a problem the crash_reopen key (auto | ask | off) SessionRestore reads (Q-035)
// Everything that changes the system asks twice (SetButton `danger`) and says in words what will change.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Recovery")
    blurb: qsTr("Go back to an earlier point, reset this PC, start in safe mode, and read crash reports.")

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

    // ── state ──────────────────────────────────────────────────────────────────
    property var rootPoints: []
    property var homePoints: []
    property bool rootReadable: true
    property bool homeReadable: true
    property int latest: 0
    property bool listRead: false
    property bool showAll: false
    readonly property int shownMax: 6

    property int chosen: 0            // restore point picked for a restore
    property var plan: null           // nyxus-undo preview answer
    property string planHead: ""
    property string planDetail: ""
    property bool planBusy: false
    property bool restored: false
    property string note: ""          // last result of "create a restore point"
    property string bootNote: ""
    property string bootState: ""     // "", "no-entry", "idle", "queued" (helper boot-state; "" = not asked)
    property bool bootEntry: true
    property string resetNote: ""
    property string lastArchive: ""
    property var archives: []
    property var crashes: []
    property string crashDir: ""
    property string crashNote: ""
    property bool crashShowAll: false

    // Q-035 · crash report viewer
    property string viewApp: ""
    property string viewText: ""
    property string viewPath: ""
    property string viewNote: ""
    property bool viewBusy: false
    // Q-035 · reset this PC
    property var resetCats: []
    property var resetKept: []
    property var resetBundles: []
    property var resetPick: ({})          // id -> true (included)
    property bool resetOpen: false        // the preview is showing
    property bool resetBusy: false
    property string resetDone: ""         // the bundle just made
    property string resetMsg: ""
    // Q-035 · safe mode
    property bool safeArmed: false
    property var safeLast: ({})
    property string safeNote: ""

    function pointByNum(n) {
        for (var i = 0; i < page.rootPoints.length; ++i)
            if (page.rootPoints[i].num === n)
                return page.rootPoints[i];
        return null;
    }
    readonly property var chosenPoint: page.pointByNum(page.chosen)

    // the rows: root and home together, newest first, a few at a time
    readonly property var allPoints: {
        var a = [];
        for (var i = 0; i < page.rootPoints.length; ++i) a.push(page.rootPoints[i]);
        for (var j = 0; j < page.homePoints.length; ++j) a.push(page.homePoints[j]);
        a.sort(function (x, y) { return y.ts - x.ts; });
        return a;
    }
    readonly property var shownPoints: page.showAll ? page.allPoints : page.allPoints.slice(0, page.shownMax)
    readonly property var shownCrashes: page.crashShowAll ? page.crashes : page.crashes.slice(0, 5)

    function reload() {
        pointsProc.running = true;
        crashProc.running = true;
        archProc.running = true;
        bootProc.running = true;
        safeProc.command = ["python3", page.io, "safe-next", "state"];
        safeProc.running = true;
        bundlesProc.running = true;
        pcCrashR.reread();
        page.takePendingCrash();
    }
    onReshown: { page.reload(); browser.reload(); }
    Component.onCompleted: page.reload()
    // a crash notification's "View report" (nyxus-crash-view -> `qs ipc call recovery crash FILE`) lands here
    function takePendingCrash() {
        var f = SessionRestore.pendingCrash;
        if (f === "") return;
        SessionRestore.pendingCrash = "";
        page.viewCrash(f);
    }
    Connections {
        target: SessionRestore
        function onPendingCrashChanged() { page.takePendingCrash(); }
    }

    function whenText(p) {
        // "2026-12-02 10:12" -> "Wed 2 Dec, 10:12"
        var d = new Date(String(p.date).replace(" ", "T"));
        return isNaN(d.getTime()) ? String(p.date) : Qt.formatDateTime(d, "ddd d MMM, HH:mm");
    }
    function whatText(p) {
        var area = p.config === "home" ? qsTr("Home folder") : qsTr("System files");
        var d = String(p.description || "");
        if (p.kind === "update" || p.kind === "auto" || d === "")
            return area;
        return area + " · " + d;
    }

    // ── processes ──────────────────────────────────────────────────────────────
    Process {
        id: pointsProc
        running: false
        command: ["python3", page.io, "points"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var v = JSON.parse(String(this.text));
                    page.rootPoints = v.root.points || [];
                    page.homePoints = v.home.points || [];
                    page.rootReadable = v.root.readable !== false;
                    page.homeReadable = v.home.readable !== false;
                    page.latest = v.latest || 0;
                    page.listRead = true;
                } catch (e) { page.listRead = true; page.rootReadable = false; }
            }
        }
    }
    Process {
        id: crashProc
        running: false
        command: ["python3", page.io, "crashes"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { var v = JSON.parse(String(this.text)); page.crashes = v.crashes || []; page.crashDir = v.dir || ""; }
                catch (e) { page.crashes = []; }
            }
        }
    }
    Process {
        id: archProc
        running: false
        command: ["python3", page.io, "settings-archives"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.archives = JSON.parse(String(this.text)).archives || []; } catch (e) { page.archives = []; }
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
    function previewRestore(num) {
        if (previewProc.running || applyProc.running) return;
        page.chosen = num;
        page.plan = null; page.restored = false; page.planHead = ""; page.planDetail = "";
        if (num >= page.latest) {
            page.planHead = qsTr("This is the newest restore point");
            page.planDetail = qsTr("Nothing has changed on this computer since it was made, so there is nothing to put back.");
            return;
        }
        page.planBusy = true;
        previewProc.command = ["env", page.rootPath, "timeout", "-k", "5", "180", "/usr/bin/pkexec", "nyxus-undo",
                               "preview", "--pair", num + ".." + page.latest, "--json"];
        previewProc.running = true;
    }
    function applyRestore() {
        if (applyProc.running || !page.plan) return;
        applyProc.command = ["env", page.rootPath, "timeout", "-k", "5", "3900", "/usr/bin/pkexec", "nyxus-undo",
                             "apply", "--pair", String(page.plan.pre) + ".." + String(page.plan.post), "--confirm", "--json"];
        applyProc.running = true;
    }
    function cancelRestore() { page.chosen = 0; page.plan = null; page.planHead = ""; page.planDetail = ""; }

    Process {
        id: previewProc
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: previewProc.outText = String(this.text) }
        onExited: function (code) {
            page.planBusy = false;
            var v = null;
            try { v = JSON.parse(previewProc.outText); } catch (e) { v = null; }
            if (v && v.ok && v.plan) {
                page.plan = v.plan;
                page.planHead = qsTr("Ready to restore");
                page.planDetail = "";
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
            page.plan = null;
            page.restored = !!(v && v.ok === true);
            page.planHead = page.restored ? qsTr("System files restored") : (v && v.headline ? String(v.headline) : qsTr("The restore did not finish"));
            page.planDetail = page.restored
                ? qsTr("Restart the computer to finish the restore.")
                : (v && v.detail ? String(v.detail) : page.exitText(code));
            page.reload();
            browser.reload();
        }
    }
    Timer { interval: 200000; running: previewProc.running; onTriggered: previewProc.running = false }
    Timer { interval: 3960000; running: applyProc.running; onTriggered: applyProc.running = false }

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

    // ── Q-035 · crash report: build it, show it here ───────────────────────────────
    function viewCrash(path) {
        if (reportProc.running) return;
        page.viewBusy = true; page.viewNote = ""; page.viewApp = ""; page.viewText = ""; page.viewPath = "";
        reportProc.command = ["python3", page.io, "crash-report", path === "" ? "last" : path];
        reportProc.running = true;
    }
    Process {
        id: reportProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.viewBusy = false;
                if (v && v.ok) {
                    page.viewApp = String(v.app || "");
                    page.viewText = String(v.text || "");
                    page.viewPath = String(v.path || "");
                    page.viewNote = v.path ? qsTr("Saved on this computer as %1 · nothing is sent").arg(String(v.path).replace(/^.*\//, ""))
                                           : qsTr("Shown only: it could not be saved (%1)").arg(v.saveError || "");
                    crashProc.running = true;
                    Qt.callLater(page.reveal, reportRow);
                } else {
                    page.viewApp = qsTr("No report");
                    page.viewText = "";
                    page.viewNote = v && v.error ? String(v.error) : qsTr("The report could not be made.");
                }
            }
        }
        onExited: function (code) { if (code !== 0) { page.viewBusy = false; page.viewNote = page.exitText(code); } }
    }
    Timer { interval: 90000; running: reportProc.running; onTriggered: reportProc.running = false }

    // bring an item of this page into view (the report, wherever it was asked for: a row, a notification)
    function reveal(it) {
        var f = it ? it.parent : null;
        while (f && f.contentY === undefined) f = f.parent;
        if (!f || !f.contentItem) return;
        var y = it.mapToItem(f.contentItem, 0, 0).y - Theme.s8;
        f.contentY = Math.max(0, Math.min(y, f.contentHeight - f.height));
    }

    // ── Q-035 · safe mode at the next sign-in ───────────────────────────────────────
    property bool safeThenSignOut: false
    function setSafeNext(on, signOut) {
        page.safeThenSignOut = !!signOut;
        safeProc.command = ["python3", page.io, "safe-next", on ? "on" : "off"];
        safeProc.running = true;
    }
    Process {
        id: safeProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v || !v.ok) { page.safeNote = qsTr("That did not work. %1").arg(v && v.error ? v.error : ""); page.safeThenSignOut = false; return; }
                var was = page.safeArmed;
                page.safeArmed = !!v.armed;
                page.safeLast = v.last || {};
                if (page.safeThenSignOut && v.armed) {
                    page.safeThenSignOut = false;
                    Bus.requestSessionEnd("logout");
                } else if (was !== page.safeArmed) {
                    page.safeNote = page.safeArmed ? qsTr("Set. The next sign-in starts in safe mode, once.")
                                                   : qsTr("Cancelled. The next sign-in is normal.");
                }
            }
        }
    }
    function lastSafeText() {
        var l = page.safeLast;
        if (!l || !l.at) return "";
        var how = l.reason === "menu" ? qsTr("from the sign-in screen") : l.reason === "settings" ? qsTr("from Settings")
                : l.reason === "key" ? qsTr("with the Shift key") : "";
        var d = new Date(Number(l.at) * 1000);
        return qsTr("Last used %1").arg(Qt.formatDateTime(d, "ddd d MMM, HH:mm")) + (how !== "" ? " · " + how : "");
    }

    // ── Q-035 · reset this PC (keep my files) ───────────────────────────────────────
    function resetPreview() {
        if (previewResetProc.running) return;
        page.resetMsg = ""; page.resetDone = "";
        previewResetProc.running = true;
    }
    Process {
        id: previewResetProc
        running: false
        command: ["python3", page.io, "reset-preview"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v || !v.ok) { page.resetMsg = qsTr("Could not check what would change."); return; }
                page.resetCats = v.categories || [];
                page.resetKept = v.kept || [];
                var pick = {};
                for (var i = 0; i < page.resetCats.length; ++i)
                    pick[page.resetCats[i].id] = page.resetCats[i].count > 0;
                page.resetPick = pick;
                page.resetOpen = true;
            }
        }
    }
    function togglePick(id) {
        var p = {};
        for (var k in page.resetPick) p[k] = page.resetPick[k];
        p[id] = !p[id];
        page.resetPick = p;
    }
    readonly property var pickedIds: {
        var a = [];
        for (var i = 0; i < page.resetCats.length; ++i)
            if (page.resetPick[page.resetCats[i].id] === true && page.resetCats[i].count > 0)
                a.push(page.resetCats[i].id);
        return a;
    }
    readonly property int pickedCount: {
        var n = 0;
        for (var i = 0; i < page.resetCats.length; ++i)
            if (page.resetPick[page.resetCats[i].id] === true)
                n += page.resetCats[i].id === "settings" ? (page.resetCats[i].count > 0 ? 1 : 0) : page.resetCats[i].count;
        return n;
    }
    function catSub(c) {
        if (c.id === "settings") {
            if (c.count === 0) return qsTr("Already standard · nothing to reset");
            var g = [];
            for (var i = 0; i < (c.groups || []).length && i < 4; ++i) g.push(c.groups[i].name);
            return page.plural(c.count, qsTr("1 changed setting"), qsTr("%1 changed settings")) + (g.length ? " · " + g.join(", ") : "");
        }
        if (c.count === 0) return qsTr("Already standard · nothing to reset");
        var names = [];
        for (var j = 0; j < c.files.length && j < 3; ++j) names.push(String(c.files[j]).replace(/^.*\//, ""));
        return page.plural(c.count, qsTr("1 file"), qsTr("%1 files")) + " · " + names.join(", ") + (c.files.length > 3 ? "…" : "");
    }
    function resetApply() {
        if (applyResetProc.running || page.pickedIds.length === 0) return;
        page.resetBusy = true;
        applyResetProc.command = ["python3", page.io, "reset-apply", page.pickedIds.join(",")];
        applyResetProc.running = true;
    }
    Process {
        id: applyResetProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.resetBusy = false;
                if (v && v.ok) {
                    if (v.settings) SettingsStore.resetAll();       // in-process, with its own backup first
                    page.resetDone = String(v.bundle);
                    page.resetOpen = false;
                    page.resetMsg = qsTr("Done · your files were not touched · sign out to finish");
                    bundlesProc.running = true;
                } else {
                    page.resetMsg = v && v.error ? String(v.error) : qsTr("Nothing was reset.");
                }
            }
        }
        onExited: function (code) { if (code !== 0) { page.resetBusy = false; page.resetMsg = page.exitText(code); } }
    }
    function resetUndo(path) {
        if (undoBundleProc.running) return;
        undoBundleProc.command = ["python3", page.io, "reset-undo", path];
        undoBundleProc.running = true;
    }
    Process {
        id: undoBundleProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.resetDone = "";
                page.resetMsg = v && v.ok ? qsTr("Put back · %1 · sign out to see all of it").arg(page.plural(v.files, qsTr("1 file"), qsTr("%1 files")))
                                          : qsTr("It could not be put back. %1").arg(v && v.error ? v.error : "");
                bundlesProc.running = true;
            }
        }
    }
    Process {
        id: bundlesProc
        running: false
        command: ["python3", page.io, "reset-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { page.resetBundles = JSON.parse(String(this.text)).bundles || []; } catch (e) { page.resetBundles = []; }
            }
        }
    }
    readonly property var openBundles: page.resetBundles.filter(function (b) { return !b.undone && b.path !== page.resetDone; })
    function bundleWhen(b) {
        var d = new Date(String(b.when).replace(" ", "T"));
        return isNaN(d.getTime()) ? String(b.when) : Qt.formatDateTime(d, "ddd d MMM, HH:mm");
    }

    function openNowText(list) {
        var w = SessionRestore.where, out = [];
        for (var i = 0; i < list.length; ++i) {
            var id = list[i], nm = SessionRestore.names[id] !== undefined ? SessionRestore.names[id] : id;
            var at = w[id] !== undefined ? String(w[id]) : "";
            if (id === "settings" && at !== "") at = (at.charAt(0).toUpperCase() + at.slice(1)).replace(/[-_]/g, " ");
            else if (at !== "") at = at.replace(/^.*\/(?=[^\/])/, "");
            out.push(at !== "" ? nm + " (" + at + ")" : nm);
        }
        return out.join(", ");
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
    Process { id: openDirProc; running: false }
    function openFolder() {
        if (page.crashDir === "") return;
        openDirProc.command = ["python3", page.io.replace("recovery-io.py", "settings-io.py"), "browse", page.crashDir];
        openDirProc.running = true;
    }

    // the plain-words card for the chosen restore point
    SetCard {
        id: planCard
        visible: page.chosen !== 0 && page.planHead !== ""
        heading: page.chosenPoint ? qsTr("Restore system files to %1").arg(page.whenText(page.chosenPoint)) : qsTr("Restore")
        tone: page.tone
        note: page.restored ? "" : qsTr("Read this first. Nothing changes until you press the red button twice.")

        SetRow {
            icon: page.restored ? "check" : "warn"
            title: page.planHead
            sub: page.planDetail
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
        SetRow {
            visible: page.plan !== null || page.restored
            icon: "power"
            title: page.restored ? qsTr("Restart to finish") : qsTr("Restore system files to this point")
            sub: page.restored ? qsTr("Save your work first. The computer restarts straight away.") : qsTr("Saves a restore point first · needs a restart")
            Row {
                spacing: 8
                SetButton {
                    visible: page.plan !== null
                    text: qsTr("Restore system files")
                    danger: true
                    confirmText: qsTr("Yes, restore (restart needed)")
                    busy: applyProc.running
                    busyText: qsTr("Restoring…")
                    onClicked: page.applyRestore()
                }
                SetButton {
                    visible: page.restored
                    text: qsTr("Restart now…")
                    // the Nyxus session-end flow: its confirm card asks, then apps close so they can save
                    onClicked: Bus.requestSessionEnd("restart")
                }
                SetButton {
                    text: page.restored ? qsTr("Later") : qsTr("Cancel")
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
        return Qt.formatDateTime(d, y.yesterday ? "ddd d MMM, HH:mm" : "ddd d MMM yyyy, HH:mm");
    }
    SetCard {
        heading: qsTr("Restore yesterday")
        tone: page.tone
        note: qsTr("Get back a file you changed or deleted since yesterday, or put the whole system back to how it was then. Nothing changes until you confirm, and file restores can be undone.")

        SetRow {
            icon: "clock"
            title: !browser.listRead ? qsTr("Looking for yesterday’s restore point…")
                   : (!page.yRoot && !page.yHome) ? qsTr("No restore point from before today yet")
                   : ((page.yRoot && page.yRoot.yesterday) || (page.yHome && page.yHome.yesterday)) ? qsTr("Yesterday’s restore point")
                   : qsTr("Nothing from yesterday · the closest earlier one")
            sub: !browser.listRead ? ""
                 : (!page.yRoot && !page.yHome) ? qsTr("The first one is made within the hour. You can also create one now, below.")
                 : [page.yHome ? qsTr("Home folder: %1").arg(page.yText(page.yHome)) : (browser.homeLocked ? qsTr("Home folder: locked (allow browsing below)") : ""),
                    page.yRoot ? qsTr("System files: %1").arg(page.yText(page.yRoot)) : ""].filter(function (x) { return x !== ""; }).join(" · ")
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
        note: page.listRead && !page.rootReadable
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

    // ═══ reset this PC (Q-035) ════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Reset this PC")
        tone: page.tone
        note: qsTr("Keeps your files. Puts Nyxus back to how a fresh install has it: settings, look, shortcuts, app preferences, startup apps and default apps. You see what changes first, and it can be undone.")

        SetRow {
            icon: "refresh"
            title: qsTr("Reset this PC · keep my files")
            sub: page.resetMsg !== "" ? page.resetMsg
                 : (page.resetOpen ? qsTr("Choose what to reset below, then press Reset")
                                   : qsTr("Shows what would change before anything happens"))
            Row {
                spacing: 8
                SetButton {
                    visible: !page.resetOpen && page.resetDone === ""
                    text: qsTr("Preview reset…")
                    busy: previewResetProc.running
                    busyText: qsTr("Checking…")
                    onClicked: page.resetPreview()
                }
                SetButton {
                    visible: page.resetDone !== ""
                    text: qsTr("Sign out now…")
                    onClicked: Bus.requestSessionEnd("logout")
                }
                SetButton {
                    visible: page.resetDone !== ""
                    text: qsTr("Undo")
                    ghost: true
                    onClicked: page.resetUndo(page.resetDone)
                }
            }
        }

        // the preview: one row per part, each can be left out
        Repeater {
            model: page.resetOpen ? page.resetCats : []
            delegate: SetRow {
                id: rc
                required property var modelData
                readonly property bool on: page.resetPick[modelData.id] === true && modelData.count > 0
                icon: ({ "settings": "gear", "look": "brush", "shortcuts": "kb", "apps": "apps", "startup": "play", "defaults": "list" })[modelData.id] || "list"
                title: modelData.title
                sub: page.catSub(modelData)
                chip: modelData.count === 0 ? "" : (rc.on ? qsTr("Will reset") : qsTr("Left alone"))
                chipTone: rc.on ? "warn" : "dim"
                SetSwitch {
                    visible: rc.modelData.count > 0
                    checked: rc.on
                    tone: page.tone
                    onToggled: page.togglePick(rc.modelData.id)
                }
            }
        }
        SetRow {
            visible: page.resetOpen
            icon: "folder"
            title: qsTr("What will not change")
            sub: page.resetKept.join(" · ")
        }
        SetRow {
            visible: page.resetOpen
            icon: "warn"
            title: page.pickedIds.length === 0 ? qsTr("Nothing is chosen") : qsTr("Reset the chosen parts")
            sub: page.pickedIds.length === 0 ? qsTr("Switch on at least one part above")
                 : qsTr("Everything reset is kept in one bundle, so Undo puts it back · sign out afterwards")
            Row {
                spacing: 8
                SetButton {
                    visible: page.pickedIds.length > 0
                    text: qsTr("Reset")
                    danger: true
                    confirmText: qsTr("Yes, reset (files are kept)")
                    busy: page.resetBusy
                    busyText: qsTr("Resetting…")
                    onClicked: page.resetApply()
                }
                SetButton {
                    text: qsTr("Cancel")
                    ghost: true
                    onClicked: { page.resetOpen = false; page.resetMsg = ""; }
                }
            }
        }

        // earlier resets that can still be put back
        Repeater {
            model: page.resetOpen ? [] : page.openBundles.slice(0, 3)
            delegate: SetRow {
                id: rb
                required property var modelData
                icon: modelData.interrupted ? "warn" : "clock"
                // a reset cut off part-way (power loss, a crash) keeps a journal from before its first move,
                // so it is listed here too and Undo puts back what it had already moved
                title: modelData.interrupted ? qsTr("Reset stopped part-way on %1").arg(page.bundleWhen(modelData))
                                             : qsTr("Reset on %1").arg(page.bundleWhen(modelData))
                sub: modelData.interrupted
                     ? page.plural(modelData.files, qsTr("1 file was moved aside"), qsTr("%1 files were moved aside")) + " · " + qsTr("Undo puts them back")
                     : page.plural(modelData.files, qsTr("1 file kept"), qsTr("%1 files kept")) + " · " + qsTr("Undo puts it all back")
                SetButton {
                    text: qsTr("Undo")
                    onClicked: page.resetUndo(rb.modelData.path)
                }
            }
        }
        // the settings archives the older "Reset Nyxus settings" button made, still put back from here
        SetRow {
            icon: "clock"
            title: qsTr("Put back saved settings")
            visible: !page.resetOpen && page.archives.length > 0
            sub: page.resetNote !== "" ? page.resetNote
                 : (page.archives.length > 0 ? qsTr("The settings saved on %1").arg(page.archives[0].when) : "")
            SetButton {
                text: qsTr("Put back")
                onClicked: page.undoReset(page.archives[0].path)
            }
        }
    }

    // ═══ safe mode (Q-035) ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Safe mode")
        tone: page.tone
        note: qsTr("Safe mode starts the desktop without startup apps, desktop widgets, Station, or your own shortcuts and window rules, so you can fix what stops Nyxus from working. Nothing is changed or removed.")

        SetRow {
            visible: SafeMode.on
            icon: "shield"
            title: qsTr("This sign-in is in safe mode")
            sub: SafeMode.reasonText
            chip: qsTr("Safe mode")
            chipTone: "warn"
            SetButton {
                text: qsTr("Restart normally…")
                onClicked: Bus.requestSessionEnd("logout")
            }
        }
        SetRow {
            icon: "power"
            title: qsTr("Start in safe mode at the next sign-in")
            sub: page.safeNote !== "" ? page.safeNote
                 : qsTr("Once only · the sign-in after that is normal")
            SetSwitch {
                checked: page.safeArmed
                tone: page.tone
                onToggled: function (v) { page.setSafeNext(v, false); }
            }
        }
        SetRow {
            visible: !SafeMode.on
            icon: "power"
            title: qsTr("Sign out and start in safe mode")
            sub: qsTr("Apps are asked to close first, so they can save")
            SetButton {
                text: qsTr("Sign out…")
                onClicked: page.setSafeNext(true, true)
            }
        }
        SetRow {
            icon: "info"
            title: qsTr("Other ways in")
            sub: qsTr("Pick “Nyxus Suxyn (safe mode)” on the sign-in screen (pick “Nyxus Suxyn” there again afterwards), or hold Shift as the desktop starts")
                 + (page.lastSafeText() !== "" ? " · " + page.lastSafeText() : "")
        }
    }

    // ═══ after a problem (Q-035) ═════════════════════════════════════════════════
    SetCard {
        heading: qsTr("After a problem")
        tone: page.tone
        note: qsTr("If the desktop stops and starts again, your Nyxus windows can come back where they were: the same Settings page, folder, note, photo, document or help topic. If it stops again within a minute of starting, you are asked instead.")

        SetRow {
            icon: "refresh"
            title: qsTr("Reopen windows")
            sub: SessionRestore.mode === "off" ? qsTr("Nothing is reopened")
                 : (SessionRestore.mode === "ask" ? qsTr("A notification asks first")
                    : qsTr("They come back at once, where they were"))
            SetChoice {
                key: "crash_reopen"
                defaultValue: "auto"
                tone: page.tone
                options: [
                    { label: qsTr("At once"), value: "auto" },
                    { label: qsTr("Ask first"), value: "ask" },
                    { label: qsTr("Never"), value: "off" }
                ]
            }
        }
        SetRow {
            readonly property var openList: SessionRestore.openNow()
            icon: "win"
            title: qsTr("Open now")
            sub: openList.length === 0 ? qsTr("No Nyxus windows besides this one")
                 : page.openNowText(openList)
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
        heading: qsTr("Crash reports")
        tone: page.tone
        note: qsTr("When a program crashes, Nyxus saves a short report on this computer. Nothing is ever sent anywhere; copy a report only if you want to share it.")

        SetRow {
            icon: "folder"
            title: page.plural(page.crashes.length, qsTr("1 crash report"), qsTr("%1 crash reports"))
            sub: page.crashNote !== "" ? page.crashNote
                 : (pcCrashR.known && !pcCrashR.state) ? qsTr("Crash reports are off · new crashes are not saved")
                 : qsTr("Kept on this computer only · nothing is sent")
            Row {
                spacing: 8
                SetButton {
                    visible: page.crashes.length > 0
                    text: qsTr("Report on the latest")
                    busy: page.viewBusy
                    busyText: qsTr("Collecting…")
                    onClicked: page.viewCrash("last")
                }
                SetButton {
                    text: qsTr("Open folder")
                    ghost: page.crashes.length > 0
                    onClicked: page.openFolder()
                }
            }
        }

        // Q-035c: the same switch as Settings > Privacy (Q-014c), so a quiet list is never a mystery
        SetRow {
            icon: "log"
            title: qsTr("Keep crash reports")
            sub: pcCrashR.sub
            PrivacyChoice { id: pcCrashR; kind: "crash"; tone: page.tone }
        }

        // Q-035: the readable report, right here (what crashed, where, the logs before it, this system)
        SetRow {
            id: reportRow
            visible: page.viewApp !== "" || page.viewBusy
            icon: "log"
            title: page.viewBusy ? qsTr("Collecting the report…") : qsTr("Report · %1").arg(page.viewApp)
            sub: page.viewNote
            Row {
                spacing: 8
                SetButton {
                    visible: page.viewText !== ""
                    text: qsTr("Copy")
                    onClicked: Run.copy(page.viewText, function () { page.viewNote = qsTr("Copied. It stays on this computer; paste it where you choose."); },
                                        function (why) { page.viewNote = qsTr("Could not copy: %1").arg(why); })
                }
                SetButton {
                    text: qsTr("Close")
                    ghost: true
                    onClicked: { page.viewApp = ""; page.viewText = ""; page.viewNote = ""; }
                }
            }
        }
        Item {
            id: reportBox
            visible: page.viewText !== ""
            Layout.fillWidth: true
            implicitHeight: 360
            Flickable {
                id: reportFlick
                anchors.fill: parent
                anchors.margins: Theme.s6
                clip: true
                contentWidth: width
                contentHeight: reportText.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    renderType: Theme.textCrisp
                    id: reportText
                    width: reportFlick.width
                    readOnly: true
                    selectByMouse: true
                    wrapMode: TextEdit.WrapAnywhere
                    text: page.viewText
                    color: Theme.text
                    selectionColor: Theme.soften(Theme.copperGlow, 0.45)
                    selectedTextColor: Theme.text
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tLabel
                    Accessible.role: Accessible.EditableText
                    Accessible.name: qsTr("Crash report")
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
                        onClicked: page.viewCrash(cr.modelData.path)
                    }
                    SetButton {
                        text: qsTr("Copy summary")
                        ghost: true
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
