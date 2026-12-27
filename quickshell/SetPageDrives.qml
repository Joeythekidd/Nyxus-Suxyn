pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Drives.   (to-do S2)
//
// Every disk and partition on the machine, open/close (mount/unmount), eject,
// and FORMAT for a removable drive — without a terminal and without a
// password dialog.
//
// Backend: settings-io.py `disks-list`, `disk-mount`, `disk-unmount`,
// `disk-eject`, `disk-format-plan`, `disk-format`. All privileged work is
// udisks2 with no-user-interaction, so polkit's normal desktop rules apply —
// removable media yes, the system disk no — and the worst a refused action
// can do is say "not allowed". It can never put up a password prompt.
//
// FORMAT IS THREE GATES, and the page is only the first of them:
//   1. this page offers Format only on drives the helper marked formatOk;
//   2. the form shows EXACTLY what will be erased (every partition, its name,
//      type, size and how much is used) and the button stays disabled until
//      the device name is typed exactly;
//   3. settings-io.py re-checks everything itself — system paths (/, /home,
//      /boot, swap), removable-only, nothing mounted, the typed name — so a
//      stale page or a hand-made call is refused just the same.
//
// DIRECTION A (Settings batch 1, 2026-11-28): one column of sections, one row pattern. The
// summary row is gone (its figures are the first section's chip); the status rows sit under a
// "Drives" label with Re-read (they were an unlabelled section); a partition's name is its label
// or its device name, no hand-made indent; a removable disk's row carries Eject only, and Format…
// is a row of its own; the format form is rows (what goes, the file system, the name, the typed
// confirmation, the erase button) instead of a tinted box of loose text and fields; the links
// to Storage and USB are "Also on this machine" (they sat under "About formatting").
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Drives")
    blurb: qsTr("Every disk in this computer. Open, close or eject a drive, or format a USB stick or SD card.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))

    property var disks: []
    // what may be shown and acted on: after a read that failed the old list is no longer known to be true (T-0243), and
    // Eject, Close and Format must not stand on it
    readonly property var known: page.failed ? [] : page.disks
    property var fsTypes: []
    property bool probed: false
    property bool failed: false
    // T-0243: after a read that failed nobody knows which disk goes by that name now. The name typed to confirm and the plan
    // it stood for go with the list, and a form that is still open asks again once the list is back.
    onFailedChanged: if (page.failed) { page.dropAsk(); page.fmtConfirm = ""; page.plan = null; }
    property bool dryRun: false
    property string busyDev: ""
    property string note: ""
    property bool noteBad: false

    // ── the format form (one disk at a time) ───────────────────────────
    property string fmtDisk: ""          // disk name the form is open on
    property string fmtPath: ""          // … and its path: a plan for any other is not taken
    property var plan: null              // disk-format-plan answer
    property string fmtWho: ""           // the very device the plan was read from (see whoIs)
    property string fmtFs: "exfat"
    property string fmtLabel: ""
    property string fmtConfirm: ""
    property bool fmtRunning: false
    property string fmtResult: ""
    property bool fmtResultBad: false

    readonly property string labelProblem: {
        var l = page.fmtLabel;
        if (l === "")
            return "";
        var max = page.fmtFs === "fat32" ? 11 : page.fmtFs === "exfat" ? 15 : 16;
        if (l.length > max)
            return qsTr("At most %1 characters for %2").arg(max).arg(page.fsName(page.fmtFs));
        if (page.fmtFs === "fat32" && /[*?.,;:\/\\|+=<>\[\]"]|[^\x20-\x7e]/.test(l))
            return qsTr("FAT32 names cannot use * ? . , ; : / \\ | + = < > [ ] \" or accents");
        if (page.fmtFs === "exfat" && /[*?\/\\|<>:"]/.test(l))
            return qsTr("exFAT names cannot use * ? / \\ | < > : \"");
        return "";
    }
    readonly property bool confirmMatches: page.plan !== null && page.plan.eligible && page.plan.disk.path === page.fmtPath
                                           && (page.fmtWho !== "" || page.plan.dryRun === true)
                                           && page.fmtConfirm === page.plan.confirmWord

    function fsName(v) {
        return v === "fat32" ? "FAT32" : v === "exfat" ? "exFAT" : "ext4";
    }

    function reload() {
        if (listProc.running)
            listProc.again = true;      // what it is about to say may be from before the drive was changed
        else
            listProc.running = true;
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
    }

    Component.onCompleted: page.reload()

    // Plugging something in or pulling it out re-reads the list. UsbWatch
    // already owns the udev stream; this page does not open a second one.
    Connections {
        target: UsbWatch
        function onDevicesChanged() { page.reload(); }
    }

    Process {
        id: listProc
        running: false
        property bool again: false
        onRunningChanged: if (!running && again) { again = false; Qt.callLater(page.reload); }
        command: ["python3", page.io, "disks-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.probed = true;
                if (!v || v.ok !== true || !Array.isArray(v.disks)) { page.failed = true; return; }
                page.failed = false;
                page.disks = v.disks || [];
                page.fsTypes = v.types || [];
                page.dryRun = !!v.dryRun;
                // the drive the form was open on is gone: close the form
                if (page.fmtDisk !== "" && !page.disks.some(d => d.path === page.fmtPath))
                    page.closeFormat();
                else if (page.fmtDisk !== "" && !page.fmtRunning)
                    page.askPlan();     // another drive may go by that name now
            }
        }
        onExited: function (code) { page.probed = true; if (code !== 0) page.failed = true; }
    }

    // mount / unmount / eject
    Process {
        id: actProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.note = qsTr("No readable answer · the list below is unchanged");
                    page.noteBad = true;
                } else if (!v.ok) {
                    page.note = String(v.error || qsTr("That did not work."));
                    page.noteBad = true;
                } else {
                    page.note = v.dryRun ? qsTr("Test mode · nothing was changed: ")
                                           + String(v.output || (v.log || []).join("  ·  "))
                                         : "";
                    page.noteBad = false;
                }
            }
        }
        onRunningChanged: {
            if (!actProc.running) {
                page.busyDev = "";
                page.reload();
            }
        }
    }

    function act(verb, dev) {
        if (actProc.running || page.fmtRunning)
            return;
        page.busyDev = dev;
        page.note = "";
        actProc.command = ["python3", page.io, verb, dev];
        actProc.running = true;
    }

    // ── what a format would erase (T-0260) ─────────────────────────────
    // Each question is a process of its own with a number, and only the answer to the last one counts: what was asked for
    // another drive, for a form that was closed, or before the list was read again, answers nobody, however late it comes.
    property int askNo: 0
    property bool planAsked: false
    property int planLimit: 30000       // the helper's own waits end well before
    property var asker: null
    // "sdb" is only a name: a drive pulled out and another one put in goes by the same. The kernel counts every arrival
    // (DISK-SEQ), so with that, the serial number and the size this line is never the same for two of them. The blanks an empty
    // column leaves at its ends are taken off here, once for the plan and for the format alike; only blanks is nobody.
    readonly property string whoIs: 'who=$(timeout 10 lsblk -dnrbo DISK-SEQ,SERIAL,WWN,MODEL,SIZE "$1" | tr "\\n" " " | sed "s/^ *//; s/ *$//"); '
    // an identity that could not be read is nobody's: two of them are not the same drive
    readonly property string sameOnly: 'if [ -z "$who" ] || [ -z "$2" ] || [ "$who" != "$2" ]; then echo \'{"ok":false,"changed":true}\'; exit 0; fi; shift 2; exec python3 "$@"'
    Component {
        id: planAsk
        Process {
            id: ask
            required property int no
            required property string path
            running: true
            // who it is comes first: were it changed while the plan is read, the format would find another one there and refuse
            command: ["sh", "-c", page.whoIs + 'printf "%s\\n" "$who"; exec python3 "$2" disk-format-plan "$1"', "sh", ask.path, page.io]
            stdout: StdioCollector { onStreamFinished: page.takePlan(ask.no, ask.path, String(this.text)) }
            onExited: ask.destroy(1000)
        }
    }
    Timer {
        id: planClock
        interval: page.planLimit
        onTriggered: { page.dropAsk(); page.setPlan(page.noPlan(qsTr("Reading what is on it took too long · close this and try again")), ""); }
    }

    function dropAsk() {
        page.askNo++;
        page.planAsked = false;
        planClock.stop();
        if (page.asker && page.asker.running)
            page.asker.signal(9);
        page.asker = null;
    }

    function askPlan() {
        page.dropAsk();
        page.planAsked = true;
        planClock.restart();
        page.asker = planAsk.createObject(page, { no: page.askNo, path: page.fmtPath });
    }

    function noPlan(why) {
        return { ok: false, eligible: false, erase: [], confirmWord: "", reasons: [why] };
    }

    function takePlan(no, path, text) {
        if (no !== page.askNo || path !== page.fmtPath)
            return;
        page.planAsked = false;
        planClock.stop();
        var cut = text.indexOf("\n"), who = text.slice(0, Math.max(0, cut)), v = null;
        try { v = JSON.parse(text.slice(cut + 1)); } catch (e) { v = null; }
        if (!v || v.ok && (!v.disk || v.disk.path !== path))
            v = page.noPlan(qsTr("No readable answer"));
        else if (!v.ok)
            v = page.noPlan(String(v.error || ""));
        else if (v.eligible && who === "" && !v.dryRun)
            v = page.noPlan(qsTr("It could not be read which drive this is"));
        page.setPlan(v, who);
    }

    // the name typed to confirm stands for one drive: it stays only while the same one answers
    function setPlan(v, who) {
        var was = page.plan;
        if (!was || !was.eligible || !v.eligible || who !== page.fmtWho || JSON.stringify(was.disk) !== JSON.stringify(v.disk))
            page.fmtConfirm = "";
        if (who !== "" && page.fmtWho !== "" && who !== page.fmtWho) {
            page.fmtLabel = "";
            if (!page.fmtResultBad)
                page.fmtResult = "";    // "Formatted" was said of the one before
        }
        if (who !== "")
            page.fmtWho = who;
        page.plan = v;
    }

    function openFormat(disk) {
        if (page.fmtRunning)
            return;
        page.fmtDisk = disk.name;
        page.fmtPath = disk.path;
        page.fmtWho = "";
        page.plan = null;
        page.fmtFs = "exfat";
        page.fmtLabel = "";
        page.fmtConfirm = "";
        page.fmtResult = "";
        page.askPlan();
    }

    function closeFormat() {
        page.dropAsk();
        page.fmtDisk = "";
        page.fmtPath = "";
        page.fmtWho = "";
        page.plan = null;
        page.fmtConfirm = "";
    }

    Process {
        id: fmtProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v) {
                    page.fmtResult = qsTr("The formatting tool gave no readable answer.");
                    page.fmtResultBad = true;
                } else if (v.changed) {
                    page.fmtResult = qsTr("Nothing was erased: it is not certain that this is still the same drive. Look again at what is on it.");
                    page.fmtResultBad = true;
                } else if (!v.ok) {
                    page.fmtResult = (v.refused ? qsTr("Refused: ") : qsTr("Not formatted: "))
                                     + String(v.error || "");
                    page.fmtResultBad = true;
                } else {
                    page.fmtResult = v.dryRun
                        ? qsTr("Test mode · nothing was erased. It would run: ") + (v.log || []).join("  ·  ")
                        : (v.image ? qsTr("Formatted the disk image (%1).").arg(page.fsName(page.fmtFs))
                                   : String(v.result || qsTr("Formatted.")));
                    page.fmtResultBad = false;
                    page.fmtConfirm = "";
                    page.fmtWho = "";   // the plan was of what is gone now: it is read anew before anything can be confirmed again
                    page.plan = null;
                }
            }
        }
        onRunningChanged: {
            page.fmtRunning = fmtProc.running;
            if (!fmtProc.running)
                page.reload();
        }
    }

    function runFormat() {
        if (!page.confirmMatches || page.planAsked || page.labelProblem !== "" || fmtProc.running)
            return;
        page.fmtResult = "";
        // the last look at who it is and the format are one process: nothing waits between them
        var job = [page.io, "disk-format", page.fmtPath, page.fmtFs, page.fmtLabel, page.fmtConfirm];
        // test mode, where the helper only says what it would do, may have a disk nobody can name
        fmtProc.command = page.fmtWho === "" && page.plan.dryRun === true ? ["python3"].concat(job)
                        : ["sh", "-c", page.whoIs + page.sameOnly, "sh", page.fmtPath, page.fmtWho].concat(job);
        fmtProc.running = true;
    }

    // ══ STATUS ═════════════════════════════════════════════════════════
    readonly property int mountedCount: {
        var n = 0;
        for (var i = 0; i < page.disks.length; ++i) {
            var ps = page.disks[i].parts || [];
            for (var j = 0; j < ps.length; ++j)
                if (ps[j].mounted)
                    ++n;
        }
        return n;
    }
    readonly property int removableCount: {
        var n = 0;
        for (var i = 0; i < page.disks.length; ++i)
            if (page.disks[i].removable && !page.disks[i].system)
                ++n;
        return n;
    }

    // T-0243: how full each disk is, from what its open partitions report (`used` of `size`, lsblk's FSUSED). A disk with
    // nothing open says nothing about itself, so it gets no figure. The one this computer runs from comes first.
    readonly property var fills: page.known.map(function (d) {
        var used = 0, size = 0, open = 0;
        (d.parts || []).forEach(function (p) { if (p.mounted && Number(p.used) > 0 && Number(p.size) > 0) { used += Number(p.used); size += Number(p.size); open++; } });
        return { name: d.model !== "" ? d.model : d.name, system: d.system === true, used: used, size: size, open: open, frac: size > 0 ? Math.min(1, used / size) : -1 };
    }).filter(function (f) { return f.frac >= 0; })
    readonly property real leadFrac: page.fills.length > 0 ? page.fills[0].frac : -1
    function human(n) {
        var u = ["B", "KB", "MB", "GB", "TB", "PB"], i = 0;       // the helper's own way of saying a size (thousands)
        while (n >= 1000 && i < u.length - 1) { n /= 1000; i++; }
        return (i === 0 || n >= 100 ? Math.round(n) : n.toFixed(1)) + " " + u[i];
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            // the drawing's level is the fullness of the first disk that says how full it is; with none, a drawing without a level
            art: page.leadFrac >= 0 ? "disk" : "drives"; artState: ({ v: Math.max(0, page.leadFrac) })
            title: !page.probed ? qsTr("Reading the drives") : page.failed ? qsTr("Drives cannot be read") : page.disks.length === 0 ? qsTr("No drive was listed") : page.disks.length === 1 ? qsTr("1 drive") : qsTr("%1 drives").arg(page.disks.length)
            status: !page.probed ? qsTr("Reading") : page.failed ? qsTr("No answer") : page.dryRun ? qsTr("Test mode") : page.disks.length === 0 ? qsTr("Nothing to show") : page.removableCount > 0 ? qsTr("%1 can come out").arg(page.removableCount) : qsTr("All built in")
            statusTone: !page.probed ? "dim" : page.failed ? "hot" : "ok"
            sub: page.failed ? qsTr("The disk list did not answer. Nothing was changed.") : !page.probed ? qsTr("Asking which disks there are") : page.dryRun ? qsTr("Open, eject and format are only described, never run") : qsTr("The list follows plugging in and pulling out by itself")
            problem: page.noteBad ? page.note : ""
            note: page.noteBad ? "" : page.note !== "" ? page.note : page.failed ? page.fmtResult : ""       // (a format's result: its form went with the list)
            reads: !page.probed || page.failed ? [] : page.fills.slice(0, 2).map(function (f) {
                return { label: f.system ? qsTr("This system") : f.name, value: String(Math.round(f.frac * 100)), unit: "%", frac: f.frac, usage: true, hot: f.frac >= 0.95, hotText: qsTr("FULL"),
                         note: qsTr("%1 of %2 used").arg(page.human(f.used)).arg(page.human(f.size)) };
            }).concat([
                { label: qsTr("Drives"), value: String(page.disks.length), note: page.disks.map(function (d) { return d.sizeText; }).join(" + ") },
                { label: qsTr("Open"), value: String(page.mountedCount), note: page.mountedCount === 1 ? qsTr("partition in use") : qsTr("partitions in use") },
                { label: qsTr("Removable"), value: String(page.removableCount), note: page.removableCount === 0 ? qsTr("nothing plugged in") : qsTr("eject before pulling it out") } ])
            SetButton { text: qsTr("Read again"); icon: "refresh"; busy: listProc.running; busyText: qsTr("Reading…"); onClicked: page.reload() }
            SetButton { text: qsTr("Storage"); icon: "disk"; onClicked: Bus.openSettings("storage") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Drives")
            summary: !page.probed ? qsTr("Reading") : page.failed ? "" : page.dryRun ? qsTr("Test mode")
                   : (page.disks.length === 1 ? qsTr("1 disk") : qsTr("%1 disks").arg(page.disks.length))
            summaryTone: page.dryRun ? "warn" : "dim"
            tone: page.tone
            bare: true

            SetRow {
                visible: !page.probed
                icon: "disk"
                title: qsTr("Reading the drives…")
            }
            SetRow {
                visible: page.failed
                icon: "warn"
                title: qsTr("Could not read the drives")
                sub: qsTr("The disk list did not answer · nothing was changed")
            }
            SetRow {
                visible: page.dryRun
                icon: "code"
                title: qsTr("Test mode")
                sub: qsTr("Open, eject and format are only described, never run")
            }
            // also after a failed read: trying again is the one thing to do then
            SetRow {
                visible: page.probed
                icon: "refresh"
                title: qsTr("Re-read the drives")
                sub: page.failed ? qsTr("Try reading the list again")
                     : page.mountedCount === 1 ? qsTr("1 open · the list also follows plugging in and pulling out")
                     : qsTr("%1 open · the list also follows plugging in and pulling out").arg(page.mountedCount)
                SetButton {
                    text: qsTr("Refresh")
                    tone: page.tone
                    busy: listProc.running
                    busyText: qsTr("Reading…")
                    onClicked: page.reload()
                }
            }
            SetBanner {
                visible: page.note !== "" && page.noteBad
                text: page.note
            }
            SetRow {
                visible: page.note !== "" && !page.noteBad
                icon: "check"
                title: qsTr("Done")
                sub: page.note
            }
        } }

    // ══ ONE SECTION PER DISK ═══════════════════════════════════════════
    // T-0243: no list yet, or none that can be believed: the section says so in the place where the disks stand
    SetCard {
        visible: Theme.mxBleed && (!page.probed || page.failed || page.disks.length === 0)
        heading: qsTr("Disks")
        tone: page.tone
        SetRow {
            icon: "disk"
            title: !page.probed ? qsTr("Reading the drives…") : page.failed ? qsTr("Could not read the drives") : qsTr("No drive was listed")
            sub: !page.probed ? "" : page.failed ? qsTr("What is plugged in and what is open is not known just now, so nothing can be opened, ejected or formatted here") : qsTr("The computer answered with an empty list")
            Loader {
                active: page.probed; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: listProc.running; onClicked: page.reload() }
            }
        }
    }
    Repeater {
        model: page.known

        delegate: SetCard {
            id: diskCard
            required property var modelData
            readonly property var d: modelData
            readonly property bool formOpen: page.fmtDisk === diskCard.d.name

            heading: diskCard.d.model !== "" ? diskCard.d.model : diskCard.d.name
            summary: diskCard.d.system ? qsTr("System disk") : diskCard.d.removable ? qsTr("Removable") : qsTr("Built in")
            summaryTone: "dim"
            tone: page.tone
            bare: true
            note: diskCard.d.system
                  ? qsTr("This computer runs from this disk (%1) · it cannot be formatted or ejected here")
                    .arg(diskCard.d.systemWhy.join(", "))
                  : (!diskCard.d.removable ? qsTr("A built-in disk · partitions can be opened and closed, but only removable drives can be formatted")
                                  : "")

            Loader { Layout.fillWidth: true; active: Theme.mxBleed && diskCard.d.parts.length > 0; visible: active; sourceComponent: SetPartBar { parts: diskCard.d.parts; size: Number(diskCard.d.size || 0) } }
            SetRow {
                icon: diskCard.d.system ? "disk" : diskCard.d.removable ? "usb" : "disk"
                title: diskCard.d.name + (diskCard.d.tran !== "" ? " · " + diskCard.d.tran.toUpperCase() : "")
                sub: {
                    var bits = [diskCard.d.sizeText];
                    if (diskCard.d.parts.length === 1 && diskCard.d.parts[0].name === diskCard.d.name)
                        bits.push(qsTr("one filesystem, no partition table"));
                    else
                        bits.push(diskCard.d.parts.length === 1 ? qsTr("1 partition")
                                                       : qsTr("%1 partitions").arg(diskCard.d.parts.length));
                    if (diskCard.d.ro)
                        bits.push(qsTr("read-only"));
                    return bits.join(" · ");
                }

                SetButton {
                    visible: diskCard.d.removable && !diskCard.d.system
                    width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                    text: qsTr("Eject")
                    icon: "eject"
                    danger: true
                    confirmText: qsTr("Close and power off %1").arg(diskCard.d.name)
                    busy: page.busyDev === diskCard.d.path
                    enabled: !page.fmtRunning
                    onClicked: page.act("disk-eject", diskCard.d.path)
                }
            }

            // partitions
            Repeater {
                model: diskCard.d.parts
                delegate: SetRow {
                    id: partRow
                    required property var modelData
                    readonly property var p: modelData
                    readonly property bool openable: !partRow.p.system && partRow.p.fstype !== ""
                                                     && partRow.p.fstype !== "swap" && partRow.p.fstype !== "crypto_LUKS"
                    icon: partRow.p.fstype === "crypto_LUKS" ? "lock" : partRow.p.fstype === "swap" ? "layers" : "folder"
                    title: partRow.p.label !== "" ? partRow.p.label : partRow.p.name
                    sub: {
                        var bits = [];
                        if (partRow.p.label !== "") bits.push(partRow.p.name);
                        bits.push(partRow.p.fstype !== "" ? partRow.p.fstype : qsTr("no filesystem"));
                        bits.push(partRow.p.sizeText);
                        if (partRow.p.usedText !== "")
                            bits.push(qsTr("%1 used").arg(partRow.p.usedText));
                        bits.push(partRow.p.mounted ? qsTr("open at %1").arg(partRow.p.mounts.join(", "))
                                                    : qsTr("not open"));
                        return bits.join(" · ");
                    }

                    SetButton {
                        visible: partRow.openable
                        width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                        text: partRow.p.mounted ? qsTr("Close") : qsTr("Open")
                        icon: partRow.p.mounted ? "eject" : "folder"
                        tone: page.tone
                        busy: page.busyDev === partRow.p.path
                        enabled: !page.fmtRunning
                        onClicked: page.act(partRow.p.mounted ? "disk-unmount" : "disk-mount", partRow.p.path)
                    }
                }
            }

            SetRow {
                visible: diskCard.d.parts.length === 0
                icon: "disk"
                title: qsTr("No partitions")
                sub: qsTr("Empty, or not readable as a disk")
            }

            // a removable drive: Format… is its own row, or the reason it cannot be formatted now
            SetRow {
                visible: diskCard.d.removable && !diskCard.d.system && diskCard.d.formatOk && !diskCard.formOpen
                icon: "trash"
                title: qsTr("Format this drive")
                sub: qsTr("Erases everything on it · it shows you what first")
                SetButton {
                    text: qsTr("Format…")
                    tone: page.tone
                    enabled: !page.fmtRunning && !actProc.running
                    onClicked: page.openFormat(diskCard.d)
                }
            }
            SetRow {
                visible: diskCard.d.removable && !diskCard.d.system && !diskCard.d.formatOk
                icon: "warn"
                title: qsTr("Can't format this drive now")
                sub: diskCard.d.formatWhy.join(" · ")
            }

            // ── the format form, as rows, under the drive it erases ───────
            SetRow {
                visible: diskCard.formOpen
                icon: "warn"
                title: page.fmtResult !== "" && !page.fmtResultBad ? qsTr("Formatted")
                     : page.plan === null ? qsTr("Checking %1…").arg(diskCard.d.name)
                     : page.plan.eligible ? qsTr("Format %1").arg(diskCard.d.name)
                     : qsTr("%1 cannot be formatted").arg(diskCard.d.name)
                sub: page.fmtResult !== "" && !page.fmtResultBad ? page.fmtResult
                   : page.plan === null ? qsTr("Reading what is on it")
                   : page.plan.eligible ? qsTr("This erases all of %1 (%2, %3)").arg(page.plan.disk.name).arg(page.plan.disk.model).arg(page.plan.disk.sizeText)
                   : page.plan.reasons.join(" · ")
                SetButton {
                    text: page.fmtResult !== "" && !page.fmtResultBad ? qsTr("Close") : qsTr("Cancel")
                    tone: page.tone
                    enabled: !page.fmtRunning
                    onClicked: page.closeFormat()
                }
            }
            Repeater {
                model: diskCard.formOpen && page.plan !== null && page.plan.eligible ? page.plan.erase : []
                delegate: SetRow {
                    required property var modelData
                    icon: "trash"
                    title: String(modelData.text || "")
                    sub: qsTr("Erased")
                }
            }
            SetRow {
                visible: diskCard.formOpen && page.plan !== null && page.plan.eligible && page.plan.erase.length === 0
                icon: "trash"
                title: qsTr("No partitions")
                sub: qsTr("The drive looks empty")
            }
            SetRow {
                visible: diskCard.formOpen && page.plan !== null && page.plan.eligible
                icon: "disk"
                title: qsTr("Format as")
                sub: page.fmtFs === "fat32" ? qsTr("Older devices · files up to 4 GB")
                   : page.fmtFs === "ext4" ? qsTr("Linux only") : qsTr("Windows, macOS, Linux, cameras")
                SetChoice {
                    options: [
                        { value: "exfat", label: "exFAT", sub: qsTr("Windows, macOS, Linux, cameras") },
                        { value: "fat32", label: "FAT32", sub: qsTr("Older devices · files up to 4 GB") },
                        { value: "ext4", label: "ext4", sub: qsTr("Linux only") }
                    ]
                    value: page.fmtFs
                    tone: page.tone
                    enabled: !page.fmtRunning
                    onChosen: function (v) { page.fmtFs = v; }
                }
            }
            SetRow {
                visible: diskCard.formOpen && page.plan !== null && page.plan.eligible
                icon: "pen"
                title: qsTr("New name")
                sub: page.labelProblem !== "" ? page.labelProblem : qsTr("Optional · the name the drive shows")
                SetField {
                    width: 200
                    placeholder: qsTr("e.g. USB STICK")
                    text: page.fmtLabel
                    invalid: page.labelProblem !== ""
                    maximumLength: 16
                    onEdited: function (t) { page.fmtLabel = t; }
                }
            }
            SetRow {
                visible: diskCard.formOpen && page.plan !== null && page.plan.eligible
                icon: "key"
                title: qsTr("Type %1 to confirm").arg(page.plan !== null ? page.plan.confirmWord : "")
                sub: page.fmtConfirm !== "" && !page.confirmMatches ? qsTr("That is not the name · check it and try again")
                                                                   : qsTr("The device name, exactly as shown")
                SetField {
                    width: 200
                    placeholder: page.plan !== null ? page.plan.confirmWord : ""
                    text: page.fmtConfirm
                    invalid: page.fmtConfirm !== "" && !page.confirmMatches
                    onEdited: function (t) { page.fmtConfirm = t; }
                    onAccepted: page.runFormat()
                }
            }
            SetRow {
                visible: diskCard.formOpen && page.plan !== null && page.plan.eligible
                icon: "trash"
                title: qsTr("Erase and format %1").arg(diskCard.d.name)
                sub: page.planAsked ? qsTr("Reading what is on it")
                   : !page.confirmMatches ? qsTr("Type the name above first")
                   : page.labelProblem !== "" ? qsTr("Fix the new name first")
                   : qsTr("Cannot be undone")
                SetButton {
                    visible: page.confirmMatches && !page.planAsked && page.labelProblem === ""
                    width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                    text: qsTr("Erase")
                    icon: "trash"
                    danger: true
                    confirmText: qsTr("Erase %1 now").arg(diskCard.d.name)
                    busy: page.fmtRunning
                    busyText: qsTr("Formatting…")
                    onClicked: page.runFormat()
                }
            }
            SetBanner {
                visible: diskCard.formOpen && page.fmtResult !== "" && page.fmtResultBad
                text: page.fmtResult
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Only removable drives can be formatted here: USB sticks, SD cards and external drives. ")
              + qsTr("A disk this computer runs from is always refused, and so is a built-in disk. ")
              + qsTr("Close everything on the drive first. The drive gets one partition, and you type its name to confirm. Formatting cannot be undone.")

        SetRow {
            icon: "disk"
            title: qsTr("Storage")
            sub: qsTr("Free space, what is using it and the bin")
            navigates: true
            onActivated: Bus.openSettings("storage")
        }
        SetRow {
            icon: "usb"
            title: qsTr("USB & removable devices")
            sub: qsTr("What happens when you plug something in")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
    }
}
