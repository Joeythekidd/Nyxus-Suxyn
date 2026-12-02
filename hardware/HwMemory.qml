import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── MEMORY ─────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Memory"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Memory")
            color: Theme.text
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: !!win.mem.total
            text: win.mem.total ? win.gib(win.mem.total) : ""
            on: true
        }
    }
    GridLayout {
        Layout.fillWidth: true
        columns: win.gridColumns(4, 220, width)
        rowSpacing: Theme.s4
        columnSpacing: Theme.s4
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("IN USE")
            value: win.mem.total ? win.gib(win.mem.used).replace(" GiB", "") : "—"
            unit: win.mem.total ? "GiB" : ""
            telemetry: win.mem.total ? (Number(win.mem.pct).toFixed(0) + "% · total − available") : ""
            pipKind: Number(win.mem.pct) >= 90 ? "magma" : "ice"
            fill: win.frac(win.mem.used, win.mem.total)
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("AVAILABLE")
            value: win.mem.total ? win.gib(win.mem.available).replace(" GiB", "") : "—"
            unit: win.mem.total ? "GiB" : ""
            telemetry: qsTr("reclaimable")
            pipKind: "ice"
            fill: win.frac(win.mem.available, win.mem.total)
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("CACHE")
            value: win.mem.total ? win.gib(win.mem.cached).replace(" GiB", "") : "—"
            unit: win.mem.total ? "GiB" : ""
            telemetry: qsTr("page cache")
            pipKind: "ice"
            fill: win.frac(win.mem.cached, win.mem.total)
        }
        AppCard {
            Layout.fillWidth: true
            kicker: qsTr("SWAP")
            value: (win.mem.swap && win.mem.swap.total) ? win.gib(win.mem.swap.used).replace(" GiB", "") : "—"
            unit: (win.mem.swap && win.mem.swap.total) ? "GiB" : ""
            telemetry: (win.mem.swap && win.mem.swap.total) ? (qsTr("of %1").arg(win.gib(win.mem.swap.total))) : qsTr("none")
            pipKind: (win.mem.swap && Number(win.mem.swap.pct) >= 50) ? "magma" : "ice"
            fill: (win.mem.swap && win.mem.swap.total) ? win.frac(win.mem.swap.used, win.mem.swap.total) : -1
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 2
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            kicker: qsTr("COMPOSITION")
            trailing: win.mem.total ? (Number(win.mem.pct).toFixed(0) + "%") : ""
            HwStackBar {
                Layout.topMargin: Theme.s2
                implicitHeight: 20
                segments: win.mem.total ? [
                    { frac: win.frac(win.mem.used, win.mem.total), color: Theme.tokenAccentPrimary },
                    { frac: win.frac(Math.min(win.mem.cached || 0, win.mem.available || 0), win.mem.total), color: Theme.soften(Theme.tokenAccentPrimary, 0.45) }
                ] : []
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s1
                spacing: Theme.s4
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.tokenAccentPrimary; Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("In use"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.soften(Theme.tokenAccentPrimary, 0.45); Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("Cache"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                RowLayout {
                    spacing: Theme.s2
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 2; color: Theme.soften(Theme.tokenAccentPrimary, 0.10); border.width: 1; border.color: Theme.soften(win.iceHairline, 0.45); Layout.alignment: Qt.AlignVCenter }
                    Text { renderType: Theme.textCrisp; text: qsTr("Free"); color: FaceKit.instDim; font.family: Theme.fUi; font.pixelSize: Theme.tMicro }
                }
                Item { Layout.fillWidth: true }
            }
            HwStatLine { win: hw.win; label: qsTr("Total"); value: win.mem.total ? win.gib(win.mem.total) : "—" }
            HwStatLine { win: hw.win; label: qsTr("In use"); value: win.mem.total ? win.gib(win.mem.used) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Cached"); value: win.mem.total ? win.gib(win.mem.cached) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Buffers"); value: win.mem.total ? win.gib(win.mem.buffers) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Shared"); value: win.mem.total ? win.gib(win.mem.shmem) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Available"); value: win.mem.total ? win.gib(win.mem.available) : "—" }
            Item { Layout.fillHeight: true }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            kicker: qsTr("SWAP & COMPRESSION")
            Repeater {
                model: (win.mem.swap && win.mem.swap.devices) ? win.mem.swap.devices : []
                HwMeterRow { win: hw.win;
                    required property var modelData
                    labelW: 92
                    valueW: 118
                    label: (modelData.kind === "zram" ? "zram" : String(modelData.name).split("/").pop())
                    value: win.gib(modelData.used) + " / " + win.gib(modelData.total)
                    fill: win.frac(modelData.used, modelData.total)
                }
            }
            HwStatLine { win: hw.win;
                label: qsTr("zram codec")
                value: {
                    var ds = (win.mem.swap && win.mem.swap.devices) ? win.mem.swap.devices : [];
                    for (var i = 0; i < ds.length; i++)
                        if (ds[i].kind === "zram")
                            return win.n(ds[i].comp);
                    return qsTr("none");
                }
            }
            HwStatLine { win: hw.win;
                label: qsTr("DIMM sensor")
                value: win.findTemp(["spd5118", "dimm"]) ? (String(win.toDisplay(win.findTemp(["spd5118", "dimm"]).c)) + win.degSuffix()) : qsTr("none")
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                text: qsTr("Per-slot size, speed and part numbers live in SMBIOS, which needs privileged access this app deliberately does not take on a live poll. What is shown here is read without elevation.")
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                wrapMode: Text.WordWrap
            }
            Item { Layout.fillHeight: true }
        }
    }
}
