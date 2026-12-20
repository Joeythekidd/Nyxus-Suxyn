import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── STORAGE ────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Storage"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Storage")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        HwChipTag {
            Layout.alignment: Qt.AlignVCenter
            visible: win.invLoaded && !!(win.inv.storage && win.inv.storage.disks)
            text: ((win.inv.storage && win.inv.storage.disks) ? win.inv.storage.disks.length : 0) + qsTr(" disk(s)")
            on: true
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        spacing: Theme.s4
        Repeater {
            model: (win.inv.storage && win.inv.storage.disks) ? win.inv.storage.disks : []
            HwPanel {
                id: diskPanel
                required property var modelData
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                kicker: (win.hasValue(diskPanel.modelData.tran) ? String(diskPanel.modelData.tran).toUpperCase() : qsTr("TRANSPORT NOT REPORTED")) + " · "
                        + (diskPanel.modelData.rotational === true ? qsTr("HDD")
                           : (diskPanel.modelData.rotational === false ? qsTr("SSD") : qsTr("type not reported")))
                trailing: win.n(diskPanel.modelData.name)
                HwStatLine { win: hw.win; label: qsTr("Model"); value: win.n(diskPanel.modelData.model); strong: true }
                HwStatLine { win: hw.win; label: qsTr("Capacity"); value: win.hasValue(diskPanel.modelData.size) ? win.tib(diskPanel.modelData.size) : qsTr("not reported") }
                HwStatLine { win: hw.win;
                    label: qsTr("Temperature")
                    value: (diskPanel.modelData.temp !== null && diskPanel.modelData.temp !== undefined) ? (String(win.toDisplay(diskPanel.modelData.temp)) + win.degSuffix()) : qsTr("no sensor")
                }
                HwStatLine { win: hw.win;
                    label: qsTr("SMART health")
                    value: win.smartStatus(diskPanel.modelData.smart)
                    tone: win.smartTone(diskPanel.modelData.smart)
                }
                HwStatLine { win: hw.win;
                    label: qsTr("Power-on hours")
                    value: win.smartValue(diskPanel.modelData.smart, "power_on_hours", "")
                }
                HwStatLine { win: hw.win;
                    label: qsTr("Wear")
                    value: win.smartValue(diskPanel.modelData.smart, "wear_pct", "%")
                }
                // the device catalogue's view of the same disk: firmware, queue, blocks, partitions
                Repeater {
                    model: {
                        for (var i = 0; i < win.devs.length; i++)
                            if (win.devs[i].cat === "storage" && win.devs[i].addr === diskPanel.modelData.name)
                                return win.devs[i].props.filter(function (p) { return ["Model", "Capacity", "Vendor"].indexOf(p[0]) < 0; });
                        return [];
                    }
                    HwStatLine { win: hw.win; required property var modelData; label: modelData[0]; value: String(modelData[1]) }
                }
                Item { Layout.fillHeight: true }
                HwIceBtn {
                    text: qsTr("Show in Devices")
                    onTapped: win.openDeviceAt(diskPanel.modelData.name)
                }
            }
        }
    }
    HwPanel {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 2
        kicker: qsTr("FILESYSTEMS")
        pipKind: win.invLoaded ? "ice" : "off"
        live: !win.invLoaded
        Repeater {
            model: (win.inv.storage && win.inv.storage.mounts) ? win.inv.storage.mounts : []
            HwMeterRow { win: hw.win;
                required property var modelData
                labelW: 120
                valueW: 168
                label: String(modelData.target) + "  " + String(modelData.fstype)
                value: win.gib(modelData.used) + " / " + win.gib(modelData.size)
                warn: Number(modelData.pct) >= 90
                fill: win.frac(modelData.pct, 100)
            }
        }
        Item { Layout.fillHeight: true }
    }
}
