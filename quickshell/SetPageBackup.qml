pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Accounts ▸ Backup & rollback.
// snapper list in this window. Take a snapshot through polkit. No terminal.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Backup & rollback")
    ownStage: true
    blurb: qsTr("On-disk restore points and update rollback for the system, plus off-disk backups for your personal files.")

    property var snaps: []
    property bool readable: false
    property string lastNote: ""      // the last ACTION's result — never the list's
    property bool lastOk: true
    property string rebootNote: ""
    // which section asked for the backup tool's last answer, so it is said once, where it was asked
    // ("target" | "restore" | "run"); it was printed in all three sections at once (batch 4)
    property string bkNoteAt: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }
    property string listNote: ""      // why the list is empty or missing
    property bool refused: false      // snapper answered "No permissions."

    function reload() { listProc.running = true; }
    // TRK-4300: the readable /.snapshots list first; snapper is the fallback
    // (diskProc calls reload() itself when /.snapshots cannot be read).
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.nowMs = Date.now();
        UpdateWatch.lookForJobs();
        diskProc.running = true;
        undoCheckProc.running = true;
        bkProbe.running = true;
        page.rbReload();
    }

    Component.onCompleted: {
        UpdateWatch.lookForJobs();
        diskProc.running = true; undoCheckProc.running = true; bkProbe.running = true; page.rbReload();
        // what ended while the page was away, or is still going
        page.rbApplied(); page.bkRan(); page.bkRestored(); page.rbRan(); page.rbRestored();
    }

    // ── audit B1 · whatever changes something is a JOB, not a Process of this page ──────────────
    // A roll back, a backup and a restore are systemd user units that UpdateWatch starts and follows:
    // they go on when this page, Settings or the shell goes away, and the page picks them up again.
    // What only looks (previews, dry runs, lists) stays a Process here and may end with the page.
    readonly property var undoJob: UpdateWatch.rollbackJob
    readonly property var bkJob: UpdateWatch.backupJob
    readonly property var bkRestoreJob: UpdateWatch.restoreJob
    readonly property var rbJob: UpdateWatch.vaultJob
    readonly property var rbRestoreJob: UpdateWatch.vaultRestoreJob
    Connections { target: page.undoJob; function onFinished() { page.rbApplied(); page.diskReload(); } }
    Connections { target: page.bkJob; function onFinished() { page.bkRan(); page.bkReload(); page.bkReloadList(); } }
    Connections { target: page.bkRestoreJob; function onFinished() { page.bkRestored(); page.bkReload(); } }
    Connections { target: page.rbJob; function onFinished() { page.rbRan(); page.rbSnaps = []; page.rbReload(); } }
    Connections { target: page.rbRestoreJob; function onFinished() { page.rbRestored(); } }
    // T-0243: a drive put in or pulled out is seen here too (UsbWatch owns the udev stream, as for Drives). `status` only looks;
    // `list` would open a drive somebody has just closed, so it is asked only for a place that status finds in reach.
    Connections { target: UsbWatch; function onDevicesChanged() { page.bkFollow(); } }
    function bkFollow() {
        if (!page.bkPresent) return;
        page.bkMoved = true;
        page.bkReload();
        if (!bkDrivesProc.running) bkDrivesProc.running = true;
        page.rbReload();
    }
    property bool bkMoved: false        // the next answer of `status` says whether what was listed is still at hand
    // while the page is on screen it shows how a job came out itself; otherwise UpdateWatch says so in a toast
    Binding { target: UpdateWatch; property: "backupOpen"; value: !!(page.Window.window && page.Window.window.visible) }

    // ── TRK-3745 · one parser, two callers ──────────────────────────────
    // The bare list below and the elevated one further down produce exactly
    // the same text, so they must not read it two different ways.
    //
    // `refusalIn` is the important half. snapper answers a caller who is not
    // in the config's ALLOW_USERS with the words "No permissions." — and the
    // 2026-09-08 audit recorded it doing so while EXITING 0. It exits 1 when
    // measured here, so the exit code alone may or may not be a lie
    // depending on version and dbus path; either way a caller that trusts it
    // reads a refusal as an empty list, and "you have no restore points" is
    // the most dangerous sentence this page could get wrong. So the text is
    // checked as well as the status, and a refusal is a refusal from either.
    function refusalIn(t) {
        var s = String(t);
        return s.indexOf("No permissions") >= 0 || s.indexOf("no permissions") >= 0;
    }

    // ── audit-0908 · TRK-3963 · CLI text is not UI copy ─────────────────
    //
    // Seven places on this page assigned `String(v.error)` straight into the
    // note under a control. `nyxus-backup`'s messages are written for a
    // terminal and are correct there — the restore preview showed
    //
    //     no reachable target (plug the drive in, or pass --from DIR)
    //
    // to somebody who has no terminal open and no way to pass a flag,
    // elided mid-sentence because the row is not that wide
    // (docs/proof/audit-0908/shots/28-backup.png).
    //
    // The fix is NOT to hide the tool's output — an error nobody can see is
    // worse than an ugly one. It is to answer the question the person on this
    // page is actually asking ("what do I do now?") for the causes we know,
    // and to be plain about the provenance of the rest. An unrecognised
    // message is still shown, prefixed so it reads as a report FROM the tool
    // rather than as an instruction from this page, with any "(pass --x …)"
    // aside removed — that aside is advice for a caller who has a command
    // line, and this page is the reason they do not.
    //
    // Matched on substrings rather than exact text on purpose: these strings
    // carry drive names and paths, and a table of exact sentences would be a
    // second copy of the helper's wording to keep in step.
    function bkSay(raw) {
        var s = String(raw || "").trim();
        if (s === "")
            return "";
        s = s.replace(/^refused: /, "");
        if (s.indexOf("This is not the drive you set up") >= 0)
            return qsTr("This is not the drive you set up · nothing was copied to it or read from it. Plug in the right one, or forget this place and add it again.");
        if (s.indexOf("cannot tell whether this is the drive") >= 0)
            return qsTr("It is not certain that this is your backup drive · forget this place and add it again while the drive is plugged in.");
        if (s.indexOf("Plug it in first") >= 0)
            return qsTr("Plug the drive in first, then add it · the exact drive is remembered, not only its label.");
        if (s.indexOf("more than one drive labelled") >= 0)
            return qsTr("Two drives with that label are plugged in · unplug the other one first.");
        if (s.indexOf("nothing is connected at") >= 0)
            return qsTr("The drive or network folder for this destination is not connected.");
        if (s.indexOf("backup or restore is still running") >= 0)
            return qsTr("Another backup or restore is still running · wait for it to finish.");
        if (s.indexOf("files off the only copy") >= 0)
            return qsTr("It would take many files off the only copy, so nothing was changed.");
        if (s.indexOf("are newer than this backup") >= 0)
            return qsTr("Some files here are newer than the backup, so nothing was changed · look at the preview again.");
        if (s.indexOf("backup from this computer on") >= 0)
            return qsTr("That drive has no backup from this computer · choose another computer's backup first.");
        if (s.indexOf("not enough room") >= 0)
            return qsTr("There is not enough room for it, so nothing was changed.");
        if (s.indexOf("no reachable target") >= 0)
            return qsTr("No backup destination is reachable · plug in the drive you set up, or add one below.");
        if (s.indexOf("is plugged in") >= 0 && s.indexOf("no drive labelled") >= 0)
            return qsTr("The drive this destination points at is not plugged in.");
        if (s.indexOf("not mounted") >= 0)
            return qsTr("The drive is plugged in but not mounted, so nothing can be written to it.");
        if (s.indexOf("is not a NyxusBackup folder") >= 0)
            return qsTr("That folder holds no NYXUS backup · there is no NyxusBackup directory inside it.");
        if (s.indexOf("holds no backups") >= 0)
            return qsTr("That destination has no backups on it yet.");
        if (s.indexOf("is not a folder that exists right now") >= 0)
            return qsTr("That destination folder does not exist right now.");
        if (s.indexOf("same filesystem as your home") >= 0)
            return qsTr("That destination is on the same disk as your home folder, so it would not survive that disk failing. Pick somewhere else.");
        if (s.indexOf("snapshot") >= 0 && s.indexOf("no ") === 0)
            return qsTr("There is no snapshot on that destination to restore from.");
        if (s.indexOf("rsync is not installed") >= 0)
            return qsTr("The copying tool rsync is not installed, so backups cannot run on this computer.");
        if (s.indexOf("rsync exit") >= 0)
            return qsTr("The copy stopped part-way. The backup tool reported: %1")
                       .arg(s.replace(/^rsync exit [0-9]+:\s*/, ""));
        // Unknown. Say where it came from, and drop the terminal advice.
        return qsTr("The backup tool reported: %1")
                   .arg(s.replace(/\s*\((?:[^()]*--[^()]*)\)\s*/g, " ").trim());
    }

    function parseList(text) {
        var out = [];
        var lines = String(text).split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var l = lines[i].trim();
            if (l === "" || l.indexOf("current") >= 0) continue;
            out.push({ line: l });
        }
        return out;
    }

    Process {
        id: listProc
        running: false
        command: ["snapper", "--no-headers", "-c", "root", "list", "--columns", "number,date,description"]
        property string outText: ""
        property string errText: ""
        onRunningChanged: if (running) { outText = ""; errText = ""; }
        stdout: StdioCollector {
            onStreamFinished: { listProc.outText = String(this.text); }
        }
        stderr: StdioCollector {
            onStreamFinished: { listProc.errText = String(this.text); }
        }
        onExited: function (code) {
            var refused = page.refusalIn(listProc.outText)
                          || page.refusalIn(listProc.errText);
            page.snapsAsked = true;
            page.refused = refused;
            page.readable = code === 0 && !refused;
            page.snaps = page.readable ? page.parseList(listProc.outText) : [];
            if (page.readable)
                page.listNote = "";
            else if (refused)
                // Name the actual cause. This is not "snapper is broken" and
                // it is not "you have no snapshots": snapper ships
                // ALLOW_USERS empty, so it refuses to list for anyone but
                // root. Installs made after TRK-3745 set it during
                // postinstall; this machine predates that.
                page.listNote = qsTr("Snapshots can only be listed by an administrator. The button below asks for a password and shows them.");
            else
                page.listNote = qsTr("Snapshots could not be listed. The snapshot tool may be missing, or this disk does not support them.");
        }
    }

    // The way out that does not need a terminal and does not need the config
    // changed: ask once, with a password, on purpose. Not run automatically —
    // a page that raises a polkit prompt just by being opened trains people
    // to click through them.
    Process {
        id: elevListProc
        running: false
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",
                  "/usr/bin/pkexec", "/usr/local/libexec/nyxus-backup-helper", "snapshots"]      // audit D3: a fixed verb, never snapper itself
        property string outText: ""
        onRunningChanged: if (running) outText = "";
        stdout: StdioCollector {
            onStreamFinished: { elevListProc.outText = String(this.text); }
        }
        onExited: function (code) {
            if (code === 0 && !page.refusalIn(elevListProc.outText)) {
                page.snaps = page.parseList(elevListProc.outText);
                page.readable = true;
                page.listNote = "";
            } else {
                page.lastOk = false;
                page.lastNote = qsTr("Could not read the snapshot list even with a password.");
            }
        }
    }

    Process {
        id: takeProc
        running: false
        // TRK-4300: bounded like HardwareCaps — a dismissed prompt no longer
        // leaves the button busy forever. 124 = timed out, 126/127 = cancelled.
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",
                  "/usr/bin/pkexec", "/usr/local/libexec/nyxus-backup-helper", "create", "Settings"]
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0 ? qsTr("Snapshot taken.")
                          : (code === 126 || code === 127
                             ? qsTr("The password prompt was cancelled, so no snapshot was taken.")
                             : qsTr("Could not take a snapshot."));
            if (page.diskRead)
                page.diskReload();
            else
                page.reload();
        }
    }

    // ══ TRK-4300 · RESTORE FROM A SNAPSHOT, WITHOUT A TERMINAL ═══════════
    //
    // The list. snapper will not `list` for this account (ALLOW_USERS is
    // empty), but on this layout /.snapshots/N/info.xml is world-readable, so
    // settings-io.py `snapshots-list` reads the records straight from disk and
    // the page shows them with no password. The old snapper path above stays
    // as the fallback for a machine where /.snapshots is closed.
    //
    // What each snapshot offers is only what the installed tools do safely —
    // checked against this machine on 2026-11-20, not assumed:
    //
    //   Browse files        /.snapshots/N/snapshot is a read-only copy of the
    //                       system; Files opens it (`qs ipc call files at`)
    //                       and a person copies back what they need. Nothing
    //                       else changes. /home is its own subvolume with its
    //                       own root-only snapshots, so this is system files.
    //   Undo this change    a snap-pac pre/post pair → nyxus-undo --pair
    //                       PRE..POST. One transaction; later work survives.
    //   Roll back to here   nyxus-undo --pair N..LATEST: every root-subvolume
    //                       file changed since N goes back. NOT `snapper
    //                       rollback` — this machine boots `rootflags=subvol=@`
    //                       with `subvol=/@` in fstab, so snapper's default-
    //                       subvolume switch would never take effect. Running
    //                       programs keep the new files until a restart, so the
    //                       page says it finishes at the next restart.
    //   Start from it       grub-btrfs lists bootable snapshots in the start-up
    //                       menu (grub-btrfsd is enabled); the page says so per
    //                       snapshot and does not try to drive GRUB.
    //
    // Both writes go through nyxus-undo (safety snapshot first, kernel guard,
    // initramfs rebuild), preview first, then a danger confirm. Timeouts are
    // the tool's documented ones: 180 s preview, 3900 s apply.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))

    property var disk: []              // every snapshot record, newest first
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function dayOf(ms) { var d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    function dateOf(day) { var d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); }     // dayOf, the other way round
    // "2026-12-25 14:43", as the list writes it, in the clock the rest of the system shows; anything else as it came
    function snapWhen(text) {
        var a = /^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d)/.exec(String(text || ""));
        if (!a) return String(text || "");
        var d = new Date(Number(a[1]), Number(a[2]) - 1, Number(a[3]), Number(a[4]), Number(a[5])), back = page.dayNow - page.dayOf(d.getTime()), t = Qt.formatTime(d, Prefs.timeFmt);
        if (back === 0) return qsTr("Today") + " " + t;
        return back === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(d, d.getFullYear() === page.dateOf(page.dayNow).getFullYear() ? "MMM d" : "MMM d yyyy") + ", " + t;
    }
    property bool diskRead: false
    property bool snapsAsked: false    // T-0243: one of the two ways to list them has answered, if only with a refusal
    property int latest: 0
    property bool grubBtrfs: false
    property bool snapAll: false
    property int chosen: 0             // snapshot number picked below
    property bool undoReady: false     // nyxus-undo check said yes
    property string undoWhy: qsTr("Asking whether changes can be put back…")
    property string rbMode: ""         // "pair" | "rollback" — what the plan is for
    property var rbPlan: null
    property string rbHead: ""
    property string rbDetail: ""
    property bool rbDone: false
    property string browseNote: ""

    function snapByNum(n) {
        for (var i = 0; i < page.disk.length; ++i)
            if (page.disk[i].num === n)
                return page.disk[i];
        return null;
    }

    // The rows people read: a snap-pac PRE is folded into its POST, so a
    // package change is one line, not two.
    readonly property var shownSnaps: {
        var posts = {};
        for (var i = 0; i < page.disk.length; ++i)
            if (page.disk[i].type === "post" && page.disk[i].pre > 0)
                posts[page.disk[i].pre] = true;
        var out = [];
        for (var j = 0; j < page.disk.length; ++j)
            if (!(page.disk[j].type === "pre" && posts[page.disk[j].num]))
                out.push(page.disk[j]);
        return out;
    }

    function snapTitle(s) {
        var d = String(s.description || "");
        if (s.type === "post")
            return qsTr("Package change: %1").arg(d !== "" ? d : qsTr("package manager"));
        if (d === "timeline")
            return qsTr("Hourly restore point");
        if (d === "")
            return qsTr("Restore point");
        return d;
    }

    function snapKind(s) {
        if (s.type === "post" || s.type === "pre") return qsTr("Package change");
        if (s.cleanup === "timeline") return qsTr("Automatic");
        if (/update/i.test(String(s.description))) return qsTr("Before update");
        return qsTr("Saved");
    }

    readonly property var choiceOptions: {
        var out = [];
        for (var i = 0; i < page.shownSnaps.length; ++i) {
            var s = page.shownSnaps[i];
            out.push({ value: s.num, label: page.snapWhen(s.date) + " — " + page.snapTitle(s),
                       sub: "#" + s.num });
        }
        return out;
    }

    readonly property var chosenSnap: page.snapByNum(page.chosen)

    function exitText(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer in time · either the password prompt was not answered or the work ran past its limit. Nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        return "";
    }

    function diskReload() { if (!diskProc.running) diskProc.running = true; }

    Process {
        id: diskProc
        running: false
        command: ["python3", page.io, "snapshots-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.diskRead = !!(v && v.ok && v.readable);
                if (!page.diskRead) {
                    page.rbForgetPlan();
                    page.reload();          // fall back to the snapper path
                    return;
                }
                page.snapsAsked = true;
                page.disk = v.snapshots || [];
                page.latest = v.latest || 0;
                page.grubBtrfs = !!v.grubBtrfs;
                page.readable = true;
                page.listNote = "";
                if (page.rbPlan && !(page.snapByNum(Number(page.rbPlan.pre)) && page.snapByNum(Number(page.rbPlan.post))))
                    page.rbForgetPlan();
                if (page.chosenSnap === null) {
                    page.rbForgetPlan();
                    page.chosen = page.shownSnaps.length > 0 ? page.shownSnaps[0].num : 0;
                }
            }
        }
        onExited: function (code) { if (code !== 0 && !page.diskRead) page.reload(); }
    }

    Process {
        id: undoCheckProc
        running: false
        command: ["env", page.execPath, "nyxus-undo", "check", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.undoReady = !!(v && v.ok === true && !v.refusal);
                page.undoWhy = page.undoReady ? ""
                             : (v && v.headline ? String(v.headline)
                                                : qsTr("The undo tool gave no answer, so nothing can be put back from here."));
            }
        }
        onExited: function (code) {
            if (code === 127) Qt.callLater(function () {        // after its (empty) answer has been read
                page.undoReady = false;
                page.undoWhy = qsTr("The undo tool is not installed, so nothing can be put back from here.");
            });
        }
    }

    function pairFor(mode) {
        var s = page.chosenSnap;
        if (!s) return "";
        if (mode === "pair")
            return s.type === "post" && s.pre > 0 ? (s.pre + ".." + s.num) : "";
        return s.num < page.latest ? (s.num + ".." + page.latest) : "";
    }

    // T-0243: a plan made on a list that is gone is not carried out ("Roll back now" stood ready again after the next good read)
    function rbForgetPlan() {
        if (page.rbPlan === null || page.undoJob.busy) return;
        page.rbPlan = null;
        page.rbHead = "";
        page.rbDetail = "";
    }
    function rbPreview(mode) {
        if (rbPreviewProc.running || page.undoJob.busy)
            return;
        var pair = page.pairFor(mode);
        if (pair === "")
            return;
        page.rbMode = mode;
        page.rbPlan = null;
        page.rbDone = false;
        page.rbHead = "";
        page.rbDetail = "";
        rbPreviewProc.command = ["env", page.rootPath, "timeout", "-k", "5", "180",
                                 "/usr/bin/pkexec", "nyxus-undo", "preview", "--pair", pair, "--json"];
        rbPreviewProc.running = true;
    }

    function rbApply() {
        if (!page.rbPlan)
            return;
        const pair = String(page.rbPlan.pre) + ".." + String(page.rbPlan.post);
        page.undoJob.start(["env", page.rootPath, "timeout", "-k", "5", "3900",
                            "/usr/bin/pkexec", "nyxus-undo", "apply", "--pair", pair, "--confirm", "--json"],
                           { from: "backup", mode: page.rbMode,
                             title: page.rbMode === "pair" ? qsTr("Undoing a package change") : qsTr("Rolling the system back") });
    }
    // what the job answered; also asked when the page opens, for one that ended while it was away
    function rbApplied() {
        const job = page.undoJob, v = job.result;
        if (job.busy || !job.seen || job.phase === "" || job.meta.from !== "backup")
            return;
        page.rbMode = String(job.meta.mode || "rollback");
        page.rbPlan = null;
        page.rbDone = !!(job.ok && v && v.ok === true);
        page.rbHead = v && v.headline ? String(v.headline)
                    : job.phase === "refused" ? qsTr("Nothing was changed") : qsTr("The change did not report back");
        page.rbDetail = v && v.detail ? String(v.detail)
                      : job.phase === "refused" ? job.problem
                      : job.phase === "lost" ? qsTr("It was stopped before it finished. Check first to see where things stand.")
                      : page.exitText(job.code) !== "" ? page.exitText(job.code)
                      : qsTr("The undo tool stopped (%1) without a readable answer.").arg(job.code);
    }

    // the system files have one owner at a time: an undo and an update never run side by side
    readonly property bool sysBusy: page.undoJob.busy || UpdateWatch.updateJob.busy

    // snapper's CSV dates are local time (unless --utc is given); honour an explicit Z or offset if present.
    function snapTime(raw) {
        var s = String(raw || "").trim();
        var m = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?$/.exec(s);
        var d = m
            ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6] || 0))
            : new Date(s.replace(" ", "T").replace(/z$/, "Z").replace(/([+-]\d\d)(\d\d)$/, "$1:$2"));
        return isNaN(d.getTime()) ? String(raw) : Qt.formatDateTime(d, ("ddd d MMM yyyy, " + Prefs.timeFmt));
    }

    function planLine(p) {
        return qsTr("%1 · snapshots #%2 → #%3 · %4 · %5 would change back")
            .arg(page.snapTime(p.when)).arg(p.pre).arg(p.post)
            .arg(page.plural(p.package_count, qsTr("1 package"), qsTr("%1 packages")))
            .arg(page.plural(p.files, qsTr("1 file"), qsTr("%1 files")));
    }

    Process {
        id: rbPreviewProc
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: rbPreviewProc.outText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(rbPreviewProc.outText); } catch (e) { v = null; }
            if (v && v.ok && v.plan && !page.diskRead)
                return;                     // the list went away meanwhile: a plan nobody can check against it is not kept
            if (v && v.ok && v.plan) {
                page.rbPlan = v.plan;
                page.rbHead = page.rbMode === "pair"
                    ? qsTr("Undoing this would revert: %1").arg(String(v.plan.label))
                    : qsTr("Rolling back would put the system back to #%1").arg(v.plan.pre);
                page.rbDetail = page.planLine(v.plan);
                return;
            }
            page.rbPlan = null;
            page.rbHead = v && v.headline ? String(v.headline) : qsTr("Could not check what would change");
            page.rbDetail = v && v.detail ? String(v.detail)
                          : (page.exitText(code) !== "" ? page.exitText(code)
                             : qsTr("The undo tool stopped (%1) without a readable answer.").arg(code));
        }
    }

    // Backstop in case `timeout` itself is missing or stuck.
    Timer { interval: 200000; running: rbPreviewProc.running
            onTriggered: if (rbPreviewProc.running) rbPreviewProc.running = false }

    Process {
        id: browseProc
        running: false
        onExited: function (code) {
            page.browseNote = code === 0 ? ""
                : qsTr("Files did not open (exit %1). The snapshot is at %2").arg(code)
                      .arg(page.chosenSnap ? page.chosenSnap.path : "");
        }
    }


    readonly property int _snapCount: page.diskRead ? page.shownSnaps.length : page.snaps.length
    readonly property int _driveReady: {
        var n = 0;
        for (var i = 0; i < page.bkTargets.length; ++i)
            if (page.bkTargets[i].reachable) n++;
        return n;
    }

    // ══ T-0146 · THE NIGHTS ════════════════════════════════════════════════════════════════════
    // The last fourteen days, one upright each, read from the backup tool's own record of its runs: a night that
    // ran stands lit and as tall as what it checked, a night that did not finish is red, and a night with no run
    // is only its mark on the line. Nothing here is counted by the page: a day with no record shows no upright.
    readonly property int nightSpan: 14
    readonly property var nights: {
        const out = [];
        const day0 = page.dateOf(page.dayNow).getTime();
        for (let i = page.nightSpan - 1; i >= 0; --i) {
            const d = new Date(day0);
            d.setDate(d.getDate() - i);
            out.push({ at: d.getTime(), dom: d.getDate(), ran: 0, done: 0, bad: false, bytes: 0, today: i === 0 });
        }
        // the tool's own tally of each day (every run of the day is in it, however many there were)
        for (let k = 0; page.bkDays !== null && k < page.bkDays.length; ++k) {
            const r = page.bkDays[k] || {};
            const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(r.day || ""));
            if (!m) continue;
            const at = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])).getTime();
            for (let n = 0; n < out.length; ++n) {
                if (out[n].at !== at) continue;
                out[n].ran = Number(r.runs) || 0;
                out[n].done = Number(r.done) || 0;
                out[n].bad = out[n].ran > 0 && r.ok === false;
                out[n].bytes = Number(r.bytes) || 0;
            }
        }
        // an older tool gives no tally: then the runs it lists are counted, and nightsKnown says how far they reach
        for (let k = 0; page.bkDays === null && k < page.bkRuns.length; ++k) {
            const r = page.bkRuns[k];
            const t = Date.parse(String((r && r.when) || ""));
            if (isNaN(t)) continue;
            const w = new Date(t);
            const at = new Date(w.getFullYear(), w.getMonth(), w.getDate()).getTime();
            for (let n = 0; n < out.length; ++n) {
                if (out[n].at !== at) continue;
                out[n].ran += 1;
                if (r.ok !== false) out[n].done += 1;
                out[n].bad = r.ok === false;                    // the day's newest run speaks for the day
                out[n].bytes = Math.max(out[n].bytes, Number(r.bytes) || 0);
            }
        }
        return out;
    }
    readonly property real nightsTop: {
        let m = 0;
        for (let i = 0; i < page.nights.length; ++i) m = Math.max(m, page.nights[i].bytes);
        return m;
    }
    // How many of the fourteen days the record speaks for. With the tool's tally: all of them. An older tool lists its
    // last ten runs and no more, so when that list is full the days before its oldest run are not known, and the count
    // below is said of the days it does reach.
    readonly property int nightsKnown: {
        if (page.bkDays !== null || page.bkRuns.length < 10) return page.nightSpan;
        let first = NaN;
        for (let k = 0; k < page.bkRuns.length; ++k) {
            const t = Date.parse(String((page.bkRuns[k] && page.bkRuns[k].when) || ""));
            if (!isNaN(t) && (isNaN(first) || t < first)) first = t;
        }
        if (isNaN(first)) return page.nightSpan;
        const w = new Date(first), at = new Date(w.getFullYear(), w.getMonth(), w.getDate()).getTime();
        let n = 0;
        for (let i = 0; i < page.nights.length; ++i) if (page.nights[i].at >= at) n++;
        return Math.max(1, Math.min(page.nightSpan, n));
    }
    // days with a backup: a day counts when a run on it FINISHED (a run that broke off is not a backup)
    readonly property int nightsRan: {
        let n = 0;
        for (let i = page.nights.length - page.nightsKnown; i < page.nights.length; ++i) if (i >= 0 && page.nights[i].done > 0) n++;
        return n;
    }
    // whole days since the newest run (-1: there is none)
    readonly property int daysSince: page.bkLastAge < 0 ? -1 : Math.floor(page.bkLastAge / 1440)
    readonly property bool lastFailed: page.bkLastRun !== null && page.bkLastRun !== undefined && page.bkLastRun.ok === false
    // it runs every day by itself, and yet at least one night went by with no run
    readonly property bool nightsMissed: page.bkScheduled && page.daysSince >= 2
    readonly property var awayPlace: {
        for (let i = 0; i < page.bkTargets.length; ++i)
            if (!page.bkTargets[i].reachable) return page.bkTargets[i];
        return null;
    }
    readonly property bool hasPlace: page.bkPresent && page.bkTargets.length > 0
    function placeIcon(t) { return t && t.ssh ? "folder-remote" : t && t.label ? "drive-removable-media" : "drive-harddisk"; }
    function lastDayText() { return isNaN(page.bkLastMs) ? "" : new Date(page.bkLastMs).toLocaleDateString(Qt.locale(), Locale.LongFormat); }

    // ══ T-0243 · THE ENCRYPTED BACKUP COUNTS TOO ═══════════════════════════════════════════════
    // Somebody whose only backup is the encrypted one was told "No backup yet". With no plain place set up it is the
    // one the stage speaks of. And nothing is said of either before it has answered: "no backup" is a claim.
    readonly property bool byVault: !page.hasPlace && !page.bkStatusFailed && page.rbConfigured
    readonly property bool vaultUnknown: page.rbHave && page.rbProbed && page.rbStatus === null      // it is installed and gave no answer
    readonly property bool stageReading: !page.bkProbed || page.bkPresent && !page.bkStatusSeen || !page.hasPlace && !page.bkStatusFailed && !page.rbProbed
    readonly property var rbTry: page.rbStatus ? page.rbStatus.last_attempt || null : null
    readonly property bool rbBroke: !!(page.rbTry && page.rbTry.ok === false && page.rbTry.away !== true)
    readonly property string vaultTitle: page.rbJob.busy ? qsTr("Backing up") : page.rbBroke ? qsTr("The last encrypted backup did not finish")
        : page.rbLast ? qsTr("Encrypted backup made %1").arg(page.rbAge(page.rbLast.when)) : qsTr("The encrypted backup has not run yet")
    readonly property string vaultSub: page.rbJob.busy ? qsTr("You can close Settings: the backup goes on without it")
        : String(page.rbStatus && page.rbStatus.problem || "") !== "" ? page.rbProblem(page.rbStatus)
        : page.rbStatus && page.rbStatus.schedule && page.rbStatus.schedule.enabled ? qsTr("Once a day, as soon as the backup drive is reachable") : qsTr("Nothing runs it for you: start it under Encrypted backup below")
    readonly property string vaultTone: page.rbJob.busy ? "ok" : page.rbBroke ? "bad" : !page.rbLast || page.rbStatus.overdue === true ? "warn" : "ok"
    // its last runs (the tool lists ten) on the same fourteen days; before the oldest of a full list nothing is known
    readonly property var vaultDays: {
        const runs = page.rbStatus && Array.isArray(page.rbStatus.runs) ? page.rbStatus.runs : [], out = [], now = page.dateOf(page.dayNow);
        let first = NaN;
        for (const r of runs) { const t = Date.parse(String(r.when || "")); if (!isNaN(t) && (isNaN(first) || t < first)) first = t; }
        const from = runs.length >= 10 && !isNaN(first) ? new Date(first).setHours(0, 0, 0, 0) : 0;
        for (let i = page.nightSpan - 1; i >= 0; --i) {
            const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
            out.push({ at: d.getTime(), dom: d.getDate(), n: 0, done: 0, bad: false, bytes: 0, known: d.getTime() >= from });
        }
        for (const r of runs) {
            const t = Date.parse(String(r.when || ""));
            if (isNaN(t) || r.dry_run === true || r.skipped === true) continue;
            const at = new Date(t).setHours(0, 0, 0, 0);
            for (const d of out) if (d.at === at) { d.n++; d.bad = r.ok !== true; if (r.ok === true) d.done++; d.bytes = Math.max(d.bytes, Number(r.total_bytes) || 0); }
        }
        return out;
    }
    readonly property int vaultRan: page.vaultDays.reduce(function (n, d) { return n + (d.done > 0 ? 1 : 0); }, 0)
    readonly property int vaultSpan: page.vaultDays.reduce(function (n, d) { return n + (d.known ? 1 : 0); }, 0)
    component Days: Item {
        id: days
        property var list: []
        readonly property real most: { var m = 1; days.list.forEach(function (d) { m = Math.max(m, d.bytes); }); return m; }
        readonly property int tall: 56
        readonly property real cell: days.width / Math.max(1, days.list.length)
        implicitHeight: days.tall + Theme.s3 + Theme.tMicro + Theme.s2
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: days.tall; width: parent.width; strength: 0.4 }
        Repeater {
            model: days.list
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                x: day.index * days.cell; width: days.cell; height: days.implicitHeight
                SetHero.Bar {
                    visible: day.modelData.n > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(days.cell * 0.34)))
                    height: day.modelData.bad ? Theme.s4 : Math.round(Theme.s4 + (days.tall - Theme.s4 - Theme.s2) * Math.sqrt(day.modelData.bytes / days.most))
                    y: days.tall - height
                    tone: day.modelData.bad ? "bad" : "ok"
                }
                Rectangle {
                    visible: day.modelData.n === 0 && day.modelData.known
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall - height; width: Theme.s2; height: Theme.s2; radius: width / 2
                    color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.28)
                }
                SetHero.Tag {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall + Theme.s3
                    text: String(day.modelData.dom); on: day.index === days.list.length - 1
                    opacity: day.modelData.known ? 1 : 0.4
                }
            }
        }
    }

    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed
        visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Backup")
            tone: page.stageReading ? "dim" : page.byVault ? page.vaultTone : page.bkJob.busy ? "ok" : page.bkPresent && page.bkStatusFailed ? "bad" : !page.hasPlace ? "warn"
                : page.lastFailed ? "bad" : page.bkLastAge < 0 || page.nightsMissed || page._driveReady === 0 ? "warn" : "ok"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    kicker: page.byVault && !page.stageReading ? qsTr("Encrypted") : page.bkJob.busy || page.stageReading || !page.hasPlace || page.bkStatusFailed ? ""
                          : page.bkScheduled ? qsTr("Every day by itself") : qsTr("Only when you start it")
                    // what is wrong comes first: nothing read, no place, a run that broke off, nights with no run
                    title: page.stageReading ? qsTr("Reading your backups")
                         : page.byVault ? page.vaultTitle
                         : page.bkJob.busy ? qsTr("Backing up")
                         : page.bkPresent && page.bkStatusFailed ? qsTr("Backup status cannot be read")
                         : !page.hasPlace && page.vaultUnknown ? qsTr("The encrypted backup cannot be read")
                         : !page.bkPresent ? qsTr("Backups on this disk only")
                         : page.bkTargets.length === 0 ? qsTr("No backup yet")
                         : page.lastFailed ? qsTr("The last backup did not finish")
                         : page.bkLastAge < 0 ? qsTr("Not backed up yet")
                         : page.nightsMissed ? qsTr("No backup for %1 days").arg(Math.round(page.bkLastAge / 1440))    // the same count the figure beside it shows
                         : qsTr("Backed up %1 %2").arg(page.bkAgeValue()).arg(page.bkAgeUnit())
                    sub: page.stageReading ? ""
                       : page.byVault ? page.vaultSub
                       : page.bkJob.busy ? qsTr("You can close Settings: the backup goes on without it")
                       : page.bkPresent && page.bkStatusFailed ? qsTr("The backup tool gave no answer, so nothing here is known. Try again asks once more.")
                       : !page.hasPlace && page.vaultUnknown ? qsTr("Whether your files are backed up is not known just now")
                       : !page.hasPlace ? qsTr("Choose a place off this computer. Restore points below protect the system, not your files if the drive fails.")
                       : page.lastFailed ? qsTr("Nothing already saved was lost. Press Back up now to run it again.")
                       : page.nightsMissed || page.bkLastAge < 0
                         ? (page._driveReady === 0 && page.awayPlace !== null
                            ? qsTr("%1 is not in reach. Connect it and the next run picks up by itself, or press Back up now.").arg(String(page.awayPlace.name))
                            : page.bkLastAge < 0 ? qsTr("The place is in reach: press Back up now for the first one.")
                            : qsTr("The last one was on %1. The place is in reach now: press Back up now.").arg(page.lastDayText()))
                       : page.bkScheduled && page.bkNext !== "" && page.bkNext !== "n/a" ? qsTr("next run %1").arg(page.bkNext)
                       : page.bkScheduled ? "" : qsTr("Nothing runs it for you: start it here, or switch on the daily run below")
                }
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    visible: page.hasPlace && page.bkLastAge >= 0 && !page.bkStatusFailed
                    px: Theme.typePx(40)
                    value: page.bkAgeValue()
                    unit: page.bkAgeUnit()
                    caption: page.lastFailed ? qsTr("did not finish") : qsTr("Last backup")
                    hot: page.lastFailed
                }
            }
            // a run that is going: how far it is, from the job itself
            RowLayout {
                visible: page.bkJob.busy
                Layout.fillWidth: true
                spacing: Theme.s4
                SetHero.Meter { Layout.fillWidth: true; Layout.alignment: Qt.AlignVCenter; tone: "ok"; value: page.bkJob.pct >= 0 ? page.bkJob.pct / 100 : -1 }
                SetHero.Tag { Layout.alignment: Qt.AlignVCenter; visible: page.bkJob.pct >= 0; on: true; text: page.bkJob.pct + "%" }
            }
            // the nights
            Item {
                id: strip
                visible: page.hasPlace && !page.bkStatusFailed
                Layout.fillWidth: true
                implicitHeight: strip.tall + Theme.s3 + Theme.tMicro + Theme.s2
                readonly property int tall: stage.wide ? 76 : 60
                readonly property real cell: strip.width / page.nightSpan
                Accessible.role: Accessible.StaticText
                Accessible.name: page.bkRuns.length === 0 ? qsTr("No run on record")
                               : qsTr("%1 of the last %2 days have a backup").arg(page.nightsRan).arg(page.nightsKnown)
                SetHero.Rule { y: strip.tall; width: parent.width; strength: 0.4 }
                Repeater {
                    model: page.nights
                    delegate: Item {
                        id: night
                        required property var modelData
                        required property int index
                        readonly property bool ran: night.modelData.ran > 0
                        // a night after the newest run, on a backup that runs daily: it should have had one
                        readonly property bool owed: !night.ran && page.bkScheduled && page.bkLastAge >= 0
                                                     && night.modelData.at > page.bkLastMs && !night.modelData.today
                        x: night.index * strip.cell
                        width: strip.cell
                        height: strip.implicitHeight
                        Accessible.ignored: true
                        SetHero.Bar {
                            visible: night.ran
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(strip.cell * 0.34)))
                            height: night.modelData.bad ? Theme.s4
                                  : Math.round(Theme.s4 + (strip.tall - Theme.s4 - Theme.s2) * (page.nightsTop > 0 ? Math.sqrt(night.modelData.bytes / page.nightsTop) : 0))
                            y: strip.tall - height
                            tone: night.modelData.bad ? "bad" : "ok"
                        }
                        // no run that day: only its place on the line, warm where one was owed
                        Rectangle {
                            visible: !night.ran
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: strip.tall - height
                            width: Theme.s2; height: Theme.s2
                            radius: width / 2
                            color: "transparent"
                            border.width: 1
                            border.color: Theme.soften(night.owed ? Theme.swaWarnMi : Theme.swaW, night.owed ? 0.9 : 0.28)
                        }
                        SetHero.Tag {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: strip.tall + Theme.s3
                            text: String(night.modelData.dom)
                            on: night.modelData.today
                            ink: night.owed ? Theme.swaWarnMi : night.modelData.today ? Theme.swText : Theme.swHint
                        }
                    }
                }
            }
            // the encrypted backup's days, when it is the only one there is
            Days {
                visible: page.byVault && !page.stageReading
                Layout.fillWidth: true
                list: page.vaultDays
                Accessible.name: qsTr("%1 of the last %2 days have a backup").arg(page.vaultRan).arg(page.vaultSpan)
            }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill {
                        visible: page.hasPlace && page.bkLastRun !== null && page.bkLastRun !== undefined && !page.bkStatusFailed
                        label: qsTr("Last run")
                        value: !page.bkLastRun ? "" : page.lastFailed ? qsTr("did not finish")
                             : qsTr("%1 %2 checked").arg(page.bkBytes(page.bkLastRun.bytes)[0]).arg(page.bkBytes(page.bkLastRun.bytes)[1])
                        tone: page.lastFailed ? "bad" : "ok"
                    }
                    SetHero.Pill {
                        visible: page.hasPlace && page.bkRuns.length > 0 && !page.bkStatusFailed
                        label: qsTr("Days with a backup")
                        value: qsTr("%1 of the last %2").arg(page.nightsRan).arg(page.nightsKnown)
                        tone: page.nightsMissed ? "warn" : ""
                    }
                    SetHero.Pill {
                        visible: page.bkPresent && page.bkStatusSeen && !page.bkStatusFailed
                        label: qsTr("Places")
                        value: page.bkTargets.length === 0 ? qsTr("none chosen") : page._driveReady === page.bkTargets.length ? qsTr("all in reach") : qsTr("%1 in reach now").arg(page._driveReady)
                        tone: page.bkTargets.length === 0 || page._driveReady === 0 ? "warn" : "ok"
                        go: function () { page.reveal(placesCard); }
                    }
                    SetHero.Pill {
                        visible: page.hasPlace && !page.bkStatusFailed
                        label: qsTr("Daily")
                        value: page.bkScheduled ? (page.bkNext !== "" && page.bkNext !== "n/a" ? qsTr("next run %1").arg(page.bkNext) : qsTr("On")) : qsTr("Off")
                        hollow: !page.bkScheduled
                        go: function () { page.reveal(runCard); }
                    }
                    SetHero.Pill {
                        visible: page.bkKept > 0
                        label: qsTr("Versions")
                        value: String(page.bkKept)
                        go: function () { page.reveal(restoreCard); }
                    }
                    SetHero.Pill {
                        label: qsTr("Restore points")
                        value: page.readable || page.diskRead ? String(page._snapCount) : !page.snapsAsked ? qsTr("reading…") : qsTr("not readable")
                        tone: page.readable || page.diskRead || !page.snapsAsked ? "" : "warn"
                        go: function () { page.reveal(pointsCard); }
                    }
                    SetHero.Pill {
                        visible: page.rbHave && page.rbProbed
                        label: qsTr("Encrypted backup")
                        value: page.vaultUnknown ? qsTr("not known") : !page.rbConfigured ? qsTr("Not set up") : page.rbLast ? page.rbAge(page.rbLast.when) : qsTr("none yet")
                        hollow: !page.rbConfigured
                        tone: page.vaultUnknown ? "warn" : ""
                        go: function () { page.reveal(vaultCard); }
                    }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    // the places themselves, each in its own colour: one in reach is lit, one that is away is faint
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        visible: stage.wide && page.hasPlace && !page.bkStatusFailed
                        spacing: Theme.s3
                        Repeater {
                            model: page.bkTargets.slice(0, 3)
                            delegate: SetHero.Mark {
                                id: place
                                required property var modelData
                                size: 36
                                icon: page.placeIcon(place.modelData)
                                name: String(place.modelData.name || "")
                                glow: place.modelData.reachable ? 0.34 : 0
                                opacity: place.modelData.reachable ? 1 : 0.32
                                Accessible.role: Accessible.StaticText
                                Accessible.name: String(place.modelData.name || "") + ": " + (place.modelData.reachable ? qsTr("Ready") : qsTr("Not here"))
                            }
                        }
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                SetButton { visible: page.bkStatusFailed; text: qsTr("Try again"); icon: "refresh"; busy: bkStatusProc.running; onClicked: { page.bkReload(); page.bkReloadList(); } }
                SetButton { visible: page.bkTargets.length > 0; doneText: page.bkDone; primary: page.bkLastAge < 0 || page.lastFailed || page.nightsMissed; text: qsTr("Back up now"); icon: "refresh"; busy: page.bkJob.busy; busyText: qsTr("Backing up…"); onClicked: page.bkRun(0) }
                SetButton { text: qsTr("Recovery"); icon: "history"; onClicked: Bus.openSettings("recovery") }
                SetButton { text: qsTr("Storage"); icon: "disk"; onClicked: Bus.openSettings("storage") }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): its own lines, as they were
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Backup")
        status: page.bkPresent && page.bkStatusFailed ? qsTr("Not known") : page.bkPresent && !page.bkStatusSeen ? qsTr("Reading…") : page.bkProbed && page.bkPresent
                ? (page.bkScheduled ? qsTr("Daily on") : (page.bkTargets.length === 0 ? qsTr("Not set up") : qsTr("Manual")))
                : (page.bkProbed ? qsTr("Local only") : qsTr("Reading…"))
        level: !page.bkProbed ? -1 : (page.bkPresent && page.bkTargets.length > 0 && !(page._driveReady === 0) ? 0 : 1)
        spark: page.bkRuns.length >= 2 ? page.bkRuns.slice(-12).map(function (r) { return Number(r.bytes) || 0; }) : []
        live: page.bkNext !== "" && page.bkNext !== "n/a" ? qsTr("next run %1").arg(page.bkNext) : ""
        readouts: [
            { label: qsTr("Last"), value: page.bkAgeValue(), unit: page.bkAgeUnit(),
              level: page.bkLastRun && page.bkLastRun.ok === false ? 2 : 0 },
            { label: qsTr("Size"), value: page.bkLastRun ? page.bkBytes(page.bkLastRun.bytes)[0] : "—",
              unit: page.bkLastRun ? page.bkBytes(page.bkLastRun.bytes)[1] : "" },
            { label: qsTr("Kept"), value: page.bkKept > 0 ? String(page.bkKept) : "—" },
            { label: qsTr("Restore points"), value: page.readable || page.diskRead ? String(page._snapCount) : "—" }
        ]
    }

    // ══ audit B1 · RUNNING ON ITS OWN — a job is going, or one did not get to its end ══
    SetCard {
        id: jobsCard
        readonly property var shown: UpdateWatch.allJobs.filter(function (j) { return j.busy || j.kind !== "update" && (j.phase === "lost" || j.phase === "refused"); })
        visible: jobsCard.shown.length > 0
        heading: UpdateWatch.activeJobs.length > 0 ? qsTr("Running in the background") : qsTr("Did not finish")
        tone: page.tone
        note: page.sysBusy ? qsTr("This does not need Settings. Close it or open another page: the work goes on, and this page shows it again when you come back. System files are being changed: do not turn the computer off or log out until it is done.")
              : UpdateWatch.activeJobs.length > 0 ? qsTr("This does not need Settings. Close it or open another page: the work goes on, and this page shows it again when you come back. Leave the backup drive plugged in until it is done.")
              : ""

        Repeater {
            model: jobsCard.shown
            delegate: SetRow {
                id: jobRow
                required property var modelData
                readonly property string kind: jobRow.modelData.kind
                icon: jobRow.modelData.busy ? "clock" : "warn"
                title: String(jobRow.modelData.meta.title || qsTr("Working"))
                sub: jobRow.modelData.busy
                     ? [qsTr("Goes on if you close Settings"),
                        jobRow.kind === "rollback" || jobRow.kind === "update" ? qsTr("do not turn off or log out")
                        : jobRow.kind === "backup" || jobRow.kind === "restore" ? qsTr("leave the drive plugged in") : "",
                        jobRow.modelData.startedAt > 0 ? qsTr("started at %1").arg(Qt.formatDateTime(new Date(jobRow.modelData.startedAt * 1000), Prefs.timeFmt)) : "",
                        jobRow.modelData.pct >= 0 ? jobRow.modelData.pct + "%" : ""].filter(function (x) { return x !== ""; }).join(" · ")
                     : jobRow.modelData.phase === "refused" ? jobRow.modelData.problem
                     : jobRow.kind === "restore" ? qsTr("It was stopped part way · what it replaced can still be put back below")
                     : jobRow.kind === "rollback" ? qsTr("It was stopped part way · check first below to see where things stand")
                     : qsTr("It was stopped part way · nothing already saved was lost · start it again")
                chip: jobRow.modelData.busy ? qsTr("Running") : qsTr("Not finished")
                chipTone: "warn"

                Row {
                    SetButton {
                        visible: !jobRow.modelData.busy
                        text: qsTr("Dismiss")
                        ghost: true
                        tone: page.tone
                        onClicked: jobRow.modelData.forget()
                    }
                }
            }
        }
    }

    SetCard {
        id: pointsCard
        heading: qsTr("Restore points")
        tone: page.tone
        note: qsTr("Snapshots of the system on this disk: one every hour, and a pair around every package change. They do not include your home folder and cannot survive a drive failure — use off-disk drive backups below for your files.")

        // ── the snapper fallback, only when /.snapshots cannot be read ──
        // ONE row says why the list is missing (it used to say "Snapshots could not be listed" twice)
        SetRow {
            visible: !page.diskRead && !page.readable
            icon: !page.snapsAsked ? "history" : page.refused ? "lock" : "warn"
            title: !page.snapsAsked ? qsTr("Reading the restore points…") : page.refused ? qsTr("Restore points need an administrator")
                                : qsTr("Restore points could not be listed")
            sub: !page.snapsAsked ? "" : page.refused
                 ? qsTr("They are on this disk, but only an administrator can list them")
                 : qsTr("The snapshot tool may be missing, or this disk does not support snapshots")
            Loader {
                active: page.snapsAsked && !page.refused; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: diskProc.running || listProc.running; onClicked: page.diskReload() }
            }
        }

        SetRow {
            visible: !page.diskRead && page.refused
            icon: "key"
            title: qsTr("Show restore points")
            sub: qsTr("Asks for your password once and lists them")

            SetButton {
                text: qsTr("Show")
                tone: page.tone
                busy: elevListProc.running
                doneText: page.readable ? qsTr("Done") : qsTr("Not read")
                onClicked: elevListProc.running = true
            }
        }

        Repeater {
            model: page.diskRead ? [] : page.snaps
            delegate: SetRow {
                required property var modelData
                icon: "clock"
                title: modelData.line
            }
        }

        // ── the readable list ───────────────────────────────────────────
        SetRow {
            visible: page.diskRead
            icon: "history"
            title: page.shownSnaps.length === 0 ? qsTr("No snapshots yet")
                   : page.plural(page.shownSnaps.length, qsTr("1 restore point on this disk"),
                                 qsTr("%1 restore points on this disk"))
            sub: page.shownSnaps.length > 0
                 ? qsTr("The newest: %1").arg(page.snapWhen(page.shownSnaps[0].date))
                   + (page.grubBtrfs ? qsTr(" · also in the start-up menu") : "")
                 : ""
        }

        Repeater {
            model: page.diskRead ? (page.snapAll ? page.shownSnaps : page.shownSnaps.slice(0, 6)) : []
            delegate: SetRow {
                required property var modelData
                icon: modelData.type === "post" ? "box"
                     : (modelData.cleanup === "timeline" ? "clock" : "disk")
                title: page.snapTitle(modelData)
                sub: page.snapKind(modelData) + " · #" + modelData.num
                     + (modelData.type === "post" ? qsTr(" (pair #%1)").arg(modelData.pre) : "")
                     + (modelData.important ? qsTr(" · kept longer") : "")
                valueText: page.snapWhen(modelData.date)
            }
        }

        SetRow {
            visible: page.diskRead && page.shownSnaps.length > 6
            icon: "list"
            title: page.snapAll ? qsTr("Showing all %1").arg(page.shownSnaps.length)
                                : page.plural(page.shownSnaps.length - 6, qsTr("1 more"), qsTr("%1 more"))

            SetButton {
                text: page.snapAll ? qsTr("Show fewer") : qsTr("Show all")
                tone: page.tone
                onClicked: page.snapAll = !page.snapAll
            }
        }

        SetRow {
            icon: "save"
            title: qsTr("Take a snapshot now")
            sub: page.lastNote !== "" ? page.lastNote : qsTr("Asks for your password · no terminal opens")

            SetButton {
                text: qsTr("Snapshot")
                tone: page.tone
                busy: takeProc.running
                doneText: page.lastOk ? qsTr("Done") : qsTr("Not taken")
                onClicked: takeProc.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Update rollback & snapshot restore")
        tone: page.tone
        visible: page.diskRead && page.shownSnaps.length > 0
        note: qsTr("Undoes a package update or rolls system files back to an earlier restore point — your home folder is never touched. Browsing changes nothing; undo and roll back show what would change first, take a fresh restore point, and ask for your password.")

        SetRow {
            icon: "history"
            title: qsTr("Snapshot")
            sub: page.chosenSnap
                 ? (page.chosenSnap.bootable && page.grubBtrfs
                    ? qsTr("#%1 · can also be started from the start-up menu").arg(page.chosenSnap.num)
                    : "#" + page.chosenSnap.num)
                 : ""

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.chosen
                options: page.choiceOptions
                onChosen: function (v) {
                    page.chosen = Number(v);
                    page.rbPlan = null;
                    page.rbHead = "";
                    page.rbDetail = "";
                    page.rbDone = false;
                }
            }
        }

        // Each action below is shown with its reason when it cannot run, and its button only when it can.
        SetRow {
            icon: "folder"
            title: qsTr("Browse system files in this snapshot")
            sub: page.browseNote !== "" ? page.browseNote
                 : (!!page.chosenSnap && page.chosenSnap.browsable
                    ? qsTr("Opens system files read only in Files · copy back what you need (personal files live in off-disk backups below)")
                    : qsTr("This snapshot's files are not readable from this account"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !!page.chosenSnap && page.chosenSnap.browsable
                    text: qsTr("Browse files")
                    tone: page.tone
                    busy: browseProc.running
                    onClicked: {
                        page.browseNote = "";
                        browseProc.command = ["python3", page.io, "browse", page.chosenSnap.path];
                        browseProc.running = true;
                    }
                }
            }
        }

        SetRow {
            visible: !!page.chosenSnap && page.chosenSnap.type === "post"
            icon: "undo"
            title: qsTr("Undo just this package change")
            sub: page.undoReady ? qsTr("Puts back what this change altered · later work is kept")
                                : page.undoWhy

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.undoReady && !page.sysBusy
                    text: qsTr("Check first")
                    tone: page.tone
                    busy: rbPreviewProc.running && page.rbMode === "pair"
                    busyText: qsTr("Waiting for password…")
                    onClicked: page.rbPreview("pair")
                }
            }
        }

        SetRow {
            icon: "history"
            title: qsTr("Roll back the system to this snapshot")
            sub: !page.undoReady ? page.undoWhy
                 : (page.chosenSnap && page.chosenSnap.num >= page.latest
                    ? qsTr("This is the newest snapshot · nothing to roll back to")
                    : qsTr("System files changed since #%1 go back · your home folder is not touched · finishes on restart")
                          .arg(page.chosenSnap ? page.chosenSnap.num : 0))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.undoReady && !page.sysBusy && page.pairFor("rollback") !== ""
                    text: qsTr("Check first")
                    tone: page.tone
                    busy: rbPreviewProc.running && page.rbMode === "rollback"
                    busyText: qsTr("Waiting for password…")
                    onClicked: page.rbPreview("rollback")
                }
            }
        }

        SetRow {
            visible: page.rbHead !== ""
            icon: page.rbDone ? "check" : (page.rbPlan ? "list" : "warn")
            title: page.rbHead
            sub: page.rbDetail
        }

        Repeater {
            model: page.rbPlan ? page.rbPlan.packages.slice(0, 10) : []
            delegate: SetRow {
                required property var modelData
                icon: "box"
                title: modelData.name
                sub: modelData.verb + " · " + modelData.versions
            }
        }

        SetRow {
            visible: !!page.rbPlan && page.rbPlan.package_count > 10
            icon: "list"
            title: page.plural(page.rbPlan ? page.rbPlan.package_count - 10 : 0,
                               qsTr("1 more package"), qsTr("%1 more packages"))
        }

        SetRow {
            visible: !!page.rbPlan
            icon: page.rbMode === "pair" ? "undo" : "history"
            title: page.rbMode === "pair" ? qsTr("Undo this change") : qsTr("Roll back now")
            sub: page.rbMode === "pair"
                 ? qsTr("A restore point is taken first, so this can be undone too")
                 : qsTr("A restore point is taken first. Changes made after #%1 are kept. Restart when it finishes; open programs keep the newer files until then.")
                       .arg(page.latest)

            SetButton {
                text: page.rbMode === "pair" ? qsTr("Undo") : qsTr("Roll back")
                tone: page.tone
                danger: true
                confirmText: page.rbMode === "pair"
                             ? qsTr("Undo now · #%1 to #%2").arg(page.rbPlan ? page.rbPlan.pre : 0)
                                                          .arg(page.rbPlan ? page.rbPlan.post : 0)
                             : qsTr("Roll back to #%1 · restart after").arg(page.rbPlan ? page.rbPlan.pre : 0)
                enabled: !UpdateWatch.updateJob.busy
                busy: page.undoJob.busy
                busyText: qsTr("Working · do not turn off…")
                onClicked: page.rbApply()
            }
        }

        SetRow {
            visible: page.rbDone && page.rbMode === "rollback"
            icon: "restart"
            title: qsTr("Restart to finish")
            sub: page.rebootNote !== "" ? page.rebootNote
                 : qsTr("Open apps are asked to close first, so they can save · the system restarts with the older files")

            SetButton {
                text: qsTr("Restart now…")
                tone: page.tone
                // the Nyxus session-end flow: its confirm card asks, then apps close so they can save
                onClicked: { page.rebootNote = ""; Bus.requestSessionEnd("restart"); }
            }
        }

        SetRow {
            visible: page.grubBtrfs
            icon: "power"
            title: qsTr("Just want to look?")
            sub: qsTr("Restart and pick the snapshots entry in the start-up menu to try an older system")
        }
    }

    // ══ bak-user 12-05 · ENCRYPTED BACKUP (restic) ══════════════════════
    //
    // `nyxus-restic-backup` keeps an encrypted, versioned copy of the home
    // folder on a backup drive — local, or on another machine over ssh. Every
    // control below runs one verb of that tool as argv (never `sh -c`: the
    // backup place and the restore folder are text a person typed) and every
    // reading is that verb's own `--json`. The password goes to the tool on
    // stdin, once, and from there only into the desktop keyring; this page
    // never stores it and clears both fields as soon as it is sent.

    property bool rbProbed: false
    // M-19: the encrypted-backup tool is optional and not part of every build. Everything under
    // "Encrypted backup" stays hidden until the first status probe proves the command exists
    // (exit 127 = not installed), so a stranger never sees a feature that cannot work.
    property bool rbHave: false
    property var rbStatus: null
    readonly property bool rbConfigured: !!(page.rbStatus && page.rbStatus.configured)
    readonly property bool rbKeyOk: !!(page.rbStatus && page.rbStatus.keyring === "ok")
    readonly property var rbLast: page.rbStatus ? page.rbStatus.last_success : null
    readonly property var rbReach: page.rbStatus ? page.rbStatus.reach : null
    property string rbNote: ""          // the last action's answer
    property string rbNoteAt: ""        // "setup" | "run" | "check" | "verify" | "restore" | "what"
    property bool rbNoteOk: true
    property var rbExcludes: []
    property string rbExclState: ""     // "" not read yet · ok · bad
    property bool rbShowExcludes: false
    property var rbSnaps: []
    property string rbSnap: ""
    property string rbPath: ""          // folder being browsed inside the chosen backup
    property var rbEntries: []
    property string rbBrowseNote: ""
    property string rbSnapsState: ""    // "" not read yet · ok · bad
    property bool rbLsBad: false        // the folder on show could not be read: it is not "empty", and nothing is restored from it
    property string rbRestoreTo: Quickshell.env("HOME") || ""
    // setup form
    property string rbRepo: ""
    property string rbMount: ""
    property string rbPw1: ""
    property string rbPw2: ""
    property string rbPwSend: ""        // held only between start and stdin write
    property string rbNoteFile: ""

    function rbReload() {
        if (!rbStatusProc.running)
            rbStatusProc.running = true;
        if (!rbExclProc.running)
            rbExclProc.running = true;
    }
    function rbJson(text) {
        var lines = String(text || "").trim().split("\n");
        try {
            return JSON.parse(lines[lines.length - 1]);
        } catch (e) {
            return null;
        }
    }
    function rbSay(where, v, fallback) {
        page.rbNoteAt = where;
        page.rbNoteOk = !!(v && v.ok);
        page.rbNote = v && v.message ? String(v.message) : fallback;
    }
    // what the tool says is wrong; its sentence about a full disk (HOME_FULL there) in the person's language
    function rbProblem(st) {
        return String((st && st.problem) || "").replace("This computer's disk is full (not the backup drive). Make some room on it.",
            () => qsTr("This computer's disk is full (not the backup drive). Make some room on it."));
    }
    function rbWhen(s) {
        // "2026-12-05T21:41:50" -> "Dec 5, 9:41 PM"; empty when unknown
        var t = Date.parse(String(s || ""));
        if (isNaN(t))
            return "";
        return Qt.formatDateTime(new Date(t), ("MMM d, " + Prefs.timeFmt));
    }
    function rbAge(s) {
        var t = Date.parse(String(s || ""));
        if (isNaN(t))
            return "";
        var m = Math.max(0, Math.round((page.nowMs - t) / 60000));
        if (m < 90) return qsTr("%1 min ago").arg(m);
        if (m < 2880) return qsTr("%1 h ago").arg(Math.round(m / 60));
        return qsTr("%1 days ago").arg(Math.round(m / 1440));
    }
    function rbBytesText(b) {
        var n = Number(b);
        if (n >= 0 && n < 1048576)   // small files: KB, never "0 MB"
            return n < 1024 ? qsTr("%1 bytes").arg(Math.round(n)) : qsTr("%1 KB").arg(Math.round(n / 1024));
        var p = page.bkBytes(b);
        return p[1] === "" ? p[0] : p[0] + " " + p[1];
    }
    // the backup place in words: "folder /mnt/x/y on msi" rather than restic's URL
    function rbPlace(repo) {
        var r = String(repo || "");
        var m = /^sftp:([^:]+):(.*)$/.exec(r);
        if (m)
            return qsTr("%1 on %2").arg(m[2]).arg(m[1]);
        return r.replace(/^local:/, "");
    }
    readonly property string rbPwProblem: {
        if (page.rbPw1 === "" && page.rbPw2 === "")
            return "";
        if (page.rbPw1.length < 8)
            return qsTr("At least 8 characters");
        if (page.rbPw1 !== page.rbPw1.trim())   // the tool refuses it: restic would trim it and never open the backup
            return qsTr("It cannot start or end with a space");
        if (page.rbPw2 !== page.rbPw1)
            return qsTr("The two passwords do not match yet");
        return "";
    }
    function rbStartSetup() {
        if (rbSetupProc.running || page.rbPwProblem !== "" || page.rbPw1 === "")
            return;
        var repo = page.rbConfigured && page.rbRepo === "" ? String(page.rbStatus.repo) : page.rbRepo.trim();
        if (repo === "") {
            rbSay("setup", null, qsTr("Type where the backup should live first."));
            return;
        }
        var cmd = ["env", page.execPath, "nyxus-restic-backup", "setup", "--repo", repo, "--json"];
        var m = /^sftp:([^:]+):/.exec(repo);
        var mount = page.rbMount.trim() || ((page.rbStatus && page.rbStatus.reach_target && page.rbStatus.reach_target.mount) || "");
        if (m)
            cmd.push("--reach-ssh", m[1]);
        if (mount !== "")
            cmd.push("--reach-mount", String(mount));
        page.rbPwSend = page.rbPw1;
        page.rbPw1 = "";
        page.rbPw2 = "";
        rbPw1Field.text = "";
        rbPw2Field.text = "";
        page.rbNoteAt = "setup";
        page.rbNoteOk = true;
        page.rbNote = qsTr("Setting up · creating the encrypted backup…");
        rbSetupProc.command = cmd;
        rbSetupProc.running = true;
    }
    function rbRun() {
        if (page.rbJob.start(["env", page.execPath, "nyxus-restic-backup", "run", "--quiet", "--json"],
                             { from: "backup", title: qsTr("Encrypted backup") }))
            page.rbRan();
    }
    function rbRan() {
        const job = page.rbJob;
        if (job.busy) {
            page.rbNoteAt = "run";
            page.rbNoteOk = true;
            page.rbNote = qsTr("Backing up · at low priority · you can keep working or close Settings");
        } else if (job.seen && job.phase !== "") {
            page.rbSay("run", job.result, job.problem !== "" ? job.problem : qsTr("The backup stopped without saying why."));
        }
    }
    function rbOpen(path) {
        if (rbLsProc.running || page.rbSnap === "")
            return;
        page.rbPath = path;
        page.rbBrowseNote = qsTr("Reading the backup…");
        rbLsProc.command = ["env", page.execPath, "nyxus-restic-backup", "ls", page.rbSnap, path, "--json"];
        rbLsProc.running = true;
    }
    function rbUp() {
        var home = Quickshell.env("HOME") || "/";
        if (page.rbPath === home || page.rbPath === "/")
            return;
        var i = page.rbPath.lastIndexOf("/");
        page.rbOpen(i <= 0 ? "/" : page.rbPath.substring(0, i));
    }
    function rbRestore(path) {
        if (page.rbSnap === "")
            return;
        if (page.rbRestoreJob.start(["env", page.execPath, "nyxus-restic-backup", "restore", page.rbSnap, path,
                                     "--to", page.rbRestoreTo, "--json"],
                                    { from: "backup", title: qsTr("Restoring %1").arg(String(path).replace(Quickshell.env("HOME") || "\u0000", "~")) }))
            page.rbRestored();
    }
    function rbRestored() {
        const job = page.rbRestoreJob, v = job.result;
        if (job.busy) {
            page.rbNoteAt = "restore";
            page.rbNoteOk = true;
            page.rbNote = String(job.meta.title || "") + "…";
        } else if (job.seen && job.phase !== "") {
            page.rbSay("restore", v, job.problem !== "" ? job.problem : qsTr("The restore stopped without saying why."));
            if (v && v.ok && v.to)   // the tool's sentence carries the full path; say it short
                page.rbNote = qsTr("Restored into %1 · nothing was overwritten")
                                  .arg(String(v.to).replace(Quickshell.env("HOME") || "\u0000", "~"));
        }
    }
    function rbSet(key, on) {
        if (rbSetProc.running)
            return;
        rbSetProc.command = ["env", page.execPath, "nyxus-restic-backup", "set", key, on ? "on" : "off", "--json"];
        rbSetProc.running = true;
    }

    Process {
        id: rbStatusProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "status", "--probe", "--json"]
        onExited: function (code, status) { page.rbHave = (code !== 127 && code !== 126); }
        stdout: StdioCollector {
            onStreamFinished: {
                page.rbProbed = true;
                var v = page.rbJson(this.text);
                page.rbStatus = v;
                if (v && v.configured && page.rbSnaps.length === 0 && v.keyring === "ok" && !rbSnapsProc.running)
                    rbSnapsProc.running = true;
            }
        }
    }
    Process {
        id: rbExclProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "excludes", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                page.rbExcludes = v && Array.isArray(v.excludes) ? v.excludes : [];
                page.rbExclState = v && Array.isArray(v.excludes) ? "ok" : "bad";
            }
        }
    }
    Process {
        id: rbSetupProc
        running: false
        stdinEnabled: true
        onStarted: {
            rbSetupProc.write(page.rbPwSend + "\n");
            page.rbPwSend = "";
        }
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                page.rbPwSend = "";
                page.rbSay("setup", v, qsTr("Setting up the backup did not finish."));
                if (v && v.ok) {
                    page.rbNoteFile = String(v.note_file || "");
                    page.rbRepo = "";
                    page.rbMount = "";
                }
                page.rbSnaps = [];
                page.rbReload();
            }
        }
    }
    Process {
        id: rbCheckProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "check", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.rbSay("check", page.rbJson(this.text), qsTr("The health check stopped without saying why."));
                page.rbReload();
            }
        }
    }
    Process {
        id: rbVerifyProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "verify", "--sample", "40", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.rbSay("verify", page.rbJson(this.text), qsTr("The restore test stopped without saying why."));
                page.rbReload();
            }
        }
    }
    Process {
        id: rbSnapsProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "snapshots", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                page.rbSnapsState = v && v.ok ? "ok" : "bad";
                if (!v || !v.ok) {
                    page.rbSnaps = [];
                    page.rbBrowseNote = v && v.message ? String(v.message) : qsTr("The list of backups could not be read.");
                    return;
                }
                var opts = [];
                for (var i = 0; i < v.snapshots.length && i < 12; ++i) {
                    var s = v.snapshots[i];
                    opts.push({ value: String(s.id), label: page.rbWhen(s.time) || String(s.id) });
                }
                page.rbSnaps = opts;
                if (opts.length > 0 && (page.rbSnap === "" || !opts.some(function (o) { return o.value === page.rbSnap; }))) {
                    page.rbSnap = opts[0].value;
                    page.rbOpen(Quickshell.env("HOME") || "/");
                }
            }
        }
    }
    Process {
        id: rbLsProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                page.rbLsBad = !v || !v.ok;
                if (!v || !v.ok) {
                    page.rbEntries = [];
                    page.rbBrowseNote = v && v.message ? String(v.message) : qsTr("That folder could not be read.");
                    return;
                }
                page.rbEntries = v.entries || [];
                page.rbBrowseNote = page.rbEntries.length === 0 ? qsTr("This folder is empty in that backup.") : "";
            }
        }
    }
    Process {
        id: rbSetProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const v = page.rbJson(this.text);
                page.track(v && v.ok !== false ? 0 : 1, qsTr("What the encrypted backup includes could not be changed."));
                page.rbReload();
            }
        }
    }
    Process {
        id: rbSchedProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                if (!v || !v.ok)
                    page.rbSay("run", v, qsTr("The schedule could not be changed."));
                page.rbReload();
            }
        }
    }

    // ══ TRK-1353 / TRK-1601 · the OFF-DISK half ═══════════════════════════
    //
    // Snapper (above) keeps snapshots ON this disk; they die with the drive.
    // `nyxus-backup` writes to a place that is NOT this disk and reads it back
    // on any machine. Everything below is that CLI and nothing else — every
    // control here runs a verb and every reading is parsed out of that verb's
    // own `--json`. Nothing on this page records a preference that nothing
    // reads (the `Prefs.launcherStyle` defect); the schedule switch is
    // `schedule on|off` against the real user timer and its readback is
    // `systemctl --user is-enabled`, quoted through `status --json`.
    //
    // Arguments are passed as argv, never through `sh -c`: a destination path
    // is text a person typed, and a shell would be an injection.

    property bool bkPresent: false
    property bool bkProbed: false
    property var bkTargets: []
    property bool bkScheduled: false
    property bool bkActive: false
    property var bkDrives: []
    property bool bkDrivesFailed: false
    property string bkNext: ""
    // read-only, from `nyxus-backup status --json` (its own state file): the newest run and the history
    property var bkLastRun: null
    property var bkRuns: []
    property var bkDays: null          // the tool's per-day tally of the last fourteen days; null: this tool gives none
    property bool bkStatusFailed: false   // the tool gave no answer the last time it was asked
    property bool bkStatusSeen: false     // it has been asked once and that has ended, well or not
    // what an older answer said is not known any more: no drive "Ready", no switch in a position, nothing to run
    function bkDropStatus() {
        page.bkStatusSeen = true;
        page.bkTargets = [];
        page.bkScheduled = false;
        page.bkActive = false;
        page.bkNext = "";
        page.bkLastRun = null;
        page.bkRuns = [];
        page.bkDays = null;
        page.bkUndo = null;
        page.bkForgetPreview();
    }
    readonly property string bkDone: page.bkJob.ok && page.bkJob.result && page.bkJob.result.ok !== false ? qsTr("Done") : qsTr("Not finished")
    // the run's own clock is local time without a zone
    readonly property real bkLastMs: page.bkLastRun && page.bkLastRun.when ? Date.parse(String(page.bkLastRun.when)) : NaN
    readonly property var bkLastAge: {
        // minutes since the last run
        return isNaN(page.bkLastMs) ? -1 : Math.max(0, Math.round((page.nowMs - page.bkLastMs) / 60000));
    }
    function bkAgeValue() {
        var m = page.bkLastAge;
        if (m < 0) return "—";
        return m < 90 ? String(m) : (m < 2880 ? String(Math.round(m / 60)) : String(Math.round(m / 1440)));
    }
    function bkAgeUnit() {
        var m = page.bkLastAge;
        if (m < 0) return "";
        return m < 90 ? "min ago" : (m < 2880 ? "h ago" : "d ago");
    }
    function bkBytes(b) {
        var n = Number(b);
        if (!(n >= 0)) return ["—", ""];
        if (n >= 1099511627776) return [(n / 1099511627776).toFixed(1), "TB"];
        if (n >= 1073741824) return [(n / 1073741824).toFixed(n >= 107374182400 ? 0 : 1), "GB"];
        return [String(Math.round(n / 1048576)), "MB"];
    }
    // history points kept on the destination: the deepest set's snapshot count
    readonly property int bkKept: {
        var m = 0;
        for (var k in page.bkSets)
            m = Math.max(m, ((page.bkSets[k] && page.bkSets[k].snapshots) || []).length);
        return m;
    }
    property string bkNote: ""
    property var bkSets: ({})
    property var bkSetNames: []
    property string bkListNote: ""
    property bool bkListOk: false        // the last read of the list was a good one
    readonly property bool bkCanRestore: page.bkListOk && !page.bkStatusFailed && page.bkRestoreSet !== ""

    // the add-a-destination form
    property string bkNewName: ""
    property string bkNewWhere: ""
    property bool bkNewIsLabel: true

    // the restore flow: nothing is written until a dry run has been read, and what is then written is
    // exactly what was read about: the same drive, computer, version and place (bkPlan)
    property string bkRestoreSet: ""
    property string bkVersion: ""        // "" = the newest
    property bool bkInPlace: false       // false: into a new "Restored <date>" folder
    property var bkPlan: null            // the dry run's own report
    property var bkPreview: []
    readonly property bool bkPreviewed: page.bkPlan !== null
    property string bkPreviewLine: ""
    property string bkFolder: ""         // where the last restore put things
    property var bkUndo: null            // the last restore that can be taken back
    // another computer's backups on the same drive (audit A5)
    property string bkSource: ""
    property string bkMachine: ""        // "" = this computer's own
    property bool bkOwnMissing: false
    property var bkOthers: []
    // a drive with one copy, and a run that would take a lot off it (audit A6)
    property var bkGate: null

    function bkForgetPreview() { page.bkPlan = null; page.bkPreview = []; page.bkPreviewLine = ""; }
    function bkShort(p) { return String(p).replace(Quickshell.env("HOME") || "\u0000", "~"); }
    function bkWhen(stamp) {
        const m = /^(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)$/.exec(String(stamp));
        if (!m) return stamp === "mirror" ? qsTr("The one copy on this drive") : String(stamp);
        return Qt.formatDateTime(new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])), "ddd d MMM yyyy, " + Prefs.timeFmt);
    }
    function bkMachineName(m) { return m.host ? (m.user ? qsTr("%1 · %2").arg(m.host).arg(m.user) : String(m.host)) : String(m.name); }
    readonly property var bkVersions: {
        const set = page.bkSets[page.bkRestoreSet] || {};
        const out = (set.snapshots || []).map(function (n) { return { value: n, label: page.bkWhen(n) }; }).reverse();
        for (const n of (set.held || []).slice().reverse())
            out.push({ value: n, label: qsTr("Taken off the copy %1").arg(page.bkWhen(n)) });
        return out.slice(0, 40);
    }
    function bkPickMachine(name) {
        page.bkMachine = String(name);
        page.bkRestoreSet = "";
        page.bkVersion = "";
        page.bkForgetPreview();
        page.bkReloadList();
    }

    function bkReload() {
        if (bkStatusProc.running)
            bkStatusProc.again = true;   // what it is about to say may be from before the drive was pulled out
        else
            bkStatusProc.running = true;
    }
    // T-0243: what an older list said is not known any more. No version, no preview and no Restore stands on it.
    function bkDropList(why) {
        page.bkListNote = why;
        page.bkListOk = false;
        page.bkSets = ({});
        page.bkSetNames = [];
        page.bkMachine = "";
        page.bkOthers = [];
        page.bkOwnMissing = false;
        page.bkVersion = "";
        page.bkForgetPreview();
    }
    // a drive came or went: is the place the list was read from still in reach, or another one now?
    function bkCheckSource() {
        const near = page.bkTargets.filter(function (t) { return t.reachable; });
        const at = near.find(function (t) { return String(t.name) === page.bkSource; }) || near[0];
        if (page.bkTargets.length === 0)
            return;
        if (!at) {
            page.bkDropList(qsTr("The drive or network folder for this destination is not connected."));
            return;
        }
        if (String(at.name) !== page.bkSource)
            page.bkMachine = "";
        page.bkReloadList(String(at.name));
    }

    function bkReloadList(from) {
        if (bkListProc.running) {
            bkListProc.again = true;     // asked for another computer while the last answer is on its way
            bkListProc.next = from || "";
            return;
        }
        bkListProc.command = ["env", page.execPath, "nyxus-backup", "list", "--json"]   // TRK-3435
                             .concat(page.bkMachine !== "" ? ["--from", page.bkSource, "--machine", page.bkMachine] : from ? ["--from", from] : []);
        bkListProc.running = true;
    }

    // ── TRK-3435 · SHIPPED-FIRST RESOLUTION, the whole batch ─────────────
    // Every `nyxus-*` shell-out on this page (and its nine sibling pages)
    // used to exec by BARE NAME through qs's PATH, which starts with
    // `~/.local/bin` — the TRK-3367 trap: a stale preview copy, or a
    // different product wearing the same name (`nyxus-settings` IS the old
    // Panel there), silently wins over the shipped tool. The rule now:
    // the PATH is COMPOSED IN QML and applied through `env`, so an argv
    // command stays argv end to end —
    //
    //     ["env", page.execPath, "nyxus-backup", …]
    //
    // never `sh -c` (13z11: a destination path is text a person typed, and
    // this page's own header rules a shell out for it). Installed system:
    // `/usr/local/bin` (where every one of these tools ships) wins over any
    // shadow. Dev checkout that WANTS its own copy: set NYXUS_BIN_DIR — the
    // same override-wins/shipped-default shape TRK-3394 gave the app modules
    // with NYXUS_APP_DIR. Machine where the preferred dir lacks the tool
    // (this dev box has no /usr/local/bin nyxus-* at all): the entry
    // contributes nothing and resolution falls through to the ordinary
    // PATH, byte-for-byte the old behaviour. Probe/dispatcher SCRIPTS that
    // carry no person-typed text keep the same rule as an in-script
    // PATH=… line instead.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    Process {
        id: bkProbe
        running: false
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'command -v nyxus-backup >/dev/null 2>&1 && echo yes || echo no']
        stdout: StdioCollector {
            onStreamFinished: {
                page.bkProbed = true;
                page.bkPresent = String(this.text).trim() === "yes";
                if (page.bkPresent) {
                    page.bkReload();
                    page.bkReloadList();
                    bkDrivesProc.running = true;
                }
            }
        }
    }

    // TRK-4300 · "Choose the backup drive" — labelled filesystems that are
    // not on the disk this system runs from (settings-io.py drives-list).
    Process {
        id: bkDrivesProc
        running: false
        command: ["python3", page.io, "drives-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.bkDrives = (v && v.drives) ? v.drives : [];
                page.bkDrivesFailed = !v || (v.ok === false);
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.bkDrivesFailed = true;
        }
    }

    // ── status: targets, last run, schedule ──────────────────────────────
    Process {
        id: bkStatusProc
        running: false
        property bool again: false
        onRunningChanged: if (!running && again) { again = false; Qt.callLater(page.bkReload); }
        command: ["env", page.execPath, "nyxus-backup", "status", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text).trim();
                if (raw === "") {
                    page.bkNoteAt = "target";
                    page.bkNote = qsTr("Backup status could not be read.");
                    page.bkStatusFailed = true;
                    page.bkDropStatus();
                    return;
                }
                var v = null;
                try {
                    v = JSON.parse(raw);
                    if (!v || !Array.isArray(v.targets)) throw new Error("no list of places in the answer");
                } catch (e) {
                    page.bkNoteAt = "target";
                    page.bkNote = qsTr("Backup status could not be read.");
                    page.bkStatusFailed = true;
                    page.bkDropStatus();
                    return;
                }
                if (page.bkStatusFailed && page.bkNoteAt === "target") page.bkNote = "";      // it answers again
                page.bkStatusFailed = false;
                page.bkStatusSeen = true;
                page.bkTargets = v.targets || [];
                page.bkScheduled = !!(v.schedule && v.schedule.enabled);
                page.bkActive = !!(v.schedule && v.schedule.active);
                page.bkNext = String((v.schedule && v.schedule.next) || "");
                page.bkLastRun = v.last_run || null;
                page.bkRuns = v.runs || [];
                page.bkDays = Array.isArray(v.days) ? v.days : null;
                page.bkUndo = v.undo || null;
                if (page.bkMoved && !bkStatusProc.again) { page.bkMoved = false; page.bkCheckSource(); }
            }
        }
    }

    // ── list: what is already on the destination ─────────────────────────
    Process {
        id: bkListProc
        running: false
        property bool again: false
        property string next: ""
        onRunningChanged: if (!running && again) { again = false; page.bkReloadList(next); }
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text).trim()); } catch (e) { v = null; }
                if (!v || typeof v !== "object" || !v.error && (!v.sets || typeof v.sets !== "object")) {
                    page.bkDropList(qsTr("The destination's contents could not be read."));
                    return;
                }
                if (v.error) {
                    page.bkDropList(page.bkSay(v.error));
                    return;
                }
                page.bkListOk = true;
                page.bkListNote = "";
                page.bkSets = v.sets || ({});
                page.bkSource = String(v.source || "");
                page.bkOthers = v.others || [];
                page.bkOwnMissing = v.own_missing === true;
                var names = [];
                for (var k in page.bkSets)
                    names.push(k);
                page.bkSetNames = names;
                // what was picked or previewed on the list before this one, and is not on it: gone with it
                const kept = page.bkSets[page.bkRestoreSet] || {}, has = (kept.snapshots || []).concat(kept.held || []);
                if ((kept.snapshots || []).length === 0)
                    page.bkRestoreSet = "";
                if (page.bkVersion !== "" && has.indexOf(page.bkVersion) < 0)
                    page.bkVersion = "";
                const p = page.bkPlan;
                if (p && (page.bkRestoreSet === "" || p.source !== undefined && String(p.source) !== page.bkSource
                          || p.snapshot && has.indexOf(String(p.snapshot)) < 0))
                    page.bkForgetPreview();
                // Restore is the product act: pick the first set that
                // actually has a snapshot so Preview/Restore are live
                // without an extra tap.
                if (page.bkRestoreSet === "") {
                    for (var i = 0; i < names.length; ++i) {
                        var snaps = (page.bkSets[names[i]] || {}).snapshots || [];
                        if (snaps.length > 0) {
                            page.bkRestoreSet = names[i];
                            break;
                        }
                    }
                }
            }
        }
    }

    // ── target add / remove ──────────────────────────────────────────────
    Process {
        id: bkAddProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try {
                    v = JSON.parse(String(this.text).trim());
                } catch (e) {
                    page.bkNote = qsTr("The destination could not be added.");
                    return;
                }
                if (v.error) {
                    page.bkNote = page.bkSay(v.error);
                    return;
                }
                var t = v.target || {};
                page.bkNote = v.warning ? qsTr("Added %1 · but nothing can be written there yet").arg(String(v.added))
                    : t.reachable
                    ? qsTr("Added %1 · reachable now (%2, %3 mode).")
                          .arg(String(v.added)).arg(String(t.fstype)).arg(String(t.mode))
                    : qsTr("Added %1 · not reachable right now: %2")
                          .arg(String(v.added)).arg(String(t.why || ""));
                page.bkNewName = "";
                page.bkNewWhere = "";
                page.bkReload();
                page.bkReloadList();
            }
        }
    }

    function bkAddTarget() {
        if (bkAddProc.running)
            return;
        var name = String(page.bkNewName).trim();
        var where = String(page.bkNewWhere).trim();
        page.bkNoteAt = "target";
        if (name === "" || where === "") {
            page.bkNote = qsTr("Give the destination a name and a place.");
            return;
        }
        bkAddProc.command = ["env", page.execPath,   // TRK-3435 — argv, no shell
                             "nyxus-backup", "target", "add", name,
                             page.bkNewIsLabel ? "--label" : "--path", where,
                             "--json"];
        bkAddProc.running = true;
    }

    Process {
        id: bkRemoveProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try {
                    v = JSON.parse(String(this.text).trim());
                } catch (e) {
                    page.bkNote = qsTr("The destination could not be removed.");
                    return;
                }
                page.bkNote = v.error
                    ? page.bkSay(v.error)
                    : qsTr("Removed %1. The files already on it are untouched.").arg(String(v.removed));
                page.bkReload();
                page.bkReloadList();
            }
        }
    }

    function bkRemoveTarget(name) {
        if (bkRemoveProc.running)
            return;
        page.bkNoteAt = "target";
        bkRemoveProc.command = ["env", page.execPath,   // TRK-3435
                                "nyxus-backup", "target", "remove", String(name), "--json"];
        bkRemoveProc.running = true;
    }

    // ── run ──────────────────────────────────────────────────────────────
    // the dry run only looks, so it is this page's own; the copy itself is a job
    Process {
        id: bkDryProc
        running: false
        command: ["env", page.execPath, "nyxus-backup", "run", "--json", "--dry-run"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text).trim()); } catch (e) { v = null; }
                page.bkRunAnswer(v);
            }
        }
    }
    function bkRunAnswer(v) {
        page.bkNoteAt = "run";
        page.bkGate = null;
        if (!v) {
            page.bkNote = qsTr("The backup produced no readable report.");
            return;
        }
        if (v.error) {
            page.bkNote = page.bkSay(v.error);
            return;
        }
        let files = 0;
        const ran = v.ran || [], sk = v.skipped || [];
        for (const r of ran)
            files += (r.stats && r.stats.files_transferred) || 0;
        const gated = ran.filter(function (r) { return !!r.gate; });
        if (gated.length > 0)
            page.bkGate = { target: gated[0].target, files: gated[0].gate.files, deletes: gated[0].gate.deletes,
                            most: Math.max.apply(null, gated.map(function (r) { return Number(r.gate.deletes); })) };
        const bad = ran.filter(function (r) { return !r.ok; });
        if (ran.length === 0)
            page.bkNote = sk.length > 0
                ? qsTr("Nothing ran · %1: %2").arg(String(sk[0].target)).arg(page.bkSay(sk[0].why))
                : qsTr("Nothing ran · no destination was reachable.");
        else if (v.dry_run)
            page.bkNote = page.plural(files, qsTr("Dry run: 1 file would be copied. Nothing was written."),
                                      qsTr("Dry run: %1 files would be copied. Nothing was written."));
        else if (v.ok)
            page.bkNote = page.plural(files, qsTr("Backup finished: 1 file copied."), qsTr("Backup finished: %1 files copied."));
        else if (bad.length > 0)
            page.bkNote = qsTr("%1 on %2 was not backed up · %3").arg(String(bad[0].set)).arg(String(bad[0].target)).arg(page.bkSay(bad[0].error));
        else
            page.bkNote = qsTr("%1 was not used · %2").arg(String((sk[0] || {}).target)).arg(page.bkSay((sk[0] || {}).why));
    }
    function bkDry() {
        if (bkDryProc.running)
            return;
        page.bkNoteAt = "run";
        page.bkNote = qsTr("Working out what would copy…");
        bkDryProc.running = true;
    }
    // `most`: the person has seen how many files this takes off the only copy, and said yes
    function bkRun(most) {
        const cmd = ["env", page.execPath, "nyxus-backup", "run", "--json", "--progress"]   // TRK-3435
                    .concat(most > 0 ? ["--max-delete", String(most)] : []);
        if (page.bkJob.start(cmd, { from: "backup", title: qsTr("Backing up") }))
            page.bkRan();
    }
    function bkRan() {
        const job = page.bkJob;
        if (job.busy) {
            page.bkNoteAt = "run";
            page.bkGate = null;
            page.bkNote = qsTr("Copying · you can close Settings");
        } else if (job.seen && job.phase !== "") {
            page.bkRunAnswer(job.result);
            if (!job.result && job.phase !== "ended")
                page.bkNote = job.problem !== "" ? job.problem : qsTr("It was stopped before it finished. Nothing already saved was lost.");
        }
    }

    // ── schedule ─────────────────────────────────────────────────────────
    Process {
        id: bkSchedProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try {
                    v = JSON.parse(String(this.text).trim());
                } catch (e) {
                    page.bkNote = qsTr("The schedule could not be changed.");
                    page.bkReload();
                    return;
                }
                // Readback is the unit's own state, not the click.
                page.bkScheduled = !!v.enabled;
                page.bkActive = !!v.active;
                page.bkNext = String(v.next || "");
                if (!v.ok && v.error)
                    page.bkNote = page.bkSay(v.error);
                else
                    page.bkNote = v.enabled ? qsTr("Daily backup is on.")
                                            : qsTr("Daily backup is off.");
                page.bkReload();
            }
        }
    }

    function bkSchedule(on) {
        if (bkSchedProc.running)
            return;
        page.bkNoteAt = "run";
        bkSchedProc.command = ["env", page.execPath,   // TRK-3435
                               "nyxus-backup", "schedule", on ? "on" : "off", "--json"];
        bkSchedProc.running = true;
    }

    // ── restore, dry run first ───────────────────────────────────────────
    Process {
        id: bkPreviewProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text).trim()); } catch (e) { v = null; }
                page.bkForgetPreview();
                if (!page.bkCanRestore) {   // the list was lost while it looked
                    page.bkNote = "";
                    return;
                }
                if (!v) {
                    page.bkNote = qsTr("The restore produced no readable report.");
                    return;
                }
                if (v.error) {
                    page.bkNote = page.bkSay(v.error);
                    return;
                }
                page.bkNote = "";
                page.bkPlan = v;
                if (v.packages !== undefined) {
                    page.bkPreview = (v.missing || []).slice(0, 24).map(function (p) { return { title: String(p), sub: qsTr("Not installed here"), icon: "box" }; });
                    page.bkPreviewLine =
                        qsTr("%1 in the manifest, %2 not installed here.")
                            .arg(page.plural(v.packages, qsTr("1 package"), qsTr("%1 packages")))
                            .arg((v.missing || []).length);
                    return;
                }
                const n = Number(v.counts.created) + Number(v.counts.replaced);
                page.bkPreviewLine = v.in_place
                    ? [qsTr("From %1").arg(page.bkWhen(v.snapshot)),
                       page.plural(v.counts.created, qsTr("1 file comes back"), qsTr("%1 files come back")),
                       page.plural(v.counts.replaced, qsTr("1 file is replaced"), qsTr("%1 files are replaced"))].join(" · ")
                    : qsTr("%1 from %2, into %3").arg(page.plural(n, qsTr("1 file"), qsTr("%1 files")))
                          .arg(page.bkWhen(v.snapshot)).arg(page.bkShort(v.folder));
                page.bkPreview = (v.changes || []).slice(0, 24).map(function (c) {
                    return { title: String(c.path), icon: c.kind === "newer" ? "warn" : "file",
                             sub: c.kind === "newer" ? qsTr("Newer here than in the backup")
                                : c.kind === "replaced" ? qsTr("Replaced by the copy in the backup") : qsTr("Comes back") };
                });
            }
        }
    }
    function bkLook() {
        if (bkPreviewProc.running || !page.bkCanRestore)
            return;
        page.bkNoteAt = "restore";
        page.bkNote = qsTr("Working out what would change…");
        page.bkFolder = "";
        bkPreviewProc.command = ["env", page.execPath, "nyxus-backup", "restore", page.bkRestoreSet, "--json", "--dry-run"]   // TRK-3435
            .concat(page.bkSource !== "" ? ["--from", page.bkSource] : [],
                    page.bkMachine !== "" ? ["--machine", page.bkMachine] : [],
                    page.bkVersion !== "" ? ["--snapshot", page.bkVersion] : [],
                    page.bkInPlace && page.bkCanInPlace ? ["--in-place"] : []);
        bkPreviewProc.running = true;
    }
    // folders from outside the home folder only ever go into a new one
    readonly property bool bkCanInPlace: page.bkRestoreSet !== "extra"
    readonly property int bkNewer: page.bkPlan && page.bkPlan.in_place && page.bkPlan.counts ? Number(page.bkPlan.counts.newer) || 0 : 0
    // what was previewed, by name: never "the newest" or "the first drive" of a moment later
    function bkRestore() {
        const p = page.bkPlan;
        if (!p || !page.bkCanRestore || p.packages !== undefined)
            return;
        const cmd = ["env", page.execPath, "nyxus-backup", "restore", String(p.what), "--json", "--progress",   // TRK-3435
                     "--from", String(p.source), "--machine", String(p.machine), "--snapshot", String(p.snapshot)]
                    .concat(p.in_place ? ["--in-place"] : [], p.needs_yes ? ["--yes"] : []);
        if (page.bkRestoreJob.start(cmd, { from: "backup", title: qsTr("Restoring %1").arg(String(p.what)) }))
            page.bkRestored();
    }
    function bkUndoRestore() {
        if (page.bkUndo && page.bkRestoreJob.start(["env", page.execPath, "nyxus-backup", "undo", String(page.bkUndo.id), "--json", "--progress"],
                                                   { from: "backup", undo: true, title: qsTr("Undoing the last restore") }))
            page.bkRestored();
    }
    function bkRestored() {
        const job = page.bkRestoreJob, v = job.result;
        if (job.busy) {
            page.bkNoteAt = "restore";
            page.bkFolder = "";
            page.bkNote = String(job.meta.title || "") + " · " + qsTr("you can close Settings");
            return;
        }
        if (!job.seen || job.phase === "")
            return;
        page.bkNoteAt = "restore";
        page.bkForgetPreview();
        if (!v)
            page.bkNote = job.problem !== "" ? job.problem : qsTr("It was stopped before it finished.");
        else if (v.error)
            page.bkNote = page.bkSay(v.error);
        else if (job.meta.undo)
            page.bkNote = [page.plural(v.put_back, qsTr("Undone: 1 file is as it was"), qsTr("Undone: %1 files are as they were")),
                           v.kept_count > 0 ? page.plural(v.kept_count, qsTr("1 file changed since was left alone"), qsTr("%1 files changed since were left alone")) : ""]
                          .filter(function (x) { return x !== ""; }).join(" · ");
        else if (v.in_place)
            page.bkNote = [qsTr("Put back"), page.plural(v.counts.replaced, qsTr("1 replaced file is kept for 30 days"), qsTr("%1 replaced files are kept for 30 days")),
                           qsTr("log out and back in so the desktop reads its settings again")].join(" · ");
        else {
            page.bkFolder = String(v.folder);
            page.bkNote = qsTr("Restored into %1 · nothing was overwritten").arg(page.bkShort(v.folder));
        }
    }

    // ── the faces ────────────────────────────────────────────────────────

    SetCard {
        heading: qsTr("Off this disk")
        tone: page.tone
        visible: page.bkProbed && !page.bkPresent
        note: qsTr("Snapshots above live on this drive and are lost with it. Off-disk backup is a separate tool.")

        SetRow {
            icon: "usb"
            title: qsTr("Off-disk backup")
            sub: qsTr("The backup tool is not installed, so nothing can be copied off this disk")
            valueText: qsTr("Not installed")
        }
    }

    // ── bak-user: the encrypted backup, status first ────────────────────
    SetCard {
        id: vaultCard
        heading: qsTr("Encrypted backup")
        tone: page.tone
        // shown while the first status read is still out (an ssh backup place can take seconds to answer)
        visible: page.rbHave
        note: qsTr("A locked, versioned copy of your home folder on your backup drive. Only your password opens it. Old copies are kept 7 days, 4 weeks and 12 months, then tidied automatically.")

        SetRow {
            visible: !page.rbProbed
            icon: "clock"
            title: qsTr("Looking at your backup…")
            sub: qsTr("Checking the backup drive and your keyring")
        }

        SetRow {
            visible: page.vaultUnknown
            icon: "warn"
            title: qsTr("The encrypted backup could not be read")
            sub: qsTr("Its tool gave no answer, so whether it ran and whether it is on is not known")
            Loader {
                active: page.vaultUnknown; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: rbStatusProc.running; onClicked: page.rbReload() }
            }
        }

        // T-0243: its last runs, a day an upright (on the stage already when this is the only backup there is)
        Item {
            visible: page.rbConfigured && !page.byVault && page.rbStatus !== null && Array.isArray(page.rbStatus.runs) && page.rbStatus.runs.length > 0
            Layout.fillWidth: true
            implicitHeight: vaultRow.implicitHeight + 2 * Theme.s6
            RowLayout {
                id: vaultRow
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(40)
                    value: String(page.vaultRan)
                    unit: qsTr("of %1").arg(page.vaultSpan)
                    caption: qsTr("days with a backup")
                }
                Days {
                    Layout.fillWidth: true
                    list: page.vaultDays
                    Accessible.name: qsTr("%1 of the last %2 days have a backup").arg(page.vaultRan).arg(page.vaultSpan)
                }
            }
        }

        SetRow {
            visible: page.rbProbed && !page.rbConfigured && !page.vaultUnknown
            icon: "lock"
            title: qsTr("Not set up yet")
            sub: qsTr("Choose where the backup lives and set its password below")
        }

        SetRow {
            visible: page.rbConfigured
            icon: page.rbLast && !page.rbStatus.overdue ? "shieldok" : "warn"
            title: page.rbLast ? qsTr("Last backup %1").arg(page.rbAge(page.rbLast.when)) : qsTr("No backup yet")
            sub: page.rbLast
                 ? qsTr("%1 · %2 files · %3 · backup size %4")
                       .arg(page.rbWhen(page.rbLast.when))
                       .arg(Number(page.rbLast.total_files || 0).toLocaleString(Qt.locale(), "f", 0))
                       .arg(page.rbBytesText(page.rbLast.total_bytes))
                       .arg(page.rbStatus.repo_size ? page.rbBytesText(page.rbStatus.repo_size.bytes) : "—")
                 : qsTr("Your files have not been backed up to this place yet")
            chip: page.rbStatus && page.rbStatus.overdue && page.rbLast ? qsTr("Over a week old") : ""
            chipTone: "warn"
        }

        SetRow {
            visible: page.rbConfigured && !!page.rbStatus && String(page.rbStatus.problem || "") !== ""
            icon: "warn"
            title: qsTr("Needs attention")
            sub: page.rbProblem(page.rbStatus)
        }

        SetRow {
            visible: page.rbConfigured
            icon: "disk"
            title: qsTr("Backup drive")
            sub: !page.rbReach ? page.rbPlace(page.rbStatus ? page.rbStatus.repo : "")
                 : (page.rbReach.ok
                    ? (page.rbReach.free_bytes !== null && page.rbReach.free_bytes !== undefined
                       ? qsTr("Ready · %1 free · %2").arg(page.rbBytesText(page.rbReach.free_bytes)).arg(page.rbPlace(page.rbStatus.repo))
                       : qsTr("Ready · %1").arg(page.rbPlace(page.rbStatus.repo)))
                    : String(page.rbReach.why || ""))

            SetButton {
                text: qsTr("Look again")
                tone: page.tone
                busy: rbStatusProc.running
                busyText: qsTr("Looking…")
                onClicked: page.rbReload()
            }
        }

        SetRow {
            visible: page.rbConfigured
            icon: "clock"
            title: qsTr("Back up automatically")
            sub: !(page.rbStatus && page.rbStatus.schedule && page.rbStatus.schedule.enabled)
                 ? qsTr("Off · backups run only when you press Back up now")
                 : qsTr("On · once a day, as soon as the backup drive is reachable")

            SetSwitch {
                tone: page.tone
                checked: !!(page.rbStatus && page.rbStatus.schedule && page.rbStatus.schedule.enabled)
                pending: rbSchedProc.running
                onToggled: function (v) {
                    if (rbSchedProc.running)
                        return;
                    rbSchedProc.command = ["env", page.execPath, "nyxus-restic-backup", "schedule", v ? "on" : "off", "--json"];
                    rbSchedProc.running = true;
                }
            }
        }

        SetRow {
            visible: page.rbConfigured
            icon: "cloud"
            title: qsTr("Back up now")
            sub: page.rbNoteAt === "run" && page.rbNote !== "" ? page.rbNote
                 : qsTr("Copies only what changed since the last backup")

            SetButton {
                text: qsTr("Back up")
                tone: page.tone
                enabled: page.rbKeyOk
                doneText: page.rbJob.ok && page.rbNoteOk ? qsTr("Done") : qsTr("Not finished")
                busy: page.rbJob.busy
                busyText: qsTr("Backing up…")
                onClicked: page.rbRun()
            }
        }

        SetRow {
            visible: page.rbConfigured
            icon: "shield"
            title: qsTr("Check the backup's health")
            sub: page.rbNoteAt === "check" && page.rbNote !== "" ? page.rbNote
                 : (page.rbStatus && page.rbStatus.last_check
                    ? qsTr("Last checked %1 · %2").arg(page.rbWhen(page.rbStatus.last_check.when))
                          .arg(page.rbStatus.last_check.ok ? qsTr("healthy") : String(page.rbStatus.last_check.error || qsTr("problem found")))
                    : qsTr("Reads part of the backup back to prove it is intact"))

            SetButton {
                text: qsTr("Check")
                tone: page.tone
                enabled: page.rbKeyOk && !page.rbJob.busy
                busy: rbCheckProc.running
                doneText: page.rbNoteOk ? qsTr("Done") : qsTr("Not passed")
                busyText: qsTr("Checking…")
                onClicked: { page.rbNoteAt = "check"; page.rbNote = qsTr("Checking…"); rbCheckProc.running = true; }
            }
        }

        SetRow {
            visible: page.rbConfigured
            icon: "check"
            title: qsTr("Test a restore")
            sub: page.rbNoteAt === "verify" && page.rbNote !== "" ? page.rbNote
                 : (page.rbStatus && page.rbStatus.last_verify
                    ? (page.rbStatus.last_verify.ok
                       ? qsTr("Last test %1 · passed · %2 of %3 files identical%4")
                             .arg(page.rbWhen(page.rbStatus.last_verify.when))
                             .arg(String(page.rbStatus.last_verify.match)).arg(String(page.rbStatus.last_verify.sampled))
                             .arg(Number(page.rbStatus.last_verify.changed_since || 0) + Number(page.rbStatus.last_verify.gone_since || 0) > 0
                                  ? qsTr(" · the rest changed since the backup")
                                  : "")
                       : qsTr("Last test %1 · FAILED · %2 files did not come back identical")
                             .arg(page.rbWhen(page.rbStatus.last_verify.when))
                             .arg(String((page.rbStatus.last_verify.mismatch || []).length)))
                    : qsTr("Brings 40 random files back into a scratch folder and compares them byte for byte"))

            SetButton {
                text: qsTr("Test")
                tone: page.tone
                enabled: page.rbKeyOk && !page.rbJob.busy
                busy: rbVerifyProc.running
                doneText: page.rbNoteOk ? qsTr("Done") : qsTr("Not passed")
                busyText: qsTr("Testing…")
                onClicked: { page.rbNoteAt = "verify"; page.rbNote = qsTr("Restoring 40 files and comparing…"); rbVerifyProc.running = true; }
            }
        }
    }

    // ── bak-user: first-time setup, or the password again ────────────────
    SetCard {
        heading: page.rbConfigured ? qsTr("Backup password") : qsTr("Set up encrypted backup")
        tone: page.tone
        visible: page.rbHave && page.rbProbed && page.rbStatus !== null && (!page.rbConfigured || !page.rbKeyOk || page.rbNoteAt === "setup")
        note: qsTr("The password locks the backup. It is kept in your keyring on this computer and nowhere else. If you lose it, nobody can open the backup, not even you, so write it on the recovery note and keep that note away from this computer.")

        SetRow {
            visible: !page.rbConfigured
            icon: "disk"
            title: qsTr("Where the backup lives")
            sub: qsTr("A folder on a drive here, or sftp:machine:/folder on another computer you can reach with ssh")

            SetField {
                Layout.fillWidth: false
                Layout.preferredWidth: 300
                text: page.rbRepo
                placeholder: qsTr("sftp:backup-pc:/mnt/drive/backup")
                onTextChanged: page.rbRepo = text
            }
        }

        SetRow {
            visible: !page.rbConfigured
            icon: "usb"
            title: qsTr("Drive mount point (optional)")
            sub: qsTr("Where the drive is mounted on that computer · backups wait until it is mounted")

            SetField {
                Layout.fillWidth: false
                Layout.preferredWidth: 300
                text: page.rbMount
                placeholder: qsTr("/mnt/drive")
                onTextChanged: page.rbMount = text
            }
        }

        SetRow {
            icon: "key"
            title: page.rbConfigured ? qsTr("Enter the backup password") : qsTr("New password")
            sub: page.rbConfigured ? (page.rbStatus ? String(page.rbStatus.keyring_why || qsTr("Saved in your keyring")) : "")
                                   : qsTr("At least 8 characters · a short sentence is easy to remember")

            SetField {
                id: rbPw1Field
                Layout.fillWidth: false
                Layout.preferredWidth: 240
                placeholder: qsTr("Password")
                Component.onCompleted: rbPw1Field.inputItem.echoMode = TextInput.Password
                onTextChanged: page.rbPw1 = text
            }
        }

        SetRow {
            icon: "key"
            title: qsTr("Type it again")
            sub: page.rbPwProblem !== "" ? page.rbPwProblem : qsTr("So a typing slip cannot lock you out")

            SetField {
                id: rbPw2Field
                Layout.fillWidth: false
                Layout.preferredWidth: 240
                placeholder: qsTr("Password again")
                invalid: page.rbPwProblem !== "" && page.rbPw2 !== ""
                Component.onCompleted: rbPw2Field.inputItem.echoMode = TextInput.Password
                onTextChanged: page.rbPw2 = text
            }
        }

        SetRow {
            icon: "lock"
            title: page.rbConfigured ? qsTr("Save password") : qsTr("Create the backup")
            sub: page.rbNoteAt === "setup" && page.rbNote !== "" ? page.rbNote
                 : qsTr("Nothing is copied yet · the first backup starts when you press Back up now or the schedule runs")

            SetButton {
                text: page.rbConfigured ? qsTr("Save") : qsTr("Create")
                tone: page.tone
                enabled: page.rbPw1 !== "" && page.rbPwProblem === "" && (page.rbConfigured || page.rbRepo.trim() !== "")
                busy: rbSetupProc.running
                busyText: qsTr("Setting up…")
                onClicked: page.rbStartSetup()
            }
        }

        SetRow {
            visible: page.rbNoteFile !== ""
            icon: "note"
            title: qsTr("Recovery note saved")
            sub: qsTr("%1 · print it or copy it off this computer, and write your password on it").arg(page.rbNoteFile)
        }
    }

    // ── bak-user: what goes in ───────────────────────────────────────────
    SetCard {
        heading: qsTr("What the encrypted backup includes")
        tone: page.tone
        visible: page.rbHave && page.rbProbed && page.rbStatus !== null
        note: qsTr("Your whole home folder, except the things below that rebuild themselves or can be downloaded again.")

        SetRow {
            icon: "music"
            title: qsTr("Include Music")
            sub: page.rbStatus && page.rbStatus.include_music
                 ? qsTr("On · your Music folder is backed up")
                 : qsTr("Off · your Music folder is left out (it may not fit on the backup drive)")

            SetSwitch {
                tone: page.tone
                checked: !!(page.rbStatus && page.rbStatus.include_music)
                pending: rbSetProc.running
                onToggled: function (v) { page.rbSet("include-music", v); }
            }
        }

        SetRow {
            icon: "key"
            title: qsTr("Include the release signing key")
            sub: page.rbStatus && page.rbStatus.include_signing_key
                 ? qsTr("On · ~/.nyxus-signing is in the backup · keep the backup password as safe as the key")
                 : qsTr("Off · the private signing key stays only on this computer")

            SetSwitch {
                tone: page.tone
                checked: !!(page.rbStatus && page.rbStatus.include_signing_key)
                pending: rbSetProc.running
                onToggled: function (v) { page.rbSet("include-signing-key", v); }
            }
        }

        SetRow {
            icon: "shield"
            title: qsTr("Cloud account keys are never included")
            sub: qsTr("~/.aws/credentials can spend money on your accounts, so it never leaves this computer in a backup")
        }

        SetRow {
            icon: "filter"
            title: qsTr("Left out")
            sub: page.rbExclState === "" ? qsTr("Reading…") : page.rbExclState === "bad" ? qsTr("The list of what is left out could not be read") : qsTr("%1 rules · caches, build folders, downloaded models, games, virtual machine disks").arg(page.rbExcludes.length)

            Loader {
                active: page.rbExclState !== ""; visible: active
                sourceComponent: SetButton {
                    text: page.rbExclState === "bad" ? qsTr("Try again") : page.rbShowExcludes ? qsTr("Hide") : qsTr("Show")
                    tone: page.tone
                    onClicked: { if (page.rbExclState === "bad") page.rbReload(); else page.rbShowExcludes = !page.rbShowExcludes; }
                }
            }
        }

        Repeater {
            model: page.rbShowExcludes ? page.rbExcludes : []
            delegate: SetRow {
                id: exRow
                required property var modelData
                icon: exRow.modelData.group === "secret" ? "lock" : (exRow.modelData.group === "space" ? "music" : "minus")
                title: String(exRow.modelData.pattern).replace("$HOME", "~")
                sub: String(exRow.modelData.why)
            }
        }
    }

    // ── bak-user: browse a backup, bring things back ─────────────────────
    SetCard {
        heading: qsTr("Restore from the encrypted backup")
        tone: page.tone
        visible: page.rbHave && page.rbConfigured && page.rbKeyOk
        note: qsTr("Pick a backup, open folders, and restore any file or folder. Restored files go into a new folder inside the one you choose, so nothing on this computer is ever overwritten.")

        SetRow {
            visible: page.rbSnaps.length === 0
            icon: "clock"
            title: rbSnapsProc.running || page.rbSnapsState === "" ? qsTr("Reading the list of backups…") : page.rbSnapsState === "bad" ? qsTr("The backups could not be listed") : qsTr("No backups to restore from yet")
            sub: page.rbBrowseNote

            SetButton {
                text: qsTr("Look again")
                tone: page.tone
                busy: rbSnapsProc.running
                busyText: qsTr("Looking…")
                onClicked: rbSnapsProc.running = true
            }
        }

        SetRow {
            visible: page.rbSnaps.length > 0
            icon: "clock"
            title: qsTr("Backup from")
            sub: qsTr("Newest first")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.rbSnap
                options: page.rbSnaps
                onChosen: function (v) {
                    page.rbSnap = String(v);
                    page.rbOpen(page.rbPath || Quickshell.env("HOME") || "/");
                }
            }
        }

        SetRow {
            visible: page.rbSnaps.length > 0
            icon: "folder"
            title: qsTr("Restore into")
            sub: qsTr("A new \"Restored …\" folder is made inside this folder")

            SetField {
                Layout.fillWidth: false
                Layout.preferredWidth: 300
                text: page.rbRestoreTo
                placeholder: qsTr("Folder, for example ~/Restored")
                onTextChanged: page.rbRestoreTo = text
            }
        }

        SetRow {
            visible: page.rbSnaps.length > 0 && page.rbPath !== ""
            icon: "folder"
            title: page.rbPath.replace(Quickshell.env("HOME") || "\u0000", "~")
            sub: page.rbNoteAt === "restore" && page.rbNote !== "" ? page.rbNote
                 : (page.rbBrowseNote !== "" ? page.rbBrowseNote : qsTr("%1 items").arg(page.rbEntries.length))

            Row {
                spacing: 6
                SetButton {
                    visible: page.rbPath !== (Quickshell.env("HOME") || "/") && page.rbPath !== "/"
                    text: qsTr("Up")
                    tone: page.tone
                    onClicked: page.rbUp()
                }
                SetButton {
                    visible: !page.rbLsBad && !rbLsProc.running
                    text: qsTr("Restore folder")
                    tone: page.tone
                    busy: page.rbRestoreJob.busy
                    busyText: qsTr("Restoring…")
                    onClicked: page.rbRestore(page.rbPath)
                }
            }
        }

        Repeater {
            model: page.rbSnaps.length > 0 ? page.rbEntries.slice(0, 200) : []
            delegate: SetRow {
                id: enRow
                required property var modelData
                readonly property bool isDir: enRow.modelData.type === "dir"
                icon: enRow.isDir ? "folder" : "note"
                title: String(enRow.modelData.name)
                sub: enRow.isDir ? qsTr("Folder · open to look inside")
                                 : qsTr("%1 · changed %2").arg(page.rbBytesText(enRow.modelData.size)).arg(page.rbWhen(enRow.modelData.mtime))
                navigates: enRow.isDir
                onActivated: if (enRow.isDir) page.rbOpen(String(enRow.modelData.path))

                SetButton {
                    text: qsTr("Restore")
                    tone: page.tone
                    enabled: !page.rbRestoreJob.busy
                    onClicked: page.rbRestore(String(enRow.modelData.path))
                }
            }
        }

        SetRow {
            visible: page.rbEntries.length > 200
            icon: "more"
            title: qsTr("Showing the first 200 of %1 items").arg(page.rbEntries.length)
            sub: qsTr("Restore the whole folder to get everything")
        }
    }

    SetCard {
        id: placesCard
        heading: qsTr("Off-disk backup drives")
        tone: page.tone
        visible: page.bkPresent
        note: qsTr("Plain-folder copies of your home folder, desktop settings and installed package list on a second drive, network folder, or USB stick named by its filesystem label. Readable in any file manager on any machine, including a fresh install.")

        // the empty state is a row like every other (it was a centred card with a big icon)
        SetRow {
            visible: page.bkTargets.length === 0
            icon: "usb"
            title: page.bkStatusFailed ? qsTr("Which backup drives are set up is not known") : !page.bkStatusSeen ? qsTr("Reading…") : qsTr("No backup drive chosen yet")
            sub: page.bkStatusFailed ? qsTr("The backup tool gave no answer") : !page.bkStatusSeen ? "" : qsTr("Plug in a USB drive or second disk, then add it below")
            Loader {
                active: page.bkStatusFailed; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: bkStatusProc.running; onClicked: { page.bkReload(); page.bkReloadList(); } }
            }
        }

        Repeater {
            model: page.bkTargets
            delegate: SetRow {
                id: tgRow
                required property var modelData
                icon: "disk"
                title: String(tgRow.modelData.name)
                chip: tgRow.modelData.mismatch ? qsTr("Another drive") : ""
                chipTone: "hot"
                sub: (tgRow.modelData.reachable ? qsTr("Ready") : tgRow.modelData.mismatch ? qsTr("Not used") : qsTr("Not here")) + " · "
                     + (tgRow.modelData.label ? qsTr("Drive labelled %1").arg(String(tgRow.modelData.label))
                                              : String(tgRow.modelData.path || tgRow.modelData.ssh || ""))
                     + " · "
                     + (tgRow.modelData.reachable
                        ? qsTr("plugged in (%1)").arg(String(tgRow.modelData.fstype))
                        : page.bkSay(String(tgRow.modelData.why || "")))

                SetButton {
                    text: qsTr("Forget")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Click again · the files on it stay")
                    busy: bkRemoveProc.running
                    onClicked: page.bkRemoveTarget(tgRow.modelData.name)
                }
            }
        }

        SetRow {
            icon: "usb"
            title: qsTr("Add a backup place")
            sub: page.bkNewIsLabel ? qsTr("The exact drive is remembered, not only its label")
                                   : qsTr("A folder that is already connected")

            SetChoice {
                tone: page.tone
                value: page.bkNewIsLabel ? "label" : "path"
                options: [{ value: "label", label: qsTr("USB drive") },
                          { value: "path", label: qsTr("Folder") }]
                onChosen: function (v) {
                    page.bkNewIsLabel = v === "label";
                    page.bkNewWhere = "";
                }
            }
        }

        // ONE control per row: the drive list when there is one, "Look again" when there is not
        SetRow {
            visible: page.bkNewIsLabel
            icon: "usb"
            title: qsTr("Drive")
            sub: bkDrivesProc.running && page.bkDrives.length === 0 ? qsTr("Looking…") : page.bkDrives.length > 0
                 ? qsTr("Drives plugged in now, apart from the system disk")
                 : (page.bkDrivesFailed ? qsTr("Could not look for drives · try again")
                                        : qsTr("No other drive with a label is plugged in"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetChoice {
                    visible: page.bkDrives.length > 0
                    tone: page.tone
                    segmentLimit: 0
                    value: page.bkNewWhere
                    options: page.bkDrives
                    onChosen: function (v) {
                        page.bkNewWhere = String(v);
                        if (page.bkNewName === "")
                            page.bkNewName = String(v);
                    }
                }
            }

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.bkDrives.length === 0
                    text: qsTr("Look again")
                    tone: page.tone
                    busy: bkDrivesProc.running
                    busyText: qsTr("Looking…")
                    onClicked: bkDrivesProc.running = true
                }
            }
        }

        SetRow {
            icon: page.bkNewIsLabel ? "usb" : "folder"
            title: page.bkNewIsLabel ? qsTr("Drive label") : qsTr("Folder")
            sub: page.bkNewIsLabel ? qsTr("Filled in when you pick a drive · it has to be plugged in")
                                   : qsTr("For example /run/media/you/Backup")

            SetField {
                id: bkWhereField
                Layout.fillWidth: false
                Layout.preferredWidth: 240
                text: page.bkNewWhere
                placeholder: page.bkNewIsLabel ? qsTr("BACKUP") : qsTr("/run/media/you/Backup")
                onTextChanged: page.bkNewWhere = text
            }
        }

        SetRow {
            icon: "pen"
            title: qsTr("Name")
            sub: qsTr("A short name you will recognise")

            SetField {
                id: bkNameField
                Layout.fillWidth: false
                Layout.preferredWidth: 240
                text: page.bkNewName
                placeholder: qsTr("Blue stick")
                onTextChanged: page.bkNewName = text
            }
        }

        SetRow {
            icon: "plus"
            title: qsTr("Use this place for backups")
            sub: page.bkNoteAt === "target" && page.bkNote !== "" ? page.bkNote
                 : (page.bkNewName !== "" && page.bkNewWhere !== ""
                    ? qsTr("%1 → %2").arg(page.bkNewName).arg(page.bkNewWhere)
                    : qsTr("Pick a drive or folder and give it a name first"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: (page.bkNewName !== "" && page.bkNewWhere !== "") || bkAddProc.running
                    text: qsTr("Add")
                    tone: page.tone
                    busy: bkAddProc.running
                    onClicked: page.bkAddTarget()
                }
            }
        }
    }

    // ── audit A5 · a new or renamed computer has no folder of its own on the drive yet ──
    SetCard {
        heading: qsTr("Backups from other computers")
        tone: page.tone
        visible: page.bkPresent && page.bkTargets.length > 0 && page.bkOthers.length > 0
        note: qsTr("The same drive also holds backups made by another computer or another account. Choose one to restore from it; this computer's own backups stay separate.")

        SetRow {
            visible: page.bkOwnMissing || page.bkMachine !== ""
            icon: page.bkMachine !== "" ? "undo" : "search"
            title: page.bkMachine !== "" ? qsTr("Showing another computer's backups") : qsTr("Nothing from this computer yet")
            sub: page.bkMachine !== "" ? page.bkMachine : qsTr("New here, or renamed since? Its files may be in one of these")

            Row {
                SetButton {
                    visible: page.bkMachine !== ""
                    text: qsTr("Back to this computer")
                    tone: page.tone
                    onClicked: page.bkPickMachine("")
                }
            }
        }

        Repeater {
            model: page.bkOthers
            delegate: SetRow {
                id: otherRow
                required property var modelData
                readonly property bool chosen: page.bkMachine === otherRow.modelData.name
                icon: "disk"
                title: page.bkMachineName(otherRow.modelData)
                sub: [otherRow.modelData.sets.length > 0 ? otherRow.modelData.sets.join(", ") : qsTr("no finished backup"),
                      otherRow.modelData.when ? qsTr("last %1").arg(Qt.formatDateTime(new Date(otherRow.modelData.when), "ddd d MMM yyyy, " + Prefs.timeFmt)) : ""]
                     .filter(function (x) { return x !== ""; }).join(" · ")
                chip: otherRow.chosen ? qsTr("Chosen") : ""
                chipTone: "ok"

                Row {
                    SetButton {
                        visible: !otherRow.chosen && otherRow.modelData.sets.length > 0
                        text: qsTr("Restore from this")
                        tone: page.tone
                        busy: bkListProc.running
                        onClicked: page.bkPickMachine(otherRow.modelData.name)
                    }
                }
            }
        }
    }

    SetCard {
        id: restoreCard
        heading: qsTr("Restore from off-disk backup")
        tone: page.tone
        // with no backup place there is nothing to restore from (the Off-disk backup drives card says so)
        visible: page.bkPresent && (page.bkStatusFailed || page.bkTargets.length > 0 && (page.bkSetNames.length > 0 || page.bkListNote !== ""))
        note: qsTr("Preview shows what would change without writing anything. Restore writes files back only after that preview and a second tap. A saved USB stick offers a backup when you plug it in.")
              + " " + qsTr("Files come back into a new \"Restored\" folder in your home, unless you choose Original places: then the preview counts the files that are newer here, and what is replaced can be undone for 30 days.")

        SetRow {
            visible: page.bkListNote !== "" || page.bkStatusFailed
            icon: "warn"
            title: qsTr("Backups could not be read")
            sub: page.bkListNote !== "" ? page.bkListNote : qsTr("The backup tool gave no answer")
        }

        Repeater {
            model: page.bkSetNames
            delegate: SetIceFace {
                required property string modelData
                kicker: qsTr("SET")
                caption: modelData
                detail: ((page.bkSets[modelData] || {}).latest
                         ? qsTr("newest: %1").arg(String(page.bkSets[modelData].latest))
                         : qsTr("nothing backed up yet"))
                reading: page.plural(((page.bkSets[modelData] || {}).snapshots || []).length,
                                     qsTr("1 copy"), qsTr("%1 copies"))
                selected: page.bkRestoreSet === modelData
                interactive: ((page.bkSets[modelData] || {}).snapshots || []).length > 0
                onActivated: {
                    page.bkRestoreSet = modelData;
                    page.bkVersion = "";
                    page.bkForgetPreview();
                }
            }
        }

        SetRow {
            visible: page.bkCanRestore && page.bkVersions.length > 1
            icon: "history"
            title: qsTr("Version")
            sub: qsTr("Newest first")

            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.bkVersion !== "" ? page.bkVersion : (page.bkVersions.length > 0 ? page.bkVersions[0].value : "")
                options: page.bkVersions
                onChosen: function (v) { page.bkVersion = String(v); page.bkForgetPreview(); }
            }
        }

        SetRow {
            visible: page.bkCanRestore && page.bkRestoreSet !== "packages" && page.bkCanInPlace
            icon: "folder"
            title: qsTr("Restore into")
            sub: page.bkInPlace ? qsTr("Over the files you have · can be undone for 30 days")
                                : qsTr("A new \"Restored\" folder in your home · nothing you have is touched")

            SetChoice {
                tone: page.tone
                value: page.bkInPlace ? "place" : "new"
                options: [{ value: "new", label: qsTr("New folder") },
                          { value: "place", label: qsTr("Original places") }]
                onChosen: function (v) { page.bkInPlace = v === "place"; page.bkForgetPreview(); }
            }
        }

        SetRow {
            visible: page.bkCanRestore
            icon: "eye"
            title: qsTr("Preview restoring %1").arg(page.bkRestoreSet)
            sub: page.bkPreviewed ? page.bkPreviewLine
                 : qsTr("Shows what would change · writes nothing")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Preview")
                    tone: page.tone
                    busy: bkPreviewProc.running
                    visible: !page.bkRestoreJob.busy
                    onClicked: page.bkLook()
                }
            }
        }

        // audit A2: said in numbers, before anything can be written
        SetRow {
            visible: page.bkNewer > 0
            icon: "warn"
            title: page.plural(page.bkNewer, qsTr("1 of your files is newer than this backup"), qsTr("%1 of your files are newer than this backup"))
            sub: qsTr("Going on replaces them with the older copy · choose New folder to keep both")
            chip: qsTr("Look first")
            chipTone: "hot"
        }

        Repeater {
            model: page.bkPreview
            delegate: SetRow {
                required property var modelData
                icon: modelData.icon
                title: modelData.title
                sub: modelData.sub
            }
        }

        SetRow {
            visible: page.bkCanRestore && page.bkRestoreSet !== "packages" || page.bkRestoreSet !== "" && page.bkRestoreJob.busy      // a restore that runs is shown to its end
            icon: "dl"
            title: qsTr("Restore %1").arg(page.bkRestoreSet)
            sub: page.bkNoteAt === "restore" && page.bkNote !== "" ? page.bkNote
                 : (!page.bkPreviewed ? qsTr("Preview first · nothing is written until you have seen what would change")
                    : (page.bkPreview.length === 0 ? qsTr("Nothing would change · this computer already matches the backup")
                       : page.bkPlan.in_place ? qsTr("Puts the files above back where they were")
                                              : qsTr("Copies them into the new folder")))

            // The dry run is not advice, it is the gate: the button exists only once this window has
            // shown what would change.
            Row {   // a hidden control takes no room in the row (batch 4)
                spacing: 6
                SetButton {
                    visible: page.bkFolder !== "" && !page.bkPreviewed && !page.bkRestoreJob.busy
                    text: qsTr("Open folder")
                    tone: page.tone
                    onClicked: Quickshell.execDetached(["python3", page.io, "browse", page.bkFolder])
                }
                SetButton {
                    visible: page.bkRestoreJob.busy || page.bkPreviewed && page.bkPreview.length > 0
                    text: qsTr("Restore")
                    tone: page.tone
                    danger: page.bkPreviewed && page.bkPlan.in_place === true
                    confirmText: page.bkNewer > 0 ? page.plural(page.bkNewer, qsTr("Replace 1 newer file · kept for 30 days"), qsTr("Replace %1 newer files · kept for 30 days"))
                                                  : qsTr("Put them back · what is replaced is kept for 30 days")
                    busy: page.bkRestoreJob.busy
                    busyText: page.bkRestoreJob.pct >= 0 ? qsTr("Restoring · %1%").arg(page.bkRestoreJob.pct) : qsTr("Restoring…")
                    onClicked: page.bkRestore()
                }
            }
        }

        SetRow {
            visible: page.bkUndo !== null
            icon: "undo"
            title: qsTr("Undo the last restore")
            sub: page.bkUndo === null ? "" : [qsTr("%1, %2").arg(String(page.bkUndo.what)).arg(Qt.formatDateTime(new Date(page.bkUndo.when), "ddd d MMM, " + Prefs.timeFmt)),
                  page.plural((page.bkUndo.counts || {}).replaced || 0, qsTr("1 file was replaced"), qsTr("%1 files were replaced")),
                  qsTr("later changes stay")].join(" · ")

            Row {
                SetButton {
                    visible: !page.bkRestoreJob.busy
                    text: qsTr("Undo")
                    icon: "undo"
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Put the earlier files back")
                    onClicked: page.bkUndoRestore()
                }
            }
        }
    }

    SetCard {
        id: runCard
        heading: qsTr("Run & schedule off-disk backup")
        tone: page.tone
        visible: page.bkPresent
        // Owner ruling 2026-08-22, "split the console, keep the config":
        // starting a backup is an ACTION and stays; the run history and the
        // last result CHANGE WITHOUT YOU and are Condition's (TRK-1609).
        // `status --json` still feeds this page — for the targets and the
        // schedule, which are configuration — and its `last_run` / `summary`
        // are deliberately not read here.
        note: qsTr("Your files, your desktop settings, and a list of the packages you installed on purpose. A dry run writes nothing.")

        // with no destination there is nothing to run: one row says so (the controls were greyed)
        SetRow {
            visible: page.bkTargets.length === 0 && !page.bkScheduled
            icon: "disk"
            title: page.bkStatusFailed ? qsTr("Whether a backup runs every day is not known") : !page.bkStatusSeen ? qsTr("Reading…") : qsTr("No backup drive set up yet")
            sub: page.bkStatusFailed ? qsTr("The backup tool gave no answer") : !page.bkStatusSeen ? "" : qsTr("Add a USB drive or folder in Off-disk backup drives above first")
        }

        // TRK-4300: the schedule is a real switch now, and its sub line is the
        // timer's own state (`systemctl --user is-enabled / is-active
        // nyxus-backup.timer`, quoted by `nyxus-backup status --json`), not
        // the click.
        SetRow {
            visible: page.bkTargets.length > 0 || page.bkScheduled
            icon: "clock"
            title: qsTr("Back up every day")
            sub: !page.bkScheduled
                 ? qsTr("Off · no daily backup runs")
                 : (page.bkActive
                    ? (page.bkNext !== "" && page.bkNext !== "n/a"
                       ? qsTr("On · next run %1 · skipped if the drive is not plugged in").arg(page.bkNext)
                       : qsTr("On · a backup runs every day"))
                    : qsTr("On · starts at your next sign-in"))

            SetSwitch {
                tone: page.tone
                checked: page.bkScheduled
                pending: bkSchedProc.running
                onToggled: function (v) { page.bkSchedule(v); }
            }
        }

        SetRow {
            visible: page.bkTargets.length > 0
            icon: "eye"
            title: qsTr("Dry run")
            sub: qsTr("Shows what would be copied · writes nothing")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !page.bkJob.busy
                    text: qsTr("Dry run")
                    tone: page.tone
                    busy: bkDryProc.running
                    onClicked: page.bkDry()
                }
            }
        }

        SetRow {
            visible: page.bkTargets.length > 0
            icon: "disk"
            title: qsTr("Back up now")
            sub: page.bkNoteAt === "run" && page.bkNote !== "" ? page.bkNote
                 : qsTr("Copies to every backup place that is plugged in")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !bkDryProc.running
                    text: qsTr("Back up")
                    tone: page.tone
                    busy: page.bkJob.busy
                    doneText: page.bkDone
                    busyText: page.bkJob.pct >= 0 ? qsTr("Copying · %1%").arg(page.bkJob.pct) : qsTr("Copying…")
                    onClicked: page.bkRun(0)
                }
            }
        }

        // audit A6: a drive that keeps one copy, and a run that would take a lot off it
        SetRow {
            visible: page.bkGate !== null && !page.bkJob.busy
            icon: "warn"
            title: qsTr("Many files are gone from this computer")
            sub: page.bkGate === null ? "" : qsTr("%1 of the %2 files saved on %3 are not here any more")
                                                 .arg(page.bkGate.deletes).arg(page.bkGate.files).arg(page.bkGate.target)
            Row {
                SetButton {
                    visible: page.bkGate !== null
                    text: qsTr("Back up anyway")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Take them off · held on the drive for 30 days")
                    onClicked: page.bkRun(page.bkGate.most)
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Other pages for drives, recovery and bootable restore points.")

        SetRow {
            icon: "history"
            title: qsTr("Recovery")
            sub: qsTr("Bootable restore points, rescue tools and recovery")
            navigates: true
            onActivated: Bus.openSettings("recovery")
        }
        SetRow {
            icon: "disk"
            title: qsTr("Storage")
            sub: qsTr("Disk space, connected drives and mounts")
            navigates: true
            onActivated: Bus.openSettings("storage")
        }
    }
}
