import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═══ STORAGE ═════════════════════════════════════════════
ColumnLayout {
    id: smRoot
    required property var win
    anchors.fill: parent
    visible: win.tab === "Storage"
    spacing: Theme.s3
    SmPageHead { win: smRoot.win;
        title: qsTr("Storage")
        sub: qsTr("read %1 · write %2").arg(win.rateStr(win.diskR, false)).arg(win.rateStr(win.diskW, false))
    }
    Flickable {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(devGrid.implicitHeight, 410)
        clip: true
        contentWidth: width
        contentHeight: devGrid.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        GridLayout {
            id: devGrid
            width: parent.width
            columns: win.diskCards.length > 1 ? 2 : 1
            rowSpacing: Theme.s3
            columnSpacing: Theme.s3
            Repeater {
                model: win.diskCards
                SmPanel {
                    id: dv
                    required property var modelData
                    readonly property var info: win.diskInfo[dv.modelData.name] || ({})
                    readonly property var tmp: {
                        var s = win.temps.sensors || [];
                        if (dv.modelData.name.indexOf("nvme") !== 0) return null;
                        for (var i = 0; i < s.length; i++) if (s[i].chip === "nvme") return s[i].c;
                        return null;
                    }
                    Layout.fillWidth: true
                    Layout.preferredHeight: 196
                    title: dv.modelData.name.toUpperCase() + (dv.info.model ? "  ·  " + dv.info.model : "")
                    note: [dv.info.sizeKb ? win.sizeKb(dv.info.sizeKb) : "", dv.modelData.name.indexOf("nvme") === 0 ? "NVMe SSD" : dv.info.rotational ? qsTr("hard disk") : "SSD", dv.info.removable ? qsTr("removable") : "", win.hasNum(dv.tmp) ? win.tempText(dv.tmp) : ""].filter(function (x) { return x.length; }).join(" · ")
                    SmChart { win: smRoot.win;
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        series: [{ key: "dr:" + dv.modelData.name, color: win.cTeal, label: qsTr("Read") }, { key: "dw:" + dv.modelData.name, color: win.cPlum, label: qsTr("Write") }]
                        yMax: 0; floorMax: 1048576
                        fmt: function (v) { return win.rateStr(v, false); }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s5
                        SmLegend { win: smRoot.win; label: qsTr("Read"); value: win.rateStr(dv.modelData.rBps, false); swatch: win.cTeal }
                        SmLegend { win: smRoot.win; label: qsTr("Write"); value: win.rateStr(dv.modelData.wBps, false); swatch: win.cPlum }
                        Item { Layout.fillWidth: true }
                        SmCellText { mono: true; dim: true; text: qsTr("%1 / %2 IOPS · %3% busy").arg(dv.modelData.rIops).arg(dv.modelData.wIops).arg(Number(dv.modelData.busyPct).toFixed(0)) }
                    }
                }
            }
        }
    }
    SmPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        title: qsTr("FILESYSTEMS")
        note: qsTr("double-click to open in Files")
        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            SmCellText { Layout.preferredWidth: 170; text: qsTr("Mounted at"); dim: true; leftPadding: 6 }
            SmCellText { Layout.preferredWidth: 110; text: qsTr("Device"); dim: true }
            SmCellText { Layout.preferredWidth: 60; text: qsTr("Type"); dim: true }
            SmCellText { Layout.fillWidth: true; text: qsTr("Used"); dim: true }
            SmCellText { Layout.preferredWidth: 80; alignRight: true; text: qsTr("Free"); dim: true }
            SmCellText { Layout.preferredWidth: 80; alignRight: true; text: qsTr("Size"); dim: true }
            SmCellText { Layout.preferredWidth: 74; alignRight: true; text: qsTr("Inodes"); dim: true; rightPadding: 6 }
        }
        Repeater {
            model: win.fsList
            Item {
                id: fr
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 28
                SmRowBg { win: smRoot.win; anchors.fill: parent; lit: frHov.hovered }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0
                    SmCellText { Layout.preferredWidth: 170; leftPadding: 6; text: fr.modelData.mount; font.weight: Font.Medium }
                    SmCellText { Layout.preferredWidth: 110; text: String(fr.modelData.dev).replace("/dev/", ""); dim: true; mono: true }
                    SmCellText { Layout.preferredWidth: 60; text: fr.modelData.fstype; dim: true }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 6
                            radius: 3
                            color: Theme.soften(Theme.text, 0.08)
                            Rectangle {
                                width: Theme.px(parent.width * Math.min(1, Number(fr.modelData.pct) / 100))
                                height: parent.height; radius: 3
                                color: Number(fr.modelData.pct) >= win.diskAlert ? win.cHot : Number(fr.modelData.pct) >= 80 ? win.cWarmGlow : win.cTeal
                            }
                        }
                        SmCellText { Layout.preferredWidth: 46; alignRight: true; mono: true; text: Number(fr.modelData.pct).toFixed(0) + "%" }
                    }
                    SmCellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(fr.modelData.freeKb); color: win.cTeal }
                    SmCellText { Layout.preferredWidth: 80; alignRight: true; mono: true; text: win.sizeKb(fr.modelData.totalKb); dim: true }
                    SmCellText { Layout.preferredWidth: 74; alignRight: true; mono: true; rightPadding: 6; text: win.hasNum(fr.modelData.inodePct) ? win.pct1(fr.modelData.inodePct) : qsTr("n/a"); dim: true }
                }
                HoverHandler { id: frHov; cursorShape: Qt.PointingHandCursor }
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onDoubleClicked: win.openInFiles(fr.modelData.mount) }
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: Menu.openAtPointer([
                        { label: qsTr("Open in Files"), action: function () { win.openInFiles(fr.modelData.mount); } },
                        { label: qsTr("Copy path"), action: function () { win.copy(fr.modelData.mount); } },
                        { label: qsTr("Copy device"), action: function () { win.copy(fr.modelData.dev); } }
                    ], null, fr.modelData.mount, 0, 0)
                }
            }
        }
        Item { Layout.fillHeight: true }
    }
}
