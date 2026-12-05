import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── OVERVIEW ──────────────────────────────────────────────
// msinfo32's System Summary + Device Manager at a glance + a health check,
// under six live tiles. Fills the window at 1180×740 without scrolling.
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Overview"
    spacing: Theme.s4
    HwPageHead {
        title: qsTr("Overview")
        line: win.invLoaded ? win.boardLine + " · " + win.pl(win.devs.length, qsTr("device"), qsTr("devices")) + ((win.uptime && win.uptime.text) ? qsTr(" · up %1").arg(win.uptime.text) : "")
                            : qsTr("Reading this machine…")
        HwIceBtn {
            text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
            onTapped: win.rescan()
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 112
        Layout.maximumHeight: 112
        spacing: Theme.s3
        HwLiveTile { win: hw.win;
            kicker: qsTr("PROCESSOR")
            value: win.hasValue(win.cpu.pct) ? Number(win.cpu.pct).toFixed(0) : "—"
            unit: win.hasValue(win.cpu.pct) ? "%" : ""
            sub: win.cpu.freq ? qsTr("%1 average").arg(win.mhz(win.cpu.freq.avg)) : ""
            series: win.hist.cpu
            warn: Number(win.cpu.pct) >= 85
            go: "CPU"
        }
        HwLiveTile { win: hw.win;
            kicker: qsTr("GRAPHICS")
            value: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? Number(win.gpu.util).toFixed(0) : (win.gpu && win.gpu.detected ? qsTr("idle") : "—")
            unit: win.gpu && win.gpu.detected && win.hasValue(win.gpu.util) ? "%" : ""
            sub: win.displays.length ? win.shortGpu(win.displays[win.displays.length - 1].name).replace(/^GeForce /, "") : ((win.gpus && win.gpus.length > 1) ? qsTr("%1 GPUs").arg(win.gpus.length) : "")
            tip: win.displays.length ? win.displays.map(function (d) { return d.name; }).join(" + ") : ""
            series: win.hist.gpu
            go: "Graphics"
        }
        HwLiveTile { win: hw.win;
            kicker: qsTr("MEMORY")
            value: win.mem.total ? (Number(win.mem.used) / 1073741824).toFixed(1) : "—"
            unit: win.mem.total ? "GiB" : ""
            sub: win.mem.total ? qsTr("%1% of %2").arg(Math.round(win.mem.pct)).arg(win.gib(win.mem.total)) : ""
            tip: sub
            series: win.hist.mem
            warn: Number(win.mem.pct) >= 90
            go: "Memory"
        }
        HwLiveTile { win: hw.win;
            readonly property var root: win.mountByTarget("/")
            kicker: qsTr("DISK /")
            tip: root ? qsTr("%1 · %2 · %3 free of %4").arg(root.src).arg(root.fstype).arg(win.gib(root.avail)).arg(win.gib(root.size)) : ""
            value: root ? String(Math.round(root.pct)) : (win.invLoaded ? "—" : "…")
            unit: root ? "%" : ""
            sub: root ? qsTr("%1 free of %2").arg(win.gib(root.avail)).arg(win.gib(root.size)) : ""
            meter: root ? Number(root.pct) / 100 : -1
            warn: !!root && root.pct >= 90
            go: "Storage"
        }
        HwLiveTile { win: hw.win;
            kicker: qsTr("HOTTEST")
            value: win.hot ? String(win.toDisplay(win.hot.c)) : "—"
            unit: win.hot ? win.degSuffix() : ""
            sub: win.hot ? win.sensorName(win.hot.name) : qsTr("no sensors")
            tip: win.hot ? qsTr("Sensor %1").arg(win.hot.name) : ""
            series: win.hist.hot
            lo: 30
            hi: Math.max(win.warnTemp + 10, 60)
            warn: win.hotWarn
            go: "Thermal"
        }
        HwLiveTile { win: hw.win;
            kicker: qsTr("BATTERY")
            value: win.batt.present ? (win.hasValue(win.batt.pct) ? String(win.batt.pct) : "—") : (win.batt.ac === true ? qsTr("AC") : "—")
            unit: win.batt.present && win.hasValue(win.batt.pct) ? "%" : ""
            sub: win.batt.present ? (win.n(win.batt.status) + (win.hasValue(win.batt.power_w) && Number(win.batt.power_w) > 0 ? " · " + Number(win.batt.power_w).toFixed(1) + " W" : "")) : qsTr("no battery")
            series: win.hist.batt
            warn: !!(win.batt.present && win.hasValue(win.batt.pct) && win.batt.pct <= BatteryWatch.lowPercent)
            go: "Power"
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 5
            kicker: qsTr("THIS COMPUTER")
            trailing: win.invLoaded ? "" : qsTr("reading…")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            bodySpacing: 1
            Repeater {
                model: win.facts
                HwFactLine { win: hw.win;
                    required property var modelData
                    label: modelData.l
                    value: modelData.v
                    go: modelData.tab || ""
                    cat: modelData.cat || ""
                }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.topMargin: Theme.s4
                visible: volRep.count > 0
                text: qsTr("VOLUMES")
                color: FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
                font.letterSpacing: Theme.trackMicro
            }
            Repeater {
                id: volRep
                model: (win.inv && win.inv.storage) ? (win.inv.storage.mounts || []) : []
                HwMeterRow { win: hw.win;
                    required property var modelData
                    labelW: 92
                    valueW: 150
                    label: String(modelData.target)
                    value: qsTr("%1 free · %2%").arg(win.gib(modelData.avail)).arg(Math.round(modelData.pct))
                    fill: Number(modelData.pct) / 100
                    warn: Number(modelData.pct) >= 90
                }
            }
            Item { Layout.fillHeight: true }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s2
                HwIceBtn {
                    text: qsTr("Copy summary")
                    onTapped: {
                        var t = [];
                        for (var i = 0; i < win.facts.length; i++)
                            if (win.facts[i].v)
                                t.push(win.facts[i].l + ": " + win.facts[i].v);
                        win.copyText(t.join("\n"));
                        win.note = qsTr("Summary copied");
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            kicker: qsTr("COMPONENTS")
            trailing: win.devsLoaded ? String(win.devs.length) : "…"
            pipKind: win.problems > 0 ? "amber" : (win.devsLoaded ? "ice" : "off")
            bodySpacing: 0
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: compCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: compCol
                    width: parent.width
                    spacing: 0
                    Repeater {
                        model: win.cats
                        HwCompRow { win: hw.win;
                            required property var modelData
                            cat: modelData
                        }
                    }
                }
            }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 4
            kicker: qsTr("HEALTH")
            trailing: {
                var w = 0;
                for (var i = 0; i < win.notices.length; i++)
                    if (win.notices[i].level >= 1)
                        w++;
                return w ? qsTr("%1 to look at").arg(w) : qsTr("all clear");
            }
            pipKind: {
                var lv = -1;
                for (var i = 0; i < win.notices.length; i++)
                    lv = Math.max(lv, win.notices[i].level);
                return lv >= 2 ? "magma" : (lv === 1 ? "amber" : "ice");
            }
            bodySpacing: Theme.s1
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: healthCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: healthCol
                    width: parent.width
                    spacing: Theme.s1
                    HwNoticeRow { win: hw.win;
                        visible: win.notices.length === 0
                        nt: ({ level: 0, icon: "check", text: qsTr("Nothing needs attention. Every device has a driver, the disks have room and nothing is running hot."), go: "" })
                    }
                    Repeater {
                        model: win.notices
                        HwNoticeRow { win: hw.win;
                            required property var modelData
                            nt: modelData
                        }
                    }
                }
            }
        }
    }
}
