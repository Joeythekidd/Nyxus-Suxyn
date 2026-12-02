pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Updates & backup ▸ Recovery.
//
// What Windows calls "Recovery" and macOS "Time Machine": go back to an earlier moment of the system,
// make a restore point of your own, put the Nyxus settings back to standard (with an undo), start the
// recovery menu on the next restart, and read the crash reports the computer wrote — all in this window.
//
// Where the work really happens (nothing here is root):
//   · listing         recovery-io.py `points` reads /.snapshots/N/info.xml (world-readable)
//   · restore         `pkexec nyxus-undo preview|apply --pair N..LATEST` — the ONE restore path this build has
//                     (it saves a safety snapshot first, guards the kernel, and finishes at the next restart)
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
    }
    onReshown: page.reload()
    Component.onCompleted: page.reload()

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
                ? qsTr("Restart the computer to finish. Until then, programs that are already running keep using the newer files.")
                : (v && v.detail ? String(v.detail) : page.exitText(code));
            page.reload();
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
    Process { id: rebootProc; running: false; command: ["systemctl", "reboot"] }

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

    // ═══ restore points ═════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Restore points")
        tone: page.tone
        note: page.listRead && !page.rootReadable
              ? qsTr("The list of restore points could not be read on this computer.")
              : qsTr("A restore point is a saved copy of how this computer was at one moment. The system makes one every hour and before every update.")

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

        SetRow {
            visible: page.listRead && page.allPoints.length === 0
            icon: "info"
            title: qsTr("No restore points yet")
            sub: qsTr("Create one above. They are also made automatically.")
        }

        Repeater {
            model: page.shownPoints
            delegate: SetRow {
                id: pr
                required property var modelData
                icon: modelData.kind === "update" ? "refresh" : (modelData.kind === "manual" ? "plus" : "disk")
                title: page.whenText(modelData) + " · " + modelData.label
                sub: page.whatText(modelData)
                chip: modelData.num === page.chosen ? qsTr("Selected") : ""
                chipTone: "accent"
                Row {
                    SetButton {
                        visible: pr.modelData.config === "root"
                        text: qsTr("Restore…")
                        busy: page.planBusy && page.chosen === pr.modelData.num
                        busyText: qsTr("Checking…")
                        onClicked: page.previewRestore(pr.modelData.num)
                    }
                }
            }
        }

        SetRow {
            visible: page.allPoints.length > page.shownMax
            icon: "more"
            title: page.showAll ? qsTr("Show fewer") : page.plural(page.allPoints.length - page.shownMax, qsTr("Show 1 more"), qsTr("Show %1 more"))
            navigates: true
            onActivated: page.showAll = !page.showAll
        }

        SetRow {
            visible: page.listRead && page.rootReadable && !page.homeReadable
            icon: "lock"
            title: qsTr("Home folder restore points are private")
            sub: qsTr("They are listed here only when this account may read them. Your own files can be copied back from them in Files.")
        }
    }

    // the plain-words card for the chosen restore point
    SetCard {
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
            visible: page.plan !== null
            icon: "shield"
            title: qsTr("Safe to try")
            sub: qsTr("A new restore point is saved first, so this itself can be undone. The change finishes when you restart the computer.")
        }
        SetRow {
            visible: page.plan !== null || page.restored
            icon: "power"
            title: page.restored ? qsTr("Restart to finish") : qsTr("Restore system files to this point")
            sub: page.restored ? qsTr("Save your work first. The computer restarts straight away.") : qsTr("Press once to arm it, press again to restore.")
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
                    text: qsTr("Restart now")
                    danger: true
                    confirmText: qsTr("Restart the computer")
                    onClicked: rebootProc.running = true
                }
                SetButton {
                    text: page.restored ? qsTr("Later") : qsTr("Cancel")
                    ghost: true
                    onClicked: page.cancelRestore()
                }
            }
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
                 ? qsTr("Puts back the settings saved on %1 (%2 archive(s) kept in ~/.local/state/nyxus/recovery)").arg(page.archives[0].when).arg(page.archives.length)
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
        heading: qsTr("Crash reports")
        tone: page.tone
        note: qsTr("When a program crashes, Nyxus saves a short report on this computer. Nothing is ever sent anywhere; copy a report only if you want to share it.")

        SetRow {
            icon: "folder"
            title: page.plural(page.crashes.length, qsTr("1 crash report"), qsTr("%1 crash reports"))
            sub: page.crashNote !== "" ? page.crashNote : (page.crashDir !== "" ? page.crashDir : "")
            Row {
                SetButton {
                    text: qsTr("Open folder")
                    onClicked: page.openFolder()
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
