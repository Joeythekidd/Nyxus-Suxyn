pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ USB & removable devices.   MODULE 3.
//
// The surface for `UsbWatch.qml`. The watcher owns the device list, the udev
// stream and the udisks2 actions; this page shows them and switches the two
// behaviours on and off. That split is deliberate — read the header of
// `UsbWatch.qml` for why the watch cannot live in a page.
//
// Backend: udev (`udevadm monitor`) for the events, `lsblk -J` for what is
// there, `udisksctl` for mount / unmount / power-off. No sudo anywhere: udisks2
// is a system daemon that does the privileged part behind polkit, which is the
// whole reason a desktop can offer this without asking for a password.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("USB & removable devices")
    blurb: qsTr("What's plugged in, and what happens when you connect something.")

    // Ask for a fresh read when the page opens. The watcher is event-driven, so
    // its list is already current — this is for the case where it was started
    // with both features off and has never had an event to react to.
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: page.lookAgain()

    Component.onCompleted: page.lookAgain()
    function lookAgain() { page.nowMs = Date.now(); UsbWatch.refresh(); page.gearReload(); page.fillReload(); }

    // ── CAN THE LIST BE BELIEVED? (T-0243) ───────────────────────────────────────────────────────────────────
    // The watcher keeps its last list when a read fails and tells nobody, so a dead lsblk left "Looking…" here for ever,
    // or an old list with its Eject buttons. The page asks the same question itself, at the same moments, and gets two
    // things for it: whether the computer answers at all, and how full each open drive is.
    // "" not read yet | "ok" | "bad"
    property string listState: ""
    readonly property bool listKnown: page.listState !== "bad" && UsbWatch.scanned
    property var fills: ({})                   // path -> { used, size } in bytes, only for a file system that is open
    function fillReload() { if (!fillProc.running) fillProc.running = true; }
    Process {
        id: fillProc
        running: false
        command: ["lsblk", "-J", "-b", "-o", "PATH,FSSIZE,FSUSED"]
        stdout: StdioCollector { id: fillOut }
        onExited: function (code) {
            var j = null, at = {};
            try { j = JSON.parse(String(fillOut.text)); } catch (e) { j = null; }
            function visit(d) {
                if (Number(d.fssize) > 0 && d.fsused !== null && d.fsused !== undefined) at[String(d.path)] = { used: Number(d.fsused), size: Number(d.fssize) };
                (d.children || []).forEach(visit);
            }
            const good = code === 0 && j !== null && Array.isArray(j.blockdevices);
            if (good) j.blockdevices.forEach(visit);
            page.fills = at;
            page.listState = good ? "ok" : "bad";
        }
    }
    function fillOf(path) { var f = page.listKnown ? page.fills[path] : undefined; return f ? Math.max(0, Math.min(1, f.used / f.size)) : -1; }

    ownStage: true

    // ══ THE BUS (T-0146): what the page opens on ═════════════════════════════════════════════════
    // Everything that hangs on this computer's USB, as the kernel lists it (/sys/bus/usb/devices): what each thing says
    // it is, who made it, and the speed its link REALLY runs at. Each thing stands on the bus as its own mark in its own
    // colour; a drive from the watcher's list is tied to the link it sits on, so a fast drive on a slow port is seen.
    // Read when the page opens, when it is shown again and when the watcher's list changes: never on a clock. Read only.
    property var lanes: []      // [{ speed, all, used }]: the USB 3 and the USB 2 lines of the computer itself
    property var gear: []              // [{ id, name, maker, speed (Mbit/s), kind, disks: ["sdb"], draw (mA it may take), since (ms connected) }], drives first
    property bool gearRead: false
    property bool gearFailed: false
    function gearReload() { if (!gearProc.running) gearProc.running = true; }
    Connections { target: UsbWatch; function onDevicesChanged() { page.gearReload(); page.fillReload(); } }
    Process {
        id: gearProc
        running: false
        command: ["sh", "-c",
            'for d in /sys/bus/usb/devices/*; do b=${d##*/}; case "$b" in usb*|*:*) continue;; esac; '
          + '[ -r "$d/speed" ] || continue; c=$(cat "$d/bDeviceClass" 2>/dev/null); [ "$c" = 09 ] && continue; '
          + 'k=$(cat "$d"/*:*/bInterfaceClass "$d"/*:*/bInterfaceProtocol 2>/dev/null | tr "\\n" " "); r=$(readlink -f "$d"); s=""; '
          + 'for q in /sys/block/*; do t=$(readlink -f "$q/device" 2>/dev/null); case "$t" in "$r"/*) s="$s ${q##*/}";; esac; done; '
          + 'printf "%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n" "$b" "$(cat "$d/speed" 2>/dev/null)" "$(cat "$d/manufacturer" 2>/dev/null)" "$(cat "$d/product" 2>/dev/null)" "$c $k" "$s" "$(cat "$d/bMaxPower" 2>/dev/null)" "$(cat "$d/power/connected_duration" 2>/dev/null)"; done; '
          + 'for d in /sys/bus/usb/devices/usb*; do [ -r "$d/maxchild" ] || continue; n=0; for t in "$d"/[0-9]*-[0-9]*; do case "$t" in *:*) ;; *) [ -d "$t" ] && n=$((n+1));; esac; done; '
          + 'printf "lines\\t%s\\t%s\\t%s\\n" "$(cat "$d/speed" 2>/dev/null)" "$(cat "$d/maxchild")" "$n"; done; [ -d /sys/bus/usb/devices ] || exit 3; exit 0']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [], L = String(this.text).split("\n"), lanes = [{ speed: 0, all: 0, used: 0 }, { speed: 0, all: 0, used: 0 }];
                for (let i = 0; i < L.length; i++) {
                    const f = L[i].split("\t");
                    if (f[0] === "lines" && f.length === 4) {
                        const k = Number(f[1]) >= 5000 ? 0 : 1;
                        lanes[k].speed = Math.max(lanes[k].speed, Number(f[1]) || 0);
                        lanes[k].all += parseInt(f[2]) || 0;
                        lanes[k].used += parseInt(f[3]) || 0;
                        continue;
                    }
                    if (f.length < 6) continue;
                    const cls = f[4].trim().split(/\s+/), n = Math.floor((cls.length - 1) / 2), disks = f[5].trim() === "" ? [] : f[5].trim().split(/\s+/);
                    const ifc = cls.slice(1, 1 + n), proto = cls.slice(1 + n);
                    const kind = disks.length > 0 || ifc.indexOf("08") >= 0 ? "drive"
                             : ifc.indexOf("0e") >= 0 ? "camera" : ifc.indexOf("e0") >= 0 ? "radio" : ifc.indexOf("07") >= 0 ? "printer"
                             : ifc.indexOf("03") >= 0 ? (proto[ifc.indexOf("03")] === "02" ? "mouse" : proto[ifc.indexOf("03")] === "01" ? "keyboard" : "input")
                             : ifc.indexOf("01") >= 0 ? "sound" : ifc.indexOf("06") >= 0 ? "phone" : "";
                    out.push({ id: f[0], speed: Number(f[1]) || 0, maker: f[2].trim(), name: f[3].replace(/_/g, " ").trim(), kind: kind, disks: disks,
                               draw: parseInt(f[6]) || 0, since: Number(f[7]) || 0 });
                }
                out.sort(function (x, y) { return (x.kind === "drive" ? 0 : 1) - (y.kind === "drive" ? 0 : 1); });
                page.gearAt = Date.now();
                page.gear = out;
                page.lanes = lanes.filter(function (l) { return l.all > 0 && l.speed > 0; });
            }
        }
        onExited: function (code) { page.gearRead = true; page.gearFailed = code !== 0; if (code !== 0) { page.gear = []; page.lanes = []; } }
    }
    // some cameras hand out a serial number where the maker's name belongs: that is nobody's name, and it is left out
    function makerWord(m) { return /^(?=.*\d)[A-Z0-9-]{10,}$/.test(m) ? "" : m; }
    // the kernel counts how long each thing has hung on the bus since it was plugged in, or since the start
    property real gearAt: 0                    // when it was asked: the time since then is added, or "just plugged in" stays for hours
    property real nowMs: Date.now()
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function sinceWord(ms) {
        if (ms > 0) ms += Math.max(0, page.nowMs - page.gearAt);
        var m = Math.floor(ms / 60000), h = Math.floor(m / 60);
        return !(ms > 0) ? "" : m < 1 ? qsTr("just plugged in") : m < 60 ? qsTr("connected for %1 min").arg(m) : h < 48 ? qsTr("connected for %1 h").arg(h) : qsTr("connected for %1 days").arg(Math.floor(h / 24));
    }
    readonly property var kindIcon: ({ drive: "drive-removable-media-usb", camera: "camera-web", radio: "network-wireless", printer: "printer",
                                       mouse: "input-mouse", keyboard: "input-keyboard", input: "input-keyboard", sound: "audio-headset", phone: "smartphone" })
    function kindWord(k) {
        return k === "drive" ? qsTr("Drive") : k === "camera" ? qsTr("Camera") : k === "radio" ? qsTr("Wireless radio") : k === "printer" ? qsTr("Printer")
             : k === "mouse" ? qsTr("Mouse") : k === "keyboard" || k === "input" ? qsTr("Keyboard") : k === "sound" ? qsTr("Sound") : k === "phone" ? qsTr("Phone or camera") : qsTr("Device");
    }
    // the link's speed as the kernel gives it (megabits a second), in the words people know it by
    function speedText(mb) {
        var n = Number(mb);
        return !(n > 0) ? "" : n >= 1000 ? qsTr("%1 Gbit/s").arg(n / 1000) : qsTr("%1 Mbit/s").arg(n);
    }
    function speedName(mb) { var n = Number(mb); return !(n > 0) ? "" : n >= 5000 ? "USB 3" : n >= 480 ? "USB 2" : "USB 1"; }
    function speedFrac(mb) { var n = Number(mb); return n > 0 ? Math.max(0.04, Math.min(1, Math.log(n) / Math.log(20000))) : -1; }
    // the physical disk a volume lies on: the watcher says it (`disk`, the top parent lsblk gives); a list without
    // it is read by the kernel's own names (sdb1 -> sdb, nvme0n1p2 -> nvme0n1, mmcblk0p1 -> mmcblk0)
    function diskName(dev) {
        if (dev && dev.disk) return String(dev.disk);
        var k = String(dev && dev.kernel || "");
        var m = /^((?:nvme\d+n\d+|mmcblk\d+|loop\d+))p\d+$/.exec(k) || /^((?:sd|vd|hd|xvd)[a-z]+)\d+$/.exec(k);
        return m ? m[1] : k;
    }
    // the USB link a volume's disk sits on, or null
    function linkOf(dev) {
        var k = page.diskName(dev);
        for (let i = 0; k !== "" && i < page.gear.length; i++)
            for (let j = 0; j < page.gear[i].disks.length; j++)
                if (k === page.gear[i].disks[j]) return page.gear[i];
        return null;
    }
    function driveOf(g) {
        for (var i = 0; i < UsbWatch.devices.length; i++)
            if ((page.linkOf(UsbWatch.devices[i]) || {}).id === g.id) return UsbWatch.devices[i];
        return null;
    }
    // ── disks, not volumes ──────────────────────────────────────────────────────────────────────────────────
    // The watcher lists every volume that holds files; one disk can hold several (a boot part, the main part, …). What
    // is PLUGGED IN is the disk, so the headline counts disks and names a disk by its own product name, or, where the
    // bus gives none, by its largest volume (never by a small boot part that happens to come first).
    // the key is the DISK: never a volume, and never the USB link (a dock or a card reader is one link with two disks)
    function diskKey(dev) { return page.diskName(dev); }
    function sizeBytes(s) {
        var m = /^([\d.]+)\s*([KMGT]?)i?B$/.exec(String(s || "").trim());
        return m ? Number(m[1]) * Math.pow(1024, ["", "K", "M", "G", "T"].indexOf(m[2])) : 0;
    }
    function disksOf(devs) {
        var out = [], at = {}, onLink = {};
        for (var i = 0; i < devs.length; i++) {
            var k = page.diskKey(devs[i]);
            if (at[k] === undefined) {
                at[k] = out.length;
                var g = page.linkOf(devs[i]);
                out.push({ key: k, link: g, vols: [], main: devs[i], name: "", open: false });
                if (g) onLink[g.id] = (onLink[g.id] || 0) + 1;
            }
            var d = out[at[k]];
            d.vols.push(devs[i]);
            if (String(devs[i].mount || "") !== "") d.open = true;
            if (page.sizeBytes(devs[i].size) > page.sizeBytes(d.main.size)) d.main = devs[i];
        }
        // a disk goes by the link's product name only when it is that link's one disk
        for (var j = 0; j < out.length; j++)
            out[j].name = out[j].link && out[j].link.name !== "" && onLink[out[j].link.id] === 1 ? out[j].link.name : String(out[j].main.name);
        return out;
    }
    readonly property var disks: page.disksOf(page.listState === "bad" ? [] : UsbWatch.devices)
    function disksOfGear(g) { return page.disks.filter(function (d) { return d.link && d.link.id === g.id; }); }
    function diskOfGear(g) { var l = page.disksOfGear(g); return l.length > 0 ? l[0] : null; }
    // how many DISKS have a volume open
    readonly property int openCount: page.disks.filter(function (d) { return d.open; }).length
    // a drive whose link runs at USB 2 speed or under: said in plain words, as advice (whether the drive itself could go
    // faster is not something the computer can read without asking for a password)
    readonly property var slowDrive: {
        for (var i = 0; i < page.disks.length; i++) {
            const g = page.disks[i].link;
            if (g && g.speed > 0 && g.speed <= 480) return page.disks[i];
        }
        return null;
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("USB & removable devices")
            tone: UsbWatch.lastError !== "" ? "bad" : page.listState === "bad" ? "warn" : page.disks.length > 0 ? "ok" : "dim"
            SetHero.Words {
                tone: stage.tone
                // what is wrong comes first
                title: UsbWatch.lastError !== "" ? qsTr("The last action didn't complete")
                     : page.listState === "bad" ? qsTr("The list of drives could not be read")
                     : !UsbWatch.scanned ? qsTr("Looking at what is plugged in")
                     : page.disks.length === 0 ? (page.gear.length > 0 ? qsTr("No drive plugged in") : qsTr("Nothing plugged in"))
                     : page.disks.length === 1 ? String(page.disks[0].name) : qsTr("%1 drives plugged in").arg(page.disks.length)
                sub: UsbWatch.lastError !== "" ? UsbWatch.lastError
                   : page.listState === "bad" ? qsTr("Whether a drive is plugged in or open is not known just now. Do not pull one out: eject it in Files first.")
                   : !UsbWatch.scanned ? qsTr("This takes a moment")
                   : page.disks.length === 0 ? qsTr("Plug in a stick, a card or a drive and it appears here by itself")
                   : page.slowDrive !== null ? qsTr("%1 runs at %2 speed. If the drive and its cable are USB 3, a blue port is faster.").arg(String(page.slowDrive.name)).arg(page.speedName(page.slowDrive.link.speed))
                   : page.openCount > 0 ? qsTr("Eject before you pull it out, so nothing is lost") : qsTr("Open it to see its files")
            }
            // the bus: one line of light, and every thing that hangs on it
            Item {
                id: bus
                Layout.fillWidth: true
                readonly property int least: stage.wide ? 132 : 108
                readonly property int fits: Math.max(1, Math.floor(bus.width / bus.least))
                readonly property var shown: page.gear.slice(0, page.gear.length > bus.fits ? bus.fits - 1 : bus.fits)
                // what hangs on it stands evenly over the whole line, not pushed to its left end
                readonly property real cell: bus.width / Math.max(1, bus.shown.length + (page.gear.length > bus.shown.length ? 1 : 0))
                implicitHeight: page.gear.length > 0 ? 132 : 56
                SetHero.Rule { width: parent.width; y: 0; strength: page.gear.length > 0 ? 0.55 : 0.28 }
                SetHero.Tag {
                    visible: page.gear.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.s6
                    text: !page.gearRead ? qsTr("Reading…") : page.gearFailed ? qsTr("What hangs on USB could not be read") : qsTr("Nothing is on USB right now")
                }
                Row {
                    visible: page.gear.length > 0
                    Repeater {
                        model: bus.shown
                        delegate: Item {
                            id: node
                            required property var modelData
                            readonly property var drive: page.diskOfGear(node.modelData)
                            readonly property var drives: page.disksOfGear(node.modelData)      // (a dock or a reader: one mark, its disks)
                            readonly property bool opened: node.drives.some(function (d) { return d.open; })
                            readonly property string label: node.drives.length === 1 ? String(node.drives[0].name)
                                                            : node.modelData.name !== "" ? node.modelData.name : page.kindWord(node.modelData.kind)
                            width: bus.cell
                            height: bus.implicitHeight
                            Accessible.role: Accessible.StaticText
                            Accessible.name: node.label + ": " + page.kindWord(node.modelData.kind) + (node.modelData.speed > 0 ? ", " + page.speedText(node.modelData.speed) : "")
                            SetHero.Rule { vertical: true; half: true; x: Math.round(parent.width / 2); y: 0; height: Theme.s6; ink: nodeMark.tint; strength: 0.9 }
                            SetHero.Mark {
                                id: nodeMark
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Theme.s6
                                size: 40
                                glow: node.opened ? 0.42 : 0.26
                                icon: page.kindIcon[node.modelData.kind] || ""
                                name: node.label
                                Accessible.ignored: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Theme.s6 + 40 + Theme.s3
                                width: parent.width - Theme.s4
                                horizontalAlignment: Text.AlignHCenter
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: node.label
                                color: node.drive !== null ? Theme.swText : Theme.swLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                            SetHero.Tag {
                                id: nodeSpeed
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Theme.s6 + 40 + Theme.s3 + Theme.tCaption + Theme.s3
                                width: Math.min(implicitWidth, parent.width - Theme.s4)
                                text: page.speedText(node.modelData.speed)
                                on: node.modelData.speed >= 5000
                            }
                            SetHero.Meter {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: nodeSpeed.y + nodeSpeed.height + Theme.s2
                                width: Math.round(bus.least * 0.5)
                                thick: 2
                                value: page.speedFrac(node.modelData.speed)
                                ink: nodeMark.tint
                            }
                        }
                    }
                    Item {
                        visible: page.gear.length > bus.shown.length
                        width: bus.cell
                        height: bus.implicitHeight
                        SetHero.Tag { anchors.horizontalCenter: parent.horizontalCenter; y: Theme.s6 + Theme.s4; text: qsTr("and %1 more").arg(page.gear.length - bus.shown.length) }
                    }
                }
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
                    SetHero.Pill { label: qsTr("Drives"); value: page.listState === "bad" ? qsTr("Not known") : UsbWatch.scanned ? (page.disks.length === 0 ? qsTr("none right now") : page.disks.length + " \u00b7 " + qsTr("%1 open").arg(page.openCount)) : "";
                                   tone: page.disks.length > 0 ? "ok" : ""; go: function () { page.reveal(drivesCard); } }
                    SetHero.Pill { label: qsTr("On plug-in"); value: UsbWatch.automount ? qsTr("Opens") : qsTr("Waits"); go: function () { page.reveal(plugCard); } }
                    SetHero.Pill { label: qsTr("Notice"); value: UsbWatch.notify ? qsTr("On") : qsTr("Off"); go: function () { page.reveal(plugCard); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Look again"); icon: "refresh"; busy: fillProc.running; onClicked: page.lookAgain() }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("All drives"); icon: "disk"; onClicked: Bus.openSettings("drives") }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("USB")
        // the plug (the "usb" disc is the removable-media drawing, which reads as a phone; see report)
        icon: "plug"
        status: page.listState === "bad" ? qsTr("Not known") : UsbWatch.scanned ? qsTr("%1 attached").arg(UsbWatch.devices.length) : qsTr("Reading")
        level: -1      // a count, not a health: neutral (it was green whenever something was plugged in)
        readouts: [
            { label: qsTr("Devices"), value: page.listKnown ? String(UsbWatch.devices.length) : "—" },
            { label: qsTr("Mounted"), value: page.listKnown ? String(UsbWatch.devices.filter(function (d) { return d.mount !== ""; }).length) : "—" },
            { label: qsTr("Auto-open"), value: UsbWatch.automount ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Notify"), value: UsbWatch.notify ? qsTr("On") : qsTr("Off") }
        ]
    }

    // ══ WHAT IS PLUGGED IN ═════════════════════════════════════════════
    SetCard {
        id: drivesCard
        heading: qsTr("Connected now")
        tone: page.tone
        note: UsbWatch.lastError !== ""
              ? qsTr("The last action didn't complete.")
              : qsTr("Drives appear and disappear here as you plug them in and pull ")
                + qsTr("them out.")

        SetRow {
            visible: UsbWatch.devices.length === 0 || page.listState === "bad"
            icon: "disk"
            title: qsTr("Removable drives")
            sub: page.listState === "bad" ? qsTr("The list could not be read, so nothing can be opened or ejected here just now") : UsbWatch.scanned ? qsTr("Nothing removable is connected") : qsTr("Looking…")
            Loader {
                active: page.listState === "bad"; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; busy: fillProc.running; onClicked: page.lookAgain() }
            }
        }

        Repeater {
            model: page.listState === "bad" ? [] : UsbWatch.devices

            delegate: SetRow {
                id: dev
                required property var modelData
                readonly property bool mounted: modelData.mount !== ""
                readonly property bool busy: UsbWatch.busyPath === modelData.path

                icon: "disk"
                title: modelData.name
                // how full it is, while it is open and says so
                readonly property real full: page.fillOf(modelData.path)
                meter: dev.full; usage: true; meterWarm: true
                // ONE trailing item, the button: the size leads the caption (it stood as a value beside the
                // button), and the file system and the connection are named as people name them
                sub: {
                    var bits = [];
                    if (modelData.size !== "")
                        bits.push(modelData.size);
                    if (dev.full >= 0)
                        bits.push(qsTr("%1% full").arg(Math.round(dev.full * 100)));
                    var fs = String(modelData.fstype || "").toLowerCase();
                    var fsName = ({ vfat: "FAT32", exfat: "exFAT", ntfs: "NTFS", ext4: "ext4", btrfs: "Btrfs",
                                    xfs: "XFS", f2fs: "F2FS", iso9660: qsTr("Disc image"), udf: "UDF" })[fs];
                    if (fs !== "")
                        bits.push(fsName !== undefined ? fsName : fs.toUpperCase());
                    var bus = String(modelData.bus || "").toLowerCase();
                    // the speed its link really runs at, where the kernel says (a card in a built-in reader has none)
                    var link = page.linkOf(modelData);
                    if (link !== null && link.speed > 0)
                        bits.push(page.speedName(link.speed) + " \u00b7 " + page.speedText(link.speed));
                    else if (bus !== "")
                        bits.push(bus === "mmc" ? qsTr("SD card") : bus.toUpperCase());
                    bits.push(dev.mounted ? qsTr("Ready at %1").arg(modelData.mount)
                                          : qsTr("Not opened yet"));
                    return bits.join(" · ");
                }
                // the other two actions are on the row's right-click menu (two buttons stood on one row)
                menuRows: dev.mounted
                    ? [ { label: qsTr("Close, keep it plugged in"), action: function () { UsbWatch.unmount(dev.modelData.path); } } ]
                    : [ { label: qsTr("Eject"), action: function () { UsbWatch.eject(dev.modelData.path); } } ]

                // ONE control: Open while it is closed, Eject once it is open. Eject is a NEUTRAL button:
                // it closes the drive first and then powers it off, so nothing is lost (it was drawn
                // as a danger button and asked twice).
                SetButton {
                    text: dev.mounted ? qsTr("Eject") : qsTr("Open")
                    tone: page.tone
                    busy: dev.busy
                    onClicked: dev.mounted ? UsbWatch.eject(dev.modelData.path)
                                           : UsbWatch.mount(dev.modelData.path)
                }
            }
        }
    }

    // ══ EVERYTHING ON THE BUS (T-0243) ═ the marks on the stage show as many things as fit side by side; here each one has
    // its line: what it is, who made it, and the speed its link really runs at against the fastest USB there is
    SetCard {
        visible: page.gearRead
        heading: qsTr("Everything on USB")
        tone: page.tone
        summary: page.gearFailed ? qsTr("Not known") : page.gear.length === 1 ? qsTr("1 thing") : qsTr("%1 things").arg(page.gear.length)
        SetRow {
            visible: page.gear.length === 0
            icon: "plug"
            title: page.gearFailed ? qsTr("What hangs on USB could not be read") : qsTr("Nothing is on USB right now")
            sub: page.gearFailed ? qsTr("The computer did not say what is connected") : qsTr("Mice, keyboards, cameras and sticks are listed here while they are plugged in")
        }
        Repeater {
            model: page.gear
            delegate: SetRow {
                id: thing
                required property var modelData
                lead: SetHero.Mark { size: 28; glow: 0.16; icon: page.kindIcon[thing.modelData.kind] || ""; name: thing.title; Accessible.ignored: true }
                title: thing.modelData.name !== "" ? thing.modelData.name : page.kindWord(thing.modelData.kind)
                sub: [page.kindWord(thing.modelData.kind), page.makerWord(thing.modelData.maker),
                      thing.modelData.draw > 0 ? qsTr("up to %1 mA").arg(thing.modelData.draw) : "", page.sinceWord(thing.modelData.since)].filter(function (x) { return x !== "" && x !== thing.title; }).join(" · ")
                valueText: thing.modelData.speed > 0 ? page.speedName(thing.modelData.speed) + " · " + page.speedText(thing.modelData.speed) : qsTr("speed not given")
            }
        }
    }

    // ══ THE COMPUTER'S OWN SIDE (T-0243) ═ what its USB controllers offer, added up from the kernel's own root hubs. A USB 3
    // socket has a line of each kind, so these are lines and not holes in the case
    SetCard {
        visible: page.lanes.length > 0
        heading: qsTr("What this computer offers")
        tone: page.tone
        Repeater {
            model: page.lanes
            delegate: SetRow {
                id: lane
                required property var modelData
                icon: "plug"
                title: lane.modelData.speed >= 5000 ? qsTr("USB 3 lines") : qsTr("USB 2 lines")
                sub: (lane.modelData.speed >= 5000 ? qsTr("For drives and docks · up to %1") : qsTr("For mice, keyboards and cameras · up to %1")).arg(page.speedText(lane.modelData.speed))
                valueText: qsTr("%1 of %2 in use").arg(lane.modelData.used).arg(lane.modelData.all)
            }
        }
    }

    // ══ WHAT HAPPENS ON PLUG-IN ════════════════════════════════════════
    SetCard {
        id: plugCard
        heading: qsTr("When you plug something in")
        tone: page.tone
        note: qsTr("With both of these off, the desktop opens no drive by itself. ")

        SetRow {
            icon: "bell"
            title: qsTr("Show a notification")
            sub: qsTr("A pop-up naming the drive when it is connected and when it is removed")
            SetSwitch { key: "usb_notify"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Open it automatically")
            // (the fact that stood as its own row, "Drives open automatically", is said here)
            sub: qsTr("Opens the drive as soon as it appears · under your own account, no password needed")
            SetSwitch { key: "usb_automount"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "play"
            title: qsTr("After connecting")
            sub: qsTr("What to do once a drive is ready")

            SetChoice {
                key: "usb_action"
                defaultValue: "nothing"
                // T-0122: "Ask" was offered and did nothing (UsbWatch acts on "files" only); a saved "ask" shows as what it does
                value: SettingsStore.stringValue("usb_action", "nothing") === "files" ? "files" : "nothing"
                tone: page.tone
                options: [
                    { value: "nothing", label: qsTr("Nothing") },
                    { value: "files",   label: qsTr("Open Files") }
                ]
            }
        }

        // before the first answer, and after one that did not come, there is no count to give
        SetRow {
            visible: !page.listKnown
            icon: "refresh"
            title: page.listState === "bad" ? qsTr("The last look did not get an answer") : qsTr("Looking…")
            SetButton { text: qsTr("Rescan"); tone: page.tone; onClicked: page.lookAgain() }
        }
        SetRow {
            visible: page.listKnown
            icon: "refresh"
            title: qsTr("Check again now")
            // (the fact that stood as its own row, "Always up to date", is said here)
            sub: (page.disks.length === 1
                  ? qsTr("1 removable drive found")
                  : qsTr("%1 removable drives found").arg(page.disks.length))
                 + qsTr(" · the list also updates by itself")

            SetButton {
                text: qsTr("Rescan")
                tone: page.tone
                onClicked: page.lookAgain()
            }
        }

    }

    // TRK-3423 — this page owns the three usb_* keys (the Notifications copy
    // of `usb_notify` became a link), and it was the one settings page with
    // writable keys and NO way to reset them.
    SetResetRow {
        what: qsTr("USB & removable devices")
        keys: ["usb_notify", "usb_automount", "usb_action"]
    }
}
