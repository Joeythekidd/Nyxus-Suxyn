pragma ComponentBehavior: Bound
import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "SmFit.js" as Fit

// ═══ STORAGE ═════════════════════════════════════════════
// T-0218: the page opens on what is asked of storage first, how full it is, as one large reading of the file system
// that stands for the machine (smRoot.win.mainFs, the one the Overview's card is about), with what is read, what is written and
// how busy the drives are beside it. Then one card for each drive with its own two readings and their graph, and every
// file system below.
ColumnLayout {
    id: smRoot
    required property var win
    readonly property var mainFs: smRoot.win.mainFs
    readonly property int grave: smRoot.mainFs ? smRoot.win.gravity("fs", smRoot.mainFs.pct) : 0
    readonly property var spanR: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf("dr"); }
    readonly property var spanW: { if (!smRoot.visible) return null; var _r = smRoot.win.histRev; return smRoot.win.spanOf("dw"); }
    readonly property bool low: smRoot.height < 620          // a small window: the cards give way to the list
    function iops() {
        var l = smRoot.win.diskCards, r = 0, w = 0, i;
        for (i = 0; i < l.length; i++) { r += Number(l[i].rIops) || 0; w += Number(l[i].wIops) || 0; }
        return qsTr("%1 / %2 IOPS").arg(Math.round(r)).arg(Math.round(w));
    }
    // how wide each column of the file systems' table is now; short of room the least telling ones step aside
    readonly property var cols: smRoot.win.colWidths([{ id: "mount", w: 170 }, { id: "dev", w: 110 }, { id: "type", w: 60 }, { id: "used", w: 0, min: 150 }, { id: "free", w: 80 }, { id: "size", w: 80 }, { id: "inodes", w: 74 }],
                                                     files.bodyW, ["inodes", "type", "dev"])
    anchors.fill: parent
    visible: win.tab === "Storage"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Storage")
        sub: qsTr("read %1 · write %2").arg(smRoot.win.rateStr(smRoot.win.diskR, false)).arg(smRoot.win.rateStr(smRoot.win.diskW, false))
    }
    SmPanel {
        id: space
        Layout.fillWidth: true
        title: qsTr("In use")
        note: smRoot.mainFs ? String(smRoot.mainFs.mount) + " · " + String(smRoot.mainFs.fstype) + " · " + String(smRoot.mainFs.dev).replace("/dev/", "") : ""
        level: smRoot.grave
        SmReading {
            px: Theme.typePx(smRoot.low ? 52 : 84)
            besideAt: 0.36
            text: smRoot.mainFs ? Number(smRoot.mainFs.pct).toFixed(0) : ""
            unit: "%"
            tone: smRoot.win.graveInk[smRoot.grave]
            facts: smRoot.mainFs ? qsTr("%1 free of %2").arg(smRoot.win.sizeKb(smRoot.mainFs.freeKb)).arg(smRoot.win.sizeKb(smRoot.mainFs.totalKb)) : ""
            SmStats {
                room: "888 MB/s"
                SmStat {
                    label: qsTr("Read")
                    value: smRoot.win.rateStr(smRoot.win.diskR, false)
                    sub: smRoot.spanR && smRoot.spanR.n > 1 ? qsTr("peak %1").arg(smRoot.win.rateStr(smRoot.spanR.peak, false)) : ""
                }
                SmStat {
                    label: qsTr("Write")
                    value: smRoot.win.rateStr(smRoot.win.diskW, false)
                    sub: smRoot.spanW && smRoot.spanW.n > 1 ? qsTr("peak %1").arg(smRoot.win.rateStr(smRoot.spanW.peak, false)) : ""
                }
                SmStat {
                    label: qsTr("Busy")
                    value: smRoot.win.pctInt(smRoot.win.diskBusy)
                    sub: smRoot.win.diskCards.length ? smRoot.iops() : ""
                }
            }
        }
        // how full it is, once more as the system's meter: the reading above, over the whole width of its card
        Item {
            visible: smRoot.mainFs !== null
            Layout.fillWidth: true
            Layout.preferredHeight: 6
            MbBar { visible: Theme.mxBleed; anchors.fill: parent; trackH: 4; meter: true; value: smRoot.mainFs ? Math.min(1, Number(smRoot.mainFs.pct) / 100) : 0; full: smRoot.grave === 2 }
            Rectangle {
                visible: !Theme.mxBleed
                y: 1; width: parent.width; height: 4; radius: 2; color: Theme.swaMatteTrackOff
                Rectangle { height: parent.height; radius: 2; width: smRoot.mainFs ? parent.width * Math.min(1, Number(smRoot.mainFs.pct) / 100) : 0; color: smRoot.grave === 2 ? smRoot.win.cHot : smRoot.grave === 1 ? smRoot.win.cWarmGlow : smRoot.win.cTeal }
            }
        }
    }
    Flickable {
        id: drives
        visible: smRoot.win.diskCards.length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: smRoot.low ? 120 : 170
        clip: true
        contentWidth: width
        contentHeight: devGrid.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ScrollRail { flick: drives }
        GridLayout {
            id: devGrid
            width: parent.width
            columns: smRoot.win.diskCards.length > 1 ? 2 : 1
            // the cards share the room there is; with more drives than that they keep a height at which a graph can be read, and scroll
            readonly property int lines: Math.max(1, Math.ceil(smRoot.win.diskCards.length / devGrid.columns))
            readonly property int share: Math.floor((drives.height - (devGrid.lines - 1) * devGrid.rowSpacing) / devGrid.lines)
            readonly property int each: devGrid.share >= Theme.typePx(smRoot.low ? 120 : 170) ? devGrid.share : Theme.typePx(170)
            rowSpacing: Theme.s3
            columnSpacing: Theme.s3
            Repeater {
                model: smRoot.win.diskCards
                SmPanel {
                    id: dv
                    required property var modelData
                    readonly property var info: smRoot.win.diskInfo[dv.modelData.name] || ({})
                    markIcon: dv.info.removable ? "drive-removable-media-usb" : "drive-harddisk"
                    markGlyph: "disk"
                    readonly property var tmp: {
                        var s = smRoot.win.temps.sensors || [];
                        if (dv.modelData.name.indexOf("nvme") !== 0) return null;
                        for (var i = 0; i < s.length; i++) if (s[i].chip === "nvme") return s[i].c;
                        return null;
                    }
                    Layout.fillWidth: true
                    Layout.preferredHeight: devGrid.each
                    title: dv.modelData.name.toUpperCase() + (dv.info.model ? "  ·  " + dv.info.model : "")
                    note: [dv.info.sizeKb ? smRoot.win.sizeKb(dv.info.sizeKb) : "", dv.modelData.name.indexOf("nvme") === 0 ? "NVMe SSD" : dv.info.rotational ? qsTr("hard disk") : "SSD", dv.info.removable ? qsTr("removable") : "", smRoot.win.hasNum(dv.tmp) ? smRoot.win.tempText(dv.tmp) : ""].filter(function (x) { return x.length; }).join(" · ")
                    // its two readings, each the size of a card's figure, with the line that is its own in front of its name
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        Repeater {
                            model: 2
                            ColumnLayout {
                                id: way
                                required property int index
                                spacing: 0
                                SmLegend { win: smRoot.win; label: way.index === 0 ? qsTr("Read") : qsTr("Write"); swatch: way.index === 0 ? smRoot.win.cTeal : smRoot.win.cPlum; line: way.index }
                                Text {
                                    Layout.minimumWidth: 5 * Theme.tTitle           // the widest a rate may be: the other one keeps its place
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: smRoot.win.rateStr(way.index === 0 ? dv.modelData.rBps : dv.modelData.wBps, false)
                                    color: Theme.swaText
                                    font.family: Theme.swaNum; font.features: ({ "tnum": 1 })
                                    font.pixelSize: Theme.tTitle; font.weight: Theme.swaHeroW(Font.DemiBold)
                                }
                            }
                        }
                        // how hard it works, as much of it as there is room for
                        SmCellText {
                            id: work
                            readonly property string all: qsTr("%1 / %2 IOPS · %3% busy").arg(dv.modelData.rIops).arg(dv.modelData.wIops).arg(Number(dv.modelData.busyPct).toFixed(0))
                            Layout.fillWidth: true; Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: Theme.s1
                            alignRight: true; mono: true; dim: true
                            FontMetrics { id: workM; font: work.font }
                            text: Fit.whole(work.all, work.width, workM)
                        }
                    }
                    SmChart { win: smRoot.win;
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        series: [{ key: "dr:" + dv.modelData.name, color: smRoot.win.cTeal, label: qsTr("Read") }, { key: "dw:" + dv.modelData.name, color: smRoot.win.cPlum, label: qsTr("Write") }]
                        yMax: 0; floorMax: 1048576
                        fmt: function (v) { return smRoot.win.rateStr(v, false); }
                    }
                }
            }
        }
    }
    SmPanel {
        id: files
        scroll: fsRows
        // as tall as its rows, up to a good third of the page; past that it scrolls. With no drive to draw it has the page
        readonly property int most: Math.round(smRoot.height * (smRoot.low ? 0.34 : 0.4))
        Layout.fillWidth: true
        Layout.fillHeight: smRoot.win.diskCards.length === 0
        Layout.preferredHeight: Math.min(files.implicitHeight, files.most)
        title: qsTr("FILESYSTEMS")
        note: qsTr("double-click to open in Files")
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            SmCellText { Layout.preferredWidth: smRoot.cols.mount; text: qsTr("Mounted at"); dim: true; leftPadding: 6 }
            SmCellText { visible: smRoot.cols.dev > 0; Layout.preferredWidth: smRoot.cols.dev || 0; text: qsTr("Device"); dim: true }
            SmCellText { visible: smRoot.cols.type > 0; Layout.preferredWidth: smRoot.cols.type || 0; text: qsTr("Type"); dim: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.used; text: qsTr("Used"); dim: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.free; alignRight: true; text: qsTr("Free"); dim: true }
            SmCellText { Layout.preferredWidth: smRoot.cols.size; alignRight: true; rightPadding: smRoot.cols.inodes ? 0 : 6; text: qsTr("Size"); dim: true }
            SmCellText { visible: smRoot.cols.inodes > 0; Layout.preferredWidth: smRoot.cols.inodes || 0; alignRight: true; text: qsTr("Inodes"); dim: true; rightPadding: 6 }
        }
        ListView {
            id: fsRows
            readonly property int rowH: smRoot.low ? 26 : 30
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: smRoot.win.fsList.length * fsRows.rowH
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: smRoot.win.fsList
            delegate: Item {
                id: fr
                required property var modelData
                readonly property int grave: smRoot.win.gravity("fs", fr.modelData.pct)
                readonly property bool alert: fr.grave === 2          // far over the limit; over it is amber, as on every card
                width: ListView.view.width
                height: fsRows.rowH
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: frHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { Layout.preferredWidth: smRoot.cols.mount; leftPadding: 6; text: fr.modelData.mount; font.weight: Font.Medium }
                    SmCellText { visible: smRoot.cols.dev > 0; Layout.preferredWidth: smRoot.cols.dev || 0; text: String(fr.modelData.dev).replace("/dev/", ""); dim: true; mono: true }
                    SmCellText { visible: smRoot.cols.type > 0; Layout.preferredWidth: smRoot.cols.type || 0; text: fr.modelData.fstype; dim: true }
                    RowLayout {
                        Layout.preferredWidth: smRoot.cols.used; Layout.maximumWidth: smRoot.cols.used
                        spacing: Theme.s3
                        // T-0185: under the black glass a drive is the system's one meter fill (wine into copper); at the
                        // alert level it ends in the danger colour, so copper alone is not a warning
                        MbBar {
                            visible: Theme.mxBleed
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            trackH: 4; meter: true
                            value: Math.min(1, Number(fr.modelData.pct) / 100); full: fr.alert
                        }
                        Rectangle {
                            visible: !Theme.mxBleed
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            radius: 3
                            color: Theme.soften(Theme.swaWashInk, 0.08)
                            Rectangle {
                                width: parent.width * Math.min(1, Number(fr.modelData.pct) / 100)
                                height: parent.height; radius: 3
                                color: fr.alert ? smRoot.win.cHot : fr.grave === 1 || Number(fr.modelData.pct) >= 80 ? smRoot.win.cWarmGlow : smRoot.win.cTeal
                            }
                        }
                        SmCellText { Layout.preferredWidth: Theme.typePx(46); alignRight: true; mono: true; text: Number(fr.modelData.pct).toFixed(0) + "%"
                            color: Theme.mxBleed ? (fr.alert ? Theme.lmBad : fr.grave === 1 ? Theme.lmHot : Theme.meterCopper) : Theme.swaText }
                    }
                    SmCellText { Layout.preferredWidth: smRoot.cols.free; alignRight: true; mono: true; text: smRoot.win.sizeKb(fr.modelData.freeKb); color: smRoot.win.cTeal }
                    SmCellText { Layout.preferredWidth: smRoot.cols.size; alignRight: true; mono: true; rightPadding: smRoot.cols.inodes ? 0 : 6; text: smRoot.win.sizeKb(fr.modelData.totalKb); dim: true }
                    SmCellText { visible: smRoot.cols.inodes > 0; Layout.preferredWidth: smRoot.cols.inodes || 0; alignRight: true; mono: true; rightPadding: 6; text: smRoot.win.hasNum(fr.modelData.inodePct) ? smRoot.win.pct1(fr.modelData.inodePct) : qsTr("n/a"); dim: true }
                }
                HoverHandler { id: frHov; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: smRoot.win.openInFiles(fr.modelData.mount) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: qsTr("Open in Files"), action: function () { smRoot.win.openInFiles(fr.modelData.mount); } },
                        { label: qsTr("Copy path"), action: function () { smRoot.win.copy(fr.modelData.mount); } },
                        { label: qsTr("Copy device"), action: function () { smRoot.win.copy(fr.modelData.dev); } }
                    ], null, fr.modelData.mount, 0, 0)
                }
            }
        }
    }
}
