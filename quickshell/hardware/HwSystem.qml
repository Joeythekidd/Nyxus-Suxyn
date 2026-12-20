import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── SYSTEM ─────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "System"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            text: qsTr("System")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
        HwIceBtn {
            text: win.invLoaded ? qsTr("Re-scan") : qsTr("Scanning…")
            onTapped: win.kick(win.refInvSnap)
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
            kicker: qsTr("FIRMWARE & PLATFORM")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            HwStatLine { win: hw.win; label: qsTr("Vendor"); value: (win.inv.firmware) ? win.n(win.inv.firmware.vendor) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Product"); value: (win.inv.firmware) ? win.n(win.inv.firmware.product) : "—"; strong: true }
            HwStatLine { win: hw.win; label: qsTr("Board"); value: (win.inv.firmware) ? win.n(win.inv.firmware.board) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Chassis"); value: (win.inv.firmware) ? win.n(win.inv.firmware.chassis) : "—" }
            HwStatLine { win: hw.win;
                label: qsTr("BIOS")
                value: (win.inv.firmware) ? (win.n(win.inv.firmware.bios_version) + (win.inv.firmware.bios_date ? (" · " + win.inv.firmware.bios_date) : "")) : "—"
            }
            HwStatLine { win: hw.win; label: qsTr("Boot mode"); value: (win.inv.firmware) ? win.n(win.inv.firmware.boot_mode) : "—" }
            HwStatLine { win: hw.win;
                label: qsTr("Secure Boot")
                value: {
                    if (!win.inv.firmware)
                        return "—";
                    if (win.inv.firmware.secure_boot === true)
                        return qsTr("enabled");
                    if (win.inv.firmware.secure_boot === false)
                        return qsTr("disabled");
                    return qsTr("unavailable");
                }
                tone: (win.inv.firmware && win.inv.firmware.secure_boot === true) ? Theme.swaOkMi : Theme.swaText
            }
            HwStatLine { win: hw.win;
                label: qsTr("TPM")
                value: (win.inv.firmware && win.inv.firmware.tpm && win.inv.firmware.tpm.present)
                       ? (qsTr("present") + (win.inv.firmware.tpm.version ? (" · v" + win.inv.firmware.tpm.version) : ""))
                       : ((win.inv.firmware) ? qsTr("absent") : "—")
                tone: (win.inv.firmware && win.inv.firmware.tpm && win.inv.firmware.tpm.present) ? Theme.swaOkMi : Theme.swaText
            }
            HwStatLine { win: hw.win; label: qsTr("Kernel"); value: (win.inv.firmware) ? win.n(win.inv.firmware.kernel) : "—" }
            HwStatLine { win: hw.win; label: qsTr("Architecture"); value: (win.inv.firmware) ? win.n(win.inv.firmware.arch) : "—" }
            Item { Layout.fillHeight: true }
        }
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            kicker: qsTr("DISPLAYS")
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            Repeater {
                model: (win.inv.displays) ? win.inv.displays : []
                ColumnLayout {
                    id: displayRow
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s1
                    spacing: 1
                    HwStatLine { win: hw.win;
                        label: win.n(displayRow.modelData.name) + (displayRow.modelData.focused ? qsTr(" (focused)") : "")
                        value: win.displayMode(displayRow.modelData)
                        strong: true
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.displayDesc(displayRow.modelData)
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        elide: Text.ElideRight
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.preferredHeight: 3
        spacing: Theme.s4
        HwPanel {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 3
            kicker: qsTr("PCI DEVICES")
            trailing: (win.inv.pci) ? String(win.inv.pci.length) : ""
            pipKind: win.invLoaded ? "ice" : "off"
            live: !win.invLoaded
            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: pciCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ColumnLayout {
                    id: pciCol
                    width: parent.width
                    spacing: 1
                    Repeater {
                        model: (win.inv.pci) ? win.inv.pci : []
                        RowLayout {
                            id: pciRow
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            TapHandler { onDoubleTapped: win.openDeviceAt(pciRow.modelData.slot) }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: Menu.openAtPointer([
                                    { label: qsTr("Open in Devices"), icon: "box", hint: qsTr("Double-click"), action: function () { win.openDeviceAt(pciRow.modelData.slot); } },
                                    { label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(pciRow.modelData.slot + "  " + pciRow.modelData.device + "  (" + pciRow.modelData.cls + ")"); } }
                                ], null, String(pciRow.modelData.device), 0, 0)
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 62
                                text: pciRow.modelData.slot
                                color: FaceKit.instDim
                                font.family: Theme.swaNum
                                font.pixelSize: Theme.tMicro
                                font.features: ({ "tnum": 1 })
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: String(pciRow.modelData.device)
                                color: Theme.swaText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.preferredWidth: 96
                                text: String(pciRow.modelData.cls)
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 2
            spacing: Theme.s4
            HwPanel {
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                kicker: qsTr("USB DEVICES")
                pipKind: win.invLoaded ? "ice" : "off"
                live: !win.invLoaded
                Repeater {
                    model: (win.inv.usb) ? win.inv.usb : []
                    HwStatLine { win: hw.win;
                        required property var modelData
                        label: String(modelData.product).replace(/_/g, " ")
                        value: win.usbSpeed(modelData.speed_mbps)
                    }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.invLoaded && (!win.inv.usb || win.inv.usb.length === 0)
                    text: qsTr("No USB devices enumerated, or lsusb is unavailable.")
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                }
                Item { Layout.fillHeight: true }
            }
            HwPanel {
                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                kicker: qsTr("INPUT DEVICES")
                pipKind: win.invLoaded ? "ice" : "off"
                live: !win.invLoaded
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: inpCol.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: inpCol
                        width: parent.width
                        spacing: 1
                        Repeater {
                            model: (win.inv.inputs) ? win.inv.inputs : []
                            Text {
                                renderType: Theme.textCrisp
                                required property var modelData
                                Layout.fillWidth: true
                                text: String(modelData)
                                color: FaceKit.instDim
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
