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
        diskProc.running = true;
        undoCheckProc.running = true;
        bkProbe.running = true;
        page.rbReload();
    }

    Component.onCompleted: { diskProc.running = true; undoCheckProc.running = true; bkProbe.running = true; page.rbReload(); }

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
                  "/usr/bin/pkexec", "snapper", "--no-headers", "-c", "root", "list",
                  "--columns", "number,date,description"]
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
                  "/usr/bin/pkexec", "snapper", "-c", "root", "create", "--description", "Settings"]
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
    property bool diskRead: false
    property int latest: 0
    property bool grubBtrfs: false
    property bool snapAll: false
    property int chosen: 0             // snapshot number picked below
    property bool undoReady: false     // nyxus-undo check said yes
    property string undoWhy: ""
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
            out.push({ value: s.num, label: s.date + " — " + page.snapTitle(s),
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
                    page.reload();          // fall back to the snapper path
                    return;
                }
                page.disk = v.snapshots || [];
                page.latest = v.latest || 0;
                page.grubBtrfs = !!v.grubBtrfs;
                page.readable = true;
                page.listNote = "";
                if (page.chosen === 0 && page.shownSnaps.length > 0)
                    page.chosen = page.shownSnaps[0].num;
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
                                                : qsTr("The undo tool is not installed, so nothing can be put back from here."));
            }
        }
        onExited: function (code) {
            if (code === 127) {
                page.undoReady = false;
                page.undoWhy = qsTr("The undo tool is not installed, so nothing can be put back from here.");
            }
        }
    }

    function pairFor(mode) {
        var s = page.chosenSnap;
        if (!s) return "";
        if (mode === "pair")
            return s.type === "post" && s.pre > 0 ? (s.pre + ".." + s.num) : "";
        return s.num < page.latest ? (s.num + ".." + page.latest) : "";
    }

    function rbPreview(mode) {
        if (rbPreviewProc.running || rbApplyProc.running)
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
        if (rbApplyProc.running || !page.rbPlan)
            return;
        var pair = String(page.rbPlan.pre) + ".." + String(page.rbPlan.post);
        rbApplyProc.command = ["env", page.rootPath, "timeout", "-k", "5", "3900",
                               "/usr/bin/pkexec", "nyxus-undo", "apply", "--pair", pair,
                               "--confirm", "--json"];
        rbApplyProc.running = true;
    }

    function planLine(p) {
        var d = new Date(String(p.when).replace(" ", "T") + "Z");
        var when = isNaN(d.getTime()) ? String(p.when) : Qt.formatDateTime(d, ("ddd d MMM yyyy, " + Prefs.timeFmt));
        return qsTr("%1 · snapshots #%2 → #%3 · %4 · %5 would change back")
            .arg(when).arg(p.pre).arg(p.post)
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

    Process {
        id: rbApplyProc
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: rbApplyProc.outText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(rbApplyProc.outText); } catch (e) { v = null; }
            page.rbPlan = null;
            page.rbDone = !!(v && v.ok === true);
            page.rbHead = v && v.headline ? String(v.headline) : qsTr("The change did not report back");
            page.rbDetail = v && v.detail ? String(v.detail)
                          : (page.exitText(code) !== "" ? page.exitText(code)
                             : qsTr("The undo tool stopped (%1) without a readable answer.").arg(code));
            page.diskReload();
        }
    }

    // Backstops in case `timeout` itself is missing or stuck.
    Timer { interval: 200000; running: rbPreviewProc.running
            onTriggered: if (rbPreviewProc.running) rbPreviewProc.running = false }
    Timer { interval: 3960000; running: rbApplyProc.running
            onTriggered: if (rbApplyProc.running) rbApplyProc.running = false }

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

    SetInstGeneric {
        label: qsTr("Backup")
        status: page.bkProbed && page.bkPresent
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
        readonly property bool never: page.bkProbed && page.bkLastAge < 0
        artState: ({ on: page.bkTargets.length > 0, n: page._driveReady, v: page.bkTargets.length > 0 ? page._driveReady / page.bkTargets.length : 0 })
        heroTitle: !page.bkProbed ? qsTr("Reading your backups") : !page.bkPresent ? qsTr("Backups on this disk only") : page.bkTargets.length === 0 ? qsTr("No backup yet") : never ? qsTr("Not backed up yet") : qsTr("Backed up %1 %2").arg(page.bkAgeValue()).arg(page.bkAgeUnit())
        heroSub: !page.bkProbed ? "" : page.bkTargets.length === 0 ? qsTr("Choose a place off this computer. Restore points below protect the system, not your files if the drive fails.")
                 : page.bkScheduled ? (page.bkNext !== "" && page.bkNext !== "n/a" ? qsTr("Every day by itself · next run %1").arg(page.bkNext) : qsTr("Every day by itself")) : qsTr("Only when you start it")
        problem: page.bkLastRun && page.bkLastRun.ok === false ? qsTr("The last backup did not finish. Nothing already saved was lost.") : ""
        busy: bkRunProc.running && !page.bkRunDry
        busyTitle: qsTr("Backing up"); busySub: qsTr("Your files, your desktop settings and the list of packages you chose")
        heroReads: [
            { label: qsTr("Last backup"), value: page.bkAgeValue() === "—" ? "" : page.bkAgeValue(), unit: page.bkAgeUnit(), hot: page.bkLastRun !== null && page.bkLastRun !== undefined && page.bkLastRun.ok === false, note: page.bkLastRun ? (page.bkLastRun.ok === false ? qsTr("did not finish") : qsTr("%1 %2 checked").arg(page.bkBytes(page.bkLastRun.bytes)[0]).arg(page.bkBytes(page.bkLastRun.bytes)[1])) : page.bkProbed ? qsTr("none yet") : qsTr("Reading…"), spark: page.bkRuns.length >= 2 ? page.bkRuns.slice(-12).map(function (r) { return Number(r.bytes) || 0; }) : [] },
            { label: qsTr("Places"), value: page.bkProbed ? String(page.bkTargets.length) : "", pips: Math.min(8, page.bkTargets.length), pipsOn: page._driveReady, note: !page.bkProbed ? qsTr("Reading…") : page.bkTargets.length === 0 ? qsTr("none chosen") : page._driveReady === page.bkTargets.length ? qsTr("all in reach") : qsTr("%1 in reach now").arg(page._driveReady) },
            { label: qsTr("Versions"), value: page.bkKept > 0 ? String(page.bkKept) : "", note: !page.bkProbed ? qsTr("Reading…") : page.bkKept > 0 ? qsTr("go back to any of them") : qsTr("none yet") },
            { label: qsTr("Points"), value: page.readable || page.diskRead ? String(page._snapCount) : "", note: page.readable || page.diskRead ? qsTr("restore points, on this disk") : qsTr("not readable") } ]
        heroActions: Component { Flow { spacing: 8
            SetButton { visible: page.bkTargets.length > 0; primary: page.bkLastAge < 0; text: qsTr("Back up now"); icon: "refresh"; busy: bkRunProc.running && !page.bkRunDry; busyText: qsTr("Backing up…"); onClicked: page.bkRun(false) }
            SetButton { text: qsTr("Recovery"); icon: "history"; onClicked: Bus.openSettings("recovery") }
            SetButton { text: qsTr("Storage"); icon: "disk"; onClicked: Bus.openSettings("storage") }
        } }
    }

    SetCard {
        heading: qsTr("Restore points")
        tone: page.tone
        note: qsTr("Snapshots of the system on this disk: one every hour, and a pair around every package change. They do not include your home folder and cannot survive a drive failure — use off-disk drive backups below for your files.")

        // ── the snapper fallback, only when /.snapshots cannot be read ──
        // ONE row says why the list is missing (it used to say "Snapshots could not be listed" twice)
        SetRow {
            visible: !page.diskRead && !page.readable
            icon: page.refused ? "lock" : "warn"
            title: page.refused ? qsTr("Restore points need an administrator")
                                : qsTr("Restore points could not be listed")
            sub: page.refused
                 ? qsTr("They are on this disk, but only an administrator can list them")
                 : qsTr("The snapshot tool may be missing, or this disk does not support snapshots")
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
                 ? qsTr("Newest %1").arg(page.shownSnaps[0].date)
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
                sub: page.snapKind(modelData) + " · " + modelData.date + " · #" + modelData.num
                     + (modelData.type === "post" ? qsTr(" (pair #%1)").arg(modelData.pre) : "")
                     + (modelData.important ? qsTr(" · kept longer") : "")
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
                    visible: page.undoReady && !rbApplyProc.running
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
                    visible: page.undoReady && !rbApplyProc.running && page.pairFor("rollback") !== ""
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
                busy: rbApplyProc.running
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
    property bool rbShowExcludes: false
    property var rbSnaps: []
    property string rbSnap: ""
    property string rbPath: ""          // folder being browsed inside the chosen backup
    property var rbEntries: []
    property string rbBrowseNote: ""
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
        var m = Math.max(0, Math.round((Date.now() - t) / 60000));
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
        if (rbRunProc.running)
            return;
        page.rbNoteAt = "run";
        page.rbNoteOk = true;
        page.rbNote = qsTr("Backing up · this runs at low priority, you can keep working");
        rbRunProc.running = true;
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
        if (rbRestoreProc.running || page.rbSnap === "")
            return;
        page.rbNoteAt = "restore";
        page.rbNoteOk = true;
        page.rbNote = qsTr("Restoring %1…").arg(path);
        rbRestoreProc.command = ["env", page.execPath, "nyxus-restic-backup", "restore", page.rbSnap, path,
                                 "--to", page.rbRestoreTo, "--json"];
        rbRestoreProc.running = true;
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
                page.rbExcludes = v && v.excludes ? v.excludes : [];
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
        id: rbRunProc
        running: false
        command: ["env", page.execPath, "nyxus-restic-backup", "run", "--quiet", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                page.rbSay("run", page.rbJson(this.text), qsTr("The backup stopped without saying why."));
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
        id: rbRestoreProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = page.rbJson(this.text);
                page.rbSay("restore", v, qsTr("The restore stopped without saying why."));
                if (v && v.ok && v.to)   // the tool's sentence carries the full path; say it short
                    page.rbNote = qsTr("Restored into %1 · nothing was overwritten")
                                      .arg(String(v.to).replace(Quickshell.env("HOME") || "\u0000", "~"));
            }
        }
    }
    Process {
        id: rbSetProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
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
                if (v && !v.ok)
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
    // the run's own clock is local time without a zone
    readonly property real bkLastMs: page.bkLastRun && page.bkLastRun.when ? Date.parse(String(page.bkLastRun.when)) : NaN
    readonly property var bkLastAge: {
        // minutes since the last run (re-read whenever status reloads)
        page.bkLastRun;
        return isNaN(page.bkLastMs) ? -1 : Math.max(0, Math.round((Date.now() - page.bkLastMs) / 60000));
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

    // the add-a-destination form
    property string bkNewName: ""
    property string bkNewWhere: ""
    property bool bkNewIsLabel: true

    // the restore flow: nothing is written until a dry run has been read
    property string bkRestoreSet: ""
    property var bkPreview: []
    property bool bkPreviewed: false
    property string bkPreviewLine: ""

    function bkReload() {
        if (!bkStatusProc.running)
            bkStatusProc.running = true;
    }

    function bkReloadList() {
        if (!bkListProc.running)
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
        command: ["env", page.execPath, "nyxus-backup", "status", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text).trim();
                if (raw === "") {
                    page.bkNoteAt = "target";
                    page.bkNote = qsTr("Backup status could not be read.");
                    return;
                }
                var v = null;
                try {
                    v = JSON.parse(raw);
                } catch (e) {
                    page.bkNoteAt = "target";
                    page.bkNote = qsTr("Backup status could not be read.");
                    return;
                }
                page.bkTargets = v.targets || [];
                page.bkScheduled = !!(v.schedule && v.schedule.enabled);
                page.bkActive = !!(v.schedule && v.schedule.active);
                page.bkNext = String((v.schedule && v.schedule.next) || "");
                page.bkLastRun = v.last_run || null;
                page.bkRuns = v.runs || [];
            }
        }
    }

    // ── list: what is already on the destination ─────────────────────────
    Process {
        id: bkListProc
        running: false
        command: ["env", page.execPath, "nyxus-backup", "list", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text).trim();
                if (raw === "") {
                    page.bkSets = ({});
                    page.bkSetNames = [];
                    return;
                }
                var v = null;
                try {
                    v = JSON.parse(raw);
                } catch (e) {
                    page.bkListNote = qsTr("The destination's contents could not be read.");
                    return;
                }
                if (v.error) {
                    page.bkListNote = page.bkSay(v.error);
                    page.bkSets = ({});
                    page.bkSetNames = [];
                    return;
                }
                page.bkListNote = "";
                page.bkSets = v.sets || ({});
                var names = [];
                for (var k in page.bkSets)
                    names.push(k);
                page.bkSetNames = names;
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
                page.bkNote = t.reachable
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
    property bool bkRunDry: false

    Process {
        id: bkRunProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try {
                    v = JSON.parse(String(this.text).trim());
                } catch (e) {
                    page.bkNote = qsTr("The backup produced no readable report.");
                    return;
                }
                if (v.error) {
                    page.bkNote = page.bkSay(v.error);
                    return;
                }
                var files = 0;
                var ran = v.ran || [];
                for (var i = 0; i < ran.length; ++i)
                    files += (ran[i].stats && ran[i].stats.files_transferred) || 0;
                if (ran.length === 0) {
                    var sk = v.skipped || [];
                    page.bkNote = sk.length > 0
                        ? qsTr("Nothing ran · %1: %2").arg(String(sk[0].target)).arg(String(sk[0].why))
                        : qsTr("Nothing ran · no destination was reachable.");
                } else if (v.dry_run) {
                    page.bkNote = page.plural(files, qsTr("Dry run: 1 file would be copied. Nothing was written."),
                                              qsTr("Dry run: %1 files would be copied. Nothing was written."));
                } else {
                    page.bkNote = v.ok
                        ? page.plural(files, qsTr("Backup finished: 1 file copied."), qsTr("Backup finished: %1 files copied."))
                        : qsTr("Backup had a problem. Details are in the backup log.");
                }
                page.bkReload();
                page.bkReloadList();
            }
        }
    }

    function bkRun(dry) {
        if (bkRunProc.running)
            return;
        page.bkRunDry = dry === true;
        page.bkNoteAt = "run";
        var cmd = ["env", page.execPath, "nyxus-backup", "run", "--json"];   // TRK-3435
        if (page.bkRunDry)
            cmd.push("--dry-run");
        bkRunProc.command = cmd;
        page.bkNote = page.bkRunDry ? qsTr("Working out what would copy…")
                                    : qsTr("Copying…");
        bkRunProc.running = true;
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
        id: bkRestoreProc
        running: false
        property bool dry: true
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try {
                    v = JSON.parse(String(this.text).trim());
                } catch (e) {
                    page.bkNote = qsTr("The restore produced no readable report.");
                    return;
                }
                if (v.error) {
                    page.bkNote = page.bkSay(v.error);
                    page.bkPreviewed = false;
                    return;
                }
                var files = (v.stats && v.stats.files_transferred) || 0;
                if (bkRestoreProc.dry) {
                    var lines = v.would_change || [];
                    if (v.packages !== undefined) {
                        lines = (v.missing || []).map(function (p) { return p; });
                        page.bkPreviewLine =
                            qsTr("%1 in the manifest, %2 not installed here.")
                                .arg(page.plural(v.packages, qsTr("1 package"), qsTr("%1 packages")))
                                .arg((v.missing || []).length);
                    } else {
                        page.bkPreviewLine =
                            qsTr("Would restore %1 from snapshot %2 into %3.")
                                .arg(page.plural(files, qsTr("1 file"), qsTr("%1 files")))
                                .arg(String(v.snapshot)).arg(String(v.to || ""));
                    }
                    page.bkPreview = lines.slice(0, 24);
                    page.bkPreviewed = true;
                } else {
                    page.bkPreviewed = false;
                    page.bkPreview = [];
                    page.bkNote = v.ok
                        ? qsTr("Restored %1 from snapshot %2. Log out and back in so the desktop re-reads its settings.")
                              .arg(String(v.what)).arg(String(v.snapshot))
                        : qsTr("Restore failed: %1").arg(String(v.error || ""));
                }
            }
        }
    }

    function bkRestore(setName, dry) {
        if (bkRestoreProc.running)
            return;
        page.bkRestoreSet = String(setName);
        page.bkNoteAt = "restore";
        bkRestoreProc.dry = dry === true;
        var cmd = ["env", page.execPath,   // TRK-3435
                   "nyxus-backup", "restore", String(setName), "--json"];
        if (bkRestoreProc.dry)
            cmd.push("--dry-run");
        bkRestoreProc.command = cmd;
        page.bkNote = bkRestoreProc.dry
            ? qsTr("Working out what would change…")
            : qsTr("Bringing files back…");
        bkRestoreProc.running = true;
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
        heading: qsTr("Encrypted backup")
        tone: page.tone
        // shown while the first status read is still out (an ssh backup place can take seconds to answer)
        visible: page.rbHave && (!page.rbProbed || page.rbStatus !== null)
        note: qsTr("A locked, versioned copy of your home folder on your backup drive. Only your password opens it. Old copies are kept 7 days, 4 weeks and 12 months, then tidied automatically.")

        SetRow {
            visible: !page.rbProbed
            icon: "clock"
            title: qsTr("Looking at your backup…")
            sub: qsTr("Checking the backup drive and your keyring")
        }

        SetRow {
            visible: page.rbProbed && !page.rbConfigured
            icon: "lock"
            title: qsTr("Not set up yet")
            sub: qsTr("Choose where the backup lives and set its password below")
        }

        SetRow {
            visible: page.rbConfigured
            icon: page.rbStatus && page.rbStatus.overdue ? "warn" : "shieldok"
            title: page.rbLast ? qsTr("Last backup %1").arg(page.rbAge(page.rbLast.when)) : qsTr("No backup yet")
            sub: page.rbLast
                 ? qsTr("%1 · %2 files · %3 · backup size %4")
                       .arg(page.rbWhen(page.rbLast.when))
                       .arg(String(page.rbLast.total_files || 0))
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
            sub: page.rbStatus ? String(page.rbStatus.problem || "") : ""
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
                busy: rbRunProc.running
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
                enabled: page.rbKeyOk && !rbRunProc.running
                busy: rbCheckProc.running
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
                enabled: page.rbKeyOk && !rbRunProc.running
                busy: rbVerifyProc.running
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
            sub: qsTr("%1 rules · caches, build folders, downloaded models, games, virtual machine disks").arg(page.rbExcludes.length)

            SetButton {
                text: page.rbShowExcludes ? qsTr("Hide") : qsTr("Show")
                tone: page.tone
                onClicked: page.rbShowExcludes = !page.rbShowExcludes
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
            title: rbSnapsProc.running ? qsTr("Reading the list of backups…") : qsTr("No backups to restore from yet")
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
                    text: qsTr("Restore folder")
                    tone: page.tone
                    busy: rbRestoreProc.running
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
                    enabled: !rbRestoreProc.running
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
        heading: qsTr("Off-disk backup drives")
        tone: page.tone
        visible: page.bkPresent
        note: qsTr("Plain-folder copies of your home folder, desktop settings and installed package list on a second drive, network folder, or USB stick named by its filesystem label. Readable in any file manager on any machine, including a fresh install.")

        // the empty state is a row like every other (it was a centred card with a big icon)
        SetRow {
            visible: page.bkTargets.length === 0
            icon: "usb"
            title: qsTr("No backup drive chosen yet")
            sub: qsTr("Plug in a USB drive or second disk, then add it below")
        }

        Repeater {
            model: page.bkTargets
            delegate: SetRow {
                id: tgRow
                required property var modelData
                icon: "disk"
                title: String(tgRow.modelData.name)
                sub: (tgRow.modelData.reachable ? qsTr("Ready") : qsTr("Not here")) + " · "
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
            sub: page.bkNewIsLabel ? qsTr("A USB drive is found by its label, so any port works")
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
            sub: page.bkDrives.length > 0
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
            sub: page.bkNewIsLabel ? qsTr("Filled in when you pick a drive; type it if it is not listed")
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

    SetCard {
        heading: qsTr("Restore from off-disk backup")
        tone: page.tone
        // with no backup place there is nothing to restore from (the Off-disk backup drives card says so)
        visible: page.bkPresent && page.bkTargets.length > 0 && (page.bkSetNames.length > 0 || page.bkListNote !== "")
        note: qsTr("Preview shows what would change without writing anything. Restore writes files back only after that preview and a second tap. A saved USB stick offers a restore when you plug it in.")

        SetRow {
            visible: page.bkListNote !== ""
            icon: "warn"
            title: qsTr("Backups could not be read")
            sub: page.bkListNote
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
                    page.bkPreviewed = false;
                    page.bkPreview = [];
                }
            }
        }

        SetRow {
            visible: page.bkRestoreSet !== ""
            icon: "eye"
            title: qsTr("Preview restoring %1").arg(page.bkRestoreSet)
            sub: page.bkPreviewed ? page.bkPreviewLine
                 : qsTr("Shows what would change · writes nothing")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Preview")
                    tone: page.tone
                    busy: bkRestoreProc.running && bkRestoreProc.dry
                    visible: !(bkRestoreProc.running && !bkRestoreProc.dry)
                    onClicked: page.bkRestore(page.bkRestoreSet, true)
                }
            }
        }

        Repeater {
            model: page.bkPreview
            delegate: SetRow {
                required property string modelData
                icon: "file"
                title: modelData
            }
        }

        SetRow {
            visible: page.bkRestoreSet !== ""
            icon: "dl"
            title: qsTr("Restore %1").arg(page.bkRestoreSet)
            sub: page.bkNoteAt === "restore" && page.bkNote !== "" ? page.bkNote
                 : (!page.bkPreviewed ? qsTr("Preview first · nothing is written until you have seen what would change")
                    : (page.bkPreview.length === 0 ? qsTr("Nothing would change · this computer already matches the backup")
                                                   : qsTr("Writes the files listed above back")))

            // The dry run is not advice, it is the gate: the button exists only once this window has
            // shown what would change.
            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.bkPreviewed || (bkRestoreProc.running && !bkRestoreProc.dry)
                    text: qsTr("Restore")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Restore now · writes these files back")
                    busy: bkRestoreProc.running && !bkRestoreProc.dry
                    onClicked: page.bkRestore(page.bkRestoreSet, false)
                }
            }
        }
    }

    SetCard {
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
            title: qsTr("No backup drive set up yet")
            sub: qsTr("Add a USB drive or folder in Off-disk backup drives above first")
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
                    visible: !(bkRunProc.running && !page.bkRunDry)
                    text: qsTr("Dry run")
                    tone: page.tone
                    busy: bkRunProc.running && page.bkRunDry
                    onClicked: page.bkRun(true)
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
                    visible: !(bkRunProc.running && page.bkRunDry)
                    text: qsTr("Back up")
                    tone: page.tone
                    busy: bkRunProc.running && !page.bkRunDry
                    onClicked: page.bkRun(false)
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
