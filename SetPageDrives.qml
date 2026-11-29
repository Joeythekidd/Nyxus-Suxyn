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
    property var fsTypes: []
    property bool probed: false
    property bool failed: false
    property bool dryRun: false
    property string busyDev: ""
    property string note: ""
    property bool noteBad: false

    // ── the format form (one disk at a time) ───────────────────────────
    property string fmtDisk: ""          // disk name the form is open on
    property var plan: null              // disk-format-plan answer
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
    readonly property bool confirmMatches: page.plan !== null && page.plan.eligible
                                           && page.fmtConfirm === page.plan.confirmWord

    function fsName(v) {
        return v === "fat32" ? "FAT32" : v === "exfat" ? "exFAT" : "ext4";
    }

    function reload() {
        if (!listProc.running)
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
        command: ["python3", page.io, "disks-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.probed = true;
                if (!v || !v.ok) { page.failed = true; return; }
                page.failed = false;
                page.disks = v.disks || [];
                page.fsTypes = v.types || [];
                page.dryRun = !!v.dryRun;
                // the drive the form was open on is gone: close the form
                if (page.fmtDisk !== "" && !page.disks.some(d => d.name === page.fmtDisk))
                    page.closeFormat();
            }
        }
        onExited: function (code) { if (code !== 0) page.failed = true; }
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

    Process {
        id: planProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.plan = v && v.ok ? v
                          : { ok: false, eligible: false, erase: [], confirmWord: "",
                              reasons: [v ? String(v.error || "") : qsTr("No readable answer")] };
            }
        }
    }

    function openFormat(disk) {
        page.fmtDisk = disk.name;
        page.plan = null;
        page.fmtFs = "exfat";
        page.fmtLabel = "";
        page.fmtConfirm = "";
        page.fmtResult = "";
        planProc.command = ["python3", page.io, "disk-format-plan", disk.path];
        planProc.running = true;
    }

    function closeFormat() {
        page.fmtDisk = "";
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
        if (!page.confirmMatches || page.labelProblem !== "" || fmtProc.running)
            return;
        page.fmtResult = "";
        fmtProc.command = ["python3", page.io, "disk-format", page.plan.disk.path,
                           page.fmtFs, page.fmtLabel, page.fmtConfirm];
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

    SetInstGeneric {
        label: qsTr("Drives")
        status: !page.probed ? qsTr("Reading") : page.failed ? qsTr("Unreadable") : page.dryRun ? qsTr("Test mode") : qsTr("Ready")
        level: !page.probed ? -1 : page.failed ? 1 : 0
        live: qsTr("disks")
        readouts: [
            { label: qsTr("Disks"), value: page.probed && !page.failed ? String(page.disks.length) : "—" },
            { label: qsTr("Mounted"), value: page.probed && !page.failed ? String(page.mountedCount) : "—" },
            { label: qsTr("Ejectable"), value: page.probed && !page.failed ? String(page.removableCount) : "—" }
        ]
    }

    SetCard {
        visible: page.dryRun || page.failed || page.note !== "" || !page.probed
        tone: page.tone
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
        SetRow {
            visible: page.note !== ""
            icon: page.noteBad ? "warn" : "info"
            title: page.noteBad ? qsTr("That did not happen") : qsTr("Done")
            sub: page.note
        }
    }

    // ══ ONE CARD PER DISK ══════════════════════════════════════════════
    Repeater {
        model: page.disks

        delegate: SetCard {
            id: diskCard
            required property var modelData
            readonly property var d: modelData
            readonly property bool formOpen: page.fmtDisk === d.name

            heading: d.model
            tone: page.tone
            note: d.system
                  ? qsTr("This computer runs from this disk (%1) · it cannot be formatted or ejected here")
                    .arg(d.systemWhy.join(", "))
                  : (!d.removable ? qsTr("A built-in disk · partitions can be opened and closed, but only removable drives can be formatted")
                                  : "")

            SetRow {
                icon: d.system ? "" : d.removable ? "" : "disk"
                title: d.name + (d.tran !== "" ? "  ·  " + d.tran.toUpperCase() : "")
                sub: {
                    var bits = [];
                    bits.push(d.system ? qsTr("System disk") : d.removable ? qsTr("Removable") : qsTr("Built in"));
                    if (d.parts.length === 1 && d.parts[0].name === d.name)
                        bits.push(qsTr("one filesystem, no partition table"));
                    else
                        bits.push(d.parts.length === 1 ? qsTr("1 partition")
                                                       : qsTr("%1 partitions").arg(d.parts.length));
                    if (d.ro)
                        bits.push(qsTr("read-only"));
                    return bits.join(" · ");
                }
                valueText: d.sizeText

                RowLayout {
                    spacing: Theme.s4
                    visible: d.removable && !d.system

                    SetButton {
                        visible: d.formatOk && !diskCard.formOpen
                        text: qsTr("Format…")
                        icon: "trash"
                        tone: page.tone
                        enabled: !page.fmtRunning && !actProc.running
                        onClicked: page.openFormat(diskCard.d)
                    }
                    SetButton {
                        text: qsTr("Eject")
                        icon: "eject"
                        danger: true
                        confirmText: qsTr("Close and power off %1").arg(diskCard.d.name)
                        busy: page.busyDev === diskCard.d.path
                        enabled: !page.fmtRunning
                        onClicked: page.act("disk-eject", diskCard.d.path)
                    }
                }
            }

            // partitions
            Repeater {
                model: diskCard.d.parts
                delegate: SetRow {
                    id: partRow
                    required property var modelData
                    readonly property var p: modelData
                    icon: p.system ? "" : p.mounted ? "folder" : "folder"
                    title: "   " + p.name + (p.label !== "" ? "  “" + p.label + "”" : "")
                    sub: {
                        var bits = [p.fstype !== "" ? p.fstype : qsTr("no filesystem")];
                        if (p.usedText !== "")
                            bits.push(qsTr("%1 used").arg(p.usedText));
                        bits.push(p.mounted ? qsTr("open at %1").arg(p.mounts.join(", "))
                                            : qsTr("not open"));
                        return bits.join(" · ");
                    }
                    valueText: p.sizeText

                    SetButton {
                        visible: !partRow.p.system && partRow.p.fstype !== ""
                                 && partRow.p.fstype !== "swap" && partRow.p.fstype !== "crypto_LUKS"
                        text: partRow.p.mounted ? qsTr("Close") : qsTr("Open")
                        icon: partRow.p.mounted ? "eye" : "folder"
                        tone: page.tone
                        busy: page.busyDev === partRow.p.path
                        enabled: !page.fmtRunning
                        onClicked: page.act(partRow.p.mounted ? "disk-unmount" : "disk-mount", partRow.p.path)
                    }
                }
            }

            SetRow {
                visible: diskCard.d.parts.length === 0
                title: qsTr("No partitions")
                sub: qsTr("Empty, or not readable as a disk")
            }

            // why this drive cannot be formatted (removable ones only — the
            // card note already says it for built-in and system disks)
            SetRow {
                visible: diskCard.d.removable && !diskCard.d.system && !diskCard.d.formatOk
                icon: "warn"
                title: qsTr("Can't format this drive now")
                sub: diskCard.d.formatWhy.join(" · ")
            }

            // ── the format form, inline under the drive it erases ──────
            Item {
                visible: diskCard.formOpen
                Layout.fillWidth: true
                implicitHeight: form.implicitHeight + 2 * Theme.s6

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: Theme.s4
                    radius: Theme.r1
                    color: Theme.soften(Qt.color(Theme.paintLayers.magma[5]), Theme.aFaint)
                    border.width: Theme.hair
                    border.color: Theme.soften(Qt.color(Theme.paintLayers.magma[5]), Theme.aBorder)
                }

                ColumnLayout {
                    id: form
                    x: Theme.s6
                    y: Theme.s6
                    width: parent.width - 2 * Theme.s6
                    spacing: Theme.s4

                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: page.plan === null ? qsTr("Checking %1…").arg(diskCard.d.name)
                              : page.plan.eligible ? qsTr("Format %1 · this erases everything on it").arg(diskCard.d.name)
                              : qsTr("%1 cannot be formatted").arg(diskCard.d.name)
                        color: page.plan !== null && page.plan.eligible ? Theme.paintLayers.magma[0] : Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        font.weight: Font.DemiBold
                        wrapMode: Text.WordWrap
                    }

                    // refusals
                    Repeater {
                        model: page.plan !== null && !page.plan.eligible ? page.plan.reasons : []
                        delegate: Text {
                            renderType: Theme.textCrisp
                            required property var modelData
                            Layout.fillWidth: true
                            text: "• " + modelData
                            color: Theme.warn
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            wrapMode: Text.WordWrap
                        }
                    }

                    // exactly what goes
                    Text {
                        renderType: Theme.textCrisp
                        visible: page.plan !== null && page.plan.eligible
                        Layout.fillWidth: true
                        text: page.plan === null ? ""
                              : qsTr("This will erase all of %1 (%2, %3):")
                                .arg(page.plan.disk.name).arg(page.plan.disk.model).arg(page.plan.disk.sizeText)
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: page.plan !== null && page.plan.eligible ? page.plan.erase : []
                        delegate: Text {
                            renderType: Theme.textCrisp
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.s4
                            text: "• " + modelData.text
                            color: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            wrapMode: Text.WordWrap
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: page.plan !== null && page.plan.eligible && page.plan.erase.length === 0
                        Layout.leftMargin: Theme.s4
                        text: qsTr("• no partitions · the drive looks empty")
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                    }

                    GridLayout {
                        visible: page.plan !== null && page.plan.eligible
                        Layout.fillWidth: true
                        Layout.topMargin: Theme.s4
                        columns: 2
                        columnSpacing: Theme.s6
                        rowSpacing: Theme.s4

                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("Format as")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                        }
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

                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("New name")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            SetField {
                                Layout.maximumWidth: 320
                                placeholder: qsTr("Optional, e.g. USB STICK")
                                text: page.fmtLabel
                                invalid: page.labelProblem !== ""
                                maximumLength: 16
                                onEdited: function (t) { page.fmtLabel = t; }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                visible: page.labelProblem !== ""
                                text: page.labelProblem
                                color: Theme.warn
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }

                        Text {
                            renderType: Theme.textCrisp
                            text: qsTr("Type %1").arg(page.plan !== null ? page.plan.confirmWord : "")
                            color: Theme.paintLayers.magma[0]
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            font.weight: Font.DemiBold
                        }
                        SetField {
                            Layout.maximumWidth: 320
                            placeholder: qsTr("Type the device name to confirm")
                            text: page.fmtConfirm
                            invalid: page.fmtConfirm !== "" && !page.confirmMatches
                            onEdited: function (t) { page.fmtConfirm = t; }
                            onAccepted: page.runFormat()
                        }
                    }

                    RowLayout {
                        Layout.topMargin: Theme.s4
                        spacing: Theme.s4

                        SetButton {
                            visible: page.plan !== null && page.plan.eligible
                            text: page.confirmMatches ? qsTr("Erase and format %1").arg(diskCard.d.name)
                                                      : qsTr("Type the name to enable")
                            icon: "trash"
                            danger: true
                            confirmText: qsTr("Erase %1 now").arg(diskCard.d.name)
                            enabled: page.confirmMatches && page.labelProblem === ""
                            busy: page.fmtRunning
                            busyText: qsTr("Formatting…")
                            onClicked: page.runFormat()
                        }
                        SetButton {
                            text: qsTr("Cancel")
                            tone: page.tone
                            enabled: !page.fmtRunning
                            onClicked: page.closeFormat()
                        }
                        Item { Layout.fillWidth: true }
                    }

                    Text {
                        renderType: Theme.textCrisp
                        visible: page.fmtResult !== ""
                        Layout.fillWidth: true
                        text: page.fmtResult
                        color: page.fmtResultBad ? Theme.warn : Theme.ok
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("About formatting")
        tone: page.tone
        note: qsTr("Only removable drives can be formatted here: USB sticks, SD cards and external drives. ")
              + qsTr("A disk this computer runs from is always refused, and so is a built-in disk. ")
              + qsTr("Close everything on the drive first. The drive gets one partition, and you type its name to confirm. Formatting cannot be undone.")

        SetRow {
            icon: "refresh"
            title: qsTr("Re-read the drives")
            sub: qsTr("The list also follows plugging in and pulling out")
            SetButton {
                text: qsTr("Refresh")
                tone: page.tone
                busy: listProc.running
                busyText: qsTr("Reading…")
                onClicked: page.reload()
            }
        }
        SetRow {
            title: qsTr("Storage")
            sub: qsTr("Free space, what is using it and the bin")
            navigates: true
            onActivated: Bus.openSettings("storage")
        }
        SetRow {
            title: qsTr("USB & removable devices")
            sub: qsTr("What happens when you plug something in")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
    }
}
