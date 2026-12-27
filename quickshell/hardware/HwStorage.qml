pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import "../sysmon"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── STORAGE ────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: hw.win.view === "Storage"
    spacing: Theme.s4
    readonly property var disks: hw.win.inv.storage ? (hw.win.inv.storage.disks || []) : []
    readonly property var mounts: hw.win.inv.storage ? (hw.win.inv.storage.mounts || []) : []
    // which volumes lie on which drive, by what the kernel says of each volume: { drive: { on: [volumes that lie on this one
    // alone], also: [the other drives of a volume that is spread over several] } }. Of a volume with no answer nobody is told.
    readonly property var lying: {
        var o = {};
        hw.disks.forEach(function (d) { o[d.name] = { on: [], also: [] }; });
        hw.mounts.forEach(function (m) {
            var under = Array.isArray(m.disks) ? m.disks : [];
            under.forEach(function (d) {
                if (!o[d])
                    return;
                if (under.length === 1)
                    o[d].on.push(m);
                else
                    o[d].also = o[d].also.concat(under.filter(function (x) { return x !== d && o[d].also.indexOf(x) < 0; }));
            });
        });
        return o;
    }
    HwPageHead {
        id: stHead
        title: qsTr("Storage")
        line: hw.win.invLoaded ? (hw.disks.length ? hw.win.diskLine + " · " + hw.win.pl(hw.mounts.length, qsTr("volume in use"), qsTr("volumes in use")) : qsTr("No disk was found."))
                               : hw.win.invFailed ? qsTr("The disks could not be read.") : qsTr("Reading the disks…")
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: hw.win.invLoaded && !!(hw.win.inv.storage && hw.win.inv.storage.disks)
            text: hw.win.pl(hw.disks.length, qsTr("disk"), qsTr("disks"))
            on: true
        }
        HwIceBtn { visible: hw.win.invFailed; text: qsTr("Retry"); onTapped: hw.win.rescan() }
    }
    RowLayout {
        id: diskRow
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        // A disk's card is never shorter than its own lines and its button, while the page can give both parts what
        // they need: under the vitals stage a fixed 3 : 2 share cut "Show in Devices" off at 1150 x 760 (T-0103).
        // In a window too short for both, the share is 3 : 2 as before.
        readonly property real need: {
            var m = 0;
            for (var i = 0; i < diskRow.children.length; i++)
                if (diskRow.children[i].needH !== undefined) m = Math.max(m, diskRow.children[i].needH);
            return Math.ceil(m);
        }
        readonly property bool fits: diskRow.need + Math.ceil(fsPanel.needH) <= hw.height - stHead.implicitHeight - 2 * hw.spacing
        Layout.minimumHeight: diskRow.fits ? diskRow.need : 0
        spacing: Theme.s4
        Repeater {
            model: (hw.win.inv.storage && hw.win.inv.storage.disks) ? hw.win.inv.storage.disks : []
            HwPanel {
                id: diskPanel
                required property var modelData
                // what the drive's own device entry adds, and the drive's heat as a graph: only where that sensor can be nobody
                // else's, and only where the card has the room under its lines (then the line of that name goes)
                readonly property var more: {
                    var d = hw.win.devs;
                    for (var i = 0; i < d.length; i++)
                        if (d[i].cat === "storage" && d[i].addr === diskPanel.modelData.name)
                            // what the head of the card says already is not said again
                            return d[i].props.filter(function (p) { return ["Model", "Capacity", "Vendor", "Connection", "Media", "Device node"].indexOf(p[0]) < 0; });
                    return [];
                }
                readonly property var heat: String(diskPanel.modelData.tran) === "nvme" && hw.win.nvmeAlone ? hw.win.driveTemp() : null
                readonly property real peak: { if (!hw.visible || !diskPanel.heat) return 40; var r = hw.win.kept.histRev, s = hw.win.kept.spanOf("nvme"); return Math.max(40, s ? s.hi * 1.08 : 0); }
                readonly property bool sided: diskPanel.width >= 400                  // the drive itself, drawn, stands beside its facts
                readonly property bool drawn: !!diskPanel.heat && diskPanel.sided && diskPanel.height >= 250
                readonly property var size: /^([\d.,]+) (.+)$/.exec(hw.win.hasValue(diskPanel.modelData.size) ? hw.win.tib(diskPanel.modelData.size) : "")
                readonly property var lies: hw.lying[diskPanel.modelData.name] || ({ on: [], also: [] })
                readonly property string unsaid: diskPanel.lies.also.length ? qsTr("shared with %1").arg(diskPanel.lies.also.join(", ")) : qsTr("not reported")
                // how full it is, only where the volumes on it make up the whole of it
                readonly property var use: {
                    var on = diskPanel.lies.on, size = Number(diskPanel.modelData.size), used = 0, free = 0, all = 0;
                    for (var i = 0; i < on.length; i++) {
                        // a start-up partition is no room for anybody's files: what is told here is what its volume says below
                        if (Number(on[i].size) < 0.01 * size)
                            continue;
                        used += Number(on[i].used) || 0;
                        free += Number(on[i].avail) || 0;
                        all += Number(on[i].size) || 0;
                    }
                    return all > 0 && all >= 0.9 * size ? ({ used: used, free: free, size: all }) : null;
                }
                // three answers of one reading that all say the same thing are one line
                readonly property string smart: hw.win.smartStatus(diskPanel.modelData.smart)
                readonly property string hours: hw.win.smartValue(diskPanel.modelData.smart, "power_on_hours", "")
                readonly property string wear: hw.win.smartValue(diskPanel.modelData.smart, "wear_pct", "%")
                readonly property bool alike: diskPanel.smart === diskPanel.hours && diskPanel.hours === diskPanel.wear
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                kicker: (hw.win.hasValue(diskPanel.modelData.tran) ? String(diskPanel.modelData.tran).toUpperCase() : qsTr("TRANSPORT NOT REPORTED")) + " · "
                        + (diskPanel.modelData.rotational === true ? qsTr("HDD")
                           : (diskPanel.modelData.rotational === false ? qsTr("SSD") : qsTr("type not reported")))
                trailing: hw.win.hasValue(diskPanel.modelData.name) ? "/dev/" + diskPanel.modelData.name : "—"
                // its size, and beside it how much of that is used and free
                SmReading {
                    crown: Theme.s2
                    px: Math.max(Theme.typePx(34), Math.min(Theme.typePx(76), Math.round(Math.min(diskPanel.height * 0.17, diskPanel.width * 0.1))))
                    text: diskPanel.size ? diskPanel.size[1] : ""
                    unit: diskPanel.size ? diskPanel.size[2] : ""
                    word: diskPanel.size ? "" : qsTr("not reported")
                    room: "888.8"
                    facts: hw.win.n(diskPanel.modelData.model)
                    SmStats {
                        room: diskPanel.use ? "8888.8 GiB" : diskPanel.unsaid
                        SmStat { label: qsTr("Used"); value: diskPanel.use ? hw.win.room(diskPanel.use.used) : diskPanel.unsaid }
                        SmStat { visible: !!diskPanel.use; label: qsTr("Free"); value: diskPanel.use ? hw.win.room(diskPanel.use.free) : "" }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: Theme.s2
                    spacing: Theme.s6
                    HwRows {
                        Layout.preferredWidth: 3
                        most: 70
                        HwStatLine { win: hw.win
                            visible: !diskPanel.drawn
                            label: qsTr("Temperature")
                            value: hw.win.hasValue(diskPanel.modelData.temp) ? hw.win.tempText(diskPanel.modelData.temp) : qsTr("no sensor")
                            tone: hw.win.toneOf("heat", diskPanel.modelData.temp)
                        }
                        HwStatLine { win: hw.win
                            label: diskPanel.alike ? qsTr("Health, hours, wear") : qsTr("SMART health")
                            value: diskPanel.smart
                            tone: hw.win.smartTone(diskPanel.modelData.smart)
                        }
                        HwStatLine { win: hw.win; visible: !diskPanel.alike; label: qsTr("Power-on hours"); value: diskPanel.hours }
                        HwStatLine { win: hw.win; visible: !diskPanel.alike; label: qsTr("Wear"); value: diskPanel.wear }
                        // the device catalogue's view of the same disk: firmware, queue, blocks, partitions
                        Repeater {
                            model: diskPanel.more
                            HwStatLine { win: hw.win; required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                        }
                    }
                    // the drive itself, with how full it is along its foot, and the heat of the one whose sensor can be nobody else's
                    ColumnLayout {
                        visible: diskPanel.sided
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: diskPanel.width >= 640 ? 3 : 2
                        spacing: Theme.s4
                        HwPartDraw {
                            Layout.preferredHeight: 60
                            kind: diskPanel.modelData.rotational === true ? "hdd" : String(diskPanel.modelData.tran) === "nvme" ? "nvme" : "ssd"
                            most: 230
                            frac: diskPanel.use ? diskPanel.use.used / diskPanel.use.size : -1
                        }
                        SmTrend {
                            win: hw.win.kept
                            visible: diskPanel.drawn
                            Layout.fillHeight: true
                            Layout.preferredHeight: 60
                            Layout.minimumHeight: 56
                            Layout.maximumHeight: 150
                            label: qsTr("Temperature")
                            value: diskPanel.heat ? hw.win.tempText(diskPanel.heat.c) : ""
                            valueColor: hw.win.toneOf("heat", diskPanel.heat ? diskPanel.heat.c : null)
                            sub: qsTr("last 3 min")
                            series: [{ key: "nvme", color: hw.win.kept.cTeal, label: qsTr("Temperature") }]
                            yMax: diskPanel.peak                // a little over its own highest: the line runs right under its heading
                            fmt: function (v) { return hw.win.tempText(v); }
                        }
                    }
                }
                HwIceBtn {
                    text: qsTr("Show in Devices")
                    onTapped: hw.win.openDeviceAt(diskPanel.modelData.name)
                }
            }
        }
    }
    HwPanel {
        id: fsPanel
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 2
        Layout.minimumHeight: diskRow.fits ? Math.ceil(fsPanel.needH) : 0
        kicker: qsTr("FILESYSTEMS")
        trailing: hw.win.invLoaded ? "" : hw.win.invFailed ? qsTr("could not be read") : qsTr("reading…")
        pipKind: hw.win.invLoaded ? "ice" : hw.win.invFailed ? "amber" : "off"
        live: !hw.win.invLoaded && !hw.win.invFailed
        HwRows {
            visible: hw.mounts.length > 0
            most: 64
            Repeater {
                model: hw.mounts
                HwMeterRow {
                    required property var modelData
                    win: hw.win
                    labelW: Math.max(150, Math.min(300, Math.round(fsPanel.width * 0.2)))
                    labelElide: Text.ElideMiddle
                    valueW: Theme.typePx(290)
                    quiet: true
                    label: String(modelData.target) + "  " + String(modelData.fstype)
                    value: hw.win.room(modelData.used) + " / " + hw.win.room(modelData.size) + " · " + hw.win.pctText(hw.win.fullOf(modelData)) + " · " + qsTr("%1 free").arg(hw.win.room(modelData.avail))
                    step: hw.win.stepOf("fill", modelData.pct)
                    usage: true
                    fill: hw.win.frac(modelData.pct, 100)
                }
            }
        }
        HwWait {
            visible: hw.mounts.length === 0
            text: hw.win.invLoaded ? qsTr("No volume is mounted.") : hw.win.invFailed ? qsTr("The volumes could not be read.") : qsTr("Reading the volumes…")
        }
    }
}
